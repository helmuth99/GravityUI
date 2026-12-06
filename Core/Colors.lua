-------------------------------------------------------------------------------
-- GravityUI v2 - Shared colors (class, power, class resources, reaction)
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
    class = {}, power = {}, resource = {}, reaction = {}, misc = {},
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
    if not token or (issecretvalue and issecretvalue(token)) then return end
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
