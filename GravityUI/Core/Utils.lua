-------------------------------------------------------------------------------
-- GravityUI - Utils
-- Small, dependency-free helpers shared by every file.
-------------------------------------------------------------------------------
local _, GUI = ...

local type, pairs, next, floor, min, max = type, pairs, next, math.floor, math.min, math.max

local U = {}
GUI.Utils = U

-------------------------------------------------------------------------------
-- Tables
-------------------------------------------------------------------------------
function U.DeepCopy(src)
    if type(src) ~= "table" then return src end
    local dst = {}
    for k, v in pairs(src) do
        dst[k] = U.DeepCopy(v)
    end
    return dst
end

-- Fill every key that is missing in dst with a copy of src (recursive).
-- Existing values in dst are never overwritten.
function U.MergeDefaults(dst, src)
    if type(dst) ~= "table" or type(src) ~= "table" then return dst end
    for k, v in pairs(src) do
        if dst[k] == nil then
            dst[k] = U.DeepCopy(v)
        elseif type(v) == "table" and type(dst[k]) == "table" then
            U.MergeDefaults(dst[k], v)
        end
    end
    return dst
end

-- Returns a copy of tbl that only contains values differing from defaults.
-- Used for compact exports. Array-like default tables are kept whole when
-- they differ, so lists never end up half-merged on import.
local function IsArray(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n > 0 and n == #t
end

function U.StripDefaults(tbl, defaults)
    if type(tbl) ~= "table" then return tbl end
    if type(defaults) ~= "table" then return U.DeepCopy(tbl) end
    local out
    for k, v in pairs(tbl) do
        local d = defaults[k]
        local keep
        if type(v) == "table" and type(d) == "table" and not IsArray(d) then
            keep = U.StripDefaults(v, d)
            if keep ~= nil and next(keep) == nil then keep = nil end
        elseif type(v) == "table" then
            if not (type(d) == "table" and U.Equals(v, d)) then keep = U.DeepCopy(v) end
        elseif v ~= d then
            keep = v
        end
        if keep ~= nil then
            out = out or {}
            out[k] = keep
        end
    end
    return out or {}
end

function U.Equals(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for k, v in pairs(a) do
        if not U.Equals(v, b[k]) then return false end
    end
    for k in pairs(b) do
        if a[k] == nil then return false end
    end
    return true
end

function U.Wipe(t)
    if t then wipe(t) end
    return t
end

-- Weak-keyed table: per-frame state without writing fields onto frames
-- (never write keys onto Blizzard frames - it taints them).
function U.WeakTable()
    return setmetatable({}, { __mode = "k" })
end

local frameData = U.WeakTable()
function U.FrameData(frame)
    local d = frameData[frame]
    if not d then
        d = {}
        frameData[frame] = d
    end
    return d
end

-------------------------------------------------------------------------------
-- Math
-------------------------------------------------------------------------------
function U.Round(v, decimals)
    local m = 10 ^ (decimals or 0)
    return floor(v * m + 0.5) / m
end

function U.Clamp(v, lo, hi)
    return min(max(v, lo), hi)
end

-------------------------------------------------------------------------------
-- Colors
-------------------------------------------------------------------------------
function U.ToHex(r, g, b)
    return ("%02x%02x%02x"):format(floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5))
end

function U.FromHex(hex)
    hex = hex:gsub("#", "")
    local r = tonumber(hex:sub(1, 2), 16) or 255
    local g = tonumber(hex:sub(3, 4), 16) or 255
    local b = tonumber(hex:sub(5, 6), 16) or 255
    return r / 255, g / 255, b / 255
end

function U.Colorize(text, r, g, b)
    return ("|cff%s%s|r"):format(U.ToHex(r, g, b), text)
end

function U.ClassColor(classFile)
    -- profile overrides (Global Settings > Colors) win
    local Colors = GUI.Colors
    if Colors and classFile then
        local r, g, b = Colors:Class(classFile)
        if r then return r, g, b end
    end
    local c = classFile and (C_ClassColor and C_ClassColor.GetClassColor(classFile) or RAID_CLASS_COLORS[classFile])
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

-- Lighten (amount > 0) or darken (amount < 0) a color
function U.Shade(r, g, b, amount)
    if amount >= 0 then
        return r + (1 - r) * amount, g + (1 - g) * amount, b + (1 - b) * amount
    end
    local f = 1 + amount
    return r * f, g * f, b * f
end

-------------------------------------------------------------------------------
-- Strings
-------------------------------------------------------------------------------
function U.Trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- SavedVariables key of this character: "Name - Realm" on Retail, on WoW
-- Forever the AceDB rule ("Name Surname", no realms) - see Core/Compat.lua
function U.PlayerKey()
    return GUI.Compat.CharKey()
end

-------------------------------------------------------------------------------
-- Aura duration text (Blizzard aura containers / oUF auras: durationFormatter)
-- The remaining time can be secret, so the text is formatted engine-side by a
-- NumericRuleFormatter: banded rules picked by the raw value, no Lua reads it.
--   "number" (default, also nil): 9  ...  89  ->  2m  ->  2h  ->  2d   (every band rounded up)
--   "unit"  : nil = Blizzard's default formatter (9s / 2m)
--   "decimal": 9.4 (one decimal, rounded up; resource bar timers)
-- Formatter objects are shared (the engine copies them per registration).
-------------------------------------------------------------------------------
U.AURA_DURATION_FORMATS = {
    { value = "number", text = "Number only (9, 2m)" },
    { value = "unit",   text = "With unit (9s, 2m)" },
}

local durationFormatters = {}
function U.AuraDurationFormatter(mode)
    if mode == "unit" then return nil end
    if mode ~= "decimal" then mode = "number" end
    if durationFormatters[mode] ~= nil then return durationFormatters[mode] or nil end
    local f = false
    local R = Enum and Enum.NumericRuleFormatRounding
    if C_StringUtil and C_StringUtil.CreateNumericRuleFormatter and R then
        local up = R.Up
        local ok, obj = pcall(function()
            local o = C_StringUtil.CreateNumericRuleFormatter()
            if mode == "decimal" then
                o:SetBreakpoints({ { threshold = 0, format = "%.1f", step = 0.1, rounding = up } })
                return o
            end
            -- minutes from 90 s (89 still counts down in seconds), hours / days one
            -- second past the switch so a rounded-up "90m" / "36h" stays in its band
            o:SetBreakpoints({
                { threshold = 0,      format = "%d",  step = 1,     rounding = up },
                { threshold = 90,     format = "%dm", step = 60,    rounding = up, components = { { div = 60 } } },
                { threshold = 5401,   format = "%dh", step = 3600,  rounding = up, components = { { div = 3600 } } },
                { threshold = 129601, format = "%dd", step = 86400, rounding = up, components = { { div = 86400 } } },
            })
            return o
        end)
        if ok and obj then f = obj end
    end
    durationFormatters[mode] = f
    return f or nil
end
GUI.AuraDurationFormatter = U.AuraDurationFormatter

-------------------------------------------------------------------------------
-- 12.2: tainted code may not call most methods of a protected tooltip frame
-- in combat (a tooltip owned by a secure button is protected), and objects
-- with access restrictions (Cooldown Manager items) refuse every call while
-- their data is secret. true = our code may change / own the tooltip right
-- now. owner (optional): the frame the tooltip is about to be anchored to; a
-- protected owner in combat (secure action button) would make the tooltip
-- protected as well. Callers check GUI.is122 first (before 12.2 always true).
-------------------------------------------------------------------------------
local issecret = issecretvalue or function() return false end
local function Allowed(obj)
    local RA = C_RestrictedActions
    local check = RA and RA.CheckAllowProtectedFunctions
    if type(check) ~= "function" then return true end
    local ok, allowed = pcall(check, obj, true)        -- silent: no blocked-action report
    return not (ok and not issecret(allowed) and allowed == false)
end

function U.TooltipUsable(tt, owner)
    if not GUI.is122 then return true end
    if type(tt) ~= "table" then return false end
    local C = GUI.Compat
    if not C.CanAccess(tt) or not Allowed(tt) then return false end
    if type(owner) == "table" and not (C.CanAccess(owner) and Allowed(owner)) then return false end
    return true
end
GUI.TooltipUsable = U.TooltipUsable

-------------------------------------------------------------------------------
-- LibCustomGlow proc glow without the start flipbook (startAnim = false).
-- A frame the library's pool has just created is already "shown", so its
-- OnShow (hide the start sheet, play the loop) never runs: the whole start
-- flipbook sheet stayed on the button as a thick yellow frame. The loop
-- state is put in place right after the start.
-------------------------------------------------------------------------------
function U.ProcGlowStart(lcg, target, opts)
    if not (lcg and lcg.ProcGlow_Start and target) then return end
    if not pcall(lcg.ProcGlow_Start, target, opts) then return end
    local f = target["_ProcGlow" .. tostring(opts and opts.key or "")]
    if type(f) ~= "table" or not f.ProcStart or not f.ProcLoop then return end
    if f.ProcStartAnim and f.ProcStartAnim:IsPlaying() then f.ProcStartAnim:Stop() end
    f.ProcStart:Hide()
    f.ProcLoop:SetAlpha(1)
    f.ProcLoop:Show()
    if f.ProcLoopAnim and not f.ProcLoopAnim:IsPlaying() then f.ProcLoopAnim:Play() end
end
