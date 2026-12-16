-------------------------------------------------------------------------------
-- GravityUI - Nameplates (module core)
--
-- Nameplates are built on the embedded oUF (oUF:SpawnNamePlates): one oUF
-- frame per Blizzard nameplate, re-used for whatever unit the plate shows.
-- oUF blocks Blizzard's own plate frame, keeps widgets / soft-target icons
-- alive and drives the secret-safe elements (health with heal prediction,
-- castbar on duration objects, aura containers, raid marker). Look, colors,
-- threat, highlights and the plate type rules are ours.
--
-- Plate types: enemyNPC | enemyPlayer | friendlyNPC | friendlyPlayer |
-- personal. Every plate re-applies its layout when it gets a unit of another
-- type or when a setting changed (generation counter).
--
-- Files:
--   Nameplates.lua  defaults, DB accessors, plate registry, type rules,
--                   target / focus / mouseover, alpha + scale, CVars, size
--   Style.lua       oUF style (frame construction) + per-type layout
--   Colors.lua      health colors, threat, execute range, quest mobs
--   Castbar.lua     castbar callbacks (interrupt state, kick tint, target)
--   Auras.lua       aura containers (debuffs / buffs / crowd control)
--   Options.lua     options page
--
-- Rules: no fields on Blizzard frames (weak side tables only), no Lua
-- comparisons / arithmetic on values that may be secret (issecretvalue or
-- type() guards; secret values only go into widget setters), protected work
-- (nameplate size, CVars) through GUI:RunOOC.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local T = GUI.Theme

local issecretvalue = issecretvalue or function() return false end
local type, pairs, ipairs = type, pairs, ipairs

-------------------------------------------------------------------------------
-- Constants
-------------------------------------------------------------------------------
local TYPES = { "enemyNPC", "enemyPlayer", "friendlyNPC", "friendlyPlayer", "personal" }
local TYPE_LABEL = {
    enemyNPC = "Enemy NPCs", enemyPlayer = "Enemy Players",
    friendlyNPC = "Friendly NPCs", friendlyPlayer = "Friendly Players",
    personal = "Personal Resource",
}

-------------------------------------------------------------------------------
-- Defaults
-------------------------------------------------------------------------------
local function Text(show, size, position, x, y, color)
    return { show = show, size = size, position = position, x = x or 0, y = y or 0,
             color = color or "white", customColor = { 1, 1, 1 }, widthPct = 100,
             font = "", outline = "global" }   -- "" / "global" = module font / outline
end

local function TypeDefaults(o)
    local t = {
        show        = true,
        nameOnly    = false,
        width       = 160,
        height      = 12,
        scale       = 1,
        healthColor = "reaction",              -- reaction | class | custom
        customColor = { 0.3, 0.8, 0.35 },
        mobColors   = false,                   -- boss / mini-boss / caster colors (NPCs)
        threat      = false,
        castbar     = true,
        icons       = true,                    -- raid marker / classification / quest
    -- raid marker place of this plate type: "global" = Icons tab, else a side
    -- with its own offsets (e.g. above the name of friendly players)
    markerPos   = "global", markerX = 0, markerY = 2,
    markerSize  = 0,                       -- 0 = size of the Icons tab
        auras       = { debuffs = true, buffs = true, cc = true },
        name        = Text(true, 11, "TOP", 0, 3, "white"),
        health      = Text(true, 10, "RIGHT", -3, 0, "white"),
        level       = Text(false, 10, "LEFT", 3, 0, "white"),
        healthFormat = "percent",              -- see NP.HEALTH_FORMATS
        healthDecimals = false,
        minorScale  = 1,                       -- minor / trivial mobs (enemy NPCs)
    }
    for k, v in pairs(o or {}) do t[k] = v end
    return t
end

local enemyNPC = TypeDefaults({ mobColors = true, threat = true })
local enemyPlayer = TypeDefaults({ healthColor = "class" })
local friendlyNPC = TypeDefaults({ width = 120, height = 8, castbar = false,
    auras = { debuffs = false, buffs = false, cc = false } })
friendlyNPC.health.show = false
local friendlyPlayer = TypeDefaults({ width = 120, height = 8, healthColor = "class", nameOnly = true,
    castbar = false, auras = { debuffs = false, buffs = false, cc = false } })
friendlyPlayer.name.color = "class"
friendlyPlayer.health.show = false
local personal = TypeDefaults({ width = 180, height = 10, healthColor = "class", castbar = false, icons = false,
    auras = { debuffs = false, buffs = false, cc = false } })
personal.name.show = false
personal.power = { show = true, height = 5 }

local DEFAULTS = {
    font        = "",                          -- "" = global theme font
    fontOutline = "OUTLINE",
    texture     = "",                          -- "" = theme statusbar
    bgColor     = { 0.06, 0.06, 0.07 },
    bgAlpha     = 0.85,
    border      = { size = 1, color = { 0, 0, 0 },
                    style = "pixel",          -- pixel | texture (LibSharedMedia border)
                    texture = "", edgeSize = 8, shadow = false },
    smooth      = true,
    -- absorbs: the shared schema of Party & Raid / Unit Frames (Core\Absorbs.lua);
    -- older profiles stored { show, color, alpha } (converted in OnInitialize)
    absorbs     = (function()
        local t = GUI.Absorbs.Defaults()
        t.shield.mode = "full"   -- plates: the whole shield, shrinking with every hit
        return t
    end)(),
    offsetY     = 0,
    types = {
        enemyNPC = enemyNPC, enemyPlayer = enemyPlayer,
        friendlyNPC = friendlyNPC, friendlyPlayer = friendlyPlayer,
        personal = personal,
    },
    highlight = {
        target = {
            scale = 1.15,
            border = true, borderColor = { 1, 1, 1 }, borderSize = 1,
            glow = true, glowColor = { 0.0, 0.643, 1.0 }, glowAlpha = 0.65,
            arrows = false, arrowColor = { 1, 1, 1 }, arrowSize = 14,
            wash = false, washColor = { 1, 1, 1 }, washAlpha = 0.12,
            overlay = { enabled = false, texture = "", color = { 1, 1, 1 }, alpha = 0.25 },
        },
        focus = {
            border = false, borderColor = { 1, 0.78, 0.2 },
            glow = false, glowColor = { 1, 0.78, 0.2 }, glowAlpha = 0.6,
            overlay = { enabled = false, texture = "stripes", color = { 1, 1, 1 }, alpha = 0.35 },
        },
        mouseover = { enabled = true, color = { 1, 1, 1 }, alpha = 0.15, texture = "" },
    },
    alpha = {
        nonTarget = 0.6,                       -- 1 = off
        keepFocus = true,
        casting   = true,                      -- casting plates stay at full alpha
        ooc       = 1,                         -- enemy NPCs that are not fighting; 1 = off
        range     = { enabled = false, alpha = 0.5, spell = 0 },   -- spell 0 = class default
    },
    classPower = { enabled = false, height = 4, spacing = 2, position = "BOTTOM", offset = 2 },
    icons = {
        raidMarker     = { enabled = true, size = 20, point = "LEFT", x = -4, y = 0 },
        classification = { enabled = true, size = 14, point = "TOPLEFT", x = -2, y = 2 },
        quest          = { enabled = true, size = 16, point = "RIGHT", x = 4, y = 0 },
    },
    castbar = {
        height   = 10,
        gap      = 2,
        texture  = "",
        bgColor  = { 0.06, 0.06, 0.07 },
        bgAlpha  = 0.85,
        colors = {
            interruptible    = { 1.0, 0.72, 0.2 },
            notInterruptible = { 0.55, 0.56, 0.6 },
            kicked           = { 0.95, 0.25, 0.25 },
            kickOnCD         = { 0.62, 0.38, 0.85 },
            important        = { 1.0, 0.3, 0.3 },
        },
        kickTint       = true,                 -- other color while your interrupt is on cooldown
        importantColor = false,
        importantGlow  = true,
        importantGlowColor = { 1, 0.25, 0.25 },
        shield         = true,
        showInterrupter = true,
        holdTime       = 1.0,
        kickTick       = { enabled = true, color = { 1, 1, 1 }, width = 2 },   -- where your interrupt gets ready
        combineTarget  = false,                -- "Spell > Target" in one line
        lockStripes    = false,                -- stripes over uninterruptible casts
        inFront        = false,                -- castbars above neighbouring plates
        castScale      = 1,                    -- plate scale while casting
        icon   = { show = true, side = "LEFT", large = true },
        name   = Text(true, 9, "LEFT", 3, 0, "white"),
        timer  = Text(true, 9, "RIGHT", -3, 0, "white"),
        target = Text(true, 9, "BELOW", 0, -2, "class"),
    },
    auras = {
        tooltips = false,
        cropIcons = true,
        debuffs = { enabled = true, filter = "blizzard", size = 22, max = 6, spacing = 2,
                    anchor = "TOP", growth = "CENTER", x = 0, y = 3, typeBorder = false,
                    include = {}, exclude = {} },      -- include: { { id =, any = bool } }, exclude: { id }
        buffs   = { enabled = true, filter = "important", size = 20, max = 4, spacing = 2,
                    anchor = "LEFT", growth = "CENTER", x = -4, y = 0, stealable = true,
                    include = {}, exclude = {} },
        cc      = { enabled = true, size = 24, max = 2, spacing = 2,
                    anchor = "RIGHT", growth = "CENTER", x = 4, y = 0,
                    include = {}, exclude = {} },
        duration = { show = true, size = 10, color = { 1, 1, 1 }, font = "", outline = "global", format = "number",
                     point = "CENTER", x = 0, y = 0 },
        stacks   = { show = true, size = 10, color = { 1, 1, 1 }, font = "", outline = "global",
                     point = "BOTTOMRIGHT", x = 1, y = 0 },
        tracking = { groups = {}, nextId = 1 },   -- custom tracking groups (NP.TrackGroupDefaults)
    },
    colors = {
        ownReaction = false,                   -- false = shared reaction colors (Global Settings)
        hostile     = { 0.8, 0.14, 0.14 },
        unfriendly  = { 0.85, 0.42, 0.15 },
        neutral     = { 0.85, 0.75, 0.2 },
        friendly    = { 0.3, 0.8, 0.35 },
        tapped      = { enabled = true, own = false, color = { 0.5, 0.5, 0.5 } },
        mobTypes    = { boss = { 0.75, 0.25, 0.95 }, miniboss = { 0.93, 0.59, 0.12 }, caster = { 0.25, 0.55, 0.95 } },
        target      = { enabled = false, color = { 0.46, 0.89, 0.58 } },
        focus       = { enabled = true, color = { 0.05, 0.82, 0.62 } },
        quest       = { enabled = false, color = { 0.2, 0.85, 0.45 } },
        execute     = { enabled = false, percent = 20, color = { 1, 0.15, 0.15 } },
        trash       = { enabled = false, color = { 0.65, 0.55, 0.45 }, dungeonOnly = false },
        byDebuff    = { enabled = false, onlyMine = true, entries = {} },   -- entries: { spell =, color =, class = "" }
        darkenOOC   = false,
    },
    threat = {
        enabled = true,
        where   = "instances",                 -- instances | group | always
        role    = "auto",                      -- auto | tank | dps
        tank = {
            aggro = { 0.2, 0.75, 0.4 }, aggroEnabled = false,
            losing = { 0.95, 0.75, 0.2 },
            noAggro = { 1.0, 0.25, 0.2 },
            offTank = { 0.2, 0.6, 0.9 }, offTankEnabled = true,
        },
        dps = {
            aggro = { 1.0, 0.25, 0.2 },
            near = { 0.95, 0.6, 0.2 },
            safe = { 0.35, 0.75, 0.35 }, safeEnabled = false,
        },
    },
    click = {
        width = 0,                             -- 0 = wider enemy bar + 20
        height = 0,                            -- 0 = castbar room + bar + name above it
        center = false,                        -- a set height grows above and below the bars
        friendlyClickThrough = false,
        enemyClickThrough = false,
    },
    cvars = {
        manage        = true,
        stackEnemy    = true,
        stackFriendly = false,
        overlapV      = 1.1,
        overlapH      = 0.8,
        maxDistance   = 60,
        occludedAlpha = 1,      -- 1 = off (the game also counts plates below ledges / behind props as hidden)
        clampTarget   = true,
        showAll       = true,
        enemyVisibility    = "always",         -- always | combat
        friendlyVisibility = "always",         -- always | ooc | hidden
        friendlyNPCs  = "keep",                -- keep | show | hide
        enemyMinions  = "keep",
        npcNames      = "keep",                -- keep | show | hide  (CVar UnitNameNPC)
        personal      = "keep",
    },
}

local NP = GUI:NewModule("Nameplates", {
    label    = "Nameplates",
    desc     = "Enemy and friendly nameplates: health, castbars, auras, threat colors and highlights.",
    order    = 35,
    key      = "nameplates",
    defaults = DEFAULTS,
})

NP.TYPES = TYPES
NP.TYPE_LABEL = TYPE_LABEL
NP.gen = 1                -- layout generation; bumped by every setting change
NP.plates = {}            -- [oUF frame] = true
NP.byUnit = {}            -- [nameplateN] = oUF frame
NP.byBase = setmetatable({}, { __mode = "kv" })   -- [Blizzard base plate] = oUF frame (lookup only)

-------------------------------------------------------------------------------
-- Per-frame state (never written onto frames)
-------------------------------------------------------------------------------
local frameData = U.WeakTable()
function NP:FD(frame)
    local d = frameData[frame]
    if not d then
        d = {}
        frameData[frame] = d
    end
    return d
end

-------------------------------------------------------------------------------
-- Secret-safe helpers
-------------------------------------------------------------------------------
NP.issecretvalue = issecretvalue

-- plain value or nil (secret values are never handed back to Lua logic)
function NP.Plain(v)
    if issecretvalue(v) then return nil end
    return v
end

function NP.SafeCall(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or issecretvalue(v) then return nil end
    return v
end

-- the player knows this spell (plain answers only)
function NP.KnownSpell(id)
    if type(id) ~= "number" or id <= 0 then return false end
    if IsPlayerSpell and NP.SafeCall(IsPlayerSpell, id) then return true end
    if IsSpellKnown and NP.SafeCall(IsSpellKnown, id, true) then return true end
    return false
end

-------------------------------------------------------------------------------
-- DB access (lazy: option pages survive profile switches)
-------------------------------------------------------------------------------
function NP:TypeDB(ptype)
    local t = self.db and self.db.types
    return t and t[ptype or "enemyNPC"] or DEFAULTS.types.enemyNPC
end

-------------------------------------------------------------------------------
-- Fonts / colors
-------------------------------------------------------------------------------
-- Text config: { size, font = "" (module font), outline = "global", ... }
function NP:ApplyFont(fs, cfg, size)
    if not fs then return end
    cfg = cfg or {}
    local db = self.db or DEFAULTS
    local fontName = (cfg.font and cfg.font ~= "") and cfg.font or db.font
    local flags = T:OutlineFlag(cfg.outline, db.fontOutline or "OUTLINE")
    T:ApplyFont(fs, size or cfg.size or 10, flags, nil, fontName)
    if flags ~= "" then fs:SetShadowOffset(0, 0) end
end

function NP:Statusbar(name)
    if name and name ~= "" then return GUI.Media:Statusbar(name) end
    local own = self.db and self.db.texture
    if own and own ~= "" then return GUI.Media:Statusbar(own) end
    return T:Statusbar()
end

-- reaction color key -> r, g, b (shared colors unless the profile owns them)
local REACTION_KEY = { [1] = "hostile", [2] = "hostile", [3] = "unfriendly", [4] = "neutral",
                       [5] = "friendly", [6] = "friendly", [7] = "friendly", [8] = "friendly" }
NP.REACTION_KEY = REACTION_KEY

function NP:ReactionColor(key)
    local c = self.db.colors
    if c.ownReaction and type(c[key]) == "table" then return c[key][1], c[key][2], c[key][3] end
    local r, g, b = GUI.Colors:Get("reaction", key)
    if r then return r, g, b end
    local d = DEFAULTS.colors[key] or DEFAULTS.colors.hostile
    return d[1], d[2], d[3]
end

function NP:TappedColor()
    local t = self.db.colors.tapped
    if t.own then return t.color[1], t.color[2], t.color[3] end
    local r, g, b = GUI.Colors:Get("misc", "tapped")
    if r then return r, g, b end
    return 0.5, 0.5, 0.5
end

-------------------------------------------------------------------------------
-- Plate type of a unit
-------------------------------------------------------------------------------
local Plain = NP.Plain

function NP:PlateType(frame, unit)
    local base = frame and frame:GetParent()
    if base and C_NamePlate and C_NamePlate.GetNamePlateForUnit then
        local own = C_NamePlate.GetNamePlateForUnit("player")
        if own and own == base then return "personal" end
    end
    local player = Plain(UnitIsPlayer(unit))
    local enemy = Plain(UnitCanAttack("player", unit))
    if enemy == nil then enemy = Plain(UnitIsEnemy("player", unit)) end
    if enemy then
        return player and "enemyPlayer" or "enemyNPC"
    end
    return player and "friendlyPlayer" or "friendlyNPC"
end

-------------------------------------------------------------------------------
-- Target / focus / mouseover: nameplate frame identity (plain comparison,
-- works while unit identity is restricted)
-------------------------------------------------------------------------------
local function PlateOf(unit)
    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
    if not UnitExists(unit) then return nil end
    return C_NamePlate.GetNamePlateForUnit(unit)
end

function NP:UpdateStates(frame, targetBase, focusBase, mouseBase)
    local d = self:FD(frame)
    local base = frame:GetParent()
    d.isTarget = base ~= nil and base == targetBase
    d.isFocus = base ~= nil and base == focusBase
    d.isMouse = base ~= nil and base == mouseBase
    if d.isMouse then self.mouseFrame = frame end
end

function NP:RefreshStates(colorsToo)
    if self.InvalidateStateCache then self:InvalidateStateCache() end
    local tb, fb, mb = PlateOf("target"), PlateOf("focus"), PlateOf("mouseover")
    self.hasTarget = UnitExists("target") and true or false
    for frame in pairs(self.plates) do
        local d = self:FD(frame)
        local wasT, wasF, wasM = d.isTarget, d.isFocus, d.isMouse
        self:UpdateStates(frame, tb, fb, mb)
        if d.unit then
            -- the highlight only depends on these flags (+ settings, which
            -- repaint through colorsToo / RefreshAll): untouched plates skip it
            local changed = wasT ~= d.isTarget or wasF ~= d.isFocus or wasM ~= d.isMouse
            if colorsToo or changed then self:UpdateHighlight(frame) end
            self:UpdateAlphaScale(frame)
            if colorsToo or wasT ~= d.isTarget or wasF ~= d.isFocus then self:UpdateHealthColor(frame) end
        end
    end
    if self.UpdateClassPower then self:UpdateClassPower() end
end

-- mouseover has no "left" event: a short ticker runs while a plate is hovered.
-- Only the previously hovered plate and the new one are touched (isMouse is
-- set nowhere else but UpdateStates, which records NP.mouseFrame too).
local mouseTicker
local function MouseTick()
    if not PlateOf("mouseover") then
        mouseTicker:Cancel()
        mouseTicker = nil
        NP:UpdateMouseover()
    end
end

local function SetMouse(frame, on)
    local d = NP:FD(frame)
    local was = d.isMouse
    d.isMouse = on
    if was ~= on and d.unit then NP:UpdateHighlight(frame) end
end

function NP:UpdateMouseover()
    if self.InvalidateStateCache then self:InvalidateStateCache() end
    local mb = PlateOf("mouseover")
    local new
    if mb then
        local cand = self.byBase[mb]
        if cand and self.plates[cand] and cand:GetParent() == mb then
            new = cand
        else
            for frame in pairs(self.plates) do
                if frame:GetParent() == mb then new = frame break end
            end
        end
    end
    local old = self.mouseFrame
    if old and old ~= new then SetMouse(old, false) end
    if new then SetMouse(new, true) end
    self.mouseFrame = new
    if mb and not mouseTicker then
        mouseTicker = C_Timer.NewTicker(0.1, MouseTick)
    end
end

-------------------------------------------------------------------------------
-- Alpha + scale
-------------------------------------------------------------------------------
function NP:UpdateAlphaScale(frame)
    local d = self:FD(frame)
    if not d.ptype then return end
    local db = self.db
    local tdb = self:TypeDB(d.ptype)
    local scale = tdb.scale or 1
    if d.isTarget then
        scale = scale * (db.highlight.target.scale or 1)
    elseif d.minor and d.ptype == "enemyNPC" then
        scale = scale * (tdb.minorScale or 1)
    end
    local alpha = 1
    local a = db.alpha
    if self.hasTarget and not d.isTarget and d.ptype ~= "personal" and a.nonTarget < 1 then
        if not (a.keepFocus and d.isFocus) and not (a.casting and d.casting) then
            alpha = a.nonTarget
        end
    end
    -- enemies that are not fighting (a secret combat state never fades)
    if d.ptype == "enemyNPC" and a.ooc < 1 and not d.isTarget and d.unit then
        if Plain(UnitAffectingCombat(d.unit)) == false then alpha = alpha * a.ooc end
    end
    if a.range.enabled and d.outOfRange and (d.ptype == "enemyNPC" or d.ptype == "enemyPlayer") then
        alpha = alpha * a.range.alpha
    end
    if d.casting and (db.castbar.castScale or 1) ~= 1 then scale = scale * db.castbar.castScale end
    if d.hidden then alpha = 0 end
    if d.curScale ~= scale then
        d.curScale = scale
        frame:SetScale(scale)
    end
    if d.curAlpha ~= alpha then
        d.curAlpha = alpha
        frame:SetAlpha(alpha)
    end
end

-------------------------------------------------------------------------------
-- Refresh queue: settings changes re-layout every plate on the next frame
-------------------------------------------------------------------------------
local refreshPending = false
function NP:Refresh()
    self.gen = self.gen + 1
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(0, function()
        refreshPending = false
        NP:RefreshAll()
    end)
end

function NP:RefreshAll()
    if not self.spawned then return end
    self:RefreshStates()
    for frame in pairs(self.plates) do
        local d = self:FD(frame)
        if d.unit then self:SetupPlate(frame, d.unit, true) end
    end
    self:ApplySize()
    if self.RefreshExtras then self:RefreshExtras() end
end

-------------------------------------------------------------------------------
-- Plate lifecycle (oUF driver callbacks)
-------------------------------------------------------------------------------
-- protected call; each distinct error is reported once (no spam per plate)
local reported = {}
function NP:Step(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        local key = tostring(err)
        if not reported[key] then
            reported[key] = true
            geterrorhandler()(err)
        end
    end
    return ok
end

-- height of the bar's bottom edge above the plate's bottom (castbar room)
local function RawBaseline(db)
    local cb = db.castbar
    return (cb.height or 10) + (cb.gap or 2) + (db.offsetY or 0)
end

-- automatic plate height: castbar room, the enemy bar and a name above it
function NP:AutoPlateHeight()
    local e = self:TypeDB("enemyNPC")
    local nc = e.name or {}
    local nameRoom = 4
    if nc.show ~= false and (nc.position == "TOP" or nc.position == "TOPLEFT" or nc.position == "TOPRIGHT") then
        nameRoom = math.max(4, (nc.size or 11) + math.max(0, nc.y or 0) + 4)
    end
    return RawBaseline(self.db) + e.height + nameRoom + 4
end

function NP:BarBaseline()
    local base = RawBaseline(self.db)
    -- a set height can grow / shrink evenly above and below the layout instead
    -- of only upwards (the bars then sit in the middle of the clickable area)
    local c = self.db.click
    if c and c.center and c.height and c.height > 0 then
        base = base + (math.max(8, c.height) - self:AutoPlateHeight()) / 2
    end
    return base
end

function NP:SetupPlate(frame, unit, force)
    local d = self:FD(frame)
    local ptype = self:PlateType(frame, unit)
    d.unit = unit
    local changed = force or d.ptype ~= ptype or d.gen ~= self.gen
    d.ptype = ptype
    local cls = Plain(UnitClassification(unit))
    d.minor = cls == "minus" or cls == "trivial"
    if changed then
        -- a failed part is retried on the next unit / refresh
        d.gen = self:LayoutPlate(frame) and self.gen or nil
    else
        -- oUF re-enables the health element (= Show) when it resumes a plate
        -- that showed a widgets-only unit before: enforce the bar visibility
        -- on every reuse, not only on a layout
        local tdb = self:TypeDB(ptype)
        self:Step(self.SetBarShown, self, frame.Health, not tdb.nameOnly and tdb.show)
    end
    self:Step(self.UpdatePlateContent, self, frame)
    self:Step(self.UpdateHighlight, self, frame)
    self:Step(self.UpdateAlphaScale, self, frame)
    if force then self:Step(self.UpdateHealthColor, self, frame) end
    -- the out-of-range ticker stops while no enemy plate is around
    if (ptype == "enemyNPC" or ptype == "enemyPlayer") and self.EnsureRangeTicker then self:EnsureRangeTicker() end
end

-- many plates arrive in the same frame (flying into a crowd): the target /
-- focus / mouseover plates are looked up once per frame, the delayed type
-- re-check runs as one batch
local stateStamp, stTarget, stFocus, stMouse
local typeCheck, typeCheckPending = {}, false
local function RunTypeChecks()
    typeCheckPending = false
    for frame, unit in pairs(typeCheck) do
        typeCheck[frame] = nil
        if NP:FD(frame).unit == unit then NP:Step(NP.CheckType, NP, frame) end
    end
end

function NP:OnPlateAdded(frame, unit)
    self.plates[frame] = true
    self.byUnit[unit] = frame
    local base = frame:GetParent()
    if base then self.byBase[base] = frame end
    local d = self:FD(frame)
    d.casting = false
    d.quest = nil
    local now = GetTime()
    if stateStamp ~= now then
        stateStamp, stTarget, stFocus, stMouse = now, PlateOf("target"), PlateOf("focus"), PlateOf("mouseover")
    end
    self:UpdateStates(frame, stTarget, stFocus, stMouse)
    self:SetupPlate(frame, unit)
    if d.isTarget and self.UpdateClassPower then self:UpdateClassPower() end
    if self.clickAreaUsed then self:UpdateClickArea(frame) end
    self:CheckSize()
    -- second look shortly after: hostility data can arrive after the plate
    typeCheck[frame] = unit
    if not typeCheckPending then
        typeCheckPending = true
        C_Timer.After(0.3, RunTypeChecks)
    end
end

function NP:InvalidateStateCache()
    stateStamp = nil
end

-------------------------------------------------------------------------------
-- Shared build driver: construction work gets a budget per frame. Aura
-- containers of plates that arrive in a crowd are spread over the next
-- frames (name / health are visible at once), and spare plate kits are
-- built in the background out of combat (prewarm), so new plates only
-- attach ready-made parts.
-------------------------------------------------------------------------------
local BUILD_BUDGET_MS = 4             -- construction per frame
local PREWARM_BASE, PREWARM_CAST = 24, 16   -- spare kits kept ready
local buildQueue, buildQueued = {}, {}
local spentStamp, spent = nil, 0
local prewarm = false
local buildDriver = CreateFrame("Frame")
buildDriver:Hide()

local function Clock() return debugprofilestop and debugprofilestop() or 0 end
local function BudgetLeft()
    local now = GetTime()
    if now ~= spentStamp then spentStamp, spent = now, 0 end
    return spent < BUILD_BUDGET_MS
end
local function Spend(t0) spent = spent + (Clock() - t0) end

-- build a plate's aura containers now if this frame has budget left, else later
function NP:QueueBuild(frame)
    if buildQueued[frame] then return end
    if #buildQueue == 0 and BudgetLeft() then
        local t0 = Clock()
        self:Step(self.BuildAurasNow, self, frame)
        Spend(t0)
        return
    end
    buildQueued[frame] = true
    buildQueue[#buildQueue + 1] = frame
    buildDriver:Show()
end

function NP:RunBuildQueue()
    while #buildQueue > 0 and BudgetLeft() do
        local frame = table.remove(buildQueue, 1)
        buildQueued[frame] = nil
        if self:FD(frame).unit then
            local t0 = Clock()
            self:Step(self.BuildAurasNow, self, frame)
            Spend(t0)
        end
    end
    if prewarm and not InCombatLockdown() then
        while BudgetLeft() do
            local t0 = Clock()
            if self.BasePoolSize and self:BasePoolSize() < PREWARM_BASE then
                self:Step(self.PrewarmBase, self)
            elseif self.CastbarPoolSize and self:CastbarPoolSize() < PREWARM_CAST then
                self:Step(self.PrewarmCastbar, self)
            else
                prewarm = false
                break
            end
            Spend(t0)
        end
    end
    if #buildQueue == 0 and not prewarm then buildDriver:Hide() end
end
buildDriver:SetScript("OnUpdate", function() NP:RunBuildQueue() end)

-- top up the spare kits (login, loading screens, after combat)
function NP:StartPrewarm()
    prewarm = true
    buildDriver:Show()
end

function NP:OnPlateRemoved(frame, unit)
    local d = self:FD(frame)
    if unit and self.byUnit[unit] == frame then self.byUnit[unit] = nil end
    d.unit, d.casting, d.quest, d.outOfRange = nil, false, nil, nil
    if self.UpdateCastFront then self:UpdateCastFront(frame) end
    d.isTarget, d.isFocus, d.isMouse = false, false, false
    if self.ClassPowerFrame and self:ClassPowerFrame() == frame then self:UpdateClassPower() end
end

-- the plate's unit changed hostility (duel end, faction change)
function NP:CheckType(frame)
    local d = self:FD(frame)
    if not d.unit then return end
    if self:PlateType(frame, d.unit) ~= d.ptype then
        C_Timer.After(0, function()
            if d.unit then NP:SetupPlate(frame, d.unit, true) end
        end)
    end
end

-------------------------------------------------------------------------------
-- Nameplate size (= clickable area; also what Blizzard's stacking uses)
-------------------------------------------------------------------------------
-- automatic size: the wider enemy bar + a margin on both sides; the height
-- covers castbar room, bar and a name above the bar (the game clamps clicks
-- to this frame, which grows from its center)
function NP:PlateSize()
    local c = self.db.click
    local e, p = self:TypeDB("enemyNPC"), self:TypeDB("enemyPlayer")
    local w = (c.width and c.width > 0) and c.width or (math.max(e.width, p.width or 0) + 20)
    local h = c.height and c.height > 0 and c.height
    if not h then h = self:AutoPlateHeight() end
    return math.max(20, w), math.max(8, h)
end

function NP:ApplySize()
    local driver = self.driver
    if not driver then return end
    GUI:RunOOC(function()
        local w, h = NP:PlateSize()
        local c = NP.db.click
        driver:SetFriendlyInteractible(not c.friendlyClickThrough)
        driver:SetEnemyInteractible(not c.enemyClickThrough)
        driver:SetSize(w, h)
        NP.sizeCheckAt = GetTime()
        -- what the game reports for our size (compared later, never our numbers)
        NP.gameW, NP.gameH = nil, nil
        if IsLoggedIn() and C_NamePlate.GetNamePlateSize then
            local ok, cw, ch = pcall(C_NamePlate.GetNamePlateSize)
            if ok and type(cw) == "number" and type(ch) == "number"
                and not (issecretvalue and (issecretvalue(cw) or issecretvalue(ch))) then
                NP.gameW, NP.gameH = cw, ch
            end
        end
    end, "np-size")
end

-- the game sets its own plate size again on some option / CVar changes (e.g.
-- the first login, when nameplate CVars get written): a plate that shows up
-- with a different size puts ours back (out of combat, at most every 2 s)
function NP:CheckSize()
    if not (IsLoggedIn() and C_NamePlate and C_NamePlate.GetNamePlateSize) or InCombatLockdown() then return end
    local now = GetTime()
    if self.sizeCheckAt and now - self.sizeCheckAt < 2 then return end
    self.sizeCheckAt = now
    local ok, cw, ch = pcall(C_NamePlate.GetNamePlateSize)
    if not ok or type(cw) ~= "number" or type(ch) ~= "number" then return end
    if issecretvalue and (issecretvalue(cw) or issecretvalue(ch)) then return end
    -- only a size that changed since we set ours counts (a single correction,
    -- no retry loop if the game reports it in other units)
    if not self.gameW then return end
    if math.abs(cw - self.gameW) > 1 or math.abs(ch - self.gameH) > 1 then self:ApplySize() end
end

-- debug view: tints the clickable area of every plate (not saved)
local clickArea = U.WeakTable()
function NP:UpdateClickArea(frame)
    local t = clickArea[frame]
    if not self.showClickArea then
        if t then t:Hide() end
        return
    end
    if not t then
        t = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        t:SetAllPoints(frame)
        clickArea[frame] = t
    end
    local r, g, b = GUI.Theme:Accent()
    t:SetColorTexture(r or 0, g or 0.6, b or 1, 0.25)
    t:Show()
end

function NP:SetShowClickArea(on)
    self.showClickArea = on and true or false
    self.clickAreaUsed = true
    for frame in pairs(self.plates) do self:UpdateClickArea(frame) end
end

-------------------------------------------------------------------------------
-- CVars (written out of combat; only while "manage" is on)
-------------------------------------------------------------------------------
local function SetBitfield(name, index, on)
    if not (C_CVar and C_CVar.SetCVarBitfield and index ~= nil) then return false end
    if not GUI.CVars:Exists(name) then return false end
    GUI:RunOOC(function() pcall(C_CVar.SetCVarBitfield, name, index, on and true or false) end, "cvarbit:" .. name .. index)
    return true
end

local function Keep(CV, name, mode)
    if mode == "show" then CV:Set(name, 1) elseif mode == "hide" then CV:Set(name, 0) end
end

function NP:FriendlyCVar()
    return GUI.CVars:First({ "nameplateShowFriendlyPlayers", "nameplateShowFriends" })
end

function NP:ApplyCVars()
    local c = self.db.cvars
    if not c.manage then
        self:ApplyCombatVisibility()   -- only restores what we hid
        return
    end
    local CV = GUI.CVars
    -- our own target scale / alpha rules are the only authority
    for _, name in ipairs({ "nameplateMinScale", "nameplateMaxScale", "nameplateSelectedScale", "nameplateLargerScale" }) do
        if CV:Exists(name) then CV:Set(name, 1) end
    end
    for _, name in ipairs({ "nameplateMinAlpha", "nameplateMaxAlpha", "nameplateSelectedAlpha", "nameplateNotSelectedAlpha" }) do
        if CV:Exists(name) then CV:Set(name, 1) end
    end
    if CV:Exists("nameplateOverlapV") then CV:Set("nameplateOverlapV", c.overlapV) end
    if CV:Exists("nameplateOverlapH") then CV:Set("nameplateOverlapH", c.overlapH) end
    if CV:Exists("nameplateMaxDistance") then
        -- the game caps it (Retail 60, WoW Forever 45); higher values do nothing
        local cap = GUI.isForever and 45 or 60
        CV:Set("nameplateMaxDistance", math.min(tonumber(c.maxDistance) or cap, cap))
    end
    if CV:Exists("nameplateOccludedAlphaMult") then CV:Set("nameplateOccludedAlphaMult", c.occludedAlpha) end
    if CV:Exists("clampTargetNameplateToScreen") then CV:Set("clampTargetNameplateToScreen", c.clampTarget) end
    if CV:Exists("nameplateShowAll") then CV:Set("nameplateShowAll", c.showAll) end
    -- stacking: bitfield on Midnight clients, classic motion CVar otherwise
    local ST = Enum and Enum.NamePlateStackType
    if not (ST and SetBitfield("nameplateStackingTypes", ST.Enemy, c.stackEnemy)
            and SetBitfield("nameplateStackingTypes", ST.Friendly, c.stackFriendly)) then
        if CV:Exists("nameplateMotion") then CV:Set("nameplateMotion", c.stackEnemy and 1 or 0) end
    end
    local npcs = CV:First({ "nameplateShowFriendlyNPCs", "nameplateShowFriendlyNpcs" })
    if npcs then Keep(CV, npcs, c.friendlyNPCs) end
    if CV:Exists("nameplateShowEnemyMinions") then Keep(CV, "nameplateShowEnemyMinions", c.enemyMinions) end
    if CV:Exists("nameplateShowSelf") then Keep(CV, "nameplateShowSelf", c.personal) end
    if CV:Exists("UnitNameNPC") then Keep(CV, "UnitNameNPC", c.npcNames) end
    self:ApplyCombatVisibility()
end

-- "only in combat" / "hide in combat" / "hidden" toggles nameplate visibility CVars.
-- PLAYER_REGEN_DISABLED still runs before the lockdown starts.
function NP:ApplyCombatVisibility(inCombat)
    local c = self.db.cvars
    local CV = GUI.CVars
    if not c.manage then
        -- hand back plates we hid before "manage" was turned off
        if self.hidEnemies then
            self.hidEnemies = nil
            if CV:Exists("nameplateShowEnemies") then CV:Set("nameplateShowEnemies", 1) end
        end
        if self.hidFriends then
            self.hidFriends = nil
            local fname = self:FriendlyCVar()
            if fname then CV:Set(fname, 1) end
        end
        return
    end
    if inCombat == nil then inCombat = InCombatLockdown() or (UnitAffectingCombat("player") == true) end
    if c.enemyVisibility == "combat" then
        if CV:Exists("nameplateShowEnemies") then CV:Set("nameplateShowEnemies", inCombat and 1 or 0) end
        self.hidEnemies = true
    elseif self.hidEnemies then
        self.hidEnemies = nil
        if CV:Exists("nameplateShowEnemies") then CV:Set("nameplateShowEnemies", 1) end
    end
    local fname = self:FriendlyCVar()
    if fname then
        if c.friendlyVisibility == "ooc" then
            CV:Set(fname, inCombat and 0 or 1)
            self.hidFriends = true
        elseif c.friendlyVisibility == "hidden" then
            -- always off while managed (also after combat)
            CV:Set(fname, 0)
            self.hidFriends = true
        elseif self.hidFriends then
            self.hidFriends = nil
            CV:Set(fname, 1)
        end
    end
end

-- back to the client defaults (options button)
function NP:ResetCVars()
    local CV = GUI.CVars
    for _, name in ipairs({ "nameplateMinScale", "nameplateMaxScale", "nameplateSelectedScale", "nameplateLargerScale",
                             "nameplateMinAlpha", "nameplateMaxAlpha", "nameplateSelectedAlpha", "nameplateNotSelectedAlpha",
                             "nameplateOverlapV", "nameplateOverlapH", "nameplateMaxDistance", "nameplateOccludedAlphaMult",
                             "clampTargetNameplateToScreen", "nameplateShowAll", "nameplateMotion" }) do
        local def = CV:Exists(name) and CV:Default(name)
        if def then CV:Set(name, def) end
    end
end

-------------------------------------------------------------------------------
-- Validation (also after profile switches / imports / section resets)
-------------------------------------------------------------------------------
function NP:OnInitialize()
    local db = self.db
    if type(db) ~= "table" then return end
    -- older absorb schema { show, color, alpha } -> shared schema (values kept)
    local ab = db.absorbs
    if type(ab) == "table" and (ab.show ~= nil or ab.color ~= nil or ab.alpha ~= nil) then
        ab.shield = type(ab.shield) == "table" and ab.shield or U.DeepCopy(DEFAULTS.absorbs.shield)
        if ab.show ~= nil then ab.shield.enabled = ab.show and true or false end
        if type(ab.color) == "table" then ab.shield.color = U.DeepCopy(ab.color) end
        if tonumber(ab.alpha) then ab.shield.alpha = tonumber(ab.alpha) end
        ab.show, ab.color, ab.alpha = nil, nil, nil
    end
    db.types = type(db.types) == "table" and db.types or {}
    for _, t in ipairs(TYPES) do
        if type(db.types[t]) ~= "table" then db.types[t] = U.DeepCopy(DEFAULTS.types[t]) end
        U.MergeDefaults(db.types[t], DEFAULTS.types[t])
        local tdb = db.types[t]
        tdb.width = U.Clamp(tonumber(tdb.width) or 160, 30, 400)
        tdb.height = U.Clamp(tonumber(tdb.height) or 12, 2, 60)
    end
    for _, k in ipairs({ "highlight", "alpha", "icons", "castbar", "auras", "colors", "threat", "click", "cvars", "absorbs", "border", "classPower" }) do
        if type(db[k]) ~= "table" then db[k] = {} end
        U.MergeDefaults(db[k], DEFAULTS[k])
    end
    self:ValidateTracking()
    -- spawn the oUF driver at load (like any oUF layout), so plates visible
    -- during login / after a /reload are built right away
    if not self.spawned and not self.loadSpawnTried and self:IsEnabledInProfile()
        and not InCombatLockdown() then
        self.loadSpawnTried = true
        local ok, err = pcall(self.Spawn, self)
        if not ok then geterrorhandler()(err) end
    end
end

-------------------------------------------------------------------------------
-- Custom tracking groups (spell ID lists shown at their own spot or inside a
-- regular aura row; rendered by Auras.lua)
-------------------------------------------------------------------------------
local TRACK_TEXT = function(size, point, x)
    return { show = true, size = size, color = { 1, 1, 1 }, font = "", outline = "global", point = point, x = x or 0, y = 0 }
end

-- remaining time / stack count on an aura icon: anchor point + offsets
-- (older profiles and tracking groups without them keep center / bottom right)
local AURA_TEXT_DEFAULT = { duration = { "CENTER", 0 }, stacks = { "BOTTOMRIGHT", 1 } }
function NP.PlaceAuraText(fs, cfg, kind)
    local def = AURA_TEXT_DEFAULT[kind] or AURA_TEXT_DEFAULT.duration
    local point = (cfg and cfg.point) or def[1]
    local x = cfg and cfg.point and (cfg.x or 0) or def[2]
    local y = cfg and cfg.point and (cfg.y or 0) or 0
    fs:ClearAllPoints()
    fs:SetPoint(point, x, y)
    fs:SetJustifyH(point:find("LEFT") and "LEFT" or point:find("RIGHT") and "RIGHT" or "CENTER")
end

function NP.TrackGroupDefaults(name)
    return {
        name      = name or "Tracking",
        enabled   = true,
        spells    = {},                 -- spell IDs
        aura      = "HARMFUL",          -- HARMFUL | HELPFUL
        onlyMine  = true,
        exclusive = true,               -- hide these spells from the regular aura rows
        placement = "own",              -- own | debuffs | buffs | cc (inside that row)
        anchor    = "LEFT",             -- see NP.TRACK_ANCHORS
        growth    = "CENTER",
        x = 0, y = 0,
        size      = 24,
        spacing   = 2,
        max       = 3,
        duration  = TRACK_TEXT(10, "CENTER", 0),
        stacks    = TRACK_TEXT(10, "BOTTOMRIGHT", 1),
        border    = { custom = false, color = { 1, 0.8, 0.2 }, size = 1 },
        types     = { enemyNPC = true, enemyPlayer = true, friendlyNPC = false, friendlyPlayer = false },
    }
end

function NP:ValidateTracking()
    local a = self.db and self.db.auras
    if type(a) ~= "table" then return end
    local tr = type(a.tracking) == "table" and a.tracking or {}
    a.tracking = tr
    local list, used, maxId = {}, {}, 0
    for _, g in ipairs(type(tr.groups) == "table" and tr.groups or {}) do
        if type(g) == "table" then
            U.MergeDefaults(g, NP.TrackGroupDefaults(g.name))
            local ids, seen = {}, {}
            for _, id in ipairs(type(g.spells) == "table" and g.spells or {}) do
                id = tonumber(id)
                if id and id > 0 and id == math.floor(id) and not seen[id] then
                    seen[id] = true
                    ids[#ids + 1] = id
                end
            end
            g.spells = ids
            g.max = U.Clamp(tonumber(g.max) or 3, 1, 12)
            g.size = U.Clamp(tonumber(g.size) or 24, 10, 48)
            g.id = tonumber(g.id)
            if not g.id or used[g.id] then g.id = nil end
            if g.id then used[g.id] = true; maxId = math.max(maxId, g.id) end
            list[#list + 1] = g
        end
    end
    for _, g in ipairs(list) do
        if not g.id then
            maxId = maxId + 1
            g.id = maxId
        end
    end
    tr.groups = list
    tr.nextId = math.max(tonumber(tr.nextId) or 1, maxId + 1)
    -- per-row spell lists
    for _, kind in ipairs({ "debuffs", "buffs", "cc" }) do
        local row = a[kind]
        if type(row) == "table" then
            local inc, seen = {}, {}
            for _, e in ipairs(type(row.include) == "table" and row.include or {}) do
                local id = tonumber(type(e) == "table" and e.id or e)
                if id and id > 0 and not seen[id] then
                    seen[id] = true
                    inc[#inc + 1] = { id = id, any = type(e) == "table" and e.any == true or false }
                end
            end
            row.include = inc
            local exc, seenX = {}, {}
            for _, id in ipairs(type(row.exclude) == "table" and row.exclude or {}) do
                id = tonumber(id)
                if id and id > 0 and not seenX[id] then seenX[id] = true; exc[#exc + 1] = id end
            end
            row.exclude = exc
        end
    end
    -- health colors by debuff
    local bd = self.db.colors and self.db.colors.byDebuff
    if type(bd) == "table" then
        local out = {}
        for _, e in ipairs(type(bd.entries) == "table" and bd.entries or {}) do
            local id = type(e) == "table" and tonumber(e.spell)
            if id and id > 0 then
                local c = type(e.color) == "table" and e.color or {}
                out[#out + 1] = { spell = id, color = { tonumber(c[1]) or 1, tonumber(c[2]) or 0.4, tonumber(c[3]) or 0 },
                                  class = type(e.class) == "string" and e.class or "" }
            end
        end
        bd.entries = out
    end
end

function NP:TrackGroups()
    return self.db.auras.tracking.groups
end

function NP:TrackGroup(id)
    for i, g in ipairs(self:TrackGroups()) do
        if g.id == id then return g, i end
    end
end

function NP:AddTrackGroup(name)
    local tr = self.db.auras.tracking
    local g = NP.TrackGroupDefaults(name)
    g.id = tr.nextId
    tr.nextId = tr.nextId + 1
    tr.groups[#tr.groups + 1] = g
    self:QueueAuraRebuild()
    return g
end

function NP:RemoveTrackGroup(id)
    local _, i = self:TrackGroup(id)
    if i then
        table.remove(self:TrackGroups(), i)
        self:QueueAuraRebuild()
    end
end

function NP:MoveTrackGroup(id, delta)
    local list = self:TrackGroups()
    local _, i = self:TrackGroup(id)
    local j = i and i + delta
    if not j or j < 1 or j > #list then return end
    list[i], list[j] = list[j], list[i]
    self:QueueAuraRebuild()
end

-- returns true when the spell was added
function NP:AddTrackSpell(id, spell)
    local g = self:TrackGroup(id)
    spell = tonumber(spell)
    if not g or not spell or spell <= 0 or spell ~= math.floor(spell) then return false end
    for _, s in ipairs(g.spells) do if s == spell then return false end end
    g.spells[#g.spells + 1] = spell
    self:QueueAuraRebuild()
    return true
end

function NP:RemoveTrackSpell(id, spell)
    local g = self:TrackGroup(id)
    if not g then return end
    for i, s in ipairs(g.spells) do
        if s == spell then table.remove(g.spells, i) break end
    end
    self:QueueAuraRebuild()
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
-- Run every plate that is already visible through the oUF driver once (the
-- driver only reacts to NAME_PLATE_UNIT_ADDED events that fire after it
-- exists). Unit tokens are probed directly: nameplate1 .. nameplate40.
function NP:AdoptExistingPlates()
    local driver = self.driver
    local handler = driver and driver.GetScript and driver:GetScript("OnEvent")
    if not handler or not C_NamePlate.GetNamePlateForUnit then return end
    for i = 1, 40 do
        local unit = "nameplate" .. i
        local ok, base = pcall(C_NamePlate.GetNamePlateForUnit, unit)
        if ok and base and not base.unitFrame then
            pcall(handler, driver, "NAME_PLATE_UNIT_ADDED", unit)
        end
    end
end

function NP:OnEnable()
    -- normally the driver already exists (spawned at load, see OnInitialize);
    -- this covers turning the module on later in the session
    C_Timer.After(0, function() GUI:RunOOC(function() NP:Spawn() end, "np-spawn") end)
end

-- /gui perf: the nameplate hot paths (only wrapped while profiling runs)
function NP:RegisterPerfHooks()
    local P = GUI.Perf
    if self.perfHooked or not P then return end
    self.perfHooked = true
    for _, m in ipairs({ "Style", "OnPlateAdded", "OnPlateRemoved", "SetupPlate", "LayoutPlate", "UpdatePlateContent",
                         "UpdateHighlight", "UpdateAlphaScale", "UpdateAuraVisibility", "HealthColorPath",
                         "HealthPostUpdate", "RefreshStates", "UpdateMouseover", "RebuildAuras",
                         "AttachBaseKit", "EnsureParts", "BuildCastbar", "BuildDecor", "BuildPower",
                         "BuildAurasNow", "RunBuildQueue", "PrewarmBase", "PrewarmCastbar" }) do
        P:Wrap(self, m, "NP:" .. m, "Nameplates")
    end
    -- whole oUF driver event (callbacks + oUF's UpdateAllElements)
    local orig
    P:AddHook({
        start = function()
            local drv = NP.driver
            orig = drv and drv:GetScript("OnEvent")
            if not orig then return end
            local f0 = orig
            drv:SetScript("OnEvent", function(f, event, ...)
                P:Timed("oUF nameplate driver: " .. tostring(event), "Nameplates", f0, f, event, ...)
            end)
        end,
        stop = function()
            if orig and NP.driver then NP.driver:SetScript("OnEvent", orig) end
            orig = nil
        end,
    })
end

function NP:Spawn()
    if self.spawned then return end
    self:RegisterPerfHooks()
    local oUF = GUI.oUF
    if not (oUF and oUF.SpawnNamePlates and oUF.RegisterStyle and C_NamePlate) then
        self:Print("Nameplates need the oUF nameplate driver; not available on this client.")
        return
    end
    self.spawned = true
    oUF:RegisterStyle("GravityUI_Nameplates", function(frame, unit) NP:Style(frame, unit) end)
    oUF:SetActiveStyle("GravityUI_Nameplates")
    local driver = oUF:SpawnNamePlates("GravityUI_NP")
    self.driver = driver
    if not driver then return end
    driver:SetAddedCallback(function(frame, _, unit) NP:OnPlateAdded(frame, unit) end)
    driver:SetRemovedCallback(function(frame, _, unit) NP:OnPlateRemoved(frame, unit) end)

    self:ApplySize()
    self:ApplyCVars()
    self:RegisterEvents()
    self:InstallHooks()
    if self.SetupExtras then self:SetupExtras() end
    if self.UpdateKickSpell then self:UpdateKickSpell() end
    if self.RebuildExecuteCurve then self:RebuildExecuteCurve() end

    -- plates that were already on screen before the driver existed (late
    -- spawn, e.g. after a reload with enemies in view or after combat)
    self:AdoptExistingPlates()
    C_Timer.After(0.5, function() NP:AdoptExistingPlates() end)
    self:StartPrewarm()

    GUI:On("THEME_CHANGED", self, function() NP:Refresh() end)
    GUI:On("COLORS_CHANGED", self, function() NP:RefreshStates(true) end)
    GUI:On("PIXEL_SCALE_CHANGED", self, function() NP:Refresh() end)
    GUI:On("PROFILE_SECTION_RESET", self, function(_, _, key)
        if key == NP.key then
            NP.db = GUI.db.profile[NP.key]
            NP:OnProfileChanged()
        end
    end)
end

function NP:OnProfileChanged()
    self:OnInitialize()
    if not self.spawned then return end
    if self.RebuildExecuteCurve then self:RebuildExecuteCurve() end
    if self.QueueAuraRebuild then self:QueueAuraRebuild() end
    self:ApplyCVars()
    self:Refresh()
end

-- Blizzard's driver re-applies its own plate size on some CVar / display
-- changes: put ours back afterwards (post-hook, no Blizzard state touched)
function NP:InstallHooks()
    if self.hooked then return end
    self.hooked = true
    local drv = _G.NamePlateDriverFrame
    if drv and drv.UpdateNamePlateSize then
        hooksecurefunc(drv, "UpdateNamePlateSize", function()
            C_Timer.After(0, function() NP:ApplySize() end)
        end)
    end
end

function NP:RegisterEvents()
    -- (oUF's target callback only fires when the new target has a plate)
    self:RegisterEvent("PLAYER_TARGET_CHANGED", function() NP:RefreshStates() end)
    self:RegisterEvent("PLAYER_FOCUS_CHANGED", function() NP:RefreshStates() end)
    self:RegisterEvent("UPDATE_MOUSEOVER_UNIT", function() NP:UpdateMouseover() end)
    -- combat start: the visibility CVars must go out now (before the
    -- lockdown); the plate states a moment later, not in the busy pull frame
    local function RefreshInCombat() NP:RefreshStates(true) end
    self:RegisterEvent("PLAYER_REGEN_DISABLED", function()
        NP:ApplyCombatVisibility(true)
        C_Timer.After(0.05, RefreshInCombat)
    end)
    -- after combat: states 0.2 s later, the (budgeted) kit prewarm 1 s later,
    -- so neither lands in the PLAYER_REGEN_ENABLED frame with everything else
    local function RefreshAfterCombat() NP:RefreshStates(true) end
    local function PrewarmAfterCombat() NP:StartPrewarm() end
    self:RegisterEvent("PLAYER_REGEN_ENABLED", function()
        NP:ApplyCombatVisibility(false)
        C_Timer.After(0.2, RefreshAfterCombat)
        C_Timer.After(1, PrewarmAfterCombat)
    end)
    self:RegisterEvent("UNIT_NAME_UPDATE", function(_, _, unit)
        local frame = unit and NP.byUnit[unit]
        if frame then NP:UpdateName(frame) end
    end)
    self:RegisterEvent("UNIT_LEVEL", function(_, _, unit)
        local frame = unit and NP.byUnit[unit]
        if frame then NP:UpdateLevel(frame) end
    end)
    self:RegisterEvent("UNIT_CLASSIFICATION_CHANGED", function(_, _, unit)
        local frame = unit and NP.byUnit[unit]
        if frame then NP:UpdateIcons(frame) end
    end)
    self:RegisterEvent("QUEST_LOG_UPDATE", function() NP:QueueQuestRefresh() end)
    self:RegisterEvent("GROUP_ROSTER_UPDATE", function() NP.tanksDirty = true end)
    self:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED", function(_, _, unit)
        if unit == "player" then
            NP.roleDirty = true
            if NP.UpdateKickSpell then NP:UpdateKickSpell() end
        end
    end)
    self:RegisterEvent("SPELLS_CHANGED", function()
        if NP.UpdateKickSpell then NP:UpdateKickSpell() end
    end)
    self:RegisterEvent("SPELL_UPDATE_COOLDOWN", function()
        if NP.QueueCastRecolor then NP:QueueCastRecolor() end
    end)
    -- nameplate CVars written (first login, game options): the game may set
    -- its own plate size again - put ours back shortly after
    local sizePending = false
    local function SizeAgain()
        sizePending = false
        NP:ApplySize()
    end
    self:RegisterEvent("CVAR_UPDATE", function(_, _, name)
        if sizePending or type(name) ~= "string" or not name:lower():find("nameplate", 1, true) then return end
        sizePending = true
        C_Timer.After(0.2, SizeAgain)
    end)
    self:RegisterEvent("PLAYER_ENTERING_WORLD", function()
        NP.tanksDirty, NP.roleDirty = true, true
        if not sizePending then
            sizePending = true
            C_Timer.After(1, SizeAgain)
        end
        NP.inInstance = IsInInstance() and true or false
        NP:StartPrewarm()
        C_Timer.After(0.5, function()
            NP:ApplyCombatVisibility()
            NP:RefreshStates(true)
        end)
    end)
end
