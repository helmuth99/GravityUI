-------------------------------------------------------------------------------
-- GravityUI - Theme
-- Single source of truth for every design-related color, font and texture.
-- Every module reads from here, so changing the accent color updates the
-- whole UI live.
--
--   local T = GUI.Theme
--   T:Accent()                 -> r, g, b
--   T:Color("bg")              -> r, g, b, a
--   T:Font(size, outline)      -> path, size, flags
--   T:ApplyFont(fontString, size, outline)
--   T:Bind(object, function(object, T) ... end)   -- re-run on THEME_CHANGED
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local T = {}
GUI.Theme = T

GUI:RegisterDefaults("theme", {
    accent          = { 0.000, 0.643, 1.000 },   -- #00A4FF "Blue"
    useClassAccent  = false,
    bg              = { 0.055, 0.059, 0.071, 0.94 },  -- window background
    panel           = { 0.090, 0.094, 0.110, 1.00 },  -- cards / sections
    panelLight      = { 0.130, 0.137, 0.157, 1.00 },  -- controls, hover
    border          = { 0.000, 0.000, 0.000, 1.00 },
    text            = { 0.930, 0.935, 0.950 },
    textDim         = { 0.580, 0.600, 0.640 },
    font            = "Gravity",
    fontSize        = 12,
    fontOutline     = "",                 -- "", "OUTLINE", "THICKOUTLINE"
    fontShadow      = true,
    statusbar       = "Gravity Smooth",
    shadows         = true,               -- soft drop shadow behind frames
})

local function DB()
    return GUI.db and GUI.db.profile.theme or GUI.defaults.profile.theme
end

-------------------------------------------------------------------------------
-- Fresh login: font files may still be loading while the frames are built.
-- A text set in that moment stays blank until it changes (static texts like
-- button labels or a durability value never come back; /reload is fine as
-- the fonts are loaded then). Every text that gets a font until the world is
-- shown is noted and set once more a moment after the first login.
-------------------------------------------------------------------------------
T.loginTexts = setmetatable({}, { __mode = "k" })

local function AnySecret(...)
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return true end
    end
    return false
end

local function RefreshText(fs)
    if not fs.GetFont then return end
    -- SetFont can bring back the font object's own text color (e.g.
    -- Blizzard's yellow aura durations): colors and shadow are kept. A text
    -- whose font or colors are secret (e.g. colored from secret data) keeps
    -- its font untouched - those values can't be compared or restored.
    local p, s, f = fs:GetFont()
    local r, g, b, a = fs:GetTextColor()
    local sr, sg, sb, sa = fs:GetShadowColor()
    local sx, sy = fs:GetShadowOffset()
    if p and not AnySecret(p, s, f, r, g, b, a, sr, sg, sb, sa, sx, sy) then
        fs:SetFont(p, s, f or "")
        T.restoringText = true      -- color hooks (e.g. aura durations) ignore this
        if r then
            local r2, g2, b2, a2 = fs:GetTextColor()
            if AnySecret(r2, g2, b2, a2) or r2 ~= r or g2 ~= g or b2 ~= b or a2 ~= a then fs:SetTextColor(r, g, b, a) end
        end
        if sr then fs:SetShadowColor(sr, sg, sb, sa) end
        if sx then fs:SetShadowOffset(sx, sy) end
        T.restoringText = false
    end
    local t = fs:GetText()
    if t and not issecretvalue(t) and t ~= "" then
        fs:SetText("")
        fs:SetText(t)
    end
end

local function RefreshLoginTexts()
    for fs in pairs(T.loginTexts or {}) do
        -- one odd text must not stop the others (and the guard is reset)
        local ok = pcall(RefreshText, fs)
        if not ok then T.restoringText = false end
    end
end

local LOGIN = { done = false }
GUI:RegisterEvent("PLAYER_ENTERING_WORLD", LOGIN, function(_, _, isInitialLogin)
    if LOGIN.done then return end
    LOGIN.done = true
    if not isInitialLogin then
        T.loginTexts = nil       -- /reload: fonts are loaded already
        return
    end
    C_Timer.After(1.5, RefreshLoginTexts)
    C_Timer.After(5, function()
        RefreshLoginTexts()
        T.loginTexts = nil       -- done: nothing is noted any more
    end)
end)

function T:Get()
    return DB()
end

function T:Accent()
    local db = DB()
    if db.useClassAccent then
        local _, class = UnitClass("player")
        return U.ClassColor(class)
    end
    local c = db.accent
    return c[1], c[2], c[3]
end

function T:AccentHex()
    return U.ToHex(self:Accent())
end

-- Text wrapped in the accent color
function T:AccentText(text)
    return ("|cff%s%s|r"):format(self:AccentHex(), text)
end

function T:Color(key)
    local c = DB()[key]
    if type(c) ~= "table" then return 1, 1, 1, 1 end
    return c[1], c[2], c[3], c[4] or 1
end

-- fontName: optional per-text override ("" / nil = global theme font)
-- outline:  nil = global outline, "" = none, "OUTLINE", "THICKOUTLINE"
function T:Font(size, outline, fontName)
    local db = DB()
    local flags = outline
    if flags == nil then flags = db.fontOutline end
    local face = (fontName and fontName ~= "") and fontName or db.font
    return GUI.Media:Font(face), size or db.fontSize, flags or ""
end

function T:ApplyFont(fs, size, outline, colorKey, fontName)
    local path, sz, flags = self:Font(size, outline, fontName)
    fs:SetFont(path, sz, flags)
    if not fs:GetFont() then
        fs:SetFont(STANDARD_TEXT_FONT, sz, flags)
    end
    if T.loginTexts then T.loginTexts[fs] = true end
    if DB().fontShadow then
        fs:SetShadowColor(0, 0, 0, 0.85)
        fs:SetShadowOffset(1, -1)
    else
        fs:SetShadowOffset(0, 0)
    end
    if colorKey then
        fs:SetTextColor(self:Color(colorKey))
    end
end

-- Per-text font override helpers. A text config may carry
--   font    = "" (global) | LSM font name
--   outline = "global" | "" | "OUTLINE" | "THICKOUTLINE"
-- `fallbackOutline` is used when the text follows the global setting but the
-- element has its own default (e.g. aura counts are always outlined).
function T:OutlineFlag(value, fallbackOutline)
    if value == nil or value == "global" then return fallbackOutline end
    return value
end

function T:ApplyTextFont(fs, cfg, size, fallbackOutline, colorKey)
    cfg = cfg or {}
    self:ApplyFont(fs, size or cfg.size, self:OutlineFlag(cfg.outline, fallbackOutline), colorKey, cfg.font)
end

-- Dropdown items for options pages
function T:FontOverrideItems()
    local out = { { value = "", text = "Global font" } }
    for _, it in ipairs(GUI.Widgets:MediaItems("font")) do out[#out + 1] = it end
    return out
end

T.OUTLINE_OVERRIDE_ITEMS = {
    { value = "global",       text = "Global outline" },
    { value = "",             text = "None" },
    { value = "OUTLINE",      text = "Outline" },
    { value = "THICKOUTLINE", text = "Thick outline" },
}

function T:Statusbar()
    return GUI.Media:Statusbar(DB().statusbar)
end

-------------------------------------------------------------------------------
-- Live binding: objects re-styled whenever the theme changes
-------------------------------------------------------------------------------
local bound = setmetatable({}, { __mode = "k" })   -- obj -> { [tag] = fn }

-- tag lets one object carry several independent bindings (e.g. "style", "accent")
function T:Bind(obj, fn, tag)
    local list = bound[obj]
    if not list then
        list = {}
        bound[obj] = list
    end
    list[tag or "default"] = fn
    fn(obj, self)
end

function T:Unbind(obj, tag)
    if tag then
        if bound[obj] then bound[obj][tag] = nil end
    else
        bound[obj] = nil
    end
end

-- Call after changing any theme value
function T:Changed()
    for obj, list in pairs(bound) do
        for _, fn in pairs(list) do
            local ok, err = pcall(fn, obj, self)
            if not ok then geterrorhandler()(err) end
        end
    end
    GUI:Fire("THEME_CHANGED")
end

-- Coalesced variant for continuous input (slider drags, color picker
-- preview): every binding runs at most once per frame
local changePending = false
function T:QueueChanged()
    if changePending then return end
    changePending = true
    C_Timer.After(0, function()
        changePending = false
        T:Changed()
    end)
end

GUI:On("PROFILE_CHANGED", T, function() T:Changed() end)

-- Class accent follows the player class (only matters at login)
GUI:RegisterEvent("PLAYER_LOGIN", T, function()
    if DB().useClassAccent then T:Changed() end
end)
