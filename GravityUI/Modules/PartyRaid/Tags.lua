-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: text tags (pr:*)
-- Each tag returns ONE (possibly secret) value. oUF joins tags through
-- SetFormattedText, so secret values are never compared, sliced or
-- concatenated in Lua. Status checks (connected / dead) are never secret.
-- Custom texts may use these tags and the Unit Frame tags (gui:*).
-------------------------------------------------------------------------------
local _, GUI = ...
local oUF = GUI.oUF
local PR = GUI:GetModule("PartyRaid")

local Methods, Events = oUF.Tags.Methods, oUF.Tags.Events
local issecretvalue = issecretvalue or function() return false end
local Surname = GUI.Compat.Surname

local OFFLINE = PLAYER_OFFLINE or "Offline"
local DEAD    = DEAD or "Dead"
local GHOST   = "Ghost"
local AFK     = AFK or "AFK"

-- runs for every health text on every health tick (twice for "hp | %"):
-- the common alive case costs 2 API calls (was 3); UnitIsDeadOrGhost covers
-- both later checks, so the result is identical
local function Status(u)
    if not UnitIsConnected(u) then return OFFLINE end
    if not UnitIsDeadOrGhost(u) then return nil end
    if UnitIsGhost(u) then return GHOST end
    if UnitIsDead(u) then return DEAD end
end

-- first `n` UTF-8 characters of a plain string
local function Utf8Prefix(s, n)
    local count, i, len = 0, 1, #s
    while i <= len do
        count = count + 1
        if count > n then return s:sub(1, i - 1) end
        local c = s:byte(i)
        i = i + ((c >= 240 and 4) or (c >= 224 and 3) or (c >= 192 and 2) or 1)
    end
    return s
end
PR.Utf8Prefix = Utf8Prefix

-- name formats (plain names only): full | first | last | abbr ("J. R. Tolkien")
local function FormatName(name, fmt)
    if fmt == "first" then return name:match("^(%S+)") or name end
    if fmt == "last" then return name:match("(%S+)$") or name end
    if fmt == "abbr" then
        local words = {}
        for w in name:gmatch("%S+") do words[#words + 1] = w end
        if #words < 2 then return name end
        for i = 1, #words - 1 do words[i] = Utf8Prefix(words[i], 1) .. "." end
        return table.concat(words, " ")
    end
    return name
end
PR.FormatName = FormatName

-- [pr:name(12)] / [pr:name(12,first)] - short name in a format, capped to n
-- characters (secret names stay whole; the font string's width clips them)
Methods["pr:name"] = function(u, r, maxLen, fmt)
    local unit = r or u
    local name = UnitName(unit)
    if not name then return name end
    -- WoW Forever surnames (Forever > Surnames): raid frames (raidN units)
    -- and party frames switch separately
    local has, surname = Surname(unit, (type(u) == "string" and u:find("^raid")) and "raid" or "party")
    if issecretvalue(name) or (has and issecretvalue(surname)) then
        if has then return string.format("%s %s", name, surname) end
        return name
    end
    name = Ambiguate(name, "short")
    if fmt and fmt ~= "" and fmt ~= "full" then name = FormatName(name, fmt) end
    local n = tonumber(maxLen)
    if n and n > 0 then name = Utf8Prefix(name, n) end
    -- the surname comes after the format / letter limit of the name itself
    -- (a short "Max letters" would cut it off completely otherwise)
    if has then name = name .. " " .. surname end
    return name
end
Events["pr:name"] = "UNIT_NAME_UPDATE"

-- effective level ("??" for skull levels; a secret level goes out formatted)
Methods["pr:level"] = function(u)
    local lvl = UnitEffectiveLevel and UnitEffectiveLevel(u)
    if issecretvalue(lvl) then return string.format("%d", lvl) end
    if type(lvl) ~= "number" or lvl == 0 then return nil end
    if lvl < 0 then return "??" end
    return tostring(lvl)
end
Events["pr:level"] = "UNIT_LEVEL UNIT_NAME_UPDATE"

Methods["pr:status"] = function(u, _, afk)
    local s = Status(u)
    if s then return s end
    if afk == "1" then
        local isAfk = UnitIsAFK(u)
        if not issecretvalue(isAfk) and isAfk then return AFK end
    end
end
Events["pr:status"] = "UNIT_HEALTH UNIT_CONNECTION UNIT_FLAGS PLAYER_FLAGS_CHANGED"

Methods["pr:perhp"] = function(u)
    if Status(u) then return nil end
    return string.format("%d%%", UnitHealthPercent(u, true, CurveConstants.ScaleTo100))
end
Events["pr:perhp"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION UNIT_FLAGS"

Methods["pr:perhpnosign"] = function(u)
    if Status(u) then return nil end
    return string.format("%d", UnitHealthPercent(u, true, CurveConstants.ScaleTo100))
end
Events["pr:perhpnosign"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION UNIT_FLAGS"

Methods["pr:hp"] = function(u)
    if Status(u) then return nil end
    return AbbreviateNumbers(UnitHealth(u, true))
end
Events["pr:hp"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION UNIT_FLAGS"

Methods["pr:maxhp"] = function(u)
    if Status(u) then return nil end
    return AbbreviateNumbers(UnitHealthMax(u))
end
Events["pr:maxhp"] = "UNIT_MAXHEALTH UNIT_CONNECTION"

Methods["pr:missinghp"] = function(u)
    if Status(u) then return nil end
    -- TruncateWhenZero is secret-safe and returns "" at full health
    return C_StringUtil.TruncateWhenZero(UnitHealthMissing(u, true))
end
Events["pr:missinghp"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION UNIT_FLAGS"

Methods["pr:perpp"] = function(u)
    if Status(u) then return nil end
    return string.format("%d%%", UnitPowerPercent(u, nil, true, CurveConstants.ScaleTo100))
end
Events["pr:perpp"] = "UNIT_POWER_UPDATE UNIT_MAXPOWER UNIT_DISPLAYPOWER"

Methods["pr:perppnosign"] = function(u)
    if Status(u) then return nil end
    return string.format("%d", UnitPowerPercent(u, nil, true, CurveConstants.ScaleTo100))
end
Events["pr:perppnosign"] = "UNIT_POWER_UPDATE UNIT_MAXPOWER UNIT_DISPLAYPOWER"

Methods["pr:pp"] = function(u)
    if Status(u) then return nil end
    return AbbreviateNumbers(UnitPower(u))
end
Events["pr:pp"] = "UNIT_POWER_UPDATE UNIT_MAXPOWER UNIT_DISPLAYPOWER"

Methods["pr:absorb"] = function(u)
    if Status(u) then return nil end
    return C_StringUtil.TruncateWhenZero(UnitGetTotalAbsorbs(u))
end
Events["pr:absorb"] = "UNIT_ABSORB_AMOUNT_CHANGED UNIT_CONNECTION"

Methods["pr:healabsorb"] = function(u)
    if Status(u) then return nil end
    return C_StringUtil.TruncateWhenZero(UnitGetTotalHealAbsorbs(u))
end
Events["pr:healabsorb"] = "UNIT_HEAL_ABSORB_AMOUNT_CHANGED UNIT_CONNECTION"

Methods["pr:healabsorbshort"] = function(u)
    if Status(u) then return nil end
    local v = UnitGetTotalHealAbsorbs(u)
    if not issecretvalue(v) then
        if not v or v <= 0 then return nil end
        return AbbreviateNumbers(v)
    end
    return AbbreviateNumbers(v)
end
Events["pr:healabsorbshort"] = "UNIT_HEAL_ABSORB_AMOUNT_CHANGED UNIT_CONNECTION"

-- raid subgroup of the unit (blank outside raids)
Methods["pr:group"] = function(u)
    if not IsInRaid() then return nil end
    local idx = UnitInRaid(u)
    if issecretvalue(idx) or not idx then return nil end
    local _, _, sub = GetRaidRosterInfo(idx)
    return sub
end
Events["pr:group"] = "GROUP_ROSTER_UPDATE"
oUF.Tags.SharedEvents.GROUP_ROSTER_UPDATE = true

Methods["pr:target"] = function(u)
    local t = (u or "") .. "target"
    if not UnitExists(t) then return nil end
    return UnitName(t)
end
Events["pr:target"] = "UNIT_TARGET"

-- class color prefix: players, AI / NPC group members (follower dungeons);
-- nothing when the class is secret or the unit is another NPC
Methods["pr:classcolor"] = function(u)
    local r, g, b = GUI.Colors:UnitClassRGB(u)
    if not r then return end
    return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
end
Events["pr:classcolor"] = "UNIT_NAME_UPDATE"

-------------------------------------------------------------------------------
-- Text presets: mode -> tag string (health / power / heal absorb texts)
-------------------------------------------------------------------------------
PR.HEALTH_MODES = {
    { "percent", "Percent", "[pr:perhp]" },
    { "percentNoSign", "Percent (no sign)", "[pr:perhpnosign]" },
    { "number", "Current health", "[pr:hp]" },
    { "numberPercent", "Health | percent", "[pr:hp] | [pr:perhp]" },
    { "percentNumber", "Percent | health", "[pr:perhp] | [pr:hp]" },
    { "missing", "Missing health", "[pr:missinghp]" },
}
PR.POWER_MODES = {
    { "percent", "Percent", "[pr:perpp]" },
    { "percentNoSign", "Percent (no sign)", "[pr:perppnosign]" },
    { "number", "Current power", "[pr:pp]" },
    { "numberPercent", "Power | percent", "[pr:pp] | [pr:perpp]" },
    { "percentNumber", "Percent | power", "[pr:perpp] | [pr:pp]" },
}
PR.HEALABSORB_MODES = {
    { "amount", "Full amount", "[pr:healabsorb]" },
    { "short", "Short amount", "[pr:healabsorbshort]" },
}

local function Lookup(list, mode)
    for _, e in ipairs(list) do if e[1] == mode then return e[3] end end
    return list[1][3]
end

-- name tag of a name text config (format, letters, attached level). The
-- level goes in as an own tag with a suffix (oUF wraps it secret-safe).
-- maxLen overrides the configured letters (name bar: 0 = whole name).
function PR:NameTag(cfg, l, maxLen)
    local n = maxLen or tonumber(cfg and cfg.maxLength) or 0
    local fmt = cfg and cfg.format or "full"
    local tag
    if fmt ~= "full" and fmt ~= "" then
        tag = ("[pr:name(%d,%s)]"):format(n, fmt)
    elseif n > 0 then
        tag = ("[pr:name(%d)]"):format(n)
    else
        tag = "[pr:name]"
    end
    local lv = l and l.texts and l.texts.level
    if lv and lv.enabled then
        if lv.attach == "name" then
            tag = "[pr:level<$ ]" .. tag
        elseif lv.attach == "nameDiv" then
            tag = "[pr:level<$ || ]" .. tag
        end
    end
    return tag
end

local function ColorPrefix(color, tag)
    if tag == "" then return "" end
    if color == "class" then return "[pr:classcolor]" .. tag end
    if color == "power" then return "[gui:powercolor]" .. tag end
    return tag
end
PR.TagColorPrefix = ColorPrefix

-- tag string of a text slot (l = layout table, for the attached level)
function PR:TextTag(slot, cfg, l)
    if not cfg or not cfg.enabled or cfg.point == "NONE" then return "" end
    local tag
    if slot == "name" then
        tag = self:NameTag(cfg, l)
    elseif slot == "level" then
        tag = ((cfg.attach or "own") == "own") and "[pr:level]" or ""
    elseif slot == "health" or slot == "health2" then
        tag = Lookup(PR.HEALTH_MODES, cfg.mode)
    elseif slot == "power" then
        tag = Lookup(PR.POWER_MODES, cfg.mode)
    elseif slot == "healAbsorb" then
        tag = Lookup(PR.HEALABSORB_MODES, cfg.mode)
    elseif slot == "status" then
        tag = cfg.afk and "[pr:status(1)]" or "[pr:status]"
    else
        tag = type(cfg.tag) == "string" and cfg.tag or ""
    end
    return ColorPrefix(cfg.color, tag)
end

-- tags offered for custom texts (options help text)
PR.CUSTOM_TAGS = {
    "[pr:name]", "[pr:name(8)]", "[pr:name(0,first)]", "[pr:name(0,last)]", "[pr:name(0,abbr)]", "[pr:level]",
    "[pr:perhp]", "[pr:hp]", "[pr:maxhp]", "[pr:missinghp]",
    "[pr:perpp]", "[pr:pp]", "[pr:absorb]", "[pr:healabsorb]", "[pr:status]", "[pr:group]",
    "[pr:target]", "[pr:classcolor]",
}
