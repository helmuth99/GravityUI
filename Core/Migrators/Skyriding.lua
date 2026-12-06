-------------------------------------------------------------------------------
-- GravityUI - Migration: Skyriding
--
--   v1: profile.skyriding (Features > Dragonriding). AceDB stores only
--       changed values, so the v1 defaults are merged in first.
--       The external suite's skyriding HUD is not converted (not owned by
--       v1): no fromEUI.
--
-- Position: v1 centered its vigor bar on UIParent (offsetX / offsetY, v1 UI
-- units). The v2 element is the whole column (Second Wind dots above / bar
-- below the charges), so the center is shifted by the rows v1 drew around
-- the bar; the charges stay exactly where they were.
-- replacesAddons stays empty: v1 is turned off by the import itself.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H
local U = GUI.Utils

local function Round(v) return U.Round(v) end
local R = "skyriding"
local MOVER = "Skyriding"

-- v1 defaults of every key read here (taken from the v1 source, core/defaults.lua)
local V1 = {
    enabled = true, visibility = "AUTO", fadeDelay = 1, fadeDuration = 0.3,
    width = 286, vigorHeight = 20, secondWindHeight = 20, barTexture = "Gravity v3",
    secondWindMode = "MINIBAR", secondWindScale = 1,
    locked = false, offsetX = 0, offsetY = -308.33,
    useThemeColorVigor = true, barColor = { 0.2, 0.8, 1, 1 },
    useThemeColorSecondWind = false, secondWindColor = { 1, 0.8, 0.2, 1 },
    backgroundColor = { 0.102, 0.102, 0.102, 0.8 }, secondWindBackgroundColor = { 0.102, 0.102, 0.102, 0.8 },
    rechargeColor = { 0.4, 0.902, 1, 0.6 },
    showSegments = true, segmentThickness = 1, segmentColor = { 0, 0, 0, 0.5 },
    showVigorText = true, vigorTextFormat = "CURRENT", vigorFontSize = 12,
    showSpeed = true, speedFormat = "PERCENT", speedFontSize = 11,
    showAbilityIcon = false,
}

local VIS = { AUTO = "AUTO", ALWAYS = "ALWAYS", FLYING_ONLY = "MOUNTED" }
local SW_MODES = { PIPS = "PIPS", MINIBAR = "MINIBAR", TEXT = "TEXT", HIDDEN = "HIDDEN" }
local GAP = 2   -- v2 default row spacing (v1: 2 to the Second Wind bar, 3 to the dots)

local function Bool(v) return v and true or false end

local function FromV1(v1, out, ctx)
    local raw = type(v1.skyriding) == "table" and v1.skyriding or {}
    local s = H.V1(raw, V1)
    local sr = H.Section(out, R)

    if s.enabled == false then
        H.Section(out, "modules").Skyriding = false
        ctx:Mapped(R, "enabled = false", "modules.Skyriding = false")
    end

    -- visibility
    sr.visibility = VIS[s.visibility] or "AUTO"
    sr.fadeDelay = H.Clamp(s.fadeDelay, 0, 10) or 1
    sr.fadeDuration = H.Clamp(s.fadeDuration, 0.1, 1) or 0.3
    ctx:Mapped(R, "visibility/fadeDelay/fadeDuration", "skyriding.visibility (FLYING_ONLY -> MOUNTED)/fadeDelay/fadeDuration")

    -- size / texture / colors
    local width = Round(ctx:Scale(H.Num(s.width, 286), "v1") or 286)
    sr.width = math.max(60, math.min(600, width))
    if s.barTexture == "Solid" then
        sr.texture = "Solid"
    else
        sr.texture = H.Statusbar(s.barTexture)
    end
    sr.bgColor = H.Color(s.backgroundColor, true) or { 0.1, 0.1, 0.1, 0.8 }
    sr.border = { size = 1, color = { 0, 0, 0, 1 } }
    sr.gap = GAP
    ctx:Mapped(R, "width/barTexture/backgroundColor", "skyriding.width/texture/bgColor (1px black border like v1)")

    local vh = math.max(2, math.min(40, Round(ctx:Scale(H.Num(s.vigorHeight, 20), "v1") or 20)))
    sr.charges = {
        height = vh,
        spacing = 0,
        useAccent = Bool(s.useThemeColorVigor),
        color = H.Color(s.barColor, true) or { 0.2, 0.8, 1, 1 },
        recharge = true,
        rechargeColor = H.Color(s.rechargeColor, true) or { 0.4, 0.9, 1, 0.6 },
        pulse = true,
        markers = Bool(s.showSegments),
        markerSize = H.Clamp(s.segmentThickness, 1, 4) or 1,
        markerColor = H.Color(s.segmentColor, true) or { 0, 0, 0, 0.5 },
        smooth = true, flash = true, sound = false,
    }
    ctx:Mapped(R, "vigorHeight/useThemeColorVigor/barColor/rechargeColor/showSegments/segmentThickness/segmentColor",
        "skyriding.charges.* (one continuous bar with markers, like v1)")

    local mode = SW_MODES[s.secondWindMode] or "MINIBAR"
    local swh = math.max(2, math.min(30, Round(ctx:Scale(H.Num(s.secondWindHeight, 20), "v1") or 20)))
    local dot = math.max(3, math.min(20, Round(6 * (H.Num(s.secondWindScale, 1) or 1))))
    sr.secondWind = {
        mode = mode,
        height = swh,
        pipSize = dot,
        useAccent = Bool(s.useThemeColorSecondWind),
        color = H.Color(s.secondWindColor, true) or { 1, 0.8, 0.2, 1 },
        rechargeColor = { 1, 0.9, 0.4, 0.6 },
        bgColor = H.Color(s.secondWindBackgroundColor, true) or H.Color(s.backgroundColor, true) or { 0.1, 0.1, 0.1, 0.8 },
    }
    ctx:Mapped(R, "secondWindMode/secondWindHeight/secondWindScale/secondWindColor/secondWindBackgroundColor",
        "skyriding.secondWind.mode/height/pipSize/color/bgColor")

    -- speed
    sr.speed = { format = (s.speedFormat == "RAW") and "RAW" or "PERCENT" }
    ctx:Mapped(R, "speedFormat", "skyriding.speed.format (percent is now % of run speed: v1 showed yards/s x 10)")

    -- texts (v1: theme font, always outlined)
    local function Txt(show, size, point, x, y, extra)
        local t = { show = Bool(show), size = H.Clamp(size, 6, 32) or 12, font = "", outline = "OUTLINE",
                    point = point, x = x, y = y, color = { 1, 1, 1 } }
        for k, v in pairs(extra or {}) do t[k] = v end
        return t
    end
    sr.texts = {
        charges = Txt(s.showVigorText, s.vigorFontSize, "LEFT", 4, 0,
            { format = (s.vigorTextFormat == "FRACTION") and "FRACTION" or "CURRENT" }),
        speed = Txt(s.showSpeed, s.speedFontSize, "RIGHT", -4, 0, { onBar = true }),
        secondWind = Txt(true, 10, "TOP", 0, -2),
        cooldown = Txt(true, H.Clamp(s.vigorFontSize, 6, 32) or 12, "CENTER", 0, 0),
    }
    ctx:Mapped(R, "showVigorText/vigorTextFormat/vigorFontSize/showSpeed/speedFontSize", "skyriding.texts.charges/speed (outline kept)")

    -- ability icon
    sr.abilities = { show = Bool(s.showAbilityIcon), whirling = true, aerialHalt = false, size = 0, spacing = 2, side = "RIGHT" }
    ctx:Mapped(R, "showAbilityIcon", "skyriding.abilities.show + whirling")

    -- position: center of the v1 vigor bar -> center of the v2 column (the
    -- shift is in v2 units: rows above / below the charges, gap 2)
    local above = (mode == "PIPS") and (dot + GAP) or 0
    local below = (mode == "MINIBAR") and (GAP + swh) or 0
    local pos = ctx:Pos("v1", "CENTER", "UIParent", "CENTER", H.Num(s.offsetX, 0) or 0, H.Num(s.offsetY, -308.33) or -308.33)
    pos.y = ctx:Snap(pos.y + (above - below) / 2)
    ctx:SetMover(out, MOVER, pos)
    ctx:Mapped(R, "offsetX/offsetY", "movers.Skyriding (CENTER of UIParent, column center)")
    if raw.locked ~= nil then
        ctx:Unmapped(R, "locked", "GravityUI moves every element in Edit Mode (/gui move); there is no per-element lock")
    end
end

GUI:RegisterMigrator("skyriding", {
    label = "Skyriding",
    order = 60,
    available = function() return GUI.defaults.profile.skyriding ~= nil end,
    fromV1 = FromV1,
    replacesAddons = {},
})
