-------------------------------------------------------------------------------
-- GravityUI v2 - Party & Raid: auras
--
-- Every aura on a group button is rendered by the client's aura containers
-- (oUF frame:CreateAurasElement): we declare filters (filter tokens +
-- candidate filters) and decorate the buttons while the client creates them;
-- matching, sorting, layout, swipe, duration, stacks and the dispel type
-- border all happen in the client, so secret aura data never reaches Lua.
--
-- Rules this file follows:
--   * engine buttons are only touched inside their creation callback
--     (PostCreateButton / initializeFrame); afterwards only our own children
--   * no scripts on engine buttons, nothing is ever anchored TO a container
--   * groups are add-only and costly: containers are rebuilt (debounced, out
--     of combat) when a structural setting changed (signature per layout)
--   * groups exist only on buttons that hold a unit; they are declared
--     through a sliced build queue (time budget per frame)
--   * every engine call is protected (PR:Step / pcall)
--
-- Per button (layout tables party / raid -> auras):
--   debuffs     main debuff row (mode all / raid / dispellable / custom),
--               optional crowd control group leading the row
--   bigDebuffs  boss / important (/ crowd control) debuffs, bigger icons;
--               "exclusive" removes them from the main row (negation chain)
--   buffs       simple buff row (own / raid / all)
--   private     Blizzard private auras (oUF PrivateAuras element)
-- Shared (profile.partyraid):
--   indicators  buff manager: indicators fed by spell ID lists, per spec,
--               types icon / square / bar / healthcolor / border
--   missingBuffs  raid buffs a member lacks (Lua scan, only while aura data
--               is not secret, i.e. out of restricted content / combat)
-- Preview frames get static fake icons laid out with the same geometry.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
if not PR then return end
local T = GUI.Theme
local U = GUI.Utils

local issecretvalue = PR.issecretvalue or function() return false end
local Plain = PR.Plain

local AU = { gen = 1 }       -- internal state (never written onto frames)
PR.AurasState = AU

-- frame levels relative to the unit button (Style.lua: health 1, absorb 3,
-- dispel 4, border 8, text 10, icons 12, highlight 14)
local LVL_AURA, LVL_MISSING, LVL_BORDER = 11, 12, 8

-------------------------------------------------------------------------------
-- Data
-------------------------------------------------------------------------------
-- Sated / Exhaustion / Temporal Displacement / Fatigued etc.
local SATED = { 57723, 57724, 80354, 95809, 160455, 264689, 390435 }
PR.SATED_IDS = SATED

PR.CLASS_SPECS = {
    WARRIOR = { 71, 72, 73 }, PALADIN = { 65, 66, 70 }, HUNTER = { 253, 254, 255 },
    ROGUE = { 259, 260, 261 }, PRIEST = { 256, 257, 258 }, DEATHKNIGHT = { 250, 251, 252 },
    SHAMAN = { 262, 263, 264 }, MAGE = { 62, 63, 64 }, WARLOCK = { 265, 266, 267 },
    MONK = { 268, 270, 269 }, DRUID = { 102, 103, 104, 105 }, DEMONHUNTER = { 577, 581, 1480 },
    EVOKER = { 1467, 1468, 1473 },
}

local SPEC_NAMES = {
    [105] = "Restoration Druid", [256] = "Discipline Priest", [257] = "Holy Priest",
    [270] = "Mistweaver Monk", [264] = "Restoration Shaman", [65] = "Holy Paladin",
    [1468] = "Preservation Evoker", [1473] = "Augmentation Evoker",
}

-- starter indicators (seeded once per profile)
local SEED_HOTS = {
    { 105,  { 774, 33763, 8936, 48438, 155777 } },          -- Rejuvenation, Lifebloom, Regrowth, Wild Growth, Germination
    { 256,  { 194384, 17, 41635 } },                         -- Atonement, Power Word: Shield, Prayer of Mending
    { 257,  { 139, 41635, 77489, 17 } },                     -- Renew, Prayer of Mending, Echo of Light, Power Word: Shield
    { 270,  { 119611, 124682 } },                            -- Renewing Mist, Enveloping Mist
    { 264,  { 61295, 974, 383648 } },                        -- Riptide, Earth Shield (+ talent variant)
    { 65,   { 53563, 156910, 287280 } },                     -- Beacon of Light, Beacon of Faith, Glimmer of Light
    { 1468, { 364343, 366155, 355941 } },                    -- Echo, Reversion, Dream Breath
    { 1473, { 410089, 395152 } },                            -- Prescience, Ebon Might
}
local SEED_DEFENSIVES = {
    33206, 47788, 102342, 116849, 1022, 6940, 357170, 10060, 45438, 642, 31821, 48707, 48792, 61336,
    871, 115203, 104773, 196555, 198589, 264735, 5277, 31224, 47585, 108271, 363916, 22812, 31850, 86659,
}

-- raid buffs (class that provides it -> buff spell)
local RAID_BUFFS = {
    { class = "PRIEST",  spell = 21562 },    -- Power Word: Fortitude
    { class = "MAGE",    spell = 1459 },     -- Arcane Intellect
    { class = "DRUID",   spell = 1126 },     -- Mark of the Wild
    { class = "WARRIOR", spell = 6673 },     -- Battle Shout
    { class = "SHAMAN",  spell = 462854 },   -- Skyfury
    { class = "EVOKER",  spell = 381748 },   -- Blessing of the Bronze
}
PR.RAID_BUFFS = RAID_BUFFS

-------------------------------------------------------------------------------
-- Defaults (lists stay empty here: starter indicators are seeded in code)
-------------------------------------------------------------------------------
local function DurationOpts(text, size)
    return { swipe = true, text = text, size = size, font = "", outline = "global" }
end
local function StackOpts(show, size)
    return { show = show, size = size, font = "", outline = "global" }
end

local function AuraDefaults(kind)
    local raid = kind == "raid"
    return {
        debuffs = {
            enabled = true,
            mode = "all",                -- all | raid | dispellable | custom
            categories = { boss = true, important = true, role = false, cc = true, raid = false,
                           raidcombat = false, dispel = true, castbyme = false, nonplayer = false },
            ccFirst = true,              -- crowd control group leads the row (not custom)
            hideLust = true,
            onlyDuration = false,
            maxDuration = 0,             -- seconds, 0 = off
            point = "BOTTOMRIGHT", x = -2, y = 2, growth = "LEFT", perRow = 0,
            size = raid and 16 or 20, spacing = 1, max = raid and 3 or 4,
            duration = DurationOpts(false, 8),
            stacks = StackOpts(true, 9),
            border = { size = 1, color = { 0, 0, 0 } },
            dispelBorder = true,
            tooltip = "ooc",             -- always | ooc | never
        },
        bigDebuffs = {
            enabled = true,
            categories = { boss = true, important = true, cc = false },
            exclusive = true,            -- not shown in the main row as well
            point = "CENTER", x = 0, y = 0, growth = "CENTER", perRow = 0,
            size = raid and 20 or 24, spacing = 2, max = 2,
            duration = DurationOpts(false, 9),
            stacks = StackOpts(true, 10),
            border = { size = 1, color = { 0, 0, 0 } },
            dispelBorder = true,
            tooltip = "ooc",
        },
        private = {
            enabled = true,
            point = "RIGHT", x = -2, y = 4, growth = "LEFT",
            size = raid and 18 or 22, num = 2, spacing = 2,
            countdown = false,           -- numbers on the private aura icons
            cooldown = true,             -- swipe on the private aura icons
        },
        buffs = {
            enabled = false,
            filter = "own",              -- own | raid | all
            hideIndicatorSpells = true,  -- spells of buff indicators are left out
            point = "TOPRIGHT", x = -2, y = -2, growth = "LEFT", perRow = 0,
            size = raid and 12 or 14, spacing = 1, max = 4,
            duration = DurationOpts(false, 7),
            stacks = StackOpts(true, 8),
            border = { size = 1, color = { 0, 0, 0 } },
            tooltip = "ooc",
        },
    }
end
PR.AuraDefaults = AuraDefaults

local D = PR.DEFAULTS
if D then
    if D.party then D.party.auras = AuraDefaults("party") end
    if D.raid then D.raid.auras = AuraDefaults("raid") end
    D.indicators = { list = {}, nextId = 1, seeded = false }
    D.missingBuffs = { enabled = false, onlyMine = true, size = 14, point = "TOPRIGHT", x = -2, y = -2,
                       outOfCombatOnly = true }
end

-- one indicator (filled into every saved indicator by the validation)
local IND_DEFAULTS = {
    id = 0, name = "New Indicator", enabled = true,
    showIn = "both",                     -- both | party | raid
    specs = {},                          -- [specID] = true, empty = every spec
    type = "icon",                       -- icon | square | bar | healthcolor | border
    spells = {},
    ownOnly = true,
    point = "TOPLEFT", x = 2, y = -2, growth = "RIGHT", perRow = 0,
    size = 14, spacing = 1, max = 3,
    color = { 0.05, 0.82, 0.62, 1 },
    barWidth = 30, barHeight = 4, orientation = "HORIZONTAL",
    borderSize = 2,
    swipe = true,
    iconBorder = { size = 1, color = { 0, 0, 0 } },
    duration = { text = false, size = 8, font = "", outline = "global" },
    stacks = { show = true, size = 8, font = "", outline = "global" },
}
PR.INDICATOR_DEFAULTS = IND_DEFAULTS

-------------------------------------------------------------------------------
-- Small helpers
-------------------------------------------------------------------------------
local function Set(list)
    local s = {}
    for _, id in ipairs(list or {}) do s[id] = true end
    return s
end

local function Copy(t) return U.DeepCopy(t) end

local function NoMouse(button)
    if button.EnableMouse then pcall(button.EnableMouse, button, false) end
    if button.SetMouseMotionEnabled then pcall(button.SetMouseMotionEnabled, button, false) end
    if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
end

local function SpellName(id)
    local n = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    if n and not issecretvalue(n) then return n end
end

local function SpellIcon(id)
    local t = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
    return t or 134400
end
PR.AuraSpellIcon = SpellIcon

-- aura text font: per-text font / outline, else module font; outlined by default
local function AuraFont(fs, cfg, size)
    cfg = cfg or {}
    local face = (cfg.font and cfg.font ~= "") and cfg.font or PR:G().font
    T:ApplyFont(fs, size or cfg.size or 9, T:OutlineFlag(cfg.outline, "OUTLINE"), nil,
        (face and face ~= "") and face or nil)
end

-- player specialization ID (nil while unknown)
function PR:CurrentSpecID()
    local idx
    if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then
        idx = C_SpecializationInfo.GetSpecialization()
    elseif GetSpecialization then
        idx = GetSpecialization()
    end
    if not idx or idx == 0 then return nil end
    local id
    if C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo then
        id = C_SpecializationInfo.GetSpecializationInfo(idx)
    elseif GetSpecializationInfo then
        id = GetSpecializationInfo(idx)
    end
    if type(id) ~= "number" or id == 0 then return nil end
    return id
end

function PR:SpecLabel(id)
    if SPEC_NAMES[id] then return SPEC_NAMES[id] end
    if GetSpecializationInfoByID then
        local _, name, _, _, _, classFile = GetSpecializationInfoByID(id)
        if name then
            local cls = classFile and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile]
            return cls and (name .. " " .. cls) or name
        end
    end
    return "Spec " .. tostring(id)
end

-------------------------------------------------------------------------------
-- Indicator storage (shared, profile.partyraid.indicators)
-------------------------------------------------------------------------------
local validated = setmetatable({}, { __mode = "k" })

local function NewIndicator(t, o)
    local ind = Copy(IND_DEFAULTS)
    for k, v in pairs(o or {}) do ind[k] = Copy(v) end
    ind.id = t.nextId
    t.nextId = t.nextId + 1
    t.list[#t.list + 1] = ind
    return ind
end

local function Seed(t)
    t.seeded = true
    for _, e in ipairs(SEED_HOTS) do
        local spells = {}
        for i, id in ipairs(e[2]) do spells[i] = id end
        NewIndicator(t, { name = "My HoTs", specs = { [e[1]] = true }, spells = spells, ownOnly = true,
                          point = "TOPLEFT", x = 2, y = -2, growth = "RIGHT", size = 14, max = 4 })
    end
    local def = {}
    for i, id in ipairs(SEED_DEFENSIVES) do def[i] = id end
    NewIndicator(t, { name = "Defensives", spells = def, ownOnly = false, point = "CENTER", x = 0, y = 0,
                      growth = "CENTER", size = 18, max = 2, spacing = 2, duration = { text = true, size = 9 } })
end

local function ValidateIndicators(t)
    if type(t.list) ~= "table" then t.list = {} end
    t.nextId = tonumber(t.nextId) or 1
    local out, seen, maxId = {}, {}, 0
    for _, ind in ipairs(t.list) do
        if type(ind) == "table" then
            U.MergeDefaults(ind, IND_DEFAULTS)
            local id = tonumber(ind.id)
            if not id or id < 1 or seen[id] then id = nil end
            ind.id = id or 0
            local spells = {}
            for _, s in ipairs(type(ind.spells) == "table" and ind.spells or {}) do
                s = tonumber(s)
                if s and s > 0 then spells[#spells + 1] = s end
            end
            ind.spells = spells
            local specs = {}
            for k, v in pairs(type(ind.specs) == "table" and ind.specs or {}) do
                local n = tonumber(k)
                if n and v then specs[n] = true end
            end
            ind.specs = specs
            out[#out + 1] = ind
            if id then seen[id] = true; maxId = math.max(maxId, id) end
        end
    end
    for _, ind in ipairs(out) do
        if ind.id == 0 then maxId = maxId + 1; ind.id = maxId end
    end
    t.list = out
    t.nextId = math.max(t.nextId, maxId + 1)
end

-- the indicator table of the current profile (seeded + validated once)
function PR:AuraIndicators()
    local db = self.db
    if type(db) ~= "table" then return nil end
    local t = db.indicators
    if type(t) ~= "table" then
        t = { list = {}, nextId = 1, seeded = false }
        db.indicators = t
    end
    if type(t.list) ~= "table" then t.list = {} end
    if not t.seeded then
        t.nextId = tonumber(t.nextId) or 1
        Seed(t)
    end
    if not validated[t] then
        ValidateIndicators(t)
        validated[t] = true
    end
    return t
end

function PR:FindIndicator(id)
    local t = self:AuraIndicators()
    for _, ind in ipairs(t and t.list or {}) do
        if ind.id == id then return ind end
    end
end

function PR:AddIndicator(o)
    local t = self:AuraIndicators()
    if not t then return nil end
    local ind = NewIndicator(t, o)
    ind.ownOnly = false
    return ind
end

function PR:RemoveIndicator(id)
    local t = self:AuraIndicators()
    for i, ind in ipairs(t and t.list or {}) do
        if ind.id == id then table.remove(t.list, i) return true end
    end
end

function PR:MoveIndicator(id, dir)
    local t = self:AuraIndicators()
    local list = t and t.list or {}
    for i, ind in ipairs(list) do
        if ind.id == id then
            local j = i + dir
            if j >= 1 and j <= #list then list[i], list[j] = list[j], list[i] end
            return
        end
    end
end

-- indicators shown in a layout for the current spec (only those with spells)
local function ActiveIndicators(kind)
    local t = PR:AuraIndicators()
    local out = {}
    if not t then return out end
    local spec = PR:CurrentSpecID()
    for _, ind in ipairs(t.list) do
        if ind.enabled and #ind.spells > 0 and (ind.showIn == "both" or ind.showIn == kind)
            and (not next(ind.specs) or (spec and ind.specs[spec])) then
            out[#out + 1] = ind
        end
    end
    return out
end
PR.ActiveIndicators = function(_, kind) return ActiveIndicators(kind) end

-------------------------------------------------------------------------------
-- Geometry: a rect for n cells (cw x ch) laid out like the client's flow
-- layout; the first cell sits on the chosen point of the health bar
-------------------------------------------------------------------------------
local function SplitPoint(p)
    p = p or "CENTER"
    local v = (p:find("TOP") and "TOP") or (p:find("BOTTOM") and "BOTTOM") or ""
    local h = (p:find("LEFT") and "LEFT") or (p:find("RIGHT") and "RIGHT") or ""
    return v, h
end

local function Geometry(point, growth, perRow, n, cw, ch, sp)
    n = math.max(1, math.floor(n or 1))
    sp = sp or 0
    local per = (perRow and perRow > 0) and math.min(perRow, n) or n
    local lines = math.ceil(n / per)
    local vertical = growth == "UP" or growth == "DOWN"
    local g = { n = n, per = per, lines = lines, cw = cw, ch = ch, sp = sp, vertical = vertical, growth = growth }
    local v, h = SplitPoint(point)
    if vertical then
        g.w = lines * cw + (lines - 1) * sp
        g.h = per * ch + (per - 1) * sp
        g.limit = g.h + 0.5
        local hs = (h == "RIGHT") and "RIGHT" or "LEFT"
        g.gx = (h == "RIGHT") and "LEFT" or "RIGHT"
        if growth == "DOWN" then
            g.own, g.anchor, g.gy = "TOP" .. h, "TOP" .. hs, "DOWN"
        else
            g.own, g.anchor, g.gy = "BOTTOM" .. h, "BOTTOM" .. hs, "UP"
        end
    else
        g.w = per * cw + (per - 1) * sp
        g.h = lines * ch + (lines - 1) * sp
        g.limit = g.w + 0.5
        local vs = (v == "BOTTOM") and "BOTTOM" or "TOP"
        g.gy = (v == "BOTTOM") and "UP" or "DOWN"
        if growth == "LEFT" then
            g.own, g.anchor, g.gx = v .. "RIGHT", vs .. "RIGHT", "LEFT"
        elseif growth == "CENTER" then
            g.own, g.anchor, g.gx = (v == "") and "CENTER" or v, vs, "RIGHT"
        else
            g.own, g.anchor, g.gx = v .. "LEFT", vs .. "LEFT", "RIGHT"
        end
    end
    return g
end
PR.AuraGeometry = Geometry

-- offset of cell i (0-based, n cells shown) from the rect's top left corner
local function FlowPos(g, i, n)
    n = math.max(1, n or g.n)
    local line, pos = math.floor(i / g.per), i % g.per
    local sw, sh = g.cw + g.sp, g.ch + g.sp
    local x, y
    if g.vertical then
        if g.growth == "DOWN" then y = pos * sh else y = g.h - g.ch - pos * sh end
        if g.gx == "LEFT" then x = g.w - g.cw - line * sw else x = line * sw end
    else
        if g.growth == "LEFT" then
            x = g.w - g.cw - pos * sw
        elseif g.growth == "CENTER" then
            local cnt = math.min(g.per, n - line * g.per)
            x = (g.w - (cnt * g.cw + (cnt - 1) * g.sp)) / 2 + pos * sw
        else
            x = pos * sw
        end
        if g.gy == "UP" then y = g.h - g.ch - line * sh else y = line * sh end
    end
    return x, -y
end

local function Place(region, g, rel, point, x, y)
    region:ClearAllPoints()
    region:SetPoint(g.own, rel, point or "CENTER", x or 0, y or 0)
    region:SetSize(math.max(g.w, 1), math.max(g.h, 1))
end

-------------------------------------------------------------------------------
-- Signatures: everything that is fixed when the client creates a container
-- or its buttons (offsets stay live)
-------------------------------------------------------------------------------
local SKIP = { x = true, y = true, name = true, private = true }

local function Ser(v, out)
    if type(v) == "table" then
        local keys = {}
        for k in pairs(v) do
            if not SKIP[k] then keys[#keys + 1] = k end
        end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        out[#out + 1] = "{"
        for _, k in ipairs(keys) do
            out[#out + 1] = tostring(k)
            out[#out + 1] = "="
            Ser(v[k], out)
            out[#out + 1] = ","
        end
        out[#out + 1] = "}"
    else
        out[#out + 1] = tostring(v)
    end
end

local sigCache = {}
function AU:Sig(kind)
    local key = tostring(PR.gen) .. ":" .. tostring(self.gen)
    local c = sigCache[kind]
    if c and c.key == key then return c.sig end
    local l, g = PR:L(kind), PR:G()
    local out = { kind, "|" }
    Ser(l.auras, out)
    out[#out + 1] = "|"
    for _, ind in ipairs(ActiveIndicators(kind)) do Ser(ind, out) end
    out[#out + 1] = "|"
    Ser(g.dispelColors, out)
    out[#out + 1] = tostring(g.font) .. "|" .. tostring(g.texture) .. "|" .. tostring(l.health and l.health.texture)
    local s = table.concat(out)
    sigCache[kind] = { key = key, sig = s }
    return s
end

-------------------------------------------------------------------------------
-- Dispel colors for the client's dispel type border
-------------------------------------------------------------------------------
local dispelCache = {}
local function DispelMap()
    local dc = PR:G().dispelColors or {}
    local parts = {}
    for _, t in ipairs(PR.DISPEL_TYPES or {}) do
        local c = dc[t]
        if type(c) == "table" then parts[#parts + 1] = ("%s%.3f,%.3f,%.3f"):format(t, c[1] or 1, c[2] or 1, c[3] or 1) end
    end
    local key = table.concat(parts, "|")
    if dispelCache.key == key then return dispelCache.map end
    local map = {}
    local base = GUI.oUF and GUI.oUF.colors and GUI.oUF.colors.dispel
    if type(base) == "table" then
        for k, v in pairs(base) do map[k] = v end
    end
    for _, t in ipairs(PR.DISPEL_TYPES or {}) do
        local c = dc[t]
        if type(c) == "table" then map[t] = CreateColor(c[1] or 1, c[2] or 1, c[3] or 1, 1) end
    end
    dispelCache.key, dispelCache.map = key, map
    return map
end

-------------------------------------------------------------------------------
-- Icon buttons (creation window only)
-------------------------------------------------------------------------------
local function StyleIconButton(button, st)
    if button.Icon then button.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
    local cd = button.Cooldown
    if cd then
        if cd.SetDrawEdge then cd:SetDrawEdge(false) end
        if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
        if cd.SetDrawSwipe then cd:SetDrawSwipe(st.swipe and true or false) end
    end
    local lvl = ((cd and cd:GetFrameLevel()) or button:GetFrameLevel() or 1) + 1
    local bsize = st.border and st.border.size or 0
    local style = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle and Enum.CustomAuraButtonDispelTypeTextureStyle.Border
    local wantDispel = st.dispelBorder and style and button.AddDispelTypeTexture
    if bsize > 0 or wantDispel then
        local bf = CreateFrame("Frame", nil, button)
        bf:SetAllPoints(button)
        bf:SetFrameLevel(lvl)
        if bsize > 0 then
            GUI:CreateBackdrop(bf)
            GUI:SetBackdropColor(bf, 0, 0, 0, 0)
            GUI:SetBorderSize(bf, bsize)
            local c = st.border.color or { 0, 0, 0 }
            GUI:SetBorderColor(bf, c[1] or 0, c[2] or 0, c[3] or 0, 1)
        end
        if wantDispel then
            local opts = { style = style, showWhenHarmful = true, showWhenHelpful = false, customDispelColorMap = DispelMap() }
            local tex = bf:CreateTexture(nil, "OVERLAY", nil, 6)
            tex:SetAllPoints(button)
            if not pcall(button.AddDispelTypeTexture, button, tex, opts) then
                tex:Hide()
                local own = button:CreateTexture(nil, "OVERLAY", nil, 6)
                own:SetAllPoints(button)
                pcall(button.AddDispelTypeTexture, button, own, opts)
            end
        end
    end
    local holder = (button.Count and button.Count:GetParent()) or (button.Time and button.Time:GetParent())
    if holder and holder ~= button and holder.SetFrameLevel then holder:SetFrameLevel(lvl + 1) end
    if button.Count then
        AuraFont(button.Count, st.stacks, st.stacks and st.stacks.size)
        button.Count:SetTextColor(1, 1, 1)
        button.Count:ClearAllPoints()
        button.Count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 1, 0)
    end
    if button.Time then
        AuraFont(button.Time, st.duration, st.duration and st.duration.size)
        button.Time:SetTextColor(1, 1, 1)
        button.Time:ClearAllPoints()
        button.Time:SetPoint("CENTER", button, "CENTER", 0, 0)
    end
end

local function PostCreateButton(element, button)
    local st = element.guiStyle
    if st then PR:Step(StyleIconButton, button, st) end
end

-- element-wide button options (read by oUF when groups are added)
local function SetupIcons(el, st, tooltip)
    el.size = st.size
    el.elementSpacing, el.lineSpacing, el.groupSpacing = st.spacing, st.spacing, st.spacing
    el.showCount = st.stacks and st.stacks.show and true or false
    el.showDuration = st.durText and true or false
    el.disableCooldown = not (st.swipe or st.durText)
    el.disableMouse = (tooltip == nil or tooltip == "never")
    el.tooltipHideInCombat = (tooltip == "ooc") or nil
    el.tooltipAnchor = "ANCHOR_TOP"
    el.guiStyle = st
    el.PostCreateButton = PostCreateButton
end

-- snapshot of a row's button look
local function RowStyle(cfg, dispel)
    return {
        size = cfg.size, spacing = cfg.spacing,
        swipe = cfg.duration.swipe, durText = cfg.duration.text,
        duration = Copy(cfg.duration), stacks = Copy(cfg.stacks),
        border = Copy(cfg.border), dispelBorder = dispel and cfg.dispelBorder or false,
    }
end

local function IndicatorStyle(ind)
    return {
        size = ind.size, spacing = ind.spacing,
        swipe = ind.swipe, durText = ind.duration.text,
        duration = Copy(ind.duration), stacks = Copy(ind.stacks),
        border = Copy(ind.iconBorder), dispelBorder = false,
    }
end

-------------------------------------------------------------------------------
-- Filters (exactly-once rendering through negation chains)
-------------------------------------------------------------------------------
local BOOL_CATS = {   -- rank order
    { key = "important", field = "isPriorityAura", value = true },
    { key = "boss",      field = "isBossAura",     value = true },
    { key = "role",      field = "isRoleAura",     value = true },
    { key = "nonplayer", field = "isFromPlayerOrPlayerPet", value = false },
}
local TOKEN_CATS = {  -- priority order (cc is handled as the leading group)
    { key = "dispel",     token = "RAID_PLAYER_DISPELLABLE" },
    { key = "raid",       token = "RAID" },
    { key = "raidcombat", token = "RAID_IN_COMBAT" },
    { key = "castbyme",   token = "PLAYER" },
}

local function DurationCandidates(cfg, c)
    if (tonumber(cfg.maxDuration) or 0) > 0 then
        c.maxDuration = tonumber(cfg.maxDuration)
    elseif cfg.onlyDuration then
        c.maxDuration = math.huge
    end
end

-- main debuff row: list of { filter, candidates }
local function DebuffGroups(a)
    local cfg, big = a.debuffs, a.bigDebuffs
    local taken = {}
    if big.enabled and big.exclusive then
        for k, on in pairs(big.categories) do if on then taken[k] = true end end
    end
    local out = {}
    local function Add(tokens, cand, isCC)
        local c = {}
        if cfg.hideLust then c.excludeSpellIDs = Set(SATED) end
        if not isCC then DurationCandidates(cfg, c) end
        for k, v in pairs(cand or {}) do c[k] = v end
        if taken.important and c.isPriorityAura == nil then c.isPriorityAura = false end
        if taken.boss and c.isBossAura == nil then c.isBossAura = false end
        local t = { "HARMFUL" }
        for _, tok in ipairs(tokens) do t[#t + 1] = tok end
        if taken.cc and not isCC then t[#t + 1] = "!CROWD_CONTROL" end
        out[#out + 1] = { table.concat(t, "|"), c }
    end
    local custom = cfg.mode == "custom"
    local cat = cfg.categories
    local ccOn = (custom and cat.cc or (not custom and cfg.ccFirst)) and not taken.cc
    if ccOn then Add({ "CROWD_CONTROL" }, nil, true) end
    local function Tok(...)
        local t = { ... }
        if ccOn then t[#t + 1] = "!CROWD_CONTROL" end
        return t
    end
    if cfg.mode == "raid" then
        Add(Tok("RAID"))
        Add(Tok("RAID_IN_COMBAT", "!RAID"))
    elseif cfg.mode == "dispellable" then
        Add(Tok("RAID_PLAYER_DISPELLABLE"))
    elseif custom then
        local bools = {}
        for _, b in ipairs(BOOL_CATS) do
            if cat[b.key] and not taken[b.key] then
                local cand = { [b.field] = b.value }
                for _, p in ipairs(bools) do
                    if cand[p.field] == nil then cand[p.field] = not p.value end
                end
                Add(Tok(), cand)
                bools[#bools + 1] = b
            end
        end
        local prev = {}
        for _, tk in ipairs(TOKEN_CATS) do
            if cat[tk.key] then
                local t = Tok(tk.token)
                for _, p in ipairs(prev) do t[#t + 1] = "!" .. p end
                local cand = {}
                for _, b in ipairs(bools) do
                    if cand[b.field] == nil then cand[b.field] = not b.value end
                end
                Add(t, cand)
                prev[#prev + 1] = tk.token
            end
        end
    else
        Add(Tok())
    end
    return out
end
PR.AuraDebuffGroups = DebuffGroups

local function BigGroups(a)
    local big, cfg = a.bigDebuffs, a.debuffs
    local cat = big.categories
    local out, prev = {}, {}
    local function Base()
        local c = {}
        if cfg.hideLust then c.excludeSpellIDs = Set(SATED) end
        return c
    end
    if cat.important then
        local c = Base()
        c.isPriorityAura = true
        out[#out + 1] = { "HARMFUL", c }
        prev[#prev + 1] = "isPriorityAura"
    end
    if cat.boss then
        local c = Base()
        c.isBossAura = true
        for _, f in ipairs(prev) do c[f] = false end
        out[#out + 1] = { "HARMFUL", c }
        prev[#prev + 1] = "isBossAura"
    end
    if cat.cc then
        local c = Base()
        for _, f in ipairs(prev) do c[f] = false end
        out[#out + 1] = { "HARMFUL|CROWD_CONTROL", c }
    end
    return out
end
PR.AuraBigGroups = BigGroups

local function BuffGroups(a, kind)
    local cfg = a.buffs
    local f = (cfg.filter == "all" and "HELPFUL") or (cfg.filter == "raid" and "HELPFUL|RAID") or "HELPFUL|PLAYER"
    local c = {}
    if cfg.hideIndicatorSpells then
        local ex = {}
        for _, ind in ipairs(ActiveIndicators(kind)) do
            for _, id in ipairs(ind.spells) do ex[id] = true end
        end
        if next(ex) then c.excludeSpellIDs = ex end
    end
    return { { f, c } }
end

-------------------------------------------------------------------------------
-- Containers
-------------------------------------------------------------------------------
local function NewContainer(frame, g, level)
    if not frame.CreateAurasElement then return nil end
    local opts = { initialAnchor = g.anchor, growthX = g.gx, growthY = g.gy, layoutLimit = g.limit }
    if g.vertical and AnchorUtil and AnchorUtil.FlowLayoutAxis then
        opts.layout = AnchorUtil.FlowLayoutAxis.Vertical
    end
    local ok, el = pcall(frame.CreateAurasElement, frame, opts)
    if not ok or not el then
        AU.createFailed = true
        if not ok and not InCombatLockdown() then PR:Step(error, el, 0) end
        return nil
    end
    el:SetFrameLevel(level)
    -- the client needs a renderable rect right away
    el:SetSize(math.max(g.w, 1), math.max(g.h, 1))
    return el
end

-- container for fixed slots (indicators that are not flowing icons)
local function NewStatic(frame, d, level)
    local g = { anchor = "TOPLEFT", gx = "RIGHT", gy = "DOWN", limit = 64, w = 1, h = 1 }
    local el = NewContainer(frame, g, level)
    if not el then return nil end
    el:ClearAllPoints()
    el:SetPoint("CENTER", d.health, "CENTER")
    el.disableMouse = true
    el.disableCooldown = true
    return el
end

local function AddGroups(el, groups, max)
    for _, grp in ipairs(groups) do
        local opts = { maxFrameCount = max }
        if grp[2] and next(grp[2]) then opts.candidateFilters = grp[2] end
        PR:Step(el.AddGroup, el, grp[1], opts)
    end
end

-- slot visuals (creation window) ------------------------------------------
local function SlotBorder(parent, size, color, level)
    local bf = CreateFrame("Frame", nil, parent)
    bf:SetAllPoints(parent)
    if level then bf:SetFrameLevel(level) end
    GUI:CreateBackdrop(bf)
    GUI:SetBackdropColor(bf, 0, 0, 0, 0)
    GUI:SetBorderSize(bf, size)
    GUI:SetBorderColor(bf, color[1] or 0, color[2] or 0, color[3] or 0, color[4] or 1)
    return bf
end

local function SquareVisual(button, holder, x, y, s)
    button:SetSize(s.cw, s.ch)
    NoMouse(button)
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", holder, "TOPLEFT", x, y)
    local tex = button:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(button)
    tex:SetTexture(GUI.Media.tex.white)
    local c = s.color
    tex:SetVertexColor(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
    if s.swipe then
        local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
        cd:SetAllPoints(button)
        if cd.SetDrawEdge then cd:SetDrawEdge(false) end
        if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
        if cd.SetReverse then cd:SetReverse(true) end
        if button.SetDurationCooldown then pcall(button.SetDurationCooldown, button, cd) end
    end
    if (s.iconBorder.size or 0) > 0 then
        SlotBorder(button, s.iconBorder.size, s.iconBorder.color, (button:GetFrameLevel() or 1) + 2)
    end
end

local function BarVisual(button, holder, x, y, s)
    button:SetSize(s.cw, s.ch)
    NoMouse(button)
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", holder, "TOPLEFT", x, y)
    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(button)
    bg:SetTexture(GUI.Media.tex.white)
    bg:SetVertexColor(0, 0, 0, 0.6)
    local sb = CreateFrame("StatusBar", nil, button)
    sb:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
    sb:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
    sb:SetStatusBarTexture(s.texture)
    local c = s.color
    sb:SetStatusBarColor(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
    sb:SetOrientation(s.orientation == "VERTICAL" and "VERTICAL" or "HORIZONTAL")
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(1)
    if button.SetDurationBar then
        local E = Enum or {}
        local opts
        if E.StatusBarInterpolation and E.StatusBarTimerDirection then
            opts = { interpolation = E.StatusBarInterpolation.Immediate, direction = E.StatusBarTimerDirection.RemainingTime }
        end
        if not (opts and pcall(button.SetDurationBar, button, sb, opts)) then
            pcall(button.SetDurationBar, button, sb)
        end
    end
end

local function TintVisual(button, d, s)
    button:SetSize(1, 1)
    NoMouse(button)
    button:ClearAllPoints()
    button:SetPoint("CENTER", d.health, "CENTER")
    local tint = button:CreateTexture(nil, "ARTWORK", nil, 1)
    tint:SetAllPoints(d.health:GetStatusBarTexture())
    tint:SetTexture(s.texture)
    local c = s.color
    tint:SetVertexColor(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
end

local function BorderVisual(button, frame, s)
    button:SetSize(1, 1)
    NoMouse(button)
    button:ClearAllPoints()
    button:SetPoint("CENTER", frame, "CENTER")
    local bf = CreateFrame("Frame", nil, button)
    bf:SetAllPoints(frame)
    bf:SetFrameLevel(frame:GetFrameLevel() + LVL_BORDER + 2)
    GUI:CreateBackdrop(bf)
    GUI:SetBackdropColor(bf, 0, 0, 0, 0)
    GUI:SetBorderSize(bf, s.borderSize)
    local c = s.color
    GUI:SetBorderColor(bf, c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
end

-- plain anchor frame of a slot indicator (ours: may move any time)
local function Holder(frame, d, id)
    d.aura.holders = d.aura.holders or {}
    local h = d.aura.holders[id]
    if not h then
        h = CreateFrame("Frame", nil, frame)
        d.aura.holders[id] = h
    end
    h:Show()
    return h
end

local function KillAll(d)
    local A = d.aura
    for _, el in pairs(A.els or {}) do PR.KillAuras(el) end
    for _, h in pairs(A.holders or {}) do h:Hide() end
    A.els, A.place = {}, {}
end

-------------------------------------------------------------------------------
-- Build the containers of one real button
-------------------------------------------------------------------------------
local function BuildIndicators(frame, d, kind, level)
    local A = d.aura
    local slots, tints
    local tex = PR:Statusbar(PR:L(kind).health.texture)
    for _, ind in ipairs(ActiveIndicators(kind)) do
        local id = ind.id
        local filter = ind.ownOnly and "HELPFUL|PLAYER" or "HELPFUL"
        local getter = function() return PR:FindIndicator(id) end
        if ind.type == "healthcolor" then
            tints = tints or NewStatic(frame, d, d.health:GetFrameLevel() + 1)
            if tints then
                local s = { color = Copy(ind.color), texture = tex }
                PR:Step(tints.AddSlot, tints, filter, {
                    candidateFilters = { includeSpellIDs = Set(ind.spells) },
                    initializeFrame = function(b) PR:Step(TintVisual, b, d, s) end,
                })
            end
        elseif ind.type == "border" then
            slots = slots or NewStatic(frame, d, level)
            if slots then
                local s = { color = Copy(ind.color), borderSize = ind.borderSize }
                PR:Step(slots.AddSlot, slots, filter, {
                    candidateFilters = { includeSpellIDs = Set(ind.spells) },
                    initializeFrame = function(b) PR:Step(BorderVisual, b, frame, s) end,
                })
            end
        elseif ind.type == "square" or ind.type == "bar" then
            slots = slots or NewStatic(frame, d, level)
            if slots then
                local bar = ind.type == "bar"
                local cw, ch = ind.size, ind.size
                if bar then
                    if ind.orientation == "VERTICAL" then cw, ch = ind.barHeight, ind.barWidth
                    else cw, ch = ind.barWidth, ind.barHeight end
                end
                local n = #ind.spells
                local g = Geometry(ind.point, ind.growth, ind.perRow, n, cw, ch, ind.spacing)
                local holder = Holder(frame, d, id)
                A.place[#A.place + 1] = { region = holder, g = g, cfg = getter }
                local s = { cw = cw, ch = ch, color = Copy(ind.color), swipe = ind.swipe, texture = tex,
                            orientation = ind.orientation, iconBorder = Copy(ind.iconBorder) }
                for k, spell in ipairs(ind.spells) do
                    local x, y = FlowPos(g, k - 1, n)
                    PR:Step(slots.AddSlot, slots, filter, {
                        candidateFilters = { includeSpellIDs = { [spell] = true } },
                        initializeFrame = function(b)
                            PR:Step(bar and BarVisual or SquareVisual, b, holder, x, y, s)
                        end,
                    })
                end
            end
        else
            local g = Geometry(ind.point, ind.growth, ind.perRow, ind.max, ind.size, ind.size, ind.spacing)
            local el = NewContainer(frame, g, level)
            if el then
                SetupIcons(el, IndicatorStyle(ind), "never")
                AddGroups(el, { { filter, { includeSpellIDs = Set(ind.spells) } } }, ind.max)
                A.els["ind" .. id] = el
                A.place[#A.place + 1] = { region = el, g = g, cfg = getter }
            end
        end
    end
    if slots then A.els.slots = slots end
    if tints then A.els.tints = tints end
end

local function BuildRow(frame, d, key, cfg, groups, dispel, level)
    if not cfg.enabled or #groups == 0 then return end
    local g = Geometry(cfg.point, cfg.growth, cfg.perRow, cfg.max, cfg.size, cfg.size, cfg.spacing)
    local el = NewContainer(frame, g, level)
    if not el then return end
    SetupIcons(el, RowStyle(cfg, dispel), cfg.tooltip)
    AddGroups(el, groups, cfg.max)
    local kind = d.kind
    d.aura.els[key] = el
    d.aura.place[#d.aura.place + 1] = { region = el, g = g, cfg = function() return PR:L(kind).auras[key] end }
end

function AU:BuildFrame(frame)
    local d = PR:FD(frame)
    d.aura = d.aura or {}
    KillAll(d)
    local kind = d.kind
    local a = PR:L(kind).auras
    local level = frame:GetFrameLevel() + LVL_AURA
    BuildRow(frame, d, "debuffs", a.debuffs, DebuffGroups(a), true, level)
    BuildRow(frame, d, "bigDebuffs", a.bigDebuffs, BigGroups(a), true, level)
    BuildRow(frame, d, "buffs", a.buffs, BuffGroups(a, kind), false, level)
    BuildIndicators(frame, d, kind, level)
    d.auraSig = self:Sig(kind)
end

-- offsets (live): containers and slot holders follow the settings
function AU:PlaceFrame(frame)
    local d = PR:FD(frame)
    if not d.aura then return end
    for _, p in ipairs(d.aura.place or {}) do
        local cfg = p.cfg()
        if cfg then Place(p.region, p.g, d.health, cfg.point, cfg.x, cfg.y) end
    end
end

-- private auras: plain oUF element (no client containers)
function AU:ApplyPrivate(frame)
    local d = PR:FD(frame)
    local p = PR:L(d.kind).auras.private
    local el = d.aura.priv
    if not el then
        el = CreateFrame("Frame", nil, frame)
        el:SetFrameLevel(frame:GetFrameLevel() + LVL_AURA)
        d.aura.priv = el
    end
    local growth = p.growth
    local g = Geometry(p.point, growth, 0, p.num, p.size, p.size, p.spacing)
    Place(el, g, d.health, p.point, p.x, p.y)
    local anchor = g.anchor
    if growth == "CENTER" then anchor = anchor .. "LEFT" end
    el.size, el.num, el.spacing = p.size, p.num, p.spacing
    el.initialAnchor, el.growthX, el.growthY = anchor, g.gx, g.gy
    el.maxCols = g.vertical and 1 or p.num
    el.disableCooldown = not p.cooldown
    el.disableCooldownText = not p.countdown
    local sig = table.concat({ tostring(p.enabled), p.size, p.num, p.spacing, growth, tostring(p.cooldown), tostring(p.countdown) }, "|")
    if not frame.guiStyled then
        -- style time: oUF enables the element right after the style
        if p.enabled then frame.PrivateAuras = el end
        d.privSig = sig
        return
    end
    if not frame.EnableElement then return end
    if p.enabled then
        local fresh = false
        if not frame.PrivateAuras then frame.PrivateAuras = el end
        if not frame:IsElementEnabled("PrivateAuras") then
            PR:Step(frame.EnableElement, frame, "PrivateAuras")
            fresh = true
        end
        local unit = frame.__unit
        if (fresh or d.privSig ~= sig) and el.ForceUpdate and unit and UnitExists(unit) then
            PR:Step(el.ForceUpdate, el)
        end
        el:Show()
    else
        if frame:IsElementEnabled("PrivateAuras") then PR:Step(frame.DisableElement, frame, "PrivateAuras") end
        el:Hide()
    end
    d.privSig = sig
end

-- a rebuilt container must be bound to the button's unit by hand (oUF only
-- does this for containers that existed when the button was styled)
local function Activate(frame, d)
    local unit = frame.__unit
    for _, el in pairs(d.aura.els) do
        pcall(el.SetEnabled, el, true)
        if unit then pcall(el.SetUnit, el, unit) end
    end
    if frame.EnableElement and frame.IsElementEnabled and not frame:IsElementEnabled("Auras") then
        PR:Step(frame.EnableElement, frame, "Auras")
    end
end

-------------------------------------------------------------------------------
-- Build queue: groups are declared only for buttons that hold a unit, in
-- slices of BUDGET ms per frame (a raid login would otherwise spend seconds
-- in one go). Kind, settings and unit are resolved when a job runs.
-- First builds may run in combat (container creation and group declaration
-- are combat-legal on current clients); rebuilds of built buttons wait for
-- the end of combat. A failed creation in combat is retried after combat.
-------------------------------------------------------------------------------
local BUDGET = 7
local queue, queued = {}, {}
local sliceScheduled = false
local combatPending = {}
AU.stats = { slices = 0, jobs = 0, builds = 0, maxSlice = 0, maxJob = 0, budget = BUDGET }

local function Now()
    if debugprofilestop then return debugprofilestop() end
    return GetTime() * 1000
end

local function HasUnit(frame)
    local unit = frame.__unit
    return unit and UnitExists(unit) and true or false
end

function AU:Job(frame)
    local d = PR:FD(frame)
    if not d.aura or d.preview or not PR.frames[frame] then return end
    if not HasUnit(frame) then return end          -- no unit: no groups (built when it gets one)
    local first = not d.auraBuilt
    if not first and not d.auraForce and d.auraSig == self:Sig(d.kind) then return end
    if InCombatLockdown() and not first then
        combatPending[frame] = true
        return
    end
    d.auraForce = nil
    self.createFailed = false
    self:BuildFrame(frame)
    self:PlaceFrame(frame)
    Activate(frame, d)
    d.auraBuilt = true
    self.stats.builds = self.stats.builds + 1
    if self.createFailed and InCombatLockdown() then
        d.auraForce = true
        combatPending[frame] = true
    end
end

local function RunSlice()
    sliceScheduled = false
    local st = AU.stats
    local start = Now()
    local n = 0
    while queue[1] do
        if n > 0 and Now() - start >= BUDGET then break end
        local frame = table.remove(queue, 1)
        queued[frame] = nil
        local t0 = Now()
        PR:Step(AU.Job, AU, frame)
        local dt = Now() - t0
        if dt > st.maxJob then st.maxJob = dt end
        n = n + 1
    end
    local total = Now() - start
    st.slices, st.jobs = st.slices + 1, st.jobs + n
    if total > st.maxSlice then st.maxSlice = total end
    st.lastSliceJobs = n
    if queue[1] then
        sliceScheduled = true
        C_Timer.After(0, RunSlice)
    end
end

function AU:Enqueue(frame, force)
    if force then PR:FD(frame).auraForce = true end
    if not queued[frame] then
        queued[frame] = true
        queue[#queue + 1] = frame
    end
    if not sliceScheduled then
        sliceScheduled = true
        C_Timer.After(0, RunSlice)
    end
end

function AU:QueueLength() return #queue end

GUI:RegisterEvent("PLAYER_REGEN_ENABLED", AU, function()
    for frame in pairs(combatPending) do
        combatPending[frame] = nil
        AU:Enqueue(frame)
    end
end)

function AU:RebuildAll(force)
    local sigs = {}
    for frame, kind in pairs(PR.frames) do
        local d = PR:FD(frame)
        if d.aura then
            sigs[kind] = sigs[kind] or self:Sig(kind)
            if d.auraBuilt and (force or d.auraSig ~= sigs[kind]) then self:Enqueue(frame, force)
            elseif not d.auraBuilt and HasUnit(frame) then self:Enqueue(frame) end
            PR:Step(self.ApplyPrivate, self, frame)
        end
    end
    self:SetupMissingEvents()
    self:QueueMissing()
    if PR.RefreshPreview then PR:RefreshPreview() end
end

local rebuildTimer, rebuildForce
function AU:Queue(force)
    if force then rebuildForce = true end
    if rebuildTimer then rebuildTimer:Cancel() end
    rebuildTimer = C_Timer.NewTimer(0.3, function()
        rebuildTimer = nil
        GUI:RunOOC(function()
            local f = rebuildForce
            rebuildForce = nil
            AU:RebuildAll(f)
        end, "pr-auras")
    end)
end

-- debounced, out of combat (PartyRaid.lua calls this on profile changes)
function PR:QueueAuraRebuild(force)
    AU.gen = AU.gen + 1       -- settings / spec may have changed without PR.gen
    AU:Queue(force)
end

-------------------------------------------------------------------------------
-- Missing raid buffs (Lua scan; only while aura data is not secret)
-------------------------------------------------------------------------------
local MB = {}              -- event owner
local missingTimer

local function MissingCfg() return PR:DB().missingBuffs or (D and D.missingBuffs) end

local function AurasSecret()
    local S = C_Secrets
    if S and S.ShouldAurasBeSecret then
        local ok, v = pcall(S.ShouldAurasBeSecret)
        if not ok or issecretvalue(v) then return true end
        return v and true or false
    end
    return false
end

local function PlayerClass()
    local _, class = UnitClass("player")
    if class and not issecretvalue(class) then return class end
end

local function WantedBuffs(cfg)
    local out = {}
    if cfg.onlyMine then
        local class = PlayerClass()
        for _, b in ipairs(RAID_BUFFS) do
            if b.class == class then out[#out + 1] = b end
        end
        return out
    end
    local present = {}
    local function Add(u)
        local _, c = UnitClass(u)
        if c and not issecretvalue(c) then present[c] = true end
    end
    Add("player")
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do Add("raid" .. i) end
    else
        for i = 1, GetNumSubgroupMembers() do Add("party" .. i) end
    end
    for _, b in ipairs(RAID_BUFFS) do
        if present[b.class] then out[#out + 1] = b end
    end
    return out
end

-- true / false / nil (unknown)
local function HasBuff(unit, b)
    local name = SpellName(b.spell)
    local api = C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName
    if not (name and api) then return nil end
    local ok, aura = pcall(api, unit, name, "HELPFUL")
    if not ok or issecretvalue(aura) then return nil end
    return aura ~= nil
end

local function UnitReady(unit)
    if not unit or not UnitExists(unit) then return false end
    if Plain(UnitIsConnected(unit)) ~= true then return false end
    if Plain(UnitIsDeadOrGhost(unit)) ~= false then return false end
    if UnitIsVisible and Plain(UnitIsVisible(unit)) == false then return false end
    return true
end

local MAX_MISSING = #RAID_BUFFS

local function BuildMissing(frame, d)
    if d.missing then return end
    local holder = CreateFrame("Frame", nil, frame)
    holder:SetFrameLevel(frame:GetFrameLevel() + LVL_MISSING)
    holder:SetSize(1, 1)
    local icons = {}
    for i = 1, MAX_MISSING do
        local t = holder:CreateTexture(nil, "OVERLAY")
        t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        t:Hide()
        icons[i] = t
    end
    d.missing = { holder = holder, icons = icons }
end

-- spells: list of buff spell IDs to show
local function PaintMissing(d, cfg, spells)
    local m = d.missing
    if not m then return end
    local n = #spells
    if n == 0 or not d.health then
        m.holder:Hide()
        return
    end
    local size = cfg.size
    local left = (cfg.point or ""):find("RIGHT") ~= nil
    local _, ph = SplitPoint(cfg.point)
    m.holder:ClearAllPoints()
    m.holder:SetPoint(cfg.point, d.health, cfg.point, cfg.x, cfg.y)
    m.holder:SetSize(size, size)
    for i, t in ipairs(m.icons) do
        local id = spells[i]
        if id then
            t:SetTexture(SpellIcon(id))
            t:SetSize(size, size)
            t:ClearAllPoints()
            local off = (i - 1) * (size + 1)
            if ph == "" then off = off - (n - 1) * (size + 1) / 2 end
            t:SetPoint("CENTER", m.holder, "CENTER", left and -off or off, 0)
            t:Show()
        else
            t:Hide()
        end
    end
    m.holder:Show()
end

function AU:UpdateMissing(frame, wanted)
    local d = PR:FD(frame)
    if not d.missing then return end
    local cfg = MissingCfg()
    local show = {}
    if cfg.enabled and PR:IsEnabled() and not (cfg.outOfCombatOnly and InCombatLockdown()) and not AurasSecret() then
        local unit = frame.__unit
        if frame:IsVisible() and UnitReady(unit) then
            for _, b in ipairs(wanted or {}) do
                if HasBuff(unit, b) == false then show[#show + 1] = b.spell end
            end
        end
    end
    PaintMissing(d, cfg, show)
end

function AU:FlushMissing()
    missingTimer = nil
    local cfg = MissingCfg()
    local wanted = (cfg.enabled and not AurasSecret()) and WantedBuffs(cfg) or {}
    for frame in pairs(PR.frames) do PR:Step(self.UpdateMissing, self, frame, wanted) end
end

function AU:QueueMissing(delay)
    if missingTimer then return end
    missingTimer = true
    C_Timer.After(delay or 0.5, function() AU:FlushMissing() end)
end

local function GroupUnit(unit)
    if type(unit) ~= "string" or issecretvalue(unit) then return false end
    return unit == "player" or unit:sub(1, 4) == "raid" or unit:sub(1, 5) == "party"
end

local function EventValid(ev)
    if C_EventUtils and C_EventUtils.IsEventValid then
        local ok, v = pcall(C_EventUtils.IsEventValid, ev)
        return ok and v and true or false
    end
    return false
end

local MISSING_EVENTS = {
    UNIT_AURA = function(_, _, unit)
        local cfg = MissingCfg()
        if cfg.outOfCombatOnly and InCombatLockdown() then return end
        if GroupUnit(unit) then AU:QueueMissing() end
    end,
    GROUP_ROSTER_UPDATE = function() AU:QueueMissing() end,
    PLAYER_ENTERING_WORLD = function() AU:QueueMissing(1) end,
    PLAYER_REGEN_DISABLED = function()
        if MissingCfg().outOfCombatOnly then
            for frame in pairs(PR.frames) do
                local d = PR:FD(frame)
                if d.missing then d.missing.holder:Hide() end
            end
        end
    end,
    PLAYER_REGEN_ENABLED = function() AU:QueueMissing(1) end,
    ADDON_RESTRICTION_STATE_CHANGED = function() AU:QueueMissing() end,
}

function AU:SetupMissingEvents()
    local cfg = MissingCfg()
    local want = cfg.enabled and PR:IsEnabled() and PR.spawned and true or false
    if want == (self.missingOn or false) then return end
    self.missingOn = want
    for ev, fn in pairs(MISSING_EVENTS) do
        if ev ~= "ADDON_RESTRICTION_STATE_CHANGED" or EventValid(ev) then
            if want then GUI:RegisterEvent(ev, MB, fn) else GUI:UnregisterEvent(ev, MB) end
        end
    end
    if not want then
        for frame in pairs(PR.frames) do
            local d = PR:FD(frame)
            if d.missing then d.missing.holder:Hide() end
        end
    end
end

-- options: settings of the missing buffs changed
function PR:UpdateMissingBuffs()
    AU:SetupMissingEvents()
    AU:QueueMissing(0)
    self:Refresh()
end

-------------------------------------------------------------------------------
-- Preview (static fake icons, plain frames)
-------------------------------------------------------------------------------
local PREVIEW_DEBUFFS = { 589, 980, 172, 8921, 118, 1943 }
local PREVIEW_BIG = { 240443, 209858 }
local PREVIEW_BUFFS = { 21562, 1459, 1126 }
local PREVIEW_DISPEL = { "Magic", "Curse", "Poison", "Disease" }

local function PreviewPool(f, d)
    local P = d.auraPrev
    if P then return P end
    local layer = CreateFrame("Frame", nil, f)
    layer:SetAllPoints(f)
    layer:SetFrameLevel(f:GetFrameLevel() + LVL_AURA)
    P = { layer = layer, icons = {}, holders = {}, squares = {}, bars = {}, ni = 0, nh = 0, ns = 0, nb = 0 }
    local tint = d.health:CreateTexture(nil, "ARTWORK", nil, 4)
    tint:Hide()
    P.tint = tint
    local bf = CreateFrame("Frame", nil, f)
    bf:SetAllPoints(f)
    bf:SetFrameLevel(f:GetFrameLevel() + LVL_BORDER + 2)
    GUI:CreateBackdrop(bf)
    GUI:SetBackdropColor(bf, 0, 0, 0, 0)
    bf:Hide()
    P.border = bf
    d.auraPrev = P
    return P
end

local function PHolder(P)
    P.nh = P.nh + 1
    local h = P.holders[P.nh]
    if not h then
        h = CreateFrame("Frame", nil, P.layer)
        P.holders[P.nh] = h
    end
    h:Show()
    return h
end

local function PIcon(P)
    P.ni = P.ni + 1
    local ic = P.icons[P.ni]
    if not ic then
        ic = CreateFrame("Frame", nil, P.layer)
        ic.tex = ic:CreateTexture(nil, "ARTWORK")
        ic.tex:SetAllPoints(ic)
        ic.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        ic.shade = ic:CreateTexture(nil, "ARTWORK", nil, 2)
        ic.shade:SetPoint("TOPLEFT")
        ic.shade:SetPoint("TOPRIGHT")
        ic.shade:SetTexture(GUI.Media.tex.white)
        ic.shade:SetVertexColor(0, 0, 0, 0.55)
        ic.bf = CreateFrame("Frame", nil, ic)
        ic.bf:SetAllPoints(ic)
        ic.bf:SetFrameLevel(ic:GetFrameLevel() + 1)
        GUI:CreateBackdrop(ic.bf)
        GUI:SetBackdropColor(ic.bf, 0, 0, 0, 0)
        ic.count = ic.bf:CreateFontString(nil, "OVERLAY")
        ic.time = ic.bf:CreateFontString(nil, "OVERLAY")
        AuraFont(ic.count, nil, 9)
        AuraFont(ic.time, nil, 9)
        P.icons[P.ni] = ic
    end
    ic:Show()
    return ic
end

local function PSquare(P)
    P.ns = P.ns + 1
    local sq = P.squares[P.ns]
    if not sq then
        sq = CreateFrame("Frame", nil, P.layer)
        sq.tex = sq:CreateTexture(nil, "ARTWORK")
        sq.tex:SetAllPoints(sq)
        sq.tex:SetTexture(GUI.Media.tex.white)
        GUI:CreateBackdrop(sq)
        GUI:SetBackdropColor(sq, 0, 0, 0, 0)
        P.squares[P.ns] = sq
    end
    sq:Show()
    return sq
end

local function PBar(P)
    P.nb = P.nb + 1
    local b = P.bars[P.nb]
    if not b then
        b = CreateFrame("StatusBar", nil, P.layer)
        b:SetStatusBarTexture(GUI.Media.tex.white)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetPoint("TOPLEFT", -1, 1)
        b.bg:SetPoint("BOTTOMRIGHT", 1, -1)
        b.bg:SetTexture(GUI.Media.tex.white)
        b.bg:SetVertexColor(0, 0, 0, 0.6)
        P.bars[P.nb] = b
    end
    b:Show()
    return b
end

local function PaintIcon(ic, st, texture, idx, borderColor)
    ic:SetSize(st.size, st.size)
    ic.tex:SetTexture(texture)
    local swipe = st.swipe and (idx % 2 == 1)
    ic.shade:SetShown(swipe and true or false)
    if swipe then ic.shade:SetHeight(st.size * 0.4) end
    local bs = st.border and st.border.size or 0
    if bs > 0 or borderColor then
        GUI:SetBorderSize(ic.bf, math.max(bs, borderColor and 1 or 0))
        local c = borderColor or st.border.color or { 0, 0, 0 }
        GUI:SetBorderColor(ic.bf, c[1] or 0, c[2] or 0, c[3] or 0, 1)
    else
        GUI:SetBorderSize(ic.bf, 0)
    end
    if st.stacks and st.stacks.show and idx == 1 then
        AuraFont(ic.count, st.stacks, st.stacks.size)
        ic.count:ClearAllPoints()
        ic.count:SetPoint("BOTTOMRIGHT", ic, "BOTTOMRIGHT", 1, 0)
        ic.count:SetText("2")
        ic.count:Show()
    else
        ic.count:Hide()
    end
    if st.durText then
        AuraFont(ic.time, st.duration, st.duration.size)
        ic.time:ClearAllPoints()
        ic.time:SetPoint("CENTER", ic, "CENTER", 0, 0)
        ic.time:SetText(tostring(4 + idx * 3))
        ic.time:Show()
    else
        ic.time:Hide()
    end
end

local function PaintRow(P, d, cfg, n, textures, dispel)
    if not cfg.enabled or n <= 0 then return end
    n = math.min(n, cfg.max)
    local g = Geometry(cfg.point, cfg.growth, cfg.perRow, cfg.max, cfg.size, cfg.size, cfg.spacing)
    local h = PHolder(P)
    Place(h, g, d.health, cfg.point, cfg.x, cfg.y)
    local st = RowStyle(cfg, dispel)
    local colors = PR:G().dispelColors or {}
    for i = 1, n do
        local ic = PIcon(P)
        ic:ClearAllPoints()
        ic:SetPoint("TOPLEFT", h, "TOPLEFT", FlowPos(g, i - 1, n))
        local bc
        if st.dispelBorder and i <= 2 then bc = colors[PREVIEW_DISPEL[(i + n) % #PREVIEW_DISPEL + 1]] end
        PaintIcon(ic, st, SpellIcon(textures[(i - 1) % #textures + 1]), i, bc)
    end
end

local function PaintIndicators(P, f, d, e)
    local idx = e.index or 1
    for _, ind in ipairs(ActiveIndicators(d.kind)) do
        local n = #ind.spells
        if ind.type == "icon" then
            local cnt = math.min(ind.max, n, 1 + idx % 3)
            local g = Geometry(ind.point, ind.growth, ind.perRow, ind.max, ind.size, ind.size, ind.spacing)
            local h = PHolder(P)
            Place(h, g, d.health, ind.point, ind.x, ind.y)
            local st = IndicatorStyle(ind)
            if ind.point == "CENTER" and idx % 3 ~= 1 then cnt = 0 end
            for i = 1, cnt do
                local ic = PIcon(P)
                ic:ClearAllPoints()
                ic:SetPoint("TOPLEFT", h, "TOPLEFT", FlowPos(g, i - 1, cnt))
                PaintIcon(ic, st, SpellIcon(ind.spells[i]), i)
            end
        elseif ind.type == "square" or ind.type == "bar" then
            local bar = ind.type == "bar"
            local cw, ch = ind.size, ind.size
            if bar then
                if ind.orientation == "VERTICAL" then cw, ch = ind.barHeight, ind.barWidth
                else cw, ch = ind.barWidth, ind.barHeight end
            end
            local g = Geometry(ind.point, ind.growth, ind.perRow, n, cw, ch, ind.spacing)
            local h = PHolder(P)
            Place(h, g, d.health, ind.point, ind.x, ind.y)
            local c = ind.color
            for i = 1, math.min(n, 1 + idx % 2) do
                local x, y = FlowPos(g, i - 1, n)
                if bar then
                    local b = PBar(P)
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", h, "TOPLEFT", x + 1, y - 1)
                    b:SetSize(math.max(cw - 2, 1), math.max(ch - 2, 1))
                    b:SetOrientation(ind.orientation == "VERTICAL" and "VERTICAL" or "HORIZONTAL")
                    b:SetMinMaxValues(0, 1)
                    b:SetValue(0.35 + (idx % 5) * 0.12)
                    b:SetStatusBarColor(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
                else
                    local sq = PSquare(P)
                    sq:ClearAllPoints()
                    sq:SetPoint("TOPLEFT", h, "TOPLEFT", x, y)
                    sq:SetSize(cw, ch)
                    sq.tex:SetVertexColor(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
                    local ib = ind.iconBorder
                    GUI:SetBorderSize(sq, ib.size or 0)
                    GUI:SetBorderColor(sq, ib.color[1] or 0, ib.color[2] or 0, ib.color[3] or 0, 1)
                end
            end
        elseif ind.type == "healthcolor" then
            if idx % 3 == 1 then
                local tint = P.tint
                tint:ClearAllPoints()
                tint:SetAllPoints(d.health:GetStatusBarTexture())
                tint:SetTexture(PR:Statusbar(PR:L(d.kind).health.texture))
                local c = ind.color
                tint:SetVertexColor(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
                tint:Show()
            end
        elseif ind.type == "border" then
            if idx % 4 == 3 then
                local c = ind.color
                GUI:SetBorderSize(P.border, ind.borderSize)
                GUI:SetBorderColor(P.border, c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
                P.border:Show()
            end
        end
    end
end

function AU:PaintPreview(f)
    local d = PR:FD(f)
    local e = d.fake
    if not e or not d.health then return end
    local P = PreviewPool(f, d)
    for i = 1, P.ni do P.icons[i]:Hide() end
    for i = 1, P.nh do P.holders[i]:Hide() end
    for i = 1, P.ns do P.squares[i]:Hide() end
    for i = 1, P.nb do P.bars[i]:Hide() end
    P.ni, P.nh, P.ns, P.nb = 0, 0, 0, 0
    P.tint:Hide()
    P.border:Hide()
    local a = PR:L(d.kind).auras
    local idx = e.index or 1
    if not e.offline then
        local nd = ({ 1, 2, 0, 3, 1, 0, 2, 1 })[idx % 8 + 1]
        PaintRow(P, d, a.debuffs, e.dead and 0 or nd, PREVIEW_DEBUFFS, true)
        if a.bigDebuffs.enabled and (idx == 2 or idx % 6 == 0) then
            PaintRow(P, d, a.bigDebuffs, 1, PREVIEW_BIG, true)
        end
        PaintRow(P, d, a.buffs, 2, PREVIEW_BUFFS, false)
        if not e.dead then PaintIndicators(P, f, d, e) end
    end
    -- missing raid buff sample
    local m = d.missing
    if m then
        local cfg = MissingCfg()
        local list = {}
        if cfg.enabled and idx % 4 == 2 and not e.offline and not e.dead then
            local class = PlayerClass()
            for _, b in ipairs(RAID_BUFFS) do
                if b.class == class then list[1] = b.spell end
            end
            list[1] = list[1] or RAID_BUFFS[1].spell
        end
        PaintMissing(d, cfg, list)
    end
end

-------------------------------------------------------------------------------
-- Hooks
-------------------------------------------------------------------------------
local function Init()
    if AU.inited then return end
    AU.inited = true
    GUI:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED", AU, function(_, _, unit)
        if unit == "player" then PR:QueueAuraRebuild() end
    end)
    GUI:RegisterEvent("PLAYER_ENTERING_WORLD", AU, function()
        -- the specialization may be unknown while the buttons are styled at login
        C_Timer.After(1, function() PR:QueueAuraRebuild() end)
    end)
    GUI:On("THEME_CHANGED", AU, function() PR:QueueAuraRebuild(true) end)
end

-- widgets of every button (real + preview)
PR:AddHook("build", function(frame)
    local d = PR:FD(frame)
    BuildMissing(frame, d)
end)

-- real buttons: no client containers yet; groups are declared through the
-- build queue once the button holds a unit
PR:AddHook("style", function(frame)
    Init()
    PR:AuraIndicators()
    local d = PR:FD(frame)
    d.aura = d.aura or { els = {}, place = {} }
    if HasUnit(frame) then AU:Enqueue(frame) end
end)

PR:AddHook("layout", function(frame)
    local d = PR:FD(frame)
    if d.preview or not d.aura then return end
    AU:PlaceFrame(frame)
    AU:ApplyPrivate(frame)
    if d.auraBuilt and d.auraSig ~= AU:Sig(d.kind) then AU:Queue() end
    if d.missing and not MissingCfg().enabled then d.missing.holder:Hide() end
end)

PR:AddHook("unit", function(frame)
    local d = PR:FD(frame)
    if d.aura and not d.auraBuilt and HasUnit(frame) then AU:Enqueue(frame) end
    if MissingCfg().enabled then AU:QueueMissing() end
end)

PR:AddHook("preview", function(frame)
    AU:PaintPreview(frame)
end)
