-------------------------------------------------------------------------------
-- GravityUI - Tooltip options
-- Tabs: General | Visibility | Player | NPC & Mounts | Health Bar | Style | IDs
-- The same section builders feed the Edit Mode panel of the "Tooltip"
-- element. Getters resolve the profile lazily (profile switches / section
-- resets keep working); every setter applies live.
-------------------------------------------------------------------------------
local _, GUI = ...
local TT = GUI:GetModule("Tooltip")
if not TT then return end

local W = GUI.Widgets
local T = GUI.Theme

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local ANCHOR = Items({ { "MOVER", "Edit Mode position" }, { "CURSOR", "Follow the cursor" }, { "BLIZZARD", "Blizzard default" },
                      { "DM_ABOVE", "Above the Damage Meter" }, { "DM_BELOW", "Below the Damage Meter" },
                      { "DM_LEFT", "Left of the Damage Meter" }, { "DM_RIGHT", "Right of the Damage Meter" } })
local DM_ALIGN_H = Items({ { "RIGHT", "Right edges" }, { "LEFT", "Left edges" }, { "CENTER", "Centered" } })
local DM_ALIGN_V = Items({ { "BOTTOM", "Bottom edges" }, { "TOP", "Top edges" }, { "CENTER", "Centered" } })
local CURSOR = Items({ { "ANCHOR_CURSOR_RIGHT", "Right of the cursor" }, { "ANCHOR_CURSOR_LEFT", "Left of the cursor" },
                       { "ANCHOR_CURSOR", "Above the cursor" } })
local GROWTH = Items({ { "AUTO", "By screen position" }, { "UP", "Upwards" }, { "DOWN", "Downwards" } })
local COMBAT = Items({ { "SHOW", "Always show" }, { "HIDE", "Hide in combat" }, { "BOSS", "Hide in boss encounters" } })
local MODKEY = Items({ { "NONE", "None" }, { "SHIFT", "Shift" }, { "CTRL", "Ctrl" }, { "ALT", "Alt" } })
local VIS = Items({ { "SHOW", "Always show" }, { "HIDE", "Always hide" }, { "SHIFT", "Only with Shift" },
                    { "CTRL", "Only with Ctrl" }, { "ALT", "Only with Alt" } })
local BARPOS = Items({ { "BOTTOM", "Below the tooltip" }, { "TOP", "Above the tooltip" } })
local HTEXT = Items({ { "NONE", "None" }, { "PERCENT", "Percent" }, { "CURRENT", "Current health" }, { "BOTH", "Current + percent" } })

local function PointItems()
    local out = {}
    for _, p in ipairs(GUI.MOVER_POINTS) do out[#out + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end
    return out
end

local function Textures()
    local out = { { value = "", text = "Theme statusbar" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local function Ref(...)
    local path = { ... }
    return function()
        local t = GUI.db.profile.tooltip
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end
local function R() TT:Refresh() end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k) return function(v) ref()[k] = v; R() end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k) return function(r, g, b, a) ref()[k] = { r, g, b, a or 1 }; R() end end

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

local function Fonts(S, ref, label)
    return S:Dropdown(label .. " font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font"),
            "Global font = the theme font (Global Settings > Theme)."),
        S:Dropdown(label .. " outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline")),
        S:Slider(label .. " font size", 6, 32, 1, Get(ref, "size"), Set(ref, "size"))
end

-- another addon's tooltip skin is active (double backgrounds / anchors):
-- EllesmereUI with its custom tooltips on (read only, while it is loaded)
local function ForeignSkinActive()
    if not (C_AddOns and C_AddOns.IsAddOnLoaded) then return false end
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "EllesmereUI")
    if not (ok and loaded) then return false end
    local db = rawget(_G, "EllesmereUIDB")
    return type(db) == "table" and type(db.profiles) == "table" and db.customTooltips ~= false
end

local function Tab(...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L) end
        return L
    end
end

local B = {}
TT.OptionBuilders = B

-------------------------------------------------------------------------------
-- General / Visibility
-------------------------------------------------------------------------------
function B.General(L)
    local r = Ref()
    local S = L:Section("Tooltip")
    Note(S, "Styles the game tooltips and adds player, NPC and ID information. In instances and in combat the game hides "
        .. "some unit data (names, guilds, levels, health, auras): those parts then stay as the game shows them.")
    if ForeignSkinActive() then
        Note(S, "|cffffaa00Another addon's tooltip skin is active.|r Turn it off there to avoid double backgrounds and anchors.")
    end
    S:Toggle("Preview", function() return TT.preview end, function(v) TT:SetPreview(v) end,
        "Shows a sample tooltip with the current settings while the options are open (Edit Mode always shows it).")
    S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end)

    S = L:Section("Anchor")
    S:Dropdown("Position", ANCHOR, Get(r, "anchor"), Set(r, "anchor"),
        "Edit Mode position: the element \"Tooltip\". Follow the cursor: the tooltip moves with the mouse. "
        .. "Blizzard default: the game's own HUD tooltip position. Above / below / left / right of the Damage Meter: "
        .. "attached to Damage Meter window 1; while that window is hidden or the Damage Meter is off, the Edit Mode "
        .. "position is used instead.")
    local function meter() return TT.DM_ANCHORS[r().anchor] and true or false end
    local function meterVert() local a = r().anchor return a == "DM_ABOVE" or a == "DM_BELOW" end
    local function meterSide() local a = r().anchor return a == "DM_LEFT" or a == "DM_RIGHT" end
    S:DependsOn(S:Slider("Gap to the meter", 0, 40, 1, Get(r, "dmGap"), Set(r, "dmGap"),
        "Damage Meter positions only: space between the meter window and the tooltip.", W.PX), meter)
    S:DependsOn(S:Dropdown("Horizontal alignment", DM_ALIGN_H, Get(r, "dmAlignH"), Set(r, "dmAlignH"),
        "Above / below the Damage Meter: which edges of tooltip and meter line up. Right edges suit a meter at the "
        .. "right side of the screen."), meterVert)
    S:DependsOn(S:Dropdown("Vertical alignment", DM_ALIGN_V, Get(r, "dmAlignV"), Set(r, "dmAlignV"),
        "Left / right of the Damage Meter: which edges of tooltip and meter line up. Bottom edges suit a meter at the "
        .. "bottom of the screen."), meterSide)
    local function cursor() return r().anchor == "CURSOR" end
    S:DependAll(cursor,
        S:Dropdown("Cursor side", CURSOR, Get(r, "cursorAnchor"), Set(r, "cursorAnchor"), "Follow the cursor only."),
        S:Slider("Cursor offset X", -100, 100, 1, Get(r, "cursorX"), Set(r, "cursorX"),
            "Follow the cursor only (left / right side).", W.PX),
        S:Slider("Cursor offset Y", -100, 100, 1, Get(r, "cursorY"), Set(r, "cursorY"),
            "Follow the cursor only (left / right side).", W.PX))
    S:DependsOn(S:Dropdown("Growth", GROWTH, Get(r, "growth"), Set(r, "growth"),
        "Edit Mode position only (also the fallback of the Damage Meter positions). By screen position: the tooltip grows away from the nearest screen edge."),
        function() return r().anchor == "MOVER" or meter() end)
    S:Slider("Scale", 0.5, 2, 0.05, Get(r, "scale"), Set(r, "scale"), "Scale of the styled tooltips.", W.PCT)
end

function B.Visibility(L)
    local r = Ref()
    local S = L:Section("Combat")
    S:Dropdown("In combat", COMBAT, Get(r, "combat"), Set(r, "combat"))
    S:DependsOn(S:Dropdown("Show with key", MODKEY, Get(r, "combatKey"), Set(r, "combatKey"),
        "While held, a tooltip hidden by the combat rule is shown (also when pressed while hovering)."),
        function() return (r().combat or "SHOW") ~= "SHOW" end)

    local v = Ref("visibility")
    S = L:Section("Context")
    Note(S, "Applies to the game tooltip. A hidden tooltip is faded out, never closed, so other UI stays untouched.")
    S:Dropdown("World (NPCs / players)", VIS, Get(v, "npcs"), Set(v, "npcs"))
    S:Dropdown("Abilities (action bars)", VIS, Get(v, "abilities"), Set(v, "abilities"))
    S:Dropdown("Items (bags / bank)", VIS, Get(v, "items"), Set(v, "items"))
    S:Dropdown("Unit frames", VIS, Get(v, "frames"), Set(v, "frames"),
        "Tooltips of unit frames (player, target, party, raid ...): GravityUI's and Blizzard's.")
    S:Dropdown("Cooldown Manager icons", VIS, Get(v, "cdm"), Set(v, "cdm"))
end

-------------------------------------------------------------------------------
-- Player / NPC & Mounts
-------------------------------------------------------------------------------
function B.Player(L)
    local r = Ref()
    local S = L:Section("Name")
    S:Toggle("Class colored names", Get(r, "classColorName"), Set(r, "classColorName"))
    S:Toggle("Titles", Get(r, "showTitles"), Set(r, "showTitles"), "Name with the player's title.")
    S:Toggle("AFK / DND tag", Get(r, "showAFK"), Set(r, "showAFK"))

    S = L:Section("Guild")
    local function guild() return r().showGuildInfo end
    S:Toggle("Guild name", Get(r, "showGuildInfo"), Set(r, "showGuildInfo"),
        "Recolors the guild line (added when the game leaves it out, e.g. in instances).")
    S:DependsOn(S:Toggle("Guild rank", Get(r, "showGuildRank"), Set(r, "showGuildRank")), guild)
    S:DependsOn(S:Color("Guild color", CGet(r, "guildColor"), CSet(r, "guildColor")), guild)
    S:DependsOn(S:Color("Rank color", CGet(r, "rankColor"), CSet(r, "rankColor")),
        function() return guild() and r().showGuildRank end)
    S:DependsOn(S:Toggle("Highlight guildmates", Get(r, "guildmateHighlight"), Set(r, "guildmateHighlight")), guild)
    S:DependsOn(S:Color("Guildmate color", CGet(r, "guildmateColor"), CSet(r, "guildmateColor")),
        function() return guild() and r().guildmateHighlight end)

    S = L:Section("Level & Class")
    S:Toggle("Color level by difficulty", Get(r, "showColoredLevel"), Set(r, "showColoredLevel"), "Players and NPCs.")
    S:Toggle("Spec & class", Get(r, "showSpecAndClass"), Set(r, "showSpecAndClass"),
        "Class colored, with the specialization (your own, or once the player has been inspected).")
    S:Toggle("Compact level line", Get(r, "compactLevel"), Set(r, "compactLevel"), "\"90 Tauren Warrior\" without \"Level\" and \"(Player)\".")
    S:Toggle("Color faction", Get(r, "showFaction"), Set(r, "showFaction"), "Colors the Alliance / Horde line.")
    S:DependAll(Get(r, "showFaction"),
        S:Color("Alliance color", CGet(r, "allianceColor"), CSet(r, "allianceColor")),
        S:Color("Horde color", CGet(r, "hordeColor"), CSet(r, "hordeColor")))

    S = L:Section("Extra Lines")
    if not GUI.isForever then   -- WoW Forever: no realms (the name line shows the surname)
        S:Toggle("Server (cross-realm)", Get(r, "showServer"), Set(r, "showServer"), "Only for players of another realm.")
    end
    S:Toggle("Target", Get(r, "showTarget"), Set(r, "showTarget"), "Whom the unit is targeting.")
    S:Toggle("Item level", Get(r, "showItemLevel"), Set(r, "showItemLevel"),
        "Inspects players out of combat (throttled, cached for 10 minutes); appears a moment after hovering.")
    if GUI:HasFeature("mplus") then   -- WoW Forever: no Mythic+
        S:Toggle("Mythic+ rating", Get(r, "showMythicScore"), Set(r, "showMythicScore"))
    end
end

function B.NPC(L)
    local r = Ref()
    local S = L:Section("NPCs")
    S:Toggle("Reaction colored names", Get(r, "npcNameColor"), Set(r, "npcNameColor"),
        "Hostile / neutral / friendly colors from Global Settings > Colors.")
    S:Toggle("Color level by difficulty", Get(r, "showColoredLevel"), Set(r, "showColoredLevel"), "Players and NPCs.")
    S:Toggle("NPC ID", Get(r, "showNPCID"), Set(r, "showNPCID"))

    S = L:Section("Mount")
    S:Toggle("Mount name", Get(r, "showMount"), Set(r, "showMount"),
        "The mount a player is riding. Not shown while the game hides the player's auras (instances / combat).")
    S:DependsOn(S:Toggle("Owned check", Get(r, "mountOwned"), Set(r, "mountOwned"),
        "Check mark if you own the mount, cross if not."), Get(r, "showMount"))
end

-------------------------------------------------------------------------------
-- Health bar
-------------------------------------------------------------------------------
function B.Health(L)
    local r = Ref()
    local S = L:Section("Health Bar")
    local function bar() return not r().hideHealthBar end
    S:Toggle("Show health bar", bar, function(v) r().hideHealthBar = not v; R() end)
    S:DependAll(bar,
        S:Slider("Height", 1, 20, 1, Get(r, "healthBarHeight"), Set(r, "healthBarHeight"), nil, W.PX),
        S:Dropdown("Position", BARPOS, Get(r, "healthBarPos"), Set(r, "healthBarPos")),
        S:Slider("Gap", -4, 20, 1, Get(r, "healthBarGap"), Set(r, "healthBarGap"),
            "Space between tooltip and bar, in physical pixels.", W.PX),
        S:Dropdown("Texture", Textures, Get(r, "healthBarTexture"), Set(r, "healthBarTexture")),
        S:Toggle("Border", Get(r, "healthBarBorder"), Set(r, "healthBarBorder"), "Pixel border in the tooltip border color."),
        S:Color("Background", CGet(r, "healthBarBg"), CSet(r, "healthBarBg"), true))

    S = L:Section("Color")
    S:DependsOn(S:Toggle("Class color", Get(r, "useClassColorHealth"), Set(r, "useClassColorHealth"),
        "Players in class color, NPCs in their reaction color."), bar)
    S:DependsOn(S:Color("Color", CGet(r, "healthColor"), CSet(r, "healthColor"), false, "Used when class color is off."),
        function() return bar() and not r().useClassColorHealth end)

    local t = Ref("healthTextFont")
    local function text() return bar() and (r().healthText or "NONE") ~= "NONE" end
    S = L:Section("Health Text")
    S:DependsOn(S:Dropdown("Text", HTEXT, Get(r, "healthText"), Set(r, "healthText"),
        "Read straight from the game (also where health is hidden from addons, it is only displayed). "
        .. "Shown on the health bar."), bar)
    S:DependsOn(S:Color("Text color", CGet(t, "color"), CSet(t, "color"), true), text)
    S:DependAll(text, Fonts(S, t, "Text"))
    S:DependAll(text,
        S:Dropdown("Text anchor", PointItems, Get(t, "point"), Set(t, "point")),
        S:Slider("Text offset X", -100, 100, 1, Get(t, "x"), Set(t, "x"), nil, W.PX),
        S:Slider("Text offset Y", -30, 30, 1, Get(t, "y"), Set(t, "y"), nil, W.PX))
end

-------------------------------------------------------------------------------
-- Style
-------------------------------------------------------------------------------
function B.Style(L)
    local r = Ref()
    local S = L:Section("Background & Border")
    local function custom() return r().customStyle end
    S:Toggle("Custom style", Get(r, "customStyle"), Set(r, "customStyle"), "Flat background with a pixel border instead of Blizzard's art.")
    S:Toggle("All game tooltips", Get(r, "styleAll"), Set(r, "styleAll"),
        "Also item links, comparison and other game tooltips. Off: the main tooltip and its comparisons only.")
    S:DependAll(custom,
        S:Color("Background color", CGet(r, "bgColor"), CSet(r, "bgColor")),
        S:Slider("Background opacity", 0, 1, 0.05, Get(r, "bgAlpha"), Set(r, "bgAlpha"), nil, W.PCT),
        S:Toggle("Accent colored border", Get(r, "useThemeColor"), Set(r, "useThemeColor"), "Uses the theme accent color."))
    S:DependsOn(S:Color("Border color", CGet(r, "borderColor"), CSet(r, "borderColor"), true),
        function() return custom() and not r().useThemeColor end)
    S:DependAll(custom,
        S:Slider("Border size", 0, 4, 1, Get(r, "borderSize"), Set(r, "borderSize"), "Physical pixels, 0 = no border.", W.PX),
        S:Toggle("Class / reaction border", Get(r, "classBorder"), Set(r, "classBorder"), "Unit tooltips take the unit's color."),
        S:Toggle("Item quality border", Get(r, "qualityBorder"), Set(r, "qualityBorder"), "Item tooltips take the quality color."))

    S = L:Section("Fonts")
    S:Toggle("Font override", Get(r, "fontOverride"), Set(r, "fontOverride"), "Off: the game's tooltip fonts.")
    S:DependAll(Get(r, "fontOverride"), Fonts(S, Ref("fonts", "header"), "Title"))
    S:DependAll(Get(r, "fontOverride"), Fonts(S, Ref("fonts", "text"), "Text"))
end

-------------------------------------------------------------------------------
-- IDs
-------------------------------------------------------------------------------
function B.IDs(L)
    local r = Ref()
    local S = L:Section("IDs")
    S:Toggle("Spell ID", Get(r, "showSpellID"), Set(r, "showSpellID"), "Also for macros (the spell the macro shows).")
    S:Toggle("Aura ID", Get(r, "showAuraID"), Set(r, "showAuraID"))
    S:Toggle("Item ID", Get(r, "showItemID"), Set(r, "showItemID"))
    S:Toggle("NPC ID", Get(r, "showNPCID"), Set(r, "showNPCID"))
    S:Toggle("Icon ID", Get(r, "showIconID"), Set(r, "showIconID"))
    S:Toggle("Texture ID", Get(r, "showTextureID"), Set(r, "showTextureID"), "Only where the tooltip data carries one.")
    S:Toggle("Other IDs", Get(r, "showOtherIDs"), Set(r, "showOtherIDs"), "Currency, mount, quest, achievement and toy IDs.")
    S:Dropdown("Only with key", MODKEY, Get(r, "idModifier"), Set(r, "idModifier"),
        "The IDs only appear while this key is held when the tooltip opens.")
    S:Toggle("Accent colored labels", Get(r, "useThemeColorID"), Set(r, "useThemeColorID"))
    S:DependsOn(S:Color("Label color", CGet(r, "idColor"), CSet(r, "idColor")), function() return not r().useThemeColorID end)
    Note(S, "IDs the game hides in restricted content (e.g. enemy auras in combat) are left out.")

    S = L:Section("Items")
    S:Toggle("Max stack size", Get(r, "showMaxStack"), Set(r, "showMaxStack"))
    S:DependsOn(S:Toggle("Item quality border", Get(r, "qualityBorder"), Set(r, "qualityBorder"),
        "Item tooltips take the quality color (needs \"Custom style\")."), Get(r, "customStyle"))
end

-------------------------------------------------------------------------------
-- Edit Mode panel ("Position" is added by the panel)
-------------------------------------------------------------------------------
function TT:EditTabs()
    return {
        { key = "general", label = "General", build = Tab(B.General, B.Visibility) },
        { key = "style", label = "Style", build = Tab(B.Style) },
        { key = "health", label = "Health Bar", build = Tab(B.Health) },
    }
end
if GUI:GetMover(TT.MOVER) then GUI:SetMoverSettings(TT.MOVER, TT:EditTabs()) end

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
GUI.Options:RegisterPage({
    key = "tooltip", label = "Tooltip", order = 66, group = "Modules",
    module = "Tooltip",
    desc = "Tooltip anchor, style, player and NPC info, health bar and IDs.",
    keywords = "tooltip tooltips anchor cursor guild rank faction level spec class mount realm server target item level "
        .. "ilvl inspect mythic rating score health bar spell id item id npc id aura id icon id border font damage meter",
    tabs = {
        { key = "general", label = "General", build = Tab(B.General) },
        { key = "visibility", label = "Visibility", build = Tab(B.Visibility) },
        { key = "player", label = "Player", build = Tab(B.Player) },
        { key = "npc", label = "NPC & Mounts", build = Tab(B.NPC) },
        { key = "health", label = "Health Bar", build = Tab(B.Health) },
        { key = "style", label = "Style", build = Tab(B.Style) },
        { key = "ids", label = "IDs", build = Tab(B.IDs) },
    },
})
