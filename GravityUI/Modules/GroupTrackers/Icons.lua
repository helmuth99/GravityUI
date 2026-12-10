-------------------------------------------------------------------------------
-- GravityUI - Group Trackers: Battle Res + Bloodlust icons
--
-- Battle Res  shared combat resurrection pool (C_Spell.GetSpellCharges of
--             Rebirth, the canonical pool spell) during a key / encounter.
-- Bloodlust   Sated / Exhaustion / Temporal Displacement ... lockout of the
--             player and the running lust buff on top of it.
--
-- Secret values: charge counts go straight into SetFormattedText; colors /
-- desaturation only follow plain counts. Running timers use the game's
-- duration objects (C_Spell.GetSpellChargeDuration, C_UnitAuras.
-- GetAuraDuration -> Cooldown:SetCooldownFromDurationObject). Our own M:SS
-- text needs Lua math and is therefore only used with plain times; with
-- secret times the Cooldown frame's own countdown numbers (styled with our
-- font) show the remaining time.
-------------------------------------------------------------------------------
local _, GUI = ...
local GT = GUI:GetModule("GroupTrackers")
if not GT then return end

local U = GUI.Utils
local PlainNumber, SafeCall = GT.PlainNumber, GT.SafeCall
local issecretvalue = GT.issecretvalue
local pcall, type, ipairs, GetTime = pcall, type, ipairs, GetTime

local BREZ_SPELL = 20484        -- Rebirth: owns the shared battle res pool
local SATED = { 57723, 57724, 80354, 95809, 160455, 264689, 390435 }
local LUST = { 2825, 32182, 80353, 264667, 390386, 466904, 444257, 381301, 309658, 256740, 230935, 178207 }
local LUST_DURATION = 40
local SATED_DURATION = 600

local function SpellTexture(id, fallback)
    local t = C_Spell and C_Spell.GetSpellTexture and SafeCall(C_Spell.GetSpellTexture, id)
    if t ~= nil and not issecretvalue(t) then return t end
    return fallback
end

local function LustIcon()
    local faction = SafeCall(UnitFactionGroup, "player")
    if faction == "Alliance" then return SpellTexture(32182, 132313) end
    return SpellTexture(2825, 136012)
end

-------------------------------------------------------------------------------
-- Shared icon widget
-------------------------------------------------------------------------------
local function NewCooldown(parent)
    local cd = CreateFrame("Cooldown", nil, parent, "CooldownFrameTemplate")
    cd:SetDrawEdge(false)
    cd:SetDrawBling(false)
    cd:SetReverse(true)
    cd:SetHideCountdownNumbers(true)
    return cd
end

local function NewIcon(holder, name)
    local o = {}
    local f = CreateFrame("Frame", name, holder)
    f:SetAllPoints(holder)
    GUI:CreateBackdrop(f)
    o.frame = f
    o.icon = f:CreateTexture(nil, "ARTWORK")
    o.cd = NewCooldown(f)
    o.text = CreateFrame("Frame", nil, f)
    o.text:SetAllPoints(f)
    o.timer = o.text:CreateFontString(nil, "OVERLAY")
    o.timer:SetWordWrap(false)
    o.count = o.text:CreateFontString(nil, "OVERLAY")
    o.count:SetWordWrap(false)
    -- overlay (running lust buff on top of the lockout)
    o.over = CreateFrame("Frame", nil, f)
    o.overIcon = o.over:CreateTexture(nil, "ARTWORK")
    o.overCd = NewCooldown(o.over)
    o.overText = CreateFrame("Frame", nil, o.over)
    o.overText:SetAllPoints(o.over)
    o.overTimer = o.overText:CreateFontString(nil, "OVERLAY")
    o.overTimer:SetWordWrap(false)
    o.over:Hide()
    return o
end

local function CountdownFS(cd)
    if not cd.GetCountdownFontString then return nil end
    local ok, fs = pcall(cd.GetCountdownFontString, cd)
    if ok then return fs end
    return nil
end

local function PlaceText(fs, parent, cfg, defPoint)
    fs:ClearAllPoints()
    local p = cfg.point or defPoint or "CENTER"
    fs:SetPoint(p, parent, p, tonumber(cfg.x) or 0, tonumber(cfg.y) or 0)
    local j = p:find("LEFT") and "LEFT" or (p:find("RIGHT") and "RIGHT" or "CENTER")
    fs:SetJustifyH(j)
end

local function StyleIcon(o, db, size)
    local f = o.frame
    f:SetFrameStrata(db.strata or "MEDIUM")
    local b = db.border or {}
    local bs = U.Clamp(tonumber(b.size) or 1, 0, 4)
    GUI:SetBorderSize(f, bs)
    local bc = b.color or { 0, 0, 0, 1 }
    GUI:SetBorderColor(f, bc[1], bc[2], bc[3], bc[4] or 1)
    GUI:SetBackdropColor(f, 0, 0, 0, 1)
    local px = bs > 0 and GUI:Pixel(f) * bs or 0
    local z = U.Clamp(tonumber(db.zoom) or 0.08, 0, 0.3)
    for _, t in ipairs({ o.icon, o.overIcon }) do
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", f, "TOPLEFT", px, -px)
        t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -px, px)
        t:SetTexCoord(z, 1 - z, z, 1 - z)
    end
    for _, cd in ipairs({ o.cd, o.overCd }) do
        cd:ClearAllPoints()
        cd:SetPoint("TOPLEFT", f, "TOPLEFT", px, -px)
        cd:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -px, px)
        cd:SetDrawSwipe(db.swipe ~= false)
    end
    o.over:SetAllPoints(f)
    o.over:SetFrameLevel(o.text:GetFrameLevel() + 2)
    o.text:SetFrameLevel(o.cd:GetFrameLevel() + 2)
    o.overText:SetFrameLevel(o.overCd:GetFrameLevel() + 2)
    if size then GUI:SetMoverSize(o.mover, size, size) end
end

-- the cooldown's own numbers: used only while the times are secret
local function StyleCountdown(cd, cfg, color)
    local fs = CountdownFS(cd)
    if not fs then return end
    GT:ApplyFont(fs, cfg, nil, "OUTLINE")
    local c = color or cfg.color or { 1, 1, 1, 1 }
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
end

local function SetCountdownNumbers(cd, show)
    cd:SetHideCountdownNumbers(not show)
end

local function ArmDuration(cd, dur)
    if not dur or not cd.SetCooldownFromDurationObject then return false end
    return pcall(cd.SetCooldownFromDurationObject, cd, dur, true) and true or false
end

-------------------------------------------------------------------------------
-- Ticker (plain timer texts + 1 s data poll), shared by both icons
-------------------------------------------------------------------------------
local BR, BL = { key = "battleRes" }, { key = "bloodlust" }
BR.MOVER, BL.MOVER = "GT_BattleRes", "GT_Bloodlust"
GT.BattleRes, GT.Bloodlust = BR, BL
-- WoW Forever has no battle res pool and no Bloodlust / Sated: the parts stay
-- unregistered there (no frames, no events), their settings are kept
if GT:PartSupported("battleRes") then GT:AddPart(BR) end
if GT:PartSupported("bloodlust") then GT:AddPart(BL) end

local pollAcc = 0
local PARTS = { BR, BL }
local function OnTick(elapsed)
    pollAcc = pollAcc + (elapsed or 0)
    local poll = pollAcc >= 1
    if poll then pollAcc = 0 end
    for _, p in ipairs(PARTS) do
        if p.shown then
            if poll and not p.previewing then p:Poll() else p:PaintTimers() end
        end
    end
end

local function SyncTick()
    if GT:IsEnabled() and (BR.shown or BL.shown) then
        if not GUI.Tick:Has(GT.TICK_ICONS) then GUI.Tick:Add(GT.TICK_ICONS, OnTick, 0.2) end
    else
        GUI.Tick:Remove(GT.TICK_ICONS)
    end
end

-------------------------------------------------------------------------------
-- Battle Res
-------------------------------------------------------------------------------
local function BRDB() return GT:DB().battleRes end

function BR:Build()
    if self.holder then return end
    local db = BRDB()
    local s = U.Clamp(tonumber(db.size) or 36, 12, 128)
    self.holder = GUI:CreateMover(self.MOVER, "Battle Res", s, s, { "CENTER", "CENTER", -40, 140 })
    if GT.EditTabsFor then GUI:SetMoverSettings(self.MOVER, GT:EditTabsFor("battleRes")) end
    self.o = NewIcon(self.holder, "GravityUI_GroupTrackers_BattleRes")
    self.o.mover = self.MOVER
    self.o.icon:SetTexture(SpellTexture(BREZ_SPELL, 136080))
end

-- d = { cur (maybe secret), curPlain, max, start, dur, rate } | { unknown = true } | nil
-- (the live table is reused between reads)
local BR_UNKNOWN = { unknown = true }
function BR:Read()
    self.data = nil
    if not (C_Spell and C_Spell.GetSpellCharges) then return end
    local ok, info = pcall(C_Spell.GetSpellCharges, BREZ_SPELL)
    if not ok then return end
    if issecretvalue(info) then self.data = BR_UNKNOWN return end
    if info == nil or type(info) ~= "table" then return end
    local d = self.live
    if not d then d = {} self.live = d end
    d.cur = info.currentCharges
    d.curPlain = PlainNumber(info.currentCharges)
    d.max = PlainNumber(info.maxCharges)
    d.start = PlainNumber(info.cooldownStartTime)
    d.dur = PlainNumber(info.cooldownDuration)
    d.rate = PlainNumber(info.chargeModRate) or 1
    if d.rate <= 0 then d.rate = 1 end
    self.data = d
end

function BR:Poll()
    self:Read()
    self:Paint()
end

local function BRRecharging(d)
    if not d or not d.curPlain or not d.max then return false end
    return d.curPlain < d.max and d.start ~= nil and d.dur ~= nil and d.dur > 0
end

function BR:PaintTimers()
    local db, o, d = BRDB(), self.o, self.data
    if not o then return end
    if d and d.curPlain and db.timer.show and BRRecharging(d) then
        o.timer:SetText(GT.FormatTime(d.start + d.dur / d.rate - GetTime()))
    else
        o.timer:SetText("")
    end
end

-- last painted plain state: Paint re-arms the cooldown only when it changed
-- (secret / unknown counts always repaint)
local brPainted = { valid = false }
local function BRUnchanged(d, previewing)
    local p = brPainted
    if not d or d.unknown or not d.curPlain then p.valid = false return false end
    local same = p.valid and p.previewing == previewing and p.curPlain == d.curPlain and p.max == d.max
        and p.start == d.start and p.dur == d.dur and p.rate == d.rate
    p.valid, p.previewing = true, previewing
    p.curPlain, p.max, p.start, p.dur, p.rate = d.curPlain, d.max, d.start, d.dur, d.rate
    return same
end

function BR:Paint()
    local db, o, d = BRDB(), self.o, self.data
    if not o then return end
    if BRUnchanged(d, self.previewing and true or false) then
        self:PaintTimers()
        return
    end
    local cc = db.count.color or { 1, 1, 1, 1 }
    o.count:SetShown(db.count.show and true or false)
    o.icon:SetDesaturated(false)
    o.cd:Clear()
    SetCountdownNumbers(o.cd, false)
    if not d then
        o.count:SetText("-")
        o.count:SetTextColor(cc[1], cc[2], cc[3], cc[4] or 1)
        o.timer:SetText("")
        return
    end
    if d.curPlain then
        o.count:SetFormattedText("%d", d.curPlain)
        local empty = d.curPlain <= 0
        local c = empty and (db.count.emptyColor or { 1, 0.2, 0.2, 1 }) or cc
        o.count:SetTextColor(c[1], c[2], c[3], c[4] or 1)
        o.icon:SetDesaturated(empty and db.desaturateEmpty and true or false)
        if BRRecharging(d) then
            local dur = (not self.previewing) and C_Spell.GetSpellChargeDuration
                and SafeCall(C_Spell.GetSpellChargeDuration, BREZ_SPELL)
            if not ArmDuration(o.cd, dur) then o.cd:SetCooldown(d.start, d.dur, d.rate) end
        end
        self:PaintTimers()
        return
    end
    -- secret count / times: engine-side display only
    if d.unknown then
        o.count:SetText("")
    elseif not pcall(o.count.SetFormattedText, o.count, "%d", d.cur) then
        o.count:SetText("")
    end
    o.count:SetTextColor(cc[1], cc[2], cc[3], cc[4] or 1)
    o.timer:SetText("")
    local dur = C_Spell.GetSpellChargeDuration and SafeCall(C_Spell.GetSpellChargeDuration, BREZ_SPELL)
    if ArmDuration(o.cd, dur) then SetCountdownNumbers(o.cd, db.timer.show and true or false) end
end

function BR:Refresh()
    local db = BRDB()
    local enabled = db.enabled and GT:IsEnabled()
    if not self.holder then
        if not enabled then return end
        self:Build()
    end
    GUI:SetMoverEnabled(self.MOVER, enabled and true or false)
    local o = self.o
    local s = U.Clamp(tonumber(db.size) or 36, 12, 128)
    StyleIcon(o, db, s)
    GT:ApplyFont(o.timer, db.timer, nil, "OUTLINE")
    GT:ApplyFont(o.count, db.count, nil, "OUTLINE")
    local tc = db.timer.color or { 1, 0.82, 0, 1 }
    o.timer:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1)
    PlaceText(o.timer, o.text, db.timer, "CENTER")
    PlaceText(o.count, o.text, db.count, "BOTTOMRIGHT")
    o.timer:SetShown(db.timer.show and true or false)
    StyleCountdown(o.cd, db.timer)

    local preview = enabled and GT:InPreview()
    self.previewing = preview
    brPainted.valid = false              -- settings may have changed: full paint
    local show
    if preview then
        show = not GUI:IsMoverFiltered(self.MOVER)
        local now = GetTime()
        self.fake = self.fake or { cur = 2, curPlain = 2, max = 3, start = now - 75, dur = 300, rate = 1 }
        if self.fake.start + self.fake.dur <= now then self.fake.start = now - 75 end
        self.data = self.fake
    else
        self.fake = nil
        show = enabled and GT:ContextAllows(db.visibility)
        if show then self:Read() end
    end
    o.frame:SetShown(show and true or false)
    self.shown = show and true or false
    if show then self:Paint() end
    self:SyncEvents()
    SyncTick()
end

local chargesOwner = {}
-- coalesced: SPELL_UPDATE_CHARGES fires for every charge spell of the player
local chargesQueued = false
local function FlushCharges()
    chargesQueued = false
    if BR.shown and not BR.previewing then BR:Read() BR:Paint() end
end
local function OnCharges()
    if chargesQueued or not BR.shown or BR.previewing then return end
    chargesQueued = true
    C_Timer.After(0, FlushCharges)
end

function BR:SyncEvents()
    local want = self.shown and not self.previewing and GT:IsEnabled()
    if want == self.events then return end
    self.events = want
    if want then
        GUI:RegisterEvent("SPELL_UPDATE_CHARGES", chargesOwner, OnCharges)
    else
        GUI:UnregisterEvent("SPELL_UPDATE_CHARGES", chargesOwner)
    end
end

local BR_REFRESH = {
    PLAYER_ENTERING_WORLD = true, ZONE_CHANGED_NEW_AREA = true, CHALLENGE_MODE_START = true,
    CHALLENGE_MODE_COMPLETED = true, CHALLENGE_MODE_RESET = true, ENCOUNTER_START = true, ENCOUNTER_END = true,
}

-- pull / kill: no restyle in the pull frame, only data + paint (deferred);
-- a visibility or preview change still takes the full refresh
local ENCOUNTER = { ENCOUNTER_START = true, ENCOUNTER_END = true }
local brEncounterQueued = false
local function FlushBREncounter()
    brEncounterQueued = false
    if not BR.holder then return end
    local db = BRDB()
    local enabled = db.enabled and GT:IsEnabled()
    local preview = (enabled and GT:InPreview()) and true or false
    if preview ~= (BR.previewing and true or false) then BR:Refresh() return end
    if preview then return end
    local show = (enabled and GT:ContextAllows(db.visibility)) and true or false
    if show ~= (BR.shown and true or false) then BR:Refresh() return end
    if show then BR:Read() BR:Paint() end
end

function BR:OnEvent(event)
    if ENCOUNTER[event] then
        if not brEncounterQueued then
            brEncounterQueued = true
            C_Timer.After(0.1, FlushBREncounter)
        end
    elseif BR_REFRESH[event] then
        self:Refresh()
    end
end

function BR:Enable()
    if BRDB().enabled then self:Build() end
end

function BR:Disable()
    self.shown, self.previewing = false, false
    self:SyncEvents()
    if self.o then self.o.frame:Hide() end
    if self.holder then GUI:SetMoverEnabled(self.MOVER, false) end
end

-------------------------------------------------------------------------------
-- Bloodlust
-------------------------------------------------------------------------------
local function BLDB() return GT:DB().bloodlust end

-- first present aura of the list: plain aura table, { secret = true } or nil
local function FindPlayerAura(list)
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return nil end
    for _, id in ipairs(list) do
        local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
        if ok then
            if issecretvalue(a) then return { secret = true }, id end
            if a ~= nil and type(a) == "table" then return a, id end
        end
    end
    return nil
end

local function AuraTimes(a)
    if a.secret then return nil end
    return PlainNumber(a.expirationTime), PlainNumber(a.duration), a.auraInstanceID
end

function BL:Build()
    if self.holder then return end
    local db = BLDB()
    local s = U.Clamp(tonumber(db.size) or 36, 12, 128)
    self.holder = GUI:CreateMover(self.MOVER, "Bloodlust", s, s, { "CENTER", "CENTER", 40, 140 })
    if GT.EditTabsFor then GUI:SetMoverSettings(self.MOVER, GT:EditTabsFor("bloodlust")) end
    self.o = NewIcon(self.holder, "GravityUI_GroupTrackers_Bloodlust")
    self.o.mover = self.MOVER
end

-- d = { sated, satedID, exp, dur, aid, buff, buffID, bexp, bdur, baid }
-- (the live table is reused between reads)
function BL:Read()
    local d = self.live
    if d then wipe(d) else d = {} self.live = d end
    local a, id = FindPlayerAura(SATED)
    if a then
        d.sated, d.satedID = true, id
        d.exp, d.dur, d.aid = AuraTimes(a)
    end
    local b, bid = FindPlayerAura(LUST)
    if b then
        d.buff, d.buffID = true, bid
        d.bexp, d.bdur, d.baid = AuraTimes(b)
    end
    -- buff timer fallback (when the buff itself cannot be read), plain math only:
    --   plain lockout times: the lockout started together with the buff
    --   secret lockout times: rising edge of the lockout = lust was just cast
    local now = GetTime()
    -- lockout timer fallback with secret times: every lockout runs 10 min, so
    -- a lockout seen appearing in this session gives a plain end time
    if not d.sated then
        self.satedGuess = nil
    elseif not d.exp then
        if self.wasSated == false and now >= (self.zoneGuard or 0) then self.satedGuess = now + SATED_DURATION end
        if self.satedGuess and self.satedGuess > now then
            d.exp, d.dur, d.guess = self.satedGuess, SATED_DURATION, true
        end
    end
    if not d.sated then
        self.buffUntil = nil
    elseif d.exp and d.dur and d.dur > 0 and not d.guess then
        local untilT = d.exp - d.dur + LUST_DURATION
        self.buffUntil = (untilT > now) and untilT or nil
    elseif self.wasSated == false and now >= (self.zoneGuard or 0) then
        self.buffUntil = now + LUST_DURATION
    end
    -- the buff ends with death: no fallback timer until it would have run out
    if self.buffUntil and self.suppressUntil and now < self.suppressUntil then self.buffUntil = nil end
    self.wasSated = d.sated or false
    self.data = d
end

local function AuraDuration(aid)
    if aid == nil or not (C_UnitAuras and C_UnitAuras.GetAuraDuration) then return nil end
    return SafeCall(C_UnitAuras.GetAuraDuration, "player", aid)
end

function BL:BuffActive()
    local d = self.data
    if not d or self.previewing then return false end
    if d.buff then return true end
    return self.buffUntil ~= nil and self.buffUntil > GetTime()
end

function BL:PaintTimers()
    local db, o, d = BLDB(), self.o, self.data
    if not o or not d then return end
    local now = GetTime()
    if d.sated and d.exp and db.timer.show then
        o.timer:SetText(GT.FormatTime(d.exp - now))
    else
        o.timer:SetText("")
    end
    if o.over:IsShown() then
        local untilT = (d.buff and d.bexp) or ((not d.buff) and self.buffUntil) or nil
        if untilT and db.timer.show then
            o.overTimer:SetText(GT.FormatTime(untilT - now))
        else
            o.overTimer:SetText("")
        end
        if not d.buff and self.buffUntil and self.buffUntil <= now then
            self.buffUntil = nil
            o.over:Hide()
        end
    end
end

-- last painted state: Paint re-arms the cooldowns / textures only when it
-- changed; secret fields (aura instance ids) always repaint
local BL_KEYS = { "sated", "satedID", "exp", "dur", "aid", "guess", "buff", "buffID", "bexp", "bdur", "baid" }
local blPainted = { valid = false }
local function BLUnchanged(self, d, overOn)
    local p = blPainted
    local previewing = self.previewing and true or false
    local same = p.valid and p.overOn == overOn and p.previewing == previewing and p.buffUntil == self.buffUntil
    p.valid, p.overOn, p.previewing, p.buffUntil = true, overOn, previewing, self.buffUntil
    for _, k in ipairs(BL_KEYS) do
        local v, old = d[k], p[k]
        if same and (issecretvalue(v) or issecretvalue(old) or v ~= old) then same = false end
        p[k] = v
    end
    return same
end

function BL:Paint()
    local db, o, d = BLDB(), self.o, self.data
    if not o or not d then return end
    local overOn = db.showBuff and self:BuffActive() and true or false
    if BLUnchanged(self, d, overOn) then
        self:PaintTimers()
        return
    end
    o.count:Hide()
    o.cd:Clear()
    SetCountdownNumbers(o.cd, false)
    if d.sated then
        o.icon:SetTexture(SpellTexture(d.satedID, 136090))
        if d.exp and d.dur and d.dur > 0 then
            local dur = (not self.previewing and not d.guess) and AuraDuration(d.aid)
            if not ArmDuration(o.cd, dur) then o.cd:SetCooldown(d.exp - d.dur, d.dur) end
        else
            if ArmDuration(o.cd, AuraDuration(d.aid)) then SetCountdownNumbers(o.cd, db.timer.show and true or false) end
        end
    else
        o.icon:SetTexture(LustIcon())
        o.timer:SetText("")
    end

    -- running lust buff on top
    o.over:SetShown(overOn)
    o.overCd:Clear()
    SetCountdownNumbers(o.overCd, false)
    if overOn then
        o.overIcon:SetTexture(d.buffID and SpellTexture(d.buffID, LustIcon()) or LustIcon())
        if d.buff then
            if d.bexp and d.bdur and d.bdur > 0 then
                if not ArmDuration(o.overCd, AuraDuration(d.baid)) then o.overCd:SetCooldown(d.bexp - d.bdur, d.bdur) end
            elseif ArmDuration(o.overCd, AuraDuration(d.baid)) then
                SetCountdownNumbers(o.overCd, db.timer.show and true or false)
            end
        elseif self.buffUntil then
            o.overCd:SetCooldown(self.buffUntil - LUST_DURATION, LUST_DURATION)
        end
    end
    self:PaintTimers()
end

function BL:Poll() self:Update() end

function BL:Wanted(db, d)
    if not GT:ContextAllows(db.visibility) then return false end
    if not d then return false end
    return d.sated or (db.showBuff and self:BuffActive()) or db.showReady or false
end

function BL:Refresh()
    local db = BLDB()
    local enabled = db.enabled and GT:IsEnabled()
    if not self.holder then
        if not enabled then return end
        self:Build()
    end
    GUI:SetMoverEnabled(self.MOVER, enabled and true or false)
    local o = self.o
    local s = U.Clamp(tonumber(db.size) or 36, 12, 128)
    StyleIcon(o, db, s)
    GT:ApplyFont(o.timer, db.timer, nil, "OUTLINE")
    GT:ApplyFont(o.overTimer, db.timer, nil, "OUTLINE")
    local tc = db.timer.color or { 1, 0.2, 0.2, 1 }
    o.timer:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1)
    local bc = db.buffColor or { 1, 0.9, 0.2, 1 }
    o.overTimer:SetTextColor(bc[1], bc[2], bc[3], bc[4] or 1)
    PlaceText(o.timer, o.text, db.timer, "CENTER")
    PlaceText(o.overTimer, o.overText, db.timer, "CENTER")
    o.timer:SetShown(db.timer.show and true or false)
    o.overTimer:SetShown(db.timer.show and true or false)
    StyleCountdown(o.cd, db.timer)
    StyleCountdown(o.overCd, db.timer, bc)

    blPainted.valid = false              -- settings may have changed: full paint
    self:Update()
    self:SyncEvents()
end

-- data + visibility + paint (no restyle; also used by UNIT_AURA)
function BL:Update()
    if not self.o then return end
    local db = BLDB()
    local enabled = db.enabled and GT:IsEnabled()
    local preview = enabled and GT:InPreview()
    self.previewing = preview
    local show
    if preview then
        show = not GUI:IsMoverFiltered(self.MOVER)
        local now = GetTime()
        self.fake = self.fake or { sated = true, satedID = 57724, exp = now + 330, dur = 600 }
        if self.fake.exp <= now then self.fake.exp = now + 330 end
        self.data = self.fake
    else
        if self.fake then self.fake, self.buffUntil = nil, nil end
        -- context first: no aura reads while the icon cannot show anyway
        local ctx = enabled and GT:ContextAllows(db.visibility)
        if ctx then
            self:Read()
        else
            self.wasSated = nil      -- unknown: no "just cast" edge from a stale state
        end
        show = ctx and self:Wanted(db, self.data)
    end
    self.o.frame:SetShown(show and true or false)
    if show and not self.shown then blPainted.valid = false end
    self.shown = show and true or false
    if show then self:Paint() end
    SyncTick()
end

local auraOwner = {}
local auraQueued = false
local function FlushAura()
    auraQueued = false
    if BL.events and not BL.previewing then BL:Update() end
end

-- only additions / removals can change the lockout or the lust buff; pure
-- updatedAuraInstanceIDs payloads (stacks / refreshes of other auras) are
-- skipped. No payload or a secret field: read.
local function AuraRelevant(info)
    if info == nil or issecretvalue(info) or type(info) ~= "table" then return true end
    local full, added, removed = info.isFullUpdate, info.addedAuras, info.removedAuraInstanceIDs
    if issecretvalue(full) or issecretvalue(added) or issecretvalue(removed) then return true end
    if full or added ~= nil or removed ~= nil then return true end
    return info.updatedAuraInstanceIDs == nil      -- empty payload: unknown, read
end

local function OnPlayerAura(_, _, _, info)
    if BL.previewing or auraQueued then return end
    if not AuraRelevant(info) then return end
    auraQueued = true
    C_Timer.After(0.1, FlushAura)
end

function BL:SyncEvents()
    local want = BLDB().enabled and GT:IsEnabled() and true or false
    if want == self.events then return end
    self.events = want
    if want then
        -- coalesced: bursts of player aura updates (combat) -> one read
        GUI:RegisterUnitEvent("UNIT_AURA", auraOwner, OnPlayerAura, "player")
    else
        GUI:UnregisterUnitEvent("UNIT_AURA", auraOwner)
    end
end

local blEncounterQueued = false
local function FlushBLEncounter()
    blEncounterQueued = false
    BL:Update()
end

function BL:OnEvent(event)
    if event == "PLAYER_ENTERING_WORLD" then
        -- a lockout found right after a loading screen is no fresh cast
        self.zoneGuard = GetTime() + 1.5
        local a = FindPlayerAura(SATED)
        self.wasSated = a ~= nil
        self:Refresh()
    elseif event == "PLAYER_DEAD" then
        if self.buffUntil then self.suppressUntil = self.buffUntil + 0.5 end
        self.buffUntil = nil
        self:Refresh()
    elseif ENCOUNTER[event] then
        -- data + visibility + paint only (no restyle in the pull frame)
        if not blEncounterQueued then
            blEncounterQueued = true
            C_Timer.After(0.1, FlushBLEncounter)
        end
    elseif BR_REFRESH[event] then
        self:Refresh()
    end
end

function BL:Enable()
    if BLDB().enabled then self:Build() end
end

function BL:Disable()
    self.shown, self.previewing = false, false
    self.events = nil
    GUI:UnregisterUnitEvent("UNIT_AURA", auraOwner)
    if self.o then self.o.frame:Hide() end
    if self.holder then GUI:SetMoverEnabled(self.MOVER, false) end
end

-------------------------------------------------------------------------------
-- Edit Mode "Elements" list: switch the icons on / off there (also while
-- they are off)
-------------------------------------------------------------------------------
if GUI.RegisterOptionalMover then
    -- WoW Forever: no battle res / bloodlust trackers (not listed)
    local function Optional(part, key, label, tab, desc, ref)
        if not GT:PartSupported(key) then return end
        GUI:RegisterOptionalMover({
            key = part.MOVER, label = label, category = "Group Trackers",
            desc = desc, page = "grouptrackers", tab = tab,
            isEnabled = function() return GUI.db and ref().enabled and true or false end,
            setEnabled = function(on)
                ref().enabled = on and true or false
                GT:Refresh()
            end,
            isAvailable = function()
                if not GT:IsEnabled() then return false, "Module Group Trackers is off" end
                return true
            end,
        })
    end
    Optional(BR, "battleRes", "Battle Res", "battleres", "Shared battle res charges and the recharge timer.", BRDB)
    Optional(BL, "bloodlust", "Bloodlust", "bloodlust", "Bloodlust / Heroism buff and the Sated debuff.", BLDB)
end
