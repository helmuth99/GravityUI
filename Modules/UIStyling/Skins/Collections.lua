-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Collections skin
-- CollectionsJournal (Blizzard_Collections) in the GravityUI look: window
-- box, title, close button, bottom tabs and every tab:
--   Mounts      list rows (icon, selection, unusable), search, filter,
--               insets, mount info, equipment slot, mount button
--   Pets        list rows (quality icon border), pet card, loadout slots,
--               health / xp bars, heal / summon buttons, search, filter
--   Toys        tile cards (icon + name), pages, search, progress bar
--   Heirlooms   tile cards, category headers, pages, dropdowns, progress bar
--   Appearances tabs, inset around the model grid, pages, search, filters,
--               progress bar, sets list rows
--   Campsites   inset, owned filter, pages (only when the frames exist)
--
-- 3D model scenes and the appearance model tiles are never touched: only
-- the frames around them are restyled. Toy / heirloom tiles and the spell
-- buttons are secure templates: the skin itself applies out of combat only
-- (combat = true); state updates afterwards only recolor own textures and
-- font colors. Heirloom tiles created in combat are styled after combat.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Usable = US.Usable

local pcall, type, pairs, ipairs = pcall, type, pairs, ipairs
local max, min, abs = math.max, math.min, math.abs
local issecretvalue = issecretvalue or function() return false end

local function G(name) return rawget(_G, name) end

local function Num(v, fallback)
    if type(v) ~= "number" or issecretvalue(v) then return fallback end
    return v
end

local SKIN                                      -- the registered skin object

local ROW_INSET = { -44, 1, 0, 1 }              -- list rows: the icon sits 42px left of the button
local TILE_INSET = { -4, -4, -148, -4 }         -- toy / heirloom tile: icon + name card
local DIM_BORDER = { 0.22, 0.22, 0.24, 1 }      -- icon border of uncollected tiles

local rowInfo = U.WeakTable()                   -- list row -> { bg, sel, icon, iconBorder }
local selOwner = U.WeakTable()                  -- selected texture of a row -> row
local tiles = U.WeakTable()                     -- toy / heirloom tile -> true
local recolored = U.WeakTable()                 -- font string -> { orig = {r,g,b,a}, ours = {r,g,b} }

-------------------------------------------------------------------------------
-- Small helpers
-------------------------------------------------------------------------------
local function ObjType(r)
    local ok, kind = pcall(r.GetObjectType, r)
    return ok and kind or nil
end
local function IsTexture(r) return ObjType(r) == "Texture" end
local function IsFontString(r) return ObjType(r) == "FontString" end

local function FadeKeys(skin, frame, keys, keep)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then
            if keep then skin:KeepFaded(r) else skin:Fade(r) end
        end
    end
end

local function Texts(skin, frame, keys)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local fs = frame[k]
        if type(fs) == "table" and fs.SetFont then skin:Text(fs) end
    end
end

-- InsetFrameTemplate / CollectionsBackgroundTemplate / InsetFrameTemplate3
local function Inset(skin, frame)
    if not Usable(frame) then return end
    skin:FadeNineSlice(frame)
    if frame.Bg then skin:Fade(frame.Bg) end
    skin:FadeRegions(frame)
    skin:Box(frame, { kind = "inset" })
end

-- status bars with Blizzard caps / borders as plain regions (fill kept)
local BAR_TEXTS = { "text", "Text", "rankText" }
local function Bar(skin, bar, keepColor)
    if not (Usable(bar) and bar.GetStatusBarTexture) then return end
    local fill = bar:GetStatusBarTexture()
    skin:FadeRegions(bar, { keep = fill and { [fill] = true } or nil })
    skin:StatusBar(bar, { box = true, keepColor = keepColor })
    Texts(skin, bar, BAR_TEXTS)
end

-- "x / y collected" boxes (CollectionsCountTemplate)
local function Count(skin, f)
    if not Usable(f) then return end
    Inset(skin, f)
    Texts(skin, f, { "Count", "Label" })
end

-- UIPanelSpellButtonFrameTemplate (summon random favorite, revive pets)
local function SpellFrame(skin, f)
    if not Usable(f) then return end
    local b = f.Button
    if Usable(b) then
        if b.Border then skin:KeepFaded(b.Border) end
        if b.Icon then skin:Icon(b.Icon, { parent = b }) end
    end
    if f.Label then skin:Text(f.Label) end
end

-- icon border color from Blizzard's (faded) quality border; hidden icon -> no border
local function IconFromBorder(icon, border)
    local skin = SKIN
    if not (skin and Usable(icon)) then return end
    if not icon:IsShown() then
        skin:IconBorderColor(icon, 0, 0, 0, 0)
        return
    end
    if Usable(border) and border:IsShown() then
        local r, g, b = border:GetVertexColor()
        r, g, b = Num(r, 1), Num(g, 1), Num(b, 1)
        if max(r, g, b) - min(r, g, b) > 0.1 then
            skin:IconBorderColor(icon, r, g, b, 1)
            return
        end
    end
    skin:IconBorderColor(icon, T:Color("border"))
end

-- own text color on a Blizzard font string that Blizzard recolors on every
-- update; the game's color is remembered for the restore
local function Near(a, b) return abs(Num(a, -1) - b) < 0.01 end
local function IsOurs(fs, rec)
    if not (rec and rec.ours) then return false end
    local r, g, b = fs:GetTextColor()
    return Near(r, rec.ours[1]) and Near(g, rec.ours[2]) and Near(b, rec.ours[3])
end

local function Recolor(fs, r, g, b)
    if not Usable(fs) then return end
    local rec = recolored[fs]
    if not IsOurs(fs, rec) then
        local cr, cg, cb, ca = fs:GetTextColor()
        rec = { orig = { Num(cr, 1), Num(cg, 1), Num(cb, 1), Num(ca, 1) } }
        recolored[fs] = rec
    end
    rec.ours = { r, g, b }
    fs:SetTextColor(r, g, b, 1)
end

local function Uncolor(fs)
    local rec = fs and recolored[fs]
    if not rec then return end
    recolored[fs] = nil
    if Usable(fs) and IsOurs(fs, rec) then
        local o = rec.orig
        pcall(fs.SetTextColor, fs, o[1], o[2], o[3], o[4])
    end
end

-------------------------------------------------------------------------------
-- Page buttons (kit: flat box + own chevron)
-------------------------------------------------------------------------------
local function PageButton(skin, btn, prev)
    skin:PageButton(btn, prev, { inset = { 6, 6, 6, 6 } })
end

-- CollectionsPagingFrameTemplate / PagingControlsHorizontalTemplate
local function Paging(skin, pf)
    if not Usable(pf) then return end
    PageButton(skin, pf.PrevPageButton, true)
    PageButton(skin, pf.NextPageButton, false)
    if pf.PageText then skin:Text(pf.PageText) end
end

-------------------------------------------------------------------------------
-- List rows (mounts, pets, appearance sets): pooled, styled on every reuse
-------------------------------------------------------------------------------
local function RowBorder()
    local r, g, b, a = T:Color("border")
    return r, g, b, (a or 1) * 0.8
end

local function PaintRow(row, hover)
    local skin = SKIN
    local st = rowInfo[row]
    local box = st and skin and skin:GetBox(row)
    if not box then return end
    if hover == nil then hover = row:IsMouseOver() and true or false end
    local sel = Usable(st.sel) and st.sel:IsShown() and true or false
    local red = false
    if Usable(st.bg) then
        -- Blizzard tints the (faded) row background red for mounts / pets you can never use
        local r, g = st.bg:GetVertexColor()
        red = Num(r, 1) > 0.9 and Num(g, 1) < 0.2
    end
    local pr, pg, pb = T:Color(sel and "panelLight" or "panel")
    if red then pr, pg, pb = 0.3, 0.06, 0.06 end
    box.bg:SetVertexColor(pr, pg, pb, sel and 0.9 or 0.55)
    if hover or sel then
        skin:BoxBorder(row, T:Accent())
    elseif red then
        skin:BoxBorder(row, 0.8, 0.15, 0.15, 1)
    else
        skin:BoxBorder(row, RowBorder())
    end
    IconFromBorder(st.icon, st.iconBorder)
end

local function RowEnter(row) PaintRow(row, true) end
local function RowLeave(row) PaintRow(row, false) end
local function SelChanged(tex)
    local row = selOwner[tex]
    if row then PaintRow(row) end
end

local ROW_TEXTS = { "name", "subName", "SteadyFlightLabel", "Name", "Label" }

local function StyleListRow(row)
    local skin = SKIN
    if not (skin and Usable(row)) then return end
    local st = rowInfo[row]
    if not st then
        st = {}
        rowInfo[row] = st
    end
    st.bg = row.background or row.Background
    st.sel = row.selectedTexture or row.SelectedTexture
    st.icon = row.icon or (Usable(row.IconFrame) and row.IconFrame.Icon) or nil
    st.iconBorder = row.iconBorder
    if st.bg then skin:KeepFaded(st.bg) end
    if Usable(st.sel) then
        skin:KeepFaded(st.sel)
        selOwner[st.sel] = row
        for _, m in ipairs({ "Show", "Hide", "SetShown" }) do skin:SecureHook(st.sel, m, SelChanged, "c-sel") end
    end
    if st.iconBorder then skin:KeepFaded(st.iconBorder) end
    local hl = row.HighlightTexture or (row.GetHighlightTexture and row:GetHighlightTexture())
    if hl then skin:KeepFaded(hl) end
    skin:Box(row, { kind = "panel", inset = ROW_INSET })
    if st.icon then
        local parent = Usable(row.IconFrame) and st.icon == row.IconFrame.Icon and row.IconFrame or row
        skin:Icon(st.icon, { parent = parent })
    end
    Texts(skin, row, ROW_TEXTS)
    skin:HookScript(row, "OnEnter", RowEnter, "c-row-enter")
    skin:HookScript(row, "OnLeave", RowLeave, "c-row-leave")
    PaintRow(row)
end

-------------------------------------------------------------------------------
-- Toy / heirloom tiles (CollectionsSpellButtonTemplate, secure)
-------------------------------------------------------------------------------
local TILE_ART = { "slotFrameCollected", "slotFrameUncollected", "slotFrameUncollectedInnerGlow" }

-- after Blizzard's update: dim border + readable text for uncollected tiles
local function PaintTile(btn)
    local skin = SKIN
    if not (skin and tiles[btn] and Usable(btn)) then return end
    local unc = btn.slotFrameUncollected
    local uncollected = Usable(unc) and unc:IsShown() and true or false
    if btn.iconTexture then
        if uncollected then
            skin:IconBorderColor(btn.iconTexture, DIM_BORDER[1], DIM_BORDER[2], DIM_BORDER[3], DIM_BORDER[4])
        else
            skin:IconBorderColor(btn.iconTexture, T:Color("border"))
        end
    end
    local dr, dg, db = T:Color("textDim")
    if uncollected then Recolor(btn.name, dr, dg, db) else Uncolor(btn.name) end
    -- heirloom PvP tag: Blizzard's dark olive / brown is unreadable on the flat background
    if btn.special then Recolor(btn.special, dr, dg, db) end
end

local function Tile(skin, btn)
    if not Usable(btn) then return end
    FadeKeys(skin, btn, TILE_ART, true)
    skin:Box(btn, { kind = "panel", inset = TILE_INSET })
    if btn.iconTexture then skin:Icon(btn.iconTexture, { parent = btn }) end
    -- same spot as iconTexture: crop only, no second border
    if btn.iconTextureUncollected then
        skin:Icon(btn.iconTextureUncollected, { parent = btn, color = { 0, 0, 0, 0 } })
    end
    Texts(skin, btn, { "name", "special" })
    tiles[btn] = true
    PaintTile(btn)
end

-- heirloom category header (HeirloomHeaderTemplate)
local function Header(skin, h)
    if not Usable(h) then return end
    skin:FadeRegions(h, { layers = { BACKGROUND = true } })
    skin:Box(h, { kind = "panel", inset = { 40, 1, 40, 1 } })
    if h.text then
        local r, g, b = T:Accent()
        skin:Text(h.text, { color = { r, g, b } })
    end
end

local function SkinHeirloomPage()
    local skin = SKIN
    local hj = G("HeirloomsJournal")
    if not (skin and skin:IsActive() and Usable(hj)) then return end
    if type(hj.heirloomEntryFrames) == "table" then
        for _, b in ipairs(hj.heirloomEntryFrames) do skin:Safe(Tile, skin, b) end
    end
    if type(hj.heirloomHeaderFrames) == "table" then
        for _, h in ipairs(hj.heirloomHeaderFrames) do skin:Safe(Header, skin, h) end
    end
end

local function OnHeirloomLayout()
    if InCombatLockdown() then
        GUI:RunOOC(SkinHeirloomPage, "uistyling-collections-heirlooms")
        return
    end
    SkinHeirloomPage()
end

local function OnHeirloomButton(_, btn)
    if not Usable(btn) then return end
    if not tiles[btn] then
        -- new pooled tile (secure template): style it out of combat
        OnHeirloomLayout()
        return
    end
    PaintTile(btn)
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local function SkinWindow(skin, cj)
    skin:StripFrame(cj)
    skin:Box(cj, { kind = "window" })
    local title
    if cj.GetTitleText then
        local ok, fs = pcall(cj.GetTitleText, cj)
        if ok then title = fs end
    end
    title = title or (cj.TitleContainer and cj.TitleContainer.TitleText)
    if title then skin:Title(title) end
    local close = cj.CloseButton or G("CollectionsJournalCloseButton")
    if close then skin:CloseButton(close) end
    local tc = cj.TabContainer
    if Usable(tc) and type(tc.Tabs) == "table" then
        for _, tab in ipairs(tc.Tabs) do
            if Usable(tab) then skin:Tab(tab) end
        end
    end
    for i = 1, 8 do
        local tab = G("CollectionsJournalTab" .. i)
        if Usable(tab) then skin:Tab(tab) end
    end
end

-------------------------------------------------------------------------------
-- Mounts
-------------------------------------------------------------------------------
-- scenic background behind the mount model (option)
local MOUNT_BG = { "YesMountsTex", "NoMountsTex" }
local function MountBackground(skin, md)
    local keep = skin:DB().keepMountBackground ~= false
    local list = {}
    for _, k in ipairs(MOUNT_BG) do
        if md[k] then list[#list + 1] = md[k] end
    end
    local so = md.ShadowOverlay
    if Usable(so) then
        for _, r in ipairs({ so:GetRegions() }) do
            if IsTexture(r) then list[#list + 1] = r end
        end
    end
    for _, r in ipairs(list) do
        if Usable(r) then
            if keep then
                skin:Unfade(r)
            else
                skin:Fade(r)
            end
        end
    end
end

-- MountEquipmentButtonTemplate
local function EquipSlot(skin, btn)
    if not Usable(btn) then return end
    skin:FadeRegions(btn, { layers = { BACKGROUND = true } })
    FadeKeys(skin, btn, { "ItemBorder", "SlotBorder", "SlotBorderOpen" })
    skin:Box(btn, { kind = "inset", inset = { 4, 4, 4, 4 } })
    if btn.ItemIcon then skin:Icon(btn.ItemIcon, { parent = btn, color = { 0, 0, 0, 0 } }) end
end

local function SkinMounts(skin)
    local mj = G("MountJournal")
    if not Usable(mj) then return end
    for _, k in ipairs({ "LeftInset", "RightInset", "BottomLeftInset" }) do Inset(skin, mj[k]) end
    Count(skin, mj.MountCount)
    if mj.searchBox then skin:EditBox(mj.searchBox) end
    if Usable(mj.FilterDropdown) then skin:Dropdown(mj.FilterDropdown) end
    if mj.ScrollBar then skin:ScrollBar(mj.ScrollBar) end
    skin:EachRow(mj.ScrollBox, StyleListRow)
    if Usable(mj.MountButton) then skin:Button(mj.MountButton) end
    SpellFrame(skin, mj.SummonRandomFavoriteSpellFrame)

    local bl = mj.BottomLeftInset
    if Usable(bl) then
        EquipSlot(skin, bl.SlotButton)
        Texts(skin, bl, { "SlotLabel", "SlotRequirementLabel" })
    end

    local md = mj.MountDisplay
    if Usable(md) then
        MountBackground(skin, md)
        if md.NoMounts then skin:Text(md.NoMounts) end
        local ib = md.InfoButton
        if Usable(ib) then
            if ib.Icon then skin:Icon(ib.Icon, { parent = ib }) end
            Texts(skin, ib, { "Name", "Source", "Lore" })
        end
        local ms = md.ModelScene
        local tp = Usable(ms) and ms.TogglePlayer
        if Usable(tp) then
            skin:CheckBox(tp, { inset = 6, markInset = 10 })
            if tp.TogglePlayerText then skin:Text(tp.TogglePlayerText) end
        end
    end
end

-------------------------------------------------------------------------------
-- Pets
-------------------------------------------------------------------------------
local function PaintLoadout()
    local pj = G("PetJournal")
    local lo = Usable(pj) and pj.Loadout
    if not Usable(lo) then return end
    for i = 1, 3 do
        local p = lo["Pet" .. i]
        if Usable(p) then IconFromBorder(p.icon, p.qualityBorder) end
    end
end

local function PaintPetCard(pc)
    pc = Usable(pc) and pc or G("PetJournalPetCard")
    local pi = Usable(pc) and pc.PetInfo
    if Usable(pi) then IconFromBorder(pi.icon, pi.qualityBorder) end
end

-- ability buttons of a loadout slot (CompanionLoadOutSpellTemplate)
local function LoadoutSpell(skin, b)
    if not Usable(b) then return end
    skin:FadeRegions(b, { layers = { BACKGROUND = true } })
    if b.icon then skin:Icon(b.icon, { parent = b }) end
end

-- CompanionLoadOutTemplate (the model scene of the slot stays as it is)
local function LoadoutPlate(skin, p)
    if not Usable(p) then return end
    skin:FadeRegions(p, { layers = { BACKGROUND = true } })
    FadeKeys(skin, p, { "iconBorder", "qualityBorder" }, true)
    skin:Box(p, { kind = "panel", inset = { 1, 1, 1, 1 } })
    if p.icon then skin:Icon(p.icon, { parent = p }) end
    Texts(skin, p, { "name", "subName" })
    local hf = p.healthFrame
    if Usable(hf) then
        Bar(skin, hf.healthBar, true)
        if hf.healthValue then skin:Text(hf.healthValue) end
    end
    Bar(skin, p.xpBar, true)
    for i = 1, 3 do LoadoutSpell(skin, p["spell" .. i]) end
    local help = p.helpFrame
    if Usable(help) then
        skin:FadeRegions(help)
        if help.text then skin:Text(help.text) end
    end
    if Usable(p.requirement) and p.requirement.str then skin:Text(p.requirement.str) end
    if Usable(p.emptyslot) then Texts(skin, p.emptyslot, { "slot", "draghere" }) end
end

local function SkinPetCard(skin, pc)
    if not Usable(pc) then return end
    skin:FadeRegions(pc, { layers = { BACKGROUND = true } })     -- card art, ability plates, shadow
    local pi = pc.PetInfo
    if Usable(pi) then
        if pi.qualityBorder then skin:KeepFaded(pi.qualityBorder) end
        if pi.icon then skin:Icon(pi.icon, { parent = pi }) end
        Texts(skin, pi, { "name", "subName" })
    end
    if Usable(pc.TypeInfo) and pc.TypeInfo.type then skin:Text(pc.TypeInfo.type) end
    local hf = pc.HealthFrame
    if Usable(hf) then
        Bar(skin, hf.healthBar, true)
        if hf.health then skin:Text(hf.health) end
    end
    if Usable(pc.PowerFrame) and pc.PowerFrame.power then skin:Text(pc.PowerFrame.power) end
    if Usable(pc.SpeedFrame) and pc.SpeedFrame.speed then skin:Text(pc.SpeedFrame.speed) end
    if Usable(pc.QualityFrame) and pc.QualityFrame.quality then skin:Text(pc.QualityFrame.quality) end
    Bar(skin, pc.xpBar, true)
    for i = 1, 6 do
        local b = pc["spell" .. i]
        if Usable(b) and b.icon then skin:Icon(b.icon, { parent = b }) end
    end
    if pc.CannotBattleText then skin:Text(pc.CannotBattleText) end
    PaintPetCard(pc)
end

local function SkinPets(skin)
    local pj = G("PetJournal")
    if not Usable(pj) then return end
    for _, k in ipairs({ "LeftInset", "PetCardInset", "RightInset" }) do Inset(skin, pj[k]) end
    Count(skin, pj.PetCount)
    if pj.searchBox then skin:EditBox(pj.searchBox) end
    if Usable(pj.FilterDropdown) then skin:Dropdown(pj.FilterDropdown) end
    if pj.ScrollBar then skin:ScrollBar(pj.ScrollBar) end
    skin:EachRow(pj.ScrollBox, StyleListRow)
    SpellFrame(skin, pj.HealPetSpellFrame)
    SpellFrame(skin, pj.SummonRandomPetSpellFrame)
    for _, k in ipairs({ "FindBattleButton", "SummonButton" }) do
        if Usable(pj[k]) then skin:Button(pj[k]) end
    end
    -- frame art around the three battle slots (header text has no key)
    local lb = pj.loadoutBorder
    if Usable(lb) then
        skin:FadeRegions(lb)
        for _, r in ipairs({ lb:GetRegions() }) do
            if IsFontString(r) then skin:Text(r) end
        end
    end
    local lo = pj.Loadout
    if Usable(lo) then
        for i = 1, 3 do skin:Safe(LoadoutPlate, skin, lo["Pet" .. i]) end
    end
    skin:Safe(SkinPetCard, skin, pj.PetCard)
    if Usable(pj.AchievementStatus) and pj.AchievementStatus.SumText then
        skin:Text(pj.AchievementStatus.SumText)
    end
    PaintLoadout()
end

-------------------------------------------------------------------------------
-- Toys / heirlooms
-------------------------------------------------------------------------------
local function SkinToys(skin)
    local tb = G("ToyBox")
    if not Usable(tb) then return end
    Bar(skin, tb.ProgressTracker)
    if tb.searchBox then skin:EditBox(tb.searchBox) end
    if Usable(tb.FilterDropdown) then skin:Dropdown(tb.FilterDropdown) end
    local icons = tb.iconsFrame
    if Usable(icons) then
        Inset(skin, icons)
        for i = 1, 30 do
            local b = icons["spellButton" .. i]
            if Usable(b) then skin:Safe(Tile, skin, b) end
        end
    end
    Paging(skin, tb.PagingFrame)
end

local function SkinHeirlooms(skin)
    local hj = G("HeirloomsJournal")
    if not Usable(hj) then return end
    Bar(skin, hj.progressBar)
    if hj.SearchBox then skin:EditBox(hj.SearchBox) end
    for _, k in ipairs({ "FilterDropdown", "ClassDropdown" }) do
        if Usable(hj[k]) then skin:Dropdown(hj[k]) end
    end
    Inset(skin, hj.iconsFrame)
    Paging(skin, hj.PagingFrame)
    SkinHeirloomPage()
end

-------------------------------------------------------------------------------
-- Appearances (model tiles and slot buttons keep Blizzard's look)
-------------------------------------------------------------------------------
local function SkinWardrobe(skin)
    local wf = G("WardrobeCollectionFrame")
    if not Usable(wf) then return end
    for _, k in ipairs({ "ItemsTab", "SetsTab" }) do
        if Usable(wf[k]) then skin:Tab(wf[k]) end
    end
    if wf.SearchBox then skin:EditBox(wf.SearchBox) end
    Bar(skin, wf.progressBar)
    for _, k in ipairs({ "FilterButton", "ClassDropdown" }) do
        if Usable(wf[k]) then skin:Dropdown(wf[k]) end
    end

    local items = wf.ItemsCollectionFrame
    if Usable(items) then
        Inset(skin, items)                       -- background only; the models are child frames
        Paging(skin, items.PagingFrame)
        if Usable(items.WeaponDropdown) then skin:Dropdown(items.WeaponDropdown) end
    end

    local sets = wf.SetsCollectionFrame
    if Usable(sets) then
        Inset(skin, sets.LeftInset)
        Inset(skin, sets.RightInset)             -- the set model draws on top
        local lc = sets.ListContainer
        if Usable(lc) then
            if lc.ScrollBar then skin:ScrollBar(lc.ScrollBar) end
            skin:EachRow(lc.ScrollBox, StyleListRow)
        end
        local df = sets.DetailsFrame
        if Usable(df) then
            -- Name auto-scales its font: left alone
            Texts(skin, df, { "LongName", "Label" })
            if Usable(df.VariantSetsDropdown) then skin:Dropdown(df.VariantSetsDropdown) end
        end
    end
end

-------------------------------------------------------------------------------
-- Warband campsites (defensive: only when the frames exist)
-------------------------------------------------------------------------------
local function SkinWarband(skin)
    local wj = G("WarbandSceneJournal")
    local f = Usable(wj) and wj.IconsFrame
    if not Usable(f) then return end
    Inset(skin, f)
    local icons = f.Icons
    local ctl = Usable(icons) and icons.Controls
    if not Usable(ctl) then return end
    local so = ctl.ShowOwned
    if Usable(so) then
        if Usable(so.Checkbox) then skin:CheckBox(so.Checkbox, { inset = 1, markInset = 4 }) end
        if so.Text then skin:Text(so.Text) end
    end
    Paging(skin, ctl.PagingControls)
end

-------------------------------------------------------------------------------
-- Apply / restore
-------------------------------------------------------------------------------
local function Apply(skin)
    local cj = G("CollectionsJournal")
    if not Usable(cj) then return end
    skin:Safe(SkinWindow, skin, cj)
    skin:Safe(SkinMounts, skin)
    skin:Safe(SkinPets, skin)
    skin:Safe(SkinToys, skin)
    skin:Safe(SkinHeirlooms, skin)
    skin:Safe(SkinWardrobe, skin)
    skin:Safe(SkinWarband, skin)
end

local function Restore()
    for fs, rec in pairs(recolored) do
        if Usable(fs) and IsOurs(fs, rec) then
            local o = rec.orig
            pcall(fs.SetTextColor, fs, o[1], o[2], o[3], o[4])
        end
        recolored[fs] = nil
    end
    for b in pairs(tiles) do tiles[b] = nil end
end

SKIN = US:RegisterSkin({
    key = "collections", label = "Collections", order = 50,
    desc = "Mounts, pets, toys, heirlooms, appearances and campsites: lists, tiles, pages and bars.",
    group = "windows",
    addon = "Blizzard_Collections",
    default = "gravity",
    combat = true,                              -- toy / heirloom tiles and spell buttons are secure
    defaults = {
        keepMountBackground = true,             -- Blizzard's scenic background behind the mount model
    },
    note = "3D models, the appearance model tiles, appearance slot buttons, campsite cards and the pet ability "
        .. "flyout keep Blizzard's look; only the frames around them are restyled. Applies out of combat. A toy "
        .. "unwrapped with fanfare may show its Blizzard slot frame until the next page update.",

    setup = function(skin)
        skin:SecureHook("MountJournal_InitMountButton", StyleListRow, "c-mount-init")
        skin:SecureHook("PetJournal_InitPetButton", StyleListRow, "c-pet-init")
        skin:SecureHook("PetJournal_UpdatePetLoadOut", PaintLoadout, "c-pet-loadout")
        skin:SecureHook("PetJournal_UpdatePetCard", PaintPetCard, "c-pet-card")
        skin:SecureHook("ToySpellButton_UpdateButton", PaintTile, "c-toy-update")
        local hj = G("HeirloomsJournal")
        if Usable(hj) then
            skin:SecureHook(hj, "UpdateButton", OnHeirloomButton, "c-heir-button")
            skin:SecureHook(hj, "LayoutCurrentPage", OnHeirloomLayout, "c-heir-layout")
        end
    end,

    apply = Apply,
    restore = Restore,

    options = function(L, ref, H)
        local S = L:Section("Collections")
        S:Toggle("Keep mount backgrounds", H.Get(ref, "keepMountBackground"), H.Set(ref, "keepMountBackground"),
            "Blizzard's scenic background behind the mount model. Off: the flat inset color.")
    end,
})
