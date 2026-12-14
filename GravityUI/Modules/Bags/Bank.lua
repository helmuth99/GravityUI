-------------------------------------------------------------------------------
-- GravityUI - Bags: the bank window
-- Character bank (tabs 1-6) and Warband bank (account tabs), same look as
-- the bags: one tab or all tabs, slot order or categories.
--   * Blizzard's BankFrame keeps running hidden (reparented while closed, see
--     Bags.lua); its panel is never touched. Our window opens on the bank
--     interaction and closes it with C_Bank.CloseBankFrame().
--   * Buying a tab uses Blizzard's BankPanelPurchaseButtonScriptTemplate
--     (made for addons, attribute "overrideBankType") -> Blizzard's own
--     confirmation popup and purchase.
--   * Deposit buttons: C_Bank.AutoDepositItemsIntoBank with Blizzard's
--     refund confirmation; gold: Blizzard's deposit / withdraw popups.
--   * Right-click in the bags normally deposits into the character bank
--     (Blizzard's bank type). While the Warband bank is shown (or the
--     character bank can't be used here) the item is moved into a free
--     Warband slot instead, right before Blizzard's click runs.
--   * WoW Forever: character bank only (no Warband bank). Its tabs are bank
--     bag slots: tab 1 = base bank, tabs 2+ = bags put into bag slots (drag
--     and drop on the tab buttons); "+" buys the next bag slot (same
--     Blizzard purchase button, bank type Character).
-------------------------------------------------------------------------------
local _, GUI = ...
local B = GUI:GetModule("Bags")
if not B then return end

local T, W = GUI.Theme, GUI.Widgets
local D = B.Data
local ipairs, pairs, type, pcall = ipairs, pairs, type, pcall

local TYPE_ENUM = { character = B.BANK_CHARACTER, account = B.BANK_ACCOUNT }
local TYPE_LABEL = { character = BANK or "Bank", account = ACCOUNT_BANK_PANEL_TITLE or "Warband Bank" }
local TAB_SIZE = 26

local function BankDB() return B.DB().bank end

local function CanView(kind)
    if kind == "account" and not B.WARBAND then return false end   -- WoW Forever: no Warband bank
    if not (C_Bank and C_Bank.CanViewBank) then return kind == "character" end
    local ok, v = pcall(C_Bank.CanViewBank, TYPE_ENUM[kind])
    return ok and v and true or false
end

local function CanUse(kind)
    if kind == "account" and not B.WARBAND then return false end
    if not (C_Bank and C_Bank.CanUseBank) then return kind == "character" end
    local ok, v = pcall(C_Bank.CanUseBank, TYPE_ENUM[kind])
    return ok and v and true or false
end

local function LockedReason(kind)
    if not (C_Bank and C_Bank.FetchBankLockedReason) then return nil end
    local ok, v = pcall(C_Bank.FetchBankLockedReason, TYPE_ENUM[kind])
    return ok and v or nil
end

-- purchased tabs of a bank type: { { ID, name, icon, depositFlags, index, label } }
local QUESTION_ICON = 134400
-- default tab names the game stores ("<word> <number>", in the language of
-- the client that bought the tab) -> shown as our own default "Tab <n>"
local DEFAULT_WORDS = { onglet = true, tab = true, reiter = true, ["pesta\195\177a"] = true, scheda = true, aba = true,
                        ["\208\178\208\186\208\187\208\176\208\180\208\186\208\176"] = true }

-- display name of a tab (headers, tooltips, menus); the saved name only
-- appears as an extra tooltip line when it differs
local function TabLabel(tab, index)
    local name = type(tab.name) == "string" and tab.name or ""
    -- any kind of space (no-break / narrow no-break / ideographic) counts as a space
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    name = name:gsub("\194\160", " "):gsub("\226\128\175", " "):gsub("\226\128\137", " "):gsub("\227\128\128", " ")
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return ("Tab %d"):format(index) end
    -- (invisible characters at the end are ignored for the check)
    local probe = name:gsub("[^%w]+$", "")
    local word, num = probe:match("^(.-)[%s%p]*(%d+)$")
    if word and num then
        word = word:gsub("[%s%p]+$", ""):gsub("^[%c%p%s]+", ""):lower()
        -- a known default word, or one word + the tab's own number
        if DEFAULT_WORDS[word] or (word ~= "" and not word:find("%s") and tonumber(num) == index) then
            return ("Tab %s"):format(num)
        end
    end
    return name
end
B.BankTabLabel = TabLabel

local function HasOwnIcon(tab)
    local tex = tab.icon
    return tex ~= nil and tex ~= 0 and tex ~= (rawget(_G, "QUESTION_MARK_ICON") or QUESTION_ICON) and tex ~= QUESTION_ICON
end

-------------------------------------------------------------------------------
-- WoW Forever: character bank tab n is bank bag slot n. Tab 1 is the base
-- bank (free, opened once), tabs 2 .. max hold nothing until a bag is put
-- into their slot (container B.BANK_BAG_SLOTS, slot n). Buying a tab buys
-- the next bag slot (Blizzard's purchase button, see PurchaseButton).
-------------------------------------------------------------------------------
local function FQ(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    return ok and v or nil
end

local function BagSlotOf(id)
    if not (GUI.isForever and B.CHAR_TAB_FIRST and type(id) == "number") then return nil end
    return id - B.CHAR_TAB_FIRST + 1
end

local function BankBagInfo(bagSlot)
    if not (B.BANK_BAG_SLOTS and bagSlot and bagSlot > 1) then return nil end
    return FQ(C_Container.GetContainerItemInfo, B.BANK_BAG_SLOTS, bagSlot)
end

-- puts the bag on the cursor into a bank bag slot / takes the bag out
local function PickupBankBag(bagSlot)
    if not (B.BANK_BAG_SLOTS and bagSlot and bagSlot > 1) or InCombatLockdown() then return end
    pcall(C_Container.PickupContainerItem, B.BANK_BAG_SLOTS, bagSlot)
end

-- label / icon of a Forever bank tab: "Bank" for the base bank, else the bag
local function ForeverTabInfo(t)
    local bagSlot = BagSlotOf(t.ID)
    t.bagSlot = bagSlot
    if bagSlot == 1 then
        t.label = BANK or "Bank"
        return
    end
    local info = BankBagInfo(bagSlot)
    t.bagIcon = info and info.iconFileID or nil
    local name = FQ(C_Container.GetBagName, t.ID)
    if type(name) == "string" and name ~= "" then t.label = name end
end

-- bought bank bag slots without a bag: { { bagSlot } } (drop targets in the bar)
local function EmptyBankBagSlots()
    local out = {}
    if not (GUI.isForever and B.BANK_BAG_SLOTS and C_Bank) then return out end
    local bought = FQ(C_Bank.FetchPurchasedBankTabData, B.BANK_CHARACTER)
    local n = type(bought) == "table" and #bought or 0
    for bagSlot = 2, n do
        local id = B.CHAR_TAB_FIRST and (B.CHAR_TAB_FIRST + bagSlot - 1)
        if id and D:NumSlots(id) == 0 and not BankBagInfo(bagSlot) then out[#out + 1] = { bagSlot = bagSlot } end
    end
    return out
end

local function Tabs(kind)
    local out = {}
    if kind == "account" and not B.WARBAND then return out end
    if C_Bank and C_Bank.FetchPurchasedBankTabData then
        local ok, list = pcall(C_Bank.FetchPurchasedBankTabData, TYPE_ENUM[kind])
        if ok and type(list) == "table" then
            for _, t in ipairs(list) do
                if t.ID and D:NumSlots(t.ID) > 0 then out[#out + 1] = t end
            end
        end
    end
    if #out == 0 then
        -- data not there yet: containers that have slots
        for _, id in ipairs(kind == "account" and B.ACCOUNT_TABS or B.CHAR_TABS) do
            if D:NumSlots(id) > 0 then out[#out + 1] = { ID = id } end
        end
    end
    for i, t in ipairs(out) do
        t.index = i
        t.label = TabLabel(t, i)
        if GUI.isForever and kind == "character" then ForeverTabInfo(t) end
    end
    return out
end
B.BankTabs = Tabs

local function TabIDs(kind)
    local ids = {}
    for _, t in ipairs(Tabs(kind)) do ids[#ids + 1] = t.ID end
    return ids
end

-------------------------------------------------------------------------------
-- Tab settings (right-click a tab): rename, deposit types
-------------------------------------------------------------------------------
local FLAG_ITEMS = {
    { "ClassEquipment", BAG_FILTER_EQUIPMENT or "Equipment" },
    { "ClassConsumables", BAG_FILTER_CONSUMABLES or "Consumables" },
    { "ClassProfessionGoods", BAG_FILTER_PROFESSION_GOODS or "Profession Goods" },
    { "ClassReagents", BAG_FILTER_REAGENTS or "Reagents" },
    { "ClassJunk", BAG_FILTER_JUNK or "Junk" },
    { "ClassQuestItems", BAG_FILTER_QUEST_ITEMS or "Quest Items" },
    { "ExpansionCurrent", BANK_TAB_EXPANSION_FILTER_CURRENT or "Current expansion only" },
    { "ExpansionLegacy", BANK_TAB_EXPANSION_FILTER_LEGACY or "Legacy expansions only" },
}

local function FlagValue(name)
    return Enum and Enum.BagSlotFlags and Enum.BagSlotFlags[name]
end

local function HasFlag(flags, v)
    return v and flags and bit.band(flags, v) ~= 0
end

local function UpdateTab(kind, tab, name, icon, flags)
    if not (C_Bank and C_Bank.UpdateBankTabSettings) then return end
    pcall(C_Bank.UpdateBankTabSettings, TYPE_ENUM[kind], tab.ID, name or tab.name or "", icon or tab.icon or 0, flags or tab.depositFlags or 0)
end

StaticPopupDialogs["GRAVITYUI_BANKTAB_RENAME"] = {
    text = "Name of the bank tab:",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = 1,
    maxLetters = 16,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
    OnShow = function(dialog, data)
        local eb = dialog.EditBox or dialog.editBox
        if eb and data and data.tab then eb:SetText(data.tab.name or "") eb:HighlightText() end
    end,
    OnAccept = function(dialog, data)
        local eb = dialog.EditBox or dialog.editBox
        if eb and data then UpdateTab(data.kind, data.tab, eb:GetText()) end
    end,
    EditBoxOnEnterPressed = function(eb, data)
        if data then UpdateTab(data.kind, data.tab, eb:GetText()) end
        eb:GetParent():Hide()
    end,
}

local function TabMenu(owner, kind, tab)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(tab.label or tab.name or "")
        root:CreateButton("Rename", function()
            StaticPopup_Show("GRAVITYUI_BANKTAB_RENAME", nil, nil, { kind = kind, tab = tab })
        end)
        root:CreateDivider()
        root:CreateTitle(BANK_TAB_DEPOSIT_ASSIGNMENTS and "Deposit" or "Deposit types")
        for _, it in ipairs(FLAG_ITEMS) do
            local v = FlagValue(it[1])
            if v then
                root:CreateCheckbox(it[2], function() return HasFlag(tab.depositFlags, v) end, function()
                    local flags = tab.depositFlags or 0
                    if HasFlag(flags, v) then flags = bit.band(flags, bit.bnot(v)) else flags = bit.bor(flags, v) end
                    tab.depositFlags = flags
                    UpdateTab(kind, tab, nil, nil, flags)
                end)
            end
        end
    end)
end

-------------------------------------------------------------------------------
-- Bar: bank type switch + tabs + purchase
-------------------------------------------------------------------------------
local function TypeButton(win, kind)
    local b = CreateFrame("Button", nil, win.bar)
    b:SetHeight(TAB_SIZE)
    local fs = b:CreateFontString(nil, "OVERLAY")
    fs:SetFontObject(GameFontNormalSmall)
    fs:SetPoint("CENTER", 0, 1)
    fs:SetText(TYPE_LABEL[kind])
    local line = b:CreateTexture(nil, "ARTWORK")
    line:SetTexture(GUI.Media.tex.white)
    line:SetPoint("BOTTOMLEFT", 2, 1)
    line:SetPoint("BOTTOMRIGHT", -2, 1)
    line:SetHeight(2)
    local btn = { frame = b, text = fs, line = line, kind = kind }
    function btn:Paint()
        T:ApplyFont(fs, 12, nil, nil)
        local active = win.kind == kind
        if active then
            fs:SetTextColor(T:Accent())
            line:SetVertexColor(T:Accent())
            line:Show()
        else
            fs:SetTextColor(T:Color("textDim"))
            line:Hide()
        end
        b:SetWidth(fs:GetStringWidth() + 16)
    end
    b:SetScript("OnClick", function()
        PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
        win:SetKind(kind)
    end)
    b:SetScript("OnEnter", function() if win.kind ~= kind then fs:SetTextColor(T:Color("text")) end end)
    b:SetScript("OnLeave", function() btn:Paint() end)
    return btn
end

local function TabButton(win)
    local b = CreateFrame("Button", nil, win.bar)
    b:SetSize(TAB_SIZE, TAB_SIZE)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    GUI:CreateBackdrop(b)
    local icon = b:CreateTexture(nil, "ARTWORK")
    local px = GUI:Pixel(b)
    icon:SetPoint("TOPLEFT", px, -px)
    icon:SetPoint("BOTTOMRIGHT", -px, px)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture(GUI.Media.tex.white)
    hl:SetVertexColor(1, 1, 1, 0.15)
    local btn = { frame = b, icon = icon }
    function btn:Set(tab, selected)
        self.tab = tab
        if tab == "all" then
            icon:SetTexture(GUI.Media.tex.white)
            icon:SetTexCoord(0, 1, 0, 1)
            icon:SetVertexColor(T:Color("panelLight"))
            if not self.allText then
                self.allText = b:CreateFontString(nil, "OVERLAY")
                self.allText:SetFontObject(GameFontHighlightSmall)   -- a font before any SetText
                self.allText:SetPoint("CENTER")
            end
            T:ApplyFont(self.allText, 10, "OUTLINE", "text")
            self.allText:SetText(ALL or "All")
            self.allText:Show()
        else
            if tab.bagIcon or HasOwnIcon(tab) then
                icon:SetTexture(tab.bagIcon or tab.icon)
                icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                icon:SetVertexColor(1, 1, 1)
                if self.allText then self.allText:Hide() end
            else
                -- no icon picked: bag glyph with the tab number
                icon:SetTexture(B.Glyph("bag"))
                icon:SetTexCoord(0.12, 0.88, 0.12, 0.88)
                icon:SetVertexColor(T:Color("textDim"))
                if not self.allText then
                    self.allText = b:CreateFontString(nil, "OVERLAY")
                    self.allText:SetFontObject(GameFontHighlightSmall)   -- a font before any SetText
                    self.allText:SetPoint("CENTER")
                end
                T:ApplyFont(self.allText, 11, "OUTLINE", "text")
                self.allText:SetText(tostring(tab.index or ""))
                self.allText:Show()
            end
        end
        local r, g, bl, a = T:Color("panelLight")
        GUI:SetBackdropColor(b, r, g, bl, a)
        if selected then GUI:SetBorderColor(b, T:Accent()) else GUI:SetBorderColor(b, T:Color("border")) end
    end
    b:SetScript("OnClick", function(_, mouse)
        local tab = btn.tab
        if mouse == "RightButton" then
            -- (WoW Forever: tabs are bag slots - no names / deposit types)
            if type(tab) == "table" and not GUI.isForever then TabMenu(b, win.kind, tab) end
            return
        end
        -- WoW Forever: a bag on the cursor goes into this tab's bag slot (swap)
        if GUI.isForever and type(tab) == "table" and tab.bagSlot and tab.bagSlot > 1 and CursorHasItem() then
            PickupBankBag(tab.bagSlot)
            return
        end
        PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION or 857)
        win.selected[win.kind] = (tab == "all") and "all" or tab.ID
        B:Refresh("items", 0)
    end)
    b:SetScript("OnEnter", function(self)
        local tab = btn.tab
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if tab == "all" then
            GameTooltip:AddLine(("All tabs (%s)"):format(TYPE_LABEL[win.kind]), 1, 1, 1)
        elseif type(tab) == "table" then
            GameTooltip:AddLine(tab.label or tab.name or "", 1, 1, 1)
            if tab.name and tab.label ~= tab.name and tab.name ~= "" then
                GameTooltip:AddLine(("Saved name: %s (right-click to rename)"):format(tab.name), 0.6, 0.6, 0.6)
            end
            local n = D:NumSlots(tab.ID)
            GameTooltip:AddLine(("%d / %d free"):format(D:FreeSlots(tab.ID), n), 0.75, 0.77, 0.8)
            if GUI.isForever then
                if tab.bagSlot and tab.bagSlot > 1 then
                    GameTooltip:AddLine("Drag: take the bag out (empty bags only). Drop a bag here to swap.", 0.6, 0.6, 0.6, true)
                end
            else
                GameTooltip:AddLine("Right-click: rename, deposit types", 0.6, 0.6, 0.6)
            end
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    if GUI.isForever then
        -- WoW Forever: drag the bag out of its bank bag slot / drop one in
        local function Drag()
            local tab = btn.tab
            if type(tab) == "table" and tab.bagSlot and tab.bagSlot > 1 then PickupBankBag(tab.bagSlot) end
        end
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", Drag)
        b:SetScript("OnReceiveDrag", Drag)
    end
    return btn
end

-- WoW Forever: a bought bank bag slot without a bag (drop a bag on it)
local EMPTY_BAG_SLOT = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Bag"
local function BagSlotButton(win)
    local b = CreateFrame("Button", nil, win.bar)
    b:SetSize(TAB_SIZE, TAB_SIZE)
    b:RegisterForClicks("LeftButtonUp")
    b:RegisterForDrag("LeftButton")
    GUI:CreateBackdrop(b)
    local icon = b:CreateTexture(nil, "ARTWORK")
    local px = GUI:Pixel(b)
    icon:SetPoint("TOPLEFT", px, -px)
    icon:SetPoint("BOTTOMRIGHT", -px, px)
    icon:SetTexture(EMPTY_BAG_SLOT)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture(GUI.Media.tex.white)
    hl:SetVertexColor(1, 1, 1, 0.15)
    local btn = { frame = b, icon = icon }
    function btn:Set(bagSlot)
        self.bagSlot = bagSlot
        icon:SetAlpha(0.6)
        local r, g, bl, a = T:Color("panelLight")
        GUI:SetBackdropColor(b, r, g, bl, a)
        GUI:SetBorderColor(b, T:Color("border"))
    end
    local function Drop() if CursorHasItem() then PickupBankBag(btn.bagSlot) end end
    b:SetScript("OnClick", Drop)
    b:SetScript("OnReceiveDrag", Drop)
    b:SetScript("OnEnter", function(self)
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(BANK_BAG or "Bank bag slot", 1, 1, 1)
        GameTooltip:AddLine("Drop a bag here to use it as a bank tab.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return btn
end

local function PurchaseButton(win)
    local ok, b = pcall(CreateFrame, "Button", nil, win.bar, "BankPanelPurchaseButtonScriptTemplate")
    if not ok or not b then return nil end
    b:SetSize(TAB_SIZE, TAB_SIZE)
    GUI:CreateBackdrop(b)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("CENTER")
    icon:SetSize(14, 14)
    icon:SetTexture(B.Glyph("plus"))
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture(GUI.Media.tex.white)
    hl:SetVertexColor(1, 1, 1, 0.15)
    b:HookScript("OnEnter", function(self)
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(GUI.isForever and (BANK_BAG_PURCHASE or "Purchase bank bag slot") or (BANKSLOTPURCHASE or "Purchase"), 1, 1, 1)
        local data
        if C_Bank and C_Bank.FetchNextPurchasableBankTabData then
            local okD, d = pcall(C_Bank.FetchNextPurchasableBankTabData, TYPE_ENUM[win.kind])
            data = okD and d or nil
        end
        if data and data.tabCost then
            GameTooltip:AddLine((COSTS_LABEL or "Cost:") .. " " .. B.Money(data.tabCost), 0.9, 0.9, 0.9)
        end
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", GameTooltip_Hide)
    local api = { frame = b, icon = icon }
    function api:Paint()
        local r, g, bl, a = T:Color("panelLight")
        GUI:SetBackdropColor(b, r, g, bl, a)
        GUI:SetBorderColor(b, T:Accent())
        icon:SetVertexColor(T:Accent())
    end
    return api
end

local function CanPurchase(kind)
    if not (C_Bank and C_Bank.CanPurchaseBankTab) then return false end
    local ok, v = pcall(C_Bank.CanPurchaseBankTab, TYPE_ENUM[kind])
    if not (ok and v) then return false end
    if C_Bank.HasMaxBankTabs then
        local ok2, max = pcall(C_Bank.HasMaxBankTabs, TYPE_ENUM[kind])
        if ok2 and max then return false end
    end
    return true
end

local function UpdateBar(win)
    local bar = win.bar
    win.typeButtons = win.typeButtons or { character = TypeButton(win, "character"), account = TypeButton(win, "account") }
    local x = 6
    for _, kind in ipairs({ "character", "account" }) do
        local tb = win.typeButtons[kind]
        -- (WoW Forever: one bank type only - the title names it)
        if CanView(kind) and B.WARBAND then
            tb:Paint()
            tb.frame:ClearAllPoints()
            tb.frame:SetPoint("LEFT", bar, "LEFT", x, 0)
            tb.frame:Show()
            x = x + tb.frame:GetWidth() + 2
        else
            tb.frame:Hide()
        end
    end
    x = x + 10
    win.tabButtons = win.tabButtons or {}
    local tabs = win.tabs or {}
    local list = { "all" }
    for _, t in ipairs(tabs) do list[#list + 1] = t end
    if #tabs <= 1 then list = tabs end
    local sel = win.selected[win.kind]
    for i, tab in ipairs(list) do
        local tb = win.tabButtons[i]
        if not tb then
            tb = TabButton(win)
            win.tabButtons[i] = tb
        end
        local isSel = (tab == "all" and sel == "all") or (type(tab) == "table" and tab.ID == sel)
        tb:Set(tab, isSel)
        tb.frame:ClearAllPoints()
        tb.frame:SetPoint("LEFT", bar, "LEFT", x, 0)
        tb.frame:Show()
        x = x + TAB_SIZE + 4
    end
    for i = #list + 1, #win.tabButtons do win.tabButtons[i].frame:Hide() end
    if GUI.isForever then
        -- bought bank bag slots that still wait for a bag
        win.bagSlotButtons = win.bagSlotButtons or {}
        local empty = win.kind == "character" and EmptyBankBagSlots() or {}
        for i, e in ipairs(empty) do
            local sb = win.bagSlotButtons[i]
            if not sb then
                sb = BagSlotButton(win)
                win.bagSlotButtons[i] = sb
            end
            sb:Set(e.bagSlot)
            sb.frame:ClearAllPoints()
            sb.frame:SetPoint("LEFT", bar, "LEFT", x, 0)
            sb.frame:Show()
            x = x + TAB_SIZE + 4
        end
        for i = #empty + 1, #win.bagSlotButtons do win.bagSlotButtons[i].frame:Hide() end
    end
    if not win.purchase then win.purchase = PurchaseButton(win) or false end
    if win.purchase then
        if CanPurchase(win.kind) and not LockedReason(win.kind) then
            win.purchase.frame:SetAttribute("overrideBankType", TYPE_ENUM[win.kind])
            win.purchase:Paint()
            win.purchase.frame:ClearAllPoints()
            win.purchase.frame:SetPoint("LEFT", bar, "LEFT", x, 0)
            win.purchase.frame:Show()
            x = x + TAB_SIZE + 4
        else
            win.purchase.frame:Hide()
        end
    end
    win.minWidth = math.max(260, x + 8)
    bar:SetHeight(TAB_SIZE + 8)
    bar:Show()
end

-------------------------------------------------------------------------------
-- Deposit / gold buttons
-------------------------------------------------------------------------------
local function HasRefundable()
    if not (ItemUtil and ItemUtil.IteratePlayerInventory and C_Bank.IsItemAllowedInBankType and C_Item.CanBeRefunded) then
        return false
    end
    local ok, res = pcall(ItemUtil.IteratePlayerInventory, function(loc)
        return C_Bank.IsItemAllowedInBankType(B.BANK_ACCOUNT, loc) and C_Item.CanBeRefunded(loc)
    end)
    return ok and res and true or false
end

local function DepositItems(win)
    local bt = TYPE_ENUM[win.kind]
    if not (C_Bank and C_Bank.AutoDepositItemsIntoBank) then return end
    if win.kind == "account" and HasRefundable() and StaticPopupDialogs["ACCOUNT_BANK_DEPOSIT_ALL_NO_REFUND_CONFIRM"] then
        StaticPopup_Show("ACCOUNT_BANK_DEPOSIT_ALL_NO_REFUND_CONFIRM", nil, nil, { bankType = bt })
        return
    end
    C_Bank.AutoDepositItemsIntoBank(bt)
end

local function MoneyPopup(win, which)
    local name = which == "deposit" and "BANK_MONEY_DEPOSIT" or "BANK_MONEY_WITHDRAW"
    if StaticPopupDialogs[name] then
        StaticPopup_Show(name, nil, nil, { bankType = TYPE_ENUM[win.kind] })
    end
end

local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    return ok and v or nil
end

local function UpdateFooterButtons(win)
    local kind = win.kind
    local bt = TYPE_ENUM[kind]
    local autoOK = C_Bank and Ask(C_Bank.DoesBankTypeSupportAutoDeposit, bt)
    local locked = LockedReason(kind) ~= nil
    local txt = win.depositItems.text
    txt:SetText(kind == "account" and (ACCOUNT_BANK_DEPOSIT_BUTTON_LABEL or "Deposit Warbound Items")
        or (CHARACTER_BANK_DEPOSIT_BUTTON_LABEL or "Deposit All Reagents"))
    win.depositItems:SetWidth(math.max(90, txt:GetStringWidth() + 16))
    win.depositItems:SetShown(autoOK and not locked and CanUse(kind) and true or false)
    local money = C_Bank and Ask(C_Bank.DoesBankTypeSupportMoneyTransfer, bt)
    win.depositGold:SetShown(money and not locked and true or false)
    win.withdrawGold:SetShown(money and not locked and true or false)
end

-------------------------------------------------------------------------------
-- Right-click deposit routing into the Warband bank (see header)
-------------------------------------------------------------------------------
local function Routable(bag)
    for _, b in ipairs(B.INVENTORY) do if b == bag then return true end end
    return false
end

local function RouteDeposit(win, w)
    if not B.WARBAND then return end   -- WoW Forever: no Warband bank
    if not (w and win.frame:IsShown() and win.open) then return end
    if not BankDB().routeRightClick then return end
    if IsModifiedClick() or CursorHasItem() or InCombatLockdown() then return end
    if not Routable(w.bag) then return end
    -- the character bank takes the item itself unless the Warband bank is shown or it can't be used here
    if win.kind ~= "account" and CanUse("character") then return end
    if not CanUse("account") or LockedReason("account") then return end
    local info = C_Container.GetContainerItemInfo(w.bag, w.slot)
    if not info or info.isLocked then return end
    local loc = D.Location(w.bag, w.slot)
    if not loc or not (C_Bank.IsItemAllowedInBankType and C_Bank.IsItemAllowedInBankType(B.BANK_ACCOUNT, loc)) then return end
    if C_Item.CanBeRefunded and C_Item.CanBeRefunded(loc) then return end   -- Blizzard asks first
    local order = {}
    local sel = win.selected.account
    if type(sel) == "number" then order[1] = sel end
    for _, id in ipairs(TabIDs("account")) do if id ~= sel then order[#order + 1] = id end end
    local bag, slot = D:FirstFree(order)
    if not bag then
        UIErrorsFrame:AddMessage(ERR_BANK_FULL or "Bank is full", 1, 0.1, 0.1)
        return
    end
    C_Container.PickupContainerItem(w.bag, w.slot)
    C_Container.PickupContainerItem(bag, slot)
    if CursorHasItem() then ClearCursor() end
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
function B:CreateBank()
    local win
    win = self:NewWindow({
        key = "Bank", name = "GravityUIBank", title = BANK or "Bank", moverLabel = "Bank",
        mover = { "TOPLEFT", "TOPLEFT", 40, -120 },
        settings = function() return BankDB() end,
        freeText = function(self)
            local free, total = 0, 0
            for _, id in ipairs(self.shownTabs or {}) do
                free = free + D:FreeSlots(id)
                total = total + D:NumSlots(id)
            end
            if total == 0 or B.DB().footerFree == "off" then return "" end
            local r, g, b = B:FreeColor(nil)
            return B.GlyphMarkup("bag", 13, r, g, b) .. " " .. B.Hex(r, g, b) .. B.FreeFormat(free, total) .. "|r"
        end,
        freeTip = function(self, tt)
            tt:AddLine(B.DB().freeFormat == "used_total" and "Used / total slots" or "Free / total slots", 1, 1, 1)
            for _, t in ipairs(self.tabs or {}) do
                local shown = false
                for _, id in ipairs(self.shownTabs or {}) do if id == t.ID then shown = true end end
                if shown then
                    tt:AddDoubleLine(t.label or t.name or "", B.FreeFormat(D:FreeSlots(t.ID), D:NumSlots(t.ID)), 0.85, 0.85, 0.85, 1, 1, 1)
                end
            end
        end,
        collect = function(self)
            local db = BankDB()
            self.tabs = Tabs(self.kind)
            local sel = self.selected[self.kind]
            local valid = sel == "all"
            for _, t in ipairs(self.tabs) do if t.ID == sel then valid = true end end
            if not valid then
                sel = self.tabs[1] and self.tabs[1].ID or "all"
                self.selected[self.kind] = sel
            end
            UpdateBar(self)
            UpdateFooterButtons(self)
            self.title:SetText(TYPE_LABEL[self.kind])
            local shown = {}
            if sel == "all" then
                for _, t in ipairs(self.tabs) do shown[#shown + 1] = t.ID end
            else
                shown[1] = sel
            end
            self.shownTabs = shown
            local locked = LockedReason(self.kind)
            if locked or #shown == 0 then
                local empty = CanPurchase(self.kind) and "No bank tab yet - buy one with the + button." or "Nothing here."
                if GUI.isForever and CanPurchase(self.kind) then
                    empty = "Your base bank slots come with a free bank tab: open it once with the + button."
                end
                self:SetMessage(locked and (ACCOUNT_BANK_LOCKED_PROMPT or "The Warband bank is in use.") or empty)
                return {}
            end
            self:SetMessage(nil)
            self:EnsureWidgets(shown)
            local all = {}
            for _, id in ipairs(shown) do
                for slot = 1, D:NumSlots(id) do
                    local rec = D:Scan(id, slot, { noUpgrade = true })
                    local w = self:Widget(id, slot, true)
                    if w then all[#all + 1] = { w = w, rec = rec } end
                end
            end
            if db.view == "categories" then
                return B:CategorySections(all, { bank = true, compactEmpty = db.compactEmpty })
            end
            if sel == "all" and #shown > 1 then
                local sections, byTab = {}, {}
                for _, t in ipairs(self.tabs) do
                    local sec = { title = t.label or t.name or "", entries = {} }
                    byTab[t.ID] = sec
                    sections[#sections + 1] = sec
                end
                for _, e in ipairs(all) do
                    local sec = byTab[e.rec.bag]
                    if sec then sec.entries[#sec.entries + 1] = e end
                end
                return sections
            end
            return { { entries = all } }
        end,
        afterRefresh = function(self)
            if self.viewButton then self.viewButton:SetActive(BankDB().view == "categories") end
        end,
        onHide = function(self)
            if self.open and not self.closing and C_Bank and C_Bank.CloseBankFrame then
                self.closing = true
                C_Bank.CloseBankFrame()
                self.closing = false
            end
            B:ClearSearch()
        end,
    })
    win.selected = { character = nil, account = nil }
    win.kind = "character"

    function win:SetKind(kind)
        if not CanView(kind) then return end
        self.kind = kind
        BankDB().lastType = kind
        B:Refresh("items", 0)
    end

    function win:SetMessage(text)
        if not self.message then
            self.message = self.content:CreateFontString(nil, "OVERLAY")
            self.message:SetFontObject(GameFontHighlightSmall)   -- a font before any SetText
            self.message:SetPoint("TOPLEFT", 4, -8)
            self.message:SetPoint("RIGHT", -4, 0)
            self.message:SetJustifyH("CENTER")
        end
        T:ApplyFont(self.message, 12, nil, "textDim")
        self.message:SetText(text or "")
        self.message:SetShown(text ~= nil)
    end

    function win:RouteDeposit(w) RouteDeposit(self, w) end

    -- header buttons
    win:AddHeaderButton("gear", "Bank settings", "Opens the Bags page (Bank tab) of the GravityUI options.",
        function()
            if GUI.Options and GUI.Options.Open then GUI.Options:Open("bags", "bank") end
        end)
    win:AddHeaderButton("sort", BAG_CLEANUP_BANK or "Clean Up Bank",
        GUI.isForever and "Blizzard's clean up of the bank." or "Blizzard's clean up of the shown bank (character or Warband).",
        function()
            if InCombatLockdown() or not (C_Container and C_Container.SortBank) then return end
            PlaySound(SOUNDKIT and SOUNDKIT.UI_BAG_SORTING_01 or 73271)
            pcall(C_Container.SortBank, TYPE_ENUM[win.kind])
        end)
    win.viewButton = win:AddHeaderButton("grid", "Group by category",
        "Click: switch between slot order and categories.",
        function()
            local db = BankDB()
            db.view = db.view == "categories" and "grid" or "categories"
            B:Refresh("items", 0)
            GUI:NotifySettingsChanged()
        end)

    -- footer buttons
    win.withdrawGold = win:AddFooterButton(BANK_WITHDRAW_MONEY_BUTTON_LABEL or "Withdraw", function() MoneyPopup(win, "withdraw") end, 70)
    win.depositGold = win:AddFooterButton(BANK_DEPOSIT_MONEY_BUTTON_LABEL or "Deposit", function() MoneyPopup(win, "deposit") end, 70)
    win.depositItems = win:AddFooterButton("Deposit", function(_, mouse)
        if mouse == "RightButton" then
            if win.kind == "character" and GetCVarBool and SetCVar
                and not (GUI.isForever and GetCVar("bankAutoDepositReagents") == nil) then
                SetCVar("bankAutoDepositReagents", GetCVarBool("bankAutoDepositReagents") and "0" or "1")
                GameTooltip_Hide()
            end
            return
        end
        DepositItems(win)
    end, 120)
    win.depositItems:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    B.Tip(win.depositItems, function() return win.depositItems.text:GetText() end, function()
        if win.kind == "character" then
            local on = GetCVarBool and GetCVarBool("bankAutoDepositReagents")
            return "Blizzard's auto deposit. Right-click: include reagents (" .. (on and "on" or "off") .. ")."
        end
        return "Blizzard's auto deposit of Warbound items."
    end)

    -- footer money: warband gold while the Warband bank is shown
    local baseFooter = win.LayoutFooter
    function win:LayoutFooter()
        baseFooter(self)
        if self.kind == "account" and C_Bank and C_Bank.FetchDepositedMoney and B.DB().showMoney ~= false then
            local ok, m = pcall(C_Bank.FetchDepositedMoney, B.BANK_ACCOUNT)
            if ok and m then
                self.moneyText:SetText("|cff00ccff" .. (ACCOUNT_BANK_PANEL_TITLE or "Warband") .. ":|r " .. B.Money(m))
                self.money:SetWidth(self.moneyText:GetStringWidth() + 2)
            end
        end
    end
    return win
end

-------------------------------------------------------------------------------
-- Open / close with the bank interaction
-------------------------------------------------------------------------------
local bankEv = {}
local BANKER_TYPES = {}
do
    local PIT = Enum and Enum.PlayerInteractionType or {}
    for _, k in ipairs({ "Banker", "CharacterBanker", "AccountBanker" }) do
        if PIT[k] then BANKER_TYPES[PIT[k]] = k end
    end
    if not next(BANKER_TYPES) then BANKER_TYPES[8] = "Banker" end
end

local function IsAccountBanker()
    local PIT = Enum and Enum.PlayerInteractionType
    if not (PIT and PIT.AccountBanker and C_PlayerInteractionManager and C_PlayerInteractionManager.IsInteractingWithNpcOfType) then
        return false
    end
    local ok, v = pcall(C_PlayerInteractionManager.IsInteractingWithNpcOfType, PIT.AccountBanker)
    return ok and v and true or false
end

function B:OpenBank()
    if not self:IsActive() then return end
    local win = self:GetBank()
    if not win then return end
    -- BANKFRAME_OPENED and the interaction manager both report the same open
    if win.open and win:IsShown() then return end
    win.open = true
    local kind = BankDB().lastType or "character"
    if IsAccountBanker() or not CanView("character") then kind = "account" end
    if not CanView(kind) then kind = CanView("character") and "character" or "account" end
    if not B.WARBAND then kind = "character" end   -- WoW Forever: character bank only
    win.kind = kind
    self:ClearSearch()
    if not win:IsShown() then
        win:Show()
    else
        self:Refresh("all", 0)
    end
    if self:AutoOpen("bank") then self:ShowBags("bank") end
    -- tab data arrives a moment later
    C_Timer.After(0.3, function() if win.open then B:Refresh("items", 0) end end)
end

function B:CloseBank()
    local win = self.Bank
    if win then
        win.open = false
        if win:IsShown() then
            win.closing = true
            win:Hide()
            win.closing = false
        end
    end
    self:HideBags("bank")
    -- BankFrame is hidden again now: it may move into the hidden parent
    C_Timer.After(0, function()
        if B.bankReparentPending then B:HideBlizzardBank() end
    end)
end

local tabLatePending = false
local function TabLateRefresh()
    tabLatePending = false
    if B.Bank and B.Bank.open then B:Refresh("items", 0) end
end

local function OnBankEvent(_, event, a1)
    if event == "BANKFRAME_OPENED" then
        B:OpenBank()
    elseif event == "BANKFRAME_CLOSED" then
        B:CloseBank()
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
        if BANKER_TYPES[a1] then B:OpenBank() end
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        if BANKER_TYPES[a1] then B:CloseBank() end
    elseif event == "BANK_TABS_CHANGED" or event == "BANK_TAB_SETTINGS_UPDATED"
        or event == "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED" then
        if B.Bank and B.Bank.open then
            B:Refresh("items", 0.1)
            -- slots of a new tab arrive late (one timer per burst)
            if not tabLatePending then
                tabLatePending = true
                C_Timer.After(0.6, TabLateRefresh)
            end
        end
    end
end

local BANK_EVENTS = { "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
                      "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", "BANK_TABS_CHANGED", "BANK_TAB_SETTINGS_UPDATED",
                      "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED" }

function B:EnableBank()
    B.Events(bankEv, true, OnBankEvent, unpack(BANK_EVENTS))
end

function B:DisableBank()
    B.Events(bankEv, false, OnBankEvent, unpack(BANK_EVENTS))
    if self.Bank then
        self.Bank.open = false
        self.Bank:Hide()
    end
end
