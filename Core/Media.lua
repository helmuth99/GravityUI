-------------------------------------------------------------------------------
-- GravityUI v2 - Media
-- Registers our fonts / textures / sounds with LibSharedMedia and offers
-- lookup helpers that always return a valid path.
-------------------------------------------------------------------------------
local _, GUI = ...

local LSM = LibStub("LibSharedMedia-3.0")
GUI.LSM = LSM

local P = GUI.mediaPath
local M = {}
GUI.Media = M

M.tex = {
    white    = P .. "Textures\\White8",
    fadeH    = P .. "Textures\\FadeH",
    fadeV    = P .. "Textures\\FadeV",
    shadow   = P .. "Textures\\Shadow",
    circle   = P .. "Textures\\Circle",
    glow     = P .. "Textures\\Glow",
    pill     = P .. "Textures\\Pill",
    stripe   = P .. "Textures\\Stripe",
    logo     = P .. "Logo\\mark",
    logoS    = P .. "Logo\\mark_small",
    wordmark = P .. "Logo\\wordmark",
    icon     = P .. "Logo\\icon",
    discord  = P .. "Icons\\discord",
    -- GravityUI role icons (white glyph + dark outline, tinted in code)
    roleTank   = P .. "Icons\\role_tank",
    roleHealer = P .. "Icons\\role_healer",
    roleDps    = P .. "Icons\\role_dps",
}

-- Default names used by Theme defaults
M.DEFAULT_FONT      = "Gravity"
M.DEFAULT_STATUSBAR = "Gravity Smooth"

local MT = LSM.MediaType
local L = LSM.LOCALE_BIT_western + LSM.LOCALE_BIT_ruRU

-- Fonts (own font family from GravityUI)
LSM:Register(MT.FONT, "Gravity",            P .. "Fonts\\Gravity.ttf", L)
LSM:Register(MT.FONT, "Gravity Regular",    P .. "Fonts\\Gravity-Regular.ttf", L)
LSM:Register(MT.FONT, "Gravity Light",      P .. "Fonts\\Gravity-Light.ttf", L)
LSM:Register(MT.FONT, "Gravity Thin",       P .. "Fonts\\Gravity-Thin.ttf", L)
LSM:Register(MT.FONT, "Gravity Bold",       P .. "Fonts\\Gravity-Bold.ttf", L)
LSM:Register(MT.FONT, "Gravity ExtraBold",  P .. "Fonts\\Gravity-ExtraBold.ttf", L)
LSM:Register(MT.FONT, "Gravity Expressway", P .. "Fonts\\Gravity-Expressway.TTF", L)
LSM:Register(MT.FONT, "Gravity Gotham",     P .. "Fonts\\Gravity-Gotham.ttf", L)

-- Statusbars
LSM:Register(MT.STATUSBAR, "Gravity Flat",    P .. "Textures\\Statusbar_Flat")
LSM:Register(MT.STATUSBAR, "Gravity Smooth",  P .. "Textures\\Statusbar_Smooth")
LSM:Register(MT.STATUSBAR, "Gravity Gloss",   P .. "Textures\\Statusbar_Gloss")
LSM:Register(MT.STATUSBAR, "Gravity Minimal", P .. "Textures\\Statusbar_Minimal")

-- Backgrounds / borders
LSM:Register(MT.BACKGROUND, "Gravity Solid", M.tex.white)
LSM:Register(MT.BORDER,     "Gravity Pixel", M.tex.white)

function M:Font(name)
    return LSM:Fetch(MT.FONT, name or M.DEFAULT_FONT, true)
        or LSM:Fetch(MT.FONT, M.DEFAULT_FONT, true)
        or STANDARD_TEXT_FONT
end

function M:Statusbar(name)
    return LSM:Fetch(MT.STATUSBAR, name or M.DEFAULT_STATUSBAR, true)
        or LSM:Fetch(MT.STATUSBAR, M.DEFAULT_STATUSBAR, true)
        or M.tex.white
end

function M:Sound(name)
    if not name or name == "None" then return nil end
    return LSM:Fetch(MT.SOUND, name, true)
end

function M:List(mediaType)
    return LSM:List(mediaType)
end
