-------------------------------------------------------------------------------
-- GravityUI - Party & Raid options: "Boss & Extras"
--
-- Subtabs: Pets | Healable NPCs | Extra Frames | Co-Tank (their auras are on
-- Auras > Frame Auras, AurasOptions.lua; the section builders stay here).
-- Loads before Options.lua and hands the tab over through
-- PR.optionTabs.extras. The generic section builders of Options.lua
-- (PR.OptionsB: Health / Power / Borders / Absorbs / Texts / Range / Dispel)
-- work on any layout table and are resolved lazily when a page is built;
-- the group specific sections live here. The same builders feed the Edit
-- Mode panels of the movers PR_pets / PR_targets / PR_boss / PR_extra /
-- PR_cotank (PR:ExtraEditTabs) and the "Portrait" tab of the party / raid movers.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
if not PR then return end

local W = GUI.Widgets

local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end

local MODES = Items({ { "none", "None" }, { "2d", "2D portrait" }, { "3d", "3D model" }, { "class", "Class icon" } })
local PLACEMENT = Items({ { "attached", "Attached (outside the frame)" }, { "inside", "Inside the health bar" } })
local SIDES = Items({ { "LEFT", "Left" }, { "RIGHT", "Right" } })
local TARGET_SIDES = Items({ { "RIGHT", "Right" }, { "LEFT", "Left" }, { "BELOW", "Below" } })
local TARGET_MODES = Items({ { "attached", "Beside the party frames" }, { "free", "Own column (movable)" } })
local GROWTH = Items({ { "DOWN", "Down" }, { "UP", "Up" }, { "RIGHT", "Right" }, { "LEFT", "Left" } })
local DISPLAY = Items({ { "friendly", "Friendly bosses only (healable)" }, { "all", "All boss units (enemies + friendly NPCs)" } })
local STRATA = Items({ { "BACKGROUND", "Background" }, { "LOW", "Low" }, { "MEDIUM", "Medium" }, { "HIGH", "High" } })
local TOOLTIP_MODES = Items({ { "always", "Always" }, { "ooc", "Out of combat only" }, { "never", "Never" } })

local function PointItems()
    local out = {}
    for _, p in ipairs(PR.POINTS) do out[#out + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end
    return out
end

-------------------------------------------------------------------------------
-- Lazy refs / getters / setters
-------------------------------------------------------------------------------
local WHITE = { 1, 1, 1 }

local function LRef(kind, ...)
    local path = { ... }
    return function()
        local t = PR:L(kind)
        for _, k in ipairs(path) do
            if type(t) ~= "table" then return nil end
            t = t[k]
        end
        if type(t) ~= "table" then return nil end
        return t
    end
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
        return c[1], c[2], c[3], c[4]
    end
end

local function CSet(ref, k, after)
    return function(r, g, b, a)
        local t = ref()
        if not t then return end
        t[k] = { r, g, b, a }
        if after then after() end
    end
end

local function R() PR:Refresh() end
local function RL() PR:RefreshLayout() end
local function RLReload() PR:RefreshLayout(); GUI:RequestReload() end
-- player group label (plain frame, rebuilt at once)
local function TD()
    if PR.RefreshTextDisplays then PR:RefreshTextDisplays() end
    GUI:NotifySettingsChanged()
end

local POSITION = Items({ { "free", "Own mover" }, { "attached", "Beside the group frames" } })
local ATTACH_TO = Items({ { "auto", "Party or raid frames (shown ones)" }, { "party", "Party frames" }, { "raid", "Raid frames" } })
local ATTACH_SIDES = Items({ { "RIGHT", "Right" }, { "LEFT", "Left" }, { "BELOW", "Below" }, { "ABOVE", "Above" } })
local LABEL_FORMAT = Items({ { "number", "Number (3)" }, { "full", "Text (Group 3)" } })
local LABEL_COLOR = Items({ { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom color" } })
local SHOW_IN = Items({ { "raid", "Raids" }, { "group", "Parties and raids" } })
local OUTLINES = GUI.Theme and GUI.Theme.OUTLINE_OVERRIDE_ITEMS or Items({ { "global", "Global" } })

local function FontItems()
    local T = GUI.Theme
    if T and T.FontOverrideItems then return T:FontOverrideItems() end
    return { { value = "", text = "Global font" } }
end

-------------------------------------------------------------------------------
-- Tabs: parts are own builders fn(L, kind) or names of PR.OptionsB builders
-------------------------------------------------------------------------------
local function Part(p)
    if type(p) == "function" then return p end
    return function(L, kind, ...)
        local B = PR.OptionsB
        local fn = B and B[p]
        if fn then return fn(L, kind, ...) end
    end
end

local function Tab(kind, ...)
    local parts = {}
    for i, p in ipairs({ ... }) do parts[i] = Part(p) end
    return function(content, width)
        if PR.OptionsTab then return PR.OptionsTab(kind, unpack(parts))(content, width) end
        local L = W:Layout(content, width)
        for _, fn in ipairs(parts) do fn(L, kind, content, width) end
        return L
    end
end

-------------------------------------------------------------------------------
-- Section builders
-------------------------------------------------------------------------------
local XB = {}
PR.ExtrasB = XB

-- own mover or attached beside the party / raid frames (pets, boss)
local function PositionSection(L, l, label, on)
    local S = L:Section("Position")
    local function Attached() local t = l() return t and t.position == "attached" end
    S:DependsOn(S:Dropdown("Position", POSITION, Get(l, "position"), Set(l, "position", RL),
        "Own mover: placed in Edit Mode (\"" .. label .. "\"). Beside the group frames: follows the party or raid frames."), on)
    S:DependAll(function() return on() and Attached() end,
        S:Dropdown("Attach to", ATTACH_TO, Get(l, "attachTo"), Set(l, "attachTo", RL)),
        S:Dropdown("Side", ATTACH_SIDES, Get(l, "attachSide"), Set(l, "attachSide", RL)),
        S:Slider("Gap", 0, 60, 1, Get(l, "attachGap"), Set(l, "attachGap", RL), "Space between the group frames and these frames.", W.PX))
end

-- size / strata / tooltip of an extra group
local function FrameRows(S, l, on)
    S:DependAll(on,
        S:Slider("Width", 20, 300, 1, Get(l, "width"), Set(l, "width", RL), nil, W.PX),
        S:Slider("Height", 10, 150, 1, Get(l, "height"), Set(l, "height", RL), nil, W.PX),
        S:Dropdown("Frame strata", STRATA, Get(l, "strata"), Set(l, "strata", RL), W.TIP_STRATA),
        S:Dropdown("Tooltip", TOOLTIP_MODES, Get(l, "tooltip"), Set(l, "tooltip", R)))
end

-- the extra groups (portraits, pets, targets, boss, extra) preview together
-- with the party / raid preview: one switch on every extras tab
local function PreviewOn()
    local s = PR.previewShown or {}
    return (s.party or s.raid) and true or false
end

-- focus: the group of this tab previews (dimmed) even while it is disabled
local function PreviewToggle(S, focus)
    S:Toggle("Preview", PreviewOn, function(v)
        if not PR.TogglePreview then return end
        if v then
            PR.previewFocus = focus
            PR:TogglePreview(IsInRaid() and "raid" or "party", true)
        else
            PR.previewFocus = nil
            PR:TogglePreview("party", false)
            PR:TogglePreview("raid", false)
        end
    end, "Shows sample frames (with the party or raid preview), so you can see these frames without a group. " ..
        (focus and "While these frames are disabled, the samples are dimmed. " or "") .. "Closes in combat.")
end
XB.PreviewToggle = PreviewToggle  -- (Frame Auras page)

function XB.Portrait(L, kind)
    local p = LRef(kind, "portrait")
    local b = LRef(kind, "portrait", "border")
    local S = L:Section((PR.KIND_LABEL[kind] or kind) .. " Portrait")
    local function Mode() local t = p() return t and t.mode ~= "none" end
    local function Placed(style) return function() local t = p() return Mode() and t.style == style end end
    S:Dropdown("Portrait", MODES, Get(p, "mode"), Set(p, "mode", R),
        "2D: the face of the unit. 3D: an animated model. Class icon: the class emblem.")
    S:DependAll(Mode,
        S:Dropdown("Placement", PLACEMENT, Get(p, "style"), Set(p, "style", R),
            "Attached portraits sit outside the frame; inside portraits overlay the health bar."),
        S:Dropdown("Side", SIDES, Get(p, "side"), Set(p, "side", R)),
        S:Slider("Size", 0, 200, 1, Get(p, "size"), Set(p, "size", R),
            "0 (Auto) = frame height (attached) or health bar height (inside).", W.AUTO_PX))
    S:DependsOn(S:Slider("Gap", 0, 30, 1, Get(p, "gap"), Set(p, "gap", R), "Attached portraits only.", W.PX), Placed("attached"))
    S:DependsOn(S:Slider("Opacity", 0.05, 1, 0.05, Get(p, "alpha"), Set(p, "alpha", R),
        "Portraits inside the health bar only.", W.PCT), Placed("inside"))
    S:DependsOn(S:Slider("Border size", 0, 4, 1, Get(b, "size"), Set(b, "size", R), nil, W.PX), Mode)
    S:Skip()
    S:DependAll(Mode,
        S:Color("Border color", CGet(b, "color"), CSet(b, "color", R)),
        S:Toggle("Class colored border", Get(b, "classColor"), Set(b, "classColor", R)))
    if kind == "party" then
        L:Text("Attached portraits take room beside the frames: with left / right growth raise the spacing, " ..
            "party targets or pets on the same side may need an offset.")
    end
end

function XB.Portraits(L)
    PreviewToggle(L:Section("Preview"))
    XB.Portrait(L, "party")
    XB.Portrait(L, "raid")
end

function XB.PetsFrame(L, kind)
    local l = LRef(kind)
    local S = L:Section("Pet Frames")
    local function On() local t = l() return t and (t.party or t.raid) end
    S:Toggle("Show pets in parties", Get(l, "party"), Set(l, "party", RL),
        "Pets of your party members next to the party frames (own mover \"Pet Frames\" in Edit Mode).")
    S:Toggle("Show pets in raids", Get(l, "raid"), Set(l, "raid", RL), "Pets of every raid member.")
    S:DependsOn(S:Toggle("Include your own pet", Get(l, "includeOwn"), Set(l, "includeOwn", RL)), On)
    PreviewToggle(S, "pets")
    FrameRows(S, l, On)

    S = L:Section("Pet Layout")
    S:DependAll(On,
        S:Dropdown("Growth direction", GROWTH, Get(l, "growth"), Set(l, "growth", RL)),
        S:Slider("Spacing", 0, 20, 1, Get(l, "spacing"), Set(l, "spacing", RL), "Space between two pets.", W.PX),
        S:Slider("Pets per column", 1, 40, 1, Get(l, "unitsPerColumn"), Set(l, "unitsPerColumn", RL)),
        S:Slider("Max columns", 1, 8, 1, Get(l, "maxColumns"), Set(l, "maxColumns", RL)),
        S:Dropdown("Column direction", GROWTH, Get(l, "columnGrowth"), Set(l, "columnGrowth", RL),
            "Where the next column is placed."),
        S:Slider("Column spacing", 0, 40, 1, Get(l, "columnSpacing"), Set(l, "columnSpacing", RL), nil, W.PX))
    PositionSection(L, l, "Pet Frames", On)
end

function XB.TargetsFrame(L, kind)
    local l = LRef(kind)
    local S = L:Section("Party Targets")
    local function On() local t = l() return t and t.enabled end
    local function Mode(m) return function() local t = l() return On() and t.mode == m end end
    S:Toggle("Enable party targets", Get(l, "enabled"), Set(l, "enabled", RL),
        "A small frame with the target of every party member. Shown with the party frames.")
    PreviewToggle(S, "targets")
    S:DependAll(On,
        S:Toggle("Include your own target", Get(l, "includeOwn"), Set(l, "includeOwn", RL)),
        S:Dropdown("Position", TARGET_MODES, Get(l, "mode"), Set(l, "mode", RL),
            "\"Own column\" places the frames in their own mover \"Party Target Frames\" (Edit Mode)."))
    S:DependAll(Mode("attached"),
        S:Dropdown("Side", TARGET_SIDES, Get(l, "side"), Set(l, "side", RL), "Beside the party frames only."),
        S:Slider("Gap", 0, 40, 1, Get(l, "gap"), Set(l, "gap", RL), "Beside the party frames only.", W.PX))
    S:DependAll(On,
        S:Slider("Offset X", -100, 100, 1, Get(l, "x"), Set(l, "x", RL)),
        S:Slider("Offset Y", -100, 100, 1, Get(l, "y"), Set(l, "y", RL)))

    S = L:Section("Target Frames")
    FrameRows(S, l, On)
    S:DependAll(Mode("free"),
        S:Dropdown("Column growth", GROWTH, Get(l, "growth"), Set(l, "growth", RL), "Own column only."),
        S:Slider("Spacing", 0, 20, 1, Get(l, "spacing"), Set(l, "spacing", RL), "Own column only.", W.PX))
    L:Text("The targets are updated twice a second (the game sends no events for them) and at once " ..
        "when a party member changes the target.")
end

function XB.BossFrame(L, kind)
    local l = LRef(kind)
    local S = L:Section("Healable NPCs")
    local function On() local t = l() return t and t.enabled end
    S:Toggle("Enable healable NPC frames", Get(l, "enabled"), Set(l, "enabled", RL),
        "Encounter NPCs you have to heal (escort / heal-the-NPC fights), with click casting and your buff indicators. " ..
        "Own mover \"Healable NPCs\". Enemy bosses: Unit Frames > Boss.")
    PreviewToggle(S, "boss")
    S:DependsOn(S:Toggle("Only as a healer", Get(l, "healersOnly"), Set(l, "healersOnly", RL),
        "Hidden unless your specialization is a healer."), On)
    FrameRows(S, l, On)
    S:DependAll(On,
        S:Dropdown("Growth direction", GROWTH, Get(l, "growth"), Set(l, "growth", RL)),
        S:Slider("Spacing", 0, 30, 1, Get(l, "spacing"), Set(l, "spacing", RL), nil, W.PX),
        S:Toggle("Fill the first slots", Get(l, "collapse"), Set(l, "collapse", RL),
            "Visible NPCs move up into the first slots (also in combat). Off: every NPC keeps its own slot."))
    PositionSection(L, l, "Healable NPCs", On)
end

function XB.PlayerGroup(L)
    local c = LRef("playerGroup")
    local bg = LRef("playerGroup", "background")
    local b = LRef("playerGroup", "border")
    local function On() local t = c() return t and t.enabled end
    local S = L:Section("Player Group Label")
    S:Toggle("Show your raid group", Get(c, "enabled"), Set(c, "enabled", TD),
        "Your subgroup number, only in raids (own mover \"Player Group\" in Edit Mode).")
    S:DependAll(On,
        S:Dropdown("Format", LABEL_FORMAT, Get(c, "format"), Set(c, "format", TD)),
        S:Slider("Font size", 6, 32, 1, Get(c, "textSize"), Set(c, "textSize", TD)),
        S:Slider("Padding", 0, 20, 1, Get(c, "padding"), Set(c, "padding", TD), nil, W.PX),
        S:Dropdown("Text color", LABEL_COLOR, Get(c, "colorMode"), Set(c, "colorMode", TD)))
    S:DependsOn(S:Color("Custom text color", CGet(c, "color"), CSet(c, "color", TD), false, "Used when Text color is Custom color."),
        function() local t = c() return On() and t.colorMode == "custom" end)
    S:DependAll(On,
        S:Dropdown("Font", FontItems, Get(c, "font"), Set(c, "font", TD)),
        S:Dropdown("Outline", OUTLINES, Get(c, "outline"), Set(c, "outline", TD)))
    S = L:Section("Label Background")
    local function BgOn() local t = bg() return On() and t and t.enabled end
    S:DependsOn(S:Toggle("Background", Get(bg, "enabled"), Set(bg, "enabled", TD)), On)
    S:DependAll(BgOn,
        S:Color("Background color", CGet(bg, "color"), CSet(bg, "color", TD), true),
        S:Slider("Border size", 0, 4, 1, Get(b, "size"), Set(b, "size", TD), nil, W.PX),
        S:Dropdown("Border color", LABEL_COLOR, Get(b, "colorMode"), Set(b, "colorMode", TD)))
    S:DependsOn(S:Color("Custom border color", CGet(b, "color"), CSet(b, "color", TD), false, "Used when Border color is Custom color."),
        function() local t = b() return BgOn() and t and t.colorMode == "custom" end)
end

local function PlayersGet(l)
    return function()
        local t = l()
        return (t and type(t.players) == "table") and table.concat(t.players, ", ") or ""
    end
end

local function PlayersSet(l)
    return function(v)
        local t = l()
        if not t then return end
        local out, seen = {}, {}
        local BREAK = PR.EXTRA_BREAK or "--"
        for name in tostring(v or ""):gmatch("[^,]+") do
            name = name:gsub("^%s+", ""):gsub("%s+$", "")
            if name == BREAK then
                if #out > 0 and out[#out] ~= BREAK then out[#out + 1] = BREAK end
            elseif name ~= "" and not seen[name] then
                seen[name] = true
                out[#out + 1] = name
            end
        end
        t.players = out
        RL()
    end
end

-- the chosen players as a list: order (up / down), breaks, remove. Fixed
-- height with its own scrolling (the section layout does not change).
local LIST_ROW, LIST_ROWS = 26, 6
local function PlayerList(width, l)
    local f = CreateFrame("Frame")
    f:SetSize(width, LIST_ROW * LIST_ROWS + 20)
    GUI:CreateBackdrop(f)
    if GUI.Theme then
        GUI.Theme:Bind(f, function(_, th)
            local r, g, b = th:Color("panel")
            GUI:SetBackdropColor(f, r * 0.8, g * 0.8, b * 0.8, 0.9)
            GUI:SetBorderColor(f, th:Color("border"))
        end, "style")
    end
    local sf, child = W:ScrollArea(f)
    sf:SetPoint("TOPLEFT", 4, -4)
    sf:SetPoint("BOTTOMRIGHT", -4, 4)
    child:SetWidth(width - 8)
    local empty = W:Text(f, 11, "textDim")
    empty:SetPoint("CENTER")
    empty:SetText("No players chosen yet - target a player and use \"Add my target\" or " .. GUI.slash .. " ef.")
    f.rows = {}

    local function After()
        RL()
        GUI:NotifySettingsChanged()
    end
    local function Row(i)
        local r = f.rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, child)
        r:SetHeight(LIST_ROW - 2)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * LIST_ROW)
        r:SetPoint("TOPRIGHT", -14, -(i - 1) * LIST_ROW)
        r.bg = W:Tex(r, "BACKGROUND")
        r.bg:SetAllPoints()
        r.star = CreateFrame("Button", nil, r)
        r.star:SetSize(18, 18)
        r.star:SetPoint("LEFT", 6, 0)
        r.star.tex = r.star:CreateTexture(nil, "ARTWORK")
        r.star.tex:SetAllPoints()
        r.star.tex:SetTexture(GUI.Media.tex.star)
        r.star:SetScript("OnClick", function()
            PR:ToggleExtraFavorite(r.name)
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            GUI:NotifySettingsChanged()
        end)
        r.star:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Favorite", 1, 1, 1)
            GameTooltip:AddLine("Favorites stay on the list. Without a star a player leaves the list with the group " ..
                "when \"Remove players who leave the group\" is on.", 0.75, 0.77, 0.8, true)
            GameTooltip:Show()
        end)
        r.star:SetScript("OnLeave", GameTooltip_Hide)
        r.num = W:Text(r, 11, "textDim")
        r.num:SetPoint("LEFT", 30, 0)
        r.text = W:Text(r, 12)
        r.text:SetPoint("LEFT", 54, 0)
        r.line = W:Tex(r, "ARTWORK")
        r.line:SetHeight(1)
        r.line:SetPoint("LEFT", r.text, "RIGHT", 10, 0)
        r.line:SetPoint("RIGHT", -190, 0)
        r.remove = W:Button(r, "Remove", 70, 20, function() PR:RemoveExtraPlayer(r.index); After() end, "danger")
        r.remove:SetPoint("RIGHT", -2, 0)
        r.down = W:Button(r, "Down", 52, 20, function() PR:MoveExtraPlayer(r.index, 1); After() end)
        r.down:SetPoint("RIGHT", r.remove, "LEFT", -6, 0)
        r.up = W:Button(r, "Up", 44, 20, function() PR:MoveExtraPlayer(r.index, -1); After() end)
        r.up:SetPoint("RIGHT", r.down, "LEFT", -4, 0)
        f.rows[i] = r
        return r
    end

    function f:Refresh()
        local t = l()
        local list = (t and type(t.players) == "table") and t.players or {}
        local BREAK = PR.EXTRA_BREAK or "--"
        local cr, cg, cb = GUI.Theme:Accent()
        local n = 0
        for _, r in ipairs(self.rows) do r:Hide() end
        for i, name in ipairs(list) do
            local r = Row(i)
            r.index = i
            r.name = name
            local isBreak = name == BREAK
            if isBreak then
                r.star:Hide()
                r.num:SetText("")
                r.text:SetText("New column")
                r.text:SetTextColor(cr, cg, cb)
                r.line:SetVertexColor(cr, cg, cb, 0.35)
                r.line:Show()
            else
                n = n + 1
                r.num:SetText(n .. ".")
                r.text:SetText(name)
                r.text:SetTextColor(1, 1, 1)
                r.line:Hide()
                local fav = PR:IsExtraFavorite(name)
                r.star:Show()
                if fav then
                    r.star.tex:SetVertexColor(1, 0.82, 0.2, 1)
                else
                    r.star.tex:SetVertexColor(1, 1, 1, 0.22)
                end
            end
            r.bg:SetVertexColor(1, 1, 1, (i % 2 == 0) and 0.03 or 0)
            W:SetEnabled(r.up, i > 1)
            W:SetEnabled(r.down, i < #list)
            r:Show()
        end
        empty:SetShown(#list == 0)
        child:SetHeight(math.max(1, #list * LIST_ROW))
        if sf.ScrollTo then sf:ScrollTo(sf:GetVerticalScroll()) end
    end
    f:Refresh()
    return f
end

-- specializations of your class that show the extra frames (tip: own text
-- of another group)
local function SpecRows(S, l, on, tip)
    if GUI.isForever then return end
    local _, class = UnitClass("player")
    local list = (PR.CLASS_SPECS or {})[class or ""] or {}
    for _, sid in ipairs(list) do
        local name, icon
        if GetSpecializationInfoByID then
            local _, n, _, ic = GetSpecializationInfoByID(sid)
            name, icon = n, ic
        end
        if name then
            local label = (icon and ("|T%s:14:14:0:0:64:64:5:59:5:59|t "):format(icon) or "") .. name
            S:DependsOn(S:Toggle(label, function()
                local t = l()
                return t and type(t.specs) == "table" and t.specs[sid] and true or false
            end, function(v)
                local t = l()
                if not t then return end
                if type(t.specs) ~= "table" then t.specs = {} end
                t.specs[sid] = v and true or nil
                RL()
            end, tip or "Show the extra frames while you play this specialization. None switched on = every specialization."), on)
        end
    end
end

function XB.ExtraFrame(L, kind)
    local l = LRef(kind)
    local S = L:Section("Extra Frames")
    local function On() local t = l() return t and t.enabled end
    S:Toggle("Enable extra frames", Get(l, "enabled"), Set(l, "enabled", RL),
        "A second frame for the tanks and chosen players (own mover \"Extra Frames\" in Edit Mode).")
    PreviewToggle(S, "extra")
    S:DependAll(On,
        S:Dropdown("Show in", SHOW_IN, Get(l, "showIn"), Set(l, "showIn", RL)),
        S:Toggle("Never show yourself", Get(l, "excludeSelf"), Set(l, "excludeSelf", RL)),
        S:Toggle("Hide offline players", Get(l, "hideOffline"), Set(l, "hideOffline", RL),
            "Offline members get no extra frame (chosen players and automatic roles). Someone going on- or offline " ..
            "(or changing the role) during combat is applied after the fight - the game allows no changes in combat."))
    FrameRows(S, l, On)

    S = L:Section("Automatic Roles")
    S:DependAll(On,
        S:Toggle("Tanks", Get(l, "tanks"), Set(l, "tanks", RL), "Every member with the assigned role tank."),
        S:Toggle("Main tanks / main assists", Get(l, "mainTanks"), Set(l, "mainTanks", RL),
            "With Tanks: also members the raid leader marked as main tank or main assist."),
        S:Toggle("Healers", Get(l, "healers"), Set(l, "healers", RL), "Every member with the assigned role healer."),
        S:Toggle("Damage dealers", Get(l, "damagers"), Set(l, "damagers", RL),
            "Every member with the assigned role damage (e.g. Prescience / Ebon Might targets). Follows role changes in combat. " ..
            "A chosen player of the same role is shown twice."))

    if not GUI.isForever then
        S = L:Section("Specializations")
        SpecRows(S, l, On)
        L:Text("Show the extra frames only for the specializations switched on here (e.g. only as Augmentation). " ..
            "None switched on = every specialization; other classes sharing this profile always show them.")
    end

    S = L:Section("Chosen Players")
    S:DependsOn(S:Custom(nil, PlayerList(S:GetWidth() - 28, l), true), On)
    S:DependAll(On,
        S:Button(nil, "Add my target", function()
            local ok, why = PR:AddExtraPlayer("target")
            if not ok then
                PR:Print(why == "exists" and "This player is already on the list." or "Target a player of your group first.")
            end
            GUI:NotifySettingsChanged()
        end, "primary", "Adds your target. Also with " .. GUI.slash .. " ef (adds or removes your target - handy as a macro)."),
        S:Button(nil, "Add new column", function()
            if not PR:AddExtraBreak() then
                PR:Print("A new column needs a player before it (at most " .. ((PR.EXTRA_MAX_BLOCKS or 4) - 1) .. " breaks).")
            end
            GUI:NotifySettingsChanged()
        end, nil, "The players after it start their own column (in the wrap direction) - e.g. your Prescience targets apart from the rest."),
        S:Edit("Edit as text", PlayersGet(l), PlayersSet(l), true,
            "Names separated by commas, as the raid shows them (Name or Name-Realm); -- starts a new column. Changes apply out of combat."),
        S:Toggle("Remove players who leave the group", Get(l, "autoRemove"), Set(l, "autoRemove", RL),
            "Players without a star leave the list once they left your group or raid (or the group ends) - handy for " ..
            "one-evening players added with " .. GUI.slash .. " ef. Favorites (star) always stay. Out of combat only."),
        S:DangerButton(nil, "Clear the list", function()
            local t = l()
            if t then t.players = {} end
            RL()
        end, "Remove every chosen player from the list?"))
    S = L:Section("Extra Layout")
    S:DependAll(On,
        S:Dropdown("Growth direction", GROWTH, Get(l, "growth"), Set(l, "growth", RL)),
        S:Slider("Spacing", 0, 20, 1, Get(l, "spacing"), Set(l, "spacing", RL), nil, W.PX),
        S:Slider("Frames per column", 0, 10, 1, Get(l, "wrapAfter"), Set(l, "wrapAfter", RL), "0 (No limit) = no wrap.", W.NOLIMIT),
        S:Dropdown("Wrap direction", GROWTH, Get(l, "wrapGrowth"), Set(l, "wrapGrowth", RL),
            "Where the next column (and the chosen players after the tanks) go."),
        S:Slider("Wrap spacing", 0, 40, 1, Get(l, "wrapSpacing"), Set(l, "wrapSpacing", RL), nil, W.PX),
        S:Toggle("Place blocks separately", Get(l, "separateBlocks"), Set(l, "separateBlocks", RL),
            "The tanks and every block of chosen players (split by a new column in the list) get their own mover in " ..
            "Edit Mode and can be moved one by one. Size, growth and wrap still apply to every block."))
end

-------------------------------------------------------------------------------
-- Co-tank frames: the other tank(s), your own frame optional
-------------------------------------------------------------------------------
local SELF_POS = Items({ { "first", "First" }, { "last", "Last" }, { "sorted", "Sorted with the others" } })

function XB.CoTankFrame(L, kind)
    local l = LRef(kind)
    local S = L:Section("Co-Tank Frames")
    local function On() local t = l() return t and t.enabled end
    local function Own() local t = l() return On() and not t.excludeSelf end
    S:Toggle("Enable co-tank frames", Get(l, "enabled"), Set(l, "enabled", RL),
        "Your other tank(s) with their debuffs in an own group (own mover \"Co-Tank Frames\" in Edit Mode).")
    PreviewToggle(S, kind)
    S:DependAll(On,
        S:Dropdown("Show in", SHOW_IN, Get(l, "showIn"), Set(l, "showIn", RL)),
        S:Toggle("Only while I am a tank", Get(l, "onlyTank"), Set(l, "onlyTank", RL),
            "Shown only while your specialization is a tank specialization."),
        S:Toggle("Main tanks / main assists", Get(l, "mainTanks"), Set(l, "mainTanks", RL),
            "Also members the raid leader marked as main tank or main assist."),
        S:Toggle("Exclude self", Get(l, "excludeSelf"), Set(l, "excludeSelf", RL), "Never show your own frame here."))
    S:DependsOn(S:Dropdown("Your frame", SELF_POS, Get(l, "selfPos"), Set(l, "selfPos", RL),
        "With Exclude self off: your frame before (First) or after (Last) the other tanks, or in the group order."), Own)
    FrameRows(S, l, On)

    if not GUI.isForever then
        S = L:Section("Specializations")
        SpecRows(S, l, On, "Show the co-tank frames while you play this specialization. None switched on = every specialization.")
    end

    S = L:Section("Co-Tank Layout")
    S:DependAll(On,
        S:Dropdown("Growth direction", GROWTH, Get(l, "growth"), Set(l, "growth", RL)),
        S:Slider("Spacing", 0, 20, 1, Get(l, "spacing"), Set(l, "spacing", RL), nil, W.PX),
        S:Slider("Frames per column", 0, 6, 1, Get(l, "wrapAfter"), Set(l, "wrapAfter", RL), "0 (No limit) = no wrap.", W.NOLIMIT),
        S:Dropdown("Wrap direction", GROWTH, Get(l, "wrapGrowth"), Set(l, "wrapGrowth", RL), "Where the next column goes."),
        S:Slider("Wrap spacing", 0, 40, 1, Get(l, "wrapSpacing"), Set(l, "wrapSpacing", RL), nil, W.PX))
end

-- raid marker (the only indicator of the extra groups)
function XB.Marker(L, kind)
    local ref = LRef(kind, "icons", "raidMarker")
    local S = L:Section("Raid Marker")
    local function On() local t = ref() return t and t.enabled end
    S:Toggle("Show raid marker", Get(ref, "enabled"), Set(ref, "enabled", R))
    S:DependAll(On,
        S:Slider("Size", 6, 48, 1, Get(ref, "size"), Set(ref, "size", R), nil, W.PX),
        S:Dropdown("Anchor", PointItems, Get(ref, "point"), Set(ref, "point", R)))
    S:Skip()
    S:DependAll(On,
        S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x", R)),
        S:Slider("Offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y", R)))
end

-------------------------------------------------------------------------------
-- Boss frames: castbar + the boss's own auras
-------------------------------------------------------------------------------
local CAST_POS = Items({ { "BELOW", "Below the frame" }, { "ABOVE", "Above the frame" } })
local CAST_COLOR = Items({ { "accent", "Accent color" }, { "custom", "Custom" } })
local BOSS_DEBUFFS = Items({ { "auto", "Auto (all debuffs)" }, { "mine", "Only mine" },
                             { "all", "All" }, { "dispel", "Only dispellable" }, { "off", "Off" } })
local BOSS_BUFFS = Items({ { "auto", "Auto (off - the buff indicators show your HoTs)" }, { "all", "All buffs" },
                           { "mine", "Only mine" }, { "off", "Off" } })
local AURA_GROWTH = Items({ { "LEFT", "Left" }, { "RIGHT", "Right" }, { "UP", "Up" }, { "DOWN", "Down" }, { "CENTER", "Centered" } })

local function RA()
    if PR.SyncBossAuras then PR:SyncBossAuras() end
    if PR.QueueAuraRebuild then PR:QueueAuraRebuild() end
    PR:Refresh()
end

function XB.BossCastbar(L, kind)
    local c = LRef(kind, "castbar")
    local function On() local t = c() return t and t.enabled end
    local S = L:Section("Castbar")
    S:Toggle("Show castbar", Get(c, "enabled"), Set(c, "enabled", RL), "The boss's casts under (or above) its frame. Red = interrupted, gray = can't be interrupted.")
    S:DependAll(On,
        S:Dropdown("Position", CAST_POS, Get(c, "position"), Set(c, "position", RL)),
        S:Slider("Height", 4, 30, 1, Get(c, "height"), Set(c, "height", RL), nil, W.PX),
        S:Slider("Gap to the frame", 0, 10, 1, Get(c, "gap"), Set(c, "gap", RL), nil, W.PX),
        S:Toggle("Spell icon", Get(c, "icon"), Set(c, "icon", RL)),
        S:Toggle("Time left", Get(c, "time"), Set(c, "time", RL)),
        S:Slider("Text size", 6, 20, 1, Get(c, "textSize"), Set(c, "textSize", RL)),
        S:Dropdown("Fill color", CAST_COLOR, Get(c, "colorMode"), Set(c, "colorMode", RL)))
    S:DependsOn(S:Color("Custom fill color", CGet(c, "color"), CSet(c, "color", RL), false, "Used with fill color \"Custom\"."),
        function() local t = c() return On() and t.colorMode == "custom" end)
    S:DependsOn(S:Color("Not interruptible", CGet(c, "lockedColor"), CSet(c, "lockedColor", RL), false,
        "Color of casts you can't interrupt."), On)
    L:Text("With growth up or down the frames move apart to make room for the castbar.")
end

local function AuraRowSection(L, title, ref, on)
    local S = L:Section(title)
    S:DependAll(on,
        S:Slider("Icon size", 8, 40, 1, Get(ref, "size"), Set(ref, "size", RA), nil, W.PX),
        S:Slider("Max icons", 1, 10, 1, Get(ref, "max"), Set(ref, "max", RA)),
        S:Dropdown("Position", PointItems, Get(ref, "point"), Set(ref, "point", RA), "Point of the health bar the first icon sits on."),
        S:Dropdown("Growth", AURA_GROWTH, Get(ref, "growth"), Set(ref, "growth", RA)),
        S:Slider("Offset X", -100, 100, 1, Get(ref, "x"), Set(ref, "x", R)),
        S:Slider("Offset Y", -100, 100, 1, Get(ref, "y"), Set(ref, "y", R)))
end

function XB.BossAuras(L, kind)
    local a = LRef(kind, "auras")
    local d, b, big = LRef(kind, "auras", "debuffs"), LRef(kind, "auras", "buffs"), LRef(kind, "auras", "bigDebuffs")
    local S = L:Section("NPC Auras")
    S:Dropdown("Debuffs", BOSS_DEBUFFS, function() local t = a() return t and t.bossDebuffs or "auto" end,
        Set(a, "bossDebuffs", RA), "The mechanics on the NPC (dispellable / boss debuffs).")
    S:Dropdown("Buffs", BOSS_BUFFS, function() local t = a() return t and t.bossBuffs or "auto" end,
        Set(a, "bossBuffs", RA), "Buffs on the NPC, except the spells of your buff indicators.")
    S:Toggle("Big boss debuffs", Get(big, "enabled"), Set(big, "enabled", RA), "Boss and important debuffs as bigger icons in the middle.")
    AuraRowSection(L, "Debuff Icons", d, function() local t = d() return t and t.enabled end)
    AuraRowSection(L, "Buff Icons", b, function() local t = b() return t and t.enabled end)
    if PR.IndicatorKindSection then PR:IndicatorKindSection(L, kind) end
end

-- Healable NPCs on the Frame Auras page: the NPC choice of a row + its layout
-- (Boss.lua writes the choice into the row)
function XB.BossDebuffs(L, kind)
    local a, d = LRef(kind, "auras"), LRef(kind, "auras", "debuffs")
    local S = L:Section("Debuffs")
    S:Dropdown("Show", BOSS_DEBUFFS, function() local t = a() return t and t.bossDebuffs or "auto" end,
        Set(a, "bossDebuffs", RA), "The mechanics on the NPC (dispellable / boss debuffs).")
    AuraRowSection(L, "Debuff Layout", d, function() local t = d() return t and t.enabled end)
end

function XB.BossBuffs(L, kind)
    local a, b = LRef(kind, "auras"), LRef(kind, "auras", "buffs")
    local S = L:Section("Buffs")
    S:Dropdown("Show", BOSS_BUFFS, function() local t = a() return t and t.bossBuffs or "auto" end,
        Set(a, "bossBuffs", RA), "Buffs on the NPC, except the spells of your buff indicators.")
    AuraRowSection(L, "Buff Layout", b, function() local t = b() return t and t.enabled end)
end

-------------------------------------------------------------------------------
-- Extra frames: which auras show (e.g. only your Ebon Might)
-------------------------------------------------------------------------------
-- buff indicators on a frame group (each indicator's "Show on" tick)
function XB.KindIndicators(L, kind)
    if PR.IndicatorKindSection then PR:IndicatorKindSection(L, kind) end
end

function XB.ExtraAuras(L, kind)
    local a = LRef(kind, "auras")
    local d, big, b, pv = LRef(kind, "auras", "debuffs"), LRef(kind, "auras", "bigDebuffs"),
        LRef(kind, "auras", "buffs"), LRef(kind, "auras", "private")
    local S = L:Section("Auras on Extra Frames")
    S:Toggle("Debuffs", Get(d, "enabled"), Set(d, "enabled", RA), "The debuff icons like on the raid frames.")
    S:Toggle("Big debuffs", Get(big, "enabled"), Set(big, "enabled", RA), "Boss and important debuffs as bigger icons in the middle.")
    S:Toggle("Private auras", Get(pv, "enabled"), Set(pv, "enabled", RA))
    S:Toggle("Buff icons", Get(b, "enabled"), Set(b, "enabled", RA), "Other buffs as icons (layout: Party & Raid > Auras > Frame Auras).")

    if PR.IndicatorKindSection then PR:IndicatorKindSection(L, kind) end
    XB.ExtraAurasTip(L)
end

function XB.ExtraAurasTip(L)
    L:Text("Tip for Augmentation: create an indicator with only Ebon Might (or Prescience) and tick only \"Extra Frames\" "
        .. "under \"Show on\" - it then shows only here.")
end

-- co-tank frames: debuffs first (what a tank watches on the other tank)
function XB.CoTankAuraRows(L, kind)
    local d, big, b, pv = LRef(kind, "auras", "debuffs"), LRef(kind, "auras", "bigDebuffs"),
        LRef(kind, "auras", "buffs"), LRef(kind, "auras", "private")
    local S = L:Section("Auras on Co-Tank Frames")
    S:Toggle("Debuffs", Get(d, "enabled"), Set(d, "enabled", RA), "The debuff icons like on the raid frames.")
    S:Toggle("Big debuffs", Get(big, "enabled"), Set(big, "enabled", RA), "Boss and important debuffs as bigger icons in the middle.")
    S:Toggle("Private auras", Get(pv, "enabled"), Set(pv, "enabled", RA))
    S:Toggle("Buff icons", Get(b, "enabled"), Set(b, "enabled", RA), "Other buffs as icons (layout: Party & Raid > Auras > Frame Auras).")
end

function XB.CoTankAuras(L, kind)
    XB.CoTankAuraRows(L, kind)
    XB.KindIndicators(L, kind)
end

-------------------------------------------------------------------------------
-- Options page tab
-------------------------------------------------------------------------------
-- the auras of these frames live on one page for every group
function XB.AurasHint(L)
    L:Text("Auras and buff indicators of these frames: Party & Raid > Auras > Frame Auras.")
end

PR.optionTabs = PR.optionTabs or {}
-- "Extra Frames" tab: frames that are no party / raid layout of their own
PR.optionTabs.extras = {
    key = "extras", label = "Extra Frames", subtabs = {
        { key = "pets", label = "Pets",
          build = Tab("pets", XB.PetsFrame, "Range", "Health", "Power", "Borders", "Absorbs", "Texts", XB.Marker, "Dispel",
              XB.AurasHint) },
        { key = "boss", label = "Healable NPCs",
          build = Tab("boss", XB.BossFrame, "Health", "Power", "Borders", "Absorbs", "Texts", XB.Marker, "Dispel", XB.AurasHint) },
        { key = "extra", label = "Extra Frames",
          build = Tab("extra", XB.ExtraFrame, "Range", "Health", "Power", "Borders", "Absorbs", "Texts", "Icons", "Dispel",
              XB.AurasHint) },
        { key = "cotank", label = "Co-Tank",
          build = Tab("cotank", XB.CoTankFrame, "Range", "Health", "Power", "Borders", "Absorbs", "Texts", "Icons", "Dispel",
              XB.AurasHint) },
    },
}

-- portrait + party targets live on the Party tab, portrait + group label on
-- the Raid tab (Options.lua puts them before "Copy")
function XB.PortraitTab(L, kind)
    PreviewToggle(L:Section("Preview"))
    XB.Portrait(L, kind)
end
PR.partyExtraSubtabs = {
    { key = "portrait", label = "Portrait", build = Tab("party", XB.PortraitTab) },
    { key = "targets", label = "Party Targets",
      build = Tab("targets", XB.TargetsFrame, "Health", "Power", "Borders", "Absorbs", "Texts", XB.Marker) },
}
PR.raidExtraSubtabs = {
    { key = "portrait", label = "Portrait", build = Tab("raid", XB.PortraitTab) },
    { key = "playergroup", label = "Group Label", build = Tab(nil, XB.PlayerGroup) },
}

-------------------------------------------------------------------------------
-- Edit Mode panels
-------------------------------------------------------------------------------
local FRAME_SECTION = { pets = XB.PetsFrame, targets = XB.TargetsFrame, boss = XB.BossFrame, extra = XB.ExtraFrame,
                        cotank = XB.CoTankFrame }

function PR:ExtraEditTabs(kind)
    if kind == "playerGroup" then
        return { { key = "playergroup", label = "Group Label", build = Tab(nil, XB.PlayerGroup) } }
    end
    local frame = FRAME_SECTION[kind]
    if not frame then return nil end
    local icons
    if kind == "targets" then icons = Tab(kind, XB.Marker)
    elseif kind == "extra" or kind == "cotank" then icons = Tab(kind, "Icons", "Dispel")
    else icons = Tab(kind, XB.Marker, "Dispel") end
    local ranged = kind == "pets" or kind == "extra" or kind == "cotank"
    local list = {
        { key = "frame", label = "Frame", build = ranged and Tab(kind, frame, "Range") or Tab(kind, frame) },
        { key = "look",  label = "Style", build = Tab(kind, "Health", "Power", "Borders", "Absorbs") },
        { key = "texts", label = "Texts", build = Tab(kind, "Texts") },
        { key = "icons", label = "Icons", build = icons },
    }
    -- tabs of other files (e.g. auras) when this group carries their settings
    if kind == "boss" then
        list[#list + 1] = { key = "bossAuras", label = "Auras", build = Tab(kind, XB.BossAuras) }
    elseif kind == "extra" then
        list[#list + 1] = { key = "extraAuras", label = "Auras", build = Tab(kind, XB.ExtraAuras) }
    elseif kind == "cotank" then
        list[#list + 1] = { key = "cotankAuras", label = "Auras", build = Tab(kind, XB.CoTankAuras) }
    end
    local l = PR:L(kind)
    if l and l.auras then
        for _, fn in ipairs(PR.extraEditTabs or {}) do
            local ok, t = pcall(fn, kind)
            if ok and t then list[#list + 1] = t end
        end
    end
    return list
end

-- "Portrait" tab of the party / raid movers
PR.extraEditTabs = PR.extraEditTabs or {}
table.insert(PR.extraEditTabs, function(kind)
    if kind == "party" or kind == "raid" then
        return { key = "portrait", label = "Portrait", build = Tab(kind, XB.Portrait) }
    end
end)

-------------------------------------------------------------------------------
-- Edit Mode "Elements" list: extra groups with their own switch can be turned
-- on / off there (also while they are off). Attached groups have no element
-- of their own (they follow the party / raid frames).
-------------------------------------------------------------------------------
if GUI.RegisterOptionalMover then
    local function Optional(key, label, kind, tab, desc, attachedReason, apply)
        local l = LRef(kind)
        GUI:RegisterOptionalMover({
            key = key, label = label, category = "Party & Raid",
            desc = desc, page = "partyraid", tab = tab,
            isEnabled = function() local t = GUI.db and l() return t and t.enabled and true or false end,
            setEnabled = function(on)
                local t = l()
                if not t then return end
                t.enabled = on and true or false
                apply()
            end,
            isAvailable = function()
                if not PR:IsEnabled() then return false, "Module Party & Raid is off" end
                local reason = attachedReason and attachedReason(l())
                if reason then return false, reason end
                return true
            end,
        })
    end
    Optional("PR_boss", "Healable NPCs", "boss", "extras",
        "Encounter NPCs you have to heal (escort / heal-the-NPC fights).",
        function(t) return t and t.position == "attached" and "Attached to the party / raid frames" or nil end, RL)
    Optional("PR_extra", "Extra Frames", "extra", "extras",
        "A second frame for the tanks and chosen players.", nil, RL)
    Optional("PR_cotank", "Co-Tank Frames", "cotank", "extras",
        "Your other tank(s) with their debuffs.", nil, RL)
    Optional("PR_targets", "Party Target Frames", "targets", "party",
        "A small frame with the target of every party member.",
        function(t) return t and t.mode ~= "free" and "Attached to the party frames" or nil end, RL)
    Optional("PR_playergroup", "Player Group", "playerGroup", "raid",
        "Your raid subgroup number (raids only).", nil, TD)
end
