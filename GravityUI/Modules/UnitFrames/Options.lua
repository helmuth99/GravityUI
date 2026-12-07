-------------------------------------------------------------------------------
-- GravityUI - Unit frame options (one page, one tab per frame)
-------------------------------------------------------------------------------
local _, GUI = ...
local UF = GUI:GetModule("UnitFrames")
local W = GUI.Widgets
local U = GUI.Utils

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local HEALTH_MODES = Items(GUI.Colors.HEALTH_MODES)   -- shared with Party & Raid
local COLOR_MODES = Items({ { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local BORDER_COLORS = Items({ { "theme", "Theme border" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local TEXT_COLORS = Items({ { "white", "Theme text" }, { "class", "Class / reaction" }, { "power", "Power color" }, { "custom", "Custom" } })
local HOVER_STYLES = Items({ { "highlight", "Highlight" }, { "border", "Border" }, { "both", "Highlight + border" } })
local TOOLTIP_MODES = Items({ { "always", "Always" }, { "ooc", "Out of combat only" }, { "never", "Never" } })
local TOP_BOTTOM = Items({ { "TOP", "Top" }, { "BOTTOM", "Bottom" } })
local LEFT_RIGHT = Items({ { "LEFT", "Left" }, { "RIGHT", "Right" } })
local PORTRAIT_MODES = Items({ { "none", "None" }, { "2d", "2D portrait" }, { "3d", "3D model" }, { "class", "Class icon" } })
local COMBAT_STYLES = Items({ { "blizzard", "Blizzard icon" }, { "dot", "Glowing dot" } })
local RESTING_STYLES = Items({ { "text", "Modern \"zzz\" text" }, { "blizzard", "Blizzard icon" } })
local CP_COLORS = Items({ { "power", "Resource colors" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local STANCE_COLORS = Items({ { "class", "Class color" }, { "accent", "Theme accent color" }, { "custom", "Custom" } })
local STRATAS = Items({ { "BACKGROUND", "Background" }, { "LOW", "Low" }, { "MEDIUM", "Medium" }, { "HIGH", "High" },
                        { "DIALOG", "Dialog" }, { "TOOLTIP", "Tooltip (top layer)" } })
local CHANNELS = Items({ { "Master", "Master" }, { "SFX", "Sound effects" }, { "Dialog", "Dialog" }, { "Music", "Music" }, { "Ambience", "Ambience" } })
local DISPEL_MODES = Items({ { "off", "Off" }, { "all", "Always (all debuff types)" }, { "mine", "Only what I can dispel" } })
local DISPEL_OVERLAY = Items({ { "none", "None" }, { "fill", "Health fill only" }, { "full", "Whole bar" }, { "gradient", "Gradient" } })
local OUTLINES = GUI.Theme.OUTLINE_OVERRIDE_ITEMS
local function FontItems() return GUI.Theme:FontOverrideItems() end

local function PointItems()
    local out = {}
    for _, p in ipairs(UF.POINTS) do out[#out + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end
    return out
end

local function TextItems()
    local out = {}
    for _, k in ipairs(UF.TEXT_ORDER) do out[#out + 1] = { value = k, text = UF.TEXTS[k].text } end
    return out
end

local function StatusbarItems()
    local out = { { value = "", text = "Theme default" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

local function SoundItems()
    local out = { { value = "None", text = "None (Blizzard raid warning)" } }
    for _, name in ipairs(GUI.Media:List("sound")) do
        if name ~= "None" then out[#out + 1] = { value = name, text = name } end
    end
    return out
end

-- getters/setters for {r,g,b} tables
local function CGet(t, k) return function() local c = t[k] return c[1], c[2], c[3] end end
local function CSet(t, k, after) return function(r, g, b) t[k] = { r, g, b }; after() end end
local function Get(t, k) return function() return t[k] end end
local function Set(t, k, after) return function(v) t[k] = v; if after then after() end end end
local function Reload() GUI:RequestReload() end

-------------------------------------------------------------------------------
-- Reusable section builders
-------------------------------------------------------------------------------
local function TextSection(L, title, cfg, R)
    local S = L:Section(title)
    S:Dropdown("Content", TextItems, Get(cfg, "content"), Set(cfg, "content", R))
    S:Dropdown("Color", TEXT_COLORS, Get(cfg, "color"), Set(cfg, "color", R))
    S:Slider("Font size", 6, 32, 1, Get(cfg, "size"), Set(cfg, "size", R))
    S:Color("Custom color", CGet(cfg, "customColor"), CSet(cfg, "customColor", R), false, "Used when Color is set to Custom.")
    S:Slider("Offset X", -200, 200, 1, Get(cfg, "x"), Set(cfg, "x", R))
    S:Slider("Offset Y", -100, 100, 1, Get(cfg, "y"), Set(cfg, "y", R))
    S:Dropdown("Font", FontItems, Get(cfg, "font"), Set(cfg, "font", R),
        "Override the global font for this text only.")
    S:Dropdown("Outline", OUTLINES, Get(cfg, "outline"), Set(cfg, "outline", R))
end

local function IndicatorRows(S, cfg, R, label)
    S:Toggle("Show " .. label, Get(cfg, "enabled"), Set(cfg, "enabled", R))
    S:Slider(label .. " size", 6, 48, 1, Get(cfg, "size"), Set(cfg, "size", R))
    S:Dropdown(label .. " anchor", PointItems, Get(cfg, "point"), Set(cfg, "point", R))
    S:Skip()
    S:Slider(label .. " offset X", -200, 200, 1, Get(cfg, "x"), Set(cfg, "x", R))
    S:Slider(label .. " offset Y", -100, 100, 1, Get(cfg, "y"), Set(cfg, "y", R))
end

local function AuraSection(L, title, cfg, R, RB)
    -- structural aura settings rebuild the aura container live (RB), no reload
    local S = L:Section(title)
    S:Toggle("Enable", Get(cfg, "enabled"), Set(cfg, "enabled", RB))
    S:Toggle("Only mine", Get(cfg, "onlyPlayer"), Set(cfg, "onlyPlayer", RB))
    S:Slider("Icon size", 12, 60, 1, Get(cfg, "size"), Set(cfg, "size", RB))
    S:Slider("Max icons", 1, 40, 1, Get(cfg, "max"), Set(cfg, "max", RB))
    S:Dropdown("Row position", TOP_BOTTOM, Get(cfg, "anchor"), Set(cfg, "anchor", RB), "Whether the aura row sits above or below the frame.")
    S:Dropdown("Grow direction", Items({ { "RIGHT", "Right" }, { "LEFT", "Left" } }), Get(cfg, "growth"), Set(cfg, "growth", RB))
    S:Slider("Spacing", 0, 12, 1, Get(cfg, "spacing"), Set(cfg, "spacing", RB))
    S:Toggle("Duration text", Get(cfg, "duration"), Set(cfg, "duration", RB))
    S:Slider("Duration text size", 6, 20, 1, Get(cfg, "durationSize"), Set(cfg, "durationSize", RB))
    S:Dropdown("Duration format", GUI.Utils.AURA_DURATION_FORMATS, Get(cfg, "durationFormat"), Set(cfg, "durationFormat", RB),
        "Number only: 9 under a minute and a half, then 2m / 2h.")
    S:Dropdown("Duration position", PointItems, Get(cfg, "durationPoint"), Set(cfg, "durationPoint", RB), "Where the duration sits on the icon.")
    S:Dropdown("Stack position", PointItems, Get(cfg, "stackPoint"), Set(cfg, "stackPoint", RB), "Where the stack count sits on the icon.")
    S:Slider("Stack text size", 6, 20, 1, Get(cfg, "stackSize"), Set(cfg, "stackSize", RB))
    S:Slider("Offset X", -200, 200, 1, Get(cfg, "x"), Set(cfg, "x", R))
    S:Slider("Offset Y", -100, 100, 1, Get(cfg, "y"), Set(cfg, "y", R))
    S:Dropdown("Font", FontItems, Get(cfg, "font"), Set(cfg, "font", RB),
        "Font of the duration and stack texts (overrides the global font).")
    S:Dropdown("Outline", OUTLINES, Get(cfg, "outline"), Set(cfg, "outline", RB))
end

-------------------------------------------------------------------------------
-- General tab
-------------------------------------------------------------------------------
local function BuildGeneral(content, width)
    local L = W:Layout(content, width)
    local db = UF.db
    local function RA() UF:RefreshAll() end

    if not UF:IsEnabled() then
        L:Text("|cffff5555The Unit Frames module is disabled.|r Use the power button next to \"Unit Frames\" in the sidebar.")
    end

    local S = L:Section("Preview")
    S:Toggle("Test mode", function() return UF.testMode end, function(v) UF:SetTestMode(v) end,
        "Shows Target, Target of Target and Focus with your character plus test casts. Also active in Edit Mode.")
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, "primary")

    S = L:Section("Health Bar")
    S:Dropdown("Health color", HEALTH_MODES, Get(db, "healthColorMode"), Set(db, "healthColorMode", RA))
    S:Toggle("Smooth bars", Get(db, "smooth"), Set(db, "smooth", RA), "Animate health and power changes.")
    S:Color("Dark bar color", CGet(db, "darkHealthColor"), CSet(db, "darkHealthColor", RA), false, "Fill color in the dark modes.")
    S:Color("Missing health color", CGet(db, "missingHealthColor"), CSet(db, "missingHealthColor", RA), false,
        "Missing part in \"Dark - grey missing health\".")
    S:Color("Custom health color", CGet(db, "customHealthColor"), CSet(db, "customHealthColor", RA))

    S = L:Section("Absorbs")
    S:Toggle("Show absorb shields", Get(db, "absorbs"), Set(db, "absorbs", RA),
        "Shields fill the missing health from the end of the health bar (striped); heal absorbs cover the current health from its end backwards.")
    S:Toggle("Over-absorb glow", Get(db, "absorbOvershield"), Set(db, "absorbOvershield", RA),
        "A glow at the end of the bar when the shield is larger than the missing health (e.g. at full health).")
    S:Color("Absorb color", CGet(db, "absorbColor"), CSet(db, "absorbColor", RA))
    S:Slider("Absorb opacity", 0.1, 1, 0.05, Get(db, "absorbAlpha"), Set(db, "absorbAlpha", RA))
    S:Toggle("Show heal absorbs", Get(db, "healAbsorbs"), Set(db, "healAbsorbs", RA),
        "Healing that will be absorbed, over the current health from its end backwards.")
    S:Skip()
    S:Color("Heal absorb color", CGet(db, "healAbsorbColor"), CSet(db, "healAbsorbColor", RA))
    S:Slider("Heal absorb opacity", 0.1, 1, 0.05, Get(db, "healAbsorbAlpha"), Set(db, "healAbsorbAlpha", RA))
    S:Toggle("Show max health reduction", Get(db, "maxHealthLoss"), Set(db, "maxHealthLoss", RA),
        "Maximum health a unit lost for a while (e.g. boss debuffs), as a striped area at the end of the bar.")
    S:Skip()
    S:Color("Max health reduction color", CGet(db, "maxHealthLossColor"), CSet(db, "maxHealthLossColor", RA))
    S:Slider("Max health reduction opacity", 0.1, 1, 0.05, Get(db, "maxHealthLossAlpha"), Set(db, "maxHealthLossAlpha", RA))

    local cc = db.classificationColors
    S = L:Section("Classification Border Colors")
    S:Color("Elite", CGet(cc, "elite"), CSet(cc, "elite", RA), false, "Used when \"Color border by classification\" is on.")
    S:Color("Rare", CGet(cc, "rare"), CSet(cc, "rare", RA))
    S:Color("Boss", CGet(cc, "boss"), CSet(cc, "boss", RA))
    return L
end

-------------------------------------------------------------------------------
-- Alias helpers
-------------------------------------------------------------------------------
local function ParseAliases(text)
    local list, seen = {}, {}
    for part in (text or ""):gmatch("[^,%s]+") do
        if part:match("^[%a_][%w_]*$") and not seen[part] then
            seen[part] = true
            list[#list + 1] = part
        end
    end
    return list
end

local function AliasStatusText(unit)
    local parts = {}
    for _, n in ipairs(UF:UnitDB(unit).aliases) do
        local st = UF.aliasState[n]
        if st == "ok" then parts[#parts + 1] = "|cff55ff55" .. n .. "|r"
        elseif st == "taken" then parts[#parts + 1] = "|cffff5555" .. n .. " (used by another addon)|r"
        else parts[#parts + 1] = "|cffaaaaaa" .. n .. " (after reload)|r" end
    end
    if #parts == 0 then return "No aliases set." end
    return "Active: " .. table.concat(parts, ", ")
end


-------------------------------------------------------------------------------
-- Per-unit section builders. Used by the options window (all sections in one
-- tab) AND the Edit Mode panel (grouped into small tabs) - same code, same
-- values, so both stay in sync.
-------------------------------------------------------------------------------
local function AddRefresh(L, fn)
    local base = L.Refresh
    function L:Refresh()
        base(self)
        fn()
    end
end

local B = {}

function B.Copy(L, unit)
    local info = UF.INFO[unit]
    local copyFrom
    local others = {}
    for _, other in ipairs(UF.UNITS) do
        if other ~= unit then
            copyFrom = copyFrom or other
            others[#others + 1] = { value = other, text = UF.INFO[other].label }
        end
    end
    local S = L:Section("Copy Settings")
    S:Dropdown("Copy settings from", others, function() return copyFrom end, function(v) copyFrom = v end,
        "Copies size, bars, texts, colors, castbar, auras and icons. Enable state, alias names and positions stay as they are.")
    S:Button(nil, "Copy to " .. info.label, function()
        local src = copyFrom
        StaticPopup_Show("GRAVITYUI_CONFIRM",
            ("Copy all settings from |cff30d1ff%s|r to |cff30d1ff%s|r?"):format(UF.INFO[src].label, info.label),
            nil, { fn = function()
                UF:CopyUnitSettings(src, unit)
                GUI:NotifySettingsChanged()
            end })
    end, "primary")
end

function B.Frame(L, unit)
    local info = UF.INFO[unit]
    local udb = UF:UnitDB(unit)
    local function R() UF:Refresh(unit) end

    local S = L:Section("Frame")
    S:Toggle("Enable " .. info.label .. " frame", Get(udb, "enabled"), Set(udb, "enabled", Reload),
        "When disabled, Blizzard's default frame is used (reload). Global name: " .. info.name)
    S:Dropdown("Tooltip", TOOLTIP_MODES, Get(udb, "tooltip"), Set(udb, "tooltip"))
    S:Slider("Width", 40, 600, 1, Get(udb, "width"), Set(udb, "width", R))
    S:Slider("Height", 10, 150, 1, Get(udb, "height"), Set(udb, "height", R))
    S:Slider("Health bar opacity", 0.1, 1, 0.05, Get(udb, "healthOpacity"), Set(udb, "healthOpacity", R))
    S:Toggle("Reverse health fill", Get(udb, "healthReverse"), Set(udb, "healthReverse", R))
    if unit == "player" then
        S:Toggle("Fade out of combat", Get(udb.oocFade, "enabled"), Set(udb.oocFade, "enabled", R),
            "Fades the frame while out of combat and without a target.")
        S:Slider("Faded opacity", 0, 1, 0.05, Get(udb.oocFade, "alpha"), Set(udb.oocFade, "alpha", R))
    else
        S:Slider("Out of range opacity", 0.1, 1, 0.05, Get(udb, "rangeAlpha"), Set(udb, "rangeAlpha", R))
    end

    local b = udb.border
    S = L:Section("Border")
    S:Slider("Border size (pixels)", 0, 4, 1, Get(b, "size"), Set(b, "size", R))
    S:Dropdown("Border color", BORDER_COLORS, Get(b, "color"), Set(b, "color", R))
    S:Color("Custom border color", CGet(b, "customColor"), CSet(b, "customColor", R))
    if unit ~= "player" then
        S:Toggle("Color by classification", Get(b, "classification"), Set(b, "classification", R),
            "Elite, rare and boss units get a colored border (colors on the General tab).")
    end

    local hv = udb.hover
    S = L:Section("Mouseover")
    S:Toggle("Hover effect", Get(hv, "enabled"), Set(hv, "enabled", R))
    S:Dropdown("Style", HOVER_STYLES, Get(hv, "style"), Set(hv, "style", R))
    S:Dropdown("Color", COLOR_MODES, Get(hv, "color"), Set(hv, "color", R))
    S:Color("Custom color", CGet(hv, "customColor"), CSet(hv, "customColor", R))
    S:Slider("Highlight strength", 0.02, 0.6, 0.02, Get(hv, "alpha"), Set(hv, "alpha", R))

    local p = udb.power
    S = L:Section("Power Bar")
    S:Toggle("Show power bar", Get(p, "enabled"), Set(p, "enabled", R))
    S:Dropdown("Position", TOP_BOTTOM, Get(p, "position"), Set(p, "position", R))
    S:Slider("Height", 1, 40, 1, Get(p, "height"), Set(p, "height", R))
    S:Slider("Opacity", 0.1, 1, 0.05, Get(p, "opacity"), Set(p, "opacity", R))
    S:Toggle("Reverse fill", Get(p, "reverse"), Set(p, "reverse", R))
end

function B.Texts(L, unit)
    local udb = UF:UnitDB(unit)
    local function R() UF:Refresh(unit) end
    TextSection(L, "Left Text", udb.texts.left, R)
    TextSection(L, "Right Text", udb.texts.right, R)
    TextSection(L, "Center Text", udb.texts.center, R)
    TextSection(L, "Power Bar Text", udb.powerText, R)
end

function B.Icons(L, unit)
    local udb = UF:UnitDB(unit)
    local function R() UF:Refresh(unit) end

    local pt = udb.portrait
    local S = L:Section("Portrait")
    S:Dropdown("Portrait", PORTRAIT_MODES, Get(pt, "mode"), Set(pt, "mode", R))
    S:Dropdown("Side", LEFT_RIGHT, Get(pt, "side"), Set(pt, "side", R))
    S:Slider("Gap to frame", -10, 20, 1, Get(pt, "gap"), Set(pt, "gap", R))

    S = L:Section("Raid Marker")
    IndicatorRows(S, udb.raidMarker, R, "Raid marker")
    if udb.leader and unit ~= "targettarget" and unit ~= "pet" then
        S = L:Section("Leader Icon")
        IndicatorRows(S, udb.leader, R, "Leader icon")
    end
    if udb.role and unit ~= "pet" then
        local rc = udb.role
        S = L:Section("Role Icon")
        IndicatorRows(S, rc, R, "Role icon")
        S:Dropdown("Style", Items((function()
            local t = {}
            for _, e in ipairs(GUI.Colors.ROLE_STYLES) do t[#t + 1] = { e.value, e.text } end
            return t
        end)()), Get(rc, "style"), Set(rc, "style", R),
            "Shown in groups only. \"GravityUI\" icons can be colored; the Blizzard styles keep their own colors.")
        S:Dropdown("Color", GUI.Colors.ROLE_COLOR_MODES, Get(rc, "color"), Set(rc, "color", R),
            "\"Role colors\" = Global Settings > Colors > Role colors.")
        S:Toggle("Show for tanks", Get(rc, "tank"), Set(rc, "tank", R))
        S:Toggle("Show for healers", Get(rc, "healer"), Set(rc, "healer", R))
        S:Toggle("Show for damage", Get(rc, "dps"), Set(rc, "dps", R))
        S:Toggle("Hide in combat", Get(rc, "hideInCombat"), Set(rc, "hideInCombat", R))
        S:Color("Tank color", CGet(rc, "tankColor"), CSet(rc, "tankColor", R), false, "Used with Color = Custom.")
        S:Color("Healer color", CGet(rc, "healerColor"), CSet(rc, "healerColor", R), false, "Used with Color = Custom.")
        S:Color("Damage color", CGet(rc, "dpsColor"), CSet(rc, "dpsColor", R), false, "Used with Color = Custom.")
    end
    if unit == "player" then
        local c = udb.combat
        S = L:Section("Combat Indicator")
        IndicatorRows(S, c, R, "Combat icon")
        S:Dropdown("Style", COMBAT_STYLES, Get(c, "style"), Set(c, "style", R))
        S:Color("Dot color", CGet(c, "color"), CSet(c, "color", R))

        local r = udb.resting
        S = L:Section("Resting Indicator")
        IndicatorRows(S, r, R, "Resting icon")
        S:Dropdown("Style", RESTING_STYLES, Get(r, "style"), Set(r, "style", R))
        S:Color("Text color", CGet(r, "color"), CSet(r, "color", R))
        S:Toggle("Pulse animation", Get(r, "pulse"), Set(r, "pulse", R))

        local cp = udb.classPower
        S = L:Section("Class Resource (runes, combo points ...)")
        S:Toggle("Show class resource", Get(cp, "enabled"), Set(cp, "enabled", R))
        S:Dropdown("Position", TOP_BOTTOM, Get(cp, "position"), Set(cp, "position", R))
        S:Slider("Height", 2, 30, 1, Get(cp, "height"), Set(cp, "height", R))
        S:Slider("Spacing", 0, 12, 1, Get(cp, "spacing"), Set(cp, "spacing", R))
        S:Slider("Gap to frame", -20, 40, 1, Get(cp, "offset"), Set(cp, "offset", R))
        S:Dropdown("Color", CP_COLORS, Get(cp, "colorMode"), Set(cp, "colorMode", R))
        S:Color("Custom color", CGet(cp, "customColor"), CSet(cp, "customColor", R))
    end
end

function B.Castbar(L, unit)
    local udb = UF:UnitDB(unit)
    local info = UF.INFO[unit]
    local cb = udb.castbar
    if not cb then return end
    local function R() UF:Refresh(unit) end
    local moverKey, frameKey = "Castbar_" .. unit, "UF_" .. unit
    local function Pos() return GUI:GetMoverPosition(moverKey) end
    local function Attached()
        local p = Pos()
        return p and p.rel == "mover:" .. frameKey
    end

    local S = L:Section("Castbar")
    S:Toggle("Enable castbar", Get(cb, "enabled"), Set(cb, "enabled", R))
    S:Toggle("Attach below " .. info.label .. " frame", function() return Attached() end,
        function(v)
            if v then GUI:AttachMover(moverKey, frameKey, "TOP", "BOTTOM", 0, -4 * GUI:Pixel(UIParent), true)
            else GUI:DetachMover(moverKey) end
        end,
        "Same as anchoring it to the frame in Edit Mode. Detached castbars are moved freely in Edit Mode.")
    S:Toggle("Same width as frame", function() local p = Pos() return p and p.matchWidth or false end,
        function(v)
            local p = Pos()
            if not p then return end
            p.matchWidth = v and true or nil
            GUI:SetMoverPosition(moverKey, p)
        end, "Only while the castbar is anchored to a frame.")
    S:Slider("Gap to frame", -20, 40, 1,
        function() local p = Pos() return (p and Attached()) and GUI.Utils.Round(-p.y / GUI:Pixel(UIParent)) or 4 end,
        function(v)
            local p = Pos()
            if not (p and Attached()) then return end
            p.y = -v * GUI:Pixel(UIParent)
            GUI:SetMoverPosition(moverKey, p)
        end, "Pixels between frame and castbar (only while attached).")
    local widthSlider = S:Slider("Width", 40, 700, 1, Get(cb, "width"), Set(cb, "width", R),
        "Locked while \"Same width as frame\" is active.")
    S:Slider("Height", 6, 80, 1, Get(cb, "height"), Set(cb, "height", R))
    S:Dropdown("Bar texture", StatusbarItems, Get(cb, "texture"), Set(cb, "texture", R))
    S:Toggle("Spell icon", Get(cb, "icon"), Set(cb, "icon", R))
    S:Dropdown("Icon side", LEFT_RIGHT, Get(cb, "iconSide"), Set(cb, "iconSide", R))
    S:Toggle("Spark", Get(cb, "spark"), Set(cb, "spark", R))
    S:Toggle("Reverse fill", Get(cb, "reverse"), Set(cb, "reverse", R))

    S = L:Section("Castbar Colors")
    S:Dropdown("Fill color", COLOR_MODES, Get(cb, "colorMode"), Set(cb, "colorMode", R))
    S:Color("Custom fill color", CGet(cb, "color"), CSet(cb, "color", R))
    if unit ~= "player" then
        S:Color("Not interruptible", CGet(cb, "lockedColor"), CSet(cb, "lockedColor", R))
    end
    S:Color("Interrupted / failed", CGet(cb, "failedColor"), CSet(cb, "failedColor", R))
    S:Slider("Show interrupted / failed for", 0, 2, 0.1, Get(cb, "failHold"), Set(cb, "failHold", R),
        "Seconds the red \"Interrupted\" / \"Failed\" bar stays visible. 0 = hide immediately.", "%.1f")
    S:Color("Background", CGet(cb, "bgColor"), CSet(cb, "bgColor", R))
    S:Slider("Background opacity", 0, 1, 0.05, Get(cb, "bgAlpha"), Set(cb, "bgAlpha", R))
    if unit == "player" then
        S:Toggle("Show latency", Get(cb, "latency"), Set(cb, "latency", R),
            "Marks the end of the cast that equals your latency (ping): from there you can already queue the next spell.")
        S:Color("Latency color",
            function() local c = cb.latencyColor or { 1, 0.2, 0.2, 0.35 } return c[1], c[2], c[3], c[4] or 0.35 end,
            function(r, g, b, a) cb.latencyColor = { r, g, b, a or 0.35 }; R() end,
            true)
        S:Toggle("Channel ticks", function() return cb.ticks ~= false end, Set(cb, "ticks", R),
            "Thin marks that split channeled spells (Mind Flay, Drain Life, Fists of Fury, ...) into their ticks.")
        S:Color("Tick color",
            function() local c = cb.tickColor or { 1, 1, 1, 0.6 } return c[1], c[2], c[3], c[4] or 0.6 end,
            function(r, g, b, a) cb.tickColor = { r, g, b, a or 0.6 }; R() end,
            true)
        S:Slider("Tick width", 1, 4, 1, function() return cb.tickWidth or 1 end, Set(cb, "tickWidth", R),
            "In physical pixels.", "%d px")
    end

    S = L:Section("Castbar Texts")
    local n, t = cb.name, cb.time
    S:Toggle("Spell name", Get(n, "show"), Set(n, "show", R))
    S:Toggle("Cast time", Get(t, "show"), Set(t, "show", R))
    S:Slider("Spell name size", 6, 30, 1, Get(n, "size"), Set(n, "size", R))
    S:Slider("Cast time size", 6, 30, 1, Get(t, "size"), Set(t, "size", R))
    S:Color("Spell name color", CGet(n, "color"), CSet(n, "color", R))
    S:Color("Cast time color", CGet(t, "color"), CSet(t, "color", R))
    S:Slider("Spell name X", -100, 100, 1, Get(n, "x"), Set(n, "x", R))
    S:Slider("Cast time X", -100, 100, 1, Get(t, "x"), Set(t, "x", R))
    S:Slider("Spell name Y", -40, 40, 1, Get(n, "y"), Set(n, "y", R))
    S:Slider("Cast time Y", -40, 40, 1, Get(t, "y"), Set(t, "y", R))
    S:Dropdown("Spell name font", FontItems, Get(n, "font"), Set(n, "font", R),
        "Override the global font for the spell name.")
    S:Dropdown("Cast time font", FontItems, Get(t, "font"), Set(t, "font", R),
        "Override the global font for the cast time.")
    S:Dropdown("Spell name outline", OUTLINES, Get(n, "outline"), Set(n, "outline", R))
    S:Dropdown("Cast time outline", OUTLINES, Get(t, "outline"), Set(t, "outline", R))

    if unit == "focus" then
        local fs = UF.db.focusSound
        S = L:Section("Cast Sound (kick alert)")
        S:Toggle("Play sound when focus casts", Get(fs, "enabled"), Set(fs, "enabled"),
            "Works even when the focus castbar is disabled.")
        S:Toggle("Only interruptible casts", Get(fs, "onlyInterruptible"), Set(fs, "onlyInterruptible"),
            "Skips casts that cannot be interrupted. In instances Blizzard may hide this information - then every cast plays the sound.")
        S:Dropdown("Sound", SoundItems, Get(fs, "sound"), function(v) fs.sound = v; UF:PlayFocusSound() end)
        S:Dropdown("Sound channel", CHANNELS, Get(fs, "channel"), Set(fs, "channel"))
        S:Button(nil, "Test sound", function() UF:PlayFocusSound() end)
    end

    AddRefresh(L, function()
        local p = Pos()
        W:SetEnabled(widthSlider, not (p and p.matchWidth and Attached()))
    end)
end

function B.Auras(L, unit)
    local udb = UF:UnitDB(unit)
    local function R() UF:Refresh(unit) end
    local function RB() UF:QueueAuraRebuild(unit) end
    B.Dispel(L, unit)
    AuraSection(L, "Debuffs", udb.debuffs, R, RB)
    AuraSection(L, "Buffs", udb.buffs, R, RB)
end

-- debuff type highlight (Elements.lua); visuals are rebuilt on change
function B.Dispel(L, unit)
    local dc = UF:UnitDB(unit).dispel
    if not dc then return end
    local function R() UF:Refresh(unit) end
    local S = L:Section("Dispel Highlight")
    S:Dropdown("Highlight debuffs", DISPEL_MODES, Get(dc, "mode"), Set(dc, "mode", R),
        "Colors the frame by debuff type (Magic, Curse, Disease, Poison, Bleed). \"Always\" shows every type on friendly units " ..
        "(on enemies these would mostly be your own damage over time effects). \"Only what I can dispel\" uses the dispels " ..
        "of your class and talents, so hostile units never light up.")
    S:Dropdown("Overlay", DISPEL_OVERLAY, Get(dc, "overlay"), Set(dc, "overlay", R),
        "\"Health fill only\" colors the current health, \"Whole bar\" the full bar.")
    S:Slider("Overlay opacity", 0.05, 1, 0.05, Get(dc, "alpha"), Set(dc, "alpha", R))
    S:Slider("Border (pixels)", 0, 6, 1, Get(dc, "border"), Set(dc, "border", R), "0 = no colored border.")
    if dc.icon then IndicatorRows(S, dc.icon, R, "Debuff type icon") end
    L:Text("Debuff type colors: Party & Raid > General > Look & Colors (shared with the group frames).")
end

-- Stance Text (player only). Changes apply directly (no secure frames involved).
function B.StanceText(L)
    local st = UF:UnitDB("player").stanceText
    if not st then return end
    local function R() UF:RefreshStanceText() end

    if not UF:StanceSupported() then
        L:Text("|cffffaa33This character has no stances, forms or auras|r - the stance text stays hidden. " ..
            "Supported: Druid forms, Warrior stances, Paladin auras, Rogue stealth, Shadowform, Metamorphosis.")
    end
    if not UF:UnitDB("player").enabled then
        L:Text("|cffff5555The Player frame is disabled.|r The stance text is part of it and only shows while the Player frame is enabled.")
    end

    local S = L:Section("Stance Text")
    S:Toggle("Enable stance text", Get(st, "enabled"), Set(st, "enabled", R),
        "Shows your current stance, shapeshift form, stealth or aura as text. Names come from the game (your client language).")
    S:Toggle("Only in combat", Get(st, "onlyCombat"), Set(st, "onlyCombat", R))
    S:Toggle("Hide in normal / caster form", Get(st, "hideNormal"), Set(st, "hideNormal", R),
        "When off, the text below is shown while no stance or form is active.")
    S:Edit("Normal form text", Get(st, "normalText"), Set(st, "normalText", R), false,
        "Shown without a stance / form when \"Hide in normal / caster form\" is off.")
    S:Dropdown("Bracket style", UF.STANCE_BRACKETS, Get(st, "bracketStyle"), Set(st, "bracketStyle", R))
    S:Toggle("Uppercase", Get(st, "upper"), Set(st, "upper", R))
    S:Toggle("Short names", Get(st, "shortNames"), Set(st, "shortNames", R),
        "Drops \"Form\", \"Stance\" and \"Aura\" from the name (English client only; other languages keep the full name).")
    S:Toggle("Preview", function() return UF.stancePreview or false end, function(v) UF:SetStancePreview(v) end,
        "Shows a sample text until you turn it off again. Edit Mode always shows the sample.")

    S = L:Section("Stance Text Look")
    S:Dropdown("Color", STANCE_COLORS, Get(st, "colorMode"), Set(st, "colorMode", R))
    S:Color("Custom color", CGet(st, "customColor"), CSet(st, "customColor", R), false, "Used when Color is set to Custom.")
    S:Slider("Font size", 6, 48, 1, Get(st, "size"), Set(st, "size", R))
    S:Dropdown("Font", FontItems, Get(st, "font"), Set(st, "font", R), "Override the global font for this text only.")
    S:Dropdown("Outline", OUTLINES, Get(st, "outline"), Set(st, "outline", R))

    S = L:Section("Stance Text Position")
    S:Toggle("Detach from frame", Get(st, "detached"), function(v) UF:SetStanceDetached(v) end,
        "Detached, the text gets its own element in Edit Mode (\"Player Stance Text\") and can be placed anywhere.")
    local strata = S:Dropdown("Frame strata", STRATAS, Get(st, "strata"), Set(st, "strata", R), "Only while detached.")
    local anchor = S:Dropdown("Anchor", PointItems, Get(st, "point"), Set(st, "point", R), "Point of the text (only while attached).")
    local relPoint = S:Dropdown("Relative point", PointItems, Get(st, "relPoint"), Set(st, "relPoint", R),
        "Point of the Player frame the text is attached to.")
    local ox = S:Slider("Offset X", -300, 300, 1, Get(st, "x"), Set(st, "x", R))
    local oy = S:Slider("Offset Y", -200, 200, 1, Get(st, "y"), Set(st, "y", R))
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end)

    AddRefresh(L, function()
        local d = st.detached and true or false
        W:SetEnabled(strata, d)
        for _, w in ipairs({ anchor, relPoint, ox, oy }) do W:SetEnabled(w, not d) end
    end)
end

function B.Aliases(L, unit, content, width)
    local udb = UF:UnitDB(unit)
    local S = L:Section("Alias Names (for other addons)")
    local status
    local function UpdateStatus() if status then status.text:SetText(AliasStatusText(unit)) end end
    local edit = S:Edit("Aliases (comma separated)",
        function() return table.concat(udb.aliases, ", ") end,
        function(v) UF:SetAliases(unit, ParseAliases(v)); UpdateStatus() end, true,
        "Some addons can only anchor to frames of known UIs (e.g. ElvUF_Player). Names listed here point to this frame. " ..
        "Only use this if you need it - some addons detect UIs by these names. Names used by a loaded addon are skipped.")
    for _, name in ipairs(UF.ALIAS_SUGGESTIONS[unit]) do
        S:Button(nil, "+ " .. name, function()
            local list = U.DeepCopy(udb.aliases)
            for _, nm in ipairs(list) do if nm == name then return end end
            list[#list + 1] = name
            UF:SetAliases(unit, list)
            edit:Refresh()
            UpdateStatus()
        end)
    end
    status = W:Label(content, AliasStatusText(unit), 11, "textDim", width - 28)
    L:Add(status)
    AddRefresh(L, UpdateStatus)
end

-- builds a tab from a list of builders
local function Tab(unit, ...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L, unit, content, width) end
        return L
    end
end

-- Options window: everything for one frame in one tab
-- Options window: one tab per frame, split into short sub-tabs
-- (same grouping as the Edit Mode panel)
local function UnitSubtabs(unit)
    local list = {
        { key = "frame", label = "Frame", build = Tab(unit, B.Frame) },
        { key = "texts", label = "Texts", build = Tab(unit, B.Texts) },
        { key = "icons", label = "Icons", build = Tab(unit, B.Icons) },
    }
    if unit == "player" then
        list[#list + 1] = { key = "stance", label = "Stance Text", build = Tab(unit, B.StanceText) }
    end
    if GUI.defaults.profile.unitframes.units[unit].castbar then   -- (runs at load: use defaults)
        list[#list + 1] = { key = "castbar", label = "Castbar", build = Tab(unit, B.Castbar) }
    end
    list[#list + 1] = { key = "auras", label = "Auras", build = Tab(unit, B.Auras) }
    list[#list + 1] = { key = "copy", label = "Copy & Aliases", build = Tab(unit, B.Copy, B.Aliases) }
    return list
end

-- Edit Mode panel tabs (registered by the module when the movers exist)
function UF:EditTabs(unit)
    local tabs = {
        { key = "frame", label = "Frame", build = Tab(unit, B.Frame) },
        { key = "texts", label = "Texts", build = Tab(unit, B.Texts) },
        { key = "icons", label = "Icons", build = Tab(unit, B.Icons) },
        { key = "auras", label = "Auras", build = Tab(unit, B.Auras) },
        { key = "copy",  label = "Copy",  build = Tab(unit, B.Copy) },
    }
    if unit == "player" then
        table.insert(tabs, 4, { key = "stance", label = "Stance", build = Tab(unit, B.StanceText) })
    end
    return tabs
end

-- Edit Mode panel of the detached stance text (same builder)
function UF:StanceEditTabs()
    return {
        { key = "stance", label = "Stance Text", build = Tab("player", B.StanceText) },
    }
end

function UF:CastbarEditTabs(unit)
    return {
        { key = "castbar", label = "Castbar", build = Tab(unit, B.Castbar) },
    }
end

GUI.Options:RegisterPage({
    key = "unitframes", label = "Unit Frames", order = 10, group = "Modules",
    module = "UnitFrames",
    desc = "Player, Target, Target of Target and Focus frames with castbars.",
    keywords = "player target focus castbar health power alias elvuf kick sound portrait runes combo resting tooltip hover stance form shapeshift stealth aura",
    tabs = {
        { key = "general",      label = "General",          build = BuildGeneral },
        { key = "player",       label = "Player",           subtabs = UnitSubtabs("player") },
        { key = "target",       label = "Target",           subtabs = UnitSubtabs("target") },
        { key = "targettarget", label = "Target of Target", subtabs = UnitSubtabs("targettarget") },
        { key = "focus",        label = "Focus",            subtabs = UnitSubtabs("focus") },
        { key = "pet",          label = "Pet",              subtabs = UnitSubtabs("pet") },
    },
})
