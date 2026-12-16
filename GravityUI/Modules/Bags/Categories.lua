-------------------------------------------------------------------------------
-- GravityUI - Bags: categories
-- Every item lands in exactly one category: the first enabled rule in
-- PRIORITY that matches. The display order is separate and can be changed
-- in the options (catOrder, no default in the profile - lists are never
-- merged with defaults). Custom categories match item IDs or parts of the
-- item name; manual assignments (account-wide, by item ID) win over all.
-------------------------------------------------------------------------------
local _, GUI = ...
local B = GUI:GetModule("Bags")
if not B then return end

local type, ipairs, pairs, tonumber, tostring = type, ipairs, pairs, tonumber, tostring

local C = {}
B.Categories = C

local CLASS = (Enum and Enum.ItemClass) or {}
local CL = {
    consumable = CLASS.Consumable or 0, container = CLASS.Container or 1, weapon = CLASS.Weapon or 2,
    gem = CLASS.Gem or 3, armor = CLASS.Armor or 4, reagent = CLASS.Reagent or 5, tradegoods = CLASS.Tradegoods or 7,
    enhancement = CLASS.ItemEnhancement or 8, recipe = CLASS.Recipe or 9, quest = CLASS.Questitem or 12,
    key = CLASS.Key or 13, misc = CLASS.Miscellaneous or 15, battlepet = CLASS.Battlepet or 17,
    profession = CLASS.Profession or 19, housing = CLASS.Housing or 20,
}
local MISC_PET, MISC_MOUNT = 2, 5

-- built-in categories (label, removable = can be switched off)
C.BUILTIN = {
    tradeable    = { label = "Tradeable Loot" },
    new          = { label = "New Items" },
    quest        = { label = "Quest Items" },
    junk         = { label = "Junk" },
    sets         = { label = "Equipment Sets" },
    boe          = { label = "Bind on Equip" },
    weapons      = { label = "Weapons" },
    armor        = { label = "Armor" },
    consumables  = { label = "Consumables" },
    enhancements = { label = "Gems & Enhancements" },
    tradegoods   = { label = "Trade Goods" },
    professions  = { label = "Professions" },
    reagentbag   = { label = "Reagent Bag" },
    collectibles = { label = "Pets, Mounts & Toys" },
    housing      = { label = "Housing" },
    keys         = { label = "Keys & Keystones" },
    containers   = { label = "Containers" },
    misc         = { label = "Miscellaneous", fixed = true },
    empty        = { label = "Free Slots", fixed = true },
}

-- rule order (first match wins); misc is the catch-all
C.PRIORITY = { "reagentbag", "tradeable", "new", "quest", "junk", "sets", "boe", "keys", "collectibles", "weapons", "armor",
               "consumables", "enhancements", "tradegoods", "professions", "housing", "containers" }

C.DEFAULT_ORDER = { "tradeable", "new", "sets", "weapons", "armor", "boe", "consumables", "enhancements", "tradegoods",
                    "professions", "reagentbag", "collectibles", "housing", "keys", "containers", "quest", "misc",
                    "junk", "empty" }

-- off on a fresh profile (still listed, can be switched on)
C.DEFAULT_OFF = { housing = true }

-- WoW Forever: no reagent bag (the fifth bag is a plain bag) and no housing;
-- an own category for ammo and the content of quivers / ammo pouches / soul bags
local function Without(list, drop, add, after)
    local out = {}
    for _, k in ipairs(list) do
        if not drop[k] then out[#out + 1] = k end
        if k == after then out[#out + 1] = add end
    end
    return out
end
if GUI.isForever then
    local drop = { reagentbag = true, housing = true }
    C.BUILTIN.reagentbag, C.BUILTIN.housing = nil, nil
    C.BUILTIN.special = { label = "Ammo & Special Bags" }
    C.PRIORITY = Without(C.PRIORITY, drop, "special", "new")
    C.DEFAULT_ORDER = Without(C.DEFAULT_ORDER, drop, "special", "consumables")
end

-------------------------------------------------------------------------------
-- Rules
-------------------------------------------------------------------------------
local toyCache = {}
local function IsToy(itemID)
    if not itemID then return false end
    local v = toyCache[itemID]
    if v ~= nil then return v end
    v = false
    local TB = rawget(_G, "C_ToyBox")
    if TB and TB.GetToyInfo then
        local ok, id = pcall(TB.GetToyInfo, itemID)
        v = ok and id ~= nil or false
    end
    toyCache[itemID] = v
    return v
end

local RULES = {
    reagentbag = function(r) return r.bag == B.REAGENT end,
    -- loot you may still trade (trade timer, see Data.lua)
    tradeable = function(r) return r.tradeable end,
    new = function(r) return r.isNew end,
    quest = function(r, s) return r.isQuest or r.questID ~= nil or (s and s.classID == CL.quest) end,
    junk = function(r) return r.junk end,
    sets = function(r) return r.inSet end,
    boe = function(r, s) return s and s.isGear and r.bindText ~= nil end,
    keys = function(r, s) return r.keystone ~= nil or (s and s.classID == CL.key) end,
    collectibles = function(r, s)
        if not s then return false end
        if s.classID == CL.battlepet then return true end
        if s.classID == CL.misc and (s.subclassID == MISC_PET or s.subclassID == MISC_MOUNT) then return true end
        return IsToy(r.itemID)
    end,
    weapons = function(_, s) return s and s.classID == CL.weapon end,
    armor = function(_, s) return s and s.classID == CL.armor end,
    consumables = function(_, s) return s and s.classID == CL.consumable end,
    enhancements = function(_, s) return s and (s.classID == CL.gem or s.classID == CL.enhancement) end,
    tradegoods = function(_, s) return s and (s.classID == CL.tradegoods or s.classID == CL.reagent) end,
    professions = function(_, s) return s and (s.classID == CL.profession or s.classID == CL.recipe) end,
    housing = function(_, s) return s and s.classID == CL.housing end,
    containers = function(r, s) return r.hasLoot or (s and s.classID == CL.container) end,
}
if GUI.isForever then
    local PROJECTILE = CLASS.Projectile or 6
    local QUIVER = CLASS.Quiver or 11
    RULES.special = function(r, s) return B.IsAmmoBag(r.bag) or (s and s.classID == PROJECTILE) or false end
    RULES.containers = function(r, s) return r.hasLoot or (s and (s.classID == CL.container or s.classID == QUIVER)) end
end

-------------------------------------------------------------------------------
-- Custom categories: { key, name, match = "flask, phial, 191380", enabled }
-------------------------------------------------------------------------------
local parsed = {}        -- key -> { src, ids, words }

local function Parse(cat)
    local p = parsed[cat.key]
    local src = tostring(cat.match or "")
    if p and p.src == src then return p end
    p = { src = src, ids = {}, words = {} }
    for token in src:gmatch("[^,;\n]+") do
        token = token:gsub("^%s+", ""):gsub("%s+$", "")
        local id = tonumber(token)
        if id then
            p.ids[id] = true
        elseif token ~= "" then
            p.words[#p.words + 1] = token:lower()
        end
    end
    parsed[cat.key] = p
    return p
end

local function CustomMatch(cat, r, s)
    local p = Parse(cat)
    if r.itemID and p.ids[r.itemID] then return true end
    local name = s and s.lname
    if name then
        for _, w in ipairs(p.words) do
            if name:find(w, 1, true) then return true end
        end
    end
    return false
end

function C:Custom()
    local list = B.DB().custom
    return type(list) == "table" and list or {}
end

function C:FindCustom(key)
    for i, c in ipairs(self:Custom()) do
        if c.key == key then return c, i end
    end
end

function C:AddCustom(name)
    local list = B.DB().custom
    local key
    repeat key = ("c%d"):format(math.random(100000, 999999)) until not self:FindCustom(key)
    list[#list + 1] = { key = key, name = name or "New Category", match = "", enabled = true }
    return key
end

function C:RemoveCustom(key)
    local _, i = self:FindCustom(key)
    if i then table.remove(B.DB().custom, i) end
    parsed[key] = nil
    local assign = B.G().assign
    for id, k in pairs(assign) do
        if k == key then assign[id] = nil end
    end
end

-------------------------------------------------------------------------------
-- Labels / state
-------------------------------------------------------------------------------
function C:Label(key)
    local b = self.BUILTIN[key]
    if b then return b.label end
    local c = self:FindCustom(key)
    return c and c.name or key
end

function C:IsBuiltin(key) return self.BUILTIN[key] ~= nil end

function C:Exists(key)
    return self.BUILTIN[key] ~= nil or self:FindCustom(key) ~= nil
end

function C:IsEnabled(key)
    local b = self.BUILTIN[key]
    if b and b.fixed then return true end
    local c = not b and self:FindCustom(key)
    if c then return c.enabled ~= false end
    local dis = B.DB().catDisabled
    local v = type(dis) == "table" and dis[key]
    if v == nil then return not self.DEFAULT_OFF[key] end
    return not v
end

function C:SetEnabled(key, on)
    local c = not self.BUILTIN[key] and self:FindCustom(key)
    if c then
        c.enabled = on and true or false
    else
        B.DB().catDisabled[key] = not on
    end
end

-- display order: saved order first, unknown built-ins at their default
-- place, new custom categories right after "New Items"
function C:Order()
    local out, seen = {}, {}
    local saved = B.DB().catOrder
    if type(saved) == "table" then
        for _, k in ipairs(saved) do
            if not seen[k] and self:Exists(k) then
                out[#out + 1] = k
                seen[k] = true
            end
        end
    end
    for i, k in ipairs(self.DEFAULT_ORDER) do
        if not seen[k] then
            local pos = #out + 1
            -- after its default predecessor, when that one is placed
            local prev = self.DEFAULT_ORDER[i - 1]
            if prev then
                for j, o in ipairs(out) do if o == prev then pos = j + 1 break end end
            else
                pos = 1
            end
            table.insert(out, pos, k)
            seen[k] = true
        end
    end
    for _, c in ipairs(self:Custom()) do
        if not seen[c.key] then
            local pos = 1
            for j, o in ipairs(out) do if o == "new" then pos = j + 1 break end end
            table.insert(out, pos, c.key)
            seen[c.key] = true
        end
    end
    return out
end

function C:Move(key, delta)
    local order = self:Order()
    for i, k in ipairs(order) do
        if k == key then
            local j = i + delta
            if j < 1 or j > #order then return false end
            order[i], order[j] = order[j], order[i]
            B.DB().catOrder = order
            return true
        end
    end
    return false
end

function C:ResetOrder()
    B.DB().catOrder = nil
end

-------------------------------------------------------------------------------
-- Classification
-------------------------------------------------------------------------------
-- ctx.bank = true: the reagent bag rule does not apply
function C:Classify(r, ctx)
    if r.empty then return "empty" end
    local s = r.static
    local assign = r.itemID and B.G().assign[r.itemID]
    if assign and self:Exists(assign) and self:IsEnabled(assign) then return assign end
    for _, cat in ipairs(self:Custom()) do
        if cat.enabled ~= false and CustomMatch(cat, r, s) then return cat.key end
    end
    for _, key in ipairs(self.PRIORITY) do
        if self:IsEnabled(key) and not (key == "reagentbag" and ctx and ctx.bank) then
            local rule = RULES[key]
            if rule and rule(r, s) then return key end
        end
    end
    return "misc"
end

-------------------------------------------------------------------------------
-- Visual order inside a category
-------------------------------------------------------------------------------
C.SORTS = {
    { value = "quality", text = "Quality, item level, name" },
    { value = "ilvl", text = "Item level, quality, name" },
    { value = "name", text = "Name" },
    { value = "type", text = "Item type, quality, name" },
    { value = "none", text = "Bag order" },
}

local function NameOf(r) return (r.static and r.static.lname) or "" end

local function BagOrder(a, b)
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

local function ByName(a, b)
    local na, nb = NameOf(a), NameOf(b)
    if na ~= nb then return na < nb end
    if (a.itemID or 0) ~= (b.itemID or 0) then return (a.itemID or 0) < (b.itemID or 0) end
    if (a.count or 0) ~= (b.count or 0) then return (a.count or 0) > (b.count or 0) end
    return BagOrder(a, b)
end

local function ByQuality(a, b)
    local qa, qb = a.quality or -1, b.quality or -1
    if qa ~= qb then return qa > qb end
    local la, lb = a.ilvl or 0, b.ilvl or 0
    if la ~= lb then return la > lb end
    return ByName(a, b)
end

local function ByIlvl(a, b)
    local la, lb = a.ilvl or 0, b.ilvl or 0
    if la ~= lb then return la > lb end
    return ByQuality(a, b)
end

local function ByType(a, b)
    local sa, sb = a.static, b.static
    local ca, cb = sa and sa.classID or 99, sb and sb.classID or 99
    if ca ~= cb then return ca < cb end
    local xa, xb = sa and sa.subclassID or 99, sb and sb.subclassID or 99
    if xa ~= xb then return xa < xb end
    return ByQuality(a, b)
end

local SORT_FN = { quality = ByQuality, ilvl = ByIlvl, name = ByName, type = ByType, none = BagOrder }

function C:Sort(list, mode)
    local fn = SORT_FN[mode or B.DB().sortMode] or ByQuality
    table.sort(list, function(a, b)
        if a.empty ~= b.empty then return not a.empty end
        if a.empty then return BagOrder(a, b) end
        return fn(a, b)
    end)
end

C.BagOrder = BagOrder
