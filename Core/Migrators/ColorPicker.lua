-------------------------------------------------------------------------------
-- GravityUI - Migration: Color Picker (account-wide)
--
--   v1 profile.colorPicker = { enabled, hookAllAddons, savedColors, recentColors }
--   -> global.colorpicker   = { enabled, global, saved, recent }
--
-- v1 (AceDB) omits values equal to its defaults: enabled and hookAllAddons
-- default to true there. Saved / recent colors become account-wide: the
-- imported profile first, then every other v1 profile, duplicates dropped,
-- capped at the v2 limits (Widgets/ColorPicker.lua).
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

local V1_DEFAULTS = { enabled = true, hookAllAddons = true }
local MAX_SAVED, MAX_RECENT = 15, 30   -- same as GUI.ColorPicker.MAX_SAVED / MAX_RECENT

local function Limits()
    local CP = GUI.ColorPicker
    return (CP and CP.MAX_SAVED) or MAX_SAVED, (CP and CP.MAX_RECENT) or MAX_RECENT
end

-- appends valid, new colors of src to list; returns how many were added
local function Collect(list, seen, src, limit)
    if type(src) ~= "table" then return 0 end
    local n = 0
    for _, c in ipairs(src) do
        if #list >= limit then break end
        local col = H.Color(c, true)
        if col then
            for i = 1, 4 do col[i] = U.Round(H.Clamp(col[i], 0, 1), 4) end
            local key = ("%.3f,%.3f,%.3f,%.3f"):format(col[1], col[2], col[3], col[4])
            if not seen[key] then
                seen[key] = true
                list[#list + 1] = col
                n = n + 1
            end
        end
    end
    return n
end

local function ApplyColorPicker(v1, g, ctx)
    local cp = H.V1(v1.colorPicker, V1_DEFAULTS)
    local out = type(g.colorpicker) == "table" and g.colorpicker or {}
    g.colorpicker = out

    out.enabled = cp.enabled and true or false
    -- v1: "Use for all addons" only worked together with the custom picker
    out.global = (cp.enabled and cp.hookAllAddons) and true or false
    ctx:Mapped("colorpicker", "colorPicker.enabled", "global.colorpicker.enabled = " .. tostring(out.enabled))
    ctx:Mapped("colorpicker", "colorPicker.hookAllAddons", "global.colorpicker.global = " .. tostring(out.global))

    local maxSaved, maxRecent = Limits()
    local saved, recent, seenS, seenR = {}, {}, {}, {}
    -- colors v2 already has stay in front
    Collect(saved, seenS, out.saved, maxSaved)
    Collect(recent, seenR, out.recent, maxRecent)
    local nS = Collect(saved, seenS, cp.savedColors, maxSaved)
    local nR = Collect(recent, seenR, cp.recentColors, maxRecent)

    local db = ctx.v1db
    if type(db) == "table" and type(db.profiles) == "table" then
        local names = {}
        for name, prof in pairs(db.profiles) do
            if prof ~= v1 and type(prof) == "table" and type(prof.colorPicker) == "table" then
                names[#names + 1] = name
            end
        end
        table.sort(names)
        for _, name in ipairs(names) do
            local p = db.profiles[name].colorPicker
            nS = nS + Collect(saved, seenS, p.savedColors, maxSaved)
            nR = nR + Collect(recent, seenR, p.recentColors, maxRecent)
        end
    end
    out.saved, out.recent = saved, recent
    ctx:Mapped("colorpicker", "colorPicker.savedColors", ("global.colorpicker.saved (%d colors)"):format(nS))
    ctx:Mapped("colorpicker", "colorPicker.recentColors", ("global.colorpicker.recent (%d colors)"):format(nR))
    ctx:Unmapped("colorpicker", "colorPicker.useSquarePicker", "GravityUI always uses the square field")
end

GUI:RegisterMigrator("colorpicker", {
    label = "Color Picker",
    order = 7,
    available = function() return GUI.defaults.global.colorpicker ~= nil end,
    globalFromV1 = function(v1, g, ctx)
        ApplyColorPicker(v1, g, ctx)
    end,
    replacesAddons = {},
})
