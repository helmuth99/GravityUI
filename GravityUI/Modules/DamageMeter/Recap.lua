-------------------------------------------------------------------------------
-- GravityUI - Damage Meter: death recap window + shared recap view
--
-- Recap view (DM:NewRecapView): the table of one death, used by the recap
-- window below and by the "Death" tab of the player breakdown window:
--   killed   "Killed by <spell> (<source>): <amount>, <overkill> overkill"
--   info     segment, time of day, time into the fight
--   potion   potion / healthstone used in the segment (after combat)
--   table    time before death, spell, source, amount (+ absorbed / blocked /
--            resisted), health before the hit (bar + %); killing blow marked;
--            for your own deaths also your defensives / potions (own-cast log)
-- Recap tools (DM:NewRecapTools): previous / next death, report, copy.
-- Recap window: own movable / resizable window (header with class icon and
-- "<name> - Death Recap", tools, close / Escape).
--
-- Own-cast log: UNIT_SPELLCAST_SUCCEEDED of the player (event driven, last
-- 30 s, a snapshot per death at PLAYER_DEAD); only plain spell IDs (a secret
-- one is skipped), spells: the "Personal Defensives" preset of the party /
-- raid auras plus the potion / healthstone heal spells.
--
-- Names, amounts and health may be secret: they only reach SetText /
-- SetFormattedText / status bars. Views repaint only while shown and only
-- when something changed; rows are pooled.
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
local MIN_W, MIN_H = 440, 240
local HEAD_H, COLS_H = 30, 18
local MINE_WINDOW = 30          -- seconds of own casts kept before a death

local RW = { list = {} }
DM.RW = RW

local function DB() return DM:DB().recapWindow end
local function FontSize() return DB().fontSize or 12 end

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
-- Deaths of a view (chronological, like the meter's Deaths list); with a
-- player (guid / isPlayer) only that player's deaths
-------------------------------------------------------------------------------
function DM:DeathList(st, out, guid, isPlayer)
    out = out or {}
    wipe(out)
    local session = self:GetSession({ meter = MT.Deaths, session = st.session, sessionID = st.sessionID })
    local src = session and session.combatSources
    if type(src) ~= "table" then return out end
    local filter = guid ~= nil or isPlayer
    for i = #src, 1, -1 do
        local s = src[i]
        local rid = s.deathRecapID
        if not issecretvalue(rid) and type(rid) == "number" and rid > 0 and not self:IsFeigned(s) then
            local mine = true
            if filter then
                if isPlayer then mine = s.isLocalPlayer == true
                else local g = self:ResolveGUID(s); mine = g ~= nil and g == guid end
            end
            if mine then out[#out + 1] = s end
        end
    end
    return out
end

-------------------------------------------------------------------------------
-- Own-cast log (defensives / potions of the player, for the own recap)
-------------------------------------------------------------------------------
local MY = { buf = {}, deaths = {}, on = false }
local MYEV = {}
local defSet

local function DefensiveSet()
    if defSet then return defSet end
    defSet = {}
    local PR = GUI:GetModule("PartyRaid")
    for _, p in ipairs(PR and PR.FILTER_PRESETS or {}) do
        if p.key == "defensives" then
            for _, id in ipairs(p.spells or {}) do defSet[id] = true end
        end
    end
    return defSet
end

local function Trim(now)
    local buf = MY.buf
    while buf[1] and now - buf[1].t > MINE_WINDOW do table.remove(buf, 1) end
end

local function OnMyCast(_, _, unit, _, spellID)
    if unit ~= "player" or issecretvalue(spellID) or type(spellID) ~= "number" then return end
    local potions = DM.PotionSpellSet and DM.PotionSpellSet()
    local kind = (DefensiveSet()[spellID] and "def") or (potions and potions[spellID] and "potion") or nil
    if not kind then return end
    local now = GetTime()
    Trim(now)
    MY.buf[#MY.buf + 1] = { t = now, id = spellID, kind = kind }
end

local function OnMyDeath()
    local now = GetTime()
    Trim(now)
    local casts = {}
    for i, c in ipairs(MY.buf) do casts[i] = { t = c.t, id = c.id, kind = c.kind } end
    local d = MY.deaths
    d[#d + 1] = { at = now, epoch = time(), casts = casts }
    if #d > 10 then table.remove(d, 1) end
    wipe(MY.buf)
end

function DM:MyCastEvents(on)
    on = on and true or false
    if on == MY.on then return end
    MY.on = on
    if on then
        GUI:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", MYEV, OnMyCast, "player")
        GUI:RegisterEvent("PLAYER_DEAD", MYEV, OnMyDeath)
    else
        GUI:UnregisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", MYEV)
        GUI:UnregisterEvent("PLAYER_DEAD", MYEV)
        wipe(MY.buf)
    end
end

function DM:ClearMyCasts()
    wipe(MY.buf)
    wipe(MY.deaths)
end

-- own casts before the death of a recap (matched by the time of death:
-- the recap's newest timestamp vs. the PLAYER_DEAD time, both epoch)
local function MyRows(self, rid)
    if self:DB().recapMine == false or #MY.deaths == 0 then return nil end
    local events = self:ReadRecap(rid)
    local ts = events and events[1] and Plain(events[1].timestamp)
    if type(ts) ~= "number" then return nil end
    local best, bestD
    for _, d in ipairs(MY.deaths) do
        local diff = math.abs(d.epoch - ts)
        if diff <= 3 and (not bestD or diff < bestD) then best, bestD = d, diff end
    end
    if not best or #best.casts == 0 then return nil end
    local out = {}
    for _, c in ipairs(best.casts) do
        local before = best.at - c.t
        if before >= 0 and before <= MINE_WINDOW then
            local name = DM.SpellName and DM.SpellName(c.id)
            if issecretvalue(name) or type(name) ~= "string" then name = "Spell " .. c.id end
            out[#out + 1] = { mine = true, kind = c.kind, name = name, icon = DM.SpellIcon(c.id), spellID = c.id,
                              tBefore = before }
        end
    end
    return #out > 0 and out or nil
end

-- recap rows + own casts (sorted in by time; only when every time is plain)
function DM:RecapDisplayRows(rid, src)
    local rows = self:RecapRows(rid)
    if type(src) ~= "table" or src.isLocalPlayer ~= true then return rows end
    local mine = MyRows(self, rid)
    if not mine then return rows end
    for _, r in ipairs(rows) do if not r.tBefore then return rows end end
    local out, j = {}, 1
    table.sort(mine, function(a, b) return a.tBefore > b.tBefore end)
    for _, r in ipairs(rows) do
        while mine[j] and mine[j].tBefore > r.tBefore do out[#out + 1] = mine[j]; j = j + 1 end
        out[#out + 1] = r
    end
    while mine[j] do out[#out + 1] = mine[j]; j = j + 1 end
    return out
end

-- "Potion / healthstone: used (X healed)" / "not used" (segment, after combat)
local function PotionLine(self, fs, st, src)
    if InCombatLockdown() or not (self.PotionData and st and src) then fs:SetText("") return false end
    local guid = src.isLocalPlayer == true and Plain(UnitGUID("player")) or self:ResolveGUID(src)
    local data = guid and self:PotionData(st)
    if not data then fs:SetText("") return false end
    for _, p in ipairs(data) do
        if p.guid == guid then
            if p.amount > 0 then
                local icons = ""
                for k, id in ipairs(p.spells) do
                    if k > 3 then break end
                    local tex = DM.SpellIcon(id)
                    if not issecretvalue(tex) and tex then icons = icons .. ("|T%s:0|t "):format(tostring(tex)) end
                end
                fs:SetFormattedText("%s%s", icons, GUI:Tr("Potion / healthstone in this segment: used (%s healed)"):format(self:Abbrev(p.amount)))
                fs:SetTextColor(0.45, 0.9, 0.5, 1)
            else
                fs:SetText(GUI:Tr("Potion / healthstone in this segment: not used"))
                fs:SetTextColor(0.95, 0.6, 0.4, 1)
            end
            return true
        end
    end
    fs:SetText("")
    return false
end

-------------------------------------------------------------------------------
-- Recap view (shared table)
-------------------------------------------------------------------------------
local View = {}
View.__index = View

local function NewRow(v)
    local r = CreateFrame("Button", nil, v.list)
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
    r:SetScript("OnMouseWheel", function(_, d) v:Scroll(d) end)
    return r
end

-- parent: frame the view lives in (anchor v.frame yourself)
function DM:NewRecapView(parent)
    local v = setmetatable({ rows = {}, scroll = 0 }, View)
    local f = CreateFrame("Frame", nil, parent)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, d) v:Scroll(d) end)
    v.frame = f
    v.killed = Text(f, FontSize() + 1)
    v.killed:SetTextColor(1, 0.82, 0.3)
    v.info = Text(f, max(9, FontSize() - 1))
    v.info:SetTextColor(0.6, 0.62, 0.66)
    v.potion = Text(f, max(9, FontSize() - 1))
    v.cols = CreateFrame("Frame", nil, f)
    v.cols:SetHeight(COLS_H)
    local function Column(label, justify)
        local fs = Text(v.cols, max(9, FontSize() - 2), justify)
        fs:SetText(GUI:Tr(label))
        return fs
    end
    v.colTime = Column("Time", "RIGHT")
    v.colSpell = Column("Spell", "LEFT")
    v.colSource = Column("Source", "LEFT")
    v.colAmount = Column("Amount", "RIGHT")
    v.colHP = Column("Health", "CENTER")
    v.list = CreateFrame("Frame", nil, f)
    v.list:SetClipsChildren(true)
    v.empty = Text(v.list, FontSize(), "CENTER")
    v.empty:SetPoint("CENTER")
    v.empty:SetWordWrap(true)
    v.empty:SetTextColor(0.6, 0.62, 0.66)
    return v
end

-- column widths follow the view width; fs: font size
function View:Layout(fs, width)
    self.fs = fs
    width = width or DM.Num(self.frame:GetWidth(), 500)
    if width <= 1 then width = 500 end
    self.width = width
    DM:ApplyFont(self.killed, nil, fs + 1)
    DM:ApplyFont(self.info, nil, max(9, fs - 1))
    DM:ApplyFont(self.potion, nil, max(9, fs - 1))
    DM:ApplyFont(self.empty, nil, fs)
    local rowH = fs + 9
    local cw = { time = floor(fs * 4.2), icon = rowH, amount = floor(fs * 6), hp = floor(fs * 8.5), extra = floor(fs * 16) }
    -- own column for absorbed / blocked / resisted / overkill (no overlap
    -- with the source); it gives way first on narrow windows
    local rest = width - cw.time - cw.icon - cw.extra - cw.amount - cw.hp - 6 * 6
    if rest < 200 then
        cw.extra = max(floor(fs * 6), cw.extra - (200 - rest))
        rest = width - cw.time - cw.icon - cw.extra - cw.amount - cw.hp - 6 * 6
    end
    cw.spell = max(60, floor(rest * 0.55))
    cw.source = max(40, rest - cw.spell)
    self.cw, self.rowH = cw, rowH
    local x = 0
    local function Place(fsCol, w)
        DM:ApplyFont(fsCol, nil, max(9, fs - 2))
        fsCol:ClearAllPoints()
        fsCol:SetPoint("LEFT", self.cols, "LEFT", x, 0)
        fsCol:SetWidth(w)
        fsCol:SetTextColor(0.82, 0.84, 0.88, 1)
        x = x + w + 6
    end
    Place(self.colTime, cw.time)
    x = x + cw.icon
    Place(self.colSpell, cw.spell - 6)
    Place(self.colSource, cw.source)
    x = x + cw.extra + 6
    Place(self.colAmount, cw.amount)
    Place(self.colHP, cw.hp)
    self.sig = nil
end

-- the lines on top (killed / info / potion) and the table below them;
-- returns the height used above the rows
local function Arrange(v, potionShown)
    local fs = v.fs or FontSize()
    local f = v.frame
    local y = -2
    v.killed:ClearAllPoints()
    v.killed:SetPoint("TOPLEFT", f, "TOPLEFT", 2, y)
    v.killed:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, y)
    y = y - (fs + 6)
    v.info:ClearAllPoints()
    v.info:SetPoint("TOPLEFT", f, "TOPLEFT", 2, y)
    v.info:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, y)
    y = y - (fs + 4)
    v.potion:ClearAllPoints()
    v.potion:SetShown(potionShown and true or false)
    if potionShown then
        v.potion:SetPoint("TOPLEFT", f, "TOPLEFT", 2, y)
        v.potion:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, y)
        y = y - (fs + 4)
    end
    y = y - 2
    v.cols:ClearAllPoints()
    v.cols:SetPoint("TOPLEFT", f, "TOPLEFT", 0, y)
    v.cols:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, y)
    v.list:ClearAllPoints()
    v.list:SetPoint("TOPLEFT", v.cols, "BOTTOMLEFT", 0, -2)
    v.list:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    return -y + COLS_H + 2
end

local function PaintRow(v, r, row, k)
    local fs, rowH, cw = v.fs, v.rowH, v.cw
    r:SetHeight(rowH - 1)
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", v.list, "TOPLEFT", 0, -(k - 1) * rowH)
    r:SetPoint("TOPRIGHT", v.list, "TOPRIGHT", 0, -(k - 1) * rowH)
    local pr, pg, pb = T:Color("panelLight")
    if row.fatal then
        r.bg:SetVertexColor(0.55, 0.08, 0.08, 0.45)
    elseif row.mine then
        r.bg:SetVertexColor(0.15, 0.35, 0.65, 0.35)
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
    r.extra:ClearAllPoints(); r.extra:SetPoint("LEFT", r, "LEFT", x, 0); r.extra:SetWidth(cw.extra)
    r.extra:SetJustifyH("RIGHT"); r.extra:SetWordWrap(false)
    x = x + cw.extra + 6
    r.amount:ClearAllPoints(); r.amount:SetPoint("LEFT", r, "LEFT", x, 0); r.amount:SetWidth(cw.amount)
    x = x + cw.amount + 6
    r.hp:ClearAllPoints(); r.hp:SetPoint("LEFT", r, "LEFT", x, 0); r.hp:SetSize(cw.hp, rowH - 5)
    -- texts (secret names / amounts only as format arguments)
    if row.tBefore then r.time:SetFormattedText("-%.1fs", row.tBefore) else r.time:SetText("") end
    r.time:SetTextColor(0.7, 0.72, 0.76, 1)
    r.icon:SetTexture(row.icon)
    if row.mark then r.spell:SetFormattedText("%s %s", row.name, row.mark) else r.spell:SetFormattedText("%s", row.name) end
    if row.fatal then r.spell:SetTextColor(1, 0.85, 0.4, 1)
    elseif row.mine then r.spell:SetTextColor(0.6, 0.8, 1, 1)
    else r.spell:SetTextColor(0.92, 0.93, 0.95, 1) end
    if row.mine then
        r.source:SetText(GUI:Tr(row.kind == "potion" and "(you, potion)" or "(you)"))
    elseif row.caster then
        r.source:SetFormattedText("%s", row.caster)
    else
        r.source:SetText("")
    end
    r.source:SetTextColor(0.75, 0.77, 0.8, 1)
    local parts = {}
    if row.mine then
        r.amount:SetText("")
    else
        r.amount:SetFormattedText((row.heal and "+" or "-") .. "%s", DM:Abbrev(row.amount))
        if row.heal then r.amount:SetTextColor(0.35, 0.9, 0.45, 1) else r.amount:SetTextColor(1, 0.35, 0.35, 1) end
        -- absorbed / blocked / resisted (and overkill on the killing blow), small
        if row.fatal and row.over then parts[#parts + 1] = GUI:Tr("%s overkill"):format(DM:Abbrev(row.over)) end
        if row.ab then parts[#parts + 1] = GUI:Tr("%s absorbed"):format(DM:Abbrev(row.ab)) end
        if row.bl then parts[#parts + 1] = GUI:Tr("%s blocked"):format(DM:Abbrev(row.bl)) end
        if row.rs then parts[#parts + 1] = GUI:Tr("%s resisted"):format(DM:Abbrev(row.rs)) end
    end
    r.extra:SetText(table.concat(parts, ", "))
    r.extra:SetTextColor(0.56, 0.72, 1, 1)
    -- health before the hit
    r.hp:SetShown(not row.mine)
    if not row.mine then
        r.hp:SetStatusBarTexture(DM:Statusbar(DM:DB().breakdown.texture))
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
    end
    r.spellID, r.info = row.spellID, row.info
    r:Show()
end

-- paints a death: rid (recap ID), src (Deaths source), st (view state)
function View:Paint(rid, src, st, force)
    local fs = self.fs or FontSize()
    if not self.cw then self:Layout(fs) end
    local rows = rid and DM:RecapDisplayRows(rid, src) or {}
    local h = DM.Num(self.frame:GetHeight(), 0)
    local sig = table.concat({ tostring(rid), #rows, fs, self.scroll or 0, tostring(self.width), tostring(h),
                               InCombatLockdown() and 1 or 0 }, ":")
    if not force and sig == self.sig then return end
    self.sig = sig
    -- lines on top
    if not (rid and DM:KilledByText(self.killed, rid)) then self.killed:SetText("") end
    local parts = { st and DM:StateLabel(st) or "" }
    local events = rid and DM:ReadRecap(rid)
    local ts = events and events[1] and Plain(events[1].timestamp)
    if type(ts) == "number" and ts > 0 and date then parts[#parts + 1] = date("%H:%M:%S", floor(ts)) end
    local t = src and src.deathTimeSeconds
    if not issecretvalue(t) and type(t) == "number" and t >= 0 then
        parts[#parts + 1] = GUI:Tr("%s into the fight"):format(DM:FormatTime(t))
    end
    self.info:SetText(table.concat(parts, "  ·  "))
    local top = Arrange(self, PotionLine(DM, self.potion, st, src))
    -- table
    local listH = DM.Num(self.list:GetHeight(), 0)
    if listH <= 1 then listH = max(self.rowH, h - top) end
    local fit = max(1, floor(listH / self.rowH))
    self.scroll = min(self.scroll or 0, max(0, #rows - fit))
    local k = 0
    for i = self.scroll + 1, min(#rows, self.scroll + fit + 1) do
        k = k + 1
        local r = self.rows[k]
        if not r then r = NewRow(self); self.rows[k] = r end
        PaintRow(self, r, rows[i], k)
    end
    for j = k + 1, #self.rows do self.rows[j]:Hide() end
    if #rows == 0 then
        self.empty:SetWidth(max(60, (self.width or 400) - 20))
        self.empty:SetText(rid and DM:NoRecapText() or GUI:Tr("No death in this segment."))
        self.empty:Show()
    else
        self.empty:Hide()
    end
end

-- no death to show: only a note
function View:Clear(msg)
    self.sig = nil
    self.killed:SetText("")
    self.info:SetText("")
    Arrange(self, false)
    for _, r in ipairs(self.rows) do r:Hide() end
    self.empty:SetWidth(max(60, (self.width or 400) - 20))
    self.empty:SetText(msg or "")
    self.empty:Show()
end

function View:Scroll(d)
    self.scroll = max(0, (self.scroll or 0) - d * 2)
    self.sig = nil
    if self.onScroll then self.onScroll() end
end

-------------------------------------------------------------------------------
-- Recap tools: previous / next death, report, copy (window header + tab)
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

-- getTarget() -> { recapID, src } of the shown death; step(dir) pages.
-- The owner anchors t.copy; the other buttons follow to its left.
function DM:NewRecapTools(parent, getTarget, step)
    local IconButton = DM.BWIconButton
    local t = {}
    t.copy = IconButton(parent, "menu", 16, GUI:Tr("Copy"), function()
        local target = getTarget()
        if not target then return end
        local lines, err = DM:RecapReportLines(target)
        if not lines then GUI:Print(GUI:Tr(err or "Nothing to report.")) return end
        ShowCopy(lines)
    end)
    t.report = IconButton(parent, "report", 16, GUI:Tr("Report to chat"), function(self)
        local target = getTarget()
        if not target then return end
        DM.Menu:Open(self, DM:ChannelMenu(function() return DM:RecapReportLines(target) end))
    end)
    t.next = IconButton(parent, "back", 14, GUI:Tr("Next death"), function() step(1) end, math.pi)
    t.nav = Text(parent, max(9, FontSize() - 1), "CENTER")
    t.prev = IconButton(parent, "back", 14, GUI:Tr("Previous death"), function() step(-1) end)
    t.report:SetPoint("RIGHT", t.copy, "LEFT", -6, 0)
    t.next:SetPoint("RIGHT", t.report, "LEFT", -14, 0)
    t.nav:SetPoint("RIGHT", t.next, "LEFT", -4, 0)
    t.prev:SetPoint("RIGHT", t.nav, "LEFT", -4, 0)
    function t:Update(index, n, fs, hasTarget)
        DM:ApplyFont(self.nav, nil, max(9, (fs or FontSize()) - 1))
        local multi = index ~= nil and n > 1
        self.prev:SetShown(multi)
        self.next:SetShown(multi)
        self.nav:SetShown(index ~= nil and n > 0)
        if index then self.nav:SetFormattedText(GUI:Tr("Death %d / %d"), index, n) else self.nav:SetText("") end
        self.copy:SetShown(hasTarget ~= false)
        self.report:SetShown(hasTarget ~= false)
        for _, b in ipairs({ self.copy, self.report, self.prev, self.next }) do b.Paint(false) end
    end
    return t
end

-------------------------------------------------------------------------------
-- Recap window
-------------------------------------------------------------------------------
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
    f.tools = DM:NewRecapTools(hdr, function() return RW.rid and { recapID = RW.rid, src = RW.src } or nil end,
        function(dir) DM:StepRecapWindow(dir) end)
    f.tools.copy:SetPoint("RIGHT", f.close, "LEFT", -8, 0)
    f.title:SetPoint("RIGHT", f.tools.prev, "LEFT", -10, 0)
    -- the shared table
    f.view = DM:NewRecapView(f)
    f.view.frame:SetPoint("TOPLEFT", 10, -(1 + HEAD_H + 6))
    f.view.frame:SetPoint("BOTTOMRIGHT", -8, 20)
    f.view.onScroll = function() DM:RefreshRecapWindow() end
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
        if f:IsShown() then DM:LayoutRecapWindow(); DM:RefreshRecapWindow(true) end
    end)
    f:Hide()
    RW.frame = f
    return f
end

function DM:LayoutRecapWindow()
    local f = RW.frame
    if not f then return end
    local fs = FontSize()
    local tr, tg, tb = T:Color("panel")
    f.hdr.bg:SetVertexColor(tr, tg, tb, 0.9)
    f.hdr.line:SetVertexColor(T:Color("border"))
    DM:ApplyFont(f.title, nil, fs + 2)
    f.close.Paint(false)
    f.view:Layout(fs, DM.Num(f:GetWidth(), DB().width or 600) - 18)
end

function DM:RefreshRecapWindow(force)
    local f = RW.frame
    if not (f and f:IsShown() and RW.st) then return end
    -- deaths of the view (they may grow while the window is open)
    self:DeathList(RW.st, RW.list)
    RW.index = nil
    for i, s in ipairs(RW.list) do
        if Plain(s.deathRecapID) == RW.rid then RW.index = i; RW.src = s break end
    end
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
    f.tools:Update(RW.index, #RW.list, FontSize())
    f.view:Paint(RW.rid, src, RW.st, force)
end

function DM:StepRecapWindow(dir)
    local n = #RW.list
    if n == 0 or not RW.index then return end
    local i = RW.index + dir
    if i < 1 then i = n elseif i > n then i = 1 end
    local s = RW.list[i]
    RW.src, RW.rid, RW.index = s, Plain(s.deathRecapID), i
    RW.frame.view.scroll = 0
    if DM.Menu then DM.Menu:Close() end
    self:RefreshRecapWindow(true)
end

-- src: a Deaths source; st: view state ({ session, sessionID }); false when
-- the death can't be shown (caller falls back)
function DM:OpenRecapWindow(src, st)
    if type(src) ~= "table" or self.preview then return false end
    local rid = Plain(src.deathRecapID)
    if type(rid) ~= "number" or rid <= 0 then return false end
    RW.st = { session = st and st.session or self.SESSION_CURRENT, sessionID = st and st.sessionID }
    RW.src, RW.rid = src, rid
    local f = EnsureFrame()
    f.view.scroll = 0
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
