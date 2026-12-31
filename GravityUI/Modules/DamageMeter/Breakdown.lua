-------------------------------------------------------------------------------
-- GravityUI - Damage Meter: player breakdown window
--
-- Opened by a left click on a player row (option "Click on a player").
-- Shows one player for one meter type and segment:
--   header   spec icon, name (class colored), previous / next player,
--            player list, segment picker, close (X / Escape)
--   tabs     Overview | Damage | Targets | Healing | Absorbs | Taken | Avoidable | Interrupts | Dispels
--   overview everything at a glance: summary + blocks (damage / healing /
--            taken spells, targets, interrupts + dispels, death, potions);
--            a block title opens its tab, a spell row its tab with the spell
--   players  collapsible list on the left (engine order of the shown meter)
--   summary  total, per second, share, rank, duration
--   list     every spell / ability: icon, bar, amount, per second, share;
--            sortable while the values are plain (engine order in combat)
--   details  selected spell: amount, per second, share, overkill, avoidable /
--            deadly, unit, spell ID, enemies hit (damage, out of combat)
-- Blizzard's damage meter data has no hit / crit / average / max numbers.
-- Secret values only reach SetText / SetFormattedText / StatusBar / SetTexture.
-------------------------------------------------------------------------------
local _, GUI = ...
local DM = GUI:GetModule("DamageMeter")
if not DM then return end

local T = GUI.Theme
local W = GUI.Widgets

local issecretvalue = DM.issecretvalue
local Plain, PlainString, BarValue = DM.Plain, DM.PlainString, DM.BarValue
local MT, TYPE_INFO = DM.MT, DM.TYPE_INFO
local floor, max, min = math.floor, math.max, math.min

local NAME = "GravityUI_DamageMeterBreakdown"
local MIN_W, MIN_H = 460, 300
local HEAD_H, TABS_H, SUM_H, COLS_H = 30, 24, 22, 18

local TARGETS = "targets"         -- pseudo tab: the player's damage per enemy
local OVERVIEW = "overview"       -- pseudo tab: everything at a glance
local DEATH = "death"             -- pseudo tab: death recap of the player (shared view, Recap.lua)
local POTIONS = "potions"         -- pseudo tab: potions / healthstones of the group (after combat)
local TABS = {
    { OVERVIEW, "Overview" },
    { MT.DamageDone, "Damage" }, { TARGETS, "Targets" }, { MT.HealingDone, "Healing" }, { MT.Absorbs, "Absorbs" },
    { MT.DamageTaken, "Taken" }, { MT.AvoidableDamageTaken, "Avoidable" },
    { MT.Interrupts, "Interrupts" }, { MT.Dispels, "Dispels" }, { DEATH, "Death" }, { POTIONS, "Potions" },
}
local TAB_OF = { [MT.Dps] = MT.DamageDone, [MT.Hps] = MT.HealingDone }
local SUPPORTED = {}
for _, t in ipairs(TABS) do
    if t[1] ~= TARGETS and t[1] ~= OVERVIEW and t[1] ~= DEATH and t[1] ~= POTIONS then SUPPORTED[t[1]] = true end
end
DM.BREAKDOWN_TYPES = SUPPORTED
local PLIST_W = 160               -- player list width

-- the meter whose data a tab reads (Targets / Overview / Death / Potions: damage done)
local function DataMeter(meter)
    return (meter == TARGETS or meter == OVERVIEW or meter == DEATH or meter == POTIONS) and MT.DamageDone or meter
end
-- page kind of a tab: overview / death / potions / list (spells, targets)
local function ModeOf(meter)
    return (meter == OVERVIEW and "overview") or (meter == DEATH and "death") or (meter == POTIONS and "potions") or "list"
end

local BW = { state = nil, sort = "amount", desc = true, scroll = 0 }
DM.BW = BW

local function DB() return DM:DB().bdWindow end

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function TabFor(meter) return TAB_OF[meter] or meter end

local function Accent() return T:Accent() end

local function ClassRGB(class)
    local r, g, b = DM:ClassColor(class)
    if r then return r, g, b end
    return Accent()
end

-- the source entry of the shown player in a session list (+ rank)
local function FindEntry(list, st)
    if type(list) ~= "table" then return nil end
    for i, src in ipairs(list) do
        if st.isPlayer and src.isLocalPlayer == true then return src, i end
        if not st.isPlayer then
            local g = DM:ResolveGUID(src)
            if g and st.guid and g == st.guid then return src, i end
            local cid = Plain(src.sourceCreatureID)
            if cid and st.cid and cid == st.cid and not st.guid then return src, i end
        end
    end
    return nil
end

local function FontSize() return DB().fontSize or 12 end

local function Text(parent, size, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(fs, nil, size or FontSize())
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function IconButton(parent, icon, size, tip, onClick, rot)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.tex:SetTexture(DM:Icon(icon))
    if rot then b.tex:SetRotation(rot) end
    b.hl = b:CreateTexture(nil, "BACKGROUND")
    b.hl:SetTexture(GUI.Media.tex.white)
    b.hl:SetAllPoints()
    b.hl:Hide()
    local function Paint(hover)
        local r, g, bl = Accent()
        if hover then
            b.tex:SetVertexColor(r + (1 - r) * 0.45, g + (1 - g) * 0.45, bl + (1 - bl) * 0.45, 1)
            b.hl:SetVertexColor(r, g, bl, 0.18)
            b.hl:Show()
        else
            b.tex:SetVertexColor(r, g, bl, 1)
            b.hl:Hide()
        end
    end
    b.Paint = Paint
    Paint(false)
    b:SetScript("OnEnter", function(self)
        Paint(true)
        if tip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(tip, 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function() Paint(false); GameTooltip_Hide() end)
    b:SetScript("OnClick", onClick)
    return b
end
DM.BWIconButton = IconButton      -- shared with the death recap window (Recap.lua)

-------------------------------------------------------------------------------
-- Frame
-------------------------------------------------------------------------------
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
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    end
end

local function NewRow(f)
    local r = CreateFrame("Button", nil, f.list)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetTexture(GUI.Media.tex.white)
    r.bg:SetAllPoints()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.bar = CreateFrame("StatusBar", nil, r)
    r.bar:EnableMouse(false)
    r.sel = r:CreateTexture(nil, "OVERLAY")
    r.sel:SetTexture(GUI.Media.tex.white)
    r.sel:SetPoint("TOPLEFT")
    r.sel:SetPoint("BOTTOMLEFT")
    r.sel:SetWidth(2)
    local tf = CreateFrame("Frame", nil, r)
    tf:SetAllPoints()
    tf:SetFrameLevel(r.bar:GetFrameLevel() + 2)
    tf:EnableMouse(false)
    r.name = Text(tf)
    r.amount = Text(tf, nil, "RIGHT")
    r.ps = Text(tf, nil, "RIGHT")
    r.pct = Text(tf, nil, "RIGHT")
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetTexture(GUI.Media.tex.white)
    r.hl:SetAllPoints()
    r.hl:SetVertexColor(1, 1, 1, 0.06)
    r:SetScript("OnClick", function(self)
        BW.selectedIndex = self.index
        BW.selectedSpell = self.spellID
        DM:RefreshBreakdownWindow()
    end)
    r:SetScript("OnEnter", function(self)
        if self.spellID and DM:DB().breakdown.spellTooltips then
            GameTooltip:SetOwner(self, "ANCHOR_NONE")
            GameTooltip:SetPoint("TOPRIGHT", self, "TOPLEFT", -8, 0)
            pcall(GameTooltip.SetSpellByID, GameTooltip, self.spellID)
            GameTooltip:Show()
        end
    end)
    r:SetScript("OnLeave", GameTooltip_Hide)
    r:SetScript("OnMouseWheel", function(_, d) DM:ScrollBreakdownWindow(d) end)
    return r
end

local function ColumnHeader(f, label, key, justify)
    local b = CreateFrame("Button", nil, f.cols)
    b:SetHeight(COLS_H)
    b.text = Text(b, max(9, FontSize() - 2), justify)
    b.text:SetAllPoints()
    b.text:SetText(label)
    b.key = key
    b:SetScript("OnClick", function()
        if not BW.canSort then
            GUI:Print("Sorting is available after combat (the values are secret during combat).")
            return
        end
        if BW.sort == key then BW.desc = not BW.desc else BW.sort, BW.desc = key, key ~= "name" end
        DM:RefreshBreakdownWindow()
    end)
    b:SetScript("OnEnter", function(self) self.text:SetTextColor(1, 1, 1, 1) end)
    b:SetScript("OnLeave", function() DM:PaintBreakdownColumns() end)
    return b
end

local function EnsureFrame()
    if BW.frame then return BW.frame end
    local db = DB()
    local f = CreateFrame("Frame", NAME, UIParent)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetResizeBounds then f:SetResizeBounds(MIN_W, MIN_H) end
    f:EnableMouse(true)
    f:SetSize(max(MIN_W, db.width or 620), max(MIN_H, db.height or 400))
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
    f.spec = hdr:CreateTexture(nil, "ARTWORK")
    f.spec:SetSize(HEAD_H - 8, HEAD_H - 8)
    f.spec:SetPoint("LEFT", 8, 0)
    f.prev = IconButton(hdr, "back", 16, "Previous player", function() DM:StepBreakdownPlayer(-1) end)
    -- fixed offset (not anchored to the spec icon: a secret icon file would
    -- make every region anchored to it measure secret)
    f.prev:SetPoint("LEFT", hdr, "LEFT", 8 + HEAD_H - 8 + 6, 0)
    f.nameBtn = CreateFrame("Button", nil, hdr)
    f.nameBtn:SetSize(120, HEAD_H - 6)
    f.nameBtn:SetPoint("LEFT", f.prev, "RIGHT", 4, 0)
    f.name = Text(f.nameBtn, FontSize() + 3)
    f.name:SetPoint("LEFT")
    f.nameBtn:SetScript("OnClick", function(self) DM.Menu:Open(self, DM:BreakdownPlayerMenu()) end)
    f.nameBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Pick another player", 1, 1, 1)
        GameTooltip:Show()
    end)
    f.nameBtn:SetScript("OnLeave", GameTooltip_Hide)
    f.next = IconButton(hdr, "back", 16, "Next player", function() DM:StepBreakdownPlayer(1) end, math.pi)
    f.next:SetPoint("LEFT", f.nameBtn, "RIGHT", 4, 0)
    f.close = IconButton(hdr, "close", 16, "Close (Escape)", function() f:Hide() end)
    f.close:SetPoint("RIGHT", -8, 0)
    f.segBtn = CreateFrame("Button", nil, hdr)
    f.segBtn:SetSize(120, 20)
    f.segBtn:SetPoint("RIGHT", f.close, "LEFT", -10, 0)
    GUI:Style(f.segBtn, "control")
    W:AddHover(f.segBtn)
    f.segIcon = f.segBtn:CreateTexture(nil, "ARTWORK")
    f.segIcon:SetTexture(DM:Icon("clock"))
    f.segIcon:SetSize(12, 12)
    f.segIcon:SetPoint("LEFT", 6, 0)
    f.segText = Text(f.segBtn, max(9, FontSize() - 1))
    f.segText:SetPoint("LEFT", f.segIcon, "RIGHT", 5, 0)
    f.segBtn:SetScript("OnClick", function(self) DM.Menu:Open(self, DM:BreakdownSegmentMenu()) end)
    -- report to chat (spells / targets of the shown player)
    f.report = IconButton(hdr, "report", 16, GUI:Tr("Report to chat"), function(self)
        DM.Menu:Open(self, DM:ChannelMenu(function() return DM:BreakdownReportLines() end))
    end)
    f.report:SetPoint("RIGHT", f.segBtn, "LEFT", -8, 0)
    -- compare with another player / segment (after combat)
    f.cmpBtn = CreateFrame("Button", nil, hdr)
    f.cmpBtn:SetSize(90, 20)
    f.cmpBtn:SetPoint("RIGHT", f.report, "LEFT", -8, 0)
    GUI:Style(f.cmpBtn, "control")
    W:AddHover(f.cmpBtn)
    f.cmpText = Text(f.cmpBtn, max(9, FontSize() - 1), "CENTER")
    f.cmpText:SetPoint("LEFT", 6, 0)
    f.cmpText:SetPoint("RIGHT", -6, 0)
    f.cmpBtn:SetScript("OnClick", function(self) DM.Menu:Open(self, DM:BreakdownCompareMenu()) end)
    f.cmpBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(GUI:Tr("Compare"), 1, 1, 1)
        GameTooltip:AddLine(GUI:Tr("Spell by spell against another player or another segment (after combat)."), 0.75, 0.77, 0.8, true)
        GameTooltip:Show()
    end)
    f.cmpBtn:SetScript("OnLeave", GameTooltip_Hide)

    -- metric tabs
    local tabs = CreateFrame("Frame", nil, f)
    tabs:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 6, 0)
    tabs:SetPoint("TOPRIGHT", hdr, "BOTTOMRIGHT", -6, 0)
    tabs:SetHeight(TABS_H)
    tabs.line = tabs:CreateTexture(nil, "BACKGROUND")
    tabs.line:SetTexture(GUI.Media.tex.white)
    tabs.line:SetPoint("BOTTOMLEFT")
    tabs.line:SetPoint("BOTTOMRIGHT")
    tabs.line:SetHeight(1)
    tabs.buttons = {}
    for i, t in ipairs(TABS) do
        local b = CreateFrame("Button", nil, tabs)
        b:SetHeight(TABS_H)
        b.meter = t[1]
        b.text = Text(b, max(9, FontSize() - 1), "CENTER")
        b.text:SetPoint("CENTER", 0, 1)
        b.text:SetText(GUI:Tr(t[2]))
        b.line = b:CreateTexture(nil, "ARTWORK")
        b.line:SetTexture(GUI.Media.tex.white)
        b.line:SetPoint("BOTTOMLEFT", 4, 0)
        b.line:SetPoint("BOTTOMRIGHT", -4, 0)
        b.line:SetHeight(2)
        b:SetScript("OnClick", function(self)
            if not BW.state then return end
            BW.state.meter = self.meter
            DB().lastTab = self.meter
            BW.selectedIndex, BW.selectedSpell, BW.scroll = 1, nil, 0
            DM:RefreshBreakdownWindow()
        end)
        b:SetScript("OnEnter", function(self) self.text:SetTextColor(1, 1, 1, 1) end)
        b:SetScript("OnLeave", function() DM:PaintBreakdownTabs() end)
        tabs.buttons[i] = b
    end
    f.tabs = tabs

    -- summary
    f.summary = Text(f, FontSize())
    f.summary:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 4, -4)
    f.summary:SetPoint("TOPRIGHT", tabs, "BOTTOMRIGHT", -4, -4)
    f.summary:SetHeight(SUM_H)

    -- list area (columns + rows) and details
    f.left = CreateFrame("Frame", nil, f)
    f.cols = CreateFrame("Frame", nil, f.left)
    f.cols:SetPoint("TOPLEFT")
    f.cols:SetPoint("TOPRIGHT")
    f.cols:SetHeight(COLS_H)
    f.colSpell = ColumnHeader(f, "Spell", "name", "LEFT")
    f.colAmount = ColumnHeader(f, "Amount", "amount", "RIGHT")
    f.colPS = ColumnHeader(f, "Per sec", "ps", "RIGHT")
    f.colPct = ColumnHeader(f, "%", "amount", "RIGHT")
    f.list = CreateFrame("Frame", nil, f.left)
    f.list:SetPoint("TOPLEFT", f.cols, "BOTTOMLEFT", 0, -2)
    f.list:SetPoint("BOTTOMRIGHT")
    f.list:SetClipsChildren(true)
    f.list:EnableMouseWheel(true)
    f.list:SetScript("OnMouseWheel", function(_, d) DM:ScrollBreakdownWindow(d) end)
    f.rows = {}
    f.empty = Text(f.list, FontSize(), "CENTER")
    f.empty:SetPoint("CENTER")
    f.empty:SetTextColor(0.6, 0.62, 0.66)

    local det = CreateFrame("Frame", nil, f)
    GUI:CreateBackdrop(det)
    f.det = det
    det.icon = det:CreateTexture(nil, "ARTWORK")
    det.icon:SetSize(34, 34)
    det.icon:SetPoint("TOPLEFT", 10, -10)
    det.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    det.title = Text(det, FontSize() + 1)
    det.title:SetPoint("TOPLEFT", det.icon, "TOPRIGHT", 8, -2)
    det.title:SetPoint("RIGHT", -8, 0)
    det.sub = Text(det, max(9, FontSize() - 2))
    det.sub:SetPoint("TOPLEFT", det.title, "BOTTOMLEFT", 0, -4)
    det.sub:SetPoint("RIGHT", -8, 0)
    det.sub:SetTextColor(0.6, 0.62, 0.66)
    det.lines = {}
    for i = 1, 8 do
        local l = Text(det)
        local v = Text(det, nil, "RIGHT")
        det.lines[i] = { l = l, v = v }
    end
    det.tHead = Text(det, max(9, FontSize() - 1))
    det.tHead:SetTextColor(0.6, 0.62, 0.66)
    det.targets = {}
    for i = 1, 8 do
        local l = Text(det)
        local v = Text(det, nil, "RIGHT")
        det.targets[i] = { l = l, v = v }
    end
    det.note = det:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(det.note, nil, max(8, FontSize() - 3))
    det.note:SetJustifyH("LEFT")
    det.note:SetJustifyV("BOTTOM")
    det.note:SetWordWrap(true)
    det.note:SetNonSpaceWrap(true)
    det.note:SetPoint("BOTTOMLEFT", 10, 8)
    det.note:SetPoint("BOTTOMRIGHT", -10, 8)
    det.note:SetHeight(max(8, FontSize() - 3) * 3 + 6)
    det.note:SetTextColor(0.58, 0.6, 0.64)
    det.note:SetText("Blizzard's damage meter data has no hit, crit, average or maximum numbers.")

    -- overview page (blocks are pooled, built by DM:PaintBreakdownOverview)
    f.ov = CreateFrame("Frame", nil, f)
    f.ov:SetClipsChildren(true)
    f.ov.blocks = {}
    f.ov:Hide()
    -- death page (view + tools from Recap.lua, built on first paint)
    f.dt = CreateFrame("Frame", nil, f)
    f.dt:Hide()
    -- potions page (rows pooled, DM:PaintBreakdownPotions)
    f.pt = CreateFrame("Frame", nil, f)
    f.pt:SetClipsChildren(true)
    f.pt:EnableMouseWheel(true)
    f.pt:SetScript("OnMouseWheel", function(_, d)
        BW.ptScroll = max(0, (BW.ptScroll or 0) - d * 2)
        DM:RefreshBreakdownWindow()
    end)
    f.pt.rows = {}
    f.pt:Hide()
    -- player list (left) and its expand button while collapsed
    local pl = CreateFrame("Frame", nil, f)
    GUI:CreateBackdrop(pl)
    pl:EnableMouseWheel(true)
    pl:SetScript("OnMouseWheel", function(_, d) DM:ScrollBreakdownPlayers(d) end)
    pl.title = Text(pl, max(9, FontSize() - 1))
    pl.title:SetPoint("TOPLEFT", 8, -6)
    pl.title:SetTextColor(0.6, 0.62, 0.66)
    pl.title:SetText(GUI:Tr("Players"))
    pl.collapse = IconButton(pl, "back", 12, GUI:Tr("Hide the player list"), function() DM:SetBreakdownPlayerList(false) end)
    pl.collapse:SetPoint("TOPRIGHT", -5, -5)
    pl.rows = {}
    f.plist = pl
    f.plExpand = IconButton(f, "back", 12, GUI:Tr("Show the player list"), function() DM:SetBreakdownPlayerList(true) end, math.pi)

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
        d.width = max(MIN_W, floor(DM.Num(f:GetWidth(), d.width or 620) + 0.5))
        d.height = max(MIN_H, floor(DM.Num(f:GetHeight(), d.height or 400) + 0.5))
        f:SetSize(d.width, d.height)
        SavePosition(f)
        ApplyPosition(f)
        DM:RefreshBreakdownWindow()
    end)
    f:SetScript("OnSizeChanged", function()
        if f:IsShown() then DM:LayoutBreakdownWindow() end
    end)
    f:Hide()
    BW.frame = f
    return f
end

-------------------------------------------------------------------------------
-- Layout / painting
-------------------------------------------------------------------------------
function DM:PaintBreakdownTabs()
    local f = BW.frame
    if not (f and BW.state) then return end
    local r, g, b = Accent()
    local cur = TabFor(BW.state.meter)
    for _, btn in ipairs(f.tabs.buttons) do
        local active = btn.meter == cur
        btn.line:SetVertexColor(r, g, b, 1)
        btn.line:SetShown(active)
        if active then btn.text:SetTextColor(1, 1, 1, 1)
        elseif (btn.meter == DEATH and #(BW.playerDeaths or {}) == 0) or (btn.meter == POTIONS and not BW.potionsUsed) then
            local dr, dg, db = T:Color("textDim")
            btn.text:SetTextColor(dr, dg, db, 0.4)      -- nothing to show: dimmed (still clickable)
        else btn.text:SetTextColor(T:Color("textDim")) end
    end
end

function DM:PaintBreakdownColumns()
    local f = BW.frame
    if not f then return end
    local r, g, b = Accent()
    for _, c in ipairs({ f.colSpell, f.colAmount, f.colPS, f.colPct }) do
        local active = BW.canSort and BW.sort == c.key and c ~= f.colPct
        if active then c.text:SetTextColor(r, g, b, 1) else c.text:SetTextColor(0.82, 0.84, 0.88, 1) end
    end
end

function DM:LayoutBreakdownWindow()
    local f = BW.frame
    if not f then return end
    local fs = FontSize()
    local w = DM.Num(f:GetWidth(), DB().width or 620)
    local tr, tg, tb = T:Color("panel")
    f.hdr.bg:SetVertexColor(tr, tg, tb, 0.9)
    f.hdr.line:SetVertexColor(T:Color("border"))
    f.tabs.line:SetVertexColor(1, 1, 1, 0.07)
    -- tabs (squeezed to the window width when they don't fit)
    local x = 0
    local natural, total = {}, 0
    for i, b in ipairs(f.tabs.buttons) do
        DM:ApplyFont(b.text, nil, max(9, fs - 1))
        natural[i] = max(48, DM.Num(b.text:GetUnboundedStringWidth(), 50) + 16)
        total = total + natural[i] + 2
    end
    local scale = min(1, max(0.5, (w - 12) / max(1, total)))
    for i, b in ipairs(f.tabs.buttons) do
        b:SetWidth(floor(natural[i] * scale))
        b.text:SetWidth(max(10, floor(natural[i] * scale) - 4))
        b:ClearAllPoints()
        b:SetPoint("BOTTOMLEFT", x, 0)
        x = x + floor(natural[i] * scale) + 2
    end
    -- details on the right when there is room
    f.cmpBtn:SetShown(w >= 540)
    local top = -(1 + HEAD_H + TABS_H + SUM_H + 8)
    -- player list on the left (or its expand button)
    local plOn = DM:BreakdownPlayerListShown(w)
    local leftX = 8
    f.plist:ClearAllPoints()
    f.plExpand:ClearAllPoints()
    f.plist:SetShown(plOn)
    f.plExpand:SetShown(not plOn)
    if plOn then
        f.plist:SetPoint("TOPLEFT", 8, top)
        f.plist:SetPoint("BOTTOMLEFT", 8, 20)
        f.plist:SetWidth(PLIST_W)
        local pr, pg, pb = T:Color("panel")
        GUI:SetBackdropColor(f.plist, pr, pg, pb, 0.75)
        GUI:SetBorderColor(f.plist, T:Color("border"))
        DM:ApplyFont(f.plist.title, nil, max(9, fs - 1))
        f.plist.collapse.Paint(false)
        leftX = 8 + PLIST_W + 8
    else
        f.plExpand:SetPoint("TOPLEFT", 6, top - 2)
        f.plExpand.Paint(false)
        leftX = 8 + 14
    end
    local mode = BW.state and ModeOf(BW.state.meter) or "list"
    local overview = mode == "overview"
    BW.mode = mode
    f.ov:ClearAllPoints()
    f.ov:SetShown(overview)
    f.dt:ClearAllPoints()
    f.dt:SetShown(mode == "death")
    f.pt:ClearAllPoints()
    f.pt:SetShown(mode == "potions")
    if mode ~= "list" then
        f.left:Hide()
        f.det:Hide()
        local page = (overview and f.ov) or (mode == "death" and f.dt) or f.pt
        page:SetPoint("TOPLEFT", leftX, top)
        page:SetPoint("BOTTOMRIGHT", -8, 20)
    else
        f.left:Show()
    end
    local showDet = mode == "list" and DB().details and w - leftX >= 512
    local detW = showDet and max(200, floor((w - leftX) * 0.38)) or 0
    f.left:ClearAllPoints()
    f.left:SetPoint("TOPLEFT", leftX, top)
    f.left:SetPoint("BOTTOMRIGHT", -(8 + detW + (showDet and 8 or 0)), 20)
    f.det:SetShown(showDet)
    if showDet then
        f.det:ClearAllPoints()
        f.det:SetPoint("TOPLEFT", f.left, "TOPRIGHT", 8, 0)
        f.det:SetPoint("BOTTOMRIGHT", -8, 20)
        local pr, pg, pb = T:Color("panel")
        GUI:SetBackdropColor(f.det, pr, pg, pb, 0.75)
        GUI:SetBorderColor(f.det, T:Color("border"))
    end
    -- columns
    local cw = { pct = 52, ps = 66, amount = 72 }
    f.colPct:ClearAllPoints(); f.colPct:SetPoint("RIGHT", f.cols, "RIGHT", -4, 0); f.colPct:SetWidth(cw.pct)
    f.colPS:ClearAllPoints(); f.colPS:SetPoint("RIGHT", f.colPct, "LEFT", -4, 0); f.colPS:SetWidth(cw.ps)
    f.colAmount:ClearAllPoints(); f.colAmount:SetPoint("RIGHT", f.colPS, "LEFT", -4, 0); f.colAmount:SetWidth(cw.amount)
    f.colSpell:ClearAllPoints(); f.colSpell:SetPoint("LEFT", f.cols, "LEFT", 4 + fs + 10, 0); f.colSpell:SetPoint("RIGHT", f.colAmount, "LEFT", -4, 0)
    for _, c in ipairs({ f.colSpell, f.colAmount, f.colPS, f.colPct }) do DM:ApplyFont(c.text, nil, max(9, fs - 2)) end
    BW.colW = cw
    BW.rowH = fs + 9
end

-------------------------------------------------------------------------------
-- Data -> window
-------------------------------------------------------------------------------
local function SessionLabel(st)
    if st.sessionID then
        local s = DM:SegmentInfo(st.sessionID)
        return DM:EncounterMark(st.sessionID) .. ((s and s.name) or "Combat"), s and s.duration
    end
    if st.session == DM.SESSION_OVERALL then return "Overall", nil end
    return "Current fight", DM:CurrentDuration()
end

local function SpellLabel(s)
    local name = DM.SpellName(s.spellID)
    local pet = s.creatureName
    if PlainString(pet) and PlainString(name) then
        return { DAMAGE_METER_SPELL_ENTRY_CREATURE or "%s (%s)", name, pet }
    end
    if not issecretvalue(name) and name == nil then return { "%s", "Unknown" } end
    return { "%s", name }
end

-- view list of the spells (sorted while every value is plain)
local function BuildView(spells)
    local view = BW.view or {}
    BW.view = view
    wipe(view)
    if type(spells) ~= "table" then return view, false, 0 end
    local plain, sum = true, 0
    for i, s in ipairs(spells) do
        view[i] = s
        local v, ps, id = s.totalAmount, s.amountPerSecond, s.spellID
        if issecretvalue(v) or issecretvalue(ps) or issecretvalue(id) then plain = false
        elseif plain then sum = sum + (tonumber(v) or 0) end
    end
    if plain and BW.sort ~= "amount" or (plain and not BW.desc) then
        local key, desc = BW.sort, BW.desc
        local names = {}
        if key == "name" then
            for _, s in ipairs(view) do
                local n = DM.SpellName(s.spellID)
                names[s] = (type(n) == "string" and n or "") .. (PlainString(s.creatureName) or "")
            end
        end
        table.sort(view, function(a, b)
            local x, y
            if key == "name" then x, y = names[a], names[b]
            elseif key == "ps" then x, y = tonumber(a.amountPerSecond) or 0, tonumber(b.amountPerSecond) or 0
            else x, y = tonumber(a.totalAmount) or 0, tonumber(b.totalAmount) or 0 end
            if desc then return x > y end
            return x < y
        end)
    end
    return view, plain, sum
end

local function ListHeight(f)
    local h = DM.Num(f.list:GetHeight(), 0)
    if h <= 1 then h = DM.Num(f:GetHeight(), DB().height or 400) - (HEAD_H + TABS_H + SUM_H + COLS_H + 34) end
    return math.max(0, h)
end

function DM:ScrollBreakdownWindow(d)
    local f = BW.frame
    if not f then return end
    local n = BW.view and #BW.view or 0
    local listH = ListHeight(f)
    local visible = floor(listH / (BW.rowH or 21))
    BW.scroll = min(max(0, n - visible), max(0, (BW.scroll or 0) - d * 3))
    self:RefreshBreakdownWindow()
end

local function PaintDetails(f, s, sum, meter, st)
    local det = f.det
    if not det:IsShown() then return end
    local lines = det.lines
    for _, l in ipairs(lines) do l.l:SetText(""); l.v:SetText("") end
    for _, l in ipairs(det.targets) do l.l:SetText(""); l.v:SetText("") end
    det.tHead:SetText("")
    if not s then
        det.icon:SetTexture(nil)
        det.title:SetText("Select a spell")
        det.sub:SetText("")
        return
    end
    det.icon:SetTexture(DM.SpellIcon(s.spellID))
    local lab = SpellLabel(s)
    det.title:SetFormattedText(lab[1], lab[2], lab[3])
    local id = Plain(s.spellID)
    det.sub:SetText(id and ("Spell ID " .. id) or "")
    local n = 0
    local function Line(label, fmt, a, b)
        n = n + 1
        local l = lines[n]
        if not l then return end
        l.l:SetText(label)
        l.v:SetFormattedText(fmt, a, b)
    end
    Line("Amount", "%s", DM:Abbrev(s.totalAmount))
    Line("Per second", "%s", DM:Abbrev(s.amountPerSecond))
    local v = s.totalAmount
    if sum > 0 and not issecretvalue(v) then Line("Share of the player", "%.1f%%", (tonumber(v) or 0) / sum * 100) end
    local damage = meter == MT.DamageDone or meter == MT.DamageTaken or meter == MT.AvoidableDamageTaken
    local ok = s.overkillAmount
    if damage and (issecretvalue(ok) or (type(ok) == "number" and ok > 0)) then Line("Overkill", "%s", DM:Abbrev(ok)) end
    if meter == MT.DamageTaken or meter == MT.AvoidableDamageTaken then
        local av, dl = s.isAvoidable, s.isDeadly
        if not issecretvalue(av) and av ~= nil then Line("Avoidable", "%s", av and "Yes" or "No") end
        if not issecretvalue(dl) and dl then Line("Deadly", "%s", "Yes") end
    end
    local d = s.combatSpellDetails
    local un = d and d.unitName
    local unitLine
    if d and (issecretvalue(un) or PlainString(un)) then
        local taken = meter == MT.DamageTaken or meter == MT.AvoidableDamageTaken
        Line(taken and "From" or "Unit", "%s", un)
        unitLine = n
        local class = PlainString(d.unitClassFilename)
        local cr, cg, cb = DM:ClassColor(class)
        if cr and lines[n] then lines[n].v:SetTextColor(cr, cg, cb, 1) end
    end
    if PlainString(s.creatureName) then Line("Pet / guardian", "%s", s.creatureName) end
    -- layout
    local y = -54
    for i, l in ipairs(lines) do
        l.l:ClearAllPoints()
        l.v:ClearAllPoints()
        l.l:SetPoint("TOPLEFT", det, "TOPLEFT", 10, y)
        l.v:SetPoint("TOPRIGHT", det, "TOPRIGHT", -10, y)
        l.l:SetTextColor(0.62, 0.64, 0.68, 1)
        if i ~= unitLine then l.v:SetTextColor(1, 1, 1, 1) end
        if i <= n then y = y - (FontSize() + 6) end
    end
    -- enemies hit by this spell (damage done, out of combat)
    if meter ~= MT.DamageDone or not id then return end
    local map = DM:SpellTargets(st)
    local list = map and map[id]
    if not list or #list == 0 then
        if InCombatLockdown() then
            det.tHead:ClearAllPoints()
            det.tHead:SetPoint("TOPLEFT", det, "TOPLEFT", 10, y - 6)
            det.tHead:SetText("Targets are listed after combat.")
        end
        return
    end
    y = y - 6
    det.tHead:ClearAllPoints()
    det.tHead:SetPoint("TOPLEFT", det, "TOPLEFT", 10, y)
    det.tHead:SetText("Targets")
    y = y - (FontSize() + 4)
    local total = 0
    for _, t in ipairs(list) do total = total + t.amount end
    for i, t in ipairs(list) do
        local l = det.targets[i]
        if not l then break end
        l.l:ClearAllPoints()
        l.v:ClearAllPoints()
        l.l:SetPoint("TOPLEFT", det, "TOPLEFT", 14, y)
        l.l:SetPoint("RIGHT", l.v, "LEFT", -6, 0)
        l.v:SetPoint("TOPRIGHT", det, "TOPRIGHT", -10, y)
        l.l:SetText(t.name)
        l.l:SetTextColor(0.87, 0.4, 0.4, 1)
        l.v:SetFormattedText("%s  %.0f%%", DM:Abbrev(t.amount), total > 0 and t.amount / total * 100 or 0)
        l.v:SetTextColor(1, 1, 1, 1)
        y = y - (FontSize() + 5)
    end
end

-- enemies hit per spell by a player (EnemyDamageTaken cross reference;
-- out of combat, plain values only; cached until the data changes)
-- encounter bosses seen this session (names of boss1..8), for boss / adds
local bossNames, bossCount = {}, 0
local function NoteBosses()
    for i = 1, 8 do
        local u = "boss" .. i
        if UnitExists(u) then
            local n = PlainString(UnitName(u))
            if n and not bossNames[n] then
                if bossCount > 200 then wipe(bossNames); bossCount = 0 end
                bossNames[n] = true
                bossCount = bossCount + 1
            end
        end
    end
end
local BOSSEV = {}
GUI:RegisterEvent("INSTANCE_ENCOUNTER_ENGAGE_UNIT", BOSSEV, NoteBosses)
GUI:RegisterEvent("ENCOUNTER_START", BOSSEV, function() C_Timer.After(0.5, NoteBosses) end)

local function MatchName(un, pname, short)
    return un and (un == pname or un == short or ((Ambiguate and Ambiguate(un, "short")) == short))
end

-- the player's damage per enemy (Targets tab): enemies of the same name are
-- merged (count), each with its spells; out of combat, plain values only
function DM:PlayerTargets(st)
    if InCombatLockdown() then return nil end
    local pname = st.isPlayer and UnitName("player") or PlainString(st.name)
    if not pname then return nil end
    local short = (Ambiguate and Ambiguate(pname, "short")) or pname
    local key = "ptargets:" .. tostring(st.sessionID or ("t" .. tostring(st.session))) .. ":" .. pname
    local cached = self.targetCache[key]
    if cached then return cached end
    local session = self:GetSession({ meter = MT.EnemyDamageTaken, session = st.session, sessionID = st.sessionID })
    local enemies = session and session.combatSources
    local byName, list = {}, {}
    -- diagnostics (shown when nothing could be matched)
    local dg = { enemies = 0, ids = 0, sources = 0, spells = 0, secretUnit = 0, matched = 0, units = {} }
    if type(enemies) == "table" then
        dg.enemies = #enemies
        for i, en in ipairs(enemies) do
            if i > 80 then break end
            local g, cid = en.sourceGUID, Plain(en.sourceCreatureID)   -- a secret GUID still works as API argument
            local ename = PlainString(en.name)
            -- the name may be secret (instances): merged by creature then,
            -- the secret name is only handed to SetFormattedText
            local key = ename or (cid and ("cid:" .. tostring(cid))) or ("i:" .. i)
            if DM.HasEnemyID(g, cid) then
                dg.ids = dg.ids + 1
                local data = self:GetSource(st, g, cid, MT.EnemyDamageTaken)
                local spells = data and data.combatSpells
                if type(spells) == "table" then
                    dg.sources = dg.sources + 1
                    local t
                    for _, s in ipairs(spells) do
                        dg.spells = dg.spells + 1
                        local d = s.combatSpellDetails
                        local raw = d and d.unitName
                        if issecretvalue(raw) then dg.secretUnit = dg.secretUnit + 1 end
                        local un = PlainString(raw)
                        if un and #dg.units < 4 and not dg.units[un] then dg.units[un] = true; dg.units[#dg.units + 1] = un end
                        if MatchName(un, pname, short) then
                            dg.matched = dg.matched + 1
                            local amt = DM.EnemyEntryAmount(s)
                            if amt > 0 then
                                t = t or byName[key]
                                if not t then
                                    local cls = PlainString(en.classification)
                                    t = { name = ename or "?", nameValue = ename or en.name, amount = 0, count = 0, spells = {}, spellMap = {},
                                          boss = (cls == "worldboss") or (ename and bossNames[ename]) or false }
                                    byName[key] = t
                                    list[#list + 1] = t
                                end
                                if not t.counted then t.counted, t.count = true, t.count + 1 end
                                t.amount = t.amount + amt
                                local id = Plain(s.spellID)
                                if id then
                                    local sp = t.spellMap[id]
                                    if not sp then sp = { id = id, amount = 0 }; t.spellMap[id] = sp; t.spells[#t.spells + 1] = sp end
                                    sp.amount = sp.amount + amt
                                end
                            end
                        end
                    end
                    if t then t.counted = nil end
                end
            end
        end
    end
    local total, bossAmt = 0, 0
    for _, t in ipairs(list) do
        total = total + t.amount
        if t.boss then bossAmt = bossAmt + t.amount end
        table.sort(t.spells, function(a, b) return a.amount > b.amount end)
    end
    table.sort(list, function(a, b) return a.amount > b.amount end)
    local out = { list = list, total = total, boss = bossAmt, duration = tonumber(Plain(session and session.durationSeconds)) or tonumber(self:StateDuration(st)) or 0, diag = dg }
    self.targetCache[key] = out
    return out
end

-- enemies hit per spell by a player (EnemyDamageTaken cross reference;
-- out of combat, plain values only; cached until the data changes)
function DM:SpellTargets(st)
    if InCombatLockdown() then return nil end
    local pname = st.isPlayer and UnitName("player") or PlainString(st.name)
    if not pname then return nil end
    local short = (Ambiguate and Ambiguate(pname, "short")) or pname
    local key = "spells:" .. tostring(st.sessionID or ("t" .. tostring(st.session))) .. ":" .. pname
    local cached = self.targetCache[key]
    if cached then return cached end
    local session = self:GetSession({ meter = MT.EnemyDamageTaken, session = st.session, sessionID = st.sessionID })
    local enemies = session and session.combatSources
    local map = {}
    if type(enemies) == "table" then
        for i, en in ipairs(enemies) do
            if i > 40 then break end
            local g, cid, ename = en.sourceGUID, Plain(en.sourceCreatureID), PlainString(en.name)
            if DM.HasEnemyID(g, cid) and ename then
                local data = self:GetSource(st, g, cid, MT.EnemyDamageTaken)
                local spells = data and data.combatSpells
                if type(spells) == "table" then
                    for _, s in ipairs(spells) do
                        local d = s.combatSpellDetails
                        local un = d and PlainString(d.unitName)
                        local id = Plain(s.spellID)
                        if id and un and (un == pname or un == short or ((Ambiguate and Ambiguate(un, "short")) == short)) then
                            local amt = DM.EnemyEntryAmount(s)
                            if amt > 0 then
                                local list = map[id] or {}
                                map[id] = list
                                local hit
                                for _, t in ipairs(list) do if t.name == ename then hit = t break end end
                                if hit then hit.amount = hit.amount + amt else list[#list + 1] = { name = ename, amount = amt } end
                            end
                        end
                    end
                end
            end
        end
    end
    for _, list in pairs(map) do table.sort(list, function(a, b) return a.amount > b.amount end) end
    self.targetCache[key] = map
    return map
end

-- one failing part (e.g. an unexpected secret value) must not blank the
-- whole window: every part runs protected, each error is reported once
local reported = {}
local function Safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        local key = tostring(err)
        if not reported[key] then
            reported[key] = true
            geterrorhandler()(err)
        end
    end
    return ok
end

local function PaintHeader(self, f, st, entry, fs)
    local class = st.class
    if entry then
        st.nameValue = self:SourceName(entry)
        class = PlainString(entry.classFilename) or class
        local id = entry.specIconID
        if not GUI.isForever and (issecretvalue(id) or (type(id) == "number" and id ~= 0)) then
            f.spec:SetTexture(id)
            f.spec:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        else
            DM.SetClassIcon(f.spec, class, 0.07)
        end
    else
        DM.SetClassIcon(f.spec, class, 0.07)
    end
    st.class = class
    DM:ApplyFont(f.name, nil, fs + 3)
    local nv = st.nameValue
    if not issecretvalue(nv) and nv == nil then nv = "" end
    f.name:SetText(nv)
    local cr, cg, cb = ClassRGB(class)
    f.name:SetTextColor(cr, cg, cb, 1)
    f.nameBtn:SetWidth(max(40, min(260, DM.Num(f.name:GetUnboundedStringWidth(), 120) + 4)))
    local segName = SessionLabel(st)
    f.segText:SetText(segName)
    DM:ApplyFont(f.segText, nil, max(9, fs - 1))
    f.segBtn:SetWidth(max(60, min(200, DM.Num(f.segText:GetUnboundedStringWidth(), 90) + 30)))
end

local function PaintSummary(self, f, st, session, list, entry, rank, fs)
    local meter = st.meter
    local _, dur = SessionLabel(st)
    DM:ApplyFont(f.summary, nil, fs)
    local total, ps = 0, 0
    if entry then total, ps = entry.totalAmount, entry.amountPerSecond end
    local info = TYPE_INFO[meter] or {}
    local parts = {}
    local args = {}
    parts[#parts + 1] = "|cff9ea2aaTotal|r %s"
    args[#args + 1] = self:Abbrev(total)
    if not info.count then
        parts[#parts + 1] = "|cff9ea2aaPer second|r %s"
        args[#args + 1] = self:Abbrev(ps)
    end
    local stot = session and session.totalAmount
    if entry and not issecretvalue(total) and not issecretvalue(stot) and type(stot) == "number" and stot > 0 then
        parts[#parts + 1] = "|cff9ea2aaShare|r %s"
        args[#args + 1] = ("%.1f%%"):format((tonumber(total) or 0) / stot * 100)
    end
    if rank then
        parts[#parts + 1] = "|cff9ea2aaRank|r %s"
        args[#args + 1] = ("#%d of %d"):format(rank, #list)
    end
    local pdur = tonumber(Plain(dur))
    if pdur and pdur > 0 then
        parts[#parts + 1] = "|cff9ea2aaDuration|r %s"
        args[#args + 1] = self:FormatTime(pdur)
    end
    f.summary:SetFormattedText(table.concat(parts, "     "), args[1], args[2], args[3], args[4], args[5])
end

-- spell list; returns the selected spell entry and the plain spell sum
local SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"

-- Targets tab: summary (total, boss / adds split, number of targets)
local function PaintTargetSummary(self, f, st, data, fs)
    DM:ApplyFont(f.summary, nil, fs)
    if not data then
        f.summary:SetText(InCombatLockdown() and "|cff9ea2aaTargets are listed after combat (the values are secret during combat).|r" or "")
        return
    end
    local total = data.total or 0
    local parts = { ("|cff9ea2aaTotal|r %s"):format(self:Abbrev(total)) }
    if data.boss > 0 and total > 0 then
        parts[#parts + 1] = ("|cff9ea2aaBoss|r %s (%.0f%%)"):format(self:Abbrev(data.boss), data.boss / total * 100)
        local adds = total - data.boss
        parts[#parts + 1] = ("|cff9ea2aaAdds|r %s (%.0f%%)"):format(self:Abbrev(adds), adds / total * 100)
    end
    parts[#parts + 1] = ("|cff9ea2aaTargets|r %d"):format(#data.list)
    f.summary:SetText(table.concat(parts, "     "))
end

local function PaintTargetList(self, f, st, data, fs)
    local list = data and data.list or {}
    -- sort (plain values): name / amount / per second
    local view = BW.view or {}
    BW.view = view
    wipe(view)
    for i, t in ipairs(list) do view[i] = t end
    BW.canSort = true
    if BW.sort == "name" then
        table.sort(view, function(a, b) if BW.desc then return a.name > b.name end return a.name < b.name end)
    elseif not BW.desc then
        table.sort(view, function(a, b) return a.amount < b.amount end)
    end
    self:PaintBreakdownColumns()
    local dur = data and data.duration or 0
    local total = data and data.total or 0
    local maxV = list[1] and list[1].amount or 1
    local rowH = BW.rowH or (fs + 9)
    local listH = ListHeight(f)
    local visible = max(1, math.ceil(listH / rowH))
    BW.scroll = min(BW.scroll or 0, max(0, #view - floor(listH / rowH)))
    local cw = BW.colW or { pct = 52, ps = 66, amount = 72 }
    local barTex = self:Statusbar(self:DB().breakdown.texture)
    local sel = BW.selectedIndex or 1
    if sel > #view then sel = #view end
    -- opened from the overview: scroll the chosen entry into view
    if BW.reveal then
        BW.reveal = nil
        local fit = max(1, floor(listH / rowH))
        if sel > BW.scroll + fit then BW.scroll = min(max(0, #view - fit), sel - fit)
        elseif sel <= BW.scroll then BW.scroll = max(0, sel - 1) end
    end
    local ar, ag, ab = Accent()
    for k = 1, visible do
        local idx = BW.scroll + k
        local t = view[idx]
        local r = f.rows[k]
        if t then
            if not r then r = NewRow(f); f.rows[k] = r end
            r:SetHeight(rowH - 1)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", f.list, "TOPLEFT", 0, -(k - 1) * rowH)
            r:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", 0, -(k - 1) * rowH)
            r.index, r.spellID = idx, nil
            r.icon:ClearAllPoints()
            r.icon:SetPoint("LEFT", 2, 0)
            r.icon:SetSize(rowH - 3, rowH - 3)
            r.icon:SetTexCoord(0, 1, 0, 1)
            r.icon:SetTexture(t.boss and SKULL or nil)
            r.bar:ClearAllPoints()
            r.bar:SetPoint("TOPLEFT", rowH + 2, 0)
            r.bar:SetPoint("BOTTOMRIGHT")
            r.bar:SetStatusBarTexture(barTex)
            r.bar:SetStatusBarColor(0.87, 0.19, 0.19, 0.55)
            r.bar:SetMinMaxValues(0, maxV)
            r.bar:SetValue(t.amount)
            local pr, pg, pb = T:Color("panelLight")
            r.bg:SetVertexColor(pr, pg, pb, idx == sel and 0.9 or 0.35)
            r.sel:SetVertexColor(ar, ag, ab, 1)
            r.sel:SetShown(idx == sel)
            for _, x in ipairs({ r.name, r.amount, r.ps, r.pct }) do DM:ApplyFont(x, nil, fs) end
            r.pct:ClearAllPoints(); r.pct:SetPoint("RIGHT", r, "RIGHT", -4, 0); r.pct:SetWidth(cw.pct)
            r.ps:ClearAllPoints(); r.ps:SetPoint("RIGHT", r.pct, "LEFT", -4, 0); r.ps:SetWidth(cw.ps)
            r.amount:ClearAllPoints(); r.amount:SetPoint("RIGHT", r.ps, "LEFT", -4, 0); r.amount:SetWidth(cw.amount)
            r.name:ClearAllPoints(); r.name:SetPoint("LEFT", r.bar, "LEFT", 4, 0); r.name:SetPoint("RIGHT", r.amount, "LEFT", -6, 0)
            if t.count > 1 then
                r.name:SetFormattedText("%s  |cff9ea2aax%d|r", t.nameValue, t.count)
            else
                r.name:SetFormattedText("%s", t.nameValue)
            end
            r.amount:SetText(self:Abbrev(t.amount))
            r.ps:SetText(dur > 0 and self:Abbrev(t.amount / dur) or "")
            r.pct:SetText(total > 0 and ("%.1f%%"):format(t.amount / total * 100) or "")
            r.ps:SetTextColor(0.75, 0.77, 0.8, 1)
            r.pct:SetTextColor(0.75, 0.77, 0.8, 1)
            r:Show()
        elseif r then
            r:Hide()
        end
    end
    for k = visible + 1, #f.rows do f.rows[k]:Hide() end
    if #view == 0 then
        if InCombatLockdown() then
            f.empty:SetText("Targets are listed after combat.")
        else
            -- what the game handed out (helps when nothing matches)
            local dg = data and data.diag
            local extra = ""
            if dg then
                extra = ("\n\n|cff808080enemies %d · readable %d · with data %d · entries %d · secret names %d · yours %d%s|r"):format(
                    dg.enemies, dg.ids, dg.sources, dg.spells, dg.secretUnit, dg.matched,
                    #dg.units > 0 and ("\nunits: " .. table.concat(dg.units, ", ")) or "")
            end
            f.empty:SetText("No enemies damaged by this player in this view." .. extra)
        end
        f.empty:Show()
    else
        f.empty:Hide()
    end
    return view[sel]
end

-- Targets tab details: the selected enemy and the spells used on it
local function PaintTargetDetails(f, t, data)
    local det = f.det
    if not det:IsShown() then return end
    for _, l in ipairs(det.lines) do l.l:SetText(""); l.v:SetText("") end
    for _, l in ipairs(det.targets) do l.l:SetText(""); l.v:SetText("") end
    det.tHead:SetText("")
    if not t then
        det.icon:SetTexture(nil)
        det.title:SetText("Select a target")
        det.sub:SetText("")
        return
    end
    det.icon:SetTexCoord(0, 1, 0, 1)
    det.icon:SetTexture(t.boss and SKULL or nil)
    det.title:SetFormattedText("%s", t.nameValue)
    det.sub:SetText((t.boss and "Boss" or "Add") .. (t.count > 1 and (" - %d enemies of this name"):format(t.count) or ""))
    local total, dur = data.total or 0, data.duration or 0
    local rows = {
        { "Amount", DM:Abbrev(t.amount) },
        { "Per second", dur > 0 and DM:Abbrev(t.amount / dur) or "-" },
        { "Share of the player", total > 0 and ("%.1f%%"):format(t.amount / total * 100) or "-" },
    }
    local y = -54
    for i, row in ipairs(rows) do
        local l = det.lines[i]
        l.l:ClearAllPoints(); l.v:ClearAllPoints()
        l.l:SetPoint("TOPLEFT", det, "TOPLEFT", 10, y)
        l.v:SetPoint("TOPRIGHT", det, "TOPRIGHT", -10, y)
        l.l:SetTextColor(0.62, 0.64, 0.68, 1)
        l.v:SetTextColor(1, 1, 1, 1)
        l.l:SetText(row[1])
        l.v:SetText(row[2])
        y = y - (FontSize() + 6)
    end
    y = y - 6
    if #t.spells == 0 then return end
    det.tHead:ClearAllPoints()
    det.tHead:SetPoint("TOPLEFT", det, "TOPLEFT", 10, y)
    det.tHead:SetText("Spells on this target")
    y = y - (FontSize() + 4)
    for i, sp in ipairs(t.spells) do
        local l = det.targets[i]
        if not l then break end
        l.l:ClearAllPoints(); l.v:ClearAllPoints()
        l.l:SetPoint("TOPLEFT", det, "TOPLEFT", 14, y)
        l.l:SetPoint("RIGHT", l.v, "LEFT", -6, 0)
        l.v:SetPoint("TOPRIGHT", det, "TOPRIGHT", -10, y)
        local n = DM.SpellName(sp.id)
        l.l:SetText(type(n) == "string" and n or ("Spell " .. sp.id))
        l.l:SetTextColor(0.85, 0.87, 0.9, 1)
        l.v:SetFormattedText("%s  %.0f%%", DM:Abbrev(sp.amount), t.amount > 0 and sp.amount / t.amount * 100 or 0)
        l.v:SetTextColor(1, 1, 1, 1)
        y = y - (FontSize() + 5)
    end
end

-- spell list; returns the selected spell entry and the plain spell sum
local function PaintList(self, f, st, fs)
    local meter = st.meter
    local info = TYPE_INFO[meter] or {}
    local cr, cg, cb = ClassRGB(st.class)
    local data = self:GetSource({ meter = meter, session = st.session, sessionID = st.sessionID }, st.guid, st.cid, meter)
    local spells = data and data.combatSpells
    local view, plain, sum = BuildView(spells)
    BW.canSort = plain
    self:PaintBreakdownColumns()
    local maxV = data and data.maxAmount
    if not issecretvalue(maxV) and (type(maxV) ~= "number" or maxV <= 0) then
        maxV = BarValue(spells and spells[1] and spells[1].totalAmount)
        if plain then
            local m = 0
            for _, s in ipairs(view) do m = max(m, tonumber(s.totalAmount) or 0) end
            maxV = m
        end
    end
    local rowH = BW.rowH or (fs + 9)
    local listH = ListHeight(f)
    local visible = max(1, math.ceil(listH / rowH))
    BW.scroll = min(BW.scroll or 0, max(0, #view - floor(listH / rowH)))
    local cw = BW.colW or { pct = 52, ps = 66, amount = 72 }
    local barTex = self:Statusbar(self:DB().breakdown.texture)
    -- selection follows the spell ID when plain
    if BW.selectedSpell then
        for i, s in ipairs(view) do if Plain(s.spellID) == BW.selectedSpell then BW.selectedIndex = i break end end
    end
    local sel = BW.selectedIndex or 1
    if sel > #view then sel = #view end
    -- opened from the overview: scroll the chosen entry into view
    if BW.reveal then
        BW.reveal = nil
        local fit = max(1, floor(listH / rowH))
        if sel > BW.scroll + fit then BW.scroll = min(max(0, #view - fit), sel - fit)
        elseif sel <= BW.scroll then BW.scroll = max(0, sel - 1) end
    end
    local ar, ag, ab = Accent()
    for k = 1, visible do
        local idx = BW.scroll + k
        local s = view[idx]
        local r = f.rows[k]
        if s then
            if not r then r = NewRow(f); f.rows[k] = r end
            local okRow = Safe(function()
            r:SetHeight(rowH - 1)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", f.list, "TOPLEFT", 0, -(k - 1) * rowH)
            r:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", 0, -(k - 1) * rowH)
            r.index, r.spellID = idx, Plain(s.spellID)
            r.icon:ClearAllPoints()
            r.icon:SetPoint("LEFT", 2, 0)
            r.icon:SetSize(rowH - 3, rowH - 3)
            r.icon:SetTexture(DM.SpellIcon(s.spellID))
            r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            r.bar:ClearAllPoints()
            r.bar:SetPoint("TOPLEFT", rowH + 2, 0)
            r.bar:SetPoint("BOTTOMRIGHT")
            r.bar:SetStatusBarTexture(barTex)
            r.bar:SetStatusBarColor(cr, cg, cb, 0.55)
            if GUI.is122 then
                -- 12.2: untagged secret amounts: fixed fill (DM.SetBar122)
                DM.SetBar122(r.bar, BarValue(s.totalAmount), maxV)
            else
                r.bar:SetMinMaxValues(0, maxV)
                r.bar:SetValue(BarValue(s.totalAmount))
            end
            local pr, pg, pb = T:Color("panelLight")
            r.bg:SetVertexColor(pr, pg, pb, idx == sel and 0.9 or 0.35)
            r.sel:SetVertexColor(ar, ag, ab, 1)
            r.sel:SetShown(idx == sel)
            for _, t in ipairs({ r.name, r.amount, r.ps, r.pct }) do DM:ApplyFont(t, nil, fs) end
            r.pct:ClearAllPoints(); r.pct:SetPoint("RIGHT", r, "RIGHT", -4, 0); r.pct:SetWidth(cw.pct)
            r.ps:ClearAllPoints(); r.ps:SetPoint("RIGHT", r.pct, "LEFT", -4, 0); r.ps:SetWidth(cw.ps)
            r.amount:ClearAllPoints(); r.amount:SetPoint("RIGHT", r.ps, "LEFT", -4, 0); r.amount:SetWidth(cw.amount)
            r.name:ClearAllPoints(); r.name:SetPoint("LEFT", r.bar, "LEFT", 4, 0); r.name:SetPoint("RIGHT", r.amount, "LEFT", -6, 0)
            local lab = SpellLabel(s)
            r.name:SetFormattedText(lab[1], lab[2], lab[3])
            r.amount:SetFormattedText("%s", self:Abbrev(s.totalAmount))
            if info.count then r.ps:SetText("") else r.ps:SetFormattedText("%s", self:Abbrev(s.amountPerSecond)) end
            local v = s.totalAmount
            if plain and sum > 0 then r.pct:SetFormattedText("%.1f%%", (tonumber(v) or 0) / sum * 100) else r.pct:SetText("") end
            r.ps:SetTextColor(0.75, 0.77, 0.8, 1)
            r.pct:SetTextColor(0.75, 0.77, 0.8, 1)
            end)
            r:SetShown(okRow)
        elseif r then
            r:Hide()
        end
    end
    for k = visible + 1, #f.rows do f.rows[k]:Hide() end
    if #view == 0 then
        f.empty:SetText((st.guid or st.cid) and "No data for this player in this view." or "Details are secret during combat.")
        f.empty:Show()
    else
        f.empty:Hide()
    end
    return view[sel], sum
end

-------------------------------------------------------------------------------
-- Compare: the shown player against another player (same segment) or
-- against the same player in another segment - spell by spell. After
-- combat only (amounts and spell IDs are secret in combat).
-------------------------------------------------------------------------------
local function ShortName(n)
    if issecretvalue(n) or type(n) ~= "string" or n == "" then return nil end
    return (Ambiguate and Ambiguate(n, "short")) or n
end

local function StateName(st)
    return ShortName(st.isPlayer and UnitName("player") or PlainString(st.name)) or "?"
end

local function ClearRows(f)
    for _, r in ipairs(f.rows) do r:Hide() end
end

local function ClearDetails(f)
    local det = f.det
    for _, l in ipairs(det.lines) do l.l:SetText(""); l.v:SetText("") end
    for _, l in ipairs(det.targets) do l.l:SetText(""); l.v:SetText("") end
    det.tHead:SetText("")
    det.icon:SetTexture(nil)
    det.title:SetText("")
    det.sub:SetText("")
end

-- spell rows of both sides: { id, pet, a, b } or nil, reason
local function CompareRows(self, st, cmp)
    local meter = st.meter
    local dA = self:GetSource({ meter = meter, session = st.session, sessionID = st.sessionID }, st.guid, st.cid, meter)
    local dB = self:GetSource({ meter = meter, session = cmp.follow and st.session or cmp.session,
                                sessionID = cmp.follow and st.sessionID or cmp.sessionID }, cmp.guid, nil, meter)
    local map, rows = {}, {}
    local function Add(spells, side)
        if type(spells) ~= "table" then return true end
        for _, s in ipairs(spells) do
            local id, v, pet = s.spellID, s.totalAmount, s.creatureName
            if issecretvalue(id) or issecretvalue(v) or issecretvalue(pet) then return false end
            local key = tostring(id) .. ":" .. (type(pet) == "string" and pet or "")
            local r = map[key]
            if not r then
                r = { id = id, pet = PlainString(pet), a = 0, b = 0 }
                map[key] = r
                rows[#rows + 1] = r
            end
            r[side] = r[side] + (tonumber(v) or 0)
        end
        return true
    end
    if not Add(dA and dA.combatSpells, "a") or not Add(dB and dB.combatSpells, "b") then
        return nil, "Comparisons are available after combat (the values are secret during combat)."
    end
    table.sort(rows, function(x, y) return max(x.a, x.b) > max(y.a, y.b) end)
    return rows
end

-- signed difference of A against B ("+12%"), colored
local function DiffText(a, b)
    if b <= 0 then return a > 0 and "|cff40d040+|r" or "" end
    local p = (a - b) / b * 100
    local color = p >= 0.5 and "40d040" or (p <= -0.5 and "ff5050" or "c8c8c8")
    return ("|cff%s%+.0f%%|r"):format(color, p)
end

local function PaintCompare(self, f, st, fs)
    local cmp = BW.compare
    local nameA, nameB = StateName(st), cmp.label or "?"
    f.colSpell.text:SetText(GUI:Tr("Spell"))
    f.colAmount.text:SetText(nameA)
    f.colPS.text:SetText(nameB)
    f.colPct.text:SetText(GUI:Tr("Diff"))
    BW.canSort = false
    self:PaintBreakdownColumns()
    DM:ApplyFont(f.summary, nil, fs)
    local view = BW.view or {}
    BW.view = view
    wipe(view)
    local rows, why
    if InCombatLockdown() then
        why = "Comparisons are available after combat (the values are secret during combat)."
    else
        rows, why = CompareRows(self, st, cmp)
    end
    if not rows then
        ClearRows(f)
        if f.det:IsShown() then ClearDetails(f) end
        f.summary:SetText("")
        f.empty:SetText(GUI:Tr(why))
        f.empty:Show()
        return
    end
    local ta, tb = 0, 0
    for i, r in ipairs(rows) do view[i] = r; ta = ta + r.a; tb = tb + r.b end
    f.summary:SetFormattedText("|cff9ea2aa%s|r %s     |cff9ea2aa%s|r %s     |cff9ea2aa%s|r %s",
        nameA, self:Abbrev(ta), nameB, self:Abbrev(tb), GUI:Tr("Diff"), DiffText(ta, tb))
    local maxV = 1
    for _, r in ipairs(rows) do maxV = max(maxV, r.a, r.b) end
    local rowH = BW.rowH or (fs + 9)
    local listH = ListHeight(f)
    local visible = max(1, math.ceil(listH / rowH))
    BW.scroll = min(BW.scroll or 0, max(0, #view - floor(listH / rowH)))
    local cw = BW.colW or { pct = 52, ps = 66, amount = 72 }
    local barTex = self:Statusbar(self:DB().breakdown.texture)
    if BW.selectedSpell then
        for i, r in ipairs(view) do if r.id == BW.selectedSpell then BW.selectedIndex = i break end end
    end
    local sel = min(BW.selectedIndex or 1, #view)
    local cr, cg, cb = ClassRGB(st.class)
    local ar, ag, ab = Accent()
    for k = 1, visible do
        local idx = BW.scroll + k
        local s = view[idx]
        local r = f.rows[k]
        if s then
            if not r then r = NewRow(f); f.rows[k] = r end
            r:SetHeight(rowH - 1)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", f.list, "TOPLEFT", 0, -(k - 1) * rowH)
            r:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", 0, -(k - 1) * rowH)
            r.index, r.spellID = idx, s.id
            r.icon:ClearAllPoints()
            r.icon:SetPoint("LEFT", 2, 0)
            r.icon:SetSize(rowH - 3, rowH - 3)
            r.icon:SetTexture(DM.SpellIcon(s.id))
            r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            r.bar:ClearAllPoints()
            r.bar:SetPoint("TOPLEFT", rowH + 2, 0)
            r.bar:SetPoint("BOTTOMRIGHT")
            r.bar:SetStatusBarTexture(barTex)
            r.bar:SetStatusBarColor(cr, cg, cb, 0.55)
            r.bar:SetMinMaxValues(0, maxV)
            r.bar:SetValue(s.a)
            local pr, pg, pb = T:Color("panelLight")
            r.bg:SetVertexColor(pr, pg, pb, idx == sel and 0.9 or 0.35)
            r.sel:SetVertexColor(ar, ag, ab, 1)
            r.sel:SetShown(idx == sel)
            for _, t in ipairs({ r.name, r.amount, r.ps, r.pct }) do DM:ApplyFont(t, nil, fs) end
            r.pct:ClearAllPoints(); r.pct:SetPoint("RIGHT", r, "RIGHT", -4, 0); r.pct:SetWidth(cw.pct)
            r.ps:ClearAllPoints(); r.ps:SetPoint("RIGHT", r.pct, "LEFT", -4, 0); r.ps:SetWidth(cw.ps)
            r.amount:ClearAllPoints(); r.amount:SetPoint("RIGHT", r.ps, "LEFT", -4, 0); r.amount:SetWidth(cw.amount)
            r.name:ClearAllPoints(); r.name:SetPoint("LEFT", r.bar, "LEFT", 4, 0); r.name:SetPoint("RIGHT", r.amount, "LEFT", -6, 0)
            local n = DM.SpellName(s.id)
            n = (not issecretvalue(n) and type(n) == "string") and n or ("Spell " .. tostring(s.id))
            if s.pet then r.name:SetFormattedText(DAMAGE_METER_SPELL_ENTRY_CREATURE or "%s (%s)", n, s.pet) else r.name:SetText(n) end
            r.amount:SetText(s.a > 0 and self:Abbrev(s.a) or "-")
            r.ps:SetText(s.b > 0 and self:Abbrev(s.b) or "-")
            r.pct:SetText(DiffText(s.a, s.b))
            r.ps:SetTextColor(1, 1, 1, 1)
            r.pct:SetTextColor(1, 1, 1, 1)
            r:Show()
        elseif r then
            r:Hide()
        end
    end
    for k = visible + 1, #f.rows do f.rows[k]:Hide() end
    if #view == 0 then
        f.empty:SetText(GUI:Tr("No data for this player in this view."))
        f.empty:Show()
    else
        f.empty:Hide()
    end
    -- details: the selected spell on both sides
    if not f.det:IsShown() then return end
    ClearDetails(f)
    local s = view[sel]
    if not s then return end
    local n = DM.SpellName(s.id)
    local det = f.det
    det.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    det.icon:SetTexture(DM.SpellIcon(s.id))
    det.title:SetText((not issecretvalue(n) and type(n) == "string") and n or ("Spell " .. tostring(s.id)))
    det.sub:SetText(s.pet or "")
    local lines = {
        { nameA, self:Abbrev(s.a) .. ((ta > 0) and ("  (%.1f%%)"):format(s.a / ta * 100) or "") },
        { nameB, self:Abbrev(s.b) .. ((tb > 0) and ("  (%.1f%%)"):format(s.b / tb * 100) or "") },
        { GUI:Tr("Difference"), self:Abbrev(math.abs(s.a - s.b)) .. "  " .. DiffText(s.a, s.b) },
    }
    local y = -54
    for i, row in ipairs(lines) do
        local l = det.lines[i]
        l.l:ClearAllPoints(); l.v:ClearAllPoints()
        l.l:SetPoint("TOPLEFT", det, "TOPLEFT", 10, y)
        l.v:SetPoint("TOPRIGHT", det, "TOPRIGHT", -10, y)
        l.l:SetTextColor(0.62, 0.64, 0.68, 1)
        l.v:SetTextColor(1, 1, 1, 1)
        l.l:SetText(row[1])
        l.v:SetText(row[2])
        y = y - (FontSize() + 6)
    end
end

-- report: spells (or targets) of the shown player
function DM:BreakdownReportLines()
    local st = BW.state
    if not st then return nil, "Nothing to report." end
    if InCombatLockdown() then return nil, "The values are secret during combat. Report after the fight." end
    local name = StateName(st)
    if name == "?" then return nil, "The values are secret during combat. Report after the fight." end
    if st.meter == DEATH then
        local s = BW.deathSrc
        if not s then return nil, "Nothing to report." end
        return self:RecapReportLines({ recapID = Plain(s.deathRecapID), src = s })
    end
    if st.meter == POTIONS then return self:PotionReportLines(st) end
    if st.meter == TARGETS then
        local data = self:PlayerTargets(st)
        local list = data and data.list
        if type(list) ~= "table" or #list == 0 then return nil, "Nothing to report." end
        local lines = { ("GravityUI: %s - %s (%s)"):format(name, GUI:Tr("Targets"), self:StateLabel(st)) }
        local total = data.total or 0
        for i = 1, min(self:ReportCount(), #list) do
            local t = list[i]
            local n = PlainString(t.name) or "?"
            if t.count and t.count > 1 then n = ("%s x%d"):format(n, t.count) end
            lines[#lines + 1] = total > 0 and ("%d. %s  %s (%.1f%%)"):format(i, n, self:Abbrev(t.amount), t.amount / total * 100)
                or ("%d. %s  %s"):format(i, n, self:Abbrev(t.amount))
        end
        return lines
    end
    local meter = DataMeter(st.meter)        -- Overview: damage done spells
    return self:SpellReportLines({ meter = meter, session = st.session, sessionID = st.sessionID }, st.guid, st.cid, meter, name)
end

function DM:RefreshBreakdownWindow()
    local f, st = BW.frame, BW.state
    if not (f and st and f:IsShown()) then return end
    local fs = FontSize()
    st.meter = TabFor(st.meter)
    -- overview / death / list pages swap their areas
    if BW.mode ~= ModeOf(st.meter) then self:LayoutBreakdownWindow() end
    -- this player's deaths in the view (Death tab, dimmed tab without one)
    if self.DeathList then BW.playerDeaths = self:DeathList(st, BW.playerDeaths, st.guid, st.isPlayer) end
    -- anyone used a potion / healthstone (Potions tab dimmed otherwise; after combat only)
    BW.potionsUsed = false
    if not InCombatLockdown() and self.PotionData then
        for _, p in ipairs(self:PotionData(st) or {}) do
            if p.amount > 0 then BW.potionsUsed = true break end
        end
    end
    Safe(self.PaintBreakdownTabs, self)
    local session = self:GetSession({ meter = DataMeter(st.meter), session = st.session, sessionID = st.sessionID })
    local list = session and session.combatSources
    local entry, rank = FindEntry(list, st)
    Safe(PaintHeader, self, f, st, entry, fs)
    if f.plist:IsShown() then Safe(self.PaintBreakdownPlayers, self, f, st, fs) end
    -- compare button / mode (not on the Targets tab)
    local cmp = BW.compare
    if cmp and cmp.guid == st.guid and cmp.isPlayer == st.isPlayer
        and (cmp.follow or (cmp.session == st.session and cmp.sessionID == st.sessionID)) then
        BW.compare, cmp = nil, nil
    end
    f.cmpText:SetText(cmp and (GUI:Tr("vs") .. " " .. (cmp.label or "?")) or GUI:Tr("Compare"))
    f.cmpBtn:SetWidth(max(70, min(170, DM.Num(f.cmpText:GetUnboundedStringWidth(), 60) + 16)))
    if st.meter == OVERVIEW then
        Safe(self.PaintBreakdownOverview, self, f, st, session, list, entry, rank, fs)
        return
    end
    if st.meter == DEATH then
        Safe(self.PaintBreakdownDeath, self, f, st, fs)
        return
    end
    if st.meter == POTIONS then
        Safe(self.PaintBreakdownPotions, self, f, st, fs)
        return
    end
    if cmp and st.meter ~= TARGETS then
        Safe(PaintCompare, self, f, st, fs)
        return
    end
    f.colAmount.text:SetText("Amount")
    f.colPS.text:SetText("Per sec")
    f.colPct.text:SetText("%")
    if st.meter == TARGETS then
        f.colSpell.text:SetText("Target")
        local data
        Safe(function() data = self:PlayerTargets(st) end)
        Safe(PaintTargetSummary, self, f, st, data, fs)
        local sel
        Safe(function() sel = PaintTargetList(self, f, st, data, fs) end)
        Safe(PaintTargetDetails, f, sel, data)
        return
    end
    f.colSpell.text:SetText("Spell")
    Safe(PaintSummary, self, f, st, session, list, entry, rank, fs)
    local sel, sum
    Safe(function() sel, sum = PaintList(self, f, st, fs) end)
    Safe(PaintDetails, f, sel, sum or 0, st.meter, st)
end

-------------------------------------------------------------------------------
-- Navigation
-------------------------------------------------------------------------------
-- players of the current view that can be opened (plain / bridged GUID)
local function Candidates()
    local st = BW.state
    local session = DM:GetSession({ meter = DataMeter(st.meter), session = st.session, sessionID = st.sessionID })
    local list = session and session.combatSources
    local out = {}
    if type(list) ~= "table" then return out end
    for i, src in ipairs(list) do
        local g = DM:ResolveGUID(src)
        if g or src.isLocalPlayer == true then
            out[#out + 1] = { src = src, guid = g, rank = i, isPlayer = src.isLocalPlayer == true }
        end
    end
    return out
end

local function Select(c)
    local st = BW.state
    st.guid, st.isPlayer, st.cid = c.guid, c.isPlayer, nil
    st.name = Plain(c.src.name)
    st.nameValue = DM:SourceName(c.src)
    st.class = PlainString(c.src.classFilename)
    -- a segment comparison belongs to the previous player
    if BW.compare and not BW.compare.follow then BW.compare = nil end
    BW.selectedIndex, BW.selectedSpell, BW.scroll = 1, nil, 0
    DM:RefreshBreakdownWindow()
end

function DM:StepBreakdownPlayer(dir)
    if not BW.state then return end
    local list = Candidates()
    if #list == 0 then return end
    local cur = 0
    for i, c in ipairs(list) do
        if (BW.state.isPlayer and c.isPlayer) or (not BW.state.isPlayer and c.guid and c.guid == BW.state.guid) then cur = i break end
    end
    local n = cur + dir
    if n < 1 then n = #list elseif n > #list then n = 1 end
    Select(list[n])
end

function DM:BreakdownPlayerMenu()
    local items = {}
    for _, c in ipairs(Candidates()) do
        local name = c.isPlayer and (UnitName("player") or "You") or PlainString(c.src.name)
        if name then name = (Ambiguate and Ambiguate(name, "short")) or name end
        local class = PlainString(c.src.classFilename)
        if not name then
            name = ((class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class or "Player") .. " #" .. c.rank
        end
        local cc = c
        items[#items + 1] = {
            text = ("%d. %s"):format(c.rank, name),
            active = function() return (BW.state.isPlayer and cc.isPlayer) or (cc.guid ~= nil and cc.guid == BW.state.guid) end,
            onClick = function() Select(cc) end,
        }
    end
    if #items == 0 then items[1] = { header = "No players" } end
    return items
end

function DM:BreakdownSegmentMenu()
    local st = BW.state
    local items = {}
    for _, s in ipairs(self:Segments()) do
        local id = s.id
        items[#items + 1] = {
            text = self:EncounterMark(id) .. s.name, timer = s.duration and self:FormatTime(s.duration) or nil,
            active = function() return st.sessionID == id end,
            onClick = function() st.sessionID = id; BW.selectedSpell = nil; DM:RefreshBreakdownWindow() end,
        }
    end
    items[#items + 1] = "-"
    items[#items + 1] = { text = "Current fight", active = function() return not st.sessionID and st.session == DM.SESSION_CURRENT end,
        onClick = function() st.sessionID, st.session = nil, DM.SESSION_CURRENT; DM:RefreshBreakdownWindow() end }
    items[#items + 1] = { text = "Overall", active = function() return not st.sessionID and st.session == DM.SESSION_OVERALL end,
        onClick = function() st.sessionID, st.session = nil, DM.SESSION_OVERALL; DM:RefreshBreakdownWindow() end }
    return items
end

-- compare with: another player (same segment) or the same player in another segment
function DM:BreakdownCompareMenu()
    local st = BW.state
    local items = {}
    if not st then return items end
    items[#items + 1] = { text = "Off", active = function() return BW.compare == nil end,
        onClick = function() BW.compare = nil; DM:RefreshBreakdownWindow() end }
    local function Pick(c)
        BW.compare = c
        BW.selectedSpell, BW.scroll = nil, 0
        DM:RefreshBreakdownWindow()
    end
    local function IsCur(c)
        local x = BW.compare
        return x ~= nil and x.guid == c.guid and x.follow == c.follow and x.session == c.session and x.sessionID == c.sessionID
    end
    items[#items + 1] = { header = "Players" }
    for _, c in ipairs(Candidates()) do
        local same = (st.isPlayer and c.isPlayer) or (not st.isPlayer and c.guid ~= nil and c.guid == st.guid)
        if not same and c.guid then
            local name = ShortName(c.isPlayer and UnitName("player") or PlainString(c.src.name))
            if name then
                local cc = { guid = c.guid, isPlayer = c.isPlayer, follow = true, label = name }
                items[#items + 1] = { text = ("%d. %s"):format(c.rank, name), active = function() return IsCur(cc) end,
                    onClick = function() Pick(cc) end }
            end
        end
    end
    items[#items + 1] = { header = "Same player, other segment" }
    local segs = { { session = DM.SESSION_CURRENT, label = GUI:Tr("Current fight") }, { session = DM.SESSION_OVERALL, label = GUI:Tr("Overall") } }
    for _, s in ipairs(self:Segments()) do segs[#segs + 1] = { sessionID = s.id, session = st.session, label = s.name, mark = self:EncounterMark(s.id) } end
    for _, s in ipairs(segs) do
        local isCurSeg = (s.sessionID and s.sessionID == st.sessionID) or (not s.sessionID and not st.sessionID and s.session == st.session)
        if not isCurSeg then
            local cc = { guid = st.guid, isPlayer = st.isPlayer, session = s.session, sessionID = s.sessionID, label = s.label }
            items[#items + 1] = { text = (s.mark or "") .. s.label, active = function() return IsCur(cc) end, onClick = function() Pick(cc) end }
        end
    end
    return items
end

-------------------------------------------------------------------------------
-- Open / close
-------------------------------------------------------------------------------
-- returns false when the row can't be shown in the window (caller falls back)
function DM:OpenBreakdownWindow(w, src)
    if type(src) ~= "table" then return false end
    local wdb = w:DB()
    local meter = TabFor(wdb.meter)
    if not SUPPORTED[meter] then return false end
    if self.preview or w.editPreview then
        GUI:Print("Test bars have no details.")
        return true
    end
    local guid = self:ResolveGUID(src)
    local isPlayer = src.isLocalPlayer == true
    if not guid and not isPlayer then
        GUI:Print("Details are secret during combat.")
        return true
    end
    BW.state = {
        meter = meter, session = wdb.session, sessionID = w.sessionID,
        guid = guid, isPlayer = isPlayer, name = Plain(src.name), nameValue = self:SourceName(src),
        class = PlainString(src.classFilename), baseMeter = meter,
    }
    -- start page: Overview (default) / the window's meter type / last used tab
    local start = DB().startPage or "overview"
    if start == "overview" then
        BW.state.meter = OVERVIEW
    elseif start == "last" then
        local last = DB().lastTab
        local valid = false
        for _, t in ipairs(TABS) do if t[1] == last then valid = true break end end
        BW.state.meter = valid and last or OVERVIEW
    end
    BW.selectedIndex, BW.selectedSpell, BW.scroll, BW.plScroll = 1, nil, 0, 0
    BW.compare = nil
    local f = EnsureFrame()
    f:Show()
    f:Raise()
    -- restyle (fonts may have changed while hidden); lays out and refreshes
    self:RestyleBreakdownWindow()
    if self.HideTooltip then self:HideTooltip() end
    return true
end

function DM:HideBreakdownWindow()
    if BW.frame then BW.frame:Hide() end
end

function DM:ResetBreakdownWindow()
    local d = DB()
    d.pos, d.width, d.height = nil, 620, 400
    if BW.frame then
        BW.frame:SetSize(d.width, d.height)
        ApplyPosition(BW.frame)
        self:LayoutBreakdownWindow()
        self:RefreshBreakdownWindow()
    end
end

function DM:RestyleBreakdownWindow()
    local f = BW.frame
    if not (f and f:IsShown()) then return end
    for _, b in ipairs({ f.prev, f.next, f.close, f.report }) do b.Paint(false) end
    DM:ApplyFont(f.det.title, nil, FontSize() + 1)
    DM:ApplyFont(f.det.sub, nil, max(9, FontSize() - 2))
    DM:ApplyFont(f.det.tHead, nil, max(9, FontSize() - 1))
    DM:ApplyFont(f.det.note, nil, max(8, FontSize() - 3))
    f.det.note:SetHeight(max(8, FontSize() - 3) * 3 + 6)
    for _, l in ipairs(f.det.lines) do DM:ApplyFont(l.l, nil, FontSize()); DM:ApplyFont(l.v, nil, FontSize()) end
    for _, l in ipairs(f.det.targets) do DM:ApplyFont(l.l, nil, FontSize()); DM:ApplyFont(l.v, nil, FontSize()) end
    self:LayoutBreakdownWindow()
    self:RefreshBreakdownWindow()
end

-------------------------------------------------------------------------------
-- Player list (left, collapsible). Engine order of the shown meter (the tab's
-- meter; Overview / Targets: the meter the window was opened from). Names
-- and amounts may be secret: they only reach SetText / SetFormattedText.
-- Rows are pooled; the list is only painted while it is shown.
-------------------------------------------------------------------------------
-- "auto" (default): shown when the window is wide enough
function DM:BreakdownPlayerListShown(width)
    local pref = DB().playerList or "auto"
    if pref == "on" then return true end
    if pref == "off" then return false end
    return (width or DM.Num(BW.frame and BW.frame:GetWidth(), DB().width or 620)) >= 700
end

function DM:SetBreakdownPlayerList(on)
    DB().playerList = on and "on" or "off"
    self:LayoutBreakdownWindow()
    self:RefreshBreakdownWindow()
    GUI:NotifySettingsChanged()
end

function DM:ScrollBreakdownPlayers(d)
    BW.plScroll = max(0, (BW.plScroll or 0) - d * 2)
    self:RefreshBreakdownWindow()
end

local function NewPlayerRow(pl)
    local r = CreateFrame("Button", nil, pl)
    r:RegisterForClicks("LeftButtonUp")
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetTexture(GUI.Media.tex.white)
    r.bg:SetAllPoints()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.name = Text(r)
    r.value = Text(r, nil, "RIGHT")
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetTexture(GUI.Media.tex.white)
    r.hl:SetAllPoints()
    r.hl:SetVertexColor(1, 1, 1, 0.06)
    r:SetScript("OnClick", function(self) if self.cand then Select(self.cand) end end)
    r:SetScript("OnMouseWheel", function(_, d) DM:ScrollBreakdownPlayers(d) end)
    return r
end

function DM:PaintBreakdownPlayers(f, st, fs)
    local pl = f.plist
    local meter = (SUPPORTED[st.meter] and st.meter) or st.baseMeter or MT.DamageDone
    local session = self:GetSession({ meter = meter, session = st.session, sessionID = st.sessionID })
    local list = session and session.combatSources
    if type(list) ~= "table" then list = {} end
    local info = TYPE_INFO[meter] or {}
    local rowH = fs + 8
    local top = fs + 12
    local ph = DM.Num(pl:GetHeight(), 0)
    if ph <= 1 then ph = DM.Num(f:GetHeight(), DB().height or 400) - (HEAD_H + TABS_H + SUM_H + 30) end
    local fit = max(1, floor((ph - top - 4) / rowH))
    BW.plScroll = min(BW.plScroll or 0, max(0, #list - fit))
    local style = (GUI.isForever or self:DB().bars.iconStyle == "class") and "class" or "spec"
    local ar, ag, ab = Accent()
    local pr, pg, pb = T:Color("panelLight")
    for k = 1, fit do
        local src = list[BW.plScroll + k]
        local r = pl.rows[k]
        if src then
            if not r then r = NewPlayerRow(pl); pl.rows[k] = r end
            r:SetHeight(rowH - 1)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", pl, "TOPLEFT", 3, -(top + (k - 1) * rowH))
            r:SetPoint("TOPRIGHT", pl, "TOPRIGHT", -3, -(top + (k - 1) * rowH))
            r.icon:ClearAllPoints()
            r.icon:SetPoint("LEFT", 2, 0)
            r.icon:SetSize(rowH - 4, rowH - 4)
            DM.SetSourceIcon(r.icon, src, style, 0.07)
            DM:ApplyFont(r.name, nil, max(9, fs - 1))
            DM:ApplyFont(r.value, nil, max(9, fs - 1))
            r.value:ClearAllPoints()
            r.value:SetPoint("RIGHT", -4, 0)
            r.name:ClearAllPoints()
            r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
            r.name:SetPoint("RIGHT", r.value, "LEFT", -4, 0)
            r.name:SetText(self:SourceName(src))
            local cr, cg, cb = ClassRGB(PlainString(src.classFilename))
            r.name:SetTextColor(cr, cg, cb, 1)
            local v = src.totalAmount
            if info.perSec then v = src.amountPerSecond end
            r.value:SetFormattedText("%s", self:Abbrev(v))
            r.value:SetTextColor(0.8, 0.82, 0.86, 1)
            local guid = self:ResolveGUID(src)
            local isPlayer = src.isLocalPlayer == true
            local cur = (st.isPlayer and isPlayer) or (not st.isPlayer and guid ~= nil and guid == st.guid)
            r.bg:SetVertexColor(cur and ar or pr, cur and ag or pg, cur and ab or pb, cur and 0.25 or 0.0)
            -- rows without a readable identity (secret, not in the group) can't be opened
            local c = r.cand or {}
            if guid or isPlayer then
                c.src, c.guid, c.isPlayer, c.rank = src, guid, isPlayer, BW.plScroll + k
                r.cand = c
                r:SetAlpha(1)
            else
                r.cand = nil
                r:SetAlpha(0.45)
            end
            r:Show()
        elseif r then
            r:Hide()
            r.cand = nil
        end
    end
    for k = fit + 1, #pl.rows do pl.rows[k]:Hide(); pl.rows[k].cand = nil end
end

-------------------------------------------------------------------------------
-- Overview: summary line + a grid of blocks (two columns from 620 px window
-- width). Blocks without data are left out; rows per block follow the
-- height. Only built while the page is shown; frames are pooled per block.
-- In combat values stay secret (engine order, no shares, no targets /
-- potions); they only reach SetFormattedText and status bars.
-------------------------------------------------------------------------------
local OV_KEYS = { "damage", "targets", "healing", "taken", "kicks", "death", "potions" }
local OV_GAP, OV_MAX = 8, 10

-- open a tab from the overview (optionally with a spell / entry selected)
function DM:BreakdownGo(tab, spell, index)
    local st = BW.state
    if not st or not tab then return end
    st.meter = tab
    DB().lastTab = tab
    BW.selectedSpell = spell
    BW.selectedIndex = index or 1
    BW.scroll = 0
    BW.reveal = (spell ~= nil) or (index ~= nil and index > 1)
    self:RefreshBreakdownWindow()
end

-- the first shown meter window (death recap / potions open there)
local function MeterWindow()
    for _, w in pairs(DM.windows) do
        if w.active and w.IsDisplayed and w:IsDisplayed() then return w end
    end
    GUI:Print(GUI:Tr("Show a damage meter window to open this."))
    return nil
end

-- a death of the overview: the Death tab, newest death of the player
local function OpenDeath(src)
    BW.deathIndex = nil
    DM:BreakdownGo(DEATH)
end

local function NewOvRow(block)
    local r = CreateFrame("Button", nil, block)
    r:RegisterForClicks("LeftButtonUp")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.bar = CreateFrame("StatusBar", nil, r)
    r.bar:EnableMouse(false)
    r.track = r:CreateTexture(nil, "BACKGROUND")
    r.track:SetTexture(GUI.Media.tex.white)
    r.track:SetVertexColor(0, 0, 0, 0.25)
    local tf = CreateFrame("Frame", nil, r)
    tf:SetAllPoints()
    tf:SetFrameLevel(r.bar:GetFrameLevel() + 2)
    tf:EnableMouse(false)
    r.label = Text(tf)
    r.value = Text(tf, nil, "RIGHT")
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetTexture(GUI.Media.tex.white)
    r.hl:SetAllPoints()
    r.hl:SetVertexColor(1, 1, 1, 0.06)
    r:SetScript("OnClick", function(self)
        local b = self.block
        if self.goRecap or (b and b.key == "death") then
            OpenDeath(b and b.deathSrc)
        elseif self.goTab then
            DM:BreakdownGo(self.goTab, self.goSpell, self.goIndex)
        elseif b and b.tab then
            DM:BreakdownGo(b.tab)
        end
    end)
    r:SetScript("OnEnter", function(self)
        local id = DM:DB().breakdown.spellTooltips and self.goSpell or nil
        local info = self.info
        if not (id or info) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if id then pcall(GameTooltip.SetSpellByID, GameTooltip, id) end
        if info then
            if id then GameTooltip:AddLine(" ") end
            for _, l in ipairs(info) do GameTooltip:AddDoubleLine(l[1], l[2], 0.7, 0.72, 0.76, 1, 1, 1) end
        end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", GameTooltip_Hide)
    return r
end

local function EnsureBlock(f, key)
    local b = f.ov.blocks[key]
    if b then return b end
    b = CreateFrame("Frame", nil, f.ov)
    GUI:CreateBackdrop(b)
    b.key = key
    b.head = CreateFrame("Button", nil, b)
    b.head:RegisterForClicks("LeftButtonUp")
    b.head:SetPoint("TOPLEFT", 1, -1)
    b.head:SetPoint("TOPRIGHT", -1, -1)
    b.head.bg = b.head:CreateTexture(nil, "BACKGROUND")
    b.head.bg:SetTexture(GUI.Media.tex.white)
    b.head.bg:SetAllPoints()
    b.title = Text(b.head)
    b.title:SetPoint("LEFT", 7, 0)
    b.more = b.head:CreateTexture(nil, "ARTWORK")
    b.more:SetTexture(DM:Icon("back"))
    b.more:SetTexCoord(1, 0, 0, 1)
    b.more:SetSize(9, 9)
    b.more:SetPoint("RIGHT", -6, 0)
    b.sum = Text(b.head, nil, "RIGHT")
    b.sum:SetPoint("RIGHT", b.more, "LEFT", -5, 0)
    b.title:SetPoint("RIGHT", b.sum, "LEFT", -6, 0)
    b.head:SetScript("OnClick", function()
        if b.key == "death" then
            OpenDeath(b.deathSrc)
        elseif b.key == "potions" then
            DM:BreakdownGo(POTIONS)
        elseif b.tab then
            DM:BreakdownGo(b.tab)
        end
    end)
    b.head:SetScript("OnEnter", function(self) self.bg:SetVertexColor(1, 1, 1, 0.08) end)
    b.head:SetScript("OnLeave", function() DM:PaintBreakdownBlockHead(b) end)
    b.line = Text(b)                  -- extra text line (death: killed by; notes)
    b.line:SetWordWrap(false)
    b.rows = {}
    f.ov.blocks[key] = b
    return b
end

function DM:PaintBreakdownBlockHead(b)
    local tr, tg, tb = T:Color("panelLight")
    b.head.bg:SetVertexColor(tr, tg, tb, 0.55)
end

-- spells of the shown player for a meter as overview rows (engine order
-- while secret; sorted with shares when plain)
local function SpellRows(self, st, meter, color)
    local data = self:GetSource({ meter = meter, session = st.session, sessionID = st.sessionID }, st.guid, st.cid, meter)
    local spells = data and data.combatSpells
    if type(spells) ~= "table" or #spells == 0 then return nil end
    local plain, sum = true, 0
    for _, s in ipairs(spells) do
        if issecretvalue(s.totalAmount) then plain = false break end
        sum = sum + (tonumber(s.totalAmount) or 0)
    end
    local view = spells
    if plain then
        view = {}
        for i, s in ipairs(spells) do view[i] = s end
        table.sort(view, function(a, b) return (tonumber(a.totalAmount) or 0) > (tonumber(b.totalAmount) or 0) end)
    end
    local maxV
    if plain then
        maxV = tonumber(view[1].totalAmount) or 1
    else
        maxV = data.maxAmount
        if not issecretvalue(maxV) and (type(maxV) ~= "number" or maxV <= 0) then maxV = BarValue(spells[1].totalAmount) end
    end
    local info = TYPE_INFO[meter] or {}
    local out = {}
    for i = 1, min(OV_MAX, #view) do
        local s = view[i]
        local v = s.totalAmount
        local e = { icon = DM.SpellIcon(s.spellID), label = SpellLabel(s), max = maxV, val = BarValue(v), color = color,
                    goTab = meter, goSpell = Plain(s.spellID) }
        local amount = self:Abbrev(v)
        if info.count then
            if issecretvalue(v) then amount = v else amount = tostring(tonumber(v) or 0) end
        end
        if plain and sum > 0 then
            e.value = { "%s  |cff9ea2aa%.0f%%|r", amount, (tonumber(v) or 0) / sum * 100 }
        else
            e.value = { "%s", amount }
        end
        out[#out + 1] = e
    end
    return out
end

local function EntryOf(self, st, meter)
    local session = self:GetSession({ meter = meter, session = st.session, sessionID = st.sessionID })
    return FindEntry(session and session.combatSources, st), session
end

-- deaths of the shown player in the view: newest death source + count
local function DeathOf(self, st)
    local session = self:GetSession({ meter = MT.Deaths, session = st.session, sessionID = st.sessionID })
    local list = session and session.combatSources
    if type(list) ~= "table" then return nil, 0 end
    local newest, n = nil, 0
    for _, src in ipairs(list) do
        local rid = src.deathRecapID
        if not issecretvalue(rid) and type(rid) == "number" and rid > 0 and not self:IsFeigned(src) then
            local mine
            if st.isPlayer then mine = src.isLocalPlayer == true
            else local g = self:ResolveGUID(src); mine = g ~= nil and g == st.guid end
            if mine then
                n = n + 1
                newest = newest or src            -- the engine lists the newest death first
            end
        end
    end
    return newest, n
end

-- collects the blocks: { key, title, tab, sum = {fmt, ...}, rows, line, msg }
local function CollectBlocks(self, st)
    local blocks = {}
    local r, g, b = ClassRGB(st.class)
    local cc = { r, g, b }
    local inCombat = InCombatLockdown()
    -- damage
    local rows = SpellRows(self, st, MT.DamageDone, cc)
    if rows then
        local e = EntryOf(self, st, MT.DamageDone)
        blocks[#blocks + 1] = { key = "damage", title = "Damage", tab = MT.DamageDone, rows = rows,
            sum = e and { "%s", self:Abbrev(e.totalAmount) } }
    end
    -- targets (out of combat)
    if inCombat then
        if rows then blocks[#blocks + 1] = { key = "targets", title = "Targets", tab = TARGETS, rows = {}, msg = "Targets are listed after combat." } end
    else
        local data = self:PlayerTargets(st)
        local list = data and data.list
        if type(list) == "table" and #list > 0 then
            local trows = {}
            local top = list[1].amount > 0 and list[1].amount or 1
            local total = data.total or 0
            for i = 1, min(OV_MAX, #list) do
                local t = list[i]
                local label = (t.count or 1) > 1 and { "%s  |cff9ea2aax%d|r", t.nameValue, t.count } or { "%s", t.nameValue }
                trows[i] = { icon = t.boss and SKULL or nil, iconPlain = true, label = label, max = top, val = t.amount,
                             color = { 0.87, 0.19, 0.19 }, goTab = TARGETS, goIndex = i,
                             value = total > 0 and { "%s  |cff9ea2aa%.0f%%|r", self:Abbrev(t.amount), t.amount / total * 100 }
                                     or { "%s", self:Abbrev(t.amount) } }
            end
            blocks[#blocks + 1] = { key = "targets", title = "Targets", tab = TARGETS, rows = trows,
                sum = { "%d", #list } }
        end
    end
    -- healing
    rows = SpellRows(self, st, MT.HealingDone, { 0.3, 0.75, 0.4 })
    if rows then
        local e = EntryOf(self, st, MT.HealingDone)
        blocks[#blocks + 1] = { key = "healing", title = "Healing", tab = MT.HealingDone, rows = rows,
            sum = e and { "%s", self:Abbrev(e.totalAmount) } }
    end
    -- damage taken (+ avoidable total)
    rows = SpellRows(self, st, MT.DamageTaken, { 0.55, 0.35, 0.85 })
    if rows then
        local av = EntryOf(self, st, MT.AvoidableDamageTaken)
        local e = EntryOf(self, st, MT.DamageTaken)
        local sum
        local taken = ""
        if e then taken = self:Abbrev(e.totalAmount) end
        if av then
            sum = { "%s  |cffffd040%s %s|r", taken, GUI:Tr("Avoidable"), self:Abbrev(av.totalAmount) }
        elseif e then
            sum = { "%s", taken }
        end
        blocks[#blocks + 1] = { key = "taken", title = "Damage Taken", tab = MT.DamageTaken, rows = rows, sum = sum }
    end
    -- interrupts / dispels
    local ki, di = EntryOf(self, st, MT.Interrupts), EntryOf(self, st, MT.Dispels)
    if ki or di then
        local krows = {}
        local ir = ki and SpellRows(self, st, MT.Interrupts, { 0.3, 0.6, 1 }) or {}
        local dr = di and SpellRows(self, st, MT.Dispels, { 0.2, 0.85, 0.8 }) or {}
        local i, j = 1, 1
        while (ir[i] or dr[j]) and #krows < OV_MAX do        -- alternate, so both show up
            if ir[i] then krows[#krows + 1] = ir[i]; i = i + 1 end
            if dr[j] and #krows < OV_MAX then krows[#krows + 1] = dr[j]; j = j + 1 end
        end
        local kn, dn2 = "0", "0"
        if ki then kn = ki.totalAmount end
        if di then dn2 = di.totalAmount end
        blocks[#blocks + 1] = { key = "kicks", title = "Interrupts · Dispels", tab = ki and MT.Interrupts or MT.Dispels, rows = krows,
            sum = { "%s · %s", kn, dn2 } }
    end
    -- death (newest death in the view; rows = the last hits)
    local dsrc, dn = DeathOf(self, st)
    if dsrc and self.RecapEntries then
        local rid = Plain(dsrc.deathRecapID)
        local drows = {}
        for _, e in ipairs(self:RecapEntries(rid, OV_MAX)) do
            e.goRecap = true
            drows[#drows + 1] = e
        end
        blocks[#blocks + 1] = { key = "death", title = "Death", rows = drows, deathSrc = dsrc, recapID = rid,
            sum = dn > 1 and { "x%d", dn } or nil, reverse = true,
            msg = #drows == 0 and (self.NoRecapText and self:NoRecapText()) or nil }
    end
    -- potions & healthstones (out of combat)
    if not inCombat and self.PotionData then
        local data = self:PotionData(st)
        local me = st.isPlayer and Plain(UnitGUID("player")) or st.guid
        if data and me then
            for _, p in ipairs(data) do
                if p.guid == me then
                    local icons = ""
                    for k, id in ipairs(p.spells) do
                        if k > 4 then break end
                        local tex = DM.SpellIcon(id)
                        if not issecretvalue(tex) and tex then icons = icons .. ("|T%s:0|t "):format(tostring(tex)) end
                    end
                    local used = p.amount > 0
                    blocks[#blocks + 1] = { key = "potions", title = "Potions & Healthstones", rows = {},
                        line = used and { "%s%s  %s", icons, GUI:Tr("Used:"), self:Abbrev(p.amount) } or { "%s", GUI:Tr("Not used") },
                        lineColor = used and { 0.4, 0.9, 0.5 } or { 0.9, 0.55, 0.4 } }
                    break
                end
            end
        end
    end
    return blocks
end

local function PaintOvRow(self, r, e, w, h, fs, barTex)
    r:SetHeight(h - 1)
    r.icon:ClearAllPoints()
    r.icon:SetPoint("LEFT", 0, 0)
    r.icon:SetSize(h - 2, h - 2)
    if issecretvalue(e.icon) or e.icon then
        r.icon:SetTexture(e.icon)
        if e.iconPlain then r.icon:SetTexCoord(0, 1, 0, 1) else r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
        r.icon:Show()
    else
        r.icon:SetTexture(nil)
    end
    r.bar:ClearAllPoints()
    r.bar:SetPoint("TOPLEFT", h, 0)
    r.bar:SetPoint("BOTTOMRIGHT")
    r.bar:SetStatusBarTexture(barTex)
    r.track:ClearAllPoints()
    r.track:SetAllPoints(r.bar)
    local c = e.color or { 0.5, 0.5, 0.5 }
    r.bar:SetStatusBarColor(c[1], c[2], c[3], 0.55)
    local m, v = e.max, e.val
    if not issecretvalue(m) and m == nil then m = 1 end
    if not issecretvalue(v) and v == nil then v = 0 end
    if GUI.is122 then
        -- 12.2: untagged secret amounts / recap health: fixed fill (DM.SetBar122)
        DM.SetBar122(r.bar, v, m, e.secretFill)
    else
        r.bar:SetMinMaxValues(0, m)
        r.bar:SetValue(v)
    end
    DM:ApplyFont(r.label, nil, max(9, fs - 1))
    DM:ApplyFont(r.value, nil, max(9, fs - 1))
    r.value:ClearAllPoints()
    r.value:SetPoint("RIGHT", r.bar, "RIGHT", -3, 0)
    r.label:ClearAllPoints()
    r.label:SetPoint("LEFT", r.bar, "LEFT", 3, 0)
    r.label:SetPoint("RIGHT", r.value, "LEFT", -6, 0)
    local l, val = e.label, e.value
    if l then r.label:SetFormattedText(l[1], l[2], l[3], l[4], l[5]) else r.label:SetText("") end
    if val then r.value:SetFormattedText(val[1], val[2], val[3], val[4], val[5]) else r.value:SetText("") end
    r.goTab, r.goSpell, r.goIndex, r.goRecap, r.info = e.goTab, e.goSpell, e.goIndex, e.goRecap, e.info
    r:Show()
end

function DM:PaintBreakdownOverview(f, st, session, list, entry, rank, fs)
    -- summary: damage, DPS, healing, HPS, rank, duration
    DM:ApplyFont(f.summary, nil, fs)
    local heal = EntryOf(self, st, MT.HealingDone)
    local parts, args = {}, {}
    local function Part(label, v)
        parts[#parts + 1] = "|cff9ea2aa" .. GUI:Tr(label) .. "|r %s"
        args[#args + 1] = v
    end
    if entry then Part("Damage", self:Abbrev(entry.totalAmount)); Part("DPS", self:Abbrev(entry.amountPerSecond)) end
    if heal then Part("Healing", self:Abbrev(heal.totalAmount)); Part("HPS", self:Abbrev(heal.amountPerSecond)) end
    if rank and type(list) == "table" then Part("Rank", ("#%d / %d"):format(rank, #list)) end
    local _, dur = SessionLabel(st)
    local pdur = tonumber(Plain(dur))
    if pdur and pdur > 0 then Part("Duration", self:FormatTime(pdur)) end
    f.summary:SetFormattedText(table.concat(parts, "     "), args[1], args[2], args[3], args[4], args[5], args[6])

    -- blocks
    local blocks = CollectBlocks(self, st)
    local used = {}
    local ov = f.ov
    local width = DM.Num(ov:GetWidth(), 0)
    local height = DM.Num(ov:GetHeight(), 0)
    if width <= 1 then width = DM.Num(f:GetWidth(), DB().width or 620) - (f.plist:IsShown() and (PLIST_W + 24) or 30) end
    if height <= 1 then height = DM.Num(f:GetHeight(), DB().height or 400) - (HEAD_H + TABS_H + SUM_H + 30) end
    local cols = DM.Num(f:GetWidth(), 620) >= 620 and 2 or 1
    local colW = floor((width - (cols - 1) * OV_GAP) / cols)
    local rowH = fs + 7
    local headH = fs + 8
    local gridRows = math.ceil(#blocks / cols)
    local per = gridRows > 0 and floor((height - (gridRows - 1) * OV_GAP) / gridRows) or height
    local n = max(1, min(OV_MAX, floor((per - headH - 8) / rowH)))
    local barTex = self:Statusbar(self:DB().breakdown.texture)
    local y, x, rowMax = 0, 0, 0
    for i, data in ipairs(blocks) do
        local b = EnsureBlock(f, data.key)
        used[data.key] = true
        b.tab, b.deathSrc = data.tab, data.deathSrc
        -- head
        b.head:SetHeight(headH)
        DM:ApplyFont(b.title, nil, fs)
        DM:ApplyFont(b.sum, nil, max(9, fs - 1))
        b.title:SetText(GUI:Tr(data.title))
        b.title:SetTextColor(Accent())
        local s = data.sum
        if s then b.sum:SetFormattedText(s[1], s[2], s[3], s[4]) else b.sum:SetText("") end
        b.sum:SetTextColor(0.85, 0.87, 0.9, 1)
        b.more:SetVertexColor(1, 1, 1, 0.5)
        self:PaintBreakdownBlockHead(b)
        local pr, pg, pb = T:Color("panel")
        GUI:SetBackdropColor(b, pr, pg, pb, 0.7)
        GUI:SetBorderColor(b, T:Color("border"))
        -- extra line (death: killed by / potions / notes)
        local by = -(headH + 4)
        local lineShown = false
        DM:ApplyFont(b.line, nil, max(9, fs - 1))
        b.line:ClearAllPoints()
        b.line:SetPoint("TOPLEFT", b, "TOPLEFT", 7, by)
        b.line:SetPoint("TOPRIGHT", b, "TOPRIGHT", -7, by)
        b.line:SetTextColor(0.6, 0.62, 0.66, 1)
        if data.key == "death" and data.recapID and self.KilledByText and self:KilledByText(b.line, data.recapID) then
            b.line:SetTextColor(1, 0.82, 0.3, 1)
            lineShown = true
        elseif data.line then
            local l = data.line
            b.line:SetFormattedText(l[1], l[2], l[3], l[4])
            local c = data.lineColor
            if c then b.line:SetTextColor(c[1], c[2], c[3], 1) end
            lineShown = true
        elseif data.msg then
            b.line:SetText(GUI:Tr(data.msg))
            lineShown = true
        end
        b.line:SetShown(lineShown)
        if lineShown then by = by - (fs + 4) end
        -- rows (death: the last hits up to the killing blow)
        local rows = data.rows
        local count = min(n - (lineShown and 1 or 0), #rows)
        if data.key ~= "death" and count < 1 and #rows > 0 then count = 1 end
        local first = 1
        if data.reverse and #rows > count then first = #rows - count + 1 end
        local k = 0
        for idx = first, first + count - 1 do
            local e = rows[idx]
            if not e then break end
            k = k + 1
            local r = b.rows[k]
            if not r then r = NewOvRow(b); b.rows[k] = r end
            r.block = b
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", b, "TOPLEFT", 5, by)
            r:SetPoint("TOPRIGHT", b, "TOPRIGHT", -5, by)
            PaintOvRow(self, r, e, colW, rowH, fs, barTex)
            by = by - rowH
        end
        for j = k + 1, #b.rows do b.rows[j]:Hide() end
        local bh = -by + 5
        -- grid placement
        local col = (i - 1) % cols
        if col == 0 and i > 1 then y = y - rowMax - OV_GAP; rowMax = 0 end
        x = col * (colW + OV_GAP)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", ov, "TOPLEFT", x, y)
        b:SetSize(colW, bh)
        rowMax = max(rowMax, bh)
        b:Show()
    end
    for _, key in ipairs(OV_KEYS) do
        local b = ov.blocks[key]
        if b and not used[key] then b:Hide() end
    end
    if not ov.empty then
        ov.empty = Text(ov, fs, "CENTER")
        ov.empty:SetPoint("CENTER")
        ov.empty:SetTextColor(0.6, 0.62, 0.66)
    end
    if #blocks == 0 then
        DM:ApplyFont(ov.empty, nil, fs)
        ov.empty:SetText(GUI:Tr(InCombatLockdown() and "Details are secret during combat." or "No data for this player in this view."))
        ov.empty:Show()
    else
        ov.empty:Hide()
    end
end

-------------------------------------------------------------------------------
-- Death tab: the recap of the shown player's deaths in the view (shared
-- view and tools from Recap.lua; newest death first shown, paging over all
-- deaths of this player). Repainted through RefreshBreakdownWindow only.
-------------------------------------------------------------------------------
function DM:StepBreakdownDeath(dir)
    local list = BW.playerDeaths or {}
    local n = #list
    if n == 0 then return end
    local i = (BW.deathIndex or n) + dir
    if i < 1 then i = n elseif i > n then i = 1 end
    BW.deathIndex = i
    if BW.frame and BW.frame.dt.view then BW.frame.dt.view.scroll = 0 end
    if DM.Menu then DM.Menu:Close() end
    self:RefreshBreakdownWindow()
end

function DM:PaintBreakdownDeath(f, st, fs)
    local dt = f.dt
    if not dt.view then
        if not self.NewRecapView then return end
        dt.view = self:NewRecapView(dt)
        dt.tools = self:NewRecapTools(dt, function()
            local s = BW.deathSrc
            return s and { recapID = Plain(s.deathRecapID), src = s } or nil
        end, function(dir) DM:StepBreakdownDeath(dir) end)
        dt.tools.copy:SetPoint("TOPRIGHT", dt, "TOPRIGHT", -2, -2)
        dt.view.frame:SetPoint("TOPLEFT", dt, "TOPLEFT", 0, -24)
        dt.view.frame:SetPoint("BOTTOMRIGHT", dt, "BOTTOMRIGHT", 0, 0)
        dt.view.onScroll = function() DM:RefreshBreakdownWindow() end
    end
    local list = BW.playerDeaths or {}
    local n = #list
    -- another player / segment: start at the newest death again
    local key = table.concat({ tostring(st.guid), tostring(st.isPlayer), tostring(st.session), tostring(st.sessionID) }, ":")
    if BW.deathKey ~= key then
        BW.deathKey, BW.deathIndex = key, nil
        dt.view.scroll = 0
    end
    DM:ApplyFont(f.summary, nil, fs)
    f.summary:SetFormattedText("|cff9ea2aa%s|r %d", GUI:Tr("Deaths"), n)
    local w = DM.Num(dt:GetWidth(), 0)
    if w <= 1 then w = DM.Num(f:GetWidth(), DB().width or 620) - (f.plist:IsShown() and (PLIST_W + 24) or 30) end
    if dt.view.fs ~= fs or dt.view.width ~= w then dt.view:Layout(fs, w) end
    if n == 0 then
        BW.deathSrc = nil
        dt.tools:Update(nil, 0, fs, false)
        dt.view:Clear(GUI:Tr("No death in this segment."))
        return
    end
    local i = BW.deathIndex
    if not i or i > n then i = n end
    BW.deathIndex = i
    local src = list[i]
    BW.deathSrc = src
    dt.tools:Update(i, n, fs, true)
    dt.view:Paint(Plain(src.deathRecapID), src, st)
end

-------------------------------------------------------------------------------
-- Potions tab: every player of the view with the potions / healthstones
-- they healed with (DM:PotionData; after combat only - spell IDs and amounts
-- are secret in combat). The shown player is highlighted, a click selects
-- a player (like the player list). Rows are pooled.
-------------------------------------------------------------------------------
local function NewPotionRow(pt)
    local r = CreateFrame("Button", nil, pt)
    r:RegisterForClicks("LeftButtonUp")
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetTexture(GUI.Media.tex.white)
    r.bg:SetAllPoints()
    r.sel = r:CreateTexture(nil, "OVERLAY")
    r.sel:SetTexture(GUI.Media.tex.white)
    r.sel:SetPoint("TOPLEFT")
    r.sel:SetPoint("BOTTOMLEFT")
    r.sel:SetWidth(2)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.name = Text(r)
    r.items = Text(r)
    r.value = Text(r, nil, "RIGHT")
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetTexture(GUI.Media.tex.white)
    r.hl:SetAllPoints()
    r.hl:SetVertexColor(1, 1, 1, 0.06)
    r:SetScript("OnClick", function(self) if self.cand then Select(self.cand) end end)
    r:SetScript("OnMouseWheel", function(_, d)
        BW.ptScroll = max(0, (BW.ptScroll or 0) - d * 2)
        DM:RefreshBreakdownWindow()
    end)
    return r
end

function DM:PaintBreakdownPotions(f, st, fs)
    local pt = f.pt
    DM:ApplyFont(f.summary, nil, fs)
    if not pt.empty then
        pt.empty = Text(pt, fs, "CENTER")
        pt.empty:SetPoint("CENTER")
        pt.empty:SetTextColor(0.6, 0.62, 0.66)
    end
    DM:ApplyFont(pt.empty, nil, fs)
    local data = not InCombatLockdown() and self.PotionData and self:PotionData(st) or nil
    if not data or #data == 0 then
        for _, r in ipairs(pt.rows) do r:Hide(); r.cand = nil end
        f.summary:SetText("")
        pt.empty:SetText(GUI:Tr(InCombatLockdown() and "Shown after combat." or "No players in this view."))
        pt.empty:Show()
        return
    end
    pt.empty:Hide()
    local used = 0
    for _, p in ipairs(data) do if p.amount > 0 then used = used + 1 end end
    f.summary:SetFormattedText("|cff9ea2aa%s|r %d / %d %s", GUI:Tr("Used:"), used, #data, GUI:Tr("players"))
    local rowH = fs + 10
    local ph = DM.Num(pt:GetHeight(), 0)
    if ph <= 1 then ph = DM.Num(f:GetHeight(), DB().height or 400) - (HEAD_H + TABS_H + SUM_H + 30) end
    local fit = max(1, floor(ph / rowH))
    BW.ptScroll = min(BW.ptScroll or 0, max(0, #data - fit))
    local style = (GUI.isForever or self:DB().bars.iconStyle == "class") and "class" or "spec"
    local ar, ag, ab = Accent()
    local pr, pg, pb = T:Color("panelLight")
    local me = st.isPlayer and Plain(UnitGUID("player")) or st.guid
    local k = 0
    for i = BW.ptScroll + 1, min(#data, BW.ptScroll + fit) do
        local p = data[i]
        k = k + 1
        local r = pt.rows[k]
        if not r then r = NewPotionRow(pt); pt.rows[k] = r end
        r:SetHeight(rowH - 1)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", pt, "TOPLEFT", 0, -(k - 1) * rowH)
        r:SetPoint("TOPRIGHT", pt, "TOPRIGHT", 0, -(k - 1) * rowH)
        local cur = me ~= nil and p.guid == me
        r.bg:SetVertexColor(pr, pg, pb, cur and 0.9 or (k % 2 == 0 and 0.35 or 0.2))
        r.sel:SetVertexColor(ar, ag, ab, 1)
        r.sel:SetShown(cur)
        r.icon:ClearAllPoints()
        r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetSize(rowH - 4, rowH - 4)
        DM.SetSourceIcon(r.icon, p.src, style, 0.07)
        for _, t in ipairs({ r.name, r.items, r.value }) do DM:ApplyFont(t, nil, fs) end
        r.value:ClearAllPoints()
        r.value:SetPoint("RIGHT", -8, 0)
        r.value:SetWidth(fs * 8)
        r.name:ClearAllPoints()
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.name:SetWidth(max(80, floor(DM.Num(pt:GetWidth(), 400) * 0.4)))
        r.items:ClearAllPoints()
        r.items:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
        r.items:SetPoint("RIGHT", r.value, "LEFT", -6, 0)
        r.name:SetFormattedText("%s", p.nameValue)
        local cr, cg, cb = ClassRGB(p.class)
        r.name:SetTextColor(cr, cg, cb, 1)
        local icons = ""
        for n, id in ipairs(p.spells) do
            if n > 6 then break end
            local tex = DM.SpellIcon(id)
            if not issecretvalue(tex) and tex then icons = icons .. ("|T%s:0|t "):format(tostring(tex)) end
        end
        r.items:SetText(icons)
        if p.amount > 0 then
            r.value:SetText(self:Abbrev(p.amount))
            r.value:SetTextColor(0.45, 0.9, 0.5, 1)
        else
            r.value:SetText(GUI:Tr("Not used"))
            r.value:SetTextColor(0.95, 0.6, 0.4, 1)
        end
        -- click: select the player (like the player list)
        local c = r.cand or {}
        c.src, c.guid, c.isPlayer, c.rank = p.src, p.guid, p.src.isLocalPlayer == true, i
        r.cand = c
        r:Show()
    end
    for j = k + 1, #pt.rows do pt.rows[j]:Hide(); pt.rows[j].cand = nil end
end