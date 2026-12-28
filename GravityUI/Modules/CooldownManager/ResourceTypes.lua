-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: Resources - what each bar shows
--   power / health / alternate mana and the class resource of the current
--   class + specialization (combo points, holy power, chi, soul shards,
--   arcane charges, essence, runes, stagger, soul fragments, Maelstrom
--   Weapon, Tip of the Spear, Icicles, hybrid main resources as a bar).
--
-- Secret values go straight into the widgets; Lua math only runs on values
-- issecretvalue reports as plain (partial essence / shard fills, rune
-- timers, stagger color levels). Pips use the "one value, ranges i-1..i"
-- trick from Resources.lua, so even secret counts fill correctly.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken or not CDM.RES then return end
CDM.broken = true

local RES = CDM.RES
local Plain = RES.Plain
local issecretvalue = issecretvalue or function() return false end
local floor, max, min, ceil, pcall, ipairs = math.floor, math.max, math.min, math.ceil, pcall, ipairs
local pairs, type, tonumber = pairs, type, tonumber

local PT = (Enum and Enum.PowerType) or {}
local P_MANA, P_RAGE, P_FOCUS, P_ENERGY = PT.Mana or 0, PT.Rage or 1, PT.Focus or 2, PT.Energy or 3
local P_COMBO, P_RUNES, P_SHARDS, P_LUNAR = PT.ComboPoints or 4, PT.Runes or 5, PT.SoulShards or 7, PT.LunarPower or 8
local P_HOLY, P_MAELSTROM, P_CHI, P_INSANITY = PT.HolyPower or 9, PT.Maelstrom or 11, PT.Chi or 12, PT.Insanity or 13
local P_ARCANE, P_ESSENCE = PT.ArcaneCharges or 16, PT.Essence or 19

-- specializations
local SPEC = {
    BALANCE = 102, FERAL = 103, GUARDIAN = 104,
    BREWMASTER = 268, WINDWALKER = 269,
    ARCANE = 62, FIRE = 63, FROST_MAGE = 64,
    DESTRUCTION = 267,
    ELEMENTAL = 262, ENHANCEMENT = 263,
    SHADOW = 258,
    VENGEANCE = 581, DEVOURER = 1480,
    SURVIVAL = 255,
    BLOOD = 250, FROST_DK = 251, UNHOLY = 252,
}
RES.SPEC = SPEC

-- specs whose main power can move to the class resource bar (mana on the power bar)
local HYBRID = {
    [SPEC.BALANCE]   = { ptype = P_LUNAR, token = "LUNAR_POWER" },
    [SPEC.ELEMENTAL] = { ptype = P_MAELSTROM, token = "MAELSTROM" },
    [SPEC.SHADOW]    = { ptype = P_INSANITY, token = "INSANITY" },
}
RES.HYBRID = HYBRID

local RESTS_FULL = { MANA = true, ENERGY = true, FOCUS = true }

-- spell / aura ids
local AURA_MAELSTROM_WEAPON = 344179
local TALENT_MAELSTROM_WEAPON = 187880
local AURA_TIP_OF_THE_SPEAR = 260286
local TALENT_TIP_OF_THE_SPEAR = 260285
local AURA_ICICLES = 205473
local SPELL_SPIRIT_BOMB = 228477         -- cast count = soul fragments (Vengeance)
local AURA_DARK_HEART = 1225789          -- Devourer soul fragments
local AURA_SILENCE_WHISPERS = 1227702    -- Devourer soul fragments during Void Metamorphosis
local AURA_VOID_META = 1217607

local scaleTo100 = CurveConstants and CurveConstants.ScaleTo100

local function Num(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if ok then return v end
end

local function PowerPct(ptype)
    if UnitPowerPercent and scaleTo100 then
        local v = Num(UnitPowerPercent, "player", ptype, true, scaleTo100)
        if RES.Has(v) then return v end
    end
    local cur, mx = UnitPower("player", ptype), UnitPowerMax("player", ptype)
    if Plain(cur) and Plain(mx) and mx > 0 then return cur / mx * 100 end
    return 0
end
RES.PowerPct = PowerPct

local function Aura(id)
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return nil end
    local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
    if ok then return a end
end
RES.Aura = Aura

local function MaxStacks(id, fallback)
    local v = C_Spell and C_Spell.GetSpellMaxCumulativeAuraApplications and Num(C_Spell.GetSpellMaxCumulativeAuraApplications, id)
    if Plain(v) and v > 0 then return v end
    return fallback
end

local function Spec() return RES.specID end

-------------------------------------------------------------------------------
-- Shared update pieces
-------------------------------------------------------------------------------
local function TokenFilter(_, _, src, _, token)
    return issecretvalue(token) or token == nil or token == src.token
end

-- color of a power-type bar incl. the threshold curve (game evaluates secret %)
-- threshold curve per widget: rebuilt only when its inputs change (no per-event key strings)
local function CardCurve(w, card, r, g, b)
    local t = (tonumber(card.value) or 0) / 100
    local c = card.color
    local below = card.below and true or false
    local k = w.curveKey
    if k and k[1] == t and k[2] == below and k[3] == r and k[4] == g and k[5] == b
            and k[6] == c[1] and k[7] == c[2] and k[8] == c[3] then
        return w.curve
    end
    k = k or {}
    k[1], k[2], k[3], k[4], k[5], k[6], k[7], k[8] = t, below, r, g, b, c[1], c[2], c[3]
    w.curveKey = k
    w.curve = RES:ThresholdCurve(t, card.below, r, g, b, c[1], c[2], c[3])
    return w.curve
end

-- the game evaluates the (secret) percent and returns a color object
-- 12.2: a curve handed to UnitPowerPercent / UnitHealthPercent answers without
-- the Color capability (SetStatusBarColor refuses it). The percent itself is
-- Scalar, and our color curve evaluated with it answers a color that carries
-- Color. (Both callers pcall: a refusal keeps the base color.)
local function PowerCurveColor(w, ptype, curve)
    local col
    if GUI.is122 then
        col = curve:Evaluate(UnitPowerPercent("player", ptype, false))
    else
        col = UnitPowerPercent("player", ptype, false, curve)
    end
    RES:FillColor(w, col:GetRGB())
end

local function HealthCurveColor(w, curve)
    local col
    if GUI.is122 then
        col = curve:Evaluate(UnitHealthPercent("player", true))
    else
        col = UnitHealthPercent("player", true, curve)
    end
    RES:FillColor(w, col:GetRGB())
end

local function PowerColorUpdate(w, src)
    local r, g, b = RES:BaseColor(w.key)
    local card = RES:Card(w.key)
    if card.enabled and UnitPowerPercent then
        local curve = CardCurve(w, card, r, g, b)
        if curve and pcall(PowerCurveColor, w, src.ptype, curve) then return end
    end
    RES:FillColor(w, r, g, b)
end

local function PowerText(w, src, cur, maxv)
    local fmt = RES:BarDB(w.key).textFormat
    if fmt == "none" then return end
    if fmt == "smart" then fmt = (src.token == "MANA") and "percent" or "current" end
    if fmt == "percent" then
        RES:SetText(w, "%.0f%%", PowerPct(src.ptype))
    elseif fmt == "current" or fmt == "value" then
        RES:SetText(w, "%s", RES.Abbr(cur))
    elseif fmt == "currentmax" or fmt == "valuemax" then
        RES:SetText(w, "%s / %s", RES.Abbr(cur), RES.Abbr(maxv))
    elseif fmt == "currentpercent" then
        RES:SetText(w, "%s | %.0f%%", RES.Abbr(cur), PowerPct(src.ptype))
    elseif fmt == "percentcurrent" then
        RES:SetText(w, "%.0f%% | %s", PowerPct(src.ptype), RES.Abbr(cur))
    else
        RES:SetText(w, nil)
    end
end

local function UpdatePowerBar(_, w, src, event)
    local cur = UnitPower("player", src.ptype)
    local maxv = UnitPowerMax("player", src.ptype)
    RES:SetBar(w, cur, maxv)
    PowerColorUpdate(w, src)
    if event == "UNIT_MAXPOWER" or not w.marksPlaced then
        w.marksPlaced = true
        RES:PlaceMarks(w, Plain(maxv) and maxv or nil)
    end
    PowerText(w, src, cur, maxv)
end

local function PowerIdle(_, _, src)
    if not UnitPowerPercent then return nil end
    if GUI.is122 then
        -- 12.2: the alpha goes to SetAlpha, which asks for Color (RES:IdleAlpha122)
        local pct = Num(UnitPowerPercent, "player", src.ptype, false)
        if not RES.Has(pct) then return nil end
        return RES:IdleAlpha122(pct, src.restsFull)
    end
    local curve = RES:IdleCurve(src.restsFull)
    if not curve then return nil end
    local ok, a = pcall(UnitPowerPercent, "player", src.ptype, false, curve)
    if ok then return a end
end

local function PowerMarkMax(src)
    return function()
        local m = UnitPowerMax("player", src.ptype)
        return Plain(m) and m or nil
    end
end

local function PowerBarSource(id, ptype, token)
    local src = {
        id = id, mode = "bar", ptype = ptype, token = token, restsFull = RESTS_FULL[token] or false,
        update = UpdatePowerBar, idle = PowerIdle,
        events = { UNIT_POWER_FREQUENT = true, UNIT_MAXPOWER = true },
        filter = { UNIT_POWER_FREQUENT = TokenFilter, UNIT_MAXPOWER = TokenFilter },
    }
    src.markMax = PowerMarkMax(src)
    return src
end

-------------------------------------------------------------------------------
-- Power bar
-------------------------------------------------------------------------------
local function DisplayPower()
    local ptype, token = UnitPowerType("player")
    if not Plain(ptype) then return P_MANA, "MANA" end
    if not Plain(token) or not token then token = nil end
    return ptype, token
end

local function HybridActive()
    local h = HYBRID[Spec() or 0]
    if not h then return nil end
    local cr = RES:BarDB("classres")
    if not (cr and cr.enabled and cr.hybridAsResource) then return nil end
    local ptype = DisplayPower()
    if ptype ~= h.ptype then return nil end   -- e.g. Balance in cat / bear form
    return h
end
RES.HybridActive = HybridActive

RES.resolvers.power = function()
    local ptype, token = DisplayPower()
    if HybridActive() then ptype, token = P_MANA, "MANA" end
    local mx = UnitPowerMax("player", ptype)
    if Plain(mx) and mx <= 0 then return nil end
    return PowerBarSource("power" .. ptype, ptype, token or "MANA")
end

-------------------------------------------------------------------------------
-- Alternate mana (druid forms, Shadow / Elemental / Balance on their main power)
-------------------------------------------------------------------------------
local ALT_MANA_CLASS = { DRUID = true, PRIEST = true, SHAMAN = true }

RES.resolvers.altmana = function()
    if not ALT_MANA_CLASS[RES.class] then return nil end
    local ptype = DisplayPower()
    if ptype == P_MANA or HybridActive() then return nil end
    local mx = UnitPowerMax("player", P_MANA)
    if Plain(mx) and mx <= 0 then return nil end
    return PowerBarSource("altmana", P_MANA, "MANA")
end

-------------------------------------------------------------------------------
-- Health bar (+ absorbs, heal absorbs, incoming heals, max health loss)
-------------------------------------------------------------------------------
local function HealthPct()
    if UnitHealthPercent and scaleTo100 then
        local v = Num(UnitHealthPercent, "player", true, scaleTo100)
        if RES.Has(v) then return v end
    end
    local cur, mx = UnitHealth("player"), UnitHealthMax("player")
    if Plain(cur) and Plain(mx) and mx > 0 then return cur / mx * 100 end
    return 0
end

local function HealthColor()
    local c = GUI.oUF and GUI.oUF.colors and GUI.oUF.colors.health
    if c and c.GetRGB then return c:GetRGB() end
    return 0.2, 0.8, 0.3
end

local function NewOverlay(w, layerOffset)
    local o = RES.NewStatusBar(w.sb)
    o:SetFrameLevel(w.sb:GetFrameLevel() + layerOffset)
    o:Hide()
    return o
end

-- overlay geometry follows the health fill edge (anchors move with secret values)
RES.PostGeometry.health = function(w)
    if not w.absorb then return end
    local fill = w.sb:GetStatusBarTexture()
    local v = w.vertical
    for _, o in ipairs({ w.absorb, w.incoming }) do
        o:ClearAllPoints()
        RES.OrientBar(o, v)
        if v then
            o:SetPoint("BOTTOMLEFT", fill, "TOPLEFT")
            o:SetPoint("BOTTOMRIGHT", fill, "TOPRIGHT")
            o:SetHeight(max(1, (w.len or 100)))
        else
            o:SetPoint("TOPLEFT", fill, "TOPRIGHT")
            o:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT")
            o:SetWidth(max(1, (w.len or 100)))
        end
    end
    local ha = w.healAbsorb
    ha:ClearAllPoints()
    RES.OrientBar(ha, v)
    ha:SetReverseFill(true)
    if v then
        ha:SetPoint("TOPLEFT", fill, "TOPLEFT")
        ha:SetPoint("TOPRIGHT", fill, "TOPRIGHT")
        ha:SetHeight(max(1, (w.len or 100)))
    else
        ha:SetPoint("TOPRIGHT", fill, "TOPRIGHT")
        ha:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
        ha:SetWidth(max(1, (w.len or 100)))
    end
    local ml = w.maxLoss
    ml:ClearAllPoints()
    ml:SetAllPoints(w.sb)
    RES.OrientBar(ml, v)
    ml:SetReverseFill(true)
    ml:SetMinMaxValues(0, 1)
    -- colors after the orientation (rotating the texture may reset them)
    local db = RES:BarDB("health")
    local function Color(o, cfg)
        local c = cfg.color
        o:SetStatusBarColor(c[1], c[2], c[3], cfg.alpha or 1)
    end
    Color(w.absorb, db.absorb)
    Color(w.healAbsorb, db.healAbsorb)
    Color(w.incoming, db.incoming)
    Color(w.maxLoss, db.maxLoss)
end

RES.PostStyle.health = function(w, db)
    if not w.absorb then
        w.incoming = NewOverlay(w, 1)
        w.absorb = NewOverlay(w, 2)
        w.healAbsorb = NewOverlay(w, 3)
        w.maxLoss = NewOverlay(w, 4)
        -- overlays never draw past the bar
        w.sb:SetClipsChildren(true)
    end
    local tex = w.tex
    local function Set(o, cfg)
        o:SetStatusBarTexture(tex)
        local c = cfg.color
        o:SetStatusBarColor(c[1], c[2], c[3], cfg.alpha or 1)
        o:SetShown(cfg.show and true or false)
    end
    Set(w.absorb, db.absorb)
    Set(w.healAbsorb, db.healAbsorb)
    Set(w.incoming, db.incoming)
    Set(w.maxLoss, db.maxLoss)
end

local function HealthText(w, cur, maxv)
    local fmt = RES:BarDB("health").textFormat
    if fmt == "none" then return end
    if fmt == "percent" then
        RES:SetText(w, "%.0f%%", HealthPct())
    elseif fmt == "current" then
        RES:SetText(w, "%s", RES.Abbr(cur))
    elseif fmt == "currentmax" then
        RES:SetText(w, "%s / %s", RES.Abbr(cur), RES.Abbr(maxv))
    elseif fmt == "currentpercent" then
        RES:SetText(w, "%s | %.0f%%", RES.Abbr(cur), HealthPct())
    elseif fmt == "percentcurrent" then
        RES:SetText(w, "%.0f%% | %s", HealthPct(), RES.Abbr(cur))
    elseif fmt == "missing" then
        local miss = UnitHealthMissing and Num(UnitHealthMissing, "player", true)
        if RES.Has(miss) and C_StringUtil and C_StringUtil.TruncateWhenZero then
            local ok, s = pcall(C_StringUtil.TruncateWhenZero, miss)
            if ok then RES:SetText(w, "%s", s) return end
        end
        RES:SetText(w, "%s", RES.Abbr(RES.Val(miss, 0)))
    end
end

-- 12.2: the heal prediction overlays. The calculator's GetDamageAbsorbs /
-- GetHealAbsorbs / GetIncomingHeals amounts document no capability in 71601
-- (EllesmereUI confirms GetDamageAbsorbs in game), so SetValue may refuse
-- them; the unclamped UnitGetTotal* / UnitGetIncomingHeals values carry
-- Scalar and stand in (the bar clips its overlays). A value the bar still
-- refuses leaves that overlay empty, never an error.
local function OverlayValue122(o, maxv, v)
    local Set = GUI.Compat.SafeSet
    if not (Set(o, "SetMinMaxValues", 0, maxv) and Set(o, "SetValue", v)) then
        Set(o, "SetValue", 0)
    end
end

local function PredictionAmount122(calc, method, fallbackFn)
    local amount
    if calc then amount = Num(calc[method], calc) end
    if RES.Has(amount) and not GUI.Compat.Takes("calc." .. method, "Scalar", amount) then amount = nil end
    if not RES.Has(amount) and fallbackFn then amount = Num(fallbackFn, "player") end
    return RES.Val(amount, 0)
end

local function HealPrediction122(w, db, calc, maxv)
    if db.absorb.show then
        OverlayValue122(w.absorb, maxv, PredictionAmount122(calc, "GetDamageAbsorbs", UnitGetTotalAbsorbs))
    end
    if db.healAbsorb.show then
        OverlayValue122(w.healAbsorb, maxv, PredictionAmount122(calc, "GetHealAbsorbs", UnitGetTotalHealAbsorbs))
    end
    if db.incoming.show then
        OverlayValue122(w.incoming, maxv, PredictionAmount122(calc, "GetIncomingHeals", UnitGetIncomingHeals))
    end
end

local function UpdateHealth(_, w, _, event)
    local db = RES:BarDB("health")
    local calc = w.calc
    if calc == nil and CreateUnitHealPredictionCalculator then
        local ok, c = pcall(CreateUnitHealPredictionCalculator)
        calc = ok and c or false
        w.calc = calc
    end
    local cur, maxv
    if calc and UnitGetDetailedHealPrediction then
        pcall(UnitGetDetailedHealPrediction, "player", "player", calc)
        maxv = Num(calc.GetMaximumHealth, calc)
        cur = Num(calc.GetCurrentHealth, calc)
    end
    if not RES.Has(maxv) then maxv = UnitHealthMax("player") end
    if not RES.Has(cur) then cur = UnitHealth("player") end
    RES:SetBar(w, cur, maxv)

    -- color (threshold curve on the health percent)
    local r, g, b = RES:BaseColor("health")
    local card = RES:Card("health")
    local done = false
    if card.enabled and UnitHealthPercent then
        local curve = CardCurve(w, card, r, g, b)
        if curve then done = pcall(HealthCurveColor, w, curve) end
    end
    if not done then RES:FillColor(w, r, g, b) end

    if w.absorb then
        local Val = RES.Val
        if GUI.is122 then
            -- 12.2: calculator amounts without Scalar (HealPrediction122)
            HealPrediction122(w, db, calc, maxv)
        else
            if db.absorb.show then
                local amount
                if calc then amount = Num(calc.GetDamageAbsorbs, calc) end
                if not RES.Has(amount) then amount = Num(UnitGetTotalAbsorbs, "player") end
                w.absorb:SetMinMaxValues(0, maxv)
                w.absorb:SetValue(Val(amount, 0))
            end
            if db.healAbsorb.show then
                local amount
                if calc then amount = Num(calc.GetHealAbsorbs, calc) end
                if not RES.Has(amount) then amount = Num(UnitGetTotalHealAbsorbs, "player") end
                w.healAbsorb:SetMinMaxValues(0, maxv)
                w.healAbsorb:SetValue(Val(amount, 0))
            end
            if db.incoming.show then
                local amount
                if calc then amount = Num(calc.GetIncomingHeals, calc) end
                w.incoming:SetMinMaxValues(0, maxv)
                w.incoming:SetValue(Val(amount, 0))
            end
        end
        if db.maxLoss.show then
            local loss = GetUnitTotalModifiedMaxHealthPercent and Num(GetUnitTotalModifiedMaxHealthPercent, "player")
            w.maxLoss:SetValue(Val(loss, 0))
        end
    end
    if event == "UNIT_MAXHEALTH" or not w.marksPlaced then
        w.marksPlaced = true
        RES:PlaceMarks(w, Plain(maxv) and maxv or nil)
    end
    HealthText(w, cur, maxv)
end

local function HealthIdle()
    if not UnitHealthPercent then return nil end
    if GUI.is122 then
        -- 12.2: the alpha goes to SetAlpha, which asks for Color (RES:IdleAlpha122)
        local pct = Num(UnitHealthPercent, "player", true)
        if not RES.Has(pct) then return nil end
        return RES:IdleAlpha122(pct, true)
    end
    local curve = RES:IdleCurve(true)
    if not curve then return nil end
    local ok, a = pcall(UnitHealthPercent, "player", true, curve)
    if ok then return a end
end

RES.resolvers.health = function()
    return {
        id = "health", mode = "bar", colorFn = HealthColor, update = UpdateHealth, idle = HealthIdle,
        markMax = function()
            local m = UnitHealthMax("player")
            return Plain(m) and m or nil
        end,
        events = { UNIT_HEALTH = true, UNIT_MAXHEALTH = true, UNIT_ABSORB_AMOUNT_CHANGED = true,
                   UNIT_HEAL_ABSORB_AMOUNT_CHANGED = true, UNIT_HEAL_PREDICTION = true,
                   UNIT_MAX_HEALTH_MODIFIERS_CHANGED = true },
    }
end

-------------------------------------------------------------------------------
-- Class resource: pips
-------------------------------------------------------------------------------
-- remember the configured color per pip (partial / charged recolors restore it)
local function RememberColors(w)
    local db = RES:BarDB(w.key)
    local card = RES:Card(w.key)
    local r, g, b = RES:BaseColor(w.key)
    if card.enabled and card.below then r, g, b = card.color[1], card.color[2], card.color[3] end
    w.pipR, w.pipG, w.pipB, w.pipA = r, g, b, db.fillAlpha or 1
end

local function ConfigureDefault(_, w, src)
    local db = RES:BarDB(w.key)
    local opts
    if src.overflow and db.mwFive then
        local r, g, b = db.overflowColor[1], db.overflowColor[2], db.overflowColor[3]
        opts = { overflow = { offset = src.overflow, r = r, g = g, b = b } }
    end
    RES:ConfigurePips(w, opts)
    RememberColors(w)
    w.partialIdx, w.chargedSig = nil, nil
end

-- darker color on the partially filled pip (plain values only)
local function MarkPartial(w, value)
    local db = RES:BarDB(w.key)
    local idx
    if db.darkenPartial and Plain(value) then
        local whole = floor(value)
        if value - whole > 0.001 and whole < w.n then idx = whole + 1 end
    end
    if idx == w.partialIdx then return end
    local old = w.partialIdx and w.pips[w.partialIdx]
    if old then old.sb:SetStatusBarColor(w.pipR, w.pipG, w.pipB, w.pipA) end
    w.partialIdx = idx
    local p = idx and w.pips[idx]
    if p then p.sb:SetStatusBarColor(w.pipR * 0.6, w.pipG * 0.6, w.pipB * 0.6, w.pipA) end
end

local function PipText(w, cur, n, fmt)
    fmt = fmt or RES:BarDB(w.key).textFormat
    if fmt == "none" then return end
    if fmt == "percent" then
        if Plain(cur) and n and n > 0 then RES:SetText(w, "%.0f%%", cur / n * 100) else RES:SetText(w, "%s", cur) end
    elseif fmt == "valuemax" then
        if Plain(cur) then RES:SetText(w, "%s / %d", (cur == floor(cur)) and cur or ("%.1f"):format(cur), n or 0)
        else RES:SetText(w, "%s / %d", cur, n or 0) end
    else
        if Plain(cur) and cur ~= floor(cur) then RES:SetText(w, "%.1f", cur) else RES:SetText(w, "%s", cur) end
    end
end

local function PowerPipSource(id, ptype, token, extra)
    local n = UnitPowerMax("player", ptype)
    if not Plain(n) then n = 5 end
    if n <= 0 then return nil end
    local src = {
        id = id, mode = "pips", n = n, ptype = ptype, token = token, configure = ConfigureDefault,
        events = { UNIT_POWER_FREQUENT = true, UNIT_MAXPOWER = true },
        filter = { UNIT_POWER_FREQUENT = TokenFilter, UNIT_MAXPOWER = TokenFilter },
    }
    src.update = function(_, w, s, event)
        if event == "UNIT_MAXPOWER" then
            local m = UnitPowerMax("player", s.ptype)
            if Plain(m) and m ~= s.n then RES:QueueResolve(0) end
        end
        local cur = UnitPower("player", s.ptype)
        RES:SetPips(w, cur)
        PipText(w, cur, s.n)
    end
    if extra then for k, v in pairs(extra) do src[k] = v end end
    return src
end

-- combo points (+ charged points)
-- WoW Forever keeps combo points on the target: read with GetComboPoints, also
-- on target swaps / COMBO_TARGET_CHANGED and a light poll in combat
local FOREVER_TARGET_COMBO = GUI.isForever and type(GetComboPoints) == "function"

local function ComboValue()
    if FOREVER_TARGET_COMBO then
        local v = Num(GetComboPoints, "player", "target")
        if v == nil then v = 0 end
        return v
    end
    return UnitPower("player", P_COMBO)
end

local function ComboSource()
    local src = PowerPipSource("combo", P_COMBO, "COMBO_POINTS")
    if not src then return nil end
    src.events.UNIT_POWER_POINT_CHARGE = true
    src.events.PLAYER_TARGET_CHANGED = true
    if FOREVER_TARGET_COMBO then
        src.events.COMBO_TARGET_CHANGED = true
        src.events.UNIT_SPELLCAST_SUCCEEDED = true
        src.tick = function(_, w, s)
            s.acc = (s.acc or 0) + 1
            if s.acc % 4 == 0 then s.update(RES, w, s) end
            return RES.inCombat
        end
    end
    src.update = function(_, w, s, event)
        if event == "UNIT_MAXPOWER" then
            local m = UnitPowerMax("player", P_COMBO)
            if Plain(m) and m ~= s.n then RES:QueueResolve(0) end
        end
        local cur = ComboValue()
        RES:SetPips(w, cur)
        -- charged points: a plain list of pip indices
        local list = GetUnitChargedPowerPoints and Num(GetUnitChargedPowerPoints, "player")
        local sig = ""
        if type(list) == "table" then
            for _, i in ipairs(list) do if Plain(i) then sig = sig .. i .. "," end end
        end
        if sig ~= w.chargedSig then
            local prev = w.chargedSig
            w.chargedSig = sig
            -- back to the configured colors first, then paint the charged points
            if prev and prev ~= "" then
                RES:ConfigurePips(w)
                RememberColors(w)
            end
            local db = RES:BarDB(w.key)
            local cc = db.chargedColor
            local charged = {}
            for i in sig:gmatch("(%d+),") do charged[tonumber(i)] = true end
            for i = 1, w.n do
                local p = w.pips[i]
                if p and charged[i] then
                    p.sb:SetStatusBarColor(cc[1], cc[2], cc[3], w.pipA or 1)
                    if p.ov[1] and p.ov[1]:IsShown() then p.ov[1]:SetStatusBarColor(cc[1], cc[2], cc[3], w.pipA or 1) end
                end
            end
        end
        PipText(w, cur, s.n)
    end
    return src
end

-- soul shards (Destruction: fractional)
local function ShardSource()
    local destro = Spec() == SPEC.DESTRUCTION
    local src = PowerPipSource("shards", P_SHARDS, "SOUL_SHARDS")
    if not src then return nil end
    src.update = function(_, w, s, event)
        if event == "UNIT_MAXPOWER" then
            local m = UnitPowerMax("player", P_SHARDS)
            if Plain(m) and m ~= s.n then RES:QueueResolve(0) end
        end
        local cur = UnitPower("player", P_SHARDS)
        if destro then
            local raw = UnitPower("player", P_SHARDS, true)
            local mod = 10
            if UnitPowerDisplayMod then mod = RES.Val(Num(UnitPowerDisplayMod, P_SHARDS), 10) end
            if Plain(raw) and Plain(mod) and mod > 0 then cur = raw / mod end
        end
        RES:SetPips(w, cur)
        MarkPartial(w, cur)
        PipText(w, cur, s.n)
        s.lastCur = cur
    end
    if destro then
        -- fragments trickle in / decay without events out of combat
        src.tick = function(_, w, s)
            s.acc = (s.acc or 0) + 1
            if s.acc % 2 == 0 then s.update(RES, w, s) end
            local c = s.lastCur
            if not (Plain(c) and c < s.n) then return false end
            if RES.inCombat then
                s.still = 0
                return true
            end
            -- out of combat: sleep once the value rests (~3 s unchanged);
            -- any value event re-arms the ticker
            if c ~= s.stillCur then
                s.stillCur, s.still = c, 0
                return true
            end
            s.still = (s.still or 0) + 1
            return s.still < 60
        end
    end
    return src
end

-- essence: partial fill simulated from the regen rate
local function EssenceSource()
    local src = PowerPipSource("essence", P_ESSENCE, "ESSENCE")
    if not src then return nil end
    src.tickLen = 5
    local function Regen(s)
        local r = GetPowerRegenForPowerType and Num(GetPowerRegenForPowerType, P_ESSENCE)
        if Plain(r) and r > 0 then s.tickLen = 1 / r end
        return s.tickLen
    end
    local function Draw(w, s, now)
        local cur = s.cur
        if not RES.Has(cur) then return true end
        if not Plain(cur) then RES:SetPips(w, cur) return false end
        local value = cur
        if s.start and cur < s.n then
            local f = (now - s.start) / max(0.1, s.len or 5)
            if f >= 1 then
                -- the event may lag: restart the next cycle from here
                s.start, s.len = now, Regen(s)
                f = 0
            end
            value = cur + min(0.999, max(0, f))
        end
        RES:SetPips(w, value)
        MarkPartial(w, value)
        return cur < s.n
    end
    src.update = function(_, w, s, event)
        if event == "UNIT_MAXPOWER" then
            local m = UnitPowerMax("player", P_ESSENCE)
            if Plain(m) and m ~= s.n then RES:QueueResolve(0) end
        end
        local cur = UnitPower("player", P_ESSENCE)
        local now = GetTime()
        if Plain(cur) then
            if cur ~= s.cur then
                if cur < s.n then s.start, s.len = now, Regen(s) else s.start = nil end
            elseif cur < s.n and not s.start then
                s.start, s.len = now, Regen(s)
            end
        end
        s.cur = cur
        Draw(w, s, now)
        PipText(w, cur, s.n)
    end
    src.tick = function(_, w, s, now) return Draw(w, s, now) end
    return src
end

-- runes: ready first, then by time left; per-rune recharge fill + timer text
local function RuneColor()
    local spec = Spec()
    local key = (spec == SPEC.BLOOD and "RUNE_BLOOD") or (spec == SPEC.FROST_DK and "RUNE_FROST")
        or (spec == SPEC.UNHOLY and "RUNE_UNHOLY") or "RUNES"
    local r, g, b
    if GUI.Colors then r, g, b = GUI.Colors:Get("resource", key) end
    if r then return r, g, b end
    return RES:PowerColor("RUNES")
end

local runeOrder, runeRemain = { 1, 2, 3, 4, 5, 6 }, {}
local function RuneSource()
    local src = { id = "runes", mode = "runes", n = 6, token = "RUNES", colorFn = RuneColor,
                  events = { RUNE_POWER_UPDATE = true, UNIT_POWER_FREQUENT = true } }
    src.configure = function(_, w)
        for i = 1, w.n do
            local p = RES:Pip(w, i)
            RES.OrientBar(p.sb, w.vertical)
            RES:PipRange(p, 0, 1)
            if p.ov[1] then p.ov[1]:Hide() end
            if p.ov[2] then p.ov[2]:Hide() end
        end
        RememberColors(w)
        w.runeColorSig = nil
    end
    local function Draw(w, now)
        local db = RES:BarDB(w.key)
        local anyCooling, secret = false, false
        for i = 1, 6 do
            local start, duration, ready = GetRuneCooldown(i)
            if issecretvalue(start) or issecretvalue(duration) or issecretvalue(ready) then
                secret = true
                break
            end
            if ready or not start or not duration or duration <= 0 then
                runeRemain[i] = 0
            else
                runeRemain[i] = max(0.001, start + duration - now)
                anyCooling = true
            end
            runeOrder[i] = i
        end
        if secret then
            -- fall back to a plain count of ready runes
            local cur = UnitPower("player", P_RUNES)
            for i = 1, 6 do
                local p = w.pips[i]
                if p then
                    RES:PipRange(p, i - 1, i)
                    p.sb:SetValue(cur)
                    p.text:Hide()
                end
            end
            return false
        end
        if db.runeSort then
            -- insertion sort by time left (ready = 0 first)
            for i = 2, 6 do
                local v = runeOrder[i]
                local j = i - 1
                while j >= 1 and runeRemain[runeOrder[j]] > runeRemain[v] do
                    runeOrder[j + 1] = runeOrder[j]
                    j = j - 1
                end
                runeOrder[j + 1] = v
            end
        end
        local r, g, b, a = w.pipR, w.pipG, w.pipB, w.pipA
        local rc = db.runeRechargeColor
        for slot = 1, 6 do
            local p = w.pips[slot]
            if p then
                local id = runeOrder[slot]
                RES:PipRange(p, 0, 1)
                local rem = runeRemain[id]
                if rem <= 0 then
                    p.sb:SetValue(1)
                    p.sb:SetStatusBarColor(r, g, b, a)
                    p.text:Hide()
                else
                    local start, duration = GetRuneCooldown(id)
                    p.sb:SetValue(min(1, max(0, (now - start) / duration)))
                    if db.runeRechargeMode == "custom" then
                        p.sb:SetStatusBarColor(rc[1], rc[2], rc[3], a)
                    else
                        p.sb:SetStatusBarColor(r * 0.45, g * 0.45, b * 0.45, a)
                    end
                    if db.runeTimers then
                        p.text:SetFormattedText("%d", ceil(rem))
                        p.text:Show()
                    else
                        p.text:Hide()
                    end
                end
            end
        end
        return anyCooling
    end
    src.update = function(_, w)
        Draw(w, GetTime())
        local db = RES:BarDB(w.key)
        if db.textFormat ~= "none" and not db.runeTimers then
            PipText(w, UnitPower("player", P_RUNES), 6)
        else
            RES:SetText(w, nil)
        end
    end
    src.tick = function(_, w, _, now) return Draw(w, now) end
    return src
end

-- aura stacks as pips (Maelstrom Weapon, Tip of the Spear, Icicles)
local function AuraPipSource(id, auraID, maxFallback, token, overflowAt)
    local n = MaxStacks(auraID, maxFallback)
    local src = { id = id, mode = "pips", n = n, token = token, configure = ConfigureDefault,
                  events = { UNIT_AURA = true } }
    local db = RES:BarDB("classres")
    if overflowAt and n > overflowAt and db.mwFive then
        src.overflow = overflowAt
        src.n = overflowAt
        src.realMax = n
    end
    src.update = function(_, w, s)
        local cur = RES.Field(Aura(auraID), "applications", 0)
        -- 12.2: untagged secret stacks fill no pip (RES.Fill122); the text keeps them
        if GUI.is122 then RES:SetPips(w, RES.Fill122(cur)) else RES:SetPips(w, cur) end
        PipText(w, cur, s.realMax or s.n)
    end
    return src
end

-- Vengeance soul fragments: Spirit Bomb's cast count (secret in combat)
local function VengeanceSource()
    local src = { id = "vengeance", mode = "pips", n = 6, token = "SOUL_FRAGMENTS", configure = ConfigureDefault,
                  events = { UNIT_AURA = true, SPELL_UPDATE_COOLDOWN = true, UNIT_SPELLCAST_SUCCEEDED = true } }
    src.update = function(_, w, s)
        local cur
        if C_Spell and C_Spell.GetSpellCastCount then cur = Num(C_Spell.GetSpellCastCount, SPELL_SPIRIT_BOMB) end
        cur = RES.Val(cur, 0)
        -- 12.2: the cast count has no Quantity tag: empty pips while secret,
        -- the text keeps the count (RES.Fill122). 71601: still no Scalar.
        if GUI.is122 then RES:SetPips(w, RES.Fill122(cur)) else RES:SetPips(w, cur) end
        PipText(w, cur, s.n)
    end
    -- fragments spawn without a reliable event: poll in combat
    src.tick = function(_, w, s)
        s.acc = (s.acc or 0) + 1
        if s.acc % 2 == 0 then s.update(RES, w, s) end
        return RES.inCombat
    end
    return src
end

-- Devourer soul fragments: bar
local function DevourerSource()
    local src = { id = "devourer", mode = "bar", token = "SOUL_FRAGMENTS", events = { UNIT_AURA = true } }
    src.colorFn = function()
        local c = GUI.oUF and GUI.oUF.colors and GUI.oUF.colors.power and GUI.oUF.colors.power.SOUL_FRAGMENTS
        local meta = Aura(AURA_VOID_META) ~= nil
        if type(c) == "table" then
            local e = c[meta and 2 or 1]
            if e and e.GetRGB then return e:GetRGB() end
        end
        return RES:PowerColor("SOUL_FRAGMENTS")
    end
    src.update = function(_, w)
        local meta = Aura(AURA_VOID_META) ~= nil
        local a, mx
        if meta then
            a = Aura(AURA_SILENCE_WHISPERS)
            mx = 40
            if GetCollapsingStarCost then mx = RES.Val(Num(GetCollapsingStarCost), 40) end
        else
            a = Aura(AURA_DARK_HEART)
            mx = MaxStacks(AURA_DARK_HEART, 50)
        end
        if not Plain(mx) or mx <= 0 then mx = 50 end
        local cur = RES.Field(a, "applications", 0)
        if w.meta ~= meta then
            w.meta = meta
            RES:FillColor(w, RES:BaseColor(w.key))
        end
        -- 12.2: untagged secret stacks leave the bar empty (RES.Fill122); the text keeps them
        if GUI.is122 then RES:SetBar(w, RES.Fill122(cur), mx) else RES:SetBar(w, cur, mx) end
        local card = RES:Card(w.key)
        if card.enabled and Plain(cur) then
            local r, g, b = RES:BaseColor(w.key)
            if RES:Hit(card, cur / mx * 100) then r, g, b = card.color[1], card.color[2], card.color[3] end
            RES:FillColor(w, r, g, b)
        end
        local fmt = RES:BarDB(w.key).textFormat
        if fmt == "valuemax" then RES:SetText(w, "%s / %d", cur, mx)
        elseif fmt == "percent" and Plain(cur) then RES:SetText(w, "%.0f%%", cur / mx * 100)
        elseif fmt ~= "none" then RES:SetText(w, "%s", cur) end
    end
    return src
end

-- Brewmaster stagger: bar vs max health, color by level (last plain % cached)
local function StaggerSource()
    local src = { id = "stagger", mode = "bar", token = "STAGGER",
                  events = { UNIT_AURA = true, UNIT_HEALTH = true, UNIT_MAXHEALTH = true } }
    src.colorFn = function()
        local c = RES:BarDB("classres").staggerColors[1]
        return c[1], c[2], c[3]
    end
    src.update = function(_, w)
        local db = RES:BarDB(w.key)
        local cur
        if UnitStagger then cur = Num(UnitStagger, "player") end
        cur = RES.Val(cur, 0)
        local mx = UnitHealthMax("player")
        local cap = db.staggerCap or 100
        local barMax = mx
        if Plain(mx) and cap ~= 100 then barMax = mx * cap / 100 end
        RES:SetBar(w, cur, barMax)
        if Plain(cur) and Plain(mx) and mx > 0 then w.staggerPct = cur / mx * 100 end
        local pct = w.staggerPct or 0
        local r, g, b
        if db.colorMode == "power" then
            local cols = db.staggerColors
            local c = (pct >= 60 and cols[3]) or (pct >= 30 and cols[2]) or cols[1]
            r, g, b = c[1], c[2], c[3]
        else
            r, g, b = RES:BaseColor(w.key)
        end
        local card = RES:Card(w.key)
        if RES:Hit(card, pct) then r, g, b = card.color[1], card.color[2], card.color[3] end
        RES:FillColor(w, r, g, b)
        local fmt = db.textFormat
        if fmt == "percent" then RES:SetText(w, "%.0f%%", pct)
        elseif fmt == "value" then RES:SetText(w, "%s", RES.Abbr(cur))
        elseif fmt == "valuemax" then RES:SetText(w, "%s / %s", RES.Abbr(cur), RES.Abbr(mx)) end
    end
    src.tick = function(_, w, s)
        s.acc = (s.acc or 0) + 1
        if s.acc % 2 == 0 then s.update(RES, w, s) end
        return RES.inCombat
    end
    return src
end

RES.ConfigureDefault = ConfigureDefault
RES.PipText = PipText
RES.PowerBarSource = PowerBarSource
RES.MaxStacks = MaxStacks

-------------------------------------------------------------------------------
-- Class resource resolver
-------------------------------------------------------------------------------
RES.resolvers.classres = function()
    local class, spec = RES.class, Spec()
    if GUI.isForever then
        -- WoW Forever: combo points are the only class resource (Rogue, Druid in Cat Form)
        if class == "ROGUE" then return ComboSource() end
        if class == "DRUID" and DisplayPower() == P_ENERGY then return ComboSource() end
        return nil
    end
    local h = HybridActive()
    if h then return PowerBarSource("hybrid" .. h.ptype, h.ptype, h.token) end
    if class == "ROGUE" then return ComboSource() end
    if class == "DRUID" then
        local ptype = DisplayPower()
        if ptype == P_ENERGY then return ComboSource() end
        return nil
    end
    if class == "PALADIN" then return PowerPipSource("holy", P_HOLY, "HOLY_POWER") end
    if class == "MONK" then
        if spec == SPEC.WINDWALKER then return PowerPipSource("chi", P_CHI, "CHI") end
        if spec == SPEC.BREWMASTER then return StaggerSource() end
        return nil
    end
    if class == "WARLOCK" then return ShardSource() end
    if class == "MAGE" then
        if spec == SPEC.ARCANE then return PowerPipSource("arcane", P_ARCANE, "ARCANE_CHARGES") end
        if spec == SPEC.FROST_MAGE then return AuraPipSource("icicles", AURA_ICICLES, 5, "ICICLES") end
        return nil
    end
    if class == "DEATHKNIGHT" then return RuneSource() end
    if class == "EVOKER" then return EssenceSource() end
    if class == "SHAMAN" then
        if spec == SPEC.ENHANCEMENT and (RES:Known(TALENT_MAELSTROM_WEAPON) or RES:Known(AURA_MAELSTROM_WEAPON)) then
            return AuraPipSource("mw", AURA_MAELSTROM_WEAPON, 10, "MAELSTROM_WEAPON", 5)
        end
        return nil
    end
    if class == "DEMONHUNTER" then
        if spec == SPEC.VENGEANCE then return VengeanceSource() end
        if spec == SPEC.DEVOURER then return DevourerSource() end
        return nil
    end
    if class == "HUNTER" then
        if spec == SPEC.SURVIVAL and (RES:Known(TALENT_TIP_OF_THE_SPEAR) or RES:Known(AURA_TIP_OF_THE_SPEAR)) then
            return AuraPipSource("tip", AURA_TIP_OF_THE_SPEAR, 3, "TIP_OF_THE_SPEAR")
        end
        return nil
    end
    return nil
end

-------------------------------------------------------------------------------
-- Edit Mode previews (bars that have nothing to show right now)
-------------------------------------------------------------------------------
local function PreviewBar(id, value, text, token)
    return { id = "preview_" .. id, mode = "bar", token = token,
             update = function(_, w)
                 RES:SetBar(w, value, 1)
                 RES:SetText(w, "%s", text)
             end }
end

RES.previews.classres = { id = "preview_classres", mode = "pips", n = 5, token = "COMBO_POINTS",
                          configure = ConfigureDefault,
                          update = function(_, w)
                              RES:SetPips(w, 3)
                              PipText(w, 3, 5)
                          end }
RES.previews.power   = PreviewBar("power", 0.7, "70%", "MANA")
RES.previews.health  = PreviewBar("health", 0.85, "85%", "HEALTH")
RES.previews.extra   = PreviewBar("extra", 0.5, "Class Extra", "IRONFUR")
RES.previews.altmana = PreviewBar("altmana", 0.6, "60%", "MANA")
RES.previews.health.colorFn = HealthColor

CDM.broken = nil
