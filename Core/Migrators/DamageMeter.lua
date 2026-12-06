-------------------------------------------------------------------------------
-- GravityUI - Migration: Damage Meter
--
-- v1 had no damage meter: everything comes from the external suite
-- ("legacy_eui"). Its meter settings live in
-- profiles[active].addons.<meter addon>.dm (only values that differ from its
-- defaults are saved, so the defaults that matter are merged underneath).
-- Windows are an array: meter type / segment / size / flags per window; the
-- position is either { x, y } (TOPLEFT from the BOTTOMLEFT of the screen) or
-- { point, relPoint, x, y }. Sizes are UI units of the source UI scale.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

local MOD = "damagemeter"
local SRC_ADDON = "EllesmereUIDamageMeters"

local function C(r, g, b, a) return { r = r, g = g, b = b, a = a } end
local WHITE = C(1, 1, 1)

-- source defaults (missing keys = these values)
local DEF = {
    barTexture = "atrocity", barHeight = 18, barSpacing = 2, numberFormat = 2, forceEnglishUnits = false,
    iconStyle = "spec", classIconZoom = 0.07, iconSeparator = false, barSeparators = false, showPlayerMarker = false,
    iconColorUseAccent = false, iconColor = WHITE, customIconBorder = false, iconBorderSize = 0,
    iconBorderR = 0, iconBorderG = 0, iconBorderB = 0, iconBorderA = 1,
    showClassColor = true, showPinnedSelf = false, showHoverTooltip = true, showSpellTooltips = true,
    breakdownAnchorPoint = "row", breakdownBarTexture = "match", useBlizzardStyle = false, useClassicStyle = false,
    barColorUseAccent = true, barColor = C(0.35, 0.55, 0.8), barFillAlpha = 1,
    fontSize = 11, leftTextUseClassColor = false, leftTextColor = WHITE,
    rightTextUseClassColor = false, rightTextUseThreatGradient = false, rightTextColor = WHITE,
    leftTextOffsetX = 0, leftTextOffsetY = 0, rightTextOffsetX = 0, rightTextOffsetY = 0,
    bgR = 0, bgG = 0, bgB = 0, bgAlpha = 0.75, bgTexture = "none",
    windowBorderTexture = "solid", windowBorderSize = 0, windowBorderColor = C(0, 0, 0, 1), windowBorderIncludeHeader = true,
    windowBorderGradientEnabled = false, windowBorderGradientColor = C(0.2, 0.2, 0.8), windowBorderGradientDir = "HORIZONTAL",
    barBgR = 0, barBgG = 0, barBgB = 0, barBgAlpha = 0, barBgUseClassColor = false,
    standaloneTimer = false, standaloneTimerSize = 26, standaloneTimerDecimal = false, standaloneTimerUseAccent = false,
    standaloneTimerColor = WHITE, standaloneTimerAnchor = "free", standaloneTimerStrata = "HIGH",
    standaloneTimerShowOOC = false, standaloneTimerDesatOOC = false, standaloneTimerWidth = 70, standaloneTimerHeight = 32,
    standaloneTimerBackgroundColor = C(0, 0, 0, 0), standaloneTimerBorderColor = C(0, 0, 0, 1), standaloneTimerBorderSize = 0,
    standaloneTimerFont = "__global", standaloneTimerOutline = "INHERIT",
    refreshRate = 1, unsafeRefreshRate = false, hideResetButton = false,
    toggleIncludeTimer = false, toggleIncludeSpellHistory = false,
    hdrBgColor = C(0.106, 0.106, 0.106), hdrBgAlpha = 1, hdrBottomBorderSize = 0, hdrBottomBorderColor = C(0, 0, 0, 1),
    hdrHeight = 22, hdrFontSize = 11, hdrTextOffX = 0, hdrTextOffY = 0, hdrIconSize = 22,
    hdrMouseoverIcons = false, hdrTextUseAccent = true, hdrTextColor = WHITE,
    borderTexture = "solid", borderSize = 0, borderR = 0, borderG = 0, borderB = 0, borderA = 1,
    borderFollowFill = false, borderFollowFillIcon = false,
    visibility = "always", hoverTooltipScale = 100, hideNumbers = false,
}
local SH_DEF = {
    iconEnabled = false, barEnabled = false, growDirection = "LEFT", iconSize = 36, iconZoom = 0.08, iconFadeTime = 0,
    iconSpacing = 1, iconCount = 5, iconOpacity = 1, iconAnimation = "none", maxBars = 5, hideTopBar = false,
    barWidth = 300, barLocked = false, barColorUseClass = false, barColorUseAccent = false,
    barColor = C(0.298, 0.565, 0.494), barOpacity = 1, spellHistoryBarTexture = "match", textSize = 11,
    textColorUseAccent = false, textColor = WHITE, shBarHeight = 20, bgR = 0, bgG = 0, bgB = 0, bgAlpha = 0.25,
}

local function Source(raw, def)
    local d = U.DeepCopy(raw)
    for k, v in pairs(def) do
        local cur = d[k]
        if cur == nil then
            d[k] = U.DeepCopy(v)
        elseif type(v) == "table" and type(cur) == "table" then
            for ck, cv in pairs(v) do if cur[ck] == nil then cur[ck] = cv end end
        end
    end
    return d
end

local function Col(c, alpha) return H.Color(c, alpha) end
local function RGB(r, g, b) return { H.Num(r, 0), H.Num(g, 0), H.Num(b, 0) } end
local function RGBA(r, g, b, a) return { H.Num(r, 0), H.Num(g, 0), H.Num(b, 0), H.Num(a, 1) } end

-- "sm:<name>" = LibSharedMedia name; internal textures follow the theme
local function Bar(name, keepMatch)
    if keepMatch and name == "match" then return "match" end
    if type(name) ~= "string" or not name:find("^sm:") then return "" end
    return H.Statusbar(name)
end

local function Clamp(v, lo, hi, fallback)
    v = H.Num(v, fallback)
    return math.min(math.max(v, lo), hi)
end

local NUMBER_FORMAT = { [0] = "persec", [1] = "total", [2] = "paren", [3] = "pipe" }
local VISIBILITY = {
    always = "always", never = "never", mouseover = "mouseover", in_combat = "combat", out_of_combat = "ooc",
    in_raid = "raid", in_party = "party", solo = "solo",
}
local OUTLINE = { INHERIT = "global", NONE = "", OUTLINE = "OUTLINE", THICKOUTLINE = "THICKOUTLINE" }
local VALID_TYPES = { [0] = true, [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true,
                      [7] = true, [8] = true, [9] = true, [10] = true }

-------------------------------------------------------------------------------
-- Windows (settings + positions)
-------------------------------------------------------------------------------
local function WindowPos(eui, ctx, id, wdb, w, h)
    local p = wdb.position
    local pos
    if type(p) == "table" then
        if p.point then
            pos = { point = p.point, relPoint = p.relPoint or p.relativePoint or p.point, x = H.Num(p.x, 0), y = H.Num(p.y, 0) }
        elseif p.x and p.y then
            pos = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = H.Num(p.x, 0), y = H.Num(p.y, 0) }
        end
    end
    -- anchored to another element in their unlock mode: the layout resolver
    -- turns it into an absolute position (or keeps the link to our element)
    if M.Layout and eui.root then
        local L = M.Layout.For(ctx, eui)
        L:Add(id, w, h, pos, nil)
        if L:Anchor(id) then return L:ToMover(id, { point = "TOPLEFT" }) end
    end
    if not pos then return nil end
    return ctx:Pos("eui", pos.point, "UIParent", pos.relPoint, pos.x, pos.y)
end

local function ConvertWindows(d, out, eui, ctx, prof)
    local list = type(d.windows) == "table" and d.windows or {}
    local n = math.min(5, math.max(1, H.Num(d.windowCount, #list)))
    out.windows = {}
    for i = 1, n do
        local s = type(list[i]) == "table" and list[i] or {}
        local w = {}
        local meter = H.Num(s.curDMType)
        w.meter = (meter and VALID_TYPES[meter]) and meter or 0
        local session = H.Num(s.curSession)
        w.session = (session == 0 or session == 1) and session or 1
        local sw = Clamp(ctx:Scale(H.Num(s.width, 375), "eui"), 150, 900, 375)
        local sh = Clamp(ctx:Scale(H.Num(s.height, 150), "eui"), 50, 900, 150)
        w.width, w.height = U.Round(sw), U.Round(sh)
        w.locked = s.locked == true
        w.snap = s.snapDisabled ~= true
        w.hideTimer = s.hideTimer == true
        w.hideInDungeon = s.hideInDungeon == true
        w.hideInRaid = s.hideInRaid == true
        w.hideInDelve = s.hideInDelve == true
        w.hideInPvP = s.hideInPvP == true
        w.hideOutside = s.hideOutOfInstance == true
        w.autoSwapMythic = s.autoSwapMythic == true
        w.autoCurrent = s.autoCurrentOnCombat == true
        w.syncSegments = s.syncSegments == true
        local ms = H.Num(s.mythicStartDMType)
        w.mythicStartType = (ms and VALID_TYPES[ms]) and ms or -1
        out.windows[i] = w
        -- position in their (unscaled) units -> our mover
        local pos = WindowPos(eui, ctx, "EDM_Win" .. i, s, H.Num(s.width, 375), H.Num(s.height, 150))
        if pos then
            ctx:SetMover(prof, "DM_Win" .. i, pos)
            ctx:Mapped(MOD, "windows[" .. i .. "].position", "movers.DM_Win" .. i)
        end
    end
    ctx:Mapped(MOD, ("%d windows (meter, segment, size, lock, timer, hide rules, Mythic+ options)"):format(n), "damagemeter.windows")
end

-------------------------------------------------------------------------------
-- Shared settings
-------------------------------------------------------------------------------
local function ConvertGeneral(d, out, ctx)
    if type(d.bookmarks) == "table" then
        local list = {}
        for _, t in ipairs(d.bookmarks) do
            local v = H.Num(t)
            if v and VALID_TYPES[v] then list[#list + 1] = v end
        end
        if #list > 0 then
            out.bookmarks, out.bookmarksSet = list, true
            ctx:Mapped(MOD, "bookmarks", "damagemeter.bookmarks")
        end
    end
    out.refreshRate = Clamp(d.refreshRate, 0.2, 2, 1)
    out.unsafeRefresh = d.unsafeRefreshRate == true
    if not out.unsafeRefresh and out.refreshRate < 0.5 then out.refreshRate = 0.5 end
    out.numberFormat = NUMBER_FORMAT[H.Num(d.numberFormat, 2)] or "paren"
    out.forceEnglish = d.forceEnglishUnits == true
    out.hideReset = d.hideResetButton == true
    out.pinSelf = d.showPinnedSelf == true
    out.playerMarker = d.showPlayerMarker == true
    out.toggleTimer = d.toggleIncludeTimer == true
    out.toggleSpellHistory = d.toggleIncludeSpellHistory == true
    out.hideBlizzard = true
    ctx:Mapped(MOD, "refreshRate / numberFormat / forceEnglishUnits / hideResetButton / showPinnedSelf / showPlayerMarker / keybind scope", "damagemeter")
    if d.nameFormat ~= nil then ctx:Unmapped(MOD, "nameFormat=" .. tostring(d.nameFormat), "own name formats in GravityUI (short / full / trim)") end
    if d.resetDataKey or d.toggleWindowsKey then
        ctx:Unmapped(MOD, "resetDataKey / toggleWindowsKey", "set the keys under Key Bindings > AddOns > GravityUI - Damage Meter")
    end

    -- visibility
    local vis = VISIBILITY[d.visibility] or "always"
    if d.visOnlyInstances and vis == "always" then vis = "instance" end
    out.visibility = vis
    out.visData = (d.visOnlyHasData and "only") or (d.visHideHasData and "hide") or "ignore"
    out.visHideMounted = d.visHideMounted == true
    out.visHideResting = d.visHideResting == true
    ctx:Mapped(MOD, "visibility (+ has data, mounted, resting)", "damagemeter.visibility")
    for _, k in ipairs({ "visHideInstances", "visOnlyDungeons", "visHideDungeons", "visHideHousing", "visOnlyHousing", "visOnlyMounted",
                         "visHideDragonriding", "visOnlySkyriding", "visHideNoTarget", "visHideWithTarget", "visHideNoEnemy",
                         "visHideWithEnemy", "visOnlyResting", "visOnlyVehicle", "visHideVehicle", "visOnlyPartyMode", "visHidePartyMode" }) do
        if d[k] then ctx:Unmapped(MOD, k, "visibility condition not in GravityUI") end
    end
    if type(d.visibility) == "string" and not VISIBILITY[d.visibility] then
        ctx:Unmapped(MOD, "visibility=" .. d.visibility, "shown always")
    end
end

local function ConvertLook(d, out, ctx)
    out.look = (d.useClassicStyle and "classic") or (d.useBlizzardStyle and "blizzard") or "gravity"
    out.bg = {
        color = RGB(d.bgR, d.bgG, d.bgB),
        alpha = Clamp(d.bgAlpha, 0, 1, 0.75),
        texture = "none",
    }
    if type(d.bgTexture) == "string" and d.bgTexture:find("^sm:") then
        local t = H.Statusbar(d.bgTexture)
        out.bg.texture = (t ~= "" and t) or "none"
    end
    local bd = { includeHeader = d.windowBorderIncludeHeader ~= false }
    bd.size = U.Round(Clamp(d.windowBorderSize, 0, 6, 0))
    bd.colorMode = (d.windowBorderColorMode == "class" and "class") or (d.windowBorderColorMode == "accent" and "accent") or "custom"
    bd.color = Col(d.windowBorderColor, true)
    bd.gradient = d.windowBorderGradientEnabled == true
    bd.gradientColor = Col(d.windowBorderGradientColor)
    bd.gradientEnd = (d.windowBorderGradientEndMode == "class" and "class") or (d.windowBorderGradientEndMode == "accent" and "accent") or "custom"
    bd.gradientDir = d.windowBorderGradientDir == "VERTICAL" and "VERTICAL" or "HORIZONTAL"
    out.border = bd
    if bd.size > 0 and d.windowBorderTexture and d.windowBorderTexture ~= "solid" then
        ctx:Unmapped(MOD, "windowBorderTexture=" .. tostring(d.windowBorderTexture), "plain pixel border in GravityUI")
    end
    if H.Num(d.windowCornerRadius, 0) > 0 then ctx:Unmapped(MOD, "windowCornerRadius", "square windows in GravityUI") end

    local tc = {
        size = U.Round(Clamp(d.hdrFontSize, 7, 24, 11)), font = "", outline = "global",
        accent = d.hdrTextUseAccent ~= false, color = Col(d.hdrTextColor),
        x = U.Round(Clamp(d.hdrTextOffX, -20, 20, 0)), y = U.Round(Clamp(d.hdrTextOffY, -20, 20, 0)),
    }
    out.header = {
        height = U.Round(Clamp(d.hdrHeight, 14, 40, 22)),
        color = Col(d.hdrBgColor), alpha = Clamp(d.hdrBgAlpha, 0, 1, 1),
        lineSize = U.Round(Clamp(d.hdrBottomBorderSize, 0, 4, 0)), lineColor = Col(d.hdrBottomBorderColor, true),
        mouseoverIcons = d.hdrMouseoverIcons == true,
        title = tc,
    }
    -- header buttons: only explicit choices of the source (its defaults =
    -- white glyphs at size 22) are kept; otherwise our defaults apply
    local hs = H.Num(d.hdrIconSize, 22)
    if hs ~= 22 then out.header.buttonSize = U.Round(Clamp(hs + 2, 14, 32, 24)) end
    if d.iconColorUseAccent == true then
        out.header.iconColorMode = "accent"
    else
        local ic = Col(d.iconColor)
        if ic and not (ic[1] == 1 and ic[2] == 1 and ic[3] == 1) then
            out.header.iconColorMode, out.header.iconColor = "custom", ic
        end
    end
    ctx:Mapped(MOD, "style / background / window border / header / title", "damagemeter.bg|border|header")
end

local ICON_STYLE = { spec = "spec", blizzard = "class", none = "none" }

local function ConvertBars(d, out, ctx)
    local b = {
        texture = Bar(d.barTexture),
        height = U.Round(Clamp(ctx:Scale(H.Num(d.barHeight, 18), "eui"), 8, 40, 18)),
        spacing = U.Round(Clamp(d.barSpacing, -1, 10, 2)),
        alpha = Clamp(d.barFillAlpha, 0.05, 1, 1),
        classColor = d.showClassColor ~= false,
        useAccent = d.barColorUseAccent ~= false,
        color = Col(d.barColor),
        iconStyle = ICON_STYLE[d.iconStyle] or "class",
        iconZoom = Clamp(d.classIconZoom, 0, 0.2, 0.07),
        iconSeparator = d.iconSeparator == true,
        track = { alpha = Clamp(d.barBgAlpha, 0, 1, 0), color = RGB(d.barBgR, d.barBgG, d.barBgB), classColor = d.barBgUseClassColor == true },
        border = {
            size = U.Round(Clamp(d.borderSize, 0, 4, 0)), color = RGBA(d.borderR, d.borderG, d.borderB, d.borderA),
            followFill = d.borderFollowFill == true, includeIcon = d.borderFollowFillIcon == true, separators = d.barSeparators == true,
        },
        iconBorder = {
            size = d.customIconBorder and U.Round(Clamp(d.iconBorderSize, 0, 4, 0)) or 0,
            color = RGBA(d.iconBorderR, d.iconBorderG, d.iconBorderB, d.iconBorderA),
        },
    }
    out.bars = b
    if not ICON_STYLE[d.iconStyle] then ctx:Unmapped(MOD, "iconStyle=" .. tostring(d.iconStyle), "class icons in GravityUI") end
    if d.borderTexture and d.borderTexture ~= "solid" and b.border.size > 0 then
        ctx:Unmapped(MOD, "borderTexture=" .. tostring(d.borderTexture), "plain pixel border in GravityUI")
    end
    if H.Num(d.barCornerRadius, 0) > 0 then ctx:Unmapped(MOD, "barCornerRadius", "square bars in GravityUI") end

    local base = H.Num(d.fontSize, 11)
    out.text = {
        ranks = d.hideNumbers ~= true,
        left = {
            size = U.Round(Clamp(d.leftFontSize, 7, 24, base)), font = "", outline = "global",
            classColor = d.leftTextUseClassColor == true, color = Col(d.leftTextColor),
            x = U.Round(Clamp(d.leftTextOffsetX, -20, 20, 0)), y = U.Round(Clamp(d.leftTextOffsetY, -20, 20, 0)),
        },
        right = {
            size = U.Round(Clamp(d.rightFontSize, 7, 24, base)), font = "", outline = "global",
            mode = (d.rightTextUseThreatGradient and "gradient") or (d.rightTextUseClassColor and "class") or "custom",
            color = Col(d.rightTextColor),
            x = U.Round(Clamp(d.rightTextOffsetX, -20, 20, 0)), y = U.Round(Clamp(d.rightTextOffsetY, -20, 20, 0)),
        },
    }
    out.breakdown = {
        hover = d.showHoverTooltip ~= false,
        spellTooltips = d.showSpellTooltips ~= false,
        texture = Bar(d.breakdownBarTexture, true),
        scale = Clamp(H.Num(d.hoverTooltipScale, 100) / 100, 0.8, 1.5, 1),
        anchor = ({ row = "row", center = "center", left = "left", right = "right" })[d.breakdownAnchorPoint] or "row",
        moreSpells = d.showAllBreakdownSpells ~= false,
    }
    ctx:Mapped(MOD, "bars / icons / bar background / bar border / texts / hover breakdown", "damagemeter.bars|text|breakdown")
end

local function ConvertTimer(d, out, ctx, prof)
    local font = H.Font and H.Font(d.standaloneTimerFont) or nil
    local align = d.standaloneTimerTextAlign
    if align ~= "LEFT" and align ~= "CENTER" and align ~= "RIGHT" then
        align = d.standaloneTimerAlignLeft and "LEFT" or "CENTER"
    end
    local anchors = { free = true, topleft = true, topright = true, bottomleft = true, bottomright = true }
    out.timer = {
        enabled = d.standaloneTimer == true,
        size = U.Round(Clamp(d.standaloneTimerSize, 10, 40, 26)),
        font = font or "", outline = OUTLINE[d.standaloneTimerOutline] or "global",
        align = align, decimal = d.standaloneTimerDecimal == true,
        width = U.Round(Clamp(d.standaloneTimerWidth, 40, 200, 70)), height = U.Round(Clamp(d.standaloneTimerHeight, 20, 80, 32)),
        bgColor = Col(d.standaloneTimerBackgroundColor, true), borderColor = Col(d.standaloneTimerBorderColor, true),
        borderSize = U.Round(Clamp(d.standaloneTimerBorderSize, 0, 4, 0)),
        strata = d.standaloneTimerStrata or "HIGH", accent = d.standaloneTimerUseAccent == true,
        color = Col(d.standaloneTimerColor), showOOC = d.standaloneTimerShowOOC == true, desatOOC = d.standaloneTimerDesatOOC == true,
        anchor = anchors[d.standaloneTimerAnchor] and d.standaloneTimerAnchor or "free",
    }
    local p = d.standaloneTimerPos
    if type(p) == "table" and p.point then
        ctx:SetMover(prof, "DM_Timer", ctx:Pos("eui", p.point, "UIParent", p.relPoint or p.point, p.x, p.y))
        ctx:Mapped(MOD, "standaloneTimerPos", "movers.DM_Timer")
    end
    ctx:Mapped(MOD, "standalone combat timer", "damagemeter.timer")
end

local function ConvertSpellHistory(raw, out, ctx, prof)
    local s = Source(type(raw) == "table" and raw or {}, SH_DEF)
    local mode = (s.barColorUseClass and "class") or (s.barColorUseAccent and "accent") or "custom"
    local anim = ({ none = "none", slide = "slide", fly = "fly" })[s.iconAnimation] or "none"
    out.spellHistory = {
        iconEnabled = s.iconEnabled == true,
        growDirection = ({ LEFT = "LEFT", RIGHT = "RIGHT", UP = "UP", DOWN = "DOWN" })[s.growDirection] or "LEFT",
        iconSize = U.Round(Clamp(ctx:Scale(H.Num(s.iconSize, 36), "eui"), 16, 64, 36)),
        iconZoom = Clamp(s.iconZoom, 0, 0.2, 0.08),
        iconCount = U.Round(Clamp(s.iconCount, 1, 10, 5)),
        iconSpacing = U.Round(Clamp(s.iconSpacing, 0, 10, 1)),
        iconOpacity = Clamp(s.iconOpacity, 0.1, 1, 1),
        iconAnimation = anim,
        iconFadeTime = U.Round(Clamp(s.iconFadeTime, 0, 60, 0)),
        iconHideInDungeon = s.iconHideInDungeon == true, iconHideInRaid = s.iconHideInRaid == true,
        iconHideInDelve = s.iconHideInDelve == true, iconHideInPvP = s.iconHideInPvP == true,
        iconHideOutside = s.iconHideOutOfInstance == true,
        barEnabled = s.barEnabled == true,
        barWidth = U.Round(Clamp(ctx:Scale(H.Num(s.barWidth, 300), "eui"), 120, 600, 300)),
        barHeight = U.Round(Clamp(ctx:Scale(H.Num(s.shBarHeight, 20), "eui"), 12, 32, 20)),
        maxBars = U.Round(Clamp(s.maxBars, 1, 10, 5)),
        hideTopBar = s.hideTopBar == true,
        barLocked = s.barLocked == true,
        barTexture = Bar(s.spellHistoryBarTexture, true),
        barColorMode = mode,
        barColor = Col(s.barColor),
        barOpacity = Clamp(s.barOpacity, 0.1, 1, 1),
        textSize = U.Round(Clamp(s.textSize, 8, 16, 11)),
        textAccent = s.textColorUseAccent == true,
        textColor = Col(s.textColor),
        bgColor = RGB(s.bgR, s.bgG, s.bgB),
        bgAlpha = Clamp(s.bgAlpha, 0, 1, 0.25),
        barHideInDungeon = s.barHideInDungeon == true, barHideInRaid = s.barHideInRaid == true,
        barHideInDelve = s.barHideInDelve == true, barHideInPvP = s.barHideInPvP == true,
        barHideOutside = s.barHideOutOfInstance == true,
    }
    for key, mover in pairs({ iconPos = "DM_SpellIcons", barPos = "DM_SpellBars" }) do
        local p = s[key]
        if type(p) == "table" and p.point then
            ctx:SetMover(prof, mover, ctx:Pos("eui", p.point, "UIParent", p.relPoint or p.point, p.x, p.y))
            ctx:Mapped(MOD, "spellHistory." .. key, "movers." .. mover)
        end
    end
    ctx:Mapped(MOD, "spell history (icon strip + bar list)", "damagemeter.spellHistory")
end

GUI:RegisterMigrator(MOD, {
    label = "Damage Meter",
    order = 55,
    available = function() return GUI.defaults.profile.damagemeter ~= nil end,
    replacesAddons = { SRC_ADDON },
    fromEUI = function(eui, prof, ctx)
        local raw = eui:Module(SRC_ADDON)
        if type(raw) ~= "table" then return end
        local dm = type(raw.dm) == "table" and raw.dm or raw
        if next(dm) == nil then return end
        local d = Source(dm, DEF)
        local out = H.Section(prof, MOD)
        ConvertGeneral(d, out, ctx)
        ConvertWindows(d, out, eui, ctx, prof)
        ConvertLook(d, out, ctx)
        ConvertBars(d, out, ctx)
        ConvertTimer(d, out, ctx, prof)
        ConvertSpellHistory(dm.spellHistory, out, ctx, prof)
    end,
})
