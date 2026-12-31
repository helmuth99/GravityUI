-------------------------------------------------------------------------------
-- GravityUI - Error capture (engine of the Error Catcher module)
--
-- Loaded as the very FIRST file of the addon (before the libraries), so
-- GravityUI's own load errors are caught too. Errors of addons that load
-- before GravityUI happen before this file runs and can't be caught here
-- (BugGrabber, which loads first as "!BugGrabber", does see them - see below).
--
-- Sources
--   * Lua errors: seterrorhandler. The previous handler is kept:
--       - Blizzard's own (the ScriptErrorsFrame) only runs while the option
--         "Also show Blizzard's error frame" is on (and the game's own
--         "Display Lua errors" setting decides whether it shows up),
--       - a handler of another addon is always called after us,
--       - while the module is off every error goes straight on.
--   * ADDON_ACTION_BLOCKED / ADDON_ACTION_FORBIDDEN (addon + function) and,
--     optional, LUA_WARNING. Blizzard's own reactions stay untouched (no
--     Blizzard frame is changed, no event is taken away from it).
--
-- BugGrabber: when it is loaded we do NOT capture ourselves. It locks
-- seterrorhandler and handles the blocked events; fighting it would cost
-- errors on both sides. Instead its errors are taken over:
--   * its current session at login (holds even errors from before GravityUI
--     loaded) and
--   * every new one from its "BugGrabber.BugGrabbed" EventRegistry callback
--     (BugGrabber:GetErrorByID). Old builds with CallbackHandler
--     ("BugGrabber_BugGrabbed") work as well.
-- We then count as an error display (EventRegistry "BugGrabber.DisplayRegistered",
-- the signal BugSack sends), so BugGrabber skips its own chat line.
-- An embedded BugGrabber that loads later is picked up on ADDON_LOADED.
--
-- The handler only stores: no frames, no UI work, a recursion guard, a flood
-- limit (new entries per second; after that repeats are only counted),
-- secret values replaced by "<secret>", texts cut to a sane length. The UI
-- hears about it one frame later: GUI:Fire("ERRORCATCHER_CHANGED", hadNew).
--
-- Storage: GravityUIDB.global.errors (oldest first, at most MAX_ENTRIES),
-- global.errorSession (+1 per login / reload). Entry:
--   { kind = "error"|"blocked"|"forbidden"|"warning", msg, stack, locals,
--     addon, gui (true = GravityUI is involved), count, time, last, session,
--     game, ver, new (not seen yet, current session only) }
-- Until the SavedVariables exist (ADDON_LOADED -> EC:AttachDB from Boot)
-- the entries wait in a buffer.
-------------------------------------------------------------------------------
local ADDON_NAME, GUI = ...

local type, tostring, pcall, ipairs, pairs, select = type, tostring, pcall, ipairs, pairs, select
local GetTime, time, min, tremove, wipe = GetTime, time, math.min, table.remove, wipe
local debugstack, debuglocals, geterrorhandler = debugstack, debuglocals, geterrorhandler
local issecret = issecretvalue or function() return false end

local MAX_ENTRIES = 200
local MSG_MAX, STACK_MAX, LOCALS_MAX = 2000, 4000, 3000
local RATE, BURST = 5, 10           -- new entries per second (token bucket)
local SECRET = "<secret>"

local EC = {
    MAX_ENTRIES = MAX_ENTRIES,
    session   = 0,                  -- 0 until the SavedVariables are attached
    newCount  = 0,                  -- unseen entries of this session
    newGui    = 0,                  -- ... of them with GravityUI involved
    dropped   = 0,                  -- errors not stored this session (flood)
    capturing = true,               -- false while the module is off
    installed = false,              -- our handler was set
    bridged   = false,              -- taking BugGrabber's errors
}
GUI.ErrorCapture = EC

local buffer = {}                   -- entries before AttachDB
local index = {}                    -- [msg .. "\n" .. first stack line] = entry (this session)
local byMsg = {}                    -- [msg] = entry (this session; flood fallback)
local keyOf = setmetatable({}, { __mode = "k" })
local pendingForward = {}           -- Lua errors for Blizzard's frame, decided at AttachDB

local function List() return EC.entries or buffer end

-------------------------------------------------------------------------------
-- Text helpers (everything stored is a plain string)
-------------------------------------------------------------------------------
local function Plain(v)
    if v == nil then return nil end
    if issecret(v) then return SECRET end
    if type(v) == "string" then return v end
    local ok, s = pcall(tostring, v)
    if not ok or issecret(s) or type(s) ~= "string" then return "<?>" end
    return s
end

-- cut at a line end when one is close, mark the cut
local function Cut(s, max)
    if type(s) ~= "string" or #s <= max then return s end
    local cut = s:sub(1, max)
    local nl = cut:match(".*()\n")
    if nl and nl > max * 0.6 then cut = cut:sub(1, nl - 1) end
    return cut .. "\n..."
end

local OWN = { "AddOns/" .. ADDON_NAME .. "/", "AddOns\\" .. ADDON_NAME .. "\\",
              "/" .. ADDON_NAME .. "/", "\\" .. ADDON_NAME .. "\\" }
local function Mentions(s)
    if type(s) ~= "string" then return false end
    for _, p in ipairs(OWN) do
        if s:find(p, 1, true) then return true end
    end
    return false
end
EC.Mentions = Mentions

-- first addon folder in a text (Blizzard_* only when nothing else is there)
local function AddonOf(s)
    if type(s) ~= "string" then return nil end
    local first
    for name in s:gmatch("AddOns[/\\]([^/\\%]\"\n]+)[/\\]") do
        if not name:find("^Blizzard_") then return name end
        first = first or name
    end
    return first
end
EC.AddonOf = AddonOf

-- leading C frames ("[C]: in function 'error'") and our own frames are no
-- error site: dropped, the count of dropped lines is returned (stack levels)
local function SkipFrames(stack)
    local dropped = 0
    for _ = 1, 6 do
        local line, rest = stack:match("^([^\n]*)\n?(.*)$")
        if not line or line == "" then break end
        if line:find("^%[C%]") or line:find('^%[string "=%[C%]"%]') or line:find("ErrorCapture%.lua") then
            stack, dropped = rest, dropped + 1
        else
            break
        end
    end
    return stack, dropped
end

local function FirstLine(s)
    if type(s) ~= "string" then return "" end
    return s:match("^[^\n]*") or ""
end

local gameVersion
local function GameVersion()
    if not gameVersion then
        local v, b = GetBuildInfo()
        gameVersion = tostring(v or "?") .. " (" .. tostring(b or "?") .. ")"
    end
    return gameVersion
end

-------------------------------------------------------------------------------
-- Change notification (one frame later, never inside the handler)
-------------------------------------------------------------------------------
local flushPending, flushNew = false, false
local function Flush()
    flushPending = false
    local hadNew = flushNew
    flushNew = false
    if GUI.Fire then GUI:Fire("ERRORCATCHER_CHANGED", hadNew) end
end

local function Changed(isNew)
    if isNew then flushNew = true end
    if flushPending then return end
    flushPending = true
    C_Timer.After(0, Flush)
end
EC.Changed = Changed

-------------------------------------------------------------------------------
-- Store
-------------------------------------------------------------------------------
local function Unindex(e)
    local k = keyOf[e]
    if k and index[k] == e then index[k] = nil end
    if e.msg and byMsg[e.msg] == e then byMsg[e.msg] = nil end
end

local function Index(e)
    local k = (e.msg or "") .. "\n" .. FirstLine(e.stack)
    keyOf[e] = k
    index[k] = e
    if e.msg and not byMsg[e.msg] then byMsg[e.msg] = e end
end

local function Trim(list)
    while #list > MAX_ENTRIES do
        Unindex(list[1])
        tremove(list, 1)
    end
end

function EC:Recount()
    local n, g = 0, 0
    for _, e in ipairs(List()) do
        if e.new and e.session == self.session then
            n = n + 1
            if e.gui then g = g + 1 end
        end
    end
    self.newCount, self.newGui = n, g
end

function EC:Reindex()
    wipe(index)
    wipe(byMsg)
    for _, e in ipairs(List()) do
        if e.session == self.session then Index(e) end
    end
end

-- kind, raw message, stack, locals (strings or nil), addon name of a blocked
-- action, how often (imports), time of the first occurrence (imports),
-- flooded = no new entry allowed, only repeats count
local function Record(kind, rawMsg, stack, locals, actionAddon, count, when, flooded)
    local msg = Cut(Plain(rawMsg) or "?", MSG_MAX)
    stack = Cut(Plain(stack), STACK_MAX)
    if stack == "" then stack = nil end
    locals = Cut(Plain(locals), LOCALS_MAX)
    if locals == "" then locals = nil end
    count = count or 1
    local now = time()
    local e = index[msg .. "\n" .. FirstLine(stack)] or (flooded and byMsg[msg]) or nil
    if e then
        e.count = (tonumber(e.count) or 1) + count
        e.last = now
        if not e.stack and stack then e.stack, e.locals = stack, locals end
        Changed(false)
        return e
    end
    if flooded then
        EC.dropped = EC.dropped + 1
        Changed(false)
        return nil
    end
    actionAddon = Plain(actionAddon)
    local gui = (actionAddon == ADDON_NAME) or Mentions(msg) or Mentions(stack)
    e = {
        kind = kind, msg = msg, stack = stack, locals = locals,
        addon = actionAddon or AddonOf(msg) or AddonOf(stack) or (gui and ADDON_NAME) or nil,
        gui = gui or nil, count = count, time = when or now, last = now,
        session = EC.session, game = GameVersion(), ver = GUI.version, new = true,
    }
    local list = List()
    list[#list + 1] = e
    Index(e)
    if EC.entries then Trim(list) end
    EC.newCount = EC.newCount + 1
    if gui then EC.newGui = EC.newGui + 1 end
    Changed(true)
    return e
end

local tokens, lastToken = BURST, GetTime()
local function Allowed()
    local now = GetTime()
    tokens = min(BURST, tokens + (now - lastToken) * RATE)
    lastToken = now
    if tokens >= 1 then
        tokens = tokens - 1
        return true
    end
    return false
end

-------------------------------------------------------------------------------
-- Settings (global.errorcatcher, registered by the module; nil before the DB)
-------------------------------------------------------------------------------
local function Setting(key)
    local s = EC.settings
    if not s then return nil end
    return s[key]
end

-------------------------------------------------------------------------------
-- Lua error handler
-------------------------------------------------------------------------------
-- Blizzard's own handler? Known names first, otherwise one look through the
-- secure globals (only an untainted Blizzard global can hold it).
local function IsBlizzardHandler(fn)
    if type(fn) ~= "function" then return false end
    for _, name in ipairs({ "HandleLuaError", "_ERRORMESSAGE", "ErrorHandler", "ScriptErrorsFrame_OnError" }) do
        if rawget(_G, name) == fn then return true end
    end
    if issecurevariable then
        local ok, res = pcall(function()
            for k, v in pairs(_G) do
                if type(k) == "string" and type(v) == "function" and v == fn then
                    return issecurevariable(_G, k) and true or false
                end
            end
            return false
        end)
        return (ok and res) and true or false
    end
    return false
end

local busyAt = nil

local function Forward(msg, ...)
    local prev = EC.prev
    if type(prev) ~= "function" then return end
    if EC.prevIsBlizzard and EC.capturing then
        if not EC.settings then
            -- before the SavedVariables: decided in AttachDB
            if #pendingForward < 20 then pendingForward[#pendingForward + 1] = msg end
            return
        end
        if not Setting("blizzardFrame") then return end
    end
    prev(msg, ...)
end

local function Handler(msg, ...)
    -- recursion guard: an error raised while we store one is ignored (a
    -- flag left over from a broken call is ignored on the next frame)
    local now = GetTime()
    if EC.capturing and not EC.bridged and busyAt ~= now then
        busyAt = now
        local stack, locals, flooded
        -- stack levels count from this function (1 = Handler): taken right here
        local m = Plain(msg)
        m = m and Cut(m, MSG_MAX)
        if m and byMsg[m] then
            -- message known this session: a short stack tells whether it is a
            -- repeat, which is only counted (no token, no locals)
            stack = debugstack and debugstack(2, 4, 0)
            if type(stack) == "string" and not issecret(stack) then stack = SkipFrames(stack) else stack = nil end
            if index[m .. "\n" .. FirstLine(stack)] then
                flooded = true
            else
                stack = nil
            end
        end
        if not flooded then
            flooded = not Allowed()
            if not flooded then
                stack = debugstack and debugstack(2)
                local dropped = 0
                if type(stack) == "string" and not issecret(stack) then stack, dropped = SkipFrames(stack) end
                if debuglocals then locals = debuglocals(2 + dropped) end
            end
        end
        pcall(Record, "error", msg, stack, locals, nil, nil, nil, flooded)
        busyAt = nil
    end
    Forward(msg, ...)
end
EC.Handler = Handler

-------------------------------------------------------------------------------
-- BugGrabber bridge
-------------------------------------------------------------------------------
local function BugGrabber()
    local bg = rawget(_G, "BugGrabber")
    if type(bg) == "table" and (bg.GetDB or bg.RegisterCallback) then return bg end
    return nil
end
EC.BugGrabber = BugGrabber

-- a BugGrabber error object -> our entry
local function FromBG(err, count)
    if type(err) ~= "table" then return end
    local msg = err.message
    if type(msg) ~= "string" or issecret(msg) then return end
    local kind, actionAddon = "error", nil
    if msg:find("^LUA_WARNING:") then
        if not Setting("warnings") then return end
        kind = "warning"
    else
        local ev = msg:match("^%[(ADDON_ACTION_%u+)%]")
        if ev then
            kind = (ev == "ADDON_ACTION_FORBIDDEN") and "forbidden" or "blocked"
            actionAddon = msg:match("'([^']+)'")
        end
    end
    local stack, locals = err.stack, err.locals
    if type(stack) ~= "string" then stack = nil end
    if type(locals) ~= "string" then locals = nil end
    pcall(Record, kind, msg, stack, locals, actionAddon, count, tonumber(err.time))
end

local function OnBugGrabbed(_, id)
    if not (EC.bridged and EC.capturing) then return end
    local bg = BugGrabber()
    if not (bg and bg.GetErrorByID) then return end
    local ok, err = pcall(bg.GetErrorByID, bg, id)
    if ok then FromBG(err, 1) end
end

local function OnBugGrabbedOld(_, err)
    if EC.bridged and EC.capturing then FromBG(err, 1) end
end

-- start taking BugGrabber's errors (needs the SavedVariables and the module on)
function EC:Bridge()
    local bg = BugGrabber()
    if not bg or not self.entries or not self.capturing then return false end
    if self.bridged then return true end
    self.bridged = true
    self:Uninstall()            -- our handler steps back (BugGrabber owns it)
    -- its errors of this session so far (also those from before we loaded)
    local okDB, db = pcall(function() return bg:GetDB() end)
    local okS, session = pcall(function() return bg:GetSessionId() end)
    if okDB and type(db) == "table" and okS and session then
        for _, err in ipairs(db) do
            if type(err) == "table" and err.session == session then
                FromBG(err, tonumber(err.counter) or 1)
            end
        end
    end
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("BugGrabber.BugGrabbed", OnBugGrabbed, EC)
        if EventRegistry.TriggerEvent then EventRegistry:TriggerEvent("BugGrabber.DisplayRegistered") end
    end
    if bg.RegisterCallback then
        pcall(bg.RegisterCallback, EC, "BugGrabber_BugGrabbed", OnBugGrabbedOld)
    end
    Changed(false)
    return true
end

function EC:Unbridge()
    if not self.bridged then return end
    self.bridged = false
    if EventRegistry and EventRegistry.UnregisterCallback then
        pcall(EventRegistry.UnregisterCallback, EventRegistry, "BugGrabber.BugGrabbed", EC)
    end
    local bg = BugGrabber()
    if bg and bg.UnregisterCallback then pcall(bg.UnregisterCallback, EC, "BugGrabber_BugGrabbed") end
end

-------------------------------------------------------------------------------
-- Install / uninstall our own handler
-------------------------------------------------------------------------------
function EC:Install()
    if self.bridged or BugGrabber() then return end
    local cur = geterrorhandler()
    if cur ~= Handler then
        self.prev = cur
        self.prevIsBlizzard = IsBlizzardHandler(cur)
        seterrorhandler(Handler)
    end
    self.installed = true
end

-- back to the previous handler when nobody replaced ours in between;
-- otherwise ours stays in the chain and only passes errors on
function EC:Uninstall()
    if not self.installed then return end
    self.installed = false
    if geterrorhandler() == Handler and type(self.prev) == "function" then
        seterrorhandler(self.prev)
    end
end

-------------------------------------------------------------------------------
-- Events (own frame, registered right away)
-------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_ACTION_BLOCKED")
ev:RegisterEvent("ADDON_ACTION_FORBIDDEN")
ev:RegisterEvent("LUA_WARNING")
ev:RegisterEvent("ADDON_LOADED")

local ACTION_TEXT = "[%s] AddOn '%s' tried to call the protected function '%s'."

ev:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        -- an embedded BugGrabber that loads after us
        if not EC.bridged and EC.entries and EC.capturing and BugGrabber() then EC:Bridge() end
        return
    end
    -- BugGrabber handles these itself (taken over in Bridge, also before it runs)
    if not EC.capturing or EC.bridged or BugGrabber() then return end
    if event == "LUA_WARNING" then
        if EC.settings and not Setting("warnings") then return end
        -- payload changed over the years (type + text / text): last string wins
        local text
        for i = select("#", ...), 1, -1 do
            local v = select(i, ...)
            if type(v) == "string" or issecret(v) then text = v break end
        end
        text = Plain(text) or ""
        pcall(Record, "warning", "LUA_WARNING: " .. text, nil, nil, nil, nil, nil, not Allowed())
        return
    end
    local addon, func = ...
    addon, func = Plain(addon), Plain(func)
    if not addon or addon == "" then addon = "<name>" end
    if not func or func == "" then func = "<func>" end
    pcall(Record, event == "ADDON_ACTION_FORBIDDEN" and "forbidden" or "blocked",
        ACTION_TEXT:format(event, addon, func), nil, nil, addon, nil, nil, not Allowed())
end)

-- capture from the first line on (BugGrabber: taken over at AttachDB)
EC:Install()

-------------------------------------------------------------------------------
-- SavedVariables (called from Boot right after GUI:InitDB)
-------------------------------------------------------------------------------
function EC:AttachDB()
    local g = GUI.db.global
    if type(g.errors) ~= "table" then g.errors = {} end
    g.errorSession = (tonumber(g.errorSession) or 0) + 1
    self.session = g.errorSession
    self.settings = type(g.errorcatcher) == "table" and g.errorcatcher or {}
    local list = g.errors
    -- entries of earlier sessions are no longer "new"; broken ones are dropped
    for i = #list, 1, -1 do
        local e = list[i]
        if type(e) ~= "table" or type(e.msg) ~= "string" then
            tremove(list, i)
        else
            e.new = nil
        end
    end

    local m = GUI.GetModule and GUI:GetModule("ErrorCatcher")
    local on = m and m:IsEnabledInProfile()
    if not on then
        -- module off: nothing is kept, Blizzard gets what we held back
        self.capturing = false
        self:Uninstall()
        if self.prevIsBlizzard and type(self.prev) == "function" then
            for _, msg in ipairs(pendingForward) do pcall(self.prev, msg) end
        end
        wipe(pendingForward)
        wipe(buffer)
        self.entries = list
        self:Reindex()
        self:Recount()
        return
    end

    for _, e in ipairs(buffer) do
        if e.kind ~= "warning" or self.settings.warnings then
            e.session = self.session
            e.ver = e.ver or GUI.version
            list[#list + 1] = e
        end
    end
    wipe(buffer)
    self.entries = list
    Trim(list)
    self:Reindex()
    self:Recount()
    if self.settings.blizzardFrame and self.prevIsBlizzard and type(self.prev) == "function" then
        for _, msg in ipairs(pendingForward) do pcall(self.prev, msg) end
    end
    wipe(pendingForward)
    if BugGrabber() then self:Bridge() end
    Changed(self.newCount > 0)
end

-------------------------------------------------------------------------------
-- Module API
-------------------------------------------------------------------------------
-- module switched on / off (live)
function EC:Enable()
    self.capturing = true
    if not self.entries then return end
    if BugGrabber() then self:Bridge() else self:Install() end
    Changed(false)
end

function EC:Disable()
    self.capturing = false
    self:Unbridge()
    self:Uninstall()
    Changed(false)
end

-- "own" = our handler, "buggrabber" = errors come from BugGrabber,
-- "off" = module off / nothing captured
function EC:Mode()
    if not self.capturing then return "off" end
    if self.bridged then return "buggrabber" end
    if self.installed then return "own" end
    return "off"
end

-- is our handler still the active one? (another addon may have replaced it)
function EC:HandlerActive()
    return geterrorhandler() == Handler
end

function EC:Entries() return List() end

function EC:SessionCount(gui)
    local n = 0
    for _, e in ipairs(List()) do
        if e.session == self.session and (gui == nil or (e.gui and true or false) == gui) then n = n + 1 end
    end
    return n
end

function EC:MarkSeen()
    local any = false
    for _, e in ipairs(List()) do
        if e.new then
            e.new = nil
            any = true
        end
    end
    self.newCount, self.newGui = 0, 0
    if any then Changed(false) end
end

-- delete the entries pred(e) is true for (no pred: all)
function EC:Clear(pred)
    local list = List()
    for i = #list, 1, -1 do
        if not pred or pred(list[i]) then tremove(list, i) end
    end
    if not pred then self.dropped = 0 end
    self:Reindex()
    self:Recount()
    Changed(false)
end
