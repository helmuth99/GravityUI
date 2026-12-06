-------------------------------------------------------------------------------
-- GravityUI - UI Styling: item sockets, item upgrade, item interaction
-- (catalyst / conversion)
--
--   socket       ItemSocketingFrame (Blizzard_ItemSocketingUI): parchment,
--                gold borders and nubs faded, flat window, scroll bar, apply
--                button; the sockets (gem colors) and the embedded item
--                tooltip stay Blizzard's
--   itemupgrade  ItemUpgradeFrame (Blizzard_ItemUpgradeUI): panel art faded,
--                flat window, item slot (cropped icon, quality border),
--                dropdown, upgrade button, cost / currency strips; the
--                upgrade effects (glows, ring, sheen) stay Blizzard's
--   catalyst     ItemInteractionFrame (Blizzard_ItemInteractionUI): themed
--                background faded, flat window, conversion slots, action
--                button, money strip; the round item slot stays Blizzard's
-- Every Blizzard key is optional; nothing is written onto Blizzard frames.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local type, ipairs, select, pcall = type, ipairs, select, pcall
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

local function Window(skin, f, opts)
    skin:StripFrame(f, opts)
    skin:Box(f, { kind = "window" })
    if Usable(f.CloseButton) then skin:CloseButton(f.CloseButton) end
    local tc = f.TitleContainer
    if tc and Usable(tc.TitleText) then skin:Title(tc.TitleText) end
end

-- direct font strings of a frame (unnamed titles / labels)
local function FrameTexts(skin, f)
    local objs = { f:GetRegions() }
    for i = 1, #objs do
        local r = objs[i]
        local ok, kind = pcall(r.GetObjectType, r)
        if ok and kind == "FontString" then skin:Text(r) end
    end
end

-- thin gold edge strips (Left / Middle / Right) -> flat inset
local function Strip(skin, f)
    if not Usable(f) then return end
    skin:FadeRegions(f)
    skin:Box(f, { kind = "inset" })
end

-------------------------------------------------------------------------------
-- Sockets
-------------------------------------------------------------------------------
local function ApplySocket(skin)
    local f = _G.ItemSocketingFrame
    if not Usable(f) then return end
    Window(skin, f, { regions = true })        -- parchment, gold border, nubs: plain textures of the frame
    FrameTexts(skin, f)
    local sf = f.ScrollFrame
    if Usable(sf) and Usable(sf.ScrollBar) then skin:ScrollBar(sf.ScrollBar) end
    local sc = f.SocketingContainer
    if Usable(sc) then
        ButtonIf(skin, sc.ApplySocketsButton)
        if type(sc.SocketFrames) == "table" then
            for _, socket in ipairs(sc.SocketFrames) do
                FadeKeys(skin, socket, { "LeftFiligree", "RightFiligree" })
            end
        end
    end
end

US:RegisterSkin({
    key = "socket", label = "Item Sockets", order = 82,
    desc = "Gem socketing window: flat window, scroll bar and apply button.",
    addon = "Blizzard_ItemSocketingUI",
    default = "gravity",
    apply = ApplySocket,
    note = "The sockets (gem colors) and the item tooltip inside the window keep Blizzard's look.",
})

-------------------------------------------------------------------------------
-- Item upgrade
-------------------------------------------------------------------------------
local function ApplyUpgrade(skin)
    local f = _G.ItemUpgradeFrame
    if not Usable(f) then return end
    Window(skin, f)
    FadeKeys(skin, f, { "TopBG", "BottomBG", "BottomBGShadow" })
    for _, k in ipairs({ "MissingDescription", "FrameErrorText", "LeftPreviewBigText", "RightPreviewBigText" }) do
        TextIf(skin, f[k])
    end
    local slot = f.UpgradeItemButton
    if Usable(slot) then
        FadeKeys(skin, slot, { "ButtonFrame" })
        skin:ItemButton(slot)
    end
    local info = f.ItemInfo
    if Usable(info) then
        for _, k in ipairs({ "MissingItemText", "ItemName", "UpgradeProgress", "UpgradeTo" }) do TextIf(skin, info[k]) end
        if Usable(info.Dropdown) then skin:Dropdown(info.Dropdown) end
    end
    ButtonIf(skin, f.UpgradeButton)
    local cost = f.UpgradeCostFrame
    if Usable(cost) then FadeKeys(skin, cost, { "BGTex" }) end
    Strip(skin, f.PlayerCurrenciesBorder)
end

US:RegisterSkin({
    key = "itemupgrade", label = "Item Upgrade", order = 83,
    retailOnly = true,   -- not on WoW Forever (own window layout / no such content)
    desc = "Item upgrade window: flat window, item slot, dropdown and buttons.",
    addon = "Blizzard_ItemUpgradeUI",
    default = "gravity",
    apply = ApplyUpgrade,
    note = "The upgrade effects (glows, ring, sheen) and the comparison tooltips keep Blizzard's look.",
})

-------------------------------------------------------------------------------
-- Item interaction (catalyst, conversions)
-------------------------------------------------------------------------------
local function ApplyInteraction(skin)
    local f = _G.ItemInteractionFrame
    if not Usable(f) then return end
    Window(skin, f)
    FadeKeys(skin, f, { "Background" })        -- themed per interaction, re-set with SetAtlas (alpha stays)
    TextIf(skin, f.Description)
    local cc = f.CurrencyCost
    if Usable(cc) then TextIf(skin, cc.Costs) end
    local conv = f.ItemConversionFrame
    if Usable(conv) then
        for _, k in ipairs({ "ItemConversionInputSlot", "ItemConversionOutputSlot" }) do
            if Usable(conv[k]) then skin:ItemButton(conv[k]) end
        end
    end
    local bf = f.ButtonFrame
    if Usable(bf) then
        skin:FadeRegions(bf)
        ButtonIf(skin, bf.ActionButton)
        if Usable(bf.MoneyFrameEdge) then skin:FadeRegions(bf.MoneyFrameEdge) end
    end
end

US:RegisterSkin({
    key = "catalyst", label = "Catalyst & Item Conversion", order = 84,
    retailOnly = true,   -- not on WoW Forever (own window layout / no such content)
    desc = "Item interaction window (catalyst, conversions): flat window, slots and action button.",
    addon = "Blizzard_ItemInteractionUI",
    default = "gravity",
    apply = ApplyInteraction,
    note = "The round item slot and the conversion effects keep Blizzard's art.",
})
