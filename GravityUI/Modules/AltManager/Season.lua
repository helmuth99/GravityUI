-------------------------------------------------------------------------------
-- GravityUI - Alt Manager: season data
--
-- Derived at runtime wherever the client offers it:
--   * Mythic+ pool      C_ChallengeMode.GetMapTable() (last pool kept in the DB
--                       for the first seconds after login)
--   * dungeon names /   C_ChallengeMode.GetMapUIInfo; short names + teleport
--     teleports         spells from the Mythic+ module's dungeon table when it
--                       is loaded (one shared table), own fallback otherwise
--   * season crests     the newest complete crest family in the currency table
--                       (see DetectCrests); the Mistcrest IDs are only the
--                       seed / fallback
--   * raid encounters   C_WeeklyRewards.GetActivityEncounterInfo (Collect.lua)
--   * vault tracks      Enum.WeeklyRewardChestThresholdType
-- Static (no API): other season currencies (editable via custom IDs), Prey
-- hunt quest IDs (v1 list), delve bounty map item IDs (matched by name too).
-------------------------------------------------------------------------------
local _, GUI = ...
local AM = GUI:GetModule("AltManager")
if not AM then return end

local Num, Str = AM.Num, AM.Str

local S = {}
AM.Season = S

-------------------------------------------------------------------------------
-- Great Vault tracks
-------------------------------------------------------------------------------
local VT = Enum and Enum.WeeklyRewardChestThresholdType or {}
S.VAULT = {
    raid    = VT.Raid or 3,
    dungeon = VT.Activities or 1,
    world   = VT.World or 6,
}

-------------------------------------------------------------------------------
-- Raid difficulties (locale independent)
-------------------------------------------------------------------------------
local DIFF_KEY = {
    [14] = "normal", [15] = "heroic", [16] = "mythic", [17] = "lfr",
    [3] = "normal", [4] = "normal", [5] = "heroic", [6] = "heroic", [7] = "lfr",
    [151] = "lfr",     -- timewalking raid (LFR-like queue)
}
S.DIFF_ORDER = { "lfr", "normal", "heroic", "mythic" }
S.DIFF_LABEL = { lfr = "LFR", normal = "Normal", heroic = "Heroic", mythic = "Mythic" }
S.DIFF_SHORT = { lfr = "L", normal = "N", heroic = "H", mythic = "M" }

function S.DiffKey(difficultyID)
    difficultyID = Num(difficultyID)
    if not difficultyID then return nil end
    if DIFF_KEY[difficultyID] then return DIFF_KEY[difficultyID] end
    if GetDifficultyInfo then
        local name, _, isHeroic, isChallenge, displayHeroic, displayMythic = AM.Call(GetDifficultyInfo, difficultyID)
        if not name then return nil end
        if displayMythic or isChallenge then return "mythic" end
        if isHeroic or displayHeroic then return "heroic" end
        return "normal"
    end
    return nil
end

-------------------------------------------------------------------------------
-- Mythic+ dungeons
-------------------------------------------------------------------------------
-- teleports come from the Mythic+ module's dungeon table (MP.Dungeons is set
-- at load time, also while that module is disabled)
local function MPD()
    local mp = GUI:GetModule("MythicPlus")
    return mp and mp.Dungeons
end

local poolCache
function S:Pool()
    if poolCache then return poolCache end
    local out = {}
    if C_ChallengeMode and C_ChallengeMode.GetMapTable then
        local maps = AM.Call(C_ChallengeMode.GetMapTable)
        if type(maps) == "table" then
            for _, id in ipairs(maps) do
                id = Num(id)
                if id then out[#out + 1] = id end
            end
        end
    end
    local data = AM:Data()
    if #out > 0 then
        data.pool = out
    else
        -- not loaded yet: last known pool, not cached (asked again next time)
        local copy = {}
        for i, id in ipairs(data.pool or {}) do copy[i] = id end
        table.sort(copy, function(a, b) return S.DungeonName(a) < S.DungeonName(b) end)
        return copy
    end
    table.sort(out, function(a, b) return S.DungeonName(a) < S.DungeonName(b) end)
    poolCache = out
    return out
end

function S.MapInfo(mapID)
    if not (mapID and C_ChallengeMode and C_ChallengeMode.GetMapUIInfo) then return nil end
    local name, _, limit, texture = AM.Call(C_ChallengeMode.GetMapUIInfo, mapID)
    return Str(name), Num(limit), texture
end

function S.DungeonName(mapID)
    return (S.MapInfo(mapID)) or ("Dungeon " .. tostring(mapID))
end

function S.DungeonShort(mapID)
    local d = MPD()
    if d and d.Short then
        local ok, s = pcall(d.Short, mapID)
        if ok and type(s) == "string" and s ~= "?" then return s end
    end
    local name = S.MapInfo(mapID)
    if not name then return tostring(mapID) end
    if d and d.ShortFromName then
        local ok, s = pcall(d.ShortFromName, name)
        if ok and type(s) == "string" and s ~= "?" then return s end
    end
    local init = name:gsub("^The ", ""):gsub("[^%w%s%-]", ""):gsub("(%w)%w*[%s%-]*", "%1"):upper()
    if #init >= 2 and #init <= 5 then return init end
    return name:sub(1, 4):upper()
end

function S.DungeonIcon(mapID)
    local _, _, tex = S.MapInfo(mapID)
    return tex
end

function S.Teleport(mapID)
    local d = MPD()
    if d and d.Spell then
        local ok, sid = pcall(d.Spell, mapID)
        if ok and Num(sid) then return Num(sid) end
    end
    return nil
end

function S.KnowsSpell(spellID)
    if not spellID then return false end
    local d = MPD()
    if d and d.Known then
        local ok, v = pcall(d.Known, spellID)
        if ok then return v and true or false end
    end
    if IsPlayerSpell and AM.Bool(AM.Call(IsPlayerSpell, spellID)) then return true end
    if C_SpellBook and C_SpellBook.IsSpellKnown and AM.Bool(AM.Call(C_SpellBook.IsSpellKnown, spellID)) then return true end
    return false
end

-------------------------------------------------------------------------------
-- Currencies
-------------------------------------------------------------------------------
-- seed / fallback crest family (Adventurer..Myth): Midnight Mistcrests,
-- confirmed active in live data of 2026-12-06 (quantities and season caps)
S.CREST_SEED_MIST = { 3442, 3443, 3444, 3445, 3446 }
-- 12.2: Midnight Season 3 Prismcrests (CurrencyTypes 12.2.0.71601; the
-- hidden tracker twins 3597 / 3605 / 3599 / 3601 / 3603 are skipped)
S.CREST_SEED_PRISM = { 3596, 3604, 3598, 3600, 3602 }
S.CREST_SEED = GUI.is122 and S.CREST_SEED_PRISM or S.CREST_SEED_MIST
local TRACK_WORDS_EN = { "Adventurer", "Veteran", "Champion", "Hero", "Myth" }
S.CREST_TRACKS = TRACK_WORDS_EN
local SCAN_FROM, SCAN_TO = 3300, 4800

-- other season currencies (no API to derive them; custom IDs cover new ones)
S.EXTRA = {
    { id = 3028, kind = "delve" },      -- Restored Coffer Key
    { id = 3310, kind = "delve" },      -- Coffer Key Shards
    { id = 3356, kind = "delve" },      -- Untainted Mana-Crystals
    { id = 3465, kind = "catalyst" },   -- Venomblight Manaflux (catalyst charges)
    { id = 3509, kind = "spark" },      -- Tidal Spark Dust (crafting spark)
    { id = 3418, kind = "bonusroll" },  -- Nebulous Voidcore (bonus rolls)
}

function S.CurrencyInfo(id)
    if not (id and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo) then return nil end
    local info = AM.Call(C_CurrencyInfo.GetCurrencyInfo, id)
    if type(info) ~= "table" then return nil end
    local name = Str(info.name)
    if not name or name == "" then return nil end
    return info, name
end

local function CommonAffix(names, fromEnd)
    local first = names[1]
    local len = #first
    for i = 2, #names do len = math.min(len, #names[i]) end
    local n = 0
    for k = 1, len do
        local ch
        for i, s in ipairs(names) do
            local c = fromEnd and s:sub(-k, -k) or s:sub(k, k)
            if i == 1 then ch = c elseif c ~= ch then return n end
        end
        n = k
    end
    return n
end

-- tier words of the client locale, read off the seed family
-- ("Adventurer Mistcrest" ... "Myth Mistcrest" -> "Adventurer" ... "Myth")
local function TierWords()
    local names = {}
    for i, id in ipairs(S.CREST_SEED) do
        local _, name = S.CurrencyInfo(id)
        if not name then names = nil break end
        names[i] = name
    end
    if names then
        local pre, suf = CommonAffix(names, false), CommonAffix(names, true)
        if pre + suf > 0 then
            local words, seen = {}, {}
            for i, n in ipairs(names) do
                local w = n:sub(pre + 1, #n - suf):gsub("^[%s%-]+", ""):gsub("[%s%-]+$", "")
                if w == "" or seen[w] then words = nil break end
                seen[w] = true
                words[i] = w
            end
            if words then return words end
        end
    end
    local loc = GetLocale and GetLocale() or "enUS"
    if loc == "enUS" or loc == "enGB" then return TRACK_WORDS_EN end
    return nil
end

local function Plain(s, word)
    local a, b = s:find(word, 1, true)
    if not a then return nil end
    return s:sub(1, a - 1) .. "\1" .. s:sub(b + 1)
end

local function Active(id)
    local info = S.CurrencyInfo(id)
    if not info then return false end
    return AM.Bool(info.discovered) or (Num(info.quantity) or 0) > 0 or (Num(info.totalEarned) or 0) > 0
        or (Num(info.maxQuantity) or 0) > 0
end

-- All complete crest families of the currency table (cached per client build):
-- currencies whose names contain the five tier words and are otherwise equal.
-- Every tier has a visible currency and a hidden tracker twin of the same
-- name (season cap 0); the visible one wins, then the higher ID (the twin
-- is the lower ID for Mistcrests, the higher one for Dawn- / Prismcrests).
local FAMILIES_VERSION = 2
local function Families(words)
    local data = AM:Data()
    local build = select(2, GetBuildInfo()) or "?"
    local cache = data.crests
    if cache.build == build and cache.v == FAMILIES_VERSION and type(cache.families) == "table" then
        return cache.families
    end
    local fam = {}
    for id = SCAN_FROM, SCAN_TO do
        local info, name = S.CurrencyInfo(id)
        if name then
            local visible = (Num(info.maxQuantity) or 0) > 0
            for t, w in ipairs(words) do
                local key = Plain(name, w)
                if key then
                    local f = fam[key] or { vis = {} }
                    fam[key] = f
                    local cur = f[t]
                    if not cur or (visible and not f.vis[t]) or (visible == f.vis[t] and id > cur) then
                        f[t], f.vis[t] = id, visible
                    end
                end
            end
        end
    end
    local list = {}
    for _, f in pairs(fam) do
        if f[1] and f[2] and f[3] and f[4] and f[5] then
            local top = math.max(f[1], f[2], f[3], f[4], f[5])
            local settled = f.vis[1] and f.vis[2] and f.vis[3] and f.vis[4] and f.vis[5] or false
            list[#list + 1] = { f[1], f[2], f[3], f[4], f[5], top = top, settled = settled }
        end
    end
    table.sort(list, function(a, b) return a.top > b.top end)
    local out = {}
    for i, f in ipairs(list) do out[i] = { f[1], f[2], f[3], f[4], f[5] } end
    -- kept for the build only once the newest family shows its season caps
    -- (before a season starts both twins may answer 0: asked again next session)
    if list[1] and list[1].settled then
        cache.build, cache.families, cache.v = build, out, FAMILIES_VERSION
    end
    return out
end

-- The season's crest IDs (Adventurer, Veteran, Champion, Hero, Myth): the
-- newest family that is in use (discovered / earned / has a season cap).
-- A family that is already in the client but not live yet is skipped.
local crestCache, crestSource
function S:Crests()
    if crestCache then return crestCache, crestSource end
    local ids, source = nil, "fallback"
    local words = TierWords()
    if words then
        local ok, fams = pcall(Families, words)
        if ok and type(fams) == "table" then
            for _, f in ipairs(fams) do
                if Active(f[1]) or Active(f[2]) or Active(f[3]) or Active(f[4]) or Active(f[5]) then
                    ids, source = f, "detected"
                    break
                end
            end
            if not ids and fams[1] then
                -- nothing in use yet (fresh character): the seed when it still exists, else the newest
                local seedOK = S.CurrencyInfo(S.CREST_SEED[1]) ~= nil
                ids = seedOK and S.CREST_SEED or fams[1]
                source = seedOK and "fallback" or "detected"
            end
        end
    end
    crestCache = ids or S.CREST_SEED
    crestSource = source
    return crestCache, crestSource
end

-- common name part of the crest family ("Mistcrest") for labels
function S:CrestFamilyName()
    local ids = self:Crests()
    local names = {}
    for i, id in ipairs(ids) do
        local _, n = S.CurrencyInfo(id)
        if not n then return nil end
        names[i] = n
    end
    local suf = CommonAffix(names, true)
    local name = names[1]:sub(#names[1] - suf + 1):gsub("^[%s%-]+", "")
    if name ~= "" then return name end
    return nil
end

-- tracked list: crests, extra season currencies, custom IDs (valid ones only)
local trackedCache
function S:Tracked()
    if trackedCache then return trackedCache end
    local out, seen = {}, {}
    local function Add(id, kind, tier)
        id = Num(id)
        if not id or seen[id] then return end
        local info, name = S.CurrencyInfo(id)
        if not info then return end
        seen[id] = true
        out[#out + 1] = {
            id = id, kind = kind, tier = tier, name = name,
            icon = Num(info.iconFileID) or 134400, quality = Num(info.quality) or 1,
        }
    end
    local crests = self:Crests()
    for t, id in ipairs(crests) do Add(id, "crest", t) end
    for _, e in ipairs(S.EXTRA) do Add(e.id, e.kind) end
    for _, id in ipairs(AM:Data().customCurrencies or {}) do Add(id, "custom") end
    trackedCache = out
    return out
end

function S:Invalidate(all)
    trackedCache = nil
    poolCache = nil
    if all then crestCache = nil end
end

-------------------------------------------------------------------------------
-- Prey hunts (Midnight): weekly hunt quests per difficulty (v1 list). Quests
-- learned at turn-in (C_QuestLog.GetActivePreyQuest) count as well.
-------------------------------------------------------------------------------
S.PREY_KEYS = { "normal", "hard", "nightmare" }
S.PREY_LABEL = { normal = "Normal", hard = "Hard", nightmare = "Nightmare" }
S.PREY_QUESTS = {}
do
    local function Range(from, to, step, diff)
        for id = from, to, step do S.PREY_QUESTS[id] = diff end
    end
    Range(91095, 91124, 1, "normal")
    Range(91210, 91240, 2, "hard")
    Range(91242, 91255, 1, "hard")
    Range(91211, 91241, 2, "nightmare")
    Range(91256, 91269, 1, "nightmare")
end

function S.ActivePreyQuest()
    local QL = C_QuestLog
    if not (QL and QL.GetActivePreyQuest) then return nil end
    local id = Num(AM.Call(QL.GetActivePreyQuest))
    if id and id > 0 then return id end
    return nil
end

-------------------------------------------------------------------------------
-- Delves
-------------------------------------------------------------------------------
-- Trovehunter's Bounty (v1 IDs). Newer seasons reuse the name, so bag items
-- with the same (localized) name count too.
S.BOUNTY_ITEMS = { [228942] = true, [233116] = true }
local bountyNames
local bountyCache = {}   -- itemID -> is a bounty map (once all names are known)
function S.IsBountyMap(itemID)
    itemID = Num(itemID)
    if not itemID then return false end
    if S.BOUNTY_ITEMS[itemID] then return true end
    if not (C_Item and C_Item.GetItemNameByID) then return false end
    if not bountyNames then
        local names, missing = {}, false
        for id in pairs(S.BOUNTY_ITEMS) do
            local n = Str(AM.Call(C_Item.GetItemNameByID, id))
            if n then names[n] = true else
                missing = true
                if C_Item.RequestLoadItemDataByID then AM.Call(C_Item.RequestLoadItemDataByID, id) end
            end
        end
        if not next(names) then return false end
        if not missing then bountyNames = names end
        local n = Str(AM.Call(C_Item.GetItemNameByID, itemID))
        return n and names[n] or false
    end
    local cached = bountyCache[itemID]
    if cached ~= nil then return cached end
    local n = Str(AM.Call(C_Item.GetItemNameByID, itemID))
    if not n then return false end          -- name not loaded yet: ask again next time
    cached = bountyNames[n] or false
    bountyCache[itemID] = cached
    return cached
end

-- active delve companion: name, level (nil when the API is missing)
function S.Companion()
    local D, G = C_DelvesUI, C_GossipInfo
    if not (D and G and D.GetFactionForCompanion) then return nil end
    local companionID
    if D.GetCompanionInfoForActivePlayer then
        local info = AM.Call(D.GetCompanionInfoForActivePlayer)
        companionID = type(info) == "table" and Num(info.companionID or info.id) or Num(info)
    end
    local factionID = Num(AM.Call(D.GetFactionForCompanion, companionID))
    if not factionID or factionID == 0 then return nil end
    local level, name
    if G.GetFriendshipReputationRanks then
        local ranks = AM.Call(G.GetFriendshipReputationRanks, factionID)
        level = type(ranks) == "table" and Num(ranks.currentLevel) or nil
    end
    if G.GetFriendshipReputation then
        local rep = AM.Call(G.GetFriendshipReputation, factionID)
        if type(rep) == "table" then name = Str(rep.name) end
    end
    if not level then return nil end
    return name, level
end
