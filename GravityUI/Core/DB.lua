-------------------------------------------------------------------------------
-- GravityUI - Database & Profiles
--
-- SavedVariables layout (GravityUIDB):
--   global      = account-wide settings (debug, install state, ...)
--   profiles    = { [name] = profileTable }
--   profileKeys = { ["Char - Realm"] = profileName }
--   char        = { ["Char - Realm"] = per-character data }
--   profileBackups / profileMeta = see Core/Profiles.lua
--
-- Profile switches made in combat are queued until combat ends: many modules
-- rebuild protected frames on PROFILE_CHANGED.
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
GUI.DEFAULT_PROFILE = DEFAULT_PROFILE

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
    local sv = _G.GravityUIDB
    if type(sv) ~= "table" then
        sv = {}
        _G.GravityUIDB = sv
    end
    sv.version     = sv.version or DB_VERSION
    sv.global      = sv.global or {}
    sv.profiles    = sv.profiles or {}
    sv.profileKeys = sv.profileKeys or {}
    sv.char        = sv.char or {}
    sv.profileBackups = type(sv.profileBackups) == "table" and sv.profileBackups or {}
    sv.profileMeta    = type(sv.profileMeta) == "table" and sv.profileMeta or {}

    local key = U.PlayerKey()
    self.charKey = key

    local isNew = sv.profileKeys[key] == nil
    local profileName = sv.profileKeys[key] or DEFAULT_PROFILE
    sv.char[key] = sv.char[key] or {}
    -- per-spec profiles: load the spec's profile right away (nothing is built yet)
    if self.Profiles and self.Profiles.PickInitialProfile then
        local ok, picked = pcall(self.Profiles.PickInitialProfile, self.Profiles, sv, key, profileName, isNew)
        if ok and type(picked) == "string" and picked ~= "" then profileName = picked end
    end
    if not sv.profiles[profileName] then
        sv.profiles[profileName] = {}
    end
    sv.profileKeys[key] = profileName
    self.isNewCharacter = isNew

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

local function InCombat(self)
    return self.loggedIn and InCombatLockdown()
end

-- Profile switch. In combat only the target is remembered (GUI.pendingProfile)
-- and the switch runs once combat ends - the latest request wins.
local Activate
Activate = function(self, name, reason)
    if InCombat(self) then
        local quiet = reason == "spec" and self.Profiles and not self.Profiles:NotifyEnabled()
        if self.pendingProfile ~= name and not quiet then
            self:Printf("Profile |cff30d1ff%s|r will be activated after combat.", name)
        end
        self.pendingProfile = name
        self.pendingReason = reason
        self:RunOOC(function()
            local target, why = self.pendingProfile, self.pendingReason
            self.pendingProfile, self.pendingReason = nil, nil
            if target then Activate(self, target, why) end
        end, "profile-activate")
        return false
    end
    self.pendingProfile, self.pendingReason = nil, nil
    local sv = self.sv
    sv.profiles[name] = sv.profiles[name] or {}
    U.MergeDefaults(sv.profiles[name], self.defaults.profile)
    sv.profileKeys[self.charKey] = name
    self.db.profile = sv.profiles[name]
    self.db.profileName = name
    self:Fire("PROFILE_CHANGED", name, reason)
    return true
end

-- reason (optional) is passed on with PROFILE_CHANGED: "spec", "sync", "import", ...
-- Returns true when switched now, false when unchanged or queued for after combat.
function GUI:SetProfile(name, reason)
    if not name or name == "" then return false end
    if name == self.db.profileName then
        -- back to the active profile: drop a switch still waiting for combat to end
        if self.pendingProfile then
            self.pendingProfile, self.pendingReason = nil, nil
            self:Print("Queued profile switch cancelled.")
        end
        return false
    end
    return Activate(self, name, reason)
end

function GUI:NewProfile(name, copyFrom)
    if not name or name == "" or self.sv.profiles[name] then return false end
    if copyFrom and self.sv.profiles[copyFrom] then
        self.sv.profiles[name] = U.DeepCopy(self.sv.profiles[copyFrom])
    else
        self.sv.profiles[name] = {}
    end
    Activate(self, name, "new")
    return true
end

-- Copy another profile INTO the active one
function GUI:CopyProfile(from)
    local src = self.sv.profiles[from]
    if not src or from == self.db.profileName then return false end
    if InCombat(self) then
        self:Print("The profile will be copied after combat.")
        self:RunOOC(function() self:CopyProfile(from) end, "profile-copy")
        return true
    end
    local name = self.db.profileName
    self.sv.profiles[name] = U.DeepCopy(src)
    Activate(self, name, "copy")
    return true
end

-- Replace the stored data of a profile (imports / backups). The active
-- profile is re-activated so every module picks the new table up.
function GUI:ReplaceProfile(name, data, reason)
    if not name or type(data) ~= "table" then return false end
    if name == self.db.profileName and InCombat(self) then
        self:Printf("Profile |cff30d1ff%s|r will be replaced after combat.", name)
        self:RunOOC(function() self:ReplaceProfile(name, data, reason) end, "profile-replace:" .. name)
        return false
    end
    U.MergeDefaults(data, self.defaults.profile)
    self.sv.profiles[name] = data
    if name == self.db.profileName then Activate(self, name, reason or "replace") end
    return true
end

-- Delete a profile. Characters / spec assignments that used it fall back to
-- Default (or the active profile when Default itself is deleted) with a notice.
function GUI:DeleteProfile(name)
    if not self.sv.profiles[name] or name == self.db.profileName then return false end
    local fallback = (name ~= DEFAULT_PROFILE) and DEFAULT_PROFILE or self.db.profileName
    self.sv.profiles[name] = nil
    if self.pendingProfile == name then self.pendingProfile, self.pendingReason = nil, nil end
    local notes = {}
    for char, prof in pairs(self.sv.profileKeys) do
        if prof == name then
            self.sv.profileKeys[char] = fallback
            notes[#notes + 1] = (char:match("^(.-) %- ")) or char
        end
    end
    if self.Profiles and self.Profiles.OnProfileDeleted then
        for _, n in ipairs(self.Profiles:OnProfileDeleted(name, fallback)) do notes[#notes + 1] = n end
    end
    if #notes > 0 then
        self.sv.profiles[fallback] = self.sv.profiles[fallback] or {}
        self:Printf("Profile |cffff5555%s|r deleted - now using |cff30d1ff%s|r: %s", name, fallback, table.concat(notes, ", "))
    end
    self:Fire("PROFILE_LIST_CHANGED")
    return true, notes
end

-- Rename a profile; character and spec assignments follow the new name.
function GUI:RenameProfile(old, new)
    local sv = self.sv
    new = U.Trim(new or "")
    if not (old and sv.profiles[old]) then return false, "Unknown profile" end
    if new == "" then return false, "Enter a new name first" end
    if new == old then return false, "That is already its name" end
    if sv.profiles[new] then return false, "A profile with that name already exists" end
    sv.profiles[new], sv.profiles[old] = sv.profiles[old], nil
    for char, prof in pairs(sv.profileKeys) do
        if prof == old then sv.profileKeys[char] = new end
    end
    if self.Profiles and self.Profiles.OnProfileRenamed then self.Profiles:OnProfileRenamed(old, new) end
    if self.db.profileName == old then self.db.profileName = new end
    if self.pendingProfile == old then self.pendingProfile = new end
    self:Fire("PROFILE_RENAMED", old, new)
    self:Fire("PROFILE_LIST_CHANGED")
    return true
end

function GUI:ResetProfile()
    if InCombat(self) then
        self:Print("The profile will be reset after combat.")
        self:RunOOC(function() self:ResetProfile() end, "profile-reset")
        return
    end
    local name = self.db.profileName
    self.sv.profiles[name] = {}
    Activate(self, name, "reset")
end

-- Reset just one module section of the active profile
function GUI:ResetSection(key)
    local defaults = self.defaults.profile[key]
    self.db.profile[key] = defaults and U.DeepCopy(defaults) or nil
    -- modules keep a reference to their section: point it at the new table
    local m = self.GetModuleByKey and self:GetModuleByKey(key)
    if m then m.db = self.db.profile[key] end
    -- Unit Frames / Party & Raid: back to the global Frame Style (its values stay)
    if self.FrameStyle then self.FrameStyle:OnSectionReset(key) end
    self:Fire("PROFILE_SECTION_RESET", key)
end
