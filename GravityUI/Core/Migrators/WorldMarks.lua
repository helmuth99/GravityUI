-------------------------------------------------------------------------------
-- GravityUI - Migration: World Marks (marker bar + player marks)
--
--   v1 : uiimprovements.marks  (marks bar: size, spacing, border, mouseover,
--                                ready check / pull line, pull duration,
--                                position as CENTER offsets)
--        playermarks           (raid player icons, custom targets, dungeon
--                                tank / healer icons)
-- v1 stores only changed values: its defaults are merged underneath first.
-- The external suite's raid tools stay untouched (replacesAddons is empty:
-- that addon carries many other features).
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H
local U = GUI.Utils

local MOD = "worldmarks"

-- v1 defaults (core/defaults.lua + core/worldmarks.lua)
local V1_MARKS = {
    enabled = true, mouseover = true, hideBorder = false, showTimerBar = true,
    offsetX = 936, offsetY = -100, spacing = 2, useThemeColorBorder = true,
    borderColor = { 0, 0, 0, 1 }, size = 26, pullTimer = 10,
}
local V1_PLAYERMARKS = {
    enabled = false,
    dungeon = { TANK = 0, HEALER = 0 },
    raid = { players = {}, customTargets = {} },
}

local function Mark(v)
    v = tonumber(v)
    if v and v >= 1 and v <= 8 then return math.floor(v) end
    return nil
end

local function FromV1(v1, out, ctx)
    local ui = type(v1.uiimprovements) == "table" and v1.uiimprovements or {}
    local hasBar = type(ui.marks) == "table"
    local hasPM = type(v1.playermarks) == "table"
    -- no early return: AceDB omits sections that only hold defaults, so a
    -- missing ui.marks still means v1's default marker bar
    local wm = H.Section(out, "worldmarks")

    -- marker bar -------------------------------------------------------------
    local m = H.V1(ui.marks, V1_MARKS)
    local bar = H.Section(wm, "bar")
    bar.enabled = m.enabled and true or false
    bar.size = math.floor(H.Clamp(H.Num(m.size, 26), 14, 60) + 0.5)
    local sp = math.floor(H.Clamp(H.Num(m.spacing, 2), 0, 12) + 0.5)
    bar.spacing, bar.padding = sp, sp            -- v1 used the spacing as padding too
    bar.border = not m.hideBorder
    bar.borderAccent = m.useThemeColorBorder and true or false
    bar.borderColor = H.Color(m.borderColor, true) or { 0, 0, 0, 1 }
    bar.clickMode = "TARGET"                     -- v1: left = icon, shift = world marker
    bar.layout = "TWO_ROWS"
    local show = H.Section(bar, "show")
    show.readyCheck = m.showTimerBar and true or false
    show.pull = m.showTimerBar and true or false
    ctx:Mapped(MOD, "marks.enabled/size/spacing/hideBorder/useThemeColorBorder/borderColor/showTimerBar",
        "worldmarks.bar")

    local vis = H.Section(wm, "visibility")
    vis.mouseover = m.mouseover and true or false
    vis.fadeAlpha = 0
    ctx:Mapped(MOD, "marks.mouseover", "worldmarks.visibility.mouseover")

    local pull = H.Section(wm, "pull")
    local sec = math.floor(H.Clamp(H.Num(m.pullTimer, 10), 1, 60) + 0.5)
    pull.seconds, pull.last = sec, sec
    ctx:Mapped(MOD, "marks.pullTimer", "worldmarks.pull.seconds")

    -- v1: frame center = screen center + offset (v1 UI units). The v2 marker
    -- line has one more cell (separate "clear world markers" button): keep the
    -- edge closest to the screen border where it was.
    local x, y = H.Num(m.offsetX, 936), H.Num(m.offsetY, -100)
    local extra = (bar.size + sp) / 2
    if x > 0 then x = x - extra elseif x < 0 then x = x + extra end
    ctx:SetMover(out, "WM_Bar", ctx:Pos("v1", "CENTER", "UIParent", "CENTER", x, y))
    ctx:Mapped(MOD, "marks.offsetX/offsetY", "movers.WM_Bar")

    if hasBar then
        if ui.marks.buttonSize ~= nil then ctx:Unmapped(MOD, "marks.buttonSize", "never used by the v1 bar (size is)") end
        if ui.marks.removeDashes ~= nil then ctx:Unmapped(MOD, "marks.removeDashes", "not a marks bar setting") end
    end
    if type(ui.mplusAutomarks) == "table" then
        ctx:Unmapped(MOD, "uiimprovements.mplusAutomarks", "old enemy auto-marking: marking needs a click in Midnight; "
            .. "use Raid & Dungeon Marks for tank / healer icons")
    end

    -- player marks -----------------------------------------------------------
    if hasPM then
        local p = H.V1(v1.playermarks, V1_PLAYERMARKS)
        local marks = H.Section(wm, "marks")
        marks.enabled = p.enabled and true or false
        local dungeon = H.Section(marks, "dungeon")
        local dg = type(p.dungeon) == "table" and p.dungeon or {}
        dungeon.TANK = Mark(dg.TANK) or 0
        dungeon.HEALER = Mark(dg.HEALER) or 0
        ctx:Mapped(MOD, "playermarks.enabled/dungeon.TANK/dungeon.HEALER", "worldmarks.marks")

        local raid = H.Section(marks, "raid")
        local players, used = {}, {}
        local names = {}
        for name in pairs(type(p.raid) == "table" and type(p.raid.players) == "table" and p.raid.players or {}) do
            if type(name) == "string" and name ~= "" then names[#names + 1] = name end
        end
        table.sort(names)
        for _, name in ipairs(names) do
            local v = Mark(p.raid.players[name])
            if v and not used[v] then
                players[name] = v
                used[v] = true
            end
        end
        raid.players = players
        local targets = {}
        for _, t in ipairs(type(p.raid) == "table" and type(p.raid.customTargets) == "table" and p.raid.customTargets or {}) do
            local v = type(t) == "table" and Mark(t.mark)
            if v and type(t.name) == "string" and U.Trim(t.name) ~= "" then
                targets[#targets + 1] = { name = U.Trim(t.name), mark = v }
            end
        end
        raid.targets = targets
        ctx:Mapped(MOD, ("playermarks.raid (%d players, %d custom targets)"):format(#names, #targets), "worldmarks.marks.raid")
    end
end

GUI:RegisterMigrator(MOD, {
    label = "World Marks",
    order = 62,
    available = function() return GUI.defaults.profile.worldmarks ~= nil end,
    fromV1 = FromV1,
    replacesAddons = {},
})
