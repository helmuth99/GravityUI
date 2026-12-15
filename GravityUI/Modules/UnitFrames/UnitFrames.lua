-------------------------------------------------------------------------------
-- GravityUI - Unit Frames (module core)
-- Player, Target, Target of Target, Focus, Focus Target, Pet, Boss and Arena
-- frames, built on the embedded oUF framework (secure buttons, secret-safe
-- values). Look & options are ours.
--
-- Frames get fixed global names (GravityUI_Player ...) plus optional
-- user-defined alias names, so third-party addons that anchor to e.g.
-- "ElvUF_Player" find our frames.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local UNITS = { "player", "target", "targettarget", "focus", "focustarget", "pet" }

local INFO = {
    player       = { name = "GravityUI_Player",       label = "Player",           pos = { "BOTTOM", "BOTTOM", -300, 270 } },
    target       = { name = "GravityUI_Target",       label = "Target",           pos = { "BOTTOM", "BOTTOM", 300, 270 } },
    targettarget = { name = "GravityUI_TargetTarget", label = "Target of Target", pos = { "BOTTOM", "BOTTOM", 520, 270 } },
    focus        = { name = "GravityUI_Focus",        label = "Focus",            pos = { "BOTTOM", "BOTTOM", -300, 400 } },
    -- right of the Focus frame, same gap as Target of Target next to Target
    focustarget  = { name = "GravityUI_FocusTarget",  label = "Focus Target",     pos = { "BOTTOM", "BOTTOM", -115, 400 } },
    pet          = { name = "GravityUI_Pet",          label = "Pet",              pos = { "BOTTOM", "BOTTOM", -520, 270 } },
}

local CASTBAR_POS = {
    player = { "BOTTOM", "BOTTOM", 0, 200 },
    -- target castbar sits directly below the target frame and follows its width
    target = { point = "TOP", rel = "mover:UF_target", relPoint = "BOTTOM", x = 0, y = -4, matchWidth = true },
    focus  = { "CENTER", "CENTER", 0, 140 },
    pet    = { point = "TOP", rel = "mover:UF_pet", relPoint = "BOTTOM", x = 0, y = -4, matchWidth = true },
}

local ALIAS_SUGGESTIONS = {
    player       = { "ElvUF_Player", "SUFUnitplayer" },
    target       = { "ElvUF_Target", "SUFUnittarget" },
    targettarget = { "ElvUF_TargetTarget", "SUFUnittargettarget" },
    focus        = { "ElvUF_Focus", "SUFUnitfocus" },
    focustarget  = { "ElvUF_FocusTarget", "SUFUnitfocustarget" },
    pet          = { "ElvUF_Pet", "SUFUnitpet" },
    boss         = {},
    arena        = {},
}

-- Boss frames: boss1 .. boss5 share one settings table (units.boss) and one
-- mover (UF_boss); every frame keeps its real unit as key (frames.boss1 ...)
local BOSS_COUNT = 5
local BOSS_UNITS, IS_BOSS = {}, {}
for i = 1, BOSS_COUNT do
    local u = "boss" .. i
    BOSS_UNITS[i], IS_BOSS[u] = u, true
    INFO[u] = { name = "GravityUI_Boss" .. i, label = "Boss " .. i }
end
INFO.boss = { name = "GravityUI_Boss1 - GravityUI_Boss5", label = "Boss", pos = { "RIGHT", "RIGHT", -260, 120 } }

-- Arena enemy frames (Retail only - WoW Forever has no arenas): arena1 ..
-- arena5, built like the boss frames (one settings table units.arena, one
-- mover UF_arena). Default column left of the boss frames (boss mover spans
-- -460 .. -260 from the right edge; the trinket icon right of the arena
-- frames still ends left of it).
local ARENA_COUNT = 5
local ARENA_SUPPORTED = (GUI.isRetail and not GUI.isForever) and true or false
local ARENA_UNITS, IS_ARENA = {}, {}
for i = 1, ARENA_COUNT do
    local u = "arena" .. i
    ARENA_UNITS[i], IS_ARENA[u] = u, true
    INFO[u] = { name = "GravityUI_Arena" .. i, label = "Arena " .. i }
end
INFO.arena = { name = "GravityUI_Arena1 - GravityUI_Arena5", label = "Arena", pos = { "RIGHT", "RIGHT", -510, 120 } }

-- Stacked groups (several oUF buttons in one mover, castbars below each
-- frame, one shared settings table). GROUP_OF: real unit -> group key.
local GROUPS = {
    boss  = { key = "boss",  units = BOSS_UNITS,  mover = "UF_boss",  label = "Boss Frames",  word = "boss" },
    arena = { key = "arena", units = ARENA_UNITS, mover = "UF_arena", label = "Arena Frames", word = "arena",
              supported = ARENA_SUPPORTED },
}
local GROUP_KEYS = { "boss" }
if ARENA_SUPPORTED then GROUP_KEYS[#GROUP_KEYS + 1] = "arena" end
local GROUP_OF = {}
for key, g in pairs(GROUPS) do
    for _, u in ipairs(g.units) do GROUP_OF[u] = key end
end

-- settings keys (UNITS + the shared boss / arena tables)
local SETTING_KEYS = { "player", "target", "targettarget", "focus", "focustarget", "pet", "boss", "arena" }

-------------------------------------------------------------------------------
-- Default builders
-------------------------------------------------------------------------------
local function Text(content, x, y, color, size)
    return { content = content, size = size or 12, x = x or 0, y = y or 0,
             color = color or "white", customColor = { 1, 1, 1 },
             font = "", outline = "global" }   -- "" / "global" = follow Global Settings
end

local function Indicator(enabled, size, point, x, y)
    return { enabled = enabled, size = size, point = point, x = x, y = y }
end

local function Auras(enabled, size, max, anchor, onlyPlayer)
    return { enabled = enabled, size = size, max = max, anchor = anchor, growth = "RIGHT",
             perRow = 0,    -- icons per row (0 = automatic: frame width above / below, one row beside)
             rowGrow = "DOWN",   -- beside the frame: further rows DOWN | UP (above / below: always away)
             x = 0, y = 0, spacing = 3, onlyPlayer = onlyPlayer, duration = true, durationFormat = "number",
             durationSize = 10, stackSize = 11, font = "", outline = "global",
             durationPoint = "TOPLEFT", stackPoint = "BOTTOMRIGHT" }
end

local function Castbar(w, h)
    return {
        enabled = true,
        width = w, height = h,
        icon = true, iconSide = "LEFT",
        texture = "",                      -- "" = theme statusbar
        colorMode = "accent",              -- accent | class | custom
        color = { 0.0, 0.643, 1.0 },
        lockedColor = { 0.52, 0.53, 0.58 },
        failedColor = { 0.95, 0.25, 0.25 },
        bgColor = { 0.06, 0.06, 0.07 }, bgAlpha = 0.9,
        reverse = false, spark = true,
        latency = true, latencyColor = { 1, 0.2, 0.2, 0.35 },   -- player castbar only
        failHold = 0.6,                     -- seconds "Interrupted"/"Failed" stays visible
        castTarget = false,                 -- "Spell > Target" in the spell name text (Castbar.lua)
        name = { show = true, size = 11, x = 6, y = 0, color = { 1, 1, 1 }, font = "", outline = "global" },
        time = { show = true, size = 11, x = -6, y = 0, color = { 1, 1, 1 }, font = "", outline = "global" },
    }
end

local function UnitDefaults(w, h, o)
    local t = {
        enabled = true, width = w, height = h,
        healthReverse = false, healthOpacity = 1,
        power = { enabled = true, height = 7, position = "BOTTOM", reverse = false, opacity = 1 },
        border = { size = 1, color = "theme", customColor = { 0, 0, 0 }, classification = false },
        hover = { enabled = true, style = "highlight", color = "accent", customColor = { 1, 1, 1 }, alpha = 0.12 },
        tooltip = "always",                 -- always | ooc | never
        rangeAlpha = 0.45,
        oocFade = { enabled = false, alpha = 0.35 },
        texts = {
            left   = Text("name", 6, 0, "class"),
            right  = Text("hp", -6, 0, "white"),
            center = Text("none", 0, 0, "white"),
        },
        powerText = Text("none", -4, 0, "power", 10),
        portrait = { mode = "none", side = "LEFT", gap = 1 },
        raidMarker = Indicator(true, 18, "TOP", 0, 1),
        leader = Indicator(true, 14, "TOPLEFT", 8, 1),
        -- group role (shared icon styles, GUI.Colors); only shown in groups
        role = { enabled = false, size = 14, point = "TOPRIGHT", x = -10, y = 1,
                 style = "gravity", color = "role", tank = true, healer = true, dps = true, hideInCombat = false,
                 tankColor = { 0.23, 0.51, 0.96 }, healerColor = { 0.13, 0.79, 0.59 }, dpsColor = { 0.94, 0.39, 0.21 } },
        debuffs = Auras(false, 24, 8, "TOP", true),
        buffs = Auras(false, 22, 8, "BOTTOM", false),
        -- debuff type highlight (Elements.lua): off | all | mine (what you can dispel)
        dispel = { mode = "mine", overlay = "fill", alpha = 0.35, border = 2,
                   icon = Indicator(false, 16, "TOPRIGHT", -2, -2) },
        aliases = {},
    }
    for k, v in pairs(o or {}) do t[k] = v end
    return t
end

local playerDefaults = UnitDefaults(260, 44, {
    castbar = Castbar(260, 22),
    combat = { enabled = true, style = "blizzard", size = 18, point = "TOPRIGHT", x = -8, y = 1, color = { 1, 0.25, 0.25 } },
    resting = { enabled = true, style = "text", size = 13, point = "TOPLEFT", x = 26, y = 2, color = { 0.0, 0.643, 1.0 }, pulse = true },
    classPower = { enabled = true, height = 7, spacing = 2, position = "TOP", offset = 3, colorMode = "power", customColor = { 1, 0.8, 0.2 } },
    -- stance / form / stealth / aura as text (StanceText.lua)
    stanceText = {
        enabled = false, onlyCombat = false, hideNormal = true, normalText = "Normal",
        bracketStyle = "brackets", upper = true, shortNames = true,
        colorMode = "class", customColor = { 1, 1, 1 },  -- class | accent | custom
        size = 14, font = "", outline = "OUTLINE",       -- font "" / outline "global" = Global Settings
        point = "TOP", relPoint = "BOTTOM", x = 0, y = -4, -- anchored to the Player frame
        detached = false, strata = "MEDIUM",              -- detached: own Edit Mode mover
    },
})

local targetDefaults = UnitDefaults(260, 44, {
    castbar = Castbar(260, 22),
    texts = { left = Text("namelevel", 6, 0, "class"), right = Text("hpperc", -6, 0, "white"), center = Text("none", 0, 0, "white") },
    debuffs = Auras(true, 26, 16, "TOP", true),
})
targetDefaults.border.classification = true
targetDefaults.role.enabled = true      -- role of the targeted group member

local totDefaults = UnitDefaults(130, 26, {
    texts = { left = Text("name", 6, 0, "class", 11), right = Text("none", -6, 0, "white", 11), center = Text("none", 0, 0, "white", 11) },
})
totDefaults.power.enabled = false
totDefaults.dispel.mode = "off"
totDefaults.power.height = 4

-- Focus Target: same look as Target of Target. Off by default (no change for
-- existing profiles); Blizzard's focus frame shows its own target of focus.
local ftDefaults = U.DeepCopy(totDefaults)
ftDefaults.enabled = false

local focusDefaults = UnitDefaults(190, 34, {
    castbar = Castbar(240, 24),
    texts = { left = Text("name", 6, 0, "class"), right = Text("perc", -6, 0, "white"), center = Text("none", 0, 0, "white") },
    debuffs = Auras(true, 22, 8, "TOP", true),
})
focusDefaults.power.height = 5

local petDefaults = UnitDefaults(130, 26, {
    texts = { left = Text("name", 6, 0, "class", 11), right = Text("perc", -6, 0, "white", 11), center = Text("none", 0, 0, "white", 11) },
    castbar = Castbar(130, 14),
})
-- channel ticks (Castbar.lua): player castbar only
playerDefaults.castbar.ticks = true
playerDefaults.castbar.tickColor = { 1, 1, 1, 0.6 }
playerDefaults.castbar.tickWidth = 1                 -- pixels
petDefaults.power.height = 4
petDefaults.dispel.mode = "off"
petDefaults.castbar.enabled = false
petDefaults.castbar.name.size = 10
petDefaults.castbar.time.size = 10
focusDefaults.border.classification = true
focusDefaults.role.enabled = true

local bossDefaults = UnitDefaults(200, 34, {
    castbar = Castbar(200, 16),
    texts = { left = Text("name", 6, 0, "class", 11), right = Text("perc", -6, 0, "white", 11), center = Text("none", 0, 0, "white", 11) },
    debuffs = Auras(true, 24, 6, "LEFT", true),      -- your debuffs, left of the frame
    buffs = Auras(true, 20, 4, "RIGHT", false),      -- the boss's buffs, right of the frame
})
bossDefaults.enabled = true
bossDefaults.debuffs.growth = "LEFT"
bossDefaults.power.height = 5
bossDefaults.role.enabled = false
bossDefaults.leader.enabled = false
bossDefaults.dispel.mode = "off"
bossDefaults.growth = "DOWN"               -- DOWN | UP
bossDefaults.spacing = 12                  -- between a castbar and the next frame
bossDefaults.castbar.gap = 3               -- castbar below its frame
bossDefaults.castbar.name.size = 10
bossDefaults.castbar.time.size = 10

-- Arena: like boss frames plus spec icon, PvP trinket and the arena prep
-- (specializations before the gates open). Off by default: Blizzard's arena
-- frames (or another arena addon) stay untouched until it is turned on.
local arenaDefaults = UnitDefaults(180, 34, {
    castbar = Castbar(180, 16),
    texts = { left = Text("name", 6, 0, "class", 11), right = Text("perc", -6, 0, "white", 11), center = Text("none", 0, 0, "white", 11) },
    debuffs = Auras(true, 22, 4, "LEFT", false),     -- all debuffs on them (your team's crowd control too)
    buffs = Auras(false, 20, 4, "RIGHT", false),
})
arenaDefaults.enabled = false
arenaDefaults.debuffs.growth = "LEFT"
arenaDefaults.power.height = 5
arenaDefaults.role.enabled = false
arenaDefaults.leader.enabled = false
arenaDefaults.dispel.mode = "off"
arenaDefaults.growth = "DOWN"
arenaDefaults.spacing = 12
arenaDefaults.castbar.gap = 3
arenaDefaults.castbar.name.size = 10
arenaDefaults.castbar.time.size = 10
-- icons beside the frame (Arena.lua); auras on the same side move outwards
arenaDefaults.specIcon = { enabled = true, side = "LEFT", gap = 2, classFallback = true }
arenaDefaults.trinket = { enabled = true, side = "RIGHT", gap = 2 }
arenaDefaults.prep = { enabled = true, size = 11 }   -- spec name before the gates open

local UF = GUI:NewModule("UnitFrames", {
    label = "Unit Frames",
    desc  = "Player, Target, Target of Target, Focus, Focus Target, Pet, Boss and Arena frames with castbars.",
    order = 10,
    defaults = {
        -- health color modes + colors are shared with Party & Raid (GUI.Colors)
        healthColorMode    = GUI.Colors.HEALTH_DEFAULTS.mode,     -- class | dark | darkgrey | custom
        customHealthColor  = GUI.Utils.DeepCopy(GUI.Colors.HEALTH_DEFAULTS.custom),
        darkHealthColor    = GUI.Utils.DeepCopy(GUI.Colors.HEALTH_DEFAULTS.dark),
        missingHealthColor = GUI.Utils.DeepCopy(GUI.Colors.HEALTH_DEFAULTS.missing),
        smooth             = true,
        -- bars & font of the unit frames (own style of Frame Style > Bars & Font):
        -- "" = theme statusbar / theme font, "global" = theme outline
        barTexture         = "",
        font               = "",
        fontOutline        = "global",
        -- "Dead" / "Offline" / "Ghost" inside health texts: auto = only when
        -- the frame has no text slot showing the status | always | never
        healthStatus       = "auto",
        -- legacy (read by the Frame Style migration only): debuff type highlight
        -- look of the Party & Raid party frames on every unit frame
        dispelLikeGroup    = true,
        -- shield / heal absorb / incoming heals / max health reduction / absorb bars:
        -- the shared schema of Party & Raid and Nameplates (Core\Absorbs.lua),
        -- one table for all unit frames. Older profiles stored flat keys
        -- (absorbs = true, absorbColor, ...): UF:AbsorbCfg converts them.
        absorbs            = GUI.Absorbs.Defaults(),
        classificationColors = {
            elite = { 1, 0.78, 0.2 }, rare = { 0.75, 0.8, 1 }, boss = { 1, 0.3, 0.3 },
        },
        units = {
            player = playerDefaults,
            target = targetDefaults,
            targettarget = totDefaults,
            focus = focusDefaults,
            focustarget = ftDefaults,
            pet = petDefaults,
            boss = bossDefaults,
            arena = arenaDefaults,
        },
        focusSound = { enabled = true, sound = "Gravity: Focus", channel = "Master", onlyInterruptible = false },
    },
})

UF.UNITS = UNITS
UF.INFO = INFO
UF.BOSS_UNITS = BOSS_UNITS
UF.IS_BOSS = IS_BOSS
UF.ARENA_UNITS = ARENA_UNITS
UF.IS_ARENA = IS_ARENA
UF.ARENA_SUPPORTED = ARENA_SUPPORTED
UF.GROUPS = GROUPS
UF.GROUP_KEYS = GROUP_KEYS
UF.GROUP_OF = GROUP_OF
UF.groupHolders = {} -- group key -> mover holder
UF.CASTBAR_POS = CASTBAR_POS
UF.ALIAS_SUGGESTIONS = ALIAS_SUGGESTIONS
UF.frames = {}       -- unit -> oUF frame
UF.castbars = {}     -- unit -> castbar

-- Text presets (oUF tag strings, see Tags.lua). Secret values are only ever
-- combined by oUF through SetFormattedText, never in Lua.
UF.TEXTS = {
    none       = { text = "None",                tag = "" },
    name       = { text = "Name",                tag = "[gui:name]" },
    namelevel  = { text = "Level + Name",        tag = "[gui:level] [gui:name]" },
    level      = { text = "Level",               tag = "[gui:level]" },
    hp         = { text = "Health",              tag = "[gui:hp]" },
    perc       = { text = "Health %",            tag = "[gui:perhp]" },
    hpperc     = { text = "Health | %",          tag = "[gui:hp] | [gui:perhp]" },
    perchp     = { text = "% | Health",          tag = "[gui:perhp] | [gui:hp]" },
    hpmax      = { text = "Health / Max",        tag = "[gui:hp] / [gui:maxhp]" },
    deficit    = { text = "Missing health",      tag = "[gui:missinghp]" },
    power      = { text = "Power",               tag = "[gui:power]" },
    powerperc  = { text = "Power %",             tag = "[gui:perpp]" },
    powermax   = { text = "Power / Max",         tag = "[gui:power] / [gui:maxpower]" },
    status     = { text = "Status (Dead, AFK…)", tag = "[gui:status]" },
    classif    = { text = "Classification",      tag = "[gui:classification]" },
}
UF.TEXT_ORDER = { "none", "name", "namelevel", "level", "hp", "perc", "hpperc", "perchp", "hpmax",
                  "deficit", "power", "powerperc", "powermax", "status", "classif" }

function UF:UnitDB(unit)
    local units = self.db.units
    return units[unit] or (GROUP_OF[unit] and units[GROUP_OF[unit]]) or nil
end

-------------------------------------------------------------------------------
-- Frame Style (Core\FrameStyle.lua): global look or the frame's own values
--   UF:Look(cat, unit)  health / absorbs / bars (module wide), range / dispel /
--                       role (per frame; boss1..5 / arena1..5 share one)
-------------------------------------------------------------------------------
local FS = GUI.FrameStyle
local OWN_TABLE = { dispel = "dispel", role = "role" }

function UF:StyleKey(unit)
    return GROUP_OF[unit] or unit
end

function UF:Look(cat, unit)
    local id = unit and ("uf." .. self:StyleKey(unit)) or "uf"
    if FS:IsOwn(id, cat) then
        if cat == "absorbs" then return self:AbsorbCfg() end
        local udb = unit and self:UnitDB(unit)
        if udb and OWN_TABLE[cat] then return udb[OWN_TABLE[cat]] end
        local v = FS:OwnView(id, cat)
        if v then return v end
    end
    return FS:Global(cat)
end

-- the absorb settings the unit frames show
function UF:Absorbs()
    return self:Look("absorbs")
end

-- out of range opacity of a frame
function UF:RangeAlpha(unit)
    local t = self:Look("range", unit)
    return tonumber(t and t.alpha) or 0.45
end

-- the absorb table (shared schema). Converts the flat keys of older
-- profiles / imports once (values kept), fills missing keys.
local LEGACY_ABSORB = {
    { "absorbColor", "shield", "color" }, { "absorbAlpha", "shield", "alpha" },
    { "absorbOvershield", "shield", "overshield" },
    { "healAbsorbs", "healAbsorb", "enabled" }, { "healAbsorbColor", "healAbsorb", "color" },
    { "healAbsorbAlpha", "healAbsorb", "alpha" },
    { "maxHealthLoss", "maxHealthLoss", "enabled" }, { "maxHealthLossColor", "maxHealthLoss", "color" },
    { "maxHealthLossAlpha", "maxHealthLoss", "alpha" },
}
function UF:AbsorbCfg()
    local db = self.db
    local t = db.absorbs
    if type(t) ~= "table" then
        local on = t
        t = GUI.Absorbs.Defaults()
        if on == false then t.shield.enabled = false end
        db.absorbs = t
    end
    GUI.Absorbs.Fill(t)
    for _, m in ipairs(LEGACY_ABSORB) do
        local v = db[m[1]]
        if v ~= nil then
            if type(v) == "table" then v = U.DeepCopy(v) end
            t[m[2]][m[3]] = v
            db[m[1]] = nil
        end
    end
    return t
end

-------------------------------------------------------------------------------
-- Aliases: extra global names pointing at our frames
-------------------------------------------------------------------------------
UF.aliasState = {}   -- [aliasName] = "ok" | "taken"

function UF:ApplyAliases(unit)
    local frame = self.frames[unit]
    if not frame then return end
    for _, name in ipairs(self:UnitDB(unit).aliases) do
        name = U.Trim(name)
        if name ~= "" then
            local existing = _G[name]
            if existing == nil or existing == frame then
                _G[name] = frame
                self.aliasState[name] = "ok"
            else
                self.aliasState[name] = "taken"
            end
        end
    end
end

function UF:RemoveAlias(unit, name)
    if _G[name] and _G[name] == self.frames[unit] then
        _G[name] = nil
    end
    self.aliasState[name] = nil
end

function UF:SetAliases(unit, list)
    local udb = self:UnitDB(unit)
    local keep = {}
    for _, n in ipairs(list) do keep[n] = true end
    for _, old in ipairs(udb.aliases) do
        if not keep[old] then self:RemoveAlias(unit, old) end
    end
    udb.aliases = list
    self:ApplyAliases(unit)
end

-------------------------------------------------------------------------------
-- Settings migration (dev builds): unit sections from the first M1 test build
-- used a flat schema (power = true, leftText = ...). Reset those to defaults.
-------------------------------------------------------------------------------
function UF:OnInitialize()
    local defaults = GUI.defaults.profile.unitframes.units
    for _, unit in ipairs(SETTING_KEYS) do
        local udb = self.db.units[unit]
        if type(udb) ~= "table" or type(udb.power) ~= "table" or type(udb.texts) ~= "table" then
            local aliases = type(udb) == "table" and udb.aliases or nil
            self.db.units[unit] = U.DeepCopy(defaults[unit])
            if aliases then self.db.units[unit].aliases = aliases end
        end
    end
    self.db.classColoredNames = nil
    -- boss frames of the first 5.08 test builds were off by default: on once
    local boss = self.db.units.boss
    if type(boss) == "table" and not boss.defaultOn then
        boss.defaultOn = true
        boss.enabled = true
    end
    self:AbsorbCfg()
end

-------------------------------------------------------------------------------
-- Spawning
-------------------------------------------------------------------------------
local styleRegistered = false

function UF:Spawn()
    local oUF = GUI.oUF
    if not styleRegistered then
        oUF:RegisterStyle("GravityUI", function(frame, unit) UF:Style(frame, unit) end)
        styleRegistered = true
    end
    oUF:SetActiveStyle("GravityUI")

    for _, unit in ipairs(UNITS) do
        local udb = self:UnitDB(unit)
        if udb.enabled and not self.frames[unit] then
            local info = INFO[unit]
            local holder = GUI:CreateMover("UF_" .. unit, info.label .. " Frame", udb.width, udb.height, info.pos)
            local frame = oUF:Spawn(unit, info.name)
            frame:SetPoint("CENTER", holder, "CENTER")
            -- WoW Forever: no vehicle swap for the player / pet frame. The
            -- client briefly reports a vehicle UI around loading screens /
            -- flight paths; the secure unit swap then left the frame on the
            -- (gone) "vehicle" unit: empty bars and texts until a reload.
            if GUI.isForever and (unit == "player" or unit == "pet") then
                frame:SetAttribute("toggleForVehicle", false)
            end
            frame.guiUnit = unit
            self.frames[unit] = frame
            self:ApplyAliases(unit)
            if self.EditTabs then GUI:SetMoverSettings("UF_" .. unit, self:EditTabs(unit)) end
            -- migrate the old "attach to frame" castbar option to an Edit Mode anchor
            local cdb = udb.castbar
            if cdb and cdb.attach ~= nil then
                if cdb.attach then
                    GUI:AttachMover("Castbar_" .. unit, "UF_" .. unit, "TOP", "BOTTOM", 0, -(cdb.attachOffset or 4) * GUI:Pixel(UIParent), true)
                end
                cdb.attach, cdb.attachOffset = nil, nil
            end
        end
    end
    for _, key in ipairs(GROUP_KEYS) do self:SpawnGroup(key, oUF) end
    self:UpdateOOCFade()
end

-------------------------------------------------------------------------------
-- Stacked groups (boss / arena): five oUF buttons in one mover, castbars
-- below each frame. oUF disables Blizzard's boss / arena frames when the
-- first button of the group is spawned - i.e. only while ours are enabled.
-------------------------------------------------------------------------------
function UF:SpawnGroup(key, oUF)
    local g = GROUPS[key]
    if not g or g.supported == false then return end
    local udb = self.db.units[key]
    if not udb or not udb.enabled or self.groupHolders[key] then return end
    local holder = GUI:CreateMover(g.mover, g.label, udb.width, udb.height * #g.units, INFO[key].pos)
    self.groupHolders[key] = holder
    if key == "boss" then self.bossHolder = holder end
    for _, unit in ipairs(g.units) do
        local frame = oUF:Spawn(unit, INFO[unit].name)
        frame.guiUnit = unit
        self.frames[unit] = frame
    end
    if self.EditTabs then GUI:SetMoverSettings(g.mover, self:EditTabs(key)) end
    if key == "arena" and self.ArenaSpawned then self:ArenaSpawned() end
    self:LayoutGroup(key)
end

function UF:SpawnBoss(oUF)
    self:SpawnGroup("boss", oUF)
end

-- room below each frame for its castbar
function UF:GroupCastExtra(key)
    local cb = self.db.units[key].castbar
    if cb and cb.enabled then return (tonumber(cb.gap) or 3) + cb.height end
    return 0
end

function UF:BossCastExtra()
    return self:GroupCastExtra("boss")
end

function UF:LayoutGroup(key)
    local g = GROUPS[key]
    local holder = self.groupHolders[key]
    if not g or not holder or InCombatLockdown() then return end
    local udb = self.db.units[key]
    local extra = self:GroupCastExtra(key)
    local sp = tonumber(udb.spacing) or 0
    local step = udb.height + extra + sp
    local count = #g.units
    GUI:SetMoverSize(g.mover, udb.width, step * count - sp)
    local up = udb.growth == "UP"
    for i, unit in ipairs(g.units) do
        local frame = self.frames[unit]
        if frame then
            frame:ClearAllPoints()
            if up then
                frame:SetPoint("BOTTOM", holder, "BOTTOM", 0, extra + (i - 1) * step)
            else
                frame:SetPoint("TOP", holder, "TOP", 0, -(i - 1) * step)
            end
        end
    end
end

function UF:LayoutBoss()
    self:LayoutGroup("boss")
end

function UF:OnEnable()
    -- PLAYER_REGEN_DISABLED fires before the lockdown starts (InCombatLockdown
    -- is still false there): combat state comes from the events
    self.inCombat = InCombatLockdown() and true or false
    GUI:RunOOC(function() UF:Spawn() end, "uf-spawn")
    self:EnableFocusSound()
    GUI:On("THEME_CHANGED", self, function() UF:RefreshAll() end)
    -- global Frame Style changes (and own / global switches)
    GUI:On("FRAMESTYLE_CHANGED", self, function() UF:RefreshAll() end)
    GUI:On("UNLOCK_CHANGED", self, function(_, _, unlocked) UF:SetTestMode(unlocked) end)
    self:RegisterEvent("PLAYER_REGEN_DISABLED", function() UF.inCombat = true; UF:UpdateOOCFade(); UF:UpdateRoleCombat() end)
    self:RegisterEvent("PLAYER_REGEN_ENABLED", function() UF.inCombat = false; UF:UpdateOOCFade(); UF:UpdateRoleCombat() end)
    self:RegisterEvent("PLAYER_TARGET_CHANGED", function() UF:UpdateOOCFade() end)
    if GUI.isForever then self:ForeverSelfHeal() end
end

-------------------------------------------------------------------------------
-- WoW Forever: self-heal of the player / pet frame. Should the frame ever
-- sit on another unit than its own (a vehicle swap that never came back),
-- the unit attribute is set again (out of combat) - oUF then re-resolves the
-- unit and runs a full update. After a dual spec switch every frame gets one
-- full update.
-------------------------------------------------------------------------------
local HEAL_UNITS = { "player", "pet" }

function UF:HealUnits()
    if self.testMode then return end   -- test mode puts "player" on the pet frame on purpose
    for _, unit in ipairs(HEAL_UNITS) do
        local frame = self.frames[unit]
        local cur = frame and frame.__unit
        if cur and cur ~= unit then
            GUI:RunOOC(function()
                if UF.testMode or frame.__unit == unit then return end
                frame:SetAttribute("unit", unit)
                frame:UpdateAllElements("GUI_Heal")
            end, "uf-heal-" .. unit)
        end
    end
end

function UF:ForeverSelfHeal()
    if self.healHooked then return end
    self.healHooked = true
    local function Soon() C_Timer.After(0.5, function() if UF:IsEnabled() then UF:HealUnits() end end) end
    local owner = {}
    for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_CONTROL_GAINED", "PLAYER_REGEN_ENABLED" }) do
        GUI:RegisterEvent(ev, owner, Soon)
    end
    GUI:RegisterUnitEvent("UNIT_EXITED_VEHICLE", owner, Soon, "player")
    if GUI.Compat and GUI.Compat.OnTalentSwapDone then
        GUI.Compat.OnTalentSwapDone(function()
            if not UF:IsEnabled() then return end
            UF:HealUnits()
            for _, frame in pairs(UF.frames) do
                if frame.UpdateAllElements then frame:UpdateAllElements("GUI_TalentSwap") end
            end
        end)
    end
end

function UF:OnProfileChanged()
    self:OnInitialize()
    -- aliases of the old profile: drop the ones pointing at our frames
    for name in pairs(self.aliasState) do
        for _, frame in pairs(self.frames) do
            if _G[name] == frame then _G[name] = nil end
        end
        self.aliasState[name] = nil
    end
    local needReload = false
    for _, unit in ipairs(UNITS) do
        if self.frames[unit] then
            if not self:UnitDB(unit).enabled then needReload = true end
            self:ApplyAliases(unit)
            self:QueueAuraRebuild(unit)
        end
    end
    for _, key in ipairs(GROUP_KEYS) do
        if self.groupHolders[key] then
            if not self.db.units[key].enabled then needReload = true end
            self:QueueAuraRebuild(key)
        end
    end
    -- units enabled in the new profile
    GUI:RunOOC(function() UF:Spawn() end, "uf-spawn")
    self:RefreshAll()
    if needReload then GUI:RequestReload() end
end

-------------------------------------------------------------------------------
-- Out-of-combat fade (player frame)
-------------------------------------------------------------------------------
function UF:UpdateOOCFade()
    local frame = self.frames.player
    if not frame then return end
    local cfg = self:UnitDB("player").oocFade
    if cfg.enabled and not self.inCombat and not UnitExists("target") and not self.testMode then
        frame:SetAlpha(cfg.alpha)
    else
        frame:SetAlpha(1)
    end
end

-------------------------------------------------------------------------------
-- Test mode: show target / ToT / focus / focus target / boss / arena with
-- the player as unit (preview), plus fake casts on every castbar. Turned on
-- together with unlock mode.
-------------------------------------------------------------------------------
local TEST_UNITS = { "target", "targettarget", "focus", "focustarget", "pet" }
for _, u in ipairs(BOSS_UNITS) do TEST_UNITS[#TEST_UNITS + 1] = u end
if ARENA_SUPPORTED then
    for _, u in ipairs(ARENA_UNITS) do TEST_UNITS[#TEST_UNITS + 1] = u end
end

function UF:SetTestMode(on)
    on = on and true or false
    if on == (self.testMode or false) then return end
    if InCombatLockdown() then return end
    self.testMode = on
    for _, unit in ipairs(TEST_UNITS) do
        local frame = self.frames[unit]
        if frame then
            if on then
                UnregisterUnitWatch(frame)
                frame:SetAttribute("unit", "player")
                frame:Show()
            else
                frame:SetAttribute("unit", unit)
                RegisterUnitWatch(frame)
            end
            frame:UpdateAllElements("GUI_TestMode")
        end
    end
    for unit, cb in pairs(self.castbars) do
        if on then self:ShowTestCast(cb, unit) else self:HideTestCast(cb, unit) end
    end
    if self.UpdateStanceText then self:UpdateStanceText() end
    self:UpdateOOCFade()
end

-------------------------------------------------------------------------------
-- Copy settings between frames (e.g. Target like Player, ToT like Focus).
-- Unit-specific things (enabled, aliases, positions) stay untouched; only keys
-- both frames have are copied. Values are written in place so open option
-- pages keep working.
-------------------------------------------------------------------------------
local COPY_SKIP = { enabled = true, aliases = true }

local function CopyInto(dst, src)
    for k, v in pairs(src) do
        if dst[k] ~= nil then
            if type(v) == "table" and type(dst[k]) == "table" then
                CopyInto(dst[k], v)
            else
                dst[k] = U.DeepCopy(v)
            end
        end
    end
end

local function StructureKey(udb)
    local function aura(a) return a and table.concat({ tostring(a.enabled), tostring(a.onlyPlayer), a.size, a.max, a.perRow, a.rowGrow, a.anchor, a.growth, a.spacing, tostring(a.duration), a.durationSize, a.stackSize, tostring(a.durationFormat), tostring(a.durationPoint), tostring(a.stackPoint) }, ",") or "" end
    return table.concat({ udb.portrait.mode, aura(udb.debuffs), aura(udb.buffs), udb.resting and udb.resting.style or "" }, "|")
end

function UF:CopyUnitSettings(from, to)
    if from == to then return end
    local src, dst = self:UnitDB(from), self:UnitDB(to)
    local before = StructureKey(dst)
    for k, v in pairs(src) do
        if not COPY_SKIP[k] and dst[k] ~= nil then
            if type(v) == "table" and type(dst[k]) == "table" then
                CopyInto(dst[k], v)
            else
                dst[k] = U.DeepCopy(v)
            end
        end
    end
    self:Refresh(to)
    -- auras / portrait / resting style are rebuilt live as well
    if StructureKey(dst) ~= before then self:QueueAuraRebuild(to) end
end

-------------------------------------------------------------------------------
-- Live refresh after option changes
-------------------------------------------------------------------------------
function UF:Refresh(unit)
    local grp = GROUPS[unit]
    if grp then
        for _, u in ipairs(grp.units) do self:Refresh(u) end
        GUI:RunOOC(function() UF:LayoutGroup(unit) end, "uf-" .. unit .. "-layout")
        return
    end
    local frame = self.frames[unit]
    if not frame then return end
    GUI:NotifySettingsChanged()
    GUI:RunOOC(function()
        UF:Layout(frame, unit)
        if UF.castbars[unit] then UF:LayoutCastbar(UF.castbars[unit], unit) end
        frame:UpdateAllElements("GUI_Refresh")
        -- after the element update: a real-cast check would hide the preview
        if UF.testMode and UF.castbars[unit] then UF:ShowTestCast(UF.castbars[unit], unit) end
        if unit == "player" then UF:UpdateOOCFade() end
    end, "uf-refresh-" .. unit)
end

function UF:RefreshAll()
    for _, unit in ipairs(UNITS) do self:Refresh(unit) end
    for _, key in ipairs(GROUP_KEYS) do self:Refresh(key) end
end
