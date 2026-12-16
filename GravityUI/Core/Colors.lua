-------------------------------------------------------------------------------
-- GravityUI - Shared colors (class, power, class resources, reaction)
--
-- The profile only stores overrides; everything else falls back to the
-- Blizzard / oUF defaults captured when this file loads. Overrides are pushed
-- straight into the shared oUF color objects, so every oUF element (health,
-- power, class power, runes, tags) picks them up without extra code.
--
--   GUI.Colors:Class(token)          -> r, g, b (nil for unknown tokens)
--   GUI.Colors:Get(group, key)       -> r, g, b
--   GUI.Colors:Set(group, key, r, g, b)
--   GUI.Colors:Reset(group[, key])
--   GUI.Colors:IsCustom(group, key)
--   GUI:On("COLORS_CHANGED", owner, fn)
-------------------------------------------------------------------------------
local _, GUI = ...
local oUF = GUI.oUF

local C = {}
GUI.Colors = C

GUI:RegisterDefaults("colors", {
    class = {}, power = {}, resource = {}, reaction = {}, role = {}, misc = {},
})

-------------------------------------------------------------------------------
-- Color definitions. `targets` returns the oUF color objects that mirror the
-- entry (several reaction levels share one swatch).
-------------------------------------------------------------------------------
local function PowerTarget(token) return function() return { oUF.colors.power[token] } end end
local function ReactionTargets(...)
    local ids = { ... }
    return function()
        local t = {}
        for _, id in ipairs(ids) do t[#t + 1] = oUF.colors.reaction[id] end
        return t
    end
end

local CLASS_ORDER = {
    "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST",
    "DEATHKNIGHT", "SHAMAN", "MAGE", "WARLOCK", "MONK",
    "DRUID", "DEMONHUNTER", "EVOKER",
}

C.groups = {
    {
        key = "class", label = "Class colors", columns = 5,
        tip = "Used everywhere a class colored option is selected: health bars, names, borders, accents.",
        entries = {},   -- filled below from CLASS_ORDER
    },
    {
        key = "power", label = "Power colors", columns = 5,
        tip = "Colors of the power bar and power-colored texts.",
        entries = {
            { key = "MANA",        label = "Mana",         targets = PowerTarget("MANA") },
            { key = "RAGE",        label = "Rage",         targets = PowerTarget("RAGE") },
            { key = "FOCUS",       label = "Focus",        targets = PowerTarget("FOCUS") },
            { key = "ENERGY",      label = "Energy",       targets = PowerTarget("ENERGY") },
            { key = "RUNIC_POWER", label = "Runic Power",  targets = PowerTarget("RUNIC_POWER") },
            { key = "FURY",        label = "Fury",         targets = PowerTarget("FURY") },
            { key = "PAIN",        label = "Pain",         targets = PowerTarget("PAIN") },
            { key = "LUNAR_POWER", label = "Astral Power", targets = PowerTarget("LUNAR_POWER") },
            { key = "INSANITY",    label = "Insanity",     targets = PowerTarget("INSANITY") },
            { key = "MAELSTROM",   label = "Maelstrom",    targets = PowerTarget("MAELSTROM") },
            { key = "ALTERNATE",   label = "Alternate",    targets = PowerTarget("ALTERNATE") },
        },
    },
    {
        key = "resource", label = "Class resource colors", columns = 4,
        tip = "Used by the class resource bar when its color mode is \"Power color\".",
        entries = {
            { key = "COMBO_POINTS",   label = "Combo Points",   targets = PowerTarget("COMBO_POINTS") },
            { key = "HOLY_POWER",     label = "Holy Power",     targets = PowerTarget("HOLY_POWER") },
            { key = "SOUL_SHARDS",    label = "Soul Shards",    targets = PowerTarget("SOUL_SHARDS") },
            { key = "CHI",            label = "Chi",            targets = PowerTarget("CHI") },
            { key = "ARCANE_CHARGES", label = "Arcane Charges", targets = PowerTarget("ARCANE_CHARGES") },
            { key = "ESSENCE",        label = "Essence",        targets = PowerTarget("ESSENCE") },
            { key = "RUNES",          label = "Runes",          targets = PowerTarget("RUNES") },
            { key = "RUNE_BLOOD",     label = "Blood Runes",    targets = function() return { oUF.colors.runes[1] } end },
            { key = "RUNE_FROST",     label = "Frost Runes",    targets = function() return { oUF.colors.runes[2] } end },
            { key = "RUNE_UNHOLY",    label = "Unholy Runes",   targets = function() return { oUF.colors.runes[3] } end },
        },
    },
    {
        key = "reaction", label = "Reaction colors", columns = 4,
        tip = "NPC colors by their attitude towards you (names and reaction colored options).",
        entries = {
            { key = "hostile",    label = "Hostile",    targets = ReactionTargets(1, 2) },
            { key = "unfriendly", label = "Unfriendly", targets = ReactionTargets(3) },
            { key = "neutral",    label = "Neutral",    targets = ReactionTargets(4) },
            { key = "friendly",   label = "Friendly",   targets = ReactionTargets(5, 6, 7, 8) },
        },
    },
    {
        key = "role", label = "Role colors", columns = 3,
        tip = "Tank, healer and damage colors (GravityUI role icons with \"Role colors\", role letters).",
        entries = {
            { key = "TANK",    label = "Tank",   default = { 0.23, 0.51, 0.96 }, targets = function() return {} end },
            { key = "HEALER",  label = "Healer", default = { 0.13, 0.79, 0.59 }, targets = function() return {} end },
            { key = "DAMAGER", label = "Damage", default = { 0.94, 0.39, 0.21 }, targets = function() return {} end },
        },
    },
    {
        key = "misc", label = "Other unit colors", columns = 4,
        entries = {
            { key = "tapped",       label = "Tapped",       targets = function() return { oUF.colors.tapped } end },
            { key = "disconnected", label = "Disconnected", targets = function() return { oUF.colors.disconnected } end },
        },
    },
}

C.byKey = {}
for _, g in ipairs(C.groups) do C.byKey[g.key] = g end

local classGroup = C.byKey.class
for _, token in ipairs(CLASS_ORDER) do
    local name = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or token
    classGroup.entries[#classGroup.entries + 1] = {
        key = token, label = name,
        targets = function() return { oUF.colors.class[token] } end,
    }
end

-------------------------------------------------------------------------------
-- Defaults: captured once, before any override touches the oUF objects
-------------------------------------------------------------------------------
local defaults = {}   -- [group][key] = { r, g, b }

local function Capture()
    for _, g in ipairs(C.groups) do
        defaults[g.key] = {}
        for _, e in ipairs(g.entries) do
            local r, g2, b
            if g.key == "class" then
                local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[e.key]
                if c then r, g2, b = c.r, c.g, c.b end
            end
            if not r then
                local obj = e.targets()[1]
                if obj and obj.GetRGB then r, g2, b = obj:GetRGB() end
            end
            if not r and e.default then r, g2, b = e.default[1], e.default[2], e.default[3] end
            if r then
                defaults[g.key][e.key] = { r, g2, b }
                e.available = true
            end
        end
    end
end
Capture()

-------------------------------------------------------------------------------
-- API
-------------------------------------------------------------------------------
local function Store(group)
    local p = GUI.db and GUI.db.profile.colors
    return p and p[group]
end

function C:Default(group, key)
    local d = defaults[group] and defaults[group][key]
    if d then return d[1], d[2], d[3] end
end

function C:Get(group, key)
    local s = Store(group)
    local o = s and s[key]
    if type(o) == "table" and o[1] then return o[1], o[2], o[3] end
    return self:Default(group, key)
end

function C:IsCustom(group, key)
    local s = Store(group)
    return s and type(s[key]) == "table" or false
end

function C:Class(token)
    if (issecretvalue and issecretvalue(token)) or not token then return end
    return self:Get("class", token)
end

function C:Set(group, key, r, g, b)
    local s = Store(group)
    if not s then return end
    local dr, dg, db = self:Default(group, key)
    -- picking the default again removes the override
    if dr and math.abs(dr - r) < 0.002 and math.abs(dg - g) < 0.002 and math.abs(db - b) < 0.002 then
        s[key] = nil
    else
        s[key] = { r, g, b }
    end
    self:Apply()
end

function C:Reset(group, key)
    local s = Store(group)
    if not s then return end
    if key then s[key] = nil else wipe(s) end
    self:Apply()
end

function C:ResetAll()
    for _, g in ipairs(self.groups) do
        local s = Store(g.key)
        if s then wipe(s) end
    end
    self:Apply()
end

-- Push every color into the shared oUF objects; refresh frames only when
-- something actually changed compared to what the objects already hold.
local function Signature(getter)
    local parts = {}
    for _, g in ipairs(C.groups) do
        for _, e in ipairs(g.entries) do
            if e.available then
                local r, gg, b = getter(g.key, e.key)
                parts[#parts + 1] = ("%.3f%.3f%.3f"):format(r, gg, b)
            end
        end
    end
    return table.concat(parts)
end

-- the oUF objects start out holding the defaults
local lastSignature = Signature(function(g, k) return C:Default(g, k) end)

function C:Apply()
    for _, g in ipairs(self.groups) do
        for _, e in ipairs(g.entries) do
            if e.available then
                local r, gg, b = self:Get(g.key, e.key)
                for _, obj in ipairs(e.targets()) do
                    if obj and obj.SetRGB then obj:SetRGB(r, gg, b) end
                end
            end
        end
    end
    local sig = Signature(function(g, k) return C:Get(g, k) end)
    if sig == lastSignature then return end
    lastSignature = sig
    if oUF.objects then
        for _, obj in next, oUF.objects do
            if obj.UpdateAllElements then obj:UpdateAllElements("GUI_COLORS") end
            if obj.UpdateTags then obj:UpdateTags() end
        end
    end
    GUI:Fire("COLORS_CHANGED")
    -- class colored accents follow class color overrides
    if GUI.Theme and GUI.db and GUI.db.profile.theme and GUI.db.profile.theme.useClassAccent then
        GUI.Theme:Changed()
    end
end

GUI:On("PROFILE_CHANGED", C, function() C:Apply() end)
GUI:On("PROFILE_SECTION_RESET", C, function(_, _, key) if key == "colors" then C:Apply() end end)

-------------------------------------------------------------------------------
-- Health bar color modes shared by Unit Frames and Party & Raid, so both
-- always look the same:
--   C.HEALTH_MODES / C.HEALTH_DEFAULTS
--   C:UnitHealthRGB(unit)                    -> r, g, b (class / reaction; may be secret)
--   C:PaintHealth(bar, bg, mode, colors, r, g, b, shade)
-- colors = { dark = {r,g,b}, missing = {r,g,b}, custom = {r,g,b} }
-- r, g, b = class / reaction color of the unit. They may be secret: secret
-- numbers are never multiplied in Lua - the darkened background is then the
-- plain color under a black `shade` texture (black at alpha 1 - f over a
-- color = that color * f, the same result).
-------------------------------------------------------------------------------
C.HEALTH_MODES = {
    { "darkgrey", "Dark - gray missing health" },
    { "dark",     "Dark - class color missing health" },
    { "class",    "Class / reaction color" },
    { "custom",   "Custom color" },
}
C.HEALTH_DEFAULTS = {
    mode    = "darkgrey",
    dark    = { 0.11, 0.115, 0.13 },
    missing = { 0.45, 0.45, 0.47 },
    custom  = { 0.20, 0.75, 0.35 },
}
-- darkening factors of the missing-health background per mode
C.HEALTH_BG_FACTOR = { dark = 0.75, class = 0.18, custom = 0.2 }

local function IsSecret(v) return issecretvalue and issecretvalue(v) end

function C:IsHealthMode(mode)
    return mode == "darkgrey" or mode == "dark" or mode == "class" or mode == "custom"
end

local function Known(v)
    if v == nil or IsSecret(v) then return nil end
    return v
end

-- does the unit show a class color? Players, AI members of your group
-- (follower dungeons, companions: UnitIsPlayer is false for them, UnitClass
-- still gives their class) and every member of your party / raid. Other
-- NPCs keep their reaction color (UnitClass gives every NPC some class).
-- Secret answers count as "no".
function C:UnitUsesClassColor(unit)
    if type(unit) ~= "string" or IsSecret(unit) then return false end
    if Known(UnitIsPlayer(unit)) then return true end
    if UnitInPartyIsAI and Known(UnitInPartyIsAI(unit)) then return true end
    -- group frame tokens (not their pets / targets)
    if unit:match("^party%d+$") or unit:match("^raid%d+$") then return true end
    if UnitInParty and Known(UnitInParty(unit)) then return true end
    if UnitInRaid and Known(UnitInRaid(unit)) then return true end
    return false
end

-- classFile of a unit that shows a class color (may be secret), else nil
function C:UnitClassFile(unit)
    if not self:UnitUsesClassColor(unit) then return nil end
    local _, class = UnitClass(unit)
    if class == nil or (not IsSecret(class) and class == "") then return nil end
    return class
end

-- plain class color of a unit that shows one (nil: none / secret class)
function C:UnitClassRGB(unit)
    local class = self:UnitClassFile(unit)
    if class == nil or IsSecret(class) then return nil end
    local r, g, b = GUI.Utils.ClassColor(class)
    if r then return r, g, b end
    local cc = C_ClassColor and C_ClassColor.GetClassColor(class)
    if cc then return cc:GetRGB() end
end

-- class color (players, AI / group members) or reaction / tapped color (NPCs)
function C:UnitHealthRGB(unit)
    if not unit then return end
    local isPlayer = UnitIsPlayer(unit)
    if self:UnitUsesClassColor(unit) then
        local _, class = UnitClass(unit)
        if IsSecret(class) then
            local cc = C_ClassColor and C_ClassColor.GetClassColor(class)
            if cc then return cc:GetRGB() end
        elseif class then
            local r, g, b = GUI.Utils.ClassColor(class)
            if r then return r, g, b end
        end
    elseif not IsSecret(isPlayer) then
        if UnitIsTapDenied then
            local tapped = UnitIsTapDenied(unit)
            if not IsSecret(tapped) and tapped and oUF.colors.tapped then return oUF.colors.tapped:GetRGB() end
        end
        local reaction = UnitReaction and UnitReaction(unit, "player")
        if not IsSecret(reaction) and reaction and oUF.colors.reaction[reaction] then
            return oUF.colors.reaction[reaction]:GetRGB()
        end
    end
    local h = oUF.colors.health
    if h and h.GetRGB then return h:GetRGB() end
    return 0.2, 0.75, 0.3
end

local function Shaded(bg, shade, r, g, b, f)
    if IsSecret(r) or IsSecret(g) or IsSecret(b) then
        bg:SetVertexColor(r, g, b, 1)
        if shade then
            shade:SetVertexColor(0, 0, 0, 1 - f)
            shade:Show()
        end
        return
    end
    bg:SetVertexColor(r * f, g * f, b * f, 1)
    if shade then shade:Hide() end
end

function C:PaintHealth(bar, bg, mode, colors, r, g, b, shade)
    colors = colors or {}
    local D = self.HEALTH_DEFAULTS
    if mode == "darkgrey" or mode == "dark" then
        local d = colors.dark or D.dark
        bar:SetStatusBarColor(d[1], d[2], d[3])
        if mode == "darkgrey" then
            local m = colors.missing or D.missing
            bg:SetVertexColor(m[1], m[2], m[3], 1)
            if shade then shade:Hide() end
        else
            if r == nil then r, g, b = 0.5, 0.5, 0.5 end
            Shaded(bg, shade, r, g, b, self.HEALTH_BG_FACTOR.dark)
        end
    elseif mode == "custom" then
        local c = colors.custom or D.custom
        bar:SetStatusBarColor(c[1], c[2], c[3])
        Shaded(bg, shade, c[1], c[2], c[3], self.HEALTH_BG_FACTOR.custom)
    else
        if r == nil then r, g, b = 0.5, 0.5, 0.5 end
        bar:SetStatusBarColor(r, g, b)
        Shaded(bg, shade, r, g, b, self.HEALTH_BG_FACTOR.class)
    end
end

-- plain colors only (previews): fill + background color of a mode
function C:HealthPreviewRGB(mode, colors, r, g, b)
    colors = colors or {}
    local D = self.HEALTH_DEFAULTS
    if mode == "darkgrey" or mode == "dark" then
        local d, f = colors.dark or D.dark, self.HEALTH_BG_FACTOR.dark
        if mode == "darkgrey" then
            local m = colors.missing or D.missing
            return d[1], d[2], d[3], m[1], m[2], m[3]
        end
        return d[1], d[2], d[3], r * f, g * f, b * f
    elseif mode == "custom" then
        local c, f = colors.custom or D.custom, self.HEALTH_BG_FACTOR.custom
        return c[1], c[2], c[3], c[1] * f, c[2] * f, c[3] * f
    end
    local f = self.HEALTH_BG_FACTOR.class
    return r, g, b, r * f, g * f, b * f
end

-------------------------------------------------------------------------------
-- Dispel type colors shared by Party & Raid and the Unit Frames. The values
-- are set in Global Settings > Unit / Party / Raid Frames (profile.framestyle.dispelColors, Core\
-- FrameStyle.lua); without them the defaults below apply.
--   C.DISPEL_TYPES, C:DispelColor(dtype) -> r, g, b
-------------------------------------------------------------------------------
C.DISPEL_TYPES = { "Magic", "Curse", "Disease", "Poison", "Bleed" }
C.DISPEL_DEFAULTS = {
    Magic   = { 0.35, 0.48, 1.0 },
    Curse   = { 0.64, 0.0, 0.64 },
    Disease = { 0.67, 0.38, 0.1 },
    Poison  = { 0.0, 0.7, 0.29 },
    Bleed   = { 0.75, 0.15, 0.15 },
}

function C:DispelColor(dtype)
    if GUI.FrameStyle then return GUI.FrameStyle:DispelColor(dtype) end
    local p = GUI.db and GUI.db.profile
    local pr = p and p.partyraid
    local t = type(pr) == "table" and type(pr.general) == "table" and pr.general.dispelColors
    local c = type(t) == "table" and t[dtype]
    if type(c) ~= "table" or not c[3] then c = self.DISPEL_DEFAULTS[dtype] or { 1, 1, 1 } end
    return c[1], c[2], c[3]
end

-------------------------------------------------------------------------------
-- Role icons shared by Party & Raid and the Unit Frames:
--   C.ROLE_STYLES            dropdown items (GravityUI icon set + Blizzard atlases)
--   C.ROLE_COLOR_MODES       color modes of the GravityUI set
--   C:RoleIndex(role)        Enum.LFGRole number or "TANK"/"HEALER"/"DAMAGER" -> 1 / 2 / 3 (nil = none / secret)
--   C:ApplyRoleIcon(tex, idx, style, colorMode, custom)
-- The GravityUI set is a white glyph with a dark outline (Media\Icons\role_*),
-- tinted by the color mode; Blizzard atlases stay untinted.
-------------------------------------------------------------------------------
C.ROLE_STYLES = {
    { value = "gravity", text = "GravityUI" },
    { value = "modern",  text = "Blizzard modern" },
    { value = "circle",  text = "Blizzard circle" },
    { value = "micro",   text = "Blizzard group finder" },
    { value = "tiny",    text = "Blizzard tiny" },
    { value = "gm",      text = "Blizzard flat" },
}
C.ROLE_ATLAS = {
    modern = { "UI-LFG-RoleIcon-Tank-Micro-Raid", "UI-LFG-RoleIcon-Healer-Micro-Raid", "UI-LFG-RoleIcon-DPS-Micro-Raid" },
    circle = { "UI-LFG-RoleIcon-Tank", "UI-LFG-RoleIcon-Healer", "UI-LFG-RoleIcon-DPS" },
    micro  = { "UI-LFG-RoleIcon-Tank-Micro-GroupFinder", "UI-LFG-RoleIcon-Healer-Micro-GroupFinder", "UI-LFG-RoleIcon-DPS-Micro-GroupFinder" },
    tiny   = { "roleicon-tiny-tank", "roleicon-tiny-healer", "roleicon-tiny-dps" },
    gm     = { "GM-icon-role-tank", "GM-icon-role-healer", "GM-icon-role-dps" },
}
C.ROLE_COLOR_MODES = {
    { value = "role",   text = "Role colors" },
    { value = "white",  text = "White" },
    { value = "accent", text = "Theme accent" },
    { value = "custom", text = "Custom" },
}
C.ROLE_KEYS = { "TANK", "HEALER", "DAMAGER" }

function C:RoleTextures()
    local t = GUI.Media and GUI.Media.tex or {}
    return { t.roleTank, t.roleHealer, t.roleDps }
end

function C:RoleIndex(role)
    if role == nil or IsSecret(role) then return nil end
    if type(role) == "number" then
        local E = Enum and Enum.LFGRole
        if not E then return nil end
        if role == E.Tank then return 1 elseif role == E.Healer then return 2 elseif role == E.Damage then return 3 end
        return nil
    end
    if role == "TANK" then return 1 elseif role == "HEALER" then return 2 elseif role == "DAMAGER" then return 3 end
    return nil
end

-- color of a role (idx 1-3) for a color mode; custom = { {r,g,b} tank, healer, dps }
function C:RoleColor(idx, colorMode, custom)
    if colorMode == "white" then return 1, 1, 1 end
    if colorMode == "accent" and GUI.Theme then return GUI.Theme:Accent() end
    if colorMode == "custom" and type(custom) == "table" and type(custom[idx]) == "table" then
        local c = custom[idx]
        return c[1], c[2], c[3]
    end
    local r, g, b = self:Get("role", self.ROLE_KEYS[idx])
    return r or 1, g or 1, b or 1
end

function C:ApplyRoleIcon(tex, idx, style, colorMode, custom)
    if not (tex and idx) then return end
    if style == "gravity" then
        tex:SetTexture(self:RoleTextures()[idx])
        tex:SetTexCoord(0, 1, 0, 1)
        tex:SetVertexColor(self:RoleColor(idx, colorMode, custom))
    else
        local atl = self.ROLE_ATLAS[style] or self.ROLE_ATLAS.modern
        tex:SetAtlas(atl[idx])
        tex:SetVertexColor(1, 1, 1)
    end
end