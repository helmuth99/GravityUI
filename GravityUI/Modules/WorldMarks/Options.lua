-------------------------------------------------------------------------------
-- GravityUI - World Marks options
-- Tabs: Bar (General | Layout | Style) | Pull & Break (Pull | Break) |
--       Tools (Panel | Setup Manager) | Raid & Dungeon Marks | Visibility
-- The same section builders feed the Edit Mode panels of the bar, the break
-- bar and the Set Marks button. Getters resolve the profile tables lazily
-- (profile switches / section resets keep working); every setter applies
-- live (secure changes are queued until combat ends).
-------------------------------------------------------------------------------
local _, GUI = ...
local WM = GUI:GetModule("WorldMarks")
if not WM then return end

local W = GUI.Widgets
local T = GUI.Theme
local U = GUI.Utils

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local CLICK_MODE = Items({ { "TARGET", "Left: raid icon  ·  Shift: world marker" }, { "WORLD", "Left: world marker  ·  Shift: raid icon" } })
local ORDER = Items({ { false, "Star to Skull" }, { true, "Skull to Star" } })
local ORIENT = Items({ { "HORIZONTAL", "Horizontal" }, { "VERTICAL", "Vertical" } })
local RC_SIDE = Items({ { "below", "Below" }, { "above", "Above" }, { "left", "Left" }, { "right", "Right" } })
local LAYOUT = Items({ { "TWO_ROWS", "Utility buttons on their own line" }, { "ONE_ROW", "Everything on one line" } })
local VIS_MODE = Items({ { "ALWAYS", "Always" }, { "GROUP", "In a group" }, { "RAID", "In a raid" },
                         { "CANMARK", "When you can mark (lead / assist in raids)" }, { "INSTANCE", "In dungeons / raids" } })
local SPLIT = Items({ { "HALVES", "First / second half (groups 1-2 | 3-4)" }, { "ODDEVEN", "Odd / even groups (1, 3 | 2, 4)" } })

local function CatItems()
    local out = {}
    for _, c in ipairs(WM.Setup.CATS) do out[#out + 1] = { value = c, text = WM.Setup.CAT_NAMES[c] } end
    return out
end

local function StatusbarItems(label)
    local out = { { value = "", text = label or "Theme statusbar" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local function Ref(...)
    local path = { ... }
    return function()
        local t = GUI.db.profile.worldmarks
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end
local function R() WM:Refresh() end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k) return function(v) ref()[k] = v; R() end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k) return function(r, g, b, a) ref()[k] = { r, g, b, a }; R() end end

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

local function Fonts(S, ref, minS, maxS, label)
    S:Dropdown((label and (label .. " font")) or "Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font"),
        "Global font = the theme font (Global Settings > Theme).")
    S:Dropdown((label and (label .. " outline")) or "Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline"))
    S:Slider((label and (label .. " size")) or "Font size", minS or 6, maxS or 24, 1, Get(ref, "size"), Set(ref, "size"))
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
WM.OptionBuilders = B

-------------------------------------------------------------------------------
-- Bar
-------------------------------------------------------------------------------
function B.BarGeneral(L)
    local b = Ref("bar")
    local S = L:Section("Marker Bar")
    S:Toggle("Enable marker bar", Get(b, "enabled"), Set(b, "enabled"),
        "Eight raid markers: raid target icon on your target or world marker on the ground, plus clear buttons, ready check, pull timer and tools.")
    S:Toggle("Preview", function() return WM.preview.bar end, function(v) WM:SetPreview("bar", v) end,
        "Shows the bar while the options are open, whatever the visibility setting says.")
    S:DependAll(function() return b().enabled end,
        S:Dropdown("Mouse buttons", CLICK_MODE, Get(b, "clickMode"), Set(b, "clickMode"),
            "Right-click removes (your target's icon / that world marker), Shift + right-click the other one."),
        S:Dropdown("Marker order", ORDER, Get(b, "reverse"), Set(b, "reverse")),
        S:Toggle("Highlight placed world markers", Get(b, "activeHighlight"), Set(b, "activeHighlight"),
            "A colored line under every marker that is on the ground. Works in restricted content too (the game resolves the hidden answer)."),
        S:Toggle("Marker colors", Get(b, "markerColors"), Set(b, "markerColors"), "Hover and highlight in the marker's own color instead of the accent color."),
        S:Toggle("Dim when not allowed", Get(b, "dimNoPermission"), Set(b, "dimNoPermission"),
            "In a raid without lead / assist the markers are dimmed (they still try - promotions work at once, even in combat)."),
        S:Toggle("Tooltips", Get(b, "tooltips"), Set(b, "tooltips")))
    S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end)

    local sh = Ref("bar", "show")
    S = L:Section("Buttons")
    S:Toggle("Markers (8)", Get(sh, "markers"), Set(sh, "markers"))
    S:Toggle("Clear raid icons", Get(sh, "clearTarget"), Set(sh, "clearTarget"), "Left: your target's icon. Right: all raid icons.")
    S:Toggle("Clear world markers", Get(sh, "clearWorld"), Set(sh, "clearWorld"))
    S:Toggle("Ready check", Get(sh, "readyCheck"), Set(sh, "readyCheck"), "Right-click starts a role check.")
    S:Toggle("Pull timer", Get(sh, "pull"), Set(sh, "pull"), "Left: default countdown. Right: custom duration. Middle: cancel.")
    S:Toggle("Role check", Get(sh, "roleCheck"), Set(sh, "roleCheck"))
    S:Toggle("Tools", Get(sh, "tools"), Set(sh, "tools"), "Opens the raid tools panel (timers, group, setup manager, instance).")

    S = L:Section("Key Bindings")
    Note(S, "Game menu > Options > Key Bindings > AddOns > GravityUI - World Marks: a key per world marker (placed at the cursor, "
        .. "no targeting circle), clear all world markers, clear all raid icons, pull timer, ready check, role check, break timer "
        .. "and the tools panel. Raid target icons on your target already have Blizzard key bindings (Targeting).")
end

function B.BarLayout(L)
    local b = Ref("bar")
    local S = L:Section("Layout")
    S:Dropdown("Orientation", ORIENT, Get(b, "orientation"), Set(b, "orientation"))
    S:Dropdown("Arrangement", LAYOUT, Get(b, "layout"), Set(b, "layout"))
    S:Toggle("Compact (icons only)", Get(b, "compact"), Set(b, "compact"), "Ready check, pull, role check and tools as square icons.")
    S:Slider("Markers per line", 1, 10, 1, Get(b, "perLine"), Set(b, "perLine"), "Wraps the marker buttons (clear buttons included).")
    S:Slider("Button size", 14, 60, 1, Get(b, "size"), Set(b, "size"), nil, W.PX)
    S:Slider("Spacing", 0, 12, 1, Get(b, "spacing"), Set(b, "spacing"), nil, W.PX)
    S:Slider("Padding", 0, 12, 1, Get(b, "padding"), Set(b, "padding"), nil, W.PX)
    S:Slider("Text button width", 40, 160, 1, Get(b, "textWidth"), Set(b, "textWidth"),
        "Text buttons on the marker line or in vertical layouts.", W.PX)
    S:Slider("Text button height", 0, 40, 1, Get(b, "textHeight"), Set(b, "textHeight"), "0 = button size.",
        function(v) v = tonumber(v) or 0; return v == 0 and "Auto" or string.format("%d px", v) end)
    S:Slider("Scale", 0.5, 2, 0.05, Get(b, "scale"), Set(b, "scale"), nil, W.PCT)
end

function B.BarStyle(L)
    local b = Ref("bar")
    local S = L:Section("Style")
    S:Toggle("Button backgrounds", Get(b, "buttonStyle"), Set(b, "buttonStyle"), "Off: flat icons, a border only while hovered.")
    S:Toggle("Bar background", Get(b, "background"), Set(b, "background"))
    S:DependsOn(S:Color("Background color", CGet(b, "bgColor"), CSet(b, "bgColor"), true),
        function() return b().background end)
    S:Toggle("Border", Get(b, "border"), Set(b, "border"))
    S:DependsOn(S:Toggle("Border in accent color", Get(b, "borderAccent"), Set(b, "borderAccent")),
        function() return b().border end)
    S:DependsOn(S:Color("Border color", CGet(b, "borderColor"), CSet(b, "borderColor"), true),
        function() return b().border and not b().borderAccent end)
    S = L:Section("Text")
    Fonts(S, Ref("bar", "text"), 6, 20)
end

-------------------------------------------------------------------------------
-- Visibility
-------------------------------------------------------------------------------
function B.Visibility(L)
    local v = Ref("visibility")
    local S = L:Section("Visibility")
    S:Dropdown("Show", VIS_MODE, Get(v, "mode"), Set(v, "mode"))
    S:Toggle("Hide in combat", Get(v, "hideInCombat"), Set(v, "hideInCombat"))
    S:Toggle("Show on mouseover only", Get(v, "mouseover"), Set(v, "mouseover"))
    S:DependsOn(S:Slider("Faded opacity", 0, 1, 0.05, Get(v, "fadeAlpha"), Set(v, "fadeAlpha"),
        "Opacity while the mouse is elsewhere.", W.PCT), function() return v().mouseover end)
    S:Slider("Opacity", 0.1, 1, 0.05, Get(v, "alpha"), Set(v, "alpha"), nil, W.PCT)
    Note(S, "The bar holds secure buttons: group / zone changes that show or hide it apply when combat ends. "
        .. "Mouseover fading and \"Hide in combat\" work in combat.")
end

-------------------------------------------------------------------------------
-- Pull & Break
-------------------------------------------------------------------------------
local function Presets(S, ref, maxV, unit)
    local suffix = (unit == "minutes") and "min" or "s"
    local function Fmt(v)
        v = tonumber(v) or 0
        return v == 0 and "Off" or string.format("%d %s", v, suffix)
    end
    for i = 1, 4 do
        S:Slider(("Preset %d"):format(i), 0, maxV, 1, function() return ref()[i] or 0 end,
            function(val) ref()[i] = val; R() end, i == 1 and ("Quick chips in the tools panel and the input (" .. unit .. ", 0 = off).") or nil,
            Fmt)
    end
end

function B.Pull(L)
    local p = Ref("pull")
    local S = L:Section("Pull Timer")
    S:Slider("Default duration", 1, 60, 1, Get(p, "seconds"), Set(p, "seconds"), "Left-click on the pull button.", W.SECS)
    S:Toggle("Left-click uses the last custom value", Get(p, "useLast"), Set(p, "useLast"),
        "The value typed into the right-click input is remembered and used instead of the default.")
    S:Slider("Last custom value", 1, 120, 1, Get(p, "last"), Set(p, "last"), nil, W.SECS)
    S:Toggle("Left-click cancels a running countdown", Get(p, "clickCancels"), Set(p, "clickCancels"), "Middle-click always cancels.")
    Note(S, "Blizzard's group countdown: everyone sees it, boss mods start their pull bar from it. It needs lead / assist "
        .. "(party leader in 5-player groups) and is blocked in combat and while the game restricts chat (encounters, active keys).")
    S = L:Section("Presets")
    Presets(S, Ref("pull", "presets"), 60, "seconds")
end

function B.Break(L)
    local b = Ref("breakTimer")
    local S = L:Section("Break Timer")
    S:Slider("Default break", 1, 60, 1, Get(b, "minutes"), Set(b, "minutes"), "Key binding / tools panel.", "%d min")
    S:Slider("Last custom value", 1, 60, 1, Get(b, "last"), Set(b, "last"), nil, "%d min")
    S:Toggle("Announce to DBM / BigWigs users", Get(b, "announce"), Set(b, "announce"),
        "Sends the break in both boss mod formats, so their users get their own break bar (needs lead / assist).")
    S:Toggle("Chat message", Get(b, "chat"), Set(b, "chat"), "\"Break: 10 min\" in group chat.")
    S:DependsOn(S:Toggle("... as raid warning", Get(b, "warning"), Set(b, "warning"), "In raids with lead / assist."),
        function() return b().chat end)
    S:Toggle("Show breaks of other leaders", Get(b, "receive"), Set(b, "receive"),
        "Our break bar also starts when a leader / assistant starts a break with DBM or BigWigs.")
    S = L:Section("Presets")
    Presets(S, Ref("breakTimer", "presets"), 60, "minutes")
end

function B.BreakBar(L)
    local bar = Ref("breakTimer", "bar")
    local S = L:Section("Break Bar")
    S:Toggle("Show break bar", Get(bar, "enabled"), Set(bar, "enabled"), "Right-click the bar to cancel your break (or hide one of somebody else).")
    S:Toggle("Preview", function() return WM.preview.breakBar end, function(v) WM:SetPreview("breakBar", v) end)
    local function On() return bar().enabled end
    S:DependAll(On,
        S:Slider("Width", 80, 600, 1, Get(bar, "width"), Set(bar, "width"), nil, W.PX),
        S:Slider("Height", 10, 50, 1, Get(bar, "height"), Set(bar, "height"), nil, W.PX),
        S:Dropdown("Texture", function() return StatusbarItems() end, Get(bar, "texture"), Set(bar, "texture")),
        S:Slider("Background opacity", 0, 1, 0.05, Get(bar, "bgAlpha"), Set(bar, "bgAlpha"), nil, W.PCT),
        S:Toggle("Accent color", Get(bar, "useAccent"), Set(bar, "useAccent")))
    S:DependsOn(S:Color("Bar color", CGet(bar, "color"), CSet(bar, "color")),
        function() return On() and not bar().useAccent end)
    S:DependAll(On,
        S:Toggle("Icon", Get(bar, "icon"), Set(bar, "icon")),
        S:Toggle("Sound when the break ends", Get(bar, "sound"), Set(bar, "sound")))
    Fonts(S, Ref("breakTimer", "bar", "text"), 8, 24)
end

-------------------------------------------------------------------------------
-- Tools
-------------------------------------------------------------------------------
local SECTION_NAMES = { timers = "Timers", group = "Group", setup = "Setup Manager", markers = "Markers", instance = "Instance", misc = "Misc" }

function B.ToolsPanel(L)
    local t = Ref("tools")
    local S = L:Section("Tools Panel")
    S:Slider("Scale", 0.6, 1.6, 0.05, Get(t, "scale"), Set(t, "scale"), nil, W.PCT)
    S:Toggle("Remember collapsed sections", Get(t, "rememberCollapsed"), Set(t, "rememberCollapsed"),
        "Click a section header in the panel to collapse it.")
    S:Button(nil, "Open tools panel", function() if WM:IsEnabled() and WM.Tools then WM.Tools:Open() end end)
    S = L:Section("Sections")
    local sec = Ref("tools", "sections")
    for _, s in ipairs(WM.Tools.SECTIONS) do
        S:Toggle(SECTION_NAMES[s.key] or s.title, function() return sec()[s.key] ~= false end,
            function(v) sec()[s.key] = v and true or false; R() end)
    end
    S = L:Section("Entries")
    local hidden = Ref("tools", "hidden")
    for _, e in ipairs(WM.Tools:EntryList()) do
        S:Toggle(e.label, function() return not hidden()[e.key] end, function(v) hidden()[e.key] = (not v) or nil; R() end)
    end
    S = L:Section("Text")
    Fonts(S, Ref("tools", "header"), 6, 20, "Header")
    Fonts(S, Ref("tools", "text"), 8, 20, "Entry")
end

function B.Setup(L)
    local s = Ref("setup")
    local S = L:Section("Setup Manager")
    local order = Ref("setup", "order")
    local NAMES = { "First", "Second", "Third", "Fourth" }
    for i = 1, 4 do
        S:Dropdown(NAMES[i] .. " in the group order", CatItems, function() return order()[i] end, function(v)
            local o = order()
            -- keep the four categories unique: swap with the slot holding v
            for j = 1, 4 do if j ~= i and o[j] == v then o[j] = o[i] end end
            o[i] = v
            R()
        end, i == 1 and "Default arrangement fills group 1, then 2 ... in this order. Split groups orders each half the same way." or nil)
    end
    S:Dropdown("Split layout", SPLIT, Get(s, "splitMode"), Set(s, "splitMode"))
    S:Toggle("Balance classes and specs", Get(s, "balanceClasses"), Set(s, "balanceClasses"),
        "Split groups: after tanks / healers / melee / ranged, the same classes and specs are spread over both halves.")
    S:Toggle("Chat summary", Get(s, "summary"), Set(s, "summary"), "\"Default arrangement: 20 players ... G1 2T 3M | G2 5M ...\"")
    S:Toggle("Inspect raid members", Get(s, "inspect"), Set(s, "inspect"),
        "Out of combat, while the tools panel is open, raid members are inspected one by one to tell melee from ranged.")
    Note(S, "Needs raid lead or assist, out of combat. Moves happen one at a time; combat aborts with a report. "
        .. "Undo restores the layout from before the last run. Hover the entries in the tools panel for a preview.")
end

-------------------------------------------------------------------------------
-- Raid & Dungeon Marks
-------------------------------------------------------------------------------
local function MarkItems() return WM.MarkerItems() end

function B.MarksGeneral(L)
    local m = Ref("marks")
    local S = L:Section("Raid & Dungeon Marks")
    S:Toggle("Enable", Get(m, "enabled"), Set(m, "enabled"),
        "A \"Set Marks\" button appears with every ready check while you can mark and something is set up for your group.")
    S:Toggle("Preview", function() return WM.preview.marks end, function(v) WM:SetPreview("marks", v) end,
        "Shows the Set Marks button while the options are open.")
    S:DependAll(function() return m().enabled end,
        S:Toggle("Chat confirmation", Get(m, "announce"), Set(m, "announce"), "\"Marks set: ...\" after the click."),
        S:Toggle("Forget assignments on leaving", Get(m, "clearOnLeave"), Set(m, "clearOnLeave"),
            "Forgets the raid member assignments when you leave the raid."))
    S:Button(nil, "Show the button now", function() if WM:IsEnabled() and WM.PM then WM.PM:ManualShow() end end)
    Note(S, "Requires raid lead / assist in raids (anyone can mark in 5-player groups). Same as /gravitymarks.")
end

function B.MarksDungeon(L)
    local d = Ref("marks", "dungeon")
    local S = L:Section("Dungeon (5 players)")
    S:Dropdown("Tank", MarkItems, Get(d, "TANK"), Set(d, "TANK"), "The tank of your 5-player group gets this icon.")
    S:Dropdown("Healer", MarkItems, Get(d, "HEALER"), Set(d, "HEALER"))
end

-- raid members with an icon dropdown each (two columns, scrollable)
WM.rosterLists = setmetatable({}, { __mode = "k" })
local function RosterUpdate()
    for list in pairs(WM.rosterLists) do
        if list:IsVisible() then list:Refresh() end
    end
end

-- the roster event only while a list is on screen
local function RosterSync()
    for list in pairs(WM.rosterLists) do
        if list:IsVisible() then
            GUI:RegisterEvent("GROUP_ROSTER_UPDATE", WM.rosterLists, RosterUpdate)
            return
        end
    end
    GUI:UnregisterEvent("GROUP_ROSTER_UPDATE", WM.rosterLists)
end

local function RosterList(S)
    local width = S:GetWidth() - 28
    local f = CreateFrame("Frame", nil, S)
    f:SetSize(width, 236)
    GUI:Style(f, "control")
    local sf, child = W:ScrollArea(f)
    sf:SetPoint("TOPLEFT", 2, -2)
    sf:SetPoint("BOTTOMRIGHT", -2, 2)
    child:SetWidth(width - 4)
    f.rows = {}
    local note = W:Label(child, "", 12, "textDim", width - 24)
    note:SetPoint("TOPLEFT", 8, -8)
    local players = Ref("marks", "raid", "players")
    local colW = math.floor((width - 12) / 2)

    local function Row(i)
        local r = f.rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, child)
        r:SetSize(colW, 26)
        r.name = W:Text(r, 12)
        r.name:SetPoint("LEFT", 6, 0)
        r.name:SetWidth(colW - 140)
        r.dd = W:Dropdown(r, nil, 124, MarkItems, function()
            return (r.key and players()[r.key]) or 0
        end, function(v)
            local p = players()
            if not r.key then return end
            if v and v > 0 then
                -- one icon per player and per raid: whoever had it loses it
                for k, mark in pairs(p) do if mark == v then p[k] = nil end end
                p[r.key] = v
            else
                p[r.key] = nil
            end
            f:Refresh()
        end)
        r.dd:SetPoint("RIGHT", -4, 0)
        f.rows[i] = r
        return r
    end

    function f:Refresh()
        local list = {}
        if WM:InRaid() then
            for i = 1, WM.PlainNumber(GetNumGroupMembers()) or 0 do
                local unit = "raid" .. i
                local full = WM.PM.FullName(unit)
                if full then
                    local _, class = UnitClass(unit)
                    list[#list + 1] = { key = full, class = WM.PlainString(class) }
                end
            end
            table.sort(list, function(a, b) return a.key < b.key end)
        end
        note:SetShown(#list == 0)
        note.text:SetText(WM:InRaid() and "Nobody found." or "Join a raid to assign icons to raid members. (Dungeon icons go by role, above.)")
        for i, e in ipairs(list) do
            local r = Row(i)
            r.key = e.key
            local cr, cg, cb = U.ClassColor(e.class)
            r.name:SetText(U.Colorize(Ambiguate and Ambiguate(e.key, "short") or e.key, cr, cg, cb))
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", child, "TOPLEFT", 4 + ((i - 1) % 2) * (colW + 4), -4 - math.floor((i - 1) / 2) * 28)
            r.dd:Refresh()
            r:Show()
        end
        for i = #list + 1, #f.rows do f.rows[i].key = nil; f.rows[i]:Hide() end
        child:SetHeight(math.max(40, math.ceil(#list / 2) * 28 + 8))
    end
    f:SetScript("OnShow", function(self) self:Refresh() RosterSync() end)
    f:SetScript("OnHide", RosterSync)
    WM.rosterLists[f] = true
    RosterSync()
    f.layoutHeight = 236
    return f
end

function B.MarksRaid(L)
    local S = L:Section("Raid Members")
    local list = RosterList(S)
    S:Custom(nil, list, true)
    S:Button(nil, "Refresh list", function() list:Refresh() end)
    S:DangerButton(nil, "Clear all assignments", function()
        wipe(Ref("marks", "raid", "players")())
        list:Refresh()
        WM:Notify("Raid assignments cleared. Icons already on players stay until removed (Clear raid icons on the bar / tools).")
    end, "Clear all raid member icon assignments?")
end

-- custom targets: name + icon, add / remove
local function TargetsList(S)
    local width = S:GetWidth() - 28
    local f = CreateFrame("Frame", nil, S)
    f:SetSize(width, 196)
    local targets = Ref("marks", "raid", "targets")

    -- add line
    local eb = CreateFrame("EditBox", nil, f)
    eb:SetSize(math.min(220, width - 260), 24)
    eb:SetPoint("TOPLEFT", 0, 0)
    eb:SetAutoFocus(false)
    eb:SetTextInsets(8, 8, 0, 0)
    eb:SetMaxLetters(60)
    GUI:Style(eb, "control")
    T:Bind(eb, function(e, th) e:SetFont(th:Font(12)); e:SetTextColor(th:Color("text")) end, "font")
    eb:SetScript("OnEditFocusGained", function(self) GUI:SetBorderColor(self, T:Accent()) end)
    eb:SetScript("OnEditFocusLost", function(self) GUI:SetBorderColor(self, T:Color("border")) end)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local hint = W:Text(eb, 11, "textDim")
    hint:SetPoint("LEFT", 8, 0)
    hint:SetText("Exact boss / NPC name")
    eb:SetScript("OnTextChanged", function(self) hint:SetShown(self:GetText() == "") end)

    local pick = { mark = 8 }
    local dd = W:Dropdown(f, nil, 124, function() local it = WM.MarkerItems() table.remove(it, 1) return it end,
        function() return pick.mark end, function(v) pick.mark = v end)
    dd:SetPoint("LEFT", eb, "RIGHT", 6, 0)

    local list = CreateFrame("Frame", nil, f)
    list:SetPoint("TOPLEFT", 0, -32)
    list:SetPoint("BOTTOMRIGHT")
    GUI:Style(list, "control")
    local sf, child = W:ScrollArea(list)
    sf:SetPoint("TOPLEFT", 2, -2)
    sf:SetPoint("BOTTOMRIGHT", -2, 2)
    child:SetWidth(width - 4)
    local empty = W:Text(child, 12, "textDim")
    empty:SetPoint("TOPLEFT", 8, -8)
    empty:SetText("No custom targets.")
    f.rows = {}

    function f:Refresh()
        local t = targets()
        empty:SetShown(#t == 0)
        for i, e in ipairs(t) do
            local r = self.rows[i]
            if not r then
                r = CreateFrame("Frame", nil, child)
                r:SetHeight(24)
                r.text = W:Text(r, 12)
                r.text:SetPoint("LEFT", 6, 0)
                r.del = W:Button(r, "Remove", 70, 20, function()
                    table.remove(targets(), r.index)
                    f:Refresh()
                end, "danger")
                r.del:SetPoint("RIGHT", -6, 0)
                self.rows[i] = r
            end
            r.index = i
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -4 - (i - 1) * 26)
            r:SetPoint("RIGHT", child, "RIGHT", 0, 0)
            r.text:SetText(WM.MarkerIcon(e.mark) .. "  " .. tostring(e.name))
            r:Show()
        end
        for i = #t + 1, #self.rows do self.rows[i]:Hide() end
        child:SetHeight(math.max(30, #t * 26 + 8))
    end

    local function Add()
        local name = U.Trim(eb:GetText() or "")
        if name == "" then return end
        local t = targets()
        for i = #t, 1, -1 do
            if t[i].mark == pick.mark or t[i].name == name then table.remove(t, i) end
        end
        t[#t + 1] = { name = name, mark = pick.mark }
        eb:SetText("")
        eb:ClearFocus()
        f:Refresh()
    end
    eb:SetScript("OnEnterPressed", Add)
    local add = W:Button(f, "Add", 70, 24, Add, "primary")
    add:SetPoint("LEFT", dd, "RIGHT", 6, 0)
    f:SetScript("OnShow", function(self) self:Refresh() end)
    f:Refresh()
    f.layoutHeight = 196
    return f
end

function B.MarksTargets(L)
    local S = L:Section("Custom Targets (Raid)")
    S:Custom(nil, TargetsList(S), true)
    Note(S, "Bosses / NPCs by exact name, raid only. The Set Marks click targets each of them (/targetexact) and marks it, so "
        .. "your target changes. Units can't be marked automatically on mouseover in Midnight: marking needs a click on a "
        .. "secure button.")
end

function B.MarksButton(L)
    local b = Ref("marks", "button")
    local S = L:Section("Set Marks Button")
    S:Slider("Width", 80, 300, 1, Get(b, "width"), Set(b, "width"), nil, W.PX)
    S:Slider("Height", 18, 48, 1, Get(b, "height"), Set(b, "height"), nil, W.PX)
    Fonts(S, Ref("marks", "button", "text"), 8, 24)
    S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end)

    S = L:Section("Position at the Ready Check")
    S:Toggle("Attach to the ready check window", Get(b, "rcAttach"), Set(b, "rcAttach"),
        "The button sits next to Blizzard's ready check window (and below its countdown bar). Without a window - "
        .. "e.g. for the player who started the check - it uses its Edit Mode position.")
    local function attached() return b().rcAttach end
    S:DependAll(attached,
        S:Dropdown("Side", RC_SIDE, Get(b, "rcSide"), Set(b, "rcSide")),
        S:Slider("Distance", 0, 80, 1, Get(b, "rcGap"), Set(b, "rcGap"), "Space between the window and the button.", W.PX),
        S:Slider("Offset", -300, 300, 1, Get(b, "rcOffset"), Set(b, "rcOffset"),
            "Shift along the window edge (above / below: left - right, left / right: down - up).", W.PX))
end

-------------------------------------------------------------------------------
-- Edit Mode panels ("Position" is added by the panel)
-------------------------------------------------------------------------------
function WM:BarEditTabs()
    return {
        { key = "general", label = "General", build = Tab(B.BarGeneral) },
        { key = "layout", label = "Layout", build = Tab(B.BarLayout, B.BarStyle) },
        { key = "visibility", label = "Visibility", build = Tab(B.Visibility) },
    }
end

function WM:BreakEditTabs()
    return {
        { key = "bar", label = "Break Bar", build = Tab(B.BreakBar) },
        { key = "timer", label = "Break Timer", build = Tab(B.Break) },
    }
end

function WM:MarksEditTabs()
    return {
        { key = "button", label = "Button", build = Tab(B.MarksButton, B.MarksGeneral) },
    }
end

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
GUI.Options:RegisterPage({
    key = "worldmarks", label = "World Marks", order = 47, group = "Modules",
    module = "WorldMarks",
    desc = "Marker bar, pull and break timers, raid tools panel with setup manager, automatic raid / dungeon marks.",
    keywords = "world marks markers raid target icon flare ready check role check pull timer countdown break tools "
        .. "disband convert assistant difficulty reset instances setup arrangement split groups player marks dungeon tank healer",
    tabs = {
        { key = "bar", label = "Bar", subtabs = {
            { key = "general", label = "General", build = Tab(B.BarGeneral) },
            { key = "layout", label = "Layout", build = Tab(B.BarLayout) },
            { key = "style", label = "Style", build = Tab(B.BarStyle) },
        } },
        { key = "timers", label = "Pull & Break", subtabs = {
            { key = "pull", label = "Pull Timer", build = Tab(B.Pull) },
            { key = "break", label = "Break Timer", build = Tab(B.Break, B.BreakBar) },
        } },
        { key = "tools", label = "Tools", subtabs = {
            { key = "panel", label = "Panel", build = Tab(B.ToolsPanel) },
            { key = "setup", label = "Setup Manager", build = Tab(B.Setup) },
        } },
        { key = "marks", label = "Raid & Dungeon Marks",
          build = Tab(B.MarksGeneral, B.MarksDungeon, B.MarksRaid, B.MarksTargets, B.MarksButton) },
        { key = "visibility", label = "Visibility", build = Tab(B.Visibility) },
    },
})

-------------------------------------------------------------------------------
-- Edit Mode "Elements" list: switch the elements on / off there (also while
-- they are off)
-------------------------------------------------------------------------------
if GUI.RegisterOptionalMover then
    local function Optional(key, label, tab, desc, ref)
        GUI:RegisterOptionalMover({
            key = key, label = label, category = "World Marks",
            desc = desc, page = "worldmarks", tab = tab,
            isEnabled = function() return GUI.db and ref().enabled and true or false end,
            setEnabled = function(on)
                ref().enabled = on and true or false
                R()
            end,
            isAvailable = function()
                if not WM:IsEnabled() then return false, "Module World Marks is off" end
                return true
            end,
        })
    end
    Optional(WM.BAR_MOVER, "World Marks", "bar",
        "Bar with world marker buttons, pull and break timers.", Ref("bar"))
    Optional(WM.MARKS_MOVER, "Set Marks Button", "marks",
        "\"Set Marks\" button on a ready check that marks your group as set up.", Ref("marks"))
    Optional(WM.BREAK_MOVER, "Break Timer", "timers",
        "Break bar of a running break.", Ref("breakTimer", "bar"))
end
