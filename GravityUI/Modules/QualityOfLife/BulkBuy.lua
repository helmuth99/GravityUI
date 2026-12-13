-------------------------------------------------------------------------------
-- GravityUI - Quality of Life: merchant bulk buy
-- Shift-click (your "split stack" modifier) on a merchant item opens a small
-- quantity window instead of Blizzard's stack split: amount field, "Max"
-- (as much as gold, bag space and the merchant's stock allow), price
-- preview. "Buy" purchases the amount in steps of the merchant's per-purchase
-- limit (several BuyMerchantItem calls, one every 0.3 s), so it goes past the
-- stack size. The run stops when the merchant closes, the list changes, gold
-- or bag space runs out or the server reports an error.
--
-- How the Shift-click is caught without touching Blizzard code: while the
-- modifier is held at an open merchant, a transparent button of our own lies
-- over every item that can be bought with gold (child of the item button,
-- created on first use). It takes the click, so Blizzard's
-- MerchantItemButton_OnModifiedClick / StackSplitFrame never run for it.
-- Releasing Shift hides the overlays again; items with an extended cost
-- (currencies, tokens), Ctrl+Shift and chat links (open chat input) stay
-- with Blizzard. No Blizzard function is replaced, no field is written onto
-- Blizzard frames (hooksecurefunc only, to follow page / tab changes).
--
-- Switched off: no frames, no events (hooks installed once stay inert).
-------------------------------------------------------------------------------
local _, GUI = ...
local Q = GUI:GetModule("QualityOfLife")
if not Q then return end

local W = GUI.Widgets
local T = GUI.Theme
local type, tonumber, pcall, floor, ceil, max, min = type, tonumber, pcall, math.floor, math.ceil, math.max, math.min
local issecretvalue = issecretvalue or function() return false end

local MAX_QTY    = 99999
local STEP_DELAY = 0.3

local BB = Q:Feature("bulkBuy", {})

local active = false        -- feature on (module + setting)
local merchantOpen = false
local overlays = {}         -- [slot] = our overlay button
local trackOwner = {}       -- events while a merchant is open
local jobOwner = {}         -- events while a purchase runs
local job                   -- running purchase

-------------------------------------------------------------------------------
-- Merchant data
-------------------------------------------------------------------------------
local function Plain(v)
    if v == nil or issecretvalue(v) then return nil end
    return v
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if not ok then return nil end
    return Plain(a), Plain(b), Plain(c)
end

local function MerchantInfo(index)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = Call(C_MerchantFrame.GetItemInfo, index)
        if type(info) == "table" then return info end
        return nil
    end
    local getInfo = rawget(_G, "GetMerchantItemInfo")
    if not getInfo then return nil end
    local ok, name, texture, price, stackCount, numAvailable, isPurchasable, _, hasExtendedCost = pcall(getInfo, index)
    if not ok or not name then return nil end
    return { name = name, texture = texture, price = price, stackCount = stackCount, numAvailable = numAvailable,
             isPurchasable = isPurchasable, hasExtendedCost = hasExtendedCost }
end

local function ItemIDOf(index, link)
    local id = Call(rawget(_G, "GetMerchantItemID"), index)
    if type(id) == "number" then return id end
    if C_Item and C_Item.GetItemInfoInstant and link then
        id = Call(C_Item.GetItemInfoInstant, link)
        if type(id) == "number" then return id end
    end
    return nil
end

-- data of a gold-only, stackable merchant item (nil = leave it to Blizzard)
local function Eligible(index)
    if type(index) ~= "number" or index < 1 then return nil end
    local info = MerchantInfo(index)
    if not info or info.currencyID then return nil end
    local price = Plain(info.price)
    if type(price) ~= "number" or price <= 0 or Plain(info.hasExtendedCost) then return nil end
    if Plain(info.isPurchasable) == false then return nil end
    local avail = tonumber(Plain(info.numAvailable)) or -1
    if avail == 0 then return nil end
    local link = Call(rawget(_G, "GetMerchantItemLink"), index)
    if type(link) ~= "string" then return nil end
    local itemID = ItemIDOf(index, link)
    if not itemID then return nil end
    local perCall = tonumber(Call(rawget(_G, "GetMerchantItemMaxStack"), index)) or 1
    local stackSize = (C_Item and C_Item.GetItemMaxStackSizeByID and tonumber(Call(C_Item.GetItemMaxStackSizeByID, itemID))) or 1
    if perCall <= 1 and stackSize <= 1 then return nil end
    local bundle = max(1, tonumber(Plain(info.stackCount)) or 1)
    return {
        index = index, link = link, itemID = itemID, texture = Plain(info.texture),
        price = price, bundle = bundle, avail = avail,
        perCall = max(bundle, perCall), stackSize = max(1, stackSize),
    }
end

local function IsReagent(itemID)
    if not (C_Item and C_Item.GetItemInfo) then return false end
    local ok, r = pcall(function() return select(17, C_Item.GetItemInfo(itemID)) end)
    return ok and Plain(r) == true
end

-- how many of the item still fit into the bags (free slots + partial stacks)
local function BagRoom(item)
    local C = C_Container
    if not (C and C.GetContainerNumSlots and C.GetContainerNumFreeSlots and C.GetContainerItemInfo) then return MAX_QTY end
    local family = (C_Item and C_Item.GetItemFamily and tonumber(Call(C_Item.GetItemFamily, item.itemID))) or 0
    local stack, room = item.stackSize, 0
    local function Scan(bag, anyFamily)
        local free, bagFamily = Call(C.GetContainerNumFreeSlots, bag)
        free, bagFamily = tonumber(free) or 0, tonumber(bagFamily) or 0
        if free > 0 and (anyFamily or bagFamily == 0 or (bit and bit.band(bagFamily, family) ~= 0)) then
            room = room + free * stack
        end
        for slot = 1, tonumber(Call(C.GetContainerNumSlots, bag)) or 0 do
            local info = Call(C.GetContainerItemInfo, bag, slot)
            if type(info) == "table" and info.itemID == item.itemID then
                local count = tonumber(info.stackCount) or stack
                if count < stack then room = room + stack - count end
            end
        end
    end
    for bag = 0, rawget(_G, "NUM_BAG_SLOTS") or 4 do Scan(bag, false) end
    local reagentBag = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if reagentBag and IsReagent(item.itemID) then Scan(reagentBag, true) end
    return room
end

-- limits in items (multiples of the merchant bundle)
local function Limits(item)
    local money = GetMoney and GetMoney() or 0
    local byGold = floor(money / item.price) * item.bundle
    local byStock = item.avail > 0 and item.avail * item.bundle or MAX_QTY
    local byRoom = BagRoom(item)
    local m = min(byGold, byStock, byRoom, MAX_QTY)
    return floor(m / item.bundle) * item.bundle, byGold, byStock, byRoom
end

local function Money(copper)
    if GetMoneyString then return GetMoneyString(copper, true) end
    if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then return C_CurrencyInfo.GetCoinTextureString(copper) end
    return tostring(copper)
end

-------------------------------------------------------------------------------
-- Quantity window (GravityUI widgets; built on first use)
-------------------------------------------------------------------------------
function BB:Quantity()
    local w = self.win
    if not (w and self.item) then return 0 end
    local n = tonumber(w.box.editBox:GetText()) or 0
    n = min(MAX_QTY, max(0, floor(n)))
    -- whole merchant bundles (items sold as 5 per purchase ...)
    return ceil(n / self.item.bundle) * self.item.bundle
end

function BB:Build()
    if self.win then return self.win end
    local f = W:Window("GravityUI_BulkBuy", 300, 214, "Buy in Bulk")
    f:SetFrameStrata("DIALOG")

    local iconFrame = CreateFrame("Frame", nil, f)
    iconFrame:SetSize(32, 32)
    iconFrame:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -58)
    GUI:CreateBackdrop(iconFrame)
    GUI:SetBackdropColor(iconFrame, 0, 0, 0, 1)
    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.icon = icon

    local name = W:Text(f, 13)
    name:SetPoint("LEFT", iconFrame, "RIGHT", 10, 0)
    name:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    f.name = name

    local box = W:EditBox(f, nil, 150)
    box:SetPoint("TOPLEFT", iconFrame, "BOTTOMLEFT", 0, -14)
    local eb = box.editBox
    eb:SetNumeric(true)
    eb:SetMaxLetters(5)
    eb:SetScript("OnTextChanged", function() BB:UpdatePreview() end)
    eb:SetScript("OnEnterPressed", function(e) e:ClearFocus() BB:Buy() end)
    eb:SetScript("OnEscapePressed", function(e) e:ClearFocus() f:Hide() end)
    f.box = box

    local maxBtn = W:Button(f, "Max", 70, nil, function() BB:SetMax() end)
    maxBtn:SetPoint("LEFT", box, "RIGHT", 8, 0)
    W:SetTooltip(maxBtn, "Max", "As many as your gold, your bag space and the merchant's stock allow.")

    local price = W:Text(f, 12)
    price:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -12)
    price:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    price:SetJustifyH("LEFT")
    f.price = price

    local info = W:Text(f, 11, "textDim")
    info:SetPoint("TOPLEFT", price, "BOTTOMLEFT", 0, -5)
    info:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    info:SetJustifyH("LEFT")
    f.info = info

    local buy = W:Button(f, "Buy", 120, nil, function() BB:Buy() end, "primary")
    buy:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 14)
    f.buy = buy
    local cancel = W:Button(f, "Cancel", 100, nil, function()
        if job then BB:Finish("Cancelled") else f:Hide() end
    end)
    cancel:SetPoint("RIGHT", buy, "LEFT", -8, 0)
    f.cancel = cancel

    f:SetScript("OnHide", function()
        if job then BB:Finish("Cancelled") end
        BB.item = nil
    end)
    self.win = f
    return f
end

function BB:UpdatePreview()
    local f, item = self.win, self.item
    if not (f and item) or job then return end
    local qty = self:Quantity()
    local total = (qty / item.bundle) * item.price
    local money = GetMoney and GetMoney() or 0
    local maxQty, _, _, room = Limits(item)
    local priceText = Money(total)
    if total > money then priceText = "|cffff5555" .. priceText .. "|r" end
    f.price:SetText("Total: " .. priceText)

    local calls = qty > 0 and ceil(qty / item.perCall) or 0
    local line = ("%d per purchase - %d purchase%s - max %d"):format(item.perCall, calls, calls == 1 and "" or "s", maxQty)
    if qty > room then line = line .. "\n|cffffaa33Not enough bag space (room for " .. room .. ").|r" end
    if item.bundle > 1 then line = line .. ("\nSold in bundles of %d."):format(item.bundle) end
    f.info:SetText(line)
    W:SetEnabled(f.buy, qty > 0 and total <= money)
end

function BB:SetMax()
    if not (self.win and self.item) or job then return end
    local m = Limits(self.item)
    self.win.box.editBox:SetText(tostring(max(0, m)))
    self:UpdatePreview()
end

function BB:Open(index)
    local item = Eligible(index)
    if not item then return end
    if job then return end
    local f = self:Build()
    self.item = item
    f.icon:SetTexture(item.texture or 134400)
    f.name:SetText(item.link)
    f:ClearAllPoints()
    if MerchantFrame and MerchantFrame:IsShown() then
        f:SetPoint("TOPLEFT", MerchantFrame, "TOPRIGHT", 10, 0)
    else
        f:SetPoint("CENTER")
    end
    f.cancel.text:SetText("Cancel")
    f:Show()
    -- start with one stack (or one purchase)
    f.box.editBox:SetText(tostring(min(max(item.stackSize, item.bundle), item.perCall * 10)))
    f.box.editBox:SetFocus()
    f.box.editBox:HighlightText()
    self:UpdatePreview()
end

-------------------------------------------------------------------------------
-- Purchase run
-------------------------------------------------------------------------------
local ERRORS_STOP
local function StopErrors()
    if not ERRORS_STOP then
        ERRORS_STOP = {}
        for _, k in ipairs({ "ERR_INV_FULL", "ERR_BAG_FULL", "ERR_NOT_ENOUGH_MONEY", "ERR_ITEM_MAX_COUNT",
                             "ERR_VENDOR_SOLD_OUT", "ERR_ITEM_NOT_FOUND", "ERR_VENDOR_TOO_FAR" }) do
            local s = rawget(_G, k)
            if type(s) == "string" then ERRORS_STOP[s] = true end
        end
    end
    return ERRORS_STOP
end

local function OnJobError(_, _, _, msg)
    msg = Plain(msg)
    if job and type(msg) == "string" and StopErrors()[msg] then BB:Finish(msg) end
end

function BB:Buy()
    if job or not (self.win and self.item) then return end
    local item = self.item
    if not merchantOpen then return end
    if Call(rawget(_G, "GetMerchantItemLink"), item.index) ~= item.link then
        GUI:Print("The merchant's list changed - please try again.")
        self.win:Hide()
        return
    end
    local qty = self:Quantity()
    if qty <= 0 then return end
    job = { item = item, left = qty, bought = 0, total = qty }
    GUI:RegisterEvent("UI_ERROR_MESSAGE", jobOwner, OnJobError)
    W:SetEnabled(self.win.buy, false)
    self.win.cancel.text:SetText("Stop")
    self:Step()
    if job then job.ticker = C_Timer.NewTicker(STEP_DELAY, function() BB:Step() end) end
end

function BB:Step()
    local j = job
    if not j then return end
    local item = j.item
    if j.left <= 0 then return self:Finish() end
    if not merchantOpen then return self:Finish("Merchant closed") end
    if Call(rawget(_G, "GetMerchantItemLink"), item.index) ~= item.link then
        return self:Finish("The merchant's list changed")
    end
    local info = MerchantInfo(item.index)
    local avail = info and tonumber(Plain(info.numAvailable)) or -1
    if avail == 0 then return self:Finish("Sold out") end

    local n = min(j.left, item.perCall)
    if avail > 0 then n = min(n, avail * item.bundle) end
    local money = GetMoney and GetMoney() or 0
    n = min(n, floor(money / item.price) * item.bundle)
    if n <= 0 then return self:Finish("Not enough gold") end
    -- bag space (may trail the previous purchase by a moment; the server
    -- refuses a purchase that does not fit, the error then stops the run)
    local room = BagRoom(item)
    if room <= 0 then return self:Finish("Bags are full") end
    n = min(n, room)
    n = floor(n / item.bundle) * item.bundle
    if n <= 0 then return self:Finish("Bags are full") end

    BuyMerchantItem(item.index, n)
    j.left = j.left - n
    j.bought = j.bought + n
    if self.win then
        self.win.info:SetText(("Buying... %d / %d"):format(j.bought, j.total))
    end
    if j.left <= 0 then self:Finish() end
end

function BB:Finish(reason)
    local j = job
    if not j then return end
    job = nil
    if j.ticker then j.ticker:Cancel() end
    GUI:UnregisterEvent("UI_ERROR_MESSAGE", jobOwner)
    if reason then
        GUI:Print(("Bulk buy stopped after %dx %s: %s."):format(j.bought, j.item.link, reason))
    else
        GUI:Print(("Bought %dx %s."):format(j.bought, j.item.link))
    end
    if self.win and self.win:IsShown() then self.win:Hide() end
end

-------------------------------------------------------------------------------
-- Overlays over the merchant item buttons (only while Shift is held)
-------------------------------------------------------------------------------
local function ChatOpen()
    local get = rawget(_G, "ChatEdit_GetActiveWindow")
    return get and get() and true or false
end

local function WantOverlays()
    if not (active and merchantOpen and MerchantFrame and MerchantFrame:IsShown()) then return false end
    if MerchantFrame.selectedTab ~= 1 then return false end
    if not (IsModifiedClick and IsModifiedClick("SPLITSTACK")) then return false end
    if IsModifiedClick("DRESSUP") or ChatOpen() then return false end
    return true
end

local function OverlayClick(o)
    local index = o.slotButton:GetID()
    if ChatOpen() then
        -- chat input opened while Shift was held: link the item like Blizzard
        local link = Call(rawget(_G, "GetMerchantItemLink"), index)
        if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
        return
    end
    BB:Open(index)
end

local function OverlayEnter(o)
    GameTooltip:SetOwner(o, "ANCHOR_RIGHT")
    GameTooltip:SetMerchantItem(o.slotButton:GetID())
    local r, g, b = T:Accent()
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: buy in bulk", r, g, b)
    GameTooltip:Show()
end

local function OverlayLeave()
    GameTooltip:Hide()
end

local function Overlay(slot)
    local o = overlays[slot]
    if o then return o end
    local btn = rawget(_G, "MerchantItem" .. slot .. "ItemButton")
    if not btn then return nil end
    o = CreateFrame("Button", nil, btn)
    o:SetAllPoints(btn)
    o:SetFrameLevel(btn:GetFrameLevel() + 10)
    o:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local hl = o:CreateTexture(nil, "OVERLAY")
    hl:SetAllPoints()
    hl:SetTexture(GUI.Media.tex.white)
    o.hl = hl
    o.slotButton = btn
    o:SetScript("OnClick", OverlayClick)
    o:SetScript("OnEnter", OverlayEnter)
    o:SetScript("OnLeave", OverlayLeave)
    o:Hide()
    overlays[slot] = o
    return o
end

local function UpdateOverlays()
    local want = WantOverlays()
    local r, g, b = T:Accent()
    for slot = 1, rawget(_G, "MERCHANT_ITEMS_PER_PAGE") or 10 do
        local o = (want and Overlay(slot)) or overlays[slot]
        if o then
            local show = want and o.slotButton:IsVisible() and Eligible(o.slotButton:GetID()) ~= nil
            if show then o.hl:SetVertexColor(r, g, b, 0.18) end
            o:SetShown(show and true or false)
        end
    end
end
BB.UpdateOverlays = UpdateOverlays

-------------------------------------------------------------------------------
-- Events / feature switch
-------------------------------------------------------------------------------
local function OnTrackEvent(_, event)
    if event == "MODIFIER_STATE_CHANGED" or event == "MERCHANT_UPDATE" then UpdateOverlays() end
    if event ~= "MODIFIER_STATE_CHANGED" then BB:UpdatePreview() end
end

local hooked = false
local function Track(on)
    Q.Events(trackOwner, on, OnTrackEvent, "MODIFIER_STATE_CHANGED", "MERCHANT_UPDATE", "BAG_UPDATE_DELAYED", "PLAYER_MONEY")
    if on and not hooked then
        -- page / tab changes (Blizzard rebuilds the item list)
        hooked = Q.HookOnce("MerchantFrame_Update", "bulkbuy", function()
            if active and merchantOpen then UpdateOverlays() end
        end)
    end
    UpdateOverlays()
end

local function OnMerchant(_, event)
    if event == "MERCHANT_SHOW" then
        merchantOpen = true
        Track(true)
    else
        merchantOpen = false
        if job then BB:Finish("Merchant closed") end
        if BB.win then BB.win:Hide() end
        Track(false)
    end
end

function BB:Update(on)
    on = on and Q.DB().bulkBuy and true or false
    active = on
    Q.Events(self, on, OnMerchant, "MERCHANT_SHOW", "MERCHANT_CLOSED")
    if on then
        if MerchantFrame and MerchantFrame:IsShown() then
            merchantOpen = true
            Track(true)
        end
    else
        merchantOpen = false
        if job then self:Finish("Turned off") end
        if self.win then self.win:Hide() end
        Track(false)
    end
end
