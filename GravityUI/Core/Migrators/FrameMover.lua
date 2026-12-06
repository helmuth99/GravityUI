-------------------------------------------------------------------------------
-- GravityUI - Migration: Frame Mover
--
--   v1: frameMover = { enabled, rememberPositions, positions = {
--           [frameName] = { point, relativePoint, xOfs, yOfs } } }
--       (Features > Frame Mover; v1 defaults: enabled = true,
--        rememberPositions = false, so a default v1 profile stores nothing)
--       uiimprovements.bonusRollConfirm = { moveEnabled, hasPosition, point,
--           relPoint, x, y } (Features > Bonus Roll > Position; always saved)
--   v2: framemover.remember / framemover.positions / framemover.windows,
--       module switch profile.modules.FrameMover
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
    local ui = type(v1.uiimprovements) == "table" and v1.uiimprovements or nil
    local brc = ui and type(ui.bonusRollConfirm) == "table" and ui.bonusRollConfirm or nil
    local fm = type(v1.frameMover) == "table" and v1.frameMover or nil
    if not fm and not brc then return end   -- v1 defaults: module on, nothing remembered
    local o = H.Section(out, "framemover")
    fm = fm or {}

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
    -- v1 only applied saved positions while "remember" was on (AceDB drops the
    -- key when it is back at its default false): stale positions stay behind
    if type(fm.positions) == "table" and fm.rememberPositions ~= true and next(fm.positions) then
        ctx:Unmapped("framemover", "frameMover.positions", "rememberPositions was off in v1")
    elseif type(fm.positions) == "table" then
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
    end

    -- Bonus Roll mover (v1: Features > Bonus Roll; always saved, default on)
    if brc then
        if brc.moveEnabled == false then
            o.windows = o.windows or {}
            o.windows.BonusRollFrame = false
            ctx:Mapped("framemover", "uiimprovements.bonusRollConfirm.moveEnabled", "framemover.windows.BonusRollFrame")
        end
        -- current v1 format: point / relPoint / x / y + hasPosition;
        -- older builds kept a nested .pos table
        local src
        if brc.hasPosition and brc.point then
            src = brc
        elseif type(brc.pos) == "table" and brc.pos.point then
            src = brc.pos
        end
        if src then
            local point, rel = src.point, src.relPoint or src.point
            local x, y = H.Num(src.x), H.Num(src.y)
            if POINTS[point] and POINTS[rel] and x and y then
                o.positions = o.positions or {}
                o.positions.BonusRollFrame = {
                    point = point, relPoint = rel,
                    x = ctx:Snap(ctx:Scale(x, "v1")), y = ctx:Snap(ctx:Scale(y, "v1")),
                }
                ctx:Mapped("framemover", "uiimprovements.bonusRollConfirm position", "framemover.positions.BonusRollFrame")
                if o.remember == nil then o.remember = true end
            else
                ctx:Unmapped("framemover", "uiimprovements.bonusRollConfirm position", "invalid position")
            end
        end
    end
end

GUI:RegisterMigrator("framemover", {
    label = "Frame Mover",
    order = 59,
    available = function() return GUI.defaults.profile.framemover ~= nil end,
    fromV1 = FromV1,
    replacesAddons = {},
})
