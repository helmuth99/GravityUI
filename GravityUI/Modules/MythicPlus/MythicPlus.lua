-------------------------------------------------------------------------------
-- GravityUI - Mythic+
-- Features of this live-toggle module:
--   * Timer        (Timer.lua)      keystone clock, chest thresholds, deaths,
--                                   bosses with splits, enemy forces + pull
--   * Kick Tracker (Kick*.lua)      party interrupt cooldowns as bars and as
--                                   icons on the kicked enemy's nameplate
--   * Targeted Spells (TargetedSpells.lua) running enemy casts as bars
--                                   (spell, target, time left, marker)
--   * Teleports    (Dungeons.lua, Teleports.lua, Keys.lua, Reminder.lua)
--                                   clickable dungeon icons in the Mythic+ tab,
--                                   group key list + !keys responder, Group
--                                   Finder teleport reminder
-- This file: module, defaults, shared helpers (secret values, content
-- buckets, time formatting), Blizzard objective tracker fading, preview state.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local issecretvalue = issecretvalue or function() return false end

local function Text(size) return { size = size, font = "", outline = "global" } end

local MP = GUI:NewModule("MythicPlus", {
    retailOnly = true,   -- no Mythic+ on WoW Forever
    label = "Mythic+",
    desc  = "Mythic+ timer, kick tracker, dungeon teleports and group keys.",
    key   = "mythicplus",
    order = 45,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        hideTracker = true,               -- fade Blizzard's objective tracker while a key runs
        timer = {
            enabled    = true,
            align      = "RIGHT",          -- LEFT | RIGHT
            scale      = 1,
            width      = 260,
            barWidth   = 210,
            rowGap     = 6,
            bgAlpha    = 0,
            accentStrip = false,
            border = { enabled = false, size = 1, color = { 0, 0, 0, 1 }, forces = true },
            title = {
                show = true, dungeon = true, levelOnClock = false, levelSpacing = 8,
                useAccent = true, color = { 1, 1, 1 }, text = Text(16),
            },
            affixes = { show = true, color = { 1, 1, 1 }, text = Text(12) },
            titlePos = "ABOVE",            -- ABOVE | BELOW (the clock)
            gaps = { aboveDeaths = 11, belowClock = 6, belowBar = 6 },
            deaths = { show = true, color = { 0.93, 0.33, 0.33 }, tooltip = true, text = Text(12) },
            clock = {
                format = "elapsed_limit",  -- see Timer.lua FORMATS
                color = { 1, 1, 1 }, expiredColor = { 0.9, 0.2, 0.2 },
                text = Text(20), detailSize = 12,
            },
            bar = {
                show = true, height = 8, texture = "", bgTexture = "",
                inside = false, insideHeight = 22, insideAlpha = 0.85, insideLeft = false, insideSize = 12,
                style = "TICKS",           -- TICKS | SEGMENTS
                tickAlpha = 1, tickColor = { 1, 1, 1 }, tickCustom = false, segmentGap = 2,
                customColor = false, color = { 0.4, 1, 0.4 },
                gradient = { enabled = false, dir = "HORIZONTAL", color = { 0.2, 0.2, 0.8 } },
            },
            thresholds = {
                text = Text(12),
                plus3 = { show = true, white = false, size = 12, x = 0, y = 0, color = { 0.4, 1, 0.4 } },
                plus2 = { show = true, white = false, size = 12, x = 0, y = 0, color = { 0.3, 0.8, 1 } },
                plus1 = { show = false, white = false, size = 12, x = 0, y = 0, color = { 0.69, 0.35, 0.8 } },
            },
            forces = {
                show = true, height = 8, format = "PERCENT", label = true,
                textX = 0, textY = 0, pctPos = "LABEL", pos = "BOTTOM",
                texture = "", bgTexture = "",
                useAccent = true, color = { 0.35, 0.55, 0.8 },
                gradient = { enabled = false, dir = "HORIZONTAL", color = { 0.2, 0.2, 0.8 }, toAccent = false },
                text = Text(12),
                pull = { show = false, alpha = 0.35, useBarColor = true, color = { 1, 0.55, 0.1 } },
            },
            objectives = {
                show = true, times = true, timePos = "RIGHT", gap = 4, x = 0, y = 0,
                compare = "NONE", alwaysSplits = false, strict = false, fastest = false, deltaOnly = false,
                color = { 0.9, 0.9, 0.9 }, doneColor = { 0.3, 0.8, 0.3 },
                fasterColor = { 0.4, 1, 0.4 }, slowerColor = { 1, 0.45, 0.45 },
                text = Text(12),
            },
        },
        kick = {
            enabled = false,
            where = { mythic = true, arena = true },
            focusMarker = 0,
            announceText = "",
            bars = {
                show = true, width = 200, height = 22, spacing = 2, growUp = false,
                texture = "", bgMode = "class", bgColor = { 0, 0, 0, 0.45 }, borderSize = 0,
                barMode = "class", barColor = { 0.0, 0.64, 1.0, 1 },   -- class | accent | custom
                borderColor = { 0, 0, 0, 1 },
                nameColorMode = "white", nameColor = { 1, 1, 1 },      -- white | class | custom
                timerColorMode = "white", timerColor = { 1, 1, 1 },
                showIcon = true, iconRight = false, showName = true, showTimer = true, showMarker = true,
                includeSelf = true,
                name = Text(11), timer = Text(11),
            },
            plates = {
                show = true, style = "kick", size = 28, anchor = "LEFT",
                x = -4, y = 0, otherX = 0, otherY = 0,
                showTimer = true, timerPos = "CENTER", timerX = 0, timerY = 0, timer = Text(11),
                swipe = true, classBorder = true, desaturate = false, onTop = true,
            },
        },
        casts = {
            enabled = false,               -- targeted spell bars (off by default)
            where = "dungeon",             -- mythic | dungeon | all
            maxBars = 6,
            onlyMe = false, onlyInterruptible = false, fadeAlpha = 0.25,
            width = 240, height = 20, spacing = 2, growUp = false,
            texture = "", bgColor = { 0, 0, 0, 0.5 }, borderSize = 1, borderColor = { 0, 0, 0, 1 },
            interruptColor = { 0.95, 0.65, 0.15 }, lockedColor = { 0.55, 0.55, 0.6 },
            kickTint = false, kickColor = { 0.25, 0.85, 0.35 },
            showIcon = true, showTarget = true, targetClass = true, showTimer = true, showMarker = true,
            name = Text(11), target = Text(11), timer = Text(11),
        },
        teleports = {
            enabled = true,                -- clickable dungeon icons in the Mythic+ tab
            labels = true, label = Text(12),
            highlight = true,
            vault = true,
        },
        keys = {
            enabled = true,                -- group key list
            postRun = true,
            header = true, title = Text(13),
            background = true, bgAlpha = 0.8,
            scale = 1, width = 240, rowHeight = 40, spacing = 4,
            teleport = true, levelColors = true, rating = false,
            dungeon = Text(13), player = Text(12), level = Text(15),
            chat = true,                   -- !key / !keys / !score
            share = true,                  -- send your keystone to the group
            drag = true,                   -- drag to move outside Edit Mode
        },
        reminder = {
            enabled = true, onListing = true, offLink = true, drag = true,
            scale = 1, width = 220, buttonHeight = 52,
            title = Text(11), name = Text(13), button = Text(12),
        },
        groupfinder = {
            enabled = true,                -- Premade Groups: ratings, sorting, applicant tools
            leaderScore = true, leaderKey = true,
            sortGroups = true, sortAscending = false,
            applicantKey = true, sortApplicants = true, hideFinished = true,
            applicantNote = true, wrongRole = true,
            raiderio = true,               -- Raider.IO main rating (when the addon is loaded)
        },
    },
})

GUI:RegisterGlobalDefaults("mythicplus", { best = {}, fastest = {} })
GUI:RegisterCharDefaults("mythicplus", {})

MP.TIMER_MOVER = "MP_Timer"
MP.KICK_MOVER  = "MP_KickBars"
MP.KEYS_MOVER  = "MP_GroupKeys"
MP.REMINDER_MOVER = "MP_TeleportReminder"
MP.CASTS_MOVER = "MP_TargetedSpells"

function MP:DB() return GUI.db.profile.mythicplus end
function MP:TimerDB() return GUI.db.profile.mythicplus.timer end
function MP:KickDB() return GUI.db.profile.mythicplus.kick end
function MP:CastsDB() return GUI.db.profile.mythicplus.casts end

-------------------------------------------------------------------------------
-- Secret-value helpers (Midnight): never compare / do math on a secret
-------------------------------------------------------------------------------
local function Secret(v) return v ~= nil and issecretvalue(v) end
MP.Secret = Secret

-- plain value or nil
function MP.Plain(v)
    if v == nil or issecretvalue(v) then return nil end
    return v
end

-- plain boolean (secret / nil -> fallback, default false)
function MP.Bool(v, fallback)
    if v == nil or issecretvalue(v) then return fallback or false end
    return v and true or false
end

function MP.PlainString(v)
    if v == nil or issecretvalue(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

function MP.PlainNumber(v)
    if v == nil or issecretvalue(v) or type(v) ~= "number" then return nil end
    return v
end

-------------------------------------------------------------------------------
-- Time formatting: "MM:SS", minutes may exceed 59, negative -> "-MM:SS"
-------------------------------------------------------------------------------
function MP.Clock(sec)
    sec = tonumber(sec) or 0
    local neg = sec < 0
    if neg then sec = -sec end
    sec = math.floor(sec + 0.0001)
    local s = ("%02d:%02d"):format(math.floor(sec / 60), sec % 60)
    return neg and ("-" .. s) or s
end

-------------------------------------------------------------------------------
-- Content buckets (where a feature may show)
--   "mythic" = Mythic / Mythic+ dungeons, "arena" = arenas, nil = elsewhere
-------------------------------------------------------------------------------
function MP:KeyActive()
    return C_ChallengeMode and C_ChallengeMode.IsChallengeModeActive and MP.Bool(C_ChallengeMode.IsChallengeModeActive()) or false
end

function MP:Bucket()
    if self:KeyActive() then return "mythic" end
    local inInstance, itype = IsInInstance()
    if not MP.Bool(inInstance) then return nil end
    itype = MP.Plain(itype)
    if itype == "party" then
        local _, _, diff = GetInstanceInfo()
        diff = MP.PlainNumber(diff)
        if diff == 8 or diff == 23 then return "mythic" end
        return "dungeon"
    elseif itype == "arena" then
        return "arena"
    end
    return itype
end

function MP:KickAllowed()
    local where = self:KickDB().where
    local b = self:Bucket()
    if b == "mythic" then return where.mythic and true or false end
    if b == "arena" then return where.arena and true or false end
    -- nothing selected = everywhere
    return not (where.mythic or where.arena)
end

-------------------------------------------------------------------------------
-- Preview: Edit Mode, or the "Preview" switch while the options are open
-------------------------------------------------------------------------------
MP.previewTimer = false
MP.previewKick = false
MP.previewKeys = false
MP.previewReminder = false
MP.previewCasts = false

local PREVIEW_FLAG = { timer = "previewTimer", kick = "previewKick", keys = "previewKeys", reminder = "previewReminder",
                       casts = "previewCasts" }

function MP:PreviewTimer() return self.previewTimer or GUI:IsUnlocked() end
function MP:PreviewKick() return self.previewKick or GUI:IsUnlocked() end
function MP:PreviewCasts() return self.previewCasts or GUI:IsUnlocked() end

function MP:SetPreview(kind, on)
    self:HookOptionsWindow()
    local flag = PREVIEW_FLAG[kind]
    if flag then self[flag] = on and true or false end
    self:Refresh()
    GUI:NotifySettingsChanged()
end

local function AnyPreview()
    return MP.previewTimer or MP.previewKick or MP.previewKeys or MP.previewReminder or MP.previewCasts
end

local function ClearPreviews()
    MP.previewTimer, MP.previewKick, MP.previewKeys, MP.previewReminder, MP.previewCasts = false, false, false, false, false
end

-- the options window closing ends the preview
local optionsHooked = false
function MP:HookOptionsWindow()
    if optionsHooked then return end
    local f = GUI.Options and GUI.Options.frame
    if not f then return end
    optionsHooked = true
    f:HookScript("OnHide", function()
        if AnyPreview() then
            ClearPreviews()
            if MP:IsEnabled() then MP:Refresh() end
        end
    end)
end

-------------------------------------------------------------------------------
-- Blizzard objective tracker: faded out (alpha 0) while a key runs and while
-- the finished key's dungeon is still active. Goes through the shared fade of
-- Quality of Life (reason "mplus"; it combines with the Quest Tracker and
-- autohide reasons and re-asserts the alpha via a SetAlpha post-hook). Only
-- SetAlpha is used: no Hide / Show / reparent. Own fallback without QoL.
-------------------------------------------------------------------------------
local trackerFaded = false

local function SharedFade()
    local Q = GUI:GetModule("QualityOfLife")
    return Q and Q.Fade
end

function MP:ShouldFadeTracker()
    if not (self:IsEnabled() and self:DB().hideTracker and self:TimerDB().enabled) then return false end
    local T = self.Timer
    return T and T:RunVisible() or false
end

function MP:UpdateTracker()
    local f = _G.ObjectiveTrackerFrame
    if type(f) ~= "table" or not f.SetAlpha then return end
    local want = self:ShouldFadeTracker() and true or false
    local Fade = SharedFade()
    if Fade then
        if want ~= trackerFaded then
            trackerFaded = want
            Fade:Set(f, "mplus", want)
        end
    elseif want then
        trackerFaded = true
        if f:GetAlpha() ~= 0 then f:SetAlpha(0) end
    elseif trackerFaded then
        trackerFaded = false
        f:SetAlpha(1)
    end
end

-------------------------------------------------------------------------------
-- Event sets of the parts: only what changed is (un)registered. Refresh runs
-- inside event dispatches too (e.g. PLAYER_REGEN_DISABLED leaves Edit Mode ->
-- UNLOCK_CHANGED); unregistering and registering the same owner again while
-- that event's handler list is iterated breaks the iteration.
-------------------------------------------------------------------------------
local evState = setmetatable({}, { __mode = "k" })

function MP:SetEvents(owner, map)
    local cur = evState[owner] or {}
    evState[owner] = cur
    for e in pairs(cur) do
        if not (map and map[e]) then
            GUI:UnregisterEvent(e, owner)
            cur[e] = nil
        end
    end
    for e, h in pairs(map or {}) do
        if cur[e] ~= h then
            if pcall(GUI.RegisterEvent, GUI, e, owner, h) then cur[e] = h end
        end
    end
end

-- an Edit Mode filter hides this element (only while Edit Mode is open)
function MP:Filtered(key)
    return GUI.IsMoverFiltered and GUI:IsMoverFiltered(key) or false
end

-------------------------------------------------------------------------------
-- Drag to move (popups / lists, outside Edit Mode): dragging moves the Edit
-- Mode holder itself and stores the result as that mover's position
-- (GUI:SetMoverPosition: pixel snap, apply, MOVER_MOVED, settings sync), so
-- Edit Mode and dragging always share one position. Out of combat only (the
-- frames hold secure buttons and follow the holder).
-------------------------------------------------------------------------------
local dragging = setmetatable({}, { __mode = "k" })   -- frame -> holder

-- a frame point in UIParent units
local function PointXY(frame, point)
    local l, b, w, h = frame:GetRect()
    if not l then return nil end
    local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    l, b, w, h = l * s, b * s, w * s, h * s
    local x = (point:find("LEFT") and l) or (point:find("RIGHT") and (l + w)) or (l + w / 2)
    local y = (point:find("TOP") and (b + h)) or (point:find("BOTTOM") and b) or (b + h / 2)
    return x, y
end

-- the holder's current screen position -> its mover position (anchor kept)
function MP:CaptureMover(key)
    local holder = GUI:GetMover(key)
    if not holder then return end
    local pos = GUI:GetMoverPosition(key) or {}
    pos.point = pos.point or "CENTER"
    pos.relPoint = pos.relPoint or pos.point
    local relFrame = UIParent
    local rel = pos.rel or "UIParent"
    if rel:sub(1, 6) == "mover:" then
        relFrame = GUI:GetMover(rel:sub(7)) or UIParent
    elseif rel ~= "UIParent" then
        local g = _G[rel]
        if type(g) == "table" and g.GetRect then relFrame = g end
    end
    if relFrame == UIParent then pos.rel = "UIParent" end
    local hx, hy = PointXY(holder, pos.point)
    local tx, ty = PointXY(relFrame, pos.relPoint)
    if not (hx and tx) then return end
    pos.x, pos.y = hx - tx, hy - ty
    GUI:SetMoverPosition(key, pos)
end

local function StopDrag(frame, key)
    local holder = dragging[frame]
    if not holder then return end
    dragging[frame] = nil
    holder:StopMovingOrSizing()
    holder:SetUserPlaced(false)
    MP:CaptureMover(key)
end

local function CombatHint(frame)
    GameTooltip:SetOwner(frame, "ANCHOR_TOP")
    GameTooltip:AddLine("Can't be moved in combat", 1, 0.3, 0.3)
    GameTooltip:Show()
    C_Timer.After(1.5, function() if GameTooltip:IsOwned(frame) then GameTooltip:Hide() end end)
end

-- allowed(): the element's "Drag to move" setting
function MP:MakeDraggable(frame, key, allowed)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(f)
        if GUI:IsUnlocked() or not allowed() then return end    -- Edit Mode: the mover does it
        if InCombatLockdown() then CombatHint(f) return end
        local holder = GUI:GetMover(key)
        if not holder then return end
        dragging[f] = holder
        holder:SetMovable(true)
        holder:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(f) StopDrag(f, key) end)
    frame:HookScript("OnHide", function(f) StopDrag(f, key) end)
end

-------------------------------------------------------------------------------
-- Class colors / names
-------------------------------------------------------------------------------
function MP.ClassColor(class)
    if not class or Secret(class) then return 0.6, 0.6, 0.6 end
    return U.ClassColor(class)
end

function MP.ClassName(class)
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
local parts = { "Timer", "KE", "KB", "KP", "TS", "Teleporter", "Keys", "Reminder", "GroupFinder" }

local function Each(method, ...)
    for _, k in ipairs(parts) do
        local p = MP[k]
        if p and p[method] then
            local ok, err = pcall(p[method], p, ...)
            if not ok then geterrorhandler()(err) end
        end
    end
end

-- every settings change (options / Edit Mode panel) lands here
function MP:Refresh()
    if not GUI.db then return end
    if not self:IsEnabled() then return end
    Each("Refresh")
    self:UpdateTracker()
end

function MP:OnEnable()
    self:HookOptionsWindow()
    Each("Enable")
    self:Refresh()
end

function MP:OnDisable()
    Each("Disable")
    ClearPreviews()
    self:UpdateTracker()
end

function MP:OnProfileChanged()
    self:Refresh()
end

GUI:On("UNLOCK_CHANGED", MP, function()
    -- previews switched on in an Edit Mode tab end with Edit Mode (unless the options stay open)
    if not GUI:IsUnlocked() and AnyPreview() then
        local of = GUI.Options and GUI.Options.frame
        if not (of and of:IsShown()) then ClearPreviews() end
    end
    if MP:IsEnabled() then MP:Refresh() end
end)

GUI:On("EDITMODE_FILTER_CHANGED", MP, function()
    if MP:IsEnabled() then MP:Refresh() end
end)

GUI:On("THEME_CHANGED", MP, function()
    if MP:IsEnabled() then MP:Refresh() end
end)

GUI:On("COLORS_CHANGED", MP, function()
    if MP:IsEnabled() then MP:Refresh() end
end)

GUI:On("PROFILE_SECTION_RESET", MP, function(_, _, key)
    if key == "mythicplus" and MP:IsEnabled() then MP:Refresh() end
end)

GUI:On("GUI_READY", MP, function() MP:HookOptionsWindow() end)
