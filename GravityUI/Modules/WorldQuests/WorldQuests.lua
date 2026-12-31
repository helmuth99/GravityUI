-------------------------------------------------------------------------------
-- GravityUI - World Quests (module)
--
-- Own replacement for "World Quest Tab": a list of the world quests of the
-- map shown in the world map, docked outside the map (Panel.lua), optional
-- reward icons on Blizzard's world quest pins (Pins.lua).
--
--   Zone map       the world quests of that zone (and its sub-zones)
--   Continent map  the world quests of every zone of the continent
--   World / other  hint only (no list)
--
-- Data: C_TaskQuest.GetQuestsOnMap per zone (C_Map.GetMapChildrenInfo on
-- continents), C_QuestLog.IsWorldQuest, title / faction / tag / time left.
-- Rewards load lazily: HaveQuestRewardData false -> RequestPreloadRewardData
-- (once per quest every 10 s); QUEST_LOG_UPDATE / QUEST_DATA_LOAD_RESULT bring
-- the data, the list then refreshes (coalesced, at most every 0.5 s). Rewards
-- are read once per quest and cached for the session.
--
-- Taint rules (the world map is sensitive):
--   * only own frames: panel + toggle tab are children of WorldMapFrame,
--     placed with SetPoint; nothing of QuestMapFrame / the map tabs is touched
--   * no fields on Blizzard frames / pins (pin overlays: weak tables)
--   * map hooks: HookScript OnShow / OnHide, hooksecurefunc OnMapChanged and
--     the world quest data provider's RefreshAllData - nothing is replaced
--   * WorldMapFrame:SetMapID (zoom to the quest's zone on click) only out of
--     combat; the map resets itself (secure) on every open
-- Events and the 30 s time refresh only run while the map is open (the
-- shared ticker only while the list itself is open). Retail only: WoW Forever
-- has (almost) no world quests - the module is off there.
-------------------------------------------------------------------------------
local _, GUI = ...

local M = GUI:NewModule("WorldQuests", {
    retailOnly = true,     -- (WoW Forever: hardly any world quests)
    label = "World Quests",
    desc  = "World quest list docked to the world map: rewards, time left, sorting, filters, reward totals and reward icons on the map pins.",
    key   = "worldquests",
    order = 46,
    enabledByDefault = false,
    liveToggle = true,
    defaults = {
        open        = false,         -- list open (toggle tab at the map; folded at first)
        side        = "RIGHT",       -- RIGHT | LEFT of the map
        width       = 300,
        fontSize    = 12,
        sort        = "time",        -- time | reward | zone | name
        filters     = { gear = true, gold = true, currency = true, rep = true, other = true },
        watchedFaction = false,      -- only quests for the watched faction
        search      = "",
        groupZones  = true,          -- continent maps: zone headers
        showZone    = true,          -- continent maps without headers: zone name after the title
        totals      = true,          -- reward totals below the list
        secondary   = true,          -- small icons of further rewards
        timeColors  = true,          -- red < 1 h, orange < 4 h
        zoomOnClick = true,          -- left click: map to the quest's zone (out of combat)
        pinIcons    = true,          -- reward icon on the map pins
        pinScale    = 1,
        pinAmount   = false,         -- amount below the pin
        pinHighlight = true,         -- list hover highlights the pin
        continentPins = true,        -- own pins for the world quests on continent maps
        pinFilters  = true,          -- continent pins follow the list filters
    },
})

local issecret = issecretvalue or function() return false end
local type, pairs, ipairs, pcall, wipe, tostring = type, pairs, ipairs, pcall, wipe, tostring
local floor = math.floor
local GetTime = GetTime

local function Plain(v)
    if v ~= nil and issecret(v) then return nil end
    return v
end
local function Num(v)
    v = Plain(v)
    if type(v) == "number" then return v end
    return nil
end
local function Str(v)
    v = Plain(v)
    if type(v) == "string" and v ~= "" then return v end
    return nil
end
local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g end
    return nil
end
M.Plain, M.Num, M.Str, M.Call = Plain, Num, Str, Call

function M:DB() return GUI.db.profile.worldquests end

local MAPTYPE = (Enum and Enum.UIMapType) or {}
local CONTINENT = MAPTYPE.Continent or 2
local ZONE = MAPTYPE.Zone or 3
local TICK_KEY = "worldquests:time"

-------------------------------------------------------------------------------
-- Reward categories
--   cat     gear | item | currency | rep | gold | xp | honor | spell
--   filter  gear | gold | currency | rep | other  (DB filters)
--   rank    main reward / sort order
-------------------------------------------------------------------------------
M.RANK = { gear = 1, item = 2, currency = 3, gold = 4, rep = 5, xp = 6, honor = 7, spell = 8 }
M.FILTER_OF = { gear = "gear", item = "other", currency = "currency", rep = "rep", gold = "gold",
                xp = "other", honor = "other", spell = "other" }
M.FILTERS = {
    { key = "gear",     label = "Gear" },
    { key = "gold",     label = "Gold" },
    { key = "currency", label = "Currencies" },
    { key = "rep",      label = "Reputation" },
    { key = "other",    label = "Other rewards" },
}
M.SORTS = {
    { key = "time",   label = "Time left" },
    { key = "reward", label = "Reward" },
    { key = "zone",   label = "Zone" },
    { key = "name",   label = "Name" },
}
M.GOLD_ICON  = 133784                                        -- INV_Misc_Coin_01
M.XP_ICON    = 894556
M.HONOR_ICON = 1455894
M.REP_ICON   = "Interface\\Icons\\Achievement_Reputation_01"
M.WAIT_ICON  = "Interface\\Icons\\INV_Misc_QuestionMark"

-------------------------------------------------------------------------------
-- Formatting
-------------------------------------------------------------------------------
function M.FormatTime(m)
    if not m then return "" end
    if m < 1 then return GUI:Tr("<1m") end
    if m >= 1440 then
        local d, h = floor(m / 1440), floor((m % 1440) / 60)
        if h > 0 then return GUI:Tr("%dd %dh"):format(d, h) end
        return GUI:Tr("%dd"):format(d)
    end
    if m >= 60 then
        local h, mm = floor(m / 60), m % 60
        if mm > 0 then return GUI:Tr("%dh %dm"):format(h, mm) end
        return GUI:Tr("%dh"):format(h)
    end
    return GUI:Tr("%dm"):format(m)
end

-- red < 1 h, orange < 4 h, else nil (caller's default color)
function M.TimeColor(m)
    if not m then return nil end
    if m < 60 then return 1, 0.27, 0.27 end
    if m < 240 then return 1, 0.6, 0.15 end
    return nil
end

function M.Abbrev(n)
    if not n then return "" end
    if n >= 1000000 then return ("%.1fM"):format(n / 1000000) end
    if n >= 100000 then return ("%dk"):format(floor(n / 1000)) end
    if n >= 10000 then return ("%.1fk"):format(n / 1000) end
    return tostring(floor(n))
end

function M.FormatGold(copper)
    if not copper or copper <= 0 then return "" end
    local g = floor(copper / 10000)
    if g >= 10000 then return ("%dk"):format(floor(g / 1000)) .. "g" end
    if g >= 1000 then return ("%.1fk"):format(g / 1000) .. "g" end
    if g >= 1 then return g .. "g" end
    local s = floor(copper / 100) % 100
    if s >= 1 then return s .. "s" end
    return (copper % 100) .. "c"
end

-- amount text of one reward
function M.AmountText(r)
    if not r then return "" end
    if r.cat == "gold" then return M.FormatGold(r.amount) end
    if r.cat == "gear" then return (r.amount and r.amount > 0) and tostring(r.amount) or "" end
    if r.cat == "item" or r.cat == "spell" then
        return (r.amount and r.amount > 1) and tostring(r.amount) or ""
    end
    return M.Abbrev(r.amount)
end

-- color of a reward's amount / name
function M.RewardColor(r)
    if not r then return 1, 1, 1 end
    if r.cat == "gold" then return 1, 0.82, 0 end
    if r.cat == "rep" then return 0.45, 0.8, 1 end
    if r.cat == "xp" then return 0.75, 0.55, 1 end
    if r.cat == "honor" then return 1, 0.45, 0.3 end
    local q = r.quality
    if q and C_Item and C_Item.GetItemQualityColor then
        local cr, cg, cb = Call(C_Item.GetItemQualityColor, q)
        if Num(cr) and Num(cg) and Num(cb) then return cr, cg, cb end
    end
    return 1, 1, 1
end

-------------------------------------------------------------------------------
-- Maps
-------------------------------------------------------------------------------
local mapInfo = {}      -- [mapID] = { name, type, parent } | false

local function MapInfo(id)
    if not id then return nil end
    local c = mapInfo[id]
    if c == nil then
        local info = Call(C_Map.GetMapInfo, id)
        if type(info) == "table" then
            c = { name = Str(info.name), type = Num(info.mapType), parent = Num(info.parentMapID) }
        else
            c = false
        end
        mapInfo[id] = c
    end
    return c or nil
end

function M.MapName(id)
    local i = MapInfo(id)
    return i and i.name or ""
end

-- innermost zone of a map (walks up micro / dungeon maps), nil above zones
local zoneOf = {}
local function ZoneOf(id)
    if not id then return nil end
    local c = zoneOf[id]
    if c ~= nil then return c or nil end
    local cur, res = id, false
    for _ = 1, 12 do
        local i = MapInfo(cur)
        if not (i and i.type) then break end
        if i.type == ZONE then res = cur break end
        if i.type < ZONE then break end
        cur = i.parent
        if not cur or cur <= 0 then break end
    end
    zoneOf[id] = res
    return res or nil
end
M.ZoneOf = ZoneOf

-- is map `id` the map `anc` or below it
local function Inside(id, anc)
    local cur = id
    for _ = 1, 12 do
        if not cur or cur <= 0 then return false end
        if cur == anc then return true end
        local i = MapInfo(cur)
        if not i or (i.type and i.type < ZONE) then return false end
        cur = i.parent
    end
    return false
end

-------------------------------------------------------------------------------
-- Quest entries (cached for the session)
-------------------------------------------------------------------------------
local entries, nEntries = {}, 0
local requested = {}          -- [questID] = GetTime() of the last preload request
M.entries = entries
M.stamp = 0                   -- raised whenever rewards of a quest were read
M.list = {}                   -- entries of the map shown
M.view = {}                   -- rows for the panel: { entry = e } | { header = true, ... }
M.collapsed = {}              -- [zoneMapID] = true (this session)
M.totals = { gold = 0, gear = 0, currencies = {}, reps = {}, count = 0, total = 0 }
M.mode = "none"

local function NewEntry(q)
    local e = entries[q]
    if e then return e end
    if nEntries >= 600 then           -- (long sessions: start over)
        wipe(entries)
        nEntries = 0
    end
    e = { questID = q, rewards = {}, cats = {}, reps = {} }
    entries[q] = e
    nEntries = nEntries + 1
    return e
end

function M:GetEntry(q)
    if not q then return nil end
    local e = entries[q]
    if not e then
        e = NewEntry(q)
        self:UpdateInfo(e)
    elseif not e.haveRewards then
        self:LoadRewards(e)
    end
    return e
end

-- item level from the tooltip data (upgrades / scaling), else the API value
local function TooltipItemLevel(index, q)
    local TI = C_TooltipInfo
    local lineType = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.ItemLevel
    if not (TI and TI.GetQuestLogItem and lineType) then return nil end
    local data = Call(TI.GetQuestLogItem, "reward", index, q)
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    for _, line in ipairs(data.lines) do
        if type(line) == "table" and Num(line.type) == lineType then
            local v = Num(line.itemLevel)
            if v and v > 0 then return v end
        end
    end
    return nil
end

local function IsGear(itemID)
    if not (C_Item and C_Item.GetItemInfoInstant) then return false end
    local _, _, _, _, _, classID = Call(C_Item.GetItemInfoInstant, itemID)
    classID = Num(classID)
    local IC = Enum and Enum.ItemClass
    if not (classID and IC) then return false end
    return classID == IC.Weapon or classID == IC.Armor
end

local function AddReward(e, r)
    e.rewards[#e.rewards + 1] = r
    e.cats[M.FILTER_OF[r.cat] or "other"] = true
end

function M:LoadRewards(e)
    local q = e.questID
    if Plain(Call(HaveQuestRewardData, q)) ~= true then
        local now = GetTime()
        if not requested[q] or now - requested[q] > 10 then
            requested[q] = now
            if C_TaskQuest and C_TaskQuest.RequestPreloadRewardData then
                Call(C_TaskQuest.RequestPreloadRewardData, q)
            end
        end
        e.haveRewards = false
        return false
    end
    wipe(e.rewards)
    wipe(e.cats)
    wipe(e.reps)

    -- items
    local n = Num(Call(GetNumQuestLogRewards, q)) or 0
    for i = 1, n do
        local name, tex, count, quality, _, itemID, ilvl = Call(GetQuestLogRewardInfo, i, q)
        itemID = Num(itemID)
        if itemID then
            local gear = IsGear(itemID)
            local amount
            if gear then
                amount = TooltipItemLevel(i, q) or Num(ilvl) or 0
            else
                amount = Num(count) or 1
            end
            AddReward(e, { cat = gear and "gear" or "item", icon = Plain(tex), amount = amount, name = Str(name),
                           quality = Num(quality), id = itemID, index = i })
        end
    end

    -- currencies (reputation currencies count as reputation)
    local CI = C_CurrencyInfo
    local cur = Call(C_QuestLog.GetQuestRewardCurrencies, q)
    if type(cur) == "table" then
        for _, c in ipairs(cur) do
            local id = Num(c.currencyID)
            local amt = Num(c.totalRewardAmount) or Num(c.baseRewardAmount) or 0
            if id and amt > 0 then
                local name, icon, quality = Str(c.name), Plain(c.texture), Num(c.quality)
                local cont = CI and CI.GetCurrencyContainerInfo and Call(CI.GetCurrencyContainerInfo, id, amt)
                if type(cont) == "table" then
                    name = Str(cont.name) or name
                    icon = Plain(cont.icon) or icon
                    quality = Num(cont.quality) or quality
                end
                local faction = CI and CI.GetFactionGrantedByCurrency and Num(Call(CI.GetFactionGrantedByCurrency, id))
                if faction then e.reps[faction] = true end
                AddReward(e, { cat = faction and "rep" or "currency", icon = icon, amount = amt, name = name,
                               quality = quality, id = id, faction = faction })
            end
        end
    end

    -- renown / reputation rewards (not already given as a currency)
    local reps = C_QuestLog.GetQuestLogMajorFactionReputationRewards
        and Call(C_QuestLog.GetQuestLogMajorFactionReputationRewards, q)
    if type(reps) == "table" then
        for _, r in ipairs(reps) do
            local fid, amt = Num(r.factionID), Num(r.rewardAmount)
            if fid and amt and amt > 0 and not e.reps[fid] then
                e.reps[fid] = true
                local fd = C_Reputation and C_Reputation.GetFactionDataByID and Call(C_Reputation.GetFactionDataByID, fid)
                AddReward(e, { cat = "rep", icon = M.REP_ICON, amount = amt, name = type(fd) == "table" and Str(fd.name) or nil,
                               id = fid, faction = fid })
            end
        end
    end

    -- gold, experience, honor, spells
    local money = Num(Call(GetQuestLogRewardMoney, q))
    if money and money > 0 then
        AddReward(e, { cat = "gold", icon = M.GOLD_ICON, amount = money, name = GUI:Tr("Gold") })
    end
    local xp = Num(Call(GetQuestLogRewardXP, q))
    if xp and xp > 0 then
        AddReward(e, { cat = "xp", icon = M.XP_ICON, amount = xp, name = GUI:Tr("Experience") })
    end
    local honor = Num(Call(GetQuestLogRewardHonor, q))
    if honor and honor > 0 then
        AddReward(e, { cat = "honor", icon = M.HONOR_ICON, amount = honor, name = Str(rawget(_G, "HONOR")) or "Honor" })
    end
    local QIS = C_QuestInfoSystem
    if QIS and QIS.GetQuestRewardSpells then
        local spells = Call(QIS.GetQuestRewardSpells, q)
        if type(spells) == "table" then
            for _, sid in ipairs(spells) do
                sid = Num(sid)
                if sid and C_Spell then
                    AddReward(e, { cat = "spell", icon = Plain(Call(C_Spell.GetSpellTexture, sid)), amount = 1,
                                   name = Str(Call(C_Spell.GetSpellName, sid)), id = sid })
                end
            end
        end
    end

    -- main reward: best rank; currencies by quality, then amount
    local main
    for _, r in ipairs(e.rewards) do
        if not main then
            main = r
        else
            local ra, rb = M.RANK[r.cat] or 99, M.RANK[main.cat] or 99
            if ra < rb or (ra == rb and ((r.quality or 0) > (main.quality or 0)
                or ((r.quality or 0) == (main.quality or 0) and (r.amount or 0) > (main.amount or 0)))) then
                main = r
            end
        end
    end
    e.main = main
    if #e.rewards == 0 then e.cats.other = true end
    e.firstRep = C_QuestLog.QuestContainsFirstTimeRepBonusForPlayer
        and Plain(Call(C_QuestLog.QuestContainsFirstTimeRepBonusForPlayer, q)) == true or false
    e.haveRewards = true
    M.stamp = M.stamp + 1
    e.stamp = M.stamp
    return true
end

function M:UpdateInfo(e)
    local q = e.questID
    local title, factionID = Call(C_TaskQuest.GetQuestInfoByQuestID, q)
    title = Str(title) or Str(Call(C_QuestLog.GetTitleForQuestID, q))
    if title then
        e.title = title
    else
        e.title = e.title or ("#" .. q)
        if C_QuestLog.RequestLoadQuestByID then Call(C_QuestLog.RequestLoadQuestByID, q) end
    end
    e.factionID = Num(factionID)
    local tag = Call(C_QuestLog.GetQuestTagInfo, q)
    if type(tag) == "table" then
        e.wqType = Num(tag.worldQuestType)
        e.quality = Num(tag.quality)
        e.elite = Plain(tag.isElite) == true
        e.tradeskill = Num(tag.tradeskillLineID)
        e.tagName = Str(tag.tagName)
    end
    e.minutes = Num(Call(C_TaskQuest.GetQuestTimeLeftMinutes, q))
    if not e.haveRewards then self:LoadRewards(e) end
end

-------------------------------------------------------------------------------
-- Collect the world quests of the map shown
-------------------------------------------------------------------------------
local seen = {}

function M:AddFrom(queryMap, zone)
    local pois = Call(C_TaskQuest.GetQuestsOnMap, queryMap)
    if type(pois) ~= "table" then return end
    for _, poi in ipairs(pois) do
        local q = type(poi) == "table" and Num(poi.questID)
        if q and not seen[q] then
            local pm = Num(poi.mapID) or queryMap
            if (not zone or Inside(pm, zone)) and Plain(Call(C_QuestLog.IsWorldQuest, q)) == true then
                seen[q] = true
                local e = NewEntry(q)
                e.mapID = pm
                e.zone = ZoneOf(pm) or pm
                e.zoneName = M.MapName(e.zone)
                e.qmap, e.qx, e.qy = queryMap, Num(poi.x), Num(poi.y)
                self:UpdateInfo(e)
                if not e.haveRewards then self.pending = self.pending + 1 end
                self.list[#self.list + 1] = e
            end
        end
    end
end

function M:CollectContinent(mapID)
    self.mode = "continent"
    local children = Call(C_Map.GetMapChildrenInfo, mapID, ZONE, true)
    if type(children) == "table" then
        for _, z in ipairs(children) do
            local zid = type(z) == "table" and Num(z.mapID)
            if zid then self:AddFrom(zid, zid) end
        end
    end
end

-- M.shownMapID: set when the list shows a map above the one in the world
-- map (city / micro / dungeon map without world quests of its own)
function M:Collect()
    local map = rawget(_G, "WorldMapFrame")
    local mapID = map and Num(Call(map.GetMapID, map))
    wipe(self.list)
    wipe(seen)
    self.mapID = mapID
    self.shownMapID = nil
    self.pending = 0
    local info = MapInfo(mapID)
    local mt = info and info.type
    if not mt then
        self.mode = "none"
        return
    end
    if mt == CONTINENT then
        self:CollectContinent(mapID)
    elseif mt >= ZONE then
        self.mode = "zone"
        local zone = ZoneOf(mapID)
        local cur = zone or mapID
        self:AddFrom(cur, zone)
        -- nothing here: walk up (parent zone, at most up to the continent)
        local shown
        for _ = 1, 8 do
            if #self.list > 0 then break end
            local ci = MapInfo(cur)
            local parent = ci and ci.parent
            local pi = MapInfo(parent)
            if not (pi and pi.type) or pi.type < CONTINENT then break end
            if pi.type == CONTINENT then
                self:CollectContinent(parent)
                shown = parent
                break
            end
            cur = ZoneOf(parent) or parent
            self:AddFrom(cur, ZoneOf(parent))
            shown = cur
        end
        if shown and #self.list > 0 then
            self.shownMapID = shown
        elseif zone and zone ~= mapID and #self.list > 0 then
            self.shownMapID = zone          -- micro / dungeon map: its zone
        else
            self.mode = "zone"
        end
    else
        self.mode = "world"
    end
end

-------------------------------------------------------------------------------
-- Filter / sort / group / totals -> M.view
-------------------------------------------------------------------------------
function M:WatchedFaction()
    local RP = C_Reputation
    if not (RP and RP.GetWatchedFactionData) then return nil end
    local d = Call(RP.GetWatchedFactionData)
    local id = type(d) == "table" and Num(d.factionID)
    if id and id > 0 then return id, type(d) == "table" and Str(d.name) or nil end
    return nil
end

local function Matches(e, needle)
    if not needle then return true end
    if e.title and GUI:Lower(e.title):find(needle, 1, true) then return true end
    if e.zoneName and GUI:Lower(e.zoneName):find(needle, 1, true) then return true end
    for _, r in ipairs(e.rewards) do
        if r.name and GUI:Lower(r.name):find(needle, 1, true) then return true end
    end
    return false
end

local function PassFilters(e, f, watched, needle)
    if e.haveRewards then
        local ok = false
        for cat in pairs(e.cats) do
            if f[cat] ~= false then ok = true break end
        end
        if not ok then return false end
    end
    if watched and not (e.factionID == watched or e.reps[watched]
        or Plain(Call(C_QuestLog.DoesQuestAwardReputationWithFaction, e.questID, watched)) == true) then
        return false
    end
    return Matches(e, needle)
end

local function ByName(a, b)
    local ta, tb = a.title or "", b.title or ""
    if ta ~= tb then return ta < tb end
    return a.questID < b.questID
end
local function ByTime(a, b)
    local ma, mb = a.minutes or 1e9, b.minutes or 1e9
    if ma ~= mb then return ma < mb end
    return ByName(a, b)
end
local function ByReward(a, b)
    local ra = a.main and M.RANK[a.main.cat] or 99
    local rb = b.main and M.RANK[b.main.cat] or 99
    if ra ~= rb then return ra < rb end
    local x, y = a.main, b.main
    if x and y then
        if (x.cat == "currency" or x.cat == "rep" or x.cat == "item") and x.id ~= y.id then
            return (x.id or 0) < (y.id or 0)
        end
        local va, vb = x.amount or 0, y.amount or 0
        if va ~= vb then return va > vb end
    end
    return ByTime(a, b)
end
local function ByZone(a, b)
    local za, zb = a.zoneName or "", b.zoneName or ""
    if za ~= zb then return za < zb end
    return ByTime(a, b)
end
local SORTERS = { time = ByTime, reward = ByReward, zone = ByZone, name = ByName }

local shown, zones, groups = {}, {}, {}
local rowPool = {}            -- row tables of M.view, reused

local function ViewRow(i)
    local r = rowPool[i]
    if not r then
        r = {}
        rowPool[i] = r
    end
    wipe(r)
    return r
end

function M:IsGrouped()
    return self.mode == "continent" and self:DB().groupZones and true or false
end

function M:BuildView()
    local db = self:DB()
    local f = db.filters or {}
    local watched = db.watchedFaction and self:WatchedFaction() or nil
    local needle = db.search and db.search:match("^%s*(.-)%s*$") or ""
    needle = needle ~= "" and GUI:Lower(needle) or nil

    wipe(shown)
    local tot = self.totals
    tot.gold, tot.gear, tot.count, tot.total, tot.loading = 0, 0, 0, #self.list, 0
    tot.gearIcon = nil
    wipe(tot.currencies)
    wipe(tot.reps)
    for _, e in ipairs(self.list) do
        if PassFilters(e, f, watched, needle) then
            shown[#shown + 1] = e
            tot.count = tot.count + 1
            if not e.haveRewards then tot.loading = tot.loading + 1 end
            for _, r in ipairs(e.rewards) do
                if r.cat == "gold" then
                    tot.gold = tot.gold + (r.amount or 0)
                elseif r.cat == "gear" then
                    tot.gear = tot.gear + 1
                    tot.gearIcon = tot.gearIcon or r.icon
                elseif (r.cat == "currency" or r.cat == "rep") and r.id then
                    local list = r.cat == "rep" and tot.reps or tot.currencies
                    local key = r.faction or r.id
                    local c = list[key]
                    if not c then
                        c = { icon = r.icon, name = r.name, amount = 0, quality = r.quality }
                        list[key] = c
                    end
                    c.amount = c.amount + (r.amount or 0)
                end
            end
        end
    end
    tot.watchedMissing = db.watchedFaction and not watched or false

    local sorter = SORTERS[db.sort] or ByTime
    table.sort(shown, sorter)
    self.filtered = shown            -- (continent pins: the filtered list)

    local view = self.view
    for i = #view, 1, -1 do view[i] = nil end
    if self:IsGrouped() then
        wipe(zones)
        wipe(groups)
        for _, e in ipairs(shown) do
            local z = e.zone or 0
            local g = groups[z]
            if not g then
                g = {}
                groups[z] = g
                zones[#zones + 1] = z
            end
            g[#g + 1] = e
        end
        table.sort(zones, function(a, b)
            local na, nb = M.MapName(a), M.MapName(b)
            if na ~= nb then return na < nb end
            return a < b
        end)
        local n = 0
        for _, z in ipairs(zones) do
            n = n + 1
            local h = ViewRow(n)
            h.header, h.zone, h.name, h.count = true, z, M.MapName(z), #groups[z]
            h.collapsed = self.collapsed[z] and true or false
            view[n] = h
            if not h.collapsed then
                for _, e in ipairs(groups[z]) do
                    n = n + 1
                    local r = ViewRow(n)
                    r.entry = e
                    view[n] = r
                end
            end
        end
    else
        for i, e in ipairs(shown) do
            local r = ViewRow(i)
            r.entry = e
            view[i] = r
        end
    end
end

-------------------------------------------------------------------------------
-- Actions (list clicks / menu)
-------------------------------------------------------------------------------
function M:IsSuperTracked(q)
    return C_SuperTrack and Num(Call(C_SuperTrack.GetSuperTrackedQuestID)) == q or false
end

function M:WatchType(q)
    return Num(Call(C_QuestLog.GetQuestWatchType, q))
end

function M:SuperTrack(e, on)
    if not (C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID) then return end
    if on == false then
        Call(C_SuperTrack.SetSuperTrackedQuestID, 0)
        return
    end
    local WT = Enum and Enum.QuestWatchType
    if not self:WatchType(e.questID) and WT then
        Call(C_QuestLog.AddWorldQuestWatch, e.questID, WT.Automatic)
    end
    Call(C_SuperTrack.SetSuperTrackedQuestID, e.questID)
end

function M:ToggleWatch(e)
    local WT = Enum and Enum.QuestWatchType
    if not WT then return end
    if self:WatchType(e.questID) == WT.Manual then
        Call(C_QuestLog.RemoveWorldQuestWatch, e.questID)
    else
        Call(C_QuestLog.AddWorldQuestWatch, e.questID, WT.Manual)
    end
end

-- map to the quest's zone (own call of SetMapID: never in combat)
function M:ShowOnMap(e)
    local map = rawget(_G, "WorldMapFrame")
    if not (map and map:IsShown() and e.mapID) then return false end
    if InCombatLockdown() then
        if self.SetStatus then self:SetStatus(GUI:Tr("The map can't be changed in combat.")) end
        return false
    end
    if Num(Call(map.GetMapID, map)) ~= e.mapID then
        local ok = pcall(map.SetMapID, map, e.mapID)
        return ok
    end
    return true
end

-- quest position: on its own map (C_TaskQuest.GetQuestLocation), else the
-- position on the map it was found on
function M:QuestPosition(e)
    if e.mapID then
        local x, y = Call(C_TaskQuest.GetQuestLocation, e.questID, e.mapID)
        x, y = Num(x), Num(y)
        if x and y and x > 0 and y > 0 then return e.mapID, x, y end
    end
    if e.qmap and e.qx and e.qy and e.qx > 0 and e.qy > 0 then return e.qmap, e.qx, e.qy end
    return nil
end

-- Blizzard map pin (through the Waypoint Arrow extra when it exists, so the
-- chat line and the arrow behave like /way)
function M:SetMapPin(e)
    local mapID, x, y = self:QuestPosition(e)
    if not mapID then
        GUI:Print(GUI:Tr("The position of this quest is not known."))
        return
    end
    local EX = GUI:GetModule("Extras")
    local WP = EX and EX.GetExtra and EX:GetExtra("waypoint")
    if WP and WP.SetPin then
        WP:SetPin(mapID, x, y, e.title)
        return
    end
    if not (C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return end
    if C_Map.CanSetUserWaypointOnMap and not Call(C_Map.CanSetUserWaypointOnMap, mapID) then
        GUI:Print(GUI:Tr("The position of this quest is not known."))
        return
    end
    local point = UiMapPoint.CreateFromCoordinates(mapID, x, y)
    if not point or not pcall(C_Map.SetUserWaypoint, point) then return end
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        Call(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
end

-- shift-click with an open chat input: quest link instead of watching
function M:TryChatLink(e)
    local CFU = rawget(_G, "ChatFrameUtil")
    if CFU and CFU.TryInsertQuestLinkForQuestID then
        return Call(CFU.TryInsertQuestLinkForQuestID, e.questID) == true
    end
    return false
end

-------------------------------------------------------------------------------
-- Refresh pipeline (only while the map is open)
-------------------------------------------------------------------------------
function M:Active()
    local map = rawget(_G, "WorldMapFrame")
    return self:IsEnabled() and map and map:IsShown() and true or false
end

function M:Refresh()
    self.refreshQueued = false
    if not self:Active() then return end
    -- the list only while it is open or the continent pins need it (the pin
    -- icons on zone maps read their quests themselves)
    local open = self:DB().open
    local cont = self.ContinentPinsWanted and self:ContinentPinsWanted()
    if open or cont then
        self:Collect()
        self:BuildView()
        if open and self.Render then self:Render() end
    end
    if self.UpdatePins then self:UpdatePins() end
    if self.UpdateContinentPins then self:UpdateContinentPins() end
end

function M:RequestRefresh(delay)
    if self.refreshQueued then return end
    self.refreshQueued = true
    C_Timer.After(delay or 0.5, function()
        if M.refreshQueued then M:Refresh() end
    end)
end

-- filters / sort / search changed: no new data needed
function M:RequestView()
    if not self:Active() then return end
    local open = self:DB().open
    local cont = self.ContinentPinsWanted and self:ContinentPinsWanted()
    if not (open or cont) then return end
    self:BuildView()
    if open and self.Render then self:Render() end
    if self.UpdateContinentPins then self:UpdateContinentPins() end
end

local EVENTS = { "QUEST_LOG_UPDATE", "QUEST_DATA_LOAD_RESULT", "QUEST_TURNED_IN", "QUEST_REMOVED",
                 "QUEST_WATCH_LIST_CHANGED", "SUPER_TRACKING_CHANGED" }

function M:OnQuestEvent(event)
    if not self:Active() then return end
    if event == "SUPER_TRACKING_CHANGED" or event == "QUEST_WATCH_LIST_CHANGED" then
        if self.Render then self:Render() end
        if self.UpdateContinentPins then self:UpdateContinentPins() end
        return
    end
    self:RequestRefresh(0.5)
end

-- the time left only changes by the minute: refresh every 30 s while the list is open
function M:UpdateTimeTicker()
    if self:Active() and self:DB().open then
        GUI.Tick:Add(TICK_KEY, function() M:Refresh() end, 30)
    else
        GUI.Tick:Remove(TICK_KEY)
    end
end

function M:OnMapShow()
    if not self:IsEnabled() then return end
    self.mapOpen = true
    for _, ev in ipairs(EVENTS) do self:RegisterEvent(ev, "OnQuestEvent") end
    if self.ShowPanel then self:ShowPanel() end
    self:UpdateTimeTicker()
    self:Refresh()
end

function M:OnMapHide()
    self.mapOpen = false
    for _, ev in ipairs(EVENTS) do self:UnregisterEvent(ev) end
    GUI.Tick:Remove(TICK_KEY)
    self.refreshQueued = false
    if self.OnPanelHidden then self:OnPanelHidden() end
    if self.HideContinentPins then self:HideContinentPins() end
end

function M:OnMapChanged()
    -- (the map sets its map in its own OnShow, before OnMapShow: skipped there)
    if not (self.mapOpen and self:Active()) then return end
    if self.ResetScroll then self:ResetScroll() end
    self:Refresh()
end

-- settings changed (options page / menus)
function M:ApplySettings()
    if not self:IsEnabled() then return end
    if self.ApplyPanelSettings then self:ApplyPanelSettings() end
    if self:Active() then
        self:UpdateTimeTicker()
        self:Refresh()
    end
    if self.UpdatePins then self:UpdatePins(true) end
end

-------------------------------------------------------------------------------
-- World map hooks (once; every hook checks M:IsEnabled())
-------------------------------------------------------------------------------
local hooked = false
local loadWaiter = {}

function M:HookMap()
    if hooked then return true end
    local map = rawget(_G, "WorldMapFrame")
    if not (map and map.HookScript) then return false end
    hooked = true
    map:HookScript("OnShow", function()
        if M:IsEnabled() then M:OnMapShow() end
    end)
    map:HookScript("OnHide", function()
        if M:IsEnabled() then M:OnMapHide() end
    end)
    if type(map.OnMapChanged) == "function" then
        hooksecurefunc(map, "OnMapChanged", function()
            if M:IsEnabled() then M:OnMapChanged() end
        end)
    end
    -- layout follows maximize / minimize, the quest log side panel (width and
    -- its side tabs) - positions settle a frame later
    local function Relayout()
        if M:IsEnabled() and M.QueueLayout then M:QueueLayout() end
    end
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("WorldMapMaximized", Relayout, loadWaiter)
        EventRegistry:RegisterCallback("WorldMapMinimized", Relayout, loadWaiter)
    end
    map:HookScript("OnSizeChanged", Relayout)
    local qmf = rawget(_G, "QuestMapFrame")
    if qmf and qmf.HookScript then
        qmf:HookScript("OnShow", Relayout)
        qmf:HookScript("OnHide", Relayout)
    end
    if self.HookPins then self:HookPins(map) end
    if self.HookContinentPins then self:HookContinentPins(map) end
    return true
end

-- Blizzard_WorldMap may load on demand: wait for WorldMapFrame
local function WhenMapLoaded(fn)
    if rawget(_G, "WorldMapFrame") then
        fn()
        return
    end
    GUI:RegisterEvent("ADDON_LOADED", loadWaiter, function()
        if not rawget(_G, "WorldMapFrame") then return end
        GUI:UnregisterEvent("ADDON_LOADED", loadWaiter)
        fn()
    end)
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
function M:OnEnable()
    WhenMapLoaded(function()
        if not M:IsEnabled() then return end
        M:HookMap()
        local map = rawget(_G, "WorldMapFrame")
        if map and map:IsShown() then M:OnMapShow() end
    end)
end

function M:OnDisable()
    self:OnMapHide()
    if self.HidePanel then self:HidePanel() end
    if self.HideAllPins then self:HideAllPins() end
    if self.HideContinentPins then self:HideContinentPins() end
end

function M:OnProfileChanged()
    self:ApplySettings()
end

GUI:On("THEME_CHANGED", M, function()
    if M:IsEnabled() and M:Active() then
        if M.Render then M:Render() end
        if M.StyleTab then M:StyleTab() end
    end
end)
