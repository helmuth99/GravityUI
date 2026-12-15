-------------------------------------------------------------------------------
-- GravityUI - Nameplates: extras
--
--  * Class resource on the target plate (combo points, holy power, chi, ...)
--    One set of pips, re-parented to whichever plate is the current target.
--    Pips are StatusBars with range [i-1, i] fed with the raw power value,
--    so no arithmetic or comparison is ever done on it.
--  * Out-of-range fade: a light ticker asks C_Spell.IsSpellInRange for every
--    enemy plate. Only a plain "false" fades; nil / secret answers never do.
-------------------------------------------------------------------------------
local _, GUI = ...
local NP = GUI:GetModule("Nameplates")
if not NP then return end

local issecretvalue = NP.issecretvalue
local Plain = NP.Plain
local type, pcall, pairs, math = type, pcall, pairs, math

local MAX_PIPS = 10

-------------------------------------------------------------------------------
-- Class resource
-------------------------------------------------------------------------------
local function PT(name, fallback)
    return (Enum and Enum.PowerType and Enum.PowerType[name]) or fallback
end

-- power type + color key of the player's class resource (nil = none)
local function PowerKind()
    local _, class = UnitClass("player")
    local spec = GetSpecialization and GetSpecialization()
    if class == "ROGUE" then return PT("ComboPoints", 4), "COMBO_POINTS" end
    if class == "DRUID" then
        local form = GetShapeshiftFormID and GetShapeshiftFormID()
        if form == 1 then return PT("ComboPoints", 4), "COMBO_POINTS" end
        return nil
    end
    if class == "PALADIN" then return PT("HolyPower", 9), "HOLY_POWER" end
    if class == "MONK" and spec == 3 then return PT("Chi", 12), "CHI" end
    if class == "WARLOCK" then return PT("SoulShards", 7), "SOUL_SHARDS" end
    if class == "MAGE" and spec == 1 then return PT("ArcaneCharges", 16), "ARCANE_CHARGES" end
    if class == "EVOKER" then return PT("Essence", 19), "ESSENCE" end
    return nil
end

local cp   -- { holder, pips = {}, ptype, key, max, frame }

-- one set of pips (holder hidden); the options preview makes its own
local function NewPipSet(parent)
    local holder = CreateFrame("Frame", nil, parent or UIParent)
    holder:Hide()
    local set = { holder = holder, pips = {} }
    for i = 1, MAX_PIPS do
        local pip = CreateFrame("StatusBar", nil, holder)
        GUI:CreateBackdrop(pip)
        GUI:SetBackdropColor(pip, 0, 0, 0, 0.6)
        pip:SetStatusBarTexture(NP:Statusbar())
        pip:SetMinMaxValues(i - 1, i)
        pip:SetValue(0)
        pip:Hide()
        set.pips[i] = pip
    end
    return set
end

local function BuildClassPower()
    if cp then return cp end
    cp = NewPipSet(UIParent)
    return cp
end

local function PlainMax(ptype)
    local ok, m = pcall(UnitPowerMax, "player", ptype)
    if not ok or issecretvalue(m) or type(m) ~= "number" or m < 1 then return 5 end
    return math.min(MAX_PIPS, m)
end

local function TargetPlate()
    for frame in pairs(NP.plates) do
        local d = NP:FD(frame)
        if d.isTarget and d.unit then return frame, d end
    end
end

-- layout for the current target plate (size / colors / anchor); set = the
-- pips to lay out (nil = the shared ones)
local function LayoutClassPower(frame, d, set)
    set = set or cp
    local cfg = NP.db.classPower
    local holder = set.holder
    local health = frame.Health
    local px = GUI:Pixel(health)
    local w = d.healthW or NP:TypeDB(d.ptype).width or 100
    local h = math.max(1, cfg.height or 4)
    local sp = math.max(0, cfg.spacing or 2)
    local n = set.max
    holder:SetParent(frame)
    holder:SetFrameLevel(frame:GetFrameLevel() + 12)
    holder:ClearAllPoints()
    if cfg.position == "TOP" then
        holder:SetPoint("BOTTOM", health, "TOP", 0, cfg.offset or 2)
    else
        holder:SetPoint("TOP", health, "BOTTOM", 0, -(cfg.offset or 2))
    end
    holder:SetSize(w, h)
    local pw = (w - (n - 1) * sp) / n
    local r, g, b = GUI.Colors:Get("resource", set.key)
    local tex = NP:Statusbar()
    local bc = NP.db.border.color
    for i = 1, MAX_PIPS do
        local pip = set.pips[i]
        if i <= n then
            pip:ClearAllPoints()
            pip:SetPoint("TOPLEFT", holder, "TOPLEFT", (i - 1) * (pw + sp), 0)
            pip:SetSize(math.max(px, pw), h)
            pip:SetStatusBarTexture(tex)
            pip:SetStatusBarColor(r or 1, g or 1, b or 1)
            GUI:SetBorderColor(pip, bc[1], bc[2], bc[3], 1)
            pip:Show()
        else
            pip:Hide()
        end
    end
end

local function FeedClassPower()
    if not (cp and cp.ptype and cp.holder:IsShown()) then return end
    local ok, cur = pcall(UnitPower, "player", cp.ptype)
    if not ok or type(cur) == "nil" then return end
    for i = 1, cp.max do cp.pips[i]:SetValue(cur) end
end

function NP:ClassPowerFrame()
    return cp and cp.frame
end

-- options preview: own pip sets laid out by the same code
NP.NewClassPowerSet = NewPipSet
function NP.LayoutClassPowerSet(set, frame, d) LayoutClassPower(frame, d, set) end
NP.ClassPowerKind = PowerKind

function NP:UpdateClassPower()
    local cfg = self.db and self.db.classPower
    if not cfg then return end
    if self.SetClassPowerEvents then self:SetClassPowerEvents(cfg.enabled) end
    if not cfg.enabled then
        if cp then cp.holder:Hide() end
        return
    end
    BuildClassPower()
    local ptype, key = PowerKind()
    local frame, d = TargetPlate()
    local enemy = d and (d.ptype == "enemyNPC" or d.ptype == "enemyPlayer")
        and Plain(UnitCanAttack("player", "target")) and true or false
    if not (ptype and frame and enemy and frame.Health and frame.Health:IsShown()) then
        cp.holder:Hide()
        cp.frame = nil
        return
    end
    cp.ptype, cp.key = ptype, key
    cp.max = PlainMax(ptype)
    cp.frame = frame
    self:Step(LayoutClassPower, frame, d)
    cp.holder:Show()
    FeedClassPower()
end

-------------------------------------------------------------------------------
-- Out-of-range fade
-------------------------------------------------------------------------------
local RANGE_SPELLS = {
    DEATHKNIGHT = 49576, DEMONHUNTER = 185123, DRUID = 8921, EVOKER = 361469,
    HUNTER = 185358, MAGE = 2139, MONK = 115546, PALADIN = 62124, PRIEST = 589,
    ROGUE = 1766, SHAMAN = 188196, WARLOCK = 234153, WARRIOR = 355,
}

function NP:RangeSpell()
    local r = self.db.alpha.range
    local custom = tonumber(r.spell) or 0
    if custom > 0 then return custom end
    local _, class = UnitClass("player")
    local id = RANGE_SPELLS[class or ""]
    if NP.KnownSpell(id) then return id end
    return nil
end

local rangeTicker
local function RangeTick()
    local r = NP.db.alpha.range
    local spell = r.enabled and NP.rangeSpell
    local any = false
    for frame in pairs(NP.plates) do
        local d = NP:FD(frame)
        local out = nil
        if spell and d.unit and (d.ptype == "enemyNPC" or d.ptype == "enemyPlayer") then
            any = true
            local ok, inRange = pcall(C_Spell.IsSpellInRange, spell, d.unit)
            if ok and Plain(inRange) == false then out = true end
        end
        if d.outOfRange ~= out then
            d.outOfRange = out
            NP:Step(NP.UpdateAlphaScale, NP, frame)
        end
    end
    return any
end

-- stops itself while no enemy plate is around (restarted by EnsureRangeTicker)
local function OnRangeTick()
    if not RangeTick() and rangeTicker then
        rangeTicker:Cancel()
        rangeTicker = nil
    end
end

function NP:EnsureRangeTicker()
    if rangeTicker or not self.rangeSpell or not (C_Spell and C_Spell.IsSpellInRange) then return end
    rangeTicker = C_Timer.NewTicker(0.25, OnRangeTick)
end

function NP:UpdateRangeFade()
    local r = self.db.alpha.range
    self.rangeSpell = r.enabled and self:RangeSpell() or nil
    if self.rangeSpell and C_Spell and C_Spell.IsSpellInRange then
        self:EnsureRangeTicker()
    else
        if rangeTicker then
            rangeTicker:Cancel()
            rangeTicker = nil
        end
        RangeTick()   -- clears every fade
    end
end

-------------------------------------------------------------------------------
-- Setup (called once from NP:Spawn) + refresh (from NP:RefreshAll)
-------------------------------------------------------------------------------
-- player power events only while the class resource is on
local powerEvents
function NP:SetClassPowerEvents(on)
    local f = self.extrasFrame
    on = on and true or false
    if not f or powerEvents == on then return end
    powerEvents = on
    if on then
        f:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
        f:RegisterUnitEvent("UNIT_MAXPOWER", "player")
        f:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
    else
        f:UnregisterEvent("UNIT_POWER_FREQUENT")
        f:UnregisterEvent("UNIT_MAXPOWER")
        f:UnregisterEvent("UNIT_DISPLAYPOWER")
    end
end

function NP:SetupExtras()
    if self.extrasFrame then return end
    local f = CreateFrame("Frame")
    self.extrasFrame = f
    f:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
    f:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
    f:RegisterEvent("SPELLS_CHANGED")
    f:SetScript("OnEvent", function(_, event, _, token)
        if event == "UNIT_POWER_FREQUENT" then
            -- only the class resource moves the pips (energy / mana ticks skip;
            -- a secret token takes the old path)
            if cp and cp.key and type(token) == "string" and not issecretvalue(token) and token ~= cp.key then return end
            FeedClassPower()
        elseif event == "SPELLS_CHANGED" then
            if NP.db.alpha.range.enabled then NP:UpdateRangeFade() end
        else
            NP:UpdateClassPower()
        end
    end)
    self:UpdateRangeFade()
    self:UpdateClassPower()
end

function NP:RefreshExtras()
    if not self.extrasFrame then return end
    self:UpdateRangeFade()
    self:UpdateClassPower()
end
