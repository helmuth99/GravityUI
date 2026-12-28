-------------------------------------------------------------------------------
-- GravityUI - Mythic+: Targeted Spell Bars
-- A movable list of the casts enemy nameplates are running right now, one
-- bar per cast: spell icon, spell name, the cast's target (class colored),
-- countdown, the caster's raid marker and an interruptible / not
-- interruptible color (optionally tinted while your interrupt is ready).
-- Midnight: spell names, times, the interruptible flag and the target are
-- secret in restricted content. They only go into widget setters: fill and
-- countdown run on the cast's duration object (StatusBar:SetTimerDuration,
-- DurationTextBinding - the same as oUF's castbars), colors are folded with
-- C_CurveUtil.EvaluateColorValueFromBoolean (like the nameplate castbars) and
-- a filter whose answer is secret fades its bar (SetAlphaFromBoolean)
-- instead of hiding it. Sorting uses plain end times only; otherwise the
-- bars keep the order the casts started in.
-- Event driven. One shared, throttled OnUpdate runs only while live bars are
-- shown (sanity check; fallback countdown where no duration object exists).
-- Switched off = no frames, no events.
-------------------------------------------------------------------------------
local _, GUI = ...
local MP = GUI:GetModule("MythicPlus")
if not MP then return end

local T = GUI.Theme
local U = GUI.Utils
local Secret, PlainNumber, PlainString, Bool = MP.Secret, MP.PlainNumber, MP.PlainString, MP.Bool
local issecretvalue = issecretvalue or function() return false end
local EV = C_CurveUtil and C_CurveUtil.EvaluateColorValueFromBoolean
local type, pcall, ipairs, pairs = type, pcall, ipairs, pairs

local TS = { rows = {}, entries = {}, seq = 0, shown = 0 }
MP.TS = TS

local RAID_ICONS = "Interface\\TargetingFrame\\UI-RaidTargetingIcons"
local RAID_ICON_FILE = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_%d"
local FALLBACK_ICON = 136243
local MAX_BARS = 15
local TICK_FAST = 0.1       -- fallback countdown (plain times, no duration object)
local TICK_SLOW = 0.5       -- otherwise only the sanity check runs
local CHECK = 1             -- casts that ended without an event are dropped

local function DB() return MP:CastsDB() end

-- unit token -> is a nameplate unit (memo: no pattern match per cast event)
local PLATE_UNIT = setmetatable({}, { __index = function(t, unit)
    local v = unit:find("^nameplate%d") and true or false
    t[unit] = v
    return v
end })

-- a if flag else b; flag may be a secret boolean, a / b may be secret numbers
local function Fold(flag, a, b)
    if type(flag) == "nil" then return b end
    if EV then
        local ok, v = pcall(EV, flag, a, b)
        if ok then return v end
    end
    if issecretvalue(flag) then return b end
    if flag then return a end
    return b
end

-------------------------------------------------------------------------------
-- Your interrupt (for the "interrupt ready" tint)
-------------------------------------------------------------------------------
local function Known(id)
    if IsPlayerSpell then
        local ok, v = pcall(IsPlayerSpell, id)
        if ok and Bool(v) then return true end
    end
    if IsSpellKnown then
        local ok, v = pcall(IsSpellKnown, id, true)     -- pet spells (Spell Lock)
        if ok and Bool(v) then return true end
    end
    return false
end

local function IsMain(KD, id)
    local s = KD.SPELLS[id]
    return (s and s.main) and true or false
end

function TS:UpdateKickSpell()
    self.kickSpell = nil
    local KD = MP.KD
    if not KD then return end
    local _, class = UnitClass("player")
    class = PlainString(class)
    if not class then return end
    local list = {}
    for id, s in pairs(KD.SPELLS) do
        if s.class == class and not s.extra then list[#list + 1] = id end
    end
    for alias, id in pairs(KD.ALIAS) do
        local s = KD.SPELLS[id]
        if s and s.class == class and not s.extra then list[#list + 1] = alias end
    end
    table.sort(list, function(a, b)
        local ma, mb = IsMain(KD, a), IsMain(KD, b)
        if ma ~= mb then return ma end
        return a < b
    end)
    for _, id in ipairs(list) do
        if Known(id) then self.kickSpell = id return end
    end
end

local function KickReady(spell)
    return C_Spell.GetSpellCooldownDuration(spell):IsZero()
end

-- ok, ready (ready may be secret); ok = false: no tint
function TS:KickState()
    if not (DB().kickTint and self.kickSpell and C_Spell and C_Spell.GetSpellCooldownDuration) then return false, nil end
    local ok, ready = pcall(KickReady, self.kickSpell)
    if not ok then return false, nil end
    return true, ready
end

-------------------------------------------------------------------------------
-- Casts
-------------------------------------------------------------------------------
local function Duration(fn, unit)
    if not fn then return nil end
    local ok, d = pcall(fn, unit)
    if ok and type(d) ~= "nil" then return d end
    return nil
end

-- mode, displayName, texture, startMs, endMs, notInterruptible, duration
-- (everything but mode / duration may be secret)
local function ReadCast(unit)
    local ok, name, display, tex, startMs, endMs, _, _, notInt = pcall(UnitCastingInfo, unit)
    if ok and type(name) ~= "nil" then
        return "cast", display, tex, startMs, endMs, notInt, Duration(UnitCastingDuration, unit)
    end
    local okC, cname, cdisplay, ctex, cstart, cend, _, cnotInt, _, empowered = pcall(UnitChannelInfo, unit)
    if okC and type(cname) ~= "nil" then
        -- isEmpowered is never secret; a secret one would count as a channel
        if not issecretvalue(empowered) and empowered == true then
            return "empower", cdisplay, ctex, cstart, cend, cnotInt, Duration(UnitEmpoweredChannelDuration, unit)
        end
        return "channel", cdisplay, ctex, cstart, cend, cnotInt, Duration(UnitChannelDuration, unit)
    end
    return nil
end

local function StillCasting(unit)
    local ok, name = pcall(UnitCastingInfo, unit)
    if ok and type(name) ~= "nil" then return true end
    local okC, cname = pcall(UnitChannelInfo, unit)
    return okC and type(cname) ~= "nil" or false
end

-- fresh: a new cast started (new place in the start order)
function TS:Scan(unit, fresh)
    local e = self.entries[unit]
    if not UnitExists(unit) or not Bool(UnitCanAttack("player", unit), true) then
        if e then self:Remove(unit) end
        return
    end
    local mode, display, tex, startMs, endMs, notInt, dur = ReadCast(unit)
    if not mode then
        if e then self:Remove(unit) end
        return
    end
    if not e then
        e = { unit = unit, ver = 0 }
        self.entries[unit] = e
        fresh = true
    end
    if fresh then
        self.seq = self.seq + 1
        e.seq = self.seq
    end
    e.ver = e.ver + 1
    e.mode, e.display, e.tex, e.notInt, e.dur = mode, display, tex, notInt, dur
    local s, en = PlainNumber(startMs), PlainNumber(endMs)
    e.startT = s and s / 1000 or nil
    e.endT = en and en / 1000 or nil
    -- target (secret name / class; the "display it" flag is plain)
    e.noTarget = false
    if UnitShouldDisplaySpellTargetName then
        local okD, show = pcall(UnitShouldDisplaySpellTargetName, unit)
        if okD and not issecretvalue(show) and show == false then e.noTarget = true end
    end
    e.tName, e.tClass, e.me = nil, nil, nil
    if not e.noTarget then
        local okN, n = pcall(GUI.Compat.SpellTargetName, unit)
        if okN then e.tName = n end
        local okC, c = pcall(UnitSpellTargetClass, unit)
        if okC then e.tClass = c end
    end
    if PlayerIsSpellTarget then
        local okM, me = pcall(PlayerIsSpellTarget, unit)
        if okM then e.me = me end
    end
    self:QueueLayout()
end

function TS:Remove(unit)
    if self.entries[unit] then
        self.entries[unit] = nil
        self:QueueLayout()
    end
end

function TS:ScanAll()
    wipe(self.entries)
    for i = 1, 40 do
        local u = "nameplate" .. i
        if UnitExists(u) then self:Scan(u, true) end
    end
    self:QueueLayout()
end

-------------------------------------------------------------------------------
-- Visible list: filters (plain answers hide, secret answers fade) + order
-------------------------------------------------------------------------------
local function ByEnd(a, b)
    if a.endT ~= b.endT then return a.endT < b.endT end
    return a.seq < b.seq
end
local function BySeq(a, b) return a.seq < b.seq end

function TS:List()
    local db = DB()
    local list, allPlain = {}, true
    for _, e in pairs(self.entries) do
        local keep = true
        if db.onlyInterruptible and not Secret(e.notInt) and e.notInt == true then keep = false end
        -- PlayerIsSpellTarget: false = not on you / no target; nil = API missing (kept)
        if db.onlyMe and not Secret(e.me) and e.me == false then keep = false end
        if keep then
            list[#list + 1] = e
            if not e.endT then allPlain = false end
        end
    end
    table.sort(list, allPlain and ByEnd or BySeq)
    return list
end

local PREVIEW = {
    { spell = "Shadow Bolt Volley", icon = "Interface\\Icons\\Spell_Shadow_ShadowBolt", target = "Thrall", class = "SHAMAN",
      rem = 0.9, dur = 2.5, marker = 8 },
    { spell = "Dark Mending", icon = "Interface\\Icons\\Spell_Holy_FlashHeal", rem = 1.7, dur = 3, marker = 7, kick = true },
    { spell = "Frostbolt", icon = "Interface\\Icons\\Spell_Frost_FrostBolt02", target = "player", rem = 2.2, dur = 3 },
    { spell = "Earthquake", icon = "Interface\\Icons\\Spell_Nature_Earthquake", rem = 3.1, dur = 4, notInt = true, marker = 2 },
    { spell = "Arcane Missiles", icon = "Interface\\Icons\\Spell_Nature_StarFall", target = "Jaina", class = "MAGE",
      rem = 3.8, dur = 5, channel = true },
}

local function PreviewList()
    local out = {}
    for i, p in ipairs(PREVIEW) do out[i] = { preview = p, seq = i, ver = 1 } end
    return out
end

-------------------------------------------------------------------------------
-- Frames (built on first use only)
-------------------------------------------------------------------------------
local formatter
local function Formatter()
    if formatter == nil then
        formatter = false
        if C_StringUtil and C_StringUtil.CreateSecondsFormatter then
            local ok, f = pcall(C_StringUtil.CreateSecondsFormatter)
            if ok and f then
                local A = Enum and Enum.SecondsFormatterAbbreviation
                local I = Enum and Enum.SecondsFormatterInterval
                if A then pcall(f.SetDefaultAbbreviation, f, A.OneLetter) end
                if I then pcall(f.SetMinInterval, f, I.Seconds) end
                pcall(f.SetMillisecondsThreshold, f, 60)
                formatter = f
            end
        end
    end
    return formatter or nil
end

local function NewFS(parent)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(fs, 11)        -- a font before any SetText
    fs:SetWordWrap(false)
    return fs
end

function TS:Build()
    if self.frame then return end
    local holder = GUI:CreateMover(MP.CASTS_MOVER, "Targeted Spells", 240, 130, { "CENTER", "CENTER", 340, 120 })
    if MP.CastsEditTabs then GUI:SetMoverSettings(MP.CASTS_MOVER, MP:CastsEditTabs()) end
    self.holder = holder
    local f = CreateFrame("Frame", "GravityUI_TargetedSpells", UIParent)
    f:SetFrameStrata("MEDIUM")
    f:SetAllPoints(holder)
    f:EnableMouse(false)
    f:Hide()
    self.frame = f
end

function TS:Row(i)
    local r = self.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, self.frame)
    r:EnableMouse(false)
    -- r: "only on me" fade, r.v: "only interruptible" fade (alphas multiply)
    local v = CreateFrame("Frame", nil, r)
    v:SetAllPoints()
    r.v = v
    r.icon = v:CreateTexture(nil, "ARTWORK")
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.bar = CreateFrame("StatusBar", nil, v)
    r.bar:SetMinMaxValues(0, 1)
    r.bar:SetValue(0)
    r.bg = r.bar:CreateTexture(nil, "BACKGROUND")
    r.bg:SetTexture(GUI.Media.tex.white)
    r.bg:SetAllPoints()
    r.edge = CreateFrame("Frame", nil, v)
    r.edge:SetAllPoints()
    r.edge:SetFrameLevel(v:GetFrameLevel() + 3)
    GUI:CreateBackdrop(r.edge)
    GUI:SetBackdropColor(r.edge, 0, 0, 0, 0)
    r.top = CreateFrame("Frame", nil, v)
    r.top:SetAllPoints()
    r.top:SetFrameLevel(v:GetFrameLevel() + 4)
    r.name = NewFS(r.top)
    r.target = NewFS(r.top)
    r.time = NewFS(r.top)
    r.marker = r.top:CreateTexture(nil, "OVERLAY")
    r.marker:Hide()
    if C_DurationUtil and C_DurationUtil.CreateDurationTextBinding then
        local ok, b = pcall(C_DurationUtil.CreateDurationTextBinding)
        if ok and b then
            local fmt = Formatter()
            if fmt then pcall(b.SetFormatter, b, fmt) end
            if pcall(b.SetFontString, b, r.time) then r.binding = b end
        end
    end
    r:Hide()
    self.rows[i] = r
    return r
end

local function Bind(r, on)
    if r.binding and r.bound ~= on then
        r.bound = on
        pcall(r.binding.SetEnabled, r.binding, on)
    end
end

local function StyleRow(r, w, h)
    local db = DB()
    r:SetSize(w, h)
    local iconW = db.showIcon and h or 0
    r.icon:ClearAllPoints()
    r.bar:ClearAllPoints()
    if db.showIcon then
        r.icon:SetSize(h, h)
        r.icon:SetPoint("LEFT", r, "LEFT")
        r.icon:Show()
        r.bar:SetPoint("TOPLEFT", r.icon, "TOPRIGHT")
        r.bar:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT")
    else
        r.icon:Hide()
        r.bar:SetAllPoints(r)
    end
    local tex = (db.texture and db.texture ~= "") and GUI.Media:Statusbar(db.texture) or T:Statusbar()
    r.bar:SetStatusBarTexture(tex)
    local bc = type(db.bgColor) == "table" and db.bgColor or { 0, 0, 0, 0.5 }
    r.bg:SetVertexColor(bc[1] or 0, bc[2] or 0, bc[3] or 0, bc[4] or 0.5)
    if (db.borderSize or 0) > 0 then
        GUI:SetBorderSize(r.edge, db.borderSize)
        local ec = type(db.borderColor) == "table" and db.borderColor or { 0, 0, 0, 1 }
        GUI:SetBorderColor(r.edge, ec[1] or 0, ec[2] or 0, ec[3] or 0, ec[4] or 1)
        r.edge:Show()
    else
        r.edge:Hide()
    end
    -- texts: spell name left, countdown right, target right-aligned before it
    T:ApplyTextFont(r.name, db.name)
    T:ApplyTextFont(r.target, db.target)
    T:ApplyTextFont(r.time, db.timer)
    r.name:ClearAllPoints()
    r.target:ClearAllPoints()
    r.time:ClearAllPoints()
    r.name:SetPoint("LEFT", r.bar, "LEFT", 4, 0)
    r.time:SetPoint("RIGHT", r.bar, "RIGHT", -3, 0)
    if db.showTimer then
        r.target:SetPoint("RIGHT", r.time, "LEFT", -6, 0)
    else
        r.target:SetPoint("RIGHT", r.bar, "RIGHT", -3, 0)
    end
    r.name:SetJustifyH("LEFT")
    r.target:SetJustifyH("RIGHT")
    r.time:SetJustifyH("RIGHT")
    local reserve = db.showTimer and ((db.timer and db.timer.size) or 11) * 3 or 0
    r.time:SetWidth(math.max(10, reserve))
    local avail = math.max(20, w - iconW - 10 - reserve)
    if db.showTarget then
        r.name:SetWidth(math.max(10, avail * 0.56))
        r.target:SetWidth(math.max(10, avail * 0.44 - 6))
    else
        r.name:SetWidth(avail)
    end
    r.target:SetShown(db.showTarget)
    r.time:SetShown(db.showTimer)
    -- marker: outside the row, left of the icon
    local ms = U.Clamp(h - 2, 8, 28)
    r.marker:SetSize(ms, ms)
    r.marker:ClearAllPoints()
    r.marker:SetPoint("RIGHT", r, "LEFT", -3, 0)
    r.ver = nil     -- restyled: the next layout fills it again
end

-------------------------------------------------------------------------------
-- Filling a row
-------------------------------------------------------------------------------
local function ColorRow(r, e, kickOk, kickReady)
    local db = DB()
    local c = db.interruptColor
    local cr, cg, cb = c[1], c[2], c[3]
    if kickOk and type(kickReady) ~= "nil" then
        local k = db.kickColor
        cr, cg, cb = Fold(kickReady, k[1], cr), Fold(kickReady, k[2], cg), Fold(kickReady, k[3], cb)
    end
    local n = db.lockedColor
    cr, cg, cb = Fold(e.notInt, n[1], cr), Fold(e.notInt, n[2], cg), Fold(e.notInt, n[3], cb)
    r.bar:SetStatusBarColor(cr, cg, cb)
end

local function ClassRGB(class)
    if type(class) == "nil" or not C_ClassColor then return 1, 1, 1 end
    local ok, col = pcall(C_ClassColor.GetClassColor, class)
    if ok and type(col) == "table" then
        local okR, r, g, b = pcall(col.GetRGB, col)
        if okR then return r, g, b end
    end
    return 1, 1, 1
end

local function SetMarker(r, index)
    if type(index) == "nil" or not DB().showMarker then r.marker:Hide() return end
    if GUI.is122 then
        -- 12.2: the secret index has no Quantity tag and SetTexture refuses a
        -- secret path: drawn as an inline texture glyph
        -- (71601: GetRaidTargetIndex now carries Index - SetRaidTargetIconTexture
        -- may take it; can be simplified after in-game test)
        GUI.Compat.SetRaidMarker(r.marker, index)
        r.marker:Show()
        return
    end
    if not issecretvalue(index) then
        r.marker:SetTexture(RAID_ICONS)
        r.marker:SetShown(pcall(SetRaidTargetIconTexture, r.marker, index))
        return
    end
    -- secret index: no texcoord math; the single icon file takes it as a string
    local ok = pcall(function()
        r.marker:SetTexture(RAID_ICON_FILE:format(index))
        r.marker:SetTexCoord(0, 1, 0, 1)
    end)
    r.marker:SetShown(ok)
end

local function UnitMarker(unit)
    local ok, idx = pcall(GetRaidTargetIndex, unit)
    if ok then return idx end
    return nil
end

local function FillPreview(r, e)
    local db = DB()
    local p = e.preview
    r.icon:SetTexture(p.icon)
    r.name:SetText(p.spell)
    local tname, tclass = p.target, p.class
    if tname == "player" then
        tname = PlainString(UnitName("player")) or "You"
        local _, cls = UnitClass("player")
        tclass = PlainString(cls)
    end
    r.target:SetText(tname or "")
    if db.targetClass and tclass then
        r.target:SetTextColor(MP.ClassColor(tclass))
    else
        r.target:SetTextColor(1, 1, 1)
    end
    Bind(r, false)
    r.bar:SetMinMaxValues(0, p.dur)
    r.bar:SetValue(p.channel and p.rem or (p.dur - p.rem))
    r.time:SetText(("%.1f"):format(p.rem))
    SetMarker(r, p.marker)
    r:SetAlpha(1)
    r.v:SetAlpha(1)
    ColorRow(r, { notInt = p.notInt or false }, db.kickTint, p.kick or false)
    r.manual = false
end

local function FillLive(r, e, kickOk, kickReady)
    local db = DB()
    if type(e.tex) == "nil" or not pcall(r.icon.SetTexture, r.icon, e.tex) then r.icon:SetTexture(FALLBACK_ICON) end
    if type(e.display) == "nil" or not pcall(r.name.SetText, r.name, e.display) then r.name:SetText("") end
    -- target
    local fs = r.target
    if db.showTarget and not e.noTarget and type(e.tName) ~= "nil" and pcall(fs.SetText, fs, e.tName) then
        if db.targetClass then fs:SetTextColor(ClassRGB(e.tClass)) else fs:SetTextColor(1, 1, 1) end
    else
        fs:SetText("")
    end
    -- fill: the engine runs it from the duration object; plain times as fallback
    local D = Enum and Enum.StatusBarTimerDirection
    local timed = false
    if e.dur and D and r.bar.SetTimerDuration then
        local interp = Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate
        timed = pcall(r.bar.SetTimerDuration, r.bar, e.dur, interp, e.mode == "channel" and D.RemainingTime or D.ElapsedTime)
    end
    local bound = false
    if e.dur and r.binding then
        bound = pcall(r.binding.SetDuration, r.binding, e.dur)
        if bound then r.bound = nil; Bind(r, true) end
    end
    if not bound then
        Bind(r, false)
        r.time:SetText("")
    end
    r.manualBar, r.manualText = not timed, not bound
    r.manual = (r.manualBar or r.manualText) and e.startT ~= nil and e.endT ~= nil
    if not timed and not r.manual then
        r.bar:SetMinMaxValues(0, 1)
        r.bar:SetValue(1)
    end
    SetMarker(r, UnitMarker(e.unit))
    -- secret filter answers: fade instead of hide
    local fade = U.Clamp(tonumber(db.fadeAlpha) or 0.25, 0, 1)
    -- 12.2: PlayerIsSpellTarget carries no Toggle capability (71601):
    -- SetAlphaFromBoolean refuses such a secret, the bar stays fully shown
    -- ("Only on me" can't filter it). Probed once instead of a failing
    -- pcall per row and layout.
    local meOk = true
    if GUI.is122 and db.onlyMe and Secret(e.me) then meOk = GUI.Compat.Takes("PlayerIsSpellTarget", "Toggle", e.me) end
    if not (db.onlyMe and Secret(e.me) and meOk and pcall(r.SetAlphaFromBoolean, r, e.me, 1, fade)) then r:SetAlpha(1) end
    if not (db.onlyInterruptible and Secret(e.notInt) and pcall(r.v.SetAlphaFromBoolean, r.v, e.notInt, fade, 1)) then
        r.v:SetAlpha(1)
    end
    ColorRow(r, e, kickOk, kickReady)
end

local function TimeText(rem)
    if rem < 0 then rem = 0 end
    if rem < 10 then return ("%.1f"):format(rem) end
    return tostring(math.ceil(rem))
end

-- fallback for clients without duration objects (plain times only)
local function UpdateManual(r, e, now)
    local total = e.endT - e.startT
    if total <= 0 then return end
    local rem = e.endT - now
    if rem < 0 then rem = 0 end
    if r.manualBar then
        r.bar:SetMinMaxValues(0, total)
        r.bar:SetValue(e.mode == "channel" and rem or (total - rem))
    end
    if r.manualText then
        local txt = TimeText(rem)
        if r.lastTime ~= txt then
            r.lastTime = txt
            r.time:SetText(txt)
        end
    end
end

-------------------------------------------------------------------------------
-- Layout (coalesced: every cast event of one frame -> one pass)
-------------------------------------------------------------------------------
local function LayoutLater() TS:Layout() end

function TS:QueueLayout()
    if self.layoutQueued or not self.frame then return end
    self.layoutQueued = true
    C_Timer.After(0, LayoutLater)
end

function TS:Layout()
    self.layoutQueued = false
    local f = self.frame
    if not f then return end
    local db = DB()
    local w, h, sp = db.width, db.height, db.spacing
    local max = U.Clamp(math.floor(tonumber(db.maxBars) or 6), 1, MAX_BARS)
    local holderH = h * max + sp * (max - 1)
    if w ~= self.hw or holderH ~= self.hh then
        self.hw, self.hh = w, holderH
        GUI:SetMoverSize(MP.CASTS_MOVER, w, holderH)
    end
    local active = f:IsShown() and (self.preview or self.live)
    local list = (not active and {}) or (self.preview and PreviewList()) or self:List()
    local kickOk, kickReady = self:KickState()
    local n = math.min(#list, max)
    local restyle = self.styleDirty
    self.styleDirty = false
    local manual = false
    for i = 1, n do
        local r = self:Row(i)
        local e = list[i]
        if restyle or not r.styled then
            StyleRow(r, w, h)
            r.styled = true
        end
        r:ClearAllPoints()
        if db.growUp then
            r:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, (i - 1) * (h + sp))
        else
            r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(i - 1) * (h + sp))
        end
        if r.entry ~= e or r.ver ~= e.ver then
            r.entry, r.ver, r.lastTime = e, e.ver, nil
            if e.preview then FillPreview(r, e) else FillLive(r, e, kickOk, kickReady) end
        end
        manual = manual or r.manual
        r:Show()
    end
    for i = n + 1, #self.rows do
        local r = self.rows[i]
        r.entry, r.ver, r.manual = nil, nil, false
        Bind(r, false)
        r:Hide()
    end
    if restyle then
        for i = n + 1, #self.rows do self.rows[i].styled = false end
    end
    self.shown = n
    self:SetTicking(self.live and not self.preview and n > 0, manual)
end

-- marker / kick tint changes: only the shown rows, no reorder
function TS:RefreshMarkers()
    for i = 1, self.shown do
        local r = self.rows[i]
        local e = r and r.entry
        if e and not e.preview then SetMarker(r, UnitMarker(e.unit)) end
    end
end

local recolorPending = false
local function FlushRecolor()
    recolorPending = false
    if TS.shown == 0 or TS.preview then return end
    local ok, ready = TS:KickState()
    for i = 1, TS.shown do
        local r = TS.rows[i]
        if r and r.entry and not r.entry.preview then ColorRow(r, r.entry, ok, ready) end
    end
end

function TS:QueueRecolor()
    if recolorPending or self.shown == 0 then return end
    recolorPending = true
    C_Timer.After(0.05, FlushRecolor)
end

-------------------------------------------------------------------------------
-- The one shared OnUpdate (only while live bars are shown)
-------------------------------------------------------------------------------
local acc, chk = 0, 0
local function OnFrameUpdate(_, elapsed)
    acc = acc + elapsed
    if acc < TS.tickRate then return end
    local dt = acc
    acc = 0
    TS:Tick(dt)
end

function TS:SetTicking(on, fast)
    self.tickRate = fast and TICK_FAST or TICK_SLOW
    on = on and true or false
    if self.frame and self.ticking ~= on then
        self.ticking = on
        acc, chk = 0, 0
        self.frame:SetScript("OnUpdate", on and OnFrameUpdate or nil)
    end
end

function TS:Tick(dt)
    local now = GetTime()
    for i = 1, self.shown do
        local r = self.rows[i]
        local e = r and r.entry
        if e and r.manual and not e.preview then UpdateManual(r, e, now) end
    end
    chk = chk + dt
    if chk >= CHECK then
        chk = 0
        for unit in pairs(self.entries) do
            if not StillCasting(unit) then self:Remove(unit) end
        end
    end
end

-------------------------------------------------------------------------------
-- Events (own frame, created on first live use)
-------------------------------------------------------------------------------
-- true = a new cast starts, false = the cast changed / ended
local CAST_EVENTS = {
    UNIT_SPELLCAST_START = true, UNIT_SPELLCAST_CHANNEL_START = true, UNIT_SPELLCAST_EMPOWER_START = true,
    UNIT_SPELLCAST_STOP = false, UNIT_SPELLCAST_CHANNEL_STOP = false, UNIT_SPELLCAST_EMPOWER_STOP = false,
    UNIT_SPELLCAST_DELAYED = false, UNIT_SPELLCAST_CHANNEL_UPDATE = false, UNIT_SPELLCAST_EMPOWER_UPDATE = false,
    UNIT_SPELLCAST_INTERRUPTED = false, UNIT_SPELLCAST_FAILED = false,
    UNIT_SPELLCAST_INTERRUPTIBLE = false, UNIT_SPELLCAST_NOT_INTERRUPTIBLE = false,
}
local BASE_EVENTS = { "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "RAID_TARGET_UPDATE" }
local KICK_EVENTS = { "SPELL_UPDATE_COOLDOWN", "SPELLS_CHANGED", "PLAYER_SPECIALIZATION_CHANGED" }

local function OnEvent(_, event, unit)
    local fresh = CAST_EVENTS[event]
    if fresh ~= nil then
        if type(unit) == "string" and PLATE_UNIT[unit] then TS:Scan(unit, fresh) end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        if type(unit) == "string" then TS:Scan(unit, true) end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        if type(unit) == "string" then TS:Remove(unit) end
    elseif event == "RAID_TARGET_UPDATE" then
        TS:RefreshMarkers()
    elseif event == "SPELL_UPDATE_COOLDOWN" then
        TS:QueueRecolor()
    elseif event == "SPELLS_CHANGED" or event == "PLAYER_SPECIALIZATION_CHANGED" then
        if event == "SPELLS_CHANGED" or unit == "player" or unit == nil then
            TS:UpdateKickSpell()
            TS:QueueRecolor()
        end
    end
end

local function SetEventList(frame, list, on)
    for _, e in ipairs(list) do
        if on then pcall(frame.RegisterEvent, frame, e) else frame:UnregisterEvent(e) end
    end
end

function TS:SetLive(on, kick)
    on = on and true or false
    kick = (on and kick) and true or false
    if on and not self.ev then
        self.ev = CreateFrame("Frame")
        self.ev:SetScript("OnEvent", OnEvent)
    end
    local ev = self.ev
    if ev and self.kickEvents ~= kick then
        self.kickEvents = kick
        SetEventList(ev, KICK_EVENTS, kick)
        if kick then self:UpdateKickSpell() end
    end
    if on == (self.live or false) then return end
    self.live = on
    if on then
        for e in pairs(CAST_EVENTS) do pcall(ev.RegisterEvent, ev, e) end
        SetEventList(ev, BASE_EVENTS, true)
        self:ScanAll()
    else
        if ev then
            for e in pairs(CAST_EVENTS) do ev:UnregisterEvent(e) end
            SetEventList(ev, BASE_EVENTS, false)
        end
        wipe(self.entries)
    end
end

-------------------------------------------------------------------------------
-- Visibility / lifecycle
-------------------------------------------------------------------------------
function TS:Wanted()
    return MP:IsEnabled() and DB().enabled and true or false
end

-- "mythic" = Mythic / Mythic+ only, "dungeon" = every dungeon, "all" = everywhere
function TS:Allowed()
    local where = DB().where
    if where == "all" then return true end
    local b = MP:Bucket()
    if where == "mythic" then return b == "mythic" end
    return b == "mythic" or b == "dungeon"
end

local function OnZone()
    C_Timer.After(0.5, function() if MP:IsEnabled() then TS:Refresh() end end)
end
local ZONE_EVENTS = { PLAYER_ENTERING_WORLD = OnZone, ZONE_CHANGED_NEW_AREA = OnZone,
                      CHALLENGE_MODE_START = OnZone, CHALLENGE_MODE_COMPLETED = OnZone }

function TS:Refresh()
    if not self:Wanted() then
        self:Shutdown()
        return
    end
    self:Build()
    GUI:SetMoverEnabled(MP.CASTS_MOVER, true)
    MP:SetEvents(TS, ZONE_EVENTS)
    local preview = MP:PreviewCasts()
    local live = not preview and self:Allowed()
    local filtered = MP:Filtered(MP.CASTS_MOVER)
    if (self.preview or false) ~= (preview or false) then
        for _, r in ipairs(self.rows) do r.entry, r.ver = nil, nil end
    end
    self.preview = preview
    self:SetLive(live, DB().kickTint)
    self.styleDirty = true
    for _, r in ipairs(self.rows) do r.ver = nil end
    if (preview or live) and not filtered then
        self.frame:Show()
    else
        self.frame:Hide()
    end
    self:Layout()
end

function TS:Shutdown()
    self:SetLive(false, false)
    MP:SetEvents(TS, nil)
    self.preview = false
    if self.frame then
        self.frame:Hide()
        self:Layout()           -- hides the rows, stops the OnUpdate
    end
    GUI:SetMoverEnabled(MP.CASTS_MOVER, false)
end

function TS:Enable() end   -- frames are built by Refresh once the feature is on

function TS:Disable()
    self:Shutdown()
end
