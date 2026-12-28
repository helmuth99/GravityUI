-------------------------------------------------------------------------------
-- GravityUI - Nameplates: castbar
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

function NP:UpdateKickSpell()
    self.kickSpell = nil
    local _, class = UnitClass("player")
    for _, id in ipairs(KICKS[class or ""] or {}) do
        if NP.KnownSpell(id) then self.kickSpell = id break end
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

-- castbars that are casting right now (PostCastStart .. CastEnded) and the
-- subset with a live interrupt marker: the recolor flush and the marker
-- ticker walk these instead of every plate (entries are re-checked anyway)
local castingBars = {}
local kickBars = {}

-- kickOk / kickReady: a KickReady result shared by a whole recolor pass
-- (nil = look it up here)
function NP:ColorCastbar(cb, kickOk, kickReady)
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
        local ok, ready = kickOk, kickReady
        if ok == nil then ok, ready = pcall(KickReady, self.kickSpell) end
        if ok and type(ready) ~= "nil" then
            local k = col.kickOnCD
            r, g, b = Fold(ready, r, k[1]), Fold(ready, g, k[2]), Fold(ready, b, k[3])
        end
    end
    local n = col.notInterruptible
    r, g, b = Fold(d.notInt, n[1], r), Fold(d.notInt, n[2], g), Fold(d.notInt, n[3], b)
    cb:SetStatusBarColor(r, g, b)
end

-- interrupt cooldown ticks: recolor casting plates (coalesced; one hoisted
-- callback, the interrupt's cooldown state is read once per flush)
local recolorPending = false
local function FlushCastRecolor()
    recolorPending = false
    if not next(castingBars) then return end
    local spell = NP.kickSpell
    local ok, ready = false, nil
    if spell and C_Spell and C_Spell.GetSpellCooldownDuration then ok, ready = pcall(KickReady, spell) end
    for cb in pairs(castingBars) do
        local owner = cb.__owner
        if owner and owner.Castbar == cb and NP:FD(owner).casting then
            NP:ColorCastbar(cb, ok, ready)
        end
    end
end

function NP:QueueCastRecolor()
    if recolorPending or not (self.db.castbar.kickTint and self.kickSpell) or not next(castingBars) then return end
    recolorPending = true
    C_Timer.After(0.05, FlushCastRecolor)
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
    local ok, name = pcall(GUI.Compat.SpellTargetName, unit)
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

-- "Spell > Target" in the spell text: the spell part keeps the text color,
-- the target part uses the base color (= the target's class color)
local function CombinedText(cb, unit, displayName)
    local cfg = NP.db.castbar
    if not cfg.combineTarget or type(displayName) == "nil" then return false end
    local ok, target = pcall(GUI.Compat.SpellTargetName, unit)
    if not ok or type(target) == "nil" then return false end
    local tn = cfg.name
    local c = tn.color == "custom" and tn.customColor or { 1, 1, 1 }
    local hex = ("%02x%02x%02x"):format((c[1] or 1) * 255, (c[2] or 1) * 255, (c[3] or 1) * 255)
    local fs = cb.Text
    if not pcall(fs.SetFormattedText, fs, "|cff" .. hex .. "%s|r |cff999999>|r %s", displayName, target) then return false end
    local okC, cls = pcall(UnitSpellTargetClass, unit)
    local col
    if okC and type(cls) ~= "nil" and C_ClassColor then
        local okG, cc = pcall(C_ClassColor.GetClassColor, cls)
        if okG then col = cc end
    end
    if col then fs:SetTextColor(col:GetRGB()) else fs:SetTextColor(1, 1, 1) end
    cb.GUITarget:SetText("")
    return true
end

-- stripes over casts that cannot be interrupted
local function UpdateLock(cb, notInt)
    local lock = cb.GUILock
    if NP.db.castbar.lockStripes and type(notInt) ~= "nil" then
        lock:SetAlphaFromBoolean(notInt, 1, 0)
    else
        lock:SetAlpha(0)
    end
end

-------------------------------------------------------------------------------
-- Interrupt-ready marker
-- Two invisible bars inside a clipping frame on the castbar: the first fills
-- up to the cast's current progress, the second starts at that point and
-- spans the interrupt's remaining cooldown on the same time scale, so its
-- fill end is the moment the interrupt comes back. Past the castbar's end it
-- is clipped away (the interrupt will not be ready in time). Both bars are
-- sampled together, so the marker holds still. Values go straight into widget
-- setters (they may be secret).
-------------------------------------------------------------------------------
local function AnchorKick(k, channel, w)
    local fill = k.pos:GetStatusBarTexture()
    local mark, tick = k.mark, k.tick
    mark:ClearAllPoints()
    mark:SetWidth(w or 100)
    mark:SetReverseFill(channel and true or false)
    if channel then
        -- a channel's fill shrinks toward the left: the marker runs leftwards
        mark:SetPoint("TOPRIGHT", fill, "TOPRIGHT")
        mark:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
    else
        mark:SetPoint("TOPLEFT", fill, "TOPRIGHT")
        mark:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT")
    end
    local mf = mark:GetStatusBarTexture()
    tick:ClearAllPoints()
    tick:SetPoint("TOP", mf, channel and "TOPLEFT" or "TOPRIGHT")
    tick:SetPoint("BOTTOM", mf, channel and "BOTTOMLEFT" or "BOTTOMRIGHT")
end

local function CastDuration(unit, mode)
    if mode == "channel" then return UnitChannelDuration(unit) end
    if mode == "empower" then return UnitEmpoweredChannelDuration(unit) end
    return UnitCastingDuration(unit)
end

local function CastMode(unit)
    local ok, name = pcall(UnitCastingInfo, unit)
    if ok and type(name) ~= "nil" then return "cast" end
    local okC, _, _, _, _, _, _, _, _, empowered = pcall(UnitChannelInfo, unit)
    -- a secret flag counts as a normal channel (never compared)
    if okC and not issecretvalue(empowered) and empowered == true then return "empower" end
    return "channel"
end

-- cd: the interrupt's cooldown duration object, fetched once per ticker pass
-- for all plates (nil = fetch here)
local function SampleKick(k, unit, spell, notInt, cd)
    local dur = CastDuration(unit, k.mode)
    cd = cd or C_Spell.GetSpellCooldownDuration(spell)
    local total = dur:GetTotalDuration()
    if GUI.is122 then
        -- 12.2: duration object times carry no Quantity tag and the bars refuse
        -- them while secret: the marker hides then (false), plain times still
        -- place it. A ready interrupt hides the tick anyway (cd:IsZero below).
        -- 71601: the duration getters now carry Scalar - can be simplified
        -- (SetValue / SetMinMaxValues straight) after an in-game test
        local at = k.mode == "channel" and dur:GetRemainingDuration() or dur:GetElapsedDuration()
        local left = cd:GetRemainingDuration()
        if issecretvalue(total) or issecretvalue(at) or issecretvalue(left) then return false end
        k.pos:SetMinMaxValues(0, total)
        k.mark:SetMinMaxValues(0, total)
        k.pos:SetValue(at)
        k.mark:SetValue(left)
        k.tick:SetAlpha(Fold(cd:IsZero(), 0, Fold(notInt, 0, 1)))
        return true
    end
    k.pos:SetMinMaxValues(0, total)
    k.mark:SetMinMaxValues(0, total)
    if k.mode == "channel" then
        k.pos:SetValue(dur:GetRemainingDuration())
    else
        k.pos:SetValue(dur:GetElapsedDuration())
    end
    k.mark:SetValue(cd:GetRemainingDuration())
    -- visible only while the interrupt is on cooldown and the cast can be interrupted
    k.tick:SetAlpha(Fold(cd:IsZero(), 0, Fold(notInt, 0, 1)))
end

function NP:UpdateKick(cb, cd)
    local k = cb.GUIKick
    if not k then return false end
    local owner = cb.__owner
    local d = owner and self:FD(owner)
    local cfg = self.db.castbar.kickTick
    if not (d and d.casting and d.unit and cfg.enabled and self.kickSpell and k.mode
        and (d.ptype == "enemyNPC" or d.ptype == "enemyPlayer")
        and C_Spell and C_Spell.GetSpellCooldownDuration) then
        k:Hide()
        kickBars[cb] = nil
        return false
    end
    local ok, shown = pcall(SampleKick, k, d.unit, self.kickSpell, d.notInt, cd)
    if GUI.is122 then ok = ok and shown == true end    -- 12.2: secret times hide the marker
    k:SetShown(ok)
    kickBars[cb] = ok or nil
    return ok
end

-- The marker's spot is (cast progress + interrupt cooldown left) on one time
-- scale, which stays put while both run down together; the ticker mainly
-- catches pushbacks and the moment the interrupt is ready (marker hides).
-- 10 Hz is plenty for that; only plates with a live marker are visited and
-- the interrupt's cooldown is read once per pass.
local KICK_TICK = 0.1
local kickTicker
local function KickTick()
    local spell = NP.kickSpell
    local cd
    if spell and C_Spell and C_Spell.GetSpellCooldownDuration then
        local ok, v = pcall(C_Spell.GetSpellCooldownDuration, spell)
        if ok then cd = v end
    end
    for cb in pairs(kickBars) do
        local owner = cb.__owner
        if not (owner and owner.Castbar == cb and cb.GUIKick:IsShown() and NP:FD(owner).casting) then
            kickBars[cb] = nil
        else
            NP:UpdateKick(cb, cd)
        end
    end
    if not next(kickBars) and kickTicker then
        kickTicker:Cancel()
        kickTicker = nil
    end
end

function NP:StartKickTicker()
    if kickTicker then return end
    kickTicker = C_Timer.NewTicker(KICK_TICK, KickTick)
end

-------------------------------------------------------------------------------
-- Casting plates in front: the whole plate moves one frame strata up while
-- it casts (castbar and auras included), back down afterwards
-------------------------------------------------------------------------------
local STRATA_UP = { BACKGROUND = "LOW", LOW = "MEDIUM", MEDIUM = "HIGH", HIGH = "DIALOG" }
local baseStrata = setmetatable({}, { __mode = "k" })
function NP:UpdateCastFront(frame)
    local d = self:FD(frame)
    local base = baseStrata[frame]
    if not base then
        base = frame:GetFrameStrata()
        baseStrata[frame] = base
    end
    local want = (self.db.castbar.inFront and d.casting and STRATA_UP[base]) or base
    if d.strata ~= want then
        d.strata = want
        frame:SetFrameStrata(want)
    end
end

local function PostCastStart(cb, unit, spellID, notInterruptible, displayName)
    local owner = cb.__owner
    local d = NP:FD(owner)
    local cfg = NP.db.castbar
    d.casting = true
    castingBars[cb] = true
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
    if not CombinedText(cb, unit, displayName) then
        NP:ColorText(cb.Text, cfg.name, nil)
        SetTarget(cb, unit)
    end
    UpdateLock(cb, notInterruptible)
    NP:ColorCastbar(cb)
    local k = cb.GUIKick
    k.mode = CastMode(unit)
    AnchorKick(k, k.mode == "channel", d.castW)
    if NP:UpdateKick(cb) then NP:StartKickTicker() end
    NP:UpdateCastFront(owner)
    NP:UpdateAlphaScale(owner)
end

local function PostCastInterruptible(cb, _, _, notInterruptible)
    NP:FD(cb.__owner).notInt = notInterruptible
    UpdateLock(cb, notInterruptible)
    NP:ColorCastbar(cb)
    if NP:UpdateKick(cb) then NP:StartKickTicker() end
end

local function CastEnded(cb)
    castingBars[cb] = nil
    kickBars[cb] = nil
    local owner = cb.__owner
    if not owner then return end
    local d = NP:FD(owner)
    if d.casting then
        d.casting = false
        NP:UpdateCastFront(owner)
        NP:UpdateAlphaScale(owner)
    end
    cb.GUIImportant:SetAlpha(0)
    cb.GUILock:SetAlpha(0)
    cb.GUIKick.mode = nil
    cb.GUIKick:Hide()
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
-- Castbars are "kits": built ahead of time (prewarm, hidden holder) or on
-- first need, then attached to a plate. Name-only plates never get one.
-------------------------------------------------------------------------------
local castPool = {}
local castHolder = CreateFrame("Frame")
castHolder:Hide()

function NP:NewCastbarKit(parent)
    parent = parent or castHolder
    local cb = NP.NewBar(parent)
    cb:SetFrameLevel(parent:GetFrameLevel() + 3)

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
    cb.GUILayerF = layer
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

    -- uninterruptible stripes (over the fill, under the texts)
    local lock = cb:CreateTexture(nil, "ARTWORK", nil, 2)
    lock:SetTexture(GUI.Media.tex.stripe, "REPEAT", "REPEAT")
    lock:SetHorizTile(true)
    lock:SetVertTile(true)
    lock:SetAllPoints(cb)
    lock:SetVertexColor(0, 0, 0, 0.45)
    lock:SetAlpha(0)
    cb.GUILock = lock

    -- interrupt-ready marker
    local clip = CreateFrame("Frame", nil, cb)
    clip:SetAllPoints(cb)
    clip:SetClipsChildren(true)
    clip:SetFrameLevel(cb:GetFrameLevel() + 2)
    local pos = CreateFrame("StatusBar", nil, clip)
    pos:SetAllPoints(clip)
    pos:SetStatusBarTexture(WHITE)
    pos:SetStatusBarColor(0, 0, 0, 0)
    pos:SetMinMaxValues(0, 1)
    pos:SetValue(0)
    local mark = CreateFrame("StatusBar", nil, clip)
    mark:SetStatusBarTexture(WHITE)
    mark:SetStatusBarColor(0, 0, 0, 0)
    mark:SetMinMaxValues(0, 1)
    mark:SetValue(0)
    local tick = mark:CreateTexture(nil, "OVERLAY")
    tick:SetTexture(WHITE)
    tick:SetWidth(2)
    clip.pos, clip.mark, clip.tick = pos, mark, tick
    clip:Hide()
    cb.GUIKick = clip
    AnchorKick(clip, false, 100)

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
    cb:Hide()
    return cb
end

-- spare castbars, built in the background (Nameplates.lua prewarm driver)
function NP:CastbarPoolSize() return #castPool end
function NP:PrewarmCastbar()
    castPool[#castPool + 1] = self:NewCastbarKit(castHolder)
end

-- give a plate its castbar (pooled kit, else a new one) and start the element
-- fresh: always a new kit (the options preview never takes a spare one)
function NP:BuildCastbar(frame, fresh)
    if frame.Castbar then return frame.Castbar end
    local cb = (not fresh) and table.remove(castPool) or nil
    if cb then cb:SetParent(frame) else cb = self:NewCastbarKit(frame) end
    local level = frame:GetFrameLevel() + 3
    cb:SetFrameLevel(level)
    cb.GUIIconFrame:SetFrameLevel(level + 1)
    cb.GUIKick:SetFrameLevel(level + 2)
    cb.GUILayerF:SetFrameLevel(level + 4)
    cb:Hide()
    frame.Castbar = cb
    if frame.EnableElement and frame.IsElementEnabled and not frame:IsElementEnabled("Castbar") then
        frame:EnableElement("Castbar")
    end
    return cb
end

local TEXT_INSIDE = { LEFT = true, CENTER = true, RIGHT = true }

function NP:LayoutCastbar(frame, d, tdb)
    local cb = frame.Castbar
    if not cb then return end
    local db = self.db
    local cfg = db.castbar
    d.noCast = not (tdb.castbar and tdb.show) or tdb.nameOnly
    if d.noCast then cb:Hide() end

    local health = frame.Health
    local w, ch = tdb.width, cfg.height
    local ic = cfg.icon
    local left = ic.side ~= "RIGHT"
    local large = ic.show and ic.large and not tdb.nameOnly
    local iconW = (ic.show and not large) and (ch + 1) or 0
    NP.Place(cb, "TOP", health, "BOTTOM", left and iconW / 2 or -iconW / 2, -cfg.gap, w - iconW, ch)
    d.castW = w - iconW

    cb:SetStatusBarTexture(self:Statusbar(cfg.texture))
    GUI:SetBackdropColor(cb, cfg.bgColor[1], cfg.bgColor[2], cfg.bgColor[3], cfg.bgAlpha)
    local bc = db.border.color
    NP:SetEdge(cb, db.border.size, bc[1], bc[2], bc[3], 1)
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

    -- stripes / interrupt marker
    if not cfg.lockStripes then cb.GUILock:SetAlpha(0) end
    local k = cb.GUIKick
    local kt = cfg.kickTick
    k.tick:SetVertexColor(kt.color[1], kt.color[2], kt.color[3], 1)
    k.tick:SetWidth(math.max(1, kt.width or 2) * px)
    AnchorKick(k, k.mode == "channel", d.castW)
    if not kt.enabled then k:Hide() end
    self:UpdateCastFront(frame)
end
