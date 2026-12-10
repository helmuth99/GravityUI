-------------------------------------------------------------------------------
-- GravityUI - Quest Tracker: extras
--   * Sounds        a sound when a quest objective is finished and when a
--                   quest is ready to turn in (quest log snapshots, no hooks)
--   * Wowhead link  extra entry in the tracker's quest right-click menu
--                   (Menu.ModifyMenu); the URL opens in a copy box
--   * Quest item key a key that uses the quest item of the focused / nearest
--                   tracked quest (own secure button, override binding set
--                   out of combat only)
-------------------------------------------------------------------------------
local _, GUI = ...
local QT = GUI:GetModule("QuestTracker")

local DB = QT.DB

-------------------------------------------------------------------------------
-- Sounds
-------------------------------------------------------------------------------
local snap = {}          -- questID -> { done = n, complete = bool } (entries reused)
local scanSeen = {}      -- scratch: quests seen by the running scan
local snapReady = false

local function Play(name)
    local path = name and name ~= "None" and GUI.Media:Sound(name)
    if path then PlaySoundFile(path, "Master") end
end

local function SoundsWanted()
    local s = DB().sounds
    return QT:IsEnabled() and ((s.objective and s.objective ~= "None") or (s.quest and s.quest ~= "None"))
end

local function ScanQuests()
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries) then return end
    local s = DB().sounds
    local objectiveDone, questDone = false, false
    local seen = scanSeen
    wipe(seen)
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        local id = info and not info.isHeader and QT.Num(info.questID)
        if id then
            seen[id] = true
            local n = 0
            local objectives = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
            if type(objectives) == "table" then
                for _, o in ipairs(objectives) do
                    if type(o) == "table" and o.finished == true then n = n + 1 end
                end
            end
            local complete = C_QuestLog.IsComplete(id) and true or false
            local prev = snap[id]
            if snapReady and prev then
                if complete and not prev.complete then
                    questDone = true
                elseif n > prev.done then
                    objectiveDone = true
                end
            end
            if prev then
                prev.done, prev.complete = n, complete
            else
                snap[id] = { done = n, complete = complete }
            end
        end
    end
    for id in pairs(snap) do
        if not seen[id] then snap[id] = nil end
    end
    wipe(seen)
    snapReady = true
    if questDone then Play(s.quest) elseif objectiveDone then Play(s.objective) end
end

local scanPending = false
local function FlushScan()
    scanPending = false
    if SoundsWanted() then ScanQuests() end
end

local function QueueScan()
    if scanPending then return end
    scanPending = true
    C_Timer.After(0.3, FlushScan)
end

local Sounds = {}
local function UpdateSounds()
    if SoundsWanted() then
        GUI:RegisterEvent("QUEST_LOG_UPDATE", Sounds, QueueScan)
        GUI:RegisterEvent("QUEST_ACCEPTED", Sounds, QueueScan)
        if not snapReady then QueueScan() end
    else
        GUI:UnregisterEvent("QUEST_LOG_UPDATE", Sounds)
        GUI:UnregisterEvent("QUEST_ACCEPTED", Sounds)
        wipe(snap)
        snapReady = false
    end
end

function QT:TestSound(kind)
    Play(DB().sounds[kind])
end

-------------------------------------------------------------------------------
-- Wowhead link (tracker right-click menu)
-------------------------------------------------------------------------------
local LOCALES = {
    deDE = "de", frFR = "fr", esES = "es", esMX = "es", ptBR = "pt", ruRU = "ru",
    itIT = "it", koKR = "ko", zhCN = "cn", zhTW = "tw",
}

function QT:WowheadURL(questID)
    local l = DB().links
    local lang = l.locale and LOCALES[GetLocale and GetLocale() or ""] or nil
    return ("https://www.wowhead.com/%squest=%d%s"):format(lang and (lang .. "/") or "", questID,
        l.comments and "#comments" or "")
end

StaticPopupDialogs["GRAVITYUI_QT_LINK"] = {
    text = "Wowhead link - press Ctrl+C to copy",
    button1 = CLOSE or "Close",
    hasEditBox = true,
    editBoxWidth = 320,
    OnShow = function(self, data)
        local eb = self.EditBox or self.editBox
        if eb then
            eb:SetText(data or "")
            eb:HighlightText()
            eb:SetFocus()
        end
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local hoverQuest          -- quest of the block header the mouse is on
local menuHooked = false

local function HookMenu()
    if menuHooked then return end
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("OnQuestBlockHeader.OnEnter", function(_, _, questID, entering)
            local id = QT.Num(questID)
            if entering and id then hoverQuest = id elseif not entering and hoverQuest == id then hoverQuest = nil end
        end, QT)
    end
    if not (Menu and Menu.ModifyMenu) then return end
    menuHooked = true
    Menu.ModifyMenu("MENU_QUEST_OBJECTIVE_TRACKER", function(_, root)
        if not (QT:IsEnabled() and DB().links.enabled) then return end
        local id = hoverQuest
        if not id then return end
        root:CreateDivider()
        root:CreateButton("Wowhead link", function()
            StaticPopup_Show("GRAVITYUI_QT_LINK", nil, nil, QT:WowheadURL(id))
        end)
    end)
end

-------------------------------------------------------------------------------
-- Quest item key
-------------------------------------------------------------------------------
local BUTTON = "GravityUIQuestItemButton"
local itemButton, boundKey

local function ItemButton()
    if not itemButton then
        itemButton = CreateFrame("Button", BUTTON, UIParent, "SecureActionButtonTemplate")
        itemButton:SetSize(1, 1)
        itemButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -100, 100)
        itemButton:RegisterForClicks("AnyUp", "AnyDown")
        itemButton:SetAttribute("type", "item")
        itemButton:Hide()
    end
    return itemButton
end

-- quest item of the super-tracked quest, else the nearest watched quest,
-- else the first quest item in the log
local function BestItem()
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and GetQuestLogSpecialItemInfo) then return nil end
    local focus = QT.SuperTracked()
    local best, bestDist, first
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        local id = info and not info.isHeader and QT.Num(info.questID)
        if id then
            local link = GetQuestLogSpecialItemInfo(i)
            local itemID = type(link) == "string" and tonumber(link:match("item:(%d+)"))
            if itemID then
                if id == focus then return itemID end
                first = first or itemID
                local watched = C_QuestLog.GetQuestWatchType and C_QuestLog.GetQuestWatchType(id)
                if watched then
                    local dist = C_QuestLog.GetDistanceSqToQuest and QT.Num(C_QuestLog.GetDistanceSqToQuest(id))
                    dist = dist or math.huge
                    if not best or dist < bestDist then best, bestDist = itemID, dist end
                end
            end
        end
    end
    return best or first
end

local function ApplyItemKey()
    GUI:RunOOC(function()
        local k = DB().itemKey
        local want = QT:IsEnabled() and k.enabled and type(k.key) == "string" and k.key ~= ""
        local item = want and BestItem() or nil
        if item then
            local btn = ItemButton()
            btn:SetAttribute("item", "item:" .. item)
            if boundKey ~= k.key then
                ClearOverrideBindings(btn)
                SetOverrideBindingClick(btn, true, k.key, BUTTON, "LeftButton")
                boundKey = k.key
            end
        elseif itemButton and boundKey then
            ClearOverrideBindings(itemButton)
            itemButton:SetAttribute("item", nil)
            boundKey = nil
        end
    end, "qt:itemkey")
end

local Items = {}
local itemPending = false
local function QueueItemKey()
    if itemPending then return end
    itemPending = true
    C_Timer.After(0.5, function()
        itemPending = false
        ApplyItemKey()
    end)
end

local function UpdateItemKey()
    local k = DB().itemKey
    local on = QT:IsEnabled() and k.enabled and type(k.key) == "string" and k.key ~= ""
    for _, ev in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN",
        "SUPER_TRACKING_CHANGED", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA" }) do
        if on then GUI:RegisterEvent(ev, Items, QueueItemKey) else GUI:UnregisterEvent(ev, Items) end
    end
    if on or boundKey then ApplyItemKey() end
end

-- key names from a key press ("ALT-CTRL-SHIFT-X", Blizzard's order)
function QT.KeyName(key)
    if not key or key == "" or key:find("SHIFT$") or key:find("CTRL$") or key:find("ALT$") then return nil end
    local mods = ""
    if IsAltKeyDown() then mods = mods .. "ALT-" end
    if IsControlKeyDown() then mods = mods .. "CTRL-" end
    if IsShiftKeyDown() then mods = mods .. "SHIFT-" end
    return mods .. key
end

-------------------------------------------------------------------------------
function QT:UpdateExtras()
    UpdateSounds()
    if self:IsEnabled() and DB().links.enabled then HookMenu() end
    UpdateItemKey()
end
