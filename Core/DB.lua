-------------------------------------------------------------------------------
-- GravityUI v2 - Database & Profiles
--
-- SavedVariables layout (GravityUIv2DB):
--   global      = account-wide settings (debug, install state, ...)
--   profiles    = { [name] = profileTable }
--   profileKeys = { ["Char - Realm"] = profileName }
--   char        = { ["Char - Realm"] = per-character data }
--
-- Runtime:
--   GUI.db.global / GUI.db.profile / GUI.db.char / GUI.db.profileName
--   GUI:RegisterDefaults("unitframes", { ... })  -> profile.unitframes
--   GUI:RegisterGlobalDefaults("altmanager", { ... }) -> global.altmanager
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local DB_VERSION = 1
local DEFAULT_PROFILE = "Default"

GUI.defaults = {
    global  = { debug = false },
    profile = {
        movers  = {},       -- [moverKey] = { point, relPoint, x, y }
        modules = {},       -- [moduleName] = enabled (bool)
    },
    char = {},
}

function GUI:RegisterDefaults(key, tbl)
    self.defaults.profile[key] = tbl
    -- late registration (after login): merge straight into the live profile
    if self.db and self.db.profile then
        self.db.profile[key] = self.db.profile[key] or {}
        U.MergeDefaults(self.db.profile[key], tbl)
    end
end

function GUI:RegisterGlobalDefaults(key, tbl)
    self.defaults.global[key] = tbl
    if self.db and self.db.global then
        self.db.global[key] = self.db.global[key] or {}
        U.MergeDefaults(self.db.global[key], tbl)
    end
end

function GUI:RegisterCharDefaults(key, tbl)
    self.defaults.char[key] = tbl
    if self.db and self.db.char then
        self.db.char[key] = self.db.char[key] or {}
        U.MergeDefaults(self.db.char[key], tbl)
    end
end

-------------------------------------------------------------------------------
-- Init (called from Boot on ADDON_LOADED)
-------------------------------------------------------------------------------
function GUI:InitDB()
    local sv = _G.GravityUIv2DB
    if type(sv) ~= "table" then
        sv = {}
        _G.GravityUIv2DB = sv
    end
    sv.version     = sv.version or DB_VERSION
    sv.global      = sv.global or {}
    sv.profiles    = sv.profiles or {}
    sv.profileKeys = sv.profileKeys or {}
    sv.char        = sv.char or {}

    local key = U.PlayerKey()
    self.charKey = key

    local profileName = sv.profileKeys[key] or DEFAULT_PROFILE
    if not sv.profiles[profileName] then
        sv.profiles[profileName] = {}
    end
    sv.profileKeys[key] = profileName
    sv.char[key] = sv.char[key] or {}

    U.MergeDefaults(sv.global, self.defaults.global)
    U.MergeDefaults(sv.char[key], self.defaults.char)
    U.MergeDefaults(sv.profiles[profileName], self.defaults.profile)

    self.sv = sv
    self.db = {
        global      = sv.global,
        char        = sv.char[key],
        profile     = sv.profiles[profileName],
        profileName = profileName,
    }
end

-------------------------------------------------------------------------------
-- Profiles API
-------------------------------------------------------------------------------
function GUI:GetProfiles()
    local list = {}
    for name in pairs(self.sv.profiles) do list[#list + 1] = name end
    table.sort(list)
    return list
end

function GUI:GetProfileName()
    return self.db.profileName
end

function GUI:ProfileExists(name)
    return self.sv.profiles[name] ~= nil
end

local function Activate(self, name)
    local sv = self.sv
    sv.profiles[name] = sv.profiles[name] or {}
    U.MergeDefaults(sv.profiles[name], self.defaults.profile)
    sv.profileKeys[self.charKey] = name
    self.db.profile = sv.profiles[name]
    self.db.profileName = name
    self:Fire("PROFILE_CHANGED", name)
end

function GUI:SetProfile(name)
    if not name or name == "" or name == self.db.profileName then return end
    Activate(self, name)
end

function GUI:NewProfile(name, copyFrom)
    if not name or name == "" or self.sv.profiles[name] then return false end
    if copyFrom and self.sv.profiles[copyFrom] then
        self.sv.profiles[name] = U.DeepCopy(self.sv.profiles[copyFrom])
    else
        self.sv.profiles[name] = {}
    end
    Activate(self, name)
    return true
end

-- Copy another profile INTO the active one
function GUI:CopyProfile(from)
    local src = self.sv.profiles[from]
    if not src or from == self.db.profileName then return false end
    local name = self.db.profileName
    self.sv.profiles[name] = U.DeepCopy(src)
    Activate(self, name)
    return true
end

function GUI:DeleteProfile(name)
    if not self.sv.profiles[name] or name == self.db.profileName then return false end
    self.sv.profiles[name] = nil
    for char, prof in pairs(self.sv.profileKeys) do
        if prof == name then self.sv.profileKeys[char] = DEFAULT_PROFILE end
    end
    return true
end

function GUI:ResetProfile()
    local name = self.db.profileName
    self.sv.profiles[name] = {}
    Activate(self, name)
end

-- Reset just one module section of the active profile
function GUI:ResetSection(key)
    local defaults = self.defaults.profile[key]
    self.db.profile[key] = defaults and U.DeepCopy(defaults) or nil
    self:Fire("PROFILE_SECTION_RESET", key)
end
