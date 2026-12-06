-------------------------------------------------------------------------------
-- GravityUI v2 - Utils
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

function U.PlayerKey()
    local name = UnitName("player")
    local realm = GetRealmName() or ""
    return (name or "Unknown") .. " - " .. realm
end
