-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Bank skin
-- BankFrame (character bank, Warband bank): window, bank type tabs, bank
-- tab buttons (purchased tabs + purchase tab), item slots with quality
-- border, search box, money frame (withdraw / deposit), auto deposit,
-- sort button, purchase / lock prompts and the clean-up confirmation.
-- Skin only, no own bank module.
--
-- With a bag addon loaded (Baganator, Bagnon, AdiBags, ArkInventory,
-- BetterBags) the skin does nothing: those replace the Blizzard bank.
-- The same goes for GravityUI's own Bags module while it is active (it has
-- its own bank window); toggling that module re-applies this skin.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Usable = US.Usable

local pcall, type, ipairs, pairs = pcall, type, ipairs, pairs

local function G(name) return rawget(_G, name) end

local BAG_ADDONS = { "Baganator", "Bagnon", "AdiBags", "ArkInventory", "BetterBags" }
local OWN_BAGS = "GravityUI Bags"

local BankSkin
local done = U.WeakTable()               -- item button -> true (skinned)

local function Conflict()
    local own = GUI:GetModule("Bags")
    if own and own:IsEnabled() and not own.conflict then return OWN_BAGS end
    local A = rawget(_G, "C_AddOns")
    if not (A and A.IsAddOnLoaded) then return nil end
    for _, name in ipairs(BAG_ADDONS) do
        local ok, loaded = pcall(A.IsAddOnLoaded, name)
        if ok and loaded then return name end
    end
end

local function IsButton(f)
    local ok, is = pcall(f.IsObjectType, f, "Button")
    return ok and is
end

local function Each(pool, fn)
    if type(pool) ~= "table" or type(pool.EnumerateActive) ~= "function" then return end
    local ok, iter, state, init = pcall(pool.EnumerateActive, pool)
    if not ok or type(iter) ~= "function" then return end
    for obj in iter, state, init do fn(obj) end
end

-------------------------------------------------------------------------------
-- Item slots
-------------------------------------------------------------------------------
local function Slot(skin, btn, force)
    if not Usable(btn) or (done[btn] and not force) then return end
    done[btn] = true
    if btn.Background then skin:Fade(btn.Background) end         -- slot art (character / warband)
    skin:ItemButton(btn)
    skin:Box(btn, { kind = "track" })                             -- dark empty slot
end

local function Items(skin, panel, force)
    if not Usable(panel) or type(panel.EnumerateValidItems) ~= "function" then return end
    local ok, iter, state, init = pcall(panel.EnumerateValidItems, panel)
    if not ok or type(iter) ~= "function" then return end
    for btn in iter, state, init do Slot(skin, btn, force) end
end

local function OnGenerate(panel)
    if Conflict() then return end
    Items(BankSkin, panel, false)
end

-------------------------------------------------------------------------------
-- Bank tab buttons (pooled)
-------------------------------------------------------------------------------
local function TabState(tab)
    local icon = tab.Icon
    if not Usable(icon) then return end
    local sel = tab.SelectedTexture
    if sel and sel.IsShown and sel:IsShown() then
        BankSkin:IconBorderColor(icon, T:Accent())
    else
        BankSkin:IconBorderColor(icon, T:Color("border"))
    end
end

local function BankTab(skin, tab)
    if not Usable(tab) then return end
    if tab.Border then skin:Fade(tab.Border) end
    if tab.Background then skin:Fade(tab.Background) end
    if tab.SelectedTexture then skin:KeepFaded(tab.SelectedTexture) end
    if Usable(tab.Icon) then skin:Icon(tab.Icon, { parent = tab }) end
    skin:Box(tab, { kind = "track" })
    skin:SecureHook(tab, "RefreshVisuals", TabState, "bank-tab")
    TabState(tab)
end

local function OnBankTabs(panel)
    if Conflict() then return end
    local skin = BankSkin
    Each(panel.bankTabPool, function(tab) skin:Safe(BankTab, skin, tab) end)
    skin:Safe(BankTab, skin, panel.PurchaseTab)
end

-------------------------------------------------------------------------------
-- Panel / window
-------------------------------------------------------------------------------
local function Prompt(skin, p)
    if not Usable(p) then return end
    skin:FadeRegions(p)
    skin:Box(p, { kind = "inset" })
    if Usable(p.PurchaseButton) then skin:Button(p.PurchaseButton) end
end

local function Panel(skin, panel)
    if not Usable(panel) then return end
    skin:FadeNineSlice(panel)
    if Usable(panel.EdgeShadows) then skin:FadeRegions(panel.EdgeShadows) end
    local header = panel.Header
    if Usable(header) and header.Text then skin:Text(header.Text) end

    local mf = panel.MoneyFrame
    if Usable(mf) then
        if Usable(mf.Border) then
            skin:FadeRegions(mf.Border)
            skin:Box(mf.Border, { kind = "inset" })
        end
        for _, b in ipairs({ mf.WithdrawButton, mf.DepositButton }) do
            if Usable(b) then skin:Button(b, { inset = { 1, 0, 1, 0 } }) end
        end
    end
    local ad = panel.AutoDepositFrame
    if Usable(ad) then
        if Usable(ad.DepositButton) then skin:Button(ad.DepositButton) end
        if Usable(ad.IncludeReagentsCheckbox) then skin:CheckBox(ad.IncludeReagentsCheckbox) end
    end
    if Usable(panel.AutoSortButton) then skin:Box(panel.AutoSortButton, { kind = "control", inset = { 1, 1, 1, 1 } }) end
    Prompt(skin, panel.PurchasePrompt)
    Prompt(skin, panel.LockPrompt)

    skin:SecureHook(panel, "RefreshBankTabs", OnBankTabs, "bank-tabs")
    skin:SecureHook(panel, "GenerateItemSlotsForSelectedTab", OnGenerate, "bank-items")
    skin:SecureHook(panel, "GenerateColumnMajorItemSlotsForSelectedTab", OnGenerate, "bank-items-col")
    OnBankTabs(panel)
    Items(skin, panel, true)
end

local function CleanUpPopup(skin)
    local p = G("BankCleanUpConfirmationPopup")
    if not Usable(p) then return end
    if Usable(p.Border) then
        skin:StripFrame(p.Border)
        skin:FadeRegions(p.Border)
    end
    skin:Box(p, { kind = "window", title = false })
    for _, b in ipairs({ p.AcceptButton, p.CancelButton }) do
        if Usable(b) then skin:Button(b) end
    end
    local hide = p.HidePopupCheckbox
    if Usable(hide) and Usable(hide.Checkbox) then skin:CheckBox(hide.Checkbox) end
end

local function Apply(skin)
    if Conflict() then return end
    local bf = G("BankFrame")
    if not Usable(bf) then return end
    skin:StripFrame(bf, { regions = true })
    skin:Box(bf, { kind = "window" })
    local tc = bf.TitleContainer
    local title = (tc and tc.TitleText) or G("BankFrameTitleText")
    if title then skin:Title(title) end
    if Usable(bf.CloseButton) then skin:CloseButton(bf.CloseButton) end

    local ts = bf.TabSystem
    if Usable(ts) then
        local children = { ts:GetChildren() }
        for _, tab in ipairs(children) do
            if Usable(tab) and IsButton(tab) then skin:Tab(tab) end
        end
    end
    local search = bf.BankItemSearchBox or G("BankItemSearchBox")
    if Usable(search) then skin:EditBox(search) end

    skin:Safe(Panel, skin, bf.BankPanel or G("BankPanel"))
    skin:Safe(CleanUpPopup, skin)
end

local function Restore()
    for btn in pairs(done) do done[btn] = nil end
end

BankSkin = US:RegisterSkin({
    key = "bank", label = "Bank", order = 62,
    retailOnly = true,   -- not on WoW Forever (own window layout / no such content)
    desc = "Character and Warband bank: tabs, item slots, money, deposit and prompts.",
    group = "windows",
    default = "gravity",
    apply = Apply,
    restore = Restore,
    options = function(L, _, H)
        local conflict = Conflict()
        if conflict == OWN_BAGS then
            local S = L:Section("Bank")
            H.Note(S, "|cffffaa00GravityUI's Bags module is active:|r it has its own bank window, so this skin stays inactive.")
        elseif conflict then
            local S = L:Section("Bank")
            H.Note(S, ("|cffffaa00%s is loaded:|r it replaces the Blizzard bank, so this skin stays inactive."):format(conflict))
        end
    end,
    note = "Inactive while GravityUI's Bags module, Baganator, Bagnon, AdiBags, ArkInventory or BetterBags handles the bank. "
        .. "The tab settings popup (icon picker) keeps Blizzard's look.",
})

-- GravityUI Bags switched on / off live: style the Blizzard bank it handed back
GUI:On("BAGS_MODULE_CHANGED", BankSkin, function()
    if BankSkin:IsActive() then US:Call(BankSkin, "apply") end
end)
