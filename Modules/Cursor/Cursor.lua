-------------------------------------------------------------------------------
-- GravityUI v2 - Cursor & Crosshair (core)
-- Cursor ring (reticle, GCD swipe, cast progress, taunt / dispel cooldown
-- texts), a cursor trail and a screen-center crosshair with range check.
-- Everything applies live (no reload). Files:
--   Cursor.lua     settings, shared state, colors, cursor tracking driver
--   Ring.lua       everything that sits on the cursor
--   Trail.lua      the trail behind the cursor
--   Crosshair.lua  crosshair, range engine, target distance text
--   Options.lua    Cursor | Trail | Crosshair tabs
--
-- Part registry (same idea as the Quality of Life features):
--   local P = C:Part("ring", { Apply = function(p, active) end, State = function(p) end })
--   C:Apply("ring")   re-apply one part after its settings changed (nil = all)
--   C:State()         combat / instance / mount / mouselook changed
-- Apply(p, active) receives active = module enabled and must create nothing
-- while its feature is off. State(p) only re-evaluates visibility.
--
-- Taint / 12.x rules for every file of this module:
--   * own frames only; nothing is written onto Blizzard frames, the only
--     Blizzard contact are post-hooks (hooksecurefunc) on the world mouse
--     handlers for the mouselook state, installed once and only when needed
--   * cooldown / cast progress is drawn from duration objects (no numbers
--     read in combat); range answers are used only while they are plain
--     booleans - a secret answer keeps the last known state
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local C = GUI:NewModule("Cursor", {
    label = "Cursor & Crosshair",
    desc  = "Cursor ring with GCD and cast progress, a cursor trail and a screen-center crosshair with range check.",
    key   = "cursor",
    order = 61,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        -- shared by everything on the cursor (ring, reticle, GCD, cast, texts)
        show = "always",            -- "always" | "combat" | "instance" | "instanceCombat"
        mouselook = "show",         -- "show" | "hide" | "only" (while turning the camera)
        hideMounted = false,
        alphaCombat = 1,
        alphaIdle = 1,              -- out of combat
        offsetX = 0,
        offsetY = 0,

        ring = {
            enabled = true,
            style = "standard",     -- thin | standard | thick | solid | glow
            size = 20,
            colorMode = "accent",   -- accent | class | custom
            color = { 0, 0.75, 1 },
            reticle = "dot",        -- none | dot | plus | chevron | diamond
            reticleSize = 10,
        },
        gcd = {
            enabled = false,
            colorMode = "ring",     -- ring | accent | class | custom
            color = { 1, 1, 1 },
            alpha = 1,
            reverse = false,
            fadeRing = 0.35,        -- ring dims by this much while the GCD runs
        },
        cast = {
            enabled = false,
            channels = true,
            style = "standard",
            size = 34,
            colorMode = "class",
            color = { 0.25, 0.65, 1 },
            alpha = 0.9,
            track = 0.15,           -- faint full ring behind the progress
            reverse = false,
        },
        taunt = {
            enabled = false,
            size = 18, x = 12, y = 12,
            colorMode = "accent",
            color = { 1, 0.4, 0.4 },
        },
        dispel = {
            enabled = false,
            size = 18, x = -12, y = 12,
            colorMode = "accent",
            color = { 0.4, 0.9, 1 },
        },

        trail = {
            enabled = false,
            show = "always",        -- "always" | "combat"
            hideMouselook = true,
            style = "glow",         -- dots | glow | line | sparkle
            segments = 20,
            length = 140,           -- path length in UI units
            duration = 0.35,        -- seconds until a point has faded out
            sizeStart = 14,
            sizeEnd = 4,
            alphaStart = 0.9,
            alphaEnd = 0,
            colorMode = "accent",   -- accent | class | custom | gradient | rainbow
            color = { 1, 1, 1 },
            color2 = { 0.55, 0.25, 1 },
            rainbowSpeed = 0.5,     -- hue cycles per second
            additive = true,
            maxFps = 0,             -- 0 = every frame, 60, 30
        },

        crosshair = {
            enabled = false,
            show = "always",        -- "always" | "combat" | "instance" | "instanceCombat"
            onlyOutOfRange = false,
            style = "cross",        -- cross | x | dot | circle
            centerDot = false,
            size = 9,               -- physical pixels (arm length from the center)
            thickness = 2,
            gap = 0,
            border = 2,
            borderColor = { 0, 0, 0, 1 },
            colorMode = "custom",   -- accent | class | custom
            color = { 1, 0.949, 0, 1 },
            strata = "HIGH",
            offsetX = 0,
            offsetY = 0,
            range = {
                enabled = true,
                combatOnly = false,
                color = { 1, 0.2, 0.2, 1 },
                mode = "auto",      -- auto | melee | custom
                yards = 40,
            },
            distance = {
                enabled = false,
                size = 12,
                offsetY = -18,
            },
        },
    },
})

local function DB()
    return GUI.db.profile.cursor
end
C.DB = DB

local issecretvalue = issecretvalue
local GetTime, GetCursorPosition = GetTime, GetCursorPosition

-- value when it is a plain (non-secret) value, else nil
function C.Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
local Plain = C.Plain

-------------------------------------------------------------------------------
-- Media
-------------------------------------------------------------------------------
local P = GUI.mediaPath .. "Cursor\\"
C.TEX = {
    ring = {
        thin = P .. "ring_thin", standard = P .. "ring_standard", thick = P .. "ring_thick",
        solid = P .. "ring_solid", glow = P .. "ring_glow",
    },
    reticle = {
        dot = P .. "reticle_dot", plus = P .. "reticle_plus",
        chevron = P .. "reticle_chevron", diamond = P .. "reticle_diamond",
    },
    softDot = P .. "soft_dot",
    sparkle = P .. "sparkle",
}

function C.RingTexture(style)
    return C.TEX.ring[style] or C.TEX.ring.standard
end

-------------------------------------------------------------------------------
-- Part registry
-------------------------------------------------------------------------------
C.parts, C.partsByKey = {}, {}

function C:Part(key, def)
    def.key = key
    self.parts[#self.parts + 1] = def
    self.partsByKey[key] = def
    return def
end

local function Call(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
end

-- key: one part, a list of keys, or nil = all
function C:Apply(key)
    local active = self:IsEnabled()
    if type(key) == "string" then
        local p = self.partsByKey[key]
        if p and p.Apply then Call(p.Apply, p, active) end
        return
    end
    for _, p in ipairs(self.parts) do
        if p.Apply then Call(p.Apply, p, active) end
    end
end

function C:State()
    if not self:IsEnabled() then return end
    for _, p in ipairs(self.parts) do
        if p.State then Call(p.State, p) end
    end
end

-- setter used by the options: write, then re-apply the given part(s)
function C:Set(tbl, key, value, ...)
    tbl[key] = value
    local n = select("#", ...)
    if n == 0 then self:Apply() return end
    for i = 1, n do self:Apply((select(i, ...))) end
end

-------------------------------------------------------------------------------
-- Colors
-------------------------------------------------------------------------------
function C.ClassRGB()
    local _, class = UnitClass("player")
    return U.ClassColor(class)
end

-- mode: accent | class | custom (anything else = custom)
function C.Color(mode, c)
    if mode == "accent" then return GUI.Theme:Accent() end
    if mode == "class" then return C.ClassRGB() end
    c = c or {}
    return c[1] or 1, c[2] or 1, c[3] or 1
end

function C.ColorA(c, fallbackA)
    c = c or {}
    return c[1] or 1, c[2] or 1, c[3] or 1, c[4] or fallbackA or 1
end

-------------------------------------------------------------------------------
-- Shared state: combat, instance, mount
-------------------------------------------------------------------------------
C.inCombat, C.inInstance, C.mounted = false, false, false

local function ReadInstance()
    if not IsInInstance then return false end
    local inside, kind = IsInInstance()
    inside, kind = Plain(inside), Plain(kind)
    return (inside and kind and kind ~= "none") and true or false
end

local function ReadCombat()
    if InCombatLockdown() then return true end
    return Plain(UnitAffectingCombat("player")) == true
end

local function ReadMounted()
    return IsMounted and Plain(IsMounted()) == true or false
end

function C:RefreshState()
    self.inCombat = ReadCombat()
    self.inInstance = ReadInstance()
    self.mounted = ReadMounted()
end

-- "always" | "combat" | "instance" | "instanceCombat" | "never"
function C:ShowMode(mode)
    if mode == "combat" then return self.inCombat end
    if mode == "instance" then return self.inInstance end
    if mode == "instanceCombat" then return self.inInstance and self.inCombat end
    if mode == "never" then return false end
    return true
end

-------------------------------------------------------------------------------
-- Cursor tracking driver
--   C.Track:Add(key, fn)   fn(x, y, moved, elapsed, now) -> busy
--   C.Track:Remove(key)
--   C.Track:Kick()         treat the next frame as a move (snap new users)
--   C.Track.steering       true while the camera is turned with the mouse
--
-- x / y are UIParent units. One OnUpdate runs while the cursor moves or a
-- user reports busy (a fading trail); while the cursor rests it parks on the
-- shared ticker: every frame while something sits on the cursor (so the ring
-- reacts at once), 30 times a second when only the trail listens.
-------------------------------------------------------------------------------
local Track = { users = {}, fns = {}, n = 0, steering = false, idleRate = 1 / 30 }
C.Track = Track

local IDLE_AFTER = 0.25     -- seconds without movement before the driver parks
local STEER_HOLD = 0.15     -- a press must last this long to count as turning
local TICK_KEY = "cursor:track"

local driver
local lastX, lastY = -1, -1
local still = 0
local scale = 1
local idle = false
local steerRaw, steerSince = false, 0
local worldLeft, worldRight = false, false
local hooksOn = false

local function RefreshScale()
    local s = UIParent:GetEffectiveScale()
    s = Plain(s)
    scale = (type(s) == "number" and s > 0) and s or 1
end
C.RefreshScale = RefreshScale

local function CheckSteer(now)
    if worldLeft and IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then worldLeft = false end
    if worldRight and IsMouseButtonDown and not IsMouseButtonDown("RightButton") then worldRight = false end
    local raw = (IsMouselooking and IsMouselooking()) or worldLeft or worldRight
    raw = raw and true or false
    if raw ~= steerRaw then
        steerRaw = raw
        steerSince = now
    end
    local s = raw and (now - steerSince) >= STEER_HOLD
    if s ~= Track.steering then
        Track.steering = s
        C:State()
    end
end

local function Step(elapsed, forceMove)
    local cx, cy = GetCursorPosition()
    local moved = forceMove or cx ~= lastX or cy ~= lastY
    if moved then
        lastX, lastY = cx, cy
        still = 0
    else
        still = still + elapsed
    end
    local now = GetTime()
    if Track.needSteer then CheckSteer(now) end
    local x, y = cx / scale, cy / scale
    local busy = false
    local fns = Track.fns
    for i = 1, Track.n do
        local fn = fns[i]
        if fn and fn(x, y, moved, elapsed, now) then busy = true end
    end
    return moved, busy
end

local function Poll()
    local cx, cy = GetCursorPosition()
    if cx ~= lastX or cy ~= lastY then
        Track:Wake()
    elseif Track.needSteer then
        CheckSteer(GetTime())
    end
end

local function Park()
    if idle or not driver then return end
    idle = true
    driver:Hide()
    GUI.Tick:Add(TICK_KEY, Poll, Track.idleRate)
end

function Track:Wake()
    if not driver or self.n == 0 then return end
    if idle then
        idle = false
        GUI.Tick:Remove(TICK_KEY)
    end
    still = 0
    driver:Show()
end

local function EnsureDriver()
    if driver then return end
    driver = CreateFrame("Frame")
    driver:Hide()
    driver:SetScript("OnUpdate", function(_, elapsed)
        local _, busy = Step(elapsed)
        if not busy and still >= IDLE_AFTER then Park() end
    end)
end

local function Rebuild()
    local fns, n = Track.fns, 0
    wipe(fns)
    for _, fn in pairs(Track.users) do
        n = n + 1
        fns[n] = fn
    end
    Track.n = n
end

function Track:Add(key, fn)
    EnsureDriver()
    local isNew = self.users[key] == nil
    self.users[key] = fn
    Rebuild()
    if isNew then
        RefreshScale()
        idle = false
        GUI.Tick:Remove(TICK_KEY)
        Step(0, true)
        still = 0
        driver:Show()
    end
end

function Track:Remove(key)
    if self.users[key] == nil then return end
    self.users[key] = nil
    Rebuild()
    if self.n == 0 and driver then
        driver:Hide()
        idle = false
        GUI.Tick:Remove(TICK_KEY)
        if self.steering then
            self.steering = false
            steerRaw = false
        end
    end
end

function Track:Has(key)
    return self.users[key] ~= nil
end

-- next frame counts as a move (new users snap to the cursor at once)
function Track:Kick()
    lastX, lastY = -1, -1
    self:Wake()
end

-- idle poll rate: every frame while something sits on the cursor
function Track:SetIdleRate(rate)
    if rate == self.idleRate then return end
    self.idleRate = rate
    if idle then
        idle = false
        Park()
    end
end

-- mouselook detection: post-hooks on the world mouse handlers (called by
-- the game only for presses on the 3D world, never for clicks on frames).
-- Several users (ring, trail) may want it: Track:WantSteer(key, on).
Track.steerUsers = {}
function Track:WantSteer(key, on)
    self.steerUsers[key] = on and true or nil
    self:NeedSteer(next(self.steerUsers) ~= nil)
end

function Track:NeedSteer(on)
    self.needSteer = on and true or false
    if not on then
        if self.steering then
            self.steering = false
            steerRaw = false
        end
        return
    end
    if hooksOn then return end
    hooksOn = true
    local function Hook(name, fn)
        if type(_G[name]) == "function" then hooksecurefunc(name, fn) end
    end
    Hook("CameraOrSelectOrMoveStart", function() worldLeft = true end)
    Hook("CameraOrSelectOrMoveStop", function() worldLeft = false end)
    Hook("TurnOrActionStart", function() worldRight = true end)
    Hook("TurnOrActionStop", function() worldRight = false end)
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
local Msg = {}

function C:OnInitialize()
    self:RefreshState()
end

function C:OnEnable()
    self:RefreshState()
    RefreshScale()
    local function StateEvent()
        local c, i, m = C.inCombat, C.inInstance, C.mounted
        C:RefreshState()
        if c ~= C.inCombat or i ~= C.inInstance or m ~= C.mounted then C:State() end
    end
    self:RegisterEvent("PLAYER_REGEN_DISABLED", function()
        C.inCombat = true
        C:State()
    end)
    self:RegisterEvent("PLAYER_REGEN_ENABLED", function()
        C.inCombat = false
        C:State()
    end)
    self:RegisterEvent("PLAYER_ENTERING_WORLD", StateEvent)
    self:RegisterEvent("ZONE_CHANGED_NEW_AREA", StateEvent)
    self:RegisterEvent("PLAYER_MOUNT_DISPLAY_CHANGED", StateEvent)
    self:RegisterEvent("UI_SCALE_CHANGED", RefreshScale)
    self:RegisterEvent("DISPLAY_SIZE_CHANGED", RefreshScale)
    GUI:On("UI_SCALE_APPLIED", Msg, function()
        RefreshScale()
        if C:IsEnabled() then C:Apply("crosshair") end
    end)
    GUI:On("PIXEL_SCALE_CHANGED", Msg, function()
        if C:IsEnabled() then C:Apply("crosshair") end
    end)
    GUI:On("THEME_CHANGED", Msg, function() if C:IsEnabled() then C:Apply() end end)
    GUI:On("COLORS_CHANGED", Msg, function() if C:IsEnabled() then C:Apply() end end)
    GUI:On("PROFILE_SECTION_RESET", Msg, function(_, _, key)
        if key == "cursor" and C:IsEnabled() then C:Apply() end
    end)
    self:Apply()
end

function C:OnDisable()
    GUI:Off("UI_SCALE_APPLIED", Msg)
    GUI:Off("PIXEL_SCALE_CHANGED", Msg)
    GUI:Off("THEME_CHANGED", Msg)
    GUI:Off("COLORS_CHANGED", Msg)
    GUI:Off("PROFILE_SECTION_RESET", Msg)
    self:Apply()       -- parts see active = false and switch off
end

function C:OnProfileChanged()
    self:Apply()
end
