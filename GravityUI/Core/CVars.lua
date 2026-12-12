-------------------------------------------------------------------------------
-- GravityUI - Console variables (CVars)
-- Safe access for every settings page that edits game CVars.
--
--   local CV = GUI.CVars
--   CV:Exists("SpellQueueWindow")        -> true when the client knows the CVar
--                                           and an addon may change it
--   CV:First({ "nameA_v2", "nameA" })    -> first existing name of a list
--   CV:Get(name) / CV:GetNumber(name) / CV:GetBool(name) / CV:Default(name)
--   CV:Set(name, value)                  -> written out of combat (queued)
--   CV:Equal(a, b)                       -> "75" == "75.000000"
--
-- The live CVar is always the source of truth: settings pages read it every
-- time they refresh, so changes made in Blizzard's settings stay in sync.
-------------------------------------------------------------------------------
local _, GUI = ...

local CV = {}
GUI.CVars = CV

local pcall, tostring, tonumber, type = pcall, tostring, tonumber, type

local known = {}   -- name -> true (only positives are cached; Blizzard may register CVars later)

local function Info(name)
    if not (C_CVar and C_CVar.GetCVarInfo) then return nil end
    local ok, value, default, _, _, lockedFromUser, _, readOnly = pcall(C_CVar.GetCVarInfo, name)
    if not ok or value == nil then return nil end
    return value, default, lockedFromUser, readOnly
end

function CV:Exists(name)
    if not name then return false end
    if known[name] then return true end
    local value, _, locked, readOnly = Info(name)
    if value == nil or locked or readOnly then return false end
    known[name] = true
    return true
end

function CV:First(list)
    for _, name in ipairs(list) do
        if self:Exists(name) then return name end
    end
    return nil
end

function CV:Get(name)
    if not self:Exists(name) then return nil end
    local ok, v = pcall(C_CVar.GetCVar, name)
    if ok then return v end
    return nil
end

function CV:GetNumber(name, fallback)
    return tonumber(self:Get(name)) or fallback
end

function CV:GetBool(name)
    local v = self:Get(name)
    if v == nil then return false end
    local n = tonumber(v)
    if n then return n ~= 0 end
    return v == "true"
end

function CV:Default(name)
    local _, default = Info(name)
    return default
end

-- Numeric CVars come back as "75.000000"; compare numerically when possible
function CV:Equal(a, b)
    if a == nil or b == nil then return false end
    if tostring(a) == tostring(b) then return true end
    local na, nb = tonumber(a), tonumber(b)
    if na and nb then return math.abs(na - nb) < 0.001 end
    return false
end

local function Normalize(value)
    if value == true then return "1" end
    if value == false then return "0" end
    return tostring(value)
end

-- Writes are never done in combat: some CVars are protected while in combat
-- and SetCVar runs Blizzard's settings callbacks. Returns true when the value
-- was written right away (false = queued for after combat / unknown CVar).
function CV:Set(name, value)
    if not self:Exists(name) then return false end
    value = Normalize(value)
    return GUI:RunOOC(function()
        local ok = pcall(C_CVar.SetCVar, name, value)
        if ok then GUI:Fire("CVAR_CHANGED", name, value) end
        GUI:NotifySettingsChanged()
    end, "cvar:" .. name)
end

-- Set many at once: { [name] = value, ... } or { { name, value }, ... }
function CV:SetMany(list)
    local n = 0
    for k, v in pairs(list) do
        local name, value = k, v
        if type(v) == "table" then name, value = v[1], v[2] end
        if self:Exists(name) then
            self:Set(name, value)
            n = n + 1
        end
    end
    return n
end

-- Changes made elsewhere (Blizzard settings, other addons) refresh open pages.
-- Only while a settings view is open: Blizzard / other addons set CVars all
-- the time, and every notify started needless refresh work (layer rescans)
GUI:RegisterEvent("CVAR_UPDATE", CV, function()
    local O = GUI.Options
    local open = (O and O.frame and O.frame:IsShown()) or (GUI.IsUnlocked and GUI:IsUnlocked())
    if open then GUI:NotifySettingsChanged() end
end)
