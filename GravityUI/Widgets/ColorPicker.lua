-------------------------------------------------------------------------------
-- GravityUI - Color Picker
-- Own picker window. Used by every W:ColorSwatch while enabled and, opt-in,
-- for the color pickers other addons open through Blizzard's ColorPickerFrame.
--
--   local CP = GUI.ColorPicker
--   CP:SetupColorPickerAndShow(info)   -- same info contract as Blizzard:
--       r, g, b, opacity, hasOpacity, swatchFunc, opacityFunc, cancelFunc(prev)
--   CP:GetColorRGB() / CP:GetColorAlpha() / CP:GetPreviousValues()
--   CP:SetColor(r, g, b[, a])          -- move the open picker to a color
--   CP:Apply() / CP:Cancel() / CP:IsShown()
--   CP:IsEnabled() / CP:SetEnabled(v)  -- custom picker for GravityUI options
--   CP:IsGlobal()  / CP:SetGlobal(v)   -- "Use for all addons"
--   CP:ClearSaved() / CP:ClearRecent()
--
-- Account-wide data: GUI.db.global.colorpicker = { enabled, global, saved,
-- recent, pos }; colors are { r, g, b, a } (0-1).
--
-- "Use for all addons" (taint notes, checked against Blizzard_ColorPickerFrame
-- of the 12.x client):
--   * hooksecurefunc post-hook on ColorPickerFrame.SetupColorPickerAndShow and
--     HookScript("OnHide"). No Blizzard method is replaced, no field written.
--   * Only pickers opened by addon code are taken over. Blizzard's own secure
--     callers are recognised with issecurevariable() on the frame's
--     previousValues (written by SetupColorPickerAndShow in the caller's
--     execution context) and keep Blizzard's window.
--   * Blizzard's frame stays shown (AceGUI & co. check IsVisible) but is made
--     invisible (SetAlpha / SetScale, restored on hide). Its GLOBAL_MOUSE_DOWN
--     "click outside = cancel" event is unregistered while ours is open;
--     Blizzard's own OnShow registers it again. We never call RegisterEvent.
--   * Colors go back through the ColorSelect API (Content.ColorPicker:
--     SetColorRGB / SetColorAlpha), whose OnColorSelect runs the caller's
--     swatchFunc / opacityFunc. Okay / Cancel call Blizzard's own
--     OnOkay / OnCancel - exactly what its buttons do.
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local U = GUI.Utils
local T = GUI.Theme

local floor, max, min = math.floor, math.max, math.min

local CP = {}
GUI.ColorPicker = CP

local MAX_SAVED, MAX_RECENT = 15, 30
CP.MAX_SAVED, CP.MAX_RECENT = MAX_SAVED, MAX_RECENT

GUI:RegisterGlobalDefaults("colorpicker", {
    enabled = true,    -- GravityUI color options use this picker
    global  = false,   -- also replace Blizzard's picker for other addons
    saved   = {},      -- { {r, g, b, a}, ... } (slots, max 15)
    recent  = {},      -- newest first (max 30)
})

local fallback = { enabled = true, global = false, saved = {}, recent = {} }

-- never cache the table: an import replaces global.colorpicker
local function DB()
    local g = GUI.db and GUI.db.global
    if not g then return fallback end
    if type(g.colorpicker) ~= "table" then g.colorpicker = U.DeepCopy(GUI.defaults.global.colorpicker) end
    local d = g.colorpicker
    if type(d.saved) ~= "table" then d.saved = {} end
    if type(d.recent) ~= "table" then d.recent = {} end
    return d
end

-------------------------------------------------------------------------------
-- Color math
-------------------------------------------------------------------------------
local function HSVtoRGB(h, s, v)
    if s <= 0 then return v, v, v end
    h = (h % 360) / 60
    local i = floor(h)
    local f = h - i
    local p, q, t = v * (1 - s), v * (1 - s * f), v * (1 - s * (1 - f))
    if i == 0 then return v, t, p
    elseif i == 1 then return q, v, p
    elseif i == 2 then return p, v, t
    elseif i == 3 then return p, q, v
    elseif i == 4 then return t, p, v end
    return v, p, q
end

local function RGBtoHSV(r, g, b)
    local hi, lo = max(r, g, b), min(r, g, b)
    local d = hi - lo
    local h = 0
    if d > 0 then
        if hi == r then h = ((g - b) / d) % 6
        elseif hi == g then h = (b - r) / d + 2
        else h = (r - g) / d + 4 end
        h = h * 60
    end
    return h, (hi > 0) and (d / hi) or 0, hi
end

local function Byte(v) return floor(U.Clamp(v, 0, 1) * 255 + 0.5) end

local function Hex(r, g, b)
    return ("%02X%02X%02X"):format(Byte(r), Byte(g), Byte(b))
end

-- "#RGB", "RRGGBB", "RRGGBBAA" (any junk like '#' or spaces stripped)
local function ParseHex(text)
    local s = tostring(text or ""):gsub("[^%x]", "")
    if #s == 3 then s = s:gsub("(%x)", "%1%1") end
    if #s ~= 6 and #s ~= 8 then return nil end
    local r = tonumber(s:sub(1, 2), 16) / 255
    local g = tonumber(s:sub(3, 4), 16) / 255
    local b = tonumber(s:sub(5, 6), 16) / 255
    local a = (#s == 8) and (tonumber(s:sub(7, 8), 16) / 255) or nil
    return r, g, b, a
end

local function Key(c)
    return ("%.3f,%.3f,%.3f,%.3f"):format(c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 1)
end

local function Pack(r, g, b, a)
    return { U.Round(r, 4), U.Round(g, 4), U.Round(b, 4), U.Round(a or 1, 4) }
end

local function SafeCall(fn, ...)
    if type(fn) == "function" then xpcall(fn, geterrorhandler(), ...) end
end

-------------------------------------------------------------------------------
-- State
-------------------------------------------------------------------------------
local state = { h = 0, s = 0, v = 1, a = 1 }
local session            -- { mode = "own"|"blizzard", info, prev, hasOpacity }
local frame, ui          -- window + its parts (built on first use)
local closing = false    -- hiding without cancel semantics
local dirty, lastFlush = false, 0
local last = {}          -- color the callbacks saw last

local function SetStateRGB(r, g, b, a)
    r, g, b = U.Clamp(r or 1, 0, 1), U.Clamp(g or 1, 0, 1), U.Clamp(b or 1, 0, 1)
    local h, s, v = RGBtoHSV(r, g, b)
    -- greys / black carry no hue: keep the current one so the bar does not jump
    if s > 0 and v > 0 then state.h = h end
    if v > 0 then state.s = s end
    state.v = v
    if a then state.a = U.Clamp(a, 0, 1) end
end

function CP:GetColorRGB()
    return HSVtoRGB(state.h, state.s, state.v)
end

function CP:GetColorAlpha()
    return state.a
end

function CP:GetPreviousValues()
    local p = session and session.prev or {}
    return p.r, p.g, p.b, p.a
end

-------------------------------------------------------------------------------
-- Saved / recent colors
-------------------------------------------------------------------------------
local RefreshPalette -- forward

local function AddRecent(r, g, b, a)
    local list = DB().recent
    local c = Pack(r, g, b, a)
    local k = Key(c)
    for i = #list, 1, -1 do
        if type(list[i]) ~= "table" or Key(list[i]) == k then table.remove(list, i) end
    end
    table.insert(list, 1, c)
    while #list > MAX_RECENT do table.remove(list) end
end

-- returns true when stored (false: duplicate or full)
local function AddSaved(r, g, b, a)
    local list = DB().saved
    local c = Pack(r, g, b, a)
    local k = Key(c)
    for _, s in ipairs(list) do
        if type(s) == "table" and Key(s) == k then return false, "duplicate" end
    end
    if #list >= MAX_SAVED then return false, "full" end
    list[#list + 1] = c
    return true
end

function CP:SaveCurrent()
    local r, g, b = self:GetColorRGB()
    local a = (session and session.hasOpacity) and state.a or 1
    local ok, why = AddSaved(r, g, b, a)
    if not ok and why == "full" then
        GUI:Printf("Saved colors are full (%d). Right-click a saved color to remove it.", MAX_SAVED)
    end
    if RefreshPalette then RefreshPalette() end
    return ok
end

function CP:ClearSaved()
    wipe(DB().saved)
    if RefreshPalette then RefreshPalette() end
end

function CP:ClearRecent()
    wipe(DB().recent)
    if RefreshPalette then RefreshPalette() end
end

function CP:GetSaved() return DB().saved end
function CP:GetRecent() return DB().recent end

-------------------------------------------------------------------------------
-- Settings
-------------------------------------------------------------------------------
function CP:IsEnabled()
    return DB().enabled ~= false
end

function CP:IsGlobal()
    local d = DB()
    return d.enabled ~= false and d.global == true
end

-------------------------------------------------------------------------------
-- Blizzard frame helpers (read access + documented widget API only)
-------------------------------------------------------------------------------
local masked   -- { alpha, scale } while we keep Blizzard's frame invisible

local function BlizzFrame()
    return rawget(_G, "ColorPickerFrame")
end

local function BlizzSelect()
    local f = BlizzFrame()
    local content = f and f.Content
    return content and content.ColorPicker
end

local function Unmask()
    local f, m = BlizzFrame(), masked
    masked = nil
    if f and m then
        f:SetScale(m.scale or 1)
        f:SetAlpha(m.alpha or 1)
    end
end

local function Mask(f)
    if not masked then masked = { alpha = f:GetAlpha(), scale = f:GetScale() } end
    f:SetAlpha(0)
    f:SetScale(0.001)   -- clamped to screen: tiny instead of moved away
    -- "click outside = cancel" would close it on every click into our window;
    -- Blizzard's OnShow registers the event again for the next session
    f:UnregisterEvent("GLOBAL_MOUSE_DOWN")
end

-- push our color into Blizzard's ColorSelect: its OnColorSelect handler runs
-- the calling addon's swatchFunc / opacityFunc (live preview)
local function PushToBlizzard(r, g, b, a, rgbChanged, aChanged)
    local sel = BlizzSelect()
    if not sel then return end
    if session.hasOpacity and sel.SetColorAlpha then sel:SetColorAlpha(a) end
    if rgbChanged then
        sel:SetColorRGB(r, g, b)
    elseif aChanged then
        local f = BlizzFrame()
        SafeCall(f and f.opacityFunc)
    end
end

-------------------------------------------------------------------------------
-- Callbacks (coalesced: at most one per frame / 30 ms while dragging)
-------------------------------------------------------------------------------
local function RememberFlushed()
    last.r, last.g, last.b = CP:GetColorRGB()
    last.a = state.a
end

local function Flush()
    dirty = false
    lastFlush = GetTime()
    local s = session
    if not s then return end
    local r, g, b = CP:GetColorRGB()
    local a = state.a
    local rgbChanged = (r ~= last.r or g ~= last.g or b ~= last.b)
    local aChanged = s.hasOpacity and a ~= last.a
    if not rgbChanged and not aChanged then return end
    last.r, last.g, last.b, last.a = r, g, b, a
    if s.mode == "blizzard" then
        PushToBlizzard(r, g, b, a, rgbChanged, aChanged)
    else
        local info = s.info
        if rgbChanged then SafeCall(info.swatchFunc) end
        if aChanged and info.opacityFunc and (info.opacityFunc ~= info.swatchFunc or not rgbChanged) then
            SafeCall(info.opacityFunc)
        end
    end
end

local UpdateVisuals -- forward

local function Changed()
    if UpdateVisuals then UpdateVisuals() end
    dirty = true
end

local function Close(silent)
    if not (frame and frame:IsShown()) then return end
    closing = silent and true or false
    frame:Hide()
    closing = false
end

local function EndSession()
    local s = session
    session = nil
    dirty = false
    return s
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local WIN_W, WIN_H = 452, 528
local PAD, TOP = 14, -58
local SQ = 176                 -- saturation / brightness field
local BAR_W = 16
local SW, SW_STEP, PER_ROW = 24, 28, 15
local RIGHT_X = PAD + SQ + 10 + BAR_W + 10 + BAR_W + 14   -- 256
local RIGHT_W = WIN_W - RIGHT_X - PAD                    -- 182

local function Inner(parent, inset)
    local f = CreateFrame("Frame", nil, parent)
    f:SetPoint("TOPLEFT", inset or 1, -(inset or 1))
    f:SetPoint("BOTTOMRIGHT", -(inset or 1), inset or 1)
    return f
end

local function Checker(parent, w, h, cell)
    local cols, rows = math.ceil(w / cell), math.ceil(h / cell)
    for row = 0, rows - 1 do
        for col = 0, cols - 1 do
            local t = W:Tex(parent, "BACKGROUND", 1)
            t:SetSize(min(cell, w - col * cell), min(cell, h - row * cell))
            t:SetPoint("TOPLEFT", col * cell, -row * cell)
            local v = ((row + col) % 2 == 0) and 0.42 or 0.24
            t:SetVertexColor(v, v, v, 1)
        end
    end
end

local function Bordered(parent, w, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    GUI:CreateBackdrop(f)
    GUI:SetBackdropColor(f, 0, 0, 0, 1)
    GUI:SetBorderColor(f, 0, 0, 0, 1)
    return f
end

-- normalized cursor position over a frame while the left button is held
local function MakeDraggable(f, onPos)
    f:EnableMouse(true)
    local function Update()
        local scale = f:GetEffectiveScale()
        local cx, cy = GetCursorPosition()
        local l, b, w, h = f:GetLeft(), f:GetBottom(), f:GetWidth(), f:GetHeight()
        if not (l and b and w and h) or w <= 0 or h <= 0 or not scale or scale <= 0 then return end
        onPos(U.Clamp((cx / scale - l) / w, 0, 1), U.Clamp((cy / scale - b) / h, 0, 1))
    end
    f:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        Update()
        self:SetScript("OnUpdate", function(s)
            if not IsMouseButtonDown("LeftButton") then
                s:SetScript("OnUpdate", nil)
                return
            end
            Update()
        end)
    end)
    f:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
end

local function ShowTip(owner, title, ...)
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, owner) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(title, 1, 1, 1)
    for i = 1, select("#", ...) do
        local line = select(i, ...)
        if line then GameTooltip:AddLine(line, 0.75, 0.77, 0.8, true) end
    end
    GameTooltip:Show()
end

-- numeric / hex input box styled like our controls
local function Field(parent, width, maxLetters, onCommit, onLive)
    local eb = CreateFrame("EditBox", nil, parent)
    eb:SetSize(width, 22)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(maxLetters)
    eb:SetTextInsets(4, 4, 0, 0)
    eb:SetJustifyH("CENTER")
    GUI:Style(eb, "control")
    T:Bind(eb, function(e, th) th:ApplyFont(e, 12, nil, "text") end, "font")
    local revert = false
    eb:SetScript("OnEditFocusGained", function(self)
        self:HighlightText()
        GUI:SetBorderColor(self, T:Accent())
    end)
    eb:SetScript("OnEditFocusLost", function(self)
        self:HighlightText(0, 0)
        GUI:SetBorderColor(self, T:Color("border"))
        if not revert then onCommit(self:GetText()) end
        revert = false
        if UpdateVisuals then UpdateVisuals() end
    end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEscapePressed", function(self)
        revert = true
        self:ClearFocus()
    end)
    eb:SetScript("OnTextChanged", function(self, userInput)
        if userInput and onLive then onLive(self:GetText()) end
    end)
    return eb
end

local function SelectColor(r, g, b, a)
    if not (session and session.hasOpacity) then a = nil end
    SetStateRGB(r, g, b, a)
    Changed()
end

-- channel edit (1-3 = R/G/B 0-255, 4 = alpha 0-100)
local function SetChannel(idx, text)
    local v = tonumber(text)
    if not v then return end
    if idx == 4 then
        state.a = U.Clamp(v / 100, 0, 1)
    else
        local c = { CP:GetColorRGB() }
        c[idx] = U.Clamp(v, 0, 255) / 255
        SetStateRGB(c[1], c[2], c[3])
    end
    Changed()
end

local function SetHex(text)
    local r, g, b, a = ParseHex(text)
    if r then SelectColor(r, g, b, a) end
end

local function SwatchButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(SW, SW)
    GUI:CreateBackdrop(b)
    b.fill = W:Tex(b, "ARTWORK")
    b.fill:SetPoint("TOPLEFT", 1, -1)
    b.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    b.plus = W:Text(b, 14, "textDim")
    b.plus:SetPoint("CENTER", 0, 1)
    b.plus:SetJustifyH("CENTER")
    b.plus:SetText("+")
    b.plus:Hide()
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    T:Bind(b, function(f, th)
        GUI:SetBackdropColor(f, th:Color("panelLight"))
        GUI:SetBorderColor(f, th:Color("border"))
    end, "style")
    b:SetScript("OnEnter", function(self)
        GUI:SetBorderColor(self, T:Accent())
        if self.tip then self.tip(self) end
    end)
    b:SetScript("OnLeave", function(self)
        GUI:SetBorderColor(self, T:Color("border"))
        GameTooltip:Hide()
    end)
    return b
end

local function SetSwatch(b, c, label)
    b.c = c
    b.label = label
    if c then
        b.fill:SetVertexColor(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
        b.fill:Show()
        b.plus:Hide()
    else
        b.fill:Hide()
    end
    b:Show()
end

local function ColorTip(self, hint)
    local c = self.c
    if not c then return end
    local hex = "#" .. Hex(c[1], c[2], c[3])
    local alpha = (c[4] and c[4] < 0.999) and ("Opacity " .. floor(c[4] * 100 + 0.5) .. "%") or nil
    ShowTip(self, self.label or hex, self.label and hex or nil, alpha, hint)
end

local function ThemeColors()
    local list = {}
    local ar, ag, ab = T:Accent()
    list[#list + 1] = { "Accent", { ar, ag, ab, 1 } }
    for _, k in ipairs({ { "text", "Text" }, { "textDim", "Secondary text" }, { "bg", "Window background" },
                         { "panel", "Panels" }, { "panelLight", "Controls" }, { "border", "Borders" } }) do
        local r, g, b, a = T:Color(k[1])
        list[#list + 1] = { k[2], { r, g, b, a } }
    end
    list[#list + 1] = { "Blue", { 0, 0.643, 1, 1 } }
    list[#list + 1] = { "White", { 1, 1, 1, 1 } }
    list[#list + 1] = { "Grey", { 0.5, 0.5, 0.5, 1 } }
    list[#list + 1] = { "Black", { 0, 0, 0, 1 } }
    list[#list + 1] = { "Gold", { 1, 0.82, 0, 1 } }
    list[#list + 1] = { "Red", { 0.9, 0.2, 0.2, 1 } }
    list[#list + 1] = { "Green", { 0.2, 0.8, 0.3, 1 } }
    list[#list + 1] = { "Transparent", { 1, 1, 1, 0 } }
    return list
end

local function ClassEntries()
    local group = GUI.Colors and GUI.Colors.byKey and GUI.Colors.byKey.class
    local out = {}
    for _, e in ipairs(group and group.entries or {}) do
        if e.available then out[#out + 1] = e end
    end
    return out
end

local function SavePosition()
    local cx, cy = frame:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if not (cx and ux) then return end
    local fs, us = frame:GetEffectiveScale(), UIParent:GetEffectiveScale()
    DB().pos = { x = U.Round(cx * fs / us - ux, 1), y = U.Round(cy * fs / us - uy, 1) }
end

local function Build()
    if frame then return end
    local f = W:Window("GravityUI_ColorPicker", WIN_W, WIN_H, "Color Picker")
    f:SetFrameStrata("FULLSCREEN_DIALOG")   -- above options / Edit Mode windows (toplevel)
    frame = f
    ui = {}
    local pos = DB().pos
    if type(pos) == "table" and tonumber(pos.x) and tonumber(pos.y) then
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "CENTER", pos.x, pos.y)
    end
    f.titleBar:HookScript("OnDragStop", SavePosition)

    ---------------------------------------------------------------- field
    local sq = Bordered(f, SQ, SQ)
    sq:SetPoint("TOPLEFT", PAD, TOP)
    local sqi = Inner(sq)
    local hueLayer = W:Tex(sqi, "ARTWORK", 0)
    hueLayer:SetAllPoints()
    local dark = W:Tex(sqi, "ARTWORK", 1)
    dark:SetAllPoints()
    dark:SetGradient("VERTICAL", CreateColor(0, 0, 0, 1), CreateColor(0, 0, 0, 0))
    local thumbRing = sq:CreateTexture(nil, "OVERLAY", nil, 1)
    thumbRing:SetTexture(GUI.Media.tex.circle)
    thumbRing:SetSize(14, 14)
    thumbRing:SetVertexColor(1, 1, 1, 1)
    local thumbOutline = sq:CreateTexture(nil, "OVERLAY", nil, 0)
    thumbOutline:SetTexture(GUI.Media.tex.circle)
    thumbOutline:SetSize(16, 16)
    thumbOutline:SetPoint("CENTER", thumbRing)
    thumbOutline:SetVertexColor(0, 0, 0, 0.9)
    local thumbFill = sq:CreateTexture(nil, "OVERLAY", nil, 2)
    thumbFill:SetTexture(GUI.Media.tex.circle)
    thumbFill:SetSize(9, 9)
    thumbFill:SetPoint("CENTER", thumbRing)
    MakeDraggable(sq, function(x, y)
        state.s, state.v = x, y
        Changed()
    end)
    ui.sq, ui.hueLayer, ui.sqThumb, ui.sqFill = sq, hueLayer, thumbRing, thumbFill

    ---------------------------------------------------------------- hue
    local hue = Bordered(f, BAR_W, SQ)
    hue:SetPoint("TOPLEFT", sq, "TOPRIGHT", 10, 0)
    local huei = Inner(hue)
    local stops = { { 1, 0, 0 }, { 1, 1, 0 }, { 0, 1, 0 }, { 0, 1, 1 }, { 0, 0, 1 }, { 1, 0, 1 }, { 1, 0, 0 } }
    local segH = (SQ - 2) / 6
    for i = 1, 6 do
        local seg = W:Tex(huei, "ARTWORK")
        seg:SetPoint("TOPLEFT", 0, -(i - 1) * segH)
        seg:SetPoint("TOPRIGHT", 0, -(i - 1) * segH)
        seg:SetHeight(segH)
        local a, b = stops[i], stops[i + 1]
        seg:SetGradient("VERTICAL", CreateColor(b[1], b[2], b[3], 1), CreateColor(a[1], a[2], a[3], 1))
    end
    MakeDraggable(hue, function(_, y)
        state.h = (1 - y) * 360
        Changed()
    end)

    local function BarThumb(bar)
        local o = bar:CreateTexture(nil, "OVERLAY", nil, 0)
        o:SetTexture(GUI.Media.tex.white)
        o:SetSize(BAR_W + 6, 6)
        o:SetVertexColor(0, 0, 0, 1)
        local i = bar:CreateTexture(nil, "OVERLAY", nil, 1)
        i:SetTexture(GUI.Media.tex.white)
        i:SetSize(BAR_W + 4, 2)
        i:SetPoint("CENTER", o)
        i:SetVertexColor(1, 1, 1, 1)
        return o
    end
    ui.hue, ui.hueThumb = hue, BarThumb(hue)

    ---------------------------------------------------------------- alpha
    local alpha = Bordered(f, BAR_W, SQ)
    alpha:SetPoint("TOPLEFT", hue, "TOPRIGHT", 10, 0)
    local alphai = Inner(alpha)
    Checker(alphai, BAR_W - 2, SQ - 2, 7)
    local alphaGrad = W:Tex(alphai, "ARTWORK")
    alphaGrad:SetAllPoints()
    MakeDraggable(alpha, function(_, y)
        state.a = y
        Changed()
    end)
    ui.alpha, ui.alphaGrad, ui.alphaThumb = alpha, alphaGrad, BarThumb(alpha)

    ---------------------------------------------------------------- right column
    local preview = Bordered(f, RIGHT_W, 40)
    preview:SetPoint("TOPLEFT", RIGHT_X, TOP)
    local previ = Inner(preview)
    Checker(previ, RIGHT_W - 2, 38, 10)
    local half = (RIGHT_W - 2) / 2
    local newTex = W:Tex(previ, "ARTWORK")
    newTex:SetPoint("TOPLEFT")
    newTex:SetPoint("BOTTOMLEFT")
    newTex:SetWidth(half)
    local prevBtn = CreateFrame("Button", nil, previ)
    prevBtn:SetPoint("TOPRIGHT")
    prevBtn:SetPoint("BOTTOMRIGHT")
    prevBtn:SetWidth(half)
    local prevTex = W:Tex(prevBtn, "ARTWORK")
    prevTex:SetAllPoints()
    prevBtn:SetScript("OnClick", function()
        local p = session and session.prev
        if p then SelectColor(p.r or 1, p.g or 1, p.b or 1, p.a or 1) end
    end)
    prevBtn:SetScript("OnEnter", function(self) ShowTip(self, "Previous color", "Click to go back to the color you started with.") end)
    prevBtn:SetScript("OnLeave", GameTooltip_Hide)
    ui.newTex, ui.prevTex = newTex, prevTex

    local newLabel = W:Text(f, 10, "textDim")
    newLabel:SetPoint("TOPLEFT", preview, "BOTTOMLEFT", 0, -4)
    newLabel:SetText("New")
    local prevLabel = W:Text(f, 10, "textDim")
    prevLabel:SetPoint("TOPRIGHT", preview, "BOTTOMRIGHT", 0, -4)
    prevLabel:SetJustifyH("RIGHT")
    prevLabel:SetText("Previous")

    -- R / G / B (0-255)
    local cellW = floor((RIGHT_W - 8) / 3)
    ui.channels = {}
    for i, ch in ipairs({ "R", "G", "B" }) do
        local x = RIGHT_X + (i - 1) * (cellW + 4)
        local lbl = W:Text(f, 11, "textDim")
        lbl:SetPoint("TOPLEFT", x, TOP - 66)
        lbl:SetText(ch)
        local box = Field(f, cellW - 14, 3,
            function(text) SetChannel(i, text) end,
            function(text) SetChannel(i, text) end)
        box:SetNumeric(true)
        box:SetPoint("TOPRIGHT", f, "TOPLEFT", x + cellW, TOP - 62)
        ui.channels[i] = box
    end

    -- Hex + opacity
    local hexLbl = W:Text(f, 11, "textDim")
    hexLbl:SetPoint("TOPLEFT", RIGHT_X, TOP - 96)
    hexLbl:SetText("Hex")
    local hex = Field(f, 84, 9, SetHex, function(text)
        local s = tostring(text or ""):gsub("[^%x]", "")
        if #s == 6 or #s == 8 then SetHex(s) end
    end)
    hex:SetPoint("TOPLEFT", f, "TOPLEFT", RIGHT_X + 28, TOP - 92)
    hex:SetScript("OnEnter", function(self)
        ShowTip(self, "Hex color", "Click to select, then Ctrl+C to copy.", "Paste a code with Ctrl+V (RRGGBB or RRGGBBAA).")
    end)
    hex:SetScript("OnLeave", GameTooltip_Hide)
    ui.hex = hex

    local aLbl = W:Text(f, 11, "textDim")
    aLbl:SetPoint("TOPLEFT", RIGHT_X + 120, TOP - 96)
    aLbl:SetText("A%")
    local aBox = Field(f, 40, 3,
        function(text) SetChannel(4, text) end,
        function(text) SetChannel(4, text) end)
    aBox:SetNumeric(true)
    aBox:SetPoint("TOPRIGHT", f, "TOPLEFT", RIGHT_X + RIGHT_W, TOP - 92)
    ui.aLbl, ui.aBox = aLbl, aBox

    local hsv = W:Text(f, 11, "textDim")
    hsv:SetPoint("TOPLEFT", RIGHT_X, TOP - 128)
    hsv:SetWidth(RIGHT_W)
    ui.hsv = hsv

    local btnW = floor((RIGHT_W - 6) / 2)
    local saveBtn = W:Button(f, "Save color", btnW, 22, function() CP:SaveCurrent() end)
    saveBtn:SetPoint("BOTTOMLEFT", sq, "BOTTOMLEFT", RIGHT_X - PAD, 0)
    W:SetTooltip(saveBtn, "Save color", "Store the current color in the next free slot of 'Saved'.")
    local copyBtn = W:Button(f, "Copy hex", btnW, 22, function()
        hex:SetFocus()
        hex:HighlightText()
    end)
    copyBtn:SetPoint("LEFT", saveBtn, "RIGHT", 6, 0)
    W:SetTooltip(copyBtn, "Copy hex", "Selects the hex code - press Ctrl+C to copy it.")

    ---------------------------------------------------------------- palette
    local y = TOP - SQ - 14
    local function Row(title, count, rows)
        local lbl = W:Text(f, 11, "textDim")
        lbl:SetPoint("TOPLEFT", PAD, y)
        lbl:SetText(title)
        y = y - 16
        local list = {}
        for i = 1, count do
            local b = SwatchButton(f)
            local col, row = (i - 1) % PER_ROW, floor((i - 1) / PER_ROW)
            b:SetPoint("TOPLEFT", PAD + col * SW_STEP, y - row * SW_STEP)
            list[i] = b
        end
        y = y - (rows or 1) * SW_STEP - 6
        return list, lbl
    end

    ui.theme = Row("Theme", PER_ROW)
    for _, b in ipairs(ui.theme) do
        b.tip = function(self) ColorTip(self) end
        b:SetScript("OnClick", function(self)
            local c = self.c
            if c then SelectColor(c[1], c[2], c[3], c[4]) end
        end)
    end

    ui.classEntries = ClassEntries()
    ui.class = Row("Class colors", #ui.classEntries)
    for _, b in ipairs(ui.class) do
        b.tip = function(self) ColorTip(self, "Uses your Global Settings > Colors overrides.") end
        b:SetScript("OnClick", function(self)
            local c = self.c
            if c then SelectColor(c[1], c[2], c[3], 1) end
        end)
    end

    ui.saved, ui.savedLabel = Row("Saved", MAX_SAVED)
    for i, b in ipairs(ui.saved) do
        b.tip = function(self)
            if self.c then
                ColorTip(self, "Left-click: use   Right-click: remove")
            else
                ShowTip(self, "Empty slot", "Click to save the current color here.")
            end
        end
        b:SetScript("OnClick", function(self, button)
            if button == "RightButton" then
                if self.c then
                    table.remove(DB().saved, i)
                    RefreshPalette()
                    GameTooltip:Hide()
                end
            elseif self.c then
                SelectColor(self.c[1], self.c[2], self.c[3], self.c[4])
            else
                CP:SaveCurrent()
            end
        end)
    end

    ui.recent, ui.recentLabel = Row("Recent", MAX_RECENT, math.ceil(MAX_RECENT / PER_ROW))
    for _, b in ipairs(ui.recent) do
        b.tip = function(self) ColorTip(self, "Left-click: use   Right-click: save") end
        b:SetScript("OnClick", function(self, button)
            local c = self.c
            if not c then return end
            if button == "RightButton" then
                local ok, why = AddSaved(c[1], c[2], c[3], c[4])
                if not ok and why == "full" then
                    GUI:Printf("Saved colors are full (%d). Right-click a saved color to remove it.", MAX_SAVED)
                end
                RefreshPalette()
            else
                SelectColor(c[1], c[2], c[3], c[4])
            end
        end)
    end
    local recentEmpty = W:Text(f, 11, "textDim")
    recentEmpty:SetPoint("TOPLEFT", ui.recent[1], "TOPLEFT", 2, -6)
    recentEmpty:SetText("Colors you apply show up here.")
    ui.recentEmpty = recentEmpty

    ---------------------------------------------------------------- footer
    local apply = W:Button(f, "Apply", 110, 24, function() CP:Apply() end, "primary")
    apply:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    local cancel = W:Button(f, "Cancel", 96, 24, function() CP:Cancel() end)
    cancel:SetPoint("RIGHT", apply, "LEFT", -8, 0)
    local hint = W:Text(f, 10, "textDim")
    hint:SetPoint("LEFT", f, "BOTTOMLEFT", PAD, PAD + 12)
    hint:SetPoint("RIGHT", cancel, "LEFT", -10, 0)
    hint:SetWordWrap(true)
    hint:SetText("Changes preview live. Cancel restores the previous color.")

    ---------------------------------------------------------------- scripts
    f:SetScript("OnHide", function()
        if closing then return end
        if session then CP:Cancel() end
    end)
    f:SetScript("OnUpdate", function()
        if dirty and GetTime() - lastFlush >= 0.03 then Flush() end
    end)
    T:Bind(f, function() if frame and frame:IsShown() and RefreshPalette then RefreshPalette() end end, "palette")
    GUI:On("COLORS_CHANGED", CP, function() if frame and frame:IsShown() then RefreshPalette() end end)
end

UpdateVisuals = function()
    if not frame then return end
    local r, g, b = CP:GetColorRGB()
    local a = state.a
    local hasA = session and session.hasOpacity

    local hr, hg, hb = HSVtoRGB(state.h, 1, 1)
    ui.hueLayer:SetGradient("HORIZONTAL", CreateColor(1, 1, 1, 1), CreateColor(hr, hg, hb, 1))
    ui.sqThumb:ClearAllPoints()
    ui.sqThumb:SetPoint("CENTER", ui.sq, "BOTTOMLEFT", 1 + state.s * (SQ - 2), 1 + state.v * (SQ - 2))
    ui.sqFill:SetVertexColor(r, g, b, 1)

    ui.hueThumb:ClearAllPoints()
    ui.hueThumb:SetPoint("CENTER", ui.hue, "TOP", 0, -(1 + U.Clamp(state.h / 360, 0, 1) * (SQ - 2)))

    ui.alphaGrad:SetGradient("VERTICAL", CreateColor(r, g, b, 0), CreateColor(r, g, b, 1))
    ui.alphaThumb:ClearAllPoints()
    ui.alphaThumb:SetPoint("CENTER", ui.alpha, "TOP", 0, -(1 + (1 - a) * (SQ - 2)))

    ui.newTex:SetVertexColor(r, g, b, hasA and a or 1)

    local vals = { Byte(r), Byte(g), Byte(b) }
    for i, box in ipairs(ui.channels) do
        if not box:HasFocus() then box:SetText(tostring(vals[i])) end
    end
    if not ui.hex:HasFocus() then ui.hex:SetText("#" .. Hex(r, g, b)) end
    if not ui.aBox:HasFocus() then ui.aBox:SetText(tostring(floor(a * 100 + 0.5))) end
    ui.hsv:SetText(("H %d   S %d%%   B %d%%"):format(floor(state.h + 0.5) % 360, floor(state.s * 100 + 0.5), floor(state.v * 100 + 0.5)))
end

RefreshPalette = function()
    if not frame then return end
    for i, entry in ipairs(ThemeColors()) do
        if ui.theme[i] then SetSwatch(ui.theme[i], entry[2], entry[1]) end
    end
    for i, e in ipairs(ui.classEntries) do
        local r, g, b = 1, 1, 1
        if GUI.Colors then r, g, b = GUI.Colors:Get("class", e.key) end
        SetSwatch(ui.class[i], { r or 1, g or 1, b or 1, 1 }, e.label)
    end
    local d = DB()
    for i, b in ipairs(ui.saved) do
        local c = d.saved[i]
        if type(c) == "table" then
            SetSwatch(b, c, nil)
        else
            SetSwatch(b, nil, nil)
            b.plus:SetShown(i == #d.saved + 1)
        end
    end
    ui.savedLabel:SetText(("Saved  (%d/%d)"):format(#d.saved, MAX_SAVED))
    local n = 0
    for i, b in ipairs(ui.recent) do
        local c = d.recent[i]
        if type(c) == "table" then
            SetSwatch(b, c, nil)
            n = n + 1
        else
            b.c = nil
            b:Hide()
        end
    end
    ui.recentEmpty:SetShown(n == 0)
end

-------------------------------------------------------------------------------
-- Sessions
-------------------------------------------------------------------------------
local function Begin(mode, info)
    Build()
    -- a new request replaces the running one without callbacks (Blizzard's
    -- picker behaves the same); an addon session gives Blizzard's frame back
    local old = EndSession()
    if old and old.mode == "blizzard" and mode ~= "blizzard" then
        local bf = BlizzFrame()
        if bf and bf:IsShown() then bf:Hide() end
    end

    local r = U.Clamp(tonumber(info.r) or 1, 0, 1)
    local g = U.Clamp(tonumber(info.g) or 1, 0, 1)
    local b = U.Clamp(tonumber(info.b) or 1, 0, 1)
    local a = U.Clamp(tonumber(info.opacity) or 1, 0, 1)
    session = {
        mode = mode,
        info = info,
        hasOpacity = info.hasOpacity and true or false,
        prev = { r = info.r, g = info.g, b = info.b, a = info.opacity },
    }
    SetStateRGB(r, g, b, a)
    if r == 0 and g == 0 and b == 0 then state.s = 0 end
    RememberFlushed()
    dirty = false

    local hasA = session.hasOpacity
    ui.alpha:SetShown(hasA)
    ui.aLbl:SetShown(hasA)
    ui.aBox:SetShown(hasA)
    ui.prevTex:SetVertexColor(r, g, b, hasA and a or 1)
    RefreshPalette()
    UpdateVisuals()
    frame:Show()
    frame:Raise()
end

function CP:SetupColorPickerAndShow(info)
    if type(info) ~= "table" then return end
    Begin("own", info)
end

function CP:SetColor(r, g, b, a)
    if not frame then return end
    SetStateRGB(r, g, b, a)
    Changed()
end

function CP:IsShown()
    return frame ~= nil and frame:IsShown()
end

function CP:Apply()
    local s = session
    if not s then
        Close(true)
        return
    end
    -- own mode: the final swatchFunc / opacityFunc below deliver the value
    -- (a Flush first would fire them twice)
    if s.mode == "blizzard" then
        dirty = true
        Flush()
    else
        dirty = false
    end
    local r, g, b = self:GetColorRGB()
    local a = state.a
    AddRecent(r, g, b, s.hasOpacity and a or 1)
    EndSession()
    Close(true)
    if s.mode == "blizzard" then
        local bf = BlizzFrame()
        if bf and bf:IsShown() then
            local sel = BlizzSelect()
            if sel and s.hasOpacity and sel.SetColorAlpha then sel:SetColorAlpha(a) end
            -- Blizzard's own OK handler: swatchFunc, opacityFunc, Hide
            if type(bf.OnOkay) == "function" then
                xpcall(bf.OnOkay, geterrorhandler(), bf)
            elseif bf.Footer and bf.Footer.OkayButton then
                bf.Footer.OkayButton:Click()
            end
            if bf:IsShown() then bf:Hide() end
        end
        Unmask()
    else
        -- same order as Blizzard's OnOkay
        SafeCall(s.info.swatchFunc)
        if s.info.opacityFunc ~= s.info.swatchFunc then SafeCall(s.info.opacityFunc) end
    end
end

function CP:Cancel()
    local s = EndSession()
    Close(true)
    if not s then return end
    if s.mode == "blizzard" then
        local bf = BlizzFrame()
        if bf and bf:IsShown() then
            -- Blizzard's own Cancel handler: cancelFunc(previousValues), Hide
            if type(bf.OnCancel) == "function" then
                xpcall(bf.OnCancel, geterrorhandler(), bf)
            elseif bf.Footer and bf.Footer.CancelButton then
                bf.Footer.CancelButton:Click()
            end
            if bf:IsShown() then bf:Hide() end
        end
        Unmask()
    else
        SafeCall(s.info.cancelFunc, s.prev)
    end
end

-------------------------------------------------------------------------------
-- "Use for all addons"
-------------------------------------------------------------------------------
local hookInstalled = false

-- true when SetupColorPickerAndShow ran in an addon's (tainted) execution
local function OpenedByAddon(bf)
    if type(issecurevariable) ~= "function" then return false end
    for _, key in ipairs({ "previousValues", "swatchFunc", "cancelFunc", "opacityFunc" }) do
        if rawget(bf, key) ~= nil then
            local secure = issecurevariable(bf, key)
            return not secure
        end
    end
    return false
end

local function OnBlizzardSetup(bf, info)
    if not CP:IsGlobal() then return end
    if not OpenedByAddon(bf) then
        -- Blizzard's own UI: give the frame back if we still mask it
        if masked then
            if session and session.mode == "blizzard" then
                EndSession()
                Close(true)
            end
            Unmask()
        end
        return
    end
    if type(info) ~= "table" or not bf:IsShown() then return end
    Mask(bf)
    Begin("blizzard", info)
end

local function OnBlizzardHide()
    Unmask()
    if session and session.mode == "blizzard" then
        -- closed by Blizzard (Escape / its handlers ran) or by the caller
        EndSession()
        Close(true)
    end
end

function CP:InstallGlobalHook()
    if hookInstalled then return true end
    local bf = BlizzFrame()
    if not (bf and type(bf.SetupColorPickerAndShow) == "function") then return false end
    hooksecurefunc(bf, "SetupColorPickerAndShow", OnBlizzardSetup)
    bf:HookScript("OnHide", OnBlizzardHide)
    hookInstalled = true
    return true
end

function CP:IsHookInstalled()
    return hookInstalled
end

local function EnsureHook()
    if not CP:IsGlobal() or CP:InstallGlobalHook() then return end
    -- ColorPickerFrame not created yet: wait for its Blizzard addon
    GUI:RegisterEvent("ADDON_LOADED", CP, function()
        if CP:InstallGlobalHook() then GUI:UnregisterEvent("ADDON_LOADED", CP) end
    end)
end

function CP:SetEnabled(v)
    DB().enabled = v and true or false
    EnsureHook()
end

function CP:SetGlobal(v)
    DB().global = v and true or false
    EnsureHook()
end

GUI:On("GUI_READY", CP, EnsureHook)
