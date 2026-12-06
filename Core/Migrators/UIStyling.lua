-------------------------------------------------------------------------------
-- GravityUI - Migration: UI Styling
--
--   v1         : styling.* (v1 UI Styling: Game Menu, Static Popups, Ready
--                Check, Keystone, Loot, Loot Rolls, Loot History, Chat
--                Bubbles, ...) and uiimprovements.character (Character
--                Panel). v1 stores only changed values; its defaults are
--                merged in first. v1's "don't use theme color" switches
--                become the per-window overrides. v1 runs second and wins.
--   legacy_eui : the suite's Blizzard skin addon (read only): window
--                switches, global window look, popups & menus, chat bubbles.
--                Its account-wide keys sit in the root of its database; the
--                kill switch and the chat bubbles are per profile. Only read
--                while that addon actually ran.
--
-- Writes the "uistyling" section (and modules.UIStyling).
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H

local SRC = "EllesmereUIBlizzardSkin"
local R = "uistyling"

local function Bool(v) return v and true or false end

local function Color4(c, fallback)
    local col = H.Color(c, true) or (fallback and { fallback[1], fallback[2], fallback[3], fallback[4] })
    if col then col[4] = col[4] or 1 end
    return col
end

local function Win(us, key)
    us.windows = type(us.windows) == "table" and us.windows or {}
    local w = us.windows[key]
    if type(w) ~= "table" then
        w = {}
        us.windows[key] = w
    end
    return w
end

-------------------------------------------------------------------------------
-- v1
-------------------------------------------------------------------------------
-- v1 defaults (core/defaults.lua, styling.*)
local V1_COLORS = { disableThemeColorBackground = false, customBackgroundColor = { 0.1, 0.1, 0.1, 0.95 },
                    disableThemeColorFont = false, customFontColor = { 1, 1, 1, 1 } }
local V1_POPUPS = { enabled = true, disableThemeColorBackground = false, customBackgroundColor = { 0.07, 0.07, 0.07, 0.97 },
                    disableThemeColorFont = false, customFontColor = { 1, 1, 1, 1 }, hideBorder = false,
                    disableThemeColorBorder = false, customBorderColor = { 1, 1, 1, 1 } }
local V1_BUBBLES = { enabled = true, fontSize = 8, fontOutline = "OUTLINE" }
local V1_OUTLINE = { NONE = "", OUTLINE = "OUTLINE", THICKOUTLINE = "THICKOUTLINE", MONOCHROME = "" }

local function WithDefaults(raw, defaults)
    local s = H.V1(type(raw) == "table" and raw or {}, defaults)
    return s
end

-- v1 "don't use theme color" switches -> per-window overrides
local function V1Override(w, s)
    local o
    if s.disableThemeColorBackground then
        o = o or {}
        o.bg = true
        o.bgColor = Color4(s.customBackgroundColor, { 0.1, 0.1, 0.1, 0.95 })
    end
    if s.disableThemeColorFont then
        o = o or {}
        o.text = true
        o.textColor = Color4(s.customFontColor, { 1, 1, 1, 1 })
    end
    if s.hideBorder then
        o = o or {}
        o.border = "none"
    elseif s.disableThemeColorBorder then
        o = o or {}
        o.border = "custom"
        o.borderColor = Color4(s.customBorderColor, { 1, 1, 1, 1 })
    end
    if o then w.override = o end
end

local function IsWhite(c)
    local col = H.Color(c)
    return not col or (col[1] >= 0.99 and col[2] >= 0.99 and col[3] >= 0.99)
end

local function V1Pos(ctx, p)
    if type(p) ~= "table" then return nil end
    local point = p.point or p[1]
    if type(point) ~= "string" then return nil end
    local rel = p.relPoint or p.relativePoint or p[2] or point
    return ctx:Pos("v1", point, "UIParent", rel, H.Num(p.x or p[3], 0), H.Num(p.y or p[4], 0))
end

local V1_GAMEMENU = { enabled = true, showGravityButton = true, buttonFontSize = 14, disableThemeColorBackground = false,
                      customBackgroundColor = { 0.1, 0.1, 0.1, 0.95 }, disableThemeColorFont = true,
                      customFontColor = { 1, 1, 1, 1 } }
local V1_READY = { useDefaultPosition = true, disableThemeColorBackground = false, customBackgroundColor = { 0.1, 0.1, 0.1, 0.95 },
                   disableThemeColorFont = false, customFontColor = { 1, 1, 1, 1 } }
local V1_KEYSTONE = { enabled = true, disableThemeColorBackground = false, customBackgroundColor = { 0.1, 0.1, 0.1, 0.95 },
                      disableThemeColorFont = false, customFontColor = { 1, 1, 1, 1 } }
local V1_LOOT = { enabled = true, lootUnderMouse = false, showTransmogMarkers = true, disableThemeColorBackground = false,
                  customBackgroundColor = { 0.1, 0.1, 0.1, 0.95 }, disableThemeColorFont = false, customFontColor = { 1, 1, 1, 1 } }
local V1_LOOTROLL = { enabled = true, growDirection = "DOWN", spacing = 6, maxFrames = 4, width = 320, height = 40, timerHeight = 8,
                      texture = "Gravity Normal", enableBackgroundColor = false, backgroundColor = { 0, 0, 0, 0.5 },
                      nameFont = "Gravity", nameFontSize = 12, nameFontOutline = "OUTLINE", nameFontColor = { 1, 1, 1, 1 } }
local V1_LOOTRESULTS = { enabled = true, disableThemeColorBackground = false, customBackgroundColor = { 0.1, 0.1, 0.1, 0.95 },
                         disableThemeColorFont = false, customFontColor = { 1, 1, 1, 1 } }
local ROLL_OUTLINE = { NONE = "", [""] = "", OUTLINE = "OUTLINE", THICKOUTLINE = "THICKOUTLINE" }
local V1_INSTANCE = { enabled = true, disableThemeColorBackground = false, customBackgroundColor = { 0.1, 0.1, 0.1, 0.95 },
                      disableThemeColorBorder = false, customBorderColor = { 1, 1, 1, 1 } }
local V1_ALERTS = { enabled = true, alertPosition = { point = "CENTER", relPoint = "CENTER", x = -294.17, y = -86.67 },
                    alertGrowDirection = "UP", toastGrowDirection = "DOWN", alertYOffset = 0, toastYOffset = 0,
                    disableThemeColorBackground = false, customBackgroundColor = { 0.1, 0.1, 0.1, 0.95 },
                    disableThemeColorFont = false, customFontColor = { 1, 1, 1, 1 } }
local V1_XPREP = { enabled = true, width = 500, height = 14, texture = "Gravity", fontSize = 10, fontOutline = "OUTLINE",
                   showXP = true, showRep = true, mouseover = false, alwaysHide = false, alwaysShowText = false,
                   strata = "MEDIUM", xpColor = { 0.6, 0, 0.6, 1 }, restedColor = { 0, 0.4, 0.9, 1 },
                   repColor = { 0, 0.6, 0.1, 1 }, position = { point = "BOTTOM", relativePoint = "BOTTOM", x = 0, y = 0 } }
-- v1 uiimprovements.character defaults
local V1_CHAR = {
    enabled = true, inspectEnabled = true, panelScale = 0.85, useThemeBackground = true,
    panelBgColor = { 0.129, 0.129, 0.129, 0.85 }, panelOpacity = 95, showItemName = true, showItemLevel = true,
    showEnchants = true, showGems = true, showDurability = false, showBackdrops = true, backdropFixedColor = false,
    backdropColor = { 0, 0, 0, 0.4 }, showTooltips = true, secondaryStatFormat = "both", slotTextSize = 12,
    headerTextSize = 14, statsTextSize = 12, statsTextColor = { 0.953, 0.957, 0.965 }, headerClassColor = false,
    headerColor = { 0, 0.573, 0.988, 1 }, enchantClassColor = false, enchantTextColor = { 0, 0.573, 0.988, 1 },
    noEnchantTextColor = { 0.5, 0.5, 0.5 }, upgradeTrackColor = { 0.98, 0.6, 0.35, 1 },
}

-- extra per-window converters: fn(v1, styling, us, ctx, out)
local V1_WINDOWS = {
    -- game menu
    function(_, styling, us, ctx, out)
        local s = WithDefaults(styling.gamemenu, V1_GAMEMENU)
        local w = Win(us, "gamemenu")
        w.style = s.enabled and "gravity" or "off"
        w.showButton = Bool(s.showGravityButton)
        w.buttonFontSize = H.Clamp(s.buttonFontSize, 8, 24) or 14
        -- v1 defaults to its own white font color: only a real color becomes an override
        if s.disableThemeColorFont and IsWhite(s.customFontColor) then s.disableThemeColorFont = false end
        V1Override(w, s)
        ctx:Mapped(R, "styling.gamemenu.*", "uistyling.windows.gamemenu (style, showButton, buttonFontSize, overrides)")
    end,
    -- ready check
    function(_, styling, us, ctx, out)
        local s = WithDefaults(styling.readyCheck, V1_READY)
        local w = Win(us, "readycheck")
        w.style = (styling.skinReadyCheck == false) and "off" or "gravity"
        V1Override(w, s)
        -- the ready check position belongs to the Frame Mover (window ReadyCheckFrame)
        local p = styling.readyCheckPosition
        if not s.useDefaultPosition and type(p) == "table" then
            local point = p.point or p[1]
            local rel = p.relativePoint or p.relPoint or p[2] or point
            local x, y = H.Num(p.x or p[3]), H.Num(p.y or p[4])
            local fm = H.Section(out, "framemover")
            fm.positions = type(fm.positions) == "table" and fm.positions or {}
            if type(point) == "string" and x and y and not fm.positions.ReadyCheckFrame then
                fm.positions.ReadyCheckFrame = { point = point, relPoint = rel,
                    x = ctx:Snap(ctx:Scale(x, "v1")), y = ctx:Snap(ctx:Scale(y, "v1")) }
                if fm.remember == nil then fm.remember = true end
                ctx:Mapped(R, "styling.readyCheckPosition", "framemover.positions.ReadyCheckFrame")
            end
        end
        ctx:Mapped(R, "styling.skinReadyCheck / readyCheck.*", "uistyling.windows.readycheck (style, overrides)")
    end,
    -- keystone
    function(_, styling, us, ctx, out)
        local s = WithDefaults(styling.keystone, V1_KEYSTONE)
        local w = Win(us, "keystone")
        w.style = s.enabled and "gravity" or "off"
        V1Override(w, s)
        ctx:Mapped(R, "styling.keystone.*", "uistyling.windows.keystone (style, overrides)")
    end,
    -- loot window
    function(_, styling, us, ctx, out)
        local s = WithDefaults(styling.loot, V1_LOOT)
        local w = Win(us, "loot")
        w.style = s.enabled and "gravity" or "off"
        w.transmogMarkers = Bool(s.showTransmogMarkers)
        V1Override(w, s)
        ctx:Mapped(R, "styling.loot.enabled/showTransmogMarkers/colors", "uistyling.windows.loot")
        if type(styling.loot) == "table" and styling.loot.position then
            ctx:Unmapped(R, "styling.loot.position", "the loot window position belongs to Blizzard's Edit Mode")
        end
        if s.lootUnderMouse then
            ctx:Unmapped(R, "styling.loot.lootUnderMouse", "account-wide game setting: UI Styling > Loot Window > Open at mouse")
        end
    end,
    -- loot rolls
    function(_, styling, us, ctx, out)
        local s = WithDefaults(styling.lootRoll, V1_LOOTROLL)
        local w = Win(us, "lootroll")
        w.style = s.enabled and "gravity" or "off"
        w.width = H.Clamp(s.width, 240, 420) or 320
        w.timerHeight = H.Clamp(s.timerHeight, 2, 14) or 8
        w.timerTexture = (s.texture and s.texture ~= "Gravity Normal" and H.Media(s.texture)) or ""
        local face = H.Font(s.nameFont)
        w.nameFont = (face and face ~= "Gravity") and face or ""
        w.nameFontSize = H.Clamp(s.nameFontSize, 8, 24) or 12
        w.nameOutline = ROLL_OUTLINE[s.nameFontOutline or ""] or "OUTLINE"
        w.growth = s.growDirection == "UP" and "UP" or "DOWN"
        w.spacing = H.Clamp(s.spacing, 0, 30) or 6
        local o
        if s.enableBackgroundColor then
            o = { bg = true, bgColor = Color4(s.backgroundColor, { 0, 0, 0, 0.5 }) }
        end
        if not IsWhite(s.nameFontColor) then
            o = o or {}
            o.text = true
            o.textColor = Color4(s.nameFontColor, { 1, 1, 1, 1 })
        end
        if o then w.override = o end
        local pos = V1Pos(ctx, type(styling.lootRoll) == "table" and styling.lootRoll.position)
        if pos then
            ctx:SetMover(out, "LootRolls", pos)
            w.ownPosition = true
            ctx:Mapped(R, "styling.lootRoll.position", "movers.LootRolls + lootroll.ownPosition (approximate: GravityUI anchors the stack edge)")
        end
        ctx:Mapped(R, "styling.lootRoll.*", "uistyling.windows.lootroll")
        ctx:Unmapped(R, "lootRoll.height / maxFrames", "Blizzard's roll frames keep their height and count")
    end,
    -- loot roll results
    function(_, styling, us, ctx)
        local s = WithDefaults(styling.lootResults, V1_LOOTRESULTS)
        local w = Win(us, "loothistory")
        w.style = s.enabled and "gravity" or "off"
        V1Override(w, s)
        ctx:Mapped(R, "styling.lootResults.*", "uistyling.windows.loothistory (style, overrides)")
    end,
    -- group finder (v1 "Instance Frames")
    function(_, styling, us, ctx)
        local s = WithDefaults(styling.instanceFrames, V1_INSTANCE)
        local w = Win(us, "lfg")
        w.style = s.enabled and "gravity" or "off"
        V1Override(w, s)
        ctx:Mapped(R, "styling.instanceFrames.*", "uistyling.windows.lfg (style, overrides)")
    end,
    -- encounter power bar + widget containers
    function(_, styling, us, ctx, out)
        local w = Win(us, "powerbar")
        local pb = type(styling.powerBar) == "table" and styling.powerBar or {}
        w.replaceBar = pb.enabled ~= false
        local pos = V1Pos(ctx, pb.position or { point = "TOP", relPoint = "TOP", x = 0, y = -100 })
        if pos and w.replaceBar then
            ctx:SetMover(out, "EncounterPowerBar", pos)
            w.barPosition = "own"
        end
        local WIDGETS = {
            { "widgetPowerBar", "widgetPowerMove", "widgetPowerScale", "WidgetPowerBar", { "TOP", "TOP", 0, -200 } },
            { "widgetBelowMinimap", "belowMinimapMove", "belowMinimapScale", "WidgetBelowMinimap", { "TOPRIGHT", "TOPRIGHT", -200, -350 } },
            { "widgetTopCenter", "topCenterMove", "topCenterScale", "WidgetTopCenter", { "TOP", "TOP", 0, -200 } },
        }
        for _, d in ipairs(WIDGETS) do
            local v = type(styling[d[1]]) == "table" and styling[d[1]] or {}
            w[d[2]] = v.enabled ~= false
            local scale = H.Clamp(v.scale, 0.5, 2) or 1
            w[d[3]] = scale
            local p = type(v.position) == "table" and v.position or { point = d[5][1], relPoint = d[5][2], x = d[5][3], y = d[5][4] }
            -- v1 stored container-scaled offsets
            local sp = { point = p.point or p[1], relPoint = p.relPoint or p.relativePoint or p[2],
                         x = (H.Num(p.x or p[3], 0)) * scale, y = (H.Num(p.y or p[4], 0)) * scale }
            local mp = w[d[2]] and V1Pos(ctx, sp)
            if mp then ctx:SetMover(out, d[4], mp) end
        end
        ctx:Mapped(R, "styling.powerBar / widgetPowerBar / widgetBelowMinimap / widgetTopCenter",
            "uistyling.windows.powerbar + movers (approximate: GravityUI anchors the container top)")
    end,
    -- alerts & toasts
    function(_, styling, us, ctx, out)
        local s = WithDefaults(styling.alerts, V1_ALERTS)
        local w = Win(us, "alerts")
        w.style = s.enabled and "gravity" or "off"
        V1Override(w, s)
        w.alertGrowth = s.alertGrowDirection == "DOWN" and "DOWN" or "UP"
        w.toastGrowth = s.toastGrowDirection == "UP" and "UP" or "DOWN"
        w.alertYOffset = H.Clamp(s.alertYOffset, -400, 400) or 0
        w.toastYOffset = H.Clamp(s.toastYOffset, -400, 400) or 0
        local ap = V1Pos(ctx, s.alertPosition)
        if ap then
            ctx:SetMover(out, "Alerts", ap)
            w.customPosition = true
        end
        local tp = V1Pos(ctx, type(styling.alerts) == "table" and styling.alerts.toastPosition)
        if tp then ctx:SetMover(out, "Toasts", tp) end
        ctx:Mapped(R, "styling.alerts.*", "uistyling.windows.alerts + movers Alerts / Toasts")
    end,
    -- XP / reputation bar
    function(v1, styling, us, ctx, out)
        local s = WithDefaults(styling.xpRep, V1_XPREP)
        local w = Win(us, "xprep")
        w.style = s.enabled and "gravity" or "off"
        w.width = H.Clamp(s.width, 100, 1000) or 500
        w.height = H.Clamp(s.height, 2, 50) or 14
        w.fontSize = H.Clamp(s.fontSize, 6, 32) or 10
        w.fontOutline = ROLL_OUTLINE[s.fontOutline or ""] or "OUTLINE"
        w.texture = (s.texture and s.texture ~= "Gravity" and H.Media(s.texture)) or ""
        w.showXP, w.showRep = Bool(s.showXP), Bool(s.showRep)
        w.visibility = s.alwaysHide and "hidden" or (s.mouseover and "mouseover" or "always")
        w.textMode = s.alwaysShowText and "always" or "hover"
        local STRATA = { BACKGROUND = 1, LOW = 1, MEDIUM = 1, HIGH = 1, DIALOG = 1, FULLSCREEN = 1, FULLSCREEN_DIALOG = 1, TOOLTIP = 1 }
        w.strata = STRATA[s.strata] and s.strata or "MEDIUM"
        w.xpColor = Color4(s.xpColor, { 0.6, 0, 0.6, 1 })
        w.restedColor = Color4(s.restedColor, { 0, 0.4, 0.9, 1 })
        w.repColor = Color4(s.repColor, { 0, 0.6, 0.1, 1 })
        local ui = type(v1.uiimprovements) == "table" and v1.uiimprovements or {}
        w.hideBlizzard = (ui.hideXPBar or ui.hideReputationBar) and true or false
        local pos = V1Pos(ctx, s.position)
        if pos then ctx:SetMover(out, "XPRep", pos) end
        ctx:Mapped(R, "styling.xpRep.* + uiimprovements.hideXPBar/hideReputationBar", "uistyling.windows.xprep + movers.XPRep")
    end,
    -- character panel + inspect (v1: uiimprovements.character)
    function(v1, _, us, ctx)
        local ui = type(v1.uiimprovements) == "table" and v1.uiimprovements or {}
        local raw = type(ui.character) == "table" and ui.character or {}
        local s = WithDefaults(raw, V1_CHAR)
        local c, i = Win(us, "character"), Win(us, "inspect")
        c.style = s.enabled and "gravity" or "off"
        i.style = s.inspectEnabled and "gravity" or "off"
        if raw.panelScale ~= nil then
            local sc = H.Clamp((H.Num(raw.panelScale, 0.85)) * 1.3, 0.5, 1.5)
            c.panelScale, i.panelScale = sc, sc
            ctx:Mapped(R, "character.panelScale (x1.3 like v1)", "uistyling.windows.character/inspect.panelScale")
        end
        if not s.useThemeBackground then
            local bc = Color4(s.panelBgColor, { 0.129, 0.129, 0.129, 0.85 })
            bc[4] = H.Clamp((H.Num(s.panelOpacity, 95)) / 100, 0, 1)
            c.override = { bg = true, bgColor = bc }
            i.override = { bg = true, bgColor = { bc[1], bc[2], bc[3], bc[4] } }
        end
        for _, k in ipairs({ "showItemName", "showItemLevel", "showEnchants", "showGems", "showDurability",
                             "showTooltips", "headerClassColor", "enchantClassColor" }) do
            c[k] = Bool(s[k])
        end
        c.showBackdrops, i.showBackdrops = Bool(s.showBackdrops), Bool(s.showBackdrops)
        c.backdropFixedColor, i.backdropFixedColor = Bool(s.backdropFixedColor), Bool(s.backdropFixedColor)
        c.backdropColor = Color4(s.backdropColor, { 0, 0, 0, 0.4 })
        i.backdropColor = Color4(s.backdropColor, { 0, 0, 0, 0.4 })
        local fmt = { percent = "percent", rating = "rating", both = "both" }
        c.secondaryStatFormat = fmt[s.secondaryStatFormat] or "both"
        c.slotTextSize = H.Clamp(s.slotTextSize, 6, 14) or 10
        -- legacy v1 keys: only when the newer key is missing
        local hts = raw.headerTextSize ~= nil and H.Num(s.headerTextSize, 14)
            or (raw.headerSize ~= nil and math.floor(12 * H.Num(raw.headerSize, 1)) or 14)
        local sts = raw.statsTextSize ~= nil and H.Num(s.statsTextSize, 12)
            or (raw.textSize ~= nil and math.floor(11 * H.Num(raw.textSize, 1)) or 12)
        c.headerTextSize = H.Clamp(hts - 2, 6, 24)
        c.statsTextSize = H.Clamp(sts - 1, 6, 24)
        local stc = raw.statsTextColor ~= nil and s.statsTextColor or raw.textColor or s.statsTextColor
        c.statsTextColor = Color4(stc, { 0.953, 0.957, 0.965, 1 })
        c.headerColor = Color4(s.headerColor, { 0, 0.573, 0.988, 1 })
        c.enchantTextColor = Color4(s.enchantTextColor, { 0, 0.573, 0.988, 1 })
        c.noEnchantTextColor = Color4(s.noEnchantTextColor, { 0.5, 0.5, 0.5, 1 })
        c.upgradeTrackColor = Color4(s.upgradeTrackColor, { 0.98, 0.6, 0.35, 1 })
        -- inspect: own v1 keys where they exist, else the character values
        local function Pick(own, base) if raw[own] ~= nil then return raw[own] end return s[base] end
        i.showItemName = Bool(Pick("showInspectItemName", "showItemName"))
        i.showItemLevel = Bool(Pick("showInspectItemLevel", "showItemLevel"))
        i.showEnchants = Bool(Pick("showInspectEnchants", "showEnchants"))
        i.showGems = Bool(Pick("showInspectGems", "showGems"))
        i.enchantClassColor = Bool(Pick("inspectEnchantClassColor", "enchantClassColor"))
        i.enchantTextColor = Color4(Pick("inspectEnchantTextColor", "enchantTextColor"), { 0, 0.573, 0.988, 1 })
        i.noEnchantTextColor = Color4(Pick("inspectNoEnchantTextColor", "noEnchantTextColor"), { 0.5, 0.5, 0.5, 1 })
        i.upgradeTrackColor = Color4(Pick("inspectUpgradeTrackColor", "upgradeTrackColor"), { 0.98, 0.6, 0.35, 1 })
        i.slotTextSize = H.Clamp(Pick("inspectSlotTextSize", "slotTextSize"), 6, 14) or 10
        ctx:Mapped(R, "uiimprovements.character.*", "uistyling.windows.character / inspect")
        if s.useThemeBackground and raw.panelOpacity ~= nil then
            ctx:Unmapped(R, "character.panelOpacity (theme background)", "the global background opacity applies")
        end
    end,
}

local function FromV1(v1, out, ctx)
    local styling = type(v1.styling) == "table" and v1.styling or {}
    local us = H.Section(out, R)

    -- chat bubbles (moved from the Chat module)
    local bs = WithDefaults(styling.chatBubbles, V1_BUBBLES)
    us.bubbles = us.bubbles or {}
    us.bubbles.enabled = Bool(bs.enabled)
    us.bubbles.font = ""
    us.bubbles.size = H.Clamp(bs.fontSize, 6, 32) or 8
    us.bubbles.outline = V1_OUTLINE[bs.fontOutline] or "OUTLINE"
    us.bubblesMigrated = true
    ctx:Mapped(R, "styling.chatBubbles.enabled/fontSize/fontOutline", "uistyling.bubbles (v1 used the theme font)")
    if bs.fontOutline == "MONOCHROME" then
        ctx:Unmapped(R, "chatBubbles.fontOutline = MONOCHROME", "no monochrome outline in GravityUI (none)")
    end

    -- static popups
    local ps = WithDefaults(styling.staticPopups, V1_POPUPS)
    local pw = Win(us, "popups")
    pw.style = ps.enabled and "gravity" or "off"
    V1Override(pw, ps)
    ctx:Mapped(R, "styling.staticPopups.*", "uistyling.windows.popups (style + overrides)")

    for _, conv in ipairs(V1_WINDOWS) do
        local ok, err = pcall(conv, v1, styling, us, ctx, out)
        if not ok then ctx:Unmapped(R, "window converter", tostring(err)) end
    end
end

-------------------------------------------------------------------------------
-- legacy_eui
-------------------------------------------------------------------------------
-- window switch of the suite -> our skin key (nil = on, false = off)
local EUI_WINDOWS = {
    reskinGameMenu = "gamemenu", reskinMail = "mail", reskinLoot = "loot", reskinLootRoll = "lootroll",
    reskinLootHistory = "loothistory", reskinReadyCheck = "readycheck", reskinMerchant = "merchant",
    reskinGossip = "gossip", reskinQuest = "quest", reskinTrade = "trade", reskinLFGMenu = "lfg",
    reskinGreatVault = "greatvault", reskinAdventureGuide = "adventureguide", reskinCollections = "collections",
    reskinPlayerSpells = "playerspells", reskinProfessionsBook = "professionsbook", reskinProfessions = "professions",
    reskinWorldMap = "worldmap", reskinGuild = "guild", reskinCalendar = "calendar", reskinAchievements = "achievements",
    reskinCatalyst = "catalyst", reskinSocket = "socket", reskinAuctionHouse = "auctionhouse", reskinMacros = "macros",
    reskinSettings = "settings", reskinAddonList = "addonlist", reskinCraftOrders = "craftorders",
    reskinTrainer = "trainer", reskinInspectRecipe = "inspectrecipe", reskinDelves = "delves",
    reskinDressUp = "dressup", reskinTransmog = "transmog", reskinHousing = "housing", reskinMicroMenu = "micromenu",
    reskinItemText = "itemtext", reskinGroupInvite = "queuepopups", reskinQueuePopup = "queuepopups",
    reskinSocialUI = "friends",
    reskinQueueStatus = "queuestatus", reskinDelvePicker = "delvepicker", reskinPlayerChoice = "playerchoice",
    reskinItemUpgrade = "itemupgrade", reskinLootToast = "loottoast", reskinBNetToast = "bnettoast",
    themedCharacterSheet = "character", themedInspectSheet = "inspect",
}
local EUI_COLORMODE = { class = "class", accent = "accent", custom = "custom" }

local function EUIColor(c, a)
    if type(c) ~= "table" then return nil end
    local r, g, b = H.Num(c.r or c[1]), H.Num(c.g or c[2]), H.Num(c.b or c[3])
    if not (r and g and b) then return nil end
    return { r, g, b, H.Alpha(a or c.a or c[4]) or 1 }
end

local function FromEUI(eui, out, ctx)
    if not M.IsLoaded(SRC) then return end
    local root = type(eui.root) == "table" and eui.root or {}
    local prof = type(eui.profile) == "table" and eui.profile or {}
    local us = H.Section(out, R)

    -- window switches (only for skins this version has)
    local known = GUI.defaults.profile.uistyling and GUI.defaults.profile.uistyling.windows or {}
    local styles = type(root.blizzWindowSkinStyles) == "table" and root.blizzWindowSkinStyles or {}
    local n = 0
    for key, skinKey in pairs(EUI_WINDOWS) do
        if known[skinKey] then
            local v = root[key]
            if v ~= nil then
                Win(us, skinKey).style = v and "gravity" or "off"
                n = n + 1
            end
        end
    end
    if styles.charsheet == "off" or styles.charsheet == "blizzard" then Win(us, "character").style = "off" end
    if n > 0 then ctx:Mapped(R, "reskin<Window> / themed*Sheet", "uistyling.windows.<key>.style") end

    if prof.disableWindowSkins ~= nil then
        us.disabled = Bool(prof.disableWindowSkins)
        ctx:Mapped(R, "profile.disableWindowSkins", "uistyling.disabled")
    end

    -- global window look
    local btex = root.blizzWinBorderTexture
    if btex ~= nil then
        us.border = { style = "pixel" }
        local mode = EUI_COLORMODE[root.blizzWinBorderColorMode] or "custom"
        us.border.color = mode
        local op = H.Alpha(root.blizzWinBorderOpacity) or (mode == "custom" and 0.18 or 0.5)
        local c = EUIColor(root.blizzWinBorderColor, op) or { 1, 1, 1, op }
        us.border.custom = c
        if btex == "solid" then
            local px = type(root.blizzWinBorderThicknessPx) == "string" and tonumber(root.blizzWinBorderThicknessPx:match("^(%d+)"))
            us.border.size = H.Clamp(px or 1, 0, 4) or 1
            ctx:Mapped(R, "blizzWinBorderTexture = solid (+Color/Mode/Opacity/ThicknessPx)", "uistyling.border")
        else
            us.border.size = 1
            if btex == "glow" or btex == "shadow" then us.shadow = true end
            ctx:Unmapped(R, "blizzWinBorderTexture = " .. tostring(btex), "GravityUI draws a pixel border (+ shadow)")
        end
    end
    local bgc = EUIColor(root.blizzWindowModernDefault) or { 0.067, 0.067, 0.067, 0.97 }
    if root.blizzWindowBackground == "custom" then
        us.background = { style = "custom", color = { bgc[1], bgc[2], bgc[3] }, alpha = bgc[4] }
        ctx:Mapped(R, "blizzWindowBackground = custom + blizzWindowModernDefault", "uistyling.background")
    elseif root.blizzWindowBackground == "eui" then
        ctx:Unmapped(R, "blizzWindowBackground = eui", "the suite's background picture: GravityUI uses the theme window color")
    end
    local ab = root.blizzWinAccentBar
    if type(ab) == "table" then
        us.accentBar = { enabled = ab.enabled ~= false, color = ab.useCustom and "custom" or "accent" }
        local c = EUIColor(ab.color)
        if c then us.accentBar.custom = c end
        ctx:Mapped(R, "blizzWinAccentBar", "uistyling.accentBar")
    end
    local lk = root.blizzWinLinks
    if type(lk) == "table" then
        us.linkColor = { enabled = lk.enabled ~= false, color = lk.useCustom and "custom" or "accent" }
        local c = EUIColor(lk.color)
        if c then us.linkColor.custom = c end
        ctx:Mapped(R, "blizzWinLinks", "uistyling.linkColor")
    end
    local bar = root.blizzWinBarFill
    if type(bar) == "table" then
        us.bar = { color = bar.useCustom and "custom" or "accent", alpha = H.Clamp(bar.alpha, 0.1, 1) or 0.95 }
        local c = EUIColor(bar.color)
        if c then us.bar.custom = c end
        local tex = type(bar.texture) == "string" and bar.texture ~= "" and bar.texture ~= "none" and H.Media(bar.texture)
        if tex then
            us.bar.style = "custom"
            us.bar.texture = tex
        end
        ctx:Mapped(R, "blizzWinBarFill", "uistyling.bar")
    end
    if root.blizzWinCornerRadius then
        local rad = H.Clamp(root.blizzWinCornerRadius, 0, 16)
        if rad then
            us.radius = math.floor((rad + 1) / 2) * 2
            ctx:Mapped(R, "blizzWinCornerRadius", "uistyling.radius (even steps)")
        end
    end

    -- popups & menus
    if root.reskinPopupsMenus ~= nil then
        local st = root.reskinPopupsMenus and "gravity" or "off"
        Win(us, "popups").style = st
        Win(us, "menus").style = st
        ctx:Mapped(R, "reskinPopupsMenus", "uistyling.windows.popups / menus.style")
    end
    if root.resurrectAcceptGlow ~= nil or root.reskinPopupsMenus ~= false then
        Win(us, "popups").resGlow = root.resurrectAcceptGlow == true
        ctx:Mapped(R, "resurrectAcceptGlow (nil = off there)", "uistyling.windows.popups.resGlow")
    end

    -- chat bubbles (per profile; a missing table = the suite's defaults, skin off)
    local cb = prof.chatBubbles
    if type(cb) == "table" then
        us.bubbles = us.bubbles or {}
        local b = us.bubbles
        b.skin = cb.enabled == true
        local face = cb.font ~= "__global" and H.Font(cb.font) or nil
        if face then b.font = face end
        if cb.fontSize then b.size = H.Clamp(cb.fontSize, 6, 32) end
        local OUT = { none = "", outline = "OUTLINE", thick = "THICKOUTLINE" }
        if type(cb.outline) == "string" and OUT[cb.outline] then b.outline = OUT[cb.outline] end
        local bg = EUIColor(cb.bgColor, cb.bgAlpha or 0.5)
        if bg then b.bgColor = bg end
        if cb.background == false then b.bgColor = { 0, 0, 0, 0 } end
        local bc = EUIColor(cb.borderColor)
        if bc then
            b.border = "custom"
            b.borderColor = bc
        end
        if cb.borderSize == 0 then b.border = "none" end
        us.bubblesMigrated = true
        ctx:Mapped(R, "profile.chatBubbles (enabled, font, fontSize, outline, bgColor/bgAlpha, borderColor/Size)",
            "uistyling.bubbles")
        ctx:Unmapped(R, "chatBubbles padding / maxWidth / showName / channels / cornerRadius / offsetY / textColor",
            "GravityUI keeps Blizzard's bubble layout and text")
    end
end

GUI:RegisterMigrator("uistyling", {
    label = "UI Styling",
    order = 67,
    available = function() return GUI.defaults.profile.uistyling ~= nil end,
    fromEUI = FromEUI,
    fromV1 = FromV1,
    replacesAddons = { SRC },
})

-- window skins add their v1 converters here: fn(v1, styling, us, ctx)
M.UIStylingV1 = V1_WINDOWS
M.UIStylingHelpers = { Win = Win, Override = V1Override, Colors = V1_COLORS, WithDefaults = WithDefaults, Color4 = Color4 }
