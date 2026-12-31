-------------------------------------------------------------------------------
-- GravityUI - Damage Meter: death recap window
--
-- One death in its own movable / resizable window (same look as the player
-- breakdown window):
--   header   class icon, "<name> - Death Recap" (class colored), previous /
--            next death of the segment ("Death 2 / 5", order of the Deaths
--            list), report to chat, copy, close (X / Escape)
--   killed   "Killed by <spell> (<source>): <amount>, <overkill> overkill"
--   info     segment, time of day, time into the fight
--   table    time before death, spell, source, amount (+ absorbed / blocked /
--            resisted), health before the hit (bar + %); killing blow marked
-- Data: DM:RecapRows / DM:KilledByText / DM:RecapReportLines (Views.lua /
-- Window.lua). Names, amounts and health may be secret: they only reach
-- SetText / SetFormattedText / status bars. Repainted only while shown
-- (DM:RefreshAll) and only when something changed; rows are pooled.
-------------------------------------------------------------------------------
local _, GUI = ...
local DM = GUI:GetModule("DamageMeter")
if not DM then return end

local T = GUI.Theme
local W = GUI.Widgets

local issecretvalue = DM.issecretvalue
local Plain, PlainString = DM.Plain, DM.PlainString
local MT = DM.MT
local floor, max, min = math.floor, math.max, math.min

local NAME = "GravityUI_DamageMeterRecap"
local MIN_W, MIN_H = 440, 220
local HEAD_H, COLS_H = 30, 18

local RW = { list = {}, scroll = 0 }
DM.RW = RW

local function DB() return DM:DB().recapWindow end
local function FontSize() return DB().fontSize or 12 end
local function Accent() return T:Accent() end

local function Text(parent, size, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(fs, nil, size or FontSize())
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function SavePosition(f)
    local l, t = DM.Num(f:GetLeft()), DM.Num(f:GetTop())
    if not (l and t) then return end
    local s = DM.Num(f:GetEffectiveScale(), 1) / DM.Num(UIParent:GetEffectiveScale(), 1)
    DB().pos = { x = l * s, y = t * s }
end

local function ApplyPosition(f)
    f:ClearAllPoints()
    local p = DB().pos
    if type(p) == "table" and tonumber(p.x) and tonumber(p.y) then
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p.x, p.y)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
    end
end

-------------------------------------------------------------------------------
-- Deaths of a view (chronological, like the meter's Deaths list)
-------------------------------------------------------------------------------
local function DeathList(st, out)
    wipe(out)
    local session = DM:GetSession({ meter = MT.Deaths, session = st.session, sessionID = st.sessionID })
    local src = session and session.combatSources
    if type(src) ~= "table" then return out end
    for i = #src, 1, -1 do
        local s = src[i]
        local rid = s.deathRecapID
        if not issecretvalue(rid) and type(rid) == "number" and rid > 0 and not DM:IsFeigned(s) then
            out[#out + 1] = s
        end
    end
    return out
end

-------------------------------------------------------------------------------
-- Copy window (report text, plain)
-------------------------------------------------------------------------------
local copyWin
local function ShowCopy(lines)
    if not copyWin then
        copyWin = W:Window("GravityUI_DamageMeterRecapCopy", 560, 300, GUI:Tr("Copy death recap"))
        copyWin:SetFrameStrata("DIALOG")
        local box = W:MultiLineBox(copyWin, 530, 192)
        box:SetPoint("TOPLEFT", 15, -56)
        copyWin.box = box
        local sel = W:Button(copyWin, "Select all", 120, 26, function() box:HighlightAll() end, "primary")
        sel:SetPoint("BOTTOMLEFT", 15, 14)
        local hint = W:Text(copyWin, 11, "textDim")
        hint:SetPoint("LEFT", sel, "RIGHT", 12, 0)
        hint:SetText("Select the text, then Ctrl+C.")
    end
    copyWin.box:SetText(table.concat(lines, "\n"))
    copyWin:Show()
    copyWin:Raise()
    copyWin.box:HighlightAll()
end

-------------------------------------------------------------------------------
-- Frame
-------------------------------------------------------------------------------
local function NewRow(f)
    local r = CreateFrame("Button", nil, f.list)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetTexture(GUI.Media.tex.white)
    r.bg:SetAllPoints()
    r.time = Text(r, nil, "RIGHT")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.spell = Text(r)
    r.source = Text(r)
    r.amount = Text(r, nil, "RIGHT")
    r.extra = Text(r, nil, "RIGHT")
    r.hp = CreateFrame("StatusBar", nil, r)
    r.hp:EnableMouse(false)
    r.hpBg = r.hp:CreateTexture(nil, "BACKGROUND")
    r.hpBg:SetTexture(GUI.Media.tex.white)
    r.hpBg:SetAllPoints()
    r.hpBg:SetVertexColor(0, 0, 0, 0.35)
    local tf = CreateFrame("Frame", nil, r.hp)
    tf:SetAllPoints()
    tf:SetFrameLevel(r.hp:GetFrameLevel() + 2)
    r.pct = Text(tf, nil, "CENTER")
    r.pct:SetPoint("CENTER")
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetTexture(GUI.Media.tex.white)
    r.hl:SetAllPoints()
    r.hl:SetVertexColor(1, 1, 1, 0.06)
    r:SetScript("OnEnter", function(self)
        local id = DM:DB().breakdown.spellTooltips and self.spellID or nil
        local info = self.info
        if not (id or info) then return end
        GameTooltip:SetOwner(self, "ANCHOR_NONE")
        GameTooltip:SetPoint("TOPRIGHT", self, "TOPLEFT", -8, 0)
        if id then pcall(GameTooltip.SetSpellByID, GameTooltip, id) end
        if info then
            if id then GameTooltip:AddLine(" ") end
            for _, l in ipairs(info) do GameTooltip:AddDoubleLine(l[1], l[2], 0.7, 0.72, 0.76, 1, 1, 1) end
        end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", GameTooltip_Hide)
    r:SetScript("OnMouseWheel", function(_, d) DM:ScrollRecapWindow(d) end)
    return r
end

local function Column(f, label, justify)
    local fs = Text(f.cols, max(9, FontSize() - 2), justify)
    fs:SetText(GUI:Tr(label))
    return fs
end

local function EnsureFrame()
    if RW.frame then return RW.frame end
    local db = DB()
    local IconButton = DM.BWIconButton
    local f = CreateFrame("Frame", NAME, UIParent)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetResizeBounds then f:SetResizeBounds(MIN_W, MIN_H) end
    f:EnableMouse(true)
    f:SetSize(max(MIN_W, db.width or 600), max(MIN_H, db.height or 340))
    GUI:Style(f, "window")
    ApplyPosition(f)
    tinsert(UISpecialFrames, NAME)          -- Escape closes it
    f:SetScript("OnHide", function()
        GameTooltip_Hide()
        if DM.Menu then DM.Menu:Close() end
    end)

    -- header (drag to move)
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetPoint("TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", -1, -1)
    hdr:SetHeight(HEAD_H)
    hdr:EnableMouse(true)
    hdr:RegisterForDrag("LeftButton")
    hdr:SetScript("OnDragStart", function() f:StartMoving() end)
    hdr:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        f:SetUserPlaced(false)
        SavePosition(f)
        ApplyPosition(f)
    end)
    hdr.bg = hdr:CreateTexture(nil, "BACKGROUND")
    hdr.bg:SetTexture(GUI.Media.tex.white)
    hdr.bg:SetAllPoints()
    hdr.line = hdr:CreateTexture(nil, "ARTWORK")
    hdr.line:SetTexture(GUI.Media.tex.white)
    hdr.line:SetPoint("BOTTOMLEFT")
    hdr.line:SetPoint("BOTTOMRIGHT")
    hdr.line:SetHeight(1)
    f.hdr = hdr
    f.icon = hdr:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(HEAD_H - 10, HEAD_H - 10)
    f.icon:SetPoint("LEFT", 8, 0)
    f.title = Text(hdr, FontSize() + 2)
    -- fixed offset (a secret icon would make anchored regions measure secret)
    f.title:SetPoint("LEFT", hdr, "LEFT", 8 + HEAD_H - 10 + 6, 0)
    f.close = IconButton(hdr, "close", 16, GUI:Tr("Close (Escape)"), function() f:Hide() end)
    f.close:SetPoint("RIGHT", -8, 0)
    f.copy = IconButton(hdr, "menu", 16, GUI:Tr("Copy"), function()
        local lines, err = DM:RecapReportLines({ recapID = RW.rid, src = RW.src })
        if not lines then GUI:Print(GUI:Tr(err or "Nothing to report.")) return end
        ShowCopy(lines)
    end)
    f.copy:SetPoint("RIGHT", f.close, "LEFT", -8, 0)
    f.report = IconButton(hdr, "report", 16, GUI:Tr("Report to chat"), function(self)
        local target = { recapID = RW.rid, src = RW.src }
        DM.Menu:Open(self, DM:ChannelMenu(function() return DM:RecapReportLines(target) end))
    end)
    f.report:SetPoint("RIGHT", f.copy, "LEFT", -6, 0)
    f.next = IconButton(hdr, "back", 14, GUI:Tr("Next death"), function() DM:StepRecapWindow(1) end, math.pi)
    f.next:SetPoint("RIGHT", f.report, "LEFT", -14, 0)
    f.nav = Text(hdr, max(9, FontSize() - 1), "CENTER")
    f.nav:SetPoint("RIGHT", f.next, "LEFT", -4, 0)
    f.prev = IconButton(hdr, "back", 14, GUI:Tr("Previous death"), function() DM:StepRecapWindow(-1) end)
    f.prev:SetPoint("RIGHT", f.nav, "LEFT", -4, 0)
    f.title:SetPoint("RIGHT", f.prev, "LEFT", -10, 0)

    -- killing blow + info lines
    f.killed = Text(f, FontSize() + 1)
    f.killed:SetTextColor(1, 0.82, 0.3)
    f.info = Text(f, max(9, FontSize() - 1))
    f.info:SetTextColor(0.6, 0.62, 0.66)

    -- table
    f.cols = CreateFrame("Frame", nil, f)
    f.cols:SetHeight(COLS_H)
    f.colTime = Column(f, "Time", "RIGHT")
    f.colSpell = Column(f, "Spell", "LEFT")
    f.colSource = Column(f, "Source", "LEFT")
    f.colAmount = Column(f, "Amount", "RIGHT")
    f.colHP = Column(f, "Health", "CENTER")
    f.list = CreateFrame("Frame", nil, f)
    f.list:SetClipsChildren(true)
    f.list:EnableMouseWheel(true)
    f.list:SetScript("OnMouseWheel", function(_, d) DM:ScrollRecapWindow(d) end)
    f.rows = {}
    f.empty = Text(f.list, FontSize(), "CENTER")
    f.empty:SetPoint("CENTER")
    f.empty:SetTextColor(0.6, 0.62, 0.66)

    -- resize grip
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip.tex = grip:CreateTexture(nil, "OVERLAY")
    grip.tex:SetAllPoints()
    grip.tex:SetTexture(DM:Icon("resize"))
    grip.tex:SetAlpha(0.45)
    grip:SetScript("OnEnter", function(self) self.tex:SetAlpha(0.9) end)
    grip:SetScript("OnLeave", function(self) self.tex:SetAlpha(0.45) end)
    grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        f:SetUserPlaced(false)
        local d = DB()
        d.width = max(MIN_W, floor(DM.Num(f:GetWidth(), d.width or 600) + 0.5))
        d.height = max(MIN_H, floor(DM.Num(f:GetHeight(), d.height or 340) + 0.5))
        f:SetSize(d.width, d.height)
        SavePosition(f)
        ApplyPosition(f)
        DM:RestyleRecapWindow()
    end)
    f:SetScript("OnSizeChanged", function()
        if f:IsShown() then DM:LayoutRecapWindow(); RW.sig = nil; DM:RefreshRecapWindow() end
    end)
    f:Hide()
    RW.frame = f
    return f
end

-------------------------------------------------------------------------------
-- Layout (column widths follow the window width)
-------------------------------------------------------------------------------
function DM:LayoutRecapWindow()
    local f = RW.frame
    if not f then return end
    local fs = FontSize()
    local w = DM.Num(f:GetWidth(), DB().width or 600)
    local tr, tg, tb = T:Color("panel")
    f.hdr.bg:SetVertexColor(tr, tg, tb, 0.9)
    f.hdr.line:SetVertexColor(T:Color("border"))
    DM:ApplyFont(f.title, nil, fs + 2)
    DM:ApplyFont(f.nav, nil, max(9, fs - 1))
    DM:ApplyFont(f.killed, nil, fs + 1)
    DM:ApplyFont(f.info, nil, max(9, fs - 1))
    DM:ApplyFont(f.empty, nil, fs)
    for _, b in ipairs({ f.close, f.copy, f.report, f.prev, f.next }) do b.Paint(false) end
    local y = -(1 + HEAD_H + 6)
    f.killed:ClearAllPoints()
    f.killed:SetPoint("TOPLEFT", 10, y)
    f.killed:SetPoint("TOPRIGHT", -10, y)
    y = y - (fs + 6)
    f.info:ClearAllPoints()
    f.info:SetPoint("TOPLEFT", 10, y)
    f.info:SetPoint("TOPRIGHT", -10, y)
    y = y - (fs + 6)
    f.cols:ClearAllPoints()
    f.cols:SetPoint("TOPLEFT", 8, y)
    f.cols:SetPoint("TOPRIGHT", -8, y)
    f.list:ClearAllPoints()
    f.list:SetPoint("TOPLEFT", f.cols, "BOTTOMLEFT", 0, -2)
    f.list:SetPoint("BOTTOMRIGHT", -8, 20)
    -- widths: time / amount / health fixed, spell and source share the rest
    local inner = w - 16
    local rowH = fs + 9
    local cw = { time = floor(fs * 4.2), icon = rowH, amount = floor(fs * 12), hp = floor(fs * 8.5) }
    local rest = inner - cw.time - cw.icon - cw.amount - cw.hp - 5 * 6
    cw.spell = max(60, floor(rest * 0.58))
    cw.source = max(40, rest - cw.spell)
    RW.cw, RW.rowH = cw, rowH
    local x = 0
    local function Place(fsCol, width)
        DM:ApplyFont(fsCol, nil, max(9, fs - 2))
        fsCol:ClearAllPoints()
        fsCol:SetPoint("LEFT", f.cols, "LEFT", x, 0)
        fsCol:SetWidth(width)
        fsCol:SetTextColor(0.82, 0.84, 0.88, 1)
        x = x + width + 6
    end
    Place(f.colTime, cw.time)
    x = x + cw.icon
    Place(f.colSpell, cw.spell - 6)
    Place(f.colSource, cw.source)
    Place(f.colAmount, cw.amount)
    Place(f.colHP, cw.hp)
end

-------------------------------------------------------------------------------
-- Painting
-------------------------------------------------------------------------------
local function PaintRow(self, f, r, row, k, rowH, cw, fs)
    r:SetHeight(rowH - 1)
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", f.list, "TOPLEFT", 0, -(k - 1) * rowH)
    r:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", 0, -(k - 1) * rowH)
    local pr, pg, pb = T:Color("panelLight")
    if row.fatal then
        r.bg:SetVertexColor(0.55, 0.08, 0.08, 0.45)
    else
        r.bg:SetVertexColor(pr, pg, pb, k % 2 == 0 and 0.35 or 0.2)
    end
    for _, t in ipairs({ r.time, r.spell, r.source, r.amount, r.pct }) do DM:ApplyFont(t, nil, fs) end
    DM:ApplyFont(r.extra, nil, max(8, fs - 2))
    local x = 0
    r.time:ClearAllPoints(); r.time:SetPoint("LEFT", r, "LEFT", x, 0); r.time:SetWidth(cw.time)
    x = x + cw.time + 6
    r.icon:ClearAllPoints(); r.icon:SetPoint("LEFT", r, "LEFT", x, 0); r.icon:SetSize(rowH - 3, rowH - 3)
    x = x + cw.icon
    r.spell:ClearAllPoints(); r.spell:SetPoint("LEFT", r, "LEFT", x, 0); r.spell:SetWidth(cw.spell - 6)
    x = x + cw.spell
    r.source:ClearAllPoints(); r.source:SetPoint("LEFT", r, "LEFT", x, 0); r.source:SetWidth(cw.source)
    x = x + cw.source + 6
    r.amount:ClearAllPoints(); r.amount:SetPoint("LEFT", r, "LEFT", x, 0); r.amount:SetWidth(cw.amount)
    -- texts (secret names / amounts only as format arguments)
    if row.tBefore then r.time:SetFormattedText("-%.1fs", row.tBefore) else r.time:SetText("") end
    r.time:SetTextColor(0.7, 0.72, 0.76, 1)
    r.icon:SetTexture(row.icon)
    if row.mark then r.spell:SetFormattedText("%s %s", row.name, row.mark) else r.spell:SetFormattedText("%s", row.name) end
    if row.fatal then r.spell:SetTextColor(1, 0.85, 0.4, 1) else r.spell:SetTextColor(0.92, 0.93, 0.95, 1) end
    if row.caster then r.source:SetFormattedText("%s", row.caster) else r.source:SetText("") end
    r.source:SetTextColor(0.75, 0.77, 0.8, 1)
    r.amount:SetFormattedText((row.heal and "+" or "-") .. "%s", self:Abbrev(row.amount))
    if row.heal then r.amount:SetTextColor(0.35, 0.9, 0.45, 1) else r.amount:SetTextColor(1, 0.35, 0.35, 1) end
    -- absorbed / blocked / resisted (and overkill on the killing blow), small
    local parts = {}
    if row.fatal and row.over then parts[#parts + 1] = GUI:Tr("%s overkill"):format(self:Abbrev(row.over)) end
    if row.ab then parts[#parts + 1] = GUI:Tr("%s absorbed"):format(self:Abbrev(row.ab)) end
    if row.bl then parts[#parts + 1] = GUI:Tr("%s blocked"):format(self:Abbrev(row.bl)) end
    if row.rs then parts[#parts + 1] = GUI:Tr("%s resisted"):format(self:Abbrev(row.rs)) end
    r.extra:SetText(table.concat(parts, ", "))
    r.extra:SetTextColor(0.56, 0.72, 1, 1)
    r.extra:ClearAllPoints()
    r.extra:SetPoint("RIGHT", r.amount, "RIGHT", -(DM.Num(r.amount:GetUnboundedStringWidth(), 40) + 5), 0)
    x = x + cw.amount + 6
    r.hp:ClearAllPoints(); r.hp:SetPoint("LEFT", r, "LEFT", x, 0); r.hp:SetSize(cw.hp, rowH - 5)
    -- health before the hit
    r.hp:SetStatusBarTexture(self:Statusbar(self:DB().breakdown.texture))
    r.hp:SetStatusBarColor(0.25, 0.75, 0.3, 0.8)
    local hp, mh = row.hp, row.maxHP
    if issecretvalue(hp) or hp ~= nil then
        if GUI.is122 then
            -- 12.2: secret recap health has no capability: fixed (empty) fill
            DM.SetBar122(r.hp, hp, mh, 0)
        else
            r.hp:SetMinMaxValues(0, mh)
            r.hp:SetValue(hp)
        end
    else
        r.hp:SetMinMaxValues(0, 1)
        r.hp:SetValue(0)
    end
    if row.pct then r.pct:SetFormattedText("%d%%", row.pct) else r.pct:SetText("") end
    r.pct:SetTextColor(1, 1, 1, 1)
    r.spellID, r.info = row.spellID, row.info
    r:Show()
end

local function PaintHeader(self, f)
    local src = RW.src
    local class = PlainString(src and src.classFilename)
    DM.SetClassIcon(f.icon, class, 0.07)
    if src then
        f.title:SetFormattedText(GUI:Tr("%s – Death Recap"), self:SourceName(src))
    else
        f.title:SetText(GUI:Tr("Death Recap"))
    end
    local cr, cg, cb = self:ClassColor(class)
    if cr then f.title:SetTextColor(cr, cg, cb, 1) else f.title:SetTextColor(1, 1, 1, 1) end
    local n = #RW.list
    local multi = RW.index and n > 1
    f.prev:SetShown(multi)
    f.next:SetShown(multi)
    f.nav:SetShown(RW.index ~= nil and n > 0)
    if RW.index then f.nav:SetFormattedText(GUI:Tr("Death %d / %d"), RW.index, n) else f.nav:SetText("") end
end

local function PaintInfo(self, f, rows)
    local parts = { self:StateLabel(RW.st) }
    -- time of day (the newest event's timestamp, epoch) and time into the fight
    local events = self:ReadRecap(RW.rid)
    local ts = events and events[1] and Plain(events[1].timestamp)
    if type(ts) == "number" and ts > 0 and date then parts[#parts + 1] = date("%H:%M:%S", floor(ts)) end
    local t = RW.src and RW.src.deathTimeSeconds
    if not issecretvalue(t) and type(t) == "number" and t >= 0 then
        parts[#parts + 1] = GUI:Tr("%s into the fight"):format(self:FormatTime(t))
    end
    f.info:SetText(table.concat(parts, "  ·  "))
end

function DM:RefreshRecapWindow(force)
    local f = RW.frame
    if not (f and f:IsShown() and RW.st) then return end
    -- deaths of the view (they may grow while the window is open)
    DeathList(RW.st, RW.list)
    RW.index = nil
    for i, s in ipairs(RW.list) do
        if Plain(s.deathRecapID) == RW.rid then RW.index = i; RW.src = s break end
    end
    local rows = self:RecapRows(RW.rid)
    local fs = FontSize()
    local sig = table.concat({ tostring(RW.rid), #RW.list, tostring(RW.index), #rows, fs, RW.scroll or 0,
                               tostring(DM.Num(f:GetWidth(), 0)), tostring(DM.Num(f:GetHeight(), 0)) }, ":")
    if not force and sig == RW.sig then return end
    RW.sig = sig
    PaintHeader(self, f)
    if not self:KilledByText(f.killed, RW.rid) then f.killed:SetText("") end
    PaintInfo(self, f, rows)
    local cw, rowH = RW.cw, RW.rowH or (fs + 9)
    if not cw then self:LayoutRecapWindow(); cw, rowH = RW.cw, RW.rowH end
    local listH = DM.Num(f.list:GetHeight(), 0)
    if listH <= 1 then listH = DM.Num(f:GetHeight(), DB().height or 340) - (HEAD_H + 2 * fs + COLS_H + 40) end
    local fit = max(1, floor(listH / rowH))
    RW.scroll = min(RW.scroll or 0, max(0, #rows - fit))
    local k = 0
    for i = RW.scroll + 1, min(#rows, RW.scroll + fit + 1) do
        k = k + 1
        local r = f.rows[k]
        if not r then r = NewRow(f); f.rows[k] = r end
        PaintRow(self, f, r, rows[i], k, rowH, cw, fs)
    end
    for j = k + 1, #f.rows do f.rows[j]:Hide() end
    if #rows == 0 then
        f.empty:SetWidth(max(60, DM.Num(f:GetWidth(), 400) - 40))
        f.empty:SetWordWrap(true)
        f.empty:SetText(self:NoRecapText())
        f.empty:Show()
    else
        f.empty:Hide()
    end
end

function DM:ScrollRecapWindow(d)
    RW.scroll = max(0, (RW.scroll or 0) - d * 2)
    self:RefreshRecapWindow()
end

function DM:StepRecapWindow(dir)
    local n = #RW.list
    if n == 0 or not RW.index then return end
    local i = RW.index + dir
    if i < 1 then i = n elseif i > n then i = 1 end
    local s = RW.list[i]
    RW.src, RW.rid, RW.index, RW.scroll = s, Plain(s.deathRecapID), i, 0
    if DM.Menu then DM.Menu:Close() end
    self:RefreshRecapWindow(true)
end

-------------------------------------------------------------------------------
-- Open / close
-------------------------------------------------------------------------------
-- src: a Deaths source; st: view state ({ session, sessionID }); false when
-- the death can't be shown (caller falls back)
function DM:OpenRecapWindow(src, st)
    if type(src) ~= "table" or self.preview then return false end
    local rid = Plain(src.deathRecapID)
    if type(rid) ~= "number" or rid <= 0 then return false end
    RW.st = { session = st and st.session or self.SESSION_CURRENT, sessionID = st and st.sessionID }
    RW.src, RW.rid, RW.scroll, RW.sig = src, rid, 0, nil
    local f = EnsureFrame()
    f:Show()
    f:Raise()
    self:LayoutRecapWindow()
    self:RefreshRecapWindow(true)
    if self.HideTooltip then self:HideTooltip() end
    return true
end

-- true when a death click should open this window (option)
function DM:DeathsUseRecapWindow()
    return (self:DB().deathClick or "window") ~= "meter"
end

function DM:HideRecapWindow()
    if RW.frame then RW.frame:Hide() end
end

function DM:RestyleRecapWindow()
    local f = RW.frame
    if not (f and f:IsShown()) then return end
    self:LayoutRecapWindow()
    self:RefreshRecapWindow(true)
end

function DM:ResetRecapWindow()
    local d = DB()
    d.pos, d.width, d.height = nil, 600, 340
    if RW.frame then
        RW.frame:SetSize(d.width, d.height)
        ApplyPosition(RW.frame)
        self:RestyleRecapWindow()
    end
end
