-------------------------------------------------------------------------------
-- GravityUI - Castbars + Focus cast sound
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

-------------------------------------------------------------------------------
-- Channel ticks (player castbar only)
-- Thin marks that split a channel into its damage / heal intervals. Haste
-- shortens duration and interval alike, so the tick count stays fixed and the
-- marks sit at i/n of the configured bar width: no time value is ever read.
-- The marks are symmetric, so the channel running backwards (oUF counts the
-- remaining time) and "Reverse fill" need no special handling.
--   n = intervals between the marks (n - 1 marks)
--       ticks at the end of every interval      -> n = ticks
--       first hit at the cast, last at the end  -> n = hits - 1
--   [spellID] = n  or  { n, talentSpellID, n with talent }
-- Only real channels with a fixed count: empowers (Fire Breath, Eternity
-- Surge, ...) show oUF's stage pips instead; channels whose tick count grows
-- with haste (Eye Beam, Void Ray) or varies (Convoke) are left out.
-------------------------------------------------------------------------------
local CHANNEL_TICKS = {
    -- Priest
    [15407]  = 6,                   -- Mind Flay
    [391403] = 4,                   -- Mind Flay: Insanity
    [263165] = 3,                   -- Void Torrent
    [64843]  = 4,                   -- Divine Hymn
    [47757]  = { 2, 193134, 3 },    -- Penance (heal): 3 bolts, first at the cast; Castigation +1
    [47758]  = { 2, 193134, 3 },    -- Penance (damage)
    [373129] = { 2, 193134, 3 },    -- Dark Reprimand (damage)
    [400171] = { 2, 193134, 3 },    -- Dark Reprimand (heal)
    -- Mage
    [5143]   = { 4, 236628, 6 },    -- Arcane Missiles: 5 missiles, first at the cast; Amplification +2
    [205021] = 5,                   -- Ray of Frost
    [314791] = 4,                   -- Shifting Power
    [12051]  = 6,                   -- Evocation
    -- Hunter
    [257044] = { 6, 459794, 9 },    -- Rapid Fire: 7 shots, first at the cast; Quick Draw +3
    -- Warlock
    [234153] = 5,                   -- Drain Life
    [198590] = 5,                   -- Drain Soul
    [755]    = 5,                   -- Health Funnel
    -- Evoker
    [356995] = { 3, 1219723, 4 },   -- Disintegrate: hit at the cast + 3 intervals; Azure Celerity 4
    -- Monk
    [113656] = 4,                   -- Fists of Fury
    [117952] = 4,                   -- Crackling Jade Lightning
    [115175] = 12,                  -- Soothing Mist
    [443028] = 4,                   -- Celestial Conduit
    -- Druid
    [740]    = 4,                   -- Tranquility
    -- Demon Hunter
    [212084] = 10,                  -- Fel Devastation
    -- Death Knight
    [206931] = 3,                   -- Blooddrinker
    -- Racial
    [291944] = 6,                   -- Regeneratin' (Zandalari Troll)
}
UF.CHANNEL_TICKS = CHANNEL_TICKS

local DEFAULT_TICK_COLOR = { 1, 1, 1, 0.6 }
local PREVIEW_TICKS = 5   -- test cast / Edit Mode preview

local function Known(id)
    if not IsPlayerSpell then return false end
    local ok, v = pcall(IsPlayerSpell, id)
    if not ok or (issecretvalue and issecretvalue(v)) then return false end
    return v and true or false
end

local function TickCount(spellID)
    local d = CHANNEL_TICKS[spellID]
    if type(d) == "table" then
        return Known(d[2]) and d[3] or d[1]
    end
    return d
end

-- n = intervals (nil hides). Kept on the bar so option changes re-layout live.
local function LayoutTicks(cb, n)
    cb.guiTickCount = n
    local ticks = cb.guiTicks
    local cdb = UF:UnitDB(cb.guiUnit).castbar
    if not (n and n >= 2 and cdb.enabled and cdb.ticks ~= false) then
        if ticks then
            for i = 1, #ticks do ticks[i]:Hide() end
        end
        return
    end
    if not ticks then
        ticks = {}
        cb.guiTicks = ticks
    end
    -- bar width from the config (mover width minus the icon), never GetWidth
    local px = GUI:Pixel(cb)
    local width = cdb.width - (cdb.icon and (cdb.height + px) or 0)
    if width <= 0 then return end
    local c = cdb.tickColor or DEFAULT_TICK_COLOR
    local tw = math.max(1, math.floor((tonumber(cdb.tickWidth) or 1) + 0.5))
    local half = math.floor(tw / 2) * px
    for i = 1, n - 1 do
        local t = ticks[i]
        if not t then
            -- above the bar texture + latency zone, below spark and texts
            t = cb:CreateTexture(nil, "OVERLAY", nil, -1)
            ticks[i] = t
        end
        local x = math.floor(width * i / n / px + 0.5) * px - half
        t:SetColorTexture(c[1], c[2], c[3], c[4] or 0.6)
        t:SetWidth(tw * px)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", cb, "TOPLEFT", x, 0)
        t:SetPoint("BOTTOMLEFT", cb, "BOTTOMLEFT", x, 0)
        t:Show()
    end
    for i = n, #ticks do ticks[i]:Hide() end
end

local function HideTicks(cb)
    if cb.guiTicks or cb.guiTickCount then LayoutTicks(cb, nil) end
end

-- channel start: spell ID straight from the event (never compared when secret);
-- casts / empowers starting replace the channel and clear the marks. Stops are
-- handled by oUF's castID-matched PostCastStop / Interrupted / Fail and OnHide.
local tickOwner = {}
local function OnPlayerCastStart(_, event, _, _, spellID)
    local cb = UF.castbars.player
    if not cb then return end
    if event ~= "UNIT_SPELLCAST_CHANNEL_START" or (issecretvalue and issecretvalue(spellID))
        or type(spellID) ~= "number" then
        HideTicks(cb)
        return
    end
    LayoutTicks(cb, TickCount(spellID))
end

-------------------------------------------------------------------------------
-- "Spell > Target" (optional per castbar, same technique as the nameplates):
-- the spell part keeps the spell name color, the target part is drawn in the
-- target's class color. UnitSpellTargetName / UnitSpellTargetClass can be
-- secret: the values only go into SetFormattedText / C_ClassColor (engine
-- side), every call is protected, nothing is compared.
-------------------------------------------------------------------------------
local function NameHex(n)
    local c = n.color or { 1, 1, 1 }
    local function B(v) return math.floor((tonumber(v) or 1) * 255 + 0.5) end
    return ("%02x%02x%02x"):format(B(c[1]), B(c[2]), B(c[3]))
end

local function ResetTextColor(cb)
    cb.guiCombined = nil
    local c = UF:UnitDB(cb.guiUnit).castbar.name.color
    cb.Text:SetTextColor(c[1], c[2], c[3])
end

local function SpellTargetColor(unit)
    if not (UnitSpellTargetClass and C_ClassColor and C_ClassColor.GetClassColor) then return nil end
    local okC, cls = pcall(UnitSpellTargetClass, unit)
    if not okC or type(cls) == "nil" then return nil end
    local okG, col = pcall(C_ClassColor.GetClassColor, cls)
    if okG then return col end
    return nil
end

-- true when the text shows "Spell > Target"
local function CastTargetText(cb, unit, displayName)
    local cdb = UF:UnitDB(cb.guiUnit).castbar
    if not cdb.castTarget or type(displayName) == "nil" or not UnitSpellTargetName then return false end
    local ok, target = pcall(GUI.Compat.SpellTargetName, unit)
    if not ok or type(target) == "nil" then return false end
    local fs = cb.Text
    if not pcall(fs.SetFormattedText, fs, "|cff" .. NameHex(cdb.name) .. "%s|r |cff999999>|r %s", displayName, target) then
        return false
    end
    local col = SpellTargetColor(unit)
    if not (col and pcall(fs.SetTextColor, fs, col:GetRGB())) then fs:SetTextColor(1, 1, 1) end
    cb.guiCombined = true
    return true
end

local function PostCastStart(element, unit, _, notInterruptible, displayName)
    if element.TimeText then element.TimeText:SetAlpha(1) end
    -- class color follows the current caster (target / focus change)
    if UF:UnitDB(element.guiUnit).castbar.colorMode == "class" then UpdateColors(element, element.guiUnit) end
    ColorCastbar(element, unit, notInterruptible)
    if not CastTargetText(element, unit, displayName) and element.guiCombined then ResetTextColor(element) end
end

local function PostCastInterruptible(element, unit, _, notInterruptible)
    ColorCastbar(element, unit, notInterruptible)
end

-- "Interrupted" / "Failed": red bar for the hold time, without the frozen
-- remaining-time number (it reappears with the next cast)
local function PostCastFail(element)
    HideTicks(element)
    if element.guiCombined then ResetTextColor(element) end
    element:SetStatusBarColor(Colors(element).failed:GetRGBA())
    if element.TimeText then element.TimeText:SetAlpha(0) end
end

-------------------------------------------------------------------------------
-- Build
-------------------------------------------------------------------------------
function UF:CreateCastbar(frame, unit)
    local cdb = self:UnitDB(unit).castbar
    local label = self.INFO[unit].label
    local boss = self.GROUP_OF and self.GROUP_OF[unit]
    -- options preview (UnitFrames\Preview.lua): no mover, no global name, not
    -- registered; the bar hangs on the preview frame
    local preview = frame.guiPreview
    local holder
    if boss or preview then
        -- boss / arena castbars hang below their frame (no own mover)
        holder = CreateFrame("Frame", nil, frame)
    else
        holder = GUI:CreateMover("Castbar_" .. unit, label .. " Castbar", cdb.width, cdb.height, self.CASTBAR_POS[unit])
        -- Edit Mode "match width of anchor frame" writes the castbar width
        if self.CastbarEditTabs then GUI:SetMoverSettings("Castbar_" .. unit, self:CastbarEditTabs(unit)) end
        GUI:SetMoverResizeHandler("Castbar_" .. unit, function(w)
            local c = UF:UnitDB(unit).castbar
            if c.width ~= w then
                c.width = w
                UF:Refresh(unit)
            end
        end)
    end

    local cb = self:Bar((boss or preview) and frame or UIParent, (not preview) and (self.INFO[unit].name .. "Castbar") or nil)
    cb.guiUnit = unit
    if not preview then
        cb:SetFrameStrata("MEDIUM")
        cb:SetFrameLevel(20)
    end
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

        -- channel ticks: events only, no OnUpdate
        cb.PostCastStop = HideTicks
        cb:HookScript("OnHide", HideTicks)
        if not preview then
            GUI:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", tickOwner, OnPlayerCastStart, "player")
            GUI:RegisterUnitEvent("UNIT_SPELLCAST_START", tickOwner, OnPlayerCastStart, "player")
            GUI:RegisterUnitEvent("UNIT_SPELLCAST_EMPOWER_START", tickOwner, OnPlayerCastStart, "player")
        end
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
    frame.guiCastbar = cb
    if not preview then self.castbars[unit] = cb end
    self:LayoutCastbar(cb, unit, frame)
end

function UF:LayoutCastbar(cb, unit, frame)
    frame = frame or self.frames[unit]
    local udb = self:UnitDB(unit)
    local cdb = udb.castbar
    local px = GUI:Pixel(cb)

    -- size / position: always through the mover (Edit Mode handles anchoring,
    -- e.g. "below the Target Frame, same width"); boss / arena castbars sit below their frame
    local width = cdb.width
    local preview = frame and frame.guiPreview
    if self.GROUP_OF and self.GROUP_OF[unit] and frame then
        width = udb.width
        local h = cb.guiHolder
        local gap = tonumber(cdb.gap) or 3
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, -gap)
        h:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", 0, -gap)
        h:SetHeight(cdb.height)
    end
    if not preview then GUI:SetMoverSize("Castbar_" .. unit, width, cdb.height) end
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
    if not preview then GUI:SetMoverEnabled("Castbar_" .. unit, cdb.enabled) end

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
    local wantTime = t.show and cb.TimeText or nil
    if cb.Time ~= wantTime then
        -- oUF creates / enables the duration text binding only in its Enable:
        -- re-enable the element so the switch applies live
        local live = frame and frame.guiStyled and frame:IsElementEnabled("Castbar")
        if live then frame:DisableElement("Castbar") end
        cb.Time = wantTime
        if live then frame:EnableElement("Castbar") end
    end
    cb.TimeText:SetShown(t.show)

    UpdateColors(cb, unit)
    -- running channel / preview: follow tick options + width live
    if cb.guiTickCount then LayoutTicks(cb, cb.guiTickCount) end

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
    if cdb.castTarget then
        -- "Spell > Target" sample: you as the target, in your class color
        local _, cls = UnitClass("player")
        local col = cls and C_ClassColor and C_ClassColor.GetClassColor(cls)
        cb.Text:SetFormattedText("|cff%s%s|r |cff999999>|r %s", NameHex(cdb.name), self.INFO[unit].label .. " Cast",
            UnitName("player") or "Target")
        if col then cb.Text:SetTextColor(col:GetRGB()) else cb.Text:SetTextColor(1, 1, 1) end
        cb.guiCombined = true
    else
        cb.Text:SetText(self.INFO[unit].label .. " Cast")
        if cb.guiCombined then ResetTextColor(cb) end
    end
    cb.TimeText:SetText("1.4")
    cb.Icon:SetTexture(136243)   -- generic spell icon
    if unit == "player" then LayoutTicks(cb, PREVIEW_TICKS) end
    -- oUF's OnUpdate hides a bar without a real cast: park it while previewing
    local onUpdate = cb:GetScript("OnUpdate")
    if onUpdate then
        cb.guiParkedOnUpdate = onUpdate
        cb:SetScript("OnUpdate", nil)
    end
    cb:Show()
end

-- end of the preview: hand the bar back to oUF
function UF:HideTestCast(cb, unit)
    if cb.guiParkedOnUpdate then
        local frame = self.frames[unit]
        if frame and frame:IsElementEnabled("Castbar") then cb:SetScript("OnUpdate", cb.guiParkedOnUpdate) end
        cb.guiParkedOnUpdate = nil
    end
    cb:Hide()
end

-------------------------------------------------------------------------------
-- Focus cast sound (independent of the focus castbar)
-------------------------------------------------------------------------------
local soundOwner = {}

local function OnFocusCast(_, event, unit)
    local cfg = UF.db.focusSound
    if not cfg.enabled or unit ~= "focus" then return end
    if cfg.onlyInterruptible then
        local notInterruptible
        if event == "UNIT_SPELLCAST_CHANNEL_START" or event == "UNIT_SPELLCAST_EMPOWER_START" then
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

-------------------------------------------------------------------------------
-- Edit Mode "Elements" list: castbars with their own element can be switched
-- on / off there (also while they are off); boss / arena castbars hang below
-- their frames (no element)
-------------------------------------------------------------------------------
if GUI.RegisterOptionalMover then
    for _, unit in ipairs({ "player", "target", "focus", "pet" }) do
        local label = UF.INFO[unit].label
        local function CDB()
            local udb = UF.db and UF:UnitDB(unit)
            return udb and udb.castbar
        end
        GUI:RegisterOptionalMover({
            key = "Castbar_" .. unit, label = label .. " Castbar", category = "Unit Frames",
            desc = "Castbar of the " .. label .. " frame.",
            page = "unitframes", tab = unit,
            isEnabled = function() local c = GUI.db and CDB() return c and c.enabled and true or false end,
            setEnabled = function(on)
                local c = CDB()
                if not c then return end
                c.enabled = on and true or false
                UF:Refresh(unit)
            end,
            isAvailable = function()
                if not UF:IsEnabled() then return false, "Module Unit Frames is off" end
                local udb = UF.db and UF:UnitDB(unit)
                if not (udb and udb.enabled) then return false, label .. " frame is off" end
                return true
            end,
        })
    end
end
