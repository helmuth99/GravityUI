-------------------------------------------------------------------------------
-- GravityUI v2 - Migration: Chat
--
--   v1         : uiimprovements.chat (UI Styling > Chat) and styling.chatBubbles
--                (UI Styling > Chat Bubbles). v1 owned the chat look, so its
--                converter runs second and wins for everything v1 had (v1
--                stores only changed values; its defaults are merged in
--                first). v1 never stored a chat position or size (Blizzard's
--                Edit Mode placed the window), so those come from the suite
--                below or stay with Blizzard.
--   legacy_eui : the suite's chat module (its profile copy, section chat;
--                read only). Its defaults only count while that addon
--                actually ran; its stored position / size become the Chat
--                mover (+ "Move with GravityUI Edit Mode") only then, because
--                only then was the window shown there.
--
-- Only the "chat" section, modules.Chat and the Chat mover are written.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H

local SRC = "EllesmereUIChat"
local R = "chat"
local MOVER = "Chat"

local function Bool(v) return v and true or false end
local function RGB(c) return H.Color(c) end

-- rgb of a color + an alpha value
local function RGBA(c, a, fallback)
    local rgb = RGB(c) or fallback or { 0, 0, 0 }
    return { rgb[1], rgb[2], rgb[3], H.Alpha(a) or 1 }
end

-------------------------------------------------------------------------------
-- v1
-------------------------------------------------------------------------------
-- v1 defaults of every key read here (taken from the v1 source)
local V1 = {
    enabled = true,
    glass = { enabled = true, bgAlpha = 0.25, bgColor = { 0, 0, 0, 1 } },
    hideTabs = false, disableTabBlink = false,
    tabs = {
        activeTab = { useThemeColor = true, customColor = { 1, 0.8, 0, 1 }, alpha = 0.9, disableBox = false, disableBackground = false },
        inactiveTab = { alpha = 0.7 },
        modernDesign = false,
    },
    fade = { enabled = false, delay = 15 },
    copyButtonMode = "hover", hideButtons = true, unclamp = true,
    urls = { enabled = true, color = { 0, 0.75, 1, 1 } },
    history = { enabled = false, maxLines = 100 },
    editBox = { enabled = true, positionTop = false, offsetX = 0, offsetY = -5, bgAlpha = 0.6, height = 24,
                bgColor = { 0, 0, 0, 1 }, width = 476 },
    timestamps = { enabled = true, format = "24h", color = { 0.7608, 0.7725, 0.7373, 1 } },
    jumpDown = { enabled = false, delay = 10 },
    abbreviateChannels = false,
}
local V1_BUBBLES = { enabled = true, fontSize = 8, fontOutline = "OUTLINE" }
local V1_OUTLINE = { NONE = "", OUTLINE = "OUTLINE", THICKOUTLINE = "THICKOUTLINE", MONOCHROME = "" }
local COPY = { always = "always", hover = "hover", disabled = "disabled" }

local function FromV1(v1, out, ctx)
    local ui = type(v1.uiimprovements) == "table" and v1.uiimprovements or {}
    local raw = type(ui.chat) == "table" and ui.chat or {}
    local s = H.V1(raw, V1)
    local ch = H.Section(out, R)

    -- chat bubbles (a separate v1 page; applies even with the chat box off)
    local styling = type(v1.styling) == "table" and v1.styling or {}
    local braw = type(styling.chatBubbles) == "table" and styling.chatBubbles or {}
    local bs = H.V1(braw, V1_BUBBLES)
    ch.bubbles = {
        enabled = Bool(bs.enabled), font = "", size = H.Clamp(bs.fontSize, 6, 32) or 8,
        outline = V1_OUTLINE[bs.fontOutline] or "OUTLINE",
    }
    ctx:Mapped(R, "styling.chatBubbles.enabled/fontSize/fontOutline", "chat.bubbles (v1 used the theme font)")
    if bs.fontOutline == "MONOCHROME" then
        ctx:Unmapped(R, "chatBubbles.fontOutline = MONOCHROME", "no monochrome outline in v2 (none)")
    end

    if not s.enabled then
        -- v1 left the chat at Blizzard's look: so does v2 (module off)
        H.Section(out, "modules").Chat = false
        ctx:Mapped(R, "uiimprovements.chat.enabled = false", "modules.Chat = false")
        return
    end

    -- chat box
    local g = s.glass
    ch.background = {
        show = Bool(g.enabled), color = RGBA(g.bgColor, g.bgAlpha), border = 1, borderMode = "match",
    }
    ctx:Mapped(R, "glass.enabled/bgAlpha/bgColor", "chat.background (1 px edge in the background color, like v1)")

    -- tabs
    local t = s.tabs
    local at, it = t.activeTab or {}, t.inactiveTab or {}
    ch.tabs = {
        style = t.modernDesign and "modern" or "button",
        activeColor = at.useThemeColor ~= false and "accent" or "custom",
        custom = RGB(at.customColor) or { 1, 0.8, 0 },
        activeAlpha = H.Clamp(at.alpha, 0, 1) or 0.9,
        inactiveAlpha = H.Clamp(it.alpha, 0, 1) or 0.7,
        noBox = Bool(at.disableBox), noBackground = Bool(at.disableBackground),
        autoHide = Bool(s.hideTabs), noFlash = Bool(s.disableTabBlink),
    }
    ctx:Mapped(R, "tabs.modernDesign", "chat.tabs.style (" .. ch.tabs.style .. ")")
    ctx:Mapped(R, "tabs.activeTab.* / inactiveTab.alpha", "chat.tabs.activeColor/custom/activeAlpha/inactiveAlpha/noBox/noBackground")
    ctx:Mapped(R, "hideTabs / disableTabBlink", "chat.tabs.autoHide / noFlash")
    if raw.tabs and raw.tabs.style ~= nil then
        ctx:Unmapped(R, "tabs.style", "setting of an older v1 version, no longer read by v1")
    end

    -- input box
    local e = s.editBox
    ch.editBox = {
        skin = Bool(e.enabled), color = RGBA(e.bgColor, e.bgAlpha, { 0, 0, 0 }), border = 1, borderMode = "match",
        top = Bool(e.positionTop), height = H.Clamp(e.height, 10, 60) or 24,
        x = H.Clamp(e.offsetX, -100, 100) or 0, y = H.Clamp(e.offsetY, -100, 100) or -5,
    }
    local rawEB = type(raw.editBox) == "table" and raw.editBox or {}
    if rawEB.width ~= nil then
        ch.editBox.width = H.Clamp(rawEB.width, 0, 1000) or 0
        ctx:Mapped(R, "editBox.width", "chat.editBox.width")
    else
        ch.editBox.width = 0
        ctx:Mapped(R, "editBox.width (v1 default 476)", "chat.editBox.width = 0 (follows the chat width)")
    end
    ctx:Mapped(R, "editBox.enabled/bgAlpha/bgColor/positionTop/height/offsetX/offsetY", "chat.editBox.*")

    -- messages
    local ts = s.timestamps
    ch.timestamps = {
        enabled = Bool(ts.enabled), format = ts.format == "12h" and "%I:%M %p" or "%H:%M", style = "pipe",
        color = RGB(ts.color) or { 0.761, 0.773, 0.737 },
    }
    ctx:Mapped(R, "timestamps.enabled/format/color", "chat.timestamps (\"08:23 | \" style kept)")
    ch.urls = { enabled = Bool(s.urls.enabled), color = RGB(s.urls.color) or { 0, 0.75, 1 } }
    ctx:Mapped(R, "urls.enabled/color", "chat.urls")
    local short = s.abbreviateChannels or raw.shortenChannelNames
    ch.channels = { short = Bool(short), letters = type(ch.channels) == "table" and Bool(ch.channels.letters) or false }
    ctx:Mapped(R, "abbreviateChannels / shortenChannelNames", "chat.channels.short (v1 stored the switch only; v2 shortens)")
    ch.fade = { enabled = Bool(s.fade.enabled), delay = H.Clamp(s.fade.delay, 5, 300) or 15 }
    ctx:Mapped(R, "fade.enabled/delay", "chat.fade")
    ch.jump = { enabled = Bool(s.jumpDown.enabled), delay = H.Clamp(s.jumpDown.delay, 3, 60) or 10 }
    ctx:Mapped(R, "jumpDown.enabled/delay", "chat.jump")

    -- buttons / window
    ch.buttons = { hide = Bool(s.hideButtons), copy = COPY[s.copyButtonMode] or "hover", scroll = true }
    ctx:Mapped(R, "hideButtons / copyButtonMode", "chat.buttons.hide / copy (+ v1's scroll-to-bottom button)")
    ch.unclamp = Bool(s.unclamp)
    ctx:Mapped(R, "unclamp", "chat.unclamp")

    -- v1 had switched its history off for good
    ch.history = { enabled = false }
    ctx:Mapped(R, "history (disabled in v1)", "chat.history.enabled = false")
    if raw.history ~= nil then
        ctx:Unmapped(R, "history.maxLines / saveLoot", "v1 no longer saved chat history")
    end

    -- v1 used the theme font (theme outline) for chat text and the input box
    ctx:Mapped(R, "chat font = theme font", "chat.text / editBox.font follow the theme font (Global font)")
end

-------------------------------------------------------------------------------
-- legacy_eui
-------------------------------------------------------------------------------
-- defaults the suite used while a key was unset
local EUI = {
    bgAlpha = 0.65, bgR = 0.03, bgG = 0.045, bgB = 0.05,
    font = "__global", outlineMode = "__global",
    idleFadeEnabled = true, idleFadeDelay = 15, idleFadeStrength = 40,
    extendBgBehindTabs = false,
    tabFontSize = 11, tabFontColor = { r = 1, g = 1, b = 1, a = 0.65 }, tabFontColorActive = { r = 1, g = 1, b = 1, a = 1 },
    tabBackgroundColor = { r = 0.03, g = 0.045, b = 0.05, a = 0.44 },
    tabBackgroundColorActive = { r = 0.03, g = 0.045, b = 0.05, a = 0.65 },
    activeUnderline = true, activeUnderlineColorMode = "accent", activeUnderlineColor = { r = 0.05, g = 0.82, b = 0.61 },
    inputOnTop = false, editBoxHeight = 23,
    persistChatHistory = true, persistChatHistoryMaxLines = 100,
    hideTooltipOnHover = true,
    timestampFormat = "%I:%M ",
    abbreviateChannels = true, abbreviateChannelLetters = false,
    classColorChatter = true, classColorNames = true,
    sidebarVisibility = "always", sidebarRight = false,
    showFriends = true, showGuild = false, showCopy = true, showVoice = false, showSettings = false,
    showScroll = true, scrollButtonOnChat = false,
    panelBorderThickness = "none", panelBorderColorMode = "custom",
    panelBorderColor = { r = 1, g = 1, b = 1 }, panelBorderOpacity = 0.18,
}
local OUTLINE = { none = "", outline = "OUTLINE", thick = "THICKOUTLINE", thickoutline = "THICKOUTLINE" }
local THICKNESS = { none = 0, thin = 1, normal = 1, heavy = 2, strong = 3 }
local TIME = { ["%I:%M"] = "%I:%M", ["%I:%M:%S"] = "%I:%M:%S", ["%I:%M %p"] = "%I:%M %p",
               ["%I:%M:%S %p"] = "%I:%M:%S %p", ["%H:%M"] = "%H:%M", ["%H:%M:%S"] = "%H:%M:%S" }
local MODE = { accent = "accent", class = "class", custom = "custom" }

local function FromEUI(eui, out, ctx)
    local mod = eui:Module(SRC)
    local raw = type(mod) == "table" and (type(mod.chat) == "table" and mod.chat or mod) or nil
    local ran = M.IsLoaded(SRC)
    if not raw or (next(raw) == nil and not ran) then return end
    local s = {}
    for k, v in pairs(raw) do s[k] = v end
    if ran then for k, v in pairs(EUI) do if s[k] == nil then s[k] = v end end end
    local function Has(k) return s[k] ~= nil end
    local ch = H.Section(out, R)

    -- chat box
    if Has("bgAlpha") or Has("bgR") then
        ch.background = ch.background or {}
        ch.background.color = { H.Num(s.bgR, 0.03), H.Num(s.bgG, 0.045), H.Num(s.bgB, 0.05), H.Alpha(s.bgAlpha) or 0.65 }
        ch.background.show = true
        ctx:Mapped(R, "bgAlpha / bgR,G,B", "chat.background.color")
    end
    if Has("extendBgBehindTabs") then
        ch.background = ch.background or {}
        ch.background.behindTabs = Bool(s.extendBgBehindTabs)
        ctx:Mapped(R, "extendBgBehindTabs", "chat.background.behindTabs")
    end
    if Has("panelBorderThickness") or Has("panelBorderThicknessPx") then
        ch.background = ch.background or {}
        local px = H.Num(s.panelBorderThicknessPx) or THICKNESS[s.panelBorderThickness] or 0
        ch.background.border = H.Clamp(px, 0, 4) or 0
        if ch.background.border > 0 then
            local m = MODE[s.panelBorderColorMode] or "custom"
            ch.background.borderMode = (m == "class") and "accent" or m
            ch.background.borderColor = RGBA(s.panelBorderColor, s.panelBorderOpacity, { 1, 1, 1 })
        end
        ctx:Mapped(R, "panelBorderThickness / Color / Opacity", "chat.background.border / borderMode / borderColor")
    end
    if s.bgGradientEnabled or s.bgTexture and s.bgTexture ~= "none" then
        ctx:Unmapped(R, "bgGradient / bgTexture", "the v2 chat box is a flat color")
    end

    -- chat text
    local text = {}
    local face = H.Font(s.font)
    if face then text.font = face end
    if s.outlineMode and s.outlineMode ~= "__global" and OUTLINE[s.outlineMode] then text.outline = OUTLINE[s.outlineMode] end
    if Has("chatFontSize") then text.size = H.Clamp(s.chatFontSize, 0, 32) end
    if next(text) then
        ch.text = text
        ctx:Mapped(R, "font / outlineMode / chatFontSize", "chat.text")
    end

    -- tabs (the suite's flat tabs ~ the modern design)
    if ran then
        ch.tabs = ch.tabs or {}
        ch.tabs.style = (s.useBlizzardStyle or s.useClassicStyle) and "blizzard" or "modern"
        ctx:Mapped(R, "tab style", "chat.tabs.style (" .. ch.tabs.style .. ")")
    end
    if Has("tabFontSize") or Has("tabFont") then
        ch.tabs = ch.tabs or {}
        ch.tabs.font = { font = H.Font(s.tabFont) or "", outline = "global", size = H.Clamp(s.tabFontSize, 8, 20) or 11 }
        ctx:Mapped(R, "tabFont / tabFontSize", "chat.tabs.font")
    end
    if Has("tabFontColor") then
        ch.tabs = ch.tabs or {}
        ch.tabs.inactiveText = RGB(s.tabFontColor) or { 1, 1, 1 }
        ctx:Mapped(R, "tabFontColor", "chat.tabs.inactiveText")
    end
    if Has("tabFontColorActive") then
        ch.tabs = ch.tabs or {}
        ch.tabs.activeText = (s.tabFontColorActiveMode == "accent" or s.tabFontColorActiveMode == "class") and "color" or "white"
        ctx:Mapped(R, "tabFontColorActive(Mode)", "chat.tabs.activeText")
    end
    if Has("tabBackgroundColor") or Has("tabBackgroundColorActive") then
        ch.tabs = ch.tabs or {}
        local inactive = type(s.tabBackgroundColor) == "table" and s.tabBackgroundColor or {}
        local active = type(s.tabBackgroundColorActive) == "table" and s.tabBackgroundColorActive or {}
        ch.tabs.bg = RGB(s.tabBackgroundColorActive) or RGB(s.tabBackgroundColor) or { 0.03, 0.045, 0.05 }
        ch.tabs.activeAlpha = H.Alpha(active.a) or 0.65
        -- v2 draws inactive tabs at 80 % of their opacity
        ch.tabs.inactiveAlpha = math.min(1, (H.Alpha(inactive.a) or 0.44) / 0.8)
        ctx:Mapped(R, "tabBackgroundColor(Active)", "chat.tabs.bg / activeAlpha / inactiveAlpha")
    end
    if Has("activeUnderline") then
        ch.tabs = ch.tabs or {}
        ch.tabs.line = { show = Bool(s.activeUnderline), position = "bottom", size = 2 }
        local m = MODE[s.activeUnderlineColorMode] or "accent"
        ch.tabs.activeColor = m
        if m == "custom" then ch.tabs.custom = RGB(s.activeUnderlineColor) end
        ctx:Mapped(R, "activeUnderline (+ColorMode/Color)", "chat.tabs.line (bottom) / activeColor")
    end
    if s.tabHeight or s.tabSpacing or s.tabInnerPaddingX then
        ctx:Unmapped(R, "tabHeight / tabSpacing / tabInnerPaddingX", "tabs keep Blizzard's size and position in v2")
    end

    -- input box
    if Has("inputOnTop") or Has("editBoxHeight") or Has("editBoxFontSize") or Has("editBoxFont") then
        ch.editBox = ch.editBox or {}
        if Has("inputOnTop") then ch.editBox.top = Bool(s.inputOnTop) end
        if Has("editBoxHeight") then ch.editBox.height = H.Clamp(s.editBoxHeight, 10, 60) end
        local ef = {}
        if Has("editBoxFontSize") then ef.size = H.Clamp(s.editBoxFontSize, 0, 32) end
        local eface = s.editBoxFont ~= "__chat" and H.Font(s.editBoxFont) or (text.font)
        if eface then ef.font = eface end
        if next(ef) then ch.editBox.font = ef end
        ctx:Mapped(R, "inputOnTop / editBoxHeight / editBoxFont(Size)", "chat.editBox.top / height / font")
    end

    -- messages
    if Has("timestampFormat") then
        local f = type(s.timestampFormat) == "string" and s.timestampFormat:gsub("%s+$", "") or ""
        ch.timestamps = ch.timestamps or {}
        if f == "__blizzard" or f == "none" or f == "" then
            ch.timestamps.enabled = false
            ctx:Mapped(R, "timestampFormat = " .. f, "chat.timestamps.enabled = false (Blizzard's setting)")
        else
            ch.timestamps.enabled = true
            ch.timestamps.format = TIME[f] or "%H:%M"
            ch.timestamps.style = "space"
            ctx:Mapped(R, "timestampFormat", "chat.timestamps.format / style")
        end
    end
    if Has("abbreviateChannels") or Has("abbreviateChannelLetters") then
        ch.channels = { short = Bool(s.abbreviateChannels), letters = Bool(s.abbreviateChannelLetters) }
        ctx:Mapped(R, "abbreviateChannels / abbreviateChannelLetters", "chat.channels")
    end
    if Has("classColorChatter") or Has("classColorNames") then
        ch.names = { classColor = s.classColorChatter == false and "none" or "blizzard", inMessages = Bool(s.classColorNames) }
        ctx:Mapped(R, "classColorChatter / classColorNames", "chat.names")
    end
    if Has("hideTooltipOnHover") then
        ch.linkTooltips = not s.hideTooltipOnHover
        ctx:Mapped(R, "hideTooltipOnHover", "chat.linkTooltips")
    end

    -- extras
    if Has("idleFadeEnabled") then
        ch.idle = { enabled = Bool(s.idleFadeEnabled), delay = H.Clamp(s.idleFadeDelay, 3, 120) or 15,
                    strength = H.Clamp(s.idleFadeStrength, 0, 100) or 40 }
        ctx:Mapped(R, "idleFadeEnabled / Delay / Strength", "chat.idle")
        if type(s.idleFadeWake) == "table" and next(s.idleFadeWake) then
            ctx:Unmapped(R, "idleFadeWake", "v2 wakes on player chat, whispers, typing and the mouse")
        end
    end
    if Has("persistChatHistory") then
        ch.history = { enabled = Bool(s.persistChatHistory), lines = H.Clamp(s.persistChatHistoryMaxLines, 20, 300) or 100 }
        ctx:Mapped(R, "persistChatHistory (+MaxLines)", "chat.history")
    end
    local key = s.whisperSoundKey
    if type(key) == "string" and key ~= "" and key ~= "none" then
        if key == "mute" then
            ctx:Unmapped(R, "whisperSoundKey = mute", "v2 offers an own sound instead of silence")
        else
            ch.whisper = { sound = H.Media(key) or "None", replace = true }
            ctx:Mapped(R, "whisperSoundKey", "chat.whisper.sound (if the sound is not registered, pick one again)")
        end
    end

    -- sidebar -> quick button bar
    if Has("sidebarVisibility") then
        local vis = s.sidebarVisibility
        ch.bar = {
            enabled = vis ~= "never", mouseover = vis == "mouseover", side = s.sidebarRight and "right" or "left",
            friends = Bool(s.showFriends), guild = Bool(s.showGuild), copy = Bool(s.showCopy),
            channels = Bool(s.showVoice), settings = Bool(s.showSettings), counts = true,
        }
        ctx:Mapped(R, "sidebarVisibility / sidebarRight / showFriends,Guild,Copy,Voice,Settings", "chat.bar")
        ctx:Unmapped(R, "showPortals / showDurability / showChatMenu / icon order / free icon positions",
            "teleports live in Mythic+; the quick bar has a fixed order")
        ch.buttons = ch.buttons or {}
        ch.buttons.scroll = Bool(s.showScroll or s.scrollButtonOnChat)
        ctx:Mapped(R, "showScroll / scrollButtonOnChat", "chat.buttons.scroll")
    end
    if s.visibility and s.visibility ~= "always" then
        ctx:Unmapped(R, "visibility = " .. tostring(s.visibility), "the chat is always shown in v2 (idle fade instead)")
    end
    if s.toastPosition then
        ctx:Unmapped(R, "toastPosition", "Battle.net toasts stay at Blizzard's position")
    end

    -- position / size: only where the suite actually showed the window
    local pos = s.chatPosition
    if ran and type(pos) == "table" and (pos.point or pos[1]) then
        local point = pos.point or pos[1]
        local relPoint = pos.relPoint or pos.relativePoint or pos[2] or point
        local mpos = ctx:Pos("eui", point, "UIParent", relPoint, H.Num(pos.x or pos[3], 0), H.Num(pos.y or pos[4], 0))
        ctx:SetMover(out, MOVER, mpos)
        ch.move = true
        ctx:Mapped(R, "chatPosition", "movers." .. MOVER .. " + chat.move")
        local size = s.chatSize
        if type(size) == "table" then
            local w, h = H.Num(size.w or size[1]), H.Num(size.h or size[2])
            if w and h then
                ch.width = math.floor((ctx:Scale(w, "eui") or w) + 0.5)
                ch.height = math.floor((ctx:Scale(h, "eui") or h) + 0.5)
                ctx:Mapped(R, "chatSize", "chat.width / height")
            end
        else
            ctx:Mapped(R, "size", "stays Blizzard's Edit Mode size (the suite stored it there)")
        end
    elseif type(pos) == "table" then
        ctx:Unmapped(R, "chatPosition", "the chat module of the suite was not running; Blizzard's Edit Mode position stays")
    end
end

GUI:RegisterMigrator("chat", {
    label = "Chat",
    order = 53,
    available = function() return GUI.defaults.profile.chat ~= nil end,
    fromEUI = FromEUI,
    fromV1 = FromV1,
    replacesAddons = { "EllesmereUIChat" },
})
