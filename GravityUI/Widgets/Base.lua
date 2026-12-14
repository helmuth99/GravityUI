-------------------------------------------------------------------------------
-- GravityUI - Widget base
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

-- slider format presets (W:Slider / S:Slider fmt argument)
W.PCT = "%pct"        -- value 0-1 shown and typed as percent ("35%")
W.PX  = "%d px"       -- whole pixels
W.SEC = "%.1f s"      -- seconds with one decimal
W.SECS = "%d s"       -- whole seconds
-- sliders where 0 means automatic / unlimited / off: show a word at 0
local function Round(v) return math.floor((v or 0) + 0.5) end
W.AUTO    = function(v) return Round(v) == 0 and "Auto" or ("%d"):format(Round(v)) end
W.AUTO_PX = function(v) return Round(v) == 0 and "Auto" or ("%d px"):format(Round(v)) end
W.NOLIMIT = function(v) return Round(v) == 0 and "No limit" or ("%d"):format(Round(v)) end
W.OFF     = function(v) return Round(v) == 0 and "Off" or ("%d"):format(Round(v)) end
W.OFF_PX  = function(v) return Round(v) == 0 and "Off" or ("%d px"):format(Round(v)) end

-- shared tooltip texts
W.TIP_STRATA = "Drawing layer: frames on a higher layer are drawn above frames on a lower one."

-- Yes / No confirmation (one dialog for every page)
StaticPopupDialogs["GRAVITYUI_CONFIRM"] = StaticPopupDialogs["GRAVITYUI_CONFIRM"] or {
    text = "%s",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, data) if data and data.fn then data.fn() end end,
    -- above the options window, also while it sits higher in Edit Mode
    OnShow = function(self) self:SetFrameStrata("FULLSCREEN_DIALOG") end,
    OnHide = function(self) self:SetFrameStrata("DIALOG") end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}
function W:Confirm(text, fn)
    StaticPopup_Show("GRAVITYUI_CONFIRM", GUI:Tr(text), nil, { fn = fn })
end

-- Localization: font strings of the widgets translate what they are given
-- (GUI:Tr, Core/Locale.lua), so pages and modules keep writing English.
-- fs.guiNoTr = true shows texts as they are (media names, user input).
-- English: nothing is wrapped (no cost).
local function TrSetText(self, text)
    if not self.guiNoTr then text = GUI:Tr(text) end
    return self.guiSetText(self, text)
end
function W:Translatable(fs)
    if fs.guiSetText then return fs end
    if GUI.db and GUI.Locale and not GUI.Locale:IsActive() then return fs end
    fs.guiSetText = fs.SetText
    fs.SetText = TrSetText
    return fs
end

-- Font string bound to the theme font
function W:Text(parent, size, colorKey, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    GUI.Theme:Bind(fs, function(f, T)
        T:ApplyFont(f, size, nil, colorKey or "text")
    end, "font")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return W:Translatable(fs)
end

-- Accent-colored font string
function W:AccentText(parent, size)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    GUI.Theme:Bind(fs, function(f, T)
        T:ApplyFont(f, size)
        f:SetTextColor(T:Accent())
    end, "font")
    fs:SetJustifyH("LEFT")
    return W:Translatable(fs)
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
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(GUI:Tr(title), 1, 1, 1)
        if text then GameTooltip:AddLine(GUI:Tr(text), 0.75, 0.77, 0.8, true) end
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
