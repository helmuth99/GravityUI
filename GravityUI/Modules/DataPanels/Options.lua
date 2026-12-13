-------------------------------------------------------------------------------
-- GravityUI - Data Panels options
-- Tabs: Panels (card overview + drill-down per panel, "+ New Panel" with
-- templates) | Data Texts (behavior + per-text settings) | Style (font and
-- colors of every panel).
-- Section builders (B.*) are shared by the options window (panel pages) and
-- the Edit Mode panel (tabs per panel mover), so both always edit the same
-- values. Getters resolve the panel table lazily: cached Edit Mode pages keep
-- working after profile switches / deletions.
-------------------------------------------------------------------------------
local _, GUI = ...
local DP = GUI:GetModule("DataPanels")
if not DP then return end

local W = GUI.Widgets
local T = GUI.Theme

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local ORIENT_ITEMS = Items({ { "HORIZONTAL", "Horizontal" }, { "VERTICAL", "Vertical" } })
local SIZING_ITEMS = Items({ { "even", "Even split" }, { "auto", "Auto sized (fits the texts)" } })
local LABEL_ITEMS = Items({ { "full", "Full label" }, { "short", "Short label" }, { "none", "No label" } })
local SLOT_LABEL_ITEMS = Items({ { "panel", "Panel setting" }, { "full", "Full label" }, { "short", "Short label" }, { "none", "No label" } })
local JUSTIFY_ITEMS = Items({ { "LEFT", "Left" }, { "CENTER", "Center" }, { "RIGHT", "Right" } })
local SLOT_JUSTIFY_ITEMS = Items({ { "panel", "Panel setting" }, { "LEFT", "Left" }, { "CENTER", "Center" }, { "RIGHT", "Right" } })
local BORDER_COLORS = Items({ { "theme", "Theme border" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local GRADIENT_ITEMS = Items({ { "VERTICAL", "Vertical (bottom to top)" }, { "HORIZONTAL", "Horizontal (left to right)" } })
local STRATA_ITEMS = Items({ { "BACKGROUND", "Background" }, { "LOW", "Low" }, { "MEDIUM", "Medium" }, { "HIGH", "High" }, { "DIALOG", "Dialog" } })
local VIS_ITEMS = Items({ { "always", "Always" }, { "combat", "In combat" }, { "nocombat", "Out of combat" },
                          { "group", "In a group" }, { "party", "In a party (not raid)" }, { "raid", "In a raid" },
                          { "solo", "Solo" }, { "hidden", "Hidden" } })
local VALUE_COLORS = Items({ { "accent", "Accent color" }, { "class", "Class color" }, { "white", "White" }, { "custom", "Custom" } })
local OUTLINE_ITEMS = Items({ { "global", "Theme outline" }, { "", "None" }, { "OUTLINE", "Outline" }, { "THICKOUTLINE", "Thick outline" } })

local function FontItems()
    local out = { { value = "", text = "Theme font" } }
    for _, it in ipairs(W:MediaItems("font")) do out[#out + 1] = it end
    return out
end

local function StatusbarItems()
    local out = { { value = "", text = "Flat color" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

-- every data text (+ broker sources) for the slot dropdowns
local CATEGORY_ORDER = { General = 1, System = 2, Character = 3, Social = 4, Stats = 5, Other = 6, Broker = 7 }
local function TextItems()
    local list = {}
    for _, key in ipairs(DP.TextOrder) do
        local def = DP.Texts[key]
        if not def.barOnly then
            list[#list + 1] = { value = key, text = GUI:Tr(def.label) .. "  |cff8a8a8a" .. GUI:Tr(def.category) .. "|r", cat = def.category, label = def.label }
        end
    end
    if DP.LDBNames then
        for _, name in ipairs(DP:LDBNames()) do
            list[#list + 1] = { value = "ldb:" .. name, text = name .. "  |cff8a8a8aBroker|r", cat = "Broker", label = name }
        end
    end
    table.sort(list, function(a, b)
        local ca, cb = CATEGORY_ORDER[a.cat] or 6, CATEGORY_ORDER[b.cat] or 6
        if ca ~= cb then return ca < cb end
        return a.label < b.label
    end)
    table.insert(list, 1, { value = "", text = "None" })
    return list
end
DP.TextItems = TextItems

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local FALLBACK = DP.PanelDefaults()

local function PanelRef(id, sub)
    return function()
        local p = DP:PanelDB(id) or FALLBACK
        if sub then return p[sub] end
        return p
    end
end
local function SlotRef(id, i)
    return function()
        local p = DP:PanelDB(id) or FALLBACK
        return p.slots[i] or FALLBACK.slots[1]
    end
end
local function DBRef() return function() return DP:DB() end end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k, after) return function(v) ref()[k] = v; if after then after() end end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k, after) return function(r, g, b, a) ref()[k] = { r, g, b, a }; if after then after() end end end

local function DeletePanel(id)
    W:Confirm(("Delete the panel |cff30d1ff%s|r?"):format(DP:PanelLabel(id)), function() DP:DeletePanel(id) end)
end

local function R(id) return function() DP:RefreshPanel(id) end end
local function S_(id) return function() DP:Layout(id) end end
local function ALL() DP:RefreshAll() end

local function MoverPos(id)
    return GUI:GetMoverPosition(DP:MoverKey(id)) or {}
end

local function Matched(id)
    local pos = MoverPos(id)
    return pos.matchWidth and (pos.rel or "UIParent") ~= "UIParent"
end

-------------------------------------------------------------------------------
-- Per-panel builders
-------------------------------------------------------------------------------
local B = {}
DP.OptionBuilders = B

-- inHeader: name / delete live in the panel page header (options window)
function B.Panel(L, id, inHeader)
    local ref = PanelRef(id)
    local custom = not DP:IsBuiltin(id)
    local S = L:Section("Panel")
    S:Toggle("Enable panel", Get(ref, "enabled"), function(v)
        ref().enabled = v
        DP:RefreshPanel(id)
        if DP.RefreshCards then DP:RefreshCards() end
    end)
    if not inHeader then
        S:Edit("Name", function() return ref().name or "" end, function(v) DP:RenamePanel(id, v) end)
    else
        S:Skip()
    end
    S:DependsOn(S:Slider("Width", 20, 2000, 1, Get(ref, "width"), Set(ref, "width", R(id)),
        "Disabled while the panel follows the screen width or the width of its anchor (Edit Mode: \"Match anchor width\").", W.PX),
        function() return not ref().fullWidth and not Matched(id) end)
    S:Slider("Height", 8, 120, 1, Get(ref, "height"), Set(ref, "height", R(id)), nil, W.PX)
    S:Toggle("Full screen width", Get(ref, "fullWidth"), Set(ref, "fullWidth", R(id)),
        "The panel spans the whole screen; place it with Edit Mode (e.g. Center X, top or bottom edge).")
    S:Dropdown("Orientation", ORIENT_ITEMS, Get(ref, "orientation"), Set(ref, "orientation", R(id)),
        "Vertical stacks the slots from top to bottom.")
    S:Dropdown("Slot sizing", SIZING_ITEMS, Get(ref, "sizing"), Set(ref, "sizing", R(id)),
        "Even split: every slot gets the same width. Auto sized: each slot takes the width of its text plus the gap, the rest is shared.")
    S:DependsOn(S:Slider("Gap", 0, 40, 1, Get(ref, "gap"), Set(ref, "gap", R(id)),
        "Space after each text with auto sized slots (horizontal panels only).", W.PX),
        function() local p = ref() return p.sizing == "auto" and p.orientation ~= "VERTICAL" end)
    if custom then
        S:Button(nil, "Move earlier", function() DP:MovePanel(id, -1) end, nil, "Order of the panel cards.")
        S:Button(nil, "Duplicate panel", function() DP:DuplicatePanel(id) end)
        if not inHeader then
            S:Button(nil, "Delete panel", function() DeletePanel(id) end, "danger")
        end
    else
        S:Button(nil, "Attach to minimap", function()
            GUI:AttachMover(DP:MoverKey(id), "Minimap", "TOP", "BOTTOM", 0, 0, true)
        end, nil, "Puts the panel right under the minimap and lets it follow the minimap width.")
        L:Text("This panel sits under the minimap and follows its width. Edit Mode > Position > \"Anchor to\" attaches it to any other element.")
    end
end

function B.Slots(L, id)
    local ref = PanelRef(id)
    local S = L:Section("Slots")
    S:Slider("Number of slots", 1, DP.MAX_SLOTS, 1, Get(ref, "numSlots"), Set(ref, "numSlots", R(id)))
    S:Toggle("Empty slots take no space", Get(ref, "collapseEmpty"), Set(ref, "collapseEmpty", R(id)),
        "Off: empty slots keep their share (or use the \"Spacer\" data text).")
    S:Dropdown("Labels", LABEL_ITEMS, Get(ref, "labels"), Set(ref, "labels", R(id)),
        "\"Gold: 1,234g\", \"G: 1,234g\" or just \"1,234g\". Each slot can override it.")
    S:Dropdown("Text alignment", JUSTIFY_ITEMS, Get(ref, "justify"), Set(ref, "justify", R(id)))
    local function Used(i) return function() return i <= (ref().numSlots or 1) end end
    for i = 1, DP.MAX_SLOTS do
        local sref = SlotRef(id, i)
        S:DependAll(Used(i),
            S:Dropdown(("Slot %d"):format(i), TextItems, Get(sref, "text"), Set(sref, "text", R(id))),
            S:Dropdown(("Slot %d label"):format(i), SLOT_LABEL_ITEMS, Get(sref, "label"), Set(sref, "label", R(id))))
    end
    S = L:Section("Slot Alignment & Offsets")
    for i = 1, DP.MAX_SLOTS do
        local sref = SlotRef(id, i)
        S:DependAll(Used(i),
            S:Dropdown(("Slot %d alignment"):format(i), SLOT_JUSTIFY_ITEMS, Get(sref, "align"), Set(sref, "align", S_(id))),
            S:Slider(("Slot %d offset X"):format(i), -60, 60, 1, Get(sref, "x"), Set(sref, "x", S_(id)), nil, W.PX),
            S:Slider(("Slot %d offset Y"):format(i), -30, 30, 1, Get(sref, "y"), Set(sref, "y", S_(id)), nil, W.PX))
        S:Skip()
    end
    L:Text("Hover a slot in game for its tooltip; click hints are listed at the bottom of each tooltip.")
end

function B.Style(L, id)
    local ref = PanelRef(id)
    local bg, br = PanelRef(id, "background"), PanelRef(id, "border")
    local RS = function() DP:Style(id) end
    local function shown() return bg().show end
    local function gradient() return shown() and bg().gradient end
    local function border() return (br().size or 0) > 0 end
    local S = L:Section("Background")
    S:Toggle("Show background", Get(bg, "show"), Set(bg, "show", RS))
    S:DependAll(shown,
        S:Color("Background color", CGet(bg, "color"), CSet(bg, "color", RS), true),
        S:Dropdown("Texture", StatusbarItems, Get(bg, "texture"), Set(bg, "texture", RS)),
        S:Toggle("Gradient", Get(bg, "gradient"), Set(bg, "gradient", RS), "Fades from the background color to the second color."))
    S:DependAll(gradient,
        S:Color("Second color", CGet(bg, "color2"), CSet(bg, "color2", RS), true),
        S:Dropdown("Gradient direction", GRADIENT_ITEMS, Get(bg, "gradientDir"), Set(bg, "gradientDir", RS)))

    S = L:Section("Border")
    S:Slider("Border size", 0, 4, 1, Get(br, "size"), Set(br, "size", R(id)), "0 = no border.", W.PX)
    S:DependsOn(S:Dropdown("Border color", BORDER_COLORS, Get(br, "colorMode"), Set(br, "colorMode", RS)), border)
    S:DependsOn(S:Color("Custom border color", CGet(br, "color"), CSet(br, "color", RS)),
        function() return border() and br().colorMode == "custom" end)
    S:Toggle("Dividers between slots", Get(ref, "dividers"), Set(ref, "dividers", R(id)), "Thin lines in the border color.")

    S = L:Section("Text")
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font", R(id)),
        "\"Global font\" uses the Data Panels font (Style tab).")
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline", R(id)),
        "\"Global outline\" uses the Data Panels outline (Style tab).")
    S:Slider("Font size", 0, 32, 1, Get(ref, "fontSize"), Set(ref, "fontSize", R(id)),
        "0 (Auto) = the Data Panels font size (Style tab).", W.AUTO)
    S:Toggle("Highlight on hover", Get(ref, "hoverHighlight"), Set(ref, "hoverHighlight"))
    S:Dropdown("Frame strata", STRATA_ITEMS, Get(ref, "strata"), Set(ref, "strata", RS), W.TIP_STRATA)
end

function B.Visibility(L, id)
    local ref = PanelRef(id)
    local function V() DP:UpdateVisibility(id) end
    local function visible() return ref().visibility ~= "hidden" end
    local S = L:Section("Visibility")
    S:Dropdown("Show panel", VIS_ITEMS, Get(ref, "visibility"), Set(ref, "visibility", function()
        V()
        DP:QueueSubscriptions()   -- "hidden" panels drop their text events
    end))
    S:DependAll(visible,
        S:Slider("Opacity", 0, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", V), nil, W.PCT),
        S:Toggle("Fade until hovered", Get(ref, "mouseover"), Set(ref, "mouseover", V),
            "The panel stays faded out until the mouse is over it."))
    S:DependsOn(S:Slider("Faded opacity", 0, 1, 0.05, Get(ref, "mouseoverAlpha"), Set(ref, "mouseoverAlpha", V), nil, W.PCT),
        function() return visible() and ref().mouseover end)
    S:DependAll(visible,
        S:Toggle("Hide in pet battles", Get(ref, "hidePetBattle"), Set(ref, "hidePetBattle", V)),
        S:Toggle("Hide in vehicles", Get(ref, "hideVehicle"), Set(ref, "hideVehicle", V)),
        S:Toggle("Hide while mounted", Get(ref, "hideMounted"), Set(ref, "hideMounted", V)))
end

-------------------------------------------------------------------------------
-- Edit Mode tabs (one set per panel mover)
-------------------------------------------------------------------------------
local function Tab(id, ...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L, id) end
        return L
    end
end

function DP:EditTabs(id)
    return {
        { key = "panel",      label = "Panel",      build = Tab(id, B.Panel) },
        { key = "slots",      label = "Slots",      build = Tab(id, B.Slots) },
        { key = "style",      label = "Style",      build = Tab(id, B.Style) },
        { key = "visibility", label = "Visibility", build = Tab(id, B.Visibility) },
    }
end

-------------------------------------------------------------------------------
-- Panels tab: card overview + one page per panel
-------------------------------------------------------------------------------
local state = { open = nil }            -- panel id, "__new" or nil (overview)
local tabOwner = {}                     -- message owner; .D = live tab object
local newPanel = { name = "", template = "empty" }
local pageKeys = setmetatable({}, { __mode = "k" })

local CARD_H, CARD_GAP, CARD_COLS = 92, 10, 3

local function PanelBuild(L, id)
    B.Panel(L, id, true)
    B.Slots(L, id)
    B.Style(L, id)
    B.Visibility(L, id)
end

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
    local p = DP:PanelDB(id)
    if not p then return end
    c.title:SetText(DP:PanelLabel(id))
    local where = DP:IsBuiltin(id) and GUI:Tr("Under the minimap") or (p.fullWidth and GUI:Tr("Full width") or ("%d × %d"):format(p.width or 0, p.height or 0))
    c.sub:SetText(("%s  ·  %s  ·  %s"):format(where, GUI:Tr(p.numSlots == 1 and "%d slot" or "%d slots"):format(p.numSlots),
        GUI:Tr(p.orientation == "VERTICAL" and "vertical" or (p.sizing == "auto" and "auto sized" or "even"))))
    local names = {}
    for i = 1, p.numSlots do
        local s = p.slots[i]
        local def = s and s.text ~= "" and DP:GetText(s.text)
        if def then names[#names + 1] = GUI:Tr(def.label) end
    end
    c.texts:SetText(#names > 0 and table.concat(names, "  ·  ") or ("|cff8a8a8a" .. GUI:Tr("no data texts") .. "|r"))
    c.state:SetText(p.enabled and T:AccentText(GUI:Tr("On")) or ("|cffff5555" .. GUI:Tr("Off") .. "|r"))
end

local function PanelHeader(parent, width, id, D)
    local h = CreateFrame("Frame", nil, parent)
    h:SetSize(width, 34)
    local back = W:Button(h, "‹ All panels", 110, 26, function() D:ShowPage(nil) end)
    back:SetPoint("LEFT")
    local title = W:Text(h, 18)
    title:SetPoint("LEFT", back, "RIGHT", 14, 0)
    if id == "__new" then
        title:SetText("New Panel")
    else
        title:SetText(DP:PanelLabel(id))
        local right = h
        local point = "RIGHT"
        if not DP:IsBuiltin(id) then
            local del = W:Button(h, "Delete panel", 110, 26, function() DeletePanel(id) end, "danger")
            del:SetPoint("RIGHT")
            right, point = del, "LEFT"
        end
        local rename = W:EditBox(h, nil, 160, function() return DP:PanelLabel(id) end,
            function(v) if v and v ~= "" and v ~= DP:PanelLabel(id) then DP:RenamePanel(id, v) end end)
        rename:SetPoint("RIGHT", right, point, right == h and 0 or -8, 0)
        local lbl = W:Text(h, 11, "textDim")
        lbl:SetPoint("RIGHT", rename, "LEFT", -8, 0)
        lbl:SetText("Rename")
    end
    h.layoutHeight = 34
    return h
end

local function BuildPanelsTab(content, width)
    local D = { pages = {}, layouts = {} }
    tabOwner.D = D
    local O = GUI.Options
    local ctx = O.buildCtx

    local function Page(key)
        local p = CreateFrame("Frame", nil, content)
        p:SetPoint("TOPLEFT")
        p:SetWidth(width + 16)
        p:Hide()
        pageKeys[p] = key
        return p
    end

    -- overview
    local ov = Page("__overview")
    local L = W:Layout(ov, width)
    L:Text("Each panel shows data texts in its slots. Click a panel to edit it; move them in Edit Mode (every panel has the same settings there).")
    local ids = DP:PanelIds()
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
            c.hint:SetText("New Panel")
            c.hint:Show()
            c:SetScript("OnClick", function() PlaySound(SOUNDKIT.IG_MAINMENU_OPTION); D:ShowPage("__new") end)
        end
    end
    L:Add(grid)
    local S = L:Section("Tools")
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, "primary", "Move panels, attach them to other elements, edit them in place.")
    S:Button(nil, "Refresh all panels", function() DP:RefreshAll() end)
    L:CloseSection()
    D.pages.__overview, D.layouts.__overview = ov, L

    -- one page per panel (search indexes all of them)
    for _, id in ipairs(ids) do
        local p = Page(id)
        local PL = W:Layout(p, width)
        local pushed = ctx and ctx.path and (#ctx.path + 1)
        if pushed then ctx.path[pushed] = DP:PanelLabel(id) end
        PL:Add(PanelHeader(p, PL.width, id, D))
        local ok, err = pcall(PanelBuild, PL, id)
        if not ok then geterrorhandler()(err) end
        if pushed then ctx.path[pushed] = nil end
        PL:CloseSection()
        D.pages[id], D.layouts[id] = p, PL
    end

    -- new panel
    local np = Page("__new")
    local NL = W:Layout(np, width)
    NL:Add(PanelHeader(np, NL.width, "__new", D))
    S = NL:Section("New Panel")
    S:Edit("Name", function() return newPanel.name end, function(v) newPanel.name = v end)
    local tplItems = {}
    for _, t in ipairs(DP.TEMPLATES) do tplItems[#tplItems + 1] = { value = t.key, text = t.label } end
    S:Dropdown("Template", tplItems, function() return newPanel.template end, function(v) newPanel.template = v end,
        "Starting point: size, slots and data texts. Everything can be changed afterwards.")
    S:Button(nil, "Create panel", function()
        local id = DP:CreatePanel(newPanel.name, newPanel.template)
        if id then
            newPanel.name = ""
            DP:Print(("Created the panel \"%s\". Move it in Edit Mode."):format(DP:PanelLabel(id)))
        end
    end, "primary")
    local tips = {}
    for _, t in ipairs(DP.TEMPLATES) do tips[#tips + 1] = ("|cffffffff%s:|r %s"):format(t.label, t.desc) end
    NL:Text(table.concat(tips, "\n"))
    NL:Text(("Up to %d own panels per profile."):format(DP.MAX_PANELS))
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

    function D:RefreshCards()
        for _, c in ipairs(self.cards) do FillCard(c, c.id) end
    end

    function D:Refresh()
        local key = state.open or "__overview"
        local lay = self.layouts[key]
        if lay and lay.Refresh then lay:Refresh() end
        if key == "__overview" then self:RefreshCards() end
    end

    D:ShowPage(state.open, true)
    return D
end

function DP:RefreshCards()
    local D = tabOwner.D
    if D and D.pages.__overview:IsVisible() then D:RefreshCards() end
end

-- search jump into a panel page: open that panel before the row is scrolled to
local function PageOf(frame)
    local f = frame
    for _ = 1, 40 do
        if not f then return nil end
        local k = pageKeys[f]
        if k then return k end
        f = f:GetParent()
    end
    return nil
end
hooksecurefunc(GUI.Options, "Jump", function(_, entry)
    local D = tabOwner.D
    if not D or not entry or not entry.holder or entry.holder.layout ~= D then return end
    local k = PageOf(entry.cell)
    if k then D:ShowPage(k ~= "__overview" and k or nil, true) end
end)

-- panels changed (create / delete / rename / reorder, profile): rebuild the
-- options pages (also re-indexes the search); otherwise just show the page
local function Signature()
    local parts = {}
    if DP.db then
        for _, id in ipairs(DP:PanelIds()) do parts[#parts + 1] = id .. "=" .. DP:PanelLabel(id) end
    end
    return table.concat(parts, ";")
end

function DP:RefreshOptionsPanels(selectKey)
    if selectKey ~= nil then state.open = selectKey end
    local open = state.open
    if open and open ~= "__new" and not self:PanelDB(open) then state.open = nil end
    local sig = Signature()
    local O = GUI.Options
    if sig ~= state.sig then
        local first = state.sig == nil
        state.sig = sig
        if not first and O.frame then O:InvalidatePages() end
    elseif tabOwner.D and tabOwner.D.pages.__overview:GetParent():IsVisible() then
        tabOwner.D:ShowPage(state.open, true)
    end
end

-------------------------------------------------------------------------------
-- Data Texts tab
-------------------------------------------------------------------------------
local function BuildTextsTab(content, width)
    local L = W:Layout(content, width)
    local g = DBRef()
    L:Text("These settings belong to the data texts themselves (what they show, how they behave) and apply to every panel and every Designed Bar.")
    local S = L:Section("Behavior")
    S:Toggle("Warning colors", Get(g, "thresholds"), Set(g, "thresholds", function() DP:RenderAll() end),
        "Low durability, high latency, low FPS, full bags ... turn yellow / red. Panels and Designed Bars (a bar can switch them off for itself).")
    S:Toggle("Click hints in tooltips", Get(g, "tooltipHints"), Set(g, "tooltipHints"))
    S:Toggle("Tooltips in combat", Get(g, "tooltipCombat"), Set(g, "tooltipCombat"), "Off: hovering a slot shows nothing while you are in combat.")

    S = L:Section("Guild / Friends List")
    S:Slider("Max rows", 0, 60, 1, Get(g, "popupMaxRows"), Set(g, "popupMaxRows"),
        "Rows of the guild / friends list popup. 0 = fit the screen. More members scroll with the mouse wheel.")
    S:Skip()
    S:Dropdown("Background", { { value = "theme", text = "Theme" }, { value = "custom", text = "Custom color" } },
        Get(g, "popupBg"), Set(g, "popupBg", function() DP.Popup:ApplyLook() end))
    S:DependsOn(S:Color("Background color", CGet(g, "popupBgColor"), CSet(g, "popupBgColor", function() DP.Popup:ApplyLook() end), true,
        "Used by \"Custom color\" (with opacity)."), function() return DP:DB().popupBg == "custom" end)
    S:Dropdown("Border", { { value = "theme", text = "Theme border" }, { value = "accent", text = "Accent color" },
        { value = "class", text = "Class color" }, { value = "custom", text = "Custom" }, { value = "none", text = "None" } },
        Get(g, "popupBorder"), Set(g, "popupBorder", function() DP.Popup:ApplyLook() end))
    S:DependsOn(S:Color("Border color", CGet(g, "popupBorderColor"), CSet(g, "popupBorderColor", function() DP.Popup:ApplyLook() end), true,
        "Used by \"Custom\"."), function() return DP:DB().popupBorder == "custom" end)
    S:Slider("Scale", 0.6, 1.6, 0.05, Get(g, "popupScale"), Set(g, "popupScale", function() DP.Popup:ApplyLook() end), nil, W.PCT)

    -- per text settings, grouped by category
    local keys = {}
    for _, key in ipairs(DP.TextOrder) do
        if not DP.Texts[key].barOnly then keys[#keys + 1] = key end
    end
    table.sort(keys, function(a, b)
        local da, db = DP.Texts[a], DP.Texts[b]
        local ca, cb = CATEGORY_ORDER[da.category] or 6, CATEGORY_ORDER[db.category] or 6
        if ca ~= cb then return ca < cb end
        return da.label < db.label
    end)
    local plain = {}
    for _, key in ipairs(keys) do
        local def = DP.Texts[key]
        if def.settings then
            local ref = function() return DP:TextDB(key) end
            local set = function(k)
                return function(v)
                    DP:TextDB(key)[k] = v
                    -- re-render + re-measure (auto sized panels follow the new text width)
                    if DP:IsEnabled() and DP:UsedTexts()[key] then DP:RefreshAll() end
                end
            end
            S = L:Section(def.label)
            local ok, err = pcall(def.settings, S, ref, set)
            if not ok then geterrorhandler()(err) end
            if def.desc then L:Text(def.desc) end
        else
            plain[#plain + 1] = ("|cffffffff%s|r (%s): %s"):format(def.label, def.category, def.desc or "")
        end
    end
    if #plain > 0 then
        L:Header("More Data Texts")
        L:Text(table.concat(plain, "\n"))
    end
    L:Text("Sources of other addons (LibDataBroker) appear in the slot lists as \"Broker\" while such an addon is loaded.")
    return L
end

-------------------------------------------------------------------------------
-- Style tab (every panel)
-------------------------------------------------------------------------------
local function BuildStyleTab(content, width)
    local L = W:Layout(content, width)
    local g = DBRef()
    L:Text("Font and colors of the panels. Designed Bars have their own look; where a bar is set to \"Like Data Panels (Style)\" it uses these values.")
    local S = L:Section("Font")
    S:Dropdown("Font", FontItems, Get(g, "font"), Set(g, "font", ALL),
        "Used by every panel unless the panel picks its own font.")
    S:Dropdown("Outline", OUTLINE_ITEMS, Get(g, "outline"), Set(g, "outline", ALL))
    S:Slider("Font size", 6, 32, 1, Get(g, "fontSize"), Set(g, "fontSize", ALL))

    S = L:Section("Colors")
    S:Color("Label color", CGet(g, "labelColor"), CSet(g, "labelColor", function() DP:RenderAll() end))
    S:Dropdown("Value color", VALUE_COLORS, Get(g, "valueColorMode"), Set(g, "valueColorMode", function() DP:RenderAll() end))
    S:DependsOn(S:Color("Custom value color", CGet(g, "valueColor"), CSet(g, "valueColor", function() DP:RenderAll() end)),
        function() return DP:DB().valueColorMode == "custom" end)
    L:Text("Labels (\"Gold:\") use the label color, values the value color; warning colors override values while active.")
    return L
end

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
DP:RefreshOptionsPanels()

GUI.Options:RegisterPage({
    key = "datapanels", label = "Data Panels", order = 27, group = "Modules",
    module = "DataPanels",
    desc = "Designed Bars (ready-made info bars), your own panels incl. the minimap panel, data text settings and the panel style.",
    keywords = "datapanels data panels datatexts data texts databar info bar minimap time clock fps latency ms gold durability bags guild friends coords zone spec loot loadout item level xp reputation professions currency mythic keystone vault volume played combat mail difficulty stats speed broker ldb designed bar info bar xiv hearthstone teleports portals micro menu game menu",
    tabs = {
        { key = "bar",    label = "Designed Bars", build = function(c, w) return DP.BuildBarTab(c, w) end },
        { key = "panels", label = "Custom Panels", build = BuildPanelsTab },
        { key = "texts",  label = "Data Texts",    build = BuildTextsTab },
        { key = "style",  label = "Style",         build = BuildStyleTab },
    },
})

GUI:On("PROFILE_CHANGED", tabOwner, function() C_Timer.After(0, function() DP:RefreshOptionsPanels() end) end)
GUI:On("GUI_READY", tabOwner, function() DP:RefreshOptionsPanels() end)
GUI:On("DATAPANELS_CHANGED", tabOwner, function() C_Timer.After(0.2, function() DP:RefreshCards() end) end)
