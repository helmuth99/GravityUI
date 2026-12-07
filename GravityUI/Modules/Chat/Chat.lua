-------------------------------------------------------------------------------
-- GravityUI - Chat
-- Restyles Blizzard's chat windows (flat box, flat tabs with an accent line,
-- styled input box) and adds message extras (timestamps, clickable links,
-- short channel names, copy window, whisper sound, ...).
--
--   Chat.lua      module, defaults, shared helpers, frame discovery, the
--                 one poll loop, alpha control (Edit Mode filter, idle fade),
--                 lifecycle
--   Frames.lua    chat box background, chat font, Blizzard art / buttons,
--                 message fade, copy + scroll buttons, quick button bar
--   Tabs.lua      tab skin (drawn on own frames over Blizzard's tabs)
--   EditBox.lua   input box skin, position, font, arrow key history
--   Messages.lua  timestamps, links, channel names, name colors, tooltips,
--                 whisper sound, copy window, chat history (chat bubbles
--                 live in UI Styling)
--   Position.lua  GravityUI Edit Mode mover + size of the main chat window
--   Options.lua   options page + Edit Mode panel tabs
--
-- Taint rules (12.x: chat lines and senders are secret values during chat
-- lockdown, encounters, Mythic+ and PvP; whisper / reply / slash command
-- handling is secure Blizzard code):
--   * nothing is written onto Blizzard frames, tabs or tables (weak side
--     tables only), no Blizzard function or global is replaced
--   * no hook on FCF_* functions and no hook on the input box's show /
--     focus / text scripts (EventRegistry callbacks instead); Blizzard's
--     tabs keep every click, drag and menu: the skin is drawn on own frames
--     and Blizzard's docked tab strip is only made transparent
--   * changes go through widget methods (alpha, mouse, anchors, fonts), CVars
--     and C APIs; state is read by one throttled poll loop instead of hooks
--     (only HookScript on the tabs / windows for hover, click and wheel: they
--     just set flags the poll loop reads)
--   * every message transform checks issecretvalue first and leaves secret
--     text untouched (Blizzard skips filters for secret lines on its own)
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local function Text(size, outline)
    return { font = "", outline = outline or "global", size = size }
end

local CH = GUI:NewModule("Chat", {
    label = "Chat",
    desc  = "Restyles Blizzard's chat windows and adds chat extras.",
    key   = "chat",
    order = 53,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        -- chat box
        background = {
            show = true, color = { 0, 0, 0, 0.25 },
            border = 1, borderMode = "match", borderColor = { 0, 0, 0, 1 },   -- match | accent | custom
            behindTabs = false,                                               -- box reaches up behind the tabs
        },
        text = { font = "", outline = "global", size = 0, shadow = false },  -- size 0 = Blizzard's per window
        unclamp = true,                                                        -- windows may leave the screen

        -- tabs
        tabs = {
            style = "modern",                    -- modern | button | blizzard
            activeColor = "accent", custom = { 1, 0.82, 0 },                   -- accent | class | custom
            activeAlpha = 0.9, inactiveAlpha = 0.7,
            noBox = false, noBackground = false,
            bg = { 0.08, 0.08, 0.10 },
            line = { show = true, size = 2, position = "top" },
            activeText = "auto",                 -- auto | white | color
            inactiveText = { 0.75, 0.75, 0.75 },
            font = Text(12),
            gap = 0,
            autoHide = false,
            noFlash = false,                     -- no unread marker on tabs with new messages
        },

        -- input box
        editBox = {
            skin = true, color = { 0, 0, 0, 0.6 },
            border = 1, borderMode = "match", borderColor = { 0, 0, 0, 1 },
            top = false, width = 0, height = 24, x = 0, y = -5,
            font = Text(0),                      -- size 0 = chat font size
            arrows = true,                       -- Up / Down browse sent lines without Alt
        },

        -- messages
        timestamps = { enabled = true, format = "%H:%M", style = "pipe", color = { 0.761, 0.773, 0.737 } },
        urls = { enabled = true, color = { 0, 0.75, 1 } },
        channels = { short = false, letters = false },
        names = { classColor = "blizzard", inMessages = false },   -- blizzard | all | none
        fade = { enabled = false, delay = 15 },
        jump = { enabled = false, delay = 10 },
        linkTooltips = false,

        -- buttons
        buttons = { hide = true, copy = "hover", scroll = true },  -- copy: always | hover | disabled
        bar = {
            enabled = false, side = "right", mouseover = false, counts = true,
            copy = false, friends = true, guild = true, channels = false, settings = false,
        },

        -- extras
        idle = { enabled = false, delay = 15, strength = 40 },
        whisper = { sound = "None", replace = true },
        history = { enabled = false, lines = 100 },

        -- position (main window)
        move = false, width = 0, height = 0,
    },
})

-- account-wide backups of Blizzard settings changed by the module
GUI:RegisterGlobalDefaults("chat", { cvars = {} })
-- per character: lines kept for the next session
GUI:RegisterCharDefaults("chat", { history = {} })

CH.MOVER = "Chat"
CH.LINK = "GravityUIChat"

local function DB()
    return GUI.db.profile.chat
end
CH.DB = DB

-------------------------------------------------------------------------------
-- Shared helpers
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue or function() return false end
CH.issecretvalue = issecretvalue

function CH.Secret(v) return v ~= nil and issecretvalue(v) end

-- plain (non-secret) number or nil
function CH.Num(v)
    if v == nil or issecretvalue(v) or type(v) ~= "number" then return nil end
    return v
end

-- plain (non-secret) string or nil
function CH.Str(v)
    if v == nil or issecretvalue(v) or type(v) ~= "string" then return nil end
    return v
end

function CH.Color(c, fallback)
    c = type(c) == "table" and c or fallback or { 1, 1, 1 }
    return c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1
end

-- accent | class | custom
function CH.ModeColor(mode, custom)
    if mode == "class" then
        local _, class = UnitClass("player")
        return U.ClassColor(class)
    elseif mode == "custom" and type(custom) == "table" then
        return custom[1] or 1, custom[2] or 1, custom[3] or 1
    end
    return GUI.Theme:Accent()
end

-- font of a text config ({ font, outline, size }) -> path, size, flags
function CH.Font(cfg, size)
    local T = GUI.Theme
    cfg = cfg or {}
    return T:Font(size or cfg.size, T:OutlineFlag(cfg.outline, nil), cfg.font)
end

-- in chat messaging lockdown (encounters, Mythic+, PvP): message work rests
function CH.Lockdown()
    local ci = C_ChatInfo
    if ci and ci.InChatMessagingLockdown then
        local ok, res = pcall(ci.InChatMessagingLockdown)
        return ok and res == true
    end
    return false
end

-- plain widget methods (Edit Mode overrides SetPoint / ClearAllPoints of
-- ChatFrame1 in Lua; calling the overrides from addon code taints them)
local base
function CH.Base()
    if not base then
        local meta = getmetatable(CreateFrame("Frame"))
        local idx = meta and meta.__index
        if type(idx) == "table" then
            base = { SetPoint = idx.SetPoint, ClearAllPoints = idx.ClearAllPoints }
        else
            base = {
                SetPoint = function(f, ...) return f:SetPoint(...) end,
                ClearAllPoints = function(f) return f:ClearAllPoints() end,
            }
        end
    end
    return base
end

-- weak per-object state for Blizzard objects (never stored on the object)
CH.state = U.WeakTable()
function CH.State(obj)
    local s = CH.state[obj]
    if not s then
        s = {}
        CH.state[obj] = s
    end
    return s
end

-------------------------------------------------------------------------------
-- Chat frame discovery
-------------------------------------------------------------------------------
local function Valid(f)
    return type(f) == "table" and type(f.GetObjectType) == "function" and type(f.GetName) == "function"
end

-- The window list is cached (the poll loop used to rebuild it with
-- "ChatFrame"..i lookups several times per tick). It is rebuilt on every
-- skin pass (Apply), on the 1 s scan and whenever Blizzard's CHAT_FRAMES
-- list changes length (new temporary whisper window: checked every fast
-- tick, a plain Lua length read).
local seenScratch = {}
local frameList = {}
local frameListBuilt = false
local frameCount = -1        -- #CHAT_FRAMES at the last rebuild

local function AddFrame(f)
    if Valid(f) and not seenScratch[f] then
        seenScratch[f] = true
        frameList[#frameList + 1] = f
    end
end

function CH.RebuildFrames()
    wipe(seenScratch)
    wipe(frameList)
    local list = rawget(_G, "CHAT_FRAMES")
    if type(list) == "table" then
        frameCount = #list
        for _, entry in ipairs(list) do
            AddFrame(type(entry) == "string" and _G[entry] or entry)
        end
    else
        frameCount = -1
    end
    for i = 1, (NUM_CHAT_WINDOWS or 10) do AddFrame(_G["ChatFrame" .. i]) end
    frameListBuilt = true
end

-- true when Blizzard's window list changed since the last rebuild
function CH.FramesChanged()
    local list = rawget(_G, "CHAT_FRAMES")
    return (type(list) == "table" and #list or -1) ~= frameCount
end

-- every chat window Blizzard created (docked, floating, temporary whispers)
function CH.EachFrame(fn)
    if not frameListBuilt then CH.RebuildFrames() end
    for i = 1, #frameList do
        local f = frameList[i]
        if f then fn(f) end
    end
end

function CH.Main()
    local f = rawget(_G, "ChatFrame1")
    if Valid(f) then return f end
    return nil
end

function CH.Dock()
    local d = rawget(_G, "GENERAL_CHAT_DOCK") or rawget(_G, "GeneralDockManager")
    if type(d) == "table" and d.GetObjectType then return d end
    return nil
end

-- tab per window cached (the name never changes; no string concat per tick)
local tabCache = U.WeakTable()
function CH.TabOf(cf)
    local tab = tabCache[cf]
    if tab then return tab end
    local name = cf:GetName()
    tab = name and _G[name .. "Tab"] or nil
    if tab then tabCache[cf] = tab end
    return tab
end

function CH.IsDocked(cf)
    return cf.isDocked and true or false
end

-- the window shown in the dock (or the window itself when floating)
function CH.IsSelected(cf)
    if not CH.IsDocked(cf) then return true end
    local dock = CH.Dock()
    if dock and FCFDock_GetSelectedWindow then
        local ok, sel = pcall(FCFDock_GetSelectedWindow, dock)
        if ok then return sel == cf end
    end
    return cf == SELECTED_CHAT_FRAME
end

-- chat window font size Blizzard stores (C API)
function CH.WindowFontSize(cf)
    local id = cf and cf.GetID and cf:GetID()
    id = CH.Num(id)
    if id and id >= 1 and GetChatWindowInfo then
        local ok, _, size = pcall(GetChatWindowInfo, id)
        size = ok and CH.Num(size)
        if size and size > 0 then return size end
    end
    if cf ~= CH.Main() and CH.Main() then return CH.WindowFontSize(CH.Main()) end
    return 14
end

-- mouse over any part of the chat (windows, tabs, dock, own bar)?
-- Cached until the cursor moves (checked once per fast tick), a slow tick
-- passes (windows may have moved / hidden under a still cursor) or a tab
-- hover hook fires: a resting cursor costs one GetCursorPosition per tick.
local overCache
local overFound          -- EachFrame callback result (no closure per poll tick)
local function OverFrame(cf)
    if overFound or not cf:IsVisible() then return end
    if cf:IsMouseOver(30, -10, -10, 10) then overFound = true return end
    local tab = CH.TabOf(cf)
    if tab and tab:IsVisible() and tab:IsMouseOver() then overFound = true end
end

function CH:MouseOverChat()
    if overCache ~= nil then return overCache end
    overCache = self:ComputeMouseOver()
    return overCache
end

function CH.InvalidateHover()
    overCache = nil
end

function CH:ComputeMouseOver()
    local dock = self.Dock()
    if dock and dock:IsVisible() and dock:IsMouseOver() then return true end
    overFound = false
    self.EachFrame(OverFrame)
    local over = overFound
    if not over and self.BarMouseOver and self:BarMouseOver() then over = true end
    return over
end

-------------------------------------------------------------------------------
-- Poll loop: one throttled OnUpdate reads the state that would otherwise
-- need hooks on Blizzard code (tab selection / unread, scroll offsets,
-- Blizzard fades re-showing hidden buttons, new windows). Three lanes:
--   fast (20 Hz)  cheap work only: fades / pulses that must animate
--                 smoothly, cached hover state, the dock layout watchdog;
--                 hover-dependent widget reads only while "hot" (the cursor
--                 moved, chat activity or a wake-up in the last few seconds:
--                 a resting cursor cannot change any hover state)
--   slow (5 Hz)   state reads (tab text / selection / unread, scroll
--                 offsets, input box focus)
--   scan (1 Hz)   new windows, Blizzard art shown again
-------------------------------------------------------------------------------
local FAST = 0.05
local POLL = 0.2
local SCAN = 1
local HOT = 5            -- seconds the fast lane stays hot after activity
local poller
local fastFns = {}       -- name -> fn(self, elapsed)
local pollFns = {}       -- name -> fn(self, elapsed)
local scanFns = {}

function CH:OnFast(name, fn) fastFns[name] = fn end
function CH:OnPoll(name, fn) pollFns[name] = fn end
function CH:OnScan(name, fn) scanFns[name] = fn end

local hotUntil = 0
-- keep the hover-dependent fast work running for a while (cursor moved,
-- chat activity, mouse wheel, tab hover)
function CH:Hot()
    hotUntil = GetTime() + HOT
end

function CH:IsHot()
    return GetTime() < hotUntil
end

local function RunLane(fns, dt)
    for _, fn in pairs(fns) do
        local ok, err = pcall(fn, CH, dt)
        if not ok then geterrorhandler()(err) end
    end
end

local acc, pollAcc, scanAcc = 0, 0, 0
local curX, curY
local function OnUpdate(_, elapsed)
    acc = acc + elapsed
    if acc < FAST then return end
    local dt = acc
    acc = 0
    pollAcc = pollAcc + dt
    scanAcc = scanAcc + dt
    -- cursor moved: hover state may have changed
    local x, y = GetCursorPosition()
    if x ~= curX or y ~= curY then
        curX, curY = x, y
        overCache = nil
        CH:Hot()
    end
    -- a new (temporary) window: list + skin right away
    if CH.FramesChanged() then
        CH.RebuildFrames()
        CH:Queue()
    end
    if scanAcc >= SCAN then
        scanAcc = 0
        CH.RebuildFrames()
        RunLane(scanFns, dt)
    end
    if pollAcc >= POLL then
        local pdt = pollAcc
        pollAcc = 0
        overCache = nil          -- windows may have moved under a still cursor
        RunLane(pollFns, pdt)
    end
    RunLane(fastFns, dt)
end

local function StartPoll()
    if not poller then poller = CreateFrame("Frame") end
    poller:SetScript("OnUpdate", OnUpdate)
end

local function StopPoll()
    if poller then poller:SetScript("OnUpdate", nil) end
end

-------------------------------------------------------------------------------
-- Alpha control: Edit Mode filter (hides the chat while its group is
-- filtered out) and idle fade. Applied to the chat windows themselves (no
-- Blizzard code sets their alpha) and to the own tab / bar frames.
-------------------------------------------------------------------------------
local lastActivity = 0
local idleAlpha = 1
local applied = {}       -- frame -> last alpha we set (weak)
setmetatable(applied, { __mode = "k" })

function CH:Wake()
    lastActivity = GetTime()
    -- activity (messages, typing) can start Blizzard's own fades
    hotUntil = lastActivity + HOT
end

local function TargetAlpha(self)
    if GUI:IsMoverFiltered(self.MOVER) then return 0 end
    return idleAlpha
end

function CH:ChatAlpha()
    if not self:IsEnabled() then return 1 end
    return TargetAlpha(self)
end

local function SetFrameAlpha(f, a)
    if applied[f] ~= a then
        applied[f] = a
        f:SetAlpha(a)
    end
end

local alphaNow           -- EachFrame callback argument (no closure per call)
local lastAlpha          -- alpha of the last ApplyAlpha pass
local function AlphaFrame(cf)
    local a = alphaNow
    if a < 1 or applied[cf] then
        SetFrameAlpha(cf, a)
        if a >= 1 then applied[cf] = nil end
    end
end

function CH:ApplyAlpha()
    local a = self:ChatAlpha()
    alphaNow, lastAlpha = a, a
    self.EachFrame(AlphaFrame)
    if self.SetTabsAlpha then self:SetTabsAlpha(a) end
    if self.SetBarAlpha then self:SetBarAlpha(a) end
end

local editing = false
local function CheckFocus(cf)
    if editing then return end
    local eb = cf.editBox
    if eb and eb.HasFocus and eb:HasFocus() then editing = true end
end

-- slow lane: input box focus (typing keeps the chat awake; the focus
-- callbacks wake it right away, this only keeps it awake) and the Edit
-- Mode filter part of the alpha
local function IdleSlow(self)
    editing = false
    if DB().idle.enabled then self.EachFrame(CheckFocus) end
    if self:ChatAlpha() ~= lastAlpha then self:ApplyAlpha() end
end

-- fast lane: idle target + fade animation (cheap: hover is cached)
local function IdlePoll(self, dt)
    local d = DB().idle
    local target = 1
    if d.enabled then
        if editing or self:MouseOverChat() then
            self:Wake()
        elseif GetTime() - lastActivity > (d.delay or 15) then
            target = 1 - math.min(100, math.max(0, d.strength or 40)) / 100
        end
    end
    if idleAlpha ~= target then
        -- in 0.35 s, out 1 s
        local speed = target > idleAlpha and (dt / 0.35) or (dt / 1)
        if target > idleAlpha then
            idleAlpha = math.min(target, idleAlpha + speed)
        else
            idleAlpha = math.max(target, idleAlpha - speed)
        end
        -- only when the alpha changed; new windows get it from the skin
        -- pass (Apply), Edit Mode filter changes from IdleSlow / events
        if self:ChatAlpha() ~= lastAlpha then self:ApplyAlpha() end
    end
end

-------------------------------------------------------------------------------
-- Deferred work: events only queue; the restyle runs one frame later,
-- outside Blizzard's own chat window pass
-------------------------------------------------------------------------------
local pending = false
local ready = false       -- first pass done (after Blizzard's login dock pass)
local function Flush()
    pending = false
    if not ready or not CH:IsEnabled() or not GUI.db or CH:Blocked() then return end
    CH:Apply()
end

function CH:Queue()
    if pending then return end
    pending = true
    C_Timer.After(0, Flush)
end

-- everything visual, for every window
function CH:Apply()
    if not self.Main() then return end
    self.RebuildFrames()
    overCache = nil
    if self.SkinFrames then self:SkinFrames() end
    if self.SkinTabs then self:SkinTabs() end
    if self.SkinEditBoxes then self:SkinEditBoxes() end
    if self.UpdateBar then self:UpdateBar() end
    self:ApplyAlpha()
end

-------------------------------------------------------------------------------
-- GravityUI v1 side by side: while v1 is loaded with its own chat skin
-- active, v2 leaves the chat alone (both would restyle the same frames)
-------------------------------------------------------------------------------
local blockedAt, blockedVal = -100, false
function CH:Blocked()
    local now = GetTime()
    if now - blockedAt > 5 then
        blockedAt = now
        blockedVal = GUI.IsV1FeatureActive and GUI:IsV1FeatureActive("uiimprovements.chat.enabled", true) or false
    end
    return blockedVal
end

CH.V1_NOTE = "GravityUI v1 skins the chat as well - this version's chat stays off until v1 or its chat is disabled "
    .. "(v1: UI Styling > Chat > Enable GUI Chatbox, then /reload)."

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
-- every settings change (options window / Edit Mode panel) lands here
function CH:Refresh()
    if not GUI.db or not self:IsEnabled() or not ready or self:Blocked() then return end
    self:Apply()
    if self.ApplyMessages then self:ApplyMessages() end
    if self.SetupMover then self:SetupMover() end
end

local function OnChatWindows() CH:Queue() end

function CH:OnEnable()
    if self:Blocked() then
        GUI:NotifyV1Conflict("chat", self.V1_NOTE)
        return
    end
    self:Wake()
    idleAlpha = 1
    self:OnFast("idle", IdlePoll)
    self:OnPoll("idle", IdleSlow)
    StartPoll()
    self:RegisterEvent("UPDATE_CHAT_WINDOWS", OnChatWindows)
    self:RegisterEvent("UPDATE_FLOATING_CHAT_WINDOWS", OnChatWindows)
    self:RegisterEvent("UI_SCALE_CHANGED", OnChatWindows)
    self:RegisterEvent("DISPLAY_SIZE_CHANGED", OnChatWindows)
    self:RegisterEvent("PLAYER_ENTERING_WORLD", function(_, _, isLogin, isReload)
        CH:Queue()
        if CH.OnEnterWorld then CH:OnEnterWorld(isLogin, isReload) end
    end)
    if self.EnableMessages then self:EnableMessages() end
    if self.EnableBarCounts then self:EnableBarCounts() end
    -- first pass out of the login dock pass (anchors planted while Blizzard
    -- builds the dock would end up in its chains)
    C_Timer.After(1, function()
        ready = true
        CH:Refresh()
    end)
end

function CH:OnDisable()
    -- events are already unregistered by the module system
    StopPoll()
    idleAlpha = 1
    self:ApplyAlpha()
    if self.DisableMessages then self:DisableMessages() end
    if self.RestoreFrames then self:RestoreFrames() end
    if self.RestoreTabs then self:RestoreTabs() end
    if self.RestoreEditBoxes then self:RestoreEditBoxes() end
    if self.UpdateBar then self:UpdateBar() end
    if self.DisablePosition then self:DisablePosition() end
end

function CH:OnProfileChanged()
    self:Refresh()
end

GUI:On("THEME_CHANGED", CH, function()
    if CH:IsEnabled() then CH:Refresh() end
end)

GUI:On("COLORS_CHANGED", CH, function()
    if CH:IsEnabled() then CH:Refresh() end
end)

GUI:On("PIXEL_SCALE_CHANGED", CH, function()
    if CH:IsEnabled() then CH:Queue() end
end)

GUI:On("EDITMODE_FILTER_CHANGED", CH, function()
    if CH:IsEnabled() then CH:ApplyAlpha() end
end)

GUI:On("UNLOCK_CHANGED", CH, function()
    if CH:IsEnabled() then CH:ApplyAlpha() end
end)

GUI:On("PROFILE_SECTION_RESET", CH, function(_, _, key)
    if key == "chat" and CH:IsEnabled() then CH:OnProfileChanged() end
end)
