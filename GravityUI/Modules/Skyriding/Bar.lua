-------------------------------------------------------------------------------
-- GravityUI - Skyriding: HUD frames, layout and painting
--   Column (top -> bottom): [Second Wind dots] [speed bar, top] charges
--   [Second Wind bar] [speed bar, bottom]; ability icons beside it.
--   The column is the Edit Mode element; its size follows the settings only
--   (rows reserve their space even while their data is missing), so the
--   position never jumps.
--   Pips: every pip i is a StatusBar over i-1 .. i fed with the same value,
--   so the game fills them from plain or secret counts alike. Below each
--   main bar sits a recharge bar fed with "charges + progress" (plain values
--   only); for secret counts a thin strip along the row runs from the
--   recharge's duration object instead.
-------------------------------------------------------------------------------
local _, GUI = ...
local SR = GUI:GetModule("Skyriding")
if not SR then return end

local T = GUI.Theme
local U = GUI.Utils
local issecretvalue = issecretvalue or function() return false end
local Plain = SR.Plain
local pcall, floor, max, min, abs, sin = pcall, math.floor, math.max, math.min, math.abs, math.sin

local B = {}
SR.Bar = B

local function DB() return SR:DB() end

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function TextureFile(name)
    if name == "Solid" then return GUI.Media.tex.white end
    if name and name ~= "" then return GUI.Media:Statusbar(name) end
    return T:Statusbar()
end
B.TextureFile = TextureFile

local function Snap(frame, v)
    local px = GUI:Pixel(frame)
    return floor(v / px + 0.5) * px
end

local function Interp(on)
    local I = Enum and Enum.StatusBarInterpolation
    if not I or not I.ExponentialEaseOut then return nil end
    return on and I.ExponentialEaseOut or I.Immediate
end

local function Color(c, fallback)
    c = c or fallback or { 1, 1, 1, 1 }
    return c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1
end

-- fill color of a row: accent or its own color (alpha from the color)
local function FillColor(cfg)
    local _, _, _, a = Color(cfg.color)
    if cfg.useAccent then
        local r, g, b = T:Accent()
        return r, g, b, a
    end
    return Color(cfg.color)
end

local function RechargeColor(cfg)
    local _, _, _, a = Color(cfg.rechargeColor)
    if cfg.useAccent then
        local r, g, b = T:Accent()
        r, g, b = U.Shade(r, g, b, 0.35)
        return r, g, b, a
    end
    return Color(cfg.rechargeColor)
end

local function NewSB(parent, level)
    local sb = CreateFrame("StatusBar", nil, parent)
    sb:SetStatusBarTexture(GUI.Media.tex.white)
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(0)
    if level then sb:SetFrameLevel(level) end
    return sb
end

local function NewFS(parent)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(fs, 11, "OUTLINE")   -- a font before any SetText
    fs:SetWordWrap(false)
    return fs
end

-- secret-safe formatted text
local function SetFmt(fs, fmt, ...)
    local ok = pcall(fs.SetFormattedText, fs, fmt, ...)
    if not ok then fs:SetText("") end
end

-------------------------------------------------------------------------------
-- Rows (charges / Second Wind)
-------------------------------------------------------------------------------
local function NewRow(parent)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(10, 10)
    GUI:CreateBackdrop(box)
    local over = CreateFrame("Frame", nil, box)
    over:SetAllPoints(box)
    over:SetFrameLevel(box:GetFrameLevel() + 6)
    local strip = NewSB(over, over:GetFrameLevel() + 1)
    strip:Hide()
    local flash = over:CreateTexture(nil, "OVERLAY", nil, 7)
    flash:SetTexture(GUI.Media.tex.white)
    flash:SetBlendMode("ADD")
    flash:SetAlpha(0)
    local ag = flash:CreateAnimationGroup()
    local a1 = ag:CreateAnimation("Alpha")
    a1:SetFromAlpha(0); a1:SetToAlpha(0.6); a1:SetDuration(0.08); a1:SetOrder(1)
    local a2 = ag:CreateAnimation("Alpha")
    a2:SetFromAlpha(0.6); a2:SetToAlpha(0); a2:SetDuration(0.3); a2:SetOrder(2)
    ag:SetScript("OnFinished", function() flash:SetAlpha(0) end)
    return { box = box, over = over, strip = strip, flash = flash, flashAnim = ag, pips = {}, marks = {}, n = 0 }
end

local function RowPip(row, i)
    local p = row.pips[i]
    if p then return p end
    local f = CreateFrame("Frame", nil, row.box)
    f:SetFrameLevel(row.box:GetFrameLevel() + 1)
    GUI:CreateBackdrop(f)
    local rc = NewSB(f, f:GetFrameLevel() + 1)
    local sb = NewSB(f, f:GetFrameLevel() + 2)
    rc:SetMinMaxValues(i - 1, i)
    sb:SetMinMaxValues(i - 1, i)
    p = { frame = f, rc = rc, sb = sb }
    row.pips[i] = p
    return p
end

local function RowMark(row, i)
    local m = row.marks[i]
    if not m then
        m = row.over:CreateTexture(nil, "OVERLAY", nil, 3)
        m:SetTexture(GUI.Media.tex.white)
        row.marks[i] = m
    end
    return m
end

-- opts: n, w, h, round, spacing, tex, fill{r,g,b,a}, rc{r,g,b,a}, bg{r,g,b,a},
--       border, borderColor, markers, markerSize, markerColor
local function ConfigureRow(row, o)
    local box = row.box
    local n = max(1, o.n)
    row.n, row.opts = n, o
    row.lastCur, row.lastRc, row.armed = nil, nil, nil
    local px = GUI:Pixel(box)
    local continuous = (o.spacing or 0) <= 0 and not o.round
    local bsz = o.border or 0
    local tex = o.round and GUI.Media.tex.circle or o.tex
    local bgTex = o.round and GUI.Media.tex.circle or GUI.Media.tex.white

    -- the row box: one background + border for the continuous bar
    local bd = GUI:GetBackdrop(box)
    if continuous then
        GUI:SetBackdropColor(box, o.bg[1], o.bg[2], o.bg[3], o.bg[4])
        GUI:SetBorderSize(box, bsz)
        GUI:SetBorderColor(box, o.borderColor[1], o.borderColor[2], o.borderColor[3], o.borderColor[4])
    else
        GUI:SetBackdropColor(box, 0, 0, 0, 0)
        GUI:SetBorderSize(box, 0)
    end
    if bd then bd.bg:SetTexture(GUI.Media.tex.white) end

    local inset = continuous and bsz * px or 0
    local spacing = continuous and 0 or (o.spacing or 0)
    local areaW = o.w - inset * 2
    local pipW = (areaW - spacing * (n - 1)) / n
    local pipH = o.h - inset * 2
    for i = 1, max(n, #row.pips) do
        local p = (i <= n) and RowPip(row, i) or row.pips[i]
        if i <= n then
            local x = inset + (i - 1) * (pipW + spacing)
            local x1 = Snap(box, x)
            local x2 = Snap(box, x + pipW)
            p.frame:ClearAllPoints()
            p.frame:SetPoint("TOPLEFT", box, "TOPLEFT", x1, -inset)
            p.frame:SetSize(max(px, x2 - x1), max(px, pipH))
            local pd = GUI:GetBackdrop(p.frame)
            local pin = 0
            if continuous then
                GUI:SetBackdropColor(p.frame, 0, 0, 0, 0)
                GUI:SetBorderSize(p.frame, 0)
            else
                GUI:SetBackdropColor(p.frame, o.bg[1], o.bg[2], o.bg[3], o.bg[4])
                local pb = o.round and 0 or bsz
                GUI:SetBorderSize(p.frame, pb)
                if pb > 0 then
                    GUI:SetBorderColor(p.frame, o.borderColor[1], o.borderColor[2], o.borderColor[3], o.borderColor[4])
                end
                pin = pb * px
            end
            if pd then pd.bg:SetTexture(bgTex) end
            for _, bar in ipairs({ p.rc, p.sb }) do
                bar:SetStatusBarTexture(tex)
                bar:ClearAllPoints()
                bar:SetPoint("TOPLEFT", p.frame, "TOPLEFT", pin, -pin)
                bar:SetPoint("BOTTOMRIGHT", p.frame, "BOTTOMRIGHT", -pin, pin)
            end
            p.sb:SetStatusBarColor(o.fill[1], o.fill[2], o.fill[3], o.fill[4])
            p.rc:SetStatusBarColor(o.rc[1], o.rc[2], o.rc[3], o.rc[4])
            p.rc:SetShown(o.recharge and true or false)
            p.frame:Show()
        elseif p then
            p.frame:Hide()
        end
    end

    -- markers between the pips of the continuous bar
    local nm = 0
    if continuous and o.markers and n > 1 then
        local mw = max(1, o.markerSize or 1) * px
        local mc = o.markerColor
        for i = 1, n - 1 do
            local m = RowMark(row, i)
            m:ClearAllPoints()
            m:SetPoint("TOPLEFT", box, "TOPLEFT", Snap(box, inset + i * pipW - mw / 2), -inset)
            m:SetSize(mw, max(px, pipH))
            m:SetVertexColor(mc[1], mc[2], mc[3], mc[4])
            m:Show()
        end
        nm = n - 1
    end
    for i = nm + 1, #row.marks do row.marks[i]:Hide() end

    -- strip for the secret-count recharge
    local s = row.strip
    s:ClearAllPoints()
    s:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", inset, inset)
    s:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -inset, inset)
    s:SetHeight(max(px * 2, Snap(box, pipH * 0.25)))
    s:SetStatusBarTexture(tex)
    s:SetStatusBarColor(o.rc[1], o.rc[2], o.rc[3], max(0.8, o.rc[4]))
    s:Hide()
end

local function Flash(row, i)
    local p = row.pips[i]
    if not p or not row.opts or not row.opts.flash then return end
    row.flash:ClearAllPoints()
    row.flash:SetAllPoints(p.frame)
    local c = row.opts.fill
    row.flash:SetVertexColor(c[1], c[2], c[3], 1)
    row.flashAnim:Stop()
    row.flashAnim:Play()
end

-- main values (on change) + flash / sound on a gained charge
local function PaintRowValue(row, d, smooth, sound)
    if row.n == 0 then return end
    if d and d.secret then
        if GUI.is122 then
            -- 12.2: StatusBar:SetValue takes a secret only with the Quantity tag
            -- and SpellChargeInfo.currentCharges carries none: the pips stay
            -- empty, the count text and the recharge strip show the state
            -- (71601: currentCharges now Scalar - can be simplified after
            -- in-game test)
            for i = 1, row.n do
                local p = row.pips[i]
                p.sb:SetValue(0)
                p.rc:SetValue(0)
            end
            row.lastCur, row.lastRc = nil, nil
            return
        end
        local cur = d.cur   -- secret: only handed to the status bars
        for i = 1, row.n do
            local p = row.pips[i]
            p.sb:SetValue(cur)
            p.rc:SetValue(cur)
        end
        row.lastCur, row.lastRc = nil, nil
        return
    end
    local cur = d and d.cur or 0
    if cur == row.lastCur then return end
    local last = row.lastCur
    local interp = (last ~= nil) and Interp(smooth) or nil
    for i = 1, row.n do
        local sb = row.pips[i].sb
        if interp then sb:SetValue(cur, interp) else sb:SetValue(cur) end
    end
    if last ~= nil and cur > last then
        Flash(row, floor(cur))
        if sound and SOUNDKIT and SOUNDKIT.UI_DRAGONRIDING_FULL_NODE then
            PlaySound(SOUNDKIT.UI_DRAGONRIDING_FULL_NODE)
        end
    end
    row.lastCur = cur
end

-- recharge part: plain -> "cur + progress" on the recharge bars (per tick);
-- secret -> the strip runs from the duration object (armed on data reads)
local function PaintRowRecharge(row, d, now, arm)
    local o = row.opts
    if row.n == 0 or not o then return end
    if not o.recharge or not d then
        row.strip:Hide()
        if row.lastRc ~= -1 then
            for i = 1, row.n do row.pips[i].rc:SetValue(0) end
            row.lastRc = -1
        end
        return
    end
    if d.secret then
        if arm then
            local dur = SR.ChargeDuration(d.spell)
            local D = Enum and Enum.StatusBarTimerDirection
            local s = row.strip
            if dur and s.SetTimerDuration and pcall(s.SetTimerDuration, s, dur, nil, D and D.ElapsedTime) then
                s:Show()
            else
                s:Hide()
            end
        end
        return
    end
    row.strip:Hide()
    local progress = d.sample or SR.Progress(d, now)
    local v = d.cur + progress
    if v ~= row.lastRc then
        for i = 1, row.n do row.pips[i].rc:SetValue(v) end
        row.lastRc = v
    end
    -- soft pulse on the charging pip
    local p = row.pips[floor(d.cur) + 1]
    if p and progress > 0 and o.pulse then
        local c = o.rc
        p.rc:SetStatusBarColor(c[1], c[2], c[3], c[4] * (0.7 + 0.3 * sin(now * 4)))
    end
end

-------------------------------------------------------------------------------
-- Build
-------------------------------------------------------------------------------
local ABILITIES = {
    { key = "whirling",   spell = SR.SPELL.WHIRLING },
    { key = "aerialHalt", spell = SR.SPELL.AERIAL_HALT },
}
B.ABILITIES = ABILITIES

local function NewIcon(parent)
    local b = CreateFrame("Frame", nil, parent)
    b:EnableMouse(false)
    GUI:CreateBackdrop(b)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetDrawEdge(false)
    b.cd:SetDrawBling(false)
    b.cd:SetAllPoints(b.tex)
    return b
end

function B:Build()
    if self.frame then return end
    self.holder = GUI:CreateMover(SR.MOVER, "Skyriding", 250, 20, { "CENTER", "CENTER", 0, -180 })
    if SR.EditTabs then GUI:SetMoverSettings(SR.MOVER, SR:EditTabs()) end
    local f = CreateFrame("Frame", "GravityUI_Skyriding", UIParent)
    f:SetFrameStrata("MEDIUM")
    f:SetPoint("CENTER", self.holder, "CENTER")
    f:SetSize(250, 20)
    f:EnableMouse(false)
    f:SetAlpha(0)
    f:Hide()
    self.frame = f

    self.charges = NewRow(f)
    self.sw = NewRow(f)

    local sp = CreateFrame("Frame", nil, f)
    GUI:CreateBackdrop(sp)
    sp.bar = NewSB(sp, sp:GetFrameLevel() + 1)
    sp.tick = sp.bar:CreateTexture(nil, "OVERLAY", nil, 3)
    sp.tick:SetTexture(GUI.Media.tex.white)
    self.speed = sp

    local texts = CreateFrame("Frame", nil, f)
    texts:SetAllPoints(f)
    texts:SetFrameLevel(f:GetFrameLevel() + 20)
    self.textLayer = texts
    self.chargesText = NewFS(texts)
    self.speedText = NewFS(texts)
    self.swText = NewFS(texts)

    self.icons = {}
    for i, a in ipairs(ABILITIES) do
        local icon = NewIcon(f)
        icon.spell = a.spell
        icon.key = a.key
        icon.tex:SetTexture(C_Spell and C_Spell.GetSpellTexture and SR.SafeCall(C_Spell.GetSpellTexture, a.spell) or 134400)
        icon:Hide()
        self.icons[i] = icon
    end
    self.smoothed = 0
end

-------------------------------------------------------------------------------
-- Layout + style (every settings change)
-------------------------------------------------------------------------------
-- sample data in preview (real data while actually skyriding)
local function Data(kind)
    if SR:InPreview() and not SR.state.gliding then return SR.SAMPLE[kind] end
    return SR.data[kind]
end

function B:Count(kind)
    local d = Data(kind)
    if d and Plain(d.max) then return d.max end
    return kind == "sw" and SR.DEFAULT_SECOND_WIND or SR.DEFAULT_CHARGES
end

function B:Layout()
    local f = self.frame
    if not f then return end
    local db = DB()
    local px = GUI:Pixel(f)
    local W = Snap(f, max(40, db.width or 250))
    local gap = Snap(f, max(0, db.gap or 0))
    local tex = TextureFile(db.texture)
    local bsz = db.border.size or 0
    local bc = db.border.color or { 0, 0, 0, 1 }
    local swdb, spdb = db.secondWind, db.speed

    -- rows of the column, top to bottom
    local rows = {}
    local function Add(kind, h, w) rows[#rows + 1] = { kind = kind, h = Snap(f, max(px, h)), w = w } end
    local nCh, nSW = self:Count("charges"), self:Count("sw")
    local dot = Snap(f, max(2, swdb.pipSize or 6))
    local dotGap = Snap(f, max(1, dot * 2 / 3))
    if swdb.mode == "PIPS" then Add("sw", dot, nSW * dot + (nSW - 1) * dotGap) end
    if spdb.bar and spdb.barPos == "TOP" then Add("speed", spdb.barHeight) end
    Add("charges", db.charges.height)
    if swdb.mode == "MINIBAR" then Add("sw", swdb.height) end
    if spdb.bar and spdb.barPos ~= "TOP" then Add("speed", spdb.barHeight) end

    local y = 0
    local placed = {}
    for i, r in ipairs(rows) do
        local frame = (r.kind == "speed" and self.speed) or self[r.kind].box
        local w = r.w or W
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", f, "TOPLEFT", Snap(f, (W - w) / 2), -y)
        frame:SetSize(w, r.h)
        frame:Show()
        placed[r.kind] = r
        y = y + r.h + (i < #rows and gap or 0)
    end
    local H = max(px, y)
    self.columnH = H
    f:SetSize(W, H)
    if W ~= self.mw or H ~= self.mh then
        self.mw, self.mh = W, H
        GUI:SetMoverSize(SR.MOVER, W, H)
    end

    -- charges
    local cdb = db.charges
    local bg = db.bgColor
    local r = placed.charges
    ConfigureRow(self.charges, {
        n = nCh, w = W, h = r.h, spacing = cdb.spacing, tex = tex,
        fill = { FillColor(cdb) }, rc = { RechargeColor(cdb) }, bg = bg,
        border = bsz, borderColor = bc, recharge = cdb.recharge, pulse = cdb.pulse,
        markers = cdb.markers, markerSize = cdb.markerSize, markerColor = cdb.markerColor or { 0, 0, 0, 0.5 },
        flash = cdb.flash,
    })

    -- Second Wind
    r = placed.sw
    if r then
        local round = swdb.mode == "PIPS"
        ConfigureRow(self.sw, {
            n = nSW, w = r.w or W, h = r.h, spacing = round and dotGap or cdb.spacing, round = round, tex = tex,
            fill = { FillColor(swdb) }, rc = { RechargeColor(swdb) }, bg = swdb.bgColor or bg,
            border = bsz, borderColor = bc, recharge = true, pulse = cdb.pulse,
            markers = cdb.markers, markerSize = cdb.markerSize, markerColor = cdb.markerColor or { 0, 0, 0, 0.5 },
            flash = cdb.flash,
        })
    else
        self.sw.box:Hide()
        self.sw.n = 0
    end

    -- speed bar
    local sp = self.speed
    if placed.speed then
        GUI:SetBackdropColor(sp, bg[1], bg[2], bg[3], bg[4])
        GUI:SetBorderSize(sp, bsz)
        GUI:SetBorderColor(sp, bc[1], bc[2], bc[3], bc[4])
        local inset = bsz * px
        sp.bar:ClearAllPoints()
        sp.bar:SetPoint("TOPLEFT", sp, "TOPLEFT", inset, -inset)
        sp.bar:SetPoint("BOTTOMRIGHT", sp, "BOTTOMRIGHT", -inset, inset)
        sp.bar:SetStatusBarTexture(tex)
        local maxRaw = max(1, (spdb.maxSpeed or 1200) / 100 * SR.BASE_SPEED)
        sp.bar:SetMinMaxValues(0, maxRaw)
        self.maxRaw = maxRaw
        local frac = (spdb.thrillThreshold or 789) / max(1, spdb.maxSpeed or 1200)
        if spdb.tick and spdb.thrill and frac > 0 and frac < 1 then
            local barW = W - inset * 2
            sp.tick:ClearAllPoints()
            sp.tick:SetPoint("TOPLEFT", sp.bar, "TOPLEFT", Snap(f, barW * frac), 0)
            sp.tick:SetPoint("BOTTOMLEFT", sp.bar, "BOTTOMLEFT", Snap(f, barW * frac), 0)
            sp.tick:SetWidth(px)
            sp.tick:SetVertexColor(1, 1, 1, 0.6)
            sp.tick:Show()
        else
            sp.tick:Hide()
        end
    else
        sp:Hide()
    end
    self.speedShown = placed.speed and true or false

    -- texts
    local t = db.texts
    local fs = self.chargesText
    T:ApplyTextFont(fs, t.charges, nil, "OUTLINE")
    fs:SetTextColor(Color(t.charges.color))
    fs:ClearAllPoints()
    fs:SetPoint(t.charges.point or "LEFT", self.charges.box, t.charges.point or "LEFT", t.charges.x or 0, t.charges.y or 0)
    fs:SetShown(t.charges.show and true or false)

    fs = self.speedText
    T:ApplyTextFont(fs, t.speed, nil, "OUTLINE")
    local anchor = (self.speedShown and t.speed.onBar) and sp or self.charges.box
    fs:ClearAllPoints()
    fs:SetPoint(t.speed.point or "RIGHT", anchor, t.speed.point or "RIGHT", t.speed.x or 0, t.speed.y or 0)
    fs:SetShown(t.speed.show and true or false)

    fs = self.swText
    T:ApplyTextFont(fs, t.secondWind, nil, "OUTLINE")
    fs:ClearAllPoints()
    fs:SetPoint("TOP", f, "BOTTOM", t.secondWind.x or 0, t.secondWind.y or -2)
    fs:SetShown(swdb.mode == "TEXT")

    -- ability icons
    local adb = db.abilities
    local size = Snap(f, (adb.size and adb.size > 0) and adb.size or H)
    local sgap = Snap(f, adb.spacing or 2)
    local left = adb.side == "LEFT"
    local prev
    for _, icon in ipairs(self.icons) do
        local on = adb.show and adb[icon.key] and true or false
        if on then
            icon:ClearAllPoints()
            icon:SetSize(size, size)
            if prev then
                icon:SetPoint(left and "RIGHT" or "LEFT", prev, left and "LEFT" or "RIGHT", left and -sgap or sgap, 0)
            else
                icon:SetPoint(left and "RIGHT" or "LEFT", f, left and "LEFT" or "RIGHT", left and -sgap or sgap, 0)
            end
            GUI:SetBackdropColor(icon, 0, 0, 0, 0.6)
            GUI:SetBorderSize(icon, bsz)
            GUI:SetBorderColor(icon, bc[1], bc[2], bc[3], bc[4])
            local inset = bsz * px
            icon.tex:ClearAllPoints()
            icon.tex:SetPoint("TOPLEFT", icon, "TOPLEFT", inset, -inset)
            icon.tex:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -inset, inset)
            local tc = t.cooldown
            icon.cd:SetHideCountdownNumbers(not tc.show)
            local cfs = icon.cd.GetCountdownFontString and icon.cd:GetCountdownFontString()
            if cfs then
                T:ApplyTextFont(cfs, tc, nil, "OUTLINE")
                cfs:SetTextColor(Color(tc.color))
                cfs:ClearAllPoints()
                cfs:SetPoint(tc.point or "CENTER", icon, tc.point or "CENTER", tc.x or 0, tc.y or 0)
            end
            icon:Show()
            prev = icon
        else
            icon:Hide()
        end
    end
    self.layoutCounts = { charges = nCh, sw = nSW }
end

-------------------------------------------------------------------------------
-- Painting
-------------------------------------------------------------------------------
-- the pip count changed (talents / first read): lay out again
function B:CheckCounts()
    local lc = self.layoutCounts
    if not lc then return end
    if lc.charges ~= self:Count("charges") or lc.sw ~= self:Count("sw") then self:Layout() end
end

function B:PaintCharges()
    if not self.frame then return end
    self:CheckCounts()
    local db = DB()
    local now = GetTime()
    local d = Data("charges")
    PaintRowValue(self.charges, d, db.charges.smooth, db.charges.sound)
    PaintRowRecharge(self.charges, d, now, true)

    local t = db.texts.charges
    local fs = self.chargesText
    if t.show then
        if not d then
            fs:SetText("")
        elseif t.format == "FRACTION" then
            SetFmt(fs, "%d/%d", d.cur, d.max)
        else
            SetFmt(fs, "%d", d.cur)
        end
    end

    -- Second Wind
    local sw = Data("sw")
    local mode = db.secondWind.mode
    if mode == "MINIBAR" or mode == "PIPS" then
        self.sw.box:SetShown(sw ~= nil)
        if sw then
            PaintRowValue(self.sw, sw, db.charges.smooth, false)
            PaintRowRecharge(self.sw, sw, now, true)
        end
    elseif mode == "TEXT" then
        local s = self.swText
        if sw then
            local c = db.secondWind
            s:SetTextColor(FillColor(c))
            SetFmt(s, "Second Wind: %d/%d", sw.cur, sw.max)
        else
            s:SetText("")
        end
    end
end

function B:PaintRecharge(now)
    if not self.frame then return end
    PaintRowRecharge(self.charges, Data("charges"), now, false)
    local mode = DB().secondWind.mode
    if mode == "MINIBAR" or mode == "PIPS" then
        PaintRowRecharge(self.sw, Data("sw"), now, false)
    end
end

function B:PaintSpeed()
    if not self.frame then return end
    local db = DB()
    local spdb = db.speed
    local t = db.texts.speed
    local needText = t.show
    if not needText and not self.speedShown then
        self.speedSmoothing = nil
        return
    end
    local st = SR.state
    local raw, pct
    if SR:InPreview() and not st.gliding then
        pct = SR.SAMPLE.speedPct
        raw = pct / 100 * SR.BASE_SPEED
        self.smoothed = raw
        self.speedSmoothing = nil
    else
        raw = SR:RawSpeed(st.gliding, st.speed)
        if raw ~= nil and issecretvalue(raw) then
            -- secret: the bar takes the value as is, no text
            -- (12.2: unit speed is an untagged secret, refused by SetValue: empty bar)
            -- (71601: GetUnitSpeed now Scalar - can be simplified after in-game
            -- test; forwardSpeed of GetGlidingInfo documents no capability)
            if self.speedShown then
                if GUI.is122 then self.speed.bar:SetValue(0) else self.speed.bar:SetValue(raw, Interp(true)) end
            end
            if needText then self.speedText:SetText("") end
            self.speedSmoothing = nil
            local thrill = SR:ThrillActive(nil)
            self:SpeedColors(thrill)
            return
        end
        raw = raw or 0
        local s = self.smoothed or 0
        s = s + (raw - s) * 0.3
        if abs(raw - s) < 0.02 then s = raw end
        self.smoothed = s
        self.speedSmoothing = (s ~= raw) or nil
        raw = s
        pct = raw / SR.BASE_SPEED * 100
    end
    if self.speedShown then
        self.speed.bar:SetValue(min(raw, self.maxRaw or raw))
    end
    if needText then
        local key
        if spdb.format == "RAW" then key = floor(raw * 10 + 0.5) else key = floor(pct + 0.5) end
        if key ~= self.lastSpeedKey or spdb.format ~= self.lastSpeedFmt then
            self.lastSpeedKey, self.lastSpeedFmt = key, spdb.format
            if spdb.format == "RAW" then
                self.speedText:SetFormattedText("%.1f", key / 10)
            else
                self.speedText:SetFormattedText("%d%%", key)
            end
        end
    end
    self:SpeedColors(SR:ThrillActive(pct))
end

function B:SpeedColors(thrill)
    local db = DB()
    local spdb, t = db.speed, db.texts.speed
    thrill = thrill and spdb.thrill and true or false
    if thrill == self.lastThrill then return end
    self.lastThrill = thrill
    local r, g, b, a = Color(thrill and spdb.thrillColor or spdb.color)
    self.speed.bar:SetStatusBarColor(r, g, b, a)
    if thrill and spdb.thrillText then
        self.speedText:SetTextColor(r, g, b)
    else
        self.speedText:SetTextColor(Color(t.color))
    end
end

local function PaintCooldown(icon, desaturate)
    local cd = icon.cd
    local S = C_Spell
    if not S or not S.GetSpellCooldown then return end
    local ok, info = pcall(S.GetSpellCooldown, icon.spell)
    if not ok or info == nil or issecretvalue(info) or type(info) ~= "table" then info = nil end
    local active = info and info.isActive
    local gcd = info and info.isOnGCD
    if issecretvalue(active) then active = nil end
    if issecretvalue(gcd) then gcd = nil end
    local d = info and info.duration
    if d ~= nil and issecretvalue(d) then d = nil end
    if active == nil and d then active = d > 0 end
    if gcd == nil and d then gcd = d > 0 and d <= 1.5 end
    if active == false or gcd then
        cd:Clear()
        icon.tex:SetDesaturated(false)
        return
    end
    -- active (or unknown because secret): the duration object paints it
    local dur = S.GetSpellCooldownDuration and SR.SafeCall(S.GetSpellCooldownDuration, icon.spell)
    local set = false
    if dur and cd.SetCooldownFromDurationObject then
        set = pcall(cd.SetCooldownFromDurationObject, cd, dur)
    end
    if not set and info and Plain(info.startTime) and d then
        cd:SetCooldown(info.startTime, d, Plain(info.modRate) and info.modRate or 1)
        set = true
    end
    if not set then cd:Clear() end
    icon.tex:SetDesaturated((set and active and desaturate) and true or false)
end

function B:PaintAbilities()
    if not self.frame then return end
    local db = DB().abilities
    if not db.show then return end
    local preview = SR:InPreview() and not SR.state.gliding
    for _, icon in ipairs(self.icons) do
        if icon:IsShown() then
            if preview then
                icon.cd:Clear()
                icon.tex:SetDesaturated(false)
            else
                PaintCooldown(icon, db.desaturate)
            end
        end
    end
end

-- force: forget the caches (layout / style / preview changes)
function B:PaintAll(force)
    if not self.frame then return end
    if force then
        self.charges.lastCur, self.charges.lastRc = nil, nil
        self.sw.lastCur, self.sw.lastRc = nil, nil
        self.lastSpeedKey, self.lastThrill = nil, nil
    end
    self:PaintCharges()
    self:PaintSpeed()
    self:PaintAbilities()
end
