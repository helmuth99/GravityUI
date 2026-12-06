-------------------------------------------------------------------------------
-- GravityUI - Migration: Action Bars
--
-- Ownership: v1 had its own action bars (on by default). When they were on,
-- v1 owns the whole module and the external suite's bar data is dropped
-- (that addon module was switched off by v1 while v1's bars ran). Only when
-- v1's bars were off, the legacy_eui bars are converted.
-- Positions: both sources store { point, relPoint, x, y } relative to
-- UIParent; v2 holders use the same size formula, so offsets carry over 1:1.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

-- sizes saved with sub-pixel leftovers -> whole units
local function Round(v) return math.floor(v + 0.5) end

local BAR_KEYS = { "MainBar", "Bar2", "Bar3", "Bar4", "Bar5", "Bar6", "Bar7", "Bar8", "Bar9", "Bar10", "PetBar", "StanceBar" }
local MAX_BUTTONS = { PetBar = 10, StanceBar = 10 }
local function MaxButtons(key) return MAX_BUTTONS[key] or 12 end

-------------------------------------------------------------------------------
-- legacy_eui
-------------------------------------------------------------------------------
local EUI_VIS = {
    always = "always", never = "hidden", mouseover = "mouseover",
    in_combat = "combat", out_of_combat = "nocombat",
}
local EUI_VIS_CUSTOM = {
    in_raid = "[group:raid] show; hide",
    in_party = "[group:party,nogroup:raid] show; hide",
    solo = "[nogroup] show; hide",
    show_dragonriding = "[advflyable,flying] show; hide",
    show_not_dragonriding = "[advflyable,flying] hide; show",
}
local BORDER = { none = 0, thin = 1, normal = 2, heavy = 3, strong = 4 }
local TEXT_ANCHORS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }

local function EUIVisibility(d, key)
    local v = d.barVisibility
    if v == nil then
        if d.alwaysHidden then v = "never"
        elseif d.mouseoverEnabled then v = "mouseover"
        elseif d.combatShowEnabled then v = "in_combat"
        elseif d.combatHideEnabled then v = "out_of_combat"
        elseif key == "Bar9" or key == "Bar10" then v = "never"
        else v = "always" end
    end
    if EUI_VIS[v] then return EUI_VIS[v] end
    if EUI_VIS_CUSTOM[v] then return "custom", EUI_VIS_CUSTOM[v] end
    return "always"
end

local function EUICorner(d)
    local order = d.iconOrder
    if d.reverseIconOrder and not order then order = "reversed" end
    local vertical = (d.orientation == "vertical")
    if type(order) == "string" and order:find("^[TB]") then
        return order, true   -- corner mode: fills across first
    end
    local reversed = (order == "reversed")
    if vertical then return reversed and "BOTTOMLEFT" or "TOPLEFT" end
    local grow = d.growDirection or "up"
    local bottom = (grow == "up" or grow == "center")
    if bottom then return reversed and "BOTTOMRIGHT" or "BOTTOMLEFT" end
    return reversed and "TOPRIGHT" or "TOPLEFT"
end

local function EUIText(d, prefix, hideKey, defX, defY, defPoint, small)
    local size = H.Num(d[prefix .. "FontSize"], 12)
    if small then size = math.max(6, size - 2) end
    local anchor = d[prefix .. "Anchor"]
    local x, y = H.Num(d[prefix .. "OffsetX"], 0), H.Num(d[prefix .. "OffsetY"], 0)
    local t = { size = size }
    if hideKey then t.show = not d[hideKey] end
    if type(anchor) == "string" and TEXT_ANCHORS[anchor] then
        t.point, t.x, t.y = anchor, x, y
    else
        t.point, t.x, t.y = defPoint, defX + x, defY + y
    end
    local c = H.Color(d[prefix .. "FontColor"])
    if c then t.color = c end
    return t
end

local function ConvertEUIBar(key, d, ab, ctx)
    local small = (key == "PetBar" or key == "StanceBar")
    local b = {}
    b.enabled = d.enabled ~= false
    local count = math.min(H.Num(d.overrideNumIcons or d.numIcons, 12), MaxButtons(key))
    b.buttons = math.max(1, count)
    local rows = math.max(1, H.Num(d.overrideNumRows or d.numRows, 1))
    b.perRow = math.max(1, math.ceil(b.buttons / rows))
    local corner, acrossFirst = EUICorner(d)
    b.orientation = (d.orientation == "vertical" and not acrossFirst) and "VERTICAL" or "HORIZONTAL"
    b.growDirection = corner
    local native = small and 30 or 45
    local w = H.Num(d.buttonWidth, 0)
    local h = H.Num(d.buttonHeight, 0)
    b.width = (w > 0) and Round(w) or native
    b.height = (h > 0) and Round(h) or native
    b.spacing = H.Num(d.buttonPadding, 2)
    local vis, custom = EUIVisibility(d, key)
    b.visibility = vis
    if custom then b.visibilityCustom = custom end
    b.hidePetBattle = true
    b.hideInVehicle = key ~= "MainBar"
    b.hideMounted = d.visHideMounted and true or false
    b.hideNoTarget = d.visHideNoTarget and true or false
    b.hideNoEnemy = d.visHideNoEnemy and true or false
    b.dragShow = d.dragShow and true or false
    local alpha = H.Num(d.mouseoverAlpha, 1)
    if vis == "mouseover" then alpha = H.Num(d._savedBarAlpha, 1) end
    b.alpha = H.Clamp(alpha, 0, 1)
    local speed = H.Num(d.mouseoverSpeed, 0.15)
    b.mouseover = { fadeAlpha = 0, fadeIn = speed, fadeOut = speed, delay = 0.1, showInCombat = false }
    b.clickThrough = d.clickThrough and true or false
    b.tooltip = d.disableTooltips and "never" or "always"
    b.showEmpty = d.alwaysShowButtons ~= false
    if d.iconZoom then b.iconZoom = H.Num(d.iconZoom, 5.5) / 100 end
    local bs = 1
    if d.borderEnabled == false then bs = 0 else bs = BORDER[d.borderThickness or "thin"] or 1 end
    b.border = { size = bs }
    local bc = H.Color(d.borderColor)
    if d.borderClassColor then b.border.color = "class"
    elseif bc and (bc[1] + bc[2] + bc[3]) > 0.01 then b.border.color, b.border.customColor = "custom", bc end
    if d.bgEnabled ~= nil or d.bgColor then
        local c = H.Color(d.bgColor, true)
        b.barBg = { show = d.bgEnabled and true or false }
        if c then b.barBg.color, b.barBg.alpha = { c[1], c[2], c[3] }, c[4] end
    end
    b.hotkey = EUIText(d, "keybind", "hideKeybind", -1, -3, "TOPRIGHT", small)
    b.macro = EUIText(d, "macro", "hideMacroText", 0, 4, "BOTTOM", small)
    b.count = EUIText(d, "count", nil, -1, 4, "BOTTOMRIGHT")
    if d.hideChargeCount and d.hideStackCount and d.hideItemCount then b.count.show = false end
    if small then b.macro.show = false b.count.show = false end
    b.cooldown = { size = H.Num(d.cooldownFontSize, 12), x = H.Num(d.cooldownTextXOffset, 0), y = H.Num(d.cooldownTextYOffset, 0) }
    local cc = H.Color(d.cooldownTextColor)
    if cc then b.cooldown.color = cc end
    if key == "MainBar" then
        if type(d.paging) == "table" then b.paging = U.DeepCopy(d.paging) end
        if d.disableFormPaging ~= nil then b.disableFormPaging = d.disableFormPaging and true or false end
        if d.disableSkyridingPaging ~= nil then b.disableSkyridingPaging = d.disableSkyridingPaging and true or false end
    end
    ab.bars[key] = b
    ctx:Mapped("actionbars", "bars." .. key, "actionbars.bars." .. key)
    if d.buttonShape and d.buttonShape ~= "none" then
        ctx:Unmapped("actionbars", "bars." .. key .. ".buttonShape", "button shapes are not supported")
    end
    if type(d.advancedFadeConditions) == "table" and next(d.advancedFadeConditions) then
        ctx:Unmapped("actionbars", "bars." .. key .. ".advancedFadeConditions", "no equivalent")
    end
    return d.outOfRangeColoring and H.Color(d.outOfRangeColor) or nil
end

local function FromEUI(eui, out, ctx)
    local d = eui:Module("EllesmereUIActionBars")
    if type(d) ~= "table" then return end
    local ab = H.Section(out, "actionbars")
    ab.bars = ab.bars or {}
    local bars = type(d.bars) == "table" and d.bars or {}
    local barPos = type(d.barPositions) == "table" and d.barPositions or {}
    local range
    for _, key in ipairs(BAR_KEYS) do
        local src = type(bars[key]) == "table" and bars[key] or nil
        if src or barPos[key] then
            range = ConvertEUIBar(key, src or {}, ab, ctx) or range
        end
    end
    if range then
        ab.global = ab.global or {}
        ab.global.rangeColoring = true
        ab.global.rangeColor = range
    end
    -- micro menu / bag bar: visibility only (their position belongs to Blizzard Edit Mode there)
    for src, dst in pairs({ MicroBar = "micro", BagBar = "bags" }) do
        local s = bars[src]
        if type(s) == "table" and s.barVisibility then
            local vis = EUIVisibility(s, src)
            ab[dst] = { visibility = (vis == "custom") and "always" or vis, alpha = H.Clamp(H.Num(s.mouseoverAlpha, 1), 0, 1) }
            ctx:Mapped("actionbars", "bars." .. src .. ".barVisibility", "actionbars." .. dst .. ".visibility")
        end
    end
    for _, k in ipairs({ "EncounterBar", "QueueStatus", "XPBar", "RepBar", "FavorBar" }) do
        if bars[k] or barPos[k] then ctx:Unmapped("actionbars", k, "no equivalent element") end
    end
    -- global font / outline come from the theme migrator; text outline stays OUTLINE
    ab.global = ab.global or {}
    ab.global.font = ""
    ab.global.fontOutline = "OUTLINE"
    ab.global.abbreviateKeys = true

    -- positions
    local pos = type(d.barPositions) == "table" and d.barPositions or {}
    local function Place(srcKey, moverKey)
        local p = pos[srcKey]
        if type(p) ~= "table" then return end
        local x, y = H.Num(p.x, 0), H.Num(p.y, 0)
        if (p.point or "CENTER") == "CENTER" and x == 0 and y == 0 then return end   -- "no position"
        ctx:SetMover(out, moverKey, ctx:Pos("eui", p.point, "UIParent", p.relPoint, x, y))
        ctx:Mapped("actionbars", "barPositions." .. srcKey, "movers." .. moverKey)
    end
    for _, key in ipairs(BAR_KEYS) do Place(key, "AB_" .. key) end
    Place("ExtraActionButton", "AB_ExtraAbilities")
end

-------------------------------------------------------------------------------
-- v1
-------------------------------------------------------------------------------
local function Bar(cols, rows, size, alwaysShow, enabled)
    return { enabled = enabled ~= false, alwaysShow = alwaysShow, columns = cols, rows = rows,
             buttonWidth = size, buttonHeight = size, spacing = 1, orientation = "horizontal" }
end
local V1_BARS = {
    MainBar = Bar(12, 1, 36, true), Bar2 = Bar(6, 2, 30, false), Bar3 = Bar(6, 2, 30, false),
    Bar4 = Bar(12, 1, 36, true), Bar5 = Bar(12, 1, 36, true), Bar6 = Bar(2, 6, 34, false),
    Bar7 = Bar(2, 2, 34, false), Bar8 = Bar(12, 1, 36, true), Bar9 = Bar(2, 6, 34, false),
    Bar10 = Bar(12, 1, 36, true, false), StanceBar = Bar(10, 1, 20, false), PetBar = Bar(5, 2, 32, false),
    MicroBar = { alwaysShow = false }, BagBar = { alwaysShow = false }, ExtraAbilities = { alwaysShow = true },
    extraActionButton = { alwaysShow = true, hideArtwork = true },
    zoneAbility = { alwaysShow = true, hideArtwork = true, mirrorExtraKeybind = true },
}
local V1_GLOBAL = {
    countFontSize = 10, usabilityIndicator = true, macroNameFontSize = 8, keybindColor = { 0.87, 0.87, 0.87, 1 },
    macroNameOffsetY = 1, showKeybinds = true, showKeybindText = true, countOffsetY = 1, hideEmptyKeybinds = false,
    keybindAnchor = "TOPRIGHT", keybindOffsetX = 0, hideEmptySlots = false, keybindOffsetY = -1, showCounts = true,
    countOffsetX = 0, showBorders = true, countColor = { 1, 1, 1, 1 }, backdropAlpha = 0.3, usabilityDesaturate = true,
    showBackdrop = true, macroNameOffsetX = 0, countAnchor = "BOTTOMRIGHT", macroNameAnchor = "BOTTOM", iconZoom = 0.06,
    showMacroNames = true, keybindFontSize = 9, macroNameColor = { 0.71, 0.71, 0.71, 1 }, lockModifier = "shift",
    cooldownFontSize = 12, cooldownTextXOffset = 0, cooldownTextYOffset = 0, cooldownTextColor = { 1, 1, 1 },
    cooldownFitToButton = true, procGlowStyle = "border", procGlowColor = { 1, 0.8, 0, 1 },
    outOfRangeColoring = true, outOfRangeColor = { 0.8, 0.1, 0.1 },
}
local V1_FADE = { enabled = true, fadeOutAlpha = 0, fadeOutDuration = 0.3, linkBars1to8 = false,
                  fadeInDuration = 0.1, fadeOutDelay = 0.5, alwaysShowInCombat = false }

local GLOW = { none = false, modern = "proc", gcd = "proc", border = "pixel", pixel = "pixel",
               abg = "button", classic = "button", shine = "autocast" }

local function V1Pos(ctx, out, moverKey, p)
    if type(p) ~= "table" then return false end
    local point = p.point or p[1]
    local relPoint = p.relativePoint or p.relPoint or p[2] or point
    local x, y = H.Num(p.x or p[3], 0), H.Num(p.y or p[4], 0)
    if not point then return false end
    ctx:SetMover(out, moverKey, ctx:Pos("v1", point, "UIParent", relPoint, x, y))
    return true
end

local function FromV1(v1, out, ctx)
    local src = type(v1.actionbars) == "table" and v1.actionbars or {}
    if src.enabled == false then
        ctx:Unmapped("actionbars", "v1 actionbars", "v1 action bars were off - external bars kept")
        return
    end
    -- v1 owns the module: drop what the legacy_eui converter wrote
    out.actionbars = {}
    for _, key in ipairs(BAR_KEYS) do H.Section(out, "movers")["AB_" .. key] = nil end
    for _, k in ipairs({ "AB_ExtraAbilities", "AB_VehicleLeave", "AB_MicroBar", "AB_BagBar" }) do out.movers[k] = nil end

    local ab = out.actionbars
    ab.bars = {}
    local g = H.V1(src.global, V1_GLOBAL)
    local fade = H.V1(src.fade, V1_FADE)
    local srcBars = type(src.bars) == "table" and src.bars or {}
    local mouseover = { fadeAlpha = H.Clamp(fade.fadeOutAlpha, 0, 1) or 0, fadeIn = H.Num(fade.fadeInDuration, 0.1),
                        fadeOut = H.Num(fade.fadeOutDuration, 0.3), delay = H.Num(fade.fadeOutDelay, 0.5),
                        showInCombat = fade.alwaysShowInCombat and true or false }

    local function Text(show, size, point, x, y, color)
        return { show = show and true or false, size = H.Num(size, 10), point = point, x = H.Num(x, 0), y = H.Num(y, 0),
                 color = H.Color(color) }
    end

    for _, key in ipairs(BAR_KEYS) do
        local d = H.V1(srcBars[key], V1_BARS[key])
        local b = {}
        b.enabled = d.enabled ~= false
        b.buttons = math.max(1, math.min(H.Num(d.visibleButtons, MaxButtons(key)), MaxButtons(key)))
        local vertical = d.orientation == "vertical"
        b.orientation = vertical and "VERTICAL" or "HORIZONTAL"
        b.perRow = math.max(1, H.Num(vertical and d.rows or d.columns, 12))
        b.width = H.Num(d.buttonWidth, 36)
        b.height = H.Num(d.buttonHeight, 36)
        b.spacing = H.Num(d.spacing, 1)
        if d.growDirection then b.growDirection = d.growDirection end
        if fade.enabled and not d.alwaysShow then
            b.visibility = "mouseover"
            b.mouseover = U.DeepCopy(mouseover)
        else
            b.visibility = "always"
        end
        local small = (key == "PetBar" or key == "StanceBar")
        local hotkey = Text(g.showKeybinds and g.showKeybindText, g.keybindFontSize, g.keybindAnchor,
                            g.keybindOffsetX, g.keybindOffsetY, g.keybindColor)
        hotkey.hideEmpty = g.hideEmptyKeybinds and true or false
        b.hotkey = hotkey
        b.macro = Text(g.showMacroNames and not small, g.macroNameFontSize, g.macroNameAnchor,
                       g.macroNameOffsetX, g.macroNameOffsetY, g.macroNameColor)
        b.count = Text(g.showCounts and not small, g.countFontSize, g.countAnchor, g.countOffsetX, g.countOffsetY, g.countColor)
        b.cooldown = { text = true, size = H.Num(g.cooldownFontSize, 12), x = H.Num(g.cooldownTextXOffset, 0),
                       y = H.Num(g.cooldownTextYOffset, 0), color = H.Color(g.cooldownTextColor),
                       fit = g.cooldownFitToButton and true or false }
        b.iconZoom = H.Num(g.iconZoom, 0.06)
        b.backdrop = { show = g.showBackdrop and true or false, alpha = H.Clamp(g.backdropAlpha, 0, 1) or 0.3 }
        b.border = { size = g.showBorders and 1 or 0 }
        b.showEmpty = not g.hideEmptySlots
        ab.bars[key] = b
        if V1Pos(ctx, out, "AB_" .. key, d.position) then
            ctx:Mapped("actionbars", "bars." .. key .. ".position", "movers.AB_" .. key)
        end
    end
    ctx:Mapped("actionbars", "bars.* (layout, visibility, fade)", "actionbars.bars.*")
    ctx:Mapped("actionbars", "global (keybind / macro / count / cooldown texts, zoom, backdrop, borders)", "actionbars.bars.*")

    -- special elements
    local micro = H.V1(srcBars.MicroBar, V1_BARS.MicroBar)
    local bags = H.V1(srcBars.BagBar, V1_BARS.BagBar)
    ab.micro = { visibility = (fade.enabled and not micro.alwaysShow) and "mouseover" or "always", mouseover = U.DeepCopy(mouseover) }
    ab.bags = { visibility = (fade.enabled and not bags.alwaysShow) and "mouseover" or "always", mouseover = U.DeepCopy(mouseover) }
    V1Pos(ctx, out, "AB_MicroBar", micro.position)
    V1Pos(ctx, out, "AB_BagBar", bags.position)
    local extraPos = srcBars.ExtraAbilities and srcBars.ExtraAbilities.position
        or (srcBars.extraActionButton and srcBars.extraActionButton.position)
    V1Pos(ctx, out, "AB_ExtraAbilities", extraPos)
    V1Pos(ctx, out, "AB_VehicleLeave", srcBars.VehicleLeave and srcBars.VehicleLeave.position)
    local eab = H.V1(srcBars.extraActionButton, V1_BARS.extraActionButton)
    local zone = H.V1(srcBars.zoneAbility, V1_BARS.zoneAbility)
    ab.extra = { hideArtwork = eab.hideArtwork and true or false, zoneHideArtwork = zone.hideArtwork and true or false,
                 mirrorKeybind = zone.mirrorExtraKeybind and true or false }
    ctx:Mapped("actionbars", "bars.MicroBar/BagBar/ExtraAbilities/VehicleLeave", "actionbars.micro/bags/extra + movers")
    if srcBars.zoneAbility and srcBars.zoneAbility.position then
        ctx:Unmapped("actionbars", "bars.zoneAbility.position", "GravityUI moves extra action + zone ability together")
    end

    -- module-wide settings
    local gl = {}
    gl.font = ""
    gl.fontOutline = "OUTLINE"
    gl.rangeColoring = g.outOfRangeColoring and true or false
    gl.rangeColor = H.Color(g.outOfRangeColor)
    gl.usableColoring = g.usabilityIndicator and true or false
    gl.desaturateUnusable = g.usabilityDesaturate and true or false
    gl.lockModifier = g.lockModifier or "shift"
    gl.linkMouseover = fade.linkBars1to8 and true or false
    local style = GLOW[g.procGlowStyle or "border"]
    if style == false then
        gl.glow = { enabled = false }
    else
        gl.glow = { enabled = true, style = style or "proc", colorMode = "custom", color = H.Color(g.procGlowColor) }
    end
    ab.global = gl
    ctx:Mapped("actionbars", "global (range, usability, lock modifier, proc glow, fade link)", "actionbars.global")
    if src.skinDominos or src.skinBartender4 then
        ctx:Unmapped("actionbars", "skinDominos/skinBartender4", "skinning other bar addons is not part of GravityUI")
    end
    if g.showGloss then ctx:Unmapped("actionbars", "global.showGloss", "no gloss in GravityUI") end
end

GUI:RegisterMigrator("actionbars", {
    label = "Action Bars",
    order = 20,
    available = function() return GUI.defaults.profile.actionbars ~= nil end,
    replacesAddons = { "EllesmereUIActionBars" },
    fromEUI = FromEUI,
    fromV1 = FromV1,
})
