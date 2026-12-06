-------------------------------------------------------------------------------
-- GravityUI - Quality of Life: Autohide
-- Hides parts of the default interface. Edit Mode safe: managed / protected
-- Blizzard frames are faded with alpha (Q.Fade) instead of Hide(), so no
-- Blizzard layout code runs under addon taint and nothing is blocked in
-- combat; while Blizzard's Edit Mode is open everything shows.
-------------------------------------------------------------------------------
local _, GUI = ...
local Q = GUI:GetModule("QualityOfLife")
local Fade = Q.Fade

local function AH() return Q:AH() end

local function On(active, key)
    return active and AH()[key] and true or false
end

-------------------------------------------------------------------------------
-- Objective tracker: always, per instance type, and during world quest
-- minigames / pet battles. ObjectiveTrackerFrame holds secure quest item
-- buttons and sits in Blizzard's managed right column, so it is only faded.
-------------------------------------------------------------------------------
local Tracker = Q:Feature("tracker", {})

local function TrackerRule()
    local t = AH().tracker
    if t.always then return true end
    local inside, kind = Q.InInstance()
    if not inside then return false end
    local _, diff = Q.Instance()
    if kind == "party" then
        if diff == 205 then return t.followerDungeon end
        if diff == 8 or Q.InChallenge() then return t.mythicPlus end
        if diff == 23 then return t.mythicDungeon end
        if diff == 2 then return t.heroicDungeon end
        if diff == 1 then return t.normalDungeon end
        return false
    elseif kind == "scenario" then
        return diff == 208 and t.delve or false
    elseif kind == "raid" then
        return t.raid
    elseif kind == "pvp" then
        return t.pvp
    elseif kind == "arena" then
        return t.arena
    end
    return false
end

local function AnyTrackerRule()
    for _, v in pairs(AH().tracker) do if v then return true end end
    return false
end

function Tracker:Apply()
    local frame = _G.ObjectiveTrackerFrame
    if not frame then return end
    local want = Q:IsEnabled() and TrackerRule() and true or false
    Fade:Set(frame, "tracker", want)
end

function Tracker:Update(active)
    local on = active and AnyTrackerRule()
    Q.Events(self, on, function() C_Timer.After(0.5, function() Tracker:Apply() end) end,
        "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_DIFFICULTY_CHANGED",
        "CHALLENGE_MODE_START", "CHALLENGE_MODE_RESET", "CHALLENGE_MODE_COMPLETED")
    self:Apply()
end

-------------------------------------------------------------------------------
-- Minigames & pet battles (outside dungeons / raids): fades the objective
-- tracker, Blizzard's unit frames and GravityUI's unit frames. Unit frames
-- are secure: alpha at once, mouse only out of combat.
-------------------------------------------------------------------------------
local Mini = Q:Feature("minigame", {})
local miniFrames = {}

local function HasOverride()
    local AB = C_ActionBar
    if AB and AB.HasOverrideActionBar and AB.HasOverrideActionBar() then return true end
    if AB and AB.HasVehicleActionBar and AB.HasVehicleActionBar() then return true end
    local g = rawget(_G, "HasOverrideActionBar")
    if g and g() then return true end
    return UnitHasVehicleUI and UnitHasVehicleUI("player") and true or false
end

local function InMinigame()
    local _, kind = Q.InInstance()
    if kind == "party" or kind == "raid" then return false end
    if C_PetBattles and C_PetBattles.IsInBattle and C_PetBattles.IsInBattle() then return true end
    return HasOverride()
end

local function MinigameFrames()
    wipe(miniFrames)
    for _, name in ipairs({ "PlayerFrame", "TargetFrame", "FocusFrame" }) do
        local f = _G[name]
        -- Blizzard frames GravityUI's unit frames replaced are already parked
        -- in a hidden parent: left alone
        if f and (f:IsVisible() or Fade:IsFaded(f)) then miniFrames[#miniFrames + 1] = f end
    end
    local UF = GUI:GetModule("UnitFrames")
    if UF and type(UF.frames) == "table" then
        for _, f in pairs(UF.frames) do miniFrames[#miniFrames + 1] = f end
    end
    return miniFrames
end

function Mini:Apply()
    local want = Q:IsEnabled() and AH().minigame and InMinigame() or false
    if _G.ObjectiveTrackerFrame then Fade:Set(_G.ObjectiveTrackerFrame, "minigame", want) end
    for _, f in ipairs(MinigameFrames()) do Fade:Set(f, "minigame", want, { mouse = true }) end
    if not want then
        -- the player frame's own out-of-combat fade takes over again
        local UF = GUI:GetModule("UnitFrames")
        if UF and UF.UpdateOOCFade and UF:IsEnabled() then pcall(UF.UpdateOOCFade, UF) end
    end
end

-- one delayed Apply per burst of events
local miniPending = false
local function MiniApplyPending()
    miniPending = false
    Mini:Apply()
end
local function MiniQueue()
    if miniPending then return end
    miniPending = true
    C_Timer.After(0.3, MiniApplyPending)
end

function Mini:Update(active)
    local on = On(active, "minigame")
    Q.Events(self, on, MiniQueue,
        "UPDATE_OVERRIDE_ACTIONBAR", "UPDATE_VEHICLE_ACTIONBAR",
        "PET_BATTLE_OPENING_START", "PET_BATTLE_CLOSE", "PLAYER_ENTERING_WORLD")
    -- vehicle events only for the player (not every group member)
    for _, ev in ipairs({ "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE" }) do
        if on then GUI:RegisterUnitEvent(ev, self, MiniQueue, "player") else GUI:UnregisterUnitEvent(ev, self) end
    end
    self:Apply()
end

-------------------------------------------------------------------------------
-- Single frames
-------------------------------------------------------------------------------
-- Raid frame manager (party / raid sidebar): holds secure world marker buttons
local RaidMgr = Q:Feature("raidManager", {})
function RaidMgr:Update(active)
    local want = On(active, "raidManager")
    local apply = function()
        local m = _G.CompactRaidFrameManager
        if not m then return end
        local extra = {}
        for _, k in ipairs({ "toggleButton", "toggleButtonForward", "toggleButtonBack" }) do
            if type(m[k]) == "table" then extra[#extra + 1] = m[k] end
        end
        if _G.CompactRaidFrameManagerToggleButton then extra[#extra + 1] = _G.CompactRaidFrameManagerToggleButton end
        Fade:Set(m, "raidManager", Q:IsEnabled() and AH().raidManager, { mouse = true, extra = extra })
    end
    if want then Q.WhenLoaded("Blizzard_CompactRaidFrames", apply) end
    apply()
end

-- Buff frame collapse / expand arrow
local Collapse = Q:Feature("buffCollapse", {})
function Collapse:Update(active)
    local btn = BuffFrame and BuffFrame.CollapseAndExpandButton
    if btn then Fade:Set(btn, "buffCollapse", On(active, "buffCollapse"), { mouse = true }) end
end

-- World map blackout (dark backdrop of the maximized map)
local Blackout = Q:Feature("mapBlackout", {})
function Blackout:Update(active)
    local apply = function()
        local b = WorldMapFrame and WorldMapFrame.BlackoutFrame
        if b then Fade:Set(b, "mapBlackout", Q:IsEnabled() and AH().mapBlackout, { mouse = true }) end
    end
    if On(active, "mapBlackout") then Q.WhenLoaded("Blizzard_WorldMap", apply) end
    apply()
end

-------------------------------------------------------------------------------
-- Talking head: faded (a Hide() would run the managed bottom column's layout
-- under addon taint); its 3D portrait draws past the parent's alpha and is
-- hidden on its own while suppressed. "Mute" stops the voice line.
-------------------------------------------------------------------------------
local Talk = Q:Feature("talkingHead", {})
local modelHidden = false

local function TalkModel(thf)
    return thf and thf.MainFrame and thf.MainFrame.Model
end

local function ApplyTalkingHead()
    local thf = _G.TalkingHeadFrame
    if not thf then return end
    local hide = Q:IsEnabled() and AH().talkingHead and true or false
    local close = thf.MainFrame and thf.MainFrame.CloseButton
    Fade:Set(thf, "talkingHead", hide, { mouse = true, extra = close and { close } or nil })
    local model = TalkModel(thf)
    if model then
        if hide and Fade:IsFaded(thf) and model:IsShown() then
            model:Hide()
            modelHidden = true
        elseif not hide and modelHidden then
            modelHidden = false
            model:Show()
        end
    end
end

local function OnPlayCurrent(thf)
    if Q:IsEnabled() and AH().talkingHeadMute and thf.voHandle then
        StopSound(thf.voHandle)
    end
    ApplyTalkingHead()
end

function Talk:Update(active)
    local ah = AH()
    if active and (ah.talkingHead or ah.talkingHeadMute) then
        Q.WhenLoaded("Blizzard_TalkingHeadUI", function()
            local thf = _G.TalkingHeadFrame
            if not thf then return end
            Q.HookOnce(thf, "PlayCurrent", "qoltalk", OnPlayCurrent)
            Q.HookOnce(thf, "UpdateShownState", "qoltalk", ApplyTalkingHead)
            ApplyTalkingHead()
        end)
    end
    ApplyTalkingHead()
end

-------------------------------------------------------------------------------
-- Group loot history ("who rolled what"): not protected, not managed, so it
-- is hidden for real - at once or after a delay. Blizzard shows it again on
-- every drop, so the show path is hooked.
-------------------------------------------------------------------------------
local History = Q:Feature("lootHistory", {})
local closeGen = 0

local function Enforce(f)
    f = f or _G.GroupLootHistoryFrame
    if not (f and Q:IsEnabled() and AH().lootHistory) then return end
    closeGen = closeGen + 1
    if AH().lootHistoryMode ~= "close" then
        if f:IsShown() then f:Hide() end
        return
    end
    local gen = closeGen
    C_Timer.After(math.max(1, AH().lootHistoryDelay or 5), function()
        if gen ~= closeGen then return end
        local live = _G.GroupLootHistoryFrame
        if live and live:IsShown() and Q:IsEnabled() and AH().lootHistory then live:Hide() end
    end)
end

local function HookHistory()
    local f = _G.GroupLootHistoryFrame
    if not f or (f.IsForbidden and f:IsForbidden()) then return false end
    Q.HookScriptOnce(f, "OnShow", "qolhist", function(self) Enforce(self) end)
    Q.HookOnce(f, "Show", "qolhist", function(self) Enforce(self) end)
    return true
end

function History:Update(active)
    local on = On(active, "lootHistory")
    closeGen = closeGen + 1
    if on and not HookHistory() then
        -- the frame is created on first use: wait for it
        Q.Events(self, true, function()
            if HookHistory() then GUI:UnregisterEvent("ADDON_LOADED", History) end
        end, "ADDON_LOADED")
    else
        GUI:UnregisterEvent("ADDON_LOADED", self)
    end
    local f = _G.GroupLootHistoryFrame
    if on and f and f:IsShown() then Enforce(f) end
end

-------------------------------------------------------------------------------
-- Alert toasts (loot / achievements): the toasts of the chosen alert systems
-- are hidden as they appear.
-------------------------------------------------------------------------------
local Toasts = Q:Feature("toasts", {})
local TOAST_SYSTEMS = {
    lootToasts = { "LootAlertSystem", "LootUpgradeAlertSystem", "MoneyWonAlertSystem", "LegendaryItemAlertSystem", "HonorAwardedAlertSystem" },
    achievementToasts = { "AchievementAlertSystem", "CriteriaAlertSystem" },
}
local systemKey = {}
local hidingToasts = false

local function HideToasts(system)
    local key = systemKey[system]
    if hidingToasts or not (key and Q:IsEnabled() and AH()[key]) then return end
    hidingToasts = true
    local pool = system.alertFramePool
    if pool and pool.EnumerateActive then
        local list = {}
        for frame in pool:EnumerateActive() do list[#list + 1] = frame end
        for _, frame in ipairs(list) do if frame:IsShown() then frame:Hide() end end
    elseif system.alertFrame and system.alertFrame.IsShown and system.alertFrame:IsShown() then
        system.alertFrame:Hide()
    end
    hidingToasts = false
end

function Toasts:Update(active)
    for key, names in pairs(TOAST_SYSTEMS) do
        if active and AH()[key] then
            for _, name in ipairs(names) do
                local sys = _G[name]
                if type(sys) == "table" then
                    systemKey[sys] = key
                    Q.HookOnce(sys, "ShowAlert", "qoltoast", HideToasts)
                end
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Error messages (red text). UIErrorsFrame stops listening to error events
-- (always or only in combat); important errors (bags / quest log full, not
-- enough money ...) are still shown by us. Info (yellow) lines stay.
-------------------------------------------------------------------------------
local Errors = Q:Feature("errors", {})
local errorsMuted = false
local KEEP_ERRORS = {
    ERR_INV_FULL = true, ERR_BAG_FULL = true, ERR_QUEST_LOG_FULL = true, ERR_ITEM_MAX_COUNT = true,
    ERR_NOT_ENOUGH_MONEY = true,
}

local function MuteErrors(mute)
    local f = UIErrorsFrame
    if not (f and f.UnregisterEvent) or mute == errorsMuted then return end
    errorsMuted = mute
    if mute then f:UnregisterEvent("UI_ERROR_MESSAGE") else f:RegisterEvent("UI_ERROR_MESSAGE") end
end

local function ErrorsWanted(inCombat)
    if not (Q:IsEnabled() and AH().errors) then return false end
    if AH().errorsCombatOnly then return inCombat end
    return true
end

local function OnUIError(_, _, messageType, message)
    if not errorsMuted or Q.Secret(messageType) or Q.Secret(message) or type(message) ~= "string" then return end
    local name = GetGameMessageInfo and GetGameMessageInfo(messageType)
    if name and KEEP_ERRORS[name] and UIErrorsFrame then
        UIErrorsFrame:AddMessage(message, 1, 0.1, 0.1, 1)
    end
end

function Errors:Update(active)
    local on = On(active, "errors")
    Q.Events(self, on, OnUIError, "UI_ERROR_MESSAGE")
    Q.Events(self, on and AH().errorsCombatOnly, function(_, event)
        MuteErrors(ErrorsWanted(event == "PLAYER_REGEN_DISABLED"))
    end, "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED")
    MuteErrors(ErrorsWanted(InCombatLockdown()))
end

-------------------------------------------------------------------------------
-- Tutorials: Blizzard's tutorial CVar off, help tips dismissed as they open
-------------------------------------------------------------------------------
local Tips = Q:Feature("tutorials", {})

local function HideTips(info, parent)
    if not (Q:IsEnabled() and AH().tutorials) or not HelpTip then return end
    C_Timer.After(0, function()
        if info and info.text and parent and HelpTip.Acknowledge then pcall(HelpTip.Acknowledge, HelpTip, parent, info.text) end
        if HelpTip.HideAllSystemHelpTips then pcall(HelpTip.HideAllSystemHelpTips, HelpTip) end
    end)
end

function Tips:Update(active)
    local on = On(active, "tutorials")
    if not on then return end
    local CV = GUI.CVars
    if CV:Exists("showTutorials") and CV:GetBool("showTutorials") then CV:Set("showTutorials", 0) end
    if HelpTip then
        Q.HookOnce(HelpTip, "Show", "qoltips", function(_, parent, info) HideTips(info, parent) end)
        HideTips()
    end
end

-------------------------------------------------------------------------------
-- "Screen captured" message
-------------------------------------------------------------------------------
local Shot = Q:Feature("screenshot", {})
function Shot:Update(active)
    Q.Events(self, On(active, "screenshot"), function()
        C_Timer.After(0, function()
            local s = _G.ActionStatus
            if s and s.IsShown and s:IsShown() then s:Hide() end
        end)
    end, "SCREENSHOT_SUCCEEDED", "SCREENSHOT_FAILED")
end

-------------------------------------------------------------------------------
-- Guild chat privacy: a cover over the guild chat of the communities window
-- (click to reveal; it comes back the next time the window opens).
-------------------------------------------------------------------------------
local Privacy = Q:Feature("guildPrivacy", {})
local privacyCover

local function ShowCover()
    local cf = _G.CommunitiesFrame
    local mf = cf and cf.Chat and cf.Chat.MessageFrame
    if not (mf and Q:IsEnabled() and AH().guildPrivacy) then
        if privacyCover then privacyCover:Hide() end
        return
    end
    if not privacyCover then
        local c = CreateFrame("Button", nil, UIParent)
        GUI:Style(c, "panel")
        c.text = GUI.Widgets:AccentText(c, 14)
        c.text:SetPoint("CENTER", 0, 8)
        c.text:SetText("Guild chat hidden")
        c.sub = GUI.Widgets:Text(c, 11, "textDim")
        c.sub:SetPoint("TOP", c.text, "BOTTOM", 0, -4)
        c.sub:SetText("Click to reveal")
        c:SetScript("OnClick", function(self) self:Hide() end)
        privacyCover = c
    end
    privacyCover:SetParent(mf)
    privacyCover:ClearAllPoints()
    privacyCover:SetAllPoints(mf)
    privacyCover:SetFrameLevel((mf:GetFrameLevel() or 1) + 25)
    privacyCover:Show()
end

function Privacy:Update(active)
    if On(active, "guildPrivacy") then
        Q.WhenLoaded("Blizzard_Communities", function()
            local cf = _G.CommunitiesFrame
            if cf then
                Q.HookScriptOnce(cf, "OnShow", "qolprivacy", function() C_Timer.After(0, ShowCover) end)
                Q.HookScriptOnce(cf, "OnHide", "qolprivacy", function() if privacyCover then privacyCover:Hide() end end)
            end
            ShowCover()
        end)
    elseif privacyCover then
        privacyCover:Hide()
    end
end
