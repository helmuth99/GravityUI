-------------------------------------------------------------------------------
-- GravityUI - Quality of Life (core)
-- Small automation and interface helpers. Every feature is switched on its
-- own and applies live (no reload). Options: General + Autohide tabs
-- (Modules/QualityOfLife/Options.lua).
--
-- Feature registry (used by the other files of this module):
--   local F = Q:Feature("fastLoot", { Update = function(f, active) ... end })
--   Q:Update("fastLoot")       -- re-apply one feature after its setting changed
--   Q:UpdateAll()              -- module enable / disable / profile change
-- Update(f, active) receives active = module enabled; it reads its own
-- settings and (un)registers its events with the feature table as owner.
--
-- Taint rules for every file of this module (Midnight 12.x):
--   * nothing is written onto Blizzard frames or tables: per-frame state
--     lives in weak tables (GUI.Utils.WeakTable / FrameData)
--   * hooksecurefunc / HookScript only, never SetScript on Blizzard frames
--   * Blizzard frames are faded with alpha (Q.Fade); mouse changes on
--     protected frames only happen out of combat; no Hide() of Edit Mode
--     managed frames
--   * event payloads may be secret values: checked with Q.Secret before
--     they are compared or indexed
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local Q = GUI:NewModule("QualityOfLife", {
    label = "Quality of Life",
    desc  = "Automation, convenience and autohide options for the default interface.",
    key   = "qol",
    order = 55,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        -- Looting & Containers
        fastLoot = false,
        openContainers = false,
        openExcludeWarbound = true,
        openHoldCappedPayouts = false,
        bonusRollConfirm = true,
        bonusRollConfirmPass = false,
        -- Merchants & Repair
        sellJunk = true,
        autoRepair = "personal",            -- "off" | "personal" | "guild"
        bulkBuy = false,                    -- Shift-click: quantity window, buys past the stack size (BulkBuy.lua)
        -- Auction House
        ahCurrentExpansion = false,
        -- Collections & Trainers
        trainAll = false,
        unwrapCollections = false,
        -- Quests
        questAccept = false,
        questTurnIn = false,
        questShiftPause = true,
        questSkipTrivial = false,
        -- Dialogs & Cinematics
        gossipSingle = false,
        gossipShiftSkip = true,
        gossipNoInstance = true,
        gossipIgnoreTrivial = false,
        cinematicKeys = true,
        cinematicAuto = false,
        deleteFill = true,
        -- Death & Safety
        releaseProtect = true,
        releaseHold = 1,
        autoRes = false,
        autoResCombat = false,
        -- Social & Group
        acceptInvites = "off",              -- "off" | "all" | "friends" | "guild" | "both"
        roleCheck = false,
        whisperInvite = false,
        whisperAll = false,
        whisperFriends = true,
        whisperGuild = true,
        whisperKeywords = "inv, invite",
        -- Dungeons & Mythic+
        insertKeystone = true,
        lfgDoubleClick = true,
        signupNote = false,
        signupNoteText = "",
        resetAnnounce = false,
        resetMessage = "",
        -- Difficulty (v1 "Instant Dungeon / Raid Mythic")
        difficultyDungeonMythic = false,
        difficultyRaidMythic = false,
        difficultyNotify = true,
        -- Interface
        preyBar = false,
        preyBarStyle = {
            position = "widget",               -- "widget" (below Blizzard's prey widget) | "own" (Edit Mode)
            width = 160, height = 14,
            title = true,
            font = "", outline = "global", size = 10,
            color = "accent",                   -- "accent" | "custom"
            customColor = { 0.85, 0.15, 0.15, 1 },
        },
        mapCoords = false,
        durability = false,
        durabilityThreshold = 25,
        durabilityCombat = false,           -- also show it in combat
        durabilityText = { font = "", outline = "global", size = 18, color = { 1, 0.31, 0.31, 1 } },
        -- Cosmetics
        transforms = false,
        transformCats = { professions = true, holiday = true, toys = true, items = true },

        -- Autohide tab
        autohide = {
            tracker = {
                always = false,
                mythicPlus = false, mythicDungeon = false, heroicDungeon = false, normalDungeon = false,
                followerDungeon = false, delve = false, raid = false, pvp = false, arena = false,
            },
            minigame = false,
            raidManager = false,
            buffCollapse = false,
            talkingHead = false,
            talkingHeadMute = false,
            mapBlackout = false,
            lootHistory = false,
            lootHistoryMode = "hide",       -- "hide" | "close"
            lootHistoryDelay = 5,
            lootToasts = false,
            achievementToasts = false,
            errors = false,
            errorsCombatOnly = false,
            tutorials = false,
            screenshot = false,
            guildPrivacy = false,
        },
    },
})

local function DB()
    return GUI.db.profile.qol
end
Q.DB = DB

function Q:AH()
    return DB().autohide
end

-------------------------------------------------------------------------------
-- Feature registry
-------------------------------------------------------------------------------
Q.features, Q.order = {}, {}

function Q:Feature(key, def)
    def.key = key
    self.features[key] = def
    self.order[#self.order + 1] = def
    return def
end

-- features without WoW Forever content (keystones, group finder premades,
-- bonus rolls, Mythic difficulties, expansion AH filter, Prey hunts): always
-- inactive there; their settings stay in the profile
Q.FOREVER_OFF = {
    insertKeystone = true, lfgDoubleClick = true, signupNote = true, bonusRollConfirm = true,
    difficulty = true, ahCurrentExpansion = true, preyBar = true,
}
-- option rows hidden on WoW Forever (settings keys of the toggles)
Q.FOREVER_HIDE = {
    insertKeystone = true, lfgDoubleClick = true, signupNote = true, bonusRollConfirm = true,
    bonusRollConfirmPass = true, ahCurrentExpansion = true, difficultyNotify = true,
    openExcludeWarbound = true, openHoldCappedPayouts = true, preyBar = true,
    mythicPlus = true, delve = true,   -- objective tracker autohide rows
}

function Q:Update(key)
    local f = self.features[key]
    if not (f and f.Update) then return end
    local active = self:IsEnabled()
    if GUI.isForever and self.FOREVER_OFF[key] then active = false end
    local ok, err = pcall(f.Update, f, active)
    if not ok then geterrorhandler()(err) end
end

function Q:UpdateAll()
    for _, f in ipairs(self.order) do self:Update(f.key) end
end

function Q:OnEnable() self:UpdateAll() end
function Q:OnDisable() self:UpdateAll() end   -- features see active = false and switch off
function Q:OnProfileChanged() self:UpdateAll() end

-- setting setter used by the options: writes, then re-applies the feature(s)
function Q:Set(tbl, key, value, ...)
    tbl[key] = value
    for i = 1, select("#", ...) do self:Update((select(i, ...))) end
end

-------------------------------------------------------------------------------
-- Shared helpers
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue

function Q.Secret(v)
    return issecretvalue and issecretvalue(v) or false
end

-- registers / unregisters a list of events for a feature owner
function Q.Events(owner, on, handler, ...)
    for i = 1, select("#", ...) do
        local ev = select(i, ...)
        if on then GUI:RegisterEvent(ev, owner, handler) else GUI:UnregisterEvent(ev, owner) end
    end
end

function Q.InInstance()
    if not IsInInstance then return false, "none" end
    local inside, kind = IsInInstance()
    return inside and true or false, kind or "none"
end

-- GetInstanceInfo -> instanceType, difficultyID, instanceID (nil-safe)
function Q.Instance()
    if not GetInstanceInfo then return "none", 0, 0 end
    local _, kind, diff, _, _, _, _, instanceID = GetInstanceInfo()
    return kind or "none", tonumber(diff) or 0, tonumber(instanceID) or 0
end

function Q.InChallenge()
    return C_ChallengeMode and C_ChallengeMode.IsChallengeModeActive and C_ChallengeMode.IsChallengeModeActive() and true or false
end

-- chat message (C_ChatInfo.SendChatMessage on current clients)
function Q.Send(msg, channel)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or rawget(_G, "SendChatMessage")
    if send then pcall(send, msg, channel) end
end

-- runs fn once the Blizzard addon is loaded (now, or on its ADDON_LOADED)
local waiting, waitOwner = {}, {}
function Q.WhenLoaded(addon, fn)
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(addon)
    if loaded then
        local ok, err = pcall(fn)
        if not ok then geterrorhandler()(err) end
        return
    end
    waiting[addon] = waiting[addon] or {}
    table.insert(waiting[addon], fn)
    GUI:RegisterEvent("ADDON_LOADED", waitOwner, function(_, _, name)
        local list = waiting[name]
        if not list then return end
        waiting[name] = nil
        for _, f in ipairs(list) do
            local ok, err = pcall(f)
            if not ok then geterrorhandler()(err) end
        end
        if not next(waiting) then GUI:UnregisterEvent("ADDON_LOADED", waitOwner) end
    end)
end

-- hooksecurefunc once per (table, method, tag) - never twice on the same target
local hookedOnce = U.WeakTable()
local globalHooks = {}
function Q.HookOnce(tbl, method, tag, fn)
    if type(tbl) == "string" then
        -- global function: Q.HookOnce("Name", tag, fn)
        local name = tbl
        tag, fn = method, tag
        local id = name .. ":" .. tag
        if globalHooks[id] then return true end
        if type(_G[name]) ~= "function" then return false end
        globalHooks[id] = true
        hooksecurefunc(name, fn)
        return true
    end
    if not tbl or type(tbl[method]) ~= "function" then return false end
    local set = hookedOnce[tbl]
    if not set then
        set = {}
        hookedOnce[tbl] = set
    end
    local id = method .. ":" .. tag
    if set[id] then return true end
    set[id] = true
    hooksecurefunc(tbl, method, fn)
    return true
end

-- HookScript once per (frame, script, tag)
local scriptHooked = U.WeakTable()
function Q.HookScriptOnce(frame, script, tag, fn)
    if not (frame and frame.HookScript) then return false end
    local set = scriptHooked[frame]
    if not set then
        set = {}
        scriptHooked[frame] = set
    end
    local id = script .. ":" .. tag
    if set[id] then return true end
    set[id] = true
    frame:HookScript(script, fn)
    return true
end

-------------------------------------------------------------------------------
-- Fade: hides Blizzard frames with alpha (Edit Mode / combat safe).
--   Q.Fade:Set(frame, "reason", on, { mouse = true, extra = { children } })
-- Several reasons can hold the same frame; the frame shows again (alpha 1,
-- original mouse state) when the last reason lets go. Blizzard setting the
-- alpha back is caught by a SetAlpha post-hook. While Blizzard's Edit Mode is
-- open every faded frame is shown so it can be placed.
-------------------------------------------------------------------------------
local Fade = {}
Q.Fade = Fade

local fstate = U.WeakTable()    -- frame -> { reasons = {}, faded = bool, mouse = {frame -> bool} }
local guard = false
local editMode = false

local function Wanted(frame)
    local s = fstate[frame]
    return s and next(s.reasons) ~= nil and not editMode
end

local function SetMouse(frame, s, off)
    s.mouse = s.mouse or {}
    local targets = { frame }
    if s.extra then for _, c in ipairs(s.extra) do targets[#targets + 1] = c end end
    for _, t in ipairs(targets) do
        if t and t.EnableMouse and t.IsMouseEnabled then
            local apply = function()
                if off then
                    if s.mouse[t] == nil then s.mouse[t] = t:IsMouseEnabled() and true or false end
                    t:EnableMouse(false)
                elseif s.mouse[t] ~= nil then
                    t:EnableMouse(s.mouse[t])
                    s.mouse[t] = nil
                end
            end
            if t.IsProtected and t:IsProtected() then
                GUI:RunOOC(function()
                    -- state may have changed while waiting for combat to end
                    if (Wanted(frame) and true or false) == off then apply() end
                end, "qolfade:" .. tostring(t) .. ":mouse")
            else
                apply()
            end
        end
    end
end

local function Apply(frame)
    local s = fstate[frame]
    if not s or guard then return end
    guard = true
    if Wanted(frame) then
        -- no GetAlpha() test: it can be secret (oUF range -> SetAlphaFromBoolean)
        frame:SetAlpha(0)
        s.faded = true
        if s.useMouse then SetMouse(frame, s, true) end
    elseif s.faded then
        s.faded = false
        frame:SetAlpha(1)
        if s.useMouse then SetMouse(frame, s, false) end
    end
    guard = false
end

function Fade:Set(frame, reason, on, opts)
    if not frame or not frame.SetAlpha then return end
    local s = fstate[frame]
    if not s then
        if not on then return end
        s = { reasons = {} }
        fstate[frame] = s
        Q.HookOnce(frame, "SetAlpha", "qolfade", function(f)
            if not guard and Wanted(f) then Apply(f) end
        end)
        -- range fading (oUF range element) sets the alpha this way
        if frame.SetAlphaFromBoolean then
            Q.HookOnce(frame, "SetAlphaFromBoolean", "qolfade", function(f)
                if not guard and Wanted(f) then Apply(f) end
            end)
        end
    end
    if opts then
        if opts.mouse then s.useMouse = true end
        if opts.extra then s.extra = opts.extra end
    end
    s.reasons[reason] = on and true or nil
    Apply(frame)
end

function Fade:IsFaded(frame)
    local s = fstate[frame]
    return s and s.faded or false
end

function Fade:Reapply()
    for frame in pairs(fstate) do Apply(frame) end
end

-- Blizzard Edit Mode: show everything while it is open
local function EditModeChanged(open)
    editMode = open and true or false
    Fade:Reapply()
end
if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("EditMode.Enter", function() EditModeChanged(true) end, Fade)
    EventRegistry:RegisterCallback("EditMode.Exit", function() EditModeChanged(false) end, Fade)
end

-------------------------------------------------------------------------------
-- Small themed on-screen text (durability warning etc.)
-------------------------------------------------------------------------------
function Q.ScreenText(size, point, y)
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(600, size + 10)
    f:SetPoint(point or "TOP", UIParent, point or "TOP", 0, y or -180)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(false)
    local fs = f:CreateFontString(nil, "OVERLAY")
    fs:SetPoint("CENTER")
    GUI.Theme:Bind(fs, function(t, th) th:ApplyFont(t, size, "OUTLINE") end, "font")
    f.text = fs
    f:Hide()
    return f
end
