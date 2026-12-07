-------------------------------------------------------------------------------
-- GravityUI - Group Trackers options
-- Page tabs: General | Healer Mana (General | Layout | Texts | Bar) |
--            Battle Res (General | Texts) | Bloodlust (General | Texts)
-- The same section builders feed the Edit Mode panels of the three elements
-- (GT_HealerMana / GT_BattleRes / GT_Bloodlust), so both always edit the same
-- values. Getters resolve the profile tables lazily (profile switches /
-- section resets keep working); every setter applies live.
-------------------------------------------------------------------------------
local _, GUI = ...
local GT = GUI:GetModule("GroupTrackers")
if not GT then return end

local W = GUI.Widgets
local T = GUI.Theme

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local VISIBILITY = Items({ { "MPLUS_AND_RAID", "Mythic+ and raids" }, { "MPLUS", "Mythic+ only" }, { "RAID", "Raids only" },
                           { "ALWAYS", "Always" }, { "NEVER", "Never" } })
local GROWTH = Items({ { "DOWN", "Down" }, { "UP", "Up" } })
local ALIGN = Items({ { "LEFT", "Icon left" }, { "CENTER", "Icon left, names next to the mana" }, { "RIGHT", "Icon right" } })
local STYLE = Items({ { "STACKED", "Name above mana (two lines)" }, { "INLINE", "Name and mana in one line" } })
local ICON_MODE = Items({ { "spec", "Specialization (class until known)" }, { "class", "Class" }, { "none", "No icon" } })
local NAMES = Items({ { "always", "Always" }, { "raid", "Only in raids" }, { "never", "Never" } })
local MANA_COLOR = Items({ { "custom", "Custom color" }, { "power", "Mana color" }, { "accent", "Accent color" } })
local BAR_COLOR = Items({ { "power", "Mana color" }, { "accent", "Accent color" }, { "custom", "Custom color" } })
local STRATA = Items({ { "BACKGROUND", "Background" }, { "LOW", "Low" }, { "MEDIUM", "Medium" }, { "HIGH", "High" },
                       { "DIALOG", "Dialog" } })
local MODULE_OUTLINE = Items({ { "global", "Theme outline" }, { "", "None" }, { "OUTLINE", "Outline" },
                               { "THICKOUTLINE", "Thick outline" } })
local TEXT_OUTLINE = Items({ { "global", "Module outline" }, { "", "None" }, { "OUTLINE", "Outline" },
                             { "THICKOUTLINE", "Thick outline" } })

local function PointItems()
    local out = {}
    for _, p in ipairs(GUI.MOVER_POINTS) do out[#out + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end
    return out
end

local function ModuleFontItems()
    local out = { { value = "", text = "Theme font" } }
    for _, it in ipairs(W:MediaItems("font")) do out[#out + 1] = it end
    return out
end

local function TextFontItems()
    local out = { { value = "", text = "Module font" } }
    for _, it in ipairs(W:MediaItems("font")) do out[#out + 1] = it end
    return out
end

local function Textures()
    local out = { { value = "", text = "Theme statusbar" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local function Ref(...)
    local path = { ... }
    return function()
        local t = GUI.db.profile.grouptrackers
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end
local function R() GT:Refresh() end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k) return function(v) ref()[k] = v; R() end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k) return function(r, g, b, a) ref()[k] = { r, g, b, a }; R() end end
local function CSet3(ref, k) return function(r, g, b) ref()[k] = { r, g, b }; R() end end

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

local function Fonts(S, ref, minSize, maxSize, dep)
    S:DependAll(dep or function() return true end,
        S:Dropdown("Font", TextFontItems, Get(ref, "font"), Set(ref, "font"), "Module font = the font of General > Fonts."),
        S:Dropdown("Outline", TEXT_OUTLINE, Get(ref, "outline"), Set(ref, "outline")),
        S:Slider("Font size", minSize or 6, maxSize or 32, 1, Get(ref, "size"), Set(ref, "size")))
end

local function Position(S, ref, dep)
    S:DependAll(dep or function() return true end,
        S:Dropdown("Anchor", PointItems, Get(ref, "point"), Set(ref, "point")),
        S:Slider("Offset X", -60, 60, 1, Get(ref, "x"), Set(ref, "x")),
        S:Slider("Offset Y", -60, 60, 1, Get(ref, "y"), Set(ref, "y")))
end

-- condition: ref().show is on
local function Shown(ref) return function() return ref().show end end

local function Tab(...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L) end
        return L
    end
end

local B = {}
GT.OptionBuilders = B

-------------------------------------------------------------------------------
-- General
-------------------------------------------------------------------------------
function B.General(L)
    local r = Ref()
    local S = L:Section("Group Trackers")
    Note(S, "Healer mana, battle res charges and the Bloodlust lockout. Each tracker is its own Edit Mode element "
        .. "with its own switch. In Mythic+ and raid encounters the game hides most numbers from addons: these "
        .. "trackers hand the hidden values straight to the display, so the mana percent keeps updating; parts "
        .. "that would need Lua math (like the \"Drinking\" tag of other players) stay off while the data is hidden.")
    S:Toggle("Preview", function() return GT.preview end, function(v) GT:SetPreview(v) end,
        "Shows every enabled tracker with sample values while the options are open (Edit Mode always previews them).")
    S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end)
    S:Toggle("Healer Mana", Get(Ref("healerMana"), "enabled"), Set(Ref("healerMana"), "enabled"))
    if GT:PartSupported("battleRes") then
        S:Toggle("Battle Res", Get(Ref("battleRes"), "enabled"), Set(Ref("battleRes"), "enabled"))
    end
    if GT:PartSupported("bloodlust") then
        S:Toggle("Bloodlust", Get(Ref("bloodlust"), "enabled"), Set(Ref("bloodlust"), "enabled"))
    end

    S = L:Section("Fonts")
    Note(S, "Font of every tracker text. A text with its own font / outline overrides this.")
    S:Dropdown("Module font", ModuleFontItems, Get(r, "font"), Set(r, "font"), "Theme font = Global Settings > Theme.")
    S:Dropdown("Module outline", MODULE_OUTLINE, Get(r, "outline"), Set(r, "outline"),
        "Theme outline keeps the tracker texts outlined (they sit on icons).")
end

-------------------------------------------------------------------------------
-- Healer Mana
-------------------------------------------------------------------------------
function B.HMGeneral(L)
    local h = Ref("healerMana")
    local S = L:Section("Healer Mana")
    Note(S, "Icon, name and mana of every healer in your party or raid. Only shown while grouped.")
    S:Toggle("Enable", Get(h, "enabled"), Set(h, "enabled"))
    local function On() return h().enabled end
    S:DependAll(On,
        S:Toggle("Only if I am a healer", Get(h, "onlyIfHealer"), Set(h, "onlyIfHealer"), "Uses your current specialization."),
        S:Toggle("Include myself", Get(h, "includePlayer"), Set(h, "includePlayer"), "Lists you too while you play a healer."),
        S:Slider("Max healers shown", 1, 8, 1, Get(h, "maxHealers"), Set(h, "maxHealers")),
        S:Toggle("Show offline healers", Get(h, "showOffline"), Set(h, "showOffline"), "Shows \"Offline\" instead of an empty value."))

    S = L:Section("Show In")
    S:DependAll(On,
        S:Toggle("In dungeons", Get(h, "inDungeon"), Set(h, "inDungeon"), "5-player instances including Mythic+."),
        S:Toggle("In raids", Get(h, "inRaid"), Set(h, "inRaid"), "Every raid group (also outside instances)."),
        S:Toggle("Elsewhere", Get(h, "inWorld"), Set(h, "inWorld"), "Party groups in the open world, delves and scenarios."))

    S = L:Section("Drinking")
    S:Toggle("Show \"Drinking\"", Get(Ref("healerMana", "drinking"), "show"), Set(Ref("healerMana", "drinking"), "show"),
        "Tag behind the mana while a healer drinks (or has Innervate / Symbol of Hope).")
    S:DependsOn(S:Color("Drinking color", CGet(Ref("healerMana", "drinking"), "color"), CSet3(Ref("healerMana", "drinking"), "color")),
        Shown(Ref("healerMana", "drinking")))
    Note(S, "Read from the healer's buffs. While the game hides group buffs (Mythic+ keys, encounters) the tag cannot "
        .. "be detected and stays off; the mana value itself keeps updating.")
end

function B.HMLayout(L)
    local h = Ref("healerMana")
    local S = L:Section("Layout")
    S:Dropdown("Style", STYLE, Get(h, "style"), Set(h, "style"))
    S:Dropdown("Grow direction", GROWTH, Get(h, "growth"), Set(h, "growth"))
    S:Dropdown("Alignment", ALIGN, Get(h, "align"), Set(h, "align"))
    S:Slider("Frame width", 60, 400, 1, Get(h, "width"), Set(h, "width"), nil, W.PX)
    S:DependsOn(S:Slider("Name column width", 0, 300, 1, Get(h, "nameWidth"), Set(h, "nameWidth"),
        "One-line style: fixed width of the names, the mana follows right behind. 0 = mana at the right edge.", W.PX),
        function() return h().style == "INLINE" end)
    S:Slider("Frame spacing", 0, 40, 1, Get(h, "spacing"), Set(h, "spacing"), "Gap between the healer rows.", W.PX)
    S:Dropdown("Frame strata", STRATA, Get(h, "strata"), Set(h, "strata"), W.TIP_STRATA)

    local i = Ref("healerMana", "icon")
    S = L:Section("Icon")
    S:Dropdown("Icon", ICON_MODE, Get(i, "mode"), Set(i, "mode"),
        "Specialization icons of other players are read with an inspect out of combat.")
    local function HasIcon() return i().mode ~= "none" end
    S:DependAll(HasIcon,
        S:Slider("Icon size", 8, 64, 1, Get(i, "size"), Set(i, "size"), nil, W.PX),
        S:Slider("Zoom", 0, 0.3, 0.01, Get(i, "zoom"), Set(i, "zoom"), "Crops the icon border.", W.PCT),
        S:Slider("Border size", 0, 4, 1, Get(i, "border"), Set(i, "border"), "Physical pixels, 0 = no border.", W.PX))
    S:DependsOn(S:Color("Border color", CGet(i, "borderColor"), CSet(i, "borderColor"), true),
        function() return HasIcon() and (i().border or 0) > 0 end)
end

function B.HMTexts(L)
    local n = Ref("healerMana", "name")
    local S = L:Section("Name")
    local function NameOn() return n().show ~= "never" end
    S:Dropdown("Show names", NAMES, Get(n, "show"), Set(n, "show"))
    S:DependsOn(S:Toggle("Class color", Get(n, "classColor"), Set(n, "classColor"), "Uses the class colors of Global Settings > Colors."),
        NameOn)
    S:DependsOn(S:Color("Name color", CGet(n, "color"), CSet3(n, "color")),
        function() return NameOn() and not n().classColor end)
    Fonts(S, n, nil, nil, NameOn)

    local m = Ref("healerMana", "mana")
    S = L:Section("Mana")
    S:Dropdown("Color mode", MANA_COLOR, Get(m, "colorMode"), Set(m, "colorMode"),
        "Mana color = Global Settings > Colors > Power colors.")
    S:DependsOn(S:Color("Custom color", CGet(m, "color"), CSet3(m, "color")),
        function() return m().colorMode == "custom" end)
    S:Color("Offline color", CGet(Ref("healerMana"), "offlineColor"), CSet3(Ref("healerMana"), "offlineColor"))
    Fonts(S, m, 6, 40)
end

function B.HMBar(L)
    local b = Ref("healerMana", "bar")
    local S = L:Section("Mana Bar")
    S:Toggle("Show bar", Get(b, "show"), Set(b, "show"), "A thin mana bar below the texts.")
    S:DependAll(Shown(b),
        S:Slider("Height", 1, 20, 1, Get(b, "height"), Set(b, "height"), nil, W.PX),
        S:Dropdown("Texture", Textures, Get(b, "texture"), Set(b, "texture")),
        S:Dropdown("Color mode", BAR_COLOR, Get(b, "colorMode"), Set(b, "colorMode")))
    S:DependsOn(S:Color("Custom color", CGet(b, "color"), CSet(b, "color"), true),
        function() return b().show and b().colorMode == "custom" end)
    S:DependsOn(S:Color("Background", CGet(b, "bgColor"), CSet(b, "bgColor"), true), Shown(b))
end

-------------------------------------------------------------------------------
-- Battle Res / Bloodlust
-------------------------------------------------------------------------------
local function IconSection(L, key, title, note)
    local r = Ref(key)
    local S = L:Section(title)
    Note(S, note)
    S:Toggle("Enable", Get(r, "enabled"), Set(r, "enabled"))
    local br = Ref(key, "border")
    S:DependAll(function() return r().enabled end,
        S:Dropdown("Visibility", VISIBILITY, Get(r, "visibility"), Set(r, "visibility")),
        S:Slider("Icon size", 12, 128, 1, Get(r, "size"), Set(r, "size"), nil, W.PX),
        S:Slider("Zoom", 0, 0.3, 0.01, Get(r, "zoom"), Set(r, "zoom"), "Crops the icon border.", W.PCT),
        S:Toggle("Cooldown swipe", Get(r, "swipe"), Set(r, "swipe")),
        S:Slider("Border size", 0, 4, 1, Get(br, "size"), Set(br, "size"), "Physical pixels, 0 = no border.", W.PX))
    S:DependsOn(S:Color("Border color", CGet(br, "color"), CSet(br, "color"), true),
        function() return r().enabled and (br().size or 0) > 0 end)
    S:DependsOn(S:Dropdown("Frame strata", STRATA, Get(r, "strata"), Set(r, "strata"), W.TIP_STRATA),
        function() return r().enabled end)
    return S, r
end

function B.BRGeneral(L)
    local S, r = IconSection(L, "battleRes", "Battle Res",
        "Remaining battle resurrection charges of the group and the time until the next charge (Mythic+ and raid encounters).")
    S:DependsOn(S:Toggle("Desaturate at 0 charges", Get(r, "desaturateEmpty"), Set(r, "desaturateEmpty")),
        function() return r().enabled end)
end

function B.BRTexts(L)
    local t = Ref("battleRes", "timer")
    local S = L:Section("Timer")
    S:Toggle("Show timer", Get(t, "show"), Set(t, "show"), "Time until the next charge.")
    S:DependsOn(S:Color("Timer color", CGet(t, "color"), CSet(t, "color"), true), Shown(t))
    Fonts(S, t, 6, 32, Shown(t))
    Position(S, t, Shown(t))

    local c = Ref("battleRes", "count")
    S = L:Section("Charges")
    S:Toggle("Show charges", Get(c, "show"), Set(c, "show"))
    S:DependAll(Shown(c),
        S:Color("Charge color", CGet(c, "color"), CSet(c, "color"), true),
        S:Color("Color at 0 charges", CGet(c, "emptyColor"), CSet(c, "emptyColor"), true))
    Fonts(S, c, 6, 32, Shown(c))
    Position(S, c, Shown(c))
    Note(S, "While the game hides the charge numbers the count is still shown, only the 0-charge color and "
        .. "desaturation need readable numbers.")
end

function B.BLGeneral(L)
    local S, r = IconSection(L, "bloodlust", "Bloodlust",
        "Your Sated / Exhaustion / Temporal Displacement lockout. Shown while the lockout runs.")
    S:DependAll(function() return r().enabled end,
        S:Toggle("Show the lust buff", Get(r, "showBuff"), Set(r, "showBuff"),
            "The running Bloodlust / Heroism / Time Warp buff (40 s) sits on top of the lockout."),
        S:Toggle("Show while ready", Get(r, "showReady"), Set(r, "showReady"),
            "Shows the lust icon without a timer while no lockout is running."))
end

function B.BLTexts(L)
    local t = Ref("bloodlust", "timer")
    local S = L:Section("Timer")
    S:Toggle("Show timer", Get(t, "show"), Set(t, "show"))
    S:DependAll(Shown(t),
        S:Color("Lockout color", CGet(t, "color"), CSet(t, "color"), true),
        S:Color("Buff color", CGet(Ref("bloodlust"), "buffColor"), CSet(Ref("bloodlust"), "buffColor"), true,
            "Timer color of the running lust buff."))
    Fonts(S, t, 6, 32, Shown(t))
    Position(S, t, Shown(t))
end

-------------------------------------------------------------------------------
-- Edit Mode panels ("Position" is added by the panel)
-------------------------------------------------------------------------------
-- WoW Forever: no battle res / bloodlust trackers (their settings are kept)
for key, names in pairs({ battleRes = { "BRGeneral", "BRTexts" }, bloodlust = { "BLGeneral", "BLTexts" } }) do
    if not GT:PartSupported(key) then
        for _, n in ipairs(names) do
            B[n] = function(L) L:Text("|cff888888" .. GUI.UNSUPPORTED_TEXT .. ".|r") end
        end
    end
end

local EDIT = {
    healerMana = function()
        return {
            { key = "general", label = "General", build = Tab(B.HMGeneral) },
            { key = "layout", label = "Layout", build = Tab(B.HMLayout) },
            { key = "texts", label = "Texts", build = Tab(B.HMTexts) },
            { key = "bar", label = "Bar", build = Tab(B.HMBar) },
        }
    end,
    battleRes = function()
        return {
            { key = "general", label = "General", build = Tab(B.BRGeneral) },
            { key = "texts", label = "Texts", build = Tab(B.BRTexts) },
        }
    end,
    bloodlust = function()
        return {
            { key = "general", label = "General", build = Tab(B.BLGeneral) },
            { key = "texts", label = "Texts", build = Tab(B.BLTexts) },
        }
    end,
}

function GT:EditTabsFor(kind)
    local fn = EDIT[kind]
    return fn and fn() or nil
end

for kind, mover in pairs({ healerMana = "GT_HealerMana", battleRes = "GT_BattleRes", bloodlust = "GT_Bloodlust" }) do
    if GUI:GetMover(mover) then GUI:SetMoverSettings(mover, GT:EditTabsFor(kind)) end
end

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
GUI.Options:RegisterPage({
    key = "grouptrackers", label = "Group Trackers", order = 46, group = "Modules",
    module = "GroupTrackers",
    desc = "Healer mana, battle res charges and the Bloodlust / Sated lockout for dungeons and raids.",
    keywords = "healer mana tracker drinking battle res brez combat resurrection rebirth charges bloodlust heroism "
        .. "time warp sated exhaustion lust lockout mythic raid",
    tabs = {
        { key = "general", label = "General", build = Tab(B.General) },
        { key = "healermana", label = "Healer Mana", subtabs = {
            { key = "general", label = "General", build = Tab(B.HMGeneral) },
            { key = "layout", label = "Layout", build = Tab(B.HMLayout) },
            { key = "texts", label = "Texts", build = Tab(B.HMTexts) },
            { key = "bar", label = "Bar", build = Tab(B.HMBar) },
        } },
        { key = "battleres", label = "Battle Res", subtabs = {
            { key = "general", label = "General", build = Tab(B.BRGeneral) },
            { key = "texts", label = "Texts", build = Tab(B.BRTexts) },
        } },
        { key = "bloodlust", label = "Bloodlust", subtabs = {
            { key = "general", label = "General", build = Tab(B.BLGeneral) },
            { key = "texts", label = "Texts", build = Tab(B.BLTexts) },
        } },
    },
})
