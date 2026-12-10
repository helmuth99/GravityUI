-------------------------------------------------------------------------------
-- GravityUI - Mythic+: Group Finder tools (Premade Groups)
--
--   Search results (Dungeons category):
--     * leader's Mythic+ rating (rating color) + best key for the listed
--       dungeon on every row, Raider.IO main rating when it is higher
--     * sorted by the leader's rating (high to low or low to high)
--   Applicants to your own Mythic+ listing:
--     * best key of every applicant for the listed dungeon next to the rating
--     * sorted by rating, finished applications (declined, cancelled, timed
--       out ...) left out of the list
--     * note icon when the applicant wrote a note, red row when the role they
--       applied as is already taken in your group
--     * Raider.IO main rating in the applicant tooltip
--
-- Taint / secret rules: only hooksecurefunc post-hooks on Blizzard's sort /
-- update functions, nothing runs in combat, every value is checked for
-- secrecy and skipped when secret. Our labels / icons are own regions kept in
-- weak tables (no keys written on Blizzard frames).
-------------------------------------------------------------------------------
local _, GUI = ...
local MP = GUI:GetModule("MythicPlus")
if not MP then return end

local T = GUI.Theme
local issecretvalue = issecretvalue or function() return false end
local floor, max = math.floor, math.max

local GF = {}
MP.GroupFinder = GF

local DUNGEONS = 2   -- GROUP_FINDER_CATEGORY_ID_DUNGEONS

local function DB() return MP:DB().groupfinder end
local function Active() return MP:IsEnabled() and DB().enabled and not InCombatLockdown() end

local function Plain(v)
    if v == nil or issecretvalue(v) then return nil end
    return v
end
local function Num(v) v = Plain(v) return type(v) == "number" and v or nil end
local function Str(v) v = Plain(v) return (type(v) == "string" and v ~= "") and v or nil end

local function Hex(r, g, b)
    return ("|cff%02x%02x%02x"):format(floor((r or 1) * 255 + 0.5), floor((g or 1) * 255 + 0.5), floor((b or 1) * 255 + 0.5))
end

local function ScoreText(score)
    local c = C_ChallengeMode and C_ChallengeMode.GetDungeonScoreRarityColor and C_ChallengeMode.GetDungeonScoreRarityColor(score)
    local r, g, b = 1, 1, 1
    if c then r, g, b = c.r, c.g, c.b end
    return Hex(r, g, b) .. score .. "|r"
end

-- best run on a dungeon: "+15" (timed, one + per upgrade) green / "15" grey
local function KeyText(info)
    if type(info) ~= "table" then return nil end
    local level = Num(info.bestRunLevel)
    if not level or level <= 0 then return nil end
    local timed = Plain(info.finishedSuccess)
    if timed then
        local plus = ("+"):rep(max(1, Num(info.bestLevelIncrement) or 1))
        return "|cff4dff6a" .. plus .. level .. "|r"
    end
    return "|cff999999" .. level .. "|r"
end

-- Raider.IO main rating (only when the addon is loaded and the main is higher)
local function MainScore(name, own)
    if not DB().raiderio then return nil end
    name = Str(name)
    local RIO = _G.RaiderIO
    if not name or type(RIO) ~= "table" or type(RIO.GetProfile) ~= "function" then return nil end
    local ok, prof = pcall(RIO.GetProfile, name)
    if not ok or type(prof) ~= "table" then return nil end
    local mk = prof.mythicKeystoneProfile
    local main = type(mk) == "table" and Num(mk.mainCurrentScore) or nil
    if main and main > (own or 0) then return main end
    return nil
end

local function InDungeonSearch(panel)
    panel = panel or (_G.LFGListFrame and _G.LFGListFrame.SearchPanel)
    return panel and Num(panel.categoryID) == DUNGEONS
end

local function ActiveEntryActivity()
    local entry = C_LFGList.GetActiveEntryInfo and C_LFGList.GetActiveEntryInfo()
    if type(entry) ~= "table" or type(entry.activityIDs) ~= "table" then return nil end
    local id = Num(entry.activityIDs[1])
    local info = id and C_LFGList.GetActivityInfoTable(id)
    return id, info
end

local function ListingIsMythicPlus()
    local _, info = ActiveEntryActivity()
    return type(info) == "table" and Plain(info.isMythicPlusActivity) and true or false
end

-------------------------------------------------------------------------------
-- Search results
-------------------------------------------------------------------------------
local labels = setmetatable({}, { __mode = "k" })   -- search entry -> our label

-- sorted by the leader's own rating (the number shown first in the row; the
-- Raider.IO main rating is extra info only - sorting by it looked unsorted)
local function LeaderScore(id)
    local info = C_LFGList.GetSearchResultInfo(id)
    if type(info) ~= "table" then return nil end
    return Num(info.leaderOverallDungeonScore), info
end

local function SortSearch(panel)
    if not (Active() and DB().sortGroups and InDungeonSearch(panel)) then return end
    local results = panel and panel.results
    if type(results) ~= "table" or issecretvalue(results) or #results < 2 then return end
    local score, declined = {}, {}
    for _, id in ipairs(results) do
        if issecretvalue(id) then return end
        score[id] = LeaderScore(id) or 0
        local _, status = C_LFGList.GetApplicationInfo(id)
        status = Str(status)
        declined[id] = status ~= nil and status:find("^declined") ~= nil
    end
    local asc = DB().sortAscending
    table.sort(results, function(a, b)
        if declined[a] ~= declined[b] then return declined[b] end   -- declined to the bottom (Blizzard's rule)
        if score[a] ~= score[b] then
            if asc then return score[a] < score[b] end
            return score[a] > score[b]
        end
        return a < b
    end)
end

local function Label(entry)
    local fs = labels[entry]
    if not fs then
        fs = entry:CreateFontString(nil, "OVERLAY")
        T:ApplyFont(fs, 11)
        fs:SetJustifyH("RIGHT")
        labels[entry] = fs
    end
    return fs
end

local function UpdateEntry(entry)
    local fs = labels[entry]
    if not (Active() and DB().leaderScore and InDungeonSearch()) then
        if fs then fs:Hide() end
        return
    end
    local id = Num(entry.resultID)
    if not id or Plain(entry.isApplication) then
        if fs then fs:Hide() end
        return
    end
    local info = C_LFGList.GetSearchResultInfo(id)
    if type(info) ~= "table" then
        if fs then fs:Hide() end
        return
    end
    local own = Num(info.leaderOverallDungeonScore)
    if not own then
        if fs then fs:Hide() end
        return
    end
    local parts = { ScoreText(own) }
    if DB().leaderKey and type(info.leaderDungeonScoreInfo) == "table" then
        local key = KeyText(info.leaderDungeonScoreInfo[1])
        if key then parts[#parts + 1] = key end
    end
    local main = MainScore(info.leaderName, own)
    if main then parts[#parts + 1] = "|cff8a8a8aMain|r " .. ScoreText(main) end
    fs = Label(entry)
    fs:ClearAllPoints()
    -- top right corner of the row (title line): free space, nothing of
    -- Blizzard's (activity name, role icons) underneath
    fs:SetPoint("TOPRIGHT", entry, "TOPRIGHT", -8, -5)
    fs:SetText(table.concat(parts, "  "))
    fs:Show()
end

-------------------------------------------------------------------------------
-- Applicants
-------------------------------------------------------------------------------
local FINISHED = {
    declined = true, declined_full = true, declined_delisted = true, cancelled = true,
    timedout = true, invitedeclined = true, failed = true,
}

local function ApplicantScore(appID)
    local info = C_LFGList.GetApplicantInfo(appID)
    local n = info and Num(info.numMembers) or 1
    local best = 0
    for i = 1, n do
        local _, _, _, _, _, _, _, _, _, _, _, score = C_LFGList.GetApplicantMemberInfo(appID, i)
        score = Num(score) or 0
        if score > best then best = score end
    end
    return best, info
end

local function SortApplicants(list)
    if not (Active() and type(list) == "table") or issecretvalue(list) then return end
    if not ListingIsMythicPlus() then return end
    local db = DB()
    if db.hideFinished then
        for i = #list, 1, -1 do
            local id = list[i]
            if issecretvalue(id) then return end
            local info = C_LFGList.GetApplicantInfo(id)
            local status = info and Str(info.applicationStatus)
            if status and FINISHED[status] then table.remove(list, i) end
        end
    end
    if not db.sortApplicants or #list < 2 then return end
    local score, invited = {}, {}
    for _, id in ipairs(list) do
        if issecretvalue(id) then return end
        local s, info = ApplicantScore(id)
        score[id] = s
        invited[id] = info and Str(info.applicationStatus) == "invited" or false
    end
    table.sort(list, function(a, b)
        if invited[a] ~= invited[b] then return invited[a] end   -- invited ones on top
        if score[a] ~= score[b] then return score[a] > score[b] end
        return a < b
    end)
end

-- free slots per role in your group (5-player listings)
local function FreeRoles()
    local free = { TANK = 1, HEALER = 1, DAMAGER = 3 }
    local function Count(unit)
        if UnitExists(unit) then
            local role = Str(UnitGroupRolesAssigned(unit))
            if role and free[role] then free[role] = free[role] - 1 end
        end
    end
    Count("player")
    for i = 1, 4 do Count("party" .. i) end
    return free
end

local extras = setmetatable({}, { __mode = "k" })   -- applicant member -> { key, note, wrong }

local function Extras(member)
    local e = extras[member]
    if e then return e end
    e = {}
    e.key = member:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(e.key, 10)
    e.wrong = member:CreateTexture(nil, "BACKGROUND", nil, 1)
    e.wrong:SetColorTexture(1, 0.15, 0.15, 0.18)
    e.wrong:SetAllPoints()
    e.wrong:Hide()
    e.note = CreateFrame("Frame", nil, member)
    e.note:SetSize(12, 12)
    e.note.tex = e.note:CreateTexture(nil, "ARTWORK")
    e.note.tex:SetAllPoints()
    e.note.tex:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-Note")
    e.note:EnableMouse(true)
    e.note:SetScript("OnEnter", function(self)
        if not self.text then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    e.note:SetScript("OnLeave", GameTooltip_Hide)
    e.note:Hide()
    extras[member] = e
    return e
end

local function HideExtras(member)
    local e = extras[member]
    if not e then return end
    e.key:Hide()
    e.note:Hide()
    e.wrong:Hide()
end

local function UpdateMember(member, appID, memberIdx)
    if not (Active() and ListingIsMythicPlus()) then HideExtras(member) return end
    appID, memberIdx = Num(appID), Num(memberIdx)
    if not (appID and memberIdx) then HideExtras(member) return end
    local db = DB()
    local e = Extras(member)
    local activityID = ActiveEntryActivity()
    -- best key for the listed dungeon, right of the rating
    local key
    if db.applicantKey and activityID and C_LFGList.GetApplicantDungeonScoreForListing then
        local ok, info = pcall(C_LFGList.GetApplicantDungeonScoreForListing, appID, memberIdx, activityID)
        if ok then key = KeyText(info) end
    end
    if key and member.Rating and member.Rating:IsShown() then
        e.key:ClearAllPoints()
        e.key:SetPoint("LEFT", member.Rating, "RIGHT", 3, 0)
        e.key:SetText(key)
        e.key:Show()
    else
        e.key:Hide()
    end
    -- note icon (first member carries the applicant's note)
    local appInfo = C_LFGList.GetApplicantInfo(appID)
    local note = db.applicantNote and memberIdx == 1 and appInfo and Str(appInfo.comment)
    if note and member.RoleIcon1 then
        e.note.text = note
        e.note:ClearAllPoints()
        e.note:SetPoint("RIGHT", member.RoleIcon1, "LEFT", -1, 0)
        e.note:Show()
    else
        e.note.text = nil
        e.note:Hide()
    end
    -- role already taken in your group
    local wrong = false
    if db.wrongRole then
        local status = appInfo and Str(appInfo.applicationStatus)
        if status == "applied" then
            local role = Str(select(10, C_LFGList.GetApplicantMemberInfo(appID, memberIdx)))
            local free = FreeRoles()
            wrong = role ~= nil and free[role] ~= nil and free[role] <= 0
        end
    end
    e.wrong:SetShown(wrong)
end

-- applicant tooltip: Raider.IO main
local function MemberTooltip(member)
    if not (Active() and DB().raiderio and ListingIsMythicPlus()) then return end
    local parent = member and member:GetParent()
    local appID, idx = parent and Num(parent.applicantID), Num(member.memberIdx)
    if not (appID and idx) or not GameTooltip:IsOwned(member) then return end
    local name, _, _, _, _, _, _, _, _, _, _, score = C_LFGList.GetApplicantMemberInfo(appID, idx)
    local main = MainScore(name, Num(score))
    if main then
        GameTooltip:AddDoubleLine("Main rating (Raider.IO)", ScoreText(main), 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end
end

-------------------------------------------------------------------------------
-- Hooks (Blizzard_GroupFinder)
-------------------------------------------------------------------------------
local function Safe(fn)
    return function(...)
        if not MP:IsEnabled() then return end
        local ok, err = pcall(fn, ...)
        if not ok then geterrorhandler()(err) end
    end
end

function GF:Hook()
    if self.hooked or type(_G.LFGListUtil_SortSearchResults) ~= "function" then return end
    self.hooked = true
    hooksecurefunc("LFGListUtil_SortSearchResults", Safe(SortSearch))
    if type(_G.LFGListUtil_SortApplicants) == "function" then
        hooksecurefunc("LFGListUtil_SortApplicants", Safe(SortApplicants))
    end
    if type(_G.LFGListSearchEntry_Update) == "function" then
        hooksecurefunc("LFGListSearchEntry_Update", Safe(UpdateEntry))
    end
    if type(_G.LFGListApplicationViewer_UpdateApplicantMember) == "function" then
        hooksecurefunc("LFGListApplicationViewer_UpdateApplicantMember", Safe(UpdateMember))
    end
    if type(_G.LFGListApplicantMember_OnEnter) == "function" then
        hooksecurefunc("LFGListApplicantMember_OnEnter", Safe(MemberTooltip))
    end
end

-- settings changed: our own labels / marks on the rows that are on screen
-- follow right away (only our functions on Blizzard's row frames; the sort
-- order follows with the next search / refresh)
function GF:Redraw()
    if not Active() then
        for _, fs in pairs(labels) do fs:Hide() end
        for member in pairs(extras) do HideExtras(member) end
        return
    end
    local lf = _G.LFGListFrame
    local panel = lf and lf.SearchPanel
    if panel and panel:IsVisible() then
        local box = panel.ScrollBox
        if box and box.ForEachFrame then
            pcall(box.ForEachFrame, box, function(entry)
                if entry:IsShown() then pcall(UpdateEntry, entry) end
            end)
        else
            for entry in pairs(labels) do
                if entry:IsVisible() then pcall(UpdateEntry, entry) end
            end
        end
    end
    local viewer = lf and lf.ApplicationViewer
    if viewer and viewer:IsVisible() then
        for member in pairs(extras) do
            local parent = member:IsVisible() and member:GetParent()
            if parent then pcall(UpdateMember, member, parent.applicantID, member.memberIdx) end
        end
    end
end

function GF:Refresh()
    if not self.watching then
        self.watching = true
        GUI:RegisterEvent("ADDON_LOADED", GF, function(_, _, name)
            if name == "Blizzard_GroupFinder" then GF:Hook() end
        end)
    end
    self:Hook()
    self:Redraw()
end

function GF:Disable()
    GUI:UnregisterAllEvents(GF)
    self.watching = false
    for _, fs in pairs(labels) do fs:Hide() end
    for member in pairs(extras) do HideExtras(member) end
end
