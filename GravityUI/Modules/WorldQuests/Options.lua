-------------------------------------------------------------------------------
-- GravityUI - Options: World Quests
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local M = GUI:GetModule("WorldQuests")
if not M then return end

local function DB() return GUI.db.profile.worldquests end
local function Apply() M:ApplySettings() end
local function Get(k) return function() return DB()[k] end end
local function Set(k) return function(v) DB()[k] = v; Apply() end end
local function FGet(k) return function() return DB().filters[k] ~= false end end
local function FSet(k) return function(v) DB().filters[k] = v and true or false; Apply() end end

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

local SIDES = { { value = "RIGHT", text = "Right of the map" }, { value = "LEFT", text = "Left of the map" } }

local function SortItems()
    local out = {}
    for _, s in ipairs(M.SORTS) do out[#out + 1] = { value = s.key, text = s.label } end
    return out
end

local function Build(content, width)
    local L = W:Layout(content, width)

    local S = L:Section("World Quests")
    Note(S, "Lists the world quests of the map shown in the world map in an own panel next to it: zone maps show "
        .. "their zone, continent maps every zone of the continent. The small tab at the map edge opens and closes "
        .. "the list. Left-click a quest to super track it and show it on the map, Shift-click to watch it, "
        .. "right-click for more (map pin).")
    S:Toggle("Open with the map", Get("open"), Set("open"),
        "The list opens together with the world map. The tab at the map edge switches it as well.")
    S:Toggle("Show on the map on click", Get("zoomOnClick"), Set("zoomOnClick"),
        "Left-click switches the world map to the quest's zone (not in combat).")

    S = L:Section("Panel")
    S:Dropdown("Position", SIDES, Get("side"), Set("side"),
        "Side of the world map the list docks to. On the maximized map it lies inside the map edge.")
    S:Slider("Width", 220, 480, 10, Get("width"), Set("width"), nil, W.PX)
    S:Slider("Font size", 9, 16, 1, Get("fontSize"), Set("fontSize"))
    S:Toggle("Reward totals", Get("totals"), Set("totals"),
        "Sum of gold, gear, currencies and reputation of the quests shown, below the list.")
    S:Toggle("Further reward icons", Get("secondary"), Set("secondary"),
        "Small icons of up to two more rewards next to the time left.")
    S:Toggle("Color the time left", Get("timeColors"), Set("timeColors"),
        "Red below 1 hour, orange below 4 hours.")
    S:Toggle("Group by zone on continent maps", Get("groupZones"), Set("groupZones"),
        "Zone headers (click to fold) when a continent map is shown.")
    S:DependsOn(S:Toggle("Zone name after the title", Get("showZone"), Set("showZone"),
        "Continent maps without zone headers: the zone follows the quest name."),
        function() return not DB().groupZones end)

    S = L:Section("Sorting & Filters")
    S:Dropdown("Sort by", SortItems, Get("sort"), Set("sort"), "Also in the list's own Sort menu.")
    for _, fl in ipairs(M.FILTERS) do
        S:Toggle(fl.label, FGet(fl.key), FSet(fl.key))
    end
    S:Toggle("Only the watched faction", Get("watchedFaction"), Set("watchedFaction"),
        "Only quests that give reputation with the faction watched in the reputation panel.")
    S:Button(nil, "Show all", function() M:ResetFilters() end, nil,
        "Turns every filter back on and clears the search.")
    Note(S, "Filters show quests with at least one reward of the checked types. Quests whose rewards are still "
        .. "loading are always shown.")

    S = L:Section("Map Pins")
    S:Toggle("Reward icons on the map pins", Get("pinIcons"), Set("pinIcons"),
        "A small icon of the main reward on Blizzard's world quest pins of the world map.")
    S:DependsOn(S:Slider("Icon size", 0.6, 1.6, 0.1, Get("pinScale"), Set("pinScale"), nil, W.PCT),
        function() return DB().pinIcons or DB().continentPins end)
    S:DependsOn(S:Toggle("Amount below the pin", Get("pinAmount"), Set("pinAmount"),
        "Gold, item level or currency amount of the main reward below the pin."),
        function() return DB().pinIcons or DB().continentPins end)
    S:Toggle("Highlight the pin on hover", Get("pinHighlight"), Set("pinHighlight"),
        "Hovering a quest in the list marks its pin on the map.")
    S:Toggle("Show world quests on continent maps", Get("continentPins"), Set("continentPins"),
        "Blizzard shows world quest pins only on zone maps: own pins (reward icon, ring in quality or time color) for every world quest on continent maps. Hover, click and Shift-click work like in the list.")
    S:DependsOn(S:Toggle("Map pins follow the list filters", Get("pinFilters"), Set("pinFilters"),
        "The continent pins show only the quests the list shows (reward filters, watched faction, search)."),
        function() return DB().continentPins end)
    return L
end

GUI.Options:RegisterPage({
    key = "worldquests", label = "World Quests", order = 46, group = "Modules",
    module = "WorldQuests",
    desc = "World quest list docked to the world map: rewards, time left, sorting, filters, reward totals and reward icons on the map pins.",
    keywords = "world quest quests wq world quest tab map rewards emissary bounty reputation gold gear currency pins time left",
    build = Build,
})
