-------------------------------------------------------------------------------
-- GravityUI - Migration: Party & Raid
--
-- v1 had no group frames: everything comes from the raid frame module of the
-- external suite ("legacy_eui"). Its saved data is a flat table per profile
-- (EllesmereUIDB.profiles[p].addons.EllesmereUIRaidFrames):
--   * raid settings are plain keys (frameWidth, healthColorMode ...)
--   * party settings are dedicated "party*" keys plus "party_<key>" copies of
--     raid keys, which only count while their section is unsynced
--     (partySyncSections[section] == false); otherwise party reads the raid key
--   * only values that differ from the suite's defaults are saved, so the
--     defaults that matter for the conversion are listed below (DEF)
-- The click-cast bindings live account-wide (EllesmereUIDB.clickCast) and go
-- to global.clickcast.
--
-- fromEUI writes a COMPLETE profile.partyraid section: a deep copy of the
-- module defaults with every mapped value written over it, so a re-import
-- (/gui import partyraid) replaces the whole section consistently.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

local KEY = "partyraid"
local SRC_ADDON = "EllesmereUIRaidFrames"

-------------------------------------------------------------------------------
-- Source defaults (missing keys = these values)
-------------------------------------------------------------------------------
local function C255(r, g, b) return { r / 255, g / 255, b / 255 } end
local WHITE, BLACK = { 1, 1, 1 }, { 0, 0, 0 }

local DEF = {
    -- size & layout
    frameWidth = 125, frameHeight = 60, cellSpacing = -1, groupSpacing = -1,
    raidCompactMode = false, raidGridMode = false, partyCompactMode = false,
    groupGrowth = "RIGHT", groupGridSize = 2, unitGrowth = "DOWN", groupGrowthCentered = false,
    sortMode = "ROLE", roleOrder = { "TANK", "HEALER", "DAMAGER" }, prioritizeClass = false,
    showSelfFirst = true, showSelfLast = false, mergeGroups = false, customGroupOrder = false,
    visibleGroups = { true, true, true, true, true, true, false, false },
    hideEmptyGroups = true, excludeHiddenGroupsFromSize = true, mythicRaidHideGroups = false,
    showWhenSolo = false, showWhenGroup = false, showWhenRaid = true, frameStrata = "LOW",
    oorAlpha = 0.4, showTooltip = true, freeRightClickCamera = false,
    autoResizeIndicators = false, autoResizeTrackedBuffs = true,
    -- health
    healthBarTexture = "atrocity", healthBarOpacity = 100, textureBg = false, healthColorMode = "class",
    customFillColor = C255(37, 193, 29), dynamicColor100 = { 0, 1, 0 }, dynamicColor50 = { 1, 1, 0 },
    dynamicColor0 = { 1, 0, 0 }, dynamicLow = 0, dynamicHigh = 100,
    customBgColor = C255(17, 17, 17), bgClassColored = false, bgDarkness = 50,
    healthVerticalFill = false, healthInvertFill = false, smoothBars = true,
    healthGradientEnabled = false, bgGradientEnabled = false,
    -- power
    showPowerBar = true, powerHeight = 4, powerBgDarkness = 40, powerBgColor = C255(107, 107, 107),
    powerBgPowerColored = false, powerBorderStyle = "eui", powerShowForHealer = true,
    powerShowForTank = true, powerShowForDPS = false, powerUniformAnchors = false,
    extendHealthBehindPower = false, powerGradientEnabled = false,
    -- top name bar
    topNameBarEnabled = false,
    -- texts
    nameSize = 10, nameMaxLength = 15, nameColorMode = "custom", nameCustomColor = WHITE,
    namePosition = "topleft", nameOffsetX = 0, nameOffsetY = 0,
    levelTextSize = 10, levelTextPosition = "none", levelTextOffsetX = 0, levelTextOffsetY = 0,
    healthTextMode = "none", healthTextColorMode = "custom", healthTextCustomColor = WHITE,
    healthTextSize = 9, healthTextPosition = "center", healthTextOffsetX = 0, healthTextOffsetY = 0,
    healthText2Mode = "none", healthText2ColorMode = "custom", healthText2CustomColor = WHITE,
    healthText2Size = 9, healthText2Position = "bottom", healthText2OffsetX = 0, healthText2OffsetY = 0,
    powerTextMode = "none", powerTextColorMode = "custom", powerTextCustomColor = WHITE,
    powerTextSize = 8, powerTextPosition = "bottom", powerTextOffsetX = 0, powerTextOffsetY = 0,
    healAbsorbTextMode = "none", healAbsorbTextColorMode = "custom", healAbsorbTextCustomColor = { 1, 0.3, 0.3 },
    healAbsorbTextSize = 9, healAbsorbTextPosition = "center", healAbsorbTextOffsetX = 0, healAbsorbTextOffsetY = 0,
    -- border
    borderSize = 1, borderColor = BLACK, borderClassColored = false, borderGradientEnabled = false,
    borderAlpha = 1, borderTexture = "solid", cornerRadius = 0,
    -- absorbs
    absorbStyle = "striped", absorbOpacity = 90, absorbColor = WHITE, showOvershield = true,
    healAbsorbStyle = "clean", healAbsorbOpacity = 75, healAbsorbColor = { 0.8, 0.15, 0.15 },
    healPrediction = false, healPredOpacity = 75, healPredColor = C255(102, 243, 102),
    absorbEdgeMode = "overlay", healAbsorbEdgeMode = "overlay", healAbsorbOverDispel = false,
    maxHealthStyle = "maxHealthStripes", maxHealthColor = { 0.7, 0.1, 0.1 }, maxHealthOpacity = 100,
    absorbBarEnabled = false, healAbsorbBarPosition = "none",
    -- indicators
    roleIconStyle = "modern", roleText = false, roleIconSize = 13, roleIconPosition = "bottomleft",
    roleIconOffsetX = 0, roleIconOffsetY = 0, roleIconHideInCombat = false, roleIconOnNameBar = false,
    showRoleForTank = true, showRoleForHealer = true, showRoleForDPS = false,
    showRaidMarker = true, raidMarkerSize = 16, raidMarkerPosition = "center",
    raidMarkerOffsetX = 0, raidMarkerOffsetY = 0,
    showPingMarker = true, pingMarkerPosition = "center",
    showReadyCheck = true, showSummonPending = true, showIncomingRez = true, readyCheckSize = 20,
    readyCheckPosition = "center", readyCheckOffsetX = 0, readyCheckOffsetY = 0,
    threatBorderSize = 2, threatCustomBorder = false,
    showLeaderIcon = false, showLeaderIconInCombat = true, leaderIconPosition = "top", leaderIconSize = 14,
    leaderIconOffsetX = 0, leaderIconOffsetY = 0,
    showCombatIndicator = false, combatIndicatorStyle = "standard", combatIndicatorSize = 16,
    combatIndicatorPosition = "right", combatIndicatorOffsetX = 0, combatIndicatorOffsetY = 0,
    statusTextPosition = "center", statusTextOffsetX = 0, statusTextOffsetY = 0, statusTextSize = 12,
    statusTextColor = WHITE, statusShowAFK = false,
    showGroupNumbers = false,
    hoverBorderEnabled = true, hoverBorderSize = 1, hoverBorderColor = WHITE, hoverBorderAlpha = 1,
    targetBorderEnabled = true, targetBorderSize = 1, targetBorderColor = WHITE, targetBorderAlpha = 1,
    -- dispels
    dispelBorderSize = 0, dispelOverlay = "fill", dispelOverlayOpacity = 100, dispelShowAll = true,
    showDispelIcons = false, dispelIconPosition = "right", dispelIconOffsetX = 0, dispelIconOffsetY = 0,
    dispelIconSize = 16, dispelCustomBorder = false, dispelClockBorder = false,
    dispellableDebuffLocation = "same",
    dispelColorMagic = { 0.349, 0.475, 1.0 }, dispelColorCurse = { 0.636, 0, 0.64 },
    dispelColorDisease = { 0.671, 0.384, 0.098 }, dispelColorPoison = { 0, 0.706, 0.286 },
    dispelColorBleed = { 0.75, 0.15, 0.15 },
    statusColorOffline = C255(0x66, 0x66, 0x66), statusColorDead = C255(0x24, 0x17, 0x17),
    -- auras
    debuffFilter = "all", hideLustDebuff = true, buffHideTooltips = true, debuffHideTooltips = true,
    debuffSize = 18, debuffCap = 3, debuffPosition = "bottomright", debuffOffsetX = 0, debuffOffsetY = 0,
    debuffGrowDirection = "LEFT", debuffPerRow = 5, debuffWrapDirection = "UP", debuffSpacing = 1,
    debuffBorderSize = 1, debuffBorderColor = BLACK, debuffShowStacks = true, debuffStacksTextSize = 8,
    debuffShowSwipe = true, debuffShowDurText = false, debuffDurTextSize = 8,
    -- party
    partyFrameWidth = 125, partyFrameHeight = 60, partyShowWhenSolo = false, partySmallRaid = false,
    partyCenterWhenSolo = false, partySortMode = "ROLE", partyPrioritizeClass = false,
    partyShowSelfFirst = true, partySelfLast = false, partyHorizontal = false, partyFlipGrowth = false,
    partyHideSelf = false, partyHideSelfPet = false,
    partyShowTargets = false, partyTargetIncludeSelf = false, partyTargetHealthColorMode = "class",
    partyTargetCustomFillColor = C255(37, 193, 29), partyTargetDynamicColor100 = { 0, 1, 0 },
    partyTargetDynamicColor50 = C255(0xEC, 0xEC, 0x32), partyTargetDynamicColor0 = C255(0xE3, 0x30, 0x30),
    partyTargetBgClassColored = false, partyTargetCustomBgColor = C255(17, 17, 17), partyTargetBgDarkness = 50,
    partyTargetTextClassColored = false, partyTargetCustomTextColor = WHITE,
    partyTargetOffsetX = 0, partyTargetOffsetY = 0, partyTargetWidth = 70, partyTargetHeight = 33,
    partyPortraitStyle = "none", partyPortraitMode = "2d", partyPortraitSide = "left", partyPortraitSize = 0,
    partyPortraitShape = "portrait", partyPortraitBorderColor = BLACK, partyPortraitBorderClassColor = true,
    partyPortraitOverlayOpacity = 25,
}
for n = 1, 4 do
    local p = "customText" .. n
    DEF[p .. "Position"], DEF[p .. "Size"], DEF[p .. "ColorMode"], DEF[p .. "CustomColor"] = "none", 10, "custom", WHITE
    DEF[p .. "OffsetX"], DEF[p .. "OffsetY"] = 0, 0
end
-- name bar, role text, ping, group numbers, absorb strips, border / power border extras
for k, v in pairs({
    topNameBarHeight = 20, topNameBarDivider = false, topNameBarDividerMatchColor = false,
    topNameBarBgColor = C255(17, 17, 17), topNameBarBgOpacity = 80, topNameBarTextSize = 11,
    topNameBarTextColorMode = "class", topNameBarTextColor = WHITE, topNameBarTextOffsetX = 0,
    topNameBarTextOffsetY = 0, topNameBarTextAlign = "center", topNameBarBottom = false,
    roleTextTankColor = C255(59, 130, 246), roleTextHealerColor = C255(32, 201, 151), roleTextDPSColor = C255(240, 100, 54),
    pingMarkerSize = 30, pingMarkerOffsetX = 0, pingMarkerOffsetY = 0,
    groupNumberSize = 10, groupNumberColor = { 1, 1, 1, 0.75 }, groupNumberOffsetX = 0, groupNumberOffsetY = 0,
    absorbBarHeight = 4, absorbBarColor = WHITE, absorbBarGrowDir = "up",
    healAbsorbBarHeight = 4, healAbsorbBarColor = C255(200, 29, 29), healAbsorbBarGrowDir = "up",
    borderGradientDir = "HORIZONTAL", borderGradientColor = { 0.2, 0.2, 0.8 },
    powerBorderSize = 1, powerBorderColor = BLACK, powerBorderAlpha = 1,
    powerBorderMatchFrame = false, powerBorderMatchColor = false,
}) do DEF[k] = v end

local DEF_PETS = { party = false, raid = false, position = "right", freePos = { x = 100, y = -200 },
                   healthColor = C255(23, 172, 49), dynamicColor100 = { 0, 1, 0 },
                   dynamicColor50 = C255(0xEC, 0xEC, 0x32), dynamicColor0 = C255(0xE3, 0x30, 0x30),
                   extraWidth = 0, extraHeight = 0 }
local DEF_BOSS = { display = "never", position = "right", freePos = { x = 100, y = 0 }, freeHorizontal = false,
                   healthColor = C255(23, 172, 49), extraWidth = 0, extraHeight = 0 }

-- party_<key> overlay: key -> sync section
local SECTION = {}
local function Sec(name, keys)
    for k in keys:gmatch("%S+") do SECTION[k] = name end
end
Sec("healthBar", "healthBarTexture healthBarOpacity healthColorMode customFillColor dynamicColor100 dynamicColor50 "
    .. "dynamicColor0 dynamicLow dynamicHigh healthGradientEnabled healthGradientDir healthGradientColor "
    .. "healthGradientEndMode bgGradientEnabled bgGradientDir bgGradientColor bgGradientEndMode customBgColor "
    .. "bgClassColored bgDarkness smoothBars healPrediction healPredOpacity healPredColor healthVerticalFill "
    .. "healthInvertFill textureBg threatBorderSize threatCustomBorder")
Sec("absorbs", "absorbStyle absorbOpacity absorbColor absorbEdgeMode showOvershield overshieldMode absorbGlowLine "
    .. "absorbBarEnabled absorbBarPosition absorbBarHeight absorbBarColor absorbBarGrowDir healAbsorbBarPosition "
    .. "healAbsorbBarHeight healAbsorbBarColor healAbsorbBarGrowDir healAbsorbStyle healAbsorbOpacity "
    .. "healAbsorbColor healAbsorbEdgeMode healAbsorbBgOpacity maxHealthStyle maxHealthOpacity maxHealthColor "
    .. "maxHealthBgOpacity")
Sec("powerBar", "showPowerBar powerHeight powerBgDarkness powerBgColor powerBgPowerColored powerBorderStyle "
    .. "powerBorderMatchFrame powerBorderMatchColor powerBorderSize powerBorderColor powerBorderAlpha "
    .. "powerShowForHealer powerShowForTank powerShowForDPS smoothPowerBars powerUniformAnchors "
    .. "extendHealthBehindPower powerGradientEnabled powerGradientDir powerGradientColor")
Sec("textDisplay", "nameSize nameMaxLength nameFormat nameColorMode nameCustomColor namePosition nameOffsetX "
    .. "nameOffsetY nameTextAboveIcons levelTextSize levelTextPosition levelTextOffsetX levelTextOffsetY")
for _, p in ipairs({ "healthText", "healthText2", "powerText", "healAbsorbText",
                     "customText1", "customText2", "customText3", "customText4" }) do
    Sec("textDisplay", p .. "Mode " .. p .. "Format " .. p .. "ColorMode " .. p .. "CustomColor " .. p .. "Size "
        .. p .. "Position " .. p .. "OffsetX " .. p .. "OffsetY " .. p .. "AboveIcons")
end
Sec("indicators", "roleIconStyle roleIconSize roleIconPosition roleIconOffsetX roleIconOffsetY roleIconHideInCombat "
    .. "roleIconOnNameBar roleNameBarPosition roleNameBarOffsetX roleNameBarOffsetY roleIconBehindBorder roleText "
    .. "roleTextTankColor roleTextHealerColor roleTextDPSColor showRoleForTank showRoleForHealer showRoleForDPS "
    .. "showRaidMarker raidMarkerSize raidMarkerPosition raidMarkerOffsetX raidMarkerOffsetY showPingMarker "
    .. "pingMarkerSize pingMarkerPosition pingMarkerOffsetX pingMarkerOffsetY showReadyCheck showSummonPending "
    .. "showIncomingRez readyCheckSize readyCheckPosition readyCheckOffsetX readyCheckOffsetY statusTextPosition "
    .. "statusTextOffsetX statusTextOffsetY statusTextSize statusTextColor statusShowAFK showLeaderIcon "
    .. "showLeaderIconInCombat leaderIconPosition leaderIconSize leaderIconOffsetX leaderIconOffsetY "
    .. "showCombatIndicator combatIndicatorStyle combatIndicatorColor combatIndicatorCustomColor "
    .. "combatIndicatorSize combatIndicatorPosition combatIndicatorOffsetX combatIndicatorOffsetY borderSize "
    .. "borderColor borderAlpha borderTexture borderBehind borderTextureOffset borderTextureOffsetY "
    .. "borderTextureShiftX borderTextureShiftY cornerRadius cornerMask hoverBorderEnabled hoverBorderSize "
    .. "hoverBorderColor hoverBorderAlpha targetBorderEnabled targetBorderSize targetBorderColor targetBorderAlpha "
    .. "borderSizePx hoverBorderSizePx targetBorderSizePx")
Sec("dispels", "dispelBorderSize dispelOverlay dispelOverlayOpacity dispelShowAll showDispelIcons dispelIconPosition "
    .. "dispelIconOffsetX dispelIconOffsetY dispelIconSize dispelColorMagic dispelColorCurse dispelColorDisease "
    .. "dispelColorPoison dispelColorBleed dispelIconBorderSize dispelOverlayPosition dispelCustomBorder "
    .. "dispelClockBorder dispelClockExtraBorder dispellableDebuffLocation dispellableDebuffGrowDirection "
    .. "dispellableDebuffOffsetX dispellableDebuffOffsetY dispellableDebuffSize")
Sec("topNameBar", "topNameBarEnabled topNameBarHeight topNameBarDivider topNameBarDividerMatchColor topNameBarBgColor "
    .. "topNameBarBgOpacity topNameBarTextSize topNameBarTextColorMode topNameBarTextColor topNameBarTextOffsetX "
    .. "topNameBarTextOffsetY topNameBarTextAlign topNameBarBottom")
Sec("rangeTooltip", "oorAlpha showTooltip tooltipMode frameStrata")

-------------------------------------------------------------------------------
-- Value helpers (never error on odd data)
-------------------------------------------------------------------------------
local POINT = { topleft = "TOPLEFT", top = "TOP", topright = "TOPRIGHT", left = "LEFT", center = "CENTER",
                right = "RIGHT", bottomleft = "BOTTOMLEFT", bottom = "BOTTOM", bottomright = "BOTTOMRIGHT" }
local VALID_POINT = {}
for _, p in pairs(POINT) do VALID_POINT[p] = true end
local GROWTH = { DOWN = true, UP = true, RIGHT = true, LEFT = true }
local GROWTH_C = { DOWN = true, UP = true, RIGHT = true, LEFT = true, CENTER = true }

-- lowercase 9-point (or an uppercase one) -> our point; nil for "none"/invalid
local function Pt(v)
    if type(v) ~= "string" then return nil end
    local p = POINT[v:lower()]
    if p then return p end
    v = v:upper()
    return VALID_POINT[v] and v or nil
end

local function Dir(v, valid, fallback)
    if type(v) == "string" and valid[v:upper()] then return v:upper() end
    return fallback
end

local function Num(v, fallback) return H.Num(v, fallback) end

local function Bool(v, fallback)
    if v == nil then return fallback end
    return v and true or false
end

local function Round(v) return U.Round(v) end

local function Clamp(v, lo, hi, fallback)
    v = tonumber(v)
    if not v or v ~= v then return fallback end
    return math.min(math.max(v, lo), hi)
end

-- { r=, g=, b= [, a=] } or { r, g, b [, a] }; missing channels from the default
-- (the suite strips defaults per channel)
local function Col(v, def, withAlpha)
    def = type(def) == "table" and def or WHITE
    local t = type(v) == "table" and v or {}
    local r = Num(t.r or t[1], Num(def.r or def[1], 1))
    local g = Num(t.g or t[2], Num(def.g or def[2], 1))
    local b = Num(t.b or t[3], Num(def.b or def[3], 1))
    if withAlpha then return { r, g, b, Num(t.a or t[4], Num(def.a or def[4], 1)) } end
    return { r, g, b }
end

-- deep compare with a small tolerance (stored floats like 37/255 are defaults)
local function Same(a, b)
    if type(a) == "number" and type(b) == "number" then return math.abs(a - b) < 1e-4 end
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    local ca, cb = Col(a, { -1, -1, -1 }, true), Col(b, { -1, -1, -1 }, true)
    for i = 1, 4 do
        if math.abs(ca[i] - cb[i]) > 1e-4 then return false end
    end
    return true
end

local function Alpha100(v, fallback)
    v = tonumber(v)
    if not v then return fallback end
    return math.min(math.max(v / 100, 0), 1)
end

-- stable serialization (indicator dedupe)
local function Ser(v)
    if type(v) ~= "table" then return tostring(v) end
    local ks = {}
    for k in pairs(v) do ks[#ks + 1] = k end
    table.sort(ks, function(a, b) return tostring(a) < tostring(b) end)
    local o = {}
    for _, k in ipairs(ks) do o[#o + 1] = tostring(k) .. "=" .. Ser(v[k]) end
    return "{" .. table.concat(o, ",") .. "}"
end

-------------------------------------------------------------------------------
-- Source access: raid view (R) and the effective party view (P)
-------------------------------------------------------------------------------
local function NewSource(src, eui)
    local S = { src = src, eui = eui }
    local sync = type(src.partySyncSections) == "table" and src.partySyncSections or {}
    S.sync = sync

    local function Unsynced(sec)
        local s = sync[sec]
        -- data saved before "absorbs" existed follows the health bar section
        if s == nil and sec == "absorbs" then s = sync.healthBar end
        return s == false
    end
    S.Unsynced = Unsynced

    function S.R(k)
        local v = src[k]
        if v == nil then v = DEF[k] end
        return v
    end

    function S.P(k)
        local sec = SECTION[k]
        if sec and Unsynced(sec) then
            local v = src["party_" .. k]
            if v ~= nil then return v end
        end
        return S.R(k)
    end

    -- party-only key with a raid twin as fallback (no own default)
    function S.PT(k, raidKey)
        local v = src[k]
        if v == nil then v = DEF[k] end
        if v == nil then v = S.R(raidKey) end
        return v
    end

    function S.Sub(k, defaults)
        local t = U.DeepCopy(type(src[k]) == "table" and src[k] or {})
        if defaults then
            for dk, dv in pairs(defaults) do
                if t[dk] == nil then t[dk] = U.DeepCopy(dv) end
            end
        end
        return t
    end
    return S
end

-- report helpers bound to one layout ("raid" | "party"); party reports only
-- what differs from the raid view (synced sections were reported for raid)
local function Reporter(ctx, S, kind)
    local get = (kind == "party") and S.P or S.R
    local r = {}
    function r.Lossy(k, why)
        if Same(get(k), DEF[k]) then return end
        if kind == "party" and Same(get(k), S.R(k)) then return end
        ctx:Unmapped(KEY, kind .. "." .. k .. "=" .. tostring(get(k)), why)
    end
    -- key: skip the party note when the party value equals the raid value
    function r.Note(src, why, key)
        if key and kind == "party" and Same(get(key), S.R(key)) then return end
        ctx:Unmapped(KEY, kind .. "." .. src, why)
    end
    function r.Map(src, dst) ctx:Mapped(KEY, kind .. "." .. src, dst) end
    r.get = get
    return r
end

-------------------------------------------------------------------------------
-- Text / icon placement
--   texts: the suite anchors a text corner-to-corner on the health bar with a
--          built-in 2 px inset on edges (topleft -> +2,-2; center -> 0,0)
--   icons: the icon's point sits on the same point of the health bar (icons
--          stay inside the frame); ours place the icon CENTER on the point,
--          so half the icon size is added toward the inside
-------------------------------------------------------------------------------
local function TextXY(point, ox, oy)
    local x = (point:find("LEFT") and 2) or (point:find("RIGHT") and -2) or 0
    local y = (point:find("TOP") and -2) or (point:find("BOTTOM") and 2) or 0
    return x + Num(ox, 0), y + Num(oy, 0)
end

local function IconXY(point, size, ox, oy)
    local half = (tonumber(size) or 0) / 2
    local x = (point:find("LEFT") and half) or (point:find("RIGHT") and -half) or 0
    local y = (point:find("TOP") and -half) or (point:find("BOTTOM") and half) or 0
    return x + Num(ox, 0), y + Num(oy, 0)
end

local TEXT_COLOR = { custom = "custom", class = "class", accent = "accent", power = "power" }

local HEALTH_MODE = { percent = "[pr:perhp]", percentNoSign = "[pr:perhpnosign]", number = "[pr:hp]",
                      numberPercent = "[pr:hp] | [pr:perhp]", percentNumber = "[pr:perhp] | [pr:hp]",
                      missing = "[pr:missinghp]" }
local POWER_MODE = { percent = true, percentNoSign = true, number = true, numberPercent = true, percentNumber = true }
local HEALABSORB_MODE = { amount = true, short = true }

-- custom text tags of the suite -> our tags (nil = no equivalent)
local TAGS = {
    hp = "[pr:hp]", ["hp:abr"] = "[pr:hp]", ["hp:max"] = "[pr:maxhp]", ["hp:max:abr"] = "[pr:maxhp]",
    pp = "[pr:pp]", ["pp:abr"] = "[pr:pp]", ["pp:max"] = "[gui:maxpower]", ["pp:max:abr"] = "[gui:maxpower]",
    absorb = "[pr:absorb]", ["absorb:abr"] = "[pr:absorb]",
    healabsorb = "[pr:healabsorb]", ["healabsorb:abr"] = "[pr:healabsorbshort]",
    target = "[pr:target]", group = "[pr:group]",
}
local TAGS_LOSSY = { ["name:first"] = true, ["name:last"] = true, ["name:abbr"] = true,
                     ["target:first"] = true, ["target:last"] = true, ["target:abbr"] = true }

-- "[name] [hp:pct]%" -> "[pr:name(15)] [pr:perhp]"; returns tag, list of problems
local function ConvertTags(fmt, maxLen)
    local problems = {}
    local nameTag = (maxLen and maxLen > 0) and ("[pr:name(" .. maxLen .. ")]") or "[pr:name]"
    local out = fmt:gsub("%[([%w:]+)%](%%?)", function(tag, pct)
        local t = tag:lower()
        if t == "hp:pct" then return (pct == "%") and "[pr:perhp]" or "[pr:perhpnosign]" end
        if t == "pp:pct" then return (pct == "%") and "[pr:perpp]" or "[pr:perppnosign]" end
        if t == "name" then return nameTag .. pct end
        if TAGS[t] then return TAGS[t] .. pct end
        if TAGS_LOSSY[t] then
            problems[#problems + 1] = "[" .. tag .. "] shown as the full name"
            return ((t:find("^target")) and "[pr:target]" or nameTag) .. pct
        end
        problems[#problems + 1] = "[" .. tag .. "] has no equivalent (dropped)"
        return pct
    end)
    out = out:gsub("%s%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return out, problems
end

-------------------------------------------------------------------------------
-- Visual sections of one layout (shared by raid and party)
-------------------------------------------------------------------------------
local function DarkMode(eui)
    local prof = type(eui) == "table" and eui.profile
    local dm = type(prof) == "table" and prof.darkMode
    return type(dm) == "table" and dm or nil
end

-- absorb family texture of the suite -> ours ("stripes" | "flat" | v2 statusbar);
-- second return: true when only approximated. "none" -> nil
local function AbsorbTex(style)
    if type(style) ~= "string" or style == "none" then return nil end
    local s = style:lower()
    if s:find("^sm:") then
        local name = H.Media(style)
        local v2 = H.Statusbar(name)
        if v2 ~= "" then return v2 end
        return ((name or ""):lower():find("strip") and "stripes" or "flat"), true
    end
    if s == "clean" then return "flat" end
    if s:find("strip") then return "stripes" end
    return "stripes", true       -- Blizzard-like shield artwork
end

local STRIP_POS = { aboveRight = "above", aboveLeft = "above", topRight = "top", topLeft = "top" }

local function ConvertHealth(S, l, rep, kind)
    local get = rep.get
    local h = l.health
    local mode = get("healthColorMode")
    h.customColor = Col(get("customFillColor"), DEF.customFillColor)
    h.bgColor = Col(get("customBgColor"), DEF.customBgColor)
    h.bgAlpha = Alpha100(get("bgDarkness"), 0.5)
    h.bgMode = Bool(get("bgClassColored"), false) and "class" or "custom"
    h.opacity = Clamp(Alpha100(get("healthBarOpacity"), 1), 0.1, 1, 1)
    if mode == "dark" then
        -- the suite's dark mode = dark fill + dark background = our shared
        -- "Dark - grey missing health" mode; the background is drawn with its
        -- alpha over black, so color * alpha is the exact visible color
        h.colorMode = "darkgrey"
        local dm = DarkMode(S.eui)
        if dm then
            if dm.fillR then h.darkColor = { Num(dm.fillR, 0.14), Num(dm.fillG, Num(dm.fillR, 0.14)), Num(dm.fillB, Num(dm.fillR, 0.14)) } end
            if dm.bgR then h.bgColor = { Num(dm.bgR, 0.07), Num(dm.bgG, Num(dm.bgR, 0.07)), Num(dm.bgB, Num(dm.bgR, 0.07)) } end
            h.bgMode = "custom"
            local fa, ba = tonumber(dm.fillA), tonumber(dm.bgA)
            h.opacity = Clamp(fa, 0.1, 1, 1)
            if ba then h.bgAlpha = Clamp(ba, 0, 1, h.bgAlpha) end
        end
        local a = Num(h.bgAlpha, 1)
        h.missingColor = { h.bgColor[1] * a, h.bgColor[2] * a, h.bgColor[3] * a }
        rep.Map("healthColorMode=dark (+ dark palette)", "health.colorMode = darkgrey, darkColor / missingColor / opacity")
    elseif mode == "custom" then
        h.colorMode = "custom"
        rep.Map("healthColorMode=custom", "health.colorMode = custom")
    elseif mode == "classic" then
        h.colorMode = "gradient"
        h.gradient = { low = { 1, 0, 0 }, mid = { 1, 1, 0 }, high = { 0, 1, 0 } }
        rep.Map("healthColorMode=classic", "health.colorMode = gradient (red / yellow / green)")
    elseif mode == "customDynamic" then
        h.colorMode = "gradient"
        h.gradient = { low = Col(get("dynamicColor0"), DEF.dynamicColor0), mid = Col(get("dynamicColor50"), DEF.dynamicColor50),
                       high = Col(get("dynamicColor100"), DEF.dynamicColor100) }
        rep.Map("healthColorMode=customDynamic", "health.colorMode = gradient (3 stops)")
        rep.Lossy("dynamicLow", "no gradient thresholds in GravityUI")
        rep.Lossy("dynamicHigh", "no gradient thresholds in GravityUI")
    elseif mode == "classReactive" then
        h.colorMode = "classGradient"
        rep.Map("healthColorMode=classReactive", "health.colorMode = classGradient")
    else
        h.colorMode = "class"
        if mode ~= "class" and mode ~= nil then rep.Note("healthColorMode=" .. tostring(mode), "unknown mode, class color used") end
        rep.Map("healthColorMode=class", "health.colorMode = class")
    end
    h.vertical = Bool(get("healthVerticalFill"), false)
    rep.Map("health colors / background / opacity / vertical fill", "health.*")
    rep.Lossy("healthInvertFill", "no 'fill missing health' mode in GravityUI")
    rep.Lossy("textureBg", "no textured background in GravityUI")
    rep.Lossy("healthGradientEnabled", "no health fill gradient overlay in GravityUI")
    rep.Lossy("bgGradientEnabled", "no background gradient in GravityUI")
    if kind == "party" then
        local raidTex, partyTex = H.Statusbar(S.R("healthBarTexture")), H.Statusbar(S.P("healthBarTexture"))
        if partyTex ~= raidTex then h.texture = partyTex end
    end
    -- heal prediction (health section) lives in our absorbs table
    local ab = l.absorbs
    ab.prediction.enabled = Bool(get("healPrediction"), false)
    ab.prediction.color = Col(get("healPredColor"), DEF.healPredColor)
    ab.prediction.alpha = Clamp(Alpha100(get("healPredOpacity"), 0.75), 0.05, 1, 0.75)
    -- threat border
    local threat = Num(get("threatBorderSize"), 2)
    l.highlight.aggro.enabled = threat > 0
    if threat > 0 then l.highlight.aggro.size = Clamp(Round(threat), 1, 6, 2) end
    rep.Map("threatBorderSize / healPrediction", "highlight.aggro, absorbs.prediction")
    rep.Lossy("threatCustomBorder", "threat recolors the own border - GravityUI draws its aggro border")
end

local function ConvertAbsorbs(S, l, rep)
    local get = rep.get
    local ab = l.absorbs
    local function Tex(key, t)
        local style = get(key)
        local tex, approx = AbsorbTex(style)
        t.enabled = style ~= "none"
        if tex then t.texture = tex end
        if approx then rep.Note(key .. "=" .. tostring(style), "texture not in GravityUI - '" .. tex .. "' used", key) end
    end
    local sh = ab.shield
    Tex("absorbStyle", sh)
    sh.style = (sh.texture == "flat") and "flat" or "stripes"
    sh.color = Col(get("absorbColor"), DEF.absorbColor)
    sh.alpha = Clamp(Alpha100(get("absorbOpacity"), 0.9), 0.05, 1, 0.9)
    local os = get("overshieldMode")
    if os == nil then sh.overshield = Bool(get("showOvershield"), true) else sh.overshield = os ~= "never" end
    if os == "fromleft" then rep.Note("overshieldMode=fromleft", "overshield glow at the bar end only", "overshieldMode") end
    rep.Lossy("absorbEdgeMode", "absorbs always overlay the missing health in GravityUI")
    rep.Lossy("healAbsorbOverDispel", "no draw order option")

    -- thin absorb strips (left-growing / vertical variants have no equivalent)
    local sb = ab.shieldBar
    local bp = get("absorbBarPosition")
    if bp == nil and get("absorbBarEnabled") == true then bp = "aboveRight" end
    sb.position = STRIP_POS[bp] or "none"
    if bp and bp ~= "none" and not STRIP_POS[bp] then rep.Note("absorbBarPosition=" .. tostring(bp), "vertical strips have no equivalent", "absorbBarPosition") end
    if bp == "aboveLeft" or bp == "topLeft" then rep.Note("absorbBarPosition=" .. bp, "strips fill from the left", "absorbBarPosition") end
    sb.height = Clamp(Round(Num(get("absorbBarHeight"), 4)), 1, 20, 4)
    sb.color = Col(get("absorbBarColor"), WHITE)
    local hb = ab.healAbsorbBar
    local hp = get("healAbsorbBarPosition")
    if hp == "belowAbsorb" then hb.position = (sb.position ~= "none") and sb.position or "above"
    else hb.position = STRIP_POS[hp] or "none" end
    if hp and hp ~= "none" and hp ~= "belowAbsorb" and not STRIP_POS[hp] then
        rep.Note("healAbsorbBarPosition=" .. tostring(hp), "vertical strips have no equivalent", "healAbsorbBarPosition")
    end
    hb.height = Clamp(Round(Num(get("healAbsorbBarHeight"), 4)), 1, 20, 4)
    hb.color = Col(get("healAbsorbBarColor"), DEF.healAbsorbBarColor)

    local ha = ab.healAbsorb
    Tex("healAbsorbStyle", ha)
    ha.color = Col(get("healAbsorbColor"), DEF.healAbsorbColor)
    ha.alpha = Clamp(Alpha100(get("healAbsorbOpacity"), 0.75), 0.05, 1, 0.75)
    rep.Lossy("healAbsorbEdgeMode", "heal absorbs always overlay the current health in GravityUI")

    local ml = ab.maxHealthLoss
    Tex("maxHealthStyle", ml)
    ml.color = Col(get("maxHealthColor"), DEF.maxHealthColor)
    ml.alpha = Clamp(Alpha100(get("maxHealthOpacity"), 1), 0.05, 1, 1)
    rep.Map("absorbStyle / absorbColor / absorbOpacity / overshield / heal absorb / max health / absorb bars",
        ("absorbs.shield (texture %s) / healAbsorb / maxHealthLoss / shieldBar %s / healAbsorbBar %s"):format(
            tostring(sh.texture), sb.position, hb.position))
end

local function ConvertPower(S, l, rep)
    local get = rep.get
    local p = l.power
    local on = get("showPowerBar") ~= false
    p.healer = on and Bool(get("powerShowForHealer"), true)
    p.tank = on and Bool(get("powerShowForTank"), true)
    p.dps = on and Bool(get("powerShowForDPS"), false)
    p.height = Clamp(Round(Num(get("powerHeight"), 4)), 1, 20, 4)
    p.bgAlpha = Alpha100(get("powerBgDarkness"), 0.4)
    local bs = get("powerBorderStyle")
    p.borderStyle = (bs == "border") and "border" or ((bs == "none") and "none" or "divider")
    p.borderSize = Clamp(Round(Num(get("powerBorderSize"), 1)), 0, 4, 1)
    if p.borderSize == 0 then p.borderStyle = "none" end
    p.separator = p.borderStyle ~= "none"
    p.borderColor = Col(get("powerBorderColor"), BLACK)
    p.borderAlpha = Clamp(Num(get("powerBorderAlpha"), 1), 0, 1, 1)
    rep.Map("powerShowForHealer/Tank/DPS / powerHeight / powerBgDarkness / powerBorder*",
        "power.healer/tank/dps / height / bgAlpha / borderStyle " .. p.borderStyle)
    rep.Lossy("powerBorderMatchFrame", "power border keeps its own size")
    rep.Lossy("powerBorderMatchColor", "power border keeps its own color")
    rep.Lossy("powerBgPowerColored", "power background is always the darkened power color")
    rep.Lossy("powerBgColor", "power background is the darkened power color in GravityUI")
    rep.Lossy("extendHealthBehindPower", "no option")
    rep.Lossy("powerUniformAnchors", "icons always anchor on the health bar")
    rep.Lossy("powerGradientEnabled", "no power gradient")
end

local function ConvertBorder(S, l, rep)
    local get = rep.get
    local b = l.border
    local px = tonumber(get("borderSizePx"))
    b.size = Clamp(Round(px or Num(get("borderSize"), 1)), 0, 4, 1)
    b.color = Col(get("borderColor"), BLACK)
    b.classColor = Bool(S.R("borderClassColored"), false)       -- raid-only key (shared)
    b.alpha = Clamp(Num(get("borderAlpha"), 1), 0, 1, 1)
    -- texture: solid / pixel lines -> "" ; SharedMedia border -> its name
    local bt = get("borderTexture")
    b.texture = ""
    if type(bt) == "string" and bt:find("^sm:") then
        b.texture = H.Media(bt) or ""
        local off = tonumber(get("borderTextureOffset"))
        if off then b.offset = Clamp(off, -20, 20, 0) end
        local px2 = tonumber(get("borderSizePx"))
        if px2 and px2 > 0 then b.edgeSize = Clamp(Round(px2), 1, 32, 8) end
    elseif bt ~= nil and bt ~= "solid" and bt ~= "pixels" then
        rep.Note("borderTexture=" .. tostring(bt), "built-in border style of the suite - pixel lines used", "borderTexture")
    end
    -- gradient (raid-only keys, shared)
    b.gradient = { enabled = Bool(S.R("borderGradientEnabled"), false),
                   color = Col(S.R("borderGradientColor"), DEF.borderGradientColor),
                   dir = (S.R("borderGradientDir") == "VERTICAL") and "VERTICAL" or "HORIZONTAL" }
    rep.Map("borderSize / borderColor / borderAlpha / borderClassColored / borderTexture / borderGradient*",
        "border.size / color / alpha / classColor / texture '" .. b.texture .. "' / gradient")
    rep.Lossy("cornerRadius", "no rounded corners")

    local hl = l.highlight
    for _, which in ipairs({ "hover", "target" }) do
        local t = hl[which]
        t.enabled = Bool(get(which .. "BorderEnabled"), true)
        t.color = Col(get(which .. "BorderColor"), WHITE)
        local spx = tonumber(get(which .. "BorderSizePx"))
        t.size = Clamp(Round(spx or Num(get(which .. "BorderSize"), 1)), 1, 6, 1)
        rep.Lossy(which .. "BorderAlpha", "highlight borders are opaque")
    end
    rep.Map("hover/targetBorderEnabled / Color / Size", "highlight.hover / highlight.target")
end

-- one text slot of ours from a text of the suite; `above` follows the name's
-- setting while the text has none of its own
local function FillText(t, get, prefix, rep)
    local point = Pt(get(prefix .. "Position"))
    t.enabled = point ~= nil
    if point then
        t.point = point
        t.x, t.y = TextXY(point, get(prefix .. "OffsetX"), get(prefix .. "OffsetY"))
    end
    t.size = Clamp(Round(Num(get(prefix .. "Size"), t.size)), 6, 48, t.size)
    local cm = get(prefix .. "ColorMode")
    t.color = TEXT_COLOR[cm] or "custom"
    t.customColor = Col(get(prefix .. "CustomColor"), DEF[prefix .. "CustomColor"] or WHITE)
    t.width = 75
    local above = get(prefix .. "AboveIcons")
    if above == nil then above = get("nameTextAboveIcons") end
    t.above = above == true
    if cm ~= nil and not TEXT_COLOR[cm] then rep.Note(prefix .. "ColorMode=" .. tostring(cm), "custom color used", prefix .. "ColorMode") end
end

local NAME_FORMAT = { full = true, first = true, last = true, abbr = true }

local function ConvertTexts(S, l, rep, kind)
    local get = rep.get
    local tx = l.texts
    -- name
    local n = tx.name
    FillText(n, get, "name", rep)
    n.width = 100
    local ml = Num(get("nameMaxLength"), 15)
    n.maxLength = Clamp(Round(ml), 0, 30, 15)
    n.above = get("nameTextAboveIcons") == true
    local nf = get("nameFormat")
    n.format = NAME_FORMAT[nf] and nf or "full"
    if nf ~= nil and not NAME_FORMAT[nf] then rep.Note("nameFormat=" .. tostring(nf), "full names used", "nameFormat") end
    -- level: attached to the name or at an own position (drawn in the name color)
    local lv = tx.level
    if lv then
        local lp = get("levelTextPosition")
        FillText(lv, get, "levelText", rep)
        lv.color, lv.customColor = n.color, U.DeepCopy(n.customColor)
        if lp == "name" or lp == "nameDiv" then
            lv.enabled, lv.attach = true, lp
        elseif Pt(lp) then
            lv.enabled, lv.attach = true, "own"
        else
            lv.enabled = false
        end
    end
    -- second health text
    local h2t = tx.health2
    if h2t then
        local h2 = get("healthText2Mode")
        FillText(h2t, get, "healthText2", rep)
        h2t.enabled = h2t.enabled and HEALTH_MODE[h2] ~= nil
        if HEALTH_MODE[h2] then h2t.mode = h2 end
    end
    -- health
    local hp = tx.health
    local hm = get("healthTextMode")
    FillText(hp, get, "healthText", rep)
    hp.enabled = hp.enabled and hm ~= "none" and hm ~= nil
    if HEALTH_MODE[hm] then hp.mode = hm
    elseif hm ~= "none" and hm ~= nil then rep.Note("healthTextMode=" .. tostring(hm), "percent used", "healthTextMode") end
    -- power
    local pw = tx.power
    local pm = get("powerTextMode")
    FillText(pw, get, "powerText", rep)
    pw.enabled = pw.enabled and pm ~= "none" and pm ~= nil
    if POWER_MODE[pm] then pw.mode = pm
    elseif pm ~= "none" and pm ~= nil then rep.Note("powerTextMode=" .. tostring(pm), "percent used", "powerTextMode") end
    -- heal absorb
    local ha = tx.healAbsorb
    local am = get("healAbsorbTextMode")
    FillText(ha, get, "healAbsorbText", rep)
    ha.enabled = ha.enabled and am ~= "none" and am ~= nil
    if HEALABSORB_MODE[am] then ha.mode = am end
    -- status (dead / offline / AFK)
    local st = tx.status
    local sp = Pt(get("statusTextPosition"))
    st.enabled = sp ~= nil
    if sp then
        st.point = sp
        st.x, st.y = TextXY(sp, get("statusTextOffsetX"), get("statusTextOffsetY"))
    end
    st.size = Clamp(Round(Num(get("statusTextSize"), 12)), 6, 48, 12)
    st.color = "custom"
    st.customColor = Col(get("statusTextColor"), WHITE)
    st.afk = Bool(get("statusShowAFK"), false)
    st.width = 100
    rep.Map("name / health / power / heal absorb / status texts", "texts.*")

    -- custom texts 1-4 -> custom1-4 (tag templates converted)
    for i = 1, 4 do
        local p = "customText" .. i
        local t = tx["custom" .. i]
        local fmt = get(p .. "Format")
        if t and type(fmt) == "string" and fmt ~= "" and Pt(get(p .. "Position")) then
            local tag, problems = ConvertTags(fmt, n.maxLength)
            for _, pr in ipairs(problems) do rep.Note(p .. "Format", pr, p .. "Format") end
            if tag:find("%[") then
                FillText(t, get, p, rep)
                t.tag, t.enabled = tag, true
                rep.Map(p, "texts.custom" .. i .. " (" .. tag .. ")")
            else
                rep.Note(p .. "Format=" .. fmt, "no tag left after the conversion", p .. "Format")
            end
        elseif t then
            t.enabled = false
        end
    end
end

-- top name bar
local NB_COLOR = { class = "class", custom = "custom", accent = "accent" }
local function ConvertNameBar(S, l, rep)
    local get = rep.get
    local nb = l.nameBar
    if type(nb) ~= "table" then return end
    nb.enabled = Bool(get("topNameBarEnabled"), false)
    nb.height = Clamp(Round(Num(get("topNameBarHeight"), 20)), 4, 60, 18)
    nb.bottom = Bool(get("topNameBarBottom"), false)
    nb.bgColor = Col(get("topNameBarBgColor"), DEF.topNameBarBgColor)
    nb.bgAlpha = Alpha100(get("topNameBarBgOpacity"), 0.8)
    nb.size = Clamp(Round(Num(get("topNameBarTextSize"), 11)), 6, 48, 11)
    nb.color = NB_COLOR[get("topNameBarTextColorMode")] or "class"
    nb.customColor = Col(get("topNameBarTextColor"), WHITE)
    local al = get("topNameBarTextAlign")
    nb.align = (type(al) == "string" and ({ LEFT = 1, CENTER = 1, RIGHT = 1 })[al:upper()]) and al:upper() or "CENTER"
    nb.x, nb.y = Num(get("topNameBarTextOffsetX"), 0), Num(get("topNameBarTextOffsetY"), 0)
    nb.divider = Bool(get("topNameBarDivider"), false)
    nb.dividerColor = U.DeepCopy(l.border.color)
    nb.roleIcon = Bool(get("roleIconOnNameBar"), false)
    rep.Map("topNameBar* / roleIconOnNameBar", "nameBar (enabled=" .. tostring(nb.enabled) .. ")")
    rep.Lossy("topNameBarDividerMatchColor", "divider keeps its own color")
end

-- the suite's own flat role artwork (modern / blizzLight / pixels) maps to our
-- own GravityUI icon set in role colors; Blizzard atlas styles map 1:1
local ROLE_STYLE = { modern = "gravity", modernCircle = "circle", styled = "circle", classicCircle = "micro",
                     classic = "tiny", blizzDefault = "gm", blizzLight = "gravity", pixels = "gravity" }
local ROLE_EXACT = { modernCircle = true, classicCircle = true, classic = true, blizzDefault = true }

local function PlaceIcon(ic, get, prefix, size, rep)
    local point = Pt(get(prefix .. "Position"))
    ic.size = Clamp(Round(Num(size, ic.size)), 6, 48, ic.size)
    if point then
        ic.point = point
        ic.x, ic.y = IconXY(point, ic.size, get(prefix .. "OffsetX"), get(prefix .. "OffsetY"))
    end
    return point
end

local function ConvertIcons(S, l, rep)
    local get = rep.get
    local ic = l.icons
    -- role
    local role = ic.role
    local style = get("roleIconStyle")
    local rp = PlaceIcon(role, get, "roleIcon", get("roleIconSize"), rep)
    role.enabled = style ~= "none" and rp ~= nil and not Bool(get("roleText"), false)
    if ROLE_STYLE[style] then role.style = ROLE_STYLE[style] end
    if style ~= "none" and not ROLE_EXACT[style] then
        rep.Note("roleIconStyle=" .. tostring(style), "own artwork of the suite - closest GravityUI style '" .. role.style .. "'", "roleIconStyle")
    end
    role.tank = Bool(get("showRoleForTank"), true)
    role.healer = Bool(get("showRoleForHealer"), true)
    role.dps = Bool(get("showRoleForDPS"), false)
    role.hideInCombat = Bool(get("roleIconHideInCombat"), false)
    -- role letters instead of icons (colors may be saved as 0-255)
    local function RoleColor(k)
        local c = Col(get(k), DEF[k])
        if c[1] > 1 or c[2] > 1 or c[3] > 1 then c = { c[1] / 255, c[2] / 255, c[3] / 255 } end
        return c
    end
    role.text = Bool(get("roleText"), false)
    role.enabled = style ~= "none" and rp ~= nil
    role.tankColor, role.healerColor, role.dpsColor =
        RoleColor("roleTextTankColor"), RoleColor("roleTextHealerColor"), RoleColor("roleTextDPSColor")
    -- the letter colors were the suite's own picks: keep them as custom colors
    -- (they also tint our GravityUI icons then)
    local function Differs(k)
        local c, d = role[k], DEF[({ tankColor = "roleTextTankColor", healerColor = "roleTextHealerColor",
            dpsColor = "roleTextDPSColor" })[k]]
        if type(d) ~= "table" then return false end
        local dr, dg, db = d[1], d[2], d[3]
        if dr > 1 or dg > 1 or db > 1 then dr, dg, db = dr / 255, dg / 255, db / 255 end
        return math.abs(c[1] - dr) > 0.01 or math.abs(c[2] - dg) > 0.01 or math.abs(c[3] - db) > 0.01
    end
    role.color = (Differs("tankColor") or Differs("healerColor") or Differs("dpsColor")) and "custom" or "role"
    -- leader / assist
    local ld = ic.leader
    local lp = PlaceIcon(ld, get, "leaderIcon", get("leaderIconSize"), rep)
    ld.enabled = Bool(get("showLeaderIcon"), false) and lp ~= nil
    ld.hideInCombat = not Bool(get("showLeaderIconInCombat"), true)
    ld.assist = true
    -- raid marker
    local rm = ic.raidMarker
    local mp = PlaceIcon(rm, get, "raidMarker", get("raidMarkerSize"), rep)
    rm.enabled = Bool(get("showRaidMarker"), true) and mp ~= nil
    -- ready check / summon / resurrection share one place
    local rcPoint = Pt(get("readyCheckPosition"))
    local rcSize = get("readyCheckSize")
    for name, key in pairs({ readyCheck = "showReadyCheck", summon = "showSummonPending", resurrect = "showIncomingRez" }) do
        local t = ic[name]
        PlaceIcon(t, get, "readyCheck", rcSize, rep)
        t.enabled = Bool(get(key), true) and rcPoint ~= nil
    end
    -- phase: the suite has no phase icon (out-of-phase units are faded)
    ic.phase.enabled = false
    ic.raidRole.enabled = false
    -- combat
    local cb = ic.combat
    local cp = PlaceIcon(cb, get, "combatIndicator", get("combatIndicatorSize"), rep)
    cb.enabled = Bool(get("showCombatIndicator"), false) and cp ~= nil
    if cb.enabled then rep.Lossy("combatIndicatorStyle", "one combat icon style in GravityUI") end
    -- ping marker
    if ic.ping then
        local pp = PlaceIcon(ic.ping, get, "pingMarker", get("pingMarkerSize"), rep)
        ic.ping.enabled = Bool(get("showPingMarker"), true) and pp ~= nil
    end
    rep.Map("role (+ role text) / leader / raid marker / ready check / summon / rez / combat / ping icons", "icons.*")
end

local DISPEL_OVERLAY = { none = "none", fill = "fill", full = "full", gradient = "gradient",
                         gradient_sharp = "gradient", gradient_reverse = "gradient" }

local function ConvertDispel(S, l, rep)
    local get = rep.get
    local dc = l.dispel
    local ov = get("dispelOverlay")
    dc.overlay = DISPEL_OVERLAY[ov] or "fill"
    if ov == "gradient_sharp" or ov == "gradient_reverse" then rep.Note("dispelOverlay=" .. ov, "plain gradient used", "dispelOverlay") end
    dc.alpha = Clamp(Alpha100(get("dispelOverlayOpacity"), 1), 0.05, 1, 1)
    dc.border = Clamp(Round(Num(get("dispelBorderSize"), 0)), 0, 6, 0)
    dc.onlyMine = get("dispelShowAll") == false
    local ip = PlaceIcon(dc.icon, get, "dispelIcon", get("dispelIconSize"), rep)
    dc.icon.enabled = Bool(get("showDispelIcons"), false) and ip ~= nil
    dc.enabled = dc.overlay ~= "none" or dc.border > 0 or dc.icon.enabled
    rep.Map("dispelOverlay / Opacity / BorderSize / dispelShowAll / dispel icon", "dispel.*")
    rep.Lossy("dispelCustomBorder", "dispel color on the own border - GravityUI draws a colored border")
    rep.Lossy("dispelClockBorder", "no clock border")
end

local function ConvertRange(S, l, rep)
    local get = rep.get
    local a = Num(get("oorAlpha"), 0.4)
    l.range.enabled = a < 1
    l.range.alpha = Clamp(a, 0, 1, 0.4)
    local tm = get("tooltipMode")
    if tm == nil then
        if get("showTooltip") == false then tm = "never"
        elseif S.eui and type(S.eui.root) == "table" and S.eui.root.showUnitTooltipsInCombat then tm = "always"
        else tm = "outOfCombat" end
    end
    l.tooltip = (tm == "always" and "always") or (tm == "never" and "never") or "ooc"
    if tm == "outOfBossCombat" then rep.Note("tooltipMode=outOfBossCombat", "tooltips hidden in every fight", "tooltipMode") end
    local strata = get("frameStrata")
    if strata == "DIALOG" then
        l.strata = "HIGH"
        rep.Note("frameStrata=DIALOG", "HIGH used", "frameStrata")
    elseif type(strata) == "string" and ({ BACKGROUND = 1, LOW = 1, MEDIUM = 1, HIGH = 1 })[strata] then
        l.strata = strata
    end
    rep.Map("oorAlpha / tooltipMode / frameStrata", "range.alpha / tooltip / strata")
end

-------------------------------------------------------------------------------
-- Auras of one layout (debuff row; the debuff settings are shared by raid
-- and party in the suite)
-------------------------------------------------------------------------------
local function TooltipMode(v)
    if v == false then return "always" end
    if v == "combat" then return "ooc" end
    if v == "cursor" or v == "modifier" then return "always" end
    return "never"
end

local DM_CAT = { boss = "boss", priority = "important", role = "role", cc = "cc", raid = "raid",
                 raidcombat = "raidcombat", dispel = "dispel", castbyme = "castbyme", nonplayer = "nonplayer",
                 magic = "magic", curse = "curse", disease = "disease", poison = "poison", bleed = "bleed" }
-- main categories that make up "show all" when some of them are hidden
local ALL_CATS = { "boss", "important", "role", "cc", "raid", "raidcombat", "dispel", "castbyme", "nonplayer" }

local function CatSet(t)
    local out, bad = {}, {}
    for k, on in pairs(type(t) == "table" and t or {}) do
        if on then
            if DM_CAT[k] then out[DM_CAT[k]] = true else bad[#bad + 1] = tostring(k) end
        end
    end
    return out, bad
end

local function ConvertDebuffFilter(S, d, ctx, done)
    local dm = S.src.dmDebuff
    local cats = d.categories
    local function Reset()
        for k in pairs(cats) do cats[k] = false end
    end
    if type(dm) ~= "table" then
        -- legacy preset (the suite converts it once the same way)
        local f = S.R("debuffFilter")
        if f == "raid" then d.mode = "raid"
        elseif f == "dispellable" then d.mode = "dispellable"
        elseif f == "none" then
            d.enabled = false
        else
            d.mode = "all"
        end
        d.ccFirst = true
        if not done then ctx:Mapped(KEY, "debuffFilter=" .. tostring(f), "auras.debuffs.mode") end
        return
    end
    local neg = CatSet(dm.neg)
    if dm.all ~= false then
        if next(neg) then
            -- hidden categories under "show all": every main category except those
            Reset()
            d.mode = "custom"
            for _, c in ipairs(ALL_CATS) do cats[c] = not neg[c] end
            if not done then
                ctx:Unmapped(KEY, "dmDebuff.neg (show all minus categories)",
                    "custom mode with every other main category - debuffs outside all categories are not shown")
            end
        else
            d.mode = "all"
            d.ccFirst = true
        end
    else
        local picked, bad = {}, {}
        for src, on in pairs(dm) do
            if on == true and DM_CAT[src] and not neg[DM_CAT[src]] then picked[#picked + 1] = DM_CAT[src] end
        end
        if dm.canapply == true then bad[#bad + 1] = "canapply" end
        table.sort(picked)
        local key = table.concat(picked, ",")
        Reset()
        if key == "" then
            d.enabled = false
        elseif key == "cc,raid,raidcombat" or key == "raid,raidcombat" then
            d.mode, d.ccFirst = "raid", key:find("cc") ~= nil
        elseif (key == "dispel" or key == "cc,dispel") and dm.dispelMode ~= "typed" then
            d.mode, d.ccFirst = "dispellable", key:find("cc") ~= nil
        else
            d.mode = "custom"
            for _, c in ipairs(picked) do cats[c] = true end
        end
        if not done then
            if dm.match == "all" and #picked > 1 then
                ctx:Unmapped(KEY, "dmDebuff.match=all", "categories are combined with 'any', not 'all'")
            end
            if dm.dispelMode == "typed" and dm.dispel then
                ctx:Unmapped(KEY, "dmDebuff.dispelMode=typed", "only debuffs you can dispel")
            end
            for _, b in ipairs(bad) do ctx:Unmapped(KEY, "dmDebuff." .. b, "category has no equivalent") end
        end
    end
    if dm.hasDuration then d.onlyDuration = true end
    local mx = tonumber(dm.maxDurSec)
    if mx and mx > 0 then d.maxDuration = Clamp(mx, 0, 600, 0) end
    if done then return end
    ctx:Mapped(KEY, "dmDebuff (show all / categories / hidden / duration)", "auras.debuffs.mode=" .. d.mode)
    if type(dm.specTiles) == "table" and next(dm.specTiles) then
        ctx:Unmapped(KEY, "dmDebuff.specTiles", "per-spec debuff tiles have no equivalent")
    end
end

local TILE_TYPE = { icons = "icons", square = "square", healthcolor = "healthcolor", bar = "bar" }

-- dmDebuff tiles -> auras.tiles.list; the legacy split dispellable row
-- becomes an icons tile claiming "dispel" (like the suite converts it)
local function ConvertTiles(S, a, ctx, report)
    local T = a.tiles
    local TD = GUI:GetModule("PartyRaid").TILE_DEFAULTS
    if type(T) ~= "table" or type(TD) ~= "table" then return end
    T.list, T.nextId = {}, 1
    local dm = S.src.dmDebuff
    local src = {}
    if type(dm) == "table" then
        for _, t in ipairs(type(dm.tiles) == "table" and dm.tiles or {}) do src[#src + 1] = t end
    elseif S.R("dispellableDebuffLocation") ~= "same" then
        src[1] = { type = "icons", name = "Dispellable", claim = { dispel = true }, position = S.R("dispellableDebuffLocation"),
                   growDirection = S.src.dispellableDebuffGrowDirection or "CENTER",
                   offsetX = S.src.dispellableDebuffOffsetX, offsetY = S.src.dispellableDebuffOffsetY,
                   size = (Num(S.src.dispellableDebuffSize, 0) > 0) and S.src.dispellableDebuffSize or S.R("debuffSize"),
                   spacing = S.R("debuffSpacing"), cap = S.R("debuffCap") }
    end
    for i, t in ipairs(src) do
        if type(t) == "table" then
            local ty = TILE_TYPE[t.type or "icons"]
            if not ty then
                report("dmDebuff tile " .. i .. " type " .. tostring(t.type), "tile type has no equivalent - skipped")
            else
                local o = U.DeepCopy(TD)
                o.id = T.nextId
                T.nextId = T.nextId + 1
                o.name = type(t.name) == "string" and t.name or ("Tile " .. o.id)
                o.enabled = t.enabled ~= false
                o.type = ty
                local claim, bad = CatSet(t.claim or (t.cat and { [t.cat] = true }))
                o.claim = claim
                for _, b in ipairs(bad) do report("dmDebuff tile '" .. o.name .. "' claim " .. b, "category has no equivalent") end
                o.point = Pt(t.position) or o.point
                o.x, o.y = Num(t.offsetX, 0), Num(t.offsetY, 0)
                o.growth = Dir(t.growDirection, GROWTH_C, o.growth)
                o.size = Clamp(Round(Num(t.size, o.size)), 4, 64, o.size)
                o.spacing = Clamp(Round(Num(t.spacing, o.spacing)), 0, 10, o.spacing)
                o.max = Clamp(Round(Num(t.cap, o.max)), 1, 10, o.max)
                o.perRow = Clamp(Round(Num(t.iconsPerRow, 0)), 0, 10, 0)
                if type(t.color) == "table" then
                    local c = Col(t.color, o.color, true)
                    if ty == "healthcolor" and t.opacity then c[4] = Alpha100(t.opacity, c[4]) end
                    if ty == "bar" and t.barColorOpacity then c[4] = Alpha100(t.barColorOpacity, c[4]) end
                    o.color = c
                end
                o.barWidth = Clamp(Round(Num(t.width, o.barWidth)), 2, 200, o.barWidth)
                o.barHeight = Clamp(Round(Num(t.height, o.barHeight)), 1, 50, o.barHeight)
                if t.orientation == "VERTICAL" then o.orientation = "VERTICAL" end
                if t.borderSize ~= nil then o.border.size = Clamp(Round(Num(t.borderSize, 1)), 0, 4, 1) end
                if t.borderColor ~= nil then o.border.color = Col(t.borderColor, BLACK) end
                if t.showDurText ~= nil then o.duration.text = t.showDurText == true end
                if t.durTextSize ~= nil then o.duration.size = Clamp(Round(Num(t.durTextSize, 8)), 6, 30, 8) end
                if t.showSwipe ~= nil then o.duration.swipe = t.showSwipe ~= false end
                if t.showStacks ~= nil then o.stacks.show = t.showStacks ~= false end
                if t.hideTooltips ~= nil then o.tooltip = TooltipMode(t.hideTooltips) end
                for _, k in ipairs({ "neg", "all", "match", "hasDuration", "maxDurSec", "fxList" }) do
                    if t[k] ~= nil and t[k] ~= false and not (type(t[k]) == "table" and next(t[k]) == nil) then
                        report("dmDebuff tile '" .. o.name .. "'." .. k, "tile filter option has no equivalent")
                    end
                end
                T.list[#T.list + 1] = o
            end
        end
    end
    if #T.list > 0 then ctx:Mapped(KEY, "dmDebuff tiles (" .. #T.list .. ")", "auras.tiles.list (raid + party)") end
end

-- dmDebuff icon effects -> auras.debuffs.effects[category] (first block wins)
local function ConvertEffects(S, d, ctx)
    local dm = S.src.dmDebuff
    local ED = GUI:GetModule("PartyRaid").EFFECT_DEFAULTS or { enabled = true, borderSize = 2, borderColor = { 1, 0.2, 0.2 },
                                                               size = 0, glow = false, glowColor = { 1, 0.78, 0.38 } }
    d.effects = {}
    if type(dm) ~= "table" or type(dm.fxList) ~= "table" then return 0 end
    local n = 0
    for _, fx in ipairs(dm.fxList) do
        if type(fx) == "table" then
            local cats = CatSet(fx.filters)
            for cat in pairs(cats) do
                if not d.effects[cat] then
                    local e = U.DeepCopy(ED)
                    e.enabled = true
                    if fx.borderSize ~= nil then e.borderSize = Clamp(Round(Num(fx.borderSize, 2)), 0, 6, 2) end
                    if fx.borderColor ~= nil then e.borderColor = Col(fx.borderColor, e.borderColor) end
                    e.size = Clamp(Round(Num(fx.size, 0)), 0, 64, 0)
                    e.glow = (tonumber(fx.glowType) or 0) > 0
                    if fx.glowR then e.glowColor = { Num(fx.glowR, 1), Num(fx.glowG, 0.78), Num(fx.glowB, 0.38) } end
                    d.effects[cat] = e
                    n = n + 1
                end
            end
        end
    end
    if n > 0 then ctx:Mapped(KEY, "dmDebuff.fxList", "auras.debuffs.effects (" .. n .. " categories)") end
    return n
end

local function ConvertAuras(S, l, ctx, kind)
    local a = l.auras
    if type(a) ~= "table" then return end
    local R = S.R
    local d = a.debuffs
    d.enabled = true
    ConvertDebuffFilter(S, d, ctx, kind == "party")
    d.hideLust = Bool(R("hideLustDebuff"), true)
    local point = Pt(R("debuffPosition")) or "BOTTOMRIGHT"
    d.point = point
    d.x, d.y = Num(R("debuffOffsetX"), 0), Num(R("debuffOffsetY"), 0)
    d.growth = Dir(R("debuffGrowDirection"), GROWTH_C, "LEFT")
    d.size = Clamp(Round(Num(R("debuffSize"), 18)), 6, 64, 18)
    d.max = Clamp(Round(Num(R("debuffCap"), 3)), 1, 10, 3)
    local per = Num(R("debuffPerRow"), 5)
    d.perRow = (per >= 2 and per < d.max) and Clamp(Round(per), 0, 10, 0) or 0
    d.spacing = Clamp(Round(Num(R("debuffSpacing"), 1)), 0, 10, 1)
    d.border = { size = Clamp(Round(Num(R("debuffBorderSize"), 1)), 0, 4, 1), color = Col(R("debuffBorderColor"), BLACK) }
    d.stacks.show = Bool(R("debuffShowStacks"), true)
    d.stacks.size = Clamp(Round(Num(R("debuffStacksTextSize"), 8)), 6, 30, 8)
    d.duration.swipe = Bool(R("debuffShowSwipe"), true)
    d.duration.text = Bool(R("debuffShowDurText"), false)
    d.duration.size = Clamp(Round(Num(R("debuffDurTextSize"), 8)), 6, 30, 8)
    d.dispelBorder = Num(R("dispelIconBorderSize"), 2) ~= 0
    d.tooltip = TooltipMode(R("debuffHideTooltips"))
    -- the suite has no separate big-debuff row: boss / important debuffs stay in the main row
    if a.bigDebuffs then a.bigDebuffs.enabled = false end
    if a.buffs then
        a.buffs.enabled = false
        a.buffs.tooltip = TooltipMode(R("buffHideTooltips"))
    end
    local quiet = kind ~= "raid"
    local function Report(src, why) if not quiet then ctx:Unmapped(KEY, src, why) end end
    ConvertTiles(S, a, quiet and { Mapped = function() end } or ctx, Report)
    ConvertEffects(S, d, quiet and { Mapped = function() end } or ctx)
    if kind == "raid" then
        ctx:Mapped(KEY, "debuffSize / Cap / Position / Offsets / GrowDirection / PerRow / Spacing / Border / Stacks / Swipe / DurText / HideTooltips / hideLustDebuff",
            "auras.debuffs (raid + party)")
        ctx:Mapped(KEY, "buffHideTooltips", "auras.buffs.tooltip")
        ctx:Mapped(KEY, "(no big-debuff row in the source)", "auras.bigDebuffs.enabled = false")
        local wrap = R("debuffWrapDirection")
        if d.perRow > 0 and wrap ~= "UP" and wrap ~= "DOWN" then
            ctx:Unmapped(KEY, "debuffWrapDirection=" .. tostring(wrap), "rows wrap away from the anchored edge")
        end
    end
end

-------------------------------------------------------------------------------
-- Raid layout
-------------------------------------------------------------------------------
local function IsVertical(d) return d == "UP" or d == "DOWN" end

-- spacing of the suite (UI units, pixel-snapped there; negative = frames
-- overlap so neighbours share one border line) -> our physical pixels
-- (PR:SpacingOf = setting x one physical pixel). -1 stays -1.
local function SpacingPx(ctx, v)
    v = tonumber(v) or 0
    local px = ctx:Pixel()
    local s = (ctx.scales and ctx.scales.eui or ctx.targetScale or 1) / (ctx.targetScale or 1)
    local n = U.Round(v * s / px)
    if v < 0 and n == 0 then n = -1 end
    return Clamp(n, -2, 20, 0)
end

-- corner our groups grow away from (same rule as Headers.lua Directions)
local function OurCorner(unitG, groupG)
    local h = (groupG == "LEFT" or groupG == "RIGHT") and groupG or ((unitG == "LEFT" or unitG == "RIGHT") and unitG or "RIGHT")
    local v = IsVertical(groupG) and groupG or (IsVertical(unitG) and unitG or "DOWN")
    return (v == "UP" and "BOTTOM" or "TOP") .. (h == "LEFT" and "RIGHT" or "LEFT")
end

-- corner the suite pins: RIGHT if any growth goes LEFT, BOTTOM if any goes UP
local function SrcCorner(unitG, groupG)
    local v = (unitG == "UP" or groupG == "UP") and "BOTTOM" or "TOP"
    local h = (unitG == "LEFT" or groupG == "LEFT") and "RIGHT" or "LEFT"
    return v .. h
end

-- merged groups: growth pair healed to perpendicular axes (like the suite)
local function HealMerged(unitG, groupG)
    if groupG == "DOWNRIGHT" or groupG == "RIGHTDOWN" then groupG = "RIGHT" end
    if IsVertical(unitG) == IsVertical(groupG) then
        unitG = IsVertical(unitG) and "RIGHT" or "DOWN"
    end
    return unitG, groupG
end

-- base (20 man) 4-group footprint of the suite (its mover box)
--   unit growth horizontal: group = 5w + 4cs x h, else w x 5h + 4cs
--   group growth vertical: W = group W, H = 4 group H + 3gs (horizontal: swapped)
--   grid flows: 4 groups in lines of min(gridSize, 4)
local function SrcRaidFootprint(w, h, cs, gs, unitG, groupG, grid)
    local gw, gh
    if IsVertical(unitG) then gw, gh = w, 5 * h + 4 * cs else gw, gh = 5 * w + 4 * cs, h end
    if groupG == "DOWNRIGHT" or groupG == "RIGHTDOWN" then
        local per = math.max(1, math.min(grid or 2, 4))
        local lines = math.ceil(4 / per)
        if groupG == "DOWNRIGHT" then
            return lines * gw + (lines - 1) * gs, per * gh + (per - 1) * gs
        end
        return per * gw + (per - 1) * gs, lines * gh + (lines - 1) * gs
    end
    if IsVertical(groupG) then return gw, 4 * gh + 3 * gs end
    return 4 * gw + 3 * gs, gh
end

local function ConvertRaidLayout(S, l, ctx, rep)
    local R = S.R
    l.enabled = R("showWhenRaid") ~= false
    if not l.enabled then rep.Map("showWhenRaid=false", "raid.enabled = false") end
    rep.Lossy("showWhenGroup", "raid frames are not shown in parties (party frames are)")
    l.width = Clamp(Round(Num(R("frameWidth"), 125)), 20, 400, 100)
    l.height = Clamp(Round(Num(R("frameHeight"), 60)), 10, 200, 50)
    local cs, gs = Num(R("cellSpacing"), -1), Num(R("groupSpacing"), -1)
    l.spacing = SpacingPx(ctx, cs)
    l.groupSpacing = SpacingPx(ctx, gs)
    if Bool(R("raidCompactMode"), false) or Bool(R("raidGridMode"), false) then
        -- compact / grid mode: one shared pixel line between frames (groups)
        l.spacing = -1
        if Bool(R("raidGridMode"), false) then l.groupSpacing = -1 end
        rep.Map("raidCompactMode / raidGridMode", "spacing -1 (shared border lines)")
    end
    l.showSolo = Bool(R("showWhenSolo"), false)

    -- growth
    local unitG = Dir(R("unitGrowth"), GROWTH, "DOWN")
    local rawGroup = type(R("groupGrowth")) == "string" and R("groupGrowth"):upper() or "RIGHT"
    local merged = Bool(R("mergeGroups"), false)
    if merged then
        local u2, g2 = HealMerged(unitG, rawGroup)
        if u2 ~= unitG or g2 ~= rawGroup then
            rep.Note("unitGrowth/groupGrowth with merged groups", ("healed to %s / %s like the source"):format(u2, g2))
        end
        unitG, rawGroup = u2, g2
    end
    local grid = Clamp(Round(Num(R("groupGridSize"), 2)), 1, 8, 2)
    local groupG, perLine = rawGroup, 0
    if rawGroup == "DOWNRIGHT" then
        groupG, perLine = "DOWN", grid
        if unitG == "LEFT" then rep.Note("groupGrowth=DOWNRIGHT + unitGrowth=LEFT", "group lines wrap to the left") end
    elseif rawGroup == "RIGHTDOWN" then
        groupG, perLine = "RIGHT", grid
        if unitG == "UP" then rep.Note("groupGrowth=RIGHTDOWN + unitGrowth=UP", "group lines wrap upwards") end
    elseif not GROWTH[rawGroup] then
        groupG = "RIGHT"
        rep.Note("groupGrowth=" .. tostring(rawGroup), "unknown, RIGHT used")
    end
    l.unitGrowth, l.groupGrowth, l.groupsPerLine = unitG, groupG, perLine
    l.centered = Bool(R("groupGrowthCentered"), false) and perLine == 0
    l.mergeGroups = merged
    rep.Map(("unitGrowth=%s groupGrowth=%s"):format(tostring(R("unitGrowth")), tostring(R("groupGrowth"))),
        ("unitGrowth=%s groupGrowth=%s groupsPerLine=%d centered=%s mergeGroups=%s"):format(unitG, groupG, perLine,
            tostring(l.centered), tostring(merged)))

    -- groups
    local vg = type(S.src.visibleGroups) == "table" and S.src.visibleGroups or {}
    for g = 1, 8 do
        local v = vg[g]
        if v == nil then l.groups[g] = DEF.visibleGroups[g] else l.groups[g] = v and true or false end
    end
    local order, seen = {}, {}
    if Bool(R("customGroupOrder"), false) and not merged and type(S.src.groupOrder) == "table" then
        for _, g in ipairs(S.src.groupOrder) do
            g = tonumber(g)
            if g and g >= 1 and g <= 8 and not seen[g] then seen[g] = true; order[#order + 1] = g end
        end
    end
    for g = 1, 8 do if not seen[g] then order[#order + 1] = g end end
    l.groupOrder = order
    l.collapseEmpty = Bool(R("hideEmptyGroups"), true)
    l.tiersHiddenGroups = Bool(R("excludeHiddenGroupsFromSize"), true)
    rep.Map("visibleGroups / customGroupOrder / hideEmptyGroups / excludeHiddenGroupsFromSize",
        "groups / groupOrder / collapseEmpty / tiersHiddenGroups")
    rep.Lossy("mythicRaidHideGroups", "hide groups 5-8 by hand for mythic raids")
    -- group numbers
    if type(l.groupNumbers) == "table" then
        local gn = l.groupNumbers
        gn.enabled = Bool(R("showGroupNumbers"), false)
        gn.size = Clamp(Round(Num(R("groupNumberSize"), 10)), 6, 48, 10)
        gn.color = Col(R("groupNumberColor"), DEF.groupNumberColor, true)
        gn.x, gn.y = Num(R("groupNumberOffsetX"), 0), Num(R("groupNumberOffsetY"), 0)
        rep.Map("showGroupNumbers / groupNumber*", "groupNumbers")
    end

    -- size tiers
    local tiers = type(S.src.raidSizeOverrides) == "table" and S.src.raidSizeOverrides or nil
    if tiers then
        for _, n in ipairs({ 10, 15, 25, 30, 40 }) do
            local t = tiers[n] or tiers[tostring(n)]
            if type(t) == "table" and l.tiers[n] then
                l.tiers[n].enabled = true
                l.tiers[n].width = Clamp(Round(Num(t.width, l.width)), 20, 400, l.width)
                l.tiers[n].height = Clamp(Round(Num(t.height, l.height)), 10, 200, l.height)
                rep.Map("raidSizeOverrides[" .. n .. "]", ("tiers[%d] = %dx%d"):format(n, l.tiers[n].width, l.tiers[n].height))
                for _, k in ipairs({ "groupGrowth", "unitGrowth", "groupGrowthCentered", "groupGridSize", "offsetX", "offsetY" }) do
                    if t[k] ~= nil and not (k:find("^offset") and Num(t[k], 0) == 0) then
                        rep.Note("raidSizeOverrides[" .. n .. "]." .. k, "per-tier layout overrides have no equivalent")
                    end
                end
                local capDef = ({ [10] = 10, [15] = 15, [25] = 21, [30] = 26, [40] = 31 })[n]
                local cap = tonumber(t.sizeCap or t.sizeMin)
                if cap and cap ~= capDef then
                    rep.Note("raidSizeOverrides[" .. n .. "] size boundary " .. cap, "fixed tier boundaries in GravityUI")
                end
            end
        end
    end

    -- sorting
    local sm = R("sortMode")
    l.sort.mode = (sm == "ROLE") and "ROLE" or "INDEX"
    if sm == "FRAMESORT" then rep.Note("sortMode=FRAMESORT", "external sorter not supported - group order used") end
    if type(R("roleOrder")) == "table" then l.sort.roles = U.DeepCopy(R("roleOrder")) end
    if Bool(R("showSelfFirst"), true) then l.sort.player = "first"
    elseif Bool(R("showSelfLast"), false) then l.sort.player = "last"
    else l.sort.player = "default" end
    rep.Map(("sortMode=%s showSelfFirst/Last"):format(tostring(sm)), ("sort.mode=%s sort.player=%s"):format(l.sort.mode, l.sort.player))
    if l.sort.mode == "ROLE" then rep.Lossy("prioritizeClass", "no class order inside a role") end
    rep.Lossy("autoResizeIndicators", "icon sizes do not follow the frame size")
    rep.Lossy("freeRightClickCamera", "no right-drag camera option")
    return { unitG = unitG, groupG = rawGroup, grid = grid, cs = cs, gs = gs, merged = merged }
end

-------------------------------------------------------------------------------
-- Party layout
-------------------------------------------------------------------------------
local function ConvertPartyLayout(S, l, ctx, rep)
    local src = S.src
    l.enabled = true
    l.width = Clamp(Round(Num(S.R("partyFrameWidth"), 125)), 20, 400, 140)
    l.height = Clamp(Round(Num(S.R("partyFrameHeight"), 60)), 10, 200, 56)
    local pcs = Num(S.PT("partyCellSpacing", "cellSpacing"), -1)
    l.spacing = SpacingPx(ctx, pcs)
    if Bool(S.R("partyCompactMode"), false) then
        l.spacing = -1
        rep.Map("partyCompactMode", "spacing -1 (shared border lines)")
    end
    l.showSolo = Bool(S.R("partyShowWhenSolo"), false)
    l.smallRaid = Bool(S.R("partySmallRaid"), false)
    local horiz = Bool(S.R("partyHorizontal"), false)
    local flip = src.partyFlipGrowth
    if horiz then l.growth = (flip == true) and "LEFT" or "RIGHT" else l.growth = (flip == true) and "UP" or "DOWN" end
    l.centered = flip == "centered"
    if Bool(S.R("partyCenterWhenSolo"), false) and not l.centered then
        rep.Note("partyCenterWhenSolo", "only 'centered' growth centers the frames")
    end
    rep.Map("partyFrameWidth/Height / partyCellSpacing / partyHorizontal / partyFlipGrowth / partyShowWhenSolo / partySmallRaid",
        ("width=%d height=%d spacing=%d growth=%s centered=%s"):format(l.width, l.height, l.spacing, l.growth, tostring(l.centered)))
    -- sorting
    local sm = S.R("partySortMode")
    l.sort.mode = (sm == "INDEX") and "INDEX" or ((sm == "FRAMESORT") and "INDEX" or "ROLE")
    if sm == "FRAMESORT" then rep.Note("partySortMode=FRAMESORT", "external sorter not supported - group order used") end
    local ro = S.PT("partyRoleOrder", "roleOrder")
    if type(ro) == "table" then l.sort.roles = U.DeepCopy(ro) end
    if Bool(S.R("partyHideSelf"), false) then l.sort.player = "hide"
    elseif Bool(S.PT("partyShowSelfFirst", "showSelfFirst"), true) then l.sort.player = "first"
    elseif Bool(S.PT("partySelfLast", "showSelfLast"), false) then l.sort.player = "last"
    else l.sort.player = "default" end
    rep.Map("partySortMode / partyRoleOrder / partyHideSelf / partyShowSelfFirst / partySelfLast",
        ("sort.mode=%s sort.player=%s"):format(l.sort.mode, l.sort.player))
    if l.sort.mode == "ROLE" and Bool(S.R("partyPrioritizeClass"), false) then
        rep.Note("partyPrioritizeClass", "no class order inside a role")
    end
    if src.partyFrameStyle == "party" or src.useBlizzardStyle or src.useClassicStyle then
        rep.Note("useBlizzardStyle / useClassicStyle / partyFrameStyle", "stock Blizzard frame look has no equivalent")
    end
    if Bool(src.partyAutoResizeIndicators, false) then rep.Note("partyAutoResizeIndicators", "icon sizes do not follow the frame size") end
    return { horiz = horiz, pcs = pcs }
end

local function ConvertPortrait(S, l, rep)
    local p = l.portrait
    if type(p) ~= "table" then return end
    local R = S.R
    local style = R("partyPortraitStyle")
    if style == nil or style == "none" then
        p.mode = "none"
        return
    end
    local mode = R("partyPortraitMode")
    p.mode = (mode == "3d" and "3d") or (mode == "class" and "class") or "2d"
    if style == "barOverlay" then
        p.style = "inside"
        p.alpha = Clamp(Alpha100(R("partyPortraitOverlayOpacity"), 0.25), 0.05, 1, 0.4)
    else
        p.style = "attached"
        if style == "detached" then rep.Note("partyPortraitStyle=detached", "attached portrait used") end
    end
    local side = R("partyPortraitSide")
    p.side = (side == "right" or side == "insideright") and "RIGHT" or "LEFT"
    if side ~= "left" and side ~= "right" then rep.Note("partyPortraitSide=" .. tostring(side), p.side .. " used") end
    local sz = Num(R("partyPortraitSize"), 0)
    if sz ~= 0 then rep.Note("partyPortraitSize=" .. sz, "portrait follows the frame height") end
    p.border.classColor = Bool(R("partyPortraitBorderClassColor"), true)
    p.border.color = Col(R("partyPortraitBorderColor"), BLACK)
    local shape = R("partyPortraitShape")
    if shape ~= "portrait" and shape ~= "square" and shape ~= "none" then
        rep.Note("partyPortraitShape=" .. tostring(shape), "portraits are square in GravityUI")
    end
    if shape == "none" then p.border.size = 0 end
    rep.Map("partyPortraitStyle / Mode / Side / Border", ("portrait.mode=%s style=%s side=%s"):format(p.mode, p.style, p.side))
end

-------------------------------------------------------------------------------
-- Positions
--   The suite saves the raid position (unlockPos) for its BASE 4-group mover
--   box and the party position (partyUnlockPos) for its 5-slot container,
--   both {point, relPoint, x, y} relative to UIParent. Its groups grow away
--   from a corner of that box. Our holders have the same meaning (4-group
--   footprint / 5-slot footprint at OUR base size), and our containers anchor
--   their first frame at the growth corner as well. So:
--     1. size of the source box (W, H) from its frame size + spacings + growth
--     2. screen position of the source growth corner:
--          center = relPoint offset + (x, y) - point offset(W, H)
--          corner = center + corner offset(W, H)
--        (LegacyLayout does 1 + 2, including element anchors when present)
--     3. our holder's corner (from OUR growth rule) goes exactly there:
--          point = corner, rel = UIParent, relPoint = CENTER, x/y from the
--          screen center - the first frame stays where it was.
-------------------------------------------------------------------------------
local function PlaceContainer(ctx, eui, out, id, mover, w, h, saved, srcCorner, ourCorner, label)
    local L = M.Layout.For(ctx, eui)
    local pos
    if type(saved) == "table" then
        local rp = saved.relPoint or saved.relativePoint
        pos = { point = Pt(saved.point) or "CENTER", relPoint = Pt(rp) or Pt(saved.point) or "CENTER",
                x = Num(saved.x, 0), y = Num(saved.y, 0) }
    end
    L:Add(id, w, h, pos, mover)
    if not pos and not L:Anchor(id) then
        ctx:Unmapped(KEY, label .. " position", "never moved in the source - GravityUI default position")
        return nil
    end
    local mp, how = L:ToMover(id, { point = srcCorner, noAttach = true })
    if not mp then
        ctx:Unmapped(KEY, label .. " position", "could not be resolved")
        return nil
    end
    mp.point = ourCorner
    ctx:SetMover(out, mover, mp)
    ctx:Mapped(KEY, label .. " position", ("movers.%s (%s, %s corner %.1f, %.1f)"):format(mover, how, ourCorner, mp.x, mp.y))
    return mp
end

local function ConvertPositions(S, eui, out, ctx, raidInfo, partyInfo)
    local R = S.R
    local pr = out[KEY]
    -- raid: source box at the source size / spacing
    local w, h = Num(R("frameWidth"), 125), Num(R("frameHeight"), 60)
    local W, Hh = SrcRaidFootprint(w, h, raidInfo.cs, raidInfo.gs, raidInfo.unitG, raidInfo.groupG, raidInfo.grid)
    local srcCorner = SrcCorner(raidInfo.unitG, raidInfo.groupG)
    local rl = pr.raid
    local ourCorner = OurCorner(rl.unitGrowth, rl.groupGrowth)
    if srcCorner ~= ourCorner then
        ctx:Unmapped(KEY, "raid growth corner " .. srcCorner, "GravityUI grows from " .. ourCorner .. " for this growth pair")
    end
    PlaceContainer(ctx, eui, out, "RF_RaidFrames", "PR_raid", W, Hh, S.src.unlockPos, srcCorner, ourCorner, "raid")

    -- party: 5-slot container
    local pw, ph = Num(R("partyFrameWidth"), 125), Num(R("partyFrameHeight"), 60)
    local pcs = partyInfo.pcs
    local PW, PH
    if partyInfo.horiz then PW, PH = 5 * pw + 4 * pcs, ph else PW, PH = pw, 5 * ph + 4 * pcs end
    local g = pr.party.growth
    local corner = (g == "UP" and "BOTTOMLEFT") or (g == "LEFT" and "TOPRIGHT") or "TOPLEFT"
    PlaceContainer(ctx, eui, out, "RF_PartyFrames", "PR_party", PW, PH, S.src.partyUnlockPos, corner, corner, "party")
end

-------------------------------------------------------------------------------
-- Pets / party targets / boss frames
-------------------------------------------------------------------------------
-- look of the raid frames for the extra groups (the suite styles them alike)
local function InheritLook(dst, raid)
    dst.border = U.DeepCopy(raid.border)
    dst.highlight.hover = U.DeepCopy(raid.highlight.hover)
    dst.highlight.target = U.DeepCopy(raid.highlight.target)
    local h, rh = dst.health, raid.health
    h.texture, h.opacity, h.darkColor = rh.texture, rh.opacity, U.DeepCopy(rh.darkColor)
    h.missingColor = U.DeepCopy(rh.missingColor)
    h.bgMode, h.bgColor, h.bgAlpha, h.vertical = rh.bgMode, U.DeepCopy(rh.bgColor), rh.bgAlpha, rh.vertical
    dst.strata = raid.strata
    dst.tooltip = raid.tooltip
    if dst.range then dst.range.alpha = raid.range.alpha end
end

-- fill color modes of pets / party targets
local function ExtraColor(h, mode, custom, dyn, followDark)
    if mode == nil then mode = followDark and "dark" or "custom" end
    if mode == "dark" then h.colorMode = "darkgrey"     -- suite dark mode = our dark grey mode
    elseif mode == "class" then h.colorMode = "class"
    elseif mode == "classic" then
        h.colorMode = "gradient"
        h.gradient = { low = { 1, 0, 0 }, mid = { 1, 1, 0 }, high = { 0, 1, 0 } }
    elseif mode == "customDynamic" then
        h.colorMode = "gradient"
        h.gradient = { low = dyn[3], mid = dyn[2], high = dyn[1] }
    else
        h.colorMode = "custom"
    end
    h.customColor = custom
    return mode
end

-- free position of the suite: freeRect = {left, right, bottom, top} relative to
-- the UIParent center (corner-pinned, frame 1 at the top left), else freePos =
-- center offset
local function FreeMover(ctx, out, mover, t, label)
    local rect = type(t.freeRect) == "table" and t.freeRect or nil
    local pos
    if rect and tonumber(rect.left) and tonumber(rect.top) then
        pos = ctx:Pos("eui", "TOPLEFT", "UIParent", "CENTER", Num(rect.left, 0), Num(rect.top, 0))
    elseif type(t.freePos) == "table" then
        pos = ctx:Pos("eui", "CENTER", "UIParent", "CENTER", Num(t.freePos.x, 0), Num(t.freePos.y, 0))
    end
    if pos then
        ctx:SetMover(out, mover, pos)
        ctx:Mapped(KEY, label .. " free position", "movers." .. mover)
    end
end

local function ConvertPets(S, pr, out, ctx)
    local P = pr.pets
    if type(P) ~= "table" then return end
    local pf = S.Sub("petFrames", DEF_PETS)
    InheritLook(P, pr.raid)
    P.party = Bool(pf.party, false)
    P.raid = Bool(pf.raid, false)
    P.includeOwn = not Bool(S.R("partyHideSelfPet"), false)
    local tab = (P.party and not P.raid) and "party" or "raid"
    local baseW = tab == "party" and pr.party.width or pr.raid.width
    local baseH = tab == "party" and pr.party.height or pr.raid.height
    local ew = Num(pf[tab .. "_extraWidth"], Num(pf.extraWidth, 0))
    local eh = Num(pf[tab .. "_extraHeight"], Num(pf.extraHeight, 0))
    P.width = Clamp(Round(baseW + ew), 20, 400, P.width)
    P.height = Clamp(Round(baseH + eh), 10, 200, P.height)
    local dyn = { Col(pf.dynamicColor100, DEF_PETS.dynamicColor100), Col(pf.dynamicColor50, DEF_PETS.dynamicColor50),
                  Col(pf.dynamicColor0, DEF_PETS.dynamicColor0) }
    local mode = ExtraColor(P.health, pf.healthColorMode, Col(pf.healthColor, DEF_PETS.healthColor), dyn,
        S.R("healthColorMode") == "dark")
    if pf.textClassColored then P.texts.name.color = "class"
    elseif type(pf.customTextColor) == "table" then
        P.texts.name.color, P.texts.name.customColor = "custom", Col(pf.customTextColor, WHITE)
    end
    ctx:Mapped(KEY, "petFrames (party / raid / size / color " .. tostring(mode) .. ")", "pets.*")
    local position = pf[tab .. "_position"] or pf.position
    if position == "free" then
        P.position = "free"
        local view = { freeRect = pf[tab .. "_freeRect"] or pf.freeRect, freePos = pf[tab .. "_freePos"] or pf.freePos }
        FreeMover(ctx, out, "PR_pets", view, "pets")
        local fg = pf[tab .. "_freeGrowth"] or pf.freeGrowth
        if GROWTH[fg] then P.growth = fg end
    elseif position == "left" or position == "right" then
        P.position, P.attachTo, P.attachSide = "attached", "auto", (position == "left") and "LEFT" or "RIGHT"
        ctx:Mapped(KEY, "petFrames.position=" .. position, "pets.position = attached (" .. P.attachSide .. ")")
    elseif P.party or P.raid then
        ctx:Unmapped(KEY, "petFrames.position=" .. tostring(position), "pets beside their owner have no equivalent (own mover, default position)")
    end
end

local function ConvertTargets(S, pr, ctx, partyHoriz)
    local T = pr.targets
    if type(T) ~= "table" then return end
    local R = S.R
    InheritLook(T, pr.party)
    T.enabled = Bool(R("partyShowTargets"), false)
    T.includeOwn = Bool(R("partyTargetIncludeSelf"), false)
    T.width = Clamp(Round(Num(R("partyTargetWidth"), 70)), 20, 400, 70)
    T.height = Clamp(Round(Num(R("partyTargetHeight"), 33)), 10, 200, 33)
    local dyn = { Col(R("partyTargetDynamicColor100"), DEF.partyTargetDynamicColor100),
                  Col(R("partyTargetDynamicColor50"), DEF.partyTargetDynamicColor50),
                  Col(R("partyTargetDynamicColor0"), DEF.partyTargetDynamicColor0) }
    ExtraColor(T.health, R("partyTargetHealthColorMode"), Col(R("partyTargetCustomFillColor"), DEF.partyTargetCustomFillColor), dyn, false)
    T.health.bgMode = Bool(R("partyTargetBgClassColored"), false) and "class" or "custom"
    T.health.bgColor = Col(R("partyTargetCustomBgColor"), DEF.partyTargetCustomBgColor)
    T.health.bgAlpha = Alpha100(R("partyTargetBgDarkness"), 0.5)
    if Bool(R("partyTargetTextClassColored"), false) then T.texts.name.color = "class"
    else T.texts.name.color, T.texts.name.customColor = "custom", Col(R("partyTargetCustomTextColor"), WHITE) end
    T.mode = "attached"
    local p = S.src.partyTargetPosition
    if p == nil then p = partyHoriz and "bottom" or "right" end
    T.side = (p == "left" and "LEFT") or (p == "bottom" and "BELOW") or "RIGHT"
    if p == "top" then ctx:Unmapped(KEY, "partyTargetPosition=top", "targets above the frames - right side used") end
    T.x, T.y = Num(R("partyTargetOffsetX"), 0), Num(R("partyTargetOffsetY"), 0)
    ctx:Mapped(KEY, "partyShowTargets / partyTarget*", "targets.* (attached, side " .. T.side .. ")")
end

local function ConvertBoss(S, pr, out, ctx)
    local B = pr.boss
    if type(B) ~= "table" then return end
    local fb = S.Sub("friendlyBoss", DEF_BOSS)
    InheritLook(B, pr.raid)
    local disp = fb.display
    B.enabled = disp == "healers" or disp == "always"
    B.healersOnly = disp == "healers"
    B.display = "friendly"
    B.width = Clamp(Round(pr.raid.width + Num(fb.extraWidth, 0)), 20, 400, B.width)
    B.height = Clamp(Round(pr.raid.height + Num(fb.extraHeight, 0)), 10, 200, B.height)
    B.health.customColor = Col(fb.healthColor, DEF_BOSS.healthColor)
    B.health.colorMode = (fb.followDarkMode and S.R("healthColorMode") == "dark") and "darkgrey" or "custom"
    B.growth = Bool(fb.freeHorizontal, false) and "RIGHT" or "DOWN"
    ctx:Mapped(KEY, "friendlyBoss (display " .. tostring(disp) .. " / size / color)", "boss.*")
    if fb.position == "free" then
        B.position = "free"
        if B.enabled then FreeMover(ctx, out, "PR_boss", fb, "boss frames") end
    else
        B.position, B.attachTo = "attached", "auto"
        B.attachSide = (fb.position == "left") and "LEFT" or "RIGHT"
        ctx:Mapped(KEY, "friendlyBoss.position=" .. tostring(fb.position), "boss.position = attached (" .. B.attachSide .. ")")
    end
    if fb.showInDungeons and B.enabled then
        ctx:Mapped(KEY, "friendlyBoss.showInDungeons", "boss frames show whenever boss units exist")
    end
end

-- Extra Frames (tanks + chosen players) -> partyraid.extra
local DEF_EXTRA = { showTanks = false, position = "right", freePos = { x = 100, y = -120 }, freeHorizontal = false,
                    players = {}, extraWidth = 0, extraHeight = 0, wrapAfter = 0 }

local function ConvertExtra(S, pr, out, ctx)
    local E = pr.extra
    if type(E) ~= "table" then return end
    local xf = S.Sub("extraFrames", DEF_EXTRA)
    InheritLook(E, pr.raid)
    local players = {}
    for _, n in ipairs(type(xf.players) == "table" and xf.players or {}) do
        if type(n) == "string" and n ~= "" then players[#players + 1] = n end
    end
    E.tanks = Bool(xf.showTanks, false)
    E.excludeSelf = Bool(xf.excludeSelfTank, false)
    E.players = players
    E.enabled = E.tanks or #players > 0
    E.showIn = "raid"
    E.width = Clamp(Round(pr.raid.width + Num(xf.extraWidth, 0)), 20, 400, E.width)
    E.height = Clamp(Round(pr.raid.height + Num(xf.extraHeight, 0)), 10, 200, E.height)
    local free = xf.position == "free"
    local grow = Dir(xf.growDirection, GROWTH, nil)
    if not grow then
        if free then grow = Bool(xf.freeHorizontal, false) and "RIGHT" or "DOWN" else grow = pr.raid.unitGrowth end
    end
    E.growth = grow
    local wrap = Dir(xf.wrapDirection, GROWTH, nil)
    if not wrap or IsVertical(wrap) == IsVertical(grow) then wrap = IsVertical(grow) and "RIGHT" or "DOWN" end
    E.wrapGrowth = wrap
    local wa = Num(xf.wrapAfter, 0)
    E.wrapAfter = (wa > 0) and Clamp(Round(wa), 0, 20, 5) or (free and 0 or 5)
    if xf.autoResizeIndicators == false then
        ctx:Mapped(KEY, "extraFrames.autoResizeIndicators=false", "icon sizes are fixed in GravityUI anyway")
    end
    ctx:Mapped(KEY, "extraFrames (showTanks / players / size / growth)",
        ("extra (enabled=%s, %d players, growth %s / %s)"):format(tostring(E.enabled), #players, E.growth, E.wrapGrowth))
    if free then
        FreeMover(ctx, out, "PR_extra", xf, "extra frames")
    elseif E.enabled then
        ctx:Unmapped(KEY, "extraFrames.position=" .. tostring(xf.position), "extra frames have their own mover in GravityUI (default position)")
    end
end

-- saved {point, relPoint, x, y} of a content-sized display -> our mover
local function SavedMover(ctx, out, mover, p, label)
    if type(p) ~= "table" then return end
    local point = Pt(p.point) or "CENTER"
    local pos = ctx:Pos("eui", point, "UIParent", Pt(p.relPoint or p.relativePoint) or point, Num(p.x, 0), Num(p.y, 0))
    ctx:SetMover(out, mover, pos)
    ctx:Mapped(KEY, label .. ".unlockPos", "movers." .. mover)
end

local PG_COLOR = { accent = "accent", class = "class", custom = "custom" }

-- the healer mana list (src.healerMana + its unlockPos) is converted by the
-- Group Trackers migrator (Core/Migrators/GroupTrackers.lua)
local function ConvertPlayerGroup(S, pr, out, ctx)
    local pgs = type(S.src.playerGroup) == "table" and S.src.playerGroup or {}
    local pg = pr.playerGroup
    if type(pg) == "table" then
        local R = S.R
        pg.enabled = pgs.enabled == true
        pg.format = (pgs.format == "full") and "full" or "number"
        pg.textSize = Clamp(Round(Num(pgs.textSize, Num(R("groupNumberSize"), 10))), 6, 40, 12)
        pg.colorMode = PG_COLOR[pgs.textColorMode] or "accent"
        pg.color = Col(pgs.textColor or R("groupNumberColor"), WHITE)
        pg.padding = Clamp(Round(Num(pgs.padding, 4)), 0, 30, 4)
        if type(pg.background) == "table" then
            local bg = pgs.bgColor or R("customBgColor")
            pg.background.color = Col(bg, { 0, 0, 0, 0.6 }, true)
            pg.background.enabled = pg.background.color[4] > 0
        end
        if type(pg.border) == "table" then
            pg.border.size = Clamp(Round(Num(pgs.borderSize, Num(R("borderSize"), 1))), 0, 4, 1)
            pg.border.colorMode = PG_COLOR[pgs.borderColorMode] or "accent"
            pg.border.color = Col(pgs.borderColor or R("borderColor"), BLACK)
        end
        if tonumber(pgs.width) or tonumber(pgs.height) then
            ctx:Unmapped(KEY, "playerGroup.width/height", "the label is sized to its text")
        end
        if pgs.borderGradientEnabled then ctx:Unmapped(KEY, "playerGroup.borderGradientEnabled", "no gradient") end
        ctx:Mapped(KEY, "playerGroup", "playerGroup (enabled=" .. tostring(pg.enabled) .. ")")
        SavedMover(ctx, out, "PR_playergroup", pgs.unlockPos, "playerGroup")
    end
end

-------------------------------------------------------------------------------
-- Buff indicators (bm2 -> profile.partyraid.indicators)
-------------------------------------------------------------------------------
local HEALER_SPEC = { DRUID_RESTORATION = 105, PRIEST_DISCIPLINE = 256, PRIEST_HOLY = 257, MONK_MISTWEAVER = 270,
                      SHAMAN_RESTORATION = 264, PALADIN_HOLY = 65, EVOKER_PRESERVATION = 1468,
                      EVOKER_AUGMENTATION = 1473 }
local TANK_SPECS = { 73, 66, 250, 268, 104, 581 }
local CLASS_SPECS_FALLBACK = {
    WARRIOR = { 71, 72, 73 }, PALADIN = { 65, 66, 70 }, HUNTER = { 253, 254, 255 }, ROGUE = { 259, 260, 261 },
    PRIEST = { 256, 257, 258 }, DEATHKNIGHT = { 250, 251, 252 }, SHAMAN = { 262, 263, 264 }, MAGE = { 62, 63, 64 },
    WARLOCK = { 265, 266, 267 }, MONK = { 268, 270, 269 }, DRUID = { 102, 103, 104, 105 },
    DEMONHUNTER = { 577, 581, 1480 }, EVOKER = { 1467, 1468, 1473 },
}

local function AllSpecs(PR)
    local list = {}
    for _, specs in pairs(type(PR.CLASS_SPECS) == "table" and PR.CLASS_SPECS or CLASS_SPECS_FALLBACK) do
        for _, id in ipairs(specs) do list[#list + 1] = id end
    end
    return list
end

-- bucket key -> scope { specs = {[id]=true}, roles = {[ROLE]=true}, every = bool }, nil = unknown
--   healer spec keys / spec<ID> -> that spec; tanks / dps / healers / nonhealer -> our role scopes
--   (the suite's healer list includes Augmentation, our HEALER role does not: added as a spec)
local ROLE_BUCKET = { tanks = "TANK", dps = "DAMAGER", healers = "HEALER", nonhealer = "NONHEALER" }

local function BucketScope(key)
    if key == "allspecs" then return { specs = {}, roles = {}, every = true } end
    if HEALER_SPEC[key] then return { specs = { [HEALER_SPEC[key]] = true }, roles = {} } end
    local id = type(key) == "string" and tonumber(key:match("^spec(%d+)$"))
    if id then return { specs = { [id] = true }, roles = {} } end
    local role = ROLE_BUCKET[key]
    if role then
        local sc = { specs = {}, roles = { [role] = true } }
        if key == "healers" then sc.specs[1473] = true end
        return sc
    end
    return nil
end

-- role of a specialization the way our indicator scopes see it
local OUR_HEALERS = { [105] = true, [256] = true, [257] = true, [270] = true, [264] = true, [65] = true, [1468] = true }
local TANK_SET = {}
for _, id in ipairs(TANK_SPECS) do TANK_SET[id] = true end
local function SpecRole(id)
    if TANK_SET[id] then return "TANK" end
    if OUR_HEALERS[id] then return "HEALER" end
    return "DAMAGER"
end

local function Covers(scope, all)
    if scope.every then return true end
    for _, id in ipairs(all) do
        local r = SpecRole(id)
        if not (scope.specs[id] or scope.roles[r] or (scope.roles.NONHEALER and r ~= "HEALER")) then return false end
    end
    return true
end

local IND_TYPE = { icon = "icon", square = "square", bar = "bar", healthcolor = "healthcolor", border = "border" }
-- preset keys of our filter library
local OUR_PRESETS = { defensives = true, externals = true, raidcds = true, coreheals = true, lesserheals = true,
                      offensive = true, movement = true, utility = true, consumables = true }

local function SpellList(set)
    local out = {}
    for id in pairs(set) do out[#out + 1] = id end
    table.sort(out)
    return out
end

local function DirectSpells(ind)
    local set = {}
    if type(ind.spells) == "table" then
        for k, v in pairs(ind.spells) do
            local id = (v == true) and tonumber(k) or (type(v) == "number" and v) or nil
            if id and id > 0 then set[id] = true end
        end
    end
    return set
end

-- full spell set of an indicator: direct spells + enabled spells of its filters
-- (+ their custom ids) minus hidden filters; direct picks always stay
local function IndicatorSpells(ind, filters)
    local direct = DirectSpells(ind)
    local set = {}
    for id in pairs(direct) do set[id] = true end
    local function FilterIds(fid, cb)
        local f = filters[tonumber(fid) or -1]
        if type(f) ~= "table" then return end
        if type(f.spells) == "table" then
            for id, on in pairs(f.spells) do if on == true then cb(id) end end
        end
        if type(f.custom) == "table" then
            for id, on in pairs(f.custom) do if on then cb(id) end end
        end
    end
    local function Add(v)
        local id = tonumber(v)
        if id and id > 0 then set[id] = true end
    end
    if type(ind.filters) == "table" then
        for fid, on in pairs(ind.filters) do if on then FilterIds(fid, Add) end end
    end
    if type(ind.negFilters) == "table" then
        for fid, on in pairs(ind.negFilters) do
            if on then FilterIds(fid, function(id)
                id = tonumber(id)
                if id and not direct[id] then set[id] = nil end
            end) end
        end
    end
    return SpellList(set), SpellList(direct)
end

-- bm2 filter library -> partyraid.indicators.filters (ids kept)
local function ConvertFilterLibrary(bm2, t, ctx)
    local F = { list = {}, nextId = 1, seeded = true }
    local byId = {}
    local fl = type(bm2.filters) == "table" and type(bm2.filters.list) == "table" and bm2.filters.list or {}
    local maxId = 0
    for _, f in ipairs(fl) do
        local id = type(f) == "table" and tonumber(f.id)
        if id and id > 0 and not byId[id] then
            byId[id] = f
            local all, off = {}, {}
            for sid, on in pairs(type(f.spells) == "table" and f.spells or {}) do
                sid = tonumber(sid)
                if sid and sid > 0 then
                    all[sid] = true
                    if on ~= true then off[sid] = true end
                end
            end
            for sid, on in pairs(type(f.custom) == "table" and f.custom or {}) do
                sid = tonumber(sid)
                if sid and sid > 0 and on then all[sid] = true; off[sid] = nil end
            end
            F.list[#F.list + 1] = { id = id, name = type(f.name) == "string" and f.name or ("Filter " .. id),
                                    preset = OUR_PRESETS[f.preset] and f.preset or nil, spells = SpellList(all), off = off }
            maxId = math.max(maxId, id)
            if type(f.exact) == "table" and next(f.exact) then
                ctx:Unmapped(KEY, "bm2 filter '" .. tostring(f.name) .. "' exact ids", "spell families always match their variants")
            end
        end
    end
    table.sort(F.list, function(a, b) return a.id < b.id end)
    F.nextId = maxId + 1
    t.filters = F
    ctx:Mapped(KEY, "bm2.filters (" .. #F.list .. ")", "indicators.filters")
    return byId
end

local function ConvertIndicator(ind, filters, IND_DEF, report)
    local t = IND_TYPE[ind.type or "icon"]
    if not t then
        report("indicator '" .. tostring(ind.name) .. "' type " .. tostring(ind.type), "type has no equivalent - skipped")
        return nil
    end
    local o = U.DeepCopy(IND_DEF)
    o.name = type(ind.name) == "string" and ind.name ~= "" and ind.name or "Imported"
    o.enabled = ind.enabled ~= false
    o.type = t
    local resolved, direct = IndicatorSpells(ind, filters)
    local hasNeg = type(ind.negFilters) == "table" and next(ind.negFilters) ~= nil
    o.filters = {}
    if hasNeg then
        -- hidden filters: the exact resulting spell set becomes the direct list
        o.spells = resolved
        report("indicator '" .. o.name .. "' hidden filters", "resolved into direct spells (filters not linked)")
    else
        o.spells = direct
        for fid, on in pairs(type(ind.filters) == "table" and ind.filters or {}) do
            fid = tonumber(fid)
            if on and fid and filters[fid] then o.filters[fid] = true end
        end
    end
    o.ownOnly = ind.ownOnly ~= false
    o.point = Pt(ind.position) or "TOPLEFT"
    o.x, o.y = Num(ind.offsetX, 0), Num(ind.offsetY, 0)
    o.growth = Dir(ind.growDirection, GROWTH_C, "RIGHT")
    o.size = Clamp(Round(Num(ind.size, 18)), 4, 48, 18)
    o.spacing = Clamp(Round(Num(ind.spacing, 0)), 0, 10, 0)
    local mx = tonumber(ind.maxIcons)
    o.max = (mx and mx > 0) and Clamp(Round(mx), 1, 10, 3) or Clamp(#resolved, 1, 10, 3)
    o.perRow = Clamp(Round(Num(ind.iconsPerRow, 0)), 0, 10, 0)
    if ind.showIn == "raid" or ind.showIn == "party" then o.showIn = ind.showIn end
    local alpha = Alpha100(ind.opacity or ind.barColorOpacity or ind.borderOpacity, 1)
    if type(ind.color) == "table" then
        local c = Col(ind.color, o.color)
        o.color = { c[1], c[2], c[3], alpha }
    end
    o.barWidth = Clamp(Round(Num(ind.barWidth, o.barWidth)), 2, 200, o.barWidth)
    o.barHeight = Clamp(Round(Num(ind.barHeight, o.barHeight)), 1, 50, o.barHeight)
    if ind.orientation == "VERTICAL" then o.orientation = "VERTICAL" end
    o.borderSize = Clamp(Round(Num(ind.borderWidthPx, Num(ind.borderWidth, o.borderSize))), 1, 6, 2)
    o.swipe = ind.showDuration ~= false
    o.duration.text = ind.showDurationText == true
    o.duration.size = Clamp(Round(Num(ind.durationTextSize, 8)), 6, 30, 8)
    o.stacks.show = ind.showStacks ~= false
    o.stacks.size = Clamp(Round(Num(ind.stacksTextSize, 8)), 6, 30, 8)
    o.iconBorder = { size = Clamp(Round(Num(ind.indBorderSize, 1)), 0, 4, 1), color = Col(ind.indBorderColor, BLACK) }
    if type(o.threshold) == "table" then
        o.threshold = { enabled = ind.thresholdEnabled == true, seconds = Clamp(Num(ind.threshold, 3), 1, 60, 3),
                        color = Col(ind.thresholdColor, { 1, 0.25, 0.25 }) }
    end
    if type(o.pandemic) == "table" then
        o.pandemic = { enabled = ind.pandemicBorderEnabled == true, size = Clamp(Round(Num(ind.pandemicBorderWidth, 2)), 1, 6, 2),
                       color = Col(ind.pandemicBorderColor, { 1, 0.2, 0.2 }) }
    end
    for _, k in ipairs({ "anchorTo", "customOrder", "displayGlowType", "hideIcon", "spellColors", "filterColors", "exactSpells" }) do
        if ind[k] ~= nil and ind[k] ~= false and ind[k] ~= 0 and not (type(ind[k]) == "table" and next(ind[k]) == nil) then
            report("indicator '" .. o.name .. "'." .. k, "no equivalent")
        end
    end
    if #resolved == 0 then
        report("indicator '" .. o.name .. "'", "no spells resolved - skipped")
        return nil
    end
    return o
end

local BUCKET_RANK = { allspecs = 1, nonhealer = 3, healers = 4, tanks = 4, dps = 4 }

local function ConvertIndicators(S, pr, ctx, PR)
    local t = pr.indicators
    if type(t) ~= "table" then return end
    local IND_DEF = type(PR.INDICATOR_DEFAULTS) == "table" and PR.INDICATOR_DEFAULTS or nil
    if not IND_DEF then return end
    local reported = {}
    local function Report(src, why)
        if reported[src] then return end
        reported[src] = true
        ctx:Unmapped(KEY, src, why)
    end
    local bm2 = S.src.bm2
    local buckets, filters = {}, {}
    if type(bm2) == "table" then
        filters = ConvertFilterLibrary(bm2, t, ctx)
        for key, b in pairs(type(bm2.specs) == "table" and bm2.specs or {}) do
            if type(b) == "table" and type(b.inds) == "table" then
                buckets[#buckets + 1] = { key = key, inds = b.inds }
                if type(b.inhDis) == "table" and next(b.inhDis) then
                    Report("bm2.specs." .. tostring(key) .. ".inhDis", "per-spec disables of shared indicators are lost")
                end
            end
        end
    elseif type(S.src.bmIndicators) == "table" and S.src.bmDisplayMode ~= "simple" then
        -- legacy indicator lists (direct spells per healer spec)
        for key, list in pairs(S.src.bmIndicators) do
            local inds = type(list) == "table" and (type(list.indicators) == "table" and list.indicators or list) or nil
            if inds then buckets[#buckets + 1] = { key = key, inds = inds } end
        end
    else
        return     -- nothing in the source: v2 seeds its starter indicators
    end
    table.sort(buckets, function(a, b)
        local ra = BUCKET_RANK[a.key] or (HEALER_SPEC[a.key] and 2) or 5
        local rb = BUCKET_RANK[b.key] or (HEALER_SPEC[b.key] and 2) or 5
        if ra ~= rb then return ra < rb end
        return tostring(a.key) < tostring(b.key)
    end)
    -- identical indicators of several buckets become one (scopes merged)
    local list, bySig = {}, {}
    local all = AllSpecs(PR)
    for _, b in ipairs(buckets) do
        local scope = BucketScope(b.key)
        if not scope then
            Report("bm2 bucket " .. tostring(b.key), "unknown spec bucket - skipped")
        else
            for _, ind in ipairs(b.inds) do
                if type(ind) == "table" then
                    local o = ConvertIndicator(ind, filters, IND_DEF, Report)
                    if o then
                        local sig = Ser(o)
                        local e = bySig[sig]
                        if not e then
                            e = { o = o, scope = { specs = {}, roles = {}, every = false } }
                            bySig[sig] = e
                            list[#list + 1] = e
                        end
                        if scope.every then e.scope.every = true end
                        for id in pairs(scope.specs) do e.scope.specs[id] = true end
                        for r in pairs(scope.roles) do e.scope.roles[r] = true end
                    end
                end
            end
        end
    end
    t.list, t.nextId, t.seeded = {}, 1, true
    for _, e in ipairs(list) do
        local covered = Covers(e.scope, all)
        e.o.specs = covered and {} or e.scope.specs
        e.o.roles = covered and {} or e.scope.roles
        e.o.id = t.nextId
        t.nextId = t.nextId + 1
        t.list[#t.list + 1] = e.o
        local ns, roles = 0, {}
        for _ in pairs(e.o.specs) do ns = ns + 1 end
        for r in pairs(e.o.roles) do roles[#roles + 1] = r end
        table.sort(roles)
        local nf = 0
        for _ in pairs(e.o.filters) do nf = nf + 1 end
        ctx:Mapped(KEY, "buff indicator '" .. e.o.name .. "'",
            ("indicators[%d] (%s, %d direct spells, %d filters, %s)"):format(e.o.id, e.o.type, #e.o.spells, nf,
                covered and "every spec" or (ns .. " specs" .. (#roles > 0 and (" + roles " .. table.concat(roles, ",")) or ""))))
    end
end

-------------------------------------------------------------------------------
-- Profile converter
-------------------------------------------------------------------------------
local function Step(ctx, label, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then ctx:Unmapped(KEY, label, "converter error: " .. tostring(err)) end
    return ok
end

local function ConvertLayoutVisuals(S, l, ctx, kind)
    local rep = Reporter(ctx, S, kind)
    Step(ctx, kind .. " health", ConvertHealth, S, l, rep, kind)
    Step(ctx, kind .. " absorbs", ConvertAbsorbs, S, l, rep)
    Step(ctx, kind .. " power", ConvertPower, S, l, rep)
    Step(ctx, kind .. " border", ConvertBorder, S, l, rep)
    Step(ctx, kind .. " name bar", ConvertNameBar, S, l, rep)
    Step(ctx, kind .. " texts", ConvertTexts, S, l, rep, kind)
    Step(ctx, kind .. " icons", ConvertIcons, S, l, rep)
    Step(ctx, kind .. " dispel", ConvertDispel, S, l, rep)
    Step(ctx, kind .. " range", ConvertRange, S, l, rep)
    Step(ctx, kind .. " auras", ConvertAuras, S, l, ctx, kind)
    return rep
end

local function ConvertGeneral(S, _, g, ctx)
    local R = S.R
    g.texture = H.Statusbar(R("healthBarTexture"))
    local raw = R("healthBarTexture")
    ctx:Mapped(KEY, "healthBarTexture=" .. tostring(raw),
        "general.texture = '" .. g.texture .. "'" .. ((g.texture == "") and " (theme statusbar; not a GravityUI texture)" or ""))
    g.smooth = Bool(R("smoothBars"), true)
    -- health colors were converted explicitly per group: keep them (no live
    -- Unit Frame colors) and mark the profile as already on health model 2
    g.useUnitFrameColors = false
    g.healthModel = 2
    g.offlineColor = Col(R("statusColorOffline"), DEF.statusColorOffline)
    g.deadColor = Col(R("statusColorDead"), DEF.statusColorDead)
    g.dispelColors = g.dispelColors or {}
    for _, t in ipairs({ "Magic", "Curse", "Disease", "Poison", "Bleed" }) do
        local c = Col(R("dispelColor" .. t), DEF["dispelColor" .. t], true)
        g.dispelColors[t] = { c[1], c[2], c[3] }
        if c[4] <= 0 then ctx:Unmapped(KEY, "dispelColor" .. t .. ".a=0", "every dispel type is highlighted") end
    end
    -- the suite always parks Blizzard's party / raid frames. Its "party panel"
    -- toggle (root.hideBlizzardPartyFrame = the raid manager side panel) is
    -- owned by Quality of Life > Autohide now and mapped by the QoL migrator
    -- (autohide.raidManager); a partial section here would replace the whole
    -- qol section on a single-module import, so it is not written here.
    g.hideBlizzardParty, g.hideBlizzardRaid = true, true
    ctx:Mapped(KEY, "smoothBars / statusColorOffline / statusColorDead / dispelColor*",
        "general.smooth / offlineColor / deadColor / dispelColors")
end

local function ReportExtras(S, ctx)
    local src = S.src
    if src.useBlizzardStyle or src.useClassicStyle then
        ctx:Unmapped(KEY, "useBlizzardStyle / useClassicStyle", "stock Blizzard frame look has no equivalent")
    end
    if type(src.specUnlockOverrides) == "table" then
        ctx:Unmapped(KEY, "per-spec layout positions", "one position per profile in GravityUI (the live one is used)")
    end
end

local function FromEUI(eui, out, ctx)
    local PR = GUI:GetModule("PartyRaid")
    if not PR or type(PR.DEFAULTS) ~= "table" then return end
    if type(eui) ~= "table" or type(eui.Module) ~= "function" then return end
    local okM, src = pcall(eui.Module, eui, SRC_ADDON)
    if not okM or type(src) ~= "table" or next(src) == nil then return end
    if PR.Extra and PR.Extra.FillDefaults then pcall(PR.Extra.FillDefaults) end

    local S = NewSource(src, eui)
    local pr = U.DeepCopy(PR.DEFAULTS)
    out[KEY] = pr

    local raidInfo, partyInfo = {}, {}
    Step(ctx, "general", ConvertGeneral, S, eui, pr.general, ctx)
    Step(ctx, "raid layout", function()
        raidInfo = ConvertRaidLayout(S, pr.raid, ctx, Reporter(ctx, S, "raid"))
    end)
    ConvertLayoutVisuals(S, pr.raid, ctx, "raid")
    Step(ctx, "party layout", function()
        partyInfo = ConvertPartyLayout(S, pr.party, ctx, Reporter(ctx, S, "party"))
    end)
    ConvertLayoutVisuals(S, pr.party, ctx, "party")
    Step(ctx, "party portrait", ConvertPortrait, S, pr.party, Reporter(ctx, S, "party"))
    if pr.raid.portrait then pr.raid.portrait.mode = "none" end
    Step(ctx, "pets", ConvertPets, S, pr, out, ctx)
    Step(ctx, "party targets", ConvertTargets, S, pr, ctx, partyInfo.horiz)
    Step(ctx, "boss frames", ConvertBoss, S, pr, out, ctx)
    Step(ctx, "extra frames", ConvertExtra, S, pr, out, ctx)
    Step(ctx, "player group", ConvertPlayerGroup, S, pr, out, ctx)
    Step(ctx, "buff indicators", ConvertIndicators, S, pr, ctx, PR)
    if raidInfo.unitG and partyInfo.pcs then
        Step(ctx, "positions", ConvertPositions, S, eui, out, ctx, raidInfo, partyInfo)
    end
    Step(ctx, "extras", ReportExtras, S, ctx)
    local sync = {}
    for sec, v in pairs(S.sync) do if v == false then sync[#sync + 1] = sec end end
    table.sort(sync)
    ctx:Mapped(KEY, "party view (unsynced sections: " .. (#sync > 0 and table.concat(sync, ", ") or "none") .. ")",
        "party layout")
end

-------------------------------------------------------------------------------
-- Click casting (account-wide) -> global.clickcast
-------------------------------------------------------------------------------
-- source type -> our type ("dynamicrez" = class resurrection lines)
local CC_TYPE = { target = "target", menu = "menu", spell = "spell", macro = "macro", item = "item", dispel = "dispel",
                  trinket1 = "trinket1", trinket2 = "trinket2", external = "external", dynamicrez = "rez" }
local GROUP_CTX = { "solo", "party", "raid", "pvp" }

local function ConvertBinding(b, report, where)
    if type(b) ~= "table" then return nil end
    local t = CC_TYPE[b.type]
    if not t then
        if type(b.key) == "string" and b.enabled ~= false then
            report(where .. " " .. tostring(b.type) .. " on " .. b.key, "binding type has no equivalent")
        end
        return nil
    end
    local o = { enabled = b.enabled ~= false, type = t, oocOnly = b.oocOnly == true,
                friendly = b.hoverFriendly ~= false, enemy = b.hoverEnemy == true, smartRez = b.smartRez == true }
    if type(b.key) == "string" and b.key ~= "" then o.key = b.key end
    local hc = b.hovercast
    o.hovercast = (hc == "both") and "both" or (hc == true)
    if type(b.spell) == "string" then o.spell = b.spell end
    if tonumber(b.spellID) then o.spellID = tonumber(b.spellID) end
    if type(b.macroName) == "string" then o.macroName = b.macroName end
    if tonumber(b.itemSlot) then o.itemSlot = tonumber(b.itemSlot) end
    if type(b.itemName) == "string" then o.itemName = b.itemName end
    -- content gate: nil = everywhere; missing fields count as on
    if type(b.groupCtx) == "table" then
        local gate = {}
        for _, k in ipairs(GROUP_CTX) do gate[k] = b.groupCtx[k] ~= false end
        o.groupCtx = gate
    end
    return o
end

local function ConvertList(list, report, where)
    local out = {}
    for _, b in ipairs(type(list) == "table" and list or {}) do
        local o = ConvertBinding(b, report, where)
        if o then out[#out + 1] = o end
    end
    return out
end

local function GlobalFromEUI(eui, gOut, ctx)
    local root = type(eui) == "table" and eui.root
    local cc = type(root) == "table" and root.clickCast
    if type(cc) ~= "table" then return end
    local PR = GUI:GetModule("PartyRaid")
    local base = PR and PR.ClickCast and PR.ClickCast.DEFAULTS
    local out = U.DeepCopy(type(base) == "table" and base or { hover = { enabled = true }, specs = {}, globals = {} })
    local function Report(src, why) ctx:Unmapped(KEY, "clickCast " .. src, why) end
    out.enabled = cc.enabled == true
    out.allFrames = cc.allFrames ~= false
    out.downClick = cc.downClick ~= false
    out.clearTargeting = cc.clearTargeting ~= false
    out.seeded = true
    out.globals = ConvertList(cc.globals, Report, "global")
    out.specs = {}
    local nSpecs = 0
    for k, list in pairs(type(cc.specs) == "table" and cc.specs or {}) do
        local id = tonumber(k)
        if id and id > 0 then
            local l = ConvertList(list, Report, "spec " .. id)
            if #l > 0 then out.specs[id] = l; nSpecs = nSpecs + 1 end
        end
    end
    gOut.clickcast = out
    ctx:Mapped(KEY, "clickCast (enabled / allFrames / downClick / clearTargeting / bindings)",
        ("global.clickcast (%d global rows, %d specs)"):format(#out.globals, nSpecs))
end

GUI:RegisterMigrator(KEY, {
    label = "Party & Raid",
    order = 25,
    replacesAddons = { SRC_ADDON },
    available = function() return GUI:GetModule("PartyRaid") ~= nil end,
    fromEUI = FromEUI,
    globalFromEUI = GlobalFromEUI,
})
