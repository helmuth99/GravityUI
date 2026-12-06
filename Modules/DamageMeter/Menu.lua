-------------------------------------------------------------------------------
-- GravityUI v2 - Damage Meter: popup menus (window header buttons)
--
--   DM.Menu:Open(anchor, items)      -- opens above the anchor (below when
--                                       there is no room); anchor nil = cursor
--   DM.Menu:Close() / DM.Menu:IsOpenFor(anchor)
--
-- items: list of
--   "-"                                         separator
--   { header = "Text" }                         non-clickable caption
--   { text, onClick, active, disabled, tooltip, timer, children, keepOpen }
--      active / disabled / children may be functions
--   { input = true, text, get, set, min }      numeric edit box
-------------------------------------------------------------------------------
local _, GUI = ...
local DM = GUI:GetModule("DamageMeter")
if not DM then return end

local W = GUI.Widgets
local T = GUI.Theme

local Menu = { panels = {} }
DM.Menu = Menu

local ROW_H, HEAD_H, SEP_H, PAD = 20, 18, 7, 4

local function Value(v, ...)
    if type(v) == "function" then return v(...) end
    return v
end

local catcher
local function Catcher()
    if catcher then return catcher end
    catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(1)
    catcher:RegisterForClicks("AnyUp")
    catcher:SetScript("OnClick", function() Menu:Close() end)
    catcher:Hide()
    return catcher
end

local function NewRow(p)
    local r = CreateFrame("Button", nil, p)
    r:SetHeight(ROW_H)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.hl = W:Tex(r, "BACKGROUND")
    r.hl:SetAllPoints()
    r.hl:Hide()
    r.mark = W:Tex(r, "ARTWORK")
    r.mark:SetSize(2, ROW_H - 8)
    r.mark:SetPoint("LEFT", 1, 0)
    r.text = W:Text(r, 11)
    r.text:SetPoint("LEFT", 9, 0)
    r.right = W:Text(r, 11)
    r.right:SetPoint("RIGHT", -8, 0)
    r.right:SetJustifyH("RIGHT")
    r.arrow = r:CreateTexture(nil, "ARTWORK")
    r.arrow:SetTexture(DM:Icon("back"))
    r.arrow:SetSize(10, 10)
    r.arrow:SetPoint("RIGHT", -6, 0)
    r.arrow:SetTexCoord(1, 0, 0, 1)        -- mirrored: points right
    r.line = W:Tex(r, "ARTWORK")
    r.line:SetHeight(1)
    r.line:SetPoint("LEFT", 6, 0)
    r.line:SetPoint("RIGHT", -6, 0)
    r.line:SetVertexColor(1, 1, 1, 0.12)
    local eb = CreateFrame("EditBox", nil, r)
    eb:SetSize(54, 16)
    eb:SetPoint("RIGHT", -6, 0)
    eb:SetAutoFocus(false)
    eb:SetNumeric(true)
    eb:SetMaxLetters(5)
    eb:SetJustifyH("RIGHT")
    eb:SetTextInsets(4, 4, 0, 0)
    GUI:Style(eb, "control")
    T:Bind(eb, function(e, th) e:SetFont(th:Font(11)); e:SetTextColor(th:Accent()) end, "font")
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self)
        local item = r.item
        local v = tonumber(self:GetText())
        if item and item.set and v then item.set(math.max(item.min or 0, math.floor(v + 0.5))) end
        if item and item.get then self:SetText(tostring(item.get() or "")) end
        self:ClearFocus()
    end)
    r.edit = eb
    r:SetScript("OnEnter", function(self)
        local item = self.item
        if not item or item.header or item.sep then return end
        if not self.disabled then
            local cr, cg, cb = T:Accent()
            self.hl:SetVertexColor(cr, cg, cb, 0.16)
            self.hl:Show()
        end
        Menu:OpenSub(self)
        if item.tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(item.text or "", 1, 1, 1)
            GameTooltip:AddLine(Value(item.tooltip), 0.75, 0.77, 0.8, true)
            GameTooltip:Show()
        end
    end)
    r:SetScript("OnLeave", function(self)
        self.hl:Hide()
        GameTooltip_Hide()
    end)
    r:SetScript("OnClick", function(self)
        local item = self.item
        if not item or item.header or item.sep or item.input or self.disabled then return end
        if item.children then Menu:OpenSub(self, true) return end
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        if not item.keepOpen then Menu:Close() end
        if item.onClick then item.onClick() end
        if item.keepOpen then Menu:RefreshOpen() end
    end)
    return r
end

local function Panel(level)
    local p = Menu.panels[level]
    if p then return p end
    p = CreateFrame("Frame", nil, UIParent)
    p:SetFrameStrata("FULLSCREEN_DIALOG")
    p:SetFrameLevel(20 + level * 10)
    p:SetClampedToScreen(true)
    p:EnableMouse(true)
    GUI:Style(p, "window")
    p.rows = {}
    p.level = level
    p:Hide()
    Menu.panels[level] = p
    return p
end

local function Fill(p, items)
    p.items = items
    local width, y = 110, -PAD
    local probe = p.probe or W:Text(p, 11)
    p.probe = probe
    probe:Hide()
    for i, item in ipairs(items) do
        local r = p.rows[i] or NewRow(p)
        p.rows[i] = r
        if item == "-" then item = { sep = true } end
        r.item = item
        local h = (item.sep and SEP_H) or (item.header and HEAD_H) or ROW_H
        r:SetHeight(h)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, y)
        r:SetPoint("TOPRIGHT", 0, y)
        y = y - h
        r.line:SetShown(item.sep == true)
        r.text:SetShown(not item.sep)
        r.edit:SetShown(item.input == true)
        r.arrow:SetShown(item.children ~= nil)
        local active = Value(item.active)
        local disabled = Value(item.disabled) and true or false
        r.disabled = disabled
        r.text:SetText(item.text or item.header or "")
        r.right:SetText(item.timer or "")
        r.right:SetShown(item.timer ~= nil and not item.children)
        local ar, ag, ab = T:Accent()
        r.mark:SetVertexColor(ar, ag, ab, 1)
        r.mark:SetShown(active and true or false)
        if item.header then
            r.text:SetTextColor(ar, ag, ab, 0.9)
        elseif disabled then
            r.text:SetTextColor(0.45, 0.45, 0.48, 1)
        elseif active then
            r.text:SetTextColor(1, 1, 1, 1)
            r.right:SetTextColor(ar, ag, ab, 1)
        else
            r.text:SetTextColor(T:Color("text"))
            r.right:SetTextColor(ar, ag, ab, 0.85)
        end
        if item.input and item.get then r.edit:SetText(tostring(item.get() or "")) end
        probe:SetText((item.text or item.header or "") .. (item.timer and ("    " .. item.timer) or ""))
        local extra = (item.children and 24) or (item.input and 70) or 24
        width = math.max(width, DM.Num(probe:GetUnboundedStringWidth(), 80) + extra + 10)
        r:Show()
    end
    for i = #items + 1, #p.rows do p.rows[i]:Hide() end
    p:SetSize(math.ceil(width), -y + PAD)
end

function Menu:Close()
    for _, p in pairs(self.panels) do p:Hide() end
    if catcher then catcher:Hide() end
    self.anchor = nil
end

function Menu:IsOpenFor(anchor)
    local p = self.panels[1]
    return p and p:IsShown() and self.anchor == anchor
end

function Menu:Open(anchor, items)
    if self:IsOpenFor(anchor) and anchor then self:Close() return end
    self:Close()
    if not items or #items == 0 then return end
    Catcher():Show()
    local p = Panel(1)
    Fill(p, items)
    p:ClearAllPoints()
    if anchor then
        local top = DM.Num(anchor:GetTop(), 0)
        local room = DM.Num(UIParent:GetTop(), 768) - top
        if room > DM.Num(p:GetHeight(), 0) + 4 then
            p:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, 2)
        else
            p:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -2)
        end
    else
        local x, y = GetCursorPosition()
        local s = UIParent:GetEffectiveScale()
        p:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / s, y / s)
    end
    p:Show()
    self.anchor = anchor
    self.items = items
end

-- re-fill an open menu (keepOpen items)
function Menu:RefreshOpen()
    local p = self.panels[1]
    if p and p:IsShown() and p.items then Fill(p, p.items) end
    local s = self.panels[2]
    if s and s:IsShown() and s.items then Fill(s, s.items) end
end

function Menu:OpenSub(row)
    local level = row:GetParent().level or 1
    local sub = self.panels[level + 1]
    local item = row.item
    if not item or not item.children then
        if sub and sub:IsShown() and sub.owner and sub.owner:GetParent() == row:GetParent() then sub:Hide() end
        return
    end
    sub = Panel(level + 1)
    Fill(sub, Value(item.children) or {})
    sub.owner = row
    sub:ClearAllPoints()
    local right = DM.Num(row:GetRight(), 0)
    if right + DM.Num(sub:GetWidth(), 0) > DM.Num(UIParent:GetRight(), 1024) then
        sub:SetPoint("TOPRIGHT", row, "TOPLEFT", -2, PAD)
    else
        sub:SetPoint("TOPLEFT", row, "TOPRIGHT", 2, PAD)
    end
    sub:Show()
end

GUI:RegisterEvent("PLAYER_REGEN_DISABLED", Menu, function() Menu:Close() end)
