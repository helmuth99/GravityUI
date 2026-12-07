-------------------------------------------------------------------------------
-- GravityUI - Damage Meter: extras
--   Combat timer   big fight clock (Edit Mode element "DM_Timer"), free or
--                  attached to the meter windows
--   Spell history  your own casts (UNIT_SPELLCAST_* of the player, no damage
--                  meter data): icon strip ("DM_SpellIcons") and a bar list
--                  ("DM_SpellBars"). No events are registered while both
--                  displays are off.
-------------------------------------------------------------------------------
local _, GUI = ...
local DM = GUI:GetModule("DamageMeter")
if not DM then return end

local T = GUI.Theme

local issecretvalue = DM.issecretvalue
local Plain = DM.Plain
local floor, max, min = math.floor, math.max, math.min

local TIMER_MOVER = "DM_Timer"
local ICON_MOVER = "DM_SpellIcons"
local BAR_MOVER = "DM_SpellBars"

-------------------------------------------------------------------------------
-- Combat timer
-------------------------------------------------------------------------------
local TM = {}
DM.TM = TM

local function TimerDB() return DM:DB().timer end

-- tenths of a second: OnUpdate only while a decimal timer is live
local function TimerOnUpdate(self, elapsed)
    self.acc = (self.acc or 0) + elapsed
    if self.acc < 0.1 then return end
    self.acc = 0
    DM:UpdateStandaloneTimer()
end

local function SetTimerAnim(f, on)
    if (f.anim or false) == on then return end
    f.anim = on
    f:SetScript("OnUpdate", on and TimerOnUpdate or nil)
end

local function EnsureTimer()
    if TM.frame then return TM.frame end
    local db = TimerDB()
    TM.holder = GUI:CreateMover(TIMER_MOVER, "Combat Timer", db.width, db.height, { "TOP", "TOP", 0, -160 })
    local f = CreateFrame("Frame", "GravityUI_DamageMeterTimer", UIParent)
    f:EnableMouse(false)
    GUI:CreateBackdrop(f)
    f.text = f:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(f.text, db, db.size)
    f.text:SetPoint("LEFT", 4, 0)
    f.text:SetPoint("RIGHT", -4, 0)
    TM.frame = f
    if DM.TimerEditTabs then GUI:SetMoverSettings(TIMER_MOVER, DM:TimerEditTabs()) end
    return f
end

-- highest / lowest visible window for the attached modes
local function AnchorWindow(top)
    local best, bestV
    for _, w in pairs(DM.windows) do
        if w.active and w:IsDisplayed() then
            local _, b, _, t = DM.Rect(w)
            if b then
                local v = top and t or -b
                if not bestV or v > bestV then best, bestV = w, v end
            end
        end
    end
    return best
end

function DM:RefreshTimerFrame()
    local db = TimerDB()
    if not db.enabled then
        if TM.frame then TM.frame:Hide() end
        if TM.holder then GUI:SetMoverEnabled(TIMER_MOVER, false) end
        return
    end
    local f = EnsureTimer()
    GUI:SetMoverSize(TIMER_MOVER, db.width, db.height)
    f:SetSize(db.width, db.height)
    f:SetFrameStrata(db.strata or "HIGH")
    GUI:SetBackdropColor(f, DM:ColorOf(db.bgColor))
    GUI:SetBorderSize(f, db.borderSize or 0)
    GUI:SetBorderColor(f, DM:ColorOf(db.borderColor))
    DM:ApplyFont(f.text, db, db.size)
    f.text:SetJustifyH(db.align or "CENTER")
    f:ClearAllPoints()
    local mode = db.anchor or "free"
    local w = mode ~= "free" and AnchorWindow(mode:find("^top") ~= nil)
    if w then
        GUI:SetMoverEnabled(TIMER_MOVER, false)
        local left = mode:find("left") ~= nil
        if mode:find("^top") then
            f:SetPoint(left and "BOTTOMLEFT" or "BOTTOMRIGHT", w.frame, left and "TOPLEFT" or "TOPRIGHT", 0, 2)
        else
            f:SetPoint(left and "TOPLEFT" or "TOPRIGHT", w.frame, left and "BOTTOMLEFT" or "BOTTOMRIGHT", 0, -2)
        end
    else
        GUI:SetMoverEnabled(TIMER_MOVER, true)
        f:SetPoint("CENTER", TM.holder, "CENTER")
    end
    self:RefreshTimerVisibility()
    self:UpdateStandaloneTimer()
end

function DM:RefreshTimerVisibility()
    local f = TM.frame
    if not f then return end
    local db = TimerDB()
    local show = db.enabled and self.enabled
    if show and not (GUI:IsUnlocked() or self.preview or self:OptionsOpen()) then
        if self.userHidden and self:DB().toggleTimer then show = false
        elseif not (self:IsLive() or db.showOOC) then show = false end
    end
    f:SetShown(show and true or false)
end

function DM:UpdateStandaloneTimer()
    local f = TM.frame
    if not (f and f:IsShown()) then
        if f then self:RefreshTimerVisibility() end
        return
    end
    self:RefreshTimerVisibility()
    if not f:IsShown() then return end
    local db = TimerDB()
    local text
    local anim = false
    if self.preview or (GUI:IsUnlocked() and not self:IsLive()) then
        text = db.decimal and "11:37.0" or "11:37"
    else
        anim = (db.decimal and self:IsLive()) and true or false
        local sec = self:CurrentDuration()
        if db.decimal and self:IsLive() then
            -- whole seconds from the API, tenths from our own clock
            local whole = floor(sec)
            if whole ~= TM.lastWhole then TM.lastWhole, TM.anchor = whole, GetTime() end
            sec = whole + min(0.9, GetTime() - (TM.anchor or GetTime()))
            text = self:FormatTimeDecimal(sec)
        elseif db.decimal then
            text = self:FormatTimeDecimal(sec)
        else
            text = self:FormatTime(sec)
        end
    end
    SetTimerAnim(f, anim)
    f.text:SetText(text)
    local r, g, b
    if db.accent then r, g, b = T:Accent() else r, g, b = DM:ColorOf(db.color) end
    if db.desatOOC and not self:IsLive() and not GUI:IsUnlocked() then
        local l = 0.3 * r + 0.59 * g + 0.11 * b
        r, g, b = l, l, l
    end
    f.text:SetTextColor(r, g, b, 1)
end

-------------------------------------------------------------------------------
-- Spell history: tracking
-------------------------------------------------------------------------------
local SH = { history = {}, pending = {}, targets = {} }
DM.SH = SH
local MAX_HISTORY = 80
local known = {}

local function SHDB() return DM:DB().spellHistory end

local function SpellInfo(id)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
    return name, icon
end

local function IsOwnSpell(id)
    if known[id] ~= nil then return known[id] end
    local ok = (IsPlayerSpell and IsPlayerSpell(id)) or (C_SpellBook and C_SpellBook.IsSpellKnownOrInSpellBook and C_SpellBook.IsSpellKnownOrInSpellBook(id))
        or (IsSpellKnownOrOverridesKnown and IsSpellKnownOrOverridesKnown(id))
    known[id] = ok and true or false
    return known[id]
end

local function Push(e)
    table.insert(SH.history, 1, e)
    while #SH.history > MAX_HISTORY do table.remove(SH.history) end
    e.timestamp = GetTime()
    DM:PaintSpellHistory(true)
end

local function NewEntry(spellID, status)
    local name, icon = SpellInfo(spellID)
    return { spellID = spellID, name = name or ("Spell " .. tostring(spellID)), icon = icon or 134400, status = status }
end

local Events = {}
local function OnSent(_, _, unit, target, castGUID)
    if unit ~= "player" or issecretvalue(castGUID) or not castGUID then return end
    SH.targets[castGUID] = target   -- may be secret: only ever handed to SetText
end

local function OnStart(_, event, unit, castGUID, spellID)
    if unit ~= "player" or issecretvalue(spellID) or issecretvalue(castGUID) then return end
    local channel = event == "UNIT_SPELLCAST_CHANNEL_START"
    local e = NewEntry(spellID, channel and "channeling" or "casting")
    local s, en
    if channel then
        local _, _, _, st, et = UnitChannelInfo("player")
        s, en = Plain(st), Plain(et)
        SH.channel = spellID
    else
        local _, _, _, st, et = UnitCastingInfo("player")
        s, en = Plain(st), Plain(et)
    end
    e.startTime = (s or GetTime() * 1000) / 1000
    e.endTime = (en or (GetTime() + 1.5) * 1000) / 1000
    e.castDuration = max(0.01, e.endTime - e.startTime)
    e.isChannel = channel
    e.target = castGUID and SH.targets[castGUID]
    if castGUID then SH.pending[castGUID] = e end
    e.guid = castGUID
    Push(e)
end

local function Finish(e, status)
    if e.status == "success" then return end
    e.status = status
    local now = GetTime()
    if e.startTime and e.castDuration then
        e.fill = min(1, max(0, (now - e.startTime) / e.castDuration))
    end
    e.doneTime = now
    DM:PaintSpellHistory(true)
end

local function OnSucceeded(_, _, unit, castGUID, spellID)
    if unit ~= "player" or issecretvalue(spellID) or issecretvalue(castGUID) then return end
    local target = castGUID and SH.targets[castGUID]
    if castGUID then SH.targets[castGUID] = nil end
    local e = castGUID and SH.pending[castGUID]
    if e then
        SH.pending[castGUID] = nil
        e.fill = 1
        Finish(e, "success")
        return
    end
    if SH.channel == spellID then return end          -- channel ticks
    if not IsOwnSpell(spellID) then return end
    -- a late success for a recently failed entry of the same spell
    for i = 1, min(5, #SH.history) do
        local h = SH.history[i]
        if h.spellID == spellID and (h.status == "failed" or h.status == "interrupted") and GetTime() - (h.doneTime or 0) < 0.5 then
            h.status, h.fill = "success", 1
            DM:PaintSpellHistory(true)
            return
        end
    end
    local n = NewEntry(spellID, "success")
    n.isInstant, n.fill = true, 1
    n.target = target
    Push(n)
end

local function OnFailed(_, event, unit, castGUID)
    if unit ~= "player" or issecretvalue(castGUID) then return end
    if castGUID then SH.targets[castGUID] = nil end
    local e = castGUID and SH.pending[castGUID]
    if not e then return end
    SH.pending[castGUID] = nil
    Finish(e, event == "UNIT_SPELLCAST_INTERRUPTED" and "interrupted" or "failed")
end

local function OnStop(_, _, unit, castGUID)
    if unit ~= "player" or issecretvalue(castGUID) then return end
    local e = castGUID and SH.pending[castGUID]
    if not e then return end
    C_Timer.After(0, function()
        if e.status == "casting" then
            SH.pending[castGUID] = nil
            SH.targets[castGUID] = nil
            Finish(e, "failed")
        end
    end)
end

local function OnChannelStop(_, _, unit)
    if unit ~= "player" then return end
    for guid, e in pairs(SH.pending) do
        if e.status == "channeling" then
            SH.pending[guid] = nil
            e.fill = 1
            Finish(e, "success")
        end
    end
    SH.channel = nil
end

function DM:SpellHistoryEvents(on)
    if on == SH.registered then return end
    SH.registered = on
    local list = {
        UNIT_SPELLCAST_SENT = OnSent, UNIT_SPELLCAST_START = OnStart, UNIT_SPELLCAST_CHANNEL_START = OnStart,
        UNIT_SPELLCAST_SUCCEEDED = OnSucceeded, UNIT_SPELLCAST_FAILED = OnFailed, UNIT_SPELLCAST_FAILED_QUIET = OnFailed,
        UNIT_SPELLCAST_INTERRUPTED = OnFailed, UNIT_SPELLCAST_STOP = OnStop, UNIT_SPELLCAST_CHANNEL_STOP = OnChannelStop,
    }
    for ev, fn in pairs(list) do
        if on then GUI:RegisterUnitEvent(ev, Events, fn, "player") else GUI:UnregisterUnitEvent(ev, Events) end
    end
    if on then
        GUI:RegisterEvent("SPELLS_CHANGED", Events, function() wipe(known) end)
    else
        GUI:UnregisterEvent("SPELLS_CHANGED", Events)
        wipe(SH.pending)
        wipe(SH.targets)
    end
end

-------------------------------------------------------------------------------
-- Spell history: icon strip
-------------------------------------------------------------------------------
local PREVIEW_SPELLS = { 133, 116, 172, 585, 8921, 2061, 100, 1752, 5176, 20271 }

local function DisplayList()
    if #SH.history > 0 then return SH.history end
    if GUI:IsUnlocked() or DM:OptionsOpen() then
        local out = SH.previewList
        if not out then
            out = {}
            for i, id in ipairs(PREVIEW_SPELLS) do
                local e = NewEntry(id, i == 3 and "failed" or "success")
                e.fill, e.isInstant = 1, (i % 2 == 0)
                e.castDuration = 1.5
                out[i] = e
            end
            SH.previewList = out
        end
        return out
    end
    return SH.history
end

local function EnsureIcons()
    if SH.iconFrame then return SH.iconFrame end
    local db = SHDB()
    SH.iconHolder = GUI:CreateMover(ICON_MOVER, "Spell History: Icons", db.iconSize * db.iconCount, db.iconSize, { "CENTER", "CENTER", 0, -220 })
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetAllPoints(SH.iconHolder)
    f:EnableMouse(false)
    f.icons = {}
    SH.iconFrame = f
    if DM.SpellIconEditTabs then GUI:SetMoverSettings(ICON_MOVER, DM:SpellIconEditTabs()) end
    return f
end

local function NewIcon(f)
    local b = CreateFrame("Frame", nil, f)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    GUI:CreateBackdrop(b)
    GUI:SetBackdropColor(b, 0, 0, 0, 0.6)
    b.ag = b:CreateAnimationGroup()
    b.move = b.ag:CreateAnimation("Translation")
    b.move:SetDuration(0.35)
    b.move:SetSmoothing("OUT")
    b.scale = b.ag:CreateAnimation("Scale")
    b.scale:SetDuration(0.35)
    b.scale:SetSmoothing("OUT")
    b.fade = b:CreateAnimationGroup()
    local a = b.fade:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(0)
    a:SetDuration(1.5)
    b.fade:SetScript("OnFinished", function() b:SetAlpha(0) end)
    return b
end

local GROW = { LEFT = { -1, 0, "RIGHT" }, RIGHT = { 1, 0, "LEFT" }, UP = { 0, 1, "BOTTOM" }, DOWN = { 0, -1, "TOP" } }

function DM:PaintIcons(isNew)
    local f = SH.iconFrame
    if not (f and f:IsShown()) then return end
    local db = SHDB()
    local size, sp, n = db.iconSize, db.iconSpacing, db.iconCount
    local g = GROW[db.growDirection] or GROW.LEFT
    local list = DisplayList()
    local z = db.iconZoom or 0.08
    for i = 1, n do
        local e = list[i]
        local b = f.icons[i] or NewIcon(f)
        f.icons[i] = b
        if e then
            b:SetSize(size, size)
            b:ClearAllPoints()
            local off = (i - 1) * (size + sp)
            b:SetPoint(g[3], f, g[3], g[1] * off, g[2] * off)
            b.tex:SetTexture(e.icon)
            b.tex:SetTexCoord(z, 1 - z, z, 1 - z)
            if e.status == "failed" or e.status == "interrupted" then
                b.tex:SetVertexColor(0.86, 0.25, 0.25)
            else
                b.tex:SetVertexColor(1, 1, 1)
            end
            b.fade:Stop()
            local fadeAfter = db.iconFadeTime or 0
            local age = GetTime() - (e.timestamp or GetTime())
            if fadeAfter > 0 and not InCombatLockdown() and age >= fadeAfter and not GUI:IsUnlocked() then
                b:SetAlpha(0)
            else
                b:SetAlpha(db.iconOpacity or 1)
            end
            b:Show()
            if isNew and i == 1 and db.iconAnimation ~= "none" then
                b.ag:Stop()
                if db.iconAnimation == "fly" then
                    b.move:SetOffset(0, 0)
                    b.scale:SetScaleFrom(1.35, 1.35)
                    b.scale:SetScaleTo(1, 1)
                else
                    b.move:SetOffset(-g[1] * 6, -g[2] * 6)
                    b.scale:SetScaleFrom(1, 1)
                    b.scale:SetScaleTo(1, 1)
                end
                b.ag:Play()
            end
        else
            b:Hide()
        end
    end
    for i = n + 1, #f.icons do f.icons[i]:Hide() end
    local horiz = g[2] == 0
    local w = horiz and (n * size + (n - 1) * sp) or size
    local h = horiz and size or (n * size + (n - 1) * sp)
    GUI:SetMoverSize(ICON_MOVER, w, h)
    self:ScheduleIconFade()
end

-- fade icons after the configured time (paused in combat)
function DM:ScheduleIconFade()
    local db = SHDB()
    if SH.fadeTicker or (db.iconFadeTime or 0) <= 0 then return end
    SH.fadeTicker = C_Timer.NewTicker(0.5, function()
        local f = SH.iconFrame
        if not (f and f:IsShown()) or (SHDB().iconFadeTime or 0) <= 0 then
            SH.fadeTicker:Cancel()
            SH.fadeTicker = nil
            return
        end
        local paused = InCombatLockdown() or GUI:IsUnlocked()
        local fadeAfter = SHDB().iconFadeTime
        local waiting = false
        for i, b in ipairs(f.icons) do
            local e = SH.history[i]
            if b:IsShown() and e and b:GetAlpha() > 0 and not b.fade:IsPlaying() then
                if not paused and GetTime() - (e.timestamp or 0) >= fadeAfter then b.fade:Play() else waiting = true end
            end
        end
        -- nothing left to fade: stop (PaintIcons restarts it on the next cast)
        if not waiting then
            SH.fadeTicker:Cancel()
            SH.fadeTicker = nil
        end
    end)
end

-------------------------------------------------------------------------------
-- Spell history: bar list
-------------------------------------------------------------------------------
local function EnsureBars()
    if SH.barFrame then return SH.barFrame end
    local db = SHDB()
    SH.barHolder = GUI:CreateMover(BAR_MOVER, "Spell History: Bars", db.barWidth, 120, { "CENTER", "CENTER", -300, -150 })
    local f = CreateFrame("Frame", "GravityUI_SpellHistory", UIParent)
    f:SetPoint("TOPLEFT", SH.barHolder, "TOPLEFT")
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetTexture(GUI.Media.tex.white)
    f.bg:SetAllPoints()
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetPoint("TOPLEFT")
    hdr:SetPoint("TOPRIGHT")
    hdr:SetHeight(20)
    hdr:EnableMouse(true)
    hdr:RegisterForDrag("LeftButton")
    hdr.bg = hdr:CreateTexture(nil, "BACKGROUND")
    hdr.bg:SetTexture(GUI.Media.tex.white)
    hdr.bg:SetAllPoints()
    hdr.title = hdr:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(hdr.title, nil, 11)
    hdr.title:SetPoint("LEFT", 6, 0)
    hdr.title:SetText("Spell History")
    hdr.lock = CreateFrame("Button", nil, hdr)
    hdr.lock:SetSize(13, 13)
    hdr.lock:SetPoint("RIGHT", -4, 0)
    hdr.lock.tex = hdr.lock:CreateTexture(nil, "ARTWORK")
    hdr.lock.tex:SetAllPoints()
    hdr.lock:SetScript("OnClick", function()
        SHDB().barLocked = not SHDB().barLocked
        DM:RefreshSpellHistory()
        GUI:NotifySettingsChanged()
    end)
    hdr.gear = CreateFrame("Button", nil, hdr)
    hdr.gear:SetSize(13, 13)
    hdr.gear:SetPoint("RIGHT", hdr.lock, "LEFT", -4, 0)
    hdr.gear.tex = hdr.gear:CreateTexture(nil, "ARTWORK")
    hdr.gear.tex:SetAllPoints()
    hdr.gear.tex:SetTexture(DM:Icon("gear"))
    hdr.gear.tex:SetAlpha(0.6)
    hdr.gear:SetScript("OnClick", function() GUI.Options:Open("damagemeter", "spellhistory") end)
    hdr:SetScript("OnDragStart", function()
        if SHDB().barLocked or GUI:IsUnlocked() then return end
        SH.barHolder:SetMovable(true)
        SH.barHolder:StartMoving()
    end)
    hdr:SetScript("OnDragStop", function()
        SH.barHolder:StopMovingOrSizing()
        SH.barHolder:SetUserPlaced(false)
        local l, t = DM.Num(SH.barHolder:GetLeft()), DM.Num(SH.barHolder:GetTop())
        if l and t then
            local s = DM.Num(SH.barHolder:GetEffectiveScale(), 1) / DM.Num(UIParent:GetEffectiveScale(), 1)
            GUI:SetMoverPosition(BAR_MOVER, { point = "TOPLEFT", rel = "UIParent", relPoint = "BOTTOMLEFT", x = l * s, y = t * s, auto = false })
        end
    end)
    f.header = hdr
    f.rows = {}
    f.offset = 0
    f:SetScript("OnMouseWheel", function(_, d)
        local list = DisplayList()
        local maxOff = max(0, min(#list, MAX_HISTORY) - SHDB().maxBars)
        f.offset = min(maxOff, max(0, f.offset - d))
        DM:PaintBars()
    end)
    -- OnUpdate only while a cast bar animates (SetAnimating)
    SH.barFrame = f
    if DM.SpellBarEditTabs then GUI:SetMoverSettings(BAR_MOVER, DM:SpellBarEditTabs()) end
    return f
end

local function BarsOnUpdate(self, elapsed)
    self.acc = (self.acc or 0) + elapsed
    if self.acc < 0.03 then return end
    self.acc = 0
    DM:AnimateBars()
end

-- the bar frame's OnUpdate is only attached while a cast bar animates (was
-- an empty OnUpdate call every frame while the bars were shown)
local function SetAnimating(on)
    on = on and true or false
    SH.animating = on
    local f = SH.barFrame
    if f and f.animScript ~= on then
        f.animScript = on
        f:SetScript("OnUpdate", on and BarsOnUpdate or nil)
    end
end

local function NewBar(f)
    local r = CreateFrame("Frame", nil, f)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.bar = CreateFrame("StatusBar", nil, r)
    r.bar:SetMinMaxValues(0, 1)
    r.track = r.bar:CreateTexture(nil, "BACKGROUND")
    r.track:SetTexture(GUI.Media.tex.white)
    r.track:SetAllPoints()
    r.track:SetVertexColor(0, 0, 0, 0.3)
    local tf = CreateFrame("Frame", nil, r)
    tf:SetAllPoints()
    tf:SetFrameLevel(r.bar:GetFrameLevel() + 2)
    r.name = tf:CreateFontString(nil, "OVERLAY")
    r.right = tf:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(r.name, nil, 11)
    DM:ApplyFont(r.right, nil, 11)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.right:SetJustifyH("RIGHT")
    r.right:SetWordWrap(false)
    return r
end

function DM:PaintBars()
    local f = SH.barFrame
    if not (f and f:IsShown()) then SetAnimating(false) return end
    local db = SHDB()
    local h, n = db.barHeight, db.maxBars
    local list = DisplayList()
    local hdrH = db.hideTopBar and 0 or 20
    local now = GetTime()
    local animating = false
    local tex = DM:Statusbar(db.barTexture)
    local br, bg, bb
    if db.barColorMode == "class" then
        local _, class = UnitClass("player")
        br, bg, bb = GUI.Utils.ClassColor(class)
    elseif db.barColorMode == "accent" then
        br, bg, bb = T:Accent()
    else
        br, bg, bb = DM:ColorOf(db.barColor)
    end
    local tr, tg, tb
    if db.textAccent then tr, tg, tb = T:Accent() else tr, tg, tb = DM:ColorOf(db.textColor) end
    for i = 1, n do
        local e = list[i + f.offset]
        local r = f.rows[i] or NewBar(f)
        f.rows[i] = r
        if e then
            r:SetHeight(h)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -hdrH - (i - 1) * (h + 1))
            r:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -hdrH - (i - 1) * (h + 1))
            r.icon:ClearAllPoints()
            r.icon:SetPoint("TOPLEFT")
            r.icon:SetSize(h, h)
            r.icon:SetTexture(e.icon)
            r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            r.bar:ClearAllPoints()
            r.bar:SetPoint("TOPLEFT", h, 0)
            r.bar:SetPoint("BOTTOMRIGHT")
            r.bar:SetStatusBarTexture(tex)
            r.bar:SetStatusBarColor(br, bg, bb, db.barOpacity or 1)
            DM:ApplyFont(r.name, nil, db.textSize)
            DM:ApplyFont(r.right, nil, db.textSize)
            r.name:ClearAllPoints()
            r.name:SetPoint("LEFT", r.bar, "LEFT", 4, 0)
            r.name:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
            r.right:ClearAllPoints()
            r.right:SetPoint("RIGHT", r.bar, "RIGHT", -4, 0)
            r.name:SetText(e.name)
            r.name:SetTextColor(tr, tg, tb, 1)
            local fill = e.fill or 0
            local rightText = ""
            if e.status == "casting" or e.status == "channeling" then
                local p = e.castDuration and min(1, max(0, (now - (e.startTime or now)) / e.castDuration)) or 0
                fill = e.isChannel and (1 - p) or p
                rightText = ("%.1f"):format(max(0, now - (e.startTime or now)))
                animating = true
                r.right:SetTextColor(tr, tg, tb, 1)
                r.right:SetText(rightText)
            elseif e.status == "failed" or e.status == "interrupted" then
                r.right:SetTextColor(0.86, 0.25, 0.25, 1)
                r.right:SetText(e.status == "failed" and "Failed" or "Interrupted")
            else
                r.right:SetTextColor(tr, tg, tb, 1)
                local t = e.target
                local timeText = (not e.isInstant and e.castDuration) and ("%.1fs"):format(e.castDuration) or nil
                if issecretvalue(t) then
                    if timeText then r.right:SetFormattedText("%s  %s", timeText, t) else r.right:SetText(t) end
                elseif type(t) == "string" and t ~= "" then
                    r.right:SetText(timeText and (timeText .. "  " .. t) or t)
                else
                    r.right:SetText(timeText or "")
                end
            end
            r.bar:SetValue(fill)
            r:Show()
        else
            r:Hide()
        end
    end
    for i = n + 1, #f.rows do f.rows[i]:Hide() end
    SetAnimating(animating)
end

-- OnUpdate path: only fill and elapsed time of running casts (layout, fonts
-- and colors come from PaintBars on events / settings changes)
function DM:AnimateBars()
    local f = SH.barFrame
    if not (f and f:IsShown()) then SetAnimating(false) return end
    local list = DisplayList()
    local now = GetTime()
    local animating = false
    for i = 1, SHDB().maxBars do
        local e = list[i + f.offset]
        local r = f.rows[i]
        if e and r and r:IsShown() and (e.status == "casting" or e.status == "channeling") then
            local p = e.castDuration and min(1, max(0, (now - (e.startTime or now)) / e.castDuration)) or 0
            r.bar:SetValue(e.isChannel and (1 - p) or p)
            r.right:SetFormattedText("%.1f", max(0, now - (e.startTime or now)))
            animating = true
        end
    end
    SetAnimating(animating)
end

function DM:PaintSpellHistory(isNew)
    self:PaintIcons(isNew)
    self:PaintBars()
end

function DM:RefreshSpellHistoryVisibility()
    local db = SHDB()
    local forced = GUI:IsUnlocked() or self:OptionsOpen()
    local hiddenByKey = self.userHidden and self:DB().toggleSpellHistory
    if SH.iconFrame then
        local show = self.enabled and db.iconEnabled and (forced or (not hiddenByKey and not self:HiddenByInstance(db, "iconHide")))
        SH.iconFrame:SetShown(show and true or false)
    end
    if SH.barFrame then
        local show = self.enabled and db.barEnabled and (forced or (not hiddenByKey and not self:HiddenByInstance(db, "barHide")))
        SH.barFrame:SetShown(show and true or false)
    end
end

function DM:RefreshSpellHistory()
    local db = SHDB()
    local on = self.enabled and (db.iconEnabled or db.barEnabled)
    self:SpellHistoryEvents(on and true or false)
    if db.iconEnabled then EnsureIcons() end
    if SH.iconHolder then GUI:SetMoverEnabled(ICON_MOVER, db.iconEnabled and self.enabled) end
    if db.barEnabled then
        local f = EnsureBars()
        local hdrH = db.hideTopBar and 0 or 20
        local h = hdrH + db.maxBars * (db.barHeight + 1)
        f:SetSize(db.barWidth, h)
        GUI:SetMoverSize(BAR_MOVER, db.barWidth, h)
        f.header:SetShown(not db.hideTopBar)
        local hr, hg, hb = DM:ColorOf(self:DB().header.color)
        f.header.bg:SetVertexColor(hr, hg, hb, 1)
        DM:ApplyFont(f.header.title, nil, 11)
        f.header.lock.tex:SetTexture(DM:Icon(db.barLocked and "lock" or "unlock"))
        f.header.lock.tex:SetAlpha(0.6)
        f.bg:SetVertexColor(DM:ColorOf(db.bgColor, db.bgAlpha))
    end
    if SH.barHolder then GUI:SetMoverEnabled(BAR_MOVER, db.barEnabled and self.enabled) end
    self:RefreshSpellHistoryVisibility()
    self:PaintSpellHistory(false)
end

-------------------------------------------------------------------------------
-- Lifecycle hooks (called from DamageMeter.lua)
-------------------------------------------------------------------------------
function DM:SetupExtras()
    self:RefreshTimerFrame()
    self:RefreshSpellHistory()
    if not SH.hooked then
        SH.hooked = true
        local function Vis()
            if not DM.enabled then return end
            DM:RefreshTimerFrame()
            DM:RefreshSpellHistoryVisibility()
            DM:PaintSpellHistory(false)
        end
        GUI:RegisterEvent("PLAYER_ENTERING_WORLD", SH, Vis)
        GUI:RegisterEvent("ZONE_CHANGED_NEW_AREA", SH, Vis)
        GUI:On("UNLOCK_CHANGED", SH, Vis)
    end
end

function DM:ParkExtras()
    self:SpellHistoryEvents(false)
    if TM.frame then TM.frame:Hide() end
    if TM.holder then GUI:SetMoverEnabled(TIMER_MOVER, false) end
    if SH.iconFrame then SH.iconFrame:Hide() end
    if SH.barFrame then SH.barFrame:Hide() end
    if SH.iconHolder then GUI:SetMoverEnabled(ICON_MOVER, false) end
    if SH.barHolder then GUI:SetMoverEnabled(BAR_MOVER, false) end
end
