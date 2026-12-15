-------------------------------------------------------------------------------
-- GravityUI - Item level
-- Average item level of a unit from its equipped items. Fallback for cases
-- where Blizzard's own value is missing: WoW Forever has no (or no working)
-- GetAverageItemLevel / C_PaperDollInfo.GetInspectItemLevel. Callers use
-- Blizzard's value first and only fall back to this when the API is missing
-- or answers nil / 0 - Retail keeps Blizzard's numbers.
--
--   GUI:AverageItemLevel(unit) -> avg | nil, count, pending
--     Every equipped item except shirt (4) and tabard (19): head, neck,
--     shoulder, back, chest, wrist, hands, waist, legs, feet, both rings,
--     both trinkets, main hand, off hand and the ranged / relic slot (18,
--     where the client has one). Empty slots do not count. A two-handed
--     weapon in the main hand with an empty off hand counts twice (like
--     Blizzard's average, so two-handers are not worse off).
--     avg = sum / count, unrounded: callers format it (one decimal in the
--     character header / data text, whole numbers rounded half up with
--     floor(avg + 0.5) in tooltip and inspect window - no double rounding).
--     pending = true: an item's data is not in the item cache yet, the
--     result is incomplete (or nil). The data is requested; once it has
--     arrived (GET_ITEM_INFO_RECEIVED, only registered while something is
--     pending, coalesced) GUI fires the message "ITEMLEVEL_DATA_LOADED" and
--     the callers read again.
--   GUI:ItemLevelOfItem(item) -> level | nil     (item link or item id)
--
-- Item levels: C_Item.GetCurrentItemLevel for the player's own slots (where
-- the client has it), C_Item.GetDetailedItemLevelInfo, then GetItemInfo
-- (4th value). Secret values (Midnight) are never compared or added: a
-- secret link / id makes the whole result unknown (nil).
-------------------------------------------------------------------------------
local _, GUI = ...

local type, pcall, select, tonumber, floor, wipe = type, pcall, select, tonumber, math.floor, wipe
local issecretvalue = issecretvalue or function() return false end

local SLOT_SHIRT, SLOT_TABARD = INVSLOT_BODY or 4, INVSLOT_TABARD or 19
local SLOT_MAIN, SLOT_OFF = INVSLOT_MAINHAND or 16, INVSLOT_OFFHAND or 17
local FIRST_SLOT, LAST_SLOT = 1, 19

local MESSAGE = "ITEMLEVEL_DATA_LOADED"
local FLUSH_DELAY = 0.3          -- coalesce GET_ITEM_INFO_RECEIVED bursts
local MAX_TRIES = 3              -- requests per item before giving up on it

local function Pass(ok, ...)
    if ok then return ... end
    return nil
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    return Pass(pcall(fn, ...))
end

local function Plain(v, kind)
    if type(v) ~= kind or issecretvalue(v) then return nil end
    return v
end

-------------------------------------------------------------------------------
-- Item data requests (only while something is pending)
-------------------------------------------------------------------------------
local owner = {}                 -- event owner token
local waiting = {}               -- [itemID] = true (requested, not arrived yet)
local tries = {}                 -- [itemID] = request count
local armed, flushQueued = false, false

local function Flush()
    flushQueued = false
    wipe(waiting)
    if armed then
        armed = false
        GUI:UnregisterEvent("GET_ITEM_INFO_RECEIVED", owner)
    end
    GUI:Fire(MESSAGE)
end

local function OnItemInfo(_, _, itemID)
    itemID = Plain(itemID, "number")
    if itemID and not waiting[itemID] then return end
    if flushQueued then return end
    flushQueued = true
    C_Timer.After(FLUSH_DELAY, Flush)
end

local function RequestLoad(id)
    id = Plain(id, "number")
    if not id or id <= 0 or waiting[id] then return end
    local n = (tries[id] or 0) + 1
    if n > MAX_TRIES then return end          -- never arrives: stop asking
    tries[id] = n
    waiting[id] = true
    if not armed then
        armed = true
        GUI:RegisterEvent("GET_ITEM_INFO_RECEIVED", owner, OnItemInfo)
    end
    if C_Item and type(C_Item.RequestLoadItemDataByID) == "function" then
        Call(C_Item.RequestLoadItemDataByID, id)
    else
        Call((C_Item and C_Item.GetItemInfo) or GetItemInfo, id)   -- queries the server
    end
end

local function IdFromLink(link)
    if type(link) ~= "string" then return nil end
    return tonumber(link:match("item:(%d+)") or "")
end

-------------------------------------------------------------------------------
-- Item level of one item / slot
-------------------------------------------------------------------------------
function GUI:ItemLevelOfItem(item)
    if item == nil or issecretvalue(item) then return nil end
    local C = C_Item
    local lvl = Plain(Call((C and C.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo, item), "number")
    if not lvl or lvl <= 0 then
        lvl = Plain(select(4, Call((C and C.GetItemInfo) or GetItemInfo, item)), "number")
    end
    if lvl and lvl > 0 then return lvl end
    return nil
end

local function PlayerSlotLevel(slot)
    local C = C_Item
    if not (C and C.GetCurrentItemLevel and ItemLocation and ItemLocation.CreateFromEquipmentSlot) then return nil end
    local loc = Call(ItemLocation.CreateFromEquipmentSlot, ItemLocation, slot)
    if not loc then return nil end
    if C.DoesItemExist and not Call(C.DoesItemExist, loc) then return nil end
    local lvl = Plain(Call(C.GetCurrentItemLevel, loc), "number")
    if lvl and lvl > 0 then return lvl end
    return nil
end

-- link, id of an equipped item (nil, nil: empty slot; false: secret)
local function SlotItem(unit, slot)
    local link = Call(GetInventoryItemLink, unit, slot)
    if link ~= nil and not Plain(link, "string") then return false end
    local id = Call(GetInventoryItemID, unit, slot)
    if id ~= nil and not Plain(id, "number") then return false end
    if link == "" then link = nil end
    if id and id <= 0 then id = nil end
    return link, id
end

-- two-handed for the average: two-hand weapons, and bows / guns / crossbows
-- held in the main hand (Retail; wands stay one-handed)
local WAND_CLASS, WAND_SUBCLASS = 2, 19
local function TwoHanded(item)
    local C = C_Item
    local _, _, _, equipLoc, _, classID, subclassID = Call((C and C.GetItemInfoInstant) or GetItemInfoInstant, item)
    equipLoc = Plain(equipLoc, "string")
    if equipLoc == "INVTYPE_2HWEAPON" or equipLoc == "INVTYPE_RANGED" then return true end
    if equipLoc == "INVTYPE_RANGEDRIGHT" then
        return not (Plain(classID, "number") == WAND_CLASS and Plain(subclassID, "number") == WAND_SUBCLASS)
    end
    return false
end

-------------------------------------------------------------------------------
-- Average
-------------------------------------------------------------------------------
function GUI:AverageItemLevel(unit)
    unit = unit or "player"
    if type(unit) ~= "string" or issecretvalue(unit) then return nil, 0, false end
    local isPlayer = unit == "player"
    local sum, count, pending = 0, 0, false
    local mainLevel, mainTwoHand, offUsed = nil, false, false
    for slot = FIRST_SLOT, LAST_SLOT do
        if slot ~= SLOT_SHIRT and slot ~= SLOT_TABARD then
            local link, id = SlotItem(unit, slot)
            if link == false then return nil, 0, false end
            if link or id then
                if slot == SLOT_OFF then offUsed = true end
                local lvl = isPlayer and PlayerSlotLevel(slot) or nil
                lvl = lvl or self:ItemLevelOfItem(link) or self:ItemLevelOfItem(id)
                if lvl then
                    sum, count = sum + lvl, count + 1
                    if slot == SLOT_MAIN then
                        mainLevel, mainTwoHand = lvl, TwoHanded(link or id)
                    end
                else
                    pending = true
                    RequestLoad(id or IdFromLink(link))
                end
            end
        end
    end
    if mainLevel and mainTwoHand and not offUsed then
        sum, count = sum + mainLevel, count + 1
    end
    if count == 0 then return nil, 0, pending end
    return sum / count, count, pending
end
