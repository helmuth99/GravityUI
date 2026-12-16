-------------------------------------------------------------------------------
-- GravityUI - Global Settings > Unit / Party / Raid Frames + shared option
-- builders
--
-- The tab edits the global look (Core\FrameStyle.lua) and switches every
-- frame group between the global style and its own. The builders below are
-- shared with the Unit Frames and Party & Raid options and their Edit Mode
-- panels: there every category starts with "Use own style" - off, the
-- fields show the global values greyed out (+ "Open global style"); on, they
-- edit the frame group's own values.
-- (loaded before General.lua: hands its tab over via GUI.GlobalTabs.frames)
--
--   UI.OwnRows(S, id, cat, allUnitFrames)   switch + button (never greyed)
--   UI.GlobalHint(L, cat)                   info card + button (module pages)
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
-- "Use own style" switch + "Open global style"
-------------------------------------------------------------------------------
function UI.OwnRows(S, id, cat, allUnitFrames)
    -- frame groups outside the category always use their own values
    if not FS:HasScope(id, cat) then return function() return true end end
    local tip = allUnitFrames
        and "Off: all unit frames use the global style of Global Settings > Unit / Party / Raid Frames (the fields below show it greyed out). On: the fields below set an own look for all unit frames."
        or "Off: this frame uses the global style of Global Settings > Unit / Party / Raid Frames (the fields below show it greyed out). On: the fields below only change this frame."
    local tg = S:Toggle("Use own style", function() return FS:IsOwn(id, cat) end,
        function(v) FS:SetOwn(id, cat, v) end, tip)
    tg.fsKeep = true
    local bt = S:Button(nil, "Open global style", function() FS:Open(cat) end, nil,
        "The global look of every unit and group frame: Global Settings > Unit / Party / Raid Frames.")
    bt.fsKeep = true
    return function() return FS:IsOwn(id, cat) end
end

-- info card at the top of the Unit Frames / Party & Raid pages
function UI.GlobalHint(L, cat)
    local S = L:Section("Global style")
    S:Custom(nil, W:Label(S, "Health colors, absorbs, bar texture and font, range and dispel look and the role " ..
        "icon look are set once for all unit and group frames in Global Settings > Unit / Party / Raid Frames. " ..
        "Single frames can switch on \"Use own style\" in their options.", 12, "text", S:GetWidth() - 28), true)
    S:Button(nil, "Open global style", function() FS:Open(cat) end, "primary",
        "The global look of every unit and group frame: Global Settings > Unit / Party / Raid Frames.")
    return S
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
-- Global Settings > Unit / Party / Raid Frames
-------------------------------------------------------------------------------
-- Party & Raid groups in reading order (FS:Scopes keeps the tiebreak order)
local PR_ORDER = { ["pr.party"] = 1, ["pr.raid"] = 2, ["pr.extra"] = 3, ["pr.cotank"] = 4, ["pr.pets"] = 5,
                   ["pr.targets"] = 6, ["pr.boss"] = 7 }

local function SortGroups(list)
    table.sort(list, function(a, b) return (PR_ORDER[a] or 99) < (PR_ORDER[b] or 99) end)
    return list
end

-- full width sub heading inside a section (starts a new line)
local function SubHead(S, text)
    if S.count % 2 == 1 then S:Skip() end
    S:Custom(nil, W:Label(S, text, 12, "text", S:GetWidth() - 28), true)
end

local USE_TIP = "On: this frame group uses the global style of this page. Off: it uses its own style, set in its " ..
    "own options (starts as a copy of the global look)."

-- "Use the global style on": one switch per frame group of the category
-- (o.groupsOnly: Party & Raid groups only)
local function UseGlobal(L, cat, title, o)
    o = o or {}
    local S = L:Section(title or "Use the Global Style On")
    local pr, uf = {}, {}
    for _, s in ipairs(FS:Scopes(cat)) do
        if FS:Info(s.id).mod == "uf" then
            if not o.groupsOnly then uf[#uf + 1] = s.id end
        else
            pr[#pr + 1] = s.id
        end
    end
    SortGroups(pr)
    if #pr == 0 and #uf == 0 then
        S:Custom(nil, W:Label(S, "No frame group of this client uses it.", 12, "textDim", S:GetWidth() - 28), true)
        return S
    end
    local heads = #pr > 0 and #uf > 0
    local function Switch(id, label)
        S:Toggle(label or FS:Label(id), function() return not FS:IsOwn(id, cat) end,
            function(v) FS:SetOwn(id, cat, not v) end, USE_TIP)
    end
    if heads then SubHead(S, "Party & Raid") end
    for _, id in ipairs(pr) do Switch(id) end
    if heads then SubHead(S, "Unit Frames") end
    for _, id in ipairs(uf) do Switch(id, id == "uf" and "All unit frames" or nil) end
    return S
end

local function GlobalRef(cat) return function() return FS:Global(cat) end end
local function After(cat) return function() FS:Changed(cat) end end

local function BuildHealth(content, width)
    local L = W:Layout(content, width)
    UseGlobal(L, "health")
    UI.Health(L, GlobalRef("health"), After("health"), {
        beforeMode = function(v) FS:BeforeGlobalHealthMode(v) end,
    })
    L:Text("Unit Frames show the first four modes and always the automatic background (\"Like Unit Frames\"). " ..
        "Choosing a gradient mode here switches them to their own style with the current colors.")

    -- offline / dead players: global only (no own style per frame group)
    local st = function() return FS:StatusColors() end
    local S = L:Section("Offline & Dead")
    S:Color("Offline color", CGet(st, "offlineColor"), CSet(st, "offlineColor", After("status")), false,
        "Health bar of players who are offline.")
    S:Color("Dead color", CGet(st, "deadColor"), CSet(st, "deadColor", After("status")), false,
        "Health background of dead players and ghosts.")
    S:Toggle("Dim dead / offline members", Get(st, "dimDeadOffline"), Set(st, "dimDeadOffline", After("status")),
        "Fades the health fill of dead and offline players.")
    L:Text("Applies to every unit frame and every Party & Raid frame (players only; NPCs keep their colors).")
    return L
end

local function BuildAbsorbs(content, width)
    local L = W:Layout(content, width)
    UseGlobal(L, "absorbs")
    GUI.Absorbs.BuildOptions(L, GlobalRef("absorbs"), After("absorbs"))
    return L
end

local function BuildBars(content, width)
    local L = W:Layout(content, width)
    UseGlobal(L, "bars")
    UI.Bars(L, GlobalRef("bars"), After("bars"))
    L:Text("Unit Frames: health and power bars and the left / right / center and power texts. Castbars, aura " ..
        "numbers and texts with a font of their own keep their settings.")
    return L
end

local function BuildRangeDispel(content, width)
    local L = W:Layout(content, width)
    UseGlobal(L, "range", "Use the Global Style On (Out of Range)")
    local S = L:Section("Out of Range")
    UI.RangeRows(S, GlobalRef("range"), After("range"))
    L:Text("Whether a frame fades at all stays a setting of the frame (Party & Raid > Out of Range).")

    UseGlobal(L, "dispel", "Use the Global Style On (Dispel Highlight)")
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

-- role icon table of a Party & Raid group (partyraid.<kind>.icons.role)
local function RoleIconRef(id)
    return function()
        local o = FS:Owner(id)
        local ic = o and o.icons
        local r = type(ic) == "table" and ic.role
        return type(r) == "table" and r or nil
    end
end

local function RefreshGroups()
    local PR = GUI:GetModule("PartyRaid")
    if PR and PR.Refresh then PR:Refresh() else GUI:NotifySettingsChanged() end
end

-- "Show role icons for": one line per group, Tank / Healer / Damage switches
-- (the same fields as Party & Raid > Icons > Role Icon "Show for ...")
local ROLE_COLS = { { "tank", "Tank" }, { "healer", "Healer" }, { "dps", "Damage" } }
local GRID_ROW = 30

local function RoleShowGrid(S, ids, sectionTitle)
    local width = S:GetWidth() - 28
    local labelW = math.floor(width * 0.4)
    local colW = math.floor((width - labelW) / #ROLE_COLS)
    local grid = CreateFrame("Frame", nil, S)
    grid:SetSize(width, GRID_ROW * (#ids + 1))
    grid.items = {}

    for c, col in ipairs(ROLE_COLS) do
        local fs = W:Text(grid, 11, "textDim")
        fs:SetPoint("LEFT", grid, "TOPLEFT", labelW + (c - 1) * colW, -GRID_ROW / 2)
        fs:SetText(col[2])
    end
    for r, id in ipairs(ids) do
        local ref = RoleIconRef(id)
        local row = CreateFrame("Frame", nil, grid)
        row:SetPoint("TOPLEFT", 0, -r * GRID_ROW)
        row:SetSize(width, GRID_ROW)
        local fs = W:Text(row, 12)
        fs:SetPoint("LEFT", 0, 0)
        fs:SetWidth(labelW - 8)
        fs:SetText(FS:Label(id))
        for c, col in ipairs(ROLE_COLS) do
            local key = col[1]
            local tg = W:Toggle(row, nil, function() local t = ref() return t and t[key] end, function(v)
                local t = ref()
                if not t then return end
                t[key] = v and true or false
                RefreshGroups()
            end)
            tg:SetPoint("LEFT", row, "LEFT", labelW + (c - 1) * colW, 0)
            W:SetTooltip(tg, GUI:Tr(FS:Label(id)) .. " - " .. GUI:Tr(col[2]),
                "Shows the role icon for this role. Same setting as Party & Raid > Icons > Role Icon.")
            grid.items[#grid.items + 1] = { tg = tg, on = function() local t = ref() return t and t.enabled end }
        end
        -- findable through the settings search
        if GUI.Options and GUI.Options.buildCtx then GUI.Options:RegisterRow(FS:Label(id), sectionTitle, row) end
    end

    function grid:Refresh()
        for _, it in ipairs(self.items) do
            it.tg:Refresh()
            W:SetEnabled(it.tg, it.on() and true or false)
        end
    end
    grid:Refresh()
    grid.layoutHeight = grid:GetHeight()
    return grid
end

local function BuildRole(content, width)
    local L = W:Layout(content, width)
    -- (the unit frame scopes stay; role icons matter for the group frames only)
    UseGlobal(L, "role", nil, { groupsOnly = true })
    local S = L:Section("Role Icons")
    UI.RoleLook(S, GlobalRef("role"), After("role"), { letters = true,
        lettersTip = "Party & Raid only: shows T / H / D in the role colors; the size is the font size." })
    S:Button(nil, "Role colors", function()
        if GUI.Options and GUI.Options.Open then GUI.Options:Open("general", "colors") end
    end, nil, "The role colors: Global Settings > Colors > Role Colors.")
    L:Text("Whether an icon shows, its size and position stay settings of every frame.")

    local ids = {}
    for _, s in ipairs(FS:Scopes("role")) do
        if FS:Info(s.id).mod == "pr" and RoleIconRef(s.id)() then ids[#ids + 1] = s.id end
    end
    if #ids > 0 then
        local title = "Show Role Icons For"
        S = L:Section(title)
        S:Custom(nil, RoleShowGrid(S, SortGroups(ids), title), true)
        L:Text("Same settings as Party & Raid > Icons > Role Icon (\"Show for tanks / healers / damage\"). Greyed " ..
            "out: the role icon of that frame group is turned off.")
    end
    return L
end

GUI.GlobalTabs = GUI.GlobalTabs or {}
GUI.GlobalTabs.frames = {
    key = "frames", label = "Unit / Party / Raid Frames",
    subtabs = {
        { key = "health",  label = "Health",               build = BuildHealth },
        { key = "absorbs", label = "Absorbs & Prediction", build = BuildAbsorbs },
        { key = "bars",    label = "Bars & Fonts",         build = BuildBars },
        { key = "dispel",  label = "Range & Dispel",       build = BuildRangeDispel },
        { key = "role",    label = "Role Icons",           build = BuildRole },
    },
}
