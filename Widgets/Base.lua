-------------------------------------------------------------------------------
-- GravityUI v2 - Widget base
-- Shared helpers for every control. All widgets are plain frames styled with
-- GUI:Style / GUI:CreateBackdrop and bound to the Theme, so the accent color
-- updates live everywhere.
-------------------------------------------------------------------------------
local _, GUI = ...

local W = {}
GUI.Widgets = W

W.ROW_HEIGHT   = 28
W.CONTROL_H    = 24
W.PADDING      = 14
W.SPACING      = 8

-- Font string bound to the theme font
function W:Text(parent, size, colorKey, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    GUI.Theme:Bind(fs, function(f, T)
        T:ApplyFont(f, size, nil, colorKey or "text")
    end, "font")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- Accent-colored font string
function W:AccentText(parent, size)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    GUI.Theme:Bind(fs, function(f, T)
        T:ApplyFont(f, size)
        f:SetTextColor(T:Accent())
    end, "font")
    fs:SetJustifyH("LEFT")
    return fs
end

-- Solid texture helper
function W:Tex(parent, layer, sub)
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub)
    t:SetTexture(GUI.Media.tex.white)
    t:SetSnapToPixelGrid(false)
    t:SetTexelSnappingBias(0)
    return t
end

-- Hover / focus feedback: border turns accent while hovered
function W:AddHover(frame, onEnter, onLeave)
    frame:HookScript("OnEnter", function(self)
        if self.isDisabled then return end
        GUI:SetBorderColor(self, GUI.Theme:Accent())
        if onEnter then onEnter(self) end
    end)
    frame:HookScript("OnLeave", function(self)
        GUI:SetBorderColor(self, GUI.Theme:Color("border"))
        if onLeave then onLeave(self) end
    end)
end

-- Simple tooltip
function W:SetTooltip(frame, title, text)
    frame:HookScript("OnEnter", function(self)
        if not title then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title, 1, 1, 1)
        if text then GameTooltip:AddLine(text, 0.75, 0.77, 0.8, true) end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", GameTooltip_Hide)
end

-- Enable/disable visual state for any widget built here
function W:SetEnabled(frame, enabled)
    frame.isDisabled = not enabled
    frame:SetAlpha(enabled and 1 or 0.4)
    if frame.EnableMouse then frame:EnableMouse(enabled) end
    if frame.OnEnabledChanged then frame:OnEnabledChanged(enabled) end
end

-- Refresh hook: widgets with a getter re-read their value
function W:Refresh(frame)
    if frame and frame.Refresh then frame:Refresh() end
end
