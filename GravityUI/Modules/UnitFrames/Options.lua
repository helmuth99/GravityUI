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

-- Cooldown Manager > Resources class resource bar (read lazily: other module)
local function CDMRes()
    local CDM = GUI:GetModule("CooldownManager")
    return CDM and CDM.RES
end
local function CDMClassRes()
    local RES = CDMRes()
    return RES and RES.BarDB and RES:BarDB("classres")
end

-------------------------------------------------------------------------------
-- Reusable section builders
-------------------------------------------------------------------------------
local function TextSection(L, title, cfg, R)
    local S = L:Section(title)
    S:Dropdown("Content", TextItems, Get(cfg, "content"), Set(cfg, "content", R))
    S:Dropdown("Color", TEXT_COLORS, Get(cfg, "color"), Set(cfg, "color", R))
    S:Slider("Font size", 6, 32, 1, Get(cfg, "size"), Set(cfg, "size", R))
    S:DependsOn(S:Color("Custom color", CGet(cfg, "customColor"), CSet(cfg, "customColor", R), false, "Used when Color is set to Custom."),
        function() return cfg.color == "custom" end)
    S:Slider("Offset X", -200, 200, 1, Get(cfg, "x"), Set(cfg, "x", R))
    S:Slider("Offset Y", -100, 100, 1, Get(cfg, "y"), Set(cfg, "y", R))
    S:Dropdown("Font", FontItems, Get(cfg, "font"), Set(cfg, "font", R),
        "Override the global font for this text only.")
    S:Dropdown("Outline", OUTLINES, Get(cfg, "outline"), Set(cfg, "outline", R))
end

local function IndicatorRows(S, cfg, R, label)
    S:Toggle("Show " .. label, Get(cfg, "enabled"), Set(cfg, "enabled", R))
    local on = function() return cfg.enabled end
    S:DependsOn(S:Slider(label .. " size", 6, 48, 1, Get(cfg, "size"), Set(cfg, "size", R), nil, W.PX), on)
    S:DependsOn(S:Dropdown(label .. " anchor", PointItems, Get(cfg, "point"), Set(cfg, "point", R)), on)
    S:Skip()
    S:DependsOn(S:Slider(label .. " offset X", -200, 200, 1, Get(cfg, "x"), Set(cfg, "x", R)), on)
    S:DependsOn(S:Slider(label .. " offset Y", -100, 100, 1, Get(cfg, "y"), Set(cfg, "y", R)), on)
    return on
end

local function AuraSection(L, title, cfg, R, RB)
    -- structural aura settings rebuild the aura container live (RB), no reload
    local S = L:Section(title)
    local on = function() return cfg.enabled end
    local dur = function() return cfg.enabled and cfg.duration end
    S:Toggle("Enable", Get(cfg, "enabled"), Set(cfg, "enabled", RB))
    S:DependAll(on,
        S:Toggle("Only mine", Get(cfg, "onlyPlayer"), Set(cfg, "onlyPlayer", RB),
            "Only show auras you applied yourself."),
        S:Slider("Icon size", 12, 60, 1, Get(cfg, "size"), Set(cfg, "size", RB), nil, W.PX),
        S:Slider("Max icons", 1, 40, 1, Get(cfg, "max"), Set(cfg, "max", RB)),
        S:Slider("Icons per row", 0, 20, 1, function() return tonumber(cfg.perRow) or 0 end, Set(cfg, "perRow", RB),
            "After this many icons a new row starts (e.g. 3: icons 4-6 in the second row). 0 = automatic: as wide as "
                .. "the frame above / below it, one row beside it.", function(v) return v == 0 and "Auto" or tostring(v) end),
        S:Dropdown("Row position", Items({ { "TOP", "Above the frame" }, { "BOTTOM", "Below the frame" }, { "LEFT", "Left of the frame" }, { "RIGHT", "Right of the frame" } }),
            Get(cfg, "anchor"), Set(cfg, "anchor", RB), "Where the aura rows sit. Left / right: rows growing away from the frame (more rows with \"Icons per row\")."),
        S:Dropdown("Grow direction", Items({ { "RIGHT", "Right" }, { "LEFT", "Left" } }), Get(cfg, "growth"), Set(cfg, "growth", RB)),
        S:Slider("Spacing", 0, 12, 1, Get(cfg, "spacing"), Set(cfg, "spacing", RB), nil, W.PX),
        S:Toggle("Duration text", Get(cfg, "duration"), Set(cfg, "duration", RB)))
    S:DependsOn(S:Dropdown("Rows grow", Items({ { "DOWN", "Down" }, { "UP", "Up" } }),
        function() return cfg.rowGrow or "DOWN" end, Set(cfg, "rowGrow", RB),
        "Left / right of the frame with more than one row: the next rows below the first (first row at the top "
            .. "of the frame) or above it (first row at the bottom). Above / below the frame the rows always grow "
            .. "away from it."),
        function() return cfg.enabled and (cfg.anchor == "LEFT" or cfg.anchor == "RIGHT") and (tonumber(cfg.perRow) or 0) > 0 end)
    S:DependAll(dur,
        S:Slider("Duration font size", 6, 20, 1, Get(cfg, "durationSize"), Set(cfg, "durationSize", RB)),
        S:Dropdown("Duration format", GUI.Utils.AURA_DURATION_FORMATS, Get(cfg, "durationFormat"), Set(cfg, "durationFormat", RB),
            "Number only: 9 under a minute and a half, then 2m / 2h."),
        S:Dropdown("Duration position", PointItems, Get(cfg, "durationPoint"), Set(cfg, "durationPoint", RB), "Where the duration sits on the icon."))
    S:DependAll(on,
        S:Dropdown("Stack position", PointItems, Get(cfg, "stackPoint"), Set(cfg, "stackPoint", RB), "Where the stack count sits on the icon."),
        S:Slider("Stack font size", 6, 20, 1, Get(cfg, "stackSize"), Set(cfg, "stackSize", RB)),
        S:Slider("Offset X", -200, 200, 1, Get(cfg, "x"), Set(cfg, "x", R)),
        S:Slider("Offset Y", -100, 100, 1, Get(cfg, "y"), Set(cfg, "y", R)),
        S:Dropdown("Font", FontItems, Get(cfg, "font"), Set(cfg, "font", RB),
            "Font of the duration and stack texts (overrides the global font)."),
        S:Dropdown("Outline", OUTLINES, Get(cfg, "outline"), Set(cfg, "outline", RB)))
end

-------------------------------------------------------------------------------
-- General tab
-------------------------------------------------------------------------------
local function BuildGeneral(content, width)
    local L = W:Layout(content, width)
    local db = UF.db
    local function RA() UF:RefreshAll() end

    local S = L:Section("Preview")
    S:Toggle("Preview", function() return UF.testMode end, function(v) UF:SetTestMode(v) end,
        "Test mode: shows Target, Target of Target, Focus, Focus Target, Boss and Arena frames with your character plus test casts until you turn it off. Also active in Edit Mode.")
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, "primary")
    L:Text("Hiding the unit frames in vehicles and pet battles: Quality of Life > Autohide > \"Hide UI in minigames\".")

    S = L:Section("Health Bar")
    S:Dropdown("Health color", HEALTH_MODES, Get(db, "healthColorMode"), Set(db, "healthColorMode", RA))
    S:Toggle("Smooth bars", Get(db, "smooth"), Set(db, "smooth", RA), "Animate health and power changes.")
    S:Dropdown("Status in health texts", {
        { value = "auto",   text = "Auto (not with a Status text)" },
        { value = "always", text = "Always" },
        { value = "never",  text = "Never" },
    }, Get(db, "healthStatus"), Set(db, "healthStatus", RA),
        "Health texts show \"Dead\", \"Ghost\" or \"Offline\" instead of the value. Auto: only on frames that have no "
        .. "text slot with \"Status\" - otherwise they show 0 / 0% and the Status text shows the word once.")
    S:DependsOn(S:Color("Dark bar color", CGet(db, "darkHealthColor"), CSet(db, "darkHealthColor", RA), false, "Fill color in the dark modes."),
        function() return db.healthColorMode == "dark" or db.healthColorMode == "darkgrey" end)
    S:DependsOn(S:Color("Missing health color", CGet(db, "missingHealthColor"), CSet(db, "missingHealthColor", RA), false,
        "Missing part in \"Dark - gray missing health\"."), function() return db.healthColorMode == "darkgrey" end)
    S:DependsOn(S:Color("Custom health color", CGet(db, "customHealthColor"), CSet(db, "customHealthColor", RA), false,
        "Used when Health color is set to Custom color."), function() return db.healthColorMode == "custom" end)

    -- shared builder (Core\Absorbs.lua): same options as Party & Raid / Nameplates
    GUI.Absorbs.BuildOptions(L, function() return UF:AbsorbCfg() end, RA)

    local cc = db.classificationColors
    S = L:Section("Classification Border Colors")
    S:Color("Elite", CGet(cc, "elite"), CSet(cc, "elite", RA), false,
        "Used when \"Color by classification\" is on (frame tabs > Frame > Border).")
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
    local function AddSource(other)
        if other ~= unit and UF.INFO[other] then
            copyFrom = copyFrom or other
            others[#others + 1] = { value = other, text = UF.INFO[other].label }
        end
    end
    for _, other in ipairs(UF.UNITS) do AddSource(other) end
    -- boss / arena frames (groups) are sources and targets too
    for _, g in ipairs(UF.GROUP_KEYS or {}) do AddSource(g) end
    local S = L:Section("Copy Settings")
    S:Dropdown("Copy settings from", others, function() return copyFrom end, function(v) copyFrom = v end,
        "Copies size, bars, texts, colors, castbar, auras and icons. Enable state, alias names and positions stay as they are.")
    S:Button(nil, "Copy to " .. info.label, function()
        local src = copyFrom
        W:Confirm(("Copy all settings from |cff30d1ff%s|r to |cff30d1ff%s|r?"):format(UF.INFO[src].label, info.label),
            function()
                UF:CopyUnitSettings(src, unit)
                GUI:NotifySettingsChanged()
            end)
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
    S:Slider("Width", 40, 600, 1, Get(udb, "width"), Set(udb, "width", R), nil, W.PX)
    S:Slider("Height", 10, 150, 1, Get(udb, "height"), Set(udb, "height", R), nil, W.PX)
    S:Slider("Health bar opacity", 0.1, 1, 0.05, Get(udb, "healthOpacity"), Set(udb, "healthOpacity", R), nil, W.PCT)
    S:Toggle("Reverse health fill", Get(udb, "healthReverse"), Set(udb, "healthReverse", R))
    if unit == "player" then
        S:Toggle("Fade out of combat", Get(udb.oocFade, "enabled"), Set(udb.oocFade, "enabled", R),
            "Fades the frame while out of combat and without a target.")
        S:DependsOn(S:Slider("Faded opacity", 0, 1, 0.05, Get(udb.oocFade, "alpha"), Set(udb.oocFade, "alpha", R), nil, W.PCT),
            function() return udb.oocFade.enabled end)
    else
        S:Slider("Out of range opacity", 0.1, 1, 0.05, Get(udb, "rangeAlpha"), Set(udb, "rangeAlpha", R), nil, W.PCT)
    end
    local grp = UF.GROUPS[unit]
    if grp then
        local w = grp.word
        S = L:Section(grp.label)
        S:Dropdown("Growth direction", Items({ { "DOWN", "Down" }, { "UP", "Up" } }), Get(udb, "growth"), Set(udb, "growth", R),
            w .. "1 sits at the top (down) or at the bottom (up). All five share these settings.")
        S:Slider("Spacing", 0, 60, 1, Get(udb, "spacing"), Set(udb, "spacing", R), "Space between a castbar and the next " .. w .. " frame.", W.PX)
        S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, nil,
            "Edit Mode shows all five " .. w .. " frames (with your character as sample) and lets you move them.")
    end

    local b = udb.border
    S = L:Section("Border")
    S:Slider("Border size", 0, 4, 1, Get(b, "size"), Set(b, "size", R), nil, W.PX)
    S:Dropdown("Border color", BORDER_COLORS, Get(b, "color"), Set(b, "color", R))
    S:DependsOn(S:Color("Custom border color", CGet(b, "customColor"), CSet(b, "customColor", R)),
        function() return b.color == "custom" end)
    if unit ~= "player" then
        S:Toggle("Color by classification", Get(b, "classification"), Set(b, "classification", R),
            "Elite, rare and boss units get a colored border (colors on the General tab).")
    end

    local hv = udb.hover
    S = L:Section("Mouseover")
    S:Toggle("Hover effect", Get(hv, "enabled"), Set(hv, "enabled", R))
    local hvOn = function() return hv.enabled end
    S:DependAll(hvOn,
        S:Dropdown("Style", HOVER_STYLES, Get(hv, "style"), Set(hv, "style", R)),
        S:Dropdown("Color", COLOR_MODES, Get(hv, "color"), Set(hv, "color", R)))
    S:DependsOn(S:Color("Custom color", CGet(hv, "customColor"), CSet(hv, "customColor", R), false, "Used when Color is set to Custom."),
        function() return hv.enabled and hv.color == "custom" end)
    S:DependsOn(S:Slider("Highlight strength", 0.02, 0.6, 0.02, Get(hv, "alpha"), Set(hv, "alpha", R),
        "Opacity of the highlight (styles with highlight only).", W.PCT),
        function() return hv.enabled and hv.style ~= "border" end)

    local p = udb.power
    S = L:Section("Power Bar")
    S:Toggle("Show power bar", Get(p, "enabled"), Set(p, "enabled", R))
    S:DependAll(function() return p.enabled end,
        S:Dropdown("Position", TOP_BOTTOM, Get(p, "position"), Set(p, "position", R)),
        S:Slider("Height", 1, 40, 1, Get(p, "height"), Set(p, "height", R), nil, W.PX),
        S:Slider("Opacity", 0.1, 1, 0.05, Get(p, "opacity"), Set(p, "opacity", R), nil, W.PCT),
        S:Toggle("Reverse fill", Get(p, "reverse"), Set(p, "reverse", R)))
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
    S:DependAll(function() return pt.mode ~= "none" end,
        S:Dropdown("Side", LEFT_RIGHT, Get(pt, "side"), Set(pt, "side", R)),
        S:Slider("Gap to frame", -10, 20, 1, Get(pt, "gap"), Set(pt, "gap", R), nil, W.PX))

    S = L:Section("Raid Marker")
    IndicatorRows(S, udb.raidMarker, R, "Raid marker")
    if udb.leader and unit ~= "targettarget" and unit ~= "focustarget" and unit ~= "pet" and not UF.GROUPS[unit] then
        S = L:Section("Leader Icon")
        IndicatorRows(S, udb.leader, R, "Leader icon")
    end
    if udb.role and unit ~= "pet" and not UF.GROUPS[unit] then
        local rc = udb.role
        S = L:Section("Role Icon")
        local on = IndicatorRows(S, rc, R, "Role icon")
        S:DependAll(on,
            S:Dropdown("Style", Items((function()
                local t = {}
                for _, e in ipairs(GUI.Colors.ROLE_STYLES) do t[#t + 1] = { e.value, e.text } end
                return t
            end)()), Get(rc, "style"), Set(rc, "style", R),
                "Shown in groups only. \"GravityUI\" icons can be colored; the Blizzard styles keep their own colors."),
            S:Dropdown("Color", GUI.Colors.ROLE_COLOR_MODES, Get(rc, "color"), Set(rc, "color", R),
                "\"Role colors\" = Global Settings > Colors > Role colors."),
            S:Toggle("Show for tanks", Get(rc, "tank"), Set(rc, "tank", R)),
            S:Toggle("Show for healers", Get(rc, "healer"), Set(rc, "healer", R)),
            S:Toggle("Show for damage", Get(rc, "dps"), Set(rc, "dps", R)),
            S:Toggle("Hide in combat", Get(rc, "hideInCombat"), Set(rc, "hideInCombat", R)))
        S:DependAll(function() return rc.enabled and rc.color == "custom" end,
            S:Color("Tank color", CGet(rc, "tankColor"), CSet(rc, "tankColor", R), false, "Used with Color = Custom."),
            S:Color("Healer color", CGet(rc, "healerColor"), CSet(rc, "healerColor", R), false, "Used with Color = Custom."),
            S:Color("Damage color", CGet(rc, "dpsColor"), CSet(rc, "dpsColor", R), false, "Used with Color = Custom."))
    end
    if unit == "player" then
        local c = udb.combat
        S = L:Section("Combat Indicator")
        local cOn = IndicatorRows(S, c, R, "Combat icon")
        S:DependsOn(S:Dropdown("Style", COMBAT_STYLES, Get(c, "style"), Set(c, "style", R)), cOn)
        S:DependsOn(S:Color("Dot color", CGet(c, "color"), CSet(c, "color", R), false, "Used with the \"Glowing dot\" style."),
            function() return c.enabled and c.style == "dot" end)

        local r = udb.resting
        S = L:Section("Resting Indicator")
        local rOn = IndicatorRows(S, r, R, "Resting icon")
        S:DependsOn(S:Dropdown("Style", RESTING_STYLES, Get(r, "style"), Set(r, "style", R)), rOn)
        S:DependsOn(S:Color("Text color", CGet(r, "color"), CSet(r, "color", R), false, "Used with the \"zzz\" text style."),
            function() return r.enabled and r.style == "text" end)
        S:DependsOn(S:Toggle("Pulse animation", Get(r, "pulse"), Set(r, "pulse", R)), rOn)

        local cp = udb.classPower
        local cpOn = function() return cp.enabled end
        S = L:Section("Class Resource")
        S:Toggle("Show class resource", Get(cp, "enabled"), Set(cp, "enabled", R),
            "Runes, combo points, holy power, chi, soul shards, essence ... attached to the Player frame.")
        S:DependAll(cpOn,
            S:Dropdown("Position", TOP_BOTTOM, Get(cp, "position"), Set(cp, "position", R)),
            S:Slider("Height", 2, 30, 1, Get(cp, "height"), Set(cp, "height", R), nil, W.PX),
            S:Slider("Spacing", 0, 12, 1, Get(cp, "spacing"), Set(cp, "spacing", R), nil, W.PX),
            S:Slider("Gap to frame", -20, 40, 1, Get(cp, "offset"), Set(cp, "offset", R), nil, W.PX),
            S:Dropdown("Color", CP_COLORS, Get(cp, "colorMode"), Set(cp, "colorMode", R)))
        S:DependsOn(S:Color("Custom color", CGet(cp, "customColor"), CSet(cp, "customColor", R), false, "Used when Color is set to Custom."),
            function() return cp.enabled and cp.colorMode == "custom" end)
        -- the Cooldown Manager's resource bars can show the class resource as well
        S:DependsOn(S:Button(nil, "Turn off Resources class resource", function()
            local d = CDMClassRes()
            if not d then return end
            d.enabled = false
            local RES = CDMRes()
            RES:Resolve()
            RES:QueueRefresh()
            GUI:NotifySettingsChanged()
        end, nil, "Turns off the class resource bar of Cooldown Manager > Resources, so it is not shown twice."),
            function() local d = CDMClassRes() return d and d.enabled end)
        L:Text("Cooldown Manager > Resources can show the class resource too (next to the cooldown icons). " ..
            "Use one of the two to avoid seeing it twice.")
    end
    if unit == "arena" then B.ArenaIcons(L, unit) end
end

-- arena: spec icon, PvP trinket, arena preparation (Arena.lua)
function B.ArenaIcons(L, unit)
    local udb = UF:UnitDB(unit)
    local sc, tc, pc = udb.specIcon, udb.trinket, udb.prep
    if not (sc and tc and pc) then return end
    local function R() UF:Refresh(unit) end

    local S = L:Section("Specialization Icon")
    S:Toggle("Show specialization icon", Get(sc, "enabled"), Set(sc, "enabled", R),
        "The opponent's specialization icon, already known before the gates open.")
    S:DependAll(function() return sc.enabled end,
        S:Dropdown("Side", LEFT_RIGHT, Get(sc, "side"), Set(sc, "side", R),
            "Auras on the same side of the frame move outwards to make room."),
        S:Slider("Gap to frame", -10, 20, 1, Get(sc, "gap"), Set(sc, "gap", R), nil, W.PX),
        S:Toggle("Class icon as fallback", function() return sc.classFallback ~= false end, Set(sc, "classFallback", R),
            "Shows the class icon while the specialization is unknown."))

    S = L:Section("PvP Trinket")
    S:Toggle("Show trinket cooldown", Get(tc, "enabled"), Set(tc, "enabled", R),
        "The opponent's PvP trinket / crowd control breaker with its cooldown, as far as the game reports it. "
        .. "Stays hidden while the game keeps these values hidden (secret).")
    S:DependAll(function() return tc.enabled end,
        S:Dropdown("Side", LEFT_RIGHT, Get(tc, "side"), Set(tc, "side", R),
            "Next to the specialization icon when both are on the same side."),
        S:Slider("Gap", -10, 20, 1, Get(tc, "gap"), Set(tc, "gap", R), nil, W.PX))
    if not UF:ArenaTrinketSupported() then
        L:Text("|cffffaa33This client has no arena trinket information|r - the trinket icon stays hidden.")
    end

    S = L:Section("Arena Preparation")
    S:Toggle("Show specializations before the gates open", Get(pc, "enabled"), Set(pc, "enabled", R),
        "While waiting for the gates the frames show the opponents' specialization names in class color.")
    S:DependsOn(S:Slider("Font size", 6, 24, 1, Get(pc, "size"), Set(pc, "size", R)), function() return pc.enabled end)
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

    local cbOn = function() return cb.enabled end
    local S = L:Section("Castbar")
    S:Toggle("Enable castbar", Get(cb, "enabled"), Set(cb, "enabled", R))
    if UF.GROUPS[unit] then
        -- boss / arena castbars hang below their frame, as wide as the frame
        S:DependsOn(S:Slider("Gap to frame", 0, 30, 1, function() return cb.gap or 3 end, Set(cb, "gap", R), nil, W.PX), cbOn)
    else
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
    S:DependsOn(S:Slider("Gap to frame", -20, 40, 1,
        function() local p = Pos() return (p and Attached()) and GUI.Utils.Round(-p.y / GUI:Pixel(UIParent)) or 4 end,
        function(v)
            local p = Pos()
            if not (p and Attached()) then return end
            p.y = -v * GUI:Pixel(UIParent)
            GUI:SetMoverPosition(moverKey, p)
        end, "Space between frame and castbar (only while attached).", W.PX), Attached)
    S:DependsOn(S:Slider("Width", 40, 700, 1, Get(cb, "width"), Set(cb, "width", R),
        "Locked while \"Same width as frame\" is active.", W.PX),
        function() local p = Pos() return not (p and p.matchWidth and Attached()) end)
    end
    S:DependAll(cbOn,
        S:Slider("Height", 6, 80, 1, Get(cb, "height"), Set(cb, "height", R), nil, W.PX),
        S:Dropdown("Bar texture", StatusbarItems, Get(cb, "texture"), Set(cb, "texture", R)),
        S:Toggle("Spell icon", Get(cb, "icon"), Set(cb, "icon", R)))
    S:DependsOn(S:Dropdown("Icon side", LEFT_RIGHT, Get(cb, "iconSide"), Set(cb, "iconSide", R)),
        function() return cb.enabled and cb.icon end)
    S:DependAll(cbOn,
        S:Toggle("Spark", Get(cb, "spark"), Set(cb, "spark", R)),
        S:Toggle("Reverse fill", Get(cb, "reverse"), Set(cb, "reverse", R)))

    S = L:Section("Castbar Colors")
    S:DependsOn(S:Dropdown("Fill color", COLOR_MODES, Get(cb, "colorMode"), Set(cb, "colorMode", R)), cbOn)
    S:DependsOn(S:Color("Custom fill color", CGet(cb, "color"), CSet(cb, "color", R), false, "Used when Fill color is set to Custom."),
        function() return cb.enabled and cb.colorMode == "custom" end)
    if unit ~= "player" then
        S:DependsOn(S:Color("Not interruptible", CGet(cb, "lockedColor"), CSet(cb, "lockedColor", R)), cbOn)
    end
    S:DependAll(cbOn,
        S:Color("Interrupted / failed", CGet(cb, "failedColor"), CSet(cb, "failedColor", R)),
        S:Slider("Hold failed casts", 0, 2, 0.1, Get(cb, "failHold"), Set(cb, "failHold", R),
            "How long the red \"Interrupted\" / \"Failed\" bar stays visible. 0 = hide immediately.", W.SEC),
        S:Color("Background", CGet(cb, "bgColor"), CSet(cb, "bgColor", R)),
        S:Slider("Background opacity", 0, 1, 0.05, Get(cb, "bgAlpha"), Set(cb, "bgAlpha", R), nil, W.PCT))
    if unit == "player" then
        S:DependsOn(S:Toggle("Show latency", Get(cb, "latency"), Set(cb, "latency", R),
            "Marks the end of the cast that equals your latency (ping): from there you can already queue the next spell."), cbOn)
        S:DependsOn(S:Color("Latency color",
            function() local c = cb.latencyColor or { 1, 0.2, 0.2, 0.35 } return c[1], c[2], c[3], c[4] or 0.35 end,
            function(r, g, b, a) cb.latencyColor = { r, g, b, a or 0.35 }; R() end,
            true), function() return cb.enabled and cb.latency end)
        S:DependsOn(S:Toggle("Channel ticks", function() return cb.ticks ~= false end, Set(cb, "ticks", R),
            "Thin marks that split channeled spells (Mind Flay, Drain Life, Fists of Fury, ...) into their ticks."), cbOn)
        local ticksOn = function() return cb.enabled and cb.ticks ~= false end
        S:DependAll(ticksOn,
            S:Color("Tick color",
                function() local c = cb.tickColor or { 1, 1, 1, 0.6 } return c[1], c[2], c[3], c[4] or 0.6 end,
                function(r, g, b, a) cb.tickColor = { r, g, b, a or 0.6 }; R() end,
                true),
            S:Slider("Tick width", 1, 4, 1, function() return cb.tickWidth or 1 end, Set(cb, "tickWidth", R),
                "In physical pixels.", W.PX))
    end

    S = L:Section("Castbar Texts")
    local n, t = cb.name, cb.time
    local nOn = function() return cb.enabled and n.show end
    local tOn = function() return cb.enabled and t.show end
    S:DependsOn(S:Toggle("Spell name", Get(n, "show"), Set(n, "show", R)), cbOn)
    S:DependsOn(S:Toggle("Cast time", Get(t, "show"), Set(t, "show", R)), cbOn)
    S:DependsOn(S:Slider("Spell name font size", 6, 30, 1, Get(n, "size"), Set(n, "size", R)), nOn)
    S:DependsOn(S:Slider("Cast time font size", 6, 30, 1, Get(t, "size"), Set(t, "size", R)), tOn)
    S:DependsOn(S:Color("Spell name color", CGet(n, "color"), CSet(n, "color", R)), nOn)
    S:DependsOn(S:Color("Cast time color", CGet(t, "color"), CSet(t, "color", R)), tOn)
    S:DependsOn(S:Slider("Spell name offset X", -100, 100, 1, Get(n, "x"), Set(n, "x", R)), nOn)
    S:DependsOn(S:Slider("Cast time offset X", -100, 100, 1, Get(t, "x"), Set(t, "x", R)), tOn)
    S:DependsOn(S:Slider("Spell name offset Y", -40, 40, 1, Get(n, "y"), Set(n, "y", R)), nOn)
    S:DependsOn(S:Slider("Cast time offset Y", -40, 40, 1, Get(t, "y"), Set(t, "y", R)), tOn)
    S:DependsOn(S:Dropdown("Spell name font", FontItems, Get(n, "font"), Set(n, "font", R),
        "Override the global font for the spell name."), nOn)
    S:DependsOn(S:Dropdown("Cast time font", FontItems, Get(t, "font"), Set(t, "font", R),
        "Override the global font for the cast time."), tOn)
    S:DependsOn(S:Dropdown("Spell name outline", OUTLINES, Get(n, "outline"), Set(n, "outline", R)), nOn)
    S:DependsOn(S:Dropdown("Cast time outline", OUTLINES, Get(t, "outline"), Set(t, "outline", R)), tOn)
    S:DependsOn(S:Toggle("Spell > Target", Get(cb, "castTarget"), Set(cb, "castTarget", R),
        "Adds the target of the cast to the spell name (\"Spell > Target\"), the target in its class color. "
        .. "Shows nothing extra when the cast has no target."), nOn)

    if unit == "focus" then
        local fs = UF.db.focusSound
        S = L:Section("Cast Sound (Kick Alert)")
        S:Toggle("Play sound when focus casts", Get(fs, "enabled"), Set(fs, "enabled"),
            "Works even when the focus castbar is disabled.")
        S:DependAll(function() return fs.enabled end,
            S:Toggle("Only interruptible casts", Get(fs, "onlyInterruptible"), Set(fs, "onlyInterruptible"),
                "Skips casts that cannot be interrupted. In instances Blizzard may hide this information - then every cast plays the sound."),
            S:Dropdown("Sound", SoundItems, Get(fs, "sound"), function(v) fs.sound = v; UF:PlayFocusSound() end),
            S:Dropdown("Sound channel", CHANNELS, Get(fs, "channel"), Set(fs, "channel")))
        S:Button(nil, "Test sound", function() UF:PlayFocusSound() end)
    end
end

function B.Auras(L, unit)
    local udb = UF:UnitDB(unit)
    local function R() UF:Refresh(unit) end
    local function RB() UF:QueueAuraRebuild(unit) end
    B.Dispel(L, unit)
    AuraSection(L, "Debuffs", udb.debuffs, R, RB)
    AuraSection(L, "Buffs", udb.buffs, R, RB)
end

-- debuff type highlight (Elements.lua; shared builder, Core\Absorbs.lua)
function B.Dispel(L, unit)
    local function ref() return UF:UnitDB(unit).dispel end
    if not ref() then return end
    local function R() UF:Refresh(unit) end
    GUI.Absorbs.DispelOptions(L, {
        ref = ref,
        getMode = function() local t = ref() return t and t.mode end,
        setMode = function(v) local t = ref() if t then t.mode = v; R() end end,
        after = R,
        allTip = "On the unit frames \"Always\" only shows on friendly units (on enemies these would mostly be your own damage over time effects).",
        extra = function(S)
            S:Toggle("Same look as Party & Raid", function() return UF.db.dispelLikeGroup ~= false end,
                function(v) UF.db.dispelLikeGroup = v and true or false; UF:RefreshAll() end,
                "Overlay, opacity, border and icon come from Party & Raid > Party > Dispel, for all unit frames. " ..
                "Off: the settings below, per frame.")
        end,
        lookOn = function() return UF.db.dispelLikeGroup == false end,
    })
end

-- absorbs of all unit frames (General tab + every frame's Edit Mode panel)
function B.Absorbs(L)
    L:Text("These settings apply to all unit frames.")
    GUI.Absorbs.BuildOptions(L, function() return UF:AbsorbCfg() end, function() UF:RefreshAll() end)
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
    S:DependsOn(S:Edit("Normal form text", Get(st, "normalText"), Set(st, "normalText", R), false,
        "Shown without a stance / form when \"Hide in normal / caster form\" is off."), function() return not st.hideNormal end)
    S:Dropdown("Bracket style", UF.STANCE_BRACKETS, Get(st, "bracketStyle"), Set(st, "bracketStyle", R))
    S:Toggle("Uppercase", Get(st, "upper"), Set(st, "upper", R))
    S:Toggle("Short names", Get(st, "shortNames"), Set(st, "shortNames", R),
        "Drops \"Form\", \"Stance\" and \"Aura\" from the name (English client only; other languages keep the full name).")
    S:Toggle("Preview", function() return UF.stancePreview or false end, function(v) UF:SetStancePreview(v) end,
        "Shows a sample text until you turn it off again. Edit Mode always shows the sample.")

    S = L:Section("Stance Text Style")
    S:Dropdown("Color", STANCE_COLORS, Get(st, "colorMode"), Set(st, "colorMode", R))
    S:DependsOn(S:Color("Custom color", CGet(st, "customColor"), CSet(st, "customColor", R), false, "Used when Color is set to Custom."),
        function() return st.colorMode == "custom" end)
    S:Slider("Font size", 6, 48, 1, Get(st, "size"), Set(st, "size", R))
    S:Dropdown("Font", FontItems, Get(st, "font"), Set(st, "font", R), "Override the global font for this text only.")
    S:Dropdown("Outline", OUTLINES, Get(st, "outline"), Set(st, "outline", R))

    S = L:Section("Stance Text Position")
    S:Toggle("Detach from frame", Get(st, "detached"), function(v) UF:SetStanceDetached(v) end,
        "Detached, the text gets its own element in Edit Mode (\"Player Stance Text\") and can be placed anywhere.")
    S:DependsOn(S:Dropdown("Frame strata", STRATAS, Get(st, "strata"), Set(st, "strata", R), W.TIP_STRATA .. " Only while detached."),
        function() return st.detached end)
    S:DependAll(function() return not st.detached end,
        S:Dropdown("Anchor", PointItems, Get(st, "point"), Set(st, "point", R), "Point of the text (only while attached)."),
        S:Dropdown("Relative point", PointItems, Get(st, "relPoint"), Set(st, "relPoint", R),
            "Point of the Player frame the text is attached to."),
        S:Slider("Offset X", -300, 300, 1, Get(st, "x"), Set(st, "x", R)),
        S:Slider("Offset Y", -200, 200, 1, Get(st, "y"), Set(st, "y", R)))
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end)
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
    if UF.GROUPS[unit] then
        list[#list + 1] = { key = "copy", label = "Copy", build = Tab(unit, B.Copy) }
    else
        list[#list + 1] = { key = "copy", label = "Copy & Aliases", build = Tab(unit, B.Copy, B.Aliases) }
    end
    return list
end

-- Edit Mode panel tabs (registered by the module when the movers exist)
function UF:EditTabs(unit)
    local tabs = {
        { key = "frame", label = "Frame", build = Tab(unit, B.Frame) },
        { key = "texts", label = "Texts", build = Tab(unit, B.Texts) },
        { key = "icons", label = "Icons", build = Tab(unit, B.Icons) },
        { key = "auras", label = "Auras", build = Tab(unit, B.Auras) },
        { key = "absorbs", label = "Absorbs", build = Tab(unit, B.Absorbs) },
        { key = "copy",  label = "Copy",  build = Tab(unit, B.Copy) },
    }
    if unit == "player" then
        table.insert(tabs, 4, { key = "stance", label = "Stance", build = Tab(unit, B.StanceText) })
    end
    if UF.GROUPS[unit] then
        table.insert(tabs, 4, { key = "castbar", label = "Castbar", build = Tab(unit, B.Castbar) })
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

local PAGE_TABS = {
    { key = "general",      label = "General",          build = BuildGeneral },
    { key = "player",       label = "Player",           subtabs = UnitSubtabs("player") },
    { key = "target",       label = "Target",           subtabs = UnitSubtabs("target") },
    { key = "targettarget", label = "Target of Target", subtabs = UnitSubtabs("targettarget") },
    { key = "focus",        label = "Focus",            subtabs = UnitSubtabs("focus") },
    { key = "focustarget",  label = "Focus Target",     subtabs = UnitSubtabs("focustarget") },
    { key = "pet",          label = "Pet",              subtabs = UnitSubtabs("pet") },
    { key = "boss",         label = "Boss",             subtabs = UnitSubtabs("boss") },
}
if UF.ARENA_SUPPORTED then   -- WoW Forever: no arenas
    PAGE_TABS[#PAGE_TABS + 1] = { key = "arena", label = "Arena", subtabs = UnitSubtabs("arena") }
end

GUI.Options:RegisterPage({
    key = "unitframes", label = "Unit Frames", order = 10, group = "Modules",
    module = "UnitFrames",
    desc = UF.ARENA_SUPPORTED and "Player, Target, Target of Target, Focus, Focus Target, Pet, Boss and Arena frames with castbars."
        or "Player, Target, Target of Target, Focus, Focus Target, Pet and Boss frames with castbars.",
    keywords = "player target focus focustarget boss encounter arena pvp trinket spec castbar health power alias elvuf kick sound portrait runes combo resting tooltip hover stance form shapeshift stealth aura test mode preview class resource vehicle pet battle",
    tabs = PAGE_TABS,
})
