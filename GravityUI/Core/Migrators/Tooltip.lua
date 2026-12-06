-------------------------------------------------------------------------------
-- GravityUI - Migration: Tooltip
--
--   v1 profile  uiimprovements.tooltip -> modules.Tooltip + profile.tooltip
--               (every option of v1's Styling > Tooltip tab; v1 stored no
--               tooltip position: with "Anchor to Cursor" off v1 used the
--               game's HUD tooltip corner, which is read live and becomes
--               the position of the Edit Mode element "Tooltip")
--   legacy_eui  account-wide tooltip keys of the external suite (read only).
--               Its reskin, anchor and extras only count while its reskin was
--               on; the ID / max stack / health strip switches are
--               independent of it. v1 forced that reskin off while its own
--               tooltip module was on, so both never owned the tooltip at the
--               same time; v1 values win (merge rule).
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H

local MOD = "tooltip"
local MOVER = "Tooltip"

-- v1 defaults (core/defaults.lua, uiimprovements.tooltip)
local V1_DEF = {
    enabled = true, fontSize = 12, hideHealthBar = false, bgAlpha = 0.6, useThemeColor = false, showIDs = false,
    bgColor = { 0, 0, 0, 1 }, customStyle = true, anchorToCursor = false, combatKey = "SHIFT", classColorName = true,
    borderColor = { 0, 0, 0, 1 }, idColor = { 0.7, 0.7, 0.7, 1 }, hideInCombat = false,
    visibility = { items = "SHOW", abilities = "SHOW", npcs = "SHOW", customTrackers = "SHOW", frames = "SHOW", cdm = "SHOW" },
    useThemeColorID = true, showGuildInfo = true, guildColor = { 0.2, 0.9, 0.2, 1 }, showFaction = true,
    showColoredLevel = true, showSpecAndClass = true, showMount = true, showServer = true,
    useClassColorHealth = true, healthBarTexture = "Gravity Normal",
    showSpellID = true, showAuraID = true, showNPCID = true, showIconID = true, showTextureID = false,
}
local KNOWN = {}
for k in pairs(V1_DEF) do KNOWN[k] = true end

local CONTEXTS = { "npcs", "abilities", "items", "frames", "cdm" }
local VIS_OK = { SHOW = true, HIDE = true, SHIFT = true, CTRL = true, ALT = true }
local KEY_OK = { NONE = true, SHIFT = true, CTRL = true, ALT = true }
local EUI_KEY = { none = "NONE", shift = "SHIFT", control = "CTRL", alt = "ALT" }

local function Font(size, outline) return { font = "", outline = outline or "global", size = size } end

local function Bool(v, fallback)
    if v == nil then return fallback end
    return v and true or false
end

local function Color4(c, fallback)
    local col = H.Color(c, true) or fallback
    if col then col[4] = col[4] or 1 end
    return col
end

-------------------------------------------------------------------------------
-- Positions
-------------------------------------------------------------------------------
-- the game's HUD tooltip corner (Blizzard Edit Mode), corner anchors only
local function BlizzardCorner(ctx)
    local c = rawget(_G, "GameTooltipDefaultContainer")
    if type(c) ~= "table" or type(c.GetPoint) ~= "function" then return nil end
    local ok, point, rel, relPoint, x, y = pcall(c.GetPoint, c, 1)
    if not ok or type(point) ~= "string" or point ~= relPoint then return nil end
    if rel ~= nil and rel ~= rawget(_G, "UIParent") then return nil end
    if not ((point:find("^TOP") or point:find("^BOTTOM")) and (point:find("LEFT$") or point:find("RIGHT$"))) then return nil end
    local ui = rawget(_G, "UIParent")
    local cur = ui and ui.GetScale and ui:GetScale() or 1
    if type(cur) ~= "number" or cur <= 0 then cur = 1 end
    local tgt = ctx.targetScale or 1
    return {
        point = point, rel = "UIParent", relPoint = point, auto = false,
        x = ctx:Snap(H.Num(x, 0) * cur / tgt), y = ctx:Snap(H.Num(y, 0) * cur / tgt),
    }
end

-- their fixed anchor box (center offsets + size): our element's corner goes
-- onto the box corner facing away from the screen center
local function EUICorner(eui, ctx, growth)
    local L = type(eui.layout) == "table" and eui.layout.EUI_TooltipAnchor or nil
    local P = type(eui.profile) == "table" and eui.profile.tooltipFixedPos or nil
    local cx, cy
    if type(L) == "table" and (L.point or "CENTER") == "CENTER" and (L.relPoint or "CENTER") == "CENTER"
        and H.Num(L.x) and H.Num(L.y) then
        cx, cy = H.Num(L.x), H.Num(L.y)
    elseif type(P) == "table" and H.Num(P.centerX) and H.Num(P.centerY) then
        cx, cy = H.Num(P.centerX), H.Num(P.centerY)
    else
        return nil
    end
    local w = type(L) == "table" and H.Num(L.w, 280) or 280
    local h = type(L) == "table" and H.Num(L.h, 165) or 165
    local hz = cx > 0 and "RIGHT" or "LEFT"
    local vt = cy > 0 and "TOP" or "BOTTOM"
    if growth == "UP" then vt = "BOTTOM" elseif growth == "DOWN" then vt = "TOP" end
    local x = cx + (hz == "RIGHT" and w / 2 or -w / 2)
    local y = cy + (vt == "TOP" and h / 2 or -h / 2)
    return ctx:Pos("eui", vt .. hz, "UIParent", "CENTER", x, y)
end

-------------------------------------------------------------------------------
-- v1
-------------------------------------------------------------------------------
local function FromV1(v1, prof, ctx)
    local ui = type(v1.uiimprovements) == "table" and v1.uiimprovements or nil
    local raw = ui and type(ui.tooltip) == "table" and ui.tooltip or nil
    local a = H.V1(raw, V1_DEF)
    local mods = H.Section(prof, "modules")
    local src = raw and "uiimprovements.tooltip" or "uiimprovements.tooltip (v1 defaults)"

    if a.enabled == false then
        if mods.Tooltip == nil then mods.Tooltip = false end
        ctx:Mapped(MOD, src .. ".enabled = false", "modules.Tooltip = " .. tostring(mods.Tooltip))
        return
    end
    mods.Tooltip = true
    ctx:Mapped(MOD, src .. ".enabled", "modules.Tooltip")
    local out = H.Section(prof, MOD)

    -- anchor
    if a.anchorToCursor then
        out.anchor, out.cursorAnchor, out.cursorX, out.cursorY = "CURSOR", "ANCHOR_CURSOR_RIGHT", 0, 0
        ctx:Mapped(MOD, "anchorToCursor", "anchor = CURSOR (follows the cursor now; v1 placed it once)")
    else
        out.anchor = "MOVER"
        local movers = type(prof.movers) == "table" and prof.movers or nil
        if movers and movers[MOVER] then
            ctx:Mapped(MOD, "anchorToCursor = false", "anchor = MOVER (position of the other source kept)")
        else
            local pos = BlizzardCorner(ctx)
            if pos then
                ctx:SetMover(prof, MOVER, pos)
                ctx:Mapped(MOD, "anchorToCursor = false",
                    ("anchor = MOVER at the game's HUD tooltip corner (%s %.0f, %.0f)"):format(pos.point, pos.x, pos.y))
            else
                ctx:Mapped(MOD, "anchorToCursor = false", "anchor = MOVER (default = the game's default tooltip corner)")
            end
        end
    end

    -- visibility
    out.combat = a.hideInCombat and "HIDE" or "SHOW"
    out.combatKey = KEY_OK[a.combatKey] and a.combatKey or "SHIFT"
    out.visibility = {}
    local vis = type(a.visibility) == "table" and a.visibility or {}
    for _, k in ipairs(CONTEXTS) do out.visibility[k] = VIS_OK[vis[k]] and vis[k] or "SHOW" end
    ctx:Mapped(MOD, "hideInCombat / combatKey / visibility.*", "combat / combatKey / visibility.*")
    ctx:Unmapped(MOD, "visibility.customTrackers", "never read by v1 (no such context, no option)")

    -- names / player info (v1 always showed titles and AFK / DND tags)
    out.classColorName = a.classColorName ~= false
    out.npcNameColor = a.classColorName ~= false      -- v1 tied the NPC reaction color to the same switch
    out.showTitles, out.showAFK = true, true
    out.showGuildInfo = a.showGuildInfo ~= false
    out.showGuildRank = a.showGuildInfo ~= false      -- v1: "Guild Name & Rank" in one switch
    out.guildColor = Color4(a.guildColor, { 0.2, 0.9, 0.2, 1 })
    out.showFaction = a.showFaction ~= false
    out.showColoredLevel = a.showColoredLevel ~= false
    out.showSpecAndClass = a.showSpecAndClass ~= false
    out.showMount = a.showMount ~= false
    out.showServer = a.showServer ~= false
    ctx:Mapped(MOD, "classColorName / showGuildInfo / guildColor / showFaction / showColoredLevel / showSpecAndClass / showMount / showServer",
        "same keys (+ npcNameColor, showGuildRank)")

    -- health bar (v1: 4 px, flush below the tooltip)
    out.hideHealthBar = a.hideHealthBar == true
    out.useClassColorHealth = a.useClassColorHealth ~= false
    out.healthBarTexture = H.Statusbar(a.healthBarTexture)
    out.healthBarHeight, out.healthBarPos, out.healthBarGap = 4, "BOTTOM", 0
    ctx:Mapped(MOD, "hideHealthBar / useClassColorHealth / healthBarTexture",
        "same keys (texture \"" .. tostring(a.healthBarTexture) .. "\" -> \"" .. out.healthBarTexture .. "\")")

    -- IDs
    out.showSpellID = a.showSpellID ~= false
    out.showAuraID = a.showAuraID ~= false
    out.showNPCID = a.showNPCID ~= false
    out.showItemID = a.showIDs == true
    out.showIconID = a.showIconID ~= false
    out.showTextureID = a.showTextureID == true
    out.useThemeColorID = a.useThemeColorID ~= false
    out.idColor = Color4(a.idColor, { 0.7, 0.7, 0.7, 1 })
    ctx:Mapped(MOD, "showSpellID / showAuraID / showNPCID / showIDs / showIconID / showTextureID / useThemeColorID / idColor",
        "showSpellID / showAuraID / showNPCID / showItemID / showIconID / showTextureID / useThemeColorID / idColor")

    -- style (v1 sized the fonts only with its custom style, keeping the
    -- game's font face and flags: no outline)
    out.customStyle = a.customStyle ~= false
    out.fontOverride = out.customStyle
    local size = H.Clamp(a.fontSize, 6, 32) or 12
    out.fonts = { header = Font(size + 1, ""), text = Font(size, "") }
    out.bgAlpha = H.Clamp(a.bgAlpha, 0, 1) or 0.6
    local bg = Color4(a.bgColor, { 0, 0, 0, 1 })
    bg[4] = 1
    out.bgColor = bg
    out.useThemeColor = a.useThemeColor == true
    out.borderColor = Color4(a.borderColor, { 0, 0, 0, 1 })
    out.borderSize = 1
    ctx:Mapped(MOD, "customStyle / fontSize / bgAlpha / bgColor / useThemeColor / borderColor",
        ("customStyle / fonts (title %d, text %d) / bgAlpha / bgColor / useThemeColor / borderColor"):format(size + 1, size))

    if raw then
        for k in pairs(raw) do
            if not KNOWN[k] then ctx:Unmapped(MOD, "uiimprovements.tooltip." .. tostring(k), "not used by v1's tooltip module") end
        end
    end
end

-------------------------------------------------------------------------------
-- legacy_eui (account-wide keys)
-------------------------------------------------------------------------------
local EUI_EXTRAS = {   -- their key, v2 key, their default
    { "tooltipPlayerTitles", "showTitles", false },
    { "tooltipItemLevel", "showItemLevel", true },
    { "tooltipMythicScore", "showMythicScore", true },
    { "tooltipShowMount", "showMount", false },
    { "tooltipShowGuildRank", "showGuildRank", false },
    { "tooltipShowTarget", "showTarget", false },
    { "tooltipLevelColor", "showColoredLevel", false },
    { "tooltipClassLineColor", "showSpecAndClass", false },
    { "tooltipFactionColor", "showFaction", false },
    { "tooltipGuildmateColor", "guildmateHighlight", false },
    { "tooltipCompactLevel", "compactLevel", false },
    { "tooltipAFKTag", "showAFK", false },
}
local EUI_CURSOR = {
    bottomright = "ANCHOR_CURSOR_RIGHT", topright = "ANCHOR_CURSOR_RIGHT", right = "ANCHOR_CURSOR_RIGHT",
    bottomleft = "ANCHOR_CURSOR_LEFT", topleft = "ANCHOR_CURSOR_LEFT", left = "ANCHOR_CURSOR_LEFT",
    top = "ANCHOR_CURSOR", bottom = "ANCHOR_CURSOR", center = "ANCHOR_CURSOR",
}
local EUI_GROWTH = { default = "AUTO", up = "UP", down = "DOWN" }

local function FromEUI(eui, prof, ctx)
    local root = type(eui.root) == "table" and eui.root or nil
    if not root then return end
    local out = H.Section(prof, MOD)

    -- independent of their reskin
    if root.showSpellID ~= nil then
        out.showSpellID = Bool(root.showSpellID)
        out.showAuraID = out.showSpellID
        ctx:Mapped(MOD, "legacy_eui showSpellID", "showSpellID / showAuraID")
    end
    if root.showIconID ~= nil then out.showIconID = Bool(root.showIconID) ctx:Mapped(MOD, "legacy_eui showIconID", "showIconID") end
    if root.showItemID ~= nil then out.showItemID = Bool(root.showItemID) ctx:Mapped(MOD, "legacy_eui showItemID", "showItemID") end
    if EUI_KEY[root.spellIDModifier] then
        out.idModifier = EUI_KEY[root.spellIDModifier]
        ctx:Mapped(MOD, "legacy_eui spellIDModifier", "idModifier")
    end
    if root.showItemMaxStacks ~= nil then
        out.showMaxStack = Bool(root.showItemMaxStacks)
        ctx:Mapped(MOD, "legacy_eui showItemMaxStacks", "showMaxStack")
    end
    if root.tooltipHideHealthStrip ~= nil then
        out.hideHealthBar = root.tooltipHideHealthStrip ~= false
        ctx:Mapped(MOD, "legacy_eui tooltipHideHealthStrip", "hideHealthBar")
    end
    if EUI_KEY[root.itemStackModifier] and EUI_KEY[root.itemStackModifier] ~= "NONE" then
        ctx:Unmapped(MOD, "legacy_eui itemStackModifier", "the max stack line has no own key in GravityUI")
    end

    if root.customTooltips == false then
        ctx:Unmapped(MOD, "legacy_eui customTooltips = false", "their tooltip reskin was off: look, anchor and extras were not active")
        return
    end
    H.Section(prof, "modules").Tooltip = true
    out.customStyle = true
    ctx:Mapped(MOD, "legacy_eui customTooltips", "modules.Tooltip + customStyle")

    -- look
    local alpha = H.Alpha(root.tooltipBgOpacity)
    if alpha then out.bgAlpha = alpha end
    local bg = H.Color(root.tooltipBgColor)
    if bg then out.bgColor = { bg[1], bg[2], bg[3], 1 } end
    local bsize = H.Clamp(root.tooltipBorderSize, 0, 4)
    if bsize then out.borderSize = math.floor(bsize + 0.5) end
    local scale = H.Clamp(root.tooltipFontScale, 0.5, 2)
    if scale then out.fonts = { header = Font(math.floor(13 * scale + 0.5)), text = Font(math.floor(12 * scale + 0.5)) } end
    ctx:Mapped(MOD, "legacy_eui tooltipBgOpacity / tooltipBgColor / tooltipBorderSize / tooltipFontScale",
        "bgAlpha / bgColor / borderSize / fonts")
    if root.tooltipBorderTexture and root.tooltipBorderTexture ~= "solid" then
        ctx:Unmapped(MOD, "legacy_eui tooltipBorderTexture", "textured borders: GravityUI draws a flat pixel border")
    end
    if root.tooltipRoundedCorners ~= nil then
        ctx:Unmapped(MOD, "legacy_eui tooltipRoundedCorners", "GravityUI tooltips have square corners")
    end

    -- anchor
    local growth = EUI_GROWTH[root.tooltipGrowthDirection] or "AUTO"
    out.growth = growth
    if root.tooltipAnchorCursor then
        out.anchor = "CURSOR"
        out.cursorAnchor = EUI_CURSOR[root.tooltipCursorPosition or "top"] or "ANCHOR_CURSOR"
        out.cursorX = H.Clamp(root.tooltipCursorOffsetX, -100, 100) or 0
        out.cursorY = H.Clamp(root.tooltipCursorOffsetY, -100, 100) or 0
        ctx:Mapped(MOD, "legacy_eui tooltipAnchorCursor / tooltipCursorPosition / offsets", "anchor = CURSOR / cursorAnchor / cursorX / cursorY")
    else
        out.anchor = "MOVER"
        local pos = EUICorner(eui, ctx, growth)
        if pos then
            ctx:SetMover(prof, MOVER, pos)
            ctx:Mapped(MOD, "legacy_eui EUI_TooltipAnchor / tooltipFixedPos", "movers.Tooltip (" .. pos.point .. ")")
        end
    end

    -- visibility
    local mode = root.tooltipShowMode or "always"
    local key = EUI_KEY[root.tooltipShowModifier] or "NONE"
    if mode == "outOfCombat" then
        out.combat, out.combatKey = "HIDE", key
    elseif mode == "outOfBossCombat" then
        out.combat, out.combatKey = "BOSS", key
    elseif mode == "never" then
        out.visibility = {}
        for _, k in ipairs(CONTEXTS) do out.visibility[k] = key ~= "NONE" and key or "HIDE" end
    else
        out.combat = "SHOW"
    end
    ctx:Mapped(MOD, "legacy_eui tooltipShowMode / tooltipShowModifier", "combat / combatKey / visibility")

    -- health strip look
    if root.tooltipHealthStripTexture then
        out.healthBarTexture = H.Statusbar(root.tooltipHealthStripTexture)
        ctx:Mapped(MOD, "legacy_eui tooltipHealthStripTexture", "healthBarTexture")
    end
    local hh = H.Clamp(root.tooltipHealthStripHeight, 1, 20)
    if hh then out.healthBarHeight = math.floor(hh + 0.5) end

    -- content extras (unset = their default)
    for _, e in ipairs(EUI_EXTRAS) do
        local v = root[e[1]]
        if v == nil then v = e[3] end
        out[e[2]] = v and true or false
    end
    ctx:Mapped(MOD, "legacy_eui tooltip extras (titles, item level, M+, mount, rank, target, level / class / faction color, guildmates, compact, AFK)",
        "showTitles / showItemLevel / showMythicScore / showMount / showGuildRank / showTarget / showColoredLevel / showSpecAndClass / showFaction / guildmateHighlight / compactLevel / showAFK")

    if root.tooltipShowBuffs then
        ctx:Unmapped(MOD, "legacy_eui tooltipShowBuffs", "no aura icons on GravityUI tooltips (other players' auras are often hidden from addons)")
    end
    if root.bagTooltipCounts then
        ctx:Unmapped(MOD, "legacy_eui bagTooltipCounts", "item counts need a bag module")
    end
end

GUI:RegisterMigrator(MOD, {
    label = "Tooltip",
    order = 64,
    fromEUI = FromEUI,
    fromV1 = FromV1,
    replacesAddons = {},
    available = function() return GUI.modules and GUI.modules.Tooltip ~= nil end,
})
