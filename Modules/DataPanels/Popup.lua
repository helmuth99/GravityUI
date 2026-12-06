-------------------------------------------------------------------------------
-- GravityUI v2 - Data Panels: list popup (guild members, friends)
--
--   DP.Popup:Open(anchor, {
--       title = "...", hint = "...", empty = "...",
--       columns = { { w = 30 }, { w = 150 }, ... }, headers = { "Lvl", "Name", ... },
--       rows = { { cells = { ... }, onClick = function(button) end }, { section = "Title", color = { r, g, b } } },
--   })
-- Rows scroll with the mouse wheel (max rows: Data Panels > Data Texts).
-- Closes as soon as the mouse is neither over the popup nor its slot.
-------------------------------------------------------------------------------
local _, GUI = ...
local DP = GUI:GetModule("DataPanels")
if not DP then return end

local W = GUI.Widgets
local T = GUI.Theme

local ROW_H, PAD, HEAD_H, HINT_H, MAX_COLS = 18, 8, 22, 18, 6

local P = { offset = 0 }
DP.Popup = P

local frame

local function MaxRows()
    local n = tonumber(DP:DB().popupMaxRows) or 25
    local fit = math.floor((UIParent:GetHeight() * 0.7) / ROW_H)
    if n <= 0 then return fit end
    return math.min(n, fit)
end

local function Build()
    local f = CreateFrame("Frame", "GravityUIv2_DataPanelPopup", UIParent)
    f:SetFrameStrata("TOOLTIP")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:Hide()
    GUI:Style(f, "window")

    f.title = W:Text(f, 12)
    f.title:SetPoint("TOPLEFT", PAD, -PAD)
    f.count = W:Text(f, 10, "textDim")
    f.count:SetPoint("TOPRIGHT", -PAD, -PAD - 1)
    f.count:SetJustifyH("RIGHT")

    f.headers = {}
    for i = 1, MAX_COLS do
        local h = W:Text(f, 10, "textDim")
        h:SetJustifyH("LEFT")
        f.headers[i] = h
    end
    f.line = W:Tex(f, "ARTWORK")
    f.line:SetHeight(1)
    f.line:SetVertexColor(1, 1, 1, 0.08)

    f.hint = W:Text(f, 10, "textDim")
    f.hint:SetPoint("BOTTOMLEFT", PAD, PAD - 2)
    f.emptyText = W:Text(f, 11, "textDim")

    f.rows = {}
    f:SetScript("OnMouseWheel", function(_, delta)
        local data = P.data
        if not data then return end
        local maxOff = math.max(0, #data.rows - MaxRows())
        P.offset = math.min(maxOff, math.max(0, P.offset - delta * 3))
        P:Render()
    end)
    f:SetScript("OnHide", function()
        GUI.Tick:Remove("datapanels:popup")
        P.anchor = nil
    end)
    frame = f
    return f
end

-- background / border / scale from Data Panels > Data Texts (theme by default)
function P:ApplyLook()
    local f = frame
    if not f then return end
    local db = DP:DB()
    local r, g, b, a = T:Color("bg")
    if db.popupBg == "custom" and type(db.popupBgColor) == "table" then
        local c = db.popupBgColor
        r, g, b, a = c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 1
    end
    GUI:SetBackdropColor(f, r, g, b, a)
    local mode = db.popupBorder or "theme"
    GUI:SetBorderSize(f, mode == "none" and 0 or 1)
    if mode == "accent" then
        GUI:SetBorderColor(f, T:Accent())
    elseif mode == "class" then
        local _, class = UnitClass("player")
        GUI:SetBorderColor(f, GUI.Utils.ClassColor(class))
    elseif mode == "custom" and type(db.popupBorderColor) == "table" then
        local c = db.popupBorderColor
        GUI:SetBorderColor(f, c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
    else
        GUI:SetBorderColor(f, T:Color("border"))
    end
    f:SetScale(math.max(0.5, math.min(2, tonumber(db.popupScale) or 1)))
end

local function Row(i)
    local r = frame.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, frame)
    r:SetHeight(ROW_H)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.hl = r:CreateTexture(nil, "BACKGROUND")
    r.hl:SetTexture(GUI.Media.tex.white)
    r.hl:SetAllPoints()
    r.hl:Hide()
    r.cells = {}
    for c = 1, MAX_COLS do
        local fs = W:Text(r, 11)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        r.cells[c] = fs
    end
    r.section = W:Text(r, 11)
    r.section:SetPoint("LEFT", 2, 0)
    r:SetScript("OnEnter", function(self)
        if self.data and self.data.onClick then
            local cr, cg, cb = T:Accent()
            self.hl:SetVertexColor(cr, cg, cb, 0.14)
            self.hl:Show()
        end
    end)
    r:SetScript("OnLeave", function(self) self.hl:Hide() end)
    r:SetScript("OnClick", function(self, button)
        local d = self.data
        if d and d.onClick then
            P:Hide()
            local ok, err = pcall(d.onClick, button)
            if not ok then geterrorhandler()(err) end
        end
    end)
    frame.rows[i] = r
    return r
end

function P:Render()
    local f, data = frame, self.data
    if not (f and data) then return end
    local cols = data.columns or { { w = 200 } }
    local width = PAD * 2
    for _, c in ipairs(cols) do width = width + (c.w or 100) end
    local x = PAD
    for i = 1, MAX_COLS do
        local h, c = f.headers[i], cols[i]
        if c and data.headers and data.headers[i] then
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", x, -PAD - HEAD_H + 4)
            h:SetWidth((c.w or 100) - 4)
            h:SetText(data.headers[i])
            h:Show()
            x = x + (c.w or 100)
        else
            h:Hide()
        end
    end
    local top = PAD + HEAD_H + (data.headers and 14 or 0)
    f.line:ClearAllPoints()
    f.line:SetPoint("TOPLEFT", PAD, -top + 3)
    f.line:SetPoint("TOPRIGHT", -PAD, -top + 3)

    local maxRows = MaxRows()
    local n = #data.rows
    local shown = math.min(n, maxRows)
    for i, r in ipairs(f.rows) do
        if i > shown then
            r:Hide()
            r.data = nil
        end
    end
    for i = 1, shown do
        local d = data.rows[i + self.offset]
        local r = Row(i)
        r.data = d
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", PAD - 2, -top - (i - 1) * ROW_H)
        r:SetPoint("TOPRIGHT", -PAD + 2, -top - (i - 1) * ROW_H)
        r.hl:Hide()
        if d and d.section then
            for _, fs in ipairs(r.cells) do fs:Hide() end
            local c = d.color or { T:Accent() }
            r.section:SetTextColor(c[1] or 1, c[2] or 1, c[3] or 1)
            r.section:SetText(d.section)
            r.section:Show()
        elseif d then
            r.section:Hide()
            local cx = 2
            for c = 1, MAX_COLS do
                local fs, col = r.cells[c], cols[c]
                if col then
                    fs:ClearAllPoints()
                    fs:SetPoint("LEFT", cx, 0)
                    fs:SetWidth((col.w or 100) - 6)
                    fs:SetText(d.cells and d.cells[c] or "")
                    fs:Show()
                    cx = cx + (col.w or 100)
                else
                    fs:Hide()
                end
            end
        end
        r:Show()
    end
    if n == 0 then
        f.emptyText:ClearAllPoints()
        f.emptyText:SetPoint("TOPLEFT", PAD, -top - 2)
        f.emptyText:SetText(data.empty or "Nobody online.")
        f.emptyText:Show()
    else
        f.emptyText:Hide()
    end
    f.count:SetText(n > shown and ("%d-%d of %d  (wheel)"):format(self.offset + 1, self.offset + shown, n) or "")
    f.hint:SetText(data.hint or "")
    local rowsH = math.max(shown, n == 0 and 1 or 0) * ROW_H
    f:SetSize(math.max(width, 260), top + rowsH + HINT_H + PAD)
end

function P:Open(anchor, data)
    local f = frame or Build()
    self:ApplyLook()
    if self.anchor ~= anchor then self.offset = 0 end
    self.anchor, self.data = anchor, data
    f.title:SetText(data.title or "")
    GameTooltip:Hide()
    self:Render()
    f:ClearAllPoints()
    local _, y = anchor:GetCenter()
    local s = anchor:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if y and y * s > UIParent:GetHeight() / 2 then
        f:SetPoint("TOP", anchor, "BOTTOM", 0, -4)
    else
        f:SetPoint("BOTTOM", anchor, "TOP", 0, 4)
    end
    f:Show()
    f:Raise()
    -- close once the mouse left both the popup and its slot
    GUI.Tick:Add("datapanels:popup", function()
        local a = P.anchor
        if not f:IsShown() then return end
        if f:IsMouseOver() or (a and a:IsMouseOver()) then return end
        P:Hide()
    end, 0.25)
end

function P:LeaveAnchor()
    -- the auto-close check handles the rest; nothing to do right away
end

function P:Hide()
    if frame then frame:Hide() end
end

function P:IsShown()
    return frame and frame:IsShown() or false
end
