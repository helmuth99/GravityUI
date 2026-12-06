-------------------------------------------------------------------------------
-- GravityUI - Bags: item data
-- One record per (bag, slot), refilled on every scan (tables are reused, no
-- garbage per update). Static item facts (class, equip slot, bind type,
-- stack size, sell price) are memoized per link; item level per link too.
--
-- Junk = poor quality with a sell value, or marked by hand (account-wide by
-- item ID); grey items can be "unmarked" as well.
-- Upgrade arrow: Pawn's answer when Pawn is loaded, otherwise a careful item
-- level check against the equipped item(s) of the same slot (armor of the
-- class' armor type only, weapons only against the same weapon type).
-------------------------------------------------------------------------------
local _, GUI = ...
local B = GUI:GetModule("Bags")
if not B then return end

local Safe, G_ = B.Safe, B.Global
local pcall, type, tonumber, ipairs, wipe = pcall, type, tonumber, ipairs, wipe

local D = {}
B.Data = D

local static = {}        -- link -> facts
local staticCount = 0
local ilvlCache = {}     -- link -> item level
local waiting = {}       -- itemID -> true while GetItemInfo has no data
local records = {}       -- bag -> slot -> record
local loc                -- reused ItemLocation

local CLASS = (Enum and Enum.ItemClass) or {}
local C_WEAPON = CLASS.Weapon or 2
local C_ARMOR = CLASS.Armor or 4
local C_PROFESSION = CLASS.Profession or 19
local BIND_EQUIP = (Enum and Enum.ItemBind and Enum.ItemBind.OnEquip) or 2
local BIND_USE = (Enum and Enum.ItemBind and Enum.ItemBind.OnUse) or 3

local NON_EQUIP = { [""] = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_BAG = true, INVTYPE_QUIVER = true,
                    INVTYPE_AMMO = true, INVTYPE_TABARD = true, INVTYPE_BODY = true }

local function Location(bag, slot)
    if not loc then
        if not (ItemLocation and ItemLocation.CreateFromBagAndSlot) then return nil end
        loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
        return loc
    end
    if loc.SetBagAndSlot then
        loc:SetBagAndSlot(bag, slot)
    else
        loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
    end
    return loc
end
D.Location = Location

-- GET_ITEM_INFO_RECEIVED: true when a scan waited for this item
function D:Waiting(itemID)
    if itemID and waiting[itemID] then
        waiting[itemID] = nil
        return true
    end
    return false
end

function D:InvalidateGear()
    self.equipped = nil
end

-------------------------------------------------------------------------------
-- Static facts per link
-------------------------------------------------------------------------------
function D:Static(link, itemID)
    local key = link or itemID
    if not key then return nil end
    local s = static[key]
    if s and s.complete then return s end
    if not s then
        if staticCount > 3000 then wipe(static) staticCount = 0 wipe(ilvlCache) end
        s = {}
        static[key] = s
        staticCount = staticCount + 1
        local ok, id, _, _, equipLoc, _, classID, subclassID = pcall(C_Item.GetItemInfoInstant, key)
        if ok then
            s.itemID, s.equipLoc, s.classID, s.subclassID = id or itemID, equipLoc or "", classID, subclassID
        else
            s.itemID, s.equipLoc = itemID, ""
        end
        s.isGear = (s.classID == C_WEAPON or s.classID == C_ARMOR or s.classID == C_PROFESSION)
            and not NON_EQUIP[s.equipLoc]
    end
    local ok, name, _, quality, _, minLevel, _, _, maxStack, _, _, sellPrice, _, _, bindType, expansion = pcall(C_Item.GetItemInfo, key)
    if ok and name then
        s.name = name
        s.lname = name:lower()
        s.quality = quality
        s.minLevel = minLevel
        s.maxStack = maxStack or 1
        s.sellPrice = sellPrice or 0
        s.bindType = bindType
        s.expansion = expansion
        s.complete = true
    elseif s.itemID then
        waiting[s.itemID] = true
    end
    return s
end

-- item level of gear in a container slot (memo per link once the item is cached)
function D:ItemLevel(bag, slot, link, complete)
    local v = link and ilvlCache[link]
    if v then return v end
    local l = Location(bag, slot)
    local ok, lvl = false, nil
    if l and C_Item.GetCurrentItemLevel then ok, lvl = pcall(C_Item.GetCurrentItemLevel, l) end
    if not (ok and lvl) and link and C_Item.GetDetailedItemLevelInfo then
        ok, lvl = pcall(C_Item.GetDetailedItemLevelInfo, link)
    end
    lvl = ok and Safe(lvl) or nil
    if lvl and link and complete then ilvlCache[link] = lvl end
    return lvl
end

-------------------------------------------------------------------------------
-- Upgrade check
-------------------------------------------------------------------------------
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 16 }, INVTYPE_RANGEDRIGHT = { 16 },
}
-- armor slots where the class' armor type matters (cloth .. plate)
local TYPED = { INVTYPE_HEAD = true, INVTYPE_SHOULDER = true, INVTYPE_CHEST = true, INVTYPE_ROBE = true,
                INVTYPE_WAIST = true, INVTYPE_LEGS = true, INVTYPE_FEET = true, INVTYPE_WRIST = true, INVTYPE_HAND = true }
local ARMOR_OF = { MAGE = 1, PRIEST = 1, WARLOCK = 1, DRUID = 2, ROGUE = 2, MONK = 2, DEMONHUNTER = 2,
                   HUNTER = 3, SHAMAN = 3, EVOKER = 3, WARRIOR = 4, PALADIN = 4, DEATHKNIGHT = 4 }
local LAST_GEAR_SLOT = 17
if GUI.isForever then
    -- WoW Forever: own ranged slot (bows, guns, wands, thrown, relics)
    SLOTS.INVTYPE_RANGED, SLOTS.INVTYPE_RANGEDRIGHT = { 18 }, { 18 }
    SLOTS.INVTYPE_THROWN, SLOTS.INVTYPE_RELIC = { 18 }, { 18 }
    LAST_GEAR_SLOT = 18
end

-- armor type the class wears (WoW Forever: mail / plate from level 40)
local function ArmorOf(class)
    local t = ARMOR_OF[class]
    if GUI.isForever and (class == "HUNTER" or class == "SHAMAN" or class == "WARRIOR" or class == "PALADIN")
        and (UnitLevel("player") or 0) < 40 then
        t = t and t - 1
    end
    return t
end

local function EquippedInfo()
    local e = D.equipped
    if e then return e end
    e = {}
    for slot = 1, LAST_GEAR_SLOT do
        local link = GetInventoryItemLink("player", slot)
        if link then
            local lvl
            if ItemLocation and C_Item.GetCurrentItemLevel then
                local ok, l = pcall(function()
                    return C_Item.GetCurrentItemLevel(ItemLocation:CreateFromEquipmentSlot(slot))
                end)
                lvl = ok and Safe(l) or nil
            end
            local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(link)
            e[slot] = { ilvl = lvl or 0, classID = classID, subclassID = subclassID }
        end
    end
    D.equipped = e
    return e
end

function D:IsUpgrade(rec)
    local s = rec.static
    if not (s and s.isGear and rec.link) then return false end
    local pawn = G_("PawnShouldItemLinkHaveUpgradeArrow")
    if type(pawn) == "function" then
        local ok, res = pcall(pawn, rec.link)
        if ok then return res and true or false end
    end
    local slots = SLOTS[s.equipLoc]
    if not slots or not rec.ilvl then return false end
    if s.minLevel and s.minLevel > (UnitLevel("player") or 0) then return false end
    if s.classID == C_ARMOR and TYPED[s.equipLoc] and s.subclassID and s.subclassID >= 1 and s.subclassID <= 4 then
        local _, class = UnitClass("player")
        if ArmorOf(class) ~= s.subclassID then return false end
    end
    local e = EquippedInfo()
    local lowest
    for _, slot in ipairs(slots) do
        local cur = e[slot]
        if s.classID == C_WEAPON then
            -- weapons: only against an equipped weapon of the same type
            if not cur or cur.classID ~= C_WEAPON or cur.subclassID ~= s.subclassID then cur = false end
        end
        if cur ~= false then
            local v = cur and cur.ilvl or 0
            if not lowest or v < lowest then lowest = v end
        end
    end
    return lowest ~= nil and rec.ilvl > lowest
end

-------------------------------------------------------------------------------
-- Junk
-------------------------------------------------------------------------------
function D:IsJunk(rec)
    local id = rec.itemID
    if not id then return false end
    local g = B.G()
    if g.junk[id] then return true end
    if g.notJunk[id] then return false end
    return rec.quality == 0 and not rec.noValue
end

-- mark mode: flips the junk state of an item ID
function D:ToggleJunk(itemID, quality, noValue)
    if not itemID then return end
    local g = B.G()
    local isGrey = quality == 0 and not noValue
    if g.junk[itemID] then
        g.junk[itemID] = nil
    elseif isGrey and not g.notJunk[itemID] then
        g.notJunk[itemID] = true
    elseif isGrey then
        g.notJunk[itemID] = nil
    else
        g.junk[itemID] = true
    end
end

-------------------------------------------------------------------------------
-- Scan
-------------------------------------------------------------------------------
local function KeystoneLevel(link)
    if type(link) ~= "string" then return nil end
    local lvl = link:match("|Hkeystone:%d+:%d+:(%d+)")
    return tonumber(lvl)
end

local function Clear(rec)
    rec.empty = true
    rec.itemID, rec.link, rec.icon, rec.count, rec.quality = nil, nil, nil, nil, nil
    rec.locked, rec.bound, rec.noValue, rec.filtered, rec.readable = nil, nil, nil, nil, nil
    rec.isQuest, rec.questID, rec.questActive, rec.static, rec.ilvl = nil, nil, nil, nil, nil
    rec.isNew, rec.inSet, rec.setName, rec.wue, rec.junk, rec.upgrade, rec.keystone = nil, nil, nil, nil, nil, nil, nil
    rec.bindText, rec.hasLoot = nil, nil
end

-- fills and returns the record of one slot
function D:Scan(bag, slot, opts)
    local list = records[bag]
    if not list then
        list = {}
        records[bag] = list
    end
    local rec = list[slot]
    if not rec then
        rec = { bag = bag, slot = slot }
        list[slot] = rec
    end
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info then
        Clear(rec)
        return rec
    end
    rec.empty = false
    rec.itemID = Safe(info.itemID)
    rec.link = info.hyperlink
    rec.icon = info.iconFileID
    rec.count = Safe(info.stackCount) or 1
    rec.quality = Safe(info.quality)
    rec.locked = info.isLocked
    rec.bound = info.isBound
    rec.noValue = info.hasNoValue
    rec.filtered = info.isFiltered
    rec.readable = info.isReadable
    rec.hasLoot = info.hasLoot
    local q = C_Container.GetContainerItemQuestInfo(bag, slot)
    rec.isQuest = q and q.isQuestItem or false
    rec.questID = q and q.questID or nil
    rec.questActive = q and q.isActive or false

    local s = self:Static(rec.link, rec.itemID)
    rec.static = s
    rec.ilvl, rec.inSet, rec.setName, rec.wue, rec.upgrade, rec.bindText = nil, nil, nil, nil, nil, nil
    if s and s.isGear then
        rec.ilvl = self:ItemLevel(bag, slot, rec.link, s.complete)
        local ok, inSet, setList = pcall(C_Container.GetContainerItemEquipmentSetInfo, bag, slot)
        if ok and inSet then
            rec.inSet = true
            rec.setName = type(setList) == "string" and setList or nil
        end
        if not rec.bound then
            local l = Location(bag, slot)
            if l and C_Item.IsBoundToAccountUntilEquip then
                local ok2, wue = pcall(C_Item.IsBoundToAccountUntilEquip, l)
                rec.wue = ok2 and wue or false
            end
            if rec.wue then
                rec.bindText = "WuE"
            elseif s.bindType == BIND_EQUIP then
                rec.bindText = "BoE"
            elseif s.bindType == BIND_USE then
                rec.bindText = "BoU"
            end
        end
        if not (opts and opts.noUpgrade) then rec.upgrade = self:IsUpgrade(rec) end
    end
    rec.keystone = nil
    if rec.itemID and C_Item.IsItemKeystoneByID then
        local ok, isKey = pcall(C_Item.IsItemKeystoneByID, rec.itemID)
        if ok and isKey then rec.keystone = KeystoneLevel(rec.link) end
    end
    rec.isNew = C_NewItems and C_NewItems.IsNewItem(bag, slot) or false
    rec.junk = self:IsJunk(rec)
    return rec
end

function D:Get(bag, slot)
    local list = records[bag]
    return list and list[slot]
end

-- number of slots a container has right now (0 when no bag / tab)
function D:NumSlots(bag)
    local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
    n = ok and Safe(n) or 0
    return tonumber(n) or 0
end

function D:FreeSlots(bag)
    local ok, n = pcall(C_Container.GetContainerNumFreeSlots, bag)
    n = ok and Safe(n) or 0
    return tonumber(n) or 0
end

-- first free slot of a list of containers (bank deposit routing)
function D:FirstFree(bags)
    for _, bag in ipairs(bags) do
        local n = self:NumSlots(bag)
        for slot = 1, n do
            if not C_Container.GetContainerItemInfo(bag, slot) then return bag, slot end
        end
    end
end

-- junk slots of the inventory (sell button)
function D:JunkSlots()
    local out = {}
    for _, bag in ipairs(B.INVENTORY) do
        for slot = 1, self:NumSlots(bag) do
            local rec = self:Scan(bag, slot, { noUpgrade = true })
            if not rec.empty and rec.junk and not rec.noValue and not rec.locked and not rec.inSet then
                local refundable = false
                if C_Container.GetContainerItemPurchaseInfo then
                    local ok, info = pcall(C_Container.GetContainerItemPurchaseInfo, bag, slot, false)
                    refundable = ok and type(info) == "table" and (tonumber(info.refundSeconds) or 0) > 0
                end
                if not refundable then out[#out + 1] = { bag = bag, slot = slot, itemID = rec.itemID } end
            end
        end
    end
    return out
end

function D:WipeCaches()
    wipe(static)
    staticCount = 0
    wipe(ilvlCache)
    self.equipped = nil
end

