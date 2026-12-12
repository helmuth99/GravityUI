-------------------------------------------------------------------------------
-- GravityUI - Forever: Threat
-- Your threat on your target as a small bar: fill = threat in percent of
-- what pulls aggro (100% = you have it), color = threat state, text =
-- target name + percent. Optional list below it with your group's threat on
-- the target (party: everyone, raid: the top N), like a tiny threat meter.
-- Edit Mode element "Threat" (group "Forever").
--
-- Updates are event driven (threat list / situation, target, roster,
-- combat) and throttled; no per-frame OnUpdate.
-- Threat values may come in as secret values: those only travel into
-- StatusBar:SetValue / SetFormattedText (protected); colors and sorting
-- use plain values only (secret -> neutral color, list in group order).
-------------------------------------------------------------------------------
local _, GUI = ...
if not GUI.isForever then return end
local FV = GUI:GetModule("Forever")
if not FV then return end

local T = GUI.Theme
local U = GUI.Utils
local Plain = FV.Plain
local max, min, floor = math.max, math.min, math.floor
local pcall, ipairs, wipe = pcall, ipairs, wipe

local THROTTLE = 0.2
local MAX_ROWS = 10

local TH = FV:RegisterFeature({
    key = "threat",
    label = "Threat",
    order = 10,
    desc = "Your threat on your target as a small bar, optionally with your group's threat as a list.",
    keywords = "threat aggro meter tank omen target bar list group pull",
    defaults = {
        enabled = false,
        width = 180,
        height = 18,
        texture = "",                    -- "" = theme statusbar
        font = "",
        fontSize = 11,
        outline = "global",
        showName = true,                 -- target name on the bar
        tankColors = false,              -- green while you hold aggro
        list = false,                    -- group list below the bar
        rows = 5,
        rowHeight = 14,
        rowSpacing = 1,
        classColors = true,              -- list bars in class colors
        combatOnly = true,
        groupOnly = false,
        alpha = 1,
        bgColor = { 0.03, 0.03, 0.045, 0.75 },
    },
    mover = { key = "FV_Threat", label = "Threat", w = 180, h = 20,
              default = { "CENTER", "CENTER", 0, -240 } },
    available = function()
        if UnitDetailedThreatSituation or UnitThreatSituation then return true end
        return false, "The threat API is not available in this client"
    end,
})

-------------------------------------------------------------------------------
-- Values
-------------------------------------------------------------------------------
-- isTanking, status, percent (any may be secret; status nil = no threat entry)
local function Threat(unit)
    local detailed = UnitDetailedThreatSituation
    if detailed then
        local ok, tanking, status, scaled = pcall(detailed, unit, "target")
        if ok then return tanking, status, scaled end
        return nil
    end
    local simple = UnitThreatSituation
    if simple then
        local ok, status = pcall(simple, unit, "target")
        if ok then return nil, status, nil end
    end
    return nil
end

-- 0 low, 1 higher than the tank (not tanking yet), 2 tanking insecurely, 3 tanking
local DPS_COLORS = {
    [0] = { 0.30, 0.85, 0.35 }, [1] = { 1, 0.85, 0.25 }, [2] = { 1, 0.5, 0.1 }, [3] = { 1, 0.15, 0.15 },
}
local TANK_COLORS = {
    [0] = { 1, 0.15, 0.15 }, [1] = { 1, 0.5, 0.1 }, [2] = { 1, 0.85, 0.25 }, [3] = { 0.30, 0.85, 0.35 },
}
local STATUS_TEXT = { [0] = "Low", [1] = "High", [2] = "Tanking", [3] = "Tanking" }

local function StatusColor(status, tank)
    if Plain(status) and type(status) == "number" then
        local c = (tank and TANK_COLORS or DPS_COLORS)[status]
        if c then return c[1], c[2], c[3] end
    end
    return T:Accent()
end

local RAID_UNITS, PARTY_UNITS = {}, {}
for i = 1, 40 do RAID_UNITS[i] = "raid" .. i end
for i = 1, 4 do PARTY_UNITS[i] = "party" .. i end

local function Flag(v) return Plain(v) and v and true or false end

-------------------------------------------------------------------------------
-- Frames (children of the Edit Mode holder)
-------------------------------------------------------------------------------
local function NewRow(parent)
    local r = {}
    r.bar = CreateFrame("StatusBar", nil, parent)
    r.bar:SetMinMaxValues(0, 100)
    r.bar:SetValue(0)
    r.bg = r.bar:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.left = r.bar:CreateFontString(nil, "OVERLAY")
    r.left:SetJustifyH("LEFT")
    r.left:SetWordWrap(false)
    r.right = r.bar:CreateFontString(nil, "OVERLAY")
    r.right:SetJustifyH("RIGHT")
    r.right:SetWordWrap(false)
    r.right:SetPoint("RIGHT", r.bar, "RIGHT", -3, 0)
    r.left:SetPoint("LEFT", r.bar, "LEFT", 3, 0)
    r.left:SetPoint("RIGHT", r.right, "LEFT", -4, 0)
    return r
end

function TH:Build()
    if self.frame then return end
    local holder = self:Holder()
    local f = CreateFrame("Frame", "GravityUI_ForeverThreat", holder)
    f:SetPoint("TOPLEFT", holder, "TOPLEFT")
    f:EnableMouse(false)
    f:Hide()
    GUI:CreateBackdrop(f)
    self.frame = f
    self.main = NewRow(f)
    self.rows = {}
    self.entries = {}
end

function TH:Row(i)
    local r = self.rows[i]
    if not r then
        r = NewRow(self.frame)
        self.rows[i] = r
    end
    return r
end

local function BarTexture(db)
    if db.texture and db.texture ~= "" then return GUI.Media:Statusbar(db.texture) end
    return T:Statusbar()
end

local function StyleRow(r, db, tex, size, outline)
    r.bar:SetStatusBarTexture(tex)
    T:ApplyFont(r.left, size, outline, nil, db.font)
    T:ApplyFont(r.right, size, outline, nil, db.font)
    r.left:SetTextColor(1, 1, 1)
    r.right:SetTextColor(1, 1, 1)
end

function TH:Layout()
    local db, f = self:DB(), self.frame
    local px = GUI:Pixel(f)
    local w = max(60, tonumber(db.width) or 180)
    local h = max(6, tonumber(db.height) or 18)
    local tex = BarTexture(db)
    local outline = (db.outline and db.outline ~= "global") and db.outline or nil
    local size = db.fontSize or 11
    -- drawing layer: Low unless the element has its own layer in Edit Mode
    local cs, cl = GUI:GetMoverLayer(self.mover.key)
    if FV.pageOpen and not self:InEditMode() then
        -- options page sample: above the options window (HIGH), else it
        -- hides behind it at its default spot
        self.prevStrata = self.prevStrata or f:GetFrameStrata()
        f:SetFrameStrata("DIALOG")
    elseif self.prevStrata then
        f:SetFrameStrata(self.prevStrata)
        self.prevStrata = nil
    end
    if not (cs or cl) and not FV.pageOpen then
        f:SetFrameStrata("LOW")
        f:SetFrameLevel(1)
    end
    local lvl = f:GetFrameLevel()
    local m = self.main
    StyleRow(m, db, tex, size, outline)
    m.bar:SetFrameLevel(lvl + 1)
    m.bar:ClearAllPoints()
    m.bar:SetPoint("TOPLEFT", f, "TOPLEFT", px, -px)
    m.bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -px, -px)
    m.bar:SetHeight(h)
    local total = h + px * 2
    local n = db.list and max(1, min(MAX_ROWS, floor(tonumber(db.rows) or 5))) or 0
    local rh = max(6, tonumber(db.rowHeight) or 14)
    local gap = max(0, tonumber(db.rowSpacing) or 1)
    local rowSize = max(6, size - 1)
    local y = -(px + h)
    for i = 1, n do
        local r = self:Row(i)
        StyleRow(r, db, tex, rowSize, outline)
        r.bar:SetFrameLevel(lvl + 1)
        r.bar:ClearAllPoints()
        r.bar:SetPoint("TOPLEFT", f, "TOPLEFT", px, y - gap)
        r.bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -px, y - gap)
        r.bar:SetHeight(rh)
        y = y - gap - rh
    end
    for i = n + 1, #self.rows do self.rows[i].bar:Hide() end
    self.numRows = n
    if n > 0 then total = -y + px end
    f:SetSize(w, total)
    self:SetHolderSize(w, total)
    local c = db.bgColor or { 0, 0, 0, 0.75 }
    GUI:SetBackdropColor(f, c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 0.75)
    GUI:SetBorderSize(f, 1)
    GUI:SetBorderColor(f, T:Color("border"))
end

-------------------------------------------------------------------------------
-- Painting
-------------------------------------------------------------------------------
local function SetColor(r, cr, cg, cb)
    r.bar:SetStatusBarColor(cr, cg, cb, 1)
    r.bg:SetColorTexture(cr * 0.2, cg * 0.2, cb * 0.2, 0.6)
end

-- percent into bar + text; no percent (simple API): full bar + state text
local function SetPercent(r, pct, status)
    if pct == nil then
        if Plain(status) and STATUS_TEXT[status] then
            r.bar:SetValue(100)
            r.right:SetText(STATUS_TEXT[status])
        else
            r.bar:SetValue(0)
            r.right:SetText("")
        end
        return
    end
    if Plain(pct) then
        r.bar:SetValue(min(100, max(0, pct)))
        r.right:SetFormattedText("%d%%", floor(pct + 0.5))
    else
        pcall(r.bar.SetValue, r.bar, pct)
        if not pcall(r.right.SetFormattedText, r.right, "%.0f%%", pct) then r.right:SetText("") end
    end
end

local function SetName(fs, unit)
    local name = UnitName(unit)
    if name == nil then fs:SetText("") return end
    if not pcall(fs.SetText, fs, name) then fs:SetText("") end
end

function TH:PaintMain(has, tanking, status, pct)
    local db, m = self:DB(), self.main
    m.bar:Show()
    if db.showName then SetName(m.left, "target") else m.left:SetText("") end
    if has then
        SetColor(m, StatusColor(status, db.tankColors))
        SetPercent(m, pct, status)
    else
        SetColor(m, 0.5, 0.5, 0.5)
        m.bar:SetValue(0)
        m.right:SetText("-")
    end
end

-- highest threat first (plain values only; without percent: by state)
local function ByThreat(a, b)
    local pa, pb = a.pct or (a.status or 0) * 25, b.pct or (b.status or 0) * 25
    if pa ~= pb then return pa > pb end
    return (a.status or 0) > (b.status or 0)
end

-- one unit into the entry pool; returns the new count + whether it sorts
local function Add(list, n, sortable, unit)
    if not Flag(UnitExists(unit)) then return n, sortable end
    local tanking, status, pct = Threat(unit)
    if not (issecretvalue and issecretvalue(status)) and status == nil then return n, sortable end
    n = n + 1
    local e = list[n]
    if not e then e = {}; list[n] = e end
    e.unit, e.tanking, e.status, e.pct = unit, tanking, status, pct
    if not (Plain(status) and (pct == nil or Plain(pct))) then sortable = false end
    return n, sortable
end

-- group entries with a threat entry on the target -> self.entries[1..n]
function TH:Collect()
    local list, n, sortable = self.entries, 0, true
    if Flag(IsInRaid()) then
        local num = GetNumGroupMembers()
        num = Plain(num) and min(40, num) or 0
        for i = 1, num do n, sortable = Add(list, n, sortable, RAID_UNITS[i]) end
    else
        n, sortable = Add(list, n, sortable, "player")
        for i = 1, 4 do n, sortable = Add(list, n, sortable, PARTY_UNITS[i]) end
    end
    n, sortable = Add(list, n, sortable, "pet")
    for i = n + 1, #list do list[i].unit = nil end
    if sortable and n > 1 then
        local sorted = self.sorted or {}
        self.sorted = sorted
        wipe(sorted)
        for i = 1, n do sorted[i] = list[i] end
        table.sort(sorted, ByThreat)
        for i = 1, n do list[i] = sorted[i] end
    end
    return n
end

function TH:PaintList(n)
    local db = self:DB()
    local shown = min(n, self.numRows or 0)
    for i = 1, shown do
        local r, e = self:Row(i), self.entries[i]
        local cr, cg, cb
        if db.classColors and e.unit ~= "pet" then
            local _, class = UnitClass(e.unit)
            if Plain(class) and class then cr, cg, cb = U.ClassColor(class) end
        end
        if not cr then cr, cg, cb = StatusColor(e.status, db.tankColors) end
        SetColor(r, cr, cg, cb)
        SetName(r.left, e.unit)
        SetPercent(r, e.pct, e.status)
        r.bar:Show()
    end
    for i = shown + 1, (self.numRows or 0) do
        local r = self.rows[i]
        if r then r.bar:Hide() end
    end
end

local SAMPLE = {
    { "Tank", "WARRIOR", 100, 3 }, { "Mage", "MAGE", 84, 0 }, { "Rogue", "ROGUE", 71, 0 },
    { "Hunter", "HUNTER", 55, 0 }, { "Priest", "PRIEST", 23, 0 },
}

function TH:PaintSample()
    local db, m = self:DB(), self.main
    m.bar:Show()
    m.left:SetText(db.showName and "Target Dummy" or "")
    SetColor(m, StatusColor(1, db.tankColors))
    SetPercent(m, 84)
    for i = 1, (self.numRows or 0) do
        local r, s = self:Row(i), SAMPLE[(i - 1) % #SAMPLE + 1]
        local cr, cg, cb
        if db.classColors then cr, cg, cb = U.ClassColor(s[2]) else cr, cg, cb = StatusColor(s[4], db.tankColors) end
        SetColor(r, cr, cg, cb)
        r.left:SetText(s[1])
        SetPercent(r, max(0, s[3] - (i > #SAMPLE and 10 or 0)))
        r.bar:Show()
    end
end

-------------------------------------------------------------------------------
-- Update (events, throttled)
-------------------------------------------------------------------------------
function TH:Visible(hasData)
    local db = self:DB()
    if db.combatOnly and not (self.inCombat or InCombatLockdown()) then return false end
    if db.groupOnly and not Flag(IsInGroup()) then return false end
    return hasData
end

function TH:Update()
    local f = self.frame
    if not (self.running and f) then return end
    local db = self:DB()
    if self:InEditMode() or FV.pageOpen then
        -- sample: Edit Mode or while the Forever options page is open
        f:SetAlpha(1)
        f:Show()
        self:PaintSample()
        return
    end
    local tanking, status, pct
    local hasTarget = Flag(UnitExists("target"))
    if hasTarget then tanking, status, pct = Threat("player") end
    local has = (issecretvalue and issecretvalue(status)) or status ~= nil
    local n = (hasTarget and db.list and (self.numRows or 0) > 0) and self:Collect() or 0
    if not self:Visible(has or n > 0) then
        f:Hide()
        return
    end
    f:SetAlpha(db.alpha or 1)
    f:Show()
    self:PaintMain(has, tanking, status, pct)
    self:PaintList(n)
end

local Queue = FV.Throttled(THROTTLE, function() TH:Update() end)

-------------------------------------------------------------------------------
-- Feature lifecycle
-------------------------------------------------------------------------------
function TH:Start()
    self:Build()
    self.inCombat = InCombatLockdown() and true or false
    -- (InCombatLockdown is still false inside PLAYER_REGEN_DISABLED)
    local function Now(_, ev)
        if ev == "PLAYER_REGEN_DISABLED" then TH.inCombat = true
        elseif ev == "PLAYER_REGEN_ENABLED" then TH.inCombat = false end
        TH:Update()
    end
    for _, ev in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
                          "PLAYER_ENTERING_WORLD" }) do
        GUI:RegisterEvent(ev, self, Now)
    end
    for _, ev in ipairs({ "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE", "GROUP_ROSTER_UPDATE",
                          "UNIT_PET" }) do
        GUI:RegisterEvent(ev, self, Queue)
    end
end

function TH:Stop()
    self.inCombat = false
    if self.frame then self.frame:Hide() end
end

function TH:Apply()
    self:Build()
    self:Layout()
    self:Update()
end

-------------------------------------------------------------------------------
-- Options (page tab + Edit Mode panel)
-------------------------------------------------------------------------------
local OUTLINES = {
    { value = "global", text = "Theme outline" }, { value = "", text = "None" },
    { value = "OUTLINE", text = "Outline" }, { value = "THICKOUTLINE", text = "Thick outline" },
}

local function Textures()
    local out = { { value = "", text = "Theme statusbar" } }
    for _, it in ipairs(GUI.Widgets:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

function TH:Sections(L, O, edit)
    local r = O.Ref(self)
    local W = GUI.Widgets
    local S = L:Section("Threat")
    O.Note(S, "Your threat on your current target: the bar fills up to the point where you pull aggro (100%), "
        .. "its color shows the threat state. Optionally your group's threat on the same target as a list below.")
    S:Toggle("Enable Threat", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    if not edit then S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end) end

    S = L:Section("Bar")
    S:Slider("Width", 80, 400, 1, O.Get(r, "width"), O.Set(self, r, "width"), nil, W.PX)
    S:Slider("Height", 8, 40, 1, O.Get(r, "height"), O.Set(self, r, "height"), nil, W.PX)
    S:Dropdown("Texture", Textures, O.Get(r, "texture"), O.Set(self, r, "texture"))
    S:Toggle("Target name", O.Get(r, "showName"), O.Set(self, r, "showName"), "The name of your target on the bar.")
    S:Toggle("Tank colors", O.Get(r, "tankColors"), O.Set(self, r, "tankColors"),
        "Green while you hold aggro, red when you lose it (off: green = low threat, red = you have aggro).")

    S = L:Section("Group List")
    S:Toggle("Show group list", O.Get(r, "list"), O.Set(self, r, "list"),
        "Your group's threat on your target below the bar (in a raid: the top entries).")
    local listOn = function() return r().list end
    S:DependAll(listOn,
        S:Slider("Rows", 1, MAX_ROWS, 1, O.Get(r, "rows"), O.Set(self, r, "rows")),
        S:Slider("Row height", 8, 30, 1, O.Get(r, "rowHeight"), O.Set(self, r, "rowHeight"), nil, W.PX),
        S:Slider("Row spacing", 0, 10, 1, O.Get(r, "rowSpacing"), O.Set(self, r, "rowSpacing"), nil, W.PX),
        S:Toggle("Class colors", O.Get(r, "classColors"), O.Set(self, r, "classColors"), "Off: colored by threat state."))

    S = L:Section("Font")
    S:Dropdown("Font", function() return T:FontOverrideItems() end, O.Get(r, "font"), O.Set(self, r, "font"))
    S:Dropdown("Outline", OUTLINES, O.Get(r, "outline"), O.Set(self, r, "outline"))
    S:Slider("Font size", 7, 20, 1, O.Get(r, "fontSize"), O.Set(self, r, "fontSize"))

    S = L:Section("Visibility")
    S:Toggle("Only in combat", O.Get(r, "combatOnly"), O.Set(self, r, "combatOnly"))
    S:Toggle("Only in a group", O.Get(r, "groupOnly"), O.Set(self, r, "groupOnly"))
    S:Slider("Opacity", 0.1, 1, 0.05, O.Get(r, "alpha"), O.Set(self, r, "alpha"), nil, W.PCT)
    S:Color("Background", O.CGet(r, "bgColor"), O.CSet(self, r, "bgColor"), true)
    O.Note(S, "The bar shows up as soon as you have threat on your target (hostile targets in combat).")
end
