-------------------------------------------------------------------------------
-- GravityUI v2 - Alt Manager: columns
-- Every dashboard column is a small table:
--   { key, group, label, width, icon, align,
--     text(c, ctx) -> string, sort(c, ctx) -> number|string|nil,
--     tip(c, ctx, tt), headerTip(tt), teleport = spellID }
-- Columns:List(ctx) filters + sorts the characters, Columns:Build(ctx) the
-- visible column set (dynamic: dungeon pool, tracked currencies).
-------------------------------------------------------------------------------
local _, GUI = ...
local AM = GUI:GetModule("AltManager")
if not AM then return end

local S = AM.Season
local floor = math.floor

local Cols = {}
AM.Columns = Cols

local GREEN, RED, GREY, GOLD, DIM = "4ade80", "f87171", "5d6370", "ffd100", "9aa0aa"
local function Hex(hex, text) return ("|cff%s%s|r"):format(hex, tostring(text)) end
local DASH = Hex(GREY, "-")
Cols.DASH = DASH

local function WeekOK(c, ctx)
    local w = c.week or 0
    return w > ctx.now
end

local function ColorObjHex(obj, fallback)
    if obj and obj.GenerateHexColor then
        local ok, h = pcall(obj.GenerateHexColor, obj)
        if ok and type(h) == "string" then return h:sub(-6) end
    end
    return fallback or "ffffff"
end

local function RatingHex(score)
    if C_ChallengeMode and C_ChallengeMode.GetDungeonScoreRarityColor then
        return ColorObjHex(AM.Call(C_ChallengeMode.GetDungeonScoreRarityColor, score or 0))
    end
    return "ffffff"
end

local function KeyHex(level)
    if C_ChallengeMode and C_ChallengeMode.GetKeystoneLevelRarityColor then
        return ColorObjHex(AM.Call(C_ChallengeMode.GetKeystoneLevelRarityColor, level or 0))
    end
    return "ffffff"
end

local function TT(tt, left, right, lr, lg, lb)
    if right ~= nil then
        tt:AddDoubleLine(left, right, lr or 1, lg or 0.82, lb or 0, 1, 1, 1)
    else
        tt:AddLine(left, lr or 1, lg or 1, lb or 1, true)
    end
end

-------------------------------------------------------------------------------
-- Context (one per render)
-------------------------------------------------------------------------------
local function MaxLevel()
    local v = GetMaxLevelForPlayerExpansion and AM.Num(AM.Call(GetMaxLevelForPlayerExpansion))
    if not v and GetMaxPlayerLevel then v = AM.Num(AM.Call(GetMaxPlayerLevel)) end
    return v or 90
end

function Cols:Context()
    local data = AM:Data()
    return {
        db = AM:DB(), data = data, now = time(), current = AM:PlayerKey(),
        maxLevel = MaxLevel(), pool = S:Pool(), tracked = S:Tracked(),
        caps = data.currencyCaps,
    }
end

-------------------------------------------------------------------------------
-- Character tooltip (name / realm / level)
-------------------------------------------------------------------------------
function Cols.CharTip(c, ctx, tt)
    tt:AddLine(AM.ClassName(c) .. Hex(DIM, " - " .. (c.realm or "")))
    if c.guild then tt:AddLine("<" .. c.guild .. ">" .. (c.guildRank and Hex(DIM, " " .. c.guildRank) or ""), 0.25, 0.9, 0.35) end
    local spec = c.spec and c.spec.name and (c.spec.name .. " ") or ""
    tt:AddLine(("Level %s %s %s%s"):format(tostring(c.level or "?"), c.race or "", spec, c.className or ""), 1, 1, 1)
    if c.faction then tt:AddLine(c.faction, 0.75, 0.77, 0.8) end
    tt:AddLine(" ")
    if c.ilvl then TT(tt, "Item level", ("%.1f"):format(c.ilvl.equipped or 0)) end
    TT(tt, "Mythic+ rating", Hex(RatingHex(c.mplus and c.mplus.rating), (c.mplus and c.mplus.rating) or 0))
    TT(tt, "Gold", AM.Money(c.money))
    if c.key == ctx.current then
        TT(tt, "Last seen", Hex(GREEN, "online"))
    elseif c.lastSeen then
        TT(tt, "Last seen", date("%Y-%m-%d %H:%M", c.lastSeen) .. Hex(DIM, " (" .. AM.Ago(c.lastSeen) .. ")"))
    end
    if c.hidden then tt:AddLine("Hidden from the dashboard", 1, 0.6, 0.2) end
    tt:AddLine(" ")
    tt:AddLine("Right-click: hide, remove, reorder", 0.6, 0.62, 0.66)
end

function Cols.NameText(c)
    local name = AM.ClassName(c)
    if c.hidden then name = Hex(GREY, c.name or "?") end
    return name
end

-------------------------------------------------------------------------------
-- Great Vault
-------------------------------------------------------------------------------
local DUNGEON_HEROIC = (DifficultyUtil and DifficultyUtil.ID and DifficultyUtil.ID.DungeonHeroic) or 2

local function SlotDone(s)
    return s and (s.threshold or 0) > 0 and (s.progress or 0) >= s.threshold
end

local function SlotToken(track, s)
    if track == S.VAULT.raid then
        local k = S.DiffKey(s.level)
        return k and S.DIFF_SHORT[k] or "?"
    elseif track == S.VAULT.dungeon then
        if (s.level or 0) > 0 then return tostring(s.level) end
        if s.diff == DUNGEON_HEROIC then return "H" end
        return "M"
    end
    return tostring(s.level or 0)
end

local function VaultSlots(c, ctx, track)
    if not WeekOK(c, ctx) then return nil end
    local v = c.vault
    return v and v.slots and v.slots[track]
end

local function VaultText(track)
    return function(c, ctx)
        local slots = VaultSlots(c, ctx, track)
        if not slots or #slots == 0 then
            if c.vault and c.vault.hasRewards then return Hex(GREEN, "Claim") end
            return DASH
        end
        local out, partial = {}, false
        for i = 1, math.max(3, #slots) do
            local s = slots[i]
            if SlotDone(s) then
                out[#out + 1] = Hex(GREEN, SlotToken(track, s))
            elseif s and not partial then
                partial = true
                out[#out + 1] = Hex(DIM, ("%d/%d"):format(s.progress or 0, s.threshold or 0))
            else
                out[#out + 1] = DASH
            end
        end
        return table.concat(out, " ")
    end
end

local function VaultSort(track)
    return function(c, ctx)
        local slots = VaultSlots(c, ctx, track)
        if not slots then return nil end
        local n = 0
        for _, s in ipairs(slots) do if SlotDone(s) then n = n + 1 end end
        local first = slots[1]
        return n * 1000 + (first and first.progress or 0)
    end
end

local TRACK_NAME = {}
local function TrackName(track)
    if not next(TRACK_NAME) then
        TRACK_NAME[S.VAULT.raid] = "Raids"
        TRACK_NAME[S.VAULT.dungeon] = "Dungeons"
        TRACK_NAME[S.VAULT.world] = "World"
    end
    return TRACK_NAME[track] or "Vault"
end

local function SlotStatus(track, s)
    if SlotDone(s) then
        local what
        if track == S.VAULT.raid then
            local k = S.DiffKey(s.level)
            what = k and S.DIFF_LABEL[k] or "Unlocked"
        elseif track == S.VAULT.dungeon then
            if (s.level or 0) > 0 then what = "Mythic " .. s.level
            elseif s.diff == DUNGEON_HEROIC then what = "Heroic"
            else what = "Mythic" end
        else
            what = "Tier " .. tostring(s.level or 0)
        end
        if s.ilvl and s.ilvl > 0 then what = what .. Hex(DIM, (" (item level %d)"):format(s.ilvl)) end
        return Hex(GREEN, what)
    end
    return Hex(DIM, ("Locked (%d/%d)"):format(s.progress or 0, s.threshold or 0))
end

local UNIT = {}
local function VaultTip(track)
    return function(c, ctx, tt)
        tt:AddLine(AM.ClassName(c) .. Hex(DIM, " - Great Vault: " .. TrackName(track)))
        local slots = VaultSlots(c, ctx, track)
        if not slots or #slots == 0 then
            if c.vault and c.vault.hasRewards then
                tt:AddLine("Rewards from last week are waiting in the Great Vault.", 0.3, 1, 0.5, true)
            else
                tt:AddLine("No vault data for this week. Log in on the character to update.", 0.6, 0.62, 0.66, true)
            end
            return
        end
        if not next(UNIT) then
            UNIT[S.VAULT.raid] = "bosses"
            UNIT[S.VAULT.dungeon] = "dungeons"
            UNIT[S.VAULT.world] = "activities"
        end
        for _, s in ipairs(slots) do
            TT(tt, ("%d %s"):format(s.threshold or 0, UNIT[track] or ""), SlotStatus(track, s))
        end
        if track == S.VAULT.raid then
            local enc = c.vault and c.vault.encounters
            if type(enc) == "table" and #enc > 0 then
                local inst
                for _, e in ipairs(enc) do
                    local iname = e.instanceName or "Raid"
                    if iname ~= inst then
                        inst = iname
                        tt:AddLine(" ")
                        tt:AddLine(iname, 1, 0.82, 0)
                    end
                    local k = (e.best or 0) > 0 and S.DiffKey(e.best)
                    TT(tt, e.name or "?", k and Hex(GREEN, S.DIFF_LABEL[k]) or Hex(GREY, "-"), 0.85, 0.87, 0.9)
                end
            end
        elseif track == S.VAULT.dungeon then
            local runs = c.mplus and c.mplus.runs
            tt:AddLine(" ")
            tt:AddLine("Best runs this week", 1, 0.82, 0)
            if type(runs) == "table" and #runs > 0 then
                for i = 1, math.min(#runs, 8) do
                    local r = runs[i]
                    TT(tt, r.map and S.DungeonName(r.map) or "?", Hex(KeyHex(r.level), "+" .. (r.level or 0)), 0.85, 0.87, 0.9)
                end
            else
                tt:AddLine("No runs this week.", 0.6, 0.62, 0.66)
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Raids (lockouts of the season's raids per difficulty)
-------------------------------------------------------------------------------
local function SeasonRaidNames(c)
    local enc = c.vault and c.vault.encounters
    if type(enc) ~= "table" or #enc == 0 then return nil, 0 end
    local names = {}
    for _, e in ipairs(enc) do if e.instanceName then names[e.instanceName] = true end end
    return names, #enc
end

local function RaidLockouts(c, ctx, key)
    local out = {}
    if type(c.raids) ~= "table" then return out end
    local names = SeasonRaidNames(c)
    for _, l in ipairs(c.raids) do
        if l.key == key and ((l.expires or 0) == 0 or l.expires > ctx.now) and (not names or names[l.name]) then
            out[#out + 1] = l
        end
    end
    return out
end

local function RaidCounts(c, ctx, key)
    local list = RaidLockouts(c, ctx, key)
    local killed, total = 0, 0
    for _, l in ipairs(list) do
        killed = killed + (l.killed or 0)
        total = total + (l.total or 0)
    end
    local _, encTotal = SeasonRaidNames(c)
    if encTotal > 0 then total = encTotal end
    return killed, total, list
end

local function RaidText(key)
    return function(c, ctx)
        local killed, total = RaidCounts(c, ctx, key)
        if killed == 0 then return DASH end
        return Hex(killed >= total and GREEN or "ffffff", ("%d/%d"):format(killed, total))
    end
end

-- one pip per season boss (killed true / false) for the characters-as-columns
-- layout; nil when nothing is known about the season's raids
local function RaidPips(key)
    return function(c, ctx)
        local list = RaidLockouts(c, ctx, key)
        local byName = {}
        for _, l in ipairs(list) do byName[l.name] = l end
        local out = {}
        local enc = c.vault and c.vault.encounters
        if type(enc) == "table" and #enc > 0 then
            local idx, inst = 0, nil
            for _, e in ipairs(enc) do
                if e.instanceName ~= inst then inst, idx = e.instanceName, 0 end
                idx = idx + 1
                local l = byName[inst or ""]
                local b = l and l.bosses and l.bosses[idx]
                out[#out + 1] = (b and b.killed) and true or false
            end
        else
            for _, l in ipairs(list) do
                for _, b in ipairs(l.bosses or {}) do out[#out + 1] = b.killed and true or false end
            end
        end
        if #out == 0 then return nil end
        return out
    end
end

local function RaidSort(key)
    return function(c, ctx)
        local killed = RaidCounts(c, ctx, key)
        return killed > 0 and killed or nil
    end
end

local function RaidTip(key)
    return function(c, ctx, tt)
        tt:AddLine(AM.ClassName(c) .. Hex(DIM, " - " .. S.DIFF_LABEL[key] .. " raid lockouts"))
        local _, _, list = RaidCounts(c, ctx, key)
        if #list == 0 then
            tt:AddLine("No lockout this week.", 0.6, 0.62, 0.66)
            return
        end
        for _, l in ipairs(list) do
            tt:AddLine(" ")
            TT(tt, l.name or "Raid", ("%d/%d"):format(l.killed or 0, l.total or 0))
            for _, b in ipairs(l.bosses or {}) do
                if b.name then
                    if b.killed then tt:AddLine("  " .. b.name, 0.3, 0.9, 0.4) else tt:AddLine("  " .. b.name, 0.5, 0.52, 0.56) end
                end
            end
            if l.expires and l.expires > ctx.now then
                tt:AddLine("Resets in " .. AM.Countdown(l.expires - ctx.now), 0.6, 0.62, 0.66)
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Mythic+ dungeons
-------------------------------------------------------------------------------
local function DungeonBest(c, map)
    local m = c.mplus and c.mplus.maps
    return m and m[map]
end

local function DungeonText(map)
    return function(c)
        local b = DungeonBest(c, map)
        if not b or (b.level or 0) == 0 then return DASH end
        return Hex(b.timed and GREEN or RED, "+" .. b.level)
    end
end

local function DungeonSort(map)
    return function(c)
        local b = DungeonBest(c, map)
        if not b or (b.level or 0) == 0 then return nil end
        return b.level * 10 + (b.timed and 1 or 0)
    end
end

local function Duration(ms)
    if not ms or ms <= 0 then return nil end
    local s = floor(ms / 1000)
    return ("%d:%02d"):format(floor(s / 60), s % 60)
end

local function DungeonTip(map)
    return function(c, _, tt)
        tt:AddLine(AM.ClassName(c) .. Hex(DIM, " - " .. S.DungeonName(map)))
        local b = DungeonBest(c, map)
        if not b or (b.level or 0) == 0 then
            tt:AddLine("No run this season.", 0.6, 0.62, 0.66)
            return
        end
        TT(tt, "Best key", Hex(KeyHex(b.level), "+" .. b.level) .. " " .. (b.timed and Hex(GREEN, "timed") or Hex(RED, "over time")))
        if b.score then TT(tt, "Dungeon score", Hex(RatingHex(b.score * 8), floor(b.score + 0.5))) end
        local d = Duration(b.ms)
        if d then TT(tt, "Time", d) end
    end
end

local function DungeonHeaderTip(map)
    return function(tt)
        tt:AddLine(S.DungeonName(map), 1, 1, 1)
        local _, limit = S.MapInfo(map)
        if limit then tt:AddLine(("Timer: %d:%02d"):format(floor(limit / 60), limit % 60), 0.75, 0.77, 0.8) end
        tt:AddLine("Best key per character: green = timed, red = over time.", 0.6, 0.62, 0.66, true)
        local sid = S.Teleport(map)
        if sid then
            if S.KnowsSpell(sid) then
                tt:AddLine("Right-click: teleport to the dungeon", 0.3, 1, 0.5)
            else
                tt:AddLine("Teleport not learned (time the dungeon on +10 or higher).", 0.6, 0.62, 0.66, true)
            end
        end
        tt:AddLine("Left-click: sort", 0.6, 0.62, 0.66)
    end
end

-------------------------------------------------------------------------------
-- Currencies
-------------------------------------------------------------------------------
local function CurrencyState(c, ctx, id)
    local d = c.currencies and c.currencies[id]
    if not d then return nil end
    local week = WeekOK(c, ctx) and (d.week or 0) or 0
    local max = (d.max and d.max > 0 and d.max) or ctx.caps[id] or 0
    local capped = false
    if max > 0 then
        if d.useTotal then capped = (d.total or 0) >= max else capped = (d.qty or 0) >= max end
    end
    if (d.wmax or 0) > 0 and week >= d.wmax then capped = true end
    return d, max, week, capped
end

local function CurrencyText(id)
    return function(c, ctx)
        local d, max, _, capped = CurrencyState(c, ctx, id)
        if not d then return DASH end
        local qty = d.qty or 0
        local txt = AM.Group(qty)
        if ctx.db.currencyText == "progress" and max > 0 and d.useTotal then
            txt = ("%s/%s"):format(AM.Group(d.total or 0), AM.Group(max))
        end
        if capped then return Hex(RED, txt) end
        if qty == 0 then return Hex(GREY, txt) end
        return Hex("ffffff", txt)
    end
end

local function CurrencySort(id)
    return function(c)
        local d = c.currencies and c.currencies[id]
        return d and (d.qty or 0) or nil
    end
end

local function CurrencyTip(id)
    return function(c, ctx, tt)
        if tt.SetCurrencyByID then pcall(tt.SetCurrencyByID, tt, id) end
        local d, max, week, capped = CurrencyState(c, ctx, id)
        tt:AddLine(" ")
        tt:AddLine(AM.ClassName(c), 1, 1, 1)
        if not d then
            tt:AddLine("No data. Log in on the character to update.", 0.6, 0.62, 0.66, true)
            return
        end
        TT(tt, "Owned", AM.Group(d.qty or 0))
        if max > 0 then
            if d.useTotal then
                TT(tt, "Earned this season", Hex(capped and RED or "ffffff", ("%s / %s"):format(AM.Group(d.total or 0), AM.Group(max))))
            else
                TT(tt, "Maximum", AM.Group(max))
            end
        end
        if (d.wmax or 0) > 0 then
            TT(tt, "This week", Hex(week >= d.wmax and RED or "ffffff", ("%s / %s"):format(AM.Group(week), AM.Group(d.wmax))))
        end
    end
end

local function CurrencyHeaderTip(id)
    return function(tt)
        if tt.SetCurrencyByID then pcall(tt.SetCurrencyByID, tt, id) end
        tt:AddLine(" ")
        tt:AddLine("Red: season or weekly cap reached.", 0.6, 0.62, 0.66, true)
        tt:AddLine("Left-click: sort", 0.6, 0.62, 0.66)
    end
end

-------------------------------------------------------------------------------
-- Static column definitions
-------------------------------------------------------------------------------
local function Tip(text)
    return function(tt)
        for line in text:gmatch("[^\n]+") do tt:AddLine(line, 0.85, 0.87, 0.9, true) end
        tt:AddLine("Left-click: sort", 0.6, 0.62, 0.66)
    end
end

local GROUPS = {
    { key = "character",  label = "Character" },
    { key = "vault",      label = "Great Vault" },
    { key = "prey",       label = "Prey Hunts" },
    { key = "delves",     label = "Delves" },
    { key = "dungeons",   label = "Mythic+" },
    { key = "raids",      label = "Raids" },
    { key = "currencies", label = "Currencies" },
}
Cols.GROUPS = GROUPS

local STATIC = {
    character = {
        { key = "realm", label = "Realm", width = 104, align = "LEFT",
          text = function(c) return Hex(DIM, c.realm or "") end,
          sort = function(c) return (c.realm or ""):lower() end,
          tip = Cols.CharTip, headerTip = Tip("Realm of the character.") },
        { key = "level", label = "Level", width = 46,
          text = function(c) return tostring(c.level or "-") end,
          sort = function(c) return c.level end, tip = Cols.CharTip, headerTip = Tip("Character level.") },
        { key = "ilvl", label = "iLvl", width = 54,
          text = function(c) return c.ilvl and ("%.1f"):format(c.ilvl.equipped or 0) or DASH end,
          sort = function(c) return c.ilvl and c.ilvl.equipped end,
          tip = function(c, _, tt)
              tt:AddLine(AM.ClassName(c) .. Hex(DIM, " - Item level"))
              if not c.ilvl then tt:AddLine("No data.", 0.6, 0.62, 0.66) return end
              TT(tt, "Equipped", ("%.1f"):format(c.ilvl.equipped or 0))
              TT(tt, "Overall (bags)", ("%.1f"):format(c.ilvl.overall or 0))
              if c.ilvl.pvp and c.ilvl.pvp > 0 then TT(tt, "PvP", ("%.1f"):format(c.ilvl.pvp)) end
          end,
          headerTip = Tip("Equipped item level.") },
        { key = "rating", label = "Rating", width = 58,
          text = function(c)
              local r = c.mplus and c.mplus.rating or 0
              if r <= 0 then return DASH end
              return Hex(RatingHex(r), r)
          end,
          sort = function(c) return c.mplus and c.mplus.rating or 0 end,
          tip = function(c, ctx, tt)
              local mp = c.mplus or {}
              tt:AddLine(AM.ClassName(c) .. Hex(DIM, " - Mythic+ rating"))
              TT(tt, "Current season", Hex(RatingHex(mp.rating), mp.rating or 0))
              if mp.seasonRuns then TT(tt, "Runs this season", mp.seasonRuns) end
              if mp.weeklyBest and mp.weeklyBest > 0 and WeekOK(c, ctx) then TT(tt, "Best key this week", "+" .. mp.weeklyBest) end
              tt:AddLine(" ")
              for _, map in ipairs(ctx.pool) do
                  local b = DungeonBest(c, map)
                  local v = (b and (b.level or 0) > 0) and Hex(b.timed and GREEN or RED, "+" .. b.level) or DASH
                  TT(tt, S.DungeonName(map), v, 0.85, 0.87, 0.9)
              end
          end,
          headerTip = Tip("Mythic+ rating of the current season.") },
        { key = "keystone", label = "Keystone", width = 84,
          text = function(c, ctx)
              local k = WeekOK(c, ctx) and c.keystone
              if not k or (k.level or 0) == 0 then return DASH end
              return Hex(KeyHex(k.level), ("+%d %s"):format(k.level, S.DungeonShort(k.map)))
          end,
          sort = function(c, ctx)
              local k = WeekOK(c, ctx) and c.keystone
              return k and k.level or nil
          end,
          tip = function(c, ctx, tt)
              local k = WeekOK(c, ctx) and c.keystone
              if k and k.link and tt.SetHyperlink and pcall(tt.SetHyperlink, tt, k.link) then
                  tt:AddLine(" ")
                  tt:AddLine(AM.ClassName(c), 1, 1, 1)
                  return
              end
              tt:AddLine(AM.ClassName(c) .. Hex(DIM, " - Keystone"))
              if k and (k.level or 0) > 0 then
                  TT(tt, S.DungeonName(k.map), Hex(KeyHex(k.level), "+" .. k.level))
              else
                  tt:AddLine("No keystone this week.", 0.6, 0.62, 0.66)
              end
          end,
          headerTip = Tip("Keystone in the bags (resets with the weekly reset).") },
        { key = "gold", label = "Gold", width = 76, align = "RIGHT",
          text = function(c) return c.money and Hex(GOLD, AM.Money(c.money, true)) or DASH end,
          sort = function(c) return c.money end,
          tip = function(c, ctx, tt)
              tt:AddLine(AM.ClassName(c) .. Hex(DIM, " - Gold"))
              TT(tt, "Character", AM.Money(c.money))
              local total = 0
              for _, o in pairs(ctx.data.characters) do total = total + (o.money or 0) end
              TT(tt, "All characters", AM.Money(total))
              local w = ctx.data.warband
              if w and (w.updated or 0) > 0 then TT(tt, "Warband bank", AM.Money(w.money)) end
          end,
          headerTip = Tip("Gold of the character (footer: all characters + warband bank).") },
        { key = "lastSeen", label = "Seen", width = 50,
          text = function(c, ctx)
              if c.key == ctx.current then return Hex(GREEN, "online") end
              return Hex(DIM, AM.Ago(c.lastSeen))
          end,
          sort = function(c, ctx)
              if c.key == ctx.current then return ctx.now + 1 end
              return c.lastSeen or 0
          end,
          tip = Cols.CharTip, headerTip = Tip("Last login / data update.") },
    },
    vault = {
        { key = "vault_raid", label = "Raids", width = 78, track = "raid" },
        { key = "vault_dungeon", label = "Dungeons", width = 84, track = "dungeon" },
        { key = "vault_world", label = "World", width = 78, track = "world" },
    },
    prey = {
        { key = "prey_normal", label = "Normal", width = 54, prey = "normal" },
        { key = "prey_hard", label = "Hard", width = 48, prey = "hard" },
        { key = "prey_nightmare", label = "Nightmare", width = 70, prey = "nightmare" },
    },
    delves = {
        { key = "delve_map", label = "Bounty", width = 56,
          text = function(c)
              local n = c.delves and c.delves.maps or 0
              if n > 0 then return Hex(GREEN, n) end
              return DASH
          end,
          sort = function(c) return c.delves and c.delves.maps or 0 end,
          tip = function(c, _, tt)
              tt:AddLine(AM.ClassName(c) .. Hex(DIM, " - Delve bounty maps"))
              local n = c.delves and c.delves.maps or 0
              TT(tt, "In the bags", n > 0 and Hex(GREEN, n) or Hex(GREY, "none"))
              tt:AddLine(" ")
              tt:AddLine("Bounty maps add an extra chest to a high-tier Bountiful Delve.", 0.6, 0.62, 0.66, true)
          end,
          headerTip = Tip("Delve bounty maps (Trovehunter's Bounty) in the bags.") },
        { key = "delve_companion", label = "Companion", width = 72,
          text = function(c)
              local comp = c.delves and c.delves.companion
              if not comp or not comp.level then return DASH end
              return tostring(comp.level)
          end,
          sort = function(c) return c.delves and c.delves.companion and c.delves.companion.level end,
          tip = function(c, _, tt)
              tt:AddLine(AM.ClassName(c) .. Hex(DIM, " - Delve companion"))
              local comp = c.delves and c.delves.companion
              if not comp then tt:AddLine("No data.", 0.6, 0.62, 0.66) return end
              TT(tt, comp.name or "Companion", "Level " .. tostring(comp.level))
          end,
          headerTip = Tip("Level of the delve companion.") },
    },
    raids = {
        { key = "raid_lfr", label = "LFR", width = 50, diff = "lfr" },
        { key = "raid_normal", label = "Normal", width = 56, diff = "normal" },
        { key = "raid_heroic", label = "Heroic", width = 56, diff = "heroic" },
        { key = "raid_mythic", label = "Mythic", width = 56, diff = "mythic" },
    },
}

-- fill the generated parts of the static columns
for _, col in ipairs(STATIC.vault) do
    local track = function() return S.VAULT[col.track] end
    col.text = function(c, ctx) return VaultText(track())(c, ctx) end
    col.sort = function(c, ctx) return VaultSort(track())(c, ctx) end
    col.tip = function(c, ctx, tt) return VaultTip(track())(c, ctx, tt) end
    col.headerTip = Tip("Great Vault - " .. col.label .. ": unlocked slots (green), progress of the next slot.")
end
for _, col in ipairs(STATIC.prey) do
    local key = col.prey
    col.text = function(c, ctx)
        local n = WeekOK(c, ctx) and c.prey and c.prey[key] or 0
        if n > 0 then return Hex(GREEN, n) end
        return DASH
    end
    col.sort = function(c, ctx) return WeekOK(c, ctx) and c.prey and c.prey[key] or 0 end
    col.tip = function(c, ctx, tt)
        tt:AddLine(AM.ClassName(c) .. Hex(DIM, " - Prey hunts this week"))
        local p = WeekOK(c, ctx) and c.prey or {}
        for _, k in ipairs(S.PREY_KEYS) do TT(tt, S.PREY_LABEL[k], p[k] or 0) end
        if (p.other or 0) > 0 then TT(tt, "Other", p.other) end
        if p.activeTitle then
            tt:AddLine(" ")
            TT(tt, "Active hunt", p.activeTitle)
        end
    end
    col.headerTip = Tip("Prey hunts completed this week (" .. S.PREY_LABEL[key] .. ").")
end
for _, col in ipairs(STATIC.raids) do
    col.pips = RaidPips(col.diff)
    col.text = RaidText(col.diff)
    col.sort = RaidSort(col.diff)
    col.tip = RaidTip(col.diff)
    col.headerTip = Tip(S.DIFF_LABEL[col.diff] .. ": bosses killed this week in the season's raids.")
end

-- every key that can be toggled in the options (label, group)
local LONG = {
    ilvl = "Item level", rating = "Mythic+ rating", lastSeen = "Last seen",
    delve_map = "Bounty maps", delve_companion = "Companion level",
}
for _, list in pairs(STATIC) do
    for _, col in ipairs(list) do col.long = LONG[col.key] or col.label end
end

Cols.TOGGLES = {}
for _, g in ipairs(GROUPS) do
    for _, col in ipairs(STATIC[g.key] or {}) do
        Cols.TOGGLES[#Cols.TOGGLES + 1] = { key = col.key, label = col.label, group = g.key }
    end
end

-- sortable keys for the options dropdown
Cols.SORT_ITEMS = {
    { value = "lastSeen", text = "Last seen" },
    { value = "custom",   text = "Custom order" },
    { value = "name",     text = "Name" },
    { value = "realm",    text = "Realm" },
    { value = "level",    text = "Level" },
    { value = "ilvl",     text = "Item level" },
    { value = "rating",   text = "Mythic+ rating" },
    { value = "keystone", text = "Keystone level" },
    { value = "gold",     text = "Gold" },
}

local NAME_COL = {
    key = "name", label = "Character", group = "character",
    sort = function(c) return (c.name or ""):lower() end,
    headerTip = Tip("Character name (class colored).\nRight-click a name to hide, remove or reorder."),
}
local CUSTOM_COL = { key = "custom", sort = function(c, ctx) return ctx.db.customOrder[c.key] or 9999 end }
local LAST_COL

-------------------------------------------------------------------------------
-- Build the visible column set
-------------------------------------------------------------------------------
local byKey = {}

function Cols:Build(ctx)
    local db = ctx.db
    local cols = {}
    wipe(byKey)
    local function Add(col, group)
        col.group = group
        cols[#cols + 1] = col
        byKey[col.key] = col
    end
    for _, g in ipairs(GROUPS) do
        local on = g.key == "character" or db.groups[g.key] ~= false
        if on then
            if g.key == "dungeons" then
                for _, map in ipairs(ctx.pool) do
                    local sid = S.Teleport(map)
                    Add({
                        key = "dungeon_" .. map, label = S.DungeonShort(map), long = S.DungeonName(map), width = 50, map = map,
                        icon = S.DungeonIcon(map),
                        text = DungeonText(map), sort = DungeonSort(map), tip = DungeonTip(map),
                        headerTip = DungeonHeaderTip(map),
                        teleport = sid and S.KnowsSpell(sid) and sid or nil,
                    }, g.key)
                end
            elseif g.key == "currencies" then
                for _, t in ipairs(ctx.tracked) do
                    if not db.hiddenCurrencies[t.id] then
                        Add({
                            key = "currency_" .. t.id, label = "", long = t.name, width = 60, icon = t.icon, iconOnly = true,
                            text = CurrencyText(t.id), sort = CurrencySort(t.id), tip = CurrencyTip(t.id),
                            headerTip = CurrencyHeaderTip(t.id), currency = t.id,
                        }, g.key)
                    end
                end
            else
                for _, col in ipairs(STATIC[g.key] or {}) do
                    if db.columns[col.key] ~= false then Add(col, g.key) end
                end
            end
        end
    end
    byKey.name = NAME_COL
    byKey.custom = CUSTOM_COL
    -- "last seen" sorting works even when its column is hidden
    LAST_COL = LAST_COL or STATIC.character[#STATIC.character]
    byKey.lastSeen = byKey.lastSeen or LAST_COL
    for _, col in ipairs(STATIC.character) do byKey[col.key] = byKey[col.key] or col end
    return cols
end

function Cols:Get(key)
    return byKey[key]
end

Cols.NAME = NAME_COL

-------------------------------------------------------------------------------
-- Filtered + sorted characters
-------------------------------------------------------------------------------
function Cols:List(ctx)
    local db = ctx.db
    local f = db.filters
    local list, hidden = {}, 0
    for key, c in pairs(ctx.data.characters) do
        if type(c) == "table" then
            c.key = c.key or key
            local keep = true
            if c.hidden then
                hidden = hidden + 1
                if not f.showHidden then keep = false end
            end
            if keep and f.onlyMaxLevel and (c.level or 0) < ctx.maxLevel and c.key ~= ctx.current then keep = false end
            if keep and f.showZeroRated == false and ((c.mplus and c.mplus.rating) or 0) <= 0 and c.key ~= ctx.current then
                keep = false
            end
            if keep then list[#list + 1] = c end
        end
    end
    local sortKey = db.sort.key or "lastSeen"
    local col = byKey[sortKey] or byKey.lastSeen or LAST_COL
    local desc = db.sort.desc and true or false
    if sortKey == "custom" then desc = false end
    local cur = db.pinCurrent and ctx.current
    local cache = {}
    for _, c in ipairs(list) do
        local ok, v = pcall(col.sort, c, ctx)
        cache[c] = ok and v or nil
    end
    table.sort(list, function(a, b)
        if cur then
            local ac, bc = a.key == cur, b.key == cur
            if ac ~= bc then return ac end
        end
        local va, vb = cache[a], cache[b]
        if va ~= vb then
            if va == nil then return false end
            if vb == nil then return true end
            if type(va) ~= type(vb) then va, vb = tostring(va), tostring(vb) end
            if desc then return va > vb end
            return va < vb
        end
        return (a.key or "") < (b.key or "")
    end)
    return list, hidden
end

-- totals for the footer
function Cols:Totals(ctx)
    local n, gold = 0, 0
    for _, c in pairs(ctx.data.characters) do
        n = n + 1
        gold = gold + (c.money or 0)
    end
    local w = ctx.data.warband
    return n, gold, (w and (w.updated or 0) > 0) and w.money or nil
end

Cols.Hex = Hex
Cols.COLORS = { green = GREEN, red = RED, grey = GREY, gold = GOLD, dim = DIM }
