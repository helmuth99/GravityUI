-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager options
-- Tabs: Overview | Icon Groups (card overview + drill-down per group) |
-- Aura Timers | Action Highlights | <extra tabs, e.g. Resources> | Helpers.
-- Section builders (B.*) are shared by the options window (group pages) and
-- the Edit Mode panel (tabs per group mover), so both always edit the same
-- values. Getters resolve the group table lazily: cached Edit Mode pages
-- keep working after profile switches / deletions.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local W = GUI.Widgets
local T = GUI.Theme
local ID = CDM.ID
local SPEC = CDM.SPEC_WORD   -- "specialization" (Retail) / "talent group" (WoW Forever)
local UNSUPPORTED = "|cff888888" .. GUI.UNSUPPORTED_TEXT .. ".|r"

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

-- the visible button; a secure overlay opens Blizzard's settings taint-free (see Viewers.lua)
local function BlizzButton(S, tip)
    local b = S:Button(nil, "Open Blizzard settings", function() CDM:ToggleBlizzardSettings() end, nil, tip)
    CDM:AttachSettingsOpener(b, tip)
    return b
end

-- per-text config section (cooldown numbers, counts, keybinds, tracking texts);
-- returns the section, its "Font size" slider and the "shown" condition
local function TextSection(L, title, ref, after, withShow)
    local S = L:Section(title)
    local function shown() return withShow == false or ref().show end
    if withShow ~= false then
        S:Toggle("Show", Get(ref, "show"), Set(ref, "show", after))
        S:Skip()
    end
    local size
    S:DependAll(shown,
        S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font", after),
            "\"Global font\" uses the Cooldown Manager font from the Overview tab."),
        S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline", after)))
    size = S:DependsOn(S:Slider("Font size", 6, 32, 1, Get(ref, "size"), Set(ref, "size", after)), shown)
    S:DependAll(shown,
        S:Color("Color", CGet(ref, "color"), CSet(ref, "color", after)),
        S:Dropdown("Anchor", PointItems, Get(ref, "point"), Set(ref, "point", after)))
    S:Skip()
    S:DependAll(shown,
        S:Slider("Offset X", -40, 40, 1, Get(ref, "x"), Set(ref, "x", after)),
        S:Slider("Offset Y", -40, 40, 1, Get(ref, "y"), Set(ref, "y", after)))
    return S, size, shown
end

-- shared border rows (size / color mode / custom color)
local function BorderRows(S, br, after)
    S:Slider("Border size", 0, 4, 1, Get(br, "size"), Set(br, "size", after), "0 = no border.", W.PX)
    S:DependsOn(S:Dropdown("Border color", BORDER_COLORS, Get(br, "colorMode"), Set(br, "colorMode", after)),
        function() return (br().size or 1) > 0 end)
    S:DependsOn(S:Color("Custom border color", CGet(br, "color"), CSet(br, "color", after), nil, "Used with border color \"Custom\"."),
        function() return (br().size or 1) > 0 and br().colorMode == "custom" end)
end

-- grey out every control of section S built after the first `from` ones while fn() is false
local function DependRest(S, from, fn)
    for i = from + 1, #S.widgets do S:DependsOn(S.widgets[i], fn) end
end

-------------------------------------------------------------------------------
-- Per-bar builders
-------------------------------------------------------------------------------
local B = {}
CDM.OptionBuilders = B

local function RS(key) return function() CDM:QueueRestyle(key) end end
local function RC(key) return function() CDM:Changed(); CDM:QueueRestyle(key) end end

-- inHeader: name / delete live in the group page header (options window)
function B.Bar(L, key, _, _, inHeader)
    local ref = BarRef(key)
    local custom = not CDM:IsBuiltin(key)
    local S = L:Section("Group")
    S:Toggle("Enable group", Get(ref, "enabled"), function(v)
        ref().enabled = v
        CDM:Changed()
        CDM:QueueRestyle(key)
        GUI:SetMoverEnabled(CDM:MoverKey(key), v and not ref().cursor.enabled)
    end, "Disabled groups hide their icons.")
    if custom then
        if not inHeader then
            S:Edit("Name", function() return ref().name or "" end, function(v) CDM:RenameBar(key, v) end)
        end
        S:Button(nil, "Move earlier", function() CDM:MoveBar(key, -1) end, nil, "Order of your own groups.")
        S:Button(nil, "Move later", function() CDM:MoveBar(key, 1) end)
        if not inHeader then
            S:Button(nil, "Delete group", function()
                W:Confirm(("Delete the group |cff30d1ff%s|r? Its icons go back to their default groups."):format(CDM:BarLabel(key)),
                    function() CDM:DeleteBar(key) end)
            end, "danger")
        end
    else
        S:Toggle("Sync with Blizzard Cooldown Settings", function() return CDM:IsSynced(key) end,
            function(v) CDM:SetBarSync(key, v) end,
            "This " .. SPEC .. ". On: icons and order follow Blizzard's Cooldown Settings live (hide / move to another group still work). "
            .. "Off: your own list and order (a snapshot of Blizzard's list); new Blizzard entries are not added automatically.")
        S:Button(nil, "Sync now", function()
            if CDM:SyncBarNow(key) == "confirm" then
                W:Confirm("Import Blizzard's list for this group? Your own order of these spells is replaced by Blizzard's order.",
                    function() CDM:SyncBarNow(key, true) end)
            end
        end, nil, "Imports Blizzard's current list for this group: adds missing spells, drops spells Blizzard no longer tracks (items, racial and your own spells stay) and adopts Blizzard's order.")
        BlizzButton(S, "Blizzard's Cooldown Manager decides which spells are tracked. Spells you add or move here are routed on top of that.")
    end

    S = L:Section("Icons (this " .. SPEC .. ")")
    local strip = CDM:CreateIconStrip(S, S:GetWidth() - 28, key)
    S:Custom(nil, strip, true)
    local family = CDM:BarFamily(key)
    if CDM:IsBuiltin(key) then
        L:Text("Synced: the strip shows Blizzard's list for this group (dimmed = not shown right now, e.g. inactive buffs). "
            .. "Right-click hides a spell (restore it on the Overview tab), \"Move to group\" puts it into another group, + adds items, trinkets, racial or own spells.")
    else
        L:Text(family == "buff"
            and "Aura icons appear while the buff is active. Drag icons to reorder, + adds tracked buffs or cast-timer buffs (shown for a fixed time after you cast the spell)."
            or "Drag icons to reorder. + adds spells, items, trinkets, your racial ability or healthstones.")
    end
end

function B.Layout(L, key)
    local ref = BarRef(key)
    local cur = BarRef(key, "cursor")
    local R = RS(key)
    local S = L:Section("Layout")
    S:Slider("Icon size", 16, 96, 1, Get(ref, "iconSize"), Set(ref, "iconSize", R), nil, W.PX)
    S:Slider("Spacing", -2, 20, 1, Get(ref, "spacing"), Set(ref, "spacing", R), "Gap between icons. Negative values overlap the borders.", W.PX)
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
    S:DependsOn(S:Dropdown("Further rows", function() return ref().orientation == "VERTICAL" and ROW_V or ROW_H end,
        Get(ref, "rowGrow"), Set(ref, "rowGrow", R),
        "Where the second and further rows are added (columns when vertical). Used with more than one row."),
        function() return (ref().rows or 1) > 1 end)

    if CDM:BarFamily(key) == "cd" then
        S = L:Section("Max Icons")
        S:Slider("Max icons", 0, 40, 1, Get(ref, "maxIcons"), Set(ref, "maxIcons", RC(key)), "0 = no limit.", W.NOLIMIT)
        local overflow = S:Dropdown("Overflow to", function()
            local out = { { value = "", text = "Hide extra icons" } }
            for _, k in ipairs(CDM:BarKeys()) do
                local d = CDM:BarDB(k)
                if k ~= key and CDM:BarFamily(k) == "cd" and d and (d.overflowTo or "") == "" then
                    out[#out + 1] = { value = k, text = CDM:BarLabel(k) }
                end
            end
            return out
        end, Get(ref, "overflowTo"), Set(ref, "overflowTo", RC(key)),
            "Icons beyond the limit are shown in this group instead (a group with its own overflow can't receive any).")
        S:DependsOn(overflow, function() return (ref().maxIcons or 0) > 0 end)
    end

    S = L:Section("Anchor to Cursor")
    S:Toggle("Follow the mouse cursor", Get(cur, "enabled"), function(v)
        cur().enabled = v
        CDM:QueueRestyle(key)
        GUI:SetMoverEnabled(CDM:MoverKey(key), ref().enabled and not v)
    end, "The group follows your cursor (no Edit Mode position). Icons never take the mouse then.")
    S:Skip()
    S:DependAll(function() return cur().enabled end,
        S:Slider("Cursor offset X", -100, 100, 1, Get(cur, "x"), Set(cur, "x")),
        S:Slider("Cursor offset Y", -100, 100, 1, Get(cur, "y"), Set(cur, "y")))
end

function B.Icons(L, key)
    local ref = BarRef(key)
    local bg, br = BarRef(key, "background"), BarRef(key, "border")
    local R = RS(key)
    local family = CDM:BarFamily(key)
    local S = L:Section("Icons")
    S:Slider("Icon zoom", 0, 0.3, 0.01, Get(ref, "zoom"), Set(ref, "zoom", R), "Crops the icon edges.", W.PCT)
    S:Toggle("Proc glow", Get(ref, "procGlow"), Set(ref, "procGlow", function() CDM:RefreshProcGlows() end),
        "Glow while the spell is highlighted by a proc (style on the Overview tab).")
    S:Toggle("Icon background", Get(bg, "show"), Set(bg, "show", R))
    S:DependsOn(S:Color("Background color", CGet(bg, "color"), CSet(bg, "color", R), true), function() return bg().show end)

    S = L:Section("Border")
    BorderRows(S, br, R)

    S = L:Section("Cooldown Swipe")
    S:Slider("Swipe opacity", 0, 1, 0.05, Get(ref, "swipeAlpha"), Set(ref, "swipeAlpha", R), nil, W.PCT)
    S:Toggle("Swipe edge", Get(ref, "swipeEdge"), Set(ref, "swipeEdge", R), "The bright line along the swipe.")
    S:Toggle("Desaturate on cooldown", Get(ref, "desaturate"), Set(ref, "desaturate", R),
        "Off: icons stay colored while their spell is on cooldown.")
    if family == "cd" then
        S:Skip()
        S:Dropdown("Active (aura) swipe", ACTIVE_ITEMS, Get(ref, "activeSwipe"), Set(ref, "activeSwipe", R),
            "Swipe color while a cooldown icon shows its buff / effect duration.")
        S:DependsOn(S:Color("Active swipe color", CGet(ref, "activeColor"), CSet(ref, "activeColor", R), true,
            "Used with active swipe \"Custom color\"."), function() return ref().activeSwipe == "custom" end)
    else
        S:Skip()
        -- WoW Forever: no pandemic indicator
        if GUI:HasFeature("pandemic") then
            S:Dropdown("Pandemic indicator", PANDEMIC_ITEMS, Get(ref, "pandemic"), Set(ref, "pandemic", R),
                "Blizzard's border when refreshing the buff now gains the most duration.")
        end
    end
end

function B.Text(L, key)
    local R = RS(key)
    local ct = BarRef(key, "cooldownText")
    local S, size, shown = TextSection(L, "Cooldown Numbers", ct, R)
    S:DependsOn(size, function() return not ct().fit end)
    S:DependsOn(S:Toggle("Scale with icon size", Get(ct, "fit"), Set(ct, "fit", R),
        "Number size follows the icon size (see \"Size relative to icon\"). Off = fixed \"Font size\"."), shown)
    S:DependsOn(S:Slider("Size relative to icon", 0.2, 0.6, 0.01, Get(ct, "fitScale"), Set(ct, "fitScale", R),
        "Used while \"Scale with icon size\" is on. 34% = about a third of the icon height.", W.PCT),
        function() return shown() and ct().fit end)
    S:DependsOn(S:Toggle("Short format above 1 minute", Get(ct, "abbrev"), Set(ct, "abbrev", R),
        "Shows \"2m\" instead of \"1:44\" while more than a minute is left."), shown)
    TextSection(L, "Stacks / Charges", BarRef(key, "countText"), R)
    TextSection(L, "Keybind", BarRef(key, "keybind"), R)
    L:Text("Keybinds are read from your action bars (GravityUI action bars when enabled).")
end

function B.Visibility(L, key)
    local ref = BarRef(key)
    local bb = BarRef(key, "barBg")
    local function V() CDM:ApplyVisibility() end
    local S = L:Section("Visibility")
    S:Dropdown("Show group", VIS_ITEMS, Get(ref, "visibility"), Set(ref, "visibility", V))
    S:Slider("Opacity", 0, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", V), nil, W.PCT)
    S:Toggle("Fade out of combat", Get(ref, "fadeOOC"), Set(ref, "fadeOOC", V))
    S:DependsOn(S:Slider("Out of combat opacity", 0, 1, 0.05, Get(ref, "oocAlpha"), Set(ref, "oocAlpha", V), nil, W.PCT),
        function() return ref().fadeOOC end)
    S:Toggle("Hide while mounted", Get(ref, "hideMounted"), Set(ref, "hideMounted", V))
    S:Toggle("Hide without a target", Get(ref, "hideNoTarget"), Set(ref, "hideNoTarget", V))
    S:Toggle("Hide in vehicles", Get(ref, "hideVehicle"), Set(ref, "hideVehicle", V))
    S:Toggle("Hide in pet battles", Get(ref, "hidePetBattle"), Set(ref, "hidePetBattle", V))

    S = L:Section("Group Background")
    S:Toggle("Show group background", Get(bb, "show"), Set(bb, "show", RS(key)))
    S:DependAll(function() return bb().show end,
        S:Toggle("Group border", Get(bb, "border"), Set(bb, "border", RS(key))),
        S:Color("Background color", CGet(bb, "color"), CSet(bb, "color", RS(key)), true),
        S:Slider("Padding", 0, 20, 1, Get(bb, "padding"), Set(bb, "padding", RS(key)), nil, W.PX))
end

function B.Extras(L, key)
    local ref = BarRef(key)
    local S = L:Section("Extras")
    S:Toggle("Tooltips on hover", Get(ref, "tooltip"), Set(ref, "tooltip", RS(key)),
        "Off: icons let the mouse through (mouseover casts on frames below keep working).")
    if CDM:BarFamily(key) == "cd" then
        S:Toggle("Item count", Get(ref, "itemCount"), Set(ref, "itemCount", function() CDM:UpdateAllOwn() end),
            "Number of items / charges for items and healthstones.")
        S:Toggle("Show items you don't carry", function() return not ref().hideMissing end,
            function(v) ref().hideMissing = not v; CDM:Changed(); CDM:QueueRestyle(key) end,
            "Off: items and healthstones that are not in your bags are hidden.")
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

-- Edit Mode panel tabs for one group mover
function CDM:EditTabs(key)
    return {
        { key = "bar",        label = "Group",      build = Tab(key, B.Bar) },
        { key = "layout",     label = "Layout",     build = Tab(key, B.Layout) },
        { key = "icons",      label = "Icons",      build = Tab(key, B.Icons) },
        { key = "text",       label = "Texts",      build = Tab(key, B.Text) },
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

    local S = L:Section("Tools")
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, "primary", "Move and size every group.")
    BlizzButton(S, "Blizzard's Cooldown Settings choose which spells, auras and timer bars are tracked.")
    S:Button(nil, "Check Edit Mode layout", function() CDM:CheckEditModeLayout(true) end, nil,
        "Blizzard's cooldown viewers must stay visible (\"Always\") in your Edit Mode layout.")
    S:Toggle("Check the layout at login", Get(g, "editModeCheck"), Set(g, "editModeCheck"))
    S:DangerButton(nil, GUI.isForever and "Reset this talent group" or "Reset this spec", function() CDM:Repopulate() end,
        "Reset Core, Utility and Auras of this " .. SPEC .. " to Blizzard's layout? Your own groups, items, trinkets and racials stay.",
        "Clears your order and hidden spells in Core, Utility and Auras (this " .. SPEC .. " only).")
    S:Button(nil, GUI.isForever and "Sync to both talent groups" or "Sync to all specs", function()
        local n = CDM:SyncGeneric()
        CDM:Print(("Copied %d item / trinket / racial entries to your other " .. SPEC .. "s."):format(n))
    end, nil, "Copies items, trinkets, racial and healthstone entries of this " .. SPEC .. " to every other one (adds only).")

    S = L:Section("Text")
    S:Dropdown("Font", FontItems, Get(g, "font"), Set(g, "font", function() CDM:RefreshAll(true) end),
        "Used by every text of the Cooldown Manager unless a text picks its own font.")
    S:Dropdown("Font outline", OUTLINE_ITEMS, Get(g, "fontOutline"), Set(g, "fontOutline", function() CDM:RefreshAll(true) end))

    S = L:Section("Proc Glow")
    S:Dropdown("Glow style", GLOW_STYLES, Get(pg, "style"), Set(pg, "style", function() CDM:RefreshProcGlows() end))
    S:Dropdown("Glow color", GLOW_COLORS, Get(pg, "colorMode"), Set(pg, "colorMode", function() CDM:RefreshProcGlows() end))
    S:DependsOn(S:Color("Custom glow color", CGet(pg, "color"), CSet(pg, "color", function() CDM:RefreshProcGlows() end)),
        function() return pg().colorMode == "custom" end)

    S = L:Section("Hidden Spells (this " .. SPEC .. ")")
    local hidden = CDM:CreateHiddenList(S, S:GetWidth() - 28)
    S:Custom(nil, hidden, true)

    L:Text("Blizzard's Cooldown Manager keeps tracking every spell; GravityUI only restyles and moves its icons. "
        .. "Choose the tracked spells in Blizzard's Cooldown Settings, then arrange them in Icon Groups or in Edit Mode.")
    return L
end

-------------------------------------------------------------------------------
-- Icon Groups: card overview + drill-down per group, all inside one tab.
-- Every group page is built with the tab (hidden), so the options search
-- indexes all of them; a search jump opens the group that holds the row.
-------------------------------------------------------------------------------
local groupsState = { open = nil }    -- group key, "__new" or nil (overview)
local groupsTab = {}                  -- owner for messages; .D = live tab object
local newGroup = { name = "", type = "cooldowns" }
local pageKeys = setmetatable({}, { __mode = "k" })   -- page frame -> key

local CARD_H, CARD_GAP, CARD_COLS, PREVIEW = 108, 10, 3, 8

local function GroupBuild(L, key)
    B.Bar(L, key, nil, nil, true)
    B.Layout(L, key)
    B.Icons(L, key)
    B.Text(L, key)
    B.Visibility(L, key)
    B.Extras(L, key)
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
    c.icons = {}
    for i = 1, PREVIEW do
        local t = c:CreateTexture(nil, "ARTWORK")
        t:SetSize(22, 22)
        t:SetPoint("BOTTOMLEFT", 12 + (i - 1) * 25, 12)
        t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        c.icons[i] = t
    end
    c.plus = W:Text(c, 28, "textDim")
    c.plus:SetPoint("CENTER", 0, 8)
    c.plus:SetText("+")
    c.plus:Hide()
    c.hint = W:Text(c, 12, "textDim")
    c.hint:SetPoint("BOTTOM", 0, 16)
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

local function FillCard(c, key)
    local d = CDM:BarDB(key)
    if not d then return end
    c.title:SetText(CDM:BarLabel(key))
    local items = CDM:StripItems(key)
    local live = 0
    for _, it in ipairs(items) do if it.live then live = live + 1 end end
    local kind = GUI:Tr(CDM.TYPE_LABEL[CDM:BarType(key)] or "")
    local sync = CDM:IsBuiltin(key) and ("  ·  " .. GUI:Tr(CDM:IsSynced(key) and "synced with Blizzard" or "own list")) or ""
    c.sub:SetText(("%s  ·  %s%s"):format(kind,
        GUI:Tr(#items == 1 and "%d icon (%d shown)" or "%d icons (%d shown)"):format(#items, live), sync))
    if d.enabled then
        c.state:SetText(T:AccentText("On"))
    else
        c.state:SetText("|cffff5555Off|r")
    end
    for i, t in ipairs(c.icons) do
        local it = items[i]
        if it then
            t:SetTexture(it.tex or 134400)
            t:SetAlpha(it.live and 1 or 0.35)
            t:SetDesaturated(not it.live)
            t:Show()
        else
            t:Hide()
        end
    end
end

-- header of a group page: back button, group name, rename / delete
local function GroupHeader(parent, width, key, D)
    local h = CreateFrame("Frame", nil, parent)
    h:SetSize(width, 34)
    local back = W:Button(h, "‹ All groups", 110, 26, function() D:ShowPage(nil) end)
    back:SetPoint("LEFT")
    local title = W:Text(h, 18)
    title:SetPoint("LEFT", back, "RIGHT", 14, 0)
    if key == "__new" then
        title:SetText("New Group")
    else
        title:SetText(CDM:BarLabel(key))
        local kind = W:Text(h, 11, "textDim")
        kind:SetPoint("LEFT", title, "RIGHT", 10, -1)
        kind:SetText(CDM.TYPE_LABEL[CDM:BarType(key)] or "")
        if not CDM:IsBuiltin(key) then
            local del = W:Button(h, "Delete group", 110, 26, function()
                W:Confirm(("Delete the group |cff30d1ff%s|r? Its icons go back to their default groups."):format(CDM:BarLabel(key)),
                    function() CDM:DeleteBar(key) end)
            end, "danger")
            del:SetPoint("RIGHT")
            local rename = W:EditBox(h, nil, 160, function() return CDM:BarLabel(key) end,
                function(v) if v and v ~= "" and v ~= CDM:BarLabel(key) then CDM:RenameBar(key, v) end end)
            rename:SetPoint("RIGHT", del, "LEFT", -8, 0)
            local lbl = W:Text(h, 11, "textDim")
            lbl:SetPoint("RIGHT", rename, "LEFT", -8, 0)
            lbl:SetText("Rename group")
            h.rename = rename
        end
    end
    h.layoutHeight = 34
    return h
end

local function BuildGroupsTab(content, width)
    local D = { pages = {}, layouts = {} }
    groupsTab.D = D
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
    L:Text("Each group shows cooldown or aura icons. Click a group to edit it; Core, Utility and Auras follow Blizzard's Cooldown Settings.")
    local keys = CDM.db and CDM:BarKeys() or CDM.BUILTIN
    local cardW = math.floor((L.width - (CARD_COLS - 1) * CARD_GAP) / CARD_COLS)
    local n = #keys + 1
    local rows = math.ceil(n / CARD_COLS)
    local grid = CreateFrame("Frame", nil, ov)
    grid:SetSize(L.width, rows * (CARD_H + CARD_GAP) - CARD_GAP)
    grid.layoutHeight = grid:GetHeight()
    D.cards = {}
    for i = 1, n do
        local c = NewCard(grid, cardW)
        c:SetPoint("TOPLEFT", ((i - 1) % CARD_COLS) * (cardW + CARD_GAP), -math.floor((i - 1) / CARD_COLS) * (CARD_H + CARD_GAP))
        local key = keys[i]
        if key then
            c.key = key
            c:SetScript("OnClick", function() PlaySound(SOUNDKIT.IG_MAINMENU_OPTION); D:ShowPage(key) end)
            D.cards[#D.cards + 1] = c
        else
            c.title:SetText("")
            c.plus:Show()
            c.hint:SetText("New Group")
            c.hint:Show()
            for _, t in ipairs(c.icons) do t:Hide() end
            c:SetScript("OnClick", function() PlaySound(SOUNDKIT.IG_MAINMENU_OPTION); D:ShowPage("__new") end)
        end
    end
    L:Add(grid)
    L:CloseSection()
    D.pages.__overview, D.layouts.__overview = ov, L

    -- one page per group (search indexes all of them)
    for _, key in ipairs(keys) do
        local p = Page(key)
        local GL = W:Layout(p, width)
        local pushed = ctx and ctx.path and (#ctx.path + 1)
        if pushed then ctx.path[pushed] = CDM:BarLabel(key) end
        GL:Add(GroupHeader(p, GL.width, key, D))
        local ok, err = pcall(GroupBuild, GL, key)
        if not ok then geterrorhandler()(err) end
        if pushed then ctx.path[pushed] = nil end
        GL:CloseSection()
        D.pages[key], D.layouts[key] = p, GL
    end

    -- new group
    local np = Page("__new")
    local NL = W:Layout(np, width)
    NL:Add(GroupHeader(np, NL.width, "__new", D))
    local S = NL:Section("New Group")
    S:Edit("Name", function() return newGroup.name end, function(v) newGroup.name = v end)
    S:Dropdown("Type", TYPE_ITEMS, function() return newGroup.type end, function(v) newGroup.type = v end,
        "Cooldowns / Utility groups show cooldown icons, items and trinkets; aura groups show buff icons and cast timers.")
    S:Button(nil, "Create group", function()
        local key = CDM:CreateBar(newGroup.type, newGroup.name)
        if key then
            newGroup.name = ""
            CDM:Print(("Created the group \"%s\". Add icons with + in its icon strip."):format(CDM:BarLabel(key)))
        end
    end, "primary")
    NL:Text(("Groups are shared by all specializations; their icons are chosen per specialization. Up to %d own groups."):format(CDM.MAX_CUSTOM_BARS))
    NL:CloseSection()
    D.pages.__new, D.layouts.__new = np, NL

    function D:ShowPage(key, keepScroll)
        if key ~= nil and not self.pages[key] then key = nil end
        groupsState.open = key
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
        for _, c in ipairs(self.cards) do FillCard(c, c.key) end
    end

    function D:Refresh()
        local key = groupsState.open or "__overview"
        local lay = self.layouts[key]
        if lay and lay.Refresh then lay:Refresh() end
        if key == "__overview" then self:RefreshCards() end
    end

    D:ShowPage(groupsState.open, true)
    return D
end

-- live card refresh while the overview is visible (coalesced)
local cardPending = false
local function CardsSoon()
    local D = groupsTab.D
    if cardPending or not D or not D.pages.__overview:IsVisible() then return end
    cardPending = true
    C_Timer.After(0.4, function()
        cardPending = false
        local d2 = groupsTab.D
        if d2 and d2.pages.__overview:IsVisible() then d2:RefreshCards() end
    end)
end
GUI:On("CDM_UPDATED", groupsTab, CardsSoon)
GUI:On("CDM_CHANGED", groupsTab, CardsSoon)

-- search jump into a group page: open that group before the row is scrolled to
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
    local D = groupsTab.D
    if not D or not entry or not entry.holder or entry.holder.layout ~= D then return end
    local k = PageOf(entry.cell)
    if k then D:ShowPage(k ~= "__overview" and k or nil, true) end
end)

-- groups changed (create / delete / rename / reorder, profile): rebuild the
-- options pages (also re-indexes the search); otherwise just show the page
local function GroupsSignature()
    local parts = {}
    if CDM.db then
        for _, k in ipairs(CDM:BarKeys()) do
            parts[#parts + 1] = k .. "=" .. CDM:BarLabel(k) .. "/" .. CDM:BarType(k)
        end
    end
    return table.concat(parts, ";")
end

function CDM:RefreshOptionsBars(selectKey)
    if selectKey ~= nil then groupsState.open = selectKey end
    local open = groupsState.open
    if open and open ~= "__new" and not self:BarDB(open) then groupsState.open = nil end
    local sig = GroupsSignature()
    local O = GUI.Options
    if sig ~= groupsState.sig then
        local first = groupsState.sig == nil
        groupsState.sig = sig
        if not first and O.frame then O:InvalidatePages() end
    elseif groupsTab.D and groupsTab.D.pages.__overview:GetParent():IsVisible() then
        groupsTab.D:ShowPage(groupsState.open, true)
    end
end

-------------------------------------------------------------------------------
-- Tracking Bars
-------------------------------------------------------------------------------
local B_TB = {}

local function TR() CDM:RefreshTracking() end

function B_TB.General(L)
    local ref = DBRef("tracking")
    local S = L:Section("Aura Timers")
    S:Toggle("Enable aura timers", Get(ref, "enabled"), function(v)
        ref().enabled = v
        if v then CDM:RefreshTracking() else GUI:RequestReload() end
    end, "Off: Blizzard shows its own tracked bars again (reload).")
    BlizzButton(S, "Choose the spells under \"Tracked Bars\" in Blizzard's Cooldown Settings.")
    L:Text("Aura timers mirror Blizzard's \"Tracked Bars\" (Cooldown Settings) live, in Blizzard's order: add, remove or reorder spells there. "
        .. "GravityUI draws its own timer bars and copies Blizzard's values, so everything keeps working in combat.")
end

function B_TB.Layout(L)
    local ref = DBRef("tracking")
    local S = L:Section("Size & Layout")
    S:Slider("Width", 60, 500, 1, Get(ref, "width"), Set(ref, "width", TR), nil, W.PX)
    S:Slider("Height", 8, 60, 1, Get(ref, "height"), Set(ref, "height", TR), nil, W.PX)
    S:Slider("Spacing", 0, 20, 1, Get(ref, "spacing"), Set(ref, "spacing", TR), nil, W.PX)
    S:Dropdown("Grow direction", TB_GROW, Get(ref, "grow"), Set(ref, "grow", TR))
    S:Toggle("Show inactive timers", Get(ref, "showInactive"), Set(ref, "showInactive", TR),
        "Also show tracked spells that are not active right now (empty bar).")
    S = L:Section("Visibility")
    S:Dropdown("Show timers", VIS_ITEMS, Get(ref, "visibility"), Set(ref, "visibility", TR))
    S:Slider("Opacity", 0.05, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", TR), nil, W.PCT)
end

function B_TB.Style(L)
    local ref = DBRef("tracking")
    local br, ic, sp = DBRef("tracking", "border"), DBRef("tracking", "icon"), DBRef("tracking", "spark")
    local S = L:Section("Timer Bar")
    S:Dropdown("Texture", StatusbarItems, Get(ref, "texture"), Set(ref, "texture", TR))
    S:Dropdown("Bar color", TB_COLORS, Get(ref, "colorMode"), Set(ref, "colorMode", TR))
    S:DependsOn(S:Color("Custom bar color", CGet(ref, "color"), CSet(ref, "color", TR), nil, "Used with bar color \"Custom\"."),
        function() return ref().colorMode == "custom" end)
    S:Dropdown("Background", TB_BG, Get(ref, "bgMode"), Set(ref, "bgMode", TR))
    S:Color("Background color", CGet(ref, "bgColor"), CSet(ref, "bgColor", TR), true,
        "With \"Theme background\" only the opacity of this color is used.")
    S:Skip()
    BorderRows(S, br, TR)

    S = L:Section("Icon & Spark")
    S:Toggle("Show icon", Get(ic, "show"), Set(ic, "show", TR))
    S:DependAll(function() return ic().show end,
        S:Dropdown("Icon side", SIDE_ITEMS, Get(ic, "side"), Set(ic, "side", TR)),
        S:Slider("Icon zoom", 0, 0.3, 0.01, Get(ic, "zoom"), Set(ic, "zoom", TR), "Crops the icon edges.", W.PCT))
    S:Skip()
    S:Toggle("Show spark", Get(sp, "show"), Set(sp, "show", TR))
    S:DependsOn(S:Color("Spark color", CGet(sp, "color"), CSet(sp, "color", TR), true), function() return sp().show end)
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
        { key = "text",   label = "Texts",  build = Tab(nil, B_TB.Text) },
    }
end

-------------------------------------------------------------------------------
-- Rotation Helper
-------------------------------------------------------------------------------
local function RR() CDM:RefreshRotation() end

local function BuildRotation(L)
    if not GUI:HasFeature("assistedCombat") then
        -- WoW Forever: no Assisted Combat suggestions
        L:Text(UNSUPPORTED .. " The rotation helper uses Blizzard's Assisted Combat suggestions.")
        return
    end
    local ref = DBRef("rotation")
    local br, hl = DBRef("rotation", "border"), DBRef("rotation", "highlight")
    local S = L:Section("Rotation Helper Icon")
    S:Toggle("Enable", Get(ref, "enabled"), Set(ref, "enabled", RR), "Shows Blizzard's suggested next spell (Assisted Combat).")
    S:Toggle("Only in combat", Get(ref, "onlyInCombat"), Set(ref, "onlyInCombat", RR))
    S:Slider("Size", 16, 128, 1, Get(ref, "size"), Set(ref, "size", RR), nil, W.PX)
    S:Slider("Icon zoom", 0, 0.3, 0.01, Get(ref, "zoom"), Set(ref, "zoom", RR), "Crops the icon edges.", W.PCT)
    S:Toggle("Global cooldown swipe", Get(ref, "showGCD"), Set(ref, "showGCD", RR))
    S:Skip()
    BorderRows(S, br, RR)
    DependRest(S, 1, function() return ref().enabled end)
    TextSection(L, "Keybind", DBRef("rotation", "keybind"), RR)

    S = L:Section("Highlight in Icon Groups")
    S:Toggle("Highlight the suggested spell", Get(hl, "enabled"), Set(hl, "enabled", RR),
        "Glows the suggested spell's icon in your icon groups.")
    S:DependAll(function() return hl().enabled end,
        S:Dropdown("Glow style", GLOW_STYLES, Get(hl, "style"), Set(hl, "style", RR)),
        S:Color("Glow color", CGet(hl, "color"), CSet(hl, "color", RR), true))
    L:Text("Uses Blizzard's Assisted Combat suggestions; they need the \"Assisted Highlight\" / rotation helper to be available for your class.")
end

function CDM:RotationEditTabs()
    return { { key = "settings", label = "General", build = Tab(nil, BuildRotation) } }
end

-------------------------------------------------------------------------------
-- Action Highlights
-------------------------------------------------------------------------------
local function GlowEntryRef(e) return function() return e end end

local function BuildBarGlows(L, D)
    local S = L:Section("Action Highlights")
    S:Button(nil, "Add highlight", function()
        if CDM:AddBarGlow() then D:Rebuild() end
    end, "primary", "Adds a new highlight for this " .. SPEC .. ".")
    local gd = DBRef("barGlow")
    S:Dropdown("Default glow style", GLOW_STYLES, Get(gd, "style"), Set(gd, "style"), "Used by new highlights.")
    L:Text("Highlights an ability on your GravityUI action bars and in your icon groups while a buff is active (or missing). "
        .. "Tip: buffs tracked in Blizzard's Cooldown Manager work best in combat.")

    local list = CDM:BarGlowList(false) or {}
    if not CDM.specID then
        L:Text("|cffff5555Your " .. SPEC .. " is not known yet.|r")
    elseif #list == 0 then
        L:Text("No highlights for this " .. SPEC .. " yet.")
    end
    local function R() CDM:RefreshBarGlows() end
    for i, e in ipairs(list) do
        local ref = GlowEntryRef(e)
        S = L:Section("Highlight " .. i)
        S:Edit("Buff (spell ID)", function() return tostring(ID(e.trigger) or "") end,
            function(v) e.trigger = tonumber(v) or 0; R() end)
        S:Custom(nil, CDM:CreateSpellLabel(S, 200, function() return e.trigger end))
        S:Dropdown("When", MODE_ITEMS, Get(ref, "mode"), Set(ref, "mode", R),
            "Highlight the ability while this buff is active, or while it is missing (e.g. a buff to refresh).")
        S:Skip()
        S:Edit("Highlighted ability (spell ID)", function() return tostring(ID(e.target) or "") end,
            function(v) e.target = tonumber(v) or 0; R() end)
        S:Custom(nil, CDM:CreateSpellLabel(S, 200, function() return e.target end))
        S:Dropdown("Glow style", GLOW_STYLES, Get(ref, "style"), Set(ref, "style", R))
        S:Dropdown("Glow color", GLOW_COLORS, Get(ref, "colorMode"), Set(ref, "colorMode", R))
        S:DependsOn(S:Color("Custom color", CGet(ref, "color"), CSet(ref, "color", R), nil, "Used with glow color \"Custom\"."),
            function() return e.colorMode == "custom" end)
        S:Toggle("Only in combat", Get(ref, "combat"), Set(ref, "combat", R))
        S:DangerButton(nil, "Remove", function()
            CDM:RemoveBarGlow(e)
            D:Rebuild()
        end, ("Remove highlight %d?"):format(i))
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
-- Mobility
-------------------------------------------------------------------------------
local function MV() CDM:RefreshMovement() end

local function BuildMovement(L)
    local ref, tx = DBRef("movement"), DBRef("movement", "text")
    local S = L:Section("Mobility")
    S:Toggle("Enable", Get(ref, "enabled"), Set(ref, "enabled", MV), "Shows your mobility abilities while they are on cooldown.")
    S:Toggle("Only in combat", Get(ref, "onlyInCombat"), Set(ref, "onlyInCombat", MV))
    S:Edit("Prefix", Get(ref, "prefix"), Set(ref, "prefix", MV), false,
        "Text in front of the spell name, e.g. \"No\" shows \"No Blink  12.3\". Empty = name only.")
    S:Slider("Opacity", 0.1, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", MV), nil, W.PCT)
    local function on() return ref().enabled end
    DependRest(S, 1, on)

    S = L:Section("Text")
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(tx, "font"), Set(tx, "font", MV))
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(tx, "outline"), Set(tx, "outline", MV))
    S:Slider("Font size", 8, 32, 1, Get(tx, "size"), Set(tx, "size", MV))
    S:Color("Color", CGet(tx, "color"), CSet(tx, "color", MV))
    DependRest(S, 0, on)

    local spells = CDM:MovementSpells(true)
    S = L:Section(GUI.isForever and "Abilities (this class)" or "Abilities (this specialization)")
    if #spells == 0 then
        L:Text(GUI.isForever and "No mobility abilities known for this class." or "No mobility abilities known for this specialization.")
    end
    for _, id in ipairs(spells) do
        S:Toggle(CDM:SpellName(id) or ("Spell " .. id), function() return not CDM.db.movement.off[id] end,
            function(v) CDM.db.movement.off[id] = not v; MV() end)
    end
end

function CDM:MovementEditTabs()
    return { { key = "settings", label = "General", build = Tab(nil, BuildMovement) } }
end

-- Free movement alert (own mover; the same builder on the Mobility tab and in Edit Mode)
local function FMR() CDM:RefreshFreeMovement() end

local function SoundItems()
    local out = { { value = "None", text = "None" } }
    for _, it in ipairs(W:MediaItems("sound")) do out[#out + 1] = it end
    return out
end

local function BuildFreeMovement(L)
    if GUI.isForever then
        -- WoW Forever: no Time Spiral / Spatial Paradox
        L:Text("Free Movement Alert: " .. UNSUPPORTED)
        return
    end
    local ref, tx = DBRef("movement", "freeMove"), function() return CDM.db.movement.freeMove.text end
    local S = L:Section("Free Movement Alert")
    S:Toggle("Enable", Get(ref, "enabled"), Set(ref, "enabled", FMR),
        "Shows \"FREE MOVEMENT: 7.4s\" while Time Spiral grants a free cast of your movement ability, "
        .. "or \"SPATIAL PARADOX\" while you can cast while moving.")
    S:Button(nil, "Test", function() CDM:TestFreeMovement(6) end, nil, "Shows the alert for 6 seconds (with sound).")
    S:Toggle("Play sound", Get(ref, "sound"), Set(ref, "sound", FMR), "Plays once when the alert appears.")
    S:DependsOn(S:Dropdown("Sound", SoundItems, Get(ref, "soundFile"), Set(ref, "soundFile", FMR)),
        function() return ref().sound end)
    S:Toggle("Pulse", Get(ref, "pulse"), Set(ref, "pulse", FMR), "The text pulses between its color and white.")
    S:Skip()
    S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(tx, "font"), Set(tx, "font", FMR))
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(tx, "outline"), Set(tx, "outline", FMR))
    S:Slider("Font size", 10, 48, 1, Get(tx, "size"), Set(tx, "size", FMR))
    S:Color("Color", CGet(tx, "color"), CSet(tx, "color", FMR))
    DependRest(S, 2, function() return ref().enabled end)   -- after Enable + Test alert
    L:Text("Position: \"Free Movement Alert\" in Edit Mode. In combat Blizzard may hide the buff itself; "
        .. "then the alert follows the proc glow of your movement ability (10 seconds).")
end

function CDM:FreeMovementEditTabs()
    return { { key = "settings", label = "General", build = Tab(nil, BuildFreeMovement) } }
end

local moveTab = {}
local function BuildMovementTab(content, width)
    local D = DynamicTab(function(L) BuildMovement(L); BuildFreeMovement(L) end)(content, width)
    moveTab.D = D
    return D
end
GUI:On("CDM_SPEC_CHANGED", moveTab, function()
    if moveTab.D then moveTab.D:Rebuild() end
end)

-------------------------------------------------------------------------------
-- Page
--
-- Extra tabs from other files (e.g. Resources): before this file loads,
--   CDM.extraTabs[#CDM.extraTabs + 1] = { key = "...", label = "...", build = fn }   -- or subtabs = {...}
-- or at any time later: CDM:AddOptionsTab(tabDef). Extra tabs sit before "Mobility".
-------------------------------------------------------------------------------
CDM:RefreshOptionsBars()

local tabs = {
    { key = "overview",   label = "Overview",          build = BuildGeneral },
    { key = "groups",     label = "Icon Groups",       build = BuildGroupsTab },
    { key = "auratimers", label = "Aura Timers",       build = Tab(nil, B_TB.General, B_TB.Layout, B_TB.Style, B_TB.Text) },
}
for _, t in ipairs(CDM.extraTabs or {}) do
    if type(t) == "table" and t.key and (t.build or t.subtabs) then tabs[#tabs + 1] = t end
end
-- extra tabs (Resources) sit before Mobility; the two least used tabs go last
local mobilityTab = { key = "mobility", label = "Mobility", build = BuildMovementTab }
tabs[#tabs + 1] = mobilityTab
tabs[#tabs + 1] = { key = "highlights", label = "Action Highlights", build = BuildGlowsTab }
tabs[#tabs + 1] = { key = "rotation", label = "Rotation Helper", build = Tab(nil, BuildRotation) }

local page = {
    key = "cooldownmanager", label = "Cooldown Manager", order = 30, group = "Modules",
    module = "CooldownManager",
    desc = "Icon groups for your cooldowns and auras, aura timers, action highlights, resources, mobility and the rotation helper.",
    keywords = "cdm cooldown manager icon groups core utility auras aura timers tracked bars action highlights glow proc rotation helper mobility movement cooldown text trinket racial potion healthstone keybind resources",
    tabs = tabs,
}
GUI.Options:RegisterPage(page)

-- late extra tabs (inserted before "Mobility"; the open page re-lays its tabs)
function CDM:AddOptionsTab(def)
    if type(def) ~= "table" or not def.key or not (def.build or def.subtabs) then return end
    for _, t in ipairs(tabs) do
        if t.key == def.key then return end
    end
    local at = #tabs
    for i, t in ipairs(tabs) do
        if t == mobilityTab then at = i break end
    end
    table.insert(tabs, at, def)
    local O = GUI.Options
    if O.frame and O.frame:IsShown() and O.current == page then
        O.current = nil
        O:Select(page.key, page.currentTab)
    end
end

-- own groups differ per profile (after the options invalidate their pages)
GUI:On("PROFILE_CHANGED", groupsTab, function() C_Timer.After(0, function() CDM:RefreshOptionsBars() end) end)
GUI:On("GUI_READY", groupsTab, function() CDM:RefreshOptionsBars() end)

CDM.broken = nil

-------------------------------------------------------------------------------
-- Edit Mode "Elements" list: switch the single elements on / off there (also
-- while they are off). The icon groups stay in the group options.
-------------------------------------------------------------------------------
if GUI.RegisterOptionalMover then
    local function Available()
        if not CDM:IsEnabled() then return false, "Module Cooldown Manager is off" end
        return true
    end
    local function Optional(key, label, tab, desc, ref, apply)
        GUI:RegisterOptionalMover({
            key = key, label = label, category = "Cooldown Manager",
            desc = desc, page = "cooldownmanager", tab = tab,
            isEnabled = function() return CDM.db and ref().enabled and true or false end,
            setEnabled = function(on)
                ref().enabled = on and true or false
                apply(on)
            end,
            isAvailable = Available,
        })
    end
    Optional("CDM_Movement", "Mobility", "mobility",
        "Your mobility abilities while they are on cooldown.", DBRef("movement"), MV)
    if not GUI.isForever then
        Optional("CDM_FreeMovement", "Free Movement Alert", "mobility",
            "\"FREE MOVEMENT\" while Time Spiral grants a free movement cast, \"SPATIAL PARADOX\" while you can cast on the move.",
            DBRef("movement", "freeMove"), FMR)
    end
    if GUI:HasFeature("assistedCombat") then
        Optional("CDM_RotationIcon", "Rotation Helper", "rotation",
            "Blizzard's suggested next spell (Assisted Combat).", DBRef("rotation"), RR)
    end
    -- aura timers: switching them off gives Blizzard's tracked bars back (reload)
    Optional("CDM_TrackingBars", "Aura Timers", "auratimers",
        "Blizzard's \"Tracked Bars\" as GravityUI timer bars.", DBRef("tracking"), function(on)
            if on then CDM:RefreshTracking() else GUI:RequestReload() end
        end)
end
