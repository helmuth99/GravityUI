-------------------------------------------------------------------------------
-- GravityUI - Mythic+: dungeon data
-- Challenge map -> teleport spell, short names, "is the teleport known".
--   * The current pool always comes from C_ChallengeMode.GetMapTable().
--   * Teleport spells: our table (verified IDs), and for any current map we
--     don't know, the spellbook's teleport flyouts ("Hero's Path ...") are
--     scanned and matched by dungeon name in the spell description.
--   * Short names are keyed by map ID (locale independent).
-------------------------------------------------------------------------------
local _, GUI = ...
local MP = GUI:GetModule("MythicPlus")
if not MP then return end

local PlainNumber, PlainString, Bool = MP.PlainNumber, MP.PlainString, MP.Bool

local D = {}
MP.Dungeons = D

local function Faction(horde, alliance)
    local f = UnitFactionGroup and UnitFactionGroup("player")
    return f == "Horde" and horde or alliance
end

-- challenge map id -> teleport spell
local SPELL = {
    [556] = 1254555,                                                          -- Pit of Saron
    [2] = 131204, [56] = 131205, [57] = 131206, [58] = 131228, [59] = 131225,  -- Mists of Pandaria
    [60] = 131222, [76] = 131232, [77] = 131231, [78] = 131229,
    [161] = 159898, [163] = 159895, [164] = 159897, [165] = 159899,           -- Warlords of Draenor
    [166] = 159900, [167] = 159902, [168] = 159901, [169] = 159896,
    [198] = 424163, [199] = 424153, [200] = 393764, [206] = 410078,           -- Legion
    [210] = 393766, [227] = 373262, [234] = 373262, [239] = 1254551,
    [244] = 424187, [245] = 410071, [248] = 424167, [251] = 410074,           -- Battle for Azeroth
    [369] = 373274, [370] = 373274,
    [375] = 354464, [376] = 354462, [377] = 354468, [378] = 354465,           -- Shadowlands
    [379] = 354463, [380] = 354469, [381] = 354466, [382] = 354467,
    [391] = 367416, [392] = 367416,
    [399] = 393256, [400] = 393262, [401] = 393279, [402] = 393273,           -- Dragonflight
    [403] = 393222, [404] = 393276, [405] = 393267, [406] = 393283,
    [463] = 424197, [464] = 424197,
    [438] = 410080, [456] = 424142, [541] = 1326101,                          -- Cataclysm (Stonecore: 12.2)
    [499] = 445444, [500] = 445443, [501] = 445269, [502] = 445416,           -- The War Within
    [503] = 445417, [504] = 445441, [505] = 445414, [506] = 445440,
    [507] = 445424, [525] = 1216786, [542] = 1237215,
    [557] = 1254400, [558] = 1254572, [559] = 1254563, [560] = 1254559,       -- Midnight season 1
    [249] = 1286831, [250] = 1286828, [584] = 1286801, [585] = 1286804,       -- Midnight season 2
    [586] = 1286807, [587] = 1286809, [588] = 1286812,
    [593] = 1326003,                                                          -- Midnight season 3 (12.2): Thraegar's Stand
}
local FACTION_SPELL = {
    [247] = { 467555, 467553 },   -- The MOTHERLODE!! (Horde, Alliance)
    [353] = { 464256, 445418 },   -- Siege of Boralus
}

local SHORT = {
    [556] = "PIT", [2] = "TJS", [56] = "SSB", [57] = "SPM", [58] = "SNT", [59] = "GOTSS", [60] = "MSP",
    [76] = "SCHOLO", [77] = "SH", [78] = "SM",
    [161] = "SKY", [163] = "BSM", [164] = "AUCH", [165] = "SBG", [166] = "GD", [167] = "UBRS", [168] = "EB", [169] = "ID",
    [197] = "EOA", [198] = "DT", [199] = "BRH", [200] = "HOV", [206] = "NL", [207] = "VAULT", [208] = "MOS",
    [209] = "ARC", [210] = "COS", [227] = "LKARA", [234] = "UKARA", [239] = "SEAT",
    [244] = "AD", [245] = "FH", [247] = "ML", [248] = "WM", [249] = "REST", [250] = "TEMPLE", [251] = "UNDR",
    [252] = "SHRINE", [353] = "SIEGE", [369] = "YARD", [370] = "WORK",
    [375] = "MISTS", [376] = "NW", [377] = "DOS", [378] = "HOA", [379] = "PF", [380] = "SD", [381] = "SOA",
    [382] = "TOP", [391] = "STRT", [392] = "GMBT",
    [399] = "POOLS", [400] = "NO", [401] = "AV", [402] = "AA", [403] = "ULD", [404] = "NELTH", [405] = "BH",
    [406] = "HOI", [463] = "FALL", [464] = "RISE",
    [438] = "VP", [456] = "TOTT", [541] = "SC", [592] = "HOO",
    [499] = "PSF", [500] = "ROOK", [501] = "SV", [502] = "COT", [503] = "ARAK", [504] = "DFC", [505] = "DAWN",
    [506] = "BREW", [507] = "GB", [525] = "FLOOD", [542] = "EDA",
    [557] = "SPIRE", [558] = "MT", [559] = "XENAS", [560] = "CAVERN",
    [584] = "VALE", [585] = "ARENA", [586] = "DEN", [587] = "MURDER", [588] = "ALTAR",
    [583] = "SEAT", [593] = "TS",
}

local learned = {}   -- maps resolved from the spellbook at runtime

function D.MapInfo(mapID)
    if not (mapID and C_ChallengeMode and C_ChallengeMode.GetMapUIInfo) then return nil end
    local ok, name, _, limit, texture, bg = pcall(C_ChallengeMode.GetMapUIInfo, mapID)
    if not ok then return nil end
    return PlainString(name), PlainNumber(limit), texture, bg
end

function D.Name(mapID)
    return (D.MapInfo(mapID)) or ("Dungeon " .. tostring(mapID))
end

-- short name for a dungeon without a table entry (shared with the Alt
-- Manager): a leading article is skipped ("The Stonecore" -> "STON", not
-- "THE "), several words give their initials ("Nexus-Point Xenas" -> NPX),
-- else the first letters (whole UTF-8 characters, non-Latin locales too)
local ARTICLES = { "The", "Der", "Die", "Das", "Le", "La", "Les", "El", "Los", "Las", "Il", "Lo", "Gli", "O", "A", "Os", "As" }
function D.ShortFromName(name)
    if type(name) ~= "string" or name == "" then return "?" end
    local rest = name:gsub("^[Ll]'", "")
    for _, a in ipairs(ARTICLES) do
        local s = rest:match("^" .. a .. "%s+(.+)$")
        if s then rest = s break end
    end
    local words = rest:gsub("[^%w%s%-]", "")
    local init = words:gsub("(%w)%w*[%s%-]*", "%1"):upper()
    if #init >= 2 and #init <= 5 and init:find("^%w+$") then return init end
    if #words >= 2 and not words:find("[%s%-]") and words == rest then return words:sub(1, 4):upper() end
    local out, n = {}, 0
    for ch in rest:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if not ch:find("^[%s%-]") then
            n = n + 1
            out[n] = ch
            if n == 4 then break end
        end
    end
    if n == 0 then return "?" end
    return table.concat(out):upper()
end

function D.Short(mapID)
    if SHORT[mapID] then return SHORT[mapID] end
    local name = D.MapInfo(mapID)
    if not name then return "?" end
    return D.ShortFromName(name)
end

-- current season pool (sorted by name)
function D.Pool()
    local out = {}
    if C_ChallengeMode and C_ChallengeMode.GetMapTable then
        local ok, maps = pcall(C_ChallengeMode.GetMapTable)
        if ok and type(maps) == "table" then
            for _, id in ipairs(maps) do
                id = PlainNumber(id)
                if id then out[#out + 1] = id end
            end
        end
    end
    table.sort(out, function(a, b) return D.Name(a) < D.Name(b) end)
    return out
end

-------------------------------------------------------------------------------
-- Spellbook teleport flyouts -> learned map spells
-------------------------------------------------------------------------------
local function FlyoutSpells()
    local list = {}
    local SB = C_SpellBook
    if not (SB and SB.GetNumSpellBookSkillLines and SB.GetSpellBookSkillLineInfo and SB.GetSpellBookItemInfo
            and GetFlyoutInfo and GetFlyoutSlotInfo and Enum.SpellBookItemType) then
        return list
    end
    local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
    for line = 1, SB.GetNumSpellBookSkillLines() or 0 do
        local info = SB.GetSpellBookSkillLineInfo(line)
        if info and info.itemIndexOffset and info.numSpellBookItems then
            for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                local item = SB.GetSpellBookItemInfo(i, bank)
                if item and item.itemType == Enum.SpellBookItemType.Flyout and item.actionID then
                    local _, _, slots = GetFlyoutInfo(item.actionID)
                    for s = 1, slots or 0 do
                        local sid = GetFlyoutSlotInfo(item.actionID, s)
                        sid = PlainNumber(sid)
                        if sid then list[#list + 1] = sid end
                    end
                end
            end
        end
    end
    return list
end

-- fills `learned` for current maps without a known spell (out of combat)
function D.LearnFromSpellbook()
    local missing = {}
    for _, id in ipairs(D.Pool()) do
        if not D.Spell(id) then missing[#missing + 1] = id end
    end
    if #missing == 0 or not (C_Spell and C_Spell.GetSpellDescription) then return 0 end
    local ok, spells = pcall(FlyoutSpells)
    if not ok then return 0 end
    local found = 0
    for _, id in ipairs(missing) do
        local name = D.MapInfo(id)
        if name and name ~= "" then
            for _, sid in ipairs(spells) do
                local desc = PlainString(C_Spell.GetSpellDescription(sid))
                if desc and desc:find(name, 1, true) then
                    learned[id] = sid
                    found = found + 1
                    break
                end
            end
        end
    end
    return found
end

function D.Spell(mapID)
    if not mapID then return nil end
    local f = FACTION_SPELL[mapID]
    if f then return Faction(f[1], f[2]) end
    return SPELL[mapID] or learned[mapID]
end

-- some teleports are granted by achievements: IsPlayerSpell covers those
function D.Known(spellID)
    if not spellID then return false end
    if IsPlayerSpell then
        local ok, v = pcall(IsPlayerSpell, spellID)
        if ok and Bool(v) then return true end
    end
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, v = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and Bool(v) then return true end
    end
    if IsSpellKnown then
        local ok, v = pcall(IsSpellKnown, spellID)
        if ok and Bool(v) then return true end
    end
    return false
end

-- start, duration of a running cooldown (> 1.5 s), nil when ready / unknown
function D.Cooldown(spellID)
    if not (spellID and C_Spell and C_Spell.GetSpellCooldown) then return nil end
    local info = C_Spell.GetSpellCooldown(spellID)
    if type(info) ~= "table" then return nil end
    local s, d = PlainNumber(info.startTime), PlainNumber(info.duration)
    if s and d and d > 1.5 then return s, d end
    return nil
end

function D.Icon(spellID, mapID)
    local tex = spellID and C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)
    if tex then return tex end
    local _, _, texture = D.MapInfo(mapID)
    return texture or 134400
end

-- every dungeon teleport we know of: { { map = mapID, spell = spellID }, ... }
-- (one entry per spell; the Designed Bar's teleport list filters by D.Known)
function D.AllTeleports()
    local out, seen = {}, {}
    local function Add(mapID, spellID)
        if spellID and not seen[spellID] then
            seen[spellID] = true
            out[#out + 1] = { map = mapID, spell = spellID }
        end
    end
    for id, sid in pairs(SPELL) do Add(id, sid) end
    for id, f in pairs(FACTION_SPELL) do Add(id, Faction(f[1], f[2])) end
    for id, sid in pairs(learned) do Add(id, sid) end
    return out
end

-- Group Finder activity -> challenge map (by the activity's dungeon name)
function D.MapFromActivity(activityID)
    activityID = PlainNumber(activityID)
    if not (activityID and C_LFGList and C_LFGList.GetActivityInfoTable) then return nil end
    local ok, act = pcall(C_LFGList.GetActivityInfoTable, activityID)
    if not ok or type(act) ~= "table" then return nil end
    local full = PlainString(act.fullName)
    if not full then return nil end
    local name = full:gsub("%s*%b()%s*$", ""):lower()
    local candidates = D.Pool()
    for id in pairs(SPELL) do candidates[#candidates + 1] = id end
    for id in pairs(FACTION_SPELL) do candidates[#candidates + 1] = id end
    for id in pairs(learned) do candidates[#candidates + 1] = id end
    for _, id in ipairs(candidates) do
        local n = D.MapInfo(id)
        if n and n:lower() == name then return id, full:gsub("%s*%b()%s*$", "") end
    end
    return nil
end

-- the keystone in your bags: map, level, raw item link. The API answers map
-- and level cheaply; the bag scan for the link only runs when they changed
-- (cached until the next change) or the API has no answer.
local keyCache = { map = nil, level = nil, link = nil }

function D.OwnedKey()
    local apiMap = C_MythicPlus and C_MythicPlus.GetOwnedKeystoneChallengeMapID and PlainNumber(C_MythicPlus.GetOwnedKeystoneChallengeMapID())
    local apiLevel = C_MythicPlus and C_MythicPlus.GetOwnedKeystoneLevel and PlainNumber(C_MythicPlus.GetOwnedKeystoneLevel())
    if apiMap and apiMap ~= 0 and apiLevel and apiLevel ~= 0 and keyCache.link
        and keyCache.map == apiMap and keyCache.level == apiLevel then
        return apiMap, apiLevel, keyCache.link
    end
    local link
    if C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemLink then
        for bag = 0, 4 do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local l = C_Container.GetContainerItemLink(bag, slot)
                if type(l) == "string" and l:find("|Hkeystone:", 1, true) then link = l break end
            end
            if link then break end
        end
    end
    local map, level = apiMap, apiLevel
    if (not map or map == 0) and link then
        local m, l = link:match("keystone:%d+:(%d+):(%d+)")
        map, level = tonumber(m), tonumber(l)
    end
    if not map or map == 0 or not level or level == 0 then
        keyCache.map, keyCache.level, keyCache.link = nil, nil, nil
        return nil
    end
    if apiMap == map and apiLevel == level and link then
        keyCache.map, keyCache.level, keyCache.link = map, level, link
    else
        keyCache.map, keyCache.level, keyCache.link = nil, nil, nil
    end
    return map, level, link
end

function D.Rating()
    local s = C_PlayerInfo and C_PlayerInfo.GetPlayerMythicPlusRatingSummary and C_PlayerInfo.GetPlayerMythicPlusRatingSummary("player")
    return type(s) == "table" and PlainNumber(s.currentSeasonScore) or 0
end
