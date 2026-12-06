-------------------------------------------------------------------------------
-- GravityUI - Party & Raid options
--
-- Tabs: General (Preview & Blizzard | Look & Colors)
--       Party (Frame | Sorting | Health & Power | Borders & Absorbs | Texts |
--              Icons | Dispel | Copy)
--       Raid  (Frame & Groups | Size Tiers | Sorting | Health & Power |
--              Borders & Absorbs | Texts | Icons | Dispel | Copy)
--       Auras | Click Casting | Boss & Extras (filled in later updates)
--
-- The section builders B.<Name>(L, kind) are shared by the options page and
-- the Edit Mode panels of the two movers (PR:EditTabs), so both always edit
-- the same values. Getters resolve the profile tables lazily (LRef / GRef):
-- cached pages keep working after profile switches and section resets.
-- Every setter applies live (PR:Refresh / PR:RefreshLayout).
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
if not PR or PR.optionsBroken then return end
PR.optionsBroken = true

local W = GUI.Widgets
local T = GUI.Theme

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local TOOLTIP_MODES = Items({ { "always", "Always" }, { "ooc", "Out of combat only" }, { "never", "Never" } })
local STRATA = Items({ { "BACKGROUND", "Background" }, { "LOW", "Low" }, { "MEDIUM", "Medium" }, { "HIGH", "High" } })
local GROWTH = Items({ { "DOWN", "Down" }, { "UP", "Up" }, { "RIGHT", "Right" }, { "LEFT", "Left" } })
local SORT_MODES = Items({ { "INDEX", "Group order" }, { "ROLE", "Role" }, { "NAME", "Name" }, { "CLASS", "Class" } })
local ROLES = Items({ { "TANK", "Tank" }, { "HEALER", "Healer" }, { "DAMAGER", "Damage" } })
local PLAYER_POS = Items({ { "default", "Sorted like everyone" }, { "first", "Always first" },
                           { "last", "Always last" }, { "hide", "Hide myself" } })
-- the four Unit Frame modes (shared, same names + look) plus two own gradients
local HEALTH_COLOR = (function()
    local list = {}
    for _, e in ipairs(GUI.Colors.HEALTH_MODES) do list[#list + 1] = e end
    list[#list + 1] = { "gradient", "Health gradient (red - yellow - green)" }
    list[#list + 1] = { "classGradient", "Gradient to class color" }
    return Items(list)
end)()
local BG_MODES = Items({ { "auto", "Like Unit Frames" }, { "custom", "Custom color" }, { "class", "Class color" },
                         { "fill", "Darkened bar color" } })
local NAME_FORMATS = Items({ { "full", "Full name" }, { "first", "First word" }, { "last", "Last word" },
                             { "abbr", "Abbreviated (J. Doe)" } })
local LEVEL_ATTACH = Items({ { "name", "Before the name (60 Name)" }, { "nameDiv", "Before the name (60 | Name)" },
                             { "own", "Own position" } })
local NAMEBAR_COLOR = Items({ { "class", "Class color" }, { "custom", "Custom" }, { "accent", "Accent color" },
                              { "white", "White" } })
local ALIGN = Items({ { "LEFT", "Left" }, { "CENTER", "Center" }, { "RIGHT", "Right" } })
local STRIP_POS = Items({ { "none", "Off" }, { "above", "Above the frame" }, { "top", "Top of the health bar" } })
local POWER_BORDER = Items({ { "none", "None" }, { "divider", "Divider line" }, { "border", "Full border" } })
local GRADIENT_DIR = Items({ { "HORIZONTAL", "Horizontal" }, { "VERTICAL", "Vertical" } })
local TEXT_COLOR = Items({ { "class", "Class color" }, { "custom", "Custom" }, { "accent", "Accent color" },
                           { "power", "Power color" }, { "white", "White" } })
local DISPEL_OVERLAY = Items({ { "none", "None" }, { "fill", "Health fill only" }, { "full", "Whole bar" },
                               { "gradient", "Gradient" } })
local PREVIEW_RAID = Items({ { 10, "10 players" }, { 15, "15 players" }, { 20, "20 players" },
                             { 25, "25 players" }, { 30, "30 players" }, { 40, "40 players" } })
local PREVIEW_PARTY = Items({ { 1, "1 (only you)" }, { 2, "2 players" }, { 3, "3 players" },
                              { 4, "4 players" }, { 5, "5 players" } })
local OUTLINES = T.OUTLINE_OVERRIDE_ITEMS

local GROUPS = {}
for g = 1, 8 do GROUPS[g] = { value = g, text = "Group " .. g } end

local TEXT_LABEL = {
    name = "Name", level = "Level", health = "Health", health2 = "Second Health", power = "Power", status = "Status",
    healAbsorb = "Heal Absorb", custom1 = "Custom Text 1", custom2 = "Custom Text 2",
    custom3 = "Custom Text 3", custom4 = "Custom Text 4",
}
local CUSTOM_SLOT = { custom1 = true, custom2 = true, custom3 = true, custom4 = true }
local TIER_LABEL = {
    [10] = "1 - 10 players", [15] = "11 - 15 players", [25] = "21 - 25 players",
    [30] = "26 - 30 players", [40] = "31 - 40 players",
}
local TIER_KEYS = { 10, 15, 25, 30, 40 }

local function TextFontItems() return T:FontOverrideItems() end

local function ModuleFontItems()
    local out = { { value = "", text = "Theme font" } }
    for _, it in ipairs(W:MediaItems("font")) do out[#out + 1] = it end
    return out
end

local function StatusbarItems(label)
    return function()
        local out = { { value = "", text = label } }
        for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
        return out
    end
end

-- absorb family textures: "" = default of the type, stripes, flat, SharedMedia
local function AbsorbTextureItems(defaultLabel)
    return function()
        local out = { { value = "", text = defaultLabel }, { value = "stripes", text = "Stripes" },
                      { value = "flat", text = "Flat (bar texture)" } }
        for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
        return out
    end
end

local function BorderItems()
    local out = { { value = "", text = "Pixel lines" } }
    for _, it in ipairs(W:MediaItems("border")) do out[#out + 1] = it end
    return out
end

local function PointItems()
    local out = {}
    for _, p in ipairs(PR.POINTS) do out[#out + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end
    return out
end

-- PR.*_MODES entries: { value, label, tag }
local function ModeItems(list)
    return function()
        local out = {}
        for _, e in ipairs(list or {}) do out[#out + 1] = { value = e[1], text = e[2] } end
        return out
    end
end

local function RoleStyleItems()
    local out = {}
    for _, e in ipairs(PR.ROLE_STYLES or {}) do out[#out + 1] = { value = e.value, text = e.text } end
    return out
end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local WHITE = { 1, 1, 1 }

local function Walk(t, path)
    for _, k in ipairs(path) do
        if type(t) ~= "table" then return nil end
        t = t[k]
    end
    if type(t) ~= "table" then return nil end
    return t
end

-- layout table of "party" | "raid" (+ sub path)
local function LRef(kind, ...)
    local path = { ... }
    return function() return Walk(PR:L(kind), path) end
end

-- shared general table (+ sub path)
local function GRef(...)
    local path = { ... }
    return function() return Walk(PR:G(), path) end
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
        return c[1], c[2], c[3], c[4]
    end
end

local function CSet(ref, k, after)
    return function(r, g, b, a)
        local t = ref()
        if not t then return end
        t[k] = { r, g, b, a }
        if after then after() end
    end
end

-- one position of a permutation list (role order, group order): choosing a
-- value swaps it with the position that held it, so the list stays complete
local function PermGet(ref, key, i)
    return function()
        local t = ref()
        local list = t and t[key]
        if type(list) == "table" then return list[i] end
    end
end

local function PermSet(ref, key, i, after)
    return function(v)
        local t = ref()
        if not (t and type(t[key]) == "table") then return end
        local out = {}
        for j, x in ipairs(t[key]) do out[j] = x end
        local from
        for j, x in ipairs(out) do if x == v then from = j end end
        if from == i then return end
        if from then out[from] = out[i] end
        out[i] = v
        t[key] = out
        if after then after() end
    end
end

local function R() PR:Refresh() end
local function RL() PR:RefreshLayout() end
local function RLReload() PR:RefreshLayout(); GUI:RequestReload() end
local function Reload() GUI:RequestReload() end
local function RPreview() if PR.RefreshPreview then PR:RefreshPreview() end end

local function Confirm(text, fn)
    StaticPopup_Show("GRAVITYUIV2_CONFIRM", text, nil, { fn = fn })
end

local function OtherKind(kind) return kind == "party" and "raid" or "party" end

-- extra work after every refresh of a layout (enable states)
local function AddRefresh(L, fn)
    local base = L.Refresh
    function L:Refresh()
        base(self)
        fn()
    end
    fn()
end

-- builds a tab from a list of builders fn(L, kind, content, width)
local function Tab(kind, ...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        if not PR:IsEnabled() then
            L:Text("|cffff5555The Party & Raid module is disabled.|r " ..
                "Use the power button next to \"Party & Raid\" in the sidebar (reload).")
        end
        for _, fn in ipairs(parts) do fn(L, kind, content, width) end
        return L
    end
end

-- show / size / anchor / offsets of one icon
local function IconRows(S, ref, label, after)
    S:Toggle("Show " .. label:lower(), Get(ref, "enabled"), Set(ref, "enabled", after))
    S:Slider("Size", 6, 48, 1, Get(ref, "size"), Set(ref, "size", after))
    S:Dropdown("Anchor", PointItems, Get(ref, "point"), Set(ref, "point", after))
    S:Skip()
    S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x", after))
    S:Slider("Offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y", after))
end

-------------------------------------------------------------------------------
-- Section builders (options page + Edit Mode)
-------------------------------------------------------------------------------
local B = {}

function B.Frame(L, kind)
    local l = LRef(kind)
    local raid = kind == "raid"
    local label = PR.KIND_LABEL[kind] or kind

    local S = L:Section(label .. " Frames")
    S:Toggle("Enable " .. label:lower() .. " frames", Get(l, "enabled"), Set(l, "enabled", RLReload),
        "Disabling hides the frames at once; enabling them again needs a reload (the frames are created at login). " ..
        "Blizzard's frames come back after the reload.")
    S:Toggle("Show when solo", Get(l, "showSolo"), Set(l, "showSolo", RL),
        raid and "Shows the raid frames even without a group." or "Shows the party frame with only yourself.")
    S:Slider("Width", 30, 400, 1, Get(l, "width"), Set(l, "width", RL))
    S:Slider("Height", 16, 200, 1, Get(l, "height"), Set(l, "height", RL))
    S:Slider("Spacing", -2, 20, 1, Get(l, "spacing"), Set(l, "spacing", RL), "Pixels between two frames. Negative values let neighbouring borders overlap (one shared border line).")
    S:Dropdown("Frame strata", STRATA, Get(l, "strata"), Set(l, "strata", RL))
    S:Dropdown("Tooltip", TOOLTIP_MODES, Get(l, "tooltip"), Set(l, "tooltip", R))

    if not raid then
        S:Dropdown("Growth direction", GROWTH, Get(l, "growth"), Set(l, "growth", RL))
        S:Toggle("Centered", Get(l, "centered"), Set(l, "centered", RL),
            "Centers the shown frames in the frame area (fewer than 5 members).")
        S:Toggle("Use party frames in raids below 10 players", Get(l, "smallRaid"), Set(l, "smallRaid", RL),
            "Small raids (not in battlegrounds) show the party frames instead of the raid frames.")
        return
    end

    S = L:Section("Raid Layout")
    S:Dropdown("Growth inside a group", GROWTH, Get(l, "unitGrowth"), Set(l, "unitGrowth", RL))
    S:Dropdown("Group direction", GROWTH, Get(l, "groupGrowth"), Set(l, "groupGrowth", RL),
        "Where the next group is placed.")
    S:Slider("Group spacing", -2, 40, 1, Get(l, "groupSpacing"), Set(l, "groupSpacing", RL), "Pixels between two groups. Negative values let neighbouring borders overlap.")
    S:Slider("Groups per line", 0, 8, 1, Get(l, "groupsPerLine"), Set(l, "groupsPerLine", RL),
        "After this many groups a new line / column starts. 0 = all groups in one line.")
    S:Toggle("Centered", Get(l, "centered"), Set(l, "centered", RL), "Centers the shown groups in the frame area.")
    S:Toggle("Merge groups into one list", Get(l, "mergeGroups"), Set(l, "mergeGroups", RL),
        "One continuous list of all members instead of one block per group.")
    S:Toggle("Empty groups take no space", Get(l, "collapseEmpty"), Set(l, "collapseEmpty", RL))
    S:Toggle("Hidden groups don't count for size tiers", Get(l, "tiersHiddenGroups"), Set(l, "tiersHiddenGroups", RL),
        "Members of hidden groups (e.g. groups 5 - 8 in Mythic) are not counted when the size tier is chosen.")

    local groups = LRef(kind, "groups")
    S = L:Section("Shown Groups")
    for g = 1, 8 do
        S:Toggle("Group " .. g, Get(groups, g), Set(groups, g, RL))
    end

    S = L:Section("Group Order")
    for i = 1, 8 do
        S:Dropdown("Position " .. i, GROUPS, PermGet(l, "groupOrder", i), PermSet(l, "groupOrder", i, RL))
    end
    S:Button(nil, "Reset order", function()
        local t = l()
        if not t then return end
        t.groupOrder = { 1, 2, 3, 4, 5, 6, 7, 8 }
        RL()
    end)
    L:Text("Choosing a group for a position swaps it with the position that showed it before.")
end

function B.Range(L, kind)
    local rg = LRef(kind, "range")
    local S = L:Section("Out of Range")
    S:Toggle("Fade out of range members", Get(rg, "enabled"), Set(rg, "enabled", R))
    S:Slider("Out of range opacity", 0.05, 1, 0.05, Get(rg, "alpha"), Set(rg, "alpha", R))
end

function B.Tiers(L, kind)
    if kind ~= "raid" then return end
    L:Text("The size on the Frame & Groups tab is the base size (16 - 20 players). Each tier can use a size of its own; " ..
        "tiers without one use the next tier towards 20: 10 -> 15 -> base, 25 -> base, 30 -> 25 -> base, 40 -> 30 -> 25 -> base.")
    local sliders = {}
    local function Update()
        local tiers = PR:L(kind).tiers or {}
        for n, pair in pairs(sliders) do
            local on = tiers[n] and tiers[n].enabled and true or false
            W:SetEnabled(pair[1], on)
            W:SetEnabled(pair[2], on)
        end
    end
    for _, n in ipairs(TIER_KEYS) do
        local tr = LRef(kind, "tiers", n)
        local S = L:Section(TIER_LABEL[n])
        S:Toggle("Own size", Get(tr, "enabled"), Set(tr, "enabled", function() RL(); Update() end))
        S:Skip()
        local w = S:Slider("Width", 30, 400, 1, Get(tr, "width"), Set(tr, "width", RL))
        local h = S:Slider("Height", 16, 200, 1, Get(tr, "height"), Set(tr, "height", RL))
        sliders[n] = { w, h }
    end
    AddRefresh(L, Update)
end

function B.Sorting(L, kind)
    local so = LRef(kind, "sort")
    local S = L:Section("Sorting")
    S:Dropdown("Sort by", SORT_MODES, Get(so, "mode"), Set(so, "mode", RL),
        kind == "raid" and "Sorting inside each group (or of the whole list when groups are merged)." or nil)
    S:Dropdown("Your own frame", PLAYER_POS, Get(so, "player"), Set(so, "player", RL))

    S = L:Section("Role Order")
    local ord = { "1st role", "2nd role", "3rd role" }
    for i = 1, 3 do
        S:Dropdown(ord[i], ROLES, PermGet(so, "roles", i), PermSet(so, "roles", i, RL))
    end
    L:Text("Used when sorting by role. Members without a role come last.")
end

function B.Health(L, kind)
    local h = LRef(kind, "health")
    local gr = LRef(kind, "health", "gradient")
    local gen = GRef()
    local function UseUF() local g = gen() return g and g.useUnitFrameColors end
    local function Mode() local t = h() return t and t.colorMode end

    local S = L:Section("Health Bar")
    local ufToggle = S:Toggle("Use Unit Frames health colors", Get(gen, "useUnitFrameColors"), Set(gen, "useUnitFrameColors", R),
        "Party, raid, pets, targets, boss and extra frames take the health color mode and colors of the Unit Frames " ..
        "(Unit Frames > General) and follow every change there.")
    local modeDD = S:Dropdown("Health color", HEALTH_COLOR, Get(h, "colorMode"), Set(h, "colorMode", R),
        "The first four modes are the same as on the Unit Frames and look identical.")
    local darkC = S:Color("Dark bar color", CGet(h, "darkColor"), CSet(h, "darkColor", R), false, "Fill color in the dark modes.")
    local missC = S:Color("Missing health color", CGet(h, "missingColor"), CSet(h, "missingColor", R), false,
        "Missing part in \"Dark - grey missing health\".")
    local custC = S:Color("Custom color", CGet(h, "customColor"), CSet(h, "customColor", R), false, "Used by \"Custom color\".")
    S:Dropdown("Bar texture", StatusbarItems("Module texture"), Get(h, "texture"), Set(h, "texture", R),
        "\"Module texture\" uses the texture from General > Look & Colors.")
    S:Slider("Opacity", 0.1, 1, 0.05, Get(h, "opacity"), Set(h, "opacity", R))
    S:Skip()
    S:Toggle("Reverse fill", Get(h, "reverse"), Set(h, "reverse", R))
    S:Toggle("Vertical bar", Get(h, "vertical"), Set(h, "vertical", R))

    S = L:Section("Health Gradient")
    local g1 = S:Color("Low health", CGet(gr, "low"), CSet(gr, "low", R), false,
        "Used by \"Health gradient\" and \"Gradient to class color\".")
    local g2 = S:Color("Half health", CGet(gr, "mid"), CSet(gr, "mid", R))
    local g3 = S:Color("Full health", CGet(gr, "high"), CSet(gr, "high", R), false,
        "\"Gradient to class color\" uses the class color instead.")

    S = L:Section("Health Background")
    local bgDD = S:Dropdown("Background", BG_MODES, Get(h, "bgMode"), Set(h, "bgMode", R),
        "The dark modes bring their own background (like the Unit Frames). \"Like Unit Frames\" = the bar color darkened.")
    local bgC = S:Color("Background color", CGet(h, "bgColor"), CSet(h, "bgColor", R), false, "Used by \"Custom color\".")
    local bgA = S:Slider("Background opacity", 0, 1, 0.05, Get(h, "bgAlpha"), Set(h, "bgAlpha", R),
        "Not used by \"Like Unit Frames\" and the dark modes.")

    AddRefresh(L, function()
        local uf = UseUF() and true or false
        local mode = Mode()
        local darkMode = mode == "darkgrey" or mode == "dark"
        local grad = mode == "gradient" or mode == "classGradient"
        W:SetEnabled(modeDD, not uf)
        W:SetEnabled(darkC, not uf and darkMode)
        W:SetEnabled(missC, not uf and mode == "darkgrey")
        W:SetEnabled(custC, not uf and mode == "custom")
        for _, c in ipairs({ g1, g2, g3 }) do W:SetEnabled(c, not uf and grad) end
        local ownBg = not uf and not darkMode
        W:SetEnabled(bgDD, ownBg)
        local t = h()
        local bgm = t and t.bgMode
        W:SetEnabled(bgC, ownBg and bgm == "custom")
        W:SetEnabled(bgA, ownBg and bgm ~= "auto")
        if ufToggle then W:SetEnabled(ufToggle, true) end
    end)
end

function B.Power(L, kind)
    local p = LRef(kind, "power")
    local S = L:Section("Power Bar")
    S:Toggle("Show for tanks", Get(p, "tank"), Set(p, "tank", R))
    S:Toggle("Show for healers", Get(p, "healer"), Set(p, "healer", R))
    S:Toggle("Show for damage", Get(p, "dps"), Set(p, "dps", R))
    S:Skip()
    S:Slider("Height", 1, 20, 1, Get(p, "height"), Set(p, "height", R))
    S:Slider("Background opacity", 0, 1, 0.05, Get(p, "bgAlpha"), Set(p, "bgAlpha", R))
    S:Dropdown("Border", POWER_BORDER, Get(p, "borderStyle"), function(v)
        local t = p()
        if not t then return end
        t.borderStyle = v
        t.separator = v ~= "none"
        R()
    end, "\"Divider line\" separates the power bar from the health bar, \"Full border\" draws a box around it.")
    S:Slider("Border size (pixels)", 1, 4, 1, Get(p, "borderSize"), Set(p, "borderSize", R))
    S:Color("Border color", CGet(p, "borderColor"), CSet(p, "borderColor", R))
    S:Slider("Border opacity", 0, 1, 0.05, Get(p, "borderAlpha"), Set(p, "borderAlpha", R))
end

function B.Borders(L, kind)
    local b = LRef(kind, "border")
    local bg = LRef(kind, "border", "gradient")
    local hv = LRef(kind, "highlight", "hover")
    local tg = LRef(kind, "highlight", "target")
    local ag = LRef(kind, "highlight", "aggro")

    local S = L:Section("Border")
    S:Slider("Border size (pixels)", 0, 4, 1, Get(b, "size"), Set(b, "size", R),
        "Also the inset of the bars. With a border texture the pixel lines are hidden.")
    S:Color("Border color", CGet(b, "color"), CSet(b, "color", R))
    S:Slider("Border opacity", 0, 1, 0.05, Get(b, "alpha"), Set(b, "alpha", R))
    S:Toggle("Class colored border", Get(b, "classColor"), Set(b, "classColor", R))
    S:Dropdown("Border texture", BorderItems, Get(b, "texture"), Set(b, "texture", R),
        "\"Pixel lines\" is the pixel exact border. SharedMedia borders are drawn around the frame.")
    S:Slider("Texture edge size", 1, 32, 1, Get(b, "edgeSize"), Set(b, "edgeSize", R), "Only for border textures.")
    S:Slider("Texture offset", -8, 16, 1, Get(b, "offset"), Set(b, "offset", R),
        "How far a border texture reaches outside the frame.")
    S:Skip()
    S:Toggle("Gradient border", Get(bg, "enabled"), Set(bg, "enabled", R),
        "Pixel lines fade from the border color (or class color) to a second color.")
    S:Color("Gradient end color", CGet(bg, "color"), CSet(bg, "color", R))
    S:Dropdown("Gradient direction", GRADIENT_DIR, Get(bg, "dir"), Set(bg, "dir", R))

    S = L:Section("Mouseover")
    S:Toggle("Hover highlight", Get(hv, "enabled"), Set(hv, "enabled", R))
    S:Color("Color", CGet(hv, "color"), CSet(hv, "color", R))
    S:Slider("Border size", 1, 6, 1, Get(hv, "size"), Set(hv, "size", R))
    S:Slider("Fill strength", 0, 0.5, 0.02, Get(hv, "fill"), Set(hv, "fill", R), "0 = border only.")

    S = L:Section("Target Highlight")
    S:Toggle("Highlight your target", Get(tg, "enabled"), Set(tg, "enabled", R))
    S:Color("Color", CGet(tg, "color"), CSet(tg, "color", R))
    S:Slider("Border size", 1, 6, 1, Get(tg, "size"), Set(tg, "size", R))

    S = L:Section("Aggro Highlight")
    S:Toggle("Highlight members with aggro", Get(ag, "enabled"), Set(ag, "enabled", R))
    S:Color("Color", CGet(ag, "color"), CSet(ag, "color", R))
    S:Slider("Border size", 1, 6, 1, Get(ag, "size"), Set(ag, "size", R))
end

function B.Absorbs(L, kind)
    local sh = LRef(kind, "absorbs", "shield")
    local ha = LRef(kind, "absorbs", "healAbsorb")
    local pr = LRef(kind, "absorbs", "prediction")
    local ml = LRef(kind, "absorbs", "maxHealthLoss")
    local sbar = LRef(kind, "absorbs", "shieldBar")
    local hbar = LRef(kind, "absorbs", "healAbsorbBar")

    local S = L:Section("Absorb Shields")
    S:Toggle("Show absorb shields", Get(sh, "enabled"), Set(sh, "enabled", R))
    S:Dropdown("Texture", AbsorbTextureItems("Stripes (default)"), Get(sh, "texture"), function(v)
        local t = sh()
        if not t then return end
        t.texture = v
        t.style = (v == "flat") and "flat" or "stripes"
        R()
    end, "Stripes, the bar texture or any SharedMedia statusbar texture.")
    S:Color("Color", CGet(sh, "color"), CSet(sh, "color", R))
    S:Slider("Opacity", 0.05, 1, 0.05, Get(sh, "alpha"), Set(sh, "alpha", R))
    S:Toggle("Overshield glow", Get(sh, "overshield"), Set(sh, "overshield", R),
        "A glow at the end of the bar when the shield is larger than the missing health.")

    S = L:Section("Absorb Bar")
    S:Dropdown("Position", STRIP_POS, Get(sbar, "position"), Set(sbar, "position", R),
        "A thin extra bar with the whole shield amount (up to the max health).")
    S:Slider("Height", 1, 20, 1, Get(sbar, "height"), Set(sbar, "height", R))
    S:Color("Color", CGet(sbar, "color"), CSet(sbar, "color", R))

    S = L:Section("Heal Absorbs")
    S:Toggle("Show heal absorbs", Get(ha, "enabled"), Set(ha, "enabled", R))
    S:Dropdown("Texture", AbsorbTextureItems("Bar texture (default)"), Get(ha, "texture"), Set(ha, "texture", R))
    S:Color("Color", CGet(ha, "color"), CSet(ha, "color", R))
    S:Slider("Opacity", 0.05, 1, 0.05, Get(ha, "alpha"), Set(ha, "alpha", R))

    S = L:Section("Heal Absorb Bar")
    S:Dropdown("Position", STRIP_POS, Get(hbar, "position"), Set(hbar, "position", R),
        "A thin extra bar with the heal absorb amount. On the same spot as the absorb bar it sits next to it.")
    S:Slider("Height", 1, 20, 1, Get(hbar, "height"), Set(hbar, "height", R))
    S:Color("Color", CGet(hbar, "color"), CSet(hbar, "color", R))

    S = L:Section("Incoming Heals")
    S:Toggle("Show incoming heals", Get(pr, "enabled"), Set(pr, "enabled", R))
    S:Skip()
    S:Color("Color", CGet(pr, "color"), CSet(pr, "color", R))
    S:Slider("Opacity", 0.05, 1, 0.05, Get(pr, "alpha"), Set(pr, "alpha", R))

    S = L:Section("Max Health Reduction")
    S:Toggle("Show reduced max health", Get(ml, "enabled"), Set(ml, "enabled", R),
        "Marks the part of the bar lost to max health reducing effects.")
    S:Dropdown("Texture", AbsorbTextureItems("Stripes (default)"), Get(ml, "texture"), Set(ml, "texture", R))
    S:Color("Color", CGet(ml, "color"), CSet(ml, "color", R))
    S:Slider("Opacity", 0.05, 1, 0.05, Get(ml, "alpha"), Set(ml, "alpha", R))
end

function B.NameBar(L, kind)
    local nb = LRef(kind, "nameBar")
    local S = L:Section("Name Bar")
    S:Toggle("Show name bar", Get(nb, "enabled"), Set(nb, "enabled", R),
        "A bar at the top of the frame that holds the name. The name text inside the frame is hidden while it is on.")
    S:Toggle("At the bottom", Get(nb, "bottom"), Set(nb, "bottom", R))
    S:Slider("Height", 8, 40, 1, Get(nb, "height"), Set(nb, "height", R))
    S:Slider("Font size", 6, 30, 1, Get(nb, "size"), Set(nb, "size", R),
        "Font, outline and name format come from the Name text.")
    S:Dropdown("Text alignment", ALIGN, Get(nb, "align"), Set(nb, "align", R))
    S:Dropdown("Text color", NAMEBAR_COLOR, Get(nb, "color"), Set(nb, "color", R))
    S:Color("Custom text color", CGet(nb, "customColor"), CSet(nb, "customColor", R), false, "Used when Text color is Custom.")
    S:Skip()
    S:Slider("Text offset X", -50, 50, 1, Get(nb, "x"), Set(nb, "x", R))
    S:Slider("Text offset Y", -20, 20, 1, Get(nb, "y"), Set(nb, "y", R))
    S:Color("Background color", CGet(nb, "bgColor"), CSet(nb, "bgColor", R))
    S:Slider("Background opacity", 0, 1, 0.05, Get(nb, "bgAlpha"), Set(nb, "bgAlpha", R))
    S:Toggle("Divider line", Get(nb, "divider"), Set(nb, "divider", R), "A one pixel line between the bar and the health bar.")
    S:Color("Divider color", CGet(nb, "dividerColor"), CSet(nb, "dividerColor", R))
    S:Toggle("Role icon on the bar", Get(nb, "roleIcon"), Set(nb, "roleIcon", R),
        "Moves the role icon (or letter) to the left end of the bar; its offsets still apply.")
end

local function TextSection(L, kind, slot)
    local ref = LRef(kind, "texts", slot)
    local lt = PR:L(kind)
    if not (lt and lt.texts and lt.texts[slot]) then return end
    local label = TEXT_LABEL[slot] or slot
    local custom = CUSTOM_SLOT[slot]
    local S = L:Section(custom and label or (label .. " Text"))
    S:Toggle("Show", Get(ref, "enabled"), Set(ref, "enabled", R))
    if slot == "name" then
        S:Slider("Max letters", 0, 30, 1, Get(ref, "maxLength"), Set(ref, "maxLength", R), "0 = no limit.")
        S:Dropdown("Name format", NAME_FORMATS, Get(ref, "format"), Set(ref, "format", R),
            "For names with several words (e.g. NPC companions). Also used by the name bar.")
        S:Skip()
    elseif slot == "level" then
        S:Dropdown("Placement", LEVEL_ATTACH, Get(ref, "attach"), Set(ref, "attach", R),
            "Before the name it uses the name's font and color (also in the name bar).")
    elseif slot == "health" or slot == "health2" then
        S:Dropdown("Content", ModeItems(PR.HEALTH_MODES), Get(ref, "mode"), Set(ref, "mode", R))
    elseif slot == "power" then
        S:Dropdown("Content", ModeItems(PR.POWER_MODES), Get(ref, "mode"), Set(ref, "mode", R))
    elseif slot == "healAbsorb" then
        S:Dropdown("Content", ModeItems(PR.HEALABSORB_MODES), Get(ref, "mode"), Set(ref, "mode", R))
    elseif slot == "status" then
        S:Toggle("Show AFK", Get(ref, "afk"), Set(ref, "afk", R), "Also shows \"AFK\" for members who are away.")
    else
        S:Skip()
    end
    S:Dropdown("Position", PointItems, Get(ref, "point"), Set(ref, "point", R))
    S:Slider("Width (% of the frame)", 20, 200, 5, Get(ref, "width"), Set(ref, "width", R),
        "Longer texts are cut off.")
    S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x", R))
    S:Slider("Offset Y", -60, 60, 1, Get(ref, "y"), Set(ref, "y", R))
    S:Slider("Font size", 6, 32, 1, Get(ref, "size"), Set(ref, "size", R))
    S:Dropdown("Color", TEXT_COLOR, Get(ref, "color"), Set(ref, "color", R))
    S:Color("Custom color", CGet(ref, "customColor"), CSet(ref, "customColor", R), false, "Used when Color is Custom.")
    S:Skip()
    S:Dropdown("Font", TextFontItems, Get(ref, "font"), Set(ref, "font", R),
        "\"Global font\" uses the Party & Raid font from General > Look & Colors (or the theme font).")
    S:Dropdown("Outline", OUTLINES, Get(ref, "outline"), Set(ref, "outline", R))
    S:Toggle("Show above auras", Get(ref, "above"), Set(ref, "above", R),
        "Draws this text above the aura icons instead of below them.")
    S:Skip()
    if custom then
        S:Edit("Tag string", Get(ref, "tag"), Set(ref, "tag", R), true,
            "Any text with tags in square brackets, e.g. [pr:name] - [pr:perhp].")
        L:Text("Available tags: " .. table.concat(PR.CUSTOM_TAGS or {}, "  "))
    end
end

function B.Texts(L, kind)
    B.NameBar(L, kind)
    for _, slot in ipairs(PR.TEXT_SLOTS or {}) do TextSection(L, kind, slot) end
end

function B.Icons(L, kind)
    local function IR(key) return LRef(kind, "icons", key) end
    local role, leader = IR("role"), IR("leader")

    local S = L:Section("Role Icon")
    IconRows(S, role, "Role icon", R)
    S:Dropdown("Style", RoleStyleItems, Get(role, "style"), Set(role, "style", R),
        "\"GravityUI\" icons can be colored; the Blizzard styles keep their own colors.")
    S:Dropdown("Color", GUI.Colors.ROLE_COLOR_MODES, Get(role, "color"), Set(role, "color", R),
        "GravityUI icons and role letters. \"Role colors\" = Global Settings > Colors > Role colors.")
    S:Toggle("Hide in combat", Get(role, "hideInCombat"), Set(role, "hideInCombat", R))
    S:Toggle("Show for tanks", Get(role, "tank"), Set(role, "tank", R))
    S:Toggle("Show for healers", Get(role, "healer"), Set(role, "healer", R))
    S:Toggle("Show for damage", Get(role, "dps"), Set(role, "dps", R))
    S:Toggle("Letters instead of icons", Get(role, "text"), Set(role, "text", R),
        "Shows T / H / D in the role colors; the size is the font size.")
    S:Color("Tank color", CGet(role, "tankColor"), CSet(role, "tankColor", R), false, "Used with Color = Custom.")
    S:Color("Healer color", CGet(role, "healerColor"), CSet(role, "healerColor", R), false, "Used with Color = Custom.")
    S:Color("Damage color", CGet(role, "dpsColor"), CSet(role, "dpsColor", R), false, "Used with Color = Custom.")

    S = L:Section("Leader Icon")
    IconRows(S, leader, "Leader icon", R)
    S:Toggle("Show assistant icon", Get(leader, "assist"), Set(leader, "assist", R), "Raid assistants get an icon as well.")
    S:Toggle("Hide in combat", Get(leader, "hideInCombat"), Set(leader, "hideInCombat", R))

    local list = {
        { "raidMarker", "Raid Marker", "Raid marker" },
        { "readyCheck", "Ready Check", "Ready check icon" },
        { "summon", "Summon", "Summon icon" },
        { "resurrect", "Resurrection", "Resurrection icon" },
        { "phase", "Phase", "Phase icon", "Members in another phase, instance or war mode." },
        { "raidRole", "Main Tank / Assist", "Main tank / assist icon" },
        { "combat", "Combat", "Combat icon", "Members in combat." },
    }
    for _, e in ipairs(list) do
        S = L:Section(e[2])
        IconRows(S, IR(e[1]), e[3], R)
        if e[4] then L:Text(e[4]) end
    end

    local lt = PR:L(kind)
    if lt and lt.icons and lt.icons.ping then
        S = L:Section("Ping Marker")
        IconRows(S, IR("ping"), "Ping marker", R)
        L:Text("Shows the pings placed on group members (mirrors the ping icon of Blizzard's raid frames). " ..
            "30 = the original size.")
    end

    local gn = LRef(kind, "groupNumbers")
    if kind == "raid" then
        S = L:Section("Group Numbers")
        S:Toggle("Show group numbers", Get(gn, "enabled"), Set(gn, "enabled", RL),
            "A number next to the first frame of every shown group (not with merged groups). Updated out of combat.")
        S:Slider("Font size", 6, 30, 1, Get(gn, "size"), Set(gn, "size", RL))
        S:Color("Color", CGet(gn, "color"), CSet(gn, "color", RL), true)
        S:Skip()
        S:Slider("Offset X", -50, 50, 1, Get(gn, "x"), Set(gn, "x", RL))
        S:Slider("Offset Y", -50, 50, 1, Get(gn, "y"), Set(gn, "y", RL))
    end
end

function B.Dispel(L, kind)
    local dc = LRef(kind, "dispel")
    local S = L:Section("Dispel Highlight")
    S:Toggle("Highlight dispellable debuffs", Get(dc, "enabled"), Set(dc, "enabled", R))
    S:Toggle("Only debuffs I can dispel", Get(dc, "onlyMine"), Set(dc, "onlyMine", R))
    S:Dropdown("Overlay", DISPEL_OVERLAY, Get(dc, "overlay"), Set(dc, "overlay", R),
        "\"Health fill only\" colors the current health, \"Whole bar\" the full bar.")
    S:Slider("Overlay opacity", 0.05, 1, 0.05, Get(dc, "alpha"), Set(dc, "alpha", R))
    S:Slider("Border (pixels)", 0, 6, 1, Get(dc, "border"), Set(dc, "border", R), "0 = no colored border.")

    S = L:Section("Dispel Icon")
    IconRows(S, LRef(kind, "dispel", "icon"), "Debuff type icon", R)
    L:Text("Debuff type colors: General > Look & Colors.")
end

function B.Copy(L, kind)
    local other = OtherKind(kind)
    local from, to = PR.KIND_LABEL[other] or other, PR.KIND_LABEL[kind] or kind
    local S = L:Section("Copy Settings")
    S:Button("Copy all visual settings from " .. from, "Copy", function()
        Confirm(("Copy all visual settings from |cff30d1ff%s|r to |cff30d1ff%s|r?"):format(from, to), function()
            PR:CopyLayout(other, kind)
            GUI:NotifySettingsChanged()
        end)
    end, "primary",
        "Copies size, health, power, borders, absorbs, range, texts, icons and dispel settings. " ..
        "Enable state, sorting, growth, groups and size tiers stay as they are.")
end

-------------------------------------------------------------------------------
-- General tab
-------------------------------------------------------------------------------
local GB = {}

function GB.Preview(L)
    local pv = GRef("preview")
    local S = L:Section("Preview")
    for _, kind in ipairs({ "party", "raid" }) do
        local k = kind
        S:Toggle("Show " .. (PR.KIND_LABEL[k] or k):lower() .. " preview",
            function() return PR.IsPreviewShown and PR:IsPreviewShown(k) or false end,
            function(v)
                -- explicit state: IsPreviewShown is also true while Edit Mode shows the previews
                if PR.TogglePreview then PR:TogglePreview(k, v and true or false) end
            end,
            "Fake members to set up the frames. Hidden when combat starts. Always shown in Edit Mode.")
        S:Dropdown((PR.KIND_LABEL[k] or k) .. " preview size", k == "raid" and PREVIEW_RAID or PREVIEW_PARTY,
            Get(pv, k), Set(pv, k, RPreview))
    end
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, "primary")
    L:Text("Edit Mode shows the previews as well; drag the frames there and click them for their settings.")
end

function GB.Blizzard(L)
    local g = GRef()
    local S = L:Section("Blizzard Frames")
    S:Toggle("Hide Blizzard party frames", Get(g, "hideBlizzardParty"), Set(g, "hideBlizzardParty", Reload),
        "Only while the GravityUI party frames are enabled. Needs a reload.")
    S:Toggle("Hide Blizzard raid frames", Get(g, "hideBlizzardRaid"), Set(g, "hideBlizzardRaid", Reload),
        "Only while the GravityUI raid frames are enabled. Needs a reload.")
    S:Button(nil, "Open Quality of Life", function() GUI.Options:Open("qol", "autohide") end, nil,
        "Blizzard's raid manager (the side panel with markers, ready check and world markers) is hidden in " ..
        "Quality of Life > Autohide > Raid frame manager (fades in on mouseover, no reload).")
    L:Text("The Blizzard raid manager is set in Quality of Life > Autohide.")
end

function GB.Look(L)
    local g = GRef()
    local S = L:Section("Look")
    S:Dropdown("Bar texture", StatusbarItems("Theme statusbar"), Get(g, "texture"), Set(g, "texture", R),
        "Used by every bar unless the Party or Raid tab sets a texture of its own.")
    S:Dropdown("Font", ModuleFontItems, Get(g, "font"), Set(g, "font", R),
        "Font of every text unless a text sets a font of its own.")
    S:Toggle("Smooth bars", Get(g, "smooth"), Set(g, "smooth", R), "Animate health and power changes.")
end

function GB.Colors(L)
    local g = GRef()
    local dcol = GRef("dispelColors")
    local S = L:Section("Colors")
    S:Color("Offline", CGet(g, "offlineColor"), CSet(g, "offlineColor", R))
    S:Color("Dead / ghost", CGet(g, "deadColor"), CSet(g, "deadColor", R))
    S:Toggle("Dim dead / offline members", Get(g, "dimDeadOffline"), Set(g, "dimDeadOffline", R),
        "Fades the health fill of dead and offline members.")

    S = L:Section("Debuff Type Colors")
    for _, dtype in ipairs(PR.DISPEL_TYPES or {}) do
        S:Color(dtype, CGet(dcol, dtype), CSet(dcol, dtype, R))
    end
end

function GB.Tools(L)
    local S = L:Section("Tools")
    S:Button(nil, "Reset party & raid settings", function()
        Confirm("Reset every Party & Raid setting of this profile to the defaults?", function()
            GUI:ResetSection(PR.key)
            -- the reset listener only exists while the module is enabled
            if not PR:IsEnabled() then
                PR.db = GUI.db.profile[PR.key]
                PR:Validate()
            end
        end)
    end, "danger")
end

-------------------------------------------------------------------------------
-- Placeholder tabs (filled in by the next phases)
-------------------------------------------------------------------------------
local function Placeholder(content, width)
    local L = W:Layout(content, width)
    L:Text("Coming in the next update.")
    return L
end

local function BuildAurasTab(content, width) return Placeholder(content, width) end
local function BuildClickCastTab(content, width) return Placeholder(content, width) end
local function BuildExtrasTab(content, width) return Placeholder(content, width) end

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
local function PartySubtabs()
    local k = "party"
    return {
        { key = "frame",   label = "Frame",             build = Tab(k, B.Frame, B.Range) },
        { key = "sorting", label = "Sorting",           build = Tab(k, B.Sorting) },
        { key = "health",  label = "Health & Power",    build = Tab(k, B.Health, B.Power) },
        { key = "borders", label = "Borders & Absorbs", build = Tab(k, B.Borders, B.Absorbs) },
        { key = "texts",   label = "Texts",             build = Tab(k, B.Texts) },
        { key = "icons",   label = "Icons",             build = Tab(k, B.Icons) },
        { key = "dispel",  label = "Dispel",            build = Tab(k, B.Dispel) },
        { key = "copy",    label = "Copy",              build = Tab(k, B.Copy) },
    }
end

local function RaidSubtabs()
    local k = "raid"
    return {
        { key = "frame",   label = "Frame & Groups",    build = Tab(k, B.Frame, B.Range) },
        { key = "tiers",   label = "Size Tiers",        build = Tab(k, B.Tiers) },
        { key = "sorting", label = "Sorting",           build = Tab(k, B.Sorting) },
        { key = "health",  label = "Health & Power",    build = Tab(k, B.Health, B.Power) },
        { key = "borders", label = "Borders & Absorbs", build = Tab(k, B.Borders, B.Absorbs) },
        { key = "texts",   label = "Texts",             build = Tab(k, B.Texts) },
        { key = "icons",   label = "Icons",             build = Tab(k, B.Icons) },
        { key = "dispel",  label = "Dispel",            build = Tab(k, B.Dispel) },
        { key = "copy",    label = "Copy",              build = Tab(k, B.Copy) },
    }
end

-- Edit Mode panel tabs (looked up by Headers.lua when the movers exist)
function PR:EditTabs(kind)
    local list = {
        { key = "frame",   label = "Frame",   build = Tab(kind, B.Frame, B.Range, B.Tiers) },
        { key = "sorting", label = "Sorting", build = Tab(kind, B.Sorting) },
        { key = "look",    label = "Look",    build = Tab(kind, B.Health, B.Power, B.Borders, B.Absorbs) },
        { key = "texts",   label = "Texts",   build = Tab(kind, B.Texts) },
        { key = "icons",   label = "Icons",   build = Tab(kind, B.Icons) },
        { key = "dispel",  label = "Dispel",  build = Tab(kind, B.Dispel) },
    }
    -- tabs of later files (auras, portraits ...): fn(kind) -> tab or nil
    for _, fn in ipairs(PR.extraEditTabs or {}) do
        local t = fn(kind)
        if t then list[#list + 1] = t end
    end
    return list
end
PR.OptionsB = B          -- section builders for later option files
PR.OptionsTab = Tab

GUI.Options:RegisterPage({
    key = "partyraid", label = "Party & Raid", order = 15, group = "Modules",
    module = "PartyRaid",
    desc = "Party and raid frames: layouts, sorting, size tiers, health, absorbs, indicators, range and dispel highlight.",
    keywords = "party raid group frames healer grid sorting role tank absorb shield heal absorb prediction dispel " ..
        "debuff range marker ready check summon resurrect phase leader assist aggro target hover tiers groups " ..
        "blizzard frames preview",
    tabs = {
        { key = "general", label = "General", subtabs = {
            { key = "preview", label = "Preview & Blizzard", build = Tab(nil, GB.Preview, GB.Blizzard) },
            { key = "look",    label = "Look & Colors",      build = Tab(nil, GB.Look, GB.Colors, GB.Tools) },
        } },
        { key = "party",     label = "Party",         subtabs = PartySubtabs() },
        { key = "raid",      label = "Raid",          subtabs = RaidSubtabs() },
        -- later files (auras, click casting, extras) hand over their tab via PR.optionTabs[key]
        (PR.optionTabs and PR.optionTabs.auras) or { key = "auras", label = "Auras", build = BuildAurasTab },
        (PR.optionTabs and PR.optionTabs.clickcast) or { key = "clickcast", label = "Click Casting", build = BuildClickCastTab },
        (PR.optionTabs and PR.optionTabs.extras) or { key = "extras", label = "Boss & Extras", build = BuildExtrasTab },
    },
})

-- movers created before this file ran get their Edit Mode tabs now
for kind, key in pairs(PR.MOVER or {}) do
    if GUI:GetMover(key) then GUI:SetMoverSettings(key, PR:EditTabs(kind)) end
end

PR.optionsBroken = nil
