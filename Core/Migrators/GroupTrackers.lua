-------------------------------------------------------------------------------
-- GravityUI - Migration: Group Trackers
--
--   v1         : profile.screenindicators.healerMana / battleRes / bloodlust
--                (Indicators > "Mana/Lust/BR Tracker"). AceDB stores only
--                changed values, so the v1 defaults are merged in first.
--                Junk keys some v1 profiles carry inside these tables are
--                ignored (only known keys are read).
--   legacy_eui : battle res / bloodlust block of the suite's QoL data
--                (enabled, visibility, sizes, text colors, border) and the
--                healer mana list of its raid frames (formerly converted by
--                the Party & Raid migrator).
--
-- M.HealerManaFromPR(src, hm, opts) maps the former Party & Raid healer mana
-- settings onto ours; GroupTrackers.lua uses it to take over existing v2
-- profiles once (flag grouptrackers.adoptedPR).
--
-- Merge rule (Core/Migration.lua): legacy_eui runs first, v1 second; every
-- key v1 owned is written by v1 and wins.
-- Positions: v1 saved { point, relativePoint, x, y } on UIParent (v1 UI
-- units). The battle res / bloodlust icons keep their anchor point; the
-- healer mana list is pinned at the corner its rows grow from (v1 centered a
-- container that resized with the healer count; v2 keeps the first row in
-- place).
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H
local U = GUI.Utils

local R = "grouptrackers"

-- v1 defaults of every key read here (taken from the v1 source, core/defaults.lua)
local V1_HM = {
    enabled = false, onlyIfHealer = false, enableInRaid = false, enableInDungeon = true,
    maxHealers = 3, growDown = true, iconSize = 24, fontSize = 12, frameSpacing = 4, frameWidth = 160,
    highManaColor = { 0.4, 0.8, 1.0 }, strata = "MEDIUM", showOffline = true,
    position = { point = "CENTER", relativePoint = "CENTER", x = 0, y = 200 },
}
local V1_BR = {
    enabled = false, visibility = "MPLUS_AND_RAID", iconSize = 36, fontSize = 12, countFontSize = 11,
    timerColor = { 1, 0.82, 0, 1 }, countColor = { 1, 1, 1, 1 }, borderSize = 1, borderColor = { 0, 0, 0, 1 },
    strata = "MEDIUM", position = { point = "CENTER", relativePoint = "CENTER", x = -40, y = 140 },
}
local V1_BL = {
    enabled = false, visibility = "MPLUS_AND_RAID", iconSize = 36, fontSize = 12,
    timerColor = { 1, 0.2, 0.2, 1 }, borderSize = 1, borderColor = { 0, 0, 0, 1 },
    strata = "MEDIUM", position = { point = "CENTER", relativePoint = "CENTER", x = 40, y = 140 },
}
local KNOWN_HM = { "enabled", "onlyIfHealer", "enableInRaid", "enableInDungeon", "maxHealers", "growDown", "iconSize",
                   "fontSize", "frameSpacing", "frameWidth", "highManaColor", "strata", "showOffline", "position" }
local KNOWN_BR = { "enabled", "visibility", "iconSize", "fontSize", "countFontSize", "timerColor", "countColor",
                   "borderSize", "borderColor", "strata", "position" }
local KNOWN_BL = { "enabled", "visibility", "iconSize", "fontSize", "timerColor", "borderSize", "borderColor",
                   "strata", "position" }

local VIS = { MPLUS_AND_RAID = true, MPLUS = true, RAID = true, ALWAYS = true, NEVER = true }
local STRATA = { BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true, DIALOG = true }
local POINTS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
                 BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }

local function Int(v, lo, hi, fallback)
    v = H.Num(v)
    if not v then return fallback end
    return math.min(math.max(U.Round(v), lo), hi)
end

-- source UI units -> target UI units (same physical size)
local function Units(ctx, v, src, lo, hi, fallback)
    v = H.Num(v)
    if not v then return fallback end
    return Int(ctx:Scale(v, src), lo, hi, fallback)
end

local function Pt(p, fallback)
    if type(p) == "string" then p = p:upper() end
    return (type(p) == "string" and POINTS[p]) and p or fallback
end

-------------------------------------------------------------------------------
-- Former Party & Raid healer mana -> Group Trackers healer mana
--   src  { mode, textSize, font, outline, spacing, showNames, classNames,
--          nameWidth, align, growth, colorMode, color }
--   hm   our healerMana table (full or sparse)
--   opts { moduleFont = font that src.font "" stood for,
--          themeOutline = outline that src.outline "global" stood for }
-- returns true when the display was on (mode ~= none)
-------------------------------------------------------------------------------
local PR_MODES = {
    party = { dungeon = true, world = true, raid = false },
    raid  = { dungeon = false, world = false, raid = true },
    both  = { dungeon = true, world = true, raid = true },
}
local OUTLINES = { global = true, [""] = true, OUTLINE = true, THICKOUTLINE = true }

function M.HealerManaFromPR(src, hm, opts)
    if type(src) ~= "table" or type(hm) ~= "table" then return false end
    local m = PR_MODES[src.mode]
    if not m then return false end
    opts = opts or {}
    local function Sec(k)
        if type(hm[k]) ~= "table" then hm[k] = {} end
        return hm[k]
    end
    hm.enabled = true
    hm.inDungeon, hm.inWorld, hm.inRaid = m.dungeon, m.world, m.raid
    hm.onlyIfHealer = false
    hm.includePlayer = true          -- the old list always contained yourself
    hm.maxHealers = 8                -- ... and every healer
    hm.showOffline = true
    hm.style = "INLINE"
    local align = type(src.align) == "string" and src.align:upper() or "LEFT"
    hm.align = (align == "CENTER" or align == "RIGHT") and align or "LEFT"
    hm.growth = (type(src.growth) == "string" and src.growth:upper() == "UP") and "UP" or "DOWN"
    local size = Int(src.textSize, 6, 40, 12)
    hm.spacing = Int(src.spacing, 0, 40, 2)
    local nw = Int(src.nameWidth, 10, 300, 80)
    hm.nameWidth = nw
    hm.width = Int(nw + 4 + math.floor(size * 3.2 + 0.5), 60, 400, 160)
    Sec("icon").mode = "none"
    local font = (type(src.font) == "string" and src.font ~= "") and src.font or opts.moduleFont
    font = (type(font) == "string") and font or ""
    local outline = src.outline
    if outline == nil or outline == "global" then outline = opts.themeOutline or "global" end
    if not OUTLINES[outline] then outline = "global" end
    local col = H.Color(src.color) or { 1, 1, 1 }
    local show = src.showNames
    local name = Sec("name")
    name.show = (show == "always" or show == "never") and show or "raid"
    name.classColor = src.classNames ~= false
    name.color = { col[1], col[2], col[3] }    -- names without class color took the value color
    name.size, name.font, name.outline = size, font, outline
    local mana = Sec("mana")
    mana.size, mana.font, mana.outline = size, font, outline
    mana.colorMode = (src.colorMode == "power") and "power" or "custom"
    mana.color = col
    Sec("bar").show = false
    return true
end

-- the suite's raid frame healer mana (same keys the Party & Raid display had)
local EUI_NAMES = { [true] = "raid", [false] = "never", always = "always" }

local function EUIHealerMana(eui, out, ctx, gt)
    if type(eui.Module) ~= "function" then return end
    local ok, rf = pcall(eui.Module, eui, "EllesmereUIRaidFrames")
    local src = ok and type(rf) == "table" and type(rf.healerMana) == "table" and rf.healerMana or nil
    if not src then return end
    local sn = src.showNames
    if sn == nil then sn = true end
    local pr = {
        mode = src.mode, textSize = src.textSize, spacing = src.spacing, showNames = EUI_NAMES[sn] or "raid",
        classNames = src.classNames, nameWidth = src.nameWidth, align = src.align, growth = src.growth,
        colorMode = src.colorMode, color = src.color, font = "", outline = "global",
    }
    if not M.HealerManaFromPR(pr, H.Section(gt, "healerMana"), {}) then
        ctx:Mapped(R, "raid frames healerMana (mode none)", "grouptrackers.healerMana stays off")
        return
    end
    ctx:Mapped(R, "raid frames healerMana (mode " .. tostring(src.mode) .. ")",
        "grouptrackers.healerMana (one line, no icon, yourself included)")
    local p = src.unlockPos
    if type(p) == "table" then
        local point = Pt(p.point, "CENTER")
        local pos = ctx:Pos("eui", point, "UIParent", Pt(p.relPoint or p.relativePoint, point), H.Num(p.x, 0), H.Num(p.y, 0))
        ctx:SetMover(out, "GT_HealerMana", pos)
        ctx:Mapped(R, "raid frames healerMana.unlockPos", "movers.GT_HealerMana")
    end
end

-- copy of only the known keys of a v1 table, v1 defaults underneath
local function V1Section(src, known, defaults)
    local t = {}
    if type(src) == "table" then
        for _, k in ipairs(known) do
            if src[k] ~= nil then t[k] = U.DeepCopy(src[k]) end
        end
    end
    return H.V1(t, defaults)
end

local PointOffset = M.Layout.PointOffset

-------------------------------------------------------------------------------
-- legacy_eui
-------------------------------------------------------------------------------
local EUI_BORDER = { none = 0, thin = 1, normal = 1, medium = 2, thick = 2 }

local function EUIBorder(v)
    if type(v) == "number" then return Int(v, 0, 4, 1) end
    return EUI_BORDER[v] or 1
end

local function EUIPosition(eui, ctx, out, id, mover, size, src)
    local pos
    local p = type(src.position) == "table" and src.position or (type(src.pos) == "table" and src.pos or nil)
    if p and (p.point or p[1]) and (p.x or p[3]) then
        pos = { point = Pt(p.point or p[1], "CENTER"), relPoint = Pt(p.relPoint or p.relativePoint or p[2], "CENTER"),
                x = H.Num(p.x or p[3], 0), y = H.Num(p.y or p[4], 0) }
    end
    if M.Layout and eui.root then
        local L = M.Layout.For(ctx, eui)
        local e = type(eui.layout) == "table" and eui.layout[id] or nil
        local w = (type(e) == "table" and H.Num(e.w)) or size
        local h = (type(e) == "table" and H.Num(e.h)) or size
        L:Add(id, w, h, pos, mover)
        if L:Anchor(id) or pos then
            local mpos, how = L:ToMover(id)
            if mpos then
                ctx:SetMover(out, mover, mpos)
                ctx:Mapped(R, id .. " position", "movers." .. mover .. " (" .. how .. ")")
                return
            end
        end
    end
    ctx:Unmapped(R, id .. " position", "no saved position - GravityUI default position")
end

local function EUIIcon(eui, ctx, out, src, dst, id, mover, label)
    if src.enabled ~= nil then dst.enabled = src.enabled and true or false end
    if VIS[src.visibility] then dst.visibility = src.visibility end
    local size = Units(ctx, src.iconSize, "eui", 12, 128, nil)
    if size then dst.size = size end
    if src.borderSize ~= nil or src.borderColor ~= nil then
        dst.border = { size = EUIBorder(src.borderSize), color = H.Color(src.borderColor, true) or { 0, 0, 0, 1 } }
    end
    dst.timer = dst.timer or {}
    local ts = Int(src.durationSize, 6, 32, nil)
    if ts then dst.timer.size = ts end
    local tc = H.Color(src.textTimerColor, true)
    if tc then dst.timer.color = tc end
    local font = H.Font(src.font)
    if font then dst.timer.font = font end
    ctx:Mapped(R, label .. " enabled/visibility/iconSize/border/durationSize/textTimerColor",
        "grouptrackers." .. id .. ".enabled/visibility/size/border/timer")
    for _, k in ipairs({ "iconZoom", "shape", "displayMode", "borderUseClass", "durationOffsetX", "durationOffsetY",
                         "countOffsetX", "countOffsetY", "textSize" }) do
        if src[k] ~= nil then ctx:Unmapped(R, label .. "." .. k, "kept at the GravityUI default") end
    end
    -- the layout resolver works in source units (not the scaled dst.size)
    EUIPosition(eui, ctx, out, (id == "battleRes") and "EUI_BattleRes" or "EUI_Bloodlust", mover,
        H.Num(src.iconSize, 36), src)
end

local function FromEUI(eui, out, ctx)
    EUIHealerMana(eui, out, ctx, H.Section(out, R))
    local qol = eui.Module and eui:Module("EllesmereUIQoL") or (eui.addons and eui.addons.EllesmereUIQoL)
    if type(qol) ~= "table" then return end
    local gt = H.Section(out, R)
    local br = type(qol.battleRes) == "table" and qol.battleRes or nil
    if br then
        local d = H.Section(gt, "battleRes")
        EUIIcon(eui, ctx, out, br, d, "battleRes", "GT_BattleRes", "battleRes")
        d.count = d.count or {}
        local cs = Int(br.countSize, 6, 32, nil)
        if cs then d.count.size = cs end
        local cc = H.Color(br.textCountColor, true)
        if cc then d.count.color = cc end
        local font = H.Font(br.font)
        if font then d.count.font = font end
        ctx:Mapped(R, "battleRes countSize/textCountColor", "grouptrackers.battleRes.count")
    end
    local bl = type(qol.bloodlust) == "table" and qol.bloodlust or nil
    if bl then
        EUIIcon(eui, ctx, out, bl, H.Section(gt, "bloodlust"), "bloodlust", "GT_Bloodlust", "bloodlust")
    end
end

-------------------------------------------------------------------------------
-- v1
-------------------------------------------------------------------------------
-- UIParent size in v1 units
local function V1Screen(ctx)
    local scale = (ctx.scales and ctx.scales.v1) or ctx.targetScale or 1
    local physH = ctx.physH or 1080
    local physW = ctx.physW or (physH * 16 / 9)
    local h = 768 / scale
    return physW / physH * h, h
end

local function HealerMana(s, gt, out, ctx)
    local hm = H.Section(gt, "healerMana")
    hm.enabled = s.enabled == true
    hm.onlyIfHealer = s.onlyIfHealer == true
    hm.inDungeon = s.enableInDungeon ~= false
    hm.inRaid = s.enableInRaid == true
    hm.inWorld = true
    hm.includePlayer = false
    hm.maxHealers = Int(s.maxHealers, 1, 8, 3)
    hm.showOffline = s.showOffline ~= false
    hm.growth = (s.growDown == false) and "UP" or "DOWN"
    hm.style = "STACKED"
    hm.align = "LEFT"
    hm.strata = STRATA[s.strata] and s.strata or "MEDIUM"
    local iconSize = Units(ctx, s.iconSize, "v1", 8, 64, 24)
    local width = Units(ctx, s.frameWidth, "v1", 60, 400, 160)
    local spacing = Units(ctx, s.frameSpacing, "v1", 0, 40, 4)
    hm.width, hm.spacing = width, spacing
    hm.icon = { mode = "spec", size = iconSize, zoom = 0.07, border = 1, borderColor = { 0, 0, 0, 1 } }
    local fs = Int(s.fontSize, 6, 40, 12)
    hm.name = { show = "always", classColor = true, color = { 1, 1, 1 }, font = "", outline = "global",
                size = math.max(fs - 1, 8) }
    hm.mana = { colorMode = "custom", color = H.Color(s.highManaColor) or { 0.4, 0.8, 1 }, font = "", outline = "global",
                size = fs }
    ctx:Mapped(R, "healerMana.enabled/onlyIfHealer/enableInDungeon/enableInRaid/maxHealers/showOffline",
        "grouptrackers.healerMana.enabled/onlyIfHealer/inDungeon/inRaid/maxHealers/showOffline (inWorld = true like v1)")
    ctx:Mapped(R, "healerMana.growDown/iconSize/frameWidth/frameSpacing/strata",
        "grouptrackers.healerMana.growth/icon.size/width/spacing/strata (spec icons like v1)")
    ctx:Mapped(R, "healerMana.fontSize/highManaColor", "grouptrackers.healerMana.mana.size (name 1 smaller)/mana.color")
    ctx:Unmapped(R, "healerMana font", "v1 always used the client default font - GravityUI uses the module / theme font")

    -- position: v1 centered a container (1 row in parties, maxHealers rows in
    -- raid-only setups) on its anchor; v2 pins the corner the rows grow from
    local p = type(s.position) == "table" and s.position or {}
    local v1Icon, v1W = H.Num(s.iconSize, 24), H.Num(s.frameWidth, 160)
    local rows = (s.enableInRaid and not s.enableInDungeon) and Int(s.maxHealers, 1, 8, 3) or 1
    local v1H = rows * v1Icon + (rows - 1) * H.Num(s.frameSpacing, 4)
    local uiW, uiH = V1Screen(ctx)
    local rx, ry = PointOffset(Pt(p.relativePoint or p.relPoint or p.point, "CENTER"), uiW, uiH)
    local ox, oy = PointOffset(Pt(p.point, "CENTER"), v1W, v1H)
    local cx, cy = rx + H.Num(p.x, 0) - ox, ry + H.Num(p.y, 200) - oy
    local up = hm.growth == "UP"
    local pos = ctx:Pos("v1", up and "BOTTOMLEFT" or "TOPLEFT", "UIParent", "CENTER",
        cx - v1W / 2, up and (cy - v1H / 2) or (cy + v1H / 2))
    ctx:SetMover(out, "GT_HealerMana", pos)
    ctx:Mapped(R, "healerMana.position", "movers.GT_HealerMana (" .. pos.point .. " corner of the first row)")
end

local function IconPos(ctx, out, mover, p, defX, defY)
    p = type(p) == "table" and p or {}
    local point = Pt(p.point, "CENTER")
    local pos = ctx:Pos("v1", point, "UIParent", Pt(p.relativePoint or p.relPoint, point), H.Num(p.x, defX), H.Num(p.y, defY))
    ctx:SetMover(out, mover, pos)
end

local function Icon(s, d, ctx)
    d.enabled = s.enabled == true
    d.visibility = VIS[s.visibility] and s.visibility or "MPLUS_AND_RAID"
    d.size = Units(ctx, s.iconSize, "v1", 12, 128, 36)
    d.zoom = 0.08
    d.strata = STRATA[s.strata] and s.strata or "MEDIUM"
    d.border = { size = Int(s.borderSize, 0, 4, 1), color = H.Color(s.borderColor, true) or { 0, 0, 0, 1 } }
end

local function FromV1(v1, out, ctx)
    local si = type(v1.screenindicators) == "table" and v1.screenindicators or {}
    local gt = H.Section(out, R)
    -- v1 drew every tracker text in its theme font with an outline
    gt.font = ""
    gt.outline = "OUTLINE"
    ctx:Mapped(R, "tracker fonts (theme font, outlined)", "grouptrackers.font / outline = OUTLINE")

    -- merge rule: v1 only writes trackers it had switched on; trackers that
    -- were off in v1 keep what legacy_eui wrote (or the GravityUI default)
    local hmSrc = V1Section(si.healerMana, KNOWN_HM, V1_HM)
    if hmSrc.enabled == true then
        HealerMana(hmSrc, gt, out, ctx)
    else
        ctx:Unmapped(R, "healerMana", "off in v1 - not taken over")
    end

    local br = V1Section(si.battleRes, KNOWN_BR, V1_BR)
    if br.enabled == true then
        local bd = H.Section(gt, "battleRes")
        Icon(br, bd, ctx)
        bd.timer = { show = true, font = "", outline = "global", size = Int(br.fontSize, 6, 32, 12),
                     color = H.Color(br.timerColor, true) or { 1, 0.82, 0, 1 }, point = "CENTER", x = 0, y = 0 }
        bd.count = { show = true, font = "", outline = "global", size = Int(br.countFontSize, 6, 32, 11),
                     color = H.Color(br.countColor, true) or { 1, 1, 1, 1 }, emptyColor = { 1, 0.2, 0.2, 1 },
                     point = "BOTTOMRIGHT", x = -2, y = 2 }
        IconPos(ctx, out, "GT_BattleRes", br.position, -40, 140)
        ctx:Mapped(R, "battleRes.enabled/visibility/iconSize/fontSize/countFontSize/timerColor/countColor/borderSize/borderColor/strata",
            "grouptrackers.battleRes.* (timer / count texts)")
        ctx:Mapped(R, "battleRes.position", "movers.GT_BattleRes")
    else
        ctx:Unmapped(R, "battleRes", "off in v1 - not taken over")
    end

    local bl = V1Section(si.bloodlust, KNOWN_BL, V1_BL)
    if bl.enabled == true then
        local ld = H.Section(gt, "bloodlust")
        Icon(bl, ld, ctx)
        ld.timer = { show = true, font = "", outline = "global", size = Int(bl.fontSize, 6, 32, 12),
                     color = H.Color(bl.timerColor, true) or { 1, 0.2, 0.2, 1 }, point = "CENTER", x = 0, y = 0 }
        ld.showBuff = true
        ld.showReady = false
        IconPos(ctx, out, "GT_Bloodlust", bl.position, 40, 140)
        ctx:Mapped(R, "bloodlust.enabled/visibility/iconSize/fontSize/timerColor/borderSize/borderColor/strata",
            "grouptrackers.bloodlust.* (40 s lust buff overlay like v1)")
        ctx:Mapped(R, "bloodlust.position", "movers.GT_Bloodlust")
    else
        ctx:Unmapped(R, "bloodlust", "off in v1 - not taken over")
    end
    if type(si.bloodlust) == "table" then
        local junk = 0
        local known = {}
        for _, k in ipairs(KNOWN_BL) do known[k] = true end
        for k in pairs(si.bloodlust) do
            if not known[k] then junk = junk + 1 end
        end
        if junk > 0 then ctx:Unmapped(R, "bloodlust (" .. junk .. " foreign keys)", "not tracker settings - ignored") end
    end
end

GUI:RegisterMigrator("grouptrackers", {
    label = "Group Trackers",
    order = 46,
    available = function() return GUI.defaults.profile.grouptrackers ~= nil end,
    fromEUI = FromEUI,
    fromV1 = FromV1,
    replacesAddons = {},
})
