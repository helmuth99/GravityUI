-------------------------------------------------------------------------------
-- GravityUI - Options: Global Settings > Buffs & Debuffs
-- (runtime: Modules\Auras\Auras.lua)
--
-- The same section builders feed the options tab and the Edit Mode panel of
-- the Buffs / Debuffs movers (GUI.AuraOptions.EditTabs), so both always edit
-- the same values.
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local T = GUI.Theme

GUI.GlobalTabs = GUI.GlobalTabs or {}

local O = {}
GUI.AuraOptions = O

local function Mod() return GUI:GetModule("Auras") end
local function DB() return GUI.db.profile.auras end
-- this page has no sidebar power button: its "Enable" switch is the module
-- switch, every other control is greyed out while the module is off
local function On() local m = Mod() return m and m:IsEnabledInProfile() and true or false end
local function When(fn) return function() return On() and fn() and true or false end end

local function Ref(sub)
    return function()
        local db = DB()
        return sub and db[sub] or db
    end
end

local function Get(ref, key) return function() return ref()[key] end end
local function Set(ref, key)
    return function(v)
        ref()[key] = v
        Mod():Refresh()
    end
end
local function CGet(ref, key)
    return function()
        local c = ref()[key]
        return c[1], c[2], c[3], c[4]
    end
end
local function CSet(ref, key)
    return function(r, g, b, a)
        local c = ref()[key]
        c[1], c[2], c[3] = r, g, b
        if a then c[4] = a end
        Mod():Refresh()
    end
end

local POINTS = {
    { value = "TOPLEFT", text = "Top left" }, { value = "TOP", text = "Top" }, { value = "TOPRIGHT", text = "Top right" },
    { value = "LEFT", text = "Left" }, { value = "CENTER", text = "Center" }, { value = "RIGHT", text = "Right" },
    { value = "BOTTOMLEFT", text = "Bottom left" }, { value = "BOTTOM", text = "Bottom" }, { value = "BOTTOMRIGHT", text = "Bottom right" },
}

local DURATION_POS = {
    { value = "below",  text = "Next to the icon (Blizzard)" },
    { value = "center", text = "On the icon (center)" },
    { value = "inside", text = "On the icon (bottom)" },
}

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

-------------------------------------------------------------------------------
-- Section builders: B.X(L)
-------------------------------------------------------------------------------
local B = {}
O.builders = B

function B.General(L)
    local S = L:Section("Buffs & Debuffs")
    S:Toggle("Enable Buffs & Debuffs", function() return Mod():IsEnabledInProfile() end,
        function(v) GUI:SetModuleEnabled("Auras", v) end,
        "Restyles Blizzard's player buff and debuff frames. Turning it off restores Blizzard's look (a /reload clears every trace).")
    S:DependsOn(S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end, nil,
        "GravityUI's Edit Mode. The Buffs / Debuffs elements appear when \"Move with GravityUI Edit Mode\" is on."), On)
    Note(S, "Size, icons per row, direction, spacing, opacity and visibility (always / in combat / hidden) are Blizzard's "
        .. "own Edit Mode settings of the Buff Frame and Debuff Frame. Durations, stacks and debuff colors are drawn by "
        .. "Blizzard, so they keep working with Midnight's secret aura values.")
end

function B.Icons(L)
    local ref = Ref()
    local S = L:Section("Icons")
    local skin = When(function() return ref().skin end)
    S:DependsOn(S:Toggle("Restyle icons", Get(ref, "skin"), Set(ref, "skin"), "Cropped icons with a crisp pixel border."), On)
    S:DependsOn(S:Toggle("Crop icon edges", Get(ref, "crop"), Set(ref, "crop"), "Zooms the icon slightly to cut Blizzard's built-in icon border."), skin)
    S:DependsOn(S:Slider("Border size", 0, 4, 1, Get(ref, "borderSize"), Set(ref, "borderSize"),
        "In physical pixels (0 = no border).", W.PX), skin)
    S:DependsOn(S:Toggle("Dispel type border", Get(ref, "dispelArt"), Set(ref, "dispelArt"),
        "Keep Blizzard's colored debuff border (magic, curse, poison, disease, bleed)."), skin)
    local border = When(function() local db = ref() return db.skin and (db.borderSize or 0) > 0 end)
    S:DependAll(border,
        S:Color("Buff border", CGet(ref, "buffBorder"), CSet(ref, "buffBorder"), true),
        S:Color("Debuff border", CGet(ref, "debuffBorder"), CSet(ref, "debuffBorder"), true),
        S:Color("Weapon enchant border", CGet(ref, "tempBorder"), CSet(ref, "tempBorder"), true))
    -- stored inverted (noBlink)
    S:DependsOn(S:Toggle("Blink when expiring", function() return not ref().noBlink end,
        function(v) ref().noBlink = not v; Mod():Refresh() end,
        "Expiring auras fade in and out (Blizzard). Off: they stay fully visible."), On)
end

local function TextFont(S, ref, title, cond)
    S:DependAll(cond,
        S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font"),
            "Global font = the theme font (Global Settings > Theme)."),
        S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline"),
            "Global outline = the theme outline" .. (title == "count" and " (stack counts fall back to an outline)." or ".")),
        S:Slider("Font size", 6, 24, 1, Get(ref, "size"), Set(ref, "size")))
end

function B.Duration(L)
    local ref = Ref("duration")
    local S = L:Section("Duration Text")
    S:DependsOn(S:Toggle("Restyle duration", Get(ref, "style"), Set(ref, "style"), "Off = Blizzard's font."), On)
    S:Skip()
    TextFont(S, ref, "duration", When(function() return ref().style end))
    S:DependAll(On,
        S:Dropdown("Position", DURATION_POS, Get(ref, "pos"), Set(ref, "pos")),
        S:Slider("Offset", -10, 10, 1, Get(ref, "offset"), Set(ref, "offset"),
            "Distance from the icon (next to the icon) or vertical shift (on the icon)."),
        S:Dropdown("Color", { { value = "custom", text = "Own colors" }, { value = "blizzard", text = "Blizzard (yellow / white)" } },
            Get(ref, "colorMode"), Set(ref, "colorMode")))
    local own = When(function() return ref().colorMode == "custom" end)
    S:DependAll(own,
        S:Color("Duration color", CGet(ref, "color"), CSet(ref, "color"), false, "With \"Own colors\"."),
        S:Color("Expiring color", CGet(ref, "expiringColor"), CSet(ref, "expiringColor"), false,
            "With \"Own colors\": the last seconds before an aura runs out (Blizzard's warning time)."))
    Note(S, "The duration text itself comes from Blizzard; \"Blizzard\" keeps its yellow (white when expiring).")
end

function B.Count(L)
    local ref = Ref("count")
    local S = L:Section("Stack Count")
    local styled = When(function() return ref().style end)
    S:DependsOn(S:Toggle("Restyle stack count", Get(ref, "style"), Set(ref, "style"), "Off = Blizzard's font and position."), On)
    S:DependsOn(S:Color("Color", CGet(ref, "color"), CSet(ref, "color"), true), styled)
    TextFont(S, ref, "count", styled)
    S:DependAll(styled,
        S:Dropdown("Anchor", POINTS, Get(ref, "point"), Set(ref, "point"), "Point of the icon the count sits on."),
        S:Slider("Offset X", -20, 20, 1, Get(ref, "x"), Set(ref, "x")),
        S:Slider("Offset Y", -20, 20, 1, Get(ref, "y"), Set(ref, "y")))
end

function B.Position(L)
    local S = L:Section("Position")
    for _, kind in ipairs({ "buff", "debuff" }) do
        local label = kind == "buff" and "Move buffs with GravityUI Edit Mode" or "Move debuffs with GravityUI Edit Mode"
        S:DependsOn(S:Toggle(label, function() return DB().move[kind] end,
            function(v) Mod():SetMoveEnabled(kind, v) end,
            "On: the frame follows its GravityUI Edit Mode element (snapping, anchoring to other elements, pixel nudging). "
            .. "Off: Blizzard's Edit Mode positions it."), On)
    end
    Note(S, "Blizzard's frames are re-anchored out of combat, one frame after Blizzard placed them, relative to the "
        .. "screen; while this is on, dragging them in Blizzard's Edit Mode has no effect. Turning it off returns "
        .. "the frame to its Blizzard Edit Mode position.")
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

-- Edit Mode panel tabs of the Buffs / Debuffs movers ("Position" is added by the panel)
function O.EditTabs()
    return {
        { key = "icons", label = "Icons", build = Tab(B.Icons) },
        { key = "texts", label = "Texts", build = Tab(B.Duration, B.Count) },
    }
end

GUI.GlobalTabs.auras = {
    key = "auras", label = "Buffs & Debuffs",
    build = Tab(B.General, B.Icons, B.Duration, B.Count, B.Position),
}
