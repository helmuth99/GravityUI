-------------------------------------------------------------------------------
-- GravityUI - Settings sections
-- Two-column rows inside a card: label on the left, compact control on the
-- right. This is the main building block of every options page.
--
--   local S = L:Section("Health Bar")          -- (via the layout builder)
--   S:Toggle("Smooth bars", get, set, "tooltip")
--   S:Slider("Width", 60, 500, 1, get, set)
--   S:Dropdown("Health color", items, get, set)
--   S:Color("Bar color", get, set, hasAlpha)
--   S:Button("Test", "Play", fn)
--   S:Edit("Aliases", get, set, true)          -- true = full width row
--   S:Custom(label, control, full)
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local T = GUI.Theme

local ROW_H = 38
local HEADER_H = 30
local PAD = 14

local Section = {}

local function ControlWidth(self, full)
    local w = full and self:GetWidth() or self.colW
    return math.floor(math.min(full and 420 or 210, w * 0.55))
end

-- width of a string in the row font (hidden probe, one per section)
local function TextWidth(self, text, size)
    if not text or text == "" then return 0 end
    local p = self.probe
    if not p then
        p = W:Text(self, size or 12)
        p:Hide()
        self.probe = p
    end
    p:SetText(text)
    return p:GetUnboundedStringWidth() or 0
end

-- control width that leaves room for the full label (sliders, dropdowns and
-- edit boxes shrink down to minW before a label gets cut off)
local function FitWidth(self, label, tip, full, minW)
    local w = ControlWidth(self, full)
    if not label then return w end
    local cellW = full and self:GetWidth() or self.colW
    local need = TextWidth(self, label) + (tip and 14 or 0)
    local avail = math.floor(cellW - PAD * 3 - need)
    return math.max(minW or 120, math.min(w, avail))
end

function Section:Row(label, control, tip, full)
    local col, line
    -- full-width controls taller than a row span several lines (color grids)
    local span = 1
    if full then
        -- (half a pixel of slack: scaled heights read back as 26.0001 and
        -- used to take a second line)
        span = math.max(1, math.ceil(((control:GetHeight() or 0) + 11.5) / ROW_H))
        if self.count % 2 == 1 then self.count = self.count + 1 end
        col, line = 0, self.count / 2
        self.count = self.count + 2 * span
    else
        col, line = self.count % 2, math.floor(self.count / 2)
        self.count = self.count + 1
    end
    self.lines = math.max(self.lines, line + span)

    local cellW = full and self:GetWidth() or self.colW
    local cell = CreateFrame("Frame", nil, self.body)
    cell:SetSize(cellW, ROW_H * span)
    cell:SetPoint("TOPLEFT", self.body, "TOPLEFT", col * self.colW, -line * ROW_H)

    -- zebra striping, once per line (a spanned cell is striped as one block)
    if line % 2 == 1 and not self.zebra[line] then
        local z = W:Tex(self.body, "BACKGROUND", 2)
        z:SetPoint("TOPLEFT", 1, -line * ROW_H)
        z:SetPoint("TOPRIGHT", -1, -line * ROW_H)
        z:SetHeight(ROW_H * span)
        z:SetVertexColor(1, 1, 1, 0.022)
        self.zebra[line] = z
    end
    for l = line + 1, line + span - 1 do self.zebra[l] = self.zebra[l] or true end

    control:SetParent(cell)
    control:ClearAllPoints()
    if label then
        control:SetPoint("RIGHT", cell, "RIGHT", -PAD, 0)
    else
        control:SetPoint("LEFT", cell, "LEFT", PAD, 0)
    end

    if label then
        -- label uses all space left of the actual control (toggles are small)
        local maxW = cellW - PAD * 3 - (control:GetWidth() or 0)
        local fs = W:Text(cell, 12)
        fs:SetPoint("LEFT", PAD, 0)
        fs:SetWidth(math.max(40, maxW))
        fs:SetText(label)
        cell.label = fs
        if tip then
            cell:EnableMouse(true)
            W:SetTooltip(cell, label, tip)
            local dot = W:Text(cell, 10, "textDim")
            dot:SetPoint("LEFT", fs, "LEFT", math.min(fs:GetUnboundedStringWidth(), math.max(40, maxW)) + 4, 3)
            dot:SetText("?")
        end
    end
    self.widgets[#self.widgets + 1] = control
    -- make the row findable by the options search (English label: the
    -- search translates it and matches both)
    local O = GUI.Options
    if O and O.buildCtx then
        local text = label
        if not text and control.guiLabel then text = control.guiLabel end
        if not text and control.text and control.text.GetText then text = control.text:GetText() end
        O:RegisterRow(text, self.title, cell)
    end
    self:Fit()
    return control
end

function Section:Fit()
    local h = math.max(self.lines, 1) * ROW_H
    self.body:SetHeight(h)
    self.layoutHeight = HEADER_H + h
    self:SetHeight(self.layoutHeight)
end

function Section:Refresh()
    for _, w in ipairs(self.widgets) do W:Refresh(w) end
end

-- Convenience constructors -----------------------------------------------------
-- Every setter notifies the settings sync, so the options window and the
-- Edit Mode panel always show the same values.
local function Notify(set)
    if not set then return nil end
    return function(...)
        set(...)
        GUI:NotifySettingsChanged()
    end
end

function Section:Toggle(label, get, set, tip)
    return self:Row(label, W:Toggle(self, nil, get, Notify(set)), tip)
end

function Section:Slider(label, minV, maxV, step, get, set, tip, fmt)
    return self:Row(label, W:Slider(self, nil, minV, maxV, step, get, Notify(set), FitWidth(self, label, tip, false, 130), fmt), tip)
end

function Section:Dropdown(label, items, get, set, tip)
    return self:Row(label, W:Dropdown(self, nil, FitWidth(self, label, tip, false, 120), items, get, Notify(set)), tip)
end

function Section:Color(label, get, set, hasAlpha, tip)
    return self:Row(label, W:ColorSwatch(self, nil, get, Notify(set), hasAlpha), tip)
end

function Section:Button(label, text, fn, variant, tip)
    -- wide enough for its own text, never wider than the cell allows
    local maxW = label and FitWidth(self, label, tip, false, 100) or (self.colW - PAD * 2)
    local w = math.min(maxW, math.max(math.min(160, ControlWidth(self)), math.ceil(TextWidth(self, text) + 28)))
    return self:Row(label, W:Button(self, text, w, W.CONTROL_H, fn, variant), tip)
end

function Section:Edit(label, get, set, full, tip)
    return self:Row(label, W:EditBox(self, nil, FitWidth(self, label, tip, full, 120), get, Notify(set)), tip, full)
end

-- Grey out a control while fn() is false (re-checked on every refresh, i.e.
-- after every settings change). Several conditions on the same control are
-- combined (all must be true). Returns the control.
--   S:DependsOn(S:Color("Glow color", ...), function() return db.glow end)
function Section:DependsOn(ctrl, fn)
    if not (ctrl and fn) then return ctrl end
    local deps = ctrl.guiDeps
    if not deps then
        deps = {}
        ctrl.guiDeps = deps
        local base = ctrl.Refresh
        function ctrl:Refresh()
            if base then base(self) end
            local on = true
            for _, f in ipairs(self.guiDeps) do
                local ok, v = pcall(f)
                if ok and not v then on = false break end
            end
            W:SetEnabled(self, on)
        end
    end
    deps[#deps + 1] = fn
    ctrl:Refresh()
    return ctrl
end

-- Several controls depending on the same condition
function Section:DependAll(fn, ...)
    for i = 1, select("#", ...) do self:DependsOn((select(i, ...)), fn) end
end

-- Destructive action: red button that always asks first
function Section:DangerButton(label, text, fn, confirmText, tip)
    return self:Button(label, text, function()
        W:Confirm(confirmText or (GUI:Tr(text) .. "?"), fn)
    end, "danger", tip)
end

function Section:Custom(label, control, full, tip)
    return self:Row(label, control, tip, full)
end

-- Skip a cell so the next control starts in a new line/column
function Section:Skip()
    self.count = self.count + 1
end

-- Width available for a full-width control that still has a label on the left
function Section:FullControlWidth(labelWidth)
    return self:GetWidth() - PAD * 3 - (labelWidth or 150)
end

-------------------------------------------------------------------------------
function W:Section(parent, title, width)
    local s = CreateFrame("Frame", nil, parent)
    s:SetWidth(width)
    Mixin(s, Section)
    s.widgets, s.zebra = {}, {}
    s.title = title
    s.count, s.lines = 0, 0
    s.colW = math.floor(width / 2)

    -- accent heading: font and color in ONE binding (two bindings would run
    -- in undefined order on theme changes)
    local head = W:AccentText(s, 11)
    head:SetPoint("TOPLEFT", 2, -10)
    head:SetText(GUI:Upper(GUI:Tr(title or "")))
    local line = W:Tex(s, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("LEFT", head, "RIGHT", 10, 0)
    line:SetPoint("RIGHT", s, "RIGHT")

    local body = CreateFrame("Frame", nil, s)
    body:SetPoint("TOPLEFT", 0, -HEADER_H)
    body:SetPoint("TOPRIGHT", 0, -HEADER_H)
    GUI:CreateBackdrop(body)
    local div = W:Tex(body, "ARTWORK")
    div:SetWidth(1)
    div:SetPoint("TOP", 0, -8)
    div:SetPoint("BOTTOM", 0, 8)

    T:Bind(s, function(_, th)
        local r, g, b = th:Accent()
        line:SetVertexColor(r, g, b, 0.22)
        local pr, pg, pb = th:Color("panel")
        GUI:SetBackdropColor(body, pr, pg, pb, 0.7)
        GUI:SetBorderColor(body, th:Color("border"))
        div:SetVertexColor(1, 1, 1, 0.045)
    end, "style")

    s.body = body
    s:Fit()
    return s
end
