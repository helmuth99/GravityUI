-------------------------------------------------------------------------------
-- GravityUI v2 - Castbars + Focus cast sound
-- Castbars use oUF's castbar element (duration objects / SetTimerDuration,
-- secret-safe). The interruptible state can be secret in instances, so the
-- color is chosen with C_CurveUtil.EvaluateColorFromBoolean (no Lua branch).
-------------------------------------------------------------------------------
local _, GUI = ...
local UF = GUI:GetModule("UnitFrames")
local T = GUI.Theme

-- per castbar color objects (CreateColor) so the client can pick between them
local colors = setmetatable({}, { __mode = "k" })

local function Colors(cb)
    local c = colors[cb]
    if not c then
        c = { fill = CreateColor(1, 1, 1, 1), locked = CreateColor(0.5, 0.5, 0.5, 1), failed = CreateColor(1, 0.2, 0.2, 1) }
        colors[cb] = c
    end
    return c
end

local function UpdateColors(cb, unit)
    local cdb = UF:UnitDB(unit).castbar
    local c = Colors(cb)
    local r, g, b = UF:ResolveColor(cdb.colorMode, cdb.color, unit)
    c.fill:SetRGBA(r, g, b, 1)
    c.locked:SetRGBA(cdb.lockedColor[1], cdb.lockedColor[2], cdb.lockedColor[3], 1)
    c.failed:SetRGBA(cdb.failedColor[1], cdb.failedColor[2], cdb.failedColor[3], 1)
end

local function ColorCastbar(element, unit, notInterruptible)
    local c = Colors(element)
    local secret = issecretvalue and issecretvalue(notInterruptible)
    if element.guiUnit == "player" or (not secret and notInterruptible == nil) then
        element:SetStatusBarColor(c.fill:GetRGBA())
        return
    end
    if secret then
        if C_CurveUtil and C_CurveUtil.EvaluateColorFromBoolean then
            local col = C_CurveUtil.EvaluateColorFromBoolean(notInterruptible, c.locked, c.fill)
            element:SetStatusBarColor(col:GetRGBA())
        else
            element:SetStatusBarColor(c.fill:GetRGBA())
        end
    elseif notInterruptible then
        element:SetStatusBarColor(c.locked:GetRGBA())
    else
        element:SetStatusBarColor(c.fill:GetRGBA())
    end
end

local function PostCastStart(element, unit, _, notInterruptible)
    if element.TimeText then element.TimeText:SetAlpha(1) end
    ColorCastbar(element, unit, notInterruptible)
end

local function PostCastInterruptible(element, unit, _, notInterruptible)
    ColorCastbar(element, unit, notInterruptible)
end

-- "Interrupted" / "Failed": red bar for the hold time, without the frozen
-- remaining-time number (it reappears with the next cast)
local function PostCastFail(element)
    element:SetStatusBarColor(Colors(element).failed:GetRGBA())
    if element.TimeText then element.TimeText:SetAlpha(0) end
end

-------------------------------------------------------------------------------
-- Build
-------------------------------------------------------------------------------
function UF:CreateCastbar(frame, unit)
    local cdb = self:UnitDB(unit).castbar
    local label = self.INFO[unit].label
    local holder = GUI:CreateMover("Castbar_" .. unit, label .. " Castbar", cdb.width, cdb.height, self.CASTBAR_POS[unit])
    -- Edit Mode "match width of anchor frame" writes the castbar width
    if self.CastbarEditTabs then GUI:SetMoverSettings("Castbar_" .. unit, self:CastbarEditTabs(unit)) end
    GUI:SetMoverResizeHandler("Castbar_" .. unit, function(w)
        local c = UF:UnitDB(unit).castbar
        if c.width ~= w then
            c.width = w
            UF:Refresh(unit)
        end
    end)

    local cb = self:Bar(UIParent, self.INFO[unit].name .. "Castbar")
    cb.guiUnit = unit
    cb:SetFrameStrata("MEDIUM")
    cb:SetFrameLevel(20)
    GUI:CreateBackdrop(cb, { shadow = true })

    local iconFrame = CreateFrame("Frame", nil, cb)
    GUI:CreateBackdrop(iconFrame)
    GUI:SetBackdropColor(iconFrame, 0, 0, 0, 1)
    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    cb.Icon = icon
    cb.IconFrame = iconFrame

    local spark = cb:CreateTexture(nil, "OVERLAY")
    spark:SetTexture(GUI.Media.tex.white)
    spark:SetBlendMode("ADD")
    spark:SetVertexColor(1, 1, 1, 0.65)
    spark:SetWidth(2)
    cb.GUISpark = spark

    local textLayer = CreateFrame("Frame", nil, cb)
    textLayer:SetAllPoints(cb)
    textLayer:SetFrameLevel(cb:GetFrameLevel() + 5)
    cb.TimeText = textLayer:CreateFontString(nil, "OVERLAY")
    cb.Text = textLayer:CreateFontString(nil, "OVERLAY")
    cb.Text:SetWordWrap(false)
    cb.TextLayer = textLayer

    if unit == "player" then
        -- latency zone: the part of the cast you can already queue the next
        -- spell into (your ping). Toggle + color in the castbar options.
        local safe = cb:CreateTexture(nil, "ARTWORK")
        safe:SetTexture(GUI.Media.tex.white)
        safe:SetVertexColor(1, 0.2, 0.2, 0.35)
        cb.SafeZone = safe
        cb.guiSafeZone = safe
    end

    cb.timeToHold = 0.6
    cb.smoothing = Enum.StatusBarInterpolation.Immediate
    cb.PostCastStart = PostCastStart
    cb.PostCastInterruptible = PostCastInterruptible
    cb.PostCastFail = PostCastFail
    cb.PostCastInterrupted = PostCastFail

    cb.guiHolder = holder
    cb:Hide()
    if cdb.enabled then frame.Castbar = cb end
    self.castbars[unit] = cb
    self:LayoutCastbar(cb, unit, frame)
end

function UF:LayoutCastbar(cb, unit, frame)
    frame = frame or self.frames[unit]
    local udb = self:UnitDB(unit)
    local cdb = udb.castbar
    local px = GUI:Pixel(cb)

    -- size / position: always through the mover (Edit Mode handles anchoring,
    -- e.g. "below the Target Frame, same width")
    local width = cdb.width
    GUI:SetMoverSize("Castbar_" .. unit, width, cdb.height)
    local iconW = cdb.icon and (cdb.height + px) or 0
    cb:ClearAllPoints()
    do
        local h = cb.guiHolder
        if cdb.icon and cdb.iconSide == "RIGHT" then
            cb:SetPoint("TOPLEFT", h, "TOPLEFT")
            cb:SetPoint("BOTTOMRIGHT", h, "BOTTOMRIGHT", -iconW, 0)
        else
            cb:SetPoint("TOPLEFT", h, "TOPLEFT", iconW, 0)
            cb:SetPoint("BOTTOMRIGHT", h, "BOTTOMRIGHT")
        end
    end
    GUI:SetMoverEnabled("Castbar_" .. unit, cdb.enabled)

    -- how long "Interrupted" / "Failed" stays visible (0 = hide at once)
    cb.timeToHold = tonumber(cdb.failHold) or 0.6

    -- latency zone (player only)
    if cb.guiSafeZone then
        local on = cdb.latency ~= false
        cb.SafeZone = on and cb.guiSafeZone or nil
        if not on then cb.guiSafeZone:Hide() end
        local c = cdb.latencyColor or { 1, 0.2, 0.2, 0.35 }
        cb.guiSafeZone:SetVertexColor(c[1], c[2], c[3], c[4] or 0.35)
    end

    -- look
    cb.guiCustomTexture = (cdb.texture ~= "" and cdb.texture ~= nil) or nil
    if cb.guiCustomTexture then
        cb:SetStatusBarTexture(GUI.Media:Statusbar(cdb.texture))
    else
        cb:SetStatusBarTexture(T:Statusbar())
    end
    cb:SetReverseFill(cdb.reverse)
    GUI:SetBackdropColor(cb, cdb.bgColor[1], cdb.bgColor[2], cdb.bgColor[3], cdb.bgAlpha)
    GUI:SetBorderColor(cb, T:Color("border"))
    GUI:SetShadowShown(cb, T:Get().shadows)
    GUI:SetBorderColor(cb.IconFrame, T:Color("border"))

    local tex = cb:GetStatusBarTexture()
    cb.GUISpark:ClearAllPoints()
    local edge = cdb.reverse and "LEFT" or "RIGHT"
    cb.GUISpark:SetPoint("TOP", tex, "TOP" .. edge)
    cb.GUISpark:SetPoint("BOTTOM", tex, "BOTTOM" .. edge)
    cb.Spark = cdb.spark and cb.GUISpark or nil
    cb.GUISpark:SetShown(cdb.spark)

    cb.IconFrame:ClearAllPoints()
    if cdb.iconSide == "RIGHT" then
        cb.IconFrame:SetPoint("TOPLEFT", cb, "TOPRIGHT", px, 0)
    else
        cb.IconFrame:SetPoint("TOPRIGHT", cb, "TOPLEFT", -px, 0)
    end
    cb.IconFrame:SetSize(cdb.height, cdb.height)
    cb.IconFrame:SetShown(cdb.icon)
    cb.Icon:ClearAllPoints()
    cb.Icon:SetPoint("TOPLEFT", px, -px)
    cb.Icon:SetPoint("BOTTOMRIGHT", -px, px)

    -- texts
    local n, t = cdb.name, cdb.time
    T:ApplyTextFont(cb.Text, n)
    cb.Text:SetTextColor(n.color[1], n.color[2], n.color[3])
    cb.Text:ClearAllPoints()
    cb.Text:SetPoint("LEFT", cb.TextLayer, "LEFT", n.x, n.y)
    cb.Text:SetWidth(math.max(20, cdb.width - iconW - 60))
    cb.Text:SetJustifyH("LEFT")
    cb.Text:SetShown(n.show)

    T:ApplyTextFont(cb.TimeText, t)
    cb.TimeText:SetTextColor(t.color[1], t.color[2], t.color[3])
    cb.TimeText:ClearAllPoints()
    cb.TimeText:SetPoint("RIGHT", cb.TextLayer, "RIGHT", t.x, t.y)
    cb.TimeText:SetJustifyH("RIGHT")
    cb.Time = t.show and cb.TimeText or nil
    cb.TimeText:SetShown(t.show)

    UpdateColors(cb, unit)

    if frame and frame.guiStyled then
        if cdb.enabled and not frame:IsElementEnabled("Castbar") then
            frame.Castbar = cb
            frame:EnableElement("Castbar")
        elseif not cdb.enabled and frame:IsElementEnabled("Castbar") then
            frame:DisableElement("Castbar")
            cb:Hide()
        end
    end
end

-- Preview (unlock / test mode): a static fake cast
function UF:ShowTestCast(cb, unit)
    local cdb = self:UnitDB(unit).castbar
    if not cdb.enabled then cb:Hide() return end
    UpdateColors(cb, unit)
    cb:SetMinMaxValues(0, 1)
    cb:SetValue(0.62)
    cb:SetStatusBarColor(Colors(cb).fill:GetRGBA())
    cb.Text:SetText(self.INFO[unit].label .. " Cast")
    cb.TimeText:SetText("1.4")
    cb.Icon:SetTexture(136243)   -- generic spell icon
    cb:Show()
end

GUI:On("THEME_CHANGED", UF.castbars, function()
    for unit, cb in pairs(UF.castbars) do UpdateColors(cb, unit) end
end)

-------------------------------------------------------------------------------
-- Focus cast sound (independent of the focus castbar)
-------------------------------------------------------------------------------
local soundOwner = {}

local function OnFocusCast(_, event, unit)
    local cfg = UF.db.focusSound
    if not cfg.enabled or unit ~= "focus" then return end
    if cfg.onlyInterruptible then
        local notInterruptible
        if event == "UNIT_SPELLCAST_CHANNEL_START" then
            notInterruptible = select(7, UnitChannelInfo("focus"))
        else
            notInterruptible = select(8, UnitCastingInfo("focus"))
        end
        -- only filter when the flag is readable (it can be secret in instances)
        local secret = issecretvalue and issecretvalue(notInterruptible)
        if not secret and notInterruptible then
            return
        end
    end
    UF:PlayFocusSound()
end

function UF:PlayFocusSound()
    local cfg = self.db.focusSound
    local path = GUI.Media:Sound(cfg.sound)
    if path then
        PlaySoundFile(path, cfg.channel or "Master")
    else
        PlaySound(SOUNDKIT.RAID_WARNING, cfg.channel or "Master")
    end
end

function UF:EnableFocusSound()
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_START", soundOwner, OnFocusCast, "focus")
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", soundOwner, OnFocusCast, "focus")
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_EMPOWER_START", soundOwner, OnFocusCast, "focus")
end
