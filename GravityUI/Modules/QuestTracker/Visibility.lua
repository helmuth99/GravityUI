-------------------------------------------------------------------------------
-- GravityUI - Quest Tracker: visibility
-- Rules: always / on mouseover / only in combat / hidden in combat / never,
-- plus "hidden during boss encounters" (raids or everywhere).
--
-- The tracker is only faded (alpha), never hidden: Show / Hide on this Edit
-- Mode frame are protected base calls and Blizzard re-shows it on every
-- update. The fade goes through the shared fade of Quality of Life (several
-- reasons can hold the same frame: its instance autohide, its minigame fade
-- and ours), so the modules never fight over the alpha. The Mythic+ module
-- fades the tracker during keys on its own; after every change of ours it
-- is asked to re-assert its fade.
--
-- While the tracker is invisible (any source), its click targets (headers,
-- quest titles, item buttons, POI buttons, lines, bars) stop taking the
-- mouse so it cannot swallow clicks; restored exactly when it shows again.
-------------------------------------------------------------------------------
local _, GUI = ...
local QT = GUI:GetModule("QuestTracker")
local U = GUI.Utils

local DB = QT.DB
local REASON = "questtracker"

local inCombat, inEncounter, mouseInside = false, false, false
local faded = false

-------------------------------------------------------------------------------
-- Fade (shared with Quality of Life; own fallback when it is missing)
-------------------------------------------------------------------------------
local ownGuard, ownFaded, ownHooked = false, false, false

local function SharedFade()
    local Q = GUI:GetModule("QualityOfLife")
    return Q and Q.Fade
end

local function OwnFade(otf, want)
    if not ownHooked then
        ownHooked = true
        QT.HookOnce(otf, "SetAlpha", function(f)
            if ownGuard or not ownFaded then return end
            ownGuard = true
            f:SetAlpha(0)
            ownGuard = false
        end)
    end
    ownGuard = true
    if want then
        ownFaded = true
        if otf:GetAlpha() ~= 0 then otf:SetAlpha(0) end
    elseif ownFaded then
        ownFaded = false
        otf:SetAlpha(1)
    end
    ownGuard = false
end

local function SetFaded(want)
    local otf = QT.Frame()
    if not otf or want == faded then return end
    faded = want
    local Fade = SharedFade()
    if Fade then Fade:Set(otf, REASON, want) else OwnFade(otf, want) end
    -- the Mythic+ key fade sets the alpha directly: let it re-assert
    local MP = GUI:GetModule("MythicPlus")
    if MP and MP:IsEnabled() and MP.UpdateTracker then
        local ok, err = pcall(MP.UpdateTracker, MP)
        if not ok then geterrorhandler()(err) end
    end
end

-------------------------------------------------------------------------------
-- Rules
-------------------------------------------------------------------------------
local function InRaid()
    local _, kind = IsInInstance()
    return kind == "raid"
end

function QT:WantsHidden()
    if not self:IsEnabled() or GUI:IsUnlocked() then return false end
    local v = DB().visibility
    local mode = v.mode
    if mode == "never" then return true end
    if mode == "combat" and not inCombat then return true end
    if mode == "nocombat" and inCombat then return true end
    if mode == "mouseover" and not mouseInside then return true end
    if inEncounter and (v.encounter == "all" or (v.encounter == "raid" and InRaid())) then return true end
    return false
end

-- the faded tracker takes no mouse (no OnEnter), so hover stays a poll; the
-- rect test only runs when the cursor moved (or once a second: the tracker
-- may grow / move under a resting cursor)
local hoverTicker
local curX, curY, curAt = nil, nil, 0
local function HoverTick()
    local x, y = GetCursorPosition()
    local now = GetTime()
    if x == curX and y == curY and now - curAt < 1 then return end
    curX, curY, curAt = x, y, now
    local otf = QT.Frame()
    local inside = otf and otf:IsVisible() and otf:IsMouseOver() and true or false
    if inside ~= mouseInside then
        mouseInside = inside
        QT:UpdateVisibility()
    end
end

local function UpdateHoverPoll()
    local want = QT:IsEnabled() and DB().visibility.mode == "mouseover"
    if want and not hoverTicker then
        curX = nil
        hoverTicker = C_Timer.NewTicker(0.15, HoverTick)
    elseif not want and hoverTicker then
        hoverTicker:Cancel()
        hoverTicker = nil
        mouseInside = false
    end
end

function QT:UpdateVisibility()
    UpdateHoverPoll()
    SetFaded(self:WantsHidden())
    self:UpdateClickThrough()
end

-------------------------------------------------------------------------------
-- Click-through while invisible
-------------------------------------------------------------------------------
local mouseOff = U.WeakTable()    -- frame -> { click, motion }

local function Off(f)
    if type(f) ~= "table" or not f.SetMouseClickEnabled or mouseOff[f] then return end
    if f.IsProtected and f:IsProtected() and InCombatLockdown() then return end
    local c = f:IsMouseClickEnabled() and true or false
    local m = f:IsMouseMotionEnabled() and true or false
    if not (c or m) then return end
    mouseOff[f] = { c, m }
    f:SetMouseClickEnabled(false)
    f:SetMouseMotionEnabled(false)
end

local function RestoreAll()
    for f, st in pairs(mouseOff) do
        if not (f.IsProtected and f:IsProtected() and InCombatLockdown()) then
            mouseOff[f] = nil
            f:SetMouseClickEnabled(st[1])
            f:SetMouseMotionEnabled(st[2])
        end
    end
end

local function EachValue(t, fn)
    if type(t) ~= "table" then return end
    for _, v in pairs(t) do
        if type(v) == "table" and v.GetObjectType then fn(v) end
    end
end

-- hoisted callbacks (no closures per pass)
local function BlockOff(block)
    Off(block)
    Off(block.HeaderButton)
    Off(block.poiButton)
    EachValue(block.usedLines, Off)
end

local function BarOff(pb)
    Off(pb.Bar)
end

local function ModuleOff(m)
    if m.Header then Off(m.Header.MinimizeButton) end
    if QT.IsWidgetModule(m) then return end
    QT.EachBlock(m, BlockOff)
    EachValue(m.usedRightEdgeFrames, Off)
    EachValue(m.usedProgressBars, BarOff)
end

local function SinksOff(otf)
    if otf.Header then
        Off(otf.Header.MinimizeButton)
        Off(otf.Header.FilterButton)
    end
    QT.EachModule(ModuleOff)
end

function QT:IsInvisible()
    local otf = self.Frame()
    if not (otf and otf:IsShown()) then return false end
    local a = QT.Num(otf:GetAlpha())
    return a ~= nil and a <= 0.01
end

function QT:UpdateClickThrough()
    local otf = self.Frame()
    if not otf then return end
    if self:IsEnabled() and self:IsInvisible() then
        SinksOff(otf)
    elseif next(mouseOff) then
        RestoreAll()
    end
end

-------------------------------------------------------------------------------
-- Events / lifecycle
-------------------------------------------------------------------------------
local clickPending = false
local function FlushClickThrough()
    clickPending = false
    QT:UpdateClickThrough()
end

local function QueueClickThrough()
    if clickPending then return end
    clickPending = true
    C_Timer.After(0, FlushClickThrough)
end

function QT:HookVisibility(otf)
    -- any fade source (ours, Quality of Life, Mythic+) changes the alpha
    self.HookOnce(otf, "SetAlpha", QueueClickThrough)
end

function QT:EnableVisibility()
    inCombat = InCombatLockdown() and true or false
    self:RegisterEvent("PLAYER_REGEN_DISABLED", function()
        inCombat = true
        QT:UpdateVisibility()
    end)
    self:RegisterEvent("PLAYER_REGEN_ENABLED", function()
        inCombat = false
        QT:UpdateVisibility()
    end)
    self:RegisterEvent("ENCOUNTER_START", function()
        inEncounter = true
        QT:UpdateVisibility()
    end)
    self:RegisterEvent("ENCOUNTER_END", function()
        inEncounter = false
        QT:UpdateVisibility()
    end)
    self:RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
        inEncounter = false
        QT:UpdateVisibility()
    end)
    self:UpdateVisibility()
end

function QT:DisableVisibility()
    inEncounter, mouseInside = false, false
    UpdateHoverPoll()
    SetFaded(false)
    RestoreAll()
end

-- loading screen: a running encounter cannot continue
function QT:OnEnterWorld()
    inEncounter = false
    self:UpdateVisibility()
end

GUI:On("UNLOCK_CHANGED", QT, function()
    if QT:IsEnabled() then QT:UpdateVisibility() end
end)
