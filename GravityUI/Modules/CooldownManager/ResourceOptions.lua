-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: Resources options
--   One "Resources" tab on the Cooldown Manager page (sub-tabs) and the Edit
--   Mode tabs of every resource mover, built from the same section builders
--   so both always edit the same values. Getters resolve the tables lazily
--   (profile switches replace them).
--   The tab is handed to the Cooldown Manager page through CDM.extraTabs.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken or not CDM.RES then return end
CDM.broken = true

local RES = CDM.RES
local W = GUI.Widgets
local T = GUI.Theme

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local VIS_ITEMS = Items({ { "always", "Always" }, { "combat", "In combat" }, { "nocombat", "Out of combat" }, { "hidden", "Hidden" } })
local ORIENT_ITEMS = Items({ { "HORIZONTAL", "Horizontal" }, { "VERTICAL", "Vertical" } })
local STACK_ORIENT = Items({ { "HORIZONTAL", "Bars on top of each other" }, { "VERTICAL", "Bars side by side" } })
local GROW_H = Items({ { "DOWN", "Down" }, { "UP", "Up" } })
local GROW_V = Items({ { "RIGHT", "Right" }, { "LEFT", "Left" } })
local COLOR_ITEMS = Items({ { "power", "Resource color" }, { "class", "Class color" }, { "accent", "Accent color" },
                            { "custom", "Custom" }, { "dark", "Dark (neutral fill)" } })
local HEALTH_COLOR_ITEMS = Items({ { "power", "Health color" }, { "class", "Class color" }, { "accent", "Accent color" },
                                   { "custom", "Custom" }, { "dark", "Dark (neutral fill)" } })
local GCD_COLOR_ITEMS = Items({ { "class", "Class color" }, { "accent", "Accent color" }, { "custom", "Custom" } })
local BORDER_COLORS = Items({ { "theme", "Theme border" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local BG_ITEMS = Items({ { "theme", "Theme background" }, { "custom", "Custom" } })
local DIR_ITEMS = Items({ { "above", "At or above the value" }, { "below", "At or below the value" } })
local MARK_MODES = Items({ { "percent", "Percent of max" }, { "value", "Absolute values" } })
local STRATA_ITEMS = Items({ { "BACKGROUND", "Background" }, { "LOW", "Low" }, { "MEDIUM", "Medium" }, { "HIGH", "High" }, { "DIALOG", "Dialog" } })
local RUNE_RECHARGE = Items({ { "dim", "Dimmed rune color" }, { "custom", "Custom color" } })
local TOTEM_GROW = Items({ { "START", "From the start" }, { "CENTER", "Centered" }, { "END", "From the end" } })

local FORMATS = {
    power    = Items({ { "smart", "Smart (% for mana)" }, { "percent", "Percent" }, { "current", "Current" },
                       { "currentmax", "Current / max" }, { "currentpercent", "Current | percent" },
                       { "percentcurrent", "Percent | current" }, { "none", "None" } }),
    health   = Items({ { "percent", "Percent" }, { "current", "Current" }, { "currentmax", "Current / max" },
                       { "currentpercent", "Current | percent" }, { "percentcurrent", "Percent | current" },
                       { "missing", "Missing health" }, { "none", "None" } }),
    classres = Items({ { "none", "None" }, { "value", "Count / value" }, { "valuemax", "Count / max" }, { "percent", "Percent" } }),
    extra    = Items({ { "value", "Stacks / amount" }, { "time", "Time left" }, { "percent", "Percent" }, { "none", "None" } }),
    altmana  = Items({ { "none", "None" }, { "percent", "Percent" }, { "current", "Current" }, { "currentmax", "Current / max" } }),
}

local function PointItems()
    local out = {}
    for _, p in ipairs(GUI.MOVER_POINTS) do out[#out + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end
    return out
end

local function StatusbarItems()
    local out = { { value = "", text = "Theme statusbar" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local FALLBACK = RES.DEFAULTS

local function BarRef(key, sub)
    return function()
        local d = RES:BarDB(key) or FALLBACK.bars[key]
        if sub then return d[sub] end
        return d
    end
end
local function SecRef(section, sub)
    return function()
        local d = RES:DB()
        local t = d and d[section] or FALLBACK[section]
        if sub then return t[sub] end
        return t
    end
end
local function CardRef(key) return function() return RES:Card(key) end end

local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k, after) return function(v) ref()[k] = v; if after then after() end end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k, after) return function(r, g, b, a) ref()[k] = { r, g, b, a }; if after then after() end end end

local function AddRefresh(L, fn)
    local base = L.Refresh
    function L:Refresh()
        base(self)
        fn()
    end
end

local function RR() RES:QueueRefresh() end
local function RRes() RES:Resolve(); RES:QueueRefresh() end
local function RG() RES:RefreshGCD() end
local function RT() RES:RefreshTotems() end
local function RS() if RES.RefreshSwing then RES:RefreshSwing() end end

-- grey out every control of section S built after the first `from` ones while fn() is false
local function DependRest(S, from, fn)
    for i = from + 1, #S.widgets do S:DependsOn(S.widgets[i], fn) end
end

-- shared border rows (size / color mode / custom color)
local function BorderRows(S, br, after)
    S:Slider("Border size", 0, 4, 1, Get(br, "size"), Set(br, "size", after), "0 = no border.", W.PX)
    S:DependsOn(S:Dropdown("Border color", BORDER_COLORS, Get(br, "colorMode"), Set(br, "colorMode", after)),
        function() return (br().size or 1) > 0 end)
    S:DependsOn(S:Color("Custom border color", CGet(br, "color"), CSet(br, "color", after), nil, "Used with border color \"Custom\"."),
        function() return (br().size or 1) > 0 and br().colorMode == "custom" end)
end

local function TextSection(L, title, ref, after, formatRef, formats)
    local S = L:Section(title)
    if formatRef then
        S:Dropdown("Text format", formats, Get(formatRef, "textFormat"), Set(formatRef, "textFormat", after),
            "What the text shows. \"None\" hides it.")
        S:Skip()
    end
    local first = #S.widgets
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font", after),
        "\"Global font\" uses the Cooldown Manager font (Overview tab).")
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline", after))
    S:Slider("Font size", 6, 32, 1, Get(ref, "size"), Set(ref, "size", after))
    S:Color("Color", CGet(ref, "color"), CSet(ref, "color", after))
    S:Dropdown("Anchor", PointItems, Get(ref, "point"), Set(ref, "point", after))
    S:Skip()
    S:Slider("Offset X", -60, 60, 1, Get(ref, "x"), Set(ref, "x", after))
    S:Slider("Offset Y", -60, 60, 1, Get(ref, "y"), Set(ref, "y", after))
    if formatRef then
        DependRest(S, first, function() return formatRef().textFormat ~= "none" end)
    end
end

-------------------------------------------------------------------------------
-- What the bar shows right now (info line)
-------------------------------------------------------------------------------
local SOURCE_NAMES = {
    combo = "Combo Points", holy = "Holy Power", chi = "Chi", shards = "Soul Shards", arcane = "Arcane Charges",
    essence = "Essence", runes = "Runes", stagger = "Stagger", vengeance = "Soul Fragments (Vengeance)",
    devourer = "Soul Fragments (Devourer)", mw = "Maelstrom Weapon", tip = "Tip of the Spear", icicles = "Icicles",
    ironfur = "Ironfur", ignorepain = "Ignore Pain", ebonmight = "Ebon Might", whirlwind = "Whirlwind stacks",
    sweeping = "Sweeping Strikes stacks", fireblast = "Fire Blast charges", health = "Health", altmana = "Mana",
}

local function Describe(key)
    local s = RES.src[key]
    if not RES.isSetup then return "|cff808080Active once the Cooldown Manager module is running.|r" end
    if not s then
        if GUI.isForever then return "|cff808080Nothing to show for your current class / form.|r" end
        return "|cff808080Nothing to show for your current class / specialization / form.|r"
    end
    local id = s.id or ""
    local name = SOURCE_NAMES[id]
    if not name and (id:find("^power") or id:find("^hybrid")) then
        name = (s.token or "Power"):gsub("_", " "):lower():gsub("^%l", string.upper)
    end
    return "Showing now: |cffffffff" .. (name or id) .. "|r"
end

local function InfoLine(L, key)
    local f = L:Text(Describe(key))
    AddRefresh(L, function() f.text:SetText(Describe(key)) end)
end

-------------------------------------------------------------------------------
-- Builders (shared by the options tab and the Edit Mode panel)
-------------------------------------------------------------------------------
local B = {}
RES.OptionBuilders = B

function B.Bar(L, key)
    local ref = BarRef(key)
    local S = L:Section(RES.BAR_LABEL[key] .. " Bar")
    S:Toggle("Enable", Get(ref, "enabled"), Set(ref, "enabled", RRes))
    S:Toggle("Own position", Get(ref, "ownPosition"), Set(ref, "ownPosition", RR),
        "Off: the bar is part of the bar stack (shared width, fixed order, gaps close when a bar has nothing to show). "
        .. "On: the bar gets its own Edit Mode mover, width and orientation.")
    S:Slider("Height", 1, 60, 1, Get(ref, "height"), Set(ref, "height", RR), "Thickness of the bar.", W.PX)
    local own = function() return ref().ownPosition end
    S:DependsOn(S:Slider("Width", 20, 800, 1, Get(ref, "width"), Set(ref, "width", RR),
        "Used with \"Own position\". Stacked bars use the stack width (Layout tab).", W.PX), own)
    S:DependsOn(S:Dropdown("Orientation", ORIENT_ITEMS, Get(ref, "orientation"), Set(ref, "orientation", RR),
        "Used with \"Own position\"."), own)
    DependRest(S, 1, function() return ref().enabled end)
end

function B.Style(L, key)
    local ref, br = BarRef(key), BarRef(key, "border")
    local S = L:Section("Style")
    S:Dropdown("Texture", StatusbarItems, Get(ref, "texture"), Set(ref, "texture", RR))
    S:Dropdown("Fill color", key == "health" and HEALTH_COLOR_ITEMS or COLOR_ITEMS, Get(ref, "colorMode"), Set(ref, "colorMode", RR),
        "Resource color = the shared colors of Global Settings > Colors (power / class resource colors).")
    S:DependsOn(S:Color("Custom fill color", CGet(ref, "color"), CSet(ref, "color", RR), nil, "Used with fill color \"Custom\"."),
        function() return ref().colorMode == "custom" end)
    S:Slider("Fill opacity", 0.1, 1, 0.05, Get(ref, "fillAlpha"), Set(ref, "fillAlpha", RR), nil, W.PCT)
    S:Dropdown("Background", BG_ITEMS, Get(ref, "bgMode"), Set(ref, "bgMode", RR))
    S:Color("Background color", CGet(ref, "bgColor"), CSet(ref, "bgColor", RR), true,
        "With \"Theme background\" only the opacity of this color is used.")
    BorderRows(S, br, RR)
    S:Toggle("Smooth bars", Get(ref, "smooth"), Set(ref, "smooth", RR), "Animated fill changes (bar style resources).")
end

function B.Text(L, key)
    TextSection(L, "Text", BarRef(key, "text"), RR, BarRef(key), FORMATS[key])
end

function B.Visibility(L, key)
    local ref = BarRef(key)
    local function V() RES:ApplyVisibility(); RES:UpdateAll() end
    local S = L:Section("Visibility")
    S:Dropdown("Show bar", VIS_ITEMS, Get(ref, "visibility"), Set(ref, "visibility", V))
    S:Slider("Opacity", 0, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", V), nil, W.PCT)
    S:Toggle("Fade out of combat", Get(ref, "fadeOOC"), Set(ref, "fadeOOC", V))
    S:DependsOn(S:Slider("Out of combat opacity", 0, 1, 0.05, Get(ref, "oocAlpha"), Set(ref, "oocAlpha", V), nil, W.PCT),
        function() return ref().fadeOOC end)
    S:Toggle("Hide while mounted", Get(ref, "hideMounted"), Set(ref, "hideMounted", V))
    S:Toggle("Hide without a target", Get(ref, "hideNoTarget"), Set(ref, "hideNoTarget", V))
    S:Toggle("Hide in vehicles", Get(ref, "hideVehicle"), Set(ref, "hideVehicle", V))
    S:Toggle("Hide in pet battles", Get(ref, "hidePetBattle"), Set(ref, "hidePetBattle", V))
    if key == "power" or key == "health" or key == "altmana" then
        S:Toggle("Hide while resting", Get(ref, "hideIdle"), Set(ref, "hideIdle", V),
            "Hidden while the value rests: full health / mana / energy / focus, empty rage / runic power / fury etc. "
            .. "Works in combat (the game evaluates the value).")
    end
    L:Text("Hidden bars keep their place in the stack; only bars with nothing to show (wrong class / spec / form) close the gap.")
end

function B.Card(L, key, countBased)
    local ref = CardRef(key)
    local spec = CDM.SPEC_WORD
    local S = L:Section("Threshold & Marks (this " .. spec .. ")")
    S:Toggle("Own settings for this " .. spec, function() return RES:HasSpecCard(key) end,
        function(v) RES:SetSpecCard(key, v); RR() end,
        "Off: the settings below are shared by every " .. spec .. " without own settings.")
    S:Skip()
    S:Toggle("Recolor at threshold", Get(ref, "enabled"), Set(ref, "enabled", RR),
        countBased and "Recolors the resource once the count reaches the value." or "Recolors the bar at the given percent.")
    local function thr() return ref().enabled end
    if countBased then
        S:DependsOn(S:Slider("Threshold", 1, 10, 1, Get(ref, "value"), Set(ref, "value", RR), "Number of points."), thr)
    else
        S:DependsOn(S:Slider("Threshold", 1, 100, 1, Get(ref, "value"), Set(ref, "value", RR), "Percent of the maximum.", "%d%%"), thr)
    end
    S:DependsOn(S:Color("Threshold color", CGet(ref, "color"), CSet(ref, "color", RR)), thr)
    S:DependsOn(S:Dropdown("Color when", DIR_ITEMS, function() return ref().below and "below" or "above" end,
        function(v) ref().below = (v == "below"); RR() end), thr)
    if countBased then
        S:DependsOn(S:Toggle("Only the points at / above the value", Get(ref, "partial"), Set(ref, "partial", RR),
            "Off: every filled point takes the threshold color."), thr)
        S:Skip()
    end
    if not countBased then
        S:Edit("Marks", Get(ref, "marks"), Set(ref, "marks", RR), false, "Lines on the bar, e.g. \"25, 50, 75\".")
        S:DependAll(function() local m = ref().marks return m ~= nil and tostring(m):match("%S") ~= nil end,
            S:Dropdown("Mark values", MARK_MODES, Get(ref, "marksMode"), Set(ref, "marksMode", RR)),
            S:Color("Mark color", CGet(ref, "marksColor"), CSet(ref, "marksColor", RR), true),
            S:Slider("Mark width", 1, 4, 1, Get(ref, "marksWidth"), Set(ref, "marksWidth", RR), nil, W.PX))
    end
end

-- Unit Frames > Player can show the class resource as well (audit A3): note + switch-off button
local function UFClassResRows(S)
    local UF = GUI:GetModule("UnitFrames")
    if not UF then return end
    local function cp()
        local db = UF.db or (GUI.db and GUI.db.profile[UF.key])
        local p = db and db.units and db.units.player
        return p and p.classPower
    end
    S:Custom(nil, W:Label(S, "Unit Frames > Player can show the class resource too (attached to the Player frame). "
        .. "Use one of the two to avoid seeing it twice.", 11, "textDim", S:GetWidth() - 28), true)
    S:DependsOn(S:Button(nil, "Turn off Unit Frames class resource", function()
        local c = cp()
        if not c then return end
        c.enabled = false
        UF:Refresh("player")
        GUI:NotifySettingsChanged()
    end, nil, "Turns off \"Show class resource\" of Unit Frames > Player, so it is not shown twice."),
        function() local c = cp() return c and c.enabled and UF:IsEnabled() end)
end

function B.ClassRes(L)
    local ref = BarRef("classres")
    InfoLine(L, "classres")
    local S = L:Section("Class Resource")
    S:Slider("Gap between points", 0, 12, 1, Get(ref, "spacing"), Set(ref, "spacing", RR), nil, W.PX)
    if GUI.isForever then
        -- WoW Forever: combo points only (no shards, essence, runes, stagger, hybrid powers ...)
        UFClassResRows(S)
        L:Text("WoW Forever: combo points of Rogues and Druids in Cat Form (counted on your target).")
        return
    end
    S:Toggle("Darker partial point", Get(ref, "darkenPartial"), Set(ref, "darkenPartial", RR),
        "Soul Shards (Destruction) and Essence: the point that is filling up is drawn darker.")
    S:Color("Charged combo points", CGet(ref, "chargedColor"), CSet(ref, "chargedColor", RR))
    S:Toggle("Main power as class resource", Get(ref, "hybridAsResource"), Set(ref, "hybridAsResource", RRes),
        "Balance, Elemental, Shadow: Astral Power / Maelstrom / Insanity move to this bar and the power bar shows mana.")
    UFClassResRows(S)

    S = L:Section("Runes (Death Knight)")
    S:Toggle("Order by time left", Get(ref, "runeSort"), Set(ref, "runeSort", RR))
    S:Toggle("Rune timers", Get(ref, "runeTimers"), Set(ref, "runeTimers", RR), "Seconds on recharging runes (font from the Text section).")
    S:Dropdown("Recharging runes", RUNE_RECHARGE, Get(ref, "runeRechargeMode"), Set(ref, "runeRechargeMode", RR))
    S:DependsOn(S:Color("Recharge color", CGet(ref, "runeRechargeColor"), CSet(ref, "runeRechargeColor", RR), nil,
        "Used with \"Custom color\"."), function() return ref().runeRechargeMode == "custom" end)

    S = L:Section("Maelstrom Weapon (Enhancement)")
    S:Toggle("Five points, overflow color", Get(ref, "mwFive"), Set(ref, "mwFive", RRes),
        "Shows 5 points; stacks 6 to 10 recolor them with the overflow color.")
    S:DependsOn(S:Color("Overflow color", CGet(ref, "overflowColor"), CSet(ref, "overflowColor", RR)),
        function() return ref().mwFive end)

    S = L:Section("Stagger (Brewmaster)")
    local sc = BarRef("classres", "staggerColors")
    local function SC(i)
        return function() local c = sc()[i] return c[1], c[2], c[3] end,
               function(r, g, b) sc()[i] = { r, g, b }; RR() end
    end
    local g1, s1 = SC(1)
    local g2, s2 = SC(2)
    local g3, s3 = SC(3)
    S:Color("Light (below 30%)", g1, s1)
    S:Color("Moderate (30%+)", g2, s2)
    S:Color("Heavy (60%+)", g3, s3)
    S:Slider("Bar full at", 10, 200, 5, Get(ref, "staggerCap"), Set(ref, "staggerCap", RR),
        "Stagger amount (percent of your max health) that fills the bar.", "%d%%")
    L:Text("Stagger levels are used with the fill color \"Resource color\".")
end

function B.Power(L)
    InfoLine(L, "power")
    local lay = SecRef("layout")
    local S = L:Section("Power")
    S:Toggle("Fill the class resource's room", Get(lay, "expandPower"), Set(lay, "expandPower", RR),
        "When your spec / form has no class resource, the power bar grows by the class resource's height (both in the stack).")
    S:Toggle("Hide while a class resource shows", Get(lay, "hidePowerWithResource"), Set(lay, "hidePowerWithResource", RR))
end

function B.Health(L)
    local S = L:Section("Health Overlays")
    for _, e in ipairs({ { "absorb", "Absorb shields" }, { "healAbsorb", "Heal absorbs" },
                         { "incoming", "Incoming heals" }, { "maxLoss", "Max health reduction" } }) do
        local r = BarRef("health", e[1])
        S:Toggle(e[2], Get(r, "show"), Set(r, "show", RR))
        S:DependsOn(S:Color(e[2] .. " color", function() local c = r().color return c[1], c[2], c[3], r().alpha end,
            function(cr, cg, cb, ca) r().color = { cr, cg, cb }; r().alpha = ca or 1; RR() end, true),
            function() return r().show end)
    end
    L:Text("Overlays follow the health fill edge and are drawn by the game, so they also work with secret values.")
end

function B.Extras(L)
    local tr = BarRef("extra", "trackers")
    local ref = BarRef("extra")
    InfoLine(L, "extra")
    if GUI.isForever then
        -- WoW Forever: the trackers follow Retail specs / talents
        L:Text("Spec Trackers: " .. "|cff888888" .. GUI.UNSUPPORTED_TEXT .. ".|r")
        return
    end
    local S = L:Section("Spec Trackers")
    S:Toggle("Ironfur (Guardian, bear form)", Get(tr, "ironfur"), Set(tr, "ironfur", RRes),
        "Stacks and time left of Ironfur, tracked from your casts (talents that extend it are included).")
    S:Toggle("Ignore Pain (Protection Warrior)", Get(tr, "ignorePain"), Set(tr, "ignorePain", RRes),
        "Absorb shields against the Ignore Pain cap (30% of max health). Counts every absorb shield on you.")
    S:Toggle("Ebon Might (Augmentation)", Get(tr, "ebonMight"), Set(tr, "ebonMight", RRes))
    S:Toggle("Whirlwind stacks (Fury)", Get(tr, "whirlwind"), Set(tr, "whirlwind", RRes))
    S:Toggle("Sweeping Strikes (Arms)", Get(tr, "sweeping"), Set(tr, "sweeping", RRes))
    S:Toggle("Fire Blast charges (Fire)", Get(tr, "fireBlast"), Set(tr, "fireBlast", RRes))
    S:Toggle("Moving time lines", Get(ref, "movingMarks"), Set(ref, "movingMarks", RR),
        "Ironfur: one line per stack; Ignore Pain: time since your last cast.")
    S:Toggle("Recharge timer", Get(ref, "rechargeTimer"), Set(ref, "rechargeTimer", RR), "Fire Blast: seconds until the next charge.")
    L:Text("Ebon Might, Whirlwind and Sweeping Strikes are drawn by the game from the aura itself (works in combat); "
        .. "their look is applied out of combat.")
end

function B.AltMana(L)
    InfoLine(L, "altmana")
    L:Text(GUI.isForever and "Mana while your bar shows another power: druid forms."
        or "Mana while your bar shows another power: druid forms, Shadow, Elemental, Balance.")
end

function B.Layout(L)
    local lay = SecRef("layout")
    local S = L:Section("Bar Stack")
    S:Slider("Width", 40, 800, 1, Get(lay, "width"), Set(lay, "width", RR),
        "Tip: anchor the stack to an icon group in Edit Mode and enable \"Match anchor width\".", W.PX)
    S:Slider("Gap between bars", -1, 20, 1, Get(lay, "spacing"), Set(lay, "spacing", RR), nil, W.PX)
    S:Dropdown("Arrangement", STACK_ORIENT, Get(lay, "orientation"), function(v)
        local d = lay()
        d.orientation = v
        if v == "VERTICAL" then
            if d.grow ~= "LEFT" then d.grow = "RIGHT" end
        elseif d.grow ~= "UP" then
            d.grow = "DOWN"
        end
        RR()
    end)
    S:Dropdown("Grow direction", function() return lay().orientation == "VERTICAL" and GROW_V or GROW_H end,
        Get(lay, "grow"), Set(lay, "grow", RR), "The edge that stays in place when bars come and go.")
    S:Dropdown("Frame strata", STRATA_ITEMS, Get(lay, "strata"), Set(lay, "strata", RR), W.TIP_STRATA)
    S:Skip()

    S = L:Section("Order in the Stack")
    local nums = {}
    for i = 1, #RES.BAR_KEYS do nums[#nums + 1] = { value = i, text = ("Position %d"):format(i) } end
    for _, key in ipairs(RES.BAR_KEYS) do
        S:Dropdown(RES.BAR_LABEL[key], nums, function()
            for i, k in ipairs(lay().order) do if k == key then return i end end
            return 1
        end, function(v)
            local order = lay().order
            local cur
            for i, k in ipairs(order) do if k == key then cur = i end end
            if cur and order[v] then order[cur], order[v] = order[v], order[cur] end
            RR()
        end)
    end
    L:Text("Bars with \"Own position\" are not part of the stack and have their own Edit Mode mover.")
end

function B.GCD(L)
    local ref, br = SecRef("gcd"), SecRef("gcd", "border")
    local S = L:Section("GCD Bar")
    S:Toggle("Enable", Get(ref, "enabled"), Set(ref, "enabled", RG), "A bar that runs with the global cooldown.")
    S:Toggle("Only instant casts", Get(ref, "instantOnly"), Set(ref, "instantOnly", RG), "Stays hidden while you cast or channel.")
    S:Toggle("Always show", Get(ref, "alwaysShow"), Set(ref, "alwaysShow", RG), "Visible (empty) without a global cooldown.")
    S:DependsOn(S:Toggle("Full while idle", Get(ref, "idleFull"), Set(ref, "idleFull", RG), "Used with \"Always show\"."),
        function() return ref().alwaysShow end)
    S:Toggle("Only in instances", Get(ref, "instanceOnly"), Set(ref, "instanceOnly", RG))
    S:Toggle("Empty instead of fill", Get(ref, "deplete"), Set(ref, "deplete", RG))
    S:Slider("Width", 20, 800, 1, Get(ref, "width"), Set(ref, "width", RG), nil, W.PX)
    S:Slider("Height", 1, 40, 1, Get(ref, "height"), Set(ref, "height", RG), nil, W.PX)
    S:Dropdown("Orientation", ORIENT_ITEMS, Get(ref, "orientation"), Set(ref, "orientation", RG))
    S:Toggle("Reverse fill", Get(ref, "reverse"), Set(ref, "reverse", RG))
    local function on() return ref().enabled end
    DependRest(S, 1, on)

    S = L:Section("GCD Style")
    S:Dropdown("Texture", StatusbarItems, Get(ref, "texture"), Set(ref, "texture", RG))
    S:Dropdown("Fill color", GCD_COLOR_ITEMS, Get(ref, "colorMode"), Set(ref, "colorMode", RG))
    S:DependsOn(S:Color("Custom fill color", CGet(ref, "color"), CSet(ref, "color", RG), nil, "Used with fill color \"Custom\"."),
        function() return ref().colorMode == "custom" end)
    S:Dropdown("Background", BG_ITEMS, Get(ref, "bgMode"), Set(ref, "bgMode", RG))
    S:Color("Background color", CGet(ref, "bgColor"), CSet(ref, "bgColor", RG), true)
    BorderRows(S, br, RG)
    S:Toggle("Spark", Get(ref, "spark"), Set(ref, "spark", RG))
    S:DependsOn(S:Color("Spark color", CGet(ref, "sparkColor"), CSet(ref, "sparkColor", RG), true), function() return ref().spark end)
    S:Slider("Opacity", 0.1, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", RG), nil, W.PCT)
    S:Dropdown("Frame strata", STRATA_ITEMS, Get(ref, "strata"), Set(ref, "strata", RG), W.TIP_STRATA)
    DependRest(S, 0, on)
    L:Text("The fill is driven by the game's own timer, so it stays smooth and works while cooldown data is secret.")
end

local CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "DEATHKNIGHT", "SHAMAN",
                      "MAGE", "WARLOCK", "MONK", "DRUID", "DEMONHUNTER", "EVOKER" }
if GUI.isForever then
    -- WoW Forever: the nine classic classes
    CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
end

function B.Totems(L)
    local ref, br = SecRef("totems"), SecRef("totems", "border")
    local cls = SecRef("totems", "classes")
    local S = L:Section("Totem Bar")
    S:Toggle("Enable", Get(ref, "enabled"), Set(ref, "enabled", RT),
        "Totems, statues, mushrooms and other summons the game shows in totem slots.")
    S:Toggle("Right-click to destroy", Get(ref, "clickDestroy"), Set(ref, "clickDestroy", RT),
        "Uses secure click buttons on fixed slot positions (changes apply out of combat).")
    S:DependsOn(S:Toggle("Close gaps", Get(ref, "collapse"), Set(ref, "collapse", RT),
        "Active totems move together. Not available with right-click to destroy (fixed slots)."),
        function() return not ref().clickDestroy end)
    S:Toggle("Tooltips", Get(ref, "tooltip"), Set(ref, "tooltip", RT))
    S:Toggle("Hide Blizzard's totem frame", Get(ref, "hideBlizzard"), Set(ref, "hideBlizzard", RT),
        "Makes Blizzard's own totem icons invisible (only its opacity is changed).")
    S:Skip()
    S:Slider("Icon size", 16, 64, 1, Get(ref, "iconSize"), Set(ref, "iconSize", RT), nil, W.PX)
    S:Slider("Spacing", 0, 20, 1, Get(ref, "spacing"), Set(ref, "spacing", RT), nil, W.PX)
    S:Dropdown("Orientation", ORIENT_ITEMS, Get(ref, "orientation"), Set(ref, "orientation", RT))
    S:Dropdown("Grow", TOTEM_GROW, Get(ref, "grow"), Set(ref, "grow", RT), "Where the icons start when not every slot is used.")
    S:Slider("Icon zoom", 0, 0.3, 0.01, Get(ref, "zoom"), Set(ref, "zoom", RT), "Crops the icon edges.", W.PCT)
    S:Toggle("Cooldown swipe", Get(ref, "swipe"), Set(ref, "swipe", RT))
    S:DependsOn(S:Slider("Swipe opacity", 0, 1, 0.05, Get(ref, "swipeAlpha"), Set(ref, "swipeAlpha", RT), nil, W.PCT),
        function() return ref().swipe end)
    S:Slider("Opacity", 0.1, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", RT), nil, W.PCT)
    BorderRows(S, br, RT)
    S:Dropdown("Frame strata", STRATA_ITEMS, Get(ref, "strata"), Set(ref, "strata", RT), W.TIP_STRATA)
    local function on() return ref().enabled end
    DependRest(S, 1, on)

    local tr = SecRef("totems", "timer")
    S = L:Section("Timer")
    S:Toggle("Show timer", Get(tr, "show"), Set(tr, "show", RT))
    S:Skip()
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(tr, "font"), Set(tr, "font", RT))
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(tr, "outline"), Set(tr, "outline", RT))
    S:Slider("Font size", 6, 32, 1, Get(tr, "size"), Set(tr, "size", RT))
    S:Color("Color", CGet(tr, "color"), CSet(tr, "color", RT))
    S:Dropdown("Anchor", PointItems, Get(tr, "point"), Set(tr, "point", RT))
    S:Skip()
    S:Slider("Offset X", -40, 40, 1, Get(tr, "x"), Set(tr, "x", RT))
    S:Slider("Offset Y", -40, 40, 1, Get(tr, "y"), Set(tr, "y", RT))
    DependRest(S, 0, on)
    DependRest(S, 1, function() return tr().show end)

    S = L:Section("Classes")
    for _, token in ipairs(CLASS_ORDER) do
        local name = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or token
        S:Toggle(name, function() return cls()[token] ~= false end,
            function(v) cls()[token] = (not v) and false or nil; RT() end)
    end
    DependRest(S, 0, on)
end

function B.Swing(L)
    local ref, br, tr = SecRef("swing"), SecRef("swing", "border"), SecRef("swing", "timer")
    local avail = RES.SwingAvailable and RES.SwingAvailable() or false
    if not avail then
        L:Text("|cff888888Needs the game's swing timer data. WoW Forever has it; Retail (Midnight) gives addons no "
            .. "auto attack data. The settings are kept in the profile.|r")
    end
    local function on() return avail and ref().enabled end
    local S = L:Section("Swing Timer")
    S:Toggle("Enable", Get(ref, "enabled"), Set(ref, "enabled", RS),
        "Bars that run with your auto attack: main hand, off hand and ranged (Auto Shot, wands).")
    S:Toggle("Hide Blizzard's swing timer", Get(ref, "hideBlizzard"), Set(ref, "hideBlizzard", RS),
        "Turns the game's own swing timer off while this one is on (and back on when you turn this off).")
    S:Toggle("Main hand", Get(ref, "mainHand"), Set(ref, "mainHand", RS))
    S:Toggle("Off hand", Get(ref, "offHand"), Set(ref, "offHand", RS), "Only shown while you dual wield.")
    S:Toggle("Ranged", Get(ref, "ranged"), Set(ref, "ranged", RS), "Auto Shot and wands; shown while it repeats.")
    S:Skip()
    S:Toggle("Show while auto attacking", Get(ref, "showAttacking"), Set(ref, "showAttacking", RS),
        "Melee bars stay visible (empty) between swings while auto attack is on. Off: only while a swing runs.")
    S:Toggle("Always show", Get(ref, "alwaysShow"), Set(ref, "alwaysShow", RS), "Visible (empty) without auto attack.")
    S:Toggle("Dim out of range", Get(ref, "checkRange"), Set(ref, "checkRange", RS),
        "A bar fades while your target is out of range of that weapon.")
    S:DependsOn(S:Slider("Out of range opacity", 0, 1, 0.05, Get(ref, "rangeAlpha"), Set(ref, "rangeAlpha", RS), nil, W.PCT),
        function() return ref().checkRange end)
    S:Toggle("Only in instances", Get(ref, "instanceOnly"), Set(ref, "instanceOnly", RS))
    S:Toggle("Empty instead of fill", Get(ref, "deplete"), Set(ref, "deplete", RS))
    S:Slider("Width", 20, 800, 1, Get(ref, "width"), Set(ref, "width", RS), nil, W.PX)
    S:Slider("Height", 2, 40, 1, Get(ref, "height"), Set(ref, "height", RS), "Main hand and ranged bar.", W.PX)
    S:DependsOn(S:Slider("Off hand height", 2, 40, 1, Get(ref, "offHeight"), Set(ref, "offHeight", RS), nil, W.PX),
        function() return ref().offHand end)
    S:Slider("Spacing", 0, 20, 1, Get(ref, "spacing"), Set(ref, "spacing", RS), "Gap between the bars.", W.PX)
    S:Toggle("Reverse fill", Get(ref, "reverse"), Set(ref, "reverse", RS))
    S:DependsOn(S.widgets[1], function() return avail end)
    DependRest(S, 1, on)

    S = L:Section("Swing Timer Style")
    S:Dropdown("Texture", StatusbarItems, Get(ref, "texture"), Set(ref, "texture", RS))
    S:Dropdown("Fill color", GCD_COLOR_ITEMS, Get(ref, "colorMode"), Set(ref, "colorMode", RS), "Main hand and ranged bar.")
    S:DependsOn(S:Color("Custom fill color", CGet(ref, "color"), CSet(ref, "color", RS), nil, "Used with fill color \"Custom\"."),
        function() return ref().colorMode == "custom" end)
    S:DependsOn(S:Dropdown("Off hand color", GCD_COLOR_ITEMS, Get(ref, "offColorMode"), Set(ref, "offColorMode", RS)),
        function() return ref().offHand end)
    S:DependsOn(S:Color("Custom off hand color", CGet(ref, "offColor"), CSet(ref, "offColor", RS), nil,
        "Used with off hand color \"Custom\"."), function() return ref().offHand and ref().offColorMode == "custom" end)
    S:Dropdown("Background", BG_ITEMS, Get(ref, "bgMode"), Set(ref, "bgMode", RS))
    S:Color("Background color", CGet(ref, "bgColor"), CSet(ref, "bgColor", RS), true)
    BorderRows(S, br, RS)
    S:Toggle("Spark", Get(ref, "spark"), Set(ref, "spark", RS))
    S:DependsOn(S:Color("Spark color", CGet(ref, "sparkColor"), CSet(ref, "sparkColor", RS), true), function() return ref().spark end)
    S:Slider("Opacity", 0.1, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", RS), nil, W.PCT)
    S:Dropdown("Frame strata", STRATA_ITEMS, Get(ref, "strata"), Set(ref, "strata", RS), W.TIP_STRATA)
    DependRest(S, 0, on)

    S = L:Section("Swing Timer Text")
    S:Toggle("Show time left", Get(tr, "show"), Set(tr, "show", RS), "On the main hand and ranged bar.")
    S:Skip()
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(tr, "font"), Set(tr, "font", RS))
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(tr, "outline"), Set(tr, "outline", RS))
    S:Slider("Font size", 6, 32, 1, Get(tr, "size"), Set(tr, "size", RS))
    S:Color("Color", CGet(tr, "color"), CSet(tr, "color", RS))
    S:Dropdown("Anchor", PointItems, Get(tr, "point"), Set(tr, "point", RS))
    S:Skip()
    S:Slider("Offset X", -40, 40, 1, Get(tr, "x"), Set(tr, "x", RS))
    S:Slider("Offset Y", -40, 40, 1, Get(tr, "y"), Set(tr, "y", RS))
    DependRest(S, 0, on)
    DependRest(S, 1, function() return tr().show end)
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

local function K(fn, key, extra) return function(L) fn(L, key, extra) end end

local function BarTabs(key, specific, countBased)
    local first = { K(B.Bar, key) }
    if specific then table.insert(first, 1, specific) end
    return {
        bar   = Tab(unpack(first)),
        style = Tab(K(B.Style, key), K(B.Card, key, countBased)),
        text  = Tab(K(B.Text, key)),
        vis   = Tab(K(B.Visibility, key)),
    }
end

local PAGES = {
    classres = BarTabs("classres", B.ClassRes, true),
    power    = BarTabs("power", B.Power),
    health   = BarTabs("health", B.Health),
    extra    = BarTabs("extra", B.Extras, false),
    altmana  = BarTabs("altmana", B.AltMana),
}

-- Edit Mode tabs of one mover ("stack" = the bar stack)
function RES:EditTabs(key)
    if key == "stack" then
        return {
            { key = "layout",   label = "Layout",         build = Tab(B.Layout) },
            { key = "classres", label = "Class Resource", build = Tab(B.ClassRes, K(B.Bar, "classres"), K(B.Style, "classres")) },
            { key = "power",    label = "Power",          build = Tab(B.Power, K(B.Bar, "power"), K(B.Style, "power")) },
            { key = "health",   label = "Health",         build = Tab(K(B.Bar, "health"), K(B.Style, "health"), B.Health) },
            { key = "extra",    label = "Class Extras",   build = Tab(B.Extras, K(B.Bar, "extra"), K(B.Bar, "altmana")) },
        }
    end
    local p = PAGES[key]
    return {
        { key = "bar",   label = "Bar",        build = p.bar },
        { key = "style", label = "Style",      build = p.style },
        { key = "text",  label = "Texts",      build = p.text },
        { key = "vis",   label = "Visibility", build = p.vis },
    }
end

function RES:GCDEditTabs()
    return { { key = "gcd", label = "GCD Bar", build = Tab(B.GCD) } }
end

function RES:TotemEditTabs()
    return { { key = "totems", label = "Totems", build = Tab(B.Totems) } }
end

function RES:SwingEditTabs()
    return { { key = "swing", label = "Swing Timer", build = Tab(B.Swing) } }
end

-- full option page of one bar (all sections on one sub-tab)
local function BarPage(key, specific, countBased, extra)
    local parts = {}
    if specific then parts[#parts + 1] = specific end
    parts[#parts + 1] = K(B.Bar, key)
    parts[#parts + 1] = K(B.Style, key)
    parts[#parts + 1] = K(B.Text, key)
    parts[#parts + 1] = K(B.Card, key, countBased)
    parts[#parts + 1] = K(B.Visibility, key)
    if extra then for _, fn in ipairs(extra) do parts[#parts + 1] = fn end end
    return Tab(unpack(parts))
end

local function AltManaSection(L)
    L:Header("Alternate Mana")
    B.AltMana(L)
    B.Bar(L, "altmana")
    B.Style(L, "altmana")
    B.Text(L, "altmana")
    B.Visibility(L, "altmana")
end

local resourcesTab = {
    key = "resources", label = "Resources",
    subtabs = {
        { key = "layout",   label = "Layout",         build = Tab(B.Layout) },
        { key = "classres", label = "Class Resource", build = BarPage("classres", B.ClassRes, true) },
        { key = "power",    label = "Power",          build = BarPage("power", B.Power) },
        { key = "health",   label = "Health",         build = BarPage("health", nil, false, { B.Health }) },
        { key = "extras",   label = "Class Extras",   build = BarPage("extra", B.Extras, false, { AltManaSection }) },
        { key = "gcd",      label = "GCD",            build = Tab(B.GCD) },
        { key = "totems",   label = "Totems",         build = Tab(B.Totems) },
    },
}
-- swing timer: only where the game has swing data (WoW Forever); Retail has none
if RES.SwingAvailable and RES.SwingAvailable() then
    table.insert(resourcesTab.subtabs, { key = "swing", label = "Swing Timer", build = Tab(B.Swing) })
end
RES.OptionsTab = resourcesTab

-- hand the tab to the Cooldown Manager page (read when its page registers;
-- AddOptionsTab covers a late load)
if CDM.AddOptionsTab and GUI.Options and GUI.Options.pages and GUI.Options.pages.cooldownmanager then
    CDM:AddOptionsTab(resourcesTab)
else
    CDM.extraTabs = CDM.extraTabs or {}
    table.insert(CDM.extraTabs, resourcesTab)
end

CDM.broken = nil

-- Edit Mode "Elements" list: "Own position" per bar can be switched there
if GUI.RegisterOptionalMover then
    for _, k in ipairs(RES.BAR_KEYS) do
        local ref = BarRef(k)
        GUI:RegisterOptionalMover({
            position = true, key = RES:MoverKey(k), label = "Resources: " .. RES.BAR_LABEL[k], page = "cooldownmanager", tab = "resources",
            desc = "The bar leaves the bar stack and gets its own position, width and orientation (Resources > Own position).",
            isEnabled = function() return ref().ownPosition and true or false end,
            setEnabled = function(on) ref().ownPosition = on and true or false; RR() end,
            isAvailable = function()
                if not CDM:IsEnabled() then return false, "Module Cooldown Manager is off" end
                if not ref().enabled then return false, "Bar is off" end
                return true
            end,
        })
    end
end

-- Edit Mode "Elements" list: GCD bar, totems and swing timer can be switched
-- on / off there (also while they are off)
if GUI.RegisterOptionalMover then
    local function Optional(key, label, desc, ref, apply)
        GUI:RegisterOptionalMover({
            key = key, label = label, page = "cooldownmanager", tab = "resources",
            desc = desc,
            isEnabled = function() return RES:DB() and ref().enabled and true or false end,
            setEnabled = function(on) ref().enabled = on and true or false; apply() end,
            isAvailable = function()
                if not CDM:IsEnabled() then return false, "Module Cooldown Manager is off" end
                return true
            end,
        })
    end
    Optional("RES_GCD", "Resources: GCD", "A bar that runs with the global cooldown.", SecRef("gcd"), RG)
    Optional("RES_Totems", "Resources: Totems", "Your active totems as icons with their time left.",
        SecRef("totems"), RT)
    -- swing timer: only where the game has swing data (WoW Forever)
    if RES.SwingAvailable and RES.SwingAvailable() then
        Optional("RES_Swing", "Resources: Swing Timer", "Bars that run with your auto attack.", SecRef("swing"), RS)
    end
end
