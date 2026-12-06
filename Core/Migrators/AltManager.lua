-------------------------------------------------------------------------------
-- GravityUI - Migration: Alt Manager
--
--   v1 profile  altManager { enabled, openOnRightClick, announceParty,
--               showVault/Prey/Delves/MPlus/Raids/Currencies, onlyMaxLevel,
--               showZeroRated, sortOrder, customOrder (GUIDs), hiddenCurrencies,
--               visibleColumns } -> profile.altmanager (+ modules.AltManager)
--   v1 global   altManager { alts = { [GUID] = record }, lastWeeklyReset,
--               currencyCaps } -> global.altmanager.characters["Name-Realm"]
--               in the v2 record layout (Modules/AltManager/Collect.lua)
--
-- Weekly data (vault, raid kills, Prey, runs, keystone) is only taken over
-- when it belongs to the current week (v1 cleared it at every reset; an alt
-- last seen before the last reset gets an empty week). Characters v2 already
-- recorded itself win when they are newer than the v1 record.
-- replacesAddons stays empty: the Alt Manager is part of GravityUI v1 itself.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H

local MOD = "altmanager"
local WEEK = 7 * 86400

-- v1 defaults (core/defaults.lua) of every key read here
local V1_DEF = {
    enabled = false, openOnRightClick = true, announceParty = true,
    showVault = true, showPrey = true, showDelves = true, showMPlus = true, showRaids = true, showCurrencies = true,
    onlyMaxLevel = false, showZeroRated = true, sortOrder = "lastPlayed", visibleColumns = 5,
}

-- v1 sortOrder -> { key, desc }
local SORT = {
    lastPlayed = { "lastSeen", true }, custom = { "custom", false }, ilvl = { "ilvl", true },
    score = { "rating", true }, name = { "name", false },
}

local DIFF_ID = { LFR = 17, Normal = 14, Heroic = 15, Mythic = 16 }
local DIFF_KEY = { LFR = "lfr", Normal = "normal", Heroic = "heroic", Mythic = "mythic" }
local DIFF_RANK = { LFR = 1, Normal = 2, Heroic = 3, Mythic = 4 }

local KNOWN = {
    enabled = true, openOnRightClick = true, announceParty = true, showVault = true, showPrey = true,
    showDelves = true, showMPlus = true, showRaids = true, showCurrencies = true, onlyMaxLevel = true,
    showZeroRated = true, sortOrder = true, customOrder = true, hiddenCurrencies = true, visibleColumns = true,
}

local function Str(v) return type(v) == "string" and v ~= "" and v or nil end
local function Key(name, realm) return name .. "-" .. realm end

-------------------------------------------------------------------------------
-- Profile
-------------------------------------------------------------------------------
local function FromV1(v1, prof, ctx)
    local raw = v1.altManager
    if type(raw) ~= "table" then return end
    local a = H.V1(raw, V1_DEF)
    local out = H.Section(prof, MOD)

    if raw.enabled ~= nil then
        H.Section(prof, "modules").AltManager = raw.enabled and true or false
        ctx:Mapped(MOD, "enabled", "modules.AltManager")
    end
    out.openOnRightClick = a.openOnRightClick ~= false
    ctx:Mapped(MOD, "openOnRightClick", "openOnRightClick")
    out.announceKeystone = a.announceParty and true or false
    ctx:Mapped(MOD, "announceParty", "announceKeystone")

    out.groups = {
        vault = a.showVault ~= false, prey = a.showPrey ~= false, delves = a.showDelves ~= false,
        dungeons = a.showMPlus ~= false, raids = a.showRaids ~= false, currencies = a.showCurrencies ~= false,
    }
    ctx:Mapped(MOD, "showVault/showPrey/showDelves/showMPlus/showRaids/showCurrencies", "groups.*")

    out.filters = { onlyMaxLevel = a.onlyMaxLevel and true or false, showZeroRated = a.showZeroRated ~= false, showHidden = false }
    ctx:Mapped(MOD, "onlyMaxLevel/showZeroRated", "filters.*")

    local s = SORT[a.sortOrder] or SORT.lastPlayed
    out.sort = { key = s[1], desc = s[2] }
    ctx:Mapped(MOD, "sortOrder = " .. tostring(a.sortOrder), "sort.key = " .. s[1])

    -- custom order: GUID -> "Name-Realm" through the v1 character records
    if type(raw.customOrder) == "table" and next(raw.customOrder) then
        local alts = ctx.v1Global and type(ctx.v1Global.altManager) == "table" and ctx.v1Global.altManager.alts or {}
        local order, n = {}, 0
        for guid, pos in pairs(raw.customOrder) do
            local rec = type(alts) == "table" and alts[guid]
            local name, realm = rec and Str(rec.name), rec and Str(rec.realm)
            if name and realm and H.Num(pos) then
                order[Key(name, realm)] = H.Num(pos)
                n = n + 1
            end
        end
        if n > 0 then
            out.customOrder = order
            ctx:Mapped(MOD, "customOrder", ("customOrder (%d characters)"):format(n))
        end
    end

    if type(raw.hiddenCurrencies) == "table" then
        local hidden = {}
        for id, v in pairs(raw.hiddenCurrencies) do
            if v and H.Num(id) then hidden[H.Num(id)] = true end
        end
        out.hiddenCurrencies = hidden
        ctx:Mapped(MOD, "hiddenCurrencies", "hiddenCurrencies")
    end

    if raw.visibleColumns ~= nil then
        ctx:Unmapped(MOD, "visibleColumns", "GravityUI shows characters as rows in a resizable, scrolling window")
    end
    for k in pairs(raw) do
        if not KNOWN[k] then ctx:Unmapped(MOD, k, "not used by v1's Alt Manager") end
    end
end

-------------------------------------------------------------------------------
-- Account-wide character data
-------------------------------------------------------------------------------
local function Num(v, fb) return H.Num(v, fb) end

local function ConvertVault(v)
    if type(v) ~= "table" then return nil end
    local out = { slots = {}, encounters = {}, hasRewards = v.hasRewards and true or nil }
    for _, s in ipairs(type(v.slots) == "table" and v.slots or {}) do
        local t = Num(s.type)
        if t then
            out.slots[t] = out.slots[t] or {}
            table.insert(out.slots[t], {
                id = Num(s.id), index = Num(s.index, 0), threshold = Num(s.threshold, 0), progress = Num(s.progress, 0),
                level = Num(s.level, 0), tier = Num(s.activityTierID, 0),
                ilvl = (Num(s.itemLevel, 0) > 0) and Num(s.itemLevel) or nil,
            })
        end
    end
    for _, list in pairs(out.slots) do
        table.sort(list, function(a, b) return (a.index or 0) < (b.index or 0) end)
    end
    return out
end

-- v1 raids[diff].bosses (season boss list per difficulty) -> lockouts with
-- kills + the season's encounter list with the best difficulty killed
local function ConvertRaids(raids, expires)
    local lockouts, encounters = {}, {}
    if type(raids) ~= "table" then return lockouts, encounters end
    local order, best = {}, {}
    for _, diff in ipairs({ "LFR", "Normal", "Heroic", "Mythic" }) do
        local d = raids[diff]
        local bosses = type(d) == "table" and type(d.bosses) == "table" and d.bosses or {}
        local byRaid, raidOrder, anyKill = {}, {}, false
        for _, b in ipairs(bosses) do
            local raid, name = Str(b.raidName) or "Raid", Str(b.name)
            if name then
                if not byRaid[raid] then
                    byRaid[raid] = {}
                    raidOrder[#raidOrder + 1] = raid
                end
                table.insert(byRaid[raid], { name = name, killed = b.killed and true or false })
                if b.killed then
                    anyKill = true
                    if (DIFF_RANK[diff] or 0) > (best[name] and DIFF_RANK[best[name]] or 0) then best[name] = diff end
                end
                if not order[name] then
                    order[#order + 1] = { name = name, raid = raid }
                    order[name] = true
                end
            end
        end
        if anyKill then
            for _, raid in ipairs(raidOrder) do
                local list = byRaid[raid]
                local killed = 0
                for _, b in ipairs(list) do if b.killed then killed = killed + 1 end end
                lockouts[#lockouts + 1] = {
                    name = raid, diff = DIFF_ID[diff], key = DIFF_KEY[diff],
                    killed = killed, total = #list, bosses = list, expires = expires,
                }
            end
        end
    end
    for i, e in ipairs(order) do
        encounters[i] = {
            name = e.name, instanceName = e.raid, order = i,
            best = best[e.name] and DIFF_ID[best[e.name]] or 0,
        }
    end
    return lockouts, encounters
end

local function ConvertAlt(a, reset)
    if type(a) ~= "table" then return nil end
    local name, realm = Str(a.name), Str(a.realm)
    if not name or not realm then return nil end
    local lastSeen = Num(a.lastUpdated, 0)
    local weekOK = reset and reset > 0 and lastSeen > reset - WEEK
    local c = {
        key = Key(name, realm), guid = Str(a.guid), name = name, realm = realm,
        class = Str(a.class) or "WARRIOR", className = Str(a.className), race = Str(a.race), faction = Str(a.faction),
        level = Num(a.level), guild = Str(a.guild), guildRank = Str(a.guildRank),
        money = Num(a.money), lastSeen = lastSeen > 0 and lastSeen or nil,
        week = weekOK and reset or 0,
    }
    if Num(a.specId, 0) > 0 then
        c.spec = { id = Num(a.specId), name = Str(a.specName), icon = a.specIcon, role = Str(a.role) }
    end
    if Num(a.ilvlEquipped, 0) > 0 then
        c.ilvl = { equipped = Num(a.ilvlEquipped), overall = Num(a.ilvlOverall, Num(a.ilvlEquipped)) }
    end

    -- Mythic+
    local mp = type(a.mythicplus) == "table" and a.mythicplus or {}
    c.mplus = { rating = Num(mp.rating, 0), maps = {}, runs = {}, weeklyBest = 0 }
    for map, d in pairs(type(mp.dungeons) == "table" and mp.dungeons or {}) do
        local lvl = type(d) == "table" and Num(d.bestLevel, 0) or 0
        if Num(map) and lvl > 0 then c.mplus.maps[Num(map)] = { level = lvl, timed = d.inTime and true or false } end
    end
    if weekOK then
        local best = 0
        for _, r in ipairs(type(mp.runHistory) == "table" and mp.runHistory or {}) do
            if r.thisWeek then
                local lvl = Num(r.level, 0)
                c.mplus.runs[#c.mplus.runs + 1] = { map = Num(r.mapChallengeModeID), level = lvl, completed = r.completed and true or false }
                if lvl > best then best = lvl end
            end
        end
        table.sort(c.mplus.runs, function(x, y) return x.level > y.level end)
        c.mplus.weeklyBest = best
        local k = a.keystone
        if type(k) == "table" and Num(k.mapId, 0) > 0 and Num(k.level, 0) > 0 then
            c.keystone = { map = Num(k.mapId), level = Num(k.level), link = Str(k.link) }
        end
        c.vault = ConvertVault(a.vault)
        local lockouts, encounters = ConvertRaids(a.raids, reset)
        c.raids = lockouts
        if c.vault and #encounters > 0 then c.vault.encounters = encounters end
        if type(a.prey) == "table" then
            c.prey = { normal = Num(a.prey.normal, 0), hard = Num(a.prey.hard, 0), nightmare = Num(a.prey.nightmare, 0), other = 0 }
        end
    else
        c.vault = { slots = {}, encounters = {}, hasRewards = (type(a.vault) == "table" and a.vault.hasRewards) and true or nil }
        c.raids = {}
    end

    -- currencies
    c.currencies = {}
    for id, d in pairs(type(a.currencies) == "table" and a.currencies or {}) do
        if Num(id) and type(d) == "table" then
            c.currencies[Num(id)] = {
                qty = Num(d.quantity, 0), max = Num(d.maxQuantity, 0), wmax = Num(d.maxWeeklyQuantity, 0),
                week = weekOK and Num(d.quantityEarnedThisWeek, 0) or 0,
                total = Num(d.totalEarned, Num(d.quantity, 0)),
                useTotal = d.useTotalEarnedForMaxQty and true or nil,
            }
        end
    end
    if type(a.delveMap) == "table" then c.delves = { maps = Num(a.delveMap.mapCount, 0) } end
    return c
end

local function GlobalFromV1(_, g, ctx)
    local src = ctx.v1Global and ctx.v1Global.altManager
    if type(src) ~= "table" or type(src.alts) ~= "table" then return end
    local am = H.Section(g, MOD)
    if type(am.characters) ~= "table" then am.characters = {} end
    if type(am.currencyCaps) ~= "table" then am.currencyCaps = {} end
    local chars = am.characters
    -- records v2 recorded itself before this import (kept when newer)
    if not ctx.amOwn then
        ctx.amOwn = {}
        for k in pairs(chars) do ctx.amOwn[k] = true end
    end
    local reset = Num(src.lastWeeklyReset, 0)
    local n, kept, skipped = 0, 0, 0
    for _, a in pairs(src.alts) do
        local c = ConvertAlt(a, reset)
        if not c then
            skipped = skipped + 1
        else
            local cur = chars[c.key]
            if cur and ctx.amOwn[c.key] and (cur.lastSeen or 0) >= (c.lastSeen or 0) then
                kept = kept + 1
            elseif cur and not ctx.amOwn[c.key] and (cur.lastSeen or 0) >= (c.lastSeen or 0) then
                -- two v1 records of one character (renamed GUIDs): the newer wins
                kept = kept + 1
            else
                if cur and cur.hidden then c.hidden = true end
                chars[c.key] = c
                n = n + 1
            end
        end
    end
    for id, cap in pairs(type(src.currencyCaps) == "table" and src.currencyCaps or {}) do
        id, cap = Num(id), Num(cap, 0)
        if id and cap > (am.currencyCaps[id] or 0) then am.currencyCaps[id] = cap end
    end
    if reset > Num(am.weeklyReset, 0) then am.weeklyReset = reset end
    ctx:Mapped(MOD, "global.altManager.alts", ("global.altmanager.characters (%d converted)"):format(n))
    if kept > 0 then ctx:Mapped(MOD, "characters already recorded by GravityUI", ("%d kept (newer)"):format(kept)) end
    if skipped > 0 then ctx:Unmapped(MOD, "alts", ("%d records without name / realm"):format(skipped)) end
    ctx:Mapped(MOD, "global.altManager.currencyCaps / lastWeeklyReset", "global.altmanager.currencyCaps / weeklyReset")
end

GUI:RegisterMigrator(MOD, {
    label = "Alt Manager",
    order = 75,
    fromV1 = FromV1,
    globalFromV1 = GlobalFromV1,
    replacesAddons = {},
    available = function() return GUI.modules and GUI.modules.AltManager ~= nil end,
})
