-------------------------------------------------------------------------------
-- GravityUI - Migration: Extras
--
--   v1: uiimprovements.liquidLuster (Features > Stuff > Liquid Luster Bar)
--       -> extras.liquidLuster + movers.EX_LiquidLuster
--       AceDB stores only changed values, so the v1 defaults are merged in
--       first (taken from the v1 source, core/defaults.lua: the second, live
--       liquidLuster block of uiimprovements).
--       uiimprovements.quickSalvage (Quality of Life > Quick Salvage)
--       -> extras.quickSalvage
--   The external suite has neither: no fromEUI.
--
-- Positions win: v1 kept the bar's own point ({ p, rp, x, y } relative to
-- UIParent, v1 UI units; nil = CENTER 0 / -200). The v2 holder has the size
-- of the bar, so the same points map 1:1 via ctx:Pos (width / height are
-- converted with the same scale, so the bar keeps its physical size).
-- replacesAddons stays empty: v1 is turned off by the import itself.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H
local U = GUI.Utils

local MOD = "extras"
local MOVER = "EX_LiquidLuster"

-- v1 defaults of every key read here
local V1_LL = {
    enabled = false, locked = true, width = 260, height = 20,
    useThemeColor = true,
    barColor = { 0, 0.75, 1, 1 },
    bgColor = { 0.08, 0.08, 0.10, 0.85 },
    lastStackColor = { 0.95, 0.55, 0.1, 1 },
    texture = "Gravity", font = "",
}

local POINTS = {}
for _, p in ipairs({ "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }) do
    POINTS[p] = true
end

local KNOWN = { enabled = true, locked = true, width = true, height = true, useThemeColor = true, barColor = true,
                bgColor = true, lastStackColor = true, texture = true, font = true, position = true }

local function Bool(v) return v and true or false end

local function Size(ctx, v, fallback, lo, hi, step)
    local n = ctx:Scale(H.Num(v, fallback), "v1") or fallback
    n = U.Round(n / step) * step
    return math.max(lo, math.min(hi, n))
end

-- Quick Salvage (v1 Quality of Life page): enabled + modifier; glow, tooltip
-- line and all four actions were always on in v1 (v2 defaults). v1's recipe
-- cache (profile.quickSalvageCache) is not taken: v2 keeps it per character
-- and rebuilds it when a profession window is opened.
local V1_QS = { enabled = false, modifier = "ALT" }
local QS_MODIFIERS = { ALT = true, ALTCTRL = true, ALTSHIFT = true }

local function QuickSalvageFromV1(v1, out, ctx)
    local ui = type(v1.uiimprovements) == "table" and v1.uiimprovements or {}
    local raw = type(ui.quickSalvage) == "table" and ui.quickSalvage or nil
    local s = H.V1(raw, V1_QS)
    H.Section(out, MOD).quickSalvage = {
        enabled = s.enabled == true,
        modifier = QS_MODIFIERS[s.modifier] and s.modifier or "ALT",
        glow = true,
        tooltip = true,
        actions = { disenchant = true, milling = true, prospecting = true, salvage = true },
    }
    ctx:Mapped(MOD, "uiimprovements.quickSalvage (enabled, modifier)" .. (raw and "" or " (v1 defaults)"),
        "extras.quickSalvage (glow, tooltip line and every action on like v1)")
    if type(v1.quickSalvageCache) == "table" then
        ctx:Unmapped(MOD, "quickSalvageCache", "recipe cache: rebuilt per character when a profession window is opened")
    end
end

local function FromV1(v1, out, ctx)
    local ui = type(v1.uiimprovements) == "table" and v1.uiimprovements or {}
    local raw = type(ui.liquidLuster) == "table" and ui.liquidLuster or nil
    local s = H.V1(raw, V1_LL)
    local ex = H.Section(out, MOD)
    local src = raw and "uiimprovements.liquidLuster" or "uiimprovements.liquidLuster (v1 defaults)"

    ex.liquidLuster = {
        enabled = Bool(s.enabled),
        locked = s.locked ~= false,
        width = Size(ctx, s.width, 260, 100, 500, 1),
        height = Size(ctx, s.height, 20, 10, 40, 1),
        useThemeColor = s.useThemeColor ~= false,
        barColor = H.Color(s.barColor, true) or { 0, 0.75, 1, 1 },
        bgColor = H.Color(s.bgColor, true) or { 0.08, 0.08, 0.10, 0.85 },
        lastStackColor = H.Color(s.lastStackColor, true) or { 0.95, 0.55, 0.1, 1 },
        texture = H.Statusbar(s.texture),
        font = H.Font(s.font) or "",
    }
    ctx:Mapped(MOD, src .. " (enabled, locked, width, height, useThemeColor, barColor, bgColor, lastStackColor, "
        .. "texture, font)", "extras.liquidLuster (sizes in GravityUI UI units)")

    -- position: the bar's own point on UIParent
    local pos = raw and type(raw.position) == "table" and raw.position or nil
    local p = pos and POINTS[pos.p] and pos.p or nil
    if p then
        local rp = POINTS[pos.rp] and pos.rp or p
        ctx:SetMover(out, MOVER, ctx:Pos("v1", p, "UIParent", rp, H.Num(pos.x, 0) or 0, H.Num(pos.y, 0) or 0))
        ctx:Mapped(MOD, "uiimprovements.liquidLuster.position", "movers." .. MOVER .. " (" .. p .. " of UIParent)")
    else
        ctx:SetMover(out, MOVER, ctx:Pos("v1", "CENTER", "UIParent", "CENTER", 0, -200))
        if pos then
            ctx:Unmapped(MOD, "uiimprovements.liquidLuster.position", "invalid point, v1 default CENTER 0 / -200 used")
        else
            ctx:Mapped(MOD, "uiimprovements.liquidLuster.position (v1 default)", "movers." .. MOVER .. " (CENTER 0 / -200)")
        end
    end

    if raw then
        for k in pairs(raw) do
            if not KNOWN[k] then ctx:Unmapped(MOD, "uiimprovements.liquidLuster." .. tostring(k), "not used by v1's bar") end
        end
    end

    QuickSalvageFromV1(v1, out, ctx)
end

GUI:RegisterMigrator(MOD, {
    label = "Extras",
    order = 95,
    aliases = { "liquidluster", "ll", "quicksalvage", "salvage" },
    available = function() return GUI.defaults.profile.extras ~= nil end,
    replacesAddons = {},
    fromV1 = FromV1,
})
