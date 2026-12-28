-------------------------------------------------------------------------------
-- GravityUI - Shared absorb / dispel look and options
--
-- Party & Raid, Unit Frames and Nameplates use the same settings schema, the
-- same rendering helpers and the same option builders, so the options read
-- and look alike everywhere.
--
-- Absorb table (one per frame group):
--   shield        = { enabled, style, texture, color, alpha, overshield, overshieldStyle }
--   healAbsorb    = { enabled, texture, color, alpha }
--   prediction    = { enabled, texture, color, alpha }        (incoming heals)
--   maxHealthLoss = { enabled, texture, color, alpha }
--   shieldBar     = { position, height, color }               (thin extra bars)
--   healAbsorbBar = { position, height, color }
-- texture: "" = default of the type | "stripes" | "flat" (bar texture) | SharedMedia statusbar
-- style: "stripes" | "flat" (default texture of the shield)
-- overshieldStyle: "glow" (Blizzard's over-absorb glow) | "line" (line in the shield color)
-- position: "none" | "above" (outside, above the frame) | "top" (inside, top of the health bar)
--
--   GUI.Absorbs.Defaults()                         -> fresh absorb table
--   GUI.Absorbs.Texture(value, default, barTex)    -> texture path
--   GUI.Absorbs.StyleOvershield(tex, shield)       -> width of the indicator
--   GUI.Absorbs.NewStrips(frame, level)            -> { shieldBar = sb, healAbsorbBar = sb }
--   GUI.Absorbs.LayoutStrips(strips, ab, frame, health, barTex, reverse)
--   GUI.Absorbs.UpdateStrips(strips, unit, max)    (Health.PostUpdate; secret-safe)
--   GUI.Absorbs.ClipFrame122(health)               12.2: parent for the prediction bars
--   GUI.Absorbs.Guard122(widget, key, health)      12.2: guarded setters (see below)
--   GUI.Absorbs.BuildOptions(L, ref, after, features)
--   GUI.Absorbs.DispelOptions(L, o)
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local A = {}
GUI.Absorbs = A

local issecret = issecretvalue or function() return false end

local DEFAULTS = {
    shield        = { enabled = true, style = "stripes", texture = "", color = { 1, 1, 1 }, alpha = 0.9,
                      overshield = true, overshieldStyle = "glow", mode = "missing" },
    healAbsorb    = { enabled = true, texture = "", color = { 0.8, 0.15, 0.15 }, alpha = 0.75 },
    prediction    = { enabled = false, texture = "", color = { 0.4, 0.95, 0.4 }, alpha = 0.75 },
    maxHealthLoss = { enabled = true, texture = "", color = { 0.7, 0.1, 0.1 }, alpha = 0.8 },
    shieldBar     = { position = "none", height = 4, color = { 1, 1, 1 } },
    healAbsorbBar = { position = "none", height = 4, color = { 0.78, 0.11, 0.11 } },
}
A.DEFAULTS = DEFAULTS

function A.Defaults()
    return U.DeepCopy(DEFAULTS)
end

-- missing keys of an absorb table (older profiles / imports) from the defaults
function A.Fill(t)
    return U.MergeDefaults(t, DEFAULTS)
end

function A.Texture(value, default, barTex)
    if value == nil or value == "" then value = default end
    if value == "stripes" then return GUI.Media.tex.stripe end
    if value == "flat" then return barTex end
    return GUI.Media:Statusbar(value)
end

-- default texture of the shield (its style) or the chosen one
function A.ShieldTexture(sh, barTex)
    return A.Texture(sh.texture, (sh.style == "flat") and "flat" or "stripes", barTex)
end

-- over-absorb indicator at the end of the bar; returns its width
local OVERSHIELD = [[Interface\RaidFrame\Shield-Overshield]]
function A.StyleOvershield(tex, sh)
    if sh and sh.overshieldStyle == "line" then
        local c = sh.color or { 1, 1, 1 }
        tex:SetTexture(GUI.Media.tex.white)
        tex:SetBlendMode("BLEND")
        tex:SetVertexColor(c[1], c[2], c[3], 1)
        return 2
    end
    tex:SetTexture(OVERSHIELD)
    tex:SetBlendMode("ADD")
    tex:SetVertexColor(1, 1, 1, 1)
    return 8
end

-------------------------------------------------------------------------------
-- Thin absorb bars ("strips"): the whole shield / heal absorb amount (up to
-- the max health), above the frame or at the top of the health bar. A second
-- strip on the same spot stacks.
-------------------------------------------------------------------------------
function A.NewStrips(frame, level)
    local strips = {}
    for _, key in ipairs({ "shieldBar", "healAbsorbBar" }) do
        local sb = CreateFrame("StatusBar", nil, frame)
        sb:SetStatusBarTexture(GUI.Media.tex.white)
        if level then sb:SetFrameLevel(level) end
        sb:SetMinMaxValues(0, 1)
        sb:SetValue(0)
        sb.bg = sb:CreateTexture(nil, "BACKGROUND")
        sb.bg:SetAllPoints()
        sb.bg:SetTexture(GUI.Media.tex.white)
        sb.bg:SetVertexColor(0, 0, 0, 0.5)
        sb:Hide()
        strips[key] = sb
    end
    return strips
end

function A.LayoutStrips(strips, ab, frame, health, barTex, reverse)
    if not strips then return end
    local used = { above = 0, top = 0 }
    for _, key in ipairs({ "shieldBar", "healAbsorbBar" }) do
        local sb, cfg = strips[key], ab and ab[key]
        local pos = cfg and cfg.position
        if pos == "above" or pos == "top" then
            local hgt = math.max(tonumber(cfg.height) or 4, 1)
            local off = used[pos]
            used[pos] = off + hgt
            sb:ClearAllPoints()
            if pos == "above" then
                sb:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 0, off)
                sb:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 0, off)
            else
                sb:SetPoint("TOPLEFT", health, "TOPLEFT", 0, -off)
                sb:SetPoint("TOPRIGHT", health, "TOPRIGHT", 0, -off)
            end
            sb:SetHeight(hgt)
            sb:SetStatusBarTexture(barTex or GUI.Media.tex.white)
            sb:SetReverseFill(reverse and true or false)
            local c = cfg.color or { 1, 1, 1 }
            sb:SetStatusBarColor(c[1], c[2], c[3], 1)
            sb:Show()
        else
            sb:Hide()
        end
    end
end

-- full (unclamped) amounts; values only reach StatusBars (secret-safe)
function A.UpdateStrips(strips, unit, max)
    if not (strips and unit) then return end
    local sb = strips.shieldBar
    if sb:IsShown() and UnitGetTotalAbsorbs then
        local v = UnitGetTotalAbsorbs(unit)
        if not issecret(v) and type(v) ~= "number" then v = 0 end
        sb:SetMinMaxValues(0, max or 1)
        sb:SetValue(v)
    end
    sb = strips.healAbsorbBar
    if sb:IsShown() and UnitGetTotalHealAbsorbs then
        local v = UnitGetTotalHealAbsorbs(unit)
        if not issecret(v) and type(v) ~= "number" then v = 0 end
        sb:SetMinMaxValues(0, max or 1)
        sb:SetValue(v)
    end
end

-------------------------------------------------------------------------------
-- 12.2 (PTR 71601): heal prediction sub-widgets of oUF's health element.
-- The calculator's multi-value getters GetIncomingHeals / GetDamageAbsorbs /
-- GetHealAbsorbs document no secret capability (EllesmereUI confirms it in
-- game for GetDamageAbsorbs), and oUF hands their values straight to our
-- widgets: StatusBar:SetValue asks for Scalar, SetAlphaFromBoolean (the
-- "clamped" flag) for Toggle - a refusal is a Lua error in oUF's update.
-- Libs\oUF stays untouched; our own widgets get guarded setters instead:
--   amount refused -> the calculator's unclamped total of the same kind
--                     (GetTotal*, Scalar); the clip frame below then cuts the
--                     bars at the health bar edges, which is the clamp
--                     (shield / heals: missing health, heal absorb: current)
--   flag refused   -> indicator hidden (alpha 0)
-- Plain values and secrets that carry the capability pass unchanged
-- (GUI.Compat.Takes probes each source once), so a capability Blizzard
-- grants in a later build works again by itself.
--   A.ClipFrame122(health)  frame over the health bar for the prediction bars
--                           (unit / group frames; the nameplate bar clips
--                           itself); clips only once a fallback was needed
--   A.Guard122(widget, key, health)  key = oUF's widget key ("DamageAbsorb",
--                           "HealAbsorb", "HealingAll", "HealingPlayer",
--                           "HealingOther", "TempLoss", "Over*Indicator")
-------------------------------------------------------------------------------
if GUI.is122 then
    -- widget key -> { source of the value oUF sets, calculator total for a refused amount }
    local HEALS, DMG, HEAL_ABS = "calc:GetIncomingHeals", "calc:GetDamageAbsorbs", "calc:GetHealAbsorbs"
    local KEYS = {
        HealingAll                = { HEALS, "GetTotalIncomingHeals" },
        HealingPlayer             = { HEALS, "GetTotalIncomingHealsFromHealer" },
        HealingOther              = { HEALS },                              -- no total: empty
        DamageAbsorb              = { DMG, "GetTotalDamageAbsorbs" },
        HealAbsorb                = { HEAL_ABS, "GetTotalHealAbsorbs" },
        -- documents no capability either (never seen secret so far)
        TempLoss                  = { "GetUnitTotalModifiedMaxHealthPercent", "GetTotalModifiedMaxHealthPercent" },
        OverHealIndicator         = { HEALS, flag = true },
        OverDamageAbsorbIndicator = { DMG, flag = true },
        OverHealAbsorbIndicator   = { HEAL_ABS, flag = true },
    }
    local clips = setmetatable({}, { __mode = "k" })      -- health -> clip frame
    local clipping = setmetatable({}, { __mode = "k" })   -- clip frame -> clipping on
    local guarded = setmetatable({}, { __mode = "k" })    -- widget -> true

    function A.ClipFrame122(health)
        local f = clips[health]
        if f then return f end
        f = CreateFrame("Frame", nil, health)
        f:SetAllPoints(health)
        f:SetFrameLevel(health:GetFrameLevel())
        clips[health] = f
        return f
    end

    local function ClipOn(health)
        local f = clips[health]
        if f and not clipping[f] then
            clipping[f] = true
            f:SetClipsChildren(true)
        end
    end

    -- the calculator's total (oUF filled health.values just before); nil = none
    local function Total(health, method)
        local calc = method and health.values
        local fn = calc and calc[method]
        if type(fn) ~= "function" then return nil end
        local ok, v = pcall(fn, calc)
        if not ok or not GUI.Compat.Takes("calc:" .. method, "Scalar", v) then return nil end
        return v
    end

    function A.Guard122(widget, key, health)
        local k = KEYS[key]
        if not (k and widget and health) or guarded[widget] then return end
        guarded[widget] = true
        local source, total = k[1], k[2]
        if k.flag then
            local raw = widget.SetAlphaFromBoolean
            if type(raw) ~= "function" then return end
            widget.SetAlphaFromBoolean = function(self, flag, ...)
                if GUI.Compat.Takes(source, "Toggle", flag) then return raw(self, flag, ...) end
                self:SetAlpha(0)                 -- 12.2: refused flag - indicator hidden
            end
            return
        end
        local raw = widget.SetValue
        if type(raw) ~= "function" then return end
        widget.SetValue = function(self, v, ...)
            if GUI.Compat.Takes(source, "Scalar", v) then return raw(self, v, ...) end
            -- 12.2: refused amount - the unclamped total, clipped at the bar edges
            ClipOn(health)
            local t = Total(health, total)
            if type(t) == "nil" then t = 0 end      -- (type(): t may be secret)
            return raw(self, t, ...)
        end
    end
end

-------------------------------------------------------------------------------
-- Option builders. ref() returns the settings table (lazy: profiles change);
-- after() applies a change live.
-------------------------------------------------------------------------------
local WHITE = { 1, 1, 1 }

local function Sub(ref, key)
    return function()
        local t = ref()
        t = type(t) == "table" and t[key] or nil
        return type(t) == "table" and t or nil
    end
end

local function Get(ref, k)
    return function()
        local t = ref()
        if t then return t[k] end
    end
end

local function Set(ref, k, after)
    return function(v)
        local t = ref()
        if not t then return end
        t[k] = v
        if after then after() end
    end
end

local function CGet(ref, k)
    return function()
        local t = ref()
        local c = (t and type(t[k]) == "table") and t[k] or WHITE
        return c[1], c[2], c[3]
    end
end

local function CSet(ref, k, after)
    return function(r, g, b)
        local t = ref()
        if not t then return end
        t[k] = { r, g, b }
        if after then after() end
    end
end

local function TextureItems(defaultLabel)
    return function()
        local out = { { value = "", text = defaultLabel }, { value = "stripes", text = "Stripes" },
                      { value = "flat", text = "Flat (bar texture)" } }
        for _, it in ipairs(GUI.Widgets:MediaItems("statusbar")) do out[#out + 1] = it end
        return out
    end
end

A.STRIP_POS = {
    { value = "none", text = "Off" }, { value = "above", text = "Above the frame" },
    { value = "top", text = "Top of the health bar" },
}
A.OVERSHIELD_STYLES = {
    { value = "glow", text = "Glow (Blizzard)" }, { value = "line", text = "Line (shield color)" },
}
A.SHIELD_MODES = {
    { value = "missing", text = "Fill the missing health" },
    { value = "full", text = "Whole shield over the health bar" },
}

-- features: which parts the frame group supports (default: all)
--   { prediction = true, maxHealthLoss = true, strips = true, shieldMode = true }
function A.BuildOptions(L, ref, after, features)
    features = features or { prediction = true, maxHealthLoss = true, strips = true }
    local sh, ha = Sub(ref, "shield"), Sub(ref, "healAbsorb")

    local S = L:Section("Absorb Shields")
    S:Toggle("Show absorb shields", Get(sh, "enabled"), Set(sh, "enabled", after),
        features.shieldMode and "How the shield shows: see \"Shield display\"."
            or "Shields fill the missing health from the end of the health bar.")
    if features.shieldMode then
        S:Dropdown("Shield display", A.SHIELD_MODES, function()
            local t = sh()
            return t and t.mode or "missing"
        end, Set(sh, "mode", after),
            "Fill the missing health: the shield sits after the health and stays full while it is bigger than the "
                .. "missing health. Whole shield: over the health bar from its right end, measured against the max "
                .. "health - it shrinks with every hit until it breaks.")
    end
    S:Toggle("Overshield glow", Get(sh, "overshield"), Set(sh, "overshield", after),
        features.shieldMode and "Marks the end of the bar when the shield does not fit (larger than the missing health, "
            .. "or with \"Whole shield\" larger than the max health)."
            or "Marks the end of the bar when the shield is larger than the missing health (e.g. at full health).")
    S:Dropdown("Overshield style", A.OVERSHIELD_STYLES, Get(sh, "overshieldStyle"), Set(sh, "overshieldStyle", after))
    S:Dropdown("Texture", TextureItems("Stripes (default)"), Get(sh, "texture"), function(v)
        local t = sh()
        if not t then return end
        t.texture = v
        t.style = (v == "flat") and "flat" or "stripes"
        if after then after() end
    end, "Stripes, the bar texture or any SharedMedia statusbar texture.")
    S:Color("Color", CGet(sh, "color"), CSet(sh, "color", after))
    S:Slider("Opacity", 0.05, 1, 0.05, Get(sh, "alpha"), Set(sh, "alpha", after))

    S = L:Section("Heal Absorbs")
    S:Toggle("Show heal absorbs", Get(ha, "enabled"), Set(ha, "enabled", after),
        "Healing that will be absorbed, over the current health from its end backwards.")
    S:Dropdown("Texture", TextureItems("Bar texture (default)"), Get(ha, "texture"), Set(ha, "texture", after))
    S:Color("Color", CGet(ha, "color"), CSet(ha, "color", after))
    S:Slider("Opacity", 0.05, 1, 0.05, Get(ha, "alpha"), Set(ha, "alpha", after))

    if features.prediction then
        local pr = Sub(ref, "prediction")
        S = L:Section("Incoming Heals")
        S:Toggle("Show incoming heals", Get(pr, "enabled"), Set(pr, "enabled", after))
        S:Dropdown("Texture", TextureItems("Bar texture (default)"), Get(pr, "texture"), Set(pr, "texture", after))
        S:Color("Color", CGet(pr, "color"), CSet(pr, "color", after))
        S:Slider("Opacity", 0.05, 1, 0.05, Get(pr, "alpha"), Set(pr, "alpha", after))
    end

    if features.maxHealthLoss then
        local ml = Sub(ref, "maxHealthLoss")
        S = L:Section("Max Health Reduction")
        S:Toggle("Show reduced max health", Get(ml, "enabled"), Set(ml, "enabled", after),
            "Marks the part of the bar lost to max health reducing effects (e.g. boss debuffs).")
        S:Dropdown("Texture", TextureItems("Stripes (default)"), Get(ml, "texture"), Set(ml, "texture", after))
        S:Color("Color", CGet(ml, "color"), CSet(ml, "color", after))
        S:Slider("Opacity", 0.05, 1, 0.05, Get(ml, "alpha"), Set(ml, "alpha", after))
    end

    if features.strips then
        local sb, hb = Sub(ref, "shieldBar"), Sub(ref, "healAbsorbBar")
        S = L:Section("Absorb Bars")
        S:Dropdown("Absorb bar", A.STRIP_POS, Get(sb, "position"), Set(sb, "position", after),
            "A thin extra bar with the whole shield amount (up to the max health).")
        S:Dropdown("Heal absorb bar", A.STRIP_POS, Get(hb, "position"), Set(hb, "position", after),
            "A thin extra bar with the heal absorb amount. On the same spot as the absorb bar it sits next to it.")
        S:Slider("Absorb bar height", 1, 20, 1, Get(sb, "height"), Set(sb, "height", after))
        S:Slider("Heal absorb bar height", 1, 20, 1, Get(hb, "height"), Set(hb, "height", after))
        S:Color("Absorb bar color", CGet(sb, "color"), CSet(sb, "color", after))
        S:Color("Heal absorb bar color", CGet(hb, "color"), CSet(hb, "color", after))
    end
end

-------------------------------------------------------------------------------
-- Dispel highlight options. o = {
--   ref      = fn -> table { overlay, alpha, border, icon = { enabled, size, point, x, y } },
--   getMode  = fn -> "off" | "all" | "mine",  setMode = fn(mode),
--   after    = fn,  allTip = extra tooltip text for "Always" (optional) }
-------------------------------------------------------------------------------
A.DISPEL_MODES = {
    { value = "off", text = "Off" }, { value = "all", text = "Always (all debuff types)" },
    { value = "mine", text = "Only what I can dispel" },
}
A.DISPEL_OVERLAY = {
    { value = "none", text = "None" }, { value = "fill", text = "Health fill only" },
    { value = "full", text = "Whole bar" }, { value = "gradient", text = "Gradient" },
}
local POINTS = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }
local POINT_ITEMS = {}
for _, p in ipairs(POINTS) do POINT_ITEMS[#POINT_ITEMS + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end

function A.DispelOptions(L, o)
    local ref, after = o.ref, o.after
    local ic = Sub(ref, "icon")
    local S = L:Section("Dispel Highlight")
    S:Dropdown("Highlight debuffs", A.DISPEL_MODES, o.getMode, o.setMode,
        "Colors the frame by debuff type (Magic, Curse, Disease, Poison, Bleed). \"Only what I can dispel\" uses the " ..
        "dispels of your class and talents." .. (o.allTip and (" " .. o.allTip) or ""))
    -- o.extra(S): own rows after the mode; o.lookOn(): false greys the look rows out
    if o.extra then o.extra(S) end
    local look = {
        S:Dropdown("Overlay", A.DISPEL_OVERLAY, Get(ref, "overlay"), Set(ref, "overlay", after),
            "\"Health fill only\" colors the current health, \"Whole bar\" the full bar."),
        S:Slider("Overlay opacity", 0.05, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", after)),
        S:Slider("Border (pixels)", 0, 6, 1, Get(ref, "border"), Set(ref, "border", after), "0 = no colored border."),
        S:Toggle("Show debuff type icon", Get(ic, "enabled"), Set(ic, "enabled", after)),
        S:Slider("Icon size", 6, 48, 1, Get(ic, "size"), Set(ic, "size", after)),
        S:Dropdown("Icon anchor", POINT_ITEMS, Get(ic, "point"), Set(ic, "point", after)),
        S:Slider("Icon offset X", -100, 100, 1, Get(ic, "x"), Set(ic, "x", after)),
        S:Slider("Icon offset Y", -100, 100, 1, Get(ic, "y"), Set(ic, "y", after)),
    }
    if o.lookOn then
        for _, w in ipairs(look) do S:DependsOn(w, o.lookOn) end
    end
    S:Button(nil, "Debuff type colors", function()
        if GUI.FrameStyle then GUI.FrameStyle:Open("dispel") end
    end, nil, "The colors are shared by all frames: Global Settings > Unit / Party / Raid Frames > Range & Dispel.")
end
