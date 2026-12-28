-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: Resources (core)
--
-- Own resource bars next to the cooldown icons: class resource, power,
-- health, a spec tracker ("class extra") and an alternate mana bar, plus a
-- GCD bar and a totem bar (own files). Everything lives in the Cooldown
-- Manager profile section under `resources`.
--
-- Files:
--   Resources.lua         defaults, DB, widgets (bar / pips), layout (bar
--                         stack + own positions), visibility, events, ticker
--   ResourceTypes.lua     what each bar shows for the current class / spec
--                         (power, health, class resources, alternate mana)
--   ResourceExtras.lua    spec trackers (Ironfur, Ignore Pain, Ebon Might,
--                         Whirlwind, Sweeping Strikes, Fire Blast)
--   ResourceGCD.lua       global cooldown bar
--   ResourceTotems.lua    totem bar
--   ResourceSwing.lua     swing timer (main hand / off hand / ranged)
--   ResourceOptions.lua   "Resources" tab (sub-tabs) + Edit Mode tabs
--
-- Layout: bars marked "in the stack" share one mover (one width, fixed
-- order, absent bars collapse); a bar with "Own position" gets its own mover.
--
-- Secret values: numbers from UnitPower / UnitHealth / aura data go straight
-- into StatusBar:SetValue / SetMinMaxValues and FontString:SetFormattedText.
-- Lua only compares values after issecretvalue said they are plain. Colors
-- for secret values come from color curves evaluated by the game.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local U = GUI.Utils
local T = GUI.Theme
local issecretvalue = issecretvalue or function() return false end
local type, pairs, ipairs, next, pcall = type, pairs, ipairs, next, pcall
local floor, max, min, tonumber = math.floor, math.max, math.min, tonumber

local RES = { widgets = {}, src = {}, sig = {} }
CDM.RES = RES

local BAR_KEYS = { "classres", "power", "health", "extra", "altmana" }
local BAR_LABEL = { classres = "Class Resource", power = "Power", health = "Health",
                    extra = "Class Extra", altmana = "Alternate Mana" }
RES.BAR_KEYS, RES.BAR_LABEL = BAR_KEYS, BAR_LABEL
RES.STACK_MOVER = "RES_Stack"

function RES:MoverKey(key) return "RES_" .. key end
local function Plain(v) return v ~= nil and not issecretvalue(v) end
RES.Plain = Plain

-- secret-safe "value or default" / "is set" (no tests on secret values)
function RES.Val(v, default)
    if issecretvalue(v) then return v end
    if v == nil then return default end
    return v
end
function RES.Has(v)
    return issecretvalue(v) or v ~= nil
end
-- field of a plain table (aura data etc.), secret-safe
function RES.Field(t, k, default)
    if type(t) ~= "table" then return default end
    return RES.Val(t[k], default)
end

-- 12.2: aura stacks (AuraData.applications), spell charges and cast counts
-- carry no Quantity tag, so StatusBar:SetValue / SetMinMaxValues refuse them
-- while secret (power / health values are tagged and pass). Fill value for
-- such a count: the count when plain, else `fallback` (default 0: empty pips /
-- bar; the text still shows the count). Only called behind GUI.is122.
-- 71601: applications and C_Spell.GetSpellCastCount still carry no Scalar
-- (confirmed in game by EllesmereUI); currentCharges is Scalar now - its
-- callers can be simplified after an in-game test.
function RES.Fill122(v, fallback)
    if issecretvalue(v) then return fallback or 0 end
    return v
end

-------------------------------------------------------------------------------
-- Defaults (merged into the Cooldown Manager defaults, profile key `resources`)
-------------------------------------------------------------------------------
local function Text(size, point, x, y)
    return { show = true, size = size, point = point, x = x, y = y, color = { 1, 1, 1 }, font = "", outline = "global" }
end

-- threshold color + marks, one card per specialization ([0] = every spec)
local function Card(value)
    return { enabled = false, value = value, color = { 1, 0.3, 0.3 }, below = false, partial = false,
             marks = "", marksMode = "percent", marksColor = { 1, 1, 1, 0.6 }, marksWidth = 1 }
end

local function Bar(o)
    local t = {
        enabled       = true,
        ownPosition   = false,              -- false = part of the bar stack
        width         = 240,                -- own position only (stacked bars use the stack width)
        height        = 12,
        orientation   = "HORIZONTAL",       -- own position only: HORIZONTAL | VERTICAL
        texture       = "",                 -- "" = theme statusbar
        colorMode     = "power",            -- power | class | accent | custom | dark
        color         = { 0.3, 0.6, 1 },
        fillAlpha     = 1,
        bgMode        = "theme",            -- theme | custom
        bgColor       = { 0.06, 0.06, 0.07, 0.85 },
        border        = { size = 1, colorMode = "theme", color = { 0, 0, 0 } },
        smooth        = true,
        visibility    = "always",           -- always | combat | nocombat | hidden
        alpha         = 1,
        fadeOOC       = false,
        oocAlpha      = 0.4,
        hideMounted   = false,
        hideVehicle   = true,
        hidePetBattle = true,
        hideNoTarget  = false,
        hideIdle      = false,              -- power / health: hide while resting (full or empty)
        text          = Text(11, "CENTER", 0, 0),
        textFormat    = "none",
        cards         = { [0] = Card(30) },
    }
    for k, v in pairs(o or {}) do t[k] = v end
    return t
end

local DEFAULTS = {
    layout = {
        width       = 240,
        spacing     = 2,
        orientation = "HORIZONTAL",         -- HORIZONTAL (bars on top of each other) | VERTICAL (side by side)
        grow        = "DOWN",               -- horizontal: DOWN | UP ; vertical: RIGHT | LEFT
        order       = { "classres", "power", "health", "extra", "altmana" },
        strata      = "MEDIUM",
        expandPower = true,                 -- power bar takes the class resource's room when there is none
        hidePowerWithResource = false,      -- hide the power bar while a class resource is shown
    },
    bars = {
        classres = Bar({
            height = 10, textFormat = "none", cards = { [0] = Card(3) },
            spacing = 2, chargedColor = { 0.44, 0.77, 1 }, darkenPartial = true,
            runeTimers = true, runeSort = true, runeRechargeColor = { 0.5, 0.5, 0.5 }, runeRechargeMode = "dim",
            mwFive = true, overflowColor = { 1, 0.6, 0.2 },
            staggerColors = { { 0.33, 0.85, 0.33 }, { 1, 0.85, 0.2 }, { 1, 0.25, 0.25 } },
            staggerCap = 100,
            hybridAsResource = false,
        }),
        power   = Bar({ height = 14, textFormat = "smart" }),
        health  = Bar({
            enabled = false, height = 14, colorMode = "class", textFormat = "percent",
            absorb     = { show = true,  color = { 0.3, 0.75, 1 },   alpha = 0.55 },
            healAbsorb = { show = true,  color = { 0.85, 0.15, 0.2 }, alpha = 0.6 },
            incoming   = { show = false, color = { 0.3, 0.9, 0.35 }, alpha = 0.45 },
            maxLoss    = { show = true,  color = { 0.35, 0.25, 0.4 }, alpha = 0.9 },
        }),
        extra   = Bar({
            height = 8, textFormat = "value",
            trackers = { ironfur = true, ignorePain = true, ebonMight = true, whirlwind = true,
                         sweeping = false, fireBlast = true },
            movingMarks = true, rechargeTimer = true,
        }),
        altmana = Bar({ height = 4, textFormat = "none", border = { size = 1, colorMode = "theme", color = { 0, 0, 0 } } }),
    },
    gcd = {
        enabled     = false,
        width       = 240,
        height      = 4,
        orientation = "HORIZONTAL",         -- HORIZONTAL | VERTICAL
        reverse     = false,                -- fill from the right / top
        deplete     = false,                -- empties instead of filling up
        texture     = "",
        colorMode   = "class",              -- class | accent | custom
        color       = { 1, 0.82, 0.2 },
        bgMode      = "theme",
        bgColor     = { 0.06, 0.06, 0.07, 0.7 },
        border      = { size = 1, colorMode = "theme", color = { 0, 0, 0 } },
        spark       = true,
        sparkColor  = { 1, 1, 1, 0.9 },
        alwaysShow  = false,
        idleFull    = false,
        instanceOnly = false,
        instantOnly = false,
        strata      = "MEDIUM",
        alpha       = 1,
    },
    totems = {
        enabled      = false,
        classes      = {},                  -- [CLASS] = false disables the bar for that class
        iconSize     = 30,
        spacing      = 2,
        orientation  = "HORIZONTAL",
        grow         = "START",             -- START | CENTER | END
        zoom         = 0.08,
        border       = { size = 1, colorMode = "theme", color = { 0, 0, 0 } },
        timer        = Text(12, "CENTER", 0, 0),
        swipe        = true,
        swipeAlpha   = 0.6,
        tooltip      = true,
        clickDestroy = true,
        collapse     = true,
        hideBlizzard = false,
        strata       = "MEDIUM",
        alpha        = 1,
    },
    swing = {
        enabled       = false,
        mainHand      = true,
        offHand       = true,
        ranged        = true,
        width         = 240,
        height        = 10,
        offHeight     = 6,
        spacing       = 2,
        reverse       = false,
        deplete       = false,
        texture       = "",
        colorMode     = "class",            -- class | accent | custom
        color         = { 1, 0.82, 0.2 },
        offColorMode  = "accent",
        offColor      = { 0.6, 0.6, 0.6 },
        bgMode        = "theme",
        bgColor       = { 0.06, 0.06, 0.07, 0.7 },
        border        = { size = 1, colorMode = "theme", color = { 0, 0, 0 } },
        spark         = true,
        sparkColor    = { 1, 1, 1, 0.9 },
        timer         = Text(10, "RIGHT", -3, 0),
        alwaysShow    = false,
        showAttacking = true,               -- melee bars while auto attack is on
        checkRange    = true,
        rangeAlpha    = 0.35,
        hideBlizzard  = true,
        instanceOnly  = false,
        strata        = "MEDIUM",
        alpha         = 1,
    },
}
RES.DEFAULTS = DEFAULTS

-- the Cooldown Manager defaults table is registered by reference: extend it
-- before the saved variables are merged (ADDON_LOADED)
if CDM.info and type(CDM.info.defaults) == "table" then CDM.info.defaults.resources = DEFAULTS end
do
    local pd = GUI.defaults and GUI.defaults.profile and GUI.defaults.profile[CDM.key]
    if type(pd) == "table" then pd.resources = DEFAULTS end
end

-------------------------------------------------------------------------------
-- DB (always resolved lazily: profile switches replace the tables)
-------------------------------------------------------------------------------
function RES:DB()
    local db = CDM.db
    if type(db) ~= "table" then return nil end
    if type(db.resources) ~= "table" then db.resources = U.DeepCopy(DEFAULTS) end
    return db.resources
end

function RES:BarDB(key)
    local d = self:DB()
    return d and d.bars[key]
end

function RES:LayoutDB() local d = self:DB() return d and d.layout end
function RES:GCDDB() local d = self:DB() return d and d.gcd end
function RES:TotemDB() local d = self:DB() return d and d.totems end
function RES:SwingDB() local d = self:DB() return d and d.swing end

local VIS = { always = true, combat = true, nocombat = true, hidden = true }
local COLOR_MODES = { power = true, class = true, accent = true, custom = true, dark = true }
local STRATA = { BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true, DIALOG = true }

function RES:Validate()
    local d = self:DB()
    if not d then return end
    U.MergeDefaults(d, DEFAULTS)
    for _, k in ipairs(BAR_KEYS) do
        local b = d.bars[k]
        if not VIS[b.visibility] then b.visibility = "always" end
        if b.orientation ~= "VERTICAL" then b.orientation = "HORIZONTAL" end
        if not COLOR_MODES[b.colorMode] then b.colorMode = "power" end
        b.height = U.Clamp(tonumber(b.height) or 12, 1, 100)
        b.width = U.Clamp(tonumber(b.width) or 240, 10, 1200)
        if type(b.cards) ~= "table" then b.cards = {} end
        local base = DEFAULTS.bars[k].cards[0]
        for id, c in pairs(b.cards) do
            if type(c) == "table" then U.MergeDefaults(c, base) else b.cards[id] = nil end
        end
        if not b.cards[0] then b.cards[0] = U.DeepCopy(base) end
    end
    local lay = d.layout
    if lay.orientation ~= "VERTICAL" then lay.orientation = "HORIZONTAL" end
    if lay.orientation == "VERTICAL" then
        if lay.grow ~= "LEFT" then lay.grow = "RIGHT" end
    elseif lay.grow ~= "UP" then
        lay.grow = "DOWN"
    end
    if not STRATA[lay.strata] then lay.strata = "MEDIUM" end
    local seen, out = {}, {}
    for _, k in ipairs(type(lay.order) == "table" and lay.order or {}) do
        if d.bars[k] and not seen[k] then seen[k] = true; out[#out + 1] = k end
    end
    for _, k in ipairs(BAR_KEYS) do
        if not seen[k] then out[#out + 1] = k end
    end
    lay.order = out
    if not STRATA[d.gcd.strata] then d.gcd.strata = "MEDIUM" end
    if not STRATA[d.totems.strata] then d.totems.strata = "MEDIUM" end
    if not STRATA[d.swing.strata] then d.swing.strata = "MEDIUM" end
    if type(d.totems.classes) ~= "table" then d.totems.classes = {} end
end

-- threshold / marks card of the current specialization
function RES:Card(key)
    local b = self:BarDB(key)
    if not b then return Card(30) end
    local spec = self.specID
    return (spec and b.cards[spec]) or b.cards[0]
end

function RES:HasSpecCard(key)
    local b = self:BarDB(key)
    return b and self.specID and b.cards[self.specID] ~= nil or false
end

function RES:SetSpecCard(key, on)
    local b = self:BarDB(key)
    if not b or not self.specID then return end
    if on then
        if not b.cards[self.specID] then b.cards[self.specID] = U.DeepCopy(b.cards[0]) end
    else
        b.cards[self.specID] = nil
    end
end

-------------------------------------------------------------------------------
-- Player state
-------------------------------------------------------------------------------
RES.inCombat = false
local _, PLAYER_CLASS = UnitClass("player")
RES.class = PLAYER_CLASS

function RES:SpecID()
    local id = CDM.LiveSpecID and CDM:LiveSpecID() or nil
    if id then self.specID = id end
    return self.specID
end

function RES:Known(spellID)
    if not spellID then return false end
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, v = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and Plain(v) and v then return true end
    end
    if IsPlayerSpell then
        local ok, v = pcall(IsPlayerSpell, spellID)
        if ok and Plain(v) and v then return true end
    end
    return false
end

-------------------------------------------------------------------------------
-- Colors (shared colors from Global Settings > Colors are the defaults)
-------------------------------------------------------------------------------
local oUF = GUI.oUF
local FALLBACK_COLORS = {
    STAGGER          = { 0.33, 0.85, 0.33 },
    SOUL_FRAGMENTS   = { 0.62, 0.33, 0.95 },
    MAELSTROM_WEAPON = { 0.0, 0.6, 1.0 },
    TIP_OF_THE_SPEAR = { 0.42, 0.74, 0.16 },
    ICICLES          = { 0.45, 0.85, 0.96 },
    FIRE_BLAST       = { 1.0, 0.45, 0.1 },
    IRONFUR          = { 0.85, 0.6, 0.3 },
    IGNORE_PAIN      = { 0.95, 0.75, 0.25 },
    EBON_MIGHT       = { 0.85, 0.62, 0.25 },
    WHIRLWIND        = { 0.8, 0.5, 0.3 },
    SWEEPING_STRIKES = { 0.75, 0.55, 0.35 },
}

function RES:PowerColor(token)
    if not token then return 1, 1, 1 end
    local C = GUI.Colors
    if C then
        local r, g, b = C:Get("power", token)
        if r then return r, g, b end
        r, g, b = C:Get("resource", token)
        if r then return r, g, b end
    end
    local c = oUF and oUF.colors and oUF.colors.power and oUF.colors.power[token]
    if type(c) == "table" then
        if c.GetRGB then return c:GetRGB() end
        if c[1] and type(c[1]) == "table" and c[1].GetRGB then return c[1]:GetRGB() end
    end
    local f = FALLBACK_COLORS[token]
    if f then return f[1], f[2], f[3] end
    local pb = PowerBarColor and PowerBarColor[token]
    if type(pb) == "table" and pb.r then return pb.r, pb.g, pb.b end
    return 0.8, 0.8, 0.8
end

function RES:ClassColor()
    return U.ClassColor(PLAYER_CLASS)
end

local DARK = { 0.24, 0.24, 0.26 }

-- base fill color of a bar for the current source
function RES:BaseColor(key)
    local db = self:BarDB(key)
    local desc = self.src[key]
    local mode = db and db.colorMode or "power"
    if mode == "class" then return self:ClassColor() end
    if mode == "accent" then return T:Accent() end
    if mode == "custom" then return db.color[1], db.color[2], db.color[3] end
    if mode == "dark" then return DARK[1], DARK[2], DARK[3] end
    if desc and desc.colorFn then return desc.colorFn() end
    return self:PowerColor(desc and desc.token)
end

function RES:BorderColor(cfg)
    return CDM:ResolveColor(cfg.colorMode, cfg.color)
end

function RES:BackgroundColor(db)
    if db.colorMode == "dark" then return 0.03, 0.03, 0.035, 1 end
    local c = db.bgColor or { 0, 0, 0, 0.5 }
    if db.bgMode == "custom" then return c[1], c[2], c[3], c[4] or 1 end
    local r, g, b = T:Color("bg")
    return r, g, b, c[4] or 0.85
end

function RES:TextureFile(name)
    if name and name ~= "" then return GUI.Media:Statusbar(name) end
    return T:Statusbar()
end

function RES:Interp(db)
    local I = Enum and Enum.StatusBarInterpolation
    if not I then return nil end
    if db and db.smooth then return I.ExponentialEaseOut end
    return I.Immediate
end

-------------------------------------------------------------------------------
-- Curves (game-side evaluation of secret values)
-------------------------------------------------------------------------------
local curveCache = {}
local EPS = 0.0005

-- color curve over 0..1: threshold color "from" t (or "up to" t when below)
function RES:ThresholdCurve(t, below, br, bg, bb, tr, tg, tb)
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return nil end
    t = U.Clamp(t, 0, 1)
    local sig = ("c%.4f%s%.3f%.3f%.3f%.3f%.3f%.3f"):format(t, below and "b" or "f", br, bg, bb, tr, tg, tb)
    local c = curveCache[sig]
    if c then return c end
    local ok, curve = pcall(C_CurveUtil.CreateColorCurve)
    if not ok or not curve then return nil end
    local base, thr = CreateColor(br, bg, bb, 1), CreateColor(tr, tg, tb, 1)
    local lo, hi = thr, base
    if not below then lo, hi = base, thr end
    local a = below and t or max(0, t - EPS)
    local b = below and min(1, t + EPS) or t
    pcall(function()
        curve:AddPoint(0, lo)
        curve:AddPoint(a, lo)
        curve:AddPoint(b, hi)
        curve:AddPoint(1, hi)
    end)
    curveCache[sig] = curve
    return curve
end

-- alpha curve: 1 while not resting, 0 at rest (full for mana/energy/health, empty for rage...)
function RES:IdleCurve(restsFull)
    local sig = restsFull and "idleF" or "idleE"
    if curveCache[sig] then return curveCache[sig] end
    if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
    local ok, curve = pcall(C_CurveUtil.CreateCurve)
    if not ok or not curve then return nil end
    pcall(function()
        if restsFull then
            curve:AddPoint(0, 1)
            curve:AddPoint(1 - EPS, 1)
            curve:AddPoint(1, 0)
        else
            curve:AddPoint(0, 0)
            curve:AddPoint(EPS, 1)
            curve:AddPoint(1, 1)
        end
    end)
    curveCache[sig] = curve
    return curve
end

-- 12.2: SetAlpha takes a secret only with the Color capability, and a percent
-- carries Scalar alone. The IdleCurve points in a color curve (alpha channel)
-- answer a color whose alpha SetAlpha takes. pct: 0..1, plain or secret.
-- Returns the alpha or nil. Only called behind GUI.is122.
function RES:IdleAlpha122(pct, restsFull)
    local sig = restsFull and "idleCF" or "idleCE"
    local curve = curveCache[sig]
    if not curve then
        if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return nil end
        local ok, c = pcall(C_CurveUtil.CreateColorCurve)
        if not ok or not c then return nil end
        pcall(function()
            local on, off = CreateColor(1, 1, 1, 1), CreateColor(1, 1, 1, 0)
            if restsFull then
                c:AddPoint(0, on)
                c:AddPoint(1 - EPS, on)
                c:AddPoint(1, off)
            else
                c:AddPoint(0, off)
                c:AddPoint(EPS, on)
                c:AddPoint(1, on)
            end
        end)
        curveCache[sig] = c
        curve = c
    end
    local ok, col = pcall(curve.Evaluate, curve, pct)
    if ok and col then return col.a end
    return nil
end

-- plain threshold test (Lua side, plain values only)
function RES:Hit(card, v)
    if not card or not card.enabled or not Plain(v) then return false end
    if card.below then return v <= card.value end
    return v >= card.value
end

-------------------------------------------------------------------------------
-- Widgets
-------------------------------------------------------------------------------
local function NewStatusBar(parent)
    local sb = CreateFrame("StatusBar", nil, parent)
    sb:SetStatusBarTexture(T:Statusbar())
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(0)
    return sb
end
RES.NewStatusBar = NewStatusBar

local function CreateWidget(key)
    local w = { key = key, pips = {}, marks = {}, n = 0 }
    local root = CreateFrame("Frame", nil, UIParent)
    root:SetSize(100, 10)
    root:EnableMouse(false)
    root:Hide()
    local fader = CreateFrame("Frame", nil, root)
    fader:SetAllPoints(root)
    local box = CreateFrame("Frame", nil, fader)
    box:SetAllPoints(root)
    GUI:CreateBackdrop(box)
    local sb = NewStatusBar(box)
    local pipBox = CreateFrame("Frame", nil, fader)
    pipBox:SetAllPoints(root)
    local over = CreateFrame("Frame", nil, fader)
    over:SetAllPoints(root)
    over:SetFrameLevel(root:GetFrameLevel() + 14)
    local text = over:CreateFontString(nil, "OVERLAY")
    text:SetFontObject(GameFontHighlightSmall)   -- a font must exist before any SetText
    text:SetWordWrap(false)
    w.root, w.fader, w.box, w.sb, w.pipBox, w.over, w.text = root, fader, box, sb, pipBox, over, text
    return w
end

function RES:Widget(key)
    local w = self.widgets[key]
    if not w then
        w = CreateWidget(key)
        self.widgets[key] = w
    end
    return w
end

function RES:Pip(w, i)
    local p = w.pips[i]
    if p then return p end
    local f = CreateFrame("Frame", nil, w.pipBox)
    GUI:CreateBackdrop(f)
    local sb = NewStatusBar(f)
    p = { frame = f, sb = sb, ov = {} }
    -- per-pip text (rune timers); font set right away
    p.text = w.over:CreateFontString(nil, "OVERLAY")
    p.text:SetFontObject(GameFontHighlightSmall)
    p.text:SetPoint("CENTER", f, "CENTER")
    p.text:Hide()
    w.pips[i] = p
    local db = self:BarDB(w.key)
    if db then self:StylePip(w, p, db) end
    return p
end

function RES:PipRange(p, lo, hi)
    if p.lo ~= lo or p.hi ~= hi then
        p.lo, p.hi = lo, hi
        p.sb:SetMinMaxValues(lo, hi)
    end
end

-- overlay bar on a pip (threshold / overflow colors), level = sb + idx
function RES:PipOverlay(w, p, idx)
    local o = p.ov[idx]
    if not o then
        o = NewStatusBar(p.frame)
        o:SetAllPoints(p.sb)
        o:SetFrameLevel(p.sb:GetFrameLevel() + idx)
        if w.tex then o:SetStatusBarTexture(w.tex) end
        p.ov[idx] = o
    end
    return o
end

-- inset of fill areas inside their border (UI units)
local function BorderInset(frame, cfg)
    local size = cfg and cfg.size or 0
    if size <= 0 then return 0 end
    return GUI:Pixel(frame) * size
end
RES.BorderInset = BorderInset

local function StyleBox(frame, db, bgR, bgG, bgB, bgA)
    GUI:SetBackdropColor(frame, bgR, bgG, bgB, bgA)
    GUI:SetBorderSize(frame, db.border.size or 1)
    local r, g, b = RES:BorderColor(db.border)
    GUI:SetBorderColor(frame, r, g, b, 1)
end
RES.StyleBox = StyleBox

local function OrientBar(sb, vertical)
    sb:SetOrientation(vertical and "VERTICAL" or "HORIZONTAL")
    sb:SetRotatesTexture(vertical and true or false)
end
RES.OrientBar = OrientBar

function RES:StylePip(w, p, db)
    local tex = w.tex or self:TextureFile(db.texture)
    local bgR, bgG, bgB, bgA = self:BackgroundColor(db)
    local inset = BorderInset(w.root, db.border)
    StyleBox(p.frame, db, bgR, bgG, bgB, bgA)
    p.sb:SetStatusBarTexture(tex)
    p.sb:ClearAllPoints()
    p.sb:SetPoint("TOPLEFT", p.frame, "TOPLEFT", inset, -inset)
    p.sb:SetPoint("BOTTOMRIGHT", p.frame, "BOTTOMRIGHT", -inset, inset)
    for _, o in pairs(p.ov) do o:SetStatusBarTexture(tex) end
    CDM:ApplyFont(p.text, db.text, max(6, (db.text.size or 11) - 1))
end

-- static appearance of one bar (texture, background, border, text font)
function RES:StyleWidget(key)
    local w = self.widgets[key]
    local db = self:BarDB(key)
    if not w or not db then return end
    local tex = self:TextureFile(db.texture)
    local bgR, bgG, bgB, bgA = self:BackgroundColor(db)
    local inset = BorderInset(w.root, db.border)
    w.tex = tex

    StyleBox(w.box, db, bgR, bgG, bgB, bgA)
    w.sb:SetStatusBarTexture(tex)
    w.sb:ClearAllPoints()
    w.sb:SetPoint("TOPLEFT", w.box, "TOPLEFT", inset, -inset)
    w.sb:SetPoint("BOTTOMRIGHT", w.box, "BOTTOMRIGHT", -inset, inset)

    for _, p in ipairs(w.pips) do self:StylePip(w, p, db) end

    local cfg = db.text
    CDM:ApplyFont(w.text, cfg)
    w.text:ClearAllPoints()
    w.text:SetPoint(cfg.point or "CENTER", w.root, cfg.point or "CENTER", cfg.x or 0, cfg.y or 0)
    w.text:SetShown(db.textFormat ~= "none" and cfg.show ~= false)
    if self.PostStyle[key] then self.PostStyle[key](w, db) end
    w.styled = true
end
RES.PostStyle = {}   -- [key] = fn(w, db) (health overlays etc.)

-------------------------------------------------------------------------------
-- Values
-------------------------------------------------------------------------------
function RES:FillColor(w, r, g, b)
    local db = self:BarDB(w.key)
    local a = db and db.fillAlpha or 1
    if w.mode == "bar" then
        w.sb:SetStatusBarColor(r, g, b, a)
    else
        for i = 1, w.n do
            local p = w.pips[i]
            if p then p.sb:SetStatusBarColor(r, g, b, a) end
        end
    end
end

-- bar mode: min / max / value (all may be secret)
function RES:SetBar(w, cur, maxv)
    local sb = w.sb
    if RES.Has(maxv) then
        if issecretvalue(maxv) or maxv ~= w.lastMax then
            sb:SetMinMaxValues(0, maxv)
            w.lastMax = (not issecretvalue(maxv)) and maxv or nil
        end
    end
    if RES.Has(cur) then
        local interp
        if not w.snap then interp = self:Interp(self:BarDB(w.key)) end
        w.snap = nil
        if interp then sb:SetValue(cur, interp) else sb:SetValue(cur) end
    end
end

-- pip mode: every pip i covers (i-1 .. i) of the same value -> the game
-- fills them, secret or not; overlays reuse the same trick for colors
function RES:SetPips(w, cur)
    for i = 1, w.n do
        local p = w.pips[i]
        if p then
            p.sb:SetValue(cur)
            for _, o in pairs(p.ov) do
                if o:IsShown() then o:SetValue(cur) end
            end
        end
    end
end

-- configure pip ranges + threshold / overflow overlays for the current card
function RES:ConfigurePips(w, opts)
    local db = self:BarDB(w.key)
    local card = self:Card(w.key)
    local br, bg, bb = self:BaseColor(w.key)
    local tr, tg, tb = card.color[1], card.color[2], card.color[3]
    local a = db.fillAlpha or 1
    local th = card.enabled and (tonumber(card.value) or 0) or nil
    local overflow = opts and opts.overflow
    for i = 1, w.n do
        local p = self:Pip(w, i)
        self:PipRange(p, i - 1, i)
        OrientBar(p.sb, w.vertical)
        for _, o in pairs(p.ov) do OrientBar(o, w.vertical) end
        p.sb:SetStatusBarColor(br, bg, bb, a)
        local o1 = p.ov[1]
        if th and th > 0 then
            if not o1 then
                o1 = self:PipOverlay(w, p, 1)
                OrientBar(o1, w.vertical)
            end
            if card.below then
                -- "up to": pips use the threshold color, base color returns above it
                p.sb:SetStatusBarColor(tr, tg, tb, a)
                local k = max(i, floor(th) + 1)
                o1:SetMinMaxValues(k - 1, k)
                o1:SetStatusBarColor(br, bg, bb, a)
                o1:Show()
            elseif card.partial then
                if i >= th then
                    o1:SetMinMaxValues(i - 1, i)
                    o1:SetStatusBarColor(tr, tg, tb, a)
                    o1:Show()
                else
                    o1:Hide()
                end
            else
                local k = max(i, th)
                o1:SetMinMaxValues(k - 1, k)
                o1:SetStatusBarColor(tr, tg, tb, a)
                o1:Show()
            end
        elseif o1 then
            o1:Hide()
        end
        local o2 = p.ov[2]
        if overflow then
            if not o2 then
                o2 = self:PipOverlay(w, p, 2)
                OrientBar(o2, w.vertical)
            end
            local k = i + overflow.offset
            o2:SetMinMaxValues(k - 1, k)
            o2:SetStatusBarColor(overflow.r, overflow.g, overflow.b, a)
            o2:Show()
        elseif o2 then
            o2:Hide()
        end
    end
end

function RES:SetText(w, fmt, ...)
    if not w.text:IsShown() then return end
    if fmt == nil then w.text:SetText("") return end
    local ok = pcall(w.text.SetFormattedText, w.text, fmt, ...)
    if not ok then w.text:SetText("") end
end

-- abbreviated (possibly secret) number
function RES.Abbr(v)
    if not RES.Has(v) then return "" end
    if AbbreviateNumbers then
        local ok, s = pcall(AbbreviateNumbers, v)
        if ok and RES.Has(s) then return s end
    end
    return v
end

-------------------------------------------------------------------------------
-- Marks (threshold lines) on bar-mode widgets
-------------------------------------------------------------------------------
local function ParseList(s)
    local out = {}
    for v in tostring(s or ""):gmatch("[^,;%s]+") do
        local n = tonumber(v)
        if n and n > 0 then out[#out + 1] = n end
    end
    return out
end
RES.ParseList = ParseList

-- maxv: plain maximum for value marks (nil = only percent marks)
function RES:PlaceMarks(w, maxv)
    local card = self:Card(w.key)
    local list = (w.mode == "bar") and ParseList(card.marks) or {}
    local n = 0
    local px = GUI:Pixel(w.root)
    local inset = BorderInset(w.root, self:BarDB(w.key).border)
    local c = card.marksColor
    for _, v in ipairs(list) do
        local f
        if card.marksMode == "value" then
            f = (Plain(maxv) and maxv > 0) and (v / maxv) or nil
        else
            f = v / 100
        end
        if f and f > 0 and f < 1 then
            n = n + 1
            local m = w.marks[n]
            if not m then
                m = w.over:CreateTexture(nil, "OVERLAY", nil, 6)
                m:SetTexture(GUI.Media.tex.white)
                w.marks[n] = m
            end
            local width = max(1, card.marksWidth or 1) * px
            m:ClearAllPoints()
            local len = (w.len or 100) - inset * 2
            local pos = floor((inset + len * f) / px + 0.5) * px
            if w.vertical then
                m:SetPoint("BOTTOMLEFT", w.root, "BOTTOMLEFT", inset, pos)
                m:SetPoint("BOTTOMRIGHT", w.root, "BOTTOMRIGHT", -inset, pos)
                m:SetHeight(width)
            else
                m:SetPoint("TOPLEFT", w.root, "TOPLEFT", pos, -inset)
                m:SetPoint("BOTTOMLEFT", w.root, "BOTTOMLEFT", pos, inset)
                m:SetWidth(width)
            end
            m:SetVertexColor(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 0.6)
            m:Show()
        end
    end
    for i = n + 1, #w.marks do w.marks[i]:Hide() end
end

-------------------------------------------------------------------------------
-- Sources: each bar asks its resolver what to show (ResourceTypes /
-- ResourceExtras register them). A source is a table:
--   mode = "bar" | "pips" | "runes", n = pip count, token = color token,
--   colorFn, ptype (power type for curves), update(w, src), events = {},
--   tick(w, src, now) -> keep running, idle(w, src) -> alpha value or nil
-------------------------------------------------------------------------------
RES.resolvers = {}
RES.previews = {}

local function Sig(src)
    if not src then return "-" end
    return (src.id or "?") .. ":" .. (src.mode or "?") .. ":" .. tostring(src.n or 0) .. ":" .. tostring(src.token)
        .. ":" .. tostring(RES.specID)
end

function RES:Present(key)
    local db = self:BarDB(key)
    if not db or not db.enabled then return false end
    if GUI:IsUnlocked() then return true end
    if not self.src[key] then return false end
    if key == "power" and self:LayoutDB().hidePowerWithResource and self.src.classres
        and self:BarDB("classres").enabled then
        return false
    end
    return true
end

-- the source in use (live source or Edit Mode preview)
function RES:Source(key)
    local s = self.src[key]
    if s then return s end
    if GUI:IsUnlocked() then return self.previews[key] end
end

function RES:Resolve()
    if not self.isSetup then return end
    if CDM.Swapping() then self:QueueResolve(0.5) return end   -- Forever dual-spec switch
    self:SpecID()
    local changed = false
    for _, key in ipairs(BAR_KEYS) do
        local fn = self.resolvers[key]
        local db = self:BarDB(key)
        local src
        if fn and db and db.enabled then
            local ok, res = pcall(fn, self, db)
            if ok then src = res else geterrorhandler()(res) end
        end
        local s = Sig(src)
        if s ~= self.sig[key] then
            self.sig[key] = s
            changed = true
            local w = self:Widget(key)
            w.snap = true
            w.lastMax = nil
            self.src[key] = src
        elseif not src or not self.src[key] then
            self.src[key] = src
        end
        -- same signature: keep the running source (its timers / state)
    end
    self:InvalidateEventKeys()   -- the dispatch map follows the sources
    if changed then
        self:RefreshAll()
    else
        self:UpdateAll()
    end
    self:ArmTicker()
end

local resolvePending = false
function RES:QueueResolve(delay)
    if resolvePending then return end
    resolvePending = true
    C_Timer.After(delay or 0.1, function()
        resolvePending = false
        RES:Resolve()
    end)
end

-------------------------------------------------------------------------------
-- Geometry / layout
-------------------------------------------------------------------------------
local function PlacePips(w, db)
    local n = w.n
    for i = n + 1, #w.pips do
        w.pips[i].frame:Hide()
        w.pips[i].text:Hide()
    end
    if n <= 0 or w.mode == "bar" then
        for i = 1, n do if w.pips[i] then w.pips[i].frame:Hide() end end
        return
    end
    local px = GUI:Pixel(w.root)
    local gap = max(0, db.spacing or 0)
    local L = w.len or 100
    local unit = (L + gap) / n
    for i = 1, n do
        local p = RES:Pip(w, i)
        local a = floor((i - 1) * unit / px + 0.5) * px
        local b = (i == n) and L or (floor(i * unit / px + 0.5) * px - gap)
        local f = p.frame
        f:ClearAllPoints()
        if w.vertical then
            f:SetPoint("BOTTOMLEFT", w.pipBox, "BOTTOMLEFT", 0, a)
            f:SetSize(w.thick, max(px, b - a))
        else
            f:SetPoint("TOPLEFT", w.pipBox, "TOPLEFT", a, 0)
            f:SetSize(max(px, b - a), w.thick)
        end
        f:Show()
    end
end

-- apply mode (bar / pips) and orientation after a size change
function RES:ApplyGeometry(key)
    local w = self.widgets[key]
    local db = self:BarDB(key)
    local src = self:Source(key)
    if not w or not db then return end
    local mode = src and src.mode or "bar"
    w.mode = mode
    w.n = (mode ~= "bar" and src and src.n) or 0
    w.box:SetShown(mode == "bar")
    w.pipBox:SetShown(mode ~= "bar")
    OrientBar(w.sb, w.vertical)
    if self.PostGeometry[key] then self.PostGeometry[key](w, db) end
    PlacePips(w, db)
    if mode ~= "bar" then
        local fn = src and src.configure
        if fn then fn(self, w, src) else self:ConfigurePips(w) end
    end
end
RES.PostGeometry = {}

-- own copy of "keep the mover's anchor on the grow edge" (resizing then
-- keeps that edge in place)
local function PointXY(frame, point)
    local l, b, w, h = frame:GetRect()
    if not l then return nil end
    local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    l, b, w, h = l * s, b * s, w * s, h * s
    local x = (point:find("LEFT") and l) or (point:find("RIGHT") and (l + w)) or (l + w / 2)
    local y = (point:find("TOP") and (b + h)) or (point:find("BOTTOM") and b) or (b + h / 2)
    return x, y
end

function RES:PinMover(moverKey, point)
    if InCombatLockdown() then return end
    local pos = GUI:GetMoverPosition(moverKey)
    if not pos or (pos.rel or "UIParent") ~= "UIParent" then return end
    local holder = GUI:GetMover(moverKey)
    if not holder then return end
    -- screen point by region (middle = CENTER): resolution independent, see CDM:EnsureMoverPoint
    local rp = GUI.MoverRegionPoint and GUI.MoverRegionPoint(holder) or point
    if pos.point == point and pos.relPoint == rp and pos.auto == false then return end
    local hx, hy = PointXY(holder, point)
    local ux, uy = PointXY(UIParent, rp)
    if not hx or not ux then return end
    GUI:SetMoverPosition(moverKey, { point = point, relPoint = rp, rel = "UIParent", x = hx - ux, y = hy - uy, auto = false })
end

local STACK_POINT = { DOWN = "TOP", UP = "BOTTOM", RIGHT = "LEFT", LEFT = "RIGHT" }

function RES:Layout()
    if not self.isSetup then return end
    local d = self:DB()
    local lay = d.layout
    local unlocked = GUI:IsUnlocked()
    local present = {}
    for _, k in ipairs(BAR_KEYS) do present[k] = self:Present(k) end

    -- power bar takes the class resource's room (both in the stack)
    local expand = 0
    local cr, pw = d.bars.classres, d.bars.power
    if lay.expandPower and not unlocked and present.power and not present.classres
        and not cr.ownPosition and not pw.ownPosition then
        expand = cr.height + lay.spacing
    end

    local vertical = lay.orientation == "VERTICAL"
    local point = STACK_POINT[lay.grow] or "TOP"
    local stack = self.stack
    local holder = GUI:GetMover(self.STACK_MOVER)
    stack:ClearAllPoints()
    stack:SetPoint(point, holder, point, 0, 0)
    stack:SetFrameStrata(lay.strata)

    local offset, anyStacked = 0, false
    for _, k in ipairs(lay.order) do
        local db = d.bars[k]
        local w = self:Widget(k)
        local root = w.root
        root:SetFrameStrata(lay.strata)
        if db.ownPosition then
            local v = db.orientation == "VERTICAL"
            w.vertical, w.len, w.thick = v, db.width, db.height
            root:ClearAllPoints()
            root:SetPoint("CENTER", GUI:GetMover(self:MoverKey(k)), "CENTER")
            local mw, mh = db.width, db.height
            if v then mw, mh = db.height, db.width end
            root:SetSize(mw, mh)
            if w.moverW ~= mw or w.moverH ~= mh then
                w.moverW, w.moverH = mw, mh
                GUI:SetMoverSize(self:MoverKey(k), mw, mh)
            end
            GUI:SetMoverEnabled(self:MoverKey(k), db.enabled and true or false)
        else
            GUI:SetMoverEnabled(self:MoverKey(k), false)
            if db.enabled then anyStacked = true end
            if present[k] then
                local thick = db.height + ((k == "power") and expand or 0)
                w.vertical, w.len, w.thick = vertical, lay.width, thick
                root:ClearAllPoints()
                if point == "TOP" then
                    root:SetPoint("TOP", stack, "TOP", 0, -offset)
                elseif point == "BOTTOM" then
                    root:SetPoint("BOTTOM", stack, "BOTTOM", 0, offset)
                elseif point == "LEFT" then
                    root:SetPoint("LEFT", stack, "LEFT", offset, 0)
                else
                    root:SetPoint("RIGHT", stack, "RIGHT", -offset, 0)
                end
                if vertical then root:SetSize(thick, lay.width) else root:SetSize(lay.width, thick) end
                offset = offset + thick + lay.spacing
            end
        end
        if present[k] then
            root:Show()
            self:ApplyGeometry(k)
        else
            root:Hide()
        end
    end

    local total = max(1, offset - lay.spacing)
    local sw, sh = lay.width, total
    if vertical then sw, sh = total, lay.width end
    stack:SetSize(sw, sh)
    if self.lastStackW ~= sw or self.lastStackH ~= sh then
        self.lastStackW, self.lastStackH = sw, sh
        GUI:SetMoverSize(self.STACK_MOVER, sw, sh)
    end
    GUI:SetMoverEnabled(self.STACK_MOVER, anyStacked)
    if self.lastPoint ~= point then
        self.lastPoint = point
        self:PinMover(self.STACK_MOVER, point)
    end
    self:ApplyVisibility()
end

-------------------------------------------------------------------------------
-- Visibility (alpha only: the slot stays reserved; no protected frames here)
-------------------------------------------------------------------------------
function RES:InVehicle()
    return CDM.Bool(UnitHasVehicleUI and UnitHasVehicleUI("player"), false)
end

function RES:InPetBattle()
    return C_PetBattles and C_PetBattles.IsInBattle and CDM.Bool(C_PetBattles.IsInBattle(), false) or false
end

-- generic rule set shared by every bar (also GCD / totem bars)
function RES:VisAlpha(db)
    if GUI:IsUnlocked() then return 1 end
    if db.visibility == "hidden" then return 0 end
    if db.visibility == "combat" and not self.inCombat then return 0 end
    if db.visibility == "nocombat" and self.inCombat then return 0 end
    if db.hideMounted and CDM.Bool(IsMounted(), false) then return 0 end
    if db.hideVehicle and self:InVehicle() then return 0 end
    if db.hidePetBattle and self:InPetBattle() then return 0 end
    if db.hideNoTarget and not CDM.Bool(UnitExists("target"), false) then return 0 end
    local a = db.alpha or 1
    if db.fadeOOC and not self.inCombat then a = db.oocAlpha or a end
    return a
end

function RES:ApplyVisibility()
    if not self.isSetup then return end
    for _, k in ipairs(BAR_KEYS) do
        local w = self.widgets[k]
        local db = self:BarDB(k)
        if w and db then w.root:SetAlpha(self:VisAlpha(db)) end
    end
    if self.ApplyGCDVisibility then self:ApplyGCDVisibility() end
    if self.ApplyTotemVisibility then self:ApplyTotemVisibility() end
    if self.ApplySwingVisibility then self:ApplySwingVisibility() end
end

-- "hide while resting" via the game-side alpha curve (value may be secret)
function RES:ApplyIdle(w, src)
    local db = self:BarDB(w.key)
    if db and db.hideIdle and src and src.idle and not GUI:IsUnlocked() then
        local ok, a = pcall(src.idle, self, w, src)
        if ok and RES.Has(a) then
            -- 12.2: a refused alpha (no Color capability) leaves the bar visible
            if GUI.is122 then
                if GUI.Compat.SafeSet(w.fader, "SetAlpha", a) then
                    w.idleOn = true
                    return
                end
            else
                w.fader:SetAlpha(a)
                w.idleOn = true
                return
            end
        end
    end
    if w.idleOn then
        w.idleOn = nil
        w.fader:SetAlpha(1)
    end
end

-------------------------------------------------------------------------------
-- Update / refresh
-------------------------------------------------------------------------------
function RES:Update(key)
    local w = self.widgets[key]
    if not w or not w.root:IsShown() then return end
    local src = self:Source(key)
    if not src or not src.update then return end
    local ok, err = pcall(src.update, self, w, src)
    if not ok then geterrorhandler()(err) end
    self:ApplyIdle(w, src)
end

function RES:UpdateAll()
    for _, k in ipairs(BAR_KEYS) do self:Update(k) end
end

-- appearance + layout + values of every bar
function RES:RefreshAll()
    if not self.isSetup then return end
    self:Validate()
    for _, k in ipairs(BAR_KEYS) do self:StyleWidget(k) end
    self:Layout()
    for _, k in ipairs(BAR_KEYS) do
        local w = self.widgets[k]
        local src = self:Source(k)
        if w and w.root:IsShown() then
            local r, g, b = self:BaseColor(k)
            if w.mode == "bar" then self:FillColor(w, r, g, b) end
            self:PlaceMarks(w, src and src.markMax and src.markMax(self) or nil)
        end
    end
    self:UpdateAll()
    if self.RefreshGCD then self:RefreshGCD() end
    if self.RefreshTotems then self:RefreshTotems() end
    if self.RefreshSwing then self:RefreshSwing() end
    self:ArmTicker()
end

local refreshPending = false
function RES:QueueRefresh()
    if refreshPending or not self.isSetup then return end
    refreshPending = true
    C_Timer.After(0, function()
        refreshPending = false
        RES:RefreshAll()
    end)
end

-------------------------------------------------------------------------------
-- Ticker (time based fills: essence, runes, Ironfur, recharge timers)
-------------------------------------------------------------------------------
local ticker = CreateFrame("Frame")
ticker:Hide()
local acc = 0
ticker:SetScript("OnUpdate", function(self, elapsed)
    acc = acc + elapsed
    if acc < 0.05 then return end
    acc = 0
    local now = GetTime()
    local keep = false
    for _, k in ipairs(BAR_KEYS) do
        local src = RES.src[k]
        local w = RES.widgets[k]
        if src and src.tick and w and w.root:IsShown() then
            local ok, more = pcall(src.tick, RES, w, src, now)
            if not ok then
                geterrorhandler()(more)
            elseif more then
                keep = true
            end
        end
    end
    if RES.extraJobs then
        for name, fn in pairs(RES.extraJobs) do
            local ok, more = pcall(fn, now)
            if not ok then
                geterrorhandler()(more)
                RES.extraJobs[name] = nil
            elseif more then
                keep = true
            else
                RES.extraJobs[name] = nil
            end
        end
    end
    if not keep then self:Hide() end
end)

function RES:ArmTicker()
    if not self.isSetup then return end
    for _, k in ipairs(BAR_KEYS) do
        local src = self.src[k]
        if src and src.tick then ticker:Show() return end
    end
    if self.extraJobs and next(self.extraJobs) then ticker:Show() end
end

function RES:Job(name, fn)
    self.extraJobs = self.extraJobs or {}
    self.extraJobs[name] = fn
    if self.isSetup then ticker:Show() end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local Events = {}
RES.EventOwner = Events

local VIS_EVENTS = { "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_TARGET_CHANGED", "PET_BATTLE_OPENING_START",
                     "PET_BATTLE_CLOSE", "UPDATE_VEHICLE_ACTIONBAR", "UPDATE_OVERRIDE_ACTIONBAR" }
local RESOLVE_EVENTS = { "PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED", "TRAIT_CONFIG_UPDATED",
                         "PLAYER_TALENT_UPDATE", "SPELLS_CHANGED", "UPDATE_SHAPESHIFT_FORM", "PLAYER_LEVEL_UP",
                         "ZONE_CHANGED_NEW_AREA" }
-- value events routed to the sources that list them
local UNIT_VALUE_EVENTS = { "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_HEALTH", "UNIT_MAXHEALTH",
                            "UNIT_ABSORB_AMOUNT_CHANGED", "UNIT_HEAL_ABSORB_AMOUNT_CHANGED",
                            "UNIT_HEAL_PREDICTION", "UNIT_MAX_HEALTH_MODIFIERS_CHANGED", "UNIT_AURA",
                            "UNIT_POWER_POINT_CHARGE", "UNIT_SPELLCAST_SUCCEEDED" }
local VALUE_EVENTS = { "RUNE_POWER_UPDATE", "SPELL_UPDATE_CHARGES", "SPELL_UPDATE_COOLDOWN" }

-- event -> bar keys whose source lists it (rebuilt after every Resolve,
-- the only place sources change): no BAR_KEYS walk per power event
local evKeys, anyTick = nil, false
local NO_KEYS = {}
local function BuildEventKeys()
    evKeys, anyTick = {}, false
    for _, k in ipairs(BAR_KEYS) do
        local src = RES.src[k]
        if src then
            if src.tick then anyTick = true end
            if src.events then
                for ev in pairs(src.events) do
                    local l = evKeys[ev]
                    if not l then l = {} evKeys[ev] = l end
                    l[#l + 1] = k
                end
            end
        end
    end
end
function RES:InvalidateEventKeys()
    evKeys = nil
    if self.SyncUnitEvents then self:SyncUnitEvents() end
end

-- "hide while resting" alpha: evaluated at most every 0.1 s (trailing pass),
-- not per power / health event
local IDLE_DELAY = 0.1
local idleQueued = false
local function IdleFlush()
    idleQueued = false
    for _, k in ipairs(BAR_KEYS) do
        local w = RES.widgets[k]
        if w and w.idleDirty then
            w.idleDirty = nil
            if w.root:IsShown() then RES:ApplyIdle(w, RES.src[k]) end
        end
    end
end
local function QueueIdle(w)
    w.idleDirty = true
    if idleQueued then return end
    idleQueued = true
    C_Timer.After(IDLE_DELAY, IdleFlush)
end

local function Dispatch(event, ...)
    if RES.listeners[event] then
        for _, fn in ipairs(RES.listeners[event]) do
            local ok, err = pcall(fn, event, ...)
            if not ok then geterrorhandler()(err) end
        end
    end
    if not evKeys then BuildEventKeys() end
    for _, k in ipairs(evKeys[event] or NO_KEYS) do
        local src = RES.src[k]
        local w = RES.widgets[k]
        if src and src.events and src.events[event] and w and w.root:IsShown() then
            local filter = src.filter and src.filter[event]
            if not filter or filter(RES, w, src, ...) then
                local ok, err = pcall(src.update, RES, w, src, event, ...)
                if not ok then geterrorhandler()(err) end
                if src.idle then
                    QueueIdle(w)
                elseif w.idleOn then
                    RES:ApplyIdle(w, src)
                end
            end
        end
    end
    -- (ArmTicker without the BAR_KEYS walk: same condition, precomputed)
    if RES.isSetup and (anyTick or (RES.extraJobs and next(RES.extraJobs))) then ticker:Show() end
end

-- other files (extras) listen to raw events without a bar source
RES.listeners = {}
function RES:Listen(event, fn)
    self.listeners[event] = self.listeners[event] or {}
    table.insert(self.listeners[event], fn)
    if self.eventsOn then self:SyncUnitEvents() end
end

-- player unit value events: only those a current source or a listener uses
-- (re-synced after every Resolve via InvalidateEventKeys, and on Listen)
local function OnValue(_, event, ...) Dispatch(event, ...) end
local unitOn = {}
function RES:SyncUnitEvents()
    if not self.eventsOn then return end
    if not evKeys then BuildEventKeys() end
    for _, ev in ipairs(UNIT_VALUE_EVENTS) do
        local need = (evKeys[ev] or self.listeners[ev]) and true or false
        if need ~= (unitOn[ev] or false) then
            unitOn[ev] = need or nil
            if need then
                pcall(GUI.RegisterUnitEvent, GUI, ev, Events, OnValue, "player")
            else
                pcall(GUI.UnregisterUnitEvent, GUI, ev, Events)
            end
        end
    end
end

function RES:RegisterEvents()
    if self.eventsOn then return end
    self.eventsOn = true
    self:SyncUnitEvents()
    for _, ev in ipairs(VALUE_EVENTS) do
        pcall(GUI.RegisterEvent, GUI, ev, Events, OnValue)
    end
    if GUI.isForever then
        -- WoW Forever: combo points moving to another target fire no power event
        pcall(GUI.RegisterEvent, GUI, "COMBO_TARGET_CHANGED", Events, OnValue)
    end
    for _, ev in ipairs(RESOLVE_EVENTS) do
        pcall(GUI.RegisterEvent, GUI, ev, Events, function() RES:QueueResolve(0.2) end)
    end
    GUI:RegisterUnitEvent("UNIT_DISPLAYPOWER", RES, function() RES:QueueResolve(0) end, "player")
    GUI:RegisterUnitEvent("UNIT_ENTERED_VEHICLE", RES.widgets, function() RES:ApplyVisibility() end, "player")
    GUI:RegisterUnitEvent("UNIT_EXITED_VEHICLE", RES.widgets, function() RES:ApplyVisibility() end, "player")
    -- visibility after these events: one coalesced next-frame pass
    local visPending = false
    local function VisFlush()
        visPending = false
        RES:ApplyVisibility()
    end
    for _, ev in ipairs(VIS_EVENTS) do
        pcall(GUI.RegisterEvent, GUI, ev, Events, function(_, event, ...)
            if not visPending then
                visPending = true
                C_Timer.After(0, VisFlush)
            end
            Dispatch(event, ...)
        end)
    end
    GUI:RegisterEvent("PLAYER_REGEN_DISABLED", RES, function()
        RES.inCombat = true
        RES:ApplyVisibility()
        Dispatch("PLAYER_REGEN_DISABLED")
    end)
    GUI:RegisterEvent("PLAYER_REGEN_ENABLED", RES, function()
        RES.inCombat = false
        RES:ApplyVisibility()
        Dispatch("PLAYER_REGEN_ENABLED")
        if RES.layoutAfterCombat then
            RES.layoutAfterCombat = nil
            RES:QueueRefresh()
        end
    end)
    GUI:RegisterEvent("PLAYER_ENTERING_WORLD", RES, function()
        RES.inCombat = CDM.Bool(UnitAffectingCombat("player"), false)
        RES:QueueResolve(0.5)
        -- the specialization can read nil right after login: retry a few times
        for _, t in ipairs({ 2, 5 }) do C_Timer.After(t, function() RES:Resolve() end) end
    end)
end

-------------------------------------------------------------------------------
-- Lifecycle (runs with the Cooldown Manager module, no hooks into its files)
-------------------------------------------------------------------------------
function RES:Setup()
    if self.isSetup then return end
    if not CDM:IsEnabled() or not self:DB() then return end
    self:Validate()
    self.isSetup = true
    self.inCombat = CDM.Bool(UnitAffectingCombat("player"), false)

    GUI:CreateMover(self.STACK_MOVER, "Resources: Bar Stack", 240, 30, { "TOP", "CENTER", 0, -150 })
    local stack = CreateFrame("Frame", nil, UIParent)
    stack:SetSize(240, 30)
    stack:EnableMouse(false)
    self.stack = stack
    GUI:SetMoverResizeHandler(self.STACK_MOVER, function(w)
        local lay = RES:LayoutDB()
        if lay and w and w > 10 and math.abs((lay.width or 0) - w) > 0.5 then
            lay.width = w
            RES:QueueRefresh()
            GUI:NotifySettingsChanged()
        end
    end)
    local defaults = { classres = -60, power = -80, health = -100, extra = -120, altmana = -135 }
    for _, k in ipairs(BAR_KEYS) do
        local mk = self:MoverKey(k)
        GUI:CreateMover(mk, "Resources: " .. BAR_LABEL[k], 240, 12, { "TOP", "CENTER", 0, defaults[k] - 160 })
        GUI:SetMoverEnabled(mk, false)
        self:Widget(k)
    end
    if self.EditTabs then
        GUI:SetMoverSettings(self.STACK_MOVER, self:EditTabs("stack"))
        for _, k in ipairs(BAR_KEYS) do GUI:SetMoverSettings(self:MoverKey(k), self:EditTabs(k)) end
    end
    if self.SetupGCD then self:SetupGCD() end
    if self.SetupTotems then self:SetupTotems() end
    if self.SetupSwing then self:SetupSwing() end
    if self.SetupExtras then self:SetupExtras() end

    self:RegisterEvents()
    -- the Cooldown Manager's own refresh (font, profile, theme) also restyles the resources
    if type(CDM.RefreshAll) == "function" then
        hooksecurefunc(CDM, "RefreshAll", function() RES:QueueRefresh() end)
    end
    GUI:On("THEME_CHANGED", RES, function() RES:QueueRefresh() end)
    GUI:On("COLORS_CHANGED", RES, function() RES:QueueRefresh() end)
    GUI:On("UNLOCK_CHANGED", RES, function()
        for _, k in ipairs(BAR_KEYS) do
            local w = RES.widgets[k]
            if w then w.snap = true end
        end
        RES:Resolve()
        RES:RefreshAll()
    end)
    self:Resolve()
    self:RefreshAll()
end

-- profile switch / section reset: the module swaps CDM.db first
function RES:OnProfile()
    if not self.isSetup then return end
    C_Timer.After(0, function()
        RES:Validate()
        wipe(RES.sig)
        RES:Resolve()
        RES:RefreshAll()
        if GUI.ApplyAllMovers then GUI:ApplyAllMovers() end
    end)
end

GUI:On("MODULE_ENABLED", RES, function(_, _, name)
    if name == CDM.name then C_Timer.After(0, function() RES:Setup() end) end
end)
GUI:On("PROFILE_CHANGED", RES.widgets, function() RES:OnProfile() end)
GUI:On("PROFILE_SECTION_RESET", RES.src, function(_, _, key)
    if key == CDM.key then RES:OnProfile() end
end)

CDM.broken = nil
