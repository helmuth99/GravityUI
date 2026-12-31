-------------------------------------------------------------------------------
-- GravityUI - Media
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
    stripeMedium = P .. "Textures\\StripeMedium",   -- nameplate overlays: wider diagonal bands
    stripeWide   = P .. "Textures\\StripeWide",
    logo     = P .. "Logo\\mark",
    logoS    = P .. "Logo\\mark_small",
    wordmark = P .. "Logo\\wordmark",
    icon     = P .. "Logo\\icon",
    discord  = P .. "Icons\\discord",
    web      = P .. "Icons\\web",       -- white globe glyph (homepage link), tinted in code
    star     = P .. "Icons\\star",      -- white star glyph (main character), tinted in code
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
LSM:Register(MT.FONT, "Gravity Vixar",      P .. "Fonts\\Gravity-Vixar.TTF", L)

-- Statusbars
LSM:Register(MT.STATUSBAR, "Gravity Flat",    P .. "Textures\\Statusbar_Flat")
LSM:Register(MT.STATUSBAR, "Gravity Smooth",  P .. "Textures\\Statusbar_Smooth")
LSM:Register(MT.STATUSBAR, "Gravity Gloss",   P .. "Textures\\Statusbar_Gloss")
LSM:Register(MT.STATUSBAR, "Gravity Minimal", P .. "Textures\\Statusbar_Minimal")

-- Textures of GravityUI v1 under their v1 names (statusbar + background +
-- border like v1), so profiles of v1, v2 and other addons that picked them
-- keep working when v1 is disabled. LSM ignores a name that is already
-- registered (v1 loaded at the same time = same files, same look).
local V1_TEXTURES = {
    { "Gravity", "Gravity" }, { "Gravity 6px", "Gravity6px" }, { "Gravity Normal", "Gravity_Normal" },
    { "Gravity Reverse", "Gravity_reverse" }, { "Gravity v2", "Gravity_v2" }, { "Gravity v2 Reverse", "Gravity_v2reverse" },
    { "Gravity v3", "Gravity_v3" }, { "Gravity v3 Inverse", "Gravity_v3inverse" }, { "Gravity v4", "Gravity_v4" },
    { "Gravity v4 Inverse", "Gravity_v4inverse" }, { "Gravity v5", "Gravity_v5" }, { "Gravity v5 Inverse", "Gravity_v5_inverse" },
    { "Gravity v6", "Gravity_v6" }, { "Gravity v6 Inverse", "Gravity_v6inverse" }, { "Square", "Square" },
}
for _, t in ipairs(V1_TEXTURES) do
    local path = P .. "Textures\\" .. t[2]
    LSM:Register(MT.STATUSBAR, t[1], path)
    LSM:Register(MT.BACKGROUND, t[1], path)
    LSM:Register(MT.BORDER, t[1], path)
end
LSM:Register(MT.STATUSBAR, "GUI Stripes", P .. "Textures\\absorb_stripe")

-- Backgrounds / borders
LSM:Register(MT.BACKGROUND, "Gravity Solid", M.tex.white)
LSM:Register(MT.BORDER,     "Gravity Pixel", M.tex.white)

-- Fonts for scripts our own fonts lack. Korean / Chinese: none of the
-- Gravity fonts (nor most shared fonts) has those glyphs, so every font falls
-- back to Blizzard's font of that language - when the game runs in it
-- (player names, chat) or the GravityUI language is set to it. Russian: every
-- Gravity font has Cyrillic except Gravity-Gotham and Gravity-Vixar.
local NO_CYRILLIC = { ["Gravity Gotham"] = true, ["Gravity Vixar"] = true }
local CJK_FONT = {
    koKR = "Fonts\\2002.TTF",
    zhCN = "Fonts\\ARKai_T.ttf",
    zhTW = "Fonts\\bLEI00D.ttf",
}
M.CJK_FONT = CJK_FONT  -- e.g. the language dropdown shows those names in them
local function LocaleFont()
    local L = GUI.Locale
    local game = L and L.GameLanguage and L:GameLanguage() or (GetLocale and GetLocale())
    if CJK_FONT[game] then return STANDARD_TEXT_FONT or CJK_FONT[game] end
    local lang = L and L.GetLanguage and L:GetLanguage()
    return CJK_FONT[lang]
end

function M:Font(name)
    local cjk = LocaleFont()
    if cjk then return cjk end
    name = name or M.DEFAULT_FONT
    if NO_CYRILLIC[name] then
        local L = GUI.Locale
        local lang = L and L.GetLanguage and L:GetLanguage()
        local game = L and L.GameLanguage and L:GameLanguage()
        if lang == "ruRU" or game == "ruRU" then name = M.DEFAULT_FONT end
    end
    return LSM:Fetch(MT.FONT, name, true)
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
