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
    OnMerchantUpdate()
end

local function Restore()
    for item in pairs(tint) do tint[item] = nil end
    RestorePoints()
end

MerchantSkin = US:RegisterSkin({
    key = "merchant", label = "Merchant", order = 42,
    desc = "Vendor window: item cards, buyback, pages, repair and currencies.",
    group = "windows",
    default = "gravity",
    defaults = {
        markUnusable = true,      -- red card border for items you cannot use or afford
    },
    apply = Apply,
    restore = Restore,
    options = function(L, ref, H)
        local S = L:Section("Merchant")
        S:Toggle("Mark unusable items", H.Get(ref, "markUnusable"), H.Set(ref, "markUnusable"),
            "Red card border for items you cannot use or afford (Blizzard tints them red).")
    end,
    note = "Repair and sell junk icons keep Blizzard's icon art; only their slot gets the flat border.",
})
