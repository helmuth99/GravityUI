-------------------------------------------------------------------------------
-- GravityUI - Data Panels: Designed Bar options
-- Tab "Designed Bar" on the Data Panels page (everything) and the Edit Mode
-- panel of the bar's mover (layout, look, visibility). Getters read the
-- profile lazily, so built pages keep working after a profile switch.
-------------------------------------------------------------------------------
local _, GUI = ...
local DP = GUI:GetModule("DataPanels")
if not (DP and DP.Bar) then return end

local BAR, W, T = DP.Bar, GUI.Widgets, GUI.Theme
local DB = BAR.DB

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local PLACE_ITEMS = Items({ { "LEFT", "Left" }, { "CENTER", "Center" }, { "RIGHT", "Right" }, { "OFF", "Remove" } })
local ADD_ITEMS = Items({ { "OFF", "Not on the bar" }, { "LEFT", "Add left" }, { "CENTER", "Add center" }, { "RIGHT", "Add right" } })
local ICON_COLORS = Items({ { "white", "White" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local VALUE_COLORS = Items({ { "white", "White" }, { "accent", "Accent color" }, { "class", "Class color" },
                             { "panels", "Data Panels value color" }, { "custom", "Custom" } })
local LINE_POS = Items({ { "TOP", "Top" }, { "BOTTOM", "Bottom" }, { "BOTH", "Top and bottom" }, { "NONE", "None" } })
local LINE_COLORS = Items({ { "accent", "Accent color" }, { "class", "Class color" }, { "theme", "Theme border" }, { "custom", "Custom" } })
local GRADIENT_ITEMS = Items({ { "VERTICAL", "Vertical (bottom to top)" }, { "HORIZONTAL", "Horizontal (left to right)" } })
local STRATA_ITEMS = Items({ { "BACKGROUND", "Background" }, { "LOW", "Low" }, { "MEDIUM", "Medium" }, { "HIGH", "High" }, { "DIALOG", "Dialog" } })
local VIS_ITEMS = Items({ { "always", "Always" }, { "combat", "In combat" }, { "nocombat", "Out of combat" },
                          { "group", "In a group" }, { "party", "In a party (not raid)" }, { "raid", "In a raid" },
                          { "solo", "Solo" }, { "hidden", "Hidden" } })

local function StatusbarItems()
    local out = { { value = "", text = "Flat color" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

-- lazy refs
local function Root() return DB() end
local function Sub(k) return function() return DB()[k] end end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k, after) return function(v) ref()[k] = v; if after then after() end end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k, after) return function(r, g, b, a) ref()[k] = { r, g, b, a }; if after then after() end end end

local function RL() BAR:Layout() end
local function RS() BAR:Style() end
local function RV() BAR:UpdateVisibility() end

local function Rebuild()
    C_Timer.After(0, function()
        local O = GUI.Options
        if O and O.InvalidatePages then O:InvalidatePages() end
    end)
end

local B = {}
BAR.OptionBuilders = B

-------------------------------------------------------------------------------
-- Layout
-------------------------------------------------------------------------------
function B.Layout(L)
    local S = L:Section("Layout")
    S:Toggle("Full screen width", Get(Root, "fullWidth"), Set(Root, "fullWidth", RL),
        "Off: the bar uses its own width (move it in Edit Mode).")
    S:DependsOn(S:Slider("Width", 200, 4000, 1, Get(Root, "width"), Set(Root, "width", RL), nil, W.PX),
        function() return not DB().fullWidth end)
    S:Slider("Height", 14, 60, 1, Get(Root, "height"), Set(Root, "height", RL), nil, W.PX)
    S:Slider("Icon size", 8, 40, 1, Get(Root, "iconSize"), Set(Root, "iconSize", RL), nil, W.PX)
    S:Slider("Space between modules", 0, 40, 1, Get(Root, "spacing"), Set(Root, "spacing", RL), nil, W.PX)
    S:Slider("Space at the ends", 0, 80, 1, Get(Root, "padding"), Set(Root, "padding", RL), nil, W.PX)
    S:Toggle("Dividers between modules", Get(Root, "dividers"), Set(Root, "dividers", RL), "Thin lines in the border color.")
    S:Dropdown("Frame strata", STRATA_ITEMS, Get(Root, "strata"), Set(Root, "strata", RS), W.TIP_STRATA)
end

-------------------------------------------------------------------------------
-- Look
-------------------------------------------------------------------------------
function B.Look(L)
    local bg = Sub("background")
    local S = L:Section("Background")
    S:Color("Background color", CGet(bg, "color"), CSet(bg, "color", RS), true)
    S:Dropdown("Texture", StatusbarItems, Get(bg, "texture"), Set(bg, "texture", RS))
    S:Toggle("Gradient", Get(bg, "gradient"), Set(bg, "gradient", RS), "Fades from the background color to the second color.")
    local gradient = function() return DB().background.gradient end
    S:DependAll(gradient,
        S:Color("Second color", CGet(bg, "color2"), CSet(bg, "color2", RS), true),
        S:Dropdown("Gradient direction", GRADIENT_ITEMS, Get(bg, "gradientDir"), Set(bg, "gradientDir", RS)))

    local ln = Sub("line")
    S = L:Section("Accent Line")
    S:Dropdown("Position", LINE_POS, Get(ln, "pos"), Set(ln, "pos", RS))
    local lineOn = function() return DB().line.pos ~= "NONE" end
    S:DependAll(lineOn,
        S:Dropdown("Color", LINE_COLORS, Get(ln, "mode"), Set(ln, "mode", RS)),
        S:Slider("Thickness", 1, 4, 1, Get(ln, "size"), Set(ln, "size", RS), nil, W.PX),
        S:Slider("Opacity", 0, 1, 0.05, Get(ln, "alpha"), Set(ln, "alpha", RS), nil, W.PCT))
    S:DependsOn(S:Color("Custom line color", CGet(ln, "color"), CSet(ln, "color", RS)),
        function() return lineOn() and DB().line.mode == "custom" end)

    S = L:Section("Icons and Values")
    S:Dropdown("Icon color", ICON_COLORS, Get(Root, "iconColor"), Set(Root, "iconColor", RS),
        "Hovered modules always light up in the accent color.")
    S:DependsOn(S:Color("Custom icon color", CGet(Root, "iconCustom"), CSet(Root, "iconCustom", RS)),
        function() return DB().iconColor == "custom" end)
    S:Dropdown("Value color", VALUE_COLORS, Get(Root, "valueColor"), Set(Root, "valueColor", RL),
        "Warning colors (low durability, high latency ...) still win while active.")
    S:DependsOn(S:Color("Custom value color", CGet(Root, "valueCustom"), CSet(Root, "valueCustom", RL)),
        function() return DB().valueColor == "custom" end)
    S:Toggle("Underline on hover", Get(Root, "underline"), Set(Root, "underline", RS), "An accent line under the hovered module.")

    S = L:Section("Font")
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(Root, "font"), Set(Root, "font", RL),
        "Global font = the Data Panels font.")
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(Root, "outline"), Set(Root, "outline", RL))
    S:Slider("Font size", 0, 32, 1, Get(Root, "fontSize"), Set(Root, "fontSize", RL), "0 = the Data Panels font size.")
    S:Slider("Clock size", 8, 40, 1, Get(Root, "clockSize"), Set(Root, "clockSize", RL),
        "The time in the center section gets this size.")
end

-------------------------------------------------------------------------------
-- Visibility
-------------------------------------------------------------------------------
function B.Visibility(L)
    local S = L:Section("Visibility")
    S:Dropdown("Show bar", VIS_ITEMS, Get(Root, "visibility"), Set(Root, "visibility", function()
        RV()
        DP:QueueSubscriptions()
    end), "In combat the bar only fades (its secure buttons cannot be hidden in combat).")
    local visible = function() return DB().visibility ~= "hidden" end
    S:DependAll(visible,
        S:Slider("Opacity", 0, 1, 0.05, Get(Root, "alpha"), Set(Root, "alpha", RV), nil, W.PCT),
        S:Toggle("Fade until hovered", Get(Root, "mouseover"), Set(Root, "mouseover", RV)))
    S:DependsOn(S:Slider("Faded opacity", 0, 1, 0.05, Get(Root, "mouseoverAlpha"), Set(Root, "mouseoverAlpha", RV), nil, W.PCT),
        function() return visible() and DB().mouseover end)
    S:DependAll(visible,
        S:Toggle("Hide in pet battles", Get(Root, "hidePetBattle"), Set(Root, "hidePetBattle", RV)),
        S:Toggle("Hide in vehicles", Get(Root, "hideVehicle"), Set(Root, "hideVehicle", RV)))
    S:Toggle("Lock in combat", Get(Root, "combatLock"), Set(Root, "combatLock", function()
        if BAR.ApplyLock then BAR:ApplyLock() end
    end), "In combat clicks on the bar do nothing: no game menu, hearthstone, teleport or data text click by accident. An open teleport list closes when combat starts. Tooltips: Data Texts > Tooltips in combat.")
end

-------------------------------------------------------------------------------
-- Modules
-------------------------------------------------------------------------------
local function SectionItems(sec)
    local out = {}
    for _, it in ipairs(DB().items) do
        if it.on and it.section == sec and BAR:Available(it.key) then out[#out + 1] = it end
    end
    return out
end

-- place a module: a section (appended at its end) or "OFF"
local function SetPlace(key, v)
    local it, i = BAR:Item(key)
    if not it then return end
    if v == "OFF" then
        it.on = false
    elseif not it.on or it.section ~= v then
        local items = DB().items
        table.remove(items, i)
        it.on, it.section = true, v
        items[#items + 1] = it
    end
    BAR:Layout()
    DP:QueueSubscriptions()
    Rebuild()
end

local function ModuleRow(S, sec, j)
    local width = S:GetWidth() - 28
    local row = CreateFrame("Frame", nil, S)
    row:SetSize(width, W.CONTROL_H)
    local function Cur() return SectionItems(sec)[j] end
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", 0, 0)
    local fs = W:Text(row, 12)
    fs:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    local function Move(delta)
        local it = Cur()
        if not it then return end
        BAR:MoveItem(it.key, delta)
        GUI:NotifySettingsChanged()
    end
    local down = W:Button(row, "Down", 52, 22, function() Move(1) end)
    down:SetPoint("RIGHT", 0, 0)
    local up = W:Button(row, "Up", 40, 22, function() Move(-1) end)
    up:SetPoint("RIGHT", down, "LEFT", -4, 0)
    local dd = W:Dropdown(row, nil, 130, PLACE_ITEMS,
        function() local it = Cur() return it and it.section or "OFF" end,
        function(v) local it = Cur() if it then SetPlace(it.key, v) end end)
    dd:SetPoint("RIGHT", up, "LEFT", -10, 0)
    fs:SetPoint("RIGHT", dd, "LEFT", -8, 0)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        local it = Cur()
        local desc = it and BAR:Desc(it.key)
        if not desc then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:AddLine(BAR:Label(it.key), 1, 1, 1)
        GameTooltip:AddLine(desc, 0.75, 0.77, 0.8, true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    function row:Refresh()
        local it = Cur()
        if not it then
            fs:SetText("")
            icon:Hide()
            return
        end
        icon:SetTexture(BAR.Icon(it.key))
        icon:Show()
        fs:SetText(BAR:Label(it.key))
        W:Refresh(dd)
        W:SetEnabled(up, j > 1)
        W:SetEnabled(down, j < #SectionItems(sec))
    end
    row:Refresh()
    return S:Custom(nil, row, true)
end

function B.Modules(L)
    BAR:Normalize()
    for _, sec in ipairs({ { "LEFT", "Left Modules" }, { "CENTER", "Center Modules" }, { "RIGHT", "Right Modules" } }) do
        local S = L:Section(sec[2])
        local n = #SectionItems(sec[1])
        if n == 0 then
            local fs = W:Label(S, "Empty. Add modules below.", 12, "textDim", 300)
            S:Custom(nil, fs, true)
        end
        for j = 1, n do ModuleRow(S, sec[1], j) end
    end
    -- modules not on the bar
    local off = {}
    for _, it in ipairs(DB().items) do
        if not it.on and BAR:Available(it.key) then off[#off + 1] = it.key end
    end
    table.sort(off, function(a, b) return BAR:Label(a) < BAR:Label(b) end)
    if #off > 0 then
        local S = L:Section("More Modules")
        for _, key in ipairs(off) do
            S:Dropdown(BAR:Label(key), ADD_ITEMS, function()
                local it = BAR:Item(key)
                return (it and it.on) and it.section or "OFF"
            end, function(v) SetPlace(key, v) end, BAR:Desc(key))
        end
    end
    L:Text("Values, tooltips and clicks come from the Data Texts (their settings: Data Texts tab). Left / right modules line up from the bar's ends, center modules around the middle.")
end

-------------------------------------------------------------------------------
-- Game menu + hearthstone
-------------------------------------------------------------------------------
function B.Menu(L)
    local S = L:Section("Game Menu")
    S:Toggle("Hide Blizzard's micro menu", Get(Root, "hideBlizzMicro"), Set(Root, "hideBlizzMicro", function() BAR:UpdateMicroHide() end),
        "While the Game Menu module is on the bar.")
    S:Skip()
    for _, name in ipairs(BAR.MicroButtons and BAR.MicroButtons() or {}) do
        S:Toggle(BAR.MicroLabel(name), function() return not DB().menuHidden[name] end, function(v)
            DB().menuHidden[name] = (not v) or nil
            RL()
        end)
    end
end

function B.Hearth(L)
    local h = Sub("hearth")
    local S = L:Section("Hearthstone")
    S:Dropdown("Hearthstone", function()
        local out = { { value = 0, text = "Automatic" } }
        for _, e in ipairs(BAR.HearthList and BAR:HearthList() or {}) do
            out[#out + 1] = { value = e.id, text = (BAR.ItemInfo and BAR.ItemInfo(e.id)) or tostring(e.id) }
        end
        return out
    end, Get(h, "item"), Set(h, "item", function() if BAR.ApplyHearth then BAR:ApplyHearth() end end),
        "Automatic: the Hearthstone item, otherwise your first hearthstone toy. Also on right click of the module.")
    S:Toggle("Random toy", Get(h, "random"), Set(h, "random", function()
        BAR.randomPick = nil
        if BAR.ApplyHearth then BAR:ApplyHearth() end
    end), "Picks a random hearthstone toy, a new one after every use.")
end

-------------------------------------------------------------------------------
-- Tab + Edit Mode
-------------------------------------------------------------------------------
function B.Teleports(L)
    local tp = Sub("teleports")
    local function RB() if BAR.BuildTeleports then BAR:BuildTeleports() end end
    local S = L:Section("Teleports")
    S:Toggle("Current season", Get(tp, "season"), Set(tp, "season", RB), "Teleports of the current Mythic+ season dungeons.")
    S:Toggle("Dungeons by expansion", Get(tp, "dungeons"), Set(tp, "dungeons", RB),
        "Every other dungeon teleport you earned, one category per expansion.")
    S:Toggle("Raids", Get(tp, "raids"), Set(tp, "raids", RB), "Raid teleports (achievement rewards).")
    S:Toggle("Class & race", Get(tp, "class"), Set(tp, "class", RB),
        "Mage teleports (in expansion order), Death Gate, Dreamwalk, Zen Pilgrimage, Astral Recall, racials.")
    S:Toggle("Toys & items", Get(tp, "toys"), Set(tp, "toys", RB),
        "Wormhole generators, Dalaran / Garrison Hearthstone, Kirin Tor rings, tabards and other teleport items you own.")
    S:Toggle("Open the first category", Get(tp, "openFirst"), Set(tp, "openFirst", RB),
        "The list opens with its first category unfolded. Off: only the category column.")
end

-------------------------------------------------------------------------------
-- Tab + Edit Mode
-------------------------------------------------------------------------------
function DP.BuildBarTab(content, width)
    local L = W:Layout(content, width)
    local S = L:Section("Designed Bar")
    S:Toggle("Enable Designed Bar", Get(Root, "enabled"), Set(Root, "enabled", function()
        BAR:Refresh()
        GUI:NotifySettingsChanged()
    end), "A ready-made info bar in the GravityUI look: icons, values, the game menu, hearthstone and teleports.")
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, "primary", "Move the bar (own width) and edit it in place.")
    L:Text("Every data text can be a module; on top: the game menu, the hearthstone (left click uses it, right click picks it) and the teleport list (class spells, toys, Mythic+ dungeons).")
    B.Modules(L)
    B.Layout(L)
    B.Look(L)
    B.Menu(L)
    B.Hearth(L)
    B.Teleports(L)
    B.Visibility(L)
    return L
end

local function Tab(...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L) end
        return L
    end
end

function BAR:EditTabs()
    return {
        { key = "layout",     label = "Layout",     build = Tab(B.Layout) },
        { key = "look",       label = "Look",       build = Tab(B.Look) },
        { key = "visibility", label = "Visibility", build = Tab(B.Visibility) },
    }
end
