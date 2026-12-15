-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Inspect
-- InspectFrame (Blizzard_InspectUI, load on demand) in the GravityUI look:
-- window box, tabs, close button, flat item slots and the slot overlays of
-- the Character Sheet skin (item name, item level + upgrade track, enchant /
-- missing enchant, gems, item color backdrop) plus the average item level.
--
-- No own NotifyInspect: Blizzard requests the data (and the Tooltip module
-- inspects for tooltips only while the window is closed); the overlays
-- follow Blizzard's own slot updates (InspectPaperDollItemSlotButton_Update /
-- InspectPaperDollFrame:UpdateButtons, which run on INSPECT_READY and
-- inventory changes). INSPECT_READY is only listened to: the GUID tells when
-- the inspected items are there for the own average item level (fallback
-- when Blizzard's C_PaperDollInfo.GetInspectItemLevel is missing or 0).
--
-- WoW Forever (Camelot InspectFrame: ButtonFrameTemplate like Retail, side
-- mode tabs, ranged slot, PvP / Guild pages): same look and wide layout as
-- the Forever character sheet (Skins\CharacterForever.lua - its slot sides,
-- enchantable list, slot art and side tab styler are reused), overlays with
-- item name / item level / enchant / gems, average item level in the header.
-- Retail keeps exactly its own path (every Forever part is behind FOREVER).
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
local W = GUI.Widgets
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

local FOREVER = GUI.isForever and true or false

local SKIN
local cfg
local owner = {}                 -- event / message owner token
local readyGuid                  -- GUID of the last INSPECT_READY (its items are readable)
local slotOf = U.WeakTable()     -- slot button -> { id, side }
local avgText                    -- own font string (average item level, compact layout)
local scaleOrig
local LAY                        -- wide layout instance (Skins\CharacterLayout.lua)
local wideOn = false
local wideKey

local function InspectUnit()
    local f = _G.InspectFrame
    return f and PlainString(f.unit) or nil
end

-------------------------------------------------------------------------------
-- WoW Forever helpers
-------------------------------------------------------------------------------
local function CFm() return US.CharacterForever end
local S_OFF = INVSLOT_OFFHAND or 17
local WIDE_SIDE = { [S_OFF] = "below" }   -- wide layout: off hand lines below the weapon row
local RANGED_GAP = 4                       -- no ammo slot on the inspect sheet
local modeTabs                             -- side tab styler (CF.ModeTabStyler)

local function ModeTabList()
    local f = _G.InspectFrame
    local tabs = Usable(f) and f.ModeTabs and f.ModeTabs.Tabs
    if type(tabs) == "table" and #tabs > 0 then return tabs end
    local out = {}
    for i = 1, 3 do
        local t = _G["InspectFrameModeTab" .. i]
        if Usable(t) then out[#out + 1] = t end
    end
    return out
end

-- room between two edges (nil: not laid out yet)
local function Room(a, b, pad)
    if type(a) ~= "number" or type(b) ~= "number" then return nil end
    return b - a - pad
end

-- Forever overlay settings: enchantable slots, text room per side (weapon
-- row centered below the model in the wide layout, Blizzard's spots else)
local function ForeverCfg(c)
    local F = CFm()
    if F then c.enchantable, c.offhandBlock = F.ENCHANTABLE, F.OFFHAND_BLOCK end
    c.rangedGap = RANGED_GAP
    local Lm = US.CharLayout
    local w = {}
    if wideOn and LAY and LAY.geo and LAY.geo.weaponX and Lm then
        local g = LAY.geo
        c.sideBySlot = WIDE_SIDE
        w.mainhand = g.weaponX - 4 - Lm.MARGIN
        w.ranged = g.dollW - Lm.MARGIN - (g.weaponX + 3 * Lm.SLOT + 12 + RANGED_GAP)
        w.below = g.tw
        for k, v in pairs(w) do w[k] = U.Clamp(v, 50, g.tw) end
    else
        local tw = U.Clamp(tonumber(SKIN:DB().slotTextWidth) or 120, 90, 200)
        c.textWidth, c.weaponTextWidth = tw, tw
        local f = _G.InspectFrame
        local inset = Usable(f) and f.Inset
        local mh, rg = _G.InspectMainHandSlot, _G.InspectRangedSlot
        if Usable(inset) then
            if Usable(mh) then w.mainhand = Room(inset:GetLeft(), mh:GetLeft(), 4 + 6) end
            if Usable(rg) then w.ranged = Room(rg:GetRight(), inset:GetRight(), RANGED_GAP + 6) end
        end
        local lc, rc = _G.InspectWristSlot, _G.InspectTrinket1Slot
        if Usable(lc) and Usable(rc) then
            local free = Room(lc:GetRight(), rc:GetLeft(), 2 * (tw + 15))
            if free then w.above = free end
        end
        for k, v in pairs(w) do w[k] = U.Clamp(v, (k == "above") and 80 or 50, tw) end
        w.mainhand = w.mainhand or 100
        w.ranged = w.ranged or 80
        w.above = w.above or 90
    end
    c.widthBySide = w
end

-- model control buttons (ModelWithControlsTemplate): flat buttons, panel art faded
local function SkinModelControls(skin)
    local model = _G.InspectModelFrame
    local cf = Usable(model) and model.controlFrame
    if not Usable(cf) then return end
    skin:FadeRegions(cf)
    local children = { cf:GetChildren() }
    for i = 1, #children do
        local b = children[i]
        local ok, kind = pcall(b.GetObjectType, b)
        if ok and kind == "Button" then
            if b.bg then skin:Fade(b.bg) end
            skin:Button(b, { noFont = true, inset = { 1, 1, 1, 1 } })
        end
    end
end

-- PvP and Guild pages: content keeps Blizzard's layout, texts in the theme font
local PVP_TEXTS = { "CurrentSeasonField", "CurrentRankField", "CurrentRankProgressField", "HonorableKillsField",
                    "LifetimeHKsField", "TodayHKsField" }
local function SkinPages(skin)
    local pf = _G.InspectPVPFrame
    if Usable(pf) then
        if pf.SeasonTimerField then skin:Text(pf.SeasonTimerField) end
        local m = pf.MainInfoFrame
        if Usable(m) then
            for _, k in ipairs(PVP_TEXTS) do
                if m[k] then skin:Text(m[k]) end
            end
        end
    end
    local gf = _G.InspectGuildFrame
    if Usable(gf) then
        local bg = _G.InspectGuildFrameBG          -- parchment behind the banner
        if type(bg) == "table" and bg.SetAlpha then skin:Fade(bg) end
        for _, k in ipairs({ "guildName", "guildLevel", "guildNumMembers" }) do
            if gf[k] then skin:Text(gf[k]) end
        end
    end
end

local function SlotUpdate(btn)
    local SO = US.SlotOverlay
    local s = slotOf[btn]
    local unit = InspectUnit()
    if not (SO and s and cfg and unit) then return end
    -- WoW Forever wide layout: the off hand lines move below the weapon row
    local side = (FOREVER and cfg.sideBySlot and cfg.sideBySlot[s.id]) or s.side
    SO.Update(btn, unit, s.id, side, cfg)
end

local function OnPending(btn)
    if SKIN and SKIN:IsActive() and Usable(btn) and btn:IsVisible() then SlotUpdate(btn) end
end

local function RefreshSlots()
    for btn in pairs(slotOf) do
        if Usable(btn) and btn:IsVisible() then SlotUpdate(btn) end
    end
end

-- overlay settings (text lanes follow the wide layout)
local function BuildCfg()
    local SO = US.SlotOverlay
    if not SO then return end
    local c = SO.Config(SKIN:DB(), "inspect")
    c.showDurability = false
    c.gemClick = false                     -- inspect: tooltip only
    c.onPending = OnPending
    if wideOn and LAY and LAY.geo then
        c.textWidth = LAY.geo.tw - 6
        c.weaponTextWidth = LAY.geo.tw - 6
        c.size = math.min(c.size, 13)
    end
    if FOREVER then ForeverCfg(c) end
    cfg = c
    wideKey = wideOn and LAY and LAY.geo and LAY.geo.tw or false
end

-- average item level of the inspected unit: Blizzard's inspect value. WoW
-- Forever only: without one (API missing or nil / 0; not when it is secret)
-- the own average of the inspected items (Core\ItemLevel.lua) - only once
-- INSPECT_READY has delivered them for this unit
local function AverageLevel(unit)
    if not FOREVER then
        return unit and C_PaperDollInfo and PlainNumber(Call(C_PaperDollInfo.GetInspectItemLevel, unit))
    end
    if not unit then return nil end
    local api = C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel
    local raw = api and Call(api, unit)
    local v = PlainNumber(raw)
    if v and v > 0 then return v end
    if issecretvalue(raw) then return nil end   -- hidden by the game: stays hidden
    if not (GUI.AverageItemLevel and readyGuid) then return nil end
    local guid = PlainString(Call(UnitGUID, unit))
    if not (guid and guid == readyGuid) then return nil end
    return (GUI:AverageItemLevel(unit))
end

-- average item level + Mythic+ rating of the inspected unit (Blizzard's inspect data)
local function UpdateAverage()
    if not (SKIN and SKIN:IsActive()) then return end
    local db = SKIN:DB()
    local unit = InspectUnit()
    local v = AverageLevel(unit)
    if wideOn and LAY and LAY.geo then
        if avgText then avgText:Hide() end
        local text, color
        if db.showAvgItemLevel and v and v > 0 then
            text = tostring(floor(v + 0.5))
            local r, g, b = T:Accent()
            color = { r, g, b }
        end
        local mythicUnit = (db.showMythicPlus ~= false) and unit or nil
        if FOREVER then mythicUnit = nil end      -- no Mythic+ on WoW Forever
        LAY:UpdateHeader(LAY.geo, text, color, mythicUnit)
        return
    end
    if not avgText then return end
    if not (db.showAvgItemLevel and v and v > 0) then
        avgText:Hide()
        return
    end
    local r, g, b = T:Accent()
    SKIN:Own(avgText)
    avgText:SetText((STAT_AVERAGE_ITEM_LEVEL or "Item Level") .. " " .. floor(v + 0.5))
    avgText:SetTextColor(r, g, b, 1)
    avgText:Show()
end

-- wide layout: slot lanes, model lane, header (only Blizzard anchors change)
local function Relayout()
    if not (SKIN and SKIN:IsActive()) then return end
    local Lm = US.CharLayout
    local f, pdf = _G.InspectFrame, _G.InspectPaperDollFrame
    if not (Lm and LAY and Usable(f) and Usable(pdf)) then return end
    local db = SKIN:DB()
    if db.wideLayout == false or not pdf:IsShown() then
        LAY:RestoreAll()
        LAY:Narrow()
        wideOn = false
        -- Forever: the text room of the weapons depends on Blizzard's positions
        if wideKey ~= false or FOREVER then BuildCfg() RefreshSlots() end
        UpdateAverage()
        return
    end
    local g = Lm.Geometry(db.slotTextWidth, false)
    if FOREVER then
        -- weapon row (main hand, off hand, ranged) centered below the model,
        -- room for three off hand lines below it (as on the character sheet)
        local size = math.min(U.Clamp(tonumber(db.slotTextSize) or 10, 6, 24), 13)
        g.weaponX = floor(g.dollW / 2 - 1.5 * Lm.SLOT - 6)
        local fh = f:GetHeight()
        fh = (type(fh) == "number") and fh or 0
        g.h = math.max(fh, g.weaponsTop + Lm.SLOT + 3 * (size + 2) + 12)
    end
    LAY.geo = g
    LAY:Wide(g.w, g.h)
    local s = LAY.sheet
    LAY:Retarget(f.TitleContainer, f, s)
    LAY:Retarget(f.CloseButton or _G.InspectFrameCloseButton, f, s)
    LAY:Retarget(_G.InspectFrameTab1, f, s)
    LAY:Move(f.Inset, { { "TOPLEFT", s, "TOPLEFT", 4, -60 }, { "BOTTOMRIGHT", s, "BOTTOMRIGHT", -4, 6 } })
    LAY:PlaceSlots("Inspect", g)
    if FOREVER then
        -- off hand and ranged stay chained to the main hand; side tabs follow the wide sheet
        LAY:Move(_G.InspectMainHandSlot, { { "TOPLEFT", s, "TOPLEFT", g.weaponX, -g.weaponsTop } })
        LAY:Retarget(f.ModeTabs, f, s)
    end
    LAY:PlaceModel(_G.InspectModelFrame, g)
    LAY:Retarget(pdf.LevelTextWrapper, pdf, s)
    LAY:Retarget(pdf.ViewButton, pdf, s)
    LAY:Retarget(_G.InspectFaction, pdf, s)
    local items = _G.InspectPaperDollItemsFrame
    local talents = (items and items.InspectTalents) or pdf.InspectTalents
    if talents then LAY:Retarget(talents, items or pdf, s) end
    wideOn = true
    if wideKey ~= g.tw then BuildCfg() RefreshSlots() end
    UpdateAverage()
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
    skin:Box(f, { kind = "window", anchor = LAY and LAY.sheet or nil })
    if f.GetTitleText then
        local ok, fs = pcall(f.GetTitleText, f)
        if ok and fs then
            if US.NameTitle then
                US.NameTitle.Attach(skin, fs, function()
                    local u = _G.InspectFrame and _G.InspectFrame.unit
                    if type(u) ~= "string" or (issecretvalue and issecretvalue(u)) then return nil end
                    return u
                end)
            else
                skin:Title(fs)
            end
        end
    end
    skin:CloseButton(f.CloseButton or _G.InspectFrameCloseButton)
    for i = 1, 3 do
        local tab = _G["InspectFrameTab" .. i]
        if Usable(tab) then skin:Tab(tab) end
    end
    if FOREVER then
        -- side mode tabs (Character / PvP / Guild) like on the character sheet
        local F = CFm()
        if F and F.ModeTabStyler then
            modeTabs = modeTabs or F.ModeTabStyler(function() return SKIN end, ModeTabList, "inspf")
            modeTabs.Skin(skin)
        end
    end
end

-- own font string for the average item level (compact layout / WoW Forever)
local function AvgText(pdf)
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

local function SkinPaperDoll(skin)
    local pdf = _G.InspectPaperDollFrame
    if not Usable(pdf) then return end
    for _, n in ipairs(MODEL_ART) do
        local r = _G[n]
        if type(r) == "table" and r.SetAlpha then skin:KeepFaded(r) end   -- Blizzard re-alphas the backdrop
    end
    if _G.InspectLevelText then skin:Text(_G.InspectLevelText) end
    if pdf.ViewButton then skin:Button(pdf.ViewButton) end
    local items = _G.InspectPaperDollItemsFrame
    local talents = (items and items.InspectTalents) or pdf.InspectTalents
    if talents then skin:Button(talents) end
    for btn in pairs(slotOf) do
        if Usable(btn) then
            local F = FOREVER and CFm()
            if F and F.SkinSlot then
                F.SkinSlot(skin, btn)               -- Forever slot art (gear slot border frame)
            else
                skin:FadeRegions(btn, { layers = { BACKGROUND = true } })
                skin:ItemButton(btn)
            end
        end
    end
    if FOREVER then
        SkinModelControls(skin)
        SkinPages(skin)
    end
    AvgText(pdf)
end

-- INSPECT_READY (listened to only): the inspected items are readable now
local function OnInspectReady(_, _, guid)
    readyGuid = PlainString(guid)
    local f = _G.InspectFrame
    if SKIN and SKIN:IsActive() and Usable(f) and f:IsShown() then UpdateAverage() end
end

local function OnItemDataLoaded()
    local f = _G.InspectFrame
    if SKIN and SKIN:IsActive() and Usable(f) and f:IsShown() then UpdateAverage() end
end

-------------------------------------------------------------------------------
-- Registration
-------------------------------------------------------------------------------
SKIN = US:RegisterSkin({
    key = "inspect", label = "Inspect", order = 21,
    -- Retail: as before (retailOnly); WoW Forever: own path (FOREVER branches above)
    retailOnly = (not FOREVER) or nil,
    clients = FOREVER and { forever = true } or nil,
    desc = FOREVER and "Inspect window: item name, item level, enchant and gem overlays, average item level."
        or "Inspect window with item level, upgrade track, enchant and gem overlays.",
    group = "windows",
    addon = "Blizzard_InspectUI",
    default = "gravity",
    v1 = (not FOREVER) and "uiimprovements.character.inspectEnabled" or nil, v1Default = true,
    defaults = {
        panelScale = 1,
        titleClassColor = true, titleSize = 13, -- name in the title (US.NameTitle, Character.lua)
        showAvgItemLevel = true,
        showItemName = true, showItemLevel = true, showEnchants = true, showGems = true,
        showBackdrops = true, backdropFixedColor = false, backdropColor = { 0, 0, 0, 0.4 },
        slotTextSize = 10,
        enchantClassColor = false, enchantTextColor = { 0, 0.573, 0.988, 1 },
        noEnchantTextColor = { 0.5, 0.5, 0.5, 1 },
        upgradeTrackColor = { 0.98, 0.6, 0.35, 1 },
        wideLayout = true,               -- slot lanes + model lane + header
        slotTextWidth = 120,
        showMythicPlus = true,           -- Mythic+ rating of the inspected player (tooltip: best runs)
    },
    note = FOREVER and ("WoW Forever: the same look and wide layout as the character sheet. Uses Blizzard's inspect "
        .. "data (no extra inspect requests); overlays and the average item level fill in once the server has sent "
        .. "the items. Wide layout: the styled area extends to the right of Blizzard's window size. The PvP and "
        .. "Guild pages keep Blizzard's content.")
        or ("Uses Blizzard's inspect data (no extra inspect requests); overlays, item level and Mythic+ rating "
        .. "fill in once the server has sent them. Inside instances some data can be hidden by the game - those "
        .. "parts stay empty. Wide layout: the styled area extends to the right of Blizzard's window size. "
        .. "The PvP and Guild tabs keep Blizzard's content."),

    setup = function(skin)
        if FOREVER then
            -- own average item level: INSPECT_READY tells when the items are
            -- readable (listened to only), item data arriving later re-reads it
            GUI:RegisterEvent("INSPECT_READY", owner, OnInspectReady)
            GUI:On("ITEMLEVEL_DATA_LOADED", owner, OnItemDataLoaded)
            for _, tab in ipairs(ModeTabList()) do
                if type(tab.SetChecked) == "function" then
                    skin:SecureHook(tab, "SetChecked", function(t, checked)
                        if modeTabs then modeTabs.Update(t, checked) end
                    end, "inspf-mode")
                end
            end
        end
        local SO = US.SlotOverlay
        local F = FOREVER and CFm()
        if F and F.SLOTS then
            -- Forever slot sides (ranged slot, off hand lines above / below)
            for _, s in ipairs(F.SLOTS) do
                local btn = _G["Inspect" .. s[1] .. "Slot"]
                if Usable(btn) then slotOf[btn] = { id = s[2], side = s[3] } end
            end
        elseif SO then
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
            skin:HookScript(pdf, "OnShow", Relayout, "inspect-layout-show")
            skin:HookScript(pdf, "OnHide", Relayout, "inspect-layout-hide")
        end
    end,

    apply = function(skin)
        if not Usable(_G.InspectFrame) then return end
        local db = skin:DB()
        if US.CharLayout and not LAY then LAY = US.CharLayout.New(_G.InspectFrame) end
        BuildCfg()
        SkinWindow(skin)
        SkinPaperDoll(skin)
        ApplyScale(skin, db.panelScale)
        wideKey = nil
        Relayout()
        RefreshSlots()
        UpdateAverage()
    end,

    restore = function(skin)
        if US.SlotOverlay then US.SlotOverlay.HideAll("inspect") end
        if LAY then
            LAY:RestoreAll()
            LAY:Narrow()
        end
        wideOn, wideKey = false, nil
        RestoreScale(skin)
    end,

    options = function(L, ref, H)
        local S = L:Section("Inspect")
        if FOREVER then
            -- WoW Forever: like the Forever character sheet (no Mythic+, no upgrade tracks)
            H.Note(S, "Background color and opacity: \"Own background color\" above (otherwise the global background).")
            S:Slider("Panel scale", 0.5, 1.5, 0.05, H.Get(ref, "panelScale"), H.Set(ref, "panelScale"),
                "Scale of the inspect window (applied out of combat).", W.PCT)
            if US.NameTitle then US.NameTitle.Options(S, ref, H) end
            S:Toggle("Wide layout", H.Get(ref, "wideLayout"), H.Set(ref, "wideLayout"),
                "Room for the slot texts next to the slots, the model in its own lane and the weapons in a row below "
                .. "it. Off: Blizzard's compact layout.")
            S:Slider("Slot text width", 90, 200, 5, H.Get(ref, "slotTextWidth"), H.Set(ref, "slotTextWidth"),
                "Width of the texts next to the slot columns (the weapon texts fit into the room they have).", W.PX)
            S:Toggle("Average item level", H.Get(ref, "showAvgItemLevel"), H.Set(ref, "showAvgItemLevel"),
                "Average item level of the inspected player (header in the wide layout): every equipped item except "
                .. "shirt and tabard counts, a two-handed weapon twice.")

            S = L:Section("Slot Overlays")
            S:Toggle("Item name", H.Get(ref, "showItemName"), H.Set(ref, "showItemName"), "Item name in its quality color.")
            S:Toggle("Item level", H.Get(ref, "showItemLevel"), H.Set(ref, "showItemLevel"))
            S:Toggle("Enchant status", H.Get(ref, "showEnchants"), H.Set(ref, "showEnchants"),
                "Enchant, or \"No Enchant\" on enchantable slots (at max level).")
            S:Toggle("Gem indicators", H.Get(ref, "showGems"), H.Set(ref, "showGems"), "Socketed gems and empty sockets.")
            S:Toggle("Item color backdrop", H.Get(ref, "showBackdrops"), H.Set(ref, "showBackdrops"),
                "Soft bar behind the texts in the item quality color.")
            local fbd = function() return ref().showBackdrops end
            S:DependsOn(S:Toggle("Fixed backdrop color", H.Get(ref, "backdropFixedColor"), H.Set(ref, "backdropFixedColor"),
                "One color for every backdrop instead of the item quality color."), fbd)
            S:DependsOn(S:Color("Backdrop color", H.CGet(ref, "backdropColor"), H.CSet(ref, "backdropColor"), true),
                function() return fbd() and ref().backdropFixedColor end)
            S:Slider("Slot font size", 6, 14, 1, H.Get(ref, "slotTextSize"), H.Set(ref, "slotTextSize"))

            S = L:Section("Text Colors")
            S:Toggle("Enchant class color", H.Get(ref, "enchantClassColor"), H.Set(ref, "enchantClassColor"),
                "Class color of the inspected player.")
            S:DependsOn(S:Color("Enchant color", H.CGet(ref, "enchantTextColor"), H.CSet(ref, "enchantTextColor")),
                function() return not ref().enchantClassColor end)
            S:Color("No enchant color", H.CGet(ref, "noEnchantTextColor"), H.CSet(ref, "noEnchantTextColor"))
            return
        end
        H.Note(S, "Background color and opacity: \"Own background color\" above (otherwise the global background).")
        S:Slider("Panel scale", 0.5, 1.5, 0.05, H.Get(ref, "panelScale"), H.Set(ref, "panelScale"),
            "Scale of the inspect window (applied out of combat).", W.PCT)
        if US.NameTitle then US.NameTitle.Options(S, ref, H) end
        local wide = function() return ref().wideLayout end
        S:Toggle("Wide layout", H.Get(ref, "wideLayout"), H.Set(ref, "wideLayout"),
            "Room for the slot texts next to the slots and the model in its own lane. Off: Blizzard's compact layout.")
        S:DependsOn(S:Slider("Slot text width", 90, 200, 5, H.Get(ref, "slotTextWidth"), H.Set(ref, "slotTextWidth"),
            "Width of the text lane next to each slot column (wide layout).", W.PX), wide)
        S:Toggle("Average item level", H.Get(ref, "showAvgItemLevel"), H.Set(ref, "showAvgItemLevel"),
            "Average item level of the inspected player (header in the wide layout).")
        S:DependsOn(S:Toggle("Mythic+ rating", H.Get(ref, "showMythicPlus"), H.Set(ref, "showMythicPlus"),
            "Mythic+ rating of the inspected player; hover for the best run per dungeon (wide layout)."), wide)

        S = L:Section("Slot Overlays")
        S:Toggle("Item name", H.Get(ref, "showItemName"), H.Set(ref, "showItemName"))
        S:Toggle("Item level & upgrade track", H.Get(ref, "showItemLevel"), H.Set(ref, "showItemLevel"))
        S:Toggle("Enchant status", H.Get(ref, "showEnchants"), H.Set(ref, "showEnchants"),
            "Enchant name, or \"No Enchant\" on enchantable slots (at max level).")
        S:Toggle("Gem indicators", H.Get(ref, "showGems"), H.Set(ref, "showGems"))
        S:Toggle("Item color backdrop", H.Get(ref, "showBackdrops"), H.Set(ref, "showBackdrops"),
            "Soft bar behind the texts in the item quality color.")
        local bd = function() return ref().showBackdrops end
        S:DependsOn(S:Toggle("Fixed backdrop color", H.Get(ref, "backdropFixedColor"), H.Set(ref, "backdropFixedColor"),
            "One color for every backdrop instead of the item quality color."), bd)
        S:DependsOn(S:Color("Backdrop color", H.CGet(ref, "backdropColor"), H.CSet(ref, "backdropColor"), true),
            function() return bd() and ref().backdropFixedColor end)
        S:Slider("Slot font size", 6, 14, 1, H.Get(ref, "slotTextSize"), H.Set(ref, "slotTextSize"),
            "Up to 13 in the wide layout (three lines per slot).")

        S = L:Section("Text Colors")
        S:Toggle("Enchant class color", H.Get(ref, "enchantClassColor"), H.Set(ref, "enchantClassColor"),
            "Class color of the inspected player.")
        S:DependsOn(S:Color("Enchant color", H.CGet(ref, "enchantTextColor"), H.CSet(ref, "enchantTextColor")),
            function() return not ref().enchantClassColor end)
        S:Color("No enchant color", H.CGet(ref, "noEnchantTextColor"), H.CSet(ref, "noEnchantTextColor"))
        S:Color("Upgrade track color", H.CGet(ref, "upgradeTrackColor"), H.CSet(ref, "upgradeTrackColor"))
    end,
})
