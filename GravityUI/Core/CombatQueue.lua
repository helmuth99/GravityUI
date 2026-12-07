-------------------------------------------------------------------------------
-- GravityUI - Combat Queue
-- Protected changes (positions, Show/Hide of secure frames, bindings) are
-- queued while in combat and replayed once PLAYER_REGEN_ENABLED fires.
--
--   GUI:RunOOC(fn)              -- run now or after combat
--   GUI:RunOOC(fn, "key")       -- same, but only the latest call per key is kept
-------------------------------------------------------------------------------
local _, GUI = ...

local InCombatLockdown, xpcall, geterrorhandler = InCombatLockdown, xpcall, geterrorhandler

local queue, keyed, order = {}, {}, {}
local CQ = {}

function GUI:RunOOC(fn, key)
    if not InCombatLockdown() then
        local P = GUI.Perf
        if P and P.active then
            -- profiling: deferred work shows up by its key (all mover moves as one row)
            local label = type(key) == "string" and (key:find("^mover:") and "movers" or key) or "anonymous"
            local ok, err = pcall(P.Timed, P, "RunOOC: " .. label, "Core", fn)
            if not ok then geterrorhandler()(err) end
            return true
        end
        xpcall(fn, geterrorhandler())
        return true
    end
    if key then
        if not keyed[key] then order[#order + 1] = key end
        keyed[key] = fn
    else
        queue[#queue + 1] = fn
    end
    return false
end

function CQ:PLAYER_REGEN_ENABLED()
    -- keyed first (positions etc.), then anonymous calls in order
    local k = order
    order = {}
    for i = 1, #k do
        if InCombatLockdown() then
            -- combat started again: keep the rest for the next window
            for j = i, #k do order[#order + 1] = k[j] end
            return
        end
        local fn = keyed[k[i]]
        keyed[k[i]] = nil
        if fn then xpcall(fn, geterrorhandler()) end
    end
    local q = queue
    queue = {}
    for i = 1, #q do
        xpcall(q[i], geterrorhandler())
    end
end

GUI:RegisterEvent("PLAYER_REGEN_ENABLED", CQ)
