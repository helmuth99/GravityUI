-------------------------------------------------------------------------------
-- GravityUI v2 - Nameplates: castbar
--
-- oUF's castbar element runs the bar (duration objects / SetTimerDuration,
-- secret-safe). The interruptible flag, the "important spell" flag and the
-- "interrupt ready" state can all be secret in restricted content, so the bar
-- color is folded per channel with C_CurveUtil.EvaluateColorValueFromBoolean
-- and the important-cast glow uses SetAlphaFromBoolean (no Lua branches).
-------------------------------------------------------------------------------
local _, GUI = ...
local NP = GUI:GetModule("Nameplates")
if not NP then return end

local issecretvalue = NP.issecretvalue
local type, pcall, ipairs = type, pcall, ipairs
local EV = C_CurveUtil and C_CurveUtil.EvaluateColorValueFromBoolean
local WHITE = GUI.Media.tex.white

-------------------------------------------------------------------------------
-- The player's interrupt (for the "interrupt on cooldown" tint)
-------------------------------------------------------------------------------
local KICKS = {
    WARRIOR = { 6552 }, PALADIN = { 96231 }, HUNTER = { 147362, 187707 }, ROGUE = { 1766 },
    PRIEST = { 15487 }, DEATHKNIGHT = { 47528 }, SHAMAN = { 57994 }, MAGE = { 2139 },
    WARLOCK = { 19647, 119910, 132409 }, MONK = { 116705 }, DRUID = { 106839, 78675 },
    DEMONHUNTER = { 183752 }, EVOKER = { 351338 },
}

local function Known(id)
    if IsPlayerSpell and NP.SafeCall(IsPlayerSpell, id) then return true end
    if IsSpellKnown and NP.SafeCall(IsSpellKnown, id, true) then return true end
    return false
end

function NP:UpdateKickSpell()
    self.kickSpell = nil
    local _, class = UnitClass("player")
    for _, id in ipairs(KICKS[class or ""] or {}) do
        if Known(id) then self.kickSpell = id break end
    end
end

-------------------------------------------------------------------------------
-- Color
-------------------------------------------------------------------------------
-- a if flag else b; flag may be a secret boolean, a / b may be secret numbers
local function Fold(flag, a, b)
    if type(flag) == "nil" then return b end
    if EV then return EV(flag, a, b) end
    if issecretvalue(flag) then return b end
    if flag then return a end
    return b
end

local function KickReady(spell)
    local dur = C_Spell.GetSpellCooldownDuration(spell)
    return dur:IsZero()
end

function NP:ColorCastbar(cb)
    local owner = cb.__owner
    if not owner then return end
    local d = self:FD(owner)
    local cfg = self.db.castbar
    local col = cfg.colors
    local c = col.interruptible
    local r, g, b = c[1], c[2], c[3]
    if cfg.importantColor and type(d.castImportant) ~= "nil" then
        local m = col.important
        r, g, b = Fold(d.castImportant, m[1], r), Fold(d.castImportant, m[2], g), Fold(d.castImportant, m[3], b)
    end
    if cfg.kickTint and self.kickSpell and (d.ptype == "enemyNPC" or d.ptype == "enemyPlayer")
        and C_Spell and C_Spell.GetSpellCooldownDuration then
        local ok, ready = pcall(KickReady, self.kickSpell)
        if ok and type(ready) ~= "nil" then
            local k = col.kickOnCD
            r, g, b = Fold(ready, r, k[1]), Fold(ready, g, k[2]), Fold(ready, b, k[3])
        end
    end
    local n = col.notInterruptible
    r, g, b = Fold(d.notInt, n[1], r), Fold(d.notInt, n[2], g), Fold(d.notInt, n[3], b)
    cb:SetStatusBarColor(r, g, b)
end

-- interrupt cooldown ticks: recolor casting plates (coalesced)
local recolorPending = false
function NP:QueueCastRecolor()
    if recolorPending or not (self.db.castbar.kickTint and self.kickSpell) then return end
    recolorPending = true
    C_Timer.After(0.05, function()
        recolorPending = false
        for frame in pairs(NP.plates) do
            local d = NP:FD(frame)
            if d.casting and frame.Castbar then NP:ColorCastbar(frame.Castbar) end
        end
    end)
end

-------------------------------------------------------------------------------
-- oUF callbacks
-------------------------------------------------------------------------------
local function InterrupterName(guid)
    if type(guid) == "nil" then return nil end
    local ok, _, _, _, _, _, name = pcall(GetPlayerInfoByGUID, guid)
    if ok and type(name) ~= "nil" then return name end
    if UnitTokenFromGUID then
        local okT, token = pcall(UnitTokenFromGUID, guid)
        if okT and type(token) ~= "nil" then
            local okN, n = pcall(UnitName, token)
            if okN and type(n) ~= "nil" then return n end
        end
    end
    return nil
end

local function SetTarget(cb, unit)
    local fs = cb.GUITarget
    local cfg = NP.db.castbar.target
    if not cfg.show then fs:SetText("") return end
    local ok, name = pcall(UnitSpellTargetName, unit)
    if not ok or type(name) == "nil" then fs:SetText("") return end
    fs:SetText(name)
    if cfg.color == "class" then
        local okC, cls = pcall(UnitSpellTargetClass, unit)
        local c = okC and type(cls) ~= "nil" and C_ClassColor and C_ClassColor.GetClassColor(cls)
        if c then fs:SetTextColor(c:GetRGB()) else fs:SetTextColor(1, 1, 1) end
    else
        NP:ColorText(fs, cfg, nil)
    end
end

local function PostCastStart(cb, unit, spellID, notInterruptible)
    local owner = cb.__owner
    local d = NP:FD(owner)
    local cfg = NP.db.castbar
    d.casting = true
    d.notInt = notInterruptible
    d.castImportant = nil
    if C_Spell and C_Spell.IsSpellImportant then
        local ok, imp = pcall(C_Spell.IsSpellImportant, spellID)
        if ok then d.castImportant = imp end
    end
    local glow = cb.GUIImportant
    if cfg.importantGlow and type(d.castImportant) ~= "nil" then
        glow:SetAlphaFromBoolean(d.castImportant, 1, 0)
    else
        glow:SetAlpha(0)
    end
    NP:ColorText(cb.Text, cfg.name, nil)
    SetTarget(cb, unit)
    NP:ColorCastbar(cb)
    NP:UpdateAlphaScale(owner)
end

local function PostCastInterruptible(cb, _, _, notInterruptible)
    NP:FD(cb.__owner).notInt = notInterruptible
    NP:ColorCastbar(cb)
end

local function CastEnded(cb)
    local owner = cb.__owner
    if not owner then return end
    local d = NP:FD(owner)
    if d.casting then
        d.casting = false
        NP:UpdateAlphaScale(owner)
    end
    cb.GUIImportant:SetAlpha(0)
end

local function PostCastInterrupted(cb, _, _, interruptedBy)
    local cfg = NP.db.castbar
    local k = cfg.colors.kicked
    cb:SetStatusBarColor(k[1], k[2], k[3])
    if cfg.showInterrupter then
        local name = InterrupterName(interruptedBy)
        if type(name) ~= "nil" then
            pcall(cb.Text.SetFormattedText, cb.Text, "%s (%s)", INTERRUPTED or "Interrupted", name)
        end
    end
    cb.GUITarget:SetText("")
    CastEnded(cb)
end

local function PostCastFail(cb)
    local k = NP.db.castbar.colors.kicked
    cb:SetStatusBarColor(k[1], k[2], k[3])
    cb.GUITarget:SetText("")
    CastEnded(cb)
end

-------------------------------------------------------------------------------
-- Build / layout
-------------------------------------------------------------------------------
function NP:BuildCastbar(frame)
    local cb = NP.NewBar(frame)
    cb:SetFrameLevel(frame:GetFrameLevel() + 3)

    local iconFrame = CreateFrame("Frame", nil, cb)
    GUI:CreateBackdrop(iconFrame)
    GUI:SetBackdropColor(iconFrame, 0, 0, 0, 1)
    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    cb.Icon = icon
    cb.GUIIconFrame = iconFrame

    local layer = CreateFrame("Frame", nil, cb)
    layer:SetAllPoints(cb)
    layer:SetFrameLevel(cb:GetFrameLevel() + 4)
    cb.Text = NP.NewText(layer)
    cb.Time = NP.NewText(layer)
    cb.GUITarget = NP.NewText(layer)

    local shield = layer:CreateTexture(nil, "OVERLAY")
    shield:SetTexture([[Interface\CastingBar\UI-CastingBar-Small-Shield]])
    cb.GUIShield = shield

    local spark = cb:CreateTexture(nil, "OVERLAY")
    spark:SetTexture(WHITE)
    spark:SetBlendMode("ADD")
    spark:SetVertexColor(1, 1, 1, 0.6)
    cb.Spark = spark

    local glow = cb:CreateTexture(nil, "BACKGROUND", nil, -8)
    glow:SetTexture(GUI.Media.tex.shadow)
    glow:SetTextureSliceMargins(16, 16, 16, 16)
    glow:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
    glow:SetAlpha(0)
    cb.GUIImportant = glow

    cb.timeToHold = 1
    cb.ShouldShow = function(element, unit)
        local owner = element.__owner
        return owner ~= nil and owner.__unit == unit and not NP:FD(owner).noCast
    end
    cb.PostCastStart = PostCastStart
    cb.PostCastInterruptible = PostCastInterruptible
    cb.PostCastInterrupted = PostCastInterrupted
    cb.PostCastFail = PostCastFail
    cb.PostCastStop = CastEnded
    cb:HookScript("OnHide", CastEnded)
    frame.Castbar = cb
end

local TEXT_INSIDE = { LEFT = true, CENTER = true, RIGHT = true }

function NP:LayoutCastbar(frame, d, tdb)
    local cb = frame.Castbar
    if not cb then return end
    local db = self.db
    local cfg = db.castbar
    d.noCast = not (tdb.castbar and tdb.show)
    if d.noCast then cb:Hide() end

    local health = frame.Health
    local w, ch = tdb.width, cfg.height
    local ic = cfg.icon
    local left = ic.side ~= "RIGHT"
    local large = ic.show and ic.large and not tdb.nameOnly
    local iconW = (ic.show and not large) and (ch + 1) or 0
    NP.Place(cb, "TOP", health, "BOTTOM", left and iconW / 2 or -iconW / 2, -cfg.gap, w - iconW, ch)

    cb:SetStatusBarTexture(self:Statusbar(cfg.texture))
    GUI:SetBackdropColor(cb, cfg.bgColor[1], cfg.bgColor[2], cfg.bgColor[3], cfg.bgAlpha)
    local bc = db.border.color
    GUI:SetBorderColor(cb, bc[1], bc[2], bc[3], 1)
    GUI:SetBorderSize(cb, db.border.size)
    cb.timeToHold = cfg.holdTime

    -- icon
    local iconFrame = cb.GUIIconFrame
    local px = GUI:Pixel(cb)
    if large then
        local size = tdb.height + cfg.gap + ch
        NP.Place(iconFrame, left and "TOPRIGHT" or "TOPLEFT", health, left and "TOPLEFT" or "TOPRIGHT", left and -1 or 1, 0, size, size)
    else
        NP.Place(iconFrame, left and "TOPRIGHT" or "TOPLEFT", cb, left and "TOPLEFT" or "TOPRIGHT", left and -1 or 1, 0, ch, ch)
    end
    GUI:SetBorderColor(iconFrame, bc[1], bc[2], bc[3], 1)
    iconFrame:SetShown(ic.show)
    cb.Icon:ClearAllPoints()
    cb.Icon:SetPoint("TOPLEFT", px, -px)
    cb.Icon:SetPoint("BOTTOMRIGHT", -px, px)

    -- texts (Text / Time stay assigned: oUF built the timer binding for them)
    local tn, tt, tg = cfg.name, cfg.timer, cfg.target
    self:ApplyFont(cb.Text, tn)
    self:ApplyFont(cb.Time, tt)
    self:ApplyFont(cb.GUITarget, tg)
    local textW = w - iconW
    NP.PlaceText(cb.Text, cb, TEXT_INSIDE[tn.position] and tn.position or "LEFT", tn.x, tn.y, textW, tn.widthPct)
    NP.PlaceText(cb.Time, cb, TEXT_INSIDE[tt.position] and tt.position or "RIGHT", tt.x, tt.y, textW, tt.widthPct)
    if tg.position == "BELOW" then
        NP.PlaceText(cb.GUITarget, cb, "BOTTOM", tg.x, tg.y, textW, tg.widthPct)
    else
        NP.PlaceText(cb.GUITarget, cb, TEXT_INSIDE[tg.position] and tg.position or "RIGHT", tg.x, tg.y, textW, tg.widthPct)
    end
    cb.Text:SetShown(tn.show)
    cb.Time:SetShown(tt.show)
    cb.GUITarget:SetShown(tg.show)
    self:ColorText(cb.Text, tn, nil)
    self:ColorText(cb.Time, tt, nil)

    -- shield / spark / important glow
    local shield = cb.GUIShield
    NP.Place(shield, "CENTER", cb, left and "LEFT" or "RIGHT", 0, 0, ch + 6, ch + 6)
    if cfg.shield then
        cb.Shield = shield
        shield:Show()
    else
        cb.Shield = nil
        shield:Hide()
    end
    local fill = cb:GetStatusBarTexture()
    cb.Spark:ClearAllPoints()
    cb.Spark:SetPoint("TOP", fill, "TOPRIGHT")
    cb.Spark:SetPoint("BOTTOM", fill, "BOTTOMRIGHT")
    cb.Spark:SetWidth(2)
    local glow = cb.GUIImportant
    glow:ClearAllPoints()
    glow:SetPoint("TOPLEFT", cb, "TOPLEFT", -7, 7)
    glow:SetPoint("BOTTOMRIGHT", cb, "BOTTOMRIGHT", 7, -7)
    local gc = cfg.importantGlowColor
    glow:SetVertexColor(gc[1], gc[2], gc[3], 1)
end
