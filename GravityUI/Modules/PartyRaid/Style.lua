-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: unit button style
--
-- BuildButton(frame)   widgets only (shared with the non-secure preview)
-- LayoutButton(frame)  geometry, fonts, tags from the settings (out of combat)
-- UpdateVisuals(frame) colors / highlight / icon visibility (any time)
-- Style(frame, unit)   oUF style: BuildButton + element wiring
--
-- Every value that can be secret goes straight into a widget sink
-- (StatusBar values, SetAlphaFromBoolean, oUF tags); Lua logic only uses
-- plain values (issecretvalue-guarded).
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
local T = GUI.Theme
local U = GUI.Utils

local issecretvalue = PR.issecretvalue
local Plain = PR.Plain
local Interp = Enum.StatusBarInterpolation

local LVL_HEALTH, LVL_ABSORB, LVL_DISPEL, LVL_BORDER, LVL_TEXT, LVL_ICON, LVL_HL = 1, 3, 4, 8, 10, 12, 14
local LVL_NAMEBAR, LVL_STRIP, LVL_TEXT_HIGH, LVL_PING = 2, 13, 20, 22   -- high texts sit above the aura band
PR.LVL_TEXT_HIGH = LVL_TEXT_HIGH

-- role icon styles + atlases are shared with the Unit Frames (GUI.Colors)
local ROLE_ATLAS = GUI.Colors.ROLE_ATLAS
PR.ROLE_ATLAS = ROLE_ATLAS
PR.ROLE_STYLES = GUI.Colors.ROLE_STYLES

-- paint a role icon (idx 1 tank / 2 healer / 3 damage) with a role icon look
-- (Frame Style > Role Icons: style, color mode, custom colors)
function PR.PaintRoleIcon(tex, rc, idx)
    GUI.Colors:ApplyRoleIcon(tex, idx, rc.style, rc.color,
        { rc.tankColor, rc.healerColor, rc.dpsColor })
end

local TEXT_SLOTS = { "name", "level", "health", "health2", "power", "status", "healAbsorb",
                     "custom1", "custom2", "custom3", "custom4" }
PR.TEXT_SLOTS = TEXT_SLOTS
PR.ROLE_LETTERS = { "T", "H", "D" }

local function JustifyOf(point)
    if point:find("LEFT") then return "LEFT" end
    if point:find("RIGHT") then return "RIGHT" end
    return "CENTER"
end

-- absorb family textures: "stripes" | "flat" (bar texture) | SharedMedia name
local function AbsorbTexture(value, default, barTex)
    if value == nil or value == "" then value = default end
    if value == "stripes" then return GUI.Media.tex.stripe end
    if value == "flat" then return barTex end
    return GUI.Media:Statusbar(value)
end
PR.AbsorbTexture = AbsorbTexture

-- power bar border style (older settings only know the separator switch)
function PR.PowerBorderStyle(p)
    local s = p.borderStyle
    if s ~= "none" and s ~= "divider" and s ~= "border" then s = (p.separator == false) and "none" or "divider" end
    if (tonumber(p.borderSize) or 1) <= 0 then s = "none" end
    return s
end

local function Bar(parent)
    local sb = CreateFrame("StatusBar", nil, parent)
    sb:SetStatusBarTexture(GUI.Media.tex.white)
    return sb
end

local function BorderFrame(parent, level)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(parent)
    f:SetFrameLevel(parent:GetFrameLevel() + level)
    GUI:CreateBackdrop(f)
    GUI:SetBackdropColor(f, 0, 0, 0, 0)
    f:Hide()
    return f
end

-------------------------------------------------------------------------------
-- Widgets
-------------------------------------------------------------------------------
function PR:BuildButton(frame)
    local d = self:FD(frame)
    if d.built then return d end
    d.built = true
    local base = frame:GetFrameLevel()

    GUI:CreateBackdrop(frame)
    GUI:SetBackdropColor(frame, 0, 0, 0, 1)

    -- health + background
    local health = Bar(frame)
    health:SetFrameLevel(base + LVL_HEALTH)
    local hbg = health:CreateTexture(nil, "BACKGROUND")
    hbg:SetAllPoints()
    hbg:SetTexture(GUI.Media.tex.white)
    -- black shade over the background: darkens secret class colors without
    -- Lua math (GUI.Colors:PaintHealth)
    local hshade = health:CreateTexture(nil, "BACKGROUND", nil, 1)
    hshade:SetAllPoints()
    hshade:SetTexture(GUI.Media.tex.white)
    hshade:Hide()
    d.healthBgShade = hshade
    d.health, d.healthBg = health, hbg

    -- absorb family (oUF sub-widgets of Health)
    -- 12.2: the bars sit in a clip frame over the health bar (Core\Absorbs.lua)
    local abParent = GUI.is122 and GUI.Absorbs.ClipFrame122(health) or health
    local absorb = Bar(abParent)
    absorb:SetFrameLevel(base + LVL_ABSORB)
    d.absorb = absorb
    local healAbsorb = Bar(abParent)
    healAbsorb:SetFrameLevel(base + LVL_ABSORB)
    d.healAbsorb = healAbsorb
    local pred = Bar(abParent)
    pred:SetFrameLevel(base + LVL_ABSORB - 1)
    d.prediction = pred
    local loss = Bar(abParent)
    loss:SetFrameLevel(base + LVL_ABSORB)
    loss:SetAllPoints(health)
    d.maxLoss = loss
    local over = health:CreateTexture(nil, "OVERLAY", nil, 2)
    over:SetTexture([[Interface\RaidFrame\Shield-Overshield]])
    over:SetBlendMode("ADD")
    d.overAbsorb = over
    if GUI.is122 then
        -- 12.2: the calculator's amounts / flags may lack the capability
        -- the setters ask for: guarded setters (Core\Absorbs.lua)
        local G = GUI.Absorbs.Guard122
        G(absorb, "DamageAbsorb", health)
        G(healAbsorb, "HealAbsorb", health)
        G(pred, "HealingAll", health)
        G(loss, "TempLoss", health)
        G(over, "OverDamageAbsorbIndicator", health)
    end

    -- power + separator / border box
    local power = Bar(frame)
    power:SetFrameLevel(base + LVL_HEALTH)
    local pbg = power:CreateTexture(nil, "BACKGROUND")
    pbg:SetAllPoints()
    pbg:SetTexture(GUI.Media.tex.white)
    local sep = frame:CreateTexture(nil, "BORDER", nil, 1)
    sep:SetTexture(GUI.Media.tex.white)
    d.power, d.powerBg, d.powerSep = power, pbg, sep
    local pbox = CreateFrame("Frame", nil, frame)
    pbox:SetFrameLevel(base + LVL_HEALTH + 1)
    GUI:CreateBackdrop(pbox)
    GUI:SetBackdropColor(pbox, 0, 0, 0, 0)
    pbox:Hide()
    d.powerBox = pbox

    -- name bar (top or bottom of the frame)
    local nb = CreateFrame("Frame", nil, frame)
    nb:SetFrameLevel(base + LVL_NAMEBAR)
    nb.bg = nb:CreateTexture(nil, "BACKGROUND")
    nb.bg:SetAllPoints()
    nb.bg:SetTexture(GUI.Media.tex.white)
    nb.text = nb:CreateFontString(nil, "OVERLAY")
    nb.text:SetWordWrap(false)
    T:ApplyFont(nb.text, 10)
    nb.divider = frame:CreateTexture(nil, "BORDER", nil, 2)
    nb.divider:SetTexture(GUI.Media.tex.white)
    nb.divider:Hide()
    nb:Hide()
    d.nameBar = nb

    -- absorb strips (thin bars above the frame or at the top of the health bar)
    d.strips = {}
    for _, key in ipairs({ "shieldBar", "healAbsorbBar" }) do
        local sb = Bar(frame)
        sb:SetFrameLevel(base + LVL_STRIP)
        sb:SetMinMaxValues(0, 1)
        sb:SetValue(0)
        sb.bg = sb:CreateTexture(nil, "BACKGROUND")
        sb.bg:SetAllPoints()
        sb.bg:SetTexture(GUI.Media.tex.white)
        sb.bg:SetVertexColor(0, 0, 0, 0.5)
        sb:Hide()
        d.strips[key] = sb
    end

    -- texts (normal layer under the auras, high layer above them)
    local textLayer = CreateFrame("Frame", nil, frame)
    textLayer:SetAllPoints(frame)
    textLayer:SetFrameLevel(base + LVL_TEXT)
    d.textLayer = textLayer
    local textHigh = CreateFrame("Frame", nil, frame)
    textHigh:SetAllPoints(frame)
    textHigh:SetFrameLevel(base + LVL_TEXT_HIGH)
    d.textLayerHigh = textHigh
    d.texts = {}
    for _, slot in ipairs(TEXT_SLOTS) do
        local fs = textLayer:CreateFontString(nil, "OVERLAY")
        fs:SetWordWrap(false)
        T:ApplyFont(fs, 10)
        d.texts[slot] = fs
    end

    -- icons
    local iconLayer = CreateFrame("Frame", nil, frame)
    iconLayer:SetAllPoints(frame)
    iconLayer:SetFrameLevel(base + LVL_ICON)
    d.iconLayer = iconLayer
    local function Tex(sub) return iconLayer:CreateTexture(nil, "OVERLAY", nil, sub or 1) end
    d.icons = {
        role = Tex(), leader = Tex(), assist = Tex(), raidMarker = Tex(2),
        readyCheck = Tex(3), summon = Tex(3), resurrect = Tex(3),
        raidRole = Tex(), combat = Tex(),
    }
    d.icons.assist:SetTexture([[Interface\GroupFrame\UI-Group-AssistantIcon]])
    d.icons.combat:SetAtlas("UI-HUD-UnitFrame-Player-CombatIcon")
    local phase = CreateFrame("Frame", nil, iconLayer)
    phase.Icon = phase:CreateTexture(nil, "OVERLAY")
    phase.Icon:SetAllPoints()
    d.icons.phase = phase
    for _, t in pairs(d.icons) do t:Hide() end
    local rt = iconLayer:CreateFontString(nil, "OVERLAY")
    rt:SetWordWrap(false)
    T:ApplyFont(rt, 10)
    rt:Hide()
    d.roleText = rt

    -- ping marker (mirrors the ping icon of Blizzard's raid frames)
    local ping = CreateFrame("Frame", nil, frame)
    ping:SetFrameLevel(base + LVL_PING)
    ping.bg = ping:CreateTexture(nil, "ARTWORK", nil, 1)
    ping.bg:SetAllPoints()
    ping.fg = ping:CreateTexture(nil, "ARTWORK", nil, 2)
    ping.fg:SetAllPoints()
    ping:Hide()
    d.ping = ping

    -- textured (SharedMedia) frame border; the pixel border is the backdrop
    local bt = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    bt:SetFrameLevel(base + LVL_BORDER)
    bt:Hide()
    d.borderTex = bt

    -- borders: hover / target highlight above, aggro inside
    d.aggro = BorderFrame(frame, LVL_BORDER)
    d.hl = BorderFrame(frame, LVL_HL)
    local hoverFill = textLayer:CreateTexture(nil, "BACKGROUND")
    hoverFill:SetAllPoints(health)
    hoverFill:SetTexture(GUI.Media.tex.white)
    hoverFill:SetBlendMode("ADD")
    hoverFill:Hide()
    d.hoverFill = hoverFill
    self:RunHooks("build", frame)
    return d
end

-------------------------------------------------------------------------------
-- Health colors
-------------------------------------------------------------------------------
local curves = {}           -- [kind] = { sig, curve }
local classCurves = {}      -- [kind .. class] = { sig, curve }

local function ColorObj(c) return CreateColor(c[1], c[2], c[3], 1) end

local function GradientSig(gr) return table.concat({ gr.low[1], gr.low[2], gr.low[3], gr.mid[1], gr.mid[2], gr.mid[3], gr.high[1], gr.high[2], gr.high[3] }, ",") end

-- cached curve still valid? (same settings generation + table, no signature churn)
local function CurveFresh(c, gr, r, g, b)
    return c and c.gen == PR.gen and c.gr == gr and c.r == r and c.g == g and c.b == b
end

local function GradientCurve(kind, hc)
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve) then return nil end
    local gr = hc.gradient
    local c = curves[kind]
    if CurveFresh(c, gr) then return c.curve end
    local sig = GradientSig(gr)
    if c and c.sig == sig then c.gen, c.gr = PR.gen, gr return c.curve end
    local curve = C_CurveUtil.CreateColorCurve()
    if curve.SetType and Enum.LuaCurveType then curve:SetType(Enum.LuaCurveType.Linear) end
    curve:AddPoint(0, ColorObj(gr.low))
    curve:AddPoint(0.5, ColorObj(gr.mid))
    curve:AddPoint(1, ColorObj(gr.high))
    curves[kind] = { sig = sig, curve = curve, gen = PR.gen, gr = gr }
    return curve
end

local function ClassGradientCurve(kind, hc, class)
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve) then return nil end
    local gr = hc.gradient
    local r, g, b = U.ClassColor(class)
    local key = kind .. class
    local c = classCurves[key]
    if CurveFresh(c, gr, r, g, b) then return c.curve end
    local sig = GradientSig(gr) .. ("|%.3f,%.3f,%.3f"):format(r, g, b)
    if c and c.sig == sig then c.gen, c.gr, c.r, c.g, c.b = PR.gen, gr, r, g, b return c.curve end
    local curve = C_CurveUtil.CreateColorCurve()
    if curve.SetType and Enum.LuaCurveType then curve:SetType(Enum.LuaCurveType.Linear) end
    curve:AddPoint(0, ColorObj(gr.low))
    curve:AddPoint(0.4, ColorObj(gr.mid))
    curve:AddPoint(1, CreateColor(r, g, b, 1))
    classCurves[key] = { sig = sig, curve = curve, gen = PR.gen, gr = gr, r = r, g = g, b = b }
    return curve
end

-- background under the fill (hc = the health look of the group, st = the
-- global offline / dead colors, FS:StatusColors)
local function PaintHealthBg(d, hc, st, r, gg, b, state)
    local bg = d.healthBg
    if state == "dead" then
        local c = st.deadColor
        bg:SetVertexColor(c[1], c[2], c[3], 1)
        return
    end
    if hc.bgMode == "class" and d.classColor then
        local c = d.classColor
        bg:SetVertexColor(c[1] * 0.3, c[2] * 0.3, c[3] * 0.3, hc.bgAlpha)
    elseif (hc.bgMode == "fill" or hc.bgMode == "auto") and r then
        -- auto = like the Unit Frames (bar color darkened)
        local f = (hc.bgMode == "auto") and GUI.Colors.HEALTH_BG_FACTOR.class or 0.25
        local a = (hc.bgMode == "auto") and 1 or hc.bgAlpha
        bg:SetVertexColor(r * f, gg * f, b * f, a)
    else
        local c = hc.bgColor
        bg:SetVertexColor(c[1], c[2], c[3], hc.bgAlpha)
    end
end

-- oUF Health.UpdateColor override (also used by the preview with fake data)
--
-- Perf: oUF runs this on EVERY health tick (UNIT_HEALTH / MAXHEALTH /
-- HEAL_PREDICTION / ABSORB...), but apart from the gradient modes the color
-- does not depend on the health value: only on the unit (oUF repaints with a
-- non-health event when the unit / GUID changes), connection, death and the
-- settings (every change bumps PR.gen and repaints via UpdateVisuals). So a
-- health-only event is skipped when those inputs are the same as at the last
-- full paint (same idea as Nameplates\Colors.lua HEALTH_ONLY). Gradient modes
-- are never cached. Connection / death flags are plain booleans for group
-- units (they were already tested directly); a secret answer disables the
-- cache for that paint.
local HEALTH_ONLY = {
    UNIT_HEALTH = true, UNIT_MAXHEALTH = true, UNIT_HEAL_PREDICTION = true,
    UNIT_ABSORB_AMOUNT_CHANGED = true, UNIT_HEAL_ABSORB_AMOUNT_CHANGED = true,
    UNIT_MAX_HEALTH_MODIFIERS_CHANGED = true,
}

-- returns true when the painted color is health-independent (cacheable)
local function PaintHealthColor(frame, d, unit, connected, dead)
    -- offline / dead colors + dimming: Global Settings > Unit / Party / Raid Frames > Health
    local g = GUI.FrameStyle:StatusColors()
    local el = d.health
    local hc = PR:Look(d.kind, "health")
    local fill = el:GetStatusBarTexture()
    local shade = d.healthBgShade
    if not connected then
        local c = g.offlineColor
        el:SetStatusBarColor(c[1], c[2], c[3])
        PaintHealthBg(d, hc, g, c[1], c[2], c[3], "offline")
        if shade then shade:Hide() end
        if fill then fill:SetAlpha(g.dimDeadOffline and hc.opacity * 0.35 or hc.opacity) end
        return true
    end
    if fill then fill:SetAlpha((dead and g.dimDeadOffline) and hc.opacity * 0.5 or hc.opacity) end
    local mode, colors, bgMode = PR:HealthSettings(d.kind)
    -- the Unit Frame modes render exactly like the Unit Frames (shared helper)
    if PR:HealthUsesSharedLook(mode, bgMode) then
        local r, gg, b = GUI.Colors:UnitHealthRGB(unit)
        GUI.Colors:PaintHealth(el, d.healthBg, mode, colors, r, gg, b, shade)
        if dead then
            PaintHealthBg(d, hc, g, nil, nil, nil, "dead")
            if shade then shade:Hide() end
        end
        return true
    end
    if shade then shade:Hide() end
    local r, gg, b
    if mode == "custom" then
        local c = colors.custom or hc.customColor
        r, gg, b = c[1], c[2], c[3]
    elseif mode == "gradient" or mode == "classGradient" then
        local curve
        if mode == "classGradient" then
            local class = GUI.Colors:UnitClassFile(unit)
            if class and not issecretvalue(class) then curve = ClassGradientCurve(d.kind, hc, class) end
        end
        curve = curve or GradientCurve(d.kind, hc)
        local color
        if GUI.is122 then
            -- 12.2: the result of EvaluateCurrentHealthPercent carries only
            -- Scalar / Format, the color setters ask for Color: the curve is
            -- evaluated here with the percent (Scalar), which answers a Color
            -- with that capability; anything refused keeps the base color
            local calc = curve and el.values
            if calc and calc.GetCurrentHealthPercent then
                local okP, pct = pcall(calc.GetCurrentHealthPercent, calc)
                local okC, col = false, nil
                if okP then okC, col = pcall(curve.Evaluate, curve, pct) end
                if okC and col and GUI.Compat.SafeSet(el, "SetStatusBarColor", col:GetRGB()) then color = col end
            end
        else
            color = curve and el.values and el.values.EvaluateCurrentHealthPercent
                and el.values:EvaluateCurrentHealthPercent(curve)
        end
        if color then
            if not GUI.is122 then el:SetStatusBarColor(color:GetRGB()) end   -- (12.2: set above)
            if bgMode == "auto" and not dead then
                -- like the Unit Frame class mode: the bar color, darkened
                local cr, cg, cb = color:GetRGB()
                d.healthBg:SetVertexColor(cr, cg, cb, 1)
                if issecretvalue(cr) or issecretvalue(cg) or issecretvalue(cb) then
                    if shade then shade:SetVertexColor(0, 0, 0, 1 - GUI.Colors.HEALTH_BG_FACTOR.class) shade:Show() end
                else
                    local f = GUI.Colors.HEALTH_BG_FACTOR.class
                    d.healthBg:SetVertexColor(cr * f, cg * f, cb * f, 1)
                end
            else
                PaintHealthBg(d, hc, g, nil, nil, nil, dead and "dead" or nil)
            end
            return false   -- follows the health percent: repaint every tick
        end
        r, gg, b = hc.gradient.high[1], hc.gradient.high[2], hc.gradient.high[3]
        el:SetStatusBarColor(r, gg, b)
        PaintHealthBg(d, hc, g, r, gg, b, dead and "dead" or nil)
        return false       -- the curve may become available later
    else
        local cr, cg, cb = GUI.Colors:UnitHealthRGB(unit)
        if issecretvalue(cr) or issecretvalue(cg) or issecretvalue(cb) then
            el:SetStatusBarColor(cr, cg, cb)
            PaintHealthBg(d, hc, g, nil, nil, nil, dead and "dead" or nil)
            return true
        end
        r, gg, b = cr, cg, cb
    end
    el:SetStatusBarColor(r, gg, b)
    PaintHealthBg(d, hc, g, r, gg, b, dead and "dead" or nil)
    return true
end

local function UpdateHealthColor(frame, event, unit)
    if not unit or frame.__unit ~= unit then return end
    local d = PR:FD(frame)
    local connected = UnitIsConnected(unit)
    local dead = connected and UnitIsDeadOrGhost(unit) or false
    local plain = not issecretvalue(connected) and not issecretvalue(dead)
    if HEALTH_ONLY[event] and plain and d.hcGen == PR.gen and d.hcUnit == unit
        and d.hcConn == connected and d.hcDead == dead then
        return
    end
    if PaintHealthColor(frame, d, unit, connected, dead) and plain then
        d.hcGen, d.hcUnit, d.hcConn, d.hcDead = PR.gen, unit, connected, dead
    else
        d.hcGen = nil
    end
end
PR.UpdateHealthColor = UpdateHealthColor

local function PostPowerColor(element, _, color, ar, ag, ab)
    local d = PR:FD(element.__owner)
    local r, g, b = 0.4, 0.4, 0.4
    if color then r, g, b = color:GetRGB()
    elseif ab then r, g, b = ar, ag, ab end   -- non-standard power (oUF alt colors)
    d.powerBg:SetVertexColor(r * 0.25, g * 0.25, b * 0.25, PR:L(d.kind).power.bgAlpha)
end

-------------------------------------------------------------------------------
-- Absorb / prediction anchoring (depends on orientation + fill direction)
-------------------------------------------------------------------------------
local function AnchorPrediction(d, l, w, h)
    local health = d.health
    local fill = health:GetStatusBarTexture()
    local vertical, reverse = l.health.vertical, l.health.reverse
    local orient = vertical and "VERTICAL" or "HORIZONTAL"
    for _, bar in ipairs({ d.absorb, d.healAbsorb, d.prediction, d.maxLoss }) do
        bar:SetOrientation(orient)
        bar:SetRotatesTexture(vertical)
    end
    local function Forward(bar)   -- grows from the fill edge into missing health
        bar:ClearAllPoints()
        if vertical then
            bar:SetPoint("LEFT", health, "LEFT")
            bar:SetPoint("RIGHT", health, "RIGHT")
            if reverse then bar:SetPoint("TOP", fill, "BOTTOM") else bar:SetPoint("BOTTOM", fill, "TOP") end
            bar:SetHeight(math.max(h, 1))
        else
            bar:SetPoint("TOP", health, "TOP")
            bar:SetPoint("BOTTOM", health, "BOTTOM")
            if reverse then bar:SetPoint("RIGHT", fill, "LEFT") else bar:SetPoint("LEFT", fill, "RIGHT") end
            bar:SetWidth(math.max(w, 1))
        end
        bar:SetReverseFill(reverse)
    end
    Forward(d.absorb)
    Forward(d.prediction)
    -- heal absorb eats into current health from the fill edge backwards
    local ha = d.healAbsorb
    ha:ClearAllPoints()
    if vertical then
        ha:SetPoint("LEFT", health, "LEFT")
        ha:SetPoint("RIGHT", health, "RIGHT")
        if reverse then ha:SetPoint("BOTTOM", fill, "BOTTOM") else ha:SetPoint("TOP", fill, "TOP") end
        ha:SetHeight(math.max(h, 1))
    else
        ha:SetPoint("TOP", health, "TOP")
        ha:SetPoint("BOTTOM", health, "BOTTOM")
        if reverse then ha:SetPoint("LEFT", fill, "LEFT") else ha:SetPoint("RIGHT", fill, "RIGHT") end
        ha:SetWidth(math.max(w, 1))
    end
    ha:SetReverseFill(not reverse)
    d.maxLoss:SetReverseFill(not reverse)
    -- over-absorb indicator at the far end of the bar (glow or line)
    local over = d.overAbsorb
    local size = GUI.Absorbs.StyleOvershield(over, PR:Look(d.kind, "absorbs").shield)
    local line = size < 8
    over:ClearAllPoints()
    if vertical then
        over:SetPoint("LEFT", health, "LEFT")
        over:SetPoint("RIGHT", health, "RIGHT")
        over:SetPoint(reverse and "BOTTOM" or "TOP", health, reverse and "BOTTOM" or "TOP")
        over:SetHeight(line and size or 6)
    else
        over:SetPoint("TOP", health, "TOP")
        over:SetPoint("BOTTOM", health, "BOTTOM")
        local x = line and 0 or (reverse and -2 or 2)
        over:SetPoint(reverse and "LEFT" or "RIGHT", health, reverse and "LEFT" or "RIGHT", x, 0)
        over:SetWidth(size)
    end
end

-------------------------------------------------------------------------------
-- Layout (out of combat for real buttons; preview any time)
-------------------------------------------------------------------------------
local POINT_OK = {}
for _, p in ipairs(PR.POINTS) do POINT_OK[p] = true end

local function PlaceIcon(region, anchor, cfg)
    region:ClearAllPoints()
    region:SetSize(cfg.size, cfg.size)
    region:SetPoint("CENTER", anchor, POINT_OK[cfg.point] and cfg.point or "CENTER", cfg.x, cfg.y)
end

-- text color mode: custom / accent here, class / power come from the tag
local function SetTextColorMode(fs, mode, custom)
    if mode == "custom" and custom then
        fs:SetTextColor(custom[1], custom[2], custom[3])
    elseif mode == "accent" then
        fs:SetTextColor(T:Accent())
    else
        fs:SetTextColor(1, 1, 1)
    end
end

-- does this button show its power bar (role based)?
function PR:WantsPower(frame)
    local d = self:FD(frame)
    local p = self:L(d.kind).power
    if not (p.tank or p.healer or p.dps) then return false end
    local role = d.fakeRole
    local unit = frame.__unit
    if not role and unit then
        -- WoW Forever: no spec roles - the group role below applies to you too
        if not GUI.isForever and Plain(UnitIsUnit(unit, "player")) then
            local spec = GetSpecialization and GetSpecialization()
            role = spec and GetSpecializationRole and GetSpecializationRole(spec) or nil
        end
        if not role then role = Plain(UnitGroupRolesAssigned(unit)) end
    end
    if role == "TANK" then return p.tank end
    if role == "HEALER" then return p.healer end
    return p.dps
end

function PR:LayoutHealth(frame)
    local d = self:FD(frame)
    local l = self:L(d.kind)
    local w, h = self:ButtonSize(d.kind, frame)
    local px = GUI:Pixel(frame)
    local inset = px * math.max(l.border.size, 0)
    local showPower = d.powerShown
    local pstyle = self.PowerBorderStyle(l.power)
    local pH = showPower and l.power.height or 0
    local sepH = (showPower and pstyle ~= "none") and px * math.max(tonumber(l.power.borderSize) or 1, 1) or 0
    -- name bar: reserves its height (plus the divider) from the health bar
    local nbc = l.nameBar
    local nbOn = nbc and nbc.enabled
    local nbH = nbOn and math.max(tonumber(nbc.height) or 18, 4) or 0
    local divH = (nbOn and nbc.divider) and px or 0
    local topRes = (nbOn and not nbc.bottom) and (nbH + divH) or 0
    local botRes = (nbOn and nbc.bottom) and (nbH + divH) or 0
    local health = d.health
    health:ClearAllPoints()
    health:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -(inset + topRes))
    health:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset + botRes + pH + sepH)
    local power = d.power
    power:ClearAllPoints()
    power:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", inset, inset + botRes)
    power:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset + botRes)
    power:SetHeight(math.max(pH, 1))
    power:SetShown(showPower)
    local pc = l.power.borderColor or { 0, 0, 0 }
    local pa = tonumber(l.power.borderAlpha) or 1
    local sep = d.powerSep
    sep:ClearAllPoints()
    sep:SetPoint("BOTTOMLEFT", power, "TOPLEFT")
    sep:SetPoint("BOTTOMRIGHT", power, "TOPRIGHT")
    sep:SetHeight(math.max(sepH, px))
    sep:SetVertexColor(pc[1], pc[2], pc[3], pa)
    sep:SetShown(showPower and pstyle == "divider")
    local box = d.powerBox
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", power, "TOPLEFT", 0, sepH)
    box:SetPoint("BOTTOMRIGHT", power, "BOTTOMRIGHT")
    GUI:SetBorderSize(box, math.max(tonumber(l.power.borderSize) or 1, 1))
    GUI:SetBorderColor(box, pc[1], pc[2], pc[3], pa)
    box:SetShown(showPower and pstyle == "border")
    -- name bar geometry
    local nb = d.nameBar
    nb:ClearAllPoints()
    nb.divider:ClearAllPoints()
    if nbOn then
        if nbc.bottom then
            nb:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", inset, inset)
            nb:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset)
            nb.divider:SetPoint("BOTTOMLEFT", nb, "TOPLEFT")
            nb.divider:SetPoint("BOTTOMRIGHT", nb, "TOPRIGHT")
        else
            nb:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -inset)
            nb:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -inset, -inset)
            nb.divider:SetPoint("TOPLEFT", nb, "BOTTOMLEFT")
            nb.divider:SetPoint("TOPRIGHT", nb, "BOTTOMRIGHT")
        end
        nb:SetHeight(nbH)
        nb.divider:SetHeight(px)
        local dc = nbc.dividerColor or { 0, 0, 0 }
        nb.divider:SetVertexColor(dc[1], dc[2], dc[3], 1)
    end
    nb:SetShown(nbOn and true or false)
    nb.divider:SetShown((nbOn and nbc.divider) and true or false)
    local iw, ih = w - inset * 2, h - inset * 2 - pH - sepH - topRes - botRes
    AnchorPrediction(d, l, iw, ih)
    return iw, ih
end

-- absorb strips: "above" sits on top of the frame (outside), "top" inside
-- at the top of the health bar; a second strip on the same spot stacks
function PR:LayoutStrips(frame, tex)
    local d = self:FD(frame)
    local ab = self:Look(d.kind, "absorbs")
    local used = { above = 0, top = 0 }
    local reverse = self:L(d.kind).health.reverse and true or false
    for _, key in ipairs({ "shieldBar", "healAbsorbBar" }) do
        local sb, cfg = d.strips[key], ab[key]
        local pos = cfg and cfg.position
        if pos == "above" or pos == "top" then
            local hgt = math.max(tonumber(cfg.height) or 4, 1)
            local off = used[pos]
            used[pos] = off + hgt
            sb:ClearAllPoints()
            if pos == "above" then
                sb:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 0, off)
                sb:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 0, off)
            else
                sb:SetPoint("TOPLEFT", d.health, "TOPLEFT", 0, -off)
                sb:SetPoint("TOPRIGHT", d.health, "TOPRIGHT", 0, -off)
            end
            sb:SetHeight(hgt)
            sb:SetStatusBarTexture(tex)
            sb:SetReverseFill(reverse)
            local c = cfg.color or { 1, 1, 1 }
            sb:SetStatusBarColor(c[1], c[2], c[3], 1)
            sb:Show()
        else
            sb:Hide()
        end
    end
end

-- Health.PostUpdate: strips get the full (unclamped) absorb amounts; the
-- values only reach StatusBar sinks (no Lua math, secret-safe)
local function HealthPostUpdate(element, unit, _, max)
    local d = PR:FD(element.__owner)
    local strips = d.strips
    if not strips then return end
    local sb = strips.shieldBar
    if sb:IsShown() then
        local v = UnitGetTotalAbsorbs(unit)
        if not issecretvalue(v) and type(v) ~= "number" then v = 0 end
        sb:SetMinMaxValues(0, max)
        sb:SetValue(v)
    end
    sb = strips.healAbsorbBar
    if sb:IsShown() then
        local v = UnitGetTotalHealAbsorbs(unit)
        if not issecretvalue(v) and type(v) ~= "number" then v = 0 end
        sb:SetMinMaxValues(0, max)
        sb:SetValue(v)
    end
end

-- oUF shows every health sub-widget when the element is enabled: our
-- on/off settings are re-applied after each full update
function PR:ApplyAbsorbShown(frame)
    local d = self:FD(frame)
    local ab = self:Look(d.kind, "absorbs")
    d.absorb:SetShown(ab.shield.enabled)
    d.overAbsorb:SetShown(ab.shield.enabled and ab.shield.overshield)
    d.healAbsorb:SetShown(ab.healAbsorb.enabled)
    d.prediction:SetShown(ab.prediction.enabled)
    d.maxLoss:SetShown(ab.maxHealthLoss.enabled)
end

-- power visibility changed (role / settings): re-anchor the health bar
function PR:UpdatePowerShown(frame)
    local d = self:FD(frame)
    local want = self:WantsPower(frame) and true or false
    if d.powerShown == want and d.powerGen == self.gen then
        -- oUF shows the bar when the element is enabled: keep our state
        local pstyle = self.PowerBorderStyle(self:L(d.kind).power)
        d.power:SetShown(want)
        d.powerSep:SetShown(want and pstyle == "divider")
        d.powerBox:SetShown(want and pstyle == "border")
        return
    end
    d.powerShown = want
    d.powerGen = self.gen
    if d.health:IsProtected() and InCombatLockdown() then
        self.layoutDirty = true
        return
    end
    self:LayoutHealth(frame)
end

function PR:LayoutButton(frame)
    local d = self:FD(frame)
    if not d.built then return end
    local l, g = self:L(d.kind), self:G()
    local w, h = self:ButtonSize(d.kind, frame)
    if not frame:IsProtected() or not InCombatLockdown() then
        if math.abs((frame:GetWidth() or 0) - w) > 0.01 or math.abs((frame:GetHeight() or 0) - h) > 0.01 then
            frame:SetSize(w, h)
        end
    end
    self:LayoutBorder(frame)
    d.powerShown = self:WantsPower(frame) and true or false
    d.powerGen = self.gen

    -- bars (texture first: the fill texture object is what absorbs anchor to)
    -- texture / smooth: Frame Style > Bars & Font, opacity: > Health
    local tex = self:BarTexture(d.kind)
    local bars = self:Look(d.kind, "bars")
    local health = d.health
    health:SetStatusBarTexture(tex)
    health:SetOrientation(l.health.vertical and "VERTICAL" or "HORIZONTAL")
    health:SetRotatesTexture(l.health.vertical)
    health:SetReverseFill(l.health.reverse)
    health:GetStatusBarTexture():SetAlpha(self:Look(d.kind, "health").opacity)
    health.smoothing = (bars.smooth ~= false) and Interp and Interp.ExponentialEaseOut or (Interp and Interp.Immediate)
    d.power:SetStatusBarTexture(tex)
    d.power.smoothing = health.smoothing
    self:LayoutHealth(frame)

    local ab = self:Look(d.kind, "absorbs")
    local shieldDefault = (ab.shield.style == "flat") and "flat" or "stripes"
    d.absorb:SetStatusBarTexture(AbsorbTexture(ab.shield.texture, shieldDefault, tex))
    d.absorb:SetStatusBarColor(ab.shield.color[1], ab.shield.color[2], ab.shield.color[3], ab.shield.alpha)
    d.healAbsorb:SetStatusBarTexture(AbsorbTexture(ab.healAbsorb.texture, "flat", tex))
    d.healAbsorb:SetStatusBarColor(ab.healAbsorb.color[1], ab.healAbsorb.color[2], ab.healAbsorb.color[3], ab.healAbsorb.alpha)
    d.prediction:SetStatusBarTexture(AbsorbTexture(ab.prediction.texture, "flat", tex))
    d.prediction:SetStatusBarColor(ab.prediction.color[1], ab.prediction.color[2], ab.prediction.color[3], ab.prediction.alpha)
    d.maxLoss:SetStatusBarTexture(AbsorbTexture(ab.maxHealthLoss.texture, "stripes", tex))
    d.maxLoss:SetStatusBarColor(ab.maxHealthLoss.color[1], ab.maxHealthLoss.color[2], ab.maxHealthLoss.color[3], ab.maxHealthLoss.alpha)
    self:ApplyAbsorbShown(frame)
    self:LayoutStrips(frame, tex)

    -- texts (the name text is replaced by the name bar while it is on)
    local nbc = l.nameBar
    local nbOn = nbc and nbc.enabled
    for _, slot in ipairs(TEXT_SLOTS) do
        local cfg = l.texts[slot]
        local fs = d.texts[slot]
        if cfg then
            local layer = cfg.above and d.textLayerHigh or d.textLayer
            if fs:GetParent() ~= layer then fs:SetParent(layer) end
            self:ApplyFont(fs, cfg, nil, d.kind)
            SetTextColorMode(fs, cfg.color, cfg.customColor)
            local point = POINT_OK[cfg.point] and cfg.point or "CENTER"
            fs:ClearAllPoints()
            fs:SetPoint(point, health, point, cfg.x, cfg.y)
            fs:SetJustifyH(JustifyOf(point))
            fs:SetWidth(math.max(8, math.floor(w * (cfg.width or 100) / 100)))
            self:ApplyTextTag(frame, slot, cfg, (slot == "name" and nbOn) and "" or nil)
        else
            self:SetTag(frame, slot, fs, "")
        end
    end

    -- icons
    local ic = l.icons
    local anchor = health
    for key, region in pairs(d.icons) do
        local cfg = ic[key]
        if key == "assist" then cfg = ic.leader end
        if cfg then PlaceIcon(region, anchor, cfg) end
    end
    local rlook = self:Look(d.kind, "role")
    local atl = ROLE_ATLAS[rlook.style] or ROLE_ATLAS.modern   -- (secret-role fallback path of oUF)
    local roleEl = d.icons.role
    roleEl.tankAtlas, roleEl.healerAtlas, roleEl.damageAtlas = atl[1], atl[2], atl[3]
    local rt = d.roleText
    self:ApplyFont(rt, { font = l.texts.name.font, outline = l.texts.name.outline }, math.max(ic.role.size, 6), d.kind)
    rt:ClearAllPoints()
    rt:SetPoint("CENTER", roleEl, "CENTER")
    if not rlook.text then rt:Hide() end
    if ic.ping then PlaceIcon(d.ping, anchor, ic.ping) end
    self:LayoutNameBar(frame)

    -- highlight / aggro borders
    local hb = l.highlight
    GUI:SetBorderSize(d.aggro, hb.aggro.size)
    local px = GUI:Pixel(frame)
    local inset = px * math.max(l.border.size, 0)
    d.aggro:ClearAllPoints()
    d.aggro:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -inset)
    d.aggro:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset)

    self:LayoutDispel(frame)
    self:ToggleElements(frame)
    -- absorb strips that just appeared need their values
    local st = d.strips
    if not d.preview and frame.guiStyled and frame.__unit and (st.shieldBar:IsShown() or st.healAbsorbBar:IsShown())
        and frame.Health and frame.Health.ForceUpdate and frame:IsElementEnabled("Health") then
        frame.Health:ForceUpdate()
    end
    self:RunHooks("layout", frame)
    self:UpdateVisuals(frame)
end

-- tag (re)registration of one font string; preview frames keep the tag
-- string and get static text instead
function PR:SetTag(frame, key, fs, tag)
    local d = self:FD(frame)
    if d.preview then
        d.previewTags = d.previewTags or {}
        d.previewTags[key] = tag
        fs:SetShown(tag ~= "")
        return
    end
    if not frame.Tag then return end
    local cur = d.tags and d.tags[key]
    if cur ~= tag then
        d.tags = d.tags or {}
        if cur and cur ~= "" then frame:Untag(fs) end
        d.tags[key] = tag
        if tag ~= "" then frame:Tag(fs, tag) end
    end
    fs:SetShown(tag ~= "")
    if tag == "" then fs:SetText("") elseif fs.UpdateTag then fs:UpdateTag() end
end

-- text slot tag; tag overrides the configured one ("" = hidden)
function PR:ApplyTextTag(frame, slot, cfg, tag)
    local d = self:FD(frame)
    if tag == nil then tag = self:TextTag(slot, cfg, self:L(d.kind)) end
    self:SetTag(frame, slot, d.texts[slot], tag)
end

-- name bar: background, text (name format + attached level), role icon
function PR:LayoutNameBar(frame)
    local d = self:FD(frame)
    local l = self:L(d.kind)
    local nb, nbc = d.nameBar, l.nameBar
    local ic = l.icons
    if not (nbc and nbc.enabled) then
        self:SetTag(frame, "nameBar", nb.text, "")
        return
    end
    local c = nbc.bgColor or { 0, 0, 0 }
    nb.bg:SetVertexColor(c[1], c[2], c[3], tonumber(nbc.bgAlpha) or 0.8)
    local ncfg = l.texts.name
    self:ApplyFont(nb.text, { font = ncfg.font, outline = ncfg.outline }, math.max(tonumber(nbc.size) or 11, 6), d.kind)
    SetTextColorMode(nb.text, nbc.color, nbc.customColor)
    -- role icon / letter on the bar: the text keeps clear of it
    local roleOn = nbc.roleIcon and ic.role.enabled
    local pad = roleOn and (ic.role.size + 4) or 0
    if roleOn then
        local rc = ic.role
        local role = d.icons.role
        role:ClearAllPoints()
        role:SetSize(rc.size, rc.size)
        role:SetPoint("LEFT", nb, "LEFT", 2 + rc.x, rc.y)
    end
    local align = (nbc.align == "LEFT" or nbc.align == "RIGHT") and nbc.align or "CENTER"
    local w = self:ButtonSize(d.kind, frame)
    local inset = GUI:Pixel(frame) * math.max(l.border.size, 0)
    local avail = w - inset * 2 - 4 - ((align == "CENTER") and pad * 2 or pad)
    nb.text:ClearAllPoints()
    nb.text:SetPoint(align, nb, align, ((align == "LEFT") and (pad + 2) or ((align == "RIGHT") and -2 or 0)) + (nbc.x or 0),
        nbc.y or 0)
    nb.text:SetJustifyH(align)
    nb.text:SetWidth(math.max(8, avail))
    self:SetTag(frame, "nameBar", nb.text, self.TagColorPrefix(nbc.color, self:NameTag(ncfg, l, 0)))
end

-- frame border: pixel lines (backdrop) or a SharedMedia border texture
function PR:LayoutBorder(frame)
    local d = self:FD(frame)
    local b = self:L(d.kind).border
    local bt = d.borderTex
    local file = (b.texture and b.texture ~= "") and GUI.LSM:Fetch(GUI.LSM.MediaType.BORDER, b.texture, true) or nil
    if file and bt.SetBackdrop then
        GUI:SetBorderSize(frame, 0)
        local es = math.max(tonumber(b.edgeSize) or 8, 1)
        bt:SetBackdrop({ edgeFile = file, edgeSize = es })
        local off = tonumber(b.offset) or 0
        bt:ClearAllPoints()
        bt:SetPoint("TOPLEFT", frame, "TOPLEFT", -off, off)
        bt:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", off, -off)
        bt:Show()
        d.texturedBorder = true
    else
        GUI:SetBorderSize(frame, b.size)
        bt:Hide()
        d.texturedBorder = false
    end
end

-------------------------------------------------------------------------------
-- Element on/off (oUF): icons that are switched off are disabled elements
-------------------------------------------------------------------------------
local ICON_ELEMENTS = {
    role = "GroupRoleIndicator", leader = "LeaderIndicator", raidMarker = "RaidTargetIndicator",
    readyCheck = "ReadyCheckIndicator", summon = "SummonIndicator", resurrect = "ResurrectIndicator",
    phase = "PhaseIndicator", raidRole = "RaidRoleIndicator",
}

local function Toggle(frame, element, widget, on)
    if not frame.EnableElement then return end
    if on then
        if not frame[element] then frame[element] = widget end
        if frame.guiStyled and not frame:IsElementEnabled(element) then frame:EnableElement(element) end
    else
        if frame:IsElementEnabled(element) then frame:DisableElement(element) end
        -- before oUF enabled the elements (style time): keep it from enabling
        if not frame.guiStyled then frame[element] = nil end
        if widget and widget.Hide then widget:Hide() end
    end
end

function PR:ToggleElements(frame)
    local d = self:FD(frame)
    if d.preview then return end
    local l = self:L(d.kind)
    local ic = l.icons
    for key, element in pairs(ICON_ELEMENTS) do
        Toggle(frame, element, d.icons[key], ic[key].enabled)
    end
    Toggle(frame, "AssistantIndicator", d.icons.assist, ic.leader.enabled and ic.leader.assist)
    if not (ic.role.enabled and self:Look(d.kind, "role").text) then d.roleText:Hide() end
    if not (ic.ping and ic.ping.enabled) then d.ping:Hide() end
    if d.rangeEl then
        d.rangeEl.outsideAlpha = self:Look(d.kind, "range").alpha
        Toggle(frame, "Range", d.rangeEl, l.range.enabled)
        if not l.range.enabled then
            frame:SetAlpha(1)
            d.rangeA = nil   -- range alpha cache (RangeOverride) no longer matches
        end
    end
    Toggle(frame, "ThreatIndicator", d.aggro, l.highlight.aggro.enabled)
    if frame.GUIDispel then
        if l.dispel.enabled then
            if not frame.GUIDispelOn then pcall(frame.GUIDispel.SetEnabled, frame.GUIDispel, true) end
        else
            pcall(frame.GUIDispel.SetEnabled, frame.GUIDispel, false)
        end
        frame.GUIDispelOn = l.dispel.enabled
    end
end

-------------------------------------------------------------------------------
-- Visuals that may change at any time (combat safe: no protected calls)
-------------------------------------------------------------------------------
function PR:UpdateBorderColors(frame)
    local d = self:FD(frame)
    local l = self:L(d.kind)
    local b = l.border
    local r, g, bl = b.color[1], b.color[2], b.color[3]
    if b.classColor then
        local cc = d.classColor
        if d.preview and d.fake and d.fake.class then cc = { U.ClassColor(d.fake.class) } end
        if cc then r, g, bl = cc[1], cc[2], cc[3] end
    end
    local a = tonumber(b.alpha) or 1
    local gr = b.gradient
    local grOn = gr and gr.enabled and type(gr.color) == "table"
    if d.texturedBorder then
        -- textured borders take one color (the gradient's start color)
        d.borderTex:SetBackdropBorderColor(r, g, bl, a)
    else
        GUI:SetBorderColor(frame, r, g, bl, a)
        local bd = grOn and GUI:GetBackdrop(frame)
        if bd and bd.border then
            local c2 = gr.color
            local B = bd.border
            local from, to = CreateColor(r, g, bl, a), CreateColor(c2[1], c2[2], c2[3], a)
            if gr.dir == "VERTICAL" then
                -- start color at the top (vertical gradients run bottom -> top)
                B.l:SetGradient("VERTICAL", to, from)
                B.r:SetGradient("VERTICAL", to, from)
                B.b:SetVertexColor(c2[1], c2[2], c2[3], a)
            else
                B.t:SetGradient("HORIZONTAL", from, to)
                B.b:SetGradient("HORIZONTAL", from, to)
                B.r:SetVertexColor(c2[1], c2[2], c2[3], a)
            end
        end
    end
    -- hover beats target
    local hb = l.highlight
    local c, size
    if d.hovered and hb.hover.enabled then c, size = hb.hover.color, hb.hover.size
    elseif d.isTarget and hb.target.enabled then c, size = hb.target.color, hb.target.size end
    if c and size > 0 then
        GUI:SetBorderSize(d.hl, size)
        GUI:SetBorderColor(d.hl, c[1], c[2], c[3], 1)
        d.hl:Show()
    else
        d.hl:Hide()
    end
    local fill = hb.hover.fill or 0
    if d.hovered and hb.hover.enabled and fill > 0 then
        local hc = hb.hover.color
        d.hoverFill:SetVertexColor(hc[1], hc[2], hc[3], fill)
        d.hoverFill:Show()
    else
        d.hoverFill:Hide()
    end
    local ag = hb.aggro.color
    GUI:SetBorderColor(d.aggro, ag[1], ag[2], ag[3], 1)
end

function PR:UpdateClassColor(frame)
    local d = self:FD(frame)
    if d.preview then return end
    local r, g, b = self:ClassColor(frame.__unit)
    d.classColor = r and { r, g, b } or nil
end

function PR:UpdateTarget(frame)
    local d = self:FD(frame)
    if d.preview then return end
    local unit = frame.__unit
    d.isTarget = unit and UnitExists("target") and Plain(UnitIsUnit(unit, "target")) or false
end

function PR:UpdateTargetHighlights()
    for frame in pairs(self.frames) do
        local d = self:FD(frame)
        local was = d.isTarget
        self:UpdateTarget(frame)
        if was ~= d.isTarget then self:UpdateBorderColors(frame) end
    end
end

-- combat icon (secret-safe through SetAlphaFromBoolean) + hide-in-combat icons
function PR:UpdateCombatIcons(frame)
    local d = self:FD(frame)
    if not d.built then return end
    local ic = self:L(d.kind).icons
    -- (InCombatLockdown is still false inside PLAYER_REGEN_DISABLED)
    local inCombat = self.inCombat or InCombatLockdown()
    local ra = (ic.role.hideInCombat and inCombat) and 0 or 1
    -- UNIT_FLAGS fires often: the role / leader alphas (plain numbers, set
    -- only here) are change-checked; the combat icon stays per call (secret)
    if d.ciRoleA ~= ra then
        d.ciRoleA = ra
        d.icons.role:SetAlpha(ra)
        d.roleText:SetAlpha(ra)
    end
    local la = (ic.leader.hideInCombat and inCombat) and 0 or 1
    if d.ciLeadA ~= la then
        d.ciLeadA = la
        d.icons.leader:SetAlpha(la)
        d.icons.assist:SetAlpha(la)
    end
    local tex = d.icons.combat
    if d.preview then return end
    if ic.combat.enabled and frame.__unit then
        tex:Show()
        if tex.SetAlphaFromBoolean then
            tex:SetAlphaFromBoolean(UnitAffectingCombat(frame.__unit), 1, 0)
        else
            tex:SetAlpha(Plain(UnitAffectingCombat(frame.__unit)) and 1 or 0)
        end
    else
        tex:Hide()
    end
end

function PR:UpdateVisuals(frame)
    local d = self:FD(frame)
    if not d.built then return end
    self:UpdateBorderColors(frame)
    self:UpdateCombatIcons(frame)
    if d.preview then
        if self.PaintPreview then self:PaintPreview(frame) end
        return
    end
    if frame.__unit and frame.Health and frame:IsElementEnabled("Health") then
        UpdateHealthColor(frame, "GUI_Refresh", frame.__unit)
    end
end

-------------------------------------------------------------------------------
-- Role letters (T / H / D) instead of icons
-------------------------------------------------------------------------------
local ROLE_COLOR_KEY = { "tankColor", "healerColor", "dpsColor" }

function PR.PaintRoleText(fs, rc, idx)
    fs:SetText(PR.ROLE_LETTERS[idx])
    fs:SetTextColor(GUI.Colors:RoleColor(idx, rc.color, { rc[ROLE_COLOR_KEY[1]], rc[ROLE_COLOR_KEY[2]], rc[ROLE_COLOR_KEY[3]] }))
    fs:Show()
end

-------------------------------------------------------------------------------
-- Ping marker: Blizzard's compact unit frames show the ping icon of a unit
-- (the ping events are restricted for addons). A post-hook on that icon's
-- ShowPing / ClearPing mirrors it on our button of the same unit. Frames
-- that are forbidden (nameplates) are skipped; only plain unit tokens and
-- plain kit strings are used.
-------------------------------------------------------------------------------
local pingHooked = U.WeakTable()
local PING_TIME = 20

local function ButtonForUnit(unit)
    for frame in pairs(PR.frames) do
        if frame.__unit == unit and frame:IsVisible() then return frame end
    end
    for frame in pairs(PR.frames) do
        local u = frame.__unit
        if u and frame:IsVisible() and Plain(UnitIsUnit(u, unit)) then return frame end
    end
end

local function AtlasOK(atlas)
    if C_Texture and C_Texture.GetAtlasInfo then return C_Texture.GetAtlasInfo(atlas) ~= nil end
    return true
end

-- show a ping kit on a button (preview frames call it with fake data)
function PR:ShowPing(frame, kit)
    local d = self:FD(frame)
    local cfg = self:L(d.kind).icons.ping
    if not (cfg and cfg.enabled and d.ping) then return end
    local bgAtlas, fgAtlas = "Ping_Frame_BG_" .. kit, "Ping_Frame_" .. kit
    if not AtlasOK(fgAtlas) then return end
    local p = d.ping
    if AtlasOK(bgAtlas) then p.bg:SetAtlas(bgAtlas) p.bg:Show() else p.bg:Hide() end
    p.fg:SetAtlas(fgAtlas)
    p:Show()
    d.pingUnit = frame.__unit
    local token = (d.pingToken or 0) + 1
    d.pingToken = token
    if not d.preview then
        C_Timer.After(PING_TIME, function()
            if d.pingToken == token then p:Hide() d.pingUnit = nil end
        end)
    end
end

local function OwnerUnit(cuf)
    local u = cuf.unit
    if type(u) ~= "string" or issecretvalue(u) or u:find("nameplate", 1, true) then return nil end
    return u
end

local function HookPingIcon(cuf)
    if type(cuf) ~= "table" or (cuf.IsForbidden and cuf:IsForbidden()) then return end
    local icon = cuf.pingIconFrame
    if type(icon) ~= "table" or pingHooked[icon] or type(icon.ShowPing) ~= "function" then return end
    pingHooked[icon] = true
    hooksecurefunc(icon, "ShowPing", function(_, kit)
        if type(kit) ~= "string" or issecretvalue(kit) then return end
        local unit = OwnerUnit(cuf)
        local frame = unit and ButtonForUnit(unit)
        if frame then PR:Step(PR.ShowPing, PR, frame, kit) end
    end)
    if type(icon.ClearPing) == "function" then
        hooksecurefunc(icon, "ClearPing", function()
            local unit = OwnerUnit(cuf)
            local frame = unit and ButtonForUnit(unit)
            if frame then
                local d = PR:FD(frame)
                d.pingToken = (d.pingToken or 0) + 1
                d.pingUnit = nil
                d.ping:Hide()
            end
        end)
    end
end

function PR:HookPings()
    if self.pingHooksInstalled then return end
    self.pingHooksInstalled = true
    if type(_G.CompactUnitFrame_SetUpFrame) == "function" then
        hooksecurefunc("CompactUnitFrame_SetUpFrame", function(cuf) PR:Step(HookPingIcon, cuf) end)
    end
    -- compact frames that exist already
    for i = 1, 40 do self:Step(HookPingIcon, _G["CompactRaidFrame" .. i]) end
    for i = 1, 5 do self:Step(HookPingIcon, _G["CompactPartyFrameMember" .. i]) end
end

-------------------------------------------------------------------------------
-- Range (secret-safe): spell checks for dead units / short-range classes,
-- otherwise UnitInRange through SetAlphaFromBoolean
-------------------------------------------------------------------------------
local REZ_SPELL = { DRUID = 20484, PRIEST = 2006, PALADIN = 7328, SHAMAN = 2008, MONK = 115178,
                    DEATHKNIGHT = 61999, WARLOCK = 20707, EVOKER = 361227 }
local FRIENDLY_SPELL = { EVOKER = 361469, ROGUE = 36554 }
local rezSpell, friendlySpell

function PR:UpdateRangeSpells()
    local _, class = UnitClass("player")
    local function Known(id) return id and IsPlayerSpell and IsPlayerSpell(id) and id or nil end
    rezSpell = Known(REZ_SPELL[class or ""])
    friendlySpell = Known(FRIENDLY_SPELL[class or ""])
    -- only while grouped with a usable spell (solo / without spell: no ticker)
    if not ((rezSpell or friendlySpell) and IsInGroup()) then
        if self.rangeTicker then
            self.rangeTicker:Cancel()
            self.rangeTicker = nil
        end
        return
    end
    if not self.rangeTicker then
        -- spell range has no event: refine twice a second. Perf: oUF already
        -- runs RangeOverride on UNIT_IN_RANGE_UPDATE / UNIT_CONNECTION, and
        -- UNIT_PHASE is wired in PR:Style, so without a friendly range spell
        -- an alive unit (UnitInRange path, fully event-driven) is skipped;
        -- only dead units (rez spell range) are ticked, plus one more tick
        -- after a spell-path result so a revived unit returns to UnitInRange.
        self.rangeTicker = C_Timer.NewTicker(0.5, function()
            local all = friendlySpell ~= nil
            for frame in pairs(PR.frames) do
                if frame:IsVisible() and frame.Range and frame:IsElementEnabled("Range") then
                    local unit = frame.__unit
                    if all or (unit and (PR:FD(frame).rangeSpell or UnitIsDeadOrGhost(unit))) then
                        PR.RangeOverride(frame, "GUI_RangeTick")
                    end
                end
            end
        end)
    end
end

local function SpellRange(id, unit)
    if not (id and C_Spell and C_Spell.IsSpellInRange) then return nil end
    local r = C_Spell.IsSpellInRange(id, unit)
    if issecretvalue(r) or r == nil then return nil end
    return r
end

-- tick: only the 0.5 s ticker skips an unchanged alpha (d.rangeA = last plain
-- alpha set here, nil after a secret SetAlphaFromBoolean); oUF events always
-- set it, so an alpha changed elsewhere (range toggled off/on) is re-applied
local function SetRangeAlpha(frame, d, a, tick)
    if tick and d.rangeA == a then return end
    d.rangeA = a
    frame:SetAlpha(a)
end

function PR.RangeOverride(frame, event)
    local element, unit = frame.Range, frame.__unit
    if not unit then return end
    local d = PR:FD(frame)
    local tick = event == "GUI_RangeTick"
    d.rangeSpell = nil
    local inA, outA = element.insideAlpha or 1, element.outsideAlpha or 0.4
    if Plain(UnitIsUnit(unit, "player")) then SetRangeAlpha(frame, d, inA, tick) return end
    if not UnitIsConnected(unit) then SetRangeAlpha(frame, d, 0.8, tick) return end
    local phase = Plain(UnitPhaseReason and UnitPhaseReason(unit))
    if phase then SetRangeAlpha(frame, d, outA, tick) return end
    local r
    if UnitIsDeadOrGhost(unit) then r = SpellRange(rezSpell, unit)
    else r = SpellRange(friendlySpell, unit) end
    if r ~= nil then
        d.rangeSpell = true
        SetRangeAlpha(frame, d, r and inA or outA, tick)
        return
    end
    if frame.SetAlphaFromBoolean then
        d.rangeA = nil
        frame:SetAlphaFromBoolean(UnitInRange(unit), inA, outA)
    else
        local v = Plain(UnitInRange(unit))
        SetRangeAlpha(frame, d, (v == false) and outA or inA, tick)
    end
end

-- phase changes have no range event: re-evaluate that button's alpha
local function RangePhaseChanged(frame)
    if frame.Range and frame:IsElementEnabled("Range") then PR.RangeOverride(frame, "UNIT_PHASE") end
end

local function CombatIconsChanged(frame) PR:UpdateCombatIcons(frame) end

-------------------------------------------------------------------------------
-- Threat border (secret status = no aggro shown)
-------------------------------------------------------------------------------
local function ThreatOverride(frame, _, unit)
    if unit and unit ~= frame.__unit then return end
    unit = frame.__unit
    local el = frame.ThreatIndicator
    local status = unit and UnitExists(unit) and UnitThreatSituation(unit)
    if status and not issecretvalue(status) and status >= 2 then el:Show() else el:Hide() end
end

-------------------------------------------------------------------------------
-- Dispel highlight: one engine aura slot per dispel type. The engine shows
-- the slot while a matching debuff exists; everything visible is built in
-- the creation window (initializeFrame), Lua never reads the dispel type.
-------------------------------------------------------------------------------
local function DispelVisual(frame, button, dtype, prio)
    local d = PR:FD(frame)
    local dc = PR:Look(d.kind, "dispel")
    local c = PR:DispelColors()[dtype] or { 1, 1, 1 }
    button:SetSize(1, 1)
    if button.EnableMouse then button:EnableMouse(false) end
    button:SetFrameLevel(d.health:GetFrameLevel() + LVL_DISPEL - 1 + (6 - prio))
    if dc.overlay ~= "none" then
        local ov = button:CreateTexture(nil, "ARTWORK", nil, 2)
        if dc.overlay == "fill" then
            ov:SetPoint("TOPLEFT", d.health, "TOPLEFT")
            ov:SetPoint("BOTTOMRIGHT", d.health:GetStatusBarTexture(), "BOTTOMRIGHT")
        else
            ov:SetAllPoints(d.health)
        end
        if dc.overlay == "gradient" then
            ov:SetTexture(GUI.Media.tex.fadeV)
        else
            ov:SetTexture(GUI.Media.tex.white)
        end
        ov:SetVertexColor(c[1], c[2], c[3], dc.alpha)
    end
    if (dc.border or 0) > 0 then
        local bf = CreateFrame("Frame", nil, button)
        bf:SetAllPoints(frame)
        bf:SetFrameLevel(frame:GetFrameLevel() + LVL_BORDER + 1)
        GUI:CreateBackdrop(bf)
        GUI:SetBackdropColor(bf, 0, 0, 0, 0)
        GUI:SetBorderSize(bf, dc.border)
        GUI:SetBorderColor(bf, c[1], c[2], c[3], 1)
    end
    if dc.icon.enabled then
        local it = button:CreateTexture(nil, "OVERLAY", nil, 3)
        it:SetAtlas("RaidFrame-Icon-Debuff" .. dtype)
        it:SetSize(dc.icon.size, dc.icon.size)
        it:SetPoint("CENTER", d.health, dc.icon.point, dc.icon.x, dc.icon.y)
    end
end

function PR:BuildDispel(frame)
    local d = self:FD(frame)
    if d.preview or not frame.CreateAurasElement then return end
    local l = self:L(d.kind)
    local ok, el = pcall(frame.CreateAurasElement, frame, { initialAnchor = "TOPLEFT" })
    if not ok or not el then return end
    el:SetAllPoints(d.health)
    el:SetFrameLevel(d.health:GetFrameLevel() + LVL_DISPEL - 1)
    el.disableMouse = true
    el.disableCooldown = true
    local pct = IsPlayerSpell and IsPlayerSpell(383013)   -- Poison Cleansing Totem
    for prio, dtype in ipairs(self.DISPEL_TYPES) do
        local filter = "HARMFUL"
        if l.dispel.onlyMine and not (dtype == "Poison" and pct) then filter = "HARMFUL|RAID_PLAYER_DISPELLABLE" end
        pcall(el.AddSlot, el, filter, {
            candidateFilters = { includeDispelTypes = { [dtype] = true } },
            initializeFrame = function(button) PR:Step(DispelVisual, frame, button, dtype, prio) end,
        })
    end
    frame.GUIDispel = el
    frame.GUIDispelOn = true
    d.dispelSig = self:DispelSig(d.kind)
end

function PR:DispelSig(kind)
    local dc = self:Look(kind, "dispel")
    local parts = { tostring(self:L(kind).dispel.onlyMine), dc.overlay, dc.alpha, dc.border, tostring(dc.icon.enabled),
                    dc.icon.size, dc.icon.point, dc.icon.x, dc.icon.y }
    local colors = self:DispelColors()
    for _, t in ipairs(self.DISPEL_TYPES) do
        local c = colors[t] or { 1, 1, 1 }
        parts[#parts + 1] = ("%.2f,%.2f,%.2f"):format(c[1], c[2], c[3])
    end
    return table.concat(parts, "|")
end

-- retire an aura container: oUF keeps a reference, so make it inert
function PR.KillAuras(el)
    if not el then return end
    pcall(el.SetEnabled, el, false)
    el:Hide()
    el:ClearAllPoints()
    local noop = function() end
    el.SetUnit, el.ForceUpdate, el.SetEnabled, el.PostUpdate = noop, noop, noop, nil
    el.GetUnit = function() return nil end
end

-- dispel visuals are fixed at creation: rebuild when they changed
function PR:LayoutDispel(frame)
    local d = self:FD(frame)
    if d.preview or not frame.GUIDispel then return end
    if d.dispelSig == self:DispelSig(d.kind) then return end
    self.KillAuras(frame.GUIDispel)
    frame.GUIDispel = nil
    self:BuildDispel(frame)
    local el = frame.GUIDispel
    if el and frame.__unit then
        pcall(el.SetEnabled, el, true)
        pcall(el.SetUnit, el, frame.__unit)
    end
end

-------------------------------------------------------------------------------
-- Hover + tooltip (HookScript: the header template's secure enter/leave
-- handlers must stay intact for click casting)
-------------------------------------------------------------------------------
local function OnEnter(frame)
    local d = PR:FD(frame)
    d.hovered = true
    PR:UpdateBorderColors(frame)
    local mode = PR:L(d.kind).tooltip
    if mode == "never" or (mode == "ooc" and InCombatLockdown()) then return end
    local u = frame.__unit
    if not u or not UnitExists(u) then return end
    GameTooltip_SetDefaultAnchor(GameTooltip, frame)
    GameTooltip:SetUnit(u)
    GameTooltip:Show()
end

local function OnLeave(frame)
    local d = PR:FD(frame)
    d.hovered = false
    PR:UpdateBorderColors(frame)
    GameTooltip:Hide()
end

-- after every full oUF update (unit change, show, zoning)
local function PostUpdate(frame)
    local d = PR:FD(frame)
    if d.pingUnit and d.pingUnit ~= frame.__unit then
        d.pingUnit = nil
        d.ping:Hide()
    end
    PR:UpdateClassColor(frame)
    PR:UpdateTarget(frame)
    PR:UpdatePowerShown(frame)
    PR:ApplyAbsorbShown(frame)
    PR:UpdateBorderColors(frame)
    PR:UpdateCombatIcons(frame)
    -- oUF's Auras element enables every aura container of the frame (once,
    -- after the style ran): keep a switched-off dispel highlight off
    local el = frame.GUIDispel
    if el and not frame.GUIDispelOn then pcall(el.SetEnabled, el, false) end
    PR:RunHooks("unit", frame)
end

-------------------------------------------------------------------------------
-- oUF style
-------------------------------------------------------------------------------
function PR:KindOf(frame)
    local parent = frame:GetParent()
    local pd = parent and self:FD(parent)
    return (pd and pd.kind) or self.spawnKind or "raid"
end

function PR:Style(frame)
    GUI.oUFPatch(frame)   -- before oUF enables the elements (Core\oUFPatches.lua)
    local kind = self:KindOf(frame)
    local d = self:FD(frame)
    d.kind = kind
    self.frames[frame] = kind
    self:BuildButton(frame)

    frame:RegisterForClicks("AnyUp")
    frame:HookScript("OnEnter", OnEnter)
    frame:HookScript("OnLeave", OnLeave)

    local health = d.health
    health.UpdateColor = UpdateHealthColor
    health.DamageAbsorb = d.absorb
    health.OverDamageAbsorbIndicator = d.overAbsorb
    health.HealAbsorb = d.healAbsorb
    health.HealingAll = d.prediction
    health.TempLoss = d.maxLoss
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
    health.PostUpdate = HealthPostUpdate
    frame.Health = health

    local power = d.power
    power.colorPower = true
    power.colorDisconnected = true
    power.PostUpdateColor = PostPowerColor
    power.skipTickColor = true     -- color unchanged by value ticks (Core\oUFPatches.lua)
    frame.Power = power

    local ic = d.icons
    frame.GroupRoleIndicator = ic.role
    frame.LeaderIndicator = ic.leader
    frame.AssistantIndicator = ic.assist
    frame.RaidTargetIndicator = ic.raidMarker
    -- 12.2: the secret raid target index has no Quantity tag: own update
    -- (inline texture glyph) instead of oUF's SetRaidTargetIconTexture.
    -- 71601: now Index (SetSpriteSheetCell asks for Index) - can be
    -- simplified after an in-game test
    if GUI.is122 then ic.raidMarker.Override = GUI.Compat.RaidMarkerOverride end
    frame.ReadyCheckIndicator = ic.readyCheck
    frame.SummonIndicator = ic.summon
    frame.ResurrectIndicator = ic.resurrect
    frame.PhaseIndicator = ic.phase
    frame.RaidRoleIndicator = ic.raidRole
    -- role is an Enum.LFGRole number (nil when secret / none)
    ic.role.PostUpdate = function(el, role)
        local rt = PR:FD(frame).roleText
        -- newer oUF lets Blizzard paint the icon and passes no role: read it here
        if role == nil and frame.__unit and UnitGroupRolesAssignedEnum then
            role = UnitGroupRolesAssignedEnum(frame.__unit)
        end
        if issecretvalue(role) or not role or not Enum.LFGRole then
            rt:Hide()
            return
        end
        local kind = PR:FD(frame).kind
        local rc = PR:L(kind).icons.role
        local look = PR:Look(kind, "role")
        local idx, show
        if role == Enum.LFGRole.Tank then idx, show = 1, rc.tank
        elseif role == Enum.LFGRole.Healer then idx, show = 2, rc.healer
        elseif role == Enum.LFGRole.Damage then idx, show = 3, rc.dps end
        if idx and show and look.text then
            el:Hide()
            PR.PaintRoleText(rt, look, idx)
        elseif idx and show then
            rt:Hide()
            PR.PaintRoleIcon(el, look, idx)
            el:Show()
        else
            rt:Hide()
            el:Hide()
        end
    end
    d.rangeEl = { insideAlpha = 1, outsideAlpha = self:Look(kind, "range").alpha, Override = PR.RangeOverride }
    frame.Range = d.rangeEl
    d.aggro.Override = ThreatOverride
    frame.ThreatIndicator = d.aggro

    frame:RegisterEvent("UNIT_FLAGS", CombatIconsChanged)
    frame:RegisterEvent("UNIT_PHASE", RangePhaseChanged)
    frame.PostUpdate = PostUpdate

    self:BuildDispel(frame)
    self:HookPings()
    self:RunHooks("style", frame)
    self:LayoutButton(frame)
    frame.guiStyled = true
end
