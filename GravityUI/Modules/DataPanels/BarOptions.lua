-------------------------------------------------------------------------------
-- GravityUI - Data Panels: Designed Bars options
-- Tab "Designed Bars" on the Data Panels page: overview (master switch, one
-- card per bar, "+ New bar", shared game menu / hearthstone / teleport
-- settings) and one page per bar (modules, layout, look, visibility). The
-- Edit Mode panel of every bar mover gets the layout / look / visibility
-- tabs of that bar. Getters read the profile lazily.
-------------------------------------------------------------------------------
local _, GUI = ...
local DP = GUI:GetModule("DataPanels")
if not (DP and DP.Bar) then return end

local BAR, W, T, U = DP.Bar, GUI.Widgets, GUI.Theme, GUI.Utils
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
                             { "panels", "Like Data Panels (Style)" }, { "custom", "Custom" } })
local LABEL_COLORS = Items({ { "panels", "Like Data Panels (Style)" }, { "white", "White" }, { "accent", "Accent color" },
                             { "class", "Class color" }, { "custom", "Custom" } })
local WARN_ITEMS = Items({ { "texts", "Like Data Texts" }, { "off", "Off on this bar" } })
local OUTLINE_ITEMS = Items({ { "global", "Like Data Panels (Style)" }, { "", "None" }, { "OUTLINE", "Outline" }, { "THICKOUTLINE", "Thick outline" } })
local function FontItems()
    local out = { { value = "", text = "Like Data Panels (Style)" } }
    for _, it in ipairs(W:MediaItems("font")) do out[#out + 1] = it end
    return out
end
local LINE_POS = Items({ { "TOP", "Top" }, { "BOTTOM", "Bottom" }, { "BOTH", "Top and bottom" }, { "NONE", "None" } })
local LABEL_ITEMS = Items({ { "none", "No label" }, { "short", "Short label" }, { "full", "Full label" } })
local ITEM_LABEL_ITEMS = Items({ { "bar", "Label: bar" }, { "none", "No label" }, { "short", "Short label" }, { "full", "Full label" } })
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

-- lazy refs (a deleted bar reads the defaults until the page is rebuilt)
local FALLBACK = U.DeepCopy(BAR.BAR_DEFAULTS)
local function BarRef(id) return function() return BAR:BarDB(id) or FALLBACK end end
local function Sub(ref, k) return function() return ref()[k] end end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k, after) return function(v) ref()[k] = v; if after then after() end end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k, after) return function(r, g, b, a) ref()[k] = { r, g, b, a }; if after then after() end end end
local function Root() return DB() end

local function RL() BAR:Layout() end
local function RS(id) return function() if BAR.inst[id] then BAR.inst[id]:Style() end end end
local function RV(id) return function() if BAR.inst[id] then BAR.inst[id]:UpdateVisibility() end end end

local B = {}
BAR.OptionBuilders = B

-------------------------------------------------------------------------------
-- Per bar
-------------------------------------------------------------------------------
function B.Layout(L, id)
    local ref = BarRef(id)
    local S = L:Section("Layout")
    S:Toggle("Full screen width", Get(ref, "fullWidth"), Set(ref, "fullWidth", RL),
        "Off: the bar uses its own width (move it in Edit Mode).")
    S:DependsOn(S:Slider("Width", 100, 4000, 1, Get(ref, "width"), Set(ref, "width", RL), nil, W.PX),
        function() return not ref().fullWidth end)
    S:Slider("Height", 14, 60, 1, Get(ref, "height"), Set(ref, "height", RL), nil, W.PX)
    S:Slider("Icon size", 8, 40, 1, Get(ref, "iconSize"), Set(ref, "iconSize", RL), nil, W.PX)
    S:Slider("Space between modules", 0, 40, 1, Get(ref, "spacing"), Set(ref, "spacing", RL), nil, W.PX)
    S:Slider("Space at the ends", 0, 80, 1, Get(ref, "padding"), Set(ref, "padding", RL), nil, W.PX)
    S:Toggle("Dividers between modules", Get(ref, "dividers"), Set(ref, "dividers", RL), "Thin lines in the border color.")
    S:Dropdown("Frame strata", STRATA_ITEMS, Get(ref, "strata"), Set(ref, "strata", RS(id)), W.TIP_STRATA)
end

function B.Look(L, id)
    local ref = BarRef(id)
    local bg = Sub(ref, "background")
    local S = L:Section("Background")
    S:Color("Background color", CGet(bg, "color"), CSet(bg, "color", RS(id)), true)
    S:Dropdown("Texture", StatusbarItems, Get(bg, "texture"), Set(bg, "texture", RS(id)))
    S:Toggle("Gradient", Get(bg, "gradient"), Set(bg, "gradient", RS(id)), "Fades from the background color to the second color.")
    local gradient = function() return ref().background.gradient end
    S:DependAll(gradient,
        S:Color("Second color", CGet(bg, "color2"), CSet(bg, "color2", RS(id)), true),
        S:Dropdown("Gradient direction", GRADIENT_ITEMS, Get(bg, "gradientDir"), Set(bg, "gradientDir", RS(id))))

    local ln = Sub(ref, "line")
    S = L:Section("Accent Line")
    S:Dropdown("Position", LINE_POS, Get(ln, "pos"), Set(ln, "pos", RS(id)))
    local lineOn = function() return ref().line.pos ~= "NONE" end
    S:DependAll(lineOn,
        S:Dropdown("Color", LINE_COLORS, Get(ln, "mode"), Set(ln, "mode", RS(id))),
        S:Slider("Thickness", 1, 4, 1, Get(ln, "size"), Set(ln, "size", RS(id)), nil, W.PX),
        S:Slider("Opacity", 0, 1, 0.05, Get(ln, "alpha"), Set(ln, "alpha", RS(id)), nil, W.PCT))
    S:DependsOn(S:Color("Custom line color", CGet(ln, "color"), CSet(ln, "color", RS(id))),
        function() return lineOn() and ref().line.mode == "custom" end)

    S = L:Section("Icons and Values")
    S:Toggle("Show icons", function() return ref().showIcons ~= false end, Set(ref, "showIcons", RL),
        "Icons in front of the modules. Off: text only (the game menu keeps its icons). Single modules: the Style button in the module list.")
    S:DependsOn(S:Dropdown("Icon color", ICON_COLORS, Get(ref, "iconColor"), Set(ref, "iconColor", RS(id)),
        "Hovered modules always light up in the accent color."), function() return ref().showIcons ~= false end)
    S:Dropdown("Labels", LABEL_ITEMS, Get(ref, "labels"), Set(ref, "labels", RL),
        "Label in front of the value like on the panels (\"Friends: 4\", \"<guild name>: 15\"). Single modules: the Style button in the module list.")
    S:Dropdown("Label color", LABEL_COLORS, function() return ref().labelColor or "panels" end, Set(ref, "labelColor", RL),
        "Color of the labels and of the units inside texts (\"fps\", \"ms\"). Like Data Panels = the label color of the Style tab.")
    S:DependsOn(S:Color("Custom label color", CGet(ref, "labelCustom"), CSet(ref, "labelCustom", RL)),
        function() return ref().labelColor == "custom" end)
    S:DependsOn(S:Color("Custom icon color", CGet(ref, "iconCustom"), CSet(ref, "iconCustom", RS(id))),
        function() return ref().iconColor == "custom" end)
    S:Dropdown("Value color", VALUE_COLORS, Get(ref, "valueColor"), Set(ref, "valueColor", RL),
        "Color of the values (time, numbers ...). Single modules: the Style button in the module list.")
    S:DependsOn(S:Color("Custom value color", CGet(ref, "valueCustom"), CSet(ref, "valueCustom", RL)),
        function() return ref().valueColor == "custom" end)
    S:Dropdown("Warning colors", WARN_ITEMS, function()
        local w = ref().warnings
        return (w == false or w == "off") and "off" or "texts"
    end, Set(ref, "warnings", RL),
        "Low FPS, high latency, low durability, full bags ... turn yellow / red. Like Data Texts: as switched on the Data Texts tab (Warning colors). Off: this bar always keeps its value colors.")
    S:Toggle("Underline on hover", Get(ref, "underline"), Set(ref, "underline", RS(id)), "An accent line under the hovered module.")

    S = L:Section("Font")
    S:Dropdown("Font", FontItems, Get(ref, "font"), Set(ref, "font", RL),
        "Like Data Panels = the font of the Style tab.")
    S:Dropdown("Outline", OUTLINE_ITEMS, Get(ref, "outline"), Set(ref, "outline", RL))
    S:Slider("Font size", 0, 32, 1, Get(ref, "fontSize"), Set(ref, "fontSize", RL), "0 = like Data Panels (font size of the Style tab).")
    S:Slider("Clock size", 8, 40, 1, Get(ref, "clockSize"), Set(ref, "clockSize", RL),
        "Font size of the time when it sits in the center section (elsewhere it uses the font size).")
end

function B.Visibility(L, id)
    local ref = BarRef(id)
    local S = L:Section("Visibility")
    S:Dropdown("Show bar", VIS_ITEMS, Get(ref, "visibility"), Set(ref, "visibility", function()
        RV(id)()
        DP:QueueSubscriptions()
    end), "In combat the bar only fades (its secure buttons cannot be hidden in combat).")
    local visible = function() return ref().visibility ~= "hidden" end
    S:DependAll(visible,
        S:Slider("Opacity", 0, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", RV(id)), nil, W.PCT),
        S:Toggle("Fade until hovered", Get(ref, "mouseover"), Set(ref, "mouseover", RV(id))))
    S:DependsOn(S:Slider("Faded opacity", 0, 1, 0.05, Get(ref, "mouseoverAlpha"), Set(ref, "mouseoverAlpha", RV(id)), nil, W.PCT),
        function() return visible() and ref().mouseover end)
    S:DependAll(visible,
        S:Toggle("Hide in pet battles", Get(ref, "hidePetBattle"), Set(ref, "hidePetBattle", RV(id))),
        S:Toggle("Hide in vehicles", Get(ref, "hideVehicle"), Set(ref, "hideVehicle", RV(id))))
    S:Toggle("Lock in combat", Get(ref, "combatLock"), Set(ref, "combatLock", function()
        if BAR.ApplyLock then BAR:ApplyLock() end
    end), "In combat clicks on the bar do nothing: no game menu, hearthstone, teleport or data text click by accident. An open teleport list closes when combat starts. Tooltips: Data Texts > Tooltips in combat.")
end

-- modules: one card per section with the modules that are on, then the rest
local function SectionItems(id, sec)
    local out = {}
    local b = BAR:BarDB(id)
    if not b then return out end
    for _, it in ipairs(b.items) do
        if it.on and it.section == sec and BAR:Available(it.key) then out[#out + 1] = it end
    end
    return out
end

-- per-module style menu: icon, label, value color
local COLOR_CHOICES = { { "bar", "Bar setting" }, { "white", "White" }, { "accent", "Accent color" },
                        { "class", "Class color" }, { "panels", "Like Data Panels (Style)" }, { "custom", "Custom (bar's custom color)" } }
local LABEL_CHOICES = { { "bar", "Bar setting" }, { "none", "No label" }, { "short", "Short label" }, { "full", "Full label" } }

local function StyleMenu(owner, id, it)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    local b = BAR:BarDB(id) or FALLBACK
    local def = DP:GetText(it.key)
    local special = BAR.SPECIAL[it.key]
    local function Apply() BAR:Layout(); GUI:NotifySettingsChanged() end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(BAR:Label(it.key))
        if not special then
            local cb = root:CreateCheckbox("Show icon", function() return not it.noIcon end, function()
                it.noIcon = (not it.noIcon) or nil
                Apply()
            end)
            if b.showIcons == false and cb.SetEnabled then cb:SetEnabled(false) end
            if not (def and def.noLabel) then
                root:CreateDivider()
                root:CreateTitle("Label")
                for _, c in ipairs(LABEL_CHOICES) do
                    root:CreateRadio(c[2], function() return (it.label or "bar") == c[1] end, function()
                        it.label = (c[1] ~= "bar") and c[1] or nil
                        Apply()
                    end)
                end
            end
            root:CreateDivider()
            root:CreateTitle("Value color")
            for _, c in ipairs(COLOR_CHOICES) do
                root:CreateRadio(c[2], function() return (it.color or "bar") == c[1] end, function()
                    it.color = (c[1] ~= "bar") and c[1] or nil
                    Apply()
                end)
            end
        else
            root:CreateTitle("The game menu has no style options.")
        end
    end)
end

-- short summary of a module's own style ("no icon · full label · accent")
local function StyleSummary(it)
    local parts = {}
    if it.noIcon then parts[#parts + 1] = "no icon" end
    for _, c in ipairs(LABEL_CHOICES) do
        if it.label and it.label == c[1] then parts[#parts + 1] = c[2]:lower() end
    end
    for _, c in ipairs(COLOR_CHOICES) do
        if it.color and it.color == c[1] then parts[#parts + 1] = (c[1] == "custom") and "custom color" or c[2]:lower() end
    end
    return table.concat(parts, "  ·  ")
end

local function ModuleRow(S, id, sec, j)
    local width = S:GetWidth() - 28
    local row = CreateFrame("Frame", nil, S)
    row:SetSize(width, W.CONTROL_H)
    local function Cur() return SectionItems(id, sec)[j] end
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", 0, 0)
    local fs = W:Text(row, 12)
    fs:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    local function Move(delta)
        local it = Cur()
        if not it then return end
        BAR:MoveItem(id, it.key, delta)
        GUI:NotifySettingsChanged()
    end
    local down = W:Button(row, "Down", 52, 22, function() Move(1) end)
    down:SetPoint("RIGHT", 0, 0)
    local up = W:Button(row, "Up", 40, 22, function() Move(-1) end)
    up:SetPoint("RIGHT", down, "LEFT", -4, 0)
    local dd = W:Dropdown(row, nil, 130, PLACE_ITEMS,
        function() local it = Cur() return it and it.section or "OFF" end,
        function(v) local it = Cur() if it then BAR:PlaceItem(id, it.key, v) end end)
    dd:SetPoint("RIGHT", up, "LEFT", -10, 0)
    -- icon / label / value color of this module
    local style = W:Button(row, "Style", 60, 22, function(self)
        local it = Cur()
        if it then StyleMenu(self, id, it) end
    end)
    style:SetPoint("RIGHT", dd, "LEFT", -10, 0)
    W:SetTooltip(style, "Style", "Icon, label and value color of this module (otherwise the bar's settings).")
    local summary = W:Text(row, 11, "textDim")
    summary:SetPoint("RIGHT", style, "LEFT", -10, 0)
    summary:SetJustifyH("RIGHT")
    fs:SetPoint("RIGHT", summary, "LEFT", -8, 0)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        local it = Cur()
        local desc = it and BAR:Desc(it.key)
        if not desc then return end
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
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
            summary:SetText("")
            icon:Hide()
            return
        end
        icon:SetTexture(BAR.Icon(it.key))
        icon:Show()
        local iconsOn = (BAR:BarDB(id) or FALLBACK).showIcons ~= false
        icon:SetAlpha((it.key ~= "menu" and (it.noIcon or not iconsOn)) and 0.35 or 1)
        fs:SetText(BAR:Label(it.key))
        summary:SetText(StyleSummary(it))
        W:Refresh(dd)
        W:SetEnabled(style, not BAR.SPECIAL[it.key])
        W:SetEnabled(up, j > 1)
        W:SetEnabled(down, j < #SectionItems(id, sec))
    end
    row:Refresh()
    return S:Custom(nil, row, true)
end

function B.Modules(L, id)
    local b = BAR:BarDB(id)
    if not b then return end
    for _, sec in ipairs({ { "LEFT", "Left Modules" }, { "CENTER", "Center Modules" }, { "RIGHT", "Right Modules" } }) do
        local S = L:Section(sec[2])
        local n = #SectionItems(id, sec[1])
        if n == 0 then
            S:Custom(nil, W:Label(S, "Empty. Add modules below.", 12, "textDim", 300), true)
        end
        for j = 1, n do ModuleRow(S, id, sec[1], j) end
    end
    local off = {}
    for _, it in ipairs(b.items) do
        if not it.on and BAR:Available(it.key) then off[#off + 1] = it.key end
    end
    table.sort(off, function(a, c) return BAR:Label(a) < BAR:Label(c) end)
    if #off > 0 then
        local S = L:Section("More Modules")
        for _, key in ipairs(off) do
            local tip = BAR:Desc(key)
            if BAR.SECURE[key] then
                local owner = BAR:SecureOwner(key)
                if owner and owner ~= id then
                    tip = (tip and (tip .. "\n\n") or "") .. ("Now on \"%s\" - adding it here moves it (it exists once)."):format(BAR:BarLabel(owner))
                end
            end
            S:Dropdown(BAR:Label(key), ADD_ITEMS, function()
                local it = BAR:Item(id, key)
                return (it and it.on) and it.section or "OFF"
            end, function(v) BAR:PlaceItem(id, key, v) end, tip)
        end
    end
    L:Text("Values, tooltips and clicks come from the Data Texts (their settings: Data Texts tab). Left / right modules line up from the bar's ends, center modules around the middle. Game menu, hearthstone and teleports exist once - on one bar.")
end

-------------------------------------------------------------------------------
-- Shared: game menu, hearthstone, teleports
-------------------------------------------------------------------------------
function B.Menu(L)
    local S = L:Section("Game Menu")
    S:Toggle("Hide Blizzard's micro menu", Get(Root, "hideBlizzMicro"), Set(Root, "hideBlizzMicro", function() BAR:UpdateMicroHide() end),
        "While the Game Menu module is on a bar.")
    S:Skip()
    for _, name in ipairs(BAR.MicroButtons and BAR.MicroButtons() or {}) do
        S:Toggle(BAR.MicroLabel(name), function() return not DB().menuHidden[name] end, function(v)
            DB().menuHidden[name] = (not v) or nil
            RL()
        end)
    end
end

function B.Hearth(L)
    local h = Sub(Root, "hearth")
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

function B.Teleports(L)
    local tp = Sub(Root, "teleports")
    local function RB() if BAR.BuildTeleports then BAR:BuildTeleports() end end
    local S = L:Section("Teleports")
    S:Toggle("Current season", Get(tp, "season"), Set(tp, "season", RB), "Teleports of the current Mythic+ season dungeons.")
    S:Toggle("Dungeons by expansion", Get(tp, "dungeons"), Set(tp, "dungeons", RB),
        "Every other dungeon teleport you earned, one category per expansion.")
    S:Toggle("Hearthstones", Get(tp, "hearths"), Set(tp, "hearths", RB),
        "The Hearthstone and every hearthstone toy you own - pick a specific one right from the list.")
    S:Toggle("Raids", Get(tp, "raids"), Set(tp, "raids", RB), "Raid teleports (achievement rewards).")
    S:Toggle("Class & race", Get(tp, "class"), Set(tp, "class", RB),
        "Mage teleports (in expansion order), Death Gate, Dreamwalk, Zen Pilgrimage, Astral Recall, racials.")
    S:Toggle("Toys & items", Get(tp, "toys"), Set(tp, "toys", RB),
        "Wormhole generators, Dalaran / Garrison Hearthstone, Kirin Tor rings, tabards and other teleport items you own.")
    S:DependsOn(S:Toggle("Only usable toys", function() return tp().usableOnly ~= false end, Set(tp, "usableOnly", RB),
        "Hides toys this character cannot use, e.g. a beacon of the other faction or an engineering toy without Engineering."),
        function() return tp().toys end)
    S:Toggle("Open the first category", Get(tp, "openFirst"), Set(tp, "openFirst", RB),
        "The list opens with its first category unfolded. Off: only the category column.")
end

-------------------------------------------------------------------------------
-- Tab: overview cards + one page per bar
-------------------------------------------------------------------------------
local state = { open = nil }            -- bar id, "__new" or nil (overview)
local owner = {}                        -- message owner; .D = live tab object
local newBar = { name = "", template = "bottom" }
local CARD_H, CARD_GAP, CARD_COLS = 92, 10, 3

local function NewCard(parent, w)
    local c = CreateFrame("Button", nil, parent)
    c:SetSize(w, CARD_H)
    GUI:CreateBackdrop(c)
    c.title = W:Text(c, 14)
    c.title:SetPoint("TOPLEFT", 12, -12)
    c.title:SetPoint("RIGHT", c, "RIGHT", -60, 0)
    c.state = W:Text(c, 11)
    c.state:SetPoint("TOPRIGHT", -12, -14)
    c.state:SetJustifyH("RIGHT")
    c.sub = W:Text(c, 11, "textDim")
    c.sub:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -6)
    c.sub:SetPoint("RIGHT", c, "RIGHT", -12, 0)
    c.texts = W:Text(c, 11)
    c.texts:SetPoint("BOTTOMLEFT", 12, 12)
    c.texts:SetPoint("RIGHT", c, "RIGHT", -12, 0)
    c.plus = W:Text(c, 28, "textDim")
    c.plus:SetPoint("CENTER", 0, 8)
    c.plus:SetText("+")
    c.plus:Hide()
    c.hint = W:Text(c, 12, "textDim")
    c.hint:SetPoint("BOTTOM", 0, 14)
    c.hint:SetJustifyH("CENTER")
    c.hint:Hide()
    T:Bind(c, function(f, th)
        local r, g, b = th:Color("panel")
        GUI:SetBackdropColor(f, r, g, b, 0.85)
        GUI:SetBorderColor(f, th:Color("border"))
    end, "style")
    c:SetScript("OnEnter", function(self) GUI:SetBorderColor(self, T:Accent()) end)
    c:SetScript("OnLeave", function(self) GUI:SetBorderColor(self, T:Color("border")) end)
    return c
end

local function FillCard(c, id)
    local b = BAR:BarDB(id)
    if not b then return end
    c.title:SetText(b.name or "Bar")
    c.sub:SetText(b.fullWidth and ("Full width  ·  %d px high"):format(b.height or 28)
        or ("%d × %d"):format(b.width or 0, b.height or 0))
    local names = {}
    for _, it in ipairs(b.items) do
        if it.on and BAR:Available(it.key) then names[#names + 1] = BAR:Label(it.key) end
    end
    c.texts:SetText(#names > 0 and table.concat(names, "  ·  ") or "|cff8a8a8ano modules|r")
    c.state:SetText((b.enabled and Root().enabled) and T:AccentText("On") or "|cffff5555Off|r")
end

local function BarHeader(parent, width, id, D)
    local h = CreateFrame("Frame", nil, parent)
    h:SetSize(width, 34)
    local back = W:Button(h, "‹ All bars", 100, 26, function() D:ShowPage(nil) end)
    back:SetPoint("LEFT")
    local title = W:Text(h, 18)
    title:SetPoint("LEFT", back, "RIGHT", 14, 0)
    if id == "__new" then
        title:SetText("New Bar")
    else
        title:SetText(BAR:BarLabel(id))
        local del = W:Button(h, "Delete bar", 100, 26, function()
            W:Confirm(("Delete the bar |cff30d1ff%s|r?"):format(BAR:BarLabel(id)), function()
                state.open = nil
                BAR:DeleteBar(id)
            end)
        end, "danger")
        del:SetPoint("RIGHT")
        local rename = W:EditBox(h, nil, 160, function() return BAR:BarLabel(id) end,
            function(v) if v and v ~= "" and v ~= BAR:BarLabel(id) then BAR:RenameBar(id, v) end end)
        rename:SetPoint("RIGHT", del, "LEFT", -8, 0)
        local lbl = W:Text(h, 11, "textDim")
        lbl:SetPoint("RIGHT", rename, "LEFT", -8, 0)
        lbl:SetText("Rename")
    end
    h.layoutHeight = 34
    return h
end

local function BarPage(L, id)
    local ref = BarRef(id)
    local S = L:Section("Bar")
    S:Toggle("Show this bar", Get(ref, "enabled"), Set(ref, "enabled", function() BAR:Refresh() end),
        "Off: the bar and its modules are hidden, its settings stay.")
    S:Button(nil, "Duplicate bar", function()
        local nid = BAR:DuplicateBar(id)
        if nid then state.open = nid end
    end, nil, "A copy with the same modules and look (game menu, hearthstone and teleports stay on this bar).")
    B.Modules(L, id)
    B.Layout(L, id)
    B.Look(L, id)
    B.Visibility(L, id)
end

function DP.BuildBarTab(content, width)
    BAR:Normalize()
    local D = { pages = {}, layouts = {} }
    owner.D = D
    local ctx = GUI.Options.buildCtx

    local function Page()
        local p = CreateFrame("Frame", nil, content)
        p:SetPoint("TOPLEFT")
        p:SetWidth(width + 16)
        p:Hide()
        return p
    end

    -- overview
    local ov = Page()
    local L = W:Layout(ov, width)
    local S = L:Section("Designed Bars")
    S:Toggle("Enable Designed Bars", Get(Root, "enabled"), Set(Root, "enabled", function()
        BAR:Refresh()
        GUI:NotifySettingsChanged()
    end), "Ready-made info bars in the GravityUI look: icons, values, the game menu, hearthstone and teleports.")
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, "primary", "Move the bars (own width) and edit them in place.")
    L:Text("One bar or several - e.g. a top and a bottom bar or a few small ones. Click a bar to pick its modules and look.")
    local ids = BAR:BarIds()
    local cardW = math.floor((L.width - (CARD_COLS - 1) * CARD_GAP) / CARD_COLS)
    local n = #ids + 1
    local rows = math.ceil(n / CARD_COLS)
    local grid = CreateFrame("Frame", nil, ov)
    grid:SetSize(L.width, rows * (CARD_H + CARD_GAP) - CARD_GAP)
    grid.layoutHeight = grid:GetHeight()
    D.cards = {}
    for i = 1, n do
        local c = NewCard(grid, cardW)
        c:SetPoint("TOPLEFT", ((i - 1) % CARD_COLS) * (cardW + CARD_GAP), -math.floor((i - 1) / CARD_COLS) * (CARD_H + CARD_GAP))
        local id = ids[i]
        if id then
            c.id = id
            c:SetScript("OnClick", function() PlaySound(SOUNDKIT.IG_MAINMENU_OPTION); D:ShowPage(id) end)
            D.cards[#D.cards + 1] = c
        else
            c.title:SetText("")
            c.plus:Show()
            c.hint:SetText("New Bar")
            c.hint:Show()
            c:SetScript("OnClick", function() PlaySound(SOUNDKIT.IG_MAINMENU_OPTION); D:ShowPage("__new") end)
        end
    end
    L:Add(grid)
    B.Menu(L)
    B.Hearth(L)
    B.Teleports(L)
    L:CloseSection()
    D.pages.__overview, D.layouts.__overview = ov, L

    -- one page per bar
    for _, id in ipairs(ids) do
        local p = Page()
        local PL = W:Layout(p, width)
        local pushed = ctx and ctx.path and (#ctx.path + 1)
        if pushed then ctx.path[pushed] = BAR:BarLabel(id) end
        PL:Add(BarHeader(p, PL.width, id, D))
        local ok, err = pcall(BarPage, PL, id)
        if not ok then geterrorhandler()(err) end
        if pushed then ctx.path[pushed] = nil end
        PL:CloseSection()
        D.pages[id], D.layouts[id] = p, PL
    end

    -- new bar
    local np = Page()
    local NL = W:Layout(np, width)
    NL:Add(BarHeader(np, NL.width, "__new", D))
    S = NL:Section("New Bar")
    S:Edit("Name", function() return newBar.name end, function(v) newBar.name = v end)
    local tplItems = {}
    for _, t in ipairs(BAR.TEMPLATES) do tplItems[#tplItems + 1] = { value = t.key, text = t.label } end
    S:Dropdown("Template", tplItems, function() return newBar.template end, function(v) newBar.template = v end,
        "Starting point: position, width and modules. Everything can be changed afterwards.")
    S:Button(nil, "Create bar", function()
        local id = BAR:CreateBar(newBar.name, newBar.template)
        if id then
            newBar.name = ""
            state.open = id
            DP:Print(("Created the bar \"%s\". Move it in Edit Mode."):format(BAR:BarLabel(id)))
        end
    end, "primary")
    NL:Text("Game menu, hearthstone and teleports exist once: a template only places them while no other bar has them.")
    NL:CloseSection()
    D.pages.__new, D.layouts.__new = np, NL

    function D:ShowPage(key, keepScroll)
        if key ~= nil and not self.pages[key] then key = nil end
        state.open = key
        local want = self.pages[key or "__overview"]
        for _, p in pairs(self.pages) do
            if p ~= want then p:Hide() end
        end
        want:Show()
        content:SetHeight(want:GetHeight())
        local sf = content:GetParent()
        if not keepScroll and sf and sf.ScrollTo then sf:ScrollTo(0) end
        self:Refresh()
    end

    function D:Refresh()
        local key = state.open or "__overview"
        local lay = self.layouts[key]
        if lay and lay.Refresh then lay:Refresh() end
        if key == "__overview" then
            for _, c in ipairs(self.cards) do FillCard(c, c.id) end
        end
    end

    D:ShowPage(state.open, true)
    return D
end

-- bars added / deleted / renamed / modules placed: rebuild the options pages
local function Signature()
    local parts = {}
    if DP.db then
        for _, b in ipairs(Root().bars or {}) do
            local cnt = { LEFT = 0, CENTER = 0, RIGHT = 0 }
            for _, it in ipairs(b.items or {}) do
                if it.on and cnt[it.section] then cnt[it.section] = cnt[it.section] + 1 end
            end
            parts[#parts + 1] = ("%s=%s:%d/%d/%d"):format(tostring(b.id), tostring(b.name), cnt.LEFT, cnt.CENTER, cnt.RIGHT)
        end
    end
    return table.concat(parts, ";")
end

GUI:On("DATAPANELS_BARS_CHANGED", owner, function()
    C_Timer.After(0, function()
        local sig = Signature()
        if sig == state.sig then
            local D = owner.D
            if D and D.pages.__overview:GetParent():IsVisible() then D:Refresh() end
            return
        end
        local first = state.sig == nil
        state.sig = sig
        local O = GUI.Options
        if not first and O.frame then O:InvalidatePages() end
    end)
end)
GUI:On("GUI_READY", owner, function() state.sig = Signature() end)

-------------------------------------------------------------------------------
-- Edit Mode (one set per bar mover)
-------------------------------------------------------------------------------
local function Tab(id, ...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L, id) end
        return L
    end
end

function BAR:EditTabs(id)
    return {
        { key = "layout",     label = "Layout",     build = Tab(id, B.Layout) },
        { key = "look",       label = "Look",       build = Tab(id, B.Look) },
        { key = "visibility", label = "Visibility", build = Tab(id, B.Visibility) },
    }
end
