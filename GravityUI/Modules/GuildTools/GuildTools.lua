-------------------------------------------------------------------------------
-- GravityUI - Guild Tools (core)
-- Port of v1 "Features > Guildtools":
--   * Invite: /guiinv invites every online guild member of the selected
--     ranks (Invite.lua)
--   * Assist: promotes listed players / guild officers to raid assistant
--     when they join your raid (Assist.lua)
-- Options: Invite + Assist tabs (Modules/GuildTools/Options.lua).
--
-- This file: module, settings, name matching, name lists, guild roster.
--
-- Midnight 12.x notes:
--   * names from the guild roster are "Name-Realm" (realm without spaces);
--     unit names come as name + realm (realm nil on your own realm). Both
--     are reduced to one key: "name-realm" in lower case, realm without
--     spaces or dashes (connected / cross realm safe)
--   * unit names can be secret values in restricted content: every name is
--     checked with issecretvalue before it is compared or indexed
--   * chat feedback is printed locally only (no SendChatMessage), so the
--     chat lockdown in instances does not matter
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local GT = GUI:NewModule("GuildTools", {
    label = "Guild Tools",
    desc  = "Invite guild ranks to your group and promote raid assistants automatically.",
    key   = "guildtools",
    order = 57,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        -- Invite tab
        ranks = {},             -- [rankIndex] = true (0 = Guild Master)
        maxLevelOnly = false,   -- only characters at the level cap
        skipAway = false,       -- skip members flagged AFK / DND
        delay = 0.2,            -- seconds between two invites
        confirmRaid = true,     -- ask before the group is turned into a raid
        feedback = true,        -- chat summary of every invite run
        exclude = {},           -- names that are never invited
        -- Assist tab
        autoAssist = true,      -- promote when players join your raid
        assist = {},            -- names promoted to raid assistant
        promoteRanks = false,   -- also promote guild members by rank
        promoteRank = 1,        -- ... with a rank index <= this
    },
})

GT.MAX_RANKS = 10           -- a guild has at most 10 ranks (index 0 - 9)
GT.MAX_RAID = 40

local function DB()
    return GUI.db.profile.guildtools
end
GT.DB = DB

-------------------------------------------------------------------------------
-- Lifecycle / feature switches
-------------------------------------------------------------------------------
-- feature owners (events are registered per owner, see GUI:RegisterEvent)
GT.rosterOwner = {}

function GT:Apply()
    local on = self:IsEnabled()
    if on then
        GUI:RegisterEvent("GUILD_ROSTER_UPDATE", self.rosterOwner, function() GT:OnRosterUpdate() end)
        GUI:RegisterEvent("GUILD_RANKS_UPDATE", self.rosterOwner, function() GT:OnRosterUpdate() end)
    else
        GUI:UnregisterEvent("GUILD_ROSTER_UPDATE", self.rosterOwner)
        GUI:UnregisterEvent("GUILD_RANKS_UPDATE", self.rosterOwner)
    end
    if self.ApplyAssist then self:ApplyAssist(on) end
    if not on and self.StopInvites then self:StopInvites(true) end
end

function GT:OnEnable() self:Apply() end
function GT:OnDisable() self:Apply() end
function GT:OnProfileChanged() self:Apply() end

-- setting setter used by the options
function GT:Set(key, value)
    DB()[key] = value
    self:Apply()
end

-------------------------------------------------------------------------------
-- Output
-------------------------------------------------------------------------------
-- summary lines (can be switched off); errors always print
function GT:Info(msg)
    if DB().feedback then self:Print(msg) end
end

function GT:Error(msg)
    self:Print("|cffff6060" .. msg .. "|r")
end

-------------------------------------------------------------------------------
-- Names
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue

local function Secret(v)
    return issecretvalue and issecretvalue(v) or false
end
GT.Secret = Secret

local function CleanRealm(realm)
    return (realm:gsub("[%s%-]", ""))
end

local myRealm
local function MyRealm()
    if myRealm then return myRealm end
    local r = GetNormalizedRealmName and GetNormalizedRealmName()
    if type(r) ~= "string" or r == "" or Secret(r) then
        r = GetRealmName and GetRealmName() or ""
        if Secret(r) then r = "" end
    end
    r = CleanRealm(r)
    if r ~= "" then myRealm = r end
    return r
end
GT.MyRealm = MyRealm

-- Key("Name-Realm") / Key("Name", "Realm") / Key("Name")
--   -> "name-realm" (lower case, realm without spaces and dashes), "name"
-- nil for empty or secret values.
function GT.Key(name, realm)
    if type(name) ~= "string" or Secret(name) or name == "" then return nil end
    if realm == nil or realm == "" then
        local n, r = name:match("^([^%-]+)%-(.+)$")
        if n then name, realm = n, r end
    end
    if type(realm) ~= "string" or Secret(realm) or realm == "" then realm = MyRealm() end
    -- WoW Forever: no realms (GetRealmName names the current server, which
    -- changes) - any realm part is ignored, names are compared on their own
    if GUI.isForever then realm = "forever" end
    local short = name:lower()
    return short .. "-" .. CleanRealm(realm):lower(), short
end

-- tidy user input: trims, "Name - Realm" -> "Name-Realm", capital first letter
function GT.CleanName(text)
    if type(text) ~= "string" then return nil end
    local n = U.Trim(text):gsub("%s*%-%s*", "-")
    n = n:gsub("^%l", string.upper)
    if n == "" or n:find("^%-") then return nil end
    return n
end

-- matcher for a name list: entries with a realm match exactly that
-- character, entries without one match the name on any realm.
-- returns match(name, realm) -> bool, hasEntries
function GT.Matcher(list)
    local full, short = {}, {}
    local any = false
    for _, e in ipairs(type(list) == "table" and list or {}) do
        local n = GT.CleanName(e)
        if n then
            local nm, realm = n:match("^([^%-]+)%-(.+)$")
            if nm then
                local k = GT.Key(nm, realm)
                if k then full[k] = true; any = true end
            else
                short[n:lower()] = true
                any = true
            end
        end
    end
    return function(name, realm)
        local k, s = GT.Key(name, realm)
        if not k then return false end
        return (full[k] or short[s]) and true or false
    end, any
end

-------------------------------------------------------------------------------
-- Name lists (Never invite / Assistants)
-------------------------------------------------------------------------------
local function Same(a, b)
    return a:lower():gsub("%s", "") == b:lower():gsub("%s", "")
end

function GT.HasName(list, name)
    for _, e in ipairs(list) do
        if type(e) == "string" and Same(e, name) then return true end
    end
    return false
end

-- adds every name of a free text ("A, B-Realm; C"); returns the number added
function GT.AddNames(list, text)
    local added = 0
    for raw in tostring(text or ""):gmatch("[^,;\n]+") do
        local n = GT.CleanName(raw)
        if n and not GT.HasName(list, n) then
            list[#list + 1] = n
            added = added + 1
        end
    end
    return added
end

function GT.RemoveName(list, index)
    if list[index] then table.remove(list, index) end
end

-- replaces the whole list with the names of a comma separated text
function GT.SetNames(list, text)
    wipe(list)
    return GT.AddNames(list, text)
end

function GT.JoinNames(list)
    return table.concat(list, ", ")
end

-------------------------------------------------------------------------------
-- Guild roster
-------------------------------------------------------------------------------
local ROSTER_THROTTLE = 10      -- the server answers roster requests ~ every 10 s
local lastRequest = -ROSTER_THROTTLE
local rankCache
local listeners = {}

-- asks the server for fresh roster data; false when throttled / no guild
function GT:RequestRoster(force)
    if not IsInGuild() then return false end
    local now = GetTime()
    if not force and now - lastRequest < ROSTER_THROTTLE then return false end
    lastRequest = now
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster()
    elseif rawget(_G, "GuildRoster") then
        _G.GuildRoster()
    else
        return false
    end
    return true
end

-- callbacks for "roster or invite state changed" (options page); fn = nil removes
function GT:OnChange(owner, fn)
    listeners[owner] = fn
end

-- coalesced (GUILD_ROSTER_UPDATE comes in bursts) and outside the event stack
local notifyQueued = false
function GT:Notify()
    if notifyQueued then return end
    notifyQueued = true
    C_Timer.After(0.2, function()
        notifyQueued = false
        for owner, fn in pairs(listeners) do
            local ok, err = pcall(fn, owner)
            if not ok then geterrorhandler()(err) end
        end
    end)
end

-- one-shot callback for the next roster update (invite run waiting for data)
function GT:OnNextRoster(fn)
    self.nextRoster = fn
end

function GT:OnRosterUpdate()
    rankCache = nil
    if self.InvalidateRankLookup then self:InvalidateRankLookup() end
    local fn = self.nextRoster
    if fn then
        self.nextRoster = nil
        C_Timer.After(0, fn)
    end
    self:Notify()
end

local function IsAway(status)
    if type(status) == "number" then return status == 1 or status == 2 end
    if type(status) == "string" then return status ~= "" end
    return false
end

-- snapshot of the roster: { name, key, short, rank, rankName, level, online,
-- mobile, away, guid }. Members with a secret or missing name are skipped.
function GT:Roster()
    local out = {}
    if not IsInGuild() then return out end
    local total = GetNumGuildMembers() or 0
    for i = 1, total do
        local name, rankName, rankIndex, level, _, _, _, _, online, status, _, _, _, isMobile, _, _, guid = GetGuildRosterInfo(i)
        if type(name) == "string" and not Secret(name) then
            local key, short = GT.Key(name)
            if key then
                out[#out + 1] = {
                    name = name, key = key, short = short,
                    rank = tonumber(rankIndex), rankName = rankName, level = tonumber(level) or 0,
                    online = online and true or false, mobile = isMobile and true or false,
                    away = IsAway(status), guid = (type(guid) == "string" and not Secret(guid)) and guid or nil,
                }
            end
        end
    end
    return out
end

-- rank names by index (0 = Guild Master) and the number of ranks in use
function GT:Ranks()
    if rankCache then return rankCache.names, rankCache.count end
    local names, count = {}, 0
    if IsInGuild() then
        local num = rawget(_G, "GuildControlGetNumRanks") and _G.GuildControlGetNumRanks() or 0
        local getName = rawget(_G, "GuildControlGetRankName")
        for i = 1, math.min(num or 0, GT.MAX_RANKS) do
            local n = getName and getName(i)
            if type(n) == "string" and n ~= "" then names[i - 1] = n end
        end
        count = math.min(num or 0, GT.MAX_RANKS)
        -- fallback / completion: rank names straight from the roster
        for i = 1, GetNumGuildMembers() or 0 do
            local _, rankName, rankIndex = GetGuildRosterInfo(i)
            rankIndex = tonumber(rankIndex)
            if rankIndex and rankIndex >= 0 and rankIndex < GT.MAX_RANKS then
                if not names[rankIndex] and type(rankName) == "string" and rankName ~= "" then names[rankIndex] = rankName end
                if rankIndex + 1 > count then count = rankIndex + 1 end
            end
        end
        if count > 0 then rankCache = { names = names, count = count } end
    end
    return names, count
end

function GT:RankLabel(i)
    local names = self:Ranks()
    local n = names[i]
    if i == 0 then n = n or "Guild Master" end
    return n and ("%s (Rank %d)"):format(n, i) or ("Rank %d"):format(i)
end

-- selected rank names for messages ("Officer, Raider")
function GT:SelectedRankText()
    local names = self:Ranks()
    local out = {}
    for i = 0, GT.MAX_RANKS - 1 do
        if DB().ranks[i] then out[#out + 1] = names[i] or ("Rank " .. i) end
    end
    return table.concat(out, ", ")
end

function GT:HasSelectedRanks()
    for i = 0, GT.MAX_RANKS - 1 do
        if DB().ranks[i] then return true end
    end
    return false
end

-- level cap for the "only max level" filter
function GT.MaxLevel()
    local f = rawget(_G, "GetMaxLevelForPlayerExpansion")
    local lvl = f and f()
    if type(lvl) ~= "number" or lvl <= 0 then lvl = rawget(_G, "MAX_PLAYER_LEVEL") end
    return tonumber(lvl) or 0
end
