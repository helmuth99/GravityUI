-------------------------------------------------------------------------------
-- GravityUI - Options: Cursor & Crosshair (Cursor | Trail | Crosshair)
-- Every setter writes the value and re-applies the affected part live.
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local C = GUI:GetModule("Cursor")
if not C then return end
local DB = C.DB

local function Root() return DB() end
local function Ring() return DB().ring end
local function GCD() return DB().gcd end
local function Cast() return DB().cast end
local function Taunt() return DB().taunt end
local function Dispel() return DB().dispel end
local function Trail() return DB().trail end
local function CH() return DB().crosshair end
local function Range() return DB().crosshair.range end
local function Dist() return DB().crosshair.distance end

-- enable state follows fn() (dependent rows)
local function Dep(ctrl, fn)
    local base = ctrl.Refresh
    function ctrl:Refresh()
        if base then base(self) end
        W:SetEnabled(self, fn() and true or false)
    end
    ctrl:Refresh()
    return ctrl
end

local function Toggle(S, label, tbl, key, part, tip, dep)
    local t = S:Toggle(label,
        function() return tbl()[key] end,
        function(v) C:Set(tbl(), key, v and true or false, part) end,
        tip)
    if dep then Dep(t, dep) end
    return t
end

local function Dropdown(S, label, items, tbl, key, part, tip, dep)
    local d = S:Dropdown(label, items,
        function() return tbl()[key] end,
        function(v) C:Set(tbl(), key, v, part) end,
        tip)
    if dep then Dep(d, dep) end
    return d
end

local function Slider(S, label, minV, maxV, step, tbl, key, part, tip, fmt, dep)
    local s = S:Slider(label, minV, maxV, step,
        function() return tbl()[key] end,
        function(v) C:Set(tbl(), key, v, part) end,
        tip, fmt)
    if dep then Dep(s, dep) end
    return s
end

local function Color(S, label, tbl, key, part, hasAlpha, tip, dep)
    local c = S:Color(label,
        function()
            local v = tbl()[key] or { 1, 1, 1, 1 }
            return v[1], v[2], v[3], v[4]
        end,
        function(r, g, b, a)
            local v = { r, g, b }
            if hasAlpha then v[4] = a or 1 end
            C:Set(tbl(), key, v, part)
        end,
        hasAlpha, tip)
    if dep then Dep(c, dep) end
    return c
end

local function Button(S, label, text, fn, tip, dep)
    local b = S:Button(label, text, fn, nil, tip)
    if dep then Dep(b, dep) end
    return b
end

local function Is(tbl, key) return function() return tbl()[key] end end
local function All(...)
    local fns = { ... }
    return function()
        for _, fn in ipairs(fns) do if not fn() then return false end end
        return true
    end
end
local function Custom(tbl) return function() return tbl().colorMode == "custom" end end

local function Note(L, text)
    local S = L:Section("Notes")
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

-------------------------------------------------------------------------------
-- Item lists
-------------------------------------------------------------------------------
local SHOW = {
    { value = "always",         text = "Always" },
    { value = "combat",         text = "In combat" },
    { value = "instance",       text = "In instances" },
    { value = "instanceCombat", text = "In instances, in combat" },
}
local MOUSELOOK = {
    { value = "show", text = "Keep showing" },
    { value = "hide", text = "Hide" },
    { value = "only", text = "Show only then" },
}
local RING_STYLES = {
    { value = "thin",     text = "Thin" },
    { value = "standard", text = "Standard" },
    { value = "thick",    text = "Thick" },
    { value = "solid",    text = "Solid disc" },
    { value = "glow",     text = "Glow" },
}
local RETICLES = {
    { value = "none",    text = "None" },
    { value = "dot",     text = "Dot" },
    { value = "plus",    text = "Plus" },
    { value = "chevron", text = "Chevron" },
    { value = "diamond", text = "Diamond" },
}
local COLORS = {
    { value = "accent", text = "Accent color" },
    { value = "class",  text = "Class color" },
    { value = "custom", text = "Custom" },
}
local GCD_COLORS = {
    { value = "ring",   text = "Same as ring" },
    { value = "accent", text = "Accent color" },
    { value = "class",  text = "Class color" },
    { value = "custom", text = "Custom" },
}
local TRAIL_STYLES = {
    { value = "glow",    text = "Soft glow" },
    { value = "dots",    text = "Dots" },
    { value = "line",    text = "Line" },
    { value = "sparkle", text = "Sparkles" },
}
local TRAIL_COLORS = {
    { value = "accent",   text = "Accent color" },
    { value = "class",    text = "Class color" },
    { value = "custom",   text = "Custom" },
    { value = "gradient", text = "Gradient (two colors)" },
    { value = "rainbow",  text = "Rainbow" },
}
local TRAIL_SHOW = {
    { value = "always", text = "Always" },
    { value = "combat", text = "In combat" },
}
local FPS = {
    { value = 0,  text = "Every frame" },
    { value = 60, text = "60 per second" },
    { value = 30, text = "30 per second" },
}
local CROSS_STYLES = {
    { value = "cross",  text = "Cross" },
    { value = "x",      text = "X (diagonal)" },
    { value = "dot",    text = "Dot" },
    { value = "circle", text = "Circle" },
}
local STRATA = {
    { value = "BACKGROUND", text = "Background" },
    { value = "LOW",        text = "Low" },
    { value = "MEDIUM",     text = "Medium" },
    { value = "HIGH",       text = "High" },
    { value = "DIALOG",     text = "Dialog" },
    { value = "TOOLTIP",    text = "Tooltip" },
}
local RANGE_MODES = {
    { value = "auto",   text = "Auto (spec attack range)" },
    { value = "melee",  text = "Melee range" },
    { value = "custom", text = "Custom distance" },
}

-------------------------------------------------------------------------------
-- Cursor
-------------------------------------------------------------------------------
local function BuildCursor(content, width)
    local L = W:Layout(content, width)
    local S

    S = L:Section("Visibility")
    Dropdown(S, "Show", SHOW, Root, "show", "ring",
        "When the cursor elements (ring, reticle, GCD, cast progress, cooldown numbers) are shown.")
    Dropdown(S, "While mouselooking", MOUSELOOK, Root, "mouselook", "ring",
        "While you hold a mouse button to turn the camera the cursor is hidden. Hide = hidden while you turn the camera; "
        .. "Show only then marks where the hidden cursor sits.")
    Slider(S, "Opacity in combat", 0, 1, 0.05, Root, "alphaCombat", "ring", nil, "%.2f")
    Slider(S, "Opacity out of combat", 0, 1, 0.05, Root, "alphaIdle", "ring", nil, "%.2f")
    Toggle(S, "Hide while mounted", Root, "hideMounted", "ring")
    S:Skip()
    Slider(S, "X offset", -50, 50, 1, Root, "offsetX", "ring", "Shifts everything on the cursor.")
    Slider(S, "Y offset", -50, 50, 1, Root, "offsetY", "ring", "Shifts everything on the cursor.")

    local ringOn = Is(Ring, "enabled")
    S = L:Section("Cursor Ring")
    Toggle(S, "Enable cursor ring", Ring, "enabled", "ring", "A ring around the mouse cursor.")
    Dropdown(S, "Ring style", RING_STYLES, Ring, "style", "ring", nil, ringOn)
    Slider(S, "Ring size", 10, 120, 1, Ring, "size", "ring", "Diameter. The GCD swipe uses the same size.", nil, ringOn)
    Dropdown(S, "Color", COLORS, Ring, "colorMode", "ring", nil, ringOn)
    Color(S, "Custom color", Ring, "color", "ring", false, nil, All(ringOn, Custom(Ring)))
    S:Skip()
    Dropdown(S, "Reticle", RETICLES, Ring, "reticle", "ring", "Small mark in the ring's center (ring color).", ringOn)
    Slider(S, "Reticle size", 2, 40, 1, Ring, "reticleSize", "ring", nil, nil,
        function() return Ring().enabled and Ring().reticle ~= "none" end)

    local gcdOn = Is(GCD, "enabled")
    S = L:Section("Global Cooldown")
    Toggle(S, "Show GCD swipe", GCD, "enabled", "ring",
        "A swipe in the ring's shape runs with the global cooldown. Works in combat (drawn by the game from the cooldown data).")
    Toggle(S, "Reverse direction", GCD, "reverse", "ring", nil, gcdOn)
    Slider(S, "Dim ring during GCD", 0, 1, 0.05, GCD, "fadeRing", "ring",
        "The ring gets this much more transparent while the GCD runs.", "%.2f", gcdOn)
    Slider(S, "Swipe opacity", 0.1, 1, 0.05, GCD, "alpha", "ring", nil, "%.2f", gcdOn)
    Dropdown(S, "Swipe color", GCD_COLORS, GCD, "colorMode", "ring", nil, gcdOn)
    Color(S, "Custom color", GCD, "color", "ring", false, nil, All(gcdOn, Custom(GCD)))

    local castOn = Is(Cast, "enabled")
    S = L:Section("Cast Progress")
    Toggle(S, "Show cast ring", Cast, "enabled", "ring",
        "A second ring around the cursor fills while you cast and drains while you channel.")
    Toggle(S, "Include channels", Cast, "channels", "ring", "Also channeled and empowered spells.", castOn)
    Dropdown(S, "Ring style", RING_STYLES, Cast, "style", "ring", nil, castOn)
    Slider(S, "Ring size", 16, 160, 1, Cast, "size", "ring", "Diameter. Larger than the cursor ring sits around it.", nil, castOn)
    Dropdown(S, "Color", COLORS, Cast, "colorMode", "ring", nil, castOn)
    Color(S, "Custom color", Cast, "color", "ring", false, nil, All(castOn, Custom(Cast)))
    Slider(S, "Opacity", 0.1, 1, 0.05, Cast, "alpha", "ring", nil, "%.2f", castOn)
    Slider(S, "Background ring", 0, 1, 0.05, Cast, "track", "ring",
        "Opacity of the faint full ring behind the progress (0 = off).", "%.2f", castOn)
    Toggle(S, "Reverse direction", Cast, "reverse", "ring", "Casts drain and channels fill.", castOn)
    Button(S, "Preview", "Play", function() C:PreviewCast() end, "Shows a 2.5 second test cast.", castOn)

    local function TextSection(title, tbl, kind, enableLabel, enableTip)
        local on = Is(tbl, "enabled")
        S = L:Section(title)
        Toggle(S, enableLabel, tbl, "enabled", "ring", enableTip)
        Slider(S, "Font size", 10, 32, 1, tbl, "size", "ring", nil, nil, on)
        Slider(S, "X offset", -60, 60, 1, tbl, "x", "ring", nil, nil, on)
        Slider(S, "Y offset", -60, 60, 1, tbl, "y", "ring", nil, nil, on)
        Dropdown(S, "Color", COLORS, tbl, "colorMode", "ring", nil, on)
        Color(S, "Custom color", tbl, "color", "ring", false, nil, All(on, Custom(tbl)))
        Button(S, "Preview", "Play", function() C:PreviewText(kind) end, "Shows an 8 second test countdown.", on)
    end
    TextSection("Taunt Cooldown", Taunt, "taunt", "Show taunt cooldown",
        "Countdown of your taunt next to the cursor. Tank specializations only.")
    TextSection("Dispel Cooldown", Dispel, "dispel", "Show dispel cooldown",
        "Countdown of your dispel next to the cursor (including the warlock imp's Singe Magic).")

    Note(L, "Everything on the cursor follows it every frame while it moves and rests while it doesn't. "
        .. "GCD, cast and cooldown numbers are drawn by the game from its cooldown data, so they keep working in combat.")
    return L
end

-------------------------------------------------------------------------------
-- Trail
-------------------------------------------------------------------------------
local function BuildTrail(content, width)
    local L = W:Layout(content, width)
    local on = Is(Trail, "enabled")
    local S

    S = L:Section("Cursor Trail")
    Toggle(S, "Enable trail", Trail, "enabled", "trail", "A fading tail that follows the mouse cursor.")
    Dropdown(S, "Show", TRAIL_SHOW, Trail, "show", "trail", nil, on)
    Toggle(S, "Hide while mouselooking", Trail, "hideMouselook", "trail",
        "No trail while you turn the camera with the mouse.", on)
    Dropdown(S, "Style", TRAIL_STYLES, Trail, "style", "trail", nil, on)
    Slider(S, "Segments", 8, 40, 1, Trail, "segments", "trail", "Number of pieces the trail is made of.", nil, on)
    Slider(S, "Length", 30, 400, 5, Trail, "length", "trail", "Longest trail along the cursor path.", nil, on)
    Slider(S, "Fade time", 0.1, 1.5, 0.05, Trail, "duration", "trail",
        "Seconds until a point of the trail has faded out.", "%.2f s", on)
    Toggle(S, "Additive blending", Trail, "additive", "trail", "Glowing look: overlapping parts add up.", on)
    Slider(S, "Start size", 1, 48, 1, Trail, "sizeStart", "trail", "Size at the cursor.", nil, on)
    Slider(S, "End size", 0, 48, 1, Trail, "sizeEnd", "trail", "Size at the end of the trail.", nil, on)
    Slider(S, "Start opacity", 0, 1, 0.05, Trail, "alphaStart", "trail", nil, "%.2f", on)
    Slider(S, "End opacity", 0, 1, 0.05, Trail, "alphaEnd", "trail", nil, "%.2f", on)

    S = L:Section("Color")
    Dropdown(S, "Color", TRAIL_COLORS, Trail, "colorMode", "trail", nil, on)
    Slider(S, "Rainbow speed", 0, 3, 0.1, Trail, "rainbowSpeed", "trail", "Color cycles per second.", "%.1f",
        function() return Trail().enabled and Trail().colorMode == "rainbow" end)
    Color(S, "Color", Trail, "color", "trail", false, "Custom color, or the start of the gradient.",
        function() return Trail().enabled and (Trail().colorMode == "custom" or Trail().colorMode == "gradient") end)
    Color(S, "Gradient end", Trail, "color2", "trail", false, nil,
        function() return Trail().enabled and Trail().colorMode == "gradient" end)

    S = L:Section("Performance")
    Dropdown(S, "Update rate", FPS, Trail, "maxFps", "trail",
        "How often the trail is re-laid while it moves. Lower = cheaper.", on)

    Note(L, "The trail costs nothing while the cursor rests: once it has faded out the update stops until the mouse moves "
        .. "again. Pieces are pooled and reused, nothing is created while it runs.")
    return L
end

-------------------------------------------------------------------------------
-- Crosshair
-------------------------------------------------------------------------------
local function BuildCrosshair(content, width)
    local L = W:Layout(content, width)
    local on = Is(CH, "enabled")
    local S

    S = L:Section("Crosshair")
    Toggle(S, "Enable crosshair", CH, "enabled", "crosshair", "A marker in the center of the screen (your character).")
    Dropdown(S, "Show", SHOW, CH, "show", "crosshair", nil, on)
    Toggle(S, "Only when out of range", CH, "onlyOutOfRange", "crosshair",
        "Shown only while your attackable target is out of range (uses the range below).", on)
    Dropdown(S, "Style", CROSS_STYLES, CH, "style", "crosshair", nil, on)
    Toggle(S, "Center dot", CH, "centerDot", "crosshair", "Small square in the middle.",
        function() return CH().enabled and CH().style ~= "dot" end)
    Dropdown(S, "Frame strata", STRATA, CH, "strata", "crosshair", nil, on)
    Slider(S, "X offset", -400, 400, 1, CH, "offsetX", "crosshair", nil, nil, on)
    Slider(S, "Y offset", -400, 400, 1, CH, "offsetY", "crosshair", nil, nil, on)

    S = L:Section("Size")
    Slider(S, "Size", 2, 60, 1, CH, "size", "crosshair", "Arm length (radius for dot and circle) in screen pixels.", "%d px", on)
    Slider(S, "Thickness", 1, 12, 1, CH, "thickness", "crosshair", nil, "%d px", on)
    Slider(S, "Center gap", 0, 30, 1, CH, "gap", "crosshair", "Space between the center and the arms.", "%d px",
        function() return CH().enabled and (CH().style == "cross" or CH().style == "x") end)
    Slider(S, "Border size", 0, 5, 1, CH, "border", "crosshair", nil, "%d px", on)
    Color(S, "Border color", CH, "borderColor", "crosshair", true, nil, function() return CH().enabled and CH().border > 0 end)

    S = L:Section("Color")
    Dropdown(S, "Color", COLORS, CH, "colorMode", "crosshair", nil, on)
    Color(S, "Custom color", CH, "color", "crosshair", true, "The alpha also applies to accent and class color.", on)

    local rangeOn = function() return CH().enabled and Range().enabled end
    S = L:Section("Range Check")
    Toggle(S, "Color when out of range", Range, "enabled", "crosshair",
        "Recolors the crosshair while your attackable target is out of range.", on)
    Color(S, "Out of range color", Range, "color", "crosshair", true, nil, rangeOn)
    Toggle(S, "Only in combat", Range, "combatOnly", "crosshair", "The out of range color is used only in combat.", rangeOn)
    S:Skip()
    Dropdown(S, "Range", RANGE_MODES, Range, "mode", "crosshair",
        "Auto: melee range for melee specializations (and druid cat / bear form), else your longest attack spell up to 45 yd.",
        function() return CH().enabled and (Range().enabled or CH().onlyOutOfRange) end)
    Slider(S, "Distance", 5, 60, 1, Range, "yards", "crosshair", nil, "%d yd",
        function() return CH().enabled and (Range().enabled or CH().onlyOutOfRange) and Range().mode == "custom" end)

    local distOn = function() return CH().enabled and Dist().enabled end
    S = L:Section("Target Distance")
    Toggle(S, "Show distance to target", Dist, "enabled", "crosshair",
        "Estimated distance range to your attackable target under the crosshair (for example 8-10 yd).", on)
    Slider(S, "Font size", 8, 24, 1, Dist, "size", "crosshair", nil, nil, distOn)
    Slider(S, "Y offset", -80, 80, 1, Dist, "offsetY", "crosshair", nil, nil, distOn)

    Note(L, "Range is checked with your own attack spells (talent range changes included) and a few fixed-range items. "
        .. "When the game does not answer (hidden values), the last known state is kept. Sizes are real screen pixels, "
        .. "so the crosshair stays crisp at every UI scale.")
    return L
end

GUI.Options:RegisterPage({
    key = "cursor", label = "Cursor & Crosshair", order = 61, group = "Modules",
    module = "Cursor",
    desc = "Cursor ring with GCD and cast progress, a cursor trail and a screen-center crosshair with range check.",
    keywords = "cursor ring reticle mouse gcd global cooldown cast channel taunt dispel trail tail sparkle rainbow "
        .. "crosshair range melee distance yards center marker mouselook",
    tabs = {
        { key = "cursor",    label = "Cursor",    build = BuildCursor },
        { key = "trail",     label = "Trail",     build = BuildTrail },
        { key = "crosshair", label = "Crosshair", build = BuildCrosshair },
    },
})
