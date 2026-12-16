-------------------------------------------------------------------------------
-- GravityUI - Frame Style
--
-- One place for the look shared by the Unit Frames and every Party & Raid
-- frame group (party, raid, extra frames, co-tank, pets, targets, healable
-- NPCs). Per category every frame group ("scope") uses the global style or
-- its own values ("Use own style").
--
-- Data (profile.framestyle):
--   model         migration flag (0 = not migrated yet)
--   health        colorMode, darkColor, missingColor, customColor, gradient
--                 { low, mid, high }, bgMode, bgColor, bgAlpha, opacity
--   absorbs       GUI.Absorbs schema (Core\Absorbs.lua)
--   bars          texture ("" = theme), smooth, font ("" = theme),
--                 outline ("global" = theme outline)
--   range         alpha (out of range opacity)
--   dispel        overlay, alpha, border, icon { enabled, size, point, x, y }
--   dispelColors  [Magic | Curse | Disease | Poison | Bleed] = { r, g, b }
--                 (global only - there was always just one set)
--   status        offlineColor, deadColor, dimDeadOffline (global only:
--                 offline / dead players on every unit and group frame)
--   role          style, color, tankColor, healerColor, dpsColor, text
-- The own / global switch lives with the frame group (travels with its
-- copy, export and reset):
--   unitframes.ownStyle             = { health, absorbs, bars }
--   unitframes.units.<u>.ownStyle   = { range, dispel, role }
--   partyraid.<kind>.ownStyle       = { health, absorbs, bars, range, dispel, role }
-- true = own values, false = global, nil = not decided yet (migration).
-- Scope ids: "uf" (unit frames, module wide), "uf.<unit>", "pr.<kind>".
--
-- Modes stay with the frames (dispel on / only mine, role icon on / size /
-- anchor, range fade on): only the look is shared.
--
--   FS:Root()               profile.framestyle (migrated on first use)
--   FS:Global(cat)          global table of a category
--   FS:IsOwn(id, cat)       does the scope use its own values?
--   FS:Get(id, cat)         the values the scope shows (own view or global)
--   FS:SetOwn(id, cat, on)  switch (on: starts from a copy of the global look)
--   FS:Changed(cat)         after a change of the global style
--   FS:DispelColor(dtype)   -> r, g, b
--   FS:StatusColors()       -> { offlineColor, deadColor, dimDeadOffline }
--
-- Migration (once per profile, again after imports / profile switches /
-- section resets): the look every scope shows today is compared; what most
-- frame groups show becomes global (the unit frames vote once), groups that
-- differ keep their values as own style. Nothing changes visually. The old
-- links "Use Unit Frames health colors" (partyraid.general.useUnitFrameColors)
-- and "Same look as Party & Raid" (unitframes.dispelLikeGroup) are only read
-- by the migration (kept for older strings).
-- model 2: the offline / dead colors and "Dim dead / offline members" moved
-- from Party & Raid > General (partyraid.general.offlineColor / deadColor /
-- dimDeadOffline, kept for older strings, no longer read) to status.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local C = GUI.Colors

local FS = { gen = 1, MODEL = 2, forceGlobal = {} }
GUI.FrameStyle = FS

local function Copy(t) return U.DeepCopy(t) end

local HD = C.HEALTH_DEFAULTS
local DEFAULTS = {
    model   = 0,
    health  = {
        colorMode    = HD.mode,
        darkColor    = Copy(HD.dark),
        missingColor = Copy(HD.missing),
        customColor  = Copy(HD.custom),
        gradient     = { low = { 0.9, 0.15, 0.15 }, mid = { 0.95, 0.85, 0.2 }, high = { 0.15, 0.8, 0.25 } },
        bgMode       = "auto",
        bgColor      = { 0.07, 0.07, 0.08 },
        bgAlpha      = 0.9,
        opacity      = 1,
    },
    absorbs = GUI.Absorbs.Defaults(),
    bars    = { texture = "", smooth = true, font = "", outline = "global" },
    range   = { alpha = 0.4 },
    dispel  = { overlay = "fill", alpha = 0.5, border = 2,
                icon = { enabled = false, size = 16, point = "TOPRIGHT", x = -2, y = -2 } },
    dispelColors = Copy(C.DISPEL_DEFAULTS),
    -- (defaults as Party & Raid had them)
    status  = { offlineColor = { 0.4, 0.4, 0.4 }, deadColor = { 0.3, 0.12, 0.12 }, dimDeadOffline = true },
    role    = { style = "gravity", color = "role", tankColor = { 0.23, 0.51, 0.96 },
                healerColor = { 0.13, 0.79, 0.59 }, dpsColor = { 0.94, 0.39, 0.21 }, text = false },
}
FS.DEFAULTS = DEFAULTS
GUI:RegisterDefaults("framestyle", DEFAULTS)

-------------------------------------------------------------------------------
-- Categories and scopes (in tiebreak order: raid, party, unit frames, extra,
-- co-tank, pets, targets, healable NPCs)
-------------------------------------------------------------------------------
FS.CATS = { "health", "absorbs", "bars", "range", "dispel", "role" }
local MODULE_WIDE = { "pr.raid", "pr.party", "uf", "pr.extra", "pr.cotank", "pr.pets", "pr.targets", "pr.boss" }
local SCOPES = {
    health  = MODULE_WIDE,
    absorbs = MODULE_WIDE,
    bars    = MODULE_WIDE,
    -- (the player frame is never out of range; targets / healable NPCs have no range fade)
    range   = { "pr.raid", "pr.party", "uf.target", "uf.targettarget", "uf.focus", "uf.focustarget", "uf.pet",
                "uf.boss", "uf.arena", "pr.extra", "pr.cotank", "pr.pets" },
    dispel  = { "pr.raid", "pr.party", "uf.player", "uf.target", "uf.targettarget", "uf.focus", "uf.focustarget",
                "uf.pet", "uf.boss", "uf.arena", "pr.extra", "pr.cotank", "pr.pets", "pr.boss" },
    -- (frames with role icon options)
    role    = { "pr.raid", "pr.party", "uf.player", "uf.target", "uf.targettarget", "uf.focus", "uf.focustarget",
                "pr.extra", "pr.cotank" },
}
FS.SCOPES = SCOPES
local IN_CAT = {}
for cat, list in pairs(SCOPES) do
    IN_CAT[cat] = {}
    for _, id in ipairs(list) do IN_CAT[cat][id] = true end
end

-- options page tab of a category
FS.TAB = { health = "health", absorbs = "absorbs", bars = "bars", range = "dispel", dispel = "dispel", role = "role" }
FS.CAT_LABEL = { health = "Health", absorbs = "Absorbs & Prediction", bars = "Bars & Font", range = "Out of Range",
                 dispel = "Dispel Highlight", role = "Role Icons" }

FS.LABELS = {
    uf = "Unit Frames",
    ["uf.player"] = "Player", ["uf.target"] = "Target", ["uf.targettarget"] = "Target of Target",
    ["uf.focus"] = "Focus", ["uf.focustarget"] = "Focus Target", ["uf.pet"] = "Pet", ["uf.boss"] = "Boss",
    ["uf.arena"] = "Arena",
    ["pr.party"] = "Party", ["pr.raid"] = "Raid", ["pr.extra"] = "Extra Frames", ["pr.cotank"] = "Co-Tank",
    ["pr.pets"] = "Pets", ["pr.targets"] = "Targets", ["pr.boss"] = "Healable NPCs",
}

local INFO = {}   -- [id] = { mod = "uf" | "pr", key = unit / kind (nil: module wide) }
local function Info(id)
    local i = INFO[id]
    if not i then
        local mod, key = id:match("^(%a+)%.(.+)$")
        i = { mod = mod or id, key = key }
        INFO[id] = i
    end
    return i
end
FS.Info = function(_, id) return Info(id) end

function FS:Label(id) return self.LABELS[id] or id end
function FS:HasScope(id, cat) return (IN_CAT[cat] and IN_CAT[cat][id]) and true or false end
function FS:ModuleKey(id) return Info(id).mod == "uf" and "unitframes" or "partyraid" end

-- shown in the options (module of this client, arena frames only on Retail)
function FS:Available(id)
    local i = Info(id)
    if i.mod == "uf" then
        if not GUI:IsModuleSupported("UnitFrames") then return false end
        if i.key == "arena" then
            local UF = GUI:GetModule("UnitFrames")
            return UF and UF.ARENA_SUPPORTED and true or false
        end
        return true
    end
    return GUI:IsModuleSupported("PartyRaid")
end

-------------------------------------------------------------------------------
-- Settings access (plain profile tables: works with modules turned off)
-------------------------------------------------------------------------------
local function Profile()
    local db = GUI.db
    return db and db.profile
end

-- table of a scope (holds its ownStyle); p may be a pseudo profile { unitframes = t } / { partyraid = t }
local function Owner(id, p)
    p = p or Profile()
    if type(p) ~= "table" then return nil end
    local i = Info(id)
    if i.mod == "uf" then
        local uf = p.unitframes
        if type(uf) ~= "table" then return nil end
        if not i.key then return uf end
        local t = type(uf.units) == "table" and uf.units[i.key]
        return type(t) == "table" and t or nil
    end
    local pr = p.partyraid
    local t = type(pr) == "table" and pr[i.key]
    return type(t) == "table" and t or nil
end
FS.Owner = function(_, id, p) return Owner(id, p) end

local function General(p)
    local pr = type(p) == "table" and p.partyraid
    local g = type(pr) == "table" and pr.general
    return type(g) == "table" and g or nil
end

-- live views of the own values in the shared schema (options edit them)
local function FieldProxy(id, map, fixed)
    return setmetatable({}, {
        __index = function(_, k)
            if fixed and fixed[k] ~= nil then return fixed[k] end
            local f, o = map[k], Owner(id)
            if f and o then return o[f] end
        end,
        __newindex = function(_, k, v)
            local f, o = map[k], Owner(id)
            if f and o then o[f] = v end
        end,
    })
end

local UF_HEALTH = { colorMode = "healthColorMode", darkColor = "darkHealthColor", missingColor = "missingHealthColor",
                    customColor = "customHealthColor" }
local UF_BARS = { texture = "barTexture", smooth = "smooth", font = "font", outline = "fontOutline" }

-- Party & Raid: texture per group, smooth / font / outline module wide (General)
local function PRBarsProxy(id)
    return setmetatable({}, {
        __index = function(_, k)
            local o = Owner(id)
            if not o then return nil end
            if k == "texture" then
                local h = o.health
                return type(h) == "table" and h.texture or ""
            end
            local g = General(Profile())
            if not g then return nil end
            if k == "outline" then return g.outline or "global" end
            if k == "smooth" or k == "font" then return g[k] end
        end,
        __newindex = function(_, k, v)
            local o = Owner(id)
            if not o then return end
            if k == "texture" then
                if type(o.health) == "table" then o.health.texture = v end
                return
            end
            local g = General(Profile())
            if g and (k == "outline" or k == "smooth" or k == "font") then g[k] = v end
        end,
    })
end

local DIRECT = {
    health  = function(o, i) return i.mod == "pr" and o.health or nil end,
    absorbs = function(o) return o.absorbs end,
    range   = function(o, i) return i.mod == "pr" and o.range or nil end,
    dispel  = function(o) return o.dispel end,
    role    = function(o, i)
        if i.mod == "uf" then return o.role end
        return type(o.icons) == "table" and o.icons.role or nil
    end,
}

local views = {}
local function OwnView(id, cat)
    local i = Info(id)
    if (cat == "health" and i.mod == "uf") or cat == "bars" or (cat == "range" and i.mod == "uf") then
        if not Owner(id) then return nil end
        local key = id .. ":" .. cat
        local v = views[key]
        if not v then
            if cat == "health" then
                v = FieldProxy(id, UF_HEALTH, { bgMode = "auto" })
            elseif cat == "bars" then
                v = (i.mod == "uf") and FieldProxy(id, UF_BARS) or PRBarsProxy(id)
            else
                v = FieldProxy(id, { alpha = "rangeAlpha" })
            end
            views[key] = v
        end
        return v
    end
    local o = Owner(id)
    local t = o and DIRECT[cat] and DIRECT[cat](o, i)
    return type(t) == "table" and t or nil
end
FS.OwnView = function(_, id, cat) return OwnView(id, cat) end

-------------------------------------------------------------------------------
-- Public access
-------------------------------------------------------------------------------
function FS:Root()
    local p = Profile()
    if type(p) ~= "table" then return DEFAULTS end
    if self.checked ~= p then self:Ensure() end
    local fs = p.framestyle
    return type(fs) == "table" and fs or DEFAULTS
end

function FS:Global(cat)
    local t = self:Root()[cat]
    if type(t) ~= "table" then t = DEFAULTS[cat] end
    return t
end

-- scopes outside a category (e.g. the targets' range fade) always use their own values
function FS:IsOwn(id, cat)
    local set = IN_CAT[cat]
    if not (set and set[id]) then return true end
    local p = Profile()
    if type(p) ~= "table" then return false end
    if self.checked ~= p then self:Ensure() end
    local o = Owner(id, p)
    local os = o and o.ownStyle
    return type(os) == "table" and os[cat] == true
end

function FS:Get(id, cat)
    if self:IsOwn(id, cat) then
        local v = OwnView(id, cat)
        if v then return v end
    end
    return self:Global(cat)
end

function FS:DispelColors()
    local t = self:Root().dispelColors
    return type(t) == "table" and t or DEFAULTS.dispelColors
end

function FS:DispelColor(dtype)
    local c = self:DispelColors()[dtype]
    if type(c) ~= "table" or not c[3] then c = C.DISPEL_DEFAULTS[dtype] or { 1, 1, 1 } end
    return c[1], c[2], c[3]
end

-- offline / dead players (every unit and group frame)
function FS:StatusColors()
    local t = self:Root().status
    if type(t) ~= "table" then return DEFAULTS.status end
    if type(t.offlineColor) ~= "table" or type(t.deadColor) ~= "table" then
        U.MergeDefaults(t, DEFAULTS.status)
    end
    return t
end

function FS:Changed(cat)
    self.gen = self.gen + 1
    GUI:Fire("FRAMESTYLE_CHANGED", cat)
    GUI:NotifySettingsChanged()
end

-- does any scope of a module ("uf" / "pr") use its own values (exceptId skipped)?
function FS:AnyOwn(mod, cat, exceptId)
    for _, id in ipairs(SCOPES[cat] or {}) do
        if id ~= exceptId and Info(id).mod == mod and self:IsOwn(id, cat) then return true end
    end
    return false
end

-------------------------------------------------------------------------------
-- Effective values: what a scope shows, as a plain table in the shared
-- schema (fields a scope does not know are left out)
-------------------------------------------------------------------------------
local function Col(c, d)
    if type(c) == "table" and type(c[1]) == "number" then return { c[1], c[2] or 0, c[3] or 0 } end
    d = d or { 1, 1, 1 }
    return { d[1], d[2], d[3] }
end

local function Num(v, d)
    v = tonumber(v)
    if v == nil then return d end
    return v
end

local OWN_EFF = {}
OWN_EFF.health = function(i, o)
    local D = DEFAULTS.health
    if i.mod == "uf" then
        return { colorMode = o.healthColorMode or D.colorMode, darkColor = Col(o.darkHealthColor, D.darkColor),
                 missingColor = Col(o.missingHealthColor, D.missingColor),
                 customColor = Col(o.customHealthColor, D.customColor), bgMode = "auto" }
    end
    local h = type(o.health) == "table" and o.health or {}
    local gr = type(h.gradient) == "table" and h.gradient or {}
    return {
        colorMode = h.colorMode or D.colorMode, darkColor = Col(h.darkColor, D.darkColor),
        missingColor = Col(h.missingColor, D.missingColor), customColor = Col(h.customColor, D.customColor),
        gradient = { low = Col(gr.low, D.gradient.low), mid = Col(gr.mid, D.gradient.mid), high = Col(gr.high, D.gradient.high) },
        bgMode = h.bgMode or "auto", bgColor = Col(h.bgColor, D.bgColor), bgAlpha = Num(h.bgAlpha, D.bgAlpha),
        opacity = Num(h.opacity, 1),
    }
end
OWN_EFF.absorbs = function(_, o)
    local t = Copy(type(o.absorbs) == "table" and o.absorbs or {})
    GUI.Absorbs.Fill(t)
    return t
end
OWN_EFF.bars = function(i, o, p)
    if i.mod == "uf" then
        return { texture = o.barTexture or "", smooth = o.smooth ~= false, font = o.font or "",
                 outline = o.fontOutline or "global" }
    end
    local g = General(p) or {}
    local h = type(o.health) == "table" and o.health or {}
    local tex = h.texture
    if tex == nil or tex == "" then tex = g.texture or "" end
    return { texture = tex, smooth = g.smooth ~= false, font = g.font or "", outline = g.outline or "global" }
end
OWN_EFF.range = function(i, o)
    if i.mod == "uf" then return { alpha = Num(o.rangeAlpha, 0.45) } end
    local r = type(o.range) == "table" and o.range or {}
    return { alpha = Num(r.alpha, 0.4) }
end
OWN_EFF.dispel = function(i, o)
    local D = DEFAULTS.dispel
    local d = type(o.dispel) == "table" and o.dispel or {}
    local ic = type(d.icon) == "table" and d.icon or {}
    return {
        overlay = d.overlay or D.overlay, alpha = Num(d.alpha, (i.mod == "uf") and 0.35 or D.alpha),
        border = Num(d.border, D.border),
        icon = { enabled = ic.enabled and true or false, size = Num(ic.size, 16), point = ic.point or "TOPRIGHT",
                 x = Num(ic.x, -2), y = Num(ic.y, -2) },
    }
end
OWN_EFF.role = function(i, o)
    local D = DEFAULTS.role
    local r = (i.mod == "uf") and o.role or (type(o.icons) == "table" and o.icons.role)
    r = type(r) == "table" and r or {}
    local t = { style = r.style or D.style, color = r.color or D.color, tankColor = Col(r.tankColor, D.tankColor),
                healerColor = Col(r.healerColor, D.healerColor), dpsColor = Col(r.dpsColor, D.dpsColor) }
    if i.mod == "pr" then t.text = r.text and true or false end
    return t
end

-- the global values as a scope shows them (Unit Frames cannot draw the
-- gradient modes or own backgrounds: class color / automatic background)
local function GlobalEff(i, cat, fs)
    local src = type(fs) == "table" and fs[cat]
    local t = Copy(type(src) == "table" and src or DEFAULTS[cat])
    if cat == "health" and i.mod == "uf" then
        if not C:IsHealthMode(t.colorMode) then t.colorMode = "class" end
        t.bgMode = "auto"
    end
    return t
end
FS.GlobalEff = function(_, id, cat, fs) return GlobalEff(Info(id), cat, fs or FS:Root()) end

-- full: ignore the switches (first migration: everything as it was before)
local Eff
local function Legacy(i, cat, o, p, fs, full)
    local e = OWN_EFF[cat](i, o, p)
    if cat == "health" and i.mod == "pr" then
        -- "Use Unit Frames health colors": mode + colors of the unit frames, automatic background
        local g = General(p)
        local uf = p.unitframes
        if g and g.useUnitFrameColors and type(uf) == "table" and uf.healthColorMode then
            local u = Eff("uf", "health", p, fs, full)
            if u then
                e.colorMode, e.darkColor, e.missingColor, e.customColor = u.colorMode, Copy(u.darkColor),
                    Copy(u.missingColor), Copy(u.customColor)
                e.bgMode = "auto"
                e.__bridge = true
            end
        end
    elseif cat == "dispel" and i.mod == "uf" then
        -- "Same look as Party & Raid": the look of the party frames
        local uf = p.unitframes
        if type(uf) == "table" and uf.dispelLikeGroup ~= false then
            local pe = Eff("pr.party", "dispel", p, fs, full)
            if pe then
                pe.__bridge = true
                return pe
            end
        end
    end
    return e
end

Eff = function(id, cat, p, fs, full)
    local o = Owner(id, p)
    if not o then return nil end
    local i = Info(id)
    if not full and IN_CAT[cat][id] then
        local os = o.ownStyle
        local dec
        if type(os) == "table" then dec = os[cat] end
        if dec == false then return GlobalEff(i, cat, fs) end
        if dec == true then return OWN_EFF[cat](i, o, p) end
    end
    return Legacy(i, cat, o, p, fs, full)
end
FS.Effective = function(_, id, cat, p, full)
    p = p or Profile()
    return Eff(id, cat, p, (type(p) == "table" and type(p.framestyle) == "table") and p.framestyle or DEFAULTS, full)
end

-------------------------------------------------------------------------------
-- Comparison: only what is visible (gradient colors only in gradient modes,
-- the background only where the mode uses one ...). Colors with the
-- tolerance of the color settings.
-------------------------------------------------------------------------------
local ABSORB_PATHS = {}
for sub, t in pairs(GUI.Absorbs.DEFAULTS) do
    for k in pairs(t) do
        if not (sub == "shield" and k == "mode") then ABSORB_PATHS[#ABSORB_PATHS + 1] = { sub, k } end   -- (mode: nameplates only)
    end
end
table.sort(ABSORB_PATHS, function(a, b) return (a[1] .. "." .. a[2]) < (b[1] .. "." .. b[2]) end)

local REL = {
    health = function(t)
        local m = t.colorMode
        local out = { "colorMode", "opacity" }
        if m == "darkgrey" then
            out[#out + 1] = "darkColor"; out[#out + 1] = "missingColor"
        elseif m == "dark" then
            out[#out + 1] = "darkColor"
        else
            if m == "custom" then
                out[#out + 1] = "customColor"
            elseif m == "gradient" then
                out[#out + 1] = { "gradient", "low" }; out[#out + 1] = { "gradient", "mid" }; out[#out + 1] = { "gradient", "high" }
            elseif m == "classGradient" then
                out[#out + 1] = { "gradient", "low" }; out[#out + 1] = { "gradient", "mid" }
            end
            out[#out + 1] = "bgMode"
            if t.bgMode ~= "auto" then out[#out + 1] = "bgColor"; out[#out + 1] = "bgAlpha" end
        end
        return out
    end,
    absorbs = function() return ABSORB_PATHS end,
    bars = function() return { "texture", "smooth", "font", "outline" } end,
    range = function() return { "alpha" } end,
    dispel = function(t)
        local out = { "overlay", "border", { "icon", "enabled" } }
        if t.overlay ~= "none" then out[#out + 1] = "alpha" end
        if type(t.icon) == "table" and t.icon.enabled then
            out[#out + 1] = { "icon", "size" }; out[#out + 1] = { "icon", "point" }
            out[#out + 1] = { "icon", "x" }; out[#out + 1] = { "icon", "y" }
        end
        return out
    end,
    role = function(t)
        local out = { "style", "text" }
        if t.style == "gravity" or t.text then
            out[#out + 1] = "color"
            if t.color == "custom" then
                out[#out + 1] = "tankColor"; out[#out + 1] = "healerColor"; out[#out + 1] = "dpsColor"
            end
        end
        return out
    end,
}

-- fields a scope type does not have (not compared for it)
local UNKNOWN = {
    uf = { health = { gradient = true, bgColor = true, bgAlpha = true, opacity = true }, role = { text = true } },
}

local function Same(a, b)
    if type(a) == "number" and type(b) == "number" then return math.abs(a - b) < 0.002 end
    if type(a) == "table" and type(b) == "table" then
        for k = 1, 3 do
            if not Same(a[k], b[k]) then return false end
        end
        return true
    end
    return a == b
end

local function GetPath(t, path)
    if type(t) ~= "table" then return nil end
    if type(path) == "string" then return t[path] end
    local v = t
    for _, k in ipairs(path) do
        if type(v) ~= "table" then return nil end
        v = v[k]
    end
    return v
end

local function Equal(e, target, mod, cat)
    if type(e) ~= "table" or type(target) ~= "table" then return false end
    local unk = UNKNOWN[mod] and UNKNOWN[mod][cat]
    for _, path in ipairs(REL[cat](target)) do
        local head = (type(path) == "string") and path or path[1]
        if not (unk and unk[head]) then
            if not Same(GetPath(e, path), GetPath(target, path)) then return false end
        end
    end
    return true
end
FS.Equal = function(_, e, target, mod, cat) return Equal(e, target, mod, cat) end

local function Full(e, cat)
    local t = Copy(e)
    t.__bridge = nil
    U.MergeDefaults(t, DEFAULTS[cat])
    return t
end

-------------------------------------------------------------------------------
-- Writing values into the own settings of a scope (bridged values at the
-- migration, "Use own style" starting from the global look, exports)
-------------------------------------------------------------------------------
local function SetCol(t, k, c)
    if type(c) == "table" and c[1] then t[k] = { c[1], c[2], c[3] } end
end

local function CopyInto(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            CopyInto(dst[k], v)
        else
            dst[k] = v
        end
    end
end

local WRITE = {}
WRITE.health = function(i, o, s)
    if i.mod == "uf" then
        o.healthColorMode = C:IsHealthMode(s.colorMode) and s.colorMode or "class"
        SetCol(o, "darkHealthColor", s.darkColor)
        SetCol(o, "missingHealthColor", s.missingColor)
        SetCol(o, "customHealthColor", s.customColor)
        return
    end
    if type(o.health) ~= "table" then o.health = {} end
    local h = o.health
    if s.colorMode then h.colorMode = s.colorMode end
    SetCol(h, "darkColor", s.darkColor)
    SetCol(h, "missingColor", s.missingColor)
    SetCol(h, "customColor", s.customColor)
    if type(s.gradient) == "table" then
        if type(h.gradient) ~= "table" then h.gradient = {} end
        SetCol(h.gradient, "low", s.gradient.low)
        SetCol(h.gradient, "mid", s.gradient.mid)
        SetCol(h.gradient, "high", s.gradient.high)
    end
    if s.bgMode then h.bgMode = s.bgMode end
    SetCol(h, "bgColor", s.bgColor)
    if s.bgAlpha then h.bgAlpha = s.bgAlpha end
    if s.opacity then h.opacity = s.opacity end
end
WRITE.absorbs = function(_, o, s)
    if type(o.absorbs) ~= "table" then o.absorbs = {} end
    local sh = o.absorbs.shield
    local mode = type(sh) == "table" and sh.mode or nil
    local src = Copy(s)
    src.__bridge = nil
    CopyInto(o.absorbs, src)
    if mode ~= nil then o.absorbs.shield.mode = mode end
end
-- opts.general: Party & Raid smooth / font / outline are module wide (only
-- written while no other group has its own bar style)
WRITE.bars = function(i, o, s, p, opts)
    if i.mod == "uf" then
        o.barTexture, o.smooth, o.font, o.fontOutline = s.texture or "", s.smooth ~= false, s.font or "",
            s.outline or "global"
        return
    end
    local g = General(p)
    if opts and opts.general and g then
        g.smooth, g.font, g.outline = s.smooth ~= false, s.font or "", s.outline or "global"
    end
    if type(o.health) == "table" then
        local tex = s.texture or ""
        -- "" = the module texture here: the theme texture by name keeps the look
        if tex == "" and g and g.texture and g.texture ~= "" then
            local cur = Profile()
            local th = type(cur) == "table" and cur.theme
            tex = type(th) == "table" and th.statusbar or ""
        end
        o.health.texture = tex
    end
end
WRITE.range = function(i, o, s)
    if i.mod == "uf" then
        o.rangeAlpha = s.alpha
    else
        if type(o.range) ~= "table" then o.range = {} end
        o.range.alpha = s.alpha
    end
end
WRITE.dispel = function(_, o, s)
    if type(o.dispel) ~= "table" then o.dispel = {} end
    local d = o.dispel
    d.overlay, d.alpha, d.border = s.overlay, s.alpha, s.border
    if type(d.icon) ~= "table" then d.icon = {} end
    CopyInto(d.icon, type(s.icon) == "table" and s.icon or {})
end
WRITE.role = function(i, o, s)
    local r = (i.mod == "uf") and o.role or (type(o.icons) == "table" and o.icons.role)
    if type(r) ~= "table" then return end
    r.style, r.color = s.style, s.color
    SetCol(r, "tankColor", s.tankColor)
    SetCol(r, "healerColor", s.healerColor)
    SetCol(r, "dpsColor", s.dpsColor)
    if i.mod == "pr" and s.text ~= nil then r.text = s.text and true or false end
end

local function WriteOwn(id, cat, s, p, opts)
    local o = Owner(id, p)
    if o and s then WRITE[cat](Info(id), o, s, p, opts) end
end

local function ValidDispelColors(t)
    local out = Copy(C.DISPEL_DEFAULTS)
    if type(t) == "table" then
        for _, dt in ipairs(C.DISPEL_TYPES) do
            local c = t[dt]
            if type(c) == "table" and type(c[1]) == "number" and c[3] then out[dt] = { c[1], c[2], c[3] } end
        end
    end
    return out
end

-- status values from Party & Raid > General (missing / broken ones: defaults)
local function ValidStatus(g)
    local D = DEFAULTS.status
    g = type(g) == "table" and g or {}
    local function C3(c, d)
        if type(c) == "table" and type(c[1]) == "number" and type(c[2]) == "number" and type(c[3]) == "number" then
            return { c[1], c[2], c[3] }
        end
        return { d[1], d[2], d[3] }
    end
    local dim = D.dimDeadOffline
    if g.dimDeadOffline ~= nil then dim = g.dimDeadOffline and true or false end
    return { offlineColor = C3(g.offlineColor, D.offlineColor), deadColor = C3(g.deadColor, D.deadColor),
             dimDeadOffline = dim }
end

-------------------------------------------------------------------------------
-- Migration
-------------------------------------------------------------------------------
-- per-unit categories: the unit frames vote once, with their most common value
local function UFGroupRep(cat, effs)
    local best, bestN
    for _, id in ipairs(SCOPES[cat]) do
        local e = effs[id]
        if e and Info(id).mod == "uf" then
            local cand = Full(e, cat)
            local n = 0
            for _, id2 in ipairs(SCOPES[cat]) do
                local e2 = effs[id2]
                if e2 and Info(id2).mod == "uf" and Equal(e2, cand, "uf", cat) then n = n + 1 end
            end
            if not bestN or n > bestN then best, bestN = cand, n end
        end
    end
    return best
end

-- value most frame groups show (ties: the earlier group in the scope order)
local function Choose(cat, effs)
    local voters, ufDone = {}, false
    for _, id in ipairs(SCOPES[cat]) do
        local e = effs[id]
        if e then
            local i = Info(id)
            if i.mod == "uf" and i.key then
                if not ufDone then
                    ufDone = true
                    local rep = UFGroupRep(cat, effs)
                    if rep then voters[#voters + 1] = { rep = rep, mod = "uf" } end
                end
            else
                voters[#voters + 1] = { rep = Full(e, cat), mod = i.mod }
            end
        end
    end
    local best, bestN
    for _, c in ipairs(voters) do
        local n = 0
        for _, v in ipairs(voters) do
            if Equal(v.rep, c.rep, v.mod, cat) then n = n + 1 end
        end
        if not bestN or n > bestN then best, bestN = c.rep, n end
    end
    return best
end
FS.Choose = function(_, cat, effs) return Choose(cat, effs) end

local function Decide(id, cat, e, global, p)
    local o = Owner(id, p)
    if not o then return end
    local i = Info(id)
    local own = not Equal(e, global, i.mod, cat)
    if type(o.ownStyle) ~= "table" then o.ownStyle = {} end
    o.ownStyle[cat] = own
    -- the value came from an old link (unit frame colors / party dispel look): keep it as own value
    if own and e.__bridge then WRITE[cat](i, o, e, p) end
    return own
end

local function Migrate(p, fs)
    for _, cat in ipairs(FS.CATS) do
        local effs = {}
        for _, id in ipairs(SCOPES[cat]) do effs[id] = Eff(id, cat, p, fs, true) end
        local global = Choose(cat, effs) or Copy(DEFAULTS[cat])
        global.__bridge = nil
        fs[cat] = global
        for _, id in ipairs(SCOPES[cat]) do
            if effs[id] then Decide(id, cat, effs[id], global, p) end
        end
    end
    -- the debuff type colors lived in Party & Raid > General
    fs.dispelColors = ValidDispelColors(General(p) and General(p).dispelColors)
end

-- scopes without a decision (sections imported from older strings, module
-- resets): compared with the global style
local function Adopt(p, fs)
    local changed, prDispel = false, false
    for _, cat in ipairs(FS.CATS) do
        for _, id in ipairs(SCOPES[cat]) do
            local o = Owner(id, p)
            if o and not (type(o.ownStyle) == "table" and o.ownStyle[cat] ~= nil) then
                local i = Info(id)
                local key = (i.mod == "uf") and "unitframes" or "partyraid"
                if FS.forceGlobal[key] then
                    if type(o.ownStyle) ~= "table" then o.ownStyle = {} end
                    o.ownStyle[cat] = false
                else
                    local e = Eff(id, cat, p, fs, false)
                    if e then
                        Decide(id, cat, e, fs[cat], p)
                        if cat == "dispel" and i.mod == "pr" then prDispel = true end
                    end
                end
                changed = true
            end
        end
    end
    -- a Party & Raid section of an older string brings its debuff type colors
    -- and its offline / dead colors along
    if prDispel then
        local g = General(p)
        if g and type(g.dispelColors) == "table" then fs.dispelColors = ValidDispelColors(g.dispelColors) end
        if g and (g.offlineColor ~= nil or g.deadColor ~= nil or g.dimDeadOffline ~= nil) then
            fs.status = ValidStatus(g)
        end
    end
    return changed
end

-- the module data is validated first (older keys converted, defaults filled)
local function PrepareModules(p)
    local UF = GUI:GetModule("UnitFrames")
    if UF and UF.OnInitialize and UF:IsSupported() and type(p.unitframes) == "table" then
        UF.db = p.unitframes
        local ok, err = pcall(UF.OnInitialize, UF)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
    local PR = GUI:GetModule("PartyRaid")
    if PR and PR.Validate and PR:IsSupported() and type(p.partyraid) == "table" then
        PR.db = p.partyraid
        local ok, err = pcall(PR.Validate, PR)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

function FS:Ensure()
    local p = Profile()
    if type(p) ~= "table" or self.busy then return end
    self.busy = true
    local migrated = false
    local ok, err = pcall(function()
        if type(p.framestyle) ~= "table" then p.framestyle = {} end
        local fs = p.framestyle
        U.MergeDefaults(fs, DEFAULTS)
        PrepareModules(p)
        local model = tonumber(fs.model) or 0
        if model < 1 then
            Migrate(p, fs)
            migrated = true
        else
            migrated = Adopt(p, fs)
        end
        -- model 2: offline / dead colors came from Party & Raid > General
        if model < 2 then
            fs.status = ValidStatus(General(p))
            migrated = true
        end
        fs.model = FS.MODEL
    end)
    self.checked = p
    self.busy = false
    for k in pairs(self.forceGlobal) do self.forceGlobal[k] = nil end
    if not ok and geterrorhandler then geterrorhandler()(err) end
    -- frames drawn before the migration: repaint once
    if migrated and GUI.loggedIn and C_Timer then
        C_Timer.After(0, function() FS:Changed() end)
    end
end

-- next use checks the profile again (imports, profile switches)
function FS:Invalidate()
    self.checked = nil
end

GUI:On("PROFILE_CHANGED", FS, function()
    FS.checked = nil
    FS:Ensure()
end)

-------------------------------------------------------------------------------
-- Own / global switch
-------------------------------------------------------------------------------
function FS:SetOwn(id, cat, on)
    local p = Profile()
    local o = p and Owner(id, p)
    if not (o and self:HasScope(id, cat)) then return end
    on = on and true or false
    local fs = self:Root()
    if type(o.ownStyle) ~= "table" then o.ownStyle = {} end
    if (o.ownStyle[cat] == true) == on then return end
    if on then
        -- the own values start as a copy of the look the frames show right now
        local i = Info(id)
        local opts = (cat == "bars" and i.mod == "pr") and { general = not self:AnyOwn("pr", "bars", id) } or nil
        WriteOwn(id, cat, GlobalEff(i, cat, fs), p, opts)
    end
    o.ownStyle[cat] = on
    self:Changed(cat)
end

-- every scope of a module back to the global style ("Reset module")
local function ModuleOwners(key, section)
    local out = {}
    local pseudo = { [key] = section }
    for _, cat in ipairs(FS.CATS) do
        for _, id in ipairs(SCOPES[cat]) do
            if FS:ModuleKey(id) == key then
                local o = Owner(id, pseudo)
                if o then out[#out + 1] = { id = id, cat = cat, o = o } end
            end
        end
    end
    return out
end

function FS:SetModuleGlobal(key, section)
    if key ~= "unitframes" and key ~= "partyraid" then return end
    section = section or (Profile() or {})[key]
    if type(section) ~= "table" then return end
    for _, e in ipairs(ModuleOwners(key, section)) do
        if type(e.o.ownStyle) ~= "table" then e.o.ownStyle = {} end
        e.o.ownStyle[e.cat] = false
    end
end

-- GUI:ResetSection (plain defaults): the module goes back to the global style
function FS:OnSectionReset(key)
    if key == "unitframes" or key == "partyraid" then
        self:SetModuleGlobal(key)
    elseif key == "framestyle" then
        local p = Profile()
        if type(p) == "table" and type(p.framestyle) == "table" then p.framestyle.model = self.MODEL end
    end
end

-------------------------------------------------------------------------------
-- Imports / exports of single modules: a section carries the values it
-- shows (global ones written into its own settings), without switches.
-- The importing profile then compares them with its own global style.
-------------------------------------------------------------------------------
-- srcFs: framestyle of the profile the section comes from (nil: defaults)
function FS:Materialize(key, section, srcFs)
    if (key ~= "unitframes" and key ~= "partyraid") or type(section) ~= "table" then return false end
    local fsx = Copy(type(srcFs) == "table" and srcFs or {})
    U.MergeDefaults(fsx, DEFAULTS)
    local list = ModuleOwners(key, section)
    local any = false
    for _, e in ipairs(list) do
        if type(e.o.ownStyle) == "table" then any = true break end
    end
    if not any then return false end
    local pseudo = { [key] = section }
    local prBarsOwn = false
    for _, e in ipairs(list) do
        if e.cat == "bars" and e.o.ownStyle and e.o.ownStyle.bars == true then prBarsOwn = true end
    end
    for _, e in ipairs(list) do
        local os = e.o.ownStyle
        if type(os) == "table" and os[e.cat] == false then
            local i = Info(e.id)
            WRITE[e.cat](i, e.o, GlobalEff(i, e.cat, fsx), pseudo, { general = not prBarsOwn })
        end
    end
    for _, e in ipairs(list) do e.o.ownStyle = nil end
    -- the values are complete now: the old links must not apply on import
    if key == "partyraid" then
        if type(section.general) ~= "table" then section.general = {} end
        section.general.useUnitFrameColors = false
        section.general.dispelColors = Copy(fsx.dispelColors)
        -- (older versions read them here; newer ones take them over on import)
        local st = ValidStatus(fsx.status)
        section.general.offlineColor, section.general.deadColor = st.offlineColor, st.deadColor
        section.general.dimDeadOffline = st.dimDeadOffline
    else
        section.dispelLikeGroup = false
    end
    return true
end

-- copy of a module section for GUI:ExportSection
function FS:ExportCopy(key, section)
    if key ~= "unitframes" and key ~= "partyraid" then return section end
    self:Root()
    local copy = Copy(section)
    self:Materialize(key, copy, Profile() and Profile().framestyle)
    return copy
end

-- P:ImportPartial: data = the profile being built, src = imported profile
-- data, want = chosen parts, look = key of the look part
function FS:PrepareImport(data, src, want, look, opts)
    opts = opts or {}
    local srcFs = type(src) == "table" and src.framestyle or nil
    if want[look] and srcFs == nil then
        -- strings from before Frame Style: the look part keeps the frame style
        local cur = Profile()
        data.framestyle = (type(cur) == "table" and type(cur.framestyle) == "table") and Copy(cur.framestyle) or nil
    end
    for _, key in ipairs({ "unitframes", "partyraid" }) do
        if want[key] then
            if opts.source == "standard" then
                -- "Reset module": the module uses the global style again (global values stay)
                for _, e in ipairs(ModuleOwners(key, data[key] or {})) do e.o.ownStyle = nil end
                self.forceGlobal[key] = true
            elseif not (want[look] and type(srcFs) == "table") then
                self:Materialize(key, data[key], srcFs)
            end
        end
    end
    self.checked = nil
end

-------------------------------------------------------------------------------
-- Options helpers
-------------------------------------------------------------------------------
-- Global Settings > Unit / Party / Raid Frames > tab of the category
FS.OPTIONS_PAGE, FS.OPTIONS_TAB = "general", "frames"
function FS:Open(cat)
    local O = GUI.Options
    if not (O and O.Open) then return end
    -- the sub-tab is picked through the page's remembered sub-tab
    local page = O.pages and O.pages[self.OPTIONS_PAGE]
    if page then
        page.currentSub = page.currentSub or {}
        page.currentSub[self.OPTIONS_TAB] = self.TAB[cat] or "health"
    end
    O:Open(self.OPTIONS_PAGE, self.OPTIONS_TAB)
end

-- scopes of a category shown in the options: { id, label, own }
function FS:Scopes(cat)
    local out = {}
    for _, id in ipairs(SCOPES[cat] or {}) do
        if self:Available(id) and Owner(id) then
            out[#out + 1] = { id = id, label = self:Label(id), own = self:IsOwn(id, cat) }
        end
    end
    return out
end

-- the global health mode becomes a gradient: the Unit Frames cannot draw it
-- and keep their current colors as own style
function FS:BeforeGlobalHealthMode(mode)
    if C:IsHealthMode(mode) then return end
    if Owner("uf") and not self:IsOwn("uf", "health") then
        self:SetOwn("uf", "health", true)
        GUI:Print(GUI:Tr("Unit Frames keep their own health colors (they cannot show gradients)."))
    end
end
