-------------------------------------------------------------------------------
-- GravityUI v2 - Performance (graphics CVars)
--
-- Presets write a curated set of graphics CVars. Before the first preset is
-- applied, the player's current values are backed up once (account-wide);
-- "Restore" writes the backup back and clears it. CVars added to the list
-- later are added to an existing backup the next time a preset is applied,
-- so Restore always covers everything a preset changed.
--
-- Nothing here runs at login: SetCVar persists by itself, re-applying would
-- overwrite manual changes made in Blizzard's settings afterwards.
-------------------------------------------------------------------------------
local _, GUI = ...
local CV = GUI.CVars

local P = {}
GUI.Performance = P

GUI:RegisterGlobalDefaults("performance", {
    preset = "recommended",    -- preset shown / applied on the Performance tab
    -- backup = { [cvar] = value }   (only while a preset is active)
})

local function DB()
    return GUI.db.global.performance
end

-------------------------------------------------------------------------------
-- Display names
-------------------------------------------------------------------------------
local function Index(v)
    local n = tonumber(v)
    if not n then return nil end
    return math.floor(n + 0.5)
end

local function Names(list)
    return function(v)
        local i = Index(v)
        return (i and list[i + 1]) or tostring(v or "?")
    end
end

local function OnOff(v)
    local i = Index(v)
    return (i and i ~= 0) and "On" or "Off"
end

local function Level(v)
    local i = Index(v)
    return i and ("Level " .. (i + 1)) or tostring(v or "?")
end

-- group: shown as one section on the Performance tab
P.SETTINGS = {
    { cvar = "graphicsShadowQuality",     label = "Shadow quality",      group = "quality",
      display = Names({ "Low", "Fair", "Good", "High", "Ultra", "Ultra High" }) },
    { cvar = "graphicsSSAO",              label = "Ambient occlusion",   group = "quality",
      display = Names({ "Off", "Low", "Good", "High", "Ultra" }) },
    { cvar = "graphicsDepthEffects",      label = "Depth effects",       group = "quality",
      display = Names({ "Off", "Low", "Good", "High" }) },
    { cvar = "graphicsComputeEffects",    label = "Compute effects",     group = "quality",
      display = Names({ "Off", "Low", "Good", "High", "Ultra" }) },
    { cvar = "graphicsLiquidDetail",      label = "Liquid detail",       group = "quality",
      display = Names({ "Low", "Fair", "Good", "High" }) },
    { cvar = "graphicsParticleDensity",   label = "Particle density",    group = "quality",
      display = Names({ "Off", "Low", "Fair", "Good", "High", "Ultra" }) },
    { cvar = "graphicsSpellDensity",      label = "Spell density",       group = "quality",
      display = Names({ "Essential", "Low", "Fair", "Good", "High", "Ultra" }) },
    { cvar = "graphicsOutlineMode",       label = "Outline mode",        group = "quality",
      display = Names({ "Off", "Good", "High", "Ultra" }) },
    { cvar = "graphicsTextureResolution", label = "Texture resolution",  group = "quality",
      display = Names({ "Low", "Fair", "High" }) },
    { cvar = "graphicsProjectedTextures", label = "Projected textures",  group = "quality", display = OnOff },

    { cvar = "graphicsViewDistance",      label = "View distance",       group = "detail", display = Level },
    { cvar = "graphicsEnvironmentDetail", label = "Environment detail",  group = "detail", display = Level },
    { cvar = "graphicsGroundClutter",     label = "Ground clutter",      group = "detail", display = Level },

    { cvar = "RAIDsettingsEnabled",       label = "Separate raid graphics", group = "other",
      display = function(v) return (Index(v) or 0) ~= 0 and "Separate" or "Same everywhere" end },
    { cvar = "ResampleAlwaysSharpen",     label = "Image sharpening",    group = "other", display = OnOff },
    { cvar = "Sound_EnableReverb",        label = "Sound reverb",        group = "other", display = OnOff },
}

P.GROUPS = {
    { key = "quality", label = "Graphics Quality" },
    { key = "detail",  label = "View Distance & Detail" },
    { key = "other",   label = "Other" },
}

-------------------------------------------------------------------------------
-- Presets
-------------------------------------------------------------------------------
P.PRESETS = {
    {
        key = "recommended", label = "Gravity Recommended",
        desc = "Gravity's competitive setup: high FPS and a clear picture. Textures stay sharp, "
            .. "spell effects stay visible, expensive lighting and distant detail are reduced.",
        contrastBoost = true,
        values = {
            graphicsShadowQuality = "1", graphicsSSAO = "0", graphicsDepthEffects = "0",
            graphicsComputeEffects = "0", graphicsLiquidDetail = "0", graphicsParticleDensity = "5",
            graphicsSpellDensity = "0", graphicsOutlineMode = "0", graphicsTextureResolution = "2",
            graphicsProjectedTextures = "1", graphicsViewDistance = "0", graphicsEnvironmentDetail = "0",
            graphicsGroundClutter = "0", RAIDsettingsEnabled = "0", ResampleAlwaysSharpen = "1",
            Sound_EnableReverb = "0",
        },
    },
    {
        key = "maxfps", label = "Maximum FPS",
        desc = "For weaker hardware and big raid fights: like Gravity Recommended, but with the "
            .. "lowest shadows and reduced textures. Spell effects stay on Ultra so mechanics remain visible.",
        contrastBoost = true,
        values = {
            graphicsShadowQuality = "0", graphicsSSAO = "0", graphicsDepthEffects = "0",
            graphicsComputeEffects = "0", graphicsLiquidDetail = "0", graphicsParticleDensity = "5",
            graphicsSpellDensity = "0", graphicsOutlineMode = "0", graphicsTextureResolution = "1",
            graphicsProjectedTextures = "1", graphicsViewDistance = "0", graphicsEnvironmentDetail = "0",
            graphicsGroundClutter = "0", RAIDsettingsEnabled = "0", ResampleAlwaysSharpen = "1",
            Sound_EnableReverb = "0",
        },
    },
}

-- Frame rate limits: a toggle CVar + a value CVar
P.LIMITS = {
    { toggle = "useMaxFPS",    value = "maxFPS",    label = "Foreground FPS limit", min = 30, max = 300, step = 1,
      tip = "Caps the frame rate while the game window is active. A cap slightly below your monitor's refresh rate keeps frame times even." },
    { toggle = "useMaxFPSBk",  value = "maxFPSBk",  label = "Background FPS limit", min = 8,  max = 120, step = 1,
      tip = "Caps the frame rate while the game runs in the background (alt-tabbed). Saves power and heat." },
    { toggle = "useTargetFPS", value = "targetFPS", label = "Target FPS",           min = 20, max = 240, step = 1,
      tip = "The game lowers graphics details automatically when the frame rate drops below this value." },
}

local CONTRAST = "Contrast"

function P:GetPreset(key)
    for _, p in ipairs(self.PRESETS) do
        if p.key == key then return p end
    end
    return self.PRESETS[1]
end

function P:Selected()
    return self:GetPreset(DB().preset)
end

function P:Select(key)
    DB().preset = self:GetPreset(key).key
end

function P:PresetItems()
    local out = {}
    for _, p in ipairs(self.PRESETS) do out[#out + 1] = { value = p.key, text = p.label } end
    return out
end

-- list of settings the client actually knows (missing CVars are skipped)
function P:Available(group)
    local out = {}
    for _, s in ipairs(self.SETTINGS) do
        if (not group or s.group == group) and CV:Exists(s.cvar) then out[#out + 1] = s end
    end
    return out
end

function P:Display(setting, value)
    if value == nil then return "?" end
    return setting.display and setting.display(value) or tostring(value)
end

-- matched, total for a preset (only CVars the client knows)
function P:Compare(preset)
    preset = preset or self:Selected()
    local matched, total = 0, 0
    for _, s in ipairs(self:Available()) do
        local want = preset.values[s.cvar]
        if want then
            total = total + 1
            if CV:Equal(CV:Get(s.cvar), want) then matched = matched + 1 end
        end
    end
    return matched, total
end

-------------------------------------------------------------------------------
-- Backup / apply / restore
-------------------------------------------------------------------------------
function P:HasBackup()
    return DB().backup ~= nil
end

local function TrackedCVars()
    local list = {}
    for _, s in ipairs(P.SETTINGS) do list[#list + 1] = s.cvar end
    list[#list + 1] = CONTRAST
    return list
end

-- one-time snapshot; later calls only add CVars that are missing in it
function P:Backup()
    local db = DB()
    local backup = db.backup or {}
    for _, cvar in ipairs(TrackedCVars()) do
        if backup[cvar] == nil then
            local v = CV:Get(cvar)
            if v ~= nil then backup[cvar] = v end
        end
    end
    db.backup = backup
end

function P:ApplyPreset(key)
    if InCombatLockdown() then
        GUI:Print("Graphics presets can't be applied in combat.")
        return false
    end
    local preset = self:GetPreset(key)
    self:Select(preset.key)
    self:Backup()
    local n = 0
    for cvar, value in pairs(preset.values) do
        if CV:Exists(cvar) then
            CV:Set(cvar, value)
            n = n + 1
        end
    end
    if preset.contrastBoost and CV:Exists(CONTRAST) then
        local cur = CV:GetNumber(CONTRAST, 50)
        if cur <= 55 then CV:Set(CONTRAST, cur + 10) end
    end
    GUI:Printf("Applied %s (%d settings). Your previous settings were backed up.", preset.label, n)
    GUI:NotifySettingsChanged()
    return true
end

function P:Restore()
    local db = DB()
    if not db.backup then
        GUI:Print("No backup found. A backup is made when you apply a preset.")
        return false
    end
    if InCombatLockdown() then
        GUI:Print("Graphics settings can't be restored in combat.")
        return false
    end
    local n = 0
    for cvar, value in pairs(db.backup) do
        if CV:Exists(cvar) then
            CV:Set(cvar, value)
            n = n + 1
        end
    end
    db.backup = nil
    GUI:Printf("Restored %d previous graphics settings.", n)
    GUI:NotifySettingsChanged()
    return true
end

-- Blizzard's built-in default of every CVar a preset touches
function P:ResetToBlizzard()
    if InCombatLockdown() then
        GUI:Print("Graphics settings can't be changed in combat.")
        return false
    end
    self:Backup()
    local n = 0
    for _, cvar in ipairs(TrackedCVars()) do
        local def = CV:Default(cvar)
        if def ~= nil and CV:Exists(cvar) then
            CV:Set(cvar, def)
            n = n + 1
        end
    end
    GUI:Printf("Reset %d graphics settings to Blizzard's defaults. Restore brings your previous values back.", n)
    GUI:NotifySettingsChanged()
    return true
end
