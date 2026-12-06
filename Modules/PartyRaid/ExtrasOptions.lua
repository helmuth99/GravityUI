-------------------------------------------------------------------------------
-- GravityUI v2 - Party & Raid options: "Boss & Extras"
--
-- Subtabs: Portraits (party + raid) | Pets | Party Targets | Boss Frames.
-- Loads before Options.lua and hands the tab over through
-- PR.optionTabs.extras. The generic section builders of Options.lua
-- (PR.OptionsB: Health / Power / Borders / Absorbs / Texts / Range / Dispel)
-- work on any layout table and are resolved lazily when a page is built;
-- the group specific sections live here. The same builders feed the Edit
-- Mode panels of the movers PR_pets / PR_targets / PR_boss
-- (PR:ExtraEditTabs) and the "Portrait" tab of the party / raid movers.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
if not PR then return end

local W = GUI.Widgets

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local MODES = Items({ { "none", "None" }, { "2d", "2D portrait" }, { "3d", "3D model" }, { "class", "Class icon" } })
local PLACEMENT = Items({ { "attached", "Attached (outside the frame)" }, { "inside", "Inside the health bar" } })
local SIDES = Items({ { "LEFT", "Left" }, { "RIGHT", "Right" } })
local TARGET_SIDES = Items({ { "RIGHT", "Right" }, { "LEFT", "Left" }, { "BELOW", "Below" } })
local TARGET_MODES = Items({ { "attached", "Beside the party frames" }, { "free", "Own column (movable)" } })
local GROWTH = Items({ { "DOWN", "Down" }, { "UP", "Up" }, { "RIGHT", "Right" }, { "LEFT", "Left" } })
local DISPLAY = Items({ { "friendly", "Friendly bosses only (healable)" }, { "all", "All boss units" } })
local STRATA = Items({ { "BACKGROUND", "Background" }, { "LOW", "Low" }, { "MEDIUM", "Medium" }, { "HIGH", "High" } })
local TOOLTIP_MODES = Items({ { "always", "Always" }, { "ooc", "Out of combat only" }, { "never", "Never" } })

local function PointItems()
    local out = {}
    for _, p in ipairs(PR.POINTS) do out[#out + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end
    return out
end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local WHITE = { 1, 1, 1 }

local function LRef(kind, ...)
    local path = { ... }
    return function()
        local t = PR:L(kind)
        for _, k in ipairs(path) do
            if type(t) ~= "table" then return nil end
            t = t[k]
        end
        if type(t) ~= "table" then return nil end
        return t
    end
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

local function R() PR:Refresh() end
local function RL() PR:RefreshLayout() end
local function RLReload() PR:RefreshLayout(); GUI:RequestReload() end
-- healer mana / player group (plain frames, rebuilt at once)
local function TD()
    if PR.RefreshTextDisplays then PR:RefreshTextDisplays() end
    GUI:NotifySettingsChanged()
end

local POSITION = Items({ { "free", "Own mover" }, { "attached", "Beside the group frames" } })
local ATTACH_TO = Items({ { "auto", "Party or raid frames (shown ones)" }, { "party", "Party frames" }, { "raid", "Raid frames" } })
local ATTACH_SIDES = Items({ { "RIGHT", "Right" }, { "LEFT", "Left" }, { "BELOW", "Below" }, { "ABOVE", "Above" } })
local HM_MODES = Items({ { "none", "Off" }, { "party", "In parties" }, { "raid", "In raids" }, { "both", "Parties and raids" } })
local HM_NAMES = Items({ { "never", "Never" }, { "raid", "In raids" }, { "always", "Always" } })
local ALIGN = Items({ { "LEFT", "Left" }, { "CENTER", "Center" }, { "RIGHT", "Right" } })
local UPDOWN = Items({ { "DOWN", "Down" }, { "UP", "Up" } })
local VALUE_COLOR = Items({ { "custom", "Custom color" }, { "power", "Mana color" } })
local LABEL_FORMAT = Items({ { "number", "Number (3)" }, { "full", "Text (Group 3)" } })
local LABEL_COLOR = Items({ { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom color" } })
local SHOW_IN = Items({ { "raid", "Raids" }, { "group", "Parties and raids" } })
local OUTLINES = GUI.Theme and GUI.Theme.OUTLINE_OVERRIDE_ITEMS or Items({ { "global", "Global" } })

local function FontItems()
    local T = GUI.Theme
    if T and T.FontOverrideItems then return T:FontOverrideItems() end
    return { { value = "", text = "Global font" } }
end

-------------------------------------------------------------------------------
-- Tabs: parts are own builders fn(L, kind) or names of PR.OptionsB builders
-------------------------------------------------------------------------------
local function Part(p)
    if type(p) == "function" then return p end
    return function(L, kind, ...)
        local B = PR.OptionsB
        local fn = B and B[p]
        if fn then return fn(L, kind, ...) end
    end
end

local function Tab(kind, ...)
    local parts = {}
    for i, p in ipairs({ ... }) do parts[i] = Part(p) end
    return function(content, width)
        if PR.OptionsTab then return PR.OptionsTab(kind, unpack(parts))(content, width) end
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L, kind, content, width) end
        return L
    end
end

-------------------------------------------------------------------------------
-- Section builders
-------------------------------------------------------------------------------
local XB = {}
PR.ExtrasB = XB

-- own mover or attached beside the party / raid frames (pets, boss)
local function PositionSection(L, l, label)
    local S = L:Section("Position")
    S:Dropdown("Position", POSITION, Get(l, "position"), Set(l, "position", RL),
        "Own mover: placed in Edit Mode (\"" .. label .. "\"). Beside the group frames: follows the party or raid frames.")
    S:Dropdown("Attach to", ATTACH_TO, Get(l, "attachTo"), Set(l, "attachTo", RL))
    S:Dropdown("Side", ATTACH_SIDES, Get(l, "attachSide"), Set(l, "attachSide", RL))
    S:Slider("Gap", 0, 60, 1, Get(l, "attachGap"), Set(l, "attachGap", RL), "Pixels between the group frames and these frames.")
end

-- size / strata / tooltip of an extra group
local function FrameRows(S, l)
    S:Slider("Width", 20, 300, 1, Get(l, "width"), Set(l, "width", RL))
    S:Slider("Height", 10, 150, 1, Get(l, "height"), Set(l, "height", RL))
    S:Dropdown("Frame strata", STRATA, Get(l, "strata"), Set(l, "strata", RL))
    S:Dropdown("Tooltip", TOOLTIP_MODES, Get(l, "tooltip"), Set(l, "tooltip", R))
end

function XB.Portrait(L, kind)
    local p = LRef(kind, "portrait")
    local b = LRef(kind, "portrait", "border")
    local S = L:Section((PR.KIND_LABEL[kind] or kind) .. " Portrait")
    S:Dropdown("Portrait", MODES, Get(p, "mode"), Set(p, "mode", R),
        "2D: the face of the unit. 3D: an animated model. Class icon: the class emblem.")
    S:Dropdown("Placement", PLACEMENT, Get(p, "style"), Set(p, "style", R),
        "Attached portraits sit outside the frame; inside portraits overlay the health bar.")
    S:Dropdown("Side", SIDES, Get(p, "side"), Set(p, "side", R))
    S:Slider("Size", 0, 200, 1, Get(p, "size"), Set(p, "size", R),
        "0 = frame height (attached) or health bar height (inside).")
    S:Slider("Gap", 0, 30, 1, Get(p, "gap"), Set(p, "gap", R), "Attached portraits only.")
    S:Slider("Opacity (inside)", 0.05, 1, 0.05, Get(p, "alpha"), Set(p, "alpha", R), "Portraits inside the health bar only.")
    S:Slider("Border size (pixels)", 0, 4, 1, Get(b, "size"), Set(b, "size", R))
    S:Skip()
    S:Color("Border color", CGet(b, "color"), CSet(b, "color", R))
    S:Toggle("Class colored border", Get(b, "classColor"), Set(b, "classColor", R))
    if kind == "party" then
        L:Text("Attached portraits take room beside the frames: with left / right growth raise the spacing, " ..
            "party targets or pets on the same side may need an offset.")
    end
end

function XB.Portraits(L)
    XB.Portrait(L, "party")
    XB.Portrait(L, "raid")
end

function XB.PetsFrame(L, kind)
    local l = LRef(kind)
    local S = L:Section("Pet Frames")
    S:Toggle("Show pets in parties", Get(l, "party"), Set(l, "party", RL),
        "Pets of your party members next to the party frames (own mover \"Pet Frames\" in Edit Mode).")
    S:Toggle("Show pets in raids", Get(l, "raid"), Set(l, "raid", RL), "Pets of every raid member.")
    S:Toggle("Include your own pet", Get(l, "includeOwn"), Set(l, "includeOwn", RL))
    S:Skip()
    FrameRows(S, l)

    S = L:Section("Pet Layout")
    S:Dropdown("Growth direction", GROWTH, Get(l, "growth"), Set(l, "growth", RL))
    S:Slider("Spacing", 0, 20, 1, Get(l, "spacing"), Set(l, "spacing", RL), "Pixels between two pets.")
    S:Slider("Pets per column", 1, 40, 1, Get(l, "unitsPerColumn"), Set(l, "unitsPerColumn", RL))
    S:Slider("Max columns", 1, 8, 1, Get(l, "maxColumns"), Set(l, "maxColumns", RL))
    S:Dropdown("Column direction", GROWTH, Get(l, "columnGrowth"), Set(l, "columnGrowth", RL),
        "Where the next column is placed.")
    S:Slider("Column spacing", 0, 40, 1, Get(l, "columnSpacing"), Set(l, "columnSpacing", RL))
    PositionSection(L, l, "Pet Frames")
end

function XB.TargetsFrame(L, kind)
    local l = LRef(kind)
    local S = L:Section("Party Targets")
    S:Toggle("Enable party targets", Get(l, "enabled"), Set(l, "enabled", RL),
        "A small frame with the target of every party member. Shown with the party frames.")
    S:Toggle("Include your own target", Get(l, "includeOwn"), Set(l, "includeOwn", RL))
    S:Dropdown("Position", TARGET_MODES, Get(l, "mode"), Set(l, "mode", RL),
        "\"Own column\" places the frames in their own mover \"Party Target Frames\" (Edit Mode).")
    S:Dropdown("Side", TARGET_SIDES, Get(l, "side"), Set(l, "side", RL), "Beside the party frames only.")
    S:Slider("Gap", 0, 40, 1, Get(l, "gap"), Set(l, "gap", RL), "Beside the party frames only.")
    S:Skip()
    S:Slider("Offset X", -100, 100, 1, Get(l, "x"), Set(l, "x", RL))
    S:Slider("Offset Y", -100, 100, 1, Get(l, "y"), Set(l, "y", RL))

    S = L:Section("Target Frames")
    FrameRows(S, l)
    S:Dropdown("Column growth", GROWTH, Get(l, "growth"), Set(l, "growth", RL), "Own column only.")
    S:Slider("Spacing", 0, 20, 1, Get(l, "spacing"), Set(l, "spacing", RL), "Own column only.")
    L:Text("The targets are updated twice a second (the game sends no events for them) and at once " ..
        "when a party member changes the target.")
end

function XB.BossFrame(L, kind)
    local l = LRef(kind)
    local S = L:Section("Boss Frames")
    S:Toggle("Enable boss frames", Get(l, "enabled"), Set(l, "enabled", RL))
    S:Dropdown("Show", DISPLAY, Get(l, "display"), Set(l, "display", function()
        RL()
        local t = l()
        if t and t.hideBlizzard then GUI:RequestReload() end
    end), "Friendly: only encounter NPCs you can heal. All: every boss unit of the encounter.")
    S:Toggle("Only as a healer", Get(l, "healersOnly"), Set(l, "healersOnly", RL),
        "Hidden unless your specialization is a healer.")
    S:Toggle("Hide Blizzard boss frames", Get(l, "hideBlizzard"), Set(l, "hideBlizzard", RLReload),
        "Only with \"All boss units\". Needs a reload.")
    FrameRows(S, l)
    S:Dropdown("Growth direction", GROWTH, Get(l, "growth"), Set(l, "growth", RL))
    S:Slider("Spacing", 0, 30, 1, Get(l, "spacing"), Set(l, "spacing", RL))
    S:Toggle("Fill the first slots", Get(l, "collapse"), Set(l, "collapse", RL),
        "Visible bosses move up into the first slots (also in combat). Off: every boss keeps its own slot.")
    PositionSection(L, l, "Boss Frames")
end

function XB.HealerMana(L)
    local c = LRef("healerMana")
    local S = L:Section("Healer Mana")
    S:Dropdown("Show", HM_MODES, Get(c, "mode"), Set(c, "mode", TD),
        "A list of the healers of your group with their mana (own mover \"Healer Mana\" in Edit Mode).")
    S:Dropdown("Names", HM_NAMES, Get(c, "showNames"), Set(c, "showNames", TD))
    S:Toggle("Class colored names", Get(c, "classNames"), Set(c, "classNames", TD))
    S:Slider("Name width", 20, 200, 1, Get(c, "nameWidth"), Set(c, "nameWidth", TD))
    S:Dropdown("Alignment", ALIGN, Get(c, "align"), Set(c, "align", TD))
    S:Dropdown("Growth direction", UPDOWN, Get(c, "growth"), Set(c, "growth", TD))
    S:Slider("Text size", 6, 32, 1, Get(c, "textSize"), Set(c, "textSize", TD))
    S:Slider("Spacing", 0, 20, 1, Get(c, "spacing"), Set(c, "spacing", TD))
    S:Dropdown("Mana color", VALUE_COLOR, Get(c, "colorMode"), Set(c, "colorMode", TD))
    S:Color("Custom color", CGet(c, "color"), CSet(c, "color", TD))
    S:Dropdown("Font", FontItems, Get(c, "font"), Set(c, "font", TD))
    S:Dropdown("Outline", OUTLINES, Get(c, "outline"), Set(c, "outline", TD))
end

function XB.PlayerGroup(L)
    local c = LRef("playerGroup")
    local bg = LRef("playerGroup", "background")
    local b = LRef("playerGroup", "border")
    local S = L:Section("Player Group Label")
    S:Toggle("Show your raid group", Get(c, "enabled"), Set(c, "enabled", TD),
        "Your subgroup number, only in raids (own mover \"Player Group\" in Edit Mode).")
    S:Dropdown("Format", LABEL_FORMAT, Get(c, "format"), Set(c, "format", TD))
    S:Slider("Text size", 6, 32, 1, Get(c, "textSize"), Set(c, "textSize", TD))
    S:Slider("Padding", 0, 20, 1, Get(c, "padding"), Set(c, "padding", TD))
    S:Dropdown("Text color", LABEL_COLOR, Get(c, "colorMode"), Set(c, "colorMode", TD))
    S:Color("Custom text color", CGet(c, "color"), CSet(c, "color", TD))
    S:Dropdown("Font", FontItems, Get(c, "font"), Set(c, "font", TD))
    S:Dropdown("Outline", OUTLINES, Get(c, "outline"), Set(c, "outline", TD))
    S = L:Section("Label Background")
    S:Toggle("Background", Get(bg, "enabled"), Set(bg, "enabled", TD))
    S:Color("Background color", CGet(bg, "color"), CSet(bg, "color", TD), true)
    S:Slider("Border size (pixels)", 0, 4, 1, Get(b, "size"), Set(b, "size", TD))
    S:Dropdown("Border color", LABEL_COLOR, Get(b, "colorMode"), Set(b, "colorMode", TD))
    S:Color("Custom border color", CGet(b, "color"), CSet(b, "color", TD))
end

local function PlayersGet(l)
    return function()
        local t = l()
        return (t and type(t.players) == "table") and table.concat(t.players, ", ") or ""
    end
end

local function PlayersSet(l)
    return function(v)
        local t = l()
        if not t then return end
        local out, seen = {}, {}
        for name in tostring(v or ""):gmatch("[^,]+") do
            name = name:gsub("^%s+", ""):gsub("%s+$", "")
            if name ~= "" and not seen[name] then
                seen[name] = true
                out[#out + 1] = name
            end
        end
        t.players = out
        RL()
    end
end

function XB.ExtraFrame(L, kind)
    local l = LRef(kind)
    local S = L:Section("Extra Frames")
    S:Toggle("Enable extra frames", Get(l, "enabled"), Set(l, "enabled", RL),
        "A second frame for the tanks and chosen players (own mover \"Extra Frames\" in Edit Mode).")
    S:Dropdown("Show in", SHOW_IN, Get(l, "showIn"), Set(l, "showIn", RL))
    S:Toggle("Tanks (assigned role)", Get(l, "tanks"), Set(l, "tanks", RL))
    S:Toggle("Main tanks / main assists", Get(l, "mainTanks"), Set(l, "mainTanks", RL),
        "Also members the raid leader marked as main tank or main assist.")
    S:Toggle("Never show yourself", Get(l, "excludeSelf"), Set(l, "excludeSelf", RL))
    S:Skip()
    S:Edit("Chosen players", PlayersGet(l), PlayersSet(l), true,
        "Names separated by commas, as the raid shows them (Name or Name-Realm). Changes apply out of combat.")
    S:Button(nil, "Add my target", function()
        if not PR:AddExtraPlayer("target") then PR:Print("Target a player of your group first.") end
        GUI:NotifySettingsChanged()
    end, "primary")
    S:Button(nil, "Clear the list", function()
        local t = l()
        if t then t.players = {} end
        RL()
    end, "danger")
    FrameRows(S, l)
    S = L:Section("Extra Layout")
    S:Dropdown("Growth direction", GROWTH, Get(l, "growth"), Set(l, "growth", RL))
    S:Slider("Spacing", 0, 20, 1, Get(l, "spacing"), Set(l, "spacing", RL))
    S:Slider("Frames per column", 0, 10, 1, Get(l, "wrapAfter"), Set(l, "wrapAfter", RL), "0 = no wrap.")
    S:Dropdown("Wrap direction", GROWTH, Get(l, "wrapGrowth"), Set(l, "wrapGrowth", RL),
        "Where the next column (and the chosen players after the tanks) go.")
    S:Slider("Wrap spacing", 0, 40, 1, Get(l, "wrapSpacing"), Set(l, "wrapSpacing", RL))
end

-- raid marker (the only indicator of the extra groups)
function XB.Marker(L, kind)
    local ref = LRef(kind, "icons", "raidMarker")
    local S = L:Section("Raid Marker")
    S:Toggle("Show raid marker", Get(ref, "enabled"), Set(ref, "enabled", R))
    S:Slider("Size", 6, 48, 1, Get(ref, "size"), Set(ref, "size", R))
    S:Dropdown("Anchor", PointItems, Get(ref, "point"), Set(ref, "point", R))
    S:Skip()
    S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x", R))
    S:Slider("Offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y", R))
end

-------------------------------------------------------------------------------
-- Options page tab
-------------------------------------------------------------------------------
PR.optionTabs = PR.optionTabs or {}
PR.optionTabs.extras = {
    key = "extras", label = "Boss & Extras", subtabs = {
        { key = "portraits", label = "Portraits", build = Tab(nil, XB.Portraits) },
        { key = "pets", label = "Pets",
          build = Tab("pets", XB.PetsFrame, "Range", "Health", "Power", "Borders", "Absorbs", "Texts", XB.Marker, "Dispel") },
        { key = "targets", label = "Party Targets",
          build = Tab("targets", XB.TargetsFrame, "Health", "Power", "Borders", "Absorbs", "Texts", XB.Marker) },
        { key = "boss", label = "Boss Frames",
          build = Tab("boss", XB.BossFrame, "Health", "Power", "Borders", "Absorbs", "Texts", XB.Marker, "Dispel") },
        { key = "extra", label = "Extra Frames",
          build = Tab("extra", XB.ExtraFrame, "Range", "Health", "Power", "Borders", "Absorbs", "Texts", "Icons", "Dispel") },
        { key = "healermana", label = "Healer Mana", build = Tab(nil, XB.HealerMana) },
        { key = "playergroup", label = "Group Label", build = Tab(nil, XB.PlayerGroup) },
    },
}

-------------------------------------------------------------------------------
-- Edit Mode panels
-------------------------------------------------------------------------------
local FRAME_SECTION = { pets = XB.PetsFrame, targets = XB.TargetsFrame, boss = XB.BossFrame, extra = XB.ExtraFrame }

function PR:ExtraEditTabs(kind)
    if kind == "healerMana" then
        return { { key = "healermana", label = "Healer Mana", build = Tab(nil, XB.HealerMana) } }
    elseif kind == "playerGroup" then
        return { { key = "playergroup", label = "Group Label", build = Tab(nil, XB.PlayerGroup) } }
    end
    local frame = FRAME_SECTION[kind]
    if not frame then return nil end
    local icons
    if kind == "targets" then icons = Tab(kind, XB.Marker)
    elseif kind == "extra" then icons = Tab(kind, "Icons", "Dispel")
    else icons = Tab(kind, XB.Marker, "Dispel") end
    local list = {
        { key = "frame", label = "Frame", build = (kind == "pets" or kind == "extra") and Tab(kind, frame, "Range") or Tab(kind, frame) },
        { key = "look",  label = "Look",  build = Tab(kind, "Health", "Power", "Borders", "Absorbs") },
        { key = "texts", label = "Texts", build = Tab(kind, "Texts") },
        { key = "icons", label = "Icons", build = icons },
    }
    -- tabs of other files (e.g. auras) when this group carries their settings
    local l = PR:L(kind)
    if l and l.auras then
        for _, fn in ipairs(PR.extraEditTabs or {}) do
            local ok, t = pcall(fn, kind)
            if ok and t then list[#list + 1] = t end
        end
    end
    return list
end

-- "Portrait" tab of the party / raid movers
PR.extraEditTabs = PR.extraEditTabs or {}
table.insert(PR.extraEditTabs, function(kind)
    if kind == "party" or kind == "raid" then
        return { key = "portrait", label = "Portrait", build = Tab(kind, XB.Portrait) }
    end
end)
