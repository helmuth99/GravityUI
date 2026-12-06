-------------------------------------------------------------------------------
-- GravityUI - Migration: Minimap + Icon Catcher
--
-- Ownership: v1 had its own minimap (on by default). Whenever a v1 profile
-- exists and its minimap was on, v1 owns the whole module and the external
-- suite's minimap data is dropped. The suite's data is only converted for
-- users without a v1 minimap (no v1 profile, or v1's minimap switched off)
-- and by the explicit import command.
-- v1's datatext panel under the minimap belongs to the Data Panels module
-- (converted there).
-- Positions: v1 anchored the Minimap widget itself (offsets in map units,
-- times the map scale); our "Minimap" holder includes the border, so corner
-- anchors get the border added outward. The Icon Catcher toggle becomes the
-- "MinimapIconCatcher" mover (bar: screen position, button: offset from the
-- map center at v1's angle).
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

local MOD = "minimap"
local SRC_ADDON = "EllesmereUIMinimap"
local MAP_MOVER, CATCHER_MOVER = "Minimap", "MinimapIconCatcher"

local function Round(v) return math.floor((tonumber(v) or 0) + 0.5) end
local function Half(v) return math.floor((tonumber(v) or 0) * 2 + 0.5) / 2 end

-- holder edge = map edge + border (outward)
local function EdgeAdjust(point, b)
    point = point or "CENTER"
    local x = (point:find("LEFT") and -b) or (point:find("RIGHT") and b) or 0
    local y = (point:find("TOP") and b) or (point:find("BOTTOM") and -b) or 0
    return x, y
end

local function MapPos(ctx, src, point, relPoint, x, y, borderPx, scale)
    local pos = ctx:Pos(src, point, "UIParent", relPoint or point, x, y)
    local ax, ay = EdgeAdjust(pos.point, (borderPx or 0) * ctx:Pixel() * (scale or 1))
    pos.x, pos.y = ctx:Snap(pos.x + ax), ctx:Snap(pos.y + ay)
    return pos
end

local function Element(show, cfg, def)
    cfg = type(cfg) == "table" and cfg or {}
    return {
        show = show and true or false,
        point = cfg.point or def.point,
        x = Half(H.Num(cfg.offsetX, def.x)),
        y = Half(H.Num(cfg.offsetY, def.y)),
        scale = H.Clamp(H.Num(cfg.scale, 1), 0.5, 2) or 1,
    }
end

-------------------------------------------------------------------------------
-- v1 (AceDB stores only changed values: merged with v1's defaults first)
-------------------------------------------------------------------------------
local function Cfg(point, x, y, scale) return { point = point, offsetX = x, offsetY = y, scale = scale or 1 } end
local V1_DEF = {
    enabled = true, size = 260, scale = 1, shape = "SQUARE", borderSize = 1, borderColor = { 0, 0, 0, 1 },
    useThemeColorBorder = false, hideBlizzardBorder = true, rotate = false, autoZoom = true, hideQuestBlobs = true,
    position = { "TOPRIGHT", "TOPRIGHT", -9.1689233779907, -8.3333225250244 },
    showZoneText = true, showClock = false, showCoords = false, showCalendar = false, showMail = true,
    showTracking = true, showCraftingOrder = true, showMissions = false, showDifficulty = true,
    showAddonCompartment = false, showZoomButtons = false,
    craftingConfig = Cfg("LEFT", 0, 90), trackingConfig = Cfg("TOPLEFT", 0, 0), mailConfig = Cfg("BOTTOMLEFT", 0, 0),
    difficultyConfig = Cfg("TOPRIGHT", 0, -0.5), missionsConfig = Cfg("TOPRIGHT", -114, -235),
    addonCompartmentConfig = Cfg("TOPRIGHT", -1, -113), zoomConfig = Cfg("TOPRIGHT", -30.5, -233),
    calendarConfig = Cfg("TOPRIGHT", -27.5, -1),
    clockConfig = { point = "TOPRIGHT", offsetX = -116, offsetY = -196.5, fontSize = 12, color = { 1, 1, 1, 1 },
                    timeFormat = "local", useClassColor = false, scale = 1 },
    coordsConfig = { point = "TOPRIGHT", offsetX = -114, offsetY = -235, fontSize = 12, color = { 1, 1, 1, 1 },
                     useClassColor = false, scale = 1 },
    zoneTextConfig = { fontSize = 15, allCaps = false, useBlizzardZoneColors = false, useThemeColor = true,
                       offsetX = 0, offsetY = -1, colorNormal = { 1, 0.82, 0, 1 },
                       colorSanctuary = { 0.41, 0.8, 0.94 }, colorArena = { 1, 0.1, 0.1 }, colorFriendly = { 0.1, 1, 0.1 },
                       colorHostile = { 1, 0.1, 0.1 }, colorContested = { 1, 0.7, 0 } },
    dungeonEye = { enabled = true, corner = "BOTTOMLEFT", scale = 0.8, offsetX = 1, offsetY = 0 },
    button = { hide = false, minimapPos = 220 },
    catcher = {
        enabled = true, masque = false, guiSkinning = false, showIconBackground = true, fadeOutEnabled = false,
        fadeOutTime = 10, mode = "ICON", catcherIcon = "GravityUI", useThemeColor = true,
        customBackgroundColor = { 0.1, 0.1, 0.1, 0.95 }, iconsPerRow = 4, iconSize = 30, growDirection = "DOWN",
        customFrames = "", offsetX = 0, offsetY = 0, minimapPos = 200, catcherIconSize = 40,
        catcherBarWidth = 100, catcherBarHeight = 20,
    },
}

local GROW = { DOWN = "DOWN", UP = "UP", LEFT = "LEFT", RIGHT = "RIGHT" }

-- v1 drew its own border texture: UI units of v1 -> physical pixels
local function V1BorderPx(ctx, v)
    local units = ctx:Scale(H.Num(v, 1), "v1") or 1
    return U.Clamp(Round(units / ctx:Pixel()), 0, 6)
end

local function V1Catcher(c, mm, out, ctx, prof)
    local cc = H.Section(mm, "catcher")
    cc.enabled = c.enabled ~= false
    local bar = c.mode == "BAR"
    cc.style = bar and "BAR" or "BUTTON"
    cc.buttonSize = U.Clamp(Round(H.Num(c.catcherIconSize, 40)), 12, 64)
    local vertical = (c.snapEdge == "LEFT" or c.snapEdge == "RIGHT")
    cc.barVertical = vertical
    cc.barLength = U.Clamp(Round(H.Num(c.catcherBarWidth, 100)), 10, 400)
    cc.barThickness = U.Clamp(Round(H.Num(c.catcherBarHeight, 20)), 2, 40)
    local colorMode = c.useThemeColor ~= false and "accent" or "custom"
    cc.iconColorMode, cc.barColorMode = colorMode, colorMode
    local col = H.Color(c.customBackgroundColor)
    if col then cc.iconColor, cc.barColor = U.DeepCopy(col), U.DeepCopy(col) end
    cc.showBackground = c.showIconBackground ~= false
    cc.icon = "logo"
    if c.catcherIcon and c.catcherIcon ~= "GravityUI" then
        ctx:Unmapped(MOD, "catcher.catcherIcon", "v1 icon textures are not part of GravityUI - GravityUI logo used")
    end
    cc.fade = c.fadeOutEnabled and true or false
    cc.fadeDelay = U.Clamp(Round(H.Num(c.fadeOutTime, 10)), 1, 60)
    cc.perRow = U.Clamp(Round(H.Num(c.iconsPerRow, 4)), 1, 12)
    cc.iconSize = U.Clamp(Round(H.Num(c.iconSize, 30)), 14, 48)
    cc.grow = GROW[c.growDirection] or "AUTO"
    cc.skin = c.guiSkinning and true or false
    cc.masque = c.masque and true or false
    -- v1: the bar opened on hover, the icon on click; both closed 1 s after leaving
    cc.openOn = bar and "hover" or "click"
    cc.closeDelay = 1
    local names = {}
    for part in tostring(c.customFrames or ""):gmatch("[^,;]+") do
        local n = U.Trim(part)
        if n ~= "" then names[#names + 1] = n end
    end
    cc.include = table.concat(names, ", ")
    ctx:Mapped(MOD, "catcher (mode, sizes, colors, fade, grid, skin, Masque, custom frames)", "minimap.catcher")

    -- toggle position
    if bar then
        ctx:SetMover(prof, CATCHER_MOVER, ctx:Pos("v1", "CENTER", "UIParent", "CENTER", H.Num(c.offsetX, 0), H.Num(c.offsetY, 0)))
        ctx:Mapped(MOD, "catcher.offsetX/offsetY (bar)", "movers." .. CATCHER_MOVER)
    else
        -- icon on the map edge at an angle (square: on the square ring)
        -- the map is scaled: the edge sits size * scale / 2 from its center
        local size = H.Num(mm.size, 260) * H.Num(mm.scale, 1)
        local a = math.rad(H.Num(c.minimapPos, 200))
        local x, y
        if (mm.shape or "SQUARE") == "SQUARE" then
            local r = size / 2 + 5
            local cs, sn = math.cos(a), math.sin(a)
            local k = math.max(math.abs(cs), math.abs(sn))
            x, y = (k > 0) and (cs / k * r) or 0, (k > 0) and (sn / k * r) or 0
        else
            local r = size / 2 + 10
            x, y = math.cos(a) * r, math.sin(a) * r
        end
        ctx:SetMover(prof, CATCHER_MOVER, ctx:Pos("v1", "CENTER", "mover:" .. MAP_MOVER, "CENTER", x, y))
        ctx:Mapped(MOD, "catcher.minimapPos (icon angle)", "movers." .. CATCHER_MOVER .. " (on mover:Minimap)")
    end
    if c.locked ~= nil then ctx:Unmapped(MOD, "catcher.locked", "positions are locked outside Edit Mode in GravityUI") end
end

local function FromV1(v1, prof, ctx)
    local raw = type(v1.minimap) == "table" and v1.minimap or {}
    local m = H.V1(raw, V1_DEF)
    if m.enabled == false then
        -- v1's minimap was off; the suite's minimap (if any) was converted before
        local euiMap = ctx.eui and ctx.eui:Module(SRC_ADDON)
        if not (type(euiMap) == "table" and next(euiMap) ~= nil) then
            H.Section(prof, "modules").Minimap = false
            ctx:Mapped(MOD, "minimap.enabled = false", "modules.Minimap = false")
        end
        return
    end
    local mm = H.Section(prof, MOD)
    mm._blizzButtonsVisible = true
    mm.size = U.Clamp(Round(H.Num(m.size, 260)), 80, 600)
    local scale = H.Clamp(H.Num(m.scale, 1), 0.3, 3) or 1
    mm.scale = scale
    mm.shape = (m.shape == "ROUND") and "ROUND" or "SQUARE"
    local bpx = V1BorderPx(ctx, m.borderSize)
    mm.border = { size = bpx, colorMode = m.useThemeColorBorder and "accent" or "custom",
                  color = H.Color(m.borderColor, true) or { 0, 0, 0, 1 } }
    mm.hideBlizzardArt = m.hideBlizzardBorder ~= false
    mm.rotate = m.rotate and true or false
    mm.autoZoom = m.autoZoom and 10 or 0
    mm.hideQuestBlobs = m.hideQuestBlobs and true or false
    ctx:Mapped(MOD, "size, scale, shape, border*, hideBlizzardBorder, rotate, autoZoom, hideQuestBlobs", "minimap.*")

    -- position (v1 anchored the map itself; offsets in map units)
    local p = type(m.position) == "table" and m.position or {}
    local point, relPoint = p[1] or p.point or "TOPRIGHT", p[2] or p.relPoint or p[1] or "TOPRIGHT"
    local x, y = H.Num(p[3] or p.x, 0) * scale, H.Num(p[4] or p.y, 0) * scale
    ctx:SetMover(prof, MAP_MOVER, MapPos(ctx, "v1", point, relPoint, x, y, bpx, scale))
    ctx:Mapped(MOD, "minimap.position", "movers." .. MAP_MOVER)

    -- Blizzard elements
    local D = GUI.defaults.profile.minimap and GUI.defaults.profile.minimap.elements or {}
    local function El(key, show, cfgKey)
        local d = D[key] or { point = "CENTER", x = 0, y = 0 }
        H.Section(mm, "elements")[key] = Element(show, m[cfgKey], d)
    end
    El("calendar", m.showCalendar, "calendarConfig")
    El("mail", m.showMail, "mailConfig")
    El("crafting", m.showCraftingOrder, "craftingConfig")
    El("tracking", m.showTracking, "trackingConfig")
    El("difficulty", m.showDifficulty, "difficultyConfig")
    -- the expansion button is Midnight's "Omnium Folio" (a whole game feature):
    -- v1's old default (hidden) predates it, so it is always shown; v1's
    -- position / scale are kept
    El("missions", true, "missionsConfig")
    if not m.showMissions then ctx:Mapped(MOD, "showMissions = false", "elements.missions.show = true (Omnium Folio stays usable)") end
    -- v1 hid the compartment by default (never stored) - v2 shows it so compartment-only addons stay usable
    El("compartment", raw.showAddonCompartment ~= false, "addonCompartmentConfig")
    El("zoom", m.showZoomButtons, "zoomConfig")
    local eye = type(m.dungeonEye) == "table" and m.dungeonEye or {}
    mm.elements.queue = Element(eye.enabled ~= false,
        { point = eye.corner or "BOTTOMLEFT", offsetX = eye.offsetX, offsetY = eye.offsetY, scale = eye.scale },
        D.queue or { point = "BOTTOMLEFT", x = 1, y = 0 })
    ctx:Mapped(MOD, "show*/ *Config (calendar, mail, crafting, tracking, difficulty, missions, compartment, zoom), dungeonEye", "minimap.elements")

    -- texts (v1 drew all of them with the global font + outline)
    local texts = H.Section(mm, "texts")
    local z = type(m.zoneTextConfig) == "table" and m.zoneTextConfig or {}
    local zoneMode = (z.useThemeColor and "accent") or (z.useBlizzardZoneColors and "pvp") or "custom"
    texts.zone = {
        show = m.showZoneText ~= false, point = "TOP", x = Half(H.Num(z.offsetX, 0)), y = Half(H.Num(z.offsetY, -1)),
        size = U.Clamp(Round(H.Num(z.fontSize, 15)), 6, 32), colorMode = zoneMode,
        color = H.Color(z.colorNormal) or { 1, 0.82, 0 }, allCaps = z.allCaps and true or false,
        font = "", outline = "global",
        pvp = {
            sanctuary = H.Color(z.colorSanctuary) or { 0.41, 0.8, 0.94 }, arena = H.Color(z.colorArena) or { 1, 0.1, 0.1 },
            friendly = H.Color(z.colorFriendly) or { 0.1, 1, 0.1 }, hostile = H.Color(z.colorHostile) or { 1, 0.1, 0.1 },
            contested = H.Color(z.colorContested) or { 1, 0.7, 0 },
        },
    }
    local function Txt(show, c, extra)
        c = type(c) == "table" and c or {}
        local s = H.Num(c.scale, 1)
        local t = {
            show = show and true or false, point = c.point or "TOPRIGHT",
            x = Half(H.Num(c.offsetX, 0) * s), y = Half(H.Num(c.offsetY, 0) * s),
            size = U.Clamp(Round(H.Num(c.fontSize, 12) * s), 6, 32),
            colorMode = c.useClassColor and "class" or "custom", color = H.Color(c.color) or { 1, 1, 1 },
            font = "", outline = "global",
        }
        for k, v in pairs(extra or {}) do t[k] = v end
        return t
    end
    local clock = type(m.clockConfig) == "table" and m.clockConfig or {}
    texts.clock = Txt(m.showClock, clock, { source = (clock.timeFormat == "local" or clock.timeFormat == nil) and "local" or "realm",
                                             format = "auto", ampm = false })
    texts.coords = Txt(m.showCoords, m.coordsConfig, { precision = 1 })
    ctx:Mapped(MOD, "showZoneText/zoneTextConfig, showClock/clockConfig, showCoords/coordsConfig", "minimap.texts")

    -- own launcher button (v1: LibDBIcon button) -> GravityUI button in the drawer
    local btn = type(m.button) == "table" and m.button or {}
    H.Section(mm, "catcher").ownButton = not btn.hide
    ctx:Mapped(MOD, "button.hide", "minimap.catcher.ownButton")

    V1Catcher(type(m.catcher) == "table" and m.catcher or {}, mm, nil, ctx, prof)

    if raw.datatext then ctx:Unmapped(MOD, "datatext", "converted by the Data Panels module") end
    for _, k in ipairs({ "showMRT", "mrtConfig", "showPing", "showAccuracy", "fadeElements", "hideAddonButtons" }) do
        if raw[k] ~= nil then ctx:Unmapped(MOD, k, "no longer used in v1 / no equivalent") end
    end
    if raw.lock ~= nil then ctx:Unmapped(MOD, "lock", "positions are locked outside Edit Mode in GravityUI") end
end

-------------------------------------------------------------------------------
-- legacy_eui (keys absent = default, see EUI_DEF)
-------------------------------------------------------------------------------
local EUI_DEF = {
    shape = "square", rotateMinimap = false, scrollZoom = true, zoomResetSeconds = 0, borderSize = 1,
    borderA = 1, borderR = 0, borderG = 0, borderB = 0, useClassColor = false, visibility = "always",
    visHideHousing = false, addonBtnSize = 24, interactableBtnSize = 21, btnBackgrounds = true,
    btnRowPosition = "blUp", flyoutGrowDir = "auto", flyoutAsList = false,
    hideZoomButtons = false, hideTrackingButton = false, hideGameTime = false, hideMail = false,
    mailPosition = "button", mailOffsetX = 0, mailOffsetY = 0, hideRaidDifficulty = false, hideCraftingOrder = false,
    hideAddonCompartment = true, addonCompartmentCorner = "TOPRIGHT", addonCompartmentX = 0, addonCompartmentY = 0,
    addonCompartmentScale = 0.9, omniumFolioMode = "always", omniumFolioCorner = "BOTTOMLEFT", omniumFolioX = 0,
    omniumFolioY = 0, omniumFolioScale = 0.75,
    clockMode = "inside", clockPosition = "top", clockScale = 1.15, clockOffsetX = 0, clockOffsetY = 0,
    locationMode = "inside", locationPosition = "bottom", locationScale = 1.15, locationOffsetX = 0, locationOffsetY = 0,
    zoneReactiveColor = false, coordsMode = "always", coordsPosition = "topLeft", coordsScale = 1, coordPrecision = 0,
    showFPS = false, fpsTextSize = 12, fpsScale = 1, fpsShowLocalMS = true, fpsShowWorldMS = false,
    fpsPosition = "bottomLeft", fpsOffsetX = 0, fpsOffsetY = 0,
    diffTextEnabled = false, diffTextPosition = "topLeft", diffTextSize = 12, diffTextOffsetX = 0, diffTextOffsetY = 0,
    diffTextAccent = false, diffTextReactive = false,
}

-- text position keys of the suite -> point + offset (inside = 4 px in)
local MAP_POS = {
    topLeft = { "TOPLEFT", 4, -4 }, top = { "TOP", 0, -4 }, topRight = { "TOPRIGHT", -4, -4 },
    left = { "LEFT", 4, 0 }, right = { "RIGHT", -4, 0 },
    bottomLeft = { "BOTTOMLEFT", 4, 4 }, bottom = { "BOTTOM", 0, 4 }, bottomRight = { "BOTTOMRIGHT", -4, 4 },
    aboveMap = { "TOP", 0, 1, "above" }, belowMap = { "BOTTOM", 0, -1, "below" },
}

local function EuiText(show, posKey, scale, ox, oy, baseSize, extra)
    local p = MAP_POS[posKey] or MAP_POS.top
    local size = U.Clamp(Round(baseSize * (H.Num(scale, 1))), 6, 32)
    local x, y = p[2], p[3]
    if p[4] == "above" then y = size + 4 elseif p[4] == "below" then y = -(size + 4) end
    local t = { show = show and true or false, point = p[1], x = Half(x + H.Num(ox, 0)), y = Half(y + H.Num(oy, 0)),
                size = size, colorMode = "custom", color = { 1, 1, 1 }, font = "", outline = "global" }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

local CORNERS = { TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true }

-- button row of the suite -> where our toggle sits next to the map
local ROW_TO_TOGGLE = {
    blUp = { "BOTTOMRIGHT", "BOTTOMLEFT", -4, 0 }, tlDown = { "TOPRIGHT", "TOPLEFT", -4, 0 },
    brUp = { "BOTTOMLEFT", "BOTTOMRIGHT", 4, 0 }, trDown = { "TOPLEFT", "TOPRIGHT", 4, 0 },
    tlRight = { "BOTTOMLEFT", "TOPLEFT", 0, 4 }, trLeft = { "BOTTOMRIGHT", "TOPRIGHT", 0, 4 },
    blRight = { "TOPLEFT", "BOTTOMLEFT", 0, -4 }, brLeft = { "TOPRIGHT", "BOTTOMRIGHT", 0, -4 },
}

local function Source(raw)
    local d = U.DeepCopy(raw)
    U.MergeDefaults(d, EUI_DEF)
    return d
end

local function FromEUI(eui, prof, ctx)
    local raw = eui:Module(SRC_ADDON)
    if type(raw) ~= "table" then return end
    raw = type(raw.minimap) == "table" and raw.minimap or raw
    if next(raw) == nil then return end
    -- v1 owns the minimap when it had one (see header)
    local v1db = ctx.v1db
    local v1 = v1db and ctx.v1Name and v1db.profiles and v1db.profiles[ctx.v1Name]
    if type(v1) == "table" then
        local v1map = type(v1.minimap) == "table" and v1.minimap or {}
        if v1map.enabled ~= false then
            ctx:Unmapped(MOD, SRC_ADDON, "GravityUI v1 owned the minimap - its settings are used")
            return
        end
    end
    local d = Source(raw)
    local mm = H.Section(prof, MOD)
    mm._blizzButtonsVisible = true

    -- map
    local shape = tostring(d.shape or "square")
    mm.shape = (shape == "circle" or shape == "textured_circle") and "ROUND" or "SQUARE"
    if shape == "rectangular" then ctx:Unmapped(MOD, "shape = rectangular", "square map used") end
    if tonumber(d.mapSize) then mm.size = U.Clamp(Round(ctx:Scale(d.mapSize, "eui")), 80, 600) end
    mm.scale = 1
    local bpx = U.Clamp(Round(tonumber(d.borderSizePx) or H.Num(d.borderSize, 1)), 0, 6)
    local color
    if type(d.borderColor) == "table" then color = H.Color(d.borderColor) end
    color = color or { H.Num(d.borderR, 0), H.Num(d.borderG, 0), H.Num(d.borderB, 0) }
    color[4] = H.Num(d.borderA, 1)
    local mode = (d.borderUseClassColor and "class") or (d.useClassColor and "accent") or "custom"
    mm.border = { size = bpx, colorMode = mode, color = color }
    mm.rotate = d.rotateMinimap and true or false
    mm.wheelZoom = d.scrollZoom ~= false
    mm.autoZoom = U.Clamp(Round(H.Num(d.zoomResetSeconds, 0)), 0, 60)
    ctx:Mapped(MOD, "shape, mapSize, border*, rotateMinimap, scrollZoom, zoomResetSeconds", "minimap.*")

    local vis = d.visibility
    if vis == "mouseover" then mm.visibility = "mouseover"
    elseif vis == "out_of_combat" then mm.visibility = "nocombat"
    else
        mm.visibility = "always"
        if vis and vis ~= "always" then ctx:Unmapped(MOD, "visibility = " .. tostring(vis), "shown always") end
    end
    mm.hideInHousing = d.visHideHousing and true or false
    if d.opacity and tonumber(d.opacity) ~= 100 then ctx:Unmapped(MOD, "opacity", "map icons ignore opacity - not used") end

    if type(d.position) == "table" and d.position.point then
        local p = d.position
        ctx:SetMover(prof, MAP_MOVER, MapPos(ctx, "eui", p.point, p.relPoint or p.point, H.Num(p.x, 0), H.Num(p.y, 0), bpx, 1))
        ctx:Mapped(MOD, "position", "movers." .. MAP_MOVER)
    end

    -- Blizzard elements (their element row has no equivalent: our default spots)
    local D = GUI.defaults.profile.minimap.elements
    local els = H.Section(mm, "elements")
    local function Keep(key, show)
        local e = U.DeepCopy(D[key])
        e.show = show and true or false
        els[key] = e
    end
    Keep("zoom", not d.hideZoomButtons)
    Keep("tracking", not d.hideTrackingButton)
    Keep("calendar", not d.hideGameTime)
    Keep("crafting", not d.hideCraftingOrder)
    Keep("difficulty", not d.hideRaidDifficulty and not d.diffTextEnabled)
    Keep("mail", not d.hideMail)
    if CORNERS[d.mailPosition] then
        els.mail.point, els.mail.x, els.mail.y = d.mailPosition, Half(H.Num(d.mailOffsetX, 0)), Half(H.Num(d.mailOffsetY, 0))
    end
    els.compartment = { show = raw.hideAddonCompartment ~= true, point = CORNERS[d.addonCompartmentCorner] and d.addonCompartmentCorner or "TOPRIGHT",
                        x = Half(H.Num(d.addonCompartmentX, 0)), y = Half(H.Num(d.addonCompartmentY, 0)),
                        scale = H.Clamp(H.Num(d.addonCompartmentScale, 0.9), 0.5, 2) }
    local folio = d.omniumFolioMode
    if d.showOmniumFolio == false then folio = "never" end
    els.missions = { show = folio ~= "never", point = CORNERS[d.omniumFolioCorner] and d.omniumFolioCorner or "BOTTOMLEFT",
                     x = Half(H.Num(d.omniumFolioX, 0)), y = Half(H.Num(d.omniumFolioY, 0)),
                     scale = H.Clamp(H.Num(d.omniumFolioScale, 0.75), 0.5, 2) }
    if folio == "hover" then ctx:Unmapped(MOD, "omniumFolioMode = hover", "expansion button shown always") end
    ctx:Mapped(MOD, "hide* (zoom, tracking, calendar, crafting, difficulty, mail, compartment), omniumFolio*, addonCompartment*", "minimap.elements")
    ctx:Unmapped(MOD, "elementRowPosition / btnRowPosition rows", "Blizzard buttons use our default spots (arrange them on the map)")

    -- texts
    local texts = H.Section(mm, "texts")
    local clockMode = d.clockMode
    if d.showClock == false then clockMode = "none" end
    texts.clock = EuiText(clockMode ~= "none", d.clockPosition, d.clockScale, d.clockOffsetX, d.clockOffsetY, 12,
        { source = "local", format = "auto", ampm = true })
    local zoneMode = d.locationMode
    if d.hideZoneText then zoneMode = "none" end
    texts.zone = EuiText(zoneMode ~= "none", d.locationPosition, d.locationScale, d.locationOffsetX, d.locationOffsetY, 12,
        { colorMode = d.zoneReactiveColor and "pvp" or "custom", allCaps = false })
    local coordsMode = d.coordsMode
    if d.coordsBelow then coordsMode, d.coordsPosition = "always", "belowMap" end
    texts.coords = EuiText(coordsMode ~= "never", d.coordsPosition, d.coordsScale, d.coordsBelowOffsetX, d.coordsBelowOffsetY, 12,
        { precision = U.Clamp(Round(H.Num(d.coordPrecision, 0)), 0, 2) })
    if coordsMode == "hover" then ctx:Unmapped(MOD, "coordsMode = hover", "coordinates shown always") end
    texts.fps = EuiText(d.showFPS, d.fpsPosition, d.fpsScale, d.fpsOffsetX, d.fpsOffsetY, H.Num(d.fpsTextSize, 12),
        { showFPS = true, showLatency = (d.fpsShowLocalMS or d.fpsShowWorldMS) and true or false, colorize = false })
    local diffColor = (d.diffTextReactive and "difficulty") or (d.diffTextAccent and "accent") or "custom"
    texts.difficulty = EuiText(d.diffTextEnabled, d.diffTextPosition, 1, d.diffTextOffsetX, d.diffTextOffsetY,
        H.Num(d.diffTextSize, 12), { colorMode = diffColor })
    if d.clockHoverTooltip and d.clockHoverTooltip ~= "none" then
        ctx:Unmapped(MOD, "clockHoverTooltip", "our clock tooltip always shows lockouts and Great Vault progress")
    end
    ctx:Mapped(MOD, "clock*, location*, coords*, fps*, diffText*", "minimap.texts")

    -- addon buttons -> Icon Catcher
    local cc = H.Section(mm, "catcher")
    cc.enabled = true
    cc.iconSize = U.Clamp(Round(H.Num(d.addonBtnSize, 24)), 14, 48)
    cc.buttonSize = U.Clamp(Round(H.Num(d.interactableBtnSize, 21)), 12, 64)
    local grow = tostring(d.flyoutGrowDir or "auto"):upper()
    cc.grow = GROW[grow] or "AUTO"
    cc.showNames = d.flyoutAsList and true or false
    cc.skin = d.btnBackgrounds ~= false
    cc.openOn, cc.closeDelay = "click", 0
    cc.icon = "logo"
    if type(d.ungroupedButtons) == "table" then
        cc.pinned = {}
        for name, v in pairs(d.ungroupedButtons) do
            if type(name) == "string" and v then cc.pinned[name] = true end
        end
        if next(cc.pinned) then ctx:Mapped(MOD, "ungroupedButtons", "minimap.catcher.pinned") end
    end
    local t = ROW_TO_TOGGLE[d.btnRowPosition] or ROW_TO_TOGGLE.blUp
    ctx:SetMover(prof, CATCHER_MOVER, ctx:Pos("eui", t[1], "mover:" .. MAP_MOVER, t[2], t[3], t[4]))
    ctx:Mapped(MOD, "addonBtnSize, interactableBtnSize, flyoutGrowDir, flyoutAsList, btnBackgrounds, btnRowPosition", "minimap.catcher + movers." .. CATCHER_MOVER)
    if d.freeMoveBtns then ctx:Unmapped(MOD, "freeMoveBtns / btnPositions", "pin buttons next to the toggle instead") end
    ctx:Unmapped(MOD, "extra buttons (Great Vault, friends, portals)",
        "Great Vault progress is in the clock tooltip; friends / guild live in Data Panels; portals in Mythic+")
    if d.openMicroMenuOnMiddleClick then ctx:Unmapped(MOD, "openMicroMenuOnMiddleClick", "middle click opens the calendar") end
end

GUI:RegisterMigrator(MOD, {
    label = "Minimap",
    order = 25,
    available = function() return GUI.defaults.profile.minimap ~= nil end,
    replacesAddons = { SRC_ADDON },
    fromEUI = FromEUI,
    fromV1 = FromV1,
})
