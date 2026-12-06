-------------------------------------------------------------------------------
-- GravityUI - Guild Tools: raid assistants
--
-- Promotes the players of the "Assistants" list (and optionally every guild
-- member up to a chosen rank) to raid assistant when they join your raid.
--   * raid only: a 5-player party has no assistants
--   * needs you to be the raid leader
--   * never from inside the GROUP_ROSTER_UPDATE handler (v1 found that it
--     tainted Blizzard's action bars): debounced with C_Timer, and in combat
--     queued until combat ends
--   * every player is promoted once per stay in the group, so a manual
--     demotion is respected until they leave and join again
--   * unit names may be secret in restricted content: such members are
--     skipped (and picked up by the next roster update)
-- Main tank assignment (v1 kept an unused tank list) is a protected action
-- (SetPartyAssignment) and cannot be automated by an addon.
-------------------------------------------------------------------------------
local _, GUI = ...
local GT = GUI:GetModule("GuildTools")
local DB = GT.DB
local Secret = GT.Secret

local assistOwner = {}
local promoted = {}         -- key -> true while that player stays in the group
local scanQueued = false
local waitingForRanks = false

local function UnitKey(unit)
    local name, realm = UnitName(unit)
    if Secret(name) or Secret(realm) then return nil end
    if type(name) ~= "string" or name == "" or name == UNKNOWNOBJECT then return nil end
    return GT.Key(name, realm), name, realm
end

-- guild rank of group members: by GUID (when readable) or by name key
-- (built once per guild roster update, not on every group roster scan)
local rankLookup
local function RankLookup()
    if rankLookup then return rankLookup end
    local byGUID, byKey = {}, {}
    for _, m in ipairs(GT:Roster()) do
        if m.rank then
            if m.guid then byGUID[m.guid] = m.rank end
            byKey[m.key] = m.rank
        end
    end
    rankLookup = function(unit, key)
        local guid = UnitGUID(unit)
        if guid and not Secret(guid) and byGUID[guid] then return byGUID[guid] end
        return key and byKey[key]
    end
    return rankLookup
end

function GT:InvalidateRankLookup()
    rankLookup = nil
end

local function Promote(unit, name, why)
    PromoteToAssistant(unit)
    GT:Info(("Promoted |cff00ff00%s|r to assistant%s."):format(name, why == "rank" and " (guild rank)" or ""))
end

-- one pass over the raid. manual = "Update roles now" / /guiroles: tells
-- why nothing happens and also re-promotes players demoted before
function GT:PromoteScan(manual)
    if not self:IsEnabled() then return end
    if not IsInGroup() then wipe(promoted) return end
    if not UnitIsGroupLeader("player") then
        if manual then self:Error("You need to be the raid leader to promote assistants.") end
        return
    end
    if not IsInRaid() then
        if manual then self:Print("Assistants only exist in raids - turn the group into a raid first.") end
        return
    end
    if InCombatLockdown() then
        if manual then self:Print("In combat - assistants are promoted when combat ends.") end
        GUI:RunOOC(function() GT:PromoteScan(manual) end, "guildtools:promote")
        return
    end

    local db = DB()
    local match, hasNames = GT.Matcher(db.assist)
    local rankOf
    if db.promoteRanks then
        if (GetNumGuildMembers() or 0) == 0 and IsInGuild() then
            -- no roster yet: ask for it and scan again when it arrives
            waitingForRanks = true
            GT:RequestRoster(true)
        else
            rankOf = RankLookup()
        end
    end
    if not hasNames and not rankOf then
        if manual then
            if db.promoteRanks then
                self:Print("Loading the guild roster - try again in a moment.")
            else
                self:Print("No assistants set - add names under " .. GUI.slash .. " > Guild Tools > Assist.")
            end
        end
        return
    end

    local present, count = {}, 0
    for i = 1, GetNumGroupMembers() or 0 do
        local unit = "raid" .. i
        if UnitExists(unit) and not UnitIsUnit(unit, "player") then
            local key, name, realm = UnitKey(unit)
            if key then
                present[key] = true
                if not (UnitIsGroupAssistant(unit) or UnitIsGroupLeader(unit)) and (manual or not promoted[key]) then
                    local why
                    if hasNames and match(name, realm) then
                        why = "list"
                    elseif rankOf then
                        local r = rankOf(unit, key)
                        if r and r <= (tonumber(db.promoteRank) or 1) then why = "rank" end
                    end
                    if why then
                        promoted[key] = true
                        Promote(unit, name, why)
                        count = count + 1
                    end
                end
            end
        end
    end
    -- players who left can be promoted again when they come back
    for key in pairs(promoted) do
        if not present[key] then promoted[key] = nil end
    end
    if manual and count == 0 then self:Print("Roles checked - nothing to change.") end
end

-- debounced scan (roster events come in bursts)
local function QueueScan()
    if scanQueued then return end
    scanQueued = true
    C_Timer.After(0.5, function()
        scanQueued = false
        GT:PromoteScan(false)
    end)
end

function GT:UpdateRolesNow()
    self:PromoteScan(true)
end

function GT:AssistActive()
    local db = DB()
    if not (self:IsEnabled() and db.autoAssist) then return false end
    local _, hasNames = GT.Matcher(db.assist)
    return hasNames or db.promoteRanks and true or false
end

function GT:ApplyAssist()
    local on = self:AssistActive()
    for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED" }) do
        if on then
            GUI:RegisterEvent(ev, assistOwner, QueueScan)
        else
            GUI:UnregisterEvent(ev, assistOwner)
        end
    end
    if on then
        QueueScan()
    else
        wipe(promoted)
        rankLookup = nil
    end
end

-- rank based promotion waits for the roster
GT:OnChange(assistOwner, function()
    if waitingForRanks and (GetNumGuildMembers() or 0) > 0 then
        waitingForRanks = false
        if GT:AssistActive() then QueueScan() end
    end
end)
