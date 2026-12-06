-------------------------------------------------------------------------------
-- GravityUI v2 - Bags (core)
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
    desc  = "Combined bag window with categories, search, sorting, bag bar and a matching bank (character + Warband).",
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
        showMoney = true,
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
GUI:RegisterGlobalDefaults("bags", { junk = {}, notJunk = {}, assign = {} })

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

local function TabIDs(prefix, fallbackFirst, max)
    local out = {}
    for i = 1, max do
        local id = BagIndex[prefix .. i]
        if id == nil and i <= max then id = fallbackFirst + i - 1 end
        out[#out + 1] = id
    end
    return out
end
B.CHAR_TABS = TabIDs("CharacterBankTab_", 6, 6)
B.ACCOUNT_TABS = TabIDs("AccountBankTab_", 12, 5)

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
    return self:IsEnabled() and not self.conflict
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

-- money: 12345678 -> "1,234|cffffd100g|r 56|cffc7c7cfs|r 78|cffeda55fc|r"
function B.Money(copper, short)
    copper = B.Safe(copper)
    copper = math.floor(tonumber(copper) or 0)
    local CI = C_CurrencyInfo
    if not short and CI and CI.GetCoinTextureString then
        local ok, s = pcall(CI.GetCoinTextureString, copper)
        if ok and s then return s end
    end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local gs = BreakUpLargeNumbers and BreakUpLargeNumbers(g) or tostring(g)
    if short then
        if g > 0 then return gs .. "|cffffd100g|r" end
        if s > 0 then return s .. "|cffc7c7cfs|r" end
        return c .. "|cffeda55fc|r"
    end
    return ("%s|cffffd100g|r %d|cffc7c7cfs|r %d|cffeda55fc|r"):format(gs, s, c)
end

-------------------------------------------------------------------------------
-- Hidden parent for Blizzard's bag / bank frames
-------------------------------------------------------------------------------
local hider
local reparented = U.WeakTable()     -- frame -> original parent

local function Hider()
    if not hider then
        hider = CreateFrame("Frame", "GravityUIv2_BagsHider", UIParent)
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
    for i = 1, n do Reparent(G_("ContainerFrame" .. i)) end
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
    Hook("ToggleBag", Toggle)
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
B.dirty = {}             -- [bagID] = true since the last refresh

local function OnEvent(_, event, a1, a2)
    if event == "BAG_UPDATE" then
        if a1 then B.dirty[a1] = true end
    elseif event == "BAG_UPDATE_DELAYED" then
        B:Refresh("items")
    elseif event == "ITEM_LOCK_CHANGED" then
        if a1 and a2 then EachWindow("UpdateLock", a1, a2) end
    elseif event == "BAG_UPDATE_COOLDOWN" then
        EachWindow("UpdateCooldowns")
    elseif event == "INVENTORY_SEARCH_UPDATE" then
        EachWindow("UpdateSearch")
    elseif event == "PLAYER_MONEY" or event == "ACCOUNT_MONEY" or event == "CURRENCY_DISPLAY_UPDATE" then
        EachWindow("UpdateFooter")
    elseif event == "BAG_CONTAINER_UPDATE" or event == "PLAYERBANKSLOTS_CHANGED" then
        B:Refresh("all", 0.1)
    elseif event == "EQUIPMENT_SETS_CHANGED" or event == "PLAYER_EQUIPMENT_CHANGED" then
        if B.Data then B.Data:InvalidateGear() end
        B:Refresh("items", 0.2)
    elseif event == "QUEST_ACCEPTED" or event == "QUEST_REMOVED" or event == "UNIT_QUEST_LOG_CHANGED"
        or event == "BAG_NEW_ITEMS_UPDATED" then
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
    "BAG_UPDATE", "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN", "INVENTORY_SEARCH_UPDATE",
    "PLAYER_MONEY", "ACCOUNT_MONEY", "CURRENCY_DISPLAY_UPDATE", "BAG_CONTAINER_UPDATE", "PLAYERBANKSLOTS_CHANGED",
    "EQUIPMENT_SETS_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "QUEST_ACCEPTED", "QUEST_REMOVED", "UNIT_QUEST_LOG_CHANGED",
    "BAG_NEW_ITEMS_UPDATED", "GET_ITEM_INFO_RECEIVED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
    "TRADE_SHOW", "TRADE_CLOSED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "PLAYER_REGEN_ENABLED",
}

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
local noticeShown = false

function B:OnEnable()
    self.conflict = self:Conflict()
    if self.conflict then
        if not noticeShown then
            noticeShown = true
            self:Print(("%s is loaded and handles the bags - the GravityUI bag module stays inactive."):format(self.conflict))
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

-- /gui2 bags (open / close) for tests and macros
function B:Slash()
    if not self:IsActive() then
        self:Print(self.conflict and (self.conflict .. " handles the bags.") or "The Bags module is disabled.")
        return
    end
    self:ToggleBags()
end
