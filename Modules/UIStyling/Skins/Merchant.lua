-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Merchant skin
-- MerchantFrame: item cards (merchant + buyback page), item buttons with
-- quality border, page arrows, tabs, filter dropdown, repair / sell junk
-- buttons, money and currency insets.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Usable = US.Usable

local pcall, type, pairs, ipairs = pcall, type, pairs, ipairs
local max = math.max
local issecretvalue = issecretvalue or function() return false end

local function G(name) return rawget(_G, name) end

local CARD_INSET = { -3, -3, 0, 4 }      -- merchant item: icon + name area
local BUYBACK_INSET = { -3, -3, 0, 0 }

local MerchantSkin

local cards = U.WeakTable()              -- merchant item frame -> true
local tint = U.WeakTable()               -- merchant item frame -> true while Blizzard marks it red
local savedPoints = U.WeakTable()        -- moved region -> { points = {...}, w, h } (Blizzard's layout)

local TEXT_X = 42                        -- text column right of the 37 px icon
local UpdateCostBar                      -- forward (cost bar, below)
local BUYBACK_TEXT_X = 38

local function IsFontString(r)
    local ok, kind = pcall(r.GetObjectType, r)
    return ok and kind == "FontString"
end

local function TextRegions(skin, frame)
    if not Usable(frame) then return end
    local regions = { frame:GetRegions() }
    for _, r in ipairs(regions) do
        if IsFontString(r) then skin:Text(r) end
    end
end

local function NumItems()
    local a, b = rawget(_G, "MERCHANT_ITEMS_PER_PAGE"), rawget(_G, "BUYBACK_ITEMS_PER_PAGE")
    a = (type(a) == "number" and not issecretvalue(a)) and a or 10
    b = (type(b) == "number" and not issecretvalue(b)) and b or 12
    return max(a, b)
end

-------------------------------------------------------------------------------
-- Page arrows (Kit:PageButton + theme font on the "Prev" / "Next" labels)
-------------------------------------------------------------------------------
local function PageButton(skin, btn, prev)
    if not Usable(btn) then return end
    skin:PageButton(btn, prev, { inset = { 7, 7, 7, 7 } })
    TextRegions(skin, btn)
end

-------------------------------------------------------------------------------
-- Item cards
-------------------------------------------------------------------------------
-- card border: red while Blizzard tints the slot red (not usable / not affordable)
local function PaintCard(item)
    local skin = MerchantSkin
    if not skin:GetBox(item) then return end
    if tint[item] and skin:DB().markUnusable then
        skin:BoxBorder(item, 0.85, 0.15, 0.15, 1)
    else
        local r, g, b, a = T:Color("border")
        skin:BoxBorder(item, r, g, b, (a or 1) * 0.8)
    end
end

-- SetItemButtonSlotVertexColor(merchantItem, r, g, b) after every page update
local function OnSlotColor(item, r, g, b)
    if not cards[item] then return end
    local red = type(r) == "number" and type(g) == "number" and not (issecretvalue(r) or issecretvalue(g))
        and r > 0.4 and g < 0.1 and true or false
    tint[item] = red or nil
    PaintCard(item)
end

local function Card(skin, item, inset)
    if not Usable(item) then return end
    skin:FadeRegions(item)                                -- slot + name frame art
    skin:Box(item, { kind = "panel", inset = inset })
    cards[item] = true
    local name = item:GetName()
    local btn = item.ItemButton or (name and G(name .. "ItemButton"))
    if Usable(btn) then skin:ItemButton(btn) end
    local label = item.Name or (name and G(name .. "Name"))
    if label then skin:Text(label) end
    PaintCard(item)
end

-------------------------------------------------------------------------------
-- Cost layout: name (up to two lines) on top of the text column, gold and
-- alternate currencies at its bottom, inside the card. Blizzard re-anchors the
-- alternate currency frame on every page update, so this runs after
-- MerchantFrame_UpdateMerchantInfo / _UpdateBuybackInfo. Blizzard's anchors are
-- remembered and put back when the skin goes off.
-------------------------------------------------------------------------------
local function Save(r)
    if savedPoints[r] then return end
    local pts = {}
    for i = 1, r:GetNumPoints() do
        local p, rel, rp, x, y = r:GetPoint(i)
        pts[#pts + 1] = { p, rel, rp, x, y }
    end
    local w, h = r:GetSize()
    savedPoints[r] = { points = pts, w = w, h = h }
end

local function Put(r, point, rel, relPoint, x, y)
    Save(r)
    r:ClearAllPoints()
    r:SetPoint(point, rel, relPoint, x, y)
end

local function RestorePoints()
    for r, s in pairs(savedPoints) do
        if Usable(r) then
            r:ClearAllPoints()
            for _, p in ipairs(s.points) do
                if p[2] == nil or Usable(p[2]) then r:SetPoint(p[1], p[2], p[3], p[4], p[5]) end
            end
            if type(s.w) == "number" and type(s.h) == "number" then r:SetSize(s.w, s.h) end
        end
        savedPoints[r] = nil
    end
end

-- theme font on the cost texts (colors stay: gray / red = not affordable)
local function CostFonts(skin, money, alt)
    if Usable(money) then
        local name = money:GetName()
        for _, k in ipairs({ "GoldButton", "SilverButton", "CopperButton" }) do
            local b = (name and G(name .. k)) or money[k]
            local fs = Usable(b) and b.GetFontString and b:GetFontString()
            if fs then skin:Text(fs) end
        end
    end
    if Usable(alt) then
        local name = alt:GetName()
        for j = 1, 3 do
            local b = name and G(name .. "Item" .. j)
            if Usable(b) then
                local fs = b.GetFontString and b:GetFontString()
                if fs then skin:Text(fs) else TextRegions(skin, b) end
            end
        end
    end
end

local function Layout(skin, item, buyback)
    if not Usable(item) then return end
    local name = item:GetName()
    if not name then return end
    local x = buyback and BUYBACK_TEXT_X or TEXT_X
    local label = item.Name or G(name .. "Name")
    if Usable(label) then
        Put(label, "TOPLEFT", item, "TOPLEFT", x, -1)
        label:SetPoint("TOPRIGHT", item, "TOPRIGHT", -3, -1)
        label:SetHeight(buyback and 20 or 22)                  -- two lines of the small font
    end
    local money, alt = G(name .. "MoneyFrame"), G(name .. "AltCurrencyFrame")
    local bottom = buyback and 2 or 6
    if Usable(money) then Put(money, "BOTTOMLEFT", item, "BOTTOMLEFT", x, bottom) end
    -- with gold shown Blizzard chains the currencies right of it; alone they take the gold's place
    if Usable(alt) and not (Usable(money) and money:IsShown()) then
        Put(alt, "BOTTOMLEFT", item, "BOTTOMLEFT", x, bottom)
    end
    CostFonts(skin, money, alt)
end

local function OnMerchantUpdate()
    local skin = MerchantSkin
    for i = 1, NumItems() do skin:Safe(Layout, skin, G("MerchantItem" .. i), false) end
    skin:Safe(Layout, skin, G("MerchantBuyBackItem"), true)
    skin:Safe(UpdateCostBar)
end

-------------------------------------------------------------------------------
-- Currencies in the bottom bar
--   * Blizzard's tokens (MerchantToken1..n, only for vendors whose costs are
--     real currencies): theme font + cropped icon, Blizzard's layout / tooltip
--   * vendors that charge items (ensembles, tokens as items, ...): Blizzard
--     shows no stock at all. With "Show owned amounts" the bar left of the gold
--     lists the cost items / currencies of this vendor with the amount owned
--     (own buttons, tooltip via the cost link).
-------------------------------------------------------------------------------
local MAX_COSTS = 4
local costBar                             -- own frame (created on demand)
local costOwner = {}

local function TokenCount()
    local n = rawget(_G, "MAX_MERCHANT_CURRENCIES")
    return (type(n) == "number" and not issecretvalue(n)) and n or 6
end

local function OnCurrencies()
    local skin = MerchantSkin
    for i = 1, TokenCount() do
        local tok = G("MerchantToken" .. i)
        if not Usable(tok) then break end
        if tok.Count then skin:Text(tok.Count) end
        if Usable(tok.Icon) then skin:Icon(tok.Icon, { parent = tok }) end
    end
end

local function Readable(v) return v ~= nil and not issecretvalue(v) end

local function Amount(link)
    if type(link) ~= "string" then return nil end
    if link:find("currency:", 1, true) then
        local CI = rawget(_G, "C_CurrencyInfo")
        local ok, info = pcall(CI and CI.GetCurrencyInfoFromLink, link)
        local q = ok and type(info) == "table" and info.quantity
        return (type(q) == "number" and Readable(q)) and q or nil
    end
    local CItem = rawget(_G, "C_Item")
    local ok, n = pcall(CItem and CItem.GetItemCount, link, false, false, true)
    return (ok and type(n) == "number" and Readable(n)) and n or nil
end

local function Format(n)
    local f = rawget(_G, "BreakUpLargeNumbers")
    if f then
        local ok, s = pcall(f, n)
        if ok and type(s) == "string" then return s end
    end
    return tostring(n)
end

-- unique cost items / currencies of the whole vendor (stable while paging)
local function CostLinks()
    local list, seen = {}, {}
    local num = rawget(_G, "GetMerchantNumItems")
    local info, item = rawget(_G, "GetMerchantItemCostInfo"), rawget(_G, "GetMerchantItemCostItem")
    if not (num and info and item) then return list end
    local ok, n = pcall(num)
    if not ok or type(n) ~= "number" or issecretvalue(n) then return list end
    for idx = 1, n do
        local ok2, c = pcall(info, idx)
        if ok2 and type(c) == "number" and Readable(c) then
            for j = 1, c do
                local ok3, tex, _, link = pcall(item, idx, j)
                if ok3 and type(link) == "string" and Readable(link) and not seen[link] then
                    seen[link] = true
                    list[#list + 1] = { tex = tex, link = link }
                    if #list >= MAX_COSTS then return list end
                end
            end
        end
    end
    return list
end

local function CostEnter(btn)
    if not btn.link then return end
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    pcall(GameTooltip.SetHyperlink, GameTooltip, btn.link)
    GameTooltip:Show()
end
local function CostLeave() GameTooltip:Hide() end

local function BuildCostBar(mf)
    if costBar then return costBar end
    costBar = CreateFrame("Frame", nil, mf)
    costBar:SetHeight(20)
    costBar.buttons = {}                             -- own frame: own fields
    for i = 1, MAX_COSTS do
        local b = CreateFrame("Button", nil, costBar)
        b:SetSize(36, 16)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(14, 14)
        b.icon:SetPoint("RIGHT", b, "RIGHT", 0, 0)
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.text = b:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        b.text:SetPoint("RIGHT", b.icon, "LEFT", -3, 0)
        b.text:SetJustifyH("RIGHT")
        b:SetScript("OnEnter", CostEnter)
        b:SetScript("OnLeave", CostLeave)
        costBar.buttons[i] = b
    end
    return costBar
end

local function HideCostBar()
    if costBar then costBar:Hide() end
end

function UpdateCostBar()
    local skin = MerchantSkin
    local mf, inset, extra = G("MerchantFrame"), G("MerchantMoneyInset"), G("MerchantExtraCurrencyInset")
    if not (Usable(mf) and Usable(inset)) or not skin:DB().showCostStock
        or (Usable(extra) and extra:IsShown())                 -- Blizzard lists the currencies itself
        or mf.selectedTab == 2 then                            -- buyback page
        HideCostBar()
        return
    end
    local list = CostLinks()
    if #list == 0 then HideCostBar() return end
    local bar = BuildCostBar(mf)
    bar:ClearAllPoints()
    bar:SetPoint("BOTTOMLEFT", mf, "BOTTOMLEFT", 5, 4)
    bar:SetPoint("TOPRIGHT", inset, "TOPLEFT", -4, 0)
    skin:Box(bar, { kind = "inset" })
    local x = 6
    for i, b in ipairs(bar.buttons) do
        local e = list[i]
        if e then
            b.link = e.link
            b.icon:SetTexture(e.tex)
            skin:Text(b.text)
            local n = Amount(e.link)
            b.text:SetText(n and Format(n) or "?")
            local w = math.ceil(b.text:GetStringWidth() or 20) + 20
            b:SetWidth(w)
            b:ClearAllPoints()
            b:SetPoint("LEFT", bar, "LEFT", x, 0)
            x = x + w + 6
            b:Show()
        else
            b.link = nil
            b:Hide()
        end
    end
    bar:Show()
end

local function OnCostEvent()
    if MerchantSkin:IsActive() then MerchantSkin:Safe(UpdateCostBar) end
end

local function OnMerchantShow()
    GUI:RegisterEvent("BAG_UPDATE_DELAYED", costOwner, OnCostEvent)
    GUI:RegisterEvent("CURRENCY_DISPLAY_UPDATE", costOwner, OnCostEvent)
end

local function OnMerchantHide()
    GUI:UnregisterEvent("BAG_UPDATE_DELAYED", costOwner)
    GUI:UnregisterEvent("CURRENCY_DISPLAY_UPDATE", costOwner)
end

-- repair / sell junk: atlas icons (never cropped), flat slot box
local function ActionButton(skin, btn)
    if not Usable(btn) then return end
    skin:FadeRegions(btn, { layers = { BACKGROUND = true } })
    skin:Box(btn, { kind = "inset", inset = { -1, -1, -1, -1 } })
end

local function Inset(skin, frame)
    if not Usable(frame) then return end
    skin:FadeNineSlice(frame)
    if frame.Bg then skin:Fade(frame.Bg) end
    skin:FadeRegions(frame)
    skin:Box(frame, { kind = "inset" })
end

-------------------------------------------------------------------------------
-- Apply
-------------------------------------------------------------------------------
local function Window(skin, frame)
    skin:StripFrame(frame, { regions = true })          -- portrait, buyback tint, bottom frame art
    skin:Box(frame, { kind = "window" })
    local tc = frame.TitleContainer
    local title = (tc and tc.TitleText) or frame.TitleText or G("MerchantFrameTitleText")
    if title then skin:Title(title) end
    local close = frame.CloseButton or G("MerchantFrameCloseButton")
    if close then skin:CloseButton(close) end
end

local function Apply(skin)
    local mf = G("MerchantFrame")
    if not Usable(mf) then return end
    skin:SecureHook("SetItemButtonSlotVertexColor", OnSlotColor, "merchant-slot")
    skin:SecureHook("MerchantFrame_UpdateMerchantInfo", OnMerchantUpdate, "merchant-layout")
    skin:SecureHook("MerchantFrame_UpdateBuybackInfo", OnMerchantUpdate, "merchant-layout-buyback")
    skin:SecureHook("MerchantFrame_UpdateCurrencies", function() OnCurrencies(); UpdateCostBar() end, "merchant-currencies")
    skin:HookScript(mf, "OnShow", OnMerchantShow, "merchant-show")
    skin:HookScript(mf, "OnHide", OnMerchantHide, "merchant-hide")
    if mf:IsShown() then OnMerchantShow() end
    skin:Safe(Window, skin, mf)

    for i = 1, NumItems() do skin:Safe(Card, skin, G("MerchantItem" .. i), CARD_INSET) end
    skin:Safe(Card, skin, G("MerchantBuyBackItem"), BUYBACK_INSET)

    skin:Safe(PageButton, skin, G("MerchantPrevPageButton"), true)
    skin:Safe(PageButton, skin, G("MerchantNextPageButton"), false)
    local page = G("MerchantPageText")
    if page then skin:Text(page) end

    for i = 1, 2 do
        local tab = G("MerchantFrameTab" .. i)
        if Usable(tab) then skin:Tab(tab) end
    end
    if Usable(mf.FilterDropdown) then skin:Dropdown(mf.FilterDropdown) end

    for _, n in ipairs({ "MerchantRepairAllButton", "MerchantRepairItemButton", "MerchantGuildBankRepairButton",
                         "MerchantSellAllJunkButton" }) do
        skin:Safe(ActionButton, skin, G(n))
    end

    Inset(skin, G("MerchantMoneyInset"))
    Inset(skin, G("MerchantExtraCurrencyInset"))
    for _, n in ipairs({ "MerchantMoneyBg", "MerchantExtraCurrencyBg" }) do
        local f = G(n)
        if Usable(f) then skin:FadeRegions(f) end
    end
    OnCurrencies()
    OnMerchantUpdate()
end

local function Restore()
    for item in pairs(tint) do tint[item] = nil end
    RestorePoints()
    HideCostBar()
    OnMerchantHide()
end

MerchantSkin = US:RegisterSkin({
    key = "merchant", label = "Merchant", order = 42,
    desc = "Vendor window: item cards, buyback, pages, repair and currencies.",
    group = "windows",
    default = "gravity",
    defaults = {
        markUnusable = true,      -- red card border for items you cannot use or afford
        showCostStock = true,     -- owned amounts of the vendor's cost items left of the gold
    },
    apply = Apply,
    restore = Restore,
    options = function(L, ref, H)
        local S = L:Section("Merchant")
        S:Toggle("Mark unusable items", H.Get(ref, "markUnusable"), H.Set(ref, "markUnusable"),
            "Red card border for items you cannot use or afford (Blizzard tints them red).")
        S:Toggle("Show owned amounts", H.Get(ref, "showCostStock"), H.Set(ref, "showCostStock"),
            "Vendors that charge items (not currencies): how many of each cost item you own, left of the gold. "
                .. "Currency vendors keep Blizzard's currency list.")
    end,
    note = "Repair and sell junk icons keep Blizzard's icon art; only their slot gets the flat border.",
})
