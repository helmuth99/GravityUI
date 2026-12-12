-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: click casting (engine)
--
-- Bindings for mouse buttons, keys and the mouse wheel on unit frames, plus
-- "mouseover" bindings that work on any unit under the mouse (frames,
-- nameplates, characters in the world). Options: ClickCastOptions.lua.
--
-- Saved data (account-wide, GUI.db.global.clickcast):
--   enabled        bool   master switch (false: no frame is ever touched)
--   allFrames      bool   also Blizzard unit frames + frames other addons put
--                         into ClickCastFrames (false: only our group frames)
--   downClick      bool   frames react on mouse down instead of up
--   clearTargeting bool   "/stopspelltarget" before every cast line
--   hover          { enabled = bool, noMounted = bool, noFlying = bool }
--                         mouseover bindings on / off; no mouseover casts
--                         while mounted / flying (default true / true)
--   seeded         bool   default global rows were created once
--   globals        array of bindings for every spec
--   specs          [specID:number] = array of bindings of that spec
-- Binding:
--   key        "ALT-CTRL-SHIFT-META-<KEY>" (canonical modifier order;
--              KEY = BUTTON1-5 | MOUSEWHEELUP | MOUSEWHEELDOWN | any key)
--              nil = not bound (row kept, never applied)
--   enabled    bool (nil = true)
--   type       "target" | "menu" | "focus" | "assist" | "spell" | "macro" |
--              "item" | "dispel" | "external" | "rez" | "trinket1" |
--              "trinket2" | "none"   (dispel / external / rez: class spells
--              resolved at apply time; rez = combat rez in combat, (mass)
--              resurrection out of combat)
--   spell, spellID       spell name / ID (cast by base spell name)
--   macroName            name of a game macro (body copied at apply time)
--   macroText            own macro text (used when macroName is empty)
--   itemSlot, itemName   equipped slot number or bag item name
--   oocOnly    bool   only out of combat
--   hovercast  false = unit frames | true = mouseover only | "both"
--   friendly, enemy      bool (nil = true); restricts spell / item / macro /
--              trinket bindings to friendly or enemy units (both false =
--              binding off)
--   smartRez   bool   dead friendly targets get the class resurrection
--   groupCtx   nil (= everywhere) | { solo, party, raid, pvp = bool }: the
--              binding is only used in contexts that are not false
-- Spec bindings win over global ones on the same key unless the spell is
-- not known in the current talents.
--
-- How it works (all secure writes out of combat only, GUI:RunOOC):
--   * mouse buttons 1-5 -> modifier-prefixed type/macrotext attributes on
--     every frame; spells / items / dispels become @mouseover macros
--   * keys, wheel -> virtual buttons "gravccN" (*type-gravccN attributes) and
--     SetBindingClick in the frame's enter snippet (clickcast_onenter of oUF
--     header buttons, a WrapScript for any other frame); cleared on leave
--   * target / menu on unit buttons go through a child SecureActionButton
--     reached by "/click" (12.0.7+ gates them on unit buttons); a plain left
--     click keeps the native target
--   * unbound plain left / right click get type "none" (no wildcard fallback)
--   * mouseover bindings: one SecureActionButton + a header with the state
--     driver "[@mouseover,exists] on; off" that owns non-priority override
--     bindings (frame bindings are priority bindings and win)
--   * frames: PR.frames, ClickCastFrames (global replaced by a registry proxy
--     only while active and Clique is not loaded), Blizzard unit frames
--   * original attributes are stored when first written and restored when a
--     frame is released or click casting is turned off
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
if not PR then return end
local U = GUI.Utils

local CC = {}
PR.ClickCast = CC

local HEADER_NAME = "GravityUI_ClickCastHeader"
local HOVER_NAME  = "GravityUI_ClickCastHover"
local PROXY_NAME  = "GravityUI_ClickCastProxy"
local VB_FRAME, VB_HOVER = "gravcc", "gravhc"
local MAX_MACRO = 255

local DEFAULTS = {
    enabled        = false,
    allFrames      = true,
    downClick      = false,
    clearTargeting = true,
    hover          = { enabled = true, noMounted = true, noFlying = true },
    seeded         = false,
    specs          = {},
    globals        = {},
}
GUI:RegisterGlobalDefaults("clickcast", DEFAULTS)
CC.DEFAULTS = DEFAULTS

CC.TYPES = { "spell", "target", "menu", "focus", "assist", "macro", "item", "dispel", "external", "rez",
             "trinket1", "trinket2", "none" }
CC.TYPE_LABEL = {
    target = "Target unit", menu = "Open unit menu", focus = "Set focus", assist = "Assist",
    spell = "Cast spell", macro = "Run macro", item = "Use item", dispel = "Dispel (class spells)",
    trinket1 = "Use trinket 1", trinket2 = "Use trinket 2", none = "Nothing (block the key)",
    external = "External defensive (class)", rez = "Resurrect (class)",
}
CC.CONTEXTS = { "solo", "party", "raid", "pvp" }
CC.CONTEXT_LABEL = { solo = "Solo", party = "Party", raid = "Raid", pvp = "PvP" }
-- types with friendly / enemy restriction, smart resurrection, mouseover path
CC.REACT_TYPES = { spell = true, item = true, macro = true, trinket1 = true, trinket2 = true }
CC.REZ_TYPES = { spell = true, macro = true, item = true, dispel = true, external = true, trinket1 = true, trinket2 = true }

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function Pack(ok, ...)
    if ok then return ... end
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    return Pack(pcall(fn, ...))
end

local function SpellName(id)
    id = tonumber(id)
    if not id or not C_Spell then return nil end
    local n = Call(C_Spell.GetSpellName, id)
    if type(n) == "string" and n ~= "" then return n end
end

local function SpellIcon(id)
    id = tonumber(id)
    if not id or not C_Spell then return nil end
    return Call(C_Spell.GetSpellTexture, id)
end

local function BaseSpell(id)
    if not id then return nil end
    local b = C_Spell and Call(C_Spell.GetBaseSpell, id)
    if type(b) == "number" and b > 0 then return b end
    return id
end

local function SpellIDFromName(name)
    if type(name) ~= "string" or name == "" or not C_Spell then return nil end
    local info = Call(C_Spell.GetSpellInfo, name)
    if type(info) == "table" then return info.spellID end
end

CC.SpellName, CC.SpellIcon, CC.BaseSpell, CC.SpellIDFromName = SpellName, SpellIcon, BaseSpell, SpellIDFromName

-- pet book spells count as known (Warlock imp dispel)
local ALWAYS_KNOWN = { [89808] = true }

local function IsKnown(id)
    id = tonumber(id)
    if not id then return true end
    if ALWAYS_KNOWN[id] then return true end
    local SB = C_SpellBook
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    local checked = false
    if SB and SB.IsSpellInSpellBook then
        checked = true
        if Call(SB.IsSpellInSpellBook, id, bank, true) then return true end
        local base = BaseSpell(id)
        if base ~= id and Call(SB.IsSpellInSpellBook, base, bank, true) then return true end
    end
    if IsPlayerSpell then
        checked = true
        if Call(IsPlayerSpell, id) then return true end
    end
    if SB and SB.IsSpellKnown then
        checked = true
        if Call(SB.IsSpellKnown, id) then return true end
    end
    return not checked
end
CC.IsKnown = IsKnown

local function PlayerClass()
    local _, class = UnitClass("player")
    return class
end

-------------------------------------------------------------------------------
-- Class data (spell IDs; names come from the game, English only as fallback)
-------------------------------------------------------------------------------
local REZ = {
    PRIEST      = { single = 2006,   group = 212036 },
    PALADIN     = { single = 7328,   group = 212056, battle = 391054 },
    SHAMAN      = { single = 2008,   group = 212048 },
    DRUID       = { single = 50769,  group = 212040, battle = 20484 },
    MONK        = { single = 115178, group = 212051 },
    EVOKER      = { single = 361227, group = 361178 },
    DEATHKNIGHT = { battle = 61999 },
    WARLOCK     = { battle = 20707 },
}
local REZ_IDS = {}
for _, kit in pairs(REZ) do
    for _, id in pairs(kit) do REZ_IDS[id] = true end
end
CC.REZ = REZ
local COMBAT_REZ_ITEMS = { 269586, 248486 }

local DISPELS = {
    PRIEST  = { { 527, "Purify" }, { 213634, "Purify Disease" } },
    MONK    = { { 115450, "Detox" }, { 218164, "Detox" } },
    PALADIN = { { 4987, "Cleanse" }, { 213644, "Cleanse Toxins" } },
    DRUID   = { { 88423, "Nature's Cure" }, { 2782, "Remove Corruption" } },
    SHAMAN  = { { 77130, "Purify Spirit" }, { 51886, "Cleanse Spirit" } },
    EVOKER  = { { 360823, "Naturalize" }, { 365585, "Expunge" } },
    WARLOCK = { { 89808, "Singe Magic" } },
    MAGE    = { { 475, "Remove Curse" } },
}
CC.DISPELS = DISPELS

-- external defensives on a friendly unit (spec decides which one is known)
CC.EXTERNALS = {
    PRIEST  = { { 33206, "Pain Suppression" }, { 47788, "Guardian Spirit" } },
    DRUID   = { { 102342, "Ironbark" } },
    PALADIN = { { 6940, "Blessing of Sacrifice" } },
    EVOKER  = { { 357170, "Time Dilation" } },
    MONK    = { { 116849, "Life Cocoon" } },
}

-- WoW Forever: the classic dispels / helpers (names come from the game, a
-- /cast by name picks the highest rank). The rez table works as it is: the
-- single target spells share their IDs, the rest is simply not known there.
if GUI.isForever then
    for k in pairs(DISPELS) do DISPELS[k] = nil end
    DISPELS.PRIEST  = { { 527, "Dispel Magic" }, { 552, "Abolish Disease" }, { 528, "Cure Disease" } }
    DISPELS.PALADIN = { { 4987, "Cleanse" }, { 1152, "Purify" } }
    DISPELS.DRUID   = { { 2782, "Remove Curse" }, { 2893, "Abolish Poison" }, { 8946, "Cure Poison" } }
    DISPELS.SHAMAN  = { { 526, "Cure Poison" }, { 2870, "Cure Disease" } }
    DISPELS.MAGE    = { { 475, "Remove Lesser Curse" } }
    local ext = CC.EXTERNALS
    for k in pairs(ext) do ext[k] = nil end
    ext.PALADIN = { { 1022, "Blessing of Protection" }, { 6940, "Blessing of Sacrifice" } }
    ext.PRIEST  = { { 10060, "Power Infusion" } }
    ext.DRUID   = { { 29166, "Innervate" } }
end

-- content context of the player: "pvp" | "raid" | "party" | "solo"
function CC.Context()
    local _, itype = IsInInstance()
    if itype == "pvp" or itype == "arena" then return "pvp" end
    if IsInRaid() then return "raid" end
    if IsInGroup() then return "party" end
    return "solo"
end

-------------------------------------------------------------------------------
-- Settings
-------------------------------------------------------------------------------
function CC.NewBinding(o)
    local b = { enabled = true, type = "spell", oocOnly = false, hovercast = false,
                friendly = true, enemy = true, smartRez = false }
    for k, v in pairs(o or {}) do b[k] = v end
    return b
end

-- default rows (BUTTON1 target, BUTTON2 menu) are created once, so a user
-- who deletes them does not get them back
local function Seed(db)
    if db.seeded then return end
    db.seeded = true
    if #db.globals == 0 then
        db.globals[1] = CC.NewBinding({ key = "BUTTON1", type = "target" })
        db.globals[2] = CC.NewBinding({ key = "BUTTON2", type = "menu" })
    end
end

function CC:DB()
    local g = GUI.db and GUI.db.global
    if not g then return DEFAULTS end
    local db = g.clickcast
    if type(db) ~= "table" then
        db = U.DeepCopy(DEFAULTS)
        g.clickcast = db
    end
    if type(db.specs) ~= "table" then db.specs = {} end
    if type(db.globals) ~= "table" then db.globals = {} end
    if type(db.hover) ~= "table" then db.hover = { enabled = true } end
    Seed(db)
    return db
end

-- list of a spec (0 / nil = every spec); created on demand
function CC:BindingsForSpec(specID)
    local db = self:DB()
    specID = tonumber(specID)
    if not specID or specID == 0 then return db.globals end
    local list = db.specs[specID]
    if type(list) ~= "table" then
        list = {}
        if db ~= DEFAULTS then db.specs[specID] = list end
    end
    return list
end

function CC:AddBinding(specID, b)
    local list = self:BindingsForSpec(specID)
    list[#list + 1] = b or CC.NewBinding()
    self:Apply()
    return #list
end

function CC:RemoveBinding(specID, index)
    local list = self:BindingsForSpec(specID)
    if list[index] then
        table.remove(list, index)
        self:Apply()
    end
end

function CC:MoveBinding(specID, index, delta)
    local list = self:BindingsForSpec(specID)
    local j = index + delta
    if not list[index] or not list[j] then return false end
    list[index], list[j] = list[j], list[index]
    self:Apply()
    return true
end

function CC:SetEnabled(v)
    local db = self:DB()
    if db == DEFAULTS then return end
    db.enabled = v and true or false
    self:Apply()
end

function CC:SetOption(key, v)
    local db = self:DB()
    if db == DEFAULTS then return end
    db[key] = v
    self:Apply()
end

function CC:CliqueLoaded()
    if _G.Clique ~= nil then return true end
    local A = C_AddOns
    if A and A.IsAddOnLoaded then
        return Call(A.IsAddOnLoaded, "Clique") and true or false
    end
    return false
end

function CC:IsActive()
    return self:DB().enabled and PR:IsEnabled() and not self:CliqueLoaded() and true or false
end

-------------------------------------------------------------------------------
-- Specializations
-------------------------------------------------------------------------------
local function SpecInfoFn()
    local S = C_SpecializationInfo
    return (S and S.GetSpecializationInfo) or GetSpecializationInfo
end

local function SpecID(v)
    if type(v) == "table" then v = v.specID or v.id end
    v = tonumber(v)
    if v and v > 0 then return v end
end

function CC:CurrentSpec()
    local S = C_SpecializationInfo
    local idx = (S and S.GetSpecialization and Call(S.GetSpecialization)) or Call(GetSpecialization)
    if not idx or idx == 0 then return nil end
    return SpecID(Call(SpecInfoFn(), idx))
end

-- specs of the player's class: { { id, name, icon }, ... }
function CC:ClassSpecs()
    local out = {}
    local S = C_SpecializationInfo
    local n = (S and S.GetNumSpecializations and Call(S.GetNumSpecializations)) or Call(GetNumSpecializations) or 0
    local fn = SpecInfoFn()
    for i = 1, n do
        local id, name, _, icon = Call(fn, i)
        if type(id) == "table" then id, name, icon = id.specID or id.id, id.name, id.icon end
        id = SpecID(id)
        if id then out[#out + 1] = { id = id, name = name or ("Spec " .. i), icon = icon } end
    end
    return out
end

-------------------------------------------------------------------------------
-- Keys
-------------------------------------------------------------------------------
local MOD_ORDER = { "ALT", "CTRL", "SHIFT", "META" }
local MOD_TEXT = { ALT = "Alt", CTRL = "Ctrl", SHIFT = "Shift", META = "Cmd" }
CC.MOUSE_KEY = { LeftButton = "BUTTON1", RightButton = "BUTTON2", MiddleButton = "BUTTON3",
                 Button4 = "BUTTON4", Button5 = "BUTTON5" }
local KEY_TEXT = {
    BUTTON1 = "Left Click", BUTTON2 = "Right Click", BUTTON3 = "Middle Click",
    BUTTON4 = "Mouse Button 4", BUTTON5 = "Mouse Button 5",
    MOUSEWHEELUP = "Wheel Up", MOUSEWHEELDOWN = "Wheel Down",
}

-- modifiers are peeled off the front (never split on "-": "CTRL--" is valid)
function CC.ParseKey(key)
    if type(key) ~= "string" or key == "" then return nil end
    local s = key:upper()
    local mods = {}
    local found = true
    while found do
        found = false
        for _, m in ipairs(MOD_ORDER) do
            local pre = m .. "-"
            if #s > #pre and s:sub(1, #pre) == pre then
                mods[m] = true
                s = s:sub(#pre + 1)
                found = true
            end
        end
    end
    local p = { mods = mods, base = s }
    local n = tonumber(s:match("^BUTTON(%d+)$"))
    if n and n >= 1 and n <= 5 then p.button = n end
    p.wheel = (s == "MOUSEWHEELUP" or s == "MOUSEWHEELDOWN")
    local full = ""
    for _, m in ipairs(MOD_ORDER) do
        if mods[m] then full = full .. m .. "-" end
    end
    p.full = full .. s
    p.prefix = (mods.ALT and "alt-" or "") .. (mods.CTRL and "ctrl-" or "") .. (mods.SHIFT and "shift-" or "")
    p.plain = not (mods.ALT or mods.CTRL or mods.SHIFT or mods.META)
    -- mouse buttons use click attributes; META clicks have no attribute prefix
    p.direct = (p.button ~= nil) and not mods.META
    return p
end

function CC.NormalizeKey(key)
    local p = CC.ParseKey(key)
    return p and p.full or nil
end

function CC.FormatKey(key)
    local p = CC.ParseKey(key)
    if not p then return "Not bound" end
    local parts = {}
    for _, m in ipairs(MOD_ORDER) do
        if p.mods[m] then parts[#parts + 1] = MOD_TEXT[m] end
    end
    local t = KEY_TEXT[p.base]
    if not t and GetBindingText then
        t = Call(GetBindingText, p.base, "KEY_")
    end
    parts[#parts + 1] = (type(t) == "string" and t ~= "") and t or p.base
    return table.concat(parts, " + ")
end

-- plain left / right click: never a mouseover binding
function CC.IsPlainClick(key)
    local p = CC.ParseKey(key)
    return p and p.plain and (p.base == "BUTTON1" or p.base == "BUTTON2") or false
end

-------------------------------------------------------------------------------
-- Display helpers (options)
-------------------------------------------------------------------------------
local SLOT_NAME = { [13] = "Trinket 1", [14] = "Trinket 2", [1] = "Head", [2] = "Neck", [15] = "Back",
                    [10] = "Hands", [6] = "Waist", [16] = "Main Hand", [17] = "Off Hand",
                    [11] = "Ring 1", [12] = "Ring 2" }
CC.SLOT_NAME = SLOT_NAME

local function DisplaySpell(b)
    return SpellName(b.spellID) or (type(b.spell) == "string" and b.spell ~= "" and b.spell) or nil
end

function CC.BindingLabel(b)
    if type(b) ~= "table" then return "?" end
    local t = b.type or "none"
    if t == "spell" then
        local n = DisplaySpell(b)
        return n and ("Cast " .. n) or "Cast spell (no spell chosen)"
    elseif t == "macro" then
        if b.macroName and b.macroName ~= "" then return "Macro: " .. b.macroName end
        return "Macro (own text)"
    elseif t == "item" then
        local slot = tonumber(b.itemSlot)
        if slot and slot > 0 then return "Use " .. (SLOT_NAME[slot] or ("slot " .. slot)) end
        if b.itemName and b.itemName ~= "" then return "Use " .. b.itemName end
        return "Use item (none chosen)"
    end
    return CC.TYPE_LABEL[t] or t
end

local TYPE_ICON = { target = 132212, menu = 134331, focus = 132212, assist = 132212, macro = 134400,
                    external = 135966, rez = 136080,
                    dispel = 135894, item = 134400, none = 134400 }
function CC.BindingIcon(b)
    if type(b) ~= "table" then return 134400 end
    if b.type == "spell" then
        return SpellIcon(b.spellID) or SpellIcon(SpellIDFromName(b.spell)) or 134400
    elseif b.type == "trinket1" or b.type == "trinket2" then
        return (GetInventoryItemTexture and Call(GetInventoryItemTexture, "player", b.type == "trinket1" and 13 or 14)) or 134400
    end
    return TYPE_ICON[b.type] or 134400
end

-------------------------------------------------------------------------------
-- Spell book / macros (options pickers)
-------------------------------------------------------------------------------
-- active (non-passive) spells for a spec: class line + the spec's line
-- (current spec or an off-spec line of the spell book); 0 = class + current
function CC:SpellbookSpells(specID)
    local SB = C_SpellBook
    local out, seen = {}, {}
    if not (SB and SB.GetNumSpellBookSkillLines and SB.GetSpellBookSkillLineInfo and SB.GetSpellBookItemInfo) then
        return out
    end
    specID = tonumber(specID) or 0
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
    local spellType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
    local cur = self:CurrentSpec()
    local lines = Call(SB.GetNumSpellBookSkillLines) or 0
    for line = 2, lines do   -- 1 = General
        local info = Call(SB.GetSpellBookSkillLineInfo, line)
        if type(info) == "table" and not info.shouldHide then
            local off = tonumber(info.offSpecID)
            local own = tonumber(info.specID)
            local use
            if off and off ~= 0 then
                use = (off == specID)
            elseif own and own ~= 0 then
                use = (specID == 0 or specID == own or specID == cur)
            else
                use = true
            end
            if use then
                local first = (info.itemIndexOffset or 0) + 1
                for slot = first, first + (info.numSpellBookItems or 0) - 1 do
                    local it = Call(SB.GetSpellBookItemInfo, slot, bank)
                    local id = type(it) == "table" and tonumber(it.spellID)
                    if id and not seen[id] and (not spellType or it.itemType == spellType) and not it.isPassive then
                        seen[id] = true
                        out[#out + 1] = { id = id, name = it.name or SpellName(id) or tostring(id), icon = it.iconID or SpellIcon(id) }
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

function CC:Macros()
    local out = {}
    if not (GetNumMacros and GetMacroInfo) then return out end
    local global, char = Call(GetNumMacros)
    local maxAcc = MAX_ACCOUNT_MACROS or 120
    for i = 1, tonumber(global) or 0 do
        local name, icon = Call(GetMacroInfo, i)
        if name then out[#out + 1] = { name = name, icon = icon } end
    end
    for i = maxAcc + 1, maxAcc + (tonumber(char) or 0) do
        local name, icon = Call(GetMacroInfo, i)
        if name then out[#out + 1] = { name = name, icon = icon, char = true } end
    end
    return out
end

-------------------------------------------------------------------------------
-- Compiling bindings into actions
--   entry = { key, p (parsed key), path ("frame"|"hover"), type, ooc,
--             kind = "direct" (action) | "proxy" (target / menu proxy) |
--                    "macro" (lines or body -> text), react, rez, vb }
-------------------------------------------------------------------------------
local function Reaction(b)
    local f, e = b.friendly ~= false, b.enemy ~= false
    if f and e then return nil end
    if f then return "help" end
    if e then return "harm" end
    return false
end

local function UnitCond(react)
    return "@mouseover" .. (react and ("," .. react) or "") .. ",exists,nodead"
end

local function ResolveSpell(b)
    local id = tonumber(b.spellID)
    if not id and type(b.spell) == "string" and b.spell ~= "" then id = SpellIDFromName(b.spell) end
    if id then
        -- the base name follows talent / hero talent / proc overrides
        local name = SpellName(BaseSpell(id)) or SpellName(id)
        if name then return name, id end
    end
    if type(b.spell) == "string" and b.spell ~= "" then return b.spell, id end
end

function CC:IsBindingKnown(b)
    if b.type ~= "spell" then return true end
    local id = tonumber(b.spellID) or SpellIDFromName(b.spell)
    return IsKnown(id)
end

local function CombatRezItem()
    if not (C_Item and C_Item.GetItemCount) then return nil end
    for _, id in ipairs(COMBAT_REZ_ITEMS) do
        local n = Call(C_Item.GetItemCount, id)
        if type(n) == "number" and n > 0 then return id end
    end
end

local function RezLines()
    local kit = REZ[PlayerClass() or ""]
    if not kit then return nil end
    local function K(id) return id and IsKnown(id) and SpellName(id) or nil end
    local ooc = K(kit.group) or K(kit.single)
    local battle = K(kit.battle)
    local out = {}
    if battle then
        out[#out + 1] = { cmd = "/cast", cond = ooc and "@mouseover,help,dead,combat" or "@mouseover,help,dead", arg = battle }
    elseif ooc then
        local item = CombatRezItem()
        if item then out[#out + 1] = { cmd = "/use", cond = "@mouseover,help,dead,combat", arg = "item:" .. item } end
    end
    if ooc then out[#out + 1] = { cmd = "/cast", cond = "@mouseover,help,dead,nocombat", arg = ooc } end
    return (#out > 0) and out or nil
end

-- Singe Magic (imp) is cast through Command Demon while that resolves to
-- it: the only way to reach a sacrificed imp's dispel
local COMMAND_DEMON = 119898
local function ClassSpellName(id, fallback)
    local name = SpellName(id) or fallback
    if id == 89808 and C_Spell and C_Spell.GetOverrideSpell then
        local ov = Call(C_Spell.GetOverrideSpell, COMMAND_DEMON)
        if type(ov) == "number" and ov ~= COMMAND_DEMON and SpellName(ov) == name then
            return SpellName(COMMAND_DEMON) or name
        end
    end
    return name
end

-- one cast line per known class spell of a table (all when none is known:
-- the spell book may lag at login)
local function ClassLines(tbl, cond)
    local list = tbl[PlayerClass() or ""]
    if not list then return nil end
    local known = {}
    for _, e in ipairs(list) do
        if IsKnown(e[1]) then known[#known + 1] = e end
    end
    if #known == 0 then known = list end
    local out, seen = {}, {}
    for _, e in ipairs(known) do
        local name = ClassSpellName(e[1], e[2])
        if not seen[name] then
            seen[name] = true
            out[#out + 1] = { cmd = "/cast", cond = cond, arg = name }
        end
    end
    return out
end

local function DispelLines(cond) return ClassLines(DISPELS, cond) end
local function ExternalLines(cond) return ClassLines(CC.EXTERNALS, cond) end

local function MacroBody(b)
    local text
    if type(b.macroName) == "string" and b.macroName ~= "" then
        local idx = Call(GetMacroIndexByName, b.macroName)
        if not idx or idx == 0 then return nil end
        local _, _, body = Call(GetMacroInfo, idx)
        text = body
    else
        text = b.macroText
    end
    if type(text) ~= "string" then return nil end
    local lines = {}
    for line in (text .. "\n"):gmatch("(.-)\r?\n") do
        line = U.Trim(line)
        -- "#showtooltip" and other meta lines do nothing in macrotext
        if line ~= "" and line:sub(1, 1) ~= "#" then lines[#lines + 1] = line end
    end
    if #lines == 0 then return nil end
    return table.concat(lines, "\n")
end

local function Compile(b, path, p, react)
    local t = b.type or "none"
    local hover = path == "hover"
    local e = { key = p.full, p = p, path = path, type = t, ooc = b.oocOnly and true or false }
    if t == "target" then
        if hover then
            e.kind, e.lines = "macro", { { cmd = "/target", cond = "@mouseover,exists" } }
        elseif p.direct and p.plain and not e.ooc then
            e.kind, e.action = "direct", "target"      -- native plain left click target
        else
            e.kind, e.proxy = "proxy", "target"
        end
    elseif t == "menu" then
        if hover then
            e.kind, e.action = "direct", "togglemenu"  -- action button: not gated
        else
            e.kind, e.proxy = "proxy", "menu"
        end
    elseif t == "focus" or t == "assist" then
        e.kind, e.lines = "macro", { { cmd = "/" .. t, cond = "@mouseover,exists" } }
    elseif t == "none" then
        e.kind, e.action = "direct", "none"
    else
        e.kind = "macro"
        if CC.REACT_TYPES[t] then e.react = react end
        local cond = UnitCond(e.react)
        if t == "spell" then
            local name, id = ResolveSpell(b)
            if not name then return nil end
            if id and (REZ_IDS[id] or REZ_IDS[BaseSpell(id)]) then
                cond, e.react = "@mouseover,help,dead", nil
            end
            e.lines = { { cmd = "/cast", cond = cond, arg = name } }
        elseif t == "item" then
            local slot = tonumber(b.itemSlot)
            local arg = (slot and slot > 0) and tostring(slot) or b.itemName
            if type(arg) ~= "string" or arg == "" then return nil end
            e.lines = { { cmd = "/use", cond = cond, arg = arg } }
        elseif t == "trinket1" or t == "trinket2" then
            e.lines = { { cmd = "/use", cond = cond, arg = (t == "trinket1") and "13" or "14" } }
        elseif t == "dispel" then
            e.lines = DispelLines("@mouseover,help,exists,nodead")
            if not e.lines then return nil end
        elseif t == "external" then
            e.lines = ExternalLines("@mouseover,help,exists,nodead")
            if not e.lines then return nil end
        elseif t == "rez" then
            -- combat resurrection in combat, (mass) resurrection out of it
            e.lines = RezLines()
            if not e.lines then return nil end
        elseif t == "macro" then
            e.body = MacroBody(b)
            if not e.body then return nil end
        else
            return nil
        end
        if b.smartRez and CC.REZ_TYPES[t] then e.rez = RezLines() end
    end
    return e
end

-- a friendly-only and an enemy-only binding on the same key share one macro
local function CanMerge(a, b)
    return a.kind == "macro" and b.kind == "macro" and a.lines and b.lines and not a.body and not b.body
        and a.ooc == b.ooc and a.react and b.react and a.react ~= b.react
end

local function Merge(a, b)
    for _, l in ipairs(b.lines) do a.lines[#a.lines + 1] = l end
    a.rez = a.rez or b.rez
    a.react = nil
    a.merged = true
end

local function Render(e, clears, rez, guard)
    local out = {}
    if e.ooc then out[#out + 1] = "/stopmacro [combat]" end
    -- mouseover keys must not dismount / cast while flying
    if guard and e.guard then out[#out + 1] = e.guard end
    local cleared = {}
    local function Line(l)
        -- clear a waiting spell cursor BEFORE the cast (after it would close
        -- the placement circle of ground spells)
        if clears and (l.cmd == "/cast" or l.cmd == "/use") and not cleared[l.cond] then
            cleared[l.cond] = true
            out[#out + 1] = "/stopspelltarget [" .. l.cond .. "]"
        end
        out[#out + 1] = l.cmd .. " [" .. l.cond .. "]" .. ((l.arg and l.arg ~= "") and (" " .. l.arg) or "")
    end
    if rez and e.rez then
        for _, l in ipairs(e.rez) do Line(l) end
    end
    if e.body then
        if e.react == "help" then out[#out + 1] = "/stopmacro [@mouseover,nohelp]"
        elseif e.react == "harm" then out[#out + 1] = "/stopmacro [@mouseover,noharm]" end
        out[#out + 1] = e.body
    else
        for _, l in ipairs(e.lines or {}) do Line(l) end
    end
    return table.concat(out, "\n")
end

-- 255 bytes of macrotext: drop clears, then resurrection lines, then the
-- mount guard; the binding's own action is never dropped
local ATTEMPTS = { { true, true, true }, { false, true, true }, { false, false, true }, { false, false, false } }
local function Fit(e, clearOn)
    for _, a in ipairs(ATTEMPTS) do
        local text = Render(e, clearOn and a[1], a[2], a[3])
        if #text <= MAX_MACRO then return text end
    end
end
CC.Render, CC.Fit = Render, Fit

-------------------------------------------------------------------------------
-- Active set
-------------------------------------------------------------------------------
function CC:NormalizeKeys()
    local db = self:DB()
    local function Norm(list)
        for _, b in ipairs(type(list) == "table" and list or {}) do
            if type(b) == "table" and type(b.key) == "string" then
                local k = CC.NormalizeKey(b.key)
                if k ~= b.key then b.key = k end
            end
        end
    end
    Norm(db.globals)
    for _, list in pairs(db.specs) do Norm(list) end
end

function CC:BuildPlan()
    local plan = { mouse = {}, keys = {}, hover = {}, wheel = false, dropped = {} }
    if not self:IsActive() then return plan end
    local db = self:DB()
    local hoverOn = db.hover.enabled ~= false
    -- mouseover keys must not dismount / cast while mounted or flying
    local guardLine
    do
        local g = (db.hover.noMounted ~= false and "[mounted]" or "") .. (db.hover.noFlying ~= false and "[flying]" or "")
        if g ~= "" then guardLine = "/stopmacro " .. g end
    end
    local ctx = CC.Context()
    plan.ctx = ctx
    local spec = self:CurrentSpec()
    local taken = { frame = {}, hover = {} }

    local function Add(path, e)
        local cur = taken[path][e.key]
        if cur then
            if CanMerge(cur, e) then Merge(cur, e) end
            return
        end
        taken[path][e.key] = e
        if path == "hover" then
            plan.hover[#plan.hover + 1] = e
        elseif e.p.direct then
            plan.mouse[#plan.mouse + 1] = e
        else
            plan.keys[#plan.keys + 1] = e
        end
    end

    local lists = { spec and db.specs[spec] or {}, db.globals }
    for _, list in ipairs(lists) do
        for _, b in ipairs(type(list) == "table" and list or {}) do
            local gate = type(b) == "table" and b.groupCtx
            if type(b) == "table" and b.enabled ~= false and not (type(gate) == "table" and gate[ctx] == false) then
                local p = CC.ParseKey(b.key)
                local react
                if CC.REACT_TYPES[b.type] then react = Reaction(b) end
                if p and react ~= false and self:IsBindingKnown(b) then
                    local hc = b.hovercast
                    if not hoverOn then hc = false end
                    if p.plain and (p.base == "BUTTON1" or p.base == "BUTTON2") then hc = false end
                    local paths
                    if hc == "both" then paths = { "frame", "hover" }
                    elseif hc then paths = { "hover" }
                    else paths = { "frame" } end
                    for _, path in ipairs(paths) do
                        -- META + mouse button on frames has no click attribute
                        if not (path == "frame" and p.button and p.mods.META) then
                            local e = Compile(b, path, p, react)
                            if e then
                                if path == "hover" then e.guard = guardLine end
                                Add(path, e)
                            end
                        end
                    end
                end
            end
        end
    end

    local clearOn = db.clearTargeting ~= false
    local function Finish(list, prefix)
        local out = {}
        for _, e in ipairs(list) do
            if e.kind == "macro" then e.text = Fit(e, clearOn) end
            if e.kind ~= "macro" or e.text then
                out[#out + 1] = e
            else
                plan.dropped[#plan.dropped + 1] = e.key
            end
        end
        for i, e in ipairs(out) do
            if prefix then e.vb = prefix .. i end
        end
        return out
    end
    plan.mouse = Finish(plan.mouse)
    plan.keys = Finish(plan.keys, VB_FRAME)
    plan.hover = Finish(plan.hover, VB_HOVER)
    for _, e in ipairs(plan.keys) do
        if e.p.wheel then plan.wheel = true end
    end
    return plan
end

local function PlanSig(plan)
    local parts = {}
    for _, list in ipairs({ plan.mouse, plan.keys, plan.hover }) do
        for _, e in ipairs(list) do
            parts[#parts + 1] = table.concat({ e.key, e.path, e.kind, tostring(e.action or e.proxy or e.text),
                tostring(e.ooc), tostring(e.vb) }, "\30")
        end
    end
    return table.concat(parts, "\31")
end

-------------------------------------------------------------------------------
-- Frame state (weak; never written onto frames)
-------------------------------------------------------------------------------
local state = U.WeakTable()      -- [frame] = { written, orig, clicks, wheel, ... }
local reg = U.WeakTable()        -- [frame] = true while our attributes are on it
local external = U.WeakTable()   -- frames handed in through ClickCastFrames
local blizz = U.WeakTable()      -- Blizzard unit frames (allFrames)
local pending = U.WeakTable()    -- [frame] = true (register) / false (release)
CC.registered = reg

local function State(frame)
    local st = state[frame]
    if not st then
        st = { written = {}, orig = {} }
        state[frame] = st
    end
    return st
end

-- set wanted attributes; names written before but no longer wanted get
-- their original value back
local function WriteAttrs(frame, st, A)
    for name in pairs(st.written) do
        if A[name] == nil then
            local o = st.orig[name]
            if frame:GetAttribute(name) ~= o then frame:SetAttribute(name, o) end
            st.written[name] = nil
            st.orig[name] = nil
        end
    end
    for name, v in pairs(A) do
        if not st.written[name] then
            st.written[name] = true
            st.orig[name] = frame:GetAttribute(name)
        end
        if frame:GetAttribute(name) ~= v then frame:SetAttribute(name, v) end
    end
end
CC.WriteAttrs = WriteAttrs

local function Usable(f)
    if type(f) ~= "table" or type(f.GetAttribute) ~= "function" or type(f.SetAttribute) ~= "function" then return false end
    if f.IsForbidden and f:IsForbidden() then return false end
    local name = f.GetName and f:GetName()
    if name and name:find("^NamePlate") then return false end
    return true
end

-- parked Blizzard frames (Disposal.lua) are skipped
local function Parked(f)
    local hidden = _G.GravityUI_PRHiddenParent
    if not hidden or not f.GetParent then return false end
    local p, n = f:GetParent(), 0
    while p and n < 8 do
        if p == hidden then return true end
        p = p.GetParent and p:GetParent()
        n = n + 1
    end
    return false
end

-- header buttons of oUF run clickcast_onenter / _onleave themselves
local function NativeSnippets(frame)
    local a = frame:GetAttribute("_onenter")
    return type(a) == "string" and a:find("clickcast_onenter", 1, true) ~= nil
end

-------------------------------------------------------------------------------
-- Secure objects
-------------------------------------------------------------------------------
local WRAP_ENTER = [[if self:GetAttribute("gravcc_on") then self:RunAttribute("gravcc_onenter") end]]
local WRAP_LEAVE = [[if self:GetAttribute("gravcc_on") then self:RunAttribute("gravcc_onleave") end]]

-- "off" is ignored while the last hovered frame is still under the mouse
-- (mouseover flickers on some units); the frame's leave snippet re-checks
local HEADER_STATE = [[
if newstate == "on" then
    self:RunAttribute("gravcc_hover_on")
else
    local f = self:GetAttribute("gravcc_hovered")
    if not (f and f:IsUnderMouse(true)) then
        self:ClearBindings()
    end
end
]]
local HEADER_CHECK = [[
if self:GetAttribute("state-gravcc") ~= "on" then
    self:ClearBindings()
end
]]

local function ActionButton(name)
    local b = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
    b:SetSize(1, 1)
    -- on screen (menus may anchor to it), but invisible and click-through
    b:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    b:SetAlpha(0)
    b:EnableMouse(false)
    -- action buttons act on the stroke the ActionButtonUseKeyDown CVar picks
    b:RegisterForClicks("AnyUp", "AnyDown")
    return b
end

function CC:CreateObjects()
    if self.header then return end
    local h = CreateFrame("Frame", HEADER_NAME, UIParent, "SecureHandlerStateTemplate")
    h:SetAttribute("gravcc_hover_on", "")
    h:SetAttribute("gravcc_hover_check", HEADER_CHECK)
    h:SetAttribute("_onstate-gravcc", HEADER_STATE)
    self.header = h
    self.hoverBtn = ActionButton(HOVER_NAME)
    self.bindProxy = ActionButton(PROXY_NAME)
end

-- child SecureActionButton for target / menu, reached by "/click <name>"
local proxyCount = 0
local function Proxy(frame, which)
    local st = State(frame)
    local key = (which == "menu") and "menuProxy" or "targetProxy"
    if st[key] then return st[key] end
    proxyCount = proxyCount + 1
    local p = CreateFrame("Button", "GravityUI_CC" .. ((which == "menu") and "Menu" or "Target") .. proxyCount,
        frame, "SecureActionButtonTemplate")
    p:SetSize(1, 1)
    p:SetPoint("TOPLEFT")
    p:SetAlpha(0)
    p:EnableMouse(false)
    p:RegisterForClicks("AnyUp")
    p:SetAttribute("useparent-unit", true)
    -- "/click" sends an up-click: never skip it because of the key-down CVar
    p:SetAttribute("useOnKeyDown", false)
    if which == "menu" then
        p:SetAttribute("type", "togglemenu")
    else
        p:SetAttribute("type", "target")
        p:SetAttribute("useparent-unitsuffix", true)
        p:SetAttribute("useparent-toggleForVehicle", true)
    end
    st[key] = p
    return p
end

local function ProxyMacro(frame, which, ooc)
    local t = "/click " .. Proxy(frame, which):GetName()
    if ooc then t = "/stopmacro [combat]\n" .. t end
    return t
end

local function SetAction(A, typeAttr, textAttr, frame, e)
    if e.kind == "direct" then
        A[typeAttr] = e.action
    elseif e.kind == "proxy" then
        A[typeAttr] = "macro"
        A[textAttr] = ProxyMacro(frame, e.proxy, e.ooc)
    else
        A[typeAttr] = "macro"
        A[textAttr] = e.text
    end
end

-------------------------------------------------------------------------------
-- Frame attributes
-------------------------------------------------------------------------------
local function Snippets(frame, plan)
    local enter, leave = {}, {}
    local hover = #plan.hover > 0
    if #plan.keys == 0 and not hover then return nil end
    if hover then
        enter[#enter + 1] = 'local h = self:GetFrameRef("gravcc_header")'
        enter[#enter + 1] = 'if h then h:SetAttribute("gravcc_hovered", self) h:RunAttribute("gravcc_hover_on") end'
    end
    if #plan.keys > 0 then
        local target = frame:GetName()
        if not target then
            -- unnamed frames cannot be clicked by a binding: named proxy
            -- with the frame's unit
            enter[#enter + 1] = 'local p = self:GetFrameRef("gravcc_proxy")'
            enter[#enter + 1] = 'if p then p:SetAttribute("unit", self:GetAttribute("unit")) end'
            target = PROXY_NAME
        end
        for _, e in ipairs(plan.keys) do
            enter[#enter + 1] = ("self:SetBindingClick(true, %q, %q, %q)"):format(e.key, target, e.vb)
        end
        leave[#leave + 1] = "self:ClearBindings()"
    end
    if hover then
        leave[#leave + 1] = 'local h = self:GetFrameRef("gravcc_header")'
        leave[#leave + 1] = 'if h then h:SetAttribute("gravcc_hovered", nil) h:RunAttribute("gravcc_hover_check") end'
    end
    return table.concat(enter, "\n"), table.concat(leave, "\n")
end
CC.Snippets = Snippets

function CC:FrameAttributes(frame, plan, owned)
    local A = {}
    local plain = {}
    for _, e in ipairs(plan.mouse) do
        if e.p.plain then plain[e.p.button] = e end
    end
    local p1, p2 = plain[1], plain[2]
    local target1 = p1 and p1.type == "target" and p1.kind == "direct"
    local menu2 = p2 and p2.type == "menu" and not p2.ooc
    -- foreign frames keep their own plain left-click target / right-click menu
    local native1 = not owned and target1
    local native2 = not owned and menu2

    for _, e in ipairs(plan.mouse) do
        local n = e.p.button
        local skip = (e.p.plain and n == 1 and native1) or (e.p.plain and n == 2 and native2)
        if not skip then
            SetAction(A, e.p.prefix .. "type" .. n, e.p.prefix .. "macrotext" .. n, frame, e)
        end
    end
    -- unbound defaults: "none" (nil would fall back to the * wildcards);
    -- modified clicks without a binding keep target / menu only when the
    -- plain click does the same
    if not native1 then
        if not p1 then A.type1 = "none" end
        if target1 then
            A["*type1"] = "macro"
            A["*macrotext1"] = ProxyMacro(frame, "target")
        else
            A["*type1"] = "none"
        end
    end
    if not native2 then
        if not p2 then A.type2 = "none" end
        if menu2 then
            A["*type2"] = "macro"
            A["*macrotext2"] = ProxyMacro(frame, "menu")
        else
            A["*type2"] = "none"
        end
    end

    for _, e in ipairs(plan.keys) do
        SetAction(A, "*type-" .. e.vb, "*macrotext-" .. e.vb, frame, e)
    end

    local enter, leave = Snippets(frame, plan)
    if enter then
        if NativeSnippets(frame) then
            A.clickcast_onenter = enter
            A.clickcast_onleave = leave
        else
            A.gravcc_onenter = enter
            A.gravcc_onleave = leave
            A.gravcc_on = true
        end
    end
    return A
end

function CC:ApplyFrame(frame, plan)
    if not Usable(frame) or not self.header then return end
    if InCombatLockdown() then
        self:QueueFrame(frame, true)
        return
    end
    local st = State(frame)
    local owned = PR.frames[frame] ~= nil
    if not st.ref then
        SecureHandlerSetFrameRef(frame, "gravcc_header", self.header)
        if not frame:GetName() then SecureHandlerSetFrameRef(frame, "gravcc_proxy", self.bindProxy) end
        st.ref = true
    end
    if not st.wrapped and not NativeSnippets(frame) then
        SecureHandlerWrapScript(frame, "OnEnter", self.header, WRAP_ENTER)
        SecureHandlerWrapScript(frame, "OnLeave", self.header, WRAP_LEAVE)
        st.wrapped = true
    end
    WriteAttrs(frame, st, self:FrameAttributes(frame, plan or self.plan, owned))
    local clicks = self:DB().downClick and "AnyDown" or "AnyUp"
    if st.clicks ~= clicks then
        frame:RegisterForClicks(clicks)
        st.clicks = clicks
    end
    if (plan or self.plan).wheel then
        if not st.wheel and frame.EnableMouseWheel then
            frame:EnableMouseWheel(true)
            st.wheel = true
        end
    elseif st.wheel then
        frame:EnableMouseWheel(false)
        st.wheel = nil
    end
    reg[frame] = true
end

-- every attribute back to its original value (right click never stays broken)
function CC:RestoreFrame(frame)
    local st = state[frame]
    if not st or not Usable(frame) then
        reg[frame] = nil
        return
    end
    if InCombatLockdown() then
        self:QueueFrame(frame, false)
        return
    end
    reg[frame] = nil
    WriteAttrs(frame, st, {})
    if st.clicks then
        frame:RegisterForClicks("AnyUp")
        st.clicks = nil
    end
    if st.wheel then
        frame:EnableMouseWheel(false)
        st.wheel = nil
    end
    ClearOverrideBindings(frame)
end

-------------------------------------------------------------------------------
-- Mouseover button / bind proxy
-------------------------------------------------------------------------------
-- attributes of a SecureActionButton for a list of virtual-button entries
-- (no unit-button gating here: target / menu are plain actions)
local function ActionButtonAttrs(list, unit)
    local A, D = {}, {}
    for _, e in ipairs(list) do
        local ta = "*type-" .. e.vb
        if unit then A["*unit-" .. e.vb] = unit end
        local action
        if e.kind == "direct" then action = e.action
        elseif e.kind == "proxy" then action = (e.proxy == "menu") and "togglemenu" or "target" end
        if action then
            -- target / menu have no macro conditional: attribute driver
            if e.ooc and action ~= "none" then D[ta] = "[combat] none; " .. action
            else A[ta] = action end
        else
            A[ta] = "macro"
            A["*macrotext-" .. e.vb] = e.text
        end
    end
    return A, D
end

local function ApplyButton(btn, A, D)
    local st = State(btn)
    for attr in pairs(st.drivers or {}) do
        UnregisterAttributeDriver(btn, attr)
        btn:SetAttribute(attr, nil)
    end
    st.drivers = {}
    WriteAttrs(btn, st, A)
    for attr, cond in pairs(D) do
        RegisterAttributeDriver(btn, attr, cond)
        st.drivers[attr] = true
    end
end

function CC:ApplyHover(plan)
    local h = self.header
    -- one owner for every mouseover override: a full clear never leaves
    -- stuck keys
    ClearOverrideBindings(h)
    local A, D = ActionButtonAttrs(plan.hover, "mouseover")
    ApplyButton(self.hoverBtn, A, D)
    local on = {}
    for _, e in ipairs(plan.hover) do
        on[#on + 1] = ("self:SetBindingClick(false, %q, %q, %q)"):format(e.key, HOVER_NAME, e.vb)
    end
    h:SetAttribute("gravcc_hover_on", table.concat(on, "\n"))
    UnregisterStateDriver(h, "gravcc")
    -- reset, so a rebuild while hovering delivers "on" again
    h:SetAttribute("state-gravcc", nil)
    if #on > 0 then
        RegisterStateDriver(h, "gravcc", "[@mouseover,exists] on; off")
    end
end

-------------------------------------------------------------------------------
-- ClickCastFrames registry (Clique protocol)
-------------------------------------------------------------------------------
local registry

function CC:InstallRegistry()
    if registry and _G.ClickCastFrames == registry then return end
    local old = _G.ClickCastFrames
    registry = setmetatable({}, {
        __index = function(_, f) return external[f] end,
        __newindex = function(_, f, v)
            if type(f) ~= "table" then return end
            external[f] = v and true or nil
            CC:OnExternalFrame(f, v and true or false)
        end,
    })
    if type(old) == "table" and old ~= registry then
        for f, v in pairs(old) do
            if v and type(f) == "table" then external[f] = true end
        end
    end
    _G.ClickCastFrames = registry
end

-- back to a plain table (another click caster may take over)
function CC:RestoreRegistry()
    if not registry then return end
    if _G.ClickCastFrames == registry then
        local t = {}
        for f in pairs(external) do t[f] = true end
        for f in pairs(PR.frames) do t[f] = true end
        _G.ClickCastFrames = t
    end
    registry = nil
end

function CC:OnExternalFrame(f, on)
    if not self:IsActive() then return end
    if on then
        if self:DB().allFrames or PR.frames[f] then self:QueueFrame(f, true) end
    elseif not PR.frames[f] then
        self:QueueFrame(f, false)
    end
end

-------------------------------------------------------------------------------
-- Blizzard unit frames
-------------------------------------------------------------------------------
local BLIZZ_NAMES = { "PlayerFrame", "PetFrame", "TargetFrame", "TargetFrameToT", "FocusFrame", "FocusFrameToT" }
for i = 1, 5 do
    BLIZZ_NAMES[#BLIZZ_NAMES + 1] = "Boss" .. i .. "TargetFrame"
    BLIZZ_NAMES[#BLIZZ_NAMES + 1] = "CompactPartyFrameMember" .. i
end
for i = 1, 40 do BLIZZ_NAMES[#BLIZZ_NAMES + 1] = "CompactRaidFrame" .. i end
for g = 1, 8 do
    for m = 1, 5 do BLIZZ_NAMES[#BLIZZ_NAMES + 1] = "CompactRaidGroup" .. g .. "Member" .. m end
end

local function AddBlizz(f)
    if f and Usable(f) and not Parked(f) and not PR.frames[f] then
        blizz[f] = true
        return true
    end
end

function CC:ScanBlizzard()
    for _, n in ipairs(BLIZZ_NAMES) do AddBlizz(_G[n]) end
    local pf = _G.PartyFrame
    local pool = type(pf) == "table" and pf.PartyMemberFramePool
    if type(pool) == "table" and pool.EnumerateActive then
        for f in pool:EnumerateActive() do
            AddBlizz(f)
            if type(f) == "table" then AddBlizz(f.PetFrame) end
        end
    end
    if not self.cufHooked and type(_G.CompactUnitFrame_SetUpFrame) == "function" then
        self.cufHooked = true
        hooksecurefunc("CompactUnitFrame_SetUpFrame", function(frame) CC:OnCompactFrame(frame) end)
    end
end

-- runs inside Blizzard's setup: only remember the frame, work happens later
function CC:OnCompactFrame(frame)
    if not self.inited or not self:IsActive() or not self:DB().allFrames then return end
    if AddBlizz(frame) then self:QueueFrame(frame, true) end
end

-------------------------------------------------------------------------------
-- Queue (frames registered in combat or from foreign call stacks)
-------------------------------------------------------------------------------
local flushScheduled = false

function CC:QueueFrame(frame, add)
    pending[frame] = add and true or false
    if flushScheduled then return end
    flushScheduled = true
    C_Timer.After(0, function()
        flushScheduled = false
        GUI:RunOOC(function() CC:FlushQueue() end, "pr-clickcast-reg")
    end)
end

function CC:IsCandidate(f)
    if PR.frames[f] then return true end
    if not self:DB().allFrames then return false end
    return (external[f] or blizz[f]) and true or false
end

function CC:FlushQueue()
    if InCombatLockdown() then
        GUI:RunOOC(function() CC:FlushQueue() end, "pr-clickcast-reg")
        return
    end
    local list = {}
    for f, add in pairs(pending) do list[f] = add end
    wipe(pending)
    local active = self:IsActive()
    for f, add in pairs(list) do
        if add and active and self:IsCandidate(f) then
            if self.header and self.plan then PR:Step(self.ApplyFrame, self, f, self.plan) end
        elseif reg[f] or (not add and state[f]) then
            PR:Step(self.RestoreFrame, self, f)
        end
    end
end

-------------------------------------------------------------------------------
-- Apply
-------------------------------------------------------------------------------
function CC:Apply()
    if not self.inited then return end
    GUI:RunOOC(function() CC:DoApply() end, "pr-clickcast")
end

function CC:DoApply()
    if InCombatLockdown() then
        self:Apply()
        return
    end
    if not self:IsActive() then
        self:Deactivate()
        return
    end
    local db = self:DB()
    self:CreateObjects()
    self:InstallRegistry()
    self:NormalizeKeys()
    local plan = self:BuildPlan()
    self.plan, self.planSig = plan, PlanSig(plan)
    self.ctx = plan.ctx
    if #plan.dropped > 0 then
        local msg = table.concat(plan.dropped, ", ")
        if msg ~= self.lastDropped then
            self.lastDropped = msg
            PR:Print("Click casting: macro text longer than 255 characters, binding skipped: " .. msg)
        end
    end
    if db.allFrames then self:ScanBlizzard() end

    local want = {}
    for f in pairs(PR.frames) do want[f] = true end
    if db.allFrames then
        for f in pairs(external) do want[f] = true end
        for f in pairs(blizz) do want[f] = true end
    end
    for f in pairs(reg) do
        if not want[f] then PR:Step(self.RestoreFrame, self, f) end
    end
    for f in pairs(want) do PR:Step(self.ApplyFrame, self, f, plan) end
    ApplyButton(self.bindProxy, ActionButtonAttrs(plan.keys))
    PR:Step(self.ApplyHover, self, plan)
    self.applied = true
    GUI:NotifySettingsChanged()
end

-- click casting off: every frame back to its own attributes
function CC:Deactivate()
    for f in pairs(reg) do PR:Step(self.RestoreFrame, self, f) end
    if self.header then
        UnregisterStateDriver(self.header, "gravcc")
        self.header:SetAttribute("gravcc_hover_on", "")
        self.header:SetAttribute("state-gravcc", nil)
        ClearOverrideBindings(self.header)
        ApplyButton(self.hoverBtn, {}, {})
        ApplyButton(self.bindProxy, {}, {})
    end
    self:RestoreRegistry()
    self.plan, self.planSig = nil, nil
    if self.applied then
        self.applied = nil
        GUI:NotifySettingsChanged()
    end
end

-- spells / talents / macros / bags changed: re-apply only when the result
-- differs (SPELLS_CHANGED fires often)
function CC:CheckChanged()
    if not self.inited or not self:IsActive() then return end
    if PlanSig(self:BuildPlan()) ~= self.planSig then self:Apply() end
end

-- group / zone changes: only a different content context matters
function CC:CheckContext()
    if not self.inited or not self:IsActive() then return end
    local c = CC.Context()
    if c ~= self.ctx then
        self.ctx = c
        self:CheckChanged()
    end
end

-- quickbind: set a key in a list (an existing frame binding on that key is
-- replaced, otherwise a new row is added); fields = type, spellID, ...
function CC:BindKey(specID, key, fields)
    key = CC.NormalizeKey(key)
    if not key then return end
    local list = self:BindingsForSpec(specID)
    local target
    for _, b in ipairs(list) do
        if type(b) == "table" and b.key == key and b.hovercast ~= true then target = b break end
    end
    if not target then
        target = CC.NewBinding({ key = key })
        list[#list + 1] = target
    end
    for _, k in ipairs({ "spell", "spellID", "macroName", "macroText", "itemSlot", "itemName" }) do target[k] = nil end
    for k, v in pairs(fields or {}) do target[k] = v end
    target.enabled = true
    self:Apply()
    return target
end

-- remove every binding of a key from a list
function CC:UnbindKey(specID, key)
    key = CC.NormalizeKey(key)
    local list = self:BindingsForSpec(specID)
    local n = 0
    for i = #list, 1, -1 do
        if type(list[i]) == "table" and list[i].key == key then
            table.remove(list, i)
            n = n + 1
        end
    end
    if n > 0 then self:Apply() end
    return n
end

-- frames quickbind may cover: our group buttons + everything registered
function CC:QuickbindFrames()
    local out = {}
    for f in pairs(PR.frames) do out[f] = true end
    for f in pairs(reg) do out[f] = true end
    return out
end

-- numbers for the options page
function CC:Status()
    local plan = self.plan
    local n = 0
    for _ in pairs(reg) do n = n + 1 end
    return {
        active = self:IsActive(), clique = self:CliqueLoaded(), frames = n,
        mouse = plan and #plan.mouse or 0, keys = plan and #plan.keys or 0, hover = plan and #plan.hover or 0,
        spec = self:CurrentSpec(),
    }
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
-- spec data can lag at login; PLAYER_SPECIALIZATION_CHANGED does not fire
function CC:OnEnteringWorld()
    if self.specPoll then self.specPoll:Cancel() end
    local tries = 0
    local function Try()
        tries = tries + 1
        if CC:CurrentSpec() or tries >= 20 then
            CC.specPoll = nil
            CC:Apply()
            return
        end
        CC.specPoll = C_Timer.NewTimer(0.25, Try)
    end
    Try()
end

function CC:Init()
    if self.inited then return end
    self.inited = true
    local db = self:DB()
    GUI:RegisterEvent("PLAYER_ENTERING_WORLD", CC, function() CC:OnEnteringWorld() end)
    GUI:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", CC, function() CC:Apply() end, "player")
    -- bursts (SPELLS_CHANGED, bag updates while looting) build the plan once
    -- per frame instead of once per event
    local checkPending = false
    local function RunCheck()
        checkPending = false
        CC:CheckChanged()
    end
    local function QueueCheck()
        if checkPending then return end
        checkPending = true
        C_Timer.After(0, RunCheck)
    end
    GUI:RegisterEvent("SPELLS_CHANGED", CC, QueueCheck)
    GUI:RegisterEvent("UPDATE_MACROS", CC, QueueCheck)
    GUI:RegisterEvent("BAG_UPDATE_DELAYED", CC, QueueCheck)
    GUI:RegisterEvent("GROUP_ROSTER_UPDATE", CC, function() CC:CheckContext() end)
    GUI:RegisterEvent("ZONE_CHANGED_NEW_AREA", CC, function() CC:CheckContext() end)
    -- Command Demon follows the active / sacrificed demon
    GUI:RegisterUnitEvent("UNIT_PET", CC, QueueCheck, "player")
    if db.enabled and self:CliqueLoaded() then
        PR:Print("Click casting stays off while Clique is loaded.")
    end
    self:Apply()
end

-- new group buttons (header children are styled when they are created)
PR:AddHook("style", function(frame)
    if CC.inited and CC:IsActive() then CC:QueueFrame(frame, true) end
end)

-- start after the module enabled (frames exist or are queued by then)
local baseEnable = PR.OnEnable
function PR:OnEnable(...)
    if baseEnable then baseEnable(self, ...) end
    CC:Init()
end
