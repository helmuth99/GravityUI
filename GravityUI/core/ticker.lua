-------------------------------------------------------------------------------
--- GravityUI Shared Ticker
---
--- One OnUpdate frame serves every subscriber. The frame is only shown while
--- at least one subscriber exists, so an idle UI costs no OnUpdate calls.
---
--- API (unchanged for all callers):
---     ns.Tick.Add(key, fn [, interval])  -- subscribe / replace (idempotent)
---                                         -- interval nil = every frame,
---                                         -- otherwise fn runs once the
---                                         -- accumulated time reaches it
---     ns.Tick.Remove(key)                 -- unsubscribe (unknown key = no-op)
---     ns.Tick.Has(key)                    -- true while subscribed
---     ns.Tick.Count()                     -- number of subscribers
---     ns.Tick.ListKeys()                  -- sorted copy of all keys
---     ns.Tick.SetProfiler(hook)           -- hook(key, fn, dt) wraps each call
---     ns.Tick.NewDriver([frame])          -- separate driver with the same API
---     ns.Tick.NewAnimTicker(fn, interval [, frame])
---         -- fixed-interval ticker on an AnimationGroup (no Lua between
---         -- ticks); returns { Start, Stop, IsPlaying }. Returning false
---         -- from fn stops the ticker.
---
--- fn receives dt: real seconds since its previous call. Subscribers may add
--- or remove keys (including their own) from inside a callback; additions
--- take effect on the next frame. An error in one subscriber is reported and
--- does not stop the others.
-------------------------------------------------------------------------------

local ADDON_NAME, ns = ...

local Tick = {}
ns.Tick = Tick

local pairs, pcall, type, sort, wipe = pairs, pcall, type, table.sort, wipe

local function Report(err)
    local handler = geterrorhandler and geterrorhandler()
    if handler then handler(err) end
end

-------------------------------------------------------------------------------
-- Driver
-------------------------------------------------------------------------------
local function NewDriver(frame)
    frame = frame or CreateFrame("Frame")
    frame:Hide()

    local entries = {}     -- key -> { fn = f, every = seconds|nil, waited = s }
    local keys = {}        -- dispatch list, rebuilt when membership changes
    local stale = false
    local size = 0
    local profiler

    local function RebuildKeys()
        wipe(keys)
        for key in pairs(entries) do keys[#keys + 1] = key end
        stale = false
    end

    local function Call(key, fn, dt)
        local ok, err
        if profiler then
            ok, err = pcall(profiler, key, fn, dt)
        else
            ok, err = pcall(fn, dt)
        end
        if not ok then Report(err) end
    end

    frame:SetScript("OnUpdate", function(self, elapsed)
        if stale then RebuildKeys() end
        for i = 1, #keys do
            local key = keys[i]
            local e = entries[key]          -- nil if removed this frame
            if e then
                if e.every then
                    local waited = e.waited + elapsed
                    if waited >= e.every then
                        e.waited = 0
                        Call(key, e.fn, waited)
                    else
                        e.waited = waited
                    end
                else
                    Call(key, e.fn, elapsed)
                end
            end
        end
        if size == 0 then self:Hide() end
    end)

    local driver = {}

    function driver.Add(key, fn, interval)
        if key == nil or type(fn) ~= "function" then return end
        if not entries[key] then
            size = size + 1
            stale = true
        end
        entries[key] = {
            fn = fn,
            every = (type(interval) == "number" and interval > 0) and interval or nil,
            waited = 0,
        }
        frame:Show()
    end

    function driver.Remove(key)
        if key == nil or not entries[key] then return end
        entries[key] = nil
        size = size - 1
        stale = true
        if size == 0 then frame:Hide() end
    end

    function driver.Has(key)
        return key ~= nil and entries[key] ~= nil
    end

    function driver.Count()
        return size
    end

    function driver.SetProfiler(hook)
        profiler = (type(hook) == "function") and hook or nil
    end

    function driver.ListKeys()
        local out = {}
        for key in pairs(entries) do out[#out + 1] = tostring(key) end
        sort(out)
        return out
    end

    return driver
end

Tick.NewDriver = NewDriver

-------------------------------------------------------------------------------
-- Fixed-interval ticker driven by an AnimationGroup loop
-------------------------------------------------------------------------------
function Tick.NewAnimTicker(fn, interval, frame)
    local host = frame or CreateFrame("Frame")
    local group = host:CreateAnimationGroup()
    group:SetLooping("REPEAT")
    local step = group:CreateAnimation("Animation")
    step:SetDuration((type(interval) == "number" and interval > 0) and interval or 1)

    group:SetScript("OnLoop", function()
        local ok, result = pcall(fn)
        if not ok then
            Report(result)
        elseif result == false then
            group:Stop()
        end
    end)

    return {
        Start = function() if not group:IsPlaying() then group:Play() end end,
        Stop = function() group:Stop() end,
        IsPlaying = function() return group:IsPlaying() end,
    }
end

-------------------------------------------------------------------------------
-- Shared default driver
-------------------------------------------------------------------------------
local shared = NewDriver(CreateFrame("Frame"))

Tick.Add         = shared.Add
Tick.Remove      = shared.Remove
Tick.Has         = shared.Has
Tick.Count       = shared.Count
Tick.SetProfiler = shared.SetProfiler
Tick.ListKeys    = shared.ListKeys
