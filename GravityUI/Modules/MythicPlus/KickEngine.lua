-------------------------------------------------------------------------------
-- GravityUI - Mythic+: Kick Tracker engine
--
-- Midnight gives addons no combat log and, inside dungeons, no casts of other
-- group members. What remains readable:
--   * UNIT_SPELLCAST_INTERRUPTED / CHANNEL_STOP / EMPOWER_STOP on enemy
--     nameplates: "this mob was interrupted" (the interrupter is a secret)
--   * Blizzard's damage meter, Interrupts type (C_DamageMeter): per source a
--     list of the enemy spells it interrupted (the list LENGTH is plain), the
--     interrupt count (secret in combat) and per-row class (+ spec icon)
--   * your own UNIT_SPELLCAST_SUCCEEDED (player / pet)
-- A meter update is paired with the plate stop(s) of the same moment and
-- attributed only when it is certain:
--   cast       your own interrupt cast < 1 s earlier
--   breakdown  exactly one member's interrupted-spell list grew by one
--   reorder    exactly one row moved up and only one member can own it
--   repeat     the stopped spell is known to be in only one member's list
-- Several lists growing at once = several kicks (cooldowns start, no plate);
-- a list growing by more than one or several plates at once = a mass
-- interrupt / grip (no kick). Everything else stays unattributed: those
-- updates are sent as "gate" packets with every possible member's secret
-- count before / after, and the displays let a StatusBar decide on screen
-- who it was (only the member whose count rose becomes visible) - Lua never
-- compares a secret.
-- Requires Blizzard's damage meter to be enabled for other members' kicks.
-------------------------------------------------------------------------------
local _, GUI = ...
local MP = GUI:GetModule("MythicPlus")
if not MP or not MP.KD then return end

local KD = MP.KD
local Secret, PlainNumber, PlainString, Bool = MP.Secret, MP.PlainNumber, MP.PlainString, MP.Bool

local KE = { members = {}, subs = {}, pending = {}, cache = {} }
MP.KE = KE

KE.GROUP = { "player", "party1", "party2", "party3", "party4" }
local GROUP = KE.GROUP
local PET = { player = "pet", party1 = "partypet1", party2 = "partypet2", party3 = "partypet3", party4 = "partypet4" }

local PAIR_WINDOW = 0.25    -- plate stop <-> meter update
local CAST_WINDOW = 1.0     -- own cast <-> meter update
local SLACK = 1.5           -- modeled cooldowns are not exact

local DMT = Enum and Enum.DamageMeterType or {}
local DMS = Enum and Enum.DamageMeterSessionType or {}
local TYPE_INT = DMT.Interrupts or 5
local TYPE_DMG = DMT.DamageDone or 0
local TYPE_HEAL = DMT.HealingDone or 2
local S_CURRENT = DMS.Current or 1
local S_OVERALL = DMS.Overall or 0

-------------------------------------------------------------------------------
-- Subscriptions (the engine only listens while a display wants it)
-------------------------------------------------------------------------------
function KE:Dispatch(name, ...)
    for _, h in pairs(self.subs) do
        local fn = h[name]
        if fn then
            local ok, err = pcall(fn, ...)
            if not ok then geterrorhandler()(err) end
        end
    end
end

function KE:Subscribe(owner, handlers)
    self.subs[owner] = handlers
    if not self.running then self:Start() end
end

function KE:Unsubscribe(owner)
    self.subs[owner] = nil
    if self.running and not next(self.subs) then self:Stop() end
end

-------------------------------------------------------------------------------
-- Members
-------------------------------------------------------------------------------
local function NewMember(unit, guid)
    return { unit = unit, guid = guid, known = {}, holes = 0, lo = 0, hi = 0 }
end

function KE:Member(unit) return self.members[unit] end

-- start, duration of a running cooldown (nil = ready)
function KE:Cooldown(unit)
    local m = self.members[unit]
    if not (m and m.readyAt) then return nil end
    if GetTime() >= m.readyAt then return nil end
    return m.downAt, m.downFor
end

function KE:KickDuration(unit)
    local m = self.members[unit]
    return m and (m.landed or m.cd) or nil
end

local function SpecIcon(specID)
    if not (specID and GetSpecializationInfoByID) then return nil end
    local _, _, _, icon = GetSpecializationInfoByID(specID)
    return PlainNumber(icon)
end

function KE:UpdateKick(m)
    local kick = KD.Choose(m.class, m.specID, m.talents, m.demon, m.role)
    m.kick = kick
    if kick then
        m.cd, m.landed, m.minCd = KD.Cooldowns(kick, m.specID, m.talents)
    else
        m.cd, m.landed, m.minCd = nil, nil, nil
    end
    m.specIcon = SpecIcon(m.specID) or m.specIcon
end

local function CurrentSpecID()
    local idx
    if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then idx = C_SpecializationInfo.GetSpecialization()
    elseif GetSpecialization then idx = GetSpecialization() end
    idx = PlainNumber(idx)
    if not idx then return nil end
    local id
    if C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo then id = C_SpecializationInfo.GetSpecializationInfo(idx)
    elseif GetSpecializationInfo then id = GetSpecializationInfo(idx) end
    return PlainNumber(id)
end

function KE:ReadSelf(m)
    m.specID = CurrentSpecID() or m.specID
    m.specSrc = "self"
    local t = {}
    for id in pairs(KD.WATCHED) do
        if IsPlayerSpell and Bool(IsPlayerSpell(id)) then t[id] = true end
    end
    m.talents = t
end

function KE:ReadDemon(m)
    if m.class ~= "WARLOCK" then m.demon, m.demonGUID = nil, nil return end
    local pet = PET[m.unit]
    local guid = pet and UnitExists(pet) and PlainString(UnitGUID(pet)) or nil
    m.demonGUID = guid
    m.demon = guid and KD.DEMON[KD.NpcID(guid) or 0] or nil
end

function KE:SyncRoster()
    self.rosterQueued = false
    local changed = false
    for _, unit in ipairs(GROUP) do
        local exists = UnitExists(unit) and (unit == "player" or Bool(UnitIsPlayer(unit)))
        if exists then
            local guid = PlainString(UnitGUID(unit))
            local m = self.members[unit]
            if not m or (guid and m.guid ~= guid) then
                m = NewMember(unit, guid)
                self.members[unit] = m
                changed = true
            end
            local _, class, classID = UnitClass(unit)
            m.class = PlainString(class) or m.class
            m.classID = PlainNumber(classID) or m.classID
            local role = PlainString(UnitGroupRolesAssigned(unit))
            if role and role ~= "NONE" then m.role = role end
            m.name = PlainString(UnitName(unit)) or m.name
            if unit == "player" then
                self:ReadSelf(m)
            elseif m.guid and self.cache[m.guid] then
                local c = self.cache[m.guid]
                m.specID, m.talents, m.specSrc, m.readAt = c.specID, c.talents, "inspect", c.at
            end
            self:ReadDemon(m)
            self:UpdateKick(m)
        elseif self.members[unit] then
            self.members[unit] = nil
            changed = true
        end
    end
    self:Dispatch("roster", GetTime(), changed)
    self:InspectNext()
end

function KE:QueueRoster()
    if self.rosterQueued then return end
    self.rosterQueued = true
    C_Timer.After(0, function() KE:SyncRoster() end)
end

-------------------------------------------------------------------------------
-- Inspect (one member at a time, out of combat, never while the inspect
-- window is open)
-------------------------------------------------------------------------------
local function Restricted(kind)
    local R = C_RestrictedActions
    local E = Enum and Enum.AddOnRestrictionType
    if not (R and R.IsAddOnRestrictionActive and E and E[kind]) then return false end
    local ok, v = pcall(R.IsAddOnRestrictionActive, E[kind])
    return ok and Bool(v) or false
end

local function InspectWindowOpen()
    local f = _G.InspectFrame
    return f and f.IsShown and f:IsShown() or false
end

local function ReadInspectTalents()
    if not (C_Traits and C_Traits.GetConfigInfo) then return nil end
    local cfg = Constants and Constants.TraitConsts and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID or -1
    local ok, res = pcall(function()
        local info = C_Traits.GetConfigInfo(cfg)
        if not (info and info.treeIDs) then return nil end
        local out, any = {}, false
        for _, tree in ipairs(info.treeIDs) do
            for _, node in ipairs(C_Traits.GetTreeNodes(tree) or {}) do
                local n = C_Traits.GetNodeInfo(cfg, node)
                local rank = n and PlainNumber(n.activeRank)
                if rank and rank > 0 then
                    any = true
                    local entryID = n.activeEntry and PlainNumber(n.activeEntry.entryID)
                    local e = entryID and C_Traits.GetEntryInfo(cfg, entryID)
                    local def = e and e.definitionID and C_Traits.GetDefinitionInfo(e.definitionID)
                    local sid = def and PlainNumber(def.spellID)
                    if sid and KD.WATCHED[sid] then out[sid] = true end
                end
            end
        end
        return any and out or nil
    end)
    return ok and res or nil
end

-- shared with GroupTrackers' healer inspect queue: one NotifyInspect at a time
local function InspectBusy()
    return GUI.inspectOwner ~= nil and GUI.inspectOwner ~= "KickEngine" and GetTime() < (GUI.inspectUntil or 0)
end

function KE:InspectNext()
    if self.inspecting or not self.running then return end
    if InCombatLockdown() or Restricted("ChallengeMode") or InspectWindowOpen() then return end
    if not (NotifyInspect and CanInspect) then return end
    if InspectBusy() then
        if not self.inspectRetry then
            self.inspectRetry = true
            C_Timer.After(1, function() KE.inspectRetry = false; KE:InspectNext() end)
        end
        return
    end
    local now = GetTime()
    for _, unit in ipairs(GROUP) do
        local m = self.members[unit]
        if m and unit ~= "player" and m.guid and (not m.talents or m.stale) and (m.tries or 0) < 3
            and (not m.nextTry or now >= m.nextTry) and Bool(CanInspect(unit)) then
            m.tries = (m.tries or 0) + 1
            local req = { unit = unit, guid = m.guid, at = now }
            self.inspecting = req
            GUI.inspectOwner, GUI.inspectUntil = "KickEngine", now + 3
            NotifyInspect(unit)
            C_Timer.After(3, function()
                if KE.inspecting == req then
                    KE.inspecting = nil
                    if GUI.inspectOwner == "KickEngine" then GUI.inspectOwner = nil end
                    m.nextTry = GetTime() + 10
                    KE:InspectNext()
                end
            end)
            return
        end
    end
end

function KE:INSPECT_READY(guid)
    local req = self.inspecting
    if not req or PlainString(guid) ~= req.guid then return end
    self.inspecting = nil
    if GUI.inspectOwner == "KickEngine" then GUI.inspectOwner = nil end
    local m = self.members[req.unit]
    if m and m.guid == req.guid then
        local getSpec = GetInspectSpecialization or (C_SpecializationInfo and C_SpecializationInfo.GetInspectSpecialization)
        local spec = getSpec and PlainNumber(getSpec(req.unit))
        if spec and spec > 0 then m.specID, m.specSrc = spec, "inspect" end
        local talents = ReadInspectTalents()
        if talents then m.talents = talents end
        m.readAt, m.stale, m.tries = GetTime(), nil, 0
        self.cache[m.guid] = { specID = m.specID, talents = m.talents, at = m.readAt }
        self:UpdateKick(m)
        self:Dispatch("roster", GetTime(), true)
    end
    if ClearInspectPlayer and not InspectWindowOpen() then ClearInspectPlayer() end
    C_Timer.After(0.5, function() KE:InspectNext() end)
end

-- spec icons of the meter rows -> specs (out of combat)
local iconSpec = {}
local function SpecFromIcon(classID, icon)
    if not (classID and icon and GetNumSpecializationsForClassID and GetSpecializationInfoForClassID) then return nil end
    local map = iconSpec[classID]
    if not map then
        map = {}
        for i = 1, GetNumSpecializationsForClassID(classID) or 0 do
            local id, _, _, ic = GetSpecializationInfoForClassID(classID, i)
            if id and ic then map[ic] = id end
        end
        iconSpec[classID] = map
    end
    return map[icon]
end

-- one session's rows -> member specs (hoisted: no closure per session; the
-- flag lives outside so updates before an error still count)
local METER_KINDS = { TYPE_DMG, TYPE_HEAL, TYPE_INT }
local METER_SESSIONS = { S_OVERALL, S_CURRENT }
local learnChanged = false
local function LearnFromSources(sources, byGuid)
    for _, src in ipairs(sources) do
        local guid = PlainString(src.sourceGUID)
        local m = guid and byGuid[guid]
        if m and not m.specID then
            local spec = SpecFromIcon(m.classID, PlainNumber(src.specIconID))
            if spec then
                m.specID, m.specSrc = spec, "meter"
                KE:UpdateKick(m)
                learnChanged = true
            end
        end
    end
end

function KE:LearnSpecsFromMeter()
    if not (C_DamageMeter and C_DamageMeter.GetCombatSessionFromType) then return end
    local byGuid = {}
    for _, m in pairs(self.members) do if m.guid then byGuid[m.guid] = m end end
    learnChanged = false
    for _, kind in ipairs(METER_KINDS) do
        for _, st in ipairs(METER_SESSIONS) do
            local ok, s = pcall(C_DamageMeter.GetCombatSessionFromType, st, kind)
            if ok and type(s) == "table" and type(s.combatSources) == "table" then
                pcall(LearnFromSources, s.combatSources, byGuid)
            end
        end
    end
    if learnChanged then self:Dispatch("roster", GetTime(), true) end
end

-------------------------------------------------------------------------------
-- Cooldown model
-------------------------------------------------------------------------------
function KE:OnCooldown(m, now)
    local ready = m.elimAt or m.readyAt
    return ready and (ready - SLACK) > now or false
end

function KE:StartCD(m, start, dur)
    if not (m and dur) then return end
    m.downAt, m.downFor, m.readyAt = start, dur, start + dur
    -- ruling members out: unread talents = the shortest possible cooldown
    m.elimAt = start + ((m.talents or not m.minCd) and dur or math.min(dur, m.minCd))
    self:Dispatch("cooldown", m.unit, start, dur)
    local ready = m.readyAt
    C_Timer.After(math.max(0, ready - GetTime()) + 0.05, function()
        if m.readyAt == ready and KE.members[m.unit] == m then
            KE:Dispatch("cooldown", m.unit, nil, nil)
        end
    end)
end

function KE:ClearCooldowns()
    for _, m in pairs(self.members) do
        m.downAt, m.downFor, m.readyAt, m.elimAt = nil, nil, nil, nil
        self:Dispatch("cooldown", m.unit, nil, nil)
    end
end

-------------------------------------------------------------------------------
-- Own casts (player / pet): exact and immediate
-------------------------------------------------------------------------------
function KE:TargetPlate()
    if not UnitExists("target") then return nil end
    for i = 1, 40 do
        local u = "nameplate" .. i
        if UnitExists(u) and Bool(UnitIsUnit("target", u)) then return u end
    end
    return nil
end

function KE:OwnCast(spellID)
    local id = KD.Resolve(PlainNumber(spellID))
    local m = self.members.player
    if not (id and m) then return end
    local now = GetTime()
    self.ownCastAt, self.ownCastId, self.ownConfirmed = now, id, false
    if m.kick == id or not m.kick then
        local cd = m.cd or select(1, KD.Cooldowns(id, m.specID, m.talents))
        self:StartCD(m, now, cd)
    end
    if KD.SPELLS[id].extra then return end
    local plate = self:TargetPlate()
    local raid
    if plate then raid = GetRaidTargetIndex(plate) end    -- may be secret: never tested
    self:Dispatch("kick", plate, "player", raid, "cast", now)
end

-- the meter confirmed your kick landed: talents that shorten a landed kick
function KE:ConfirmOwn()
    local m = self.members.player
    if not (m and self.ownCastAt and not self.ownConfirmed) then return end
    self.ownConfirmed = true
    if m.kick == self.ownCastId and m.landed and m.cd and m.landed ~= m.cd then
        self:StartCD(m, self.ownCastAt, m.landed)
    end
end

-------------------------------------------------------------------------------
-- Nameplate interrupts
-------------------------------------------------------------------------------
-- hoisted timer callback (no closure per interrupted cast)
local function FlushPlatesLater() KE:FlushPlates() end

-- unit token -> is a nameplate unit (memo: no pattern match per stop event)
local PLATE_UNIT = setmetatable({}, { __index = function(t, unit)
    local v = unit:find("^nameplate%d") and true or false
    t[unit] = v
    return v
end })

function KE:PlateStop(event, unit, ...)
    if type(unit) ~= "string" or not PLATE_UNIT[unit] then return end
    local spellID, by
    if event == "UNIT_SPELLCAST_EMPOWER_STOP" then
        local _, sid, _, ib = ...
        spellID, by = sid, ib
    else
        local _, sid, ib = ...
        spellID, by = sid, ib
    end
    -- nil / "" = natural end or crowd control; a secret or a GUID = interrupted
    if by == nil then return end
    if not Secret(by) and (type(by) ~= "string" or by == "") then return end
    local now = GetTime()
    for _, p in ipairs(self.pending) do
        if p.unit == unit and now - p.t < PAIR_WINDOW then return end
    end
    local p = { unit = unit, spell = PlainNumber(spellID), t = now, raid = GetRaidTargetIndex(unit) }
    -- the meter update of this moment was already attributed and waits for its plate
    local la = self.lastAttr
    if la and la.kicker and now - la.t <= PAIR_WINDOW then
        self.lastAttr = nil
        self:Dispatch("kick", unit, la.kicker, p.raid, la.how, la.t)
        return
    end
    self.pending[#self.pending + 1] = p
    C_Timer.After(PAIR_WINDOW + 0.05, FlushPlatesLater)
end

-- plate stops no meter update answered
function KE:FlushPlates()
    local now = GetTime()
    local keep = {}
    for _, p in ipairs(self.pending) do
        if now - p.t >= PAIR_WINDOW then
            self:Dispatch("kick", p.unit, nil, p.raid, "unknown", p.t)
        else
            keep[#keep + 1] = p
        end
    end
    self.pending = keep
end

function KE:TakePlates(now)
    local out, keep = {}, {}
    for _, p in ipairs(self.pending) do
        if now - p.t <= PAIR_WINDOW then out[#out + 1] = p else keep[#keep + 1] = p end
    end
    self.pending = keep
    return out
end

-------------------------------------------------------------------------------
-- Damage meter snapshots
-------------------------------------------------------------------------------
local function MeterAvailable()
    return C_DamageMeter and C_DamageMeter.GetCombatSessionFromType and C_DamageMeter.GetCombatSessionSourceFromType
end

function KE:MeterStatus()
    if not MeterAvailable() then return false, "Blizzard's damage meter is not available." end
    if C_DamageMeter.IsDamageMeterAvailable then
        local ok, avail, reason = pcall(C_DamageMeter.IsDamageMeterAvailable)
        if ok and avail == false then return false, PlainString(reason) or "Blizzard's damage meter is not available." end
    end
    return true
end

local function RowKeys(session)
    local keys = {}
    local list = session.combatSources
    if type(list) ~= "table" or Secret(list) then return keys end
    for i, src in ipairs(list) do
        local class = PlainString(src.classFilename) or "-"
        local icon = src.specIconID
        local ik = (icon == nil and "-") or (Secret(icon) and "?") or tostring(icon)
        keys[i] = class .. ":" .. ik .. (Bool(src.isLocalPlayer) and "*" or "")
    end
    return keys
end

function KE:SourceGUID(m)
    if m.kick and KD.SPELLS[m.kick] and KD.SPELLS[m.kick].pet and m.demonGUID then return m.demonGUID end
    return m.guid
end

function KE:Snapshot()
    if not MeterAvailable() then return nil end
    local ok, snap = pcall(function()
        local s = C_DamageMeter.GetCombatSessionFromType(S_CURRENT, TYPE_INT)
        if type(s) ~= "table" then return nil end
        local out = { rows = RowKeys(s), n = {}, amt = {}, sid = PlainNumber(s.sessionID) }
        for unit, m in pairs(self.members) do
            local guid = self:SourceGUID(m)
            local src = guid and C_DamageMeter.GetCombatSessionSourceFromType(S_CURRENT, TYPE_INT, guid)
            if type(src) == "table" then
                local spells = src.combatSpells
                out.n[unit] = (type(spells) == "table" and not Secret(spells)) and #spells or 0
                out.amt[unit] = src.totalAmount
            else
                out.n[unit] = 0
            end
        end
        return out
    end)
    return ok and snap or nil
end

function KE:NewFight()
    for _, m in pairs(self.members) do
        wipe(m.known)
        m.holes, m.lo, m.hi = 0, 0, 0
    end
end

function KE:Rebase()
    self:NewFight()
    self.snap = self:Snapshot()
end

-------------------------------------------------------------------------------
-- Attribution
-------------------------------------------------------------------------------
local function ParseKey(key)
    local class, icon, me = key:match("^([^:]*):([^%*]*)(%*?)$")
    return class, icon, me == "*"
end

-- the only member that can own a meter row (nil if none or several)
function KE:RowOwner(key)
    local class, icon, me = ParseKey(key)
    if not class then return nil end
    local owner, n = nil, 0
    for unit, m in pairs(self.members) do
        if m.kick and m.class == class and ((unit == "player") == me) then
            local iconOk = icon == "?" or icon == "-" or not m.specIcon or tostring(m.specIcon) == icon
            if iconOk then owner, n = unit, n + 1 end
        end
    end
    if n == 1 then return owner, tonumber(icon) end
    return nil
end

local function Counts(list)
    local c = {}
    for _, k in ipairs(list) do c[k] = (c[k] or 0) + 1 end
    return c
end

local function IndexOf(list, key)
    for i, k in ipairs(list) do if k == key then return i end end
    return nil
end

-- new row or one row moving up -> its owner
function KE:RowEvidence(prevRows, rows)
    local pc, cc = Counts(prevRows), Counts(rows)
    local fresh = {}
    for k, c in pairs(cc) do if c > (pc[k] or 0) then fresh[#fresh + 1] = k end end
    if #fresh == 1 then
        local u, icon = self:RowOwner(fresh[1])
        if u then return u, "newrow", icon end
    end
    if #fresh == 0 and #rows == #prevRows then
        local movers = {}
        for i, k in ipairs(rows) do
            if cc[k] == 1 and pc[k] == 1 then
                local pi = IndexOf(prevRows, k)
                if pi and i < pi then movers[#movers + 1] = k end
            end
        end
        if #movers == 1 then
            local u, icon = self:RowOwner(movers[1])
            if u then return u, "reorder", icon end
        end
    end
    return nil
end

-- a member directly below a member proven tied with it cannot have kicked
-- (its row would have moved up)
function KE:OrderProof(rows, candidates)
    local cc = Counts(rows)
    for i = 2, #rows do
        local a, b = rows[i - 1], rows[i]
        if cc[a] == 1 and cc[b] == 1 then
            local ua, ub = self:RowOwner(a), self:RowOwner(b)
            local ma, mb = ua and self.members[ua], ub and self.members[ub]
            if ma and mb and candidates[ub] and ma.hi <= mb.lo then candidates[ub] = nil end
        end
    end
end

local function AttributeLater() KE:Attribute() end

function KE:QueueAttribution()
    if self.attrQueued then return end
    self.attrQueued = true
    -- next frame: plate stops of this frame are collected first
    C_Timer.After(0, AttributeLater)
end

function KE:Attribute()
    self.attrQueued = false
    local now = GetTime()
    local snap = self:Snapshot()
    if not snap then return end
    local prev = self.snap
    local newFight = prev == nil or (snap.sid and prev.sid and snap.sid ~= prev.sid) or false
    if prev and not newFight then
        for u, n in pairs(snap.n) do
            if prev.n[u] and n < prev.n[u] then newFight = true end
        end
    end
    if newFight then
        self:NewFight()
        prev = { rows = {}, n = {}, amt = {} }
    end
    self.snap = snap

    local plates = self:TakePlates(now)
    local ownRecent = self.ownCastAt and (now - self.ownCastAt) <= CAST_WINDOW or false
    local sure, how, mass = {}, nil, false

    local grown = {}
    for u, n in pairs(snap.n) do
        local d = n - (prev.n[u] or 0)
        if d > 0 then grown[#grown + 1] = { u = u, d = d } end
    end

    if #grown == 1 then
        local g = grown[1]
        local m = self.members[g.u]
        if g.d > 1 or #plates > 1 then
            mass = true                                   -- mass interrupt / grip
        elseif g.u == "player" and not ownRecent then
            mass = true                                   -- another ability of yours
        elseif m and m.kick and g.u ~= "player" and self:OnCooldown(m, now) then
            mass = true                                   -- kick cannot be ready: some other ability
        elseif m and m.kick then
            sure[1], how = g.u, "breakdown"
            if #plates == 1 and plates[1].spell then m.known[plates[1].spell] = true else m.holes = m.holes + 1 end
        end
        if mass and m then m.lo, m.hi = m.lo + g.d, math.huge end
    elseif #grown > 1 then
        for _, g in ipairs(grown) do
            local m = self.members[g.u]
            if m and m.kick and g.d == 1 and (g.u ~= "player" or ownRecent) then sure[#sure + 1] = g.u end
        end
        how = "multi"
    else
        if ownRecent and not self.ownConfirmed and self.members.player and self.members.player.kick then
            sure[1], how = "player", "cast"
        end
        if #sure == 0 then
            local u, h, icon = self:RowEvidence(prev.rows, snap.rows)
            if u then
                sure[1], how = u, h
                local m = self.members[u]
                if icon and m and not m.specID then
                    local spec = SpecFromIcon(m.classID, icon)
                    if spec then m.specID, m.specSrc = spec, "row"; self:UpdateKick(m) end
                end
            end
        end
        if #sure == 0 and #plates == 1 and plates[1].spell then
            local owner, count = nil, 0
            for u, m in pairs(self.members) do
                if m.kick and (snap.n[u] or 0) > 0 and (m.known[plates[1].spell] or m.holes > 0) then
                    owner, count = u, count + 1
                end
            end
            if count == 1 then sure[1], how = owner, "repeat" end
        end
    end

    -- unattributed: every member that could have kicked goes into a gate
    local candidates = {}
    if #sure == 0 and not mass then
        for u, m in pairs(self.members) do
            if u ~= "player" and m.kick and (prev.n[u] or 0) > 0 and (snap.n[u] or 0) > 0 and not self:OnCooldown(m, now) then
                candidates[u] = true
            end
        end
        self:OrderProof(snap.rows, candidates)
        for u in pairs(candidates) do
            local m = self.members[u]
            m.hi = m.hi + 1
        end
    end

    -- apply the sure ones
    local start = plates[1] and plates[1].t or now
    local place = (#sure == 1 and #plates == 1 and how ~= "multi")
    for _, u in ipairs(sure) do
        local m = self.members[u]
        if m then
            m.lo, m.hi = m.lo + 1, m.hi + 1
            m.lastSure = start
            if u == "player" then
                self:ConfirmOwn()
            else
                self:StartCD(m, start, m.landed or m.cd)
                if place then
                    self:Dispatch("kick", plates[1].unit, u, plates[1].raid, how, start)
                else
                    self:Dispatch("kick", nil, u, nil, how, start)
                end
            end
        end
    end
    if #sure == 0 then
        for _, p in ipairs(plates) do self:Dispatch("kick", p.unit, nil, p.raid, "unknown", p.t) end
    end

    local units, before, after = {}, {}, {}
    for u in pairs(candidates) do
        units[#units + 1] = u
        before[u], after[u] = prev.amt[u], snap.amt[u]
    end
    if #units > 0 then
        table.sort(units)
        self:Dispatch("gate", now, units, before, after, plates)
    end

    -- a sure kicker without plate yet: a plate stop may still follow this frame
    if #sure == 1 and #plates == 0 and sure[1] ~= "player" and how ~= "multi" then
        self.lastAttr = { t = start, kicker = sure[1], how = how }
    else
        self.lastAttr = nil
    end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local own = CreateFrame("Frame")

-- after combat: staggered so the meter reads (6 session pulls) and the next
-- inspect do not land in the PLAYER_REGEN_ENABLED frame with every module
local function LearnAfterCombat() if KE.running then KE:LearnSpecsFromMeter() end end
local function InspectAfterCombat() if KE.running then KE:InspectNext() end end

local EVENTS = {
    "DAMAGE_METER_COMBAT_SESSION_UPDATED", "DAMAGE_METER_CURRENT_SESSION_UPDATED", "DAMAGE_METER_RESET",
    "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_EMPOWER_STOP",
    "GROUP_ROSTER_UPDATE", "PLAYER_SPECIALIZATION_CHANGED", "TRAIT_CONFIG_UPDATED", "SPELLS_CHANGED",
    "INSPECT_READY", "PLAYER_REGEN_ENABLED", "CHALLENGE_MODE_START", "PLAYER_ENTERING_WORLD", "UNIT_PET",
}

ev:SetScript("OnEvent", function(_, event, ...)
    if event == "DAMAGE_METER_COMBAT_SESSION_UPDATED" then
        local kind = ...
        if PlainNumber(kind) == TYPE_INT then KE:QueueAttribution() end
    elseif event == "DAMAGE_METER_CURRENT_SESSION_UPDATED" or event == "DAMAGE_METER_RESET" then
        KE:Rebase()
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_CHANNEL_STOP" or event == "UNIT_SPELLCAST_EMPOWER_STOP" then
        KE:PlateStop(event, ...)
    elseif event == "GROUP_ROSTER_UPDATE" then
        KE:QueueRoster()
    elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
        local unit = ...
        if unit == "player" or unit == nil then
            KE:QueueRoster()
        else
            local m = KE.members[unit]
            if m then
                if m.guid then KE.cache[m.guid] = nil end
                m.specID, m.talents, m.tries, m.nextTry = nil, nil, 0, nil
                KE:UpdateKick(m)
                KE:Dispatch("roster", GetTime(), false)
                KE:InspectNext()
            end
        end
    elseif event == "TRAIT_CONFIG_UPDATED" or event == "SPELLS_CHANGED" then
        local m = KE.members.player
        if m then
            local kick, cd, landed = m.kick, m.cd, m.landed
            KE:ReadSelf(m)
            KE:UpdateKick(m)
            if m.kick ~= kick or m.cd ~= cd or m.landed ~= landed then
                KE:Dispatch("roster", GetTime(), false)
            end
        end
    elseif event == "INSPECT_READY" then
        KE:INSPECT_READY(...)
    elseif event == "PLAYER_REGEN_ENABLED" then
        C_Timer.After(1, LearnAfterCombat)
        C_Timer.After(1.5, InspectAfterCombat)
    elseif event == "CHALLENGE_MODE_START" then
        local now = GetTime()
        for _, m in pairs(KE.members) do
            if m.readAt and now - m.readAt > 60 then m.stale, m.tries = true, 0 end
        end
        KE:InspectNext()
    elseif event == "PLAYER_ENTERING_WORLD" then
        KE.pending, KE.lastAttr, KE.ownCastAt = {}, nil, nil
        KE:ClearCooldowns()
        KE:SyncRoster()
        KE:Rebase()
    elseif event == "UNIT_PET" then
        local unit = ...
        local m = KE.members[unit]
        if m then
            KE:ReadDemon(m)
            KE:UpdateKick(m)
            KE:Dispatch("roster", GetTime(), false)
        end
    end
end)

own:SetScript("OnEvent", function(_, _, _, _, spellID)
    KE:OwnCast(spellID)
end)

function KE:Start()
    self.running = true
    for _, e in ipairs(EVENTS) do pcall(ev.RegisterEvent, ev, e) end
    pcall(own.RegisterUnitEvent, own, "UNIT_SPELLCAST_SUCCEEDED", "player", "pet")
    self:SyncRoster()
    self:Rebase()
end

function KE:Stop()
    self.running = false
    ev:UnregisterAllEvents()
    own:UnregisterAllEvents()
    self.pending, self.lastAttr, self.inspecting = {}, nil, nil
    if GUI.inspectOwner == "KickEngine" then GUI.inspectOwner = nil end
    wipe(self.members)
end

-- module lifecycle hooks (displays subscribe themselves)
function KE:Disable()
    wipe(self.subs)
    if self.running then self:Stop() end
end
