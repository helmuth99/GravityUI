-------------------------------------------------------------------------------
-- GravityUI - Performance Monitor (window around GUI.Perf, Core/Events.lua)
--
-- Small movable window: start / stop, live top list (1 update per second),
-- traffic lights per row and for the whole addon, "by module" view, copy box,
-- optional auto start on pull. The measuring itself lives in the core engine:
-- no overhead while nothing is measured, the window is built on first open.
-- Measurement data is never saved; window settings are account-wide.
-------------------------------------------------------------------------------
local _, GUI = ...
local W, T, U = GUI.Widgets, GUI.Theme, GUI.Utils

-------------------------------------------------------------------------------
-- Traffic lights. Each value is graded on its own, the worse grade wins.
-------------------------------------------------------------------------------
-- Calibrated on play impact: 10 ms/s = 1 % of the time, 16.7 ms = one frame
-- at 60 FPS. Many tiny calls stay green; spikes that can be felt go red.
-- one row (event / hook / module)
local ROW_MSPS_GOOD, ROW_MSPS_OK = 3, 10    -- ms per measured second
local ROW_MAX_GOOD,  ROW_MAX_OK  = 4, 12    -- slowest single call in ms
-- the whole addon (header)
local ALL_MSPS_GOOD, ALL_MSPS_OK = 5, 15    -- ms per measured second, all top-level work
local ALL_PEAK_GOOD, ALL_PEAK_OK = 6, 14    -- busiest single frame in ms
-- good / okay / needs work
local LIGHT = { { 0.30, 0.85, 0.40 }, { 1.00, 0.78, 0.20 }, { 1.00, 0.32, 0.32 } }
local LIGHT_TEXT = { "Good", "Okay", "Needs work" }

local PM = GUI:NewModule("PerformanceMonitor", {
    label = "Performance Monitor",
    desc  = "Small profiler window: which GravityUI module costs how much, live, also in raids and dungeons.",
    key   = "perfmonitor",
    order = 97,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {},
})

-- account-wide (a debug tool, not part of a profile)
GUI:RegisterGlobalDefaults("perfmonitor", {
    rows = 15, scale = 1, alpha = 0.95, auto = false,
    sort = "total", byModule = false, collapsed = false,
})
local function G() return GUI.db.global.perfmonitor end
PM.G = G
PM.ROW_LIMITS = { ROW_MSPS_GOOD, ROW_MSPS_OK, ROW_MAX_GOOD, ROW_MAX_OK }
PM.ALL_LIMITS = { ALL_MSPS_GOOD, ALL_MSPS_OK, ALL_PEAK_GOOD, ALL_PEAK_OK }

local Perf = GUI.Perf

-- grade of a value pair -> level (1..3), reason text
local function Grade(msps, max, mg, mo, xg, xo)
    local a = (msps < mg and 1) or (msps < mo and 2) or 3
    local b = (max < xg and 1) or (max < xo and 2) or 3
    local level = math.max(a, b)
    local reason
    if level == 1 then
        reason = ("%.2f ms/s, spike %.2f ms - fine"):format(msps, max)
    elseif a >= b then
        reason = ("%.2f ms/s - above %s ms/s"):format(msps, tostring(a == 3 and mo or mg))
    else
        reason = ("spike %.2f ms - above %s ms"):format(max, tostring(b == 3 and xo or xg))
    end
    return level, reason
end
PM.Grade = Grade

-------------------------------------------------------------------------------
-- Data for the view
-------------------------------------------------------------------------------
local SORTERS = {
    total = function(a, b) return a.total > b.total end,
    calls = function(a, b) return a.calls > b.calls end,
    avg   = function(a, b) return a.avg > b.avg end,
    max   = function(a, b) return a.max > b.max end,
}

function PM:Results()
    local rows = G().byModule and Perf:ModuleRows() or Perf:Rows()
    local secs = math.max(0.001, Perf:Elapsed() / 1000)
    for _, r in ipairs(rows) do
        r.avg = r.calls > 0 and r.total / r.calls or 0
        r.msps = r.total / secs
        r.level, r.reason = Grade(r.msps, r.max, ROW_MSPS_GOOD, ROW_MSPS_OK, ROW_MAX_GOOD, ROW_MAX_OK)
    end
    table.sort(rows, SORTERS[G().sort] or SORTERS.total)
    local total = Perf.topTotal or 0
    local s = {
        secs = secs, total = total, msps = total / secs, peak = Perf.peakFrame or 0,
        share = total / (secs * 1000) * 100,
    }
    s.level, s.reason = Grade(s.msps, s.peak, ALL_MSPS_GOOD, ALL_MSPS_OK, ALL_PEAK_GOOD, ALL_PEAK_OK)
    return rows, s
end

-- addon memory: refreshed at most every 30 s and never in combat (the update
-- walks every addon's heap and itself shows up as a spike in the profile)
local MEM_INTERVAL = 30
local memKB, memAt = nil, -100
local function Memory()
    local now = GetTime()
    if now - memAt >= MEM_INTERVAL and not InCombatLockdown() and UpdateAddOnMemoryUsage and GetAddOnMemoryUsage then
        memAt = now
        UpdateAddOnMemoryUsage()
        memKB = GetAddOnMemoryUsage(GUI.name or "GravityUI")
    end
    return memKB
end

local function Hex(c) return ("%02x%02x%02x"):format(c[1] * 255, c[2] * 255, c[3] * 255) end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local WIDTH, TITLE_H, TOOL_H, INFO_H, HEAD_H, ROW_H = 600, 26, 30, 36, 18, 17
local COLS = { { "total", "Total ms", 64 }, { "calls", "Calls", 56 }, { "avg", "Avg ms", 56 }, { "max", "Max ms", 56 } }

local win, ticker
local offset = 0

local function SetDot(tex, level)
    local c = LIGHT[level or 1]
    tex:SetVertexColor(c[1], c[2], c[3], 1)
end

local function SavePosition(f)
    local p, _, rp, x, y = f:GetPoint(1)
    G().point = { p or "CENTER", rp or "CENTER", x or 0, y or 0 }
end

local function ApplyPosition(f)
    f:ClearAllPoints()
    local pt = G().point
    if type(pt) == "table" then
        f:SetPoint(pt[1], UIParent, pt[2], pt[3], pt[4])
    else
        f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -260, -160)
    end
end

local function NewRow(parent, i)
    local r = CreateFrame("Frame", nil, parent)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 8, -(i - 1) * ROW_H)
    r:SetPoint("TOPRIGHT", -8, -(i - 1) * ROW_H)
    r:EnableMouse(true)
    local dot = r:CreateTexture(nil, "ARTWORK")
    dot:SetTexture(GUI.Media.tex.circle)
    dot:SetSize(8, 8)
    dot:SetPoint("LEFT", 0, 0)
    r.dot = dot
    r.name = W:Text(r, 11)
    r.name:SetPoint("LEFT", 14, 1)
    r.name:SetPoint("RIGHT", r, "RIGHT", -(64 + 56 * 3 + 8), 1)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    -- share of the total time, in the row's traffic light color
    local bar = r:CreateTexture(nil, "BACKGROUND")
    bar:SetTexture(GUI.Media.tex.white)
    bar:SetHeight(2)
    bar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 14, 1)
    r.bar = bar
    r.vals = {}
    local x = 0
    for c = #COLS, 1, -1 do
        local fs = W:Text(r, 11)
        fs:SetJustifyH("RIGHT")
        fs:SetWidth(COLS[c][3])
        fs:SetPoint("RIGHT", r, "RIGHT", -x, 1)
        x = x + COLS[c][3]
        r.vals[c] = fs
    end
    r:SetScript("OnEnter", function(self)
        if not self.data then return end
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(self.data.name, 1, 1, 1, true)
        local c = LIGHT[self.data.level]
        GameTooltip:AddLine(LIGHT_TEXT[self.data.level] .. ": " .. self.data.reason, c[1], c[2], c[3], true)
        if self.data.module then GameTooltip:AddLine("Module: " .. self.data.module, 0.7, 0.7, 0.7) end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return r
end

local function Build()
    local f = CreateFrame("Frame", "GravityUI_PerfMonitor", UIParent)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    GUI:Style(f, "window")
    f:SetWidth(WIDTH)
    win = f

    -- title bar: drag, double-click = collapse
    local tb = CreateFrame("Button", nil, f)
    tb:SetPoint("TOPLEFT")
    tb:SetPoint("TOPRIGHT")
    tb:SetHeight(TITLE_H)
    tb:RegisterForDrag("LeftButton")
    tb:RegisterForClicks("LeftButtonUp")
    tb:SetScript("OnDragStart", function() f:StartMoving() end)
    tb:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        f:SetUserPlaced(false)
        SavePosition(f)
    end)
    tb:SetScript("OnDoubleClick", function() PM:SetCollapsed(not G().collapsed) end)
    local tbBg = W:Tex(tb, "BACKGROUND", 1)
    tbBg:SetAllPoints()
    local line = W:Tex(tb, "ARTWORK")
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(1)
    T:Bind(tb, function(_, th)
        tbBg:SetVertexColor(th:Color("panel"))
        local r, g, b = th:Accent()
        line:SetVertexColor(r, g, b, 0.6)
    end, "style")
    local title = W:Text(tb, 12)
    title:SetPoint("LEFT", 10, 0)
    title:SetText("Performance Monitor")
    f.titleDot = tb:CreateTexture(nil, "ARTWORK")
    f.titleDot:SetTexture(GUI.Media.tex.circle)
    f.titleDot:SetSize(9, 9)
    f.titleDot:SetPoint("LEFT", title, "RIGHT", 10, 0)
    f.titleInfo = W:Text(tb, 11, "textDim")
    f.titleInfo:SetPoint("LEFT", f.titleDot, "RIGHT", 6, 0)
    local close = W:CloseButton(tb, function() PM:Hide() end)
    close:SetSize(24, 24)
    close:SetPoint("RIGHT", -2, 0)
    close:SetFrameLevel(tb:GetFrameLevel() + 5)
    local fold = CreateFrame("Button", nil, tb)
    fold:SetSize(22, 22)
    fold:SetPoint("RIGHT", close, "LEFT", -2, 0)
    fold:SetFrameLevel(tb:GetFrameLevel() + 5)
    fold.text = W:Text(fold, 14, "textDim")
    fold.text:SetPoint("CENTER")
    fold:SetScript("OnClick", function() PM:SetCollapsed(not G().collapsed) end)
    W:SetTooltip(fold, "Collapse", "Fold the window to its title bar (double-click the title does the same).")
    f.fold = fold

    -- body
    local body = CreateFrame("Frame", nil, f)
    body:SetPoint("TOPLEFT", 0, -TITLE_H)
    body:SetPoint("TOPRIGHT", 0, -TITLE_H)
    f.body = body

    local x = 8
    local function Tool(text, w, fn, tip)
        local b = W:Button(body, text, w, 22, fn)
        b:SetPoint("TOPLEFT", x, -5)
        x = x + w + 6
        if tip then W:SetTooltip(b, text, tip) end
        return b
    end
    f.startBtn = Tool("Start", 90, function()
        if Perf.active then Perf:Stop() else Perf:Start() end
        PM:Refresh()
    end)
    Tool("Reset", 60, function()
        Perf:Reset()
        offset = 0
        PM:Refresh()
    end, "Clears the results (keeps measuring if running).")
    Tool("Copy", 56, function() PM:ShowCopy() end, "The current view as text, to paste into Discord or a bug report.")
    f.modBtn = Tool("By module", 96, function()
        G().byModule = not G().byModule
        offset = 0
        PM:Refresh()
    end, "Sums per module instead of single events / functions.")
    f.autoBtn = Tool("Auto: off", 92, function()
        G().auto = not G().auto
        PM:UpdateAuto()
        PM:Refresh()
    end, "Start on pull (boss or Mythic+ key), stop when it ends. The result stays until Reset or the next start.")

    -- summary
    f.grade = W:Text(body, 16)
    f.grade:SetPoint("TOPRIGHT", -12, -TOOL_H - 2)
    f.grade:SetJustifyH("RIGHT")
    f.info1 = W:Text(body, 11)
    f.info1:SetPoint("TOPLEFT", 10, -TOOL_H - 2)
    f.info1:SetPoint("RIGHT", f.grade, "LEFT", -10, 0)
    f.info1:SetJustifyH("LEFT")
    f.info2 = W:Text(body, 11, "textDim")
    f.info2:SetPoint("TOPLEFT", f.info1, "BOTTOMLEFT", 0, -3)
    f.info2:SetPoint("RIGHT", f.grade, "LEFT", -10, 0)
    f.info2:SetJustifyH("LEFT")

    -- column header (click = sort)
    local head = CreateFrame("Frame", nil, body)
    head:SetPoint("TOPLEFT", 8, -(TOOL_H + INFO_H))
    head:SetPoint("TOPRIGHT", -8, -(TOOL_H + INFO_H))
    head:SetHeight(HEAD_H)
    local hn = W:Text(head, 11, "textDim")
    hn:SetPoint("LEFT", 14, 0)
    f.headName = hn
    f.heads = {}
    local hx = 0
    for c = #COLS, 1, -1 do
        local key, label, w = COLS[c][1], COLS[c][2], COLS[c][3]
        local b = CreateFrame("Button", nil, head)
        b:SetSize(w, HEAD_H)
        b:SetPoint("RIGHT", head, "RIGHT", -hx, 0)
        hx = hx + w
        b.text = W:Text(b, 11, "textDim")
        b.text:SetPoint("RIGHT", 0, 0)
        b.text:SetText(label)
        b.key = key
        b:SetScript("OnClick", function()
            G().sort = key
            PM:Refresh()
        end)
        f.heads[c] = b
    end

    -- rows
    local list = CreateFrame("Frame", nil, body)
    list:SetPoint("TOPLEFT", 0, -(TOOL_H + INFO_H + HEAD_H))
    list:SetPoint("TOPRIGHT", 0, -(TOOL_H + INFO_H + HEAD_H))
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        offset = math.max(0, offset - delta * 3)
        PM:Refresh()
    end)
    f.list = list
    f.rows = {}

    f:SetScript("OnShow", function() PM:StartTicker() end)
    f:SetScript("OnHide", function() PM:StopTicker() end)
    ApplyPosition(f)
    PM:ApplySettings()
    return f
end

function PM:ApplySettings()
    if not win then return end
    local g = G()
    local n = U.Clamp(math.floor(tonumber(g.rows) or 15), 5, 40)
    for i = 1, n do
        if not win.rows[i] then win.rows[i] = NewRow(win.list, i) end
        win.rows[i]:Show()
    end
    for i = n + 1, #win.rows do win.rows[i]:Hide() end
    win.rowCount = n
    win.list:SetHeight(n * ROW_H)
    win.bodyH = TOOL_H + INFO_H + HEAD_H + n * ROW_H + 8
    win.body:SetHeight(win.bodyH)
    win:SetScale(U.Clamp(tonumber(g.scale) or 1, 0.5, 2))
    win:SetAlpha(U.Clamp(tonumber(g.alpha) or 1, 0.2, 1))
    self:SetCollapsed(g.collapsed)
end

function PM:SetCollapsed(on)
    G().collapsed = on and true or false
    if not win then return end
    win.body:SetShown(not on)
    win:SetHeight(on and TITLE_H or (TITLE_H + win.bodyH))
    win.fold.text:SetText(on and "+" or "-")
    self:Refresh()
end

-------------------------------------------------------------------------------
-- Live view
-------------------------------------------------------------------------------
local function Fmt(v) return v >= 100 and ("%.0f"):format(v) or ("%.2f"):format(v) end

function PM:Refresh()
    if not (win and win:IsShown()) then return end
    local g = G()
    local rows, s = self:Results()
    local c = LIGHT[s.level]

    -- title (also visible while collapsed)
    SetDot(win.titleDot, s.level)
    local state = Perf.active and "|cff40d870running|r" or (s.total > 0 and "stopped" or "idle")
    win.titleInfo:SetText(("%s  |cff%s%.2f ms/s|r  %.0f s"):format(state, Hex(c), s.msps, s.secs))
    if g.collapsed then return end

    win.startBtn.text:SetText(Perf.active and "Stop" or "Start")
    win.modBtn.text:SetText(g.byModule and "By event" or "By module")
    win.autoBtn.text:SetText(g.auto and "Auto: pull" or "Auto: off")

    win.grade:SetText(LIGHT_TEXT[s.level])
    win.grade:SetTextColor(c[1], c[2], c[3])
    win.info1:SetText(("%.1f s  -  GravityUI %.1f ms (%.2f%%)  -  %.2f ms/s  -  busiest frame %.2f ms")
        :format(s.secs, s.total, s.share, s.msps, s.peak))
    local fps = GetFramerate and GetFramerate() or 0
    local mem = Memory()
    win.info2:SetText(("FPS %.0f  -  memory %s  -  %s"):format(fps,
        mem and ("%.1f MB"):format(mem / 1024) or "n/a", s.reason))
    win.headName:SetText(g.byModule and "Module" or "Event / function")
    for _, b in ipairs(win.heads) do
        if b.key == g.sort then b.text:SetTextColor(T:Accent()) else b.text:SetTextColor(T:Color("textDim")) end
    end

    local n = win.rowCount or 15
    offset = math.min(offset, math.max(0, #rows - n))
    local listW = win.list:GetWidth() - 16 - 14 - (64 + 56 * 3 + 8)
    local top = rows[1] and math.max(rows[1].total, 0.0001) or 1
    for i = 1, n do
        local r = win.rows[i]
        local d = rows[i + offset]
        r.data = d
        if d then
            local lc = LIGHT[d.level]
            SetDot(r.dot, d.level)
            r.dot:Show()
            r.name:SetText(d.name)
            r.vals[1]:SetText(Fmt(d.total))
            r.vals[2]:SetText(d.calls)
            r.vals[3]:SetText(Fmt(d.avg))
            r.vals[4]:SetText(Fmt(d.max))
            for k = 1, 4 do r.vals[k]:SetTextColor(lc[1], lc[2], lc[3]) end
            r.bar:SetVertexColor(lc[1], lc[2], lc[3], 0.6)
            r.bar:SetWidth(math.max(1, listW * (d.total / top)))
            r.bar:Show()
        else
            r.dot:Hide()
            r.bar:Hide()
            r.name:SetText(i == 1 and offset == 0 and (Perf.active and "Measuring..." or "Press Start (or turn on Auto) to measure.") or "")
            for k = 1, 4 do r.vals[k]:SetText("") end
        end
    end
end

function PM:StartTicker()
    if ticker then return end
    ticker = C_Timer.NewTicker(1, function() PM:Refresh() end)
    self:Refresh()
end

function PM:StopTicker()
    if ticker then ticker:Cancel() end
    ticker = nil
end

-------------------------------------------------------------------------------
-- Copy
-------------------------------------------------------------------------------
function PM:ResultText()
    local rows, s = self:Results()
    local out = {
        ("GravityUI Performance Monitor - %.1f s, %.1f ms total (%.2f%%), %.2f ms/s, busiest frame %.2f ms - %s")
            :format(s.secs, s.total, s.share, s.msps, s.peak, LIGHT_TEXT[s.level]),
        ("%-4s %9s %7s %8s %8s  %s"):format("", "total ms", "calls", "avg ms", "max ms", G().byModule and "module" or "event / function"),
    }
    for i, r in ipairs(rows) do
        if i > 40 then break end
        out[#out + 1] = ("%-4s %9.1f %7d %8.3f %8.2f  %s"):format(("%d."):format(i), r.total, r.calls, r.avg, r.max, r.name)
    end
    return table.concat(out, "\n")
end

local copyWin
function PM:ShowCopy()
    if not copyWin then
        copyWin = W:Window("GravityUI_PerfCopy", 620, 380, "Copy results")
        copyWin:SetFrameStrata("DIALOG")
        local box = W:MultiLineBox(copyWin, 596, 300)
        box:SetPoint("TOPLEFT", 12, -54)
        copyWin.box = box
        local hint = W:Text(copyWin, 11, "textDim")
        hint:SetPoint("BOTTOMLEFT", 14, 10)
        hint:SetText("Ctrl+A, Ctrl+C to copy.")
    end
    copyWin.box:SetText(self:ResultText())
    copyWin:Show()
    copyWin.box:HighlightAll()
end

-------------------------------------------------------------------------------
-- Auto start on pull
-------------------------------------------------------------------------------
-- autoRun: false or the source of the auto start ("encounter" / "challenge");
-- a Mythic+ key is measured as a whole, its boss pulls do not start / stop it
local autoRun = false
local function PullStart(_, event)
    if not G().auto or Perf.active then return end
    Perf:Start()
    autoRun = (event == "CHALLENGE_MODE_START") and "challenge" or "encounter"
    PM:Refresh()
end
local function PullEnd(_, event)
    if autoRun == "challenge" and event == "ENCOUNTER_END" then return end
    if autoRun and Perf.active then Perf:Stop() end
    autoRun = false
    PM:Refresh()
end

function PM:UpdateAuto()
    local on = self:IsEnabled() and G().auto
    for _, e in ipairs({ "ENCOUNTER_START", "CHALLENGE_MODE_START" }) do
        if on then self:RegisterEvent(e, PullStart) else self:UnregisterEvent(e) end
    end
    for _, e in ipairs({ "ENCOUNTER_END", "CHALLENGE_MODE_COMPLETED", "CHALLENGE_MODE_RESET" }) do
        if on then self:RegisterEvent(e, PullEnd) else self:UnregisterEvent(e) end
    end
end

-------------------------------------------------------------------------------
-- Open / close, lifecycle
-------------------------------------------------------------------------------
function PM:Show()
    if not self:IsEnabled() then
        GUI:Print("The Performance Monitor is turned off (Options > Performance Monitor).")
        return
    end
    if not win then Build() end
    win:Show()
    self:StartTicker()   -- a new frame is already shown: OnShow does not fire the first time
end

function PM:Hide()
    if win then win:Hide() end
end

function PM:ToggleWindow()
    if win and win:IsShown() then self:Hide() else self:Show() end
end

function PM:ResetPosition()
    G().point = nil
    if win then ApplyPosition(win) end
end

function PM:OnEnable()
    self:UpdateAuto()
end

function PM:OnDisable()
    if autoRun and Perf.active then Perf:Stop() end
    autoRun = false
    self:Hide()
end

GUI:On("PERF_STATE", PM, function() PM:Refresh() end)
