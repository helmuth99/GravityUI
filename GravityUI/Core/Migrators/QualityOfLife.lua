-------------------------------------------------------------------------------
-- GravityUI - Migration: Quality of Life + Combat Logging
--
--   v1         : uiimprovements (Automation / QoL / Autohide pages) and the
--                "Dungeon & Raid" auto logging switches; the durability text
--                of v1's Raid Warnings (raidWarnings.textInfos)
--   legacy_eui : account-wide QoL switches of the suite (EllesmereUIDB root)
--                and its auto logging block (EllesmereUIDB.autoLogging)
--
-- Merge rule (Core/Migration.lua): legacy_eui runs first, v1 second - every
-- feature v1 owned is written by the v1 converter (v1 stores only changed
-- values, so its defaults are merged in first) and wins; legacy_eui only
-- adds what v1 never had (resurrection, loot history, toasts, sign-up note,
-- extra logging triggers ...).
--
-- replacesAddons stays EMPTY on purpose: the suite's QoL addon carries many
-- more features than v2 covers, it must keep running after an import.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H

-- v1 defaults of every key read here (taken from the v1 source)
local V1_UI = {
    fastAutoLoot = false, deleteFix = true, deathReleaseProtection = true,
    fasterMovieSkip = true, autoSkipCinematics = false, autoSelectGossip = false,
    checkEditmodeOnSpecSwitch = true, ahCurrentExpansionFilter = false, showWidgetPowerValue = false,
    autoOpenContainers = false, autoOpenContainersExcludeWarbound = true,
    hideTransforms = false, autoUnwrapCollections = false, trainAllButton = false,
    instanceResetAnnounce = false, autoInsertKey = true,
    autoCombatLog = false, autoCombatLogRaidNormal = false, autoCombatLogRaidHeroic = false, autoCombatLogRaidMythic = false,
    sellJunk = true, autoRepair = "personal",
    autoAcceptQuest = true, autoTurnInQuest = true, questHoldShift = true,
    autoRoleAccept = true, lfgQuickJoin = true,
    autoAcceptInvites = "off",
    inviteOnWhisper = false, inviteOnWhisperAll = false, inviteOnWhisperFriends = true,
    inviteOnWhisperGuild = true, inviteOnWhisperKeywords = "invite, inv",
    hideObjectiveTrackerAlways = false,
    hideObjectiveTrackerInstanceTypes = {
        mythicPlus = false, mythicDungeon = false, normalDungeon = false, followerDungeon = false,
        heroicDungeon = false, arena = false, raid = false, pvp = false,
    },
    hideFriendlyPlayerNameplates = true, hideFriendlyNPCNameplates = true,
    hideRaidFrameManager = true, hideBuffCollapseButton = true,
    hideTalkingHead = false, muteTalkingHead = false, hideWorldMapBlackout = true,
    hideErrorMessages = true, suppressHelpTips = true, hideOnWorldQuestMinigame = true,
    guildChatPrivacy = false,
    bonusRollConfirm = { enabled = true, passPromptEnabled = false, moveEnabled = true },
    quickSalvage = { enabled = false, modifier = "ALT" },
}

-- v1 key -> v2 path inside profile.qol
local V1_MAP = {
    fastAutoLoot = "fastLoot", deleteFix = "deleteFill", deathReleaseProtection = "releaseProtect",
    fasterMovieSkip = "cinematicKeys", autoSkipCinematics = "cinematicAuto", autoSelectGossip = "gossipSingle",
    ahCurrentExpansionFilter = "ahCurrentExpansion", showWidgetPowerValue = "preyBar",
    autoOpenContainers = "openContainers", autoOpenContainersExcludeWarbound = "openExcludeWarbound",
    hideTransforms = "transforms", autoUnwrapCollections = "unwrapCollections", trainAllButton = "trainAll",
    instanceResetAnnounce = "resetAnnounce", autoInsertKey = "insertKeystone",
    sellJunk = "sellJunk", autoAcceptQuest = "questAccept", autoTurnInQuest = "questTurnIn",
    questHoldShift = "questShiftPause", lfgQuickJoin = "lfgDoubleClick",
    inviteOnWhisper = "whisperInvite", inviteOnWhisperAll = "whisperAll",
    inviteOnWhisperFriends = "whisperFriends", inviteOnWhisperGuild = "whisperGuild",
    hideRaidFrameManager = "autohide.raidManager", hideBuffCollapseButton = "autohide.buffCollapse",
    hideTalkingHead = "autohide.talkingHead", muteTalkingHead = "autohide.talkingHeadMute",
    hideWorldMapBlackout = "autohide.mapBlackout", hideErrorMessages = "autohide.errors",
    suppressHelpTips = "autohide.tutorials", hideOnWorldQuestMinigame = "autohide.minigame",
    guildChatPrivacy = "autohide.guildPrivacy", hideObjectiveTrackerAlways = "autohide.tracker.always",
}

local REPAIR = { off = "off", personal = "personal", guild = "guild" }
local V1_TEXTINFOS = {
    durabilityEnabled = false, durabilityThreshold = 25, durabilitySize = 24,
    durabilityColor = { 1, 0.2, 0.2, 1 }, durabilityX = 0, durabilityY = 200,
}
local INVITES = { off = "off", all = "all", friends = "friends", guild = "guild", both = "both" }

local function Bool(v) return v and true or false end

-------------------------------------------------------------------------------
-- legacy_eui
-------------------------------------------------------------------------------
-- suite key -> { v2 path, default the suite used while the key was unset }
local EUI_MAP = {
    quickLoot = { "fastLoot", false },
    autoFillDelete = { "deleteFill", false },
    skipCinematics = { "cinematicKeys", false },
    skipCinematicsAuto = { "cinematicAuto", false },
    autoGossip = { "gossipSingle", false },
    autoGossipShiftSkip = { "gossipShiftSkip", true },
    autoGossipDisableInstance = { "gossipNoInstance", true },
    autoGossipIgnoreTrivial = { "gossipIgnoreTrivial", false },
    autoInsertKeystone = { "insertKeystone", true },
    instanceResetAnnounce = { "resetAnnounce", false },
    quickSignup = { "lfgDoubleClick", false },
    persistSignupNote = { "signupNote", false },
    ahCurrentExpansion = { "ahCurrentExpansion", false },
    trainAllButton = { "trainAll", false },
    autoUnwrapCollections = { "unwrapCollections", false },
    autoOpenContainers = { "openContainers", false },
    autoOpenContainersExcludeWarbound = { "openExcludeWarbound", true },
    autoOpenContainersHoldCappedArtisanPayouts = { "openHoldCappedPayouts", false },
    bonusRollConfirmation = { "bonusRollConfirm", false },
    autoSellJunk = { "sellJunk", true },
    hideTransforms = { "transforms", false },
    autoAcceptRes = { "autoRes", false },
    autoAcceptResCombat = { "autoResCombat", false },
    repairWarning = { "durability", nil },
    hideBlizzardPartyFrame = { "autohide.raidManager", false },
    hideTalkingHead = { "autohide.talkingHead", false },
    muteTalkingHead = { "autohide.talkingHeadMute", false },
    hideTutorials = { "autohide.tutorials", false },
    hideErrorMessages = { "autohide.errors", false },
    hideLootHistory = { "autohide.lootHistory", false },
    guildChatPrivacy = { "autohide.guildPrivacy", false },
    hideScreenshotStatus = { "autohide.screenshot", true },
}

local EUI_UNMAPPED = {
    hideBanners = "no top screen banner hiding in GravityUI yet",
    suppressErrors = "game setting (CVar scriptErrors), shown live under Autohide",
    dialogKeys = "dialog keys are not part of GravityUI yet",
    hideTransformItems = "per item picks; GravityUI removes transforms per category",
    blizzCDMSlash = "/cd command is not part of GravityUI",
    disableRightClickTarget = "right-click targeting is not part of GravityUI yet",
    disableRightClickTargetAllyCombat = "right-click targeting is not part of GravityUI yet",
    repairCoinIcons = "GravityUI always shows coin icons",
}

local LOG_DEFAULTS = {
    logMythic = true, logHeroic = true, logNormal = true, logLFR = true, log5pp = true,
    logArena = true, logScenario = false, logRBG = false, logBlitz = false, delaystop = true,
}
local LOG_MAP = {
    logMythic = { "raidMythic" }, logHeroic = { "raidHeroic" }, logNormal = { "raidNormal" },
    logLFR = { "raidLFR" }, log5pp = { "mplus", "mythicDungeon" }, logArena = { "arena" },
    logScenario = { "delves" }, logRBG = { "ratedBG" }, logBlitz = { "blitz" },
}

local function FromEUI(eui, out, ctx)
    local r = eui.root
    if type(r) ~= "table" then return end
    -- defaults of the suite only count while its QoL addon actually ran
    local qolLoaded = M.IsLoaded("EllesmereUIQoL")
    local qol = H.Section(out, "qol")
    local function Value(key, default)
        local v = r[key]
        if v == nil and qolLoaded then v = default end
        return v
    end

    for key, m in pairs(EUI_MAP) do
        local v = Value(key, m[2])
        if v ~= nil then
            H.Set(qol, m[1], Bool(v))
            ctx:Mapped("qol", key, "qol." .. m[1])
        end
    end

    -- bonus roll: the suite's "only confirm the roll" = not confirm Pass
    local only = Value("bonusRollOnly", true)
    if only ~= nil then
        qol.bonusRollConfirmPass = not only
        ctx:Mapped("qol", "bonusRollOnly", "qol.bonusRollConfirmPass (inverted)")
    end
    -- repair: on/off + guild funds -> one mode
    local rep, guild = Value("autoRepair", true), Value("autoRepairGuild", true)
    if rep ~= nil then
        qol.autoRepair = (not rep and "off") or (guild ~= false and "guild") or "personal"
        ctx:Mapped("qol", "autoRepair/autoRepairGuild", "qol.autoRepair = " .. qol.autoRepair)
    end
    if type(r.instanceResetAnnounceMsg) == "string" and r.instanceResetAnnounceMsg ~= "" then
        qol.resetMessage = r.instanceResetAnnounceMsg
        ctx:Mapped("qol", "instanceResetAnnounceMsg", "qol.resetMessage")
    end
    if type(r.signupNote) == "string" then
        qol.signupNoteText = r.signupNote
        ctx:Mapped("qol", "signupNote", "qol.signupNoteText")
    end
    local thr = H.Num(r.durWarnThreshold)
    if thr then
        qol.durabilityThreshold = H.Clamp(thr, 5, 75)
        ctx:Mapped("qol", "durWarnThreshold", "qol.durabilityThreshold")
    end
    if r.lootHistoryMode ~= nil then
        H.Set(qol, "autohide.lootHistoryMode", r.lootHistoryMode == "autoclose" and "close" or "hide")
        ctx:Mapped("qol", "lootHistoryMode", "qol.autohide.lootHistoryMode")
    end
    local delay = H.Num(r.lootHistoryDelay)
    if delay then
        H.Set(qol, "autohide.lootHistoryDelay", H.Clamp(delay, 1, 30))
        ctx:Mapped("qol", "lootHistoryDelay", "qol.autohide.lootHistoryDelay")
    end
    -- alert toasts: one switch + per kind (loot unset = on, achievements unset = off)
    if r.hideAlertToasts ~= nil then
        local on = r.hideAlertToasts and true or false
        local loot = r.hideAlertToastsLoot
        if loot == nil then loot = true end
        H.Set(qol, "autohide.lootToasts", on and Bool(loot))
        H.Set(qol, "autohide.achievementToasts", on and Bool(r.hideAlertToastsAchievements))
        ctx:Mapped("qol", "hideAlertToasts(+Loot/Achievements)", "qol.autohide.lootToasts/achievementToasts")
        if r.hideAlertToastsHousing then ctx:Unmapped("qol", "hideAlertToastsHousing", "no housing toast option in GravityUI") end
    end
    for key, why in pairs(EUI_UNMAPPED) do
        if r[key] ~= nil then ctx:Unmapped("qol", key, why) end
    end

    -- auto combat logging
    local al = r.autoLogging
    if type(al) == "table" and al.enabled == true then
        local cl = H.Section(out, "combatlogging")
        for key, dsts in pairs(LOG_MAP) do
            local v = al[key]
            if v == nil then v = LOG_DEFAULTS[key] end
            for _, d in ipairs(dsts) do cl[d] = Bool(v) end
            ctx:Mapped("combatlogging", "autoLogging." .. key, "combatlogging." .. table.concat(dsts, "+"))
        end
        local delayStop = al.delaystop
        if delayStop == nil then delayStop = LOG_DEFAULTS.delaystop end
        cl.stopDelay = delayStop and 30 or 0
        cl.notify = al.notify == true
        cl.advanced = true
        ctx:Mapped("combatlogging", "autoLogging.delaystop/notify", "combatlogging.stopDelay/notify")
        if al.logDungeon ~= nil then
            if GUI.isForever then
                -- WoW Forever: one dungeon difficulty -> the "Dungeons" switch
                cl.normalDungeon = Bool(al.logDungeon)
                ctx:Mapped("combatlogging", "autoLogging.logDungeon", "combatlogging.normalDungeon")
            else
                ctx:Unmapped("combatlogging", "autoLogging.logDungeon", "WoW Forever only")
            end
        end
    elseif type(al) == "table" then
        ctx:Unmapped("combatlogging", "autoLogging", "auto logging was switched off")
    end
end

-------------------------------------------------------------------------------
-- v1
-------------------------------------------------------------------------------
local function FromV1(v1, out, ctx)
    local ui = H.V1(type(v1.uiimprovements) == "table" and v1.uiimprovements or {}, V1_UI)
    local qol = H.Section(out, "qol")

    for src, dst in pairs(V1_MAP) do
        if ui[src] ~= nil then
            H.Set(qol, dst, Bool(ui[src]))
            ctx:Mapped("qol", "uiimprovements." .. src, "qol." .. dst)
        end
    end
    qol.autoRepair = REPAIR[ui.autoRepair] or "personal"
    ctx:Mapped("qol", "uiimprovements.autoRepair", "qol.autoRepair")
    qol.acceptInvites = INVITES[ui.autoAcceptInvites] or "off"
    ctx:Mapped("qol", "uiimprovements.autoAcceptInvites", "qol.acceptInvites")
    if type(ui.inviteOnWhisperKeywords) == "string" then
        qol.whisperKeywords = ui.inviteOnWhisperKeywords
        ctx:Mapped("qol", "uiimprovements.inviteOnWhisperKeywords", "qol.whisperKeywords")
    end

    local types = type(ui.hideObjectiveTrackerInstanceTypes) == "table" and ui.hideObjectiveTrackerInstanceTypes or {}
    for _, k in ipairs({ "mythicPlus", "mythicDungeon", "heroicDungeon", "normalDungeon", "followerDungeon", "raid", "pvp", "arena" }) do
        if types[k] ~= nil then H.Set(qol, "autohide.tracker." .. k, Bool(types[k])) end
    end
    ctx:Mapped("qol", "uiimprovements.hideObjectiveTrackerInstanceTypes", "qol.autohide.tracker.*")

    local brc = type(ui.bonusRollConfirm) == "table" and ui.bonusRollConfirm or {}
    qol.bonusRollConfirm = Bool(brc.enabled)
    qol.bonusRollConfirmPass = Bool(brc.passPromptEnabled)
    ctx:Mapped("qol", "uiimprovements.bonusRollConfirm.enabled/passPromptEnabled", "qol.bonusRollConfirm/bonusRollConfirmPass")
    -- uiimprovements.bonusRollConfirm.moveEnabled + position: migrated by the Frame Mover migrator.

    -- dropped or owned elsewhere
    ctx:Unmapped("qol", "uiimprovements.autoRoleAccept", "kept off: role automation was reported as unreliable - switch on under Social & Group if wanted")
    ctx:Unmapped("qol", "char.lfgRole_*", "per-character LFG role boxes were dropped (unreliable)")
    ctx:Unmapped("qol", "uiimprovements.checkEditmodeOnSpecSwitch", "dropped: GravityUI does not use a Blizzard Edit Mode layout")
    ctx:Unmapped("qol", "uiimprovements.hideFriendlyPlayerNameplates/hideFriendlyNPCNameplates",
        "game CVars, already set by v1; shown live under Autohide > Nameplates")
    ctx:Unmapped("qol", "uiimprovements.hideTransformsList", "GravityUI removes transforms per category")
    -- uiimprovements.quickSalvage: migrated by the Extras migrator (extras.quickSalvage).

    -- Difficulty Changer: only the two "Instant ... Mythic" switches. v1 ran
    -- them only while its difficulty indicator (enabled) was on.
    local si = type(v1.screenindicators) == "table" and v1.screenindicators or {}
    local dc = type(si.difficulty) == "table" and si.difficulty or {}
    local dcOn = dc.enabled == true
    qol.difficultyDungeonMythic = dcOn and dc.instantDungeon == true
    qol.difficultyRaidMythic = dcOn and dc.instantRaid == true
    ctx:Mapped("qol", "screenindicators.difficulty.instantDungeon (+enabled)", "qol.difficultyDungeonMythic")
    ctx:Mapped("qol", "screenindicators.difficulty.instantRaid (+enabled)", "qol.difficultyRaidMythic")
    if dc.autoMythic or dcOn then
        ctx:Unmapped("qol", "screenindicators.difficulty (selection bar, autoMythic)", "the difficulty selection bar is not part of GravityUI")
    end

    -- Dungeon & Raid auto logging -> Combat Logging. Only keys v1 stored
    -- (AceDB keeps changed values only), so untouched v1 defaults do not
    -- switch off auto logging taken over from the suite.
    local rawUI = type(v1.uiimprovements) == "table" and v1.uiimprovements or {}
    local logged = false
    for src, dst in pairs({ autoCombatLog = "mplus", autoCombatLogRaidNormal = "raidNormal",
                            autoCombatLogRaidHeroic = "raidHeroic", autoCombatLogRaidMythic = "raidMythic" }) do
        if rawUI[src] ~= nil then
            H.Section(out, "combatlogging")[dst] = Bool(rawUI[src])
            logged = true
        end
    end
    if logged then
        ctx:Mapped("combatlogging", "uiimprovements.autoCombatLog(RaidNormal/Heroic/Mythic)", "combatlogging.mplus/raidNormal/raidHeroic/raidMythic")
    end

    -- Raid Warnings > Text Infos (durability text) -> low durability warning.
    -- Only when v1 stored that block (AceDB keeps changed values only), so an
    -- untouched v1 default does not switch off the suite's repair warning.
    local rw = type(v1.raidWarnings) == "table" and v1.raidWarnings or nil
    local rawTi = rw and type(rw.textInfos) == "table" and rw.textInfos or nil
    if rawTi then
        local ti = H.V1(rawTi, V1_TEXTINFOS)
        local general = type(v1.general) == "table" and v1.general or {}
        local font = H.Font(rw.font)
        if not font or font == "Gravity" or font == H.Font(general.font) then font = "" end
        qol.durability = rw.enabled ~= false and ti.durabilityEnabled == true
        local thr = H.Clamp(ti.durabilityThreshold, 5, 75)
        qol.durabilityThreshold = thr and math.floor(thr + 0.5) or 25
        qol.durabilityCombat = true   -- v1 showed it in combat as well
        local size = H.Clamp(ti.durabilitySize, 10, 48)
        qol.durabilityText = {
            font = font, outline = "global",
            size = size and math.floor(size + 0.5) or 18,
            color = H.Color(ti.durabilityColor, true) or { 1, 0.2, 0.2, 1 },
        }
        ctx:Mapped("qol", "raidWarnings.textInfos (durability check, threshold, size, color)",
            "qol.durability / durabilityThreshold / durabilityCombat / durabilityText")
        ctx:SetMover(out, "QoL_Durability",
            ctx:Pos("v1", "CENTER", "UIParent", "CENTER", H.Num(ti.durabilityX, 0), H.Num(ti.durabilityY, 200)))
        ctx:Mapped("qol", "raidWarnings.textInfos.durabilityX/Y", "movers.QoL_Durability (CENTER of UIParent)")
        if rw.showInGroup == false or rw.showInRaid == false then
            ctx:Unmapped("qol", "raidWarnings.showInGroup/showInRaid (durability text)",
                "the GravityUI durability warning shows solo and in every group")
        end
    end
end

GUI:RegisterMigrator("qol", {
    label = "Quality of Life & Combat Logging",
    order = 55,
    available = function()
        return GUI.defaults.profile.qol ~= nil and GUI.defaults.profile.combatlogging ~= nil
    end,
    fromEUI = FromEUI,
    fromV1 = FromV1,
    replacesAddons = {},
})
