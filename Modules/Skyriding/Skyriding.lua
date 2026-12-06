-------------------------------------------------------------------------------
-- GravityUI - Skyriding
-- A compact skyriding HUD (Edit Mode element "Skyriding"):
--   * charges   the 6 shared charges of Skyward Ascent / Surge Forward with
--               the recharge of the next one (pips or one continuous bar)
--   * Second Wind charges (bar, dots or text)
--   * speed     text (percent of run speed or yards per second) and an
--               optional speed bar with a Thrill of the Skies color + tick
--   * abilities Whirling Surge / Aerial Halt cooldown icons
--
-- Midnight 12.x notes
--   * Vigor and its UIWidget (FillUpFrames) were removed in 11.2.7: Skyward
--     Ascent and Surge Forward share one pool of charges, read with
--     C_Spell.GetSpellCharges. Blizzard no longer draws a vigor widget, so
--     nothing of Blizzard's is hidden, hooked or touched here.
--   * Charge counts may be secret in restricted situations: they go straight
--     into StatusBar:SetValue (every pip covers i-1..i of the same value) and
--     FontString:SetFormattedText; the recharge then runs from the game's
--     duration object (StatusBar:SetTimerDuration). Lua only does math on
--     values issecretvalue reports as plain.
--   * "Skyriding" = C_PlayerInfo.GetGlidingInfo() canGlide. It is false in
--     Steady Flight and wherever skyriding is not possible.
-- This file: module, defaults, data reading, visibility / fade state,
-- events and the shared ticker (only subscribed while there is live work).
-------------------------------------------------------------------------------
local _, GUI = ...

local issecretvalue = issecretvalue or function() return false end
local pcall, type, GetTime = pcall, type, GetTime
local min, max = math.min, math.max

local function Text(size, point, x, y, extra)
    local t = { show = true, size = size, font = "", outline = "global", point = point, x = x, y = y, color = { 1, 1, 1 } }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

local SR = GUI:NewModule("Skyriding", {
    retailOnly = true,   -- no Skyriding on WoW Forever
    label = "Skyriding",
    desc  = "Skyriding charges, Second Wind, speed and ability cooldowns while skyriding.",
    key   = "skyriding",
    order = 60,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        visibility   = "AUTO",        -- AUTO (fade after landing) | MOUNTED (while skyriding) | ALWAYS
        fadeDelay    = 3,             -- AUTO: seconds on the ground before fading out
        fadeDuration = 0.3,
        hideInCombat = false,
        hideInInstances = true,       -- dungeons, raids, arenas, battlegrounds, scenarios
        width   = 250,
        gap     = 2,                  -- between the rows
        texture = "",                 -- "" = theme statusbar, "Solid" = flat color
        bgColor = { 0.1, 0.1, 0.1, 0.8 },
        border  = { size = 1, color = { 0, 0, 0, 1 } },
        charges = {
            height = 12,
            spacing = 0,              -- 0 = one continuous bar (with markers), > 0 = separate pips
            useAccent = false,
            color = { 0.2, 0.8, 1, 1 },
            recharge = true,
            rechargeColor = { 0.4, 0.9, 1, 0.6 },
            pulse = true,             -- the recharging part pulses softly
            markers = true, markerSize = 1, markerColor = { 0, 0, 0, 0.5 },
            smooth = true,
            flash = true,             -- a gained charge flashes
            sound = false,            -- ... and plays the skyriding charge sound
        },
        secondWind = {
            mode = "MINIBAR",         -- MINIBAR | PIPS | TEXT | HIDDEN
            height = 6,               -- MINIBAR
            pipSize = 6,              -- PIPS (dots above the charges)
            useAccent = false,
            color = { 1, 0.8, 0.2, 1 },
            rechargeColor = { 1, 0.9, 0.4, 0.6 },
            bgColor = { 0.1, 0.1, 0.1, 0.8 },
        },
        speed = {
            format = "PERCENT",       -- PERCENT (of run speed) | RAW (yards per second)
            bar = false, barHeight = 6, barPos = "TOP",   -- TOP | BOTTOM of the column
            maxSpeed = 1200,          -- percent that fills the speed bar
            color = { 0.2, 0.6, 1, 1 },
            thrill = true,            -- Thrill of the Skies color
            thrillSource = "AURA",    -- AURA (the buff, threshold as fallback) | SPEED (threshold only)
            thrillThreshold = 789,
            thrillColor = { 1, 0.5, 0.15, 1 },
            thrillText = true,        -- the speed text takes the Thrill color too
            tick = true,              -- threshold tick on the speed bar
        },
        abilities = {
            show = false,
            whirling = true, aerialHalt = false,
            size = 0,                 -- 0 = as tall as the column
            spacing = 2,
            side = "RIGHT",           -- RIGHT | LEFT of the column
            desaturate = true,
        },
        texts = {
            charges    = Text(12, "LEFT", 4, 0, { format = "CURRENT" }),   -- CURRENT (4) | FRACTION (4/6)
            speed      = Text(11, "RIGHT", -4, 0, { onBar = true }),       -- onBar: on the speed bar while shown
            secondWind = Text(10, "TOP", 0, -2),
            cooldown   = Text(11, "CENTER", 0, 0),
        },
    },
})
SR.MOVER = "Skyriding"
SR.TICK = "skyriding"

-- spell IDs (Midnight 12.x)
SR.SPELL = {
    ASCENT      = 372610,   -- Skyward Ascent: owns the shared charges since 11.2.7
    SURGE       = 372608,   -- Surge Forward: same pool (read when Ascent answers nothing)
    SECOND_WIND = 425782,
    WHIRLING    = 361584,   -- Whirling Surge: own cooldown since 11.2.7
    AERIAL_HALT = 403092,
    THRILL      = 377234,   -- Thrill of the Skies (player buff)
}
SR.DEFAULT_CHARGES = 6
SR.DEFAULT_SECOND_WIND = 3
SR.BASE_SPEED = 7           -- yards per second of normal run speed (= 100 %)

function SR:DB() return GUI.db.profile.skyriding end

-------------------------------------------------------------------------------
-- Secret-safe helpers
-------------------------------------------------------------------------------
local function Plain(v) return v ~= nil and not issecretvalue(v) end
SR.Plain = Plain

local function PlainNumber(v)
    if v == nil or issecretvalue(v) or type(v) ~= "number" then return nil end
    return v
end
SR.PlainNumber = PlainNumber

local function Bool(v, fallback)
    if v == nil or issecretvalue(v) then return fallback or false end
    return v and true or false
end
SR.Bool = Bool

local function SafeCall(fn, ...)
    if not fn then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
    return nil
end
SR.SafeCall = SafeCall

-------------------------------------------------------------------------------
-- Data
--   charges: { cur, max, start, dur, rate, secret, spell } or nil
--   cur may be secret (then secret = true); max falls back to the default
-------------------------------------------------------------------------------
local function ReadCharges(spell, defaultMax)
    if not (C_Spell and C_Spell.GetSpellCharges) then return nil end
    local ok, info = pcall(C_Spell.GetSpellCharges, spell)
    if not ok or info == nil or issecretvalue(info) or type(info) ~= "table" then return nil end
    local maxC = info.maxCharges
    if Plain(maxC) then
        if type(maxC) ~= "number" or maxC <= 0 then return nil end
    else
        maxC = defaultMax
    end
    local cur = info.currentCharges
    local d = { spell = spell, max = min(maxC, 10), cur = cur }
    if not Plain(cur) then
        d.secret = true
    else
        d.cur = min(max(cur, 0), d.max)
        d.start = PlainNumber(info.cooldownStartTime)
        d.dur = PlainNumber(info.cooldownDuration)
        d.rate = PlainNumber(info.chargeModRate) or 1
    end
    return d
end

function SR:ReadData()
    local S = self.SPELL
    local ch = ReadCharges(S.ASCENT, self.DEFAULT_CHARGES) or ReadCharges(S.SURGE, self.DEFAULT_CHARGES)
    local sw = ReadCharges(S.SECOND_WIND, self.DEFAULT_SECOND_WIND)
    self.data.charges, self.data.sw = ch, sw
end

-- fraction of the charge that is recharging (plain values only)
function SR.Progress(d, now)
    if not d or d.secret or d.cur >= d.max then return 0 end
    if not d.start or not d.dur or d.dur <= 0 then return 0 end
    local p = (now - d.start) * (d.rate or 1) / d.dur
    if p < 0 then return 0 end
    if p > 1 then return 1 end
    return p
end

function SR.Recharging(d)
    if not d then return false end
    if d.secret then return true end     -- unknown: the duration object decides
    return d.cur < d.max and (d.dur or 0) > 0
end

-- duration object of the running recharge (secret-safe path)
function SR.ChargeDuration(spell)
    if not (C_Spell and C_Spell.GetSpellChargeDuration) then return nil end
    return SafeCall(C_Spell.GetSpellChargeDuration, spell)
end

-- isGliding, canGlide, forwardSpeed (secret parts -> false / nil)
function SR:GlideInfo()
    if not (C_PlayerInfo and C_PlayerInfo.GetGlidingInfo) then return false, false, nil end
    local ok, gliding, canGlide, speed = pcall(C_PlayerInfo.GetGlidingInfo)
    if not ok then return false, false, nil end
    return Bool(gliding), Bool(canGlide), speed
end

-- current speed: forward speed while gliding, else the unit speed (may be secret)
function SR:RawSpeed(gliding, fwd)
    if gliding and fwd ~= nil then
        if issecretvalue(fwd) or fwd > 0 then return fwd end
    end
    local s = GetUnitSpeed and SafeCall(GetUnitSpeed, "player")
    return s
end

function SR:ThrillActive(pct)
    local db = self:DB().speed
    if not db.thrill then return false end
    if db.thrillSource ~= "SPEED" and C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, self.SPELL.THRILL)
        if ok and not issecretvalue(aura) then return aura ~= nil end
    end
    return pct ~= nil and pct >= (db.thrillThreshold or 789)
end

-------------------------------------------------------------------------------
-- Preview (Edit Mode or the "Preview" switch while the options are open)
-------------------------------------------------------------------------------
SR.preview = false

function SR:InPreview()
    return self.preview or GUI:IsUnlocked()
end

SR.SAMPLE = {
    charges = { spell = 372610, cur = 4, max = 6, start = 0, dur = 10, rate = 1, sample = 0.45 },
    sw = { spell = 425782, cur = 2, max = 3, start = 0, dur = 30, rate = 1, sample = 0.6 },
    speedPct = 830,
}

function SR:SetPreview(on)
    self:HookOptionsWindow()
    self.preview = on and true or false
    self:Refresh()
    GUI:NotifySettingsChanged()
end

local optionsHooked = false
function SR:HookOptionsWindow()
    if optionsHooked then return end
    local f = GUI.Options and GUI.Options.frame
    if not f then return end
    optionsHooked = true
    f:HookScript("OnHide", function()
        if SR.preview then
            SR.preview = false
            if SR:IsEnabled() then SR:Refresh() end
        end
    end)
end

-------------------------------------------------------------------------------
-- Visibility / fade
-------------------------------------------------------------------------------
SR.data = {}
SR.state = { gliding = false, canGlide = false, groundedAt = nil, alpha = 0, target = 0, fadeFrom = 0, fadeStart = nil }

local BLOCKED_INSTANCES = { party = true, raid = true, arena = true, pvp = true, scenario = true }

local function InBlockedInstance()
    if not IsInInstance then return false end
    local inInstance, itype = IsInInstance()
    if not Bool(inInstance) then return false end
    if not Plain(itype) then return true end
    return BLOCKED_INSTANCES[itype] or false
end

function SR:UpdateGlide()
    local st = self.state
    local gliding, canGlide, speed = self:GlideInfo()
    st.speed = speed
    if st.gliding and not gliding then st.groundedAt = GetTime() end
    if canGlide and not st.canGlide and not gliding then st.groundedAt = GetTime() end
    if not gliding and not st.groundedAt then st.groundedAt = GetTime() end
    st.gliding, st.canGlide = gliding, canGlide
end

-- 1 = should be visible, 0 = hidden; second value: show without fading in
function SR:WantedAlpha()
    if not self:IsEnabled() then return 0 end
    if self:InPreview() then return 1, true end
    local db = self:DB()
    if db.hideInInstances and InBlockedInstance() then return 0 end
    if db.hideInCombat and Bool(UnitAffectingCombat("player")) then return 0 end
    local st = self.state
    if db.visibility == "ALWAYS" then return 1 end
    if db.visibility == "MOUNTED" then return st.canGlide and 1 or 0 end
    -- AUTO
    if st.gliding then return 1, true end
    if not st.canGlide then return 0 end
    local since = GetTime() - (st.groundedAt or 0)
    if since < (db.fadeDelay or 0) then return 1 end
    return 0
end

function SR:Evaluate()
    local st = self.state
    local want, instant = self:WantedAlpha()
    local f = self.Bar and self.Bar.frame
    if not f then return end
    if instant and want == 1 then
        st.target, st.fadeStart, st.alpha = 1, nil, 1
    elseif want ~= st.target then
        st.target = want
        st.fadeFrom = st.alpha
        st.fadeStart = GetTime()
    end
    if st.alpha > 0 or st.target > 0 then
        if not f:IsShown() then
            f:Show()
            self:ReadData()
            self.Bar:PaintAll(true)
        end
    end
    f:SetAlpha(st.alpha)
    self:SyncSpellEvents()
    self:Wake()
end

function SR:StepFade()
    local st = self.state
    if not st.fadeStart then return end
    local dur = max(0.01, self:DB().fadeDuration or 0.3)
    local p = min(1, (GetTime() - st.fadeStart) / dur)
    st.alpha = st.fadeFrom + (st.target - st.fadeFrom) * p
    if p >= 1 then
        st.alpha = st.target
        st.fadeStart = nil
    end
    local f = self.Bar.frame
    f:SetAlpha(st.alpha)
    if st.alpha <= 0 and st.target == 0 then
        f:Hide()
        self:SyncSpellEvents()
    end
end

function SR:Shown()
    local f = self.Bar and self.Bar.frame
    return f and f:IsShown() or false
end

-------------------------------------------------------------------------------
-- Ticker: subscribed only while something moves (speed while airborne,
-- recharges, fades, the AUTO fade delay)
-------------------------------------------------------------------------------
function SR:NeedsTick()
    if not self:IsEnabled() then return false end
    local st = self.state
    if st.fadeStart then return true end
    local db = self:DB()
    -- AUTO: waiting for the fade delay on the ground
    if db.visibility == "AUTO" and st.target == 1 and not st.gliding and st.canGlide and not self:InPreview() then
        return true
    end
    if not self:Shown() then return false end
    if self:InPreview() then return (db.charges.pulse and db.charges.recharge) and true or false end
    if st.gliding then return true end
    if self.Bar.speedSmoothing then return true end
    -- mounted on the ground: the speed display follows the ground speed
    if st.canGlide and (db.texts.speed.show or db.speed.bar) then return true end
    local d = self.data
    if SR.Recharging(d.charges) or SR.Recharging(d.sw) then return true end
    return false
end

local function OnTick()
    SR:Tick()
end

function SR:Wake()
    if self:NeedsTick() then
        if not GUI.Tick:Has(self.TICK) then GUI.Tick:Add(self.TICK, OnTick, 1 / 30) end
    else
        GUI.Tick:Remove(self.TICK)
    end
end

function SR:Tick()
    if not self:IsEnabled() or not self.Bar.frame then
        GUI.Tick:Remove(self.TICK)
        return
    end
    self:UpdateGlide()
    local want = self:WantedAlpha()
    if want ~= self.state.target then self:Evaluate() end
    self:StepFade()
    if self:Shown() then
        local now = GetTime()
        self.Bar:PaintRecharge(now)
        self.Bar:PaintSpeed()
    end
    if not self:NeedsTick() then GUI.Tick:Remove(self.TICK) end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local BASE_EVENTS = {
    "PLAYER_CAN_GLIDE_CHANGED", "PLAYER_IS_GLIDING_CHANGED", "PLAYER_MOUNT_DISPLAY_CHANGED",
    "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
}
-- fire for every spell of the game: only while the HUD is on screen
local SPELL_EVENTS = { "SPELL_UPDATE_CHARGES", "SPELL_UPDATE_COOLDOWN" }

local spellOwner = {}   -- separate owner so the spell events can come and go

-- both events come in bursts: one read + paint per frame
local spellPending, spellCD = false, false
local function FlushSpellUpdate()
    spellPending = false
    local cd = spellCD
    spellCD = false
    if SR:IsEnabled() then SR:OnSpellUpdate(cd and "SPELL_UPDATE_COOLDOWN" or "SPELL_UPDATE_CHARGES") end
end
local function QueueSpellUpdate(_, e)
    if e == "SPELL_UPDATE_COOLDOWN" then spellCD = true end
    if spellPending then return end
    spellPending = true
    C_Timer.After(0, FlushSpellUpdate)
end

function SR:SyncSpellEvents()
    local want = self:IsEnabled() and self:Shown()
    if want == self.spellEvents then return end
    self.spellEvents = want
    for _, e in ipairs(SPELL_EVENTS) do
        if want then GUI:RegisterEvent(e, spellOwner, QueueSpellUpdate)
        else GUI:UnregisterEvent(e, spellOwner) end
    end
end

function SR:OnSpellUpdate(event)
    if not self:Shown() then return end
    self:ReadData()
    self.Bar:PaintCharges()
    if event == "SPELL_UPDATE_COOLDOWN" then self.Bar:PaintAbilities() end
    self:Wake()
end

function SR:OnEvent(event)
    if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        self.state.groundedAt = GetTime()
    end
    self:UpdateGlide()
    if event == "PLAYER_CAN_GLIDE_CHANGED" or event == "PLAYER_MOUNT_DISPLAY_CHANGED" then
        self:ReadData()
        if self:Shown() then self.Bar:PaintAll() end
    end
    self:Evaluate()
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
-- every settings change (options / Edit Mode panel) lands here
function SR:Refresh()
    if not GUI.db or not self:IsEnabled() then return end
    self.Bar:Build()
    self.Bar:Layout()
    self:UpdateGlide()
    self:ReadData()
    self.Bar:PaintAll(true)
    self:Evaluate()
end

function SR:OnEnable()
    self:HookOptionsWindow()
    self.Bar:Build()
    GUI:SetMoverEnabled(self.MOVER, true)
    for _, e in ipairs(BASE_EVENTS) do GUI:RegisterEvent(e, self, "OnEvent") end
    self.state.groundedAt = GetTime()
    self.spellEvents = nil
    self:Refresh()
end

function SR:OnDisable()
    GUI.Tick:Remove(self.TICK)
    for _, e in ipairs(SPELL_EVENTS) do GUI:UnregisterEvent(e, spellOwner) end
    self.spellEvents = nil
    self.preview = false
    local st = self.state
    st.alpha, st.target, st.fadeStart = 0, 0, nil
    if self.Bar.frame then
        self.Bar.frame:SetAlpha(0)
        self.Bar.frame:Hide()
    end
    GUI:SetMoverEnabled(self.MOVER, false)
end

function SR:OnProfileChanged()
    self:Refresh()
end

GUI:On("UNLOCK_CHANGED", SR, function()
    -- the Preview switch also sits in the Edit Mode panel: drop it on leaving
    -- Edit Mode unless the options window keeps it alive
    if SR.preview and not GUI:IsUnlocked() then
        local f = GUI.Options and GUI.Options.frame
        if not (f and f:IsShown()) then SR.preview = false end
    end
    if SR:IsEnabled() then SR:Refresh() end
end)

GUI:On("THEME_CHANGED", SR, function()
    if SR:IsEnabled() then SR:Refresh() end
end)

GUI:On("PIXEL_SCALE_CHANGED", SR, function()
    if SR:IsEnabled() then SR:Refresh() end
end)

GUI:On("PROFILE_SECTION_RESET", SR, function(_, _, key)
    if key == "skyriding" and SR:IsEnabled() then SR:Refresh() end
end)

GUI:On("GUI_READY", SR, function() SR:HookOptionsWindow() end)
