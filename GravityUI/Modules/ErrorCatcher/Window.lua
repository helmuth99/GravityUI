-------------------------------------------------------------------------------
-- GravityUI - Error Catcher: window
--   filter tabs GravityUI | Other addons | All, session choice, list (time,
--   addon, short text, xN) on the left, the full report (message, stack,
--   locals) in a markable / copyable box on the right, Copy / Clear /
--   Previous / Next. Escape closes. Built on first open.
-- The report text stays English on purpose: it is meant for bug reports.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI:GetModule("ErrorCatcher")
if not M then return end
local EC = M.EC
local W, T = GUI.Widgets, GUI.Theme
local G = M.G

local WIDTH, HEIGHT = 940, 580
local TOP, TOOL_H, BOTTOM = 52, 32, 44
local LIST_W, ROW_H = 350, 20

local KIND_SHORT = { blocked = "Blocked", forbidden = "Forbidden", warning = "Warning" }
local KIND_LONG = { error = "Lua error", blocked = "Blocked action", forbidden = "Forbidden action", warning = "Lua warning" }

local win
local view = {}          -- entries shown, newest first
local selected           -- entry in the detail box
local offset = 0
local detailText = ""

-------------------------------------------------------------------------------
-- Data
-------------------------------------------------------------------------------
local function SessionMatch(e, sess)
    if sess == "current" then return e.session == EC.session end
    if sess == "previous" then return e.session == EC.session - 1 end
    return true
end

local function FilterMatch(e, filter)
    if filter == "gui" then return e.gui and true or false end
    if filter == "other" then return not e.gui end
    return true
end

local function BuildView()
    local g = G()
    wipe(view)
    local pos = {}
    for i, e in ipairs(EC:Entries()) do
        if SessionMatch(e, g.sessionView) and FilterMatch(e, g.filter) then
            view[#view + 1] = e
            pos[e] = i
        end
    end
    table.sort(view, function(a, b)
        local ta, tb = a.last or a.time or 0, b.last or b.time or 0
        if ta ~= tb then return ta > tb end
        return pos[a] > pos[b]
    end)
end

local function TabCounts()
    local sess = G().sessionView
    local gui, other = 0, 0
    for _, e in ipairs(EC:Entries()) do
        if SessionMatch(e, sess) then
            if e.gui then gui = gui + 1 else other = other + 1 end
        end
    end
    return gui, other, gui + other
end

local function Esc(s) return (tostring(s or ""):gsub("|", "||")) end

-- first line, without the path up to the addon folder and the event prefix
local function Short(e)
    local m = (e.msg or ""):match("^[^\n]*") or ""
    m = m:gsub("^LUA_WARNING: ", ""):gsub("^%[ADDON_ACTION_%u+%] ", "")
    local p = m:match("^[^%s]-AddOns[/\\][^/\\]+[/\\]()")
    if p then m = m:sub(p) end
    local kind = KIND_SHORT[e.kind]
    if kind then m = GUI:Tr(kind) .. ": " .. m end
    return Esc(m)
end

local function Report(e)
    local out = {}
    local function Add(s) out[#out + 1] = s end
    Add(("%s - %s - x%d"):format(KIND_LONG[e.kind] or "Lua error", tostring(e.addon or "?"), tonumber(e.count) or 1))
    local when = date("%Y-%m-%d %H:%M:%S", e.time or 0)
    if e.last and e.time and e.last ~= e.time then when = when .. "  (last: " .. date("%H:%M:%S", e.last) .. ")" end
    Add("Time: " .. when)
    Add(("Session: %d%s"):format(tonumber(e.session) or 0, e.session == EC.session and " (current)" or ""))
    Add(("Game: %s   GravityUI: %s   Client: %s   Locale: %s"):format(tostring(e.game or "?"), tostring(e.ver or "?"),
        GUI.isForever and "WoW Forever" or "Retail", tostring(GetLocale and GetLocale() or "?")))
    if e.gui then Add("GravityUI is involved (stack / message).") end
    Add("")
    Add("Message:")
    Add(e.msg or "?")
    if e.stack then
        Add("")
        Add("Stack:")
        Add(e.stack)
    end
    if e.locals then
        Add("")
        Add("Locals:")
        Add(e.locals)
    end
    return table.concat(out, "\n")
end
M.Report = Report

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------
local function PaintRow(r)
    local ar, ag, ab = T:Accent()
    if r.entry and r.entry == selected then
        r.bg:SetVertexColor(ar, ag, ab, 0.28)
    elseif r.hover and r.entry then
        local pr, pg, pb = T:Color("panelLight")
        r.bg:SetVertexColor(pr, pg, pb, 0.9)
    elseif r.index % 2 == 0 then
        r.bg:SetVertexColor(1, 1, 1, 0.03)
    else
        r.bg:SetVertexColor(0, 0, 0, 0)
    end
    if r.entry and r.entry.gui then
        r.mark:SetVertexColor(ar, ag, ab, 1)
        r.mark:Show()
        r.addon:SetTextColor(ar, ag, ab)
    else
        r.mark:Hide()
        r.addon:SetTextColor(T:Color("text"))
    end
end

local Select

local function NewRow(parent, i)
    local r = CreateFrame("Button", nil, parent)
    r.index = i
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 2, -2 - (i - 1) * ROW_H)
    r:SetPoint("TOPRIGHT", -2, -2 - (i - 1) * ROW_H)
    r:RegisterForClicks("LeftButtonUp")
    r.bg = W:Tex(r, "BACKGROUND")
    r.bg:SetAllPoints()
    r.mark = W:Tex(r, "ARTWORK")
    r.mark:SetWidth(3)
    r.mark:SetPoint("TOPLEFT")
    r.mark:SetPoint("BOTTOMLEFT")
    local function Cell(colorKey)
        local fs = W:Text(r, 11, colorKey)
        fs.guiNoTr = true      -- names / messages are never translated
        return fs
    end
    r.time = Cell("textDim")
    r.time:SetPoint("LEFT", 8, 0)
    r.time:SetWidth(50)
    r.addon = Cell()
    r.addon:SetPoint("LEFT", 60, 0)
    r.addon:SetWidth(86)
    r.count = Cell("textDim")
    r.count:SetPoint("RIGHT", -6, 0)
    r.count:SetWidth(38)
    r.count:SetJustifyH("RIGHT")
    r.msg = Cell()
    r.msg:SetPoint("LEFT", 150, 0)
    r.msg:SetPoint("RIGHT", r.count, "LEFT", -4, 0)
    r:SetScript("OnClick", function(self) if self.entry then Select(self.entry) end end)
    r:SetScript("OnEnter", function(self)
        self.hover = true
        PaintRow(self)
    end)
    r:SetScript("OnLeave", function(self)
        self.hover = false
        PaintRow(self)
    end)
    return r
end

-------------------------------------------------------------------------------
-- Refresh
-------------------------------------------------------------------------------
local function IndexOf(e)
    for i, v in ipairs(view) do
        if v == e then return i end
    end
    return nil
end

local function EnsureVisible(i)
    if not (win and i) then return end
    local n = #win.rows
    if i <= offset then offset = i - 1 end
    if i > offset + n then offset = i - n end
end

local function SetDetail(text)
    detailText = text or ""
    win.box:SetText(Esc(detailText))
    if win.box.editBox.SetCursorPosition then win.box.editBox:SetCursorPosition(0) end
end

local function PaintTabs()
    local g = G()
    local gui, other, all = TabCounts()
    local counts = { gui = gui, other = other, all = all }
    local ar, ag, ab = T:Accent()
    for key, b in pairs(win.tabs) do
        b.text:SetText(GUI:Tr(b.label) .. " (" .. counts[key] .. ")")
        if g.filter == key then
            GUI:SetBackdropColor(b, ar * 0.30, ag * 0.30, ab * 0.30, 1)
            b.text:SetTextColor(ar, ag, ab)
        else
            GUI:SetBackdropColor(b, T:Color("panelLight"))
            b.text:SetTextColor(T:Color("text"))
        end
    end
end

local function UpdateStatus(extra)
    local i = selected and IndexOf(selected)
    local parts = {}
    if #view > 0 then parts[#parts + 1] = GUI:Tr("%d of %d"):format(i or 0, #view) end
    local mode = EC:Mode()
    if mode == "buggrabber" then
        parts[#parts + 1] = GUI:Tr("Errors come from BugGrabber")
    elseif mode == "own" and not EC:HandlerActive() and not EC.bridged then
        parts[#parts + 1] = GUI:Tr("Another addon replaced the error handler")
    end
    if EC.dropped > 0 then parts[#parts + 1] = GUI:Tr("Not stored (error flood): %d"):format(EC.dropped) end
    if extra then parts[#parts + 1] = extra end
    win.status:SetText(table.concat(parts, "   ·   "))
end

local function Render()
    local n = #win.rows
    offset = math.max(0, math.min(offset, #view - n))
    for i, r in ipairs(win.rows) do
        local e = view[i + offset]
        r.entry = e
        if e then
            r.time:SetText(date("%H:%M:%S", e.last or e.time or 0))
            r.addon:SetText(Esc(e.addon or "?"))
            r.msg:SetText(Short(e))
            local c = tonumber(e.count) or 1
            r.count:SetText(c > 1 and ("x" .. (c > 999 and "999+" or c)) or "")
            r:Show()
        else
            r:Hide()
        end
        PaintRow(r)
    end
    if #view == 0 then
        local any = #EC:Entries() > 0
        win.empty:SetText(any and GUI:Tr("No errors in this view.") or GUI:Tr("No errors - everything fine."))
        win.empty:Show()
    else
        win.empty:Hide()
    end
    win.prev:SetAlpha((selected and (IndexOf(selected) or 1) > 1) and 1 or 0.4)
    win.next:SetAlpha((selected and (IndexOf(selected) or #view) < #view) and 1 or 0.4)
end

Select = function(e)
    selected = e
    if e then
        EnsureVisible(IndexOf(e))
        SetDetail(Report(e))
    else
        SetDetail("")
    end
    Render()
    UpdateStatus()
end

function M:RefreshWindow()
    if not (win and win:IsShown()) then return end
    -- whatever arrives while the window is open has been seen
    if EC.newCount > 0 then EC:MarkSeen() end
    BuildView()
    PaintTabs()
    win.session:Refresh()
    if not (selected and IndexOf(selected)) then selected = view[1] end
    Select(selected)
end

-------------------------------------------------------------------------------
-- Actions
-------------------------------------------------------------------------------
local function Step(delta)
    if #view == 0 then return end
    local i = (selected and IndexOf(selected)) or 0
    i = math.max(1, math.min(#view, i + delta))
    Select(view[i])
end

local function Copy()
    if not selected then return end
    win.box:HighlightAll()
    UpdateStatus(GUI:Tr("Marked - press Ctrl+C to copy"))
end

local function ClearView()
    local n = #view
    if n == 0 then return end
    local set = {}
    for _, e in ipairs(view) do set[e] = true end
    W:Confirm(GUI:Tr("Delete the %d errors shown in this view?"):format(n), function()
        EC:Clear(function(e) return set[e] end)
        selected = nil
        M:RefreshWindow()
    end)
end

local function ClearAll()
    if #EC:Entries() == 0 then return end
    W:Confirm(GUI:Tr("Delete all stored errors?"), function()
        EC:Clear()
        selected = nil
        M:RefreshWindow()
    end)
end

-------------------------------------------------------------------------------
-- Build
-------------------------------------------------------------------------------
local SESSION_ITEMS = {
    { value = "current", text = "Current session" },
    { value = "previous", text = "Previous session" },
    { value = "all", text = "All sessions" },
}

local function Build()
    local f = W:Window("GravityUI_ErrorCatcher", WIDTH, HEIGHT, "Error Catcher")
    win = f

    -- tool row: filter tabs, status, session choice
    f.tabs = {}
    local x = 12
    for _, t in ipairs({ { "gui", "GravityUI", 118 }, { "other", "Other addons", 140 }, { "all", "All", 84 } }) do
        local key = t[1]
        local b = W:Button(f, t[2], t[3], 22, function()
            G().filter = key
            selected = nil
            offset = 0
            M:RefreshWindow()
        end)
        b.label = t[2]
        b.text.guiNoTr = true     -- label + count, translated in PaintTabs
        b:SetPoint("TOPLEFT", x, -TOP)
        x = x + t[3] + 6
        f.tabs[key] = b
    end
    f.session = W:Dropdown(f, nil, 170, SESSION_ITEMS, function() return G().sessionView end, function(v)
        G().sessionView = v
        selected = nil
        offset = 0
        M:RefreshWindow()
    end)
    f.session:SetPoint("TOPRIGHT", -12, -TOP)
    -- module options (closes this window, the options page takes over)
    f.options = W:Button(f, "Options", 86, 22, function()
        f:Hide()
        GUI.Options:Open("errorcatcher")
    end)
    W:SetTooltip(f.options, "Options", "Error Catcher settings: Icon Catcher color, chat message, sound, Lua warnings.")
    f.options:SetPoint("RIGHT", f.session, "LEFT", -8, 0)
    f.status = W:Text(f, 11, "textDim")
    f.status.guiNoTr = true
    f.status:SetPoint("LEFT", f.tabs.all, "RIGHT", 14, 0)
    f.status:SetPoint("RIGHT", f.options, "LEFT", -10, 0)

    -- list
    local listH = HEIGHT - TOP - TOOL_H - BOTTOM
    local list = CreateFrame("Frame", nil, f)
    list:SetPoint("TOPLEFT", 12, -(TOP + TOOL_H))
    list:SetSize(LIST_W, listH)
    GUI:Style(list, "control")
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 3
        Render()
    end)
    f.list = list
    f.rows = {}
    for i = 1, math.floor((listH - 4) / ROW_H) do f.rows[i] = NewRow(list, i) end
    f.empty = W:Text(list, 12, "textDim")
    f.empty.guiNoTr = true
    f.empty:SetPoint("CENTER")

    -- detail (markable / copyable; typing is undone)
    f.box = W:MultiLineBox(f, WIDTH - LIST_W - 36, listH)
    f.box:SetPoint("TOPLEFT", list, "TOPRIGHT", 12, 0)
    f.box.editBox:SetScript("OnTextChanged", function(self, user)
        if user then self:SetText(Esc(detailText)) end
    end)

    -- bottom row
    local function Btn(text, w, fn, variant, tip)
        local b = W:Button(f, text, w, 24, fn, variant)
        if tip then W:SetTooltip(b, text, tip) end
        return b
    end
    local clearView = Btn("Clear view", 110, ClearView, nil, "Deletes the errors shown in the list (asks first).")
    clearView:SetPoint("BOTTOMLEFT", 12, 12)
    local clearAll = Btn("Clear all", 96, ClearAll, "danger", "Deletes every stored error of all sessions (asks first).")
    clearAll:SetPoint("LEFT", clearView, "RIGHT", 6, 0)
    local copy = Btn("Copy", 96, Copy, "primary", "Marks the whole report: press Ctrl+C and paste it in the GravityUI Discord.")
    copy:SetPoint("BOTTOMRIGHT", -12, 12)
    f.next = Btn("Next", 86, function() Step(1) end, nil, "Older error")
    f.next:SetPoint("RIGHT", copy, "LEFT", -6, 0)
    f.prev = Btn("Previous", 86, function() Step(-1) end, nil, "Newer error")
    f.prev:SetPoint("RIGHT", f.next, "LEFT", -6, 0)
    local hint = W:Text(f, 11, "textDim")
    hint:SetPoint("LEFT", clearAll, "RIGHT", 12, 0)
    hint:SetPoint("RIGHT", f.prev, "LEFT", -12, 0)
    hint:SetText("Report a bug: Copy, Ctrl+C, paste it in the GravityUI Discord.")

    f:SetScript("OnShow", function() M:RefreshWindow() end)
    return f
end

function M:ShowWindow()
    if not win then Build() end
    selected = nil
    offset = 0
    if win:IsShown() then
        self:RefreshWindow()
    else
        win:Show()
    end
end

function M:HideWindow()
    if win then win:Hide() end
end

function M:IsWindowShown()
    return win and win:IsShown() or false
end
