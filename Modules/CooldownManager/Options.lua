-------------------------------------------------------------------------------
-- GravityUI v2 - Cooldown Manager options
-- Section builders (B.*) are shared by the options window (one sub-tab per
-- bar, incl. custom bars) and the Edit Mode panel (tabs per bar mover), so
-- both always edit the same values. Getters resolve the bar table lazily:
-- cached Edit Mode pages keep working after profile switches / deletions.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local W = GUI.Widgets
local T = GUI.Theme
local ID = CDM.ID

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local VIS_ITEMS = Items({ { "always", "Always" }, { "combat", "In combat" }, { "nocombat", "Out of combat" }, { "hidden", "Hidden" } })
local ORIENT_ITEMS = Items({ { "HORIZONTAL", "Horizontal" }, { "VERTICAL", "Vertical" } })
local GROW_H = Items({ { "CENTER", "Centered" }, { "RIGHT", "Right" }, { "LEFT", "Left" } })
local GROW_V = Items({ { "CENTER", "Centered" }, { "DOWN", "Down" }, { "UP", "Up" } })
local ROW_H = Items({ { "DOWN", "Down" }, { "UP", "Up" } })
local ROW_V = Items({ { "RIGHT", "Right" }, { "LEFT", "Left" } })
local BORDER_COLORS = Items({ { "theme", "Theme border" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local ACTIVE_ITEMS = Items({ { "blizzard", "Blizzard (yellow)" }, { "custom", "Custom color" }, { "none", "Same as cooldown" } })
local PANDEMIC_ITEMS = Items({ { "blizzard", "Blizzard indicator" }, { "hide", "Hidden" } })
local GLOW_STYLES = Items({ { "proc", "Blizzard proc (animated)" }, { "button", "Action button glow" },
                            { "pixel", "Pixel lines" }, { "autocast", "Auto-cast sparkles" } })
local GLOW_COLORS = Items({ { "default", "Default colors" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local OUTLINE_ITEMS = Items({ { "", "None" }, { "OUTLINE", "Outline" }, { "THICKOUTLINE", "Thick outline" } })
local TB_COLORS = Items({ { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" }, { "auto", "Blizzard's color" } })
local TB_BG = Items({ { "theme", "Theme background" }, { "custom", "Custom" } })
local SIDE_ITEMS = Items({ { "LEFT", "Left" }, { "RIGHT", "Right" } })
local TB_GROW = Items({ { "DOWN", "Down" }, { "UP", "Up" } })
local TYPE_ITEMS = Items({ { "cooldowns", "Cooldowns" }, { "utility", "Utility" }, { "buffs", "Buffs" } })
local MODE_ITEMS = Items({ { "active", "While the buff is active" }, { "missing", "While the buff is missing" } })

local function PointItems()
    local out = {}
    for _, p in ipairs(GUI.MOVER_POINTS) do out[#out + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end
    return out
end

local function FontItems()
    local out = { { value = "", text = "Theme font" } }
    for _, it in ipairs(W:MediaItems("font")) do out[#out + 1] = it end
    return out
end

local function StatusbarItems()
    local out = { { value = "", text = "Theme statusbar" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local FALLBACK = CDM.BarDefaults("cooldowns")

local function BarRef(key, sub)
    return function()
        local d = CDM:BarDB(key) or FALLBACK
        if sub then return d[sub] end
        return d
    end
end
local function DBRef(sub, sub2)
    return function()
        local t = CDM.db[sub]
        if sub2 then return t[sub2] end
        return t
    end
end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k, after) return function(v) ref()[k] = v; if after then after() end end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k, after) return function(r, g, b, a) ref()[k] = { r, g, b, a }; if after then after() end end end

local function AddRefresh(L, fn)
    local base = L.Refresh
    function L:Refresh()
        base(self)
        fn()
    end
end

local function Confirm(text, fn)
    StaticPopup_Show("GRAVITYUIV2_CONFIRM", text, nil, { fn = fn })
end

-- per-text config section (cooldown numbers, counts, keybinds, tracking texts)
local function TextSection(L, title, ref, after, withShow)
    local S = L:Section(title)
    if withShow ~= false then
        S:Toggle("Show", Get(ref, "show"), Set(ref, "show", after))
        S:Skip()
    end
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font", after),
        "\"Global font\" uses the Cooldown Manager font from the General tab.")
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline", after))
    S:Slider("Font size", 6, 32, 1, Get(ref, "size"), Set(ref, "size", after))
    S:Color("Color", CGet(ref, "color"), CSet(ref, "color", after))
    S:Dropdown("Anchor", PointItems, Get(ref, "point"), Set(ref, "point", after))
    S:Skip()
    S:Slider("Offset X", -40, 40, 1, Get(ref, "x"), Set(ref, "x", after))
    S:Slider("Offset Y", -40, 40, 1, Get(ref, "y"), Set(ref, "y", after))
end

-------------------------------------------------------------------------------
-- Per-bar builders
-------------------------------------------------------------------------------
local B = {}
CDM.OptionBuilders = B

local function RS(key) return function() CDM:QueueRestyle(key) end end
local function RC(key) return function() CDM:Changed(); CDM:QueueRestyle(key) end end

function B.Bar(L, key)
    local ref = BarRef(key)
    local custom = not CDM:IsBuiltin(key)
    local S = L:Section("Bar")
    S:Toggle("Enable bar", Get(ref, "enabled"), function(v)
        ref().enabled = v
        CDM:Changed()
        CDM:QueueRestyle(key)
        GUI:SetMoverEnabled(CDM:MoverKey(key), v and not ref().cursor.enabled)
    end, "Disabled bars hide their icons.")
    if custom then
        S:Edit("Name", function() return ref().name or "" end, function(v) CDM:RenameBar(key, v) end)
        S:Button(nil, "Move left", function() CDM:MoveBar(key, -1) end, nil, "Order of the custom bars in this list.")
        S:Button(nil, "Move right", function() CDM:MoveBar(key, 1) end)
        S:Button(nil, "Delete bar", function()
            Confirm(("Delete the bar |cff30d1ff%s|r? Its icons go back to their default bars."):format(CDM:BarLabel(key)),
                function() CDM:DeleteBar(key) end)
        end, "danger")
    else
        S:Toggle("Sync with Blizzard Cooldown Settings", function() return CDM:IsSynced(key) end,
            function(v) CDM:SetBarSync(key, v) end,
            "This specialization. On: icons and order follow Blizzard's Cooldown Settings live (hide / move to another bar still work). "
            .. "Off: your own list and order (a snapshot of Blizzard's list); new Blizzard entries are not added automatically.")
        S:Button(nil, "Sync now", function()
            if CDM:SyncBarNow(key) == "confirm" then
                Confirm("Import Blizzard's list for this bar? Your own order of these spells is replaced by Blizzard's order.",
                    function() CDM:SyncBarNow(key, true) end)
            end
        end, nil, "Imports Blizzard's current list for this bar: adds missing spells, drops spells Blizzard no longer tracks (items, racial and your own spells stay) and adopts Blizzard's order.")
        S:Button(nil, "Open Blizzard settings", function() CDM:ToggleBlizzardSettings() end, nil,
            "Blizzard's Cooldown Manager decides which spells are tracked. Spells you add or move here are routed on top of that.")
    end

    S = L:Section("Icons (this specialization)")
    local strip = CDM:CreateIconStrip(S, S:GetWidth() - 28, key)
    S:Custom(nil, strip, true)
    local family = CDM:BarFamily(key)
    if CDM:IsBuiltin(key) then
        L:Text("Synced: the strip shows Blizzard's list for this bar (dimmed = not shown right now, e.g. inactive buffs). "
            .. "Right-click hides a spell (restore it on the General tab), \"Move to bar\" puts it on another bar, + adds items, trinkets, racial or own spells.")
    else
        L:Text(family == "buff"
            and "Buff icons appear while the buff is active. Drag icons to reorder, + adds tracked buffs or cast-timer buffs (shown for a fixed time after you cast the spell)."
            or "Drag icons to reorder. + adds spells, items, trinkets, your racial ability or healthstones.")
    end
end

function B.Layout(L, key)
    local ref = BarRef(key)
    local cur = BarRef(key, "cursor")
    local R = RS(key)
    local S = L:Section("Layout")
    S:Slider("Icon size", 16, 96, 1, Get(ref, "iconSize"), Set(ref, "iconSize", R))
    S:Slider("Spacing", -2, 20, 1, Get(ref, "spacing"), Set(ref, "spacing", R), "Gap between icons. Negative values overlap the borders.")
    S:Slider("Rows", 1, 6, 1, Get(ref, "rows"), Set(ref, "rows", R), "Icons are spread over this many rows (columns when vertical).")
    S:Dropdown("Orientation", ORIENT_ITEMS, Get(ref, "orientation"), function(v)
        local d = ref()
        d.orientation = v
        if v == "VERTICAL" then
            if d.grow ~= "CENTER" and d.grow ~= "UP" then d.grow = "DOWN" end
            d.rowGrow = (d.rowGrow == "LEFT") and "LEFT" or "RIGHT"
        else
            if d.grow ~= "CENTER" and d.grow ~= "LEFT" then d.grow = "RIGHT" end
            d.rowGrow = (d.rowGrow == "UP") and "UP" or "DOWN"
        end
        R()
    end)
    S:Dropdown("Grow direction", function() return ref().orientation == "VERTICAL" and GROW_V or GROW_H end,
        Get(ref, "grow"), Set(ref, "grow", R), "The edge that stays in place while icons come and go.")
    S:Dropdown("Further rows", function() return ref().orientation == "VERTICAL" and ROW_V or ROW_H end,
        Get(ref, "rowGrow"), Set(ref, "rowGrow", R))

    local overflowRows = {}
    if CDM:BarFamily(key) == "cd" then
        S = L:Section("Max Icons")
        overflowRows[1] = S:Slider("Max icons (0 = no limit)", 0, 40, 1, Get(ref, "maxIcons"), Set(ref, "maxIcons", RC(key)))
        overflowRows[2] = S:Dropdown("Overflow to", function()
            local out = { { value = "", text = "Hide extra icons" } }
            for _, k in ipairs(CDM:BarKeys()) do
                local d = CDM:BarDB(k)
                if k ~= key and CDM:BarFamily(k) == "cd" and d and (d.overflowTo or "") == "" then
                    out[#out + 1] = { value = k, text = CDM:BarLabel(k) }
                end
            end
            return out
        end, Get(ref, "overflowTo"), Set(ref, "overflowTo", RC(key)),
            "Icons beyond the limit are shown on this bar instead (a bar with its own overflow can't receive any).")
    end

    S = L:Section("Anchor to Cursor")
    S:Toggle("Follow the mouse cursor", Get(cur, "enabled"), function(v)
        cur().enabled = v
        CDM:QueueRestyle(key)
        GUI:SetMoverEnabled(CDM:MoverKey(key), ref().enabled and not v)
    end, "The bar follows your cursor (no Edit Mode position). Icons never take the mouse then.")
    S:Skip()
    S:Slider("Cursor offset X", -100, 100, 1, Get(cur, "x"), Set(cur, "x"))
    S:Slider("Cursor offset Y", -100, 100, 1, Get(cur, "y"), Set(cur, "y"))
    AddRefresh(L, function()
        local d = ref()
        if overflowRows[2] then W:SetEnabled(overflowRows[2], (d.maxIcons or 0) > 0) end
    end)
end

function B.Icons(L, key)
    local ref = BarRef(key)
    local bg, br = BarRef(key, "background"), BarRef(key, "border")
    local R = RS(key)
    local family = CDM:BarFamily(key)
    local S = L:Section("Icons")
    S:Slider("Icon zoom", 0, 0.3, 0.01, Get(ref, "zoom"), Set(ref, "zoom", R), "Crops the icon edges.")
    S:Toggle("Proc glow", Get(ref, "procGlow"), Set(ref, "procGlow", function() CDM:RefreshProcGlows() end),
        "Glow while the spell is highlighted by a proc (style on the General tab).")
    S:Toggle("Icon background", Get(bg, "show"), Set(bg, "show", R))
    S:Color("Background color", CGet(bg, "color"), CSet(bg, "color", R), true)

    S = L:Section("Border")
    S:Slider("Border size (pixels)", 0, 4, 1, Get(br, "size"), Set(br, "size", R))
    S:Dropdown("Border color", BORDER_COLORS, Get(br, "colorMode"), Set(br, "colorMode", R))
    S:Color("Custom border color", CGet(br, "color"), CSet(br, "color", R))

    S = L:Section("Cooldown Swipe")
    S:Slider("Swipe opacity", 0, 1, 0.05, Get(ref, "swipeAlpha"), Set(ref, "swipeAlpha", R))
    S:Toggle("Swipe edge", Get(ref, "swipeEdge"), Set(ref, "swipeEdge", R), "The bright line along the swipe.")
    S:Toggle("Desaturate on cooldown", Get(ref, "desaturate"), Set(ref, "desaturate", R),
        "Off: icons stay colored while their spell is on cooldown.")
    if family == "cd" then
        S:Skip()
        S:Dropdown("Active (aura) swipe", ACTIVE_ITEMS, Get(ref, "activeSwipe"), Set(ref, "activeSwipe", R),
            "Swipe color while a cooldown icon shows its buff / effect duration.")
        S:Color("Active swipe color", CGet(ref, "activeColor"), CSet(ref, "activeColor", R), true)
    else
        S:Skip()
        S:Dropdown("Pandemic indicator", PANDEMIC_ITEMS, Get(ref, "pandemic"), Set(ref, "pandemic", R),
            "Blizzard's border when refreshing the buff now gains the most duration.")
    end
end

function B.Text(L, key)
    local R = RS(key)
    TextSection(L, "Cooldown Numbers", BarRef(key, "cooldownText"), R)
    TextSection(L, "Stacks / Charges", BarRef(key, "countText"), R)
    TextSection(L, "Keybind", BarRef(key, "keybind"), R)
    L:Text("Keybinds are read from your action bars (GravityUI action bars when enabled).")
end

function B.Visibility(L, key)
    local ref = BarRef(key)
    local bb = BarRef(key, "barBg")
    local function V() CDM:ApplyVisibility() end
    local S = L:Section("Visibility")
    S:Dropdown("Show bar", VIS_ITEMS, Get(ref, "visibility"), Set(ref, "visibility", V))
    S:Slider("Opacity", 0, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", V))
    S:Toggle("Fade out of combat", Get(ref, "fadeOOC"), Set(ref, "fadeOOC", V))
    local fadeA = S:Slider("Out of combat opacity", 0, 1, 0.05, Get(ref, "oocAlpha"), Set(ref, "oocAlpha", V))
    S:Toggle("Hide while mounted", Get(ref, "hideMounted"), Set(ref, "hideMounted", V))
    S:Toggle("Hide without a target", Get(ref, "hideNoTarget"), Set(ref, "hideNoTarget", V))
    S:Toggle("Hide in vehicles", Get(ref, "hideVehicle"), Set(ref, "hideVehicle", V))
    S:Toggle("Hide in pet battles", Get(ref, "hidePetBattle"), Set(ref, "hidePetBattle", V))

    S = L:Section("Bar Background")
    S:Toggle("Show bar background", Get(bb, "show"), Set(bb, "show", RS(key)))
    S:Toggle("Bar border", Get(bb, "border"), Set(bb, "border", RS(key)))
    S:Color("Background color", CGet(bb, "color"), CSet(bb, "color", RS(key)), true)
    S:Slider("Padding", 0, 20, 1, Get(bb, "padding"), Set(bb, "padding", RS(key)))
    AddRefresh(L, function()
        W:SetEnabled(fadeA, ref().fadeOOC and true or false)
    end)
end

function B.Extras(L, key)
    local ref = BarRef(key)
    local S = L:Section("Extras")
    S:Toggle("Tooltips on hover", Get(ref, "tooltip"), Set(ref, "tooltip", RS(key)),
        "Off: icons let the mouse through (mouseover casts on frames below keep working).")
    if CDM:BarFamily(key) == "cd" then
        S:Toggle("Item count", Get(ref, "itemCount"), Set(ref, "itemCount", function() CDM:UpdateAllOwn() end),
            "Number of items / charges for items and healthstones.")
        S:Toggle("Hide items you don't carry", Get(ref, "hideMissing"), Set(ref, "hideMissing", RC(key)))
        S:Toggle("Show passive trinkets", Get(ref, "showPassive"), Set(ref, "showPassive", RC(key)),
            "Trinket slots also show trinkets without a use effect.")
    end
end

-------------------------------------------------------------------------------
-- Tabs
-------------------------------------------------------------------------------
local function Tab(key, ...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L, key, content, width) end
        return L
    end
end

-- Edit Mode panel tabs for one bar mover
function CDM:EditTabs(key)
    return {
        { key = "bar",        label = "Bar",        build = Tab(key, B.Bar) },
        { key = "layout",     label = "Layout",     build = Tab(key, B.Layout) },
        { key = "icons",      label = "Icons",      build = Tab(key, B.Icons) },
        { key = "text",       label = "Text",       build = Tab(key, B.Text) },
        { key = "visibility", label = "Visibility", build = Tab(key, B.Visibility, B.Extras) },
    }
end

-- page built from scratch again when its structure changes (bar glows)
local function DynamicTab(build)
    return function(content, width)
        local D = {}
        function D:Rebuild()
            if self.page then self.page:Hide() end
            local page = CreateFrame("Frame", nil, content)
            page:SetPoint("TOPLEFT")
            page:SetWidth(width + 16)
            local L = W:Layout(page, width)
            build(L, self)
            L:CloseSection()
            content:SetHeight(page:GetHeight())
            self.page, self.L = page, L
        end
        function D:Refresh()
            if self.L then self.L:Refresh() end
        end
        D:Rebuild()
        return D
    end
end

-------------------------------------------------------------------------------
-- General
-------------------------------------------------------------------------------
local function BuildGeneral(content, width)
    local L = W:Layout(content, width)
    local g = function() return CDM.db end
    local pg = DBRef("procGlow")

    if not CDM:IsEnabled() then
        L:Text("|cffff5555The Cooldown Manager module is disabled.|r Use the power button next to \"Cooldown Manager\" in the sidebar (reload).")
    end

    local S = L:Section("Tools")
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, "primary", "Move and size every bar.")
    S:Button(nil, "Blizzard settings", function() CDM:ToggleBlizzardSettings() end, nil,
        "Blizzard's Cooldown Manager chooses which spells, buffs and bars are tracked.")
    S:Button(nil, "Check Edit Mode layout", function() CDM:CheckEditModeLayout(true) end, nil,
        "Blizzard's cooldown viewers must stay visible (\"Always\") in your Edit Mode layout.")
    S:Toggle("Check the layout at login", Get(g, "editModeCheck"), Set(g, "editModeCheck"))
    S:Button(nil, "Reset this spec", function()
        Confirm("Reset the essential / utility / buff bars of this specialization to Blizzard's layout? Custom bars, items, trinkets and racials stay.",
            function() CDM:Repopulate() end)
    end, "danger", "Clears your order and hidden spells on the built-in bars (this specialization only).")
    S:Button(nil, "Sync to all specs", function()
        local n = CDM:SyncGeneric()
        CDM:Print(("Copied %d item / trinket / racial entries to your other specializations."):format(n))
    end, nil, "Copies items, trinkets, racial and healthstone entries of this specialization to every other one (adds only).")

    S = L:Section("Text")
    S:Dropdown("Font", FontItems, Get(g, "font"), Set(g, "font", function() CDM:RefreshAll(true) end),
        "Used by every text of the Cooldown Manager unless a text picks its own font.")
    S:Dropdown("Font outline", OUTLINE_ITEMS, Get(g, "fontOutline"), Set(g, "fontOutline", function() CDM:RefreshAll(true) end))

    S = L:Section("Proc Glow")
    S:Dropdown("Glow style", GLOW_STYLES, Get(pg, "style"), Set(pg, "style", function() CDM:RefreshProcGlows() end))
    S:Dropdown("Glow color", GLOW_COLORS, Get(pg, "colorMode"), Set(pg, "colorMode", function() CDM:RefreshProcGlows() end))
    S:Color("Custom glow color", CGet(pg, "color"), CSet(pg, "color", function() CDM:RefreshProcGlows() end))

    S = L:Section("Hidden Spells (this specialization)")
    local hidden = CDM:CreateHiddenList(S, S:GetWidth() - 28)
    S:Custom(nil, hidden, true)

    L:Text("Blizzard's Cooldown Manager keeps tracking every spell; GravityUI only restyles and moves its icons. "
        .. "Choose the tracked spells in Blizzard's settings, then arrange them here or in Edit Mode.")
    return L
end

-------------------------------------------------------------------------------
-- Bars tab: one sub-tab per bar (built-ins, custom bars) + "New bar"
-------------------------------------------------------------------------------
local newBar = { name = "", type = "cooldowns" }

local function BuildNewBar(content, width)
    local L = W:Layout(content, width)
    local S = L:Section("New Bar")
    S:Edit("Name", function() return newBar.name end, function(v) newBar.name = v end)
    S:Dropdown("Type", TYPE_ITEMS, function() return newBar.type end, function(v) newBar.type = v end,
        "Cooldowns / Utility bars show cooldown icons, items and trinkets; buff bars show buff icons and cast timers.")
    S:Button(nil, "Create bar", function()
        local key = CDM:CreateBar(newBar.type, newBar.name)
        if key then
            newBar.name = ""
            CDM:Print(("Created the bar \"%s\". Add icons with + on its tab."):format(CDM:BarLabel(key)))
        end
    end, "primary")
    L:Text(("Custom bars are shared by all specializations; their icons are chosen per specialization. Up to %d custom bars."):format(CDM.MAX_CUSTOM_BARS))
    return L
end

local barsTab = { key = "bars", label = "Bars", subtabs = {} }

local function BarSubtab(key)
    local label = CDM:BarLabel(key)
    return { key = key, label = label,
             build = Tab(key, B.Bar, B.Layout, B.Icons, B.Text, B.Visibility, B.Extras) }
end

function CDM:RefreshOptionsBars(selectKey)
    local list = barsTab.subtabs
    wipe(list)
    if self.db then
        for _, key in ipairs(self:BarKeys()) do list[#list + 1] = BarSubtab(key) end
    else
        for _, key in ipairs(self.BUILTIN) do
            list[#list + 1] = { key = key, label = self.BUILTIN_LABEL[key],
                                build = Tab(key, B.Bar, B.Layout, B.Icons, B.Text, B.Visibility, B.Extras) }
        end
    end
    list[#list + 1] = { key = "__new", label = "+ New Bar", build = BuildNewBar }
    local O = GUI.Options
    if O.frame and O.frame:IsShown() and O.current and O.current.key == "cooldownmanager" and O.current.currentTab == "bars" then
        local cur = O.current.currentSub and O.current.currentSub.bars
        local want = selectKey or cur
        local ok = false
        for _, s in ipairs(list) do if s.key == want then ok = true end end
        O:SelectTab("bars", ok and want or list[1].key)
    elseif selectKey and O.pages.cooldownmanager then
        local page = O.pages.cooldownmanager
        page.currentSub = page.currentSub or {}
        page.currentSub.bars = selectKey
    end
end

-------------------------------------------------------------------------------
-- Tracking Bars
-------------------------------------------------------------------------------
local B_TB = {}

local function TR() CDM:RefreshTracking() end

function B_TB.General(L)
    local ref = DBRef("tracking")
    local S = L:Section("Tracking Bars")
    S:Toggle("Enable tracking bars", Get(ref, "enabled"), function(v)
        ref().enabled = v
        if v then CDM:RefreshTracking() else GUI:RequestReload() end
    end, "Off: Blizzard shows its own tracked bars again (reload).")
    S:Button(nil, "Open Blizzard settings", function() CDM:ToggleBlizzardSettings() end, nil,
        "Choose the spells under \"Tracked Bars\" in Blizzard's Cooldown Settings.")
    L:Text("These bars mirror Blizzard's \"Tracked Bars\" (Cooldown Settings) live, in Blizzard's order: add, remove or reorder spells there. "
        .. "GravityUI draws its own bars and copies Blizzard's values, so everything keeps working in combat.")
end

function B_TB.Layout(L)
    local ref = DBRef("tracking")
    local S = L:Section("Size & Layout")
    S:Slider("Width", 60, 500, 1, Get(ref, "width"), Set(ref, "width", TR))
    S:Slider("Height", 8, 60, 1, Get(ref, "height"), Set(ref, "height", TR))
    S:Slider("Spacing", 0, 20, 1, Get(ref, "spacing"), Set(ref, "spacing", TR))
    S:Dropdown("Grow direction", TB_GROW, Get(ref, "grow"), Set(ref, "grow", TR))
    S:Toggle("Show inactive bars", Get(ref, "showInactive"), Set(ref, "showInactive", TR),
        "Also show tracked spells that are not active right now (empty bar).")
    S = L:Section("Visibility")
    S:Dropdown("Show bars", VIS_ITEMS, Get(ref, "visibility"), Set(ref, "visibility", TR))
    S:Slider("Opacity", 0.05, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", TR))
end

function B_TB.Style(L)
    local ref = DBRef("tracking")
    local br, ic, sp = DBRef("tracking", "border"), DBRef("tracking", "icon"), DBRef("tracking", "spark")
    local S = L:Section("Bar")
    S:Dropdown("Texture", StatusbarItems, Get(ref, "texture"), Set(ref, "texture", TR))
    S:Dropdown("Bar color", TB_COLORS, Get(ref, "colorMode"), Set(ref, "colorMode", TR))
    S:Color("Custom bar color", CGet(ref, "color"), CSet(ref, "color", TR))
    S:Dropdown("Background", TB_BG, Get(ref, "bgMode"), Set(ref, "bgMode", TR))
    S:Color("Background color", CGet(ref, "bgColor"), CSet(ref, "bgColor", TR), true,
        "With \"Theme background\" only the opacity of this color is used.")
    S:Skip()
    S:Slider("Border size (pixels)", 0, 4, 1, Get(br, "size"), Set(br, "size", TR))
    S:Dropdown("Border color", BORDER_COLORS, Get(br, "colorMode"), Set(br, "colorMode", TR))
    S:Color("Custom border color", CGet(br, "color"), CSet(br, "color", TR))

    S = L:Section("Icon & Spark")
    S:Toggle("Show icon", Get(ic, "show"), Set(ic, "show", TR))
    S:Dropdown("Icon side", SIDE_ITEMS, Get(ic, "side"), Set(ic, "side", TR))
    S:Slider("Icon zoom", 0, 0.3, 0.01, Get(ic, "zoom"), Set(ic, "zoom", TR))
    S:Skip()
    S:Toggle("Show spark", Get(sp, "show"), Set(sp, "show", TR))
    S:Color("Spark color", CGet(sp, "color"), CSet(sp, "color", TR), true)
end

function B_TB.Text(L)
    TextSection(L, "Name", DBRef("tracking", "nameText"), TR)
    TextSection(L, "Time", DBRef("tracking", "timeText"), TR)
    TextSection(L, "Stacks", DBRef("tracking", "stackText"), TR)
end

function CDM:TrackingEditTabs()
    return {
        { key = "layout", label = "Layout", build = Tab(nil, B_TB.General, B_TB.Layout) },
        { key = "style",  label = "Style",  build = Tab(nil, B_TB.Style) },
        { key = "text",   label = "Text",   build = Tab(nil, B_TB.Text) },
    }
end

-------------------------------------------------------------------------------
-- Rotation Assist
-------------------------------------------------------------------------------
local function RR() CDM:RefreshRotation() end

local function BuildRotation(L)
    local ref = DBRef("rotation")
    local br, hl = DBRef("rotation", "border"), DBRef("rotation", "highlight")
    local S = L:Section("Rotation Assist Icon")
    S:Toggle("Enable", Get(ref, "enabled"), Set(ref, "enabled", RR), "Shows Blizzard's suggested next spell (Assisted Combat).")
    S:Toggle("Only in combat", Get(ref, "onlyInCombat"), Set(ref, "onlyInCombat", RR))
    S:Slider("Size", 16, 128, 1, Get(ref, "size"), Set(ref, "size", RR))
    S:Slider("Icon zoom", 0, 0.3, 0.01, Get(ref, "zoom"), Set(ref, "zoom", RR))
    S:Toggle("Global cooldown swipe", Get(ref, "showGCD"), Set(ref, "showGCD", RR))
    S:Skip()
    S:Slider("Border size (pixels)", 0, 4, 1, Get(br, "size"), Set(br, "size", RR))
    S:Dropdown("Border color", BORDER_COLORS, Get(br, "colorMode"), Set(br, "colorMode", RR))
    S:Color("Custom border color", CGet(br, "color"), CSet(br, "color", RR))
    TextSection(L, "Keybind", DBRef("rotation", "keybind"), RR)

    S = L:Section("Highlight on Cooldown Icons")
    S:Toggle("Highlight the suggested spell", Get(hl, "enabled"), Set(hl, "enabled", RR),
        "Glows the suggested spell's icon on your cooldown bars.")
    S:Dropdown("Glow style", GLOW_STYLES, Get(hl, "style"), Set(hl, "style", RR))
    S:Color("Glow color", CGet(hl, "color"), CSet(hl, "color", RR), true)
    L:Text("Uses Blizzard's Assisted Combat suggestions; they need the \"Assisted Highlight\" / rotation helper to be available for your class.")
end

function CDM:RotationEditTabs()
    return { { key = "settings", label = "Settings", build = Tab(nil, BuildRotation) } }
end

-------------------------------------------------------------------------------
-- Bar Glows
-------------------------------------------------------------------------------
local function GlowEntryRef(e) return function() return e end end

local function BuildBarGlows(L, D)
    local S = L:Section("Bar Glows")
    S:Button(nil, "Add glow", function()
        if CDM:AddBarGlow() then D:Rebuild() end
    end, "primary", "Adds a new glow for this specialization.")
    local gd = DBRef("barGlow")
    S:Dropdown("Default glow style", GLOW_STYLES, Get(gd, "style"), Set(gd, "style"), "Used by new glows.")
    L:Text("Glows an ability on your GravityUI action bars and on the cooldown bars while a buff is active (or missing). "
        .. "Tip: buffs tracked in Blizzard's Cooldown Manager work best in combat.")

    local list = CDM:BarGlowList(false) or {}
    if not CDM.specID then
        L:Text("|cffff5555Your specialization is not known yet.|r")
    elseif #list == 0 then
        L:Text("No glows for this specialization yet.")
    end
    local function R() CDM:RefreshBarGlows() end
    for i, e in ipairs(list) do
        local ref = GlowEntryRef(e)
        S = L:Section("Glow " .. i)
        S:Edit("Buff (spell ID)", function() return tostring(ID(e.trigger) or "") end,
            function(v) e.trigger = tonumber(v) or 0; R() end)
        S:Custom(nil, CDM:CreateSpellLabel(S, 200, function() return e.trigger end))
        S:Dropdown("When", MODE_ITEMS, Get(ref, "mode"), Set(ref, "mode", R))
        S:Skip()
        S:Edit("Glowing ability (spell ID)", function() return tostring(ID(e.target) or "") end,
            function(v) e.target = tonumber(v) or 0; R() end)
        S:Custom(nil, CDM:CreateSpellLabel(S, 200, function() return e.target end))
        S:Dropdown("Glow style", GLOW_STYLES, Get(ref, "style"), Set(ref, "style", R))
        S:Dropdown("Glow color", GLOW_COLORS, Get(ref, "colorMode"), Set(ref, "colorMode", R))
        S:Color("Custom color", CGet(ref, "color"), CSet(ref, "color", R))
        S:Toggle("Only in combat", Get(ref, "combat"), Set(ref, "combat", R))
        S:Button(nil, "Remove", function()
            CDM:RemoveBarGlow(e)
            D:Rebuild()
        end, "danger")
    end
end

local glowTab = {}
local function BuildGlowsTab(content, width)
    local D = DynamicTab(BuildBarGlows)(content, width)
    glowTab.D = D
    return D
end
GUI:On("CDM_SPEC_CHANGED", glowTab, function()
    if glowTab.D then glowTab.D:Rebuild() end
end)

-------------------------------------------------------------------------------
-- Movement cooldowns
-------------------------------------------------------------------------------
local function MV() CDM:RefreshMovement() end

local function BuildMovement(L)
    local ref, tx = DBRef("movement"), DBRef("movement", "text")
    local S = L:Section("Movement Cooldowns")
    S:Toggle("Enable", Get(ref, "enabled"), Set(ref, "enabled", MV), "Shows your movement abilities while they are on cooldown.")
    S:Toggle("Only in combat", Get(ref, "onlyInCombat"), Set(ref, "onlyInCombat", MV))
    S:Edit("Prefix", Get(ref, "prefix"), Set(ref, "prefix", MV), false,
        "Text in front of the spell name, e.g. \"No\" shows \"No Blink  12.3\". Empty = name only.")
    S:Slider("Opacity", 0.1, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", MV))

    S = L:Section("Text")
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(tx, "font"), Set(tx, "font", MV))
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(tx, "outline"), Set(tx, "outline", MV))
    S:Slider("Font size", 8, 32, 1, Get(tx, "size"), Set(tx, "size", MV))
    S:Color("Color", CGet(tx, "color"), CSet(tx, "color", MV))

    local spells = CDM:MovementSpells(true)
    S = L:Section("Abilities (this specialization)")
    if #spells == 0 then
        L:Text("No movement abilities known for this specialization.")
    end
    for _, id in ipairs(spells) do
        S:Toggle(CDM:SpellName(id) or ("Spell " .. id), function() return not CDM.db.movement.off[id] end,
            function(v) CDM.db.movement.off[id] = not v; MV() end)
    end
end

function CDM:MovementEditTabs()
    return { { key = "settings", label = "Settings", build = Tab(nil, BuildMovement) } }
end

local moveTab = {}
local function BuildMovementTab(content, width)
    local D = DynamicTab(function(L) BuildMovement(L) end)(content, width)
    moveTab.D = D
    return D
end
GUI:On("CDM_SPEC_CHANGED", moveTab, function()
    if moveTab.D then moveTab.D:Rebuild() end
end)

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
CDM:RefreshOptionsBars()

GUI.Options:RegisterPage({
    key = "cooldownmanager", label = "Cooldown Manager", order = 30, group = "Modules",
    module = "CooldownManager",
    desc = "Essential, utility and buff icon bars, custom bars, tracking bars, bar glows and a rotation assist icon.",
    keywords = "cdm cooldown manager essential utility buff tracked bars tracking glow proc rotation assist trinket racial potion healthstone keybind movement blink",
    tabs = {
        { key = "general",  label = "General",         build = BuildGeneral },
        barsTab,
        { key = "tracking", label = "Tracking Bars",   build = Tab(nil, B_TB.General, B_TB.Layout, B_TB.Style, B_TB.Text) },
        { key = "glows",    label = "Bar Glows",       build = BuildGlowsTab },
        { key = "rotation", label = "Rotation Assist", build = Tab(nil, BuildRotation) },
        { key = "movement", label = "Movement",        build = BuildMovementTab },
    },
})

-- custom bars differ per profile: rebuild the sub-tabs (after the options invalidate their pages)
GUI:On("PROFILE_CHANGED", barsTab, function() C_Timer.After(0, function() CDM:RefreshOptionsBars() end) end)
GUI:On("GUI_READY", barsTab, function() CDM:RefreshOptionsBars() end)

CDM.broken = nil
