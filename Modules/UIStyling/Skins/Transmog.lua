-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Transmogrification (Blizzard_Transmog) and the
-- dressing room (DressUpFrame, SideDressUpFrame)
--
-- Transmog: window box, outfit list panel, tabs of the wardrobe, filter /
-- search / weapon dropdowns, buttons. The character preview (model scene,
-- floor art and effects), the slot buttons and the appearance grid keep
-- Blizzard's art (they carry state: pending, hidden, collected, ...).
-- Dressing room: window box, buttons, dropdown, set list; the model and its
-- class background stay Blizzard's.
-- Every Blizzard key is optional; nothing is written onto Blizzard frames.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local type, ipairs = type, ipairs
local Usable = US.Usable

local function FadeKeys(skin, frame, keys)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then skin:Fade(r) end
    end
end

local function TextIf(skin, fs, opts)
    if Usable(fs) then skin:Text(fs, opts) end
end

local function ButtonIf(skin, b)
    if Usable(b) then skin:Button(b) end
end

local function DropdownIf(skin, dd)
    if Usable(dd) then skin:Dropdown(dd) end
end

-- PortraitFrameTemplate / ButtonFrameTemplate windows
local function Window(skin, f, opts)
    skin:StripFrame(f, opts)
    skin:Box(f, { kind = "window" })
    if Usable(f.CloseButton) then skin:CloseButton(f.CloseButton) end
    local tc = f.TitleContainer
    if tc and Usable(tc.TitleText) then skin:Title(tc.TitleText) end
end

local function SkinTabSystem(skin, ts)
    if not Usable(ts) or type(ts.tabs) ~= "table" then return end
    for _, tab in ipairs(ts.tabs) do
        if Usable(tab) then skin:Tab(tab, { inset = { 4, 4, 4, 2 } }) end
    end
end

-------------------------------------------------------------------------------
-- Transmogrification
-------------------------------------------------------------------------------
local function OutfitCollection(skin, oc)
    if not Usable(oc) then return end
    FadeKeys(skin, oc, { "Background", "GradientTop", "GradientBottom", "DividerBar" })
    skin:Box(oc, { kind = "panel" })
    TextIf(skin, oc.UsableDiscountText)
    ButtonIf(skin, oc.SaveOutfitButton)
    local list = oc.OutfitList
    if Usable(list) then
        FadeKeys(skin, list, { "DividerTop", "DividerBottom" })
        if Usable(list.ScrollBar) then skin:ScrollBar(list.ScrollBar) end
    end
    local money = oc.MoneyFrame
    if Usable(money) then
        FadeKeys(skin, money, { "Background" })
        skin:Box(money, { kind = "inset" })
    end
end

local function ToggleTexts(skin, preview)
    local opts = Usable(preview) and preview.ToggleOptions
    if not Usable(opts) then return end
    for _, k in ipairs({ "HideIgnoredToggle", "SheatheWeaponToggle", "PreviewedWeaponToggle" }) do
        local t = opts[k]
        if Usable(t) then TextIf(skin, t.Text) end
    end
end

local function Wardrobe(skin, wc)
    if not Usable(wc) then return end
    FadeKeys(skin, wc, { "Background" })
    SkinTabSystem(skin, wc.TabHeaders)
    local content = wc.TabContent
    if not Usable(content) then return end
    FadeKeys(skin, content, { "Background", "Border" })
    skin:Box(content, { kind = "panel" })

    local items = content.ItemsFrame
    if Usable(items) then
        DropdownIf(skin, items.FilterButton)
        if Usable(items.SearchBox) then skin:EditBox(items.SearchBox) end
        DropdownIf(skin, items.WeaponDropdown)
        DropdownIf(skin, items.WeaponSheatheDropdown)
        local sec = items.SecondaryAppearanceToggle
        if Usable(sec) then TextIf(skin, sec.Text) end
    end
    local sets = content.SetsFrame
    if Usable(sets) then
        DropdownIf(skin, sets.FilterButton)
        if Usable(sets.SearchBox) then skin:EditBox(sets.SearchBox) end
    end
    local custom = content.CustomSetsFrame
    if Usable(custom) then ButtonIf(skin, custom.NewCustomSetButton) end
    local sit = content.SituationsFrame
    if Usable(sit) then
        ButtonIf(skin, sit.DefaultsButton)
        ButtonIf(skin, sit.ApplyButton)
        TextIf(skin, sit.DescriptionText)
        local en = sit.EnabledToggle
        if Usable(en) then TextIf(skin, en.Text) end
    end
end

local function ApplyTransmog(skin)
    local f = _G.TransmogFrame
    if not Usable(f) then return end
    Window(skin, f)
    OutfitCollection(skin, f.OutfitCollection)
    ToggleTexts(skin, f.CharacterPreview)
    Wardrobe(skin, f.WardrobeCollection)
    -- tabs can be added after load: check again on every show
    skin:HookScript(f, "OnShow", function(self)
        local wc = self.WardrobeCollection
        if Usable(wc) then SkinTabSystem(skin, wc.TabHeaders) end
    end, "transmog-show")
end

US:RegisterSkin({
    key = "transmog", label = "Transmogrification", order = 80,
    desc = "Transmog window: flat window, outfit list, tabs, dropdowns and buttons.",
    addon = "Blizzard_Transmog",
    default = "gravity",
    apply = ApplyTransmog,
    note = "The character preview, slot buttons and the appearance grid keep Blizzard's art (they show the "
        .. "pending / collected state).",
})

-------------------------------------------------------------------------------
-- Dressing room
-------------------------------------------------------------------------------
local function SetPanel(skin, p)
    if not Usable(p) then return end
    FadeKeys(skin, p, { "Border", "BlackBackground" })
    skin:Box(p, { kind = "panel" })
    TextIf(skin, p.SetName)
    if Usable(p.ScrollBar) then skin:ScrollBar(p.ScrollBar) end
end

local function SideDressUp(skin)
    local f = _G.SideDressUpFrame
    if not Usable(f) then return end
    skin:FadeRegions(f)
    skin:Box(f, { kind = "window", title = false })
    ButtonIf(skin, f.ResetButton)
    local close = _G.SideDressUpFrameCloseButton
    if Usable(close) then skin:CloseButton(close) end
end

local function ApplyDressUp(skin)
    local f = _G.DressUpFrame
    if Usable(f) then
        Window(skin, f)
        ButtonIf(skin, _G.DressUpFrameCancelButton)
        ButtonIf(skin, f.ResetButton)
        ButtonIf(skin, f.LinkButton)
        DropdownIf(skin, f.CustomSetDropdown)
        SetPanel(skin, f.SetSelectionPanel)
    end
    SideDressUp(skin)
end

US:RegisterSkin({
    key = "dressup", label = "Dressing Room", order = 81,
    desc = "Dressing room (and the auction house side preview): flat window and buttons.",
    default = "gravity",
    apply = ApplyDressUp,
    note = "The model and its class background stay Blizzard's.",
})
