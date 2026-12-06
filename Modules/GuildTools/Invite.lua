-------------------------------------------------------------------------------
-- GravityUI - Guild Tools: rank invites (/guiinv)
--
-- Invites every online guild member of the selected ranks, one invite every
-- "delay" seconds. A party that would overflow is turned into a raid first:
--   * party (leader): invites until 5 are reached, converts, continues
--     once the group is a raid
--   * solo: invites 4, converts as soon as the first one accepted (a
--     group of 1 cannot become a raid), then invites the rest
-- At most 40 (raid limit); members already in the group, mobile app users,
-- the "Never invite" list and (optional) AFK / DND or below-cap characters
-- are skipped. Inviting is not a protected action: works in combat too, but
-- not inside instance groups (dungeon / raid finder, battlegrounds).
-------------------------------------------------------------------------------
local _, GUI = ...
local GT = GUI:GetModule("GuildTools")
local U = GUI.Utils
local DB = GT.DB

local WAIT_TIMEOUT = 60         -- seconds to wait for the group to become a raid
local CONVERT_RETRY = 2
local ROSTER_WAIT = 2           -- seconds to wait for fresh roster data

-------------------------------------------------------------------------------
-- Group helpers
-------------------------------------------------------------------------------
local function GroupSize()
    if not IsInGroup() then return 1 end
    return math.max(1, GetNumGroupMembers() or 1)
end

local function InstanceGroup()
    local cat = rawget(_G, "LE_PARTY_CATEGORY_INSTANCE")
    return cat ~= nil and IsInGroup(cat) and true or false
end

local function Leader()
    return UnitIsGroupLeader("player") and true or false
end

-- may we invite right now? -> ok, reason
local function CanInvite()
    if not IsInGuild() then return false, "You are not in a guild." end
    if InstanceGroup() then
        return false, "Invites are not possible in an instance group (dungeon / raid finder, battleground)."
    end
    if IsInGroup() and not (Leader() or (IsInRaid() and UnitIsGroupAssistant("player"))) then
        return false, "You need to be the group leader (or a raid assistant) to invite."
    end
    return true
end
GT.CanInvite = CanInvite

local function InGroup(m)
    if m.guid and IsGUIDInGroup then return IsGUIDInGroup(m.guid) and true or false end
    local short = Ambiguate and Ambiguate(m.name, "none") or m.name
    return (UnitInParty(short) or UnitInRaid(short)) and true or false
end

local function SendInvite(name)
    local f = (C_PartyInfo and C_PartyInfo.InviteUnit) or rawget(_G, "InviteUnit")
    if f then f(name) end
end

local function ConvertToRaid()
    local f = (C_PartyInfo and C_PartyInfo.ConvertToRaid) or rawget(_G, "ConvertToRaid")
    if f then f() end
end

local function Plural(n, word)
    return ("%d %s%s"):format(n, word, n == 1 and "" or "s")
end

-------------------------------------------------------------------------------
-- Candidates
-------------------------------------------------------------------------------
-- online members of the selected ranks -> list (invitable), stats
function GT:Candidates()
    local db = DB()
    local ranks = db.ranks
    local excluded = GT.Matcher(db.exclude)
    local cap = db.maxLevelOnly and GT.MaxLevel() or 0
    local myGUID = UnitGUID("player")
    local myKey = GT.Key(UnitName("player"), GT.MyRealm())
    local list = {}
    local stats = { online = 0, inGroup = 0, excluded = 0, lowLevel = 0, away = 0, mobile = 0, full = 0 }
    for _, m in ipairs(self:Roster()) do
        local me = (myGUID and m.guid == myGUID) or m.key == myKey
        if m.rank and ranks[m.rank] and m.online and not me then
            if m.mobile then
                stats.mobile = stats.mobile + 1     -- app / remote chat: cannot be invited
            else
                stats.online = stats.online + 1
                if InGroup(m) then
                    stats.inGroup = stats.inGroup + 1
                elseif excluded(m.name) then
                    stats.excluded = stats.excluded + 1
                elseif cap > 0 and m.level < cap then
                    stats.lowLevel = stats.lowLevel + 1
                elseif db.skipAway and m.away then
                    stats.away = stats.away + 1
                else
                    list[#list + 1] = m
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.key < b.key
    end)
    return list, stats
end

local function Details(stats)
    local parts = {}
    if stats.inGroup > 0 then parts[#parts + 1] = stats.inGroup .. " already in your group" end
    if stats.excluded > 0 then parts[#parts + 1] = stats.excluded .. " on the never-invite list" end
    if stats.lowLevel > 0 then parts[#parts + 1] = stats.lowLevel .. " below max level" end
    if stats.away > 0 then parts[#parts + 1] = stats.away .. " AFK / DND" end
    if stats.full > 0 then parts[#parts + 1] = stats.full .. " over the raid limit" end
    if #parts == 0 then return "" end
    return " (" .. table.concat(parts, ", ") .. ")"
end

-- text for the options preview / "/guiinv count"
function GT:PreviewText()
    if not IsInGuild() then return "You are not in a guild." end
    if not self:HasSelectedRanks() then return "No ranks selected." end
    if (GetNumGuildMembers() or 0) == 0 then return "Loading the guild roster ..." end
    local list, stats = self:Candidates()
    local free = GT.MAX_RAID - GroupSize()
    if #list > free then stats.full = #list - math.max(free, 0) end
    local n = math.min(#list, math.max(free, 0))
    local text = ("%s online in the selected ranks - %d would be invited"):format(Plural(stats.online, "member"), n)
    return text .. Details(stats)
end

-------------------------------------------------------------------------------
-- Invite run
-------------------------------------------------------------------------------
local run           -- active run (nil when idle)
local pending       -- token while waiting for fresh roster data

function GT:IsInviting()
    return (run ~= nil or pending ~= nil)
end

-- progress for the options: invited, total
function GT:InviteProgress()
    if not run then return 0, 0 end
    return run.invited, #run.queue
end

local function Finish(reason)
    local r = run
    if not r then return end
    run = nil
    local left = #r.queue - r.i + 1
    if reason then
        GT:Error(reason .. (left > 0 and (" " .. Plural(left, "member") .. " not invited.") or ""))
    end
    GT:Info(("Invited %s."):format(Plural(r.invited, "guild member")))
    GT:Notify()
end

local Step
local function Next(token, delay)
    C_Timer.After(delay, function() Step(token) end)
end

Step = function(token)
    local r = run
    if not r or r.token ~= token then return end
    if r.i > #r.queue then Finish() return end
    local ok, why = CanInvite()
    if not ok then Finish(why) return end

    local now = GetTime()
    local size = GroupSize()
    if IsInRaid() then
        if size >= GT.MAX_RAID then Finish("Your raid is full.") return end
    else
        -- members + invites still outstanding (declines are not known)
        local potential = math.max(size, r.startSize + r.sentParty)
        if potential >= 5 then
            if IsInGroup() and size >= 2 then
                if not Leader() then Finish("Only the group leader can turn the group into a raid.") return end
                if now - r.lastConvert >= CONVERT_RETRY then
                    r.lastConvert = now
                    if not r.converting then
                        r.converting = true
                        GT:Info("Turning the group into a raid ...")
                    end
                    ConvertToRaid()
                end
            end
            r.waitSince = r.waitSince or now
            if now - r.waitSince > WAIT_TIMEOUT then
                Finish("Stopped: the group could not become a raid (nobody accepted in time).")
                return
            end
            Next(token, 0.5)
            return
        end
    end
    r.waitSince = nil

    local m = r.queue[r.i]
    r.i = r.i + 1
    if not InGroup(m) then
        SendInvite(m.name)
        r.invited = r.invited + 1
        if not IsInRaid() then r.sentParty = r.sentParty + 1 end
    end
    if r.i % 5 == 0 then GT:Notify() end
    Next(token, r.delay)
end

function GT:StartInvites(list, stats)
    if run then return end
    local ok, why = CanInvite()
    if not ok then self:Error(why) return end
    if #list == 0 then return end
    local token = {}
    run = {
        token = token, queue = list, i = 1, invited = 0, sentParty = 0,
        startSize = GroupSize(), lastConvert = -CONVERT_RETRY,
        delay = math.max(0.05, tonumber(DB().delay) or 0.2),
    }
    self:Info(("Inviting %s (%s)%s."):format(Plural(#list, "guild member"), self:SelectedRankText(), Details(stats)))
    self:Notify()
    Step(token)
end

-- builds the list from the (fresh) roster and starts - with a confirmation
-- when the group has to become a raid
function GT:BeginInvites()
    local ok, why = CanInvite()
    if not ok then self:Error(why) return end
    local list, stats = self:Candidates()
    local free = math.max(0, GT.MAX_RAID - GroupSize())
    if #list > free then
        stats.full = #list - free
        for i = #list, free + 1, -1 do list[i] = nil end
    end
    if #list == 0 then
        self:Print("No online members to invite in the selected ranks" .. Details(stats) .. ".")
        return
    end
    local needRaid = not IsInRaid() and GroupSize() + #list > 5
    if needRaid and DB().confirmRaid and StaticPopupDialogs.GRAVITYUIV2_CONFIRM then
        local text = ("Invite %s?\n\nYour group will be turned into a raid."):format(Plural(#list, "guild member"))
        StaticPopup_Show("GRAVITYUIV2_CONFIRM", text, nil, { fn = function() GT:StartInvites(list, stats) end })
        return
    end
    self:StartInvites(list, stats)
end

-- /guiinv and the options button
function GT:InviteRanks()
    if not self:IsEnabled() then
        self:Error("The Guild Tools module is disabled (" .. GUI.slash .. " > Guild Tools).")
        return
    end
    if self:IsInviting() then
        self:Print("Already inviting - |cFF30D1FF/guiinv stop|r cancels.")
        return
    end
    if not IsInGuild() then self:Error("You are not in a guild.") return end
    if not self:HasSelectedRanks() then
        self:Error("No guild ranks selected - choose them under " .. GUI.slash .. " > Guild Tools > Invite.")
        return
    end
    local ok, why = CanInvite()
    if not ok then self:Error(why) return end

    -- fresh online flags first: wait for the roster answer (max ROSTER_WAIT s);
    -- the server throttles requests, so a recent roster is used as it is
    if self:RequestRoster() then
        local token = {}
        pending = token
        local function Go()
            if pending ~= token then return end
            pending = nil
            self:OnNextRoster(nil)
            self:BeginInvites()
        end
        self:OnNextRoster(Go)
        C_Timer.After(ROSTER_WAIT, Go)
    else
        self:BeginInvites()
    end
end

function GT:StopInvites(silent)
    pending = nil
    self:OnNextRoster(nil)
    if not run then return end
    if silent then
        run = nil
        self:Notify()
    else
        Finish("Stopped.")
    end
end

-------------------------------------------------------------------------------
-- Slash commands: /guiinv (v1 name), /guiroles (v1: /guirole, /guiroles)
-- v1 registered the same commands; while v1 is still loaded its entries are
-- pointed at these handlers, so the command always does the same thing. With
-- this module disabled the v1 handler (when present) keeps working.
-------------------------------------------------------------------------------
local v1Invite = rawget(SlashCmdList, "GUIINV")
local v1Roles = rawget(SlashCmdList, "GUIROLE")

local function SlashInvite(msg)
    msg = U.Trim(msg or ""):lower()
    if not GT:IsEnabled() and v1Invite then return v1Invite(msg) end
    if msg == "stop" or msg == "cancel" then
        if GT:IsInviting() then GT:StopInvites() else GT:Print("No invites running.") end
    elseif msg == "count" or msg == "preview" then
        GT:Print(GT:PreviewText() .. ".")
    elseif msg == "help" or msg == "?" then
        GT:Print("|cFF30D1FF/guiinv|r - invite the online members of the selected guild ranks")
        GT:Print("|cFF30D1FF/guiinv count|r - how many would be invited")
        GT:Print("|cFF30D1FF/guiinv stop|r - stop a running invite")
        GT:Print("|cFF30D1FF/guiroles|r - promote the assistants now")
    else
        GT:InviteRanks()
    end
end

local function SlashRoles()
    if not GT:IsEnabled() then
        if v1Roles then return v1Roles() end
        GT:Error("The Guild Tools module is disabled (" .. GUI.slash .. " > Guild Tools).")
        return
    end
    GT:UpdateRolesNow()
end

GT.SlashInvite = SlashInvite

SLASH_GRAVITYUIV2_GUIINV1 = "/guiinv"
SlashCmdList["GRAVITYUIV2_GUIINV"] = SlashInvite
SLASH_GRAVITYUIV2_GUIROLES1 = "/guiroles"
SLASH_GRAVITYUIV2_GUIROLES2 = "/guirole"
SlashCmdList["GRAVITYUIV2_GUIROLES"] = SlashRoles
if v1Invite then SlashCmdList["GUIINV"] = SlashInvite end
if v1Roles then SlashCmdList["GUIROLE"] = SlashRoles end
