-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Loot
--
--   loot         Loot window (LootFrame, pooled ScrollBox rows): flat window,
--                flat rows with cropped icon + 1px quality border (color read
--                from Blizzard's IconBorder), names keep their quality color,
--                subtle hover, transmog markers. "Open at mouse" is Blizzard's
--                CVar lootUnderMouse; the position itself belongs to
--                Blizzard's Edit Mode (LootFrame is an Edit Mode system).
--   lootroll     group loot roll frames (Blizzard's GroupLootFrame1-4, no own
--                frames): flat box, icon size, timer texture / height /
--                color, name font, width; optional own position (Edit Mode
--                element "Loot Rolls") with growth and spacing. The bonus
--                roll window is moved by the Frame Mover module, not here.
--   loothistory  loot roll results (GroupLootHistoryFrame + pooled rows)
--   bonusroll    bonus roll window (BonusRollFrame): art faded, flat box on
--                its background hoist, flat timer, theme fonts
--
-- Taint notes: nothing is written onto Blizzard frames (weak tables only),
-- no Blizzard function is replaced or called for layout. The roll frames are
-- plain (unprotected) frames; with "Own position" they are re-anchored in a
-- post-hook of GroupLootContainer_Update - GroupLootContainer itself (managed
-- bottom frame layout) is never touched. Item links / quality colors are
-- checked with issecretvalue before use.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
local W = GUI.Widgets
if not US then return end

local U = GUI.Utils
local T = GUI.Theme

local pcall, type, pairs, ipairs, select = pcall, type, pairs, ipairs, select
local issecretvalue = issecretvalue or function() return false end
local max, min, rad = math.max, math.min, math.rad

local Usable = US.Usable

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function Plain(v)
    return v ~= nil and not issecretvalue(v)
end

local function Num(v, fallback)
    if type(v) ~= "number" or issecretvalue(v) then return fallback end
    return v
end

local function Clamp(v, lo, hi, default)
    v = Num(v, default)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

-- quality color Blizzard tinted onto one of its textures (nil = white / grey,
-- i.e. no quality color)
local function QualityFrom(tex)
    if not (Usable(tex) and tex.GetVertexColor) then return nil end
    local ok, r, g, b = pcall(tex.GetVertexColor, tex)
    if not ok then return nil end
    r, g, b = Num(r), Num(g), Num(b)
    if not (r and g and b) then return nil end
    if max(r, g, b) - min(r, g, b) <= 0.1 then return nil end
    return r, g, b
end

local function TextIf(skin, fs, opts)
    if fs then skin:Text(fs, opts) end
end

-- ScrollBox rows: hook once per box (EachRow), later applies just re-run
local hookedBoxes = U.WeakTable()
local function Rows(skin, box, fn)
    if not Usable(box) or type(box.ForEachFrame) ~= "function" then return end
    if not hookedBoxes[box] then
        hookedBoxes[box] = true
        skin:EachRow(box, function(row) fn(skin, row) end)
        return
    end
    pcall(box.ForEachFrame, box, function(row)
        if Usable(row) then skin:Safe(fn, skin, row) end
    end)
end

local function FadeScrollShadows(skin, box)
    if not Usable(box) then return end
    for _, getter in ipairs({ "GetUpperShadowTexture", "GetLowerShadowTexture" }) do
        if type(box[getter]) == "function" then
            local ok, tex = pcall(box[getter], box)
            if ok and tex then skin:Fade(tex) end
        end
    end
end

-- flat Blizzard panel (DefaultPanelFlatTemplate / ScrollingFlatPanelTemplate)
local function FlatPanel(skin, f)
    skin:StripFrame(f)
    skin:FadeRegions(f, { layers = { BACKGROUND = true, BORDER = true } })
    skin:Box(f, { kind = "window", titleHeight = 22 })
    local tc = f.TitleContainer
    if tc and tc.TitleText then skin:Title(tc.TitleText) end
    if f.ClosePanelButton then skin:CloseButton(f.ClosePanelButton) end
    if f.ScrollBar then skin:ScrollBar(f.ScrollBar) end
    FadeScrollShadows(skin, f.ScrollBox)
end

-------------------------------------------------------------------------------
-- Transmog markers (loot window)
-------------------------------------------------------------------------------
local TRANSMOG_CLASSES = { [2] = true, [4] = true }   -- Enum.ItemClass.Weapon / Armor
local pendingItem = {}                                -- item link -> waiting for item data

-- true = appearance source not collected yet and learnable by this character,
-- false = no marker, nil = item data not loaded yet
local function TransmogState(link)
    if type(link) ~= "string" or issecretvalue(link) then return false end
    local TC = C_TransmogCollection
    if not (TC and TC.GetItemInfo and TC.PlayerHasTransmogItemModifiedAppearance) then return false end
    if not (C_Item and C_Item.GetItemInfoInstant) then return false end
    local ok, itemID, _, _, _, _, classID = pcall(C_Item.GetItemInfoInstant, link)
    if not ok or type(itemID) ~= "number" or issecretvalue(itemID) then return false end
    if type(classID) ~= "number" or issecretvalue(classID) or not TRANSMOG_CLASSES[classID] then return false end
    local cached = true
    if C_Item.IsItemDataCachedByID then
        local okC, c = pcall(C_Item.IsItemDataCachedByID, itemID)
        cached = okC and Plain(c) and c and true or false
    end
    local okI, _, sourceID = pcall(TC.GetItemInfo, link)
    if not okI then return false end
    if type(sourceID) ~= "number" or issecretvalue(sourceID) then
        if cached then return false end
        return nil
    end
    if TC.PlayerCanCollectSource then
        local okS, hasData, canCollect = pcall(TC.PlayerCanCollectSource, sourceID)
        if okS and Plain(hasData) and Plain(canCollect) then
            if not hasData then
                if cached then return false end
                return nil
            end
            if not canCollect then return false end
        end
    end
    local okH, has = pcall(TC.PlayerHasTransmogItemModifiedAppearance, sourceID)
    if not okH or not Plain(has) then return false end
    return not has
end

local rowMarker = U.WeakTable()   -- loot row -> { edge, fill }

local function Marker(row)
    local m = rowMarker[row]
    if m then return m end
    local parent = row.Item
    local edge = US.NewTex(parent, "OVERLAY", 6)
    local fill = US.NewTex(parent, "OVERLAY", 7)
    edge:SetSize(9, 9)
    fill:SetSize(7, 7)
    edge:SetRotation(rad(45))
    fill:SetRotation(rad(45))
    edge:SetPoint("CENTER", parent, "TOPRIGHT", -5, -5)
    fill:SetPoint("CENTER", parent, "TOPRIGHT", -5, -5)
    edge:SetVertexColor(0, 0, 0, 0.9)
    m = { edge = edge, fill = fill }
    rowMarker[row] = m
    return m
end

local function LootSlotOf(row)
    if type(row.GetSlotIndex) ~= "function" then return nil end
    local ok, slot = pcall(row.GetSlotIndex, row)
    if ok and type(slot) == "number" and not issecretvalue(slot) then return slot end
    return nil
end

local function IsItemSlot(slot)
    if not (GetLootSlotType and Enum and Enum.LootSlotType) then return false end
    local ok, kind = pcall(GetLootSlotType, slot)
    return ok and Plain(kind) and kind == Enum.LootSlotType.Item
end

local RefreshMarkers   -- forward

local function WaitForItem(skin, link)
    if pendingItem[link] or not (Item and Item.CreateFromItemLink) then return end
    local ok, item = pcall(Item.CreateFromItemLink, Item, link)
    if not ok or not item or (item.IsItemEmpty and item:IsItemEmpty()) then return end
    pendingItem[link] = true
    item:ContinueOnItemLoad(function()
        pendingItem[link] = nil
        if skin:IsActive() and LootFrame and LootFrame:IsShown() then RefreshMarkers(skin) end
    end)
end

local function UpdateMarker(skin, row)
    if not (row.Item and Usable(row.Item)) then return end
    local db = skin:DB()
    local show = false
    if db.transmogMarkers then
        local slot = LootSlotOf(row)
        if slot and IsItemSlot(slot) and GetLootSlotLink then
            local okL, link = pcall(GetLootSlotLink, slot)
            if okL then
                local state = TransmogState(link)
                if state == nil and type(link) == "string" and not issecretvalue(link) then WaitForItem(skin, link) end
                show = state == true
            end
        end
    end
    local m = rowMarker[row]
    if show then
        m = m or Marker(row)
        local c = type(db.markerColor) == "table" and db.markerColor or { 1, 0.5, 1, 1 }
        m.fill:SetVertexColor(c[1] or 1, c[2] or 0.5, c[3] or 1, c[4] or 1)
        m.edge:Show()
        m.fill:Show()
    elseif m then
        m.edge:Hide()
        m.fill:Hide()
    end
end

RefreshMarkers = function(skin)
    local box = LootFrame and LootFrame.ScrollBox
    if not Usable(box) then return end
    pcall(box.ForEachFrame, box, function(row)
        if Usable(row) then skin:Safe(UpdateMarker, skin, row) end
    end)
end

-------------------------------------------------------------------------------
-- Loot window
-------------------------------------------------------------------------------
local rowHover = U.WeakTable()      -- row -> own hover texture
local hoverHooked = U.WeakTable()   -- Blizzard highlight texture -> true
local initHooked = U.WeakTable()    -- row -> true

local function RowHover(skin, row)
    local hl = row.HighlightNameFrame
    local hov = rowHover[row]
    if not hov then
        hov = US.NewTex(row, "BACKGROUND", -5)
        hov:SetAllPoints(row)
        hov:Hide()
        rowHover[row] = hov
    end
    if Usable(hl) and not hoverHooked[hl] then
        hoverHooked[hl] = true
        -- Blizzard shows / hides its highlight on enter / leave: mirror it
        hooksecurefunc(hl, "Show", function() if skin:IsActive() then hov:Show() end end)
        hooksecurefunc(hl, "Hide", function() hov:Hide() end)
    end
    local r, g, b = T:Accent()
    hov:SetVertexColor(r, g, b, 0.10)
    hov:SetShown(Usable(hl) and hl:IsShown() and true or false)
end

local function SkinLootRow(skin, row)
    if not row.Item then return end            -- empty slot element
    for _, k in ipairs({ "NameFrame", "BorderFrame", "HighlightNameFrame", "PushedNameFrame", "QualityStripe" }) do
        if row[k] then skin:Fade(row[k]) end
    end
    skin:Box(row, { kind = "panel" })
    skin:ItemButton(row.Item)
    TextIf(skin, row.Item.Count, { outline = "OUTLINE" })
    TextIf(skin, row.Text)                      -- color stays Blizzard's quality color
    TextIf(skin, row.QualityText)
    RowHover(skin, row)
    if not initHooked[row] and type(row.Init) == "function" then
        initHooked[row] = true
        -- LOOT_SLOT_CHANGED re-inits a row without a ScrollBox update
        hooksecurefunc(row, "Init", function(r)
            if skin:IsActive() then skin:Safe(UpdateMarker, skin, r) end
        end)
    end
    UpdateMarker(skin, row)
end

local function ApplyLoot(skin)
    local f = LootFrame
    if not Usable(f) then return end
    FlatPanel(skin, f)
    Rows(skin, f.ScrollBox, SkinLootRow)
end

local function RestoreLoot()
    for _, tex in pairs(rowHover) do tex:Hide() end
    for _, m in pairs(rowMarker) do
        m.edge:Hide()
        m.fill:Hide()
    end
end

US:RegisterSkin({
    key = "loot", label = "Loot Window", order = 40,
    desc = "Flat loot window with cropped item icons, quality borders and transmog markers.",
    default = "gravity",
    defaults = {
        transmogMarkers = true,               -- mark uncollected (learnable) appearances
        markerColor = { 1, 0.5, 1, 1 },
    },
    v1 = "styling.loot.enabled", v1Default = true,
    apply = ApplyLoot,
    restore = RestoreLoot,
    options = function(L, ref, H)
        local S = L:Section("Loot Window")
        S:Toggle("Open at mouse", function() return GUI.CVars:GetBool("lootUnderMouse") end,
            function(v) GUI.CVars:Set("lootUnderMouse", v and true or false) end,
            "Blizzard setting (account-wide, not part of the profile): the loot window opens at the mouse cursor "
            .. "instead of its Edit Mode position.")
        S:Toggle("Transmog markers", H.Get(ref, "transmogMarkers"), H.Set(ref, "transmogMarkers"),
            "Marks weapons and armor whose appearance this character can still collect.")
        S:DependsOn(S:Color("Marker color", H.CGet(ref, "markerColor"), H.CSet(ref, "markerColor")),
            function() return ref().transmogMarkers end)
        H.Note(S, "The position of the loot window is set in Blizzard's Edit Mode (Loot Window).")
    end,
    note = "Position: Blizzard Edit Mode or \"Open at mouse\". Fast loot is a Quality of Life feature.",
})

-------------------------------------------------------------------------------
-- Loot rolls (GroupLootFrame1-4)
-------------------------------------------------------------------------------
local ROLL_FRAMES = 4
local ROLL_W, ROLL_H, ROLL_NAME_W, ROLL_ICON = 277, 67, 125, 34   -- Blizzard template sizes
local ROLL_BUTTONS_W = 80        -- roll buttons right of the name (2 x 2 grid)
local MOVER = "LootRolls"

local rollTouched = U.WeakTable()   -- frame -> true (size / anchors changed)
local ownTimerTex = U.WeakTable()   -- timer -> own texture set
local BLIZZARD_BAR = "Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar"
local rollPlaced = false            -- frames are anchored to the mover

local function IsRollFrame(f)
    for i = 1, ROLL_FRAMES do
        if _G["GroupLootFrame" .. i] == f then return true end
    end
    return false
end

local function EachRollFrame(fn)
    for i = 1, ROLL_FRAMES do
        local f = _G["GroupLootFrame" .. i]
        if Usable(f) then fn(f) end
    end
end

local function GamepadUI()
    local ok, on = pcall(function()
        return InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()
    end)
    return ok and Plain(on) and on and true or false
end

local function Container()
    local c = GroupLootContainer
    if not Usable(c) or type(c.rollFrames) ~= "table" or GamepadUI() then return nil end
    return c
end

-- back to Blizzard's stack (same anchors GroupLootContainer_Update uses)
local function RestoreRollAnchors()
    rollPlaced = false
    local c = Container()
    if not c then return end
    local size = Num(c.reservedSize, 100)
    for i = 1, Num(c.maxIndex, 0) do
        local f = c.rollFrames[i]
        if f and IsRollFrame(f) then
            f:ClearAllPoints()
            f:SetPoint("CENTER", c, "BOTTOM", 0, size * (i - 1 + 0.5))
        end
    end
end

local function PlaceRolls(skin)
    local db = skin:DB()
    local holder = db.ownPosition and GUI:GetMover(MOVER)
    local c = Container()
    -- compact strips in Blizzard's place: stacked from the container's
    -- bottom (Blizzard's stack keeps the 67 px slots of its own frames)
    if not holder and db.layout == "compact" then holder = c end
    if not holder then
        if rollPlaced then RestoreRollAnchors() end
        return
    end
    if not c then return end
    rollPlaced = true
    local up = db.growth ~= "DOWN"
    local gap = Clamp(db.spacing, 0, 30, 6)
    local prev
    for i = 1, Num(c.maxIndex, 0) do
        local f = c.rollFrames[i]
        if f and IsRollFrame(f) then
            f:ClearAllPoints()
            if up then
                if prev then f:SetPoint("BOTTOM", prev, "TOP", 0, gap) else f:SetPoint("BOTTOM", holder, "BOTTOM", 0, 0) end
            else
                if prev then f:SetPoint("TOP", prev, "BOTTOM", 0, -gap) else f:SetPoint("TOP", holder, "TOP", 0, 0) end
            end
            prev = f
        end
    end
end

local function RollNameFont(skin, f, db)
    local fs = f.Name
    local size = Clamp(db.nameFontSize, 8, 24, 12)
    skin:Text(fs, { size = size })              -- records the original font for restore
    local outline = db.nameOutline
    if outline == nil or outline == "global" then outline = T:OutlineFlag(US:DB().fonts.outline, nil) end
    local face = db.nameFont
    if type(face) ~= "string" or face == "" then face = US:DB().fonts.font end
    local p, s, fl = T:Font(size, outline, face)
    pcall(fs.SetFont, fs, p, s, fl)
    if not fs:GetFont() then pcall(fs.SetFont, fs, STANDARD_TEXT_FONT, s, fl) end
    -- own text color (window override) or Blizzard's quality color
    local r, g, b, a = US:TextColor(db)
    if not r then r, g, b = QualityFrom(f.Border) end
    if r then fs:SetTextColor(r, g, b, a or 1) end
end

-------------------------------------------------------------------------------
-- Compact bar layout (the GravityUI v1 look): slim strip, item icon outside
-- on the left with item level, name + BoE above a full-width timer in the
-- item quality, small roll buttons in a row on the right. Own regions only
-- (texts / timer background); Blizzard's buttons are re-anchored inside
-- their container and put back (saved anchors) for the box layout / restore.
-------------------------------------------------------------------------------
local savedPoints = U.WeakTable()   -- region -> { {GetPoint(i)}, ... }
local StyleCompact, UndoCompact     -- (defined below)
local savedSize = U.WeakTable()     -- region -> { w, h }
local compactExtra = U.WeakTable()  -- roll frame -> { ilvl, bind, timerBg }
local compactOn = U.WeakTable()     -- roll frame -> compact layout applied

local function SavePoints(r)
    if not r or savedPoints[r] then return end
    local pts = {}
    for i = 1, r:GetNumPoints() do pts[i] = { r:GetPoint(i) } end
    savedPoints[r] = pts
    savedSize[r] = { r:GetSize() }
end

local function RestorePoints(r)
    local pts = r and savedPoints[r]
    if not pts then return end
    savedPoints[r] = nil
    r:ClearAllPoints()
    for _, p in ipairs(pts) do
        local point, rel, relPoint, x, y = p[1], p[2], p[3], p[4], p[5]
        r:SetPoint(point, rel or r:GetParent(), relPoint, x or 0, y or 0)
    end
    local s = savedSize[r]
    if s and Num(s[1]) and Num(s[2]) then r:SetSize(s[1], s[2]) end
    savedSize[r] = nil
end

local function RollButtons(f)
    local c = f.LootButtonContainer
    if not Usable(c) then return nil end
    return c, c.NeedButton, c.GreedButton, c.TransmogButton, c.PassButton
end

local function Extras(f)
    local e = compactExtra[f]
    if e then return e end
    e = {}
    local icon = f.IconFrame
    e.ilvl = (Usable(icon) and icon or f):CreateFontString(nil, "OVERLAY", nil, 7)
    e.bind = f:CreateFontString(nil, "OVERLAY")
    if Usable(f.Timer) then
        e.timerBg = f.Timer:CreateTexture(nil, "BACKGROUND", nil, -7)
        e.timerBg:SetAllPoints(f.Timer)
    end
    compactExtra[f] = e
    return e
end

-- item level + "BoE" / "BoU" of the rolled item (plain values only)
local function ItemTexts(skin, f, e)
    e.ilvl:SetText("")
    e.bind:SetText("")
    local id = f.rollID
    if not Plain(id) then return end
    local okL, link = pcall(GetLootRollItemLink, id)
    if not okL or type(link) ~= "string" or issecretvalue(link) then return end
    local db = skin:DB()
    if db.showItemLevel ~= false then
        local lvl = C_Item and C_Item.GetDetailedItemLevelInfo and Num((C_Item.GetDetailedItemLevelInfo(link)))
        if lvl and lvl > 1 then
            e.ilvl:SetText(lvl)
        elseif Item and Item.CreateFromItemLink then
            local it = Item:CreateFromItemLink(link)
            if it and not it:IsItemEmpty() then
                it:ContinueOnItemLoad(function()
                    if f.rollID ~= id or not compactOn[f] then return end
                    local l = Num(it:GetCurrentItemLevel())
                    if l and l > 1 then e.ilvl:SetText(l) end
                end)
            end
        end
    end
    if db.showBind ~= false then
        local okI, _, _, _, _, bop = pcall(GetLootRollItemInfo, id)
        if okI and Plain(bop) and not bop then
            local bindType = C_Item and C_Item.GetItemInfo and select(14, C_Item.GetItemInfo(link))
            if Plain(bindType) and bindType == 2 then
                e.bind:SetText("|cff1eff00BoE|r")
            elseif Plain(bindType) and bindType == 3 then
                e.bind:SetText("|cff1eff00BoU|r")
            end
        end
    end
end

local COMPACT_BTN, COMPACT_GAP = 22, 2

function StyleCompact(skin, f, db)
    compactOn[f] = true
    if f.Background then skin:Fade(f.Background) end
    if f.Border then skin:Fade(f.Border) end
    local width = Clamp(db.width, 240, 420, 320)
    local h = Clamp(db.height, 24, 60, 40)
    local timerH = Clamp(db.timerHeight, 2, 14, 8)
    f:SetSize(width, h)
    -- optional background color, never a border (v1: plain strip)
    local bgOn = db.compactBg and true or false
    local c = type(db.compactBgColor) == "table" and db.compactBgColor or { 0, 0, 0, 0.5 }
    local box = skin:Box(f, { kind = "window", accent = false, title = false, shadow = false, square = true,
        alpha = bgOn and (c[4] or 0.5) or 0 })
    if box then
        if bgOn then box.bg:SetVertexColor(c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 0.5) end
        for _, t in pairs(box.border) do t:Hide() end
    end
    local e = Extras(f)
    local qr, qg, qb = QualityFrom(f.Border)

    -- icon: outside on the left, as tall as the strip, item level on it
    local icon = f.IconFrame
    if Usable(icon) then
        if icon.Border then skin:Fade(icon.Border) end
        icon:SetSize(h, h)
        icon:ClearAllPoints()
        icon:SetPoint("RIGHT", f, "LEFT", -5, 0)
        if icon.Icon then
            icon.Icon:SetSize(h, h)
            skin:Icon(icon.Icon, { parent = icon })
            if qr then skin:IconBorderColor(icon.Icon, qr, qg, qb, 1) else skin:IconBorderColor(icon.Icon, T:Color("border")) end
        end
        TextIf(skin, icon.Count, { outline = "OUTLINE" })
    end
    skin:Text(e.ilvl, { size = 10, outline = "OUTLINE" })
    e.ilvl:SetTextColor(1, 0.82, 0, 1)
    e.ilvl:ClearAllPoints()
    e.ilvl:SetPoint("BOTTOM", Usable(icon) and icon or f, "BOTTOM", 0, 2)
    e.ilvl:SetShown(db.showItemLevel ~= false)
    skin:Text(e.bind, { size = 10, outline = "OUTLINE" })
    e.bind:SetShown(db.showBind ~= false)
    ItemTexts(skin, f, e)

    -- roll buttons: one row on the right, above the timer
    local cont, need, greed, tmog, pass = RollButtons(f)
    local contW = 0
    if cont then
        local bs, gap = COMPACT_BTN, COMPACT_GAP
        contW = bs * 3 + gap * 2
        SavePoints(cont)
        cont:ClearAllPoints()
        cont:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, timerH + max(1, (h - timerH - bs) / 2))
        cont:SetSize(contW, bs)
        for _, b in ipairs({ need, greed, tmog, pass }) do
            if Usable(b) then SavePoints(b); b:SetSize(bs, bs); b:ClearAllPoints() end
        end
        if Usable(pass) then pass:SetPoint("RIGHT", cont, "RIGHT", 0, 0) end
        local mid = Usable(pass) and pass or cont
        for _, b in ipairs({ greed, tmog }) do      -- one of the two is shown (same slot)
            if Usable(b) then b:SetPoint("RIGHT", mid, mid == cont and "RIGHT" or "LEFT", mid == cont and 0 or -gap, 0) end
        end
        if Usable(need) then
            local ref = (Usable(greed) and greed) or (Usable(tmog) and tmog) or mid
            need:SetPoint("RIGHT", ref, "LEFT", -gap, 0)
        end
    end

    -- name (+ BoE) left, vertically centered above the timer
    local y = timerH / 2
    local bindW = (e.bind:IsShown() and e.bind:GetText() ~= "") and (e.bind:GetStringWidth() + 6) or 0
    e.bind:ClearAllPoints()
    e.bind:SetPoint("RIGHT", f, "RIGHT", -(contW + 8), y)
    if f.Name then
        SavePoints(f.Name)
        f.Name:ClearAllPoints()
        f.Name:SetPoint("LEFT", f, "LEFT", 4, y)
        f.Name:SetPoint("RIGHT", f, "RIGHT", -(contW + 8 + bindW), y)
        f.Name:SetJustifyH("LEFT")
        f.Name:SetWordWrap(false)
        RollNameFont(skin, f, db)
    end

    -- timer: full width along the bottom, item quality, darker background
    local timer = f.Timer
    if Usable(timer) then
        local byQuality = db.timerColor ~= "bar"
        skin:StatusBar(timer, { keepColor = byQuality })
        if type(db.timerTexture) == "string" and db.timerTexture ~= "" then
            pcall(timer.SetStatusBarTexture, timer, GUI.Media:Statusbar(db.timerTexture))
            ownTimerTex[timer] = true
        end
        local r, g, b = qr, qg, qb
        if not r then r, g, b = 0.85, 0.85, 0.85 end
        if byQuality then pcall(timer.SetStatusBarColor, timer, r, g, b, 1) end
        if timer.Background then skin:Fade(timer.Background) end
        if e.timerBg then
            e.timerBg:SetColorTexture(r * 0.3, g * 0.3, b * 0.3, 1)
            e.timerBg:Show()
        end
        timer:ClearAllPoints()
        timer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
        timer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
        timer:SetHeight(timerH)
        timer:SetFrameLevel(f:GetFrameLevel() + 1)
    end
end

-- back from the compact layout (box layout / skin off)
function UndoCompact(skin, f)
    if not compactOn[f] then return end
    compactOn[f] = nil
    local cont, need, greed, tmog, pass = RollButtons(f)
    for _, b in ipairs({ need, greed, tmog, pass }) do RestorePoints(b) end
    RestorePoints(cont)
    RestorePoints(f.Name)
    local e = compactExtra[f]
    if e then
        e.ilvl:Hide(); e.bind:Hide()
        if e.timerBg then e.timerBg:Hide() end
    end
    if f.Timer and f.Timer.Background and skin then skin:Unfade(f.Timer.Background) end
end

local function StyleRoll(skin, f)
    local db = skin:DB()
    rollTouched[f] = true
    if db.layout == "compact" then return StyleCompact(skin, f, db) end
    UndoCompact(skin, f)
    if f.Background then skin:Fade(f.Background) end
    if f.Border then skin:Fade(f.Border) end      -- keeps Blizzard's quality tint (read below)
    local width = Clamp(db.width, 240, 420, ROLL_W)
    local nameW = max(60, width - (ROLL_W - ROLL_NAME_W))
    f:SetSize(width, ROLL_H)
    skin:Box(f, { kind = "window", accent = false, title = false })
    local px = GUI:Pixel(f)
    local timerH = Clamp(db.timerHeight, 2, 14, 8)
    local qr, qg, qb = QualityFrom(f.Border)

    local icon = f.IconFrame
    if Usable(icon) then
        local s = Clamp(db.iconSize, 20, 44, ROLL_ICON)
        if icon.Border then skin:Fade(icon.Border) end
        icon:SetSize(s, s)
        icon:ClearAllPoints()
        icon:SetPoint("LEFT", f, "LEFT", 9, (timerH + px) / 2)
        if icon.Icon then
            icon.Icon:SetSize(s, s)
            skin:Icon(icon.Icon, { parent = icon })
            if qr then skin:IconBorderColor(icon.Icon, qr, qg, qb, 1) else skin:IconBorderColor(icon.Icon, T:Color("border")) end
        end
        TextIf(skin, icon.Count, { outline = "OUTLINE" })
    end

    if f.Name then
        f.Name:SetWidth(nameW)
        RollNameFont(skin, f, db)
    end

    local timer = f.Timer
    if Usable(timer) then
        local byQuality = db.timerColor ~= "bar"
        skin:StatusBar(timer, { keepColor = byQuality })
        if type(db.timerTexture) == "string" and db.timerTexture ~= "" then
            pcall(timer.SetStatusBarTexture, timer, GUI.Media:Statusbar(db.timerTexture))
            ownTimerTex[timer] = true
        elseif ownTimerTex[timer] and not US:Bar() then
            -- own texture switched off while the global bar style keeps Blizzard's bars
            pcall(timer.SetStatusBarTexture, timer, BLIZZARD_BAR)
            ownTimerTex[timer] = nil
        end
        if byQuality then
            local r, g, b = qr, qg, qb
            if not r then r, g, b = 0.85, 0.85, 0.85 end
            pcall(timer.SetStatusBarColor, timer, r, g, b, 1)
        end
        -- strip along the bottom, left of the roll buttons
        timer:ClearAllPoints()
        timer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", px, px)
        timer:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", width - ROLL_BUTTONS_W, px)
        timer:SetHeight(timerH)
        -- Blizzard puts the timer one level below the frame (under our box)
        timer:SetFrameLevel(f:GetFrameLevel() + 1)
    end
end

local function RestoreRolls()
    for f in pairs(rollTouched) do
        if Usable(f) then
            pcall(UndoCompact, nil, f)
            pcall(function()
                f:SetSize(ROLL_W, ROLL_H)
                if f.Name then
                    f.Name:SetWidth(ROLL_NAME_W)
                    local r, g, b = QualityFrom(f.Border)
                    if r then f.Name:SetTextColor(r, g, b, 1) end
                end
                local icon = f.IconFrame
                if icon then
                    icon:SetSize(ROLL_ICON, ROLL_ICON)
                    icon:ClearAllPoints()
                    icon:SetPoint("TOPLEFT", f.Background or f, "TOPLEFT", 10, -11)
                    if icon.Icon then icon.Icon:SetSize(ROLL_ICON, ROLL_ICON) end
                end
                local t = f.Timer
                if t then
                    t:ClearAllPoints()
                    t:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 3, 2)
                    t:SetSize(190, 8)
                    t:SetFrameLevel(max(0, f:GetFrameLevel() - 1))
                end
            end)
        end
    end
    wipe(rollTouched)
    wipe(ownTimerTex)
    if rollPlaced then RestoreRollAnchors() end
    GUI:SetMoverEnabled(MOVER, false)
end

local function TimerTextures()
    local out = { { value = "", text = "Global bar style" } }
    for _, it in ipairs(GUI.Widgets:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

US:RegisterSkin({
    key = "lootroll", label = "Loot Rolls", order = 41,
    desc = "Need / Greed roll frames: flat look, timer, name font and an optional own position.",
    default = "gravity",
    defaults = {
        width = ROLL_W,                       -- frame width (Blizzard: 277)
        iconSize = ROLL_ICON,                 -- item icon (Blizzard: 34)
        timerHeight = 8,
        timerTexture = "",                    -- "" = global bar style
        timerColor = "quality",               -- quality | bar (global bar color)
        nameFont = "",                        -- "" = UI Styling / theme font
        nameFontSize = 12,
        nameOutline = "global",               -- global | "" | OUTLINE | THICKOUTLINE
        ownPosition = false,                  -- anchor the frames to the Edit Mode element "Loot Rolls"
        growth = "UP",                        -- UP | DOWN
        spacing = 6,
        layout = "box",                       -- box | compact (slim strip, the GravityUI v1 look)
        height = 40,                          -- compact: strip height (= icon size)
        compactBg = false,                    -- compact: background color behind the strip
        compactBgColor = { 0, 0, 0, 0.5 },
        showItemLevel = true,                 -- compact: item level on the icon
        showBind = true,                      -- compact: "BoE" / "BoU" after the name
    },
    v1 = "styling.lootRoll.enabled", v1Default = true,
    setup = function(skin)
        GUI:CreateMover(MOVER, "Loot Rolls", ROLL_W, ROLL_H, { "BOTTOM", "BOTTOM", 0, 320 })
        GUI:SetMoverEnabled(MOVER, false)
        local function OnShow(f)
            StyleRoll(skin, f)
            PlaceRolls(skin)
        end
        EachRollFrame(function(f) skin:HookScript(f, "OnShow", OnShow) end)
        skin:SecureHook("GroupLootContainer_Update", function() PlaceRolls(skin) end)
    end,
    apply = function(skin)
        local db = skin:DB()
        EachRollFrame(function(f) StyleRoll(skin, f) end)
        GUI:SetMoverSize(MOVER, Clamp(db.width, 240, 420, ROLL_W),
            db.layout == "compact" and Clamp(db.height, 24, 60, 40) or ROLL_H)
        GUI:SetMoverEnabled(MOVER, db.ownPosition and true or false)
        PlaceRolls(skin)
    end,
    restore = RestoreRolls,
    options = function(L, ref, H)
        local S = L:Section("Layout")
        S:Dropdown("Style", H.Items({ { "box", "Flat box" }, { "compact", "Compact bar" } }),
            H.Get(ref, "layout"), H.Set(ref, "layout"),
            "Compact bar: slim strip with the icon outside on the left, item level, BoE, a full-width timer in the item quality and small roll buttons in a row.")
        local compact = function() return ref().layout == "compact" end
        S:DependAll(compact,
            S:Slider("Height", 24, 60, 1, H.Get(ref, "height"), H.Set(ref, "height"), "Strip height (also the icon size).", W.PX),
            S:Toggle("Item level on the icon", H.Get(ref, "showItemLevel"), H.Set(ref, "showItemLevel")),
            S:Toggle("BoE / BoU after the name", H.Get(ref, "showBind"), H.Set(ref, "showBind")),
            S:Toggle("Background color", H.Get(ref, "compactBg"), H.Set(ref, "compactBg")))
        S:DependsOn(S:Color("Color", H.CGet(ref, "compactBgColor"), H.CSet(ref, "compactBgColor"), true),
            function() return compact() and ref().compactBg end)
        S = L:Section("Roll Frames")
        S:Slider("Width", 240, 420, 1, H.Get(ref, "width"), H.Set(ref, "width"), "Blizzard: 277.", W.PX)
        S:DependsOn(S:Slider("Icon size", 20, 44, 1, H.Get(ref, "iconSize"), H.Set(ref, "iconSize"), "Blizzard: 34. Compact bar: the strip height.", W.PX),
            function() return ref().layout ~= "compact" end)
        S:Slider("Timer height", 2, 14, 1, H.Get(ref, "timerHeight"), H.Set(ref, "timerHeight"), nil, W.PX)
        S:Dropdown("Timer texture", TimerTextures, H.Get(ref, "timerTexture"), H.Set(ref, "timerTexture"),
            "Global bar style = UI Styling > Window Skins > Bars > Bar style.")
        S:Dropdown("Timer color", H.Items({ { "quality", "Item quality" }, { "bar", "Global bar color" } }),
            H.Get(ref, "timerColor"), H.Set(ref, "timerColor"))
        S:Dropdown("Name font", function() return T:FontOverrideItems() end, H.Get(ref, "nameFont"), H.Set(ref, "nameFont"))
        S:Slider("Name font size", 8, 24, 1, H.Get(ref, "nameFontSize"), H.Set(ref, "nameFontSize"))
        S:Dropdown("Name outline", T.OUTLINE_OVERRIDE_ITEMS, H.Get(ref, "nameOutline"), H.Set(ref, "nameOutline"))
        S = L:Section("Position")
        S:Toggle("Own position", H.Get(ref, "ownPosition"), H.Set(ref, "ownPosition"),
            "Places the roll frames at the Edit Mode element \"Loot Rolls\" instead of Blizzard's stack.")
        local own = function() return ref().ownPosition end
        S:DependsOn(S:Dropdown("Growth", H.Items({ { "UP", "Up" }, { "DOWN", "Down" } }), H.Get(ref, "growth"), H.Set(ref, "growth")), own)
        S:DependsOn(S:Slider("Spacing", 0, 30, 1, H.Get(ref, "spacing"), H.Set(ref, "spacing"), "Gap between two roll frames.", W.PX), own)
        H.Note(S, "The bonus roll window keeps its own position (Frame Mover > Windows > Loot > Bonus Roll).")
    end,
    note = "Restyles Blizzard's four roll frames: their height, button layout and number are fixed by Blizzard. "
        .. "Item names keep their quality color unless \"Own text color\" is on.",
})

-------------------------------------------------------------------------------
-- Loot roll results (GroupLootHistoryFrame)
-------------------------------------------------------------------------------
local FILL_ATLAS = "lootroll-timer-fill"
local historyFill = false      -- timer fill re-textured

local function SkinHistoryRow(skin, row)
    local art = row.BackgroundArtFrame
    if art then
        if art.NameFrame then skin:Fade(art.NameFrame) end
        if art.BorderFrame then skin:Fade(art.BorderFrame) end
    end
    if row.Item then
        skin:Box(row, { kind = "panel" })
        skin:ItemButton(row.Item)
        TextIf(skin, row.Item.Count, { outline = "OUTLINE" })
        TextIf(skin, row.ItemName)                  -- keeps Blizzard's quality color
        TextIf(skin, row.WinningRollInfo and row.WinningRollInfo.WinningRoll)
        TextIf(skin, row.PendingRollInfo and row.PendingRollInfo.CurrentWinnerText)
        TextIf(skin, row.AllPassedInfo and row.AllPassedInfo.AllPassedText)
        return
    end
    -- header rows ("Passed"): plain font strings
    local objs = { row:GetRegions() }
    for i = 1, #objs do
        local r = objs[i]
        if r and r.GetObjectType and r:GetObjectType() == "FontString" then skin:Text(r) end
    end
end

local function RestoreHistoryFill()
    local f = GroupLootHistoryFrame
    local fill = f and f.Timer and f.Timer.Fill
    historyFill = false
    if Usable(fill) then
        pcall(fill.SetAtlas, fill, FILL_ATLAS, true)
        pcall(fill.SetVertexColor, fill, 1, 1, 1, 1)
    end
end

local function ApplyHistory(skin)
    local f = GroupLootHistoryFrame
    if not Usable(f) then return end
    FlatPanel(skin, f)
    if f.EncounterDropdown then skin:Dropdown(f.EncounterDropdown) end
    TextIf(skin, f.NoInfoString)
    local tm = f.Timer
    if Usable(tm) then
        if tm.Background then skin:Fade(tm.Background) end
        if tm.Border then skin:Fade(tm.Border) end
        skin:Box(tm, { kind = "inset", inset = { 1, 1, 1, 1 } })
        local fill = tm.Fill
        local tex, r, g, b, a = US:Bar()
        if Usable(fill) and tex then
            historyFill = true
            pcall(fill.SetTexture, fill, tex)
            if r then fill:SetVertexColor(r, g, b, a or 1) else fill:SetVertexColor(1, 1, 1, 1) end
        elseif historyFill then
            RestoreHistoryFill()
        end
    end
    Rows(skin, f.ScrollBox, SkinHistoryRow)
end

local historyWatcher = {}

US:RegisterSkin({
    key = "loothistory", label = "Loot Roll Results", order = 42,
    desc = "Window with the results of group loot rolls.",
    default = "gravity",
    v1 = "styling.lootResults.enabled", v1Default = true,
    setup = function(skin)
        -- defensive: if the window is created later (load-on-demand), skin it once then
        if Usable(GroupLootHistoryFrame) then return end
        local done = false
        GUI:On("UISTYLING_ADDON_LOADED", historyWatcher, function()
            if done or not (skin:IsActive() and Usable(GroupLootHistoryFrame)) then return end
            done = true
            skin:Safe(ApplyHistory, skin)
        end)
    end,
    apply = ApplyHistory,
    restore = function()
        if historyFill then RestoreHistoryFill() end
    end,
    note = "Size and position stay with Blizzard (the window can be dragged and resized in height). "
        .. "Hide: Quality of Life > Autohide (\"Loot roll results window\").",
})

-- Edit Mode "Elements" list: loot rolls "Own position" can be switched there
if US.OptionalElement then
    US:OptionalElement("lootroll", { key = "LootRolls", label = "Loot Rolls",
        desc = "Group loot roll frames at an own position (Loot Rolls > Own position).",
        get = function(db) return db.ownPosition end,
        set = function(db, on) db.ownPosition = on end })
end

-------------------------------------------------------------------------------
-- Bonus roll window (BonusRollFrame)
-- Only art is faded and own textures are added - no own frames, no frame
-- level / strata changes, no anchors (v1 lost the roll buttons' clicks to an
-- own backdrop frame that ended up above them). Blizzard keeps the prompt's
-- timer one level BELOW the window and the BlackBackgroundHoist one more
-- below: the flat box is drawn on the hoist, so the timer and the buttons
-- stay on top of it. The window lives in GroupLootContainer (managed layout):
-- nothing here runs inside Blizzard's layout pass (OnShow -> next frame).
-- Position: Frame Mover module. Roll confirmation: Quality of Life.
-------------------------------------------------------------------------------
local bonusWatcher = {}
local bonusSpec            -- own loot spec icon on the prompt (texture)

-- icon of the loot specialization; "current spec" (0) = the active spec's icon
local function LootSpecIcon()
    if type(GetLootSpecialization) ~= "function" then return nil end
    local ok, id = pcall(GetLootSpecialization)
    id = ok and Num(id, 0) or 0
    if id == 0 then
        local SI = C_SpecializationInfo
        local getSpec = (SI and SI.GetSpecialization) or GetSpecialization
        local getInfo = (SI and SI.GetSpecializationInfo) or GetSpecializationInfo
        local idx = getSpec and getSpec()
        if type(idx) ~= "number" or issecretvalue(idx) or not getInfo then return nil end
        local _, _, _, icon = getInfo(idx)
        return Plain(icon) and icon or nil
    end
    if type(GetSpecializationInfoByID) ~= "function" then return nil end
    local _, _, _, icon = GetSpecializationInfoByID(id)
    return Plain(icon) and icon or nil
end

-- Blizzard only shows its spec ring for a chosen loot spec (not for "current
-- specialization") and it sits below the prompt's icon here: an own small
-- icon on the prompt shows the spec the roll goes to, always
local function PaintBonusSpec(skin, f)
    local p = f.PromptFrame
    if not (Usable(p) and p.Icon) then return end
    if f.SpecIcon then skin:Fade(f.SpecIcon) end
    if f.SpecRing then skin:Fade(f.SpecRing) end
    if not bonusSpec then
        bonusSpec = p:CreateTexture(nil, "OVERLAY", nil, 7)
        bonusSpec:SetSize(16, 16)
        bonusSpec:SetPoint("TOPLEFT", p.Icon, "TOPLEFT", -4, 4)
    end
    local icon = LootSpecIcon()
    skin:Own(bonusSpec)
    if icon then
        bonusSpec:SetTexture(icon)
        skin:Icon(bonusSpec, { parent = p })
        bonusSpec:Show()
    else
        bonusSpec:Hide()
    end
end

local function ApplyBonusRoll(skin)
    local f = _G.BonusRollFrame
    if not Usable(f) then return end
    if f.Background then skin:Fade(f.Background) end
    if f.IconBorder then skin:Fade(f.IconBorder) end
    local hoist = f.BlackBackgroundHoist
    if Usable(hoist) then
        if hoist.Background then skin:Fade(hoist.Background) end
        skin:Box(hoist, { kind = "window" })
    end
    local p = f.PromptFrame
    if Usable(p) then
        if p.Icon then skin:Icon(p.Icon, { parent = p }) end
        local info = p.InfoFrame
        if info then
            TextIf(skin, info.Label)          -- keeps Blizzard's gold
            TextIf(skin, info.Cost)
        end
        if Usable(p.Timer) then skin:StatusBar(p.Timer, { box = true, inset = { -1, -1, -1, -1 } }) end
    end
    local rf = f.RollingFrame
    if rf then
        TextIf(skin, rf.Label)
        TextIf(skin, rf.LootSpinnerFinalText)
    end
    local cc = f.CurrentCountFrame
    if cc then TextIf(skin, cc.Text) end
    PaintBonusSpec(skin, f)
end

US:RegisterSkin({
    key = "bonusroll", label = "Bonus Roll", order = 43,
    desc = "Bonus roll window after a boss: flat window, flat timer bar, theme fonts.",
    default = "gravity",
    setup = function(skin)
        local function Hook()
            local f = _G.BonusRollFrame
            if not Usable(f) then return false end
            -- Blizzard re-levels timer + hoist on every show: re-apply one
            -- frame later (outside the container layout pass)
            skin:HookScript(f, "OnShow", function()
                C_Timer.After(0, function()
                    if skin:IsActive() then skin:Safe(ApplyBonusRoll, skin) end
                end)
            end)
            return true
        end
        -- loot spec changed while the window is open
        if type(GetLootSpecialization) == "function" then
            GUI:RegisterEvent("PLAYER_LOOT_SPEC_UPDATED", bonusWatcher, function()
                local f = _G.BonusRollFrame
                if skin:IsActive() and Usable(f) and f:IsShown() then skin:Safe(PaintBonusSpec, skin, f) end
            end)
        end
        if Hook() then return end
        -- defensive: window created later (load-on-demand UI)
        local done = false
        GUI:On("UISTYLING_ADDON_LOADED", bonusWatcher, function()
            if done or not Hook() then return end
            done = true
            if skin:IsActive() then skin:Safe(ApplyBonusRoll, skin) end
        end)
    end,
    apply = ApplyBonusRoll,
    note = "Roll and pass buttons and the roll animation stay Blizzard's; the small icon on the item shows your loot specialization. "
        .. "Position: Frame Mover module. Roll confirmation: Quality of Life > Looting.",
})
