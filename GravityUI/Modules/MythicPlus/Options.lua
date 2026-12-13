-------------------------------------------------------------------------------
-- GravityUI - Mythic+ options
-- Tabs: Timer (General | Clock & Bar | Thresholds | Forces | Bosses) |
--       Kick Tracker (General | Bars | Nameplates) |
--       Targeted Spells (General | Bars | Text) |
--       Teleports (Teleporter | Group List | Reminder)
-- The same section builders feed the Edit Mode panels of the timer and the
-- kick bars, so both always edit the same values. Getters resolve the
-- profile tables lazily (profile switches / section resets keep working);
-- every setter applies live.
-------------------------------------------------------------------------------
local _, GUI = ...
local MP = GUI:GetModule("MythicPlus")
if not MP then return end

local W = GUI.Widgets
local T = GUI.Theme

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local ALIGN = Items({ { "LEFT", "Left" }, { "RIGHT", "Right" } })
local TITLE_POS = Items({ { "ABOVE", "Above the clock" }, { "BELOW", "Below the clock" } })
local BAR_STYLE = Items({ { "TICKS", "One bar with ticks" }, { "SEGMENTS", "Three segments with gaps" } })
local GRAD_DIR = Items({ { "HORIZONTAL", "Horizontal" }, { "VERTICAL", "Vertical" } })
local FORCES_FMT = Items({ { "PERCENT", "Percent  (78.33%)" }, { "COUNT", "Count / total  (188/240)" },
                           { "COUNT_PERCENT", "Count / total + percent" }, { "COUNT_REMAINING", "Count / total + remaining" },
                           { "REMAINING", "Remaining count" } })
local FORCES_PCT = Items({ { "LABEL", "In the label" }, { "BAR", "Inside the bar" }, { "BESIDE", "Next to the bar" } })
local FORCES_POS = Items({ { "BOTTOM", "Below the bosses" }, { "UNDER_BAR", "Under the timer bar" } })
local TIME_POS = Items({ { "RIGHT", "Right of the name" }, { "LEFT", "Left of the name" } })
local COMPARE = Items({ { "NONE", "Off" }, { "DUNGEON", "Same dungeon" }, { "LEVEL", "Same dungeon + level" },
                        { "LEVEL_AFFIX", "Same dungeon + level + affixes" } })
local GROW = Items({ { false, "Down" }, { true, "Up" } })
local BG_MODE = Items({ { "class", "Darkened bar color" }, { "custom", "Custom color" } })
local BAR_MODE = Items({ { "class", "Class color" }, { "accent", "Accent color" }, { "custom", "Custom color" } })
local TEXT_COLOR = Items({ { "white", "White" }, { "class", "Class color" }, { "custom", "Custom color" } })
local PLATE_STYLE = Items({ { "kick", "Interrupt spell" }, { "spec", "Specialization" }, { "class", "Class" } })
local PLATE_ANCHOR = Items({ { "LEFT", "Left of the plate" }, { "RIGHT", "Right of the plate" }, { "TOP", "Above the plate" },
                             { "BOTTOM", "Below the plate" } })
local TIMER_POS = Items({ { "CENTER", "Center" }, { "TOPLEFT", "Top left" }, { "TOPRIGHT", "Top right" },
                          { "BOTTOMLEFT", "Bottom left" }, { "BOTTOMRIGHT", "Bottom right" } })
local CAST_WHERE = Items({ { "mythic", "Mythic & Mythic+ dungeons" }, { "dungeon", "All dungeons" }, { "all", "Everywhere" } })

local function MarkerItems()
    local out = { { value = 0, text = "None" } }
    for i = 1, 8 do
        out[#out + 1] = { value = i, text = ("|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%d:14|t  %s"):format(i, _G["RAID_TARGET_" .. i] or ("Marker " .. i)) }
    end
    return out
end

local function StatusbarItems(label)
    local out = { { value = "", text = label or "Theme statusbar" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end
local function BarTextures() return StatusbarItems() end
local function BgTextures() return StatusbarItems("Solid") end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local function Ref(...)
    local path = { ... }
    return function()
        local t = GUI.db.profile.mythicplus
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end
local function R() MP:Refresh() end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k) return function(v) ref()[k] = v; R() end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k) return function(r, g, b, a) ref()[k] = { r, g, b, a }; R() end end

-- Greying out (S:DependsOn): Need() gives one row its own condition (which
-- already includes the feature switch), Sweep() gives every other row of a
-- section the condition of its feature switch.
local function All(...)
    local fns = { ... }
    return function()
        for _, f in ipairs(fns) do if not f() then return false end end
        return true
    end
end
local function Not(f) return function() return not f() end end
local function Is(ref, k, v) return function() return ref()[k] == v end end
local function IsNot(ref, k, v) return function() return ref()[k] ~= v end end
local function Need(S, ctrl, fn)
    ctrl.gDep = true
    return S:DependsOn(ctrl, fn)
end
local function NeedAll(S, fn, ...)
    for i = 1, select("#", ...) do Need(S, (select(i, ...)), fn) end
end
local function Sweep(S, fn, from, to)
    for i = from or 1, to or #S.widgets do
        local c = S.widgets[i]
        if not c.gDep then
            c.gDep = true
            S:DependsOn(c, fn)
        end
    end
end

-- feature switches
local timerOn = Get(Ref("timer"), "enabled")
local kickOn = Get(Ref("kick"), "enabled")
local teleOn = Get(Ref("teleports"), "enabled")
local keysOn = Get(Ref("keys"), "enabled")
local reminderOn = Get(Ref("reminder"), "enabled")
local gfOn = Get(Ref("groupfinder"), "enabled")
local castsOn = Get(Ref("casts"), "enabled")

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

-- font / outline / font size of one text; returns the three controls
local function Fonts(S, ref, minS, maxS, label)
    local font = S:Dropdown((label and (label .. " font")) or "Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font"),
        "Global font = the theme font (Global Settings > Theme).")
    local outline = S:Dropdown((label and (label .. " outline")) or "Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline"))
    local size = S:Slider((label and (label .. " font size")) or "Font size", minS or 6, maxS or 24, 1, Get(ref, "size"), Set(ref, "size"))
    return font, outline, size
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
MP.OptionBuilders = B

-------------------------------------------------------------------------------
-- Timer
-------------------------------------------------------------------------------
function B.TimerGeneral(L)
    local ref = Ref("timer")
    local S = L:Section("Mythic+ Timer")
    S:Toggle("Enable timer", Get(ref, "enabled"), Set(ref, "enabled"),
        "Keystone clock with chest thresholds, deaths, bosses and enemy forces. Shows while a key runs (and in Edit Mode).")
    S:Toggle("Preview", function() return MP.previewTimer end, function(v) MP:SetPreview("timer", v) end,
        "Shows the timer with sample data while the options are open.")
    S:Toggle("Fade Blizzard's objective tracker", Get(Ref(), "hideTracker"), Set(Ref(), "hideTracker"),
        "While a key runs (and until you leave the finished dungeon) the tracker is faded to invisible. Only its opacity changes, so it stays taint-free.")
    S:Dropdown("Text alignment", ALIGN, Get(ref, "align"), Set(ref, "align"))
    S:Slider("Scale", 0.5, 2, 0.05, Get(ref, "scale"), Set(ref, "scale"), nil, W.PCT)
    S:Slider("Frame width", 180, 420, 1, Get(ref, "width"), Set(ref, "width"))
    S:Slider("Background opacity", 0, 1, 0.05, Get(ref, "bgAlpha"), Set(ref, "bgAlpha"), "0% = no background.", W.PCT)
    S:Slider("Row spacing", 0, 20, 1, Get(ref, "rowGap"), Set(ref, "rowGap"))
    S:Toggle("Accent strip", Get(ref, "accentStrip"), Set(ref, "accentStrip"), "A thin accent colored line on the aligned edge.")
    Sweep(S, timerOn, 2)
    S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end)
end

function B.Title(L)
    local t, a, g, tm = Ref("timer", "title"), Ref("timer", "affixes"), Ref("timer", "gaps"), Ref("timer")
    local title = All(timerOn, Get(t, "show"))
    local affix = All(timerOn, Get(a, "show"))
    local S = L:Section("Title & Affixes")
    S:Toggle("Show title", Get(t, "show"), Set(t, "show"), "\"+level  dungeon name\".")
    Need(S, S:Toggle("Dungeon name", Get(t, "dungeon"), Set(t, "dungeon"), "Off: the title is only \"+level\"."), title)
    Need(S, S:Toggle("Key level on the clock line", Get(t, "levelOnClock"), Set(t, "levelOnClock"),
        "Only without the dungeon name: \"+level |\" moves in front of the clock and the title row goes away."),
        All(title, Not(Get(t, "dungeon"))))
    Need(S, S:Slider("Key level spacing", 0, 40, 1, Get(t, "levelSpacing"), Set(t, "levelSpacing"),
        "Gap between \"+level |\" and the clock.", W.PX), All(title, Not(Get(t, "dungeon")), Get(t, "levelOnClock")))
    Need(S, S:Toggle("Title in accent color", Get(t, "useAccent"), Set(t, "useAccent")), title)
    Need(S, S:Color("Title color", CGet(t, "color"), CSet(t, "color")), All(title, Not(Get(t, "useAccent"))))
    NeedAll(S, title, Fonts(S, Ref("timer", "title", "text"), 8, 24, "Title"))
    S:Toggle("Show affixes", Get(a, "show"), Set(a, "show"))
    Need(S, S:Color("Affix color", CGet(a, "color"), CSet(a, "color")), affix)
    NeedAll(S, affix, Fonts(S, Ref("timer", "affixes", "text"), 6, 20, "Affix"))
    S:Dropdown("Title position", TITLE_POS, Get(tm, "titlePos"), Set(tm, "titlePos"))
    Need(S, S:Slider("Gap above deaths", -10, 30, 1, Get(g, "aboveDeaths"), Set(g, "aboveDeaths"), "Title above the clock."),
        All(timerOn, Is(tm, "titlePos", "ABOVE")))
    Need(S, S:Slider("Gap below the clock", -10, 30, 1, Get(g, "belowClock"), Set(g, "belowClock"), "Title below the clock."),
        All(timerOn, Is(tm, "titlePos", "BELOW")))
    Need(S, S:Slider("Gap above the bar", -10, 30, 1, Get(g, "belowBar"), Set(g, "belowBar"), "Title below the clock."),
        All(timerOn, Is(tm, "titlePos", "BELOW")))
    Sweep(S, timerOn)
end

function B.Deaths(L)
    local d = Ref("timer", "deaths")
    local S = L:Section("Deaths")
    S:Toggle("Show deaths", Get(d, "show"), Set(d, "show"), "\"3 Deaths  -00:15\" (count and time lost).")
    S:Toggle("Tooltip: who died", Get(d, "tooltip"), Set(d, "tooltip"), "Hover the deaths line for a per-player list.")
    S:Color("Color", CGet(d, "color"), CSet(d, "color"))
    S:Skip()
    Fonts(S, Ref("timer", "deaths", "text"), 8, 24)
    Sweep(S, timerOn, 1, 1)
    Sweep(S, All(timerOn, Get(d, "show")), 2)
end

function B.Clock(L)
    local c = Ref("timer", "clock")
    local S = L:Section("Clock")
    S:Dropdown("Format", MP.Timer and MP.Timer.FORMATS or {}, Get(c, "format"), Set(c, "format"))
    S:Slider("Detail size", 6, 24, 1, Get(c, "detailSize"), Set(c, "detailSize"), "Font size of the \"Remaining + detail\" format and the key level prefix.")
    Fonts(S, Ref("timer", "clock", "text"), 10, 32)
    S:Color("Color", CGet(c, "color"), CSet(c, "color"))
    S:Color("Over time", CGet(c, "expiredColor"), CSet(c, "expiredColor"), nil, "Clock color once the key is over time.")
    Sweep(S, timerOn)
end

function B.Bar(L)
    local b, gr, tm = Ref("timer", "bar"), Ref("timer", "bar", "gradient"), Ref("timer")
    local bar = All(timerOn, Get(b, "show"))
    local ticks = All(bar, Is(b, "style", "TICKS"))
    local grad = All(bar, Get(gr, "enabled"))
    local inside = All(bar, Get(b, "inside"))
    local S = L:Section("Timer Bar")
    S:Toggle("Show timer bar", Get(b, "show"), Set(b, "show"))
    Need(S, S:Slider("Bar width", 120, 420, 1, Get(tm, "barWidth"), Set(tm, "barWidth"), "Timer and forces bar (at most the frame width minus padding)."),
        timerOn)
    S:Slider("Height", 4, 30, 1, Get(b, "height"), Set(b, "height"))
    S:Dropdown("Style", BAR_STYLE, Get(b, "style"), Set(b, "style"),
        "Ticks: one bar, ticks at +3 and +2. Segments: three bars (+3 / +2 / +1 windows) that fill one after another.")
    S:Dropdown("Texture", BarTextures, Get(b, "texture"), Set(b, "texture"))
    S:Dropdown("Background texture", BgTextures, Get(b, "bgTexture"), Set(b, "bgTexture"))
    Need(S, S:Slider("Passed tick opacity", 0, 1, 0.05, Get(b, "tickAlpha"), Set(b, "tickAlpha"), "Opacity of a tick once its chest is lost.", W.PCT), ticks)
    Need(S, S:Slider("Segment gap", 0, 12, 1, Get(b, "segmentGap"), Set(b, "segmentGap"), "Gap between the three segments.", W.PX),
        All(bar, Is(b, "style", "SEGMENTS")))
    Need(S, S:Toggle("Custom tick color", Get(b, "tickCustom"), Set(b, "tickCustom"), "Off: ticks use the +3 / +2 colors until passed."), ticks)
    Need(S, S:Color("Tick color", CGet(b, "tickColor"), CSet(b, "tickColor"), nil, "Passed ticks always use this color."), ticks)
    S:Toggle("Custom fill color", Get(b, "customColor"), Set(b, "customColor"), "Off: the fill takes the color of the chest you are on track for.")
    Need(S, S:Color("Fill color", CGet(b, "color"), CSet(b, "color")), All(bar, Get(b, "customColor")))
    S:Toggle("Gradient", Get(gr, "enabled"), Set(gr, "enabled"))
    Need(S, S:Dropdown("Gradient direction", GRAD_DIR, Get(gr, "dir"), Set(gr, "dir")), grad)
    Need(S, S:Color("Gradient end color", CGet(gr, "color"), CSet(gr, "color")), grad)
    S:Skip()
    S:Toggle("Clock inside the bar", Get(b, "inside"), Set(b, "inside"))
    Need(S, S:Toggle("Left-aligned inside", Get(b, "insideLeft"), Set(b, "insideLeft")), inside)
    Need(S, S:Slider("Inside: bar height", 8, 40, 1, Get(b, "insideHeight"), Set(b, "insideHeight")), inside)
    Need(S, S:Slider("Inside: fill opacity", 0, 1, 0.05, Get(b, "insideAlpha"), Set(b, "insideAlpha"), nil, W.PCT), inside)
    Need(S, S:Slider("Inside: font size", 6, 24, 1, Get(b, "insideSize"), Set(b, "insideSize")), inside)
    Sweep(S, timerOn, 1, 1)
    Sweep(S, bar, 2)
end

function B.Border(L)
    local b = Ref("timer", "border")
    local S = L:Section("Bar Border")
    S:Toggle("Bar borders", Get(b, "enabled"), Set(b, "enabled"), "Pixel border around the timer bar (each segment) and the forces bar.")
    S:Slider("Border size", 1, 8, 1, Get(b, "size"), Set(b, "size"), nil, W.PX)
    S:Color("Border color", CGet(b, "color"), CSet(b, "color"), true)
    S:Toggle("Forces bar too", Get(b, "forces"), Set(b, "forces"))
    Sweep(S, timerOn, 1, 1)
    Sweep(S, All(timerOn, Get(b, "enabled")), 2)
end

function B.Thresholds(L)
    local S = L:Section("Chest Thresholds")
    Note(S, "+3 / +2: countdown until that chest is lost (its own time in gray once lost). +1: time left on the key.")
    for _, e in ipairs({ { "plus3", "+3" }, { "plus2", "+2" }, { "plus1", "+1" } }) do
        local ref = Ref("timer", "thresholds", e[1])
        local on = All(timerOn, Get(ref, "show"))
        S:Toggle(e[2] .. " text", Get(ref, "show"), Set(ref, "show"))
        NeedAll(S, on,
            S:Color(e[2] .. " color", CGet(ref, "color"), CSet(ref, "color")),
            S:Toggle(e[2] .. " always white", Get(ref, "white"), Set(ref, "white")),
            S:Slider(e[2] .. " font size", 6, 20, 1, Get(ref, "size"), Set(ref, "size")),
            S:Slider(e[2] .. " offset X", -80, 80, 1, Get(ref, "x"), Set(ref, "x")),
            S:Slider(e[2] .. " offset Y", -40, 40, 1, Get(ref, "y"), Set(ref, "y")))
    end
    local tx = Ref("timer", "thresholds", "text")
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(tx, "font"), Set(tx, "font"))
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(tx, "outline"), Set(tx, "outline"))
    Sweep(S, timerOn)
end

function B.Forces(L)
    local f, gr, p = Ref("timer", "forces"), Ref("timer", "forces", "gradient"), Ref("timer", "forces", "pull")
    local forces = All(timerOn, Get(f, "show"))
    local grad = All(forces, Get(gr, "enabled"))
    local S = L:Section("Enemy Forces")
    S:Toggle("Show enemy forces", Get(f, "show"), Set(f, "show"))
    S:Dropdown("Position", FORCES_POS, Get(f, "pos"), Set(f, "pos"))
    S:Dropdown("Text format", FORCES_FMT, Get(f, "format"), Set(f, "format"))
    S:Dropdown("Value position", FORCES_PCT, Get(f, "pctPos"), Set(f, "pctPos"))
    S:Toggle("\"Enemy Forces\" label", Get(f, "label"), Set(f, "label"))
    S:Slider("Bar height", 4, 30, 1, Get(f, "height"), Set(f, "height"))
    S:Slider("Text offset X", -80, 80, 1, Get(f, "textX"), Set(f, "textX"))
    S:Slider("Text offset Y", -40, 40, 1, Get(f, "textY"), Set(f, "textY"))
    Fonts(S, Ref("timer", "forces", "text"), 8, 24)
    S:Dropdown("Texture", BarTextures, Get(f, "texture"), Set(f, "texture"))
    S:Dropdown("Background texture", BgTextures, Get(f, "bgTexture"), Set(f, "bgTexture"))
    S:Toggle("Accent color", Get(f, "useAccent"), Set(f, "useAccent"))
    Need(S, S:Color("Bar color", CGet(f, "color"), CSet(f, "color")), All(forces, Not(Get(f, "useAccent"))))
    S:Toggle("Gradient", Get(gr, "enabled"), Set(gr, "enabled"))
    Need(S, S:Dropdown("Gradient direction", GRAD_DIR, Get(gr, "dir"), Set(gr, "dir")), grad)
    Need(S, S:Color("Gradient end color", CGet(gr, "color"), CSet(gr, "color")), All(grad, Not(Get(gr, "toAccent"))))
    Need(S, S:Toggle("Gradient ends in accent", Get(gr, "toAccent"), Set(gr, "toAccent")), grad)
    Sweep(S, timerOn, 1, 1)
    Sweep(S, forces, 2)

    S = L:Section("Current Pull")
    local pull = All(forces, Get(p, "show"))
    S:Toggle("Show current pull", Get(p, "show"), Set(p, "show"),
        "Adds the forces of the enemies you are fighting (in combat) behind the forces fill. Values come per nameplate from Blizzard and stay secret-safe.")
    S:Slider("Opacity", 0, 1, 0.05, Get(p, "alpha"), Set(p, "alpha"), nil, W.PCT)
    S:Toggle("Same color as the bar", Get(p, "useBarColor"), Set(p, "useBarColor"))
    Need(S, S:Color("Pull color", CGet(p, "color"), CSet(p, "color")), All(pull, Not(Get(p, "useBarColor"))))
    Sweep(S, forces, 1, 1)
    Sweep(S, pull, 2)
end

function B.Objectives(L)
    local o = Ref("timer", "objectives")
    local bosses = All(timerOn, Get(o, "show"))
    local S = L:Section("Bosses")
    S:Toggle("Show bosses", Get(o, "show"), Set(o, "show"))
    S:Toggle("Kill times", Get(o, "times"), Set(o, "times"))
    Need(S, S:Dropdown("Time position", TIME_POS, Get(o, "timePos"), Set(o, "timePos")), All(bosses, Get(o, "times")))
    S:Slider("Spacing", 0, 12, 1, Get(o, "gap"), Set(o, "gap"))
    S:Slider("Offset X", -80, 80, 1, Get(o, "x"), Set(o, "x"))
    S:Slider("Offset Y", -40, 40, 1, Get(o, "y"), Set(o, "y"))
    Fonts(S, Ref("timer", "objectives", "text"), 8, 20)
    S:Color("Text color", CGet(o, "color"), CSet(o, "color"))
    S:Color("Done color", CGet(o, "doneColor"), CSet(o, "doneColor"), nil, "Bosses already killed.")
    Sweep(S, timerOn, 1, 1)
    Sweep(S, bosses, 2)

    S = L:Section("Split Comparison")
    local compare = All(bosses, Get(o, "times"), IsNot(o, "compare", "NONE"))
    Need(S, S:Dropdown("Compare with", COMPARE, Get(o, "compare"), Set(o, "compare"),
        "Kill times are compared with your best time per boss for the chosen scope (falls back to wider scopes unless strict)."),
        All(bosses, Get(o, "times")))
    S:Toggle("Strict scope", Get(o, "strict"), Set(o, "strict"), "Only the exact scope, no fallback.")
    S:Toggle("Fastest run instead of best splits", Get(o, "fastest"), Set(o, "fastest"),
        "Compare with the boss times of your fastest completed run.")
    S:Toggle("Show upcoming targets", Get(o, "alwaysSplits"), Set(o, "alwaysSplits"), "Reference time next to bosses not killed yet.")
    S:Toggle("Difference only", Get(o, "deltaOnly"), Set(o, "deltaOnly"), "\"(+0:18)\" instead of \"(8:12, +0:18)\".")
    S:Skip()
    S:Color("Faster", CGet(o, "fasterColor"), CSet(o, "fasterColor"))
    S:Color("Slower", CGet(o, "slowerColor"), CSet(o, "slowerColor"))
    Sweep(S, compare)
    S:DangerButton(nil, "Reset split records", function() MP.Timer:ResetSplits(); R() end,
        "Delete every saved boss split and fastest run (all characters)?")
end

-------------------------------------------------------------------------------
-- Kick Tracker
-------------------------------------------------------------------------------
function B.KickGeneral(L)
    local k, wh = Ref("kick"), Ref("kick", "where")
    local S = L:Section("Kick Tracker")
    S:Toggle("Enable kick tracker", Get(k, "enabled"), Set(k, "enabled"),
        "Interrupt cooldowns of your group as bars and as icons on the kicked enemy's nameplate. Needs Blizzard's damage meter turned on.")
    S:Toggle("Preview", function() return MP.previewKick end, function(v) MP:SetPreview("kick", v) end,
        "Shows sample bars (and sample icons on your target's nameplate) while the options are open.")
    S:Toggle("In Mythic dungeons", Get(wh, "mythic"), Set(wh, "mythic"),
        "Shown in Mythic dungeons and keys. Nothing selected = shown everywhere.")
    S:Toggle("In arenas", Get(wh, "arena"), Set(wh, "arena"),
        "Shown in arenas. Nothing selected = shown everywhere.")
    Note(S, "Shown only in the content selected above (nothing selected = everywhere).")
    Sweep(S, kickOn, 2)
    local ok, reason = true, nil
    if MP.KE then ok, reason = MP.KE:MeterStatus() end
    if not ok then Note(S, "|cffff5555" .. (reason or "Blizzard's damage meter is not available.") .. "|r") end

    S = L:Section("Focus Announce")
    S:Dropdown("Focus marker", MarkerItems, Get(k, "focusMarker"), Set(k, "focusMarker"),
        "Announced to your group at ready checks in Mythic dungeons (before the key starts). None = no announce.")
    S:Skip()
    Need(S, S:Edit("Announce text", function() local v = Ref("kick")().announceText return (v and v ~= "") and v or MP.KP.DEFAULT_ANNOUNCE end,
        function(v)
            v = (v or ""):sub(1, 80)
            if v == MP.KP.DEFAULT_ANNOUNCE then v = "" end
            Ref("kick")().announceText = v
            R()
        end, true, "{marker} becomes the raid marker icon. Max. 80 letters."),
        All(kickOn, function() return (tonumber(Ref("kick")().focusMarker) or 0) > 0 end))
    Sweep(S, kickOn)

    S = L:Section("How It Works")
    Note(S, "Midnight shows addons neither a combat log nor other players' casts inside dungeons. A kick is credited when it is "
        .. "certain: your own cast, Blizzard's damage meter (Interrupts) showing exactly one new interrupted spell or a row moving "
        .. "up for exactly one possible member, or a spell known to only one member. Kicks that cannot be told apart are drawn "
        .. "for every possible member, and the game itself reveals only the one whose secret interrupt count rose.")
    Note(S, "Limits: missed kicks of other players are invisible; mass interrupts / grips are not counted as kicks; Avenger's "
        .. "Shield counts as Rebuke; talents can't be inspected in combat or during a key (shortest cooldown assumed for "
        .. "ruling members out).")
end

function B.KickBars(L)
    local b = Ref("kick", "bars")
    local bars = All(kickOn, Get(b, "show"))
    local S = L:Section("Bars")
    S:Toggle("Show bars", Get(b, "show"), Set(b, "show"))
    S:Toggle("Include yourself", Get(b, "includeSelf"), Set(b, "includeSelf"))
    S:Slider("Width", 80, 600, 1, Get(b, "width"), Set(b, "width"))
    S:Slider("Height", 6, 60, 1, Get(b, "height"), Set(b, "height"))
    S:Slider("Spacing", 0, 20, 1, Get(b, "spacing"), Set(b, "spacing"))
    S:Dropdown("Grow", GROW, Get(b, "growUp"), Set(b, "growUp"))
    S:Dropdown("Texture", BarTextures, Get(b, "texture"), Set(b, "texture"))
    S:Slider("Border size", 0, 5, 1, Get(b, "borderSize"), Set(b, "borderSize"), "0 = no border.", W.PX)
    S:Dropdown("Background", BG_MODE, Get(b, "bgMode"), Set(b, "bgMode"))
    Need(S, S:Color("Background color", CGet(b, "bgColor"), CSet(b, "bgColor"), true), All(bars, Is(b, "bgMode", "custom")))
    S:Dropdown("Bar color", BAR_MODE, Get(b, "barMode"), Set(b, "barMode"), "The color of the bar that drains while the interrupt cools down.")
    Need(S, S:Color("Custom bar color", CGet(b, "barColor"), CSet(b, "barColor"), true), All(bars, Is(b, "barMode", "custom")))
    Need(S, S:Color("Border color", CGet(b, "borderColor"), CSet(b, "borderColor"), true),
        All(bars, function() return (tonumber(b().borderSize) or 0) > 0 end))
    Sweep(S, kickOn, 1, 1)
    Sweep(S, bars, 2)

    S = L:Section("Elements")
    S:Toggle("Spell icon", Get(b, "showIcon"), Set(b, "showIcon"))
    Need(S, S:Toggle("Icon on the right", Get(b, "iconRight"), Set(b, "iconRight")), All(bars, Get(b, "showIcon")))
    S:Toggle("Name", Get(b, "showName"), Set(b, "showName"))
    S:Toggle("Countdown", Get(b, "showTimer"), Set(b, "showTimer"))
    S:Toggle("Raid marker of the kicked mob", Get(b, "showMarker"), Set(b, "showMarker"), "Shown while that kick cools down.")
    S:Skip()
    NeedAll(S, All(bars, Get(b, "showName")), Fonts(S, Ref("kick", "bars", "name"), 6, 24, "Name"))
    NeedAll(S, All(bars, Get(b, "showName")), S:Dropdown("Name color", TEXT_COLOR, Get(b, "nameColorMode"), Set(b, "nameColorMode")))
    Need(S, S:Color("Custom name color", CGet(b, "nameColor"), CSet(b, "nameColor")),
        All(bars, Get(b, "showName"), Is(b, "nameColorMode", "custom")))
    NeedAll(S, All(bars, Get(b, "showTimer")), Fonts(S, Ref("kick", "bars", "timer"), 6, 24, "Countdown"))
    NeedAll(S, All(bars, Get(b, "showTimer")), S:Dropdown("Countdown color", TEXT_COLOR, Get(b, "timerColorMode"), Set(b, "timerColorMode")))
    Need(S, S:Color("Custom countdown color", CGet(b, "timerColor"), CSet(b, "timerColor")),
        All(bars, Get(b, "showTimer"), Is(b, "timerColorMode", "custom")))
    Sweep(S, bars)
end

function B.KickPlates(L)
    local p = Ref("kick", "plates")
    local plates = All(kickOn, Get(p, "show"))
    local S = L:Section("Nameplate Icons")
    S:Toggle("Show on nameplates", Get(p, "show"), Set(p, "show"),
        "The kicker's icon moves onto the kicked enemy's plate (certain kicks only) and stays there once ready.")
    S:Dropdown("Icon", PLATE_STYLE, Get(p, "style"), Set(p, "style"))
    S:Slider("Size", 16, 48, 1, Get(p, "size"), Set(p, "size"))
    S:Dropdown("Position", PLATE_ANCHOR, Get(p, "anchor"), Set(p, "anchor"))
    S:Slider("Offset X (GravityUI plates)", -100, 100, 1, Get(p, "x"), Set(p, "x"))
    S:Slider("Offset Y (GravityUI plates)", -100, 100, 1, Get(p, "y"), Set(p, "y"))
    S:Slider("Offset X (other plates)", -100, 100, 1, Get(p, "otherX"), Set(p, "otherX"), "Blizzard's or another addon's nameplates.")
    S:Slider("Offset Y (other plates)", -100, 100, 1, Get(p, "otherY"), Set(p, "otherY"), "Blizzard's or another addon's nameplates.")
    S:Toggle("Cooldown swipe", Get(p, "swipe"), Set(p, "swipe"))
    S:Toggle("Class colored border", Get(p, "classBorder"), Set(p, "classBorder"))
    S:Toggle("Desaturate on cooldown", Get(p, "desaturate"), Set(p, "desaturate"))
    S:Toggle("Above overlapping plates", Get(p, "onTop"), Set(p, "onTop"))
    Sweep(S, kickOn, 1, 1)
    Sweep(S, plates, 2)

    S = L:Section("Countdown")
    S:Toggle("Show countdown", Get(p, "showTimer"), Set(p, "showTimer"))
    S:Dropdown("Position", TIMER_POS, Get(p, "timerPos"), Set(p, "timerPos"))
    S:Slider("Offset X", -20, 20, 1, Get(p, "timerX"), Set(p, "timerX"))
    S:Slider("Offset Y", -20, 20, 1, Get(p, "timerY"), Set(p, "timerY"))
    Fonts(S, Ref("kick", "plates", "timer"), 6, 24)
    Sweep(S, plates, 1, 1)
    Sweep(S, All(plates, Get(p, "showTimer")), 2)
end

-------------------------------------------------------------------------------
-- Targeted Spells
-------------------------------------------------------------------------------
function B.CastsGeneral(L)
    local c = Ref("casts")
    local S = L:Section("Targeted Spell Bars")
    S:Toggle("Enable targeted spell bars", Get(c, "enabled"), Set(c, "enabled"),
        "A bar for every cast of the enemies around you (their nameplates): spell, target, time left, raid marker.")
    S:Toggle("Preview", function() return MP.previewCasts end, function(v) MP:SetPreview("casts", v) end,
        "Shows sample bars while the options are open.")
    S:Dropdown("Show in", CAST_WHERE, Get(c, "where"), Set(c, "where"))
    S:Slider("Max. bars", 1, 15, 1, Get(c, "maxBars"), Set(c, "maxBars"))
    Sweep(S, castsOn, 2)
    S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end)

    S = L:Section("Filters")
    S:Toggle("Only casts on me", Get(c, "onlyMe"), Set(c, "onlyMe"), "Only spells whose target is you.")
    S:Toggle("Only interruptible casts", Get(c, "onlyInterruptible"), Set(c, "onlyInterruptible"))
    Need(S, S:Slider("Opacity of unreadable casts", 0, 1, 0.05, Get(c, "fadeAlpha"), Set(c, "fadeAlpha"),
        "Where the game keeps the answer secret (Mythic+), a filtered cast can't be hidden; its bar is faded to this opacity instead.", W.PCT),
        All(castsOn, function() local t = c() return t.onlyMe or t.onlyInterruptible end))
    Sweep(S, castsOn)

    S = L:Section("How It Works")
    Note(S, "The bars follow the casts of enemy nameplates in range (turn enemy nameplates on). Order: shortest time left first "
        .. "where the game tells the times; in Mythic+ the times are secret, so the bars keep the order the casts started in. "
        .. "Spell, target and time are drawn by the game itself and stay secret-safe.")
end

function B.CastsBars(L)
    local c = Ref("casts")
    local S = L:Section("Bars")
    S:Slider("Width", 100, 600, 1, Get(c, "width"), Set(c, "width"))
    S:Slider("Bar height", 10, 50, 1, Get(c, "height"), Set(c, "height"))
    S:Slider("Spacing", 0, 20, 1, Get(c, "spacing"), Set(c, "spacing"))
    S:Dropdown("Grow", GROW, Get(c, "growUp"), Set(c, "growUp"))
    S:Dropdown("Texture", BarTextures, Get(c, "texture"), Set(c, "texture"))
    S:Color("Background color", CGet(c, "bgColor"), CSet(c, "bgColor"), true)
    S:Slider("Border size", 0, 5, 1, Get(c, "borderSize"), Set(c, "borderSize"), "0 = no border.", W.PX)
    Need(S, S:Color("Border color", CGet(c, "borderColor"), CSet(c, "borderColor"), true),
        All(castsOn, function() return (tonumber(c().borderSize) or 0) > 0 end))
    Sweep(S, castsOn)

    S = L:Section("Colors")
    S:Color("Interruptible", CGet(c, "interruptColor"), CSet(c, "interruptColor"))
    S:Color("Not interruptible", CGet(c, "lockedColor"), CSet(c, "lockedColor"))
    S:Toggle("Tint when my interrupt is ready", Get(c, "kickTint"), Set(c, "kickTint"),
        "Interruptible casts use the color below while your interrupt is off cooldown.")
    Need(S, S:Color("Interrupt ready", CGet(c, "kickColor"), CSet(c, "kickColor")), All(castsOn, Get(c, "kickTint")))
    Sweep(S, castsOn)
end

function B.CastsText(L)
    local c = Ref("casts")
    local S = L:Section("Elements")
    S:Toggle("Spell icon", Get(c, "showIcon"), Set(c, "showIcon"))
    S:Toggle("Raid marker of the caster", Get(c, "showMarker"), Set(c, "showMarker"))
    S:Toggle("Target", Get(c, "showTarget"), Set(c, "showTarget"), "Who the spell is cast at.")
    Need(S, S:Toggle("Target in class color", Get(c, "targetClass"), Set(c, "targetClass")), All(castsOn, Get(c, "showTarget")))
    S:Toggle("Time left", Get(c, "showTimer"), Set(c, "showTimer"))
    Sweep(S, castsOn)

    S = L:Section("Fonts")
    Fonts(S, Ref("casts", "name"), 6, 24, "Spell")
    NeedAll(S, All(castsOn, Get(c, "showTarget")), Fonts(S, Ref("casts", "target"), 6, 24, "Target"))
    NeedAll(S, All(castsOn, Get(c, "showTimer")), Fonts(S, Ref("casts", "timer"), 6, 24, "Time"))
    Sweep(S, castsOn)
end

-------------------------------------------------------------------------------
-- Teleports
-------------------------------------------------------------------------------
function B.Teleporter(L)
    local t = Ref("teleports")
    local S = L:Section("Teleporter")
    S:Toggle("Clickable dungeon icons", Get(t, "enabled"), Set(t, "enabled"),
        "Group Finder > Mythic+ Dungeons: clicking a dungeon icon casts its teleport (if you have earned it).")
    S:Toggle("Short dungeon names", Get(t, "labels"), Set(t, "labels"), "Abbreviation on every icon (PSF, ROOK ...).")
    S:Toggle("Hover color", Get(t, "highlight"), Set(t, "highlight"), "Green = ready, yellow = on cooldown, red = not learned.")
    S:Toggle("Great Vault button", Get(t, "vault"), Set(t, "vault"), "Opens the Great Vault from the Mythic+ tab.")
    local lbl = Ref("teleports", "label")
    NeedAll(S, All(teleOn, Get(t, "labels")),
        S:Dropdown("Label font", function() return T:FontOverrideItems() end, Get(lbl, "font"), Set(lbl, "font")),
        S:Dropdown("Label outline", T.OUTLINE_OVERRIDE_ITEMS, Get(lbl, "outline"), Set(lbl, "outline")),
        S:Slider("Label font size", 6, 20, 1, Get(lbl, "size"), Set(lbl, "size")))
    Sweep(S, teleOn, 2)
    Note(S, "The buttons are secure and only change out of combat. Teleports you haven't earned stay visible but can't be cast.")

    S = L:Section("Current Season")
    local D = MP.Dungeons
    local pool = D and D.Pool() or {}
    if #pool == 0 then
        Note(S, "The Mythic+ dungeon list is not loaded yet (open the Group Finder once).")
    else
        local lines = {}
        for _, map in ipairs(pool) do
            local sid = D.Spell(map)
            local state = not sid and "|cffff5555no teleport found|r"
                or (D.Known(sid) and "|cff55ff55learned|r" or "|cff999999not learned|r")
            lines[#lines + 1] = ("%s  (%s)  -  %s"):format(D.Name(map), D.Short(map), state)
        end
        Note(S, table.concat(lines, "\n"))
    end
end

function B.GroupList(L)
    local k = Ref("keys")
    local S = L:Section("Group Key List")
    S:Toggle("Show group key list", Get(k, "enabled"), Set(k, "enabled"),
        "Keystones of your party (outside instances). Others' keys need an addon that shares them (GravityUI, BigWigs, LittleWigs and most UI suites).")
    S:Toggle("Preview", function() return MP.previewKeys end, function(v) MP:SetPreview("keys", v) end,
        "Shows the list with sample keys while the options are open.")
    S:Toggle("After a finished key", Get(k, "postRun"), Set(k, "postRun"), "Also shows the list inside the dungeon after the key is done.")
    S:Toggle("Click icon to teleport", Get(k, "teleport"), Set(k, "teleport"))
    S:Toggle("Drag to move", Get(k, "drag"), Set(k, "drag"),
        "Drag the list by its title or background (out of combat); the position is the same as in Edit Mode.")
    S:Button(nil, "Reset position", function() GUI:ResetMover(MP.KEYS_MOVER) end, nil, "Back to the default position.")
    S:Toggle("Show title", Get(k, "header"), Set(k, "header"), "Title row at the top of the list.")
    S:Toggle("Background", Get(k, "background"), Set(k, "background"))
    Need(S, S:Slider("Background opacity", 0, 1, 0.05, Get(k, "bgAlpha"), Set(k, "bgAlpha"), nil, W.PCT), All(keysOn, Get(k, "background")))
    S:Slider("Scale", 0.5, 2, 0.05, Get(k, "scale"), Set(k, "scale"), nil, W.PCT)
    S:Slider("Width", 160, 400, 1, Get(k, "width"), Set(k, "width"))
    S:Slider("Row height", 24, 60, 1, Get(k, "rowHeight"), Set(k, "rowHeight"))
    S:Slider("Row spacing", 0, 12, 1, Get(k, "spacing"), Set(k, "spacing"))
    S:Toggle("Color key levels", Get(k, "levelColors"), Set(k, "levelColors"), "+4 green, +7 blue, +10 purple, +12 orange.")
    S:Toggle("Show rating", Get(k, "rating"), Set(k, "rating"), "M+ rating of players whose addon shares it.")
    S:Skip()
    NeedAll(S, All(keysOn, Get(k, "header")), Fonts(S, Ref("keys", "title"), 8, 24, "Title"))
    Fonts(S, Ref("keys", "dungeon"), 8, 24, "Dungeon")
    Fonts(S, Ref("keys", "player"), 8, 24, "Player")
    Fonts(S, Ref("keys", "level"), 8, 24, "Key level")
    Sweep(S, keysOn, 2)
    S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end)

    S = L:Section("Sharing & Chat")
    S:Toggle("Share my keystone", Get(k, "share"), Set(k, "share"),
        "Answers keystone requests of your party (LibKeystone protocol) and tells GravityUI users about your key.")
    S:Toggle("Answer !key / !keys / !score", Get(k, "chat"), Set(k, "chat"),
        "Party, raid, instance and whisper: !key / !keys posts your keystone link, !score your M+ rating.")
    Note(S, "Nothing is sent while Blizzard locks chat for addons (running keys, boss encounters, restricted maps); "
        .. "requests are sent once it ends. Group Finder (instance) groups can't use party addon messages.")
end

function B.Reminder(L)
    local r = Ref("reminder")
    local S = L:Section("Teleport Reminder")
    S:Toggle("Show teleport reminder", Get(r, "enabled"), Set(r, "enabled"),
        "Joining a Group Finder group for a dungeon shows a popup with a one-click teleport.")
    S:Toggle("Preview", function() return MP.previewReminder end, function(v) MP:SetPreview("reminder", v) end,
        "Shows the popup with a sample dungeon while the options are open.")
    S:Toggle("Also for my own listing", Get(r, "onListing"), Set(r, "onListing"), "When you list a dungeon group yourself.")
    S:Toggle("\"Turn off\" link", Get(r, "offLink"), Set(r, "offLink"), "A link in the popup that turns the reminder off.")
    S:Toggle("Drag to move", Get(r, "drag"), Set(r, "drag"),
        "Drag the popup by its title or background (out of combat); the position is the same as in Edit Mode.")
    S:Button(nil, "Reset position", function() GUI:ResetMover(MP.REMINDER_MOVER) end, nil, "Back to the default position.")
    S:Slider("Scale", 0.5, 2, 0.05, Get(r, "scale"), Set(r, "scale"), nil, W.PCT)
    S:Slider("Width", 160, 360, 1, Get(r, "width"), Set(r, "width"))
    S:Slider("Button height", 28, 72, 1, Get(r, "buttonHeight"), Set(r, "buttonHeight"))
    S:Skip()
    Fonts(S, Ref("reminder", "title"), 8, 24, "Title")
    Fonts(S, Ref("reminder", "name"), 8, 24, "Dungeon")
    Fonts(S, Ref("reminder", "button"), 8, 24, "Button")
    Sweep(S, reminderOn, 2)
    Note(S, "It closes when you enter the dungeon, leave the group, cast the teleport or close it; combat hides it until the fight ends.")
end

function B.GroupFinder(L)
    local g = Ref("groupfinder")
    local S = L:Section("Group Finder")
    S:Toggle("Group Finder tools", Get(g, "enabled"), Set(g, "enabled"),
        "Premade Groups > Dungeons: ratings and sorting in the search, extra info and sorting for the applicants to your Mythic+ listing.")
    S:Toggle("Raider.IO main rating", Get(g, "raiderio"), Set(g, "raiderio"),
        "When the Raider.IO addon is installed: the rating of the player's main when it is higher, shown as \"Main\" (search rows, applicant tooltip).")
    Sweep(S, gfOn, 2)

    S = L:Section("Search Results")
    S:Toggle("Leader rating", Get(g, "leaderScore"), Set(g, "leaderScore"),
        "The leader's Mythic+ rating in its rating color on every row.")
    Need(S, S:Toggle("Leader's best key", Get(g, "leaderKey"), Set(g, "leaderKey"),
        "The leader's best run on the listed dungeon next to the rating (+15 = timed with one upgrade, gray = not timed)."),
        All(gfOn, Get(g, "leaderScore")))
    S:Toggle("Sort by rating", Get(g, "sortGroups"), Set(g, "sortGroups"),
        "Groups sorted by the leader's own rating (the first number in the row) whenever the list is searched or refreshed. Groups that declined you stay at the bottom.")
    Need(S, S:Toggle("Lowest rating first", Get(g, "sortAscending"), Set(g, "sortAscending"), "Off: highest rating first."),
        All(gfOn, Get(g, "sortGroups")))
    Sweep(S, gfOn)

    S = L:Section("Applicants")
    S:Toggle("Best key for the dungeon", Get(g, "applicantKey"), Set(g, "applicantKey"),
        "Each applicant's best run on your listed dungeon, right of the rating.")
    S:Toggle("Sort by rating", Get(g, "sortApplicants"), Set(g, "sortApplicants"),
        "Highest rating first (groups: their best member); invited applicants stay on top.")
    S:Toggle("Hide finished applications", Get(g, "hideFinished"), Set(g, "hideFinished"),
        "Declined, cancelled, timed out and failed applications leave the list right away.")
    S:Toggle("Note icon", Get(g, "applicantNote"), Set(g, "applicantNote"),
        "An icon when the applicant wrote a note; hover it to read the note.")
    S:Toggle("Highlight taken roles", Get(g, "wrongRole"), Set(g, "wrongRole"),
        "Red row when the role the applicant applied as is already taken in your group.")
    Sweep(S, gfOn)
    Note(S, "Works out of combat only. The ratings are Blizzard's Mythic+ ratings (the same as in the tooltip); Raider.IO only adds the main rating.")
end

-------------------------------------------------------------------------------
-- Edit Mode panels ("Position" is added by the panel)
-------------------------------------------------------------------------------
function MP:KeysEditTabs()
    return { { key = "list", label = "Group Keys", build = Tab(B.GroupList) } }
end

function MP:ReminderEditTabs()
    return { { key = "reminder", label = "Reminder", build = Tab(B.Reminder) } }
end

function MP:TimerEditTabs()
    return {
        { key = "general", label = "General", build = Tab(B.TimerGeneral, B.Title, B.Deaths) },
        { key = "clock", label = "Clock & Bar", build = Tab(B.Clock, B.Bar, B.Border, B.Thresholds) },
        { key = "forces", label = "Forces & Bosses", build = Tab(B.Forces, B.Objectives) },
    }
end

function MP:KickEditTabs()
    return {
        { key = "bars", label = "Bars", build = Tab(B.KickBars) },
        { key = "general", label = "General", build = Tab(B.KickGeneral) },
        { key = "plates", label = "Nameplates", build = Tab(B.KickPlates) },
    }
end

function MP:CastsEditTabs()
    return {
        { key = "bars", label = "Bars", build = Tab(B.CastsBars) },
        { key = "general", label = "General", build = Tab(B.CastsGeneral) },
        { key = "text", label = "Text", build = Tab(B.CastsText) },
    }
end

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
GUI.Options:RegisterPage({
    key = "mythicplus", label = "Mythic+", order = 45, group = "Modules",
    module = "MythicPlus",
    desc = "Mythic+ timer, party kick tracker, targeted spell bars, dungeon teleports, group keys and the Group Finder teleport reminder.",
    keywords = "mythic plus m+ keystone key timer chest deaths bosses splits enemy forces pull kick interrupt tracker cooldown focus marker teleport port portal group keys !keys score great vault reminder lfg group finder premade groups rating score sort applicants raider.io rio arena preview targeted spells enemy casts cast bars incoming spells spell target",
    tabs = {
        { key = "timer", label = "Timer", subtabs = {
            { key = "general", label = "General", build = Tab(B.TimerGeneral, B.Title, B.Deaths) },
            { key = "clock", label = "Clock & Bar", build = Tab(B.Clock, B.Bar, B.Border) },
            { key = "thresholds", label = "Thresholds", build = Tab(B.Thresholds) },
            { key = "forces", label = "Forces", build = Tab(B.Forces) },
            { key = "bosses", label = "Bosses", build = Tab(B.Objectives) },
        } },
        { key = "kick", label = "Kick Tracker", subtabs = {
            { key = "general", label = "General", build = Tab(B.KickGeneral) },
            { key = "bars", label = "Bars", build = Tab(B.KickBars) },
            { key = "plates", label = "Nameplates", build = Tab(B.KickPlates) },
        } },
        { key = "casts", label = "Targeted Spells", subtabs = {
            { key = "general", label = "General", build = Tab(B.CastsGeneral) },
            { key = "bars", label = "Bars", build = Tab(B.CastsBars) },
            { key = "text", label = "Text", build = Tab(B.CastsText) },
        } },
        { key = "teleports", label = "Teleports", subtabs = {
            { key = "teleporter", label = "Teleporter", build = Tab(B.Teleporter) },
            { key = "keys", label = "Group List", build = Tab(B.GroupList) },
            { key = "reminder", label = "Reminder", build = Tab(B.Reminder) },
        } },
        { key = "groupfinder", label = "Group Finder", build = Tab(B.GroupFinder) },
    },
})

-------------------------------------------------------------------------------
-- Edit Mode "Elements" list: switch the elements on / off there (also while
-- they are off). Retail only, like the module.
-------------------------------------------------------------------------------
if GUI.RegisterOptionalMover and GUI:ClientSupports({ retailOnly = true }) then
    local function Available()
        if not MP:IsEnabled() then return false, "Module Mythic+ is off" end
        return true
    end
    local function Optional(key, label, tab, desc, ref)
        GUI:RegisterOptionalMover({
            key = key, label = label, category = "Mythic+",
            desc = desc, page = "mythicplus", tab = tab,
            isEnabled = function() return GUI.db and ref().enabled and true or false end,
            setEnabled = function(on)
                ref().enabled = on and true or false
                R()
            end,
            isAvailable = Available,
        })
    end
    Optional(MP.TIMER_MOVER, "Mythic+ Timer", "timer",
        "Key timer with chest thresholds, deaths, enemy forces and bosses.", Ref("timer"))
    Optional(MP.KEYS_MOVER, "Group Keys", "teleports",
        "Keystones of your group (with teleport buttons).", Ref("keys"))
    Optional(MP.REMINDER_MOVER, "Teleport Reminder", "teleports",
        "Teleport button for the dungeon of a joined Group Finder group.", Ref("reminder"))
    Optional(MP.CASTS_MOVER, "Targeted Spells", "casts",
        "Running casts of nearby enemies as bars (spell, target, time left).", Ref("casts"))
    -- kick bars: on = kick tracker + its bars, off = bars only (the tracker
    -- keeps feeding the nameplate icons)
    local kick, bars = Ref("kick"), Ref("kick", "bars")
    GUI:RegisterOptionalMover({
        key = MP.KICK_MOVER, label = "Kick Tracker", category = "Mythic+",
        desc = "Interrupt cooldowns of your group as bars.",
        page = "mythicplus", tab = "kick",
        isEnabled = function() return GUI.db and kick().enabled and bars().show and true or false end,
        setEnabled = function(on)
            if on then kick().enabled = true end
            bars().show = on and true or false
            R()
        end,
        isAvailable = Available,
    })
end
