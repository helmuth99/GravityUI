-------------------------------------------------------------------------------
-- GravityUI - Mythic+: Timer
-- Keystone clock with chest thresholds (+3 / +2 / +1), deaths with time lost
-- (and who died), bosses with kill times and split comparison, enemy forces
-- with an optional "current pull" overlay.
--
-- Data: C_ChallengeMode (map, level, affixes, deaths, completion),
-- GetWorldElapsedTime (keystone world timer, extrapolated with GetTime when a
-- read is not plain), C_Scenario / C_ScenarioInfo (criteria, forces).
-- The current pull uses C_ScenarioInfo.GetUnitCriteriaProgressValues per
-- enemy nameplate: those values can be secret, so they are never added up in
-- Lua - each one feeds its own StatusBar chained onto the forces fill.
-------------------------------------------------------------------------------
local _, GUI = ...
local MP = GUI:GetModule("MythicPlus")
if not MP then return end

local U = GUI.Utils
local T = GUI.Theme
local Plain, PlainNumber, PlainString, Bool = MP.Plain, MP.PlainNumber, MP.PlainString, MP.Bool
local Clock = MP.Clock
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local TM = {}
MP.Timer = TM

local PAD = 12
local PERIL_AFFIX = 152          -- adds 90 s to the limit; thresholds keep their base
local PERIL_BONUS = 90
local DOT = "  \194\183  "

TM.FORMATS = {
    { value = "elapsed_limit",    text = "Elapsed / limit   (21:23 / 33:00)" },
    { value = "remaining_limit",  text = "Remaining / limit   (11:37 / 33:00)" },
    { value = "elapsed",          text = "Elapsed   (21:23)" },
    { value = "remaining",        text = "Remaining   (11:37)" },
    { value = "remaining_detail", text = "Remaining + detail   (11:37  21:23 / 33:00)" },
}

local function DB() return MP:TimerDB() end

-------------------------------------------------------------------------------
-- Small helpers
-------------------------------------------------------------------------------
local function RGB(c) return c[1] or 1, c[2] or 1, c[3] or 1 end

local function Hex(r, g, b) return "|cff" .. U.ToHex(r, g, b) end

local function TitleColor()
    local t = DB().title
    if t.useAccent then return T:Accent() end
    return RGB(t.color)
end

local function BarTexture(name)
    if name and name ~= "" then return GUI.Media:Statusbar(name) end
    return T:Statusbar()
end

local function BgTexture(name)
    if name and name ~= "" then return GUI.Media:Statusbar(name) end
    return GUI.Media.tex.white
end

local function Delta(sec)
    local sign = sec > 0 and "+" or (sec < 0 and "-" or "+")
    sec = abs(floor(sec + (sec >= 0 and 0.5 or -0.5)))
    return ("%s%d:%02d"):format(sign, floor(sec / 60), sec % 60)
end

-- thresholds: +3 = 60 %, +2 = 80 % of the (peril-free) limit
function TM.Thresholds(limit, affixIDs)
    local bonus = 0
    for _, id in ipairs(affixIDs or {}) do
        if id == PERIL_AFFIX then bonus = PERIL_BONUS end
    end
    local base = max(0, limit - bonus)
    return base * 0.6 + bonus, base * 0.8 + bonus
end

-------------------------------------------------------------------------------
-- Run state
-------------------------------------------------------------------------------
local run          -- live run (nil when no key)
local lastSec
-- criteria are event driven (SCENARIO_CRITERIA_UPDATE); this slow re-read is
-- only a safety net in case an update arrives without the event
local CRIT_SAFETY = 5
local critCountdown = CRIT_SAFETY

local function ScopeKeys(r)
    local ids = {}
    for _, id in ipairs(r.affixIDs or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    local m = tostring(r.mapID)
    local l = m .. ":" .. tostring(r.level)
    return m, l, l .. ":" .. table.concat(ids, "-")
end

local function Global() return GUI.db.global.mythicplus end
local function Char() return GUI.db.char.mythicplus end

-- reference split for criterion i (nil = none)
function TM:RefSplit(r, i)
    local db = DB().objectives
    if db.compare == "NONE" or not r.mapID then return nil end
    local m, l, la = ScopeKeys(r)
    local order
    if db.compare == "DUNGEON" then order = { m }
    elseif db.compare == "LEVEL" then order = db.strict and { l } or { l, m }
    else order = db.strict and { la } or { la, l, m } end
    if r.preview then return r.preview.refs[i] end
    -- live runs compare with the records as they were when the run started
    local snap = r.refs
    local src
    if snap then src = db.fastest and snap.fastest or snap.best
    else src = db.fastest and Global().fastest or Global().best end
    for _, key in ipairs(order) do
        local e = src[key]
        local v = e and tonumber(e[i])
        if v then return v end
    end
    return nil
end

local function SnapshotRefs(r)
    local out = { best = {}, fastest = {} }
    for _, key in ipairs({ ScopeKeys(r) }) do
        out.best[key] = U.DeepCopy(Global().best[key])
        out.fastest[key] = U.DeepCopy(Global().fastest[key])
    end
    return out
end

local function RecordBest(r, i, t)
    local best = Global().best
    for _, key in ipairs({ ScopeKeys(r) }) do
        best[key] = best[key] or {}
        local cur = tonumber(best[key][i])
        if not cur or t < cur then best[key][i] = t end
    end
end

local function RecordFastest(r, total)
    local fastest = Global().fastest
    for _, key in ipairs({ ScopeKeys(r) }) do
        local e = fastest[key]
        if not e or not tonumber(e.total) or total < e.total then
            local copy = { total = total }
            for i, v in pairs(r.times) do copy[i] = v end
            fastest[key] = copy
        end
    end
end

function TM:ResetSplits()
    wipe(Global().best)
    wipe(Global().fastest)
end

-- split records of dungeons that left the season are dropped
function TM:PurgeOldSplits()
    if not (C_ChallengeMode and C_ChallengeMode.GetMapTable) then return end
    local ok, maps = pcall(C_ChallengeMode.GetMapTable)
    if not ok or type(maps) ~= "table" or #maps == 0 then return end
    local keep = {}
    for _, id in ipairs(maps) do keep[tostring(id)] = true end
    for _, tbl in ipairs({ Global().best, Global().fastest }) do
        for key in pairs(tbl) do
            local mapID = tostring(key):match("^(%d+)")
            if mapID and not keep[mapID] then tbl[key] = nil end
        end
    end
end

-------------------------------------------------------------------------------
-- Reading the game
-------------------------------------------------------------------------------
local TIMER_TYPE_CM = (Enum.WorldElapsedTimerTypes and Enum.WorldElapsedTimerTypes.ChallengeMode) or 1

local function FindTimer()
    if not GetWorldElapsedTimers then return nil end
    local ids = { GetWorldElapsedTimers() }
    for _, id in ipairs(ids) do
        local _, el, kind = GetWorldElapsedTime(id)
        if PlainNumber(kind) == TIMER_TYPE_CM then return id, PlainNumber(el) end
    end
    return nil
end

function TM:ReadStatic(r)
    local name, _, limit = C_ChallengeMode.GetMapUIInfo(r.mapID)
    r.name = PlainString(name) or ""
    r.limit = PlainNumber(limit) or 0
    local level, affixes = C_ChallengeMode.GetActiveKeystoneInfo()
    r.level = PlainNumber(level) or 0
    r.affixIDs, r.affixNames = {}, {}
    if type(affixes) == "table" then
        for _, id in ipairs(affixes) do
            id = PlainNumber(id)
            if id then
                r.affixIDs[#r.affixIDs + 1] = id
                local an = C_ChallengeMode.GetAffixInfo and C_ChallengeMode.GetAffixInfo(id)
                an = PlainString(an)
                if an then r.affixNames[#r.affixNames + 1] = an end
            end
        end
    end
    r.t3, r.t2 = TM.Thresholds(r.limit, r.affixIDs)
end

function TM:ReadElapsed(r)
    if r.completed then return end
    local now = GetTime()
    if not r.timerID then
        local id, el = FindTimer()
        if id then
            r.timerID = id
            if el then r.base, r.baseAt = el, now end
        end
    elseif GetWorldElapsedTime then
        local _, el = GetWorldElapsedTime(r.timerID)
        el = PlainNumber(el)
        if el then r.base, r.baseAt = el, now end
    end
    if r.base then
        r.elapsed = r.base + (now - r.baseAt)
    end
end

local GROUP = { "player", "party1", "party2", "party3", "party4" }

local function Dead(unit)
    if not UnitExists(unit) then return false end
    return Bool(UnitIsDeadOrGhost(unit))
end

-- returns true when the death count / time lost changed (the layout needs a pass)
function TM:ReadDeaths(r)
    local count, lost = C_ChallengeMode.GetDeathCount()
    count, lost = PlainNumber(count), PlainNumber(lost)
    if not count then return false end
    local changed = count ~= r.deaths or (lost or 0) ~= r.timeLost
    -- who died: everyone alive on the last read and dead now
    if count > (r.deaths or 0) then
        for _, unit in ipairs(GROUP) do
            if r.alive[unit] and Dead(unit) then
                local name = PlainString(UnitName(unit)) or unit
                local _, class = UnitClass(unit)
                local e = r.deathsBy[name]
                if not e then
                    e = { count = 0, class = PlainString(class) }
                    r.deathsBy[name] = e
                end
                e.count = e.count + 1
            end
        end
    end
    r.deaths, r.timeLost = count, lost or 0
    for _, unit in ipairs(GROUP) do
        r.alive[unit] = UnitExists(unit) and not Dead(unit) or false
    end
    return changed
end

local function CleanName(s)
    s = s:gsub("|A.-|a", ""):gsub("|T.-|t", "")
    s = s:gsub("^%s*%-%s+", "")
    s = s:gsub("%s+[Dd]efeated%s*$", ""):gsub("^[Dd]efeated%s+", "")
    return U.Trim(s)
end

-- "188%" (raw count with a percent sign; ',' may be the decimal point)
local function ParseRaw(s)
    s = PlainString(s)
    if not s then return nil end
    s = s:gsub("%%", ""):gsub("%s", "")
    if s:find(",") and not s:find("%.") then s = s:gsub(",", ".") end
    return tonumber(s)
end

-- Reuses the run's crit / forces tables (no garbage per read) and returns true
-- when anything shown changed, so callers only lay out on real changes.
function TM:ReadCriteria(r)
    if not (C_Scenario and C_Scenario.GetStepInfo and C_ScenarioInfo and C_ScenarioInfo.GetCriteriaInfo) then return false end
    local _, _, num = C_Scenario.GetStepInfo()
    num = PlainNumber(num) or 0
    local crit = r.crit or {}
    local n, changed, hasForces = 0, false, false
    for i = 1, num do
        local info = C_ScenarioInfo.GetCriteriaInfo(i)
        if type(info) == "table" then
            local done = Bool(info.completed)
            local total = PlainNumber(info.totalQuantity) or 0
            if Bool(info.isWeightedProgress) then
                local raw = ParseRaw(info.quantityString)
                if not raw then
                    local pct = PlainNumber(info.quantity)
                    if pct and total > 0 then raw = pct * total / 100 end
                end
                raw = raw or 0
                if done then raw = total end
                local pct = total > 0 and floor(raw / total * 10000 + 0.5) / 100 or (done and 100 or 0)
                if done then pct = 100 end
                local fc = r.forces
                if not fc then fc = {}; r.forces = fc; changed = true end
                if fc.raw ~= raw or fc.total ~= total or fc.done ~= done or fc.pct ~= pct then changed = true end
                fc.raw, fc.total, fc.done, fc.pct = raw, total, done, pct
                hasForces = true
            else
                n = n + 1
                local c = crit[n]
                if not c then c = {}; crit[n] = c; changed = true end
                local name = CleanName(PlainString(info.description) or "")
                local qty = PlainNumber(info.quantity) or 0
                if c.index ~= i or c.name ~= name or c.done ~= done or c.qty ~= qty or c.total ~= total then
                    changed = true
                end
                c.index, c.name, c.done, c.qty, c.total = i, name, done, qty, total
                if done and not r.times[i] and r.elapsed and r.elapsed > 0 then
                    local t = floor(r.elapsed)
                    r.times[i] = t
                    RecordBest(r, i, t)
                    local a = Char().activeRun
                    if a then a.times[i] = t end
                    changed = true
                end
            end
        end
    end
    for k = #crit, n + 1, -1 do crit[k] = nil; changed = true end
    if not hasForces and r.forces then r.forces = nil; changed = true end
    r.crit = crit
    local forces = r.forces
    r.allDone = num > 0
    for _, c in ipairs(crit) do if not c.done then r.allDone = false end end
    if forces and not forces.done then r.allDone = false end
    return changed
end

-- secret-safe unit checks: a secret answer counts as "no"
local function GroupInCombat()
    for _, unit in ipairs(GROUP) do
        if UnitExists(unit) and Bool(UnitAffectingCombat(unit)) then return true end
    end
    return false
end

local PLATE_UNIT = {}
for i = 1, 40 do PLATE_UNIT[i] = "nameplate" .. i end
local EMPTY = {}

local function PullChanged(a, b)
    if #a ~= #b then return true end
    for i = 1, #a do
        local x, y = a[i], b[i]
        if Plain(x) == nil or Plain(y) == nil or x ~= y then return true end
    end
    return false
end

-- two buffers swap roles (old list stays readable for the change check, no
-- table per read); returns true when the pull list changed
local pullBufA, pullBufB = {}, {}
function TM:ReadPull(r)
    local old = r.pull or EMPTY
    local out = (old == pullBufA) and pullBufB or pullBufA
    wipe(out)
    r.pull = out
    if not (DB().forces.pull.show and C_ScenarioInfo and C_ScenarioInfo.GetUnitCriteriaProgressValues)
        or (r.forces and r.forces.done) or not GroupInCombat() then
        return PullChanged(old, out)
    end
    for i = 1, 40 do
        local unit = PLATE_UNIT[i]
        if UnitExists(unit) and Bool(UnitCanAttack("player", unit)) and Bool(UnitAffectingCombat(unit))
            and not Bool(UnitIsDead(unit), true) then
            local v = C_ScenarioInfo.GetUnitCriteriaProgressValues(unit)
            if GUI.is122 then
                -- 12.2: these values carry no Quantity tag; StatusBar:SetValue
                -- refuses them while secret, so a secret one adds no pull bar
                -- (71601: now Scalar - can be simplified after in-game test)
                if type(v) == "number" and Plain(v) ~= nil then out[#out + 1] = v end
            elseif type(v) == "number" then out[#out + 1] = v end
        end
    end
    return PullChanged(old, out)
end

-------------------------------------------------------------------------------
-- Run lifecycle
-------------------------------------------------------------------------------
local function GetServerTimeSafe() return GetServerTime and GetServerTime() or time() end

function TM:Start(mapID)
    run = { mapID = mapID, elapsed = 0, deaths = 0, timeLost = 0, deathsBy = {}, alive = {}, crit = {},
            times = {}, pull = {} }
    self:ReadStatic(run)
    self:ReadElapsed(run)
    self:ReadDeaths(run)
    -- splits of this run survive a /reload (same map / level, start within 30 s)
    local c = Char()
    local a = c.activeRun
    local startEst = GetServerTimeSafe() - (run.elapsed or 0)
    if a and a.mapID == run.mapID and a.level == run.level and abs((a.start or 0) - startEst) <= 30 then
        for i, t in pairs(a.times or {}) do run.times[tonumber(i) or i] = t end
        run.refs = a.refs
    else
        run.refs = SnapshotRefs(run)
        c.activeRun = { mapID = run.mapID, level = run.level, start = startEst, times = {}, refs = run.refs }
    end
    run.refs = run.refs or SnapshotRefs(run)
    self:ReadCriteria(run)
    lastSec = nil
    critCountdown = CRIT_SAFETY
    self:StartTicker()
    self:Render()
    MP:UpdateTracker()
end

-- the exact end time; before CHALLENGE_MODE_COMPLETED the API still describes the previous key
local function CompletionTime(r)
    if not C_ChallengeMode.GetChallengeCompletionInfo then return nil end
    local ok, info = pcall(C_ChallengeMode.GetChallengeCompletionInfo)
    if not ok or type(info) ~= "table" then return nil end
    if PlainNumber(info.mapChallengeModeID) ~= r.mapID or PlainNumber(info.level) ~= r.level then return nil end
    local ms = PlainNumber(info.time)
    if ms and ms > 0 then return ms / 1000 end
    return nil
end

function TM:Complete()
    if not run then return end
    if run.completed then
        -- completed early (all criteria done): the end time follows with CHALLENGE_MODE_COMPLETED
        if run.finalPending then
            local final = CompletionTime(run)
            if final then
                run.finalPending = nil
                run.final, run.elapsed = final, final
                RecordFastest(run, final)
                self:Render()
            end
        end
        return
    end
    local final = CompletionTime(run)
    run.final = final or run.elapsed or 0
    run.finalPending = (not final) or nil
    run.completed = true
    run.elapsed = run.final
    self:ReadCriteria(run)
    for _, c in ipairs(run.crit) do c.done = true end
    if run.forces then run.forces.done, run.forces.pct, run.forces.raw = true, 100, run.forces.total end
    run.pull = {}
    if not run.finalPending then RecordFastest(run, run.final) end
    Char().activeRun = nil
    self:StopTicker()
    self:Render()
    MP:UpdateTracker()
end

function TM:Reset()
    -- no exact end time arrived: the timer's own one is recorded
    if run and run.finalPending then RecordFastest(run, run.final) end
    run = nil
    lastSec = nil
    self:StopTicker()
    self:Render()
    MP:UpdateTracker()
end

-- a key is running, or the finished key's dungeon is still around
function TM:RunVisible()
    return run ~= nil
end

function TM:Check(event)
    local mapID = PlainNumber(C_ChallengeMode and C_ChallengeMode.GetActiveChallengeMapID and C_ChallengeMode.GetActiveChallengeMapID())
    if mapID and (not run or (run.mapID ~= mapID and not run.completed)) then
        self:Start(mapID)
        return
    end
    if not run then return end
    if event == "CHALLENGE_MODE_COMPLETED" then
        self:Complete()
        return
    end
    if event == "CHALLENGE_MODE_RESET" then
        self:Reset()
        return
    end
    if not mapID and not MP:KeyActive() then
        local inInstance, itype = IsInInstance()
        local _, _, diff = GetInstanceInfo()
        local inKeyDungeon = Bool(inInstance) and Plain(itype) == "party"
        if run.completed then
            if not inKeyDungeon then self:Reset() end
        elseif not (inKeyDungeon and PlainNumber(diff) == 8) then
            if run.allDone then self:Complete() else self:Reset() end
        end
    end
end

-------------------------------------------------------------------------------
-- Ticker (only while a key runs)
-------------------------------------------------------------------------------
local RUN_EVENTS = { "SCENARIO_CRITERIA_UPDATE", "CHALLENGE_MODE_DEATH_COUNT_UPDATED" }
-- only for the "current pull" overlay
local PULL_EVENTS = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED" }
local ticker
local pullQueued = false

-- Once per clock second: only the values (clock, bars, threshold countdowns)
-- are repainted (UpdateValues). A full Layout runs only when something
-- structural changed (deaths, criteria, settings, a pinned text width).
function TM:Tick()
    if not run or run.completed then return end
    self:ReadElapsed(run)
    local sec = floor(run.elapsed or 0)
    if sec ~= lastSec then
        lastSec = sec
        -- cheap (5 units); keeps the "who died" alive-list current every second
        local dirty = self:ReadDeaths(run)
        critCountdown = critCountdown - 1
        if critCountdown <= 0 then
            critCountdown = CRIT_SAFETY
            if self:ReadCriteria(run) then dirty = true end
            if run.allDone then self:Complete() return end
        end
        -- mobs joining a running fight fire no plate event: re-read each second
        -- (in group combat only), repaint just the pull bars on a change
        local pullDirty = self:ReadPull(run)
        if dirty then
            self:Render()
        else
            self:UpdateValues()
            if pullDirty then self:UpdatePull() end
        end
    end
end

function TM:StartTicker()
    if ticker then return end
    ticker = C_Timer.NewTicker(0.1, function() TM:Tick() end)
    self:SyncRunEvents()
end

-- run-only events (nameplates / combat for the pull count): registered
-- while a key runs, not all the time (cities: dozens of plate events)
-- only changes are (un)registered (Refresh may run inside one of these events)
local runEvOn, pullEvOn = false, false
local function SetEventList(list, on)
    for _, e in ipairs(list) do
        if on then GUI:RegisterEvent(e, TM, "OnEvent") else GUI:UnregisterEvent(e, TM) end
    end
end

function TM:SyncRunEvents()
    local on = (ticker ~= nil and self.eventsOn) and true or false
    local pullOn = (on and DB().forces.pull.show) and true or false
    if on ~= runEvOn then runEvOn = on; SetEventList(RUN_EVENTS, on) end
    if pullOn ~= pullEvOn then pullEvOn = pullOn; SetEventList(PULL_EVENTS, pullOn) end
end

function TM:StopTicker()
    if ticker then ticker:Cancel() end
    ticker = nil
    self:SyncRunEvents()
end

local function FlushPull()
    pullQueued = false
    if run and not run.completed then
        if TM:ReadPull(run) then TM:UpdatePull() end
    end
end

function TM:QueuePull()
    if pullQueued or not run or run.completed or not DB().forces.pull.show then return end
    pullQueued = true
    C_Timer.After(0.05, FlushPull)
end

-------------------------------------------------------------------------------
-- Preview data
-------------------------------------------------------------------------------
local function PreviewRun()
    local function Affix(id, fallback)
        local n = C_ChallengeMode and C_ChallengeMode.GetAffixInfo and PlainString((C_ChallengeMode.GetAffixInfo(id)))
        return n or fallback
    end
    local r = {
        preview = { refs = { 528, 972, 1500, 1770 } },
        mapID = 0, name = "Sample Dungeon", level = 12, limit = 1800, elapsed = 1380,
        affixIDs = {}, affixNames = { Affix(9, "Tyrannical"), Affix(10, "Fortified") },
        deaths = 2, timeLost = 10, deathsBy = {},
        crit = {
            { index = 1, name = "First Boss", done = true, qty = 1, total = 1 },
            { index = 2, name = "Second Boss", done = true, qty = 1, total = 1 },
            { index = 3, name = "Third Boss", done = false, qty = 0, total = 1 },
            { index = 4, name = "Final Boss", done = false, qty = 0, total = 1 },
        },
        times = { 510, 1005 },
        forces = { raw = 188, total = 240, pct = 78.33, done = false },
        pull = { 18, 14 },
    }
    r.t3, r.t2 = TM.Thresholds(r.limit, r.affixIDs)
    return r
end

-------------------------------------------------------------------------------
-- Frame
-------------------------------------------------------------------------------
local function NewFS(parent, size)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(fs, size or 12)       -- a font before any SetText
    fs:SetWordWrap(false)
    return fs
end

-- flat bar: background + clipped fill (+ optional pixel border on top)
local function NewBar(parent)
    local b = CreateFrame("Frame", nil, parent)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.clip = CreateFrame("Frame", nil, b)
    b.clip:SetClipsChildren(true)
    b.fill = b.clip:CreateTexture(nil, "ARTWORK")
    b.fill:SetPoint("TOPLEFT")
    b.fill:SetPoint("BOTTOMLEFT")
    b.edge = CreateFrame("Frame", nil, b)
    b.edge:SetAllPoints()
    b.edge:SetFrameLevel(b:GetFrameLevel() + 3)
    GUI:CreateBackdrop(b.edge)
    GUI:SetBackdropColor(b.edge, 0, 0, 0, 0)
    b.over = CreateFrame("Frame", nil, b)
    b.over:SetAllPoints()
    b.over:SetFrameLevel(b:GetFrameLevel() + 4)
    b:Hide()
    return b
end

local function StyleBar(b, w, h, tex, bgTex, border, fillAlpha)
    b:SetSize(w, h)
    b.bg:SetTexture(bgTex)
    b.bg:SetVertexColor(0.12, 0.12, 0.12, 0.9)
    b.fill:SetTexture(tex)
    b.fillAlpha = fillAlpha or 0.85
    local inset = 0
    if border and border.enabled and (border.size or 0) > 0 then
        GUI:SetBorderSize(b.edge, border.size)
        local c = border.color
        GUI:SetBorderColor(b.edge, c[1], c[2], c[3], c[4] or 1)
        b.edge:Show()
        inset = GUI:Pixel(b) * border.size
    else
        b.edge:Hide()
    end
    b.clip:ClearAllPoints()
    b.clip:SetPoint("TOPLEFT", inset, -inset)
    b.clip:SetPoint("BOTTOMRIGHT", -inset, inset)
    b.innerW = max(0, w - inset * 2)
    b.lastW, b.lastMode = nil, nil      -- a full layout repaints the fill
end

-- fill width / colour are change-checked: the value pass calls this every
-- second and most seconds only the width moves (the cache is reset by StyleBar)
local function FillBar(b, frac, r, g, bl, grad)
    frac = U.Clamp(frac or 0, 0, 1)
    local w = (b.innerW or b:GetWidth()) * frac
    if w ~= b.lastW then
        b.lastW = w
        if w <= 0.01 then
            b.fill:Hide()
            b.fill:SetWidth(0.01)
        else
            b.fill:SetWidth(w)
            b.fill:Show()
        end
    end
    local a = b.fillAlpha or 0.85
    if grad and grad.enabled and CreateColor then
        local c2 = grad.color
        local er, eg, eb = c2[1], c2[2], c2[3]
        if grad.toAccent then er, eg, eb = T:Accent() end
        local dir = grad.dir or "HORIZONTAL"
        if b.lastMode ~= dir or b.lr ~= r or b.lg ~= g or b.lb ~= bl or b.la ~= a
            or b.ler ~= er or b.leg ~= eg or b.leb ~= eb then
            b.lastMode, b.lr, b.lg, b.lb, b.la, b.ler, b.leg, b.leb = dir, r, g, bl, a, er, eg, eb
            b.fill:SetGradient(dir, CreateColor(r, g, bl, a), CreateColor(er, eg, eb, a))
        end
    elseif b.lastMode ~= false or b.lr ~= r or b.lg ~= g or b.lb ~= bl or b.la ~= a then
        b.lastMode, b.lr, b.lg, b.lb, b.la = false, r, g, bl, a
        b.fill:SetVertexColor(r, g, bl, a)
    end
end

function TM:Build()
    if self.frame then return end
    local holder = GUI:CreateMover(MP.TIMER_MOVER, "Mythic+ Timer", 260, 200, { "TOPRIGHT", "TOPRIGHT", -90, -260 })
    if MP.TimerEditTabs then GUI:SetMoverSettings(MP.TIMER_MOVER, MP:TimerEditTabs()) end
    self.holder = holder

    local f = CreateFrame("Frame", "GravityUI_MythicTimer", UIParent)
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(10)
    f:SetClampedToScreen(true)
    f:SetSize(260, 200)
    GUI:CreateBackdrop(f)
    f:Hide()
    self.frame = f

    -- texts live on a layer above every bar border
    local top = CreateFrame("Frame", nil, f)
    top:SetAllPoints()
    top:SetFrameLevel(f:GetFrameLevel() + 30)
    self.top = top

    f.accent = f:CreateTexture(nil, "ARTWORK")
    f.accent:SetTexture(GUI.Media.tex.white)

    self.title   = NewFS(top, 16)
    self.affix   = NewFS(top, 12)
    self.deaths  = NewFS(top, 12)
    self.clock   = NewFS(top, 20)
    self.detail  = NewFS(top, 12)
    self.prefix  = NewFS(top, 12)
    self.inText  = NewFS(top, 12)
    self.mark    = NewFS(top, 8)
    self.th = { plus3 = NewFS(top, 12), plus2 = NewFS(top, 12), plus1 = NewFS(top, 12) }
    self.fLabel  = NewFS(top, 12)
    self.fCompact = NewFS(top, 12)

    -- deaths tooltip
    local hit = CreateFrame("Frame", nil, top)
    hit:EnableMouse(true)
    hit:SetScript("OnEnter", function(s) TM:DeathTooltip(s) end)
    hit:SetScript("OnLeave", GameTooltip_Hide)
    self.deathHit = hit

    self.bars = { NewBar(f), NewBar(f), NewBar(f) }   -- 1 = ticks bar / segments 1-3
    self.ticks = {}
    for i = 1, 2 do
        local t = self.bars[1].over:CreateTexture(nil, "OVERLAY")
        t:SetTexture(GUI.Media.tex.white)
        self.ticks[i] = t
    end
    self.forces = NewBar(f)
    self.pull = {}
    self.objs = {}
    self.lv = { thr = {} }          -- what the last full layout showed (for UpdateValues)
    self.pullCtx = { gen = 0 }      -- pull overlay geometry of the last layout
end

function TM:PullBar(i)
    local p = self.pull[i]
    if p then return p end
    p = CreateFrame("StatusBar", nil, self.forces.clip)
    p:SetMinMaxValues(0, 1)
    p:SetValue(0)
    p:SetStatusBarTexture(GUI.Media.tex.white)
    self.pull[i] = p
    return p
end

function TM:ObjRow(i)
    local o = self.objs[i]
    if o then return o end
    o = { name = NewFS(self.top, 12), time = NewFS(self.top, 12) }
    self.objs[i] = o
    return o
end

function TM:DeathTooltip(owner)
    local db = DB()
    local d = self.shown
    if not (d and db.deaths.tooltip) then return end
    local list = {}
    for name, e in pairs(d.deathsBy or {}) do list[#list + 1] = { name = name, count = e.count, class = e.class } end
    table.sort(list, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.name < b.name
    end)
    GameTooltip:SetOwner(owner, db.align == "LEFT" and "ANCHOR_TOPLEFT" or "ANCHOR_TOPRIGHT")
    GameTooltip:AddLine(("%d %s  (-%s)"):format(d.deaths or 0, (d.deaths == 1) and "death" or "deaths", Clock(d.timeLost or 0)), 1, 1, 1)
    for _, e in ipairs(list) do
        local r, g, b = MP.ClassColor(e.class)
        local short = e.name:gsub("%-.*$", "")
        GameTooltip:AddDoubleLine(short, tostring(e.count), r, g, b, 1, 1, 1)
    end
    GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- Texts
-------------------------------------------------------------------------------
-- stable width: measure the text with every digit replaced by the widest one
local widestCache = setmetatable({}, { __mode = "k" })
local function PinWidth(fs, text)
    local key = table.concat({ fs:GetFont() }, "|")
    local cache = widestCache[fs]
    if not cache or cache.key ~= key then
        local best, bw = "0", -1
        for dgt = 0, 9 do
            fs:SetText(tostring(dgt))
            local w = fs:GetUnboundedStringWidth() or 0
            if w > bw then best, bw = tostring(dgt), w end
        end
        cache = { key = key, digit = best }
        widestCache[fs] = cache
    end
    local norm = text:gsub("%d", cache.digit)
    fs:SetText(norm)
    local w = fs:GetUnboundedStringWidth() or 0
    fs:SetText(text)
    fs:SetWidth(math.ceil(w) + 1)
    cache.norm, cache.text = norm, text
end

-- value pass (font unchanged since the last PinWidth): sets the text when the
-- pinned width stays the same; false = the width would change (full layout)
local function PinText(fs, text)
    local cache = widestCache[fs]
    if not (cache and cache.norm) then return false end
    if cache.text == text then return true end
    if (text:gsub("%d", cache.digit)) ~= cache.norm then return false end
    cache.text = text
    fs:SetText(text)
    return true
end

-- change-checked setters for texts the value pass repaints (wiped by Layout)
local textCache = setmetatable({}, { __mode = "k" })
local colorCache = setmetatable({}, { __mode = "k" })

local function SetTextCached(fs, text)
    if textCache[fs] == text then return end
    textCache[fs] = text
    fs:SetText(text)
end

local function ColorCached(region, r, g, b, a, vertex)
    local c = colorCache[region]
    if c and c[1] == r and c[2] == g and c[3] == b and c[4] == a then return end
    if not c then c = {}; colorCache[region] = c end
    c[1], c[2], c[3], c[4] = r, g, b, a
    if vertex then region:SetVertexColor(r, g, b, a) else region:SetTextColor(r, g, b) end
end

local function ApplyText(fs, cfg, size)
    T:ApplyTextFont(fs, cfg, size or cfg.size)
end

-- clock text for the chosen format
local function ClockText(d, fmt)
    local el, lim = d.elapsed or 0, d.limit or 0
    local rem = lim - el
    if d.completed then
        if fmt == "elapsed_limit" or fmt == "remaining_limit" then return Clock(el) .. " / " .. Clock(lim) end
        if fmt == "remaining_detail" then return Clock(el), " (" .. Clock(el) .. " / " .. Clock(lim) .. ")" end
        return Clock(el)
    end
    if fmt == "elapsed_limit" then return Clock(el) .. " / " .. Clock(lim) end
    if fmt == "remaining_limit" then return Clock(rem) .. " / " .. Clock(lim) end
    if fmt == "remaining" then return Clock(rem) end
    if fmt == "remaining_detail" then return Clock(rem), " (" .. Clock(el) .. " / " .. Clock(lim) .. ")" end
    return Clock(el)
end

local function Depleted(d)
    local lim = d.limit or 0
    if lim <= 0 then return false end
    return (d.elapsed or 0) > lim
end

local function ClockColor(d, db)
    if Depleted(d) then return RGB(db.clock.expiredColor) end
    return RGB(db.clock.color)
end

-- threshold label text + colour (+3 / +2 countdowns, greyed once lost; +1 = time left)
local function ThresholdValue(d, db, key, thresholdTime, isPlus1, segments)
    local thr = db.thresholds
    local cfg = thr[key]
    local el, lim = d.elapsed or 0, d.limit or 0
    local alive = isPlus1 or el <= thresholdTime
    local text, r, g, b
    if isPlus1 then
        text = Clock(lim - el)
        if segments then r, g, b = RGB(cfg.color)
        elseif Depleted(d) then r, g, b = RGB(db.clock.expiredColor)
        else r, g, b = RGB(db.clock.color) end
    elseif alive then
        text = Clock(thresholdTime - el)
        r, g, b = RGB(cfg.color)
    else
        text = Clock(thresholdTime)
        r, g, b = 0.6, 0.6, 0.6
    end
    if cfg.white and alive then r, g, b = 1, 1, 1 end
    return text, r, g, b
end

local function ForcesTexts(fc, fmt, label)
    local raw, total, pct = fc.raw or 0, fc.total or 0, fc.pct or 0
    local left = max(0, floor(total - raw + 0.5))
    local r = floor(raw + 0.5)
    local full, compact
    if fmt == "COUNT" then compact = ("%d/%d"):format(r, total)
    elseif fmt == "COUNT_PERCENT" then compact = ("%d/%d - %.2f%%"):format(r, total, pct)
    elseif fmt == "COUNT_REMAINING" then compact = ("%d/%d (%d left)"):format(r, total, left)
    elseif fmt == "REMAINING" then compact = ("%d left"):format(left)
    else compact = ("%.2f%%"):format(pct) end
    if fmt == "REMAINING" then full = ("%d remaining"):format(left) else full = compact end
    if label then full = full .. " Enemy Forces" end
    return full, compact
end

-------------------------------------------------------------------------------
-- Layout + render
-------------------------------------------------------------------------------
function TM:Visible()
    if not (MP:IsEnabled() and DB().enabled) then return false end
    if MP:Filtered(MP.TIMER_MOVER) then return false end   -- Edit Mode filter
    if run then return true end
    return MP:PreviewTimer()
end

function TM:Render()
    if not self.frame then return end
    local f = self.frame
    if not self:Visible() then
        f:Hide()
        self.shown = nil
        return
    end
    local d = run or PreviewRun()
    self.shown = d
    local ok, err = pcall(self.Layout, self, d)
    if not ok then geterrorhandler()(err) end
    f:Show()
    if run then MP:UpdateTracker() end
end

-- timer bar fills (+ tick colours) for the current elapsed time
function TM:FillTimer(d, db)
    local thr = db.thresholds
    local el, lim = d.elapsed or 0, d.limit or 0
    local t3, t2 = d.t3 or lim * 0.6, d.t2 or lim * 0.8
    local fillR, fillG, fillB
    if db.bar.customColor then fillR, fillG, fillB = RGB(db.bar.color)
    elseif el > t2 then fillR, fillG, fillB = RGB(thr.plus1.color)
    elseif el > t3 then fillR, fillG, fillB = RGB(thr.plus2.color)
    else fillR, fillG, fillB = RGB(thr.plus3.color) end
    if self.lv.segments then
        for i = 1, 3 do
            local lo = (i == 1 and 0) or (i == 2 and t3) or t2
            local hi = (i == 1 and t3) or (i == 2 and t2) or lim
            local span = hi - lo
            FillBar(self.bars[i], span > 0 and (el - lo) / span or 0, fillR, fillG, fillB, db.bar.gradient)
        end
    else
        FillBar(self.bars[1], lim > 0 and el / lim or 0, fillR, fillG, fillB, db.bar.gradient)
        for i = 1, 2 do
            local tt = (i == 1) and t3 or t2
            local alive = el <= tt
            local c, a
            if db.bar.tickCustom or not alive then
                c, a = db.bar.tickColor, alive and 1 or db.bar.tickAlpha
            else
                c, a = (i == 1) and thr.plus3.color or thr.plus2.color, 1
            end
            ColorCached(self.ticks[i], c[1], c[2], c[3], a, true)
        end
    end
end

-- Per-second repaint of the time-dependent values on top of the last full
-- Layout: clock text / colour, bar fills, tick colours, threshold countdowns.
-- Everything else only changes through events or settings (full Layout).
-- Pinned widths keep the geometry stable; when one would change (e.g. 10:00
-- -> 9:59) a full Layout runs instead, so the result is identical.
function TM:UpdateValues()
    local d, lv = run, self.lv
    if not (d and lv and lv.valid and self.shown == d) then return self:Render() end
    local db = DB()
    local main, detail = ClockText(d, db.clock.format)
    local cr, cg, cb = ClockColor(d, db)
    if lv.clock then
        if not PinText(self.clock, main) then return self:Render() end
        ColorCached(self.clock, cr, cg, cb, 1)
        if lv.detail and detail then SetTextCached(self.detail, detail) end
    end
    if lv.inside then
        local text = main .. (detail or "")
        if lv.prefix then text = lv.prefix .. text end
        SetTextCached(self.inText, text)
        ColorCached(self.inText, cr, cg, cb, 1)
    end
    for i = 1, #lv.thr do
        local e = lv.thr[i]
        local text, r, g, b = ThresholdValue(d, db, e.key, e.t, e.plus1, lv.segments)
        if not PinText(e.fs, text) then return self:Render() end
        ColorCached(e.fs, r, g, b, 1)
    end
    if lv.showBar then self:FillTimer(d, db) end
end

-- current pull overlay: one StatusBar per pulled mob, chained after the forces
-- fill. Geometry / colours are applied once per layout (gen); a pull change
-- only sets values and shows / hides bars.
function TM:PaintPull()
    local c = self.pullCtx
    if not c.active then return end
    local pull = c.show and (c.d.pull or EMPTY) or EMPTY
    local prev = c.fb.fill
    for i, v in ipairs(pull) do
        local sb = self:PullBar(i)
        if sb.gen ~= c.gen then
            sb.gen = c.gen
            sb:ClearAllPoints()
            sb:SetSize(c.w, c.h)
            sb:SetPoint("TOPLEFT", prev, "TOPRIGHT", 0, 0)
            sb:SetStatusBarTexture(c.tex)
            sb:GetStatusBarTexture():SetVertexColor(c.r, c.g, c.b, c.a)
            sb:SetMinMaxValues(0, c.max)
        end
        sb:SetValue(v)
        sb:Show()
        prev = sb:GetStatusBarTexture()
    end
    for i = #pull + 1, #self.pull do self.pull[i]:Hide() end
end

function TM:UpdatePull()
    local lv = self.lv
    if run and lv and lv.valid and self.shown == run then self:PaintPull() else self:Render() end
end

function TM:Layout(d)
    local db = DB()
    local f = self.frame
    -- value-pass bookkeeping: reset here, filled while laying out
    local lv = self.lv
    lv.valid = false
    wipe(lv.thr)
    lv.clock, lv.detail, lv.inside, lv.prefix, lv.showBar, lv.segments = false, false, false, nil, false, false
    wipe(textCache)
    wipe(colorCache)
    local pc = self.pullCtx
    pc.active = false
    pc.gen = pc.gen + 1
    local width = db.width
    local innerW = width - PAD * 2
    local gap = db.rowGap
    local right = db.align ~= "LEFT"
    local H = right and "RIGHT" or "LEFT"
    local JH = right and "RIGHT" or "LEFT"
    local sx = right and -PAD or PAD
    local y = -PAD

    f:SetScale(db.scale)
    f:SetWidth(width)
    f:ClearAllPoints()
    f:SetPoint("TOP" .. H, self.holder, "TOP" .. H, 0, 0)

    local bgR, bgG, bgB = T:Color("bg")
    GUI:SetBackdropColor(f, bgR, bgG, bgB, db.bgAlpha)
    local br, bg, bb = T:Color("border")
    GUI:SetBorderColor(f, br, bg, bb, db.bgAlpha > 0 and min(1, db.bgAlpha + 0.2) or 0)

    local function Row(region, yy, x)
        region:ClearAllPoints()
        region:SetPoint("TOP" .. H, f, "TOP" .. H, sx + (x or 0), yy)
    end

    -- hide everything; shown elements are re-shown below
    for _, fs in ipairs({ self.title, self.affix, self.deaths, self.clock, self.detail, self.prefix, self.inText,
                          self.mark, self.fLabel, self.fCompact, self.th.plus3, self.th.plus2, self.th.plus1 }) do
        fs:Hide()
    end
    for _, b in ipairs(self.bars) do b:Hide() end
    for _, t in ipairs(self.ticks) do t:Hide() end
    self.forces:Hide()
    self.deathHit:Hide()
    for _, o in ipairs(self.objs) do o.name:Hide(); o.time:Hide() end

    local tr, tg, tb = TitleColor()
    local levelText = "+" .. tostring(d.level or 0)

    ---------------------------------------------------------------- title block
    local function TitleBlock()
        local t = db.title
        if t.show and not (t.levelOnClock and not t.dungeon) then
            local fs = self.title
            local text = t.dungeon and (levelText .. "  " .. (d.name or "")) or levelText
            local size = t.text.size
            ApplyText(fs, t.text, size)
            fs:SetWidth(0)
            fs:SetText(text)
            -- shrink to fit (at most 3 steps)
            local minSize = max(8, size - 3)
            while size > minSize and (fs:GetUnboundedStringWidth() or 0) > innerW do
                size = size - 1
                ApplyText(fs, t.text, size)
                fs:SetText(text)
            end
            fs:SetWidth(innerW)
            fs:SetJustifyH(JH)
            fs:SetTextColor(tr, tg, tb)
            Row(fs, y)
            fs:Show()
            y = y - (fs:GetStringHeight() or size) - 2 - gap
        end
        local a = db.affixes
        if a.show and d.affixNames and #d.affixNames > 0 then
            local fs = self.affix
            ApplyText(fs, a.text)
            fs:SetWordWrap(true)
            fs:SetWidth(innerW)
            fs:SetJustifyH(JH)
            fs:SetText(table.concat(d.affixNames, DOT))
            fs:SetTextColor(RGB(a.color))
            Row(fs, y + 5)
            fs:Show()
            y = y - (fs:GetStringHeight() or a.text.size) - gap + 5
        end
    end

    local below = db.titlePos == "BELOW"
    if not below then
        TitleBlock()
        y = y - ((db.gaps.aboveDeaths or 11) - 11)
    end

    ---------------------------------------------------------------- deaths
    if db.deaths.show then
        if (d.deaths or 0) > 0 then
            local fs = self.deaths
            ApplyText(fs, db.deaths.text)
            fs:SetWidth(0)
            fs:SetText(("%d %s  -%s"):format(d.deaths, d.deaths == 1 and "Death" or "Deaths", Clock(d.timeLost or 0)))
            fs:SetTextColor(RGB(db.deaths.color))
            Row(fs, y - 5)
            fs:Show()
            local hit = self.deathHit
            hit:ClearAllPoints()
            hit:SetPoint("TOPLEFT", fs, "TOPLEFT", -2, 2)
            hit:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 2, -2)
            hit:SetShown(db.deaths.tooltip and not d.preview)
            y = y - 5 - (fs:GetStringHeight() or 12) - gap
        elseif below then
            y = y - (db.deaths.text.size or 12) - gap - 5   -- keep the layout steady
        end
    end

    ---------------------------------------------------------------- clock
    local clockR, clockG, clockB = ClockColor(d, db)
    local main, detail = ClockText(d, db.clock.format)
    local showBar = db.bar.show and (d.limit or 0) > 0
    local inside = showBar and db.bar.inside
    local prefixOn = db.title.show and db.title.levelOnClock and not db.title.dungeon
    if not inside then
        local fs = self.clock
        ApplyText(fs, db.clock.text)
        fs:SetJustifyH(JH)
        PinWidth(fs, main)
        ColorCached(fs, clockR, clockG, clockB, 1)
        lv.clock = true
        local lead = fs
        local prefixW = 0
        if prefixOn then
            local p = self.prefix
            ApplyText(p, db.clock.text, db.clock.detailSize)
            p:SetWidth(0)
            p:SetText(levelText .. "  |")
            p:SetTextColor(tr, tg, tb)
            prefixW = (p:GetUnboundedStringWidth() or 0) + db.title.levelSpacing
        end
        if right then
            Row(fs, y)
        else
            Row(fs, y, prefixW)
        end
        fs:Show()
        if detail then
            local dt = self.detail
            ApplyText(dt, db.clock.text, db.clock.detailSize)
            dt:SetWidth(0)
            SetTextCached(dt, detail)
            dt:SetTextColor(1, 1, 1)
            lv.detail = true
            dt:ClearAllPoints()
            if right then
                dt:SetPoint("BOTTOMRIGHT", fs, "BOTTOMLEFT", -4, 2)
                lead = dt
            else
                dt:SetPoint("BOTTOMLEFT", fs, "BOTTOMRIGHT", 4, 2)
            end
            dt:Show()
        end
        if prefixOn then
            local p = self.prefix
            p:ClearAllPoints()
            if right then
                p:SetPoint("BOTTOMRIGHT", lead, "BOTTOMLEFT", -db.title.levelSpacing, lead == fs and 2 or 0)
            else
                p:SetPoint("BOTTOMLEFT", f, "TOPLEFT", PAD, y - (fs:GetStringHeight() or 20) + 2)
            end
            p:Show()
        end
        y = y - max(fs:GetStringHeight() or 20, 20) - gap
    end

    if below then
        y = y + gap - (db.gaps.belowClock or 6)
        TitleBlock()
        y = y + gap - (db.gaps.belowBar or 6)
    end

    ---------------------------------------------------------------- thresholds (positions after the bar)
    local thr = db.thresholds
    local fdb = db.forces
    local hasForces = fdb.show and d.forces ~= nil
    local forcesUnder = hasForces and fdb.pos == "UNDER_BAR"
    local segments = db.bar.style == "SEGMENTS"
    local thrShown = (showBar or forcesUnder) and (d.limit or 0) > 0
        and (thr.plus3.show or thr.plus2.show or thr.plus1.show)
    local thrRowH = 0
    if thrShown then
        local hmax = 12
        for _, k in ipairs({ "plus3", "plus2", "plus1" }) do
            if thr[k].show then hmax = max(hmax, thr[k].size or thr.text.size) end
        end
        thrRowH = hmax + gap
    end
    local thrAbove = forcesUnder or segments
    if thrShown and thrAbove then y = y - thrRowH end

    ---------------------------------------------------------------- timer bar
    local barW = max(60, min(db.barWidth, innerW))
    local lim = d.limit or 0
    local t3, t2 = d.t3 or lim * 0.6, d.t2 or lim * 0.8
    local barAnchor   -- the bar threshold labels attach to
    local barX0       -- x of the bar's left edge relative to the frame's left
    local anchorY     -- top y of that bar
    if showBar then
        anchorY = y
        local h = inside and max(db.bar.height, db.bar.insideHeight) or db.bar.height
        local tex, bgTex = BarTexture(db.bar.texture), BgTexture(db.bar.bgTexture)
        local alpha = inside and db.bar.insideAlpha or 0.85
        barX0 = right and (width - PAD - barW) or PAD
        if segments then
            local gapPx = GUI:Pixel(f) * (db.bar.segmentGap or 2)
            local bounds = { 0, t3, t2, lim }
            for i = 1, 3 do
                local b = self.bars[i]
                local a0, a1 = barW * bounds[i] / lim, barW * bounds[i + 1] / lim
                local x0 = a0 + (i > 1 and gapPx / 2 or 0)
                local x1 = a1 - (i < 3 and gapPx / 2 or 0)
                StyleBar(b, max(1, x1 - x0), h, tex, bgTex, db.border, alpha)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", f, "TOPLEFT", barX0 + x0, y)
                b:Show()
            end
        else
            local b = self.bars[1]
            StyleBar(b, barW, h, tex, bgTex, db.border, alpha)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", f, "TOPLEFT", barX0, y)
            b:Show()
            -- ticks at +3 / +2 (colours: FillTimer)
            local px = GUI:Pixel(b) * 2
            for i = 1, 2 do
                local tt = (i == 1) and t3 or t2
                local tick = self.ticks[i]
                tick:ClearAllPoints()
                tick:SetPoint("TOPLEFT", b, "TOPLEFT", barW * tt / lim - px / 2, 0)
                tick:SetSize(px, h)
                tick:Show()
            end
        end
        lv.showBar, lv.segments = true, segments
        self:FillTimer(d, db)
        barAnchor = self.bars[1]
        if inside then
            local fs = self.inText
            ApplyText(fs, db.clock.text, db.bar.insideSize)
            fs:SetWidth(0)
            local text = main .. (detail or "")
            if prefixOn then
                lv.prefix = levelText .. "  |  "
                text = lv.prefix .. text
            end
            SetTextCached(fs, text)
            ColorCached(fs, clockR, clockG, clockB, 1)
            lv.inside = true
            fs:ClearAllPoints()
            if db.bar.insideLeft then
                fs:SetPoint("LEFT", f, "TOPLEFT", barX0 + 5, y - h / 2)
            else
                fs:SetPoint("CENTER", f, "TOPLEFT", barX0 + barW / 2, y - h / 2)
            end
            fs:Show()
        end
        y = y - h - gap - 2
    end

    ---------------------------------------------------------------- forces block
    local function ForcesBlock()
        local fc = d.forces
        local fs = self.fLabel
        local pctPos = fdb.pctPos
        local full, compact = ForcesTexts(fc, fdb.format, fdb.label)
        local done = fc.done
        local textR, textG, textB = RGB(done and db.objectives.doneColor or db.objectives.color)
        local function Label()
            local text
            if pctPos == "LABEL" then text = full
            elseif fdb.label then text = "Enemy Forces" end
            if not text then return end
            ApplyText(fs, fdb.text)
            fs:SetWidth(innerW)
            fs:SetJustifyH(JH)
            fs:SetText(text)
            fs:SetTextColor(textR, textG, textB)
            Row(fs, y + fdb.textY, fdb.textX)
            fs:Show()
            y = y - (fs:GetStringHeight() or fdb.text.size) - 2
        end
        local function Bar()
            local fb = self.forces
            local w = max(60, min(db.barWidth, innerW))
            if pctPos == "BESIDE" and not done then w = w - 62 end
            local h = fdb.height
            StyleBar(fb, w, h, BarTexture(fdb.texture), BgTexture(fdb.bgTexture), db.border.forces and db.border or nil, 0.8)
            fb:ClearAllPoints()
            local x0 = right and (width - PAD - w) or PAD
            fb:SetPoint("TOPLEFT", f, "TOPLEFT", x0, y)
            local cr, cg, cb
            if done then cr, cg, cb = RGB(db.objectives.doneColor)
            elseif fdb.useAccent then cr, cg, cb = T:Accent()
            else cr, cg, cb = RGB(fdb.color) end
            FillBar(fb, (fc.total or 0) > 0 and (fc.raw or 0) / fc.total or (done and 1 or 0), cr, cg, cb, (not done) and fdb.gradient or nil)
            fb:Show()
            -- current pull: one StatusBar per pulled mob, chained after the fill
            local pr, pg, pb = cr, cg, cb
            if not fdb.pull.useBarColor then pr, pg, pb = RGB(fdb.pull.color) end
            pc.active, pc.show, pc.d = true, (fdb.pull.show and not done) and true or false, d
            pc.fb, pc.w, pc.h, pc.tex = fb, fb.innerW, h, BarTexture(fdb.texture)
            pc.r, pc.g, pc.b, pc.a = pr, pg, pb, fdb.pull.alpha
            pc.max = max(1, fc.total or 1)
            self:PaintPull()
            -- compact text in / beside the bar
            if pctPos ~= "LABEL" then
                local cfs = self.fCompact
                ApplyText(cfs, fdb.text)
                cfs:SetWidth(0)
                cfs:SetText(compact)
                cfs:ClearAllPoints()
                if pctPos == "BAR" or done then
                    cfs:SetTextColor(1, 1, 1)
                    cfs:SetPoint("CENTER", fb, "CENTER", 0, 0)
                else
                    cfs:SetTextColor(textR, textG, textB)
                    if right then cfs:SetPoint("RIGHT", fb, "LEFT", -4, 0)
                    else cfs:SetPoint("LEFT", fb, "RIGHT", 4, 0) end
                end
                cfs:Show()
            end
            y = y - h - gap
            return fb
        end
        return Label, Bar
    end

    local forcesBarFrame
    if forcesUnder then
        local Label, Bar = ForcesBlock()
        if not anchorY then anchorY = y end
        forcesBarFrame = Bar()
        y = y + gap - 2
        Label()
        y = y - 7
    end

    if thrShown and not thrAbove then y = y - thrRowH end

    ---------------------------------------------------------------- threshold labels
    local anchorBar = barAnchor or forcesBarFrame
    if thrShown and anchorBar then
        self:LayoutThresholds(d, anchorBar, barW, thrAbove, segments, anchorY or 0)
    end

    ---------------------------------------------------------------- objectives
    local odb = db.objectives
    local anyObj = false
    if odb.show then
        for i, c in ipairs(d.crit or {}) do
            local o = self:ObjRow(i)
            anyObj = true
            local name = c.name or ""
            if (c.total or 0) > 1 then name = ("%d/%d %s"):format(c.qty or 0, c.total, name) end
            ApplyText(o.name, odb.text)
            ApplyText(o.time, odb.text)
            o.name:SetTextColor(RGB(c.done and odb.doneColor or odb.color))
            -- time + split text
            local t = d.times and d.times[c.index]
            local ref = self:RefSplit(d, c.index)
            local parts = {}
            if c.done and t and odb.times then
                local dr, dg, db2 = RGB(odb.doneColor)
                parts[#parts + 1] = Hex(dr, dg, db2) .. Clock(t) .. "|r"
            end
            if ref then
                if c.done and t then
                    local diff = t - ref
                    local cr, cg, cb = RGB(diff <= 0 and odb.fasterColor or odb.slowerColor)
                    if odb.deltaOnly then
                        parts[#parts + 1] = "(" .. Hex(cr, cg, cb) .. Delta(diff) .. "|r)"
                    else
                        parts[#parts + 1] = "(|cff999999" .. Clock(ref) .. "|r, " .. Hex(cr, cg, cb) .. Delta(diff) .. "|r)"
                    end
                elseif odb.alwaysSplits then
                    parts[#parts + 1] = "|cff999999(" .. Clock(ref) .. ")|r"
                end
            end
            local timeText = table.concat(parts, "  ")
            o.time:SetWidth(0)
            o.time:SetText(timeText)
            local tw = timeText ~= "" and (o.time:GetUnboundedStringWidth() or 0) or 0
            o.name:SetWidth(0)
            o.name:SetText(name)
            local nameW = min(o.name:GetUnboundedStringWidth() or 0, innerW - tw - (tw > 0 and 4 or 0))
            o.name:SetWidth(max(10, nameW + 1))
            o.name:ClearAllPoints()
            o.time:ClearAllPoints()
            local oy = y + odb.y
            local timeOuter = (odb.timePos == "RIGHT") == right   -- time on the aligned edge
            if tw > 0 and timeOuter then
                Row(o.time, oy, odb.x)
                if right then o.name:SetPoint("TOPRIGHT", o.time, "TOPLEFT", -4, 0)
                else o.name:SetPoint("TOPLEFT", o.time, "TOPRIGHT", 4, 0) end
            else
                Row(o.name, oy, odb.x)
                if right then o.time:SetPoint("TOPRIGHT", o.name, "TOPLEFT", -4, 0)
                else o.time:SetPoint("TOPLEFT", o.name, "TOPRIGHT", 4, 0) end
            end
            o.name:Show()
            o.time:SetShown(tw > 0)
            y = y - max(o.name:GetStringHeight() or 12, odb.text.size) - odb.gap
        end
    end

    if hasForces and not forcesUnder then
        if anyObj then y = y - 5 end
        local Label, Bar = ForcesBlock()
        Label()
        y = y - 2
        Bar()
    end

    ---------------------------------------------------------------- extras
    if db.accentStrip then
        local px = GUI:Pixel(f) * 2
        f.accent:ClearAllPoints()
        f.accent:SetPoint("TOP" .. H, f, "TOP" .. H, right and -1 or 1, -1)
        f.accent:SetPoint("BOTTOM" .. H, f, "BOTTOM" .. H, right and -1 or 1, 1)
        f.accent:SetWidth(px)
        f.accent:SetVertexColor(T:Accent())
        f.accent:Show()
    else
        f.accent:Hide()
    end

    if MP.previewTimer and d.preview then
        local m = self.mark
        T:ApplyFont(m, 8)
        m:SetText("PREVIEW")
        m:SetTextColor(0.6, 0.6, 0.6)
        m:ClearAllPoints()
        m:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 3)
        m:Show()
    end

    local height = max(40, -y + PAD - gap)
    f:SetHeight(height)
    local s = db.scale
    local hw, hh = U.Round(width * s), U.Round(height * s)
    if hw ~= self.holderW or hh ~= self.holderH then
        self.holderW, self.holderH = hw, hh
        GUI:SetMoverSize(MP.TIMER_MOVER, hw, hh)
    end
    lv.valid = true
end

-- threshold texts: +3 / +2 countdowns (greyed once lost), +1 = time left
function TM:LayoutThresholds(d, bar, barW, above, segments, barTopY)
    local db = DB()
    local thr = db.thresholds
    local lim = d.limit or 0
    local t3, t2 = d.t3 or lim * 0.6, d.t2 or lim * 0.8
    local f = self.frame
    local right = db.align ~= "LEFT"
    local barLeft = right and (db.width - PAD - barW) or PAD
    local barH = bar:GetHeight() or 8
    local labels = {}

    local lvThr = self.lv.thr
    local function Set(key, thresholdTime, isPlus1)
        local cfg = thr[key]
        if not cfg.show then return end
        local fs = self.th[key]
        ApplyText(fs, thr.text, cfg.size or thr.text.size)
        local text, r, g, b = ThresholdValue(d, db, key, thresholdTime, isPlus1, segments)
        fs:SetJustifyH("CENTER")
        PinWidth(fs, text)
        ColorCached(fs, r, g, b, 1)
        labels[#labels + 1] = { fs = fs, cfg = cfg, w = fs:GetWidth() or 30, key = key, t = thresholdTime }
        lvThr[#lvThr + 1] = { fs = fs, key = key, t = thresholdTime, plus1 = isPlus1 }
    end

    Set("plus3", t3)
    Set("plus2", t2)
    Set("plus1", lim, true)

    local gapPx = GUI:Pixel(f) * (db.bar.segmentGap or 2)
    local yAbove = barTopY + 2
    local yBelow = barTopY - barH - 2
    for _, L in ipairs(labels) do
        local x   -- center x relative to the frame's left edge
        if L.key == "plus1" then
            x = barLeft + barW - L.w / 2
        elseif segments then
            x = barLeft + barW * L.t / lim - gapPx / 2 - L.w / 2
        else
            x = barLeft + barW * L.t / lim
        end
        L.x = x
    end
    -- ticks style with +1: +3 / +2 move left (never right) until nothing overlaps
    if not segments and thr.plus1.show then
        table.sort(labels, function(a, b) return a.x > b.x end)
        for i = 2, #labels do
            local prev, cur = labels[i - 1], labels[i]
            local maxX = prev.x - prev.w / 2 - 4 - cur.w / 2
            if cur.x > maxX then cur.x = maxX end
        end
    end
    for _, L in ipairs(labels) do
        L.x = max(barLeft + L.w / 2, L.x)
        L.fs:ClearAllPoints()
        if above then
            L.fs:SetPoint("BOTTOM", f, "TOPLEFT", L.x + L.cfg.x, yAbove + L.cfg.y)
        else
            L.fs:SetPoint("TOP", f, "TOPLEFT", L.x + L.cfg.x, yBelow + L.cfg.y)
        end
        L.fs:Show()
    end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local EVENTS = {
    "PLAYER_ENTERING_WORLD", "CHALLENGE_MODE_START", "CHALLENGE_MODE_COMPLETED", "CHALLENGE_MODE_RESET",
    "WORLD_STATE_TIMER_START", "WORLD_STATE_TIMER_STOP", "ZONE_CHANGED_NEW_AREA",
    "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED",
}

local function RenderShown()
    if TM.shown then TM:Render() end
end

function TM:OnEvent(event, ...)
    if event == "SCENARIO_CRITERIA_UPDATE" then
        if run and not run.completed then
            self:ReadElapsed(run)      -- boss kill times use the current clock
            critCountdown = CRIT_SAFETY
            local changed = self:ReadCriteria(run)
            if run.allDone then self:Complete() elseif changed then self:Render() end
        end
        return
    elseif event == "CHALLENGE_MODE_DEATH_COUNT_UPDATED" then
        if run and not run.completed then
            self:ReadElapsed(run)
            if self:ReadDeaths(run) then self:Render() end
        end
        return
    elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
        -- pixel borders / gaps depend on the effective scale (the timer used to
        -- re-layout every second; now it only lays out on changes)
        C_Timer.After(0.1, RenderShown)
        return
    elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED"
        or event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" then
        self:QueuePull()
        return
    elseif event == "WORLD_STATE_TIMER_START" and run then
        run.timerID = nil       -- re-find (death penalty / restart re-syncs the clock)
    end
    self:Check(event)
    if event == "PLAYER_ENTERING_WORLD" then
        -- a /reload inside a key: the challenge data may arrive late
        C_Timer.After(10, function() if TM.enabled and TM.eventsOn then TM:Check("RECHECK") end end)
    end
end

function TM:Enable()
    self.enabled = true
    self:Build()
    GUI:SetMoverEnabled(MP.TIMER_MOVER, DB().enabled)
    if not DB().enabled then return end
    for _, e in ipairs(EVENTS) do GUI:RegisterEvent(e, TM, "OnEvent") end
    self.eventsOn = true
    if not self.purged then
        self.purged = true
        C_Timer.After(2, function() TM:PurgeOldSplits() end)
    end
    self:Check("ENABLE")
end

function TM:Disable()
    self.enabled = false
    GUI:UnregisterAllEvents(TM)
    runEvOn, pullEvOn = false, false
    self.eventsOn = false
    self:StopTicker()
    run = nil
    if self.frame then self.frame:Hide() end
    GUI:SetMoverEnabled(MP.TIMER_MOVER, false)
end

function TM:Refresh()
    if not self.frame then self:Build() end
    local on = DB().enabled
    GUI:SetMoverEnabled(MP.TIMER_MOVER, on)
    if on and not self.eventsOn then
        self:Enable()
    elseif not on and self.eventsOn then
        GUI:UnregisterAllEvents(TM)
        runEvOn, pullEvOn = false, false
        self.eventsOn = false
        self:StopTicker()
        run = nil
    end
    self:SyncRunEvents()
    self:Render()
end
