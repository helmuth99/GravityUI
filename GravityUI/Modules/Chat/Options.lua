-------------------------------------------------------------------------------
-- GravityUI - Chat options
-- Tabs: General | Tabs | Messages | Edit Box | Extras (chat bubbles: UI Styling)
-- The same section builders feed the Edit Mode panel of the Chat element
-- (CH.Options.EditTabs), so both always edit the same values. Getters
-- resolve the profile table lazily; every setter applies live.
-------------------------------------------------------------------------------
local _, GUI = ...
local CH = GUI:GetModule("Chat")
if not CH then return end

local W = GUI.Widgets
local T = GUI.Theme

local O = {}
CH.Options = O

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local COLOR_MODE = Items({ { "accent", "Theme accent" }, { "class", "Class color" }, { "custom", "Custom color" } })
local BORDER_MODE = Items({ { "match", "Same as background" }, { "accent", "Theme accent" }, { "custom", "Custom color" } })
local TAB_STYLE = Items({ { "modern", "Modern GUI design" }, { "button", "Boxed buttons" }, { "blizzard", "Blizzard tabs" } })
local LINE_POS = Items({ { "top", "Top" }, { "bottom", "Bottom" } })
local ACTIVE_TEXT = Items({ { "auto", "Automatic" }, { "white", "White" }, { "color", "Active color" } })
local COPY_MODE = Items({ { "always", "Always show" }, { "hover", "Show on hover" }, { "disabled", "Disabled" } })
local CLASS_MODE = Items({ { "blizzard", "Blizzard setting" }, { "all", "In every channel" }, { "none", "Never" } })
local SIDE = Items({ { "right", "Right of the chat" }, { "left", "Left of the chat" } })

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local function Ref(...)
    local path = { ... }
    return function()
        local t = GUI.db.profile.chat
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end
local function R() CH:Refresh() end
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
-- the alpha part of a color as its own slider
local function AGet(ref, k) return function() local c = ref()[k] return type(c) == "table" and (c[4] or 1) or 1 end end
local function ASet(ref, k) return function(v)
    local c = ref()[k]
    if type(c) ~= "table" then c = { 0, 0, 0 } ref()[k] = c end
    c[4] = v
    R()
end end

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

local function SoundItems()
    local out = { { value = "None", text = "Blizzard sound" } }
    for _, it in ipairs(W:MediaItems("sound")) do out[#out + 1] = it end
    return out
end

local function TextSection(L, ref, title, sizeMin, sizeMax, sizeTip)
    local S = L:Section(title)
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font"),
        "Global font = the theme font (Global Settings > Theme).")
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline"),
        "Global outline = the theme outline.")
    S:Slider("Font size", sizeMin, sizeMax, 1, Get(ref, "size"), Set(ref, "size"), sizeTip)
    return S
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
    local S = L:Section("Chat")
    if CH:Blocked() then
        Note(S, "|cffff5555" .. CH.V1_NOTE .. "|r")
    end
    S:Toggle("Hide chat buttons", Get(Ref("buttons"), "hide"), Set(Ref("buttons"), "hide"),
        "Blizzard's side buttons (chat menu, channels, voice, text to speech, social), the scroll bar and the dock's "
        .. "overflow arrow. They stay where they are, just invisible and click-through.")
    S:Toggle("Unclamp chat", Get(Ref(), "unclamp"), Set(Ref(), "unclamp"),
        "Chat windows may be moved partly past the screen edges (off-screen).")
    Note(S, "Blizzard keeps every chat function (channels, whisper tabs, docking, the tab menus); GravityUI draws the look. "
        .. "Window settings like channels, colors and the font size of a window stay in Blizzard's tab menu.")
end

function B.Box(L)
    local ref = Ref("background")
    local S = L:Section("Chat Background")
    local function on() return ref().show ~= false end
    local function border() return on() and (ref().border or 0) > 0 end
    S:Toggle("Chat background texture", Get(ref, "show"), Set(ref, "show"), "A flat box behind every chat window.")
    S:DependAll(on,
        S:Slider("Background opacity", 0, 1, 0.05, AGet(ref, "color"), ASet(ref, "color"), nil, W.PCT),
        S:Color("Background color", CGet(ref, "color"), CSet(ref, "color")),
        S:Toggle("Reach behind the tabs", Get(ref, "behindTabs"), Set(ref, "behindTabs"),
            "The box starts at the top of the tab row, so tabs sit inside the chat box."),
        S:Slider("Border", 0, 4, 1, Get(ref, "border"), Set(ref, "border"), "In physical pixels (0 = none).", W.PX))
    S:DependsOn(S:Dropdown("Border color", BORDER_MODE, Get(ref, "borderMode"), Set(ref, "borderMode")), border)
    S:DependsOn(S:Color("Custom border color", CGet(ref, "borderColor"), CSet(ref, "borderColor"), true,
        "Used with \"Custom color\"."), function() return border() and ref().borderMode == "custom" end)
end

function B.ChatText(L)
    local ref = Ref("text")
    local S = TextSection(L, ref, "Chat Text", 0, 32, "0 = the size set per window in Blizzard's tab menu. "
        .. "Any other value is stored for every window the way Blizzard's font size menu does.")
    S:Toggle("Text shadow", Get(ref, "shadow"), Set(ref, "shadow"), "Off = flat text (outline only).")
end

function B.Size(L)
    local ref = Ref()
    local S = L:Section("Position & Size")
    S:Toggle("Move with GravityUI Edit Mode", Get(ref, "move"), function(v) CH:SetMoveEnabled(v) end,
        "On: the main chat window follows its GravityUI Edit Mode element (snapping, anchoring, pixel nudging). "
        .. "Off: Blizzard's Edit Mode places it.")
    S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end, nil,
        "GravityUI's Edit Mode. The Chat element appears while \"Move with GravityUI Edit Mode\" is on.")
    S:Slider("Width", 0, 1200, 1, Get(ref, "width"), function(v) CH:SetChatSize(v, nil) end,
        "0 (Auto) = Blizzard's Edit Mode width.", W.AUTO_PX)
    S:Slider("Height", 0, 800, 1, Get(ref, "height"), function(v) CH:SetChatSize(nil, v) end,
        "0 (Auto) = Blizzard's Edit Mode height.", W.AUTO_PX)
    Note(S, "Width and height apply while the window moves with GravityUI's Edit Mode. The window is re-anchored out of "
        .. "combat, one frame after Blizzard placed it; docked windows follow the main window. Turning moving off returns "
        .. "the window to its Blizzard Edit Mode position and size.")
end

-------------------------------------------------------------------------------
-- Tabs
-------------------------------------------------------------------------------
function B.TabStyle(L)
    local ref = Ref("tabs")
    local S = L:Section("Chat Tabs")
    local function skinned() return (ref().style or "modern") ~= "blizzard" end
    S:Dropdown("Tab style", TAB_STYLE, Get(ref, "style"), Set(ref, "style"),
        "Modern GUI design: flat dark tabs with an accent line over the active tab. Boxed buttons: framed tabs, the "
        .. "active one bordered. Blizzard tabs: no tab skin.")
    S:DependsOn(S:Dropdown("Active tab color", COLOR_MODE, Get(ref, "activeColor"), Set(ref, "activeColor"),
        "Accent line (modern) / border and text (boxed) of the active tab."), skinned)
    S:DependsOn(S:Color("Custom active color", CGet(ref, "custom"), CSet(ref, "custom"), false,
        "Used with \"Custom color\"."), function() return skinned() and ref().activeColor == "custom" end)
    S:DependAll(skinned,
        S:Slider("Active tab opacity", 0, 1, 0.05, Get(ref, "activeAlpha"), Set(ref, "activeAlpha"), nil, W.PCT),
        S:Slider("Inactive tab opacity", 0, 1, 0.05, Get(ref, "inactiveAlpha"), Set(ref, "inactiveAlpha"), nil, W.PCT))
    S:DependsOn(S:Toggle("Active tab box & border", function() return not ref().noBox end,
        function(v) ref().noBox = not v; R() end,
        "Boxed buttons: the active tab gets a filled box with a border. Off: it gets the plain base of the inactive "
        .. "ones, no border."), function() return ref().style == "button" and not ref().noBackground end)
    S:DependsOn(S:Toggle("Tab backgrounds", function() return not ref().noBackground end,
        function(v) ref().noBackground = not v; R() end,
        "Off: no tab backgrounds at all, only the tab texts (and the accent line)."), skinned)
end

function B.TabLook(L)
    local ref, lref = Ref("tabs"), Ref("tabs", "line")
    local S = L:Section("Modern Design")
    local function modern() return (ref().style or "modern") == "modern" end
    local function line() return modern() and lref().show ~= false end
    S:DependsOn(S:Color("Tab background", CGet(ref, "bg"), CSet(ref, "bg")),
        function() return modern() and not ref().noBackground end)
    S:DependsOn(S:Toggle("Accent line", Get(lref, "show"), Set(lref, "show")), modern)
    S:DependAll(line,
        S:Slider("Line thickness", 1, 5, 1, Get(lref, "size"), Set(lref, "size"), "In physical pixels.", W.PX),
        S:Dropdown("Line position", LINE_POS, Get(lref, "position"), Set(lref, "position")))
    S:DependsOn(S:Dropdown("Active tab text", ACTIVE_TEXT, Get(ref, "activeText"), Set(ref, "activeText"),
        "Automatic: white in the modern design, the active color on boxed buttons."),
        function() return (ref().style or "modern") ~= "blizzard" end)
    S:DependsOn(S:Color("Inactive tab text", CGet(ref, "inactiveText"), CSet(ref, "inactiveText")), modern)
end

function B.TabBehaviour(L)
    local ref = Ref("tabs")
    local S = L:Section("Behavior")
    S:Toggle("Auto hide chat tabs", Get(ref, "autoHide"), Set(ref, "autoHide"),
        "Tabs fade out and show again while the mouse is over the chat.")
    S:Toggle("Blink tabs on new message", function() return not ref().noFlash end,
        function(v) ref().noFlash = not v; R() end,
        "Unread marker on tabs with new messages (Blizzard's own blinking is never shown on docked tabs).")
    S:Slider("Tab spacing", 0, 6, 1, Get(ref, "gap"), Set(ref, "gap"), "Space between the docked tabs.", W.PX)
    Note(S, "Docked tabs sit compact and left aligned on the chat box. Click, drag, right-click and docking stay "
        .. "Blizzard's: GravityUI only places Blizzard's (invisible) tabs under its own tab faces. Floating windows keep "
        .. "their own tab, drawn the same way.")
end

function B.TabText(L)
    TextSection(L, Ref("tabs", "font"), "Tab Text", 8, 20)
end

-------------------------------------------------------------------------------
-- Messages
-------------------------------------------------------------------------------
function B.Timestamps(L)
    local ref = Ref("timestamps")
    local S = L:Section("Timestamps")
    S:Toggle("Show timestamps", Get(ref, "enabled"), Set(ref, "enabled"),
        "Uses Blizzard's timestamp setting with a colored format. Off returns Blizzard's own setting.")
    S:DependAll(Get(ref, "enabled"),
        S:Dropdown("Format", CH.TIME_FORMATS, Get(ref, "format"), Set(ref, "format")),
        S:Dropdown("Style", CH.TIME_STYLES, Get(ref, "style"), Set(ref, "style")),
        S:Color("Timestamp color", CGet(ref, "color"), CSet(ref, "color")))
    Note(S, "Blizzard adds the timestamp itself, so it also shows on lines hidden from addons during encounters. "
        .. "Picking a timestamp option in Blizzard's settings replaces the GravityUI format until the next change here.")
end

function B.Links(L)
    local ref = Ref("urls")
    local S = L:Section("URL Detection")
    S:Toggle("Make URLs clickable", Get(ref, "enabled"), Set(ref, "enabled"),
        "Web addresses (https://..., www....) become links; click one to copy it.")
    S:DependsOn(S:Color("Link color", CGet(ref, "color"), CSet(ref, "color")), Get(ref, "enabled"))
    S:Toggle("Link tooltips on mouseover", Get(Ref(), "linkTooltips"), Set(Ref(), "linkTooltips"),
        "Item, spell, achievement, quest and currency links show their tooltip while the mouse is over them.")
end

function B.Channels(L)
    local ref, nref = Ref("channels"), Ref("names")
    local S = L:Section("Channels & Names")
    S:Toggle("Short channel names", Get(ref, "short"), Set(ref, "short"),
        "[Party] > [P], [Guild] > [G], [Raid] > [R], [2. Trade - City] > [2] ...")
    S:Toggle("Channel letters instead of numbers", Get(ref, "letters"), Set(ref, "letters"),
        "Numbered channels show their initials: Trade > [T], LookingForGroup > [LFG].")
    S:Dropdown("Class colored names", CLASS_MODE, Get(nref, "classColor"), Set(nref, "classColor"),
        "Sender names in class colors. Blizzard setting = as set per channel in Blizzard's chat settings.")
    S:Toggle("Color names in messages", Get(nref, "inMessages"), Set(nref, "inMessages"),
        "Names of your group members inside say, yell, party, raid and instance messages get their class color.")
    Note(S, "Short names change the finished line afterwards: lines that are hidden from addons (chat restrictions during "
        .. "encounters, Mythic+ and PvP) and whispers keep Blizzard's names, and lines arriving during those "
        .. "restrictions stay long.")
end

function B.Flow(L)
    local fref, jref = Ref("fade"), Ref("jump")
    local S = L:Section("Message Fade")
    S:Toggle("Fade messages after inactivity", Get(fref, "enabled"), Set(fref, "enabled"),
        "Off: messages stay visible.")
    S:DependsOn(S:Slider("Fade delay", 5, 300, 5, Get(fref, "delay"), Set(fref, "delay"), nil, W.SECS),
        Get(fref, "enabled"))
    S = L:Section("Auto Jump Down")
    S:Toggle("Jump to bottom after inactivity", Get(jref, "enabled"), Set(jref, "enabled"),
        "A scrolled-up window jumps back to the newest message (not while the mouse is over it).")
    S:DependsOn(S:Slider("Delay", 3, 60, 1, Get(jref, "delay"), Set(jref, "delay"), nil, W.SECS),
        Get(jref, "enabled"))
end

-------------------------------------------------------------------------------
-- Edit Box
-------------------------------------------------------------------------------
function B.EditBox(L)
    local ref = Ref("editBox")
    local S = L:Section("Input Box")
    local function on() return ref().skin ~= false end
    local function border() return on() and (ref().border or 0) > 0 end
    S:Toggle("Input box background texture", Get(ref, "skin"), Set(ref, "skin"),
        "Flat box instead of Blizzard's input box art.")
    S:DependAll(on,
        S:Slider("Background opacity", 0, 1, 0.05, AGet(ref, "color"), ASet(ref, "color"), nil, W.PCT),
        S:Color("Background color", CGet(ref, "color"), CSet(ref, "color")),
        S:Slider("Border", 0, 4, 1, Get(ref, "border"), Set(ref, "border"), "In physical pixels (0 = none).", W.PX))
    S:DependsOn(S:Dropdown("Border color", BORDER_MODE, Get(ref, "borderMode"), Set(ref, "borderMode")), border)
    S:DependsOn(S:Color("Custom border color", CGet(ref, "borderColor"), CSet(ref, "borderColor"), true,
        "Used with \"Custom color\"."), function() return border() and ref().borderMode == "custom" end)
    S = L:Section("Position & Typing")
    S:Toggle("Position input box at top", Get(ref, "top"), Set(ref, "top"), "Above the chat window instead of below.")
    S:Slider("Width", 0, 1000, 5, Get(ref, "width"), Set(ref, "width"), "0 = automatic: as wide as the chat box.", W.PX)
    S:Slider("Height", 10, 60, 1, Get(ref, "height"), Set(ref, "height"), nil, W.PX)
    S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x"), nil, W.PX)
    S:Slider("Offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y"), nil, W.PX)
    S:Toggle("Arrow keys browse sent lines", Get(ref, "arrows"), Set(ref, "arrows"),
        "Up / Down recall the lines you sent. Secure commands (/cast, /ping ...) and recall during encounters / Mythic+ stay on Alt+Up / Down. Off = Alt+Up / Down like Blizzard.")
end

function B.EditText(L)
    TextSection(L, Ref("editBox", "font"), "Input Text", 0, 32, "0 = the chat font size.")
end

-------------------------------------------------------------------------------
-- Extras
-------------------------------------------------------------------------------
function B.Buttons(L)
    local ref = Ref("buttons")
    local S = L:Section("Chat Buttons")
    S:Dropdown("Copy button", COPY_MODE, Get(ref, "copy"), Set(ref, "copy"),
        "Small button at the top right of every window: opens the copy window with its lines.")
    S:Toggle("Scroll to bottom button", Get(ref, "scroll"), Set(ref, "scroll"),
        "Shows at the bottom right while a window is scrolled up.")
end

function B.Bar(L)
    local ref = Ref("bar")
    local S = L:Section("Quick Button Bar")
    S:Toggle("Show quick button bar", Get(ref, "enabled"), Set(ref, "enabled"),
        "A small button column next to the main chat window.")
    S:DependAll(Get(ref, "enabled"),
        S:Dropdown("Side", SIDE, Get(ref, "side"), Set(ref, "side")),
        S:Toggle("Only on mouseover", Get(ref, "mouseover"), Set(ref, "mouseover")),
        S:Toggle("Online counts", Get(ref, "counts"), Set(ref, "counts"), "Online friends / guild members on the buttons."),
        S:Toggle("Friends", Get(ref, "friends"), Set(ref, "friends")),
        S:Toggle("Guild & Communities", Get(ref, "guild"), Set(ref, "guild")),
        S:Toggle("Chat channels", Get(ref, "channels"), Set(ref, "channels")),
        S:Toggle("Copy chat", Get(ref, "copy"), Set(ref, "copy")),
        S:Toggle("GravityUI settings", Get(ref, "settings"), Set(ref, "settings")))
end

function B.Idle(L)
    local ref = Ref("idle")
    local S = L:Section("Idle Fade")
    S:Toggle("Fade the chat when idle", Get(ref, "enabled"), Set(ref, "enabled"),
        "The whole chat (box, tabs, text) fades after a while without chat; new chat, the mouse or typing bring it back.")
    S:DependAll(Get(ref, "enabled"),
        S:Slider("Fade delay", 3, 120, 1, Get(ref, "delay"), Set(ref, "delay"), nil, W.SECS),
        S:Slider("Fade strength", 0, 100, 5, Get(ref, "strength"), Set(ref, "strength"), "100% = fully hidden.", "%d%%"))
end

function B.Whisper(L)
    local ref = Ref("whisper")
    local S = L:Section("Whisper Sound")
    S:Dropdown("Whisper sound", SoundItems, Get(ref, "sound"), Set(ref, "sound"),
        "Played on the Master channel for incoming whispers (at most every 5 seconds). Skipped while the AFK Screen "
        .. "is shown (it announces whispers itself).")
    local function own() return ref().sound and ref().sound ~= "None" end
    S:DependAll(own,
        S:Button(nil, "Test", function() CH:PlayWhisperSound(true) end),
        S:Toggle("Replace Blizzard's sound", Get(ref, "replace"), Set(ref, "replace"),
            "Mutes Blizzard's whisper sound while an own sound is chosen."))
end

function B.History(L)
    local ref = Ref("history")
    local S = L:Section("Chat History")
    S:Toggle("Remember the last chat lines", Get(ref, "enabled"), Set(ref, "enabled"),
        "On logout / reload the visible lines of your chat windows are kept (per character) and shown again on the next login.")
    S:DependsOn(S:Slider("Lines per window", 20, 300, 10, Get(ref, "lines"), Set(ref, "lines"), nil, "%d"),
        Get(ref, "enabled"))
    Note(S, "Only lines readable by addons are kept: lines hidden by Blizzard's chat restrictions and Battle.net "
        .. "names (valid for one session only) are left out.")
end

-------------------------------------------------------------------------------
-- Tabs
-------------------------------------------------------------------------------
-- Edit Mode panel tabs of the Chat element ("Position" is added by the panel)
function O.EditTabs()
    return {
        { key = "size", label = "Size", build = Tab(B.Size) },
        { key = "box", label = "Box", build = Tab(B.Box) },
        { key = "tabs", label = "Tabs", build = Tab(B.TabStyle, B.TabBehaviour) },
    }
end

GUI.Options:RegisterPage({
    key = "chat", label = "Chat", order = 53, group = "Modules",
    module = "Chat",
    desc = "Restyles Blizzard's chat windows (box, tabs, input box) and adds chat extras.",
    keywords = "chat chatbox tabs tab whisper timestamp timestamps url link links copy channel channels abbreviate "
        .. "short class colors names input edit box editbox fade jump scroll history sound idle font",
    tabs = {
        { key = "general", label = "General", build = Tab(B.General, B.Box, B.ChatText, B.Size) },
        { key = "tabs", label = "Tabs", build = Tab(B.TabStyle, B.TabLook, B.TabBehaviour, B.TabText) },
        { key = "messages", label = "Messages", build = Tab(B.Timestamps, B.Links, B.Channels, B.Flow) },
        { key = "editbox", label = "Edit Box", build = Tab(B.EditBox, B.EditText) },
        { key = "extras", label = "Extras", build = Tab(B.Buttons, B.Bar, B.Idle, B.Whisper, B.History) },
    },
})
