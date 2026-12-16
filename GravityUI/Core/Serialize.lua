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
--                                          (frame positions rebased to the screen region
--                                          they had on the exporting screen, see below)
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
    self:RebaseImportedMovers(payload, str)
    return payload
end

-- size of the exporting screen in UI units (exports carry it; for older
-- strings the shipped profiles name the resolution + UI scale they were made on)
local function ScreenOf(res, scale)
    local rw, rh = tostring(res or ""):match("^(%d+)%s*[xX]%s*(%d+)$")
    rw, rh, scale = tonumber(rw), tonumber(rh), tonumber(scale)
    if not (rw and rh and scale and scale > 0 and rh > 0) then return nil end
    local h = 768 / scale
    return h * rw / rh, h
end

local function KnownScreen(str)
    local P = GUI.Profiles
    if not P then return nil end
    local function Same(s) return type(s) == "string" and U.Trim(s) == str end
    for _, def in pairs(P.community or {}) do
        if Same(def.string) then return ScreenOf(def.resolution, def.uiScale) end
    end
    local sd = P.standardDef
    if sd and (Same(sd.string) or Same(sd.foreverString)) then return ScreenOf(sd.resolution, sd.uiScale) end
    return nil
end

-- Positions are offsets from a screen point (e.g. the left edge): on another
-- resolution / UI scale an element made for the middle of the screen would
-- land off center. Every position hanging from the screen is rebased to the
-- screen point of its region on the exporting screen (middle = CENTER).
function GUI:RebaseImportedMovers(payload, str)
    if not self.RebaseMoverPositions then return end
    local w, h
    local sc = payload.screen
    if type(sc) == "table" and tonumber(sc.w) and tonumber(sc.h) then
        w, h = tonumber(sc.w), tonumber(sc.h)
    else
        w, h = KnownScreen(str)
    end
    if not (w and h) then return end
    if type(payload.data.movers) == "table" then self:RebaseMoverPositions(payload.data.movers, w, h) end
    if type(payload.movers) == "table" then self:RebaseMoverPositions(payload.movers, w, h) end
end

local function Screen()
    local w, h = UIParent:GetSize()
    if type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then
        return { w = U.Round(w, 2), h = U.Round(h, 2) }
    end
end

function GUI:ExportProfile()
    local data = U.StripDefaults(self.db.profile, self.defaults.profile)
    return Encode({
        v = FORMAT, kind = "profile", name = self.db.profileName,
        addon = self.version, data = data, screen = Screen(),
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
        addon = self.version, data = data, movers = movers, enabled = enabled, screen = Screen(),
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
