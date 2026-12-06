-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Auction House (Blizzard_AuctionHouseUI)
-- Window box, title, close, Buy / Sell / Auctions tabs, money display,
-- search bar, category list (flat rows), every result / sell / auction list
-- (flat panel, column headers, scroll bars, item icons in the rows cropped
-- with a quality border), buy / sell panels (inputs, money boxes,
-- dropdowns, buttons, item display) and the buy dialog.
-- Every Blizzard key is optional; nothing is written onto Blizzard frames.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local type, ipairs, select = type, ipairs, select
local Usable = US.Usable

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function G(name)
    local f = _G[name]
    if Usable(f) then return f end
    return nil
end

local function FadeKeys(skin, frame, keys, keep)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then
            if keep then skin:KeepFaded(r) else skin:Fade(r) end
        end
    end
end

local function TextIf(skin, fs, opts)
    if fs then skin:Text(fs, opts) end
end

local function Btn(skin, b, opts)
    if Usable(b) then skin:Button(b, opts) end
end

local function SB(skin, sb)
    if Usable(sb) then skin:ScrollBar(sb) end
end

local function DD(skin, dd)
    if Usable(dd) then skin:Dropdown(dd) end
end

-- AuctionHouseBackgroundTemplate: Background + NineSlice -> flat inset
local function Panel(skin, f)
    if not Usable(f) then return end
    FadeKeys(skin, f, { "Background" })
    skin:FadeNineSlice(f)
    skin:Box(f, { kind = "inset" })
end

-- money input boxes: only the field art is faded (coin icons stay)
local function MoneyBox(skin, eb)
    if not Usable(eb) then return end
    FadeKeys(skin, eb, { "Left", "Middle", "Right", "left", "right" })
    local name = eb.GetName and eb:GetName()
    if name then
        local mid = _G[name .. "Middle"]
        if type(mid) == "table" and mid.SetAlpha then skin:Fade(mid) end
    end
    skin:Box(eb, { kind = "control", inset = { -4, 2, 0, 2 } })
end

local function MoneyInput(skin, f)
    if not Usable(f) then return end
    for _, k in ipairs({ "GoldBox", "SilverBox", "CopperBox", "gold", "silver", "copper" }) do MoneyBox(skin, f[k]) end
end

-- item icon frames in rows / displays (Icon + IconBorder)
local function IconCell(skin, f)
    if not (Usable(f) and f.Icon) then return end
    skin:ItemButton(f, { icon = f.Icon })
end

-------------------------------------------------------------------------------
-- Lists
-------------------------------------------------------------------------------
local cellGen = setmetatable({}, { __mode = "k" })   -- icon cell -> apply generation it was skinned in
local gen = 0

local function ListRow(skin, row)
    if not Usable(row) then return end
    local cells = { row:GetChildren() }
    for i = 1, #cells do
        local cell = cells[i]
        if Usable(cell) then
            if cell.Icon and cell.IconBorder and cellGen[cell] ~= gen then
                cellGen[cell] = gen
                IconCell(skin, cell)
            end
            TextIf(skin, cell.Text)
        end
    end
end

local function Headers(skin, list)
    local hc = list.HeaderContainer
    if not Usable(hc) then return end
    local kids = { hc:GetChildren() }
    for i = 1, #kids do
        local h = kids[i]
        if Usable(h) and h.GetObjectType and h:GetObjectType() == "Button" then
            skin:Button(h)
        end
    end
end

local function ItemList(skin, list)
    if not Usable(list) then return end
    Panel(skin, list)
    SB(skin, list.ScrollBar)
    TextIf(skin, list.ResultsText)
    local rf = list.RefreshFrame
    if Usable(rf) then
        Btn(skin, rf.RefreshButton, { noFont = true })
        TextIf(skin, rf.TotalQuantity)
    end
    Headers(skin, list)
    if type(list.UpdateTableBuilderLayout) == "function" then
        skin:SecureHook(list, "UpdateTableBuilderLayout", function(self) Headers(skin, self) end, "ah-headers")
    end
    if Usable(list.ScrollBox) then skin:EachRow(list.ScrollBox, function(row) ListRow(skin, row) end) end
end

-------------------------------------------------------------------------------
-- Panels
-------------------------------------------------------------------------------
local function ItemDisplay(skin, d)
    if not Usable(d) then return end
    Panel(skin, d)
    TextIf(skin, d.Name)
    local ib = d.ItemButton
    -- the circular display (buy side) keeps its round icon; the square one gets cropped
    if Usable(ib) and ib.EmptyBackground then
        FadeKeys(skin, ib, { "EmptyBackground" })
        IconCell(skin, ib)
    end
end

local function Aligned(skin, c)
    if not Usable(c) then return end
    TextIf(skin, c.Label)
    TextIf(skin, c.LabelTitle)
    TextIf(skin, c.Subtext)
    if Usable(c.InputBox) then skin:EditBox(c.InputBox) end
    Btn(skin, c.MaxButton)
    MoneyInput(skin, c.MoneyInputFrame)
    DD(skin, c.Dropdown)
end

local SELL_CONTROLS = { "QuantityInput", "PriceInput", "SecondaryPriceInput", "Duration", "Deposit", "TotalPrice" }
local function SellFrame(skin, f)
    if not Usable(f) then return end
    Panel(skin, f)
    FadeKeys(skin, f, { "CreateAuctionTabLeft", "CreateAuctionTabMiddle", "CreateAuctionTabRight" })
    TextIf(skin, f.CreateAuctionLabel)
    ItemDisplay(skin, f.ItemDisplay)
    for _, k in ipairs(SELL_CONTROLS) do Aligned(skin, f[k]) end
    Btn(skin, f.PostButton)
    if Usable(f.BuyoutModeCheckButton) then
        skin:CheckBox(f.BuyoutModeCheckButton)
        TextIf(skin, f.BuyoutModeCheckButton.Text)
    end
end

local function BidBuyout(skin, f)
    if not Usable(f) then return end
    if Usable(f.BuyoutFrame) then Btn(skin, f.BuyoutFrame.BuyoutButton) end
    if Usable(f.BidFrame) then
        Btn(skin, f.BidFrame.BidButton)
        MoneyInput(skin, f.BidFrame.BidAmount)
    end
end

local function SkinBuy(skin, ah)
    local cb = ah.CommoditiesBuyFrame
    if Usable(cb) then
        Btn(skin, cb.BackButton)
        local d = cb.BuyDisplay
        if Usable(d) then
            Panel(skin, d)
            ItemDisplay(skin, d.ItemDisplay)
            for _, k in ipairs({ "QuantityInput", "UnitPrice", "TotalPrice" }) do Aligned(skin, d[k]) end
            Btn(skin, d.BuyButton)
        end
        ItemList(skin, cb.ItemList)
    end
    local ib = ah.ItemBuyFrame
    if Usable(ib) then
        Btn(skin, ib.BackButton)
        ItemDisplay(skin, ib.ItemDisplay)
        BidBuyout(skin, ib)
        ItemList(skin, ib.ItemList)
    end
    local br = ah.BrowseResultsFrame
    if Usable(br) then ItemList(skin, br.ItemList) end
    local tok = ah.WoWTokenResults
    if Usable(tok) then
        Panel(skin, tok)
        Btn(skin, tok.Buyout)
        TextIf(skin, tok.BuyoutLabel)
    end
end

local function SkinSell(skin, ah)
    SellFrame(skin, ah.ItemSellFrame)
    SellFrame(skin, ah.CommoditiesSellFrame)
    ItemList(skin, ah.ItemSellList)
    ItemList(skin, ah.CommoditiesSellList)
    local ts = ah.WoWTokenSellFrame
    if Usable(ts) then
        Panel(skin, ts)
        FadeKeys(skin, ts, { "CreateAuctionTabLeft", "CreateAuctionTabMiddle", "CreateAuctionTabRight" })
        TextIf(skin, ts.CreateAuctionLabel)
        ItemDisplay(skin, ts.ItemDisplay)
        Btn(skin, ts.PostButton)
    end
end

local function SummaryLine(skin, line)
    if not Usable(line) then return end
    TextIf(skin, line.Text)
    if line.Icon then
        FadeKeys(skin, line, { "IconBorder" })
        skin:Icon(line.Icon, { parent = line })
    end
end

local function SkinAuctions(skin, ah)
    local af = ah.AuctionsFrame or G("AuctionHouseFrameAuctionsFrame")
    if not Usable(af) then return end
    for _, n in ipairs({ "AuctionHouseFrameAuctionsFrameAuctionsTab", "AuctionHouseFrameAuctionsFrameBidsTab" }) do
        local tab = G(n)
        if tab then skin:Tab(tab) end
    end
    if type(af.Tabs) == "table" then
        for _, tab in ipairs(af.Tabs) do if Usable(tab) then skin:Tab(tab) end end
    end
    Btn(skin, af.CancelAuctionButton)
    BidBuyout(skin, af)
    local sl = af.SummaryList
    if Usable(sl) then
        Panel(skin, sl)
        SB(skin, sl.ScrollBar)
        if Usable(sl.ScrollBox) then skin:EachRow(sl.ScrollBox, function(line) SummaryLine(skin, line) end) end
    end
    ItemDisplay(skin, af.ItemDisplay)
    for _, k in ipairs({ "AllAuctionsList", "BidsList", "ItemList", "CommoditiesList" }) do ItemList(skin, af[k]) end
end

local function SkinSearch(skin, ah)
    local sb = ah.SearchBar
    if not Usable(sb) then return end
    if Usable(sb.SearchBox) then skin:EditBox(sb.SearchBox) end
    Btn(skin, sb.SearchButton)
    DD(skin, sb.FilterButton)
    Btn(skin, sb.FavoritesSearchButton, { noFont = true })
end

local function CategoryRow(skin, b)
    if not Usable(b) then return end
    FadeKeys(skin, b, { "Lines", "NormalTexture" })
    FadeKeys(skin, b, { "HighlightTexture" }, true)
    skin:Box(b, { kind = "control", inset = { 1, 1, 1, 1 } })
    TextIf(skin, b.Text)
end

local function SkinCategories(skin, ah)
    local cl = ah.CategoriesList
    if not Usable(cl) then return end
    skin:FadeNineSlice(cl)
    FadeKeys(skin, cl, { "Background" })
    skin:FadeRegions(cl, { layers = { BACKGROUND = true } })
    skin:Box(cl, { kind = "inset" })
    SB(skin, cl.ScrollBar)
    if Usable(cl.ScrollBox) then skin:EachRow(cl.ScrollBox, function(b) CategoryRow(skin, b) end) end
end

local function SkinDialog(skin, ah)
    local d = ah.BuyDialog
    if not Usable(d) then return end
    FadeKeys(skin, d, { "Border" })
    skin:Box(d, { kind = "window", title = false })
    for _, k in ipairs({ "BuyNowButton", "CancelButton", "OkayButton" }) do Btn(skin, d[k]) end
    if d.ItemDisplay then TextIf(skin, d.ItemDisplay.ItemText) end
end

local function Apply(skin)
    gen = gen + 1
    local ah = AuctionHouseFrame
    if not Usable(ah) then return end
    skin:StripFrame(ah)
    skin:Box(ah, { kind = "window" })
    local title = (ah.TitleContainer and ah.TitleContainer.TitleText) or _G.AuctionHouseFrameTitleText
    if title then skin:Title(title) end
    local close = ah.CloseButton or G("AuctionHouseFrameCloseButton")
    if Usable(close) then skin:CloseButton(close) end

    local seen = {}
    for _, n in ipairs({ "AuctionHouseFrameBuyTab", "AuctionHouseFrameSellTab", "AuctionHouseFrameAuctionsTab" }) do
        local tab = G(n)
        if tab then seen[tab] = true skin:Tab(tab) end
    end
    if type(ah.Tabs) == "table" then
        for _, tab in ipairs(ah.Tabs) do
            if Usable(tab) and not seen[tab] then skin:Tab(tab) end
        end
    end

    local mi = ah.MoneyFrameInset
    if Usable(mi) then
        skin:FadeNineSlice(mi)
        if mi.Bg then skin:Fade(mi.Bg) end
        skin:FadeRegions(mi, { layers = { BACKGROUND = true, BORDER = true } })
    end
    local mb = ah.MoneyFrameBorder
    if Usable(mb) then
        skin:FadeRegions(mb)
        skin:Box(mb, { kind = "control" })
    end

    skin:Safe(SkinSearch, skin, ah)
    skin:Safe(SkinCategories, skin, ah)
    skin:Safe(SkinBuy, skin, ah)
    skin:Safe(SkinSell, skin, ah)
    skin:Safe(SkinAuctions, skin, ah)
    skin:Safe(SkinDialog, skin, ah)
end

US:RegisterSkin({
    key = "auctionhouse", label = "Auction House", order = 75,
    desc = "Auction house: tabs, search, categories, result lists, buy / sell panels and dialogs.",
    addon = "Blizzard_AuctionHouseUI",
    default = "gravity",
    apply = Apply,
    note = "The round item picture on the buy side keeps Blizzard's shape; the WoW Token tutorial keeps its art.",
})
