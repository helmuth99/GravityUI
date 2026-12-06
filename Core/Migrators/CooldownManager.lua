-------------------------------------------------------------------------------
-- GravityUI - Migration: Cooldown Manager (icon groups, spell lists,
-- aura timer bars, mobility texts)
--
-- Ownership:
--   * icon groups, per-spec spell lists, group positions: legacy_eui only
--     (v1 had no cooldown icon groups of its own)
--   * aura timer bars (Blizzard's tracked bars): style from v1 when v1's
--     tracked-bar skin was on, else from legacy_eui; position from legacy_eui
--   * mobility cooldown texts: v1 only
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

local BUILTIN = { "cooldowns", "utility", "buffs" }
local BUILTIN_SET = { cooldowns = true, utility = true, buffs = true }
local ICON = { cooldowns = 42, utility = 36, buffs = 32 }
local DEFAULT_POS = { cooldowns = { x = 0, y = -275 }, utility = { x = 0, y = -320 }, buffs = { x = 0, y = -365 } }
local HEALTHSTONE = { [5512] = true, [224464] = true }

local VIS = { always = "always", in_combat = "combat", out_of_combat = "nocombat", never = "hidden" }
local TEXTPOINT = { topleft = "TOPLEFT", top = "TOP", topright = "TOPRIGHT", left = "LEFT", center = "CENTER",
                    right = "RIGHT", bottomleft = "BOTTOMLEFT", bottom = "BOTTOM", bottomright = "BOTTOMRIGHT" }

local function CDMModule() return GUI.modules and GUI.modules.CooldownManager end

local function IsRacial(id)
    local cdm = CDMModule()
    local list = cdm and cdm.RACIALS
    if type(list) ~= "table" then return false end
    for _, ids in pairs(list) do
        for _, rid in ipairs(ids) do if rid == id then return true end end
    end
    return false
end

local function IsHealthstone(id)
    local cdm = CDMModule()
    local p = cdm and cdm.PRESETS and cdm.PRESETS.healthstone
    if p and type(p.ids) == "table" then
        for _, i in ipairs(p.ids) do if i == id then return true end end
        return false
    end
    return HEALTHSTONE[id] or false
end

-- one stored number of the source's lists -> our typed entry (nil = skip)
local function Entry(n)
    n = tonumber(n)
    if not n or n == 0 then return nil end
    if n > 0 then
        if IsRacial(n) then return { t = "racial" } end
        return { t = "spell", id = n }
    end
    if n >= -19 then return { t = "slot", slot = -n } end
    if n > -1e9 then
        local id = -n
        if IsHealthstone(id) then return { t = "preset", key = "healthstone" } end
        return { t = "item", id = id }
    end
    return nil   -- placeholders, hosted buffs, cooldown-id claims
end

local function Text(show, size, point, x, y, color)
    local t = { show = show, size = U.Round(H.Num(size, 12)), point = point, x = H.Num(x, 0), y = H.Num(y, 0) }
    if color then t.color = color end
    return t
end

local function RGB(d, prefix, fallback)
    local r, g, b = d[prefix .. "R"], d[prefix .. "G"], d[prefix .. "B"]
    if r and g and b then return { r, g, b } end
    return fallback
end

-- one source bar -> our bar settings
local function ConvertBar(d, barType)
    local b = {}
    b.enabled = d.enabled ~= false
    b.iconSize = U.Round(H.Num(d.iconSize, ICON[barType] or 36))
    b.spacing = U.Round(H.Num(d.spacing, 2))
    b.rows = math.max(1, H.Num(d.numRows, 1))
    b.orientation = d.verticalOrientation and "VERTICAL" or "HORIZONTAL"
    local grow = d.growDirection or "CENTER"
    if b.orientation == "HORIZONTAL" and (grow == "UP" or grow == "DOWN") then grow = "CENTER" end
    if b.orientation == "VERTICAL" and (grow == "LEFT" or grow == "RIGHT") then grow = "CENTER" end
    b.grow = grow
    if d.rowGrowDirection then b.rowGrow = d.rowGrowDirection end
    b.maxIcons = H.Num(d.maxIcons, 0)
    b.zoom = H.Num(d.iconZoom, 0.08)
    b.border = { size = U.Round(H.Num(d.borderSize, 1)) }
    if d.borderClassColor then
        b.border.colorMode = "class"
    else
        b.border.colorMode, b.border.color = "custom", RGB(d, "border", { 0, 0, 0 })
    end
    local bg = RGB(d, "bg", { 0.08, 0.08, 0.08 })
    b.background = { show = true, color = { bg[1], bg[2], bg[3], H.Num(d.bgA, 0.6) } }
    if d.barBgEnabled ~= nil then
        local c = RGB(d, "barBg", { 0, 0, 0 })
        b.barBg = { show = d.barBgEnabled and true or false, color = { c[1], c[2], c[3], H.Num(d.barBgA, 0.5) } }
    end
    b.swipeAlpha = H.Num(d.swipeAlpha, 0.7)
    b.cooldownText = Text(d.showCooldownText ~= false, d.cooldownFontSize or 12,
        TEXTPOINT[d.cooldownTextPosition or "center"] or "CENTER", d.cooldownTextX, d.cooldownTextY, RGB(d, "cooldownText"))
    local showCount = (d.showCharges ~= false) or (d.showStackCount == true)
    b.countText = Text(showCount, d.stackCountSize or d.chargeFontSize or 11,
        TEXTPOINT[d.stackCountPosition or "bottomright"] or "BOTTOMRIGHT", d.stackCountX or -1, d.stackCountY or 2, RGB(d, "stackCount"))
    local right = d.keybindAlign == "right"
    local kc = RGB(d, "keybind", { 1, 1, 1 })
    b.keybind = Text(d.showKeybind and true or false, d.keybindSize or 10, right and "TOPRIGHT" or "TOPLEFT",
        (right and -1 or 1) * H.Num(d.keybindOffsetX, 2), d.keybindOffsetY or -2, kc)
    b.tooltip = d.showTooltip and true or false
    b.visibility = VIS[d.barVisibility or "always"] or "always"
    b.hideMounted = d.visHideMounted and true or false
    b.hideNoTarget = d.visHideNoTarget and true or false
    b.alpha = H.Clamp(H.Num(d.barOpacity, 1), 0, 1)
    b.fadeOOC = d.oocFadeEnabled and true or false
    b.oocAlpha = H.Num(d.oocFadeAlpha, 0.5)
    if d.anchorTo == "mouse" then
        b.cursor = { enabled = true, x = H.Num(d.anchorOffsetX, 18), y = H.Num(d.anchorOffsetY, -18) }
    end
    b.itemCount = d.showItemCount ~= false
    b.hideMissing = d.hideItemsIfMissing and true or false
    b.showPassive = d.showPassiveTrinkets and true or false
    return b
end

-- the source's growth / row direction -> our growth edge (see CDM:GrowPoint)
local function GrowPoint(b, barType)
    local v, h
    if b.orientation == "VERTICAL" then
        v = (b.grow == "DOWN" and "TOP") or (b.grow == "UP" and "BOTTOM") or ""
        h = (b.rowGrow == "LEFT") and "RIGHT" or "LEFT"
    else
        h = (b.grow == "RIGHT" and "LEFT") or (b.grow == "LEFT" and "RIGHT") or ""
        local rowGrow = b.rowGrow or ((barType == "buffs") and "UP" or "DOWN")
        v = (rowGrow == "UP") and "BOTTOM" or "TOP"
    end
    local p = v .. h
    return p == "" and "CENTER" or p
end

local function SpecProfiles(eui)
    local sa = eui.root.spellAssignments
    local p = type(sa) == "table" and type(sa.profiles) == "table" and sa.profiles[eui.name]
    return type(p) == "table" and type(p.specProfiles) == "table" and p.specProfiles or {}
end

local function CooldownInfoSpell(cdID)
    local CV = C_CooldownViewer
    if not (CV and CV.GetCooldownViewerCooldownInfo) then return nil end
    local ok, info = pcall(CV.GetCooldownViewerCooldownInfo, cdID)
    if not ok or type(info) ~= "table" then return nil end
    local okV, id = pcall(function() return info.overrideSpellID or info.spellID end)
    if okV and type(id) == "number" and id > 0 then return id end
    return nil
end

local function ConvertSpecs(eui, cdm, keyMap, ctx)
    local specs = {}
    local count = 0
    for specKey, sp in pairs(SpecProfiles(eui)) do
        local specID = tonumber(specKey)
        local barSpells = type(sp) == "table" and sp.barSpells
        if specID and type(barSpells) == "table" then
            local s = { bars = {}, hidden = { cd = {}, buff = {} }, barGlows = {} }
            local visible = {}
            for barKey, bs in pairs(barSpells) do
                local ours = keyMap[barKey]
                if ours and type(bs) == "table" then
                    local entries, seen = {}, {}
                    local function Push(e)
                        if not e then return end
                        local k = e.t .. ":" .. tostring(e.id or e.slot or e.key or "")
                        if seen[k] then return end
                        seen[k] = true
                        entries[#entries + 1] = e
                        if e.id then visible[e.id] = true end
                    end
                    local unresolved = 0
                    if ours == "buffs" and type(bs.buffDisplayOrder) == "table" then
                        local durations = type(bs.spellDurations) == "table" and bs.spellDurations or {}
                        for _, token in ipairs(bs.buffDisplayOrder) do
                            local kind, num = tostring(token):match("^(%a)(%d+)$")
                            num = tonumber(num)
                            if kind == "s" and num then
                                local dur = H.Num(durations[num] or durations[tostring(num)])
                                Push(dur and { t = "buff", id = num, dur = dur } or { t = "spell", id = num })
                            elseif kind == "c" and num then
                                local sid = CooldownInfoSpell(num)
                                if sid then Push({ t = "spell", id = sid }) else unresolved = unresolved + 1 end
                            end
                        end
                    elseif type(bs.assignedSpells) == "table" then
                        for _, n in ipairs(bs.assignedSpells) do Push(Entry(n)) end
                    end
                    if unresolved > 0 then
                        -- Blizzard's buff ids could not be read: keep following Blizzard's
                        -- list (own cast-timer buffs follow after it)
                        for i = #entries, 1, -1 do
                            if entries[i].t == "spell" then table.remove(entries, i) end
                        end
                    end
                    if #entries > 0 then
                        local bar = { entries = entries }
                        if BUILTIN_SET[ours] then
                            if ours == "buffs" then
                                if bs._buffDisplayOrderUserModified and unresolved == 0 then bar.sync = false end
                            elseif #entries > 1 then
                                bar.sync = false
                            end
                        end
                        s.bars[ours] = bar
                    end
                end
            end
            local ghost = barSpells.__ghost_cd
            if type(ghost) == "table" and type(ghost.assignedSpells) == "table" then
                for _, n in ipairs(ghost.assignedSpells) do
                    n = tonumber(n)
                    if n and n > 0 and not visible[n] then s.hidden.cd[n] = true end
                end
            end
            if next(s.bars) or next(s.hidden.cd) then
                specs[specID] = s
                count = count + 1
            end
            if type(sp.barGlows) == "table" and type(sp.barGlows.assignments) == "table" and next(sp.barGlows.assignments) then
                ctx:Unmapped("cooldownmanager", "spec " .. specKey .. " barGlows", "action highlight links need a Blizzard cooldown id lookup - set up again")
            end
        end
    end
    cdm.specs = specs
    ctx:Mapped("cooldownmanager", ("spell lists (%d specs)"):format(count), "cooldownmanager.specs[specID].bars / hidden")
end

-- one active-swipe color shared by every spell -> bar-level custom color
local function SharedSwipeColor(eui)
    local color
    for _, sp in pairs(SpecProfiles(eui)) do
        local list = type(sp) == "table" and sp.spellSettingsCD
        if type(list) == "table" then
            for _, st in pairs(list) do
                if type(st) == "table" and st.activeSwipeR then
                    local c = { st.activeSwipeR, st.activeSwipeG or 0, st.activeSwipeB or 0, st.activeSwipeA or 0.7 }
                    if not color then
                        color = c
                    elseif math.abs(color[1] - c[1]) + math.abs(color[2] - c[2]) + math.abs(color[3] - c[3]) > 0.01 then
                        return nil
                    end
                end
            end
        end
    end
    return color
end

-- icon count used to size a group for position conversion
local function IconCount(eui, srcKey, b)
    if b.maxIcons and b.maxIcons > 0 then return b.maxIcons end
    local best = 0
    for _, sp in pairs(SpecProfiles(eui)) do
        local bs = type(sp) == "table" and type(sp.barSpells) == "table" and sp.barSpells[srcKey]
        if type(bs) == "table" and type(bs.assignedSpells) == "table" then best = math.max(best, #bs.assignedSpells) end
    end
    return best > 0 and best or 6
end

local function ConvertTracking(eui, src, cdm, ctx)
    local presets = type(src.tbbStylePresets) == "table" and src.tbbStylePresets or {}
    local style
    for _, p in ipairs(presets) do
        if type(p) == "table" and p.name == src.tbbSelectedStylePreset then style = p.style end
    end
    style = style or (presets[1] and presets[1].style)
    local t = H.Section(cdm, "tracking")
    t.enabled = (type(src.cdmBars) == "table" and src.cdmBars.useBlizzardBuffBars) and true or t.enabled
    if type(style) ~= "table" then return nil end
    t.width = U.Round(H.Num(style.width, 270))
    t.height = U.Round(H.Num(style.height, 24))
    t.texture = H.Statusbar(style.texture)
    if style.fillColorMode == "class" then
        t.colorMode = "class"
    else
        t.colorMode, t.color = "custom", { H.Num(style.fillR, 0.2), H.Num(style.fillG, 0.6), H.Num(style.fillB, 1), H.Num(style.fillA, 1) }
    end
    t.bgMode, t.bgColor = "custom", { H.Num(style.bgR, 0), H.Num(style.bgG, 0), H.Num(style.bgB, 0), H.Num(style.bgA, 0.4) }
    t.border = { size = U.Round(H.Num(style.borderSize, 1)) }
    local iconSide = style.iconDisplay or "none"
    t.icon = { show = iconSide ~= "none", side = (iconSide == "right") and "RIGHT" or "LEFT" }
    t.spark = { show = style.showSpark ~= false }
    t.nameText = { show = style.showName ~= false, size = U.Round(H.Num(style.nameSize, 11)),
                   point = TEXTPOINT[style.namePosition or "left"] or "LEFT", x = H.Num(style.nameX, 0) + 4, y = H.Num(style.nameY, 0) }
    t.timeText = { show = style.showTimer ~= false, size = U.Round(H.Num(style.timerSize, 11)),
                   point = TEXTPOINT[style.timerPosition or "right"] or "RIGHT", x = H.Num(style.timerX, 0) - 4, y = H.Num(style.timerY, 0) }
    t.stackText = { size = U.Round(H.Num(style.stacksSize, 11)), point = TEXTPOINT[style.stacksPosition or "center"] or "CENTER",
                    x = H.Num(style.stacksX, 0), y = H.Num(style.stacksY, 0) }
    t.alpha = H.Clamp(H.Num(style.opacity, 1), 0, 1)
    t.showInactive = not (style.hideWhenInactive ~= false)
    -- group spacing / grow (per spec in the source; first one found)
    for _, sp in pairs(SpecProfiles(eui)) do
        local g = type(sp) == "table" and type(sp.trackedBuffBars) == "table" and sp.trackedBuffBars.groups
        g = type(g) == "table" and (g["1"] or g[1])
        if type(g) == "table" then
            if g.spacing then t.spacing = U.Round(H.Num(g.spacing, 2)) end
            if g.grow == "UP" or g.grow == "DOWN" then t.grow = g.grow end
            break
        end
    end
    ctx:Mapped("cooldownmanager", "tbbStylePresets (" .. tostring(src.tbbSelectedStylePreset) .. ")", "cooldownmanager.tracking")
    if style.gradientEnabled then ctx:Unmapped("cooldownmanager", "tracked bar gradient", "no gradients in GravityUI") end
    return t
end

local function FromEUI(eui, out, ctx)
    local src = eui:Module("EllesmereUICooldownManager")
    if type(src) ~= "table" then return end
    local cdm = H.Section(out, "cooldownmanager")
    cdm.bars, cdm.customOrder, cdm.nextCustomId = {}, {}, 1
    local keyMap, srcBars = {}, {}
    local list = type(src.cdmBars) == "table" and type(src.cdmBars.bars) == "table" and src.cdmBars.bars or {}
    for i, d in ipairs(list) do
        if type(d) == "table" then
            local key = d.key or BUILTIN[i]
            if not key then
                ctx:Unmapped("cooldownmanager", "bar #" .. i, "unknown bar")
            elseif key == "focuskick" then
                ctx:Unmapped("cooldownmanager", "focuskick", "no focus interrupt tracker in GravityUI")
            elseif d.isGhostBar or key == "__ghost_cd" then
                keyMap[key] = nil   -- hidden spells (handled per spec)
            elseif d.barType == "custom_buff" then
                ctx:Unmapped("cooldownmanager", key, "bars hosted by tracked bars are not supported")
            elseif BUILTIN_SET[key] then
                cdm.bars[key] = ConvertBar(d, key)
                keyMap[key] = key
                srcBars[key] = d
            elseif #cdm.customOrder < 12 then
                local barType = BUILTIN_SET[d.barType or ""] and d.barType or "cooldowns"
                local ours = "custom" .. cdm.nextCustomId
                cdm.nextCustomId = cdm.nextCustomId + 1
                local b = ConvertBar(d, barType)
                b.type = barType
                b.name = (type(d.name) == "string" and d.name ~= "") and d.name or ("Group " .. (#cdm.customOrder + 1))
                cdm.bars[ours] = b
                cdm.customOrder[#cdm.customOrder + 1] = ours
                keyMap[key] = ours
                srcBars[ours] = d
            else
                ctx:Unmapped("cooldownmanager", tostring(key), "more than 12 custom groups - not taken over")
            end
            if d.iconShape == "cropped" then
                ctx:Unmapped("cooldownmanager", tostring(key) .. ".iconShape=cropped", "GravityUI icons are square (size = width)")
            elseif d.iconShape and d.iconShape ~= "none" and d.iconShape ~= "square" then
                ctx:Unmapped("cooldownmanager", tostring(key) .. ".iconShape=" .. tostring(d.iconShape), "icon shapes are not supported")
            end
        end
    end
    -- built-ins the source never stored stay at their source defaults
    for _, key in ipairs(BUILTIN) do
        if not cdm.bars[key] then
            cdm.bars[key] = ConvertBar({}, key)
            keyMap[key] = key
            srcBars[key] = {}
        end
    end
    ctx:Mapped("cooldownmanager", "cdmBars.bars (layout, texts, visibility)", "cooldownmanager.bars")
    local swipe = SharedSwipeColor(eui)
    if swipe then
        for _, key in ipairs({ "cooldowns", "utility" }) do
            cdm.bars[key].activeSwipe = "custom"
            cdm.bars[key].activeColor = swipe
        end
        ctx:Mapped("cooldownmanager", "spellSettingsCD.activeSwipe*", "bars.cooldowns/utility.activeColor")
    end

    ConvertSpecs(eui, cdm, keyMap, ctx)
    local tracking = ConvertTracking(eui, src, cdm, ctx)

    -- positions (growth edge of screen-anchored groups, attachments kept)
    local L = M.Layout.For(ctx, eui)
    local positions = type(src.cdmBarPositions) == "table" and src.cdmBarPositions or {}
    local reverse = {}
    for srcKey, ours in pairs(keyMap) do reverse[ours] = srcKey end
    for ours, b in pairs(cdm.bars) do
        local srcKey = reverse[ours]
        local n = IconCount(eui, srcKey, b)
        local perLine = math.ceil(n / b.rows)
        local w = perLine * b.iconSize + (perLine - 1) * b.spacing
        local h = b.rows * b.iconSize + (b.rows - 1) * b.spacing
        if b.orientation == "VERTICAL" then w, h = h, w end
        local pos = positions[srcKey]
        if type(pos) ~= "table" then
            local dp = DEFAULT_POS[srcKey]
            pos = dp and { point = "CENTER", relPoint = "CENTER", x = dp.x, y = dp.y } or nil
        end
        L:Add("CDM_" .. srcKey, w, h, pos, "CDM_" .. ours)
    end
    if tracking then
        L:Add("TBB_1", tracking.width, tracking.height, nil, "CDM_TrackingBars")
    end
    for ours, b in pairs(cdm.bars) do
        local id = "CDM_" .. reverse[ours]
        local pos, how = L:ToMover(id, { point = GrowPoint(b, b.type or ours) })
        if pos then
            ctx:SetMover(out, "CDM_" .. ours, pos)
            ctx:Mapped("cooldownmanager", "position " .. id, "movers.CDM_" .. ours .. " (" .. how .. ")")
        else
            ctx:Unmapped("cooldownmanager", "position " .. id, "no saved position - GravityUI default")
        end
    end
    if tracking then
        if L:Anchor("TBB_1") then
            local pos, how = L:ToMover("TBB_1", { point = (tracking.grow == "UP") and "BOTTOM" or "TOP" })
            if pos then
                ctx:SetMover(out, "CDM_TrackingBars", pos)
                ctx:Mapped("cooldownmanager", "position TBB_1", "movers.CDM_TrackingBars (" .. how .. ")")
            end
        else
            ctx:Unmapped("cooldownmanager", "position TBB_1", "per-spec tracked bar positions - GravityUI default")
        end
    end
end

-------------------------------------------------------------------------------
-- v1: tracked bar skin + mobility texts
-------------------------------------------------------------------------------
local V1_TRACKED = {
    enabled = false, texture = "Gravity Normal", height = 18, fontSize = 12, font = "Gravity",
    useThemeBackground = true, backgroundColor = { 0, 0, 0, 0.5 }, useThemeColor = true,
    barColor = { 0, 0.57, 0.98, 1 }, iconSize = 16, iconBorderSize = 1, sparkColor = { 0.85, 0.85, 0.85, 1 },
    growDirection = "DOWN", spacing = 0,
}
local V1_MOVEMENT = { enabled = true, x = 0, y = 18, fontSize = 20,
                      freeMovementAlert = true, freeMovementSound = true, freeMovementSoundFile = "Notice" }
-- v1 keys its mobility overrides by the first id of a group
local MOVEMENT_GROUPS = { [444347] = { 444347, 444010 } }

local function FromV1(v1, out, ctx)
    local cdm = H.Section(out, "cooldownmanager")
    local ab = type(v1.actionbars) == "table" and v1.actionbars or {}
    local tb = H.V1(ab.cdmBuffbar, V1_TRACKED)
    if tb.enabled then
        local t = H.Section(cdm, "tracking")
        t.enabled = true
        t.height = U.Round(H.Num(tb.height, 18))
        t.spacing = math.max(0, U.Round(H.Num(tb.spacing, 0)))
        t.grow = (tb.growDirection == "UP") and "UP" or "DOWN"
        t.texture = H.Statusbar(tb.texture)
        if tb.useThemeColor then t.colorMode, t.color = "accent", nil
        else t.colorMode, t.color = "custom", H.Color(tb.barColor, true) end
        if tb.useThemeBackground then t.bgMode, t.bgColor = "theme", nil
        else t.bgMode, t.bgColor = "custom", H.Color(tb.backgroundColor, true) end
        t.spark = { show = true, color = H.Color(tb.sparkColor, true) }
        t.border = { size = U.Round(H.Num(tb.iconBorderSize, 1)) }
        t.icon = { show = true, side = "LEFT" }
        t.nameText = t.nameText or {}
        t.timeText = t.timeText or {}
        t.nameText.size = U.Round(H.Num(tb.fontSize, 12))
        t.timeText.size = U.Round(H.Num(tb.fontSize, 12))
        if (H.Num(ab.cdmBuffbar and ab.cdmBuffbar.spacing, 0) or 0) < 0 then
            ctx:Unmapped("cooldownmanager", "cdmBuffbar.spacing < 0", "negative spacing clamped to 0")
        end
        ctx:Mapped("cooldownmanager", "actionbars.cdmBuffbar", "cooldownmanager.tracking (style; position stays)")
    end

    if type(v1.cooldownText) == "table" then
        local c = H.V1(v1.cooldownText, V1_MOVEMENT)
        local mv = H.Section(cdm, "movement")
        mv.enabled = c.enabled and true or false
        mv.text = { size = U.Round(H.Num(c.fontSize, 20)) }
        if type(c.spellOverrides) == "table" then
            mv.off = {}
            for id, on in pairs(c.spellOverrides) do
                id = tonumber(id)
                if id then
                    for _, gid in ipairs(MOVEMENT_GROUPS[id] or { id }) do mv.off[gid] = not on end
                end
            end
            -- abilities v2 starts switched off unless the user chose otherwise
            local defaults = GUI.defaults.profile.cooldownmanager
            defaults = defaults and defaults.movement and defaults.movement.off or {}
            for id, v in pairs(defaults) do if mv.off[id] == nil then mv.off[id] = v end end
        end
        ctx:SetMover(out, "CDM_Movement", ctx:Pos("v1", "CENTER", "UIParent", "CENTER", H.Num(c.x, 0), H.Num(c.y, 18)))
        ctx:Mapped("cooldownmanager", "cooldownText (enabled, fontSize, spellOverrides, x/y)", "cooldownmanager.movement + movers.CDM_Movement")
        -- free movement alert: v1's default "Notice" was never a registered sound
        -- (v1 fell back to the raid warning) -> v2's default alert sound
        local snd = H.Media(c.freeMovementSoundFile)
        if not snd or snd == "Notice" then snd = "Gravity: Move" end
        mv.freeMove = {
            enabled = c.freeMovementAlert ~= false,
            sound = c.freeMovementSound ~= false,
            soundFile = snd,
        }
        ctx:Mapped("cooldownmanager", "cooldownText.freeMovementAlert/freeMovementSound/freeMovementSoundFile",
            "cooldownmanager.movement.freeMove (position: own mover CDM_FreeMovement)")
        ctx:Unmapped("cooldownmanager", "cooldownText.growDirection/useClassColor/onlyRaidDungeon",
            "no equivalent in GravityUI yet")
    end
    if v1.cdmCenterX ~= nil then ctx:Unmapped("cooldownmanager", "cdmCenterX", "compatibility switch for the external suite") end
    for _, k in ipairs({ "cdTracker", "defensiveTracker", "offensiveTracker", "personalAuras", "gravityAuras", "gravityAurasV2", "debuffMirror" }) do
        if v1[k] ~= nil then ctx:Unmapped("cooldownmanager", k, "removed in v1 already / no GravityUI equivalent") end
    end
end

GUI:RegisterMigrator("cooldownmanager", {
    label = "Cooldown Manager",
    order = 30,
    available = function() return GUI.defaults.profile.cooldownmanager ~= nil end,
    replacesAddons = { "EllesmereUICooldownManager" },
    fromEUI = FromEUI,
    fromV1 = FromV1,
})
