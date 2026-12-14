-------------------------------------------------------------------------------
-- GravityUI - Action Bars: disposal of Blizzard's bars + broadcaster
--
-- Runs as early as possible (when the profile is loaded, before any of our
-- buttons exist) and only when the module is enabled. Rules:
--   * Blizzard action buttons are never reparented and never get methods
--     replaced. They are hidden in place (events off + "statehidden"); their
--     native key bindings keep driving them, so they must stay alive.
--     (Reparenting freezes their cached action -> Blizzard's own slot filter
--     never matches again -> stale pressAndHoldAction -> broken empower keys.)
--   * Their bars are parked under a hidden frame. No Hide() / SetShown():
--     both route through the protected SetShownBase, and the next combat
--     transition then gets ADDON_ACTION_BLOCKED.
--   * MainActionBar keeps its events and stays in Blizzard's parent chain
--     (needed for vehicle / override transitions and the pet battle micro
--     menu restore). It is made invisible (alpha 0) and mouse-dead instead.
--   * ActionBarButtonEventsFrame is quieted selectively, never with
--     UnregisterAllEvents: its own ACTIONBAR_SLOT_CHANGED + PLAYER_ENTERING_WORLD
--     registrations must stay Blizzard's (untainted) - they keep the hidden
--     ActionButtonN twins' pressAndHoldAction correct, also in combat.
-- Turning the module off requires a /reload (no live restoration: every
-- re-registration from addon code would taint Blizzard's bars).
-------------------------------------------------------------------------------
local _, GUI = ...
local AB = GUI:GetModule("ActionBars")

local MULTI_BARS = { "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarLeft", "MultiBarRight",
                     "MultiBar5", "MultiBar6", "MultiBar7" }
local DEAD_BARS = { "MainMenuBar", "StanceBar", "PetActionBar" }

local issecretvalue = issecretvalue or function() return false end

-------------------------------------------------------------------------------
-- Helpers shared by the module
-------------------------------------------------------------------------------
-- Mouse changes on protected frames are blocked in combat: skip then.
function AB:SafeEnableMouse(frame, enable)
    if not frame then return end
    if frame.IsProtected and frame:IsProtected() and InCombatLockdown() then return end
    if frame.SetMouseClickEnabled then
        frame:SetMouseClickEnabled(enable and true or false)
        frame:SetMouseMotionEnabled(enable and true or false)
    else
        frame:EnableMouse(enable and true or false)
    end
end

-- Hover works, clicks pass through to whatever is behind.
function AB:SafeEnableMouseMotionOnly(frame, enable)
    if not frame then return end
    if frame.IsProtected and frame:IsProtected() and InCombatLockdown() then return end
    if frame.SetMouseClickEnabled then
        frame:SetMouseClickEnabled(false)
        frame:SetMouseMotionEnabled(enable and true or false)
    else
        frame:EnableMouse(enable and true or false)
    end
end

-- Base widget methods. Edit Mode systems override SetPoint / ClearAllPoints /
-- SetParent in Lua; calling those overrides from addon code taints the
-- anchor pass, so Blizzard frames are moved with the plain widget methods.
local base
function AB:Base()
    if not base then
        local meta = getmetatable(CreateFrame("Frame")).__index
        base = { SetPoint = meta.SetPoint, ClearAllPoints = meta.ClearAllPoints,
                 SetParent = meta.SetParent, SetScale = meta.SetScale, SetAlpha = meta.SetAlpha }
    end
    return base
end

function AB:HiddenParent()
    if not self.hidden then
        -- sized to UIParent so reparented frames keep valid rects
        local f = CreateFrame("Frame", "GravityUIHiddenParent", UIParent)
        f:SetAllPoints(UIParent)
        f:Hide()
        self.hidden = f
    end
    return self.hidden
end

-------------------------------------------------------------------------------
-- MainActionBar: invisible + mouse-dead, but alive
-------------------------------------------------------------------------------
-- The page number arrows sit at frame level 100 above our buttons and page
-- the bar invisibly when clicked.
local function KillPagerMouse()
    local mab = _G.MainActionBar
    local pager = _G.ActionBarPageNumber or (mab and mab.ActionBarPageNumber)
    if not pager or not pager.EnableMouse then return end
    AB:SafeEnableMouse(pager, false)
    for _, k in ipairs({ "UpButton", "DownButton" }) do
        local b = pager[k] or _G["ActionBar" .. k]
        if b and b.EnableMouse then AB:SafeEnableMouse(b, false) end
    end
    if pager.GetChildren then
        for _, child in ipairs({ pager:GetChildren() }) do
            if child.EnableMouse then AB:SafeEnableMouse(child, false) end
        end
    end
end

local function ParkMainActionBar()
    local mab = _G.MainActionBar
    if not mab then return end
    mab:SetAlpha(0)
    AB:SafeEnableMouse(mab, false)
    for _, k in ipairs({ "EndCaps", "BorderArt", "Selection" }) do
        local region = mab[k]
        if region and region.SetAlpha then
            region:SetAlpha(0)
            if region.EnableMouse then AB:SafeEnableMouse(region, false) end
        end
    end
    KillPagerMouse()

    local fd = AB:FD(mab)
    if not fd.parkHooked then
        fd.parkHooked = true
        -- Blizzard re-shows the bar on transitions: keep it invisible. Never
        -- Hide() from a hook; alpha only (legal in combat).
        hooksecurefunc(mab, "Show", function(self)
            self:SetAlpha(0)
            if not InCombatLockdown() then KillPagerMouse() end
        end)
        local busy = false
        hooksecurefunc(mab, "SetAlpha", function(self, a)
            if busy then return end
            if issecretvalue(a) or a ~= 0 then
                busy = true
                self:SetAlpha(0)
                busy = false
            end
        end)
    end
end

-- Hide a Blizzard action button in place (never reparent, never replace
-- methods). Blizzard's own UpdateShownButtons hides statehidden buttons.
-- WoW Forever: no "statehidden". Blizzard's own secure path reads it there
-- (opening Talents -> MultiActionBar_ShowAllGrids -> button:SetShowGrid); an
-- attribute written by addon code taints that chain and the following
-- SetFrameStrata gets blocked. The parked bars keep the buttons invisible.
local function QuietHide(btn)
    btn:UnregisterAllEvents()
    if not GUI.isForever then
        btn:SetAttributeNoHandler("statehidden", true)
    end
    -- Bar 1's twins sit inside the alpha-0 MainActionBar at the default bar
    -- position: make sure they can never swallow clicks meant for our bars.
    AB:SafeEnableMouse(btn, false)
end

-------------------------------------------------------------------------------
-- Disposal (out of combat; run once per session)
-------------------------------------------------------------------------------
function AB:Dispose()
    if self.disposed then return end
    if InCombatLockdown() then
        GUI:RunOOC(function() AB:Dispose() end, "ab-dispose")
        return
    end
    self.disposed = true
    local hidden = self:HiddenParent()
    local mab = _G.MainActionBar

    for _, name in ipairs(MULTI_BARS) do
        local bar = _G[name]
        if bar then
            bar:UnregisterAllEvents()
            bar:SetParent(hidden)
            -- Edit Mode's layout pass and UIParent's managed-frame containers
            -- re-parent bars in their default position back to a visible
            -- container; it then shows again -> park it again (no Hide()).
            local fd = self:FD(bar)
            if not fd.reparkHooked then
                fd.reparkHooked = true
                bar:HookScript("OnShow", function(self)
                    if not InCombatLockdown() and self:GetParent() ~= hidden then self:SetParent(hidden) end
                end)
            end
        end
    end

    -- Transforms (e.g. Ascendance) call ValidateActionBarTransition and can
    -- re-show these as invisible dead zones: park them again on show.
    for _, name in ipairs(DEAD_BARS) do
        local bar = _G[name]
        if bar and bar ~= mab then
            bar:UnregisterAllEvents()
            bar:SetParent(hidden)
            local fd = self:FD(bar)
            if not fd.reparkHooked then
                fd.reparkHooked = true
                bar:HookScript("OnShow", function(self)
                    if not InCombatLockdown() and self:GetParent() ~= hidden then self:SetParent(hidden) end
                end)
            end
        end
    end

    ParkMainActionBar()

    -- Blizzard action buttons of bars 1-8
    for _, info in ipairs(self.BARS) do
        if info.blizzBtnPrefix and not info.isPetBar and not info.isStance then
            for i = 1, 12 do
                local btn = _G[info.blizzBtnPrefix .. i]
                if btn then QuietHide(btn) end
            end
        end
    end

    -- cosmetic container (only when it is not MainActionBar's parent)
    local abp = _G.ActionBarParent
    if abp and abp ~= UIParent and not (mab and mab:GetParent() == abp) then
        abp:SetParent(hidden)
    end

    -- Keep Blizzard's multi bars "enabled" so the hidden twins keep their
    -- action state (native key routing relies on them).
    for i = 1, 4 do
        pcall(SetCVar, "SHOW_MULTI_ACTIONBAR_" .. i, "1")
    end

    self:QuietBroadcasters()
    self:WatchDisposal()
end

-------------------------------------------------------------------------------
-- Safety net: Blizzard applies the Edit Mode layout after login / loading
-- screens and on layout changes, which can hand the stock bars back to a
-- visible parent. Re-park everything that escaped (out of combat only).
-------------------------------------------------------------------------------
function AB:Repark()
    if not self.disposed then return end
    if InCombatLockdown() then
        GUI:RunOOC(function() AB:Repark() end, "ab-repark")
        return
    end
    local hidden = self:HiddenParent()
    local mab = _G.MainActionBar
    for _, list in ipairs({ MULTI_BARS, DEAD_BARS }) do
        for _, name in ipairs(list) do
            local bar = _G[name]
            if bar and bar ~= mab and bar:GetParent() ~= hidden then
                bar:SetParent(hidden)
            end
        end
    end
    ParkMainActionBar()
    local abp = _G.ActionBarParent
    if abp and abp ~= UIParent and abp:GetParent() ~= hidden and not (mab and mab:GetParent() == abp) then
        abp:SetParent(hidden)
    end
end

local watcher
function AB:WatchDisposal()
    if watcher then return end
    watcher = CreateFrame("Frame")
    watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    watcher:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
    watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
    watcher:SetScript("OnEvent", function()
        -- after Blizzard's own handlers for the same event
        C_Timer.After(0.1, function() AB:Repark() end)
    end)
    if EventRegistry and EventRegistry.RegisterCallback then
        pcall(EventRegistry.RegisterCallback, EventRegistry, "EditMode.Exit", function()
            C_Timer.After(0.1, function() AB:Repark() end)
        end, watcher)
    end
    C_Timer.After(1, function() AB:Repark() end)
end

-------------------------------------------------------------------------------
-- Broadcasters
-------------------------------------------------------------------------------
local ABEF_QUIET = { "UPDATE_BINDINGS", "GAME_PAD_ACTIVE_CHANGED", "PET_BAR_UPDATE", "UNIT_FLAGS",
                     "UNIT_AURA", "PLAYER_MOUNT_DISPLAY_CHANGED" }
-- The "tick set": only needed by Blizzard's own vehicle / override / extra
-- buttons, re-added only while those exist.
local TICK_SET = { "ACTIONBAR_UPDATE_COOLDOWN", "ACTIONBAR_UPDATE_STATE", "ACTIONBAR_UPDATE_USABLE",
                   "SPELL_UPDATE_COOLDOWN", "UPDATE_SHAPESHIFT_FORM" }

local tickOn = true   -- Blizzard starts with the tick set registered

-- WoW Forever puts two of Blizzard's own on-screen bars on
-- ActionBarButtonEventsFrame: the shaman totem bar (MultiCastActionBarFrame)
-- and the bars of the Gamepad interface style. Their icons, cooldowns and
-- keybind texts only refresh through its own (untainted) registrations, which
-- nothing of ours can put back. For a shaman, or with the Gamepad style active
-- at login, that frame is never touched. Decided once. Retail: never kept.
local function GamepadStyle()
    local style = rawget(_G, "C_InputInterfaceStyle")
    local types = Enum and Enum.InputDeviceInterfaceType
    if not (style and style.GetCurrentStyle and types and types.Gamepad) then return false end
    local ok, cur = pcall(style.GetCurrentStyle)
    return (ok and not issecretvalue(cur) and cur == types.Gamepad) and true or false
end

local keepABEF
local function KeepBlizzardABEF()
    if not GUI.isForever then return false end
    if keepABEF == nil then
        local _, class = UnitClass("player")
        if not class then return true end          -- unknown yet: stay hands-off
        keepABEF = (class == "SHAMAN") or GamepadStyle()
    end
    return keepABEF
end
AB.KeepBlizzardABEF = KeepBlizzardABEF

-- Forever: switching to the Gamepad style after the frame was quieted leaves
-- its bars unpainted until a reload -> say so once.
local function WatchInterfaceStyle()
    if AB.styleWatch or KeepBlizzardABEF() then return end
    if not (C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid("INPUT_DEVICE_INTERFACE_TRANSITION")) then return end
    local f = CreateFrame("Frame")
    AB.styleWatch = f
    f:RegisterEvent("INPUT_DEVICE_INTERFACE_TRANSITION")
    f:SetScript("OnEvent", function(self)
        -- the style reads right one frame after the transition
        C_Timer.After(0, function()
            if not GamepadStyle() then return end
            self:UnregisterAllEvents()
            GUI:Print("The interface style changed. Type /reload so the action bars match it.")
        end)
    end)
end

function AB:QuietBroadcasters()
    -- Forever: the interface style is settled at login, not before
    if GUI.isForever and IsLoggedIn and not IsLoggedIn() then
        if not self.quietAtLogin then
            local f = CreateFrame("Frame")
            self.quietAtLogin = f
            f:RegisterEvent("PLAYER_LOGIN")
            f:SetScript("OnEvent", function(frame)
                frame:UnregisterAllEvents()
                AB:QuietBroadcasters()
            end)
        end
        return
    end
    local abef = _G.ActionBarButtonEventsFrame
    if abef and not KeepBlizzardABEF() then
        for _, ev in ipairs(ABEF_QUIET) do pcall(abef.UnregisterEvent, abef, ev) end
        for _, ev in ipairs(TICK_SET) do pcall(abef.UnregisterEvent, abef, ev) end
        tickOn = false
    end
    -- Our buttons land in its list through the template mixin; its loop
    -- would dispatch to them tainted. Proc glows etc. are painted by us.
    local aaef = _G.ActionBarActionEventsFrame
    if aaef then aaef:UnregisterAllEvents() end
    if GUI.isForever then WatchInterfaceStyle() end
end

local function CooldownsSecret()
    if not (C_Secrets and C_Secrets.ShouldCooldownsBeSecret) then return false end
    local ok, secret = pcall(C_Secrets.ShouldCooldownsBeSecret)
    if not ok or issecretvalue(secret) then return true end
    return secret and true or false
end

local function HasBar(name)
    local fn = (C_ActionBar and C_ActionBar[name]) or _G[name]
    if not fn then return false end
    local ok, v = pcall(fn)
    if not ok or issecretvalue(v) then return false end
    return v and true or false
end

function AB:NeedsBlizzardTicks()
    return HasBar("HasVehicleActionBar") or HasBar("HasOverrideActionBar") or HasBar("HasExtraActionBar")
end

-- Re-add the tick set only while Blizzard-owned vehicle / override / extra
-- buttons exist, and never while cooldowns are secret: our registration would
-- dispatch Blizzard's SetCooldown under our taint and get rejected.
-- Recomputed from Blizzard's answers, never from IsShown().
-- WoW Forever: never. Our registrations taint every dispatch there and
-- Blizzard's handlers then write tainted fields onto its own buttons (later
-- blocked SetShown / SetFrameStrata in combat); its UpdateAction also reads
-- the cast animation fields first. The vehicle buttons keep the two seeding
-- events plus our own paints (PaintOverrideButtons).
function AB:UpdateBroadcasterNeed()
    if GUI.isForever then return end
    local abef = _G.ActionBarButtonEventsFrame
    if not abef or not self.disposed then return end
    local want = self:NeedsBlizzardTicks() and not CooldownsSecret()
    if want == tickOn then return end
    tickOn = want
    for _, ev in ipairs(TICK_SET) do
        if want then pcall(abef.RegisterEvent, abef, ev) else pcall(abef.UnregisterEvent, abef, ev) end
    end
end

-- Remove one of OUR buttons from Blizzard's broadcaster list. The template
-- inserted it under addon execution (tainted entry). Nil it in place - never
-- tremove, which would shift and rewrite Blizzard's later entries as tainted.
function AB:RemoveFromBroadcaster(btn)
    local abef = _G.ActionBarButtonEventsFrame
    local list = abef and abef.frames
    if type(list) ~= "table" then return end
    local tail = #list
    if tail > 0 and list[tail] == btn then
        list[tail] = nil
        return
    end
    for k, f in pairs(list) do
        if f == btn then list[k] = nil end
    end
end

-- 12.2: take one of OUR buttons out of the broadcasters' shownFrames lists
-- (filled by the template's OnShow under addon execution, see AB:Own122 in
-- Buttons.lua). Keyed by the button: a nil write removes the entry, nothing
-- of Blizzard's moves.
function AB:RemoveFromShownLists(btn)
    local abef = _G.ActionBarButtonEventsFrame
    local list = abef and abef.shownFrames
    if type(list) == "table" and list[btn] ~= nil then list[btn] = nil end
    local aaef = _G.ActionBarActionEventsFrame
    list = aaef and aaef.shownFrames
    if type(list) == "table" and list[btn] ~= nil then list[btn] = nil end
end

-- Paint the cooldown of a Blizzard-owned button we do not rebuild
-- (OverrideActionBarButton1-6, ExtraActionButton1). Secret-safe: duration
-- objects only; the slot is read from the attribute (reading btn.action in
-- combat taints).
function AB:ForceCooldownPaint(btn)
    if self.Swapping() then return end
    local cd = btn and btn.cooldown
    if not cd then return end
    local action = btn:GetAttribute("action")
    if not action or not C_ActionBar or not C_ActionBar.GetActionCooldown then return end
    local okHas, has = pcall(HasAction, action)
    if not okHas or (not issecretvalue(has) and not has) then return end
    local info = C_ActionBar.GetActionCooldown(action)
    if info and info.isActive then
        local dur = C_ActionBar.GetActionCooldownDuration and C_ActionBar.GetActionCooldownDuration(action)
        if dur then cd:SetCooldownFromDurationObject(dur) end
    else
        pcall(cd.Clear, cd)
    end
end
