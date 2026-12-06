-------------------------------------------------------------------------------
-- GravityUI - AFK Screen options
-- Tabs: General | Appearance | Text & Time | Notifications (Settings | Events)
-- Getters resolve the profile tables lazily (profile switches / section
-- resets keep working); every setter applies live while the screen (or its
-- preview) is shown.
-------------------------------------------------------------------------------
local _, GUI = ...
local A = GUI:GetModule("AFKScreen")
if not A then return end

local W = GUI.Widgets
local T = GUI.Theme

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local DIRECTION = Items({ { "LEFT", "Left" }, { "RIGHT", "Right" }, { "RANDOM", "Random" } })
local COLOR_MODE = Items({ { "class", "Class color" }, { "accent", "Theme accent color" }, { "custom", "Custom color" } })
local ANIMATION = Items({ { 0, "Stand" }, { 4, "Walk" }, { 5, "Run" }, { 69, "Dance" } })
local TIME_FORMAT = Items({ { "24H", "24-hour" }, { "12H", "12-hour" }, { "12H_SHORT", "12-hour (no leading 0)" } })
local POSITION = Items({ { "TOPLEFT", "Top left" }, { "TOP", "Top center" }, { "TOPRIGHT", "Top right" } })
local CHANNEL = Items({ { "Master", "Master" }, { "SFX", "Sound effects" }, { "Dialog", "Dialog" }, { "Music", "Music" },
                        { "Ambience", "Ambience" } })

local function SoundItems()
    local out = { { value = "None", text = "None" } }
    for _, it in ipairs(W:MediaItems("sound")) do out[#out + 1] = it end
    return out
end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local function Ref(...)
    local path = { ... }
    return function()
        local t = GUI.db.profile.afkscreen
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end
local function R() A:Refresh() end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k) return function(v) ref()[k] = v; R() end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1 } return c[1], c[2], c[3] end end
local function CSet(ref, k) return function(r, g, b) ref()[k] = { r, g, b }; R() end end

-- enable state follows fn() (dependent rows)
local function Dep(ctrl, fn)
    local base = ctrl.Refresh
    function ctrl:Refresh()
        if base then base(self) end
        W:SetEnabled(self, fn() and true or false)
    end
    ctrl:Refresh()
    return ctrl
end

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

local function Tab(...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        if not A:IsEnabled() then
            L:Text("|cffff5555The AFK Screen module is disabled.|r Use the power button next to \"AFK Screen\" in the sidebar.")
        end
        for _, fn in ipairs(parts) do fn(L) end
        return L
    end
end

local B = {}
A.OptionBuilders = B

-------------------------------------------------------------------------------
-- General
-------------------------------------------------------------------------------
function B.General(L)
    local r = Ref()
    local S = L:Section("AFK Screen")
    Note(S, "Replaces the interface with a cinematic character view while you are away from the keyboard. "
        .. "Any key or mouse click brings the interface back. Events that happened meanwhile are listed on the screen "
        .. "(see Notifications).")
    Dep(S:Button(nil, "Preview AFK screen", function() A:StartPreview() end, "primary",
        "Shows the AFK screen with sample notifications without being away. Click or press Escape to close it."),
        function() return A:IsEnabled() end)
    S:Toggle("Clear AFK flag on return", Get(r, "clearAfkFlag"), Set(r, "clearAfkFlag"),
        "Leaving the screen by click or key also removes your <AFK> flag (moving removes it anyway).")

    S = L:Section("Activation")
    S:Toggle("Prevent in auction house / professions", Get(r, "preventInAh"), Set(r, "preventInAh"),
        "No AFK screen while the auction house, a profession or crafting orders are open.")
    S:Toggle("Not in battlegrounds / arenas", Get(r, "notInPvP"), Set(r, "notInPvP"))
    S:Toggle("Not in dungeons / raids", Get(r, "notInInstances"), Set(r, "notInInstances"),
        GUI.isForever and "Also covers scenarios." or "Also covers scenarios and delves.")
    S:Toggle("Not on flight paths", Get(r, "notOnTaxi"), Set(r, "notOnTaxi"),
        "Taking a flight path while away keeps the interface visible.")
    S:Toggle("Not in vehicles", Get(r, "notInVehicle"), Set(r, "notInVehicle"))
    S:Skip()
    Note(S, "The AFK screen never starts in combat, during a boss encounter or a cinematic, and closes at once when combat "
        .. "starts. When the reason goes away while you are still away, it comes back by itself.")

    local c = Ref("camera")
    S = L:Section("Cinematic Camera")
    S:Toggle("Rotate the camera", Get(c, "rotate"), Set(c, "rotate"))
    Dep(S:Slider("Turn speed", 1, 10, 1, Get(c, "speed"), Set(c, "speed"), "Degrees per second."), Get(c, "rotate"))
    Dep(S:Dropdown("Rotation direction", DIRECTION, Get(c, "direction"), Set(c, "direction")), Get(c, "rotate"))
end

-------------------------------------------------------------------------------
-- Appearance
-------------------------------------------------------------------------------
function B.Appearance(L)
    local r = Ref()
    local S = L:Section("Colors")
    S:Dropdown("Color (border, name, clock, timer)", COLOR_MODE, Get(r, "colorMode"), Set(r, "colorMode"),
        "Class color, the theme accent color (Global Settings > Theme) or your own color.")
    Dep(S:Color("Custom color", CGet(r, "color"), CSet(r, "color")), function() return Ref()().colorMode == "custom" end)

    S = L:Section("Layout")
    S:Slider("Darken the world", 0, 1, 0.05, Get(r, "dim"), Set(r, "dim"), "0 = no darkening, 1 = black.", "%.2f")
    S:Slider("Panel height", 50, 200, 1, Get(r, "panelHeight"), Set(r, "panelHeight"))
    S:Slider("Border size", 0, 6, 1, Get(r, "borderSize"), Set(r, "borderSize"), "Physical pixels, 0 = no border.")
    S:Toggle("GravityUI logo", Get(r, "logo"), Set(r, "logo"))
    S:Toggle("Return hint", Get(r, "hint"), Set(r, "hint"), "The \"click or press a key\" line above the panel.")

    local f = Ref("font")
    S = L:Section("Font")
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(f, "font"), Set(f, "font"),
        "Global font = the theme font (Global Settings > Theme).")
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(f, "outline"), Set(f, "outline"))
    S:Slider("Text size", 0.5, 2, 0.05, Get(r, "textScale"), Set(r, "textScale"),
        "Scales every text of the panel (name 36, clock 36, timer 24, title / guild 20 at 100%).", "%.2f")

    local m = Ref("model")
    S = L:Section("Character Model")
    S:Toggle("Show character model", Get(m, "show"), Set(m, "show"))
    Dep(S:Dropdown("Display animation", ANIMATION, Get(m, "animation"), Set(m, "animation")), Get(m, "show"))
    Dep(S:Slider("Model size", 0.5, 1.5, 0.05, Get(m, "scale"), Set(m, "scale"), nil, "%.2f"), Get(m, "show"))
end

-------------------------------------------------------------------------------
-- Text & Time
-------------------------------------------------------------------------------
function B.TextTime(L)
    local i = Ref("info")
    local S = L:Section("Text & Information")
    S:Toggle("Show character title", Get(i, "title"), Set(i, "title"))
    S:Toggle("Show guild name", Get(i, "guild"), Set(i, "guild"))
    Dep(S:Toggle("Show guild brackets (< >)", Get(i, "brackets"), Set(i, "brackets")), Get(i, "guild"))
    Dep(S:Toggle("Show guild rank", Get(i, "rank"), Set(i, "rank")), Get(i, "guild"))
    if not GUI.isForever then   -- Forever: no realms
        S:Toggle("Show realm", Get(i, "realm"), Set(i, "realm"))
    end

    local t = Ref("time")
    S = L:Section("Time & Timer")
    S:Toggle("Show current time", Get(t, "clock"), Set(t, "clock"))
    Dep(S:Dropdown("Time format", TIME_FORMAT, Get(t, "format"), Set(t, "format")), Get(t, "clock"))
    Dep(S:Toggle("Show AM / PM", Get(t, "ampm"), Set(t, "ampm")),
        function() local v = t() return v.clock and v.format ~= "24H" end)
    Dep(S:Toggle("Local time", Get(t, "localTime"), Set(t, "localTime"),
        "Your computer's time instead of the realm time (also used for the notification times)."), Get(t, "clock"))
    S:Toggle("Show AFK duration", Get(t, "timer"), Set(t, "timer"))
    Dep(S:Toggle("Display timer seconds", Get(t, "seconds"), Set(t, "seconds")), Get(t, "timer"))
end

-------------------------------------------------------------------------------
-- Notifications
-------------------------------------------------------------------------------
function B.NotifySettings(L)
    local n = Ref("notify")
    local on = Get(n, "enabled")
    local S = L:Section("Notifications")
    Note(S, "While the AFK screen is shown, whispers, queue pops, invites, ready checks, summons and more are listed on it "
        .. "with time and text. Each event can be switched off and get its own sound or taskbar flash under Events.")
    S:Toggle("Show notifications", on, Set(n, "enabled"))
    S:Toggle("Summary in chat on return", Get(n, "summary"), Set(n, "summary"),
        "Prints a short list of the events you missed when you leave the AFK screen.")

    S = L:Section("Events that need an answer")
    S:Toggle("Close the AFK screen", Get(n, "autoClose"), Set(n, "autoClose"),
        "Queue pops, invites, ready checks, summons, resurrections and role checks close the AFK screen so you can answer "
        .. "in Blizzard's dialog. Off: the interface is shown below the AFK screen and Blizzard's dialog stays usable on top; "
        .. "the full AFK screen returns when the dialog is gone.")
    S:Skip()
    Note(S, "This also applies when the notification of such an event is switched off. The AFK screen never accepts or "
        .. "declines anything itself.")

    S = L:Section("List")
    Dep(S:Dropdown("Position", POSITION, Get(n, "position"), Set(n, "position")), on)
    Dep(S:Slider("Width", 240, 700, 10, Get(n, "width"), Set(n, "width")), on)
    Dep(S:Slider("Visible entries", 3, 15, 1, Get(n, "maxRows"), Set(n, "maxRows"), "Older entries are counted below the list."), on)
    Dep(S:Slider("Font size", 9, 20, 1, Get(n, "fontSize"), Set(n, "fontSize")), on)
    Dep(S:Dropdown("Sound channel", CHANNEL, Get(n, "channel"), Set(n, "channel")), on)
end

function B.NotifyEvents(L)
    local N = A.Notify
    for _, def in ipairs(N.EVENTS) do
        local e = Ref("notify", "events", def.key)
        local S = L:Section(def.label)
        local enabled = Get(e, "enabled")
        S:Toggle("Show", enabled, Set(e, "enabled"), def.desc)
        Dep(S:Toggle("Flash the taskbar icon", Get(e, "flash"), Set(e, "flash"),
            "Makes the game's taskbar icon blink while the game is in the background."), enabled)
        Dep(S:Dropdown("Sound", SoundItems, Get(e, "sound"), Set(e, "sound")), enabled)
        Dep(S:Button(nil, "Test sound", function() N:TestSound(def.key) end),
            function() local v = e() return v.enabled and v.sound ~= "None" end)
    end
end

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
GUI.Options:RegisterPage({
    key = "afkscreen", label = "AFK Screen", order = 64, group = "Modules",
    module = "AFKScreen",
    desc = "Cinematic character view while you are away, with notifications of whispers, queue pops, invites and more.",
    keywords = "afk away keyboard screen idle cinematic camera rotate model notifications whisper queue ready check "
        .. "summon resurrect invite premade applicant duel trade guild flash sound summary",
    tabs = {
        { key = "general", label = "General", build = Tab(B.General) },
        { key = "appearance", label = "Appearance", build = Tab(B.Appearance) },
        { key = "text", label = "Text & Time", build = Tab(B.TextTime) },
        { key = "notify", label = "Notifications", subtabs = {
            { key = "settings", label = "Settings", build = Tab(B.NotifySettings) },
            { key = "events", label = "Events", build = Tab(B.NotifyEvents) },
        } },
    },
})
