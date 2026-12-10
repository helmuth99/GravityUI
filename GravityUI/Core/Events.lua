-------------------------------------------------------------------------------
-- GravityUI - Events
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
    -- error handler fetched once per dispatch instead of once per owner
    -- (it only changes when an addon calls seterrorhandler, practically never)
    local onError = geterrorhandler()
    for i = 1, n do
        local owner = snap[i]
        snap[i] = nil
        local fn = list[owner]
        if type(fn) == "string" then fn = owner[fn] end
        if fn then
            xpcall(fn, onError, owner, ...)
        end
    end
    depth = depth - 1
end

-------------------------------------------------------------------------------
-- Game events
-------------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local eventHandlers = {}   -- [event] = { [owner] = handler }

-- swapped by GUI.Perf (/gui perf): no per-call check while profiling is off
local EventDispatch = Dispatch
local function UnitDispatch(owner, h, ev, ...)
    xpcall(h, geterrorhandler(), owner, ev, ...)
end
local CallUnit = UnitDispatch

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = eventHandlers[event]
    if list then EventDispatch(list, event, ...) end
end)

-- where a non-module owner first registered (file:line), for /gui perf
-- labels; captured once per owner, registration is rare (load time)
local regSite = setmetatable({}, { __mode = "k" })
local function NoteSite(owner)
    if type(owner) ~= "table" or regSite[owner] or type(rawget(owner, "name")) == "string" then return end
    if not debugstack then return end
    local stack = debugstack(3, 4, 0) or ""
    for line in stack:gmatch("[^\n]+") do
        local file, ln = line:match("([%w_%-]+/[%w_%-]+)%.lua%\"?%]?:(%d+)")
        if not file then file, ln = line:match("([%w_%-]+)%.lua%\"?%]?:(%d+)") end
        if file and not file:find("Events$") and not file:find("Modules$") then
            regSite[owner] = file .. ".lua:" .. ln
            return
        end
    end
    regSite[owner] = false
end

-- WoW Forever lacks some Retail events (Mythic+, Delves, ...): registering an
-- unknown event is an error, so they are skipped there. Retail: unchanged.
local function EventMissing(event)
    if not GUI.isForever then return false end
    local EU = rawget(_G, "C_EventUtils")
    if EU and EU.IsEventValid then
        local ok, valid = pcall(EU.IsEventValid, event)
        if ok then return not valid end
    end
    return false
end
GUI.EventMissing = EventMissing

function GUI:RegisterEvent(event, owner, handler)
    local list = eventHandlers[event]
    if not list then
        if EventMissing(event) then return end
        -- an unknown event (removed by a patch) must not leave a dead entry
        -- behind: UnregisterAllEvents would error on it later
        local ok, err = pcall(eventFrame.RegisterEvent, eventFrame, event)
        if not ok then
            geterrorhandler()(err)
            return
        end
        list = {}
        eventHandlers[event] = list
    end
    list[owner] = handler or event
    NoteSite(owner)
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
    if EventMissing(event) then return end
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
    NoteSite(owner)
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

function GUI:UnregisterAllUnitEvents(owner)
    local f = unitFrames[owner]
    if f then
        f:UnregisterAllEvents()
        wipe(f.handlers)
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
-- Profiling engine (window: Core/Profiler.lua, /gui perf)
-- Time per event + owner in the shared dispatchers, plus registered hot
-- functions (e.g. the nameplate callbacks). Starting swaps the dispatch
-- functions / wraps the hooks; stopping restores the originals, so there is
-- no overhead at all while nothing is measured.
-- Nested samples (a hook inside a measured event) are listed, but only
-- top-level samples count for the totals, the module sums and the frame peak.
-------------------------------------------------------------------------------
local Perf = { active = false, data = {}, owners = {}, hooks = {}, startedAt = 0, stoppedAt = 0 }
GUI.Perf = Perf

local mdepth = 0                      -- measurement nesting
local curFrame, curSum = nil, 0       -- per-frame sum of top-level samples
local GetTime = GetTime

local function Sample(e, ms, top)
    e.total = e.total + ms
    e.calls = e.calls + 1
    if ms > e.max then e.max = ms end
    if top then
        e.top = e.top + ms
        e.topCalls = e.topCalls + 1
        Perf.topTotal = Perf.topTotal + ms
        local now = GetTime()
        if now ~= curFrame then
            curFrame, curSum = now, 0
        end
        curSum = curSum + ms
        if curSum > Perf.peakFrame then Perf.peakFrame = curSum end
    end
end

local function NewEntry(module)
    return { total = 0, calls = 0, max = 0, top = 0, topCalls = 0, module = module }
end

-- hook samples (string label, module known up front)
function Perf:Add(key, ms, top, module)
    local e = self.data[key]
    if not e then
        e = NewEntry(module)
        self.data[key] = e
    end
    Sample(e, ms, top ~= false)
end

-- dispatcher samples: keyed by event + owner object (no string work per call)
local function AddOwner(event, owner, ms, top)
    local byEv = Perf.owners[event]
    if not byEv then
        byEv = {}
        Perf.owners[event] = byEv
    end
    local e = byEv[owner]
    if not e then
        e = NewEntry(nil)
        byEv[owner] = e
    end
    Sample(e, ms, top)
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
    local onError = geterrorhandler()
    for i = 1, n do
        local owner = snap[i]
        snap[i] = nil
        local fn = list[owner]
        if type(fn) == "string" then fn = owner[fn] end
        if fn then
            local top = mdepth == 0
            mdepth = mdepth + 1
            local t = debugprofilestop()
            xpcall(fn, onError, owner, event, ...)
            local ms = debugprofilestop() - t
            mdepth = mdepth - 1
            AddOwner(event, owner, ms, top)
        end
    end
    depth = depth - 1
end

local function ProfUnit(owner, h, ev, ...)
    local top = mdepth == 0
    mdepth = mdepth + 1
    local t = debugprofilestop()
    xpcall(h, geterrorhandler(), owner, ev, ...)
    local ms = debugprofilestop() - t
    mdepth = mdepth - 1
    AddOwner(ev, owner, ms, top)
end

-- generic timed call for hooks: label / module fixed per hook
function Perf:Timed(label, module, f, ...)
    local top = mdepth == 0
    mdepth = mdepth + 1
    local t = debugprofilestop()
    local ok, a, b, c, d = pcall(f, ...)
    local ms = debugprofilestop() - t
    mdepth = mdepth - 1
    self:Add(label, ms, top, module)
    if not ok then error(a, 0) end
    return a, b, c, d
end

-- hook = { start = fn, stop = fn } (start installs a timed wrapper, stop undoes it)
function Perf:AddHook(hook)
    self.hooks[#self.hooks + 1] = hook
    if self.active then pcall(hook.start) end
end

-- time tbl[key] (method or plain function) under label while profiling
function Perf:Wrap(tbl, key, label, module)
    local orig
    self:AddHook({
        start = function()
            orig = tbl[key]
            if type(orig) ~= "function" then orig = nil return end
            local f = orig
            tbl[key] = function(...) return Perf:Timed(label, module, f, ...) end
        end,
        stop = function()
            if orig then tbl[key] = orig end
            orig = nil
        end,
    })
end

function Perf:Reset()
    self.data, self.owners = {}, {}
    self.topTotal, self.peakFrame = 0, 0
    curFrame, curSum = nil, 0
    self.startedAt = debugprofilestop()
    self.stoppedAt = self.startedAt
end
Perf.topTotal, Perf.peakFrame = 0, 0

function Perf:Start()
    if self.active then return end
    self:Reset()
    self.active = true
    mdepth = 0
    EventDispatch, CallUnit = ProfDispatch, ProfUnit
    for _, h in ipairs(self.hooks) do pcall(h.start) end
    GUI:Fire("PERF_STATE", true)
end

function Perf:Stop()
    if not self.active then return end
    self.active = false
    self.stoppedAt = debugprofilestop()
    EventDispatch, CallUnit = Dispatch, UnitDispatch
    for _, h in ipairs(self.hooks) do pcall(h.stop) end
    GUI:Fire("PERF_STATE", false)
end

-- measured time in ms (running or last run)
function Perf:Elapsed()
    return (self.active and debugprofilestop() or self.stoppedAt) - self.startedAt
end

-------------------------------------------------------------------------------
-- Readable names (resolved when the results are read, never while measuring):
-- module name > field path inside a module / GUI ("ActionBars.Dispatch") >
-- file of the first registration (Folder/File.lua:line) > address
-------------------------------------------------------------------------------
local function BuildFreshIndex()
    local index = {}
    local function Add(t, label, module)
        if type(t) == "table" and index[t] == nil then index[t] = { label, module } end
    end
    for name, m in pairs(GUI.modules or {}) do Add(m, name, name) end
    for name, m in pairs(GUI.modules or {}) do
        for k, v in pairs(m) do
            if type(k) == "string" and type(v) == "table" then
                Add(v, name .. "." .. k, name)
                for k2, v2 in pairs(v) do
                    if type(k2) == "string" and type(v2) == "table" then Add(v2, name .. "." .. k .. "." .. k2, name) end
                end
            end
        end
    end
    for k, v in pairs(GUI) do
        if type(k) == "string" and type(v) == "table" then Add(v, "GUI." .. k, "Core") end
    end
    return index
end

-- the index is rebuilt at most every 10 s (the monitor reads results every second)
local indexCache, indexAt = nil, 0
local function BuildIndex()
    local now = GetTime()
    if not indexCache or now - indexAt > 10 then
        indexCache, indexAt = BuildFreshIndex(), now
    end
    return indexCache
end

-- label, module of a dispatcher owner
local function OwnerInfo(owner, index)
    if type(owner) ~= "table" then return tostring(owner), "Other" end
    local n = rawget(owner, "name") or rawget(owner, "moduleName") or rawget(owner, "perfName")
    if type(n) == "string" then return n, n end
    local hit = index[owner]
    local site = regSite[owner]
    local module = hit and hit[2]
    if not module and site then
        local folder = site:match("^([%w_%-]+)/")
        module = folder or "Other"
    end
    local label = hit and hit[1]
    if label and site then label = label .. " (" .. site .. ")" end
    return label or site or tostring(owner), module or "Other"
end

-- every row: { name, module, total, calls, max, top }
function Perf:Rows()
    local rows = {}
    for k, e in pairs(self.data) do
        rows[#rows + 1] = { name = k, module = e.module or (k:match("^(%w+):") or "Other"),
                            total = e.total, calls = e.calls, max = e.max, top = e.top, topCalls = e.topCalls }
    end
    local index = BuildIndex()
    for event, byEv in pairs(self.owners) do
        for owner, e in pairs(byEv) do
            local label, module = OwnerInfo(owner, index)
            rows[#rows + 1] = { name = event .. "  " .. label, module = module,
                                total = e.total, calls = e.calls, max = e.max, top = e.top, topCalls = e.topCalls }
        end
    end
    return rows
end

-- sums per module (top-level time only, so nested hooks don't count twice)
function Perf:ModuleRows()
    local by, out = {}, {}
    for _, r in ipairs(self:Rows()) do
        local m = by[r.module]
        if not m then
            m = { name = r.module, module = r.module, total = 0, calls = 0, max = 0, top = 0 }
            by[r.module] = m
            out[#out + 1] = m
        end
        m.total = m.total + r.top
        m.top = m.top + r.top
        if r.topCalls > 0 then
            m.calls = m.calls + r.topCalls
            if r.max > m.max then m.max = r.max end
        end
    end
    return out
end

function Perf:Report(limit)
    local rows = self:Rows()
    table.sort(rows, function(a, b) return a.total > b.total end)
    local secs = self:Elapsed() / 1000
    GUI:Print(("Profile over %.1f s, %.1f ms total (total ms / calls / max ms):"):format(secs, self.topTotal))
    for i = 1, math.min(limit, #rows) do
        local r = rows[i]
        GUI:Print(("%2d. %7.1f  %6d  %6.2f  %s"):format(i, r.total, r.calls, r.max, r.name))
    end
    if #rows == 0 then GUI:Print("Nothing measured.") end
end

function Perf:Toggle()
    if self.active then
        self:Stop()
        self:Report(15)
    else
        self:Start()
        GUI:Print("Profiling started. Run |cFF30D1FF" .. GUI.slash .. " perf stop|r to stop and see the top 15.")
    end
end
