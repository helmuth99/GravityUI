-------------------------------------------------------------------------------
-- GravityUI v2 - Alt Manager: data collection (logged-in character)
--
-- Character record (global.altmanager.characters["Name-Realm"]):
--   key, guid, name, realm, class, className, race, faction, level,
--   guild, guildRank, spec = { id, name, icon, role },
--   ilvl = { equipped, overall, pvp }, money, lastSeen, hidden,
--   week        reset time (unix) the weekly data below belongs to
--   keystone    = { map, level, link }
--   mplus       = { season, rating, seasonRuns, weeklyBest,
--                   maps = { [mapID] = { level, timed, score, ms } },
--                   runs = { { map, level, completed } } }   -- this week
--   vault       = { hasRewards, slots = { [trackType] = { { threshold, progress,
--                   level, ilvl, tier, id } } }, encounters = { { id, name,
--                   instance, instanceName, best, order } } }
--   raids       = { { name, instance, diff, key, killed, total, expires,
--                   bosses = { { name, killed } } } }
--   currencies  = { [id] = { qty, max, wmax, week, total, useTotal } }
--   delves      = { maps, companion = { name, level } }
--   prey        = { normal, hard, nightmare, other, active }
--
-- Updates are queued per section and coalesced (one flush per second at
-- most), never in combat (secret values / cost): the flush waits for
-- PLAYER_REGEN_ENABLED. RequestRaidInfo is only called on login and after
-- boss kills (never from UPDATE_INSTANCE_INFO - that would loop). On logout
-- only data that is reliable at that moment is written (v1 rule).
-------------------------------------------------------------------------------
local _, GUI = ...
local AM = GUI:GetModule("AltManager")
if not AM then return end

local S = AM.Season
local Num, Str, Bool, Call = AM.Num, AM.Str, AM.Bool, AM.Call
local floor = math.floor

local C = { pending = {} }
AM.Collect = C

local ALL = { "info", "money", "ilvl", "keystone", "mplus", "vault", "raids", "currencies", "delves", "prey", "warband" }

-------------------------------------------------------------------------------
-- Record
-------------------------------------------------------------------------------
function C:Char()
    local key = AM:PlayerKey()
    if not key then return nil end
    local chars = AM:Characters()
    local c = chars[key]
    if not c then
        c = { key = key }
        chars[key] = c
    end
    return c
end

-- next weekly reset as unix time (rounded to the minute)
function C.NextReset()
    local secs = C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset
        and Num(Call(C_DateAndTime.GetSecondsUntilWeeklyReset))
    if not secs or secs <= 0 then return nil end
    return floor((time() + secs) / 60 + 0.5) * 60
end

-- the character's weekly data belongs to the current week
local function StampWeek(c)
    local r = C.NextReset() or AM:Data().weeklyReset
    if r and r > 0 then c.week = r end
end

-------------------------------------------------------------------------------
-- Weekly reset: weekly data of every character whose week has ended
-------------------------------------------------------------------------------
function C.ResetWeekly(c)
    if c.vault then
        local had = c.vault.hasRewards
        for _, list in pairs(c.vault.slots or {}) do
            for _, s in ipairs(list) do
                if (s.threshold or 0) > 0 and (s.progress or 0) >= s.threshold then had = true end
            end
        end
        c.vault = { hasRewards = had and true or nil, slots = {}, encounters = {} }
    end
    c.keystone = nil
    if c.mplus then
        c.mplus.runs = {}
        c.mplus.weeklyBest = 0
    end
    if c.prey then c.prey = { normal = 0, hard = 0, nightmare = 0, other = 0 } end
    if c.currencies then
        for _, cur in pairs(c.currencies) do cur.week = 0 end
    end
    c.week = 0
end

function C:CheckWeeklyReset()
    local data = AM:Data()
    local now = time()
    local changed = false
    for _, c in pairs(data.characters) do
        if (c.week or 0) > 0 and c.week <= now then
            C.ResetWeekly(c)
            changed = true
        end
        -- expired raid lockouts
        if type(c.raids) == "table" then
            for i = #c.raids, 1, -1 do
                local l = c.raids[i]
                if (l.expires or 0) > 0 and l.expires <= now then
                    table.remove(c.raids, i)
                    changed = true
                end
            end
        end
    end
    local r = C.NextReset()
    if r then data.weeklyReset = r end
    return changed
end

-------------------------------------------------------------------------------
-- Section updaters
-------------------------------------------------------------------------------
local U = {}

function U.info(c)
    c.guid = Str(UnitGUID("player")) or c.guid
    c.name = Str(UnitName("player")) or c.name
    c.realm = Str(GetRealmName()) or c.realm
    local locClass, class = UnitClass("player")
    c.class = Str(class) or c.class or "WARRIOR"
    c.className = Str(locClass) or c.className
    c.race = Str((UnitRace("player"))) or c.race
    c.faction = Str((UnitFactionGroup("player"))) or c.faction
    c.level = Num(UnitLevel("player")) or c.level
    if IsInGuild and Bool(IsInGuild()) then
        local g, rank = GetGuildInfo("player")
        g, rank = Str(g), Str(rank)
        if g and g ~= "" then c.guild, c.guildRank = g, rank end
    elseif IsInGuild then
        c.guild, c.guildRank = nil, nil
    end
    local SI = C_SpecializationInfo
    local getSpec = (SI and SI.GetSpecialization) or GetSpecialization
    local getInfo = (SI and SI.GetSpecializationInfo) or GetSpecializationInfo
    local idx = Num(Call(getSpec))
    if idx and idx > 0 then
        local id, name, _, icon, role = Call(getInfo, idx)
        id = Num(id)
        if id and id > 0 then
            c.spec = { id = id, name = Str(name), icon = icon, role = Str(role) }
        end
    end
    c.lastSeen = time()
end

function U.money(c)
    local m = Num(Call(GetMoney))
    if m then c.money = m end
end

function U.warband()
    local B = C_Bank
    local bt = Enum and Enum.BankType and Enum.BankType.Account
    if not (B and B.FetchDepositedMoney and bt) then return end
    local m = Num(Call(B.FetchDepositedMoney, bt))
    if m then
        local w = AM:Data().warband
        w.money, w.updated = m, time()
    end
end

function U.ilvl(c)
    if not GetAverageItemLevel then return end
    local overall, equipped, pvp = Call(GetAverageItemLevel)
    overall, equipped, pvp = Num(overall), Num(equipped), Num(pvp)
    if equipped and equipped > 0 then
        c.ilvl = {
            equipped = floor(equipped * 10) / 10,
            overall = floor((overall or equipped) * 10) / 10,
            pvp = pvp and floor(pvp * 10) / 10 or nil,
        }
    end
end

-- own keystone: map, level, link (nil when there is none)
local function OwnedKey()
    local link
    local CC = C_Container
    if CC and CC.GetContainerNumSlots and CC.GetContainerItemLink then
        for bag = 0, (NUM_BAG_SLOTS or 4) do
            for slot = 1, Num(Call(CC.GetContainerNumSlots, bag)) or 0 do
                local l = Str(Call(CC.GetContainerItemLink, bag, slot))
                if l and l:find("|Hkeystone:", 1, true) then link = l break end
            end
            if link then break end
        end
    end
    local MP = C_MythicPlus
    local map = MP and MP.GetOwnedKeystoneChallengeMapID and Num(Call(MP.GetOwnedKeystoneChallengeMapID))
    local level = MP and MP.GetOwnedKeystoneLevel and Num(Call(MP.GetOwnedKeystoneLevel))
    if (not map or map == 0) and link then
        local m, l = link:match("keystone:%d+:(%d+):(%d+)")
        map, level = tonumber(m), tonumber(l)
    end
    if not map or map == 0 or not level or level == 0 then return nil end
    return map, level, link
end

function U.keystone(c)
    local map, level, link = OwnedKey()
    -- nothing found: keep the stored key (APIs answer nil early after login /
    -- on logout); keys only disappear at the weekly reset
    if not map then return end
    local old = c.keystone
    c.keystone = { map = map, level = level, link = link }
    StampWeek(c)
    C:KeystoneChanged(old, c.keystone)
end

function U.mplus(c)
    local mp = c.mplus or {}
    c.mplus = mp
    local MP = C_MythicPlus
    local season = MP and MP.GetCurrentSeason and Num(Call(MP.GetCurrentSeason))
    if season and season > 0 then
        if mp.season and mp.season ~= season then
            -- new season: old bests / rating are gone
            mp.maps, mp.rating, mp.seasonRuns = {}, 0, 0
        end
        mp.season = season
    end
    mp.maps = mp.maps or {}

    local summary = C_PlayerInfo and C_PlayerInfo.GetPlayerMythicPlusRatingSummary
        and Call(C_PlayerInfo.GetPlayerMythicPlusRatingSummary, "player")
    if type(summary) == "table" then
        local score = Num(summary.currentSeasonScore)
        -- 0 early after login: keep the stored rating (v1 rule)
        if score and score > 0 then mp.rating = floor(score + 0.5) end
        if type(summary.runs) == "table" then
            for _, r in ipairs(summary.runs) do
                local map = Num(r.challengeModeID)
                local level = Num(r.bestRunLevel)
                if map and level and level > 0 then
                    mp.maps[map] = {
                        level = level, timed = Bool(r.finishedSuccess),
                        score = Num(r.mapScore), ms = Num(r.bestRunDurationMS),
                    }
                end
            end
        end
    end
    -- maps of the pool the summary did not cover
    if MP and MP.GetSeasonBestForMap then
        for _, map in ipairs(S:Pool()) do
            if not mp.maps[map] then
                local intime, overtime = Call(MP.GetSeasonBestForMap, map)
                local tl = type(intime) == "table" and Num(intime.level) or 0
                local ol = type(overtime) == "table" and Num(overtime.level) or 0
                if tl > 0 or ol > 0 then
                    mp.maps[map] = { level = math.max(tl, ol), timed = tl >= ol }
                end
            end
        end
    end
    if MP and MP.GetRunHistory then
        local week = Call(MP.GetRunHistory, false, true)
        if type(week) == "table" then
            local runs, best = {}, 0
            for _, r in ipairs(week) do
                local level = Num(r.level) or 0
                runs[#runs + 1] = { map = Num(r.mapChallengeModeID), level = level, completed = Bool(r.completed) }
                if level > best then best = level end
            end
            table.sort(runs, function(a, b) return a.level > b.level end)
            while #runs > 20 do table.remove(runs) end
            mp.runs, mp.weeklyBest = runs, best
            StampWeek(c)
        end
        local all = Call(MP.GetRunHistory, true, true)
        if type(all) == "table" and #all > 0 then mp.seasonRuns = #all end
    end
end

local function VaultSlots(acts)
    local slots = {}
    local WR = C_WeeklyRewards
    for _, a in ipairs(acts) do
        local t = Num(a.type)
        local threshold, progress = Num(a.threshold) or 0, Num(a.progress) or 0
        if t then
            local s = {
                id = Num(a.id), index = Num(a.index) or 0, threshold = threshold, progress = progress,
                level = Num(a.level) or 0, tier = Num(a.activityTierID) or 0,
            }
            if threshold > 0 and progress >= threshold and WR.GetExampleRewardItemHyperlinks and s.id then
                local link = Str(Call(WR.GetExampleRewardItemHyperlinks, s.id))
                if link and C_Item and C_Item.GetDetailedItemLevelInfo then
                    s.ilvl = Num(Call(C_Item.GetDetailedItemLevelInfo, link))
                end
            end
            if t == S.VAULT.dungeon and s.level == 0 and WR.GetDifficultyIDForActivityTier and s.tier > 0 then
                s.diff = Num(Call(WR.GetDifficultyIDForActivityTier, s.tier))
            end
            slots[t] = slots[t] or {}
            table.insert(slots[t], s)
        end
    end
    for _, list in pairs(slots) do
        table.sort(list, function(a, b) return (a.index or 0) < (b.index or 0) end)
    end
    return slots
end

function U.vault(c)
    local WR = C_WeeklyRewards
    if not (WR and WR.GetActivities) then return end
    local acts = Call(WR.GetActivities)
    if type(acts) ~= "table" or #acts == 0 then return end
    local v = c.vault or {}
    c.vault = v
    v.slots = VaultSlots(acts)
    v.hasRewards = WR.HasAvailableRewards and Bool(Call(WR.HasAvailableRewards)) or nil
    -- the season's raid encounters with this week's best difficulty
    if WR.GetActivityEncounterInfo then
        local enc = Call(WR.GetActivityEncounterInfo, S.VAULT.raid, 1)
        if type(enc) == "table" then
            local list = {}
            for _, e in ipairs(enc) do
                local id = Num(e.encounterID)
                if id then
                    local inst = Num(e.instanceID)
                    local name = EJ_GetEncounterInfo and Str((Call(EJ_GetEncounterInfo, id)))
                    local iname = inst and EJ_GetInstanceInfo and Str((Call(EJ_GetInstanceInfo, inst)))
                    list[#list + 1] = {
                        id = id, name = name, instance = inst, instanceName = iname,
                        best = Num(e.bestDifficulty) or 0, order = Num(e.uiOrder) or 0,
                    }
                end
            end
            table.sort(list, function(a, b)
                if (a.instance or 0) ~= (b.instance or 0) then return (a.instance or 0) < (b.instance or 0) end
                return a.order < b.order
            end)
            v.encounters = list
        end
    end
    StampWeek(c)
end

function U.raids(c)
    if not (GetNumSavedInstances and GetSavedInstanceInfo) then return end
    local n = Num(Call(GetNumSavedInstances)) or 0
    -- 0 early after login / on logout: keep (lockouts expire on their own)
    if n == 0 then return end
    local now = time()
    local list = {}
    for i = 1, n do
        local name, _, reset, diff, locked, extended, _, isRaid, _, _, numEnc, progress, _, instanceID = Call(GetSavedInstanceInfo, i)
        name, reset, diff = Str(name), Num(reset), Num(diff)
        if name and Bool(isRaid) and (Bool(locked) or Bool(extended)) then
            local l = {
                name = name, instance = Num(instanceID), diff = diff, key = S.DiffKey(diff),
                killed = Num(progress) or 0, total = Num(numEnc) or 0,
                expires = reset and reset > 0 and (now + reset) or nil, bosses = {},
            }
            if GetSavedInstanceEncounterInfo then
                for b = 1, l.total do
                    local bname, _, killed = Call(GetSavedInstanceEncounterInfo, i, b)
                    l.bosses[b] = { name = Str(bname), killed = Bool(killed) }
                end
            end
            list[#list + 1] = l
        end
    end
    c.raids = list
end

function U.currencies(c)
    local cur = c.currencies or {}
    c.currencies = cur
    local caps = AM:Data().currencyCaps
    for _, t in ipairs(S:Tracked()) do
        local info = S.CurrencyInfo(t.id)
        if info then
            local max = Num(info.maxQuantity) or 0
            local wmax = Num(info.maxWeeklyQuantity) or 0
            if max > (caps[t.id] or 0) then caps[t.id] = max end
            cur[t.id] = {
                qty = Num(info.quantity) or 0, max = max, wmax = wmax,
                week = Num(info.quantityEarnedThisWeek) or 0,
                total = Num(info.totalEarned) or Num(info.quantity) or 0,
                useTotal = Bool(info.useTotalEarnedForMaxQty) or nil,
            }
        end
    end
    StampWeek(c)
end

function U.delves(c)
    local d = c.delves or {}
    c.delves = d
    local CC = C_Container
    if CC and CC.GetContainerNumSlots and CC.GetContainerItemID then
        local maps = 0
        for bag = 0, (NUM_BAG_SLOTS or 4) do
            for slot = 1, Num(Call(CC.GetContainerNumSlots, bag)) or 0 do
                local id = Num(Call(CC.GetContainerItemID, bag, slot))
                if id and S.IsBountyMap(id) then
                    local info = CC.GetContainerItemInfo and Call(CC.GetContainerItemInfo, bag, slot)
                    maps = maps + (type(info) == "table" and Num(info.stackCount) or 1)
                end
            end
        end
        d.maps = maps
    end
    local name, level = S.Companion()
    if level then d.companion = { name = name, level = level } end
end

function U.prey(c)
    local QL = C_QuestLog
    if not (QL and QL.IsQuestFlaggedCompleted) then return end
    local p = { normal = 0, hard = 0, nightmare = 0, other = 0 }
    for id, diff in pairs(S.PREY_QUESTS) do
        if Bool(Call(QL.IsQuestFlaggedCompleted, id)) then p[diff] = p[diff] + 1 end
    end
    for id in pairs(AM:Data().preyLearned) do
        if not S.PREY_QUESTS[id] and Bool(Call(QL.IsQuestFlaggedCompleted, id)) then p.other = p.other + 1 end
    end
    p.active = S.ActivePreyQuest()
    if p.active and QL.GetTitleForQuestID then p.activeTitle = Str(Call(QL.GetTitleForQuestID, p.active)) end
    c.prey = p
    C.lastPrey = p.active
    StampWeek(c)
end

-------------------------------------------------------------------------------
-- Queue / flush
-------------------------------------------------------------------------------
local scheduled, waitCombat = false, false

local function Flush()
    scheduled = false
    if not AM:IsEnabled() then wipe(C.pending) return end
    if InCombatLockdown() then
        waitCombat = true
        return
    end
    local c = C:Char()
    if not c then return end
    C:CheckWeeklyReset()
    local p = C.pending
    C.pending = {}
    if not c.lastSeen then p.info = true end
    for _, sec in ipairs(ALL) do
        if p[sec] then
            local ok, err = pcall(U[sec], c)
            if not ok then geterrorhandler()(err) end
        end
    end
    if not p.info then c.lastSeen = time() end
    AM:DataChanged()
end

function C:Queue(section, delay)
    self.pending[section] = true
    if scheduled then return end
    scheduled = true
    C_Timer.After(delay or 1, Flush)
end

function C:QueueAll(delay, requestRaid)
    for _, s in ipairs(ALL) do self.pending[s] = true end
    if requestRaid then self:RequestRaidInfo(true) end
    if scheduled then return end
    scheduled = true
    C_Timer.After(delay or 1, Flush)
end

local lastRequest = 0
function C:RequestRaidInfo(force)
    if not RequestRaidInfo then return end
    local now = GetTime()
    if not force and now - lastRequest < 10 then return end
    lastRequest = now
    Call(RequestRaidInfo)
end

-------------------------------------------------------------------------------
-- Keystone announce (own key changed: new key, upgrade / downgrade)
-------------------------------------------------------------------------------
function C:KeystoneChanged(old, new)
    -- the first seconds after login / enable only record the key (the APIs
    -- fill in late, the stored key may be from the last session)
    if GetTime() < (self.announceAfter or 0) then return end
    if not new or (old and old.map == new.map and old.level == new.level) then return end
    if not AM:DB().announceKeystone then return end
    local channel = AM.GroupChannel()
    if not channel then return end
    local text = new.link or ("+%d %s"):format(new.level, S.DungeonName(new.map))
    AM:SendChat({ "GravityUI: New keystone: " .. text }, channel)
end

-- every character's keystone (v1 "Announce Keystones"): group chat when in a
-- group, guild when asked for, else printed locally
function C:AnnounceAll(channel)
    local now = time()
    local lines = {}
    for _, key in ipairs(AM:SortedKeys(false)) do
        local c = AM:Characters()[key]
        local k = c and c.keystone
        if k and (k.level or 0) > 0 and ((c.week or 0) == 0 or c.week > now) then
            lines[#lines + 1] = ("%s: +%d %s"):format(c.name or key, k.level, S.DungeonName(k.map))
        end
    end
    if #lines == 0 then
        GUI:Print("Alt Manager: no keystones on any character.")
        return
    end
    channel = channel or AM.GroupChannel() or "SELF"
    if channel ~= "SELF" then table.insert(lines, 1, "GravityUI - keystones of my characters:") end
    AM:SendChat(lines, channel)
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local EVENTS = {
    PLAYER_LEVEL_UP = "info", PLAYER_GUILD_UPDATE = "info", PLAYER_SPECIALIZATION_CHANGED = "info",
    PLAYER_MONEY = "money", ACCOUNT_MONEY = "warband",
    PLAYER_AVG_ITEM_LEVEL_UPDATE = "ilvl", PLAYER_EQUIPMENT_CHANGED = "ilvl",
    CHALLENGE_MODE_MAPS_UPDATE = "mplus", MYTHIC_PLUS_NEW_WEEKLY_RECORD = "mplus",
    WEEKLY_REWARDS_UPDATE = "vault",
    UPDATE_INSTANCE_INFO = "raids",
    CURRENCY_DISPLAY_UPDATE = "currencies",
    QUEST_ACCEPTED = "prey", QUEST_REMOVED = "prey",
}

local function Valid(ev)
    if C_EventUtils and C_EventUtils.IsEventValid then
        local ok, v = pcall(C_EventUtils.IsEventValid, ev)
        return ok and v and true or false
    end
    return true
end

local function Register(ev, fn)
    if Valid(ev) then GUI:RegisterEvent(ev, C, fn) end
end

local function OnSection(_, ev)
    C:Queue(EVENTS[ev] or "info")
end

function C:Start()
    if self.running then return end
    self.running = true
    self.announceAfter = GetTime() + 12
    for ev in pairs(EVENTS) do Register(ev, OnSection) end
    Register("PLAYER_ENTERING_WORLD", function(_, _, isLogin, isReload)
        if C_MythicPlus then
            Call(C_MythicPlus.RequestMapInfo)
            Call(C_MythicPlus.RequestCurrentAffixes)
        end
        C:RequestRaidInfo(true)
        S:Invalidate()
        if isLogin or isReload then C.announceAfter = GetTime() + 12 end
        -- data arrives at different times after login: staggered passes
        C:QueueAll((isLogin or isReload) and 2 or 1)
        C_Timer.After(8, function() if C.running then C:QueueAll(0) end end)
    end)
    Register("BAG_UPDATE_DELAYED", function() C:Queue("keystone"); C:Queue("delves") end)
    Register("CHALLENGE_MODE_COMPLETED", function()
        C_Timer.After(3, function() if C.running then C:Queue("keystone", 0); C:Queue("mplus", 0) end end)
    end)
    Register("ENCOUNTER_END", function() C:RequestRaidInfo(); C:Queue("vault", 3) end)
    Register("BOSS_KILL", function() C:RequestRaidInfo(); C:Queue("vault", 3) end)
    Register("QUEST_TURNED_IN", function(_, _, questID)
        questID = Num(questID)
        if questID and C.lastPrey and questID == C.lastPrey and not S.PREY_QUESTS[questID] then
            AM:Data().preyLearned[questID] = true
        end
        C:Queue("prey", 2)
    end)
    Register("PLAYER_REGEN_ENABLED", function()
        if waitCombat then
            waitCombat = false
            C:Queue("info", 0.5)
        end
    end)
    Register("PLAYER_LOGOUT", function()
        -- only what is reliable during logout: GetMoney, currencies and the
        -- warband bank answer 0 / empty while the client tears down, which
        -- wiped the gold of the character you logged out from. Those are kept
        -- current by their own events instead (PLAYER_MONEY etc.).
        local c = C:Char()
        if not c then return end
        pcall(U.info, c)
    end)
    -- enabled after login (live toggle): one full pass now
    if GUI.loggedIn then self:QueueAll(1, true) end
end

function C:Stop()
    if not self.running then return end
    self.running = false
    GUI:UnregisterAllEvents(C)
    wipe(self.pending)
end
