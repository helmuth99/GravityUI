-------------------------------------------------------------------------------
-- GravityUI - Damage Meter options
-- Tabs: General (Behavior | Visibility) | Windows | Look (Window | Header) |
--       Bars (Bars | Text) | Breakdown | Combat Timer | Spell History (Icons | Bars)
-- Edit Mode: every meter window, the combat timer and both spell history
-- displays get tabs built from the same section builders.
-- Getters resolve the profile lazily (cached pages survive profile switches).
-------------------------------------------------------------------------------
local _, GUI = ...
local DM = GUI:GetModule("DamageMeter")
if not DM then return end

local W = GUI.Widgets
local T = GUI.Theme

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local NUMBER_FORMAT = Items({ { "paren", "Amount (per second)" }, { "pipe", "Amount | per second" }, { "total", "Amount only" }, { "persec", "Per second only" } })
local PRECISION = Items({ { "smart", "1.23M / 4.5K" }, { "low", "1.2M / 4.5K" }, { "none", "1M / 5K" } })
local NAME_FORMAT = Items({ { "short", "Name (no realm)" }, { "full", "Name-Realm" }, { "trim", "Short (12 characters)" } })
local VISIBILITY = Items({ { "always", "Always" }, { "combat", "In combat" }, { "ooc", "Out of combat" }, { "group", "In a group" },
                           { "party", "In a party (not raid)" }, { "raid", "In a raid" }, { "solo", "Solo" }, { "instance", "In instances" },
                           { "mouseover", "On mouseover" }, { "never", "Never" } })
local HAS_DATA = Items({ { "ignore", "Ignore" }, { "only", "Only with data" }, { "hide", "Hide with data" } })
local LOOKS = Items({ { "gravity", "GravityUI" }, { "blizzard", "Blizzard style" }, { "classic", "Classic tooltip" } })
local OUTLINE_ITEMS = Items({ { "global", "Theme outline" }, { "", "None" }, { "OUTLINE", "Outline" }, { "THICKOUTLINE", "Thick outline" } })
local COLOR_MODE = Items({ { "custom", "Custom color" }, { "class", "Class color" }, { "accent", "Accent color" } })
local GRADIENT_DIR = Items({ { "HORIZONTAL", "Horizontal" }, { "VERTICAL", "Vertical" } })
local ICON_STYLE = Items(GUI.isForever and { { "class", "Class" }, { "none", "None" } }   -- WoW Forever: class icons only
    or { { "spec", "Specialization" }, { "class", "Class" }, { "none", "None" } })
local RIGHT_MODE = Items({ { "custom", "Custom color" }, { "class", "Class color" }, { "gradient", "Value gradient (green to red)" } })
local ANCHORS = Items({ { "row", "Above the hovered row" }, { "left", "Left of the window" }, { "right", "Right of the window" }, { "center", "Screen center" } })
local SESSIONS = Items({ { DM.SESSION_CURRENT, "Current fight" }, { DM.SESSION_OVERALL, "Overall" } })
local ALIGN = Items({ { "LEFT", "Left" }, { "CENTER", "Center" }, { "RIGHT", "Right" } })
local STRATA = Items({ { "BACKGROUND", "Background" }, { "LOW", "Low" }, { "MEDIUM", "Medium" }, { "HIGH", "High" }, { "DIALOG", "Dialog" } })
local TIMER_ANCHOR = Items({ { "free", "Free (Edit Mode)" }, { "topleft", "Above the windows, left" }, { "topright", "Above the windows, right" },
                             { "bottomleft", "Below the windows, left" }, { "bottomright", "Below the windows, right" } })
local GROW = Items({ { "LEFT", "Left" }, { "RIGHT", "Right" }, { "UP", "Up" }, { "DOWN", "Down" } })
local ANIM = Items({ { "none", "None" }, { "slide", "Slide in" }, { "fly", "Fly in" } })
local SH_COLOR = Items({ { "custom", "Custom color" }, { "class", "Class color" }, { "accent", "Accent color" } })
local ICON_COLOR = Items({ { "accent", "Accent color" }, { "white", "White" }, { "custom", "Custom color" } })
local CLICK_ACTION = Items({ { "window", "Open breakdown window" }, { "drill", "Drill down in the meter" } })
local HOME_COLORS = Items({ { "category", "Category colors" }, { "accent", "Accent color" }, { "white", "White" } })

local function TypeItems(withOff)
    local out = {}
    if withOff then out[1] = { value = -1, text = "Off" } end
    for _, t in ipairs(DM.TYPE_ORDER) do out[#out + 1] = { value = t, text = DM:TypeLabel(t) } end
    return out
end

local function FontItems()
    local out = { { value = "", text = "Theme font" } }
    for _, it in ipairs(W:MediaItems("font")) do out[#out + 1] = it end
    return out
end

local function StatusbarItems(extra)
    local out = { { value = "", text = "Theme statusbar" } }
    if extra then table.insert(out, 1, extra) end
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

local function BgTextureItems()
    local out = { { value = "none", text = "Solid color" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local function DBRef(...)
    local path = { ... }
    return function()
        local t = DM:DB()
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end
local function WinRef(i) return function() return DM:WinDB(type(i) == "function" and i() or i) end end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k, after) return function(v) ref()[k] = v; if after then after(v) end end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k, after) return function(r, g, b, a) ref()[k] = { r, g, b, a }; if after then after() end end end

local function R() DM:Restyle() end
local function V() DM:UpdateVisibility() end
local function RF() DM:RefreshAll() end
local function RT() DM:RefreshTimerFrame() end
local function RS() DM:RefreshSpellHistory() end

local function Confirm(text, fn)
    StaticPopup_Show("GRAVITYUIV2_CONFIRM", text, nil, { fn = fn })
end

local function Win(i)
    local idx = type(i) == "function" and i() or i
    local w = DM.windows[idx]
    return (w and w.active) and w or nil
end

-- options page open -> windows shown (forced visibility)
local hooked
local function HookOptions()
    if hooked then return end
    local O = GUI.Options
    if O and O.frame then
        hooked = true
        O.frame:HookScript("OnHide", function() if DM.enabled then DM:UpdateVisibility() end end)
    end
end

local function Tab(...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        if not DM:IsEnabled() then
            L:Text("|cffff5555The Damage Meter module is disabled.|r Use the power button next to \"Damage Meter\" in the sidebar.")
        end
        for _, fn in ipairs(parts) do fn(L) end
        local base = L.Refresh
        function L:Refresh()
            base(self)
            HookOptions()
            if DM.enabled then DM:UpdateVisibility() end
        end
        return L
    end
end

-- page rebuilt from scratch when its structure changes (window list)
local function DynamicTab(build)
    return function(content, width)
        local D = {}
        function D:Rebuild()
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
            if self.count ~= DM:NumWindows() then self:Rebuild() end
            if self.L then self.L:Refresh() end
            HookOptions()
            if DM.enabled then DM:UpdateVisibility() end
        end
        D:Rebuild()
        return D
    end
end

-- text section: font / outline / size / color / offsets
local function TextSection(L, title, ref, after, extra)
    local S = L:Section(title)
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font", after),
        "\"Global font\" uses the damage meter font (Look > Window).")
    S:Dropdown("Outline", OUTLINE_ITEMS, Get(ref, "outline"), Set(ref, "outline", after),
        "\"Theme outline\" follows the damage meter outline (Look > Window).")
    S:Slider("Font size", 7, 24, 1, Get(ref, "size"), Set(ref, "size", after))
    if extra then extra(S) end
    S:Color("Color", CGet(ref, "color"), CSet(ref, "color", after))
    S:Slider("Offset X", -20, 20, 1, Get(ref, "x"), Set(ref, "x", after))
    S:Slider("Offset Y", -20, 20, 1, Get(ref, "y"), Set(ref, "y", after))
    return S
end

-------------------------------------------------------------------------------
-- Sections
-------------------------------------------------------------------------------
local B = {}

function B.Tools(L)
    local S = L:Section("Tools")
    S:Button(nil, "Test bars", function() DM:SetPreview(not DM.preview) end, "primary",
        "Sample rows in every window until combat starts or you click again.")
    S:Button(nil, "Reset all data", function() DM:ResetData() end, "danger", "Clears every combat segment (Blizzard data).")
    S:Button(nil, "Edit Mode", function() GUI:ToggleUnlocked() end, nil, "Move and resize the meter windows.")
    S:Button(nil, "Reset damage meter settings", function()
        Confirm("Reset every damage meter setting of this profile (windows included)?", function() GUI:ResetSection(DM.key) end)
    end, "danger")
end

function B.Data(L)
    local db = DBRef()
    local S = L:Section("Data")
    S:Slider("Refresh rate in combat (seconds)", 0.2, 2, 0.05, Get(db, "refreshRate"), function(v)
        local d = DM:DB()
        if not d.unsafeRefresh then v = math.max(0.5, v) end
        d.refreshRate = v
        DM:RestartTicker()
    end, "Each update reads a full session per window. Below 0.5 s needs the unsafe option.", "%.2f")
    S:Toggle("Allow rates below 0.5 s", Get(db, "unsafeRefresh"), Set(db, "unsafeRefresh", function(v)
        local d = DM:DB()
        if not v and d.refreshRate < 0.5 then d.refreshRate = 0.5 end
        DM:RestartTicker()
    end), "Costs more performance in big groups.")
    if GUI:HasFeature("mplus") then   -- WoW Forever: no Mythic+
        S:Toggle("Reset data when a Mythic+ key starts", Get(db, "autoResetMythic"), Set(db, "autoResetMythic"),
            "Overall then covers exactly the key.")
    end
    S:Toggle("Hide Blizzard's damage meter", Get(db, "hideBlizzard"), Set(db, "hideBlizzard", function() DM:ApplyBlizzardMeter() end),
        "Turns Blizzard's own meter window off (its data keeps working). Turning this off restores your previous setting.")

    S = L:Section("Numbers & Names")
    S:Dropdown("Number format", NUMBER_FORMAT, Get(db, "numberFormat"), Set(db, "numberFormat", RF),
        "Interrupts and dispels always show a count, deaths the time of death.")
    S:Dropdown("Precision", PRECISION, Get(db, "precision"), Set(db, "precision", function() DM:ClearFormatCache(); RF() end))
    S:Toggle("English units (K / M / B)", Get(db, "forceEnglish"), Set(db, "forceEnglish", function() DM:ClearFormatCache(); RF() end),
        "Only matters in Chinese and Korean clients.")
    S:Dropdown("Names", NAME_FORMAT, Get(db, "nameFormat"), Set(db, "nameFormat", RF),
        "Names of other players are secret in combat and always shown in full.")

    S = L:Section("Your Row")
    S:Toggle("Always show your own row", Get(db, "pinSelf"), Set(db, "pinSelf", RF),
        "Pins your bar to the top or bottom while it is scrolled out of view.")
    S:Toggle("Mark your own bar", Get(db, "playerMarker"), Set(db, "playerMarker", RF))
    S:Toggle("Hide the reset button", Get(db, "hideReset"), Set(db, "hideReset", R))
end

function B.Visibility(L)
    local db = DBRef()
    local S = L:Section("Show the Windows")
    S:Dropdown("Show", VISIBILITY, Get(db, "visibility"), Set(db, "visibility", V))
    S:Dropdown("Data", HAS_DATA, Get(db, "visData"), Set(db, "visData", function() V(); RF() end),
        "Show a window only while its view has data - or hide it then.")
    S:Toggle("Hide while mounted", Get(db, "visHideMounted"), Set(db, "visHideMounted", V))
    S:Toggle("Hide while resting", Get(db, "visHideResting"), Set(db, "visHideResting", V))
    L:Text("Per window rules (dungeons, raids, delves, PvP, outside instances) are on the Windows tab and in each window's gear menu. "
        .. "Edit Mode, this options page and the test bars always show every window.")

    S = L:Section("Key Bindings")
    S:Toggle("Show / hide key also hides the combat timer", Get(db, "toggleTimer"), Set(db, "toggleTimer", V))
    S:Toggle("Show / hide key also hides the spell history", Get(db, "toggleSpellHistory"), Set(db, "toggleSpellHistory", V))
    L:Text("Set the keys in the game menu: Key Bindings > AddOns > GravityUI - Damage Meter (\"Show / hide damage meter\", \"Reset damage meter data\").")
end

-- settings of one window (options "Windows" tab + Edit Mode)
function B.Window(L, idx)
    local ref = WinRef(idx)
    local S = L:Section("Window")
    S:Dropdown("Meter", TypeItems(false), Get(ref, "meter"), function(v)
        local w = Win(idx)
        if w then w:SetMeter(v) else ref().meter = v end
    end)
    S:Dropdown("Segment", SESSIONS, Get(ref, "session"), function(v)
        local w = Win(idx)
        if w then w:SetSegment(v) else ref().session = v end
    end, "Past fights are picked with the clock button in the window header.")
    S:Slider("Width", DM.MIN_W, 900, 1, Get(ref, "width"), function(v)
        local w = Win(idx)
        if w then w:SetSize(v, nil) else ref().width = v end
    end)
    S:Slider("Height", DM.MIN_H, 900, 1, Get(ref, "height"), function(v)
        local w = Win(idx)
        if w then w:SetSize(nil, v) else ref().height = v end
    end)
    S:Toggle("Locked", Get(ref, "locked"), function(v)
        local w = Win(idx)
        if w then w:SetLocked(v) else ref().locked = v end
    end, "No dragging, resizing or closing.")
    S:Toggle("Snap to other windows", Get(ref, "snap"), Set(ref, "snap"))
    S:Toggle("Hide the fight timer", Get(ref, "hideTimer"), Set(ref, "hideTimer", function()
        local w = Win(idx)
        if w then w.lastTimer = nil; w:UpdateTimer() end
    end))

    S = L:Section("Behavior")
    S:Toggle("Back to Current on combat start", Get(ref, "autoCurrent"), Set(ref, "autoCurrent"),
        "A window showing a past fight switches back when combat starts.")
    local mplus = GUI:HasFeature("mplus")   -- WoW Forever: no Mythic+
    if mplus then S:Toggle("Mythic+: Current at start, Overall at end", Get(ref, "autoSwapMythic"), Set(ref, "autoSwapMythic")) end
    S:Toggle("Sync segment selection", Get(ref, "syncSegments"), Set(ref, "syncSegments"),
        "Picking a segment switches every window with this option.")
    if mplus then
        S:Dropdown("Meter at Mythic+ start", TypeItems(true), function() return tonumber(ref().mythicStartType) or -1 end,
            Set(ref, "mythicStartType"))
    end

    S = L:Section("Hide This Window")
    S:Toggle("In dungeons", Get(ref, "hideInDungeon"), Set(ref, "hideInDungeon", V))
    S:Toggle("In raids", Get(ref, "hideInRaid"), Set(ref, "hideInRaid", V))
    if GUI:HasFeature("delves") then S:Toggle("In delves", Get(ref, "hideInDelve"), Set(ref, "hideInDelve", V)) end   -- WoW Forever: no delves
    S:Toggle("In PvP", Get(ref, "hideInPvP"), Set(ref, "hideInPvP", V))
    S:Toggle("Outside instances", Get(ref, "hideOutside"), Set(ref, "hideOutside", V))
end

local selected = 1
local function BuildWindows(L, D)
    D.count = DM:NumWindows()
    if selected > D.count then selected = D.count end
    local S = L:Section("Windows")
    local list = {}
    for i = 1, D.count do list[i] = { value = i, text = ("Window %d - %s"):format(i, DM:TypeLabel(DM:WinDB(i).meter)) } end
    S:Dropdown("Edit window", list, function() return selected end, function(v) selected = v; D:Rebuild() end)
    S:Button(nil, "Add window", function()
        local i = DM:AddWindow()
        if i then selected = i end
        D:Rebuild()
    end, "primary", ("Up to %d windows. Stack them by dragging one next to another (they snap)."):format(DM.MAX_WINDOWS))
    if selected > 1 then
        S:Button(nil, "Remove this window", function()
            Confirm(("Remove damage meter window %d?"):format(selected), function()
                DM:WinDB(selected).locked = false
                DM:RemoveWindow(selected)
                selected = math.max(1, selected - 1)
                D:Rebuild()
            end)
        end, "danger")
    end
    B.Window(L, function() return selected end)
end

function B.LookWindow(L)
    local db, bg, bd = DBRef(), DBRef("bg"), DBRef("border")
    local S = L:Section("Style")
    S:Dropdown("Look", LOOKS, Get(db, "look"), Set(db, "look", R),
        "Blizzard style uses the art of Blizzard's own meter; Classic a tooltip background with a grey border.")
    S:Dropdown("Font", FontItems, Get(db, "font"), Set(db, "font", R), "Used by every damage meter text unless a text picks its own font.")
    S:Dropdown("Outline", OUTLINE_ITEMS, Get(db, "outline"), Set(db, "outline", R))

    S = L:Section("Background")
    S:Color("Background color", CGet(bg, "color"), CSet(bg, "color", R))
    S:Slider("Background opacity", 0, 1, 0.01, Get(bg, "alpha"), Set(bg, "alpha", R))
    S:Dropdown("Background texture", BgTextureItems, Get(bg, "texture"), Set(bg, "texture", R))

    S = L:Section("Window Border")
    S:Slider("Border size (pixels)", 0, 6, 1, Get(bd, "size"), Set(bd, "size", R))
    S:Dropdown("Border color", COLOR_MODE, Get(bd, "colorMode"), Set(bd, "colorMode", R))
    S:Color("Custom border color", CGet(bd, "color"), CSet(bd, "color", R), true, "The opacity is used by every color mode.")
    S:Toggle("Include the header", Get(bd, "includeHeader"), Set(bd, "includeHeader", R))
    S:Toggle("Gradient", Get(bd, "gradient"), Set(bd, "gradient", R))
    S:Dropdown("Gradient end color", COLOR_MODE, Get(bd, "gradientEnd"), Set(bd, "gradientEnd", R))
    S:Color("Custom end color", CGet(bd, "gradientColor"), CSet(bd, "gradientColor", R))
    S:Dropdown("Gradient direction", GRADIENT_DIR, Get(bd, "gradientDir"), Set(bd, "gradientDir", R))
end

function B.LookHeader(L)
    local h = DBRef("header")
    local S = L:Section("Header")
    S:Slider("Header height", 14, 40, 1, Get(h, "height"), Set(h, "height", R))
    S:Color("Header color", CGet(h, "color"), CSet(h, "color", R))
    S:Slider("Header opacity", 0, 1, 0.01, Get(h, "alpha"), Set(h, "alpha", R))
    S:Slider("Bottom line (pixels)", 0, 4, 1, Get(h, "lineSize"), Set(h, "lineSize", R))
    S:Color("Bottom line color", CGet(h, "lineColor"), CSet(h, "lineColor", R), true)

    S = L:Section("Header Buttons")
    S:Slider("Button size", 14, 32, 1, Get(h, "buttonSize"), Set(h, "buttonSize", R), "Never taller than the header + 6 pixels.")
    S:Slider("Button spacing", -4, 12, 1, Get(h, "buttonSpacing"), Set(h, "buttonSpacing", R), "Gap between the header buttons in pixels.")
    S:Toggle("Show only on mouseover", Get(h, "mouseoverIcons"), Set(h, "mouseoverIcons", R),
        "The title uses the full width while the buttons are hidden.")
    S:Dropdown("Icon color", ICON_COLOR, Get(h, "iconColorMode"), Set(h, "iconColorMode", R))
    S:Color("Custom icon color", CGet(h, "iconColor"), CSet(h, "iconColor", R))
    S:Slider("Icon opacity", 0.2, 1, 0.05, Get(h, "iconAlpha"), Set(h, "iconAlpha", R), "Hovered buttons are always fully visible.")

    TextSection(L, "Title & Timer", DBRef("header", "title"), R, function(S2)
        S2:Toggle("Accent colored title", Get(DBRef("header", "title"), "accent"), Set(DBRef("header", "title"), "accent", R))
    end)
end

function B.Home(L)
    local hm, cols = DBRef("home"), DBRef("home", "colors")
    local function RH() for _, w in pairs(DM.windows) do if w.active and w.RefreshHome then w:RefreshHome() end end end
    local S = L:Section("Home Screen")
    S:Toggle("Show your values", Get(hm, "values"), Set(hm, "values", RH),
        "Your current amount next to each meter type (deaths: number of deaths, enemy damage taken: the top enemy).")
    S:Dropdown("Icon colors", HOME_COLORS, Get(hm, "iconColors"), Set(hm, "iconColors", RH))
    S = L:Section("Category Colors")
    for _, t in ipairs(DM.TYPE_ORDER) do
        local key = DM.TYPE_INFO[t].key
        S:Color(DM:TypeLabel(t), CGet(cols, key), CSet(cols, key, RH))
    end
    L:Text("Right click a window (or use the meter button in its header) to open the home screen. \"Customize\" at the bottom of the list "
        .. "chooses which meter types are listed and their order.")
end

function B.Bars(L)
    local b, tr, br, ib = DBRef("bars"), DBRef("bars", "track"), DBRef("bars", "border"), DBRef("bars", "iconBorder")
    local S = L:Section("Bars")
    S:Dropdown("Bar texture", function() return StatusbarItems() end, Get(b, "texture"), Set(b, "texture", R))
    S:Slider("Bar height", 8, 40, 1, Get(b, "height"), Set(b, "height", R))
    S:Slider("Spacing", -1, 10, 1, Get(b, "spacing"), Set(b, "spacing", R))
    S:Slider("Bar opacity", 0.05, 1, 0.05, Get(b, "alpha"), Set(b, "alpha", R))
    S:Toggle("Class colored bars", Get(b, "classColor"), Set(b, "classColor", RF), "Enemies without a class are red, other units grey.")
    S:Toggle("Accent color otherwise", Get(b, "useAccent"), Set(b, "useAccent", RF))
    S:Color("Custom bar color", CGet(b, "color"), CSet(b, "color", RF))

    S = L:Section("Icons")
    S:Dropdown("Icon", ICON_STYLE, Get(b, "iconStyle"), Set(b, "iconStyle", R),
        "Specialization icons fall back to class icons when the specialization is unknown.")
    S:Slider("Icon zoom", 0, 0.2, 0.01, Get(b, "iconZoom"), Set(b, "iconZoom", RF))
    S:Toggle("Line between icon and bar", Get(b, "iconSeparator"), Set(b, "iconSeparator", R))
    S:Slider("Icon border (pixels)", 0, 4, 1, Get(ib, "size"), Set(ib, "size", R))
    S:Color("Icon border color", CGet(ib, "color"), CSet(ib, "color", R), true)

    S = L:Section("Bar Background")
    S:Slider("Opacity", 0, 1, 0.01, Get(tr, "alpha"), Set(tr, "alpha", R))
    S:Color("Color", CGet(tr, "color"), CSet(tr, "color", RF))
    S:Toggle("Class colored background", Get(tr, "classColor"), Set(tr, "classColor", RF))

    S = L:Section("Bar Border")
    S:Slider("Border size (pixels)", 0, 4, 1, Get(br, "size"), Set(br, "size", R))
    S:Color("Border color", CGet(br, "color"), CSet(br, "color", R), true)
    S:Toggle("Border follows the bar fill", Get(br, "followFill"), Set(br, "followFill", R))
    S:Toggle("Include the icon", Get(br, "includeIcon"), Set(br, "includeIcon", R), "With \"Border follows the bar fill\".")
    S:Toggle("Separator lines instead of boxes", Get(br, "separators"), Set(br, "separators", R))
end

function B.Text(L)
    local t = DBRef("text")
    local S = L:Section("Rows")
    S:Toggle("Rank numbers (1. 2. 3.)", Get(t, "ranks"), Set(t, "ranks", R))
    TextSection(L, "Left Text (rank + name)", DBRef("text", "left"), R, function(S2)
        S2:Toggle("Class colored", Get(DBRef("text", "left"), "classColor"), Set(DBRef("text", "left"), "classColor", RF))
    end)
    TextSection(L, "Right Text (value)", DBRef("text", "right"), R, function(S2)
        S2:Dropdown("Color mode", RIGHT_MODE, Get(DBRef("text", "right"), "mode"), Set(DBRef("text", "right"), "mode", RF))
    end)
end

function B.Breakdown(L)
    local b = DBRef("breakdown")
    local S = L:Section("Hover Breakdown")
    S:Toggle("Show breakdown on hover", Get(b, "hover"), Set(b, "hover"))
    S:Toggle("More entries (15 instead of 8)", Get(b, "moreSpells"), Set(b, "moreSpells"))
    S:Slider("Scale", 0.8, 1.5, 0.01, Get(b, "scale"), Set(b, "scale"))
    S:Dropdown("Position", ANCHORS, Get(b, "anchor"), Set(b, "anchor"))
    S = L:Section("Drill-down")
    S:Dropdown("Click on a player", CLICK_ACTION, Get(DBRef(), "clickAction"), Set(DBRef(), "clickAction"),
        "Deaths (death recap) and enemies always use the drill-down inside the meter.")
    S:Dropdown("Bar texture", function() return StatusbarItems({ value = "match", text = "Same as the meter" }) end, Get(b, "texture"), Set(b, "texture", RF))
    S:Toggle("Spell tooltips on breakdown rows", Get(b, "spellTooltips"), Set(b, "spellTooltips"))
    local bw = DBRef("bdWindow")
    local function RBW() DM:RestyleBreakdownWindow() end
    S = L:Section("Player Breakdown Window")
    S:Slider("Font size", 9, 16, 1, Get(bw, "fontSize"), Set(bw, "fontSize", RBW))
    S:Toggle("Spell details on the right", Get(bw, "details"), Set(bw, "details", RBW), "Shown when the window is at least 520 pixels wide.")
    S:Button(nil, "Reset window size and position", function() DM:ResetBreakdownWindow() end)
    L:Text("The window shows one player: tabs for the metric, the segment button and previous / next player in its title. "
        .. "Drag the title to move it, the corner to resize it; Escape or X closes it. It updates live during combat.")
    L:Text("Left click a row: spells (and the top 3 targets for damage done), the death recap or who damaged an enemy. "
        .. "Click again to go back, right click for the home screen. In combat only your own row, group members and deaths can be opened.")
end

function B.Timer(L)
    local t = DBRef("timer")
    local S = L:Section("Combat Timer")
    S:Toggle("Show a combat timer", Get(t, "enabled"), Set(t, "enabled", RT))
    S:Toggle("Show out of combat", Get(t, "showOOC"), Set(t, "showOOC", RT))
    S:Toggle("Grey out of combat", Get(t, "desatOOC"), Set(t, "desatOOC", RT))
    S:Toggle("Tenths of a second", Get(t, "decimal"), Set(t, "decimal", RT))
    S:Dropdown("Position", TIMER_ANCHOR, Get(t, "anchor"), Set(t, "anchor", RT))
    S:Dropdown("Frame strata", STRATA, Get(t, "strata"), Set(t, "strata", RT))
    S = L:Section("Text")
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(t, "font"), Set(t, "font", RT))
    S:Dropdown("Outline", OUTLINE_ITEMS, Get(t, "outline"), Set(t, "outline", RT))
    S:Slider("Font size", 10, 40, 1, Get(t, "size"), Set(t, "size", RT))
    S:Dropdown("Alignment", ALIGN, Get(t, "align"), Set(t, "align", RT))
    S:Toggle("Accent color", Get(t, "accent"), Set(t, "accent", RT))
    S:Color("Text color", CGet(t, "color"), CSet(t, "color", RT))
    S = L:Section("Frame")
    S:Slider("Width", 40, 200, 1, Get(t, "width"), Set(t, "width", RT))
    S:Slider("Height", 20, 80, 1, Get(t, "height"), Set(t, "height", RT))
    S:Color("Background", CGet(t, "bgColor"), CSet(t, "bgColor", RT), true)
    S:Color("Border color", CGet(t, "borderColor"), CSet(t, "borderColor", RT), true)
    S:Slider("Border size (pixels)", 0, 4, 1, Get(t, "borderSize"), Set(t, "borderSize", RT))
end

function B.SpellIcons(L)
    local s = DBRef("spellHistory")
    local S = L:Section("Icon History")
    S:Toggle("Show your last casts as icons", Get(s, "iconEnabled"), Set(s, "iconEnabled", RS))
    S:Dropdown("Grow direction", GROW, Get(s, "growDirection"), Set(s, "growDirection", RS))
    S:Slider("Icon size", 16, 64, 1, Get(s, "iconSize"), Set(s, "iconSize", RS))
    S:Slider("Icon zoom", 0, 0.2, 0.01, Get(s, "iconZoom"), Set(s, "iconZoom", RS))
    S:Slider("Icons", 1, 10, 1, Get(s, "iconCount"), Set(s, "iconCount", RS))
    S:Slider("Spacing", 0, 10, 1, Get(s, "iconSpacing"), Set(s, "iconSpacing", RS))
    S:Slider("Opacity", 0.1, 1, 0.05, Get(s, "iconOpacity"), Set(s, "iconOpacity", RS))
    S:Dropdown("Animation", ANIM, Get(s, "iconAnimation"), Set(s, "iconAnimation", RS))
    S:Slider("Fade out after (seconds, 0 = never)", 0, 60, 1, Get(s, "iconFadeTime"), Set(s, "iconFadeTime", RS),
        "Paused in combat.")
    S = L:Section("Hide the Icons")
    S:Toggle("In dungeons", Get(s, "iconHideInDungeon"), Set(s, "iconHideInDungeon", RS))
    S:Toggle("In raids", Get(s, "iconHideInRaid"), Set(s, "iconHideInRaid", RS))
    if GUI:HasFeature("delves") then S:Toggle("In delves", Get(s, "iconHideInDelve"), Set(s, "iconHideInDelve", RS)) end   -- WoW Forever: no delves
    S:Toggle("In PvP", Get(s, "iconHideInPvP"), Set(s, "iconHideInPvP", RS))
    S:Toggle("Outside instances", Get(s, "iconHideOutside"), Set(s, "iconHideOutside", RS))
end

function B.SpellBars(L)
    local s = DBRef("spellHistory")
    local S = L:Section("Bar History")
    S:Toggle("Show your last casts as bars", Get(s, "barEnabled"), Set(s, "barEnabled", RS))
    S:Toggle("Hide the title bar", Get(s, "hideTopBar"), Set(s, "hideTopBar", RS))
    S:Toggle("Locked", Get(s, "barLocked"), Set(s, "barLocked", RS))
    S:Slider("Width", 120, 600, 1, Get(s, "barWidth"), Set(s, "barWidth", RS))
    S:Slider("Bar height", 12, 32, 1, Get(s, "barHeight"), Set(s, "barHeight", RS))
    S:Slider("Bars", 1, 10, 1, Get(s, "maxBars"), Set(s, "maxBars", RS))
    S:Dropdown("Bar texture", function() return StatusbarItems({ value = "match", text = "Same as the meter" }) end, Get(s, "barTexture"), Set(s, "barTexture", RS))
    S:Dropdown("Bar color", SH_COLOR, Get(s, "barColorMode"), Set(s, "barColorMode", RS))
    S:Color("Custom bar color", CGet(s, "barColor"), CSet(s, "barColor", RS))
    S:Slider("Bar opacity", 0.1, 1, 0.05, Get(s, "barOpacity"), Set(s, "barOpacity", RS))
    S:Slider("Text size", 8, 16, 1, Get(s, "textSize"), Set(s, "textSize", RS))
    S:Toggle("Accent colored text", Get(s, "textAccent"), Set(s, "textAccent", RS))
    S:Color("Text color", CGet(s, "textColor"), CSet(s, "textColor", RS))
    S:Color("Background", CGet(s, "bgColor"), CSet(s, "bgColor", RS))
    S:Slider("Background opacity", 0, 1, 0.01, Get(s, "bgAlpha"), Set(s, "bgAlpha", RS))
    S = L:Section("Hide the Bars")
    S:Toggle("In dungeons", Get(s, "barHideInDungeon"), Set(s, "barHideInDungeon", RS))
    S:Toggle("In raids", Get(s, "barHideInRaid"), Set(s, "barHideInRaid", RS))
    if GUI:HasFeature("delves") then S:Toggle("In delves", Get(s, "barHideInDelve"), Set(s, "barHideInDelve", RS)) end   -- WoW Forever: no delves
    S:Toggle("In PvP", Get(s, "barHideInPvP"), Set(s, "barHideInPvP", RS))
    S:Toggle("Outside instances", Get(s, "barHideOutside"), Set(s, "barHideOutside", RS))
    L:Text("Spell history lists your own casts (cast time, target, failed / interrupted). It does not use damage meter data.")
end

-------------------------------------------------------------------------------
-- Edit Mode tabs
-------------------------------------------------------------------------------
function DM:EditTabs(i)
    return {
        { key = "window", label = "Window", build = Tab(function(L) B.Window(L, i) end) },
        { key = "bars",   label = "Bars",   build = Tab(B.Bars) },
        { key = "text",   label = "Text",   build = Tab(B.Text) },
        { key = "look",   label = "Look",   build = Tab(B.LookWindow, B.LookHeader, B.Home) },
    }
end

function DM:TimerEditTabs()
    return { { key = "timer", label = "Combat Timer", build = Tab(B.Timer) } }
end

function DM:SpellIconEditTabs()
    return { { key = "icons", label = "Icon History", build = Tab(B.SpellIcons) } }
end

function DM:SpellBarEditTabs()
    return { { key = "bars", label = "Bar History", build = Tab(B.SpellBars) } }
end

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
GUI.Options:RegisterPage({
    key = "damagemeter", label = "Damage Meter", order = 36, group = "Modules",
    module = "DamageMeter",
    desc = "Damage, healing, interrupts, dispels and deaths from Blizzard's damage meter data - in up to five windows.",
    keywords = "damage meter dps hps healing absorbs interrupts dispels deaths death recap taken avoidable enemy segment overall current breakdown spells targets combat timer spell history report",
    tabs = {
        { key = "general", label = "General", subtabs = {
            { key = "behavior", label = "Behavior", build = Tab(B.Tools, B.Data) },
            { key = "visibility", label = "Visibility", build = Tab(B.Visibility) },
        } },
        { key = "windows", label = "Windows", build = DynamicTab(BuildWindows) },
        { key = "look", label = "Look", subtabs = {
            { key = "window", label = "Window", build = Tab(B.LookWindow) },
            { key = "header", label = "Header", build = Tab(B.LookHeader) },
            { key = "home", label = "Home Screen", build = Tab(B.Home) },
        } },
        { key = "bars", label = "Bars", subtabs = {
            { key = "bars", label = "Bars", build = Tab(B.Bars) },
            { key = "text", label = "Text", build = Tab(B.Text) },
        } },
        { key = "breakdown", label = "Breakdown", build = Tab(B.Breakdown) },
        { key = "timer", label = "Combat Timer", build = Tab(B.Timer) },
        { key = "spellhistory", label = "Spell History", subtabs = {
            { key = "icons", label = "Icons", build = Tab(B.SpellIcons) },
            { key = "bars", label = "Bars", build = Tab(B.SpellBars) },
        } },
    },
})

-- windows created before this file loaded get their Edit Mode tabs now
for i, w in pairs(DM.windows) do
    if w.active then GUI:SetMoverSettings(w.key, DM:EditTabs(i)) end
end
