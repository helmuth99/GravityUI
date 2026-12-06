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

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = eventHandlers[event]
    if list then Dispatch(list, event, ...) end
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
            if h then xpcall(h, geterrorhandler(), owner, ev, ...) end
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
