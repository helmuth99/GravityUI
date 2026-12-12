-------------------------------------------------------------------------------
-- GravityUI - Combat Logging
-- Starts the combat log (Logs\WoWCombatLog.txt, e.g. for Warcraft Logs) when
-- entering the chosen content and stops it after leaving.
--
-- Midnight 12.x notes (verified against current addons / client API):
--   * LoggingCombat([state]) still writes the file; only the in-game combat
--     log events are gone for addons.
--   * Advanced Combat Logging = CVar "advancedCombatLogging" (written via
--     GUI.CVars, out of combat).
--   * Difficulties are classified with GetDifficultyInfo flags, so new IDs
--     (e.g. 233 = Mythic raid since 12.0.7) work without a table update.
--   * LibCombatLogging-1.0 (shipped by other addons) is used when present,
--     so several addons can share the log without stopping each other.
--   * A log the player started (or another addon) is never stopped: only a
--     log this module started is stopped (remembered per character, so it
--     survives a /reload).
-------------------------------------------------------------------------------
local _, GUI = ...

local CL = GUI:NewModule("CombatLogging", {
    label = "Combat Logging",
    desc  = "Automatic combat logging per content type.",
    key   = "combatlogging",
    order = 56,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        -- dungeons
        mplus = false, mythicDungeon = false, heroicDungeon = false, normalDungeon = false,
        timewalking = false, delves = false,
        -- raids
        raidLFR = false, raidNormal = false, raidHeroic = false, raidMythic = false,
        -- pvp
        arena = false, ratedBG = false, blitz = false,
        -- behaviour
        advanced = true,        -- switch Advanced Combat Logging on when a log starts
        notify = true,          -- chat line on start / stop
        stopDelay = 0,          -- seconds to keep logging after leaving
        groupOnly = false,      -- only while in a group (skips solo legacy runs)
    },
})

GUI:RegisterCharDefaults("combatlogging", { owned = false })

local function DB() return GUI.db.profile.combatlogging end
local function CharDB() return GUI.db.char.combatlogging end
CL.DB = DB

local HANDLE = "GravityUI"
local TIMEWALKING = { [24] = true, [33] = true }

-- content keys in display order (options + status). retailOnly = content WoW
-- Forever does not have (hidden there); forever = label used on Forever.
CL.CONTENT = {
    { key = "mplus",         label = "Mythic+",           group = "dungeon", retailOnly = true },
    { key = "mythicDungeon", label = "Mythic dungeons",   group = "dungeon", retailOnly = true },
    { key = "heroicDungeon", label = "Heroic dungeons",   group = "dungeon", retailOnly = true },
    { key = "normalDungeon", label = "Normal dungeons",   group = "dungeon", forever = "Dungeons" },
    { key = "timewalking",   label = "Timewalking",       group = "dungeon", retailOnly = true },
    { key = "delves",        label = "Delves",            group = "dungeon", retailOnly = true },
    { key = "raidMythic",    label = "Mythic raids",      group = "raid", retailOnly = true },
    { key = "raidHeroic",    label = "Heroic raids",      group = "raid", retailOnly = true },
    { key = "raidNormal",    label = "Normal raids",      group = "raid", forever = "Raids" },
    { key = "raidLFR",       label = "Raid Finder (LFR)", group = "raid", retailOnly = true },
    { key = "arena",         label = "Arenas",            group = "pvp", retailOnly = true },
    { key = "ratedBG",       label = "Rated battlegrounds", group = "pvp", retailOnly = true },
    { key = "blitz",         label = "Battleground Blitz", group = "pvp", retailOnly = true },
}
if GUI.isForever then
    for _, c in ipairs(CL.CONTENT) do
        if c.forever then c.label = c.forever end
    end
end
local LABEL = {}
for _, c in ipairs(CL.CONTENT) do LABEL[c.key] = c.label end

-------------------------------------------------------------------------------
-- Logging primitives
-------------------------------------------------------------------------------
local function Lib()
    return LibStub and LibStub("LibCombatLogging-1.0", true) or nil
end

local function IsLogging()
    return LoggingCombat and LoggingCombat() and true or false
end
CL.IsLogging = IsLogging

function CL:Notify(msg)
    if DB().notify then self:Print(msg) end
end

local function EnsureAdvanced()
    if not DB().advanced then return end
    local CV = GUI.CVars
    if CV:Exists("advancedCombatLogging") and not CV:GetBool("advancedCombatLogging") then
        CV:Set("advancedCombatLogging", 1)
    end
end

local stopTimer
local function CancelStop()
    if stopTimer then stopTimer:Cancel() stopTimer = nil end
end

local function Start(label)
    CancelStop()
    local lib = Lib()
    if IsLogging() then
        -- already running: ours from before a /reload, or the player's own
        if CharDB().owned and lib then lib.LoggingCombat(HANDLE, true) end
        return
    end
    EnsureAdvanced()
    if lib then lib.LoggingCombat(HANDLE, true) else LoggingCombat(true) end
    CharDB().owned = IsLogging()
    if CharDB().owned then CL:Notify("Combat logging started (" .. (label or "?") .. ").") end
end

local function Stop()
    CancelStop()
    if not CharDB().owned then return end
    local lib = Lib()
    if lib then
        local _, count = lib.LoggingCombat(HANDLE, false)
        -- the library forgot our handle (reload) and nobody else logs: stop it ourselves
        if IsLogging() and (count or 0) == 0 then LoggingCombat(false) end
    else
        LoggingCombat(false)
    end
    CharDB().owned = false
    if not IsLogging() then CL:Notify("Combat logging stopped.") end
end

-------------------------------------------------------------------------------
-- Content detection
-------------------------------------------------------------------------------
local function InstanceInfo()
    if not GetInstanceInfo then return nil, "none", 0, "" end
    local name, kind, diff, diffName = GetInstanceInfo()
    return name, kind or "none", tonumber(diff) or 0, diffName or ""
end

local function DiffFlags(diff)
    if not (GetDifficultyInfo and diff and diff > 0) then return {} end
    local name, _, isHeroic, isChallenge, displayHeroic, displayMythic, _, isLFR = GetDifficultyInfo(diff)
    return { name = name, heroic = isHeroic or displayHeroic, challenge = isChallenge, mythic = displayMythic, lfr = isLFR }
end

function CL:InstanceKey()
    local name, _, diff = InstanceInfo()
    return tostring(name) .. ":" .. tostring(diff)
end

-- content key of the current zone (nil = nothing to log)
function CL:Classify()
    local _, kind, diff, diffName = InstanceInfo()
    -- WoW Forever: classic content, one difficulty per dungeon / raid
    if GUI.isForever then
        if kind == "party" then return "normalDungeon" end
        if kind == "raid" then return "raidNormal" end
        return nil
    end
    local f = DiffFlags(diff)
    if kind == "party" then
        if f.challenge or diff == 8 or (C_ChallengeMode and C_ChallengeMode.IsChallengeModeActive and C_ChallengeMode.IsChallengeModeActive()) then
            return "mplus"
        end
        if TIMEWALKING[diff] then return "timewalking" end
        if diff == 205 then return nil end                                   -- follower dungeon
        if diff == 23 or f.mythic then return "mythicDungeon" end
        if diff == 2 or f.heroic then return "heroicDungeon" end
        if diff == 1 then return "normalDungeon" end
        return nil
    elseif kind == "raid" then
        if diff == 7 or diff == 17 or f.lfr then return "raidLFR" end
        if TIMEWALKING[diff] then return "timewalking" end
        if diff == 16 or diff == 233 or f.mythic then return "raidMythic" end
        if diff == 15 or diff == 5 or diff == 6 or f.heroic then return "raidHeroic" end
        local n = (diffName or ""):lower()
        if n:find("mythic", 1, true) then return "raidMythic" end
        if n:find("heroic", 1, true) then return "raidHeroic" end
        return "raidNormal"
    elseif kind == "scenario" then
        if diff == 208 then return "delves" end
        return nil
    elseif kind == "arena" then
        return "arena"
    elseif kind == "pvp" then
        local PvP = C_PvP
        if PvP and PvP.IsRatedSoloRBG and PvP.IsRatedSoloRBG() then return "blitz" end
        if PvP and PvP.IsRatedBattleground and PvP.IsRatedBattleground() then return "ratedBG" end
        return nil
    end
    return nil
end

function CL:Wanted()
    if not self:IsEnabled() then return false, nil end
    local key = self:Classify()
    local db = DB()
    if not (key and db[key]) then return false, key end
    if db.groupOnly and not (IsInGroup and IsInGroup()) then return false, key end
    return true, key
end

function CL:Evaluate()
    local want, key = self:Wanted()
    if want and self.manualHold then
        if self.manualHold == self:InstanceKey() then want = false else self.manualHold = nil end
    end
    if want then
        Start(LABEL[key])
    elseif IsLogging() and CharDB().owned then
        local delay = tonumber(DB().stopDelay) or 0
        if delay > 0 and self:IsEnabled() then
            if not stopTimer then
                stopTimer = C_Timer.NewTimer(delay, function()
                    stopTimer = nil
                    if not CL:Wanted() then Stop() end
                end)
            end
        else
            Stop()
        end
    elseif not IsLogging() and CharDB().owned then
        CharDB().owned = false       -- stopped elsewhere (/combatlog, other addon)
    end
    -- open settings views only need a refresh when the shown status changed
    -- (a notify on every roster / zone event started needless rescans, e.g.
    -- the Edit Mode layer scan over every frame)
    local sig = tostring(IsLogging()) .. "|" .. tostring(CharDB().owned) .. "|" .. tostring(want) .. "|"
        .. tostring(key) .. "|" .. tostring(stopTimer ~= nil) .. "|" .. tostring(self:InstanceKey())
    if sig ~= self.lastSig then
        self.lastSig = sig
        GUI:NotifySettingsChanged()
    end
end

local pending = false
local function Schedule(delay)
    if pending then return end
    pending = true
    C_Timer.After(delay or 1, function()
        pending = false
        CL:Evaluate()
    end)
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
local EVENTS = { "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_DIFFICULTY_CHANGED", "UPDATE_INSTANCE_INFO",
                 "CHALLENGE_MODE_START", "CHALLENGE_MODE_COMPLETED", "CHALLENGE_MODE_RESET",
                 "PVP_MATCH_ACTIVE", "GROUP_ROSTER_UPDATE" }

function CL:OnEnable()
    for _, ev in ipairs(EVENTS) do
        self:RegisterEvent(ev, function() Schedule(ev == "PLAYER_ENTERING_WORLD" and 2 or 1) end)
    end
    Schedule(2)
end

function CL:OnDisable()
    -- a log this module started ends with it
    if IsLogging() and CharDB().owned then Stop() end
    CancelStop()
end

function CL:OnProfileChanged()
    Schedule(0.2)
end

-- options: settings changed
function CL:Apply()
    Schedule(0.1)
end

-------------------------------------------------------------------------------
-- Status (options page) and manual toggle
-------------------------------------------------------------------------------
function CL:Status()
    local name, kind, diff, diffName = InstanceInfo()
    local want, key = self:Wanted()
    return {
        logging = IsLogging(),
        owned = CharDB().owned and true or false,
        instance = (kind ~= "none" and name) or nil,
        difficulty = diffName ~= "" and diffName or nil,
        difficultyID = diff,
        content = key and LABEL[key] or nil,
        want = want,
        delayed = stopTimer ~= nil,
    }
end

-- like /combatlog. A log started here belongs to the player; stopping the
-- module's own log by hand keeps it off until the next instance.
function CL:ToggleManual()
    local slash = SlashCmdList and SlashCmdList.COMBATLOG
    if IsLogging() then
        if CharDB().owned then
            Stop()
        elseif slash then
            slash("")
        else
            LoggingCombat(false)
        end
        if not IsLogging() then self.manualHold = self:InstanceKey() end
    else
        self.manualHold = nil
        if slash then slash("") else LoggingCombat(true) end
        CharDB().owned = false
    end
    GUI:NotifySettingsChanged()
end
