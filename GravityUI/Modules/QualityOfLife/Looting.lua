-------------------------------------------------------------------------------
-- GravityUI - Quality of Life: looting, containers, merchants, auction
-- house, trainers, collections, item transforms, bonus roll confirmation.
-------------------------------------------------------------------------------
local _, GUI = ...
local Q = GUI:GetModule("QualityOfLife")
local DB = Q.DB

local function On(active, key)
    return active and DB()[key] and true or false
end

-------------------------------------------------------------------------------
-- Fast auto loot: takes every slot as soon as the loot is ready. The auto
-- loot modifier (Shift by default) keeps the loot window open.
-------------------------------------------------------------------------------
local Loot = Q:Feature("fastLoot", {})

local function LootAll()
    local n = GetNumLootItems and GetNumLootItems() or 0
    if n == 0 then
        if CloseLoot then CloseLoot() end
        return
    end
    for i = n, 1, -1 do
        if LootSlotHasItem(i) then LootSlot(i) end
    end
end

function Loot:Update(active)
    Q.Events(self, On(active, "fastLoot"), function()
        if IsModifiedClick and IsModifiedClick("AUTOLOOTTOGGLE") then return end
        LootAll()
        -- slots that were still locked (roll / bind confirm) get a second try
        C_Timer.After(0.15, function()
            if GetNumLootItems and GetNumLootItems() > 0 and not (IsModifiedClick and IsModifiedClick("AUTOLOOTTOGGLE")) then
                for i = GetNumLootItems(), 1, -1 do
                    if LootSlotHasItem(i) then LootSlot(i) end
                end
            end
        end)
    end, "LOOT_READY")
end

-------------------------------------------------------------------------------
-- Auto open containers (bags, caches, parcels). Pauses in combat and while a
-- merchant, mailbox, bank or auction house is open (UseContainerItem would
-- sell / deposit there). Warbound containers can be excluded; the check uses
-- the item's bind type, which works anywhere (the bank-type test of v1 only
-- answered correctly inside a bank session).
-------------------------------------------------------------------------------
local Open = Q:Feature("openContainers", {})
local openable = {}          -- itemID -> true/false (tooltip "<Right Click to Open>")
local opening, scheduled = false, false

local ARTISAN_PAYOUT_ITEM, ARTISAN_PAYOUT_CURRENCY = 246585, 3376

local WARBOUND = {}
do
    local B = Enum and Enum.ItemBind
    if B then
        for _, k in ipairs({ "ToWoWAccount", "ToBnetAccount", "ToBnetAccountUntilEquipped" }) do
            if B[k] then WARBOUND[B[k]] = true end
        end
    end
end

local BLOCKING_NPCS = { "Merchant", "MailInfo", "Banker", "CharacterBanker", "AccountBanker", "GuildBanker", "Auctioneer", "VoidStorageBanker" }

local function Blocked()
    if InCombatLockdown() then return true end
    if MerchantFrame and MerchantFrame:IsShown() then return true end
    if LootFrame and LootFrame:IsShown() then return true end
    local PIM, PIT = C_PlayerInteractionManager, Enum and Enum.PlayerInteractionType
    if PIM and PIM.IsInteractingWithNpcOfType and PIT then
        for _, k in ipairs(BLOCKING_NPCS) do
            if PIT[k] and PIM.IsInteractingWithNpcOfType(PIT[k]) then return true end
        end
    end
    return false
end

-- true = warbound, false = not, nil = item data not loaded yet (skip for now)
local function IsWarbound(bag, slot, itemID)
    if not (C_Item and C_Item.GetItemInfo) then return false end
    local bind = select(14, C_Item.GetItemInfo(itemID))
    if bind == nil then return nil end
    if WARBOUND[bind] then return true end
    local B = Enum and Enum.ItemBind
    if B and bind == B.OnEquip and C_Item.IsBoundToAccountUntilEquip and ItemLocation then
        local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
        if loc and C_Item.DoesItemExist(loc) then
            return C_Item.IsBoundToAccountUntilEquip(loc) and true or false
        end
    end
    return false
end

local function IsOpenable(itemID, bag, slot)
    local cached = openable[itemID]
    if cached ~= nil then return cached end
    local data = C_TooltipInfo and C_TooltipInfo.GetBagItem and C_TooltipInfo.GetBagItem(bag, slot)
    if not (data and data.lines) then return false end
    for _, line in ipairs(data.lines) do
        local t = line.leftText
        if t and not Q.Secret(t) and t == ITEM_OPENABLE then
            openable[itemID] = true
            return true
        end
    end
    -- only remember "no" once the item data is complete (fresh items load late)
    if C_Item.IsItemDataCachedByID and C_Item.IsItemDataCachedByID(itemID) then openable[itemID] = false end
    return false
end

local function CurrencyCapped(id)
    local CI = C_CurrencyInfo
    if not CI then return false end
    if CI.PlayerHasMaxQuantity then return CI.PlayerHasMaxQuantity(id) and true or false end
    local info = CI.GetCurrencyInfo and CI.GetCurrencyInfo(id)
    return info and (info.maxQuantity or 0) > 0 and (info.quantity or 0) >= info.maxQuantity or false
end

-- slots already tried (bag * 1000 + slot -> itemID / stack count): a
-- container that was not used up (bags full, level requirement ...) is not
-- tried again until that slot changes or bag space was freed
local triedID, triedCount = {}, {}
local lastFree

local function FreeSlots(lastBag)
    if not C_Container.GetContainerNumFreeSlots then return 1 end
    local free = 0
    for bag = 0, lastBag do
        free = free + (tonumber((C_Container.GetContainerNumFreeSlots(bag))) or 0)
    end
    return free
end

local function ScanAndOpen()
    scheduled = false
    local db = DB()
    if not (Q:IsEnabled() and db.openContainers) or opening or Blocked() then return end
    if not (C_Container and C_Container.GetContainerItemInfo and C_Container.GetContainerNumSlots) then return end
    local lastBag = NUM_BAG_SLOTS or 4
    local free = FreeSlots(lastBag)
    if lastFree and free > lastFree then
        wipe(triedID)
        wipe(triedCount)
    end
    lastFree = free
    if free <= 0 then return end
    for bag = 0, lastBag do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            local key = bag * 1000 + slot
            local count = info and info.stackCount or 1
            if triedID[key] and (triedID[key] ~= id or triedCount[key] ~= count) then
                triedID[key], triedCount[key] = nil, nil
            end
            if id and not info.isLocked and not triedID[key] and IsOpenable(id, bag, slot) then
                local skip = false
                if db.openExcludeWarbound then
                    local wb = IsWarbound(bag, slot, id)
                    skip = (wb ~= false)
                end
                if not skip and db.openHoldCappedPayouts and id == ARTISAN_PAYOUT_ITEM then
                    skip = CurrencyCapped(ARTISAN_PAYOUT_CURRENCY)
                end
                if not skip then
                    opening = true
                    triedID[key], triedCount[key] = id, count
                    C_Container.UseContainerItem(bag, slot)
                    C_Timer.After(0.5, function()
                        opening = false
                        ScanAndOpen()
                    end)
                    return
                end
            end
        end
    end
end

local function Schedule()
    if scheduled then return end
    scheduled = true
    C_Timer.After(0.3, ScanAndOpen)
end

function Open:Update(active)
    local on = On(active, "openContainers")
    Q.Events(self, on, Schedule, "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED", "MERCHANT_CLOSED", "MAIL_CLOSED",
        "BANKFRAME_CLOSED", "LOOT_CLOSED", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
    if on then Schedule() end
end

-------------------------------------------------------------------------------
-- Auto unwrap collections: clears the "new" fanfare of mounts, pets and toys
-- so the collections button stops nagging.
-------------------------------------------------------------------------------
local Unwrap = Q:Feature("unwrapCollections", {})

local function ClearFanfares()
    if not (Q:IsEnabled() and DB().unwrapCollections) or InCombatLockdown() then return end
    local MJ = C_MountJournal
    if MJ and MJ.GetMountIDs and MJ.NeedsFanfare and MJ.ClearFanfare
        and (not MJ.GetNumMountsNeedingFanfare or (MJ.GetNumMountsNeedingFanfare() or 0) > 0) then
        for _, id in ipairs(MJ.GetMountIDs() or {}) do
            if MJ.NeedsFanfare(id) then MJ.ClearFanfare(id) end
        end
    end
    local PJ = C_PetJournal
    if PJ and PJ.PetNeedsFanfare and PJ.ClearFanfare
        and (not PJ.GetNumPetsNeedingFanfare or (PJ.GetNumPetsNeedingFanfare() or 0) > 0) then
        local ids = PJ.GetOwnedPetIDs and PJ.GetOwnedPetIDs()
        if ids then
            for _, id in ipairs(ids) do
                if PJ.PetNeedsFanfare(id) then PJ.ClearFanfare(id) end
            end
        elseif PJ.GetNumPets and PJ.GetPetInfoByIndex then
            for i = 1, (PJ.GetNumPets()) or 0 do
                local id = PJ.GetPetInfoByIndex(i)
                if id and PJ.PetNeedsFanfare(id) then PJ.ClearFanfare(id) end
            end
        end
    end
    local TB = C_ToyBoxInfo
    local toys = ToyBox and ToyBox.fanfareToys
    if TB and TB.NeedsFanfare and TB.ClearFanfare and type(toys) == "table" then
        for id in pairs(toys) do
            if TB.NeedsFanfare(id) then TB.ClearFanfare(id) end
        end
    end
end

function Unwrap:Update(active)
    local on = On(active, "unwrapCollections")
    Q.Events(self, on, function() C_Timer.After(0.5, ClearFanfares) end,
        "NEW_MOUNT_ADDED", "NEW_PET_ADDED", "NEW_TOY_ADDED", "PLAYER_ENTERING_WORLD")
    if on then C_Timer.After(1, ClearFanfares) end
end

-------------------------------------------------------------------------------
-- Merchants: sell junk + auto repair (personal gold or guild bank first)
-------------------------------------------------------------------------------
local Merchant = Q:Feature("merchant", {})

local function Coins(copper)
    if not copper or Q.Secret(copper) then return nil end
    local CI = C_CurrencyInfo
    if CI and CI.GetCoinTextureString then return CI.GetCoinTextureString(copper) end
    return GetCoinTextureString and GetCoinTextureString(copper) or tostring(copper)
end

local function RepairCost()
    local ok, cost, canRepair = pcall(GetRepairAllCost)
    if not ok or Q.Secret(canRepair) then return nil, false end
    return cost, canRepair and true or false
end

-- While the Bags module runs, its junk list decides what is sold (items marked
-- as junk are sold, grey items unmarked there are kept). Returns true when the
-- Bags module took over; false = fall back to Blizzard's "sell all greys".
-- B:SellJunk(true) is silent and waits for the merchant window itself.
local function BagsSellJunk()
    local B = GUI:GetModule("Bags")
    if not (B and B.HandlesJunk and type(B.SellJunk) == "function") then return false end
    local okH, handles = pcall(B.HandlesJunk, B)
    if not (okH and handles) then return false end
    return pcall(B.SellJunk, B, true) and true or false
end

local function OnMerchantShow()
    local db = DB()
    if db.sellJunk and not BagsSellJunk() and C_MerchantFrame and C_MerchantFrame.SellAllJunkItems then
        local n = C_MerchantFrame.GetNumJunkItems and C_MerchantFrame.GetNumJunkItems()
        if n == nil or Q.Secret(n) then
            C_MerchantFrame.SellAllJunkItems()
        elseif n > 0 then
            C_MerchantFrame.SellAllJunkItems()
            Q:Print(("Sold %d junk item%s."):format(n, n == 1 and "" or "s"))
        end
    end
    local mode = db.autoRepair
    if mode == "off" or not (CanMerchantRepair and CanMerchantRepair()) then return end
    local cost, canRepair = RepairCost()
    if not canRepair then return end
    local text = Coins(cost)
    if mode == "guild" and IsInGuild() and CanGuildBankRepair and CanGuildBankRepair() then
        RepairAllItems(true)
        Q:Print("Repaired with guild funds" .. (text and (" (" .. text .. ")") or "") .. ".")
        -- guild funds may not cover everything: top up with own gold
        C_Timer.After(0.8, function()
            if not (MerchantFrame and MerchantFrame:IsShown()) then return end
            local rest, still = RepairCost()
            if still then
                RepairAllItems(false)
                local t = Coins(rest)
                Q:Print("Guild funds were not enough - repaired the rest with your gold" .. (t and (" (" .. t .. ")") or "") .. ".")
            end
        end)
    else
        RepairAllItems(false)
        Q:Print("Repaired" .. (text and (" for " .. text) or "") .. ".")
    end
end

function Merchant:Update(active)
    local db = DB()
    local on = active and (db.sellJunk or db.autoRepair ~= "off")
    Q.Events(self, on, OnMerchantShow, "MERCHANT_SHOW")
end

-------------------------------------------------------------------------------
-- Auction house: preselect "Current Expansion Only". Blizzard keeps the
-- filter in its own per-character table; it is only changed through the
-- filter button's own accessors (v1 wrote AUCTION_HOUSE_DEFAULT_FILTERS,
-- a Blizzard table - that tainted the auction house).
-------------------------------------------------------------------------------
local AH = Q:Feature("ahCurrentExpansion", {})

local function ApplyAHFilter()
    local fb = AuctionHouseFrame and AuctionHouseFrame.SearchBar and AuctionHouseFrame.SearchBar.FilterButton
    local id = Enum and Enum.AuctionHouseFilter and Enum.AuctionHouseFilter.CurrentExpansionOnly
    if not (fb and id and fb.GetFilters and fb.ToggleFilter) then return end
    local filters = fb:GetFilters()
    if filters and not filters[id] then
        fb:ToggleFilter(id)
        local bar = AuctionHouseFrame.SearchBar
        if bar.UpdateClearFiltersButton then bar:UpdateClearFiltersButton() end
    end
end

function AH:Update(active)
    Q.Events(self, On(active, "ahCurrentExpansion"), function() C_Timer.After(0, ApplyAHFilter) end, "AUCTION_HOUSE_SHOW")
end

-------------------------------------------------------------------------------
-- Train All button at class / profession trainers
-------------------------------------------------------------------------------
local Train = Q:Feature("trainAll", {})
local trainBtn

local function FreeProfessionSlots()
    if not GetProfessions then return 2 end
    local a, b = GetProfessions()
    return 2 - (a and 1 or 0) - (b and 1 or 0)
end

-- affordable "available" services: list of { index, cost, profSlot }
local function Trainable()
    local list, total = {}, 0
    if not (GetNumTrainerServices and GetTrainerServiceInfo) then return list, 0 end
    local wallet = GetMoney and GetMoney() or 0
    local slots = FreeProfessionSlots()
    for i = GetNumTrainerServices(), 1, -1 do
        local _, kind = GetTrainerServiceInfo(i)
        if kind == "available" then
            local cost, profSlot = 0, false
            if GetTrainerServiceCost then cost, profSlot = GetTrainerServiceCost(i) end
            cost = cost or 0
            if cost <= wallet and not (profSlot and slots <= 0) then
                wallet = wallet - cost
                if profSlot then slots = slots - 1 end
                total = total + cost
                list[#list + 1] = i
            end
        end
    end
    return list, total
end

local function RefreshTrainButton()
    if not trainBtn then return end
    if not (Q:IsEnabled() and DB().trainAll) then trainBtn:Hide() return end
    local list = Trainable()
    trainBtn:SetEnabled(#list > 0)
    trainBtn:Show()
end

local function CreateTrainButton()
    if trainBtn or not (ClassTrainerFrame and ClassTrainerTrainButton) then return end
    trainBtn = CreateFrame("Button", nil, ClassTrainerFrame, "UIPanelButtonTemplate")
    trainBtn:SetSize(90, ClassTrainerTrainButton:GetHeight() or 22)
    trainBtn:SetPoint("RIGHT", ClassTrainerTrainButton, "LEFT", -4, 0)
    trainBtn:SetText("Train All")
    trainBtn:SetScript("OnClick", function()
        -- descending: buying shifts only the indices already handled
        for _, i in ipairs((Trainable())) do BuyTrainerService(i) end
    end)
    trainBtn:SetScript("OnEnter", function(self)
        local list, total = Trainable()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Train All", 1, 1, 1)
        GameTooltip:AddLine(("%d skill%s for %s"):format(#list, #list == 1 and "" or "s", Coins(total) or "?"), 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    trainBtn:SetScript("OnLeave", GameTooltip_Hide)
    Q.HookOnce("ClassTrainerFrame_Update", "qoltrain", RefreshTrainButton)
end

function Train:Update(active)
    if On(active, "trainAll") then
        Q.WhenLoaded("Blizzard_TrainerUI", function()
            CreateTrainButton()
            RefreshTrainButton()
        end)
    end
    RefreshTrainButton()
end

-------------------------------------------------------------------------------
-- Hide item transforms: cancels cosmetic transform buffs (profession outfits,
-- costumes, toys, consumables). CancelUnitBuff is not allowed in combat, so
-- transforms gained in combat are removed when combat ends. Aura reads are
-- wrapped: they can be restricted (secret) inside instances.
-------------------------------------------------------------------------------
local Transform = Q:Feature("transforms", {})

Q.TRANSFORM_CATEGORIES = {
    { key = "professions", label = "Profession outfits", ids = {
        388658, 394015, 391312, 394007, 394008, 394003, 394016, 394001, 394005, 394006, 394011, 391775, 394009 } },
    { key = "holiday", label = "Holiday costumes", ids = {
        44212, 61734, 61716, 61781, 24708, 24709, 24710, 24711, 24712, 24713, 24723, 24732, 24735, 24736, 24740,
        172003, 172008, 172010, 172015, 172020, 173958, 173959, 191208, 191210, 191211, 191682, 191683, 191686,
        191688, 191698, 191700, 191701, 191702, 191703, 218132 } },
    { key = "toys", label = "Toys", ids = {
        67531, 279509, 290224, 301892, 301893, 301894, 318452 } },
    { key = "items", label = "Consumables & items", ids = {
        8063, 8064, 8219, 9264, 16379, 16591, 16593, 16595, 44654, 61989, 61990, 61991,
        163267, 454405, 1223629, 1223630, 1223631 } },
}

local FISHING_OUTFIT, FISHING_CHANNEL = 394009, 131476
local cancelSet = {}
local transformPending = false

local function RebuildTransformSet()
    wipe(cancelSet)
    local cats = DB().transformCats
    for _, c in ipairs(Q.TRANSFORM_CATEGORIES) do
        if cats[c.key] ~= false then
            for _, id in ipairs(c.ids) do cancelSet[id] = true end
        end
    end
end

local function Channeling()
    if not UnitChannelInfo then return false end
    local ok, _, _, _, _, _, _, _, spellID = pcall(UnitChannelInfo, "player")
    if not ok or Q.Secret(spellID) then return false end
    return spellID == FISHING_CHANNEL
end

local function GetBuff(i)
    local UA = C_UnitAuras
    if UA and UA.GetBuffDataByIndex then return UA.GetBuffDataByIndex("player", i) end
    if UA and UA.GetAuraDataByIndex then return UA.GetAuraDataByIndex("player", i, "HELPFUL") end
    return nil
end

local function SweepTransforms()
    if not (Q:IsEnabled() and DB().transforms) then return end
    if InCombatLockdown() then transformPending = true return end
    transformPending = false
    local fishing = Channeling()
    for i = 40, 1, -1 do
        local ok, aura = pcall(GetBuff, i)
        if ok and aura then
            local id = aura.spellId
            if id and not Q.Secret(id) and cancelSet[id] and not (id == FISHING_OUTFIT and fishing) then
                CancelUnitBuff("player", i)
            end
        end
    end
end

-- coalesce bursts of UNIT_AURA into one sweep
local sweepQueued = false
local function QueueSweep()
    if sweepQueued then return end
    sweepQueued = true
    C_Timer.After(0.1, function() sweepQueued = false; SweepTransforms() end)
end

local function OnAura(_, _, _, info)
    -- in combat the aura payload is secret and buffs cannot be cancelled
    -- anyway: remember it, the sweep runs at PLAYER_REGEN_ENABLED
    if InCombatLockdown() then transformPending = true return end
    if Q.Secret(info) or type(info) ~= "table" then
        QueueSweep()
        return
    end
    local full = info.isFullUpdate
    if Q.Secret(full) or full then
        QueueSweep()
        return
    end
    local added = info.addedAuras
    if Q.Secret(added) then QueueSweep() return end
    if type(added) ~= "table" then return end
    for _, aura in ipairs(added) do
        local id = not Q.Secret(aura) and aura.spellId
        if id and not Q.Secret(id) and cancelSet[id] then
            QueueSweep()
            return
        end
    end
end

function Transform:Update(active)
    local on = On(active, "transforms")
    if on then
        RebuildTransformSet()
        GUI:RegisterUnitEvent("UNIT_AURA", self, OnAura, "player")
        GUI:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", self, function() C_Timer.After(0.2, SweepTransforms) end, "player")
        GUI:RegisterEvent("PLAYER_REGEN_ENABLED", self, function() if transformPending then SweepTransforms() end end)
        SweepTransforms()
    else
        GUI:UnregisterUnitEvent("UNIT_AURA", self)
        GUI:UnregisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", self)
        GUI:UnregisterEvent("PLAYER_REGEN_ENABLED", self)
    end
end

-------------------------------------------------------------------------------
-- Bonus roll confirmation. An own overlay sits above Blizzard's Roll (and
-- optionally Pass) button and opens a small prompt showing the loot
-- specialization. Its Confirm button is a secure "click" action button that
-- presses Blizzard's button in secure code, so the roll itself never runs
-- through addon code (a Click() from Lua would taint the spell prompt).
-- In combat the overlays step aside and Blizzard's buttons work directly.
-------------------------------------------------------------------------------
local Bonus = Q:Feature("bonusRollConfirm", {})
local overlays, prompt = {}, nil

local function RollButtons()
    local p = BonusRollFrame and BonusRollFrame.PromptFrame
    return p and p.RollButton, p and p.PassButton
end

local function LootSpecName()
    local id = GetLootSpecialization and GetLootSpecialization() or 0
    local current = false
    if id == 0 then
        current = true
        local SI = C_SpecializationInfo
        local getSpec = (SI and SI.GetSpecialization) or GetSpecialization
        local getInfo = (SI and SI.GetSpecializationInfo) or GetSpecializationInfo
        local idx = getSpec and getSpec()
        id = (idx and getInfo) and getInfo(idx) or nil
    end
    local name = id and GetSpecializationInfoByID and select(2, GetSpecializationInfoByID(id))
    return (name or UNKNOWN or "Unknown") .. (current and " (current spec)" or "")
end

local function HidePrompt()
    if prompt and prompt:IsShown() and not InCombatLockdown() then prompt:Hide() end
end

local function BuildPrompt()
    if prompt then return prompt end
    local W, T = GUI.Widgets, GUI.Theme
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(320, 130)
    f:SetPoint("CENTER", 0, 120)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:EnableMouse(true)
    GUI:Style(f, "window")
    f.title = W:AccentText(f, 14)
    f.title:SetPoint("TOP", 0, -14)
    f.text = W:Text(f, 12)
    f.text:SetPoint("TOP", f.title, "BOTTOM", 0, -10)
    f.text:SetWidth(290)
    f.text:SetJustifyH("CENTER")
    f.text:SetWordWrap(true)

    local ok = CreateFrame("Button", nil, f, "SecureActionButtonTemplate")
    ok:SetSize(130, 26)
    ok:SetPoint("BOTTOMLEFT", 20, 14)
    ok:RegisterForClicks("AnyUp", "AnyDown")
    ok:SetAttribute("type", "click")
    GUI:CreateBackdrop(ok)
    T:Bind(ok, function(b, th)
        local r, g, bl = th:Accent()
        GUI:SetBackdropColor(b, r * 0.3, g * 0.3, bl * 0.3, 1)
        GUI:SetBorderColor(b, th:Color("border"))
    end, "style")
    ok.label = W:Text(ok, 12)
    ok.label:SetPoint("CENTER")
    ok:HookScript("OnClick", function() C_Timer.After(0, HidePrompt) end)
    f.ok = ok

    local cancel = W:Button(f, CANCEL or "Cancel", 130, 26, function() HidePrompt() end)
    cancel:SetPoint("BOTTOMRIGHT", -20, 14)
    f:Hide()
    prompt = f
    return f
end

local function ShowPrompt(isRoll)
    if InCombatLockdown() then return end
    local roll, pass = RollButtons()
    local target = isRoll and roll or pass
    if not target then return end
    local f = BuildPrompt()
    f.ok:SetAttribute("clickbutton", target)
    f.title:SetText(isRoll and "Use a bonus roll?" or "Pass on this bonus roll?")
    f.text:SetText(isRoll and ("Loot specialization: |cffffd100" .. LootSpecName() .. "|r") or "The roll is lost for this encounter.")
    f.ok.label:SetText(isRoll and (ROLL or "Roll") or (PASS or "Pass"))
    f:Show()
end

local function SyncOverlays()
    local roll, pass = RollButtons()
    local db = DB()
    local show = Q:IsEnabled() and db.bonusRollConfirm and not InCombatLockdown()
        and BonusRollFrame and BonusRollFrame:IsShown() and roll and roll:IsShown()
    for i, btn in ipairs({ roll, pass }) do
        local o = overlays[i]
        if btn and not o and show then
            o = CreateFrame("Button", nil, UIParent)
            o:SetFrameStrata("FULLSCREEN")
            o:RegisterForClicks("LeftButtonUp")
            o:SetScript("OnClick", function() ShowPrompt(i == 1) end)
            o:SetScript("OnUpdate", function(self)
                if not (BonusRollFrame and BonusRollFrame:IsShown()) then self:Hide() HidePrompt() end
            end)
            overlays[i] = o
        end
        if o then
            local want = show and (i == 1 or db.bonusRollConfirmPass) and btn and btn:IsShown()
            if want then
                o:ClearAllPoints()
                o:SetAllPoints(btn)
                o:Show()
            else
                o:Hide()
            end
        end
    end
    if not show then HidePrompt() end
end

function Bonus:Update(active)
    local on = On(active, "bonusRollConfirm")
    Q.Events(self, on, function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            -- still allowed right before the lockdown starts
            if prompt and prompt:IsShown() then prompt:Hide() end
            for _, o in pairs(overlays) do o:Hide() end
            return
        end
        C_Timer.After(0, SyncOverlays)
    end, "BONUS_ROLL_STARTED", "BONUS_ROLL_RESULT", "BONUS_ROLL_FAILED", "BONUS_ROLL_DEACTIVATE",
        "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED")
    if on then
        Q.HookOnce("BonusRollFrame_StartBonusRoll", "qolbonus", function() C_Timer.After(0, SyncOverlays) end)
        Q.HookOnce("BonusRollFrame_CloseBonusRoll", "qolbonus", function() C_Timer.After(0, SyncOverlays) end)
    end
    SyncOverlays()
end

-- options helper
function Q:TransformCategories()
    return Q.TRANSFORM_CATEGORIES
end
