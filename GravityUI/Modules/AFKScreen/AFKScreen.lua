-------------------------------------------------------------------------------
-- GravityUI - AFK Screen
-- While the player is flagged away, the interface fades out and a cinematic
-- view takes over: a slowly turning camera, the character model, name /
-- title / guild, clock and AFK timer - plus a list of everything that
-- happened meanwhile (Notify.lua).
--
-- Safety (Midnight 12.x)
--   * The interface is hidden with UIParent:SetAlpha(0), never with
--     UIParent:Hide(). Alpha is not a protected aspect, so restoring it is
--     always possible - even when combat starts in the same frame. Our own
--     frame has no parent, so it is not affected by the alpha.
--   * Never entered in combat, during an encounter, a cinematic / movie, on a
--     flight path or in a vehicle (both optional), in battlegrounds / arenas
--     (optional) or with the auction house / professions open (optional).
--     Combat start closes it at once.
--   * Events that need an answer (queue pops, invites, ready check, summon,
--     resurrection, role check) either close the screen or reveal the
--     interface below it so Blizzard's own dialog can be used. Protected
--     actions (accepting / declining) are never triggered by this module.
--   * UnitIsAFK may be secret: then the system message is used instead (only
--     while it is plain). Secret values are never compared or concatenated.
--   * No fields or hooks on Blizzard frames.
-- This file: module, defaults, AFK detection, activation rules, enter / exit,
-- camera, events. Screen.lua draws, Notify.lua collects notifications.
-------------------------------------------------------------------------------
local _, GUI = ...

local issecretvalue = issecretvalue or function() return false end
local pcall, type, GetTime, floor = pcall, type, GetTime, math.floor

local function Ev(flash)
    return { enabled = true, sound = "None", flash = flash and true or false }
end

local A = GUI:NewModule("AFKScreen", {
    label = "AFK Screen",
    desc  = "Cinematic character view while you are away, with notifications of everything you missed.",
    key   = "afkscreen",
    order = 64,
    enabledByDefault = false,
    liveToggle = true,
    defaults = {
        -- activation
        preventInAh    = true,      -- not with the auction house / professions open
        notInPvP       = true,      -- not in battlegrounds / arenas
        notInInstances = false,     -- not in dungeons / raids / scenarios
        notOnTaxi      = true,
        notInVehicle   = true,
        clearAfkFlag   = true,      -- leaving the screen by click / key also clears the AFK flag
        -- cinematic camera
        camera = { rotate = true, speed = 3, direction = "LEFT" },   -- speed: degrees per second; LEFT | RIGHT | RANDOM
        -- look
        colorMode = "class",        -- class | accent | custom (border, name, clock, timer)
        color = { 1, 1, 1 },
        dim = 0.5,                  -- darkening of the world behind the screen
        panelHeight = 90,
        borderSize = 2,             -- physical pixels
        logo = true,
        hint = true,                -- "click or press a key" line
        font = { font = "", outline = "global" },
        textScale = 1,
        model = { show = true, animation = 0, scale = 1 },
        info = { title = true, guild = true, brackets = true, rank = false, realm = false },
        time = { clock = true, format = "24H", ampm = false, localTime = false, timer = true, seconds = true },
        -- notifications while away
        notify = {
            enabled   = true,
            position  = "TOPRIGHT", -- TOPLEFT | TOP | TOPRIGHT
            width     = 380,
            maxRows   = 8,
            fontSize  = 12,
            autoClose = true,       -- events that need an answer close the screen (else: Blizzard's dialog over it)
            summary   = true,       -- chat summary of missed events when leaving
            channel   = "Master",
            events = {
                whisper = Ev(true), lfgProposal = Ev(true), roleCheck = Ev(true), pvpReady = Ev(true),
                partyInvite = Ev(true), premadeInvite = Ev(true), applicant = Ev(false), readyCheck = Ev(true),
                summon = Ev(true), resurrect = Ev(true), trade = Ev(false), duel = Ev(false),
                guildInvite = Ev(false), combat = Ev(true), attacked = Ev(true),
            },
        },
    },
})
A.TICK = "afkscreen:clock"

function A:DB() return GUI.db.profile.afkscreen end

-- true while the AFK screen (or its preview) is on screen. Read by other
-- modules (Chat skips its whisper sound: the AFK screen plays its own).
function A:IsShown()
    return self.state.active and true or false
end

A.state = {
    active = false,     -- screen shown
    preview = false,    -- shown from the options, not because of the AFK flag
    overlay = false,    -- interface revealed below the screen for a Blizzard dialog
    afk = false,        -- last known AFK flag
    dismissed = false,  -- left by the player while still flagged: stay out until the flag changes
    encounter = false,
    camera = false,
    startTime = 0,
    revealUntil = 0,
}

-------------------------------------------------------------------------------
-- Secret-safe helpers
-------------------------------------------------------------------------------
local function Plain(v) return v ~= nil and not issecretvalue(v) end
A.Plain = Plain

local function Bool(v)
    if v == nil or issecretvalue(v) then return false end
    return v and true or false
end
A.Bool = Bool

local function SafeCall(fn, ...)
    if not fn then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
    return nil
end
A.SafeCall = SafeCall

local function Shown(name)
    local f = _G[name]
    if type(f) ~= "table" or not f.IsShown then return false end
    return Bool(SafeCall(f.IsShown, f))
end

local function AnyShown(list)
    for _, name in ipairs(list) do
        if Shown(name) then return true end
    end
    return false
end
A.AnyShown = AnyShown

-- registering an event the client does not know raises an error: check first
function A.ValidEvent(event)
    if C_EventUtils and C_EventUtils.IsEventValid then
        return SafeCall(C_EventUtils.IsEventValid, event) and true or false
    end
    return true
end

-- color of border, name, clock and timer
function A:Color()
    local db = self:DB()
    if db.colorMode == "class" then
        local _, class = UnitClass("player")
        local r, g, b = GUI.Colors:Class(class)
        if r then return r, g, b end
    elseif db.colorMode == "accent" then
        return GUI.Theme:Accent()
    end
    local c = db.color or { 1, 1, 1 }
    return c[1] or 1, c[2] or 1, c[3] or 1
end

-------------------------------------------------------------------------------
-- Clock / timer
-------------------------------------------------------------------------------
-- "GAME": follows Blizzard's clock setting (CVar timeMgrUseMilitaryTime)
local function GameUses24h()
    if not GetCVarBool then return true end
    local v = SafeCall(GetCVarBool, "timeMgrUseMilitaryTime")
    if v == nil or issecretvalue(v) then return true end
    return v and true or false
end

-- the format actually used ("GAME" resolved to "24H" / "12H")
function A:TimeFormat()
    local f = self:DB().time.format
    if f == "GAME" then return GameUses24h() and "24H" or "12H" end
    return f
end

function A:ClockText()
    local t = self:DB().time
    local fmt = self:TimeFormat()
    local h, m
    if t.localTime then
        local d = date("*t")
        h, m = d.hour, d.min
    else
        h, m = GetGameTime()
    end
    h, m = h or 0, m or 0
    if fmt == "12H" or fmt == "12H_SHORT" then
        local suffix = ""
        if t.ampm then suffix = (h >= 12) and " PM" or " AM" end
        h = h % 12
        if h == 0 then h = 12 end
        if fmt == "12H_SHORT" then return ("%d:%02d%s"):format(h, m, suffix) end
        return ("%02d:%02d%s"):format(h, m, suffix)
    end
    return ("%02d:%02d"):format(h, m)
end

function A:FormatDuration(sec)
    sec = math.max(0, floor(sec or 0))
    local hrs, mins, s = floor(sec / 3600), floor(sec / 60) % 60, sec % 60
    if self:DB().time.seconds then
        if hrs > 0 then return ("%d:%02d:%02d"):format(hrs, mins, s) end
        return ("%02d:%02d"):format(mins, s)
    end
    if hrs > 0 then return ("%d:%02d"):format(hrs, mins) end
    return ("%02d"):format(mins)
end

-------------------------------------------------------------------------------
-- AFK flag
-------------------------------------------------------------------------------
-- true / false, or nil while the game hides it (secret) or the call fails
function A:ReadAFKFlag()
    if not UnitIsAFK then return nil end
    local ok, v = pcall(UnitIsAFK, "player")
    if not ok then return nil end
    if v == nil then return false end
    if issecretvalue(v) then return nil end
    return v and true or false
end

function A:SetAFK(flag)
    if flag == nil then return end
    local st = self.state
    if flag == st.afk then return end
    st.afk = flag
    st.dismissed = false
    if flag then
        self:TryEnter()
    elseif st.active and not st.preview then
        self:Exit("back")
    end
end

-- fallback while UnitIsAFK is secret: the plain system message
local function Prefix(fmt)
    if type(fmt) ~= "string" then return nil end
    local p = fmt:gsub("%%s.*$", "")
    if p == "" then return nil end
    return p
end

function A:OnSystemMessage(msg)
    local flag = self:ReadAFKFlag()
    if flag ~= nil then
        self:SetAFK(flag)
        return
    end
    if not Plain(msg) or type(msg) ~= "string" then return end
    if CLEARED_AFK and msg == CLEARED_AFK then
        self:SetAFK(false)
    elseif MARKED_AFK and msg == MARKED_AFK then
        self:SetAFK(true)
    else
        local p = Prefix(MARKED_AFK_MESSAGE)
        if p and msg:sub(1, #p) == p then self:SetAFK(true) end
    end
end

-- leaving by click / key: the game keeps the flag unless we clear it
function A:ClearAFKFlag()
    if self:ReadAFKFlag() == false then return end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if send then pcall(send, "", "AFK") end
end

-------------------------------------------------------------------------------
-- Activation rules
-------------------------------------------------------------------------------
local AH_FRAMES = { "AuctionHouseFrame", "ProfessionsFrame", "TradeSkillFrame", "ProfessionsCustomerOrdersFrame" }

function A:InEncounter()
    if self.state.encounter then return true end
    if C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress then
        if Bool(SafeCall(C_InstanceEncounter.IsEncounterInProgress)) then return true end
    elseif IsEncounterInProgress then
        if Bool(SafeCall(IsEncounterInProgress)) then return true end
    end
    return false
end

function A:InCinematic()
    if InCinematic and Bool(SafeCall(InCinematic)) then return true end
    if IsInCinematicScene and Bool(SafeCall(IsInCinematicScene)) then return true end
    return Shown("CinematicFrame") or Shown("MovieFrame")
end

-- nil = may enter, else a short reason
function A:BlockReason()
    local db = self:DB()
    if InCombatLockdown() or Bool(SafeCall(UnitAffectingCombat, "player")) then return "combat" end
    if self:InEncounter() then return "encounter" end
    if self:InCinematic() then return "cinematic" end
    if db.notOnTaxi and UnitOnTaxi and Bool(SafeCall(UnitOnTaxi, "player")) then return "taxi" end
    if db.notInVehicle and UnitInVehicle and Bool(SafeCall(UnitInVehicle, "player")) then return "vehicle" end
    local inInstance, itype = SafeCall(IsInInstance)
    if Bool(inInstance) then
        if not Plain(itype) then return "instance" end
        if db.notInPvP and (itype == "pvp" or itype == "arena") then return "pvp" end
        if db.notInInstances and (itype == "party" or itype == "raid" or itype == "scenario") then return "instance" end
    end
    if db.preventInAh and AnyShown(AH_FRAMES) then return "ah" end
    return nil
end

function A:TryEnter()
    local st = self.state
    if not self:IsEnabled() or not st.afk or st.dismissed then return end
    if st.active then
        -- the real AFK flag takes over a running preview
        if st.preview then
            st.preview = false
            self.Notify:Begin(false)
            self.Screen:Paint()
        end
        return
    end
    if self:BlockReason() then return end
    self:Enter(false)
end

-- something that blocked the screen went away: try again a moment later
-- (frames close / flags settle after the event)
local recheckPending = false
function A:Recheck()
    local st = self.state
    if not st.afk or st.active or st.dismissed or recheckPending then return end
    recheckPending = true
    C_Timer.After(1, function()
        recheckPending = false
        if A:IsEnabled() then A:TryEnter() end
    end)
end

-------------------------------------------------------------------------------
-- Enter / exit
-------------------------------------------------------------------------------
local function OnTick() A:OnTick() end

-- The minimap draws its blips (quest / POI / map pin icons) ignoring the
-- alpha of its parents: with UIParent at alpha 0 they kept floating on the
-- screen. The minimap itself is hidden while the screen is up (not a
-- protected frame; Show is retried out of combat should it ever be refused).
local function SetMinimapHidden(st, hide)
    local mm = _G.Minimap
    if not mm then return end
    if hide then
        if mm:IsShown() then
            st.minimapHidden = true
            pcall(mm.Hide, mm)
        end
    elseif st.minimapHidden then
        st.minimapHidden = nil
        if not pcall(mm.Show, mm) then
            GUI:RunOOC(function() if _G.Minimap then _G.Minimap:Show() end end, "afk-minimap")
        end
    end
end

function A:Enter(preview)
    local st = self.state
    if st.active or InCombatLockdown() then return false end
    self.Screen:Build()
    st.active, st.preview, st.overlay = true, preview and true or false, false
    st.startTime = GetTime()
    st.savedAlpha = UIParent:GetAlpha()
    if not Plain(st.savedAlpha) or type(st.savedAlpha) ~= "number" then st.savedAlpha = 1 end
    self.Screen:Paint()
    self.Notify:Begin(st.preview)
    self.Screen:Show()
    UIParent:SetAlpha(0)
    SetMinimapHidden(st, true)
    self:StartCamera()
    GUI.Tick:Add(self.TICK, OnTick, 1, true)
    return true
end

-- reason: user | action | back | combat | encounter | world | blocked | disabled
function A:Exit(reason)
    local st = self.state
    if not st.active then return end
    local wasPreview = st.preview
    st.active, st.preview, st.overlay = false, false, false
    self:StopCamera()
    GUI.Tick:Remove(self.TICK)
    self.Screen:Hide()
    UIParent:SetAlpha(st.savedAlpha or 1)    -- alpha is never protected: safe in combat
    SetMinimapHidden(st, false)
    st.savedAlpha = nil
    if not wasPreview and st.afk and (reason == "user" or reason == "action") then
        st.dismissed = true
        if reason == "user" and self:DB().clearAfkFlag then self:ClearAFKFlag() end
    end
    self.Notify:Finish(wasPreview)
end

function A:StartPreview()
    if not self:IsEnabled() then
        self:Print("Enable the AFK Screen module first.")
        return
    end
    if self.state.active then return end
    if InCombatLockdown() then
        self:Print("The preview is not available in combat.")
        return
    end
    self:Enter(true)
end

-- an event that needs an answer arrived (Notify.lua): make Blizzard's dialog usable
function A:HandleAction()
    local st = self.state
    if not st.active then return end
    if self:DB().notify.autoClose then
        self:Exit("action")
    else
        self:Reveal()
    end
end

-- dialogs that answer the action events (only read: IsShown)
local ACTION_DIALOGS = {
    "LFGDungeonReadyPopup", "LFDRoleCheckPopup", "PVPReadyDialog", "ReadyCheckFrame", "LFGListInviteDialog",
    "LFGInvitePopup", "StaticPopup1", "StaticPopup2", "StaticPopup3", "StaticPopup4",
}

-- interface visible again, the screen drops below the DIALOG strata
function A:Reveal()
    local st = self.state
    st.revealUntil = GetTime() + 4
    if st.overlay then return end
    st.overlay = true
    UIParent:SetAlpha(st.savedAlpha or 1)
    SetMinimapHidden(st, false)
    self.Screen:SetOverlay(true)
end

function A:Conceal()
    local st = self.state
    if not st.overlay then return end
    st.overlay = false
    UIParent:SetAlpha(0)
    SetMinimapHidden(st, true)
    self.Screen:SetOverlay(false)
end

function A:OnTick()
    local st = self.state
    if not st.active then
        GUI.Tick:Remove(self.TICK)
        return
    end
    self.Screen:UpdateTime()
    if st.overlay and GetTime() >= st.revealUntil and not AnyShown(ACTION_DIALOGS) then
        self:Conceal()
    end
end

-------------------------------------------------------------------------------
-- Cinematic camera (MoveView* are not protected; the speed argument scales
-- the game's yaw speed, so no CVar is changed)
-------------------------------------------------------------------------------
function A:StartCamera()
    local c = self:DB().camera
    if not c.rotate or self.state.camera then return end
    local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
    local base = tonumber(getCVar and SafeCall(getCVar, "cameraYawMoveSpeed")) or 180
    if base <= 0 then base = 180 end
    local speed = (c.speed or 3) / base
    local dir = c.direction
    if dir == "RANDOM" then dir = (math.random() < 0.5) and "LEFT" or "RIGHT" end
    if dir == "RIGHT" then
        if MoveViewRightStart then MoveViewRightStart(speed) end
    elseif MoveViewLeftStart then
        MoveViewLeftStart(speed)
    end
    self.state.camera = true
end

function A:StopCamera()
    if not self.state.camera then return end
    self.state.camera = false
    if MoveViewLeftStop then MoveViewLeftStop() end
    if MoveViewRightStop then MoveViewRightStop() end
end

-------------------------------------------------------------------------------
-- Events (while the module is enabled)
-------------------------------------------------------------------------------
local BASE_EVENTS = {
    "PLAYER_FLAGS_CHANGED", "CHAT_MSG_SYSTEM", "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "ENCOUNTER_START", "ENCOUNTER_END",
    "CINEMATIC_START", "CINEMATIC_STOP", "PLAY_MOVIE", "STOP_MOVIE",
    "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE",
    "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED",
}

-- events after which a blocked screen may come back
local RECHECK = {
    PLAYER_REGEN_ENABLED = true, CINEMATIC_STOP = true, STOP_MOVIE = true, AUCTION_HOUSE_CLOSED = true,
    TRADE_SKILL_CLOSE = true, PLAYER_CONTROL_GAINED = true,
}

function A:OnEvent(event, arg1)
    local st = self.state
    if event == "PLAYER_FLAGS_CHANGED" then
        if Plain(arg1) and arg1 == "player" then self:SetAFK(self:ReadAFKFlag()) end
    elseif event == "CHAT_MSG_SYSTEM" then
        self:OnSystemMessage(arg1)
    elseif event == "PLAYER_REGEN_DISABLED" then
        if st.active then
            self.Notify:Fire("combat", "You entered combat - the AFK screen was closed.")
            self:Exit("combat")
        end
    elseif event == "ENCOUNTER_START" then
        st.encounter = true
        self:Exit("encounter")
    elseif event == "ENCOUNTER_END" then
        st.encounter = false
        self:Recheck()
    elseif event == "PLAYER_LEAVING_WORLD" then
        self:Exit("world")
    elseif event == "PLAYER_ENTERING_WORLD" then
        st.encounter = false
        local flag = self:ReadAFKFlag()
        if flag ~= nil then st.afk = flag end
        self:Recheck()
    elseif event == "CINEMATIC_START" or event == "PLAY_MOVIE" then
        self:Exit("blocked")
    elseif event == "AUCTION_HOUSE_SHOW" or event == "TRADE_SKILL_SHOW" then
        if self:DB().preventInAh then self:Exit("blocked") end
    elseif event == "PLAYER_CONTROL_LOST" then
        -- flight paths start with a control loss; the taxi flag follows shortly after
        if st.active and self:DB().notOnTaxi then
            C_Timer.After(0.5, function()
                if A.state.active and A:DB().notOnTaxi and UnitOnTaxi and Bool(SafeCall(UnitOnTaxi, "player")) then
                    A:Exit("blocked")
                end
            end)
        end
    elseif RECHECK[event] then
        self:Recheck()
    end
end

function A:OnVehicle(event)
    if event == "UNIT_ENTERED_VEHICLE" then
        if self:DB().notInVehicle then self:Exit("blocked") end
    else
        self:Recheck()
    end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
-- every settings change lands here (live, no reload)
function A:Refresh()
    if not GUI.db or not self:IsEnabled() then return end
    local st = self.state
    if not st.active then return end
    self.Screen:Paint()
    self.Notify:Layout()
    self.Notify:Render()
    -- camera settings apply immediately
    self:StopCamera()
    self:StartCamera()
end

function A:OnEnable()
    for _, e in ipairs(BASE_EVENTS) do
        if A.ValidEvent(e) then GUI:RegisterEvent(e, self, "OnEvent") end
    end
    for _, e in ipairs({ "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE" }) do
        if A.ValidEvent(e) then GUI:RegisterUnitEvent(e, self, "OnVehicle", "player") end
    end
    local st = self.state
    st.dismissed, st.encounter = false, false
    st.afk = self:ReadAFKFlag() or false
    if st.afk then self:Recheck() end
end

function A:OnDisable()
    self:Exit("disabled")
    GUI:UnregisterUnitEvent("UNIT_ENTERED_VEHICLE", self)
    GUI:UnregisterUnitEvent("UNIT_EXITED_VEHICLE", self)
    GUI.Tick:Remove(self.TICK)
end

function A:OnProfileChanged()
    self:Refresh()
end

GUI:On("THEME_CHANGED", A, function() if A:IsEnabled() then A:Refresh() end end)
GUI:On("COLORS_CHANGED", A, function() if A:IsEnabled() then A:Refresh() end end)
GUI:On("PROFILE_SECTION_RESET", A, function(_, _, key)
    if key == "afkscreen" and A:IsEnabled() then A:Refresh() end
end)
