-------------------------------------------------------------------------------
-- GravityUI - Import / Export
-- Uses the native C_EncodingUtil (CBOR + Deflate + Base64), no extra libs.
--
-- String format:   !GUI2!<base64>
-- Payload:         { v = FORMAT, kind = "profile"|"module", key = "...",
--                    name = "...", addon = version, data = { ... } }
--
--   GUI:ExportProfile()                  -> string (whole active profile, defaults stripped)
--   GUI:ExportSection(key)               -> string (one module section)
--   GUI:DecodeString(str)                -> payload | nil, err
--   GUI:ImportPayload(payload)           -> true[, "queued"] | false, err (module strings;
--                                          full profiles: GUI.Profiles:ImportProfileString)
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local PREFIX = "!GUI2!"
local FORMAT = 1
local E = C_EncodingUtil

local function Encode(payload)
    if not (E and E.SerializeCBOR) then return nil, "C_EncodingUtil not available" end
    local ok, out = pcall(function()
        local cbor = E.SerializeCBOR(payload)
        local zipped = E.CompressString(cbor, Enum.CompressionMethod.Deflate, Enum.CompressionLevel.OptimizeForSize)
        return PREFIX .. E.EncodeBase64(zipped)
    end)
    if not ok then return nil, out end
    return out
end

function GUI:DecodeString(str)
    if type(str) ~= "string" then return nil, "No string" end
    str = U.Trim(str)
    if str:sub(1, #PREFIX) ~= PREFIX then return nil, "Not a GravityUI string" end
    if not (E and E.DecodeBase64) then return nil, "C_EncodingUtil not available" end
    local ok, payload = pcall(function()
        local zipped = E.DecodeBase64(str:sub(#PREFIX + 1))
        local cbor = E.DecompressString(zipped, Enum.CompressionMethod.Deflate)
        return E.DeserializeCBOR(cbor)
    end)
    if not ok or type(payload) ~= "table" then return nil, "Corrupt or incomplete string" end
    if type(payload.v) ~= "number" or payload.v > FORMAT then
        return nil, "String was made with a newer GravityUI version"
    end
    if type(payload.data) ~= "table" then return nil, "String contains no data" end
    return payload
end

function GUI:ExportProfile()
    local data = U.StripDefaults(self.db.profile, self.defaults.profile)
    return Encode({
        v = FORMAT, kind = "profile", name = self.db.profileName,
        addon = self.version, data = data,
    })
end

function GUI:ExportSection(key)
    local section = self.db.profile[key]
    if type(section) ~= "table" then return nil, "Unknown section: " .. tostring(key) end
    -- Unit Frames / Party & Raid: the global Frame Style values they show go along
    if self.FrameStyle and self.FrameStyle.ExportCopy then section = self.FrameStyle:ExportCopy(key, section) end
    local data = U.StripDefaults(section, self.defaults.profile[key])
    -- modules carry their frame positions (default positions are not stored:
    -- an empty list means "all default") and their on / off state along
    local movers, enabled
    local mod = self:GetModuleByKey(key)
    if mod then
        movers = {}
        local owner = self.Profiles and self.Profiles.MoverOwner
        for mk, pos in pairs(self.db.profile.movers or {}) do
            if owner and owner(mk) == key then movers[mk] = U.DeepCopy(pos) end
        end
        enabled = mod:IsEnabledInProfile() and true or false
    end
    return Encode({
        v = FORMAT, kind = "module", key = key, name = self.db.profileName,
        addon = self.version, data = data, movers = movers, enabled = enabled,
    })
end

function GUI:GetModuleByKey(key)
    for _, m in pairs(self.modules) do
        if m.key == key then return m end
    end
end

-- module import: merges into the active profile (queued in combat, the
-- PROFILE_CHANGED rebuild touches secure frames). Full profiles go through
-- GUI.Profiles:ImportProfileString (backup + profileMeta).
function GUI:ImportPayload(payload)
    if type(payload) ~= "table" then return false, "Unknown string type" end
    if payload.kind == "profile" then
        return false, "Use the profile import for complete profiles"
    elseif payload.kind == "module" then
        local key = payload.key
        if type(key) ~= "string" or not self.defaults.profile[key] then
            return false, "This module does not exist in your GravityUI version"
        end
        if InCombatLockdown() then
            self:RunOOC(function() self:ImportPayload(payload) end, "profile-import-module:" .. key)
            return true, "queued"
        end
        -- undo: Profiles & Sharing > Profiles > Restore backup
        if self.Profiles and self.Profiles.Backup then
            self.Profiles:Backup(self.db.profileName, "before import")
            self.Profiles:RememberImport(nil, self.db.profileName)
        end
        local section = U.DeepCopy(payload.data)
        U.MergeDefaults(section, self.defaults.profile[key])
        if self.FrameStyle and self.FrameStyle.Materialize then self.FrameStyle:Materialize(key, section) end
        self.db.profile[key] = section
        if type(payload.movers) == "table" then
            for mk, pos in pairs(payload.movers) do
                self.db.profile.movers[mk] = U.DeepCopy(pos)
            end
        end
        self:Fire("PROFILE_CHANGED", self.db.profileName)
        return true
    end
    return false, "Unknown string type"
end
