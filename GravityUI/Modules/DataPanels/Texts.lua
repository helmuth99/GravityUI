-------------------------------------------------------------------------------
-- GravityUI - Data Panels: shared helpers + built-in data texts
--
-- Each text is registered with DP:RegisterText (see DataPanels.lua for the
-- definition format). Values that may be secret (combat restricted APIs)
-- go through Num()/Str() first: a secret value is never compared,
-- concatenated or formatted - the last known plain value is shown instead.
-------------------------------------------------------------------------------
local _, GUI = ...
local DP = GUI:GetModule("DataPanels")
if not DP then return end

local U = GUI.Utils
local T = GUI.Theme

local type, pairs, ipairs, floor, max, min, format = type, pairs, ipairs, math.floor, math.max, math.min, string.format
local issecretvalue = issecretvalue or function() return false end

-------------------------------------------------------------------------------
-- Helpers (DP.H)
-------------------------------------------------------------------------------
local H = {}
DP.H = H

-- plain number or nil (secret / missing / NaN)
function H.Num(v)
    if v == nil or issecretvalue(v) or type(v) ~= "number" or v ~= v then return nil end
    return v
end

-- plain non-empty string or nil
function H.Str(v)
    if v == nil or issecretvalue(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

-- plain boolean (secret -> fallback)
function H.Bool(v, fallback)
    if issecretvalue(v) then return fallback end
    if v == nil then return fallback end
    return v and true or false
end

-- call fn(...) protected; returns all of its results (nils kept) or nothing
local function PassOn(ok, ...)
    if not ok then return nil end
    return ...
end

function H.Try(fn, ...)
    if type(fn) ~= "function" then return nil end
    return PassOn(pcall(fn, ...))
end

function H.Hex(r, g, b) return DP.Hex(r, g, b) end

function H.Colorize(text, r, g, b)
    return DP.Hex(r, g, b) .. text .. "|r"
end

H.RED    = { 1, 0.27, 0.27 }
H.YELLOW = { 1, 0.82, 0.2 }
H.GREEN  = { 0.3, 1, 0.4 }
H.GREY   = { 0.6, 0.6, 0.6 }
H.DIM    = { 0.8, 0.8, 0.8 }

-- warning color for a value (higher = worse when `higherIsWorse`)
function H.Threshold(v, warn, bad, higherIsWorse)
    if not v or not DP:Thresholds() then return nil end
    if higherIsWorse then
        if v >= bad then return unpack(H.RED) end
        if v >= warn then return unpack(H.YELLOW) end
    else
        if v <= bad then return unpack(H.RED) end
        if v <= warn then return unpack(H.YELLOW) end
    end
    return nil
end

-- 1234567 -> "1,234,567"
function H.Thousands(n)
    n = floor(tonumber(n) or 0)
    if BreakUpLargeNumbers then
        local ok, s = pcall(BreakUpLargeNumbers, n)
        if ok and type(s) == "string" then return s end
    end
    local s = tostring(math.abs(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return (n < 0 and "-" or "") .. out
end

-- 1234567 -> "1.2M"
function H.Short(n)
    n = tonumber(n) or 0
    local a = math.abs(n)
    if a >= 1e9 then return format("%.2fB", n / 1e9) end
    if a >= 1e6 then return format("%.1fM", n / 1e6) end
    if a >= 1e4 then return format("%.0fK", n / 1e3) end
    if a >= 1e3 then return format("%.1fK", n / 1e3) end
    return tostring(floor(n))
end

local GOLD_HEX, SILVER_HEX, COPPER_HEX = "|cffffd100", "|cffc7c7cf", "|cffeda55f"
local COIN_ICON = {
    g = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t",
    s = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t",
    c = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t",
}
local COIN_HEX = { g = GOLD_HEX, s = SILVER_HEX, c = COPPER_HEX }

-- unit suffix: symbol "letter" (colored g/s/c, default), "icon" (coin), "none"
local function Coin(kind, symbol)
    if symbol == "icon" then return COIN_ICON[kind] end
    if symbol == "none" then return "" end
    return COIN_HEX[kind] .. kind .. "|r"
end

H.MONEY_SYMBOLS = {
    { value = "letter", text = "Letter (1,234g)" },
    { value = "icon",   text = "Coin icon" },
    { value = "none",   text = "Number only" },
}

-- copper -> text. coins: silver / copper too; short: 1.2M; symbol: see Coin
function H.Money(copper, coins, short, symbol)
    copper = floor(tonumber(copper) or 0)
    local neg = copper < 0
    copper = math.abs(copper)
    local g, s, c = floor(copper / 10000), floor((copper % 10000) / 100), copper % 100
    local text
    if short then
        text = H.Short(g) .. Coin("g", symbol)
    elseif coins then
        local sep = symbol == "none" and "." or " "
        text = H.Thousands(g) .. Coin("g", symbol) .. sep .. s .. Coin("s", symbol) .. sep .. c .. Coin("c", symbol)
    else
        text = H.Thousands(g) .. Coin("g", symbol)
    end
    return (neg and "-" or "") .. text
end

-- seconds -> "2d 4h" / "3h 12m" / "8m"
function H.Duration(sec)
    sec = tonumber(sec) or 0
    if sec <= 0 then return "0m" end
    local d, h, m = floor(sec / 86400), floor((sec % 86400) / 3600), floor((sec % 3600) / 60)
    if d > 0 then return format("%dd %dh", d, h) end
    if h > 0 then return format("%dh %dm", h, m) end
    return format("%dm", max(m, 1))
end

-- localized class name -> class token
local classByName = {}
for _, list in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
    for token, name in pairs(list) do classByName[name] = token end
end

function H.ClassToken(name)
    name = H.Str(name)
    if not name then return nil end
    if RAID_CLASS_COLORS and RAID_CLASS_COLORS[name] then return name end
    return classByName[name] or classByName[name:upper()]
end

function H.ClassHex(classOrName)
    local token = H.ClassToken(classOrName)
    local r, g, b = U.ClassColor(token)
    return DP.Hex(r, g, b)
end

function H.LevelHex(level)
    level = H.Num(level)
    if not level or not GetQuestDifficultyColor then return "|cffffffff" end
    local c = GetQuestDifficultyColor(level)
    return DP.Hex(c.r, c.g, c.b)
end

-- "Name-Realm" -> "Name" when the realm is the player's
local myRealm
function H.StripRealm(name)
    name = H.Str(name)
    if not name then return "" end
    myRealm = myRealm or (GetNormalizedRealmName and GetNormalizedRealmName())
    if myRealm then
        local short = name:gsub("%-" .. myRealm:gsub("%p", "%%%0") .. "$", "")
        return short
    end
    return name
end

function H.Icon(tex, size)
    if not tex then return "" end
    size = size or 14
    return format("|T%s:%d:%d:0:0:64:64:5:59:5:59|t", tostring(tex), size, size)
end

function H.Tooltip2(tt, left, right, rr, rg, rb)
    local r, g, b = DP:ValueColor()
    tt:AddDoubleLine(left, right, H.DIM[1], H.DIM[2], H.DIM[3], rr or r, rg or g, rb or b)
end

function H.Section(tt, text)
    tt:AddLine(" ")
    tt:AddLine(text, 1, 0.82, 0)
end

-- open a Blizzard panel that may be load-on-demand
function H.LoadAddOn(name)
    if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(name) then return true end
    if C_AddOns and C_AddOns.LoadAddOn then
        local ok, loaded = pcall(C_AddOns.LoadAddOn, name)
        return ok and loaded
    end
    return false
end

-- Whisper / invite (chat helpers moved into ChatFrameUtil in recent clients)
function H.Whisper(name)
    if not H.Str(name) then return end
    local fn = (ChatFrameUtil and ChatFrameUtil.SendTell) or ChatFrame_SendTell
    if fn then fn(name) end
end

function H.WhisperBNet(accountName)
    if not H.Str(accountName) then return end
    local fn = (ChatFrameUtil and ChatFrameUtil.SendBNetTell) or ChatFrame_SendBNetTell
    if fn then fn(accountName) end
end

function H.Invite(name)
    if not H.Str(name) then return end
    if C_PartyInfo and C_PartyInfo.InviteUnit then C_PartyInfo.InviteUnit(name)
    elseif InviteUnit then InviteUnit(name) end
end

function H.InviteBNet(gameAccountID)
    if H.Num(gameAccountID) and BNInviteFriend then BNInviteFriend(gameAccountID) end
end

function H.OpenCurrencies()
    if C_CurrencyInfo and C_CurrencyInfo.OpenCurrencyPanel then
        C_CurrencyInfo.OpenCurrencyPanel()
    else
        ToggleCharacter("TokenFrame")
    end
end

function H.InGroup(name)
    name = H.Str(name)
    if not name then return false end
    return (UnitInParty(name) or UnitInRaid(name)) and true or false
end

-- context menu (MenuUtil); entries = { { text, fn, checked, disabled, title, divider } }
function H.Menu(owner, entries)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        for _, e in ipairs(entries) do
            if e.title then
                root:CreateTitle(e.title)
            elseif e.divider then
                root:CreateDivider()
            elseif e.checked ~= nil then
                local b = root:CreateRadio(e.text, function() return e.checked end, function() e.fn() end)
                if e.disabled and b.SetEnabled then b:SetEnabled(false) end
            else
                local b = root:CreateButton(e.text, function() e.fn() end)
                if e.disabled and b.SetEnabled then b:SetEnabled(false) end
            end
        end
    end)
end

-------------------------------------------------------------------------------
-- Specialization API (moved to C_SpecializationInfo in recent clients)
-------------------------------------------------------------------------------
local CS = C_SpecializationInfo or {}
local GetSpec = CS.GetSpecialization or GetSpecialization
local GetSpecInfo = CS.GetSpecializationInfo or GetSpecializationInfo
local GetNumSpecs = CS.GetNumSpecializationsForClassID and function()
    local _, _, classID = UnitClass("player")
    return CS.GetNumSpecializationsForClassID(classID)
end or GetNumSpecializations
local GetLootSpec = CS.GetLootSpecialization or GetLootSpecialization
local SetLootSpec = CS.SetLootSpecialization or SetLootSpecialization

function H.Spec()
    local idx = H.Num(H.Try(GetSpec))
    if not idx or idx == 0 then return nil end
    local id, name, _, icon = H.Try(GetSpecInfo, idx)
    return idx, H.Num(id), H.Str(name), icon
end

function H.Specs()
    local out = {}
    local n = H.Num(H.Try(GetNumSpecs)) or 0
    for i = 1, n do
        local id, name, _, icon, role = H.Try(GetSpecInfo, i)
        if id then out[#out + 1] = { index = i, id = id, name = name, icon = icon, role = role } end
    end
    return out
end

function H.LootSpec()
    return H.Num(H.Try(GetLootSpec)) or 0
end

function H.SetLootSpec(id)
    if SetLootSpec then SetLootSpec(id) end
end

function H.SetSpec(index)
    local fn = CS.SetSpecialization or SetSpecialization
    if fn then fn(index) end
end

function H.SpecByID(id)
    if not GetSpecializationInfoByID or not id or id == 0 then return nil end
    local _, name, _, icon = H.Try(GetSpecializationInfoByID, id)
    return name, icon
end

-- talents window (Midnight: player spells frame)
function H.ToggleTalents()
    if PlayerSpellsUtil and PlayerSpellsUtil.ToggleClassTalentOrSpecFrame then
        PlayerSpellsUtil.ToggleClassTalentOrSpecFrame()
    elseif TogglePlayerSpellsFrame then
        TogglePlayerSpellsFrame()
    elseif ToggleTalentFrame then
        ToggleTalentFrame()
    end
end

-- saved talent loadouts of the current spec: list, active config id, starter active
function H.Loadouts()
    local out = {}
    local _, specID = H.Spec()
    if not (specID and C_ClassTalents and C_ClassTalents.GetConfigIDsBySpecID) then return out end
    local ids = H.Try(C_ClassTalents.GetConfigIDsBySpecID, specID) or {}
    for _, id in ipairs(ids) do
        local info = C_Traits and C_Traits.GetConfigInfo and H.Try(C_Traits.GetConfigInfo, id)
        if info and H.Str(info.name) then out[#out + 1] = { id = id, name = info.name } end
    end
    local active = C_ClassTalents.GetLastSelectedSavedConfigID and H.Num(H.Try(C_ClassTalents.GetLastSelectedSavedConfigID, specID))
    local starter = C_ClassTalents.GetStarterBuildActive and H.Bool(H.Try(C_ClassTalents.GetStarterBuildActive), false)
    return out, active, starter, specID
end

function H.LoadoutName()
    local list, active, starter = H.Loadouts()
    if starter then return TALENT_FRAME_DROP_DOWN_STARTER_BUILD or "Starter Build" end
    for _, l in ipairs(list) do
        if l.id == active then return l.name end
    end
    return nil
end

function H.LoadLoadout(configID)
    if not (C_ClassTalents and C_ClassTalents.LoadConfig) then return end
    local _, specID = H.Spec()
    local res = C_ClassTalents.LoadConfig(configID, true)
    if specID and C_ClassTalents.UpdateLastSelectedSavedConfigID and res ~= 0 then
        pcall(C_ClassTalents.UpdateLastSelectedSavedConfigID, specID, configID)
    end
end

-------------------------------------------------------------------------------
-- TIME
-------------------------------------------------------------------------------
local lockouts = { stamp = 0, raids = {}, bosses = {} }

local function ReadLockouts()
    wipe(lockouts.raids)
    wipe(lockouts.bosses)
    local n = H.Num(H.Try(GetNumSavedInstances)) or 0
    for i = 1, n do
        local name, _, reset, _, locked, extended, _, isRaid, _, diffName, numEnc, progress = H.Try(GetSavedInstanceInfo, i)
        reset = H.Num(reset)
        if H.Str(name) and reset and reset > 0 and (locked or extended) then
            lockouts.raids[#lockouts.raids + 1] = {
                name = name, reset = reset, diff = H.Str(diffName), raid = isRaid and true or false,
                done = H.Num(progress), total = H.Num(numEnc),
            }
        end
    end
    table.sort(lockouts.raids, function(a, b)
        if a.raid ~= b.raid then return a.raid end
        return a.name < b.name
    end)
    local nb = GetNumSavedWorldBosses and H.Num(H.Try(GetNumSavedWorldBosses)) or 0
    for i = 1, nb do
        local name, _, reset = H.Try(GetSavedWorldBossInfo, i)
        reset = H.Num(reset)
        if H.Str(name) and reset and reset > 0 then lockouts.bosses[#lockouts.bosses + 1] = { name = name, reset = reset } end
    end
    lockouts.read = GetTime()
end

local function RequestLockouts()
    if GetTime() - lockouts.stamp > 60 and RequestRaidInfo then
        lockouts.stamp = GetTime()
        RequestRaidInfo()
    end
end

-- 24 hours: own choice, or Blizzard's clock option ("Game setting")
local function Use24h(st)
    if st.gameClock then
        local CV = GUI.CVars
        if CV then return CV:GetBool("timeMgrUseMilitaryTime") and true or false end
        return GetCVarBool and GetCVarBool("timeMgrUseMilitaryTime") and true or false
    end
    return st.twentyFour and true or false
end

local function ClockText(h, m, s, st)
    local text
    if Use24h(st) then
        text = format("%02d:%02d", h, m)
        if st.seconds and s then text = text .. format(":%02d", s) end
    else
        local suffix = h >= 12 and " PM" or " AM"
        local h12 = h % 12
        if h12 == 0 then h12 = 12 end
        text = format("%d:%02d", h12, m)
        if st.seconds and s then text = text .. format(":%02d", s) end
        text = text .. suffix
    end
    return text
end

local function LocalClock(st)
    local t = date("*t")
    return ClockText(t.hour, t.min, t.sec, st)
end

local function RealmClock(st)
    local h, m = GetGameTime()
    return ClockText(h or 0, m or 0, nil, st)
end

DP:RegisterText("time", {
    label = "Time", short = "T", category = "General",
    desc = "Local or realm time. Tooltip: resets, saved raids / dungeons and world bosses.",
    interval = 1,
    events = { "UPDATE_INSTANCE_INFO" },
    defaults = { realm = false, twentyFour = true, seconds = false, gameClock = false },
    onEvent = function() ReadLockouts() end,
    value = function(st)
        return st.realm and RealmClock(st) or LocalClock(st)
    end,
    tooltip = function(tt, st)
        RequestLockouts()
        if not lockouts.read then ReadLockouts() end
        H.Tooltip2(tt, "Local time", LocalClock(st))
        H.Tooltip2(tt, "Realm time", RealmClock(st))
        local daily = C_DateAndTime and H.Num(H.Try(C_DateAndTime.GetSecondsUntilDailyReset))
        local weekly = C_DateAndTime and H.Num(H.Try(C_DateAndTime.GetSecondsUntilWeeklyReset))
        if daily or weekly then tt:AddLine(" ") end
        if daily then H.Tooltip2(tt, "Daily reset", H.Duration(daily)) end
        if weekly then H.Tooltip2(tt, "Weekly reset", H.Duration(weekly)) end
        if #lockouts.raids > 0 then
            H.Section(tt, "Saved Instances")
            for _, l in ipairs(lockouts.raids) do
                local name = l.diff and format("%s |cff9a9a9a(%s)|r", l.name, l.diff) or l.name
                if l.done and l.total and l.total > 0 then name = format("%s  %d/%d", name, l.done, l.total) end
                H.Tooltip2(tt, name, H.Duration(l.reset))
            end
        end
        if #lockouts.bosses > 0 then
            H.Section(tt, "World Bosses")
            for _, b in ipairs(lockouts.bosses) do H.Tooltip2(tt, b.name, H.Duration(b.reset)) end
        end
    end,
    clicks = {
        { button = "LeftButton", label = "Calendar", combat = false, fn = function()
            if ToggleCalendar then ToggleCalendar()
            elseif H.LoadAddOn("Blizzard_Calendar") and Calendar_Toggle then Calendar_Toggle() end
        end },
        { button = "RightButton", label = "Clock & stopwatch", combat = false, fn = function()
            if ToggleTimeManager then ToggleTimeManager()
            elseif H.LoadAddOn("Blizzard_TimeManager") and TimeManager_Toggle then TimeManager_Toggle() end
        end },
    },
    settings = function(S, ref, set)
        S:Toggle("Realm time", function() return ref().realm end, set("realm"), "Off: local time of your computer.")
        S:Dropdown("Time format", { { value = "game", text = "Game setting" }, { value = "24h", text = "24 hours" },
                { value = "12h", text = "12 hours" } },
            function()
                local st = ref()
                if st.gameClock then return "game" end
                return st.twentyFour and "24h" or "12h"
            end,
            function(v)
                if v == "game" then
                    set("gameClock")(true)
                else
                    ref().gameClock = false
                    set("twentyFour")(v == "24h")
                end
            end,
            "Game setting: follows Blizzard's 24-hour clock option (Clock / stopwatch menu, CVar timeMgrUseMilitaryTime).")
        S:Toggle("Show seconds", function() return ref().seconds end, set("seconds"))
    end,
})

-------------------------------------------------------------------------------
-- SYSTEM: FPS / latency
-------------------------------------------------------------------------------
local function Latency()
    local _, _, home, world = H.Try(GetNetStats)
    return H.Num(home) or 0, H.Num(world) or 0
end

-- UpdateAddOnMemoryUsage walks every addon's heap (slow): measured at most
-- every 10 s, the tooltip reuses the last result in between (Shift presses)
local MEM_CACHE = 10
local memList, memTotal, memAt = {}, 0, nil
local function MemSort(a, b) return a.kb > b.kb end
local function Mem(kb) return kb > 1024 and format("%.1f MB", kb / 1024) or format("%.0f KB", kb) end

local function MemoryTop(tt)
    if not (UpdateAddOnMemoryUsage and C_AddOns and C_AddOns.GetNumAddOns and GetAddOnMemoryUsage) then return end
    if InCombatLockdown() then
        tt:AddLine("Addon memory is not measured in combat.", unpack(H.GREY))
        return
    end
    local now = GetTime()
    if not memAt or now - memAt >= MEM_CACHE then
        memAt = now
        UpdateAddOnMemoryUsage()
        wipe(memList)
        local total = 0
        for i = 1, C_AddOns.GetNumAddOns() do
            local kb = H.Num(GetAddOnMemoryUsage(i))
            if kb and kb > 0 then
                local name = C_AddOns.GetAddOnInfo(i)
                memList[#memList + 1] = { name = name, kb = kb }
                total = total + kb
            end
        end
        table.sort(memList, MemSort)
        memTotal = total
    end
    local list, total = memList, memTotal
    H.Section(tt, "Addon Memory")
    for i = 1, min(10, #list) do H.Tooltip2(tt, list[i].name, Mem(list[i].kb)) end
    H.Tooltip2(tt, "Total", Mem(total))
end

local function SystemTooltip(tt)
    local fps = H.Num(GetFramerate()) or 0
    local inKB, outKB, home, world = H.Try(GetNetStats)
    H.Tooltip2(tt, "Framerate", format("%d fps", floor(fps + 0.5)))
    H.Tooltip2(tt, "Home latency", format("%d ms", H.Num(home) or 0))
    H.Tooltip2(tt, "World latency", format("%d ms", H.Num(world) or 0))
    if H.Num(inKB) and H.Num(outKB) then
        H.Tooltip2(tt, "Bandwidth in / out", format("%.2f / %.2f KB/s", inKB, outKB))
    end
    if IsShiftKeyDown() then
        MemoryTop(tt)
    else
        tt:AddLine(" ")
        tt:AddLine("Hold Shift for addon memory.", unpack(H.GREY))
    end
end

local FPS_CLICKS = {
    { button = "RightButton", label = "Collect Lua garbage", fn = function()
        local before = collectgarbage("count")
        collectgarbage("collect")
        GUI:Printf("Freed %.1f MB of Lua memory.", (before - collectgarbage("count")) / 1024)
    end },
}

DP:RegisterText("fps", {
    label = "FPS", short = "F", category = "System",
    desc = "Frames per second (red below 30).",
    interval = 1,
    value = function()
        local fps = floor((H.Num(GetFramerate()) or 0) + 0.5)
        return tostring(fps), H.Threshold(fps, 60, 30, false)
    end,
    tooltip = SystemTooltip,
    clicks = FPS_CLICKS,
})

DP:RegisterText("ms", {
    label = "MS", short = "L", category = "System",
    desc = "Latency in milliseconds (yellow above 100, red above 150).",
    interval = 5,
    defaults = { source = "world" },
    value = function(st)
        local home, world = Latency()
        local ms = (st.source == "home" and home) or (st.source == "max" and max(home, world)) or world
        if ms == 0 then ms = max(home, world) end
        return tostring(ms), H.Threshold(ms, 100, 150, true)
    end,
    tooltip = SystemTooltip,
    clicks = FPS_CLICKS,
    settings = function(S, ref, set)
        S:Dropdown("Latency shown", { { value = "world", text = "World" }, { value = "home", text = "Home" }, { value = "max", text = "Higher of both" } },
            function() return ref().source end, set("source"),
            "World latency: combat and other players. Home latency: chat, auction house and other realm services.")
    end,
})

DP:RegisterText("system", {
    label = "System", short = "Sys", category = "System",
    desc = "FPS and latency in one slot.",
    interval = 1, noLabel = true,
    value = function()
        local fps = floor((H.Num(GetFramerate()) or 0) + 0.5)
        local home, world = Latency()
        local ms = world > 0 and world or home
        local fr, fg, fb = H.Threshold(fps, 60, 30, false)
        local mr, mg, mb = H.Threshold(ms, 100, 150, true)
        local vr, vg, vb = DP:ValueColor()
        local lr, lg, lb = DP:LabelColor()
        return DP.Hex(fr or vr, fg or vg, fb or vb) .. fps .. "|r" .. DP.Hex(lr, lg, lb) .. " fps  |r"
            .. DP.Hex(mr or vr, mg or vg, mb or vb) .. ms .. "|r" .. DP.Hex(lr, lg, lb) .. " ms|r"
    end,
    tooltip = SystemTooltip,
    clicks = FPS_CLICKS,
})

-------------------------------------------------------------------------------
-- GOLD (account-wide per character, session change, warband bank, token)
-------------------------------------------------------------------------------
local session = { start = nil }

local function Money()
    return H.Num(H.Try(GetMoney)) or 0
end

local CLIENT = GUI.isForever and "forever" or "retail"

local function SaveGold()
    local g = DP:GlobalDB()
    g.gold = g.gold or {}
    local _, class = UnitClass("player")
    g.gold[U.PlayerKey()] = { money = Money(), class = class, client = CLIENT }
    -- WoW Forever: older versions saved this character under other keys
    -- ("Name -", "Name <server>"): those leftovers go (re-saved on login)
    if GUI.isForever then
        local me, own = U.PlayerKey(), UnitName("player")
        if type(own) == "string" and own ~= "" and not (issecretvalue and issecretvalue(own)) then
            for key, d in pairs(g.gold) do
                if key ~= me and not (type(d) == "table" and d.client) and not tostring(key):match("^.- %- .+$")
                    and tostring(key):sub(1, #own + 1) == own .. " " then
                    g.gold[key] = nil
                end
            end
        end
    end
end

-- characters of this game client only (WoW Forever and Retail keep their own
-- gold). Entries saved before the client was stored: Retail keys are
-- "Name - Realm", Forever keys have no realm part.
local function SameClient(key, d)
    local c = type(d) == "table" and d.client or nil
    if c then return c == CLIENT end
    local retail = tostring(key):match("^.- %- .+$") ~= nil
    return retail == (CLIENT == "retail")
end

local function WarbandMoney()
    if not GUI:HasFeature("warbank") then return nil end   -- WoW Forever: no warband bank
    if not (C_Bank and C_Bank.FetchDepositedMoney and Enum and Enum.BankType and Enum.BankType.Account) then return nil end
    return H.Num(H.Try(C_Bank.FetchDepositedMoney, Enum.BankType.Account))
end

local function SplitKey(key)
    local name, realm = tostring(key):match("^(.-) %- (.+)$")
    return name or tostring(key), realm or ""
end

DP:RegisterText("gold", {
    label = "Gold", short = "G", category = "Character",
    desc = "Gold of this character. Tooltip: session change, all characters, warband bank, WoW Token.",
    events = { "PLAYER_MONEY", "ACCOUNT_MONEY", "PLAYER_TRADE_MONEY", "SEND_MAIL_MONEY_CHANGED", "SEND_MAIL_COD_CHANGED", "PLAYER_ENTERING_WORLD" },
    defaults = { coins = false, short = false, symbol = "letter", warband = true, token = true },
    init = function()
        session.start = Money()
        SaveGold()
    end,
    onEvent = function(_, event)
        if event ~= "ACCOUNT_MONEY" then SaveGold() end
    end,
    value = function(st)
        return H.Money(Money(), st.coins, st.short, st.symbol)
    end,
    tooltip = function(tt, st)
        local money = Money()
        H.Tooltip2(tt, "This character", H.Money(money, true), 1, 1, 1)
        if session.start then
            local diff = money - session.start
            if diff ~= 0 then
                local c = diff > 0 and H.GREEN or H.RED
                H.Tooltip2(tt, diff > 0 and "Earned this session" or "Spent this session", H.Money(diff, true), c[1], c[2], c[3])
            end
        end
        local list, total = {}, 0
        for key, d in pairs(DP:GlobalDB().gold or {}) do
            if SameClient(key, d) then
                local m = type(d) == "table" and tonumber(d.money) or tonumber(d) or 0
                list[#list + 1] = { key = key, money = m, class = type(d) == "table" and d.class or nil }
                total = total + m
            end
        end
        if #list > 1 then
            table.sort(list, function(a, b) return a.money > b.money end)
            H.Section(tt, "Characters")
            local me = U.PlayerKey()
            local shown = 0
            for _, c in ipairs(list) do
                shown = shown + 1
                if shown > 15 and c.key ~= me then break end
                local name, realm = SplitKey(c.key)
                local left = format("%s%s%s|r |cff8a8a8a%s|r", c.key == me and "• " or "", H.ClassHex(c.class), name, realm)
                H.Tooltip2(tt, left, H.Money(c.money), 1, 1, 1)
            end
        end
        local wb = st.warband ~= false and WarbandMoney()
        if wb and wb > 0 then
            H.Section(tt, "Warband Bank")
            H.Tooltip2(tt, "Deposited", H.Money(wb), 1, 1, 1)
            total = total + wb
        end
        if #list > 1 or (wb and wb > 0) then
            tt:AddLine(" ")
            H.Tooltip2(tt, "Total", H.Money(total), 1, 1, 1)
        end
        if st.token ~= false and not GUI.isForever and C_WowTokenPublic and C_WowTokenPublic.GetCurrentMarketPrice then
            local price = H.Num(H.Try(C_WowTokenPublic.GetCurrentMarketPrice))
            tt:AddLine(" ")
            if price and price > 0 then
                H.Tooltip2(tt, "WoW Token", H.Money(price), 1, 1, 1)
            else
                H.Tooltip2(tt, "WoW Token", "updating…", unpack(H.GREY))
                if C_WowTokenPublic.UpdateMarketPrice then pcall(C_WowTokenPublic.UpdateMarketPrice) end
            end
        end
    end,
    clicks = {
        { button = "LeftButton", label = "Currencies", combat = false, fn = function() H.OpenCurrencies() end },
        { button = "RightButton", label = "Bags", fn = function() ToggleAllBags() end },
        { button = "MiddleButton", label = "Manage characters", fn = function(btn)
            local entries = { { title = "Remove a character" } }
            local me = U.PlayerKey()
            local keys = {}
            for key, d in pairs(DP:GlobalDB().gold or {}) do
                if SameClient(key, d) then keys[#keys + 1] = key end
            end
            table.sort(keys)
            for _, key in ipairs(keys) do
                local d = DP:GlobalDB().gold[key]
                local name, realm = SplitKey(key)
                entries[#entries + 1] = {
                    text = format("%s%s|r - %s  (%s)", H.ClassHex(type(d) == "table" and d.class), name, realm,
                        H.Money(type(d) == "table" and d.money or 0)),
                    disabled = key == me,
                    fn = function()
                        DP:GlobalDB().gold[key] = nil
                        GUI:Print("Removed the gold data of " .. key .. ".")
                    end,
                }
            end
            entries[#entries + 1] = { divider = true }
            entries[#entries + 1] = { text = "|cffff6666Remove all others|r", fn = function()
                -- only this client's characters (the other client's stay)
                local gold = DP:GlobalDB().gold or {}
                for key, d in pairs(gold) do
                    if key ~= me and SameClient(key, d) then gold[key] = nil end
                end
                GUI:Print("Removed the gold data of all other characters.")
            end }
            H.Menu(btn, entries)
        end },
    },
    settings = function(S, ref, set)
        S:Toggle("Show silver and copper", function() return ref().coins end, set("coins"))
        S:Toggle("Short numbers (1.2M)", function() return ref().short end, set("short"))
        S:Dropdown("Gold symbol", H.MONEY_SYMBOLS, function() return ref().symbol or "letter" end, set("symbol"),
            "What follows the number: the colored letter g, a gold coin icon, or nothing.")
        if GUI:HasFeature("warbank") then
            S:Toggle("Warband bank in tooltip", function() return ref().warband end, set("warband"))
        end
        if not GUI.isForever then
            S:Toggle("WoW Token price in tooltip", function() return ref().token end, set("token"))
        end
    end,
})

-------------------------------------------------------------------------------
-- DURABILITY
-------------------------------------------------------------------------------
local DURA_SLOTS = {
    { 1, "Head" }, { 3, "Shoulder" }, { 5, "Chest" }, { 6, "Waist" }, { 7, "Legs" }, { 8, "Feet" },
    { 9, "Wrist" }, { 10, "Hands" }, { 16, "Main Hand" }, { 17, "Off Hand" },
}

local function Durability()
    local lowest, sum, n = 100, 0, 0
    for _, s in ipairs(DURA_SLOTS) do
        local cur, maxV = GetInventoryItemDurability(s[1])
        cur, maxV = H.Num(cur), H.Num(maxV)
        if cur and maxV and maxV > 0 then
            local pct = cur / maxV * 100
            lowest = min(lowest, pct)
            sum, n = sum + pct, n + 1
        end
    end
    return lowest, n > 0 and (sum / n) or 100
end

local function RepairCost()
    if not (C_TooltipInfo and C_TooltipInfo.GetInventoryItem) then return nil end
    local total = 0
    for _, s in ipairs(DURA_SLOTS) do
        local data = H.Try(C_TooltipInfo.GetInventoryItem, "player", s[1])
        local cost = data and H.Num(data.repairCost)
        if cost then total = total + cost end
    end
    return total
end

DP:RegisterText("durability", {
    label = "Durability", short = "Dur", category = "Character",
    desc = "Durability of your equipment (lowest item or average). Quality of Life > General > Low "
        .. "durability warning adds an on-screen alert.",
    events = { "UPDATE_INVENTORY_DURABILITY", "PLAYER_EQUIPMENT_CHANGED", "MERCHANT_CLOSED", "PLAYER_ENTERING_WORLD" },
    defaults = { mode = "lowest", warn = 50, critical = 25 },
    value = function(st)
        local lowest, avg = Durability()
        local v = (st.mode == "average") and avg or lowest
        return format("%d%%", floor(v + 0.5)), H.Threshold(v, st.warn or 50, st.critical or 25, false)
    end,
    tooltip = function(tt, st)
        for _, s in ipairs(DURA_SLOTS) do
            local cur, maxV = GetInventoryItemDurability(s[1])
            cur, maxV = H.Num(cur), H.Num(maxV)
            if cur and maxV and maxV > 0 then
                local pct = cur / maxV * 100
                local r, g, b = H.Threshold(pct, st.warn or 50, st.critical or 25, false)
                if not r then r, g, b = unpack(H.GREEN) end
                H.Tooltip2(tt, s[2], format("%d%%", floor(pct + 0.5)), r, g, b)
            end
        end
        local cost = RepairCost()
        if cost and cost > 0 then
            tt:AddLine(" ")
            H.Tooltip2(tt, "Repair cost", H.Money(cost, true), 1, 1, 1)
        end
    end,
    clicks = {
        { button = "LeftButton", label = "Character", combat = false, fn = function() ToggleCharacter("PaperDollFrame") end },
    },
    settings = function(S, ref, set)
        S:Dropdown("Show", { { value = "lowest", text = "Lowest item" }, { value = "average", text = "Average" } },
            function() return ref().mode end, set("mode"))
        S:Skip()
        S:Slider("Warning below", 10, 90, 5, function() return ref().warn end, set("warn"),
            "Yellow value (needs \"Warning colors\" above). For an on-screen alert see Quality of Life > General > Low "
            .. "durability warning.", "%d%%")
        S:Slider("Critical below", 5, 50, 5, function() return ref().critical end, set("critical"),
            "Red value (needs \"Warning colors\" above).", "%d%%")
    end,
})

-------------------------------------------------------------------------------
-- BAGS
-------------------------------------------------------------------------------
local function BagRange()
    local last = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or ((NUM_BAG_SLOTS or 4) + 1))
    return 0, last
end

local function BagSpace()
    local free, total, rFree, rTotal = 0, 0, 0, 0
    local first, last = BagRange()
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if GUI.isForever then reagent = nil end   -- WoW Forever: no reagent bag (slot 5 is a normal bag)
    for bag = first, last do
        local t = H.Num(C_Container.GetContainerNumSlots(bag)) or 0
        if t > 0 then
            local f = H.Num((C_Container.GetContainerNumFreeSlots(bag))) or 0
            if bag == reagent then
                rFree, rTotal = rFree + f, rTotal + t
            else
                free, total = free + f, total + t
            end
        end
    end
    return free, total, rFree, rTotal
end

DP:RegisterText("bags", {
    label = "Bags", short = "B", category = "Character",
    desc = "Bag space (reagent bag counted separately).",
    events = { "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD" },
    defaults = { format = "usedtotal" },
    value = function(st)
        local free, total = BagSpace()
        local used = total - free
        local r, g, b
        if total > 0 then r, g, b = H.Threshold(free, 10, 3, false) end
        if st.format == "free" then return tostring(free), r, g, b end
        if st.format == "used" then return tostring(used), r, g, b end
        return format("%d/%d", used, total), r, g, b
    end,
    tooltip = function(tt)
        local first, last = BagRange()
        for bag = first, last do
            local t = H.Num(C_Container.GetContainerNumSlots(bag)) or 0
            if t > 0 then
                local f = H.Num((C_Container.GetContainerNumFreeSlots(bag))) or 0
                local name = H.Str(C_Container.GetBagName and C_Container.GetBagName(bag)) or (bag == 0 and "Backpack" or ("Bag " .. bag))
                local pct = (t - f) / t
                local c = (pct > 0.9 and H.RED) or (pct > 0.75 and H.YELLOW) or H.GREEN
                H.Tooltip2(tt, name, format("%d / %d", t - f, t), c[1], c[2], c[3])
            end
        end
        local free, total, rFree, rTotal = BagSpace()
        tt:AddLine(" ")
        H.Tooltip2(tt, "Free slots", tostring(free) .. (rTotal > 0 and format("  (+%d reagent)", rFree) or ""), 1, 1, 1)
        if total == 0 then return end
    end,
    clicks = {
        { button = "LeftButton", label = "Bags", fn = function() ToggleAllBags() end },
    },
    settings = function(S, ref, set)
        S:Dropdown("Format", { { value = "usedtotal", text = "Used / total" }, { value = "used", text = "Used" }, { value = "free", text = "Free" } },
            function() return ref().format end, set("format"))
    end,
})

-------------------------------------------------------------------------------
-- COORDINATES / LOCATION
-------------------------------------------------------------------------------
local function PlayerXY()
    local map = C_Map.GetBestMapForUnit("player")
    map = H.Num(map)
    if not map then return nil end
    local pos = H.Try(C_Map.GetPlayerMapPosition, map, "player")
    if not pos then return nil end
    local x, y = pos:GetXY()
    x, y = H.Num(x), H.Num(y)
    if not x or (x == 0 and y == 0) then return nil end
    return x * 100, y * 100
end
H.PlayerXY = PlayerXY

local PVP_COLORS = {
    sanctuary = { 0.41, 0.8, 0.94 }, friendly = { 0.1, 1, 0.1 }, hostile = { 1, 0.1, 0.1 },
    contested = { 1, 0.7, 0 }, combat = { 1, 0.1, 0.1 }, arena = { 1, 0.1, 0.1 },
}

function H.ZoneColor()
    local pvp = C_PvP and C_PvP.GetZonePVPInfo and H.Try(C_PvP.GetZonePVPInfo) or (GetZonePVPInfo and GetZonePVPInfo())
    local c = PVP_COLORS[pvp or ""]
    if c then return c[1], c[2], c[3] end
    return 1, 0.93, 0.76
end

local function LocationTooltip(tt)
    local zone, sub = H.Str(GetRealZoneText and GetRealZoneText() or GetZoneText()), H.Str(GetSubZoneText())
    if zone then tt:AddLine(zone, H.ZoneColor()) end
    if sub and sub ~= zone then tt:AddLine(sub, unpack(H.DIM)) end
    local x, y = PlayerXY()
    tt:AddLine(" ")
    if x then
        H.Tooltip2(tt, "Coordinates", format("%.1f, %.1f", x, y))
    else
        H.Tooltip2(tt, "Coordinates", "not available here", unpack(H.GREY))
    end
end

local MAP_CLICK = { button = "LeftButton", label = "World map", combat = false, fn = function() ToggleWorldMap() end }

-- coordinates: format string per decimal count cached, and the text is only
-- formatted again when the position (or decimals) changed (5 Hz text; the
-- ticker only runs it while a coords slot is visible, see KeyVisible in
-- DataPanels.lua)
local COORD_FMT = {}
local coordX, coordY, coordD, coordText

DP:RegisterText("coords", {
    label = "Coords", short = "C", category = "General",
    desc = "Your map coordinates (not available inside instances).",
    interval = 0.2,
    defaults = { decimals = 1 },
    value = function(st)
        local x, y = PlayerXY()
        if not x then return "–", unpack(H.GREY) end
        local d = st.decimals or 1
        if x ~= coordX or y ~= coordY or d ~= coordD or not coordText then
            local fmt = COORD_FMT[d]
            if not fmt then
                fmt = "%." .. d .. "f, %." .. d .. "f"
                COORD_FMT[d] = fmt
            end
            coordX, coordY, coordD, coordText = x, y, d, format(fmt, x, y)
        end
        return coordText
    end,
    tooltip = LocationTooltip,
    clicks = { MAP_CLICK },
    settings = function(S, ref, set)
        S:Slider("Decimals", 0, 2, 1, function() return ref().decimals end, set("decimals"))
    end,
})

DP:RegisterText("location", {
    label = "Zone", short = "Z", category = "General",
    desc = "Current zone / sub zone, colored by its PvP status.",
    events = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" },
    defaults = { subzone = true },
    value = function(st)
        local text = st.subzone and H.Str(GetMinimapZoneText()) or H.Str(GetRealZoneText and GetRealZoneText() or GetZoneText())
        return text or "–", H.ZoneColor()
    end,
    tooltip = LocationTooltip,
    clicks = { MAP_CLICK },
    settings = function(S, ref, set)
        S:Toggle("Sub zone", function() return ref().subzone end, set("subzone"), "Off: always the zone name.")
    end,
})

-------------------------------------------------------------------------------
-- SPECIALIZATION / LOOT SPEC / LOADOUT
-------------------------------------------------------------------------------
local function SpecMenu(btn)
    local cur = H.Spec()
    local entries = { { title = "Specialization" } }
    for _, s in ipairs(H.Specs()) do
        entries[#entries + 1] = { text = H.Icon(s.icon, 16) .. " " .. (s.name or "?"), checked = s.index == cur,
            fn = function()
                if s.index ~= cur then H.SetSpec(s.index) end
            end }
    end
    H.Menu(btn, entries)
end

local function LootMenu(btn)
    local _, _, curName = H.Spec()
    local loot = H.LootSpec()
    local entries = { { title = "Loot Specialization" },
        { text = format("Current specialization (%s)", curName or "?"), checked = loot == 0, fn = function() H.SetLootSpec(0) end } }
    for _, s in ipairs(H.Specs()) do
        entries[#entries + 1] = { text = H.Icon(s.icon, 16) .. " " .. (s.name or "?"), checked = loot == s.id,
            fn = function() H.SetLootSpec(s.id) end }
    end
    H.Menu(btn, entries)
end

local function LoadoutMenu(btn)
    local list, active, starter = H.Loadouts()
    local entries = { { title = "Talent Loadout" } }
    if #list == 0 then
        entries[#entries + 1] = { text = "No saved loadouts", disabled = true, fn = function() end }
    end
    for _, l in ipairs(list) do
        entries[#entries + 1] = { text = l.name, checked = (not starter and l.id == active),
            fn = function()
                if InCombatLockdown() then GUI:Print("Talents can't be changed in combat.") return end
                H.LoadLoadout(l.id)
            end }
    end
    H.Menu(btn, entries)
end
H.SpecMenu, H.LootMenu, H.LoadoutMenu = SpecMenu, LootMenu, LoadoutMenu

DP:RegisterText("spec", {
    label = "Spec", short = "S", category = "Character",
    retailOnly = true,   -- WoW Forever: own "Talents" text below
    desc = "Specialization and loot specialization. Click to switch spec, loot spec or talent loadout.",
    events = { "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_LOOT_SPEC_UPDATED", "ACTIVE_TALENT_GROUP_CHANGED",
               "TRAIT_CONFIG_UPDATED", "TRAIT_CONFIG_LIST_UPDATED", "PLAYER_ENTERING_WORLD" },
    defaults = { names = false, loot = true, loadout = false },
    value = function(st)
        local _, id, name, icon = H.Spec()
        if not id then return "–", unpack(H.GREY) end
        local text = H.Icon(icon)
        if st.names then text = text .. " " .. (name or "") end
        local loot = H.LootSpec()
        if st.loot and loot ~= 0 and loot ~= id then
            local lname, licon = H.SpecByID(loot)
            local lr, lg, lb = DP:LabelColor()
            text = text .. DP.Hex(lr, lg, lb) .. "  Loot|r " .. H.Icon(licon) .. (st.names and lname and (" " .. lname) or "")
        end
        if st.loadout then
            local ln = H.LoadoutName()
            if ln then text = text .. "  " .. ln end
        end
        return text
    end,
    tooltip = function(tt)
        local cur = H.Spec()
        for _, s in ipairs(H.Specs()) do
            local active = s.index == cur
            tt:AddLine(H.Icon(s.icon) .. " " .. (s.name or "?") .. (active and "  |cff4dff66(active)|r" or ""),
                active and 1 or 0.75, active and 1 or 0.75, active and 1 or 0.75)
        end
        local loot = H.LootSpec()
        local lname = loot == 0 and "Current specialization" or (H.SpecByID(loot))
        tt:AddLine(" ")
        H.Tooltip2(tt, "Loot specialization", lname or "?")
        local ln = H.LoadoutName()
        if ln then H.Tooltip2(tt, "Talent loadout", ln) end
    end,
    clicks = {
        { button = "LeftButton", label = "Switch specialization", combat = false, fn = SpecMenu },
        { button = "RightButton", label = "Loot specialization", fn = LootMenu },
        { button = "Shift-LeftButton", label = "Talent loadout", combat = false, fn = LoadoutMenu },
        { button = "Shift-RightButton", label = "Talents", combat = false, fn = function() H.ToggleTalents() end },
    },
    settings = function(S, ref, set)
        S:Toggle("Show names", function() return ref().names end, set("names"), "Off: icons only.")
        S:Toggle("Show loot specialization", function() return ref().loot end, set("loot"), "Only while it differs from your specialization.")
        S:Toggle("Show talent loadout", function() return ref().loadout end, set("loadout"))
    end,
})

-- WoW Forever: one specialization per class and no loot specialization - the
-- text shows the active talent group (dual spec) instead. No defaults here:
-- the Retail definition above owns profile.datapanels.texts.spec.
DP:RegisterText("spec", {
    label = "Talents", short = "T", category = "Character",
    clients = { forever = true },
    desc = "Active talent group (dual spec). Click to open the talents.",
    events = { "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED", "PLAYER_ENTERING_WORLD" },
    value = function()
        local C = GUI.Compat
        return C.TalentGroupName(C.GetTalentGroup())
    end,
    tooltip = function(tt)
        local C = GUI.Compat
        local cur = C.GetTalentGroup()
        for i = 1, C.GetNumTalentGroups() do
            local active = i == cur
            tt:AddLine(C.TalentGroupName(i) .. (active and "  |cff4dff66(active)|r" or ""),
                active and 1 or 0.75, active and 1 or 0.75, active and 1 or 0.75)
        end
        local ln = H.LoadoutName()
        if ln then
            tt:AddLine(" ")
            H.Tooltip2(tt, "Talent loadout", ln)
        end
    end,
    clicks = {
        { button = "LeftButton", label = "Talents", combat = false, fn = function() H.ToggleTalents() end },
    },
})

DP:RegisterText("loadout", {
    label = "Loadout", short = "LO", category = "Character",
    desc = "Active talent loadout. Click to switch loadouts.",
    events = { "TRAIT_CONFIG_UPDATED", "TRAIT_CONFIG_LIST_UPDATED", "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_ENTERING_WORLD" },
    value = function()
        return H.LoadoutName() or "–"
    end,
    tooltip = function(tt)
        local list, active, starter = H.Loadouts()
        if #list == 0 then tt:AddLine("No saved loadouts for this specialization.", unpack(H.GREY)) end
        for _, l in ipairs(list) do
            local on = not starter and l.id == active
            tt:AddLine(l.name .. (on and "  |cff4dff66(active)|r" or ""), on and 1 or 0.75, on and 1 or 0.75, on and 1 or 0.75)
        end
    end,
    clicks = {
        { button = "LeftButton", label = "Switch loadout", combat = false, fn = LoadoutMenu },
        { button = "RightButton", label = "Talents", combat = false, fn = function() H.ToggleTalents() end },
    },
})

-------------------------------------------------------------------------------
-- GUILD
-------------------------------------------------------------------------------
local guild = { lastRequest = 0 }

local function RequestRoster(force)
    if not IsInGuild() then return end
    if force or GetTime() - guild.lastRequest > 15 then
        guild.lastRequest = GetTime()
        if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() elseif GuildRoster then GuildRoster() end
    end
end

local function GuildMembers()
    local out = {}
    local total = H.Num((GetNumGuildMembers())) or 0
    for i = 1, total do
        local name, rank, rankIndex, level, _, zone, note, officerNote, online, status, class, _, _, mobile, _, _, guid = GetGuildRosterInfo(i)
        if H.Str(name) and (online or mobile) then
            out[#out + 1] = {
                name = name, rank = H.Str(rank) or "", rankIndex = H.Num(rankIndex) or 99, level = H.Num(level),
                zone = H.Str(zone) or "", note = H.Str(note) or "", officerNote = H.Str(officerNote) or "",
                online = online and true or false, status = H.Num(status) or 0, class = class,
                mobile = (mobile and not online) and true or false, guid = guid,
            }
        end
    end
    table.sort(out, function(a, b)
        if a.rankIndex ~= b.rankIndex then return a.rankIndex < b.rankIndex end
        return a.name < b.name
    end)
    return out
end
H.GuildMembers = GuildMembers

local STATUS = { [1] = " |cffffd100<AFK>|r", [2] = " |cffff4444<DND>|r" }
local MOBILE = " |TInterface\\ChatFrame\\UI-ChatIcon-ArmoryChat:14:14:0:0:16:16:0:16:0:16:73:177:73|t"

local function GuildPopup(btn, st)
    if not IsInGuild() or not DP.Popup then return false end
    RequestRoster()
    local members = GuildMembers()
    local me = UnitName("player")
    local rows = {}
    for _, m in ipairs(members) do
        local short = H.StripRealm(m.name)
        rows[#rows + 1] = {
            cells = {
                H.LevelHex(m.level) .. (m.level or "") .. "|r",
                H.ClassHex(m.class) .. short .. "|r" .. (STATUS[m.status] or "") .. (m.mobile and MOBILE or ""),
                m.rank, m.zone, st.notes ~= false and m.note or "",
            },
            onClick = (short ~= me) and function(button)
                if button == "RightButton" then
                    if not H.InGroup(m.name) then H.Invite(m.name) end
                else
                    H.Whisper(m.name)
                end
            end or nil,
        }
    end
    local name = H.Str(GetGuildInfo("player")) or "Guild"
    DP.Popup:Open(btn, {
        title = format("%s  %s(%d online)|r", name, H.Hex(T:Accent()), #members),
        columns = { { w = 30 }, { w = 150 }, { w = 90 }, { w = 110 }, { w = 110 } },
        headers = { "Lvl", "Name", "Rank", "Zone", "Note" },
        rows = rows,
        hint = "Left click: whisper    Right click: invite",
    })
    return true
end

DP:RegisterText("guild", {
    label = "Guild", short = "G", category = "Social",
    desc = "Online guild members (label = guild name). Hover for the member list: left click whispers, right click invites.",
    events = { "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE", "PLAYER_ENTERING_WORLD" },
    defaults = { guildName = true, maxName = 12, notes = true },
    init = function() RequestRoster(true) end,
    value = function(st)
        if not IsInGuild() then return "No Guild", unpack(H.GREY) end
        local _, online = GetNumGuildMembers()
        local label
        if st.guildName then
            label = H.Str(GetGuildInfo("player"))
            local n = st.maxName or 12
            if label and n > 0 and #label > n then label = label:sub(1, n) .. "…" end
        end
        return tostring(H.Num(online) or 0), nil, nil, nil, label
    end,
    enter = function(btn, st) return GuildPopup(btn, st) end,
    leave = function() if DP.Popup then DP.Popup:LeaveAnchor() end end,
    clicks = {
        { button = "LeftButton", label = "Guild & communities", combat = false, fn = function()
            if DP.Popup then DP.Popup:Hide() end
            if ToggleGuildFrame then ToggleGuildFrame() end
        end },
    },
    settings = function(S, ref, set)
        S:Toggle("Guild name as label", function() return ref().guildName end, set("guildName"), "Off: the label is \"Guild\".")
        S:Slider("Max. name length", 0, 30, 1, function() return ref().maxName end, set("maxName"), "0 = full name.")
        S:Toggle("Notes in the member list", function() return ref().notes end, set("notes"))
    end,
})

-------------------------------------------------------------------------------
-- FRIENDS (WoW + Battle.net)
-------------------------------------------------------------------------------
local function Friends(st)
    local wow, bnet, other = {}, {}, {}
    local n = H.Num(C_FriendList.GetNumFriends()) or 0
    for i = 1, n do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        if info and info.connected then wow[#wow + 1] = info end
    end
    if BNConnected and BNConnected() and C_BattleNet then
        local num = H.Num((BNGetNumFriends())) or 0
        local project = WOW_PROJECT_ID or 1
        for i = 1, num do
            local acc = C_BattleNet.GetFriendAccountInfo(i)
            if acc then
                local best, bestP
                local games = H.Num(C_BattleNet.GetFriendNumGameAccounts(i)) or 0
                for j = 1, games do
                    local g = C_BattleNet.GetFriendGameAccountInfo(i, j)
                    if g and g.isOnline then
                        local p = (g.clientProgram == BNET_CLIENT_WOW and (g.wowProjectID == project and 100 or 50))
                            or ((g.clientProgram == "App" or g.clientProgram == "BSAp") and 1) or 10
                        if not bestP or p > bestP then best, bestP = g, p end
                    end
                end
                if not best and acc.gameAccountInfo and acc.gameAccountInfo.isOnline then best, bestP = acc.gameAccountInfo, 1 end
                if best then
                    local e = { acc = acc, game = best }
                    if best.clientProgram == BNET_CLIENT_WOW and best.wowProjectID == project then
                        bnet[#bnet + 1] = e
                    elseif st.others or bestP == 50 then
                        other[#other + 1] = e
                    end
                end
            end
        end
    end
    return wow, bnet, other
end

local function FriendsPopup(btn, st)
    if not DP.Popup then return false end
    local wow, bnet, other = Friends(st)
    local rows = {}
    local ar, ag, ab = T:Accent()
    if #wow > 0 then
        rows[#rows + 1] = { section = "World of Warcraft", color = { ar, ag, ab } }
        for _, f in ipairs(wow) do
            local name = f.name
            rows[#rows + 1] = {
                cells = { H.LevelHex(f.level) .. (f.level or "") .. "|r",
                          H.ClassHex(f.className) .. (name or "") .. "|r" .. (f.afk and STATUS[1] or f.dnd and STATUS[2] or ""),
                          H.Str(f.area) or "", st.notes ~= false and (H.Str(f.notes) or "") or "" },
                onClick = function(button)
                    if button == "RightButton" then
                        if not H.InGroup(name) then H.Invite(name) end
                    else H.Whisper(name) end
                end,
            }
        end
    end
    local myRealmName = GetRealmName and GetRealmName()
    local function BNetRows(list, title, color)
        if #list == 0 then return end
        rows[#rows + 1] = { section = title, color = color }
        for _, e in ipairs(list) do
            local acc, g = e.acc, e.game
            local char = H.Str(g.characterName)
            local realm = H.Str(g.realmName)
            local nameCell = ""
            if char then
                nameCell = H.ClassHex(g.className) .. char .. "|r"
                if realm and realm ~= myRealmName then nameCell = nameCell .. "|cff8a8a8a-" .. realm .. "|r" end
                nameCell = nameCell .. " "
            end
            nameCell = nameCell .. "|cff82c5ff" .. (acc.accountName or "") .. "|r"
                .. (acc.isAFK and STATUS[1] or acc.isDND and STATUS[2] or "")
            local where = H.Str(g.areaName) or H.Str(g.richPresence) or ""
            local accountName, gameID = acc.accountName, g.gameAccountID
            local canInvite = char and g.clientProgram == BNET_CLIENT_WOW and g.wowProjectID == (WOW_PROJECT_ID or 1)
            rows[#rows + 1] = {
                cells = { (H.Num(g.characterLevel) and g.characterLevel > 0) and (H.LevelHex(g.characterLevel) .. g.characterLevel .. "|r") or "",
                          nameCell, where, st.notes ~= false and (H.Str(acc.note) or "") or "" },
                onClick = function(button)
                    if button == "RightButton" then
                        if canInvite and not H.InGroup(char) then H.InviteBNet(gameID) end
                    else H.WhisperBNet(accountName) end
                end,
            }
        end
    end
    BNetRows(bnet, "Battle.net", { 0.51, 0.77, 1 })
    BNetRows(other, "Other games", { 0.7, 0.7, 0.7 })
    DP.Popup:Open(btn, {
        title = format("Friends  %s(%d online)|r", H.Hex(ar, ag, ab), #wow + #bnet),
        columns = { { w = 30 }, { w = 230 }, { w = 120 }, { w = 110 } },
        headers = { "Lvl", "Name", "Zone", "Note" },
        rows = rows,
        empty = "No friends online.",
        hint = "Left click: whisper    Right click: invite",
    })
    return true
end

DP:RegisterText("friends", {
    label = "Friends", short = "Fr", category = "Social",
    desc = "Online friends (WoW + Battle.net in this game). Hover for the list: left click whispers, right click invites.",
    events = { "FRIENDLIST_UPDATE", "BN_FRIEND_ACCOUNT_ONLINE", "BN_FRIEND_ACCOUNT_OFFLINE", "BN_FRIEND_INFO_CHANGED",
               "BN_CONNECTED", "BN_DISCONNECTED", "PLAYER_ENTERING_WORLD" },
    throttle = 1,   -- BN_FRIEND_INFO_CHANGED bursts: one BNet rescan per second
    defaults = { others = false, notes = true },
    value = function(st)
        local wow, bnet, other = Friends(st)
        local n = #wow + #bnet + (st.others and #other or 0)
        return tostring(n)
    end,
    enter = function(btn, st) return FriendsPopup(btn, st) end,
    leave = function() if DP.Popup then DP.Popup:LeaveAnchor() end end,
    clicks = {
        { button = "LeftButton", label = "Friends list", combat = false, fn = function()
            if DP.Popup then DP.Popup:Hide() end
            ToggleFriendsFrame(1)
        end },
    },
    settings = function(S, ref, set)
        S:Toggle("Count friends in other games", function() return ref().others end, set("others"),
            "Battle.net friends in other games or the app are counted and listed too.")
        S:Toggle("Notes in the friends list", function() return ref().notes end, set("notes"))
    end,
})
