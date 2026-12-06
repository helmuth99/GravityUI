-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Inspect
-- InspectFrame (Blizzard_InspectUI, load on demand) in the GravityUI look:
-- window box, tabs, close button, flat item slots and the slot overlays of
-- the Character Sheet skin (item name, item level + upgrade track, enchant /
-- missing enchant, gems, item color backdrop) plus the average item level.
--
-- No own NotifyInspect / INSPECT_READY handling: Blizzard requests the data
-- (and the Tooltip module inspects for tooltips only while the window is
-- closed); the overlays follow Blizzard's own slot updates
-- (InspectPaperDollItemSlotButton_Update / InspectPaperDollFrame:UpdateButtons,
-- which run on INSPECT_READY and inventory changes).
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme

local pcall, type, pairs, ipairs, tonumber = pcall, type, pairs, ipairs, tonumber
local floor, abs = math.floor, math.abs
local issecretvalue = issecretvalue or function() return false end
local Usable = US.Usable

local function PlainString(v)
    if type(v) ~= "string" or issecretvalue(v) then return nil end
    return v
end

local function PlainNumber(v)
    if type(v) ~= "number" or issecretvalue(v) then return nil end
    return v
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil end
    return a, b
end

local SKIN
local cfg
local slotOf = U.WeakTable()     -- slot button -> { id, side }
local avgText                    -- own font string (average item level)
local scaleOrig

local function InspectUnit()
    local f = _G.InspectFrame
    return f and PlainString(f.unit) or nil
end

local function SlotUpdate(btn)
    local SO = US.SlotOverlay
    local s = slotOf[btn]
    local unit = InspectUnit()
    if not (SO and s and cfg and unit) then return end
    SO.Update(btn, unit, s.id, s.side, cfg)
end

local function OnPending(btn)
    if SKIN and SKIN:IsActive() and Usable(btn) and btn:IsVisible() then SlotUpdate(btn) end
end

local function RefreshSlots()
    for btn in pairs(slotOf) do
        if Usable(btn) and btn:IsVisible() then SlotUpdate(btn) end
    end
end

-- average item level of the inspected unit (Blizzard's inspect data)
local function UpdateAverage()
    if not (SKIN and SKIN:IsActive() and avgText) then return end
    local unit = InspectUnit()
    local v = unit and C_PaperDollInfo and PlainNumber(Call(C_PaperDollInfo.GetInspectItemLevel, unit))
    if not (SKIN:DB().showAvgItemLevel and v and v > 0) then
        avgText:Hide()
        return
    end
    local r, g, b = T:Accent()
    avgText:SetText((STAT_AVERAGE_ITEM_LEVEL or "Item Level") .. " " .. floor(v + 0.5))
    avgText:SetTextColor(r, g, b, 1)
    avgText:Show()
end

local function ApplyScale(skin, want)
    local f = _G.InspectFrame
    if not Usable(f) then return end
    local function Do()
        if not skin:IsActive() then return end
        local cur = PlainNumber(f:GetScale()) or 1
        if scaleOrig == nil then scaleOrig = cur end
        local w = U.Clamp(tonumber(want) or 1, 0.5, 1.5)
        if abs(cur - w) > 0.001 then f:SetScale(w) end
    end
    if InCombatLockdown() then GUI:RunOOC(Do, "uistyling-scale-inspect") else Do() end
end

local function RestoreScale(skin)
    local f = _G.InspectFrame
    if not Usable(f) then return end
    local function Do()
        if scaleOrig == nil or skin:IsActive() then return end
        local orig = scaleOrig
        scaleOrig = nil
        if abs((PlainNumber(f:GetScale()) or 1) - orig) > 0.001 then f:SetScale(orig) end
    end
    if InCombatLockdown() then GUI:RunOOC(Do, "uistyling-scale-inspect") else Do() end
end

local MODEL_ART = {
    "InspectModelFrameBackgroundTopLeft", "InspectModelFrameBackgroundTopRight",
    "InspectModelFrameBackgroundBotLeft", "InspectModelFrameBackgroundBotRight",
    "InspectModelFrameBackgroundOverlay",
    "InspectModelFrameBorderTopLeft", "InspectModelFrameBorderTopRight", "InspectModelFrameBorderBottomLeft",
    "InspectModelFrameBorderBottomRight", "InspectModelFrameBorderLeft", "InspectModelFrameBorderRight",
    "InspectModelFrameBorderTop", "InspectModelFrameBorderBottom", "InspectModelFrameBorderBottom2",
}

local function SkinWindow(skin)
    local f = _G.InspectFrame
    skin:StripFrame(f)
    skin:Box(f, { kind = "window" })
    if f.GetTitleText then
        local ok, fs = pcall(f.GetTitleText, f)
        if ok and fs then skin:Title(fs) end
    end
    skin:CloseButton(f.CloseButton or _G.InspectFrameCloseButton)
    for i = 1, 3 do
        local tab = _G["InspectFrameTab" .. i]
        if Usable(tab) then skin:Tab(tab) end
    end
end

local function SkinPaperDoll(skin)
    local pdf = _G.InspectPaperDollFrame
    if not Usable(pdf) then return end
    for _, n in ipairs(MODEL_ART) do
        local r = _G[n]
        if type(r) == "table" and r.SetAlpha then skin:Fade(r) end
    end
    if _G.InspectLevelText then skin:Text(_G.InspectLevelText) end
    if pdf.ViewButton then skin:Button(pdf.ViewButton) end
    local items = _G.InspectPaperDollItemsFrame
    local talents = (items and items.InspectTalents) or pdf.InspectTalents
    if talents then skin:Button(talents) end
    for btn in pairs(slotOf) do
        if Usable(btn) then
            skin:FadeRegions(btn, { layers = { BACKGROUND = true } })
            skin:ItemButton(btn)
        end
    end
    if not avgText then
        avgText = pdf:CreateFontString(nil, "OVERLAY")
        US.own[avgText] = true
    end
    local p, s, fl = US:FontPath(13, "OUTLINE")
    if not pcall(avgText.SetFont, avgText, p, s, fl) or not avgText:GetFont() then
        pcall(avgText.SetFont, avgText, STANDARD_TEXT_FONT, 13, "OUTLINE")
    end
    avgText:ClearAllPoints()
    local model = _G.InspectModelFrame
    if Usable(model) then
        avgText:SetPoint("TOP", model, "TOP", 0, -6)
    else
        avgText:SetPoint("TOP", pdf, "TOP", 0, -64)
    end
end

-------------------------------------------------------------------------------
-- Registration
-------------------------------------------------------------------------------
SKIN = US:RegisterSkin({
    key = "inspect", label = "Inspect", order = 21,
    desc = "Inspect window with item level, upgrade track, enchant and gem overlays.",
    group = "windows",
    addon = "Blizzard_InspectUI",
    default = "gravity",
    v1 = "uiimprovements.character.inspectEnabled", v1Default = true,
    defaults = {
        panelScale = 1,
        showAvgItemLevel = true,
        showItemName = true, showItemLevel = true, showEnchants = true, showGems = true,
        showBackdrops = true, backdropFixedColor = false, backdropColor = { 0, 0, 0, 0.4 },
        slotTextSize = 10,
        enchantClassColor = false, enchantTextColor = { 0, 0.573, 0.988, 1 },
        noEnchantTextColor = { 0.5, 0.5, 0.5, 1 },
        upgradeTrackColor = { 0.98, 0.6, 0.35, 1 },
    },
    note = "Uses Blizzard's inspect data (no extra inspect requests); overlays fill in once the server has sent "
        .. "the items. Inside instances some data can be hidden by the game - those slots stay empty. "
        .. "The PvP and Guild tabs keep Blizzard's content.",

    setup = function(skin)
        local SO = US.SlotOverlay
        if SO then
            for _, s in ipairs(SO.SLOTS) do
                local btn = _G["Inspect" .. s[1] .. "Slot"]
                if Usable(btn) then slotOf[btn] = { id = s[2], side = s[3] } end
            end
        end
        skin:SecureHook("InspectPaperDollItemSlotButton_Update", SlotUpdate)
        local pdf = _G.InspectPaperDollFrame
        if Usable(pdf) then
            skin:SecureHook(pdf, "UpdateButtons", UpdateAverage)
            skin:SecureHook(pdf, "SetLevel", UpdateAverage)
        end
    end,

    apply = function(skin)
        if not Usable(_G.InspectFrame) then return end
        local SO = US.SlotOverlay
        local db = skin:DB()
        if SO then
            cfg = SO.Config(db, "inspect")
            cfg.showDurability = false
            cfg.onPending = OnPending
        end
        SkinWindow(skin)
        SkinPaperDoll(skin)
        ApplyScale(skin, db.panelScale)
        RefreshSlots()
        UpdateAverage()
    end,

    restore = function(skin)
        if US.SlotOverlay then US.SlotOverlay.HideAll("inspect") end
        if avgText then avgText:Hide() end
        RestoreScale(skin)
    end,

    options = function(L, ref, H)
        local S = L:Section("Inspect")
        H.Note(S, "Background color and opacity: \"Own background color\" above (otherwise the global background).")
        S:Slider("Panel scale", 0.5, 1.5, 0.05, H.Get(ref, "panelScale"), H.Set(ref, "panelScale"),
            "Scale of the inspect window (applied out of combat).", "%.2f")
        S:Toggle("Average item level", H.Get(ref, "showAvgItemLevel"), H.Set(ref, "showAvgItemLevel"),
            "Average item level of the inspected player above the model.")

        S = L:Section("Slot Overlays")
        S:Toggle("Item name", H.Get(ref, "showItemName"), H.Set(ref, "showItemName"))
        S:Toggle("Item level & upgrade track", H.Get(ref, "showItemLevel"), H.Set(ref, "showItemLevel"))
        S:Toggle("Enchant status", H.Get(ref, "showEnchants"), H.Set(ref, "showEnchants"),
            "Enchant name, or \"No Enchant\" on enchantable slots (at max level).")
        S:Toggle("Gem indicators", H.Get(ref, "showGems"), H.Set(ref, "showGems"))
        S:Toggle("Item color backdrop", H.Get(ref, "showBackdrops"), H.Set(ref, "showBackdrops"))
        S:Toggle("Fixed backdrop color", H.Get(ref, "backdropFixedColor"), H.Set(ref, "backdropFixedColor"))
        S:Color("Backdrop color", H.CGet(ref, "backdropColor"), H.CSet(ref, "backdropColor"), true)
        S:Slider("Slot text size", 6, 24, 1, H.Get(ref, "slotTextSize"), H.Set(ref, "slotTextSize"))

        S = L:Section("Text Colors")
        S:Toggle("Enchant class color", H.Get(ref, "enchantClassColor"), H.Set(ref, "enchantClassColor"),
            "Class color of the inspected player.")
        S:Color("Enchant color", H.CGet(ref, "enchantTextColor"), H.CSet(ref, "enchantTextColor"))
        S:Color("No enchant color", H.CGet(ref, "noEnchantTextColor"), H.CSet(ref, "noEnchantTextColor"))
        S:Color("Upgrade track color", H.CGet(ref, "upgradeTrackColor"), H.CSet(ref, "upgradeTrackColor"))
    end,
})
