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
local NewTex = US.NewTex

local pcall, type, pairs, ipairs = pcall, type, pairs, ipairs
local max, rad = math.max, math.rad
local issecretvalue = issecretvalue or function() return false end

local function G(name) return rawget(_G, name) end

local CARD_INSET = { -3, -3, 0, 4 }      -- merchant item: icon + name area
local BUYBACK_INSET = { -3, -3, 0, 0 }

local MerchantSkin

local chevrons = U.WeakTable()           -- page button -> { tex, tex }
local cards = U.WeakTable()              -- merchant item frame -> true
local tint = U.WeakTable()               -- merchant item frame -> true while Blizzard marks it red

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
-- Page arrows (flat box + own chevron)
-------------------------------------------------------------------------------
local function PaintChevron(btn, hover)
    local c = chevrons[btn]
    if not c then return end
    local r, g, b, a
    if not btn:IsEnabled() then
        r, g, b = T:Color("textDim")
        a = 0.4
    elseif hover then
        r, g, b = T:Accent()
        a = 1
    else
        r, g, b = T:Color("text")
        a = 1
    end
    c[1]:SetVertexColor(r, g, b, a)
    c[2]:SetVertexColor(r, g, b, a)
end
local function ChevronEnter(btn) PaintChevron(btn, true) end
local function ChevronLeave(btn) PaintChevron(btn, false) end
local function ChevronState(btn) PaintChevron(btn, btn:IsMouseOver() and true or false) end

local function PageButton(skin, btn, prev)
    if not Usable(btn) then return end
    skin:FadeRegions(btn, { layers = { BACKGROUND = true } })       -- round button plate
    skin:Button(btn, { noFont = true, inset = { 7, 7, 7, 7 } })
    TextRegions(skin, btn)
    local c = chevrons[btn]
    if not c then
        c = { NewTex(btn, "OVERLAY", 7), NewTex(btn, "OVERLAY", 7) }
        chevrons[btn] = c
        skin:HookScript(btn, "OnEnter", ChevronEnter)
        skin:HookScript(btn, "OnLeave", ChevronLeave)
        skin:HookScript(btn, "OnEnable", ChevronState)
        skin:HookScript(btn, "OnDisable", ChevronState)
    end
    local up, down = rad(45), rad(-45)
    c[1]:SetRotation(prev and up or down)
    c[2]:SetRotation(prev and down or up)
    for i, tex in ipairs(c) do
        tex:SetSize(6.5, max(GUI:Pixel(btn) * 2, 1.4))
        tex:ClearAllPoints()
        tex:SetPoint("CENTER", btn, "CENTER", 0, i == 1 and 2.2 or -2.2)
        tex:Show()
    end
    ChevronState(btn)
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
end

local function Restore()
    for item in pairs(tint) do tint[item] = nil end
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
