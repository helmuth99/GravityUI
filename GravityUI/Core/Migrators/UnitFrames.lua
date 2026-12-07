-------------------------------------------------------------------------------
-- GravityUI - Migration: Unit Frames
--
-- v1 had no unit frames: everything comes from the external suite
-- ("legacy_eui"), except v1's free-floating "Stance Text", which becomes an
-- element of the Player frame (see StanceFromV1), and v1's "Focus Castbar
-- Sound" (see FocusSoundFromV1). The suite's saved data only
-- holds values that differ from its
-- defaults, so the defaults that matter for the conversion are listed below
-- (numbers only).
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

local UNITS = { "player", "target", "focus", "pet", "targettarget" }

-- source defaults per unit (missing keys = these values)
local DEF = {
    player = { frameWidth = 181, healthHeight = 46, powerHeight = 6, powerPosition = "below",
               leftTextContent = "name", rightTextContent = "both", centerTextContent = "none",
               showPortrait = true, portraitStyle = "attached", portraitSide = "left",
               showBuffs = false, buffAnchor = "topleft", maxBuffs = 4, buffSize = 22,
               debuffAnchor = "none", maxDebuffs = 10, debuffSize = 22,
               showPlayerCastbar = false, playerCastbarWidth = 181, playerCastbarHeight = 14,
               raidMarkerEnabled = false, leaderIndicatorEnabled = true, combatIndicatorStyle = "class",
               pos = { x = -317, y = -193.5 } },
    target = { frameWidth = 181, healthHeight = 46, powerHeight = 6, powerPosition = "below",
               leftTextContent = "name", rightTextContent = "both", centerTextContent = "none",
               showPortrait = true, portraitStyle = "attached", portraitSide = "right",
               showBuffs = true, buffAnchor = "topleft", maxBuffs = 4, buffSize = 22,
               debuffAnchor = "bottomleft", maxDebuffs = 20, debuffSize = 22, onlyPlayerDebuffs = false,
               showCastbar = true, castbarWidth = 181, castbarHeight = 14,
               raidMarkerEnabled = false, leaderIndicatorEnabled = true,
               pos = { x = 317, y = -201 } },
    focus = { frameWidth = 160, healthHeight = 34, powerHeight = 6, powerPosition = "below",
              leftTextContent = "name", rightTextContent = "perhp", centerTextContent = "none",
              showPortrait = true, portraitStyle = "attached", portraitSide = "right",
              showBuffs = false, buffAnchor = "topleft", maxBuffs = 4, buffSize = 22,
              debuffAnchor = "bottomleft", maxDebuffs = 10, debuffSize = 22, onlyPlayerDebuffs = true,
              showCastbar = true, castbarWidth = 160, castbarHeight = 14,
              raidMarkerEnabled = false,
              pos = { x = 0, y = -285 } },
    pet = { frameWidth = 101, healthHeight = 25, powerHeight = 6, powerPosition = "none",
            leftTextContent = "name", rightTextContent = "none", centerTextContent = "none",
            showPortrait = false, showBuffs = false, debuffAnchor = "none",
            showCastbar = false, castbarWidth = 120, castbarHeight = 12,
            pos = { x = -300, y = -260 } },
    targettarget = { frameWidth = 101, healthHeight = 25, powerHeight = 6, powerPosition = "none",
                     leftTextContent = "name", rightTextContent = "none", centerTextContent = "none",
                     showPortrait = false, showBuffs = false, debuffAnchor = "none",
                     pos = { x = 383, y = -152.5 } },
}
local MINI = { pet = true, targettarget = true }

local TEXT = {
    none = "none", name = "name", level = "level", levelname = "namelevel", namelevel = "namelevel",
    both = "hpperc", bothdash = "hpperc", perhpnum = "perchp", perhpnumdash = "perchp",
    curhpshort = "hp", healthshort = "hp", curhp = "hp", curmaxhp = "hpmax", missinghp = "deficit",
    perhp = "perc", perhpnosign = "perc", perpp = "powerperc", curpp = "power", curmaxpp = "powermax",
    curhp_curpp = "hp", perhp_perpp = "perc",
}
local POWERTEXT = { perpp = "powerperc", curpp = "power", curmaxpp = "powermax", both = "power", smart = "powerperc" }

local function Unit(src, unit)
    local d = U.DeepCopy(type(src[unit]) == "table" and src[unit] or {})
    U.MergeDefaults(d, DEF[unit])
    return d
end

local function TextColor(d, slot)
    if d[slot .. "TextClassColor"] then return "class" end
    local r, g, b = H.Num(d[slot .. "TextColorR"]), H.Num(d[slot .. "TextColorG"]), H.Num(d[slot .. "TextColorB"])
    if r and g and b and not (r > 0.99 and g > 0.99 and b > 0.99) then return "custom", { r, g, b } end
    return "white"
end

local function ConvertTexts(d, udb, ctx, unit)
    udb.texts = {}
    local base = { left = { "LEFT", 5 }, right = { "RIGHT", -5 }, center = { "CENTER", 0 } }
    for slot, info in pairs(base) do
        local content = d[slot .. "TextContent"] or "none"
        local mapped = TEXT[content]
        if not mapped then
            ctx:Unmapped("unitframes", unit .. "." .. slot .. "TextContent=" .. tostring(content), "no matching text preset")
            mapped = "none"
        end
        local color, custom = TextColor(d, slot)
        local t = {
            content = mapped,
            size = U.Round(H.Num(d[slot .. "TextSize"], H.Num(d.textSize, 12))),
            x = info[2] + H.Num(d[slot .. "TextX"], 0),
            y = H.Num(d[slot .. "TextY"], 0),
            color = color,
        }
        if custom then t.customColor = custom end
        udb.texts[slot] = t
    end
    -- power text: position + content
    local where = d.powerPercentText or "none"
    if where == "none" or d.powerPosition == "none" then
        udb.powerText = { content = "none" }
    else
        local px = H.Num(d.powerPercentX, 0)
        local x = (where == "left" and 2 + px) or (where == "right" and -2 + px) or px
        if where ~= "center" and x == 0 then x = (where == "left") and 1 or -1 end
        local color, custom = "white", nil
        if d.powerPercentTextPowerColor then color = "power"
        elseif H.Color(d.powerTextColor) then color, custom = "custom", H.Color(d.powerTextColor) end
        udb.powerText = { content = POWERTEXT[d.powerTextFormat or "perpp"] or "powerperc",
                          size = U.Round(H.Num(d.powerPercentSize, 9)), x = x, y = H.Num(d.powerPercentY, 0),
                          color = color, customColor = custom }
    end
end

local AURA_ANCHOR = { topleft = { "TOP", "RIGHT" }, topright = { "TOP", "LEFT" },
                      bottomleft = { "BOTTOM", "RIGHT" }, bottomright = { "BOTTOM", "LEFT" },
                      left = { "TOP", "LEFT" }, right = { "TOP", "RIGHT" } }

local function ConvertAuras(d, udb, kind, ctx, unit)
    local anchorKey = d[kind .. "Anchor"] or "none"
    local enabled = anchorKey ~= "none"
    if kind == "buff" and d.showBuffs == false then enabled = false end
    local a = { enabled = enabled }
    local an = AURA_ANCHOR[anchorKey]
    if an then
        a.anchor = an[1]
        local growth = d[kind .. "Growth"]
        a.growth = (growth == "left" and "LEFT") or (growth == "right" and "RIGHT") or an[2]
    end
    a.size = U.Round(H.Num(d[kind .. "Size"], 22))
    a.max = H.Num(d["max" .. (kind == "buff" and "Buffs" or "Debuffs")], 8)
    a.spacing = 1
    a.y = H.Num(d[kind .. "OffsetY"], 0) + ((a.anchor == "BOTTOM") and 5 or -5)
    a.x = H.Num(d[kind .. "OffsetX"], 0)
    a.duration = d[kind .. "ShowCooldownText"] ~= false
    if d[kind .. "CooldownTextSize"] then a.durationSize = U.Round(H.Num(d[kind .. "CooldownTextSize"], 10)) end
    if kind == "debuff" then a.onlyPlayer = d.onlyPlayerDebuffs and true or false end
    udb[kind .. "s"] = a
    local perRow = H.Num(d[kind .. "MaxPerRow"])
    if enabled and perRow and perRow < a.max then
        ctx:Unmapped("unitframes", unit .. "." .. kind .. "MaxPerRow", "no per-row limit in GravityUI (wraps at the frame width)")
    end
end

local function ConvertCastbar(d, udb, unit, ctx)
    local cb = {}
    if unit == "player" then
        cb.enabled = d.showPlayerCastbar and true or false
        cb.width = U.Round(H.Num(d.playerCastbarWidth, 181))
        cb.height = U.Round(H.Num(d.playerCastbarHeight, 14))
        cb.icon = d.showPlayerCastIcon ~= false
    else
        cb.enabled = d.showCastbar and true or false
        cb.width = U.Round(H.Num(d.castbarWidth, d.frameWidth))
        cb.height = U.Round(H.Num(d.castbarHeight, 14))
        cb.icon = d.showCastIcon ~= false
    end
    if cb.width <= 0 then cb.width = U.Round(H.Num(d.frameWidth, 180)) end
    local fill = H.Color(d.castbarFillColor)
    if d.castbarClassColored then cb.colorMode = "class"
    elseif fill then cb.colorMode, cb.color = "custom", fill end
    local locked = H.Color(d.castbarUninterruptibleColor)
    if locked then cb.lockedColor = locked end
    cb.texture = H.Statusbar(d.castBarTexture ~= "inherit" and d.castBarTexture or d.healthBarTexture)
    cb.name = { size = U.Round(H.Num(d.castSpellNameSize, 11)) }
    cb.time = { size = U.Round(H.Num(d.castDurationSize, 10)) }
    udb.castbar = cb
    if d.showCastTarget then ctx:Unmapped("unitframes", unit .. ".showCastTarget", "no cast target text in GravityUI") end
end

local function ConvertUnit(src, unit, uf, ctx)
    local d = Unit(src, unit)
    local udb = {}
    udb.enabled = not (type(src.enabledFrames) == "table" and src.enabledFrames[unit] == false)
    local powerOn = d.powerPosition ~= "none"
    local powerH = powerOn and U.Round(H.Num(d.powerHeight, 6)) or 0
    udb.width = U.Round(H.Num(d.frameWidth, 180))
    udb.height = U.Round(H.Num(d.healthHeight, 30) + powerH)
    udb.power = { enabled = powerOn, height = math.max(1, powerH > 0 and powerH or U.Round(H.Num(d.powerHeight, 6))),
                  position = (d.powerPosition == "above" or d.powerPosition == "detached_top") and "TOP" or "BOTTOM",
                  reverse = d.powerReverseFill and true or false,
                  opacity = H.Alpha(d.powerBarOpacity) or 1 }
    if d.powerPosition == "detached_top" or d.powerPosition == "detached_bottom" then
        ctx:Unmapped("unitframes", unit .. ".powerPosition=" .. d.powerPosition, "detached power bars become attached")
    end
    udb.healthReverse = d.healthReverseFill and true or false
    udb.border = { size = U.Round(H.Num(d.borderSize, 1)), color = "custom",
                   customColor = H.Color(d.borderColor) or { 0, 0, 0 }, classification = false }
    -- mini frames take the hover highlight of their look donor (focus > target > player)
    local look = d
    if MINI[unit] then
        local ef = type(src.enabledFrames) == "table" and src.enabledFrames or {}
        look = (ef.focus ~= false and src.focus) or (ef.target ~= false and src.target) or src.player or {}
        if type(look) ~= "table" then look = {} end
    end
    udb.hover = { enabled = look.highlightEnabled ~= false }
    ConvertTexts(d, udb, ctx, unit)

    -- portrait
    local portrait = d.showPortrait ~= false and d.portraitStyle ~= "none"
    udb.portrait = { mode = portrait and ((d.portraitMode == "3d") and "3d" or "2d") or "none",
                     side = (d.portraitSide == "right") and "RIGHT" or "LEFT" }

    -- indicators
    if MINI[unit] then
        udb.raidMarker = { enabled = false }
    else
        local align = d.raidMarkerAlign or "right"
        udb.raidMarker = { enabled = d.raidMarkerEnabled and true or false, size = U.Round(H.Num(d.raidMarkerSize, 28)),
                           point = (align == "left" and "TOPLEFT") or (align == "center" and "TOP") or "TOPRIGHT",
                           x = H.Num(d.raidMarkerX, 0), y = H.Num(d.raidMarkerY, 0) }
    end
    if unit == "player" or unit == "target" then
        local size = U.Round(H.Num(d.leaderIndicatorSize, 16))
        local rawPos = d.leaderIndicatorPosition
        local pos = (type(rawPos) == "string" and rawPos or "topleft"):upper()
        if not ({ TOPLEFT = 1, TOPRIGHT = 1, BOTTOMLEFT = 1, BOTTOMRIGHT = 1 })[pos] then pos = "TOPLEFT" end
        local sx = pos:find("LEFT") and 1 or -1
        local sy = pos:find("TOP") and -1 or 1
        udb.leader = { enabled = d.leaderIndicatorEnabled ~= false, size = size, point = pos,
                       x = H.Num(d.leaderIndicatorX, 0) + sx * size / 2, y = H.Num(d.leaderIndicatorY, 0) + sy * size / 2 }
    else
        udb.leader = { enabled = false }
    end
    if unit == "player" then
        local style = d.combatIndicatorStyle or "class"
        udb.combat = { enabled = style ~= "none", style = "blizzard", size = U.Round(H.Num(d.combatIndicatorSize, 22)),
                       point = "CENTER", x = H.Num(d.combatIndicatorX, 0), y = H.Num(d.combatIndicatorY, 0) }
        udb.classPower = { enabled = (d.showClassPowerBar and d.classPowerStyle ~= "none") and true or false }
    end

    ConvertAuras(d, udb, "debuff", ctx, unit)
    ConvertAuras(d, udb, "buff", ctx, unit)
    if unit ~= "targettarget" then ConvertCastbar(d, udb, unit, ctx) end
    uf.units[unit] = udb
    ctx:Mapped("unitframes", unit .. " (size, power, texts, portrait, indicators, auras, castbar)", "unitframes.units." .. unit)
    return d
end

-- module-wide values (health colors, absorbs)
local function ConvertShared(src, eui, out, ctx)
    local uf = out.unitframes
    local p = src.player or {}
    local dark = src.darkTheme
    local dm = eui.profile.darkMode
    if dark then
        uf.healthColorMode = "darkgrey"
        if type(dm) == "table" then
            if dm.fillR then uf.darkHealthColor = { dm.fillR, dm.fillG or dm.fillR, dm.fillB or dm.fillR } end
            -- background is drawn with its alpha over black: color * alpha is
            -- the visible color (same rule as the Party & Raid migrator)
            local ba = H.Clamp(H.Num(dm.bgA, 1), 0, 1) or 1
            if dm.bgR then
                local r = H.Num(dm.bgR, 0)
                uf.missingHealthColor = { r * ba, H.Num(dm.bgG, r) * ba, H.Num(dm.bgB, r) * ba }
            end
            local a = H.Num(dm.fillA)
            if a and a < 1 then
                for _, unit in ipairs(UNITS) do
                    if uf.units[unit] then uf.units[unit].healthOpacity = a end
                end
            end
        end
        ctx:Mapped("unitframes", "darkTheme + darkMode", "unitframes.healthColorMode = darkgrey (+ colors, opacity)")
    else
        local c = H.Color(p.customFillColor)
        if p.healthClassColored == false and c then
            uf.healthColorMode, uf.customHealthColor = "custom", c
        else
            uf.healthColorMode = "class"
        end
        ctx:Mapped("unitframes", "healthClassColored / customFillColor", "unitframes.healthColorMode")
    end
    -- absorbs: shared schema (Core\Absorbs.lua); missing keys are filled on load
    local absorbStyle = p.showPlayerAbsorb
    local ab = type(uf.absorbs) == "table" and uf.absorbs or {}
    ab.shield = type(ab.shield) == "table" and ab.shield or {}
    ab.healAbsorb = type(ab.healAbsorb) == "table" and ab.healAbsorb or {}
    if absorbStyle ~= nil then ab.shield.enabled = absorbStyle ~= "none" end
    ab.shield.color = H.Color(p.absorbColor) or ab.shield.color
    ab.shield.alpha = H.Alpha(p.absorbOpacity) or (absorbStyle and absorbStyle ~= "none" and 0.8) or ab.shield.alpha
    ab.healAbsorb.color = H.Color(p.healAbsorbColor) or H.Color(p.healAbsorbBarColor) or ab.healAbsorb.color
    if next(ab.shield) == nil then ab.shield = nil end
    if next(ab.healAbsorb) == nil then ab.healAbsorb = nil end
    uf.absorbs = next(ab) ~= nil and ab or nil
    -- the health texture becomes the theme statusbar only when nothing else set one
    local tex = H.Statusbar(p.healthBarTexture)
    if tex ~= "" then
        local theme = H.Section(out, "theme")
        theme.statusbar = theme.statusbar or tex
    end
    if src.dispelOverlay and src.dispelOverlay ~= "none" then
        ctx:Unmapped("unitframes", "dispelOverlay", "no dispel overlay in GravityUI")
    end
    if type(src.boss) == "table" then ctx:Unmapped("unitframes", "boss frames", "GravityUI has no boss frames yet") end
    if type(src.playerAuraBars) == "table" then
        ctx:Unmapped("unitframes", "playerAuraBars", "own buff/debuff bars - GravityUI styles Blizzard's buff frames (Buffs & Debuffs)")
    end
end

-- frame + castbar positions
local function ConvertPositions(src, eui, out, ctx)
    local L = M.Layout.For(ctx, eui)
    local positions = type(src.positions) == "table" and src.positions or {}
    for _, unit in ipairs(UNITS) do
        local udb = out.unitframes.units[unit]
        local saved = type(positions[unit]) == "table" and positions[unit] or {}
        local pos = { point = saved.point or "CENTER", relPoint = saved.relPoint or "CENTER",
                      x = saved.x or DEF[unit].pos.x, y = saved.y or DEF[unit].pos.y }
        L:Add(unit, udb.width, udb.height, pos, "UF_" .. unit)
    end
    for _, unit in ipairs(UNITS) do
        local udb = out.unitframes.units[unit]
        if udb.castbar then
            local id = unit .. "Castbar"
            L:Add(id, udb.castbar.width, udb.castbar.height, type(positions[id]) == "table" and positions[id] or nil,
                udb.castbar.enabled and ("Castbar_" .. unit) or nil)
        end
    end
    for _, unit in ipairs(UNITS) do
        local pos, how = L:ToMover(unit)
        if pos then
            ctx:SetMover(out, "UF_" .. unit, pos)
            ctx:Mapped("unitframes", "position " .. unit, "movers.UF_" .. unit .. " (" .. how .. ")")
        else
            ctx:Unmapped("unitframes", "position " .. unit, "could not be resolved")
        end
    end
    for _, unit in ipairs(UNITS) do
        local udb = out.unitframes.units[unit]
        local id = unit .. "Castbar"
        if udb.castbar and (L:Anchor(id) or type(positions[id]) == "table") then
            local pos, how = L:ToMover(id, { matchWidth = true })
            if pos then
                ctx:SetMover(out, "Castbar_" .. unit, pos)
                ctx:Mapped("unitframes", "position " .. id, "movers.Castbar_" .. unit .. " (" .. how .. ")")
            end
        elseif udb.castbar and udb.castbar.enabled then
            ctx:Unmapped("unitframes", "position " .. id, "no anchor saved - GravityUI default position")
        end
    end
    return L
end

-------------------------------------------------------------------------------
-- v1: "Stance Text" (screenindicators.stanceText). v1 placed it freely on the
-- screen, so it becomes a detached Player frame element with its own mover.
-- The table only exists once the v1 options page was opened; missing keys
-- are the v1 defaults below.
-------------------------------------------------------------------------------
local V1_STANCE = {
    enabled = false, fontSize = 18, fontOutline = "OUTLINE", colorMode = "class", customColor = { 1, 1, 1, 1 },
    bracketStyle = "brackets", onlyInCombat = false, hideInCasterForm = true,
    point = "CENTER", relativePoint = "CENTER", x = 0, y = -180, strata = "HIGH",
}
local STANCE_OUTLINE = { OUTLINE = "OUTLINE", THICKOUTLINE = "THICKOUTLINE", NONE = "" }
local STANCE_COLOR = { class = "class", theme = "accent", custom = "custom" }
local STANCE_BRACKETS = { brackets = true, none = true, hyphens = true, arrows = true, colon = true }
local STRATAS = { BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true, DIALOG = true, FULLSCREEN = true,
                  FULLSCREEN_DIALOG = true, TOOLTIP = true }
local POINTS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
                 BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }

local function StanceFromV1(v1, out, ctx)
    local si = type(v1.screenindicators) == "table" and v1.screenindicators or nil
    if not si or type(si.stanceText) ~= "table" then return end
    local s = H.V1(si.stanceText, V1_STANCE)
    local uf = H.Section(out, "unitframes")
    uf.units = uf.units or {}
    local player = type(uf.units.player) == "table" and uf.units.player or {}
    uf.units.player = player

    local strata = STRATAS[s.strata] and s.strata or "HIGH"
    if strata == "FULLSCREEN" or strata == "FULLSCREEN_DIALOG" then strata = "DIALOG" end
    player.stanceText = {
        enabled = s.enabled and true or false,
        onlyCombat = s.onlyInCombat and true or false,
        hideNormal = s.hideInCasterForm ~= false,
        bracketStyle = STANCE_BRACKETS[s.bracketStyle] and s.bracketStyle or "brackets",
        upper = true, shortNames = true,          -- v1 always showed short upper-case names
        colorMode = STANCE_COLOR[s.colorMode] or "class",
        customColor = H.Color(s.customColor) or { 1, 1, 1 },
        size = U.Round(H.Clamp(s.fontSize, 6, 48) or 18),
        outline = STANCE_OUTLINE[s.fontOutline] or "OUTLINE",
        detached = true,
        strata = strata,
    }
    local point = POINTS[s.point] and s.point or "CENTER"
    local relPoint = POINTS[s.relativePoint] and s.relativePoint or point
    ctx:SetMover(out, "UF_StanceText", ctx:Pos("v1", point, "UIParent", relPoint, H.Num(s.x, 0), H.Num(s.y, -180)))
    ctx:Mapped("unitframes", "screenindicators.stanceText (enabled, combat, caster form, font size / outline, brackets, colors, strata, position)",
        "unitframes.units.player.stanceText (detached) + movers.UF_StanceText")
    if s.enabled and player.enabled == false then
        ctx:Unmapped("unitframes", "screenindicators.stanceText", "part of the Player frame in GravityUI - shows once the Player frame is enabled")
    end
end

-------------------------------------------------------------------------------
-- v1 "Focus Castbar Sound" (Features > Stuff, uiimprovements.focusCastSound
-- { enabled, soundFile, soundChannel }) -> unitframes.focusSound. v1 played
-- on every focus cast / channel start (no interruptible filter) and was off
-- by default, so a profile without the table keeps it off as well (the v2
-- default would switch it on). v1 registered its own sounds without a prefix
-- ("Focus"), v2 registers the same files as "Gravity: Focus"; other
-- LibSharedMedia names are kept.
-------------------------------------------------------------------------------
local V1_FOCUS_SOUND = { enabled = false, soundFile = "Focus", soundChannel = "Master" }
local SOUND_CHANNELS = { Master = true, SFX = true, Dialog = true, Music = true, Ambience = true }
local OWN_SOUND_PREFIX = "Gravity: "

local function FocusSoundName(name)
    name = H.Media(name)
    if not name or name == "None" then return OWN_SOUND_PREFIX .. "Focus" end
    if name:find("^" .. OWN_SOUND_PREFIX) then return name end
    local own = OWN_SOUND_PREFIX .. name
    local LSM = GUI.LSM
    if not LSM or LSM:Fetch("sound", own, true) then return own end
    return name
end

local function FocusSoundFromV1(v1, out, ctx)
    local ui = type(v1.uiimprovements) == "table" and v1.uiimprovements or {}
    local raw = type(ui.focusCastSound) == "table" and ui.focusCastSound or nil
    local s = H.V1(raw, V1_FOCUS_SOUND)
    local uf = H.Section(out, "unitframes")
    uf.focusSound = {
        enabled = s.enabled == true,
        sound = FocusSoundName(s.soundFile),
        channel = SOUND_CHANNELS[s.soundChannel] and s.soundChannel or "Master",
        onlyInterruptible = false,
    }
    ctx:Mapped("unitframes", "uiimprovements.focusCastSound (enabled, soundFile, soundChannel)"
        .. (raw and "" or " (v1 defaults)"),
        "unitframes.focusSound (sound -> " .. uf.focusSound.sound .. ", every cast like v1)")
end

-------------------------------------------------------------------------------
-- v1 castbar ticks (general.castbarTicks = { <spell> = { tickWidth, tickHeight,
-- enabled } }) -> channel ticks of the player castbar. Runs after this
-- migrator's own fromEUI, so the external unit frames cannot replace it.
-- Full-height marks in v2: tickHeight is dropped.
-------------------------------------------------------------------------------
local function CastbarTicksFromV1(v1, out, ctx)
    local gen = type(v1.general) == "table" and v1.general or nil
    local src = gen and gen.castbarTicks
    if type(src) ~= "table" then return end
    local any, on, width = false, false, nil
    for _, e in pairs(src) do
        if type(e) == "table" then
            any = true
            if e.enabled ~= false then on = true end
            local w = H.Num(e.tickWidth)
            if w and (not width or w > width) then width = w end
        end
    end
    if not any then return end
    H.Set(out, "unitframes.units.player.castbar.ticks", on)
    if width then
        H.Set(out, "unitframes.units.player.castbar.tickWidth", U.Round(H.Clamp(width, 1, 4)))
    end
    ctx:Mapped("unitframes", "general.castbarTicks (per spell enabled / tickWidth)",
        "unitframes.units.player.castbar.ticks / tickWidth (tickHeight dropped: full-height marks)")
end

local function FromV1(v1, out, ctx)
    StanceFromV1(v1, out, ctx)
    FocusSoundFromV1(v1, out, ctx)
    CastbarTicksFromV1(v1, out, ctx)
end

GUI:RegisterMigrator("unitframes", {
    label = "Unit Frames",
    order = 10,
    available = function() return GUI.defaults.profile.unitframes ~= nil end,
    replacesAddons = { "EllesmereUIUnitFrames" },
    fromV1 = FromV1,
    fromEUI = function(eui, out, ctx)
        local src = eui:Module("EllesmereUIUnitFrames")
        if type(src) ~= "table" then return end
        local uf = H.Section(out, "unitframes")
        uf.units = uf.units or {}
        for _, unit in ipairs(UNITS) do ConvertUnit(src, unit, uf, ctx) end
        ConvertShared(src, eui, out, ctx)
        ConvertPositions(src, eui, out, ctx)
    end,
})
