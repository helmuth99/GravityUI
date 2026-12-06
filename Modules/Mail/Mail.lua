-------------------------------------------------------------------------------
-- GravityUI - Mail (core)
-- Port of v1 "Features > Mail":
--   * Open All: collects gold and items of every mail (OpenAll.lua)
--   * Address Book on the Send Mail tab: alts, friends, guild, contacts,
--     recent recipients (AddressBook.lua)
--   * gold report in chat, mail expiry warning for alts (Extras.lua)
-- Options: General | Address Book (Modules/Mail/Options.lua).
--
-- This file: module, settings, shared helpers (money, names, realms),
-- mailbox open / close state and the feature parts.
--
-- Taint notes: nothing is written onto Blizzard frames and no script of a
-- Blizzard frame is replaced. Our buttons are own frames parented to
-- InboxFrame / SendMailFrame. The mail API (TakeInboxItem & co.) is not
-- protected, combat does not matter.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local MAIL = GUI:NewModule("Mail", {
    label = "Mail",
    desc  = "Open All button, address book on the Send Mail tab, gold report and mail expiry warnings.",
    key   = "mail",
    order = 62,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        -- Open All
        openAll = true,             -- own Open All button on the inbox
        keepFree = 0,               -- bag slots that are never filled by Open All
        deleteEmpty = false,        -- always delete empty letters (otherwise Shift-click)
        deletePlayerText = false,   -- ... also letters from players that contain text
        summary = true,             -- chat summary after every run
        buttonFont = { font = "", outline = "global", size = 12 },
        -- Gold / expiry
        trackGold = true,           -- gold received from mail, printed when the mailbox closes
        expiryWarn = true,          -- login warning for characters with expiring mail
        expiryDays = 3,
        -- Address Book
        addressBook = true,
        abAlts = true,
        abOtherFaction = false,     -- alts of the other faction
        abFriends = true,
        abGuild = true,
        abGuildOffline = false,     -- offline guild members too
        abContacts = true,
        abRecent = true,
    },
})

-- account-wide data
--   contacts = { "Name", "Name-Realm", ... }
--   recent   = { "Name-Realm", ... }                 (newest first)
--   alts     = { ["Name-Realm"] = { name, realm, faction, class, level, seen } }
--   expiry   = { ["Name-Realm"] = { soon, n, more, at, class } }
GUI:RegisterGlobalDefaults("mail", { contacts = {}, recent = {}, alts = {}, expiry = {} })

MAIL.RECENT_MAX = 15

local function DB() return GUI.db.profile.mail end
local function G() return GUI.db.global.mail end
MAIL.DB, MAIL.G = DB, G

-------------------------------------------------------------------------------
-- Feature parts: every part gets Update(active) on enable / disable /
-- profile change / setting change and optional OnMailShow / OnMailClosed.
-------------------------------------------------------------------------------
MAIL.parts, MAIL.partOrder = {}, {}

function MAIL:Part(key, def)
    def.key = key
    self.parts[key] = def
    self.partOrder[#self.partOrder + 1] = def
    return def
end

local function Call(part, method, ...)
    local fn = part[method]
    if type(fn) ~= "function" then return end
    local ok, err = pcall(fn, part, ...)
    if not ok then geterrorhandler()(err) end
end

function MAIL:Apply()
    local on = self:IsEnabled()
    for _, p in ipairs(self.partOrder) do Call(p, "Update", on) end
    -- switched on while standing at a mailbox: every part is ready now
    if on and not self.mailOpen then
        local mf = rawget(_G, "MailFrame")
        if mf and mf:IsShown() then self:SetOpen(true) end
    elseif not on then
        self.mailOpen = false       -- parts are already off
    end
end

function MAIL:OnEnable() self:Apply() end
function MAIL:OnDisable() self:Apply() end
function MAIL:OnProfileChanged() self:Apply() end

-- setting setter used by the options
function MAIL:Set(key, value)
    DB()[key] = value
    self:Apply()
end

-- registers / unregisters a list of events for an owner
function MAIL.Events(owner, on, handler, ...)
    for i = 1, select("#", ...) do
        local ev = select(i, ...)
        if on then GUI:RegisterEvent(ev, owner, handler) else GUI:UnregisterEvent(ev, owner) end
    end
end

-------------------------------------------------------------------------------
-- Output
-------------------------------------------------------------------------------
function MAIL:Error(msg)
    self:Print("|cffff6060" .. msg .. "|r")
end

local GOLD, SILVER, COPPER = "|cffffd100g|r", "|cffc7c7cfs|r", "|cffeda55fc|r"

local function Thousands(n)
    local f = rawget(_G, "BreakUpLargeNumbers")
    if f then
        local ok, s = pcall(f, n)
        if ok and type(s) == "string" then return s end
    end
    local s = tostring(n)
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

-- 12345678 -> "1,234g 56s" (copper only below 1 gold)
function MAIL.Money(copper)
    copper = math.floor(tonumber(copper) or 0)
    local neg = copper < 0
    if neg then copper = -copper end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = Thousands(g) .. GOLD end
    if s > 0 then parts[#parts + 1] = s .. SILVER end
    if c > 0 and g == 0 then parts[#parts + 1] = c .. COPPER end
    if #parts == 0 then parts[1] = "0" .. COPPER end
    return (neg and "-" or "") .. table.concat(parts, " ")
end

-- seconds -> "2d 4h" / "3h 12m" / "5m"
function MAIL.Duration(sec)
    sec = math.max(0, math.floor(tonumber(sec) or 0))
    local d = math.floor(sec / 86400)
    local h = math.floor((sec % 86400) / 3600)
    local m = math.floor((sec % 3600) / 60)
    if d > 0 then return ("%dd %dh"):format(d, h) end
    if h > 0 then return ("%dh %dm"):format(h, m) end
    return ("%dm"):format(math.max(m, 1))
end

function MAIL.Plural(n, one, many)
    return ("%d %s"):format(n, n == 1 and one or (many or one .. "s"))
end

-- server-independent wall clock (seconds)
function MAIL.Time()
    local f = rawget(_G, "time")
    return f and tonumber(f()) or 0
end

-------------------------------------------------------------------------------
-- Names & realms
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue

local function Secret(v)
    return issecretvalue and issecretvalue(v) or false
end
MAIL.Secret = Secret

local function Str(v)
    if type(v) ~= "string" or Secret(v) or v == "" then return nil end
    return v
end
MAIL.Str = Str

-- comparison key of a realm: lower case without spaces, dashes, apostrophes
function MAIL.RealmKey(realm)
    realm = Str(realm)
    if not realm then return nil end
    return (realm:gsub("[%s%-']", ""):lower())
end

-- own realm as used in names ("Blackhand", "AzjolNerub")
-- WoW Forever: no realms - the rule set ("PvE", ...) stands in for it
function MAIL.MyRealm()
    if GUI.isForever then return GUI.Compat.RealmName() or "PvE" end
    local r = Str(rawget(_G, "GetNormalizedRealmName") and GetNormalizedRealmName())
    if not r then r = (Str(GetRealmName()) or ""):gsub("%s", "") end
    return r
end

-- connected realms: [realmKey] = realm name as the game writes it in names
local connected, connectedCount = nil, 0
function MAIL.ConnectedRealms()
    if connected and connectedCount > 0 then return connected end
    connected, connectedCount = {}, 0
    local mine = MAIL.MyRealm()
    local mk = MAIL.RealmKey(mine)
    if mk then
        connected[mk] = mine
        connectedCount = 1
    end
    local f = rawget(_G, "GetAutoCompleteRealms")
    if GUI.isForever then f = nil end   -- no connected realms there
    local ok, list = false, nil
    if f then ok, list = pcall(f) end
    if ok and type(list) == "table" then
        for _, r in ipairs(list) do
            local k = MAIL.RealmKey(r)
            if k and not connected[k] then
                connected[k] = (r:gsub("%s", ""))
                connectedCount = connectedCount + 1
            end
        end
    end
    return connected
end

-- realm nil / "" = own realm
function MAIL.IsConnected(realm)
    local k = MAIL.RealmKey(realm)
    if not k then return true end
    return MAIL.ConnectedRealms()[k] ~= nil
end

function MAIL.IsMyRealm(realm)
    local k = MAIL.RealmKey(realm)
    return not k or k == MAIL.RealmKey(MAIL.MyRealm())
end

-- "Name-Realm" -> "Name", "Realm" (realm nil when there is none)
function MAIL.Split(full)
    full = Str(full)
    if not full then return nil end
    local n, r = full:match("^([^%-]+)%-(.+)$")
    if n then return n, r end
    return full, nil
end

-- recipient text for the To field: name alone on the own realm
function MAIL.Target(name, realm)
    name = Str(name)
    if not name then return nil end
    if MAIL.IsMyRealm(realm) then return name end
    local k = MAIL.RealmKey(realm)
    local r = MAIL.ConnectedRealms()[k] or realm:gsub("%s", "")
    return name .. "-" .. r
end

-- tidy user input: trims, "Name - Realm" -> "Name-Realm", capital first letter
function MAIL.CleanName(text)
    text = Str(text)
    if not text then return nil end
    local n = U.Trim(text):gsub("%s*%-%s*", "-")
    n = n:gsub("^%l", string.upper)
    if n == "" or n:find("^%-") or n:find("[,;]") then return nil end
    return n
end

-- case-insensitive comparison, realm part without spaces
function MAIL.SameName(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    return a:lower():gsub("%s", "") == b:lower():gsub("%s", "")
end

-- key of the current character in account-wide tables ("Name-Realm")
function MAIL.CharKey()
    if GUI.isForever then   -- "Name Surname-PvE" (no realms)
        return (GUI.Compat.CharName() or Str(UnitName("player")) or "Unknown") .. "-" .. MAIL.MyRealm()
    end
    local name = Str(UnitName("player")) or "Unknown"
    local realm = Str(GetRealmName()) or ""
    return name .. "-" .. realm
end

function MAIL.ClassText(text, classFile)
    if not classFile then return text end
    local r, g, b = U.ClassColor(classFile)
    return U.Colorize(text, r, g, b)
end

-------------------------------------------------------------------------------
-- Contacts / recent recipients (account-wide)
-------------------------------------------------------------------------------
function MAIL.FindIn(list, name)
    for i, e in ipairs(list) do
        if MAIL.SameName(e, name) then return i end
    end
    return nil
end

function MAIL:HasContact(name)
    return MAIL.FindIn(G().contacts, name) ~= nil
end

-- returns the cleaned name when it was added
function MAIL:AddContact(name)
    local n = MAIL.CleanName(name)
    if not n or self:HasContact(n) then return nil end
    local list = G().contacts
    list[#list + 1] = n
    table.sort(list, function(a, b) return a:lower() < b:lower() end)
    return n
end

function MAIL:RemoveContact(name)
    local list = G().contacts
    local i = MAIL.FindIn(list, name)
    if i then table.remove(list, i) return true end
    return false
end

function MAIL:AddRecent(name)
    local n = MAIL.CleanName(name)
    if not n then return end
    local list = G().recent
    local i = MAIL.FindIn(list, n)
    if i then table.remove(list, i) end
    table.insert(list, 1, n)
    while #list > MAIL.RECENT_MAX do table.remove(list) end
end

-------------------------------------------------------------------------------
-- Own character record (address book alts, expiry warning)
-------------------------------------------------------------------------------
function MAIL:RecordCharacter()
    local name = Str(UnitName("player"))
    local realm = Str(GetRealmName())
    if GUI.isForever then realm = MAIL.MyRealm() end
    if not (name and realm) then return end
    local _, class = UnitClass("player")
    local faction = rawget(_G, "UnitFactionGroup") and UnitFactionGroup("player")
    local alts = G().alts
    local key = name .. "-" .. realm
    if GUI.isForever then key = MAIL.CharKey() end
    local rec = alts[key] or {}
    rec.name, rec.realm = name, realm
    rec.class = Str(class) or rec.class
    rec.faction = Str(faction) or rec.faction
    rec.level = tonumber(rawget(_G, "UnitLevel") and UnitLevel("player")) or rec.level
    rec.seen = MAIL.Time()
    alts[key] = rec
end

-------------------------------------------------------------------------------
-- Mailbox state
-------------------------------------------------------------------------------
MAIL.mailOpen = false

local function MailPane()
    local e = rawget(_G, "Enum")
    local t = e and e.PlayerInteractionType
    return t and t.MailInfo or 17
end

function MAIL:SetOpen(open)
    open = open and true or false
    if open == self.mailOpen then return end
    self.mailOpen = open
    if open then self:RecordCharacter() end
    for _, p in ipairs(self.partOrder) do
        Call(p, open and "OnMailShow" or "OnMailClosed")
    end
end

function MAIL:IsMailOpen()
    return self.mailOpen
end

local core = MAIL:Part("core", {})
local coreOwner = {}

local function OnCoreEvent(_, event, pane)
    if event == "MAIL_SHOW" then
        MAIL:SetOpen(true)
    elseif event == "MAIL_CLOSED" then
        MAIL:SetOpen(false)
    elseif pane == MailPane() then
        MAIL:SetOpen(event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
    end
end

function core:Update(active)
    MAIL.Events(coreOwner, active, OnCoreEvent, "MAIL_SHOW", "MAIL_CLOSED",
        "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
    if active then MAIL:RecordCharacter() end
end
