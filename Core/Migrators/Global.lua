-------------------------------------------------------------------------------
-- GravityUI v2 - Migration: account-wide settings, theme, colors, buffs
--
--   global : UI scale, performance backup, combat (per character)
--   theme  : accent, fonts            (v1 wins over legacy_eui)
--   colors : class / power overrides  (legacy_eui only, v1 had none)
--   auras  : Blizzard buff / debuff styling (v1 only)
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

-- v1 (AceDB) stores only values that differ from its defaults: the defaults
-- of every key read here, taken from the v1 source.
local V1_GENERAL = {
    themeColor = { 0, 0.5725, 0.988, 1 },
    useClassColorTheme = false,
    font = "Gravity",
    fontSize = 12,
    fontOutline = "OUTLINE",
    uiScale = 0.64,
}
local V1_BUFFBORDERS = {
    enableBuffs = true, enableDebuffs = true, borderSize = 2, enableStyling = false, noBlink = true,
    font = "Gravity", fontOutline = "OUTLINE", fontSize = 12, countFontSize = 12,
    fontColor = { 1, 1, 1, 1 }, countColor = { 1, 1, 1, 1 },
}

-- copy of a v1 section with the v1 defaults merged underneath
function H.V1(section, defaults)
    local t = U.DeepCopy(type(section) == "table" and section or {})
    U.MergeDefaults(t, defaults or {})
    return t
end

-- font names: same family in v1 / v2; names of the external suite's own
-- fonts map to the matching v2 font when there is one
local FONT_ALIAS = { Expressway = "Gravity Expressway" }
function H.Font(name)
    name = H.Media(name)
    if not name or name == "__global" then return nil end
    return FONT_ALIAS[name] or name
end

-- v1 statusbar names ("Gravity Normal", "Gravity v3" ...) do not exist in v2:
-- "" follows the v2 theme statusbar. Other LibSharedMedia names are kept.
local V2_STATUSBARS = { ["Gravity Flat"] = true, ["Gravity Smooth"] = true, ["Gravity Gloss"] = true, ["Gravity Minimal"] = true }
function H.Statusbar(name)
    name = H.Media(name)
    if not name or name == "none" or name == "inherit" then return "" end
    if V2_STATUSBARS[name] then return name end
    if name:find("^Gravity") or name:find("^GUI ") or name == "Square" then return "" end
    return name
end

local OUTLINE = { outline = "OUTLINE", thick = "THICKOUTLINE", none = "", shadow = "" }

-------------------------------------------------------------------------------
-- Account-wide settings
--   uiscale      -> global.uiscale (Core/Scale.lua)
--   fpsBackup    -> global.performance.backup (Core/Performance.lua)
--   sqwAuto      -> char.combat.sqwAuto (Core/Combat.lua), for every character
--                   assigned to an imported profile (via globalOut.__char)
-------------------------------------------------------------------------------
local function PerformanceCVars()
    local set = { Contrast = true }
    local P = GUI.Performance
    if P and type(P.SETTINGS) == "table" then
        for _, s in ipairs(P.SETTINGS) do
            if s.cvar then set[s.cvar] = true end
        end
        return set
    end
    return nil
end

local function ApplyGlobalSettings(v1, g, ctx)
    local gen = H.V1(v1.general, V1_GENERAL)
    -- UI scale: positions of v1 were saved under it, keeping it keeps the layout 1:1
    local scale = H.Num(gen.uiScale)
    if scale and scale > 0 then
        g.uiscale = type(g.uiscale) == "table" and g.uiscale or {}
        g.uiscale.mode = "custom"
        g.uiscale.scale = U.Round(scale, 4)
        ctx:Mapped("global", "general.uiScale", "global.uiscale = custom " .. g.uiscale.scale)
    end

    -- graphics preset backup: only cvars v2 itself restores
    if type(v1.fpsBackup) == "table" and next(v1.fpsBackup) then
        g.performance = type(g.performance) == "table" and g.performance or {}
        local allowed = PerformanceCVars()
        if not allowed then
            -- TODO(global settings): Core/Performance.lua not loaded - keep the v1 backup aside
            g.performance.v1Backup = U.DeepCopy(v1.fpsBackup)
            ctx:Unmapped("global", "fpsBackup", "performance settings not available, stored as performance.v1Backup")
        elseif not g.performance.backup then
            local b, n = {}, 0
            for cvar, value in pairs(v1.fpsBackup) do
                if allowed[cvar] then b[cvar] = tostring(value) n = n + 1 end
            end
            if n > 0 then
                g.performance.backup = b
                ctx:Mapped("global", "fpsBackup", ("global.performance.backup (%d cvars)"):format(n))
            end
        else
            ctx:Unmapped("global", "fpsBackup", "v2 already has its own backup")
        end
    end

    -- auto spell queue window (v1 per profile, v2 per character)
    local ui = type(v1.uiimprovements) == "table" and v1.uiimprovements or {}
    local sqw = ui.sqwAutoOptimize
    if sqw == nil then sqw = true end
    g.__char = g.__char or {}
    g.__char.combat = { sqwAuto = sqw and true or false }
    ctx:Mapped("global", "uiimprovements.sqwAutoOptimize", "char.combat.sqwAuto")

    -- combat text / damage numbers were written straight to CVars by v1 and
    -- persist on their own; v2 reads the CVars live
    ctx:Unmapped("global", "uiimprovements.showDamageNumbers/showHealingNumbers/scrollingCombatText",
        "stored in game CVars already")
    -- TODO(global settings): combat timer (uiimprovements.combatTimer) once v2 has one
end

GUI:RegisterMigrator("global", {
    label = "Global Settings",
    order = 1,
    -- UI scales the source positions were saved under (v1, legacy_eui)
    sourceScales = function(v1, eui)
        local a = v1 and H.Num(H.V1(v1.general, V1_GENERAL).uiScale) or nil
        local b = eui and eui.root and H.Num(eui.root.ppUIScale) or nil
        return a, b
    end,
    globalFromEUI = function(eui, g, ctx)
        local s = H.Num(eui.root.ppUIScale)
        if s and s > 0 then
            g.uiscale = type(g.uiscale) == "table" and g.uiscale or {}
            g.uiscale.mode = "custom"
            g.uiscale.scale = U.Round(s, 4)
            ctx:Mapped("global", "ppUIScale", "global.uiscale = custom " .. g.uiscale.scale)
        end
    end,
    globalFromV1 = function(v1, g, ctx)
        ApplyGlobalSettings(v1, g, ctx)
    end,
})

-------------------------------------------------------------------------------
-- Theme
-------------------------------------------------------------------------------
GUI:RegisterMigrator("theme", {
    label = "Theme",
    order = 5,
    fromEUI = function(eui, out, ctx)
        local theme = H.Section(out, "theme")
        local acc = eui.profile.euiAccent
        if type(acc) == "table" then
            local c = H.Color(acc.custom)
            if c then theme.accent = c ctx:Mapped("theme", "euiAccent.custom", "theme.accent") end
            if acc.useClass ~= nil then theme.useClassAccent = acc.useClass and true or false end
        end
        local fonts = type(eui.profile.fonts) == "table" and eui.profile.fonts or eui.root.fonts
        if type(fonts) == "table" then
            local f = H.Font(fonts.global)
            if f then theme.font = f ctx:Mapped("theme", "fonts.global", "theme.font") end
            local o = OUTLINE[fonts.outlineMode or ""]
            if o then
                theme.fontOutline = o
                theme.fontShadow = (fonts.outlineMode == "shadow") or nil
                ctx:Mapped("theme", "fonts.outlineMode", "theme.fontOutline")
            end
        end
    end,
    fromV1 = function(v1, out, ctx)
        local theme = H.Section(out, "theme")
        local gen = H.V1(v1.general, V1_GENERAL)
        theme.accent = H.Color(gen.themeColor) or theme.accent
        theme.useClassAccent = gen.useClassColorTheme and true or false
        theme.font = H.Font(gen.font) or theme.font
        theme.fontSize = H.Num(gen.fontSize, 12)
        theme.fontOutline = gen.fontOutline or "OUTLINE"
        ctx:Mapped("theme", "general.themeColor", "theme.accent")
        ctx:Mapped("theme", "general.useClassColorTheme", "theme.useClassAccent")
        ctx:Mapped("theme", "general.font/fontSize/fontOutline", "theme.font/fontSize/fontOutline")
        ctx:Unmapped("theme", "general.themeBgColor", "v1 options window background, v2 keeps its own")
        ctx:Unmapped("theme", "general.castbarTicks", "no castbar ticks in v2 yet")
    end,
})

-------------------------------------------------------------------------------
-- Colors (class / power overrides of the external suite; v1 had none)
-------------------------------------------------------------------------------
local COLOR_GROUPS = { class = "class", power = "power", resource = "resource", classResource = "resource" }

GUI:RegisterMigrator("colors", {
    label = "Colors",
    order = 6,
    fromEUI = function(eui, out, ctx)
        local cc = eui.profile.customColors
        if type(cc) ~= "table" then return end
        local colors = H.Section(out, "colors")
        for src, dst in pairs(COLOR_GROUPS) do
            if type(cc[src]) == "table" then
                for token, c in pairs(cc[src]) do
                    local col = H.Color(c)
                    if col and type(token) == "string" then
                        H.Set(colors, dst .. "." .. token:upper(), col)
                        ctx:Mapped("colors", "customColors." .. src .. "." .. token, "colors." .. dst)
                    end
                end
            end
        end
    end,
})

-------------------------------------------------------------------------------
-- Buffs & Debuffs (v1 skinned Blizzard's buff / debuff frames like v2)
-------------------------------------------------------------------------------
GUI:RegisterMigrator("auras", {
    label = "Buffs & Debuffs",
    order = 90,
    available = function() return GUI.defaults.profile.auras ~= nil end,
    fromV1 = function(v1, out, ctx)
        local ui = type(v1.uiimprovements) == "table" and v1.uiimprovements or nil
        if not (ui and type(ui.buffBorders) == "table") then return end
        local b = H.V1(ui.buffBorders, V1_BUFFBORDERS)
        local a = H.Section(out, "auras")
        a.skin = (b.enableBuffs or b.enableDebuffs) and true or false
        a.borderSize = H.Num(b.borderSize, 1)
        a.noBlink = b.noBlink and true or false
        local font = H.Font(b.font)
        local themeFont = out.theme and out.theme.font or "Gravity"
        local outline = b.fontOutline or "OUTLINE"
        a.duration = { style = b.enableStyling and true or false, size = H.Num(b.fontSize, 11),
                       font = (font and font ~= themeFont) and font or "", outline = outline,
                       -- v1 painted the duration in one color (white by default) while styling was on
                       colorMode = b.enableStyling and "custom" or "blizzard",
                       color = H.Color(b.fontColor, true), expiringColor = H.Color(b.fontColor, true) }
        a.count = { style = b.enableStyling and true or false, size = H.Num(b.countFontSize, 12),
                    font = (font and font ~= themeFont) and font or "", outline = outline,
                    color = H.Color(b.countColor, true) }
        ctx:Mapped("auras", "uiimprovements.buffBorders", "auras (skin, borderSize, noBlink, duration, count)")
        if b.hideBuffFrame or b.hideDebuffFrame then
            ctx:Unmapped("auras", "buffBorders.hideBuffFrame/hideDebuffFrame", "use Blizzard Edit Mode visibility")
        end
    end,
})
