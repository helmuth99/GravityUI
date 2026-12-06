-------------------------------------------------------------------------------
-- GravityUI v2 - Shared ticker
--
-- One hidden driver frame for every periodic update of the addon. It only
-- runs (is shown) while at least one subscriber exists.
--
--   GUI.Tick:Add("datapanels:fps", fn, 1)   -- fn(elapsed) about every second
--   GUI.Tick:Add(key, fn, interval, true)   -- same, plus one call right now
--   GUI.Tick:Remove(key)
--   GUI.Tick:Has(key) / GUI.Tick:Count()
--
-- Add is idempotent: adding an existing key replaces its function and
-- interval but keeps the time already accumulated. Keys are global strings;
-- prefix them with the owner ("minimap:clock"). Subscribers may add or remove
-- keys (including their own) while being called. Every call is protected:
-- an error is reported once per call and never stops the other subscribers.
-------------------------------------------------------------------------------
local _, GUI = ...

local pairs, next, type, xpcall, geterrorhandler = pairs, next, type, xpcall, geterrorhandler

local Tick = {}
GUI.Tick = Tick

local subs = {}       -- [key] = { fn, interval, acc }
local pending = {}    -- added while dispatching (new keys can't join a running pairs())
local count = 0
local dispatching = false

local driver = CreateFrame("Frame")
driver:Hide()

local function Call(sub, elapsed)
    xpcall(sub.fn, geterrorhandler(), elapsed)
end

local function Recount()
    local n = 0
    for _ in pairs(subs) do n = n + 1 end
    for k in pairs(pending) do
        if not subs[k] then n = n + 1 end
    end
    count = n
    driver:SetShown(n > 0)
end

driver:SetScript("OnUpdate", function(_, elapsed)
    dispatching = true
    for _, sub in pairs(subs) do
        sub.acc = sub.acc + elapsed
        if sub.acc >= sub.interval then
            local e = sub.acc
            sub.acc = 0
            Call(sub, e)
        end
    end
    dispatching = false
    if next(pending) then
        for k, sub in pairs(pending) do subs[k] = sub end
        wipe(pending)
        Recount()
    end
end)

function Tick:Add(key, fn, interval, fireNow)
    if type(key) ~= "string" or type(fn) ~= "function" then return end
    interval = tonumber(interval) or 1
    if interval < 0 then interval = 0 end
    local sub = subs[key] or pending[key]
    if sub then
        sub.fn, sub.interval = fn, interval
    else
        sub = { fn = fn, interval = interval, acc = 0 }
        if dispatching then pending[key] = sub else subs[key] = sub end
        Recount()
    end
    if fireNow then Call(sub, 0) end
end

function Tick:Remove(key)
    if subs[key] == nil and pending[key] == nil then return end
    subs[key] = nil          -- clearing an existing field is safe during pairs()
    pending[key] = nil
    Recount()
end

function Tick:Has(key)
    return (subs[key] or pending[key]) and true or false
end

function Tick:Count()
    return count
end
