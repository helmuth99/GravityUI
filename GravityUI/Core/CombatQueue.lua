-------------------------------------------------------------------------------
-- GravityUI - Combat Queue
-- Protected changes (positions, Show/Hide of secure frames, bindings) are
-- queued while in combat and replayed once PLAYER_REGEN_ENABLED fires.
--
--   GUI:RunOOC(fn)              -- run now or after combat
--   GUI:RunOOC(fn, "key")       -- same, but only the latest call per key is kept
--
-- Replay is time-budgeted: after combat the queue runs in order (keyed jobs
-- first, then anonymous ones) but stops after BUDGET ms and continues on the
-- next frame, so a long queue no longer lands in the single regen frame on
-- top of every module's own PLAYER_REGEN_ENABLED handler. Nothing ever runs
-- in combat: if combat starts again mid-replay, the rest waits for the next
-- PLAYER_REGEN_ENABLED. A RunOOC call while a replay is still pending first
-- finishes the queue synchronously, so the execution order stays exactly the
-- same as before (queued jobs always run before newer out-of-combat calls).
-------------------------------------------------------------------------------
local _, GUI = ...

local InCombatLockdown, xpcall, geterrorhandler = InCombatLockdown, xpcall, geterrorhandler
local debugprofilestop, wipe = debugprofilestop, wipe

local BUDGET = 4                   -- ms of queued work per frame after combat

-- order/queue are consumed through a head index (no table.remove shifting);
-- both are wiped once fully drained
local queue, keyed, order = {}, {}, {}
local qHead, oHead = 1, 1
local running = false              -- inside Drain (nested RunOOC runs directly)
local scheduled = false            -- a next-frame continuation is pending
local CQ = {}

local function Pending()
    return oHead <= #order or qHead <= #queue
end

-- Runs queued jobs in order. budgeted: stop once BUDGET ms are used (at least
-- one job per call). Returns true when everything ran.
local function Drain(budgeted)
    running = true
    local onError = geterrorhandler()
    local stopAt = budgeted and (debugprofilestop() + BUDGET)
    -- keyed first (positions etc.)
    while oHead <= #order do
        if InCombatLockdown() then running = false return false end
        local key = order[oHead]
        oHead = oHead + 1
        local fn = keyed[key]
        keyed[key] = nil
        if fn then
            xpcall(fn, onError)
            if stopAt and debugprofilestop() >= stopAt and Pending() then
                running = false
                return false
            end
        end
    end
    wipe(order)
    oHead = 1
    -- then anonymous calls in order
    while qHead <= #queue do
        if InCombatLockdown() then running = false return false end
        local fn = queue[qHead]
        qHead = qHead + 1
        xpcall(fn, onError)
        if stopAt and debugprofilestop() >= stopAt and Pending() then
            running = false
            return false
        end
    end
    wipe(queue)
    qHead = 1
    running = false
    return true
end

local function Continue()
    scheduled = false
    if InCombatLockdown() or not Pending() then return end
    if not Drain(true) and not InCombatLockdown() then
        scheduled = true
        C_Timer.After(0, Continue)
    end
end

function GUI:RunOOC(fn, key)
    if not InCombatLockdown() then
        -- a replay is still spread over the next frames: finish it first so
        -- older queued jobs never run after (and override) this newer call
        if not running and Pending() then Drain(false) end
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
    if running or not Pending() then return end
    if not Drain(true) and not scheduled and not InCombatLockdown() then
        scheduled = true
        C_Timer.After(0, Continue)
    end
end

GUI:RegisterEvent("PLAYER_REGEN_ENABLED", CQ)
