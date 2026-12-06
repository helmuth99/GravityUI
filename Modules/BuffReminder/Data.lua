-------------------------------------------------------------------------------
-- GravityUI v2 - Buff Reminder: static data
--   raid buffs, class auras / extras, consumables (Midnight + The War Within),
--   weapon enhancement items, potions, vantus runes.
-- Pure data; no frames, no events. Loaded right after BuffReminder.lua.
-------------------------------------------------------------------------------
local _, GUI = ...
local BR = GUI:GetModule("BuffReminder")
if not BR then return end

local D = {}
BR.Data = D

local function Set(list)
    local s = {}
    for _, v in ipairs(list) do s[v] = true end
    return s
end
D.Set = Set

-------------------------------------------------------------------------------
-- Raid buffs (order = display order)
--   benefit: nil = everyone, "int" / "ap" = only those who use it
-------------------------------------------------------------------------------
D.RAID_BUFFS = {
    { key = "motw",   class = "DRUID",   spell = 1126,   auras = { 1126, 432661 },     short = "Mark",      stat = "Versatility" },
    { key = "bshout", class = "WARRIOR", spell = 6673,   auras = { 6673 },             short = "Shout",     stat = "Attack Power", benefit = "ap" },
    { key = "fort",   class = "PRIEST",  spell = 21562,  auras = { 21562 },            short = "Fortitude", stat = "Stamina" },
    { key = "ai",     class = "MAGE",    spell = 1459,   auras = { 1459, 432778 },     short = "Intellect", stat = "Intellect", benefit = "int" },
    { key = "bronze", class = "EVOKER",  spell = 364342, short = "Bronze", stat = "Movement",
      auras = { 381732, 381741, 381746, 381748, 381749, 381750, 381751, 381752, 381753, 381754, 381756, 381757, 381758 } },
    { key = "sky",    class = "SHAMAN",  spell = 462854, auras = { 462854 },           short = "Skyfury",   stat = "Mastery" },
}
D.RAID_BUFF_BY_KEY = {}
for _, b in ipairs(D.RAID_BUFFS) do
    b.auraSet = Set(b.auras)
    D.RAID_BUFF_BY_KEY[b.key] = b
end

-- who profits from a filtered raid buff (spec IDs; class fallback when the spec is unknown)
D.BENEFIT_SPECS = {
    int = Set({ 62, 63, 64, 265, 266, 267, 256, 257, 258, 1467, 1468, 1473, 102, 105, 262, 264, 270, 65, 1480 }),
    ap  = Set({ 71, 72, 73, 259, 260, 261, 253, 254, 255, 250, 251, 252, 577, 581, 103, 104, 66, 70, 268, 269, 263 }),
}
D.BENEFIT_CLASSES = {
    int = Set({ "MAGE", "WARLOCK", "PRIEST", "DRUID", "SHAMAN", "MONK", "EVOKER", "PALADIN", "DEMONHUNTER" }),
    ap  = Set({ "WARRIOR", "ROGUE", "HUNTER", "DEATHKNIGHT", "PALADIN", "MONK", "DRUID", "DEMONHUNTER", "SHAMAN" }),
}
-- hybrid classes: role decides when only the class is known
D.BENEFIT_ROLE_EXCLUDE = {
    int = { PALADIN = { DAMAGER = true, TANK = true }, MONK = { DAMAGER = true, TANK = true }, DRUID = { TANK = true } },
    ap  = { PALADIN = { HEALER = true }, MONK = { HEALER = true }, DRUID = { HEALER = true }, SHAMAN = { HEALER = true } },
}

-------------------------------------------------------------------------------
-- Class auras
--   kind:  self     = buff on me (buffs)
--          stance   = shapeshift / stance bar entry must be active
--          form     = shapeshift form that is only reminded in combat
--          owncast  = my cast must sit on me or a group member (buffs)
--          beacon   = Holy Paladin beacon (action button overlay = missing)
--   ooc = never in combat, group / instance = only then, noPvP
-------------------------------------------------------------------------------
D.AURAS = {
    { key = "moonkin_form",      class = "DRUID",   spec = { [102] = true }, spell = 24858,  kind = "form", combatOnly = true, short = "Moonkin" },
    { key = "symbiotic",         class = "DRUID",   spell = 474750, buffs = { 474754 }, kind = "self", ooc = true, group = true, short = "Symbiotic" },
    { key = "battle_stance",     class = "WARRIOR", spec = { [71] = true }, spell = 386164, kind = "stance", short = "Stance" },
    { key = "berserk_stance",    class = "WARRIOR", spec = { [72] = true }, spell = 386196, kind = "stance", short = "Stance" },
    { key = "def_stance",        class = "WARRIOR", spec = { [73] = true }, spell = 386208, kind = "stance", short = "Stance" },
    { key = "shadowform",        class = "PRIEST",  spec = { [258] = true }, spell = 232698, buffs = { 232698, 194249, 185916 }, kind = "self", formFallback = true, short = "Shadowform" },
    { key = "devo_aura",         class = "PALADIN", spell = 465, buffs = { 465 }, worldBuffs = { 465, 32223, 317920 }, kind = "self", ooc = true, noPvP = true, short = "Aura" },
    { key = "bol",               class = "PALADIN", spec = { [65] = true }, spell = 53563,  kind = "beacon", notKnown = 200025, short = "Beacon" },
    { key = "bof",               class = "PALADIN", spec = { [65] = true }, spell = 156910, kind = "beacon", short = "Faith" },
    { key = "som",               class = "EVOKER",  spell = 369459, buffs = { 369459 }, kind = "owncast", group = true, instance = true, short = "Source" },
    { key = "blistering_scales", class = "EVOKER",  spell = 360827, buffs = { 360827 }, kind = "owncast", group = true, instance = true, short = "Scales" },
    { key = "bestow_weyrnstone", class = "EVOKER",  spec = { [1473] = true }, spell = 408233, buffs = { 410318 }, kind = "owncast", ooc = true, group = true, instance = true, short = "Weyrnstone" },
    { key = "timelessness",      class = "EVOKER",  spec = { [1473] = true }, spell = 412710, buffs = { 412710 }, kind = "owncast", ooc = true, group = true, instance = true, short = "Timeless" },
    { key = "soulstone",         class = "WARLOCK", spell = 20707, buffs = { 20707 }, kind = "owncast", ooc = true, cooldownGate = true, short = "Soulstone", category = "warlock" },
}
for _, a in ipairs(D.AURAS) do
    if a.buffs then a.buffSet = Set(a.buffs) end
end

-------------------------------------------------------------------------------
-- Class extras (poisons, rites, imbues, shields, pets)
-------------------------------------------------------------------------------
D.POISONS = {
    lethal    = { { key = "deadly", spell = 2823 }, { key = "amplifying", spell = 381664 },
                  { key = "instant", spell = 315584 }, { key = "wound", spell = 8679 } },
    nonlethal = { { key = "numbing", spell = 5761 }, { key = "atrophic", spell = 381637 }, { key = "crippling", spell = 3408 } },
}
D.POISON_DOUBLE = 381801          -- talent: two poisons of each kind

D.RITES = {
    { key = "rite_adj",  spell = 433583, enchant = 7144 },
    { key = "rite_sanc", spell = 433568, enchant = 7143 },
}

D.IMBUES = {
    { key = "flametongue", spell = 318038, enchant = 5400 },
    { key = "windfury",    spell = 33757,  enchant = 5401 },
    { key = "earthliving", spell = 382021, enchant = 6498 },
    { key = "tidecaller",  spell = 457481, enchant = 7528, shield = true },
    { key = "tstrike",     spell = 462757, enchant = 7587, shield = true },
}

D.ORBIT_TALENT = 383010
D.SHIELDS = {
    { key = "es_orbit",     spell = 974, buffs = { 383648 }, talent = true },
    { key = "ls_ws_orbit",  spell = 192106, waterSpec = 264, waterSpell = 52127, buffs = { 192106, 52127 }, talent = true },
    { key = "shield_basic", spell = 192106, waterSpec = 264, waterSpell = 52127, buffs = { 974, 192106, 52127 }, talent = false },
    { key = "es_ally",      spell = 974, buffs = { 974 }, ally = true },
}

-- learning any of these replaces weapon oils / stones
D.WEAPON_SPELLS = { 382021, 318038, 33757, 433583, 433568 }

D.PET = {
    HUNTER      = { spell = 883,   icon = 132161, label = "Pet" },
    WARLOCK     = { spell = 30146, icon = 136218, label = "Demon" },
    DEATHKNIGHT = { spell = 46584, icon = 1100170, label = "Ghoul", spec = 252 },
    MAGE        = { spell = 31687, icon = 135862, label = "Elemental", spec = 64, needKnown = 31687 },
}
D.HUNTER_NOPET_SPEC = 254
D.HUNTER_PET_TALENT = 1223323
D.SACRIFICE_TALENT, D.SACRIFICE_AURA = 108503, 196099
D.DEMONS = {
    { key = "felguard",   spell = 30146,  label = "Felguard" },
    { key = "imp",        spell = 688,    label = "Imp" },
    { key = "voidwalker", spell = 697,    label = "Voidwalker" },
    { key = "sayaad",     spell = 366222, label = "Sayaad" },
    { key = "felhunter",  spell = 691,    label = "Felhunter" },
}

-------------------------------------------------------------------------------
-- Consumables
-------------------------------------------------------------------------------
-- flasks: items in priority order (better quality first)
D.FLASKS = {
    { key = "blood_knights",         label = "Flask of the Blood Knights",  buff = 1235110, items = { 241325, 241324, 245931, 245930 } },
    { key = "magisters",             label = "Flask of the Magisters",      buff = 1235108, items = { 241323, 241322, 245933, 245932 } },
    { key = "shattered_sun",         label = "Flask of the Shattered Sun",  buff = 1235111, items = { 241327, 241326, 245929, 245928 } },
    { key = "thalassian_resistance", label = "Flask of Thalassian Resistance", buff = 1235057, items = { 241321, 241320, 245926, 245927 } },
    { key = "thalassian_horror",     label = "Vicious Thalassian Flask of Honor", buff = 1239355, items = { 241334 } },
}
D.FLASK_BUFFS = Set({ 1235110, 1235108, 1235111, 1235057, 1239355, 1235113, 1235114, 1235115, 1235116,
                      1236763, 1239755, 1236767, 432473, 432021, 431974, 431973, 431972, 431971 })
D.FLASK_ICON = 7548902

-- food: Well Fed is recognised by its icon (no stable buff IDs in Midnight)
D.WELL_FED_ICON = 136000
D.EATING_ICONS = Set({ 133950, 132805 })
D.FOOD_ICON = 136000
-- priority order for "best in bags": feasts, primary stat, secondary stat, small food
D.FOODS = {
    275269, 275268, 275267, 242745, 266996, 242744, 266985, 266986,
    275266, 275265, 275264, 242273, 242272, 255846, 255845, 255847,
    275259, 275263, 275262, 268679, 242747, 242751, 242746, 268680,
    275258, 275261, 275260, 242275, 242279, 242274, 255848,
    242750, 242759, 242755, 242749, 242758, 242754, 242753, 242757, 242752, 242756, 242748,
    242287, 242278, 242283, 242277, 242286, 242282, 242285, 242281, 242276, 242280, 242284,
    242766, 242760, 242761, 242767, 242762, 242764, 242768, 242763, 242765,
    242769, 242770, 242771, 242772, 242773, 242774, 242775, 242776,
    242288, 242289, 242295, 242290, 242292, 242296, 242291, 242293, 242294,
    242302, 242303, 242304, 242305, 242306, 242307, 242308, 242309,
}
D.FOOD_SET = Set(D.FOODS)

-- augment runes
D.RUNE_BUFFS = Set({ 1295329, 1264426, 1234969, 1242347, 453250, 393438, 347901, 367405 })
D.RUNE_ITEMS = { 259085, 243191, 274797 }
D.RUNE_ICON = 4549099

-- weapon enhancement (cat: BLADED / BLUNT / RANGED / NEUTRAL; items better quality first)
D.WEAPON_ITEMS = {
    { key = "thalassian_phoenix_oil",   label = "Thalassian Phoenix Oil",   cat = "NEUTRAL", items = { 243734, 243733 } },
    { key = "smugglers_enchanted_edge", label = "Smuggler's Enchanted Edge", cat = "NEUTRAL", items = { 243738, 243737 } },
    { key = "oil_of_dawn",              label = "Oil of Dawn",              cat = "NEUTRAL", items = { 243736, 243735 } },
    { key = "refulgent_weightstone",    label = "Refulgent Weightstone",    cat = "BLUNT",   items = { 237369, 237367 } },
    { key = "refulgent_whetstone",      label = "Refulgent Whetstone",      cat = "BLADED",  items = { 237371, 237370 } },
    { key = "laced_zoomshots",          label = "Laced Zoomshots",          cat = "RANGED",  items = { 257750, 257749 } },
    { key = "weighted_boomshots",       label = "Weighted Boomshots",       cat = "RANGED",  items = { 257752, 257751 } },
    -- The War Within (still accepted, lowest priority)
    { key = "ironclaw_whetstone",       label = "Ironclaw Whetstone",       cat = "BLADED",  items = { 222504, 222503, 222502 }, old = true },
    { key = "ironclaw_weightstone",     label = "Ironclaw Weightstone",     cat = "BLUNT",   items = { 222510, 222509, 222508 }, old = true },
    { key = "algari_mana_oil",          label = "Algari Mana Oil",          cat = "NEUTRAL", items = { 224107, 224106, 224105 }, old = true },
    { key = "oil_of_deep_toxins",       label = "Oil of Deep Toxins",       cat = "NEUTRAL", items = { 224113, 224112, 224111 }, old = true },
    { key = "oil_of_beledars_grace",    label = "Oil of Beledar's Grace",   cat = "NEUTRAL", items = { 224110, 224109, 224108 }, old = true },
    { key = "bubbling_wax",             label = "Bubbling Wax",             cat = "NEUTRAL", items = { 220156 }, old = true },
}
D.WEAPON_ICON = 7548985
D.WEAPON_ITEM_SET = {}
for _, w in ipairs(D.WEAPON_ITEMS) do
    for _, id in ipairs(w.items) do D.WEAPON_ITEM_SET[id] = w end
end

-- weapon item subclass -> category (classID 2)
D.WEAPON_CATEGORY = {
    [0] = "BLADED", [1] = "BLADED", [7] = "BLADED", [8] = "BLADED", [15] = "BLADED", [6] = "BLADED", [9] = "BLADED",
    [4] = "BLUNT", [5] = "BLUNT", [10] = "BLUNT", [13] = "BLUNT",
    [2] = "RANGED", [3] = "RANGED", [18] = "RANGED", [19] = "RANGED",
}

-- temporary weapon enchant ID -> item (personal frame / raid status)
D.ENCHANT_ITEM = {
    [8056] = 243738, [8055] = 243737, [8054] = 243736, [8053] = 243735, [8052] = 243734, [8051] = 243733,
    [7908] = 237369, [7907] = 237367, [7905] = 237371, [7904] = 237370,
    [7545] = 222504, [7544] = 222503, [7543] = 222502, [7551] = 222510, [7550] = 222509, [7549] = 222508,
    [7498] = 224113, [7497] = 224112, [7496] = 224111, [7495] = 224107, [7494] = 224106, [7493] = 224105,
    [7502] = 224110, [7501] = 224109, [7500] = 224108,
}
-- class enchants (count as "weapon enhanced" in the raid status)
D.ENCHANT_SPELL = { [5401] = 33757, [5400] = 318038, [6498] = 382021, [7528] = 457481, [7587] = 462757,
                    [7144] = 433583, [7143] = 433568 }

D.HEALTHSTONES = { 5512, 224464 }
D.HEALTHSTONE_ICON = 538745
D.CREATE_HEALTHSTONE = 6262

D.INKY_ITEM, D.INKY_BUFF, D.INKY_ICON = 124640, 185394, 136122
D.WHISTLE_ITEM, D.WHISTLE_ICON = 193718, 134157
D.WHISTLE_BUFFS = Set({ 389581, 383798 })
D.RUNEFORGE_ICON = 135957

-- potions (ready check frame; best first)
D.DAMAGE_POTIONS = {
    271887, 271886, 274764, 274763, 271890, 271889, 274766, 274765,
    241309, 241308, 245898, 245897, 241293, 241292, 245911, 245910, 241289, 241288, 245903, 245902,
    241297, 241296, 245901, 245900, 241295, 241294, 245905, 245904,
    212265, 212264, 212263, 212971, 212970, 212969, 212259, 212258, 212257, 212262, 212261, 212260,
}
D.MANA_POTIONS = { 241301, 241300, 245917, 245916, 241287, 241286 }
D.HEAL_POTIONS = {
    271884, 271883, 241305, 241304, 241299, 241298, 241307, 241306,
    244839, 244838, 244835, 244849, 212244, 212243, 212242, 211880, 211879, 211878,
}
D.POTION_ICON, D.HEAL_POTION_ICON = 7548911, 7548909

-- vantus runes: instanceID -> items (best first); buff IDs
D.VANTUS_ITEMS = {
    [2912] = { 245880, 245879 }, [2913] = { 245880, 245879 }, [2939] = { 245880, 245879 },
    [3004] = { 272195, 272194 },
    [1273] = { 226036, 226035, 226034 }, [1296] = { 232937, 232936, 232935 },
    [1301] = { 244149, 244148, 244147 }, [2810] = { 244149, 244148, 244147 },
}
D.VANTUS_BUFFS = Set({
    1303170, 1303171, 1303164, 1303166,
    1276687, 1276688, 1276691, 1276698, 1276704, 1276705, 1276708, 1276709, 1276711, 1276712, 1276714, 1276715,
    1276685, 1276686, 1276666, 1276669, 1276682, 1276683,
    1236892, 1236900, 1236893, 1236901, 1236894, 1236902, 1236895, 1236903, 1236896, 1236904, 1236897, 1236905,
    1236898, 1236906, 1236899, 1236907,
    472541, 472604, 472596, 472602, 472595, 472601, 472597, 472603, 472592, 472598, 472594, 472600, 472593, 472599, 472521, 472591,
    457610, 458701, 458702, 458703, 458704, 458705, 458706, 458707,
})
D.VANTUS_ICON = 5976918

-------------------------------------------------------------------------------
-- Where a section shows (instance buckets) - order = options order
-------------------------------------------------------------------------------
D.BUCKETS = {
    { key = "open_world",        label = "Open world" },
    { key = "raid_mythic",       label = "Mythic raid" },
    { key = "raid_heroic",       label = "Heroic raid" },
    { key = "raid_normal_lfr",   label = "Normal / LFR raid" },
    { key = "dungeon_mythic",    label = "Mythic / M+ dungeon" },
    { key = "dungeon_nonmythic", label = "Normal / Heroic dungeon" },
    { key = "timewalking",       label = "Timewalking" },
    { key = "delve",             label = "Delves" },
    { key = "lair",              label = "Lairs (world tier)" },
    { key = "scenario",          label = "Scenarios" },
    { key = "in_combat",         label = "In combat" },
}

-- reminder categories that own a "where" table + sound
D.CATEGORIES = {
    { key = "raidbuffs",   label = "Raid Buffs" },
    { key = "auras",       label = "Class Auras" },
    { key = "consumables", label = "Consumables" },
    { key = "rogue",       label = "Rogue Poisons" },
    { key = "paladin",     label = "Paladin Rites" },
    { key = "shaman",      label = "Shaman Imbues & Shields" },
    { key = "pets",        label = "Pets" },
    { key = "warlock",     label = "Warlock" },
}
