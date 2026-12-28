-------------------------------------------------------------------------------
-- GravityUI - Mythic+: Kick Tracker bars
-- One row per group member with a known interrupt (roster order): spell
-- icon, class colored bar that drains while the interrupt cools down, name,
-- countdown, and the raid marker of the mob that was kicked.
-- Unattributed kicks arrive as "gate" packets: every possible member gets an
-- overlay copy of its row that runs the cooldown, wrapped in a clip frame
-- whose width comes from a hidden StatusBar fed (min 0, max = count after,
-- value = count before). The counts are secret; only the member whose count
-- rose leaves a gap between fill and bar end, so only its overlay shows.
-------------------------------------------------------------------------------
local _, GUI = ...
local MP = GUI:GetModule("MythicPlus")
if not MP or not MP.KE then return end

local T = GUI.Theme
local U = GUI.Utils
local KD, KE = MP.KD, MP.KE
local Secret = MP.Secret

local KB = { rows = {}, rowByUnit = {}, markers = {} }
MP.KB = KB

local GATE_SPANS = 100      -- a single count step moves the fill >= one row width up to 100 kicks per fight
local MAX_LAYERS = 8
local RAID_ICONS = "Interface\\TargetingFrame\\UI-RaidTargetingIcons"

local function DB() return MP:KickDB() end
local function BDB() return MP:KickDB().bars end

-------------------------------------------------------------------------------
-- Visual (shared by rows and overlay layers)
-------------------------------------------------------------------------------
local function NewFS(parent)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(fs, 11)        -- a font before any SetText
    fs:SetWordWrap(false)
    return fs
end

local function NewVisual(parent, opaque)
    local v = CreateFrame("Frame", nil, parent)
    if opaque then
        v.back = v:CreateTexture(nil, "BACKGROUND", nil, -8)
        v.back:SetTexture(GUI.Media.tex.white)
        v.back:SetVertexColor(0.05, 0.05, 0.06, 1)
        v.back:SetAllPoints()
    end
    v.bg = v:CreateTexture(nil, "BACKGROUND")
    v.bg:SetTexture(GUI.Media.tex.white)
    v.icon = v:CreateTexture(nil, "ARTWORK")
    v.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    v.bar = CreateFrame("StatusBar", nil, v)
    v.bar:SetMinMaxValues(0, 1)
    v.bar:SetValue(1)
    v.edge = CreateFrame("Frame", nil, v)
    v.edge:SetAllPoints()
    v.edge:SetFrameLevel(v:GetFrameLevel() + 3)
    GUI:CreateBackdrop(v.edge)
    GUI:SetBackdropColor(v.edge, 0, 0, 0, 0)
    v.top = CreateFrame("Frame", nil, v)
    v.top:SetAllPoints()
    v.top:SetFrameLevel(v:GetFrameLevel() + 4)
    v.name = NewFS(v.top)
    v.time = NewFS(v.top)
    v.marker = v.top:CreateTexture(nil, "OVERLAY")
    v.marker:SetTexture(RAID_ICONS)
    v.marker:Hide()
    return v
end

-- e = { class, kick, name, unit }
local function TextColor(mode, c, r, g, b)
    if mode == "class" then return r, g, b end
    if mode == "custom" and type(c) == "table" then return c[1] or 1, c[2] or 1, c[3] or 1 end
    return 1, 1, 1
end

local function StyleVisual(v, e, w, h)
    local db = BDB()
    v:SetSize(w, h)
    local cr, cg, cb = MP.ClassColor(e.class)
    -- bar color: class (default) / accent / custom; the background follows it
    local r, g, b = cr, cg, cb
    if db.barMode == "accent" then
        r, g, b = T:Accent()
    elseif db.barMode == "custom" and type(db.barColor) == "table" then
        r, g, b = db.barColor[1] or 1, db.barColor[2] or 1, db.barColor[3] or 1
    end
    local iconW = db.showIcon and h or 0
    v.icon:ClearAllPoints()
    v.bar:ClearAllPoints()
    if db.showIcon then
        v.icon:SetSize(h, h)
        v.icon:SetTexture(KD.Icon(e.kick))
        v.icon:Show()
        if db.iconRight then
            v.icon:SetPoint("RIGHT", v, "RIGHT")
            v.bar:SetPoint("TOPLEFT", v, "TOPLEFT")
            v.bar:SetPoint("BOTTOMRIGHT", v.icon, "BOTTOMLEFT")
        else
            v.icon:SetPoint("LEFT", v, "LEFT")
            v.bar:SetPoint("TOPLEFT", v.icon, "TOPRIGHT")
            v.bar:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT")
        end
    else
        v.icon:Hide()
        v.bar:SetAllPoints(v)
    end
    v.bg:ClearAllPoints()
    v.bg:SetAllPoints(v.bar)
    if db.bgMode == "custom" then
        local c = db.bgColor
        v.bg:SetVertexColor(c[1], c[2], c[3], c[4] or 0.45)
    else
        v.bg:SetVertexColor(r * 0.3, g * 0.3, b * 0.3, 0.9)
    end
    local tex = (db.texture and db.texture ~= "") and GUI.Media:Statusbar(db.texture) or T:Statusbar()
    v.bar:SetStatusBarTexture(tex)
    v.bar:GetStatusBarTexture():SetVertexColor(r, g, b, (db.barMode == "custom" and type(db.barColor) == "table" and db.barColor[4]) or 1)
    if (db.borderSize or 0) > 0 then
        GUI:SetBorderSize(v.edge, db.borderSize)
        local bc = type(db.borderColor) == "table" and db.borderColor or { 0, 0, 0, 1 }
        GUI:SetBorderColor(v.edge, bc[1] or 0, bc[2] or 0, bc[3] or 0, bc[4] or 1)
        v.edge:Show()
    else
        v.edge:Hide()
    end
    -- texts
    T:ApplyTextFont(v.name, db.name)
    T:ApplyTextFont(v.time, db.timer)
    v.name:ClearAllPoints()
    v.time:ClearAllPoints()
    v.name:SetPoint("LEFT", v.bar, "LEFT", 4, 0)
    v.time:SetPoint("RIGHT", v.bar, "RIGHT", -3, 0)
    v.name:SetJustifyH("LEFT")
    v.time:SetJustifyH("RIGHT")
    local reserve = db.showTimer and (db.timer.size or 11) * 2.4 or 0
    v.name:SetWidth(math.max(10, w - iconW - 8 - reserve))
    v.name:SetText(e.name or MP.ClassName(e.class) or "")
    v.name:SetTextColor(TextColor(db.nameColorMode, db.nameColor, cr, cg, cb))
    v.time:SetTextColor(TextColor(db.timerColorMode, db.timerColor, cr, cg, cb))
    v.name:SetShown(db.showName)
    v.time:SetShown(db.showTimer)
    -- marker: outside the row, on the side away from the icon
    local ms = U.Clamp(h - 4, 8, 24)
    v.marker:SetSize(ms, ms)
    v.marker:ClearAllPoints()
    if db.iconRight then v.marker:SetPoint("RIGHT", v, "LEFT", -3, 0)
    else v.marker:SetPoint("LEFT", v, "RIGHT", 3, 0) end
    v.markerRef, v.lastTime = nil, nil   -- restyled: next update sets marker / text again
end

local function TimeText(rem)
    if rem < 10 then return ("%.1f"):format(rem) end
    return tostring(math.ceil(rem))
end

-- change-checked text (the countdown string only changes every 0.1 s / 1 s)
local function SetTime(v, text)
    if v.lastTime == text then return end
    v.lastTime = text
    v.time:SetText(text)
end

-- start/dur: running cooldown (nil = ready); returns true while running
-- (the bar value keeps its 20 Hz steps for a smooth fill; text is cached)
local function UpdateVisual(v, start, dur, now)
    if start and dur and dur > 0 and now < start + dur then
        local rem = start + dur - now
        v.bar:SetValue(rem / dur)
        SetTime(v, TimeText(rem))
        return true
    end
    v.bar:SetValue(1)
    SetTime(v, "")
    return false
end

-- ref: the marker record (a new table per kick); while the same record stays
-- shown, the (possibly secret) index is not handed to Blizzard again every tick
local function SetMarker(v, index, ref)
    if index == nil or not BDB().showMarker then
        v.markerRef = nil
        v.marker:Hide()
        return
    end
    if ref ~= nil and v.markerRef == ref then return end
    if GUI.is122 then
        -- 12.2: the secret index has no Quantity tag (SetRaidTargetIconTexture
        -- refuses it): drawn as an inline texture glyph
        -- (71601: GetRaidTargetIndex now carries Index - can be simplified
        -- after in-game test)
        GUI.Compat.SetRaidMarker(v.marker, index)
        v.marker:Show()
        v.markerRef = ref
        return
    end
    -- the index may be secret inside dungeons: handed to Blizzard as is
    local ok = pcall(SetRaidTargetIconTexture, v.marker, index)
    v.marker:SetShown(ok)
    v.markerRef = ok and ref or nil
end

-------------------------------------------------------------------------------
-- Frame
-------------------------------------------------------------------------------
function KB:Build()
    if self.frame then return end
    local holder = GUI:CreateMover(MP.KICK_MOVER, "Kick Tracker", 200, 94, { "CENTER", "CENTER", -340, -120 })
    if MP.KickEditTabs then GUI:SetMoverSettings(MP.KICK_MOVER, MP:KickEditTabs()) end
    self.holder = holder
    local f = CreateFrame("Frame", "GravityUI_KickBars", UIParent)
    f:SetFrameStrata("MEDIUM")
    f:SetAllPoints(holder)
    f:Hide()
    self.frame = f
end

local function OnFrameUpdate(_, elapsed) KB:OnUpdate(elapsed) end

-- the OnUpdate only exists while a cooldown / overlay runs
function KB:SetRunning(on)
    on = on and true or false
    self.running = on
    if self.frame and self.frameTicking ~= on then
        self.frameTicking = on
        self.frame:SetScript("OnUpdate", on and OnFrameUpdate or nil)
    end
end

function KB:Row(i)
    local r = self.rows[i]
    if r then return r end
    r = NewVisual(self.frame, false)
    r.layers = {}
    self.rows[i] = r
    return r
end

-------------------------------------------------------------------------------
-- Entries
-------------------------------------------------------------------------------
local PREVIEW = {
    { class = "WARRIOR", kick = 6552 },
    { class = "MAGE", kick = 2139, rem = 9.1, dur = 20, marker = 8 },
    { class = "DEATHKNIGHT", kick = 47528 },
    { class = "SHAMAN", kick = 57994, rem = 4.4, dur = 12, marker = 7 },
}

function KB:Entries()
    local out = {}
    if self.preview then
        for i, p in ipairs(PREVIEW) do
            out[i] = { class = p.class, kick = p.kick, name = MP.ClassName(p.class), preview = p, unit = "preview" .. i }
        end
        return out
    end
    local db = BDB()
    for _, unit in ipairs(KE.GROUP) do
        local m = KE:Member(unit)
        if m and m.kick and (unit ~= "player" or db.includeSelf) then
            local name = m.name
            if not name then
                local raw = UnitName(unit)
                if raw ~= nil and not Secret(raw) then name = raw end
            end
            out[#out + 1] = { class = m.class, kick = m.kick, name = name, unit = unit, guid = m.guid }
        end
    end
    return out
end

-------------------------------------------------------------------------------
-- Layout / update
-------------------------------------------------------------------------------
function KB:Layout()
    if not self.frame then return end
    local db = BDB()
    local w, h, sp = db.width, db.height, db.spacing
    local rows = db.includeSelf and #KE.GROUP or (#KE.GROUP - 1)
    local holderH = h * rows + sp * (rows - 1)
    if w ~= self.hw or holderH ~= self.hh then
        self.hw, self.hh = w, holderH
        GUI:SetMoverSize(MP.KICK_MOVER, w, holderH)
    end
    local list = self:Entries()
    wipe(self.rowByUnit)
    for i, e in ipairs(list) do
        local r = self:Row(i)
        StyleVisual(r, e, w, h)
        r:ClearAllPoints()
        if db.growUp then
            r:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", 0, (i - 1) * (h + sp))
        else
            r:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, -(i - 1) * (h + sp))
        end
        r.entry = e
        -- overlays belong to a member (by GUID); a new slot owner drops them
        for j = #r.layers, 1, -1 do
            local L = r.layers[j]
            if L.guid ~= e.guid then self:ReleaseLayer(r, j) else StyleVisual(L.vis, e, w, h) end
        end
        self.rowByUnit[e.unit] = r
        r:Show()
    end
    for i = #list + 1, #self.rows do
        local r = self.rows[i]
        for j = #r.layers, 1, -1 do self:ReleaseLayer(r, j) end
        r.entry = nil
        r:Hide()
    end
    self:Update()
end

function KB:Update()
    local now = GetTime()
    local running = false
    for _, r in ipairs(self.rows) do
        local e = r.entry
        if e and r:IsShown() then
            local start, dur, marker
            if e.preview then
                if e.preview.rem then start, dur = now - (e.preview.dur - e.preview.rem), e.preview.dur end
                marker = e.preview.marker
                UpdateVisual(r, start, dur, now)      -- static sample: start follows now
                SetMarker(r, marker, e.preview)
            else
                start, dur = KE:Cooldown(e.unit)
                local on = UpdateVisual(r, start, dur, now)
                running = running or on
                local mk = e.guid and self.markers[e.guid]
                local idx
                if on and mk and mk.start == start then idx = mk.index end   -- index may be secret: never tested
                SetMarker(r, idx, mk)
            end
            for j = #r.layers, 1, -1 do
                local L = r.layers[j]
                if UpdateVisual(L.vis, L.start, L.dur, now) then
                    running = true
                else
                    self:ReleaseLayer(r, j)
                end
            end
        end
    end
    self:SetRunning(running)
end

local acc = 0
function KB:OnUpdate(elapsed)
    if not self.running then return end
    acc = acc + elapsed
    if acc < 0.05 then return end
    acc = 0
    self:Update()
end

-------------------------------------------------------------------------------
-- Overlay layers (gates)
-------------------------------------------------------------------------------
local layerPool = {}

function KB:AcquireLayer(row)
    if #row.layers >= MAX_LAYERS then self:ReleaseLayer(row, 1) end
    local L = table.remove(layerPool)
    if not L then
        L = {}
        L.gate = CreateFrame("StatusBar", nil, self.frame)
        L.gate:SetStatusBarTexture(GUI.Media.tex.white)
        L.gate:SetAlpha(0)
        L.clip = CreateFrame("Frame", nil, self.frame)
        L.clip:SetClipsChildren(true)
        L.vis = NewVisual(L.clip, true)
    end
    local db = BDB()
    local w, h = db.width, db.height
    L.gate:ClearAllPoints()
    L.gate:SetSize(w * GATE_SPANS, h)
    L.gate:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    L.clip:ClearAllPoints()
    L.clip:SetPoint("TOPLEFT", L.gate:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
    L.clip:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    local depth = #row.layers + 1
    L.clip:SetFrameLevel(row:GetFrameLevel() + 6 + depth * 3)
    L.vis:ClearAllPoints()
    L.vis:SetAllPoints(row)
    L.vis:SetFrameLevel(L.clip:GetFrameLevel() + 1)
    L.gate:Show()
    L.clip:Show()
    L.vis:Show()
    row.layers[depth] = L
    return L
end

function KB:ReleaseLayer(row, j)
    local L = table.remove(row.layers, j)
    if not L then return end
    L.gate:Hide()
    L.clip:Hide()
    L.guid, L.start, L.dur = nil, nil, nil
    layerPool[#layerPool + 1] = L
end

function KB:ReleaseAllLayers()
    for _, r in ipairs(self.rows) do
        for j = #r.layers, 1, -1 do self:ReleaseLayer(r, j) end
    end
end

-------------------------------------------------------------------------------
-- Engine callbacks
-------------------------------------------------------------------------------
local handlers = {}

function handlers.roster()
    KB:Layout()
end

function handlers.cooldown(unit, start)
    local r = KB.rowByUnit[unit]
    -- a sure kick supersedes the guesses for that member
    if r and start then
        for j = #r.layers, 1, -1 do KB:ReleaseLayer(r, j) end
    end
    KB:Update()
    KB:SetRunning(true)
end

function handlers.kick(plate, kicker, raid, _, t)
    if not kicker then return end
    local m = KE:Member(kicker)
    if not (m and m.guid) then return end
    local start = KE:Cooldown(kicker)
    if plate and raid ~= nil then
        KB.markers[m.guid] = { index = raid, start = start or t }
    else
        KB.markers[m.guid] = nil
    end
    KB:Update()
end

function handlers.gate(t, units, before, after)
    for _, u in ipairs(units) do
        local r = KB.rowByUnit[u]
        local m = KE:Member(u)
        -- 12.2: the counts are C_DamageMeter amounts without a Quantity tag;
        -- the gate StatusBar refuses them while secret, so such a kick stays
        -- unattributed (no overlay; sure kicks are unaffected)
        -- (71601: C_DamageMeter amounts now Scalar - can be simplified after
        -- in-game test)
        local usable = true
        if GUI.is122 then usable = not (Secret(before[u]) or Secret(after[u])) end
        if usable and r and r.entry and m and before[u] ~= nil and after[u] ~= nil then
            local L = KB:AcquireLayer(r)
            L.guid, L.start, L.dur = m.guid, t, KE:KickDuration(u) or 15
            StyleVisual(L.vis, r.entry, BDB().width, BDB().height)
            L.gate:SetMinMaxValues(0, after[u])
            L.gate:SetValue(before[u])
            L.vis.marker:Hide()
        end
    end
    KB:Update()
    KB:SetRunning(true)
end

-------------------------------------------------------------------------------
-- Visibility / lifecycle
-------------------------------------------------------------------------------
function KB:Wanted()
    local k = DB()
    return MP:IsEnabled() and k.enabled and k.bars.show
end

function KB:Refresh()
    if not self.frame then self:Build() end
    local wanted = self:Wanted()
    GUI:SetMoverEnabled(MP.KICK_MOVER, wanted and true or false)
    local preview = wanted and MP:PreviewKick()
    local live = wanted and not preview and MP:KickAllowed()
    local filtered = MP:Filtered(MP.KICK_MOVER)
    if live then
        KE:Subscribe(KB, handlers)
    else
        KE:Unsubscribe(KB)
    end
    if (self.preview or false) ~= (preview or false) then self:ReleaseAllLayers() end
    self.preview = preview
    if (preview or live) and not filtered then
        self:Layout()
        self.frame:Show()
    else
        self:ReleaseAllLayers()
        self.frame:Hide()
    end
    -- the zone / key gate also drives the nameplate icons (KP)
    local k = DB()
    self:WatchZone(MP:IsEnabled() and k.enabled and (k.bars.show or k.plates.show))
end

-- the content filter is re-checked on zone changes
local function OnZone()
    C_Timer.After(0.5, function() if MP:IsEnabled() then KB:Refresh(); if MP.KP then MP.KP:Refresh() end end end)
end
local ZONE_EVENTS = { PLAYER_ENTERING_WORLD = OnZone, ZONE_CHANGED_NEW_AREA = OnZone,
                      CHALLENGE_MODE_START = OnZone, CHALLENGE_MODE_COMPLETED = OnZone }

function KB:WatchZone(on)
    MP:SetEvents(KB, on and ZONE_EVENTS or nil)
end

function KB:Enable()
    self:Build()
end

function KB:Disable()
    KE:Unsubscribe(KB)
    self:WatchZone(false)
    self:ReleaseAllLayers()
    self:SetRunning(false)
    if self.frame then self.frame:Hide() end
    GUI:SetMoverEnabled(MP.KICK_MOVER, false)
end
