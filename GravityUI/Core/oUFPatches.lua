-------------------------------------------------------------------------------
-- GravityUI - oUF runtime patches
-- Libs\oUF is an unmodified upstream copy (the packager fetches the latest
-- tagged oUF on every release). Our adjustments live here and only use oUF's
-- public API: frame:RegisterEvent / frame:UnregisterEvent, the elements'
-- UpdateColor override and oUF:DisableBlizzard.
--
--   GUI.oUFPatch(frame)    from a style function; oUF runs the style before it
--                          enables the elements, so every element event goes
--                          through the frame's own RegisterEvent below
--
-- Element flags (set by the style, read on every event, so they can change):
--   Health.skipHealthOnlyColor  pure health value events (UNIT_HEALTH,
--                               UNIT_MAXHEALTH, heal prediction, absorbs, max
--                               health modifiers) keep the bar color
--   Power.skipTickColor         power value ticks (UNIT_POWER_FREQUENT /
--                               UNIT_POWER_UPDATE) keep the bar color
-- A flag may also be a function(element, event, unit): true = keep the color
-- for this event (e.g. the unit frames repaint when a player died).
-- Connection, faction, flags, threat, display power, ForceUpdate and full
-- updates (UpdateAllElements) still repaint.
--
-- How: handlers of those events are registered wrapped (one wrapper per
-- handler, shared by all frames, so UnregisterEvent(event, func) finds it and
-- oUF's handler lists keep working). While a wrapper runs with the flag set,
-- element.UpdateColor is a no-op - oUF's ColorPath then paints nothing - and
-- gets its previous value (nil = oUF's own color function) back afterwards.
--
-- 12.2: oUF:DisableBlizzard("bossN") also takes Blizzard's compact boss frame
-- container (BossFrameContainer) out, the way oUF handles the classic boss
-- frames. Only a hook; nothing is written on Blizzard frames.
--
--   GUI.AuraCountFormatter122()  12.2: countFormatter for oUF's auras element
--                                (callers check GUI.is122; see below)
-------------------------------------------------------------------------------
local _, GUI = ...

local type, rawget, rawset, setmetatable = type, rawget, rawset, setmetatable
local pcall, geterrorhandler = pcall, geterrorhandler

local HEALTH_EVENTS = {
    UNIT_HEALTH = true, UNIT_MAXHEALTH = true, UNIT_HEAL_PREDICTION = true,
    UNIT_ABSORB_AMOUNT_CHANGED = true, UNIT_HEAL_ABSORB_AMOUNT_CHANGED = true,
    UNIT_MAX_HEALTH_MODIFIERS_CHANGED = true,
}
local POWER_EVENTS = { UNIT_POWER_FREQUENT = true, UNIT_POWER_UPDATE = true }

-- runs the handler; an error is reported but never leaves the no-op behind
local SafeCall = securecallfunction or function(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
end

local function NoColor() end

-- handler -> wrapper, per element kind ("kv": a wrapper lives as long as a
-- frame has it registered; it keeps its handler alive through the upvalue)
local wrappers = {
    Health = setmetatable({}, { __mode = "kv" }),
    Power  = setmetatable({}, { __mode = "kv" }),
}

local function NewWrapper(func, key, flag)
    return function(self, ...)
        local element = self[key]
        local skip = element and element[flag]
        if type(skip) == "function" then skip = skip(element, ...) end
        if not skip then return func(self, ...) end
        local prev = rawget(element, "UpdateColor")
        if prev == NoColor then return func(self, ...) end   -- nested: the outer call restores
        rawset(element, "UpdateColor", NoColor)
        SafeCall(func, self, ...)
        -- the handler may have set its own UpdateColor meanwhile: keep that
        if rawget(element, "UpdateColor") == NoColor then rawset(element, "UpdateColor", prev) end
    end
end

-- the function to hand to oUF for (event, func); create = false only looks up
local function Wrapped(event, func, create)
    if type(func) ~= "function" or type(event) ~= "string" then return func end
    local key, flag
    if HEALTH_EVENTS[event] then
        key, flag = "Health", "skipHealthOnlyColor"
    elseif POWER_EVENTS[event] then
        key, flag = "Power", "skipTickColor"
    else
        return func
    end
    local cache = wrappers[key]
    local w = cache[func]
    if not w and create then
        w = NewWrapper(func, key, flag)
        cache[func] = w
    end
    return w or func
end

local patched = setmetatable({}, { __mode = "k" })

function GUI.oUFPatch(frame)
    if type(frame) ~= "table" or patched[frame] then return end
    local register, unregister = frame.RegisterEvent, frame.UnregisterEvent
    if type(register) ~= "function" or type(unregister) ~= "function" then return end
    patched[frame] = true
    -- own methods on our oUF frame (instance fields win over oUF's metatable);
    -- unitless and anything else is passed through unchanged
    frame.RegisterEvent = function(self, event, func, ...)
        return register(self, event, Wrapped(event, func, true), ...)
    end
    frame.UnregisterEvent = function(self, event, func, ...)
        local w = Wrapped(event, func, false)
        local r = unregister(self, event, w, ...)
        -- a handler registered before the patch (unwrapped): remove that too
        if w ~= func then unregister(self, event, func, ...) end
        return r
    end
end

-------------------------------------------------------------------------------
-- 12.2: aura buttons (oUF auras element -> button:SetApplicationCount). Given
-- no formatter the 12.2 client writes an aura's count from 1 up (a "1" on
-- every aura that never stacks; live: from 2 up). A rule formatter writes
-- nothing below 2 and the count from 2 up, as live does; the count itself
-- stays on the C side. Built once; nil where the client refuses it (oUF's
-- bare registration then stands). This file loads before Core\Compat.lua:
-- only called at runtime, by callers behind GUI.is122.
-------------------------------------------------------------------------------
local countFormatter
function GUI.AuraCountFormatter122()
    if countFormatter == nil then
        countFormatter = false
        local SU, R = C_StringUtil, Enum and Enum.NumericRuleFormatRounding
        if SU and SU.CreateNumericRuleFormatter and R then
            local ok, f = pcall(SU.CreateNumericRuleFormatter)
            if ok and f and pcall(f.SetBreakpoints, f, {
                { threshold = 0, format = "" },
                { threshold = 2, format = "%d", step = 1, rounding = R.Down },
            }) then
                countFormatter = f
            end
        end
    end
    return countFormatter or nil
end

-------------------------------------------------------------------------------
-- 12.2: compact boss frame container (own Edit Mode system, shown instead of
-- the classic boss frames while the CVar useLegacyBossFrames is off). oUF
-- handles the classic ones in DisableBlizzard("bossN"), which only runs while
-- our boss frames are active (Unit Frames, or Party & Raid with "hide
-- Blizzard"); callers that keep Blizzard's frames swap DisableBlizzard out,
-- so this hook does not run for them either.
-------------------------------------------------------------------------------
local bossContainerDone = false

local function DisableBossContainer()
    local c = _G.BossFrameContainer
    if not c then return end
    c:UnregisterAllEvents()
    if c.SetRolesets then c:SetRolesets("alwaysBlocked") end
end

local oUF = GUI.oUF
if type(oUF) == "table" and type(oUF.DisableBlizzard) == "function" then
    hooksecurefunc(oUF, "DisableBlizzard", function(_, unit)
        if bossContainerDone or not GUI.is122 then return end
        if type(unit) ~= "string" or not unit:match("boss%d?$") then return end
        if not _G.BossFrameContainer then return end
        bossContainerDone = true
        if GUI.RunOOC then
            GUI:RunOOC(DisableBossContainer, "oUF-boss-container")
        elseif not InCombatLockdown() then
            DisableBossContainer()
        end
    end)
end
