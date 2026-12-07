-------------------------------------------------------------------------------
-- GravityUI - Buff Reminder: collectors
-- BR:Collect() -> list of reminder entries for the reminder bar:
--   { key, cat, icon, label, action = { type = "spell"|"item"|"macro", ... },
--     request = spell name (chat request on click), count, countColor,
--     badge, quality, desat, important, eating, tip = { spell|item|text }, tipExtra }
-- Order: raid buffs, class auras, class extras, pets, consumables.
-------------------------------------------------------------------------------
local _, GUI = ...
local BR = GUI:GetModule("BuffReminder")
if not BR then return end

local Plain, Call = BR.Plain, BR.Call
local issecretvalue = BR.issecretvalue
local RED, AMBER = { 1, 0.2, 0.2 }, { 1, 0.7, 0.1 }
local WEAPON_TOTAL = 3600   -- temporary weapon enchants: assumed full duration

local function DB() return BR.DB() end

local function Add(list, e)
    if BR.dismissed[e.key] then return end
    list[#list + 1] = e
end

-------------------------------------------------------------------------------
-- Weapons
-------------------------------------------------------------------------------
-- has, remaining seconds, enchantID for slot 16 / 17
local function WeaponEnchant(slot)
    local hasMH, mhExp, _, mhID, hasOH, ohExp, _, ohID = Call(GetWeaponEnchantInfo)
    if slot == 16 then
        return Plain(hasMH) and true or false, (Plain(mhExp) or 0) / 1000, Plain(mhID)
    end
    return Plain(hasOH) and true or false, (Plain(ohExp) or 0) / 1000, Plain(ohID)
end
BR.WeaponEnchant = WeaponEnchant

-- weapon category of an equipped slot (nil = no weapon there)
function BR:WeaponCategory(slot)
    local id = GetInventoryItemID("player", slot)
    if not id then return nil end
    local _, _, _, _, _, classID, subclassID = Call(C_Item.GetItemInfoInstant, id)
    if classID ~= 2 then return nil end
    if GUI.isForever and subclassID == self.Data.FISHING_POLE then return nil end
    return self.Data.WEAPON_CATEGORY[subclassID] or "NEUTRAL"
end

local function OffhandShield()
    local id = GetInventoryItemID("player", 17)
    if not id then return false end
    local _, _, _, equipLoc = Call(C_Item.GetItemInfoInstant, id)
    return equipLoc == "INVTYPE_SHIELD"
end

-------------------------------------------------------------------------------
-- Item resolution (preferred -> last used -> best owned)
-------------------------------------------------------------------------------
local function Owned(id) return id and id > 0 and BR:ItemCount(id) > 0 end

local function ResolveFlask()
    local D, c = BR.Data, DB().consumables
    local pref
    for _, f in ipairs(D.FLASKS) do if f.key == c.preferredFlask then pref = f end end
    if pref then
        local id = BR:FirstOwned(pref.items)
        if id then return id end
    end
    local last = DB().lastUsed.flask
    if Owned(last) then return last, pref ~= nil end
    for _, f in ipairs(D.FLASKS) do
        local id = BR:FirstOwned(f.items)
        if id then return id, pref ~= nil end
    end
    return (pref and pref.items[1]) or (last and last > 0 and last) or D.FLASKS[1].items[1], false, true
end

local function ResolveFood()
    local D, c = BR.Data, DB().consumables
    local pref = tonumber(c.preferredFood) or 0
    if pref > 0 and Owned(pref) then return pref end
    local last = DB().lastUsed.food
    if Owned(last) then return last, pref > 0 end
    local id = BR:FirstOwned(D.FOODS)
    if id then return id, pref > 0 end
    return (pref > 0 and pref) or (last and last > 0 and last) or D.FOODS[1], false, true
end

local function Fits(itemCat, slotCat)
    return itemCat == "NEUTRAL" or itemCat == slotCat
end

local function ResolveWeapon(slotCat)
    local D, c = BR.Data, DB().consumables
    local pref
    for _, w in ipairs(D.WEAPON_ITEMS) do if w.key == c.preferredWeapon then pref = w end end
    if pref and Fits(pref.cat, slotCat) then
        local id = BR:FirstOwned(pref.items)
        if id then return id end
    end
    local last = DB().lastUsed.weapon
    local lw = last and D.WEAPON_ITEM_SET[last]
    if lw and Fits(lw.cat, slotCat) and Owned(last) then return last, pref ~= nil end
    for _, w in ipairs(D.WEAPON_ITEMS) do
        if Fits(w.cat, slotCat) then
            local id = BR:FirstOwned(w.items)
            if id then return id, pref ~= nil end
        end
    end
    local fallback = (pref and Fits(pref.cat, slotCat) and pref.items[1]) or (lw and Fits(lw.cat, slotCat) and last)
    if not fallback then
        for _, w in ipairs(D.WEAPON_ITEMS) do
            if not w.old and Fits(w.cat, slotCat) then fallback = w.items[1] break end
        end
    end
    return fallback, false, true
end

BR.ResolveFlask, BR.ResolveFood, BR.ResolveWeapon = ResolveFlask, ResolveFood, ResolveWeapon

-- item reminder entry (count badge, quality, out of stock)
local function ItemEntry(list, key, cat, item, label, substitute, missing, extra)
    local c = DB().consumables
    if missing and not c.showWithoutItem then return end
    local e = {
        key = key, cat = cat, icon = BR:ItemIcon(item), label = label,
        count = BR:ItemCount(item), quality = BR:ItemQuality(item), tip = { item = item },
    }
    if missing then
        e.desat, e.countColor = true, RED
        e.tipExtra = "You don't have this item in your bags."
    else
        e.action = extra and extra.macro and { type = "macro", macro = extra.macro } or { type = "item", item = item }
        if substitute then
            e.countColor = AMBER
            e.tipExtra = "Your preferred item is not in your bags - using a substitute."
        end
    end
    Add(list, e)
end

-------------------------------------------------------------------------------
-- Raid buffs
-------------------------------------------------------------------------------
local function CollectRaidBuffs(list)
    local db = DB().raidbuffs
    if not BR:ShowCategory("raidbuffs") then return end
    local P = BR.pass
    for _, b in ipairs(BR.Data.RAID_BUFFS) do
        if db.enabled[b.key] then
            if b.class == BR.class and BR:Known(b.spell) then
                local missing, badge = false, nil
                local state, info = BR:PlayerAura(b.auras)
                if state == false or (state and info and BR:Under(info.rem, info.dur)) then missing = true end
                if P.inGroup and db.othersMissing then
                    BR.groupAuraWatch = true
                    local have, total = 0, 0
                    for _, u in ipairs(BR:Units()) do
                        if BR:UnitValid(u.unit) and BR:UnitInRange(u.unit) and BR:Benefits(u, b.benefit) then
                            local s = BR:UnitAura(u.unit, nil, b.auraSet)
                            if s ~= nil then
                                total = total + 1
                                if s then have = have + 1 end
                            end
                        end
                    end
                    if total > 0 and have < total then
                        missing = true
                        badge = have .. "/" .. total
                    end
                end
                if missing then
                    Add(list, { key = "raidbuff:" .. b.key, cat = "raidbuffs", icon = BR:SpellIcon(b.spell),
                        label = b.short, action = { type = "spell", spell = b.spell, unit = "player" },
                        badge = badge, important = true, tip = { spell = b.spell } })
                end
            elseif db.iAmMissing and P.inGroup and b.class ~= BR.class
                and BR:Benefits({ isPlayer = true, class = BR.class }, b.benefit)
                and BR:ClassInGroup(b.class, true, true) then
                local state = BR:PlayerAura(b.auras)
                if state == false then
                    Add(list, { key = "raidbuff:" .. b.key, cat = "raidbuffs", icon = BR:SpellIcon(b.spell),
                        label = b.short, request = db.request and BR:SpellName(b.spell) or nil,
                        tip = { spell = b.spell },
                        tipExtra = db.request and "Click: ask for it in group chat." or nil })
                end
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Class auras
-------------------------------------------------------------------------------
local function OwnCastPresent(a, excludeMe)
    local unknown = false
    if not excludeMe then
        local s = BR:MyAuraOn("player", a.buffSet)
        if s then return true end
        if s == nil then unknown = true end
    end
    for _, u in ipairs(BR:Units()) do
        if not u.isPlayer and UnitExists(u.unit) and Plain(UnitIsConnected(u.unit)) ~= false then
            local s = BR:MyAuraOn(u.unit, a.buffSet)
            if s then return true end
            if s == nil then unknown = true end
        end
    end
    if unknown then return nil end
    return false
end

local function OnCooldown(spell)
    if not (C_Spell and C_Spell.GetSpellCooldown) then return false end
    local info = Call(C_Spell.GetSpellCooldown, spell)
    if type(info) ~= "table" then return false end
    local start, dur = Plain(info.startTime), Plain(info.duration)
    if type(start) == "number" and type(dur) == "number" and start > 0 and dur > 1.5 then
        local left = start + dur - GetTime()
        if left > 0 and (not BR.nextExpiry or left < BR.nextExpiry) then BR.nextExpiry = left end
        return true
    end
    return false
end

local function Overlayed(spell)
    local fn = (C_SpellActivationOverlay and C_SpellActivationOverlay.IsSpellOverlayed) or IsSpellOverlayed
    return Plain(Call(fn, spell)) and true or false
end

local function CollectAuras(list)
    local db = DB().auras
    local P = BR.pass
    for _, a in ipairs(BR.Data.AURAS) do
        local cat = a.category or "auras"
        if a.class == BR.class and db.enabled[a.key] and (not a.spec or (BR.specID and a.spec[BR.specID]))
            and BR:Known(a.spell) and not (a.notKnown and BR:Known(a.notKnown))
            and not (a.ooc and P.restricted) and not (a.combatOnly and not P.inCombat)
            and not (a.group and not P.inGroup) and not (a.instance and not P.inInstance)
            and not (a.noPvP and P.pvp) and BR:ShowCategory(cat) then
            local missing = false
            if a.kind == "self" then
                local ids = a.buffs
                if a.worldBuffs and not P.inInstance then ids = a.worldBuffs end
                local state, info = BR:PlayerAura(ids)
                if a.formFallback and (state == nil or P.inCombat or P.pvp) then
                    local f = BR:FormState(a.buffSet)
                    if f ~= nil then state = f end
                end
                missing = state == false or (state and info and BR:Under(info.rem, info.dur)) or false
            elseif a.kind == "stance" or a.kind == "form" then
                missing = BR:FormState({ [a.spell] = true }) == false
            elseif a.kind == "owncast" then
                if a.cooldownGate then
                    BR.cooldownWatch = true
                    if OnCooldown(a.spell) then missing = nil end
                end
                if missing ~= nil then
                    BR.groupAuraWatch = true
                    missing = OwnCastPresent(a) == false
                end
            elseif a.kind == "beacon" then
                local grouped = P.inGroup and (P.instanceType == "party" or P.instanceType == "raid"
                    or P.difficulty == 208 or P.pvp)
                missing = grouped and Overlayed(a.spell)
            end
            if missing then
                local beacon = a.kind == "beacon"
                Add(list, { key = "aura:" .. a.key, cat = cat, icon = BR:SpellIcon(a.spell), label = a.short,
                    action = (not beacon) and { type = "spell", spell = a.spell,
                        unit = (a.kind ~= "owncast") and "player" or nil } or nil,
                    important = beacon, tip = { spell = a.spell } })
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Class extras
-------------------------------------------------------------------------------
local function CollectRogue(list)
    if BR.class ~= "ROGUE" or not BR:ShowCategory("rogue") then return end
    local en = DB().specials.enabled
    local double = BR:Known(BR.Data.POISON_DOUBLE)
    for kind, poisons in pairs(BR.Data.POISONS) do
        local known, active, first = 0, 0, nil
        for _, p in ipairs(poisons) do
            if BR:Known(p.spell) then
                known = known + 1
                local state, info = BR:PlayerAura({ p.spell })
                local ok = state ~= false and not (state and info and BR:Under(info.rem, info.dur))
                if ok then active = active + 1 elseif en[p.key] and not first then first = p end
            end
        end
        local need = math.min(double and 2 or 1, known)
        if first and active < need then
            Add(list, { key = "special:rogue_" .. kind, cat = "rogue", icon = BR:SpellIcon(first.spell), label = "Poison",
                action = { type = "spell", spell = first.spell, unit = "player" }, tip = { spell = first.spell } })
        end
    end
end

local function CollectPaladin(list)
    if BR.class ~= "PALADIN" or not BR:ShowCategory("paladin") then return end
    local en = DB().specials.enabled
    for _, r in ipairs(BR.Data.RITES) do
        if en[r.key] and BR:Known(r.spell) then
            local has, rem = WeaponEnchant(16)
            if not has or BR:Under(rem, WEAPON_TOTAL) then
                Add(list, { key = "special:" .. r.key, cat = "paladin", icon = BR:SpellIcon(r.spell), label = "Rite",
                    action = { type = "macro", macro = "/cast " .. BR:SpellName(r.spell) .. "\n/use 16" },
                    tip = { spell = r.spell } })
            end
            return
        end
    end
end

local function CollectShaman(list)
    if BR.class ~= "SHAMAN" or not BR:ShowCategory("shaman") then return end
    local P = BR.pass
    local en = DB().specials.enabled
    local hasMH, mhRem, mhID = WeaponEnchant(16)
    local hasOH, ohRem, ohID = WeaponEnchant(17)
    for _, im in ipairs(BR.Data.IMBUES) do
        if en[im.key] and BR:Known(im.spell) and (not im.shield or OffhandShield()) then
            local rem
            if hasMH and mhID == im.enchant then rem = mhRem elseif hasOH and ohID == im.enchant then rem = ohRem end
            if not rem or BR:Under(rem, WEAPON_TOTAL) then
                Add(list, { key = "special:" .. im.key, cat = "shaman", icon = BR:SpellIcon(im.spell), label = "Weapon",
                    action = { type = "spell", spell = im.spell, unit = "player" }, tip = { spell = im.spell } })
            end
        end
    end
    -- shields: out of combat, never during a key
    if P.restricted then return end
    local orbit = BR:Known(BR.Data.ORBIT_TALENT)
    for _, s in ipairs(BR.Data.SHIELDS) do
        local spell = s.spell
        if s.waterSpec and BR.specID == s.waterSpec then spell = s.waterSpell end
        local applies = en[s.key] ~= false and BR:Known(spell)
        if s.ally then
            applies = en[s.key] and P.inGroup and BR:Known(spell)
        elseif s.talent ~= orbit then
            applies = false
        end
        if applies then
            local missing
            if s.ally then
                BR.groupAuraWatch = true
                missing = OwnCastPresent({ buffSet = BR.Data.Set(s.buffs) }, true) == false
            else
                local state, info = BR:PlayerAura(s.buffs)
                missing = state == false or (state and info and BR:Under(info.rem, info.dur)) or false
            end
            if missing then
                Add(list, { key = "special:" .. s.key, cat = "shaman", icon = BR:SpellIcon(spell),
                    label = s.ally and "Ally" or "Shield",
                    action = (not s.ally) and { type = "spell", spell = spell, unit = "player" } or nil,
                    tip = { spell = spell } })
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Pets
-------------------------------------------------------------------------------
local function DemonFor(allowedOnly)
    local d = DB().specials.demons
    for _, dm in ipairs(BR.Data.DEMONS) do
        if (not allowedOnly or d[dm.key]) and BR:Known(dm.spell) then return dm end
    end
    return nil
end

local function PetPassive()
    for i = 1, 10 do
        local name, _, _, isActive = Call(GetPetActionInfo, i)
        if Plain(name) == "PET_MODE_PASSIVE" then return Plain(isActive) and true or false end
    end
    return false
end

-- pet set to passive (Combat Alerts reads it to avoid a second warning)
function BR:PetPassive()
    return PetPassive()
end

-- is the current demon one of the allowed ones? (nil = cannot tell)
local function DemonAllowed()
    local family = Plain(Call(UnitCreatureFamily, "pet"))
    if type(family) ~= "string" or family == "" then return nil end
    family = family:lower()
    local d = DB().specials.demons
    for _, dm in ipairs(BR.Data.DEMONS) do
        local name = BR:SpellName(dm.spell):lower()
        if name:find(family, 1, true) or family:find(dm.label:lower(), 1, true) then
            return d[dm.key] and true or false
        end
    end
    return nil
end

local function CollectPets(list)
    local info = BR.Data.PET[BR.class]
    if not info then return end
    local P = BR.pass
    local en = DB().specials.enabled
    if info.spec and BR.specID ~= info.spec then return end
    if info.needKnown and not BR:Known(info.needKnown) then return end
    if GUI.isForever and not BR:Known(info.spell) then return end     -- leveling: no pet spell yet
    if BR.class == "HUNTER" and BR.specID == BR.Data.HUNTER_NOPET_SPEC and not BR:Known(BR.Data.HUNTER_PET_TALENT) then return end
    if BR.class == "WARLOCK" and BR:Known(BR.Data.SACRIFICE_TALENT)
        and BR:PlayerAura(BR.Data.SACRIFICE_AURAS or { BR.Data.SACRIFICE_AURA }) then return end
    local hasPet = UnitExists("pet") and not Plain(UnitIsDead("pet"))
    local busy = IsMounted() or UnitHasVehicleUI("player") or BR:RecentlyDismounted()
    if BR:ShowCategory("pets") then
        if en.pet and not hasPet and not busy then
            local spell, icon = info.spell, info.icon
            if BR.class == "WARLOCK" then
                local dm = DemonFor(true) or DemonFor(false)
                if dm then spell, icon = dm.spell, BR:SpellIcon(dm.spell) end
            end
            Add(list, { key = "special:pet", cat = "pets", icon = icon, label = info.label,
                action = BR:Known(spell) and { type = "spell", spell = spell } or nil, tip = { spell = spell } })
        end
        if en.pet_passive and hasPet and PetPassive() then
            Add(list, { key = "special:pet_passive", cat = "pets", icon = 132311, label = "Passive",
                tip = { text = "Your pet is set to passive." } })
        end
    end
    if BR.class == "WARLOCK" and en.wrong_pet and hasPet and not P.restricted and BR:ShowCategory("warlock") then
        local d, n, total = DB().specials.demons, 0, 0
        for _, dm in ipairs(BR.Data.DEMONS) do
            if BR:Known(dm.spell) then
                total = total + 1
                if d[dm.key] then n = n + 1 end
            end
        end
        if n > 0 and n < total and DemonAllowed() == false then
            local dm = DemonFor(true)
            Add(list, { key = "special:wrong_pet", cat = "warlock", icon = 136216, label = "Demon",
                action = dm and { type = "spell", spell = dm.spell } or nil,
                tip = { text = "Wrong demon summoned." .. (dm and ("\nClick: " .. BR:SpellName(dm.spell)) or "") } })
        end
    end
end

-------------------------------------------------------------------------------
-- Consumables
-------------------------------------------------------------------------------
local function InkyZone()
    local zones = DB().consumables.inkyZones or ""
    if zones == "" then return false end
    local map = C_Map and Plain(Call(C_Map.GetBestMapForUnit, "player"))
    if not map then return false end
    for id in zones:gmatch("%d+") do
        if tonumber(id) == map then return true end
    end
    return false
end

local function CollectConsumables(list)
    local P = BR.pass
    local c = DB().consumables
    local en = c.enabled
    local show = BR:ShowCategory("consumables")
    -- aura based consumables: unverifiable = present (no alarms in combat / keys)
    local auraOK = not P.restricted and not P.aurasSecret and not P.pvp

    if show and not P.pvp then
        if en.flask and auraOK then
            local state, info = BR:PlayerAuraSet(BR.Data.FLASK_BUFFS)
            if state == false or (state and info and BR:Under(info.rem, info.dur)) then
                local id, sub, missing = ResolveFlask()
                ItemEntry(list, "consumable:flask", "consumables", id, "Flask", sub, missing)
            end
        end
        if en.food and auraOK then
            local eating = false
            for icon in pairs(BR.Data.EATING_ICONS) do
                if BR:PlayerAuraIcon(icon) then eating = true end
            end
            local state, info = BR:PlayerAuraIcon(BR.Data.WELL_FED_ICON)
            if eating and state ~= true then
                Add(list, { key = "consumable:food", cat = "consumables", icon = 133950, label = "Eating", eating = true,
                    tip = { text = "Eating..." } })
            elseif state == false or (state and info and BR:Under(info.rem, info.dur)) then
                local id, sub, missing = ResolveFood()
                ItemEntry(list, "consumable:food", "consumables", id, "Food", sub, missing)
            end
        end
        if en.augment_rune and auraOK then
            local state, info = BR:PlayerAuraSet(BR.Data.RUNE_BUFFS)
            if state == false or (state and info and BR:Under(info.rem, info.dur)) then
                local id = BR:FirstOwned(BR.Data.RUNE_ITEMS)
                ItemEntry(list, "consumable:augment_rune", "consumables", id or BR.Data.RUNE_ITEMS[1], "Rune", false, id == nil)
            end
        end
        if en.weapon_enchant and not P.inCombat then
            local skip = false
            for _, s in ipairs(BR.Data.WEAPON_SPELLS) do if BR:Known(s) then skip = true end end
            if not skip then
                for _, slot in ipairs({ 16, 17 }) do
                    local cat = BR:WeaponCategory(slot)
                    if cat then
                        local has, rem = WeaponEnchant(slot)
                        if not has or BR:Under(rem, WEAPON_TOTAL) then
                            local id, sub, missing = ResolveWeapon(cat)
                            if id then
                                ItemEntry(list, "consumable:weapon_enchant_" .. slot, "consumables", id,
                                    slot == 16 and "Main" or "Off", sub, missing,
                                    { macro = ("/use item:%d\n/use %d"):format(id, slot) })
                            end
                        end
                    end
                end
            end
        end
        if en.inky_black and auraOK and InkyZone() and BR:ItemCount(BR.Data.INKY_ITEM) > 0 then
            local state = BR:PlayerAura({ BR.Data.INKY_BUFF })
            if state == false and not BR:PlayerAuraIcon(BR.Data.INKY_ICON) then
                ItemEntry(list, "consumable:inky_black", "consumables", BR.Data.INKY_ITEM, "Inky", false, false)
            end
        end
        if en.coaches_whistle and P.inGroup and P.difficulty ~= 208 and not P.restricted then
            local equipped = GetInventoryItemID("player", 13) == BR.Data.WHISTLE_ITEM
                or GetInventoryItemID("player", 14) == BR.Data.WHISTLE_ITEM
            if equipped and BR:PlayerAuraSet(BR.Data.WHISTLE_BUFFS) == false then
                Add(list, { key = "consumable:coaches_whistle", cat = "consumables", icon = BR.Data.WHISTLE_ICON,
                    label = "Whistle", tip = { item = BR.Data.WHISTLE_ITEM } })
            end
        end
    end

    -- healthstones: someone in the group can make them, I have none
    if show and en.healthstone and P.inGroup then
        local warlock = BR.class == "WARLOCK"
        if (warlock or BR:ClassInGroup("WARLOCK", true)) and (warlock or not P.inCombat) then
            local n = 0
            for _, id in ipairs(BR.Data.HEALTHSTONES) do n = n + BR:ItemCount(id) end
            if n == 0 then
                local e = { key = "consumable:healthstone", cat = "consumables", icon = BR.Data.HEALTHSTONE_ICON,
                    label = "HS", tip = { item = BR.Data.HEALTHSTONES[1] } }
                if warlock and BR:Known(BR.Data.CREATE_HEALTHSTONE) then
                    e.action = { type = "spell", spell = BR.Data.CREATE_HEALTHSTONE }
                elseif DB().raidbuffs.request then
                    e.request = "Healthstones"
                    e.tipExtra = "Click: ask for healthstones in group chat."
                end
                Add(list, e)
            end
        end
    end

    -- death knight runeforges (follows no "where" setting)
    if en.runeforge and BR.class == "DEATHKNIGHT" and not P.inCombat then
        for _, slot in ipairs({ 16, 17 }) do
            local link = GetInventoryItemLink("player", slot)
            if type(link) == "string" and not issecretvalue(link) and BR:WeaponCategory(slot) then
                local ench = link:match("item:%d+:(%d*)")
                if ench == "" or ench == "0" then
                    Add(list, { key = "consumable:runeforge_" .. slot, cat = "consumables", icon = BR.Data.RUNEFORGE_ICON,
                        label = "Rune", tip = { text = "Your weapon has no runeforge." } })
                end
            end
        end
    end
end

-------------------------------------------------------------------------------
-- WoW Forever (classic content). Retail never runs anything below.
--   * group buffs are rank families (BR:FamilyAura); they cannot be read in
--     combat there, so combat keeps the reminders of the last pass before it;
--   * poisons / shaman imbues are weapon imbues, oils / stones temporary
--     enchants: a weapon can carry one of each;
--   * flasks, elixirs and weapon items are only reminded when they are in the
--     bags (raids: also without), food follows 'show without item'.
-------------------------------------------------------------------------------
local fvHold = {}     -- raid buff reminders of the last pass out of combat
local fvLine = {}     -- [aura key] = line last seen up (this session)

-- ok, imbue seconds left, temporary enchant seconds left (ok false = unreadable)
local function FvWeaponEnchants(slot)
    local fn = C_Item and C_Item.GetWeaponEnchantInfo
    local WS = Enum and Enum.WeaponSlot
    local ET = Enum and Enum.ItemEnchantType
    local ws = WS and ((slot == 16) and WS.MainHand or WS.OffHand)
    if fn and ws and ET then
        local ok, list = pcall(fn, ws)
        if not ok or issecretvalue(list) then return false end
        local imbue, temp
        if type(list) == "table" then
            for _, e in ipairs(list) do
                if type(e) == "table" then
                    local has, kind, left = e.hasEnchant, e.enchantType, e.timeLeft
                    if issecretvalue(has) or issecretvalue(kind) or issecretvalue(left) then return false end
                    if has and type(left) == "number" and left > 0 then
                        if kind == ET.Imbue then imbue = left / 1000
                        elseif kind == ET.Temporary then temp = left / 1000 end
                    end
                end
            end
        end
        return true, imbue, temp
    end
    -- one enchant per weapon: it counts for both kinds
    local has, rem = WeaponEnchant(slot)
    if has then return true, rem, rem end
    return true, nil, nil
end
BR.FvWeaponEnchants = FvWeaponEnchants

local function ResolveElixir()
    local last = DB().lastUsed.elixir
    if Owned(last) then return last end
    return BR:FirstOwned(BR.Data.ELIXIR_ITEMS or {})
end
BR.ResolveElixir = ResolveElixir

-- group version (3+ missing, castable now) or the highest known rank on the first one missing it
local function FvBuffCast(b, unit, lacking)
    local g = (lacking or 0) >= 3 and BR:HighestKnown(b.group)
    if g and C_Spell and C_Spell.IsSpellUsable then
        local usable, noMana = Call(C_Spell.IsSpellUsable, g)
        if Plain(usable) or Plain(noMana) then return g, unit or "player" end
    end
    return BR:HighestKnown(b.single), (not b.selfOnly and unit) or "player"
end

local function FvRaidBuffs(list)
    local db = DB().raidbuffs
    local P = BR.pass
    if P.inCombat then
        if BR:ShowCategory("raidbuffs") then
            for _, e in ipairs(fvHold) do Add(list, e) end
        end
        return
    end
    wipe(fvHold)
    if not BR:ShowCategory("raidbuffs") then return end
    for _, b in ipairs(BR.Data.RAID_BUFFS) do
        if db.enabled[b.key] then
            local iCast = b.class == BR.class and (BR:HighestKnown(b.single) or BR:HighestKnown(b.group))
            if iCast then
                local missing, badge, first, lacking = false, nil, nil, 0
                local state, info = BR:FamilyAura("player", b)
                if state == false or (state and info and BR:Under(info.rem, info.dur)) then missing = true end
                if P.inGroup and db.othersMissing and not b.selfOnly then
                    BR.groupAuraWatch = true
                    local have, total = 0, 0
                    for _, u in ipairs(BR:Units()) do
                        if BR:UnitValid(u.unit) and BR:UnitInRange(u.unit) and BR:Benefits(u, b.benefit) then
                            local s = BR:FamilyAura(u.unit, b)
                            if s ~= nil then
                                total = total + 1
                                if s then have = have + 1 elseif not first then first = u.unit end
                            end
                        end
                    end
                    if total > 0 and have < total then
                        missing, badge, lacking = true, have .. "/" .. total, total - have
                    end
                end
                if missing then
                    local spell, unit = FvBuffCast(b, first, lacking)
                    if spell then
                        local e = { key = "raidbuff:" .. b.key, cat = "raidbuffs", icon = BR:SpellIcon(spell),
                            label = b.short, action = { type = "spell", spell = spell, unit = unit },
                            badge = badge, important = true, tip = { spell = spell } }
                        fvHold[#fvHold + 1] = e
                        Add(list, e)
                    end
                end
            elseif db.iAmMissing and P.inGroup and not b.talent and b.class ~= BR.class
                and BR:Benefits({ isPlayer = true, class = BR.class }, b.benefit)
                and BR:ClassInGroup(b.class, true, true) and BR:FamilyAura("player", b) == false then
                local e = { key = "raidbuff:" .. b.key, cat = "raidbuffs", icon = BR:SpellIcon(b.spell),
                    label = b.short, request = db.request and BR:SpellName(b.spell) or nil, tip = { spell = b.spell },
                    tipExtra = db.request and "Click: ask for it in group chat." or nil }
                fvHold[#fvHold + 1] = e
                Add(list, e)
            end
        end
    end
end

local function FvLineCast(a)
    local idx = fvLine[a.key]
    local s = idx and a.lines[idx] and BR:HighestKnown(a.lines[idx])
    if s then return s end
    for _, line in ipairs(a.lines) do
        s = BR:HighestKnown(line)
        if s then return s end
    end
    return nil
end

local function FvAuras(list)
    local db = DB().auras
    local P = BR.pass
    for _, a in ipairs(BR.Data.AURAS) do
        local cat = a.category or "auras"
        if a.class == BR.class and db.enabled[a.key] and not (a.ooc and P.restricted)
            and not (a.noPvP and P.pvp) and BR:ShowCategory(cat) then
            local cast = FvLineCast(a)
            if cast then
                local state, info = BR:FamilyAura("player", a)
                if a.formFallback and (state == nil or P.inCombat) then
                    local f = BR:FormState(a.auraSet)
                    if f ~= nil then state = f end
                end
                if state and info and info.spellId then
                    for i, line in ipairs(a.lines) do
                        for _, id in ipairs(line) do
                            if id == info.spellId then fvLine[a.key] = i end
                        end
                    end
                end
                if state == false or (state and info and BR:Under(info.rem, info.dur)) then
                    Add(list, { key = "aura:" .. a.key, cat = cat, icon = BR:SpellIcon(cast), label = a.short,
                        action = { type = "spell", spell = cast, unit = "player" }, tip = { spell = cast } })
                end
            end
        end
    end
end

local function FvRogue(list)
    local D = BR.Data
    if BR.class ~= "ROGUE" or BR.pass.inCombat or not BR:ShowCategory("rogue") then return end
    if not BR:Known(D.FV_POISON_SKILL) then return end
    local en = DB().specials.enabled
    for _, slot in ipairs({ 16, 17 }) do
        if BR:WeaponCategory(slot) then
            local ok, imbue = FvWeaponEnchants(slot)
            if ok and (not imbue or BR:Under(imbue, D.FV_POISON_TOTAL)) then
                local fallback, owned, label
                for _, key in ipairs(D.FV_POISON_ORDER[slot]) do
                    local p = D.FV_POISONS[key]
                    if p and en[key] then
                        local id = BR:FirstOwned(p.items)
                        if id then owned, label = id, p.label break end
                        if not fallback then fallback = p end
                    end
                end
                local item = owned or (fallback and fallback.items[#fallback.items])
                if item then
                    ItemEntry(list, "special:rogue_" .. slot, "rogue", item, slot == 16 and "MH Poison" or "OH Poison",
                        false, owned == nil, { macro = ("/use item:%d\n/use %d"):format(item, slot) })
                end
            end
        end
    end
end

local function FvShaman(list)
    local D = BR.Data
    if BR.class ~= "SHAMAN" or not BR:ShowCategory("shaman") then return end
    local P = BR.pass
    local en = DB().specials.enabled
    if not P.inCombat and BR:WeaponCategory(16) then
        local ok, imbue = FvWeaponEnchants(16)
        if ok and (not imbue or BR:Under(imbue, D.FV_IMBUE_TOTAL)) then
            for _, im in ipairs(D.FV_IMBUES) do
                local spell = en[im.key] and BR:HighestKnown(im.spells)
                if spell then
                    Add(list, { key = "special:" .. im.key, cat = "shaman", icon = BR:SpellIcon(spell), label = "Weapon",
                        action = { type = "spell", spell = spell, unit = "player" }, tip = { spell = spell } })
                    break
                end
            end
        end
    end
    if P.restricted or en[D.FV_SHIELD.key] == false then return end
    local spell = BR:HighestKnown(D.FV_SHIELD.lines[1])
    if not spell then return end
    local state, info = BR:FamilyAura("player", D.FV_SHIELD)
    if state == false or (state and info and BR:Under(info.rem, info.dur)) then
        Add(list, { key = "special:" .. D.FV_SHIELD.key, cat = "shaman", icon = BR:SpellIcon(spell), label = "Shield",
            action = { type = "spell", spell = spell, unit = "player" }, tip = { spell = spell } })
    end
end

local function FvConsumables(list)
    local D = BR.Data
    local P = BR.pass
    local c = DB().consumables
    local en = c.enabled
    local show = BR:ShowCategory("consumables")
    local auraOK = not P.restricted and not P.aurasSecret and not P.pvp
    local raid = P.instanceType == "raid"

    if show and not P.pvp then
        if en.flask and auraOK then
            local state, info = BR:PlayerAuraSet(D.FLASK_BUFFS)
            if state == false or (state and info and BR:Under(info.rem, info.dur)) then
                local id, sub, missing = ResolveFlask()
                if not missing or raid then ItemEntry(list, "consumable:flask", "consumables", id, "Flask", sub, missing) end
            end
        end
        if en.elixir and auraOK then
            local state, info = BR:PlayerAuraSet(D.ELIXIR_BUFFS)
            if state == false or (state and info and BR:Under(info.rem, info.dur)) then
                local id = ResolveElixir()
                if id then ItemEntry(list, "consumable:elixir", "consumables", id, "Elixir", false, false) end
            end
        end
        if en.food and auraOK then
            local eating = false
            for icon in pairs(D.EATING_ICONS) do
                if BR:PlayerAuraIcon(icon) then eating = true end
            end
            local state, info = BR:FvWellFed("player")
            if eating and state ~= true then
                Add(list, { key = "consumable:food", cat = "consumables", icon = 133950, label = "Eating", eating = true,
                    tip = { text = "Eating..." } })
            elseif state == false or (state and info and BR:Under(info.rem, info.dur)) then
                local id, sub, missing = ResolveFood()
                ItemEntry(list, "consumable:food", "consumables", id, "Food", sub, missing)
            end
        end
        if en.weapon_enchant and not P.inCombat then
            for _, slot in ipairs({ 16, 17 }) do
                local cat = BR:WeaponCategory(slot)
                if cat then
                    local ok, _, temp = FvWeaponEnchants(slot)
                    if ok and (not temp or BR:Under(temp, D.FV_TEMP_TOTAL)) then
                        local id, sub, missing = ResolveWeapon(cat)
                        if id and (not missing or raid) then
                            ItemEntry(list, "consumable:weapon_enchant_" .. slot, "consumables", id,
                                slot == 16 and "Main" or "Off", sub, missing,
                                { macro = ("/use item:%d\n/use %d"):format(id, slot) })
                        end
                    end
                end
            end
        end
    end

    -- healthstones: a warlock in the group (or me), none in my bags
    if show and en.healthstone and P.inGroup then
        local warlock = BR.class == "WARLOCK"
        if (warlock or BR:ClassInGroup("WARLOCK", true)) and (warlock or not P.inCombat) then
            local n = 0
            for _, id in ipairs(D.HEALTHSTONES) do n = n + BR:ItemCount(id) end
            if n == 0 then
                local e = { key = "consumable:healthstone", cat = "consumables", icon = D.HEALTHSTONE_ICON,
                    label = "HS", tip = { item = D.HEALTHSTONES[#D.HEALTHSTONES - 2] } }
                local create = warlock and BR:HighestKnown(D.CREATE_HEALTHSTONES)
                if create then
                    e.action = { type = "spell", spell = create }
                elseif not warlock and DB().raidbuffs.request then
                    e.request = "Healthstones"
                    e.tipExtra = "Click: ask for healthstones in group chat."
                end
                Add(list, e)
            end
        end
    end
end

local function FvCollect(list)
    FvRaidBuffs(list)
    FvAuras(list)
    FvRogue(list)
    FvShaman(list)
    CollectPets(list)
    FvConsumables(list)
    return list
end

-------------------------------------------------------------------------------
-- Entry point
-------------------------------------------------------------------------------
-- reasons to show nothing at all
function BR:HardHidden()
    if not DB().reminders.enabled then return true end
    if UnitHasVehicleUI("player") or (IsMounted() and IsFlying and IsFlying()) then return true end
    if UnitIsDeadOrGhost("player") then return true end
    if IsResting() then return true end
    if C_PetBattles and Call(C_PetBattles.IsInBattle) then return true end
    return false
end

function BR:Collect()
    local list = {}
    self.nextExpiry = nil
    self:BeginPass()
    self.groupAuraWatch, self.cooldownWatch = false, false
    if self:HardHidden() then return list end
    if GUI.isForever then return FvCollect(list) end
    CollectRaidBuffs(list)
    CollectAuras(list)
    CollectRogue(list)
    CollectPaladin(list)
    CollectShaman(list)
    CollectPets(list)
    CollectConsumables(list)
    return list
end

-- sample reminders for Edit Mode / the options preview
function BR:PreviewList()
    local D = self.Data
    if GUI.isForever then
        return {
            { key = "preview:ai", cat = "raidbuffs", icon = self:SpellIcon(1459), label = "Intellect", badge = "14/20", important = true, tip = { spell = 1459 } },
            { key = "preview:flask", cat = "consumables", icon = self:ItemIcon(13510), label = "Flask", count = 1, tip = { item = 13510 } },
            { key = "preview:elixir", cat = "consumables", icon = self:ItemIcon(13452), label = "Elixir", count = 4, tip = { item = 13452 } },
            { key = "preview:food", cat = "consumables", icon = self:ItemIcon(13931), label = "Food", count = 0, countColor = RED, desat = true, tip = { item = 13931 } },
            { key = "preview:weapon", cat = "consumables", icon = self:ItemIcon(20749), label = "Main", count = 5, countColor = AMBER, tip = { item = 20749 } },
        }
    end
    return {
        { key = "preview:ai", cat = "raidbuffs", icon = self:SpellIcon(1459), label = "Intellect", badge = "14/20", important = true, tip = { spell = 1459 } },
        { key = "preview:flask", cat = "consumables", icon = self:ItemIcon(D.FLASKS[3].items[1]), label = "Flask", count = 3, quality = 2, tip = { item = D.FLASKS[3].items[1] } },
        { key = "preview:food", cat = "consumables", icon = self:ItemIcon(D.FOODS[5]), label = "Food", count = 0, countColor = RED, desat = true, tip = { item = D.FOODS[5] } },
        { key = "preview:weapon", cat = "consumables", icon = self:ItemIcon(243734), label = "Main", count = 5, countColor = AMBER, tip = { item = 243734 } },
        { key = "preview:rune", cat = "consumables", icon = self:ItemIcon(D.RUNE_ITEMS[1]), label = "Rune", count = 1, tip = { item = D.RUNE_ITEMS[1] } },
    }
end
