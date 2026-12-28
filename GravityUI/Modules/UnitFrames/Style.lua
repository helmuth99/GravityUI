-------------------------------------------------------------------------------
-- GravityUI - Unit frame style (oUF style function + layout)
-------------------------------------------------------------------------------
local _, GUI = ...
local UF = GUI:GetModule("UnitFrames")
local T = GUI.Theme
local U = GUI.Utils

local Interp = Enum.StatusBarInterpolation
local issecretvalue = issecretvalue or function() return false end

UF.POINTS = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }
local SLOT_POINT = { left = "LEFT", right = "RIGHT", center = "CENTER" }
local SLOT_JUSTIFY = { left = "LEFT", right = "RIGHT", center = "CENTER" }

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
function UF:Bar(parent, name)
    local sb = CreateFrame("StatusBar", name, parent)
    sb:SetStatusBarTexture(T:Statusbar())
    T:Bind(sb, function(b, th)
        if not b.guiCustomTexture then b:SetStatusBarTexture(th:Statusbar()) end
    end, "texture")
    return sb
end

local function BgTexture(bar)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture(GUI.Media.tex.white)
    -- black shade over the background: darkens secret class colors without
    -- Lua math (see GUI.Colors:PaintHealth)
    local shade = bar:CreateTexture(nil, "BACKGROUND", nil, 1)
    shade:SetAllPoints()
    shade:SetTexture(GUI.Media.tex.white)
    shade:Hide()
    bg.guiShade = shade
    return bg
end

-- class color of a unit (nil when unknown or secret)
-- oUF 14 keeps the active unit in frame.__unit (no .unit field)
function UF:FrameUnit(frame)
    return frame.__unit or frame.unit or frame:GetAttribute("unit")
end

-- players and AI / NPC group members (follower dungeons); other NPCs: nil
function UF:UnitClassColor(unit)
    if not unit then return end
    local class = GUI.Colors:UnitClassFile(unit)
    if not class or (issecretvalue and issecretvalue(class)) then return end
    local r, g, b = GUI.Colors:Class(class)
    if r then return r, g, b end
    local c = C_ClassColor.GetClassColor(class)
    if c then return c:GetRGB() end
end

-- Resolve a color mode ("accent" | "class" | "custom" | "theme") to r, g, b
function UF:ResolveColor(mode, custom, unit, fallbackKey)
    if mode == "accent" then return T:Accent() end
    if mode == "class" then
        local r, g, b = self:UnitClassColor(unit)
        if r then return r, g, b end
        return T:Accent()
    end
    if mode == "custom" and custom then return custom[1], custom[2], custom[3] end
    return T:Color(fallbackKey or "border")
end

-------------------------------------------------------------------------------
-- Texts (left / right / center slot + power text)
-------------------------------------------------------------------------------
function UF:BuildTag(cfg, noStatus)
    local preset = self.TEXTS[cfg.content] or self.TEXTS.none
    local tag = preset.tag
    if tag == "" then return "" end
    if noStatus then
        tag = tag:gsub("%[gui:hp%]", "[gui:hpns]"):gsub("%[gui:perhp%]", "[gui:perhpns]")
            :gsub("%[gui:missinghp%]", "[gui:missinghpns]"):gsub("%[gui:maxhp%]", "[gui:maxhpns]")
    end
    if cfg.color == "class" then
        if tag:find("[gui:name]", 1, true) then
            tag = tag:gsub("%[gui:name%]", "[gui:namecolor][gui:name]")
        else
            tag = "[gui:namecolor]" .. tag
        end
    elseif cfg.color == "power" then
        tag = "[gui:powercolor]" .. tag
    end
    return tag
end

-- "Status in health texts": auto = only while no text slot of this frame
-- shows the status itself; always / never
function UF:HealthWithoutStatus(udb)
    local mode = self.db and self.db.healthStatus or "auto"
    if mode == "always" then return false end
    if mode == "never" then return true end
    for _, slot in pairs(udb and udb.texts or {}) do
        if type(slot) == "table" and slot.content == "status" then return true end
    end
    return false
end

function UF:ApplyText(frame, fs, cfg, anchor, point, justify, maxWidth, noStatus)
    -- font first: oUF updates the tag immediately and needs a font
    self:ApplyTextFont(fs, cfg)
    local tag = self:BuildTag(cfg, noStatus)
    if fs.guiTag ~= tag then
        if fs.guiTag and fs.guiTag ~= "" then frame:Untag(fs) end
        fs.guiTag = tag
        if tag ~= "" then frame:Tag(fs, tag) end
    end
    fs:SetShown(tag ~= "")
    if tag == "" then fs:SetText("") end

    if cfg.color == "custom" then
        local c = cfg.customColor
        fs:SetTextColor(c[1], c[2], c[3])
    else
        fs:SetTextColor(T:Color("text"))
    end
    fs:ClearAllPoints()
    fs:SetPoint(point, anchor, point, cfg.x, cfg.y)
    fs:SetJustifyH(justify)
    if maxWidth then fs:SetWidth(maxWidth) end
    if fs.UpdateTag then fs:UpdateTag() end
end

-- text font: the text's own font / outline, else the frame font + default
-- outline of Frame Style > Bars & Font ("" / "global" = Global Settings)
function UF:ApplyTextFont(fs, cfg, size, fallbackOutline)
    cfg = cfg or {}
    local b = self:Look("bars")
    local face = cfg.font
    if face == nil or face == "" then face = b and b.font or "" end
    local outline = cfg.outline
    if outline == nil or outline == "global" then outline = b and b.outline or "global" end
    T:ApplyFont(fs, size or cfg.size, T:OutlineFlag(outline, fallbackOutline), nil, (face ~= "") and face or nil)
end

-- bar texture of Frame Style > Bars & Font (nil = theme statusbar)
function UF:BarTexture()
    local b = self:Look("bars")
    local name = b and b.texture
    if name and name ~= "" then return GUI.Media:Statusbar(name) end
    return nil
end

local function SetBarTexture(bar, tex)
    bar.guiCustomTexture = tex and true or nil
    bar:SetStatusBarTexture(tex or T:Statusbar())
end

-------------------------------------------------------------------------------
-- Health coloring (shared modes, GUI.Colors:PaintHealth) + border update
-------------------------------------------------------------------------------
-- one reused table (filled per call): PostHealthColor runs on every health update
local healthColors = {}
-- mode + colors of Frame Style > Health (global or the unit frames' own);
-- the gradient modes of the group frames show as class color here
function UF:HealthStyle()
    local h = self:Look("health")
    local mode = h.colorMode
    if not GUI.Colors:IsHealthMode(mode) then mode = "class" end
    healthColors.dark, healthColors.missing, healthColors.custom = h.darkColor, h.missingColor, h.customColor
    return mode, healthColors
end

function UF:HealthColors()
    local _, colors = self:HealthStyle()
    return colors
end

-- Offline / dead players (Global Settings > Unit / Party / Raid Frames >
-- Health > Offline & Dead, FS:StatusColors): offline = offline color with
-- the automatic background, dead / ghost = the dead color as background;
-- "Dim" fades the fill like Party & Raid (offline x0.35, dead x0.5).
-- Only units that show a class color (players, AI / group members); NPCs
-- and secret answers (12.2) keep oUF's colors as before.
local function StatusOf(unit)
    local connected = UnitIsConnected(unit)
    if connected == nil or issecretvalue(connected) then return false end
    if not connected then return "offline" end
    local dead = UnitIsDeadOrGhost(unit)
    if dead == nil or issecretvalue(dead) then return false end
    return dead and "dead" or false
end

-- skipHealthOnlyColor (Core\oUFPatches.lua): pure health events keep the
-- color unless a player just died, came back or went offline
local function KeepHealthColor(element, _, unit)
    if not (element.guiStatusPlayer and unit) then return true end
    return StatusOf(unit) == (element.guiStatus or false)
end

local function PostHealthColor(element, unit, color)
    local r, g, b
    if color then r, g, b = color:GetRGB() end
    local mode, colors = UF:HealthStyle()
    local bg = element.bg
    -- (previews pass no unit)
    local player = unit and GUI.Colors:UnitUsesClassColor(unit) or false
    local status = player and StatusOf(unit) or false
    element.guiStatusPlayer, element.guiStatus = player, status
    local st = status and GUI.FrameStyle:StatusColors()
    if status == "offline" then
        local c = st.offlineColor
        GUI.Colors:PaintHealth(element, bg, "class", colors, c[1], c[2], c[3], bg.guiShade)
    else
        GUI.Colors:PaintHealth(element, bg, mode, colors, r, g, b, bg.guiShade)
        if status == "dead" then
            local c = st.deadColor
            bg:SetVertexColor(c[1], c[2], c[3], 1)
            if bg.guiShade then bg.guiShade:Hide() end
        end
    end
    local fill = element:GetStatusBarTexture()
    if fill then
        local a = 1
        if status and st.dimDeadOffline then a = (status == "offline") and 0.35 or 0.5 end
        fill:SetAlpha(a)
    end

    local frame = element.__owner
    if frame then UF:UpdateBorder(frame, frame.guiUnit, unit, true) end
end

local function PostPowerColor(element, unit, color)
    local r, g, b = 0.4, 0.4, 0.4
    if color then r, g, b = color:GetRGB() end
    element.bg:SetVertexColor(r * 0.2, g * 0.2, b * 0.2, 1)
end

local CLASSIFICATION_KEY = { elite = "elite", rareelite = "elite", rare = "rare", worldboss = "boss" }

-- lazy: skip when the color did not change (hot path: every health update)
function UF:UpdateBorder(frame, unitKey, realUnit, lazy)
    unitKey = unitKey or frame.guiUnit
    if not unitKey then return end
    local bdb = self:UnitDB(unitKey).border
    local r, g, b = self:ResolveColor(bdb.color, bdb.customColor, realUnit or UF:FrameUnit(frame), "border")
    local u = realUnit or UF:FrameUnit(frame)
    if bdb.classification and u then
        local cls = UnitClassification(u)
        local key = cls and not (issecretvalue and issecretvalue(cls)) and CLASSIFICATION_KEY[cls]
        local c = key and self.db.classificationColors[key]
        if c then r, g, b = c[1], c[2], c[3] end
    end
    local bc = frame.guiBorderColor
    if bc then
        if lazy and bc[1] == r and bc[2] == g and bc[3] == b then return end
        bc[1], bc[2], bc[3] = r, g, b
    else
        frame.guiBorderColor = { r, g, b }
    end
    if not frame.guiHoverBorder then
        GUI:SetBorderColor(frame, r, g, b, 1)
    end
end

-------------------------------------------------------------------------------
-- Hover + tooltip
-------------------------------------------------------------------------------
local function OnEnter(self)
    local unitKey = self.guiUnit
    local udb = unitKey and UF:UnitDB(unitKey)
    if not udb then return end

    local hv = udb.hover
    if hv.enabled then
        local r, g, b = UF:ResolveColor(hv.color, hv.customColor, UF:FrameUnit(self))
        if hv.style == "highlight" or hv.style == "both" then
            self.guiHighlight:SetVertexColor(r, g, b, hv.alpha)
            self.guiHighlight:Show()
        end
        if hv.style == "border" or hv.style == "both" then
            self.guiHoverBorder = true
            GUI:SetBorderColor(self, r, g, b, 1)
        end
    end

    local mode = udb.tooltip
    if mode == "never" or (mode == "ooc" and InCombatLockdown()) then return end
    local u = UF:FrameUnit(self)
    if not u or not UnitExists(u) then return end
    GameTooltip_SetDefaultAnchor(GameTooltip, self)
    GameTooltip:SetUnit(u)
    GameTooltip:Show()
end

local function OnLeave(self)
    self.guiHighlight:Hide()
    if self.guiHoverBorder then
        self.guiHoverBorder = nil
        local c = self.guiBorderColor
        if c then GUI:SetBorderColor(self, c[1], c[2], c[3], 1) end
    end
    GameTooltip:Hide()
end

-------------------------------------------------------------------------------
-- Style function (called once per frame by oUF)
-------------------------------------------------------------------------------
function UF:Style(frame, unit)
    GUI.oUFPatch(frame)   -- before oUF enables the elements (Core\oUFPatches.lua)
    local udb = self:UnitDB(unit)
    frame.guiUnit = unit

    frame:RegisterForClicks("AnyUp")
    frame:SetScript("OnEnter", OnEnter)
    frame:SetScript("OnLeave", OnLeave)

    GUI:CreateBackdrop(frame, { shadow = true })
    T:Bind(frame, function(f, th)
        GUI:SetBackdropColor(f, th:Color("panel"))
        GUI:SetShadowShown(f, th:Get().shadows)
        UF:UpdateBorder(f, unit)
    end, "style")

    -- Health
    local health = self:Bar(frame)
    health.bg = BgTexture(health)
    health.colorDisconnected = true
    health.colorTapping = true
    health.colorClass = true
    health.colorReaction = true
    health.colorHealth = true
    health.PostUpdateColor = PostHealthColor
    -- no Unit Frame color mode depends on the health value: pure health
    -- events keep the color (skipHealthOnlyColor: Core\oUFPatches.lua),
    -- unless the offline / dead state of a player changed
    health.skipHealthOnlyColor = KeepHealthColor
    frame.Health = health
    -- the border's classification color followed health ticks before
    frame:RegisterEvent("UNIT_CLASSIFICATION_CHANGED", function(f, _, u)
        if u == f.unit then UF:UpdateBorder(f, f.guiUnit, u, true) end
    end)
    self:ApplyPrediction(frame)

    -- Power (+ separator line)
    local power = self:Bar(frame)
    power.bg = BgTexture(power)
    power.colorPower = true
    power.colorDisconnected = true
    power.frequentUpdates = true
    power.PostUpdateColor = PostPowerColor
    power.skipTickColor = true     -- color unchanged by value ticks (Core\oUFPatches.lua)
    frame.GUIPower = power
    if udb.power.enabled then frame.Power = power end
    local sep = frame:CreateTexture(nil, "BORDER")
    sep:SetTexture(GUI.Media.tex.white)
    frame.PowerSep = sep

    -- Text layers
    local textLayer = CreateFrame("Frame", nil, health)
    textLayer:SetAllPoints(health)
    textLayer:SetFrameLevel(health:GetFrameLevel() + 6)
    frame.TextLayer = textLayer
    frame.GUITexts = {}
    for slot in pairs(SLOT_POINT) do
        local fs = textLayer:CreateFontString(nil, "OVERLAY")
        fs:SetWordWrap(false)
        frame.GUITexts[slot] = fs
    end
    local powerLayer = CreateFrame("Frame", nil, power)
    powerLayer:SetAllPoints(power)
    powerLayer:SetFrameLevel(power:GetFrameLevel() + 6)
    frame.PowerText = powerLayer:CreateFontString(nil, "OVERLAY")
    frame.PowerText:SetWordWrap(false)

    -- Mouseover highlight
    local hl = textLayer:CreateTexture(nil, "BACKGROUND")
    hl:SetAllPoints(health)
    hl:SetTexture(GUI.Media.tex.white)
    hl:SetBlendMode("ADD")
    hl:Hide()
    frame.guiHighlight = hl

    if unit ~= "player" then
        frame.Range = { insideAlpha = 1, outsideAlpha = self:RangeAlpha(unit) }
    end

    self:CreateIndicators(frame, unit)
    self:CreatePortrait(frame, unit)
    if unit == "player" then self:CreateClassPower(frame) end
    self:CreateAuras(frame, unit)
    self:CreateDispel(frame, unit)
    if udb.castbar then self:CreateCastbar(frame, unit) end
    -- arena: spec icon, PvP trinket, arena prep text (Arena.lua)
    if self.IS_ARENA and self.IS_ARENA[unit] and self.CreateArenaExtras then self:CreateArenaExtras(frame, unit) end

    self:Layout(frame, unit)
    frame.guiStyled = true
end

-------------------------------------------------------------------------------
-- Absorbs (oUF Health sub-widgets, created up front; the options switch them
-- live). Shared look + schema with Party & Raid (Core\Absorbs.lua, one table
-- for all unit frames: UF:AbsorbCfg()):
--   shield         clamped by the heal prediction calculator to the missing
--                  health: starts at the fill edge, never leaves the bar; the
--                  part that does not fit marks the end of the bar (glow / line)
--   heal absorb    eats into the current health from the fill edge backwards
--   incoming heals from the fill edge into the missing health
--   max health     the temporarily lost maximum health from the end of the bar
--   absorb bars    thin bars with the whole shield / heal absorb amount
-- All amounts go straight from the calculator into StatusBars (secret-safe).
-------------------------------------------------------------------------------
local function ClampModes(health)
    local E = Enum
    if E.UnitDamageAbsorbClampMode and E.UnitDamageAbsorbClampMode.MissingHealth then
        health.damageAbsorbClampMode = E.UnitDamageAbsorbClampMode.MissingHealth
    end
    if E.UnitHealAbsorbClampMode and E.UnitHealAbsorbClampMode.CurrentHealth then
        health.healAbsorbClampMode = E.UnitHealAbsorbClampMode.CurrentHealth
    end
    if E.UnitIncomingHealClampMode and E.UnitIncomingHealClampMode.MissingHealth then
        health.incomingHealClampMode = E.UnitIncomingHealClampMode.MissingHealth
    end
    health.incomingHealOverflow = 1
end

local function SubBar(health, tex)
    local sb = CreateFrame("StatusBar", nil, health)
    sb:SetStatusBarTexture(tex)
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(0)
    sb:Hide()
    return sb
end

-- Health.PostUpdate: the absorb bars get the full amounts
local function HealthPostUpdate(element, unit, _, max)
    local frame = element.__owner
    if frame and frame.GUIStrips then GUI.Absorbs.UpdateStrips(frame.GUIStrips, unit, max) end
end

local function BuildPrediction(frame)
    if frame.GUIAbsorb then return end
    local health = frame.Health
    -- 12.2: the bars sit in a clip frame over the health bar (Core\Absorbs.lua)
    local parent = GUI.is122 and GUI.Absorbs.ClipFrame122(health) or health
    frame.GUIPrediction = SubBar(parent, GUI.Media.tex.white)
    frame.GUIAbsorb = SubBar(parent, GUI.Media.tex.stripe)
    frame.GUIHealAbsorb = SubBar(parent, GUI.Media.tex.white)
    frame.GUIMaxLoss = SubBar(parent, GUI.Media.tex.stripe)
    frame.GUIMaxLoss:SetAllPoints(health)
    -- over-absorb indicator (alpha set by oUF from the "clamped" flag)
    local over = frame.GUIAbsorb:CreateTexture(nil, "OVERLAY", nil, 2)
    over:SetAlpha(0)
    frame.GUIOverAbsorb = over
    if GUI.is122 then
        -- 12.2: the calculator's amounts / flags may lack the capability
        -- the setters ask for: guarded setters (Core\Absorbs.lua)
        local G = GUI.Absorbs.Guard122
        G(frame.GUIPrediction, "HealingAll", health)
        G(frame.GUIAbsorb, "DamageAbsorb", health)
        G(frame.GUIHealAbsorb, "HealAbsorb", health)
        G(frame.GUIMaxLoss, "TempLoss", health)
        G(over, "OverDamageAbsorbIndicator", health)
    end
    frame.GUIStrips = GUI.Absorbs.NewStrips(frame, health:GetFrameLevel() + 7)
    health.PostUpdate = HealthPostUpdate
end

-- which widgets oUF gets (it reads them in its Health Enable)
function UF:ApplyPrediction(frame)
    BuildPrediction(frame)
    local health, ab = frame.Health, self:Absorbs()
    ClampModes(health)
    local shield = ab.shield.enabled and true or false
    local glow = shield and ab.shield.overshield and true or false
    local heal = ab.healAbsorb.enabled and true or false
    local pred = ab.prediction.enabled and true or false
    local loss = ab.maxHealthLoss.enabled and true or false
    health.DamageAbsorb = shield and frame.GUIAbsorb or nil
    health.OverDamageAbsorbIndicator = glow and frame.GUIOverAbsorb or nil
    health.HealAbsorb = heal and frame.GUIHealAbsorb or nil
    health.HealingAll = pred and frame.GUIPrediction or nil
    health.TempLoss = loss and frame.GUIMaxLoss or nil
    frame.GUIAbsorb:SetShown(shield)
    frame.GUIOverAbsorb:SetShown(glow)
    frame.GUIHealAbsorb:SetShown(heal)
    frame.GUIPrediction:SetShown(pred)
    frame.GUIMaxLoss:SetShown(loss)
end

-- kept for callers of the old API
function UF:EnsureAbsorbs(frame) self:ApplyPrediction(frame) end

-- signature of the widget setup oUF reads in its Health Enable
local function PredictionSig(health)
    return (health.DamageAbsorb and "s" or "-") .. (health.OverDamageAbsorbIndicator and "g" or "-")
        .. (health.HealAbsorb and "h" or "-") .. (health.HealingAll and "p" or "-") .. (health.TempLoss and "l" or "-")
end

local function Paint(sb, cfg)
    local c = cfg.color or { 1, 1, 1 }
    sb:SetStatusBarColor(c[1], c[2], c[3], tonumber(cfg.alpha) or 1)
end

local function LayoutPrediction(frame, udb, innerW)
    local health = frame.Health
    local ab = UF:Absorbs()
    local A = GUI.Absorbs
    local barTex = UF:BarTexture() or T:Statusbar()
    -- grow away from the health end (left edge of the texture with reverse fill)
    local tex, rev = health:GetStatusBarTexture(), udb.healthReverse and true or false
    for _, sb in ipairs({ frame.GUIAbsorb, frame.GUIPrediction }) do
        sb:ClearAllPoints()
        sb:SetPoint("TOP")
        sb:SetPoint("BOTTOM")
        sb:SetPoint(rev and "RIGHT" or "LEFT", tex, rev and "LEFT" or "RIGHT")
        sb:SetReverseFill(rev)
        sb:SetWidth(innerW)
    end
    frame.GUIAbsorb:SetStatusBarTexture(A.ShieldTexture(ab.shield, barTex))
    Paint(frame.GUIAbsorb, ab.shield)
    frame.GUIPrediction:SetStatusBarTexture(A.Texture(ab.prediction.texture, "flat", barTex))
    Paint(frame.GUIPrediction, ab.prediction)
    local healAbsorb = frame.GUIHealAbsorb
    healAbsorb:ClearAllPoints()
    healAbsorb:SetPoint("TOP")
    healAbsorb:SetPoint("BOTTOM")
    healAbsorb:SetPoint(rev and "LEFT" or "RIGHT", tex, rev and "LEFT" or "RIGHT")
    healAbsorb:SetReverseFill(not rev)
    healAbsorb:SetWidth(innerW)
    healAbsorb:SetStatusBarTexture(A.Texture(ab.healAbsorb.texture, "flat", barTex))
    Paint(healAbsorb, ab.healAbsorb)
    -- over-absorb indicator at the far end of the bar (glow or line)
    local over = frame.GUIOverAbsorb
    local size = A.StyleOvershield(over, ab.shield)
    over:ClearAllPoints()
    over:SetPoint("TOP", health, "TOP")
    over:SetPoint("BOTTOM", health, "BOTTOM")
    local x = (size < 8) and 0 or (rev and -2 or 2)
    over:SetPoint(rev and "LEFT" or "RIGHT", health, rev and "LEFT" or "RIGHT", x, 0)
    over:SetWidth(size)
    -- lost maximum health: from the far end of the bar inwards
    local loss = frame.GUIMaxLoss
    loss:SetReverseFill(not rev)
    loss:SetStatusBarTexture(A.Texture(ab.maxHealthLoss.texture, "stripes", barTex))
    Paint(loss, ab.maxHealthLoss)
    A.LayoutStrips(frame.GUIStrips, ab, frame, health, barTex, rev)
end

-------------------------------------------------------------------------------
-- Layout (sizes, power, texts, colors) - also used for live refresh
-------------------------------------------------------------------------------
function UF:Layout(frame, unit)
    local udb = self:UnitDB(unit)
    local db = self.db
    local px = GUI:Pixel(frame)
    local bsize = udb.border.size
    local inset = px * math.max(bsize, 0)

    frame:SetSize(udb.width, udb.height)
    -- (options preview frames have no mover)
    if not frame.guiPreview then GUI:SetMoverSize("UF_" .. unit, udb.width, udb.height) end
    GUI:SetBorderSize(frame, bsize)
    self:UpdateBorder(frame, unit)

    local pcfg = udb.power
    local showPower = pcfg.enabled
    local powerH = showPower and pcfg.height or 0
    local gap = showPower and (powerH + math.max(px, inset)) or 0

    local health = frame.Health
    health:ClearAllPoints()
    if showPower and pcfg.position == "TOP" then
        health:SetPoint("TOPLEFT", inset, -(inset + gap))
        health:SetPoint("BOTTOMRIGHT", -inset, inset)
    else
        health:SetPoint("TOPLEFT", inset, -inset)
        health:SetPoint("BOTTOMRIGHT", -inset, inset + gap)
    end
    health:SetReverseFill(udb.healthReverse)
    health:SetAlpha(udb.healthOpacity)
    -- bars & font (Frame Style): texture before the absorbs anchor to the fill
    local bars = self:Look("bars")
    local barTex = self:BarTexture()
    SetBarTexture(health, barTex)
    SetBarTexture(frame.GUIPower, barTex)
    health.smoothing = (bars and bars.smooth ~= false) and Interp.ExponentialEaseOut or Interp.Immediate

    local innerW = udb.width - inset * 2
    local hadSig = PredictionSig(health)
    self:ApplyPrediction(frame)
    -- oUF reads the sub-widgets + clamp modes only in the Health Enable:
    -- re-enable on a live switch
    if frame.guiStyled and hadSig ~= PredictionSig(health) and frame:IsElementEnabled("Health") then
        frame:DisableElement("Health")
        frame:EnableElement("Health")
    end
    LayoutPrediction(frame, udb, innerW)

    local power = frame.GUIPower
    power:ClearAllPoints()
    if pcfg.position == "TOP" then
        power:SetPoint("TOPLEFT", inset, -inset)
        power:SetPoint("TOPRIGHT", -inset, -inset)
    else
        power:SetPoint("BOTTOMLEFT", inset, inset)
        power:SetPoint("BOTTOMRIGHT", -inset, inset)
    end
    power:SetHeight(math.max(powerH, 1))
    power:SetReverseFill(pcfg.reverse)
    power:SetAlpha(pcfg.opacity)
    power.smoothing = health.smoothing

    local sep = frame.PowerSep
    sep:ClearAllPoints()
    if pcfg.position == "TOP" then
        sep:SetPoint("TOPLEFT", power, "BOTTOMLEFT")
        sep:SetPoint("TOPRIGHT", power, "BOTTOMRIGHT")
    else
        sep:SetPoint("BOTTOMLEFT", power, "TOPLEFT")
        sep:SetPoint("BOTTOMRIGHT", power, "TOPRIGHT")
    end
    sep:SetHeight(math.max(px, inset))
    local br = frame.guiBorderColor or { T:Color("border") }
    sep:SetVertexColor(br[1], br[2], br[3], 1)

    if showPower then
        if not frame.Power then frame.Power = power end
        if frame.guiStyled and not frame:IsElementEnabled("Power") then frame:EnableElement("Power") end
        power:Show()
        sep:Show()
    else
        if frame:IsElementEnabled("Power") then frame:DisableElement("Power") end
        power:Hide()
        sep:Hide()
    end

    -- texts
    local noStatus = self:HealthWithoutStatus(udb)
    for slot, fs in pairs(frame.GUITexts) do
        local maxW = (slot == "center") and math.floor(udb.width * 0.8) or math.floor(udb.width * 0.62)
        self:ApplyText(frame, fs, udb.texts[slot], frame.TextLayer, SLOT_POINT[slot], SLOT_JUSTIFY[slot], maxW, noStatus)
    end
    local pt = udb.powerText
    local ppoint = (pt.x < 0 and "RIGHT") or (pt.x > 0 and "LEFT") or "CENTER"
    self:ApplyText(frame, frame.PowerText, pt, power, ppoint, ppoint == "CENTER" and "CENTER" or ppoint)
    if not showPower then frame.PowerText:Hide() end

    if frame.Range then frame.Range.outsideAlpha = self:RangeAlpha(unit) end

    self:LayoutIndicators(frame, unit)
    if frame.GUIStance then self:LayoutStanceText(frame) end
    if frame.guiStyled then self:RebuildPortrait(frame, unit) end
    self:LayoutPortrait(frame, unit)
    if frame.GUIClassPower then self:LayoutClassPower(frame) end
    self:LayoutAuras(frame, unit)
    self:LayoutDispel(frame, unit)
    if frame.GUIArena and self.LayoutArenaExtras then self:LayoutArenaExtras(frame, unit) end
end
