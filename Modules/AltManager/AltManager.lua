-------------------------------------------------------------------------------
-- GravityUI - Alt Manager (core)
-- Account-wide dashboard of every character: item level, Mythic+ rating,
-- keystone and season bests, Great Vault, raid lockouts, Prey hunts, delves,
-- gold and currencies.
--
-- Files of this module:
--   AltManager.lua  module, settings, shared helpers, chat queue, slash command
--   Season.lua      season data: dungeon pool, crest detection, currencies,
--                   raid difficulties, Prey quests, delve bounty maps
--   Collect.lua     data of the logged-in character, weekly reset, keystone
--                   announce
--   Columns.lua     column definitions: cell texts, sort values, tooltips
--   Window.lua      the dashboard window
--   Options.lua     options page (General | Columns & Filters | Currencies |
--                   Characters)
--
-- Storage:
--   global.altmanager.characters["Name-Realm"] = character record (Collect.lua)
--   profile.altmanager                          = display options
--
-- Taint / Midnight 12.x rules for every file of this module:
--   * no Blizzard frame or table is written to; the dashboard is our own frame
--   * API results may be secret values: they go through AM.Num / AM.Str /
--     AM.Bool (secret -> nil / false) before they are compared or stored
--   * the dungeon teleport button is our own SecureActionButton, never a child
--     of (or anchored to) the dashboard, so the window itself stays
--     unprotected; it is only shown / moved out of combat
--   * chat output waits while C_ChatInfo.InChatMessagingLockdown() is active
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local floor = math.floor

local AM = GUI:NewModule("AltManager", {
    retailOnly = true,   -- keystones, vault, delves, crests: no WoW Forever content
    label = "Alt Manager",
    desc  = "Account-wide dashboard: keystones, Mythic+ rating, Great Vault, raid lockouts, delves and currencies of all characters.",
    key   = "altmanager",
    order = 58,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        openOnRightClick = true,        -- GravityUI minimap button: right-click opens the dashboard
        announceKeystone = true,        -- new / changed own keystone -> group chat
        layout    = "columns",          -- "columns": characters side by side (v1) | "rows": one row per character
        density   = "comfortable",      -- "compact" | "comfortable"
        scale     = 1,
        pinCurrent = true,              -- logged-in character always on top
        zebra     = true,
        groupBand = true,               -- category captions above the column headers
        groups = {
            vault = true, prey = true, delves = true, dungeons = true, raids = true, currencies = true,
        },
        columns = {
            realm = true, level = false, ilvl = true, rating = true, keystone = true, gold = true, lastSeen = false,
            vault_raid = true, vault_dungeon = true, vault_world = true,
            prey_normal = true, prey_hard = true, prey_nightmare = true,
            delve_map = true, delve_companion = true,
            raid_lfr = true, raid_normal = true, raid_heroic = true, raid_mythic = true,
        },
        hiddenCurrencies = {},          -- [currencyID] = true
        currencyText = "quantity",      -- "quantity" | "progress"
        filters = { onlyMaxLevel = false, showZeroRated = true, showHidden = false },
        sort = { key = "lastSeen", desc = true },
        customOrder = {},               -- ["Name-Realm"] = position
        window = { point = "CENTER", relPoint = "CENTER", x = 0, y = 40, width = 960, height = 620 },
        fonts = {
            header = { font = "", outline = "global", size = 11 },
            cell   = { font = "", outline = "global", size = 12 },
            name   = { font = "", outline = "global", size = 12 },
        },
    },
})
GUI.AltManager = AM

-- account-wide data
GUI:RegisterGlobalDefaults("altmanager", {
    characters = {},            -- ["Name-Realm"] = record
    weeklyReset = 0,            -- next weekly reset (unix time) seen by any character
    currencyCaps = {},          -- [currencyID] = highest cap seen (alts that never logged in this week)
    customCurrencies = {},      -- list of extra currency IDs added in the options
    crests = {},                -- crest detection cache (Season.lua)
    pool = {},                  -- last known Mythic+ dungeon pool (challenge map IDs)
    preyLearned = {},           -- [questID] = true: Prey quests learned at turn-in
    warband = { money = 0, updated = 0 },
})

-------------------------------------------------------------------------------
-- Settings / data getters (lazy: valid before login and after profile switches)
-------------------------------------------------------------------------------
function AM:DB()
    return (GUI.db and GUI.db.profile.altmanager) or GUI.defaults.profile.altmanager
end

local dataChecked
function AM:Data()
    local g = GUI.db and GUI.db.global
    if not g then return GUI.defaults.global.altmanager end
    local d = g.altmanager
    if type(d) ~= "table" then
        d = {}
        g.altmanager = d
        dataChecked = nil
    end
    if dataChecked ~= d then
        U.MergeDefaults(d, GUI.defaults.global.altmanager)
        dataChecked = d
    end
    return d
end

function AM:Characters()
    return self:Data().characters
end

-------------------------------------------------------------------------------
-- Secret-safe readers
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue

function AM.Secret(v)
    return issecretvalue and issecretvalue(v) or false
end

function AM.Num(v)
    if v == nil or AM.Secret(v) then return nil end
    return tonumber(v)
end

function AM.Str(v)
    if type(v) ~= "string" or AM.Secret(v) then return nil end
    return v
end

function AM.Bool(v)
    if AM.Secret(v) then return false end
    return v and true or false
end

-- pcall wrapper: results of fn(...) or nothing on error / missing function
local function Ret(ok, ...)
    if ok then return ... end
    return nil
end
function AM.Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    return Ret(pcall(fn, ...))
end

-------------------------------------------------------------------------------
-- Character keys ("Name-Realm", realm as GetRealmName returns it)
-------------------------------------------------------------------------------
function AM.Key(name, realm)
    if not name or name == "" then return nil end
    return name .. "-" .. (realm or "")
end

function AM:PlayerKey()
    if self.playerKey then return self.playerKey end
    -- the module is Retail-only; should it ever run on WoW Forever, realms
    -- don't exist there: "Name Surname" (same as the SavedVariables key)
    if GUI.isForever then
        local name = GUI.Compat.CharName()
        if not name or name == "" then return nil end
        self.playerKey = AM.Key(name, "")
        return self.playerKey
    end
    local name, realm = AM.Str(UnitName("player")), AM.Str(GetRealmName())
    if not name or name == "" or name == UNKNOWNOBJECT then return nil end
    self.playerKey = AM.Key(name, realm or "")
    return self.playerKey
end

-------------------------------------------------------------------------------
-- Formatting
-------------------------------------------------------------------------------
function AM.ClassHex(class)
    return U.ToHex(U.ClassColor(class))
end

function AM.ClassName(c)
    if not c then return "?" end
    return ("|cff%s%s|r"):format(AM.ClassHex(c.class), c.name or "?")
end

local function Group(n)
    local s = tostring(floor(n))
    if BreakUpLargeNumbers then
        local ok, r = pcall(BreakUpLargeNumbers, floor(n))
        if ok and type(r) == "string" then return r end
    end
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end
AM.Group = Group

-- copper -> "1,234,567g" (gold only; short = "1.2M g" style for big numbers)
function AM.Money(copper, short)
    copper = tonumber(copper) or 0
    local gold = floor(copper / 10000)
    if short then
        if gold >= 1e6 then return ("%.1fMg"):format(gold / 1e6) end
        if gold >= 1e4 then return ("%dKg"):format(floor(gold / 1e3)) end
    end
    return Group(gold) .. "g"
end

function AM.Ago(t)
    t = tonumber(t)
    if not t or t <= 0 then return "-" end
    local d = time() - t
    if d < 90 then return "now" end
    if d < 3600 then return ("%dm"):format(floor(d / 60)) end
    if d < 86400 then return ("%dh"):format(floor(d / 3600)) end
    return ("%dd"):format(floor(d / 86400))
end

function AM.Countdown(secs)
    secs = tonumber(secs) or 0
    if secs <= 0 then return "now" end
    local d, h, m = floor(secs / 86400), floor(secs % 86400 / 3600), floor(secs % 3600 / 60)
    if d > 0 then return ("%dd %dh"):format(d, h) end
    if h > 0 then return ("%dh %dm"):format(h, m) end
    return ("%dm"):format(math.max(m, 1))
end

-------------------------------------------------------------------------------
-- Chat output: waits while chat messaging is locked down (keys, encounters,
-- restricted maps in 12.x) and gives up after five minutes.
-------------------------------------------------------------------------------
function AM.ChatLocked()
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, v = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok and (AM.Secret(v) or v) then return true end
    end
    local R, E = C_RestrictedActions, Enum and Enum.AddOnRestrictionType
    if R and R.IsAddOnRestrictionActive and E and E.Chat then
        local ok, v = pcall(R.IsAddOnRestrictionActive, E.Chat)
        if ok and (AM.Secret(v) or v) then return true end
    end
    return false
end

-- group channel for announcements (nil = not in a group)
function AM.GroupChannel()
    local home = LE_PARTY_CATEGORY_HOME and IsInGroup(LE_PARTY_CATEGORY_HOME) or (not LE_PARTY_CATEGORY_HOME and IsInGroup())
    if AM.Bool(home) then
        if AM.Bool(IsInRaid(LE_PARTY_CATEGORY_HOME)) then return "RAID" end
        return "PARTY"
    end
    if LE_PARTY_CATEGORY_INSTANCE and AM.Bool(IsInGroup(LE_PARTY_CATEGORY_INSTANCE)) then return "INSTANCE_CHAT" end
    return nil
end

local chatQueue = {}
local CHAT_TICK = "altmanager:chat"

local function SendNow(lines, channel)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or rawget(_G, "SendChatMessage")
    if not send then return end
    for _, l in ipairs(lines) do pcall(send, l, channel) end
end

local function GroupOK(channel)
    if channel == "PARTY" or channel == "RAID" or channel == "INSTANCE_CHAT" then
        return AM.GroupChannel() ~= nil
    end
    return true
end

local function FlushChat()
    if AM.ChatLocked() then
        local now = GetTime()
        for i = #chatQueue, 1, -1 do
            if chatQueue[i].expires < now then table.remove(chatQueue, i) end
        end
        if #chatQueue == 0 then GUI.Tick:Remove(CHAT_TICK) end
        return
    end
    local q = chatQueue
    chatQueue = {}
    GUI.Tick:Remove(CHAT_TICK)
    for _, item in ipairs(q) do
        local ch = item.channel
        if ch == "PARTY" or ch == "RAID" or ch == "INSTANCE_CHAT" then ch = AM.GroupChannel() end
        if ch and GroupOK(ch) then SendNow(item.lines, ch) end
    end
end

-- channel: "PARTY" | "RAID" | "INSTANCE_CHAT" | "GUILD" | "SELF"
function AM:SendChat(lines, channel)
    if type(lines) ~= "table" or #lines == 0 then return end
    if channel == "SELF" or not channel then
        for _, l in ipairs(lines) do GUI:Print(l) end
        return
    end
    if not AM.ChatLocked() then
        SendNow(lines, channel)
        return
    end
    chatQueue[#chatQueue + 1] = { lines = lines, channel = channel, expires = GetTime() + 300 }
    GUI.Tick:Add(CHAT_TICK, FlushChat, 2)
end

-------------------------------------------------------------------------------
-- Dashboard / refresh API
-------------------------------------------------------------------------------
function AM:Toggle()
    if not self:IsEnabled() then
        GUI:Print("The Alt Manager is disabled. Enable it in " .. GUI.slash .. " > Alt Manager.")
        return
    end
    if self.Window then self.Window:Toggle() end
end

function AM:Open()
    if not self:IsEnabled() then return self:Toggle() end
    if self.Window then self.Window:Open() end
end

function AM:OpenOptions(tab)
    GUI.Options:Open("altmanager", tab)
end

-- settings changed (columns, fonts, filters ...): re-render the dashboard
function AM:Refresh()
    if self.Season then self.Season:Invalidate() end
    if self.Window then self.Window:Refresh(true) end
end

-- character data changed: re-render if visible, else mark dirty
function AM:DataChanged()
    if self.Window then self.Window:Refresh(false) end
    GUI:Fire("ALTMANAGER_DATA_CHANGED")
end

-- Hook for the Minimap module's own GravityUI button. Returns true when the
-- click was handled (the caller then skips its own right-click action).
function AM:HandleMinimapClick(button)
    if button ~= "RightButton" then return false end
    if not self:IsEnabled() or not self:DB().openOnRightClick then return false end
    self:Toggle()
    return true
end

-- tooltip line for that button (nil = nothing to add)
function AM:MinimapTooltipLine()
    if self:IsEnabled() and self:DB().openOnRightClick then return "Right-click: Alt Manager" end
    return nil
end

-------------------------------------------------------------------------------
-- Character management (hide / remove / custom order)
-------------------------------------------------------------------------------
function AM:SetHidden(key, hidden)
    local c = self:Characters()[key]
    if not c then return end
    c.hidden = hidden and true or nil
    self:DataChanged()
end

function AM:RemoveCharacter(key)
    local chars = self:Characters()
    if not chars[key] then return end
    chars[key] = nil
    self:DB().customOrder[key] = nil
    if key == self:PlayerKey() and self.Collect then
        -- the logged-in character is recorded again right away
        self.Collect:QueueAll(1)
    end
    self:DataChanged()
end

function AM:ResetAllData()
    local d = self:Data()
    wipe(d.characters)
    wipe(d.currencyCaps)
    wipe(self:DB().customOrder)
    if self.Collect then self.Collect:QueueAll(0.5) end
    self:DataChanged()
end

-- current order: what the dashboard shows (visible characters), then the
-- rest in the stored custom order
local function OrderList(self)
    local list = self:SortedKeys(true)
    local shown = self.Window and self.Window:IsShown() and self.Window.list
    if shown and #shown > 0 then
        local seen, seeded = {}, {}
        for _, c in ipairs(shown) do
            if c.key and not seen[c.key] then seen[c.key] = true seeded[#seeded + 1] = c.key end
        end
        for _, k in ipairs(list) do
            if not seen[k] then seeded[#seeded + 1] = k end
        end
        list = seeded
    end
    return list
end

local function IndexOf(list, key)
    for i, k in ipairs(list) do if k == key then return i end end
    return nil
end

-- move a character to position `target` of the custom order (drag & drop)
function AM:MoveCharacterTo(key, target)
    local db = self:DB()
    local list = OrderList(self)
    local pos = IndexOf(list, key)
    if not pos then return end
    target = math.max(1, math.min(#list, target))
    table.remove(list, pos)
    table.insert(list, target, key)
    wipe(db.customOrder)
    for i, k in ipairs(list) do db.customOrder[k] = i end
    db.sort.key = "custom"
    db.sort.desc = false
    self:Refresh()
end

-- move a character one step up / left (-1) or down / right (+1)
function AM:MoveCharacter(key, delta)
    local list = OrderList(self)
    local pos = IndexOf(list, key)
    if not pos then return end
    local target = pos + delta
    if target < 1 or target > #list then return end
    self:MoveCharacterTo(key, target)
end

-- every character key in the current custom order (missing ones by name)
function AM:SortedKeys(all)
    local db = self:DB()
    local list = {}
    for key, c in pairs(self:Characters()) do
        if all or not c.hidden then list[#list + 1] = key end
    end
    local order = db.customOrder
    table.sort(list, function(a, b)
        local pa, pb = order[a] or 9999, order[b] or 9999
        if pa ~= pb then return pa < pb end
        return a < b
    end)
    return list
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
function AM:OnEnable()
    if self.Collect then self.Collect:Start() end
end

function AM:OnDisable()
    if self.Collect then self.Collect:Stop() end
    if self.Window then self.Window:Close() end
    wipe(chatQueue)
    GUI.Tick:Remove(CHAT_TICK)
end

function AM:OnProfileChanged()
    if self.Window then self.Window:ApplySettings() end
    self:Refresh()
end

-------------------------------------------------------------------------------
-- Slash command (kept from v1): /guialt, /galt
-------------------------------------------------------------------------------
local function Help()
    GUI:Print("Alt Manager:")
    GUI:Print("  |cFF30D1FF/guialt|r - open / close the dashboard")
    GUI:Print("  |cFF30D1FF/guialt announce|r - post the keystones of all characters to the group")
    GUI:Print("  |cFF30D1FF/guialt refresh|r - re-read this character's data")
    GUI:Print("  |cFF30D1FF/guialt options|r - open the settings")
end

SLASH_GRAVITYUIV2ALT1 = "/guialt"
SLASH_GRAVITYUIV2ALT2 = "/galt"
SlashCmdList["GRAVITYUIV2ALT"] = function(msg)
    local cmd = U.Trim(msg or ""):lower()
    if cmd == "" or cmd == "toggle" or cmd == "show" then
        AM:Toggle()
    elseif cmd == "announce" or cmd == "keys" then
        if AM.Collect then AM.Collect:AnnounceAll() end
    elseif cmd == "refresh" or cmd == "scan" then
        if AM.Collect and AM:IsEnabled() then AM.Collect:QueueAll(0, true) end
    elseif cmd == "options" or cmd == "config" or cmd == "settings" then
        AM:OpenOptions()
    else
        Help()
    end
end
