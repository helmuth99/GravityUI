-------------------------------------------------------------------------------
-- GravityUI v2 - Migration: Frame Mover
--
--   v1: frameMover = { enabled, rememberPositions, positions = {
--           [frameName] = { point, relativePoint, xOfs, yOfs } } }
--       (Features > Frame Mover; v1 defaults: enabled = true,
--        rememberPositions = false, so a default v1 profile stores nothing)
--   v2: framemover.remember / framemover.positions, module switch
--       profile.modules.FrameMover
--
-- v1 positions are offsets from UIParent in the window's own units; they are
-- converted to the UI scale v2 runs with (same physical spot). Windows that
-- do not exist any more are carried over as they are (harmless: never
-- matched) except the two v1 entries that were renamed by Blizzard.
-- The external suite's window mover is not imported (its positions are kept
-- by that addon itself); replacesAddons stays empty.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H

local POINTS = {
    TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true,
    RIGHT = true, BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
}

-- v1 listed frames that are gone in 12.x (their positions mean nothing for
-- the replacement window, which has another size): dropped with a note
local REMOVED = {
    ClassTalentFrame = "replaced by PlayerSpellsFrame",
    TradeSkillFrame = "replaced by ProfessionsFrame",
    WardrobeFrame = "replaced by TransmogFrame",
    MajorFactionRenownFrame = "no longer a separate window",
}

local function FromV1(v1, out, ctx)
    local fm = type(v1.frameMover) == "table" and v1.frameMover or nil
    if not fm then return end            -- v1 defaults: module on, nothing remembered
    local o = H.Section(out, "framemover")

    if fm.enabled == false then
        out.modules = out.modules or {}
        out.modules.FrameMover = false
        ctx:Mapped("framemover", "frameMover.enabled", "modules.FrameMover")
    end
    if fm.rememberPositions ~= nil then
        o.remember = fm.rememberPositions and true or false
        ctx:Mapped("framemover", "frameMover.rememberPositions", "framemover.remember")
    end

    local n = 0
    if type(fm.positions) == "table" then
        for name, p in pairs(fm.positions) do
            if type(name) == "string" and type(p) == "table" then
                local point = p.point
                local rel = p.relativePoint or point
                local x, y = H.Num(p.xOfs), H.Num(p.yOfs)
                if REMOVED[name] then
                    ctx:Unmapped("framemover", "frameMover.positions." .. name, REMOVED[name])
                elseif POINTS[point] and POINTS[rel] and x and y then
                    o.positions = o.positions or {}
                    o.positions[name] = {
                        point = point, relPoint = rel,
                        x = ctx:Snap(ctx:Scale(x, "v1")), y = ctx:Snap(ctx:Scale(y, "v1")),
                    }
                    n = n + 1
                else
                    ctx:Unmapped("framemover", "frameMover.positions." .. name, "invalid position")
                end
            end
        end
    end
    if n > 0 then
        ctx:Mapped("framemover", "frameMover.positions", ("framemover.positions (%d windows)"):format(n))
        -- v1 only kept positions while "remember" was on; keep them remembered
        if o.remember == nil then o.remember = true end
    end
end

GUI:RegisterMigrator("framemover", {
    label = "Frame Mover",
    order = 59,
    available = function() return GUI.defaults.profile.framemover ~= nil end,
    fromV1 = FromV1,
    replacesAddons = {},
})
