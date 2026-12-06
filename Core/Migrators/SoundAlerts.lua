-------------------------------------------------------------------------------
-- GravityUI - Migration: Sound Alerts
--
--   v1: profile.soundAlerts (Features > Sound Alerts)
--       { enabled, channel, payloadMeta, sharedMediaNameToPayload,
--         nextCustomPayload }
--   v2: modules.SoundAlerts, profile.soundalerts.channel and
--       profile.soundalerts.legacy = { payloads = { [n] = name }, names = { [name] = n } }
--
-- The v1 payload numbers (-200000 and below) are already stored in Blizzard's
-- Cooldown Manager layouts, so they are kept exactly; only the sound names are
-- mapped. v1 numbered them per profile, so they stay per profile (legacy) -
-- new v2 payloads come from an account-wide list starting at -300000 and can
-- never collide with them (nextCustomPayload is therefore not needed).
-- SavedVariables may hold the numeric keys as strings: converted to numbers.
-- v1 registered its sounds without a prefix ("AirHorn"), v2 registers the same
-- files as "Gravity: AirHorn"; other LibSharedMedia names are kept.
-- An older v1 build stored "replace Blizzard sound X by Y" (soundAlerts.sounds):
-- not converted, v2 cannot silence Blizzard's sound without replacing its code.
-- The external suite has no comparable data (checked): no fromEUI.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H

local R = "soundalerts"
local CHANNELS = { Master = true, SFX = true, Music = true, Ambience = true, Dialog = true }
local OWN_PREFIX = "Gravity: "
local ALIAS = { ["Big Kiss"] = "bigkiss" }

local function SoundName(name)
    name = H.Media(name)
    if not name then return nil end
    if name:find("^" .. OWN_PREFIX) then return name end
    local own = OWN_PREFIX .. (ALIAS[name] or name)
    local LSM = GUI.LSM
    if LSM and LSM:Fetch("sound", own, true) then return own end
    return name
end

local function Payload(v)
    v = tonumber(v)
    if v and v < 0 and v == math.floor(v) then return v end
    return nil
end

local function FromV1(v1, out, ctx)
    local raw = v1.soundAlerts
    if type(raw) ~= "table" then return end
    local sa = H.Section(out, R)

    -- v1 default: off
    H.Section(out, "modules").SoundAlerts = raw.enabled == true
    ctx:Mapped(R, "enabled", "modules.SoundAlerts")

    sa.channel = CHANNELS[raw.channel] and raw.channel or "Master"
    ctx:Mapped(R, "channel", "soundalerts.channel")

    local legacy = { payloads = {}, names = {} }
    local count = 0
    if type(raw.payloadMeta) == "table" then
        for key, meta in pairs(raw.payloadMeta) do
            local n = Payload(key)
            if n and type(meta) == "table" and (meta.type == nil or meta.type == "sharedmedia") then
                local name = SoundName(meta.key)
                if name then
                    legacy.payloads[n] = name
                    count = count + 1
                end
            end
        end
    end
    if type(raw.sharedMediaNameToPayload) == "table" then
        for key, value in pairs(raw.sharedMediaNameToPayload) do
            local n, name = Payload(value), SoundName(key)
            if n and name then
                legacy.names[name] = n
                if legacy.payloads[n] == nil then
                    legacy.payloads[n] = name
                    count = count + 1
                end
            end
        end
    end
    sa.legacy = legacy
    ctx:Mapped(R, "payloadMeta/sharedMediaNameToPayload",
        ("soundalerts.legacy (%d sounds, numbers kept, names -> GravityUI sounds)"):format(count))

    if raw.nextCustomPayload ~= nil then
        ctx:Unmapped(R, "nextCustomPayload", "not needed: GravityUI allocates new payloads account-wide from -300000 down")
    end
    if type(raw.sounds) == "table" then
        ctx:Unmapped(R, "sounds", "older 'replace a Blizzard sound' list: GravityUI cannot silence Blizzard's sound "
            .. "without replacing its code - pick the sound in the alert's GravityUI submenu instead")
    end
end

GUI:RegisterMigrator("soundalerts", {
    label = "Sound Alerts",
    order = 62,
    available = function() return GUI.defaults.profile.soundalerts ~= nil end,
    fromV1 = FromV1,
    replacesAddons = {},
})
