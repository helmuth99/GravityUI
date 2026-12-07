-------------------------------------------------------------------------------
-- GravityUI - World Marks: pull countdown + break timer
--
-- Pull: Blizzard's party countdown (C_PartyInfo.DoCountdown, looked up at call
-- time - boss mods that wrap it keep working; BigWigs shows its own bar from
-- the countdown events). Cancel = DoCountdown(0). The running countdown is
-- tracked from START_PLAYER_COUNTDOWN / CANCEL_PLAYER_COUNTDOWN, so pulls
-- started by others show on our button too. The countdown travels through
-- chat: refused in combat and during chat messaging lockdown.
--
-- Break: own break bar (mover "WM_Break") that survives a reload, plus the
-- boss mod break protocols so DBM / BigWigs users get their bar:
--   BigWigs  prefix "BigWigs"  "P^Break^<seconds>"
--   DBM      prefix "D5"       "\t1\tBT\t<seconds>"
-- (60 - 3600 seconds, 0 = cancel; receivers accept it from lead / assist.)
-------------------------------------------------------------------------------
local _, GUI = ...
local WM = GUI:GetModule("WorldMarks")
if not WM then return end

local T = GUI.Theme
local time = time or function() return math.floor(GetTime()) end

local Timers = {}
WM.Timers = Timers

local MAX_COUNTDOWN = (Constants and Constants.PartyCountdownConstants
    and Constants.PartyCountdownConstants.MaxCountdownSeconds) or 3600
local BREAK_ICON = 134062   -- inv_misc_fork&knife

-------------------------------------------------------------------------------
-- Pull countdown
-------------------------------------------------------------------------------
local pullEnd = 0

function WM:PullRunning() return pullEnd > GetTime() end
function WM:PullRemaining() return math.max(0, pullEnd - GetTime()) end

function WM:PullDefault()
    local p = self:PullDB()
    if p.useLast and (p.last or 0) > 0 then return p.last end
    return p.seconds or 10
end

function WM:PullBlock()
    if self:InCombat() then return "Not available in combat." end
    if self:ChatLocked() then return "The countdown is blocked right now (chat restrictions in this encounter / key)." end
    if not self:CanLead() then
        return self:InRaid() and "Requires raid leader or assistant." or "Requires party leader."
    end
    return nil
end

local function DoCountdown(sec)
    local fn = C_PartyInfo and C_PartyInfo.DoCountdown
    if not fn then return false end
    fn(sec)
    return true
end

function WM:StartPull(sec, custom)
    sec = math.floor(tonumber(sec) or 0)
    if sec < 1 then return end
    local block = self:PullBlock()
    if block then self:Notify(block) return end
    sec = math.min(sec, MAX_COUNTDOWN)
    if custom then self:PullDB().last = sec end
    if not DoCountdown(sec) then self:Notify("The group countdown is not available in this game client.") end
end

function WM:CancelPull()
    if not self:PullRunning() then return end
    if self:InCombat() or self:ChatLocked() then
        self:Notify("The countdown can't be cancelled right now (combat / chat restrictions).")
        return
    end
    DoCountdown(0)
end

function WM:OpenPullInput(anchor)
    local p = self:PullDB()
    self:OpenNumberPopup({
        title = "Pull timer", suffix = "seconds", value = p.last or p.seconds,
        presets = p.presets, min = 1, max = MAX_COUNTDOWN, anchor = anchor,
        acceptText = "Start", scale = self:BarDB().scale,
        onAccept = function(v) WM:StartPull(v, true) end,
    })
end

local function PullTick()
    if WM.Bar then WM.Bar:UpdatePull() end
    if WM.Tools then WM.Tools:UpdateTimers() end
    if not WM:PullRunning() then
        pullEnd = 0
        GUI.Tick:Remove("worldmarks:pull")
    end
end

function Timers:START_PLAYER_COUNTDOWN(_, _, timeRemaining)
    local t = WM.PlainNumber(timeRemaining)
    if not t or t <= 0 then return end
    pullEnd = GetTime() + t
    GUI.Tick:Add("worldmarks:pull", PullTick, 0.1, true)
end

function Timers:CANCEL_PLAYER_COUNTDOWN()
    pullEnd = 0
    GUI.Tick:Remove("worldmarks:pull")
    PullTick()
end

-------------------------------------------------------------------------------
-- Break timer
-------------------------------------------------------------------------------
local breakEnd, breakTotal = 0, 0       -- GetTime() based while running

function WM:BreakRunning() return breakEnd > GetTime() end
function WM:BreakRemaining() return math.max(0, breakEnd - GetTime()) end

function WM:BreakBlock()
    if self:InCombat() then return "Not available in combat." end
    if self:EncounterActive() then return "Not available during an encounter." end
    if self:InGroup() and not self:IsAssist() then
        return self:InRaid() and "Requires raid leader or assistant." or "Requires party leader."
    end
    return nil
end

local function Clock(sec)
    sec = math.max(0, math.floor(sec + 0.5))
    return ("%d:%02d"):format(math.floor(sec / 60), sec % 60)
end
WM.Clock = Clock

-- boss mod protocols + optional chat line (never during chat lockdown)
local function Broadcast(seconds)
    local b = WM:BreakDB()
    if not WM:InGroup() or WM:ChatLocked() then return end
    local channel = WM:GroupChannel()
    local addonChannel = (channel == "INSTANCE_CHAT") and "INSTANCE_CHAT" or "RAID"
    local send = C_ChatInfo and C_ChatInfo.SendAddonMessage
    if b.announce and send then
        send("BigWigs", "P^Break^" .. seconds, addonChannel)
        send("D5", ("\t1\tBT\t%d"):format(seconds), addonChannel)
    end
    if b.chat then
        local say = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
        if say then
            local msg = seconds > 0 and ("Break: %d min"):format(math.floor(seconds / 60 + 0.5)) or "Break cancelled."
            local ch = channel
            if b.warning and WM:InRaid() and WM:IsAssist() then ch = "RAID_WARNING" end
            say(msg, ch)
        end
    end
end

local function SaveBreak(by)
    local c = WM:CharDB()
    if breakEnd > GetTime() then
        c.breakEnd = time() + math.floor(breakEnd - GetTime() + 0.5)
        c.breakTotal = breakTotal
        c.breakBy = by or c.breakBy or ""
    else
        c.breakEnd, c.breakTotal, c.breakBy = 0, 0, ""
    end
end

function Timers:BeginBreak(seconds, by)
    breakTotal = seconds
    breakEnd = GetTime() + seconds
    self.breakBy = by
    SaveBreak(by)
    GUI.Tick:Add("worldmarks:break", function() Timers:BreakTick() end, 0.1, true)
    self:UpdateBreakBar()
end

function Timers:EndBreak(finished)
    local was = breakEnd > 0
    breakEnd, breakTotal = 0, 0
    SaveBreak()
    GUI.Tick:Remove("worldmarks:break")
    self:UpdateBreakBar()
    if WM.Tools then WM.Tools:UpdateTimers() end
    if finished and was then
        if WM:BreakDB().bar.sound then PlaySound(SOUNDKIT.RAID_WARNING or 8959, "Master") end
        WM:Notify("Break is over.")
    end
end

function WM:StartBreak(minutes, custom)
    minutes = math.floor(tonumber(minutes) or 0)
    if minutes < 1 then return end
    minutes = math.min(minutes, 60)
    local block = self:BreakBlock()
    if block then self:Notify(block) return end
    if custom then self:BreakDB().last = minutes end
    local seconds = minutes * 60
    Timers:BeginBreak(seconds, UnitName("player"))
    Broadcast(seconds)
    self:Notify(("Break started: %d min."):format(minutes))
end

function WM:CancelBreak()
    if not self:BreakRunning() then return end
    Timers:EndBreak(false)
    if not self:BreakBlock() then Broadcast(0) end
    self:Notify("Break cancelled.")
end

function WM:OpenBreakInput(anchor)
    local b = self:BreakDB()
    self:OpenNumberPopup({
        title = "Break timer", suffix = "minutes", value = b.last or b.minutes,
        presets = b.presets, min = 1, max = 60, anchor = anchor,
        acceptText = "Start", scale = self:ToolsDB().scale,
        onAccept = function(v) WM:StartBreak(v, true) end,
    })
end

function Timers:BreakTick()
    local rem = WM:BreakRemaining()
    if rem <= 0 then
        self:EndBreak(true)
        return
    end
    self:UpdateBreakBar()
    if WM.Tools then WM.Tools:UpdateTimers() end
end

-- breaks started by other leaders through DBM / BigWigs (every addon message
-- of the group lands here: prefix first, then a plain text test before any
-- conversion / split - pull timers and version pings are the bulk)
function Timers:CHAT_MSG_ADDON(_, prefix, msg, channel, sender)
    prefix = WM.PlainString(prefix)
    if prefix ~= "BigWigs" and prefix ~= "D5" then return end
    msg = WM.PlainString(msg)
    if not msg then return end
    if prefix == "BigWigs" then
        if msg:sub(1, 8) ~= "P^Break^" then return end
    elseif not msg:find("\tBT\t", 1, true) then
        return
    end
    sender = WM.PlainString(sender)
    if not sender then return end
    channel = WM.Plain(channel)
    if channel ~= "RAID" and channel ~= "PARTY" and channel ~= "INSTANCE_CHAT" then return end
    local seconds
    if prefix == "BigWigs" then
        local kind, what, extra = strsplit("^", msg)
        if kind == "P" and what == "Break" then seconds = tonumber(extra) end
    else
        local _, _, sub, arg = strsplit("\t", msg)
        if sub == "BT" then seconds = tonumber(arg) end
    end
    if not seconds then return end
    local who = Ambiguate and Ambiguate(sender, "none") or sender
    if UnitIsUnit and WM.Bool(UnitIsUnit(who, "player")) then return end
    if not (WM.Bool(UnitIsGroupLeader(who)) or WM.Bool(UnitIsGroupAssistant(who))) then return end
    if seconds == 0 then
        if WM:BreakRunning() then self:EndBreak(false) WM:Notify(who .. " cancelled the break.") end
    elseif seconds >= 60 and seconds <= 3600 then
        local t = GetTime()
        if self.lastRecv and t - self.lastRecv < 1 then return end   -- both protocols arrive together
        self.lastRecv = t
        self:BeginBreak(seconds, who)
        WM:Notify(("%s started a break: %d min."):format(who, math.floor(seconds / 60 + 0.5)))
    end
end

-------------------------------------------------------------------------------
-- Break bar
-------------------------------------------------------------------------------
function Timers:CreateBreakBar()
    if self.bar then return end
    local holder = GUI:CreateMover(WM.BREAK_MOVER, "Break Timer", 260, 22, { "TOP", "TOP", 0, -190 })
    if WM.BreakEditTabs then GUI:SetMoverSettings(WM.BREAK_MOVER, WM:BreakEditTabs()) end
    local f = CreateFrame("Frame", "GravityUI_WMBreakBar", UIParent)
    f:SetAllPoints(holder)
    f:SetFrameStrata("MEDIUM")
    GUI:CreateBackdrop(f, { shadow = true })

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(BREAK_ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.icon = icon

    local sb = CreateFrame("StatusBar", nil, f)
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(1)
    f.sb = sb

    f.label = sb:CreateFontString(nil, "OVERLAY")
    f.time = sb:CreateFontString(nil, "OVERLAY")
    local cfg = WM:BreakDB().bar.text
    T:ApplyTextFont(f.label, cfg, cfg.size, nil, "text")
    T:ApplyTextFont(f.time, cfg, cfg.size, nil, "text")
    f.label:SetPoint("LEFT", 6, 0)
    f.label:SetJustifyH("LEFT")
    f.time:SetPoint("RIGHT", -6, 0)
    f.time:SetJustifyH("RIGHT")
    f.label:SetText("Break")
    f.time:SetText("")

    -- right-click cancels (own breaks) / hides (breaks of others)
    f:EnableMouse(true)
    f:SetScript("OnMouseUp", function(_, button)
        if button ~= "RightButton" or not WM:BreakRunning() then return end
        if Timers.breakBy == UnitName("player") then WM:CancelBreak() else Timers:EndBreak(false) end
    end)
    f:Hide()
    self.bar = f
end

function Timers:StyleBreakBar()
    local f = self.bar
    local b = WM:BreakDB().bar
    local h = math.max(8, b.height or 22)
    local w = math.max(60, b.width or 260)
    GUI:SetMoverSize(WM.BREAK_MOVER, w, h)
    GUI:SetBackdropColor(f, 0, 0, 0, b.bgAlpha or 0.6)
    GUI:SetBorderColor(f, T:Color("border"))
    GUI:SetShadowShown(f, T:Get().shadows)
    f.icon:SetShown(b.icon and true or false)
    f.icon:ClearAllPoints()
    f.icon:SetPoint("TOPLEFT", 1, -1)
    f.icon:SetSize(h - 2, h - 2)
    f.sb:ClearAllPoints()
    f.sb:SetPoint("TOPLEFT", b.icon and (h + 1) or 1, -1)
    f.sb:SetPoint("BOTTOMRIGHT", -1, 1)
    local tex = (b.texture and b.texture ~= "") and GUI.Media:Statusbar(b.texture) or T:Statusbar()
    f.sb:SetStatusBarTexture(tex)
    local r, g, bl
    if b.useAccent then r, g, bl = T:Accent() else r, g, bl = b.color[1], b.color[2], b.color[3] end
    f.sb:SetStatusBarColor(r, g, bl, 1)
    T:ApplyTextFont(f.label, b.text, b.text.size, nil, "text")
    T:ApplyTextFont(f.time, b.text, b.text.size, nil, "text")
end

function Timers:UpdateBreakBar()
    if not self.bar then return end
    local f = self.bar
    local b = WM:BreakDB().bar
    local running = WM:BreakRunning()
    local preview = WM:Previewing("breakBar")
    local show = WM:IsEnabled() and b.enabled and (running or preview)
    GUI:SetMoverEnabled(WM.BREAK_MOVER, WM:IsEnabled() and b.enabled and true or false)
    f:SetShown(show and true or false)
    if not show then return end
    if running then
        local rem = WM:BreakRemaining()
        f.sb:SetValue(breakTotal > 0 and rem / breakTotal or 0)
        local by = self.breakBy
        f.label:SetText((by and by ~= UnitName("player")) and ("Break (" .. by .. ")") or "Break")
        f.time:SetText(Clock(rem))
    else
        f.sb:SetValue(0.6)
        f.label:SetText("Break")
        f.time:SetText("6:00")
    end
end

-------------------------------------------------------------------------------
-- Part lifecycle
-------------------------------------------------------------------------------
function Timers:Enable()
    GUI:RegisterEvent("START_PLAYER_COUNTDOWN", Timers)
    GUI:RegisterEvent("CANCEL_PLAYER_COUNTDOWN", Timers)
    self:CreateBreakBar()
    -- a break that was running before the reload continues
    local c = WM:CharDB()
    local left = (c.breakEnd or 0) - time()
    if left > 0 and breakEnd <= GetTime() then
        breakTotal = (c.breakTotal and c.breakTotal > 0) and c.breakTotal or left
        breakEnd = GetTime() + left
        self.breakBy = (c.breakBy ~= "" and c.breakBy) or nil
    end
    if WM:BreakRunning() then
        GUI.Tick:Add("worldmarks:break", function() Timers:BreakTick() end, 0.1, true)
    end
end

function Timers:Refresh()
    self:CreateBreakBar()
    if WM:BreakDB().receive then
        if not self.prefixes and C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
            C_ChatInfo.RegisterAddonMessagePrefix("BigWigs")
            C_ChatInfo.RegisterAddonMessagePrefix("D5")
            self.prefixes = true
        end
        GUI:RegisterEvent("CHAT_MSG_ADDON", Timers)
    else
        GUI:UnregisterEvent("CHAT_MSG_ADDON", Timers)
    end
    self:StyleBreakBar()
    self:UpdateBreakBar()
    if WM.Bar then WM.Bar:UpdatePull() end
end

function Timers:Disable()
    GUI:UnregisterAllEvents(Timers)
    GUI.Tick:Remove("worldmarks:pull")
    GUI.Tick:Remove("worldmarks:break")
    pullEnd = 0
    if self.bar then
        self.bar:Hide()
        GUI:SetMoverEnabled(WM.BREAK_MOVER, false)
    end
end

