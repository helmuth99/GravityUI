-------------------------------------------------------------------------------
-- GravityUI - Data Panels: further data texts + LibDataBroker sources
-- (item level, XP / reputation, professions, currencies, Mythic+, Great
-- Vault, volume, time played, combat, mail, difficulty, secondary stats,
-- speed, spacer). Helpers: DP.H (Texts.lua).
-------------------------------------------------------------------------------
local _, GUI = ...
local DP = GUI:GetModule("DataPanels")
if not DP or not DP.H then return end

local H = DP.H
local U = GUI.Utils

local type, pairs, ipairs, floor, max, min, format = type, pairs, ipairs, math.floor, math.max, math.min, string.format

local CHARACTER_CLICK = { button = "LeftButton", label = "Character", combat = false,
    fn = function() ToggleCharacter("PaperDollFrame") end }

-------------------------------------------------------------------------------
-- ITEM LEVEL
-------------------------------------------------------------------------------
-- WoW Forever only: without Blizzard's averages (API missing or nil / 0) the
-- own average of the equipped items (Core\ItemLevel.lua) as equipped and
-- overall value (4th value "own" = true: no best-in-bags value)
local function ItemLevels()
    local overall, equipped, pvp = H.Try(GetAverageItemLevel)
    if GUI.isForever then
        local o, e = H.Num(overall), H.Num(equipped)
        if not ((o and o > 0) or (e and e > 0)) then
            local avg = GUI.AverageItemLevel and GUI:AverageItemLevel("player")
            if avg and avg > 0 then return avg, avg, nil, true end
        end
    end
    return H.Num(overall), H.Num(equipped), H.Num(pvp)
end

DP:RegisterText("ilvl", {
    label = "Item Level", short = "iLvl", category = "Character",
    desc = "Average item level (equipped, overall or both).",
    events = { "PLAYER_AVG_ITEM_LEVEL_UPDATE", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_ENTERING_WORLD" },
    defaults = { show = "equipped", decimals = 1 },
    value = function(st)
        local overall, equipped = ItemLevels()
        if not overall then return nil end
        local f = "%." .. (st.decimals or 1) .. "f"
        if st.show == "overall" then return format(f, overall) end
        if st.show == "both" then return format(f .. " / " .. f, equipped or overall, overall) end
        return format(f, equipped or overall)
    end,
    -- WoW Forever: the own average waited for item data - show it once loaded
    init = GUI.isForever and function(def)
        GUI:On("ITEMLEVEL_DATA_LOADED", def, function()
            if DP:IsEnabled() and DP.usedTexts and DP.usedTexts.ilvl then DP:MarkDirty("ilvl") end
        end)
    end or nil,
    tooltip = function(tt)
        local overall, equipped, pvp, own = ItemLevels()
        if equipped then H.Tooltip2(tt, "Equipped", format("%.2f", equipped)) end
        if overall and not own then H.Tooltip2(tt, "Overall (best in bags)", format("%.2f", overall)) end
        if pvp and pvp > 0 then H.Tooltip2(tt, "PvP", format("%.2f", pvp)) end
    end,
    clicks = { CHARACTER_CLICK },
    settings = function(S, ref, set)
        S:Dropdown("Show", { { value = "equipped", text = "Equipped" }, { value = "overall", text = "Overall" }, { value = "both", text = "Equipped / overall" } },
            function() return ref().show end, set("show"))
        S:Slider("Decimals", 0, 2, 1, function() return ref().decimals end, set("decimals"))
    end,
})

-------------------------------------------------------------------------------
-- XP / REPUTATION (+ progress bar)
-------------------------------------------------------------------------------
local function AtMaxLevel()
    if IsPlayerAtEffectiveMaxLevel then return H.Bool(H.Try(IsPlayerAtEffectiveMaxLevel), false) end
    local lvl = H.Num(UnitLevel("player")) or 1
    local maxLvl = GetMaxLevelForPlayerExpansion and H.Num(H.Try(GetMaxLevelForPlayerExpansion)) or 80
    return lvl >= maxLvl
end

local function XPData()
    if AtMaxLevel() or (IsXPUserDisabled and H.Bool(H.Try(IsXPUserDisabled), false)) then return nil end
    local cur, mx = H.Num(UnitXP("player")), H.Num(UnitXPMax("player"))
    if not (cur and mx and mx > 0) then return nil end
    return { cur = cur, max = mx, rested = H.Num(H.Try(GetXPExhaustion)) or 0, level = H.Num(UnitLevel("player")) or 0 }
end

-- watched faction: plain / friendship / renown / paragon
local function RepData()
    if not (C_Reputation and C_Reputation.GetWatchedFactionData) then return nil end
    local d = H.Try(C_Reputation.GetWatchedFactionData)
    if type(d) ~= "table" or not H.Str(d.name) or not H.Num(d.factionID) or d.factionID == 0 then return nil end
    local out = { name = d.name, id = d.factionID }
    local reaction = H.Num(d.reaction) or 4
    local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[reaction]
    out.r, out.g, out.b = c and c.r or 0.3, c and c.g or 0.7, c and c.b or 1
    out.standing = _G["FACTION_STANDING_LABEL" .. reaction] or ""
    local lo, hi, cur = H.Num(d.currentReactionThreshold) or 0, H.Num(d.nextReactionThreshold) or 1, H.Num(d.currentStanding) or 0
    out.cur, out.max = cur - lo, max(1, hi - lo)
    if C_Reputation.IsMajorFaction and H.Bool(H.Try(C_Reputation.IsMajorFaction, d.factionID), false) and C_MajorFactions then
        local m = H.Try(C_MajorFactions.GetMajorFactionData, d.factionID)
        if type(m) == "table" then
            out.standing = format("Renown %d", H.Num(m.renownLevel) or 0)
            out.cur, out.max = H.Num(m.renownReputationEarned) or 0, max(1, H.Num(m.renownLevelThreshold) or 1)
            out.r, out.g, out.b = 0, 0.75, 0.95
        end
    elseif C_GossipInfo and C_GossipInfo.GetFriendshipReputation then
        local f = H.Try(C_GossipInfo.GetFriendshipReputation, d.factionID)
        if type(f) == "table" and H.Num(f.friendshipFactionID) and f.friendshipFactionID > 0 then
            out.standing = H.Str(f.reaction) or out.standing
            local flo, fhi, fcur = H.Num(f.reactionThreshold) or 0, H.Num(f.nextThreshold), H.Num(f.standing) or 0
            if fhi and fhi > flo then out.cur, out.max = fcur - flo, fhi - flo else out.cur, out.max = 1, 1 end
        end
    end
    if C_Reputation.IsFactionParagon and H.Bool(H.Try(C_Reputation.IsFactionParagon, d.factionID), false) then
        local value, threshold, _, pending = H.Try(C_Reputation.GetFactionParagonInfo, d.factionID)
        value, threshold = H.Num(value), H.Num(threshold)
        if value and threshold and threshold > 0 then
            out.standing = pending and "Paragon (reward ready)" or "Paragon"
            out.cur, out.max = value % threshold, threshold
        end
    end
    return out
end

local function XPRepMode(st)
    if st.mode == "xp" then return "xp" end
    if st.mode == "rep" then return "rep" end
    return XPData() and "xp" or "rep"
end

DP:RegisterText("xprep", {
    label = "XP", short = "XP", category = "Character",
    desc = "Experience below max level, otherwise the watched reputation. Optional progress bar.",
    events = { "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "UPDATE_EXHAUSTION", "UPDATE_FACTION",
               "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", "ENABLE_XP_GAIN", "DISABLE_XP_GAIN", "PLAYER_ENTERING_WORLD" },
    defaults = { mode = "auto", format = "percent", bar = true },
    value = function(st)
        if XPRepMode(st) == "xp" then
            local x = XPData()
            if not x then return "Max level", unpack(H.GREY) end
            local pct = x.cur / x.max * 100
            local text = (st.format == "values") and format("%s / %s", H.Short(x.cur), H.Short(x.max)) or format("%.1f%%", pct)
            if x.rested > 0 then text = text .. format(" |cff4d9fff(+%.0f%%)|r", min(150, x.rested / x.max * 100)) end
            return text, nil, nil, nil, "Lvl " .. x.level
        end
        local r = RepData()
        if not r then return "No faction watched", unpack(H.GREY) end
        local name = r.name
        if #name > 18 then name = name:sub(1, 17) .. "…" end
        local text = (st.format == "values") and format("%s / %s", H.Short(r.cur), H.Short(r.max))
            or format("%.0f%%", r.cur / r.max * 100)
        return text, nil, nil, nil, name
    end,
    progress = function(st)
        if XPRepMode(st) == "xp" then
            local x = XPData()
            if x then return x.cur, x.max, 0.58, 0.0, 0.55 end
            return nil
        end
        local r = RepData()
        if r then return r.cur, r.max, r.r, r.g, r.b end
        return nil
    end,
    tooltip = function(tt, st)
        local x = XPData()
        if x then
            H.Section(tt, "Experience")
            H.Tooltip2(tt, "Level " .. x.level, format("%s / %s (%.1f%%)", H.Thousands(x.cur), H.Thousands(x.max), x.cur / x.max * 100))
            H.Tooltip2(tt, "To next level", H.Thousands(x.max - x.cur))
            if x.rested > 0 then H.Tooltip2(tt, "Rested", H.Thousands(x.rested), 0.3, 0.62, 1) end
        end
        local r = RepData()
        if r then
            H.Section(tt, "Reputation")
            tt:AddLine(r.name, 1, 1, 1)
            H.Tooltip2(tt, r.standing, format("%s / %s", H.Thousands(r.cur), H.Thousands(r.max)), r.r, r.g, r.b)
        elseif not x then
            tt:AddLine("Watch a faction in the reputation panel to show it here.", unpack(H.GREY))
        end
        tt:AddLine(" ")
        H.Tooltip2(tt, "Showing", ({ auto = "XP, reputation at max level", xp = "Experience", rep = "Reputation" })[st.mode or "auto"] or "")
    end,
    clicks = {
        { button = "LeftButton", label = "Reputation", combat = false, fn = function() ToggleCharacter("ReputationFrame") end },
        { button = "RightButton", label = "Switch XP / reputation", fn = function()
            local st = DP:TextDB("xprep")
            st.mode = ({ auto = "xp", xp = "rep", rep = "auto" })[st.mode or "auto"] or "auto"
            DP:RenderKey("xprep")
            DP:RefreshTooltip()
        end },
    },
    settings = function(S, ref, set)
        S:Dropdown("Show", { { value = "auto", text = "XP, reputation at max level" }, { value = "xp", text = "Experience" }, { value = "rep", text = "Reputation" } },
            function() return ref().mode end, set("mode"))
        S:Dropdown("Format", { { value = "percent", text = "Percent" }, { value = "values", text = "Current / max" } },
            function() return ref().format end, set("format"))
        S:Toggle("Progress bar", function() return ref().bar end, set("bar"), "Thin bar along the bottom of the slot.")
    end,
})

-------------------------------------------------------------------------------
-- PROFESSIONS
-------------------------------------------------------------------------------
local function Professions()
    local out = {}
    local list = { H.Try(GetProfessions) }
    for i = 1, 5 do
        local idx = H.Num(list[i])
        if idx then
            local name, icon, rank, maxRank, _, _, skillLine = H.Try(GetProfessionInfo, idx)
            if H.Str(name) then
                out[#out + 1] = { slot = i, name = name, icon = icon, rank = H.Num(rank) or 0, max = H.Num(maxRank) or 0, line = H.Num(skillLine) }
            end
        end
    end
    return out
end

local function OpenProfession(n)
    local list = Professions()
    local p
    for _, e in ipairs(list) do
        if e.slot == n then p = e end
    end
    if not p or not p.line then
        GUI:Print("No profession in this slot.")
        return
    end
    if C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill then
        local info = C_TradeSkillUI.GetBaseProfessionInfo and H.Try(C_TradeSkillUI.GetBaseProfessionInfo)
        if ProfessionsFrame and ProfessionsFrame:IsShown() and info and info.professionID == p.line then
            C_TradeSkillUI.CloseTradeSkill()
        else
            C_TradeSkillUI.OpenTradeSkill(p.line)
        end
    end
end

DP:RegisterText("professions", {
    label = "Professions", short = "Prof", category = "Character",
    desc = "Your primary professions with skill. Click to open them.",
    events = { "SKILL_LINES_CHANGED", "TRADE_SKILL_LIST_UPDATE", "PLAYER_ENTERING_WORLD" },
    defaults = { names = false },
    value = function(st)
        local parts = {}
        for _, p in ipairs(Professions()) do
            if p.slot <= 2 then
                parts[#parts + 1] = H.Icon(p.icon) .. " " .. (st.names and (p.name .. " ") or "") .. p.rank
            end
        end
        if #parts == 0 then return "None", unpack(H.GREY) end
        return table.concat(parts, "  ")
    end,
    tooltip = function(tt)
        local list = Professions()
        if #list == 0 then tt:AddLine("You have not learned a profession.", unpack(H.GREY)) end
        for _, p in ipairs(list) do
            H.Tooltip2(tt, H.Icon(p.icon) .. " " .. p.name, format("%d / %d", p.rank, p.max))
        end
    end,
    clicks = {
        { button = "LeftButton", label = "First profession", combat = false, fn = function() OpenProfession(1) end },
        { button = "RightButton", label = "Second profession", combat = false, fn = function() OpenProfession(2) end },
        { button = "Shift-LeftButton", label = "Professions book", combat = false, fn = function()
            if ToggleProfessionsBook then ToggleProfessionsBook() end
        end },
    },
    settings = function(S, ref, set)
        S:Toggle("Show names", function() return ref().names end, set("names"))
    end,
})

-------------------------------------------------------------------------------
-- CURRENCIES (tracked in the backpack or chosen by id)
-------------------------------------------------------------------------------
local function ParseIDs(s)
    local out = {}
    for id in tostring(s or ""):gmatch("%d+") do
        out[#out + 1] = tonumber(id)
        if #out >= 6 then break end
    end
    return out
end

local function Currencies(st)
    local out = {}
    local ids = ParseIDs(st.ids)
    if #ids > 0 and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
        for _, id in ipairs(ids) do
            local c = H.Try(C_CurrencyInfo.GetCurrencyInfo, id)
            if type(c) == "table" and H.Str(c.name) then out[#out + 1] = c end
        end
    elseif C_CurrencyInfo and C_CurrencyInfo.GetBackpackCurrencyInfo then
        for i = 1, 6 do
            local b = H.Try(C_CurrencyInfo.GetBackpackCurrencyInfo, i)
            if type(b) ~= "table" then break end
            local c = b.currencyTypesID and H.Try(C_CurrencyInfo.GetCurrencyInfo, b.currencyTypesID)
            out[#out + 1] = (type(c) == "table" and H.Str(c.name)) and c or b
        end
    end
    return out
end

DP:RegisterText("currency", {
    label = "Currency", short = "Cur", category = "Character",
    desc = "Currencies you track in the backpack (Currency tab) or the ids you enter here.",
    events = { "CURRENCY_DISPLAY_UPDATE", "PLAYER_ENTERING_WORLD" },
    defaults = { ids = "" },
    noLabel = true,
    value = function(st)
        local parts = {}
        for _, c in ipairs(Currencies(st)) do
            parts[#parts + 1] = H.Icon(c.iconFileID) .. " " .. H.Thousands(H.Num(c.quantity) or 0)
        end
        if #parts == 0 then return "No currency tracked", unpack(H.GREY) end
        return table.concat(parts, "  ")
    end,
    tooltip = function(tt, st)
        local list = Currencies(st)
        if #list == 0 then
            tt:AddLine("Track currencies in the Currency tab (\"Show on backpack\")", unpack(H.GREY))
            tt:AddLine("or enter currency ids in the Data Texts settings.", unpack(H.GREY))
        end
        for _, c in ipairs(list) do
            local qty, mx = H.Num(c.quantity) or 0, H.Num(c.maxQuantity) or 0
            local right = H.Thousands(qty)
            if mx > 0 then
                local earned = (c.useTotalEarnedForMaxQty and H.Num(c.totalEarned)) or qty
                right = format("%s  (%s / %s)", right, H.Thousands(earned), H.Thousands(mx))
            end
            H.Tooltip2(tt, H.Icon(c.iconFileID) .. " " .. (c.name or "?"), right, 1, 1, 1)
            local week, weekMax = H.Num(c.quantityEarnedThisWeek), H.Num(c.maxWeeklyQuantity)
            if week and weekMax and weekMax > 0 then H.Tooltip2(tt, "   this week", format("%d / %d", week, weekMax)) end
        end
    end,
    clicks = {
        { button = "LeftButton", label = "Currencies", combat = false, fn = function() H.OpenCurrencies() end },
    },
    settings = function(S, ref, set)
        S:Edit("Currency ids", function() return ref().ids end, set("ids"), true,
            "Comma separated currency ids (up to 6). Empty = the currencies you show on the backpack.")
    end,
})

-------------------------------------------------------------------------------
-- MYTHIC+ / GREAT VAULT
-------------------------------------------------------------------------------
local function Initials(name)
    name = H.Str(name)
    if not name then return "?" end
    local out = ""
    for word in name:gmatch("[^%s%-:']+") do
        local first = word:sub(1, 1)
        if first:match("%u") or #out == 0 then out = out .. first:upper() end
    end
    return out ~= "" and out or name:sub(1, 3)
end

local function Keystone()
    if not C_MythicPlus then return nil end
    local map = H.Num(H.Try(C_MythicPlus.GetOwnedKeystoneChallengeMapID))
    local level = H.Num(H.Try(C_MythicPlus.GetOwnedKeystoneLevel))
    if not (map and level and level > 0) then return nil end
    local name = C_ChallengeMode and H.Try(C_ChallengeMode.GetMapUIInfo, map)
    return { map = map, level = level, name = H.Str(name) or "?" }
end

local function Score()
    return C_ChallengeMode and H.Num(H.Try(C_ChallengeMode.GetOverallDungeonScore)) or nil
end

local function ScoreColor(score)
    local c = C_ChallengeMode and C_ChallengeMode.GetDungeonScoreRarityColor and H.Try(C_ChallengeMode.GetDungeonScoreRarityColor, score)
    if c and c.GetRGB then return c:GetRGB() end
    return nil
end

local function ToggleVault()
    if H.LoadAddOn("Blizzard_WeeklyRewards") and WeeklyRewardsFrame then
        if WeeklyRewardsFrame:IsShown() then HideUIPanel(WeeklyRewardsFrame) else ShowUIPanel(WeeklyRewardsFrame) end
    end
end

local function ToggleMythic()
    if PVEFrame_ToggleFrame then PVEFrame_ToggleFrame("ChallengesFrame") end
end

local VAULT_ROWS = {
    { key = "Raid", label = "Raid" },
    { key = "Activities", label = "Dungeons" },
    { key = "World", label = "World" },
}

local function Vault()
    local rows, unlocked, total = {}, 0, 0
    if not (C_WeeklyRewards and C_WeeklyRewards.GetActivities and Enum and Enum.WeeklyRewardChestThresholdType) then return rows, 0, 0 end
    for _, r in ipairs(VAULT_ROWS) do
        local t = Enum.WeeklyRewardChestThresholdType[r.key]
        local acts = t and H.Try(C_WeeklyRewards.GetActivities, t)
        if type(acts) == "table" and #acts > 0 then
            table.sort(acts, function(a, b) return (a.index or 0) < (b.index or 0) end)
            local cells = {}
            for _, a in ipairs(acts) do
                local prog, need = H.Num(a.progress) or 0, H.Num(a.threshold) or 1
                total = total + 1
                if prog >= need then
                    unlocked = unlocked + 1
                    cells[#cells + 1] = "|cff4dff66" .. (H.Num(a.level) and a.level > 0 and ("+" .. a.level) or "done") .. "|r"
                else
                    cells[#cells + 1] = format("|cff9a9a9a%d/%d|r", min(prog, need), need)
                end
            end
            rows[#rows + 1] = { label = r.label, text = table.concat(cells, "  ") }
        end
    end
    return rows, unlocked, total
end

DP:RegisterText("mythicplus", {
    label = "Mythic+", short = "M+", category = "Character",
    retailOnly = true,   -- WoW Forever: no Mythic+
    desc = "Your keystone and / or Mythic+ rating. Tooltip: best runs this week and the Great Vault.",
    events = { "CHALLENGE_MODE_MAPS_UPDATE", "CHALLENGE_MODE_COMPLETED", "BAG_UPDATE_DELAYED", "WEEKLY_REWARDS_UPDATE",
               "MYTHIC_PLUS_CURRENT_AFFIX_UPDATE", "PLAYER_ENTERING_WORLD" },
    defaults = { show = "both" },
    init = function()
        if C_MythicPlus then
            if C_MythicPlus.RequestMapInfo then pcall(C_MythicPlus.RequestMapInfo) end
            if C_MythicPlus.RequestCurrentAffixes then pcall(C_MythicPlus.RequestCurrentAffixes) end
        end
    end,
    value = function(st)
        local key, score = Keystone(), Score()
        local keyText = key and format("+%d %s", key.level, Initials(key.name)) or "No key"
        if st.show == "key" then return keyText, (not key) and H.GREY[1] or nil, (not key) and H.GREY[2] or nil, (not key) and H.GREY[3] or nil end
        local sr, sg, sb = ScoreColor(score or 0)
        local scoreText = tostring(floor(score or 0))
        if st.show == "score" then return scoreText, sr, sg, sb end
        if sr then scoreText = DP.Hex(sr, sg, sb) .. scoreText .. "|r" end
        return keyText .. "  " .. scoreText
    end,
    tooltip = function(tt)
        local key, score = Keystone(), Score()
        H.Tooltip2(tt, "Keystone", key and format("%s +%d", key.name, key.level) or "none")
        local sr, sg, sb = ScoreColor(score or 0)
        H.Tooltip2(tt, "Rating", tostring(floor(score or 0)), sr, sg, sb)
        local runs = C_MythicPlus and C_MythicPlus.GetRunHistory and H.Try(C_MythicPlus.GetRunHistory, false, true)
        if type(runs) == "table" and #runs > 0 then
            table.sort(runs, function(a, b) return (a.level or 0) > (b.level or 0) end)
            H.Section(tt, "Best runs this week")
            for i = 1, min(8, #runs) do
                local r = runs[i]
                local name = C_ChallengeMode and H.Try(C_ChallengeMode.GetMapUIInfo, r.mapChallengeModeID)
                local c = r.completed and H.GREEN or H.GREY
                H.Tooltip2(tt, H.Str(name) or "?", "+" .. (r.level or 0), c[1], c[2], c[3])
            end
        end
        local rows = Vault()
        if #rows > 0 then
            H.Section(tt, "Great Vault")
            for _, r in ipairs(rows) do H.Tooltip2(tt, r.label, r.text, 1, 1, 1) end
        end
    end,
    clicks = {
        { button = "LeftButton", label = "Mythic+ dungeons", combat = false, fn = ToggleMythic },
        { button = "RightButton", label = "Great Vault", combat = false, fn = ToggleVault },
    },
    settings = function(S, ref, set)
        S:Dropdown("Show", { { value = "both", text = "Keystone and rating" }, { value = "key", text = "Keystone" }, { value = "score", text = "Rating" } },
            function() return ref().show end, set("show"))
    end,
})

DP:RegisterText("greatvault", {
    label = "Vault", short = "GV", category = "Character",
    retailOnly = true,   -- WoW Forever: no Great Vault
    desc = "Unlocked Great Vault slots this week (raid, dungeons, world).",
    events = { "WEEKLY_REWARDS_UPDATE", "CHALLENGE_MODE_COMPLETED", "PLAYER_ENTERING_WORLD" },
    value = function()
        local _, unlocked, total = Vault()
        if C_WeeklyRewards and C_WeeklyRewards.HasAvailableRewards and H.Bool(H.Try(C_WeeklyRewards.HasAvailableRewards), false) then
            return "Rewards ready", unpack(H.GREEN)
        end
        if total == 0 then return "–", unpack(H.GREY) end
        return format("%d/%d", unlocked, total)
    end,
    tooltip = function(tt)
        local rows = Vault()
        if #rows == 0 then tt:AddLine("No Great Vault data yet.", unpack(H.GREY)) end
        for _, r in ipairs(rows) do H.Tooltip2(tt, r.label, r.text, 1, 1, 1) end
    end,
    clicks = {
        { button = "LeftButton", label = "Great Vault", combat = false, fn = ToggleVault },
    },
})

-------------------------------------------------------------------------------
-- VOLUME
-------------------------------------------------------------------------------
local CHANNELS = {
    { key = "Master",   cvar = "Sound_MasterVolume",   label = "Master" },
    { key = "SFX",      cvar = "Sound_SFXVolume",      label = "Effects" },
    { key = "Music",    cvar = "Sound_MusicVolume",    label = "Music" },
    { key = "Ambience", cvar = "Sound_AmbienceVolume", label = "Ambience" },
    { key = "Dialog",   cvar = "Sound_DialogVolume",   label = "Dialog" },
}

local function Channel(st)
    for _, c in ipairs(CHANNELS) do
        if c.key == st.channel then return c end
    end
    return CHANNELS[1]
end

local function GetCV(name)
    local v = C_CVar and C_CVar.GetCVar and C_CVar.GetCVar(name) or (GetCVar and GetCVar(name))
    return tonumber(v)
end

local function SetCV(name, value)
    if C_CVar and C_CVar.SetCVar then C_CVar.SetCVar(name, tostring(value)) elseif SetCVar then SetCVar(name, tostring(value)) end
end

local function Muted()
    return (GetCV("Sound_EnableAllSound") or 1) == 0
end

DP:RegisterText("volume", {
    label = "Volume", short = "Vol", category = "System",
    desc = "Game volume. Mouse wheel changes it, left click mutes.",
    events = { "CVAR_UPDATE" },
    defaults = { channel = "Master" },
    wheelHint = "Volume ±5% (Shift: ±1%)",
    value = function(st)
        local c = Channel(st)
        local v = floor((GetCV(c.cvar) or 0) * 100 + 0.5)
        if Muted() then return "muted", unpack(H.RED) end
        return v .. "%", nil, nil, nil, c.key ~= "Master" and c.label or nil
    end,
    wheel = function(delta, st)
        local c = Channel(st)
        local step = IsShiftKeyDown() and 0.01 or 0.05
        SetCV(c.cvar, format("%.2f", U.Clamp((GetCV(c.cvar) or 0) + delta * step, 0, 1)))
    end,
    tooltip = function(tt)
        for _, c in ipairs(CHANNELS) do
            H.Tooltip2(tt, c.label, floor((GetCV(c.cvar) or 0) * 100 + 0.5) .. "%")
        end
        if Muted() then
            tt:AddLine(" ")
            tt:AddLine("All sound is muted.", unpack(H.RED))
        end
    end,
    clicks = {
        { button = "LeftButton", label = "Mute / unmute", fn = function() SetCV("Sound_EnableAllSound", Muted() and 1 or 0) end },
        { button = "RightButton", label = "Next channel", fn = function()
            local st = DP:TextDB("volume")
            local idx = 1
            for i, c in ipairs(CHANNELS) do if c.key == st.channel then idx = i end end
            st.channel = CHANNELS[idx % #CHANNELS + 1].key
            DP:RenderKey("volume")
        end },
    },
    settings = function(S, ref, set)
        local items = {}
        for _, c in ipairs(CHANNELS) do items[#items + 1] = { value = c.key, text = c.label } end
        S:Dropdown("Channel", items, function() return ref().channel end, set("channel"))
    end,
})

-------------------------------------------------------------------------------
-- TIME PLAYED (filled by /played; account-wide)
-------------------------------------------------------------------------------
local function PlayedEntry()
    return DP:GlobalDB().played[U.PlayerKey()]
end

-- stored values only grow while this character is online: entries of other
-- characters stay as saved, the own one counts from its stamp or this UI load
-- (whichever is later; PLAYER_LOGOUT - also on /reload - re-stamps it)
local LOAD_TIME = time()
local function PlayedNow(e, field, live)
    if not e or not tonumber(e[field]) then return nil end
    if not live then return e[field] end
    local from = max(tonumber(e.stamp) or LOAD_TIME, LOAD_TIME)
    return e[field] + max(0, time() - from)
end

DP:RegisterText("played", {
    label = "Played", short = "TP", category = "Character",
    desc = "Time played on this character (total or this level). Click to update it (/played).",
    events = { "TIME_PLAYED_MSG", "PLAYER_LEVEL_UP", "PLAYER_LOGOUT" },
    interval = 30,
    defaults = { level = false },
    onEvent = function(_, event, total, level)
        local e = PlayedEntry()
        if event == "TIME_PLAYED_MSG" then
            total, level = H.Num(total), H.Num(level)
            if not total then return end
            local _, class = UnitClass("player")
            DP:GlobalDB().played[U.PlayerKey()] = { total = total, level = level or 0, stamp = time(), class = class }
        elseif event == "PLAYER_LEVEL_UP" and e then
            e.level, e.stamp, e.total = 0, time(), PlayedNow(e, "total", true)
        elseif event == "PLAYER_LOGOUT" and e then
            e.total, e.level, e.stamp = PlayedNow(e, "total", true), PlayedNow(e, "level", true) or e.level, time()
        end
    end,
    value = function(st)
        local e = PlayedEntry()
        if not e then return "click", unpack(H.GREY) end
        local v = st.level and PlayedNow(e, "level", true) or PlayedNow(e, "total", true)
        return H.Duration(v or 0)
    end,
    tooltip = function(tt)
        local list, total = {}, 0
        local me = U.PlayerKey()
        for key, e in pairs(DP:GlobalDB().played) do
            local v = type(e) == "table" and PlayedNow(e, "total", key == me)
            if v then
                list[#list + 1] = { key = key, v = v, class = e.class }
                total = total + v
            end
        end
        table.sort(list, function(a, b) return a.v > b.v end)
        local e = PlayedEntry()
        if e then
            H.Tooltip2(tt, "This level", H.Duration(PlayedNow(e, "level", true) or 0))
            H.Tooltip2(tt, "Total", H.Duration(PlayedNow(e, "total", true) or 0))
        else
            tt:AddLine("No data yet: click to request it.", unpack(H.GREY))
        end
        if #list > 1 then
            H.Section(tt, "Characters")
            for i = 1, min(15, #list) do
                local c = list[i]
                H.Tooltip2(tt, H.ClassHex(c.class) .. c.key .. "|r", H.Duration(c.v), 1, 1, 1)
            end
            tt:AddLine(" ")
            H.Tooltip2(tt, "All characters", H.Duration(total), 1, 1, 1)
        end
    end,
    clicks = {
        { button = "LeftButton", label = "Update (/played)", fn = function() if RequestTimePlayed then RequestTimePlayed() end end },
        { button = "RightButton", label = "Total / this level", fn = function()
            local st = DP:TextDB("played")
            st.level = not st.level
            DP:RenderKey("played")
        end },
    },
    settings = function(S, ref, set)
        S:Toggle("This level instead of total", function() return ref().level end, set("level"))
    end,
})

-------------------------------------------------------------------------------
-- COMBAT (status + duration)
-------------------------------------------------------------------------------
local combatStart, lastFight

DP:RegisterText("combat", {
    label = "Combat", short = "Cmb", category = "General",
    desc = "In / out of combat with the duration of the current (or last) fight.",
    events = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" },
    interval = 1,
    onEvent = function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            combatStart = GetTime()
        elseif combatStart then
            lastFight = GetTime() - combatStart
            combatStart = nil
        end
    end,
    value = function()
        if combatStart then
            local s = floor(GetTime() - combatStart)
            return format("%d:%02d", floor(s / 60), s % 60), unpack(H.RED)
        end
        if lastFight then
            local s = floor(lastFight)
            return format("%d:%02d", floor(s / 60), s % 60), unpack(H.GREY)
        end
        return "–", unpack(H.GREY)
    end,
    tooltip = function(tt)
        tt:AddLine(combatStart and "In combat" or "Out of combat", 1, 1, 1)
        if lastFight then H.Tooltip2(tt, "Last fight", format("%.1f s", lastFight)) end
    end,
})

-------------------------------------------------------------------------------
-- MAIL
-------------------------------------------------------------------------------
DP:RegisterText("mail", {
    label = "Mail", short = "M", category = "General",
    desc = "Shows when new mail is waiting (senders in the tooltip).",
    events = { "UPDATE_PENDING_MAIL", "MAIL_CLOSED", "MAIL_INBOX_UPDATE", "PLAYER_ENTERING_WORLD" },
    value = function()
        if H.Bool(H.Try(HasNewMail), false) then return "New mail" end
        return "No mail", unpack(H.GREY)
    end,
    tooltip = function(tt)
        if not H.Bool(H.Try(HasNewMail), false) then
            tt:AddLine("No new mail.", unpack(H.GREY))
            return
        end
        local senders = { H.Try(GetLatestThreeSenders) }
        if #senders == 0 then tt:AddLine("You have unread mail.", 1, 1, 1) end
        for _, s in ipairs(senders) do if H.Str(s) then tt:AddLine(s, 1, 1, 1) end end
    end,
})

-------------------------------------------------------------------------------
-- DIFFICULTY
-------------------------------------------------------------------------------
local DUNGEON_DIFFS = { { 1, "Normal" }, { 2, "Heroic" }, { 23, "Mythic" } }
local RAID_DIFFS = { { 14, "Normal" }, { 15, "Heroic" }, { 16, "Mythic" } }

local function DiffName(id)
    local name = id and GetDifficultyInfo and H.Try(GetDifficultyInfo, id)
    return H.Str(name) or "?"
end

DP:RegisterText("difficulty", {
    label = "Difficulty", short = "Diff", category = "General",
    desc = "Difficulty of the current instance (your dungeon / raid settings in the world). Right click changes them.",
    events = { "PLAYER_DIFFICULTY_CHANGED", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE" },
    value = function()
        local _, instanceType, _, difficultyName, maxPlayers = H.Try(GetInstanceInfo)
        if instanceType and instanceType ~= "none" and H.Str(difficultyName) then
            local n = H.Num(maxPlayers)
            return difficultyName .. ((instanceType == "raid" and n and n > 0) and (" " .. n) or "")
        end
        local d = GetDungeonDifficultyID and H.Num(H.Try(GetDungeonDifficultyID))
        return DiffName(d), unpack(H.DIM)
    end,
    tooltip = function(tt)
        local name, instanceType, _, difficultyName = H.Try(GetInstanceInfo)
        if instanceType and instanceType ~= "none" then
            H.Tooltip2(tt, H.Str(name) or "Instance", H.Str(difficultyName) or "?")
            tt:AddLine(" ")
        end
        H.Tooltip2(tt, "Dungeon difficulty", DiffName(GetDungeonDifficultyID and H.Num(H.Try(GetDungeonDifficultyID))))
        H.Tooltip2(tt, "Raid difficulty", DiffName(GetRaidDifficultyID and H.Num(H.Try(GetRaidDifficultyID))))
    end,
    clicks = {
        { button = "RightButton", label = "Change difficulty", combat = false, fn = function(btn)
            local cur = GetDungeonDifficultyID and H.Num(H.Try(GetDungeonDifficultyID))
            local curRaid = GetRaidDifficultyID and H.Num(H.Try(GetRaidDifficultyID))
            local entries = { { title = "Dungeon Difficulty" } }
            for _, d in ipairs(DUNGEON_DIFFS) do
                entries[#entries + 1] = { text = d[2], checked = cur == d[1], fn = function() SetDungeonDifficultyID(d[1]) end }
            end
            entries[#entries + 1] = { title = "Raid Difficulty" }
            for _, d in ipairs(RAID_DIFFS) do
                entries[#entries + 1] = { text = d[2], checked = curRaid == d[1], fn = function() SetRaidDifficultyID(d[1]) end }
            end
            H.Menu(btn, entries)
        end },
    },
})

-------------------------------------------------------------------------------
-- SECONDARY STATS (secret in combat on Midnight: the last plain value stays)
-------------------------------------------------------------------------------
local function Vers()
    local cr = CR_VERSATILITY_DAMAGE_DONE
    if not (cr and GetCombatRatingBonus) then return nil end
    local a = H.Num(H.Try(GetCombatRatingBonus, cr))
    local b = GetVersatilityBonus and H.Num(H.Try(GetVersatilityBonus, cr)) or 0
    if not a then return nil end
    return a + (b or 0)
end

local STATS = {
    { key = "crit", label = "Crit", short = "C", fn = function() return H.Num(H.Try(GetCritChance)) end },
    { key = "haste", label = "Haste", short = "H", fn = function() return H.Num(H.Try(GetHaste)) end },
    { key = "mastery", label = "Mastery", short = "M", fn = function() return H.Num(H.Try(GetMasteryEffect)) end, retailOnly = true },
    { key = "versatility", label = "Versatility", short = "V", fn = Vers, retailOnly = true },
    { key = "leech", label = "Leech", short = "L", fn = function() return GetLifesteal and H.Num(H.Try(GetLifesteal)) end, retailOnly = true },
}

local function StatsTooltip(tt)
    for _, s in ipairs(STATS) do
        if GUI:ClientSupports(s) then   -- WoW Forever: no mastery / versatility / leech
            local v = s.fn()
            H.Tooltip2(tt, s.label, v and format("%.2f%%", v) or "–")
        end
    end
    if InCombatLockdown() then
        tt:AddLine(" ")
        tt:AddLine("Values may be hidden in combat; the last known value is shown.", unpack(H.GREY))
    end
end

for _, s in ipairs(STATS) do
    DP:RegisterText(s.key, {
        label = s.label, short = s.short, category = "Stats", retailOnly = s.retailOnly,
        desc = s.label .. " in percent.",
        events = { "COMBAT_RATING_UPDATE", "MASTERY_UPDATE", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_ENTERING_WORLD" },
        interval = 3,
        value = function()
            local v = s.fn()
            if not v then return nil end      -- secret / unavailable: keep the last value
            return format("%.1f%%", v)
        end,
        tooltip = StatsTooltip,
        clicks = { CHARACTER_CLICK },
    })
end

-------------------------------------------------------------------------------
-- SPEED
-------------------------------------------------------------------------------
DP:RegisterText("speed", {
    label = "Speed", short = "Spd", category = "Stats",
    desc = "Current movement speed in percent (run speed while standing).",
    interval = 0.25,
    value = function()
        local cur, run, flight, swim = H.Try(GetUnitSpeed, "player")
        cur, run = H.Num(cur), H.Num(run)
        if not cur then return nil end
        local base = BASE_MOVEMENT_SPEED or 7
        local v = cur > 0 and cur or (IsFlying() and H.Num(flight)) or (IsSwimming() and H.Num(swim)) or run or 0
        return format("%d%%", floor(v / base * 100 + 0.5))
    end,
})

-------------------------------------------------------------------------------
-- SPACER (keeps a gap even when empty slots collapse)
-------------------------------------------------------------------------------
DP:RegisterText("spacer", {
    label = "Spacer", short = "", category = "General", noLabel = true,
    desc = "An empty slot that keeps its space.",
    value = function() return "" end,
})

-------------------------------------------------------------------------------
-- LibDataBroker sources ("ldb:<name>"); the library comes with other addons,
-- which may load after this one: looked up lazily until found
-------------------------------------------------------------------------------
local LDB
local ldbDefs = {}
local HookLDB

local function LDBText(obj, st, name)
    local text = obj.text
    if text == nil and obj.value ~= nil then text = tostring(obj.value) .. (obj.suffix and (" " .. tostring(obj.suffix)) or "") end
    text = (text ~= nil) and tostring(text) or (obj.label or name)
    if st.stripColors then text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
    if st.icon and obj.icon then text = H.Icon(obj.icon) .. " " .. text end
    return text
end

local function GetLDB()
    if LDB then return LDB end
    local lib = LibStub and LibStub("LibDataBroker-1.1", true)
    if not (lib and lib.DataObjectIterator and lib.GetDataObjectByName) then return nil end
    LDB = lib
    HookLDB(lib)
    return LDB
end

function DP:ResolveDynamicText(key)
    if key:sub(1, 4) ~= "ldb:" or not GetLDB() then return nil end
    local name = key:sub(5)
    local obj = LDB:GetDataObjectByName(name)
    if not obj then return nil end
    local def = ldbDefs[key]
    if def and def.obj == obj then return def end
    def = {
        key = key, obj = obj, category = "Broker",
        label = obj.label or name, short = (obj.label or name):sub(1, 3),
        desc = "LibDataBroker source of another addon.",
        defaults = { icon = true, stripColors = false },
        value = function(st) return LDBText(obj, st, name) end,
        enter = function(btn)
            if obj.OnEnter then
                obj.OnEnter(btn)
                return true
            end
            if obj.OnTooltipShow then
                -- 12.2: protected tooltip / owner in combat (handled: no tooltip)
                if GUI.is122 and not GUI.TooltipUsable(GameTooltip, btn) then return true end
                local tt = DP:TooltipOwner(btn)
                tt:ClearLines()
                obj.OnTooltipShow(tt)
                tt:Show()
                return true
            end
            return false
        end,
        leave = function(btn)
            if obj.OnLeave then obj.OnLeave(btn) end
        end,
        onClick = function(btn, button)
            if obj.OnClick then obj.OnClick(btn, button) end
        end,
    }
    ldbDefs[key] = def
    return def
end

-- names of all broker objects (options dropdown)
function DP:LDBNames()
    local out = {}
    if not GetLDB() then return out end
    local ok, iter, state, first = pcall(LDB.DataObjectIterator, LDB)
    if not ok or type(iter) ~= "function" then return out end
    for name in iter, state, first do
        if type(name) == "string" then out[#out + 1] = name end
    end
    table.sort(out)
    return out
end

local function UsesKey(key)
    local used = DP.usedTexts   -- cached by DP:Subscribe
    return DP:IsEnabled() and used and used[key] and true or false
end

function HookLDB(lib)
    if not lib.RegisterCallback then return end
    lib.RegisterCallback(DP, "LibDataBroker_AttributeChanged", function(_, name, attr)
        if attr == "text" or attr == "value" or attr == "icon" or attr == "label" or attr == "suffix" then
            local key = "ldb:" .. tostring(name)
            if UsesKey(key) then DP:MarkDirty(key) end
        end
    end)
    lib.RegisterCallback(DP, "LibDataBroker_DataObjectCreated", function(_, name)
        local key = "ldb:" .. tostring(name)
        ldbDefs[key] = nil
        if UsesKey(key) then DP:QueueSubscriptions() end
    end)
end
GetLDB()
