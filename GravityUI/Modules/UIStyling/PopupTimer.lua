-------------------------------------------------------------------------------
-- GravityUI - UI Styling: countdown bar under timed popups
--
--   * dungeon ready popup (LFGDungeonReadyPopup: "A group has been formed"
--     and the following ready status page): 40 s from LFG_PROPOSAL_SHOW.
--     The game has no API for the proposal's expiry (Blizzard shows no
--     timer; BigWigs uses the same fixed 40 s). Ends on LFG_PROPOSAL_DONE /
--     FAILED / SUCCEEDED.
--   * ready check (ReadyCheckListenerFrame): READY_CHECK timeLeft, after a
--     reload GetReadyCheckTimeLeft(). Ends on READY_CHECK_FINISHED.
--
--   Own frames only, parented to the popup (hidden together with it) and
--   anchored below it, width = popup width. One OnUpdate (throttled) that
--   only runs while the bar is visible.
--
--   BigWigs: its queue timer (BigWigs\Tools\LFGTimer.lua, an unnamed status
--   bar on LFGDungeonReadyPopup, announced as "QueueTimer" through the
--   message BigWigs_FrameCreated) is faded with SetAlpha(0) while our bar
--   replaces it. Nothing is written onto BigWigs' frame, its settings stay
--   untouched; restore / option off gives it alpha 1 back.
--
--   Options live in the owning skins (Queue & Invite Popups, Ready Check):
--   US.PopupTimer.Defaults(t, bigwigs) / US.PopupTimer.Options(L, ref, H, o).
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local T = GUI.Theme
local Usable = US.Usable

local pairs, pcall, type, select = pairs, pcall, type, select
local max, min, floor = math.max, math.min, math.floor
local issecretvalue = issecretvalue or function() return false end

local PT = {}
US.PopupTimer = PT

local LFG_DURATION = 40          -- seconds an LFG proposal stays open
local WARN_FROM = 10             -- warning colors in the last seconds
local THROTTLE = 0.04
local ORANGE = { 1, 0.55, 0.1 }
local RED = { 0.9, 0.15, 0.1 }

local DEFAULTS = {
    timer = true,                -- countdown bar below the popup
    timerHeight = 10,
    timerTextSize = 11,
    timerWarn = true,            -- accent -> orange -> red in the last seconds
}

local timers = {}                -- key -> state (own table)
local owner = {}                 -- event / message owner

local function G(name) return rawget(_G, name) end

local function Plain(v)
    return type(v) == "number" and not issecretvalue(v) and v or nil
end

-------------------------------------------------------------------------------
-- Defaults / options for the owning skins
-------------------------------------------------------------------------------
function PT.Defaults(t, bigwigs)
    t = t or {}
    for k, v in pairs(DEFAULTS) do
        if t[k] == nil then t[k] = v end
    end
    if bigwigs and t.replaceBigWigs == nil then t.replaceBigWigs = true end
    return t
end

function PT.Options(L, ref, H, o)
    o = o or {}
    local S = L:Section("Countdown")
    S:Toggle("Countdown bar", H.Get(ref, "timer"), H.Set(ref, "timer"),
        o.tip or "Flat bar with the remaining time below the popup.")
    if o.bigwigs then
        S:Toggle("Replace BigWigs timer", H.Get(ref, "replaceBigWigs"), H.Set(ref, "replaceBigWigs"),
            "Hides BigWigs' own queue timer bar below the popup while the countdown bar is on. "
            .. "BigWigs' settings are not changed. No effect without BigWigs.")
    end
    S:Slider("Bar height", 4, 24, 1, H.Get(ref, "timerHeight"), H.Set(ref, "timerHeight"))
    S:Slider("Text size", 8, 18, 1, H.Get(ref, "timerTextSize"), H.Set(ref, "timerTextSize"))
    S:Toggle("Warning colors", H.Get(ref, "timerWarn"), H.Set(ref, "timerWarn"),
        "The bar turns from the accent color to orange and red in the last 10 seconds.")
end

-------------------------------------------------------------------------------
-- Bar
-------------------------------------------------------------------------------
local function DB(st) return st.skin:DB() end

local function Wanted(st)
    return st.skin and st.skin:IsActive() and DB(st).timer ~= false
end

local function Lerp(a, b, p)
    return a[1] + (b[1] - a[1]) * p, a[2] + (b[2] - a[2]) * p, a[3] + (b[3] - a[3]) * p
end

local function Paint(st, left)
    local ar, ag, ab = T:Accent()
    local r, g, b = ar, ag, ab
    if DB(st).timerWarn ~= false and left < WARN_FROM then
        local half = WARN_FROM / 2
        if left > half then
            r, g, b = Lerp({ ar, ag, ab }, ORANGE, (WARN_FROM - left) / half)
        else
            r, g, b = Lerp(ORANGE, RED, (half - left) / half)
        end
    end
    st.bar:SetStatusBarColor(r, g, b, 1)
end

local function Tick(st)
    if not st.expires then return end
    local left = st.expires - GetTime()
    if left <= 0 then
        st.expires = nil
        st.frame:Hide()
        return
    end
    st.bar:SetValue(min(1, left / st.duration))
    if left >= 60 then
        st.text:SetFormattedText("%d:%02d", floor(left / 60), floor(left % 60))
    else
        st.text:SetFormattedText("%.1f", left)
    end
    Paint(st, left)
end

local function OnUpdate(f, elapsed)
    local st = f.state                      -- own frame: own field
    st.acc = st.acc + elapsed
    if st.acc < THROTTLE then return end
    st.acc = 0
    Tick(st)
end

local function Build(st)
    if st.frame then return st.frame end
    local parent = st.parent()
    if not Usable(parent) then return nil end
    local f = CreateFrame("Frame", nil, parent)
    f:Hide()
    f:EnableMouse(false)
    f.state = st
    local bar = CreateFrame("StatusBar", nil, f)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(1)
    local text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER", bar, "CENTER", 0, 0)
    text:SetJustifyH("CENTER")
    text:SetWordWrap(false)
    st.frame, st.bar, st.text, st.acc = f, bar, text, 0
    f:SetScript("OnUpdate", OnUpdate)
    return f
end

local function Style(st)
    local f, db, skin = st.frame, DB(st), st.skin
    local anchor = (st.anchor and st.anchor()) or f:GetParent()
    local h = Plain(db.timerHeight) or DEFAULTS.timerHeight
    h = max(4, min(30, h))
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
    f:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -4)
    f:SetHeight(h)
    skin:Box(f, { kind = "window", accent = false, title = false, shadow = false, square = true })
    local px = GUI:Pixel(f)
    st.bar:ClearAllPoints()
    st.bar:SetPoint("TOPLEFT", f, "TOPLEFT", px, -px)
    st.bar:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -px, px)
    local tex = US:Bar()
    st.bar:SetStatusBarTexture(tex or T:Statusbar() or GUI.Media.tex.white)
    local size = Plain(db.timerTextSize) or DEFAULTS.timerTextSize
    skin:Text(st.text, { size = max(6, min(24, size)), outline = "OUTLINE" })
    st.text:SetTextColor(1, 1, 1, 1)
end

local function Stop(key)
    local st = timers[key]
    if not st then return end
    st.expires = nil
    if st.frame then st.frame:Hide() end
end

-- left: remaining seconds, total: full duration (bar fraction)
local function Start(key, left, total)
    local st = timers[key]
    if not st then return end
    if not (Wanted(st) and left and left > 0) then Stop(key) return end
    if not Build(st) then return end
    st.expires = GetTime() + left
    st.duration = max(total or left, left, 0.1)
    st.acc = 0
    Style(st)
    st.frame:Show()
    Tick(st)
end

-------------------------------------------------------------------------------
-- BigWigs queue timer
-------------------------------------------------------------------------------
local bwBar, bwFaded, bwHooked

local function BigWigsLoaded()
    if not (C_AddOns and C_AddOns.IsAddOnLoaded) then return false end
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "BigWigs")
    return ok and loaded and true or false
end

local function HookBigWigs()
    if bwHooked then return end
    local loader = G("BigWigsLoader")
    if type(loader) ~= "table" or type(loader.RegisterMessage) ~= "function" then return end
    bwHooked = true
    pcall(loader.RegisterMessage, owner, "BigWigs_FrameCreated", function(_, frame, name)
        if name == "QueueTimer" and type(frame) == "table" then
            bwBar = frame
            PT.UpdateBigWigs()
        end
    end)
end

-- fallback (frame created before our message hook): BigWigs' bar is the
-- only unnamed status bar directly on the popup
local function FindBigWigs()
    if bwBar then return bwBar end
    if not BigWigsLoaded() then return nil end
    local popup = G("LFGDungeonReadyPopup")
    if not Usable(popup) then return nil end
    local st = timers.lfg
    for i = 1, select("#", popup:GetChildren()) do
        local c = select(i, popup:GetChildren())
        if c and c ~= (st and st.frame) and c.GetObjectType and c:GetObjectType() == "StatusBar"
            and not c:GetName() then
            bwBar = c
            break
        end
    end
    return bwBar
end

function PT.UpdateBigWigs()
    local st = timers.lfg
    local hide = st and Wanted(st) and DB(st).replaceBigWigs ~= false
    local bar = (hide or bwFaded) and FindBigWigs()
    if not bar then return end
    if hide then
        pcall(bar.SetAlpha, bar, 0)
        bwFaded = true
    elseif bwFaded then
        pcall(bar.SetAlpha, bar, 1)
        bwFaded = false
    end
end

-------------------------------------------------------------------------------
-- Dungeon ready popup
-------------------------------------------------------------------------------
local proposalID, proposalStart

local function ProposalID()
    local get = G("GetLFGProposal")
    if not get then return nil end
    local ok, exists, id = pcall(get)
    if not (ok and exists) or issecretvalue(exists) then return nil end
    return Plain(id) or 0
end

local function LFGShow()
    local id = ProposalID()
    if not id then Stop("lfg") return end          -- failed proposal: popup closes soon
    local now = GetTime()
    if id ~= proposalID or not proposalStart then proposalID, proposalStart = id, now end
    HookBigWigs()
    Start("lfg", LFG_DURATION - (now - proposalStart), LFG_DURATION)
    PT.UpdateBigWigs()
end

local function LFGDone()
    proposalID, proposalStart = nil, nil
    Stop("lfg")
end

-------------------------------------------------------------------------------
-- Ready check
-------------------------------------------------------------------------------
local rcExpires, rcTotal

local function RCShow()
    local now, left = GetTime(), nil
    if rcExpires then
        left = rcExpires - now
    else
        local get = G("GetReadyCheckTimeLeft")
        if get then
            local ok, l = pcall(get)
            left = ok and Plain(l) or nil
            if left and left > 0 then rcExpires, rcTotal = now + left, left end
        end
    end
    Start("readycheck", left, rcTotal)
end

local function OnReadyCheck(_, _, _, timeLeft)
    local left = Plain(timeLeft)
    if left and left > 0 then
        rcExpires, rcTotal = GetTime() + left, left
    else
        rcExpires, rcTotal = nil, nil
    end
    local lf = G("ReadyCheckListenerFrame")
    if Usable(lf) and lf:IsShown() then RCShow() end
end

local function OnReadyCheckFinished()
    rcExpires, rcTotal = nil, nil
    Stop("readycheck")
end

-------------------------------------------------------------------------------
-- Registration / live updates from the owning skins
-------------------------------------------------------------------------------
-- def = { skin = <skin>, parent = fn -> frame, anchor = fn -> frame (optional) }
function PT.Register(key, def)
    timers[key] = { key = key, skin = def.skin, parent = def.parent, anchor = def.anchor, acc = 0 }
end

-- skin applied / setting changed: restyle or start / stop a running countdown
function PT.Refresh(key)
    local st = timers[key]
    if not st then return end
    if key == "lfg" then
        local popup = G("LFGDungeonReadyPopup")
        if Usable(popup) and popup:IsShown() and proposalStart then
            LFGShow()
        else
            Stop(key)
            PT.UpdateBigWigs()
        end
    elseif key == "readycheck" then
        local lf = G("ReadyCheckListenerFrame")
        if Usable(lf) and lf:IsShown() and rcExpires then RCShow() else Stop(key) end
    end
end

-- skin off / restored
function PT.Off(key)
    Stop(key)
    if key == "lfg" then PT.UpdateBigWigs() end
end

-- the visible countdown bar of a popup (nil: none shown) - read by other
-- modules that place things below the popup (World Marks: Set Marks button)
function PT.ShownFrame(key)
    local st = timers[key]
    local f = st and st.frame
    if f and f:IsVisible() then return f end
    return nil
end

local hooked = {}
local function HookFrame(name, fn)
    local f = G(name)
    if hooked[name] or not Usable(f) then return end
    hooked[name] = true
    f:HookScript("OnShow", fn)
end

local function Init()
    HookFrame("LFGDungeonReadyPopup", function() LFGShow() end)
    HookFrame("ReadyCheckListenerFrame", function() RCShow() end)
    GUI:RegisterEvent("LFG_PROPOSAL_SHOW", owner, LFGShow)
    GUI:RegisterEvent("LFG_PROPOSAL_DONE", owner, LFGDone)
    GUI:RegisterEvent("LFG_PROPOSAL_FAILED", owner, LFGDone)
    GUI:RegisterEvent("LFG_PROPOSAL_SUCCEEDED", owner, LFGDone)
    GUI:RegisterEvent("READY_CHECK", owner, OnReadyCheck)
    GUI:RegisterEvent("READY_CHECK_FINISHED", owner, OnReadyCheckFinished)
    HookBigWigs()
end

GUI:RegisterEvent("PLAYER_LOGIN", PT, function()
    GUI:UnregisterEvent("PLAYER_LOGIN", PT)
    Init()
end)
