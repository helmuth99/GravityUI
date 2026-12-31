-------------------------------------------------------------------------------
-- GravityUI - Buff Reminder: static data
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
for _, b in ipairs(D.RAID_BUFFS) do
    b.auraSet = Set(b.auras)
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
D.FLASK_BUFFS = Set({ 1235110, 1235108, 1235111, 1235057, 1239355, 1235113, 1235114, 1235115,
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

-- augment runes
D.RUNE_BUFFS = Set({ 1295329, 1264426, 1234969, 1242347, 453250, 393438, 347901, 367405 })
D.RUNE_ITEMS = { 259085, 243191, 274797, 289753 }   -- 289753 Radiant Augment Rune (12.2; buff ID still unknown)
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
    288946, 288945,                                                 -- Transcendent Silvermoon Health Potion (12.2)
    271884, 271883, 241305, 241304, 241299, 241298, 241307, 241306,
    244839, 244838, 244835, 244849, 212244, 212243, 212242, 211880, 211879, 211878,
}
D.POTION_ICON, D.HEAL_POTION_ICON = 7548911, 7548909

-- vantus runes: instance map ID (GetInstanceInfo) -> items (best first); buff IDs
D.VANTUS_ITEMS = {
    [2912] = { 245880, 245879 }, [2913] = { 245880, 245879 }, [2939] = { 245880, 245879 },
    [3004] = { 272195, 272194 },
    [3051] = { 288940, 288939 },      -- The Worldcore (12.2): Vantus Rune: Shadow
    [2657] = { 226036, 226035, 226034 }, [2769] = { 232937, 232936, 232935 },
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

-------------------------------------------------------------------------------
-- WoW Forever: classic catalogue (replaces the tables above on that client)
--   Spells have ranks there. A family lists every rank / group version
--   (auraSet) and the spells whose names cover all of them (names); casts
--   use the highest known rank (BR:HighestKnown). Item / spell IDs: WoW
--   Forever 1.60 (classic IDs plus the client's own additions).
-------------------------------------------------------------------------------
if GUI.isForever then
    local function Icon(item)
        local ok, v = pcall(C_Item.GetItemIconByID, item)
        if ok and type(v) == "number" and not (issecretvalue and issecretvalue(v)) then return v end
        return 134400
    end
    local function Join(...)
        local out = {}
        for i = 1, select("#", ...) do
            local t = select(i, ...)
            if t then for _, v in ipairs(t) do out[#out + 1] = v end end
        end
        return out
    end
    -- raid buff family: single / group = trainable ranks (lowest first), ids = every spell giving it
    local function Buff(b)
        b.spell = b.single[1]
        b.auras = Join(b.ids, b.single, b.group)
        b.auraSet = Set(b.auras)
        return b
    end
    -- class aura: lines = alternatives (any of them counts), ranks lowest first;
    -- the first rank of each line names the line, also = extra versions (group / NPC)
    local function Lines(a)
        a.kind = "self"
        a.names, a.auras = {}, {}
        for _, line in ipairs(a.lines) do
            a.names[#a.names + 1] = line[1]
            for _, id in ipairs(line) do a.auras[#a.auras + 1] = id end
        end
        for _, id in ipairs(a.also or {}) do
            a.names[#a.names + 1] = id
            a.auras[#a.auras + 1] = id
        end
        a.auraSet = Set(a.auras)
        a.spell = a.lines[1][1]
        return a
    end

    local MANA = Set({ "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "SHAMAN", "WARLOCK" })

    -- group buffs: not readable in combat there (reminders keep the last state)
    D.RAID_BUFFS = {
        Buff({ key = "motw", class = "DRUID", short = "Mark", stat = "Armor, attributes and resistances",
               names = { 1126, 21849 }, single = { 1126, 5232, 6756, 5234, 8907, 9884, 9885 }, group = { 21849, 21850 },
               ids = { 5286, 5287, 8908, 16878, 24752, 364163, 1291335, 1310503 } }),
        Buff({ key = "bshout", class = "WARRIOR", short = "Shout", stat = "Attack Power (party, 2 min)", selfOnly = true,
               names = { 6673 }, single = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 }, group = {},
               ids = { 9128, 24438, 25101, 26043, 26099, 27578 } }),
        Buff({ key = "fort", class = "PRIEST", short = "Fortitude", stat = "Stamina",
               names = { 1243, 21562 }, single = { 1243, 1244, 1245, 2791, 10937, 10938 }, group = { 21562, 21564 },
               ids = { 10939, 10940, 13864, 23947, 23948, 450086 } }),
        Buff({ key = "ai", class = "MAGE", short = "Intellect", stat = "Intellect", benefit = "mana",
               names = { 1459, 23028 }, single = { 1459, 1460, 1461, 10156, 10157 }, group = { 23028 },
               ids = { 13326, 16876, 364161 } }),
        Buff({ key = "spirit", class = "PRIEST", short = "Spirit", stat = "Spirit (talent)", benefit = "mana", talent = true,
               names = { 14752, 27681 }, single = { 14752, 14818, 14819, 27841 }, group = { 27681 },
               ids = { 16875 } }),
        Buff({ key = "shadowprot", class = "PRIEST", short = "Shadow Prot.", stat = "Shadow resistance",
               names = { 976, 27683 }, single = { 976, 10957, 10958 }, group = { 27683 }, ids = {} }),
    }
    D.BENEFIT_SPECS = { mana = {} }
    D.BENEFIT_CLASSES = { mana = MANA }
    D.BENEFIT_ROLE_EXCLUDE = { mana = {} }

    -- class buffs on myself (any line counts; the click casts the line seen last,
    -- else the first line known)
    D.AURAS = {
        Lines({ key = "fv_blessing", class = "PALADIN", short = "Blessing", ooc = true,
                lines = { { 19742, 19850, 19852, 19853, 19854, 25290 },          -- Wisdom
                          { 20217 },                                             -- Kings
                          { 19740, 19834, 19835, 19836, 19837, 19838, 25291 },   -- Might
                          { 19977, 19978, 19979 },                               -- Light
                          { 20911, 20912, 20913, 20914 },                        -- Sanctuary
                          { 1038 } },                                            -- Salvation
                also = { 25894, 25918, 25898, 1213408, 25782, 25916, 25890, 25899, 25895, 1912 } }),
        Lines({ key = "fv_pala_aura", class = "PALADIN", short = "Aura", ooc = true, noPvP = true,
                lines = { { 465, 10290, 643, 10291, 1032, 10292, 10293 },        -- Devotion
                          { 7294, 10298, 10299, 10300, 10301 },                  -- Retribution
                          { 19746 },                                             -- Concentration
                          { 20218 },                                             -- Sanctity
                          { 19876, 19895, 19896 }, { 19888, 19897, 19898 }, { 19891, 19899, 19900 } } }),
        Lines({ key = "fv_rfury", class = "PALADIN", short = "Fury", ooc = true, lines = { { 25780 } } }),
        Lines({ key = "fv_inner_fire", class = "PRIEST", short = "Inner Fire", ooc = true,
                lines = { { 588, 7128, 602, 1006, 10951, 10952 } } }),
        Lines({ key = "shadowform", class = "PRIEST", short = "Shadowform", formFallback = true, lines = { { 15473 } } }),
        Lines({ key = "fv_mage_armor", class = "MAGE", short = "Armor", ooc = true,
                lines = { { 6117, 22782, 22783 },                                -- Mage Armor
                          { 7302, 7320, 10219, 10220 },                          -- Ice Armor
                          { 168, 7300, 7301 } } }),                              -- Frost Armor
        Lines({ key = "fv_demon_armor", class = "WARLOCK", short = "Armor", ooc = true,
                lines = { { 706, 1086, 11733, 11734, 11735 }, { 687, 696 } } }),
        Lines({ key = "fv_aspect", class = "HUNTER", short = "Aspect",
                lines = { { 13165, 14318, 14319, 14320, 14321, 14322, 25296 },   -- Hawk
                          { 13163 },                                             -- Monkey
                          { 34074, 415423 }, { 5118 }, { 13159 }, { 20043, 20190 },
                          { 13161, 1299445, 1299446, 1299447 }, { 469145 } } }),
        Lines({ key = "fv_trueshot", class = "HUNTER", short = "Trueshot",
                lines = { { 19506, 20905, 20906 } }, also = { 1299346, 1299348 } }),
        Lines({ key = "fv_thorns", class = "DRUID", short = "Thorns", ooc = true,
                lines = { { 467, 782, 1075, 8914, 9756, 9910 } } }),
    }

    -- rogue poisons are items on the weapon (imbue); items best first
    D.FV_POISON_SKILL = 2842
    D.FV_POISONS = {
        instant     = { label = "Instant Poison",      items = { 8928, 8927, 8926, 6950, 6949, 6947 } },
        deadly      = { label = "Deadly Poison",       items = { 20844, 8985, 8984, 2893, 2892 } },
        wound       = { label = "Wound Poison",        items = { 10922, 10921, 10920, 10918 } },
        crippling   = { label = "Crippling Poison",    items = { 3776, 3775 } },
        mindnumbing = { label = "Mind-numbing Poison", items = { 9186, 6951, 5237 } },
    }
    D.FV_POISON_KEYS = { "instant", "deadly", "wound", "crippling", "mindnumbing" }
    D.FV_POISON_ORDER = { [16] = { "instant", "deadly", "wound", "crippling", "mindnumbing" },
                          [17] = { "deadly", "instant", "crippling", "wound", "mindnumbing" } }
    D.FV_POISON_TOTAL = 1800
    -- shaman weapon imbues (main hand) and Lightning Shield
    D.FV_IMBUES = {
        { key = "windfury",    spells = { 8232, 8235, 10486, 16362 } },
        { key = "flametongue", spells = { 8024, 8027, 8030, 16339, 16341, 16342 } },
        { key = "frostbrand",  spells = { 8033, 8038, 10456, 16355, 16356 } },
        { key = "rockbiter",   spells = { 8017, 8018, 8019, 10399, 16314, 16315, 16316 } },
    }
    D.FV_IMBUE_TOTAL = 300
    D.FV_SHIELD = Lines({ key = "shield_basic", short = "Shield", lines = { { 324, 325, 905, 945, 8134, 10431, 10432 } },
                          also = { 408510 } })
    D.WEAPON_SPELLS = {}     -- imbues and temporary enchants are separate there

    D.PET = {
        HUNTER  = { spell = 883, icon = 132161, label = "Pet" },
        WARLOCK = { spell = 688, icon = 136218, label = "Demon" },
    }
    D.SACRIFICE_TALENT = 18788
    D.SACRIFICE_AURAS = { 18789, 18790, 18791, 18792 }
    D.DEMONS = {
        { key = "imp",        spell = 688, label = "Imp" },
        { key = "voidwalker", spell = 697, label = "Voidwalker" },
        { key = "sayaad",     spell = 712, label = "Succubus" },
        { key = "felhunter",  spell = 691, label = "Felhunter" },
    }

    -- flasks (raid consumables)
    D.FLASKS = {
        { key = "titans",    label = "Flask of the Titans",           buff = 17626, items = { 13510 } },
        { key = "wisdom",    label = "Flask of Distilled Wisdom",     buff = 17627, items = { 13511 } },
        { key = "supreme",   label = "Flask of Supreme Power",        buff = 17628, items = { 13512 } },
        { key = "chromatic", label = "Flask of Chromatic Resistance", buff = 17629, items = { 13513 } },
    }
    D.FLASK_BUFFS = Set({ 17626, 17627, 17628, 17629 })
    D.FLASK_ICON = Icon(13510)

    -- elixirs (no battle / guardian split there: any elixir counts); item, aura - best first
    D.ELIXIRS = {
        { 13452, 17538 }, { 9206, 11405 }, { 13454, 17539 }, { 9264, 11474 }, { 21546, 1310077 },
        { 17708, 21920 }, { 250343, 1250972 }, { 13447, 17535 }, { 9179, 11396 }, { 20007, 24363 },
        { 13445, 11348 }, { 3825, 3593 }, { 9187, 11334 }, { 9155, 11390 }, { 12820, 17038 }, { 246948, 17038 },
        { 250328, 1250918 }, { 250351, 1250986 }, { 250350, 1250985 }, { 250342, 1250971 }, { 250341, 1250948 },
        { 250333, 1250926 }, { 250332, 1250925 }, { 250331, 1250924 }, { 250330, 1250922 }, { 250335, 1250931 },
        { 250334, 1250928 }, { 250329, 1250920 }, { 250348, 1250981 }, { 250338, 1250941 }, { 250336, 1250932 },
        { 20004, 24361 }, { 8951, 11349 }, { 8949, 11328 }, { 6373, 7844 }, { 3826, 3223 }, { 6662, 8212 },
        { 3389, 3220 }, { 3391, 3164 }, { 3390, 3160 }, { 3388, 3222 }, { 2458, 2378 }, { 2457, 2374 },
        { 2454, 2367 }, { 5997, 673 }, { 3382, 3219 },
    }
    D.ELIXIR_ITEMS, D.ELIXIR_BUFFS = {}, {}
    for _, e in ipairs(D.ELIXIRS) do
        D.ELIXIR_ITEMS[#D.ELIXIR_ITEMS + 1] = e[1]
        D.ELIXIR_BUFFS[e[2]] = true
    end
    D.ELIXIR_ICON = Icon(13452)
    -- the "augment rune" slot of the ready check / raid status shows the elixir there
    D.RUNE_BUFFS, D.RUNE_ITEMS, D.RUNE_ICON, D.RUNE_LABEL = D.ELIXIR_BUFFS, D.ELIXIR_ITEMS, D.ELIXIR_ICON, "Elixir"

    -- food: Well Fed (icon or name) plus food buffs with names of their own
    D.FOOD_BUFFS = { 18192, 18194, 22730, 25661, 18125, 18141 }
    D.WELL_FED_FAMILY = { names = { 19705 }, auraSet = Set(Join({ 19705 }, D.FOOD_BUFFS)) }
    D.FOODS = {
        21023, 20452, 13928, 18254, 13931, 13932, 13927, 12218, 12216, 18045, 13810, 13813,
        13851, 17222, 12215, 12214, 12213, 12212, 12210, 6038, 3729, 3728, 3727, 4457, 12224,
        5527, 3666, 3726, 3663, 3662, 4594, 5476, 5477, 5479, 5480, 12209, 2687, 2684, 724,
        3220, 1017, 2888, 5474, 6888, 5472, 2680,
    }

    -- temporary weapon enchants (oils / stones); best first
    D.WEAPON_ITEMS = {
        { key = "brilliant_wizard_oil", label = "Brilliant Wizard Oil",         cat = "NEUTRAL", items = { 20749 } },
        { key = "brilliant_mana_oil",   label = "Brilliant Mana Oil",           cat = "NEUTRAL", items = { 20748 } },
        { key = "elemental_stone",      label = "Elemental Sharpening Stone",   cat = "NEUTRAL", items = { 18262, 287980 } },
        { key = "dense_sharpening",     label = "Dense Sharpening Stone",       cat = "BLADED",  items = { 12404 } },
        { key = "dense_weightstone",    label = "Dense Weightstone",            cat = "BLUNT",   items = { 12643 } },
        { key = "blessed_wizard_oil",   label = "Blessed Wizard Oil",           cat = "NEUTRAL", items = { 23123 } },
        { key = "consecrated_stone",    label = "Consecrated Sharpening Stone", cat = "NEUTRAL", items = { 23122 } },
        { key = "wizard_oil",           label = "Wizard Oil",                   cat = "NEUTRAL", items = { 20750, 287979, 20746, 20744 } },
        { key = "mana_oil",             label = "Mana Oil",                     cat = "NEUTRAL", items = { 20747, 20745 } },
        { key = "sharpening_stone",     label = "Sharpening Stone",             cat = "BLADED",  items = { 7964, 2871, 2863, 287978, 2862 } },
        { key = "weightstone",          label = "Weightstone",                  cat = "BLUNT",   items = { 7965, 3241, 3240, 3239 } },
        { key = "shadow_oil",           label = "Shadow Oil",                   cat = "NEUTRAL", items = { 3824 } },
        { key = "frost_oil",            label = "Frost Oil",                    cat = "NEUTRAL", items = { 3829 } },
    }
    D.WEAPON_ICON = Icon(20749)
    D.WEAPON_ITEM_SET = {}
    for _, w in ipairs(D.WEAPON_ITEMS) do
        for _, id in ipairs(w.items) do D.WEAPON_ITEM_SET[id] = w end
    end
    D.FV_TEMP_TOTAL = 1800
    D.FISHING_POLE = 20
    D.ENCHANT_ITEM, D.ENCHANT_SPELL = {}, {}

    -- healthstones (Major .. Minor, each with the two improved stones); create spells lowest first
    D.HEALTHSTONES = { 9421, 19012, 19013, 5510, 19010, 19011, 5509, 19008, 19009, 5511, 19006, 19007, 5512, 19004, 19005 }
    D.HEALTHSTONE_ICON = Icon(5512)
    D.CREATE_HEALTHSTONES = { 6201, 6202, 5699, 11729, 11730 }

    -- potions (ready check): rage potions for the "combat potion" slot, mana potions for mana users
    D.DAMAGE_POTIONS = { 13442, 5633, 5631 }
    D.MANA_POTIONS = { 13444, 13443, 6149, 3827, 3385, 2455 }
    D.HEAL_POTIONS = { 13446, 3928, 1710, 929, 858, 118 }
    D.POTION_ICON, D.HEAL_POTION_ICON = Icon(13444), Icon(13446)

    D.VANTUS_ITEMS, D.VANTUS_BUFFS = {}, {}

    D.BUCKETS = {
        { key = "open_world",        label = "Open world" },
        { key = "raid_normal_lfr",   label = "Raids" },
        { key = "dungeon_nonmythic", label = "Dungeons" },
        { key = "in_combat",         label = "In combat" },
    }
end
