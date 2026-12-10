-------------------------------------------------------------------------------
-- GravityUI - Buff Reminder: options
-- Section builders (B.*) feed the options page (Reminders | Ready Check |
-- Raid Status) AND the Edit Mode panels of the three movers, so both always
-- edit the same values. Every getter resolves the profile lazily.
-------------------------------------------------------------------------------
local _, GUI = ...
local BR = GUI:GetModule("BuffReminder")
if not BR then return end

local W = GUI.Widgets
local T = GUI.Theme
local U = GUI.Utils

local function DB() return BR.DB() end

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local SHAPES = Items({ { "square", "Square (zoomed)" }, { "none", "Square (full icon)" }, { "cropped", "Cropped (wide)" }, { "circle", "Circle" } })
local BORDERS = Items({ { "pixel", "Pixel border" }, { "shadow", "Pixel border + shadow" }, { "none", "No border" } })
local GROW = Items({ { "CENTER", "Grow centered" }, { "RIGHT", "Grow right" }, { "LEFT", "Grow left" } })
local STRATA = Items({ { "BACKGROUND", "Background" }, { "LOW", "Low" }, { "MEDIUM", "Medium" }, { "HIGH", "High" },
                       { "DIALOG", "Dialog" }, { "FULLSCREEN", "Fullscreen" }, { "TOOLTIP", "Tooltip" } })
local TEXT_ANCHORS = Items({ { "BOTTOM", "Below the icon" }, { "TOP", "Above the icon" }, { "CENTER", "On the icon" },
                             { "LEFT", "Left of the icon" }, { "RIGHT", "Right of the icon" } })
local GLOWS = Items({ { "none", "None" }, { "button", "Action button glow" }, { "pixel", "Pixel lines" },
                      { "autocast", "Auto-cast sparkles" }, { "proc", "Proc glow (animated)" } })
local GLOW_COLORS = Items({ { "default", "Default colors" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local AUTOSHOW = Items({ { "always", "Every ready check" }, { "leader", "Only as leader / assistant" }, { "never", "Never (open manually)" } })
local SORTS = Items({ { "group", "Raid group" }, { "name", "Name" }, { "class", "Class" }, { "missing", "Most missing first" } })
local ANNOUNCE = Items({ { "auto", "Automatic (instance / raid / party)" }, { "raid", "Raid" }, { "party", "Party" }, { "instance", "Instance" } })

-- lazy refs + getters / setters
local function Ref(...)
    local path = { ... }
    return function()
        local t = DB()
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end
local function Apply() BR:Apply() end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k) return function(v) ref()[k] = v; Apply() end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k) return function(r, g, b, a) ref()[k] = { r, g, b, a or 1 }; Apply() end end

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

local function ClassName(class)
    local n = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class
    return U.Colorize(n, U.ClassColor(class))
end

local function SoundItems()
    local out = { { value = "None", text = "None" } }
    for _, it in ipairs(W:MediaItems("sound")) do out[#out + 1] = it end
    return out
end

-- minutes slider text: 0 has its own meaning ("Off" / "Expired")
local function MinFmt(zero)
    return function(v)
        v = tonumber(v) or 0
        if v == 0 and zero then return zero end
        return string.format("%d min", v)
    end
end

local function TextSection(L, title, ref, withColor, anchors)
    local S = L:Section(title)
    local function On() return ref().show end
    S:Toggle("Show", Get(ref, "show"), Set(ref, "show"))
    if withColor then S:DependsOn(S:Color("Color", CGet(ref, "color"), CSet(ref, "color"), true), On) else S:Skip() end
    S:DependAll(On,
        S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font"),
            "Global font = the theme font (Global Settings > Theme)."),
        S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline")),
        S:Slider("Font size", 6, 32, 1, Get(ref, "size"), Set(ref, "size")))
    if anchors then S:DependsOn(S:Dropdown("Position", TEXT_ANCHORS, Get(ref, "anchor"), Set(ref, "anchor")), On) else S:Skip() end
    S:DependAll(On,
        S:Slider("Offset X", -50, 50, 1, Get(ref, "x"), Set(ref, "x")),
        S:Slider("Offset Y", -50, 50, 1, Get(ref, "y"), Set(ref, "y")))
    return S
end

-------------------------------------------------------------------------------
-- Builders
-------------------------------------------------------------------------------
local B = {}
BR.OptionBuilders = B

function B.Module(L)
    local S = L:Section("Buff Reminder")
    S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end, nil,
        "The reminder bar, the ready check bar and the raid status window can be moved there (with sample data).")
    S:Button(nil, "Test ready check", function() BR:TestReadyCheck() end, nil,
        "Shows the ready check bar, the raid status window (sample players) and the low mana warning.")
    S:Button(nil, "Open raid status", function() BR:ToggleRaidStatus() end, nil, "Also: /gbr raid")
end

function B.Reminders(L)
    local ref = Ref("reminders")
    local S = L:Section("Reminders")
    S:Toggle("Show reminders", Get(ref, "enabled"), Set(ref, "enabled"), "The reminder bar for missing buffs and consumables.")
    local function On() return ref().enabled end
    S:DependsOn(S:Toggle("Show tooltips", Get(ref, "tooltips"), Set(ref, "tooltips")), On)
    S:DependsOn(S:Slider("Show below", 0, 60, 1, Get(ref, "showUnder"), Set(ref, "showUnder"),
        "Remind when a buff has less time left than this. 0 = only when it expired. Not used in combat or during a Mythic+ key.",
        MinFmt("Expired")), On)
    if GUI.isForever then
        S:Skip()     -- no Mythic+ keys on WoW Forever
    else
        S:DependsOn(S:Slider("Show below before a key", 0, 60, 1, Get(ref, "showUnderPreKey"), Set(ref, "showUnderPreKey"),
            "Used in a Mythic dungeon before the key starts (until the first pull) - high enough to last the whole key.",
            MinFmt("Expired")), On)
    end
    S:DependsOn(S:Toggle("Important buffs on the cursor", Get(ref, "cursor"), Set(ref, "cursor"),
        "Raid buffs you can cast and Paladin beacons follow the mouse cursor instead of sitting in the bar (display only)."), On)
    S:DependsOn(S:Toggle("Cursor only in combat", Get(ref, "cursorCombatOnly"), Set(ref, "cursorCombatOnly")),
        function() return ref().enabled and ref().cursor end)
    S:DependsOn(S:Toggle("Combat click hint", Get(ref, "combatHint"), Set(ref, "combatHint"),
        "Clicking a reminder in combat shows \"Click to use is disabled in combat\"."), On)
    S:Skip()
    Note(S, "Left-click a reminder to apply it (out of combat). Middle-click hides it until the next loading screen. "
        .. "Reminders never show in rested areas, on flying mounts, in vehicles or while dead.")
    if GUI.isForever then
        Note(S, "WoW Forever: buffs of the highest rank you know are cast. Group buffs cannot be read in combat there: "
            .. "in combat the raid buff reminders keep the state from before the pull.")
    end
end

function B.Display(L)
    local ref = Ref("display")
    local S = L:Section("Icons")
    S:Slider("Icon size", 16, 120, 1, Get(ref, "size"), Set(ref, "size"))
    S:Dropdown("Icon shape", SHAPES, Get(ref, "shape"), Set(ref, "shape"))
    S:Slider("Icon zoom", 0, 0.2, 0.01, Get(ref, "zoom"), Set(ref, "zoom"), "Cuts Blizzard's built-in icon edge.", W.PCT)
    S:DependsOn(S:Slider("Crop", 5, 40, 1, Get(ref, "crop"), Set(ref, "crop"),
        "Cropped shape only: percent of the height cut away.", "%d%%"), function() return ref().shape == "cropped" end)
    S:Dropdown("Grow direction", GROW, Get(ref, "grow"), Set(ref, "grow"))
    S:Slider("Spacing", 0, 50, 1, Get(ref, "spacing"), Set(ref, "spacing"), nil, W.PX)
    S:Dropdown("Frame strata", STRATA, Get(ref, "strata"), Set(ref, "strata"), W.TIP_STRATA)
    S:Slider("Opacity", 0, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha"), nil, W.PCT)
    local bref = Ref("display", "border")
    S = L:Section("Border")
    S:Dropdown("Border style", BORDERS, Get(bref, "style"), Set(bref, "style"))
    S:DependAll(function() return bref().style ~= "none" end,
        S:Slider("Border size", 0, 6, 1, Get(bref, "size"), Set(bref, "size"), "Physical pixels.", W.PX),
        S:Color("Border color", CGet(bref, "color"), CSet(bref, "color"), true))
    local gref = Ref("display", "glow")
    S = L:Section("Glow")
    S:Dropdown("Glow type", GLOWS, Get(gref, "type"), Set(gref, "type"), "Glow on every reminder (not while eating).")
    S:DependsOn(S:Dropdown("Glow color", GLOW_COLORS, Get(gref, "colorMode"), Set(gref, "colorMode")),
        function() return gref().type ~= "none" end)
    S:DependsOn(S:Color("Custom glow color", CGet(gref, "color"), CSet(gref, "color"), true),
        function() return gref().type ~= "none" and gref().colorMode == "custom" end)
end

function B.Texts(L)
    TextSection(L, "Name", Ref("display", "name"), true, true)
    local S = TextSection(L, "Item Count", Ref("display", "count"), false, false)
    Note(S, "Bag count of the item a click uses (red 0 = not in your bags, amber = substitute), or how many group members have your raid buff.")
end

local function WhereSection(L, cat, title)
    local ref = Ref("where", cat)
    local S = L:Section(title or "Where to Show")
    for _, b in ipairs(BR.Data.BUCKETS) do
        S:Toggle(b.label, function() return ref()[b.key] ~= false end, function(v) ref()[b.key] = v and true or false; Apply() end)
    end
    S:Dropdown("Sound when it appears", SoundItems, function() return DB().sounds[cat] end,
        function(v) DB().sounds[cat] = v; BR:PlayCategorySound(cat) end, "Plays once when a reminder of this group appears.")
    Note(S, "Rested areas always stay hidden. PvP instances have no setting of their own (class extras only).")
end

local function EntryGrid(L, title, tbl, entries)
    local ref = Ref(tbl, "enabled")
    local S = L:Section(title)
    for _, e in ipairs(entries) do
        S:Toggle(e.label, function() return ref()[e.key] and true or false end,
            function(v) ref()[e.key] = v and true or false; Apply() end, e.tip)
    end
    return S
end

function B.RaidBuffs(L)
    local entries = {}
    for _, b in ipairs(BR.Data.RAID_BUFFS) do
        entries[#entries + 1] = { key = b.key, label = BR:SpellName(b.spell) .. "  " .. ClassName(b.class),
            tip = b.stat .. (b.benefit and " - only reminded for players who use it." or "") }
    end
    EntryGrid(L, "Raid Buffs", "raidbuffs", entries)
    local ref = Ref("raidbuffs")
    local S = L:Section("Show When")
    S:Toggle("Others miss my buff", Get(ref, "othersMissing"), Set(ref, "othersMissing"),
        "You can cast it: remind when a group member in range misses it (badge = have / total).")
    S:Toggle("I miss someone else's buff", Get(ref, "iAmMissing"), Set(ref, "iAmMissing"),
        "Only when a group member of that class is present and in range.")
    S:Toggle("Click to request a buff", Get(ref, "request"), Set(ref, "request"),
        "Left-click on a buff you miss (or on healthstones) asks for it in group chat (10 s cooldown).")
    S:DependsOn(S:Edit("Request text", Get(ref, "requestText"), function(v) ref().requestText = U.Trim(v or ""); Apply() end, true,
        "Empty = \"<spell> please!\". Use [spell] for the spell name, e.g. \"[spell] pls :)\"."),
        function() return ref().request end)
    WhereSection(L, "raidbuffs")
end

function B.Auras(L)
    local entries = {}
    for _, a in ipairs(BR.Data.AURAS) do
        if a.key ~= "soulstone" then
            local tip
            if a.kind == "form" then tip = "Only in combat, while you are not in this form." end
            if a.kind == "owncast" then tip = "Your own cast must be on a group member (in instances, out of restricted moments)." end
            if a.kind == "beacon" then tip = "Holy: shown while the beacon is not applied (grouped content)." end
            entries[#entries + 1] = { key = a.key, label = BR:SpellName(a.spell) .. "  " .. ClassName(a.class), tip = tip }
        end
    end
    EntryGrid(L, "Class Auras", "auras", entries)
    WhereSection(L, "auras")
end

-- WoW Forever: poisons are items, shaman imbues ranked spells, no rites / Earth Shield orbit
local function SpecialsForever(L)
    local spec = Ref("specials", "enabled")
    local function Toggles(S, list)
        for _, e in ipairs(list) do
            S:Toggle(e.label, function() return spec()[e.key] and true or false end,
                function(v) spec()[e.key] = v and true or false; Apply() end, e.tip)
        end
    end
    local D = BR.Data
    local S = L:Section("Rogue Poisons")
    local list = {}
    for _, key in ipairs(D.FV_POISON_KEYS) do
        list[#list + 1] = { key = key, label = D.FV_POISONS[key].label,
            tip = "Poison item for weapons without a poison (main hand prefers Instant, off hand Deadly). Out of combat." }
    end
    Toggles(S, list)
    WhereSection(L, "rogue", "Rogue: Where to Show")
    S = L:Section("Shaman Imbues & Shields")
    list = {}
    for _, im in ipairs(D.FV_IMBUES) do
        list[#list + 1] = { key = im.key, label = BR:SpellName(im.spells[1]), tip = "Main hand; the first enabled one you know is cast." }
    end
    list[#list + 1] = { key = D.FV_SHIELD.key, label = BR:SpellName(D.FV_SHIELD.lines[1][1]), tip = "Out of combat." }
    Toggles(S, list)
    WhereSection(L, "shaman", "Shaman: Where to Show")
    S = L:Section("Pets")
    Toggles(S, { { key = "pet", label = "Missing pet", tip = "Hunter, Warlock." },
                 { key = "pet_passive", label = "Passive pet" } })
    WhereSection(L, "pets", "Pets: Where to Show")
    S = L:Section("Warlock")
    Toggles(S, { { key = "wrong_pet", label = "Wrong demon", tip = "The summoned demon is not one of the allowed demons below." } })
    local dref = Ref("specials", "demons")
    for _, dm in ipairs(D.DEMONS) do
        S:Toggle("Allowed: " .. dm.label, function() return dref()[dm.key] and true or false end,
            function(v) dref()[dm.key] = v and true or false; Apply() end,
            "No demon or all demons allowed = never reminded. Left-click summons the first allowed demon.")
    end
    WhereSection(L, "warlock", "Warlock: Where to Show")
    S = L:Section("Paladin")
    Note(S, "Rites: " .. GUI.UNSUPPORTED_TEXT .. ". Blessings and paladin auras are under Class Auras.")
end

function B.Specials(L)
    if GUI.isForever then return SpecialsForever(L) end
    local spec = Ref("specials", "enabled")
    local function Toggles(S, list)
        for _, e in ipairs(list) do
            S:Toggle(e.label, function() return spec()[e.key] and true or false end,
                function(v) spec()[e.key] = v and true or false; Apply() end, e.tip)
        end
    end
    local D = BR.Data
    -- rogue
    local S = L:Section("Rogue Poisons")
    local list = {}
    for _, p in ipairs(D.POISONS.lethal) do list[#list + 1] = { key = p.key, label = BR:SpellName(p.spell), tip = "Lethal poison" } end
    for _, p in ipairs(D.POISONS.nonlethal) do list[#list + 1] = { key = p.key, label = BR:SpellName(p.spell), tip = "Non-lethal poison" } end
    Toggles(S, list)
    WhereSection(L, "rogue", "Rogue: Where to Show")
    -- paladin
    S = L:Section("Paladin Rites")
    Toggles(S, { { key = "rite_adj", label = BR:SpellName(433583) }, { key = "rite_sanc", label = BR:SpellName(433568) } })
    WhereSection(L, "paladin", "Paladin: Where to Show")
    -- shaman
    S = L:Section("Shaman Imbues & Shields")
    list = {}
    for _, im in ipairs(D.IMBUES) do list[#list + 1] = { key = im.key, label = BR:SpellName(im.spell), tip = im.shield and "Needs a shield." or nil } end
    list[#list + 1] = { key = "es_orbit", label = "Earth Shield (self)", tip = "With Elemental Orbit." }
    list[#list + 1] = { key = "ls_ws_orbit", label = "Lightning / Water Shield", tip = "With Elemental Orbit." }
    list[#list + 1] = { key = "shield_basic", label = "Shield (no Orbit)", tip = "Any of your shields, without Elemental Orbit." }
    list[#list + 1] = { key = "es_ally", label = "Earth Shield (ally)", tip = "Out of combat, when no group member has your Earth Shield." }
    Toggles(S, list)
    WhereSection(L, "shaman", "Shaman: Where to Show")
    -- pets
    S = L:Section("Pets")
    Toggles(S, { { key = "pet", label = "Missing pet", tip = "Hunter, Warlock, Unholy Death Knight, Frost Mage (Water Elemental)." },
                 { key = "pet_passive", label = "Passive pet" } })
    WhereSection(L, "pets", "Pets: Where to Show")
    -- warlock
    S = L:Section("Warlock")
    Toggles(S, { { key = "wrong_pet", label = "Wrong demon", tip = "The summoned demon is not one of the allowed demons below." } })
    local aref = Ref("auras", "enabled")
    S:Toggle("Soulstone", function() return aref().soulstone and true or false end,
        function(v) aref().soulstone = v and true or false; Apply() end,
        "Reminds (off cooldown) until your Soulstone is on you or a group member.")
    local dref = Ref("specials", "demons")
    for _, dm in ipairs(D.DEMONS) do
        S:Toggle("Allowed: " .. dm.label, function() return dref()[dm.key] and true or false end,
            function(v) dref()[dm.key] = v and true or false; Apply() end,
            "No demon or all demons allowed = never reminded. Left-click summons the first allowed demon.")
    end
    WhereSection(L, "warlock", "Warlock: Where to Show")
end

local function FlaskItems()
    local out = { { value = "last", text = "Last used / best in bags" } }
    for _, f in ipairs(BR.Data.FLASKS) do out[#out + 1] = { value = f.key, text = f.label } end
    return out
end
local function FoodItems()
    local out = { { value = 0, text = "Last used / best in bags" } }
    for _, id in ipairs(BR.Data.FOODS) do out[#out + 1] = { value = id, text = BR:ItemName(id) } end
    return out
end
local function WeaponItems()
    local out = { { value = "last", text = "Last used / best in bags" } }
    for _, w in ipairs(BR.Data.WEAPON_ITEMS) do
        if not w.old then out[#out + 1] = { value = w.key, text = w.label } end
    end
    return out
end

-- WoW Forever: flask, elixir, food, oils / stones, healthstones
local function ConsumablesForever(L)
    local en = Ref("consumables", "enabled")
    local ref = Ref("consumables")
    local function T2(S, key, label, tip)
        S:Toggle(label, function() return en()[key] and true or false end,
            function(v) en()[key] = v and true or false; Apply() end, tip)
    end
    local S = L:Section("Consumables")
    T2(S, "flask", "Flask", "Only when a flask is in your bags (raids: always).")
    S:Dropdown("Preferred flask", FlaskItems, Get(ref, "preferredFlask"), Set(ref, "preferredFlask"))
    T2(S, "elixir", "Elixir", "While no elixir is active and one is in your bags (last used first).")
    S:Skip()
    T2(S, "food", "Food (Well Fed)")
    S:Dropdown("Preferred food", FoodItems, Get(ref, "preferredFood"), Set(ref, "preferredFood"))
    T2(S, "weapon_enchant", "Weapon oil / stone",
        "Per weapon, the item must fit the weapon type. Poisons and shaman imbues do not count. "
        .. "Only when one is in your bags (raids: always).")
    S:Dropdown("Preferred weapon item", WeaponItems, Get(ref, "preferredWeapon"), Set(ref, "preferredWeapon"))
    T2(S, "healthstone", "Healthstones", "When a Warlock is in your group and you have none.")
    S:Toggle("Show without item in bags", Get(ref, "showWithoutItem"), Set(ref, "showWithoutItem"),
        "Off: the food reminder hides when you carry no matching food.")
    Note(S, "Augment runes, Inky Black Potion, Coach's Whistle and runeforges: " .. GUI.UNSUPPORTED_TEXT .. ".")
    WhereSection(L, "consumables")
end

function B.Consumables(L)
    if GUI.isForever then return ConsumablesForever(L) end
    local en = Ref("consumables", "enabled")
    local ref = Ref("consumables")
    local function T2(S, key, label, tip)
        S:Toggle(label, function() return en()[key] and true or false end,
            function(v) en()[key] = v and true or false; Apply() end, tip)
    end
    local S = L:Section("Consumables")
    T2(S, "flask", "Flask")
    S:Dropdown("Preferred flask", FlaskItems, Get(ref, "preferredFlask"), Set(ref, "preferredFlask"))
    T2(S, "food", "Food (Well Fed)")
    S:Dropdown("Preferred food", FoodItems, Get(ref, "preferredFood"), Set(ref, "preferredFood"))
    T2(S, "weapon_enchant", "Weapon oil / stone", "Per weapon; the item must fit the weapon type. Not shown when you have a class weapon enhancement.")
    S:Dropdown("Preferred weapon item", WeaponItems, Get(ref, "preferredWeapon"), Set(ref, "preferredWeapon"))
    T2(S, "augment_rune", "Augment rune")
    T2(S, "healthstone", "Healthstones", "When a Warlock is in your group and you have none.")
    T2(S, "coaches_whistle", "Emerald Coach's Whistle", "Equipped but its buff is missing (grouped, not in delves).")
    T2(S, "runeforge", "Runeforge (Death Knight)", "Weapon without a runeforge.")
    S:Toggle("Show without item in bags", Get(ref, "showWithoutItem"), Set(ref, "showWithoutItem"),
        "Off: flask / food / rune / weapon reminders hide when you carry no matching item.")
    S:Skip()
    S = L:Section("Inky Black Potion")
    T2(S, "inky_black", "Inky Black Potion", "Only in the zones below and when the potion is in your bags.")
    S:Button(nil, "Add current zone", function()
        local map = C_Map and BR.Call(C_Map.GetBestMapForUnit, "player")
        map = BR.Plain(map)
        if not map then return end
        local cur = ref().inkyZones or ""
        for id in cur:gmatch("%d+") do if tonumber(id) == map then return end end
        ref().inkyZones = (cur ~= "" and (cur .. ",") or "") .. map
        Apply()
        GUI:NotifySettingsChanged()
    end)
    S:Edit("Zones (map IDs)", Get(ref, "inkyZones"), function(v) ref().inkyZones = (v or ""):gsub("[^%d,]", ""); Apply() end, true,
        "Comma separated map IDs.")
    WhereSection(L, "consumables")
end

-- ready check
function B.RCGeneral(L)
    local ref = Ref("readycheck")
    local S = L:Section("Ready Check Consumables")
    S:Toggle("Show consumables", Get(ref, "enabled"), Set(ref, "enabled"),
        "On a ready check, shows your food, flask, weapon, rune, healthstones, potions and vantus rune.")
    S:DependAll(function() return ref().enabled end,
        S:Toggle("Attach to the ready check window", Get(ref, "attach"), Set(ref, "attach"),
            "On top of Blizzard's ready check window; once you answered (or started the check) the bar uses its Edit Mode position."),
        S:Toggle("Hide once you answered", function() return ref().hideOnAnswer ~= false end, Set(ref, "hideOnAnswer"),
            "The bar closes together with Blizzard's ready check window. Off: it stays (at its Edit Mode position) until the check ends. "
                .. "Whoever started the check gets no window: the bar stays until the end."),
        S:Toggle("Click to use", Get(ref, "clickable"), Set(ref, "clickable"), "Flask, food, rune and weapon items (out of combat)."),
        S:Slider("Icon size", 20, 72, 1, Get(ref, "size"), Set(ref, "size")),
        S:Slider("Spacing", 0, 20, 1, Get(ref, "spacing"), Set(ref, "spacing"), nil, W.PX),
        S:Slider("Running out", 0, 30, 1, Get(ref, "expiring"), Set(ref, "expiring"),
            "Orange glow when a buff has less time left. 0 = off.", MinFmt("Off")),
        S:Toggle("Show bag counts", Get(ref, "showCount"), Set(ref, "showCount")),
        S:Toggle("Ready / missing marks", Get(ref, "showMarks"), Set(ref, "showMarks")))
    S:Button(nil, "Test", function() BR:TestReadyCheck() end)
end

function B.RCItems(L)
    local ref = Ref("readycheck", "items")
    local S = L:Section("Shown Items")
    for _, k in ipairs(BR.READYCHECK_ITEMS) do
        S:Toggle(BR.READYCHECK_LABELS[k], function() return ref()[k] and true or false end,
            function(v) ref()[k] = v and true or false; Apply() end,
            (k == "vantus" and "Only in raids with a known vantus rune.") or (k == "healthstone" and "With a Warlock in the group or when you carry some.")
            or (k == "damage" and (GUI.isForever and "Last used / best rage potion in your bags (mana users: mana potions first)."
                or "Last used / best combat potion in your bags (healers: mana potions first)."))
            or (k == "rune" and GUI.isForever and "Last used / best elixir in your bags; any active elixir counts.") or nil)
    end
end

local TIMER_POS = Items({ { "inside", "Inside the icon (bottom)" }, { "center", "Inside the icon (center)" }, { "beside", "Beside the icon" } })
local RC_TIMER_POS = Items({ { "inside", "Inside the icon (bottom)" }, { "center", "Inside the icon (center)" },
                             { "above", "Above the icon" }, { "beside", "Beside the icon" } })

-- timer text options (same set for the raid status and the ready check bar)
-- dep: optional condition that greys the timer controls out
local function TimerSection(L, title, ref, positions, extra, dep)
    local S = L:Section(title)
    if extra then extra(S) end
    S:DependAll(dep or function() return true end,
        S:Dropdown("Timer position", positions, function() return ref().pos or "inside" end, Set(ref, "pos"),
            "Inside: on a dark strip at the bottom of the icon. Beside: the column / slot gets wider so nothing overlaps."),
        S:Slider("Timer font size", 6, 24, 1, Get(ref, "size"), Set(ref, "size")),
        S:Dropdown("Timer font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font"),
            "Global font = the theme font (Global Settings > Theme)."),
        S:Dropdown("Timer outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline"),
            "Global outline falls back to an outline here, always with a shadow. Red below 10 min, amber when running out."))
    return S
end

function B.RCTexts(L)
    local rc = Ref("readycheck")
    TimerSection(L, "Time Left Text", Ref("readycheck", "time"), RC_TIMER_POS, function(S)
        S:Toggle("Show time left", Get(rc, "showTime"), Set(rc, "showTime"))
        S:Skip()
    end, function() return rc().showTime end)
    local ref = Ref("readycheck", "count")
    local S = L:Section("Count Text")
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font"))
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline"))
    S:Slider("Font size", 6, 24, 1, Get(ref, "size"), Set(ref, "size"))
end

function B.LowMana(L)
    local ref = Ref("readycheck", "lowMana")
    local S = L:Section("Low Mana Warning")
    S:Toggle("Show low mana warning", Get(ref, "enabled"), Set(ref, "enabled"), "Healers below the threshold get a big LOW MANA text on a ready check.")
    S:Button(nil, "Test", function() BR:ShowLowMana(true) end)
    S:DependAll(function() return ref().enabled end,
        S:Slider("Mana threshold", 10, 100, 5, Get(ref, "threshold"), Set(ref, "threshold"), nil, "%d%%"),
        S:Slider("Duration", 3, 30, 1, Get(ref, "duration"), Set(ref, "duration"), nil, W.SECS),
        S:Color("Color", CGet(ref, "color"), CSet(ref, "color"), true),
        S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font")),
        S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline")),
        S:Slider("Font size", 10, 72, 1, Get(ref, "size"), Set(ref, "size")))
    S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end, nil,
        "Position: Edit Mode, element \"Low Mana Warning\" (shown there as a preview while the warning is on).")
    Note(S, "Position: Edit Mode (element \"Low Mana Warning\").")
end

-- raid status
function B.RSGeneral(L)
    local ref = Ref("raidstatus")
    local S = L:Section("Raid Status")
    S:Toggle("Enable raid status", Get(ref, "enabled"), Set(ref, "enabled"),
        "Window with food, flask, rune, weapon, durability and raid buffs of every group member.")
    S:DependAll(function() return ref().enabled end,
        S:Dropdown("Open on ready check", AUTOSHOW, Get(ref, "autoShow"), Set(ref, "autoShow")),
        S:Slider("Close after the check", 0, 60, 1, Get(ref, "hideDelay"), Set(ref, "hideDelay"), "0 = stays open.",
            function(v) v = tonumber(v) or 0; return v == 0 and "Never" or string.format("%d s", v) end),
        S:Toggle("Close on pull timer", Get(ref, "hideOnPull"), Set(ref, "hideOnPull"), "Closes shortly before a pull countdown ends."),
        S:Toggle("Close in combat", Get(ref, "hideInCombat"), Set(ref, "hideInCombat")),
        S:Dropdown("Sort by", SORTS, Get(ref, "sort"), Set(ref, "sort")),
        S:Dropdown("Announce to", ANNOUNCE, Get(ref, "announce"), Set(ref, "announce")))
    S:Toggle("Share my durability / weapon", Get(ref, "share"), Set(ref, "share"),
        "Sends your durability and weapon enhancement state to group members using GravityUI (addon message, out of combat).")
    S:DependAll(function() return ref().enabled end,
        S:Slider("Warn below", 0, 30, 1, Get(ref, "warnMinutes"), Set(ref, "warnMinutes"),
            "Food / flask time shown red below this.", MinFmt("Off")),
        S:Slider("Repair below", 0, 100, 5, Get(ref, "durabilityWarn"), Set(ref, "durabilityWarn"),
            "Durability below this counts as missing \"repair\" in this window. Your own low durability warning is under "
            .. "Utilities > Quality of Life (\"Low durability warning\"); a permanent display is the \"Durability\" text "
            .. "of the Data Panels.", "%d%%"))
    S:Button(nil, "Open / close", function() BR:ToggleRaidStatus() end)
    S:Button(nil, "Test", function() BR:TestRaidStatus() end)
    Note(S, "Buffs of other players can only be read out of combat (Midnight): unreadable values show \"?\". "
        .. "Durability and weapon oils of others are only known from players running GravityUI "
        .. "(durability also from addons with LibOpenRaid).")
end

function B.RSColumns(L)
    local ref = Ref("raidstatus", "columns")
    local S = L:Section("Columns")
    for _, c in ipairs({ { "durability", "Durability" }, { "food", "Food" }, { "flask", "Flask" }, { "rune", "Augment rune" },
                         { "weapon", "Weapon enhancement" }, { "vantus", "Vantus rune (raids)" }, { "buffs", "Raid buffs" } }) do
        if GUI.isForever and c[1] == "rune" then c[2] = "Elixir" end
        if not (GUI.isForever and c[1] == "vantus") then     -- no vantus runes on WoW Forever
            S:Toggle(c[2], function() return ref()[c[1]] and true or false end, function(v) ref()[c[1]] = v and true or false; Apply() end)
        end
    end
    local r = Ref("raidstatus")
    S:Slider("Icon spacing", 0, 12, 1, Get(r, "iconSpacing"), Set(r, "iconSpacing"), "Gap between the icon columns (icon size = row height).")
    TimerSection(L, "Timers (food / flask / weapon)", Ref("raidstatus", "timer"), TIMER_POS)
end

function B.RSLook(L)
    local ref = Ref("raidstatus")
    local S = L:Section("Style")
    S:Slider("Scale", 0.5, 2, 0.05, Get(ref, "scale"), Set(ref, "scale"), nil, W.PCT)
    S:Slider("Row height", 14, 36, 1, Get(ref, "rowHeight"), Set(ref, "rowHeight"))
    S:Slider("Font size", 8, 20, 1, Get(ref, "fontSize"), Set(ref, "fontSize"))
end

-------------------------------------------------------------------------------
-- Tabs
-------------------------------------------------------------------------------
local function Tab(...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L) end
        return L
    end
end

function BR:EditTabs(which)
    if which == "readycheck" then
        return {
            { key = "layout", label = "Layout", build = Tab(B.RCGeneral, B.RCItems) },
            { key = "texts", label = "Texts", build = Tab(B.RCTexts) },
        }
    elseif which == "lowmana" then
        return {
            { key = "warning", label = "Low Mana", build = Tab(B.LowMana) },
        }
    elseif which == "raidstatus" then
        return {
            { key = "window", label = "Window", build = Tab(B.RSGeneral, B.RSLook) },
            { key = "columns", label = "Columns", build = Tab(B.RSColumns) },
        }
    end
    return {
        { key = "display", label = "Display", build = Tab(B.Display) },
        { key = "texts", label = "Texts", build = Tab(B.Texts) },
        { key = "behaviour", label = "Behavior", build = Tab(B.Reminders) },
    }
end

GUI.Options:RegisterPage({
    key = "buffreminder", label = "Buff Reminder", order = 50, group = "Modules",
    module = "BuffReminder",
    desc = "Missing buffs and consumables, ready check consumables and the raid status window.",
    keywords = "buff reminder raid buff consumables flask food well fed rune oil weapon healthstone poison stance aura pet "
        .. "ready check durability repair raid status announce whisper vantus potion low mana cursor glow",
    tabs = {
        { key = "reminders", label = "Reminders", subtabs = {
            { key = "general",     label = "General",      build = Tab(B.Module, B.Reminders) },
            { key = "display",     label = "Display",      build = Tab(B.Display, B.Texts) },
            { key = "raidbuffs",   label = "Raid Buffs",   build = Tab(B.RaidBuffs) },
            { key = "auras",       label = "Class Auras",  build = Tab(B.Auras) },
            { key = "extras",      label = "Class Extras", build = Tab(B.Specials) },
            { key = "consumables", label = "Consumables",  build = Tab(B.Consumables) },
        } },
        { key = "readycheck", label = "Ready Check", build = Tab(B.RCGeneral, B.RCItems, B.RCTexts, B.LowMana) },
        { key = "raidstatus", label = "Raid Status", build = Tab(B.RSGeneral, B.RSColumns, B.RSLook) },
    },
})

-------------------------------------------------------------------------------
-- /gbr  [raid | test | reset]
-------------------------------------------------------------------------------
SLASH_GRAVITYUIBUFFS1 = "/gbr"
SlashCmdList["GRAVITYUIBUFFS"] = function(msg)
    local cmd = U.Trim((msg or ""):lower())
    if cmd == "raid" then
        BR:ToggleRaidStatus()
    elseif cmd == "test" then
        BR:TestReadyCheck()
    elseif cmd == "reset" then
        wipe(BR.dismissed)
        BR:RequestRefresh(0)
        GUI:Print("Hidden reminders are shown again.")
    else
        GUI.Options:Open("buffreminder")
    end
end
