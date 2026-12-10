-------------------------------------------------------------------------------
-- GravityUI - Skyriding options
-- Tabs: General | Visibility | Bars (Charges | Second Wind | Speed) | Texts |
--       Abilities
-- The same section builders feed the Edit Mode panel of the "Skyriding"
-- element, so both always edit the same values. Getters resolve the profile
-- tables lazily (profile switches / section resets keep working); every
-- setter applies live.
-------------------------------------------------------------------------------
local _, GUI = ...
local SR = GUI:GetModule("Skyriding")
if not SR then return end

local W = GUI.Widgets
local T = GUI.Theme

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local VISIBILITY = Items({ { "AUTO", "Auto (fade after landing)" }, { "MOUNTED", "While skyriding" }, { "ALWAYS", "Always" } })
local SW_MODE = Items({ { "MINIBAR", "Bar below the charges" }, { "PIPS", "Dots above the charges" }, { "TEXT", "Text below" },
                        { "HIDDEN", "Hidden" } })
local SPEED_FMT = Items({ { "PERCENT", "Percent of run speed (830%)" }, { "RAW", "Yards per second (58.1)" } })
local BAR_POS = Items({ { "TOP", "Above the charges" }, { "BOTTOM", "Below the column" } })
local THRILL_SRC = Items({ { "AURA", "Thrill of the Skies buff" }, { "SPEED", "Speed threshold only" } })
local CHARGE_FMT = Items({ { "CURRENT", "Current (4)" }, { "FRACTION", "Fraction (4/6)" } })
local SIDE = Items({ { "RIGHT", "Right of the bars" }, { "LEFT", "Left of the bars" } })

local function PointItems()
    local out = {}
    for _, p in ipairs(GUI.MOVER_POINTS) do out[#out + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end
    return out
end

local function Textures()
    local out = { { value = "", text = "Theme statusbar" }, { value = "Solid", text = "Solid (flat color)" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local function Ref(...)
    local path = { ... }
    return function()
        local t = GUI.db.profile.skyriding
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end
local function R() SR:Refresh() end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k) return function(v) ref()[k] = v; R() end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k) return function(r, g, b, a) ref()[k] = { r, g, b, a }; R() end end

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

local function Fonts(S, ref)
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font"),
        "Global font = the theme font (Global Settings > Theme).")
    S:Dropdown("Font outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline"),
        "Global outline keeps these texts outlined (they sit on the bars).")
    S:Slider("Font size", 6, 32, 1, Get(ref, "size"), Set(ref, "size"))
end

local function Position(S, ref, label)
    S:Dropdown(label .. " anchor", PointItems, Get(ref, "point"), Set(ref, "point"))
    S:Slider(label .. " offset X", -200, 200, 1, Get(ref, "x"), Set(ref, "x"))
    S:Slider(label .. " offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y"))
end

-- grey out every control built after `from` in section S while fn() is false
local function DependRest(S, from, fn)
    for i = from + 1, #S.widgets do S:DependsOn(S.widgets[i], fn) end
end

local function Tab(...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L) end
        return L
    end
end

local B = {}
SR.OptionBuilders = B

-------------------------------------------------------------------------------
-- General / Visibility
-------------------------------------------------------------------------------
function B.General(L)
    local r = Ref()
    local S = L:Section("Skyriding HUD")
    Note(S, "Shows the shared charges of Skyward Ascent and Surge Forward with the recharge of the next one, "
        .. "Second Wind, your speed and optional ability cooldowns while skyriding. Steady Flight has no charges, "
        .. "so the HUD treats it like walking.")
    S:Toggle("Preview", function() return SR.preview end, function(v) SR:SetPreview(v) end,
        "Shows the HUD with sample values while the options are open (Edit Mode always previews it).")
    S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end)

    S = L:Section("Layout")
    S:Slider("Width", 60, 600, 1, Get(r, "width"), Set(r, "width"), nil, W.PX)
    S:Slider("Row spacing", 0, 20, 1, Get(r, "gap"), Set(r, "gap"), "Gap between the charges, Second Wind and speed rows.", W.PX)
    S:Dropdown("Bar texture", Textures, Get(r, "texture"), Set(r, "texture"))
    S:Color("Background", CGet(r, "bgColor"), CSet(r, "bgColor"), true)
    S:Slider("Border size", 0, 4, 1, Get(Ref("border"), "size"), Set(Ref("border"), "size"), "Physical pixels, 0 = no border.", W.PX)
    S:DependsOn(S:Color("Border color", CGet(Ref("border"), "color"), CSet(Ref("border"), "color"), true),
        function() return (Ref("border")().size or 0) > 0 end)
end

function B.Visibility(L)
    local r = Ref()
    local S = L:Section("Visibility")
    S:Dropdown("Show", VISIBILITY, Get(r, "visibility"), Set(r, "visibility"),
        "Auto: while airborne, then fades out after the delay on the ground. While skyriding: as long as you sit on a skyriding mount where skyriding works.")
    S:DependsOn(S:Slider("Fade delay", 0, 10, 0.5, Get(r, "fadeDelay"), Set(r, "fadeDelay"),
        "Auto: time on the ground before the HUD fades.", W.SEC), function() return r().visibility == "AUTO" end)
    S:Slider("Fade duration", 0.1, 1, 0.05, Get(r, "fadeDuration"), Set(r, "fadeDuration"), "How long fading in / out takes.", "%.2f s")
    S:Toggle("Hide in combat", Get(r, "hideInCombat"), Set(r, "hideInCombat"))
    S:Toggle("Hide in instances", Get(r, "hideInInstances"), Set(r, "hideInInstances"),
        "Dungeons, raids, arenas, battlegrounds and scenarios (skyriding is not possible there).")
end

-------------------------------------------------------------------------------
-- Bars
-------------------------------------------------------------------------------
function B.Charges(L)
    local c = Ref("charges")
    local S = L:Section("Charges")
    S:Slider("Height", 2, 40, 1, Get(c, "height"), Set(c, "height"), nil, W.PX)
    S:Slider("Pip spacing", 0, 12, 1, Get(c, "spacing"), Set(c, "spacing"), "0 = one continuous bar with markers, more = separate pips.", W.PX)
    S:Toggle("Accent color", Get(c, "useAccent"), Set(c, "useAccent"), "Uses the theme accent color.")
    S:DependsOn(S:Color("Fill color", CGet(c, "color"), CSet(c, "color"), true), function() return not c().useAccent end)
    S:Toggle("Show recharge", Get(c, "recharge"), Set(c, "recharge"), "Fills the next charge while it recharges.")
    S:DependAll(function() return c().recharge end,
        S:Color("Recharge color", CGet(c, "rechargeColor"), CSet(c, "rechargeColor"), true),
        S:Toggle("Pulse while recharging", Get(c, "pulse"), Set(c, "pulse")))
    S:Toggle("Smooth fill", Get(c, "smooth"), Set(c, "smooth"))
    local function continuous() return (c().spacing or 0) == 0 end
    S:DependsOn(S:Toggle("Markers", Get(c, "markers"), Set(c, "markers"),
        "Lines between the charges of the continuous bar (pip spacing 0)."), continuous)
    S:DependAll(function() return continuous() and c().markers end,
        S:Slider("Marker size", 1, 4, 1, Get(c, "markerSize"), Set(c, "markerSize"), nil, W.PX),
        S:Color("Marker color", CGet(c, "markerColor"), CSet(c, "markerColor"), true))
    S:Toggle("Flash on a new charge", Get(c, "flash"), Set(c, "flash"))
    S:Toggle("Sound on a new charge", Get(c, "sound"), Set(c, "sound"))
end

function B.SecondWind(L)
    local s = Ref("secondWind")
    local S = L:Section("Second Wind")
    S:Dropdown("Style", SW_MODE, Get(s, "mode"), Set(s, "mode"))
    local function mode(...) local m = s().mode for i = 1, select("#", ...) do if m == select(i, ...) then return true end end end
    S:DependsOn(S:Slider("Bar height", 2, 30, 1, Get(s, "height"), Set(s, "height"), nil, W.PX),
        function() return mode("MINIBAR") end)
    S:DependsOn(S:Slider("Dot size", 3, 20, 1, Get(s, "pipSize"), Set(s, "pipSize"), nil, W.PX),
        function() return mode("PIPS") end)
    local function shown() return not mode("HIDDEN") end
    S:DependsOn(S:Toggle("Accent color", Get(s, "useAccent"), Set(s, "useAccent")), shown)
    S:DependsOn(S:Color("Fill color", CGet(s, "color"), CSet(s, "color"), true),
        function() return shown() and not s().useAccent end)
    S:DependAll(function() return mode("MINIBAR", "PIPS") end,
        S:Color("Recharge color", CGet(s, "rechargeColor"), CSet(s, "rechargeColor"), true),
        S:Color("Background", CGet(s, "bgColor"), CSet(s, "bgColor"), true))
    Note(S, "Second Wind refills your charges; its own charges show here once you have learned it.")
end

function B.Speed(L)
    local s = Ref("speed")
    local S = L:Section("Speed")
    S:Dropdown("Speed format", SPEED_FMT, Get(s, "format"), Set(s, "format"))
    S:Toggle("Speed bar", Get(s, "bar"), Set(s, "bar"))
    S:DependAll(function() return s().bar end,
        S:Dropdown("Bar position", BAR_POS, Get(s, "barPos"), Set(s, "barPos")),
        S:Slider("Bar height", 2, 30, 1, Get(s, "barHeight"), Set(s, "barHeight"), nil, W.PX),
        S:Slider("Full bar at", 400, 2000, 10, Get(s, "maxSpeed"), Set(s, "maxSpeed"), "Speed in percent that fills the bar.", "%d%%"),
        S:Color("Bar color", CGet(s, "color"), CSet(s, "color"), true))

    S = L:Section("Thrill of the Skies")
    S:Toggle("Recolor during Thrill", Get(s, "thrill"), Set(s, "thrill"), "Colors the speed bar while Thrill of the Skies is up (faster recharge).")
    local function thrill() return s().thrill end
    S:DependAll(thrill,
        S:Dropdown("Detect by", THRILL_SRC, Get(s, "thrillSource"), Set(s, "thrillSource"),
            "The buff is exact; when the game hides it, the threshold is used."),
        S:Slider("Threshold", 300, 1500, 1, Get(s, "thrillThreshold"), Set(s, "thrillThreshold"), "Speed in percent of run speed.", "%d%%"),
        S:Color("Thrill color", CGet(s, "thrillColor"), CSet(s, "thrillColor"), true),
        S:Toggle("Color the speed text", Get(s, "thrillText"), Set(s, "thrillText")))
    S:DependsOn(S:Toggle("Threshold tick", Get(s, "tick"), Set(s, "tick"), "A thin line on the speed bar at the threshold."),
        function() return thrill() and s().bar end)
end

-------------------------------------------------------------------------------
-- Texts
-------------------------------------------------------------------------------
function B.Texts(L)
    local c = Ref("texts", "charges")
    local S = L:Section("Charge Count")
    S:Toggle("Show", Get(c, "show"), Set(c, "show"))
    S:Dropdown("Format", CHARGE_FMT, Get(c, "format"), Set(c, "format"))
    S:Color("Color", CGet(c, "color"), CSet(c, "color"))
    Fonts(S, c)
    Position(S, c, "Text")
    DependRest(S, 1, function() return c().show end)

    local s = Ref("texts", "speed")
    S = L:Section("Speed")
    S:Toggle("Show", Get(s, "show"), Set(s, "show"))
    S:Toggle("On the speed bar", Get(s, "onBar"), Set(s, "onBar"), "While the speed bar is shown the text sits on it, else on the charges.")
    S:Color("Color", CGet(s, "color"), CSet(s, "color"))
    Fonts(S, s)
    Position(S, s, "Text")
    DependRest(S, 1, function() return s().show end)

    local w = Ref("texts", "secondWind")
    S = L:Section("Second Wind Text")
    Note(S, "Used by the Second Wind style \"Text below\". Its color is the Second Wind fill color.")
    Fonts(S, w)
    S:Slider("Text offset X", -200, 200, 1, Get(w, "x"), Set(w, "x"))
    S:Slider("Text offset Y", -100, 100, 1, Get(w, "y"), Set(w, "y"))
    DependRest(S, 1, function() return GUI.db.profile.skyriding.secondWind.mode == "TEXT" end)

    local cd = Ref("texts", "cooldown")
    S = L:Section("Cooldown Numbers")
    S:Toggle("Show", Get(cd, "show"), Set(cd, "show"), "Remaining time on the ability icons.")
    S:Color("Color", CGet(cd, "color"), CSet(cd, "color"))
    Fonts(S, cd)
    Position(S, cd, "Text")
    DependRest(S, 1, function() return cd().show end)
end

-------------------------------------------------------------------------------
-- Abilities
-------------------------------------------------------------------------------
function B.Abilities(L)
    local a = Ref("abilities")
    local S = L:Section("Ability Icons")
    S:Toggle("Show icons", Get(a, "show"), Set(a, "show"), "Cooldown icons beside the bars.")
    S:Toggle("Whirling Surge", Get(a, "whirling"), Set(a, "whirling"))
    S:Toggle("Aerial Halt", Get(a, "aerialHalt"), Set(a, "aerialHalt"))
    S:Dropdown("Side", SIDE, Get(a, "side"), Set(a, "side"))
    S:Slider("Size", 0, 64, 1, Get(a, "size"), Set(a, "size"), "0 (Auto) = as tall as the bars.", W.AUTO_PX)
    S:Slider("Spacing", 0, 20, 1, Get(a, "spacing"), Set(a, "spacing"), nil, W.PX)
    S:Toggle("Desaturate on cooldown", Get(a, "desaturate"), Set(a, "desaturate"))
    DependRest(S, 1, function() return a().show end)
    Note(S, "Skyward Ascent and Surge Forward share the charges of the bar, so they need no icon.")
end

-------------------------------------------------------------------------------
-- Edit Mode panel ("Position" is added by the panel)
-------------------------------------------------------------------------------
function SR:EditTabs()
    return {
        { key = "general", label = "General", build = Tab(B.General, B.Visibility) },
        { key = "bars", label = "Bars", build = Tab(B.Charges, B.SecondWind, B.Speed) },
        { key = "texts", label = "Texts", build = Tab(B.Texts) },
        { key = "abilities", label = "Abilities", build = Tab(B.Abilities) },
    }
end
if GUI:GetMover(SR.MOVER) then GUI:SetMoverSettings(SR.MOVER, SR:EditTabs()) end

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
GUI.Options:RegisterPage({
    key = "skyriding", label = "Skyriding", order = 60, group = "Modules",
    module = "Skyriding",
    desc = "Skyriding charges with recharge, Second Wind, speed with Thrill of the Skies and ability cooldowns.",
    keywords = "skyriding dragonriding dragon riding vigor charges skyward ascent surge forward second wind speed thrill of the skies whirling surge aerial halt mount flying glide",
    tabs = {
        { key = "general", label = "General", build = Tab(B.General) },
        { key = "visibility", label = "Visibility", build = Tab(B.Visibility) },
        { key = "bars", label = "Bars", subtabs = {
            { key = "charges", label = "Charges", build = Tab(B.Charges) },
            { key = "secondwind", label = "Second Wind", build = Tab(B.SecondWind) },
            { key = "speed", label = "Speed", build = Tab(B.Speed) },
        } },
        { key = "texts", label = "Texts", build = Tab(B.Texts) },
        { key = "abilities", label = "Abilities", build = Tab(B.Abilities) },
    },
})
