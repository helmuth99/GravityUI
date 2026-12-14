-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Guild Bank skin
-- GuildBankFrame (Blizzard_GuildBankUI, load on demand): window (the guild
-- tabard emblem on top stays, its gold frame goes), 7 columns x 14 item
-- slots, bank tabs on the right (cropped icons, accent border when selected
-- or hovered), bottom tabs (Guild Bank / Log / Money Log / Info), search,
-- Withdraw / Deposit, money line, log / money log / info views, the tab
-- purchase view and the tab settings popup (the icon grid keeps Blizzard's
-- look). Item buttons keep all of Blizzard's scripts; the kit re-crops icons.
--
-- Inactive while an addon replaces the guild bank window (Baganator,
-- ArkInventory, Bagnon_GuildBank).
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local T = GUI.Theme
local Usable = US.Usable

local pcall, type, ipairs = pcall, type, ipairs

local function G(name) return rawget(_G, name) end

local GUILDBANK_ADDONS = { "Baganator", "ArkInventory", "Bagnon_GuildBank" }
local NUM_TABS, NUM_COLUMNS, NUM_SLOTS = 8, 7, 14

local GuildBankSkin
local noticeShown = false

local function Conflict()
    local A = rawget(_G, "C_AddOns")
    if not (A and A.IsAddOnLoaded) then return nil end
    for _, name in ipairs(GUILDBANK_ADDONS) do
        local ok, loaded = pcall(A.IsAddOnLoaded, name)
        if ok and loaded then return name end
    end
end

local function Notice(name)
    if noticeShown then return end
    noticeShown = true
    if type(GUI.Print) == "function" then
        pcall(GUI.Print, GUI, ("UI Styling: guild bank skin is off while %s handles the guild bank."):format(name))
    end
end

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

-------------------------------------------------------------------------------
-- Bank tabs (right side): selected / hovered = accent icon border
-------------------------------------------------------------------------------
local function PaintTab(btn, hover)
    local icon = btn and btn.IconTexture
    if not (GuildBankSkin and Usable(icon)) then return end
    local checked = btn.GetChecked and btn:GetChecked()
    if checked or hover then
        GuildBankSkin:IconBorderColor(icon, T:Accent())
    else
        GuildBankSkin:IconBorderColor(icon, T:Color("border"))
    end
end
local function TabEnter(btn) PaintTab(btn, true) end
local function TabLeave(btn) PaintTab(btn, false) end
local function TabState(btn) PaintTab(btn, btn:IsMouseOver() and true or false) end

local function BankTab(skin, tab)
    if not Usable(tab) then return end
    skin:FadeRegions(tab)                                    -- tab art behind the button
    local btn = tab.Button
    if not Usable(btn) then return end
    for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetCheckedTexture" }) do
        local fn = btn[getter]
        if fn then
            local ok, tex = pcall(fn, btn)
            if ok and tex then skin:KeepFaded(tex) end
        end
    end
    if Usable(btn.IconTexture) then skin:Icon(btn.IconTexture, { parent = btn }) end
    skin:Box(btn, { kind = "track", inset = { -1, -1, -1, -1 } })
    skin:SecureHook(btn, "SetChecked", TabState, "guildbank-tab")
    skin:HookScript(btn, "OnEnter", TabEnter, "guildbank-tab-enter")
    skin:HookScript(btn, "OnLeave", TabLeave, "guildbank-tab-leave")
    TabState(btn)
end

local function OnUpdateTabs()
    for i = 1, NUM_TABS do
        local tab = G("GuildBankTab" .. i)
        if Usable(tab) and Usable(tab.Button) then TabState(tab.Button) end
    end
end

-------------------------------------------------------------------------------
-- Window parts
-------------------------------------------------------------------------------
local function Columns(skin, f)
    for c = 1, NUM_COLUMNS do
        local col = (f.Columns and f.Columns[c]) or f["Column" .. c]
        if Usable(col) then
            if col.Background then skin:Fade(col.Background) end
            for s = 1, NUM_SLOTS do
                local btn = (col.Buttons and col.Buttons[s]) or col["Button" .. s]
                if Usable(btn) then
                    skin:ItemButton(btn)
                    skin:Box(btn, { kind = "track" })            -- dark empty slot
                end
            end
        end
    end
end

local function Popup(skin)
    local p = G("GuildBankPopupFrame")
    if not Usable(p) then return end
    if p.BG then skin:Fade(p.BG) end
    local bb = p.BorderBox
    if Usable(bb) then
        skin:StripFrame(bb)
        skin:FadeRegions(bb)
        for _, b in ipairs({ bb.OkayButton, bb.CancelButton }) do
            if Usable(b) then skin:Button(b) end
        end
        if Usable(bb.IconSelectorEditBox) then skin:EditBox(bb.IconSelectorEditBox) end
        TextRegions(skin, bb)
    end
    skin:Box(p, { kind = "window", title = false })
    local sel = p.IconSelector
    if Usable(sel) and Usable(sel.ScrollBar) then skin:ScrollBar(sel.ScrollBar) end
end

local function Apply(skin)
    local conflict = Conflict()
    if conflict then
        Notice(conflict)
        return
    end
    local f = G("GuildBankFrame")
    if not Usable(f) then return end

    -- frame: every direct texture is frame art (corners, tiles, marble, title / limit plates)
    skin:StripFrame(f, { regions = true })
    skin:Box(f, { kind = "window" })
    if f.TitleText then skin:Title(f.TitleText) end
    local close = f.CloseButton or G("GuildBankFrameCloseButton")
    if Usable(close) then skin:CloseButton(close) end
    local emblem = f.Emblem
    if Usable(emblem) then
        if emblem.Left then skin:Fade(emblem.Left) end         -- gold frame around the tabard
        if emblem.Right then skin:Fade(emblem.Right) end
    end
    for _, k in ipairs({ "TabTitle", "LimitLabel", "ErrorMessage" }) do
        if f[k] then skin:Text(f[k]) end
    end

    skin:Safe(Columns, skin, f)
    for i = 1, NUM_TABS do skin:Safe(BankTab, skin, G("GuildBankTab" .. i)) end
    skin:SecureHook(f, "UpdateTabs", OnUpdateTabs, "guildbank-update-tabs")
    for i = 1, 4 do
        local tab = G("GuildBankFrameTab" .. i)
        if Usable(tab) then skin:Tab(tab) end
    end
    -- 12.2: the four bottom tabs (bank / logs / info) became one dropdown
    if GUI.is122 and Usable(f.tabDropdown) then skin:Dropdown(f.tabDropdown) end

    local search = G("GuildItemSearchBox")
    if Usable(search) then skin:EditBox(search) end
    for _, b in ipairs({ f.WithdrawButton, f.DepositButton }) do
        if Usable(b) then skin:Button(b, { inset = { 2, 0, 2, 0 } }) end
    end

    local mbg = f.MoneyFrameBG
    if Usable(mbg) then
        skin:FadeRegions(mbg)
        skin:Box(mbg, { kind = "inset" })
        TextRegions(skin, mbg)
    end

    local buy = f.BuyInfo
    if Usable(buy) then
        TextRegions(skin, buy)
        if Usable(buy.PurchaseButton) then skin:Button(buy.PurchaseButton) end
    end

    local log = f.Log
    if Usable(log) then
        if Usable(log.MessageFrame) then skin:Box(log.MessageFrame, { kind = "inset", inset = { -6, -6, -6, -6 } }) end
        if Usable(log.ScrollBar) then skin:ScrollBar(log.ScrollBar) end
    end
    local info = f.Info
    if Usable(info) then
        local sf = info.ScrollFrame
        if Usable(sf) then
            skin:Box(sf, { kind = "inset", inset = { 4, -4, 4, -4 } })
            if Usable(sf.ScrollBar) then skin:ScrollBar(sf.ScrollBar) end
        end
        if Usable(info.SaveButton) then skin:Button(info.SaveButton) end
    end

    skin:Safe(Popup, skin)
end

GuildBankSkin = US:RegisterSkin({
    key = "guildbank", label = "Guild Bank", order = 63,
    desc = "Guild bank: item slots, bank tabs, logs, tab info and the tab settings popup.",
    group = "windows",
    addon = "Blizzard_GuildBankUI",
    default = "gravity",
    apply = Apply,
    options = function(L, _, H)
        local conflict = Conflict()
        if conflict then
            local S = L:Section("Guild Bank")
            H.Note(S, ("|cffffaa00%s is loaded:|r it replaces the guild bank window, so this skin stays inactive.")
                :format(conflict))
        end
    end,
    note = "The tabard emblem above the window stays. The icon grid of the tab settings popup keeps Blizzard's look. "
        .. "Inactive while Baganator, ArkInventory or Bagnon_GuildBank is loaded.",
})
