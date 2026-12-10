-------------------------------------------------------------------------------
-- GravityUI - Minimap options
-- Section builders (B.*) are used by BOTH the options window and the Edit
-- Mode panel (tabs of the "Minimap" and "Icon Catcher" movers), so both
-- always edit the same values. Every getter resolves the DB lazily, so cached
-- pages keep working after a profile switch.
-------------------------------------------------------------------------------
local _, GUI = ...
local MM = GUI:GetModule("Minimap")
local W = GUI.Widgets
local T = GUI.Theme

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local SHAPE_ITEMS = Items({ { "SQUARE", "Square" }, { "ROUND", "Round" } })
local STRATA_ITEMS = Items({ { "BACKGROUND", "Background" }, { "LOW", "Low" }, { "MEDIUM", "Medium" }, { "HIGH", "High" } })
local BORDER_COLORS = Items({ { "theme", "Theme border" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local CLICK_ITEMS = Items({ { "none", "Nothing" }, { "calendar", "Calendar" }, { "tracking", "Tracking menu" }, { "clock", "Clock / stopwatch" } })
local VIS_ITEMS = Items({ { "always", "Always" }, { "mouseover", "Mouseover (fade)" }, { "nocombat", "Hidden in combat" } })
local OUTLINE_ITEMS = Items({ { "", "None" }, { "OUTLINE", "Outline" }, { "THICKOUTLINE", "Thick outline" } })
local TEXT_COLORS = Items({ { "custom", "Custom" }, { "accent", "Accent color" }, { "class", "Class color" } })
local ZONE_COLORS = Items({ { "accent", "Accent color" }, { "class", "Class color" }, { "pvp", "PvP zone colors" }, { "custom", "Custom" } })
local DIFF_COLORS = Items({ { "difficulty", "By difficulty" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local CLOCK_SOURCE = Items({ { "local", "Local time" }, { "realm", "Realm time" } })
local CLOCK_FORMAT = Items({ { "auto", "Game setting" }, { "24h", "24 hours" }, { "12h", "12 hours" } })
local STYLE_ITEMS = Items({ { "BUTTON", "Button" }, { "BAR", "Bar" } })
local OPEN_ITEMS = Items({ { "click", "Click" }, { "hover", "Mouseover" } })
local GROW_ITEMS = Items({ { "AUTO", "Automatic (away from the edge)" }, { "DOWN", "Down" }, { "UP", "Up" }, { "LEFT", "Left" }, { "RIGHT", "Right" } })
local ICON_ITEMS = Items({ { "logo", "GravityUI logo" }, { "gear", "Gear" }, { "bag", "Bag" }, { "map", "Map" } })
local ICON_COLORS = Items({ { "accent", "Accent color" }, { "class", "Class color" }, { "white", "White" }, { "custom", "Custom" } })
local BAR_COLORS = Items({ { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })

local function PointItems()
    local out = {}
    for _, p in ipairs(GUI.MOVER_POINTS) do out[#out + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end
    return out
end

local function FontItems()
    local out = { { value = "", text = "Theme font" } }
    for _, it in ipairs(W:MediaItems("font")) do out[#out + 1] = it end
    return out
end

-- lazy table references + getters / setters
local function DBRef(...)
    local path = { ... }
    return function()
        local t = MM.db
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k, after) return function(v) ref()[k] = v; if after then after() end end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k, after) return function(r, g, b, a) ref()[k] = { r, g, b, a }; if after then after() end end end

local function RMap() MM:RefreshMap() end
local function RLayout() if MM.isSetup then MM:LayoutMap() end end
local function RCatcher() MM:RefreshCatcher() end
local function RDrawer() if MM.isSetup then MM:RefreshDrawer() end end

-------------------------------------------------------------------------------
-- Builders
-------------------------------------------------------------------------------
local B = {}
MM.OptionBuilders = B

function B.Map(L)
    local ref = DBRef()
    local S = L:Section("Map")
    S:Slider("Size", 100, 500, 1, Get(ref, "size"), Set(ref, "size", RMap), nil, W.PX)
    S:Slider("Scale", 0.5, 2, 0.05, Get(ref, "scale"), Set(ref, "scale", RMap), nil, W.PCT)
    S:Dropdown("Shape", SHAPE_ITEMS, Get(ref, "shape"), Set(ref, "shape", RMap),
        "Square or round. Addon buttons that stay on the map follow the shape.")
    S:Dropdown("Frame strata", STRATA_ITEMS, Get(ref, "strata"), Set(ref, "strata", RMap), W.TIP_STRATA)
end

function B.Border(L)
    local ref = DBRef("border")
    local S = L:Section("Border")
    S:Slider("Border size", 0, 6, 1, Get(ref, "size"), Set(ref, "size", RMap), "0 = no border.", W.PX)
    S:DependsOn(S:Dropdown("Border color", BORDER_COLORS, Get(ref, "colorMode"), Set(ref, "colorMode", RLayout)),
        function() return (ref().size or 0) > 0 end)
    S:DependsOn(S:Color("Custom border color", CGet(ref, "color"), CSet(ref, "color", RLayout), true),
        function() return (ref().size or 0) > 0 and ref().colorMode == "custom" end)
    S:Toggle("Hide compass ring", Get(DBRef(), "hideBlizzardArt"), Set(DBRef(), "hideBlizzardArt", RMap),
        "Fades out Blizzard's compass ring and north tag (other addons can still read the rotation).")
end

function B.Behavior(L)
    local ref = DBRef()
    local S = L:Section("Behavior")
    S:Toggle("Rotate minimap", Get(ref, "rotate"), function(v)
        ref().rotate = v
        MM:ApplyRotation(true)
    end, "Blizzard setting. Raid tools may still rotate the map during encounters.")
    S:Toggle("Zoom with the mouse wheel", Get(ref, "wheelZoom"), Set(ref, "wheelZoom", function() if MM.isSetup then MM:SetupZoom() end end),
        "Works on the whole square, corners included.")
    S:Slider("Zoom out after", 0, 60, 1, Get(ref, "autoZoom"), Set(ref, "autoZoom", function() if MM.isSetup then MM:RestartAutoZoom() end end),
        "The map zooms back out after this time. 0 = never.", W.SECS)
    S:Toggle("Hide quest area rings", Get(ref, "hideQuestBlobs"), Set(ref, "hideQuestBlobs", RMap),
        "Hides the outlines of quest and dig site areas.")
    S:Dropdown("Middle click", CLICK_ITEMS, Get(ref, "middleClick"), Set(ref, "middleClick"))
    S:Dropdown("Right click", CLICK_ITEMS, Get(ref, "rightClick"), Set(ref, "rightClick"),
        "Left click always pings the map.")
end

function B.Visibility(L)
    local ref = DBRef()
    local function R() if MM.isSetup then MM:UpdateVisibility() end end
    local S = L:Section("Visibility")
    S:Dropdown("Show minimap", VIS_ITEMS, Get(ref, "visibility"), Set(ref, "visibility", R))
    if GUI:HasFeature("housing") then   -- WoW Forever: no housing
    S:Toggle("Hide inside houses", Get(ref, "hideInHousing"), Set(ref, "hideInHousing", R),
        "Hides the minimap while you are inside a house or on your plot.")
    S:Toggle("Hide housing art (square map)", Get(ref, "hideHousingArt"), Set(ref, "hideHousingArt", function()
        if MM.isSetup then MM:UpdateHousing() end
    end), "Inside houses Blizzard replaces the map with a round illustration. On: a plain dark square instead.")
    end
    S:DependAll(function() return ref().visibility == "mouseover" end,
        S:Slider("Faded opacity", 0, 1, 0.05, Get(ref, "fadeAlpha"), Set(ref, "fadeAlpha", R),
            "0% hides the map completely (map icons cannot be faded partially).", W.PCT),
        S:Slider("Fade in", 0, 2, 0.05, Get(ref, "fadeIn"), Set(ref, "fadeIn", R), nil, "%.2f s"),
        S:Slider("Fade out", 0, 2, 0.05, Get(ref, "fadeOut"), Set(ref, "fadeOut", R), nil, "%.2f s"),
        S:Slider("Fade out delay", 0, 5, 0.1, Get(ref, "fadeDelay"), Set(ref, "fadeDelay", R), nil, W.SEC))
end

function B.Tools(L)
    local S = L:Section("Tools")
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, "primary")
    S:Button(nil, "Reset position", function() GUI:ResetMover(MM.MOVER) end)
end

function B.Arrange(L)
    local S = L:Section("Arrange")
    S:Toggle("Arrange on the map", function() return MM:IsArranging() end, function(v) MM:SetArrange(v) end,
        "Shows a draggable placeholder for every shown button and text. Drop it on the map; it snaps to the nearest corner or edge.")
    S:Skip()
end

local function ElementSection(L, def)
    local ref = DBRef("elements", def.key)
    local function R() if MM.isSetup then MM:PlaceElement(def.key); MM:UpdatePlaceholders() end end
    local S = L:Section(def.label)
    local tip
    if def.key == "queue" then
        tip = "Off: Blizzard places the queue eye again (it is never hidden while you are queued)."
    elseif def.key == "missions" then
        tip = "Midnight: the Omnium Folio (expansion features and powers). Blizzard shows it once the feature is unlocked."
    elseif def.conditional then
        tip = "Only visible while Blizzard shows it (e.g. new mail, a pending order, inside an instance)."
    end
    S:Toggle("Show on the minimap", Get(ref, "show"), Set(ref, "show", R), tip)
    local function shown() return ref().show end
    S:DependAll(shown,
        S:Dropdown("Anchor", PointItems, Get(ref, "point"), Set(ref, "point", R)),
        S:Slider("Offset X", -300, 300, 0.5, Get(ref, "x"), Set(ref, "x", R)),
        S:Slider("Offset Y", -300, 300, 0.5, Get(ref, "y"), Set(ref, "y", R)),
        S:Slider("Scale", 0.5, 2, 0.05, Get(ref, "scale"), Set(ref, "scale", R), nil, W.PCT))
    if def.catchable then
        S:Toggle("Put into the Icon Catcher drawer", Get(ref, "catch"), Set(ref, "catch", function()
            if MM.isSetup then MM:PlaceElement(def.key); MM:ApplyCatches() end
        end), "Shows this Blizzard button inside the Icon Catcher drawer instead of on the map (needs the Icon Catcher). It is never hidden - Blizzard still decides when it is available.")
    end
end

function B.Elements(L)
    L:Text("Blizzard's minimap buttons, placed on the map. Hidden ones are parked away - nothing is destroyed, Blizzard keeps updating them.")
    for _, def in ipairs(MM.ELEMENTS) do
        if GUI:ClientSupports(def) then ElementSection(L, def) end   -- WoW Forever: retail-only buttons hidden
    end
end

function B.TextFont(L)
    local ref = DBRef()
    local function R() if MM.isSetup then MM:RefreshInfo() end end
    local S = L:Section("Text Font")
    S:Dropdown("Font", FontItems, Get(ref, "font"), Set(ref, "font", R), "Used by every minimap text that keeps \"Global font\".")
    S:Dropdown("Font outline", OUTLINE_ITEMS, Get(ref, "fontOutline"), Set(ref, "fontOutline", R))
end

local TEXT_LABELS = { zone = "Zone Text", clock = "Clock", coords = "Coordinates", fps = "Performance (FPS / latency)",
                      difficulty = "Instance Difficulty Text" }

function B.Text(L, key)
    local ref = DBRef("texts", key)
    local function R() if MM.isSetup then MM:LayoutText(key); MM:UpdatePlaceholders() end end
    local S = L:Section(TEXT_LABELS[key] or key)
    local function shown() return ref().show end
    S:Toggle("Show", Get(ref, "show"), Set(ref, "show", R))
    local colors = (key == "zone" and ZONE_COLORS) or (key == "difficulty" and DIFF_COLORS) or TEXT_COLORS
    S:DependAll(shown,
        S:Slider("Font size", 6, 32, 1, Get(ref, "size"), Set(ref, "size", R)),
        S:Dropdown("Color", colors, Get(ref, "colorMode"), Set(ref, "colorMode", R)))
    S:DependsOn(S:Color("Custom color", CGet(ref, "color"), CSet(ref, "color", R)),
        function() return shown() and ref().colorMode == "custom" end)
    S:DependAll(shown,
        S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font", R),
            "Global font = the minimap text font above (which follows the theme font)."),
        S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline", R),
            "Global outline = the minimap text outline above."),
        S:Dropdown("Anchor", PointItems, Get(ref, "point"), Set(ref, "point", R)))
    S:Skip()
    S:DependAll(shown,
        S:Slider("Offset X", -300, 300, 0.5, Get(ref, "x"), Set(ref, "x", R)),
        S:Slider("Offset Y", -300, 300, 0.5, Get(ref, "y"), Set(ref, "y", R)))
    if key == "zone" then
        S:DependsOn(S:Toggle("All caps", Get(ref, "allCaps"), Set(ref, "allCaps", R)), shown)
        S:Skip()
        local pvp = DBRef("texts", "zone", "pvp")
        local tip = "Used with the color \"PvP zone colors\"."
        S:DependAll(function() return shown() and ref().colorMode == "pvp" end,
            S:Color("Sanctuary", CGet(pvp, "sanctuary"), CSet(pvp, "sanctuary", R), nil, tip),
            S:Color("Friendly", CGet(pvp, "friendly"), CSet(pvp, "friendly", R), nil, tip),
            S:Color("Contested", CGet(pvp, "contested"), CSet(pvp, "contested", R), nil, tip),
            S:Color("Hostile", CGet(pvp, "hostile"), CSet(pvp, "hostile", R), nil, tip),
            S:Color("Arena", CGet(pvp, "arena"), CSet(pvp, "arena", R), nil, tip))
    elseif key == "clock" then
        S:DependAll(shown,
            S:Dropdown("Time", CLOCK_SOURCE, Get(ref, "source"), Set(ref, "source", R)),
            S:Dropdown("Format", CLOCK_FORMAT, Get(ref, "format"), Set(ref, "format", R),
                "Game setting: follows Blizzard's 24-hour clock option (Clock / stopwatch menu, CVar "
                .. "timeMgrUseMilitaryTime)."))
        S:DependsOn(S:Toggle("AM / PM suffix", Get(ref, "ampm"), Set(ref, "ampm", R), "12 hour format only."),
            function() return shown() and ref().format ~= "24h" end)
        L:Text(GUI:HasFeature("vault")
            and "Clock: left-click opens the calendar, right-click the clock / stopwatch, Shift-click the Great Vault. The tooltip shows realm time, resets, saved instances and Great Vault progress."
            or "Clock: left-click opens the calendar, right-click the clock / stopwatch. The tooltip shows realm time, resets and saved instances.")
    elseif key == "coords" then
        S:DependsOn(S:Slider("Coordinate decimals", 0, 2, 1, Get(ref, "precision"), Set(ref, "precision", R),
            "Decimal places of the coordinates (0: 45 / 62, 1: 45.3 / 62.1, 2: 45.27 / 62.08)."), shown)
    elseif key == "fps" then
        S:DependAll(shown,
            S:Toggle("Frame rate", Get(ref, "showFPS"), Set(ref, "showFPS", R)),
            S:Toggle("Latency", Get(ref, "showLatency"), Set(ref, "showLatency", R)),
            S:Toggle("Color by value", Get(ref, "colorize"), Set(ref, "colorize", R), "Green / yellow / red."))
    elseif key == "difficulty" then
        L:Text("Short text like \"25H\", \"M+12\" or \"D8\" instead of (or next to) Blizzard's difficulty flag. Turn the flag off on the Buttons tab if you only want the text.")
    end
end

local function AllTexts(L)
    for _, t in ipairs(MM.TEXTS) do B.Text(L, t.key) end
end

-------------------------------------------------------------------------------
-- Icon Catcher
-------------------------------------------------------------------------------
function B.Drawer(L)
    local ref = DBRef("catcher")
    local S = L:Section("Icon Catcher")
    local function on() return ref().enabled end
    local function bar() return on() and ref().style == "BAR" end
    local function button() return on() and ref().style ~= "BAR" end
    S:Toggle("Enable Icon Catcher", Get(ref, "enabled"), Set(ref, "enabled", RCatcher),
        "Collects addon minimap buttons into a drawer. Off: every button goes back to the minimap.")
    S:DependsOn(S:Dropdown("Style", STYLE_ITEMS, Get(ref, "style"), Set(ref, "style", RDrawer),
        "How the drawer toggle looks: a button with an icon or a thin bar."), on)

    S = L:Section("Toggle Button")
    S:DependAll(button,
        S:Slider("Button size", 12, 64, 1, Get(ref, "buttonSize"), Set(ref, "buttonSize", RDrawer), nil, W.PX),
        S:Dropdown("Icon", ICON_ITEMS, Get(ref, "icon"), Set(ref, "icon", RDrawer)),
        S:Dropdown("Icon color", ICON_COLORS, Get(ref, "iconColorMode"), Set(ref, "iconColorMode", RDrawer)))
    S:DependsOn(S:Color("Custom icon color", CGet(ref, "iconColor"), CSet(ref, "iconColor", RDrawer)),
        function() return button() and ref().iconColorMode == "custom" end)
    S:DependsOn(S:Toggle("Background", Get(ref, "showBackground"), Set(ref, "showBackground", RDrawer)), button)
    S = L:Section("Toggle Bar")
    S:DependAll(bar,
        S:Slider("Bar length", 10, 400, 1, Get(ref, "barLength"), Set(ref, "barLength", RDrawer),
            "Long side of the toggle bar.", W.PX),
        S:Slider("Bar thickness", 2, 40, 1, Get(ref, "barThickness"), Set(ref, "barThickness", RDrawer),
            "Short side of the toggle bar.", W.PX),
        S:Toggle("Vertical bar", Get(ref, "barVertical"), Set(ref, "barVertical", RDrawer),
            "On: the bar stands upright. Off: it lies horizontally."),
        S:Dropdown("Bar color", BAR_COLORS, Get(ref, "barColorMode"), Set(ref, "barColorMode", RDrawer)))
    S:DependsOn(S:Color("Custom bar color", CGet(ref, "barColor"), CSet(ref, "barColor", RDrawer)),
        function() return bar() and ref().barColorMode == "custom" end)

    S = L:Section("Behavior")
    S:DependAll(on,
        S:Dropdown("Open on", OPEN_ITEMS, Get(ref, "openOn"), Set(ref, "openOn", RDrawer)),
        S:Slider("Close after", 0, 5, 0.1, Get(ref, "closeDelay"), Set(ref, "closeDelay"),
            "Closes once the mouse has been away this long. 0 = only on click (or a click elsewhere).", W.SEC),
        S:Toggle("Fade out while unused", Get(ref, "fade"), Set(ref, "fade", RDrawer)))
    S:DependAll(function() return on() and ref().fade end,
        S:Slider("Fade after", 1, 60, 1, Get(ref, "fadeDelay"), Set(ref, "fadeDelay"), nil, W.SECS),
        S:Slider("Faded opacity", 0, 1, 0.05, Get(ref, "fadeAlpha"), Set(ref, "fadeAlpha"), nil, W.PCT))

    S = L:Section("Flyout")
    S:DependAll(on,
        S:Slider("Buttons per row", 1, 12, 1, Get(ref, "perRow"), Set(ref, "perRow", RDrawer)),
        S:Slider("Button size", 14, 48, 1, Get(ref, "iconSize"), Set(ref, "iconSize", RDrawer), nil, W.PX),
        S:Slider("Spacing", 0, 12, 1, Get(ref, "spacing"), Set(ref, "spacing", RDrawer), nil, W.PX),
        S:Slider("Padding", 0, 12, 1, Get(ref, "padding"), Set(ref, "padding", RDrawer), nil, W.PX),
        S:Dropdown("Open towards", GROW_ITEMS, Get(ref, "grow"), Set(ref, "grow", RDrawer)),
        S:Toggle("List with names", Get(ref, "showNames"), Set(ref, "showNames", RDrawer), "One column, addon name next to every button."),
        S:Toggle("Square skin", Get(ref, "skin"), Set(ref, "skin", RDrawer),
            "Removes the round ring and background of the buttons and gives them a flat square frame."),
        S:Toggle("Masque", Get(ref, "masque"), Set(ref, "masque", RDrawer), "Skins the buttons with Masque (group \"GravityUI - Icon Catcher\") when Masque is installed."))
end

-- Detected buttons: catch / pin per button (dynamic list in a fixed-height box)
local ROW_H = 26
local function ButtonList(parent, width)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 300)
    GUI:Style(f, "panel")
    local head = CreateFrame("Frame", nil, f)
    head:SetPoint("TOPLEFT", 1, -1)
    head:SetPoint("TOPRIGHT", -1, -1)
    head:SetHeight(22)
    local h1 = W:Text(head, 11, "textDim")
    h1:SetPoint("LEFT", 10, 0)
    h1:SetText("Button")
    local h3 = W:Text(head, 11, "textDim")
    h3:SetPoint("RIGHT", -14, 0)
    h3:SetText("Pin")
    local h2 = W:Text(head, 11, "textDim")
    h2:SetPoint("RIGHT", -66, 0)
    h2:SetText("Catch")
    local sf, child = W:ScrollArea(f)
    sf:SetPoint("TOPLEFT", 1, -24)
    sf:SetPoint("BOTTOMRIGHT", -1, 1)
    child:SetWidth(width - 2)
    local rows = {}
    local entries = {}

    local function Row(i)
        local r = rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, child)
        r:SetHeight(ROW_H)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        r:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
        if i % 2 == 0 then
            local z = W:Tex(r, "BACKGROUND")
            z:SetAllPoints()
            z:SetVertexColor(1, 1, 1, 0.03)
        end
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18)
        r.icon:SetPoint("LEFT", 8, 0)
        r.name = W:Text(r, 12)
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.info = W:Text(r, 10, "textDim")
        r.info:SetPoint("LEFT", r.name, "RIGHT", 8, 0)
        r.catch = W:Toggle(r, nil, function()
            local e = r.entry
            if not e then return false end
            if e.source == "blizzard" then return MM.db.elements[e.element].catch and true or false end
            return not e.ignored
        end, function(v)
            local e = r.entry
            if e and e.source == "blizzard" then
                MM.db.elements[e.element].catch = v and true or false
                MM:PlaceElement(e.element)
                MM:ApplyCatches()
            elseif e then
                MM:SetCatcherIgnored(e.id, not v)
            end
            GUI:NotifySettingsChanged()
        end)
        r.catch:SetPoint("RIGHT", -56, 0)
        r.pin = W:Toggle(r, nil, function() return r.entry and MM.db.catcher.pinned[r.entry.id] and true or false end, function(v)
            if r.entry then
                MM.db.catcher.pinned[r.entry.id] = v and true or nil
                MM:QueueLayout()
            end
            GUI:NotifySettingsChanged()
        end)
        r.pin:SetPoint("RIGHT", -8, 0)
        rows[i] = r
        return r
    end

    function f:Refresh()
        entries = MM.isSetup and MM:CatcherEntries() or {}
        for i, e in ipairs(entries) do
            local r = Row(i)
            r.entry = e
            local icon = e.frame and (rawget(e.frame, "icon") or rawget(e.frame, "Icon"))
            local tex = type(icon) == "table" and icon.GetTexture and icon:GetTexture()
            r.icon:SetTexture(tex or [[Interface\Icons\INV_Misc_QuestionMark]])
            r.name:SetText(e.label)
            local state = e.ignored and "stays on the minimap" or (e.hidden and "hidden by its addon" or "")
            local src = MM.CATCHER_SOURCE_TEXT[e.source] or e.source
            r.info:SetText(state ~= "" and (src .. "  ·  " .. state) or src)
            r.catch:Refresh()
            r.pin:Refresh()
            r:Show()
        end
        for i = #entries + 1, #rows do rows[i]:Hide() end
        child:SetHeight(math.max(#entries * ROW_H, 1))
        if sf.UpdateBar then sf:UpdateBar() end
    end
    f.layoutHeight = 300
    f:Refresh()
    return f
end

function B.ButtonList(L)
    local S = L:Section("Detected Buttons")
    S:Button(nil, "Rescan now", function()
        if MM.isSetup then
            MM:ScanButtons()
            MM:ApplyCatches()
        end
        GUI:NotifySettingsChanged()
    end, "primary", "Looks for new addon buttons right away (this also happens automatically).")
    S:Button(nil, "Open the drawer", function() if MM.isSetup then MM:OpenDrawer() end end)
    if not MM.isSetup then L:Text("The list fills once the module is running.") end
    L:Text("Catch off = the button stays on the minimap. Pin = always visible next to the toggle instead of inside the drawer.")
    L:Add(ButtonList(L.parent, L.width))
end

function B.Detection(L)
    local ref = DBRef("catcher")
    local S = L:Section("Detection")
    S:DependAll(Get(ref, "enabled"),
        S:Toggle("Catch other minimap buttons", Get(ref, "scanChildren"), Set(ref, "scanChildren", RCatcher),
            "Besides LibDBIcon buttons, also buttons that addons put on the minimap themselves."),
        S:Toggle("Show buttons their addon hid", Get(ref, "showHidden"), Set(ref, "showHidden", RDrawer),
            "LibDBIcon buttons you hid in their addon are shown in the open drawer too."),
        S:Toggle("Addon Compartment entries", Get(ref, "compartment"), Set(ref, "compartment", RCatcher),
            "Adds a button for every Addon Compartment entry of an addon without a minimap button."),
        S:Toggle("GravityUI button in drawer", Get(ref, "ownButton"), Set(ref, "ownButton", RCatcher),
            "A GravityUI button inside the Icon Catcher drawer. Left-click: options, right-click: Edit Mode."),
        S:Edit("Include frames", Get(ref, "include"), Set(ref, "include", RCatcher), true,
            "Global frame names of buttons the automatic detection misses, comma separated (e.g. \"BtWQuestsMinimapButton, WIM3MinimapButton\"). Case does not matter; frames created later are picked up too."))
end

-------------------------------------------------------------------------------
-- Tabs
-------------------------------------------------------------------------------
local function Tab(...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L, nil, content, width) end
        return L
    end
end

local function TextTab(key)
    return function(content, width)
        local L = W:Layout(content, width)
        B.Text(L, key)
        return L
    end
end

-- Edit Mode panel tabs (registered when the movers are created)
function MM:EditTabs(kind)
    if kind == "catcher" then
        return {
            { key = "drawer",  label = "Drawer",  build = Tab(B.Drawer) },
            { key = "buttons", label = "Buttons", build = Tab(B.ButtonList, B.Detection) },
        }
    end
    return {
        { key = "map",      label = "Map",     build = Tab(B.Map, B.Border, B.Behavior, B.Visibility) },
        { key = "elements", label = "Buttons", build = Tab(B.Arrange, B.Elements) },
        { key = "texts",    label = "Texts",   build = Tab(B.Arrange, B.TextFont, AllTexts) },
    }
end

GUI.Options:RegisterPage({
    key = "minimap", label = "Minimap", order = 25, group = "Modules",
    module = "Minimap",
    desc = "Square or round minimap, Blizzard minimap buttons, info texts and the Icon Catcher for addon buttons.",
    keywords = "minimap map zoom clock coordinates zone calendar mail tracking difficulty queue eye expansion compartment icon catcher addon buttons libdbicon drawer fps latency housing",
    tabs = {
        { key = "general", label = "General", build = Tab(B.Tools, B.Map, B.Border, B.Behavior, B.Visibility) },
        { key = "buttons", label = "Buttons", build = Tab(B.Arrange, B.Elements) },
        { key = "texts", label = "Info & Texts", subtabs = {
            { key = "font",       label = "Font",        build = Tab(B.Arrange, B.TextFont) },
            { key = "zone",       label = "Zone",        build = TextTab("zone") },
            { key = "clock",      label = "Clock",       build = TextTab("clock") },
            { key = "coords",     label = "Coordinates", build = TextTab("coords") },
            { key = "fps",        label = "Performance", build = TextTab("fps") },
            { key = "difficulty", label = "Difficulty",  build = TextTab("difficulty") },
        } },
        { key = "catcher", label = "Icon Catcher", subtabs = {
            { key = "drawer",    label = "Drawer",           build = Tab(B.Drawer) },
            { key = "buttons",   label = "Detected Buttons", build = Tab(B.ButtonList) },
            { key = "detection", label = "Detection",        build = Tab(B.Detection) },
        } },
    },
})

-- Edit Mode "Elements" list: the Icon Catcher can be switched on / off there
-- (also while it is off)
if GUI.RegisterOptionalMover then
    local catcher = DBRef("catcher")
    GUI:RegisterOptionalMover({
        key = MM.CATCHER_MOVER, label = "Icon Catcher", category = "Minimap",
        desc = "Collects addon minimap buttons into a drawer. Off: every button goes back to the minimap.",
        page = "minimap", tab = "catcher",
        isEnabled = function() return MM.db and catcher().enabled and true or false end,
        setEnabled = function(on)
            catcher().enabled = on and true or false
            RCatcher()
        end,
        isAvailable = function()
            if not MM:IsEnabled() then return false, "Module Minimap is off" end
            return true
        end,
    })
end
