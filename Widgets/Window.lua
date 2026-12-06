-------------------------------------------------------------------------------
-- GravityUI v2 - Window & scroll primitives
--   W:Window(name, width, height, title)   -> draggable themed window with title bar
--   W:ScrollArea(parent)                   -> scroll frame + child with a slim accent scrollbar
--   W:CloseButton(parent)
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local U = GUI.Utils
local T = GUI.Theme

-------------------------------------------------------------------------------
-- Close button (flat X)
-------------------------------------------------------------------------------
function W:CloseButton(parent, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(28, 28)
    local l1 = W:Tex(b, "ARTWORK")
    local l2 = W:Tex(b, "ARTWORK")
    for i, l in ipairs({ l1, l2 }) do
        l:SetSize(14, 2)
        l:SetPoint("CENTER")
        l:SetRotation(math.rad(i == 1 and 45 or -45))
    end
    local function Color(r, g, bl)
        l1:SetVertexColor(r, g, bl, 1)
        l2:SetVertexColor(r, g, bl, 1)
    end
    T:Bind(b, function(_, th) Color(th:Color("textDim")) end, "style")
    b:SetScript("OnEnter", function() Color(1, 0.35, 0.35) end)
    b:SetScript("OnLeave", function() Color(T:Color("textDim")) end)
    b:SetScript("OnClick", function(self)
        PlaySound(SOUNDKIT.IG_MAINMENU_CLOSE)
        if onClick then onClick(self) else parent:Hide() end
    end)
    return b
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
function W:Window(name, width, height, title)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(width, height)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    GUI:Style(f, "window")

    local titleBar = CreateFrame("Frame", nil, f)
    titleBar:SetPoint("TOPLEFT")
    titleBar:SetPoint("TOPRIGHT")
    titleBar:SetHeight(44)
    titleBar:EnableMouse(true)
    titleBar:RegisterForDrag("LeftButton")
    titleBar:SetScript("OnDragStart", function() f:StartMoving() end)
    titleBar:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        f:SetUserPlaced(false)
    end)
    local tbBg = W:Tex(titleBar, "BACKGROUND", 1)
    tbBg:SetAllPoints()
    local accentLine = W:Tex(titleBar, "ARTWORK")
    accentLine:SetPoint("BOTTOMLEFT")
    accentLine:SetPoint("BOTTOMRIGHT")
    accentLine:SetHeight(1)
    T:Bind(titleBar, function(_, th)
        tbBg:SetVertexColor(th:Color("panel"))
        local r, g, b = th:Accent()
        accentLine:SetVertexColor(r, g, b, 0.6)
    end, "style")
    f.titleBar = titleBar

    if title then
        local fs = W:Text(titleBar, 14)
        fs:SetPoint("LEFT", 14, 0)
        fs:SetText(title)
        f.title = fs
    end

    -- child of the title bar so it sits above it (the title bar catches drag clicks)
    local close = W:CloseButton(titleBar, function() f:Hide() end)
    close:SetPoint("RIGHT", titleBar, "RIGHT", -8, 0)
    close:SetFrameLevel(titleBar:GetFrameLevel() + 5)
    f.close = close

    if name then tinsert(UISpecialFrames, name) end
    f:Hide()
    return f
end

-------------------------------------------------------------------------------
-- Scroll area with slim scrollbar
-------------------------------------------------------------------------------
function W:ScrollArea(parent)
    local sf = CreateFrame("ScrollFrame", nil, parent)
    sf:EnableMouseWheel(true)

    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(1, 1)
    sf:SetScrollChild(child)
    sf.child = child

    local bar = CreateFrame("Frame", nil, sf)
    bar:SetWidth(4)
    bar:SetPoint("TOPRIGHT", sf, "TOPRIGHT", -2, -2)
    bar:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", -2, 2)
    local track = W:Tex(bar, "BACKGROUND")
    track:SetAllPoints()
    local thumb = CreateFrame("Frame", nil, bar)
    thumb:SetWidth(4)
    thumb:EnableMouse(true)
    local thumbTex = W:Tex(thumb, "ARTWORK")
    thumbTex:SetAllPoints()
    T:Bind(bar, function(_, th)
        track:SetVertexColor(th:Color("panelLight"))
        local r, g, b = th:Accent()
        thumbTex:SetVertexColor(r, g, b, 0.9)
    end, "style")

    local function Range()
        return math.max(0, child:GetHeight() - sf:GetHeight())
    end

    local function UpdateBar()
        local range = Range()
        if range <= 0 then
            bar:Hide()
            return
        end
        bar:Show()
        local h = bar:GetHeight()
        local th = math.max(24, h * sf:GetHeight() / child:GetHeight())
        thumb:SetHeight(th)
        local pos = (sf:GetVerticalScroll() / range) * (h - th)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", bar, "TOP", 0, -pos)
    end

    function sf:ScrollTo(v)
        self:SetVerticalScroll(U.Clamp(v, 0, Range()))
        UpdateBar()
    end

    sf:SetScript("OnMouseWheel", function(self, delta)
        self:ScrollTo(self:GetVerticalScroll() - delta * 40)
    end)
    sf:SetScript("OnSizeChanged", function(self, w)
        child:SetWidth(w)
        self:ScrollTo(self:GetVerticalScroll())
    end)
    child:SetScript("OnSizeChanged", function() sf:ScrollTo(sf:GetVerticalScroll()) end)

    -- drag the thumb
    thumb:SetScript("OnMouseDown", function(self)
        local _, startY = GetCursorPosition()
        local startScroll = sf:GetVerticalScroll()
        local scale = self:GetEffectiveScale()
        self:SetScript("OnUpdate", function()
            local _, y = GetCursorPosition()
            local delta = (startY - y) / scale
            local h = bar:GetHeight() - self:GetHeight()
            if h > 0 then sf:ScrollTo(startScroll + delta / h * Range()) end
        end)
    end)
    thumb:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)

    sf.UpdateBar = UpdateBar
    return sf, child
end
