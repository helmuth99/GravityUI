-------------------------------------------------------------------------------
-- GravityUI v2 - Events
-- One shared event frame + internal message bus (callbacks).
--
--   GUI:RegisterEvent("PLAYER_ENTERING_WORLD", owner, handler)
--   GUI:UnregisterEvent("PLAYER_ENTERING_WORLD", owner)
--   GUI:RegisterUnitEvent("UNIT_AURA", owner, handler, "player")   -- own frame per owner
--   GUI:On("THEME_CHANGED", owner, handler) / GUI:Off(...) / GUI:Fire("THEME_CHANGED", ...)
--
-- handler is either a function(owner, event, ...) or a method name on owner.
-------------------------------------------------------------------------------
local _, GUI = ...

local pairs, next, type, xpcall, geterrorhandler = pairs, next, type, xpcall, geterrorhandler

-- Handlers may (un)register owners for the event / message that is being
-- dispatched (e.g. a module toggling its events on UNLOCK_CHANGED). Adding keys
-- to a table while pairs() walks it breaks the traversal ("invalid key to
-- 'next'"), so the owners are copied into a snapshot first. One buffer per
-- nesting depth (Fire inside a handler), reused, so dispatching allocates
-- nothing. Owners removed meanwhile are skipped, owners added meanwhile get
-- the next dispatch.
local snapshots, depth = {}, 0

local function Dispatch(list, ...)
    depth = depth + 1
    local snap = snapshots[depth]
    if not snap then
        snap = {}
        snapshots[depth] = snap
    end
    local n = 0
    for owner in pairs(list) do
        n = n + 1
        snap[n] = owner
    end
    for i = 1, n do
        local owner = snap[i]
        snap[i] = nil
        local fn = list[owner]
        if type(fn) == "string" then fn = owner[fn] end
        if fn then
            xpcall(fn, geterrorhandler(), owner, ...)
        end
    end
    depth = depth - 1
end

-------------------------------------------------------------------------------
-- Game events
-------------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local eventHandlers = {}   -- [event] = { [owner] = handler }

-- swapped by GUI.Perf (/gui2 perf): no per-call check while profiling is off
local EventDispatch = Dispatch
local function UnitDispatch(owner, h, ev, ...)
    xpcall(h, geterrorhandler(), owner, ev, ...)
end
local CallUnit = UnitDispatch

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = eventHandlers[event]
    if list then EventDispatch(list, event, ...) end
end)

function GUI:RegisterEvent(event, owner, handler)
    local list = eventHandlers[event]
    if not list then
        list = {}
        eventHandlers[event] = list
        eventFrame:RegisterEvent(event)
    end
    list[owner] = handler or event
end

function GUI:UnregisterEvent(event, owner)
    local list = eventHandlers[event]
    if not list then return end
    list[owner] = nil
    if not next(list) then
        eventHandlers[event] = nil
        eventFrame:UnregisterEvent(event)
    end
end

function GUI:UnregisterAllEvents(owner)
    for event in pairs(eventHandlers) do
        self:UnregisterEvent(event, owner)
    end
end

-- Unit events need a dedicated frame per owner (RegisterUnitEvent filters per frame)
local unitFrames = setmetatable({}, { __mode = "k" })

function GUI:RegisterUnitEvent(event, owner, handler, unit1, unit2)
    local f = unitFrames[owner]
    if not f then
        f = CreateFrame("Frame")
        f.handlers = {}
        f:SetScript("OnEvent", function(self, ev, ...)
            local h = self.handlers[ev]
            if type(h) == "string" then h = owner[h] end
            if h then CallUnit(owner, h, ev, ...) end
        end)
        unitFrames[owner] = f
    end
    f.handlers[event] = handler or event
    if unit2 then
        f:RegisterUnitEvent(event, unit1, unit2)
    else
        f:RegisterUnitEvent(event, unit1)
    end
end

function GUI:UnregisterUnitEvent(event, owner)
    local f = unitFrames[owner]
    if f then
        f:UnregisterEvent(event)
        f.handlers[event] = nil
    end
end

-------------------------------------------------------------------------------
-- Internal messages
-------------------------------------------------------------------------------
local messageHandlers = {}  -- [message] = { [owner] = handler }

function GUI:On(message, owner, handler)
    local list = messageHandlers[message]
    if not list then
        list = {}
        messageHandlers[message] = list
    end
    list[owner] = handler or message
end

function GUI:Off(message, owner)
    local list = messageHandlers[message]
    if list then list[owner] = nil end
end

function GUI:Fire(message, ...)
    local list = messageHandlers[message]
    if list then Dispatch(list, message, ...) end
end

-------------------------------------------------------------------------------
-- Settings sync: any change (options window, Edit Mode panel, dragging)
-- calls NotifySettingsChanged(); every visible settings view re-reads its
-- values on the next frame. Coalesced, so slider drags stay cheap.
-------------------------------------------------------------------------------
local notifyPending = false
function GUI:NotifySettingsChanged()
    if notifyPending then return end
    notifyPending = true
    C_Timer.After(0, function()
        notifyPending = false
        GUI:Fire("SETTINGS_CHANGED")
    end)
end

-------------------------------------------------------------------------------
-- Profiling (/gui2 perf): time per event + owner in the shared dispatchers,
-- plus registered hot functions (e.g. the nameplate callbacks). Starting it
-- swaps the dispatch functions / wraps the hooks; stopping restores the
-- originals, so there is no overhead at all while it is off.
-------------------------------------------------------------------------------
local Perf = { active = false, data = {}, hooks = {} }
GUI.Perf = Perf

local function OwnerName(owner)
    if type(owner) == "table" then
        return owner.name or owner.perfName or owner.key or tostring(owner)
    end
    return tostring(owner)
end

function Perf:Add(key, ms)
    local e = self.data[key]
    if not e then
        e = { total = 0, calls = 0, max = 0 }
        self.data[key] = e
    end
    e.total = e.total + ms
    e.calls = e.calls + 1
    if ms > e.max then e.max = ms end
end

local function ProfDispatch(list, event, ...)
    depth = depth + 1
    local snap = snapshots[depth]
    if not snap then
        snap = {}
        snapshots[depth] = snap
    end
    local n = 0
    for owner in pairs(list) do
        n = n + 1
        snap[n] = owner
    end
    for i = 1, n do
        local owner = snap[i]
        snap[i] = nil
        local fn = list[owner]
        if type(fn) == "string" then fn = owner[fn] end
        if fn then
            local t = debugprofilestop()
            xpcall(fn, geterrorhandler(), owner, event, ...)
            Perf:Add(event .. "  " .. OwnerName(owner), debugprofilestop() - t)
        end
    end
    depth = depth - 1
end

local function ProfUnit(owner, h, ev, ...)
    local t = debugprofilestop()
    xpcall(h, geterrorhandler(), owner, ev, ...)
    Perf:Add(ev .. "  " .. OwnerName(owner), debugprofilestop() - t)
end

-- hook = { start = fn, stop = fn } (start installs a timed wrapper, stop undoes it)
function Perf:AddHook(hook)
    self.hooks[#self.hooks + 1] = hook
    if self.active then pcall(hook.start) end
end

-- time tbl[key] (method or plain function) under label while profiling
function Perf:Wrap(tbl, key, label)
    local orig
    self:AddHook({
        start = function()
            orig = tbl[key]
            if type(orig) ~= "function" then orig = nil return end
            local f = orig
            tbl[key] = function(...)
                local t = debugprofilestop()
                local a, b, c, d = f(...)
                Perf:Add(label, debugprofilestop() - t)
                return a, b, c, d
            end
        end,
        stop = function()
            if orig then tbl[key] = orig end
            orig = nil
        end,
    })
end

function Perf:Start()
    if self.active then return end
    self.active = true
    self.data = {}
    self.started = debugprofilestop()
    EventDispatch, CallUnit = ProfDispatch, ProfUnit
    for _, h in ipairs(self.hooks) do pcall(h.start) end
end

function Perf:Stop()
    if not self.active then return end
    self.active = false
    EventDispatch, CallUnit = Dispatch, UnitDispatch
    for _, h in ipairs(self.hooks) do pcall(h.stop) end
end

function Perf:Report(limit)
    local rows = {}
    for k, e in pairs(self.data) do rows[#rows + 1] = { k, e } end
    table.sort(rows, function(a, b) return a[2].total > b[2].total end)
    local secs = (debugprofilestop() - (self.started or 0)) / 1000
    GUI:Print(("Profile over %.1f s (total ms / calls / max ms):"):format(secs))
    for i = 1, math.min(limit, #rows) do
        local k, e = rows[i][1], rows[i][2]
        GUI:Print(("%2d. %7.1f  %6d  %6.2f  %s"):format(i, e.total, e.calls, e.max, k))
    end
    if #rows == 0 then GUI:Print("Nothing measured.") end
end

function Perf:Toggle()
    if self.active then
        self:Stop()
        self:Report(15)
    else
        self:Start()
        GUI:Print("Profiling started. Run |cFF30D1FF/gui2 perf|r again to stop and see the top 15.")
    end
end
