-------------------------------------------------------------------------------
-- GravityUI - Migration: AFK Screen
--
--   v1: profile.screenindicators.afkScreen (Indicators > AFK Screen). AceDB
--       stores only changed values, so the v1 defaults are merged in first.
--       Every option of the v1 tab has a v2 counterpart:
--         enabled            -> modules.AFKScreen
--         preventInAh        -> afkscreen.preventInAh
--         camTurnSpeed       -> afkscreen.camera.speed (degrees per second)
--         rotationDirection  -> afkscreen.camera.direction (1/2/3 -> LEFT/RIGHT/RANDOM)
--         useClassColor / useThemeColor / customColor -> afkscreen.colorMode / color
--         showCharacter / animationState -> afkscreen.model.show / animation
--         showTitle / showGuild / showBrackets / showRank / showRealm -> afkscreen.info.*
--         showClock / timeFormat / showAmPm / showTimer / displaySeconds -> afkscreen.time.*
--       v1's look (dark full-screen overlay, theme font) is kept by the v2
--       defaults; the notifications are new in v2 and start with defaults.
--   The external suite's saved data was checked: it has no AFK screen (only
--   an AFK status text on its unit frames), so there is no fromEUI.
-- replacesAddons stays empty: v1 is turned off by the import itself.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H
local U = GUI.Utils

local MOD = "afkscreen"

-- v1 defaults of every key read here (taken from the v1 source, core/defaults.lua)
local V1 = {
    enabled = false, camTurnSpeed = 3, rotationDirection = 1,
    useClassColor = true, useThemeColor = false, customColor = { 1, 1, 1, 1 },
    preventInAh = true, showCharacter = true, animationState = 0,
    showRealm = false, showTitle = true, showGuild = true, showBrackets = true, showRank = false,
    displaySeconds = true, timeFormat = 1, showAmPm = false, showClock = true, showTimer = true,
}

local DIRECTIONS = { [1] = "LEFT", [2] = "RIGHT", [3] = "RANDOM" }
local FORMATS = { [1] = "24H", [2] = "12H", [3] = "12H_SHORT" }
local ANIMATIONS = { [0] = true, [4] = true, [5] = true, [69] = true }

local function Bool(v) return v and true or false end

local function FromV1(v1, out, ctx)
    local si = type(v1.screenindicators) == "table" and v1.screenindicators or {}
    local raw = type(si.afkScreen) == "table" and si.afkScreen or {}
    local s = H.V1(raw, V1)
    local a = H.Section(out, MOD)

    H.Section(out, "modules").AFKScreen = Bool(s.enabled)
    ctx:Mapped(MOD, "enabled", "modules.AFKScreen")

    a.preventInAh = Bool(s.preventInAh)
    ctx:Mapped(MOD, "preventInAh", "afkscreen.preventInAh (also covers crafting orders)")

    local speed = H.Clamp(U.Round(H.Num(s.camTurnSpeed, 3) or 3), 1, 10) or 3
    a.camera = { rotate = true, speed = speed, direction = DIRECTIONS[H.Num(s.rotationDirection, 1)] or "LEFT" }
    ctx:Mapped(MOD, "camTurnSpeed/rotationDirection", "afkscreen.camera.speed/direction")

    if s.useClassColor then
        a.colorMode = "class"
    elseif s.useThemeColor then
        a.colorMode = "accent"
    else
        a.colorMode = "custom"
    end
    a.color = H.Color(s.customColor, false) or { 1, 1, 1 }
    ctx:Mapped(MOD, "useClassColor/useThemeColor/customColor", "afkscreen.colorMode/color")

    local anim = H.Num(s.animationState, 0) or 0
    a.model = { show = Bool(s.showCharacter), animation = ANIMATIONS[anim] and anim or 0, scale = 1 }
    ctx:Mapped(MOD, "showCharacter/animationState", "afkscreen.model.show/animation")

    a.info = {
        title = Bool(s.showTitle), guild = Bool(s.showGuild), brackets = Bool(s.showBrackets),
        rank = Bool(s.showRank), realm = Bool(s.showRealm),
    }
    ctx:Mapped(MOD, "showTitle/showGuild/showBrackets/showRank/showRealm", "afkscreen.info.*")

    a.time = {
        clock = Bool(s.showClock), format = FORMATS[H.Num(s.timeFormat, 1)] or "24H", ampm = Bool(s.showAmPm),
        localTime = false, timer = Bool(s.showTimer), seconds = Bool(s.displaySeconds),
    }
    ctx:Mapped(MOD, "showClock/timeFormat/showAmPm/showTimer/displaySeconds", "afkscreen.time.* (realm time like v1)")

    -- keys without an option in the v1 tab (never reachable from its interface)
    if raw.fpView ~= nil then
        ctx:Unmapped(MOD, "fpView", "had no option in v1; GravityUI keeps your camera view and only rotates it")
    end
    if raw.resetCamera ~= nil then
        ctx:Unmapped(MOD, "resetCamera", "had no option in v1; GravityUI never resets your camera")
    end
end

GUI:RegisterMigrator(MOD, {
    label = "AFK Screen",
    order = 64,
    available = function() return GUI.defaults.profile.afkscreen ~= nil end,
    fromV1 = FromV1,
    replacesAddons = {},
})
