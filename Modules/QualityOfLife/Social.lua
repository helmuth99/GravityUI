-------------------------------------------------------------------------------
-- GravityUI v2 - Quality of Life: quests, gossip, invites, group finder,
-- keystones and instance resets.
-------------------------------------------------------------------------------
local _, GUI = ...
local Q = GUI:GetModule("QualityOfLife")
local U = GUI.Utils
local DB = Q.DB
local Secret = Q.Secret

local function On(active, key)
    return active and DB()[key] and true or false
end

-------------------------------------------------------------------------------
-- Quests: auto accept / auto turn-in (gossip, quest greeting and quest
-- frames). Holding Shift at any point of an NPC visit keeps the whole visit
-- manual. Quests that cost gold and rewards with a choice stay manual.
-------------------------------------------------------------------------------
local Quests = Q:Feature("quests", {})
local visitPaused, pausedNPC = false, nil

local function NPCGUID()
    local ok, guid = pcall(UnitGUID, "npc")
    if not ok or Secret(guid) then return nil end
    return guid
end

local function Paused()
    if not DB().questShiftPause then return false end
    local npc = NPCGUID()
    if IsShiftKeyDown() then
        visitPaused = true
        pausedNPC = npc or pausedNPC
        return true
    end
    return visitPaused or (npc ~= nil and npc == pausedNPC)
end

local function ClearPauseLater()
    C_Timer.After(0.3, function()
        local open = (QuestFrame and QuestFrame:IsShown()) or (GossipFrame and GossipFrame:IsShown())
        if not open then visitPaused, pausedNPC = false, nil end
    end)
end

local function Trivial(isTrivial)
    return DB().questSkipTrivial and isTrivial and true or false
end

local function OnQuestDetail()
    local db = DB()
    if not db.questAccept or Paused() then return end
    local qid = GetQuestID and GetQuestID()
    if qid and C_QuestLog.IsQuestTrivial and Trivial(C_QuestLog.IsQuestTrivial(qid)) then return end
    if QuestGetAutoAccept and QuestGetAutoAccept() then
        -- already accepted by the server: just acknowledge the window
        if AcknowledgeAutoAcceptQuest then AcknowledgeAutoAcceptQuest() end
    else
        AcceptQuest()
    end
end

local function OnQuestProgress()
    if not DB().questTurnIn or Paused() then return end
    if GetQuestMoneyToGet and (GetQuestMoneyToGet() or 0) > 0 then return end
    if IsQuestCompletable and IsQuestCompletable() then CompleteQuest() end
end

local function OnQuestComplete()
    if not DB().questTurnIn or Paused() then return end
    if GetQuestMoneyToGet and (GetQuestMoneyToGet() or 0) > 0 then return end
    local choices = GetNumQuestChoices and GetNumQuestChoices() or 0
    if choices > 1 then return end
    GetQuestReward(choices == 1 and 1 or nil)
end

local function OnQuestGreeting()
    local db = DB()
    if Paused() then return end
    if db.questTurnIn and GetNumActiveQuests then
        for i = 1, GetNumActiveQuests() do
            local _, complete = GetActiveTitle(i)
            if complete then SelectActiveQuest(i) return end
        end
    end
    if db.questAccept and GetNumAvailableQuests then
        for i = 1, GetNumAvailableQuests() do
            local isTrivial = GetAvailableQuestInfo and GetAvailableQuestInfo(i)
            if not Trivial(isTrivial) then SelectAvailableQuest(i) return end
        end
    end
end

-- returns true when a quest was picked from the gossip window
local function GossipQuests()
    local db = DB()
    if not (db.questAccept or db.questTurnIn) or Paused() then return false end
    local GI = C_GossipInfo
    if db.questTurnIn then
        for _, q in ipairs(GI.GetActiveQuests() or {}) do
            if q.isComplete and q.questID then GI.SelectActiveQuest(q.questID) return true end
        end
    end
    if db.questAccept then
        for _, q in ipairs(GI.GetAvailableQuests() or {}) do
            if q.questID and not Trivial(q.isTrivial) then GI.SelectAvailableQuest(q.questID) return true end
        end
    end
    return false
end

-------------------------------------------------------------------------------
-- Gossip: picks the only dialog option. Never while the NPC offers or takes
-- quests, never twice per conversation, and not when Blizzard already does
-- it by itself (selectOptionWhenOnlyOption).
-------------------------------------------------------------------------------
local picked = {}

local function GossipSingle()
    local db = DB()
    if not db.gossipSingle then return end
    if db.gossipShiftSkip and IsShiftKeyDown() then return end
    if db.gossipNoInstance and Q.InInstance() then return end
    local GI = C_GossipInfo
    local options = GI.GetOptions()
    if type(options) ~= "table" or #options ~= 1 then return end
    local opt = options[1]
    local status = Enum and Enum.GossipOptionStatus
    if status and opt.status ~= nil and opt.status ~= status.Available then return end
    local available = GI.GetAvailableQuests() or {}
    for _, q in ipairs(available) do
        if not (db.gossipIgnoreTrivial and q.isTrivial) then return end
    end
    local active = GI.GetActiveQuests() or {}
    for _, q in ipairs(active) do
        if q.isComplete then return end
    end
    if #active == 0 and #available == 0 and opt.selectOptionWhenOnlyOption then return end
    local text = GI.GetText and GI.GetText() or ""
    if Secret(text) then text = "" end
    local id = opt.gossipOptionID or opt.orderIndex
    if not id then return end
    local key = text .. "\0" .. tostring(id)
    if picked[key] then return end
    picked[key] = true
    if opt.gossipOptionID then
        GI.SelectOption(opt.gossipOptionID)
    elseif GI.SelectOptionByIndex then
        GI.SelectOptionByIndex(opt.orderIndex)
    end
end

local QUEST_EVENTS = {
    QUEST_DETAIL = OnQuestDetail,
    QUEST_PROGRESS = OnQuestProgress,
    QUEST_COMPLETE = OnQuestComplete,
    QUEST_GREETING = OnQuestGreeting,
}

function Quests:Update(active)
    local db = DB()
    local quests = active and (db.questAccept or db.questTurnIn)
    local gossip = active and (quests or db.gossipSingle)
    Q.Events(self, quests, function(_, event) QUEST_EVENTS[event]() end,
        "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_GREETING")
    Q.Events(self, quests, ClearPauseLater, "QUEST_FINISHED")
    Q.Events(self, gossip, function()
        if GossipQuests() then return end
        GossipSingle()
    end, "GOSSIP_SHOW")
    Q.Events(self, gossip, function()
        wipe(picked)
        ClearPauseLater()
    end, "GOSSIP_CLOSED")
end

-------------------------------------------------------------------------------
-- Party invites: accept from everyone / friends / guild members.
-- Friend and guild checks use the inviter GUID (no roster loops).
-------------------------------------------------------------------------------
local function IsFriendGUID(guid)
    if not guid or Secret(guid) then return false end
    if C_FriendList and C_FriendList.IsFriend and C_FriendList.IsFriend(guid) then return true end
    if C_BattleNet and C_BattleNet.GetAccountInfoByGUID and C_BattleNet.GetAccountInfoByGUID(guid) then return true end
    return false
end

local function IsGuildGUID(guid)
    if not guid or Secret(guid) or not IsInGuild() then return false end
    return IsGuildMember and IsGuildMember(guid) and true or false
end

local Invites = Q:Feature("acceptInvites", {})

function Invites:Update(active)
    local mode = DB().acceptInvites
    Q.Events(self, active and mode ~= "off", function(_, _, name, _, _, _, _, _, guid)
        if Secret(name) or Secret(guid) then return end
        local m = DB().acceptInvites
        local ok = (m == "all")
            or ((m == "friends" or m == "both") and IsFriendGUID(guid))
            or ((m == "guild" or m == "both") and IsGuildGUID(guid))
        if not ok then return end
        AcceptGroup()
        if StaticPopup_Hide then StaticPopup_Hide("PARTY_INVITE") end
    end, "PARTY_INVITE_REQUEST")
end

-------------------------------------------------------------------------------
-- Invite on whisper (keyword, case-insensitive, whole word)
-------------------------------------------------------------------------------
local Whisper = Q:Feature("whisperInvite", {})

local function Keywords()
    local list = {}
    for kw in (DB().whisperKeywords or ""):gmatch("[^,%s]+") do list[#list + 1] = kw:lower() end
    return list
end

local function Matches(msg)
    local ok, text = pcall(function() return U.Trim(msg:lower()) end)
    if not ok or not text then return false end
    for _, kw in ipairs(Keywords()) do
        local escaped = kw:gsub("(%W)", "%%%1")
        if text == kw or text:find("%f[%w]" .. escaped .. "%f[%W]") then return true end
    end
    return false
end

local function CanInvite()
    if IsInGroup() and not (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then return false end
    local max = IsInRaid() and 40 or 5
    return (GetNumGroupMembers() or 0) < max
end

local function OnWhisper(_, _, msg, sender, ...)
    if Secret(msg) or Secret(sender) or type(msg) ~= "string" or type(sender) ~= "string" then return end
    local db = DB()
    if not Matches(msg) or not CanInvite() then return end
    local guid = select(10, ...)
    if Secret(guid) then return end
    local allowed = db.whisperAll
        or (db.whisperFriends and IsFriendGUID(guid))
        or (db.whisperGuild and IsGuildGUID(guid))
    if not allowed then return end
    Q:Print("Inviting " .. sender .. ".")
    C_PartyInfo.InviteUnit(sender)
end

local function OnBNWhisper(_, _, msg, ...)
    if Secret(msg) or type(msg) ~= "string" then return end
    local db = DB()
    if not (db.whisperAll or db.whisperFriends or db.whisperGuild) then return end
    if not Matches(msg) or not CanInvite() then return end
    local bnID = select(12, ...)
    if Secret(bnID) or not (C_BattleNet and C_BattleNet.GetAccountInfoByID) then return end
    local info = bnID and C_BattleNet.GetAccountInfoByID(bnID)
    local game = info and info.gameAccountInfo
    if not (game and game.isOnline and game.characterName) then return end
    if BNET_CLIENT_WOW and game.clientProgram ~= BNET_CLIENT_WOW then return end
    local name = game.characterName .. (game.realmName and game.realmName ~= "" and ("-" .. game.realmName) or "")
    Q:Print("Inviting " .. name .. " (Battle.net).")
    if game.gameAccountID and BNInviteFriend then
        BNInviteFriend(game.gameAccountID)
    else
        C_PartyInfo.InviteUnit(name)
    end
end

function Whisper:Update(active)
    local on = On(active, "whisperInvite")
    Q.Events(self, on, OnWhisper, "CHAT_MSG_WHISPER")
    Q.Events(self, on, OnBNWhisper, "CHAT_MSG_BN_WHISPER")
end

-------------------------------------------------------------------------------
-- Role check: accept with the roles already selected
-------------------------------------------------------------------------------
local Role = Q:Feature("roleCheck", {})

function Role:Update(active)
    Q.Events(self, On(active, "roleCheck"), function()
        if CompleteLFGRoleCheck then CompleteLFGRoleCheck(true) end
    end, "LFG_ROLE_CHECK_SHOW")
end

-------------------------------------------------------------------------------
-- Group finder: double-click a listing to sign up with the roles Blizzard
-- remembers (Shift + double-click keeps the dialog open for a note).
-- v1 replaced the scripts of Blizzard's list buttons and stored flags on
-- them; now the buttons only get a HookScript and are tracked in a weak table.
-------------------------------------------------------------------------------
local LFG = Q:Feature("lfgDoubleClick", {})

local function OnEntryDoubleClick(_, button)
    if button ~= "LeftButton" or not (Q:IsEnabled() and DB().lfgDoubleClick) then return end
    local panel = LFGListFrame and LFGListFrame.SearchPanel
    if not (panel and panel.SignUpButton and panel.SignUpButton:IsEnabled() and LFGListSearchPanel_SignUp) then return end
    LFGListSearchPanel_SignUp(panel)
    if IsShiftKeyDown() then return end
    local dlg = LFGListApplicationDialog
    if dlg and dlg:IsShown() and dlg.SignUpButton and dlg.SignUpButton:IsEnabled() then
        dlg.SignUpButton:Click()
    end
end

local function HookEntries()
    local box = LFGListFrame and LFGListFrame.SearchPanel and LFGListFrame.SearchPanel.ScrollBox
    if not box then return end
    local function HookOne(frame)
        if frame and frame.IsObjectType and frame:IsObjectType("Button") then
            Q.HookScriptOnce(frame, "OnDoubleClick", "qollfg", OnEntryDoubleClick)
        end
    end
    if box.ForEachFrame then
        box:ForEachFrame(HookOne)
    elseif box.GetScrollTarget then
        local target = box:GetScrollTarget()
        if target then for _, child in ipairs({ target:GetChildren() }) do HookOne(child) end end
    end
end

function LFG:Update(active)
    local on = On(active, "lfgDoubleClick")
    Q.Events(self, on, function() C_Timer.After(0.1, HookEntries) end,
        "LFG_LIST_SEARCH_RESULTS_RECEIVED", "LFG_LIST_SEARCH_RESULT_UPDATED")
    if on then
        Q.HookOnce("LFGListSearchPanel_UpdateResults", "qollfg", function() C_Timer.After(0, HookEntries) end)
        HookEntries()
    end
end

-------------------------------------------------------------------------------
-- Persistent sign-up note: Blizzard clears the note field every time the
-- application dialog opens; the last note is put back.
-------------------------------------------------------------------------------
local Note = Q:Feature("signupNote", {})

local function NoteBox()
    local dlg = LFGListApplicationDialog
    local d = dlg and dlg.Description
    return d and (d.EditBox or d)
end

local function RestoreNote()
    if not (Q:IsEnabled() and DB().signupNote) then return end
    local box = NoteBox()
    local text = DB().signupNoteText or ""
    if box and box.SetText and text ~= "" and (box:GetText() or "") == "" then box:SetText(text) end
end

local function HookNoteBox()
    local box = NoteBox()
    if not box then return end
    Q.HookScriptOnce(box, "OnTextChanged", "qolnote", function(self, userInput)
        if userInput and Q:IsEnabled() and DB().signupNote then
            local t = self:GetText()
            if not Secret(t) then DB().signupNoteText = t or "" end
        end
    end)
end

function Note:Update(active)
    if not On(active, "signupNote") then return end
    Q.HookOnce("LFGListApplicationDialog_Show", "qolnote", function()
        HookNoteBox()
        C_Timer.After(0, RestoreNote)
    end)
    HookNoteBox()
end

-------------------------------------------------------------------------------
-- Auto insert keystone (Font of Power). C_ChallengeMode.HasSlottedKeystone /
-- SlotKeystone and C_MythicPlus.GetOwnedKeystoneMapID (instance map ID, the
-- 8th return of GetInstanceInfo) are the current 12.x API.
-------------------------------------------------------------------------------
local Key = Q:Feature("insertKeystone", {})

local function InsertKeystone()
    if not (Q:IsEnabled() and DB().insertKeystone) or InCombatLockdown() then return end
    local CM = C_ChallengeMode
    if not (CM and CM.SlotKeystone and CM.HasSlottedKeystone) or CM.HasSlottedKeystone() then return end
    local owned = C_MythicPlus and C_MythicPlus.GetOwnedKeystoneMapID and C_MythicPlus.GetOwnedKeystoneMapID()
    local _, _, instanceID = Q.Instance()
    if owned and instanceID ~= 0 and owned ~= instanceID then return end
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local link = C_Container.GetContainerItemLink(bag, slot)
            if link and not Secret(link) and link:find("|Hkeystone:", 1, true) then
                ClearCursor()
                C_Container.PickupContainerItem(bag, slot)
                if CursorHasItem() then CM.SlotKeystone() end
                if CursorHasItem() then
                    ClearCursor()
                else
                    Q:Print("Keystone inserted: " .. link)
                end
                return
            end
        end
    end
end

function Key:Update(active)
    local on = On(active, "insertKeystone")
    Q.Events(self, on, function() C_Timer.After(0.1, InsertKeystone) end, "CHALLENGE_MODE_KEYSTONE_RECEPTABLE_OPEN")
    if on then
        Q.WhenLoaded("Blizzard_ChallengesUI", function()
            if ChallengesKeystoneFrame then
                Q.HookScriptOnce(ChallengesKeystoneFrame, "OnShow", "qolkey", function() C_Timer.After(0.1, InsertKeystone) end)
            end
        end)
    end
end

-------------------------------------------------------------------------------
-- Announce instance resets to the group. Matches Blizzard's own localized
-- system strings, so it works in every client language.
-------------------------------------------------------------------------------
local Reset = Q:Feature("resetAnnounce", {})
local resetPatterns
local resetBatch, resetTimer = {}, nil

local function ToPattern(s)
    if type(s) ~= "string" then return nil end
    local p = s:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
    return "^" .. p .. "$"
end

local function Patterns()
    if resetPatterns then return resetPatterns end
    resetPatterns = {
        ok = ToPattern(INSTANCE_RESET_SUCCESS),
        failed = { ToPattern(INSTANCE_RESET_FAILED), ToPattern(INSTANCE_RESET_FAILED_OFFLINE), ToPattern(INSTANCE_RESET_FAILED_ZONING) },
    }
    return resetPatterns
end

local function GroupChannel()
    if IsInGroup(LE_PARTY_CATEGORY_HOME) then return IsInRaid(LE_PARTY_CATEGORY_HOME) and "RAID" or "PARTY" end
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    return nil
end

local function FlushReset()
    resetTimer = nil
    local channel = GroupChannel()
    if not channel or #resetBatch == 0 then wipe(resetBatch) return end
    local custom = DB().resetMessage
    local names = table.concat(resetBatch, ", ")
    wipe(resetBatch)
    local msg = (custom and custom ~= "") and custom:gsub("%%n", names) or (names .. " has been reset - you can enter again.")
    Q.Send("GravityUI: " .. msg, channel)
end

local function OnSystem(_, _, msg)
    if Secret(msg) or type(msg) ~= "string" then return end
    if not GroupChannel() then return end
    local p = Patterns()
    local name = p.ok and msg:match(p.ok)
    if name then
        resetBatch[#resetBatch + 1] = name
        if not resetTimer then resetTimer = C_Timer.NewTimer(0.5, FlushReset) end
        return
    end
    for _, fp in ipairs(p.failed) do
        local n = msg:match(fp)
        if n then
            Q.Send("GravityUI: " .. msg, GroupChannel())
            return
        end
    end
end

function Reset:Update(active)
    Q.Events(self, On(active, "resetAnnounce"), OnSystem, "CHAT_MSG_SYSTEM")
end

-------------------------------------------------------------------------------
-- Difficulty: dungeon -> Mythic (23) / raid -> Mythic (16).
-- v1 ("Instant Dungeon/Raid Mythic") switched when the player became group
-- leader (PLAYER_ENTERING_WORLD / roster / leader events, outside instances
-- and LFG groups, 5 s debounce; party -> dungeon, raid -> raid) and only while
-- its difficulty indicator was on.
-- v2 only acts at one-time moments - login / reload, a group was formed or
-- left, the player became leader, party converted to raid - and only when
-- allowed (solo or leader, outside instances, out of combat, no LFG group)
-- and when the current difficulty differs. It never forces continuously: a
-- manual change (Blizzard menu / portrait) is kept until the next group /
-- login. A Mythic raid variant (16 or flexible Mythic 233) counts as Mythic
-- and is never replaced. The legacy raid size setting is not touched.
-------------------------------------------------------------------------------
local Diff = Q:Feature("difficulty", {})
local DUNGEON_MYTHIC, RAID_MYTHIC = 23, 16
local diffState = { inGroup = nil, leader = nil, raid = nil, hold = false, ours = nil, known = {} }
local diffPending = false

local function ReadDiff(getter)
    if not getter then return nil end
    local ok, v = pcall(getter)
    if not ok or Secret(v) or type(v) ~= "number" then return nil end
    return v
end

local function DungeonDiff() return ReadDiff(GetDungeonDifficultyID) end
local function RaidDiff() return ReadDiff(GetRaidDifficultyID) end

local function IsMythicRaid(id)
    if not id then return false end
    if id == RAID_MYTHIC or id == 233 then return true end
    if GetDifficultyInfo then
        local ok, _, groupType, _, _, _, displayMythic, _, isLFR = pcall(GetDifficultyInfo, id)
        if ok and groupType == "raid" and displayMythic and not isLFR then return true end
    end
    return false
end

local function InLFGGroup()
    if HasLFGRestrictions and HasLFGRestrictions() then return true end
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and not IsInGroup(LE_PARTY_CATEGORY_HOME) then return true end
    return false
end

-- may this client change the difficulty right now?
local function CanChange()
    if InCombatLockdown() or Q.InInstance() or InLFGGroup() then return false end
    if IsInGroup() and not UnitIsGroupLeader("player") then return false end
    return true
end

local function Remember()
    diffState.known.dungeon, diffState.known.raid = DungeonDiff(), RaidDiff()
end

local function ApplyDifficulty()
    diffPending = false
    local db = DB()
    if not (Q:IsEnabled() and (db.difficultyDungeonMythic or db.difficultyRaidMythic)) then return end
    if diffState.hold then return end
    if InCombatLockdown() then
        -- the trigger is kept for the end of combat
        GUI:RunOOC(function() diffPending = true ApplyDifficulty() end, "qoldifficulty")
        return
    end
    if not CanChange() then return end
    local changed = {}
    local expect = {}
    if db.difficultyDungeonMythic and SetDungeonDifficultyID then
        local cur = DungeonDiff()
        if cur and cur ~= DUNGEON_MYTHIC then
            SetDungeonDifficultyID(DUNGEON_MYTHIC)
            expect.dungeon = DUNGEON_MYTHIC
            changed[#changed + 1] = "dungeon"
        end
    end
    if db.difficultyRaidMythic and SetRaidDifficultyID then
        local cur = RaidDiff()
        if cur and not IsMythicRaid(cur) then
            SetRaidDifficultyID(RAID_MYTHIC)
            expect.raid = RAID_MYTHIC
            changed[#changed + 1] = "raid"
        end
    end
    if #changed > 0 then
        diffState.ours = { until_ = GetTime() + 5, dungeon = expect.dungeon, raid = expect.raid }
        if db.difficultyNotify then
            Q:Print("Difficulty set to Mythic (" .. table.concat(changed, " + ") .. ").")
        end
    end
end

-- one-time trigger: `fresh` = new group context (login, group formed / left)
local function Trigger(fresh)
    if fresh then
        diffState.hold = false
        -- the game itself swaps difficulties when a group forms / ends
        diffState.freshUntil = GetTime() + 2
    end
    if diffPending then return end
    diffPending = true
    C_Timer.After(1, ApplyDifficulty)
end

local function OnRoster()
    local inGroup = IsInGroup() and true or false
    local leader = inGroup and UnitIsGroupLeader("player") and true or false
    local raid = IsInRaid() and true or false
    local s = diffState
    if s.inGroup == nil then
        s.inGroup, s.leader, s.raid = inGroup, leader, raid
        return
    end
    if inGroup ~= s.inGroup then
        Trigger(true)                                   -- group formed / left (solo)
    elseif leader and not s.leader then
        Trigger(false)                                  -- became leader
    elseif raid and not s.raid and leader then
        Trigger(false)                                  -- converted to raid
    end
    s.inGroup, s.leader, s.raid = inGroup, leader, raid
end

-- a change we did not make while we could have made it = manual: keep it
local function OnDifficultyChanged()
    C_Timer.After(0.2, function()
        local d, r = DungeonDiff(), RaidDiff()
        local s = diffState
        local ours = s.ours and GetTime() <= s.ours.until_
        local changedD = d and s.known.dungeon and d ~= s.known.dungeon
        local changedR = r and s.known.raid and r ~= s.known.raid
        if (changedD or changedR) and not ours and not Q.InInstance()
            and GetTime() > (s.freshUntil or 0)
            and (not IsInGroup() or UnitIsGroupLeader("player")) then
            s.hold = true
        end
        if ours and (not s.ours.dungeon or d == s.ours.dungeon) and (not s.ours.raid or r == s.ours.raid) then
            s.ours = nil
        end
        Remember()
    end)
end

function Diff:Update(active)
    local db = DB()
    local on = active and (db.difficultyDungeonMythic or db.difficultyRaidMythic) and true or false
    Q.Events(self, on, function(_, _, isLogin, isReload)
        Remember()
        if isLogin or isReload then
            diffState.inGroup = nil
            OnRoster()
            Trigger(true)
        end
    end, "PLAYER_ENTERING_WORLD")
    Q.Events(self, on, OnRoster, "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED")
    Q.Events(self, on, OnDifficultyChanged, "PLAYER_DIFFICULTY_CHANGED")
    if on then
        Remember()
        if diffState.inGroup == nil then OnRoster() end
    end
end

-- options: a toggle was switched on -> apply once now (counts as a trigger)
function Q:ApplyDifficultyNow()
    Trigger(true)
end
