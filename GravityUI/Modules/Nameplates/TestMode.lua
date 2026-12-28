-------------------------------------------------------------------------------
-- GravityUI - Nameplates: test mode
--
-- Shows on every visible nameplate what the settings look like:
--   * aura rows / tracking groups: sample icons (icon, border, stacks,
--     duration, cooldown swipe) at exactly the spot, size, spacing and growth
--     the client would use. The client paints real aura buttons itself, so
--     the samples are own frames placed like the containers
--     (NP.AuraPlacement) - nothing is anchored to a container.
--   * castbar: a looping sample cast on the plate's own castbar: normal cast,
--     uninterruptible cast (color + stripes), channel and an interrupt.
--     oUF's castbar OnUpdate (it hides an idle bar) is swapped for the test
--     driver while the test runs and put back afterwards.
-- Out of combat only (combat start ends it); not saved.
-------------------------------------------------------------------------------
local _, GUI = ...
local NP = GUI:GetModule("Nameplates")
if not NP then return end

local U = GUI.Utils

local TM = { active = false }
NP.Test = TM

-- sample icons: spell textures (any spell ID works, known or not)
local SPELLS = {
    debuffs = { 589, 172, 1943, 980, 8921, 348 },
    buffs   = { 17, 774, 6673, 1126, 21562, 1459 },
    cc      = { 118, 122, 408, 853 },
    track   = { 2818, 316099, 34914, 703 },
}
local CAST_SPELLS = { 133, 686, 5143 }
local QUESTION = 134400

local function SpellTex(id)
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, tex = pcall(C_Spell.GetSpellTexture, id)
        if ok and tex then return tex end
    end
    return QUESTION
end
local ICONS = {}
for kind, list in pairs(SPELLS) do
    ICONS[kind] = {}
    for i, id in ipairs(list) do ICONS[kind][i] = id end
end
local DURATIONS = { "12", "5", "28", "1m", "3", "17", "9", "44" }

local overlays = U.WeakTable()   -- container -> sample frame
local casts = U.WeakTable()      -- castbar -> { onUpdate = original, t = start }
local driver = CreateFrame("Frame")
driver:Hide()

-------------------------------------------------------------------------------
-- Aura samples
-------------------------------------------------------------------------------
local function Flow(el)
    local FLOW = NP.AuraLayout and NP.AuraLayout.FLOW
    if not FLOW then return { "BOTTOM", "RIGHT", "UP" } end
    local g = el.guiTrack
    if g and not el.guiCfg then
        if g.anchor == "LEFT" or g.anchor == "RIGHT" then return FLOW[g.anchor].CENTER end
        if g.anchor == "BOTTOM" then return FLOW.BOTTOM[g.growth] or FLOW.BOTTOM.CENTER end
        return FLOW.TOP[g.growth] or FLOW.TOP.CENTER
    end
    local cfg = el.guiCfg
    return (FLOW[cfg.anchor] or FLOW.TOP)[cfg.growth] or FLOW.TOP.CENTER
end

-- size, spacing, count, stacks cfg, duration cfg, icon set, border cfg
local function RowInfo(el)
    local a = NP.db.auras
    if el.guiCfg then
        local cfg = el.guiCfg
        return cfg.size, cfg.spacing, cfg.max, a.stacks, a.duration, ICONS[el.guiKind] or ICONS.debuffs, nil
    end
    local g = el.guiTrack
    return g.size, g.spacing, g.max, g.stacks, g.duration, ICONS.track, g.border
end

local function NewIcon(parent)
    local ic = CreateFrame("Frame", nil, parent)
    GUI:CreateBackdrop(ic)
    GUI:SetBackdropColor(ic, 0, 0, 0, 1)
    ic.tex = ic:CreateTexture(nil, "ARTWORK")
    local px = GUI:Pixel(ic)
    ic.tex:SetPoint("TOPLEFT", px, -px)
    ic.tex:SetPoint("BOTTOMRIGHT", -px, px)
    ic.cd = CreateFrame("Cooldown", nil, ic, "CooldownFrameTemplate")
    ic.cd:SetAllPoints(ic.tex)
    ic.cd:SetDrawEdge(false)
    if ic.cd.SetHideCountdownNumbers then ic.cd:SetHideCountdownNumbers(true) end
    local layer = CreateFrame("Frame", nil, ic)
    layer:SetAllPoints(ic)
    layer:SetFrameLevel(ic.cd:GetFrameLevel() + 2)
    ic.count = layer:CreateFontString(nil, "OVERLAY")
    ic.time = layer:CreateFontString(nil, "OVERLAY")
    return ic
end

-- the sample icons of one row / tracking group inside o (o.icons = pool);
-- also used by the options preview (Preview.lua)
local function DrawSamples(o, el)
    local size, spacing, n, scfg, dcfg, icons, border = RowInfo(el)
    local w, h = NP.AuraLayout.IconSize(size)
    local flow = Flow(el)
    local anchor, gx = flow[1], flow[2]
    local step = (gx == "LEFT") and -(w + spacing) or (w + spacing)
    local centered = (anchor == "TOP" or anchor == "BOTTOM")
    local total = n * w + (n - 1) * spacing
    local crop = NP.db.auras.cropIcons and (1 - h / size) * 0.42 or 0
    local bc = (border and border.custom) and border.color or NP.db.border.color
    local now = GetTime()
    for i = 1, math.max(n, #o.icons) do
        local ic = o.icons[i]
        if i > n then
            if ic then ic:Hide() end
        else
            if not ic then
                ic = NewIcon(o)
                o.icons[i] = ic
            end
            ic:SetSize(w, h)
            ic:ClearAllPoints()
            if centered then
                ic:SetPoint(anchor, o, anchor, -total / 2 + (i - 1) * (w + spacing) + w / 2, 0)
            else
                ic:SetPoint(anchor, o, anchor, (i - 1) * step, 0)
            end
            GUI:SetBorderSize(ic, (border and border.custom and border.size) or 1)
            GUI:SetBorderColor(ic, bc[1], bc[2], bc[3], 1)
            ic.tex:SetTexture(SpellTex(icons[(i - 1) % #icons + 1]))
            ic.tex:SetTexCoord(0.08, 0.92, 0.08 + crop, 0.92 - crop)
            ic.cd:SetCooldown(now - (i * 3) % 15, 20)
            NP:ApplyFont(ic.count, scfg)
            local sc = scfg.color or { 1, 1, 1 }
            ic.count:SetTextColor(sc[1], sc[2], sc[3])
            NP.PlaceAuraText(ic.count, scfg, "stacks")
            ic.count:SetText((el.showCount and i % 2 == 0) and tostring(i + 1) or "")
            NP:ApplyFont(ic.time, dcfg)
            local dc = dcfg.color or { 1, 1, 1 }
            ic.time:SetTextColor(dc[1], dc[2], dc[3])
            NP.PlaceAuraText(ic.time, dcfg, "duration")
            ic.time:SetText(el.showDuration and DURATIONS[(i - 1) % #DURATIONS + 1] or "")
            ic:Show()
        end
    end
end
TM.DrawSamples = DrawSamples

local function LayoutSamples(el)
    local o = overlays[el]
    if not o then return end
    local args = NP.AuraPlacement and NP.AuraPlacement(el)
    local frame = o.plate
    local d = frame and NP:FD(frame)
    local shown = TM.active and args and el:IsShown() and d and d.unit and not el.guiTint
    if not shown then o:Hide() return end
    NP.Place(o, unpack(args))
    o:SetFrameLevel(el:GetFrameLevel() + 5)
    DrawSamples(o, el)
    o:Show()
end

local function AttachSamples(frame)
    local d = NP:FD(frame)
    if not d.auras then return end
    for _, el in pairs(d.auras) do
        if not el.guiTint then
            if not overlays[el] then
                local o = CreateFrame("Frame", nil, frame)
                o.icons = {}
                o.plate = frame
                overlays[el] = o
            end
            LayoutSamples(el)
        end
    end
end

-- containers are placed again on every layout: samples follow
function NP.OnAuraPlaced(el)
    if overlays[el] then LayoutSamples(el) end
end

-------------------------------------------------------------------------------
-- Castbar sample
-------------------------------------------------------------------------------
-- phases: 1 cast (interruptible), 2 cast (not interruptible), 3 channel, 4 interrupted
local PHASE_LEN = { 2.5, 2.5, 3, 0.8 }
local CYCLE = PHASE_LEN[1] + PHASE_LEN[2] + PHASE_LEN[3] + PHASE_LEN[4]

local function Phase(t)
    t = t % CYCLE
    for i, len in ipairs(PHASE_LEN) do
        if t < len then return i, t, len end
        t = t - len
    end
    return 4, 0, PHASE_LEN[4]
end

local function CastUpdate(cb)
    local st = casts[cb]
    if not st then return end
    local cfg = NP.db.castbar
    local col = cfg.colors
    local phase, t, len = Phase(GetTime() - st.t)
    if phase ~= st.phase then
        st.phase = phase
        local c = (phase == 2 and col.notInterruptible) or (phase == 4 and col.kicked) or col.interruptible
        cb:SetStatusBarColor(c[1], c[2], c[3])
        if cb.GUILock then cb.GUILock:SetAlpha((phase == 2 and cfg.lockStripes) and 1 or 0) end
        if cb.GUIShield then cb.GUIShield:SetAlpha(phase == 2 and 1 or 0) end
        if cb.Icon then cb.Icon:SetTexture(SpellTex(CAST_SPELLS[phase == 3 and 3 or (phase == 2 and 2 or 1)])) end
        local name = (phase == 2 and "Test Cast (uninterruptible)") or (phase == 3 and "Test Channel")
            or (phase == 4 and (INTERRUPTED or "Interrupted")) or "Test Cast"
        if cb.Text then
            cb.Text:SetText(name)
            NP:ColorText(cb.Text, cfg.name, nil)
        end
        if cb.GUITarget then
            cb.GUITarget:SetText((cfg.target.show and phase ~= 4) and UnitName("player") or "")
        end
        if cb.Spark then cb.Spark:SetShown(phase ~= 4) end
    end
    cb:SetMinMaxValues(0, len)
    if phase == 3 then
        cb:SetValue(len - t)
    elseif phase == 4 then
        cb:SetValue(len)
    else
        cb:SetValue(t)
    end
    if cb.Time then cb.Time:SetText(phase == 4 and "" or ("%.1f"):format(len - t)) end
end

local function StartCast(frame)
    local cb = frame.Castbar
    local d = NP:FD(frame)
    if not cb or casts[cb] or d.noCast or not d.unit then return end
    local shieldA = cb.GUIShield and cb.GUIShield:GetAlpha()
    -- 12.2: an alpha read back from a region carries no capability (SetAlpha
    -- in StopCast would refuse a secret one, e.g. after oUF's secret
    -- SetAlphaFromBoolean): the default then
    if GUI.is122 and issecretvalue(shieldA) then shieldA = nil end
    casts[cb] = { onUpdate = cb:GetScript("OnUpdate"), t = GetTime() - math.random() * 3,
                  shieldA = shieldA or 1 }
    cb:SetScript("OnUpdate", CastUpdate)
    cb:Show()
    CastUpdate(cb)
end

local function StopCast(cb)
    local st = casts[cb]
    if not st then return end
    casts[cb] = nil
    cb:SetScript("OnUpdate", st.onUpdate)
    if cb.GUILock then cb.GUILock:SetAlpha(0) end
    if cb.GUIShield then cb.GUIShield:SetAlpha(st.shieldA or 1) end
    if cb.Spark then cb.Spark:Hide() end
    if cb.Text then cb.Text:SetText("") end
    if cb.Time then cb.Time:SetText("") end
    if cb.GUITarget then cb.GUITarget:SetText("") end
    cb:Hide()
end

-------------------------------------------------------------------------------
-- Driver: new / recycled plates join, settings changes re-layout
-------------------------------------------------------------------------------
local elapsed = 0
driver:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < 0.5 then return end
    elapsed = 0
    for frame in pairs(NP.plates) do
        local d = NP:FD(frame)
        if d.unit and frame:IsShown() then
            AttachSamples(frame)
            StartCast(frame)
        elseif frame.Castbar and casts[frame.Castbar] then
            StopCast(frame.Castbar)
        end
    end
    for el in pairs(overlays) do LayoutSamples(el) end
end)

function TM:SetActive(on)
    on = on and true or false
    if on and InCombatLockdown() then
        GUI:Print("The nameplate test mode is not available in combat.")
        on = false
    end
    if on == self.active then return end
    self.active = on
    if on then
        elapsed = 1
        driver:Show()
        GUI:Print("Nameplate test mode on - sample auras and casts on every visible nameplate. "
            .. GUI.slash .. " nptest to turn it off.")
    else
        driver:Hide()
        for cb in pairs(casts) do StopCast(cb) end
        for el, o in pairs(overlays) do
            o:Hide()
            overlays[el] = nil
        end
    end
    GUI:Fire("NP_TEST_CHANGED", on)
    GUI:NotifySettingsChanged()      -- the option switches follow
end

function TM:Toggle() self:SetActive(not self.active) end

GUI:RegisterEvent("PLAYER_REGEN_DISABLED", TM, function() TM:SetActive(false) end)
