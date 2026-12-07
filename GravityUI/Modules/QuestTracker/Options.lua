-------------------------------------------------------------------------------
-- GravityUI - Quest Tracker options
-- Tabs: General | Style | Texts | Visibility | Extras
-- The same section builders feed the Edit Mode panel of the Quest Tracker
-- element (QT.Options.EditTabs), so both always edit the same values.
-- Getters resolve the profile table lazily (profile switches / section
-- resets keep working); every setter applies live.
-------------------------------------------------------------------------------
local _, GUI = ...
local QT = GUI:GetModule("QuestTracker")
if not QT then return end

local W = GUI.Widgets
local T = GUI.Theme

local O = {}
QT.Options = O

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local COLOR_MODE = Items({ { "accent", "Theme accent" }, { "class", "Class color" }, { "custom", "Custom color" } })
local VIS_MODE = Items({
    { "always", "Always" }, { "mouseover", "On mouseover" }, { "combat", "Only in combat" },
    { "nocombat", "Hidden in combat" }, { "never", "Never" },
})
local ENCOUNTER = Items({ { "off", "Off" }, { "raid", "Raid bosses" }, { "all", "Every boss (dungeons too)" } })

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local function Ref(...)
    local path = { ... }
    return function()
        local t = GUI.db.profile.questtracker
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end
local function R() QT:Refresh() end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k, after) return function(v) ref()[k] = v; (after or R)() end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k) return function(r, g, b, a)
    local c = ref()[k]
    if type(c) ~= "table" then c = {} ref()[k] = c end
    c[1], c[2], c[3] = r, g, b
    if a then c[4] = a end
    R()
end end

local function Vis() QT:UpdateVisibility() end

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

local function SoundItems()
    local out = { { value = "None", text = "None" } }
    for _, it in ipairs(W:MediaItems("sound")) do out[#out + 1] = it end
    return out
end

local function StatusbarItems()
    local out = { { value = "", text = "Theme statusbar" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

-- one-line status text (re-read on every refresh)
local function Info(S, fn)
    local width = S:FullControlWidth(120)
    local f = CreateFrame("Frame", nil, S)
    f:SetSize(width, 18)
    local fs = W:Text(f, 11, "textDim")
    fs:SetPoint("LEFT")
    fs:SetWidth(width)
    function f:Refresh() fs:SetText(fn() or "") end
    f:Refresh()
    return f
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
O.builders = B

-------------------------------------------------------------------------------
-- General
-------------------------------------------------------------------------------
function B.General(L)
    local ref = Ref()
    local S = L:Section("Quest Tracker")
    S:Toggle("Restyle the tracker", Get(ref, "skin"), Set(ref, "skin"),
        "Fonts, colors, divider lines, flat bars and item buttons. Off = Blizzard's look; position, visibility and extras keep working.")
    S:Toggle("Hide \"All Objectives\" header", Get(ref, "hideMainHeader"), Set(ref, "hideMainHeader"),
        "Fades out the top header with its collapse-all button. The sections keep their own headers.")
    S:Toggle("Keep on screen", Get(ref, "clamp"), Set(ref, "clamp"),
        "The tracker cannot be moved past the screen edges.")
    Note(S, "Blizzard builds every quest, scenario, achievement and bonus objective; GravityUI only changes the look. "
        .. "Text size, opacity and height can also be set in Blizzard's Edit Mode (Objective Tracker).")
end

function B.Size(L)
    local ref = Ref()
    local S = L:Section("Position & Size")
    S:Toggle("Move with GravityUI Edit Mode", Get(ref, "move"), function(v) QT:SetMoveEnabled(v) end,
        "On: the tracker follows its GravityUI Edit Mode element (snapping, anchoring to other elements, pixel nudging). "
        .. "Off: Blizzard's Edit Mode positions it.")
    S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end, nil,
        "GravityUI's Edit Mode. The Quest Tracker element appears while \"Move with GravityUI Edit Mode\" is on.")
    S:Slider("Scale", 0.5, 1.5, 0.05, Get(ref, "scale"), Set(ref, "scale"), "Size of the whole tracker.", W.PCT)
    S:Custom("Status", Info(S, function()
        if not QT.Frame() then return "Blizzard's tracker is not loaded yet." end
        if QT:IsManaged() then
            return "|cffffcc44In Blizzard's right column|r - detach it to move it with GravityUI."
        end
        return "Placed freely - GravityUI's Edit Mode can move it."
    end), true)
    S:Button(nil, "Detach from right column", function() QT:DetachFromRightColumn() end, nil,
        "While the tracker sits in Blizzard's right column, Blizzard re-places it on every update. This gives it a "
        .. "custom position (where it is now) in your Blizzard Edit Mode layout, then asks for a reload.")
    Note(S, "The tracker is re-anchored out of combat, one frame after Blizzard placed it, relative to the screen; "
        .. "while moving is on, dragging it in Blizzard's Edit Mode has no effect. Turning it off returns the tracker "
        .. "to its Blizzard Edit Mode position. The height (room for quests) stays Blizzard's setting: Esc > Edit Mode > "
        .. "Objective Tracker > Height (available once the tracker is out of the right column).")
end

-------------------------------------------------------------------------------
-- Style
-------------------------------------------------------------------------------
function B.Headers(L)
    local ref, dref = Ref("headers"), Ref("divider")
    local S = L:Section("Section Headers")
    S:Dropdown("Header color", COLOR_MODE, Get(ref, "color"), Set(ref, "color"))
    S:DependsOn(S:Color("Custom header color", CGet(ref, "custom"), CSet(ref, "custom"), false, "Used with \"Custom color\"."),
        function() return ref().color == "custom" end)
    S:Toggle("Tint collapse buttons", Get(ref, "tintButtons"), Set(ref, "tintButtons"),
        "The small collapse / expand buttons take the header color.")
    S:Toggle("Click anywhere on a header", Get(ref, "clickAnywhere"), Set(ref, "clickAnywhere"),
        "The whole header row collapses / expands its section (Blizzard's own button, just a larger click area).")
    S = L:Section("Divider Lines")
    local function lines() return dref().show end
    S:Toggle("Show divider lines", Get(dref, "show"), Set(dref, "show"), "A line under every section header.")
    S:DependAll(lines,
        S:Slider("Thickness", 1, 5, 1, Get(dref, "size"), Set(dref, "size"), "In physical pixels.", W.PX),
        S:Slider("Offset", -10, 10, 1, Get(dref, "offset"), Set(dref, "offset"), "Distance below the header, in physical pixels.", W.PX),
        S:Slider("Opacity", 0, 1, 0.05, Get(dref, "alpha"), Set(dref, "alpha"), nil, W.PCT),
        S:Dropdown("Line color", COLOR_MODE, Get(dref, "color"), Set(dref, "color")))
    S:DependsOn(S:Color("Custom line color", CGet(dref, "custom"), CSet(dref, "custom"), false, "Used with \"Custom color\"."),
        function() return lines() and dref().color == "custom" end)
end

function B.Quests(L)
    local ref, cref, pref = Ref(), Ref("colors"), Ref("poi")
    local S = L:Section("Quest Titles")
    S:Color("Title", CGet(cref, "title"), CSet(cref, "title"))
    S:Color("Focused quest", CGet(cref, "focus"), CSet(cref, "focus"), false, "The super-tracked quest (waypoint arrow).")
    S:Color("Ready to turn in", CGet(cref, "complete"), CSet(cref, "complete"))
    S:Toggle("Brighten on mouseover", Get(cref, "hover"), Set(cref, "hover"))
    S:Toggle("Wrap long titles", Get(ref, "titleWrap"), Set(ref, "titleWrap"),
        "Off = one line per title, cut with \"...\". Takes effect on the next tracker update.")
    S = L:Section("Objectives")
    S:Color("Objective text", CGet(cref, "objective"), CSet(cref, "objective"))
    S:Color("Finished objective", CGet(cref, "objectiveDone"), CSet(cref, "objectiveDone"),
        false, "Failed objectives and running-out timers keep Blizzard's red.")
    S = L:Section("Quest Icons")
    S:Toggle("Show quest buttons", Get(pref, "show"), Set(pref, "show"),
        "Blizzard's round quest buttons left of the titles (click to focus, shows completion).")
    S:DependsOn(S:Slider("Quest button scale", 0.5, 1.2, 0.05, Get(pref, "scale"), Set(pref, "scale"), nil, W.PCT),
        function() return pref().show end)
    S:DependsOn(S:Toggle("Quest type icons", Get(ref, "typeIcons"), Set(ref, "typeIcons"),
        "While the quest buttons are hidden: campaign, important, legendary, recurring and meta quests get a small icon."),
        function() return not pref().show end)
end

function B.Bars(L)
    local bref, iref = Ref("bars"), Ref("itemButtons")
    local S = L:Section("Progress & Timer Bars")
    S:Toggle("Restyle bars", Get(bref, "style"), Set(bref, "style"), "Flat bars with a pixel border. Off = Blizzard's bars.")
    local function styled() return bref().style end
    S:DependAll(styled,
        S:Dropdown("Texture", StatusbarItems, Get(bref, "texture"), Set(bref, "texture")),
        S:Dropdown("Progress color", COLOR_MODE, Get(bref, "color"), Set(bref, "color")))
    S:DependsOn(S:Color("Custom progress color", CGet(bref, "custom"), CSet(bref, "custom"), false, "Used with \"Custom color\"."),
        function() return styled() and bref().color == "custom" end)
    S:DependAll(styled,
        S:Color("Timer color", CGet(bref, "timer"), CSet(bref, "timer")),
        S:Color("Background", CGet(bref, "bg"), CSet(bref, "bg"), true),
        S:Slider("Border", 0, 3, 1, Get(bref, "border"), Set(bref, "border"), "In physical pixels (0 = none).", W.PX))
    S = L:Section("Quest Item Buttons")
    S:Toggle("Restyle item buttons", Get(iref, "style"), Set(iref, "style"),
        "Cropped icon with a pixel border instead of Blizzard's round frame.")
end

function B.Background(L)
    local ref = Ref("background")
    local S = L:Section("Background")
    S:Toggle("Show background", Get(ref, "show"), Set(ref, "show"),
        "A flat panel behind the tracker (replaces Blizzard's Edit Mode opacity background while on).")
    local function shown() return ref().show end
    S:DependAll(shown,
        S:Color("Color", CGet(ref, "color"), CSet(ref, "color"), true),
        S:Slider("Border", 0, 3, 1, Get(ref, "border"), Set(ref, "border"), "In physical pixels (0 = none).", W.PX))
    S:DependsOn(S:Color("Border color", CGet(ref, "borderColor"), CSet(ref, "borderColor"), true),
        function() return shown() and (ref().border or 0) > 0 end)
    S:DependsOn(S:Toggle("Accent line on top", Get(ref, "accentLine"), Set(ref, "accentLine")), shown)
end

-------------------------------------------------------------------------------
-- Texts
-------------------------------------------------------------------------------
local function TextSection(L, key, title, tip)
    local ref = Ref("texts", key)
    local S = L:Section(title)
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font"),
        "Global font = the theme font (Global Settings > Theme).")
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline"),
        "Global outline = the theme outline.")
    S:Slider("Font size", 8, 24, 1, Get(ref, "size"), Set(ref, "size"))
    if tip then Note(S, tip) end
end

function B.Texts(L)
    TextSection(L, "header", "Section Headers")
    TextSection(L, "title", "Quest Titles", "New quests may overlap for a moment after a size change until Blizzard lays the tracker out again.")
    TextSection(L, "objective", "Objectives")
    TextSection(L, "bar", "Bar Texts")
end

-------------------------------------------------------------------------------
-- Visibility
-------------------------------------------------------------------------------
-- third field: client feature the rule needs (GUI:HasFeature, always true on Retail)
local TRACKER_RULES = {
    { "mythicPlus", "Mythic+ keys", "mplus" }, { "mythicDungeon", "Mythic dungeons" }, { "heroicDungeon", "Heroic dungeons" },
    { "normalDungeon", "Normal dungeons" }, { "followerDungeon", "Follower dungeons" }, { "delve", "Delves", "delves" },
    { "raid", "Raids" }, { "pvp", "Battlegrounds" }, { "arena", "Arenas" },
}

function B.Visibility(L)
    local ref = Ref("visibility")
    local S = L:Section("Visibility")
    S:Dropdown("Show the tracker", VIS_MODE, Get(ref, "mode"), Set(ref, "mode", Vis),
        "Only the opacity changes (taint-free, works in combat). While hidden, the tracker does not take clicks.")
    S:Dropdown("Hide during boss fights", ENCOUNTER, Get(ref, "encounter"), Set(ref, "encounter", Vis),
        "From the boss pull until the encounter ends.")
    Note(S, "The tracker always shows while GravityUI's or Blizzard's Edit Mode is open.")

    -- shared with Quality of Life > Autohide (one rule set for the tracker);
    -- "Mythic+ keys" also drives the Mythic+ timer's key fade, so there is
    -- only one switch for Mythic+
    local Q = GUI:GetModule("QualityOfLife")
    local MP = GUI:GetModule("MythicPlus")
    local hasMP = MP and MP:IsSupported() and MP.DB and MP.Refresh
    if Q and Q.AH and Q.Set then
        S = L:Section("Hide in Instances")
        local function TRef() return Q:AH().tracker end
        local function active() return Q:IsEnabled() end
        local function rule() return active() and not TRef().always end
        S:DependsOn(S:Toggle("Always hidden", function() return TRef().always end,
            function(v) Q:Set(TRef(), "always", v and true or false, "tracker") end,
            "Hides the tracker everywhere, not only in the instances below."), active)
        for _, r in ipairs(TRACKER_RULES) do
            local key = r[1]
            if not r[3] or GUI:HasFeature(r[3]) then
                if key == "mythicPlus" and hasMP then
                    -- no dependency: the Mythic+ timer's fade works without Quality of Life
                    S:Toggle(r[2], function() return TRef().mythicPlus or MP:DB().hideTracker end,
                        function(v)
                            v = v and true or false
                            MP:DB().hideTracker = v
                            Q:Set(TRef(), "mythicPlus", v, "tracker")
                            MP:Refresh()
                        end,
                        "Hidden in Mythic+ dungeons and while a key runs (this is also the Mythic+ timer's tracker fade).")
                else
                    S:DependsOn(S:Toggle(r[2], function() return TRef()[key] end,
                        function(v) Q:Set(TRef(), key, v and true or false, "tracker") end), rule)
                end
            end
        end
        Note(S, "These rules need the Quality of Life module enabled. Hiding only changes the opacity: taint-free, "
            .. "also in combat, and a hidden tracker does not take clicks.")
    elseif hasMP then
        S = L:Section("Mythic+")
        S:Toggle("Fade during keys", function() return MP:DB().hideTracker end,
            function(v) MP:DB().hideTracker = v and true or false; MP:Refresh() end,
            "The Mythic+ timer fades the tracker while a key runs (needs the Mythic+ module and its timer enabled).")
    end
end

-------------------------------------------------------------------------------
-- Extras
-------------------------------------------------------------------------------
-- key capture button: click, then press a key (Esc cancels, right-click clears)
local function KeyButton(S, ref)
    local btn
    local function Label()
        local k = ref().key
        btn.text:SetText(btn.capturing and "Press a key..." or ((k and k ~= "") and k or "Not bound"))
    end
    local function Stop()
        btn.capturing = false
        btn:EnableKeyboard(false)
        btn:SetScript("OnKeyDown", nil)
        Label()
    end
    btn = W:Button(S, "", 160, W.CONTROL_H, function(self, mouse)
        if mouse == "RightButton" then
            ref().key = ""
            Stop()
            QT:Refresh()
            GUI:NotifySettingsChanged()
            return
        end
        if InCombatLockdown() then return end
        self.capturing = true
        Label()
        self:EnableKeyboard(true)
        self:SetScript("OnKeyDown", function(b, key)
            if key == "ESCAPE" then Stop() return end
            local name = QT.KeyName(key)
            if not name then return end
            ref().key = name
            Stop()
            QT:Refresh()
            GUI:NotifySettingsChanged()
            b:EnableKeyboard(false)
        end)
    end)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:HookScript("OnHide", function() if btn.capturing then Stop() end end)
    function btn:Refresh() if not self.capturing then Label() end end
    Label()
    return btn
end

function B.Extras(L)
    local sref, lref, kref = Ref("sounds"), Ref("links"), Ref("itemKey")
    local S = L:Section("Sounds")
    local function Sound(k) return function() local v = sref()[k] return v and v ~= "None" end end
    S:Dropdown("Objective finished", SoundItems, Get(sref, "objective"), Set(sref, "objective"))
    S:DependsOn(S:Button(nil, "Test", function() QT:TestSound("objective") end), Sound("objective"))
    S:Dropdown("Quest ready to turn in", SoundItems, Get(sref, "quest"), Set(sref, "quest"))
    S:DependsOn(S:Button(nil, "Test", function() QT:TestSound("quest") end), Sound("quest"))
    Note(S, "Played on the Master channel when one of your quests finishes an objective or becomes ready to turn in.")

    S = L:Section("Wowhead Links")
    S:Toggle("Wowhead link in quest menu", Get(lref, "enabled"), Set(lref, "enabled"),
        "Right-click a quest title in the tracker: \"Wowhead link\" opens the quest URL in a copy box.")
    S:DependAll(Get(lref, "enabled"),
        S:Toggle("Use your game language", Get(lref, "locale"), Set(lref, "locale"), "e.g. wowhead.com/de/quest=..."),
        S:Toggle("Jump to comments", Get(lref, "comments"), Set(lref, "comments")))

    S = L:Section("Quest Item Key")
    S:Toggle("Enable quest item key", Get(kref, "enabled"), Set(kref, "enabled"),
        "One key that uses the quest item of your focused quest, otherwise of the nearest tracked quest.")
    S:DependsOn(S:Custom("Key", KeyButton(S, kref), false, "Click, then press a key (with Shift / Ctrl / Alt if wanted). Esc cancels, right-click clears."),
        Get(kref, "enabled"))
    Note(S, "The key is only bound while you have a usable quest item and is changed out of combat; it overrides "
        .. "a normal binding on the same key while active.")
end

-------------------------------------------------------------------------------
-- Tabs
-------------------------------------------------------------------------------
-- Edit Mode panel tabs of the Quest Tracker element ("Position" is added by the panel)
function O.EditTabs()
    return {
        { key = "size", label = "Size", build = Tab(B.Size) },
        { key = "style", label = "Style", build = Tab(B.Headers, B.Quests, B.Bars, B.Background) },
        { key = "texts", label = "Texts", build = Tab(B.Texts) },
        { key = "visibility", label = "Visibility", build = Tab(B.Visibility) },
    }
end

GUI.Options:RegisterPage({
    key = "questtracker", label = "Quest Tracker", order = 52, group = "Modules",
    module = "QuestTracker",
    desc = "Restyles Blizzard's objective tracker and adds positioning, visibility rules and quest extras.",
    keywords = "quest tracker objective objectives tracker quests campaign world quest bonus scenario header divider "
        .. "focus super tracked progress bar timer item button poi wowhead sound visibility combat mouseover",
    tabs = {
        { key = "general", label = "General", build = Tab(B.General, B.Size) },
        { key = "style", label = "Style", build = Tab(B.Headers, B.Quests, B.Bars, B.Background) },
        { key = "texts", label = "Texts", build = Tab(B.Texts) },
        { key = "visibility", label = "Visibility", build = Tab(B.Visibility) },
        { key = "extras", label = "Extras", build = Tab(B.Extras) },
    },
})
