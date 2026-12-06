-------------------------------------------------------------------------------
-- GravityUI - GravityUI v1 side by side
--
-- While v1 is still loaded next to v2 (during the switch), both may restyle
-- the same Blizzard frames. Modules ask here whether v1 actively owns a
-- feature and then stay out of its way:
--   GUI:IsV1Loaded()
--   GUI:V1Profile()                                   -- v1 profile of this character (read only)
--   GUI:IsV1FeatureActive("uiimprovements.chat.enabled", true)
--     path    = dot path inside the v1 profile
--     default = v1's default while the key is unset (v1 stores changes only)
--   GUI:NotifyV1Conflict(key, text)                   -- prints once per session
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

function GUI:IsV1Loaded()
    if self.isV1Replaced then return false end      -- we are "GravityUI" ourselves
    if not (C_AddOns and C_AddOns.IsAddOnLoaded) then return false end
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "GravityUI")
    return ok and loaded and true or false
end

function GUI:V1Profile()
    if not self:IsV1Loaded() then return nil end
    local db = rawget(_G, "GravityUI_DB")
    if type(db) ~= "table" or type(db.profiles) ~= "table" then return nil end
    local keys = type(db.profileKeys) == "table" and db.profileKeys or {}
    local name = keys[U.PlayerKey()] or "Default"
    local prof = db.profiles[name]
    -- a missing profile means v1 runs on its defaults
    return type(prof) == "table" and prof or {}
end

function GUI:IsV1FeatureActive(path, default)
    local prof = self:V1Profile()
    if not prof or type(path) ~= "string" then return false end
    local node = prof
    for part in path:gmatch("[^%.]+") do
        if type(node) ~= "table" then
            node = nil
            break
        end
        node = node[part]
    end
    if node == nil then return default and true or false end
    return node and true or false
end

local told = {}
function GUI:NotifyV1Conflict(key, text)
    if told[key] then return end
    told[key] = true
    self:Print(text)
end
