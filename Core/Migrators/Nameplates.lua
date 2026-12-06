-------------------------------------------------------------------------------
-- GravityUI - Migration: Nameplates
--
-- v1 had no nameplates of its own (its nameplate import strings were never
-- installed): everything comes from the external suite ("legacy_eui"), whose
-- nameplate settings live in profiles[active].addons.<nameplate addon>.
-- Its saved data only holds values that differ from its defaults, and color
-- tables may be partial, so the source defaults that matter for the
-- conversion are merged underneath first (DEF below; numbers / names only).
-- Values with a different scale: health bar width is stored as extra width
-- over 150, opacities partly in percent.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

local MOD = "nameplates"
local SRC_ADDON = "EllesmereUINameplates"

local function C(r, g, b) return { r = r, g = g, b = b } end
local WHITE = C(1, 1, 1)

-- source defaults (missing keys = these values)
local DEF = {
    healthBarWidth = 6, healthBarHeight = 17, castBarHeight = 17, castBarOffsetY = 0,
    healthBarTexture = "none", castBarTexture = "none",
    bgColor = C(0.12, 0.12, 0.12), bgAlpha = 1, castBgColor = C(0.1, 0.1, 0.1), castBgAlpha = 0.9,
    showBorder = true, borderSize = 1, borderColor = C(0.067, 0.067, 0.067),
    customBorderEnabled = false, customBorderSize = 1, customBorderColor = C(0.067, 0.067, 0.067),
    absorbStyle = "blizzard", absorbColor = WHITE,
    textSlotTop = "enemyName", textSlotRight = "healthPercent", textSlotLeft = "none", textSlotCenter = "none",
    textSlotBottomLeft = "none", textSlotBottomRight = "none", textSlotTopLeft = "none", textSlotTopRight = "none",
    enemyNameWidthPct = 100,
    tapped = C(0.5, 0.5, 0.5), neutral = C(0.81, 0.72, 0.19), enemyInCombat = C(0.8, 0.137, 0.137),
    caster = C(0.231, 0.51, 0.965), miniboss = C(0.518, 0.243, 0.984), boss = C(0.518, 0.243, 0.984),
    focus = C(0.051, 0.82, 0.62), focusColorEnabled = true, target = C(0.459, 0.89, 0.58), targetColorEnabled = false,
    questMobColorEnabled = false, questMobColor = C(0.157, 0.855, 0.475), darkenEnemiesOOC = true,
    threatColorMode = "instances", threatColorHealth = true,
    tankHasAggro = C(0.05, 0.82, 0.62), tankHasAggroEnabled = false, classicTankAggro = false,
    tankLosingAggro = C(0.81, 0.72, 0.19), tankNoAggro = C(1, 0.22, 0.17),
    offTankAggro = C(0.188, 0.761, 0.812), offTankAggroEnabled = true,
    dpsHasAggro = C(1, 0.5, 0), dpsNearAggro = C(0.81, 0.72, 0.19), dpsNoAggro = C(0.35, 0.75, 0.35), dpsNoAggroEnabled = false,
    castBar = C(0.7, 0.4, 0.9), interruptReady = C(0.92, 0.35, 0.2), interruptReadyColorEnabled = true,
    castBarUninterruptible = C(0.45, 0.45, 0.45), castBarImportant = C(1, 0.2, 0.2), importantCastColorEnabled = false,
    importantCastGlow = true, importantCastGlowColor = C(1, 0.2, 0.2),
    interruptedFlashEnabled = true, interruptedFlashColor = C(0.8, 0, 0), castBarShieldEnabled = true,
    showCastIcon = true, castIconOnRight = false, castIconFullSize = false,
    castNameSize = 10, castNameColor = WHITE, castNameSide = "left",
    castTargetSize = 10, castTargetSide = "right", castTargetClassColor = true, castTargetColor = WHITE,
    castCombineNameTarget = false, showCastTimer = true, castTimerSide = "right", castTimerSize = 10, castTimerColor = WHITE,
    debuffSlot = "top", buffSlot = "left", ccSlot = "right", debuffIncludeCC = false, maxDebuffs = 5,
    debuffSpacing = 2, buffSpacing = 2, ccSpacing = 2,
    debuffCropIcons = false, buffCropIcons = false, ccCropIcons = false,
    topSlotSize = 26, rightSlotSize = 24, leftSlotSize = 24, toprightSlotSize = 24, topleftSlotSize = 24, bottomSlotSize = 26,
    topleftSlotGrowth = "left", toprightSlotGrowth = "right",
    debuffTimerPosition = "topleft", buffTimerPosition = "topleft", ccTimerPosition = "topleft",
    auraDurationTextSize = 11, auraDurationTextColor = WHITE, auraStackTextSize = 11, auraStackTextColor = WHITE,
    auraStackTextPosition = "bottomright", showAuraTooltips = false, dispelGlow = false,
    raidMarkerPos = "topright", raidMarkerSize = 24, classificationSlot = "topleft", rareEliteIconSize = 20,
    classificationHideRare = false, classificationHideQuest = false,
    targetScale = 100, nonTargetKeepFocus = true, nonTargetCastFull = false, minorEnemyScale = 100,
    targetGlowStyle = "ellesmereui", targetBorderColor = WHITE, targetGlowColor = C(0.4117, 0.6667, 1), targetGlowAlpha = 1,
    targetHighlightColor = WHITE, targetHighlightAlpha = 0.2,
    showTargetArrows = false, targetArrowColor = WHITE, targetArrowClassColor = false, targetArrowScale = 1,
    targetOverlayTexture = "none", targetOverlayAlpha = 1, targetOverlayColor = WHITE,
    hoverOverlayTexture = "none", hoverColor = WHITE, hoverAlpha = 0.3,
    focusOverlayTexture = "striped-v2", focusOverlayAlpha = 1, focusOverlayColor = WHITE,
    kickTickEnabled = true, kickTickColor = WHITE, castOverlayEnabled = false, castScale = 100,
    outOfCombatAlpha = 100, outOfRangeMode = "disabled", outOfRangeAlpha = 50,
    customBorderTexture = "solid", debuffColorsEnabled = false, debuffColorsPlayerOnly = true,
    showClassPower = false, classPowerPos = "bottom", classPowerYOffset = 1, classPowerGap = 2, classPowerScale = 1,
    miniColoringMPlusOnly = false,
    lowHpGlow = false,
    stackingEnabled = true, stackingFriendly = false, stackSpacingScale = 100, hitboxScaleX = 100, hitboxScaleY = 100,
    showFriendlyPlayers = true, friendlyNameOnly = true, friendlyHealthBarWidth = 150, friendlyHealthBarHeight = 17,
    classColorFriendly = true, friendlyBarColor = C(0.314, 0.8, 0.408), friendlyNameSize = 15, friendlyNameTextSize = 12,
    friendlyClickThrough = false, showFriendlyNPCs = false, friendlyNPCNameSize = 13, friendlyNPCColor = C(0, 1, 0),
}
-- per text slot defaults
local SLOTS = { "Top", "Right", "Left", "Center", "BottomLeft", "BottomRight", "TopLeft", "TopRight" }
for _, s in ipairs(SLOTS) do
    DEF["textSlot" .. s .. "Size"] = 10
    DEF["textSlot" .. s .. "XOffset"] = 0
    DEF["textSlot" .. s .. "YOffset"] = 0
    DEF["textSlot" .. s .. "Color"] = WHITE
    DEF["textSlot" .. s .. "ClassColor"] = false
end
for _, p in ipairs({ "top", "right", "left", "topright", "topleft", "bottom" }) do
    DEF[p .. "SlotXOffset"] = 0
    DEF[p .. "SlotYOffset"] = 0
end

-- copy with the source defaults merged underneath, colors per component
local function Source(raw)
    local d = U.DeepCopy(raw)
    for k, v in pairs(DEF) do
        local cur = d[k]
        if cur == nil then
            d[k] = U.DeepCopy(v)
        elseif type(v) == "table" and type(cur) == "table" then
            for ck, cv in pairs(v) do if cur[ck] == nil then cur[ck] = cv end end
        end
    end
    return d
end

local function Col(c) return H.Color(c) end

-- "sm:<name>" = LibSharedMedia name; internal texture keys follow the theme
local function Bar(name)
    if type(name) ~= "string" or not name:find("^sm:") then return "" end
    return H.Statusbar(name)
end

-------------------------------------------------------------------------------
-- Texts (slot layout of the source -> our positions)
-------------------------------------------------------------------------------
local SLOT_POS = { Top = "TOP", TopLeft = "TOPLEFT", TopRight = "TOPRIGHT", Left = "LEFT", Center = "CENTER",
                   Right = "RIGHT", BottomLeft = "BOTTOMLEFT", BottomRight = "BOTTOMRIGHT" }
-- inside-bar slots sit a few pixels in from the bar edge in the source
local SLOT_X = { Left = 4, Right = -2 }
local SLOT_Y = { Top = 4, TopLeft = 4, TopRight = 4 }
local NAME_EL = { enemyName = true, levelName = true, nameLevel = true }
local HEALTH_EL = { healthPercent = "percent", healthPercentNoSign = "percent", healthNumber = "current",
                    healthPctNum = "pctcur", healthPctNumDash = "pctcur", healthNumPct = "curpct",
                    healthNumPctDash = "curpct", healthNumMax = "curmax" }

local function SlotText(d, slot, show)
    local k = "textSlot" .. slot
    local t = {
        show = show,
        position = SLOT_POS[slot],
        size = U.Round(H.Clamp(H.Num(d[k .. "Size"], 10), 6, 24)),
        x = H.Num(d[k .. "XOffset"], 0) + (SLOT_X[slot] or 0),
        y = H.Num(d[k .. "YOffset"], 0) + (SLOT_Y[slot] or 0),
    }
    local mode = d[k .. "ColorMode"]
    if mode == "class" or d[k .. "ClassColor"] == true then
        t.color = "class"
    else
        local c = Col(d[k .. "Color"])
        if c and not (c[1] > 0.99 and c[2] > 0.99 and c[3] > 0.99) then
            t.color, t.customColor = "custom", c
        else
            t.color = "white"
        end
    end
    return t
end

local function ConvertTexts(d, tdb, ctx)
    local nameSlot, healthSlot, levelSlot
    for _, s in ipairs(SLOTS) do
        local el = d["textSlot" .. s]
        if NAME_EL[el] and not nameSlot then nameSlot = s
        elseif HEALTH_EL[el] and not healthSlot then healthSlot = s
        elseif el == "level" and not levelSlot then levelSlot = s
        elseif el and el ~= "none" and el ~= "" then
            ctx:Unmapped(MOD, "textSlot" .. s .. "=" .. tostring(el), "no matching text in GravityUI")
        end
    end
    if nameSlot then
        tdb.name = SlotText(d, nameSlot, true)
        tdb.name.widthPct = U.Round(H.Clamp(H.Num(d.enemyNameWidthPct, 100), 20, 200))
        local el = d["textSlot" .. nameSlot]
        if el == "levelName" or el == "nameLevel" then
            levelSlot = levelSlot or nameSlot
            ctx:Unmapped(MOD, "textSlot" .. nameSlot .. "=" .. el, "level is a separate text in GravityUI")
        end
    else
        tdb.name = { show = false }
    end
    if healthSlot then
        tdb.health = SlotText(d, healthSlot, true)
        tdb.healthFormat = HEALTH_EL[d["textSlot" .. healthSlot]]
        tdb.healthDecimals = d["textSlot" .. healthSlot .. "PctDecimal"] == true
    else
        tdb.health = { show = false }
    end
    if levelSlot then
        tdb.level = SlotText(d, levelSlot, true)
        if levelSlot == nameSlot then
            -- same slot as the name: level goes to the opposite end of the bar
            tdb.level.position = (tdb.name.position == "RIGHT") and "LEFT" or "RIGHT"
            tdb.level.x = 0
        end
    else
        tdb.level = { show = false }
    end
    ctx:Mapped(MOD, "text slots (name / health / level)", "nameplates.types.enemy*.name|health|level")
end

-------------------------------------------------------------------------------
-- Auras / icons (the source places elements into slots around the bar)
-------------------------------------------------------------------------------
local ROW = {
    top = { "TOP", "CENTER" }, bottom = { "BOTTOM", "CENTER" }, left = { "LEFT", "CENTER" }, right = { "RIGHT", "CENTER" },
}
local function SlotRow(d, slot)
    if slot == "topleft" then return "TOP", (d.topleftSlotGrowth == "left") and "LEFT" or "RIGHT" end
    if slot == "topright" then return "TOP", (d.toprightSlotGrowth == "right") and "RIGHT" or "LEFT" end
    local r = ROW[slot]
    if r then return r[1], r[2] end
end

local function SlotSize(d, slot, coreKey, fallback)
    local own = H.Num(d[coreKey])
    if own then return own end
    if slot and slot ~= "none" then return H.Num(d[slot .. "SlotSize"], fallback) end
    return fallback
end

local function ConvertRow(d, out, kind, srcKind, slot, ctx)
    local a = out.auras[kind]
    local anchor, growth = SlotRow(d, slot)
    if not anchor then
        a.enabled = false
        ctx:Mapped(MOD, srcKind .. "Slot=" .. tostring(slot), "nameplates.auras." .. kind .. ".enabled = false")
        return
    end
    a.enabled = true
    a.anchor, a.growth = anchor, growth
    a.size = U.Round(H.Clamp(SlotSize(d, slot, srcKind .. "CoreSize", 24), 10, 48))
    a.spacing = U.Round(H.Clamp(H.Num(d[srcKind .. "Spacing"], 2), 0, 10))
    a.x = H.Num(d[slot .. "SlotXOffset"], 0)
    a.y = H.Num(d[slot .. "SlotYOffset"], 0)
    if anchor == "LEFT" then a.x = a.x - 2 elseif anchor == "RIGHT" then a.x = a.x + 2 elseif anchor == "TOP" then a.y = a.y + 2 end
    a.x = H.Clamp(a.x, -150, 150)
    a.y = H.Clamp(a.y, -150, 150)
    ctx:Mapped(MOD, srcKind .. " row (slot " .. slot .. ", size, spacing, offsets)", "nameplates.auras." .. kind)
end

local SIDE_FROM_SLOT = { top = "TOP", bottom = "BOTTOM", left = "LEFT", right = "RIGHT", topleft = "TOPLEFT", topright = "TOPRIGHT" }

-- "always show" / "never show" spell lists of the debuff and crowd control
-- rows -> the matching row's include / exclude lists. The source lists are
-- maps spellID -> true (active) / false (switched off).
local function ConvertRowLists(d, out, f, ctx)
    local ccRow = d.debuffIncludeCC and "debuffs" or "cc"
    local function Include(listKey, anyKey, row)
        local list, any = f[listKey], type(f[anyKey]) == "table" and f[anyKey] or {}
        if type(list) ~= "table" then return end
        local ids, off = {}, 0
        for id, on in pairs(list) do
            id = tonumber(id)
            if id and on == true then ids[#ids + 1] = id elseif id then off = off + 1 end
        end
        if off > 0 then ctx:Unmapped(MOD, ("npAuraFilters.%s (%d disabled entries)"):format(listKey, off), "only active entries are converted") end
        if #ids == 0 then return end
        table.sort(ids)
        local inc = out.auras[row].include or {}
        for _, id in ipairs(ids) do inc[#inc + 1] = { id = id, any = (any[id] or any[tostring(id)]) and true or false } end
        out.auras[row].include = inc
        ctx:Mapped(MOD, ("npAuraFilters.%s (%d spells)"):format(listKey, #ids), "nameplates.auras." .. row .. ".include")
    end
    local function Exclude(listKey, row)
        local list = f[listKey]
        if type(list) ~= "table" then return end
        local ids = {}
        for id, on in pairs(list) do
            id = tonumber(id)
            if id and on == true then ids[#ids + 1] = id end
        end
        if #ids == 0 then return end
        table.sort(ids)
        local ex = out.auras[row].exclude or {}
        for _, id in ipairs(ids) do ex[#ex + 1] = id end
        out.auras[row].exclude = ex
        ctx:Mapped(MOD, ("npAuraFilters.%s (%d spells)"):format(listKey, #ids), "nameplates.auras." .. row .. ".exclude")
    end
    Include("include", "includeAnyCaster", "debuffs")
    Include("ccInclude", "ccIncludeAnyCaster", ccRow)
    Exclude("exclude", "debuffs")
    Exclude("ccExclude", ccRow)
end

local function ConvertAuras(d, out, ctx)
    out.auras = { debuffs = {}, buffs = {}, cc = {}, duration = {}, stacks = {} }
    ConvertRow(d, out, "debuffs", "debuff", d.debuffSlot, ctx)
    ConvertRow(d, out, "buffs", "buff", d.buffSlot, ctx)
    local ccSlot = d.ccSlot
    if d.debuffIncludeCC then ccSlot = "none" end
    ConvertRow(d, out, "cc", "cc", ccSlot, ctx)
    out.auras.debuffs.max = U.Round(H.Clamp(H.Num(d.maxDebuffs, 5), 1, 12))
    local f = type(d.npAuraFilters) == "table" and d.npAuraFilters or {}
    local all = type(f.debuffs) == "table" and f.debuffs.all == true
    out.auras.debuffs.filter = all and "all" or "blizzard"
    local bf = d.npEnemyBuffFilter
    out.auras.buffs.filter = (bf == "showall" and "all") or (bf == "dispellable" and "dispellable") or "important"
    out.auras.buffs.stealable = true
    out.auras.cropIcons = (d.debuffCropIcons or d.buffCropIcons or d.ccCropIcons) and true or false
    out.auras.tooltips = d.showAuraTooltips == true
    out.auras.duration.show = d.debuffTimerPosition ~= "none"
    out.auras.duration.size = U.Round(H.Clamp(H.Num(d.debuffDurationTextSize, H.Num(d.auraDurationTextSize, 11)), 6, 20))
    out.auras.duration.color = Col(d.debuffDurationTextColor) or Col(d.auraDurationTextColor)
    out.auras.stacks.show = d.auraStackTextPosition ~= "none"
    out.auras.stacks.size = U.Round(H.Clamp(H.Num(d.auraStackTextSize, 11), 6, 20))
    out.auras.stacks.color = Col(d.auraStackTextColor)
    ctx:Mapped(MOD, "aura filters / texts", "nameplates.auras")
    ConvertRowLists(d, out, f, ctx)
    if d.pandemicGlow then ctx:Unmapped(MOD, "pandemicGlow", "no pandemic glow in GravityUI") end

    -- icons
    local ic = { raidMarker = {}, classification = {}, quest = {} }
    out.icons = ic
    local rp = d.raidMarkerPos
    if rp == "none" or not SIDE_FROM_SLOT[rp] then
        ic.raidMarker.enabled = false
    else
        ic.raidMarker.enabled = true
        ic.raidMarker.point = SIDE_FROM_SLOT[rp]
        ic.raidMarker.size = U.Round(H.Clamp(SlotSize(d, rp, "raidMarkerCoreSize", H.Num(d.raidMarkerSize, 24)), 8, 40))
        ic.raidMarker.x = H.Clamp(H.Num(d[rp .. "SlotXOffset"], 0) + ((rp == "left") and -2 or (rp == "right") and 2 or 0), -150, 150)
        ic.raidMarker.y = H.Clamp(H.Num(d[rp .. "SlotYOffset"], 0), -150, 150)
    end
    local cs = d.classificationSlot
    if cs == "none" or not SIDE_FROM_SLOT[cs] then
        ic.classification.enabled, ic.quest.enabled = false, false
    else
        local size = U.Round(H.Clamp(SlotSize(d, cs, "rareCoreSize", H.Num(d.rareEliteIconSize, 20)), 8, 40))
        ic.classification.enabled = not d.classificationHideRare
        ic.classification.point, ic.classification.size = SIDE_FROM_SLOT[cs], size
        ic.classification.x = H.Clamp(H.Num(d[cs .. "SlotXOffset"], 0), -150, 150)
        ic.classification.y = H.Clamp(H.Num(d[cs .. "SlotYOffset"], 0), -150, 150)
        ic.quest.enabled = not d.classificationHideQuest
    end
    ctx:Mapped(MOD, "raidMarkerPos / classificationSlot", "nameplates.icons")
end

-------------------------------------------------------------------------------
-- Castbar
-------------------------------------------------------------------------------
local INSIDE = { left = "LEFT", right = "RIGHT", center = "CENTER" }

local function ConvertCastbar(d, out, ctx)
    local cb = { colors = {}, icon = {}, name = {}, timer = {}, target = {} }
    out.castbar = cb
    cb.height = U.Round(H.Clamp(H.Num(d.castBarHeight, 17), 4, 30))
    cb.gap = U.Round(H.Clamp(H.Num(d.castBarOffsetY, 0), 0, 20))
    cb.texture = Bar(d.castBarTexture)
    cb.bgColor = Col(d.castBgColor)
    cb.bgAlpha = H.Alpha(d.castBgAlpha)
    cb.colors.interruptible = Col(d.castBar)
    cb.colors.notInterruptible = Col(d.castBarUninterruptible)
    cb.colors.kicked = Col(d.interruptedFlashColor)
    cb.colors.kickOnCD = Col(d.interruptReady)
    cb.colors.important = Col(d.castBarImportant)
    cb.kickTint = d.interruptReadyColorEnabled ~= false
    cb.importantColor = d.importantCastColorEnabled == true
    cb.importantGlow = d.importantCastGlow ~= false
    cb.importantGlowColor = Col(d.importantCastGlowColor)
    cb.shield = d.castBarShieldEnabled ~= false
    cb.holdTime = d.interruptedFlashEnabled == false and 0.3 or 1.0
    cb.icon.show = d.showCastIcon ~= false
    cb.icon.side = d.castIconOnRight and "RIGHT" or "LEFT"
    cb.icon.large = d.castIconFullSize == true
    local ns = d.castNameSide
    cb.name.show = ns ~= "none"
    cb.name.position = INSIDE[ns] or "LEFT"
    cb.name.size = U.Round(H.Clamp(H.Num(d.castNameSize, 10), 6, 24))
    local nc = Col(d.castNameColor)
    if nc and not (nc[1] > 0.99 and nc[2] > 0.99 and nc[3] > 0.99) then cb.name.color, cb.name.customColor = "custom", nc end
    cb.timer.show = d.showCastTimer ~= false
    cb.timer.position = INSIDE[d.castTimerSide] or "RIGHT"
    cb.timer.size = U.Round(H.Clamp(H.Num(d.castTimerSize, 10), 6, 24))
    local tc = Col(d.castTimerColor)
    if tc and not (tc[1] > 0.99 and tc[2] > 0.99 and tc[3] > 0.99) then cb.timer.color, cb.timer.customColor = "custom", tc end
    local ts = d.castTargetSide
    cb.combineTarget = d.castCombineNameTarget == true
    cb.target.show = ts ~= "none"
    cb.target.position = INSIDE[ts] or "RIGHT"
    cb.target.size = U.Round(H.Clamp(H.Num(d.castTargetSize, 10), 6, 24))
    if d.castTargetClassColor == false then
        cb.target.color, cb.target.customColor = "custom", Col(d.castTargetColor) or { 1, 1, 1 }
    else
        cb.target.color = "class"
    end
    ctx:Mapped(MOD, "castbar (size, texture, colors, icon, texts, shield, important glow)", "nameplates.castbar")
    cb.kickTick = { enabled = d.kickTickEnabled ~= false, color = Col(d.kickTickColor) or { 1, 1, 1 }, width = 2 }
    cb.inFront = d.castOverlayEnabled == true
    cb.castScale = H.Clamp(H.Num(d.castScale, 100) / 100, 1, 1.5)
    ctx:Mapped(MOD, "kickTickEnabled / kickTickColor / castOverlayEnabled / castScale / castCombineNameTarget", "nameplates.castbar")
    if d.interruptMidCastEnabled then ctx:Unmapped(MOD, "interruptMidCastEnabled", "interrupt marker is a line only in GravityUI") end
end

-------------------------------------------------------------------------------
-- Colors / threat
-------------------------------------------------------------------------------
-- per-class strings "id:r,g,b;!id:r,g,b/id+id:r,g,b": single spells before
-- the "/", combinations after it; "!" marks a switched-off row
local function ConvertDebuffColors(d, c, ctx)
    local entries, skipped, combos = {}, 0, 0
    for key, v in pairs(d) do
        local class = type(key) == "string" and key:match("^debuffColors(%u+)$")
        if class and type(v) == "string" and v ~= "" then
            local singles, rest = v:match("^([^/]*)/?(.*)$")
            for part in (singles or ""):gmatch("[^;]+") do
                local off, id, r, g, b = part:match("^%s*(!?)(%d+):([%d%.]+),([%d%.]+),([%d%.]+)")
                if id and off == "" then
                    entries[#entries + 1] = { spell = tonumber(id), class = class,
                        color = { H.Clamp(r, 0, 1), H.Clamp(g, 0, 1), H.Clamp(b, 0, 1) } }
                else
                    skipped = skipped + 1
                end
            end
            for _ in (rest or ""):gmatch("[^;]+") do combos = combos + 1 end
        end
    end
    table.sort(entries, function(a, b) if a.class ~= b.class then return a.class < b.class end return a.spell < b.spell end)
    c.byDebuff = { enabled = d.debuffColorsEnabled == true and #entries > 0, onlyMine = d.debuffColorsPlayerOnly ~= false, entries = entries }
    if #entries > 0 then ctx:Mapped(MOD, ("debuffColors<CLASS> (%d spells)"):format(#entries), "nameplates.colors.byDebuff") end
    if skipped > 0 then ctx:Unmapped(MOD, ("debuffColors (%d switched-off rows)"):format(skipped), "only active rows are converted") end
    if combos > 0 then ctx:Unmapped(MOD, ("debuffColors (%d spell combinations)"):format(combos), "combinations are not supported in GravityUI") end
    if d.debuffColorsMode and d.debuffColorsMode ~= "nameplate" then
        ctx:Unmapped(MOD, "debuffColorsMode=" .. tostring(d.debuffColorsMode), "GravityUI tints the health bar")
    end
end

local function ConvertColors(d, out, ctx, raw)
    local c = { tapped = {}, mobTypes = {}, target = {}, focus = {}, quest = {}, execute = {} }
    out.colors = c
    c.ownReaction = true
    c.hostile = Col(d.enemyInCombat)
    c.neutral = Col(d.neutral)
    -- the source has no own friendly / unfriendly colors: take the shared ones
    if GUI.Colors then
        c.friendly = { GUI.Colors:Get("reaction", "friendly") }
        c.unfriendly = { GUI.Colors:Get("reaction", "unfriendly") }
        if not c.friendly[1] then c.friendly = nil end
        if not c.unfriendly[1] then c.unfriendly = nil end
    end
    c.tapped.own, c.tapped.color = true, Col(d.tapped)
    c.mobTypes.caster = Col(d.caster)
    c.mobTypes.miniboss = Col(d.miniboss)
    c.mobTypes.boss = Col(d.boss)
    c.focus.enabled, c.focus.color = d.focusColorEnabled ~= false, Col(d.focus)
    c.target.enabled, c.target.color = d.targetColorEnabled == true, Col(d.target)
    c.quest.enabled, c.quest.color = d.questMobColorEnabled == true, Col(d.questMobColor)
    c.execute.enabled = d.lowHpGlow == true
    c.darkenOOC = d.darkenEnemiesOOC ~= false
    ctx:Mapped(MOD, "enemy / mob type / focus / target / quest colors", "nameplates.colors")
    -- non-elite trash: always active in the source, unset = the enemy color
    c.trash = { enabled = type(raw) == "table" and type(raw.miniEnemy) == "table" or false,
                color = Col(d.miniEnemy) or Col(d.enemyInCombat), dungeonOnly = d.miniColoringMPlusOnly == true }
    ctx:Mapped(MOD, "miniEnemy / miniColoringMPlusOnly", "nameplates.colors.trash")
    if d.castingEnemyColors then ctx:Unmapped(MOD, "castingEnemyColors", "no casting-enemy health colors in GravityUI") end
    ConvertDebuffColors(d, c, ctx)

    local t = { tank = {}, dps = {} }
    out.threat = t
    local mode = d.threatColorMode
    t.enabled = mode ~= "never" and d.threatColorHealth ~= false
    t.where = (mode == "always" and "group") or (mode == "alwaysSolo" and "always") or "instances"
    t.tank.aggro = Col(d.tankHasAggro)
    t.tank.aggroEnabled = (d.tankHasAggroEnabled or d.classicTankAggro) and true or false
    t.tank.losing = Col(d.tankLosingAggro)
    t.tank.noAggro = Col(d.tankNoAggro)
    t.tank.offTank = Col(d.offTankAggro)
    t.tank.offTankEnabled = d.offTankAggroEnabled ~= false
    t.dps.aggro = Col(d.dpsHasAggro)
    t.dps.near = Col(d.dpsNearAggro)
    t.dps.safe = Col(d.dpsNoAggro)
    t.dps.safeEnabled = d.dpsNoAggroEnabled == true
    ctx:Mapped(MOD, "threat mode / tank / dps colors", "nameplates.threat")
    if d.threatColorBorder or d.threatColorName then
        ctx:Unmapped(MOD, "threatColorBorder / threatColorName", "threat colors only on the health bar in GravityUI")
    end
end

-------------------------------------------------------------------------------
-- Highlights / alpha / scale
-------------------------------------------------------------------------------
-- overlay texture keys: "none", "sm:<statusbar>", or a built-in key
local function Overlay(tex, color, alpha, ctx, key)
    local o = { enabled = false, texture = "", color = Col(color) or { 1, 1, 1 }, alpha = H.Clamp(H.Alpha(H.Num(alpha, 1)) or 1, 0.05, 1) }
    if type(tex) ~= "string" or tex == "none" or tex == "" then return o end
    o.enabled = true
    if tex:find("^sm:") then
        o.texture = H.Statusbar(tex)
    elseif tex:lower():find("stripe") then
        o.texture = "stripes"
    else
        ctx:Unmapped(MOD, key .. "=" .. tex, "built-in texture shown as a flat color overlay")
    end
    return o
end

local function ConvertHighlights(d, out, ctx)
    local hl = { target = {}, focus = {}, mouseover = {} }
    out.highlight = hl
    local tg = hl.target
    -- unset effect toggles follow the old single style value
    local style = d.targetGlowStyle
    local glow, border = d.targetGlowEllesmereUI, d.targetGlowBorderColor
    if glow == nil then glow = style == "ellesmereui" or style == "vibrant" end
    if border == nil then border = style == "vibrant" end
    tg.scale = H.Clamp(H.Num(d.targetScale, 100) / 100, 0.8, 1.6)
    tg.glow = glow and true or false
    tg.glowColor = Col(d.targetGlowColor)
    tg.glowAlpha = H.Clamp(H.Num(d.targetGlowAlpha, 1), 0.1, 1)
    tg.border = (border or d.targetGlowBorderSize) and true or false
    tg.borderColor = Col(d.targetBorderColor)
    if d.targetGlowBorderSize and H.Num(d.targetBorderSizeValue) then
        tg.borderSize = U.Round(H.Clamp(d.targetBorderSizeValue, 1, 4))
    end
    tg.arrows = d.showTargetArrows == true
    tg.arrowColor = d.targetArrowClassColor and { U.ClassColor(select(2, UnitClass("player"))) } or Col(d.targetArrowColor)
    tg.arrowSize = U.Round(H.Clamp(14 * H.Num(d.targetArrowScale, 1), 8, 32))
    -- the bar wash: highlight effect; texture overlays are their own effect
    if d.targetGlowHighlight then
        tg.wash, tg.washColor, tg.washAlpha = true, Col(d.targetHighlightColor), H.Clamp(H.Num(d.targetHighlightAlpha, 0.2), 0.02, 0.5)
    else
        tg.wash = false
    end
    tg.overlay = Overlay(d.targetOverlayTexture, d.targetOverlayColor, d.targetOverlayAlpha, ctx, "targetOverlayTexture")
    local mo = hl.mouseover
    mo.enabled = d.hoverGlowHighlight ~= false or (d.hoverOverlayTexture and d.hoverOverlayTexture ~= "none") or false
    mo.color = Col(d.hoverColor)
    mo.alpha = H.Clamp(H.Num(d.hoverAlpha, 0.3), 0.02, 0.5)
    local hov = Overlay(d.hoverOverlayTexture, nil, nil, ctx, "hoverOverlayTexture")
    mo.texture = hov.enabled and hov.texture or ""
    ctx:Mapped(MOD, "target / mouseover effects, target scale, overlay textures", "nameplates.highlight")
    hl.focus.overlay = Overlay(d.focusOverlayTexture, d.focusOverlayColor, d.focusOverlayAlpha, ctx, "focusOverlayTexture")

    local a = {}
    out.alpha = a
    a.nonTarget = H.Clamp(H.Num(d.nonTargetAlpha, 100) / 100, 0.1, 1)
    a.keepFocus = d.nonTargetKeepFocus ~= false
    a.casting = d.nonTargetCastFull == true
    a.ooc = H.Clamp(H.Alpha(H.Num(d.outOfCombatAlpha, 100)) or 1, 0.1, 1)
    local mode = d.outOfRangeMode
    a.range = { enabled = mode == "auto" or mode == "custom", alpha = H.Clamp(H.Alpha(H.Num(d.outOfRangeAlpha, 50)) or 0.5, 0.1, 1), spell = 0 }
    ctx:Mapped(MOD, "nonTargetAlpha / nonTargetKeepFocus / nonTargetCastFull / outOfCombatAlpha / outOfRange*", "nameplates.alpha")
    if mode == "custom" then ctx:Unmapped(MOD, "outOfRangeCustomRange", "range comes from a spell in GravityUI (class default)") end
end

-------------------------------------------------------------------------------
-- Plate types
-------------------------------------------------------------------------------
local function ConvertTypes(d, out, ctx, raw)
    out.types = { enemyNPC = {}, enemyPlayer = {}, friendlyNPC = {}, friendlyPlayer = {} }
    local width = U.Round(H.Clamp(150 + H.Num(d.healthBarWidth, 6), 40, 300))
    local height = U.Round(H.Clamp(H.Num(d.healthBarHeight, 17), 2, 40))
    for _, t in ipairs({ "enemyNPC", "enemyPlayer" }) do
        local tdb = out.types[t]
        tdb.width, tdb.height = width, height
        if t == "enemyNPC" then
            ConvertTexts(d, tdb, ctx)
        else
            -- same source texts: copy instead of converting (and reporting) twice
            local npc = out.types.enemyNPC
            for _, k in ipairs({ "name", "health", "healthFormat", "healthDecimals", "level" }) do
                tdb[k] = U.DeepCopy(npc[k])
            end
        end
        if t == "enemyNPC" then
            tdb.minorScale = H.Clamp(H.Num(d.minorEnemyScale, 100) / 100, 0.4, 1.2)
            tdb.mobColors = true
            tdb.threat = true
        else
            tdb.healthColor = d.enemyPlayerEnemyColor and "reaction" or "class"
        end
    end
    ctx:Mapped(MOD, "healthBarWidth (+150) / healthBarHeight", "nameplates.types.enemy*.width|height")

    local fp = out.types.friendlyPlayer
    fp.show = d.showFriendlyPlayers ~= false
    fp.nameOnly = d.friendlyNameOnly ~= false
    fp.width = U.Round(H.Clamp(H.Num(d.friendlyHealthBarWidth, 150), 40, 300))
    fp.height = U.Round(H.Clamp(H.Num(d.friendlyHealthBarHeight, 17), 2, 40))
    if d.classColorFriendly == false then
        fp.healthColor, fp.customColor = "custom", Col(d.friendlyBarColor)
    else
        fp.healthColor = "class"
    end
    fp.name = { size = U.Round(H.Clamp(H.Num(fp.nameOnly and d.friendlyNameSize or d.friendlyNameTextSize, 12), 6, 24)) }
    local fn = out.types.friendlyNPC
    fn.name = { size = U.Round(H.Clamp(H.Num(d.friendlyNPCNameSize, 13), 6, 24)) }
    -- own NPC bar color only when the user picked one (else reaction colors)
    if type(raw) == "table" and type(raw.friendlyNPCColor) == "table" then
        fn.healthColor, fn.customColor = "custom", Col(d.friendlyNPCColor)
    end
    ctx:Mapped(MOD, "friendly players / NPCs (style, size, colors, name size)", "nameplates.types.friendly*")
end

-------------------------------------------------------------------------------
-- Look, click area, CVars
-------------------------------------------------------------------------------
local function ConvertLook(d, out, ctx)
    out.texture = Bar(d.healthBarTexture)
    out.bgColor = Col(d.bgColor)
    out.bgAlpha = H.Alpha(d.bgAlpha)
    out.smooth = d.smoothHealthBars == true
    local custom = d.customBorderEnabled == true
    local border = {}
    out.border = border
    if custom then
        border.size = U.Round(H.Clamp(H.Num(d.customBorderSize, 1), 0, 4))
        border.color = Col(d.customBorderColor)
        local bt = d.customBorderTexture
        if type(bt) == "string" and bt:find("^sm:") then
            border.style, border.texture = "texture", H.Media(bt)
            border.edgeSize = U.Round(H.Clamp(8 * H.Num(d.customBorderSize, 1), 4, 32))
        elseif bt and bt ~= "solid" then
            ctx:Unmapped(MOD, "customBorderTexture=" .. tostring(bt), "plain pixel border in GravityUI")
        end
    else
        border.size = d.showBorder == false and 0 or U.Round(H.Clamp(H.Num(d.borderSize, 1), 0, 4))
        border.color = Col(d.borderColor)
    end
    local ab = { show = true }
    out.absorbs = ab
    ab.color = Col(d.absorbColor)
    ab.alpha = H.Clamp((H.Num(d.absorbAlpha, 80)) / 100, 0.05, 1)
    ctx:Mapped(MOD, "health texture / background / border / absorbs / smooth", "nameplates")
    if H.Num(d.cornerRadius, 0) > 0 then ctx:Unmapped(MOD, "cornerRadius", "square plates in GravityUI") end

    out.click = {}
    local cw = 150 + H.Num(d.healthBarWidth, 6)
    out.click.width = U.Round(H.Clamp(cw * H.Num(d.hitboxScaleX, 100) / 100, 20, 400))
    out.click.height = U.Round(H.Clamp((H.Num(d.healthBarHeight, 17) + 8) * H.Num(d.hitboxScaleY, 100) / 100, 8, 100))
    out.click.friendlyClickThrough = d.friendlyClickThrough == true
    ctx:Mapped(MOD, "hitboxScaleX / hitboxScaleY / friendlyClickThrough", "nameplates.click")

    out.cvars = {}
    out.cvars.stackEnemy = d.stackingEnabled ~= false
    out.cvars.stackFriendly = d.stackingFriendly == true
    out.cvars.overlapV = H.Clamp(1.1 * H.Num(d.stackSpacingScale, 100) / 100, 0.3, 2.5)
    out.cvars.friendlyNPCs = d.showFriendlyNPCs and "show" or "keep"
    if d.hideEnemyPlatesOOC then out.cvars.enemyVisibility = "combat" end
    if d.showEnemyPets ~= nil then out.cvars.enemyMinions = d.showEnemyPets and "show" or "hide" end
    ctx:Mapped(MOD, "stacking / spacing / plate visibility", "nameplates.cvars")

    -- class resource on the target plate
    out.classPower = {
        enabled = d.showClassPower == true,
        position = d.classPowerPos == "top" and "TOP" or "BOTTOM",
        offset = U.Round(H.Clamp(H.Num(d.classPowerYOffset, 1), -20, 30)),
        spacing = U.Round(H.Clamp(H.Num(d.classPowerGap, 2), 0, 8)),
        height = U.Round(H.Clamp(4 * H.Num(d.classPowerScale, 1), 2, 16)),
    }
    ctx:Mapped(MOD, "showClassPower / classPowerPos / classPowerYOffset / classPowerGap / classPowerScale", "nameplates.classPower")
    if d.showClassPower and d.classPowerClassColors == false then
        ctx:Unmapped(MOD, "classPowerCustomColor", "class resource colors come from Global Settings > Colors")
    end
end

GUI:RegisterMigrator(MOD, {
    label = "Nameplates",
    order = 50,
    available = function() return GUI.defaults.profile.nameplates ~= nil end,
    replacesAddons = { SRC_ADDON },
    fromEUI = function(eui, out, ctx)
        local raw = eui:Module(SRC_ADDON)
        if type(raw) ~= "table" then return end
        local d = Source(raw)
        local np = H.Section(out, MOD)
        ConvertLook(d, np, ctx)
        ConvertTypes(d, np, ctx, raw)
        ConvertAuras(d, np, ctx)
        ConvertCastbar(d, np, ctx)
        ConvertColors(d, np, ctx, raw)
        ConvertHighlights(d, np, ctx)
    end,
})
