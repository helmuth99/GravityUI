-------------------------------------------------------------------------------
-- GravityUI - Bags: the bag window
-- Views: categories (default) / one bag (slot order) / per bag (one block
-- per equipped bag). Header: search, junk mark mode, bag bar, view, sort,
-- settings. Footer: money, tracked currencies, free slots, "Sell junk" at a
-- merchant. Bag bar: equipped bags (swap by drag & drop, right-click menu
-- "ignore in clean up", hover shows that bag's items).
-------------------------------------------------------------------------------
local _, GUI = ...
local B = GUI:GetModule("Bags")
if not B then return end

local T = GUI.Theme
local D, C, S = B.Data, B.Categories, B.Slots
local ipairs, pairs, type, math = ipairs, pairs, type, math

local VIEWS = { "categories", "onebag", "perbag" }
local VIEW_LABEL = { categories = "Categories", onebag = "One bag", perbag = "Per bag" }
B.VIEWS, B.VIEW_LABEL = VIEWS, VIEW_LABEL

local REAGENT = B.REAGENT_BAG   -- (false on WoW Forever: the fifth bag is a plain bag there)

-- an item panel is open: every real stack stays clickable (no merging)
function B:ItemPanelOpen()
    local function Shown(name)
        local f = rawget(_G, name)
        return f and f.IsShown and f:IsShown()
    end
    return self.atMerchant or Shown("MailFrame") or Shown("TradeFrame") or Shown("AuctionHouseFrame")
        or (self.Bank and self.Bank:IsShown()) or Shown("GuildBankFrame")
end

local function BagName(bag)
    if bag == B.BACKPACK then return BACKPACK_TOOLTIP or "Backpack" end
    local ok, name = pcall(C_Container.GetBagName, bag)
    if ok and type(name) == "string" and name ~= "" then return name end
    if bag == REAGENT then return "Reagent Bag" end
    return ("Bag %d"):format(bag)
end
B.BagName = BagName

-------------------------------------------------------------------------------
-- Collect: records -> sections
-------------------------------------------------------------------------------
local function Entries(win, bags)
    local list = {}
    for _, bag in ipairs(bags) do
        local n = D:NumSlots(bag)
        for slot = 1, n do
            local rec = D:Scan(bag, slot)
            local w = win:Widget(bag, slot, true)
            if w then list[#list + 1] = { w = w, rec = rec } end
        end
    end
    return list
end

local function Section(title, entries, minCells)
    return { title = title, entries = entries or {}, minCells = minCells }
end

local function OneBag(db, all)
    local main, reagent = {}, {}
    for _, e in ipairs(all) do
        if db.separateReagent and e.rec.bag == REAGENT then
            reagent[#reagent + 1] = e
        else
            main[#main + 1] = e
        end
    end
    local out = { Section(nil, main) }
    if #reagent > 0 then out[2] = Section(BagName(REAGENT), reagent) end
    return out
end

local function PerBag(all)
    local out, byBag = {}, {}
    for _, e in ipairs(all) do
        local bag = e.rec.bag
        local sec = byBag[bag]
        if not sec then
            sec = Section(BagName(bag), {})
            byBag[bag] = sec
            out[#out + 1] = sec
        end
        sec.entries[#sec.entries + 1] = e
    end
    return out
end

-- categories view (shared with the bank: opts.bank, opts.compactEmpty, opts.merge)
function B:CategorySections(all, opts)
    local db = B.DB()
    opts = opts or {}
    local groups = {}
    local ctx = { bank = opts.bank }
    for _, e in ipairs(all) do
        local key = C:Classify(e.rec, ctx)
        local g = groups[key]
        if not g then
            g = {}
            groups[key] = g
        end
        g[#g + 1] = e
    end
    local out = {}
    for _, key in ipairs(C:Order()) do
        local g = groups[key]
        if g and #g > 0 and (key == "misc" or key == "empty" or C:IsEnabled(key)) then
            if key == "empty" then
                if opts.compactEmpty then
                    -- one tile per kind of slot (regular / reagent bag), with the count
                    local tiles, firstOf, count = {}, {}, {}
                    local reagentTile = B.DB().reagentTile ~= false or opts.bank
                    for _, e in ipairs(g) do
                        local kind = B.IsReagentSlotBag(e.rec.bag) and "r" or "n"
                        -- WoW Forever: free slots of quivers / ammo / soul / profession bags apart
                        if kind == "n" and GUI.isForever and B.IsSpecialBag(e.rec.bag) then kind = "s" end
                        e.__kind = kind
                        count[kind] = (count[kind] or 0) + 1
                        if not firstOf[kind] and (kind ~= "r" or reagentTile) then
                            firstOf[kind] = e
                            tiles[#tiles + 1] = e
                        end
                    end
                    for _, e in ipairs(tiles) do
                        local kind = e.__kind
                        e.free = count[kind]
                        e.freeKind = (kind == "r" and "reagent") or (kind == "s" and "special") or (opts.bank and "bank" or "bags")
                    end
                    for _, e in ipairs(g) do e.__kind = nil end
                    g = tiles
                end
            else
                local recs = {}
                for i, e in ipairs(g) do
                    recs[i] = e.rec
                    e.rec.__e = e
                end
                C:Sort(recs, db.sortMode)
                local sorted = {}
                for i, r in ipairs(recs) do
                    sorted[i] = r.__e
                    r.__e = nil
                end
                g = sorted
                if opts.merge then
                    local first, merged = {}, {}
                    for _, e in ipairs(g) do
                        local r = e.rec
                        local s = r.static
                        local mergeable = r.itemID and not (s and s.isGear) and (s and (s.maxStack or 1) > 1)
                        if mergeable then
                            local f = first[r.itemID]
                            if f then
                                f.ctx = f.ctx or {}
                                f.ctx.count = (f.ctx.count or f.rec.count or 1) + (r.count or 1)
                            else
                                first[r.itemID] = e
                                e.ctx = nil
                                merged[#merged + 1] = e
                            end
                        else
                            e.ctx = nil
                            merged[#merged + 1] = e
                        end
                    end
                    g = merged
                end
            end
            out[#out + 1] = Section(C:Label(key), g)
        end
    end
    return out
end

-- glyph as text markup, tinted (r, g, b 0-1)
function B.GlyphMarkup(name, size, r, g, b)
    size = size or 13
    return ("|T%s:%d:%d:0:0:64:64:0:64:0:64:%d:%d:%d|t"):format(B.Glyph(name), size, size,
        math.floor((r or 1) * 255), math.floor((g or 1) * 255), math.floor((b or 1) * 255))
end

local function FreeCounts()
    local free, total, rfree, rtotal = 0, 0, 0, 0
    local anyReagent = false
    for _, bag in ipairs(B.INVENTORY) do
        local n = D:NumSlots(bag)
        local f = D:FreeSlots(bag)
        -- (WoW Forever: reagent bags and special bags - quiver, ammo, soul, profession - count apart)
        if B.IsReagentSlotBag(bag) or (GUI.isForever and n > 0 and B.IsSpecialBag(bag)) then
            rtotal, rfree = rtotal + n, rfree + f
            if n > 0 and B.IsReagentSlotBag(bag) then anyReagent = true end
        else
            total, free = total + n, free + f
        end
    end
    return free, total, rfree, rtotal, anyReagent
end

function B.FreeFormat(fr, to)
    local fmt = B.DB().freeFormat
    if fmt == "used_total" then return ("%d/%d"):format(to - fr, to) end
    if fmt == "free" then return tostring(fr) end
    return ("%d/%d"):format(fr, to)
end

local function FreeText()
    local mode = B.DB().footerFree or "bags"
    if mode == "off" then return "" end
    local free, total, rfree, rtotal, anyReagent = FreeCounts()
    local r, g, b = B:FreeColor(free)
    local txt = B.GlyphMarkup("bag", 13, r, g, b) .. " " .. B.Hex(r, g, b) .. B.FreeFormat(free, total) .. "|r"
    if rtotal > 0 and mode == "both" then
        local dr, dg, db_ = T:Color("textDim")
        txt = txt .. "   " .. B.GlyphMarkup((anyReagent or not GUI.isForever) and "reagent" or "bag", 13, dr, dg, db_) .. " " .. B.Hex(dr, dg, db_) .. B.FreeFormat(rfree, rtotal) .. "|r"
    end
    return txt
end

local function FreeTip(_, tt)
    local free, total, rfree, rtotal, anyReagent = FreeCounts()
    local used = B.DB().freeFormat == "used_total"
    tt:AddLine(used and "Used / total slots" or "Free / total slots", 1, 1, 1)
    local r, g, b = B:FreeColor(free)
    tt:AddDoubleLine(B.GlyphMarkup("bag", 13, r, g, b) .. " Bags", B.FreeFormat(free, total), r, g, b, 1, 1, 1)
    if rtotal > 0 then
        local dr, dg, db_ = T:Color("textDim")
        local glyph = (anyReagent or not GUI.isForever) and "reagent" or "bag"
        local label = (not GUI.isForever and " Reagent bag") or (anyReagent and " Reagent & special bags") or " Special bags"
        tt:AddDoubleLine(B.GlyphMarkup(glyph, 13, dr, dg, db_) .. label, B.FreeFormat(rfree, rtotal),
            dr, dg, db_, 1, 1, 1)
    end
end

-------------------------------------------------------------------------------
-- Junk selling (marked + grey items, never set / refundable items)
--   B:SellJunk()        footer button: "No junk to sell." when nothing to do
--   B:SellJunk(true)    automatic (Quality of Life "Sell junk" on
--                       MERCHANT_SHOW): silent when nothing to do; waits up
--                       to half a second for Blizzard's merchant window. Works
--                       without the bag window ever being opened (the bags
--                       are scanned fresh).
-------------------------------------------------------------------------------
local selling
local MERCHANT_WAIT = 10        -- retries (0.05 s apart) of an automatic call waiting for the merchant window

-- other modules: sell through the Bags junk marks only while the module runs
function B:HandlesJunk()
    return self:IsEnabled() and not self.conflict and true or false
end

function B:SellJunk(silent, tries)
    if selling or InCombatLockdown() then return end
    local mf = rawget(_G, "MerchantFrame")
    if not (mf and mf:IsShown()) then
        -- MERCHANT_SHOW may reach the caller before Blizzard shows its window
        tries = tries or 0
        if silent and mf and tries < MERCHANT_WAIT then
            C_Timer.After(0.05, function() B:SellJunk(true, tries + 1) end)
        end
        return
    end
    local list = D:JunkSlots()
    if #list == 0 then
        if not silent then self:Print("No junk to sell.") end
        return
    end
    selling = { i = 0, n = 0, money = 0, list = list }
    local function Step()
        local st = selling
        if not st then return end
        st.i = st.i + 1
        local e = st.list[st.i]
        if not e or not mf:IsShown() or InCombatLockdown() or CursorHasItem() then
            if st.n > 0 then
                self:Print(("Sold %d junk item%s for %s."):format(st.n, st.n == 1 and "" or "s", B.Money(st.money)))
            end
            selling = nil
            return
        end
        local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
        if info and info.itemID == e.itemID and not info.isLocked then
            local s = D:Static(info.hyperlink, info.itemID)
            st.money = st.money + ((s and s.sellPrice) or 0) * (B.Safe(info.stackCount) or 1)
            st.n = st.n + 1
            C_Container.UseContainerItem(e.bag, e.slot)
        end
        C_Timer.After(0.12, Step)
    end
    Step()
end

-------------------------------------------------------------------------------
-- Bag bar
-------------------------------------------------------------------------------
local BAR_SIZE = 26

local function InvID(bag)
    if bag == B.BACKPACK then return nil end
    local ok, id = pcall(C_Container.ContainerIDToInventoryID, bag)
    return ok and id or nil
end

local function SortFlag()
    return Enum and Enum.BagSlotFlags and Enum.BagSlotFlags.DisableAutoSort
end

local function IgnoredInCleanup(bag)
    if bag == B.BACKPACK then
        return C_Container.GetBackpackAutosortDisabled and C_Container.GetBackpackAutosortDisabled() or false
    end
    local flag = SortFlag()
    if not (flag and C_Container.GetBagSlotFlag) then return false end
    local ok, v = pcall(C_Container.GetBagSlotFlag, bag, flag)
    return ok and v or false
end

local function SetIgnoredInCleanup(bag, on)
    if bag == B.BACKPACK then
        if C_Container.SetBackpackAutosortDisabled then C_Container.SetBackpackAutosortDisabled(on) end
        return
    end
    local flag = SortFlag()
    if flag and C_Container.SetBagSlotFlag then pcall(C_Container.SetBagSlotFlag, bag, flag, on) end
end

local function HighlightBag(win, bag)
    win.highlightBag = bag
    for w in pairs(win.placed) do
        w.holder:SetAlpha((bag == nil or w.bag == bag) and 1 or 0.25)
    end
end

local function BagButton(win, bag)
    local b = CreateFrame("Button", nil, win.bar)
    b:SetSize(BAR_SIZE, BAR_SIZE)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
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
    local count = b:CreateFontString(nil, "OVERLAY")
    count:SetFontObject(GameFontHighlightSmall)   -- a font before any SetText
    count:SetPoint("BOTTOMRIGHT", -1, 1)
    local btn = { frame = b, icon = icon, count = count, bag = bag }

    function btn:Update()
        local id = InvID(bag)
        local tex = bag == B.BACKPACK and 130716 or (id and GetInventoryItemTexture("player", id))
        icon:SetTexture(tex or 136511)
        icon:SetDesaturated(not tex)
        icon:SetAlpha(tex and 1 or 0.4)
        B.ApplyFont(count, { font = "", outline = "OUTLINE", size = 10 }, "OUTLINE")
        local n = D:NumSlots(bag)
        count:SetText(n > 0 and tostring(D:FreeSlots(bag)) or "")
        local r, g, bl, a = T:Color("panelLight")
        GUI:SetBackdropColor(b, r, g, bl, a)
        if IgnoredInCleanup(bag) and n > 0 then
            GUI:SetBorderColor(b, 0.9, 0.3, 0.3, 1)
        else
            GUI:SetBorderColor(b, T:Color("border"))
        end
    end

    local function Drop()
        local id = InvID(bag)
        if id and not InCombatLockdown() then PutItemInBag(id) end
    end
    b:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then
            if MenuUtil and MenuUtil.CreateContextMenu then
                MenuUtil.CreateContextMenu(self, function(_, root)
                    root:CreateTitle(BagName(bag))
                    root:CreateCheckbox(BAG_FILTER_IGNORE or "Ignore in clean up",
                        function() return IgnoredInCleanup(bag) end,
                        function() SetIgnoredInCleanup(bag, not IgnoredInCleanup(bag)); btn:Update() end)
                end)
            end
            return
        end
        if CursorHasItem() then
            Drop()
        elseif bag ~= B.BACKPACK then
            local id = InvID(bag)
            if id and not InCombatLockdown() then PickupBagFromSlot(id) end
        end
    end)
    b:SetScript("OnReceiveDrag", Drop)
    b:SetScript("OnDragStart", function()
        local id = InvID(bag)
        if id and bag ~= B.BACKPACK and not InCombatLockdown() then PickupBagFromSlot(id) end
    end)
    b:SetScript("OnEnter", function(self)
        HighlightBag(win, bag)
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        local id = InvID(bag)
        if id and GetInventoryItemTexture("player", id) then
            GameTooltip:SetInventoryItem("player", id)
        else
            GameTooltip:AddLine(BagName(bag), 1, 1, 1)
        end
        local n = D:NumSlots(bag)
        if n > 0 then
            GameTooltip:AddLine(("%d / %d free"):format(D:FreeSlots(bag), n), 0.75, 0.77, 0.8)
        end
        if IgnoredInCleanup(bag) then GameTooltip:AddLine(BAG_FILTER_IGNORE or "Ignored in clean up", 0.9, 0.3, 0.3) end
        GameTooltip:AddLine("Drag a bag here to equip it. Right-click: options.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function()
        HighlightBag(win, nil)
        GameTooltip_Hide()
    end)
    return btn
end

local function UpdateBagBar(win)
    local db = B.DB()
    local bar = win.bar
    if not db.showBagBar then
        bar:Hide()
        if win.barToggle then win.barToggle:SetActive(false) end
        return
    end
    if win.barToggle then win.barToggle:SetActive(true) end
    win.bagButtons = win.bagButtons or {}
    local x = 8
    for i, bag in ipairs(B.INVENTORY) do
        local btn = win.bagButtons[i]
        if not btn then
            btn = BagButton(win, bag)
            win.bagButtons[i] = btn
        end
        btn.frame:ClearAllPoints()
        btn.frame:SetPoint("LEFT", bar, "LEFT", x, 0)
        btn:Update()
        x = x + BAR_SIZE + 4
    end
    bar:SetHeight(BAR_SIZE + 8)
    bar:Show()
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
function B:CreateInventory()
    local win
    win = self:NewWindow({
        key = "Bags", name = "GravityUIBags", title = "Bags", moverLabel = "Bags",
        mover = { "BOTTOMRIGHT", "BOTTOMRIGHT", -60, 110 },
        settings = function() return B.DB() end,
        freeText = FreeText,
        freeTip = FreeTip,
        preClick = function(w, mouse)
            if mouse == "RightButton" and B.Bank and B.Bank.RouteDeposit then B.Bank:RouteDeposit(w) end
        end,
        collect = function(self)
            local db = B.DB()
            UpdateBagBar(self)
            local all = Entries(self, B.INVENTORY)
            local view = db.view
            local sections
            if view == "onebag" then
                sections = OneBag(db, all)
            elseif view == "perbag" then
                sections = PerBag(all)
            else
                sections = B:CategorySections(all, {
                    compactEmpty = db.compactEmpty,
                    merge = db.mergeStacks and not B:ItemPanelOpen(),
                })
            end
            -- junk at a merchant: sell button
            local junk = 0
            if B.atMerchant then
                for _, e in ipairs(all) do
                    if e.rec.junk and not e.rec.noValue then junk = junk + 1 end
                end
            end
            self.sellButton:SetShown(junk > 0)
            return sections
        end,
        afterRefresh = function(self)
            if self.markMode then self:SetMarkMode(true) end
            if self.highlightBag then HighlightBag(self, self.highlightBag) end
        end,
        onHide = function(self)
            B.openedBy = nil
            if self.markMode then
                self:SetMarkMode(false)
                if self.junkButton then self.junkButton:SetActive(false) end
            end
            B:ClearSearch()
            if B.DB().clearNewOnClose and C_NewItems and C_NewItems.ClearAll then C_NewItems.ClearAll() end
            -- the session's own "new" marks end with the window (see Data.lua)
            if D.ClearSeenNew then D:ClearSeenNew() end
            HighlightBag(self, nil)
        end,
    })

    -- header buttons (right to left)
    win:AddHeaderButton("gear", "Bag settings", "Opens the Bags page of the GravityUI options.",
        function()
            if GUI.Options and GUI.Options.Open then GUI.Options:Open("bags") end
        end)
    win:AddHeaderButton("sort", BAG_CLEANUP_BAGS or "Clean Up Bags",
        "Blizzard's clean up (physical sort). The category view always sorts visually on top.",
        function()
            if InCombatLockdown() then return end
            local db = B.DB()
            if C_Container.GetSortBagsRightToLeft and C_Container.SetSortBagsRightToLeft then
                if (C_Container.GetSortBagsRightToLeft() and true or false) ~= (db.reverseSort and true or false) then
                    C_Container.SetSortBagsRightToLeft(db.reverseSort and true or false)
                end
            end
            PlaySound(SOUNDKIT and SOUNDKIT.UI_BAG_SORTING_01 or 73271)
            C_Container.SortBags()
        end)
    win.viewButton = win:AddHeaderButton("view", "View",
        function()
            return ("Current: %s. Click: next view, right-click: previous."):format(VIEW_LABEL[B.DB().view] or "?")
        end,
        function(_, mouse)
            local db = B.DB()
            local idx = 1
            for i, v in ipairs(VIEWS) do if v == db.view then idx = i end end
            idx = idx + ((mouse == "RightButton") and -1 or 1)
            if idx < 1 then idx = #VIEWS elseif idx > #VIEWS then idx = 1 end
            B:Set("view", VIEWS[idx], "items")
            GUI:NotifySettingsChanged()
        end)
    win.barToggle = win:AddHeaderButton("bag", "Bag bar", "Shows the equipped bags: drag bags to equip or swap, hover to see their items.",
        function()
            local db = B.DB()
            db.showBagBar = not db.showBagBar
            B:Refresh("layout", 0)
            GUI:NotifySettingsChanged()
        end)
    win.junkButton = win:AddHeaderButton("junk", "Mark junk",
        "Click items to mark or unmark them as junk (account-wide). Gray items can be unmarked. \"Sell junk\" at a merchant sells all of them.",
        function(btn)
            local on = not win.markMode
            win:SetMarkMode(on)
            win.junkButton:SetActive(on)
            if not on then B:Refresh("items", 0) end
        end)
    win.sellButton = win:AddFooterButton("Sell junk", function() B:SellJunk() end, 78)
    win.freeText:SetJustifyH("RIGHT")
    B.Tip(win.sellButton, "Sell junk", "Sells gray items and items you marked as junk (not: items of equipment sets, refundable items). Unmarked gray items are kept.")

    -- built a few slots per frame (no hitch after login); stops in combat,
    -- the rest is built on first open as before
    local PREWARM_PER_FRAME = 12
    function win:Prewarm()
        if self.prewarming then return end
        local list = {}
        for _, bag in ipairs(B.INVENTORY) do
            for slot = 1, B.Data:NumSlots(bag) do list[#list + 1] = { bag, slot } end
        end
        local i = 0
        self.prewarming = true
        local driver = self.prewarmDriver or CreateFrame("Frame")
        self.prewarmDriver = driver
        driver:SetScript("OnUpdate", function(f)
            if InCombatLockdown() then
                f:SetScript("OnUpdate", nil)
                win.prewarming = false
                return
            end
            for _ = 1, PREWARM_PER_FRAME do
                i = i + 1
                local e = list[i]
                if not e then
                    f:SetScript("OnUpdate", nil)
                    win.prewarming = false
                    return
                end
                win:Widget(e[1], e[2], true)
            end
        end)
    end
    return win
end
