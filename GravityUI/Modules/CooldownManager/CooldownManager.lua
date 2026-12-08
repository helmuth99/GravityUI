-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager (module core)
--
-- Restyles and re-positions Blizzard's Cooldown Manager. Blizzard keeps
-- computing every cooldown / aura / charge (and all secret state); the four
-- viewers stay alive as invisible shells and their item frames (icons) are
-- re-anchored one by one onto our own bar containers.
--
-- Files:
--   CooldownManager.lua  defaults, DB accessors, constants, shared helpers,
--                        lifecycle, event bus, queues
--   Store.lua            bars (built-in + custom), typed entry lists per spec,
--                        hidden spells, presets, repopulate / sync
--   Viewers.lua          viewer shells, hooks, parking, Blizzard settings panel,
--                        Edit Mode layout check
--   Icons.lua            icon skin (zoom, border, texts, swipe, desaturation),
--                        keybind texts, proc glows, glow helpers
--   Bars.lua             containers + movers, grid layout, visibility, opacity
--   Entries.lua          own frames: custom spells, racials, trinkets, items,
--                        cast-timer buffs
--   Reanchor.lua         identity resolution, route map, the reanchor pass
--   TrackingBars.lua     own StatusBars mirroring the Tracked Bars viewer
--   Rotation.lua         rotation assist icon + highlight on our icons
--   BarGlows.lua         glows on action buttons while a buff is up / missing
--   Movement.lua         movement ability cooldown texts ("No Blink  12.3")
--   OptionsWidgets.lua   icon strip (drag reorder) + add-entry picker
--   Options.lua          options page + Edit Mode panel tabs (same builders)
--
-- Rules: no fields written onto Blizzard frames (weak side tables only), no
-- Hide / SetParent / SetScale on Blizzard pool frames, issecretvalue before
-- every test of a value that may be secret, protected work via GUI:RunOOC.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local T = GUI.Theme

local issecretvalue = issecretvalue or function() return false end
local type, floor, pairs, ipairs = type, math.floor, pairs, ipairs

-------------------------------------------------------------------------------
-- Constants
-------------------------------------------------------------------------------
local BUILTIN = { "cooldowns", "utility", "buffs" }
local BUILTIN_LABEL = { cooldowns = "Core", utility = "Utility", buffs = "Auras" }
local TYPE_LABEL = { cooldowns = "Cooldowns", utility = "Utility", buffs = "Auras" }
local FAMILY = { cooldowns = "cd", utility = "cd", buffs = "buff" }

-- Blizzard viewer frame -> default bar
local VIEWERS = {
    { name = "EssentialCooldownViewer", bar = "cooldowns", family = "cd" },
    { name = "UtilityCooldownViewer",   bar = "utility",   family = "cd" },
    { name = "BuffIconCooldownViewer",  bar = "buffs",     family = "buff" },
}
local BUFFBAR_VIEWER = "BuffBarCooldownViewer"

local MAX_CUSTOM_BARS = 12

-------------------------------------------------------------------------------
-- Defaults
-------------------------------------------------------------------------------
local function Text(size, point, x, y, show)
    return { show = show ~= false, size = size, point = point, x = x, y = y,
             color = { 1, 1, 1 }, font = "", outline = "global" }
end

-- cooldown numbers scale with the icon by default and use "2m" above 1 min
local function CooldownTextDefaults()
    local t = Text(14, "CENTER", 0, 0)
    t.fit, t.fitScale, t.abbrev = true, 0.34, true
    return t
end

local function BarDefaults(barType)
    local size = (barType == "cooldowns" and 42) or (barType == "utility" and 36) or 32
    return {
        enabled       = true,
        -- layout
        iconSize      = size,
        spacing       = 2,
        rows          = 1,
        orientation   = "HORIZONTAL",       -- HORIZONTAL | VERTICAL
        grow          = "CENTER",           -- horizontal: CENTER | RIGHT | LEFT ; vertical: CENTER | DOWN | UP
        rowGrow       = (barType == "buffs") and "UP" or "DOWN",  -- horizontal: DOWN | UP ; vertical: RIGHT | LEFT
        maxIcons      = 0,                  -- 0 = no limit (cooldown / utility bars)
        overflowTo    = "",                 -- bar key receiving the icons beyond maxIcons
        -- icons
        zoom          = 0.08,
        border        = { size = 1, colorMode = "theme", color = { 0, 0, 0 } },
        background    = { show = true, color = { 0.08, 0.08, 0.08, 0.6 } },
        swipeAlpha    = 0.7,
        swipeEdge     = false,
        desaturate    = true,               -- false = keep icons colored while on cooldown
        activeSwipe   = "blizzard",         -- blizzard | custom | none (aura phase of a cooldown icon)
        activeColor   = { 1, 0.776, 0.376, 0.7 },
        procGlow      = true,
        pandemic      = "blizzard",         -- blizzard | hide (buff icons)
        -- texts
        cooldownText  = CooldownTextDefaults(),
        countText     = Text(11, "BOTTOMRIGHT", -1, 2),
        keybind       = Text(10, "TOPLEFT", 2, -2, false),
        -- visibility
        visibility    = "always",           -- always | combat | nocombat | hidden
        hideMounted   = false,
        hideNoTarget  = false,
        hideVehicle   = true,
        hidePetBattle = true,
        alpha         = 1,
        fadeOOC       = false,
        oocAlpha      = 0.4,
        barBg         = { show = false, color = { 0, 0, 0, 0.5 }, padding = 3, border = true },
        -- extras
        tooltip       = false,
        cursor        = { enabled = false, x = 18, y = -18 },
        showPassive   = false,              -- passive (non on-use) trinkets
        hideMissing   = false,              -- items / potions you don't carry
        itemCount     = true,
    }
end

local DEFAULTS = {
    font          = "",                     -- "" = global theme font
    fontOutline   = "OUTLINE",
    editModeCheck = true,
    procGlow      = { style = "proc", colorMode = "default", color = { 1, 0.8, 0.2 } },
    bars = {
        cooldowns = BarDefaults("cooldowns"),
        utility   = BarDefaults("utility"),
        buffs     = BarDefaults("buffs"),
    },
    customOrder   = {},                     -- custom bar keys in display order
    nextCustomId  = 1,
    specs         = {},                     -- [specID] = { bars = { [barKey] = { entries = {} } }, hidden = { cd = {}, buff = {} }, barGlows = {} }
    tracking = {
        enabled     = true,
        width       = 220,
        height      = 18,
        spacing     = 2,
        grow        = "DOWN",               -- DOWN | UP
        showInactive = false,
        texture     = "",                   -- "" = theme statusbar
        colorMode   = "accent",             -- accent | class | custom | auto (Blizzard's color)
        color       = { 0, 0.57, 0.98 },
        bgMode      = "theme",              -- theme | custom
        bgColor     = { 0, 0, 0, 0.5 },
        border      = { size = 1, colorMode = "theme", color = { 0, 0, 0 } },
        icon        = { show = true, side = "LEFT", zoom = 0.08 },
        spark       = { show = true, color = { 0.85, 0.85, 0.85, 1 } },
        nameText    = Text(12, "LEFT", 4, 0),
        timeText    = Text(12, "RIGHT", -4, 0),
        stackText   = Text(11, "CENTER", 0, 0),
        alpha       = 1,
        visibility  = "always",
    },
    rotation = {
        enabled      = false,
        size         = 48,
        onlyInCombat = false,
        showGCD      = true,
        zoom         = 0.08,
        border       = { size = 1, colorMode = "theme", color = { 0, 0, 0 } },
        keybind      = Text(12, "TOPRIGHT", -2, -2),
        highlight    = { enabled = false, style = "pixel", color = { 0.2, 0.6, 1, 1 } },
    },
    barGlow = { style = "pixel", colorMode = "default", color = { 1, 0.788, 0.137 } },
    movement = {
        enabled      = false,
        onlyInCombat = false,
        prefix       = "No",
        alpha        = 1,
        text         = Text(14, "TOP", 0, 0),
        -- abilities that start switched off (explicit false = switched on)
        off          = { [2983] = true, [73325] = true, [106898] = true, [1850] = true, [252216] = true,
                         [212552] = true, [79206] = true, [58875] = true, [111400] = true },
        -- alert while a free movement buff (Time Spiral / Spatial Paradox) is up
        freeMove     = {
            enabled   = true,
            sound     = true,
            soundFile = "Gravity: Move",
            pulse     = true,
            text      = { show = true, size = 22, point = "CENTER", x = 0, y = 0,
                          color = { 0, 0.85, 1 }, font = "", outline = "global" },
        },
    },
}

local CDM = GUI:NewModule("CooldownManager", {
    label    = "Cooldown Manager",
    desc     = "Restyles Blizzard's Cooldown Manager: icon groups for cooldowns and auras, aura timers, action highlights and helpers.",
    order    = 30,
    key      = "cooldownmanager",
    defaults = DEFAULTS,
})

CDM.BUILTIN        = BUILTIN
CDM.BUILTIN_LABEL  = BUILTIN_LABEL
CDM.TYPE_LABEL     = TYPE_LABEL
CDM.FAMILY         = FAMILY
CDM.VIEWERS        = VIEWERS
CDM.BUFFBAR_VIEWER = BUFFBAR_VIEWER
CDM.BarDefaults    = BarDefaults
CDM.MAX_CUSTOM_BARS = MAX_CUSTOM_BARS
-- WoW Forever: one spec per class, the per-spec lists follow the talent group (dual spec)
CDM.SPEC_WORD      = GUI.isForever and "talent group" or "specialization"
-- options tabs from other files (e.g. Resources), read by Options.lua; see there
CDM.extraTabs = CDM.extraTabs or {}

-------------------------------------------------------------------------------
-- Per-frame state lives here, never on the frames themselves
-------------------------------------------------------------------------------
local frameData = U.WeakTable()
function CDM:FD(frame)
    local d = frameData[frame]
    if not d then
        d = {}
        frameData[frame] = d
    end
    return d
end

function CDM:PeekFD(frame)
    return frameData[frame]
end

-------------------------------------------------------------------------------
-- Secret-safe helpers
-------------------------------------------------------------------------------
CDM.issecretvalue = issecretvalue

-- usable positive integer id (spell / item ids); nil for secret / marker values
function CDM.ID(v)
    if issecretvalue(v) or type(v) ~= "number" then return nil end
    if v <= 0 or v ~= floor(v) then return nil end
    return v
end

-- plain boolean read (secret / nil -> fallback)
function CDM.Bool(v, fallback)
    if issecretvalue(v) then return fallback end
    if v == nil then return fallback end
    return v and true or false
end

-- pcall wrapper returning the first value only when it's not secret
function CDM.SafeCall(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or issecretvalue(v) then return nil end
    return v
end

-- WoW Forever dual-spec switch in progress: no spell / action cooldown
-- queries until it settles (the client crashed on them). Retail: always false.
function CDM.Swapping()
    local C = GUI.Compat
    return (C and C.IsTalentSwapping and C.IsTalentSwapping()) or false
end

-------------------------------------------------------------------------------
-- DB access (always resolved lazily: cached option pages survive profile switches)
-------------------------------------------------------------------------------
function CDM:IsBuiltin(key)
    return FAMILY[key] ~= nil and BUILTIN_LABEL[key] ~= nil
end

function CDM:BarDB(key)
    return key and self.db and self.db.bars[key] or nil
end

-- "cooldowns" | "utility" | "buffs"
function CDM:BarType(key)
    if BUILTIN_LABEL[key] then return key end
    local d = self:BarDB(key)
    return d and FAMILY[d.type] and d.type or "cooldowns"
end

function CDM:BarFamily(key)
    return FAMILY[self:BarType(key)]
end

function CDM:BarLabel(key)
    if BUILTIN_LABEL[key] then return BUILTIN_LABEL[key] end
    local d = self:BarDB(key)
    return (d and d.name and d.name ~= "") and d.name or key
end

-- built-ins first, then custom bars in their display order
function CDM:BarKeys()
    local out = {}
    for _, k in ipairs(BUILTIN) do out[#out + 1] = k end
    if self.db then
        for _, k in ipairs(self.db.customOrder) do
            if self.db.bars[k] then out[#out + 1] = k end
        end
    end
    return out
end

function CDM:MoverKey(key)
    return "CDM_" .. key
end

-------------------------------------------------------------------------------
-- Spec
-------------------------------------------------------------------------------
function CDM:LiveSpecID()
    if GUI.isForever then
        -- WoW Forever: every class has one spec; the store key is the talent group (1 / 2)
        local C = GUI.Compat
        return CDM.ID(C and C.ProfileSpecKey and C.ProfileSpecKey())
    end
    local idx
    if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then
        idx = CDM.SafeCall(C_SpecializationInfo.GetSpecialization)
    elseif GetSpecialization then
        idx = CDM.SafeCall(GetSpecialization)
    end
    if not idx or idx <= 0 then return nil end
    local id
    if C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo then
        id = CDM.SafeCall(C_SpecializationInfo.GetSpecializationInfo, idx)
    end
    if not id and GetSpecializationInfo then
        id = CDM.SafeCall(GetSpecializationInfo, idx)
    end
    return CDM.ID(id)
end

-- Spec store (created on demand)
function CDM:SpecDB(create, specID)
    specID = specID or self.specID
    if not specID or not self.db then return nil end
    local s = self.db.specs[specID]
    if not s and GUI.isForever and specID == self.specID then s = self:AdoptForeverSpec(specID) end
    if not s and create then
        s = { bars = {}, hidden = { cd = {}, buff = {} }, barGlows = {} }
        self.db.specs[specID] = s
    end
    if s then
        s.bars = s.bars or {}
        s.hidden = s.hidden or { cd = {}, buff = {} }
        s.hidden.cd = s.hidden.cd or {}
        s.hidden.buff = s.hidden.buff or {}
        s.barGlows = s.barGlows or {}
    end
    return s
end

-- WoW Forever: lists imported under the class spec id (148x) seed a talent
-- group that has no own lists yet (copied, the source stays untouched)
function CDM:AdoptForeverSpec(group)
    local C = GUI.Compat
    local sid = CDM.ID(C and C.GetSpecID and C.GetSpecID())
    if not sid or sid == group then return nil end
    local src = self.db.specs[sid]
    if type(src) ~= "table" then return nil end
    local s = U.DeepCopy(src)
    self.db.specs[group] = s
    return s
end

function CDM:BarSpecDB(key, create, specID)
    local s = self:SpecDB(create, specID)
    if not s then return nil end
    local b = s.bars[key]
    if not b and create then
        b = { entries = {} }
        s.bars[key] = b
    end
    if b then b.entries = b.entries or {} end
    return b
end

-------------------------------------------------------------------------------
-- Colors / fonts (all design colors come from the theme)
-------------------------------------------------------------------------------
-- mode: theme | accent | class | custom | white
function CDM:ResolveColor(mode, custom, fallbackKey)
    if mode == "accent" then return T:Accent() end
    if mode == "class" then
        local _, class = UnitClass("player")
        return U.ClassColor(class)
    end
    if mode == "white" then return 1, 1, 1 end
    if mode == "custom" and type(custom) == "table" then
        return custom[1] or 1, custom[2] or 1, custom[3] or 1
    end
    local r, g, b = T:Color(fallbackKey or "border")
    return r, g, b
end

-- Text config: { size, font = "" (module / global), outline = "global", color }
function CDM:ApplyFont(fs, cfg, size, scale)
    if not fs then return end
    cfg = cfg or {}
    local fontName = (cfg.font and cfg.font ~= "") and cfg.font or self.db.font
    local sz = (size or cfg.size or 12) / (scale or 1)
    local flags = T:OutlineFlag(cfg.outline, self.db.fontOutline or "OUTLINE")
    T:ApplyFont(fs, sz, flags, nil, fontName)
    if flags ~= "" then fs:SetShadowOffset(0, 0) end
    local c = cfg.color
    if c then fs:SetTextColor(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1) end
end

-------------------------------------------------------------------------------
-- Combat flag (own flag: InCombatLockdown lags inside the REGEN dispatch)
-------------------------------------------------------------------------------
CDM.inCombat = false

-------------------------------------------------------------------------------
-- 12.2: Blizzard's viewer items refuse every call from addon code while the
-- data they show is secret (Essential / Utility: cooldowns, Buff Icon / Buff
-- Bar: auras) - their regions, Cooldown and the frames we hang on them too.
--   CDM:Skip(f)        true = leave this item as it is now (a refresh is owed)
--   CDM:ItemsLocked()  any viewer's items refuse (one state per viewer)
--   CDM.onLockStart    run inside the restriction's "activating" dispatch: the
--                      last moment our calls still reach the items (takes down
--                      what would sit stale through the lock)
--   CDM.onLift         run a frame after the lock ended, then a full restyle /
--                      pass / visibility / proc glow refresh
-- Before 12.2 and on Forever: Skip is always false, nothing is registered.
-------------------------------------------------------------------------------
local IS122 = GUI.is122 and true or false
CDM.is122 = IS122
CDM.onLockStart, CDM.onLift = {}, {}

function CDM:Skip() return false end
function CDM:ItemsLocked() return false end
function CDM:OweLift() end

if IS122 then
    local CanAccess = GUI.Compat.CanAccess
    local LOCK_VIEWERS = { "EssentialCooldownViewer", "UtilityCooldownViewer",
                           "BuffIconCooldownViewer", "BuffBarCooldownViewer" }
    local owed = false
    local lift = CreateFrame("Frame")
    lift:Hide()

    function CDM:ItemsLocked()
        for i = 1, #LOCK_VIEWERS do
            local v = _G[LOCK_VIEWERS[i]]
            local pool = type(v) == "table" and v.itemFramePool
            if pool and pool.EnumerateActive then
                for item in pool:EnumerateActive() do
                    if not CanAccess(item) then return true end
                    break
                end
            end
        end
        return false
    end

    function CDM:OweLift()
        if owed then return end
        owed = true
        lift:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
        lift:RegisterEvent("PLAYER_REGEN_ENABLED")
    end

    function CDM:Skip(f)
        if CanAccess(f) then return false end
        self:OweLift()
        return true
    end

    local function RunList(list, ...)
        for i = 1, #list do
            local ok, err = pcall(list[i], ...)
            if not ok then geterrorhandler()(err) end
        end
    end

    lift:SetScript("OnEvent", function(self, event, _, state)
        -- a restriction about to start: not a lift
        if event == "ADDON_RESTRICTION_STATE_CHANGED" and Enum.AddOnRestrictionState
            and state == Enum.AddOnRestrictionState.Activating then
            return
        end
        self:Show()
    end)
    lift:SetScript("OnUpdate", function(self)
        self:Hide()
        if not owed or CDM:ItemsLocked() then return end   -- still locked: the next event retries
        owed = false
        self:UnregisterAllEvents()
        if not CDM.isSetup then return end
        RunList(CDM.onLift)
        CDM:QueueRestyle()
        CDM:QueueReanchor(true)
        CDM:ApplyVisibility()
        if CDM.RefreshProcGlows then CDM:RefreshProcGlows() end
        if CDM.WakeTracking then CDM:WakeTracking() end
    end)

    local start = CreateFrame("Frame")
    start:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
    start:SetScript("OnEvent", function(_, _, rtype, state)
        local E = Enum
        if not CDM.isSetup or not (E and E.AddOnRestrictionState) then return end
        if state ~= E.AddOnRestrictionState.Activating then return end
        -- combat starts: the combat-only bars show now, while the items still listen
        if E.AddOnRestrictionType and rtype == E.AddOnRestrictionType.Combat then CDM.inCombat = true end
        CDM:OweLift()
        RunList(CDM.onLockStart, rtype)
        CDM:ApplyVisibility()
    end)
end

-------------------------------------------------------------------------------
-- Queues
--   QueueReanchor(fast)  structure (route / collect / layout), throttled
--   QueueRestyle(key)    appearance of one bar (or all), next frame
-------------------------------------------------------------------------------
local driver = CreateFrame("Frame")
driver:Hide()
local dirty, lastPass, nextAllowed = false, 0, 0
-- FAST (buff churn): 0.1 s between full passes keeps new buffs prompt while
-- collapsing bursts (a lone change still runs on the next frame)
local THROTTLE, FAST = 0.2, 0.1

driver:SetScript("OnUpdate", function(self)
    if not dirty then self:Hide() return end
    if CDM.Swapping() then return end   -- Forever dual-spec switch: the pass waits
    local now = GetTime()
    if now < nextAllowed then return end
    dirty = false
    lastPass = now
    nextAllowed = now + THROTTLE
    if CDM.Reanchor then
        local ok, err = pcall(CDM.Reanchor, CDM)
        if not ok then geterrorhandler()(err) end
    end
end)

function CDM:QueueReanchor(fast)
    if not self.isSetup then return end
    dirty = true
    local target = lastPass + (fast and FAST or THROTTLE)
    if target < nextAllowed then nextAllowed = target end
    driver:Show()
end

local restyleQueue, restyleAll, restylePending = {}, false, false
local function FlushRestyle()
    restylePending = false
    -- 12.2: items refusing our calls: the lift restyles every bar
    if IS122 and CDM:ItemsLocked() then
        CDM:OweLift()
        wipe(restyleQueue)
        restyleAll = false
        return
    end
    local all = restyleAll
    restyleAll = false
    local keys = {}
    if all then
        keys = CDM:BarKeys()
    else
        for k in pairs(restyleQueue) do keys[#keys + 1] = k end
    end
    wipe(restyleQueue)
    for _, k in ipairs(keys) do
        if CDM.RestyleBar then
            local ok, err = pcall(CDM.RestyleBar, CDM, k)
            if not ok then geterrorhandler()(err) end
        end
    end
end
function CDM:QueueRestyle(key)
    if not self.isSetup then return end
    self.styleGen = (self.styleGen or 0) + 1
    if key then restyleQueue[key] = true else restyleAll = true end
    if restylePending then return end
    restylePending = true
    C_Timer.After(0, FlushRestyle)
end

-- Structural change by the user (entries, bars, routing): rebuild the route
-- map and run a pass soon.
function CDM:Changed(fast)
    self.routeDirty = true
    self.blizzDirty = true
    self.orderGen = (self.orderGen or 0) + 1
    self:QueueReanchor(fast ~= false)
    if self.RefreshOwnEvents then self:RefreshOwnEvents() end
    GUI:Fire("CDM_CHANGED")
end

-------------------------------------------------------------------------------
-- Validation (also after profile switches / imports / section resets)
-------------------------------------------------------------------------------
local VIS = { always = true, combat = true, nocombat = true, hidden = true }
local GROW_H = { CENTER = true, RIGHT = true, LEFT = true }
local GROW_V = { CENTER = true, DOWN = true, UP = true }

local function ValidateBar(d, barType)
    U.MergeDefaults(d, BarDefaults(barType))
    if not VIS[d.visibility] then d.visibility = "always" end
    if d.orientation ~= "VERTICAL" then d.orientation = "HORIZONTAL" end
    if d.orientation == "VERTICAL" then
        if not GROW_V[d.grow] then d.grow = "DOWN" end
        if d.rowGrow ~= "LEFT" then d.rowGrow = "RIGHT" end
    else
        if not GROW_H[d.grow] then d.grow = "CENTER" end
        if d.rowGrow ~= "UP" then d.rowGrow = "DOWN" end
    end
    d.rows = U.Clamp(tonumber(d.rows) or 1, 1, 6)
    d.iconSize = U.Clamp(tonumber(d.iconSize) or 36, 12, 128)
    d.maxIcons = U.Clamp(tonumber(d.maxIcons) or 0, 0, 40)
end

function CDM:OnInitialize()
    local db = self.db
    if type(db) ~= "table" then return end
    db.bars = db.bars or {}
    for _, key in ipairs(BUILTIN) do
        if type(db.bars[key]) ~= "table" then db.bars[key] = BarDefaults(key) end
        ValidateBar(db.bars[key], key)
        db.bars[key].type, db.bars[key].name = nil, nil
    end
    db.customOrder = type(db.customOrder) == "table" and db.customOrder or {}
    db.specs = type(db.specs) == "table" and db.specs or {}
    -- custom bars: keep only those listed in the order (and vice versa)
    local seen, order = {}, {}
    for _, key in ipairs(db.customOrder) do
        local d = db.bars[key]
        if type(d) == "table" and not seen[key] and not BUILTIN_LABEL[key] then
            seen[key] = true
            order[#order + 1] = key
            if not FAMILY[d.type] then d.type = "cooldowns" end
            ValidateBar(d, d.type)
        end
    end
    for key, d in pairs(db.bars) do
        if not BUILTIN_LABEL[key] and not seen[key] and type(d) == "table" and d.type then
            seen[key] = true
            order[#order + 1] = key
            if not FAMILY[d.type] then d.type = "cooldowns" end
            ValidateBar(d, d.type)
        end
    end
    db.customOrder = order
    db.nextCustomId = math.max(tonumber(db.nextCustomId) or 1, #order + 1)
    -- overflow targets must be another cooldown / utility bar without own overflow
    for key, d in pairs(db.bars) do
        if type(d) == "table" and d.overflowTo ~= "" then
            local t = db.bars[d.overflowTo]
            if not t or d.overflowTo == key or FAMILY[self:BarType(d.overflowTo)] ~= "cd" then d.overflowTo = "" end
        end
    end
    U.MergeDefaults(db.tracking, DEFAULTS.tracking)
    U.MergeDefaults(db.rotation, DEFAULTS.rotation)
    U.MergeDefaults(db.procGlow, DEFAULTS.procGlow)
    U.MergeDefaults(db.barGlow, DEFAULTS.barGlow)
    U.MergeDefaults(db.movement, DEFAULTS.movement)

    -- proc alerts are re-fired by Blizzard during PLAYER_LOGIN: hook before that
    if self:IsEnabledInProfile() and self.InstallAlertHooks then self:InstallAlertHooks() end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
function CDM:OnEnable()
    -- one tick after PLAYER_LOGIN (never inside its dispatch: Edit Mode taint)
    C_Timer.After(0, function() CDM:Setup() end)
end

function CDM:Setup()
    if self.isSetup then return end
    if not C_CooldownViewer then
        self:Print("Blizzard's Cooldown Manager is not available on this client.")
        return
    end
    if C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_CooldownViewer") end
    self.isSetup = true
    self.specID = self:LiveSpecID()

    -- Blizzard's Cooldown Manager must be on: it computes everything we show
    local cv = GetCVar("cooldownViewerEnabled")
    if cv ~= "1" and not (GUI.isForever and cv == nil) then
        GUI:RunOOC(function()
            SetCVar("cooldownViewerEnabled", "1")
            CDM:Print("Enabled Blizzard's Cooldown Manager (required by the GravityUI icon groups). Reload if the groups stay empty.")
        end, "cdm-cvar")
    end

    for _, key in ipairs(self:BarKeys()) do self:EnsureBar(key) end
    self:InstallViewerHooks()
    if self.SetupKeybindEvents then self:SetupKeybindEvents() end
    self:RegisterEvents()
    if self.SetupEntries then self:SetupEntries() end
    if self.SetupTracking then self:SetupTracking() end
    if self.SetupRotation then self:SetupRotation() end
    if self.SetupBarGlows then self:SetupBarGlows() end
    if self.SetupMovement then self:SetupMovement() end
    if self.RebuildKeybinds then self:RebuildKeybinds() end
    self:ApplyViewerShells()

    self.routeDirty = true
    self:QueueReanchor(true)
    -- late frames (pools fill over the first seconds after login)
    for _, t in ipairs({ 0.2, 1, 3, 6 }) do
        C_Timer.After(t, function() CDM:Changed(false) end)
    end
    C_Timer.After(4, function() if CDM.CheckEditModeLayout then CDM:CheckEditModeLayout() end end)
    if GUI.isForever and GUI.Compat and GUI.Compat.OnTalentSwapDone then
        GUI.Compat.OnTalentSwapDone(function() CDM:AfterTalentSwap() end)
    end

    GUI:On("THEME_CHANGED", self, function() CDM:RefreshAll(true) end)
    GUI:On("COLORS_CHANGED", self, function() CDM:RefreshAll(true) end)
    GUI:On("UNLOCK_CHANGED", self, function()
        CDM:ApplyVisibility()
        CDM:QueueReanchor(true)
        if CDM.RefreshTracking then CDM:RefreshTracking() end
        if CDM.RefreshRotation then CDM:RefreshRotation() end
    end)
    GUI:On("PROFILE_SECTION_RESET", self, function(_, _, key)
        if key == CDM.key then
            CDM.db = GUI.db.profile[CDM.key]
            CDM:OnProfileChanged()
        end
    end)
end

function CDM:OnProfileChanged()
    self:OnInitialize()
    self:RefreshAll()
end

-- Re-apply everything (profile switch, theme change, reset)
function CDM:RefreshAll(styleOnly)
    if not self.isSetup then return end
    if not styleOnly then
        for _, key in ipairs(self:BarKeys()) do self:EnsureBar(key) end
        if self.SyncMovers then self:SyncMovers() end
        self:Changed(true)
    end
    self:QueueRestyle()
    self:ApplyVisibility()
    if self.RefreshTracking then self:RefreshTracking() end
    if self.RefreshRotation then self:RefreshRotation() end
    if self.RefreshBarGlows then self:RefreshBarGlows() end
    if self.RefreshMovement then self:RefreshMovement() end
    if self.RefreshOptionsBars then self:RefreshOptionsBars() end
end

-------------------------------------------------------------------------------
-- Events (one dispatcher; sub-systems register handlers in CDM.handlers)
-------------------------------------------------------------------------------
CDM.handlers = {}   -- [event] = { fn, fn, ... }

function CDM:AddHandler(event, fn)
    local list = self.handlers[event]
    if not list then
        list = {}
        self.handlers[event] = list
        if self.eventsRegistered then pcall(self.RegisterEvent, self, event, "OnEvent") end
    end
    list[#list + 1] = fn
end

function CDM:OnEvent(event, ...)
    local list = self.handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], event, ...)
        if not ok then geterrorhandler()(err) end
    end
end

-- WoW Forever: everything skipped during the dual-spec switch, once afterwards
function CDM:AfterTalentSwap()
    if not self.isSetup then return end
    local live = self:LiveSpecID()
    if live and live ~= self.specID then
        self.specID = live
        GUI:Fire("CDM_SPEC_CHANGED", live)
        if self.RefreshBarGlows then self:RefreshBarGlows() end
        if self.RefreshOptionsBars then self:RefreshOptionsBars() end
    end
    self.resGen = (self.resGen or 0) + 1
    if self.RebuildKeybinds then self:RebuildKeybinds() end
    if self.RefreshMovement then self:RefreshMovement() end
    if self.UpdateAllOwn and self.ownActive then self:UpdateAllOwn() end
    if self.RES and self.RES.QueueResolve then self.RES:QueueResolve(0) end
    self:Changed(false)
end

local talentToken = 0
local function TalentRebuild()
    talentToken = talentToken + 1
    local my = talentToken
    C_Timer.After(0.5, function()
        if my ~= talentToken then return end
        if CDM.Swapping() then return end   -- AfterTalentSwap runs when it settles
        CDM.resGen = (CDM.resGen or 0) + 1
        if CDM.RebuildKeybinds then CDM:RebuildKeybinds() end
        CDM:Changed(false)
    end)
end

local function VisibilityEdge()
    C_Timer.After(0, function() CDM:ApplyVisibility() end)
end

function CDM:RegisterEvents()
    if self.eventsRegistered then return end

    self:AddHandler("SPELLS_CHANGED", function()
        if CDM.Swapping() then return end   -- AfterTalentSwap runs when it settles
        local live = CDM:LiveSpecID()
        if live and live ~= CDM.specID then
            CDM.specID = live
            CDM.resGen = (CDM.resGen or 0) + 1
            GUI:Fire("CDM_SPEC_CHANGED", live)
            if CDM.RefreshBarGlows then CDM:RefreshBarGlows() end
            if CDM.RefreshOptionsBars then CDM:RefreshOptionsBars() end
        end
        CDM.resGen = (CDM.resGen or 0) + 1
        CDM:Changed(false)
    end)
    self:AddHandler("PLAYER_SPECIALIZATION_CHANGED", function(_, unit)
        if unit == "player" then CDM.resGen = (CDM.resGen or 0) + 1 end
    end)
    for _, ev in ipairs({ "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED",
                          "PLAYER_PVP_TALENT_UPDATE" }) do
        self:AddHandler(ev, TalentRebuild)
    end
    for _, ev in ipairs({ "COOLDOWN_VIEWER_DATA_LOADED", "COOLDOWN_VIEWER_TABLE_HOTFIXED" }) do
        self:AddHandler(ev, function()
            CDM.dataLoaded = true
            CDM.resGen = (CDM.resGen or 0) + 1
            CDM:Changed(false)
        end)
    end
    self:AddHandler("COOLDOWN_VIEWER_SPELL_OVERRIDE_UPDATED", function()
        CDM.resGen = (CDM.resGen or 0) + 1
        CDM:QueueReanchor()
    end)
    self:AddHandler("EDIT_MODE_LAYOUTS_UPDATED", function()
        CDM:QueueReanchor()
        if CDM.ApplyViewerShells then C_Timer.After(0, function() CDM:ApplyViewerShells() end) end
    end)
    self:AddHandler("PLAYER_EQUIPMENT_CHANGED", function()
        if CDM.inCombat then CDM.equipPending = true return end
        CDM:Changed(false)
    end)
    self:AddHandler("PLAYER_ENTERING_WORLD", function()
        local c = UnitAffectingCombat("player")
        CDM.inCombat = CDM.Bool(c, false)
        CDM:Changed(false)
        C_Timer.After(1.5, function() CDM:ApplyVisibility() end)
        C_Timer.After(3, function() CDM:Changed(false) end)
        if CDM.ApplyViewerShells then C_Timer.After(0, function() CDM:ApplyViewerShells() end) end
    end)
    for _, ev in ipairs({ "CINEMATIC_STOP", "STOP_MOVIE" }) do
        self:AddHandler(ev, function()
            C_Timer.After(0, function()
                if CDM.ApplyViewerShells then CDM:ApplyViewerShells() end
                CDM:QueueReanchor(true)
            end)
        end)
    end
    self:AddHandler("PLAYER_REGEN_DISABLED", function()
        CDM.inCombat = true
        VisibilityEdge()
    end)
    self:AddHandler("PLAYER_REGEN_ENABLED", function()
        CDM.inCombat = false
        C_Timer.After(0.1, function()
            if CDM.inCombat then return end
            CDM:ApplyVisibility()
            if CDM.equipPending then
                CDM.equipPending = nil
                CDM:Changed(false)
            end
        end)
    end)
    for _, ev in ipairs({ "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_TARGET_CHANGED", "ZONE_CHANGED_NEW_AREA",
                          "PET_BATTLE_OPENING_START", "PET_BATTLE_CLOSE", "UPDATE_VEHICLE_ACTIONBAR",
                          "UPDATE_OVERRIDE_ACTIONBAR" }) do
        self:AddHandler(ev, VisibilityEdge)
    end
    self:AddHandler("UNIT_ENTERED_VEHICLE", function(_, unit) if unit == "player" then VisibilityEdge() end end)
    self:AddHandler("UNIT_EXITED_VEHICLE", function(_, unit) if unit == "player" then VisibilityEdge() end end)

    for event in pairs(self.handlers) do
        pcall(self.RegisterEvent, self, event, "OnEvent")
    end
    self.eventsRegistered = true
end
