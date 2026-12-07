-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Bags skin
-- Blizzard bags only (no own bag module): ContainerFrame1..N (separate
-- bags) and ContainerFrameCombinedBags (one bag), item slots with cropped
-- icons and quality border, money frame, search box, sort button.
--
-- Performance: an item button is skinned once (weak flag); afterwards only
-- the empty-slot state is refreshed after Blizzard's SetItemButtonTexture
-- (the kit re-crops icons itself). Theme / option changes re-skin the
-- buttons that exist.
--
-- With a bag addon loaded (Baganator, Bagnon, AdiBags, ArkInventory,
-- BetterBags) the skin does nothing: those replace the Blizzard bags.
-- The same goes for GravityUI's own Bags module while it is active (it
-- hides the Blizzard bags); toggling that module re-applies this skin.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local Usable = US.Usable

local pcall, type, ipairs, pairs = pcall, type, ipairs, pairs

local function G(name) return rawget(_G, name) end

local BAG_ADDONS = { "Baganator", "Bagnon", "AdiBags", "ArkInventory", "BetterBags" }
local OWN_BAGS = "GravityUI Bags"
local ZOOM = 0.08

local BagsSkin
local done = U.WeakTable()               -- item button -> true (skinned)
local hidden = U.WeakTable()             -- empty-slot icon -> true (alpha set to 0 by us)
local noticeShown = false

-- loaded bag addon (name) or nil; our own Bags module counts as one while active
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

local function NumFrames()
    local n = rawget(_G, "NUM_CONTAINER_FRAMES")
    return (type(n) == "number") and n or 13
end

-------------------------------------------------------------------------------
-- Item slots
-------------------------------------------------------------------------------
-- after Blizzard's SetItemButtonTexture: hide the empty-slot atlas (the kit re-crops real icons)
local function OnItemTexture(btn)
    local icon = btn.icon or btn.Icon
    if not Usable(icon) then return end
    local ok, atlas = pcall(icon.GetAtlas, icon)
    local isAtlas = ok and atlas ~= nil
    if isAtlas then
        if not BagsSkin:DB().emptySlotArt then
            hidden[icon] = true
            icon:SetAlpha(0)
        end
    else
        if hidden[icon] then
            hidden[icon] = nil
            icon:SetAlpha(1)
        end
    end
end

local function Slot(skin, btn, force)
    if not Usable(btn) or (done[btn] and not force) then return end
    done[btn] = true
    skin:ItemButton(btn, { zoom = ZOOM })
    skin:Box(btn, { kind = "track", inset = { 0, 0, 0, 0 } })     -- dark empty slot
    skin:SecureHook(btn, "SetItemButtonTexture", OnItemTexture, "bags-icon")
    OnItemTexture(btn)
end

local function Items(skin, frame, force)
    if not Usable(frame) or type(frame.EnumerateValidItems) ~= "function" then return end
    local ok, iter, state, init = pcall(frame.EnumerateValidItems, frame)
    if not ok or type(iter) ~= "function" then return end
    for _, btn in iter, state, init do Slot(skin, btn, force) end
end

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local function MoneyFrame(skin, mf)
    if not Usable(mf) then return end
    local border = mf.Border
    if Usable(border) then
        skin:FadeRegions(border)
        skin:Box(border, { kind = "inset", inset = { 0, -1, 0, -1 } })
    end
end

-- PortraitFrameFlatTemplate; the portrait opens the bag menu, so it stays unless hidden
local function Bag(skin, frame, force)
    if not Usable(frame) then return end
    local db = skin:DB()
    skin:FadeNineSlice(frame)
    for _, k in ipairs({ "Bg", "Background", "TopTileStreaks", "Background1Slot" }) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then skin:Fade(r) end
    end
    if db.hidePortrait and frame.PortraitContainer then skin:Fade(frame.PortraitContainer) end
    skin:Box(frame, { kind = "window", title = false })
    local tc = frame.TitleContainer
    if tc and tc.TitleText then skin:Title(tc.TitleText) end
    if Usable(frame.CloseButton) then skin:CloseButton(frame.CloseButton) end
    MoneyFrame(skin, frame.MoneyFrame)
    Items(skin, frame, force)
end

local function OnGenerate(frame)
    if Conflict() then return end
    BagsSkin:Safe(Bag, BagsSkin, frame, false)
end

local function OnBagShow(frame)
    if Conflict() then return end
    Items(BagsSkin, frame, false)
end

local function Notice(name)
    if noticeShown then return end
    noticeShown = true
    if type(GUI.Print) == "function" then
        pcall(GUI.Print, GUI, ("UI Styling: bag skin is off while %s handles the bags."):format(name))
    end
end

local function Apply(skin)
    local conflict = Conflict()
    if conflict then
        if conflict ~= OWN_BAGS then Notice(conflict) end
        return
    end
    skin:SecureHook("ContainerFrame_GenerateFrame", OnGenerate, "bags-generate")
    for i = 1, NumFrames() do
        local f = G("ContainerFrame" .. i)
        if Usable(f) then
            skin:HookScript(f, "OnShow", OnBagShow, "bags-show")
            skin:Safe(Bag, skin, f, true)
        end
    end
    local combined = G("ContainerFrameCombinedBags")
    if Usable(combined) then
        skin:HookScript(combined, "OnShow", OnBagShow, "bags-show")
        skin:Safe(Bag, skin, combined, true)
    end
    local search = G("BagItemSearchBox")
    if Usable(search) then skin:EditBox(search) end
    local sort = G("BagItemAutoSortButton")
    if Usable(sort) then skin:Box(sort, { kind = "control", inset = { 1, 1, 1, 1 } }) end
end

-- put the empty-slot art back where we hid it
local function Restore()
    for icon in pairs(hidden) do
        if Usable(icon) then icon:SetAlpha(1) end
        hidden[icon] = nil
    end
    for btn in pairs(done) do done[btn] = nil end
end

BagsSkin = US:RegisterSkin({
    key = "bags", label = "Bags", order = 60,
    retailOnly = true,   -- not on WoW Forever (own window layout / no such content)
    desc = "Blizzard bags (separate or combined): item slots, money, search.",
    group = "windows",
    default = "gravity",
    defaults = {
        emptySlotArt = false,     -- keep Blizzard's empty slot art
        hidePortrait = false,     -- hide the bag portrait (it opens the bag menu)
    },
    apply = Apply,
    restore = Restore,
    options = function(L, ref, H, skin)
        local function Reskin()
            if skin:IsActive() then
                Restore()
                skin:RestoreTracked()
                US:Call(skin, "apply")
            else
                H.Refresh()
            end
        end
        local S = L:Section("Bags")
        local conflict = Conflict()
        if conflict == OWN_BAGS then
            H.Note(S, "|cffffaa00GravityUI's Bags module is active:|r it replaces the Blizzard bags, so this skin stays inactive.")
        elseif conflict then
            H.Note(S, ("|cffffaa00%s is loaded:|r it replaces the Blizzard bags, so this skin stays inactive."):format(conflict))
        end
        S:Toggle("Empty slot art", H.Get(ref, "emptySlotArt"), H.Set(ref, "emptySlotArt", Reskin),
            "Blizzard's slot art in empty slots instead of a flat dark square.")
        local setHide = H.Set(ref, "hidePortrait", Reskin)
        S:Toggle("Bag portrait", function() return not ref().hidePortrait end, function(v) setHide(not v) end,
            "The round bag icon in the corner (it opens the bag settings menu when clicked).")
    end,
    note = "Inactive while GravityUI's Bags module, Baganator, Bagnon, AdiBags, ArkInventory or BetterBags handles the bags. "
        .. "The currency tracker below the backpack keeps Blizzard's look.",
})

-- GravityUI Bags switched on / off live: style the Blizzard bags it handed back
GUI:On("BAGS_MODULE_CHANGED", BagsSkin, function()
    if BagsSkin:IsActive() then US:Call(BagsSkin, "apply") end
end)
