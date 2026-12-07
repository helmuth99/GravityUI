-------------------------------------------------------------------------------
-- GravityUI - UI Styling options
-- Tabs: Window Skins | Popups | Chat Bubbles
--
-- Window Skins: one style for all windows (+ Apply to all, master switch),
-- the global look (border & background, bars, accent bar, fonts) and
-- one expandable row per window (style dropdown; expanded: per-window
-- overrides + the window's own options).
-- Skins add rows to their expanded panel with
--   options = function(L, ref, H) ... end
-- L = W:Layout of the panel, ref() = the window's settings table,
-- H = US.OptionHelpers (Get / Set / CGet / CSet / Note / Items), setters
-- re-apply the skin live.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local W = GUI.Widgets
local T = GUI.Theme

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local COLOR4 = Items({ { "theme", "Theme border color" }, { "accent", "Theme accent" }, { "class", "Class color" },
                       { "custom", "Custom color" } })
local COLOR3 = Items({ { "accent", "Theme accent" }, { "class", "Class color" }, { "custom", "Custom color" } })
local BAR_COLOR = Items({ { "accent", "Theme accent" }, { "class", "Class color" }, { "custom", "Custom color" },
                          { "keep", "Blizzard color" } })
local BORDER_STYLE = Items({ { "pixel", "Pixel border" }, { "none", "No border" } })
local BG_STYLE = Items({ { "theme", "Theme window color" }, { "custom", "Custom color" } })
local BAR_STYLE = Items({ { "flat", "Flat" }, { "theme", "Theme statusbar" }, { "custom", "Texture" }, { "keep", "Blizzard bars" } })
local WIN_BORDER = Items({ { "global", "Global setting" }, { "none", "No border" }, { "custom", "Custom color" } })
local OUTLINE = Items({ { "", "None" }, { "OUTLINE", "Outline" }, { "THICKOUTLINE", "Thick outline" } })

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local function Ref(...)
    local path = { ... }
    return function()
        local t = GUI.db.profile.uistyling
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end
local function R() US:Refresh() end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k, after) return function(v) ref()[k] = v; (after or R)() end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k, after) return function(r, g, b, a)
    local c = ref()[k]
    if type(c) ~= "table" then c = {} ref()[k] = c end
    c[1], c[2], c[3] = r, g, b
    if a then c[4] = a end
    local fn = after or R
    fn()
end end

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

-- for skins: helpers bound to their own refresh
US.OptionHelpers = { Get = Get, Set = Set, CGet = CGet, CSet = CSet, Note = Note, Items = Items }

local function Textures()
    local out = {}
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

-------------------------------------------------------------------------------
-- Expandable window rows
-------------------------------------------------------------------------------
local ROW_H = 52

local function StyleItems(skin)
    if skin.styles then return skin.styles end
    return US.STYLES
end

local function BuildBody(row, skin, width)
    local body = row.body
    local L = W:Layout(body, width)
    local ref = function() return skin:DB() end
    local function RS()
        -- UpdateSkin re-applies a wanted skin and keeps combat skins out of combat
        US:UpdateSkin(skin)
    end
    local S = L:Section("Style")
    if skin.note then Note(S, skin.note) end
    if skin.v1 then
        Note(S, "Stays with GravityUI v1 while v1 is loaded and styles this window there.")
    end
    local o = function() return skin:DB().override end
    if not skin.noOverride then
        S:Toggle("Own background color", Get(o, "bg"), Set(o, "bg", RS), "Instead of the global background.")
        S:DependsOn(S:Color("Background color", CGet(o, "bgColor"), CSet(o, "bgColor", RS), true),
            function() return o().bg end)
        S:Dropdown("Border", WIN_BORDER, Get(o, "border"), Set(o, "border", RS))
        S:DependsOn(S:Color("Border color", CGet(o, "borderColor"), CSet(o, "borderColor", RS), true,
            "Border \"Custom color\"."), function() return o().border == "custom" end)
        S:Toggle("Own text color", Get(o, "text"), Set(o, "text", RS), "Titles and buttons of this window.")
        S:DependsOn(S:Color("Text color", CGet(o, "textColor"), CSet(o, "textColor", RS)),
            function() return o().text end)
    end
    if type(skin.options) == "function" then
        local H = { Get = Get, Set = function(r, k, after) return Set(r, k, after or RS) end,
                    CGet = CGet, CSet = function(r, k, after) return CSet(r, k, after or RS) end,
                    Note = Note, Items = Items, Refresh = RS }
        local ok, err = pcall(skin.options, L, ref, H, skin)
        if not ok then US.Report(err) end
    end
    L:CloseSection()
    row.layout = L
end

local function Chevron(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(12, 8)
    local a1, a2 = W:Tex(f, "OVERLAY"), W:Tex(f, "OVERLAY")
    a1:SetSize(7, 1.5); a2:SetSize(7, 1.5)
    function f:SetOpen(open)
        a1:ClearAllPoints(); a2:ClearAllPoints()
        a1:SetPoint("CENTER", -2, 0); a2:SetPoint("CENTER", 2, 0)
        a1:SetRotation(math.rad(open and 40 or -40))
        a2:SetRotation(math.rad(open and -40 or 40))
    end
    T:Bind(f, function(_, th)
        local r, g, b = th:Accent()
        a1:SetVertexColor(r, g, b, 1); a2:SetVertexColor(r, g, b, 1)
    end, "accent")
    f:SetOpen(false)
    return f
end

local function WindowList(L, group)
    L:Space(0)
    local parent, width = L.parent, L.width
    local list = CreateFrame("Frame", nil, parent)
    list:SetWidth(width)
    local rows = {}

    local function Relayout()
        local y = 0
        for _, row in ipairs(rows) do
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
            local h = ROW_H
            if row.expanded then h = h + row.body:GetHeight() end
            row:SetHeight(h)
            y = y + h + 6
        end
        list:SetHeight(math.max(1, y))
        list.layoutHeight = math.max(1, y)
        if list.placedY then parent:SetHeight(-list.placedY + y + W.PADDING) end
    end
    list.Relayout = Relayout

    for _, skin in US:IterateSkins(group) do
        local row = CreateFrame("Frame", nil, list)
        row:SetWidth(width)
        GUI:Style(row, "panel")
        local strip = W:Tex(row, "ARTWORK")
        strip:SetPoint("TOPLEFT", 1, -1)
        strip:SetSize(3, ROW_H - 2)
        T:Bind(strip, function(s, th) s:SetVertexColor(th:Accent()) end, "accent")

        local title = W:Text(row, 13)
        title:SetPoint("TOPLEFT", 16, -10)
        title:SetText(skin.label or skin.key)
        local desc = W:Text(row, 11, "textDim")
        desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
        desc:SetPoint("RIGHT", row, "RIGHT", -230, 0)
        desc:SetText(skin.desc or "")

        local dd = W:Dropdown(row, nil, 150, StyleItems(skin),
            function() return skin:DB().style end,
            function(v)
                skin:DB().style = v
                US:UpdateSkin(skin)
                GUI:NotifySettingsChanged()
            end)
        dd:SetPoint("TOPRIGHT", row, "TOPRIGHT", -40, -(ROW_H - W.CONTROL_H) / 2)

        local chev = Chevron(row)
        chev:SetPoint("TOPRIGHT", row, "TOPRIGHT", -14, -(ROW_H - 8) / 2)

        local hit = CreateFrame("Button", nil, row)
        hit:SetPoint("TOPLEFT")
        hit:SetPoint("TOPRIGHT", dd, "TOPLEFT", -6, 0)
        hit:SetHeight(ROW_H)
        local hit2 = CreateFrame("Button", nil, row)
        hit2:SetPoint("TOPLEFT", dd, "TOPRIGHT", 2, 0)
        hit2:SetPoint("TOPRIGHT", row, "TOPRIGHT")
        hit2:SetHeight(ROW_H)

        row.body = CreateFrame("Frame", nil, row)
        row.body:SetPoint("TOPLEFT", 0, -ROW_H + 6)
        row.body:SetWidth(width)
        row.body:SetHeight(1)
        row.body:Hide()

        local function Toggle()
            row.expanded = not row.expanded
            if row.expanded and not row.layout then BuildBody(row, skin, width) end
            row.body:SetShown(row.expanded)
            chev:SetOpen(row.expanded)
            if row.expanded and row.layout then row.layout:Refresh() end
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            Relayout()
        end
        hit:SetScript("OnClick", Toggle)
        hit2:SetScript("OnClick", Toggle)
        for _, h in ipairs({ hit, hit2 }) do
            h:SetScript("OnEnter", function() GUI:SetBorderColor(row, T:Accent()) end)
            h:SetScript("OnLeave", function() GUI:SetBorderColor(row, T:Color("border")) end)
        end

        function row:Refresh()
            dd:Refresh()
            local d = skin.desc or ""
            if skin:V1Owned() then d = "|cffffaa00Styled by GravityUI v1.|r " .. d end
            if not skin:IsSupported() then d = "|cff888888" .. GUI.UNSUPPORTED_TEXT .. ".|r " .. d end
            desc:SetText(d)
            if self.layout then self.layout:Refresh() end
        end

        local O = GUI.Options
        if O and O.buildCtx then O:RegisterRow(skin.label, group == "menus" and "Popups" or "Windows", row) end
        rows[#rows + 1] = row
    end

    function list:Refresh()
        for _, row in ipairs(rows) do row:Refresh() end
    end

    Relayout()
    list.placedY = L.y
    L:Add(list)
    Relayout()
    return list
end

-------------------------------------------------------------------------------
-- Window Skins
-------------------------------------------------------------------------------
local function BuildWindows(content, width)
    local L = W:Layout(content, width)
    local r = Ref()
    local S = L:Section("Window Skins")
    Note(S, "Reskins Blizzard windows in the GravityUI look. Pick one style for every window, or set each window "
        .. "below. Turning a window off restores Blizzard's look live where possible (otherwise a reload is offered).")
    S:Dropdown("Style for all windows", US.STYLES, function() return US:DB().preset or "gravity" end,
        function(v) US:DB().preset = v end)
    S:Button(nil, "Apply to all", function()
        local v = US:DB().preset or "gravity"
        for _, skin in US:IterateSkins("windows") do
            local ok = false
            for _, it in ipairs(skin.styles or US.STYLES) do if it.value == v then ok = true end end
            skin:DB().style = ok and v or (v == "off" and "off" or skin.default)
        end
        US:Refresh()
        GUI:NotifySettingsChanged()
    end, "primary")
    S:Toggle("Window skins", function() return not r().disabled end, function(v) r().disabled = not v; R() end,
        "Master switch for every window skin; turning it off keeps the choices per window. Popups, menus and chat "
        .. "bubbles have their own switches.")

    S = L:Section("Border & Background")
    local b = Ref("border")
    local hasBorder = function() return b().style ~= "none" end
    S:Dropdown("Border style", BORDER_STYLE, Get(b, "style"), Set(b, "style"))
    S:DependsOn(S:Slider("Border size", 0, 4, 1, Get(b, "size"), Set(b, "size"), "Physical pixels (0 = no border).", W.PX), hasBorder)
    S:DependsOn(S:Dropdown("Border color", COLOR4, Get(b, "color"), Set(b, "color")), hasBorder)
    S:DependsOn(S:Color("Custom border color", CGet(b, "custom"), CSet(b, "custom"), true, "Border color \"Custom color\"."),
        function() return hasBorder() and b().color == "custom" end)
    local bg = Ref("background")
    S:Dropdown("Background style", BG_STYLE, Get(bg, "style"), Set(bg, "style"),
        "Theme window color = Global Settings > Theme.")
    S:DependsOn(S:Color("Background color", CGet(bg, "color"), CSet(bg, "color"), false, "Background style \"Custom color\"."),
        function() return bg().style == "custom" end)
    S:Slider("Background opacity", 0, 1, 0.05, Get(bg, "alpha"), Set(bg, "alpha"), nil, W.PCT)
    S:Slider("Corner radius", 0, 16, 2, Get(r, "radius"), Set(r, "radius"),
        "Rounded window corners (0 = square). Rounds the GravityUI background and border of windows, popups and "
        .. "menus; Blizzard's own art inside stays square.", W.PX)
    S:Toggle("Title bar", Get(r, "titleBar"), Set(r, "titleBar"), "Darker strip behind the window title.")
    S:Toggle("Shadow", Get(r, "shadow"), Set(r, "shadow"), "Soft shadow around the windows (also needs theme shadows).")

    S = L:Section("Bars")
    local bar = Ref("bar")
    local ownBars = function() return bar().style ~= "keep" end
    S:Dropdown("Bar style", BAR_STYLE, Get(bar, "style"), Set(bar, "style"),
        "Status bars inside windows (reputation, progress, ...).")
    S:DependsOn(S:Dropdown("Bar texture", Textures, Get(bar, "texture"), Set(bar, "texture"), "Bar style \"Texture\"."),
        function() return bar().style == "custom" end)
    S:DependsOn(S:Dropdown("Bar color", BAR_COLOR, Get(bar, "color"), Set(bar, "color")), ownBars)
    S:DependsOn(S:Color("Custom bar color", CGet(bar, "custom"), CSet(bar, "custom"), nil, "Bar color \"Custom color\"."),
        function() return ownBars() and bar().color == "custom" end)
    S:DependsOn(S:Slider("Bar opacity", 0.1, 1, 0.05, Get(bar, "alpha"), Set(bar, "alpha"), nil, W.PCT),
        function() return ownBars() and bar().color ~= "keep" end)

    S = L:Section("Accent Bar")
    local ab = Ref("accentBar")
    local abOn = function() return ab().enabled end
    S:Toggle("Accent bar", Get(ab, "enabled"), Set(ab, "enabled"), "Accent line on top of every window.")
    S:DependsOn(S:Dropdown("Accent bar color", COLOR3, Get(ab, "color"), Set(ab, "color")), abOn)
    S:DependsOn(S:Color("Custom accent color", CGet(ab, "custom"), CSet(ab, "custom"), nil, "Accent bar color \"Custom color\"."),
        function() return abOn() and ab().color == "custom" end)
    S:DependsOn(S:Slider("Accent bar size", 1, 4, 1, Get(ab, "size"), Set(ab, "size"), "Physical pixels.", W.PX), abOn)
    S:DependsOn(S:Toggle("Underline active tab", Get(ab, "tabs"), Set(ab, "tabs"),
        "The selected tab of a window gets the accent line."), abOn)

    S = L:Section("Fonts")
    local f = Ref("fonts")
    S:Toggle("Theme font", Get(f, "enabled"), Set(f, "enabled"), "Titles, buttons and tabs of styled windows use the theme font.")
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(f, "font"), Set(f, "font"),
        "Global font = the theme font (Global Settings > Theme).")
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(f, "outline"), Set(f, "outline"))

    L:Header("Windows")
    L:Text("Click a row for the options of that window.", 11)
    local list = WindowList(L, "windows")
    local base = L.Refresh
    function L:Refresh()
        base(self)
        list:Refresh()
    end
    return L
end

-------------------------------------------------------------------------------
-- Popups (menus, dialogs, queue popups; tooltips live in the Tooltip module)
-------------------------------------------------------------------------------
local function BuildMenus(content, width)
    local L = W:Layout(content, width)
    L:Text("Click a row for its options.", 11)
    local list = WindowList(L, "menus")
    local base = L.Refresh
    function L:Refresh()
        base(self)
        list:Refresh()
    end
    return L
end

-------------------------------------------------------------------------------
-- Chat Bubbles
-------------------------------------------------------------------------------
local function BuildBubbles(content, width)
    local L = W:Layout(content, width)
    local ref = Ref("bubbles")
    local B = US.Bubbles
    local function BA() if B and US:IsEnabled() then B:Apply() end end
    local S = L:Section("Chat Bubbles")
    Note(S, "Inside dungeons, raids and other instances the bubbles are protected by Blizzard: only the font applies "
        .. "there (it is the shared bubble font), the bubble frames themselves cannot be changed by addons.")
    S:Toggle("Bubble font", Get(ref, "enabled"), Set(ref, "enabled", BA), "Font, outline and size of the speech bubbles.")
    local fontOn = function() return ref().enabled end
    S:DependsOn(S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font", BA),
        "Global font = the theme font (Global Settings > Theme)."), fontOn)
    S:DependsOn(S:Dropdown("Outline", OUTLINE, Get(ref, "outline"), Set(ref, "outline", BA)), fontOn)
    S:DependsOn(S:Slider("Font size", 6, 32, 1, Get(ref, "size"), Set(ref, "size", BA)), fontOn)

    S = L:Section("Bubble Skin")
    Note(S, "Flat background and pixel border instead of Blizzard's speech bubble (outside instances only).")
    local skinOn = function() return ref().skin end
    S:Toggle("Skin bubbles", Get(ref, "skin"), Set(ref, "skin", BA))
    S:DependsOn(S:Color("Background", CGet(ref, "bgColor"), CSet(ref, "bgColor", BA), true), skinOn)
    S:DependsOn(S:Dropdown("Border", Items({ { "accent", "Theme accent" }, { "class", "Class color" }, { "custom", "Custom color" },
                                 { "none", "No border" } }), Get(ref, "border"), Set(ref, "border", BA)), skinOn)
    S:DependsOn(S:Color("Border color", CGet(ref, "borderColor"), CSet(ref, "borderColor", BA), true, "Border \"Custom color\"."),
        function() return skinOn() and ref().border == "custom" end)
    S:DependsOn(S:Toggle("Show tail", function() return not ref().hideTail end,
        function(v) ref().hideTail = not v; BA() end, "The little arrow below the bubble."), skinOn)
    S:DependsOn(S:Toggle("Compact box", Get(ref, "compact"), Set(ref, "compact", BA),
        "The box hugs the text instead of Blizzard's roomy bubble size."), skinOn)
    S:DependsOn(S:Slider("Padding", 0, 20, 1, Get(ref, "padding"), Set(ref, "padding", BA),
        "Space between the text and the box edge (Compact box).", W.PX),
        function() return skinOn() and ref().compact ~= false end)

    S = L:Section("Blizzard Settings")
    Note(S, "Account-wide game settings, not part of the profile.")
    S:Toggle("Show chat bubbles", function() return B and B:CVar("chatBubbles") end,
        function(v) if B then B:CVar("chatBubbles", v) end end)
    S:Toggle("Party chat bubbles", function() return B and B:CVar("chatBubblesParty") end,
        function(v) if B then B:CVar("chatBubblesParty", v) end end)
    return L
end

GUI.Options:RegisterPage({
    key = "uistyling", label = "UI Styling", order = 67, group = "Modules",
    module = "UIStyling",
    desc = "Themed Blizzard windows, popups, menus and chat bubbles.",
    keywords = "ui styling skin skins blizzard windows window game menu esc ready check loot mail character popup "
        .. "popups static dialog menu menus dropdown context chat bubbles bubble border background accent bar",
    tabs = {
        { key = "windows", label = "Window Skins", build = BuildWindows },
        { key = "menus", label = "Popups", build = BuildMenus },
        { key = "bubbles", label = "Chat Bubbles", build = BuildBubbles },
    },
})
