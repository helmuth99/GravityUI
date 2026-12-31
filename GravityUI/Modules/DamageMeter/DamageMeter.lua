-------------------------------------------------------------------------------
-- GravityUI - Damage Meter (module core)
--
-- Data comes from Blizzard's C_DamageMeter API (no combat log parsing is
-- possible in Midnight). In combat most values are secret: names, GUIDs,
-- amounts and durations may only be handed to widget setters (SetText,
-- SetFormattedText, StatusBar values, SetTexture) or to C functions that
-- accept secrets (AbbreviateNumbers). Lua never compares, sorts, indexes,
-- concatenates or tests them - see the helpers below.
--
-- Files:
--   DamageMeter.lua  defaults, constants, helpers, combat state + timer,
--                    data access, refresh ticker, visibility, window list
--   Menu.lua         themed popup menus used by the window header
--   Window.lua       meter windows (header, rows, scrolling, drag, resize)
--   Views.lua        home screen, drill-down panel, hover breakdown
--   Extras.lua       standalone combat timer + spell history
--   Options.lua      options page + Edit Mode tabs
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local T = GUI.Theme

local issecretvalue = issecretvalue or function() return false end
local type, pairs, ipairs, pcall, tonumber, tostring = type, pairs, ipairs, pcall, tonumber, tostring
local floor, max, min = math.floor, math.max, math.min

-------------------------------------------------------------------------------
-- Meter types / sessions (fallback values match the 12.x enums)
-------------------------------------------------------------------------------
local E = Enum and Enum.DamageMeterType or {}
local ES = Enum and Enum.DamageMeterSessionType or {}
local MT = {
    DamageDone = E.DamageDone or 0, Dps = E.Dps or 1, HealingDone = E.HealingDone or 2, Hps = E.Hps or 3,
    Absorbs = E.Absorbs or 4, Interrupts = E.Interrupts or 5, Dispels = E.Dispels or 6,
    DamageTaken = E.DamageTaken or 7, AvoidableDamageTaken = E.AvoidableDamageTaken or 8,
    Deaths = E.Deaths or 9, EnemyDamageTaken = E.EnemyDamageTaken or 10,
}
local SESSION_OVERALL = ES.Overall or 0
local SESSION_CURRENT = ES.Current or 1

local MEDIA = GUI.mediaPath .. "DamageMeter\\"

-- group: menu group; count: value is a count; perSec: per-second is the main
-- value; noIcon: rows have no class / spec icon
local TYPE_INFO = {
    [MT.DamageDone]           = { key = "damage",     label = "Damage Done",            group = "damage",  icon = "m_damage" },
    [MT.Dps]                  = { key = "dps",        label = "DPS",                    group = "damage",  icon = "m_dps", perSec = true },
    [MT.DamageTaken]          = { key = "taken",      label = "Damage Taken",           group = "damage",  icon = "m_taken" },
    [MT.AvoidableDamageTaken] = { key = "avoidable",  label = "Avoidable Damage Taken", group = "damage",  icon = "m_avoidable" },
    [MT.EnemyDamageTaken]     = { key = "enemy",      label = "Enemy Damage Taken",     group = "damage",  icon = "m_enemytaken", noIcon = true },
    [MT.HealingDone]          = { key = "healing",    label = "Healing Done",           group = "healing", icon = "m_healing" },
    [MT.Hps]                  = { key = "hps",        label = "HPS",                    group = "healing", icon = "m_hps", perSec = true },
    [MT.Absorbs]              = { key = "absorbs",    label = "Absorbs",                group = "healing", icon = "m_absorbs" },
    [MT.Interrupts]           = { key = "interrupts", label = "Interrupts",             group = "actions", icon = "m_interrupts", count = true },
    [MT.Dispels]              = { key = "dispels",    label = "Dispels",                group = "actions", icon = "m_dispels", count = true },
    [MT.Deaths]               = { key = "deaths",     label = "Deaths",                 group = "actions", icon = "m_deaths" },
}
local TYPE_ORDER = {
    MT.DamageDone, MT.Dps, MT.DamageTaken, MT.AvoidableDamageTaken, MT.EnemyDamageTaken,
    MT.HealingDone, MT.Hps, MT.Absorbs, MT.Interrupts, MT.Dispels, MT.Deaths,
}
local GROUPS = {
    { key = "damage", label = "Damage" }, { key = "healing", label = "Healing" }, { key = "actions", label = "Actions" },
}
local HOME_DEFAULTS = { MT.DamageDone, MT.HealingDone, MT.Interrupts, MT.Deaths }

local MAX_WINDOWS = 5
local MIN_W, MIN_H = 150, 50

-------------------------------------------------------------------------------
-- Defaults
-------------------------------------------------------------------------------
local function Text(size, extra)
    local t = { size = size, font = "", outline = "global", color = { 1, 1, 1 }, x = 0, y = 0 }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

-- per window (DB windows[i]); merged in by DM:WinDB
local WIN_DEFAULTS = {
    width = 300, height = 200,
    meter = MT.DamageDone,        -- Enum.DamageMeterType value
    session = SESSION_CURRENT,    -- Enum.DamageMeterSessionType value
    locked = false,
    snap = true,                  -- snap to other meter windows while dragging / resizing
    hideTimer = false,
    hideInDungeon = false, hideInRaid = false, hideInDelve = false, hideInPvP = false, hideOutside = false,
    autoSwapMythic = false,       -- Current at key start, Overall at key end
    autoCurrent = false,          -- combat start returns a past segment view to Current
    syncSegments = false,         -- segment picks apply to every synced window
    mythicStartType = -1,         -- meter type at key start (-1 = off)
}

local DEFAULTS = {
    windows = {},                 -- array of window tables (see WIN_DEFAULTS)
    bookmarks = {},               -- home screen meter types (bookmarksSet = custom list)
    bookmarksSet = false,
    hideBlizzard = true,          -- turn Blizzard's own meter off (CVar damageMeterEnabled)
    refreshRate = 1,              -- seconds between updates in combat
    unsafeRefresh = false,        -- allow rates below 0.5 s
    numberFormat = "paren",       -- persec | total | paren | pipe
    precision = "smart",          -- smart | low | none
    forceEnglish = false,         -- K / M / B in Asian locales
    nameFormat = "short",         -- short | full | trim
    autoResetMythic = true,       -- clear all data when a Mythic+ key starts
    visibility = "always",        -- always | never | mouseover | combat | ooc | group | raid | party | solo | instance
    visData = "ignore",           -- ignore | only | hide (has data)
    visHideMounted = false,
    visHideResting = false,
    hideReset = false,
    pinSelf = false,              -- keep your own row visible when scrolled out of view
    playerMarker = false,         -- stripe on your own bar
    look = "gravity",             -- gravity | blizzard | classic
    font = "",                    -- "" = theme font
    outline = "global",           -- "global" = theme outline
    bg = { color = { 0, 0, 0 }, alpha = 0.75, texture = "none" },
    border = {
        size = 0, colorMode = "custom", color = { 0, 0, 0, 1 }, includeHeader = true,
        gradient = false, gradientColor = { 0.2, 0.2, 0.8 }, gradientEnd = "custom", gradientDir = "HORIZONTAL",
    },
    header = {
        height = 22, color = { 0.106, 0.106, 0.106 }, alpha = 1,
        lineSize = 0, lineColor = { 0, 0, 0, 1 },
        buttonSize = 24,          -- header button size (pixels, clamped to the header)
        buttonSpacing = 2,        -- gap between header buttons (pixels)
        mouseoverIcons = false,
        iconColorMode = "accent", -- accent | white | custom
        iconColor = { 1, 1, 1 }, iconAlpha = 1,
        title = Text(11, { accent = true }),
    },
    home = {
        values = true,            -- your current value next to each meter type
        iconColors = "category",  -- category | accent | white
        colors = {
            damage = { 1, 0.42, 0.2 }, dps = { 1, 0.6, 0.15 }, taken = { 0.66, 0.4, 0.95 },
            avoidable = { 1, 0.82, 0.2 }, enemy = { 0.62, 0.63, 0.68 },
            healing = { 0.3, 0.85, 0.4 }, hps = { 0.5, 0.9, 0.45 }, absorbs = { 0.55, 0.85, 1 },
            interrupts = { 0.3, 0.6, 1 }, dispels = { 0.2, 0.85, 0.8 }, deaths = { 0.86, 0.86, 0.9 },
        },
    },
    bars = {
        texture = "", height = 18, spacing = 2, alpha = 1,
        classColor = true, useAccent = true, color = { 0.35, 0.55, 0.8 },
        iconStyle = "spec",       -- spec | class | none
        iconZoom = 0.07, iconSeparator = false,
        track = { alpha = 0, color = { 0, 0, 0 }, classColor = false },
        border = { size = 0, color = { 0, 0, 0, 1 }, followFill = false, includeIcon = false, separators = false },
        iconBorder = { size = 0, color = { 0, 0, 0, 1 } },
    },
    text = {
        ranks = true,
        left = Text(11, { classColor = false }),
        right = Text(11, { mode = "custom" }),   -- custom | class | gradient
    },
    breakdown = { hover = true, spellTooltips = true, texture = "match", scale = 1, anchor = "row", moreSpells = true },
    clickAction = "window",      -- left click on a player: window (breakdown window) | drill (inside the meter)
    reportLines = 5,              -- report to chat: top N entries / last N death recap hits
    markEncounters = true,        -- boss kill / wipe marks on segments
    bdWindow = { width = 620, height = 400, fontSize = 12, details = true,
                 startPage = "overview",   -- overview | meter (the window's meter type) | last (last used tab)
                 playerList = "auto" },    -- auto (wide windows) | on | off
    deathClick = "window",        -- click on a death: window (death recap window) | meter (drill-down)
    recapMine = true,             -- own defensives / potions (own-cast log) in your own death recap
    recapWindow = { width = 600, height = 340, fontSize = 12 },
    timer = {
        enabled = false, size = 26, font = "", outline = "global", align = "CENTER", decimal = false,
        width = 70, height = 32, bgColor = { 0, 0, 0, 0 }, borderColor = { 0, 0, 0, 1 }, borderSize = 0,
        strata = "HIGH", accent = false, color = { 1, 1, 1 }, showOOC = false, desatOOC = false,
        anchor = "free",          -- free | topleft | topright | bottomleft | bottomright (attached to the windows)
    },
    toggleTimer = false,          -- the show / hide keybind also hides the combat timer
    toggleSpellHistory = false,   -- ... and the spell history
    spellHistory = {
        iconEnabled = false, growDirection = "LEFT", iconSize = 36, iconZoom = 0.08, iconCount = 5,
        iconSpacing = 1, iconOpacity = 1, iconAnimation = "slide", iconFadeTime = 0,
        iconHideInDungeon = false, iconHideInRaid = false, iconHideInDelve = false, iconHideInPvP = false, iconHideOutside = false,
        barEnabled = false, barWidth = 300, barHeight = 20, maxBars = 5, hideTopBar = false, barLocked = false,
        barTexture = "match", barColorMode = "custom", barColor = { 0.298, 0.565, 0.494 }, barOpacity = 1,
        textSize = 11, textAccent = false, textColor = { 1, 1, 1 },
        bgColor = { 0, 0, 0 }, bgAlpha = 0.25,
        barHideInDungeon = false, barHideInRaid = false, barHideInDelve = false, barHideInPvP = false, barHideOutside = false,
    },
}

local DM = GUI:NewModule("DamageMeter", {
    label    = "Damage Meter",
    desc     = "Damage, healing, interrupts, dispels and deaths from Blizzard's damage meter data.",
    order    = 36,
    key      = "damagemeter",
    defaults = DEFAULTS,
    liveToggle = true,
})

DM.MT = MT
DM.TYPE_INFO = TYPE_INFO
DM.TYPE_ORDER = TYPE_ORDER
DM.GROUPS = GROUPS
DM.HOME_DEFAULTS = HOME_DEFAULTS
DM.WIN_DEFAULTS = WIN_DEFAULTS
DM.SESSION_OVERALL = SESSION_OVERALL
DM.SESSION_CURRENT = SESSION_CURRENT
DM.MAX_WINDOWS = MAX_WINDOWS
DM.MIN_W, DM.MIN_H = MIN_W, MIN_H
DM.MEDIA = MEDIA

-- header buttons, left to right (header.buttonOrder: own order; nil = this one)
DM.HEADER_BUTTONS = { "action", "reset", "mode", "segment", "settings" }
function DM:ButtonOrder()
    local saved = self:DB().header.buttonOrder
    local out, seen = {}, {}
    local known = {}
    for _, k in ipairs(DM.HEADER_BUTTONS) do known[k] = true end
    if type(saved) == "table" then
        for _, k in ipairs(saved) do
            if known[k] and not seen[k] then out[#out + 1] = k; seen[k] = true end
        end
    end
    -- buttons missing in an old / broken list keep their default place
    for i, k in ipairs(DM.HEADER_BUTTONS) do
        if not seen[k] then table.insert(out, math.min(i, #out + 1), k); seen[k] = true end
    end
    return out
end
DM.windows = {}          -- [i] = window object (Window.lua); object i always uses mover DM_Win<i>
DM.gen = 1               -- style generation (bumped by every look setting)

function DM:Icon(name) return MEDIA .. name end
function DM:TypeLabel(t) local i = TYPE_INFO[t] return i and i.label or "Unknown" end
function DM:TypeIcon(t) local i = TYPE_INFO[t] return MEDIA .. (i and i.icon or "m_damage") end
function DM:MoverKey(i) return "DM_Win" .. i end

-------------------------------------------------------------------------------
-- Secret-safe helpers
-------------------------------------------------------------------------------
DM.issecretvalue = issecretvalue
local function IsSecret(v) return issecretvalue(v) end
local function Plain(v) if issecretvalue(v) then return nil end return v end
-- plain non-empty string or nil
local function PlainString(v)
    if issecretvalue(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end
-- value for StatusBar:SetValue / SetMinMaxValues (secret passes through)
local function BarValue(v)
    if issecretvalue(v) then return v end
    return tonumber(v) or 0
end
DM.IsSecret, DM.Plain, DM.PlainString, DM.BarValue = IsSecret, Plain, PlainString, BarValue

-- 12.2: C_DamageMeter amounts and C_DeathRecap health are secret in combat
-- and carry no Quantity tag, so StatusBar:SetMinMaxValues / SetValue refuse
-- them from addon code (no tagged share / percentage exists either). A bar
-- whose value or max is secret gets a fixed fill instead (full by default,
-- like the Deaths rows); the row text still shows the amount. Plain values
-- (out of combat) keep their proportional fill. Only called behind GUI.is122.
-- (71601: C_DamageMeter amounts carry Scalar now - their bars fill in combat,
-- see below; C_DeathRecap health still carries no capability: fixed fill)
function DM.SetBar122(bar, v, maxV, secretFill)
    if issecretvalue(v) or issecretvalue(maxV) then
        -- 71601: C_DamageMeter amounts (and the session's maxAmount) carry the
        -- Scalar capability: the bar fills in combat too. Death recap health
        -- (secretFill given) still carries none: fixed fill. Each source is
        -- tried once (GUI.Compat.Takes), a refusal keeps the fixed fill.
        local C = GUI.Compat
        local src = secretFill ~= nil and "C_DeathRecap" or "C_DamageMeter"
        if C.Takes and C.Takes(src, "Scalar", v) and C.Takes(src .. ".max", "Scalar", maxV)
            and C.SafeSet(bar, "SetMinMaxValues", 0, maxV) and C.SafeSet(bar, "SetValue", v) then
            return
        end
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(secretFill or 1)
        return
    end
    bar:SetMinMaxValues(0, maxV)
    bar:SetValue(v)
end

-- Enemy Damage Taken: one entry per attacker of an enemy. The attacker's
-- damage is the entry's totalAmount (combatSpellDetails.amount stays 0);
-- plain number or 0
function DM.EnemyEntryAmount(s)
    if type(s) ~= "table" then return 0 end
    local v = Plain(s.totalAmount)
    v = tonumber(v)
    if v and v > 0 then return v end
    local d = s.combatSpellDetails
    return tonumber(Plain(d and d.amount)) or 0
end

-- an enemy can be looked up (creature ID, or a GUID - a secret one works as
-- API argument too; never tested directly)
function DM.HasEnemyID(guid, cid)
    if cid ~= nil then return true end
    if issecretvalue(guid) then return true end
    return guid ~= nil
end

-- plain number or the fallback (widget geometry can turn secret once a region
-- in its anchor chain received a secret value - even out of combat)
function DM.Num(v, d)
    if issecretvalue(v) or type(v) ~= "number" then return d end
    return v
end
local Num = DM.Num

-------------------------------------------------------------------------------
-- Number / time formatting (AbbreviateNumbers is a C function: secret-safe)
-------------------------------------------------------------------------------
local ABBREV_ROWS = {
    smart = { { 1e9, "B", 1e7, 100 }, { 1e6, "M", 1e4, 100 }, { 1e3, "K", 100, 10 }, { 1, "", 1, 1 } },
    low   = { { 1e9, "B", 1e8, 10 }, { 1e6, "M", 1e5, 10 }, { 1e3, "K", 100, 10 }, { 1, "", 1, 1 } },
    none  = { { 1e9, "B", 1e9, 1 }, { 1e6, "M", 1e6, 1 }, { 1e3, "K", 1e3, 1 }, { 1, "", 1, 1 } },
}
local CJK = { zhCN = true, zhTW = true, koKR = true }
local abbrevOpts = {}

local function AbbrevOptions(db)
    local loc = GetLocale and GetLocale() or "enUS"
    if CJK[loc] and not db.forceEnglish then return false end   -- client default (localized units)
    local key = db.precision or "smart"
    local cached = abbrevOpts[key]
    if cached ~= nil then return cached end
    local rows = ABBREV_ROWS[key] or ABBREV_ROWS.smart
    local opts = false
    if CreateAbbreviateConfig then
        local data = {}
        for _, r in ipairs(rows) do
            data[#data + 1] = { breakpoint = r[1], abbreviation = r[2], significandDivisor = r[3],
                                fractionDivisor = r[4], abbreviationIsGlobal = false }
        end
        local ok, cfg = pcall(CreateAbbreviateConfig, data)
        if ok and cfg then opts = { config = cfg } end
    end
    abbrevOpts[key] = opts
    return opts
end

local function LuaAbbrev(v, key)
    local rows = ABBREV_ROWS[key] or ABBREV_ROWS.smart
    local a = math.abs(v)
    for _, r in ipairs(rows) do
        if a >= r[1] then
            local n = floor(v / r[3]) / r[4]
            local dec = (r[4] >= 100 and 2) or (r[4] >= 10 and 1) or 0
            return ("%." .. dec .. "f%s"):format(n, r[2])
        end
    end
    return tostring(floor(v + 0.5))
end

-- string (possibly secret) for any number (possibly secret)
function DM:Abbrev(v)
    local db = self.db or DEFAULTS
    if not issecretvalue(v) then
        v = tonumber(v)
        if not v then return "0" end
    end
    if AbbreviateNumbers then
        local opts = AbbrevOptions(db)
        if opts then
            local ok, s = pcall(AbbreviateNumbers, v, opts)
            if ok and (issecretvalue(s) or type(s) == "string") then return s end
        end
        local ok, s = pcall(AbbreviateNumbers, v)
        if ok and (issecretvalue(s) or type(s) == "string") then return s end
    end
    if issecretvalue(v) then return v end
    return LuaAbbrev(v, db.precision)
end

function DM:ClearFormatCache() wipe(abbrevOpts) end

-- value text of a row: fs:SetFormattedText(fmt, a, b)
local NO_INFO = {}           -- static fallback (was a new table per row per tick)
function DM:SetValueText(fs, total, perSec, meter)
    local info = TYPE_INFO[meter] or NO_INFO
    if info.count then
        fs:SetFormattedText("%s", self:Abbrev(total))
        return
    end
    local main, extra = total, perSec
    if info.perSec then main, extra = perSec, total end
    local f = (self.db and self.db.numberFormat) or "paren"
    if f == "persec" then
        fs:SetFormattedText("%s", self:Abbrev(perSec))
    elseif f == "total" then
        fs:SetFormattedText("%s", self:Abbrev(total))
    elseif f == "pipe" then
        fs:SetFormattedText("%s | %s", self:Abbrev(main), self:Abbrev(extra))
    else
        fs:SetFormattedText("%s (%s)", self:Abbrev(main), self:Abbrev(extra))
    end
end

function DM:FormatTime(sec)
    sec = tonumber(Plain(sec)) or 0
    if sec < 0 then sec = 0 end
    return ("%d:%02d"):format(floor(sec / 60), floor(sec % 60))
end

function DM:FormatTimeDecimal(sec)
    sec = tonumber(Plain(sec)) or 0
    if sec < 0 then sec = 0 end
    local tenths = floor(sec * 10) % 10
    return ("%d:%02d.%d"):format(floor(sec / 60), floor(sec % 60), tenths)
end

-- display name of a source (plain names only are shortened)
function DM:SourceName(src)
    local n = self:SourceNameBase(src)
    -- WoW Forever surnames (Forever > Surnames > Damage meter)
    local ctx = GUI.surnameCtx
    if ctx and not ctx.damagemeter then
        -- Surnames on, damage meter switched off: Blizzard's data already
        -- carries "Name Surname" for other players - cut it to the name
        -- (players only: NPC names keep their spaces)
        local cls = src.classFilename
        if type(n) == "string" and not issecretvalue(n) and type(cls) == "string" and not issecretvalue(cls)
            and cls ~= "" then
            local first = n:match("^(%S+)%s")
            if first then return first end
        end
        return n
    end
    if ctx then
        -- you: name + surname straight from the unit (as the unit frames do)
        local me = src.isLocalPlayer
        if not issecretvalue(me) and me == true then
            local has, sur = GUI.Compat.Surname("player", "damagemeter")
            if has and type(n) == "string" and not issecretvalue(n) and not issecretvalue(sur) then
                return n .. " " .. sur
            elseif has then
                local ok, text = pcall(string.format, "%s %s", n, sur)
                if ok then return text end
            end
            return n
        end
        -- group members: plain names only, after the name format
        if type(n) == "string" and not issecretvalue(n) and n ~= "" and not n:find(" ", 1, true) then
            local key = n
            local raw = src.name
            if type(raw) == "string" and not issecretvalue(raw) then
                key = (Ambiguate and Ambiguate(raw, "short")) or (raw:gsub("%-.*$", ""))
            end
            local sur = GUI.Compat.SurnameByName(key, "damagemeter")
            if sur then return n .. " " .. sur end
        end
    end
    return n
end

function DM:SourceNameBase(src)
    if src.isLocalPlayer == true then return UnitName("player") or "" end
    local n = src.name
    if issecretvalue(n) then return n end
    if type(n) ~= "string" then return "" end
    local f = self.db and self.db.nameFormat or "short"
    if f == "full" then return n end
    local short = (Ambiguate and Ambiguate(n, "short")) or n:gsub("%-.*$", "")
    if f == "trim" and #short > 12 then
        -- UTF-8 safe cut
        local out, count = {}, 0
        for ch in short:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
            count = count + 1
            if count > 11 then break end
            out[#out + 1] = ch
        end
        return table.concat(out) .. "."
    end
    return short
end

-------------------------------------------------------------------------------
-- Fonts / colors / textures
-------------------------------------------------------------------------------
-- cfg: { font = "" (module font), outline = "global" (module outline), size }
function DM:ApplyFont(fs, cfg, size)
    if not fs then return end
    cfg = cfg or {}
    local db = self.db or DEFAULTS
    local face = (cfg.font and cfg.font ~= "") and cfg.font or db.font
    local outline = T:OutlineFlag(cfg.outline, T:OutlineFlag(db.outline, nil))
    T:ApplyFont(fs, size or cfg.size or 11, outline, nil, face)
end

function DM:ClassColor(class)
    class = PlainString(class)
    if not class then return nil end
    local r, g, b = GUI.Colors:Class(class)
    if r then return r, g, b end
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return nil
end

-- bar texture: "" = theme statusbar; "match" = meter bar texture
function DM:Statusbar(name)
    if name == "match" then name = self.db and self.db.bars.texture end
    if name and name ~= "" then return GUI.Media:Statusbar(name) end
    return T:Statusbar()
end

function DM:ColorOf(c, alpha)
    c = c or { 1, 1, 1 }
    return c[1] or 1, c[2] or 1, c[3] or 1, alpha or c[4] or 1
end

-------------------------------------------------------------------------------
-- DB access
-------------------------------------------------------------------------------
function DM:DB() return self.db or DEFAULTS end

function DM:WinDB(i)
    local db = self.db
    if not db then return WIN_DEFAULTS end
    db.windows = db.windows or {}
    local w = db.windows[i]
    if type(w) ~= "table" then
        w = {}
        db.windows[i] = w
    end
    U.MergeDefaults(w, WIN_DEFAULTS)
    return w
end

function DM:NumWindows()
    local db = self.db
    if not db or type(db.windows) ~= "table" then return 1 end
    return min(MAX_WINDOWS, max(1, #db.windows))
end

function DM:Bookmarks()
    local db = self.db
    local list = (db and db.bookmarksSet and type(db.bookmarks) == "table") and db.bookmarks or HOME_DEFAULTS
    local out = {}
    for _, t in ipairs(list) do if TYPE_INFO[t] then out[#out + 1] = t end end
    return out
end

function DM:SetBookmarks(list)
    if not self.db then return end
    self.db.bookmarks = list
    self.db.bookmarksSet = true
    for _, w in pairs(self.windows) do if w.RefreshHome then w:RefreshHome() end end
    GUI:NotifySettingsChanged()
end

function DM:RefreshRate()
    local db = self:DB()
    local floorRate = db.unsafeRefresh and 0.2 or 0.5
    return max(floorRate, tonumber(db.refreshRate) or 1)
end

-------------------------------------------------------------------------------
-- Combat state + timer
-------------------------------------------------------------------------------
local S = {
    inCombat = false, inEncounter = false, needsFinal = false,
    endTime = 0,          -- GetTime() of the freeze (0 = live / nothing frozen)
    pin = 0,              -- last plain duration of the current fight
    startTime = 0,        -- GetTime() at combat start (fallback clock)
    gen = 0,              -- fight generation (stale timers do nothing)
    regenTime = 0,
}
DM.state = S

local function ApiDuration(sessionType)
    if not (C_DamageMeter and C_DamageMeter.GetSessionDurationSeconds) then return nil end
    local ok, d = pcall(C_DamageMeter.GetSessionDurationSeconds, sessionType)
    if ok and not issecretvalue(d) and type(d) == "number" then return d end
    return nil
end

function DM:IsLive() return S.inCombat or S.needsFinal end

local function UnitInCombat(unit)
    local v = UnitAffectingCombat(unit)
    return not issecretvalue(v) and v == true
end

-- anyone of the group (player included) still fighting
function DM:GroupInCombat(skipPlayer)
    if not skipPlayer and UnitInCombat("player") then return true end
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if n == 0 then return false end
    if IsInRaid() then
        for i = 1, n do
            local u = "raid" .. i
            if not UnitIsUnit(u, "player") and UnitInCombat(u) then return true end
        end
    else
        for i = 1, n - 1 do if UnitInCombat("party" .. i) then return true end end
    end
    return false
end

function DM:CurrentDuration()
    local d = ApiDuration(SESSION_CURRENT)
    if self:IsLive() then
        if d then
            S.pin = d
            return d
        end
        -- secret duration: own clock since combat start
        if S.startTime > 0 then return max(S.pin, GetTime() - S.startTime) end
        return S.pin
    end
    if S.pin > 0 then return S.pin end
    return d or 0
end

function DM:Freeze(ts)
    S.endTime = ts or GetTime()
    local d = ApiDuration(SESSION_CURRENT)
    if d and d >= S.pin then S.pin = d end
end

-------------------------------------------------------------------------------
-- Data access (every call wrapped; nil on failure)
-------------------------------------------------------------------------------
local function API(name) return C_DamageMeter and C_DamageMeter[name] end

function DM:Available()
    local fn = API("IsDamageMeterAvailable")
    if not fn then return C_DamageMeter ~= nil, nil end
    local ok, avail, reason = pcall(fn)
    if not ok then return true end
    return avail and true or false, reason
end

-- state: { meter, session, sessionID }
function DM:GetSession(state)
    if self.preview or state.preview then return self:PreviewSession(state.meter) end
    if state.sessionID then
        local fn = API("GetCombatSessionFromID")
        if not fn then return nil end
        local ok, s = pcall(fn, state.sessionID, state.meter)
        return ok and s or nil
    end
    local fn = API("GetCombatSessionFromType")
    if not fn then return nil end
    local ok, s = pcall(fn, state.session or SESSION_CURRENT, state.meter)
    return ok and s or nil
end

function DM:GetSource(state, guid, creatureID, meter)
    meter = meter or state.meter
    if state.sessionID then
        local fn = API("GetCombatSessionSourceFromID")
        if not fn then return nil end
        local ok, s = pcall(fn, state.sessionID, meter, guid, creatureID)
        return ok and s or nil
    end
    local fn = API("GetCombatSessionSourceFromType")
    if not fn then return nil end
    local ok, s = pcall(fn, state.session or SESSION_CURRENT, meter, guid, creatureID)
    return ok and s or nil
end

-- last 20 combat sessions, oldest first: { {id, name, duration} }
function DM:Segments()
    local out = {}
    local fn = API("GetAvailableCombatSessions")
    if not fn then return out end
    local ok, list = pcall(fn)
    if not ok or type(list) ~= "table" then return out end
    local first = max(1, #list - 19)
    for i = first, #list do
        local s = list[i]
        if type(s) == "table" then
            local id = Plain(s.sessionID)
            if id then
                out[#out + 1] = { id = id, name = PlainString(s.name) or "Combat", duration = Plain(s.durationSeconds) }
            end
        end
    end
    if self.encPending then self:ResolveEncounter(out) end
    return out
end

-------------------------------------------------------------------------------
-- Boss kill / wipe marks for segments. ENCOUNTER_START notes the newest
-- session ID, ENCOUNTER_END the result; once the fight is over the first new
-- session (the one named like the encounter, when names match) gets the
-- result. Session IDs only live for this login (Blizzard keeps none in
-- saved data either), so the marks are kept in memory until the data reset.
-------------------------------------------------------------------------------
DM.encounters = {}

local function NewestSessionID()
    local fn = API("GetAvailableCombatSessions")
    if not fn then return 0 end
    local ok, list = pcall(fn)
    if not ok or type(list) ~= "table" then return 0 end
    local top = 0
    for _, s in ipairs(list) do
        local id = type(s) == "table" and Plain(s.sessionID)
        if type(id) == "number" and id > top then top = id end
    end
    return top
end

function DM:NoteEncounterStart(name)
    if self.encPending and self.encPending.done then self:ResolveEncounter(self:Segments()) end
    self.encPending = { name = PlainString(name), after = NewestSessionID(), at = GetTime() }
end

function DM:NoteEncounterEnd(name, success)
    local p = self.encPending
    if not p then return end
    if issecretvalue(success) then self.encPending = nil return end
    p.done, p.success = true, success == 1
    p.name = p.name or PlainString(name)
end

-- out: Segments() list; assigns the pending result once its session exists
function DM:ResolveEncounter(out)
    local p = self.encPending
    if not (p and p.done) or S.inCombat then return end
    local pick
    for _, s in ipairs(out) do
        if s.id >= p.after and p.name and s.name == p.name then pick = s.id break end
    end
    if not pick then
        for _, s in ipairs(out) do
            if s.id > p.after and (not pick or s.id < pick) then pick = s.id end
        end
    end
    if pick then
        self.encounters[pick] = { name = p.name, success = p.success }
        self.encPending = nil
    elseif GetTime() - (p.at or 0) > 1800 then
        self.encPending = nil
    end
end

-- mark of a segment: icon (menus / title) or text (chat); "" when unknown
local MARK_KILL = "|TInterface\\RaidFrame\\ReadyCheck-Ready:0|t "
local MARK_WIPE = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:0|t "
function DM:EncounterMark(id, plain)
    if not id or not self:DB().markEncounters then return "" end
    local e = self.encounters[id]
    if not e then return "" end
    if plain then return e.success and GUI:Tr("(Kill)") or GUI:Tr("(Wipe)") end
    return e.success and MARK_KILL or MARK_WIPE
end

function DM:SegmentInfo(id)
    for _, s in ipairs(self:Segments()) do
        if s.id == id then return s end
    end
    return nil
end

-- plain duration of the segment a view state shows (nil = unknown); the
-- source tables of a session carry no duration of their own
function DM:StateDuration(state)
    if type(state) ~= "table" then return nil end
    if state.sessionID then
        local s = self:SegmentInfo(state.sessionID)
        return s and tonumber(Plain(s.duration)) or nil
    end
    if (state.session or SESSION_CURRENT) == SESSION_CURRENT then return self:CurrentDuration() end
    return ApiDuration(state.session)
end

function DM:ResetData()
    local fn = API("ResetAllCombatSessions")
    if fn then pcall(fn) end
    S.pin, S.endTime = 0, 0
    self:ClearSegments()
    self:RefreshAll()
end

-- all segments are gone: drop caches and every window's pinned segment
function DM:ClearSegments()
    S.pin, S.endTime = 0, 0
    if self.ClearCaches then self:ClearCaches() end
    -- kept death recaps belong to the segments (not cleared per fight)
    if self.ClearRecapCache then self:ClearRecapCache() end
    wipe(self.encounters)
    self.encPending = nil
    if self.ClearMyCasts then self:ClearMyCasts() end
    for _, w in pairs(self.windows) do w.sessionID, w.segInfo = nil, nil end
end

-------------------------------------------------------------------------------
-- Group bridge: plain GUIDs for group members while names / GUIDs are secret.
-- Out of combat every source of the Overall session is mapped by class and by
-- class + spec icon; duplicates are marked ambiguous (false).
-------------------------------------------------------------------------------
DM.bridge = { spec = {}, class = {}, unitOf = {} }

local function Restricted()
    if C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive and Enum.AddOnRestrictionType then
        local ok, r = pcall(C_RestrictedActions.IsAddOnRestrictionActive, Enum.AddOnRestrictionType.Combat)
        if ok and not issecretvalue(r) and r then return true end
    end
    return false
end

local function Put(map, key, guid)
    local cur = map[key]
    if cur == nil then map[key] = guid
    elseif cur ~= guid then map[key] = false end
end

local snapUnits = {}         -- reused unit list of Snapshot
function DM:Snapshot()
    if InCombatLockdown() or Restricted() then return end
    local b = self.bridge
    wipe(b.spec); wipe(b.class); wipe(b.unitOf)
    local units = wipe(snapUnits)
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
    else
        units[1] = "player"
        for i = 1, GetNumSubgroupMembers and GetNumSubgroupMembers() or 0 do units[#units + 1] = "party" .. i end
    end
    for _, u in ipairs(units) do
        local g = Plain(UnitGUID(u))
        local _, class = UnitClass(u)
        class = PlainString(class)
        if g and class then
            Put(b.class, class, g)
            b.unitOf[g] = u
        end
    end
    local s = self:GetSession({ meter = MT.DamageDone, session = SESSION_OVERALL })
    local list = s and s.combatSources
    if type(list) == "table" then
        for _, src in ipairs(list) do
            local g, class, spec = Plain(src.sourceGUID), PlainString(src.classFilename), Plain(src.specIconID)
            if g and class and spec then Put(b.spec, class .. ":" .. tostring(spec), g) end
        end
    end
end

-- plain GUID of a source or nil (for drill-downs in combat)
function DM:ResolveGUID(src)
    if type(src) ~= "table" then return nil end
    local g = src.sourceGUID
    if not issecretvalue(g) and type(g) == "string" and g ~= "" then return g end
    if src.isLocalPlayer == true then return Plain(UnitGUID("player")) end
    local class = PlainString(src.classFilename)
    if not class then return nil end
    local spec = Plain(src.specIconID)
    if spec then
        local v = self.bridge.spec[class .. ":" .. tostring(spec)]
        if v then return v end
    end
    local v = self.bridge.class[class]
    if v then return v end
    return nil
end

-------------------------------------------------------------------------------
-- Feign Death: such "deaths" are not listed
-------------------------------------------------------------------------------
DM.feign = {}
local FEIGN_DEATH = 5384

function DM:IsFeigned(src)
    local g = Plain(src.sourceGUID)
    if not g or not self.feign[g] then return false end
    local u = self.bridge.unitOf[g]
    if u then
        local dead, feigned = UnitIsDeadOrGhost(u), UnitIsFeignDeath and UnitIsFeignDeath(u)
        if not issecretvalue(dead) and not issecretvalue(feigned) and dead and not feigned then
            self.feign[g] = nil      -- really died afterwards
            return false
        end
    end
    return true
end

-------------------------------------------------------------------------------
-- Preview ("test bars"): fake sessions, rolled again whenever turned on
-------------------------------------------------------------------------------
local ROSTER = {
    { "Thrall", "SHAMAN", 262 }, { "Jaina", "MAGE", 63 }, { "Anduin", "PRIEST", 256 }, { "Valeera", "ROGUE", 259 },
    { "Garrosh", "WARRIOR", 71 }, { "Tyrande", "DRUID", 102 }, { "Illidan", "DEMONHUNTER", 577 }, { "Rexxar", "HUNTER", 253 },
    { "Uther", "PALADIN", 65 }, { "Darion", "DEATHKNIGHT", 250 }, { "Chen", "MONK", 268 }, { "Wrathion", "EVOKER", 1467 },
    { "Wilfred", "WARLOCK", 265 },
}
-- WoW Forever: preview with the nine classic classes only
if GUI.isForever then
    local CLASSIC = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true,
                      SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true }
    for i = #ROSTER, 1, -1 do
        if not CLASSIC[ROSTER[i][2]] then table.remove(ROSTER, i) end
    end
end
local MOBS = { "Training Dummy", "Shadowguard Brute", "Voidbound Acolyte", "Nerubian Skirmisher", "Ember Hound" }
local SHARES = { 1, 0.91, 0.84, 0.77, 0.69, 0.6, 0.45, 0.3 }

local function SpecIcon(specID)
    if not (specID and GetSpecializationInfoByID) then return 0 end
    local ok, _, _, _, icon = pcall(GetSpecializationInfoByID, specID)
    return (ok and icon) or 0
end

function DM:RollPreview()
    local rows = {}
    local _, myClass = UnitClass("player")
    local mySpec = 0
    if GetSpecialization and GetSpecializationInfo then
        local idx = GetSpecialization()
        if idx then
            local ok, _, _, _, icon = pcall(GetSpecializationInfo, idx)
            if ok and icon then mySpec = icon end
        end
    end
    rows[1] = { name = UnitName("player") or "You", classFilename = myClass or "WARRIOR", specIconID = mySpec, isLocalPlayer = true }
    local pool = {}
    for i, r in ipairs(ROSTER) do pool[i] = r end
    for i = 2, #SHARES do
        local r = table.remove(pool, math.random(#pool))
        rows[i] = { name = r[1], classFilename = r[2], specIconID = SpecIcon(r[3]), isLocalPlayer = false }
    end
    for i, r in ipairs(rows) do
        r.share = SHARES[i] * (0.85 + math.random() * 0.3)
        r.deathRecapID = 0
        r.deathTimeSeconds = 0
    end
    table.sort(rows, function(a, b) return a.share > b.share end)
    self.previewRows = rows
    self.previewBase = { damage = 4.6e6, healing = 3.1e6, taken = 1.4e6 }
    for k, v in pairs(self.previewBase) do self.previewBase[k] = v * (0.75 + math.random() * 0.5) end
end

function DM:PreviewSession(meter)
    if not self.previewRows then self:RollPreview() end
    local info = TYPE_INFO[meter] or TYPE_INFO[MT.DamageDone]
    local base = self.previewBase
    local total = (info.group == "healing" and base.healing) or ((meter == MT.DamageTaken or meter == MT.AvoidableDamageTaken) and base.taken) or base.damage
    local out = { combatSources = {}, durationSeconds = 185 }
    local list = out.combatSources
    if meter == MT.Deaths then
        for i = 1, 3 do
            local r = self.previewRows[#self.previewRows - i + 1]
            list[i] = { name = r.name, classFilename = r.classFilename, specIconID = r.specIconID, isLocalPlayer = r.isLocalPlayer,
                        totalAmount = 1, amountPerSecond = 0, deathRecapID = i, deathTimeSeconds = 160 - i * 41 }
        end
        out.maxAmount = 1
        return out
    end
    if meter == MT.EnemyDamageTaken then
        for i, name in ipairs(MOBS) do
            local amt = floor(total * SHARES[i] * 0.6)
            list[i] = { name = name, classFilename = "", specIconID = 0, isLocalPlayer = false, sourceCreatureID = 1000 + i,
                        totalAmount = amt, amountPerSecond = floor(amt / 185), deathRecapID = 0, deathTimeSeconds = 0 }
        end
        out.maxAmount = list[1].totalAmount
        return out
    end
    for i, r in ipairs(self.previewRows) do
        local amt
        if info.count then amt = max(1, floor(10 * r.share + 0.5)) else amt = floor(total * r.share / 3) end
        list[i] = { name = r.name, classFilename = r.classFilename, specIconID = r.specIconID, isLocalPlayer = r.isLocalPlayer,
                    totalAmount = amt, amountPerSecond = info.count and 0 or floor(amt / 185), deathRecapID = 0, deathTimeSeconds = 0 }
    end
    out.maxAmount = list[1].totalAmount
    return out
end

function DM:SetPreview(on)
    on = on and true or false
    if on then self:RollPreview() end
    self.preview = on
    self:UpdateVisibility()
    self:RefreshAll()
    GUI:NotifySettingsChanged()
end

-------------------------------------------------------------------------------
-- Visibility
-------------------------------------------------------------------------------
local function InstanceKind()
    local inInst, kind = IsInInstance()
    if not inInst then return "none" end
    if kind == "scenario" then
        if C_DelvesUI and C_DelvesUI.HasActiveDelve then
            local ok, d = pcall(C_DelvesUI.HasActiveDelve)
            if ok and d then return "delve" end
        end
        return "scenario"
    end
    if kind == "arena" or kind == "pvp" then return "pvp" end
    return kind or "none"
end
DM.InstanceKind = InstanceKind

-- instance hide rules shared by windows and the spell history displays
function DM:HiddenByInstance(t, prefix)
    prefix = prefix or "hide"
    local k = InstanceKind()
    if k == "party" and t[prefix .. "InDungeon"] then return true end
    if k == "raid" and t[prefix .. "InRaid"] then return true end
    if k == "delve" and t[prefix .. "InDelve"] then return true end
    if k == "pvp" and t[prefix .. "InPvP"] then return true end
    if k == "none" and t[prefix .. "Outside"] then return true end
    return false
end

function DM:OptionsOpen()
    local O = GUI.Options
    return O and O.frame and O.frame:IsShown() and O.current and O.current.key == "damagemeter" or false
end

-- forced: edit mode / options page / preview; returns show, mouseoverOnly
function DM:ShouldShow(i, hasData)
    if GUI:IsUnlocked() or self:OptionsOpen() or self.preview then return true, false end
    if self.userHidden then return false, false end
    local db = self:DB()
    if self:HiddenByInstance(self:WinDB(i)) then return false, false end
    if db.visHideMounted and IsMounted() then return false, false end
    if db.visHideResting and IsResting() then return false, false end
    if db.visData == "only" and not hasData then return false, false end
    if db.visData == "hide" and hasData then return false, false end
    local m = db.visibility
    local combat = self:IsLive() or InCombatLockdown()
    if m == "never" then return false, false
    elseif m == "combat" then return combat, false
    elseif m == "ooc" then return not combat, false
    elseif m == "group" then return IsInGroup(), false
    elseif m == "raid" then return IsInRaid(), false
    elseif m == "party" then return IsInGroup() and not IsInRaid(), false
    elseif m == "solo" then return not IsInGroup(), false
    elseif m == "instance" then return InstanceKind() ~= "none", false
    elseif m == "mouseover" then return true, true
    end
    return true, false
end

function DM:UpdateVisibility()
    for _, w in pairs(self.windows) do
        if w.active then w:UpdateVisibility() end
    end
    local tdb = self:DB().timer
    if tdb.enabled and tdb.anchor ~= "free" and self.RefreshTimerFrame then
        self:RefreshTimerFrame()
    elseif self.RefreshTimerVisibility then
        self:RefreshTimerVisibility()
    end
    if self.RefreshSpellHistoryVisibility then self:RefreshSpellHistoryVisibility() end
end

-- show / hide keybind (never saved)
function DM:ToggleHidden()
    self.userHidden = not self.userHidden
    self:UpdateVisibility()
end

function DM:AnyShown()
    for _, w in pairs(self.windows) do
        if w.active and w:IsDisplayed() then return true end
    end
    return false
end

-------------------------------------------------------------------------------
-- Refresh: ticker in combat, debounced events otherwise
-------------------------------------------------------------------------------
function DM:RefreshAll(fromTicker)
    if not self.enabled then return end
    for _, w in pairs(self.windows) do
        if w.active then w:Refresh(fromTicker) end
    end
    self:UpdateTimers()
    if self.RefreshBreakdownWindow then self:RefreshBreakdownWindow() end
    if self.RefreshRecapWindow then self:RefreshRecapWindow() end
end

function DM:UpdateTimers()
    for _, w in pairs(self.windows) do
        if w.active then w:UpdateTimer() end
    end
    if self.UpdateStandaloneTimer then self:UpdateStandaloneTimer() end
end

local refreshQueued = false
function DM:QueueRefresh(delay)
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(delay or 0.1, function()
        refreshQueued = false
        DM:RefreshAll()
    end)
end

function DM:StartTicker()
    if not self.enabled then return end
    if not self.ticker then
        self.ticker = C_Timer.NewTicker(self:RefreshRate(), function() DM:Tick() end)
    end
    if not self.timerTicker then
        self.timerTicker = C_Timer.NewTicker(0.5, function() DM:UpdateTimers() end)
    end
end

function DM:StopTicker()
    if self.ticker then self.ticker:Cancel(); self.ticker = nil end
    if self.timerTicker then self.timerTicker:Cancel(); self.timerTicker = nil end
end

-- refresh rate changed: restart a running ticker
function DM:RestartTicker()
    if self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
        self:StartTicker()
    end
end

function DM:Tick()
    if S.needsFinal and not S.inCombat then
        if not self:GroupInCombat() or (GetTime() - S.regenTime) > 5 then
            self:Freeze(S.regenTime > 0 and S.regenTime or nil)
            S.needsFinal = false
            self:RefreshAll()
            self:StopTicker()
            self:UpdateVisibility()
            return
        end
    end
    if not self:IsLive() then
        self:RefreshAll()
        self:StopTicker()
        return
    end
    self:RefreshAll(true)
end

-------------------------------------------------------------------------------
-- Combat / encounter / Mythic+ events
-------------------------------------------------------------------------------
local function NewFight()
    S.gen = S.gen + 1
    wipe(DM.feign)
    if DM.ClearCaches then DM:ClearCaches() end
    S.inCombat = true
    S.endTime, S.pin = 0, 0
    S.startTime = GetTime()
    S.needsFinal = false
end

function DM:AutoCurrent()
    for _, w in pairs(self.windows) do
        if w.active and w.sessionID and self:WinDB(w.index).autoCurrent then
            w:SetSegment(SESSION_CURRENT, nil, true)
        end
    end
end

function DM:OnCombatStart()
    if self.preview then
        self.preview = false
        GUI:NotifySettingsChanged()
    end
    if self.Menu then self.Menu:Close() end
    -- boss pull: ENCOUNTER_START and combat start come together - one new
    -- fight, and the redraw one frame later (not in the busy pull frame)
    if not (S.inEncounter and S.inCombat and GetTime() - (S.startTime or 0) < 2) then
        NewFight()
        self:AutoCurrent()
    end
    self:StartTicker()
    self:UpdateVisibility()
    self:QueueRefresh(0.05)
end

function DM:OnCombatEnd()
    S.regenTime = GetTime()
    S.inCombat = false
    if self:GroupInCombat(true) then
        S.needsFinal = true
        self:StartTicker()
    else
        if S.endTime == 0 then self:Freeze(S.regenTime) end
        S.needsFinal = false
        local gen = S.gen
        self:QueueRefresh(0.1)   -- not in the busy PLAYER_REGEN_ENABLED frame
        C_Timer.After(self:RefreshRate(), function()
            if gen == S.gen and not DM:IsLive() then DM:StopTicker() end
        end)
    end
    C_Timer.After(0.5, function()
        DM:RefreshAll()
        DM:Snapshot()
        DM:UpdateVisibility()
        if DM.encPending then DM:Segments() end   -- boss kill / wipe mark
    end)
end

function DM:OnEncounterStart()
    S.inEncounter = true
    if not (S.inCombat and GetTime() - (S.startTime or 0) < 2) then
        NewFight()
        self:AutoCurrent()
    end
    self:StartTicker()
    self:UpdateVisibility()
    self:QueueRefresh(0.05)
end

function DM:OnEncounterEnd(success)
    S.inEncounter = false
    local gen = S.gen
    C_Timer.After(0.5, function()
        if gen ~= S.gen or S.endTime > 0 then return end
        if success ~= 1 and DM:GroupInCombat() then
            S.needsFinal = true
            DM:StartTicker()
            return
        end
        DM:Freeze()
        S.inCombat, S.needsFinal = false, false
        DM:RefreshAll()
        C_Timer.After(0.5, function()
            if gen == S.gen and not DM:IsLive() then DM:StopTicker() end
        end)
    end)
end

function DM:OnEnteringWorld()
    if UnitInCombat("player") then
        S.inCombat = true
        if S.startTime == 0 then S.startTime = GetTime() end
        self:StartTicker()
    elseif self:GroupInCombat(true) then
        S.needsFinal = true
        S.regenTime = GetTime()
        self:StartTicker()
    else
        if self:IsLive() then self:Freeze() end
        S.inCombat, S.needsFinal = false, false
        self:StopTicker()
    end
    C_Timer.After(0.5, function()
        DM:UpdateVisibility()
        DM:RefreshAll()
        DM:Snapshot()
    end)
end

function DM:OnKeyStart()
    if self:DB().autoResetMythic then
        local fn = API("ResetAllCombatSessions")
        if fn then pcall(fn) end
        self:ClearSegments()
    end
    for _, w in pairs(self.windows) do
        if w.active then
            local wdb = self:WinDB(w.index)
            if wdb.autoSwapMythic and wdb.session == SESSION_OVERALL then
                w:SetSegment(SESSION_CURRENT, nil, true)
            end
            local t = tonumber(wdb.mythicStartType)
            if t and TYPE_INFO[t] then w:SetMeter(t, true) end
        end
    end
    self:RefreshAll()
end

function DM:OnKeyComplete()
    for _, w in pairs(self.windows) do
        if w.active then
            local wdb = self:WinDB(w.index)
            if wdb.autoSwapMythic and wdb.session == SESSION_CURRENT and not w.sessionID then
                w:SetSegment(SESSION_OVERALL, nil, true)
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Group unit events: own frames with RegisterUnitEvent (two units each)
-- instead of UNIT_FLAGS / UNIT_SPELLCAST_SUCCEEDED for every unit (every
-- nameplate): UNIT_FLAGS for the group tokens (pre-warm), the cast event
-- only for hunters (Feign Death). Rebuilt with the roster.
-------------------------------------------------------------------------------
local flagWatchers, castWatchers = {}, {}
local flagUnits, castUnits = {}, {}
local flagSig, castSig

-- pre-warm: a group member pulled before you (instances only)
local function OnUnitFlags(unit)
    if DM:IsLive() or DM.ticker or type(unit) ~= "string" then return end
    if InstanceKind() == "none" or not UnitInCombat(unit) then return end
    S.needsFinal = true
    S.gen = S.gen + 1
    S.regenTime = GetTime()
    DM:StartTicker()
end

local function OnUnitEvent(_, event, unit, _, spellID)
    if event == "UNIT_FLAGS" then
        OnUnitFlags(unit)
        return
    end
    if issecretvalue(spellID) or spellID ~= FEIGN_DEATH or issecretvalue(unit) then return end
    local g = Plain(UnitGUID(unit))
    if g then DM.feign[g] = GetTime() end
end

local function Bind(pool, units, event)
    local n = 0
    for i = 1, #units, 2 do
        n = n + 1
        local f = pool[n]
        if not f then
            f = CreateFrame("Frame")
            f:SetScript("OnEvent", OnUnitEvent)
            pool[n] = f
        end
        f:UnregisterAllEvents()
        if units[i + 1] then f:RegisterUnitEvent(event, units[i], units[i + 1]) else f:RegisterUnitEvent(event, units[i]) end
    end
    for i = n + 1, #pool do pool[i]:UnregisterAllEvents() end
end

local function MaybeHunter(unit)
    local _, class = UnitClass(unit)
    class = PlainString(class)
    return class == nil or class == "HUNTER"       -- unknown: keep listening
end

function DM:WatchGroupUnits()
    wipe(flagUnits)
    wipe(castUnits)
    if self:IsEnabled() then
        if MaybeHunter("player") then castUnits[1] = "player" end
        if IsInRaid() then
            for i = 1, GetNumGroupMembers() do
                local u = "raid" .. i
                flagUnits[#flagUnits + 1] = u
                if not UnitIsUnit(u, "player") and MaybeHunter(u) then castUnits[#castUnits + 1] = u end
            end
        else
            for i = 1, GetNumSubgroupMembers and GetNumSubgroupMembers() or 0 do
                local u = "party" .. i
                flagUnits[#flagUnits + 1] = u
                if MaybeHunter(u) then castUnits[#castUnits + 1] = u end
            end
        end
    end
    local fs = table.concat(flagUnits, ",")
    if fs ~= flagSig then
        flagSig = fs
        Bind(flagWatchers, flagUnits, "UNIT_FLAGS")
    end
    local cs = table.concat(castUnits, ",")
    if cs ~= castSig then
        castSig = cs
        Bind(castWatchers, castUnits, "UNIT_SPELLCAST_SUCCEEDED")
    end
end

function DM:UnwatchGroupUnits()
    flagSig, castSig = nil, nil
    for _, f in ipairs(flagWatchers) do f:UnregisterAllEvents() end
    for _, f in ipairs(castWatchers) do f:UnregisterAllEvents() end
end

-- roster storms: one snapshot + rebind 0.5 s after the first event
-- (Snapshot reads 40 units + the Overall session)
local rosterQueued = false
local function RosterFlush()
    rosterQueued = false
    if not DM:IsEnabled() then return end
    DM:WatchGroupUnits()
    if not InCombatLockdown() then DM:Snapshot() end
end

function DM:QueueRoster()
    if rosterQueued then return end
    rosterQueued = true
    C_Timer.After(0.5, RosterFlush)
end

function DM:RegisterEvents()
    self:RegisterEvent("PLAYER_REGEN_DISABLED", function() DM:OnCombatStart() end)
    self:RegisterEvent("PLAYER_REGEN_ENABLED", function() DM:OnCombatEnd() end)
    self:RegisterEvent("ENCOUNTER_START", function(_, _, _, name) DM:NoteEncounterStart(name); DM:OnEncounterStart() end)
    self:RegisterEvent("ENCOUNTER_END", function(_, _, _, name, _, _, success)
        DM:NoteEncounterEnd(name, success)
        DM:OnEncounterEnd(success)
    end)
    self:RegisterEvent("PLAYER_ENTERING_WORLD", function() DM:OnEnteringWorld(); DM:WatchGroupUnits() end)
    self:RegisterEvent("ZONE_CHANGED_NEW_AREA", function() DM:UpdateVisibility() end)
    self:RegisterEvent("PLAYER_MOUNT_DISPLAY_CHANGED", function() DM:UpdateVisibility() end)
    self:RegisterEvent("PLAYER_UPDATE_RESTING", function() DM:UpdateVisibility() end)
    self:RegisterEvent("GROUP_ROSTER_UPDATE", function()
        DM:UpdateVisibility()
        DM:QueueRoster()
    end)
    self:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED", function()
        if not InCombatLockdown() then DM:Snapshot() end
    end)
    self:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED", function()
        if not InCombatLockdown() then C_Timer.After(0.2, function() DM:Snapshot() end) end
    end)
    -- pre-warm (UNIT_FLAGS) and Feign Death casts: group unit frames above
    self:WatchGroupUnits()
    self:RegisterEvent("CHALLENGE_MODE_START", function() DM:OnKeyStart() end)
    self:RegisterEvent("CHALLENGE_MODE_COMPLETED", function() DM:OnKeyComplete() end)
    -- data events
    local function DataChanged()
        if DM.ClearTargetCache then DM:ClearTargetCache() end
        if InCombatLockdown() then
            if DM:IsLive() then DM:StartTicker() end
        else
            DM:QueueRefresh(0.1)
        end
    end
    self:RegisterEvent("DAMAGE_METER_COMBAT_SESSION_UPDATED", DataChanged)
    self:RegisterEvent("DAMAGE_METER_CURRENT_SESSION_UPDATED", DataChanged)
    self:RegisterEvent("DAMAGE_METER_RESET", function()
        DM:ClearSegments()
        DM:RefreshAll()
    end)
end

-------------------------------------------------------------------------------
-- Blizzard's own meter: CVar damageMeterEnabled (old value kept for restore)
-------------------------------------------------------------------------------
local BLIZZ_CVAR = "damageMeterEnabled"

function DM:ApplyBlizzardMeter(forceRestore)
    local CV = GUI.CVars
    if not (CV and CV:Exists(BLIZZ_CVAR)) then return end
    local char = GUI.db.char
    if self:IsEnabled() and self:DB().hideBlizzard and not forceRestore then
        local cur = CV:Get(BLIZZ_CVAR)
        if cur ~= "0" then
            if char.dmBlizzardCVar == nil then char.dmBlizzardCVar = cur end
            CV:Set(BLIZZ_CVAR, "0")
        end
    elseif char.dmBlizzardCVar ~= nil then
        CV:Set(BLIZZ_CVAR, char.dmBlizzardCVar)
        char.dmBlizzardCVar = nil
    end
end

-------------------------------------------------------------------------------
-- Windows
-------------------------------------------------------------------------------
function DM:Window(i)
    local w = self.windows[i]
    if not w then
        w = self:CreateWindow(i)
        self.windows[i] = w
    end
    return w
end

-- (re)bind window objects to the DB window list
function DM:BuildWindows()
    if not self.db then return end
    local db = self.db
    if type(db.windows) ~= "table" then db.windows = {} end
    while #db.windows > MAX_WINDOWS do table.remove(db.windows) end
    self:WinDB(1)
    local n = self:NumWindows()
    for i = 1, n do self:Window(i):Bind(i) end
    for i = n + 1, MAX_WINDOWS do
        if self.windows[i] then self.windows[i]:Park() end
    end
end

-- screen rect (left, bottom, right, top) of an active window
local function Rect(w)
    local f = w.frame
    local l, b, wd, h = f:GetRect()
    l, b, wd, h = Num(l), Num(b), Num(wd), Num(h)
    if not (l and b and wd and h) then return nil end
    local s = Num(f:GetEffectiveScale(), 1) / Num(UIParent:GetEffectiveScale(), 1)
    return l * s, b * s, (l + wd) * s, (b + h) * s
end
DM.Rect = Rect

function DM:AddWindow()
    local n = self:NumWindows()
    if n >= MAX_WINDOWS then
        GUI:Print(("You can have up to %d damage meter windows."):format(MAX_WINDOWS))
        return nil
    end
    local first = self:WinDB(1)
    local i = n + 1
    local wdb = self:WinDB(i)
    wdb.width, wdb.height = first.width, first.height
    -- above the highest window, else below the lowest
    local highest, lowest, left
    for j = 1, n do
        local w = self.windows[j]
        if w and w.active then
            local l, b, _, t = Rect(w)
            if l then
                if not highest or t > highest then highest = t end
                if not lowest or b < lowest then lowest = b end
                if j == 1 then left = l end
            end
        end
    end
    local w = self:Window(i)
    if highest and left then
        local top = highest + wdb.height + 10
        if top > Num(UIParent:GetHeight(), 768) then top = lowest - 10 end
        GUI:SetMoverPosition(self:MoverKey(i), {
            point = "TOPLEFT", rel = "UIParent", relPoint = "BOTTOMLEFT", x = left, y = top, auto = false,
        })
    end
    w:Bind(i)
    w:ShowHome()
    if self.windows[1] then self.windows[1]:LayoutButtons() end
    self:RefreshAll()
    GUI:NotifySettingsChanged()
    return i
end

function DM:RemoveWindow(i)
    local n = self:NumWindows()
    if i <= 1 or i > n then return end
    if self:WinDB(i).locked then
        GUI:Print("Unlock the window to close it.")
        return
    end
    table.remove(self.db.windows, i)
    -- the positions follow their windows
    local movers = GUI.db.profile.movers
    for j = i, n - 1 do movers[self:MoverKey(j)] = movers[self:MoverKey(j + 1)] end
    movers[self:MoverKey(n)] = nil
    for j = i, n - 1 do
        local w = self:Window(j)
        w:Bind(j)
        GUI:SetMoverPosition(self:MoverKey(j), GUI:GetMoverPosition(self:MoverKey(j)))
    end
    if self.windows[n] then self.windows[n]:Park() end
    if self.windows[1] then self.windows[1]:LayoutButtons() end
    self:RefreshAll()
    GUI:NotifySettingsChanged()
end

-- every window re-applies its look (settings changed)
local restyleQueued = false
function DM:Restyle()
    self.gen = self.gen + 1
    self:ClearFormatCache()
    if restyleQueued then return end
    restyleQueued = true
    C_Timer.After(0, function()
        restyleQueued = false
        if not DM.enabled then return end
        for _, w in pairs(DM.windows) do
            if w.active then w:ApplyStyle() end
        end
        DM:RefreshAll()
        if DM.RefreshTimerFrame then DM:RefreshTimerFrame() end
        if DM.RefreshSpellHistory then DM:RefreshSpellHistory() end
        if DM.RestyleBreakdownWindow then DM:RestyleBreakdownWindow() end
        if DM.RestyleRecapWindow then DM:RestyleRecapWindow() end
    end)
end

-------------------------------------------------------------------------------
-- Keybind entry points (Bindings.xml)
-------------------------------------------------------------------------------
_G.BINDING_HEADER_GRAVITYUI_DM = "GravityUI - Damage Meter"
_G.BINDING_NAME_GRAVITYUI_DM_TOGGLE = "Show / hide damage meter"
_G.BINDING_NAME_GRAVITYUI_DM_RESET = "Reset damage meter data"

function GravityUI_DMToggle()
    if DM:IsEnabled() then DM:ToggleHidden() end
end

function GravityUI_DMReset()
    if DM:IsEnabled() then DM:ResetData() end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
function DM:OnInitialize()
    self.db = GUI.db.profile[self.key]
    if self.db then
        if type(self.db.windows) ~= "table" then self.db.windows = {} end
        self:WinDB(1)
    end
end

function DM:OnEnable()
    self.db = GUI.db.profile[self.key]
    self:OnInitialize()
    if not C_DamageMeter then
        self:Print("Blizzard's damage meter data is not available on this client.")
    end
    self:BuildWindows()
    self:RegisterEvents()
    self:ApplyBlizzardMeter()
    if self.SetupExtras then self:SetupExtras() end
    if self.MyCastEvents then self:MyCastEvents(self:DB().recapMine ~= false) end
    if not self.hooked then
        self.hooked = true
        GUI:On("THEME_CHANGED", self, function() if DM.enabled then DM:Restyle() end end)
        GUI:On("COLORS_CHANGED", self, function() if DM.enabled then DM:Restyle() end end)
        GUI:On("PIXEL_SCALE_CHANGED", self, function() if DM.enabled then DM:Restyle() end end)
        GUI:On("UNLOCK_CHANGED", self, function()
            if not DM.enabled then return end
            DM:UpdateVisibility()
            DM:RefreshAll()
        end)
        GUI:On("PROFILE_SECTION_RESET", self, function(_, _, key)
            if key == DM.key and DM.enabled then DM:OnProfileChanged() end
        end)
    end
    self:OnEnteringWorld()
    self:Restyle()
end

function DM:OnDisable()
    self:StopTicker()
    self:UnwatchGroupUnits()
    for _, w in pairs(self.windows) do w:Park() end
    if self.ParkExtras then self:ParkExtras() end
    if self.Menu then self.Menu:Close() end
    if self.HideTooltip then self:HideTooltip() end
    if self.HideBreakdownWindow then self:HideBreakdownWindow() end
    if self.HideRecapWindow then self:HideRecapWindow() end
    if self.MyCastEvents then self:MyCastEvents(false) end
    self:ApplyBlizzardMeter(true)
end

function DM:OnProfileChanged()
    self.db = GUI.db.profile[self.key]
    self:OnInitialize()
    self:BuildWindows()
    self:ApplyBlizzardMeter()
    if self.SetupExtras then self:SetupExtras() end
    if self.MyCastEvents then self:MyCastEvents(self:DB().recapMine ~= false) end
    self:RestartTicker()
    self:Restyle()
end
