-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Professions
-- Two skins in one file:
--
--   professionsbook  ProfessionsBookFrame (Blizzard_ProfessionsBook): window
--                    box, title, close button, profession tiles (icon, rank
--                    bar, spell buttons), book pages (optional).
--   professions      ProfessionsFrame (Blizzard_Professions): window box,
--                    title, close + maximize / minimize glyphs, bottom tabs,
--                    rank bar, recipe list (search, filter, category rows),
--                    schematic form (reagent slots with quality border,
--                    details pane, buttons, quantity box, check boxes, gear
--                    slots), specializations (tabs + buttons only: the trees,
--                    dials and their art stay untouched) and crafting orders
--                    (recipe list, order type tabs, order list, order view).
--
-- Conservative on purpose: profession artwork (schematic background, spec
-- trees, dials, quality meter) stays Blizzard's; only frames, insets, slots
-- and controls get the flat look. Every Blizzard key is optional, nothing is
-- written onto Blizzard frames (state lives in weak tables), only
-- hooksecurefunc / HookScript through the kit.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Usable = US.Usable

local pcall, type, pairs, ipairs = pcall, type, pairs, ipairs
local issecretvalue = issecretvalue or function() return false end

local PROF                       -- the registered Professions skin (file level hooks)

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function G(name)
    local f = rawget(_G, name)
    if Usable(f) then return f end
    return nil
end

local function PlainNumber(v)
    if type(v) ~= "number" or issecretvalue(v) then return nil end
    return v
end

local function FadeKeys(skin, frame, keys, keep)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then
            if keep then skin:KeepFaded(r) else skin:Fade(r) end
        end
    end
end

local function TextIf(skin, fs, opts)
    if fs then skin:Text(fs, opts) end
end

local function Btn(skin, b, opts)
    if Usable(b) then skin:Button(b, opts) end
end

local function SB(skin, sb)
    if Usable(sb) then skin:ScrollBar(sb) end
end

local function TitleOf(frame)
    if frame.GetTitleText then
        local ok, fs = pcall(frame.GetTitleText, frame)
        if ok and fs then return fs end
    end
    local tc = frame.TitleContainer
    return (tc and tc.TitleText) or frame.TitleText
end

-- optional artwork: faded only when the option asks for it, faded art comes
-- back live when the option is turned on again (kit Unfade)
local function Art(skin, tex, keep)
    if not Usable(tex) then return end
    if keep then skin:Unfade(tex) else skin:Fade(tex) end
end

local function Inset(skin, frame, inset)
    if not Usable(frame) then return end
    if Usable(frame.NineSlice) then skin:Fade(frame.NineSlice) end
    skin:FadeNineSlice(frame)
    skin:Box(frame, { kind = "inset", inset = inset })
end

-------------------------------------------------------------------------------
-- Professions Book
-------------------------------------------------------------------------------
local BOOK_BAR_ART = { "BGLeft", "BGRight", "BGMiddle", "capLeft", "capRight" }
local PRIMARY_INSET = { -6, -3, -6, -3 }
local SECONDARY_INSET = { -6, -3, -6, -5 }

local function BookBar(skin, bar)
    if not Usable(bar) then return end
    FadeKeys(skin, bar, BOOK_BAR_ART)
    skin:StatusBar(bar, { box = true })
    TextIf(skin, bar.rankText)
end

-- texts drawn dark for the parchment: theme text while the pages are faded
-- (kit LightenText; Text without color puts the game's color back)
local function BookText(skin, fs, lighten)
    if not fs then return end
    skin:Text(fs)
    if lighten then skin:LightenText(fs) end
end

-- secure profession spell buttons (skin runs out of combat, see combat = true)
local function BookSpellButton(skin, btn, lighten)
    if not Usable(btn) then return end
    if btn.IconTexture then skin:Icon(btn.IconTexture, { parent = btn }) end
    TextIf(skin, btn.spellString)
    BookText(skin, btn.subSpellString, lighten)
end

local function BookTile(skin, tile, inset, keepPages)
    if not Usable(tile) then return end
    skin:Box(tile, { kind = "panel", inset = inset })
    if tile.IconBorder then skin:Fade(tile.IconBorder) end
    if tile.icon then skin:Icon(tile.icon, { parent = tile }) end
    local lighten = not keepPages
    TextIf(skin, tile.ProfessionName)
    TextIf(skin, tile.specialization)
    TextIf(skin, tile.Rank)
    -- the "missing profession" texts are drawn dark for the parchment
    BookText(skin, tile.missingHeader, lighten)
    BookText(skin, tile.missingText, lighten)
    BookSpellButton(skin, tile.SpellButton1, lighten)
    BookSpellButton(skin, tile.SpellButton2, lighten)
    BookBar(skin, tile.StatusBar)
end

local function ApplyBook(skin)
    local f = G("ProfessionsBookFrame")
    if not f then return end
    local keepPages = skin:DB().keepPages and true or false
    skin:StripFrame(f, { insetBox = false })
    skin:Box(f, { kind = "window" })
    local title = TitleOf(f)
    if title then skin:Title(title) end
    if Usable(f.CloseButton) then skin:CloseButton(f.CloseButton) end
    Art(skin, G("ProfessionsBookPage1"), keepPages)
    Art(skin, G("ProfessionsBookPage2"), keepPages)
    local c = f.ProfessionsContentFrame
    if not Usable(c) then return end
    skin:Safe(BookTile, skin, c.PrimaryProfession1, PRIMARY_INSET, keepPages)
    skin:Safe(BookTile, skin, c.PrimaryProfession2, PRIMARY_INSET, keepPages)
    for i = 1, 3 do
        skin:Safe(BookTile, skin, c["SecondaryProfession" .. i], SECONDARY_INSET, keepPages)
    end
end

-------------------------------------------------------------------------------
-- Professions: window chrome (kit glyphs for maximize / minimize; the kit
-- re-applies TabSystem tab fonts after SetTabSelected)
-------------------------------------------------------------------------------
local function TabSys(skin, tab)
    if Usable(tab) then skin:Tab(tab) end
end

local function Window(skin, pf)
    skin:StripFrame(pf)
    skin:Box(pf, { kind = "window" })
    local title = TitleOf(pf)
    if title then skin:Title(title) end
    if Usable(pf.CloseButton) then skin:CloseButton(pf.CloseButton) end
    local mm = pf.MaximizeMinimize
    if Usable(mm) then
        skin:Glyph(mm.MaximizeButton, "max")
        skin:Glyph(mm.MinimizeButton, "min")
    end
    local ts = pf.TabSystem
    if Usable(ts) and type(ts.tabs) == "table" then
        for _, tab in ipairs(ts.tabs) do TabSys(skin, tab) end
    end
end

-- rank bar: a masked, animated fill (no StatusBar): Blizzard frame art faded,
-- flat track behind the fill, fill + animation untouched
local function RankBar(skin, bar)
    if not Usable(bar) then return end
    FadeKeys(skin, bar, { "Background", "Border" })
    if bar.Fill then skin:Box(bar, { kind = "inset", anchor = bar.Fill, inset = { -1, -1, -1, -1 } }) end
    local rank = bar.Rank
    if type(rank) == "table" then TextIf(skin, rank.Text) end
end

-------------------------------------------------------------------------------
-- Recipe list (crafting page + crafting orders)
-------------------------------------------------------------------------------
local CAT_BAR_ART = { "BorderLeft", "BorderRight", "BorderMid" }

-- pooled rows: category headers get a flat bar, recipe rows keep Blizzard's
-- (colored labels, selection / hover art)
local function RecipeRow(row)
    local skin = PROF
    if not (skin and Usable(row)) then return end
    if row.CollapseButton and row.RankBar then
        skin:Button(row, { noFont = true, inset = { 0, 1, 0, 1 } })
        local bar = row.RankBar
        if Usable(bar) then
            FadeKeys(skin, bar, CAT_BAR_ART)
            skin:StatusBar(bar, { box = true })
            TextIf(skin, bar.Rank)
        end
    end
end

local function RecipeList(skin, list)
    if not Usable(list) then return end
    if list.Background then skin:Fade(list.Background) end
    if Usable(list.BackgroundNineSlice) then skin:Fade(list.BackgroundNineSlice) end
    skin:Box(list, { kind = "inset" })
    if Usable(list.SearchBox) then skin:EditBox(list.SearchBox) end
    if Usable(list.FilterDropdown) then skin:Dropdown(list.FilterDropdown) end
    SB(skin, list.ScrollBar)
    TextIf(skin, list.NoResultsText)
    if Usable(list.ScrollBox) then skin:EachRow(list.ScrollBox, RecipeRow) end
end

-------------------------------------------------------------------------------
-- Reagent slots (ProfessionsButtonTemplate): cropped icon, own pixel border
-- in the item quality color. Blizzard draws the quality as an atlas frame
-- (white vertex color), so the quality comes from SetSlotQuality /
-- SetItemButtonQuality instead of the border color.
-------------------------------------------------------------------------------
local slotQuality = U.WeakTable()  -- button -> quality
local borderOwner = U.WeakTable()  -- IconBorder -> button

local function QualityColor(q)
    if C_Item and C_Item.GetItemQualityColor then
        local ok, r, g, b = pcall(C_Item.GetItemQualityColor, q)
        if ok and PlainNumber(r) and PlainNumber(g) and PlainNumber(b) then return r, g, b end
    end
    local c = rawget(_G, "ITEM_QUALITY_COLORS")
    c = type(c) == "table" and c[q]
    if type(c) == "table" and c.r then return c.r, c.g, c.b end
    return nil
end

local function PaintReagent(btn)
    local skin = PROF
    if not (skin and skin:IsActive()) then return end
    local icon = btn.Icon
    if not icon then return end
    local q = slotQuality[btn]
    local ib = btn.IconBorder
    if q and q >= 2 and Usable(ib) and ib:IsShown() then
        local r, g, b = QualityColor(q)
        if r then
            skin:IconBorderColor(icon, r, g, b, 1)
            return
        end
    end
    skin:IconBorderColor(icon, T:Color("border"))
end

local function OnSlotQuality(btn, quality)
    slotQuality[btn] = PlainNumber(quality)
    PaintReagent(btn)
end

local function OnBorderShown(ib)
    local btn = borderOwner[ib]
    if btn then PaintReagent(btn) end
end

-- the normal texture is the slot frame (faded), but for "modifying required"
-- slots it is Blizzard's green plus icon (kept)
local function UpdateNormal(btn)
    local skin = PROF
    if not (skin and skin:IsActive() and btn.GetNormalTexture) then return end
    local nt = btn:GetNormalTexture()
    if not Usable(nt) then return end
    if btn.showLargeAddIcon then
        nt:SetAlpha(1)
    else
        skin:Fade(nt)
    end
end

local function ReagentButton(skin, btn)
    if not Usable(btn) then return end
    if btn.SlotBackground then skin:Fade(btn.SlotBackground) end
    local icon = btn.Icon
    if not icon then return end
    skin:Icon(icon, { parent = btn })
    local ib = btn.IconBorder
    if Usable(ib) then
        skin:KeepFaded(ib)
        borderOwner[ib] = btn
        skin:SecureHook(ib, "Show", OnBorderShown, "prof-ib-show")
        skin:SecureHook(ib, "Hide", OnBorderShown, "prof-ib-hide")
        skin:SecureHook(ib, "SetShown", OnBorderShown, "prof-ib-shown")
    end
    skin:SecureHook(btn, "SetSlotQuality", OnSlotQuality, "prof-slot-quality")
    skin:SecureHook(btn, "SetItemButtonQuality", OnSlotQuality, "prof-item-quality")
    skin:SecureHook(btn, "SetModifyingRequired", UpdateNormal, "prof-mod-required")
    UpdateNormal(btn)
    PaintReagent(btn)
end

local function ReagentSlot(skin, slot)
    if not Usable(slot) then return end
    TextIf(skin, slot.Name)
    ReagentButton(skin, slot.Button)
    if Usable(slot.Checkbox) then skin:CheckBox(slot.Checkbox) end
end

local function SkinSlots(skin, form)
    local pool = form.reagentSlotPool
    if type(pool) == "table" and type(pool.EnumerateActive) == "function" then
        local slots = {}
        pcall(function()
            for slot in pool:EnumerateActive() do slots[#slots + 1] = slot end
        end)
        for _, slot in ipairs(slots) do skin:Safe(ReagentSlot, skin, slot) end
    end
    skin:Safe(ReagentSlot, skin, form.salvageSlot)
    skin:Safe(ReagentSlot, skin, form.enchantSlot)
end

local function OnFormInit(form)
    if PROF and Usable(form) then SkinSlots(PROF, form) end
end

-------------------------------------------------------------------------------
-- Schematic form
-------------------------------------------------------------------------------
local DETAILS_ART = { "BackgroundTop", "BackgroundMiddle", "BackgroundBottom", "BackgroundMinimized" }

local function Details(skin, d)
    if not Usable(d) then return end
    FadeKeys(skin, d, DETAILS_ART)
    skin:Box(d, { kind = "panel" })
    TextIf(skin, d.Label)
    if type(d.StatLines) == "table" then
        for _, line in ipairs(d.StatLines) do
            if Usable(line) then
                TextIf(skin, line.LeftLabel)
                TextIf(skin, line.RightLabel)
            end
        end
    end
    local fin = d.FinishingReagentSlotContainer
    if Usable(fin) then TextIf(skin, fin.Label) end
end

local function SchematicForm(skin, form, keepArt)
    if not Usable(form) then return end
    if Usable(form.NineSlice) then
        skin:Fade(form.NineSlice)
        skin:Box(form, { kind = "inset" })
    end
    Art(skin, form.Background, keepArt)
    Art(skin, form.MinimalBackground, keepArt)
    for _, k in ipairs({ "TrackRecipeCheckbox", "AllocateBestQualityCheckbox" }) do
        local cb = form[k]
        if Usable(cb) then
            skin:CheckBox(cb)
            TextIf(skin, cb.Text)
        end
    end
    for _, k in ipairs({ "Reagents", "OptionalReagents", "FinishingReagents" }) do
        local c = form[k]
        if Usable(c) then TextIf(skin, c.Label) end
    end
    TextIf(skin, form.OutputText)
    skin:Safe(Details, skin, form.Details)
    SkinSlots(skin, form)
    skin:SecureHook(form, "Init", OnFormInit, "prof-form-init")
end

-------------------------------------------------------------------------------
-- Crafting page
-------------------------------------------------------------------------------
local GEAR_SLOTS = { "Prof0ToolSlot", "Prof0Gear0Slot", "Prof0Gear1Slot", "Prof1ToolSlot", "Prof1Gear0Slot",
                     "Prof1Gear1Slot", "CookingToolSlot", "CookingGear0Slot", "FishingToolSlot" }

local function GearSlot(skin, btn)
    if not Usable(btn) then return end
    skin:FadeRegions(btn, { layers = { BACKGROUND = true } })
    skin:ItemButton(btn)
end

local function MinimizedSearch(skin, page)
    if Usable(page.MinimizedSearchBox) then skin:EditBox(page.MinimizedSearchBox) end
    local res = page.MinimizedSearchResults
    if not Usable(res) then return end
    skin:StripFrame(res)
    skin:Box(res, { kind = "window", title = false })
    local title = TitleOf(res)
    if title then skin:Title(title) end
    if Usable(res.CloseButton) then skin:CloseButton(res.CloseButton) end
    SB(skin, res.ScrollBar)
end

local function CraftingPage(skin, page, keepArt)
    if not Usable(page) then return end
    skin:Safe(RecipeList, skin, page.RecipeList)
    skin:Safe(SchematicForm, skin, page.SchematicForm, keepArt)
    skin:Safe(RankBar, skin, page.RankBar)
    for _, k in ipairs({ "CreateButton", "CreateAllButton", "ViewGuildCraftersButton" }) do Btn(skin, page[k]) end
    if Usable(page.CreateMultipleInputBox) then skin:EditBox(page.CreateMultipleInputBox) end
    local seen = {}
    local function Gear(btn)
        if Usable(btn) and not seen[btn] then
            seen[btn] = true
            skin:Safe(GearSlot, skin, btn)
        end
    end
    if type(page.InventorySlots) == "table" then
        for _, btn in ipairs(page.InventorySlots) do Gear(btn) end
    end
    for _, k in ipairs(GEAR_SLOTS) do Gear(page[k]) end
    local div = page.GearSlotDivider
    if Usable(div) then skin:FadeRegions(div) end
    skin:Safe(MinimizedSearch, skin, page)
end

-------------------------------------------------------------------------------
-- Specializations: tabs and buttons only (trees, dials, path art untouched)
-------------------------------------------------------------------------------
local SPEC_BUTTONS = { "ApplyButton", "UnlockTabButton", "ViewTreeButton", "BackToPreviewButton", "ViewPreviewButton",
                       "BackToFullTreeButton" }

local function SpecTabs(skin, sp)
    local pool = sp.tabsPool
    if type(pool) ~= "table" or type(pool.EnumerateActive) ~= "function" then return end
    local tabs = {}
    pcall(function()
        for tab in pool:EnumerateActive() do tabs[#tabs + 1] = tab end
    end)
    for _, tab in ipairs(tabs) do skin:Safe(TabSys, skin, tab) end
end

local function OnSpecTabs(sp)
    if PROF and Usable(sp) then SpecTabs(PROF, sp) end
end

local function SpecPage(skin, sp)
    if not Usable(sp) then return end
    for _, k in ipairs(SPEC_BUTTONS) do Btn(skin, sp[k]) end
    local dv = sp.DetailedView
    if Usable(dv) then
        Btn(skin, dv.SpendPointsButton)
        Btn(skin, dv.UnlockPathButton)
    end
    SpecTabs(skin, sp)
    skin:SecureHook(sp, "InitializeTabs", OnSpecTabs, "prof-spec-tabs")
end

-------------------------------------------------------------------------------
-- Crafting orders
-------------------------------------------------------------------------------
local ORDER_TABS = { "PublicOrdersButton", "GuildOrdersButton", "NpcOrdersButton", "PersonalOrdersButton" }
local ORDER_BUTTONS = { "BackButton", "StartOrderButton", "DeclineOrderButton", "ReleaseOrderButton", "CreateButton",
                        "CompleteOrderButton", "StartRecraftButton", "StopRecraftButton" }

local function OrderView(skin, ov, keepArt)
    if not Usable(ov) then return end
    local info = ov.OrderInfo
    for _, k in ipairs(ORDER_BUTTONS) do
        Btn(skin, ov[k])
        if Usable(info) then Btn(skin, info[k]) end
    end
    if Usable(info) then
        if info.Background then skin:Fade(info.Background) end
        Inset(skin, info)
    end
    local det = ov.OrderDetails
    if Usable(det) then
        Art(skin, det.Background, keepArt)
        Inset(skin, det)
        skin:Safe(SchematicForm, skin, det.SchematicForm, keepArt)
    end
    skin:Safe(RankBar, skin, ov.RankBar)
    local npc = ov.NPCRewardsFrame
    if Usable(npc) and type(npc.RewardItems) == "table" then
        for _, btn in ipairs(npc.RewardItems) do skin:Safe(ReagentButton, skin, btn) end
    end
    local dlg = ov.DeclineOrderDialog
    if Usable(dlg) then
        Btn(skin, dlg.CancelButton)
        Btn(skin, dlg.ConfirmButton)
    end
end

local function OrdersPage(skin, op, keepArt)
    if not Usable(op) then return end
    local bf = op.BrowseFrame
    if Usable(bf) then
        skin:Safe(RecipeList, skin, bf.RecipeList)
        Btn(skin, bf.SearchButton)
        for _, k in ipairs(ORDER_TABS) do skin:Safe(TabSys, skin, bf[k]) end
        local ol = bf.OrderList
        if Usable(ol) then
            if ol.Background then skin:Fade(ol.Background) end
            if Usable(ol.NineSlice) then skin:Fade(ol.NineSlice) end
            skin:Box(ol, { kind = "inset", inset = { 0, 19, 22, 0 } })
            SB(skin, ol.ScrollBar)
            TextIf(skin, ol.ResultsText)
        end
    end
    skin:Safe(OrderView, skin, op.OrderView, keepArt)
end

-------------------------------------------------------------------------------
-- Apply / restore
-------------------------------------------------------------------------------
local function ApplyProfessions(skin)
    local pf = G("ProfessionsFrame")
    if not pf then return end
    local keepArt = skin:DB().keepArt ~= false
    skin:Safe(Window, skin, pf)
    skin:Safe(CraftingPage, skin, pf.CraftingPage, keepArt)
    skin:Safe(SpecPage, skin, pf.SpecPage)
    skin:Safe(OrdersPage, skin, pf.OrdersPage, keepArt)
end

local function RestoreProfessions()
    for btn in pairs(slotQuality) do slotQuality[btn] = nil end
end

-------------------------------------------------------------------------------
-- Registration
-------------------------------------------------------------------------------
US:RegisterSkin({
    key = "professionsbook", label = "Professions Book", order = 54,
    desc = "Profession overview: profession tiles, rank bars and spell buttons.",
    group = "windows",
    addon = "Blizzard_ProfessionsBook",
    default = "gravity",
    combat = true,                -- the profession spell buttons are secure
    defaults = {
        keepPages = false,        -- keep Blizzard's parchment pages
    },
    apply = ApplyBook,
    options = function(L, ref, H)
        local S = L:Section("Professions Book")
        S:Toggle("Keep book pages", H.Get(ref, "keepPages"), H.Set(ref, "keepPages"),
            "Keeps Blizzard's parchment pages behind the profession tiles (and their dark texts).")
    end,
    note = "Applied out of combat (the profession spell buttons are secure). The unlearn button and the trial "
        .. "lock keep Blizzard's icons; profession icons keep Blizzard's faded look.",
})

PROF = US:RegisterSkin({
    key = "professions", label = "Professions", order = 55,
    desc = "Crafting window: recipe list, schematic and reagent slots, specializations and crafting orders.",
    group = "windows",
    addon = "Blizzard_Professions",
    default = "gravity",
    defaults = {
        keepArt = true,           -- keep the profession background art of the schematic / order details
    },
    apply = ApplyProfessions,
    restore = RestoreProfessions,
    options = function(L, ref, H)
        local S = L:Section("Professions")
        S:Toggle("Keep profession artwork", H.Get(ref, "keepArt"), H.Set(ref, "keepArt"),
            "Keeps the profession background picture behind the recipe schematic and the order details.")
    end,
    note = "Specialization trees, dials and path art, the quality meter, the round output icon, the concentration "
        .. "button, the crafting output log and the guild crafter list keep Blizzard's look. The rank bar keeps "
        .. "its animated fill; recipe rows keep Blizzard's colors and selection art.",
})
