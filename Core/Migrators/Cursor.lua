-------------------------------------------------------------------------------
-- GravityUI - Migration: Cursor & Crosshair
--
--   v1         : screenindicators.cursor (ring, reticle, GCD swipe, taunt /
--                dispel cooldown texts) and screenindicators.crosshair
--   legacy_eui : the cursor block of the suite's QoL data (ring, GCD ring,
--                cast ring, trail, visibility) and its character crosshair
--                (per-profile override, account-wide root as fallback)
--
-- Merge rule (Core/Migration.lua): legacy_eui runs first, v1 second.
--   * v1 stores only changed values: its defaults are merged in first and
--     every cursor / crosshair setting v1 owned is written - v1 wins.
--   * When a v1 profile is imported, legacy_eui only adds the features v1
--     never had and only when they were switched on (cast ring, trail).
--     Without v1 data every mappable suite setting is taken over.
--
-- Sizes: ring sizes / offsets are UI units of the source (ctx:Scale keeps the
-- physical size); crosshair sizes are physical pixels in v2.
-- replacesAddons stays EMPTY: the suite's QoL addon carries many more
-- features than v2 covers and must keep running after an import (its own
-- cursor ring can be switched off there).
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H
local U = GUI.Utils

local MOD = "cursor"

-- v1 defaults of every key read here (taken from the v1 source)
local V1_CURSOR = {
    enabled = true, hideOutOfCombat = false, hideOnRightClick = false,
    ringStyle = "standard", ringSize = 20, reticleStyle = "dot", reticleSize = 10,
    useThemeColor = true, customColor = { 0, 0.75, 1, 1 },
    inCombatAlpha = 1, outCombatAlpha = 1, offsetX = 0, offsetY = 0,
    gcdEnabled = false, gcdFadeRing = 0.35, gcdReverse = false,
    tauntCursorEnabled = false, tauntCursorFontSize = 18, tauntCursorOffsetX = 12, tauntCursorOffsetY = 12,
    tauntCursorUseThemeColor = true, tauntCursorColor = { 1, 0.4, 0.4, 1 },
    dispelCursorEnabled = false, dispelCursorFontSize = 18, dispelCursorOffsetX = -12, dispelCursorOffsetY = 12,
    dispelCursorUseThemeColor = true, dispelCursorColor = { 0.4, 0.9, 1, 1 },
}
local V1_CROSSHAIR = {
    enabled = false, onlyInCombat = false, hideUntilOutOfRange = false,
    size = 9, thickness = 2, borderSize = 2, strata = "HIGH",
    useThemeColor = false, customColor = { 1, 0.949, 0, 1 },
    borderR = 0, borderG = 0, borderB = 0, borderA = 1,
    changeColorOnRange = true, outOfRangeColor = { 1, 0.2, 0.2, 1 }, rangeColorInCombatOnly = false,
    offsetX = 0, offsetY = 0,
}

local RING_STYLES = { thin = "thin", standard = "standard", thick = "thick", solid = "solid" }
local RETICLES = { none = "none", dot = "dot", cross = "plus", chevron = "chevron", diamond = "diamond" }
local STRATA = { BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true, DIALOG = true, TOOLTIP = true }

local function Merged(src, defaults)
    local t = U.DeepCopy(defaults)
    if type(src) == "table" then
        for k, v in pairs(src) do t[k] = U.DeepCopy(v) end
    end
    return t
end

local function Int(v, lo, hi, fallback)
    v = H.Num(v)
    if not v then return fallback end
    return math.min(math.max(U.Round(v), lo), hi)
end

-- source UI units -> target UI units (same physical size)
local function Units(ctx, v, src, lo, hi, fallback)
    v = H.Num(v)
    if not v then return fallback end
    return Int(ctx:Scale(v, src), lo, hi, fallback)
end

-- source UI units -> physical pixels of the target screen
local function Pixels(ctx, v, src, lo, hi, fallback)
    v = H.Num(v)
    if not v then return fallback end
    return Int(ctx:Scale(v, src) / ctx:Pixel(), lo, hi, fallback)
end

local function RGB(c) return H.Color(c, false) end
local function RGBA(c) return H.Color(c, true) end

local function HexRGB(hex)
    if type(hex) ~= "string" then return nil end
    hex = hex:gsub("#", "")
    if not hex:match("^%x%x%x%x%x%x$") then return nil end
    return { U.FromHex(hex) }
end

-------------------------------------------------------------------------------
-- legacy_eui
-------------------------------------------------------------------------------
local EUI_RING = { ring_thin = "thin", ring_light = "thin", ring_normal = "standard", ring_heavy = "thick", ring_thick = "thick" }
local EUI_RINGTEX = { thin = "thin", light = "thin", normal = "standard", heavy = "thick", thick = "thick" }
local EUI_CROSS_VIS = { always = "always", combat = "combat", instances = "instance", instances_combat = "instanceCombat" }
local EUI_CROSS_PRESET = { Thin = 1, Normal = 2, Thick = 3 }

-- accent > class > hex, the order the suite resolves its colors in
local function EUIColor(cfg, defClass, defHex)
    if cfg.useAccentColor then return "accent", nil end
    local useClass = cfg.useClassColor
    if useClass == nil then useClass = defClass end
    if useClass then return "class", nil end
    return "custom", HexRGB(cfg.hex or defHex)
end

local function HasV1(ctx)
    local db = ctx.v1db
    return type(db) == "table" and type(db.profiles) == "table" and ctx.v1Name ~= nil
        and type(db.profiles[ctx.v1Name]) == "table"
end

local function EUICast(p, cur, ctx)
    local cc = type(p.castCircle) == "table" and p.castCircle or nil
    if not (cc and cc.enabled) then return end
    local cast = H.Section(cur, "cast")
    cast.enabled = true
    local scale = H.Num(cc.scale, 100) / 100
    cast.size = Units(ctx, H.Num(cc.radius, 30) * 2 * scale, "eui", 16, 160, 34)
    cast.style = EUI_RINGTEX[cc.ringTex or "normal"] or "standard"
    local mode, col = EUIColor(cc, true, "3FA7FF")
    cast.colorMode = mode
    if col then cast.color = col end
    cast.alpha = H.Clamp(H.Alpha(cc.alpha or 80), 0.1, 1)
    ctx:Mapped(MOD, "cursor.castCircle", "cursor.cast")
    if cc.sparkEnabled then ctx:Unmapped(MOD, "cursor.castCircle.sparkEnabled", "no orbiting spark in GravityUI") end
    if cc.attached == false then ctx:Unmapped(MOD, "cursor.castCircle.attached", "GravityUI's cast ring always sits on the cursor") end
end

local function EUITrail(p, cur, ctx)
    if not p.trail then return end
    H.Section(cur, "trail").enabled = true
    ctx:Mapped(MOD, "cursor.trail", "cursor.trail.enabled")
end

local function EUICrosshair(p, root, cur, ctx)
    local function G(k)
        if p[k] ~= nil then return p[k] end
        return type(root) == "table" and root[k] or nil
    end
    local size = G("crosshairSize")
    if size == nil then return end
    local ch = H.Section(cur, "crosshair")
    ch.enabled = (size ~= "None")
    local width = EUI_CROSS_PRESET[size] or 2
    local hW, vW = H.Num(G("crosshairHWidth"), width), H.Num(G("crosshairVWidth"), width)
    local hL, vL = H.Num(G("crosshairHLength"), 40), H.Num(G("crosshairVLength"), 40)
    -- the suite sizes its arms in physical pixels; v2's size is the arm length from the center
    ch.thickness = Int(math.max(hW, vW), 1, 12, 2)
    ch.size = Int(math.max(hL, vL) / 2, 2, 60, 9)
    ch.gap = 0
    ch.border = Int(G("crosshairBorderSize"), 0, 5, 0)
    local bc = RGBA(G("crosshairBorderColor"))
    if bc then ch.borderColor = bc end
    local c = G("crosshairColor")
    local col = RGBA(c)
    if col then
        if type(c) == "table" and c.a == nil and c[4] == nil then col[4] = 0.75 end
        ch.color = col
    else
        ch.color = { 1, 1, 1, 0.75 }
    end
    ch.colorMode = "custom"
    local strata = G("crosshairStrata") or "MEDIUM"
    ch.strata = STRATA[strata] and strata or "MEDIUM"
    ch.offsetX = Units(ctx, G("crosshairXOffset") or 0, "eui", -400, 400, 0)
    ch.offsetY = Units(ctx, G("crosshairYOffset") or 0, "eui", -400, 400, 0)
    ch.show = EUI_CROSS_VIS[G("crosshairVisibility") or "always"] or "always"
    local range = H.Section(ch, "range")
    range.enabled = G("crosshairMeleeColorEnabled") and true or false
    range.mode = "auto"
    local mc = RGBA(G("crosshairMeleeColor"))
    if mc then range.color = mc end
    ctx:Mapped(MOD, "crosshair*", "cursor.crosshair")
    if G("crosshairHpalMelee") then
        ctx:Unmapped(MOD, "crosshairHpalMelee", "choose \"Melee range\" under Crosshair > Range on your holy paladin")
    end
end

local function FromEUI(eui, out, ctx)
    if not M.IsLoaded("EllesmereUIQoL") then return end     -- its cursor never ran
    local qol = eui.Module and eui:Module("EllesmereUIQoL")
    local p = type(qol) == "table" and qol.cursor or nil
    if type(p) ~= "table" then return end
    local cur = H.Section(out, MOD)

    if HasV1(ctx) then
        -- v1 owns the ring, GCD and crosshair; only add what v1 never had
        EUICast(p, cur, ctx)
        EUITrail(p, cur, ctx)
        return
    end

    -- ring + visibility
    local ring = H.Section(cur, "ring")
    ring.enabled = p.enabled ~= false
    local vis = p.visibility or "always"
    if vis == "never" then ring.enabled = false end
    local combat = p.combatOnly or vis == "in_combat"
    if p.instanceOnly or p.visOnlyInstances then
        cur.show = combat and "instanceCombat" or "instance"
    else
        cur.show = combat and "combat" or "always"
    end
    if vis ~= "always" and vis ~= "never" and vis ~= "in_combat" and vis ~= "mouseover" then
        ctx:Unmapped(MOD, "cursor.visibility = " .. tostring(vis), "GravityUI offers always / combat / instances")
    end
    if p.onlyWhenHidden then cur.mouselook = "only" end
    if p.visHideMounted then cur.hideMounted = true end
    local tex = p.texture or "ring_normal"
    ring.style = EUI_RING[tex] or "standard"
    if not EUI_RING[tex] then ctx:Unmapped(MOD, "cursor.texture = " .. tostring(tex), "logo texture; standard ring used") end
    local size = H.Num(p.baseSize, 28) * H.Num(p.scale, 1)
    ring.size = Units(ctx, size, "eui", 10, 120, 28)
    local mode, col = EUIColor(p, true, "0CD29D")
    ring.colorMode = mode
    if col then ring.color = col end
    local a = H.Alpha(p.alpha or 100) or 1
    cur.alphaCombat, cur.alphaIdle = a, a
    ring.reticle = p.reticle and "dot" or "none"
    if p.reticle then ring.reticleSize = math.max(4, U.Round(ring.size * 0.2)) end
    ctx:Mapped(MOD, "cursor (ring, visibility, color, size, reticle)", "cursor.ring / cursor.show")
    for _, k in ipairs({ "visHideHousing", "visHideNoTarget", "visHideNoEnemy" }) do
        if p[k] then ctx:Unmapped(MOD, "cursor." .. k, "no such visibility rule in GravityUI") end
    end

    -- GCD ring -> GCD swipe over the cursor ring
    local g = type(p.gcd) == "table" and p.gcd or nil
    if g and g.enabled then
        local gcd = H.Section(cur, "gcd")
        gcd.enabled = true
        local gm, gc = EUIColor(g, false, "FFFFFF")
        gcd.colorMode = gm
        if gc then gcd.color = gc end
        gcd.alpha = H.Clamp(H.Alpha(g.alpha or 80), 0.1, 1)
        ctx:Mapped(MOD, "cursor.gcd", "cursor.gcd")
        ctx:Unmapped(MOD, "cursor.gcd.radius/ringTex", "GravityUI draws the GCD swipe in the cursor ring's shape and size")
    end

    EUICast(p, cur, ctx)
    EUITrail(p, cur, ctx)
    EUICrosshair(p, eui.root, cur, ctx)
end

-------------------------------------------------------------------------------
-- v1
-------------------------------------------------------------------------------
local function TextFromV1(c, prefix, dst, ctx)
    dst.enabled = (c[prefix .. "Enabled"] and c.enabled) and true or false
    dst.size = Int(c[prefix .. "FontSize"], 10, 32, 18)
    dst.x = Units(ctx, c[prefix .. "OffsetX"], "v1", -60, 60, dst.x)
    dst.y = Units(ctx, c[prefix .. "OffsetY"], "v1", -60, 60, dst.y)
    dst.colorMode = (c[prefix .. "UseThemeColor"] ~= false) and "accent" or "custom"
    local col = RGB(c[prefix .. "Color"])
    if col then dst.color = col end
end

local function FromV1(v1, out, ctx)
    local si = type(v1.screenindicators) == "table" and v1.screenindicators or {}
    local cur = H.Section(out, MOD)

    -- cursor ring
    local c = Merged(si.cursor, V1_CURSOR)
    local ring = H.Section(cur, "ring")
    ring.enabled = c.enabled and true or false
    ring.style = RING_STYLES[c.ringStyle] or "standard"
    ring.size = Units(ctx, c.ringSize, "v1", 10, 120, 20)
    ring.reticle = RETICLES[c.reticleStyle] or "dot"
    ring.reticleSize = Units(ctx, c.reticleSize, "v1", 2, 40, 10)
    ring.colorMode = c.useThemeColor and "accent" or "custom"
    ring.color = RGB(c.customColor) or { 0, 0.75, 1 }
    cur.show = c.hideOutOfCombat and "combat" or "always"
    cur.mouselook = c.hideOnRightClick and "hide" or "show"
    cur.alphaCombat = H.Clamp(H.Num(c.inCombatAlpha, 1), 0, 1)
    cur.alphaIdle = H.Clamp(H.Num(c.outCombatAlpha, 1), 0, 1)
    cur.offsetX = Units(ctx, c.offsetX, "v1", -50, 50, 0)
    cur.offsetY = Units(ctx, c.offsetY, "v1", -50, 50, 0)
    ctx:Mapped(MOD, "screenindicators.cursor (ring, reticle, colors, alpha, combat / right click)", "cursor.ring / cursor.*")

    -- GCD swipe (v1 drew it in the ring color, only with the ring enabled)
    local gcd = H.Section(cur, "gcd")
    gcd.enabled = (c.gcdEnabled and c.enabled) and true or false
    gcd.fadeRing = H.Clamp(H.Num(c.gcdFadeRing, 0.35), 0, 1)
    gcd.reverse = c.gcdReverse and true or false
    gcd.colorMode = "ring"
    gcd.alpha = 1
    ctx:Mapped(MOD, "screenindicators.cursor.gcd*", "cursor.gcd")

    -- taunt / dispel cooldown numbers (anchored to the v1 ring)
    local taunt, dispel = H.Section(cur, "taunt"), H.Section(cur, "dispel")
    taunt.x, taunt.y, dispel.x, dispel.y = 12, 12, -12, 12
    TextFromV1(c, "tauntCursor", taunt, ctx)
    TextFromV1(c, "dispelCursor", dispel, ctx)
    ctx:Mapped(MOD, "screenindicators.cursor.taunt* / dispel*", "cursor.taunt / cursor.dispel")

    -- crosshair (v1 sizes were UI units, v2 uses physical pixels)
    local x = Merged(si.crosshair, V1_CROSSHAIR)
    local ch = H.Section(cur, "crosshair")
    ch.enabled = x.enabled and true or false
    ch.show = x.onlyInCombat and "combat" or "always"
    ch.onlyOutOfRange = x.hideUntilOutOfRange and true or false
    ch.style = "cross"
    ch.size = Pixels(ctx, x.size, "v1", 2, 60, 9)
    ch.thickness = Pixels(ctx, x.thickness, "v1", 1, 12, 2)
    ch.border = H.Num(x.borderSize, 0) > 0 and Pixels(ctx, x.borderSize, "v1", 1, 5, 2) or 0
    ch.borderColor = { H.Clamp(H.Num(x.borderR, 0), 0, 1), H.Clamp(H.Num(x.borderG, 0), 0, 1),
        H.Clamp(H.Num(x.borderB, 0), 0, 1), H.Clamp(H.Num(x.borderA, 1), 0, 1) }
    ch.strata = STRATA[x.strata] and x.strata or "HIGH"
    ch.colorMode = x.useThemeColor and "accent" or "custom"
    ch.color = RGBA(x.customColor) or { 1, 0.949, 0, 1 }
    ch.offsetX = Units(ctx, x.offsetX, "v1", -400, 400, 0)
    ch.offsetY = Units(ctx, x.offsetY, "v1", -400, 400, 0)
    local range = H.Section(ch, "range")
    range.enabled = x.changeColorOnRange and true or false
    range.color = RGBA(x.outOfRangeColor) or { 1, 0.2, 0.2, 1 }
    range.combatOnly = x.rangeColorInCombatOnly and true or false
    range.mode = "auto"
    ctx:Mapped(MOD, "screenindicators.crosshair", "cursor.crosshair")
end

GUI:RegisterMigrator(MOD, {
    label = "Cursor & Crosshair",
    order = 61,
    available = function() return GUI.defaults.profile.cursor ~= nil end,
    replacesAddons = {},
    fromEUI = FromEUI,
    fromV1 = FromV1,
})
