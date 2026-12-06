-------------------------------------------------------------------------------
-- GravityUI v2 - Party & Raid: text tags (pr:*)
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

local OFFLINE = PLAYER_OFFLINE or "Offline"
local DEAD    = DEAD or "Dead"
local GHOST   = "Ghost"
local AFK     = AFK or "AFK"

local function Status(u)
    if not UnitIsConnected(u) then return OFFLINE end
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

-- [pr:name(12)] - short name, capped to n characters (secret names stay
-- whole; the font string's width clips them)
Methods["pr:name"] = function(u, r, maxLen)
    local name = UnitName(r or u)
    if not name or issecretvalue(name) then return name end
    name = Ambiguate(name, "short")
    local n = tonumber(maxLen)
    if n and n > 0 then name = Utf8Prefix(name, n) end
    return name
end
Events["pr:name"] = "UNIT_NAME_UPDATE"

Methods["pr:status"] = function(u, _, afk)
    local s = Status(u)
    if s then return s end
    if afk == "1" then
        local isAfk = UnitIsAFK(u)
        if isAfk and not issecretvalue(isAfk) then return AFK end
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
    if not idx or issecretvalue(idx) then return nil end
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

-- class color prefix (nothing when the class is secret)
Methods["pr:classcolor"] = function(u)
    if not UnitIsPlayer(u) then return end
    local _, class = UnitClass(u)
    if not class or issecretvalue(class) then return end
    local r, g, b = GUI.Utils.ClassColor(class)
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

-- tag string of a text slot
function PR:TextTag(slot, cfg)
    if not cfg or not cfg.enabled then return "" end
    local tag
    if slot == "name" then
        local n = tonumber(cfg.maxLength) or 0
        tag = n > 0 and ("[pr:name(" .. n .. ")]") or "[pr:name]"
    elseif slot == "health" then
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
    if tag == "" then return "" end
    if cfg.color == "class" then
        tag = "[pr:classcolor]" .. tag
    elseif cfg.color == "power" then
        tag = "[gui:powercolor]" .. tag
    end
    return tag
end

-- tags offered for custom texts (options help text)
PR.CUSTOM_TAGS = {
    "[pr:name]", "[pr:name(8)]", "[pr:perhp]", "[pr:hp]", "[pr:maxhp]", "[pr:missinghp]",
    "[pr:perpp]", "[pr:pp]", "[pr:absorb]", "[pr:healabsorb]", "[pr:status]", "[pr:group]",
    "[pr:target]", "[pr:classcolor]",
}
