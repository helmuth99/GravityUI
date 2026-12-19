-------------------------------------------------------------------------------
-- GravityUI - Bags (core)
-- Own bag and bank windows that replace Blizzard's container frames:
--   * Inventory.lua - one combined bag window (categories / one bag / per bag)
--   * Bank.lua      - character bank tabs + Warband bank tabs
--   * Frame.lua     - shared window chrome, layout engine, footer
--   * Slots.lua     - item slots (Blizzard ContainerFrameItemButtonTemplate)
--   * Data.lua      - item scan, item level, junk, upgrade check
--   * Categories.lua- automatic + custom categories, visual sorting
--
-- Blizzard integration (taint notes):
--   * Blizzard's ContainerFrame1..N / ContainerFrameCombinedBags and BankFrame
--     are reparented into a hidden frame while the module is active. Nothing
--     is hidden with Hide(), no script is replaced, no field is written.
--     BankFrame is only reparented while it is closed (reparenting an open
--     bank would fire its OnHide, which closes the bank).
--   * Opening / closing follows Blizzard's own calls through hooksecurefunc:
--     ToggleAllBags / ToggleBackpack / ToggleBag toggle the window,
--     OpenAllBags(frame) / OpenAllBagsMatchingContext(frame) open it for a
--     merchant, mailbox, bank ... (per window switch), CloseAllBags(frame)
--     closes it again when that window opened it. No Blizzard bag function is
--     ever called from here, so Blizzard's state is never tainted.
--   * The bank's own panel (BankPanel) is never touched: every right-click in
--     the bags reads BankPanel's bank type, a written field would taint item
--     use for the whole session.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local B = GUI:NewModule("Bags", {
    label = "Bags",
    desc  = GUI.isForever and "Combined bag window with categories, search, sorting, bag bar and a matching bank."
        or "Combined bag window with categories, search, sorting, bag bar and a matching bank (character + Warband).",
    key   = "bags",
    order = 65,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        -- view / behaviour
        view = "categories",        -- "categories" | "onebag" | "perbag"
        autoOpen = {                -- open the bags together with ...
            merchant = true, mail = true, bank = true, auction = true, trade = true,
            guildbank = true, scrapper = true, upgrade = true, socket = true, other = true,
        },
        autoClose = true,           -- ... and close them again with that window
        openWithCharacter = false,  -- character window opens / closes the bags
        clearNewOnClose = true,     -- Blizzard's "new item" flags end when the bags close
        mergeStacks = false,        -- categories: one icon per item with the summed count
        compactEmpty = true,        -- categories: free slots as one tile with a counter
        separateReagent = true,     -- one bag: the reagent bag as its own block
        showBagBar = false,         -- equipped bags below the header
        reverseSort = false,        -- Blizzard sort fills from the last bag
        sortMode = "quality",       -- visual order inside categories
        freeFormat = "free_total",  -- "free_total" | "used_total" | "free"
        footerFree = "bags",        -- footer counter: "bags" | "both" | "off"
        reagentTile = true,         -- categories: free reagent slots get their own tile
        freeColorMode = "accent",   -- free bag slots: "accent" | "custom"
        freeColor = { 0.4, 0.85, 0.4 },
        freeWarn = true,            -- yellow / red when few bag slots are free
        freeWarnYellow = 10,
        freeWarnRed = 4,
        showMoney = true,
        moneySymbol = "icon",     -- "icon" | "letter" | "none"
        moneyCoins = true,          -- silver / copper after the gold
        showCurrencies = true,
        -- layout
        columns = 12,
        iconSize = 36,
        spacing = 4,
        padding = 8,
        scale = 1,
        flow = true,                -- small categories side by side
        maxHeight = 80,             -- % of the screen, then the window scrolls
        locked = false,             -- window can't be dragged (Edit Mode still works)
        -- item overlays
        showItemLevel = true,
        ilvlColor = "quality",      -- "quality" | "white" | "custom"
        ilvlCustom = { 1, 0.82, 0 },
        ilvlPos = "TOPLEFT",
        showBindText = true,        -- BoE / WuE on unbound gear
        showKeystone = true,
        qualityBorder = true,
        borderMinQuality = 2,       -- 0 poor .. 4 epic; lower qualities keep the theme border
        junkCoin = true,
        junkDesaturate = false,
        newGlow = true,
        upgradeArrow = true,
        iconZoom = 0.08,
        countFont = { font = "", outline = "OUTLINE", size = 12 },
        ilvlFont  = { font = "", outline = "OUTLINE", size = 11 },
        titleFont = { font = "", outline = "global", size = 12 },
        -- colors (theme unless overridden)
        useThemeColors = true,
        bgColor = { 0.055, 0.059, 0.071, 0.94 },
        borderColor = { 0, 0, 0, 1 },
        slotColor = { 0, 0, 0, 0.35 },
        titleAccent = true,         -- category titles in the accent color
        -- categories
        catDisabled = {},           -- [key] = true
        custom = {},                -- { { key, name, match, enabled } }
        -- catOrder = { keys }      -- no default (lists must not be merged)
        -- bank
        bank = {
            view = "grid",          -- "grid" (slot order) | "categories"
            columns = 14,
            iconSize = 36,
            spacing = 4,
            scale = 1,
            flow = true,
            maxHeight = 80,
            locked = false,
            compactEmpty = true,    -- categories: free slots as one tile
            lastType = "character", -- "character" | "account"
            routeRightClick = true, -- right-click in the bags deposits into the shown Warband bank
        },
    },
})

-- account-wide: manual junk marks and manual category assignments (by item ID)
GUI:RegisterGlobalDefaults("bags", { junk = {}, notJunk = {}, assign = {}, gold = {} })

local function DB() return GUI.db.profile.bags end
local function G() return GUI.db.global.bags end
B.DB, B.G = DB, G

-------------------------------------------------------------------------------
-- Constants
-------------------------------------------------------------------------------
local BagIndex = (Enum and Enum.BagIndex) or {}
B.BACKPACK = BagIndex.Backpack or 0
B.REAGENT = BagIndex.ReagentBag or 5
local numBags = (Constants and Constants.InventoryConstants and Constants.InventoryConstants.NumBagSlots) or 4
B.INVENTORY = {}
for i = 0, numBags do B.INVENTORY[#B.INVENTORY + 1] = i end
B.INVENTORY[#B.INVENTORY + 1] = B.REAGENT
-- the bag with reagent-bag rules (own category, own free slot tile / counter).
-- WoW Forever: the fifth slot (same bag ID) is a plain bag slot -> no such bag.
B.REAGENT_BAG = (not GUI.isForever) and B.REAGENT or false
-- WoW Forever: no Warband bank (the account bank type is never shown or used)
B.WARBAND = not GUI.isForever
-- WoW Forever: the keyring keeps Blizzard's own keyring window
B.KEYRING = GUI.isForever and BagIndex.Keyring or nil

local function TabIDs(prefix, fallbackFirst, max)
    local out = {}
    for i = 1, max do
        local id = BagIndex[prefix .. i]
        if id == nil and i <= max then id = fallbackFirst + i - 1 end
        out[#out + 1] = id
    end
    return out
end
if GUI.isForever then
    -- WoW Forever: CharacterBankTab_1 is the base bank, _2 .. _9 the bank bag
    -- slots (only the enum keys the client has); no Warband tabs
    B.CHAR_TABS, B.ACCOUNT_TABS = {}, {}
    for i = 1, 9 do
        local id = BagIndex["CharacterBankTab_" .. i]
        if id then B.CHAR_TABS[#B.CHAR_TABS + 1] = id end
    end
    -- container that holds the bags of the bank bag slots (slot n = tab n)
    B.BANK_BAG_SLOTS = BagIndex.Characterbanktab
    B.CHAR_TAB_FIRST = BagIndex.CharacterBankTab_1
else
    B.CHAR_TABS = TabIDs("CharacterBankTab_", 6, 6)
    B.ACCOUNT_TABS = TabIDs("AccountBankTab_", 12, 5)
end

local BankType = (Enum and Enum.BankType) or {}
B.BANK_CHARACTER = BankType.Character or 0
B.BANK_ACCOUNT = BankType.Account or 2

-- Edit Mode movers of the two windows
B.MOVERS = {
    Bags = { label = "Bags", pos = { "BOTTOMRIGHT", "BOTTOMRIGHT", -60, 110 } },
    Bank = { label = "Bank", pos = { "TOPLEFT", "TOPLEFT", 40, -120 } },
}

B.AUTO_OPEN = {
    { key = "merchant", label = "Merchant" },
    { key = "mail", label = "Mailbox" },
    { key = "bank", label = "Bank" },
    { key = "auction", label = "Auction House" },
    { key = "trade", label = "Trade" },
    { key = "guildbank", label = "Guild Bank" },
    { key = "scrapper", label = "Scrapping Machine" },
    { key = "upgrade", label = "Upgrades & Catalyst" },
    { key = "socket", label = "Socketing" },
    { key = "other", label = "Other windows" },
}
if GUI.isForever then
    -- WoW Forever: no scrapper, item upgrades / catalyst or socketing
    local keep = {}
    for _, e in ipairs(B.AUTO_OPEN) do
        if e.key ~= "scrapper" and e.key ~= "upgrade" and e.key ~= "socket" then keep[#keep + 1] = e end
    end
    B.AUTO_OPEN = keep
end

-- Blizzard frame name -> auto-open key
local FRAME_KEYS = {
    MerchantFrame = "merchant",
    MailFrame = "mail", InboxFrame = "mail", SendMailFrame = "mail",
    BankFrame = "bank",
    AuctionHouseFrame = "auction", AuctionFrame = "auction",
    TradeFrame = "trade",
    GuildBankFrame = "guildbank",
    ScrappingMachineFrame = "scrapper",
    ItemInteractionFrame = "upgrade", ItemUpgradeFrame = "upgrade", AzeriteEssenceUI = "upgrade",
    AzeriteRespecFrame = "upgrade", RuneforgeFrame = "upgrade",
    ItemSocketingFrame = "socket",
}

-- other bag addons replace the Blizzard bags themselves
local CONFLICTS = { "Baganator", "Bagnon", "AdiBags", "ArkInventory", "BetterBags", "Sorted", "EllesmereUIBags" }

local function Loaded(name)
    local A = rawget(_G, "C_AddOns")
    if not (A and A.IsAddOnLoaded) then return false end
    local ok, loaded = pcall(A.IsAddOnLoaded, name)
    return ok and loaded and true or false
end
B.Loaded = Loaded

function B:Conflict()
    for _, name in ipairs(CONFLICTS) do
        if Loaded(name) then return name end
    end
end

-- module on and nothing else owns the bags
function B:IsActive()
    return self:IsEnabled() and not self.conflict and not self.padStandDown
end

-------------------------------------------------------------------------------
-- Small helpers shared by every file
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue
function B.Safe(v)
    if v ~= nil and issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function G_(name) return rawget(_G, name) end
B.Global = G_

function B.Call(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
    return ok
end

-- WoW Forever: bags that hold one kind of item only (quivers, ammo pouches,
-- soul / herb / enchanting bags ...) report a bag family; 0 = a plain bag.
-- Always 0 on Retail (the reagent bag has its own rules there). Read once
-- per frame and bag (the layout asks for many slots of the same bag).
local familyCache, familyStamp = {}, nil

-- family from the equipped bag item itself (some special bags report 0 as
-- the container's family): GetItemFamily of the bag, else its class /
-- subclass (quiver / ammo pouch / soul bag / profession bag)
local function ItemBagFamily(bag)
    local toInv = C_Container and C_Container.ContainerIDToInventoryID
    if not toInv then return 0 end
    local ok, inv = pcall(toInv, bag)
    if not ok or type(inv) ~= "number" then return 0 end
    local id = GetInventoryItemID("player", inv)
    if type(id) ~= "number" then return 0 end
    local getFam = (C_Item and C_Item.GetItemFamily) or rawget(_G, "GetItemFamily")
    if getFam then
        local ok2, fam = pcall(getFam, id)
        fam = ok2 and tonumber(B.Safe(fam)) or 0
        if fam ~= 0 then return fam end
    end
    local info = (C_Item and C_Item.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant")
    if not info then return 0 end
    local _, _, _, _, _, classID, subclassID = info(id)
    local CLS = (Enum and Enum.ItemClass) or {}
    if classID == (CLS.Quiver or 11) then return subclassID == 3 and 2 or 1 end
    if classID == (CLS.Container or 1) and type(subclassID) == "number" and subclassID ~= 0 then
        return subclassID == 1 and 4 or 32       -- soul bag / profession bag
    end
    return 0
end

function B.BagFamily(bag)
    if not GUI.isForever or bag == nil or bag == B.BACKPACK then return 0 end
    local now = GetTime()
    if familyStamp ~= now then
        wipe(familyCache)
        familyStamp = now
    end
    local v = familyCache[bag]
    if v == nil then
        local ok, _, fam = pcall(C_Container.GetContainerNumFreeSlots, bag)
        v = ok and tonumber(B.Safe(fam)) or 0
        if v == 0 then v = ItemBagFamily(bag) end
        familyCache[bag] = v
    end
    return v
end

function B.IsSpecialBag(bag)
    return B.BagFamily(bag) ~= 0
end

-- WoW Forever: an equipped reagent bag (container subclass 11, e.g. "Woolen
-- Reagent Bag") - its free slots get the reagent tile like on Retail
local reagentCache, reagentStamp = {}, nil
function B.IsForeverReagentBag(bag)
    if not GUI.isForever or bag == nil or bag == B.BACKPACK then return false end
    local now = GetTime()
    if reagentStamp ~= now then
        wipe(reagentCache)
        reagentStamp = now
    end
    local v = reagentCache[bag]
    if v == nil then
        v = false
        local toInv = C_Container and C_Container.ContainerIDToInventoryID
        local ok, inv = false, nil
        if toInv then ok, inv = pcall(toInv, bag) end
        local id = ok and type(inv) == "number" and GetInventoryItemID("player", inv)
        local info = (C_Item and C_Item.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant")
        if type(id) == "number" and info then
            local _, _, _, _, _, classID, subclassID = info(id)
            local CLS = (Enum and Enum.ItemClass) or {}
            local SUB = (Enum and Enum.ItemContainerSubclass) or {}
            v = classID == (CLS.Container or 1) and subclassID == (SUB.ReagentBag or 11)
        end
        reagentCache[bag] = v
    end
    return v
end

-- bags whose free slots count as reagent slots (Retail: the reagent bag)
function B.IsReagentSlotBag(bag)
    return (B.REAGENT_BAG and bag == B.REAGENT_BAG) or B.IsForeverReagentBag(bag)
end

-- arrows (1) / bullets (2) / soul shards (4) only: quiver, ammo pouch, soul bag
function B.IsAmmoBag(bag)
    local f = B.BagFamily(bag)
    return f ~= 0 and bit.band(f, 7) ~= 0
end

-- registers / unregisters a list of events for an owner
function B.Events(owner, on, handler, ...)
    for i = 1, select("#", ...) do
        local ev = select(i, ...)
        if on then GUI:RegisterEvent(ev, owner, handler) else GUI:UnregisterEvent(ev, owner) end
    end
end

-- font of a text config ({ font, outline, size }) incl. the global font chain
function B.ApplyFont(fs, cfg, fallbackOutline)
    GUI.Theme:ApplyTextFont(fs, cfg, cfg and cfg.size or 12, fallbackOutline)
end

function B:Colors()
    local db, T = DB(), GUI.Theme
    if db.useThemeColors then
        local r, g, b, a = T:Color("bg")
        local br, bg, bb, ba = T:Color("border")
        return { r, g, b, a }, { br, bg, bb, ba }
    end
    return db.bgColor, db.borderColor
end

-- color of the free bag slot count: accent / own color, warning colors
-- when few slots are left (reagent slots stay dim, see Slots / Inventory)
function B:FreeColor(free)
    local db = DB()
    if db.freeWarn ~= false and free then
        if free < (tonumber(db.freeWarnRed) or 4) then return 1, 0.25, 0.25 end
        if free < (tonumber(db.freeWarnYellow) or 10) then return 1, 0.82, 0 end
    end
    if db.freeColorMode == "custom" and type(db.freeColor) == "table" then
        return db.freeColor[1] or 1, db.freeColor[2] or 1, db.freeColor[3] or 1
    end
    return GUI.Theme:Accent()
end

function B.Hex(r, g, b)
    return ("|cff%02x%02x%02x"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- 1234567 -> "1,234,567" (client separator through BreakUpLargeNumbers)
function B.Thousands(n)
    n = math.floor(tonumber(n) or 0)
    local f = rawget(_G, "BreakUpLargeNumbers")
    if f then
        local ok, s = pcall(f, n)
        if ok and type(s) == "string" then return s end
    end
    local s = tostring(math.abs(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return (n < 0 and "-" or "") .. out
end

local COIN_ICON = {
    g = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t",
    s = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t",
    c = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t",
}
local COIN_HEX = { g = "|cffffd100", s = "|cffc7c7cf", c = "|cffeda55f" }
local function Coin(kind, symbol)
    if symbol == "icon" then return COIN_ICON[kind] end
    if symbol == "none" then return "" end
    return COIN_HEX[kind] .. kind .. "|r"
end

B.MONEY_SYMBOLS = {
    { value = "icon", text = "Coin icons" },
    { value = "letter", text = "Letters (1,234g)" },
    { value = "none", text = "Number only" },
}

-- money text; coins: silver / copper too (nil = setting), symbol: nil = setting
function B.Money(copper, coins, symbol)
    copper = B.Safe(copper)
    copper = math.floor(tonumber(copper) or 0)
    local db = GUI.db and GUI.db.profile.bags
    if coins == nil then coins = not db or db.moneyCoins ~= false end
    symbol = symbol or (db and db.moneySymbol) or "icon"
    local neg = copper < 0
    copper = math.abs(copper)
    local g, s, c = math.floor(copper / 10000), math.floor((copper % 10000) / 100), copper % 100
    local text
    if coins then
        local sep = symbol == "none" and "." or " "
        if g > 0 then
            text = B.Thousands(g) .. Coin("g", symbol) .. sep .. s .. Coin("s", symbol) .. sep .. c .. Coin("c", symbol)
        elseif s > 0 then
            text = s .. Coin("s", symbol) .. sep .. c .. Coin("c", symbol)
        else
            text = c .. Coin("c", symbol)
        end
    else
        text = B.Thousands(g) .. Coin("g", symbol)
    end
    return (neg and "-" or "") .. text
end

-------------------------------------------------------------------------------
-- Gold of every character (tooltip of the money in the footer)
-- Own record per character (global.bags.gold), merged with the gold data of
-- the Data Panels (global.datapanels.gold) and the Alt Manager
-- (global.altmanager.characters) - the same character only once.
-------------------------------------------------------------------------------
local function CharKey(name, realm)
    name = tostring(name or ""):lower()
    realm = tostring(realm or ""):gsub("[%s%-']", ""):lower()
    return name .. "-" .. realm
end

function B:SaveGold()
    local g = GUI.db and GUI.db.global.bags
    if not g then return end
    local money = B.Safe(GetMoney())
    if not money then return end
    g.gold = type(g.gold) == "table" and g.gold or {}
    local _, class = UnitClass("player")
    if GUI.isForever then
        -- WoW Forever: no realms ("Name Surname"), same key as the Data Panels
        local name, realm = GUI.Compat.CharName()
        if not name then return end
        g.gold[U.PlayerKey()] = { money = money, class = class, name = name, realm = realm or "" }
        return
    end
    local name, realm = UnitName("player"), GetRealmName()
    if B.Safe(name) == nil or B.Safe(realm) == nil then return end
    g.gold[name .. " - " .. realm] = { money = money, class = class, name = name, realm = realm }
end

function B:AllGold()
    local list, seen = {}, {}
    local function Add(name, realm, money, class)
        money = tonumber(money)
        if not (name and money) then return end
        local k = CharKey(name, realm)
        if seen[k] then return end
        seen[k] = true
        list[#list + 1] = { name = name, realm = realm or "", money = money, class = class }
    end
    local glob = GUI.db and GUI.db.global or {}
    local own = glob.bags and glob.bags.gold
    if type(own) == "table" then
        for _, d in pairs(own) do
            if type(d) == "table" then Add(d.name, d.realm, d.money, d.class) end
        end
    end
    local am = glob.altmanager and glob.altmanager.characters
    if type(am) == "table" then
        for _, d in pairs(am) do
            if type(d) == "table" and not d.hidden then Add(d.name, d.realm, d.money, d.class) end
        end
    end
    local dp = glob.datapanels and glob.datapanels.gold
    if type(dp) == "table" then
        for key, d in pairs(dp) do
            local name, realm = tostring(key):match("^(.-) %- (.+)$")
            local money = type(d) == "table" and d.money or d
            Add(name or tostring(key), realm, money, type(d) == "table" and d.class or nil)
        end
    end
    table.sort(list, function(a, b) return a.money > b.money end)
    return list
end

function B:GoldTooltip(tt)
    local list = self:AllGold()
    local me = CharKey(UnitName("player"), GetRealmName())
    local myRealm = tostring(GetRealmName() or ""):gsub("[%s%-']", ""):lower()
    if GUI.isForever then
        local name, realm = GUI.Compat.CharName()
        me = CharKey(name, realm or "")
        myRealm = tostring(realm or ""):gsub("[%s%-']", ""):lower()
    end
    local total = 0
    tt:AddLine(MONEY or "Gold", 1, 1, 1)
    local shown = 0
    for _, c in ipairs(list) do
        total = total + c.money
        shown = shown + 1
        local key = CharKey(c.name, c.realm)
        if shown <= 20 or key == me then
            local r, g, b = U.ClassColor(c.class)
            local realm = tostring(c.realm or "")
            local realmText = (realm ~= "" and realm:gsub("[%s%-']", ""):lower() ~= myRealm) and (" |cff8a8a8a" .. realm .. "|r") or ""
            tt:AddDoubleLine((key == me and "• " or "") .. U.Colorize(c.name, r, g, b) .. realmText, B.Money(c.money, false),
                1, 1, 1, 1, 1, 1)
        end
    end
    if #list == 0 then
        tt:AddDoubleLine(UnitName("player") or "", B.Money(GetMoney(), false), 1, 1, 1, 1, 1, 1)
        total = B.Safe(GetMoney()) or 0
    end
    if B.WARBAND and C_Bank and C_Bank.FetchDepositedMoney then
        local ok, m = pcall(C_Bank.FetchDepositedMoney, B.BANK_ACCOUNT)
        m = ok and B.Safe(m) or nil
        if m and m > 0 then
            tt:AddLine(" ")
            tt:AddDoubleLine(ACCOUNT_BANK_PANEL_TITLE or "Warband Bank", B.Money(m, false), 0.0, 0.8, 1, 1, 1, 1)
            total = total + m
        end
    end
    tt:AddLine(" ")
    tt:AddDoubleLine(TOTAL or "Total", B.Money(total, false), 1, 0.82, 0, 1, 1, 1)
end

-------------------------------------------------------------------------------
-- Hidden parent for Blizzard's bag / bank frames
-------------------------------------------------------------------------------
local hider
local reparented = U.WeakTable()     -- frame -> original parent

local function Hider()
    if not hider then
        hider = CreateFrame("Frame", "GravityUI_BagsHider", UIParent)
        hider:Hide()
        hider:SetAllPoints(UIParent)
    end
    return hider
end

local function Reparent(f)
    if type(f) ~= "table" or not f.GetParent then return end
    local p = f:GetParent()
    if p == Hider() then return end
    reparented[f] = p or UIParent
    f:SetParent(hider)
end

local function Restore(f)
    if type(f) ~= "table" or not f.GetParent then return end
    if f:GetParent() ~= hider then return end
    local p = reparented[f]
    reparented[f] = nil
    f:SetParent(p or UIParent)
end

function B:HideBlizzardBags()
    if not self:IsActive() then return end
    local n = G_("NUM_CONTAINER_FRAMES") or 13
    for i = 1, n do
        local f = G_("ContainerFrame" .. i)
        if not (B.KEYRING and B.IsKeyringFrame(f)) then Reparent(f) end
    end
    Reparent(G_("ContainerFrameCombinedBags"))
end

function B:RestoreBlizzardBags()
    local n = G_("NUM_CONTAINER_FRAMES") or 13
    for i = 1, n do Restore(G_("ContainerFrame" .. i)) end
    Restore(G_("ContainerFrameCombinedBags"))
end

-- the bank frame only moves while it is closed (see header)
function B:HideBlizzardBank()
    local bf = G_("BankFrame")
    if not bf or not self:IsActive() then return end
    if bf:GetParent() == hider then return end
    if bf:IsShown() then
        self.bankReparentPending = true
        return
    end
    self.bankReparentPending = nil
    Reparent(bf)
end

function B:RestoreBlizzardBank()
    local bf = G_("BankFrame")
    if not bf then return end
    self.bankReparentPending = nil
    Restore(bf)
end

-------------------------------------------------------------------------------
-- WoW Forever: the keyring (no place in our window) keeps Blizzard's own
-- keyring frame. Blizzard opens it into the hidden parent (its anchors are
-- set there: the hidden parent covers UIParent); while it shows, that one
-- container frame goes back to its own parent. The frames are shared, so a
-- closed one (own shown flag clear) is parked again.
-------------------------------------------------------------------------------
function B.IsKeyringFrame(f)
    if not (B.KEYRING and type(f) == "table" and f.IsShown and f.MatchesBagID) then return false end
    if not f:IsShown() then return false end
    local ok, v = pcall(f.MatchesBagID, f, B.KEYRING)
    return ok and v and true or false
end

local keyringHooked = U.WeakTable()
function B:ReleaseKeyring()
    if not (B.KEYRING and self:IsActive()) then return end
    local get = G_("ContainerFrameUtil_GetShownFrameForID")
    if type(get) ~= "function" then return end
    local ok, f = pcall(get, B.KEYRING)
    if not (ok and type(f) == "table" and f.GetParent) then return end
    Restore(f)
    if not keyringHooked[f] then
        keyringHooked[f] = true
        f:HookScript("OnHide", function(frame)
            if not frame:IsShown() and B:IsActive() then Reparent(frame) end
        end)
    end
end

-------------------------------------------------------------------------------
-- WoW Forever: the Gamepad interface style drives Blizzard's own bags and
-- bank with the D-pad - the module stands down for the session there
-- (decided when the module turns on; a style change asks for a reload).
-------------------------------------------------------------------------------
function B.GamepadStyle()
    if not GUI.isForever then return false end
    local style, types = rawget(_G, "C_InputInterfaceStyle"), Enum and Enum.InputDeviceInterfaceType
    if not (style and style.GetCurrentStyle and types and types.Gamepad) then return false end
    local ok, cur = pcall(style.GetCurrentStyle)
    return ok and cur == types.Gamepad or false
end

-------------------------------------------------------------------------------
-- Open / close (our window state is the truth; Blizzard's is ignored)
-------------------------------------------------------------------------------
local function FrameKey(frame)
    if type(frame) ~= "table" or not frame.GetName then return nil end
    local ok, name = pcall(frame.GetName, frame)
    if not ok or type(name) ~= "string" then return "other" end
    return FRAME_KEYS[name] or "other"
end

function B:AutoOpen(key)
    local t = DB().autoOpen
    if type(t) ~= "table" then return true end
    return t[key] ~= false
end

function B:ShowBags(opener)
    if not self:IsActive() then return end
    local inv = self:GetInventory()
    if not inv then return end
    if not inv:IsShown() then
        self.openedBy = opener
        inv:Show()
    end
end

-- opener nil = close no matter who opened the bags
function B:HideBags(opener)
    local inv = self.Inventory
    if not (inv and inv:IsShown()) then
        if not opener then self.openedBy = nil end
        return
    end
    if opener then
        if self.openedBy ~= opener then return end
        if not DB().autoClose then
            self.openedBy = nil
            return
        end
    end
    self.openedBy = nil
    inv:Hide()
end

function B:ToggleBags()
    local inv = self.Inventory
    if inv and inv:IsShown() then
        self:HideBags()
    else
        self:ShowBags(nil)
    end
end

-- one toggle per frame (ToggleBackpack -> ToggleBag can fire in the same frame)
local lastToggle
local function Toggle()
    if not B:IsActive() then return end
    local now = GetTime()
    if lastToggle == now then return end
    lastToggle = now
    B:ToggleBags()
end

local hooked = false
local function Hook(name, fn)
    if type(G_(name)) == "function" then hooksecurefunc(name, fn) end
end

local function InstallHooks()
    if hooked then return end
    hooked = true
    Hook("ToggleAllBags", Toggle)
    Hook("ToggleBackpack", Toggle)
    Hook("ToggleBag", function(id)
        -- WoW Forever: the keyring button opens Blizzard's keyring frame, not ours
        if B.KEYRING and id == B.KEYRING then
            if B:IsActive() then B:ReleaseKeyring() end
            return
        end
        Toggle()
    end)
    Hook("OpenAllBags", function(frame)
        if not B:IsActive() then return end
        B:HideBlizzardBags()
        local key = FrameKey(frame)
        if key and not B:AutoOpen(key) then return end
        B:ShowBags(key)
    end)
    Hook("OpenAllBagsMatchingContext", function(frame)
        if not B:IsActive() then return end
        B:HideBlizzardBags()
        local key = FrameKey(frame) or "other"
        if not B:AutoOpen(key) then return end
        B:ShowBags(key)
    end)
    Hook("CloseAllBags", function(frame)
        if not B:IsActive() then return end
        if frame == nil then
            -- a toggle hook in the same frame must not re-open (ToggleBackpack -> CloseAllBags)
            lastToggle = GetTime()
            B:HideBags()
        else
            B:HideBags(FrameKey(frame))
        end
    end)
    -- Blizzard moves its bag frames to a full screen frame and back
    for _, fn in ipairs({ "ContainerFrame_SetFullScreenFrame", "ContainerFrame_ClearFullScreenFrame" }) do
        Hook(fn, function() if B:IsActive() then B:HideBlizzardBags() end end)
    end
end

-- character window opens / closes the bags (optional)
local charHooked = false
function B:UpdateCharacterHook()
    if charHooked or not DB().openWithCharacter then return end
    local cf = G_("CharacterFrame")
    if not cf then return end
    charHooked = true
    cf:HookScript("OnShow", function()
        if B:IsActive() and DB().openWithCharacter then B:ShowBags("character") end
    end)
    cf:HookScript("OnHide", function()
        if B:IsActive() and DB().openWithCharacter then B:HideBags("character") end
    end)
end

-------------------------------------------------------------------------------
-- Windows (created lazily; Inventory.lua / Bank.lua register constructors)
-------------------------------------------------------------------------------
B.windows = {}           -- list of window objects (have :OnBagsChanged etc.)

function B:AddWindow(win)
    for _, w in ipairs(self.windows) do if w == win then return win end end
    self.windows[#self.windows + 1] = win
    return win
end

function B:GetInventory()
    if not self.Inventory and self.CreateInventory then
        self.Inventory = self:CreateInventory()
        if self.Inventory then self:AddWindow(self.Inventory) end
    end
    return self.Inventory
end

function B:GetBank()
    if not self.Bank and self.CreateBank then
        self.Bank = self:CreateBank()
        if self.Bank then self:AddWindow(self.Bank) end
    end
    return self.Bank
end

local function EachWindow(method, ...)
    for _, w in ipairs(B.windows) do
        local fn = w[method]
        if fn then B.Call(fn, w, ...) end
    end
end
B.EachWindow = EachWindow

-------------------------------------------------------------------------------
-- Refresh requests (coalesced; nothing runs while every window is closed)
--   kind: "items" (rescan + layout), "layout" (sizes / positions),
--         "style" (colors / fonts), "all"
-------------------------------------------------------------------------------
local pending = {}
local scheduled = false

local function Flush()
    scheduled = false
    if not B:IsActive() then wipe(pending) return end
    local kinds = pending
    pending = {}
    for _, w in ipairs(B.windows) do
        if w.Refresh then
            if kinds.all or kinds.style or kinds.layout then
                B.Call(w.Refresh, w, kinds.all and "all" or (kinds.style and "style") or "layout")
            elseif kinds.items then
                B.Call(w.Refresh, w, "items")
            end
        end
    end
end

function B:Refresh(kind, delay)
    pending[kind or "all"] = true
    if scheduled then return end
    scheduled = true
    C_Timer.After(delay or 0.05, Flush)
end

-- settings setter used by the options (live)
function B:Set(key, value, kind)
    DB()[key] = value
    self:Refresh(kind or "all", 0)
end

function B:SetBank(key, value, kind)
    DB().bank[key] = value
    self:Refresh(kind or "all", 0)
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local ev = {}

local function OnEvent(_, event, a1, a2)
    if event == "BAG_UPDATE_DELAYED" then
        B:Refresh("items")
    elseif event == "ITEM_LOCK_CHANGED" then
        if a1 and a2 then EachWindow("UpdateLock", a1, a2) end
    elseif event == "BAG_UPDATE_COOLDOWN" then
        EachWindow("UpdateCooldowns")
    elseif event == "INVENTORY_SEARCH_UPDATE" then
        EachWindow("UpdateSearch")
    elseif event == "PLAYER_MONEY" or event == "ACCOUNT_MONEY" or event == "CURRENCY_DISPLAY_UPDATE" then
        if event == "PLAYER_MONEY" then B:SaveGold() end
        EachWindow("UpdateFooter")
    elseif event == "BAG_CONTAINER_UPDATE" or event == "PLAYERBANKSLOTS_CHANGED" then
        B:Refresh("all", 0.1)
    elseif event == "EQUIPMENT_SETS_CHANGED" or event == "PLAYER_EQUIPMENT_CHANGED" then
        if B.Data then B.Data:InvalidateGear() end
        B:Refresh("items", 0.2)
    elseif event == "UNIT_QUEST_LOG_CHANGED" then
        if a1 == "player" then B:Refresh("items", 0.2) end
    elseif event == "QUEST_ACCEPTED" or event == "QUEST_REMOVED" or event == "BAG_NEW_ITEMS_UPDATED" then
        B:Refresh("items", 0.2)
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if B.Data and B.Data:Waiting(a1) then B:Refresh("items", 0.3) end
    elseif event == "MERCHANT_SHOW" or event == "MERCHANT_CLOSED" then
        B.atMerchant = event == "MERCHANT_SHOW"
        B:Refresh("items", 0)
    elseif event == "MAIL_SHOW" or event == "MAIL_CLOSED" or event == "TRADE_SHOW" or event == "TRADE_CLOSED"
        or event == "AUCTION_HOUSE_SHOW" or event == "AUCTION_HOUSE_CLOSED" then
        -- stack merging is paused while items are handed over
        B:Refresh("items", 0.05)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if B.needSlots then
            B.needSlots = nil
            B:Refresh("all", 0)
        end
    end
end

local EVENTS = {
    "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN", "INVENTORY_SEARCH_UPDATE",
    "PLAYER_MONEY", "ACCOUNT_MONEY", "CURRENCY_DISPLAY_UPDATE", "BAG_CONTAINER_UPDATE", "PLAYERBANKSLOTS_CHANGED",
    "EQUIPMENT_SETS_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "QUEST_ACCEPTED", "QUEST_REMOVED", "UNIT_QUEST_LOG_CHANGED",
    "BAG_NEW_ITEMS_UPDATED", "GET_ITEM_INFO_RECEIVED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
    "TRADE_SHOW", "TRADE_CLOSED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "PLAYER_REGEN_ENABLED",
}

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
local noticeShown = false
local padNoticeShown = false

function B:OnEnable()
    self.conflict = self:Conflict()
    if self.conflict then
        if not noticeShown then
            noticeShown = true
            self:Print(("%s is loaded and handles the bags - the GravityUI bag module stays inactive."):format(self.conflict))
        end
        return
    end
    -- WoW Forever: Gamepad interface style -> Blizzard's bags and bank stay
    self.padStandDown = B.GamepadStyle() or nil
    if self.padStandDown then
        if not padNoticeShown then
            padNoticeShown = true
            self:Print("Gamepad interface style: Blizzard's bags and bank stay in use (D-pad navigation). "
                .. "Switch the style and /reload to use the GravityUI bags.")
        end
        return
    end
    InstallHooks()
    B.Events(ev, true, OnEvent, unpack(EVENTS))
    -- Edit Mode movers exist right away (the windows are built on demand)
    for key, m in pairs(B.MOVERS) do
        GUI:CreateMover(key, m.label, 300, 200, m.pos)
        GUI:SetMoverEnabled(key, true)
        if B.EditTabs then GUI:SetMoverSettings(key, B.EditTabs(key)) end
    end
    self.atMerchant = G_("MerchantFrame") and MerchantFrame:IsShown() or false
    self:SaveGold()
    self:HideBlizzardBags()
    self:HideBlizzardBank()
    self:UpdateCharacterHook()
    if self.EnableBank then B.Call(self.EnableBank, self) end
    -- UI Styling: its Blizzard bag / bank skins stand down while we own the bags
    GUI:Fire("BAGS_MODULE_CHANGED", true)
    -- build the bag window and its slots early (out of combat, after login)
    C_Timer.After(1, function()
        if not B:IsActive() then return end
        GUI:RunOOC(function()
            local inv = B:GetInventory()
            if inv and inv.Prewarm then inv:Prewarm() end
        end, "bags-prewarm")
    end)
end

function B:OnDisable()
    B.Events(ev, false, OnEvent, unpack(EVENTS))
    for _, w in ipairs(self.windows) do
        if w.Hide then B.Call(w.Hide, w) end
    end
    self.openedBy = nil
    for key in pairs(B.MOVERS) do GUI:SetMoverEnabled(key, false) end
    if self.DisableBank then B.Call(self.DisableBank, self) end
    self:RestoreBlizzardBags()
    self:RestoreBlizzardBank()
    GUI:Fire("BAGS_MODULE_CHANGED", false)
end

function B:OnProfileChanged()
    self:Refresh("all", 0)
    self:UpdateCharacterHook()
end

GUI:On("THEME_CHANGED", B, function() if B:IsActive() then B:Refresh("style", 0) end end)
GUI:On("PIXEL_SCALE_CHANGED", B, function() if B:IsActive() then B:Refresh("layout", 0) end end)
GUI:On("MOVER_MOVED", B, function(_, _, key)
    if not B:IsActive() then return end
    if key == "Bags" or key == "Bank" then EachWindow("Anchor") end
end)
GUI:On("PROFILE_SECTION_RESET", B, function(_, _, key)
    if key == "bags" and B:IsActive() then B:Refresh("all", 0) end
end)

-- /gui bags (open / close) for tests and macros
function B:Slash()
    if not self:IsActive() then
        self:Print(self.conflict and (self.conflict .. " handles the bags.") or "The Bags module is disabled.")
        return
    end
    self:ToggleBags()
end
