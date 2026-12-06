-------------------------------------------------------------------------------
-- GravityUI v2 - Party & Raid: aura options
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
}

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

local function Confirm(text, fn)
    StaticPopup_Show("GRAVITYUIV2_CONFIRM", text, nil, { fn = fn })
end

local function AddRefresh(L, fn)
    local base = L.Refresh
    function L:Refresh()
        base(self)
        fn()
    end
    fn()
end

-- builders fn(L, kind) -> tab build; uses the shared tab wrapper of
-- Options.lua (disabled-module header) when it exists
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
local function LayoutRows(S, ref, maxIcons)
    S:Dropdown("Position", PointItems, Get(ref, "point"), Set(ref, "point", RA),
        "The first icon sits on this point of the health bar.")
    S:Dropdown("Growth", GROWTH, Get(ref, "growth"), Set(ref, "growth", RA))
    S:Slider("Icon size", 6, 48, 1, Get(ref, "size"), Set(ref, "size", RA))
    S:Slider("Spacing", 0, 10, 1, Get(ref, "spacing"), Set(ref, "spacing", RA))
    S:Slider("Max icons", 1, maxIcons or 10, 1, Get(ref, "max"), Set(ref, "max", RA))
    S:Slider("Icons per line", 0, 10, 1, Get(ref, "perRow"), Set(ref, "perRow", RA), "0 = everything in one line.")
    S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x", RP))
    S:Slider("Offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y", RP))
end

local function TextRows(S, ref)
    S:Slider("Font size", 6, 24, 1, Get(ref, "size"), Set(ref, "size", RA))
    S:Skip()
    S:Dropdown("Font", FontItems, Get(ref, "font"), Set(ref, "font", RA),
        "\"Global font\" uses the Party & Raid font from General > Look & Colors (or the theme font).")
    S:Dropdown("Outline", OUTLINES, Get(ref, "outline"), Set(ref, "outline", RA))
end

-- border / tooltip / time / stacks of an icon row (ref = row table)
local function LookSections(L, kind, key, title, dispel)
    local ref = ARef(kind, key)
    local br = ARef(kind, key, "border")
    local du = ARef(kind, key, "duration")
    local st = ARef(kind, key, "stacks")

    local S = L:Section(title .. " Look")
    S:Slider("Border size (pixels)", 0, 4, 1, Get(br, "size"), Set(br, "size", RA))
    S:Color("Border color", CGet(br, "color"), CSet(br, "color", RA))
    if dispel then
        S:Toggle("Border in the debuff type color", Get(ref, "dispelBorder"), Set(ref, "dispelBorder", RA),
            "Magic, curse, disease, poison and bleed get their color (General > Look & Colors).")
    end
    S:Dropdown("Tooltip", TOOLTIPS, Get(ref, "tooltip"), Set(ref, "tooltip", RA),
        "Clicks always go through the icons to the frame (click casting keeps working).")

    S = L:Section(title .. " Remaining Time")
    S:Toggle("Cooldown swipe", Get(du, "swipe"), Set(du, "swipe", RA))
    S:Toggle("Time text", Get(du, "text"), Set(du, "text", RA))
    TextRows(S, du)

    S = L:Section(title .. " Stacks")
    S:Toggle("Show stacks", Get(st, "show"), Set(st, "show", RA))
    TextRows(S, st)
end

-------------------------------------------------------------------------------
-- Section builders (options page + Edit Mode)
-------------------------------------------------------------------------------
local B = {}

function B.Preview(L, kind)
    local S = L:Section("Preview")
    S:Toggle("Show " .. (PR.KIND_LABEL[kind] or kind):lower() .. " preview",
        function() return PR.IsPreviewShown and PR:IsPreviewShown(kind) or false end,
        function(v) if PR.TogglePreview then PR:TogglePreview(kind, v and true or false) end end,
        "Fake members with sample auras. Hidden when combat starts.")
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, "primary")
end

function B.Debuffs(L, kind)
    local ref = ARef(kind, "debuffs")
    local cat = ARef(kind, "debuffs", "categories")

    local S = L:Section("Debuffs")
    S:Toggle("Show debuffs", Get(ref, "enabled"), Set(ref, "enabled", RA))
    S:Dropdown("Show", DEBUFF_MODES, Get(ref, "mode"), Set(ref, "mode", RA),
        "\"Raid relevant\" uses the game's raid frame selection (in and out of combat).")
    local ccFirst = S:Toggle("Crowd control first", Get(ref, "ccFirst"), Set(ref, "ccFirst", RA),
        "Crowd control effects lead the row (in every mode).")
    S:Toggle("Hide Sated / Exhaustion", Get(ref, "hideLust"), Set(ref, "hideLust", RA),
        "Hides the debuffs left by Bloodlust, Heroism, Time Warp and similar effects.")
    S:Toggle("Only debuffs with a duration", Get(ref, "onlyDuration"), Set(ref, "onlyDuration", RA),
        "Hides permanent debuffs. Crowd control always shows.")
    S:Slider("Max duration (seconds)", 0, 600, 5, Get(ref, "maxDuration"), Set(ref, "maxDuration", RA),
        "Longer debuffs are hidden. 0 = no limit.")

    S = L:Section("Debuff Categories")
    local catWidgets = {}
    for _, e in ipairs(DEBUFF_CATS) do
        catWidgets[#catWidgets + 1] = S:Toggle(e[2], Get(cat, e[1]), Set(cat, e[1], RA), e[3])
    end
    L:Text("Used by \"Custom categories\". Every debuff shows once, even when it fits several categories. " ..
        "Categories the big debuffs take are left out of this row.")
    AddRefresh(L, function()
        local t = ref()
        local custom = t and t.mode == "custom"
        for _, w in ipairs(catWidgets) do W:SetEnabled(w, custom and true or false) end
        W:SetEnabled(ccFirst, not custom)
    end)

    S = L:Section("Debuff Layout")
    LayoutRows(S, ref, 12)
    LookSections(L, kind, "debuffs", "Debuff", true)
end

function B.BigDebuffs(L, kind)
    local ref = ARef(kind, "bigDebuffs")
    local cat = ARef(kind, "bigDebuffs", "categories")
    local S = L:Section("Big Debuffs")
    S:Toggle("Show big debuffs", Get(ref, "enabled"), Set(ref, "enabled", RA),
        "Boss and important debuffs as larger icons, e.g. in the middle of the frame.")
    S:Toggle("Remove them from the debuff row", Get(ref, "exclusive"), Set(ref, "exclusive", RA))
    S:Toggle("Boss debuffs", Get(cat, "boss"), Set(cat, "boss", RA))
    S:Toggle("Important debuffs", Get(cat, "important"), Set(cat, "important", RA))
    S:Toggle("Crowd control", Get(cat, "cc"), Set(cat, "cc", RA))

    S = L:Section("Big Debuff Layout")
    LayoutRows(S, ref, 6)
    LookSections(L, kind, "bigDebuffs", "Big Debuff", true)
end

function B.Buffs(L, kind)
    local ref = ARef(kind, "buffs")
    local S = L:Section("Buffs")
    S:Toggle("Show buffs", Get(ref, "enabled"), Set(ref, "enabled", RA),
        "A simple buff row. Buff indicators (own tab) show chosen spells at chosen places.")
    S:Dropdown("Show", BUFF_FILTERS, Get(ref, "filter"), Set(ref, "filter", RA))
    S:Toggle("Leave out buff indicator spells", Get(ref, "hideIndicatorSpells"), Set(ref, "hideIndicatorSpells", RA),
        "Spells a buff indicator already shows don't show here as well.")

    S = L:Section("Buff Layout")
    LayoutRows(S, ref, 12)
    LookSections(L, kind, "buffs", "Buff", false)
end

function B.Private(L, kind)
    local ref = ARef(kind, "private")
    local S = L:Section("Private Auras")
    S:Toggle("Show private auras", Get(ref, "enabled"), Set(ref, "enabled", RP))
    S:Slider("Number of icons", 1, 6, 1, Get(ref, "num"), Set(ref, "num", RP))
    S:Toggle("Cooldown swipe", Get(ref, "cooldown"), Set(ref, "cooldown", RP))
    S:Toggle("Countdown numbers", Get(ref, "countdown"), Set(ref, "countdown", RP))
    S:Dropdown("Position", PointItems, Get(ref, "point"), Set(ref, "point", RP))
    S:Dropdown("Growth", GROWTH, Get(ref, "growth"), Set(ref, "growth", RP))
    S:Slider("Icon size", 8, 48, 1, Get(ref, "size"), Set(ref, "size", RP))
    S:Slider("Spacing", 0, 10, 1, Get(ref, "spacing"), Set(ref, "spacing", RP))
    S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x", RP))
    S:Slider("Offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y", RP))
    L:Text("Private auras are encounter debuffs the game keeps hidden from addons and draws itself. " ..
        "Only their number, size and position can be changed.")
end

function B.EditNote(L)
    L:Text("Buff indicators and missing raid buffs: Party & Raid options > Auras.")
end

-------------------------------------------------------------------------------
-- Buff indicators (list editor)
-------------------------------------------------------------------------------
local sel                     -- selected indicator id
local DUMMY = U.DeepCopy(PR.INDICATOR_DEFAULTS or {})

local function SpellLabel(id)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
    return name or "Unknown spell", icon or 134400
end

-- one spell of a list: icon, name, ID and a remove button
local function SpellRow(parent, width, id, onRemove)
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

local function SpecText(ind)
    local names = {}
    for id in pairs(ind.specs or {}) do names[#names + 1] = PR:SpecLabel(id) end
    table.sort(names)
    if #names == 0 then return "all specs" end
    return table.concat(names, ", ")
end

local function IndicatorItems()
    local out = {}
    local t = PR:AuraIndicators()
    for _, ind in ipairs(t and t.list or {}) do
        local text = ("%s%s|r  |cFF808080%s, %s, %d|r"):format(ind.enabled and "|cFFFFFFFF" or "|cFF808080", ind.name,
            TYPE_LABEL[ind.type] or ind.type, SpecText(ind), #ind.spells)
        out[#out + 1] = { value = ind.id, text = text }
    end
    if #out == 0 then out[1] = { value = 0, text = "No indicators yet" } end
    return out
end

local function DynamicTab(build)
    return function(content, width)
        local D = {}
        function D:Rebuild()
            if self.page then self.page:Hide() end
            local page = CreateFrame("Frame", nil, content)
            page:SetPoint("TOPLEFT")
            page:SetWidth(width + 16)
            local L = W:Layout(page, width)
            if not PR:IsEnabled() then
                L:Text("|cffff5555The Party & Raid module is disabled.|r " ..
                    "Use the power button next to \"Party & Raid\" in the sidebar (reload).")
            end
            build(L, self)
            L:CloseSection()
            content:SetHeight(page:GetHeight())
            self.page, self.L = page, L
        end
        function D:Refresh()
            if self.L then self.L:Refresh() end
        end
        D:Rebuild()
        return D
    end
end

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
    end, "primary", "An indicator shows the buffs you list by spell ID at its own spot of every frame.")
    S:Dropdown("Edit indicator", IndicatorItems, function() return sel or 0 end,
        function(v) if v ~= 0 then sel = v; Re() end end)
    S:Button(nil, "Restore starter indicators", function()
        Confirm("Replace every buff indicator with the starter set (HoTs per healer spec + defensives)?", function()
            t.list = {}
            t.seeded = false
            sel = nil
            PR:AuraIndicators()
            RA()
            Re()
        end)
    end, "danger")
    L:Text("The game matches the spell IDs itself, so indicators keep working in dungeons and raids where " ..
        "aura data is hidden from addons. Indicators can be limited to specializations: only those of your " ..
        "current specialization show.")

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
    S:Button(nil, "Delete indicator", function()
        Confirm(("Delete the indicator |cff30d1ff%s|r?"):format(ind.name), function()
            PR:RemoveIndicator(id)
            sel = nil
            RA()
            Re()
        end)
    end, "danger")

    -- specializations
    local specs = function() return ref().specs end
    S = L:Section("Specializations")
    S:Toggle("All specializations", function() return not next(ref().specs or {}) end, function(v)
        local s = ref().specs
        if v then
            for k in pairs(s) do s[k] = nil end
        else
            local cur = PR:CurrentSpecID()
            if cur then s[cur] = true end
        end
        RA()
        Re()
    end, "Off: only in the checked specializations.")
    S:Skip()
    local _, class = UnitClass("player")
    local own = {}
    for _, sid in ipairs((PR.CLASS_SPECS or {})[class or ""] or {}) do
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

    -- spells
    S = L:Section("Spells")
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
    if #ind.spells == 0 then L:Text("No spells yet: the indicator shows nothing until you add some.") end

    -- placement
    S = L:Section("Position")
    if typ == "healthcolor" then
        S:Color("Color", CGet(ref, "color"), CSet(ref, "color", RA), true, "Tints the current health while a listed buff is on the member.")
    elseif typ == "border" then
        S:Color("Color", CGet(ref, "color"), CSet(ref, "color", RA), true)
        S:Slider("Border size (pixels)", 1, 6, 1, Get(ref, "borderSize"), Set(ref, "borderSize", RA))
    else
        S:Dropdown("Position", PointItems, Get(ref, "point"), Set(ref, "point", RA),
            "The first icon sits on this point of the health bar.")
        S:Dropdown("Growth", GROWTH, Get(ref, "growth"), Set(ref, "growth", RA))
        if typ == "bar" then
            S:Slider("Bar length", 4, 120, 1, Get(ref, "barWidth"), Set(ref, "barWidth", RA))
            S:Slider("Bar thickness", 2, 30, 1, Get(ref, "barHeight"), Set(ref, "barHeight", RA))
            S:Dropdown("Orientation", ORIENTATION, Get(ref, "orientation"), Set(ref, "orientation", RA))
            S:Color("Color", CGet(ref, "color"), CSet(ref, "color", RA), true)
        else
            S:Slider("Size", 4, 48, 1, Get(ref, "size"), Set(ref, "size", RA))
            if typ == "icon" then
                S:Slider("Max icons", 1, 10, 1, Get(ref, "max"), Set(ref, "max", RA))
            else
                S:Color("Color", CGet(ref, "color"), CSet(ref, "color", RA), true)
            end
        end
        S:Slider("Spacing", 0, 10, 1, Get(ref, "spacing"), Set(ref, "spacing", RA))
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
        S = L:Section("Look")
        S:Toggle("Cooldown swipe", Get(ref, "swipe"), Set(ref, "swipe", RA))
        S:Skip()
        S:Slider("Border size (pixels)", 0, 4, 1, Get(ib, "size"), Set(ib, "size", RA))
        S:Color("Border color", CGet(ib, "color"), CSet(ib, "color", RA))
        if typ == "icon" then
            local du = function() return ref().duration end
            local st = function() return ref().stacks end
            S = L:Section("Remaining Time")
            S:Toggle("Time text", Get(du, "text"), Set(du, "text", RA))
            TextRows(S, du)
            S = L:Section("Stacks")
            S:Toggle("Show stacks", Get(st, "show"), Set(st, "show", RA))
            TextRows(S, st)
        end
    end
end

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
    sel = nil
    if indTab.D then C_Timer.After(0, function() indTab.D:Rebuild() end) end
end)

-------------------------------------------------------------------------------
-- Missing raid buffs
-------------------------------------------------------------------------------
function B.Missing(L)
    local ref = function() return PR:DB().missingBuffs end
    local S = L:Section("Missing Raid Buffs")
    S:Toggle("Show missing raid buffs", Get(ref, "enabled"), Set(ref, "enabled", RM),
        "A small icon on members who lack a raid buff (Fortitude, Arcane Intellect, Mark of the Wild, " ..
        "Battle Shout, Skyfury, Blessing of the Bronze).")
    S:Toggle("Only buffs I can cast", Get(ref, "onlyMine"), Set(ref, "onlyMine", RM),
        "Off: every raid buff a class in the group provides.")
    S:Toggle("Only out of combat", Get(ref, "outOfCombatOnly"), Set(ref, "outOfCombatOnly", RM))
    S:Slider("Icon size", 8, 32, 1, Get(ref, "size"), Set(ref, "size", RM))
    S:Dropdown("Position", PointItems, Get(ref, "point"), Set(ref, "point", RM))
    S:Skip()
    S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x", RM))
    S:Slider("Offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y", RM))
    L:Text("Addons can only read buffs while the game allows it (not in combat in dungeons and raids), " ..
        "so this check pauses there and hides its icons rather than showing wrong ones.")
end

-------------------------------------------------------------------------------
-- Hand-over to Options.lua / the Edit Mode panels
-------------------------------------------------------------------------------
PR.AuraOptionsB = B

PR.optionTabs = PR.optionTabs or {}
PR.optionTabs.auras = { key = "auras", label = "Auras", subtabs = {
    { key = "partyDebuffs", label = "Party Debuffs",         build = Tab("party", B.Preview, B.Debuffs, B.BigDebuffs) },
    { key = "partyBuffs",   label = "Party Buffs & Private", build = Tab("party", B.Buffs, B.Private) },
    { key = "raidDebuffs",  label = "Raid Debuffs",          build = Tab("raid", B.Preview, B.Debuffs, B.BigDebuffs) },
    { key = "raidBuffs",    label = "Raid Buffs & Private",  build = Tab("raid", B.Buffs, B.Private) },
    { key = "indicators",   label = "Buff Indicators",       build = BuildIndicatorTab },
    { key = "missing",      label = "Missing Buffs",         build = Tab(nil, B.Missing) },
} }

PR.extraEditTabs = PR.extraEditTabs or {}
table.insert(PR.extraEditTabs, function(kind)
    if kind == "party" or kind == "raid" then
        return { key = "auras", label = "Auras", build = Tab(kind, B.Debuffs, B.BigDebuffs, B.Buffs, B.Private, B.EditNote) }
    end
end)
