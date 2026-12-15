-------------------------------------------------------------------------------
-- GravityUI - Frame Style page (Frames & Bars) + shared option builders
--
-- The page edits the global look (Core\FrameStyle.lua). The builders below
-- are shared with the Unit Frames and Party & Raid options and their Edit
-- Mode panels: there every category starts with "Use own style" - off, the
-- fields show the global values greyed out (+ "Open Frame Style"); on, they
-- edit the frame group's own values.
--
--   UI.OwnRows(S, id, cat, allUnitFrames)   switch + button (never greyed)
--   UI.Grey(L, n0, fn)                     greys every row of the sections
--                                          added to L after index n0 while
--                                          fn() is false
--   UI.Health(L, ref, after, o)             o.uf (four modes only), o.head(S),
--                                          o.beforeMode(v)
--   UI.Bars(L, ref, after, o)               o.textureItems, o.shared (PR note)
--   UI.RangeRows(S, ref, after)
--   UI.DispelLook(S, ref, after)
--   UI.RoleLook(S, ref, after, o)           o.letters (Party & Raid)
-- ref() returns the table in the shared schema (lazy), after() applies.
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local T = GUI.Theme
local FS = GUI.FrameStyle
if not FS then return end

local UI = {}
FS.UI = UI

local WHITE = { 1, 1, 1 }

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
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

local function Sub(ref, key)
    return function()
        local t = ref()
        t = type(t) == "table" and t[key] or nil
        return type(t) == "table" and t or nil
    end
end

UI.Get, UI.Set, UI.CGet, UI.CSet, UI.Sub = Get, Set, CGet, CSet, Sub

UI.HEALTH_MODES_UF = Items(GUI.Colors.HEALTH_MODES)
UI.HEALTH_MODES = (function()
    local list = {}
    for _, e in ipairs(GUI.Colors.HEALTH_MODES) do list[#list + 1] = e end
    list[#list + 1] = { "gradient", "Health gradient (red - yellow - green)" }
    list[#list + 1] = { "classGradient", "Gradient to class color" }
    return Items(list)
end)()
UI.BG_MODES = Items({ { "auto", "Like Unit Frames" }, { "custom", "Custom color" }, { "class", "Class color" },
                      { "fill", "Darkened bar color" } })

local POINTS = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }
local function PointItems()
    local out = {}
    for _, p in ipairs(POINTS) do out[#out + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end
    return out
end

function UI.StatusbarItems(label)
    return function()
        local out = { { value = "", text = label or "Theme statusbar" } }
        for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
        return out
    end
end

local function FontItems()
    local out = { { value = "", text = "Theme font" } }
    for _, it in ipairs(W:MediaItems("font")) do out[#out + 1] = it end
    return out
end
UI.FontItems = FontItems

local OUTLINES = {
    { value = "global",       text = "Theme outline" },
    { value = "",             text = "None" },
    { value = "OUTLINE",      text = "Outline" },
    { value = "THICKOUTLINE", text = "Thick outline" },
}
UI.OUTLINES = OUTLINES

-------------------------------------------------------------------------------
-- "Use own style" switch + "Open Frame Style"
-------------------------------------------------------------------------------
function UI.OwnRows(S, id, cat, allUnitFrames)
    -- frame groups outside the category always use their own values
    if not FS:HasScope(id, cat) then return function() return true end end
    local tip = allUnitFrames
        and "Off: all unit frames use the global look of Frame Style (the fields below show it greyed out). On: the fields below set an own look for all unit frames."
        or "Off: this frame uses the global look of Frame Style (the fields below show it greyed out). On: the fields below only change this frame."
    local tg = S:Toggle("Use own style", function() return FS:IsOwn(id, cat) end,
        function(v) FS:SetOwn(id, cat, v) end, tip)
    tg.fsKeep = true
    local bt = S:Button(nil, "Open Frame Style", function() FS:Open(cat) end, nil,
        "The global look of every unit and group frame: Frames & Bars > Frame Style.")
    bt.fsKeep = true
    return function() return FS:IsOwn(id, cat) end
end

function UI.Grey(L, n0, fn)
    for i = (n0 or 0) + 1, #L.widgets do
        local s = L.widgets[i]
        if type(s) == "table" and s.widgets and s.DependsOn then
            for _, w in ipairs(s.widgets) do
                if not w.fsKeep then s:DependsOn(w, fn) end
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Category builders
-------------------------------------------------------------------------------
function UI.Health(L, ref, after, o)
    o = o or {}
    local function Mode() local t = ref() return t and t.colorMode end
    local function BgMode() local t = ref() return t and t.bgMode end
    local function Dark() local m = Mode() return m == "dark" or m == "darkgrey" end
    local S = L:Section(o.title or "Health Colors")
    if o.head then o.head(S) end
    S:Dropdown("Health color", o.uf and UI.HEALTH_MODES_UF or UI.HEALTH_MODES, Get(ref, "colorMode"), function(v)
        if o.beforeMode then o.beforeMode(v) end
        local t = ref()
        if not t then return end
        t.colorMode = v
        if after then after() end
    end, o.uf and "Fill and missing health colors of the health bars." or
        "The first four modes look the same everywhere. The gradient modes are shown by the group frames only (unit frames use the class color).")
    S:DependsOn(S:Color("Dark bar color", CGet(ref, "darkColor"), CSet(ref, "darkColor", after), false,
        "Fill color in the dark modes."), Dark)
    S:DependsOn(S:Color("Missing health color", CGet(ref, "missingColor"), CSet(ref, "missingColor", after), false,
        "Missing part in \"Dark - gray missing health\"."), function() return Mode() == "darkgrey" end)
    S:DependsOn(S:Color("Custom health color", CGet(ref, "customColor"), CSet(ref, "customColor", after), false,
        "Used when Health color is set to Custom color."), function() return Mode() == "custom" end)
    if o.uf then return end
    S:Slider("Health bar opacity", 0.1, 1, 0.05, Get(ref, "opacity"), Set(ref, "opacity", after), nil, W.PCT)

    local gr = Sub(ref, "gradient")
    local function Grad() local m = Mode() return m == "gradient" or m == "classGradient" end
    S = L:Section("Health Gradient")
    S:DependsOn(S:Color("Low health", CGet(gr, "low"), CSet(gr, "low", after), false,
        "Used by \"Health gradient\" and \"Gradient to class color\"."), Grad)
    S:DependsOn(S:Color("Half health", CGet(gr, "mid"), CSet(gr, "mid", after)), Grad)
    S:DependsOn(S:Color("Full health", CGet(gr, "high"), CSet(gr, "high", after), false,
        "\"Gradient to class color\" uses the class color instead."), function() return Mode() == "gradient" end)

    S = L:Section("Health Background")
    local ownBg = function() return not Dark() end
    S:DependsOn(S:Dropdown("Background", UI.BG_MODES, Get(ref, "bgMode"), Set(ref, "bgMode", after),
        "The dark modes bring their own background. \"Like Unit Frames\" = the bar color darkened (unit frames always use it)."), ownBg)
    S:DependsOn(S:Color("Background color", CGet(ref, "bgColor"), CSet(ref, "bgColor", after), false,
        "Used by \"Custom color\"."), function() return ownBg() and BgMode() == "custom" end)
    S:DependsOn(S:Slider("Background opacity", 0, 1, 0.05, Get(ref, "bgAlpha"), Set(ref, "bgAlpha", after),
        "Not used by \"Like Unit Frames\" and the dark modes.", W.PCT), function() return ownBg() and BgMode() ~= "auto" end)
end

function UI.Bars(L, ref, after, o)
    o = o or {}
    local S = L:Section(o.title or "Bars & Font")
    if o.head then o.head(S) end
    S:Dropdown("Bar texture", o.textureItems or UI.StatusbarItems("Theme statusbar"), Get(ref, "texture"),
        Set(ref, "texture", after), o.textureTip or "Texture of the health and power bars.")
    local shared = o.shared and " Shared by every Party & Raid group with its own style (Party & Raid > General)." or ""
    S:Toggle("Smooth bars", Get(ref, "smooth"), Set(ref, "smooth", after), "Animate health and power changes." .. shared)
    S:Dropdown("Frame font", FontItems, Get(ref, "font"), Set(ref, "font", after),
        "Font of the frame texts unless a text sets a font of its own." .. shared)
    S:Dropdown("Default outline", OUTLINES, Get(ref, "outline"), Set(ref, "outline", after),
        "Outline of the frame texts set to \"Global outline\"." .. shared)
end

function UI.RangeRows(S, ref, after)
    return S:Slider("Out of range opacity", 0.05, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", after), nil, W.PCT)
end

function UI.DispelLook(S, ref, after)
    local ic = Sub(ref, "icon")
    local A = GUI.Absorbs
    S:Dropdown("Overlay", A.DISPEL_OVERLAY, Get(ref, "overlay"), Set(ref, "overlay", after),
        "\"Health fill only\" colors the current health, \"Whole bar\" the full bar.")
    S:Slider("Overlay opacity", 0.05, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", after))
    S:Slider("Border (pixels)", 0, 6, 1, Get(ref, "border"), Set(ref, "border", after), "0 = no colored border.")
    S:Toggle("Show debuff type icon", Get(ic, "enabled"), Set(ic, "enabled", after))
    S:Slider("Icon size", 6, 48, 1, Get(ic, "size"), Set(ic, "size", after))
    S:Dropdown("Icon anchor", PointItems, Get(ic, "point"), Set(ic, "point", after))
    S:Slider("Icon offset X", -100, 100, 1, Get(ic, "x"), Set(ic, "x", after))
    S:Slider("Icon offset Y", -100, 100, 1, Get(ic, "y"), Set(ic, "y", after))
end

-- o.letters: "Letters instead of icons" (Party & Raid); o.on(): extra condition
function UI.RoleLook(S, ref, after, o)
    o = o or {}
    local function RoleStyles()
        local out = {}
        for _, e in ipairs(GUI.Colors.ROLE_STYLES) do out[#out + 1] = { value = e.value, text = e.text } end
        return out
    end
    local on = o.on or function() return true end
    S:DependsOn(S:Dropdown("Style", RoleStyles, Get(ref, "style"), Set(ref, "style", after),
        "\"GravityUI\" icons can be colored; the Blizzard styles keep their own colors."), on)
    S:DependsOn(S:Dropdown("Color", GUI.Colors.ROLE_COLOR_MODES, Get(ref, "color"), Set(ref, "color", after),
        "GravityUI icons and role letters. \"Role colors\" = Global Settings > Colors > Role colors."), on)
    if o.letters then
        S:DependsOn(S:Toggle("Letters instead of icons", Get(ref, "text"), Set(ref, "text", after),
            o.lettersTip or "Shows T / H / D in the role colors; the size is the font size."), on)
    end
    local function Custom() local t = ref() return on() and t and t.color == "custom" end
    S:DependsOn(S:Color("Tank color", CGet(ref, "tankColor"), CSet(ref, "tankColor", after), false, "Used with Color = Custom."), Custom)
    S:DependsOn(S:Color("Healer color", CGet(ref, "healerColor"), CSet(ref, "healerColor", after), false, "Used with Color = Custom."), Custom)
    S:DependsOn(S:Color("Damage color", CGet(ref, "dpsColor"), CSet(ref, "dpsColor", after), false, "Used with Color = Custom."), Custom)
end

-------------------------------------------------------------------------------
-- Frame Style page
-------------------------------------------------------------------------------
local function ScopeName(id)
    local i = FS:Info(id)
    if i.mod == "uf" and i.key then return GUI:Tr("%s (Unit Frames)"):format(GUI:Tr(FS:Label(id))) end
    return GUI:Tr(FS:Label(id))
end

local function UsedByText(cat)
    local glob, own = {}, {}
    for _, s in ipairs(FS:Scopes(cat)) do
        local list = s.own and own or glob
        list[#list + 1] = ScopeName(s.id)
    end
    return ("|cff55dd77%s:|r %s\n|cffffbb44%s:|r %s"):format(GUI:Tr("Global style"),
        #glob > 0 and table.concat(glob, ", ") or GUI:Tr("none"), GUI:Tr("Own style"),
        #own > 0 and table.concat(own, ", ") or GUI:Tr("none"))
end

local function UsedBy(L, cat, title)
    local S = L:Section(title or "Used By")
    local label = W:Label(S, UsedByText(cat), 11, "text", S:GetWidth() - 28)
    label.text.guiNoTr = true
    label:SetHeight(math.max(label:GetHeight(), 44))
    label.layoutHeight = label:GetHeight()
    function label:Refresh() self.text:SetText(UsedByText(cat)) end
    S:Custom(nil, label, true)
    for _, s in ipairs(FS:Scopes(cat)) do
        local id = s.id
        S:DependsOn(S:Button(ScopeName(id), "Back to global", function()
            FS:SetOwn(id, cat, false)
            GUI:NotifySettingsChanged()
        end, nil, "Drops the own style of this frame group: it shows the global look again."), function()
            return FS:IsOwn(id, cat)
        end)
    end
    return S
end

local function GlobalRef(cat) return function() return FS:Global(cat) end end
local function After(cat) return function() FS:Changed(cat) end end

local function BuildHealth(content, width)
    local L = W:Layout(content, width)
    UsedBy(L, "health")
    UI.Health(L, GlobalRef("health"), After("health"), {
        beforeMode = function(v) FS:BeforeGlobalHealthMode(v) end,
    })
    L:Text("Unit Frames show the first four modes and always the automatic background (\"Like Unit Frames\"). " ..
        "Choosing a gradient mode here switches them to their own style with the current colors.")
    return L
end

local function BuildAbsorbs(content, width)
    local L = W:Layout(content, width)
    UsedBy(L, "absorbs")
    GUI.Absorbs.BuildOptions(L, GlobalRef("absorbs"), After("absorbs"))
    return L
end

local function BuildBars(content, width)
    local L = W:Layout(content, width)
    UsedBy(L, "bars")
    UI.Bars(L, GlobalRef("bars"), After("bars"))
    L:Text("Unit Frames: health and power bars and the left / right / center and power texts. Castbars, aura " ..
        "numbers and texts with a font of their own keep their settings.")
    return L
end

local function BuildRangeDispel(content, width)
    local L = W:Layout(content, width)
    UsedBy(L, "range", "Used By (Out of Range)")
    local S = L:Section("Out of Range")
    UI.RangeRows(S, GlobalRef("range"), After("range"))
    L:Text("Whether a frame fades at all stays a setting of the frame (Party & Raid > Out of Range).")

    UsedBy(L, "dispel", "Used By (Dispel Highlight)")
    S = L:Section("Dispel Highlight")
    UI.DispelLook(S, GlobalRef("dispel"), After("dispel"))
    L:Text("Which debuffs are highlighted (off / all / only what you can dispel) stays a setting of every frame.")

    S = L:Section("Debuff Type Colors")
    local dc = function() return FS:DispelColors() end
    for _, dtype in ipairs(GUI.Colors.DISPEL_TYPES) do
        S:Color(dtype, CGet(dc, dtype), CSet(dc, dtype, After("dispel")))
    end
    L:Text("The debuff type colors are shared by every frame (unit frames, group frames and their auras).")
    return L
end

local function BuildRole(content, width)
    local L = W:Layout(content, width)
    UsedBy(L, "role")
    local S = L:Section("Role Icons")
    UI.RoleLook(S, GlobalRef("role"), After("role"), { letters = true,
        lettersTip = "Party & Raid only: shows T / H / D in the role colors; the size is the font size." })
    S:Button(nil, "Role colors", function()
        if GUI.Options and GUI.Options.Open then GUI.Options:Open("general", "colors") end
    end, nil, "The role colors: Global Settings > Colors > Role Colors.")
    L:Text("Whether an icon shows, its size and position stay settings of every frame.")
    return L
end

GUI.Options:RegisterPage({
    key = "framestyle", label = "Frame Style", order = 12, group = "Frames & Bars",
    desc = "One look for the Unit Frames and every Party & Raid frame group: health colors, absorbs, bars and font, range, dispel highlight and role icons. Single frames can use an own style.",
    keywords = "frame style look global health color absorb shield heal prediction texture font outline smooth range dispel debuff type colors role icons unit frames party raid",
    tabs = {
        { key = "health",  label = "Health",               build = BuildHealth },
        { key = "absorbs", label = "Absorbs & Prediction", build = BuildAbsorbs },
        { key = "bars",    label = "Bars & Font",          build = BuildBars },
        { key = "dispel",  label = "Range & Dispel",       build = BuildRangeDispel },
        { key = "role",    label = "Role Icons",           build = BuildRole },
    },
})
