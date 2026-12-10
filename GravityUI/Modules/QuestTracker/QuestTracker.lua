-------------------------------------------------------------------------------
-- GravityUI - Quest Tracker
-- Restyles Blizzard's objective tracker (ObjectiveTrackerFrame, an Edit Mode
-- system frame) and adds positioning, visibility rules and quest extras.
-- Blizzard keeps building and laying out every block; this module only
-- changes the look of what Blizzard drew.
--
--   QuestTracker.lua  module, defaults, shared helpers, tracker discovery,
--                     quest classification cache, hooks, lifecycle
--   Skin.lua          headers, quest blocks, lines, bars, item buttons, POI
--   Position.lua      GravityUI Edit Mode mover, height, scale, clamping
--   Visibility.lua    fade rules (shared fade with Quality of Life, Mythic+)
--   Extras.lua        quest sounds, Wowhead links, quest item key
--   Options.lua       options page + Edit Mode panel tabs
--
-- Taint rules (12.x: the tracker is laid out by secure Blizzard code, in
-- combat too, and its scenario part reads secret aura values):
--   * nothing is written onto Blizzard frames or tables; per-frame state lives
--     in weak tables (GUI.Utils.WeakTable)
--   * hooksecurefunc / HookScript only, no method replacement, no SetScript
--   * Blizzard's tracker update / layout / collapse methods are never called
--     from here (they would run Blizzard's quest machinery under addon taint)
--   * hooks only queue work; the restyle runs one frame later, outside
--     Blizzard's layout pass
--   * the scenario and widget trackers share Blizzard's UI widget pool with
--     tooltips: only their headers are styled, their blocks are never touched
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local function Text(size, outline)
    return { font = "", outline = outline or "global", size = size }
end

local QT = GUI:NewModule("QuestTracker", {
    label = "Quest Tracker",
    desc  = "Restyles and positions Blizzard's objective tracker.",
    key   = "questtracker",
    order = 52,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        skin           = true,         -- restyle headers, quests, bars (off = Blizzard look, behaviour only)
        hideMainHeader = true,         -- the "All Objectives" header
        clamp          = true,         -- keep the tracker on screen

        headers = {
            color = "accent", custom = { 1, 1, 1 },      -- accent | class | custom
            tintButtons = true,                          -- collapse buttons in the header color
            clickAnywhere = true,                        -- the whole header toggles its section
        },
        divider = {
            show = true, size = 2, offset = 0, alpha = 1,
            color = "accent", custom = { 0.047, 0.824, 0.624 },
        },
        colors = {
            title     = { 1.000, 0.910, 0.471 },
            focus     = { 0.871, 0.251, 1.000 },        -- super-tracked quest
            complete  = { 0.251, 1.000, 0.349 },        -- quest ready to turn in
            objective = { 0.720, 0.720, 0.720 },
            objectiveDone = { 0.450, 0.800, 0.450 },     -- finished objective lines
            hover = true,                                -- brighten titles on mouseover
        },
        titleWrap = true,
        poi = { show = true, scale = 0.75 },             -- Blizzard's round quest buttons
        typeIcons = true,                                -- campaign / important / ... icons when POI buttons are hidden
        bars = {
            style = true, texture = "", color = "accent", custom = { 0.20, 0.60, 1.00 },
            timer = { 1.00, 0.82, 0.20 }, bg = { 0.12, 0.12, 0.12, 0.85 }, border = 1,
        },
        itemButtons = { style = true },
        background = {
            show = false, color = { 0.035, 0.035, 0.035, 0.75 },
            border = 0, borderColor = { 0, 0, 0, 1 }, accentLine = false,
        },
        texts = {
            header    = Text(14),
            title     = Text(14),
            objective = Text(12),
            bar       = Text(11),
        },
        visibility = {
            mode = "always",          -- always | mouseover | combat | nocombat | never
            encounter = "off",        -- off | raid | all: hidden during boss encounters
        },
        move   = false,               -- follow the GravityUI Edit Mode element
        scale  = 1,
        sounds = { objective = "None", quest = "None" },
        links  = { enabled = false, locale = false, comments = false },
        itemKey = { enabled = false, key = "" },
    },
})

QT.MOVER = "QuestTracker"

local function DB()
    return GUI.db.profile.questtracker
end
QT.DB = DB

-------------------------------------------------------------------------------
-- Shared helpers
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue or function() return false end

-- plain number or nil (never compares a secret value)
function QT.Num(v)
    if v == nil or issecretvalue(v) or type(v) ~= "number" then return nil end
    return v
end

-- color by mode: "accent" | "class" | "custom"
function QT.ModeColor(mode, custom)
    if mode == "class" then
        local _, class = UnitClass("player")
        return U.ClassColor(class)
    elseif mode == "custom" and type(custom) == "table" then
        return custom[1] or 1, custom[2] or 1, custom[3] or 1
    end
    return GUI.Theme:Accent()
end

function QT.Color(c, fallback)
    c = type(c) == "table" and c or fallback or { 1, 1, 1 }
    return c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1
end

-- the tracker (nil until Blizzard_ObjectiveTracker is loaded)
function QT.Frame()
    local f = _G.ObjectiveTrackerFrame
    if type(f) == "table" and f.GetObjectType then return f end
    return nil
end

-- plain widget methods (Edit Mode systems override SetPoint / ClearAllPoints /
-- SetScale in Lua; calling the overrides from addon code taints their pass)
local base
function QT.Base()
    if not base then
        local meta = getmetatable(CreateFrame("Frame")).__index
        base = { SetPoint = meta.SetPoint, ClearAllPoints = meta.ClearAllPoints, SetScale = meta.SetScale }
    end
    return base
end

-------------------------------------------------------------------------------
-- Tracker modules (12.x): ObjectiveTrackerFrame.modules is authoritative,
-- the named list catches modules added before / without the container.
-------------------------------------------------------------------------------
local NAMED_MODULES = {
    "ScenarioObjectiveTracker", "UIWidgetObjectiveTracker", "CampaignQuestObjectiveTracker",
    "QuestObjectiveTracker", "AdventureObjectiveTracker", "AchievementObjectiveTracker",
    "MonthlyActivitiesObjectiveTracker", "InitiativeTasksObjectiveTracker", "ProfessionsRecipeTracker",
    "BonusObjectiveTracker", "WorldQuestObjectiveTracker",
}

-- render through Blizzard's shared UI widget pool: header only
function QT.IsWidgetModule(m)
    return m ~= nil and (m == _G.ScenarioObjectiveTracker or m == _G.UIWidgetObjectiveTracker)
end

local seenScratch = {}
function QT.EachModule(fn)
    wipe(seenScratch)
    local otf = QT.Frame()
    local list = otf and otf.modules
    if type(list) == "table" then
        for _, m in ipairs(list) do
            if type(m) == "table" and m.GetObjectType and not seenScratch[m] then
                seenScratch[m] = true
                fn(m)
            end
        end
    end
    for _, name in ipairs(NAMED_MODULES) do
        local m = _G[name]
        if type(m) == "table" and m.GetObjectType and not seenScratch[m] then
            seenScratch[m] = true
            fn(m)
        end
    end
end

-- every active block of a (non-widget) module: usedBlocks[template][id]
function QT.EachBlock(m, fn)
    local used = m.usedBlocks
    if type(used) ~= "table" then return end
    for _, blocks in pairs(used) do
        if type(blocks) == "table" then
            for _, block in pairs(blocks) do
                if type(block) == "table" and block.GetObjectType then fn(block) end
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Quest classification cache: refreshed from quest log events only, never
-- on the skin path (keeps quest APIs out of Blizzard's layout pass).
-------------------------------------------------------------------------------
local classes = {}        -- questID -> { key, done } (entries reused across refreshes)
local superTracked        -- questID or nil

local function Classify(questID, info)
    local key = "normal"
    if C_CampaignInfo and C_CampaignInfo.IsCampaignQuest and C_CampaignInfo.IsCampaignQuest(questID) then
        key = "campaign"
    else
        local cls = info and info.questClassification
        local QC = Enum and Enum.QuestClassification
        if cls and QC then
            if cls == QC.Important then key = "important"
            elseif cls == QC.Legendary then key = "legendary"
            elseif cls == QC.Campaign then key = "campaign"
            elseif cls == QC.Recurring then key = "recurring"
            elseif QC.Meta and cls == QC.Meta then key = "meta" end
        end
        if key == "normal" and info then
            if info.frequency == 1 or info.frequency == 2 then key = "recurring" end
        end
    end
    local done = C_QuestLog.IsComplete and C_QuestLog.IsComplete(questID) and true or false
    return key, done
end

-- returns true when anything the skin reads changed (class, done, quest
-- list, super-tracked quest)
local classSeen = {}
function QT:RefreshClasses()
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return false end
    local changed = false
    wipe(classSeen)
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        local id = info and not info.isHeader and QT.Num(info.questID)
        if id then
            classSeen[id] = true
            local key, done = Classify(id, info)
            local e = classes[id]
            if not e then
                classes[id] = { key = key, done = done }
                changed = true
            elseif e.key ~= key or e.done ~= done then
                e.key, e.done = key, done
                changed = true
            end
        end
    end
    for id in pairs(classes) do
        if not classSeen[id] then
            classes[id] = nil
            changed = true
        end
    end
    local st = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and QT.Num(C_SuperTrack.GetSuperTrackedQuestID())
    st = (st and st ~= 0) and st or nil
    if st ~= superTracked then
        superTracked = st
        changed = true
    end
    return changed
end

function QT.QuestClass(questID)
    return questID and classes[questID]
end

function QT.SuperTracked()
    return superTracked
end

-------------------------------------------------------------------------------
-- Deferred work: hooks only queue; one flush per frame
-------------------------------------------------------------------------------
-- QT:Queue()        full sweep (settings, quest classes, tracker show, ...)
-- QT:Queue(module)  only that tracker module changed (its Update / AddBlock)
-- In combat the flush runs at most every COMBAT_GAP seconds (AddBlock still
-- restyles its block right away, so nothing flashes Blizzard's colors).
local COMBAT_GAP = 0.25
local pending = false
local fullPending = false
local dirtyModules = {}   -- module -> true (modules are permanent frames)
local lastFlush = 0

local function Flush()
    pending = false
    if not QT:IsEnabled() then
        fullPending = false
        wipe(dirtyModules)
        return
    end
    if InCombatLockdown() then
        local wait = lastFlush + COMBAT_GAP - GetTime()
        if wait > 0 then
            pending = true
            C_Timer.After(wait, Flush)
            return
        end
    end
    lastFlush = GetTime()
    local full = fullPending
    fullPending = false
    QT:HookModules()
    if QT.Sweep then
        if full then QT:Sweep() else QT:Sweep(dirtyModules) end
    end
    wipe(dirtyModules)
    if QT.UpdateVisibility then QT:UpdateVisibility() end
end

function QT:Queue(module)
    if module then dirtyModules[module] = true else fullPending = true end
    if pending then return end
    pending = true
    C_Timer.After(0, Flush)
end

local classPending = false
local function FlushClasses()
    classPending = false
    if not QT:IsEnabled() then return end
    -- quest log events fire constantly; only a real change needs a sweep
    if QT:RefreshClasses() then QT:Queue() end
end

function QT:QueueClasses()
    if classPending then return end
    classPending = true
    C_Timer.After(0.25, FlushClasses)
end

-------------------------------------------------------------------------------
-- Hooks (installed once per object; every hook checks the module state)
-------------------------------------------------------------------------------
local hooked = U.WeakTable()

local function HookOnce(obj, method, fn)
    if type(obj) ~= "table" or type(obj[method]) ~= "function" then return end
    local set = hooked[obj]
    if not set then
        set = {}
        hooked[obj] = set
    end
    if set[method] then return end
    set[method] = true
    hooksecurefunc(obj, method, fn)
end
QT.HookOnce = HookOnce

-- tracker-wide changes (module added, tracker shown, a section collapsed)
local function OnTrackerChange()
    if QT:IsEnabled() then QT:Queue() end
end

-- one module re-laid itself out: only that module is swept
local function OnModuleUpdate(m)
    if QT:IsEnabled() then QT:Queue(m) end
end

-- AddBlock: the cheap pass (fonts / colors of that block) runs right away so
-- pooled blocks do not flash Blizzard's colors; everything else is queued
local function OnAddBlock(m, block)
    if not QT:IsEnabled() then return end
    if QT.QuickStyleBlock and type(block) == "table" then QT:QuickStyleBlock(block) end
    QT:Queue(m)
end

local function HookModule(m)
    HookOnce(m, "Update", OnModuleUpdate)
    if m.Header then HookOnce(m.Header, "SetCollapsed", OnTrackerChange) end
    if not QT.IsWidgetModule(m) then HookOnce(m, "AddBlock", OnAddBlock) end
end

function QT:HookModules()
    self.EachModule(HookModule)
end

local trackerHooked = false
function QT:HookTracker()
    local otf = self.Frame()
    if not otf or trackerHooked then return end
    trackerHooked = true
    -- modules are added after login: hook them one frame later
    HookOnce(otf, "AddModule", OnTrackerChange)
    if otf.Header then HookOnce(otf.Header, "SetCollapsed", OnTrackerChange) end
    otf:HookScript("OnShow", OnTrackerChange)
    if self.HookPosition then self:HookPosition(otf) end
    if self.HookVisibility then self:HookVisibility(otf) end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
-- every settings change (options window / Edit Mode panel) lands here
function QT:Refresh()
    if not GUI.db or not self:IsEnabled() then return end
    if self.BumpStyle then self:BumpStyle() end
    if self.ApplyPosition then self:SetupMover() end
    if self.ApplyClamp then self:ApplyClamp() end
    if self.UpdateExtras then self:UpdateExtras() end
    self:Queue()
end

local function Setup()
    if not QT:IsEnabled() or not QT.Frame() then return false end
    QT:HookTracker()
    QT:HookModules()
    QT:RefreshClasses()
    QT:Refresh()
    -- Blizzard fills the tracker over the first seconds after login
    C_Timer.After(0.5, function() QT:Queue() end)
    C_Timer.After(2, function() QT:Queue() end)
    return true
end

local function QuestEvent() QT:QueueClasses() end

function QT:OnEnable()
    self:RegisterEvent("QUEST_LOG_UPDATE", QuestEvent)
    self:RegisterEvent("QUEST_ACCEPTED", QuestEvent)
    self:RegisterEvent("QUEST_REMOVED", QuestEvent)
    self:RegisterEvent("QUEST_WATCH_LIST_CHANGED", QuestEvent)
    self:RegisterEvent("PLAYER_ENTERING_WORLD", function()
        QT:QueueClasses()
        if QT.OnEnterWorld then QT:OnEnterWorld() end
    end)
    self:RegisterEvent("SUPER_TRACKING_CHANGED", function()
        local st = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and QT.Num(C_SuperTrack.GetSuperTrackedQuestID())
        superTracked = (st and st ~= 0) and st or nil
        QT:Queue()
    end)
    if not Setup() then
        self:RegisterEvent("ADDON_LOADED", function(_, _, name)
            if name == "Blizzard_ObjectiveTracker" and Setup() then QT:UnregisterEvent("ADDON_LOADED") end
        end)
    end
    if self.EnableVisibility then self:EnableVisibility() end
end

function QT:OnDisable()
    -- events are already unregistered by the module system
    if self.BumpStyle then self:BumpStyle() end
    if self.Sweep then self:Sweep() end          -- module off: everything back to Blizzard's look
    if self.DisablePosition then self:DisablePosition() end
    if self.DisableVisibility then self:DisableVisibility() end
    if self.UpdateExtras then self:UpdateExtras() end
end

function QT:OnProfileChanged()
    self:Refresh()
    if self.UpdateVisibility then self:UpdateVisibility() end
end

GUI:On("THEME_CHANGED", QT, function()
    if QT:IsEnabled() then QT:Refresh() end
end)

GUI:On("COLORS_CHANGED", QT, function()
    if QT:IsEnabled() then QT:Refresh() end
end)

GUI:On("UI_SCALE_APPLIED", QT, function()
    if QT:IsEnabled() then QT:Refresh() end
end)

GUI:On("PROFILE_SECTION_RESET", QT, function(_, _, key)
    if key == "questtracker" and QT:IsEnabled() then QT:OnProfileChanged() end
end)
