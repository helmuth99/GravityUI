-------------------------------------------------------------------------------
-- GravityUI - Nameplates options
-- Tabs: General (Style | Highlights | Icons) | Enemy (NPCs | Players) |
-- Friendly (NPCs | Players | Personal) | Castbar (Bar | Colors | Texts) |
-- Auras (Debuffs | Buffs | Crowd Control | Texts) |
-- Colors & Threat (Health Colors | Threat) | Advanced
-- Getters resolve the profile tables lazily, so cached pages keep working
-- after profile switches and section resets. Every setter applies live.
-------------------------------------------------------------------------------
local _, GUI = ...
local NP = GUI:GetModule("Nameplates")
if not NP or NP.optionsBroken then return end
NP.optionsBroken = true

local W = GUI.Widgets
local T = GUI.Theme

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local HEALTH_COLOR = Items({ { "reaction", "Reaction color" }, { "class", "Class color (players)" }, { "custom", "Custom color" } })
local TEXT_COLOR = Items({ { "white", "White" }, { "class", "Class / reaction" }, { "reaction", "Reaction" }, { "custom", "Custom" } })
local NAME_POS = Items({ { "TOP", "Above the bar" }, { "TOPLEFT", "Above, left" }, { "TOPRIGHT", "Above, right" },
                         { "LEFT", "Inside, left" }, { "CENTER", "Inside, center" }, { "RIGHT", "Inside, right" },
                         { "BOTTOM", "Below the bar" } })
local INSIDE_POS = Items({ { "LEFT", "Left" }, { "CENTER", "Center" }, { "RIGHT", "Right" } })
-- where the remaining time / stack count sits on an aura icon
local ICON_TEXT_POS = Items({ { "TOPLEFT", "Top left" }, { "TOP", "Top" }, { "TOPRIGHT", "Top right" },
                              { "LEFT", "Left" }, { "CENTER", "Center" }, { "RIGHT", "Right" },
                              { "BOTTOMLEFT", "Bottom left" }, { "BOTTOM", "Bottom" }, { "BOTTOMRIGHT", "Bottom right" } })
local ICON_TEXT_DEF = { duration = { "CENTER", 0 }, stacks = { "BOTTOMRIGHT", 1 } }
-- position + offsets of an icon text (older tracking groups have no point yet:
-- they show the default and get all three fields on the first change)
local function IconTextPosition(S, ref, kind, dep, after)
    local def = ICON_TEXT_DEF[kind]
    local function Fill(c)
        if not c.point then c.point, c.x, c.y = def[1], def[2], 0 end
        return c
    end
    local function G(k) return function()
        local c = ref()
        if not c.point then return ({ point = def[1], x = def[2], y = 0 })[k] end
        return c[k]
    end end
    local function St(k) return function(v) Fill(ref())[k] = v; after() end end
    S:DependAll(dep,
        S:Dropdown("Position", ICON_TEXT_POS, G("point"), St("point"), "Where the text sits on the icon."),
        S:Slider("Offset X", -20, 20, 1, G("x"), St("x")),
        S:Slider("Offset Y", -20, 20, 1, G("y"), St("y")))
end
local TARGET_POS = Items({ { "BELOW", "Below the castbar" }, { "LEFT", "Inside, left" }, { "CENTER", "Inside, center" }, { "RIGHT", "Inside, right" } })
local SIDES = Items({ { "LEFT", "Left of the bar" }, { "RIGHT", "Right of the bar" }, { "TOP", "Above the bar" },
                      { "TOPLEFT", "Top left corner" }, { "TOPRIGHT", "Top right corner" }, { "BOTTOM", "Below the bar" },
                      { "CENTER", "Center of the bar" } })
local LEFT_RIGHT = Items({ { "LEFT", "Left" }, { "RIGHT", "Right" } })
local ROW_ANCHOR = Items({ { "TOP", "Above the plate" }, { "BOTTOM", "Below the plate" }, { "LEFT", "Left of the bar" }, { "RIGHT", "Right of the bar" } })
local ROW_GROWTH = Items({ { "CENTER", "Centered" }, { "RIGHT", "To the right" }, { "LEFT", "To the left" } })
local DEBUFF_FILTER = Items({ { "blizzard", "My important debuffs (Blizzard list)" }, { "mine", "All my debuffs" }, { "all", "All debuffs" } })
local BUFF_FILTER = Items({ { "important", "Important + dispellable" }, { "dispellable", "Dispellable / stealable only" }, { "all", "All buffs" } })
local THREAT_WHERE = Items({ { "instances", "Dungeons, raids and scenarios" }, { "group", "In a group or with a pet" }, { "always", "Always" } })
local THREAT_ROLE = Items({ { "auto", "Automatic (specialization)" }, { "tank", "Always tank colors" }, { "dps", "Always damage colors" } })
local ENEMY_VIS = Items({ { "always", "Always" }, { "combat", "Only in combat" } })
local FRIEND_VIS = Items({ { "always", "Always" }, { "ooc", "Hide in combat" }, { "hidden", "Hidden" } })
local KEEP = Items({ { "keep", "Don't change" }, { "show", "Show" }, { "hide", "Hide" } })
local OUTLINE_ITEMS = Items({ { "", "None" }, { "OUTLINE", "Outline" }, { "THICKOUTLINE", "Thick outline" } })
local BORDER_STYLE = Items({ { "pixel", "Pixel lines" }, { "texture", "Border texture" } })
local CP_POS = Items({ { "BOTTOM", "Below the bar" }, { "TOP", "Above the bar" } })

local function BorderItems()
    local out = { { value = "", text = "None" } }
    for _, it in ipairs(W:MediaItems("border")) do out[#out + 1] = it end
    return out
end

local function OverlayItems()
    local out = { { value = "", text = "Flat color" }, { value = "stripes", text = "Stripes" },
                  { value = "stripesMedium", text = "Stripes (medium)" }, { value = "stripesWide", text = "Stripes (wide)" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

local function FontItems()
    local out = { { value = "", text = "Theme font" } }
    for _, it in ipairs(W:MediaItems("font")) do out[#out + 1] = it end
    return out
end

local function StatusbarItems(label)
    local out = { { value = "", text = label or "Theme statusbar" } }
    for _, it in ipairs(W:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local function DBRef(...)
    local path = { ... }
    return function()
        local t = NP.db
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end
local function TypeRef(ptype, sub)
    return function()
        local d = NP:TypeDB(ptype)
        if sub then return d[sub] end
        return d
    end
end
local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k, after) return function(v) ref()[k] = v; if after then after() end end end
local function CGet(ref, k) return function() local c = ref()[k] or { 1, 1, 1 } return c[1], c[2], c[3], c[4] end end
local function CSet(ref, k, after) return function(r, g, b, a) ref()[k] = { r, g, b, a }; if after then after() end end end
-- dependency conditions for S:DependsOn
local function Is(ref, k) return function() return ref()[k] and true or false end end
local function Eq(ref, k, v) return function() return ref()[k] == v end end
local function Both(a, b) return function() return a() and b() end end

local function R() NP:Refresh() end
local function RA() NP:QueueAuraRebuild(); NP:Refresh() end
local function RC() NP:ApplyCVars() end
local function RColors() NP:RefreshStates(true) end
local function RExec() NP:RebuildExecuteCurve(); NP:Refresh() end
local function RS() NP:ApplySize() end

-- clickable area: 0 = automatic
local AutoPx = W.AUTO_PX

-- nameplateMaxDistance: the client caps it (Retail 60 yd, WoW Forever 45 yd)
local MAX_DIST = GUI.isForever and 45 or 60
local function ClampDist(v)
    v = tonumber(v) or MAX_DIST
    if v > MAX_DIST then return MAX_DIST end
    if v < 20 then return 20 end
    return v
end

-- texture overlay over the health bar (target / focus)
local function OverlayControls(S, ov)
    S:Toggle("Texture overlay", Get(ov, "enabled"), Set(ov, "enabled", R))
    S:DependAll(Is(ov, "enabled"),
        S:Dropdown("Overlay texture", OverlayItems, Get(ov, "texture"), Set(ov, "texture", R)),
        S:Color("Overlay color", CGet(ov, "color"), CSet(ov, "color", R)),
        S:Slider("Overlay opacity", 0.05, 1, 0.05, Get(ov, "alpha"), Set(ov, "alpha", R), nil, W.PCT))
end

-- (the shared "module disabled" banner is added by the options frame)
local function Tab(...)
    local parts = { ... }
    return function(content, width)
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L) end
        return L
    end
end

-- nameplate test mode (TestMode.lua): sample auras and casts on the visible plates
local function TestSection(L)
    local S = L:Section("Preview")
    S:Toggle("Preview", function() return NP.Test and NP.Test.active or false end,
        function(v) if NP.Test then NP.Test:SetActive(v) end end,
        "Sample auras (every row and tracking group, with stacks, durations and swipe) and a looping sample cast "
        .. "(normal, uninterruptible, channel, interrupted) on every visible nameplate - to see placement, size and "
        .. "colors while you change settings. Out of combat; also " .. GUI.slash .. " nptest.")
    S:Skip()
end

-- text config section: show / position / font / outline / size / color / offsets / width
-- cond (optional): the whole section only matters while cond() is true;
-- extra(S, shown) adds more controls (shown = the section's own condition)
local function TextSection(L, title, ref, positions, after, extra, cond)
    local S = L:Section(title)
    cond = cond or function() return true end
    local shown = Both(cond, Is(ref, "show"))
    S:DependsOn(S:Toggle("Show", Get(ref, "show"), Set(ref, "show", after)), cond)
    if positions then
        S:DependsOn(S:Dropdown("Position", positions, Get(ref, "position"), Set(ref, "position", after)), shown)
    else
        S:Skip()
    end
    S:DependAll(shown,
        S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font", after),
            "\"Global font\" uses the nameplate font from General > Style."),
        S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline", after)),
        S:Slider("Font size", 6, 24, 1, Get(ref, "size"), Set(ref, "size", after)),
        S:Dropdown("Color", TEXT_COLOR, Get(ref, "color"), Set(ref, "color", after)))
    S:DependsOn(S:Color("Custom color", CGet(ref, "customColor"), CSet(ref, "customColor", after)),
        Both(shown, Eq(ref, "color", "custom")))
    S:DependAll(shown,
        S:Slider("Width", 20, 200, 5, Get(ref, "widthPct"), Set(ref, "widthPct", after),
            "Maximum text width in percent of the bar width. Longer texts end with \"...\". Secret names (restricted content) are cut the same way.",
            "%d%%"),
        S:Slider("Offset X", -60, 60, 1, Get(ref, "x"), Set(ref, "x", after)),
        S:Slider("Offset Y", -40, 40, 1, Get(ref, "y"), Set(ref, "y", after)))
    if extra then extra(S, shown) end
    return S
end

-------------------------------------------------------------------------------
-- General
-------------------------------------------------------------------------------
local G = {}

function G.Look(L)
    local db = DBRef()
    local br, ab = DBRef("border"), DBRef("absorbs")
    local S = L:Section("Bar Style")
    S:Dropdown("Bar texture", function() return StatusbarItems() end, Get(db, "texture"), Set(db, "texture", R))
    S:Toggle("Smooth health changes", Get(db, "smooth"), Set(db, "smooth", R))
    S:Color("Background color", CGet(db, "bgColor"), CSet(db, "bgColor", R))
    S:Slider("Background opacity", 0, 1, 0.05, Get(db, "bgAlpha"), Set(db, "bgAlpha", R), nil, W.PCT)
    -- pixel lines: only without a border texture
    S:DependsOn(S:Slider("Border size", 0, 4, 1, Get(br, "size"), Set(br, "size", R),
        "Pixel lines in physical pixels (0 = none). Not used with a border texture.", W.PX),
        function() local b = br() return b.style ~= "texture" or b.texture == "" end)
    -- aura icons take border color / fonts only when they are created: rebuild
    S:Color("Border color", CGet(br, "color"), CSet(br, "color", RA))
    S:Dropdown("Border style", BORDER_STYLE, Get(br, "style"), Set(br, "style", R),
        "Pixel lines stay razor-sharp at any scale. A border texture draws a LibSharedMedia border around the bars.")
    S:DependsOn(S:Dropdown("Border texture", function() return BorderItems() end, Get(br, "texture"), Set(br, "texture", R)),
        Eq(br, "style", "texture"))
    S:DependsOn(S:Slider("Border texture size", 4, 32, 1, Get(br, "edgeSize"), Set(br, "edgeSize", R)),
        function() local b = br() return b.style == "texture" and b.texture ~= "" end)
    S:Toggle("Soft shadow behind the bars", Get(br, "shadow"), Set(br, "shadow", R))
    S:Slider("Plate offset Y", -40, 40, 1, Get(db, "offsetY"), Set(db, "offsetY", R),
        "Moves every plate up or down relative to the unit.")

    -- shared builder (Core\Absorbs.lua): same options as Party & Raid / Unit Frames;
    -- nameplates draw the shield (+ overshield) and heal absorbs
    GUI.Absorbs.BuildOptions(L, ab, R, { shieldMode = true })

    S = L:Section("Font")
    S:Dropdown("Nameplate font", FontItems, Get(db, "font"), Set(db, "font", RA),
        "Used by every nameplate text unless a text picks its own font.")
    S:Dropdown("Font outline", OUTLINE_ITEMS, Get(db, "fontOutline"), Set(db, "fontOutline", RA))

    local a = DBRef("alpha")
    S = L:Section("Opacity")
    S:Slider("Non-target opacity", 0.1, 1, 0.05, Get(a, "nonTarget"), Set(a, "nonTarget", R),
        "Opacity of the other plates while you have a target. 100% = off. Your target and the personal resource display always stay at full opacity.",
        W.PCT)
    local fading = function() return a().nonTarget < 1 end
    S:DependAll(fading,
        S:Toggle("Keep your focus at full opacity", Get(a, "keepFocus"), Set(a, "keepFocus", R),
            "Your focus is not faded while you have a target."),
        S:Toggle("Casting plates at full opacity", Get(a, "casting"), Set(a, "casting", R),
            "Casting plates are not faded while you have a target."))
    S:Slider("Out-of-combat opacity", 0.1, 1, 0.05, Get(a, "ooc"), Set(a, "ooc", R),
        "Enemy NPCs that are not fighting anyone. 100% = off. Your target is never faded.", W.PCT)
    local rg = DBRef("alpha", "range")
    S:Skip()
    S:Toggle("Fade enemies out of range", Get(rg, "enabled"), Set(rg, "enabled", R),
        "Checks the range of one of your spells (class default or your own choice below).")
    S:DependAll(Is(rg, "enabled"),
        S:Slider("Out-of-range opacity", 0.1, 1, 0.05, Get(rg, "alpha"), Set(rg, "alpha", R), nil, W.PCT),
        S:Edit("Range check spell ID", function() return tostring(NP.db.alpha.range.spell or 0) end, function(v)
            NP.db.alpha.range.spell = tonumber(tostring(v or ""):match("%d+") or "0") or 0
            R()
        end, false, "Any spell of yours that targets enemies; its range decides the fade. 0 = class default."))
    L:Text("Plates are part of the 3D world: they move with their units, so they have no Edit Mode position. "
        .. "Size, spacing and the clickable area live on the Advanced tab.")
end

function G.Highlights(L)
    local tg, fo, mo = DBRef("highlight", "target"), DBRef("highlight", "focus"), DBRef("highlight", "mouseover")
    local S = L:Section("Target")
    S:Slider("Target scale", 0.8, 1.6, 0.05, Get(tg, "scale"), Set(tg, "scale", R), nil, W.PCT)
    S:Skip()
    S:Toggle("Colored border", Get(tg, "border"), Set(tg, "border", R))
    S:DependAll(Is(tg, "border"),
        S:Color("Border color", CGet(tg, "borderColor"), CSet(tg, "borderColor", R)),
        S:Slider("Border size", 1, 4, 1, Get(tg, "borderSize"), Set(tg, "borderSize", R), nil, W.PX))
    S:Skip()
    S:Toggle("Glow", Get(tg, "glow"), Set(tg, "glow", R))
    S:DependAll(Is(tg, "glow"),
        S:Color("Glow color", CGet(tg, "glowColor"), CSet(tg, "glowColor", R)),
        S:Slider("Glow opacity", 0.1, 1, 0.05, Get(tg, "glowAlpha"), Set(tg, "glowAlpha", R), nil, W.PCT))
    S:Skip()
    S:Toggle("Arrows beside the target", Get(tg, "arrows"), Set(tg, "arrows", R))
    S:DependAll(Is(tg, "arrows"),
        S:Color("Arrow color", CGet(tg, "arrowColor"), CSet(tg, "arrowColor", R)),
        S:Slider("Arrow size", 8, 32, 1, Get(tg, "arrowSize"), Set(tg, "arrowSize", R)))
    S:Skip()
    S:Toggle("Brighten the bar", Get(tg, "wash"), Set(tg, "wash", R))
    S:DependAll(Is(tg, "wash"),
        S:Color("Brighten color", CGet(tg, "washColor"), CSet(tg, "washColor", R)),
        S:Slider("Brighten strength", 0.02, 0.5, 0.01, Get(tg, "washAlpha"), Set(tg, "washAlpha", R), nil, W.PCT))
    S:Skip()
    OverlayControls(S, DBRef("highlight", "target", "overlay"))

    S = L:Section("Focus")
    S:Toggle("Colored border", Get(fo, "border"), Set(fo, "border", R))
    S:DependsOn(S:Color("Border color", CGet(fo, "borderColor"), CSet(fo, "borderColor", R)), Is(fo, "border"))
    S:Toggle("Glow", Get(fo, "glow"), Set(fo, "glow", R))
    S:DependAll(Is(fo, "glow"),
        S:Color("Glow color", CGet(fo, "glowColor"), CSet(fo, "glowColor", R)),
        S:Slider("Glow opacity", 0.1, 1, 0.05, Get(fo, "glowAlpha"), Set(fo, "glowAlpha", R), nil, W.PCT))
    S:Skip()
    OverlayControls(S, DBRef("highlight", "focus", "overlay"))
    L:Text("Focus health color: Colors & Threat > Health Colors. Target effects win over focus effects.")

    S = L:Section("Mouseover")
    S:Toggle("Highlight the hovered plate", Get(mo, "enabled"), Set(mo, "enabled", R))
    S:DependAll(Is(mo, "enabled"),
        S:Color("Highlight color", CGet(mo, "color"), CSet(mo, "color", R)),
        S:Slider("Highlight strength", 0.02, 0.5, 0.01, Get(mo, "alpha"), Set(mo, "alpha", R), nil, W.PCT),
        S:Dropdown("Highlight texture", OverlayItems, Get(mo, "texture"), Set(mo, "texture", R)))
end

function G.ClassPower(L)
    local ref = DBRef("classPower")
    local S = L:Section("Class Resource on the Target")
    S:Toggle("Show class resource", Get(ref, "enabled"), Set(ref, "enabled", R),
        "Your combo points, holy power, chi, soul shards, arcane charges or essence on the target plate - only on enemies you can attack.")
    S:DependAll(Is(ref, "enabled"),
        S:Dropdown("Position", CP_POS, Get(ref, "position"), Set(ref, "position", R)),
        S:Slider("Height", 2, 16, 1, Get(ref, "height"), Set(ref, "height", R)),
        S:Slider("Spacing", 0, 8, 1, Get(ref, "spacing"), Set(ref, "spacing", R)),
        S:Slider("Distance from the bar", -20, 30, 1, Get(ref, "offset"), Set(ref, "offset", R)))
    L:Text("Colors: Global Settings > Colors > Class Resources.")
end

function G.Icons(L)
    local function IconSection(title, key, tip)
        local ref = DBRef("icons", key)
        local S = L:Section(title)
        S:Toggle("Show", Get(ref, "enabled"), Set(ref, "enabled", R), tip)
        local on = Is(ref, "enabled")
        S:DependAll(on,
            S:Slider("Size", 8, 40, 1, Get(ref, "size"), Set(ref, "size", R)),
            S:Dropdown("Position", SIDES, Get(ref, "point"), Set(ref, "point", R)))
        S:Skip()
        S:DependAll(on,
            S:Slider("Offset X", -150, 150, 1, Get(ref, "x"), Set(ref, "x", R)),
            S:Slider("Offset Y", -150, 150, 1, Get(ref, "y"), Set(ref, "y", R)))
    end
    IconSection("Raid Marker", "raidMarker")
    IconSection("Elite / Rare Indicator", "classification", "Gold dragon for elites and bosses, silver for rare elites.")
    IconSection("Quest Indicator", "quest", "Units you still need for a quest objective (open world only).")
    L:Text("Each plate type can turn its icons off (Enemy / Friendly tabs).")
end

-------------------------------------------------------------------------------
-- Plate types
-------------------------------------------------------------------------------
local function TypePage(ptype)
    return function(L)
        local ref = TypeRef(ptype)
        local enemy = ptype == "enemyNPC" or ptype == "enemyPlayer"
        local S = L:Section(NP.TYPE_LABEL[ptype])
        S:Toggle("Show GravityUI plates", Get(ref, "show"), Set(ref, "show", R),
            "Off hides these plates (Blizzard's own plates stay replaced). Whether the game shows plates of this kind at all is set on the Advanced tab.")
        local shown = Is(ref, "show")
        -- "Name only" hides the health bar (and with it castbar, icons, auras, health and level text)
        local bar = function() local t = ref() return t.show and not t.nameOnly end
        if ptype == "friendlyPlayer" or ptype == "friendlyNPC" then
            S:DependsOn(S:Toggle("Name only", Get(ref, "nameOnly"), Set(ref, "nameOnly", R), "Only the name, no health bar."), shown)
        else
            S:Skip()
        end
        S:DependsOn(S:Slider("Bar width", 40, 300, 1, Get(ref, "width"), Set(ref, "width", R),
            "Also the width the texts are measured against."), shown)
        S:DependsOn(S:Slider("Bar height", 2, 40, 1, Get(ref, "height"), Set(ref, "height", R)), bar)
        S:DependsOn(S:Slider("Scale", 0.5, 2, 0.05, Get(ref, "scale"), Set(ref, "scale", R), nil, W.PCT), shown)
        if ptype == "enemyNPC" then
            S:DependsOn(S:Slider("Scale of minor enemies", 0.4, 1.2, 0.05, Get(ref, "minorScale"), Set(ref, "minorScale", R),
                "Trivial / minor mobs (critters, adds marked as minor).", W.PCT), shown)
        else
            S:Skip()
        end
        S:DependsOn(S:Dropdown("Health color", HEALTH_COLOR, Get(ref, "healthColor"), Set(ref, "healthColor", RColors)), bar)
        S:DependsOn(S:Color("Custom health color", CGet(ref, "customColor"), CSet(ref, "customColor", RColors)),
            Both(bar, Eq(ref, "healthColor", "custom")))
        if ptype == "enemyNPC" then
            S:DependAll(bar,
                S:Toggle("Mob type colors", Get(ref, "mobColors"), Set(ref, "mobColors", RColors),
                    "Bosses, mini-bosses and casters get their own colors (Colors & Threat)."),
                S:Toggle("Threat colors", Get(ref, "threat"), Set(ref, "threat", RColors),
                    "Colors from Colors & Threat > Threat."))
        end
        if ptype ~= "personal" then
            S:DependAll(bar,
                S:Toggle("Castbar", Get(ref, "castbar"), Set(ref, "castbar", R)),
                S:Toggle("Icons (raid marker, elite, quest)", Get(ref, "icons"), Set(ref, "icons", R)))
        else
            local pw = TypeRef(ptype, "power")
            S:DependsOn(S:Toggle("Power bar", Get(pw, "show"), Set(pw, "show", R)), shown)
            S:DependsOn(S:Slider("Power bar height", 2, 20, 1, Get(pw, "height"), Set(pw, "height", R)), Both(shown, Is(pw, "show")))
        end

        if ptype ~= "personal" then
            -- raid marker place of this plate type (e.g. above the name of friendly players)
            S = L:Section("Raid Marker")
            local iconsOn = Both(shown, Is(ref, "icons"))
            local own = function() local t = ref() return t.show and t.icons and t.markerPos ~= "global" end
            S:DependsOn(S:Dropdown("Position", function()
                    local out = { { value = "global", text = "Like the Icons tab (General)" } }
                    for _, it in ipairs(SIDES) do out[#out + 1] = it end
                    return out
                end, Get(ref, "markerPos"), Set(ref, "markerPos", R),
                "Where the raid marker sits on these plates. With \"Name only\" the sides refer to the name. On / off: General > Icons."),
                iconsOn)
            S:DependsOn(S:Slider("Size", 0, 48, 1, Get(ref, "markerSize"), Set(ref, "markerSize", R),
                "Size of the raid marker on these plates. 0 = the size from General > Icons.", AutoPx), iconsOn)
            S:DependAll(own,
                S:Slider("Offset X", -150, 150, 1, Get(ref, "markerX"), Set(ref, "markerX", R)),
                S:Slider("Offset Y", -150, 150, 1, Get(ref, "markerY"), Set(ref, "markerY", R)))
        end

        if ptype ~= "personal" then
            local au = TypeRef(ptype, "auras")
            S = L:Section("Auras on These Plates")
            S:DependAll(bar,
                S:Toggle("Debuffs", Get(au, "debuffs"), Set(au, "debuffs", R)),
                S:Toggle("Buffs", Get(au, "buffs"), Set(au, "buffs", R)),
                S:Toggle("Crowd control", Get(au, "cc"), Set(au, "cc", R)))
            if not enemy then
                L:Text("Size, filters and position of the aura rows: Auras tab.")
            end
        end

        if ptype ~= "personal" then
            TextSection(L, "Name", TypeRef(ptype, "name"), NAME_POS, R, nil, shown)
        end
        TextSection(L, "Health Text", TypeRef(ptype, "health"), NAME_POS, R, function(SS, on)
            SS:DependAll(on,
                SS:Dropdown("Format", NP.HEALTH_FORMATS, Get(ref, "healthFormat"), Set(ref, "healthFormat", R)),
                SS:Toggle("Percent with one decimal", Get(ref, "healthDecimals"), Set(ref, "healthDecimals", R)))
        end, bar)
        if ptype ~= "personal" then
            TextSection(L, "Level", TypeRef(ptype, "level"), NAME_POS, R, nil, bar)
        end
        if ptype == "friendlyPlayer" or ptype == "friendlyNPC" then
            L:Text("Inside dungeons and raids the game shows its own friendly plates (they can't be changed by addons). "
                .. "Their visibility is set on the Advanced tab.")
        elseif ptype == "personal" then
            L:Text("The personal resource display is the game's own option (Advanced tab > Personal resource display).")
        end
    end
end

-------------------------------------------------------------------------------
-- Castbar
-------------------------------------------------------------------------------
local C = {}

function C.Bar(L)
    local ref, ic = DBRef("castbar"), DBRef("castbar", "icon")
    local S = L:Section("Castbar")
    S:Slider("Height", 4, 30, 1, Get(ref, "height"), Set(ref, "height", R))
    S:Slider("Gap below the health bar", 0, 20, 1, Get(ref, "gap"), Set(ref, "gap", R))
    S:Dropdown("Texture", function() return StatusbarItems("Same as the health bar") end, Get(ref, "texture"), Set(ref, "texture", R))
    S:Skip()
    S:Color("Background color", CGet(ref, "bgColor"), CSet(ref, "bgColor", R))
    S:Slider("Background opacity", 0, 1, 0.05, Get(ref, "bgAlpha"), Set(ref, "bgAlpha", R), nil, W.PCT)
    S:Toggle("Shield on uninterruptible casts", Get(ref, "shield"), Set(ref, "shield", R))
    S:Slider("Hold failed casts", 0, 3, 0.1, Get(ref, "holdTime"), Set(ref, "holdTime", R),
        "How long interrupted / failed casts stay visible. 0 = hide at once.", W.SEC)
    S:Toggle("Stripes on uninterruptible casts", Get(ref, "lockStripes"), Set(ref, "lockStripes", R))
    S:Skip()
    S:Toggle("Bring casting plates to the front", Get(ref, "inFront"), Set(ref, "inFront", R),
        "A casting plate is drawn above its neighbours, so its castbar is never hidden.")
    S:Slider("Scale while casting", 1, 1.5, 0.05, Get(ref, "castScale"), Set(ref, "castScale", R), "100% = off.", W.PCT)

    local kt = DBRef("castbar", "kickTick")
    S = L:Section("Interrupt Marker")
    S:Toggle("Mark when your interrupt is ready", Get(kt, "enabled"), Set(kt, "enabled", R),
        "A line on enemy castbars where your interrupt comes off cooldown. No line: ready now, or not in time.")
    S:DependAll(Is(kt, "enabled"),
        S:Color("Marker color", CGet(kt, "color"), CSet(kt, "color", R)),
        S:Slider("Marker width", 1, 6, 1, Get(kt, "width"), Set(kt, "width", R), nil, W.PX))

    S = L:Section("Spell Icon")
    S:Toggle("Show icon", Get(ic, "show"), Set(ic, "show", R))
    S:DependAll(Is(ic, "show"),
        S:Dropdown("Side", LEFT_RIGHT, Get(ic, "side"), Set(ic, "side", R)),
        S:Toggle("Large icon (health + castbar)", Get(ic, "large"), Set(ic, "large", R)))

    S = L:Section("Important Casts")
    S:Toggle("Glow around important casts", Get(ref, "importantGlow"), Set(ref, "importantGlow", R),
        "Spells the game flags as important (works in restricted content).")
    S:DependsOn(S:Color("Glow color", CGet(ref, "importantGlowColor"), CSet(ref, "importantGlowColor", R)), Is(ref, "importantGlow"))
    L:Text("Each plate type can turn its castbar off (Enemy / Friendly tabs).")
end

function C.Colors(L)
    local ref, col = DBRef("castbar"), DBRef("castbar", "colors")
    local S = L:Section("Castbar Colors")
    S:Color("Interruptible", CGet(col, "interruptible"), CSet(col, "interruptible", R))
    S:Color("Not interruptible", CGet(col, "notInterruptible"), CSet(col, "notInterruptible", R))
    S:Color("Interrupted / failed", CGet(col, "kicked"), CSet(col, "kicked", R))
    S:Skip()
    S:Toggle("Recolor while interrupt is on cooldown", Get(ref, "kickTint"), Set(ref, "kickTint", R),
        "Interruptible casts use the \"Interrupt on cooldown\" color while your interrupt is on cooldown - "
        .. "shows at a glance whether you can interrupt this cast right now.")
    S:DependsOn(S:Color("Interrupt on cooldown", CGet(col, "kickOnCD"), CSet(col, "kickOnCD", R)), Is(ref, "kickTint"))
    S:Toggle("Own color for important casts", Get(ref, "importantColor"), Set(ref, "importantColor", R))
    S:DependsOn(S:Color("Important cast", CGet(col, "important"), CSet(col, "important", R)), Is(ref, "importantColor"))
    L:Text("The interruptible state can be hidden from addons in instances; the colors are picked by the game client then, they still update live.")
end

function C.Texts(L)
    local ref = DBRef("castbar")
    TextSection(L, "Spell Name", DBRef("castbar", "name"), INSIDE_POS, R)
    TextSection(L, "Cast Time", DBRef("castbar", "timer"), INSIDE_POS, R)
    TextSection(L, "Spell Target", DBRef("castbar", "target"), TARGET_POS, R)
    local S = L:Section("Interrupts")
    S:Toggle("Show who interrupted the cast", Get(ref, "showInterrupter"), Set(ref, "showInterrupter", R))
    S:Toggle("Spell and target in one line", Get(ref, "combineTarget"), Set(ref, "combineTarget", R),
        "\"Spell > Target\" in the spell name text; the target part in its class color.")
end

-------------------------------------------------------------------------------
-- Auras
-------------------------------------------------------------------------------
local A = {}
local RowLists   -- (L, D, key): "always show" / "never show" lists, defined below

local function RowSection(L, title, key, extra)
    local ref = DBRef("auras", key)
    local S = L:Section(title)
    S:Toggle("Enable", Get(ref, "enabled"), Set(ref, "enabled", RA))
    local on = Is(ref, "enabled")
    if extra then extra(S, ref, on) else S:Skip() end
    S:DependAll(on,
        S:Slider("Icon size", 10, 48, 1, Get(ref, "size"), Set(ref, "size", RA)),
        S:Slider("Max icons", 1, 12, 1, Get(ref, "max"), Set(ref, "max", RA)),
        S:Slider("Spacing", 0, 10, 1, Get(ref, "spacing"), Set(ref, "spacing", RA)),
        S:Dropdown("Position", ROW_ANCHOR, Get(ref, "anchor"), Set(ref, "anchor", RA)),
        S:Dropdown("Growth", ROW_GROWTH, Get(ref, "growth"), Set(ref, "growth", RA),
            "Rows above / below the plate: where new icons appear."))
    S:Skip()
    -- offsets only move the rows (LayoutAuras): no rebuild
    S:DependAll(on,
        S:Slider("Offset X", -150, 150, 1, Get(ref, "x"), Set(ref, "x", R)),
        S:Slider("Offset Y", -150, 150, 1, Get(ref, "y"), Set(ref, "y", R)))
    return S
end

function A.Debuffs(L, D)
    TestSection(L)
    RowSection(L, "Debuffs", "debuffs", function(S, ref, on)
        S:DependAll(on,
            S:Dropdown("Show", DEBUFF_FILTER, Get(ref, "filter"), Set(ref, "filter", RA), "Which debuffs this row shows."),
            S:Toggle("Border in the debuff type color", Get(ref, "typeBorder"), Set(ref, "typeBorder", RA)))
        S:Skip()
    end)
    L:Text("\"My important debuffs\" is the list Blizzard shows on its own plates. With a crowd control row, CC effects move there.")
    RowLists(L, D, "debuffs")
end

function A.Buffs(L, D)
    TestSection(L)
    RowSection(L, "Buffs", "buffs", function(S, ref, on)
        S:DependAll(on,
            S:Dropdown("Show", BUFF_FILTER, Get(ref, "filter"), Set(ref, "filter", RA), "Which buffs this row shows."),
            S:Toggle("Highlight stealable / purgeable buffs", Get(ref, "stealable"), Set(ref, "stealable", RA)))
        S:Skip()
    end)
    L:Text("Enrage effects count as dispellable (soothe). In restricted content the game decides what counts as important.")
    RowLists(L, D, "buffs")
end

function A.CC(L, D)
    TestSection(L)
    RowSection(L, "Crowd Control", "cc")
    L:Text("Stuns, roots, incapacitates and other crowd control effects from anyone.")
    RowLists(L, D, "cc")
end

function A.Texts(L)
    local db = DBRef("auras")
    local S = L:Section("Icons")
    S:Toggle("Cropped icons (wider than tall)", Get(db, "cropIcons"), Set(db, "cropIcons", RA))
    S:Toggle("Tooltips on hover", Get(db, "tooltips"), Set(db, "tooltips", RA),
        "Clicks always go through the icons to the plate.")
    local function T2(title, key)
        local ref = DBRef("auras", key)
        S = L:Section(title)
        S:Toggle("Show", Get(ref, "show"), Set(ref, "show", RA))
        S:Skip()
        local on = Is(ref, "show")
        S:DependAll(on,
            S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font", RA)),
            S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline", RA)),
            S:Slider("Font size", 6, 20, 1, Get(ref, "size"), Set(ref, "size", RA)),
            S:Color("Color", CGet(ref, "color"), CSet(ref, "color", RA)))
        IconTextPosition(S, ref, key, on, RA)
        if key == "duration" then
            S:DependsOn(S:Dropdown("Duration format", GUI.Utils.AURA_DURATION_FORMATS, Get(ref, "format"), Set(ref, "format", RA),
                "Number only: 9 under a minute and a half, then 2m / 2h. Also used by custom tracking groups."), on)
        end
    end
    T2("Remaining Time", "duration")
    T2("Stacks", "stacks")
end

-------------------------------------------------------------------------------
-- Custom Tracking (group picker + detail of the selected group)
-------------------------------------------------------------------------------
local AURA_KIND = Items({ { "HARMFUL", "Debuffs on the unit" }, { "HELPFUL", "Buffs on the unit" } })
local track = { sel = nil }

local function SpellLabel(id)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
    return name or ("Unknown spell"), icon or 134400
end

-- one spell of a list: icon, name, ID and a remove button
local function SpellRow(parent, width, id, onRemove)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 26)
    local name, icon = SpellLabel(id)
    local tex = f:CreateTexture(nil, "ARTWORK")
    tex:SetSize(22, 22)
    tex:SetPoint("LEFT", 0, 0)
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    tex:SetTexture(icon)
    local fs = W:Text(f, 12)
    fs:SetPoint("LEFT", tex, "RIGHT", 8, 0)
    fs:SetText(("%s  |cFF808080%d|r"):format(name, id))
    local b = W:Button(f, "Remove", 80, 20, onRemove, "danger")
    b:SetPoint("RIGHT", 0, 0)
    f.layoutHeight = 26
    return f
end

-- spell IDs from free text ("12345, 678 9012")
local function ParseIDs(v)
    local out = {}
    for id in tostring(v or ""):gmatch("%d+") do
        local n = tonumber(id)
        if n and n > 0 then out[#out + 1] = n end
    end
    return out
end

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

function A.Tracking(L, D)
    local groups = NP:TrackGroups()
    if track.sel and not NP:TrackGroup(track.sel) then track.sel = nil end
    if not track.sel and groups[1] then track.sel = groups[1].id end
    local function Re() D:Rebuild() end

    local S = L:Section("Custom Tracking")
    S:Button(nil, "New group", function()
        local g = NP:AddTrackGroup("Group " .. (#NP:TrackGroups() + 1))
        track.sel = g.id
        Re()
    end, "primary", "A group shows the auras you list by spell ID at its own spot on the plate.")
    S:Dropdown("Edit group", function()
        local out = {}
        for _, g in ipairs(NP:TrackGroups()) do
            out[#out + 1] = { value = g.id, text = (g.enabled and "" or "|cFF808080") .. g.name .. ((#g.spells > 0) and (" (" .. #g.spells .. ")") or "") }
        end
        if #out == 0 then out[1] = { value = 0, text = "No groups yet" } end
        return out
    end, function() return track.sel or 0 end, function(v) if v ~= 0 then track.sel = v; Re() end end)
    L:Text("Track any aura by spell ID - e.g. your Hunter's Mark, a defensive buff or a debuff from another player. "
        .. "The game matches the spell IDs itself, so this keeps working in dungeons and raids where aura data is hidden from addons.")

    local g = track.sel and NP:TrackGroup(track.sel)
    if not g then return end
    local gid = g.id
    local ref = function() return NP:TrackGroup(gid) or NP.TrackGroupDefaults() end

    S = L:Section("Group: " .. g.name)
    S:Edit("Name", Get(ref, "name"), function(v)
        v = v and v:gsub("^%s+", ""):gsub("%s+$", "") or ""
        if v ~= "" then ref().name = v; Re() end
    end)
    S:Toggle("Enabled", Get(ref, "enabled"), Set(ref, "enabled", RA))
    local on = Is(ref, "enabled")
    S:DependAll(on,
        S:Dropdown("Track", AURA_KIND, Get(ref, "aura"), Set(ref, "aura", RA),
            "Which auras of the unit this group looks at: its debuffs (e.g. your Hunter's Mark) or its buffs."),
        S:Toggle("Only my auras", Get(ref, "onlyMine"), Set(ref, "onlyMine", RA), "Off: from any caster (e.g. another hunter's mark)."),
        S:Toggle("Hide these spells from the regular rows", Get(ref, "exclusive"), Set(ref, "exclusive", RA),
            "The listed spells only show in this group."),
        S:Slider("Max icons", 1, 12, 1, Get(ref, "max"), Set(ref, "max", RA)))
    S:Button(nil, "Move up", function() NP:MoveTrackGroup(gid, -1); Re() end)
    S:Button(nil, "Move down", function() NP:MoveTrackGroup(gid, 1); Re() end)
    S:DangerButton(nil, "Delete group", function()
        NP:RemoveTrackGroup(gid)
        track.sel = nil
        Re()
    end, ("Delete the tracking group |cff30d1ff%s|r?"):format(g.name))

    S = L:Section("Spells")
    S:Edit("Add spell ID", function() return "" end, function(v)
        local added = false
        for id in tostring(v or ""):gmatch("%d+") do
            if NP:AddTrackSpell(gid, tonumber(id)) then added = true end
        end
        if added then C_Timer.After(0, Re) end
    end, false, "Type a spell ID and press Enter (several IDs: separate them with spaces or commas). Find IDs on wowhead.com.")
    S:Skip()
    if #g.spells == 0 then
        L:Text("No spells yet.")
    end
    for _, id in ipairs(g.spells) do
        S:Custom(nil, SpellRow(S, S:GetWidth() - 28, id, function() NP:RemoveTrackSpell(gid, id); Re() end), true)
    end

    S = L:Section("Position")
    S:DependsOn(S:Dropdown("Placement", NP.TRACK_PLACEMENT, Get(ref, "placement"), Set(ref, "placement", function() RA(); Re() end),
        "Inside a row: the icons flow with that row (its size, position and plate types)."), on)
    if g.placement == "own" then
        S:DependAll(on,
            S:Dropdown("Anchor", NP.TRACK_ANCHORS, Get(ref, "anchor"), Set(ref, "anchor", RA)),
            S:Dropdown("Growth", ROW_GROWTH, Get(ref, "growth"), Set(ref, "growth", RA), "Above / below / center: where new icons appear."))
        S:Skip()
        S:DependAll(on,
            S:Slider("Icon size", 10, 48, 1, Get(ref, "size"), Set(ref, "size", RA)),
            S:Slider("Spacing", 0, 10, 1, Get(ref, "spacing"), Set(ref, "spacing", RA)),
            S:Slider("Offset X", -150, 150, 1, Get(ref, "x"), Set(ref, "x", R)),
            S:Slider("Offset Y", -150, 150, 1, Get(ref, "y"), Set(ref, "y", R)))

        local ty = function() return ref().types end
        S = L:Section("Show On")
        S:DependAll(on,
            S:Toggle("Enemy NPCs", Get(ty, "enemyNPC"), Set(ty, "enemyNPC", R)),
            S:Toggle("Enemy players", Get(ty, "enemyPlayer"), Set(ty, "enemyPlayer", R)),
            S:Toggle("Friendly NPCs", Get(ty, "friendlyNPC"), Set(ty, "friendlyNPC", R)),
            S:Toggle("Friendly players", Get(ty, "friendlyPlayer"), Set(ty, "friendlyPlayer", R)))
    end

    local br = function() return ref().border end
    S = L:Section("Style")
    S:DependsOn(S:Toggle("Own border color", Get(br, "custom"), Set(br, "custom", RA)), on)
    S:DependAll(Both(on, Is(br, "custom")),
        S:Color("Border color", CGet(br, "color"), CSet(br, "color", RA)),
        S:Slider("Border size", 1, 4, 1, Get(br, "size"), Set(br, "size", RA), nil, W.PX))
    if g.placement == "own" then
        for _, e in ipairs({ { "duration", "Remaining Time" }, { "stacks", "Stacks" } }) do
            local key = e[1]
            local tr = function() return ref()[key] end
            S = L:Section(e[2])
            S:DependsOn(S:Toggle("Show", Get(tr, "show"), Set(tr, "show", RA)), on)
            S:Skip()
            S:DependAll(Both(on, Is(tr, "show")),
                S:Dropdown("Font", function() return T:FontOverrideItems() end, Get(tr, "font"), Set(tr, "font", RA)),
                S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(tr, "outline"), Set(tr, "outline", RA)),
                S:Slider("Font size", 6, 20, 1, Get(tr, "size"), Set(tr, "size", RA)),
                S:Color("Color", CGet(tr, "color"), CSet(tr, "color", RA)))
            IconTextPosition(S, tr, key, Both(on, Is(tr, "show")), RA)
        end
    else
        L:Text("Texts of icons inside a row follow the row (Auras > Texts).")
    end
end

local trackTab = {}
local function BuildTrackingTab(content, width)
    local D = DynamicTab(A.Tracking)(content, width)
    trackTab.D = D
    return D
end
local function OnTrackReset()
    track.sel = nil
    if trackTab.D then C_Timer.After(0, function() trackTab.D:Rebuild() end) end
end
GUI:On("PROFILE_CHANGED", trackTab, OnTrackReset)
-- "Reset module" (page header) replaces NP.db as well
GUI:On("PROFILE_SECTION_RESET", trackTab, function(_, _, key) if key == NP.key then OnTrackReset() end end)

-- per-row lists: "always show" (spell + any caster) and "never show"
RowLists = function(L, D, key)
    local function Re() C_Timer.After(0, function() D:Rebuild() end) end
    local function Row() return NP.db.auras[key] end
    local function Has(list, id)
        for _, e in ipairs(list) do
            if (type(e) == "table" and e.id or e) == id then return true end
        end
        return false
    end

    local S = L:Section("Always Show")
    S:Edit("Add spell ID", function() return "" end, function(v)
        local inc, added = Row().include, false
        for _, id in ipairs(ParseIDs(v)) do
            if not Has(inc, id) then inc[#inc + 1] = { id = id, any = key == "cc" }; added = true end
        end
        if added then RA(); Re() end
    end, false, "These spells always show in this row, even when its filter would leave them out. Separate several IDs with spaces or commas.")
    S:Skip()
    local inc = Row().include
    if #inc == 0 then L:Text("Nothing listed.") end
    for i, e in ipairs(inc) do
        local name = SpellLabel(e.id)
        local entry = e
        S:Toggle(("%s (%d): from any caster"):format(name, e.id), function() return entry.any end,
            function(v) entry.any = v and true or false; RA() end, "Off: only when you applied it.")
        S:Button(nil, "Remove", function()
            table.remove(Row().include, i)
            RA(); Re()
        end, "danger")
    end

    S = L:Section("Never Show")
    S:Edit("Add spell ID", function() return "" end, function(v)
        local ex, added = Row().exclude, false
        for _, id in ipairs(ParseIDs(v)) do
            if not Has(ex, id) then ex[#ex + 1] = id; added = true end
        end
        if added then RA(); Re() end
    end, false, "These spells are hidden from this row.")
    S:Skip()
    local ex = Row().exclude
    if #ex == 0 then L:Text("Nothing listed.") end
    for i, id in ipairs(ex) do
        S:Custom(nil, SpellRow(S, S:GetWidth() - 28, id, function()
            table.remove(Row().exclude, i)
            RA(); Re()
        end), true)
    end
end

local rowTabs = {}
local function RowTab(build)
    return function(content, width)
        local D = DynamicTab(build)(content, width)
        rowTabs[#rowTabs + 1] = D
        return D
    end
end
local function OnRowsReset()
    C_Timer.After(0, function()
        for _, D in ipairs(rowTabs) do D:Rebuild() end
    end)
end
GUI:On("PROFILE_CHANGED", rowTabs, OnRowsReset)
GUI:On("PROFILE_SECTION_RESET", rowTabs, function(_, _, key) if key == NP.key then OnRowsReset() end end)

-------------------------------------------------------------------------------
-- Colors & Threat
-------------------------------------------------------------------------------
local K = {}

local REACTIONS = { { "hostile", "Hostile" }, { "unfriendly", "Unfriendly" }, { "neutral", "Neutral" }, { "friendly", "Friendly" } }

function K.Health(L)
    local c = DBRef("colors")
    local S = L:Section("Reaction Colors")
    for _, e in ipairs(REACTIONS) do
        local key = e[1]
        S:Color(e[2], function() return NP:ReactionColor(key) end, function(r, g, b)
            local cc = NP.db.colors
            if not cc.ownReaction then
                for _, o in ipairs(REACTIONS) do cc[o[1]] = { NP:ReactionColor(o[1]) } end
                cc.ownReaction = true
            end
            cc[key] = { r, g, b }
            RColors()
        end)
    end
    S:Button(nil, "Use the shared colors", function() NP.db.colors.ownReaction = false; RColors() end, nil,
        "Back to the reaction colors of Global Settings > Colors.")
    S:Toggle("Darker enemies out of combat", Get(c, "darkenOOC"), Set(c, "darkenOOC", RColors))

    local tp = DBRef("colors", "tapped")
    S = L:Section("Tapped Units")
    S:Toggle("Gray when tapped by others", Get(tp, "enabled"), Set(tp, "enabled", RColors))
    S:DependsOn(S:Color("Tapped color", function() return NP:TappedColor() end, function(r, g, b)
        local t = NP.db.colors.tapped
        t.own, t.color = true, { r, g, b }
        RColors()
    end), Is(tp, "enabled"))

    local mt = DBRef("colors", "mobTypes")
    S = L:Section("Mob Types (Enemy NPCs)")
    S:Color("Boss", CGet(mt, "boss"), CSet(mt, "boss", RColors))
    S:Color("Mini-boss / lieutenant", CGet(mt, "miniboss"), CSet(mt, "miniboss", RColors))
    S:Color("Caster", CGet(mt, "caster"), CSet(mt, "caster", RColors))
    L:Text("Turn mob type colors on per plate type (Enemy > NPCs).")

    local tg, fo, qu = DBRef("colors", "target"), DBRef("colors", "focus"), DBRef("colors", "quest")
    S = L:Section("Special Units")
    S:Toggle("Color your target", Get(tg, "enabled"), Set(tg, "enabled", RColors))
    S:DependsOn(S:Color("Target color", CGet(tg, "color"), CSet(tg, "color", RColors)), Is(tg, "enabled"))
    S:Toggle("Color your focus", Get(fo, "enabled"), Set(fo, "enabled", RColors))
    S:DependsOn(S:Color("Focus color", CGet(fo, "color"), CSet(fo, "color", RColors)), Is(fo, "enabled"))
    S:Toggle("Color quest mobs", Get(qu, "enabled"), Set(qu, "enabled", RColors), "Open world only.")
    S:DependsOn(S:Color("Quest mob color", CGet(qu, "color"), CSet(qu, "color", RColors)), Is(qu, "enabled"))

    local ex = DBRef("colors", "execute")
    S = L:Section("Execute Range")
    S:Toggle("Highlight enemies in execute range", Get(ex, "enabled"), Set(ex, "enabled", RExec),
        "Tints the health bar of enemies below the threshold.")
    S:DependAll(Is(ex, "enabled"),
        S:Slider("Threshold", 5, 50, 1, Get(ex, "percent"), Set(ex, "percent", RExec),
            "Health percent below which an enemy counts as in execute range.", "%d%%"),
        S:Color("Execute color", CGet(ex, "color"), CSet(ex, "color", RExec)))

    local tr = DBRef("colors", "trash")
    S = L:Section("Minor Enemies")
    S:Toggle("Own color for minor enemies", Get(tr, "enabled"), Set(tr, "enabled", RColors),
        "Non-elite and minor enemies (the weak adds in dungeon packs).")
    S:DependAll(Is(tr, "enabled"),
        S:Color("Minor enemy color", CGet(tr, "color"), CSet(tr, "color", RColors)),
        S:Toggle("Only in dungeons", Get(tr, "dungeonOnly"), Set(tr, "dungeonOnly", RColors)))
end

-- health color by debuff: spell ID -> color (optionally only for one class)
local CLASS_ITEMS = (function()
    local out = { { value = "", text = "Every class" } }
    for _, token in ipairs(CLASS_SORT_ORDER or {}) do
        out[#out + 1] = { value = token, text = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or token }
    end
    return out
end)()

function K.Debuffs(L, D)
    local function Re() C_Timer.After(0, function() D:Rebuild() end) end
    local bd = DBRef("colors", "byDebuff")
    local S = L:Section("Health Color by Debuff")
    S:Toggle("Enable", Get(bd, "enabled"), Set(bd, "enabled", RA),
        "Recolors an enemy's health bar while one of the listed debuffs is on it (e.g. your damage-over-time effects).")
    local on = Is(bd, "enabled")
    S:DependsOn(S:Toggle("Only my debuffs", Get(bd, "onlyMine"), Set(bd, "onlyMine", RA)), on)
    S:DependsOn(S:Edit("Add spell ID", function() return "" end, function(v)
        local list, added = NP.db.colors.byDebuff.entries, false
        local _, class = UnitClass("player")
        for _, id in ipairs(ParseIDs(v)) do
            list[#list + 1] = { spell = id, color = { 0.6, 0.2, 1 }, class = class or "" }
            added = true
        end
        if added then RA(); Re() end
    end, false, "New entries apply to your current class; change that per entry below."), on)
    S:Skip()
    local list = NP.db.colors.byDebuff.entries
    if #list == 0 then L:Text("Nothing listed.") end
    for i, e in ipairs(list) do
        local entry = e
        S = L:Section(("%s (%d)"):format(SpellLabel(e.spell), e.spell))
        S:DependAll(on,
            S:Color("Color", function() local c = entry.color or { 1, 1, 1 } return c[1], c[2], c[3] end,
                function(r, g, b) entry.color = { r, g, b }; RA() end),
            S:Dropdown("Class", CLASS_ITEMS, function() return entry.class or "" end, function(v) entry.class = v; RA() end,
                "Only for this class (your class when the entry was added)."))
        S:Button(nil, "Remove", function()
            table.remove(NP.db.colors.byDebuff.entries, i)
            RA(); Re()
        end, "danger")
    end
    L:Text("Several listed debuffs at once: the bar shows one of their colors. The game matches the spells itself, so this also works in dungeons and raids.")
end

function K.Threat(L)
    local t, tk, dp = DBRef("threat"), DBRef("threat", "tank"), DBRef("threat", "dps")
    local S = L:Section("Threat Colors")
    S:Toggle("Enable threat colors", Get(t, "enabled"), Set(t, "enabled", RColors))
    local on = Is(t, "enabled")
    S:DependAll(on,
        S:Dropdown("Where", THREAT_WHERE, Get(t, "where"), Set(t, "where", RColors),
            "Where threat colors are used. Outside these places the plates keep their normal colors."),
        S:Dropdown("Role", THREAT_ROLE, Get(t, "role"), Set(t, "role", function() NP.roleDirty = true; RColors() end),
            "Which color set is used: tank colors (holding aggro is good) or damage / healer colors (aggro is bad). "
            .. "Automatic follows your specialization."))
    local tank = function() local d = t() return d.enabled and d.role ~= "dps" end
    local dps = function() local d = t() return d.enabled and d.role ~= "tank" end

    S = L:Section("As a Tank")
    S:DependsOn(S:Toggle("Own color while you hold aggro", Get(tk, "aggroEnabled"), Set(tk, "aggroEnabled", RColors),
        "Off: mobs you hold keep their normal color."), tank)
    S:DependsOn(S:Color("Holding aggro", CGet(tk, "aggro"), CSet(tk, "aggro", RColors)), Both(tank, Is(tk, "aggroEnabled")))
    S:DependAll(tank,
        S:Color("Losing aggro", CGet(tk, "losing"), CSet(tk, "losing", RColors)),
        S:Color("No aggro", CGet(tk, "noAggro"), CSet(tk, "noAggro", RColors)),
        S:Toggle("Off-tank color", Get(tk, "offTankEnabled"), Set(tk, "offTankEnabled", RColors),
            "Another tank of your group holds the mob."))
    S:DependsOn(S:Color("Off-tank", CGet(tk, "offTank"), CSet(tk, "offTank", RColors)), Both(tank, Is(tk, "offTankEnabled")))

    S = L:Section("As Damage / Healer")
    S:DependAll(dps,
        S:Color("You have aggro", CGet(dp, "aggro"), CSet(dp, "aggro", RColors)),
        S:Color("About to pull aggro", CGet(dp, "near"), CSet(dp, "near", RColors)),
        S:Toggle("Own color while safe", Get(dp, "safeEnabled"), Set(dp, "safeEnabled", RColors)))
    S:DependsOn(S:Color("Safe", CGet(dp, "safe"), CSet(dp, "safe", RColors)), Both(dps, Is(dp, "safeEnabled")))
    L:Text("Threat colors apply to enemy NPCs with \"Threat colors\" on (Enemy > NPCs). Threat wins over every other color except tapped.")
end

-------------------------------------------------------------------------------
-- Advanced (CVars, click area, combat visibility)
-------------------------------------------------------------------------------
local function BuildAdvanced(L)
    local cv, ck = DBRef("cvars"), DBRef("click")
    local S = L:Section("Clickable Area")
    S:Slider("Width", 0, 400, 1, Get(ck, "width"), Set(ck, "width", RS),
        "0 = automatic (the wider enemy bar + 20). Also the area the game uses to stack plates.", AutoPx)
    S:Slider("Height", 0, 100, 1, Get(ck, "height"), Set(ck, "height", R),
        "0 = automatic (castbar room, bar and the name above it).", AutoPx)
    S:DependsOn(S:Toggle("Grow evenly up and down", Get(ck, "center"), Set(ck, "center", R),
        "A set height adds the extra room evenly above and below the bars, so they sit in the middle of the clickable area. Off: the area only grows upwards and the bars stay at the unit."),
        function() return (ck().height or 0) > 0 end)
    S:Toggle("Click through friendly plates", Get(ck, "friendlyClickThrough"), Set(ck, "friendlyClickThrough", RS))
    S:Toggle("Click through enemy plates", Get(ck, "enemyClickThrough"), Set(ck, "enemyClickThrough", RS))
    S:Toggle("Show clickable area", function() return NP.showClickArea end,
        function(v) NP:SetShowClickArea(v) end,
        "Tints the clickable area of every plate in the accent color, to check the size. Not saved: off after a reload.")
    S:Skip()

    local managed = Is(cv, "manage")
    S = L:Section("Game Settings")
    S:Toggle("Manage game settings", Get(cv, "manage"), Set(cv, "manage", RC),
        "On: GravityUI writes the nameplate CVars below (scale, opacity, stacking, distance, visibility). "
        .. "Off: GravityUI never writes any nameplate CVar.")
    S:Button(nil, "Apply game settings now", function() NP:ApplyCVars(); NP:ApplySize() end, nil,
        "Writes the nameplate CVars of this tab and the clickable area again (out of combat).")
    S:DangerButton(nil, "Reset to game defaults", function() NP:ResetCVars() end,
        "Reset the nameplate game settings (scale, opacity, spacing, distance) to the game defaults?",
        "Sets the nameplate CVars (scale, opacity, spacing, distance) back to the client defaults.")
    S:Skip()
    S:DependAll(managed,
        S:Toggle("Stack enemy plates", Get(cv, "stackEnemy"), Set(cv, "stackEnemy", RC), "Off: plates overlap."),
        S:Toggle("Stack friendly plates", Get(cv, "stackFriendly"), Set(cv, "stackFriendly", RC)))
    local stacking = function() local c = cv() return c.manage and (c.stackEnemy or c.stackFriendly) end
    S:DependAll(stacking,
        S:Slider("Vertical spacing", 0.3, 2.5, 0.05, Get(cv, "overlapV"), Set(cv, "overlapV", RC),
            "Vertical distance between stacked plates (multiple of the plate height)."),
        S:Slider("Horizontal spacing", 0.3, 2.5, 0.05, Get(cv, "overlapH"), Set(cv, "overlapH", RC),
            "Horizontal distance between stacked plates (multiple of the plate width)."))
    S:DependAll(managed,
        S:Slider("Max distance", 20, MAX_DIST, 1,
            function() return ClampDist(cv().maxDistance) end,
            function(v) cv().maxDistance = ClampDist(v); RC() end,
            "Plates of units farther away are not shown. The game allows at most " .. MAX_DIST .. " yd"
            .. (GUI.isForever and " here." or "."), "%d yd"),
        S:Slider("Opacity behind walls", 0, 1, 0.05, Get(cv, "occludedAlpha"), Set(cv, "occludedAlpha", RC),
            "Plates of units out of line of sight. The game also counts units below ledges or behind small props as hidden, so values below 100% can fade many plates without a target. 100% = off.",
            W.PCT),
        S:Toggle("Keep the target plate on screen", Get(cv, "clampTarget"), Set(cv, "clampTarget", RC)),
        S:Toggle("Always show plates", Get(cv, "showAll"), Set(cv, "showAll", RC),
            "Off: the game only shows plates of units in combat."))

    S = L:Section("Visibility")
    S:DependAll(managed,
        S:Dropdown("Enemy plates", ENEMY_VIS, Get(cv, "enemyVisibility"), Set(cv, "enemyVisibility", RC)),
        S:Dropdown("Friendly player plates", FRIEND_VIS, Get(cv, "friendlyVisibility"), Set(cv, "friendlyVisibility", RC),
            "Always: GravityUI doesn't hide them (the game's own setting applies). Hide in combat: hidden while you fight. "
            .. "Hidden: the friendly player nameplate CVar stays off."),
        S:Dropdown("Friendly NPC plates", KEEP, Get(cv, "friendlyNPCs"), Set(cv, "friendlyNPCs", RC)),
        S:Dropdown("Enemy minions / pets", KEEP, Get(cv, "enemyMinions"), Set(cv, "enemyMinions", RC)),
        S:Dropdown("Personal resource display", KEEP, Get(cv, "personal"), Set(cv, "personal", RC)),
        S:Dropdown("NPC names", Items({ { "keep", "Don't change" }, { "show", "All NPCs (always)" },
            { "hide", "Game default (hostile / quest NPCs)" } }), Get(cv, "npcNames"), Set(cv, "npcNames", RC),
            "Names over NPCs - also on the game's own friendly plates in dungeons and raids, which otherwise only show " ..
            "the name on target / mouseover. \"All NPCs\" shows names over every NPC, also in cities."))
    L:Text("Game setting changes made in combat are applied when the fight ends. \"Don't change\" leaves the game's own setting alone.")
end

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
local tabs = {
    { key = "general", label = "General", subtabs = {
        { key = "look", label = "Style", build = Tab(G.Look) },
        { key = "highlights", label = "Highlights", build = Tab(G.Highlights) },
        { key = "icons", label = "Icons", build = Tab(G.Icons) },
        { key = "classpower", label = "Class Resource", build = Tab(G.ClassPower) },
    } },
    { key = "enemy", label = "Enemy", subtabs = {
        { key = "npc", label = "NPCs", build = Tab(TypePage("enemyNPC")) },
        { key = "player", label = "Players", build = Tab(TypePage("enemyPlayer")) },
    } },
    { key = "friendly", label = "Friendly", subtabs = {
        { key = "npc", label = "NPCs", build = Tab(TypePage("friendlyNPC")) },
        { key = "player", label = "Players", build = Tab(TypePage("friendlyPlayer")) },
        { key = "personal", label = "Personal", build = Tab(TypePage("personal")) },
    } },
    { key = "castbar", label = "Castbar", subtabs = {
        { key = "bar", label = "Bar", build = Tab(TestSection, C.Bar) },
        { key = "colors", label = "Colors", build = Tab(TestSection, C.Colors) },
        { key = "texts", label = "Texts", build = Tab(TestSection, C.Texts) },
    } },
    { key = "auras", label = "Auras", subtabs = {
        { key = "debuffs", label = "Debuffs", build = RowTab(A.Debuffs) },
        { key = "buffs", label = "Buffs", build = RowTab(A.Buffs) },
        { key = "cc", label = "Crowd Control", build = RowTab(A.CC) },
        { key = "tracking", label = "Custom Tracking", build = BuildTrackingTab },
        { key = "texts", label = "Texts", build = Tab(TestSection, A.Texts) },
    } },
    { key = "colors", label = "Colors & Threat", subtabs = {
        { key = "health", label = "Health Colors", build = Tab(K.Health) },
        { key = "debuffcolors", label = "Debuff Colors", build = RowTab(K.Debuffs) },
        { key = "threat", label = "Threat", build = Tab(K.Threat) },
    } },
    { key = "advanced", label = "Advanced", build = Tab(BuildAdvanced) },
}

GUI.Options:RegisterPage({
    key = "nameplates", label = "Nameplates", order = 35, group = "Modules",
    module = "Nameplates",
    desc = "Enemy and friendly nameplates: health, castbars, auras, threat colors, highlights and nameplate game settings.",
    keywords = "nameplates plates enemy friendly castbar interrupt kick auras debuffs buffs crowd control threat tank aggro target focus mouseover highlight execute quest raid marker stacking overlap cvar cvars game settings clickable personal resource opacity transparency preview test mode hidden",
    tabs = tabs,
    preview = NP.OptionsPreview,   -- live sample plates above the settings (Preview.lua)
})

NP.optionsBroken = nil
