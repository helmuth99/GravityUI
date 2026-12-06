-------------------------------------------------------------------------------
-- GravityUI - Action bar options
-- Section builders (B.*) are used by BOTH the options window (one sub-tab
-- per bar) and the Edit Mode panel (small tabs per bar), so both always edit
-- the same values. All getters resolve the bar table lazily, so cached pages
-- keep working after a profile switch.
-------------------------------------------------------------------------------
local _, GUI = ...
local AB = GUI:GetModule("ActionBars")
local W = GUI.Widgets
local U = GUI.Utils

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local VIS_ITEMS = Items({
    { "always", "Always" }, { "combat", "In combat" }, { "nocombat", "Out of combat" },
    { "mouseover", "Mouseover (fade)" }, { "hidden", "Hidden" }, { "custom", "Custom macro condition" },
})
local BLIZZ_VIS_ITEMS = Items({ { "always", "Always" }, { "mouseover", "Mouseover (fade)" }, { "hidden", "Hidden" } })
local ORIENT_ITEMS = Items({ { "HORIZONTAL", "Horizontal (rows)" }, { "VERTICAL", "Vertical (columns)" } })
local GROW_ITEMS = Items({
    { "TOPLEFT", "From top left (right, down)" }, { "TOPRIGHT", "From top right (left, down)" },
    { "BOTTOMLEFT", "From bottom left (right, up)" }, { "BOTTOMRIGHT", "From bottom right (left, up)" },
})
local TOOLTIP_ITEMS = Items({ { "always", "Always" }, { "ooc", "Out of combat only" }, { "never", "Never" } })
local BORDER_COLORS = Items({ { "theme", "Theme border" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local BG_COLORS = Items({ { "theme", "Theme background" }, { "custom", "Custom" } })
local FEEDBACK_COLORS = Items({ { "accent", "Accent color" }, { "class", "Class color" }, { "white", "White" }, { "custom", "Custom" } })
local GLOW_STYLES = Items({ { "proc", "Blizzard proc (animated)" }, { "button", "Action button glow" },
                            { "pixel", "Pixel lines" }, { "autocast", "Auto-cast sparkles" } })
local GLOW_COLORS = Items({ { "default", "Default colors" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local OUTLINE_ITEMS = Items({ { "", "None" }, { "OUTLINE", "Outline" }, { "THICKOUTLINE", "Thick outline" } })
local LOCK_ITEMS = Items({
    { "unlocked", "Unlocked" }, { "shift", "Locked - Shift to drag" }, { "alt", "Locked - Alt to drag" },
    { "ctrl", "Locked - Ctrl to drag" }, { "none", "Fully locked" },
})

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

local function PageItems(zeroText)
    local out = { { value = 0, text = zeroText or "Off" } }
    for i = 1, 15 do out[#out + 1] = { value = i, text = "Page " .. i } end
    return out
end

-- lazy table references + getters / setters
local function BarRef(key, sub)
    return function()
        local d = AB:BarDB(key)
        if sub then return d[sub] end
        return d
    end
end
local function DBRef(key) return function() return AB.db[key] end end
local function GlobalRef(sub)
    return function()
        local g = AB:Global()
        if sub then return g[sub] end
        return g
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

-------------------------------------------------------------------------------
-- Per-bar section builders
-------------------------------------------------------------------------------
local B = {}
AB.OptionBuilders = B

function B.Layout(L, key)
    local info = AB:Info(key)
    local ref = BarRef(key)
    local function R() AB:RefreshBar(key) end

    local S = L:Section("Bar")
    S:Toggle("Enable " .. info.label, Get(ref, "enabled"), function(v) AB:SetBarEnabled(key, v) end,
        "Disabled bars release their key bindings and are hidden.")
    if info.isStance then
        S:Skip()
        L:Text("The stance bar only shows as many buttons as your character has stances / forms.")
        S = L:Section("Buttons")
    end
    S:Slider("Buttons", 1, info.count, 1, Get(ref, "buttons"), Set(ref, "buttons", R))
    S:Slider("Buttons per row", 1, info.count, 1, Get(ref, "perRow"), Set(ref, "perRow", R),
        "With vertical orientation: buttons per column.")
    S:Dropdown("Orientation", ORIENT_ITEMS, Get(ref, "orientation"), Set(ref, "orientation", R))
    S:Dropdown("Start corner", GROW_ITEMS, Get(ref, "growDirection"), Set(ref, "growDirection", R),
        "The first button sits in this corner, the others follow away from it.")
    S:Slider("Button width", 16, 80, 1, Get(ref, "width"), Set(ref, "width", R))
    S:Slider("Button height", 16, 80, 1, Get(ref, "height"), Set(ref, "height", R))
    S:Slider("Spacing", -2, 20, 1, Get(ref, "spacing"), Set(ref, "spacing", R),
        "Gap between buttons. Negative values let the borders overlap.")
    S:Button(nil, "Square buttons", function()
        local d = ref()
        d.height = d.width
        R()
        GUI:NotifySettingsChanged()
    end, nil, "Sets the height to the width.")
end

function B.Visibility(L, key)
    local info = AB:Info(key)
    local ref = BarRef(key)
    local mo = BarRef(key, "mouseover")
    local function R() AB:RefreshBar(key) end

    local S = L:Section("Visibility")
    S:Dropdown("Show bar", VIS_ITEMS, Get(ref, "visibility"), Set(ref, "visibility", R),
        info.isPetBar and "The pet bar is only shown while you have a pet." or nil)
    S:Slider("Opacity", 0.05, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", R), "Opacity while the bar is shown.")
    local custom = S:Edit("Custom condition", Get(ref, "visibilityCustom"), Set(ref, "visibilityCustom", R), true,
        "Macro conditions, e.g. \"[petbattle] hide; [combat] show; [mod:shift] show; hide\". Used with \"Custom macro condition\".")
    local rows = {}
    rows[#rows + 1] = S:Toggle("Hide in pet battles", Get(ref, "hidePetBattle"), Set(ref, "hidePetBattle", R))
    rows[#rows + 1] = S:Toggle("Hide in vehicles", Get(ref, "hideInVehicle"), Set(ref, "hideInVehicle", R),
        info.nativeMainBar and "Bar 1 shows the vehicle abilities - usually you want to keep it." or nil)
    rows[#rows + 1] = S:Toggle("Hide while mounted", Get(ref, "hideMounted"), Set(ref, "hideMounted", R))
    rows[#rows + 1] = S:Toggle("Hide without a target", Get(ref, "hideNoTarget"), Set(ref, "hideNoTarget", R))
    rows[#rows + 1] = S:Toggle("Hide without an enemy target", Get(ref, "hideNoEnemy"), Set(ref, "hideNoEnemy", R))
    -- evaluated before the visibility mode (also for "hidden" / custom): always editable
    S:Toggle("Show while dragging", Get(ref, "dragShow"), Set(ref, "dragShow", R),
        "Shows the bar (and empty slots) while a spell, item or macro is on the cursor.")

    S = L:Section("Mouseover Fade")
    local fadeRows = {
        S:Slider("Faded opacity", 0, 1, 0.05, Get(mo, "fadeAlpha"), Set(mo, "fadeAlpha", R)),
        S:Slider("Fade in (seconds)", 0, 2, 0.05, Get(mo, "fadeIn"), Set(mo, "fadeIn", R)),
        S:Slider("Fade out (seconds)", 0, 2, 0.05, Get(mo, "fadeOut"), Set(mo, "fadeOut", R)),
        S:Slider("Fade out delay (seconds)", 0, 3, 0.1, Get(mo, "delay"), Set(mo, "delay", R)),
        S:Toggle("Fully visible in combat", Get(mo, "showInCombat"), Set(mo, "showInCombat", R)),
    }

    S = L:Section("Interaction")
    if not info.isPetBar and not info.isStance then
        S:Toggle("Show empty slots", Get(ref, "showEmpty"), Set(ref, "showEmpty", R),
            "Off: empty buttons are invisible (they still accept dragged spells).")
    end
    S:Toggle("Click-through", Get(ref, "clickThrough"), Set(ref, "clickThrough", R),
        "Buttons ignore the mouse (key bindings still work).")
    S:Dropdown("Tooltips", TOOLTIP_ITEMS, Get(ref, "tooltip"), Set(ref, "tooltip"))

    AddRefresh(L, function()
        local d = ref()
        W:SetEnabled(custom, d.visibility == "custom")
        for _, r in ipairs(rows) do W:SetEnabled(r, d.visibility ~= "custom" and d.visibility ~= "hidden") end
        for _, r in ipairs(fadeRows) do W:SetEnabled(r, d.visibility == "mouseover") end
    end)
end

function B.Style(L, key)
    local function RS() AB:RefreshStyle(key) end
    local ref = BarRef(key)
    local bd, br, bg, cd = BarRef(key, "backdrop"), BarRef(key, "border"), BarRef(key, "barBg"), BarRef(key, "cooldown")

    local S = L:Section("Buttons")
    S:Slider("Icon zoom", 0, 0.3, 0.01, Get(ref, "iconZoom"), Set(ref, "iconZoom", RS), "Crops the icon edges.")
    S:Toggle("Slot background", Get(bd, "show"), Set(bd, "show", RS))
    S:Dropdown("Background color", BG_COLORS, Get(bd, "colorMode"), Set(bd, "colorMode", RS))
    S:Color("Custom background", CGet(bd, "color"), CSet(bd, "color", RS))
    S:Slider("Background opacity", 0, 1, 0.05, Get(bd, "alpha"), Set(bd, "alpha", RS))

    S = L:Section("Border")
    S:Slider("Border size (pixels)", 0, 4, 1, Get(br, "size"), Set(br, "size", RS))
    S:Dropdown("Border color", BORDER_COLORS, Get(br, "color"), Set(br, "color", RS))
    S:Color("Custom border color", CGet(br, "customColor"), CSet(br, "customColor", RS))

    S = L:Section("Bar Background")
    S:Toggle("Show bar background", Get(bg, "show"), Set(bg, "show", RS))
    S:Toggle("Bar border", Get(bg, "border"), Set(bg, "border", RS))
    S:Color("Background color", CGet(bg, "color"), CSet(bg, "color", RS))
    S:Slider("Background opacity", 0, 1, 0.05, Get(bg, "alpha"), Set(bg, "alpha", RS))
    S:Slider("Padding", 0, 20, 1, Get(bg, "padding"), Set(bg, "padding", RS))

    S = L:Section("Cooldown")
    S:Toggle("Cooldown numbers", Get(cd, "text"), Set(cd, "text", RS))
    S:Toggle("Scale with button size", Get(cd, "fit"), Set(cd, "fit", RS),
        "Number size follows the button size (see \"Size relative to button\"). Off = fixed \"Number size\".")
    S:Slider("Size relative to button", 0.2, 0.6, 0.01, Get(cd, "fitScale"), Set(cd, "fitScale", RS),
        "Used while \"Scale with button size\" is on. 0.34 = about a third of the button height.")
    S:Slider("Number size", 6, 32, 1, Get(cd, "size"), Set(cd, "size", RS), "Used while \"Scale with button size\" is off.")
    S:Toggle("Short format above 1 minute", Get(cd, "abbrev"), Set(cd, "abbrev", RS),
        "Shows \"2m\" instead of \"1:44\" while more than a minute is left.")
    S:Color("Number color", CGet(cd, "color"), CSet(cd, "color", RS))
    S:Slider("Number offset X", -20, 20, 1, Get(cd, "x"), Set(cd, "x", RS))
    S:Slider("Number offset Y", -20, 20, 1, Get(cd, "y"), Set(cd, "y", RS))
    S:Slider("Swipe opacity", 0, 1, 0.05, Get(cd, "swipeAlpha"), Set(cd, "swipeAlpha", RS))
    S:Toggle("Swipe edge", Get(cd, "edge"), Set(cd, "edge", RS), "The bright line along the cooldown swipe.")
end

local function TextSection(L, title, ref, RS, withHideEmpty)
    local S = L:Section(title)
    S:Toggle("Show", Get(ref, "show"), Set(ref, "show", RS))
    if withHideEmpty then
        S:Toggle("Hide on empty slots", Get(ref, "hideEmpty"), Set(ref, "hideEmpty", RS))
    else
        S:Skip()
    end
    S:Slider("Font size", 6, 32, 1, Get(ref, "size"), Set(ref, "size", RS))
    S:Color("Color", CGet(ref, "color"), CSet(ref, "color", RS))
    S:Dropdown("Font", function() return GUI.Theme:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font", RS),
        "Global font = the Action Bars font from the General tab (which follows the theme font).")
    S:Dropdown("Outline", GUI.Theme.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline", RS),
        "Global outline = the Action Bars outline from the General tab.")
    S:Dropdown("Anchor", PointItems, Get(ref, "point"), Set(ref, "point", RS))
    S:Skip()
    S:Slider("Offset X", -30, 30, 1, Get(ref, "x"), Set(ref, "x", RS))
    S:Slider("Offset Y", -30, 30, 1, Get(ref, "y"), Set(ref, "y", RS))
end

function B.Texts(L, key)
    local info = AB:Info(key)
    local function RS() AB:RefreshStyle(key) end
    TextSection(L, "Keybind Text", BarRef(key, "hotkey"), RS, not info.isPetBar and not info.isStance)
    if not info.isPetBar and not info.isStance then
        TextSection(L, "Macro Name", BarRef(key, "macro"), RS)
        TextSection(L, "Stack / Charge Count", BarRef(key, "count"), RS)
    end
    local cd = BarRef(key, "cooldown")
    local S = L:Section("Cooldown Numbers")
    S:Dropdown("Font", function() return GUI.Theme:FontOverrideItems() end, Get(cd, "font"), Set(cd, "font", RS),
        "Global font = the Action Bars font from the General tab (which follows the theme font).")
    S:Dropdown("Outline", GUI.Theme.OUTLINE_OVERRIDE_ITEMS, Get(cd, "outline"), Set(cd, "outline", RS),
        "Global outline = the Action Bars outline from the General tab.")
    L:Text("Size, color and position of the cooldown numbers are on the Style tab. Fonts follow the Action Bars font (General tab), which follows the theme font.")
end

function B.Paging(L, key)
    if key ~= "MainBar" then return end
    local ref = BarRef(key)
    local function R() AB:RefreshBar(key) end
    local function PGet(id) return function() return ref().paging[id] or 0 end end
    local function PSet(id) return function(v) ref().paging[id] = (v and v > 0) and v or nil; R() end end
    local states = AB.PAGING_STATES

    local S = L:Section("Modifier Paging")
    for _, st in ipairs(states.modifier) do
        S:Dropdown(st.label, PageItems(), PGet(st.id), PSet(st.id), "Switches Bar 1 to this page while " .. st.label .. " is held.")
    end

    local _, class = UnitClass("player")
    local classStates = states.class[class]
    S = L:Section("Form / Stance Paging")
    if classStates then
        for _, st in ipairs(classStates) do
            local def = AB.CLASS_PAGING_DEFAULTS[class] and AB.CLASS_PAGING_DEFAULTS[class][st.id]
            S:Dropdown(st.label, PageItems(def and ("Default (page " .. def .. ")") or "Off"), PGet(st.id), PSet(st.id))
        end
    end
    S:Toggle("Disable form paging", Get(ref, "disableFormPaging"), Set(ref, "disableFormPaging", R),
        "Bar 1 stays on its page in druid forms / stealth etc.")
    if GUI.isForever then
        -- no skyriding there; every stance / form pages like Blizzard's bar
        S:Skip()
        L:Text("WoW Forever: without an own choice Bar 1 follows every stance / form like Blizzard's bar (stance / form 1-4 -> page 7-10).")
    else
        S:Toggle("Disable skyriding paging", Get(ref, "disableSkyridingPaging"), Set(ref, "disableSkyridingPaging", R),
            "Bar 1 does not switch to the skyriding abilities while mounted.")
    end

    S = L:Section("Target Paging")
    for _, st in ipairs(states.target) do
        S:Dropdown(st.label, PageItems(), PGet(st.id), PSet(st.id))
    end

    S = L:Section("Custom Paging")
    S:Edit("Custom paging condition", Get(ref, "pagingCustom"), Set(ref, "pagingCustom", R), true,
        "Replaces the automatic page condition, e.g. \"[mod:alt] 2; [bonusbar:5] 11; 1\". Vehicle, override and possess pages are always handled first.")
    S:Button(nil, "Reset paging", function()
        local d = ref()
        wipe(d.paging)
        d.pagingCustom = ""
        d.disableFormPaging, d.disableSkyridingPaging = false, false
        R()
        GUI:NotifySettingsChanged()
    end, "danger")
end

function B.Copy(L, key)
    local info = AB:Info(key)
    local copyFrom
    local others = {}
    for _, o in ipairs(AB.BARS) do
        if o.key ~= key then
            copyFrom = copyFrom or o.key
            others[#others + 1] = { value = o.key, text = o.label }
        end
    end
    local S = L:Section("Copy Settings")
    S:Dropdown("Copy settings from", others, function() return copyFrom end, function(v) copyFrom = v end,
        "Copies layout, visibility, style, texts and cooldown settings. Enable state, paging and position stay as they are.")
    S:Button(nil, "Copy to " .. info.short, function()
        local src = copyFrom
        StaticPopup_Show("GRAVITYUIV2_CONFIRM",
            ("Copy all settings from |cff30d1ff%s|r to |cff30d1ff%s|r?"):format(AB:Info(src).label, info.label),
            nil, { fn = function()
                AB:CopyBarSettings(src, key)
                GUI:NotifySettingsChanged()
            end })
    end, "primary")
end

-------------------------------------------------------------------------------
-- Special elements
-------------------------------------------------------------------------------
local function Reload() GUI:RequestReload() end

function B.Extra(L)
    if AB.NO_EXTRA then
        local S = L:Section("Extra Action Button")
        S:Skip()
        L:Text(GUI.UNSUPPORTED_TEXT .. ": extra action button and zone ability. Blizzard's frames are left untouched.")
        return
    end
    local ref = DBRef("extra")
    local function R() AB:RefreshSpecial("extra") end
    local S = L:Section("Extra Action Button")
    S:Toggle("Manage extra abilities", Get(ref, "enabled"), Set(ref, "enabled", Reload),
        "Positions and styles Blizzard's extra action button and zone ability. Off: Blizzard handles them (reload).")
    S:Slider("Scale", 0.5, 2, 0.05, Get(ref, "scale"), Set(ref, "scale", R))
    S:Toggle("Hide artwork", Get(ref, "hideArtwork"), Set(ref, "hideArtwork", R))
    S:Toggle("Skin button", Get(ref, "skin"), Set(ref, "skin", R), "Flat border and background like the action bars.")
    S:Toggle("Keybind text", Get(ref, "hotkey"), Set(ref, "hotkey", R))
    S:Slider("Keybind text size", 6, 24, 1, Get(ref, "hotkeySize"), Set(ref, "hotkeySize", R))

    S = L:Section("Zone Ability")
    S:Toggle("Hide artwork", Get(ref, "zoneHideArtwork"), Set(ref, "zoneHideArtwork", R))
    S:Toggle("Use the extra action keybind", Get(ref, "mirrorKeybind"), Set(ref, "mirrorKeybind", R),
        "Your extra action button key also casts the zone ability (while no extra action button is shown).")
    L:Text("Extra action button and zone ability live in the same Blizzard container and move together.")
end

function B.Vehicle(L)
    local ref = DBRef("vehicle")
    local function R() AB:RefreshSpecial("vehicle") end
    local S = L:Section("Vehicle Leave Button")
    S:Toggle("Enable", Get(ref, "enabled"), Set(ref, "enabled", R), "Shown while you can leave a vehicle, taxi or possess.")
    S:Slider("Size", 16, 64, 1, Get(ref, "size"), Set(ref, "size", R))
end

function B.BlizzBar(L, key)
    local ref = DBRef(key)
    local mo = function() return AB.db[key].mouseover end
    local function R() AB:RefreshSpecial(key) end
    local S = L:Section(AB.SPECIAL[key].label)
    S:Toggle("Manage position", Get(ref, "enabled"), Set(ref, "enabled", Reload),
        "Off: Blizzard's Edit Mode positions it again (reload).")
    S:Dropdown("Show", BLIZZ_VIS_ITEMS, Get(ref, "visibility"), Set(ref, "visibility", R))
    S:Slider("Scale", 0.5, 2, 0.05, Get(ref, "scale"), Set(ref, "scale", R))
    S:Slider("Opacity", 0.05, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", R))

    S = L:Section("Mouseover Fade")
    local fadeRows = {
        S:Slider("Faded opacity", 0, 1, 0.05, Get(mo, "fadeAlpha"), Set(mo, "fadeAlpha", R)),
        S:Slider("Fade in (seconds)", 0, 2, 0.05, Get(mo, "fadeIn"), Set(mo, "fadeIn", R)),
        S:Slider("Fade out (seconds)", 0, 2, 0.05, Get(mo, "fadeOut"), Set(mo, "fadeOut", R)),
        S:Slider("Fade out delay (seconds)", 0, 3, 0.1, Get(mo, "delay"), Set(mo, "delay", R)),
        S:Toggle("Fully visible in combat", Get(mo, "showInCombat"), Set(mo, "showInCombat", R)),
    }
    AddRefresh(L, function()
        for _, r in ipairs(fadeRows) do W:SetEnabled(r, ref().visibility == "mouseover") end
    end)
end

-------------------------------------------------------------------------------
-- General tab
-------------------------------------------------------------------------------
-- WoW Forever: shaman totem bar (Blizzard's call totem bar, Totem.lua)
function B.Totem(L)
    local ref = DBRef("totem")
    local mo = function() return AB.db.totem.mouseover end
    local function R() AB:RefreshSpecial("totem") end
    local S = L:Section("Totem Bar")
    local _, class = UnitClass("player")
    if not AB.db.totem or class ~= "SHAMAN" then
        S:Skip()
        L:Text("Shamans only.")
        return
    end
    S:Toggle("Manage totem bar", Get(ref, "enabled"), Set(ref, "enabled", Reload),
        "Places and styles Blizzard's totem bar (Call of the Elements, element slots with their totem lists, Totemic Recall). Off: Blizzard's bar is left untouched (reload).")
    S:Dropdown("Show", BLIZZ_VIS_ITEMS, Get(ref, "visibility"), Set(ref, "visibility", R),
        "Hidden: the bar is invisible, its key bindings keep working.")
    S:Slider("Button size", 16, 64, 1, Get(ref, "size"), Set(ref, "size", R))
    S:Slider("Spacing", 0, 20, 1, Get(ref, "spacing"), Set(ref, "spacing", R))
    S:Dropdown("Orientation", ORIENT_ITEMS, Get(ref, "orientation"), Set(ref, "orientation", R))
    S:Dropdown("Totem lists (vertical bar)", Items({ { "RIGHT", "Open to the right" }, { "LEFT", "Open to the left" } }),
        Get(ref, "flyoutSide"), Set(ref, "flyoutSide", R))
    S:Slider("Opacity", 0.05, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", R))

    S = L:Section("Look")
    S:Toggle("Skin buttons", Get(ref, "skin"), Set(ref, "skin", R), "Flat border and cropped icons like the action bars.")
    S:Toggle("Keybind text", Get(ref, "hotkey"), Set(ref, "hotkey", R))
    S:Slider("Keybind text size", 6, 24, 1, Get(ref, "hotkeySize"), Set(ref, "hotkeySize", R))
    S:Toggle("Cooldown numbers", Get(ref, "timer"), Set(ref, "timer", R))
    S:Slider("Cooldown number size", 6, 24, 1, Get(ref, "timerSize"), Set(ref, "timerSize", R))

    S = L:Section("Mouseover Fade")
    local fadeRows = {
        S:Slider("Faded opacity", 0, 1, 0.05, Get(mo, "fadeAlpha"), Set(mo, "fadeAlpha", R)),
        S:Slider("Fade in (seconds)", 0, 2, 0.05, Get(mo, "fadeIn"), Set(mo, "fadeIn", R)),
        S:Slider("Fade out (seconds)", 0, 2, 0.05, Get(mo, "fadeOut"), Set(mo, "fadeOut", R)),
        S:Slider("Fade out delay (seconds)", 0, 3, 0.1, Get(mo, "delay"), Set(mo, "delay", R)),
        S:Toggle("Fully visible in combat", Get(mo, "showInCombat"), Set(mo, "showInCombat", R)),
    }
    AddRefresh(L, function()
        for _, r in ipairs(fadeRows) do W:SetEnabled(r, ref().visibility == "mouseover") end
    end)
    L:Text("Changes to position, size and layout apply out of combat.")
end

-------------------------------------------------------------------------------
-- General tab
-------------------------------------------------------------------------------
local function BuildGeneral(content, width)
    local L = W:Layout(content, width)
    local g = GlobalRef()
    local function RG() AB:RefreshGlobal() end

    if not AB:IsEnabled() then
        L:Text("|cffff5555The Action Bars module is disabled.|r Use the power button next to \"Action Bars\" in the sidebar (reload).")
    end

    local S = L:Section("Tools")
    S:Button(nil, "Open Edit Mode", function() GUI:ToggleUnlocked() end, "primary")
    S:Button(nil, "Quick Keybind Mode", function() AB:ToggleQuickKeybind() end, nil,
        "Hover a button and press a key to bind it. Bar 9 / 10 bindings are listed under Key Bindings > AddOns as well.")

    S = L:Section("Behavior")
    S:Dropdown("Action button lock", LOCK_ITEMS, function() return AB:GetLockMode() end, function(v) AB:SetLockMode(v) end,
        "Locked buttons can only be dragged off the bar while the modifier is held.")
    S:Toggle("Cast on key down", function() return AB:GetCastOnKeyDown() end, function(v) AB:SetCastOnKeyDown(v) end,
        "Blizzard setting: abilities fire when the key is pressed instead of released.")
    S:Toggle("Link mouseover bars", Get(g, "linkMouseover"), Set(g, "linkMouseover", RG),
        "Hovering one faded bar shows every faded bar.")
    S:Toggle("Hide cast animations", Get(g, "hideCastAnim"), Set(g, "hideCastAnim", RG),
        "Hides Blizzard's cast / interrupt animations on the buttons.")

    S = L:Section("Text")
    S:Dropdown("Font", FontItems, Get(g, "font"), Set(g, "font", RG))
    S:Dropdown("Font outline", OUTLINE_ITEMS, Get(g, "fontOutline"), Set(g, "fontOutline", RG))
    S:Toggle("Abbreviate keybinds", Get(g, "abbreviateKeys"), Set(g, "abbreviateKeys", RG),
        "Short key names, e.g. \"S1\" for Shift-1 or \"WU\" for mouse wheel up.")

    S = L:Section("Button States")
    S:Toggle("Out of range coloring", Get(g, "rangeColoring"), Set(g, "rangeColoring", RG))
    S:Color("Out of range", CGet(g, "rangeColor"), CSet(g, "rangeColor", RG))
    S:Toggle("Usability coloring", Get(g, "usableColoring"), Set(g, "usableColoring", RG))
    S:Color("Not enough power", CGet(g, "manaColor"), CSet(g, "manaColor", RG))
    S:Color("Not usable", CGet(g, "unusableColor"), CSet(g, "unusableColor", RG))
    S:Color("Not learned", CGet(g, "notLearnedColor"), CSet(g, "notLearnedColor", RG))
    S:Toggle("Desaturate unusable", Get(g, "desaturateUnusable"), Set(g, "desaturateUnusable", RG))
    S:Skip()
    S:Toggle("Desaturate on cooldown", Get(g, "cooldownDesaturate"), Set(g, "cooldownDesaturate", RG),
        "Grey icons while on a real cooldown (not the global cooldown).")

    local function Feedback(title, sub)
        local ref = GlobalRef(sub)
        local s = L:Section(title)
        s:Dropdown("Color", FEEDBACK_COLORS, Get(ref, "mode"), Set(ref, "mode", RG))
        s:Color("Custom color", CGet(ref, "color"), CSet(ref, "color", RG))
        s:Slider("Opacity", 0, 1, 0.05, Get(ref, "alpha"), Set(ref, "alpha", RG))
    end
    Feedback("Pressed Highlight", "pushed")
    Feedback("Mouseover Highlight", "highlight")
    Feedback("Active / Toggled Highlight", "checked")

    local glow = GlobalRef("glow")
    S = L:Section("Proc Glow")
    S:Toggle("Show proc glow", Get(glow, "enabled"), Set(glow, "enabled", RG), "Glow on buttons whose spell procced.")
    S:Dropdown("Glow style", GLOW_STYLES, Get(glow, "style"), Set(glow, "style", RG))
    S:Dropdown("Glow color", GLOW_COLORS, Get(glow, "colorMode"), Set(glow, "colorMode", RG))
    S:Color("Custom glow color", CGet(glow, "color"), CSet(glow, "color", RG))
    return L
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

local function BarSubtabs(keys)
    local list = {}
    for _, key in ipairs(keys) do
        local info = AB:Info(key)
        if key == "MainBar" then
            list[#list + 1] = { key = key, label = info.short,
                build = Tab(key, B.Layout, B.Visibility, B.Style, B.Texts, B.Paging, B.Copy) }
        else
            list[#list + 1] = { key = key, label = info.short,
                build = Tab(key, B.Layout, B.Visibility, B.Style, B.Texts, B.Copy) }
        end
    end
    return list
end

-- Edit Mode panel tabs (registered by the module when the movers exist)
function AB:EditTabs(key)
    if key == "extra" then
        return { { key = "settings", label = "Settings", build = Tab(key, B.Extra) } }
    elseif key == "vehicle" then
        return { { key = "settings", label = "Settings", build = Tab(key, B.Vehicle) } }
    elseif key == "micro" or key == "bags" then
        return { { key = "settings", label = "Settings", build = Tab(key, B.BlizzBar) } }
    elseif key == "totem" then
        return { { key = "settings", label = "Settings", build = Tab(key, B.Totem) } }
    end
    local tabs = {
        { key = "layout",     label = "Layout",     build = Tab(key, B.Layout) },
        { key = "visibility", label = "Visibility", build = Tab(key, B.Visibility) },
        { key = "style",      label = "Style",      build = Tab(key, B.Style) },
        { key = "texts",      label = "Texts",      build = Tab(key, B.Texts) },
    }
    if key == "MainBar" then
        tabs[#tabs + 1] = { key = "paging", label = "Paging", build = Tab(key, B.Paging) }
    end
    tabs[#tabs + 1] = { key = "copy", label = "Copy", build = Tab(key, B.Copy) }
    return tabs
end

local SPECIAL_TABS = {
    { key = "extra",   label = "Extra Abilities", build = Tab("extra", B.Extra) },
    { key = "vehicle", label = "Vehicle Leave",   build = Tab("vehicle", B.Vehicle) },
    { key = "micro",   label = "Micro Menu",      build = Tab("micro", B.BlizzBar) },
    { key = "bags",    label = "Bag Bar",         build = Tab("bags", B.BlizzBar) },
}
-- WoW Forever: shaman totem bar
if AB.SPECIAL.totem then
    SPECIAL_TABS[#SPECIAL_TABS + 1] = { key = "totem", label = "Totem Bar", build = Tab("totem", B.Totem) }
end

GUI.Options:RegisterPage({
    key = "actionbars", label = "Action Bars", order = 20, group = "Modules",
    module = "ActionBars",
    desc = "Action bars 1-10, pet and stance bar, extra action, zone ability, vehicle leave, micro menu and bags.",
    keywords = "action bar button keybind hotkey macro paging stance pet extra zone ability vehicle micro menu bags mouseover fade cooldown range glow proc",
    tabs = {
        { key = "general",  label = "General",      build = BuildGeneral },
        { key = "bars1",    label = "Bars 1-5",     subtabs = BarSubtabs({ "MainBar", "Bar2", "Bar3", "Bar4", "Bar5" }) },
        { key = "bars2",    label = "Bars 6-10",    subtabs = BarSubtabs({ "Bar6", "Bar7", "Bar8", "Bar9", "Bar10" }) },
        { key = "petstance", label = "Pet & Stance", subtabs = BarSubtabs({ "PetBar", "StanceBar" }) },
        { key = "special",  label = "Special", subtabs = SPECIAL_TABS },
    },
})
