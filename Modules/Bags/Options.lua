-------------------------------------------------------------------------------
-- GravityUI - Options: Bags
-- Tabs: General | Layout | Items | Categories | Bank
-- Getters resolve the profile lazily (profile switches / section resets keep
-- working); every setter applies live. The Layout / Bank builders are also
-- the Edit Mode tabs of the two windows.
-------------------------------------------------------------------------------
local _, GUI = ...
local B = GUI:GetModule("Bags")
if not B then return end

local W, T = GUI.Widgets, GUI.Theme
local C = B.Categories

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local VIEW_ITEMS = Items({ { "categories", "Categories" }, { "onebag", "One bag (slot order)" }, { "perbag", "Per bag" } })
local FREE_ITEMS = Items({ { "free_total", "Free / total" }, { "used_total", "Used / total" }, { "free", "Free only" } })
local ILVL_COLOR = Items({ { "quality", "Item quality" }, { "white", "White" }, { "custom", "Custom color" } })
local ILVL_POS = Items({ { "TOPLEFT", "Top left" }, { "TOP", "Top" }, { "TOPRIGHT", "Top right" },
                         { "BOTTOMLEFT", "Bottom left" }, { "BOTTOM", "Bottom" }, { "CENTER", "Center" } })
local QUALITY_ITEMS = Items({ { 0, "Poor and better" }, { 1, "Common and better" }, { 2, "Uncommon and better" },
                              { 3, "Rare and better" }, { 4, "Epic and better" }, { 99, "Never" } })
local BANK_VIEW = Items({ { "grid", "Slot order (tabs as blocks)" }, { "categories", "Categories" } })

-------------------------------------------------------------------------------
-- Getters / setters
-------------------------------------------------------------------------------
local function DB() return B.DB() end
local function BankDB() return B.DB().bank end

local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k, kind) return function(v) ref()[k] = v; B:Refresh(kind or "all", 0) end end
local function CGet(ref, k)
    return function()
        local c = ref()[k] or { 1, 1, 1, 1 }
        return c[1], c[2], c[3], c[4] or 1
    end
end
local function CSet(ref, k, kind)
    return function(r, g, b, a) ref()[k] = { r, g, b, a }; B:Refresh(kind or "style", 0) end
end

local function Dep(ctrl, fn)
    local base = ctrl.Refresh
    function ctrl:Refresh()
        if base then base(self) end
        W:SetEnabled(self, fn() and true or false)
    end
    ctrl:Refresh()
    return ctrl
end

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

local function FontRows(S, ref, k, kind)
    local f = function() return ref()[k] end
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(f, "font"), Set(f, "font", kind or "style"),
        "\"Global font\" uses the GravityUI theme font.")
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(f, "outline"), Set(f, "outline", kind or "style"))
    S:Slider("Size", 7, 20, 1, Get(f, "size"), Set(f, "size", kind or "style"))
end

local function Header(L)
    if not B:IsEnabled() then
        L:Text("|cffff5555The Bags module is disabled.|r Use the power button next to \"Bags\" in the sidebar.")
    elseif B.conflict then
        L:Text(("|cffffaa00%s is loaded:|r it handles the bags, so this module stays inactive."):format(B.conflict))
    elseif B.padStandDown then
        L:Text("|cffffaa00Gamepad interface style:|r Blizzard's bags and bank stay in use (D-pad navigation). "
            .. "Switch the interface style and /reload to use this module.")
    end
end

local function Tab(...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        Header(L)
        for _, fn in ipairs(parts) do fn(L) end
        return L
    end
end

local O = {}
B.OptionBuilders = O

-------------------------------------------------------------------------------
-- General
-------------------------------------------------------------------------------
function O.General(L)
    local S = L:Section("Bag Window")
    S:Dropdown("View", VIEW_ITEMS, Get(DB, "view"), Set(DB, "view", "items"),
        "Categories: items grouped by type. One bag: all slots in bag order. Per bag: one block per equipped bag. "
        .. "Also switchable with the view button in the window.")
    S:Dropdown("Order inside categories", C.SORTS, Get(DB, "sortMode"), Set(DB, "sortMode", "items"),
        "Visual only - items stay where they are. The broom button runs Blizzard's clean up (physical sort).")
    S:Toggle("Show gold", Get(DB, "showMoney"), Set(DB, "showMoney", "layout"),
        GUI.isForever and "Hover the gold for every character's gold (class colors, sorted) and the total."
        or "Hover the gold for every character's gold (class colors, sorted), the Warband bank and the total.")
    S:Dropdown("Gold symbol", B.MONEY_SYMBOLS, Get(DB, "moneySymbol"), Set(DB, "moneySymbol", "layout"))
    S:Toggle("Silver and copper", Get(DB, "moneyCoins"), Set(DB, "moneyCoins", "layout"),
        "Footer: silver and copper after the gold. The tooltip always shows whole gold.")
    S:Toggle("Show tracked currencies", Get(DB, "showCurrencies"), Set(DB, "showCurrencies", "layout"),
        "The currencies you track in Blizzard's currency tab (\"Show on backpack\").")
    S:Toggle("Show bag bar", Get(DB, "showBagBar"), Set(DB, "showBagBar", "layout"),
        "Equipped bags below the title: drag bags to equip or swap them, hover to see their items, right-click: ignore in clean up.")
    S:Toggle("Lock window", Get(DB, "locked"), Set(DB, "locked", "layout"),
        "The window can't be dragged by its title any more. Edit Mode still moves it.")

    S = L:Section("Behavior")
    S:Toggle("Merge stacks", Get(DB, "mergeStacks"), Set(DB, "mergeStacks", "items"),
        "Categories view: one icon per item with the summed count (not gear). Paused while a merchant, mailbox, bank, "
        .. "trade or the auction house is open, so every real stack stays clickable.")
    S:Toggle("Free slots as one tile", Get(DB, "compactEmpty"), Set(DB, "compactEmpty", "items"),
        GUI.isForever and "Categories view: the free slots show as one tile with a counter (one more for quivers, ammo "
            .. "pouches, soul and profession bags). Drop items on it."
        or "Categories view: the free slots show as one tile with a counter (one more for the reagent bag). Drop items on it.")
    if not GUI.isForever then   -- (WoW Forever: no reagent bag)
        S:Toggle("Reagent bag as own block", Get(DB, "separateReagent"), Set(DB, "separateReagent", "items"),
            "One bag view: the reagent bag gets its own block below the other bags.")
    end
    S:Toggle("Clean up fills from the last bag", Get(DB, "reverseSort"), Set(DB, "reverseSort"),
        "Sets Blizzard's \"clean up right to left\" option before every clean up started from this window.")
    S:Toggle("Clear new items on close", Get(DB, "clearNewOnClose"), Set(DB, "clearNewOnClose"),
        "Blizzard's \"new item\" glow and the New Items category end when the bags close.")

    S = L:Section("Open & Close")
    local ao = function() return DB().autoOpen end
    for _, e in ipairs(B.AUTO_OPEN) do
        S:Toggle(e.label, Get(ao, e.key), Set(ao, e.key, "items"),
            ("Opens the bags together with the %s."):format(e.label:lower()))
    end
    S:Toggle("Close again with that window", Get(DB, "autoClose"), Set(DB, "autoClose"),
        "Bags opened by a merchant, mailbox, bank ... close when that window closes. Bags you opened yourself stay open.")
    S:Toggle("Open with the character window", Get(DB, "openWithCharacter"), function(v)
        DB().openWithCharacter = v
        B:UpdateCharacterHook()
    end)
    Note(S, "The bag key (B), the bag buttons of the menu bar and Blizzard's open / close calls all toggle this window.")

    S = L:Section("Junk")
    local q = GUI.db.profile.qol
    local qolSells = GUI:GetModule("QualityOfLife") and GUI:GetModule("QualityOfLife"):IsEnabled() and type(q) == "table" and q.sellJunk
    Note(S, "Grey items count as junk. Use the coin button in the window to mark more items as junk or to unmark grey ones "
        .. "(account-wide). At a merchant the \"Sell junk\" button sells all of them, never items of equipment sets or "
        .. "refundable items." .. (qolSells and "\n|cffffd100Quality of Life sells grey items automatically|r at every "
        .. "merchant; the button here sells what is left, including your marked items." or ""))
    S:Toggle("Coin icon on junk", Get(DB, "junkCoin"), Set(DB, "junkCoin", "items"))
    S:Toggle("Grey out junk", Get(DB, "junkDesaturate"), Set(DB, "junkDesaturate", "items"))
    S:Button(nil, "Clear junk marks", function()
        wipe(B.G().junk)
        wipe(B.G().notJunk)
        B:Refresh("items", 0)
    end, "danger", "Forgets every item you marked or unmarked as junk.")
end

-------------------------------------------------------------------------------
-- Free slots (General tab + Edit Mode)
-------------------------------------------------------------------------------
local FOOTER_FREE = Items({ { "bags", "Bags only" }, { "both", GUI.isForever and "Bags and special bags" or "Bags and reagents" },
                            { "off", "Off" } })
local FREE_COLOR = Items({ { "accent", "Accent color" }, { "custom", "Own color" } })

function O.Free(L)
    local S = L:Section("Free Slots")
    S:Dropdown("Free slots in footer", FOOTER_FREE, Get(DB, "footerFree"), Set(DB, "footerFree", "layout"),
        GUI.isForever and "The counter at the bottom right. Its tooltip always lists bags and special bags (quivers, "
            .. "ammo pouches, soul and profession bags)."
        or "The counter at the bottom right. Its tooltip always lists bags and reagent bag.")
    S:Dropdown("Slot counter", FREE_ITEMS, Get(DB, "freeFormat"), Set(DB, "freeFormat", "layout"))
    if not GUI.isForever then   -- (WoW Forever: special bags always get their own tile)
        S:Toggle("Reagent free slots tile", Get(DB, "reagentTile"), Set(DB, "reagentTile", "items"),
            "Categories view: a second tile for the free reagent bag slots (shown dim).")
    end
    S:Dropdown("Free slots color", FREE_COLOR, Get(DB, "freeColorMode"), Set(DB, "freeColorMode", "items"),
        "Color of the free bag slots (tile and footer). Reagent slots stay dim.")
    Dep(S:Color("Own color", CGet(DB, "freeColor"), CSet(DB, "freeColor", "items")),
        function() return DB().freeColorMode == "custom" end)
    S:Toggle("Warning colors", Get(DB, "freeWarn"), Set(DB, "freeWarn", "items"),
        "Yellow / red when only a few bag slots are free.")
    local warn = Get(DB, "freeWarn")
    Dep(S:Slider("Yellow below", 1, 40, 1, Get(DB, "freeWarnYellow"), Set(DB, "freeWarnYellow", "items"),
        "Free bag slots below this number turn yellow."), warn)
    Dep(S:Slider("Red below", 1, 40, 1, Get(DB, "freeWarnRed"), Set(DB, "freeWarnRed", "items"),
        "Free bag slots below this number turn red."), warn)
end

-------------------------------------------------------------------------------
-- Layout (also Edit Mode tab of the bag window)
-------------------------------------------------------------------------------
function O.Layout(L)
    local S = L:Section("Size")
    S:Slider("Columns", 6, 30, 1, Get(DB, "columns"), Set(DB, "columns", "layout"))
    S:Slider("Icon size", 24, 56, 1, Get(DB, "iconSize"), Set(DB, "iconSize", "layout"))
    S:Slider("Spacing", 0, 12, 1, Get(DB, "spacing"), Set(DB, "spacing", "layout"))
    S:Slider("Padding", 4, 20, 1, Get(DB, "padding"), Set(DB, "padding", "layout"))
    S:Slider("Scale", 0.5, 1.5, 0.05, Get(DB, "scale"), Set(DB, "scale", "layout"), nil, "%.2f")
    S:Slider("Max. height (% of screen)", 40, 100, 5, Get(DB, "maxHeight"), Set(DB, "maxHeight", "layout"),
        "Taller content scrolls.", "%d%%")
    S:Toggle("Small categories side by side", Get(DB, "flow"), Set(DB, "flow", "layout"),
        "Categories with few items share a row. Off: every category starts in a new row.")
end

function O.Look(L)
    local S = L:Section("Colors")
    S:Toggle("Theme colors", Get(DB, "useThemeColors"), Set(DB, "useThemeColors", "style"),
        "Background and border follow Global Settings > Theme. Off: your own colors below.")
    local custom = function() return not DB().useThemeColors end
    Dep(S:Color("Background", CGet(DB, "bgColor"), CSet(DB, "bgColor"), true), custom)
    Dep(S:Color("Border", CGet(DB, "borderColor"), CSet(DB, "borderColor"), true), custom)
    S:Color("Empty slot", CGet(DB, "slotColor"), CSet(DB, "slotColor"), true)
    S:Toggle("Category titles in accent color", Get(DB, "titleAccent"), Set(DB, "titleAccent", "style"))

    S = L:Section("Title & Category Text")
    FontRows(S, DB, "titleFont", "style")
end

-------------------------------------------------------------------------------
-- Items
-------------------------------------------------------------------------------
function O.Items(L)
    local S = L:Section("Item Level & Text")
    S:Toggle("Item level on gear", Get(DB, "showItemLevel"), Set(DB, "showItemLevel", "items"))
    local il = Get(DB, "showItemLevel")
    Dep(S:Dropdown("Item level color", ILVL_COLOR, Get(DB, "ilvlColor"), Set(DB, "ilvlColor", "items")), il)
    Dep(S:Color("Custom color", CGet(DB, "ilvlCustom"), CSet(DB, "ilvlCustom", "items")),
        function() return DB().showItemLevel and DB().ilvlColor == "custom" end)
    Dep(S:Dropdown("Item level position", ILVL_POS, Get(DB, "ilvlPos"), Set(DB, "ilvlPos", "style")), il)
    S:Toggle("BoE / WuE on unbound gear", Get(DB, "showBindText"), Set(DB, "showBindText", "items"),
        "BoE = bind on equip, WuE = Warbound until equipped, BoU = bind on use.")
    if not GUI.isForever then   -- (WoW Forever: no keystones)
        S:Toggle("Keystone level", Get(DB, "showKeystone"), Set(DB, "showKeystone", "items"))
    end

    S = L:Section("Markers")
    S:Toggle("Quality border", Get(DB, "qualityBorder"), Set(DB, "qualityBorder", "items"))
    Dep(S:Dropdown("Border for", QUALITY_ITEMS, Get(DB, "borderMinQuality"), Set(DB, "borderMinQuality", "items")),
        Get(DB, "qualityBorder"))
    S:Toggle("New item glow", Get(DB, "newGlow"), Set(DB, "newGlow", "items"), "Blizzard's glow on items you just got.")
    S:Toggle("Upgrade arrow", Get(DB, "upgradeArrow"), Set(DB, "upgradeArrow", "items"),
        "Pawn decides when Pawn is loaded. Otherwise: higher item level than the equipped item of that slot "
        .. "(armor of your armor type only, weapons only against the same weapon type).")
    S:Slider("Icon zoom", 0, 0.2, 0.01, Get(DB, "iconZoom"), Set(DB, "iconZoom", "style"), nil, "%.2f")

    S = L:Section("Stack Count Text")
    FontRows(S, DB, "countFont", "style")
    S = L:Section("Item Level Text")
    FontRows(S, DB, "ilvlFont", "style")
end

-------------------------------------------------------------------------------
-- Categories (rebuilt when the list changes)
-------------------------------------------------------------------------------
local function SmallButton(parent, text, fn, variant)
    local b = W:Button(parent, text, 52, 20, fn, variant)
    return b
end

local function CategoryRow(parent, width, key, D)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 26)
    local label = C:Label(key)
    if not C:IsBuiltin(key) then label = label .. "  |cff808080(custom)|r" end
    local fixed = C.BUILTIN[key] and C.BUILTIN[key].fixed
    local tg
    if fixed then
        tg = W:Label(f, label .. "  |cff808080(always)|r", 12, "text", width - 140)
        tg:SetPoint("LEFT", 0, 0)
    else
        tg = W:Toggle(f, label, function() return C:IsEnabled(key) end, function(v)
            C:SetEnabled(key, v)
            B:Refresh("items", 0)
        end)
        tg:SetPoint("LEFT", 0, 0)
    end
    local down = SmallButton(f, "Down", function() if C:Move(key, 1) then B:Refresh("items", 0) D:Later() end end)
    down:SetPoint("RIGHT", 0, 0)
    local up = SmallButton(f, "Up", function() if C:Move(key, -1) then B:Refresh("items", 0) D:Later() end end)
    up:SetPoint("RIGHT", down, "LEFT", -4, 0)
    function f:Refresh() if tg.Refresh then tg:Refresh() end end
    f.layoutHeight = 26
    return f
end

local function CustomBlock(L, cat, D)
    local S = L:Section(cat.name ~= "" and cat.name or "Custom Category")
    S:Edit("Name", function() return cat.name or "" end, function(v)
        cat.name = (v and v ~= "") and v or cat.name
        B:Refresh("items", 0)
        D:Later()
    end)
    S:Edit("Matches", function() return cat.match or "" end, function(v)
        cat.match = v or ""
        B:Refresh("items", 0)
    end, false, "Item IDs and / or parts of item names, separated by commas, e.g. \"flask, phial, 6948\". "
        .. "Custom categories are checked before the built-in ones.")
    S:Button(nil, "Remove category", function()
        StaticPopup_Show("GRAVITYUIV2_CONFIRM", ("Remove the category \"%s\"?"):format(cat.name or ""), nil, {
            fn = function()
                C:RemoveCustom(cat.key)
                B:Refresh("items", 0)
                D:Later()
            end,
        })
    end, "danger")
end

local function BuildCategories(L, D)
    local S = L:Section("Categories")
    if GUI.isForever then
        Note(S, "Every item goes into the first matching enabled category (custom categories first, then: new, ammo "
            .. "& special bags, quest, junk, equipment sets, bind on equip, keys, collectibles, weapons, armor, consumables, "
            .. "gems, trade goods, professions, containers, miscellaneous). Switched off categories hand their items on. "
            .. "The list below sets the display order.")
    else
        Note(S, "Every item goes into the first matching enabled category (custom categories first, then: reagent bag, new, "
            .. "quest, junk, equipment sets, bind on equip, keys, collectibles, weapons, armor, consumables, gems, trade goods, "
            .. "professions, housing, containers, miscellaneous). Switched off categories hand their items on. The list below "
            .. "sets the display order.")
    end
    local width = S:GetWidth() - 28
    for _, key in ipairs(C:Order()) do
        S:Custom(nil, CategoryRow(S, width, key, D), true)
    end
    S:Button(nil, "Reset order", function()
        C:ResetOrder()
        B:Refresh("items", 0)
        D:Later()
    end)

    S = L:Section("Custom Categories")
    S:Edit("Add category", function() return "" end, function(v)
        v = v and v:gsub("^%s+", ""):gsub("%s+$", "") or ""
        if v == "" then return end
        C:AddCustom(v)
        B:Refresh("items", 0)
        D:Later()
    end, false, "Type a name and press Enter. Then set what it matches below.")
    for _, cat in ipairs(C:Custom()) do CustomBlock(L, cat, D) end
end

local function DynamicTab(build)
    return function(content, width)
        local D = {}
        function D:Rebuild()
            if self.page then self.page:Hide() end
            local page = CreateFrame("Frame", nil, content)
            page:SetPoint("TOPLEFT")
            page:SetWidth(width + 16)
            local L = W:Layout(page, width)
            Header(L)
            build(L, self)
            L:CloseSection()
            content:SetHeight(page:GetHeight())
            self.page, self.L = page, L
        end
        function D:Refresh()
            if self.L then self.L:Refresh() end
        end
        function D:Later()
            C_Timer.After(0, function() D:Rebuild() end)
        end
        D:Rebuild()
        return D
    end
end

-------------------------------------------------------------------------------
-- Bank (also Edit Mode tab of the bank window)
-------------------------------------------------------------------------------
function O.Bank(L)
    local S = L:Section("Bank Window")
    S:Dropdown("Display", BANK_VIEW, Get(BankDB, "view"), Set(BankDB, "view", "items"),
        "Slot order: the selected tab, or all tabs as blocks (\"All\" button). Categories: like the bags.")
    S:Toggle("Free slots as one tile", Get(BankDB, "compactEmpty"), Set(BankDB, "compactEmpty", "items"))
    if GUI.isForever then
        Note(S, "Warband bank: " .. GUI.UNSUPPORTED_TEXT .. ".")
    else
        S:Toggle("Right-click deposits into the Warband bank", Get(BankDB, "routeRightClick"), Set(BankDB, "routeRightClick"),
            "Blizzard puts right-clicked bag items into the character bank. While the Warband bank is shown (or the character "
            .. "bank is not available here) they go into a free Warband slot instead - the selected tab first.")
    end
    S:Toggle("Lock window", Get(BankDB, "locked"), Set(BankDB, "locked", "layout"))

    S = L:Section("Size")
    S:Slider("Columns", 6, 30, 1, Get(BankDB, "columns"), Set(BankDB, "columns", "layout"))
    S:Slider("Icon size", 24, 56, 1, Get(BankDB, "iconSize"), Set(BankDB, "iconSize", "layout"))
    S:Slider("Spacing", 0, 12, 1, Get(BankDB, "spacing"), Set(BankDB, "spacing", "layout"))
    S:Slider("Scale", 0.5, 1.5, 0.05, Get(BankDB, "scale"), Set(BankDB, "scale", "layout"), nil, "%.2f")
    S:Slider("Max. height (% of screen)", 40, 100, 5, Get(BankDB, "maxHeight"), Set(BankDB, "maxHeight", "layout"),
        "Taller content scrolls.", "%d%%")
    S:Toggle("Small blocks side by side", Get(BankDB, "flow"), Set(BankDB, "flow", "layout"))
    if GUI.isForever then
        Note(S, "Tabs: the base bank and every bank bag (\"All\" shows them all). Drop a bag on an empty bag slot "
            .. "in the tab row to equip it, drag a tab's bag out to remove it. The + button buys the next bank bag slot "
            .. "through Blizzard's confirmation.")
    else
        Note(S, "Tabs: click to show one, \"All\" shows every tab. Right-click a tab: rename, deposit types. "
            .. "The + button buys the next tab through Blizzard's confirmation.")
    end
end

-------------------------------------------------------------------------------
-- Edit Mode tabs (same builders)
-------------------------------------------------------------------------------
function B.EditTabs(key)
    if key == "Bank" then
        return { { key = "bank", label = "Bank", build = Tab(O.Bank) } }
    end
    return {
        { key = "layout", label = "Layout", build = Tab(O.Layout) },
        { key = "look", label = "Look", build = Tab(O.Look) },
        { key = "free", label = "Free Slots", build = Tab(O.Free) },
    }
end

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
GUI.Options:RegisterPage({
    key = "bags", label = "Bags", order = 65, group = "Modules",
    module = "Bags",
    desc = GUI.isForever and "Combined bag window with categories, search, sorting, bag bar, junk selling and a matching bank."
        or "Combined bag window with categories, search, sorting, bag bar, junk selling and a matching bank (character + Warband).",
    keywords = "bags bag inventory backpack bank warband account reagent categories sort clean up search junk sell "
        .. "item level upgrade bind boe quality border currency gold free slots tabs deposit",
    tabs = {
        { key = "general", label = "General", build = Tab(O.General, O.Free) },
        { key = "layout", label = "Layout", build = Tab(O.Layout, O.Look) },
        { key = "items", label = "Items", build = Tab(O.Items) },
        { key = "categories", label = "Categories", build = DynamicTab(BuildCategories) },
        { key = "bank", label = "Bank", build = Tab(O.Bank) },
    },
})
