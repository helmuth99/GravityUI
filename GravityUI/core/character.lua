---------------------------------------------------------------------------
-- GravityUI - Character Panel Module
-- Custom character panel styling with equipment overlays and stats panel
-- Ported from GravityUI (1:1 feature parity)
---------------------------------------------------------------------------
local ADDON_NAME, ns = ...
ns.Character = ns.Character or {}
local Character = ns.Character

-- Forever: the character sheet there is a different Blizzard frame (classic slot
-- layout incl. Ranged/Ammo, ScrollBox-based CharacterStatsPane, other sidebar tabs).
-- This module is built for the Retail sheet only and overlaps/breaks it, so it
-- stands down completely on Forever and leaves the sheet to Blizzard / other skins.
if ns.IS_FOREVER then return end

local issecretvalue = issecretvalue or function() return false end

-- Forward refs (declared early so HideBlizzardDecorations assigns the upvalues, not globals)
local _updateBottomTabs = nil       -- set by HideBlizzardDecorations
local _resetSidebarToStats = nil    -- resets sidebar to Tab1 visually
local resetSidebarTabsImpl = nil    -- set by the sidebar skinning block in HideBlizzardDecorations
-- Forward refs for functions/state defined further below (kept out of _G)
local UpdateStatValues
local ScheduleStatUpdate, ScheduleGearUpdate
local pendingStatUpdate, pendingGearUpdate = false, false
local keepHiddenHooked = setmetatable({}, { __mode = "k" })  -- Blizzard decorations kept hidden via Show hooks

---------------------------------------------------------------------------
-- Module Constants
---------------------------------------------------------------------------

-- Equipment slot mapping: slotName -> slotID
local EQUIPMENT_SLOTS = {
    { name = "Head", id = INVSLOT_HEAD, side = "left" },
    { name = "Neck", id = INVSLOT_NECK, side = "left" },
    { name = "Shoulder", id = INVSLOT_SHOULDER, side = "left" },
    { name = "Back", id = INVSLOT_BACK, side = "left" },
    { name = "Chest", id = INVSLOT_CHEST, side = "left" },
    { name = "Shirt", id = INVSLOT_BODY, side = "left" },
    { name = "Tabard", id = INVSLOT_TABARD, side = "left" },
    { name = "Wrist", id = INVSLOT_WRIST, side = "left" },
    { name = "MainHand", id = INVSLOT_MAINHAND, side = "bottom" },
    { name = "SecondaryHand", id = INVSLOT_OFFHAND, side = "bottom" },
    { name = "Hands", id = INVSLOT_HAND, side = "right" },
    { name = "Waist", id = INVSLOT_WAIST, side = "right" },
    { name = "Legs", id = INVSLOT_LEGS, side = "right" },
    { name = "Feet", id = INVSLOT_FEET, side = "right" },
    { name = "Finger0", id = INVSLOT_FINGER1, side = "right" },
    { name = "Finger1", id = INVSLOT_FINGER2, side = "right" },
    { name = "Trinket0", id = INVSLOT_TRINKET1, side = "right" },
    { name = "Trinket1", id = INVSLOT_TRINKET2, side = "right" },
}

-- Color palette (GravityUI brand colors)
local C = {
    bg = { 0.117, 0.121, 0.133, 1 },        -- Deep Cool Grey
    bgLight = { 0.122, 0.161, 0.216, 1 },      -- Dark Slate
    accent = { 0, 0.749, 1, 1 },    -- Soft Blue
    text = { 0.9, 0.92, 0.95, 1 },         -- Off-White
    textMuted = { 0.6, 0.65, 0.7, 1 },         -- Grey
    border = { 0.2, 0.23, 0.28, 1 },            -- Cool Grey

    -- Stat bar colors
    health = { 0.937, 0.267, 0.267, 1 },       -- Soft Red
    mana = { 0.231, 0.510, 0.965, 1 },         -- Soft Blue
    crit = { 0.976, 0.451, 0.086, 1 },         -- Orange
    haste = { 0.918, 0.702, 0.031, 1 },        -- Yellow
    mastery = { 0.545, 0.361, 0.965, 1 },      -- Purple
    versatility = { 0.024, 0.714, 0.831, 1 },  -- Cyan

    -- Status colors
    enchanted = { 0.204, 0.827, 0.6, 1 },      -- Green/Mint (enchanted)
    missing = { 0.6, 0.6, 0.6, 0.7 },          -- Muted grey (missing enchant)
}

-- Gem type colors (standard WoW gem socket colors)
local GEM_COLORS = {
    Red = { 1, 0.2, 0.2, 1 },
    Blue = { 0.2, 0.4, 1, 1 },
    Yellow = { 1, 0.8, 0.2, 1 },
    Meta = { 0.8, 0.8, 0.8, 1 },
    Prismatic = { 1, 1, 1, 1 },
    Hydraulic = { 0.2, 0.8, 0.8, 1 },
    Cogwheel = { 0.7, 0.7, 0.7, 1 },
    Domination = { 0.6, 0.2, 0.8, 1 },
    Tinker = { 0.4, 0.8, 0.4, 1 },
    Primordial = { 0.4, 0.6, 0.8, 1 },
}

-- Class name abbreviations for long names that overflow title area
local CLASS_ABBREVIATIONS = {
    ["Demon Hunter"] = "DH",
    ["Death Knight"] = "DK",
}

local function AbbreviateClassName(className)
    return CLASS_ABBREVIATIONS[className] or className
end

---------------------------------------------------------------------------
-- Module State
---------------------------------------------------------------------------
local characterPaneInitialized = false
local slotOverlays = {}  -- Stores overlay frames for each slot
local statsPanel = nil
local pendingUpdate = false
local updatingStatsPanel = false  -- Guard to prevent multiple simultaneous updates																				   

-- Forward declarations (for functions called before definition)
local CreateStatsPanel
local ScheduleUpdate

---------------------------------------------------------------------------
-- Get settings from database
---------------------------------------------------------------------------
-- Shared defaults table (reused when DB isn't ready to prevent reference issues)
local defaultSettings = {
    enabled = true,
    showItemName = true,
    showItemLevel = true,
    showEnchants = true,
    showGems = true,
    showDurability = false,
    inspectEnabled = true,
    showModelBackground = true,
    secondaryStatFormat = "both",
    showTooltips = false,			 
    -- Inspect-specific overlay settings (separate from character)
    showInspectItemName = true,
    showInspectItemLevel = true,
    showInspectEnchants = true,
    showInspectGems = true,
}

local function GetSettings()
    local db = ns.GetDB and ns.GetDB()
    if db and db.uiimprovements and db.uiimprovements.character then
        return db.uiimprovements.character
    end
    -- Return shared defaults if DB not ready (same table every time)
    return defaultSettings
end

---------------------------------------------------------------------------
-- Forward declarations for font tracking (used by CreateSlotOverlay)
---------------------------------------------------------------------------
local trackedEnchantFonts = {}
local trackedILvlFonts = {}
local trackedItemNameFonts = {}  -- For item name text (line 1)

---------------------------------------------------------------------------
-- Get global font from gui settings
---------------------------------------------------------------------------
local function GetGlobalFont()
    local guiCore = ns.GetDB()
    if guiCore and guiCore.db and guiCore.db.profile then
        local fontName = guiCore.db.profile.general and guiCore.db.profile.general.font
        if fontName then
            local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
            if LSM then
                local fontPath = LSM:Fetch("font", fontName)
                if fontPath then
                    return fontPath
                end
            end
        end
    end
    return STANDARD_TEXT_FONT
end

---------------------------------------------------------------------------
-- Utility: Get item quality color
---------------------------------------------------------------------------
local function GetItemQualityColorRGB(quality)
    if quality and quality >= 0 then
        local getColor = (C_Item and C_Item.GetItemQualityColor) or GetItemQualityColor
        if getColor then
            local r, g, b = getColor(quality)
            if r then return r, g, b end
        end
        local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        if c then return c.r, c.g, c.b end
    end
    return 1, 1, 1  -- White fallback
end

---------------------------------------------------------------------------
-- Utility: Format large numbers (17257920 -> "17.2M")
---------------------------------------------------------------------------
local function FormatNumber(num)
    if not num then return "0" end
    if issecretvalue(num) then return "-" end
    num = tonumber(num)
    if not num or num == 0 then return "0" end

    if num >= 1000000 then
        return string.format("%.1fM", num / 1000000)
    elseif num >= 1000 then
        return string.format("%.1fK", num / 1000)
    else
        return tostring(math.floor(num))
    end
end

---------------------------------------------------------------------------
-- Utility: Format stat percentage
---------------------------------------------------------------------------
local function FormatPercent(value, decimals)
    decimals = decimals or 2
    return string.format("%." .. decimals .. "f%%", value or 0)
end

---------------------------------------------------------------------------
-- Get item level for a slot (tooltip-first approach for accuracy)
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- Get item level for a slot (tooltip-first approach for accuracy)
---------------------------------------------------------------------------
-- Pre-calculate pattern
local ILVL_PATTERN
if ITEM_LEVEL then
    ILVL_PATTERN = ITEM_LEVEL:gsub("%%d", "(%%d+)")
else
    ILVL_PATTERN = "Item Level (%d+)"
end

local function GetSlotItemLevel(unit, slotId)
    local itemLink = GetInventoryItemLink(unit, slotId)
    if not itemLink then return nil end

    local itemLevel = nil

    -- Ensure item data is cached
    local itemID = tonumber(itemLink:match("item:(%d+)"))
    if itemID and C_Item and C_Item.RequestLoadItemDataByID then
        if not C_Item.IsItemDataCachedByID(itemID) then
            C_Item.RequestLoadItemDataByID(itemID)
        end
    end

    -- Try C_Item.GetItemInfo first (position 4 is ilvl)
    if C_Item and C_Item.GetItemInfo then
        local _, _, _, ilvl = C_Item.GetItemInfo(itemLink)
        if ilvl then
            itemLevel = ilvl
        end
    end

    -- Parse tooltip for actual displayed ilvl (this is the authoritative source)
    if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
        local tooltipData = C_TooltipInfo.GetInventoryItem(unit, slotId)
        if tooltipData and tooltipData.lines then
            -- Use localized ITEM_LEVEL global or fallback pattern
            for _, line in ipairs(tooltipData.lines) do
                local text = line.leftText or ""
                local tooltipIlvl = text:match(ILVL_PATTERN)
                if tooltipIlvl then
                    local parsed = tonumber(tooltipIlvl)
                    if parsed then
                        itemLevel = parsed  -- Tooltip is authoritative, always use it
                    end
                    break
                end
            end
        end
    end

    return itemLevel
end

---------------------------------------------------------------------------
-- Get item quality for a slot
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- Get item quality for a slot
---------------------------------------------------------------------------
local function GetSlotItemQuality(unit, slotId)
    local ok, quality = pcall(GetInventoryItemQuality, unit, slotId)
    if ok then
        return quality
    end
    return nil
end

---------------------------------------------------------------------------
-- Get enchant text for a slot (returns actual enchant name)
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- Get enchant text for a slot (returns actual enchant name)
---------------------------------------------------------------------------
-- Pre-calculate Enchant Pattern
local ENCHANT_PATTERN
if ENCHANTED_TOOLTIP_LINE then
    ENCHANT_PATTERN = ENCHANTED_TOOLTIP_LINE:gsub("%%s", "(.+)")
else
    ENCHANT_PATTERN = "Enchanted:%s*(.+)" -- Fallback
end

local function GetEnchantText(unit, slotId)
    local itemLink = GetInventoryItemLink(unit, slotId)
    if not itemLink then return nil, nil end  -- No item

    -- Not all slots can be enchanted - only check enchantable slots
    local enchantableSlots = {
        [INVSLOT_HEAD] = true,
        [INVSLOT_SHOULDER] = true,
        [INVSLOT_CHEST] = true,
        [INVSLOT_LEGS] = true,
        [INVSLOT_FEET] = true,
        [INVSLOT_FINGER1] = true,
        [INVSLOT_FINGER2] = true,
        [INVSLOT_MAINHAND] = true,
        [INVSLOT_OFFHAND] = true,
    }

    if not enchantableSlots[slotId] then
        return nil, false  -- Not enchantable
    end

    -- Ignore Shields and Held In Off-hand (Frills)
    if slotId == INVSLOT_OFFHAND then
        local itemID = GetInventoryItemID(unit, slotId)
        if itemID then
            local _, _, _, itemEquipLoc = C_Item.GetItemInfoInstant(itemID)
            -- INVTYPE_SHIELD and INVTYPE_HOLDABLE cannot be enchanted
            if itemEquipLoc == "INVTYPE_SHIELD" or itemEquipLoc == "INVTYPE_HOLDABLE" then
                return nil, false -- Not enchantable
            end
        end
    end

    -- Use tooltip info API if available (Modern WoW)
    if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
        local tooltipData = C_TooltipInfo.GetInventoryItem(unit, slotId)
        if tooltipData and tooltipData.lines then
            for _, line in ipairs(tooltipData.lines) do
                local text = line.leftText or ""
                -- Try to match "Enchanted: X" pattern using WoW's localized constant
                local enchant = text:match(ENCHANT_PATTERN)

                -- Fallback pattern matching
                if not enchant and not ENCHANTED_TOOLTIP_LINE then
                    enchant = text:match("Enchanted:%s*(.+)")
                end
                if enchant then
                    -- Strip "Enchant X - " prefix to get clean name
                    enchant = enchant:gsub("Enchant%s+%w+%s*%-%s*", "")
                    -- Strip any remaining formatting codes
                    enchant = enchant:gsub("|c%x%x%x%x%x%x%x%x", "")
                    enchant = enchant:gsub("|r", "")
                    enchant = enchant:gsub("|A.-|a", "")
                    enchant = enchant:gsub("|T.-|t", "")
                    -- Trim whitespace
                    enchant = enchant:match("^%s*(.-)%s*$")
                    if enchant and enchant ~= "" then
                        return enchant, true  -- Return enchant text, slot is enchantable
                    end
                end
            end

            -- ── Temporary weapon enchants: Oils / Whetstones ──────────────────────
            -- GetWeaponEnchantInfo() reports temporary enchants (oils, whetstones).
            -- They don't produce an "Enchanted:" line; instead they appear in the
            -- weapon tooltip as a standalone line with a remaining duration in
            -- parentheses, e.g. "Thalassian Phoenix Oil (1 hr 58 min)".
            if slotId == INVSLOT_MAINHAND or slotId == INVSLOT_OFFHAND then
                local hasMain, _, _, mainID, hasOff, _, _, offID = GetWeaponEnchantInfo()
                local hasTempEnchant = (slotId == INVSLOT_MAINHAND and hasMain) or
                                       (slotId == INVSLOT_OFFHAND  and hasOff)

                if hasTempEnchant then
                    -- Scan tooltip lines for a duration-bearing line: "Name (X min)" / "Name (Xh Xm)"
                    for _, line in ipairs(tooltipData.lines) do
                        local text = line.leftText or ""
                        -- Match any line that ends with a parenthesised time expression
                        local name = text:match("^(.-)%s*%(%d[%d%s%a]*%)%s*$")
                        if name and name ~= "" then
                            -- Strip colour codes
                            name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                            name = name:match("^%s*(.-)%s*$")
                            if name and name ~= "" then
                                return name, true
                            end
                        end
                    end
                end
            end
        end
        return nil, true  -- Missing enchant, slot is enchantable
    end

    -- Fallback: assume no enchant detection available
    return nil, true
end

---------------------------------------------------------------------------
-- Get upgrade track info for a slot (e.g., "Myth 6/6", "Hero 4/6")
-- Uses localized global string ITEM_UPGRADE_FRAME_CURRENT_UPGRADE_FORMAT_STRING
---------------------------------------------------------------------------
local function GetUpgradeTrack(unit, slotId)
    if not C_TooltipInfo or not C_TooltipInfo.GetInventoryItem then
        return nil, nil, nil
    end

    local tooltipData = C_TooltipInfo.GetInventoryItem(unit, slotId)
    if not tooltipData or not tooltipData.lines then
        return nil, nil, nil
    end

    for _, line in ipairs(tooltipData.lines) do
        local text = line.leftText or ""

        -- Use the localized global format string for upgrade level
        -- ITEM_UPGRADE_FRAME_CURRENT_UPGRADE_FORMAT_STRING = "Upgrade Level: %s %d/%d"
        if ITEM_UPGRADE_FRAME_CURRENT_UPGRADE_FORMAT_STRING then
            local pattern = ITEM_UPGRADE_FRAME_CURRENT_UPGRADE_FORMAT_STRING:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
            local track, current, max = text:match(pattern)
            if track and current and max then
                return track, current, max
            end
        end

        -- Fallback: try English "Upgrade Level: Track X/Y" pattern
        local track, current, max = text:match("Upgrade Level:%s*(.+)%s+(%d+)%s*/%s*(%d+)")
        if track and current and max then
            return track, current, max
        end

        -- Fallback: colon-prefixed pattern for other locales
        track, current, max = text:match(": (.+)%s+(%d+)%s*/%s*(%d+)")
        if track and current and max then
            return track, current, max
        end
    end

    return nil, nil, nil
end

---------------------------------------------------------------------------
-- Get gem info for a slot (returns gems and total socket count)
---------------------------------------------------------------------------
local function GetGemInfo(unit, slotId)
    local itemLink = GetInventoryItemLink(unit, slotId)
    if not itemLink then return {}, 0 end

    local gems = {}
    local totalSockets = 0

    -- First, detect total socket count by parsing tooltip
    if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
        local tooltipData = C_TooltipInfo.GetInventoryItem(unit, slotId)
        if tooltipData and tooltipData.lines then
            for _, line in ipairs(tooltipData.lines) do
                -- Socket lines have type 3 in tooltip data
                if line.type == 3 then
                    totalSockets = totalSockets + 1
                end
            end
        end
    end

    -- Get filled gems (up to 4 slots)
    -- Uses C_Item.GetItemGemID (synchronous, ID-based) instead of GetItemGem
    -- (which relies on async C_Item.GetItemInfo for icons, returning nil on uncached items)
    local filledCount = 0
    for i = 1, 4 do
        local gemID = C_Item.GetItemGemID(itemLink, i)
        if gemID then
            filledCount = filledCount + 1
            local texture = C_Item.GetItemIconByID(gemID)
            local _, gemLink = C_Item.GetItemInfo(gemID)
            table.insert(gems, {
                link = gemLink or ("item:" .. gemID),
                icon = texture,
                filled = true,
            })
        end
    end

    -- If tooltip detection failed, use filled count as minimum
    if totalSockets < filledCount then
        totalSockets = filledCount
    end

    -- Add empty socket entries
    local emptySockets = totalSockets - filledCount
    for i = 1, emptySockets do
        table.insert(gems, {
            link = nil,
            icon = nil,
            type = "Empty",
            filled = false,
        })
    end

    return gems, totalSockets
end

---------------------------------------------------------------------------
-- Get durability for a slot
---------------------------------------------------------------------------
local function GetSlotDurability(slotId)
    local current, max = GetInventoryItemDurability(slotId)
    if current and max and max > 0 then
        return current, max, (current / max) * 100
    end
    return nil, nil, nil
end

---------------------------------------------------------------------------
-- Create overlay frame for an equipment slot
-- @param slotFrame: The slot frame to overlay
-- @param slotInfo: Slot configuration (id, name, side, etc.)
-- @param unit: Optional unit type ("player" or "target") for settings lookup
---------------------------------------------------------------------------
local function CreateSlotOverlay(slotFrame, slotInfo, unit)
    if not slotFrame then return nil end

    -- Get scale setting
    local settings = GetSettings()
    local scale = 1.0

    -- Base sizes (will be multiplied by scale)
    local ITEM_LEVEL_FONT = math.floor(12 * scale)
    local ENCHANT_FONT = math.floor(9 * scale)
    local ENCHANT_WIDTH_LEFT = math.floor(110 * scale)
    local ENCHANT_WIDTH_RIGHT = math.floor(75 * scale)
    local GEM_SIZE = math.floor(12 * scale)
    local GEM_SPACING = math.floor(2 * scale)

    local overlay = CreateFrame("Frame", nil, slotFrame)
    overlay:SetAllPoints(slotFrame)
    overlay:SetFrameLevel(slotFrame:GetFrameLevel() + 10)
    overlay:SetClipsChildren(false)
    overlay.unit = unit or "player"  -- Store unit for font refresh

    -- === 3-LINE TEXT LAYOUT ===
    -- Line 1: Item Name
    -- Line 2: ilvl + upgrade track (e.g., "289 (Myth 6/6)")
    -- Line 3: Enchant (single line)
    -- Text on INNER side, Gems on OUTER side
    -- Weapons: Name BELOW icon, Enchant ABOVE icon

    -- Unified font and size for all 3 lines (controlled by single slider)
    -- Use inspect-specific setting for target unit
    local slotFont = GetGlobalFont()
    local slotTextSize
    if unit == "target" then
        slotTextSize = settings.inspectSlotTextSize or 12
    else
        slotTextSize = settings.slotTextSize or ENCHANT_FONT
    end
    local TEXT_WIDTH = math.floor(140 * scale)
    local FONT_FLAGS = "OUTLINE"  -- Thin black outline for readability

    -- Line 1: Item Name
    overlay.itemName = overlay:CreateFontString(nil, "OVERLAY")
    overlay.itemName:SetFont(slotFont, slotTextSize, FONT_FLAGS)
    overlay.itemName:SetTextColor(1, 1, 1, 1)  -- Will be colored by quality
    overlay.itemName:SetWordWrap(false)
    overlay.itemName:SetWidth(TEXT_WIDTH)
    -- Only track character panel fonts (not inspect) for font refresh
    if unit ~= "target" then
        table.insert(trackedItemNameFonts, overlay.itemName)
    end

    -- Line 2: Item Level + Upgrade Track
    overlay.itemLevel = overlay:CreateFontString(nil, "OVERLAY")
    overlay.itemLevel:SetFont(slotFont, slotTextSize, FONT_FLAGS)
    overlay.itemLevel:SetTextColor(1, 1, 1, 1)
    overlay.itemLevel:SetWordWrap(false)
    if unit ~= "target" then
        table.insert(trackedILvlFonts, overlay.itemLevel)
    end

    -- Line 3: Enchant text (single line, truncated)
    -- Compute enchant color respecting class color toggle
    -- Use inspect-specific settings when unit is target
    local enchantColor
    local useClassColor = unit == "target" and settings.inspectEnchantClassColor or settings.enchantClassColor
    local customEnchantColor = unit == "target" and settings.inspectEnchantTextColor or settings.enchantTextColor
    if useClassColor then
        local _, class = UnitClass(unit or "player")
        local classColor = RAID_CLASS_COLORS[class]
        if classColor then
            enchantColor = {classColor.r, classColor.g, classColor.b}
        else
            enchantColor = customEnchantColor or C.enchanted
        end
    else
        enchantColor = customEnchantColor or C.enchanted
    end
    overlay.enchant = overlay:CreateFontString(nil, "OVERLAY")
    overlay.enchant:SetFont(slotFont, slotTextSize, FONT_FLAGS)
    overlay.enchant:SetTextColor(enchantColor[1], enchantColor[2], enchantColor[3], 1)
    overlay.enchant:SetWordWrap(false)
    overlay.enchant:SetWidth(TEXT_WIDTH)
    if unit ~= "target" then
        table.insert(trackedEnchantFonts, overlay.enchant)
    end

    -- Position text on INNER side of column (3-line vertical stack)
    if slotInfo.side == "left" then
        -- Text on RIGHT (inner side)
        overlay.itemName:SetPoint("TOPLEFT", overlay, "TOPRIGHT", 4, 2)
        overlay.itemName:SetJustifyH("LEFT")
        overlay.itemLevel:SetPoint("TOPLEFT", overlay.itemName, "BOTTOMLEFT", 0, -1)
        overlay.itemLevel:SetJustifyH("LEFT")
        overlay.enchant:SetPoint("TOPLEFT", overlay.itemLevel, "BOTTOMLEFT", 0, -1)
        overlay.enchant:SetJustifyH("LEFT")
    elseif slotInfo.side == "right" then
        -- Text on LEFT (inner side)
        overlay.itemName:SetPoint("TOPRIGHT", overlay, "TOPLEFT", -4, 2)
        overlay.itemName:SetJustifyH("RIGHT")
        overlay.itemLevel:SetPoint("TOPRIGHT", overlay.itemName, "BOTTOMRIGHT", 0, -1)
        overlay.itemLevel:SetJustifyH("RIGHT")
        overlay.enchant:SetPoint("TOPRIGHT", overlay.itemLevel, "BOTTOMRIGHT", 0, -1)
        overlay.enchant:SetJustifyH("RIGHT")
    elseif slotInfo.id == INVSLOT_MAINHAND then
        -- MainHand weapon: Text on LEFT side (3-line stack)
        overlay.itemName:SetPoint("TOPRIGHT", overlay, "TOPLEFT", -4, 2)
        overlay.itemName:SetJustifyH("RIGHT")
        overlay.itemLevel:SetPoint("TOPRIGHT", overlay.itemName, "BOTTOMRIGHT", 0, -1)
        overlay.itemLevel:SetJustifyH("RIGHT")
        overlay.enchant:SetPoint("TOPRIGHT", overlay.itemLevel, "BOTTOMRIGHT", 0, -1)
        overlay.enchant:SetJustifyH("RIGHT")
    else
        -- SecondaryHand weapon: Text on RIGHT side (3-line stack)
        overlay.itemName:SetPoint("TOPLEFT", overlay, "TOPRIGHT", 4, 2)
        overlay.itemName:SetJustifyH("LEFT")
        overlay.itemLevel:SetPoint("TOPLEFT", overlay.itemName, "BOTTOMLEFT", 0, -1)
        overlay.itemLevel:SetJustifyH("LEFT")
        overlay.enchant:SetPoint("TOPLEFT", overlay.itemLevel, "BOTTOMLEFT", 0, -1)
        overlay.enchant:SetJustifyH("LEFT")
    end

    -- Gem icons on OUTER side of column (reversed from before)
    overlay.gems = {}
    for i = 1, 4 do
        local gemBtn = CreateFrame("Button", nil, overlay)
        gemBtn:SetSize(GEM_SIZE, GEM_SIZE)
        gemBtn:EnableMouse(true)
        gemBtn:RegisterForClicks("LeftButtonUp")

        local gemTex = gemBtn:CreateTexture(nil, "BACKGROUND")
        gemTex:SetAllPoints()
        gemTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        gemBtn.icon = gemTex

        -- Interaction scripts
        gemBtn:SetScript("OnClick", function(self)
            if overlay.slotInfo and overlay.slotInfo.id then
                SocketInventoryItem(overlay.slotInfo.id)
            end
        end)

        gemBtn:SetScript("OnEnter", function(self)
            if self.gemLink then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink(self.gemLink)
                GameTooltip:Show()
            end
        end)

        gemBtn:SetScript("OnLeave", function(self)
            GameTooltip:Hide()
        end)

        -- Position gems on OUTER side
        if slotInfo.side == "left" then
            -- Gems on LEFT (outer side) - stack vertically
            local yOffset = (i - 1) * (GEM_SIZE + GEM_SPACING)
            gemBtn:SetPoint("TOPRIGHT", overlay, "TOPLEFT", -2, -yOffset)
        elseif slotInfo.side == "right" then
            -- Gems on RIGHT (outer side) - stack vertically
            local yOffset = (i - 1) * (GEM_SIZE + GEM_SPACING)
            gemBtn:SetPoint("TOPLEFT", overlay, "TOPRIGHT", 2, -yOffset)
        elseif slotInfo.id == INVSLOT_MAINHAND then
            -- MainHand: gems on RIGHT (text is on LEFT)
            local yOffset = (i - 1) * (GEM_SIZE + GEM_SPACING)
            gemBtn:SetPoint("TOPLEFT", overlay, "TOPRIGHT", 2, -yOffset)
        else
            -- SecondaryHand: gems on LEFT (text is on RIGHT)
            local yOffset = (i - 1) * (GEM_SIZE + GEM_SPACING)
            gemBtn:SetPoint("TOPRIGHT", overlay, "TOPLEFT", -2, -yOffset)
        end
        gemBtn:Hide()

        overlay.gems[i] = gemBtn
    end

    -- Store scale for later reference
    overlay.currentScale = scale

    -- Durability bar (optional, vertical bar on side)
    overlay.durabilityBar = CreateFrame("StatusBar", nil, overlay)
    overlay.durabilityBar:SetSize(3, slotFrame:GetHeight() - 4)
    overlay.durabilityBar:SetPoint("LEFT", overlay, "LEFT", 2, 0)
    overlay.durabilityBar:SetOrientation("VERTICAL")
    overlay.durabilityBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    overlay.durabilityBar:SetMinMaxValues(0, 100)
    overlay.durabilityBar:SetStatusBarColor(0.2, 0.8, 0.2, 1)
    overlay.durabilityBar:Hide()

    -- Background for durability bar
    local duraBg = overlay.durabilityBar:CreateTexture(nil, "BACKGROUND")
    duraBg:SetAllPoints()
    duraBg:SetColorTexture(0, 0, 0, 0.5)

    -- === ITEM BAR BACKDROP ===
    -- Subtle soft-fading bar for text readability (gradient via WHITE8X8 + SetGradient)
    overlay.backdropBar = overlay:CreateTexture(nil, "BACKGROUND", nil, 5)
    overlay.backdropBar:SetTexture("Interface\\Buttons\\WHITE8X8")
    overlay.backdropBar:SetHeight(40)
    overlay.backdropBar:SetWidth(160)
    overlay.backdropBar:Hide()

    if slotInfo.side == "left" then
        -- Anchor starting from the right side of the icon (approx 40px in)
        overlay.backdropBar:SetPoint("LEFT", overlay, "LEFT", 40, 0)
        overlay.backdropBar:SetTexCoord(0, 1, 0, 1)
    elseif slotInfo.side == "right" then
        -- Anchor starting from the left side of the icon (approx 40px in)
        overlay.backdropBar:SetPoint("RIGHT", overlay, "RIGHT", -40, 0)
        overlay.backdropBar:SetTexCoord(1, 0, 0, 1)
    elseif slotInfo.id == INVSLOT_MAINHAND then
        overlay.backdropBar:SetPoint("RIGHT", overlay, "RIGHT", -40, 0)
        overlay.backdropBar:SetTexCoord(1, 0, 0, 1)
    else
        overlay.backdropBar:SetPoint("LEFT", overlay, "LEFT", 40, 0)
        overlay.backdropBar:SetTexCoord(0, 1, 0, 1)
    end
    overlay.slotInfo = slotInfo
    return overlay
end

---------------------------------------------------------------------------

-- Update a single slot overlay
---------------------------------------------------------------------------
local function UpdateSlotOverlay(overlay, unit)
    if not overlay or not overlay.slotInfo then return end

    local settings = GetSettings()
    if not settings.enabled then
        overlay:Hide()
        return
    end

    -- Use inspect-specific settings when not player
    -- Use ~= false pattern so nil (missing from saved vars) defaults to true (show)
    local isInspect = unit ~= "player"
    local showItemName, showItemLevel, showEnchants, showGems
    if isInspect then
        showItemName = settings.showInspectItemName ~= false
        showItemLevel = settings.showInspectItemLevel ~= false
        showEnchants = settings.showInspectEnchants ~= false
        showGems = settings.showInspectGems ~= false
    else
        showItemName = settings.showItemName ~= false
        showItemLevel = settings.showItemLevel ~= false
        showEnchants = settings.showEnchants ~= false
        showGems = settings.showGems ~= false
    end

    local slotId = overlay.slotInfo.id
    local itemLink = GetInventoryItemLink(unit, slotId)

    if not itemLink then
        overlay:Hide()
        return
    end

    overlay:Show()

    -- Get item info for name and quality
    local itemName = C_Item.GetItemInfo(itemLink)
    local quality = GetSlotItemQuality(unit, slotId)
    local r, g, b = GetItemQualityColorRGB(quality)

    -- Update item name (Line 1)
    if overlay.itemName then
        if showItemName and itemName then
            overlay.itemName:SetText(itemName)
            overlay.itemName:SetTextColor(r, g, b, 1)
            overlay.itemName:Show()
        else
            overlay.itemName:Hide()
        end
    end

    -- Update item level + upgrade track (Line 2)
    -- ilvl is always white, track is customizable color
    -- Left column: "289 (Myth 6/6)" | Right column: "(Myth 6/6) 289"
    if showItemLevel then
        local itemLevel = GetSlotItemLevel(unit, slotId)

        if itemLevel then
            -- Get upgrade track (e.g., "Myth", "6", "6")
            local track, current, max = GetUpgradeTrack(unit, slotId)
            local ilvlText
            if track and current and max then
                -- Get track color from settings or default to orange
                -- Use inspect-specific color when unit is target
                local trackColor = unit == "target" and settings.inspectUpgradeTrackColor or settings.upgradeTrackColor
                trackColor = trackColor or {0.98, 0.60, 0.35, 1}
                local trackHex = string.format("%02x%02x%02x",
                    math.floor(trackColor[1] * 255),
                    math.floor(trackColor[2] * 255),
                    math.floor(trackColor[3] * 255))
                -- Mirror format based on column side
                -- Text on right side of slot = ilvl (Track)
                -- Text on left side of slot = (Track) ilvl
                local slotSide = overlay.slotInfo and overlay.slotInfo.side
                local slotId = overlay.slotInfo and overlay.slotInfo.id
                if slotSide == "right" or slotId == INVSLOT_MAINHAND then
                    -- Right column & MainHand (text on left): (Track) ilvl
                    ilvlText = string.format("|cff%s(%s %s/%s)|r %d", trackHex, track, current, max, itemLevel)
                else
                    -- Left column & SecondaryHand (text on right): ilvl (Track)
                    ilvlText = string.format("%d |cff%s(%s %s/%s)|r", itemLevel, trackHex, track, current, max)
                end
            else
                ilvlText = tostring(itemLevel)
            end
            overlay.itemLevel:SetText(ilvlText)
            overlay.itemLevel:SetTextColor(1, 1, 1, 1)  -- Always white base
            overlay.itemLevel:Show()
        else
            overlay.itemLevel:Hide()
        end
    else
        overlay.itemLevel:Hide()
    end

    -- Update enchant text (shows actual enchant name)
    if showEnchants then
        local enchantText, isEnchantable = GetEnchantText(unit, slotId)
        -- Compute enchant color respecting class color toggle
        -- Use inspect-specific settings when unit is target
        local enchantColor
        local useClassColor = unit == "target" and settings.inspectEnchantClassColor or settings.enchantClassColor
        local customEnchantColor = unit == "target" and settings.inspectEnchantTextColor or settings.enchantTextColor
        local noEnchantColor = unit == "target" and settings.inspectNoEnchantTextColor or settings.noEnchantTextColor
        noEnchantColor = noEnchantColor or {0.5, 0.5, 0.5}
        if useClassColor then
            local _, class = UnitClass(unit)
            local classColor = RAID_CLASS_COLORS[class]
            if classColor then
                enchantColor = {classColor.r, classColor.g, classColor.b}
            else
                enchantColor = customEnchantColor or C.enchanted
            end
        else
            enchantColor = customEnchantColor or C.enchanted
        end

        if isEnchantable then
            if enchantText then
                overlay.enchant:SetText(enchantText)
                overlay.enchant:SetTextColor(enchantColor[1], enchantColor[2], enchantColor[3], 1)
            else
                -- Enchantable slot but no enchant - show "No Enchant" in customizable color
                overlay.enchant:SetText("No Enchant")
                overlay.enchant:SetTextColor(noEnchantColor[1], noEnchantColor[2], noEnchantColor[3], 1)
            end
            overlay.enchant:Show()
        else
            overlay.enchant:Hide()
        end
    else
        overlay.enchant:Hide()
    end

    -- Update gem icons (actual textures, including empty sockets)
    if showGems then
        local gems, totalSockets = GetGemInfo(unit, slotId)
        for i, gemBtn in ipairs(overlay.gems) do
            if gems[i] then
                local gemTex = gemBtn.icon
                -- Store link for tooltip
                gemBtn.gemLink = gems[i].link
                
                -- Only enable mouse for filled gems? 
                -- Ideally empty sockets should also be clickable to socket the item
                gemBtn:EnableMouse(true) 

                if gems[i].filled then
                    -- Filled socket: show gem icon
                    local gemIcon = gems[i].icon
                    -- Must be valid icon (non-nil, non-zero, and numeric)
                    if gemIcon and gemIcon ~= 0 and type(gemIcon) == "number" then
                        gemTex:SetTexture(gemIcon)
                        gemTex:SetDesaturated(false)
                        gemTex:SetVertexColor(1, 1, 1, 1)
                        gemBtn:Show()
                    else
                        -- Fallback to colored square if icon not available
                        local gemType = gems[i].type or "Prismatic"
                        local color = GEM_COLORS[gemType] or GEM_COLORS.Prismatic
                        gemTex:SetColorTexture(color[1], color[2], color[3], color[4])
                        gemTex:SetDesaturated(false)
                        gemBtn:Show()
                    end
                else
                    -- Empty socket: show grey socket icon
                    gemTex:SetTexture("Interface\\ItemSocketingFrame\\UI-EmptySocket-Prismatic")
                    gemTex:SetDesaturated(true)
                    gemTex:SetVertexColor(0.6, 0.6, 0.6, 0.9)
                    gemBtn:Show()
                end
            else
                gemBtn:Hide()
            end
        end
    else
        for _, gemBtn in ipairs(overlay.gems) do
            gemBtn:Hide()
        end
    end

    -- Update durability bar
    if settings.showDurability and unit == "player" then
        local current, max, pct = GetSlotDurability(slotId)
        if pct then
            overlay.durabilityBar:SetValue(pct)
            -- Color: green > yellow > red based on durability
            if pct > 50 then
                overlay.durabilityBar:SetStatusBarColor(0.2, 0.8, 0.2, 1)
            elseif pct > 25 then
                overlay.durabilityBar:SetStatusBarColor(0.8, 0.8, 0.2, 1)
            else
                overlay.durabilityBar:SetStatusBarColor(0.8, 0.2, 0.2, 1)
            end
            overlay.durabilityBar:Show()
        else
            overlay.durabilityBar:Hide()
        end
    else
        overlay.durabilityBar:Hide()
    end

    -- Update Item Bar Backdrop
    if overlay.backdropBar then
        if settings.showBackdrops ~= false and itemLink then
            local r, g, b = 0, 0, 0
            local alpha = 0.4
            
            if settings.backdropFixedColor and settings.backdropColor then
                local c = settings.backdropColor
                r, g, b, alpha = c[1], c[2], c[3], c[4] or 0.4
            else
                local _, _, quality = C_Item.GetItemInfo(itemLink)
                -- If quality >= uncommon (2), use a more distinct quality tint
                if quality and quality >= 2 then
                    local qr, qg, qb = C_Item.GetItemQualityColor(quality)
                    r, g, b = qr * 0.4, qg * 0.4, qb * 0.4
                    alpha = 0.7
                end
            end

            -- Apply gradient: fade from solid color to transparent
            -- Left-column slots: text is on the RIGHT, so fade LEFT→RIGHT (opaque left edge, transparent right)
            -- Right-column/Mainhand: text is on the LEFT, so fade RIGHT→LEFT
            local side = overlay.slotInfo and overlay.slotInfo.side
            local slotId = overlay.slotInfo and overlay.slotInfo.id
            local solidColor = CreateColor(r, g, b, alpha)
            local clearColor  = CreateColor(r, g, b, 0)
            if side == "left" or slotId == INVSLOT_OFFHAND then
                -- Text on right: gradient goes LEFT (opaque) → RIGHT (transparent)
                overlay.backdropBar:SetGradient("HORIZONTAL", solidColor, clearColor)
            else
                -- Text on left (right column + mainhand): gradient goes RIGHT (opaque) → LEFT (transparent)
                overlay.backdropBar:SetGradient("HORIZONTAL", clearColor, solidColor)
            end

            overlay.backdropBar:Show()
        else
            overlay.backdropBar:Hide()
        end
    end
end

---------------------------------------------------------------------------
-- LAYOUT REARRANGEMENT FUNCTIONS
-- These rearrange Blizzard's CharacterFrame into a portrait-style layout
---------------------------------------------------------------------------

-- Track if layout has been applied
local layoutApplied = false
local repositionPending = false  -- Debounce for slot repositioning hook
local customBg = nil
local equipMgrPopup = nil  -- Floating Equipment Manager container
local titlesPopup = nil      -- Floating Titles container
local allEquipmentSlots = {}  -- Stores all equipment slot frames for border updates
local UpdateEquipmentSlotBorder = nil  -- Function to update slot borders (set in HideBlizzardDecorations)

---------------------------------------------------------------------------
-- Helper: Check if skinning module is handling the background
---------------------------------------------------------------------------
local function IsSkinningHandlingBackground()
    local skinningAPI = _G.CharacterFrameSkinning_GravityUI
    return skinningAPI and skinningAPI.IsEnabled and skinningAPI.IsEnabled()
end

---------------------------------------------------------------------------
-- Hide Blizzard CharacterFrame decorations
---------------------------------------------------------------------------
local _blizzardDecorationsApplied = false  -- Guard: run full styling only once
local function HideBlizzardDecorations()
    local settings = GetSettings()
    if _blizzardDecorationsApplied then
        -- Already ran — only redo things that Blizzard may restore on re-show
        if CharacterFrame and CharacterFrame.TopTileStreaks then CharacterFrame.TopTileStreaks:Hide() end
        if CharacterFrameTitleText then CharacterFrameTitleText:Hide() end
        if CharacterFrame and CharacterFrame.TitleText then CharacterFrame.TitleText:Hide() end
        return
    end
    _blizzardDecorationsApplied = true

    -- Main frame decorations (only hide elements specific to Character tab)
    -- NOTE: Don't hide CharacterFrame.NineSlice, CharacterFrame.Bg, or CharacterFramePortrait globally
    -- Portrait visibility is handled in tab switching hooks
    if CharacterFrame.TopTileStreaks then CharacterFrame.TopTileStreaks:Hide() end

    -- Hide Blizzard's center character name text (we show ilvl in center instead)
    if CharacterFrameTitleText then CharacterFrameTitleText:Hide() end
    if CharacterFrame.TitleText then CharacterFrame.TitleText:Hide() end

    -- Hide sidebar tab decorations (ornate corner textures in top-right)
    if PaperDollSidebarTabs then
        if PaperDollSidebarTabs.DecorLeft then PaperDollSidebarTabs.DecorLeft:Hide() end
        if PaperDollSidebarTabs.DecorRight then PaperDollSidebarTabs.DecorRight:Hide() end
        -- Move sidebar tabs right to align with extended panel
        PaperDollSidebarTabs:ClearAllPoints()
        PaperDollSidebarTabs:SetPoint("TOPRIGHT", CharacterFrame, "TOPRIGHT", 50, -30)

        -- Style sidebar tabs: transparent, theme-color hover + underline
        local TAB_LABELS = { "Stats", "Titles", "Sets" }
        local font = GetGlobalFont and GetGlobalFont() or "Fonts\\FRIZQT__.TTF"

        -- Get primary theme color (user-configured, falls back to C.accent)
        local function GetThemeColor() return ns.GetAccentColor() end

        -- Track active tab (GetChecked() unavailable on these frames)
        local activeSidebarTab = 1

        local function UpdateSidebarTabVisuals()
            local tr, tg, tb = GetThemeColor()
            for i = 1, 3 do
                local tab = _G["PaperDollSidebarTab" .. i]
                if tab and tab._guiSkinned then
                    local isActive = (activeSidebarTab == i)
                    -- Text always full white
                    if tab._guiLabel then
                        tab._guiLabel:SetTextColor(1, 1, 1, 1)
                    end
                    -- Only underline shown on active tab
                    if tab._guiUnderline then
                        tab._guiUnderline:SetColorTexture(tr, tg, tb, 1)
                        tab._guiUnderline:SetShown(isActive)
                    end
                end
            end
        end

        for i = 1, 3 do
            local tab = _G["PaperDollSidebarTab" .. i]
            if tab and not tab._guiSkinned then
                tab._guiSkinned = true

                -- Blank Blizzard textures
                for j = 1, select("#", tab:GetRegions()) do
                    local region = select(j, tab:GetRegions())
                    if region and region:IsObjectType("Texture") then region:SetAlpha(0) end
                end
                if tab.GetCheckedTexture then
                    local ct = tab:GetCheckedTexture()
                    if ct then ct:SetAlpha(0) end
                end
                if tab.GetHighlightTexture then
                    local ht = tab:GetHighlightTexture()
                    if ht then ht:SetAlpha(0) end
                end

                -- Hover: semi-transparent theme tint (18% opacity keeps text fully readable)
                local tr, tg, tb = GetThemeColor()

                -- Dark background behind each tab
                local tabBg = tab:CreateTexture(nil, "BACKGROUND", nil, -1)
                tabBg:SetAllPoints(tab)
                tabBg:SetColorTexture(C.bg[1] * 1.2, C.bg[2] * 1.2, C.bg[3] * 1.2, 0.92)

                local hoverBg = tab:CreateTexture(nil, "HIGHLIGHT")
                hoverBg:SetAllPoints(tab)
                hoverBg:SetColorTexture(tr, tg, tb, 0.18)

                -- Active indicator: 2px theme-color underline
                local underline = tab:CreateTexture(nil, "OVERLAY", nil, 6)
                underline:SetHeight(2)
                underline:SetPoint("BOTTOMLEFT",  tab, "BOTTOMLEFT",  1, 1)
                underline:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -1, 1)
                underline:SetColorTexture(tr, tg, tb, 1)
                underline:Hide()
                tab._guiUnderline = underline

                -- Label — always full white
                local blizLabel = tab:GetFontString()
                if blizLabel then blizLabel:SetTextColor(0, 0, 0, 0) end
                local label = tab:CreateFontString(nil, "OVERLAY")
                label:SetFont(font, 9, "OUTLINE")
                label:SetPoint("CENTER", tab, "CENTER", 0, 0)
                label:SetJustifyH("CENTER")
                label:SetText(TAB_LABELS[i] or "")
                label:SetTextColor(1, 1, 1, 1)
                tab._guiLabel = label
                -- No border

                local idx = i
                tab:HookScript("OnClick", function()
                    activeSidebarTab = idx
                    C_Timer.After(0, UpdateSidebarTabVisuals)
                end)
            end
        end
        C_Timer.After(0.05, UpdateSidebarTabVisuals)
        resetSidebarTabsImpl = function()
            activeSidebarTab = 1
            UpdateSidebarTabVisuals()
        end
    end

    -- Move close button 30px right to align with extended panel
    if CharacterFrame.CloseButton then
        CharacterFrame.CloseButton:ClearAllPoints()
        CharacterFrame.CloseButton:SetPoint("TOPRIGHT", CharacterFrame, "TOPRIGHT", 52, -5)
    end

    -- Move bottom tabs (Character/Reputation/Currency) down 50px
    if CharacterFrameTab1 then
        CharacterFrameTab1:ClearAllPoints()
        CharacterFrameTab1:SetPoint("TOPLEFT", CharacterFrame, "BOTTOMLEFT", 11, -48)
    end

    -- Style bottom tabs (Character / Reputation / Currency) in GravityUI design
    local BOTTOM_TAB_COUNT = 3
    local function GetThemeColorBT() return ns.GetAccentColor() end

    local function UpdateBottomTabVisuals()
        local selected = PanelTemplates_GetSelectedTab(CharacterFrame) or 1
        local tr, tg, tb = GetThemeColorBT()
        for i = 1, BOTTOM_TAB_COUNT do
            local tab = _G["CharacterFrameTab" .. i]
            if tab and tab._guiSkinned then
                local isActive = (selected == i)
                -- Keep Blizzard's own text white (survives PanelTemplates resets)
                local txt = tab.Text or (tab.GetFontString and tab:GetFontString())
                if txt then txt:SetTextColor(1, 1, 1, 1) end
                -- Underline: shown only on active tab
                if tab._guiUnderline then
                    tab._guiUnderline:SetColorTexture(tr, tg, tb, 1)
                    tab._guiUnderline:SetShown(isActive)
                end
            end
        end
    end
    _updateBottomTabs = UpdateBottomTabVisuals  -- expose to module scope

    -- Expose sidebar reset for use in tab-switch hooks.
    -- NOTE: activeSidebarTab / UpdateSidebarTabVisuals are locals of the sidebar
    -- skinning block above and NOT in scope here -> go through resetSidebarTabsImpl
    -- (set inside that block). Calling them directly errored ("attempt to call a nil
    -- value") and aborted the tab-switch cleanup, leaving the ilvl/M+ header and the
    -- character layout visible on the Reputation/Currency tabs.
    _resetSidebarToStats = function()
        if resetSidebarTabsImpl then resetSidebarTabsImpl() end
    end

    for i = 1, BOTTOM_TAB_COUNT do
        local tab = _G["CharacterFrameTab" .. i]
        if tab and not tab._guiSkinned then
            tab._guiSkinned = true

            -- Suppress Blizzard tab art textures (preserve font strings)
            for j = 1, select("#", tab:GetRegions()) do
                local region = select(j, tab:GetRegions())
                if region and region:IsObjectType("Texture") then
                    region:SetAlpha(0)
                end
            end
            if tab.GetHighlightTexture then
                local ht = tab:GetHighlightTexture()
                if ht then ht:SetAlpha(0) end
            end
            -- Re-suppress on show — but skip our own custom textures
            tab:HookScript("OnShow", function(self)
                for j = 1, select("#", self:GetRegions()) do
                    local region = select(j, self:GetRegions())
                    if region and region:IsObjectType("Texture") and not region._guiCustom then
                        region:SetAlpha(0)
                    end
                end
            end)

            -- Dark background behind the tab (marked _guiCustom so OnShow skips it)
            local tr, tg, tb = GetThemeColorBT()
            local tabBg = tab:CreateTexture(nil, "BACKGROUND", nil, -1)
            tabBg:SetAllPoints(tab)
            tabBg:SetColorTexture(C.bg[1] * 1.2, C.bg[2] * 1.2, C.bg[3] * 1.2, 0.92)
            tabBg._guiCustom = true
            tab._guiTabBg = tabBg

            -- Hover: semi-transparent theme tint
            local hoverBg = tab:CreateTexture(nil, "HIGHLIGHT")
            hoverBg:SetAllPoints(tab)
            hoverBg:SetColorTexture(tr, tg, tb, 0.18)
            hoverBg._guiCustom = true

            -- Active indicator: 2px theme-color underline at bottom
            local underline = tab:CreateTexture(nil, "OVERLAY", nil, 6)
            underline:SetHeight(2)
            underline:SetPoint("BOTTOMLEFT",  tab, "BOTTOMLEFT",  2, 2)
            underline:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -2, 2)
            underline:SetColorTexture(tr, tg, tb, 1)
            underline:Hide()
            underline._guiCustom = true
            tab._guiUnderline = underline

            -- Recolor Blizzard's own text white (don't replace it — PanelTemplates owns it)
            local txt = tab.Text or (tab.GetFontString and tab:GetFontString())
            if txt then
                txt:SetTextColor(1, 1, 1, 1)
                -- Hook to maintain white after any Blizzard reset
                hooksecurefunc(txt, "SetTextColor", function(self, r, g, b, a)
                    if not (r == 1 and g == 1 and b == 1) then
                        rawset(self, "_guiColorLocked", true)
                        self:SetTextColor(1, 1, 1, 1)
                        rawset(self, "_guiColorLocked", false)
                    end
                end)
            end

            tab:HookScript("OnClick", function()
                C_Timer.After(0, UpdateBottomTabVisuals)
            end)
        end
    end
    C_Timer.After(0.05, UpdateBottomTabVisuals)

    -- Character frame inset decorations
    if CharacterFrameInset then
        if CharacterFrameInset.NineSlice then CharacterFrameInset.NineSlice:Hide() end
        if CharacterFrameInset.Bg then CharacterFrameInset.Bg:SetAlpha(0) end
    end

    -- Stats pane background
    if CharacterFrameInsetRight then
        if CharacterFrameInsetRight.Bg then CharacterFrameInsetRight.Bg:SetAlpha(0) end
        if CharacterFrameInsetRight.NineSlice then CharacterFrameInsetRight.NineSlice:Hide() end
    end

    -- Hide Blizzard's stats pane (we replace it)
    if CharacterStatsPane then
        CharacterStatsPane:Hide()
        if CharacterStatsPane.ClassBackground then
            CharacterStatsPane.ClassBackground:Hide()
        end
    end
    


    -- PaperDoll inner borders
    local innerBorders = {
        "PaperDollInnerBorderBottom", "PaperDollInnerBorderBottom2",
        "PaperDollInnerBorderBottomLeft", "PaperDollInnerBorderBottomRight",
        "PaperDollInnerBorderLeft", "PaperDollInnerBorderRight",
        "PaperDollInnerBorderTop", "PaperDollInnerBorderTopLeft",
        "PaperDollInnerBorderTopRight",
    }
    for _, borderName in ipairs(innerBorders) do
        local border = _G[borderName]
        if border then border:Hide() end
    end

    -- Slot frame decorations (the colored borders around slots)
    local slotFrames = {
        "CharacterBackSlotFrame", "CharacterChestSlotFrame", "CharacterFeetSlotFrame",
        "CharacterFinger0SlotFrame", "CharacterFinger1SlotFrame", "CharacterHandsSlotFrame",
        "CharacterHeadSlotFrame", "CharacterLegsSlotFrame", "CharacterMainHandSlotFrame",
        "CharacterNeckSlotFrame", "CharacterSecondaryHandSlotFrame", "CharacterShirtSlotFrame",
        "CharacterShoulderSlotFrame", "CharacterTabardSlotFrame", "CharacterTrinket0SlotFrame",
        "CharacterTrinket1SlotFrame", "CharacterWaistSlotFrame", "CharacterWristSlotFrame",
    }
    for _, frameName in ipairs(slotFrames) do
        local frame = _G[frameName]
        if frame then
            frame:Hide()
            -- Hook to keep hidden (Blizzard may re-show on updates)
            if not frame._guiHideHooked then
                hooksecurefunc(frame, "Show", function(self) self:Hide() end)
                frame._guiHideHooked = true
            end
        end
    end

    -- Block Blizzard's IconBorder from showing (prevent double borders)
    -- NOTE: Do NOT hook SetAtlas permanently - Blizzard uses it for enchant eligibility glow.
    local function BlockIconBorder(iconBorder)
        if not iconBorder or iconBorder._guiBlocked then return end
        iconBorder._guiBlocked = true
        iconBorder:SetAlpha(0)
        if iconBorder.SetTexture then iconBorder:SetTexture(nil) end
    end

    -- Skin equipment slot icons (same pattern as CDM/buff bar)
    local function SkinEquipmentSlot(slot)
        if not slot then return end

        -- Hide NormalTexture (decorative frame)
        local normalTex = slot:GetNormalTexture()
        if normalTex then normalTex:SetAlpha(0) end

        -- Hide BottomRightSlotTexture if exists (decorative corner on weapon slots)
        if slot.BottomRightSlotTexture then
            slot.BottomRightSlotTexture:Hide()
        end

        -- Hide ALL non-icon regions EXCEPT DisabledTexture and HighlightTexture.
        -- Blizzard uses HighlightTexture for enchant slot eligibility glow (ENCHANT_SPELL_SELECTED).
        -- Hiding it makes the native enchant highlighting invisible.
        local disabledTex = slot.GetDisabledTexture and slot:GetDisabledTexture()
        local hlTex = slot.GetHighlightTexture and slot:GetHighlightTexture()
        for i = 1, select("#", slot:GetRegions()) do
            local region = select(i, slot:GetRegions())
            if region and region.GetObjectType and region:GetObjectType() == "Texture" then
                local isIcon     = region == slot.icon or region == slot.Icon
                local isDisabled = disabledTex and (region == disabledTex)
                local isHighlight = hlTex and (region == hlTex)
                if not isIcon and not isDisabled and not isHighlight then
                    region:SetAlpha(0)
                end
            end
        end

        -- Block Blizzard's IconBorder (we use custom _guiBorderFrame instead)
        if slot.IconBorder then
            BlockIconBorder(slot.IconBorder)
        end

        -- Apply base crop to icon texture (0.08/0.92 pattern - removes grey edges)
        local iconTex = slot.icon or slot.Icon
        if iconTex and iconTex.SetTexCoord then
            iconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end

        -- Create border frame as child of slot (won't be affected by Blizzard's texture updates)
        if not slot._guiBorderFrame then
            slot._guiBorderFrame = CreateFrame("Frame", nil, slot, "BackdropTemplate")
            slot._guiBorderFrame:SetFrameLevel(slot:GetFrameLevel() + 10)
            slot._guiBorderFrame:SetAllPoints(slot)
            slot._guiBorderFrame:SetBackdrop({
                edgeFile = "Interface\\Buttons\\WHITE8X8",
                edgeSize = 1,
            })
        end
    end

    -- Update border color based on equipped item quality
    local function UpdateSlotBorder(slot)
        if not slot or not slot._guiBorderFrame then return end

        local slotID = slot:GetID()

        -- Use GetInventoryItemQuality (more reliable than C_Item.GetItemInfo which can return nil)
        local quality = GetInventoryItemQuality("player", slotID)

        if quality and quality >= 1 then
            local r, g, b = C_Item.GetItemQualityColor(quality)
            slot._guiBorderFrame:SetBackdropBorderColor(r, g, b, 1)
            slot._guiBorderFrame:Show()
        else
            slot._guiBorderFrame:Hide()
        end
    end

    -- All equipment slot names
    local equipmentSlotNames = {
        "CharacterHeadSlot", "CharacterNeckSlot", "CharacterShoulderSlot",
        "CharacterBackSlot", "CharacterChestSlot", "CharacterShirtSlot",
        "CharacterTabardSlot", "CharacterWristSlot", "CharacterHandsSlot",
        "CharacterWaistSlot", "CharacterLegsSlot", "CharacterFeetSlot",
        "CharacterFinger0Slot", "CharacterFinger1Slot",
        "CharacterTrinket0Slot", "CharacterTrinket1Slot",
        "CharacterMainHandSlot", "CharacterSecondaryHandSlot",
    }

    -- Skin all equipment slots
    local allSlots = {}
    for _, slotName in ipairs(equipmentSlotNames) do
        local slot = _G[slotName]
        if slot then
            SkinEquipmentSlot(slot)
            UpdateSlotBorder(slot)
            table.insert(allSlots, slot)
        end
    end

    -- Expose to module scope for OnShow refresh
    allEquipmentSlots = allSlots
    UpdateEquipmentSlotBorder = UpdateSlotBorder

    -- Hook equipment changes to update all borders
    local firstSlot = allSlots[1]
    if firstSlot and not firstSlot._guiEquipHooked then
        firstSlot:HookScript("OnEvent", function(self, event)
            if event == "PLAYER_EQUIPMENT_CHANGED" then
                C_Timer.After(0.1, function()
                    for _, slot in ipairs(allSlots) do
                        UpdateSlotBorder(slot)
                    end
                end)
            end
        end)
        firstSlot._guiEguipHooked = true
    end

    -- Model scene background elements
    local modelBgs = {
        "CharacterModelFrameBackgroundTopLeft", "CharacterModelFrameBackgroundBotLeft",
        "CharacterModelFrameBackgroundTopRight", "CharacterModelFrameBackgroundBotRight",
        "CharacterModelFrameBackgroundOverlay",
    }
    for _, bgName in ipairs(modelBgs) do
        local bg = _G[bgName]
        if bg then bg:Hide() end
    end

    -- Hide model control frame (rotate/zoom buttons)
    if CharacterModelScene and CharacterModelScene.ControlFrame then
        CharacterModelScene.ControlFrame:Hide()
    end

    -- 12.1.7: Blizzard now re-shows the inner borders, model backgrounds and the
    -- model control frame on every sheet open / sidebar switch
    -- (PaperDollFrame_OnShow -> ControlFrame:Show(), PaperDollFrame_ShowSidebar ->
    -- PaperDollInnerBorder*:Show() ...). Keep them hidden with Show hooks.
    -- Flags live in a local table, never on the Blizzard objects.
    local keepHidden = {
        "PaperDollInnerBorderBottom", "PaperDollInnerBorderBottom2",
        "PaperDollInnerBorderBottomLeft", "PaperDollInnerBorderBottomRight",
        "PaperDollInnerBorderLeft", "PaperDollInnerBorderRight",
        "PaperDollInnerBorderTop", "PaperDollInnerBorderTopLeft",
        "PaperDollInnerBorderTopRight",
        "CharacterModelFrameBackgroundTopLeft", "CharacterModelFrameBackgroundBotLeft",
        "CharacterModelFrameBackgroundTopRight", "CharacterModelFrameBackgroundBotRight",
        "CharacterModelFrameBackgroundOverlay",
    }
    local function KeepHidden(obj)
        if not obj or not obj.Hide or keepHiddenHooked[obj] then return end
        keepHiddenHooked[obj] = true
        obj:Hide()
        hooksecurefunc(obj, "Show", function(self) self:Hide() end)
    end
    for _, name in ipairs(keepHidden) do
        KeepHidden(_G[name])
    end
    if CharacterModelScene and CharacterModelScene.ControlFrame then
        KeepHidden(CharacterModelScene.ControlFrame)
    end
end


---------------------------------------------------------------------------
-- Create custom GravityUI background
---------------------------------------------------------------------------
local function CreateCustomBackground()
    local settings = GetSettings()

    -- Check if skinning module is handling the background
    local skinningAPI = _G.CharacterFrameSkinning_GravityUI
    if skinningAPI and skinningAPI.IsEnabled and skinningAPI.IsEnabled() then
        -- Use skinning module's background with extended dimensions
        if skinningAPI.SetExtended then
            skinningAPI.SetExtended(true)
        end
    else
        -- Skinning disabled - create our own background for character pane
        -- Use configurable panel color if set, otherwise fallback to skin colors
        local customColor = settings.panelBgColor
        local opacity = (settings.panelOpacity or 80) / 100
        
        local sr, sg, sb, sa = C.border[1], C.border[2], C.border[3], 1
        local bgr, bgg, bgb, bga
        
        if settings.useThemeBackground then
            -- Use theme background color
            if ns.GetThemeBgColor then
                bgr, bgg, bgb = ns.GetThemeBgColor()
                bga = opacity
            else
                bgr, bgg, bgb, bga = C.bg[1], C.bg[2], C.bg[3], opacity
            end
        elseif customColor then
            bgr, bgg, bgb, bga = customColor[1], customColor[2], customColor[3], opacity
        else
            -- Fallback defaults
            bgr, bgg, bgb, bga = C.bg[1], C.bg[2], C.bg[3], opacity
             
            local gui = ns.GUI
            if gui and gui.GetSkinColor then
                sr, sg, sb, sa = gui:GetSkinColor()
            end
            if gui and gui.GetSkinBgColor then
                local skinR, skinG, skinB = gui:GetSkinBgColor()
                bgr, bgg, bgb, bga = skinR, skinG, skinB, opacity
            end
        end

        if not customBg then
            customBg = CreateFrame("Frame", "gui_CharacterFrameBg_CharPane", CharacterFrame, "BackdropTemplate")
            customBg:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Buttons\\WHITE8X8",
                edgeSize = 1,
            })
            customBg:SetFrameStrata("BACKGROUND")
            customBg:SetFrameLevel(0)
            customBg:EnableMouse(false)
        end

        -- Extend background beyond CharacterFrame bounds (can't resize CharacterFrame directly)
        local PANEL_HEIGHT_EXTENSION = 50
        local PANEL_WIDTH_EXTENSION = 55
        customBg:ClearAllPoints()
        customBg:SetPoint("TOPLEFT", CharacterFrame, "TOPLEFT", 0, 0)
        customBg:SetPoint("BOTTOMRIGHT", CharacterFrame, "BOTTOMRIGHT", PANEL_WIDTH_EXTENSION, -PANEL_HEIGHT_EXTENSION)

        -- Apply color
        customBg:SetBackdropColor(bgr, bgg, bgb, bga)
        customBg:SetBackdropBorderColor(sr, sg, sb, sa)
        customBg:Show()
    end

    -- Note: Model area uses customBg background (no separate modelBg needed)
    -- Creating a child frame of CharacterModelScene would render in front of the 3D model

    -- Apply panel scale from settings (base scale 1.30, slider is multiplier)
    local BASE_SCALE = 1.30
    local scaleMultiplier = settings.panelScale or 1.0
    CharacterFrame:SetScale(BASE_SCALE * scaleMultiplier)
end

---------------------------------------------------------------------------
-- Slot column definitions for portrait layout
---------------------------------------------------------------------------
local LEFT_COLUMN_SLOTS = {
    "CharacterHeadSlot",
    "CharacterNeckSlot",
    "CharacterShoulderSlot",
    "CharacterBackSlot",
    "CharacterChestSlot",
    "CharacterWristSlot",
}

local RIGHT_COLUMN_SLOTS = {
    "CharacterHandsSlot",
    "CharacterWaistSlot",
    "CharacterLegsSlot",
    "CharacterFeetSlot",
    "CharacterFinger0Slot",
    "CharacterFinger1Slot",
    "CharacterTrinket0Slot",
    "CharacterTrinket1Slot",
}

---------------------------------------------------------------------------
-- Reposition equipment slots into portrait layout
---------------------------------------------------------------------------
local function RepositionSlots()
    local settings = GetSettings()
    if not CharacterFrameBg then return end  -- Need this frame as anchor

    local vpad = 14  -- Vertical padding between slots
    local SLOT_SCALE = 0.90  -- Scale down slots to 90%

    -- All slots to scale
    local allSlots = {
        CharacterHeadSlot, CharacterNeckSlot, CharacterShoulderSlot,
        CharacterBackSlot, CharacterChestSlot, CharacterShirtSlot,
        CharacterTabardSlot, CharacterWristSlot,
        CharacterHandsSlot, CharacterWaistSlot, CharacterLegsSlot,
        CharacterFeetSlot, CharacterFinger0Slot, CharacterFinger1Slot,
        CharacterTrinket0Slot, CharacterTrinket1Slot,
        CharacterMainHandSlot, CharacterSecondaryHandSlot,
    }

    -- Apply scale to all slots
    for _, slot in ipairs(allSlots) do
        if slot then slot:SetScale(SLOT_SCALE) end
    end

    -- LEFT COLUMN: Head is anchor, others chain below
    CharacterHeadSlot:ClearAllPoints()
    CharacterHeadSlot:SetPoint("TOPLEFT", CharacterFrameBg, "TOPLEFT", 20, -30)

    CharacterNeckSlot:ClearAllPoints()
    CharacterNeckSlot:SetPoint("TOPLEFT", CharacterHeadSlot, "BOTTOMLEFT", 0, -vpad)

    CharacterShoulderSlot:ClearAllPoints()
    CharacterShoulderSlot:SetPoint("TOPLEFT", CharacterNeckSlot, "BOTTOMLEFT", 0, -vpad)

    CharacterBackSlot:ClearAllPoints()
    CharacterBackSlot:SetPoint("TOPLEFT", CharacterShoulderSlot, "BOTTOMLEFT", 0, -vpad)

    CharacterChestSlot:ClearAllPoints()
    CharacterChestSlot:SetPoint("TOPLEFT", CharacterBackSlot, "BOTTOMLEFT", 0, -vpad)

    CharacterShirtSlot:ClearAllPoints()
    CharacterShirtSlot:SetPoint("TOPLEFT", CharacterChestSlot, "BOTTOMLEFT", 0, -vpad)

    CharacterTabardSlot:ClearAllPoints()
    CharacterTabardSlot:SetPoint("TOPLEFT", CharacterShirtSlot, "BOTTOMLEFT", 0, -vpad)

    -- RIGHT COLUMN: Hands is anchor, others chain below (closer to stats panel)
    CharacterHandsSlot:ClearAllPoints()
    CharacterHandsSlot:SetPoint("TOPLEFT", CharacterFrameBg, "TOPLEFT", 413, -30)

    CharacterWaistSlot:ClearAllPoints()
    CharacterWaistSlot:SetPoint("TOPLEFT", CharacterHandsSlot, "BOTTOMLEFT", 0, -vpad)

    CharacterLegsSlot:ClearAllPoints()
    CharacterLegsSlot:SetPoint("TOPLEFT", CharacterWaistSlot, "BOTTOMLEFT", 0, -vpad)

    CharacterFeetSlot:ClearAllPoints()
    CharacterFeetSlot:SetPoint("TOPLEFT", CharacterLegsSlot, "BOTTOMLEFT", 0, -vpad)

    CharacterFinger0Slot:ClearAllPoints()
    CharacterFinger0Slot:SetPoint("TOPLEFT", CharacterFeetSlot, "BOTTOMLEFT", 0, -vpad)

    CharacterFinger1Slot:ClearAllPoints()
    CharacterFinger1Slot:SetPoint("TOPLEFT", CharacterFinger0Slot, "BOTTOMLEFT", 0, -vpad)

    CharacterTrinket0Slot:ClearAllPoints()
    CharacterTrinket0Slot:SetPoint("TOPLEFT", CharacterFinger1Slot, "BOTTOMLEFT", 0, -vpad)

    CharacterTrinket1Slot:ClearAllPoints()
    CharacterTrinket1Slot:SetPoint("TOPLEFT", CharacterTrinket0Slot, "BOTTOMLEFT", 0, -vpad)

    -- LEFT COLUMN BOTTOM: Wrist aligned horizontally with Trinket2
    CharacterWristSlot:ClearAllPoints()
    CharacterWristSlot:SetPoint("TOP", CharacterTrinket1Slot, "TOP", 0, 0)
    CharacterWristSlot:SetPoint("LEFT", CharacterHeadSlot, "LEFT", 0, 0)

    -- BOTTOM: Weapons centered between columns
    -- Panel extended by 50px, weapons moved 40px lower than before (yOffset: 21 + 50 - 40 = 31)
    CharacterMainHandSlot:ClearAllPoints()
    CharacterMainHandSlot:SetPoint("BOTTOM", CharacterFrameBg, "BOTTOM", -102, -29)

    CharacterSecondaryHandSlot:ClearAllPoints()
    CharacterSecondaryHandSlot:SetPoint("LEFT", CharacterMainHandSlot, "RIGHT", 30, 0)
end

---------------------------------------------------------------------------
-- Position CharacterModelScene
---------------------------------------------------------------------------
local function PositionModelScene()
    local settings = GetSettings()
    if not CharacterModelScene then return end

    -- Position model scene between slot columns
    CharacterModelScene:ClearAllPoints()
    CharacterModelScene:SetPoint("TOPLEFT", CharacterFrame, "TOPLEFT", 86, -85)
    CharacterModelScene:SetPoint("BOTTOMRIGHT", CharacterFrame, "BOTTOMRIGHT", -204, 65)
    CharacterModelScene:SetFrameLevel(2)
    CharacterModelScene:Show()
end

---------------------------------------------------------------------------
-- Position stats panel for portrait layout
---------------------------------------------------------------------------
local function PositionStatsPanelForLayout()
    local settings = GetSettings()

    -- Create stats panel if not exists
    local justCreated = false
    if not statsPanel then
        statsPanel = CreateStatsPanel(CharacterFrame, "player")
        justCreated = true
    end

    if statsPanel then
        statsPanel:ClearAllPoints()
        statsPanel:SetPoint("TOPRIGHT", CharacterFrame, "TOPRIGHT", 42, -70)
        statsPanel:SetPoint("BOTTOMRIGHT", CharacterFrame, "BOTTOMRIGHT", 42, -35)
        statsPanel:SetWidth(160)
        statsPanel:SetFrameLevel(10)
        -- Only show on the Character tab (this can run while Rep/Currency is active)
        if (not PaperDollFrame or PaperDollFrame:IsShown())
            and (PanelTemplates_GetSelectedTab(CharacterFrame) or 1) == 1 then
            statsPanel:Show()
        else
            statsPanel:Hide()
        end

        -- If just created, trigger ScheduleUpdate to populate content
        if justCreated then
            C_Timer.After(0.05, ScheduleUpdate)
        end
    end
end

---------------------------------------------------------------------------
-- Setup title area: Top-left display with [Name] [ilvl] [Spec Class]
---------------------------------------------------------------------------
local function SetupTitleArea()
    local font = GetGlobalFont()

    -- Hide Blizzard's level text (we'll show our own combined display)
    if CharacterLevelText then
        CharacterLevelText:Hide()
    end

    -- Create top-left two-line display: Line 1 = Name, Line 2 = Level + Spec
    if not CharacterFrame._guiILvlDisplay then
        local displayFrame = CreateFrame("Frame", nil, CharacterFrame)
        displayFrame:SetSize(400, 30)
        displayFrame:SetPoint("TOPLEFT", CharacterFrame, "TOPLEFT", 19, -10)  -- Aligned with first slot
        displayFrame:SetFrameStrata("DIALOG")
        displayFrame:SetFrameLevel(50)

        -- Line 1: Character name
        local nameText = displayFrame:CreateFontString(nil, "OVERLAY")
        nameText:SetFont(font, 14, "OUTLINE")
        nameText:SetPoint("TOPLEFT", displayFrame, "TOPLEFT", 0, 0)
        nameText:SetJustifyH("LEFT")

        -- Line 1: Title (White, Size 12)
        local titleText = displayFrame:CreateFontString(nil, "OVERLAY")
        titleText:SetFont(font, 12, "OUTLINE")
        titleText:SetTextColor(1, 1, 1, 1)
        titleText:SetJustifyH("LEFT")

        -- Line 2: Level + Spec (below name)
        local specText = displayFrame:CreateFontString(nil, "OVERLAY")
        specText:SetFont(font, 11, "OUTLINE")
        specText:SetPoint("TOPLEFT", nameText, "BOTTOMLEFT", 0, -2)
        specText:SetJustifyH("LEFT")

        displayFrame.text = nameText
        displayFrame.titleText = titleText
        displayFrame.specText = specText
        
        CharacterFrame._guiILvlDisplay = displayFrame
    end

    -- Create center ilvl display (title bar) - shows equipped | overall
    if not CharacterFrame._guiCenterILvl then
        local centerFrame = CreateFrame("Frame", nil, CharacterFrame)
        centerFrame:SetSize(200, 40)
        centerFrame:SetPoint("TOPRIGHT", CharacterFrame, "TOPRIGHT", -132, 2)  -- Aligned with character name
        centerFrame:SetFrameStrata("DIALOG")
        centerFrame:SetFrameLevel(50)

        local centerText = centerFrame:CreateFontString(nil, "OVERLAY")
        centerText:SetFont(font, 18, "OUTLINE")  -- Adjusted from 21
        centerText:SetPoint("RIGHT")
        centerText:SetJustifyH("RIGHT")

        centerFrame.text = centerText

        -- M+ Score display below center ilvl
        local mpText = centerFrame:CreateFontString(nil, "OVERLAY")
        mpText:SetFont(font, 12, "OUTLINE")
        mpText:SetPoint("TOP", centerText, "BOTTOM", 0, -4)
        mpText:SetJustifyH("RIGHT")
        centerFrame.mpScore = mpText

        CharacterFrame._guiCenterILvl = centerFrame
    end
end

---------------------------------------------------------------------------
-- Master function: Apply portrait layout
---------------------------------------------------------------------------
local function ApplyCharacterPaneLayout()
    local settings = GetSettings()
    if not settings.enabled then return end

    -- Only apply once per session (unless forced)
    if layoutApplied then return end

    HideBlizzardDecorations()
    CreateCustomBackground()
    SetupTitleArea()
    -- Delay repositioning to allow Blizzard to finish slot setup first
    C_Timer.After(0.1, function()
        RepositionSlots()
        PositionModelScene()
        PositionStatsPanelForLayout()
    end)

    layoutApplied = true
end

---------------------------------------------------------------------------
-- Initialize slot overlays for character frame
---------------------------------------------------------------------------
local currentOverlayScale = nil

local function InitializeCharacterOverlays(forceRecreate)
    local settings = GetSettings()
    local newScale = 1.0

    -- Check if scale changed - need to recreate overlays
    if characterPaneInitialized and currentOverlayScale == newScale and not forceRecreate then
        return
    end

    -- If scale changed, destroy existing overlays
    if characterPaneInitialized and currentOverlayScale ~= newScale then
        for slotId, overlay in pairs(slotOverlays) do
            if overlay then
                overlay:Hide()
                overlay:SetParent(nil)
            end
        end
        slotOverlays = {}
        characterPaneInitialized = false
    end

    if characterPaneInitialized then return end

    for _, slotInfo in ipairs(EQUIPMENT_SLOTS) do
        local slotFrame = _G["Character" .. slotInfo.name .. "Slot"]
        if slotFrame then
            slotOverlays[slotInfo.id] = CreateSlotOverlay(slotFrame, slotInfo)
        end
    end

    currentOverlayScale = newScale
    characterPaneInitialized = true

    -- Right-click on a socketed item should open the socket window directly.
    -- In TWW, Blizzard moved this to Shift+RightClick. Restore expected behavior:
    -- regular right-click → close any dropdown → SocketInventoryItem.
    for _, slotInfo in ipairs(EQUIPMENT_SLOTS) do
        local btn = _G["Character" .. slotInfo.name .. "Slot"]
        if btn and not btn._guiSocketHooked then
            btn._guiSocketHooked = true
            btn:HookScript("OnClick", function(self, button)
                if button == "RightButton" and not IsShiftKeyDown() then
                    local slotID = self:GetID()
                    if slotID and slotID > 0 then
                        -- Next frame: dismiss Blizzard's dropdown then open socket window
                        C_Timer.After(0, function()
                            CloseDropDownMenus()
                            SocketInventoryItem(slotID)
                        end)
                    end
                end
            end)
        end
    end
end

---------------------------------------------------------------------------
-- Update all slot overlays
---------------------------------------------------------------------------
local function UpdateAllSlotOverlays(unit, overlayTable)
    overlayTable = overlayTable or slotOverlays
    unit = unit or "player"

    for _, overlay in pairs(overlayTable) do
        UpdateSlotOverlay(overlay, unit)
    end
end

---------------------------------------------------------------------------
-- Create stats panel (replaces CharacterFrameInsetRight)
---------------------------------------------------------------------------
CreateStatsPanel = function(parent, unit)
    local settings = GetSettings()

    -- Create main panel frame
    local panel = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    panel:SetSize(200, 400)

    -- No backdrop - let customBg show through (avoids double-layered background)
    panel:SetBackdrop(nil)

    -- Create scroll frame for stats
    local scrollFrame = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", 5, -5)
    scrollFrame:SetPoint("BOTTOMRIGHT", -25, 5)

    -- Wrap OnScrollRangeChanged in pcall to suppress Auctionator taint errors.
    -- UIPanelScrollFrameTemplate uses SecureScrollFrameTemplate internally. When
    -- Auctionator taints the execution context, xrange/yrange become "secret
    -- numbers" and Blizzard's SecureScrollTemplates.lua:72 throws on every update.
    do
        local orig = scrollFrame:GetScript("OnScrollRangeChanged")
        if orig then
            scrollFrame:SetScript("OnScrollRangeChanged", function(self, xrange, yrange)
                pcall(orig, self, xrange, yrange)
            end)
        end
    end

    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetSize(130, 1)  -- Width matches scroll area (160 - 30 padding), height set dynamically
    scrollFrame:SetScrollChild(scrollChild)

    panel.scrollChild = scrollChild
    panel.unit = unit

    return panel
end

---------------------------------------------------------------------------
-- Track font strings and underlines for refresh
---------------------------------------------------------------------------
local trackedFontStrings = {}
local trackedUnderlines = {}

-- Frame Pools to prevent memory leaks
local statRowPool = {}
local statBarPool = {}
local headerPool = {}
local linePool = {}

local function AcquireStatRow(parent)
    local row = table.remove(statRowPool)
    if not row then
        -- Create new if pool is empty
        row = CreateFrame("Frame", nil, parent)
        row:SetSize(200, 14) -- Default size, updated later
        
        row.label = row:CreateFontString(nil, "OVERLAY")
        row.value = row:CreateFontString(nil, "OVERLAY")
    else
        row:SetParent(parent)
        row:Show()
        if row.label then row.label:Show() end
        if row.value then row.value:Show() end
    end
    return row
end

local function AcquireStatBar(parent)
    local row = table.remove(statBarPool)
    if not row then
        row = CreateFrame("Frame", nil, parent)
        row:SetSize(200, 16)
        
        row.label = row:CreateFontString(nil, "OVERLAY")
        row.value = row:CreateFontString(nil, "OVERLAY")
        
        row.bar = CreateFrame("StatusBar", nil, row)
        row.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        row.bar.bg = row.bar:CreateTexture(nil, "BACKGROUND")
        row.bar.bg:SetAllPoints()
        row.bar.bg:SetColorTexture(0, 0, 0, 0.4)
    else
        row:SetParent(parent)
        row:Show()
        if row.label then row.label:Show() end
        if row.value then row.value:Show() end
        if row.bar then row.bar:Show() end
    end
    return row
end

local function AcquireHeader(parent)
    local header = table.remove(headerPool)
    if not header then
        header = parent:CreateFontString(nil, "OVERLAY")
    else
        -- FontStrings are regions, they stay with their parent but we can re-anchor
        header:Show()
    end
    return header
end

local function AcquireLine(parent)
    local line = table.remove(linePool)
    if not line then
        line = parent:CreateTexture(nil, "ARTWORK")
    else
        line:Show()
    end
    return line
end

local function ReleaseToPool(obj)
    if not obj then return end
    obj:Hide()
    
    if obj:IsObjectType("Frame") then
        obj:SetParent(nil)
        obj:ClearAllPoints()
        
        -- Clear tooltip properties
        obj.tooltip = nil
        obj.tooltip2 = nil
        obj.tooltip3 = nil
        
        if obj.bar then
            table.insert(statBarPool, obj)
        else
            table.insert(statRowPool, obj)
        end
    elseif obj:IsObjectType("FontString") then
        obj:SetText("")
        obj:ClearAllPoints()
        table.insert(headerPool, obj)
    elseif obj:IsObjectType("Texture") then
        obj:ClearAllPoints()
        table.insert(linePool, obj)
    end
end

-- Note: trackedEnchantFonts is declared earlier (before CreateSlotOverlay)

local function TrackFontString(fontString, category)
    table.insert(trackedFontStrings, { fs = fontString, cat = category })
end

---------------------------------------------------------------------------
-- Refresh all character panel fonts
---------------------------------------------------------------------------
local function RefreshCharacterPanelFonts()
    local settings = GetSettings()
    local font = GetGlobalFont()

    -- Get pixel-based sizes (with fallback to old multiplier settings for migration)
    local statsSize = settings.statsTextSize or (settings.textSize and math.floor(11 * settings.textSize)) or 11
    local statsColor = settings.statsTextColor or settings.textColor or {0.953, 0.957, 0.965}
    local headerSize = settings.headerTextSize or (settings.headerSize and math.floor(12 * settings.headerSize)) or 12

    -- Header color: use class color if enabled, otherwise use custom color
    local headerColor
    if settings.headerClassColor then
        local _, class = UnitClass("player")
        local classColor = RAID_CLASS_COLORS[class]
        if classColor then
            headerColor = {classColor.r, classColor.g, classColor.b}
        else
            headerColor = settings.headerColor or {0.204, 0.827, 0.6}
        end
    else
        headerColor = settings.headerColor or {0.204, 0.827, 0.6}
    end

    -- Clean up invalid references
    local validStrings = {}
    for _, entry in ipairs(trackedFontStrings) do
        if entry.fs and entry.fs.SetFont then
            table.insert(validStrings, entry)
        end
    end
    trackedFontStrings = validStrings

    -- Update all tracked font strings
    for _, entry in ipairs(trackedFontStrings) do
        local fs = entry.fs
        local cat = entry.cat

        if cat == "sectionHeader" then
            fs:SetFont(font, math.max(headerSize - 2, 10), "THINOUTLINE")
            fs:SetTextColor(headerColor[1], headerColor[2], headerColor[3], 1)
            fs:SetShadowOffset(0, 0)
            fs:SetText(fs:GetText() or "")
        elseif cat == "statLabel" or cat == "barLabel" then
            local size = (cat == "barLabel") and math.max(statsSize - 2, 7) or math.max(statsSize - 1, 8)
            fs:SetFont(font, size, "")
            fs:SetTextColor(statsColor[1], statsColor[2], statsColor[3], 1)
            fs:SetShadowOffset(0, 0)
        elseif cat == "statValue" or cat == "barValue" then
            local size = (cat == "barValue") and math.max(statsSize - 2, 7) or math.max(statsSize - 1, 8)
            fs:SetFont(font, size, "")
            fs:SetShadowOffset(0, 0)
        end
    end

    -- Update section header underlines with header color
    if trackedUnderlines then
        for _, line in ipairs(trackedUnderlines) do
            if line and line.SetColorTexture then
                line:SetColorTexture(headerColor[1], headerColor[2], headerColor[3], 0.3)
            end
        end
    end

    -- Update enchant text (slot overlays)
    local enchantSize = settings.enchantTextSize or 10
    local noEnchantColor = settings.noEnchantTextColor or {0.5, 0.5, 0.5}

    -- Enchant color: use class color if enabled, otherwise use custom color
    local enchantColor
    if settings.enchantClassColor then
        local _, class = UnitClass("player")
        local classColor = RAID_CLASS_COLORS[class]
        if classColor then
            enchantColor = {classColor.r, classColor.g, classColor.b}
        else
            enchantColor = settings.enchantTextColor or {0.204, 0.827, 0.6}
        end
    else
        enchantColor = settings.enchantTextColor or {0.204, 0.827, 0.6}
    end

    -- Enchant font: use custom font if specified, otherwise global font
    local enchantFont = font
    if settings.enchantFont then
        local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
        if LSM then
            local fontPath = LSM:Fetch("font", settings.enchantFont)
            if fontPath then
                enchantFont = fontPath
            end
        end
    end



    -- Unified slot text size for all 3 lines (same font, size, and outline)
    local slotTextSize = settings.slotTextSize or 10
    local FONT_FLAGS = "OUTLINE"  -- Thin black outline for readability

    -- Update item name text (Line 1)
    local validItemNames = {}
    for _, fs in ipairs(trackedItemNameFonts) do
        if fs and fs.SetFont then
            fs:SetFont(font, slotTextSize, FONT_FLAGS)
            table.insert(validItemNames, fs)
        end
    end
    trackedItemNameFonts = validItemNames

    -- Update item level text (Line 2)
    local validILvl = {}
    for _, fs in ipairs(trackedILvlFonts) do
        if fs and fs.SetFont then
            fs:SetFont(font, slotTextSize, FONT_FLAGS)
            table.insert(validILvl, fs)
        end
    end
    trackedILvlFonts = validILvl

    -- Update enchant text (Line 3) - use same font as other lines for consistency
    local validEnchants = {}
    for _, fs in ipairs(trackedEnchantFonts) do
        if fs and fs.SetFont then
            fs:SetFont(font, slotTextSize, FONT_FLAGS)
            -- Color based on text content
            local text = fs:GetText()
            if text and text == "No Enchant" then
                fs:SetTextColor(noEnchantColor[1], noEnchantColor[2], noEnchantColor[3], 1)
            elseif text then
                fs:SetTextColor(enchantColor[1], enchantColor[2], enchantColor[3], 1)
            end
            table.insert(validEnchants, fs)
        end
    end
    trackedEnchantFonts = validEnchants
end

-- Expose globally for settings panel
_G.GravityUI_RefreshCharacterPanelFonts = RefreshCharacterPanelFonts

---------------------------------------------------------------------------
-- Show stat tooltip (similar to Blizzard's PaperDollStatTooltip)
---------------------------------------------------------------------------
local function ShowStatTooltip(self)
    local settings = GetSettings()
    if not settings.showTooltips then
        return
    end
    if not self.tooltip then
        return
    end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.tooltip)
    if self.tooltip2 then
        GameTooltip:AddLine(self.tooltip2, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true)
    end
    if self.tooltip3 then
        GameTooltip:AddLine(self.tooltip3, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true)
    end
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Create a stat row (label + value)
---------------------------------------------------------------------------
local function CreateStatRow(parent, yOffset)
    local settings = GetSettings()
    local font = GetGlobalFont()
    local statsSize = settings.statsTextSize or 11
    local statsColor = settings.statsTextColor or {0.953, 0.957, 0.965}
    local rowHeight = 14
    local fontSize = math.max(statsSize - 1, 8)	

    local row = AcquireStatRow(parent)
    row:SetSize(parent:GetWidth() - 10, rowHeight)
    row:SetPoint("TOPLEFT", 5, yOffset)

    -- Enable mouse for tooltips (only if setting is enabled)
    if settings.showTooltips then
        row:EnableMouse(true)
        row:SetScript("OnEnter", ShowStatTooltip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    else
        row:EnableMouse(false)
        row:SetScript("OnEnter", nil)
        row:SetScript("OnLeave", nil)
    end
    
    row.label:SetFont(font, fontSize, "")
    row.label:ClearAllPoints()
    row.label:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.label:SetTextColor(statsColor[1], statsColor[2], statsColor[3], 1)
    row.label:SetShadowOffset(0, 0)
    TrackFontString(row.label, "statLabel")

    row.value:SetFont(font, fontSize, "")
    row.value:ClearAllPoints()
    row.value:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.value:SetTextColor(1, 1, 1, 1)
    row.value:SetShadowOffset(0, 0)
    TrackFontString(row.value, "statValue")

    return row
end

---------------------------------------------------------------------------
-- Create a section header
---------------------------------------------------------------------------
local function CreateSectionHeader(parent, text, yOffset)
    local settings = GetSettings()
    local font = GetGlobalFont()
    local headerSize = settings.headerTextSize or 12
    local fontSize = math.max(headerSize - 2, 10)
    local headerHeight = 14		
    -- Compute header color respecting class color toggle
    local headerColor
    if settings.headerClassColor then
        local _, class = UnitClass("player")
        local classColor = RAID_CLASS_COLORS[class]
        if classColor then
            headerColor = {classColor.r, classColor.g, classColor.b}
        else
            headerColor = settings.headerColor or {0.204, 0.827, 0.6}
        end
    else
        headerColor = settings.headerColor or {0.204, 0.827, 0.6}
    end

    local header = AcquireHeader(parent)
    header:SetFont(font, fontSize, "THINOUTLINE")
    header:SetPoint("TOPLEFT", parent, "TOPLEFT", 5, yOffset)
    header:SetTextColor(headerColor[1], headerColor[2], headerColor[3], 1)
    header:SetText(text)
    header:SetShadowOffset(0, 0)
    TrackFontString(header, "sectionHeader")

    -- Underline (uses headerColor)
    local line = AcquireLine(parent)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
    line:SetPoint("RIGHT", parent, "RIGHT", -5, 0)
    line:SetColorTexture(headerColor[1], headerColor[2], headerColor[3], 0.3)
    table.insert(trackedUnderlines, line)

    local spacingAfterHeader = 4
	return header, headerHeight + spacingAfterHeader												
end

---------------------------------------------------------------------------
-- Create a stat bar (for secondary stats)
---------------------------------------------------------------------------
local function CreateStatBar(parent, yOffset, color)
    local settings = GetSettings()
    local font = GetGlobalFont()
    local statsSize = settings.statsTextSize or 11
    local statsColor = settings.statsTextColor or {0.953, 0.957, 0.965}
    local barTextSize = math.max(statsSize - 2, 7)
    local rowHeight = 16
    local barHeight = 3
    local labelOffset = 2
    local barOffset = 1				   

    local row = AcquireStatBar(parent)
    row:SetSize(parent:GetWidth() - 10, rowHeight)
    row:SetPoint("TOPLEFT", 5, yOffset)

    -- Enable mouse for tooltips (only if setting is enabled)
    if settings.showTooltips then
        row:EnableMouse(true)
        row:SetScript("OnEnter", ShowStatTooltip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    else
        row:EnableMouse(false)
        row:SetScript("OnEnter", nil)
        row:SetScript("OnLeave", nil)
    end
    
    row.label:SetFont(font, barTextSize, "")
    row.label:ClearAllPoints()
    row.label:SetPoint("LEFT", row, "LEFT", 0, labelOffset)
    row.label:SetTextColor(statsColor[1], statsColor[2], statsColor[3], 1)
    row.label:SetShadowOffset(0, 0)
    TrackFontString(row.label, "barLabel")

    row.value:SetFont(font, barTextSize, "")
    row.value:ClearAllPoints()
    row.value:SetPoint("RIGHT", row, "RIGHT", 0, labelOffset)
    row.value:SetTextColor(1, 1, 1, 1)
    row.value:SetShadowOffset(0, 0)
    TrackFontString(row.value, "barValue")

    -- Progress bar
    row.bar:SetSize(row:GetWidth(), barHeight)
    row.bar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, barOffset)
    row.bar:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, barOffset)
    row.bar:SetMinMaxValues(0, 100)
    row.bar:SetStatusBarColor(color[1], color[2], color[3], color[4])

    -- Bar background (already created in Acquire)
    row.bar.bg:SetAllPoints()

    return row
end

---------------------------------------------------------------------------
-- STATIC STAT DEFINITIONS
---------------------------------------------------------------------------
local PRIMARY_STATS_DEF = {
    { label = "Strength", statIndex = 1 },
    { label = "Agility", statIndex = 2 },
    { label = "Stamina", statIndex = 3 },
    { label = "Intellect", statIndex = 4 },
}

local SECONDARY_STATS_DEF = {
    { label = "Crit", statKey = "CRIT", percentFunc = GetCritChance, ratingFunc = function() return GetCombatRating(CR_CRIT_MELEE) end, color = C.crit },
    { label = "Haste", statKey = "HASTE", percentFunc = GetHaste, ratingFunc = function() return GetCombatRating(CR_HASTE_MELEE) end, color = C.haste },
    { label = "Mastery", statKey = "MASTERY", percentFunc = GetMasteryEffect, ratingFunc = function() return GetCombatRating(CR_MASTERY) end, color = C.mastery },
    { label = "Versatility", statKey = "VERSATILITY", percentFunc = function() return GetCombatRatingBonus(CR_VERSATILITY_DAMAGE_DONE) end, ratingFunc = function() return GetCombatRating(CR_VERSATILITY_DAMAGE_DONE) end, color = C.versatility },
}

local ATTACK_STATS_DEF = {
    { label = "Attack Power", format = FormatNumber, statKey = "ATTACK_POWER" },
    { label = "Spell Power", format = FormatNumber, statKey = "SPELLPOWER" },
    { label = "Attack Speed", format = function(v) return string.format("%.2fs", v or 0) end, statKey = "ATTACK_SPEED" },
}

local DEFENSE_STATS_DEF = {
    { label = "Armor", statKey = "ARMOR" },
    { label = "Dodge", statKey = "DODGE" },
    { label = "Parry", statKey = "PARRY" },
    { label = "Block", statKey = "BLOCK" },
}

local GENERAL_STATS_DEF = {
    { label = "Leech", statKey = "LIFESTEAL" },
    { label = "Speed", statKey = "SPEED" },
    { label = "Avoidance", statKey = "AVOIDANCE" },
}

-- Persistent stat entries: created once by BuildStatsLayout, updated by UpdateStatValues.
-- Each entry: { row = Frame, updateFn = function, bar = StatusBar? }
local statsEntries = {}
local statsPanelBuilt = false  -- true once the layout has been created
local statsPanelUnit = "player"
-- Cache of last known good stat values. When APIs return tainted/nil (combat, M+),
-- we show the cached value instead of "-" so the panel always looks populated.
local statCache = {}

---------------------------------------------------------------------------
-- SafeGetStat: pcall + issecretvalue guard + last-known-good cache
-- Pass a cacheKey to persist the last successful value.
---------------------------------------------------------------------------
local function SafeGetStat(func, ...)
    local ok, result = pcall(func, ...)
    if not ok or result == nil or issecretvalue(result) then
        return nil
    end
    return result
end

-- Cached variant: returns last known good value when current call fails
local function CachedGetStat(cacheKey, func, ...)
    local val = SafeGetStat(func, ...)
    if val ~= nil then
        statCache[cacheKey] = val
        return val
    end
    return statCache[cacheKey]  -- fallback to last known good value (may be nil on first call)
end

---------------------------------------------------------------------------
-- STAT CACHE WARMUP: Pre-populate the cache at login / spec change / combat
-- end so that CachedGetStat always has a fallback value. Without this, opening
-- the character panel for the first time in combat shows "-" and "0 (0.0%)"
-- because the APIs return secret/nil and the cache is empty.
-- IMPORTANT: Cache keys MUST match the keys used in CachedGetStat() calls
-- inside BuildStatsLayout. Mismatched keys render the warmup useless.
---------------------------------------------------------------------------
local function WarmStatCache()
    -- Only warm when stat APIs are accessible (outside combat / untainted)
    local unit = "player"

    -- Health & Power (keys: "healthMax", "powerMax")
    pcall(function()
        local hm = UnitHealthMax(unit)
        if hm and not issecretvalue(hm) then statCache["healthMax"] = hm end
        local pt = UnitPowerType(unit)
        local pm = UnitPowerMax(unit, pt)
        if pm and not issecretvalue(pm) then statCache["powerMax"] = pm end
    end)

    -- Primary stats (keys: "stat1", "stat2", "stat3", "stat4")
    for _, idx in ipairs({1, 2, 3, 4}) do
        pcall(function()
            local v = UnitStat(unit, idx)
            if v and not issecretvalue(v) then statCache["stat"..idx] = v end
        end)
    end

    -- Secondary stats (keys: "<STATKEY>_pct", "<STATKEY>_rat")
    pcall(function()
        local v = GetCritChance()
        if v and not issecretvalue(v) then statCache["CRIT_pct"] = v end
    end)
    pcall(function()
        local v = GetCombatRating(CR_CRIT_MELEE)
        if v and not issecretvalue(v) then statCache["CRIT_rat"] = v end
    end)
    pcall(function()
        local v = GetHaste()
        if v and not issecretvalue(v) then statCache["HASTE_pct"] = v end
    end)
    pcall(function()
        local v = GetCombatRating(CR_HASTE_MELEE)
        if v and not issecretvalue(v) then statCache["HASTE_rat"] = v end
    end)
    pcall(function()
        local v = GetMasteryEffect()
        if v and not issecretvalue(v) then statCache["MASTERY_pct"] = v end
    end)
    pcall(function()
        local v = GetCombatRating(CR_MASTERY)
        if v and not issecretvalue(v) then statCache["MASTERY_rat"] = v end
    end)
    pcall(function()
        local v = GetCombatRatingBonus(CR_VERSATILITY_DAMAGE_DONE)
        if v and not issecretvalue(v) then statCache["VERSATILITY_pct"] = v end
    end)
    pcall(function()
        local v = GetCombatRating(CR_VERSATILITY_DAMAGE_DONE)
        if v and not issecretvalue(v) then statCache["VERSATILITY_rat"] = v end
    end)

    -- Attack stats (keys: "atkPower", "spellPower", "atkSpeed")
    pcall(function()
        local base, pos, neg = UnitAttackPower(unit)
        if base and not issecretvalue(base) then
            statCache["atkPower"] = base + pos + neg
        end
    end)
    pcall(function()
        local v = GetSpellBonusDamage(2) -- Holy school as generic spell power
        if v and not issecretvalue(v) then statCache["spellPower"] = v end
    end)
    pcall(function()
        local speed = UnitAttackSpeed(unit)
        if speed and not issecretvalue(speed) then statCache["atkSpeed"] = speed end
    end)

    -- Defense stats (keys: "armor", "dodge", "parry", "block")
    pcall(function()
        local _, effectiveArmor = UnitArmor(unit)
        if effectiveArmor and not issecretvalue(effectiveArmor) then statCache["armor"] = effectiveArmor end
    end)
    pcall(function()
        local v = GetDodgeChance()
        if v and not issecretvalue(v) then statCache["dodge"] = v end
    end)
    pcall(function()
        local v = GetParryChance()
        if v and not issecretvalue(v) then statCache["parry"] = v end
    end)
    pcall(function()
        local v = GetBlockChance()
        if v and not issecretvalue(v) then statCache["block"] = v end
    end)

    -- General stats (keys: "leech", "avoidance", speed uses "speedPct"/"runSpeed"/etc.)
    pcall(function()
        local v = GetLifesteal()
        if v and not issecretvalue(v) then statCache["leech"] = v end
    end)
    pcall(function()
        local _, runSpeed, flightSpeed, swimSpeed = GetUnitSpeed("player")
        if runSpeed and not issecretvalue(runSpeed) then
            statCache["speedPct"] = (runSpeed / 7) * 100
            statCache["runSpeed"] = runSpeed
            statCache["flightSpeed"] = flightSpeed
            statCache["swimSpeed"] = swimSpeed
        end
    end)
    pcall(function()
        local v = GetAvoidance()
        if v and not issecretvalue(v) then statCache["avoidance"] = v end
    end)
end

---------------------------------------------------------------------------
-- BUILD: Create all stat frames once (called on panel creation, spec change,
-- or stat-format change). Stores a flat list of entries with update closures.
---------------------------------------------------------------------------
local function BuildStatsLayout(panel, unit)
    if not panel or not panel.scrollChild then return end

    local settings = GetSettings()
    panel:Show()

    local scrollChild = panel.scrollChild
    unit = unit or "player"
    statsPanelUnit = unit

    -- Release any previous frames
    for _, entry in ipairs(trackedFontStrings) do
        if entry.fs and entry.cat == "sectionHeader" then
            ReleaseToPool(entry.fs)
        end
    end
    for _, line in ipairs(trackedUnderlines) do
        if line then ReleaseToPool(line) end
    end
    wipe(trackedFontStrings)
    wipe(trackedUnderlines)

    local children = {scrollChild:GetChildren()}
    for _, frame in ipairs(children) do
        ReleaseToPool(frame)
    end
    for i = 1, select("#", scrollChild:GetRegions()) do
        local region = select(i, scrollChild:GetRegions())
        if region then region:Hide() end
    end

    wipe(statsEntries)

    local y = -5
    local ROW_HEIGHT = 14
    local SECTION_GAP = 8
    local BAR_HEIGHT = 16

    -- ===== HEALTH & RESOURCE =========================================
    local healthRow = CreateStatRow(scrollChild, y)
    healthRow.label:SetText("Health")
    healthRow.value:SetTextColor(C.health[1], C.health[2], C.health[3], 1)
    table.insert(statsEntries, { row = healthRow, updateFn = function()
        local v = CachedGetStat("healthMax", UnitHealthMax, unit) or 0
        healthRow.value:SetText(FormatNumber(v))
        healthRow.tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, HEALTH).." "..BreakUpLargeNumbers(v)..FONT_COLOR_CODE_CLOSE
        healthRow.tooltip2 = (unit == "player") and STAT_HEALTH_TOOLTIP or STAT_HEALTH_PET_TOOLTIP
    end })
    y = y - ROW_HEIGHT

    local powerRow = CreateStatRow(scrollChild, y)
    powerRow.value:SetTextColor(C.mana[1], C.mana[2], C.mana[3], 1)
    table.insert(statsEntries, { row = powerRow, updateFn = function()
        local powerType = UnitPowerType(unit)
        local powerMax = CachedGetStat("powerMax", UnitPowerMax, unit, powerType) or 0
        local powerName = powerType == 0 and "Mana" or (powerType == 1 and "Rage" or (powerType == 2 and "Focus" or (powerType == 3 and "Energy" or "Power")))
        local powerToken = powerType == 0 and "MANA" or (powerType == 1 and "RAGE" or (powerType == 2 and "FOCUS" or (powerType == 3 and "ENERGY" or "POWER")))
        powerRow.label:SetText(powerName)
        powerRow.value:SetText(FormatNumber(powerMax))
        local powerText = BreakUpLargeNumbers(powerMax)
        if powerType == 0 then
            powerRow.tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, MANA).." "..powerText..FONT_COLOR_CODE_CLOSE
            powerRow.tooltip2 = _G["STAT_MANA_TOOLTIP"]
        else
            local powerLabel = _G[powerToken] or powerName
            powerRow.tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, powerLabel).." "..powerText..FONT_COLOR_CODE_CLOSE
            powerRow.tooltip2 = _G["STAT_"..powerToken.."_TOOLTIP"]
        end
    end })
    y = y - ROW_HEIGHT

    y = y - 5

    -- ===== ATTRIBUTES ================================================
    local _, headerHeight = CreateSectionHeader(scrollChild, "Attributes", y)
    y = y - headerHeight

    for _, stat in ipairs(PRIMARY_STATS_DEF) do
        local row = CreateStatRow(scrollChild, y)
        row.label:SetText(stat.label)
        table.insert(statsEntries, { row = row, updateFn = function()
            row.value:SetText("-")
            pcall(function()
                local displayStat = CachedGetStat("stat"..stat.statIndex, UnitStat, unit, stat.statIndex)
                if displayStat == nil then return end

                row.value:SetText(FormatNumber(displayStat))

                local statName = _G["SPELL_STAT"..stat.statIndex.."_NAME"]
                row.tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, statName).." "..BreakUpLargeNumbers(displayStat)..FONT_COLOR_CODE_CLOSE

                -- Richer tooltip: buff/debuff breakdown
                pcall(function()
                    local _, statValue, effectiveStat, posBuff, negBuff = pcall(UnitStat, unit, stat.statIndex)
                    local tooltipText = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, statName).." "..BreakUpLargeNumbers(effectiveStat)
                    if (posBuff == 0) and (negBuff == 0) then
                        row.tooltip = tooltipText..FONT_COLOR_CODE_CLOSE
                    else
                        if (posBuff > 0 or negBuff < 0) then
                            tooltipText = tooltipText.." ("..BreakUpLargeNumbers(statValue - posBuff - negBuff)..FONT_COLOR_CODE_CLOSE
                        end
                        if (posBuff > 0) then
                            tooltipText = tooltipText..FONT_COLOR_CODE_CLOSE..GREEN_FONT_COLOR_CODE.."+"..BreakUpLargeNumbers(posBuff)..FONT_COLOR_CODE_CLOSE
                        end
                        if (negBuff < 0) then
                            tooltipText = tooltipText..RED_FONT_COLOR_CODE.." "..BreakUpLargeNumbers(negBuff)..FONT_COLOR_CODE_CLOSE
                        end
                        if (posBuff > 0 or negBuff < 0) then
                            tooltipText = tooltipText..HIGHLIGHT_FONT_COLOR_CODE..")"..FONT_COLOR_CODE_CLOSE
                        end
                        row.tooltip = tooltipText
                    end
                end)

                -- Stat-specific tooltips
                -- nil-safe wrappers (Forever has no specs -> primaryStat/role stay nil/"")
                local curSpec = ns.GetSpecialization()
                local primaryStat = curSpec and select(7, ns.GetSpecializationInfo(curSpec)) or nil
                local role = (curSpec and ns.GetSpecializationRole(curSpec)) or ""
                pcall(function()
                    if stat.statIndex == 1 then -- Strength
                        if (not primaryStat or primaryStat == 1) then
                            if HasAPEffectsSpellPower and HasAPEffectsSpellPower() then
                                row.tooltip2 = STAT_TOOLTIP_BONUS_AP_SP
                            else
                                row.tooltip2 = STAT_TOOLTIP_BONUS_AP
                            end
                            if role == "TANK" and GetParryChanceFromAttribute then
                                local increasedParryChance = GetParryChanceFromAttribute()
                                if increasedParryChance and increasedParryChance > 0 then
                                    row.tooltip2 = row.tooltip2.."|n|n"..format(CR_PARRY_BASE_STAT_TOOLTIP, increasedParryChance)
                                end
                            end
                        else
                            row.tooltip2 = STAT_NO_BENEFIT_TOOLTIP
                        end
                    elseif stat.statIndex == 2 then -- Agility
                        if (not primaryStat or primaryStat == 2) then
                            if HasAPEffectsSpellPower and HasAPEffectsSpellPower() then
                                row.tooltip2 = STAT_TOOLTIP_BONUS_AP_SP
                            else
                                row.tooltip2 = STAT_TOOLTIP_BONUS_AP
                            end
                            if role == "TANK" and GetDodgeChanceFromAttribute then
                                local increasedDodgeChance = GetDodgeChanceFromAttribute()
                                if increasedDodgeChance and increasedDodgeChance > 0 then
                                    row.tooltip2 = row.tooltip2.."|n|n"..format(CR_DODGE_BASE_STAT_TOOLTIP, increasedDodgeChance)
                                end
                            end
                        else
                            row.tooltip2 = STAT_NO_BENEFIT_TOOLTIP
                        end
                    elseif stat.statIndex == 3 then -- Stamina
                        if UnitHPPerStamina and GetUnitMaxHealthModifier then
                            row.tooltip2 = format(row.tooltip2 or "", BreakUpLargeNumbers(((displayStat*UnitHPPerStamina("player")))*GetUnitMaxHealthModifier("player")))
                        end
                    elseif stat.statIndex == 4 then -- Intellect
                        if HasAPEffectsSpellPower and HasAPEffectsSpellPower() then
                            row.tooltip2 = STAT_NO_BENEFIT_TOOLTIP
                        elseif HasSPEffectsAttackPower and HasSPEffectsAttackPower() then
                            row.tooltip2 = STAT_TOOLTIP_BONUS_AP_SP
                        elseif (not primaryStat or primaryStat == 4) then
                            row.tooltip2 = format(row.tooltip2 or "", max(0, displayStat))
                        else
                            row.tooltip2 = STAT_NO_BENEFIT_TOOLTIP
                        end
                    end
                end)
            end)
        end })
        y = y - ROW_HEIGHT
    end

    y = y - 5

    -- ===== SECONDARY STATS ===========================================
    _, headerHeight = CreateSectionHeader(scrollChild, "Secondary", y)
    y = y - headerHeight

    for _, stat in ipairs(SECONDARY_STATS_DEF) do
        local row = CreateStatBar(scrollChild, y, stat.color)
        row.label:SetText(stat.label)
        table.insert(statsEntries, { row = row, bar = row.bar, updateFn = function()
            row.value:SetText("-")
            pcall(function()
                local statFormat = settings.secondaryStatFormat or "percent"
                local percentValue = CachedGetStat(stat.statKey.."_pct", stat.percentFunc) or 0
                local ratingValue = CachedGetStat(stat.statKey.."_rat", stat.ratingFunc) or 0

                if statFormat == "percent" then
                    row.value:SetText(FormatPercent(percentValue))
                elseif statFormat == "rating" then
                    row.value:SetText(FormatNumber(ratingValue))
                else -- "both"
                    row.value:SetText(string.format("%s (%s)", FormatNumber(ratingValue), FormatPercent(percentValue, 1)))
                end

                row.bar:SetValue(math.min(percentValue, 100))
            end)

            -- Tooltips (individually pcall'd)
            if stat.statKey == "CRIT" then
                row.tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, STAT_CRITICAL_STRIKE)..FONT_COLOR_CODE_CLOSE
                pcall(function()
                    if GetCombatRating and GetCombatRatingBonus then
                        local extraCritChance = GetCombatRatingBonus(CR_CRIT_MELEE)
                        local extraCritRating = GetCombatRating(CR_CRIT_MELEE)
                        if GetCritChanceProvidesParryEffect and GetCritChanceProvidesParryEffect() and GetCombatRatingBonusForCombatRatingValue then
                            row.tooltip2 = format(CR_CRIT_PARRY_RATING_TOOLTIP, BreakUpLargeNumbers(extraCritRating), extraCritChance, GetCombatRatingBonusForCombatRatingValue(CR_PARRY, extraCritRating))
                        else
                            row.tooltip2 = format(CR_CRIT_TOOLTIP, BreakUpLargeNumbers(extraCritRating), extraCritChance)
                        end
                    end
                end)
            elseif stat.statKey == "HASTE" then
                row.tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, STAT_HASTE)..FONT_COLOR_CODE_CLOSE
                pcall(function()
                    if GetCombatRating and GetCombatRatingBonus then
                        local hasteRating = GetCombatRating(CR_HASTE_MELEE)
                        local hasteBonus = GetCombatRatingBonus(CR_HASTE_MELEE)
                        local _, unitClass = UnitClass(unit)
                        local hasteTooltipText = _G["STAT_HASTE_"..unitClass.."_TOOLTIP"] or STAT_HASTE_TOOLTIP
                        hasteTooltipText = hasteTooltipText:gsub("|n", ""):gsub("\n", "")
                        local hasteValues = format(STAT_HASTE_BASE_TOOLTIP, BreakUpLargeNumbers(hasteRating), hasteBonus)
                        hasteValues = hasteValues:gsub("|n", ""):gsub("\n", "")
                        row.tooltip2 = hasteTooltipText .. "|n|n" .. hasteValues
                    end
                end)
            elseif stat.statKey == "MASTERY" then
                row.tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, STAT_MASTERY)..FONT_COLOR_CODE_CLOSE
                pcall(function()
                    if GetMasteryEffect and GetCombatRating and GetCombatRatingBonus then
                        local masteryRating = GetCombatRating(CR_MASTERY)
                        local masteryBonus = GetCombatRatingBonus(CR_MASTERY)
                        local description = ""
                        local spec = ns.GetSpecialization()
                        if spec then
                            local masterySpells = ns.GetSpecializationMasterySpells(spec)
                            if masterySpells and masterySpells[1] then
                                description = C_Spell.GetSpellDescription(masterySpells[1]) or ""
                            end
                        end
                        description = description:gsub("|n", ""):gsub("\n", "")
                        local masteryValues = format(STAT_MASTERY_TOOLTIP, BreakUpLargeNumbers(masteryRating), masteryBonus)
                        masteryValues = masteryValues:gsub("|n", ""):gsub("\n", "")
                        row.tooltip2 = (description ~= "") and (description .. "|n|n" .. masteryValues) or masteryValues
                    end
                end)
            elseif stat.statKey == "VERSATILITY" then
                row.tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, STAT_VERSATILITY)..FONT_COLOR_CODE_CLOSE
                pcall(function()
                    if GetCombatRatingBonus and GetCombatRating then
                        local versatilityDamageBonus          = GetCombatRatingBonus(CR_VERSATILITY_DAMAGE_DONE)
                        local versatilityDamageTakenReduction = GetCombatRatingBonus(CR_VERSATILITY_DAMAGE_TAKEN)
                        local versatilityRating               = GetCombatRating(CR_VERSATILITY_DAMAGE_DONE)
                        row.tooltip2 = format(CR_VERSATILITY_TOOLTIP, versatilityDamageBonus, versatilityDamageTakenReduction, BreakUpLargeNumbers(versatilityRating), versatilityDamageBonus, versatilityDamageTakenReduction)
                    end
                end)
            end
        end })
        y = y - BAR_HEIGHT
    end

    y = y - 5

    -- ===== ATTACK ====================================================
    _, headerHeight = CreateSectionHeader(scrollChild, "Attack", y)
    y = y - headerHeight

    for _, stat in ipairs(ATTACK_STATS_DEF) do
        local row = CreateStatRow(scrollChild, y)
        row.label:SetText(stat.label)
        local statKey = stat.statKey
        local fmtFn = stat.format
        table.insert(statsEntries, { row = row, hideIfZero = true, updateFn = function()
            local value
            if statKey == "ATTACK_POWER" then
                value = CachedGetStat("atkPower", UnitAttackPower, unit)
            elseif statKey == "SPELLPOWER" then
                value = CachedGetStat("spellPower", GetSpellBonusDamage, 2)
            elseif statKey == "ATTACK_SPEED" then
                value = CachedGetStat("atkSpeed", UnitAttackSpeed, unit)
            end
            if value and value > 0 then
                row.value:SetText(fmtFn(value))
                row:Show()

                -- Tooltips
                if statKey == "ATTACK_POWER" then
                    pcall(function()
                        local base, posBuff, negBuff = UnitAttackPower(unit)
                        local effectiveAP = base + posBuff + negBuff
                        local tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, STAT_ATTACK_POWER).." "..BreakUpLargeNumbers(effectiveAP)..FONT_COLOR_CODE_CLOSE
                        row.tooltip = tooltip

                        local damageBonus = max((effectiveAP), 0)
                        local _, class = UnitClass(unit)
                        if (HasAPEffectsSpellPower and HasAPEffectsSpellPower()) then
                            row.tooltip2 = format(MELEE_ATTACK_POWER_SPELL_POWER_TOOLTIP, BreakUpLargeNumbers(damageBonus))
                        elseif C_PaperDollInfo and C_PaperDollInfo.OffhandHasWeapon and C_PaperDollInfo.OffhandHasWeapon() then
                            row.tooltip2 = format(MELEE_ATTACK_POWER_TOOLTIP_DUAL_WIELD, BreakUpLargeNumbers(damageBonus), BreakUpLargeNumbers(damageBonus / 2))
                        else
                            row.tooltip2 = format(MELEE_ATTACK_POWER_TOOLTIP, BreakUpLargeNumbers(damageBonus))
                        end
                    end)
                elseif statKey == "SPELLPOWER" then
                    row.tooltip = STAT_SPELLPOWER
                    row.tooltip2 = STAT_SPELLPOWER_TOOLTIP
                elseif statKey == "ATTACK_SPEED" then
                    pcall(function()
                        local speed = UnitAttackSpeed(unit)
                        local displaySpeed = format("%.2F", speed)
                        row.tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, ATTACK_SPEED).." "..displaySpeed..FONT_COLOR_CODE_CLOSE
                        local meleeHaste = GetMeleeHaste()
                        row.tooltip2 = format(STAT_ATTACK_SPEED_BASE_TOOLTIP, BreakUpLargeNumbers(meleeHaste))
                    end)
                end
            else
                row.value:SetText("-")
                row:Hide()
            end
        end })
        y = y - ROW_HEIGHT
    end

    y = y - 5

    -- ===== DEFENSE ===================================================
    _, headerHeight = CreateSectionHeader(scrollChild, "Defense", y)
    y = y - headerHeight

    for _, stat in ipairs(DEFENSE_STATS_DEF) do
        local row = CreateStatRow(scrollChild, y)
        row.label:SetText(stat.label)
        local statKey = stat.statKey
        table.insert(statsEntries, { row = row, updateFn = function()
            row.value:SetText("-")
            pcall(function()
                if statKey == "ARMOR" then
                    local ok, _, rawArmor = pcall(UnitArmor, unit)
                    local effectiveArmor
                    if ok and rawArmor and not issecretvalue(rawArmor) then
                        effectiveArmor = rawArmor
                        statCache["armor"] = effectiveArmor
                    else
                        effectiveArmor = statCache["armor"]
                    end
                    if effectiveArmor then
                        row.value:SetText(FormatNumber(effectiveArmor))
                        row.tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, ARMOR).." "..BreakUpLargeNumbers(effectiveArmor)..FONT_COLOR_CODE_CLOSE
                        pcall(function()
                            if PaperDollFrame_GetArmorReduction then
                                local armorReduction = PaperDollFrame_GetArmorReduction(effectiveArmor, UnitEffectiveLevel(unit))
                                row.tooltip2 = format(STAT_ARMOR_TOOLTIP, armorReduction)
                            end
                        end)
                    end
                elseif statKey == "DODGE" then
                    local chance = CachedGetStat("dodge", GetDodgeChance)
                    if chance then
                        row.value:SetText(FormatPercent(chance))
                        row.tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, DODGE_CHANCE).." "..string.format("%.2F", chance).."%"..FONT_COLOR_CODE_CLOSE
                        pcall(function()
                            row.tooltip2 = format(CR_DODGE_TOOLTIP, GetCombatRating(CR_DODGE), GetCombatRatingBonus(CR_DODGE))
                        end)
                    end
                elseif statKey == "PARRY" then
                    local chance = CachedGetStat("parry", GetParryChance)
                    if chance then
                        row.value:SetText(FormatPercent(chance))
                        row.tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, PARRY_CHANCE).." "..string.format("%.2F", chance).."%"..FONT_COLOR_CODE_CLOSE
                        pcall(function()
                            row.tooltip2 = format(CR_PARRY_TOOLTIP, GetCombatRating(CR_PARRY), GetCombatRatingBonus(CR_PARRY))
                        end)
                    end
                elseif statKey == "BLOCK" then
                    local chance = CachedGetStat("block", GetBlockChance)
                    if chance then
                        row.value:SetText(FormatPercent(chance))
                        row.tooltip = HIGHLIGHT_FONT_COLOR_CODE..format(PAPERDOLLFRAME_TOOLTIP_FORMAT, BLOCK_CHANCE).." "..string.format("%.2F", chance).."%"..FONT_COLOR_CODE_CLOSE
                        pcall(function()
                            if GetShieldBlock and PaperDollFrame_GetArmorReduction then
                                local shieldBlockArmor = GetShieldBlock()
                                local blockArmorReduction = PaperDollFrame_GetArmorReduction(shieldBlockArmor, UnitEffectiveLevel(unit))
                                row.tooltip2 = CR_BLOCK_TOOLTIP:format(blockArmorReduction)
                            end
                        end)
                    end
                end
            end)
        end })
        y = y - ROW_HEIGHT
    end

    y = y - 5

    -- ===== GENERAL ===================================================
    _, headerHeight = CreateSectionHeader(scrollChild, "General", y)
    y = y - headerHeight

    for _, stat in ipairs(GENERAL_STATS_DEF) do
        local row = CreateStatRow(scrollChild, y)
        row.label:SetText(stat.label)
        local statKey = stat.statKey
        table.insert(statsEntries, { row = row, updateFn = function()
            row.value:SetText("-")
            pcall(function()
                if statKey == "LIFESTEAL" then
                    local lifesteal = CachedGetStat("leech", GetLifesteal) or 0
                    row.value:SetText(FormatPercent(lifesteal))
                    row.tooltip = HIGHLIGHT_FONT_COLOR_CODE .. format(PAPERDOLLFRAME_TOOLTIP_FORMAT, STAT_LIFESTEAL) .. " " .. format("%.2F%%", lifesteal) .. FONT_COLOR_CODE_CLOSE
                    pcall(function()
                        row.tooltip2 = format(CR_LIFESTEAL_TOOLTIP, BreakUpLargeNumbers(GetCombatRating(CR_LIFESTEAL)), GetCombatRatingBonus(CR_LIFESTEAL))
                    end)
                elseif statKey == "SPEED" then
                    local ok, _, runSpeed, flightSpeed, swimSpeed = pcall(GetUnitSpeed, "player")
                    if ok and runSpeed and not issecretvalue(runSpeed) then
                        local speed = runSpeed
                        if IsSwimming() then speed = swimSpeed
                        elseif IsFlying() then speed = flightSpeed end
                        local speedPct = (speed / 7) * 100
                        statCache["speedPct"] = speedPct
                        statCache["runSpeed"] = runSpeed
                        statCache["flightSpeed"] = flightSpeed
                        statCache["swimSpeed"] = swimSpeed
                    end
                    local speedPct = statCache["speedPct"]
                    if speedPct then
                        row.value:SetText(string.format("%.0f%%", speedPct))
                        row.tooltip = HIGHLIGHT_FONT_COLOR_CODE .. "Movement Speed" .. " " .. format("%.0f%%", speedPct) .. FONT_COLOR_CODE_CLOSE
                        pcall(function()
                            local speedRating = GetCombatRating(CR_SPEED)
                            local speedBonus = GetCombatRatingBonus(CR_SPEED)
                            row.tooltip2 = format(CR_SPEED_TOOLTIP, BreakUpLargeNumbers(speedRating), speedBonus)
                        end)
                        local rs = statCache["runSpeed"] or 0
                        local fs = statCache["flightSpeed"] or 0
                        local ss = statCache["swimSpeed"] or 0
                        row.tooltip3 = "Run: " .. format("%.0f%%", (rs/7)*100) ..
                                       " | Fly: " .. format("%.0f%%", (fs/7)*100) ..
                                       " | Swim: " .. format("%.0f%%", (ss/7)*100)
                    end
                elseif statKey == "AVOIDANCE" then
                    local avoidance = CachedGetStat("avoidance", GetAvoidance) or 0
                    row.value:SetText(FormatPercent(avoidance))
                    row.tooltip = HIGHLIGHT_FONT_COLOR_CODE .. format(PAPERDOLLFRAME_TOOLTIP_FORMAT, STAT_AVOIDANCE) .. " " .. format("%.2F%%", avoidance) .. FONT_COLOR_CODE_CLOSE
                    pcall(function()
                        row.tooltip2 = format(CR_AVOIDANCE_TOOLTIP, BreakUpLargeNumbers(GetCombatRating(CR_AVOIDANCE)), GetCombatRatingBonus(CR_AVOIDANCE))
                    end)
                end
            end)
        end })
        y = y - ROW_HEIGHT
    end

    -- Set scroll child height
    local contentHeight = math.abs(y) + 20
    scrollChild:SetHeight(contentHeight)

    -- Scale the stats panel to fit without scrollbar
    panel:SetScale(0.92)

    -- Check if scrollbar is needed
    local scrollFrame = panel.scrollFrame
    if scrollFrame then
        local scrollBar = scrollFrame.ScrollBar
        if scrollBar then
            C_Timer.After(0.01, function()
                local maxScroll = scrollFrame:GetVerticalScrollRange()
                if maxScroll <= 1 then
                    scrollBar:Hide()
                    scrollFrame:SetVerticalScroll(0)
                    scrollFrame:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -5, 5)
                else
                    scrollBar:Show()
                    scrollFrame:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -25, 5)
                end
            end)
        end
    end

    statsPanelBuilt = true

    -- Run initial value population
    UpdateStatValues()
end

---------------------------------------------------------------------------
-- UPDATE: Lightweight text-only refresh. Iterates persistent entries and
-- calls each update closure. No frame creation/destruction.
---------------------------------------------------------------------------
UpdateStatValues = function()
    if #statsEntries == 0 then return end
    for _, entry in ipairs(statsEntries) do
        pcall(entry.updateFn)
    end
end

---------------------------------------------------------------------------
-- UpdateStatsPanel: compatibility wrapper. Builds layout on first call,
-- then just refreshes values on subsequent calls.
---------------------------------------------------------------------------
local function UpdateStatsPanel(panel, unit)
    if not panel or not panel.scrollChild then return end
    if updatingStatsPanel then return end
    updatingStatsPanel = true

    local success, err = pcall(function()
        if not statsPanelBuilt then
            BuildStatsLayout(panel, unit)
        else
            UpdateStatValues()
        end
    end)

    updatingStatsPanel = false

    if not success and not _G.GravityUI_StatsPanelErrorShown then
        _G.GravityUI_StatsPanelErrorShown = true
        -- Uncomment for debugging:
        -- print("GravityUI: Stats panel error (shown once):", err)
    end
end

-- Force a full layout rebuild (e.g. on spec change, settings change)
local function RebuildStatsPanel()
    statsPanelBuilt = false
    _G.GravityUI_StatsPanelErrorShown = nil
    if statsPanel then
        UpdateStatsPanel(statsPanel, "player")
    end
end

---------------------------------------------------------------------------
-- Get color for item level (tiered based on gear quality)
---------------------------------------------------------------------------
local function GetILvlColor(ilvl)
    -- Quality-based coloring (future-proof, like EllesmereUI)
    -- Average equipped ilvl in endgame is always epic-quality gear
    local r, g, b = C_Item.GetItemQualityColor(4)  -- 4 = Epic (purple)
    if r then
        return r, g, b
    end
    return 0.64, 0.21, 0.93  -- Fallback purple
end

---------------------------------------------------------------------------
-- Update Item Level Display: [Name] [ilvl] [Spec Class]
---------------------------------------------------------------------------
local function UpdateILvlDisplay()
    if not CharacterFrame or not CharacterFrame._guiILvlDisplay then return end

    local settings = GetSettings()
    if not settings.enabled then return end

    local displayFrame = CharacterFrame._guiILvlDisplay
    if not displayFrame.text then return end

    -- Get player info
    local name = UnitName("player") or "Unknown"
    local level = UnitLevel("player") or 0
    local overall, equipped = GetAverageItemLevel()
    local ilvlStr = string.format("%.0f", equipped)

    -- Get spec and class
    local specName = ""
    local className = ""
    local specIndex = ns.GetSpecialization()  -- nil-safe (Forever has no specs)
    if specIndex then
        local _, specNameLocal = ns.GetSpecializationInfo(specIndex)
        specName = specNameLocal or ""
    end
    local _, classNameLocal = UnitClass("player")
    if classNameLocal then
        -- Get localized class name
        local classInfo = C_CreatureInfo.GetClassInfo(select(3, UnitClass("player")))
        className = classInfo and classInfo.className or classNameLocal
    end

    -- Get class color
    local classColor = RAID_CLASS_COLORS[classNameLocal]
    local r, g, b = 1, 1, 1  -- Default white
    if classColor then
        r, g, b = classColor.r, classColor.g, classColor.b
    end

    -- Line 1: Character name with title (class colored)
    local pvpName = UnitPVPName("player") or name
    if pvpName ~= name and displayFrame.titleText then
        -- Title cleanup (UnitPVPName can be "Title Name" or "Name Title")
        local title = pvpName:gsub(name, ""):gsub("^%s*", ""):gsub("%s*$", "")
        
        displayFrame.text:SetText(name)
        displayFrame.titleText:SetText(title)
        displayFrame.titleText:Show()

        -- Position: Check if title is prefix or suffix
        if pvpName:find("^" .. name) then
            -- Suffix: Name Title
            -- If title starts with punctuation (e.g. ", Veteran" in German locale), use 0 gap
            local suffixGap = title:match("^[%p]") and 0 or 2
            displayFrame.text:ClearAllPoints()
            displayFrame.text:SetPoint("TOPLEFT", displayFrame, "TOPLEFT", 0, 0)
            displayFrame.titleText:ClearAllPoints()
            displayFrame.titleText:SetPoint("LEFT", displayFrame.text, "RIGHT", suffixGap, 0)
        else
            -- Prefix: Title Name
            displayFrame.titleText:ClearAllPoints()
            displayFrame.titleText:SetPoint("TOPLEFT", displayFrame, "TOPLEFT", 0, 0)
            displayFrame.text:ClearAllPoints()
            displayFrame.text:SetPoint("LEFT", displayFrame.titleText, "RIGHT", 2, 0)
        end
    else
        displayFrame.text:SetText(name)
        displayFrame.text:ClearAllPoints()
        displayFrame.text:SetPoint("TOPLEFT", displayFrame, "TOPLEFT", 0, 0)
        if displayFrame.titleText then displayFrame.titleText:Hide() end
    end
    displayFrame.text:SetTextColor(r, g, b, 1)

    -- Line 2: Level (white) + Spec/Class (class colored)
    if displayFrame.specText then
        local specLine = string.format("|cffffffff%d|r %s %s", level, specName, AbbreviateClassName(className))
        displayFrame.specText:SetText(specLine)
        displayFrame.specText:SetTextColor(r, g, b, 1)
        
        -- Always align with the left edge of the container
        displayFrame.specText:ClearAllPoints()
        displayFrame.specText:SetPoint("TOPLEFT", displayFrame, "TOPLEFT", 0, -18)
    end

    -- Update center ilvl display (above model) - shows equipped | overall
    local centerFrame = CharacterFrame._guiCenterILvl
    if centerFrame and centerFrame.text then
        local eR, eG, eB = GetILvlColor(equipped)
        local oR, oG, oB = GetILvlColor(overall)
        local equippedHex = string.format("%02x%02x%02x", math.floor(eR*255), math.floor(eG*255), math.floor(eB*255))
        local overallHex = string.format("%02x%02x%02x", math.floor(oR*255), math.floor(oG*255), math.floor(oB*255))
        
        centerFrame.text:SetText(string.format("|cff%s%.1f|r  |  |cff%s%.1f|r", equippedHex, equipped, overallHex, overall))

        -- M+ Score on separate smaller FontString below ilvl
        if centerFrame.mpScore then
            if C_ChallengeMode and C_ChallengeMode.GetOverallDungeonScore then
                local score = C_ChallengeMode.GetOverallDungeonScore()
                if score and score > 0 then
                    local scoreColor = C_ChallengeMode.GetDungeonScoreRarityColor
                        and C_ChallengeMode.GetDungeonScoreRarityColor(score)
                    local r, g, b = 1, 1, 1
                    if scoreColor then r, g, b = scoreColor.r, scoreColor.g, scoreColor.b end
                    local sHex = string.format("%02x%02x%02x", math.floor(r*255), math.floor(g*255), math.floor(b*255))
                    centerFrame.mpScore:SetText(string.format("M+ Score: |cff%s%d|r", sHex, score))
                    centerFrame.mpScore:Show()
                else
                    centerFrame.mpScore:Hide()
                end
            else
                centerFrame.mpScore:Hide()
            end
        end
    end
end

---------------------------------------------------------------------------
-- Debounce update functions
---------------------------------------------------------------------------
-- STATS UPDATE: High frequency, low cost (Text only)
ScheduleStatUpdate = function()
    if pendingStatUpdate then return end
    pendingStatUpdate = true

    C_Timer.After(0.2, function()
        pendingStatUpdate = false

        -- Update character frame text if visible
        if CharacterFrame and CharacterFrame:IsShown() and PaperDollFrame and PaperDollFrame:IsShown() then
            UpdateILvlDisplay()
            if statsPanel then
                -- Don't update/show stats panel if Equipment Manager is open
                local equipMgrOpen = PaperDollFrame.EquipmentManagerPane and PaperDollFrame.EquipmentManagerPane:IsShown()
                if not equipMgrOpen then
                    -- Defer to a fresh frame so UnitStat return values are never
                    -- tainted "secret numbers" (C_Timer.After alone doesn't clear taint
                    -- if the enclosing callback is already on a tainted call stack).
                    C_Timer.After(0, function()
                        UpdateStatsPanel(statsPanel, "player")
                    end)
                end
            end
        end

        -- Update inspect frame if visible (delegated)
        if ns.Inspect and ns.Inspect.UpdateInspectFrame then
            ns.Inspect.UpdateInspectFrame()
        end
    end)
end

-- Refresh stats panel when entering/leaving combat so the panel switches
-- Combat/M+ transitions: trigger stat refresh when entering/leaving combat or M+.
do
    local combatEventFrame = CreateFrame("Frame")
    combatEventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
    combatEventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
    combatEventFrame:RegisterEvent("CHALLENGE_MODE_START")
    combatEventFrame:RegisterEvent("CHALLENGE_MODE_COMPLETED")
    combatEventFrame:RegisterEvent("CHALLENGE_MODE_RESET")
    combatEventFrame:SetScript("OnEvent", function()
        ScheduleStatUpdate()
    end)
end


-- GEAR UPDATE: Low frequency, high cost (Frames, Textures, Overlays)
-- Note: Gear changes usually affect stats, so this triggers a stat update too.
local pendingGemRetry = false   -- Debounce for GET_ITEM_INFO_RECEIVED gem-icon retries
ScheduleGearUpdate = function()
    if pendingGearUpdate then return end
    pendingGearUpdate = true

    C_Timer.After(0.2, function()
        pendingGearUpdate = false

        if CharacterFrame and CharacterFrame:IsShown() and PaperDollFrame and PaperDollFrame:IsShown() then
            UpdateAllSlotOverlays("player", slotOverlays)
            -- Trigger stat update as gear changes affect stats
            ScheduleStatUpdate()
        end
    end)
end

-- Backwards compatibility / General catch-all
ScheduleUpdate = function()
    ScheduleGearUpdate()
end

---------------------------------------------------------------------------
-- Create floating Equipment Manager container (positioning only - skinning in skinning/character.lua)
---------------------------------------------------------------------------
local function CreateEquipMgrPopup()
    if equipMgrPopup then return equipMgrPopup end

    local function GetThemeColor() return ns.GetAccentColor() end

    local PANEL_WIDTH_EXTENSION = 55
    equipMgrPopup = CreateFrame("Frame", "GravityUI_EquipMgrPopup", UIParent, "BackdropTemplate")
    equipMgrPopup:SetSize(215, 430)
    equipMgrPopup:SetPoint("TOPLEFT", CharacterFrame, "TOPRIGHT", PANEL_WIDTH_EXTENSION + 10, 0)
    equipMgrPopup:SetFrameStrata("DIALOG")
    equipMgrPopup:EnableMouse(true)
    equipMgrPopup:SetMovable(true)
    equipMgrPopup:RegisterForDrag("LeftButton")
    equipMgrPopup:SetScript("OnDragStart", equipMgrPopup.StartMoving)
    equipMgrPopup:SetScript("OnDragStop", equipMgrPopup.StopMovingOrSizing)
    equipMgrPopup:Hide()

    -- GravityUI-style backdrop: dark panel + theme border
    local tr, tg, tb = GetThemeColor()
    equipMgrPopup:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    equipMgrPopup:SetBackdropColor(C.bg[1], C.bg[2], C.bg[3], 0.97)
    equipMgrPopup:SetBackdropBorderColor(tr, tg, tb, 0.7)

    -- Header gradient bar
    local headerBg = equipMgrPopup:CreateTexture(nil, "ARTWORK")
    headerBg:SetPoint("TOPLEFT",  equipMgrPopup, "TOPLEFT",  1, -1)
    headerBg:SetPoint("TOPRIGHT", equipMgrPopup, "TOPRIGHT", -1, -1)
    headerBg:SetHeight(28)
    headerBg:SetColorTexture(tr * 0.15, tg * 0.15, tb * 0.15, 1)
    equipMgrPopup.headerBg = headerBg

    -- Theme-color top accent line
    local topLine = equipMgrPopup:CreateTexture(nil, "OVERLAY")
    topLine:SetPoint("TOPLEFT",  equipMgrPopup, "TOPLEFT",  1, -1)
    topLine:SetPoint("TOPRIGHT", equipMgrPopup, "TOPRIGHT", -1, -1)
    topLine:SetHeight(2)
    topLine:SetColorTexture(tr, tg, tb, 1)

    -- Header separator line
    local sepLine = equipMgrPopup:CreateTexture(nil, "OVERLAY")
    sepLine:SetPoint("TOPLEFT",  equipMgrPopup, "TOPLEFT",  1, -29)
    sepLine:SetPoint("TOPRIGHT", equipMgrPopup, "TOPRIGHT", -1, -29)
    sepLine:SetHeight(1)
    sepLine:SetColorTexture(tr, tg, tb, 0.35)

    -- Title text
    local font = GetGlobalFont and GetGlobalFont() or "Fonts\\FRIZQT__.TTF"
    local title = equipMgrPopup:CreateFontString(nil, "OVERLAY")
    title:SetFont(font, 13, "OUTLINE")
    title:SetPoint("TOP", equipMgrPopup, "TOP", 0, -9)
    title:SetTextColor(tr, tg, tb, 1)
    title:SetText("Equipment Manager")
    equipMgrPopup.title = title

    -- Expose globally for skinning module
    _G.GravityUI_EquipMgrPopup = equipMgrPopup

    return equipMgrPopup
end

---------------------------------------------------------------------------
-- Skin EquipmentManagerPane set rows for GravityUI look
---------------------------------------------------------------------------
local equipMgrPaneSkinned = false

local function SkinEquipMgrPane(popup, pane)
    if equipMgrPaneSkinned then return end
    equipMgrPaneSkinned = true

    local function GetThemeColor() return ns.GetAccentColor() end

    -- Skin the "Equip" / "Save" tab buttons inside the pane
    local function SkinEquipMgrButtons()
        local tr, tg, tb = GetThemeColor()
        local font = GetGlobalFont and GetGlobalFont() or "Fonts\\FRIZQT__.TTF"
        -- Equip/Save tabs sit directly on the pane
        for _, child in ipairs({ pane:GetChildren() }) do
            if child and child.GetText then
                local txt = child:GetText()
                if txt == EQUIP_CONTAINER or txt == SAVE_CONTAINER
                   or txt == "Equip" or txt == "Save" then
                    if not child._guiSkinned then
                        child._guiSkinned = true
                        -- Suppress Blizzard textures
                        for j = 1, select("#", child:GetRegions()) do
                            local r = select(j, child:GetRegions())
                            if r and r:IsObjectType("Texture") then r:SetAlpha(0) end
                        end
                        -- Dark bg
                        local bg = child:CreateTexture(nil, "BACKGROUND")
                        bg:SetAllPoints(child)
                        bg:SetColorTexture(tr * 0.1, tg * 0.1, tb * 0.1, 1)
                        -- Hover
                        local hov = child:CreateTexture(nil, "HIGHLIGHT")
                        hov:SetAllPoints(child)
                        hov:SetColorTexture(tr, tg, tb, 0.18)
                        -- Border
                        local brd = CreateFrame("Frame", nil, child, "BackdropTemplate")
                        brd:SetAllPoints(child)
                        brd:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
                        brd:SetBackdropBorderColor(tr * 0.4, tg * 0.4, tb * 0.4, 0.6)
                        brd:SetFrameLevel(child:GetFrameLevel() + 1)
                        -- Label
                        if child:GetFontString() then
                            child:GetFontString():SetFont(font, 10, "OUTLINE")
                            child:GetFontString():SetTextColor(1, 1, 1, 0.8)
                        end
                    end
                end
            end
        end
    end

    -- Skin set rows in ScrollBox
    local function SkinRows()
        if not pane or not pane.ScrollBox then return end
        local tr, tg, tb = GetThemeColor()
        local font = GetGlobalFont and GetGlobalFont() or "Fonts\\FRIZQT__.TTF"

        pane.ScrollBox:ForEachFrame(function(row)
            if row and not row._guiSkinned then
                row._guiSkinned = true

                -- Suppress Blizzard highlight/checked textures
                for j = 1, select("#", row:GetRegions()) do
                    local region = select(j, row:GetRegions())
                    if region and region:IsObjectType("Texture") then
                        local atl = region:GetAtlas() or ""
                        if atl:find("highlight") or atl:find("checked") or atl:find("stripe") then
                            region:SetAlpha(0)
                        end
                    end
                end
                if row.GetHighlightTexture then
                    local ht = row:GetHighlightTexture()
                    if ht then ht:SetAlpha(0) end
                end
                if row.GetCheckedTexture then
                    local ct = row:GetCheckedTexture()
                    if ct then ct:SetAlpha(0) end
                end

                -- Hover tint
                local hoverTex = row:CreateTexture(nil, "HIGHLIGHT")
                hoverTex:SetAllPoints(row)
                hoverTex:SetColorTexture(tr, tg, tb, 0.12)

                -- Selected/active tint
                local selTex = row:CreateTexture(nil, "BACKGROUND")
                selTex:SetAllPoints(row)
                selTex:SetColorTexture(tr, tg, tb, 0.20)
                selTex:Hide()
                row._guiSelTex = selTex

                -- Style set name text
                local label = row.setName or row.Name or row.Label
                if label then
                    label:SetFont(font, 11, "")
                    label:SetTextColor(0.88, 0.88, 0.88, 1)
                end

                -- Hook checked state
                if row.SetChecked then
                    hooksecurefunc(row, "SetChecked", function(self, checked)
                        if self._guiSelTex then
                            self._guiSelTex:SetShown(checked and true or false)
                        end
                        local lbl = self.setName or self.Name or self.Label
                        if lbl then
                            if checked then
                                local tr2, tg2, tb2 = GetThemeColor()
                                lbl:SetTextColor(tr2, tg2, tb2, 1)
                            else
                                lbl:SetTextColor(0.88, 0.88, 0.88, 1)
                            end
                        end
                    end)
                end
            end
        end)
    end

    C_Timer.After(0.05, function()
        SkinEquipMgrButtons()
        SkinRows()
    end)
    if pane.ScrollBox then
        -- ScrollBox uses callback system, not HookScript
        if pane.ScrollBox.RegisterCallback then
            local _equipSkinPending = false
            pane.ScrollBox:RegisterCallback("OnUpdate", function()
                -- PERF: Debounced - only spawn one timer per scroll event, not one per frame
                if not _equipSkinPending then
                    _equipSkinPending = true
                    C_Timer.After(0, function() _equipSkinPending = false; SkinRows() end)
                end
            end, "GUIEquipSkin")

        end
    end
end

---------------------------------------------------------------------------
-- Create floating Titles container (positioning only - skinning in skinning/character.lua)
---------------------------------------------------------------------------
local function CreateTitlesPopup()
    if titlesPopup then return titlesPopup end

    local function GetThemeColor() return ns.GetAccentColor() end

    local PANEL_WIDTH_EXTENSION = 55
    titlesPopup = CreateFrame("Frame", "GravityUI_TitlesPopup", UIParent, "BackdropTemplate")
    titlesPopup:SetSize(215, 430)
    titlesPopup:SetPoint("TOPLEFT", CharacterFrame, "TOPRIGHT", PANEL_WIDTH_EXTENSION + 10, 0)
    titlesPopup:SetFrameStrata("DIALOG")
    titlesPopup:EnableMouse(true)
    titlesPopup:SetMovable(true)
    titlesPopup:RegisterForDrag("LeftButton")
    titlesPopup:SetScript("OnDragStart", titlesPopup.StartMoving)
    titlesPopup:SetScript("OnDragStop", titlesPopup.StopMovingOrSizing)
    titlesPopup:Hide()

    -- GravityUI-style backdrop: dark panel
    local tr, tg, tb = GetThemeColor()
    titlesPopup:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    titlesPopup:SetBackdropColor(C.bg[1], C.bg[2], C.bg[3], 0.97)
    titlesPopup:SetBackdropBorderColor(tr, tg, tb, 0.7)

    -- Header gradient bar
    local headerBg = titlesPopup:CreateTexture(nil, "ARTWORK")
    headerBg:SetPoint("TOPLEFT",  titlesPopup, "TOPLEFT",  1, -1)
    headerBg:SetPoint("TOPRIGHT", titlesPopup, "TOPRIGHT", -1, -1)
    headerBg:SetHeight(28)
    headerBg:SetColorTexture(tr * 0.15, tg * 0.15, tb * 0.15, 1)
    titlesPopup.headerBg = headerBg

    -- Theme-color top accent line
    local topLine = titlesPopup:CreateTexture(nil, "OVERLAY")
    topLine:SetPoint("TOPLEFT",  titlesPopup, "TOPLEFT",  1, -1)
    topLine:SetPoint("TOPRIGHT", titlesPopup, "TOPRIGHT", -1, -1)
    topLine:SetHeight(2)
    topLine:SetColorTexture(tr, tg, tb, 1)

    -- Header separator line
    local sepLine = titlesPopup:CreateTexture(nil, "OVERLAY")
    sepLine:SetPoint("TOPLEFT",  titlesPopup, "TOPLEFT",  1, -29)
    sepLine:SetPoint("TOPRIGHT", titlesPopup, "TOPRIGHT", -1, -29)
    sepLine:SetHeight(1)
    sepLine:SetColorTexture(tr, tg, tb, 0.35)

    -- Title text
    local font = GetGlobalFont and GetGlobalFont() or "Fonts\\FRIZQT__.TTF"
    local title = titlesPopup:CreateFontString(nil, "OVERLAY")
    title:SetFont(font, 13, "OUTLINE")
    title:SetPoint("TOP", titlesPopup, "TOP", 0, -9)
    title:SetTextColor(tr, tg, tb, 1)
    title:SetText("Titles")
    titlesPopup.title = title

    -- Expose globally for skinning module
    _G.GravityUI_TitlesPopup = titlesPopup

    return titlesPopup
end

---------------------------------------------------------------------------
-- Skin TitleManagerPane rows for GravityUI look
---------------------------------------------------------------------------
local titlesPaneSkinned = false

local function SkinTitleManagerPane(popup, pane)
    if titlesPaneSkinned then return end
    titlesPaneSkinned = true

    local function GetThemeColor() return ns.GetAccentColor() end

    -- Skin the ScrollBox rows via a delayed scan (rows are created lazily by Blizzard)
    local function SkinRows()
        if not pane or not pane.ScrollBox then return end
        local tr, tg, tb = GetThemeColor()
        local font = GetGlobalFont and GetGlobalFont() or "Fonts\\FRIZQT__.TTF"

        pane.ScrollBox:ForEachFrame(function(row)
            if row and not row._guiSkinned then
                row._guiSkinned = true

                -- Hide Blizzard's default highlight/checked textures
                for _, region in ipairs({ row:GetRegions() }) do
                    if region and region:IsObjectType("Texture") then
                        local name = region:GetAtlas() or ""
                        if name:find("highlight") or name:find("checked") or name:find("stripe") then
                            region:SetAlpha(0)
                        end
                    end
                end
                if row.GetHighlightTexture then
                    local ht = row:GetHighlightTexture()
                    if ht then ht:SetAlpha(0) end
                end
                if row.GetCheckedTexture then
                    local ct = row:GetCheckedTexture()
                    if ct then ct:SetAlpha(0) end
                end

                -- Custom hover tint
                local hoverTex = row:CreateTexture(nil, "HIGHLIGHT")
                hoverTex:SetAllPoints(row)
                hoverTex:SetColorTexture(tr, tg, tb, 0.12)

                -- Custom "active/selected" tint (shown when this title is equipped)
                local selTex = row:CreateTexture(nil, "BACKGROUND")
                selTex:SetAllPoints(row)
                selTex:SetColorTexture(tr, tg, tb, 0.20)
                selTex:Hide()
                row._guiSelTex = selTex

                -- Style the label text
                if row.titleName then
                    row.titleName:SetFont(font, 11, "")
                    row.titleName:SetTextColor(0.88, 0.88, 0.88, 1)
                elseif row.Label then
                    row.Label:SetFont(font, 11, "")
                    row.Label:SetTextColor(0.88, 0.88, 0.88, 1)
                end

                -- Hook for selected state
                if row.SetChecked then
                    hooksecurefunc(row, "SetChecked", function(self, checked)
                        if self._guiSelTex then
                            self._guiSelTex:SetShown(checked and true or false)
                        end
                        local label = self.titleName or self.Label
                        if label then
                            if checked then
                                local tr2, tg2, tb2 = GetThemeColor()
                                label:SetTextColor(tr2, tg2, tb2, 1)
                            else
                                label:SetTextColor(0.88, 0.88, 0.88, 1)
                            end
                        end
                    end)
                end
            end
        end)
    end

    -- Run once immediately + hook scrolling to catch newly visible rows
    C_Timer.After(0.05, SkinRows)
    if pane.ScrollBox then
        -- ScrollBox uses callback system, not HookScript
        if pane.ScrollBox.RegisterCallback then
            local _titleSkinPending = false
            pane.ScrollBox:RegisterCallback("OnUpdate", function()
                -- PERF: Debounced - only spawn one timer per scroll event, not one per frame
                if not _titleSkinPending then
                    _titleSkinPending = true
                    C_Timer.After(0, function() _titleSkinPending = false; SkinRows() end)
                end
            end, "GUITitlesSkin")

        end
    end
end


---------------------------------------------------------------------------
-- Hook character frame
---------------------------------------------------------------------------
local characterFrameHooked = false  -- Prevent duplicate hook registration
-- _updateBottomTabs / _resetSidebarToStats are declared at the top of the file
local RegisterStatEvents, UnregisterStatEvents  -- Forward ref: defined after eventFrame

local function HookCharacterFrame()
    if not CharacterFrame then return end
    if characterFrameHooked then return end
    characterFrameHooked = true

    -- Initialize when character frame first shows
    CharacterFrame:HookScript("OnShow", function()
        -- Apply structural layout synchronously to prevent 1-frame flash of unstyled content
        local selectedTab = PanelTemplates_GetSelectedTab(CharacterFrame) or 1
        if selectedTab == 1 then
            ApplyCharacterPaneLayout()
            InitializeCharacterOverlays()
        end

        -- Delay check to allow tab frames to initialize their visibility for updating dynamic data
        C_Timer.After(0.01, function()
            -- Check if we are on the first tab (Character Tab)
            -- checking PaperDollFrame:IsShown() can be unreliable on first show
            local selectedTabDelayed = PanelTemplates_GetSelectedTab(CharacterFrame) or 1
            local isCharacterTab = (selectedTabDelayed == 1)
            
            if isCharacterTab then
                -- Character tab is active - data update
                ScheduleGearUpdate() -- Full update on show
                
                -- FORCE APPLY SCALE: Ensure scale is set even if ApplyCharacterPaneLayout returned early
                local settings = GetSettings()
                if settings and settings.enabled then
                    local BASE_SCALE = 1.30
                    local scaleMultiplier = settings.panelScale or 1.0
                    CharacterFrame:SetScale(BASE_SCALE * scaleMultiplier)
                end
            else
                -- Opening Currency/Reputation directly via hotkey - hide custom elements and reset scale
                -- Only hide our customBg if skinning module isn't handling it
                if not IsSkinningHandlingBackground() and customBg then
                    customBg:Hide()
                end
                if statsPanel then statsPanel:Hide() end
                for _, overlay in pairs(slotOverlays) do
                    if overlay then overlay:Hide() end
                end
                if equipMgrPopup then equipMgrPopup:Hide() end
                if CharacterFrame._guiILvlDisplay then CharacterFrame._guiILvlDisplay:Hide() end
                if CharacterFrame._guiCenterILvl then CharacterFrame._guiCenterILvl:Hide() end
                CharacterFrame:SetScale(1.0)
            end
        end)
    end)

    CharacterFrame:HookScript("OnHide", function()
        -- Reset layout flag so repositioning runs on next show
        layoutApplied = false

        -- Cleanup tooltips
        GameTooltip:Hide()

        -- Hide floating Equipment Manager popup and restore pane to original parent
        if equipMgrPopup then
            equipMgrPopup:Hide()
        end

        local equipPane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
        if equipPane and equipPane._guiOriginalParent then
            equipPane:SetParent(equipPane._guiOriginalParent)
        end

        -- Hide floating Titles popup and restore pane to original parent
        if titlesPopup then
            titlesPopup:Hide()
        end

        local titlesPane = PaperDollFrame and PaperDollFrame.TitleManagerPane
        if titlesPane and titlesPane._guiOriginalParent then
            titlesPane:SetParent(titlesPane._guiOriginalParent)
        end

        -- Unregister high-frequency stat events when panel is closed
        UnregisterStatEvents()
    end)

    -- Register high-frequency stat events ONLY while the panel is open.
    -- This prevents CPU waste from dispatching UNIT_STATS/COMBAT_RATING_UPDATE
    -- (hundreds/sec in combat) when nobody is looking at the stats panel.
    CharacterFrame:HookScript("OnShow", function()
        RegisterStatEvents()
        -- Refresh values once on open in case events were missed while closed
        if statsPanelBuilt then
            C_Timer.After(0, function()
                UpdateStatValues()
            end)
        end
    end)

    -- Keep Blizzard's stats pane hidden (we use custom stats panel)
    -- (Blizzard re-shows it when clicking "Character Stats" button)
    if CharacterStatsPane then
        hooksecurefunc(CharacterStatsPane, "Show", function()
            local settings = GetSettings()
            if settings.enabled then
                CharacterStatsPane:Hide()
            end
        end)
    end

    -- Equipment Manager tab: Reparent to floating popup (Blizzard native appearance)
    if PaperDollSidebarTab3 and not PaperDollSidebarTab3._guiHooked then
        PaperDollSidebarTab3:HookScript("OnClick", function()
            local settings = GetSettings()
            if not settings.enabled then return end

            -- Hide Titles popup first (they share same position)
            if titlesPopup then
                titlesPopup:Hide()
            end
            local titlesPane = PaperDollFrame and PaperDollFrame.TitleManagerPane
            if titlesPane and titlesPane._guiOriginalParent then
                titlesPane:SetParent(titlesPane._guiOriginalParent)
            end

            -- Create floating container if needed
            local popup = CreateEquipMgrPopup()

            -- Reparent Equipment Manager pane to floating popup
            local pane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
            if pane then
                -- Store original parent for restoration
                if not pane._guiOriginalParent then
                    pane._guiOriginalParent = pane:GetParent()
                end

                -- Reparent to floating popup (Blizzard appearance preserved)
                pane:SetParent(popup)
                pane:ClearAllPoints()
                pane:SetPoint("TOPLEFT", popup, "TOPLEFT", 5, -30)  -- Below title
                pane:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -5, 5)
                pane:Show()

                -- CRITICAL: ScrollBox has independent anchors - must reposition it too
                if pane.ScrollBox then
                    pane.ScrollBox:ClearAllPoints()
                    pane.ScrollBox:SetPoint("TOPLEFT", pane, "TOPLEFT", 5, -35)  -- Below buttons
                    pane.ScrollBox:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -25, 5)  -- Extra right margin to hide scrollbar area
                end

                popup:Show()

                -- Apply GravityUI row skinning
                SkinEquipMgrPane(popup, pane)

                -- Trigger skinning module to apply styles (if enabled)
                local skinningAPI = _G.CharacterFrameSkinning_GravityUI
                if skinningAPI and skinningAPI.SkinEquipmentManager then
                    skinningAPI.SkinEquipmentManager()
                end
            end

            -- Keep stats panel visible so user can see stats while managing gear
        end)
        PaperDollSidebarTab3._guiHooked = true
    end

    -- Titles tab (Tab2): Reparent to floating popup
    if PaperDollSidebarTab2 and not PaperDollSidebarTab2._guiHooked then
        PaperDollSidebarTab2:HookScript("OnClick", function()
            local settings = GetSettings()
            if not settings.enabled then return end

            -- Hide Equipment Manager popup first (they share same position)
            if equipMgrPopup then
                equipMgrPopup:Hide()
            end
            local equipPane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
            if equipPane and equipPane._guiOriginalParent then
                equipPane:SetParent(equipPane._guiOriginalParent)
            end

            -- Create floating container if needed
            local popup = CreateTitlesPopup()

            -- Reparent Title Manager pane to floating popup
            local pane = PaperDollFrame and PaperDollFrame.TitleManagerPane
            if pane then
                -- Store original parent for restoration
                if not pane._guiOriginalParent then
                    pane._guiOriginalParent = pane:GetParent()
                end

                -- Reparent to floating popup
                pane:SetParent(popup)
                pane:ClearAllPoints()
                pane:SetPoint("TOPLEFT", popup, "TOPLEFT", 5, -30)  -- Below title
                pane:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -5, 5)
                pane:Show()

                -- ScrollBox has independent anchors - must reposition it too
                if pane.ScrollBox then
                    pane.ScrollBox:ClearAllPoints()
                    pane.ScrollBox:SetPoint("TOPLEFT", pane, "TOPLEFT", 5, -5)
                    pane.ScrollBox:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -25, 5)
                end

                popup:Show()

                -- Apply GravityUI row skinning
                SkinTitleManagerPane(popup, pane)

                -- Trigger skinning module to apply styles (if enabled)
                local skinningAPI = _G.CharacterFrameSkinning_GravityUI
                if skinningAPI and skinningAPI.SkinTitleManager then
                    skinningAPI.SkinTitleManager()
                end
            end
        end)
        PaperDollSidebarTab2._guiHooked = true
    end

    -- Ensure Equipment Manager popups appear above custom layout
    if GearManagerPopupFrame then
        GearManagerPopupFrame:SetFrameStrata("DIALOG")
        if GearManagerPopupFrame.IconSelector then
            GearManagerPopupFrame.IconSelector:SetFrameStrata("FULLSCREEN")
        end

        -- Reposition icon selector popup next to our floating popup
        hooksecurefunc(GearManagerPopupFrame, "Show", function(self)
            if equipMgrPopup and equipMgrPopup:IsShown() then
                self:ClearAllPoints()
                self:SetPoint("TOPLEFT", equipMgrPopup, "TOPRIGHT", 5, 0)
            end
        end)
    end

    -- Character Stats tab (Tab1): Show stats panel and restore Equipment Manager/Titles
    if PaperDollSidebarTab1 then
        PaperDollSidebarTab1:HookScript("OnClick", function()
            local settings = GetSettings()

            -- Hide Equipment Manager popup and restore pane to original parent
            if equipMgrPopup then
                equipMgrPopup:Hide()
            end

            local equipPane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
            if equipPane and equipPane._guiOriginalParent then
                equipPane:SetParent(equipPane._guiOriginalParent)
            end

            -- Hide Titles popup and restore pane to original parent
            if titlesPopup then
                titlesPopup:Hide()
            end

            local titlesPane = PaperDollFrame and PaperDollFrame.TitleManagerPane
            if titlesPane and titlesPane._guiOriginalParent then
                titlesPane:SetParent(titlesPane._guiOriginalParent)
            end

            -- Show stats panel
            if settings.enabled then
                if statsPanel then statsPanel:Show() end
            end
        end)
    end

    -- TAB SWITCHING: Hide custom elements when switching to other tabs
    -- This prevents stats panel/overlays from showing over Reputation/Currency

    -- Helper to adjust tab and close button positions for Reputation/Currency tabs
    local function AdjustForNonCharacterTab()
        -- Move tabs up 50 pixels: -48 → +2
        if CharacterFrameTab1 then
            CharacterFrameTab1:ClearAllPoints()
            CharacterFrameTab1:SetPoint("TOPLEFT", CharacterFrame, "BOTTOMLEFT", 11, 2)
        end
        -- Move close button left 55 pixels: 52 → -3
        if CharacterFrame.CloseButton then
            CharacterFrame.CloseButton:ClearAllPoints()
            CharacterFrame.CloseButton:SetPoint("TOPRIGHT", CharacterFrame, "TOPRIGHT", -3, -5)
        end
    end

    local function RestoreCharacterTabPositions()
        -- Restore original tab position
        if CharacterFrameTab1 then
            CharacterFrameTab1:ClearAllPoints()
            CharacterFrameTab1:SetPoint("TOPLEFT", CharacterFrame, "BOTTOMLEFT", 11, -48)
        end
        -- Restore original close button position
        if CharacterFrame.CloseButton then
            CharacterFrame.CloseButton:ClearAllPoints()
            CharacterFrame.CloseButton:SetPoint("TOPRIGHT", CharacterFrame, "TOPRIGHT", 52, -5)
        end
    end

    -- Helper to hide all custom elements (when leaving Character tab)
    local function HideCustomElements()
        if statsPanel then statsPanel:Hide() end
        for _, overlay in pairs(slotOverlays) do
            if overlay then overlay:Hide() end
        end

        -- Close both floating popups and restore panes to original parents
        if equipMgrPopup then equipMgrPopup:Hide() end
        local equipPane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
        if equipPane and equipPane._guiOriginalParent then
            equipPane:SetParent(equipPane._guiOriginalParent)
        end

        if titlesPopup then titlesPopup:Hide() end
        local titlesPane = PaperDollFrame and PaperDollFrame.TitleManagerPane
        if titlesPane and titlesPane._guiOriginalParent then
            titlesPane:SetParent(titlesPane._guiOriginalParent)
        end

        -- Reset sidebar visuals to Stats (Tab1) without triggering Blizzard's click
        if _resetSidebarToStats then _resetSidebarToStats() end

        -- Hide ilvl display, center ilvl, and settings button on non-Character tabs
        if CharacterFrame._guiILvlDisplay then CharacterFrame._guiILvlDisplay:Hide() end
        if CharacterFrame._guiCenterILvl then CharacterFrame._guiCenterILvl:Hide() end


        -- Handle background and decorations based on skinning state
        if IsSkinningHandlingBackground() then
            -- Skinning module handles background - tell it to use non-extended size
            local skinningAPI = _G.CharacterFrameSkinning_GravityUI
            if skinningAPI and skinningAPI.SetExtended then
                skinningAPI.SetExtended(false)
            end
            -- Skinning hides Blizzard decorations - don't show them
        else
            -- No skinning - hide our background and show Blizzard decorations
            if customBg then customBg:Hide() end
            if CharacterFramePortrait then CharacterFramePortrait:Show() end
            if CharacterFrame.Background then CharacterFrame.Background:Show() end
            if CharacterFrame.NineSlice then CharacterFrame.NineSlice:Show() end
            if CharacterFrameBg then CharacterFrameBg:Show() end
        end

        -- Reset scale to prevent ghosting on non-Character tabs
        CharacterFrame:SetScale(1.0)
        -- Adjust tab and close button positions for Rep/Currency tabs
        AdjustForNonCharacterTab()
        -- Update bottom tab underline to reflect newly-selected tab
        if _updateBottomTabs then C_Timer.After(0, _updateBottomTabs) end
    end

    -- Hide when Reputation tab opens
    if ReputationFrame then
        ReputationFrame:HookScript("OnShow", HideCustomElements)
    end

    -- Hide when Currency tab opens
    if TokenFrame then
        TokenFrame:HookScript("OnShow", HideCustomElements)
    end

    -- Show when Character tab (PaperDollFrame) opens
    if PaperDollFrame then
        PaperDollFrame:HookScript("OnShow", function()
            local settings = GetSettings()
            if settings.enabled then
                -- Restore tab and close button positions for Character tab
                RestoreCharacterTabPositions()
                -- Restore panel scale (base 1.30 × user multiplier)
                local BASE_SCALE = 1.30
                local scaleMultiplier = settings.panelScale or 1.0
                CharacterFrame:SetScale(BASE_SCALE * scaleMultiplier)
				
				-- Ensure layout is applied (creates statsPanel if needed)
                -- This handles the case where Currency/Rep tab was opened first
                if not layoutApplied then
                    ApplyCharacterPaneLayout()
                    InitializeCharacterOverlays()
                end

                -- Handle background based on skinning state
                if IsSkinningHandlingBackground() then
                    -- Skinning module handles background - extend for stats panel
                    local skinningAPI = _G.CharacterFrameSkinning_GravityUI
                    if skinningAPI and skinningAPI.SetExtended then
                        skinningAPI.SetExtended(true)
                    end
                    -- Skinning already hides decorations
                else
                    -- No skinning - show our background and hide decorations ourselves
                    if customBg then customBg:Show() end
                    if CharacterFramePortrait then CharacterFramePortrait:Hide() end
                    if CharacterFrame.Background then CharacterFrame.Background:Hide() end
                    if CharacterFrame.NineSlice then CharacterFrame.NineSlice:Hide() end
                    if CharacterFrameBg then CharacterFrameBg:Hide() end
                end

                -- Always hide Blizzard stats pane (we have our own)
                if CharacterStatsPane then CharacterStatsPane:Hide() end
                if statsPanel then statsPanel:Show() end
                for _, overlay in pairs(slotOverlays) do
                    if overlay then overlay:Show() end
                end
                -- Show ilvl display, center ilvl, and settings button on Character tab
                if CharacterFrame._guiILvlDisplay then CharacterFrame._guiILvlDisplay:Show() end
                if CharacterFrame._guiCenterILvl then CharacterFrame._guiCenterILvl:Show() end
                
                ScheduleGearUpdate()
                
                -- Refresh equipment slot borders (may be reset by Blizzard on reopen)
                if #allEquipmentSlots > 0 and UpdateEquipmentSlotBorder then
                    C_Timer.After(0.05, function()
                        for _, slot in ipairs(allEquipmentSlots) do
                            UpdateEquipmentSlotBorder(slot)
                        end
                    end)
                end
                -- Ensure stats panel shows (may not exist yet on first load due to delayed creation)
                -- Guard: user may have switched to Reputation/Currency before the timer fires
                C_Timer.After(0.15, function()
                    if PaperDollFrame and PaperDollFrame:IsShown()
                        and (PanelTemplates_GetSelectedTab(CharacterFrame) or 1) == 1 then
                        if statsPanel then
                            statsPanel:Show()
                        end
                    end
                end)
                -- Restore Blizzard's sidebar to Stats (Tab1) so content panes are correct
                C_Timer.After(0.05, function()
                    if PaperDollFrame and PaperDollFrame:IsShown()
                        and (PanelTemplates_GetSelectedTab(CharacterFrame) or 1) == 1 then
                        if PaperDollSidebarTab1 then
                            PaperDollSidebarTab1:Click()
                        end
                    end
                end)
            end
        end)
    end


end

---------------------------------------------------------------------------
-- Event frame for initialization
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
eventFrame:RegisterEvent("UPDATE_INVENTORY_DURABILITY")
eventFrame:RegisterEvent("SOCKET_INFO_UPDATE")
eventFrame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")  -- Refresh stat cache after combat ends
eventFrame:RegisterEvent("INSPECT_READY")
eventFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
-- Enchant events
pcall(function() eventFrame:RegisterEvent("ENCHANT_SPELL_SELECTED") end)
pcall(function() eventFrame:RegisterEvent("ENCHANT_SPELL_COMPLETED") end)
eventFrame:RegisterEvent("CURRENT_SPELL_CAST_CHANGED")
pcall(function() eventFrame:RegisterEvent("ITEM_INTERACTION_CLOSE") end)

-- High-frequency stat events: only registered while the Character Panel is open.
-- UNIT_STATS, COMBAT_RATING_UPDATE etc. fire hundreds of times/sec in combat;
-- dispatching them when the panel is closed wastes CPU (EllesmereUI pattern).
local _STAT_EVENTS = {
    "UNIT_STATS", "COMBAT_RATING_UPDATE", "UNIT_SPELL_HASTE",
    "MASTERY_UPDATE", "SPELL_POWER_CHANGED",
}
local statsEventFrame = CreateFrame("Frame")
statsEventFrame:SetScript("OnEvent", function(_, _, unit)
    if unit and unit ~= "player" then return end
    ScheduleStatUpdate()
end)
-- Assign to forward-declared locals (declared before HookCharacterFrame)
RegisterStatEvents = function()
    for _, ev in ipairs(_STAT_EVENTS) do statsEventFrame:RegisterEvent(ev) end
    statsEventFrame:RegisterUnitEvent("UNIT_AURA", "player")
end
UnregisterStatEvents = function()
    statsEventFrame:UnregisterAllEvents()
end

---------------------------------------------------------------------------
-- Enchant slot filter
-- START:  ENCHANT_SPELL_SELECTED → ApplyEnchantDim immediately
-- STOP:   CURRENT_SPELL_CAST_CHANGED=true → ClearEnchantDim (ESC / cancel)
--         ENCHANT_SPELL_COMPLETED / ITEM_INTERACTION_CLOSE engine event → ClearEnchantDim
-- NOTE:   CSCC=true fires on cancel/ESC; CSCC=false fires before SELECTED (ignored)
---------------------------------------------------------------------------
local enchantDimActive = false


local ENCHANT_DIM_ALPHA = 0.15
local CHAR_SLOT_NAMES   = {
    "CharacterHeadSlot","CharacterNeckSlot","CharacterShoulderSlot","CharacterBackSlot",
    "CharacterChestSlot","CharacterShirtSlot","CharacterTabardSlot","CharacterWristSlot",
    "CharacterHandsSlot","CharacterWaistSlot","CharacterLegsSlot","CharacterFeetSlot",
    "CharacterFinger0Slot","CharacterFinger1Slot","CharacterTrinket0Slot","CharacterTrinket1Slot",
    "CharacterMainHandSlot","CharacterSecondaryHandSlot",
}
local ENCHANT_SLOT_KEYWORDS = {
    -- Head
    Helm       = {"CharacterHeadSlot"},
    Head       = {"CharacterHeadSlot"},
    -- Neck
    Neck       = {"CharacterNeckSlot"},
    Necklace   = {"CharacterNeckSlot"},
    -- Shoulders
    Shoulder   = {"CharacterShoulderSlot"},
    Shoulders  = {"CharacterShoulderSlot"},
    -- Back / Cloak
    Cloak      = {"CharacterBackSlot"},
    Back       = {"CharacterBackSlot"},
    -- Chest
    Chest      = {"CharacterChestSlot"},
    -- Wrist
    Bracer     = {"CharacterWristSlot"},
    Wrist      = {"CharacterWristSlot"},
    Bracers    = {"CharacterWristSlot"},
    -- Hands
    Gloves     = {"CharacterHandsSlot"},
    Glove      = {"CharacterHandsSlot"},
    Hands      = {"CharacterHandsSlot"},
    -- Waist
    Belt       = {"CharacterWaistSlot"},
    Waist      = {"CharacterWaistSlot"},
    -- Legs
    Legs       = {"CharacterLegsSlot"},
    Leg        = {"CharacterLegsSlot"},
    -- Feet / Boots
    Boots      = {"CharacterFeetSlot"},
    Boot       = {"CharacterFeetSlot"},
    Feet       = {"CharacterFeetSlot"},
    -- Rings
    Ring       = {"CharacterFinger0Slot", "CharacterFinger1Slot"},
    Finger     = {"CharacterFinger0Slot", "CharacterFinger1Slot"},
    -- Weapons intentionally omitted: permanent enchants, oils, whetstones and
    -- runeforging all target weapon slots. Dimming is skipped for these entirely.
}

-- Capture the last bag item used (for enchant item name → slot detection)
-- In TWW, C_Container.UseContainerItem is called directly (new bag system)
local _enchantLastItemID = nil
pcall(function()
    -- Primary: TWW new bag system
    hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot)
        local id = C_Container.GetContainerItemID(bag, slot)
        if id then _enchantLastItemID = id end
    end)
end)
pcall(function()
    -- Fallback: old global shim (might not fire in TWW but harmless to hook)
    hooksecurefunc("UseContainerItem", function(bag, slot)
        local id = (C_Container and C_Container.GetContainerItemID(bag, slot))
                or (GetContainerItemID and GetContainerItemID(bag, slot))
        if id then _enchantLastItemID = id end
    end)
end)

local function GetCompatibleSlotsFromItem(itemID)
    if not itemID then
        -- No bag item used (e.g. DK Runeforging, oils, whetstones).
        -- Don't dim for weapon-slot interactions.
        return nil
    end
    local itemName = C_Item.GetItemInfo(itemID)
    if not itemName then return nil end

    -- Standard enchant scrolls: "Enchant Keyword - Description"
    local keyword = itemName:match("^Enchant (%a+)")
    if keyword then
        for k, slots in pairs(ENCHANT_SLOT_KEYWORDS) do
            if keyword == k then return slots end
        end
    end

    -- Leg-specific enchants (non-standard naming):
    --   "X Armor Kit"     → legs
    --   "X Spellthread"   → legs
    if itemName:find("Armor Kit", 1, true) or itemName:find("Spellthread", 1, true) then
        return {"CharacterLegsSlot"}
    end

    return nil
end

local function ClearEnchantDim()
    if not enchantDimActive then return end
    enchantDimActive = false
    _enchantLastItemID = nil  -- prevent stale item from affecting next enchant session
    for _, name in ipairs(CHAR_SLOT_NAMES) do
        local s = _G[name]
        if s then s:SetAlpha(1.0) end
    end
end

local function ApplyEnchantDim()
    if enchantDimActive then return end

    local compatSlots = GetCompatibleSlotsFromItem(_enchantLastItemID)
    -- No slot mapping found (oils, whetstones, runeforging, unknown items):
    -- skip dimming entirely to avoid wrongly dimming all slots.
    if not compatSlots then return end

    enchantDimActive = true

    -- Safety timer: guarantee dim clears after 60s even if all cancel signals are missed
    C_Timer.After(60, function()
        if enchantDimActive then ClearEnchantDim() end
    end)

    local compatMap = {}
    for _, n in ipairs(compatSlots) do compatMap[n] = true end

    for _, name in ipairs(CHAR_SLOT_NAMES) do
        local s = _G[name]
        if s then
            s:SetAlpha(compatMap[name] and 1.0 or ENCHANT_DIM_ALPHA)
        end
    end
end

-- EventRegistry backup for ENCHANT_SPELL_SELECTED (fires on click, player-local)
local _enchantEvtOwner = {}
EventRegistry:RegisterCallback("ENCHANT_SPELL_SELECTED", function()
    ApplyEnchantDim()
end, _enchantEvtOwner)

eventFrame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        -- Note: Blizzard_InspectUI is now hooked by gui_inspect.lua
        if arg1 == "Blizzard_CharacterFrame" then
            C_Timer.After(0.1, function()
                HookCharacterFrame()
            end)
        end
    -- GEAR UPDATES (And subsequently stats)
    elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "UPDATE_INVENTORY_DURABILITY" or
           event == "SOCKET_INFO_UPDATE" then
        ScheduleGearUpdate()
        -- Refresh stat cache when gear changes so combat-opens show updated values
        C_Timer.After(0.3, function()
            if not InCombatLockdown() then
                WarmStatCache()
            end
        end)

    -- SPEC CHANGE: rebuild stats layout + update gear
    elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
        RebuildStatsPanel()
        ScheduleGearUpdate()
        -- Refresh stat cache for new spec
        C_Timer.After(0.5, function()
            if not InCombatLockdown() then
                WarmStatCache()
            end
        end)
        
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Delayed init check
        C_Timer.After(0.5, function()
            if CharacterFrame then
                HookCharacterFrame()
            end
        end)
        -- Pre-populate stat cache so combat-opens show real values
        C_Timer.After(1.0, function()
            if not InCombatLockdown() then
                WarmStatCache()
            end
        end)
        
    elseif event == "INSPECT_READY" then
        ScheduleGearUpdate()

    elseif event == "PLAYER_REGEN_ENABLED" then
        -- Combat ended: refresh stat cache so next combat-open shows fresh values
        C_Timer.After(0.2, function()
            WarmStatCache()
            -- Also refresh visible stats if panel is open
            if CharacterFrame and CharacterFrame:IsShown() and statsPanelBuilt then
                UpdateStatValues()
            end
        end)

    elseif event == "GET_ITEM_INFO_RECEIVED" then
        -- C_Item.GetItemInfo is async: gem icons are nil on first frame open if the
        -- item isn't cached yet. This event fires when the server returns item data.
        -- We schedule a single gear update to re-draw gem icons with the now-cached data.
        -- A separate debounce flag (pendingGemRetry) prevents flooding during mass-load.
        if CharacterFrame and CharacterFrame:IsShown() and PaperDollFrame and PaperDollFrame:IsShown() then
            if not pendingGemRetry then
                pendingGemRetry = true
                C_Timer.After(0.3, function()
                    pendingGemRetry = false
                    if CharacterFrame and CharacterFrame:IsShown() and PaperDollFrame and PaperDollFrame:IsShown() then
                        UpdateAllSlotOverlays("player", slotOverlays)
                    end
                end)
            end
        end

    elseif event == "ENCHANT_SPELL_SELECTED" then
        -- Fires when enchant scroll is clicked → apply dim immediately
        ApplyEnchantDim()

    elseif event == "ENCHANT_SPELL_COMPLETED" then
        -- Enchant successfully applied to a slot
        ClearEnchantDim()

    elseif event == "ITEM_INTERACTION_CLOSE" then
        -- Runeforging frame closed (cancel or success fallback)
        ClearEnchantDim()

    elseif event == "CURRENT_SPELL_CAST_CHANGED" then
        -- arg1=true fires on ESC / right-click cancel (confirmed via debug)
        -- arg1=false fires BEFORE SELECTED during click init → ignore
        if arg1 and enchantDimActive then
            ClearEnchantDim()
        end
    end
end)

---------------------------------------------------------------------------
-- Module API (Public interface for GravityUI)
---------------------------------------------------------------------------
Character.RefreshCharacterPane = function()
    ScheduleUpdate()
end

Character.RefreshAllFonts = RefreshCharacterPanelFonts

Character.RefreshBackground = function()
    -- Only refresh if layout is already applied (meaning frame is shown)
    if CharacterFrame and CharacterFrame:IsShown() then
        CreateCustomBackground()
    end
end

Character.GetSettings = GetSettings

-- Make functions available to other modules
ns.Character = Character

