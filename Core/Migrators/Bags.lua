-------------------------------------------------------------------------------
-- GravityUI v2 - Migration: Bags
--
-- Source: the external suite's bag module. Its settings live in
--   EllesmereUIDB.profiles[active].addons.EllesmereUIBags  (only values that
--   differ from its defaults are saved, so its defaults are merged below)
-- and a few account-wide keys in the root (item -> category assignments,
-- junk marks are assignments to its junk category).
--
--   window: bagDefaultBagType / bagDisplayMode -> view, bagColumns, bagSlotSize,
--           bagSlotSpacing, bagScale, bagBgColor + bagBgOpacity, bagSlotBgColor,
--           bagWindowLocked, bagsPosition -> mover "Bags"
--   items:  showItemlevelInBags (+ custom color), itemlevelFontSize,
--           bagCountFontSize, bagCatTitleSize, bagDisplayBindType,
--           bagQualityBorder, bagDesaturateJunkItems, bagShowJunkCoin,
--           bagItemIconZoom, bagMergeDuplicates
--   behaviour: bagAutoOpenWindows / bagAutoCloseWindows, bagOpenWithCharacter,
--           bagSlotCountFormat, bagSortToBottom
--   categories: bagDisabledCategories, bagCategoryOrder, bagShowRecentItems,
--           bagCategorizeReagents, bagUserCategories (+ their assigned items)
--           -> custom categories matching those item IDs
--   bank:   bankColumns, bankGroupByCategory, bankWindowLocked, bankPosition
--   global: assignments to built-in categories -> global.bags.assign,
--           junk assignments -> global.bags.junk
-- Not mapped (no counterpart): list / compact display, pinned items, recent
-- item options, sidebar, groups, expansion nesting, gear-by-slot, hold
-- layout, auto size, strata, gradients, offline bank, auto gold.
-- Skipped completely when the suite had switched its bag module off by
-- itself (another bag addon was enabled) - nothing of it was ever in use.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

local MOD = "bags"
local SRC = "EllesmereUIBags"

-- source defaults (missing keys = these values)
local DEF = {
    bagDisplayMode = "grid", bagDefaultBagType = "all", bagScale = 1, bagSlotSize = 34, bagSlotSpacing = 4,
    bagColumns = 12, bagBgOpacity = 100, bagQualityBorder = true, showItemlevelInBags = true,
    itemlevelUseCustomColor = false, itemlevelFontSize = 12, bagDisplayBindType = false, bagCountFontSize = 11,
    bagCatTitleSize = 11, bagMergeDuplicates = true, bagDesaturateJunkItems = false, bagShowJunkCoin = false,
    bagItemIconZoom = 0.08, bagSlotCountFormat = "used_total", bagSortToBottom = false, bagOpenWithCharacter = false,
    bagShowRecentItems = true, bagCategorizeReagents = false, bagWindowLocked = false, bankWindowLocked = false,
    enhancedBags = true,
}

-- auto open keys of the source -> ours
local OPEN_KEYS = { merchant = "merchant", mail = "mail", bank = "bank", auction = "auction", scrapper = "scrapper",
                    itemInteraction = "upgrade", azerite = "upgrade" }

-- category name of the source -> our key (by words in the name)
local CAT_WORDS = {
    { "weapon", "weapons" }, { "armor", "armor" }, { "set", "sets" }, { "consum", "consumables" },
    { "enhance", "enhancements" }, { "trade", "tradegoods" }, { "profession", "professions" },
    { "reagent", "reagentbag" }, { "quest", "quest" }, { "housing", "housing" }, { "recent", "new" },
    { "junk", "junk" }, { "misc", "misc" },
}

local function CatKey(name)
    if type(name) ~= "string" then return nil end
    local n = name:lower()
    for _, e in ipairs(CAT_WORDS) do
        if n:find(e[1], 1, true) then return e[2] end
    end
end

local function Source(raw)
    local d = U.DeepCopy(raw)
    for k, v in pairs(DEF) do
        if d[k] == nil then d[k] = v end
    end
    return d
end

local function Num(v, lo, hi, fb)
    v = tonumber(v)
    if not v then return fb end
    return math.min(math.max(v, lo), hi)
end

local function Skipped(eui)
    local root = eui and eui.root
    return type(root) == "table" and root.bagsAutoDisabled and not root.bagsUserChosen
end

-- position of the source -> mover (offsets are in the window's own scale)
local function MoverPos(ctx, p, scale)
    if type(p) ~= "table" or not p.point then return nil end
    local s = tonumber(scale) or 1
    local x = (tonumber(p.x) or 0) * s
    local y = (tonumber(p.y) or 0) * s
    return ctx:Pos("eui", p.point, "UIParent", p.relativePoint or p.relPoint or p.point, x, y)
end

local function FromEUI(eui, prof, ctx)
    local raw = eui:Module(SRC)
    if type(raw) ~= "table" then return end
    if Skipped(eui) then
        ctx:Unmapped(MOD, SRC, "its bag module was switched off by the suite itself (another bag addon) - nothing imported")
        return
    end
    local d = Source(raw)
    local out = H.Section(prof, MOD)

    if d.enhancedBags == false then
        H.Section(prof, "modules").Bags = false
        ctx:Mapped(MOD, "enhancedBags = false", "modules.Bags = false (Blizzard bags)")
    end

    -- view
    local view = ({ all = "categories", onebag = "onebag", multibag = "perbag" })[d.bagDefaultBagType] or "categories"
    out.view = view
    ctx:Mapped(MOD, "bagDefaultBagType", "view")
    if d.bagDisplayMode == "list" then ctx:Unmapped(MOD, "bagDisplayMode = list", "no list view - icons are used") end

    -- size / layout
    out.columns = U.Round(Num(d.bagColumns, 6, 30, 12))
    out.iconSize = U.Round(Num(ctx:Scale(d.bagSlotSize, "eui"), 24, 56, 36))
    out.spacing = U.Round(Num(ctx:Scale(d.bagSlotSpacing, "eui"), 0, 12, 4))
    out.scale = Num(d.bagScale, 0.5, 1.5, 1)
    out.locked = d.bagWindowLocked == true
    ctx:Mapped(MOD, "bagColumns / bagSlotSize / bagSlotSpacing / bagScale / bagWindowLocked",
        "columns / iconSize / spacing / scale / locked")

    -- colors (only when the user picked them; otherwise the theme stays)
    if type(raw.bagBgColor) == "table" then
        local c = H.Color(raw.bagBgColor, true)
        if c then
            c[4] = (c[4] or 1) * (Num(d.bagBgOpacity, 0, 100, 100) / 100)
            out.bgColor = c
            out.useThemeColors = false
            ctx:Mapped(MOD, "bagBgColor + bagBgOpacity", "bgColor (theme colors off)")
        end
    end
    if type(raw.bagSlotBgColor) == "table" then
        local c = H.Color(raw.bagSlotBgColor, true)
        if c then
            out.slotColor = c
            ctx:Mapped(MOD, "bagSlotBgColor", "slotColor")
        end
    end
    if raw.bagBgGradientEnabled then ctx:Unmapped(MOD, "bagBgGradient*", "no gradient background") end

    -- item overlays
    out.showItemLevel = d.showItemlevelInBags ~= false
    out.ilvlColor = d.itemlevelUseCustomColor and "custom" or "quality"
    local ic = H.Color(d.itemlevelCustomColor)
    if ic then out.ilvlCustom = ic end
    out.ilvlFont = { font = "", outline = "OUTLINE", size = U.Round(Num(d.itemlevelFontSize, 7, 20, 11)) }
    out.countFont = { font = "", outline = "OUTLINE", size = U.Round(Num(d.bagCountFontSize, 7, 20, 12)) }
    out.titleFont = { font = "", outline = "global", size = U.Round(Num(d.bagCatTitleSize, 7, 20, 12)) }
    out.showBindText = d.bagDisplayBindType == true
    out.qualityBorder = d.bagQualityBorder ~= false
    out.junkDesaturate = d.bagDesaturateJunkItems == true
    out.junkCoin = d.bagShowJunkCoin == true
    out.iconZoom = Num(d.bagItemIconZoom, 0, 0.2, 0.08)
    out.mergeStacks = d.bagMergeDuplicates ~= false
    ctx:Mapped(MOD, "item level / count / title / bind text / quality border / junk visuals / icon zoom / merge duplicates",
        "showItemLevel, ilvlColor, ilvlFont, countFont, titleFont, showBindText, qualityBorder, junkDesaturate, junkCoin, iconZoom, mergeStacks")

    -- behaviour
    out.freeFormat = ({ used_total = "used_total", free_total = "free_total", free = "free" })[d.bagSlotCountFormat] or "free_total"
    out.reverseSort = d.bagSortToBottom == true
    out.openWithCharacter = d.bagOpenWithCharacter == true
    local ao = { merchant = true, mail = true, bank = true, auction = true, trade = true, guildbank = true,
                 scrapper = true, upgrade = true, socket = true, other = true }
    if type(raw.bagAutoOpenWindows) == "table" then
        for k, v in pairs(raw.bagAutoOpenWindows) do
            local ours = OPEN_KEYS[k]
            if ours and v == false then ao[ours] = false end
        end
    end
    out.autoOpen = ao
    local closeOff, closeAny = 0, 0
    if type(raw.bagAutoCloseWindows) == "table" then
        for _, v in pairs(raw.bagAutoCloseWindows) do
            closeAny = closeAny + 1
            if v == false then closeOff = closeOff + 1 end
        end
    end
    out.autoClose = not (closeAny > 0 and closeOff >= 4)
    if closeOff > 0 and closeOff < 4 then
        ctx:Unmapped(MOD, "bagAutoCloseWindows", "auto close is one switch here (kept on)")
    end
    ctx:Mapped(MOD, "bagSlotCountFormat / bagSortToBottom / bagOpenWithCharacter / bagAutoOpenWindows",
        "freeFormat / reverseSort / openWithCharacter / autoOpen")

    -- categories
    local dis = {}
    if type(raw.bagDisabledCategories) == "table" then
        for name, v in pairs(raw.bagDisabledCategories) do
            local k = CatKey(name)
            if k and v then dis[k] = true end
        end
    end
    if d.bagShowRecentItems == false then dis.new = true end
    if d.bagCategorizeReagents then dis.reagentbag = true end
    dis.misc, dis.empty = nil, nil
    out.catDisabled = dis
    if type(raw.bagCategoryOrder) == "table" then
        local order, seen = {}, {}
        for _, name in ipairs(raw.bagCategoryOrder) do
            local k = CatKey(name)
            if k and not seen[k] then
                order[#order + 1] = k
                seen[k] = true
            end
        end
        if #order > 0 then out.catOrder = order end
    end
    ctx:Mapped(MOD, "bagDisabledCategories / bagCategoryOrder / bagShowRecentItems / bagCategorizeReagents",
        "catDisabled / catOrder")

    -- user categories with the items assigned to them
    local assign = eui.root and type(eui.root.bagItemAssignments) == "table" and eui.root.bagItemAssignments or {}
    if type(raw.bagUserCategories) == "table" then
        local custom = {}
        for i, c in ipairs(raw.bagUserCategories) do
            if type(c) == "table" and type(c.name) == "string" then
                local ids = {}
                for id, catName in pairs(assign) do
                    if catName == c.key or catName == c.name then ids[#ids + 1] = tostring(id) end
                end
                table.sort(ids)
                custom[#custom + 1] = { key = ("m%d"):format(i), name = c.name, match = table.concat(ids, ", "), enabled = true }
            end
        end
        if #custom > 0 then
            out.custom = custom
            ctx:Mapped(MOD, "bagUserCategories", ("custom (%d categories, assigned items as item IDs)"):format(#custom))
        end
    end
    for _, k in ipairs({ "bagShowPinnedItems", "bagHidePinnedInCategories", "bagRecentNewOnly", "bagHoldLayout",
                         "bagAutoSize", "bagNestByExpansion", "bagArmoryGroupBySlot", "bagFrameStrata",
                         "bagSplitSetGearBySet", "bagShowSetGearName", "bagStackSplitter" }) do
        if raw[k] ~= nil then ctx:Unmapped(MOD, k, "no counterpart") end
    end

    -- positions
    local pos = MoverPos(ctx, raw.bagsPosition, d.bagScale)
    if pos then
        ctx:SetMover(prof, "Bags", pos)
        ctx:Mapped(MOD, "bagsPosition", "movers.Bags")
    end

    -- bank
    local bank = H.Section(out, "bank")
    if raw.bankColumns ~= nil then bank.columns = U.Round(Num(raw.bankColumns, 6, 30, 14)) end
    bank.view = raw.bankGroupByCategory and "categories" or "grid"
    bank.locked = d.bankWindowLocked == true
    bank.iconSize = out.iconSize
    bank.spacing = out.spacing
    bank.scale = out.scale
    local bpos = MoverPos(ctx, raw.bankPosition, d.bagScale)
    if bpos then
        ctx:SetMover(prof, "Bank", bpos)
        ctx:Mapped(MOD, "bankPosition", "movers.Bank")
    end
    ctx:Mapped(MOD, "bankColumns / bankGroupByCategory / bankWindowLocked", "bank.columns / bank.view / bank.locked")
    if raw.bankListView or raw.bankCompactView then ctx:Unmapped(MOD, "bank list / compact view", "icons are used") end
end

-- account-wide: assignments to built-in categories, junk marks
local function GlobalFromEUI(eui, g, ctx)
    if Skipped(eui) then return end
    local root = eui and eui.root
    local assign = type(root) == "table" and type(root.bagItemAssignments) == "table" and root.bagItemAssignments
    if not assign then return end
    local bags = H.Section(g, MOD)
    bags.assign = type(bags.assign) == "table" and bags.assign or {}
    bags.junk = type(bags.junk) == "table" and bags.junk or {}
    bags.notJunk = type(bags.notJunk) == "table" and bags.notJunk or {}
    local nAssign, nJunk = 0, 0
    for id, catName in pairs(assign) do
        local itemID = tonumber(id)
        local k = CatKey(catName)
        if itemID and k == "junk" then
            bags.junk[itemID] = true
            nJunk = nJunk + 1
        elseif itemID and k and k ~= "new" then
            bags.assign[itemID] = k
            nAssign = nAssign + 1
        end
    end
    if nAssign > 0 then ctx:Mapped(MOD, "bagItemAssignments", ("global.bags.assign (%d items)"):format(nAssign)) end
    if nJunk > 0 then ctx:Mapped(MOD, "junk assignments", ("global.bags.junk (%d items)"):format(nJunk)) end
end

GUI:RegisterMigrator(MOD, {
    label = "Bags",
    order = 65,
    available = function() return GUI.defaults.profile.bags ~= nil end,
    replacesAddons = { SRC },
    fromEUI = FromEUI,
    globalFromEUI = GlobalFromEUI,
    aliases = { "bag", "inventory", "bank" },
})
