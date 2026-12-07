-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: aura options
--
-- Hands its tab to Options.lua through PR.optionTabs.auras (this file loads
-- right before it) and adds an "Auras" tab to the Edit Mode panels of the
-- party / raid movers (PR.extraEditTabs).
--   Party Debuffs | Party Buffs & Private | Raid Debuffs | Raid Buffs & Private
--   Buff Indicators (list editor) | Missing Buffs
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
        S:Slider("Icons per line", 0, 10, 1, Get(ref, "perRow"), Set(ref, "perRow", RA), "0 = everything in one line."),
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
        "A simple buff row. Buff indicators (own tab) show chosen spells at chosen places.")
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
    L:Text("Buff indicators and missing raid buffs: Party & Raid options > Auras.")
end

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
-------------------------------------------------------------------------------
local function IndicatorPage(L, D)
    local t = PR:AuraIndicators()
    if not t then
        L:Text("Indicators are available once the profile is loaded.")
        return
    end
    if sel and not PR:FindIndicator(sel) then sel = nil end
    if not sel and t.list[1] then sel = t.list[1].id end
    local function Re() C_Timer.After(0, function() D:Rebuild() end) end

    local S = L:Section("Buff Indicators")
    S:Button(nil, "New indicator", function()
        local ind = PR:AddIndicator({ name = "Indicator " .. (#t.list + 1) })
        if ind then sel = ind.id end
        RA()
        Re()
    end, "primary", "An indicator shows the buffs of its spell list and filters at its own spot of every frame.")
    S:Dropdown("Edit indicator", IndicatorItems, function() return sel or 0 end,
        function(v) if v ~= 0 then sel = v; Re() end end)
    S:DangerButton(nil, "Restore starter indicators", function()
        t.list = {}
        t.seeded = false
        sel = nil
        PR:AuraIndicators()
        RA()
        Re()
    end, "Replace every buff indicator with the starter set (HoTs for healers + defensives)?")
    L:Text("The game matches the spell IDs itself, so indicators keep working in dungeons and raids where " ..
        "aura data is hidden from addons. Spells come from the indicator's own list and from buff filters " ..
        "(tab Buff Filters).")

    local ind = sel and PR:FindIndicator(sel)
    if not ind then return end
    local id = ind.id
    local ref = function() return PR:FindIndicator(id) or DUMMY end
    local typ = ind.type

    S = L:Section("Indicator: " .. ind.name)
    S:Edit("Name", Get(ref, "name"), function(v)
        v = v and v:gsub("^%s+", ""):gsub("%s+$", "") or ""
        if v ~= "" then ref().name = v; Re() end
    end)
    S:Toggle("Enabled", Get(ref, "enabled"), Set(ref, "enabled", RA))
    S:Dropdown("Type", IND_TYPES, Get(ref, "type"), Set(ref, "type", function() RA(); Re() end))
    S:Dropdown("Show in", SHOW_IN, Get(ref, "showIn"), Set(ref, "showIn", RA))
    S:Toggle("Only my auras", Get(ref, "ownOnly"), Set(ref, "ownOnly", RA), "Off: from any caster.")
    S:Skip()
    S:Button(nil, "Move up", function() PR:MoveIndicator(id, -1); RA(); Re() end)
    S:Button(nil, "Move down", function() PR:MoveIndicator(id, 1); RA(); Re() end)
    S:DangerButton(nil, "Delete indicator", function()
        PR:RemoveIndicator(id)
        sel = nil
        RA()
        Re()
    end, ("Delete the indicator |cff30d1ff%s|r?"):format(ind.name))

    -- where it shows: roles and specializations
    local specs = function() return ref().specs end
    local roles = function() return ref().roles end
    S = L:Section("Specializations")
    S:Toggle("All specializations", function()
        local r = ref()
        return not next(r.specs or {}) and not next(r.roles or {})
    end, function(v)
        local r = ref()
        if v then
            for k in pairs(r.specs) do r.specs[k] = nil end
            for k in pairs(r.roles) do r.roles[k] = nil end
        else
            local cur = PR:CurrentSpecID()
            if cur then r.specs[cur] = true end
            -- WoW Forever: no spec ID - scope the whole class
            if GUI.isForever then
                local _, cls = UnitClass("player")
                for _, sid in ipairs((PR.CLASS_SPECS or {})[cls or ""] or {}) do r.specs[sid] = true end
            end
        end
        RA()
        Re()
    end, "Off: only for the checked roles or specializations.")
    S:Skip()
    for _, role in ipairs(PR.ROLE_SCOPES or {}) do
        S:Toggle(ROLE_LABEL[role] or role, Get(roles, role), function(v)
            ref().roles[role] = v and true or nil
            RA()
            Re()
        end, role == "NONHEALER" and "Tanks and damage specializations." or nil)
    end
    local _, class = UnitClass("player")
    local own = {}
    if GUI.isForever then
        -- one spec per class: a single class switch (all Retail specs of the class)
        local list = (PR.CLASS_SPECS or {})[class or ""] or {}
        for _, sid in ipairs(list) do own[sid] = true end
        local label = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class or ""]) or class or "Class"
        S:Toggle(label, function() return PR.ClassInSpecs(ref().specs or {}) end, function(v)
            for _, sid in ipairs(list) do ref().specs[sid] = v and true or nil end
            RA()
            Re()
        end, "Your class (WoW Forever has one specialization per class).")
    end
    for _, sid in ipairs(GUI.isForever and {} or ((PR.CLASS_SPECS or {})[class or ""] or {})) do
        own[sid] = true
        S:Toggle(PR:SpecLabel(sid), Get(specs, sid), function(v)
            ref().specs[sid] = v and true or nil
            RA()
            Re()
        end)
    end
    local others = {}
    for sid in pairs(ind.specs) do
        if not own[sid] then others[#others + 1] = PR:SpecLabel(sid) end
    end
    if #others > 0 then
        table.sort(others)
        L:Text("Also shown for: " .. table.concat(others, ", ") .. " (other classes).")
    end

    -- filters
    local F = PR:AuraFilters()
    S = L:Section("Buff Filters")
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
    L:Text(("This indicator shows %d spells (own list + filters). Edit the filters on the Buff Filters tab."):format(
        #PR:IndicatorSpells(ref())))

    -- direct spells
    S = L:Section("Own Spells")
    S:Edit("Add spell ID", function() return "" end, function(v)
        local list = ref().spells
        local has, added = {}, false
        for _, s in ipairs(list) do has[s] = true end
        for _, n in ipairs(ParseIDs(v)) do
            if not has[n] then list[#list + 1] = n; has[n] = true; added = true end
        end
        if added then RA(); Re() end
    end, false, "Type a spell ID and press Enter (several IDs: separate them with spaces or commas). " ..
        "Find IDs on wowhead.com.")
    S:Skip()
    for i, spell in ipairs(ind.spells) do
        S:Custom(nil, SpellRow(S, S:GetWidth() - 28, spell, function()
            local list = ref().spells
            if list[i] == spell then table.remove(list, i) end
            RA()
            Re()
        end), true)
    end

    -- placement
    S = L:Section("Position")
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

    -- look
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
            S:Slider("Border size", 0, 4, 1, Get(ref, "borderSize"), Set(ref, "borderSize", RA), "0 = the row's border.", W.PX),
            S:Color("Border color", CGet(ref, "borderColor"), CSet(ref, "borderColor", RA)),
            S:Slider("Icon size", 0, 48, 1, Get(ref, "size"), Set(ref, "size", RA), "0 = the row's icon size.", W.PX))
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
-- Hand-over to Options.lua / the Edit Mode panels
-------------------------------------------------------------------------------
local indTab = {}
local function BuildIndicatorTab(content, width)
    local D = DynamicTab(IndicatorPage)(content, width)
    indTab.D = D
    return D
end

-- select an indicator in the editor (e.g. from other pages)
function PR:SelectAuraIndicator(id)
    sel = id
    if indTab.D then indTab.D:Rebuild() end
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
PR.optionTabs.auras = { key = "auras", label = "Auras", subtabs = {
    { key = "partyDebuffs", label = "Party Debuffs",         build = Tab("party", B.Preview, B.Debuffs, B.BigDebuffs) },
    { key = "partyTiles",   label = "Party Tiles & Effects", build = DynamicTab(TilesPage("party")) },
    { key = "partyBuffs",   label = "Party Buffs & Private", build = Tab("party", B.Buffs, B.Private) },
    { key = "raidDebuffs",  label = "Raid Debuffs",          build = Tab("raid", B.Preview, B.Debuffs, B.BigDebuffs) },
    { key = "raidTiles",    label = "Raid Tiles & Effects",  build = DynamicTab(TilesPage("raid")) },
    { key = "raidBuffs",    label = "Raid Buffs & Private",  build = Tab("raid", B.Buffs, B.Private) },
    { key = "indicators",   label = "Buff Indicators",       build = BuildIndicatorTab },
    { key = "filters",      label = "Buff Filters",          build = DynamicTab(FilterPage) },
    { key = "missing",      label = "Missing Buffs",         build = Tab(nil, B.Missing) },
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
