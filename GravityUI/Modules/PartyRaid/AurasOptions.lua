-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: aura options
--
-- Hands its tabs to Options.lua through PR.optionTabs.auras / .indicators
-- (this file loads right before it) and adds an "Auras" tab to the Edit Mode
-- panels of the party / raid movers (PR.extraEditTabs).
--   Auras:           Frame Auras (selector: Party | Raid | Extra Frames |
--                    Co-Tank | Healable NPCs | Pets) | Missing Buffs
--   Buff Indicators: Indicators (list editor) | Buff Filters
-- Getters resolve the profile tables lazily, so cached pages survive profile
-- switches. Structural settings rebuild the aura containers (debounced, out
-- of combat); offsets apply at once.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
if not PR then return end

local W = GUI.Widgets
local T = GUI.Theme
local U = GUI.Utils

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local GROWTH = Items({ { "RIGHT", "Right" }, { "LEFT", "Left" }, { "UP", "Up" }, { "DOWN", "Down" }, { "CENTER", "Centered" } })
local DEBUFF_MODES = Items({ { "all", "All debuffs" }, { "raid", "Raid relevant debuffs" },
                             { "dispellable", "Only debuffs I can dispel" }, { "custom", "Custom categories" } })
local TOOLTIPS = Items({ { "always", "Always" }, { "ooc", "Out of combat only" }, { "never", "Never (click-through)" } })
local BUFF_FILTERS = Items({ { "own", "My buffs" }, { "raid", "Raid relevant buffs" }, { "all", "All buffs" } })
local IND_TYPES = Items({ { "icon", "Icons" }, { "square", "Colored squares" }, { "bar", "Duration bars" },
                          { "healthcolor", "Health bar color" }, { "border", "Frame border" } })
local TYPE_LABEL = {}
for _, it in ipairs(IND_TYPES) do TYPE_LABEL[it.value] = it.text end
-- frame groups of "Show on" (PR.INDICATOR_KINDS): key, label, tooltip, short
local SHOW_ON = {
    { "party", "Party frames", nil, "Party" },
    { "raid", "Raid frames", nil, "Raid" },
    { "extra", "Extra Frames", "Party & Raid > Extra Frames (e.g. your Ebon Might on chosen players).", "Extra Frames" },
    { "cotank", "Co-Tank frames", "Your other tank(s) (Extra Frames > Co-Tank), e.g. their defensive cooldowns.", "Co-Tank" },
    { "boss", "Healable NPCs", "Friendly encounter NPCs you can heal (Extra Frames > Healable NPCs).", "Healable NPCs" },
    { "pets", "Pets", "Pet frames of your group (Extra Frames > Pets).", "Pets" },
}

-- summary of an indicator's "Show on" (nil = party and raid, the usual case)
local function ShowOnText(ind)
    local s = type(ind.showOn) == "table" and ind.showOn or {}
    local names, onlyStd = {}, true
    for _, k in ipairs(SHOW_ON) do
        if s[k[1]] then
            names[#names + 1] = GUI:Tr(k[4])
            if k[1] ~= "party" and k[1] ~= "raid" then onlyStd = false end
        end
    end
    if onlyStd and s.party and s.raid then return nil end
    if #names == 0 then return GUI:Tr("nowhere") end
    return table.concat(names, ", ")
end

local SHOW_IN = Items({ { "both", "Party and raid" }, { "party", "Party only" }, { "raid", "Raid only" } })
local ORIENTATION = Items({ { "HORIZONTAL", "Horizontal" }, { "VERTICAL", "Vertical" } })
local OUTLINES = T.OUTLINE_OVERRIDE_ITEMS

local function FontItems() return T:FontOverrideItems() end

local function PointItems()
    local out = {}
    for _, p in ipairs(PR.POINTS or {}) do out[#out + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end
    return out
end

local DEBUFF_CATS = {
    { "boss", "Boss debuffs", "Debuffs cast by bosses." },
    { "important", "Important debuffs", "Debuffs the game flags as important." },
    { "role", "Role debuffs", "Debuffs that matter for the member's role (e.g. tank debuffs)." },
    { "cc", "Crowd control", "Stuns, fears, incapacitates and the like. They lead the row." },
    { "dispel", "Dispellable by me", "Debuffs you can remove right now." },
    { "raid", "Raid relevant", "The game's raid frame selection." },
    { "raidcombat", "Raid relevant in combat", "The game's in-combat raid frame selection." },
    { "castbyme", "Cast by me", nil },
    { "nonplayer", "From non-players", "Debuffs applied by NPCs (not by players or their pets)." },
    { "magic", "Magic", "Debuffs of the type Magic." },
    { "curse", "Curse", "Debuffs of the type Curse." },
    { "disease", "Disease", "Debuffs of the type Disease." },
    { "poison", "Poison", "Debuffs of the type Poison." },
    { "bleed", "Bleed", "Bleed effects." },
}
local CAT_LABEL = {}
for _, e in ipairs(DEBUFF_CATS) do CAT_LABEL[e[1]] = e[2] end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local WHITE = { 1, 1, 1 }

local function Walk(t, path)
    for _, k in ipairs(path) do
        if type(t) ~= "table" then return nil end
        t = t[k]
    end
    if type(t) ~= "table" then return nil end
    return t
end

-- layout aura table (+ sub path): ARef("raid", "debuffs", "border")
local function ARef(kind, ...)
    local path = { "auras", ... }
    return function() return Walk(PR:L(kind), path) end
end

local function Get(ref, k)
    return function()
        local t = ref()
        if t then return t[k] end
    end
end

local function Set(ref, k, after)
    return function(v)
        local t = ref()
        if not t then return end
        t[k] = v
        if after then after() end
    end
end

local function CGet(ref, k)
    return function()
        local t = ref()
        local c = (t and type(t[k]) == "table") and t[k] or WHITE
        return c[1], c[2], c[3], c[4]
    end
end

local function CSet(ref, k, after)
    return function(r, g, b, a)
        local t = ref()
        if not t then return end
        t[k] = { r, g, b, a }
        if after then after() end
    end
end

local function RA() PR:QueueAuraRebuild(); PR:Refresh() end    -- structural (containers rebuilt)
local function RP() PR:Refresh() end                            -- offsets / private auras
local function RM() if PR.UpdateMissingBuffs then PR:UpdateMissingBuffs() else PR:Refresh() end end

-- "is on" check of a lazy ref (default key: enabled)
local function On(ref, k)
    return function() local t = ref() return t and t[k or "enabled"] end
end
local function Both(a, b) return function() return a() and b() end end

-- builders fn(L, kind) -> tab build; uses the shared tab wrapper of
-- Options.lua when it exists
local function Tab(kind, ...)
    local parts = { ... }
    return function(content, width)
        local OT = PR.OptionsTab
        if OT then return OT(kind, unpack(parts))(content, width) end
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L, kind, content, width) end
        return L
    end
end

-------------------------------------------------------------------------------
-- Shared sections
-------------------------------------------------------------------------------
local function LayoutRows(S, ref, maxIcons, on)
    S:DependAll(on,
        S:Dropdown("Position", PointItems, Get(ref, "point"), Set(ref, "point", RA),
            "The first icon sits on this point of the health bar."),
        S:Dropdown("Growth", GROWTH, Get(ref, "growth"), Set(ref, "growth", RA)),
        S:Slider("Icon size", 6, 48, 1, Get(ref, "size"), Set(ref, "size", RA), nil, W.PX),
        S:Slider("Spacing", 0, 10, 1, Get(ref, "spacing"), Set(ref, "spacing", RA), nil, W.PX),
        S:Slider("Max icons", 1, maxIcons or 10, 1, Get(ref, "max"), Set(ref, "max", RA)),
        S:Slider("Icons per line", 0, 10, 1, Get(ref, "perRow"), Set(ref, "perRow", RA), "0 (No limit) = everything in one line.", W.NOLIMIT),
        S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x", RP)),
        S:Slider("Offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y", RP)))
end

local function TextRows(S, ref, on)
    S:DependsOn(S:Slider("Font size", 6, 24, 1, Get(ref, "size"), Set(ref, "size", RA)), on)
    S:Skip()
    S:DependAll(on,
        S:Dropdown("Font", FontItems, Get(ref, "font"), Set(ref, "font", RA),
            "\"Global font\" uses the Party & Raid font from General > Style & Colors (or the theme font)."),
        S:Dropdown("Outline", OUTLINES, Get(ref, "outline"), Set(ref, "outline", RA)))
end

-- border / tooltip / time / stacks of an icon row (ref = row table)
local function LookSections(L, kind, key, title, dispel)
    local ref = ARef(kind, key)
    local br = ARef(kind, key, "border")
    local du = ARef(kind, key, "duration")
    local st = ARef(kind, key, "stacks")
    local on = On(ref)

    local S = L:Section(title .. " Style")
    S:DependAll(on,
        S:Slider("Border size", 0, 4, 1, Get(br, "size"), Set(br, "size", RA), nil, W.PX),
        S:Color("Border color", CGet(br, "color"), CSet(br, "color", RA)))
    if dispel then
        S:DependsOn(S:Toggle("Border in the debuff type color", Get(ref, "dispelBorder"), Set(ref, "dispelBorder", RA),
            "Magic, curse, disease, poison and bleed get their color (General > Style & Colors)."), on)
    end
    S:DependsOn(S:Dropdown("Tooltip", TOOLTIPS, Get(ref, "tooltip"), Set(ref, "tooltip", RA),
        "Clicks always go through the icons to the frame (click casting keeps working)."), on)

    S = L:Section(title .. " Remaining Time")
    S:DependAll(on,
        S:Toggle("Cooldown swipe", Get(du, "swipe"), Set(du, "swipe", RA)),
        S:Toggle("Time text", Get(du, "text"), Set(du, "text", RA)))
    local timeOn = Both(on, On(du, "text"))
    S:DependsOn(S:Dropdown("Duration format", GUI.Utils.AURA_DURATION_FORMATS, Get(du, "format"), Set(du, "format", RA),
        "Number only: 9 under a minute and a half, then 2m / 2h."), timeOn)
    TextRows(S, du, timeOn)

    S = L:Section(title .. " Stacks")
    S:DependsOn(S:Toggle("Show stacks", Get(st, "show"), Set(st, "show", RA)), on)
    TextRows(S, st, Both(on, On(st, "show")))
end

-------------------------------------------------------------------------------
-- Section builders (options page + Edit Mode)
-------------------------------------------------------------------------------
local B = {}

function B.Preview(L, kind)
    local S = L:Section("Preview")
    S:Toggle((PR.KIND_LABEL[kind] or kind) .. " preview",
        function() return PR.IsPreviewShown and PR:IsPreviewShown(kind) or false end,
        function(v) if PR.TogglePreview then PR:TogglePreview(kind, v and true or false) end end,
        "Fake members with sample auras. Hidden when combat starts.")
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, "primary")
end

function B.Debuffs(L, kind)
    local ref = ARef(kind, "debuffs")
    local cat = ARef(kind, "debuffs", "categories")

    local S = L:Section("Debuffs")
    local on = On(ref)
    local function Custom() local t = ref() return t and t.mode == "custom" end
    S:Toggle("Show debuffs", Get(ref, "enabled"), Set(ref, "enabled", RA))
    S:DependsOn(S:Dropdown("Show", DEBUFF_MODES, Get(ref, "mode"), Set(ref, "mode", RA),
        "\"Raid relevant\" uses the game's raid frame selection (in and out of combat)."), on)
    S:DependsOn(S:Toggle("Crowd control first", Get(ref, "ccFirst"), Set(ref, "ccFirst", RA),
        "Crowd control effects lead the row (in every mode except \"Custom categories\")."),
        function() return on() and not Custom() end)
    S:DependAll(on,
        S:Toggle("Hide Sated / Exhaustion", Get(ref, "hideLust"), Set(ref, "hideLust", RA),
            "Hides the debuffs left by Bloodlust, Heroism, Time Warp and similar effects."),
        S:Toggle("Only debuffs with a duration", Get(ref, "onlyDuration"), Set(ref, "onlyDuration", RA),
            "Hides permanent debuffs. Crowd control always shows."),
        S:Slider("Max duration", 0, 600, 5, Get(ref, "maxDuration"), Set(ref, "maxDuration", RA),
            "Longer debuffs are hidden. 0 = no limit.", W.SECS))

    S = L:Section("Debuff Categories")
    for _, e in ipairs(DEBUFF_CATS) do
        S:DependsOn(S:Toggle(e[2], Get(cat, e[1]), Set(cat, e[1], RA), e[3]), Both(on, Custom))
    end
    L:Text("Used by \"Custom categories\". Every debuff shows once, even when it fits several categories. " ..
        "Categories the big debuffs take are left out of this row.")

    S = L:Section("Debuff Layout")
    LayoutRows(S, ref, 12, on)
    LookSections(L, kind, "debuffs", "Debuff", true)
end

function B.BigDebuffs(L, kind)
    local ref = ARef(kind, "bigDebuffs")
    local cat = ARef(kind, "bigDebuffs", "categories")
    local on = On(ref)
    local S = L:Section("Big Debuffs")
    S:Toggle("Show big debuffs", Get(ref, "enabled"), Set(ref, "enabled", RA),
        "Boss and important debuffs as larger icons, e.g. in the middle of the frame.")
    S:DependAll(on,
        S:Toggle("Remove them from the debuff row", Get(ref, "exclusive"), Set(ref, "exclusive", RA)),
        S:Toggle("Boss debuffs", Get(cat, "boss"), Set(cat, "boss", RA)),
        S:Toggle("Important debuffs", Get(cat, "important"), Set(cat, "important", RA)),
        S:Toggle("Crowd control", Get(cat, "cc"), Set(cat, "cc", RA)))

    S = L:Section("Big Debuff Layout")
    LayoutRows(S, ref, 6, on)
    LookSections(L, kind, "bigDebuffs", "Big Debuff", true)
end

function B.Buffs(L, kind)
    local ref = ARef(kind, "buffs")
    local on = On(ref)
    local S = L:Section("Buffs")
    S:Toggle("Show buffs", Get(ref, "enabled"), Set(ref, "enabled", RA),
        "A simple buff row. Buff indicators (Party & Raid > Buff Indicators) show chosen spells at chosen places.")
    S:DependAll(on,
        S:Dropdown("Show", BUFF_FILTERS, Get(ref, "filter"), Set(ref, "filter", RA)),
        S:Toggle("Leave out buff indicator spells", Get(ref, "hideIndicatorSpells"), Set(ref, "hideIndicatorSpells", RA),
            "Spells a buff indicator already shows don't show here as well."))

    S = L:Section("Buff Layout")
    LayoutRows(S, ref, 12, on)
    LookSections(L, kind, "buffs", "Buff", false)
end

function B.Private(L, kind)
    local ref = ARef(kind, "private")
    local S = L:Section("Private Auras")
    S:Toggle("Show private auras", Get(ref, "enabled"), Set(ref, "enabled", RP))
    S:DependAll(On(ref),
        S:Slider("Number of icons", 1, 6, 1, Get(ref, "num"), Set(ref, "num", RP)),
        S:Toggle("Cooldown swipe", Get(ref, "cooldown"), Set(ref, "cooldown", RP)),
        S:Toggle("Countdown numbers", Get(ref, "countdown"), Set(ref, "countdown", RP)),
        S:Dropdown("Position", PointItems, Get(ref, "point"), Set(ref, "point", RP)),
        S:Dropdown("Growth", GROWTH, Get(ref, "growth"), Set(ref, "growth", RP)),
        S:Slider("Icon size", 8, 48, 1, Get(ref, "size"), Set(ref, "size", RP), nil, W.PX),
        S:Slider("Spacing", 0, 10, 1, Get(ref, "spacing"), Set(ref, "spacing", RP), nil, W.PX),
        S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x", RP)),
        S:Slider("Offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y", RP)))
    L:Text("Private auras are encounter debuffs the game keeps hidden from addons and draws itself. " ..
        "Only their number, size and position can be changed.")
end

function B.EditNote(L)
    L:Text("Buff indicators: Party & Raid > Buff Indicators. Missing raid buffs: Party & Raid > Auras > Missing Buffs.")
end

-- Buff indicators on a frame group: one switch per indicator. No own setting -
-- each switch is the indicator's "Show on" tick for this group (the same as
-- in the indicator editor). Switched-off indicators keep their ticks.
local IND_ROW_H = 26
local function SetOnLayout(ind, kind, on)
    if type(ind.showOn) ~= "table" then ind.showOn = {} end
    ind.showOn[kind] = on and true or false
end

local function LayoutIndicatorPicker(width, kind)
    local f = CreateFrame("Frame")
    f:SetSize(width, IND_ROW_H * 5 + 12)
    GUI:CreateBackdrop(f)
    T:Bind(f, function(_, th)
        local r, g, b = th:Color("panel")
        GUI:SetBackdropColor(f, r * 0.8, g * 0.8, b * 0.8, 0.9)
        GUI:SetBorderColor(f, th:Color("border"))
    end, "style")
    local sf, child = W:ScrollArea(f)
    sf:SetPoint("TOPLEFT", 4, -4)
    sf:SetPoint("BOTTOMRIGHT", -4, 4)
    child:SetWidth(width - 8)
    local empty = W:Text(f, 11, "textDim")
    empty:SetPoint("CENTER")
    empty:SetText("No buff indicators yet (Party & Raid > Buff Indicators).")
    f.rows, f.sig = {}, nil
    local function Find(id)
        local t = PR:AuraIndicators()
        for _, ind in ipairs(t and t.list or {}) do if ind.id == id then return ind end end
    end
    function f:Refresh()
        local t = PR:AuraIndicators()
        local list = t and t.list or {}
        local parts = {}
        for _, ind in ipairs(list) do parts[#parts + 1] = ind.id .. "=" .. tostring(ind.name) .. tostring(ind.enabled) end
        local sig = table.concat(parts, ",")
        if sig ~= self.sig then
            self.sig = sig
            for _, r in ipairs(self.rows) do r:Hide() end
            self.rows = {}
            for i, ind in ipairs(list) do
                local id = ind.id
                local label = tostring(ind.name) .. (ind.enabled and "" or ("  |cff808080(" .. GUI:Tr("switched off") .. ")|r"))
                local tg = W:Toggle(child, label, function()
                    local cur = Find(id)
                    return cur and PR:IndicatorShowsOn(cur, kind) or false
                end, function(v)
                    local cur = Find(id)
                    if not cur then return end
                    SetOnLayout(cur, kind, v and true or false)
                    RA()
                    GUI:NotifySettingsChanged()
                end)
                tg:SetPoint("TOPLEFT", 8, -(i - 1) * IND_ROW_H - 2)
                self.rows[i] = tg
            end
            child:SetHeight(math.max(1, #list * IND_ROW_H))
            empty:SetShown(#list == 0)
        end
        for _, r in ipairs(self.rows) do W:Refresh(r) end
        if sf.ScrollTo then sf:ScrollTo(sf:GetVerticalScroll()) end
    end
    f:Refresh()
    return f
end

function B.LayoutIndicators(L, kind)
    local S = L:Section("Buff Indicators on These Frames")
    S:Custom(nil, LayoutIndicatorPicker(S:GetWidth() - 28, kind), true)
    L:Text("The same ticks as \"Show on\" in each indicator (Party & Raid > Buff Indicators > Indicators).")
end
PR.IndicatorKindSection = function(_, L, kind) B.LayoutIndicators(L, kind) end

-------------------------------------------------------------------------------
-- Shared helpers of the list editors
-------------------------------------------------------------------------------
local sel                     -- selected indicator id
local fsel                    -- selected filter id
local tileSel, effSel = {}, {}  -- per layout: selected tile id / effect category
local DUMMY = U.DeepCopy(PR.INDICATOR_DEFAULTS or {})
local DUMMY_TILE = U.DeepCopy(PR.TILE_DEFAULTS or {})
local DUMMY_EFF = U.DeepCopy(PR.EFFECT_DEFAULTS or {})

local ROLE_LABEL = { TANK = "Tanks", HEALER = "Healers", DAMAGER = "Damage", NONHEALER = "Non-healers" }
local TILE_TYPES = Items({ { "icons", "Icons" }, { "square", "Colored squares" }, { "healthcolor", "Health bar color" },
                           { "bar", "Duration bars" } })
local TILE_TYPE_LABEL = {}
for _, it in ipairs(TILE_TYPES) do TILE_TYPE_LABEL[it.value] = it.text end

local function SpellLabel(id)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
    return name or "Unknown spell", icon or 134400
end

-- one spell of a list: icon, name, ID, optional on/off switch, remove button
local function SpellRow(parent, width, id, onRemove, get, set)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 26)
    local name, icon = SpellLabel(id)
    local tex = f:CreateTexture(nil, "ARTWORK")
    tex:SetSize(22, 22)
    tex:SetPoint("LEFT", 0, 0)
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    tex:SetTexture(icon)
    local fs = W:Text(f, 12)
    fs:SetPoint("LEFT", tex, "RIGHT", 8, 0)
    fs:SetText(("%s  |cFF808080%d|r"):format(name, id))
    local b = W:Button(f, "Remove", 80, 20, onRemove, "danger")
    b:SetPoint("RIGHT", 0, 0)
    if get and set then
        local tg = W:Toggle(f, nil, get, set)
        tg:SetPoint("RIGHT", b, "LEFT", -12, 0)
        if tg.Refresh then tg:Refresh() end
    end
    f.layoutHeight = 26
    return f
end

local function ParseIDs(v)
    local out = {}
    for id in tostring(v or ""):gmatch("%d+") do
        local n = tonumber(id)
        if n and n > 0 then out[#out + 1] = n end
    end
    return out
end

local function ScopeText(ind)
    local names = {}
    for _, r in ipairs(PR.ROLE_SCOPES or {}) do
        if ind.roles and ind.roles[r] then names[#names + 1] = ROLE_LABEL[r] end
    end
    local specs = {}
    for id in pairs(ind.specs or {}) do specs[#specs + 1] = PR:SpecLabel(id) end
    table.sort(specs)
    for _, s in ipairs(specs) do names[#names + 1] = s end
    if #names == 0 then return "all specs" end
    return table.concat(names, ", ")
end

local function IndicatorItems()
    local out = {}
    local t = PR:AuraIndicators()
    for _, ind in ipairs(t and t.list or {}) do
        local text = ("%s%s|r  |cFF808080%s, %s, %d|r"):format(ind.enabled and "|cFFFFFFFF" or "|cFF808080", ind.name,
            TYPE_LABEL[ind.type] or ind.type, ScopeText(ind), #PR:IndicatorSpells(ind))
        out[#out + 1] = { value = ind.id, text = text }
    end
    if #out == 0 then out[1] = { value = 0, text = "No indicators yet" } end
    return out
end

local dynTabs = setmetatable({}, { __mode = "k" })
local profileGen = 0         -- bumped per profile change; stale pages rebuild lazily
local function DynamicTab(build)
    return function(content, width)
        local D = {}
        function D:Rebuild()
            self.gen = profileGen
            if self.page then self.page:Hide() end
            local page = CreateFrame("Frame", nil, content)
            page:SetPoint("TOPLEFT")
            page:SetWidth(width + 16)
            local L = W:Layout(page, width)
            build(L, self)
            L:CloseSection()
            content:SetHeight(page:GetHeight())
            self.page, self.L = page, L
        end
        function D:Refresh()
            if self.gen ~= profileGen then self:Rebuild() return end
            if self.L then self.L:Refresh() end
        end
        D:Rebuild()
        dynTabs[D] = true
        return D
    end
end

local function LookRowsOf(L, ref, title, dispel)
    local br = function() local t = ref() return t and t.border end
    local du = function() local t = ref() return t and t.duration end
    local st = function() local t = ref() return t and t.stacks end
    local S = L:Section(title .. " Style")
    S:Slider("Border size", 0, 4, 1, Get(br, "size"), Set(br, "size", RA), nil, W.PX)
    S:Color("Border color", CGet(br, "color"), CSet(br, "color", RA))
    if dispel then
        S:Toggle("Border in the debuff type color", Get(ref, "dispelBorder"), Set(ref, "dispelBorder", RA))
        S:Dropdown("Tooltip", TOOLTIPS, Get(ref, "tooltip"), Set(ref, "tooltip", RA))
    end
    S = L:Section(title .. " Remaining Time")
    S:Toggle("Cooldown swipe", Get(du, "swipe"), Set(du, "swipe", RA))
    S:Toggle("Time text", Get(du, "text"), Set(du, "text", RA))
    local timeOn = On(du, "text")
    S:DependsOn(S:Dropdown("Duration format", GUI.Utils.AURA_DURATION_FORMATS, Get(du, "format"), Set(du, "format", RA),
        "Number only: 9 under a minute and a half, then 2m / 2h."), timeOn)
    TextRows(S, du, timeOn)
    S = L:Section(title .. " Stacks")
    S:Toggle("Show stacks", Get(st, "show"), Set(st, "show", RA))
    TextRows(S, st, On(st, "show"))
end

-------------------------------------------------------------------------------
-- Buff indicators (list editor)
--   Preview on top (the indicator being edited shows on every preview frame
--   with an accent outline), the indicators as cards, then the editor in
--   three steps: which buffs / look / when active.
-------------------------------------------------------------------------------
local indPage = {}            -- .D = dynamic tab of the page
local scopeCustom = {}        -- [indicator id] = true: custom scope rows stay open

local TYPE_HELP = {
    icon = "Shows the spell icons with swipe, time left and stacks.",
    square = "A colored square per spell, every spell on its own fixed spot.",
    bar = "A small bar per spell that runs out with the buff.",
    healthcolor = "The health bar takes the color while one of the buffs is on the member.",
    border = "A colored border around the frame while one of the buffs is on the member.",
}

local function PlayerClass() local _, c = UnitClass("player") return c end
local function ClassName(c)
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[c or ""]) or c or "class"
end
local function SpellKnownToClient(id)
    return C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id) ~= nil
end

-- the spells of the picker: buff lists of the class's specs (current spec
-- first) + buffs every spec of the class has; spells the client lacks are left out
local function PickerSpells()
    local out, seen = {}, {}
    local function Add(id)
        if seen[id] then return end
        seen[id] = true
        if SpellKnownToClient(id) then out[#out + 1] = id end
    end
    local cls, cur = PlayerClass(), PR:CurrentSpecID()
    local order = { cur }
    for _, sid in ipairs((PR.CLASS_SPECS or {})[cls or ""] or {}) do
        if sid ~= cur then order[#order + 1] = sid end
    end
    for _, sid in ipairs(order) do
        local b = PR.SPEC_BUFFS and PR.SPEC_BUFFS[sid]
        if b then
            for _, id in ipairs(b.main) do Add(id) end
            for _, id in ipairs(b.more) do Add(id) end
        end
    end
    for _, id in ipairs((PR.CLASS_BUFFS or {})[cls or ""] or {}) do Add(id) end
    return out
end

-- scope ("when active") as one choice -------------------------------------------
local function Count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end

local function ClassSpecList() return (PR.CLASS_SPECS or {})[PlayerClass() or ""] or {} end

local function ScopeKey(ind)
    local nS, nR = Count(ind.specs), Count(ind.roles)
    if nS == 0 and nR == 0 then return "always" end
    if nS == 0 and nR == 1 and ind.roles.HEALER then return "healer" end
    if nR == 0 then
        local own = {}
        for _, sid in ipairs(ClassSpecList()) do own[sid] = true end
        if GUI.isForever then
            local all = nS == #ClassSpecList()
            for sid in pairs(ind.specs) do if not own[sid] then all = false end end
            if all and nS > 0 then return "class" end
        elseif nS == 1 then
            local sid = next(ind.specs)
            if own[sid] then return "spec:" .. sid end
        end
    end
    return "custom"
end

local function ScopeItems()
    local items = { { value = "always", text = "Always" }, { value = "healer", text = "While I play a healer" } }
    if GUI.isForever then
        items[#items + 1] = { value = "class", text = "Only on my " .. ClassName(PlayerClass()) }
    else
        for _, sid in ipairs(ClassSpecList()) do
            items[#items + 1] = { value = "spec:" .. sid, text = "Only as " .. PR:SpecLabel(sid) }
        end
    end
    items[#items + 1] = { value = "custom", text = "Custom selection" }
    return items
end

local function ApplyScope(ind, key)
    if key == "custom" then
        scopeCustom[ind.id] = true
        return
    end
    scopeCustom[ind.id] = nil
    wipe(ind.specs)
    wipe(ind.roles)
    if key == "healer" then
        ind.roles.HEALER = true
    elseif key == "class" then
        for _, sid in ipairs(ClassSpecList()) do ind.specs[sid] = true end
    else
        local sid = tonumber(key:match("^spec:(%d+)$"))
        if sid then ind.specs[sid] = true end
    end
end

-- short scope text for the cards
local function ScopeShort(ind)
    local k = ScopeKey(ind)
    if k == "always" then return "always" end
    if k == "healer" then return "healers" end
    if k == "class" then return ClassName(PlayerClass()) end
    local sid = tonumber(k:match("^spec:(%d+)$"))
    if sid then return PR:SpecLabel(sid) end
    -- custom: roles by name, specializations as a count
    local parts = {}
    for _, r in ipairs(PR.ROLE_SCOPES or {}) do
        if ind.roles[r] then parts[#parts + 1] = (ROLE_LABEL[r] or r):lower() end
    end
    local n = Count(ind.specs)
    if n == 1 then
        parts[#parts + 1] = PR:SpecLabel(next(ind.specs))
    elseif n > 1 then
        parts[#parts + 1] = n .. " specs"
    end
    return table.concat(parts, " + ")
end

-- the indicator open in the editor, while its page is the visible one
-- (Auras.lua paints it on every preview frame with an accent outline)
function PR:IndicatorFocus()
    local D = indPage.D
    if not (D and sel) then return nil end
    local O = GUI.Options
    local h = O and O.currentHolder
    if not (O and O.frame and O.frame:IsShown() and h and h.layout == D) then return nil end
    return sel
end

-- the options page preview strip as well (OptionsPreview.lua)
local function QueueStrip()
    local O = GUI.Options
    if O and O.QueuePreviewRefresh then O:QueuePreviewRefresh() end
end

local function RepaintPreview()
    if PR.RefreshPreview then PR:RefreshPreview() end
    QueueStrip()
end

-- one indicator card: icon, name, summary, up / down, on / off
local function IndicatorCard(width, ind, isSel, onSelect, onMove, onToggle)
    local f = CreateFrame("Button", nil, UIParent)
    f:SetSize(width, 24)
    local bg = W:Tex(f, "BACKGROUND")
    bg:SetAllPoints()
    local edge = W:Tex(f, "ARTWORK")
    edge:SetPoint("TOPLEFT")
    edge:SetPoint("BOTTOMLEFT")
    edge:SetWidth(3)
    local spells = PR:IndicatorSpells(ind)
    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("LEFT", 10, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local tex = spells[1] and C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spells[1])
    icon:SetTexture(tex or 134400)
    icon:SetDesaturated(not ind.enabled)
    local tg = W:Toggle(f, nil, function() return ind.enabled end, function(v) onToggle(v) end)
    tg:SetPoint("RIGHT", -8, 0)
    if tg.Refresh then tg:Refresh() end
    local down = W:Button(f, "Down", 52, 20, function() onMove(1) end)
    down:SetPoint("RIGHT", tg, "LEFT", -12, 0)
    local up = W:Button(f, "Up", 40, 20, function() onMove(-1) end)
    up:SetPoint("RIGHT", down, "LEFT", -4, 0)
    local name = W:Text(f, 12, ind.enabled and "text" or "textDim")
    name:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    name:SetText(ind.name)
    if (name:GetUnboundedStringWidth() or 0) > 200 then name:SetWidth(200) end
    -- summary: cut with "..." before the buttons
    local info = W:Text(f, 11, "textDim")
    info:SetPoint("LEFT", name, "RIGHT", 10, 0)
    info:SetPoint("RIGHT", up, "LEFT", -10, 0)
    local where = ShowOnText(ind)
    info:SetText((("%s  \194\183  %s  \194\183  %s"):format(GUI:Tr(TYPE_LABEL[ind.type] or ind.type),
        GUI:Tr(#spells == 1 and "%d spell" or "%d spells"):format(#spells), GUI:Tr(ScopeShort(ind))))
        .. (where and ("  \194\183  " .. where) or ""))
    local function Paint(hover)
        local r, g, b = T:Accent()
        if isSel then
            bg:SetVertexColor(r * 0.22, g * 0.22, b * 0.22, 0.9)
            edge:SetVertexColor(r, g, b, 1)
            edge:Show()
        else
            bg:SetVertexColor(1, 1, 1, hover and 0.07 or 0.03)
            edge:Hide()
        end
    end
    Paint(false)
    f:SetScript("OnEnter", function() Paint(true) end)
    f:SetScript("OnLeave", function() Paint(false) end)
    f:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        onSelect()
    end)
    f.Refresh = function() Paint(false) end
    f.layoutHeight = 24
    return f
end

-- clickable spell icons (accent frame = tracked by the indicator)
local PICK, PICK_GAP = 30, 6
local function SpellPicker(width, spells, isOn, onClick)
    local per = math.max(1, math.floor((width + PICK_GAP) / (PICK + PICK_GAP)))
    local rows = math.ceil(#spells / per)
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(width, math.max(1, rows) * (PICK + PICK_GAP) - PICK_GAP)
    local buttons = {}
    for i, id in ipairs(spells) do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(PICK, PICK)
        b:SetPoint("TOPLEFT", ((i - 1) % per) * (PICK + PICK_GAP), -math.floor((i - 1) / per) * (PICK + PICK_GAP))
        GUI:CreateBackdrop(b)
        local t = b:CreateTexture(nil, "ARTWORK")
        t:SetPoint("TOPLEFT", 2, -2)
        t:SetPoint("BOTTOMRIGHT", -2, 2)
        t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        t:SetTexture((C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)) or 134400)
        b.tex, b.id = t, id
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetSpellByID, GameTooltip, self.id)
            GameTooltip:AddLine(isOn(self.id) and "Click: stop tracking" or "Click: track this buff", 0.19, 0.82, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        b:SetScript("OnClick", function(self)
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            onClick(self.id)
        end)
        buttons[i] = b
    end
    function f:Refresh()
        local r, g, bl = T:Accent()
        for _, b in ipairs(buttons) do
            local on = isOn(b.id)
            b.tex:SetDesaturated(not on)
            b.tex:SetAlpha(on and 1 or 0.45)
            GUI:SetBackdropColor(b, 0, 0, 0, 0.6)
            GUI:SetBorderSize(b, on and 2 or 1)
            if on then GUI:SetBorderColor(b, r, g, bl, 1) else GUI:SetBorderColor(b, 0, 0, 0, 1) end
        end
    end
    f:Refresh()
    f.layoutHeight = f:GetHeight()
    return f
end

-- a free corner for a new placed indicator (not used by the debuff / buff
-- rows or by another indicator active for this spec)
local CORNERS = { "TOPLEFT", "BOTTOMLEFT", "TOPRIGHT", "BOTTOMRIGHT", "LEFT", "RIGHT" }
local function FreeCorner()
    local used = {}
    for _, kind in ipairs({ "party", "raid" }) do
        local a = PR:L(kind).auras
        if a.debuffs.enabled then used[a.debuffs.point] = true end
        if a.buffs.enabled then used[a.buffs.point] = true end
        if a.private.enabled then used[a.private.point] = true end
    end
    for _, ind in ipairs(PR:AuraIndicators().list) do
        if ind.enabled and ind.type ~= "healthcolor" and ind.type ~= "border" and PR:IndicatorInScope(ind) then
            used[ind.point] = true
        end
    end
    for _, p in ipairs(CORNERS) do
        if not used[p] then return p end
    end
    return "TOPLEFT"
end

local function CornerSetup(o, point)
    o.point = point
    o.growth = point:find("RIGHT") and "LEFT" or "RIGHT"
    o.x = point:find("RIGHT") and -2 or 2
    o.y = point:find("TOP") and -2 or (point:find("BOTTOM") and 2 or 0)
end

-- "Quick setup": one icon indicator with the main buffs of the current spec
local function QuickSetup()
    local sid = PR:CurrentSpecID()
    local cls = PlayerClass()
    local b = sid and PR.SPEC_BUFFS and PR.SPEC_BUFFS[sid]
    if GUI.isForever and not b then
        for _, s in ipairs(ClassSpecList()) do
            if PR.SPEC_BUFFS and PR.SPEC_BUFFS[s] then b = PR.SPEC_BUFFS[s] break end
        end
    end
    local spells = {}
    for _, id in ipairs(b and b.main or (PR.CLASS_BUFFS or {})[cls or ""] or {}) do
        if SpellKnownToClient(id) then spells[#spells + 1] = id end
    end
    local label = sid and PR:SpecLabel(sid) or ClassName(cls)
    if #spells == 0 then
        GUI:Print("No buffs to track known for " .. label .. ". Add spells to a new indicator instead.")
        return nil
    end
    local name = label .. (b and " Buffs" or " Externals")
    for _, ind in ipairs(PR:AuraIndicators().list) do
        if ind.name == name then return ind end
    end
    local o = { name = name, type = "icon", spells = spells, ownOnly = true, size = 14, max = math.min(#spells, 5),
                spacing = 1, specs = {}, roles = {} }
    if sid then
        o.specs[sid] = true
    elseif GUI.isForever then
        for _, s in ipairs(ClassSpecList()) do o.specs[s] = true end
    end
    CornerSetup(o, FreeCorner())
    return PR:AddIndicator(o)
end

local function IndicatorPage(L, D)
    local t = PR:AuraIndicators()
    if not t then
        L:Text("Indicators are available once the profile is loaded.")
        return
    end
    if sel and not PR:FindIndicator(sel) then sel = nil end
    if not sel and t.list[1] then sel = t.list[1].id end
    local function Re()
        C_Timer.After(0, function()
            D:Rebuild()
            RepaintPreview()
        end)
    end

    -- preview -------------------------------------------------------------------
    local S = L:Section("Preview")
    for _, kind in ipairs({ "party", "raid" }) do
        S:Toggle((PR.KIND_LABEL and PR.KIND_LABEL[kind] or kind) .. " preview",
            function() return PR.IsPreviewShown and PR:IsPreviewShown(kind) or false end,
            function(v) if PR.TogglePreview then PR:TogglePreview(kind, v and true or false) end end,
            "Fake members with sample auras. Hidden when combat starts.")
    end
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end)
    L:Text("The indicator you edit below shows on every preview frame, framed in the accent color.")

    -- the list ------------------------------------------------------------------
    S = L:Section("Your Indicators")
    local cardW = S:GetWidth() - 28
    for _, ind in ipairs(t.list) do
        local id = ind.id
        S:Custom(nil, IndicatorCard(cardW, ind, id == sel,
            function() sel = id; Re() end,
            function(dir) PR:MoveIndicator(id, dir); RA(); Re() end,
            function(v) local r = PR:FindIndicator(id); if r then r.enabled = v and true or false end; RA(); Re() end), true)
    end
    if not t.list[1] then L:Text("No indicators yet: start with \"Quick setup\" or \"New indicator\".") end
    local spec = PR:CurrentSpecID()
    S:Button(nil, "Quick setup for " .. (spec and PR:SpecLabel(spec) or ClassName(PlayerClass())), function()
        local ind = QuickSetup()
        if ind then sel = ind.id end
        RA()
        Re()
    end, "primary", "Creates an icon indicator with the main buffs of your current specialization on a free corner.")
    S:Button(nil, "New indicator", function()
        local o = { name = "Indicator " .. (#t.list + 1) }
        CornerSetup(o, FreeCorner())
        local ind = PR:AddIndicator(o)
        if ind then sel = ind.id end
        RA()
        Re()
    end, nil, "An empty indicator: pick its buffs below.")
    S:DangerButton(nil, "Restore starter indicators", function()
        t.list = {}
        t.seeded = false
        sel = nil
        PR:AuraIndicators()
        RA()
        Re()
    end, "Replace every buff indicator with the starter set (HoTs for healers + defensives)?")
    L:Text("Click a card to edit it. The game matches the spells itself, so indicators keep working in dungeons and " ..
        "raids where aura data is hidden from addons.")

    local ind = sel and PR:FindIndicator(sel)
    if not ind then return end
    local id = ind.id
    local ref = function() return PR:FindIndicator(id) or DUMMY end
    local typ = ind.type

    -- 1. which buffs -------------------------------------------------------------
    L:Header("Edit: " .. ind.name)
    S = L:Section("1. Which Buffs")
    S:Edit("Name", Get(ref, "name"), function(v)
        v = v and v:gsub("^%s+", ""):gsub("%s+$", "") or ""
        if v ~= "" then ref().name = v; Re() end
    end)
    S:Toggle("Only my buffs", Get(ref, "ownOnly"), Set(ref, "ownOnly", RA),
        "On: only buffs you cast. Off: the same buffs from other players count too.")
    local picks = PickerSpells()
    local inPicker = {}
    for _, s in ipairs(picks) do inPicker[s] = true end
    if #picks > 0 then
        local function Has(s)
            for _, x in ipairs(ref().spells) do if x == s then return true end end
            return false
        end
        S:Custom(nil, SpellPicker(S:GetWidth() - 28, picks, Has, function(s)
            local list = ref().spells
            for i, x in ipairs(list) do
                if x == s then table.remove(list, i); RA(); Re() return end
            end
            list[#list + 1] = s
            RA()
            Re()
        end), true)
        L:Text("Your class's buffs: click an icon to track it (accent frame = tracked).")
    end

    local F = PR:AuraFilters()
    S = L:Section("Buff Groups")
    for _, f in ipairs(F and F.list or {}) do
        local fid = f.id
        S:Toggle(("%s (%d)"):format(f.name, #PR:FilterSpells(f)), function() return ref().filters[fid] and true or false end,
            function(v)
                ref().filters[fid] = v and true or nil
                RA()
                Re()
            end)
    end
    if not (F and F.list[1]) then S:Skip() end
    L:Text(("A group adds all of its spells (edit the groups on the Buff Filters tab). This indicator tracks %d spells."):format(
        #PR:IndicatorSpells(ref())))

    S = L:Section("More Spells")
    S:Edit("Add spell ID", function() return "" end, function(v)
        local list = ref().spells
        local has, added = {}, false
        for _, s in ipairs(list) do has[s] = true end
        for _, n in ipairs(ParseIDs(v)) do
            if not has[n] then list[#list + 1] = n; has[n] = true; added = true end
        end
        if added then RA(); Re() end
    end, false, "Any other buff: type its spell ID and press Enter (several IDs: separate them with spaces or commas). " ..
        "Find IDs on wowhead.com.")
    S:Skip()
    for i, spell in ipairs(ind.spells) do
        if not inPicker[spell] then
            S:Custom(nil, SpellRow(S, S:GetWidth() - 28, spell, function()
                local list = ref().spells
                if list[i] == spell then table.remove(list, i) end
                RA()
                Re()
            end), true)
        end
    end

    -- 2. look --------------------------------------------------------------------
    S = L:Section("2. Look")
    S:Dropdown("Type", IND_TYPES, Get(ref, "type"), Set(ref, "type", function() RA(); Re() end))
    L:Text(TYPE_HELP[typ] or "")

    S = L:Section("Show On")
    local function OnRef() local t = ref() if t and type(t.showOn) ~= "table" then t.showOn = {} end return t and t.showOn end
    for _, k in ipairs(SHOW_ON) do
        S:Toggle(k[2], function() local s = OnRef() return s and s[k[1]] and true or false end,
            function(v) local s = OnRef() if s then s[k[1]] = v and true or false end RA() end, k[3])
    end

    S = L:Section(typ == "healthcolor" and "Color" or (typ == "border" and "Border" or "Position & Size"))
    if typ == "healthcolor" then
        S:Color("Color", CGet(ref, "color"), CSet(ref, "color", RA), true, "Tints the current health while a listed buff is on the member.")
    elseif typ == "border" then
        S:Color("Color", CGet(ref, "color"), CSet(ref, "color", RA), true)
        S:Slider("Border size", 1, 6, 1, Get(ref, "borderSize"), Set(ref, "borderSize", RA), nil, W.PX)
    else
        S:Dropdown("Position", PointItems, Get(ref, "point"), Set(ref, "point", RA),
            "The first icon sits on this point of the health bar.")
        S:Dropdown("Growth", GROWTH, Get(ref, "growth"), Set(ref, "growth", RA))
        if typ == "bar" then
            S:Slider("Bar length", 4, 120, 1, Get(ref, "barWidth"), Set(ref, "barWidth", RA), nil, W.PX)
            S:Slider("Bar thickness", 2, 30, 1, Get(ref, "barHeight"), Set(ref, "barHeight", RA), nil, W.PX)
            S:Dropdown("Orientation", ORIENTATION, Get(ref, "orientation"), Set(ref, "orientation", RA))
            S:Color("Color", CGet(ref, "color"), CSet(ref, "color", RA), true)
        else
            S:Slider("Size", 4, 48, 1, Get(ref, "size"), Set(ref, "size", RA), nil, W.PX)
            if typ == "icon" then
                S:Slider("Max icons", 1, 10, 1, Get(ref, "max"), Set(ref, "max", RA))
            else
                S:Color("Color", CGet(ref, "color"), CSet(ref, "color", RA), true)
            end
        end
        S:Slider("Spacing", 0, 10, 1, Get(ref, "spacing"), Set(ref, "spacing", RA), nil, W.PX)
        S:Slider("Icons per line", 0, 10, 1, Get(ref, "perRow"), Set(ref, "perRow", RA), "0 = everything in one line.")
        S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x", RP))
        S:Slider("Offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y", RP))
        if typ ~= "icon" then
            L:Text("Squares and bars keep a fixed place per spell (in the order of the spell list).")
        end
    end

    if typ == "icon" or typ == "square" then
        local ib = function() return ref().iconBorder end
        S = L:Section("Style")
        S:Toggle("Cooldown swipe", Get(ref, "swipe"), Set(ref, "swipe", RA))
        S:Skip()
        S:Slider("Border size", 0, 4, 1, Get(ib, "size"), Set(ib, "size", RA), nil, W.PX)
        S:Color("Border color", CGet(ib, "color"), CSet(ib, "color", RA))
        if typ == "icon" then
            local du = function() return ref().duration end
            local st = function() return ref().stacks end
            local th = function() return ref().threshold end
            local pa = function() return ref().pandemic end
            local timeOn = On(du, "text")
            S = L:Section("Remaining Time")
            S:Toggle("Time text", Get(du, "text"), Set(du, "text", RA))
            S:DependsOn(S:Dropdown("Duration format", GUI.Utils.AURA_DURATION_FORMATS, Get(du, "format"), Set(du, "format", RA),
                "Number only: 9 under a minute and a half, then 2m / 2h."), timeOn)
            TextRows(S, du, timeOn)
            S:DependsOn(S:Toggle("Recolor low time", Get(th, "enabled"), Set(th, "enabled", RA),
                "The time text changes color below the threshold (needs \"Time text\")."), timeOn)
            S:DependAll(Both(timeOn, On(th)),
                S:Slider("Low time threshold", 1, 30, 1, Get(th, "seconds"), Set(th, "seconds", RA), nil, W.SECS),
                S:Color("Low time color", CGet(th, "color"), CSet(th, "color", RA)))
            S = L:Section("Pandemic")
            S:Toggle("Pandemic border", Get(pa, "enabled"), Set(pa, "enabled", RA),
                "A border while refreshing the buff loses nothing (the last 30% of its duration), when the game supports it.")
            S:DependAll(On(pa),
                S:Slider("Border size", 1, 4, 1, Get(pa, "size"), Set(pa, "size", RA), nil, W.PX),
                S:Color("Border color", CGet(pa, "color"), CSet(pa, "color", RA)))
            S = L:Section("Stacks")
            S:Toggle("Show stacks", Get(st, "show"), Set(st, "show", RA))
            TextRows(S, st, On(st, "show"))
        end
    end

    -- 3. when active ----------------------------------------------------------------
    S = L:Section("3. When Active")
    S:Dropdown("Active", ScopeItems, function()
        if scopeCustom[id] then return "custom" end
        return ScopeKey(ref())
    end, function(v)
        ApplyScope(ref(), v)
        RA()
        Re()
    end, "Depends on the specialization YOU play - not on the member's.")
    L:Text("Example: \"Only as Restoration Druid\" hides the indicator while you play Feral. " ..
        "Indicators of other specs keep their settings.")
    if scopeCustom[id] or ScopeKey(ind) == "custom" then
        local specs = function() return ref().specs end
        local roles = function() return ref().roles end
        S = L:Section("Custom Selection")
        for _, role in ipairs(PR.ROLE_SCOPES or {}) do
            S:Toggle("While I play " .. (ROLE_LABEL[role] or role):lower(), Get(roles, role), function(v)
                ref().roles[role] = v and true or nil
                RA()
                Re()
            end, role == "NONHEALER" and "Tank and damage specializations." or nil)
        end
        local own = {}
        if GUI.isForever then
            local list = ClassSpecList()
            for _, s in ipairs(list) do own[s] = true end
            S:Toggle("On my " .. ClassName(PlayerClass()), function() return PR.ClassInSpecs(ref().specs or {}) end, function(v)
                for _, s in ipairs(list) do ref().specs[s] = v and true or nil end
                RA()
                Re()
            end, "WoW Forever has one specialization per class.")
        else
            for _, s in ipairs(ClassSpecList()) do
                own[s] = true
                S:Toggle("As " .. PR:SpecLabel(s), Get(specs, s), function(v)
                    ref().specs[s] = v and true or nil
                    RA()
                    Re()
                end)
            end
        end
        local others = {}
        for s in pairs(ind.specs) do
            if not own[s] then others[#others + 1] = PR:SpecLabel(s) end
        end
        if #others > 0 then
            table.sort(others)
            L:Text("Also active for: " .. table.concat(others, ", ") .. " (other classes).")
        end
        L:Text("Nothing checked = always active. Any checked entry that matches turns the indicator on.")
    end

    S = L:Section("Manage")
    S:DangerButton(nil, "Delete indicator", function()
        PR:RemoveIndicator(id)
        scopeCustom[id] = nil
        sel = nil
        RA()
        Re()
    end, ("Delete the indicator |cff30d1ff%s|r?"):format(ind.name))
end

-------------------------------------------------------------------------------
-- Buff filters (library editor)
-------------------------------------------------------------------------------
local function FilterItems()
    local out = {}
    local F = PR:AuraFilters()
    for _, f in ipairs(F and F.list or {}) do
        out[#out + 1] = { value = f.id, text = ("%s  |cFF808080%d of %d spells%s|r"):format(f.name, #PR:FilterSpells(f),
            #f.spells, f.preset and ", preset" or "") }
    end
    if #out == 0 then out[1] = { value = 0, text = "No filters yet" } end
    return out
end

local function FilterPage(L, D)
    local F = PR:AuraFilters()
    if not F then
        L:Text("Filters are available once the profile is loaded.")
        return
    end
    if fsel and not PR:FindFilter(fsel) then fsel = nil end
    if not fsel and F.list[1] then fsel = F.list[1].id end
    local function Re() C_Timer.After(0, function() D:Rebuild() end) end

    local S = L:Section("Buff Filters")
    S:Button(nil, "New filter", function()
        local f = PR:AddFilter()
        if f then fsel = f.id end
        RA()
        Re()
    end, "primary", "A filter is a named list of spells that any number of indicators can use.")
    S:Dropdown("Edit filter", FilterItems, function() return fsel or 0 end,
        function(v) if v ~= 0 then fsel = v; Re() end end)
    L:Text("The presets (defensives, externals, raid cooldowns, heals, movement ...) are a starting point: switch " ..
        "single spells off, add your own or create new filters. Changes apply to every indicator using the filter.")

    local f = fsel and PR:FindFilter(fsel)
    if not f then return end
    local fid = f.id
    local ref = function() return PR:FindFilter(fid) or { spells = {}, off = {}, name = "" } end

    S = L:Section("Filter: " .. f.name)
    S:Edit("Name", Get(ref, "name"), function(v)
        v = v and v:gsub("^%s+", ""):gsub("%s+$", "") or ""
        if v ~= "" then ref().name = v; RA(); Re() end
    end)
    S:DangerButton(nil, "Delete filter", function()
        PR:RemoveFilter(fid)
        fsel = nil
        RA()
        Re()
    end, ("Delete the filter |cff30d1ff%s|r? Indicators using it lose its spells."):format(f.name))
    if f.preset then
        S:Button(nil, "Restore curated spells", function()
            PR:RestoreFilterPreset(fid)
            RA()
            Re()
        end, nil, "Adds the preset's spells back and switches them on. Your own spells stay.")
    end
    local users = {}
    for _, ind in ipairs(PR:AuraIndicators().list) do
        if ind.filters[fid] then users[#users + 1] = ind.name end
    end
    L:Text(#users > 0 and ("Used by: " .. table.concat(users, ", ")) or "No indicator uses this filter yet.")

    S = L:Section("Spells")
    S:Edit("Add spell ID", function() return "" end, function(v)
        local list = ref().spells
        local has, added = {}, false
        for _, s in ipairs(list) do has[s] = true end
        for _, n in ipairs(ParseIDs(v)) do
            if not has[n] then list[#list + 1] = n; has[n] = true; added = true end
        end
        if added then RA(); Re() end
    end, false, "Type a spell ID and press Enter (several IDs: separate them with spaces or commas).")
    S:Skip()
    for i, spell in ipairs(f.spells) do
        S:Custom(nil, SpellRow(S, S:GetWidth() - 28, spell, function()
            local list = ref().spells
            if list[i] == spell then table.remove(list, i) end
            ref().off[spell] = nil
            RA()
            Re()
        end, function() return not ref().off[spell] end, function(v)
            ref().off[spell] = (not v) and true or nil
            RA()
        end), true)
    end
    if #f.spells == 0 then L:Text("No spells yet.") end
end

-------------------------------------------------------------------------------
-- Debuff tiles + icon effects (per layout)
-------------------------------------------------------------------------------
local function CatItems(kind, marked)
    return function()
        local out = {}
        for _, e in ipairs(DEBUFF_CATS) do
            local text = e[2]
            if marked then
                local eff = PR:DebuffEffect(kind, e[1])
                if eff and eff.enabled then text = text .. "  |cFF30D1FF(effect)|r" end
            end
            out[#out + 1] = { value = e[1], text = text }
        end
        return out
    end
end

local function TileItems(kind)
    return function()
        local out = {}
        for _, tile in ipairs(PR:AuraTiles(kind).list) do
            local cats = {}
            for _, c in ipairs(PR.DEBUFF_CATEGORIES or {}) do
                if tile.claim[c] then cats[#cats + 1] = CAT_LABEL[c] or c end
            end
            out[#out + 1] = { value = tile.id, text = ("%s%s|r  |cFF808080%s: %s|r"):format(tile.enabled and "|cFFFFFFFF" or "|cFF808080",
                tile.name, TILE_TYPE_LABEL[tile.type] or tile.type, #cats > 0 and table.concat(cats, ", ") or "nothing") }
        end
        if #out == 0 then out[1] = { value = 0, text = "No tiles yet" } end
        return out
    end
end

local function EffectsSection(L, kind, Re)
    effSel[kind] = effSel[kind] or "boss"
    local cat = effSel[kind]
    local S = L:Section("Icon Effects")
    S:Dropdown("Category", CatItems(kind, true), function() return effSel[kind] end,
        function(v) effSel[kind] = v; Re() end, "Debuffs of this category get their own look in the debuff row.")
    S:Toggle("Effect on", function()
        local e = PR:DebuffEffect(kind, cat)
        return e and e.enabled or false
    end, function(v)
        local e = PR:DebuffEffect(kind, cat, true)
        e.enabled = v and true or false
        RA()
        Re()
    end, "Gives debuffs of the chosen category their own border, icon size and glow in the debuff row.")
    local eff = PR:DebuffEffect(kind, cat)
    if eff then
        local ref = function() return PR:DebuffEffect(kind, cat) or DUMMY_EFF end
        local on = On(ref)
        S:DependAll(on,
            S:Slider("Border size", 0, 4, 1, Get(ref, "borderSize"), Set(ref, "borderSize", RA), "0 (Auto) = the row's border.", W.AUTO_PX),
            S:Color("Border color", CGet(ref, "borderColor"), CSet(ref, "borderColor", RA)),
            S:Slider("Icon size", 0, 48, 1, Get(ref, "size"), Set(ref, "size", RA), "0 (Auto) = the row's icon size.", W.AUTO_PX))
        S:Skip()
        S:DependsOn(S:Toggle("Glow", Get(ref, "glow"), Set(ref, "glow", RA),
            "A pulsing outer border. The game plays it only while the icon shows a debuff (on clients that support it)."), on)
        S:DependsOn(S:Color("Glow color", CGet(ref, "glowColor"), CSet(ref, "glowColor", RA)), Both(on, On(ref, "glow")))
        S:DangerButton(nil, "Remove effect", function()
            local d = PR:L(kind).auras.debuffs
            if type(d.effects) == "table" then d.effects[cat] = nil end
            RA()
            Re()
        end, ("Remove the icon effect of |cff30d1ff%s|r?"):format(CAT_LABEL[cat] or cat))
    end
    L:Text("Debuffs with an effect lead the debuff row (after crowd control). Effects only apply to debuffs the row shows.")
end

local function TilesPage(kind)
    return function(L, D)
        local function Re() C_Timer.After(0, function() D:Rebuild() end) end
        local list = PR:AuraTiles(kind).list
        if tileSel[kind] and not PR:FindTile(kind, tileSel[kind]) then tileSel[kind] = nil end
        if not tileSel[kind] and list[1] then tileSel[kind] = list[1].id end

        EffectsSection(L, kind, Re)

        local S = L:Section("Debuff Tiles")
        S:Button(nil, "New tile", function()
            local tile = PR:AddTile(kind, { name = "Tile " .. (#list + 1) })
            tileSel[kind] = tile.id
            RA()
            Re()
        end, "primary", "A tile is an extra debuff spot that takes the categories you pick out of the debuff row.")
        S:Dropdown("Edit tile", TileItems(kind), function() return tileSel[kind] or 0 end,
            function(v) if v ~= 0 then tileSel[kind] = v; Re() end end)
        L:Text("Every debuff shows once: the first tile claiming a category gets it, then the big debuffs, then the " ..
            "debuff row. Health color and bar tiles are extra signals and take nothing away.")

        local tile = tileSel[kind] and PR:FindTile(kind, tileSel[kind])
        if not tile then return end
        local id = tile.id
        local ref = function() return PR:FindTile(kind, id) or DUMMY_TILE end
        local claim = function() return ref().claim end
        local typ = tile.type

        S = L:Section("Tile: " .. tile.name)
        S:Edit("Name", Get(ref, "name"), function(v)
            v = v and v:gsub("^%s+", ""):gsub("%s+$", "") or ""
            if v ~= "" then ref().name = v; Re() end
        end)
        S:Toggle("Enabled", Get(ref, "enabled"), Set(ref, "enabled", RA))
        S:Dropdown("Type", TILE_TYPES, Get(ref, "type"), Set(ref, "type", function() RA(); Re() end))
        S:Skip()
        S:Button(nil, "Move up", function() PR:MoveTile(kind, id, -1); RA(); Re() end)
        S:Button(nil, "Move down", function() PR:MoveTile(kind, id, 1); RA(); Re() end)
        S:DangerButton(nil, "Delete tile", function()
            PR:RemoveTile(kind, id)
            tileSel[kind] = nil
            RA()
            Re()
        end, ("Delete the tile |cff30d1ff%s|r?"):format(tile.name))

        S = L:Section("Claimed Categories")
        for _, e in ipairs(DEBUFF_CATS) do
            S:Toggle(e[2], Get(claim, e[1]), function(v)
                ref().claim[e[1]] = v and true or nil
                RA()
            end, e[3])
        end

        S = L:Section("Tile Layout")
        local placed = typ ~= "healthcolor"     -- health color tints the bar: color only
        if placed then
            S:Dropdown("Position", PointItems, Get(ref, "point"), Set(ref, "point", RA))
            S:Dropdown("Growth", GROWTH, Get(ref, "growth"), Set(ref, "growth", RA))
        end
        if typ == "bar" then
            S:Slider("Bar length", 4, 120, 1, Get(ref, "barWidth"), Set(ref, "barWidth", RA), nil, W.PX)
            S:Slider("Bar thickness", 2, 30, 1, Get(ref, "barHeight"), Set(ref, "barHeight", RA), nil, W.PX)
            S:Dropdown("Orientation", ORIENTATION, Get(ref, "orientation"), Set(ref, "orientation", RA))
        elseif placed then
            S:Slider("Icon size", 6, 48, 1, Get(ref, "size"), Set(ref, "size", RA), nil, W.PX)
            S:Slider("Max icons", 1, 10, 1, Get(ref, "max"), Set(ref, "max", RA), "Per category.")
        end
        if typ ~= "icons" then
            S:Color("Color", CGet(ref, "color"), CSet(ref, "color", RA), true)
        end
        if placed then
            S:Slider("Spacing", 0, 10, 1, Get(ref, "spacing"), Set(ref, "spacing", RA), nil, W.PX)
            S:Slider("Icons per line", 0, 10, 1, Get(ref, "perRow"), Set(ref, "perRow", RA), "0 = everything in one line.")
            S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x", RP))
            S:Slider("Offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y", RP))
        end

        if typ == "icons" then
            LookRowsOf(L, ref, "Tile", true)
        elseif typ == "square" then
            local du = function() return ref().duration end
            local br = function() return ref().border end
            S = L:Section("Tile Style")
            S:Toggle("Cooldown swipe", Get(du, "swipe"), Set(du, "swipe", RA))
            S:Skip()
            S:Slider("Border size", 0, 4, 1, Get(br, "size"), Set(br, "size", RA), nil, W.PX)
            S:Color("Border color", CGet(br, "color"), CSet(br, "color", RA))
        end
    end
end

-------------------------------------------------------------------------------
-- Missing raid buffs
-------------------------------------------------------------------------------
function B.Missing(L)
    local ref = function() return PR:DB().missingBuffs end
    local S = L:Section("Missing Raid Buffs")
    S:Toggle("Show missing raid buffs", Get(ref, "enabled"), Set(ref, "enabled", RM),
        "A small icon on members who lack a raid buff (Fortitude, Arcane Intellect, Mark of the Wild, " ..
        "Battle Shout, Skyfury, Blessing of the Bronze).")
    S:DependAll(On(ref),
        S:Toggle("Only buffs I can cast", Get(ref, "onlyMine"), Set(ref, "onlyMine", RM),
            "Off: every raid buff a class in the group provides."),
        S:Toggle("Only out of combat", Get(ref, "outOfCombatOnly"), Set(ref, "outOfCombatOnly", RM)),
        S:Slider("Icon size", 8, 32, 1, Get(ref, "size"), Set(ref, "size", RM), nil, W.PX),
        S:Dropdown("Position", PointItems, Get(ref, "point"), Set(ref, "point", RM)))
    S:Skip()
    S:DependAll(On(ref),
        S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x", RM)),
        S:Slider("Offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y", RM)))
    L:Text("Addons can only read buffs while the game allows it (not in combat in dungeons and raids), " ..
        "so this check pauses there and hides its icons rather than showing wrong ones.")
end

-------------------------------------------------------------------------------
-- Frame Auras: every frame group behind one selector, the same sections in
-- the same order (Debuffs, Big Debuffs, Tiles & Effects, Buffs, Private
-- Auras, Buff Indicators). Sections a group has no settings for are left
-- out (one line says which). Healable NPCs use their own Debuffs / Buffs
-- sections: Boss.lua writes the NPC choices into those rows. Groups that
-- are off are greyed out in the selector (tooltip: where to enable them).
-------------------------------------------------------------------------------
local FRAME_GROUPS = {
    { key = "party",  label = "Party",         path = { "Party", "Frame" } },
    { key = "raid",   label = "Raid",          path = { "Raid", "Frame & Groups" } },
    { key = "extra",  label = "Extra Frames",  path = { "Extra Frames", "Extra Frames" } },
    { key = "cotank", label = "Co-Tank",       path = { "Extra Frames", "Co-Tank" } },
    { key = "boss",   label = "Healable NPCs", path = { "Extra Frames", "Healable NPCs" } },
    { key = "pets",   label = "Pets",          path = { "Extra Frames", "Pets" } },
}
local TILE_KINDS = { party = true, raid = true }   -- debuff tiles + icon effects

local function GroupOn(g)
    local l = PR:L(g.key)
    if type(l) ~= "table" then return false end
    if g.key == "pets" then return (l.party or l.raid) and true or false end
    return l.enabled and true or false
end

-- "Party & Raid > Extra Frames > Co-Tank" (translated parts)
local function GroupPath(g)
    local t = { GUI:Tr("Party & Raid") }
    for _, p in ipairs(g.path) do t[#t + 1] = GUI:Tr(p) end
    return table.concat(t, " > ")
end

local function EnableHint(g)
    return GUI:Tr("Enable it first (%s)."):format(GroupPath(g))
end

local frameSel                -- chosen group (session); off groups fall back
local frameTab = {}           -- .D = dynamic tab of the page

-- the chosen group while it is on, else the first one that is on (else Party)
local function FrameGroup()
    local first
    for _, g in ipairs(FRAME_GROUPS) do
        if GroupOn(g) then
            if g.key == frameSel then return g end
            first = first or g
        end
    end
    return first or FRAME_GROUPS[1]
end

-- selector: one button per group (wraps into a second line when narrow),
-- the chosen one underlined in the accent color, off groups dimmed
local PICK_H, PICK_GAP = 24, 6
local function GroupPicker(width, cur, pick)
    local f = CreateFrame("Frame")
    f.buttons = {}
    local x, row = 0, 0
    for i, g in ipairs(FRAME_GROUPS) do
        local b = W:Button(f, g.label, 100, PICK_H, function(self)
            if not self.isDisabled then pick(g.key) end
        end)
        local tw = b.text.GetUnboundedStringWidth and tonumber(b.text:GetUnboundedStringWidth()) or 0
        local bw = math.max(90, math.ceil(tw + 24))
        b:SetWidth(bw)
        if x > 0 and x + bw > width then x, row = 0, row + 1 end
        b:SetPoint("TOPLEFT", x, -row * (PICK_H + PICK_GAP))
        x = x + bw + PICK_GAP
        local line = b:CreateTexture(nil, "OVERLAY")
        line:SetTexture(GUI.Media.tex.white)
        line:SetHeight(2)
        line:SetPoint("BOTTOMLEFT", 1, 1)
        line:SetPoint("BOTTOMRIGHT", -1, 1)
        b.selLine, b.group = line, g
        -- off: still hoverable (W:SetEnabled would take the mouse away)
        b:HookScript("OnEnter", function(self)
            if not self.isDisabled then return end
            if GUI.is122 and GUI.TooltipUsable and not GUI.TooltipUsable(GameTooltip, self) then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(GUI:Tr(g.label), 1, 1, 1)
            GameTooltip:AddLine(EnableHint(g), 0.75, 0.77, 0.8, true)
            GameTooltip:Show()
        end)
        b:HookScript("OnLeave", GameTooltip_Hide)
        f.buttons[i] = b
    end
    f:SetSize(width, (row + 1) * PICK_H + row * PICK_GAP)
    function f:Refresh()
        local sel = cur()
        local ar, ag, ab = T:Accent()
        for _, b in ipairs(self.buttons) do
            local on = GroupOn(b.group)
            b.isDisabled = not on
            b:SetAlpha(on and 1 or 0.4)
            local chosen = b.group.key == sel
            b.selLine:SetVertexColor(ar, ag, ab, 1)
            b.selLine:SetShown(chosen)
            if chosen then b.text:SetTextColor(ar, ag, ab) else b.text:SetTextColor(T:Color("text")) end
        end
    end
    f:Refresh()
    return f
end

local function FramePreview(L, kind)
    if kind == "party" or kind == "raid" then return B.Preview(L, kind) end
    local XB = PR.ExtrasB
    if not (XB and XB.PreviewToggle) then return end
    local S = L:Section("Preview")
    XB.PreviewToggle(S, kind)
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, "primary")
end

local function FrameAurasPage(L, D)
    local g = FrameGroup()
    local kind = g.key
    D.shown = kind
    local S = L:Section("Frame Group")
    S:Custom(nil, GroupPicker(S:GetWidth() - 28, function() return D.shown end, function(k)
        if k == D.shown then return end
        frameSel = k
        C_Timer.After(0, function()
            D:Rebuild()
            QueueStrip()
        end)
    end), true)
    if not GroupOn(g) then L:Text(EnableHint(g)) end
    FramePreview(L, kind)
    local XB = PR.ExtrasB
    if kind == "boss" and XB and XB.BossDebuffs then
        L:Text("Healable NPCs have no debuff tiles and no private auras; their debuffs and buffs follow the NPC choices below.")
        XB.BossDebuffs(L, kind)
        B.BigDebuffs(L, kind)
        XB.BossBuffs(L, kind)
    else
        if not TILE_KINDS[kind] then L:Text("Debuff tiles and icon effects: party and raid frames only.") end
        B.Debuffs(L, kind)
        B.BigDebuffs(L, kind)
        if TILE_KINDS[kind] then TilesPage(kind)(L, D) end
        B.Buffs(L, kind)
        B.Private(L, kind)
    end
    B.LayoutIndicators(L, kind)
    if kind == "extra" and XB and XB.ExtraAurasTip then XB.ExtraAurasTip(L) end
end

local function BuildFrameAurasTab(content, width)
    local D = DynamicTab(FrameAurasPage)(content, width)
    frameTab.D = D
    -- the shown group was switched off (or the chosen one on again): rebuild
    local refresh = D.Refresh
    function D:Refresh()
        if FrameGroup().key ~= self.shown then self:Rebuild() return end
        refresh(self)
    end
    return D
end

-- show one group on the Frame Auras page (e.g. from other pages)
function PR:SelectFrameAuraGroup(kind)
    frameSel = kind
    if frameTab.D then frameTab.D:Rebuild() end
    QueueStrip()
end

-- group the Frame Auras page shows (nil: not built yet)
function PR:FrameAuraGroupShown()
    return frameTab.D and frameTab.D.shown
end

-------------------------------------------------------------------------------
-- Hand-over to Options.lua / the Edit Mode panels
-------------------------------------------------------------------------------
local indTab = {}
local function BuildIndicatorTab(content, width)
    local D = DynamicTab(IndicatorPage)(content, width)
    indTab.D = D
    indPage.D = D
    -- the preview outline follows the visible page: repaint when the options
    -- window changes page or closes
    local O = GUI.Options
    if O and not indPage.hooked then
        indPage.hooked = true
        local pending = false
        local function Repaint()
            if pending then return end
            pending = true
            C_Timer.After(0, function()
                pending = false
                RepaintPreview()
            end)
        end
        hooksecurefunc(O, "Select", Repaint)
        hooksecurefunc(O, "SelectSub", Repaint)
        hooksecurefunc(O, "SelectTab", Repaint)
        if O.frame then O.frame:HookScript("OnHide", Repaint) end
    end
    return D
end

-- select an indicator in the editor (e.g. from other pages)
function PR:SelectAuraIndicator(id)
    sel = id
    if indTab.D then indTab.D:Rebuild() end
    QueueStrip()
end

GUI:On("PROFILE_CHANGED", indTab, function()
    sel, fsel = nil, nil
    tileSel.party, tileSel.raid = nil, nil
    profileGen = profileGen + 1
    -- only visible pages now; hidden ones on their next Refresh, pages
    -- dropped by the options window never again
    C_Timer.After(0, function()
        for D in pairs(dynTabs) do
            if D.gen ~= profileGen and D.page and D.page:IsVisible() then D:Rebuild() end
        end
    end)
end)

PR.AuraOptionsB = B

PR.optionTabs = PR.optionTabs or {}
-- "Auras": the auras of every frame group + missing raid buffs
PR.optionTabs.auras = { key = "auras", label = "Auras", subtabs = {
    { key = "frameAuras",   label = "Frame Auras",           build = BuildFrameAurasTab },
    { key = "missing",      label = "Missing Buffs",         build = Tab(nil, B.Missing) },
} }
-- "Buff Indicators": the indicator editor (incl. Show on) + the filter library
PR.optionTabs.indicators = { key = "indicators", label = "Buff Indicators", subtabs = {
    { key = "indicators",   label = "Indicators",            build = BuildIndicatorTab },
    { key = "filters",      label = "Buff Filters",          build = DynamicTab(FilterPage) },
} }

PR.extraEditTabs = PR.extraEditTabs or {}
table.insert(PR.extraEditTabs, function(kind)
    if kind == "party" or kind == "raid" then
        return { key = "auras", label = "Auras", build = Tab(kind, B.Debuffs, B.BigDebuffs, B.Buffs, B.Private, B.EditNote) }
    end
end)
table.insert(PR.extraEditTabs, function(kind)
    if kind == "party" or kind == "raid" then
        return { key = "auraTiles", label = "Debuff Tiles", build = DynamicTab(TilesPage(kind)) }
    end
end)
