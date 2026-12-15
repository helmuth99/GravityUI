-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Character Sheet, WoW Forever path
-- Forever's own CharacterFrame (paper doll with a collapsible right pane,
-- mode tabs on the right side, stats pane as a ScrollBox, reputation, skills,
-- PvP and currency pages) in the GravityUI look. Driven by the "character"
-- skin of Skins\Character.lua (setup / apply / restore / options branch here
-- on WoW Forever). The slot overlays come from US.SlotOverlay (Character.lua,
-- unit based) with Forever's slot sides; the wide layout, Mythic+ and the own
-- stats panel stay retail only.
--
--   window       flat box, portrait / pane art faded, title + level text in
--                the theme font, flat close button, right pane toggle as a
--                page button (direction follows the collapse state)
--   mode tabs    CharacterFrameModeTab1..6: flat boxes, accent bar on the
--                selected one (Blizzard's tab art faded, icon kept)
--   paper doll   item slots (cropped icon, quality border), model backdrop
--                faded, model control buttons flat, sidebar tabs flat with an
--                accent underline, equipment manager / titles panes
--   stats        CharacterStatsPaneScrollBox (+ pet): banner art faded, header
--                text in the header color with an underline, rows in the
--                theme font (row stylers shared with the retail path)
--   pages        reputation / skills / currency lists (scroll bar, header
--                rows, texts) and the detail side panes
--
-- EllesmereUI Blizzard Skins styles this window on Forever: while it does
-- (loaded, its Character Sheet skin on and not "Blizz Default", window skins
-- not killed) the skin stays off (CF.Blocked, used by the skin's Wanted).
-- Hooks only, no fields on Blizzard frames, Blizzard art only faded.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
local W = GUI.Widgets
if not US then return end
if not GUI.isForever then return end

local U = GUI.Utils
local T = GUI.Theme

local pcall, type, pairs, ipairs, rawget, tonumber = pcall, type, pairs, ipairs, rawget, tonumber
local Usable = US.Usable
local NewTex = US.NewTex

local CF = {}
US.CharacterForever = CF

local SKIN                              -- the "character" skin (set in Setup / Apply)
local LAY                               -- wide layout instance (US.CharLayout, own sheet)
local owner = {}                        -- event owner token
local sideLines = U.WeakTable()         -- sidebar tab -> accent underline
local catLines = U.WeakTable()          -- side pane category row -> underline

local function Shared() return US.CharShared or {} end

-------------------------------------------------------------------------------
-- EllesmereUI Blizzard Skins (read only: its saved settings and its kill
-- switch; it latches the sheet style at login, changes need a reload there)
-------------------------------------------------------------------------------
local EUI_ADDON = "EllesmereUIBlizzardSkin"

function CF.Blocked()
    if not (C_AddOns and C_AddOns.IsAddOnLoaded) then return false end
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, EUI_ADDON)
    if not (ok and loaded) then return false end
    local db = rawget(_G, "EllesmereUIDB")
    if type(db) == "table" then
        -- its Character Sheet skin is off
        if db.themedCharacterSheet == false then return false end
        -- "Blizz Default": Blizzard's sheet, only text beside the slots
        local styles = db.blizzWindowSkinStyles
        if type(styles) == "table" and styles.charsheet == "blizzard" then return false end
    end
    -- its master switch for all window skins
    local eui = rawget(_G, "EllesmereUI")
    if type(eui) == "table" and type(eui.BlizzWindowSkinsKilled) == "function" then
        local ok2, killed = pcall(eui.BlizzWindowSkinsKilled)
        if ok2 and killed == true then return false end
    end
    return true
end

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
-- Blizzard art of the Forever sheet, found by atlas (unnamed textures)
local ART = {
    ["common-framedivider"] = true,
    ["common-insideframe"] = true,
    ["common-button-list-collapseExpand"] = true,
    ["UI-Character-Info-ScrollLine"] = true,
    ["UI-Character-Info-ScrollLine-Long"] = true,
    ["UI-Character-Info-Title"] = true,
    ["UI-Character-Info-GearSlot"] = true,
    ["UI-Character-Info-GearSlotSmall"] = true,
    ["UI-Character-Info-GearSlot-Arrow"] = true,
}

local function FadeAtlas(skin, frame, deep)
    if not Usable(frame) then return end
    local regions = { frame:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r and r.GetAtlas then
            local ok, atlas = pcall(r.GetAtlas, r)
            if ok and type(atlas) == "string" and ART[atlas] then skin:Fade(r) end
        end
    end
    if deep then
        local children = { frame:GetChildren() }
        for i = 1, #children do FadeAtlas(skin, children[i], false) end
    end
end

local function AccentBar()
    local ab = US:DB().accentBar or {}
    local r, g, b = US.ColorMode(ab.color, ab.custom)
    return (ab.enabled and ab.tabs) and true or false, r, g, b, ab.size or 2
end

local function Each(list, fn)
    for _, v in ipairs(list) do fn(v) end
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local function SkinTitle(skin)
    local f = _G.CharacterFrame
    if not Usable(f) then return end
    local fs
    if type(f.GetTitleText) == "function" then
        local ok, res = pcall(f.GetTitleText, f)
        if ok then fs = res end
    end
    fs = fs or _G.CharacterFrameTitleText
    if Usable(fs) then
        -- class color only while the character page shows (the other pages
        -- put their own name into the same title - those stay white)
        local function Unit()
            local pd = _G.PaperDollFrame
            if pd and pd:IsShown() then return "player" end
            return nil
        end
        if US.NameTitle then US.NameTitle.Attach(skin, fs, Unit) else skin:Title(fs) end
    end
end

-- right pane toggle: chevron left while the pane is open, right while collapsed
local function ToggleButton(skin)
    local f = _G.CharacterFrame
    local btn = Usable(f) and f.RightPaneToggleButton
    if not Usable(btn) then return end
    local collapsed = false
    if type(f.IsRightPaneCollapsed) == "function" then
        local ok, c = pcall(f.IsRightPaneCollapsed, f)
        collapsed = ok and c == true
    end
    skin:PageButton(btn, not collapsed, { inset = { 4, 4, 4, 4 } })
end

local function SkinWindow(skin)
    local f = _G.CharacterFrame
    skin:StripFrame(f)
    skin:Box(f, { kind = "window", anchor = LAY and LAY.sheet or nil })
    SkinTitle(skin)
    skin:CloseButton(f.CloseButton or _G.CharacterFrameCloseButton)
    if Usable(f.LeftPaneHost) then
        skin:FadeRegions(f.LeftPaneHost)
        -- own surface for the paper doll, matching the right pane's inset box
        skin:Box(f.LeftPaneHost, { kind = "inset", inset = { 6, 4, 2, 6 } })
    end
    local rp = f.RightPaneHost
    if Usable(rp) then
        skin:FadeRegions(rp)                    -- pane background + stone header
        FadeAtlas(skin, rp, true)               -- divider (own child frame)
        skin:Box(rp, { kind = "inset", inset = { 4, 4, 6, 6 } })
    end
    ToggleButton(skin)
end

-------------------------------------------------------------------------------
-- Mode tabs (right side of the window)
-------------------------------------------------------------------------------
local MODE_ART = { "Background", "SelectedTexture", "TabGlow", "HighlightTexture" }
local MODE_INSET = { 0, 1, 8, 1 }   -- the tab art is transparent on its right side

local function ModeTabs()
    local f = _G.CharacterFrame
    local tabs = Usable(f) and f.ModeTabs and f.ModeTabs.Tabs
    if type(tabs) == "table" and #tabs > 0 then return tabs end
    local out = {}
    for i = 1, 6 do
        local t = _G["CharacterFrameModeTab" .. i]
        if Usable(t) then out[#out + 1] = t end
    end
    return out
end

local function TabSelected(tab)
    local st = tab.SelectedTexture
    if Usable(st) and st.IsShown then return st:IsShown() and true or false end
    return false
end

-- side mode tabs (LargeSideTabButtonTemplate) of one window: flat boxes,
-- accent bar on the selected one. Shared with the Forever inspect window
-- (Skins\Inspect.lua). getSkin() -> the skin, getTabs() -> list of tabs,
-- id: prefix of the hook ids. Returns { Skin(skin), Update(tab, checked), UpdateAll() }.
function CF.ModeTabStyler(getSkin, getTabs, id)
    local lines = U.WeakTable()         -- mode tab -> accent bar
    local M = {}

    function M.Update(tab, checked)
        local skin = getSkin()
        if not (skin and skin:IsActive()) then return end
        local line = lines[tab]
        if not line then return end
        local sel = checked
        if type(sel) ~= "boolean" then sel = TabSelected(tab) end
        local on, r, g, b, size = AccentBar()
        if sel and on then
            line:SetVertexColor(r, g, b, 1)
            line:SetWidth(GUI:Pixel(tab) * size)
            line:Show()
        else
            line:Hide()
        end
        local box = skin:GetBox(tab)
        if box then
            local pr, pg, pb = T:Color(sel and "panelLight" or "panel")
            box.bg:SetVertexColor(pr, pg, pb, sel and 1 or 0.85)
        end
        if not (tab.IsMouseOver and tab:IsMouseOver()) then skin:BoxBorder(tab, T:Color("border")) end
    end

    function M.UpdateAll()
        Each(getTabs(), function(tab) M.Update(tab) end)
    end

    function M.Skin(skin)
        for _, tab in ipairs(getTabs()) do
            if Usable(tab) then
                for _, k in ipairs(MODE_ART) do
                    local r = tab[k]
                    if type(r) == "table" and r.SetAlpha then skin:KeepFaded(r) end
                end
                skin:Box(tab, { kind = "control", inset = MODE_INSET })
                local line = lines[tab]
                if not line then
                    line = NewTex(tab, "OVERLAY", 7)
                    lines[tab] = line
                end
                skin:Own(line)
                line:ClearAllPoints()
                line:SetPoint("TOPLEFT", tab, "TOPLEFT", MODE_INSET[1] + 1, -MODE_INSET[2] - 1)
                line:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", MODE_INSET[1] + 1, MODE_INSET[4] + 1)
                skin:HookScript(tab, "OnEnter", function(t) skin:BoxBorder(t, T:Accent()) end, id .. "-mode-enter")
                skin:HookScript(tab, "OnLeave", function(t) skin:BoxBorder(t, T:Color("border")) end, id .. "-mode-leave")
            end
        end
        M.UpdateAll()
    end

    return M
end

local MT = CF.ModeTabStyler(function() return SKIN end, ModeTabs, "charf")
local UpdateModeTab, UpdateModeTabs, SkinModeTabs = MT.Update, MT.UpdateAll, MT.Skin

-------------------------------------------------------------------------------
-- Paper doll
-------------------------------------------------------------------------------
local SLOTS = { "Head", "Neck", "Shoulder", "Back", "Chest", "Shirt", "Tabard", "Wrist",
                "Hands", "Waist", "Legs", "Feet", "Finger0", "Finger1", "Trinket0", "Trinket1",
                "MainHand", "SecondaryHand", "Ranged" }

local MODEL_ART = {
    "CharacterModelFrameBackgroundTopLeft", "CharacterModelFrameBackgroundTopRight",
    "CharacterModelFrameBackgroundBotLeft", "CharacterModelFrameBackgroundBotRight",
}
local MODEL_BUTTONS = { "zoomInButton", "zoomOutButton", "rotateLeftButton", "rotateRightButton", "resetButton" }

local function SkinSlot(skin, btn)
    if not Usable(btn) then return end
    skin:FadeRegions(btn, { layers = { BACKGROUND = true } })
    if Usable(btn.BorderFrame) then skin:FadeRegions(btn.BorderFrame) end
    skin:ItemButton(btn)
end
CF.SkinSlot = SkinSlot              -- also the Forever inspect slots (same template art)

local function SkinSlots(skin)
    for _, name in ipairs(SLOTS) do SkinSlot(skin, _G["Character" .. name .. "Slot"]) end
    -- ammo: plain item button with an own arrow frame
    local ammo = _G.CharacterAmmoSlot
    if Usable(ammo) then
        SkinSlot(skin, ammo)
        local children = { ammo:GetChildren() }
        for i = 1, #children do
            local c = children[i]
            local ok, kind = pcall(c.GetObjectType, c)
            if ok and kind == "Frame" then skin:FadeRegions(c) end
        end
    end
end

local function SkinModel(skin)
    local fg = Shared().FadeGlobals
    if fg then fg(skin, MODEL_ART) end
    local ms = _G.CharacterModelScene
    if not Usable(ms) then return end
    if ms.BackgroundOverlay then skin:KeepFaded(ms.BackgroundOverlay) end
    local cf = ms.ControlFrame
    if Usable(cf) then
        for _, k in ipairs(MODEL_BUTTONS) do
            if Usable(cf[k]) then skin:Button(cf[k], { noFont = true, inset = { 1, 1, 1, 1 } }) end
        end
    end
end

-- sidebar tabs (stats / equipment manager / titles / pet) -------------------
local function UpdateSidebar()
    if not (SKIN and SKIN:IsActive()) then return end
    local on, r, g, b, size = AccentBar()
    for i = 1, 4 do
        local tab = _G["PaperDollSidebarTab" .. i]
        local line = tab and sideLines[tab]
        if line then
            local sel = tab.GetChecked and tab:GetChecked()
            line:SetVertexColor(r, g, b, 1)
            line:SetHeight(GUI:Pixel(tab) * size)
            line:SetShown((sel and on) and true or false)
        end
    end
end

local function SkinSidebar(skin)
    for i = 1, 4 do
        local tab = _G["PaperDollSidebarTab" .. i]
        if Usable(tab) then
            skin:FadeRegions(tab, { layers = { BORDER = true } })     -- tab frame art
            local ct = tab.GetCheckedTexture and tab:GetCheckedTexture()
            if ct then skin:KeepFaded(ct) end
            skin:Button(tab, { noFont = true, inset = { 2, 2, 2, 2 } })
            local line = sideLines[tab]
            if not line then
                line = NewTex(tab, "OVERLAY", 7)
                sideLines[tab] = line
            end
            skin:Own(line)
            line:ClearAllPoints()
            line:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 3, 3)
            line:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -3, 3)
        end
    end
    UpdateSidebar()
end

-- equipment manager / titles panes -------------------------------------------
local function StyleGearRow(row)
    local fn = Shared().StyleGearRow
    if fn then fn(row) end
end

local function StyleTitleRow(row)
    if row.Stripe then SKIN:Fade(row.Stripe) end
    local fn = Shared().StyleTitleRow
    if fn then fn(row) end
end

local function SkinPanes(skin)
    local pdf = _G.PaperDollFrame
    if not Usable(pdf) then return end
    local em = pdf.EquipmentManagerPane
    if Usable(em) then
        FadeAtlas(skin, em)
        if em.EquipSet then skin:Button(em.EquipSet) end
        if em.SaveSet then skin:Button(em.SaveSet) end
        local ns = em.NewSet
        if Usable(ns) then
            if ns.StateTexture then skin:KeepFaded(ns.StateTexture) end
            skin:Button(ns, { noFont = true, inset = { 2, 2, 2, 2 } })
            local regions = { ns:GetRegions() }
            for i = 1, #regions do
                local r = regions[i]
                local ok, kind = pcall(r.GetObjectType, r)
                if ok and kind == "FontString" then skin:Text(r) end
            end
        end
        if em.ScrollBar then skin:ScrollBar(em.ScrollBar) end
        skin:EachRow(em.ScrollBox, StyleGearRow)
    end
    local tp = pdf.TitleManagerPane
    if Usable(tp) then
        FadeAtlas(skin, tp)
        if tp.ScrollBar then skin:ScrollBar(tp.ScrollBar) end
        skin:EachRow(tp.ScrollBox, StyleTitleRow)
    end
end

-- stats pane (ScrollBox variant; header / stat rows from the retail stylers) --
local function StyleStatElement(row)
    local fn = Shared().StyleStatElement
    if fn then fn(row) end
end

local function SkinStats(skin)
    for _, name in ipairs({ "CharacterStatsPaneScrollBox", "CharacterStatsPanePetScrollBox" }) do
        local sb = _G[name]
        if Usable(sb) then
            skin:FadeRegions(sb)                -- inside frame, scroll line, class background
            if sb.ScrollBar then skin:ScrollBar(sb.ScrollBar) end
            skin:EachRow(sb.ScrollBox, StyleStatElement)
        end
    end
end

local function SkinPaperDoll(skin)
    local pdf = _G.PaperDollFrame
    if Usable(pdf) and Usable(pdf.TopBackgroundStripHost) then skin:FadeRegions(pdf.TopBackgroundStripHost) end
    if _G.CharacterLevelText then skin:Text(_G.CharacterLevelText) end
    if _G.PetCharacterLevelText then skin:Text(_G.PetCharacterLevelText) end
    SkinModel(skin)
    SkinSlots(skin)
    SkinSidebar(skin)
    SkinPanes(skin)
    SkinStats(skin)
end

-------------------------------------------------------------------------------
-- Pages: reputation, skills, currency (+ their detail side panes), PvP pane
-------------------------------------------------------------------------------
local function HeaderStyle()
    local db = SKIN:DB()
    local hc = Shared().HeaderColor
    local r, g, b = 0, 0.573, 0.988
    if hc then r, g, b = hc(db) end
    return r, g, b, U.Clamp(tonumber(db.headerTextSize) or 12, 6, 24)
end

local function StyleListRow(row)
    local skin = SKIN
    local c = row.Content
    if c then
        if c.Name then skin:Text(c.Name) end
        if c.Count then skin:Text(c.Count) end
        if c.CurrencyIcon then skin:Icon(c.CurrencyIcon, { parent = c }) end
        return
    end
    FadeAtlas(skin, row)                        -- header bar art
    if row.Name then
        local fn = Shared().StyleHeaderRow
        if fn then fn(row) else skin:Text(row.Name) end
    elseif row.Text then
        skin:Text(row.Text)
    end
end

local function SkinList(skin, frame)
    if not Usable(frame) then return end
    if frame.filterDropdown then skin:Dropdown(frame.filterDropdown) end
    if frame.ScrollBar then skin:ScrollBar(frame.ScrollBar) end
    if Usable(frame.ScrollBox) then
        FadeAtlas(skin, frame.ScrollBox, true)  -- scroll lines (own child frames)
        skin:EachRow(frame.ScrollBox, StyleListRow)
    end
end

-- side pane rows are pooled: style them after every layout
local function StylePaneRows(pane)
    if not (SKIN and SKIN:IsActive()) then return end
    local skin = SKIN
    local content = pane.Content
    if not Usable(content) then return end
    local hr, hg, hb, hs = HeaderStyle()
    local children = { content:GetChildren() }
    for i = 1, #children do
        local row = children[i]
        if Usable(row) then
            if row.Background and row.Label then
                -- category banner
                skin:Fade(row.Background)
                skin:Text(row.Label, { size = hs, color = { hr, hg, hb } })
                local line = catLines[row]
                if not line then
                    line = NewTex(row, "ARTWORK")
                    catLines[row] = line
                end
                skin:Own(line)
                line:ClearAllPoints()
                line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 12, 6)
                line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -12, 6)
                line:SetHeight(GUI:Pixel(row))
                line:SetVertexColor(hr, hg, hb, 0.4)
                line:Show()
            else
                if row.IconSlot then skin:Fade(row.IconSlot) end
                if row.Icon then skin:Icon(row.Icon, { parent = row }) end
                if row.Label then skin:Text(row.Label) end
                if row.Value then skin:Text(row.Value) end
            end
        end
    end
end

local PANE_CHECKS = { "AtWarCheckbox", "MakeInactiveCheckbox", "WatchFactionCheckbox", "InactiveCheckbox", "BackpackCheckbox" }

local function SkinPane(skin, pane)
    if not Usable(pane) then return end
    if pane.Divider then skin:Fade(pane.Divider) end
    if pane.Title then skin:Title(pane.Title) end
    if pane.Subtitle then skin:Text(pane.Subtitle) end
    if pane.EmptyText then skin:Text(pane.EmptyText) end
    if pane.DescriptionScrollBar then skin:ScrollBar(pane.DescriptionScrollBar) end
    for _, k in ipairs(PANE_CHECKS) do
        local cb = pane[k]
        if Usable(cb) then
            skin:CheckBox(cb)
            if cb.Label then skin:Text(cb.Label) end
        end
    end
    if pane.ViewRenownButton then skin:Button(pane.ViewRenownButton) end
    if pane.CurrencyTransferToggleButton then skin:Button(pane.CurrencyTransferToggleButton) end
    skin:SecureHook(pane, "LayoutRows", StylePaneRows, "charf-pane")
    StylePaneRows(pane)
end

local function SkinPages(skin)
    local rf = _G.ReputationFrame
    if Usable(rf) then
        SkinList(skin, rf)
        SkinPane(skin, rf.ReputationDetailFrame)
    end
    local sf = _G.SkillsFrame
    if Usable(sf) then
        SkinList(skin, sf)
        SkinPane(skin, sf.SkillDetailFrame)
    end
    local pf = _G.PVPRankFrame
    if Usable(pf) then SkinPane(skin, pf.DetailFrame) end
end

-- currency (Blizzard_TokenUI, may load later)
local function SkinToken(skin)
    local tf = _G.TokenFrame
    if not Usable(tf) then return end
    SkinList(skin, tf)
    SkinPane(skin, tf.DetailFrame or _G.TokenDetailFrame)
end

-------------------------------------------------------------------------------
-- Slot overlays (US.SlotOverlay from Skins\Character.lua, unit based):
-- item name, item level, enchant / missing enchant, gems, durability.
--   left column   text to the right       right column  text to the left
--   main hand     text to the left        off hand      lines above the slot
--   ranged        text to the right, past the ammo slot
-- Read on PLAYER_EQUIPMENT_CHANGED (+ Blizzard's slot update), when the
-- window opens and once missing item data has loaded; durability on
-- UPDATE_INVENTORY_DURABILITY. No OnUpdate.
-------------------------------------------------------------------------------
local S_MAIN, S_OFF, S_RANGED = INVSLOT_MAINHAND or 16, INVSLOT_OFFHAND or 17, INVSLOT_RANGED or 18

-- button suffix, inventory slot, overlay side (also usable for a Forever
-- inspect sheet: SO.Update(button, unit, slot, side, cfg))
CF.SLOTS = {
    { "Head", INVSLOT_HEAD or 1, "left" },
    { "Neck", INVSLOT_NECK or 2, "left" },
    { "Shoulder", INVSLOT_SHOULDER or 3, "left" },
    { "Back", INVSLOT_BACK or 15, "left" },
    { "Chest", INVSLOT_CHEST or 5, "left" },
    { "Shirt", INVSLOT_BODY or 4, "left" },
    { "Tabard", INVSLOT_TABARD or 19, "left" },
    { "Wrist", INVSLOT_WRIST or 9, "left" },
    { "Hands", INVSLOT_HAND or 10, "right" },
    { "Waist", INVSLOT_WAIST or 6, "right" },
    { "Legs", INVSLOT_LEGS or 7, "right" },
    { "Feet", INVSLOT_FEET or 8, "right" },
    { "Finger0", INVSLOT_FINGER1 or 11, "right" },
    { "Finger1", INVSLOT_FINGER2 or 12, "right" },
    { "Trinket0", INVSLOT_TRINKET1 or 13, "right" },
    { "Trinket1", INVSLOT_TRINKET2 or 14, "right" },
    { "MainHand", S_MAIN, "mainhand" },
    { "SecondaryHand", S_OFF, "above" },
    { "Ranged", S_RANGED, "ranged" },
}

-- slots that take a permanent enchant on Forever (shields do, held items not)
CF.ENCHANTABLE = {
    [INVSLOT_HEAD or 1] = true, [INVSLOT_SHOULDER or 3] = true, [INVSLOT_BACK or 15] = true,
    [INVSLOT_CHEST or 5] = true, [INVSLOT_WRIST or 9] = true, [INVSLOT_HAND or 10] = true,
    [INVSLOT_LEGS or 7] = true, [INVSLOT_FEET or 8] = true, [S_MAIN] = true, [S_OFF] = true,
}
local OFFHAND_BLOCK = { INVTYPE_HOLDABLE = true }
CF.OFFHAND_BLOCK = OFFHAND_BLOCK

local cfg                               -- overlay settings snapshot
local slotOf = U.WeakTable()            -- slot button -> { id, side }
local wideOn = false                    -- wide layout active (paper doll shown, option on)
local wideKey                           -- geometry the overlay settings were built for
local widthOrig = U.WeakTable()         -- Blizzard frame -> original width (wide layout)

local function SO() return US.SlotOverlay end

-- the wide layout puts the off hand lines below the weapon row
local WIDE_SIDE = { [S_OFF] = "below" }

local function SlotUpdate(btn)
    local s = slotOf[btn]
    local so = SO()
    if not (s and cfg and so and SKIN and SKIN:IsActive()) then return end
    local side = (cfg.sideBySlot and cfg.sideBySlot[s.id]) or s.side
    so.Update(btn, "player", s.id, side, cfg)
end

local function RefreshSlots()
    for btn in pairs(slotOf) do SlotUpdate(btn) end
end

-- room between a point and the left pane's edges (nil: not laid out yet)
local function Room(a, b, pad)
    if type(a) ~= "number" or type(b) ~= "number" then return nil end
    return b - a - pad
end

local function AmmoGap()
    local rg, ammo = _G.CharacterRangedSlot, _G.CharacterAmmoSlot
    if not (Usable(ammo) and ammo:IsShown() and Usable(rg)) then return 4 end
    local r1, r2 = ammo:GetRight(), rg:GetRight()
    if type(r1) == "number" and type(r2) == "number" and r1 > r2 then return r1 - r2 + 4 end
    return 50
end

local function BuildCfg()
    local so = SO()
    if not (so and SKIN) then cfg = nil return end
    local db = SKIN:DB()
    local c = so.Config(db, "character")
    local tw = U.Clamp(tonumber(db.slotTextWidth) or 120, 90, 200)
    c.textWidth, c.weaponTextWidth = tw, tw
    c.enchantable, c.offhandBlock = CF.ENCHANTABLE, OFFHAND_BLOCK
    c.onPending = SlotUpdate
    local gap = AmmoGap()
    c.rangedGap = gap
    local w = {}
    local Lm = US.CharLayout
    if wideOn and LAY and LAY.geo and Lm then
        -- wide layout: lanes next to the columns, weapon texts beside / below
        -- the weapon row (room from the geometry, see Relayout)
        local g = LAY.geo
        c.textWidth, c.weaponTextWidth = g.tw - 6, g.tw - 6
        c.size = math.min(c.size, 13)               -- three lines must fit the slot pitch
        c.sideBySlot = WIDE_SIDE
        w.mainhand = g.weaponX - 4 - Lm.MARGIN
        w.ranged = g.dollW - Lm.MARGIN - (g.weaponX + 3 * Lm.SLOT + 12 + gap)
        w.below = g.tw
        for k, v in pairs(w) do w[k] = U.Clamp(v, 50, g.tw) end
    else
        -- Blizzard's layout: room inside the left pane
        local f = _G.CharacterFrame
        local pane = Usable(f) and f.LeftPaneHost
        local mh, rg = _G.CharacterMainHandSlot, _G.CharacterRangedSlot
        if Usable(pane) then
            if Usable(mh) then w.mainhand = Room(pane:GetLeft(), mh:GetLeft(), 4 + 6) end
            if Usable(rg) then w.ranged = Room(rg:GetRight(), pane:GetRight(), gap + 6) end
        end
        -- off hand lines between the two slot columns' text lanes
        local lc, rc = _G.CharacterWristSlot, _G.CharacterTrinket1Slot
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
    cfg = c
end

-------------------------------------------------------------------------------
-- Wide layout (US.CharLayout, same technique as retail): an own sheet frame
-- defines the styled area (wider than the window on the paper doll), the
-- window's own size stays Blizzard's (the UI panel manager reads it). Slot
-- columns move out to give the overlay texts their lanes, the model gets the
-- middle lane, the three weapons a row below it. Moved Blizzard frames keep
-- their original anchors / width (saved, restored on narrow / off). No
-- secure frames are involved (window, panes, slots, model scene).
-------------------------------------------------------------------------------
local function SetWidth(frame, w)
    if not Usable(frame) then return end
    if widthOrig[frame] == nil then
        local cur = frame:GetWidth()
        widthOrig[frame] = (type(cur) == "number") and cur or false
    end
    frame:SetWidth(w)
end

local function RestoreWidths()
    for frame, w in pairs(widthOrig) do
        if Usable(frame) and type(w) == "number" then frame:SetWidth(w) end
        widthOrig[frame] = nil
    end
end

local function Collapsed(f)
    if type(f.IsRightPaneCollapsed) ~= "function" then return false end
    local ok, c = pcall(f.IsRightPaneCollapsed, f)
    return ok and c == true
end

local function Narrow()
    if LAY then
        LAY:RestoreAll()
        LAY:Narrow()
    end
    RestoreWidths()
    wideOn = false
end

-- header of the wide layout: average item level of the equipped items
-- (Blizzard's value where there is one, else the own average - shared with
-- the retail path); no Mythic+ rating on Forever
local function UpdateHeader()
    if not (SKIN and SKIN:IsActive() and LAY and wideOn and LAY.geo) then return end
    local text, color
    if SKIN:DB().showItemLevelHeader ~= false then
        local fn = Shared().HeaderItemLevel
        if fn then text, color = fn() end
    end
    LAY:UpdateHeader(LAY.geo, text, color, nil)
    -- the left pane (with its inset box) covers the header area here: keep the
    -- own header frame above it
    local h, f = LAY.header, _G.CharacterFrame
    local lp = Usable(f) and f.LeftPaneHost
    if h and Usable(lp) then
        local lvl = lp:GetFrameLevel()
        if type(lvl) == "number" and (h:GetFrameLevel() or 0) <= lvl + 2 then h:SetFrameLevel(lvl + 5) end
    end
end

local function Relayout()
    if not (SKIN and SKIN:IsActive()) then return end
    local Lm = US.CharLayout
    local f, pd = _G.CharacterFrame, _G.PaperDollFrame
    if not (Lm and LAY and Usable(f) and Usable(pd)) then return end
    local db = SKIN:DB()
    if db.wideLayout == false or not pd:IsShown() then
        if wideOn or wideKey then
            Narrow()
            wideKey = nil
            BuildCfg()
            RefreshSlots()
        end
        return
    end
    local g = Lm.Geometry(db.slotTextWidth, false)
    -- weapon row: main hand, off hand, ranged (+ ammo) centered below the model;
    -- room for three off hand lines below it
    local size = math.min(U.Clamp(tonumber(db.slotTextSize) or 10, 6, 24), 13)
    g.weaponX = math.floor(g.dollW / 2 - 1.5 * Lm.SLOT - 6)
    local fh = f:GetHeight()
    fh = (type(fh) == "number") and fh or 0
    g.h = math.max(fh, g.weaponsTop + Lm.SLOT + 3 * (size + 2) + 12)
    local rp = f.RightPaneHost
    local rw = Usable(rp) and rp:GetWidth() or 233
    rw = (type(rw) == "number") and rw or 233
    local w = g.dollW + (Collapsed(f) and 0 or rw)
    LAY.geo = g
    LAY:Wide(w, g.h)
    local s = LAY.sheet
    LAY:Retarget(f.TitleContainer, f, s)
    LAY:Retarget(f.CloseButton or _G.CharacterFrameCloseButton, f, s)
    LAY:Retarget(f.ModeTabs, f, s)
    -- the left pane carries the right pane, level line, toggle button and the
    -- model controls (all anchored to it)
    local lp = f.LeftPaneHost
    if Usable(lp) then
        LAY:Move(lp, { { "TOPLEFT", s, "TOPLEFT", 0, -20 }, { "BOTTOMLEFT", s, "BOTTOMLEFT", 0, 0 } })
        SetWidth(lp, g.dollW)
    end
    LAY:PlaceSlots("Character", g)
    -- off hand, ranged and ammo stay chained to the main hand
    LAY:Move(_G.CharacterMainHandSlot, { { "TOPLEFT", s, "TOPLEFT", g.weaponX, -g.weaponsTop } })
    LAY:PlaceModel(_G.CharacterModelScene, g)
    wideOn = true
    local key = g.tw .. ":" .. size
    if wideKey ~= key then
        wideKey = key
        BuildCfg()
        RefreshSlots()
    end
    UpdateHeader()
end
CF.Relayout = Relayout

local function OnEquipmentChanged(_, _, slot)
    if not (SKIN and SKIN:IsActive()) then return end
    local f = _G.CharacterFrame
    if not (Usable(f) and f:IsShown()) then return end     -- read again on open
    slot = tonumber(slot)
    for btn, s in pairs(slotOf) do
        if not slot or s.id == slot then SlotUpdate(btn) end
    end
    UpdateHeader()
end

local function OnDurability()
    local so = SO()
    if not (so and cfg and SKIN and SKIN:IsActive()) then return end
    local f = _G.CharacterFrame
    if not (Usable(f) and f:IsShown()) then return end
    for btn, s in pairs(slotOf) do so.UpdateDurability(btn, s.id, cfg) end
end

local function OnFrameShow(f)
    -- Forever's paper doll sits on absolute frame levels (slots 100, model
    -- 50) while the window background stays on the window's own level: bring
    -- the window to the front of its strata so frames in between (e.g. a quest
    -- tracker) cannot show through the background
    if Usable(f) and not InCombatLockdown() then pcall(f.Raise, f) end
    BuildCfg()          -- geometry of the weapon row
    Relayout()
    RefreshSlots()
end

-------------------------------------------------------------------------------
-- Entry points (called by the "character" skin in Skins\Character.lua)
-------------------------------------------------------------------------------
function CF.Setup(skin)
    SKIN = skin
    local f = _G.CharacterFrame
    if Usable(f) then
        skin:SecureHook(f, "UpdateRightPaneToggleButton", function() ToggleButton(skin) end, "charf-toggle")
        -- SetTitleColor on every page switch: our title color again
        skin:SecureHook(f, "RefreshDisplay", function()
            SkinTitle(skin)
            UpdateModeTabs()
            Relayout()          -- right pane collapsed / expanded, page switch
        end, "charf-refresh")
    end
    if Usable(_G.PaperDollFrame) then
        skin:HookScript(_G.PaperDollFrame, "OnShow", Relayout, "charf-layout-show")
        skin:HookScript(_G.PaperDollFrame, "OnHide", Relayout, "charf-layout-hide")
    end
    for _, tab in ipairs(ModeTabs()) do
        skin:SecureHook(tab, "SetChecked", UpdateModeTab, "charf-mode")
    end
    skin:SecureHook("PaperDollFrame_UpdateSidebarTabs", UpdateSidebar, "charf-sidebar")
    -- slot overlays
    for _, s in ipairs(CF.SLOTS) do
        local btn = _G["Character" .. s[1] .. "Slot"]
        if Usable(btn) then slotOf[btn] = { id = s[2], side = s[3] } end
    end
    skin:SecureHook("PaperDollItemSlotButton_Update", SlotUpdate, "charf-slot")
    if Usable(f) then skin:HookScript(f, "OnShow", OnFrameShow, "charf-show") end
    GUI:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", owner, OnEquipmentChanged)
    GUI:RegisterEvent("UPDATE_INVENTORY_DURABILITY", owner, OnDurability)
    -- own average item level waited for item data
    GUI:On("ITEMLEVEL_DATA_LOADED", owner, function()
        local cf = _G.CharacterFrame
        if Usable(cf) and cf:IsShown() then UpdateHeader() end
    end)
    GUI:On("UISTYLING_ADDON_LOADED", owner, function(_, _, name)
        if name == "Blizzard_TokenUI" and skin:IsActive() then skin:Safe(SkinToken, skin) end
    end)
end

function CF.Apply(skin)
    SKIN = skin
    local f = _G.CharacterFrame
    if not Usable(f) then return end
    if US.CharLayout and not LAY then LAY = US.CharLayout.New(f) end
    SkinWindow(skin)
    SkinModeTabs(skin)
    SkinPaperDoll(skin)
    SkinPages(skin)
    SkinToken(skin)
    wideKey = nil
    BuildCfg()
    Relayout()
    RefreshSlots()
end

-- the kit undoes faded art, boxes, own textures and fonts
-- (skin:RestoreTracked()); the slot overlays are own frames, the wide
-- layout restores Blizzard's anchors and widths
function CF.Restore()
    local so = SO()
    if so then so.HideAll("character") end
    Narrow()
    wideKey = nil
    cfg = nil
end

function CF.Options(L, ref, H)
    local S = L:Section("Character Sheet")
    if CF.Blocked() then
        H.Note(S, "|cffffaa00EllesmereUI Blizzard Skins styles the character sheet on WoW Forever - this skin "
            .. "stays off.|r To use it, turn the Character Sheet skin off there (or pick Blizz Default) and /reload.")
    end
    H.Note(S, "WoW Forever: flat window, slots with overlays, stats pane and tabs. The Mythic+ rating is retail only.")
    H.Note(S, "Background color and opacity: \"Own background color\" above (otherwise the global background).")
    S:Slider("Panel scale", 0.5, 1.5, 0.05, H.Get(ref, "panelScale"), H.Set(ref, "panelScale"),
        "Scale of the character window (applied out of combat).", W.PCT)
    if US.NameTitle then US.NameTitle.Options(S, ref, H) end
    S:Toggle("Wide layout", H.Get(ref, "wideLayout"), H.Set(ref, "wideLayout"),
        "Room for the slot texts next to the slots, the model in its own lane and the weapons in a row below "
        .. "it. The window keeps Blizzard's size for the panel manager, the styled area extends to the right. "
        .. "Off: Blizzard's compact layout.")
    S:DependsOn(S:Toggle("Item level in the header", H.Get(ref, "showItemLevelHeader"), H.Set(ref, "showItemLevelHeader"),
        "Average item level of your equipped items above the slots (wide layout). Every item except shirt and "
        .. "tabard counts, a two-handed weapon twice."), function() return ref().wideLayout end)

    S = L:Section("Slot Overlays")
    S:Toggle("Item name", H.Get(ref, "showItemName"), H.Set(ref, "showItemName"), "Item name in its quality color.")
    S:Toggle("Item level", H.Get(ref, "showItemLevel"), H.Set(ref, "showItemLevel"))
    S:Toggle("Enchant status", H.Get(ref, "showEnchants"), H.Set(ref, "showEnchants"),
        "Enchant, or \"No Enchant\" on enchantable slots (at max level).")
    S:Toggle("Gem indicators", H.Get(ref, "showGems"), H.Set(ref, "showGems"),
        "Socketed gems and empty sockets (when Blizzard's own socket row is not shown).")
    S:DependsOn(S:Toggle("Click gems to socket", H.Get(ref, "gemClick"), H.Set(ref, "gemClick"),
        "Clicking a gem or socket icon opens the socket window (out of combat)."), function() return ref().showGems end)
    S:Toggle("Durability bars", H.Get(ref, "showDurability"), H.Set(ref, "showDurability"))
    S:Toggle("Item color backdrop", H.Get(ref, "showBackdrops"), H.Set(ref, "showBackdrops"),
        "Soft bar behind the texts in the item quality color.")
    local bd = function() return ref().showBackdrops end
    S:DependsOn(S:Toggle("Fixed backdrop color", H.Get(ref, "backdropFixedColor"), H.Set(ref, "backdropFixedColor"),
        "One color for every backdrop instead of the item quality color."), bd)
    S:DependsOn(S:Color("Backdrop color", H.CGet(ref, "backdropColor"), H.CSet(ref, "backdropColor"), true),
        function() return bd() and ref().backdropFixedColor end)
    S:Slider("Slot font size", 6, 14, 1, H.Get(ref, "slotTextSize"), H.Set(ref, "slotTextSize"))
    S:Slider("Slot text width", 90, 200, 5, H.Get(ref, "slotTextWidth"), H.Set(ref, "slotTextWidth"),
        "Width of the texts next to the slot columns (the weapon texts fit into the room they have).", W.PX)
    S:Toggle("Enchant class color", H.Get(ref, "enchantClassColor"), H.Set(ref, "enchantClassColor"))
    S:DependsOn(S:Color("Enchant color", H.CGet(ref, "enchantTextColor"), H.CSet(ref, "enchantTextColor")),
        function() return not ref().enchantClassColor end)
    S:Color("No enchant color", H.CGet(ref, "noEnchantTextColor"), H.CSet(ref, "noEnchantTextColor"))

    S = L:Section("Stats")
    S:Toggle("Stat tooltips", H.Get(ref, "showTooltips"), H.Set(ref, "showTooltips"), "Tooltips on the stat rows.")
    S:Slider("Header font size", 6, 24, 1, H.Get(ref, "headerTextSize"), H.Set(ref, "headerTextSize"))
    S:Slider("Stats font size", 6, 24, 1, H.Get(ref, "statsTextSize"), H.Set(ref, "statsTextSize"))
    S:Color("Stats text color", H.CGet(ref, "statsTextColor"), H.CSet(ref, "statsTextColor"))
    S:Toggle("Header class color", H.Get(ref, "headerClassColor"), H.Set(ref, "headerClassColor"))
    S:DependsOn(S:Color("Header color", H.CGet(ref, "headerColor"), H.CSet(ref, "headerColor")),
        function() return not ref().headerClassColor end)
end
