-------------------------------------------------------------------------------
-- GravityUI v2 - Combat settings (CVars + spell queue window)
--
-- Every option edits a game CVar directly (the CVar is the source of truth,
-- so Blizzard's settings and ours always agree). Options whose CVar does not
-- exist in the running client are not shown.
--
-- Auto spell queue window (per character): recalculated from latency and the
-- active specialization on login, after loading screens and on spec change.
-------------------------------------------------------------------------------
local _, GUI = ...
local CV = GUI.CVars

local C = {}
GUI.Combat = C

GUI:RegisterCharDefaults("combat", {
    sqwAuto = false,
})

local function CharDB()
    return GUI.db.char.combat
end

-------------------------------------------------------------------------------
-- Option lists (names: the first CVar the client knows is used)
-------------------------------------------------------------------------------
C.TEXT = {
    { key = "self",     names = { "enableFloatingCombatText" },
      label = "Scrolling combat text (self)",
      tip = "Incoming damage, heals and events scroll above your own character." },
    { key = "damage",   names = { "floatingCombatTextCombatDamage_v2", "floatingCombatTextCombatDamage" },
      label = "Damage numbers",
      tip = "Your damage above the target." },
    { key = "periodic", names = { "floatingCombatTextCombatLogPeriodicSpells_v2", "floatingCombatTextCombatLogPeriodicSpells" },
      label = "Periodic damage", parent = "damage",
      tip = "Damage over time ticks. Needs Damage numbers." },
    { key = "petMelee", names = { "floatingCombatTextPetMeleeDamage_v2", "floatingCombatTextPetMeleeDamage" },
      label = "Pet melee damage", parent = "damage",
      tip = "Needs Damage numbers." },
    { key = "petSpell", names = { "floatingCombatTextPetSpellDamage_v2", "floatingCombatTextPetSpellDamage" },
      label = "Pet spell damage", parent = "damage",
      tip = "Needs Damage numbers." },
    { key = "healing",  names = { "floatingCombatTextCombatHealing_v2", "floatingCombatTextCombatHealing" },
      label = "Healing numbers",
      tip = "Your healing above the target." },
    { key = "absorb",   names = { "floatingCombatTextCombatHealingAbsorbTarget_v2", "floatingCombatTextCombatHealingAbsorbTarget" },
      label = "Absorb shields", parent = "healing",
      tip = "Shields you place on others. Needs Healing numbers." },
    { key = "effects",  names = { "floatingCombatTextSpellMechanics_v2", "floatingCombatTextSpellMechanics" },
      label = "Target effects",
      tip = "Effects like stuns and roots on your target." },
    { key = "effectsOther", names = { "floatingCombatTextSpellMechanicsOther_v2", "floatingCombatTextSpellMechanicsOther" },
      label = "Others' target effects", parent = "effects",
      tip = "Effects caused by other players. Needs Target effects." },
}

C.TEXT_SCALE = { "WorldTextScale_v2", "WorldTextScale" }

C.HELPERS = {
    { names = { "ActionButtonUseKeyDown" }, label = "Cast on key down",
      tip = "Abilities fire when the key is pressed instead of released." },
    { names = { "lossOfControl" }, label = "Loss of control alerts",
      tip = "Blizzard's center-screen alert when you are stunned, silenced or rooted." },
    { names = { "stopAutoAttackOnTargetChange" }, label = "Stop auto attack on target change",
      tip = "Switching targets does not start attacking the new target automatically." },
    { names = { "doNotFlashLowHealthWarning" }, label = "Low health screen flash", invert = true,
      tip = "The red screen edge flash at low health." },
}

C.CAMERA = { names = { "cameraDistanceMaxZoomFactor" }, label = "Max camera distance", min = 1, max = 2.6, step = 0.1,
    tip = "How far the camera can zoom out (Blizzard's maximum is 2.6)." }

C.SQW = "SpellQueueWindow"

-- resolved CVar name of an option entry (nil = not available in this client)
function C:Resolve(entry)
    return CV:First(entry.names)
end

function C:TextEntry(key)
    for _, e in ipairs(self.TEXT) do
        if e.key == key then return e end
    end
end

-------------------------------------------------------------------------------
-- Spell queue window
-------------------------------------------------------------------------------
-- spec ids per playstyle (anything not listed = "Burst / Precise")
local CHANNEL_HEAVY = { [258] = true, [270] = true, [1467] = true, [1468] = true, [265] = true }
local EMPOWER_SUPPORT = { [1473] = true }
local PROC_REACTIVE = { [62] = true, [63] = true, [64] = true, [103] = true, [262] = true, [263] = true,
                        [577] = true, [581] = true }

-- label, offset added to the ping, lower clamp, upper clamp
local PROFILES = {
    channel  = { "Channel-heavy",       130, 130, 250 },
    empower  = { "Support / Empowered", 110, 110, 220 },
    proc     = { "Proc / Reactive",      90, 100, 200 },
    burst    = { "Burst / Precise",     100, 110, 220 },
}

function C:Ping()
    local _, _, home, world = GetNetStats()
    return math.max(tonumber(home) or 0, tonumber(world) or 0)
end

function C:SpecID()
    local idx
    if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then
        idx = C_SpecializationInfo.GetSpecialization()
    elseif GetSpecialization then
        idx = GetSpecialization()
    end
    if not idx then return 0 end
    local id
    if C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo then
        id = C_SpecializationInfo.GetSpecializationInfo(idx)
    elseif GetSpecializationInfo then
        id = GetSpecializationInfo(idx)
    end
    return tonumber(id) or 0
end

function C:SpecName()
    local idx = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization and C_SpecializationInfo.GetSpecialization())
        or (GetSpecialization and GetSpecialization())
    if not idx then return "-" end
    local getInfo = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo) or GetSpecializationInfo
    if not getInfo then return "-" end
    local _, name = getInfo(idx)
    return name or "-"
end

function C:Profile()
    local id = self:SpecID()
    if CHANNEL_HEAVY[id] then return PROFILES.channel end
    if EMPOWER_SUPPORT[id] then return PROFILES.empower end
    if PROC_REACTIVE[id] then return PROFILES.proc end
    return PROFILES.burst
end

function C:ProfileName()
    return self:Profile()[1]
end

-- optimal window in ms for the current spec + latency (rounded to 10)
function C:OptimalSQW()
    local ping = self:Ping()
    if ping <= 0 then return 150 end
    local p = self:Profile()
    local raw = math.max(p[3], math.min(p[4], ping + p[2]))
    return math.floor((raw + 5) / 10) * 10
end

-- simple rule of thumb: ping + 100 ms
function C:PingPlus100()
    local v = math.min(400, math.max(0, self:Ping() + 100))
    return math.floor(v / 10 + 0.5) * 10
end

function C:GetSQW()
    return CV:GetNumber(self.SQW, 400)
end

function C:SetSQW(ms)
    CV:Set(self.SQW, math.floor((ms or 400) + 0.5))
end

function C:IsAuto()
    return GUI.db and CharDB().sqwAuto and true or false
end

local retries = 0
function C:ApplyAutoSQW()
    if not self:IsAuto() or not CV:Exists(self.SQW) then return end
    -- latency is still unknown right after login: try again a bit later
    if self:Ping() <= 0 and retries < 6 then
        retries = retries + 1
        C_Timer.After(10, function() C:ApplyAutoSQW() end)
        return
    end
    retries = 0
    local v = self:OptimalSQW()
    if not CV:Equal(self:GetSQW(), v) then self:SetSQW(v) end
end

function C:SetAuto(enabled)
    CharDB().sqwAuto = enabled and true or false
    if enabled then
        self:ApplyAutoSQW()
        GUI:Printf("Spell queue window: automatic (%d ms, %s).", self:OptimalSQW(), self:ProfileName())
    end
end

-- SetCVar is deferred out of event handlers (it runs Blizzard's settings callbacks)
GUI:RegisterEvent("PLAYER_ENTERING_WORLD", C, function()
    C_Timer.After(2, function() C:ApplyAutoSQW() end)
end)
GUI:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED", C, function(_, _, unit)
    if unit and unit ~= "player" then return end
    C_Timer.After(1, function() C:ApplyAutoSQW() end)
end)
