-------------------------------------------------------------------------------
-- GravityUI v2 - World Marks: module widgets
--   WM:StyleButton(button, opts)        themed flat button states (hover /
--                                       pressed / active / disabled), works
--                                       for secure and plain buttons
--   WM:ButtonText(button, cfg, size)    font string (font set before text)
--   WM:PlaceNear(frame, anchor, gap)    anchor with auto-flip at screen edges
--   WM:OpenNumberPopup(opts)            small number input with preset chips
--   WM:Confirm(text, acceptText, fn)    themed confirmation (danger style)
-------------------------------------------------------------------------------
local _, GUI = ...
local WM = GUI:GetModule("WorldMarks")
if not WM then return end

local U = GUI.Utils
local T = GUI.Theme
local W = GUI.Widgets

local function PlayClick()
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
end
WM.PlayClick = PlayClick

-------------------------------------------------------------------------------
-- Styled buttons
--   opts.variant   nil | "primary" | "danger"
--   opts.plain     no background (border only while hovered / active)
--   opts.bgAlpha   background alpha (default 1)
-- FrameData(button): hover, pressed, disabled, active, color = { r, g, b }
-------------------------------------------------------------------------------
function WM:PaintButton(b)
    local d = U.FrameData(b)
    local r, g, bl = T:Color("panelLight")
    if d.variant == "primary" then
        local ar, ag, ab = T:Accent()
        r, g, bl = ar * 0.30, ag * 0.30, ab * 0.30
    elseif d.variant == "danger" then
        r, g, bl = 0.35, 0.08, 0.08
    end
    local a = d.bgAlpha or 1
    if d.plain then a = 0 end
    if d.disabled then
        r, g, bl = r * 0.8, g * 0.8, bl * 0.8
    elseif d.pressed then
        r, g, bl = r * 0.65, g * 0.65, bl * 0.65
        if d.plain then a = 0.35 end
    elseif d.hover then
        r, g, bl = U.Shade(r, g, bl, 0.10)
        if d.plain then a = 0.25 end
    end
    GUI:SetBackdropColor(b, r, g, bl, a)

    local cr, cg, cb = T:Accent()
    if d.color then cr, cg, cb = d.color[1], d.color[2], d.color[3] end
    if (d.hover or d.pressed) and not d.disabled then
        GUI:SetBorderColor(b, cr, cg, cb, 1)
    elseif d.active then
        GUI:SetBorderColor(b, cr, cg, cb, 0.9)
    elseif d.plain then
        GUI:SetBorderColor(b, 0, 0, 0, 0)
    else
        GUI:SetBorderColor(b, T:Color("border"))
    end
    if d.label then
        if d.disabled then d.label:SetTextColor(T:Color("textDim"))
        elseif d.active and d.activeText then d.label:SetTextColor(cr, cg, cb)
        else d.label:SetTextColor(T:Color("text")) end
    end
    if d.icon then d.icon:SetDesaturated(d.disabled and true or false) end
end

function WM:StyleButton(b, opts)
    opts = opts or {}
    GUI:CreateBackdrop(b)
    local d = U.FrameData(b)
    d.variant, d.plain, d.bgAlpha = opts.variant, opts.plain, opts.bgAlpha
    b:HookScript("OnEnter", function(self) U.FrameData(self).hover = true; WM:PaintButton(self) end)
    b:HookScript("OnLeave", function(self)
        local fd = U.FrameData(self)
        fd.hover, fd.pressed = false, false
        WM:PaintButton(self)
    end)
    b:HookScript("OnMouseDown", function(self) U.FrameData(self).pressed = true; WM:PaintButton(self) end)
    b:HookScript("OnMouseUp", function(self) U.FrameData(self).pressed = false; WM:PaintButton(self) end)
    T:Bind(b, function(f) WM:PaintButton(f) end, "wmstyle")
    return b
end

function WM:SetButtonState(b, key, value)
    local d = U.FrameData(b)
    if d[key] == value then return end
    d[key] = value
    self:PaintButton(b)
end

-- font string with the per-text font override; font before any text
function WM:ButtonText(b, cfg, size, justify)
    local fs = b:CreateFontString(nil, "OVERLAY")
    T:ApplyTextFont(fs, cfg, size or (cfg and cfg.size) or 12, nil, "text")
    fs:SetJustifyH(justify or "CENTER")
    fs:SetWordWrap(false)
    U.FrameData(b).label = fs
    return fs
end

-------------------------------------------------------------------------------
-- Placement next to an anchor; flips to the side with room
-------------------------------------------------------------------------------
function WM:PlaceNear(f, anchor, gap)
    gap = gap or 4
    f:ClearAllPoints()
    if not (anchor and anchor.GetCenter and anchor:IsVisible()) then
        local x, y = GetCursorPosition()
        local s = UIParent:GetEffectiveScale()
        if x and y and s and s > 0 then
            f:SetPoint("TOP", UIParent, "BOTTOMLEFT", x / s, y / s - 8)
        else
            f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
        end
        return
    end
    local cx, cy = anchor:GetCenter()
    if not cx then
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
        return
    end
    local ratio = anchor:GetEffectiveScale() / UIParent:GetEffectiveScale()
    cx, cy = cx * ratio, cy * ratio
    local uw, uh = UIParent:GetSize()
    local below = cy > uh / 2
    local h = (cx > uw / 2) and "RIGHT" or "LEFT"
    if below then
        f:SetPoint("TOP" .. h, anchor, "BOTTOM" .. h, 0, -gap)
    else
        f:SetPoint("BOTTOM" .. h, anchor, "TOP" .. h, 0, gap)
    end
end

-------------------------------------------------------------------------------
-- Number input popup (pull seconds / break minutes)
--   opts = { title, suffix, value, presets = {..}, min, max, anchor,
--            acceptText, onAccept = function(v) }
-- Enter = accept, Esc = cancel, a preset chip accepts at once.
-------------------------------------------------------------------------------
local popup

local function BuildPopup()
    local f = CreateFrame("Frame", "GravityUIv2_WMNumberPopup", UIParent)
    f:SetSize(236, 112)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    GUI:Style(f, "window")
    tinsert(UISpecialFrames, "GravityUIv2_WMNumberPopup")

    f.title = W:Text(f, 12)
    f.title:SetPoint("TOPLEFT", 10, -9)

    local close = W:CloseButton(f, function() f:Hide() end)
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -3, -3)

    local eb = CreateFrame("EditBox", nil, f)
    eb:SetSize(64, 22)
    eb:SetPoint("TOPLEFT", 10, -30)
    eb:SetAutoFocus(false)
    eb:SetNumeric(true)
    eb:SetMaxLetters(4)
    eb:SetJustifyH("CENTER")
    GUI:Style(eb, "control")
    T:Bind(eb, function(e, th)
        e:SetFont(th:Font(13))
        e:SetTextColor(th:Accent())
    end, "font")
    eb:SetScript("OnEditFocusGained", function(self) GUI:SetBorderColor(self, T:Accent()) self:HighlightText() end)
    eb:SetScript("OnEditFocusLost", function(self) GUI:SetBorderColor(self, T:Color("border")) end)
    f.edit = eb

    f.suffix = W:Text(f, 12, "textDim")
    f.suffix:SetPoint("LEFT", eb, "RIGHT", 6, 0)

    f.ok = CreateFrame("Button", nil, f)
    f.ok:SetSize(70, 22)
    f.ok:SetPoint("TOPRIGHT", -10, -30)
    WM:StyleButton(f.ok, { variant = "primary" })
    f.okText = WM:ButtonText(f.ok, nil, 12)
    f.okText:SetPoint("CENTER")

    f.chips = {}
    f.hint = W:Text(f, 10, "textDim")
    f.hint:SetPoint("BOTTOMLEFT", 10, 7)
    f.hint:SetText("Enter = start  ·  Esc = cancel")

    local function Accept()
        local v = tonumber(eb:GetText())
        local o = f.opts
        if not (v and o) then return end
        v = math.floor(U.Clamp(v, o.min or 1, o.max or 3600))
        f:Hide()
        PlayClick()
        if o.onAccept then o.onAccept(v) end
    end
    f.Accept = Accept
    eb:SetScript("OnEnterPressed", Accept)
    eb:SetScript("OnEscapePressed", function() f:Hide() end)
    f.ok:SetScript("OnClick", Accept)
    f:SetScript("OnHide", function(self)
        self.edit:ClearFocus()
        self.opts = nil
    end)
    f:Hide()
    return f
end

local function Chip(f, i)
    local c = f.chips[i]
    if c then return c end
    c = CreateFrame("Button", nil, f)
    c:SetSize(40, 20)
    WM:StyleButton(c)
    c.text = WM:ButtonText(c, nil, 11)
    c.text:SetPoint("CENTER")
    c:SetScript("OnClick", function(self)
        local o = f.opts
        if not (o and self.value) then return end
        f:Hide()
        PlayClick()
        if o.onAccept then o.onAccept(self.value) end
    end)
    f.chips[i] = c
    return c
end

function WM:OpenNumberPopup(opts)
    popup = popup or BuildPopup()
    local f = popup
    f.opts = opts
    f.title:SetText(opts.title or "")
    f.suffix:SetText(opts.suffix or "")
    f.okText:SetText(opts.acceptText or "Start")
    f.edit:SetText(tostring(opts.value or ""))
    f.edit:SetMaxLetters((opts.max or 3600) >= 1000 and 4 or 3)
    local presets = opts.presets or {}
    local x = 10
    for i = 1, math.max(#presets, #f.chips) do
        local v = presets[i]
        local c = Chip(f, i)
        if v and v > 0 then
            c.value = v
            c.text:SetText(tostring(v))
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", f, "TOPLEFT", x, -60)
            x = x + 44
            c:Show()
        else
            c.value = nil
            c:Hide()
        end
    end
    f:SetWidth(math.max(236, x + 6))
    f:SetScale(opts.scale or 1)
    WM:PlaceNear(f, opts.anchor, 4)
    f:Show()
    f:Raise()
    f.edit:SetFocus()
    f.edit:HighlightText()
end

function WM:CloseNumberPopup()
    if popup and popup:IsShown() then popup:Hide() end
end

-------------------------------------------------------------------------------
-- Confirmation dialog (our style). The accept click is the hardware event
-- the protected group functions need.
-------------------------------------------------------------------------------
local confirm

local function BuildConfirm()
    local f = CreateFrame("Frame", "GravityUIv2_WMConfirm", UIParent)
    f:SetSize(320, 116)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetToplevel(true)
    f:EnableMouse(true)
    GUI:Style(f, "window")
    tinsert(UISpecialFrames, "GravityUIv2_WMConfirm")

    local accent = W:Tex(f, "ARTWORK")
    accent:SetPoint("TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", -1, -1)
    accent:SetHeight(2)
    f.accent = accent

    f.text = W:Text(f, 13)
    f.text:SetPoint("TOPLEFT", 16, -20)
    f.text:SetPoint("TOPRIGHT", -16, -20)
    f.text:SetJustifyH("CENTER")
    f.text:SetWordWrap(true)

    f.yes = CreateFrame("Button", nil, f)
    f.yes:SetSize(130, 26)
    f.yes:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -6, 14)
    WM:StyleButton(f.yes, { variant = "danger" })
    f.yesText = WM:ButtonText(f.yes, nil, 12)
    f.yesText:SetPoint("CENTER")

    f.no = CreateFrame("Button", nil, f)
    f.no:SetSize(130, 26)
    f.no:SetPoint("BOTTOMLEFT", f, "BOTTOM", 6, 14)
    WM:StyleButton(f.no)
    local noText = WM:ButtonText(f.no, nil, 12)
    noText:SetPoint("CENTER")
    noText:SetText(CANCEL or "Cancel")

    f.yes:SetScript("OnClick", function()
        local fn = f.fn
        f:Hide()
        PlayClick()
        if fn then fn() end
    end)
    f.no:SetScript("OnClick", function() f:Hide() end)
    f:SetScript("OnHide", function(self) self.fn = nil end)
    f:Hide()
    return f
end

function WM:Confirm(text, acceptText, fn, danger)
    confirm = confirm or BuildConfirm()
    local f = confirm
    f.fn = fn
    f.text:SetText(text or "")
    f.yesText:SetText(acceptText or (OKAY or "Okay"))
    U.FrameData(f.yes).variant = (danger == false) and "primary" or "danger"
    WM:PaintButton(f.yes)
    if danger == false then
        f.accent:SetVertexColor(T:Accent())
    else
        f.accent:SetVertexColor(0.85, 0.2, 0.2, 1)
    end
    f:SetHeight(math.max(116, (f.text:GetStringHeight() or 14) + 80))
    f:Show()
    f:Raise()
end
