-------------------------------------------------------------------------------
-- GravityUI - Unit frame tags
-- Each tag returns ONE (possibly secret) value; oUF joins multiple tags via
-- SetFormattedText, so secret numbers/strings are never concatenated,
-- compared or sliced in Lua.
-------------------------------------------------------------------------------
local _, GUI = ...
local oUF = GUI.oUF

local Methods, Events = oUF.Tags.Methods, oUF.Tags.Events

local OFFLINE = PLAYER_OFFLINE or "Offline"
local DEAD    = DEAD or "Dead"
local GHOST   = "Ghost"

-- Status checks: these flags can be secret (e.g. UnitIsAFK in instances);
-- a secret answer counts as "no" (the plain values are tested only)
local function Secret(v) return issecretvalue and issecretvalue(v) end
local function Yes(fn, u)
    local v = fn(u)
    if Secret(v) then return false end
    return v and true or false
end

local function Status(u)
    local connected = UnitIsConnected(u)
    if not Secret(connected) and not connected then return OFFLINE end
    if Yes(UnitIsGhost, u) then return GHOST end
    if Yes(UnitIsDead, u) then return DEAD end
end

-- WoW Forever surnames (Forever > Surnames): "Name Surname", joined by
-- string.format (works with secret names too)
local Surname = GUI.Compat.Surname
Methods["gui:name"] = function(u, r)
    local unit = r or u
    local name = UnitName(unit)
    if name then
        local has, surname = Surname(unit, "unitframes")
        if has then return string.format("%s %s", name, surname) end
    end
    return name
end
Events["gui:name"] = "UNIT_NAME_UPDATE"

-- Color prefix: class color for players and AI / NPC group members
-- (follower dungeons), reaction color for other NPCs.
-- Returns nothing when the class is secret (name then stays white).
Methods["gui:namecolor"] = function(u)
    local c
    if GUI.Colors:UnitUsesClassColor(u) then
        local class = GUI.Colors:UnitClassFile(u)
        if class and not (issecretvalue and issecretvalue(class)) then
            c = oUF.colors.class[class] or C_ClassColor.GetClassColor(class)
        end
    else
        local reaction = UnitReaction(u, "player")
        if reaction and not (issecretvalue and issecretvalue(reaction)) then
            c = oUF.colors.reaction[reaction]
        end
    end
    if c then
        local r, g, b = c:GetRGB()
        return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
    end
end
Events["gui:namecolor"] = "UNIT_NAME_UPDATE UNIT_FACTION"

Methods["gui:hp"] = function(u)
    local s = Status(u)
    if s then return s end
    return AbbreviateNumbers(UnitHealth(u, true))
end
Events["gui:hp"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION UNIT_FLAGS"

Methods["gui:perhp"] = function(u)
    if Status(u) then return nil end
    return string.format("%d%%", UnitHealthPercent(u, true, CurveConstants.ScaleTo100))
end
Events["gui:perhp"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION UNIT_FLAGS"

Methods["gui:missinghp"] = function(u)
    local s = Status(u)
    if s then return s end
    -- TruncateWhenZero is secret-safe and returns "" at full health
    return C_StringUtil.TruncateWhenZero(UnitHealthMissing(u, true))
end
Events["gui:missinghp"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION UNIT_FLAGS"

-- health tags without the status word: used while the frame shows the status
-- in its own text (UF "Status in health texts"), e.g. "0 | 0%" when dead
Methods["gui:hpns"] = function(u)
    return AbbreviateNumbers(UnitHealth(u, true))
end
Events["gui:hpns"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION UNIT_FLAGS"

Methods["gui:perhpns"] = function(u)
    return string.format("%d%%", UnitHealthPercent(u, true, CurveConstants.ScaleTo100))
end
Events["gui:perhpns"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION UNIT_FLAGS"

Methods["gui:missinghpns"] = function(u)
    return C_StringUtil.TruncateWhenZero(UnitHealthMissing(u, true))
end
Events["gui:missinghpns"] = "UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION UNIT_FLAGS"

Methods["gui:maxhpns"] = function(u)
    return AbbreviateNumbers(UnitHealthMax(u))
end
Events["gui:maxhpns"] = "UNIT_MAXHEALTH UNIT_CONNECTION"

Methods["gui:power"] = function(u)
    if Status(u) then return nil end
    return AbbreviateNumbers(UnitPower(u))
end
Events["gui:power"] = "UNIT_POWER_UPDATE UNIT_MAXPOWER UNIT_DISPLAYPOWER"

Methods["gui:maxhp"] = function(u)
    if Status(u) then return nil end
    return AbbreviateNumbers(UnitHealthMax(u))
end
Events["gui:maxhp"] = "UNIT_MAXHEALTH UNIT_CONNECTION"

Methods["gui:perpp"] = function(u)
    if Status(u) then return nil end
    return string.format("%d%%", UnitPowerPercent(u, nil, true, CurveConstants.ScaleTo100))
end
Events["gui:perpp"] = "UNIT_POWER_UPDATE UNIT_MAXPOWER UNIT_DISPLAYPOWER"

Methods["gui:maxpower"] = function(u)
    if Status(u) then return nil end
    return AbbreviateNumbers(UnitPowerMax(u))
end
Events["gui:maxpower"] = "UNIT_MAXPOWER UNIT_DISPLAYPOWER"

Methods["gui:status"] = function(u)
    local s = Status(u)
    if s then return s end
    if Yes(UnitIsAFK, u) then return "AFK" end
    if Yes(UnitIsDND, u) then return "DND" end
end
Events["gui:status"] = "UNIT_HEALTH UNIT_CONNECTION UNIT_FLAGS PLAYER_FLAGS_CHANGED"

local CLASSIFICATION_TEXT = {
    worldboss = "|cffff4040Boss|r", rareelite = "|cffd0d0ffRare Elite|r",
    elite = "|cffffc733Elite|r", rare = "|cffd0d0ffRare|r",
}
Methods["gui:classification"] = function(u)
    local c = UnitClassification(u)
    if Secret(c) then return nil end
    return CLASSIFICATION_TEXT[c or ""]
end
Events["gui:classification"] = "UNIT_CLASSIFICATION_CHANGED"

-- power color prefix (for "Power color" text mode)
Methods["gui:powercolor"] = function(u)
    local _, token = UnitPowerType(u)
    local c = token and oUF.colors.power[token]
    if c and c.GetRGB then
        local r, g, b = c:GetRGB()
        return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
    end
end
Events["gui:powercolor"] = "UNIT_DISPLAYPOWER"

local CLASSIFICATION = {
    worldboss = "|cffff4040B|r",
    rareelite = "|cffd0d0ff+R|r",
    elite     = "+",
    rare      = "|cffd0d0ffR|r",
}

Methods["gui:level"] = function(u)
    local level = UnitLevel(u)
    if issecretvalue and issecretvalue(level) then return level end
    local cls = UnitClassification(u)
    local suffix = (not Secret(cls) and CLASSIFICATION[cls or ""]) or ""
    if not level or level <= 0 then
        return "|cffff4040??|r"
    end
    local c = GetCreatureDifficultyColor(level)
    if UnitIsPlayer(u) or not c then
        return level .. suffix
    end
    return ("|cff%02x%02x%02x%d|r%s"):format(c.r * 255, c.g * 255, c.b * 255, level, suffix)
end
Events["gui:level"] = "UNIT_LEVEL PLAYER_LEVEL_UP UNIT_CLASSIFICATION_CHANGED"
