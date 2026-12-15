-------------------------------------------------------------------------------
-- GravityUI - Localization
--
-- English is the source language: every text is written in English in the
-- code. Translations are looked up centrally where the widgets / the options
-- window set their texts, so pages and modules need no change:
--
--   GUI:Tr("Width")         -> translation of the active language or "Width"
--   GUI.L["Width"]          -> same (a missing key returns the key itself)
--   GUI:RegisterLocale("deDE", function() return { ["Width"] = "Breite" } end)
--
-- Where translation happens:
--   * every font string made by W:Text / W:AccentText (Widgets/Base.lua)
--     translates what SetText gets -> labels, section titles, buttons,
--     dropdown entries, notes, tabs, sidebar, Edit Mode panel ...
--     (fs.guiNoTr = true or dropdown items with raw = true / media names
--     are shown as they are)
--   * W:SetTooltip, W:Confirm and a few GameTooltip lines call GUI:Tr
--   * the options search matches the shown AND the English texts
-- Only whole texts are translated: dynamic texts built with numbers or names
-- stay English unless the code formats a translated pattern, e.g.
--   GUI:Tr("%d hidden"):format(n)
--
-- Adding a language: Locales\xxXX.lua with GUI:RegisterLocale("xxXX", ...)
-- (keys = the English texts exactly as in the code) and a line in
-- Locales\Locales.xml. The function form only builds the table when that
-- language is shown.
--
-- Active language: GUI.db.global.language ("auto" / nil = game language,
-- otherwise a locale code like "enUS" / "deDE"). Locale files load before the
-- SavedVariables, so they only collect their tables; the active table is
-- picked lazily on first use and fixed once the database exists (texts are
-- set while frames are built, so a language change needs a reload).
-- Missing translations fall back along FALLBACK (e.g. zhTW -> zhCN), then to
-- English (the key itself).
-------------------------------------------------------------------------------
local _, GUI = ...

local Locale = {
    tables = {},        -- [code] = { [english] = translation } (loaded)
    loaders = {},       -- [code] = { fn, ... } not run yet (see RegisterLocale)
    known = {},         -- [code] = true for every registered language
    -- languages offered in the language dropdown (names are never translated)
    NAMES = {
        enUS = "English", deDE = "Deutsch", frFR = "Français", esES = "Español", esMX = "Español (MX)",
        itIT = "Italiano", ptBR = "Português", ruRU = "Русский", koKR = "한국어",
        zhCN = "简体中文", zhTW = "繁體中文",
    },
    -- English names shown after the own name ("Deutsch - German")
    NAMES_EN = {
        deDE = "German", frFR = "French", esES = "Spanish", esMX = "Spanish (Mexico)",
        itIT = "Italian", ptBR = "Portuguese", ruRU = "Russian", koKR = "Korean",
        zhCN = "Chinese (Simplified)", zhTW = "Chinese (Traditional)",
    },
    ORDER = { "enUS", "deDE", "frFR", "esES", "esMX", "itIT", "ptBR", "ruRU", "koKR", "zhCN", "zhTW" },
    -- extra languages tried before English when a key is missing
    FALLBACK = { zhTW = { "zhCN" }, esMX = { "esES" }, enGB = {} },
}
GUI.Locale = Locale

local active          -- merged table of the active language (nil = English)
local outputs         -- set of translated texts (never translated twice)
local activeLang      -- language the merged table was built for
local dirty = true    -- tables changed since the last build
local resolved = false

local function Code(lang)
    if lang == "enGB" then return "enUS" end
    return lang
end

-- language setting: database, or the raw SavedVariables before InitDB
local function Setting()
    local g = GUI.db and GUI.db.global
    if g then return g.language end
    local sv = rawget(_G, "GravityUIDB")
    if type(sv) == "table" and type(sv.global) == "table" then return sv.global.language end
    return nil
end

function Locale:GameLanguage()
    local fn = rawget(_G, "GetLocale")
    local l = type(fn) == "function" and fn() or nil
    return Code(type(l) == "string" and l or "enUS")
end

-- the language the texts are shown in
function Locale:GetLanguage()
    local lang = Setting()
    if type(lang) ~= "string" or lang == "" or lang == "auto" then return self:GameLanguage() end
    return Code(lang)
end

-- table of a language with its pending loaders run (nil: none registered)
local function Load(code)
    local list = Locale.loaders[code]
    if list then
        Locale.loaders[code] = nil
        local t = Locale.tables[code] or {}
        Locale.tables[code] = t
        for _, fn in ipairs(list) do
            local ok, res = pcall(fn)
            if ok and type(res) == "table" then
                for k, v in pairs(res) do
                    if type(k) == "string" and type(v) == "string" and v ~= "" then t[k] = v end
                end
            elseif not ok and geterrorhandler then
                geterrorhandler()(res)
            end
        end
    end
    return Locale.tables[code]
end

-- language fixed: the other languages are never needed in this session (a
-- change needs a reload), so their loaders and tables are dropped. Only the
-- merged table of the active language (with its FALLBACK texts) stays, also
-- as tables[lang] so a later Resolve for the same language rebuilds the same
-- texts. Locale.known keeps every registered code (language dropdown).
local function Release(lang)
    for code in pairs(Locale.loaders) do Locale.loaders[code] = nil end
    for code in pairs(Locale.tables) do Locale.tables[code] = nil end
    if active then Locale.tables[lang] = active end
end

local function Build(lang)
    activeLang, dirty = lang, false
    local merged
    if lang ~= "enUS" then
        local chain = { lang }
        for _, f in ipairs(Locale.FALLBACK[lang] or {}) do chain[#chain + 1] = f end
        -- lowest priority first, the language itself last (wins)
        for i = #chain, 1, -1 do
            local t = Load(chain[i])
            if t then
                merged = merged or {}
                for k, v in pairs(t) do merged[k] = v end
            end
        end
    end
    active = merged
    outputs = nil
    if merged then
        outputs = {}
        for _, v in pairs(merged) do outputs[v] = true end
    end
end

local function Resolve()
    local lang = Locale:GetLanguage()
    -- before the database exists the choice may still change (SavedVariables)
    resolved = GUI.db ~= nil
    if lang ~= activeLang or dirty then Build(lang) end
    -- also when the table was already built before the database existed
    -- (GUI:Tr before InitDB): otherwise every loader stayed in memory
    if resolved then Release(lang) end
end

-- Locale files: GUI:RegisterLocale("deDE", { [english] = translation })
-- or GUI:RegisterLocale("deDE", function() return { ... } end): a function
-- only runs when that language is shown (the texts of other languages are
-- never built). Several calls for the same code are merged; later calls win.
function GUI:RegisterLocale(code, tbl)
    if type(code) ~= "string" then return end
    if type(tbl) == "table" then
        local t = tbl
        tbl = function() return t end
    end
    if type(tbl) ~= "function" then return end
    local list = Locale.loaders[code]
    if not list then
        list = {}
        Locale.loaders[code] = list
    end
    list[#list + 1] = tbl
    Locale.known[code] = true
    dirty, resolved = true, false
end

-- Translation of a text, or the text itself. Non-strings, secret values and
-- unknown texts pass through unchanged.
function GUI:Tr(text)
    if issecretvalue and issecretvalue(text) then return text end
    if type(text) ~= "string" then return text end
    if not resolved then Resolve() end
    if not active then return text end
    if outputs[text] then return text end     -- already translated
    return active[text] or text
end

-- true while a translation table is active (English: false)
function Locale:IsActive()
    if not resolved then Resolve() end
    return active ~= nil
end

-- called once the database exists (Boot, right after InitDB): fixes the
-- language and frees the other languages even before the first text is
-- translated
function Locale:Fix()
    if not resolved then Resolve() end
end

-- re-pick the active table (after the language setting changed; frames that
-- are already built keep their texts until a reload)
function Locale:Refresh()
    dirty, resolved = true, false
end

-- registered languages for the language dropdown
function Locale:Available()
    local out = {}
    for _, code in ipairs(self.ORDER) do
        if code == "enUS" or self.known[code] then out[#out + 1] = code end
    end
    return out
end

-- GUI.L["text"]: translation or the key itself
GUI.L = setmetatable({}, {
    __index = function(_, k) return GUI:Tr(k) end,
    __newindex = function() end,
})

-------------------------------------------------------------------------------
-- Text helpers for translated texts
-------------------------------------------------------------------------------
-- string.upper / string.lower only touch ASCII: also map the Latin-1 letters
-- (UTF-8 \195\128-\195\190: ä/Ä, é/É ...) so German / French headings and
-- searches work. Other scripts stay as they are.
function GUI:Upper(text)
    if type(text) ~= "string" then return text end
    text = text:upper()
    text = text:gsub("\195([\160-\190])", function(c)
        local b = c:byte()
        if b == 183 then return nil end     -- ÷
        return "\195" .. string.char(b - 32)
    end)
    -- Cyrillic: а-п (\208\176-\191) -> А-П, р-я (\209\128-\143) -> Р-Я, ё -> Ё
    text = text:gsub("\208([\176-\191])", function(c) return "\208" .. string.char(c:byte() - 32) end)
    text = text:gsub("\209([\128-\143])", function(c) return "\208" .. string.char(c:byte() + 32) end)
    text = text:gsub("\209\145", "\208\129")
    return text
end

function GUI:Lower(text)
    if type(text) ~= "string" then return text end
    text = text:lower()
    text = text:gsub("\195([\128-\158])", function(c)
        local b = c:byte()
        if b == 151 then return nil end     -- ×
        return "\195" .. string.char(b + 32)
    end)
    -- Cyrillic: А-П (\208\144-\159) -> а-п, Р-Я (\208\160-\175) -> р-я, Ё -> ё
    text = text:gsub("\208([\144-\175])", function(c)
        local b = c:byte()
        if b < 160 then return "\208" .. string.char(b + 32) end
        return "\209" .. string.char(b - 32)
    end)
    text = text:gsub("\208\129", "\209\145")
    return text
end
