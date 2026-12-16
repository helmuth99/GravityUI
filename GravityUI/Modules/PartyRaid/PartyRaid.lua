-------------------------------------------------------------------------------
-- GravityUI - Party & Raid (module core)
--
-- Group frames for party and raid, built on the embedded oUF (group headers
-- via oUF:SpawnHeader). Why oUF and not hand-made secure headers: every unit
-- element we need (health with heal prediction / absorbs, power, range,
-- role / leader / marker / ready check / summon / resurrect / phase / threat
-- indicators, private auras, tags and the engine aura containers) already
-- exists there and is safe with secret values; the frames share style, tags
-- and option builders with our Unit Frames; oUF headers are Clique-compatible
-- and carry SecureHandlerEnterLeave for our click casting.
--
-- Layout of the module:
--   PartyRaid.lua  defaults, settings access, lifecycle, refresh queue
--   Tags.lua       text tags (pr:*)
--   Style.lua      oUF style function + live layout of one unit button
--   Headers.lua    containers, headers, group layout, sorting, size tiers,
--                  visibility drivers, movers
--   Disposal.lua   Blizzard party / raid frames (taint-free parking)
--   Preview.lua    non-secure preview frames for every group size
--   Options.lua    option builders (options page + Edit Mode tabs)
--
-- Settings (profile.partyraid): general (shared), party, raid. Party and
-- raid are complete layout tables of their own ("Copy settings" between them).
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

-------------------------------------------------------------------------------
-- Default builders
-------------------------------------------------------------------------------
-- Text slot. color: "class" | "custom" | "accent" | "power" | "white"
-- above: drawn above the aura icons (second text layer)
local function Text(enabled, point, x, y, size, color, o)
    local t = { enabled = enabled, point = point, x = x, y = y, size = size,
                color = color or "custom", customColor = { 1, 1, 1 },
                font = "", outline = "global", width = 100,   -- width: % of the frame width
                above = false }
    for k, v in pairs(o or {}) do t[k] = v end
    return t
end

local function Icon(enabled, size, point, x, y, o)
    local t = { enabled = enabled, size = size, point = point, x = x, y = y }
    for k, v in pairs(o or {}) do t[k] = v end
    return t
end

-- complete visual + layout table of one frame group ("party" | "raid")
local function LayoutDefaults(kind)
    local raid = kind == "raid"
    local t = {
        enabled  = true,
        width    = raid and 100 or 140,
        height   = raid and 50 or 56,
        spacing  = raid and 2 or 3,
        strata   = "LOW",
        showSolo = false,
        tooltip  = "ooc",                -- always | ooc | never
        sort = {
            mode   = raid and "INDEX" or "ROLE",   -- INDEX | ROLE | NAME | CLASS
            roles  = { "TANK", "HEALER", "DAMAGER" },
            player = "default",          -- default | first | last | hide
        },
        health = {
            -- darkgrey | dark | class | custom (= the Unit Frame modes, GUI.Colors)
            -- | gradient | classGradient (Party & Raid only)
            colorMode   = GUI.Colors.HEALTH_DEFAULTS.mode,
            customColor = U.DeepCopy(GUI.Colors.HEALTH_DEFAULTS.custom),
            darkColor   = U.DeepCopy(GUI.Colors.HEALTH_DEFAULTS.dark),
            missingColor = U.DeepCopy(GUI.Colors.HEALTH_DEFAULTS.missing),
            gradient    = { low = { 0.9, 0.15, 0.15 }, mid = { 0.95, 0.85, 0.2 }, high = { 0.15, 0.8, 0.25 } },
            -- background of the class / custom / gradient modes (the dark modes
            -- bring their own): auto (= like Unit Frames) | custom | class | fill
            bgMode      = "auto",
            bgColor     = { 0.07, 0.07, 0.08 },
            bgAlpha     = 0.9,
            texture     = "",            -- "" = module / theme statusbar
            opacity     = 1,
            reverse     = false,
            vertical    = false,
        },
        power = {
            tank = true, healer = true, dps = false,
            height  = 4,
            bgAlpha = 0.6,
            separator = true,            -- kept in sync with borderStyle ("none" = false)
            borderStyle = "divider",     -- none | divider (line above the bar) | border (box around it)
            borderSize  = 1,             -- pixels
            borderColor = { 0, 0, 0 },
            borderAlpha = 1,
        },
        border = {
            size = 1, color = { 0, 0, 0 }, alpha = 1, classColor = false,
            texture  = "",               -- "" = pixel lines, else a SharedMedia border
            edgeSize = 8,                -- textured border: edge size
            offset   = 0,                -- textured border: drawn this far outside the frame
            gradient = { enabled = false, color = { 0.2, 0.2, 0.8 }, dir = "HORIZONTAL" },   -- HORIZONTAL | VERTICAL
        },
        nameBar = {                      -- bar at the top (or bottom) that holds the name
            enabled = false, height = 18, bottom = false,
            bgColor = { 0.07, 0.07, 0.08 }, bgAlpha = 0.8,
            size = raid and 10 or 11, color = "class", customColor = { 1, 1, 1 },   -- class | custom | accent | white
            align = "CENTER", x = 0, y = 0,                 -- LEFT | CENTER | RIGHT
            divider = false, dividerColor = { 0, 0, 0 },
            roleIcon = false,            -- the role icon / letter sits on the bar
        },
        highlight = {
            hover  = { enabled = true, color = { 1, 1, 1 }, size = 1, fill = 0.08 },
            target = { enabled = true, color = { 1, 1, 1 }, size = 1 },
            aggro  = { enabled = true, color = { 1, 0.15, 0.15 }, size = 2 },
        },
        -- shared absorb schema + defaults (Core\Absorbs.lua; also Unit Frames / Nameplates)
        absorbs = GUI.Absorbs.Defaults(),
        range = { enabled = true, alpha = 0.4 },
        texts = {
            name       = Text(true, "TOPLEFT", 3, -3, raid and 10 or 12, "class",
                              { maxLength = raid and 10 or 15, format = "full" }),   -- full | first | last | abbr
            -- attach: own (own position) | name ("60 Name") | nameDiv ("60 | Name")
            level      = Text(false, "TOPRIGHT", -3, -3, raid and 9 or 10, "custom", { attach = "name" }),
            health     = Text(false, "CENTER", 0, 0, 10, "custom", { mode = "percent" }),
            health2    = Text(false, "BOTTOM", 0, 2, 9, "custom", { mode = "missing" }),
            power      = Text(false, "BOTTOM", 0, 1, 8, "power", { mode = "percent" }),
            status     = Text(true, "CENTER", 0, 0, raid and 11 or 12, "custom", { afk = false }),
            healAbsorb = Text(false, "CENTER", 0, -10, 9, "custom", { mode = "short", customColor = { 1, 0.3, 0.3 } }),
            custom1    = Text(false, "BOTTOMRIGHT", -2, 2, 10, "custom", { tag = "" }),
            custom2    = Text(false, "BOTTOMLEFT", 2, 2, 10, "custom", { tag = "" }),
            custom3    = Text(false, "TOPRIGHT", -2, -2, 10, "custom", { tag = "" }),
            custom4    = Text(false, "LEFT", 2, 0, 10, "custom", { tag = "" }),
        },
        icons = {
            role       = Icon(true, raid and 12 or 14, "BOTTOMLEFT", 2, 2,
                              { style = "gravity", tank = true, healer = true, dps = false, hideInCombat = false,
                                color = "role",   -- GravityUI icons / letters: role | white | accent | custom
                                text = false,   -- letters T / H / D instead of icons
                                -- custom colors (color = "custom")
                                tankColor = { 0.23, 0.51, 0.96 }, healerColor = { 0.13, 0.79, 0.59 },
                                dpsColor = { 0.94, 0.39, 0.21 } }),
            leader     = Icon(true, 12, "TOPLEFT", 2, 6, { assist = true, hideInCombat = false }),
            raidMarker = Icon(true, 16, "TOP", 0, 2),
            readyCheck = Icon(true, 20, "CENTER", 0, 0),
            summon     = Icon(true, 20, "CENTER", 0, 0),
            resurrect  = Icon(true, 20, "CENTER", 0, 0),
            phase      = Icon(true, 18, "CENTER", 0, 0),
            raidRole   = Icon(false, 12, "TOPRIGHT", -2, -2),   -- main tank / main assist
            combat     = Icon(false, 14, "RIGHT", -2, 0),
            ping       = Icon(true, 30, "CENTER", 0, 0),       -- mirrors Blizzard's raid frame ping icon
        },
        dispel = {
            enabled   = true,
            onlyMine  = false,           -- only debuffs the player can dispel
            overlay   = "fill",          -- none | fill | full | gradient
            alpha     = 0.5,
            border    = 2,               -- pixels, 0 = off
            icon      = Icon(false, 16, "TOPRIGHT", -2, -2),
        },
    }
    if raid then
        t.unitGrowth    = "DOWN"         -- inside a group
        t.groupGrowth   = "RIGHT"        -- groups next to each other
        t.groupSpacing  = 6
        t.groupsPerLine = 0              -- 0 = all groups in one line
        t.centered      = false          -- center the shown groups in the frame area
        t.mergeGroups   = false          -- one continuous list instead of groups
        t.groups        = { true, true, true, true, true, true, true, true }
        t.groupOrder    = { 1, 2, 3, 4, 5, 6, 7, 8 }
        t.collapseEmpty = true           -- empty groups take no space
        t.tiersHiddenGroups = true       -- hidden groups don't count for the size tier
        t.groupNumbers  = { enabled = false, size = 10, color = { 1, 1, 1, 0.75 }, x = 0, y = 0 }   -- label per group
        t.tiers = {}                     -- [10|15|25|30|40] = { enabled, width, height }
        for _, n in ipairs({ 10, 15, 25, 30, 40 }) do
            t.tiers[n] = { enabled = false, width = 100, height = 50 }
        end
    else
        t.growth   = "DOWN"              -- DOWN | UP | RIGHT | LEFT
        t.centered = false
        t.smallRaid = false              -- raids below 10 players use party frames (group 1)
    end
    return t
end

local DEFAULTS = {
    general = {
        hideBlizzardParty = true,
        hideBlizzardRaid  = true,
        -- (the raid manager side panel lives in Quality of Life > Autohide)
        texture = "",                    -- "" = theme statusbar (own Bars & Font style)
        font    = "",                    -- "" = theme font
        outline = "global",              -- default outline of the texts ("global" = theme)
        smooth  = true,
        -- legacy (read by the Frame Style migration only, kept for older
        -- strings): offline / dead colors now live in framestyle.status
        offlineColor = { 0.4, 0.4, 0.4 },
        deadColor    = { 0.3, 0.12, 0.12 },
        dimDeadOffline = true,           -- fade the health fill of dead / offline members
        -- legacy (read by the Frame Style migration only): health mode + colors
        -- of the Unit Frames (fresh profiles: on, see the health model upgrade)
        useUnitFrameColors = false,
        -- legacy: the debuff type colors are part of Frame Style now
        dispelColors = {
            Magic   = { 0.35, 0.48, 1.0 },
            Curse   = { 0.64, 0.0, 0.64 },
            Disease = { 0.67, 0.38, 0.1 },
            Poison  = { 0.0, 0.7, 0.29 },
            Bleed   = { 0.75, 0.15, 0.15 },
        },
        preview = { party = 5, raid = 20 },
    },
    party = LayoutDefaults("party"),
    raid  = LayoutDefaults("raid"),
}

local PR = GUI:NewModule("PartyRaid", {
    label    = "Party & Raid",
    desc     = "Party and raid frames: layouts, sorting, health, absorbs, indicators, range and dispel highlight.",
    order    = 15,
    key      = "partyraid",
    defaults = DEFAULTS,
})

PR.DEFAULTS = DEFAULTS
PR.LayoutDefaults = LayoutDefaults
PR.TextDefaults = Text
PR.IconDefaults = Icon
PR.KINDS = { "party", "raid" }
PR.KIND_LABEL = { party = "Party", raid = "Raid" }
PR.POINTS = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }
PR.DISPEL_TYPES = { "Magic", "Curse", "Disease", "Poison", "Bleed" }
PR.frames = {}        -- [oUF button] = kind
PR.gen = 1            -- layout generation; bumped by every setting change

local issecretvalue = issecretvalue or function() return false end
PR.issecretvalue = issecretvalue

-------------------------------------------------------------------------------
-- Settings access (lazy: option pages survive profile switches)
-------------------------------------------------------------------------------
function PR:DB()
    return self.db or DEFAULTS
end

function PR:G()
    local db = self.db
    return db and db.general or DEFAULTS.general
end

function PR:L(kind)
    local db = self.db
    return db and db[kind] or DEFAULTS[kind or "party"]
end

-- plain value or nil (secret values never reach Lua logic)
function PR.Plain(v)
    if issecretvalue(v) then return nil end
    return v
end

-------------------------------------------------------------------------------
-- Per-frame state (weak, never written onto Blizzard frames)
-------------------------------------------------------------------------------
local frameData = U.WeakTable()
function PR:FD(frame)
    local d = frameData[frame]
    if not d then
        d = {}
        frameData[frame] = d
    end
    return d
end

-- protected call; every distinct error is reported once (no spam per frame)
local reported = {}
function PR:Step(fn, ...)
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

-------------------------------------------------------------------------------
-- Extension hooks (auras, portraits, pets / targets / boss live in their own
-- files and plug in here):
--   build        (frame)  widgets of a button (real + preview)
--   style        (frame)  oUF element wiring of a real button
--   layout       (frame)  settings applied to a button (out of combat)
--   unit         (frame)  after every full oUF update (unit change, show)
--   preview      (frame)  fake data painted on a preview button
--   groupLayout  ()       after the group layout pass (out of combat)
--   previewLayout ()      after the preview frames were laid out
-------------------------------------------------------------------------------
PR.hooks = { build = {}, style = {}, layout = {}, unit = {}, preview = {}, groupLayout = {}, previewLayout = {} }

function PR:AddHook(event, fn)
    local list = self.hooks[event]
    assert(list, "unknown PartyRaid hook: " .. tostring(event))
    list[#list + 1] = fn
end

function PR:RunHooks(event, ...)
    for _, fn in ipairs(self.hooks[event]) do self:Step(fn, ...) end
end

-------------------------------------------------------------------------------
-- Frame Style (Core\FrameStyle.lua): global look or the group's own values
--   PR:Look(kind, cat)  health / absorbs / bars / range / dispel / role
-- Modes stay in the group (dispel on / only mine, role icon on / size, range on).
-------------------------------------------------------------------------------
local FS = GUI.FrameStyle
local barsView = {}   -- [kind] = own bars values (texture of the group, rest module wide)

local OWN = {
    health  = function(l) return l.health end,
    absorbs = function(l) return l.absorbs end,
    range   = function(l) return l.range end,
    dispel  = function(l) return l.dispel end,
    role    = function(l) return l.icons and l.icons.role end,
    bars    = function(l, kind, g)
        local v = barsView[kind]
        if not v then v = {}; barsView[kind] = v end
        v.texture = l.health and l.health.texture or ""
        v.smooth, v.font, v.outline = g.smooth, g.font or "", g.outline or "global"
        return v
    end,
}

function PR:Look(kind, cat)
    kind = kind or "party"
    if FS:IsOwn("pr." .. kind, cat) then
        local t = OWN[cat](self:L(kind), kind, self:G())
        if t then return t end
    end
    return FS:Global(cat)
end

-- debuff type colors (Frame Style): [type] = { r, g, b }
function PR:DispelColors()
    return FS:DispelColors()
end

-- bar texture of a group (Frame Style > Bars & Font)
function PR:BarTexture(kind)
    kind = kind or "party"
    if FS:IsOwn("pr." .. kind, "bars") then return self:Statusbar(self:L(kind).health.texture) end
    local name = FS:Global("bars").texture
    if name and name ~= "" then return GUI.Media:Statusbar(name) end
    return GUI.Theme:Statusbar()
end

-------------------------------------------------------------------------------
-- Media helpers
-------------------------------------------------------------------------------
function PR:Statusbar(name)
    if name and name ~= "" then return GUI.Media:Statusbar(name) end
    local own = self:G().texture
    if own and own ~= "" then return GUI.Media:Statusbar(own) end
    return GUI.Theme:Statusbar()
end

-- text config -> font (per-text font / outline override, else the frame font
-- and default outline of Frame Style > Bars & Font of the group)
function PR:ApplyFont(fs, cfg, size, kind)
    if not fs then return end
    cfg = cfg or {}
    local T = GUI.Theme
    local b = self:Look(kind, "bars")
    local face = (cfg.font and cfg.font ~= "") and cfg.font or (b.font or "")
    local outline = cfg.outline
    if outline == nil or outline == "global" then outline = b.outline end
    T:ApplyFont(fs, size or cfg.size or 10, T:OutlineFlag(outline, nil), nil, (face ~= "") and face or nil)
end

-- class color of a unit (players and AI / NPC group members), nil otherwise
function PR:ClassColor(unit)
    if not unit then return end
    return GUI.Colors:UnitClassRGB(unit)
end

-- effective health coloring of a group: mode, colors {dark, missing, custom},
-- background mode (Frame Style > Health: global or the group's own).
-- the colors table is reused per kind (hot path: every health update); callers
-- must not keep it
local healthColors = {}
function PR:HealthSettings(kind)
    local hc = self:Look(kind, "health")
    local t = healthColors[kind or "party"]
    if not t then
        t = {}
        healthColors[kind or "party"] = t
    end
    t.dark, t.missing, t.custom = hc.darkColor, hc.missingColor, hc.customColor
    return hc.colorMode, t, hc.bgMode
end

-- does the mode bring its own background (Unit Frame rendering)?
function PR:HealthUsesSharedLook(mode, bgMode)
    return GUI.Colors:IsHealthMode(mode) and (mode == "darkgrey" or mode == "dark" or bgMode == "auto")
end

-------------------------------------------------------------------------------
-- Validation (also after profile switches / imports / section resets)
-------------------------------------------------------------------------------
local function ValidList(list, valid, fallback)
    local out, seen = {}, {}
    for _, v in ipairs(type(list) == "table" and list or {}) do
        if valid[v] and not seen[v] then seen[v] = true; out[#out + 1] = v end
    end
    for _, v in ipairs(fallback) do
        if not seen[v] then out[#out + 1] = v end
    end
    return out
end

-- keys of earlier versions that became part of newer ones (before defaults fill them)
local function UpgradeLegacy(l)
    if type(l) ~= "table" then return end
    local p = l.power
    if type(p) == "table" and p.borderStyle == nil and p.separator == false then p.borderStyle = "none" end
    local sh = type(l.absorbs) == "table" and l.absorbs.shield
    if type(sh) == "table" and sh.texture == nil and sh.style == "flat" then sh.texture = "flat" end
end

-- health model 2 (shared Unit Frame modes): once per profile. Fresh
-- profiles (new defaults, mode "darkgrey") follow the Unit Frame colors;
-- older profiles keep their look - the old "Dark" mode becomes the Unit
-- Frame mode that renders the same (the background sits on the button's
-- black backdrop, so color * alpha is the exact visible color).
local function UpgradeHealth(db)
    local g = db.general
    if type(g) ~= "table" or g.healthModel then return end
    local ph = type(db.party) == "table" and db.party.health
    local fresh = type(ph) == "table" and ph.colorMode == GUI.Colors.HEALTH_DEFAULTS.mode
    g.useUnitFrameColors = fresh and true or false
    if not fresh then
        for _, sec in pairs(db) do
            local h = type(sec) == "table" and sec.health
            if type(h) == "table" and h.colorMode == "dark" then
                local a = tonumber(h.bgAlpha) or 1
                local bg = type(h.bgColor) == "table" and h.bgColor or { 0.07, 0.07, 0.08 }
                local dk = type(h.darkColor) == "table" and h.darkColor or GUI.Colors.HEALTH_DEFAULTS.dark
                if h.bgMode == "class" then
                    h.colorMode = "dark"            -- class colored missing health
                elseif h.bgMode == "fill" then
                    h.colorMode = "darkgrey"
                    h.missingColor = { dk[1] * 0.25 * a, dk[2] * 0.25 * a, dk[3] * 0.25 * a }
                else
                    h.colorMode = "darkgrey"
                    h.missingColor = { bg[1] * a, bg[2] * a, bg[3] * a }
                end
            end
        end
    end
    g.healthModel = 2
end

function PR:Validate()
    local db = self.db
    if type(db) ~= "table" then return end
    -- "Hide Blizzard raid manager" moved to Quality of Life > Autohide (once:
    -- the key is removed afterwards and no longer part of the defaults)
    if type(db.general) == "table" and db.general.hideRaidManager ~= nil then
        local prof = GUI.db and GUI.db.profile
        local qol = prof and prof[self.key] == db and type(prof.qol) == "table" and prof.qol
        if db.general.hideRaidManager == true and qol then
            qol.autohide = type(qol.autohide) == "table" and qol.autohide or {}
            qol.autohide.raidManager = true
        end
        if qol or db.general.hideRaidManager ~= true then db.general.hideRaidManager = nil end
    end
    for _, kind in ipairs(self.KINDS) do UpgradeLegacy(db[kind]) end
    -- every top-level section (later files add their own, e.g. pets / boss)
    for k, v in pairs(DEFAULTS) do
        if type(v) == "table" then
            if type(db[k]) ~= "table" then db[k] = U.DeepCopy(v) end
            U.MergeDefaults(db[k], v)
        end
    end
    UpgradeHealth(db)
    -- role icon colors (once): letter colors changed by the user stay in use
    if type(db.general) == "table" and not db.general.roleIconModel then
        local D = { { 0.23, 0.51, 0.96 }, { 0.13, 0.79, 0.59 }, { 0.94, 0.39, 0.21 } }
        for _, sec in pairs(db) do
            local rc = type(sec) == "table" and type(sec.icons) == "table" and sec.icons.role
            if type(rc) == "table" then
                for i, key in ipairs({ "tankColor", "healerColor", "dpsColor" }) do
                    local c = rc[key]
                    if type(c) == "table" and (math.abs((c[1] or 0) - D[i][1]) > 0.01 or math.abs((c[2] or 0) - D[i][2]) > 0.01
                        or math.abs((c[3] or 0) - D[i][3]) > 0.01) then
                        rc.color = "custom"
                    end
                end
            end
        end
        db.general.roleIconModel = 1
    end
    for _, kind in ipairs(self.KINDS) do
        local l = db[kind]
        l.width = U.Clamp(tonumber(l.width) or 100, 20, 400)
        l.height = U.Clamp(tonumber(l.height) or 50, 10, 200)
        l.sort.roles = ValidList(l.sort.roles, { TANK = true, HEALER = true, DAMAGER = true },
            { "TANK", "HEALER", "DAMAGER" })
        l.power.separator = l.power.borderStyle ~= "none"
    end
    local r = db.raid
    local order, seen = {}, {}
    for _, g in ipairs(type(r.groupOrder) == "table" and r.groupOrder or {}) do
        g = tonumber(g)
        if g and g >= 1 and g <= 8 and not seen[g] then seen[g] = true; order[#order + 1] = g end
    end
    for g = 1, 8 do if not seen[g] then order[#order + 1] = g end end
    r.groupOrder = order
    for g = 1, 8 do if r.groups[g] == nil then r.groups[g] = true end end
end

function PR:OnInitialize()
    self:Validate()
end

-------------------------------------------------------------------------------
-- Refresh queue: settings changes re-layout every frame on the next frame
-------------------------------------------------------------------------------
local refreshPending, layoutPending = false, false

-- visuals of every button (sizes, colors, texts, icons)
function PR:Refresh()
    self.gen = self.gen + 1
    GUI:NotifySettingsChanged()
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(0, function()
        refreshPending = false
        PR:RefreshAll()
    end)
end

-- group layout (headers, positions, sorting, visibility) + visuals
function PR:RefreshLayout()
    if layoutPending then self:Refresh() return end
    layoutPending = true
    C_Timer.After(0, function()
        layoutPending = false
        GUI:RunOOC(function() PR:UpdateLayout() end, "pr-layout")
    end)
    self:Refresh()
end

function PR:RefreshAll()
    if not self.spawned then
        if self.RefreshPreview then self:RefreshPreview() end
        return
    end
    GUI:RunOOC(function()
        for frame in pairs(PR.frames) do PR:Step(PR.LayoutButton, PR, frame) end
        PR:Step(PR.ApplySizes, PR)
    end, "pr-refresh")
    -- non-protected visuals may change in combat as well
    for frame in pairs(self.frames) do
        self:Step(self.UpdateVisuals, self, frame)
    end
    -- the layout pass of the same frame may have built the preview already
    if self.RefreshPreview and self.previewGen ~= self.gen then self:RefreshPreview() end
end

-------------------------------------------------------------------------------
-- Copy settings party <-> raid (layout-specific keys stay)
-------------------------------------------------------------------------------
local COPY_SKIP = {
    enabled = true, sort = true, showSolo = true, growth = true, centered = true, smallRaid = true,
    unitGrowth = true, groupGrowth = true, groupSpacing = true, groupsPerLine = true, mergeGroups = true,
    groups = true, groupOrder = true, collapseEmpty = true, tiersHiddenGroups = true, tiers = true,
}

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

function PR:CopyLayout(from, to)
    if from == to then return end
    local src, dst = self:L(from), self:L(to)
    for k, v in pairs(src) do
        if not COPY_SKIP[k] and dst[k] ~= nil then
            if type(v) == "table" and type(dst[k]) == "table" then
                CopyInto(dst[k], v)
            else
                dst[k] = U.DeepCopy(v)
            end
        end
    end
    self:RefreshLayout()
    if self.QueueAuraRebuild then self:QueueAuraRebuild() end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
function PR:OnEnable()
    self:Validate()
    if self.DisposeBlizzard then self:Step(self.DisposeBlizzard, self) end
    GUI:RunOOC(function() PR:Spawn() end, "pr-spawn")

    GUI:On("THEME_CHANGED", self, function() PR:Refresh() end)
    -- global Frame Style changes (and own / global switches)
    -- (aura containers follow through their signature: texture / font / dispel colors)
    GUI:On("FRAMESTYLE_CHANGED", self, function() PR:Refresh() end)
    GUI:On("COLORS_CHANGED", self, function() PR:Refresh() end)
    GUI:On("PIXEL_SCALE_CHANGED", self, function() PR:Refresh() end)
    GUI:On("UNLOCK_CHANGED", self, function(_, _, unlocked)
        if PR.SetEditPreview then PR:SetEditPreview(unlocked) end
    end)
    GUI:On("PROFILE_SECTION_RESET", self, function(_, _, key)
        if key == PR.key then
            PR.db = GUI.db.profile[PR.key]
            PR:OnProfileChanged()
        end
    end)
end

function PR:OnProfileChanged()
    self:Validate()
    if self.QueueAuraRebuild then self:QueueAuraRebuild() end
    self:RefreshLayout()
end

function PR:Spawn()
    if self.spawned then return end
    if not (GUI.oUF and GUI.oUF.SpawnHeader) then
        self:Print("Group frames need oUF headers; not available on this client.")
        return
    end
    self.spawned = true
    self:CreateGroupFrames()
    self:RegisterEvents()
end

function PR:RegisterEvents()
    local function Roster() PR:OnRosterChanged() end
    self:RegisterEvent("GROUP_ROSTER_UPDATE", Roster)
    self:RegisterEvent("PLAYER_ROLES_ASSIGNED", Roster)
    self:RegisterEvent("PLAYER_ENTERING_WORLD", function()
        C_Timer.After(0.5, function() PR:OnRosterChanged(true) end)
    end)
    self:RegisterEvent("PLAYER_REGEN_ENABLED", function() PR:OnCombatEnd() end)
    self:RegisterEvent("PLAYER_REGEN_DISABLED", function() PR:OnCombatStart() end)
    self:RegisterEvent("PLAYER_TARGET_CHANGED", function() PR:UpdateTargetHighlights() end)
    self:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED", function(_, _, unit)
        if unit == "player" then
            if PR.UpdateRangeSpells then PR:UpdateRangeSpells() end
            Roster()
        end
    end)
    self:RegisterEvent("UNIT_NAME_UPDATE", function(_, _, unit)
        -- sorted name lists depend on names (group units only: this event
        -- also fires for every nameplate unit, e.g. crowds in cities)
        if not PR.sortUsesNames or type(unit) ~= "string" or issecretvalue(unit) then return end
        if unit == "player" or unit:find("^party") or unit:find("^raid") then PR:QueueSortUpdate() end
    end)
end

function PR:OnCombatStart()
    self.inCombat = true
    if self.HidePreviewForCombat then self:HidePreviewForCombat() end
    for frame in pairs(self.frames) do self:UpdateCombatIcons(frame) end
end

local function DeferredLayout()
    GUI:RunOOC(function() PR:UpdateLayout() end, "pr-layout")
end

function PR:OnCombatEnd()
    self.inCombat = false
    if self.layoutDirty then
        self.layoutDirty = nil
        -- staggered off the PLAYER_REGEN_ENABLED frame (combat queue replay
        -- + ~20 module handlers land there); RunOOC re-queues it if combat
        -- starts again within the delay
        C_Timer.After(0.15, DeferredLayout)
    end
    for frame in pairs(self.frames) do self:UpdateCombatIcons(frame) end
end

