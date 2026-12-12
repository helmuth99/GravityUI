-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: Resources - GCD bar
--   A thin bar that runs with the global cooldown (spell 61304; WoW Forever:
--   GUI.Compat.GetGCDSpell). The game
--   drives the fill from a duration object (StatusBar:SetTimerDuration), so
--   no values are read in Lua and it keeps working while cooldown data is
--   secret. Only the plain isActive flag decides when the bar is shown.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken or not CDM.RES then return end
CDM.broken = true

local RES = CDM.RES
local Plain = RES.Plain
local issecretvalue = issecretvalue or function() return false end
local pcall, type, max = pcall, type, math.max

local MOVER = "RES_GCD"
local WINDOW = 1.6                -- longest possible GCD
local SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"

local G = {}
RES.GCD = G

local function DB() return RES:GCDDB() end

-- reference spell of the global cooldown (61304 on Retail, WoW Forever differs)
local function GCDSpell()
    local C = GUI.Compat
    return (C and C.GetGCDSpell and C.GetGCDSpell()) or 61304
end
local Swapping = CDM.Swapping

local function Num(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if ok then return v end
end

-- true / false when known, nil when the game only answers with secrets
local function ReadGCD()
    if not (C_Spell and C_Spell.GetSpellCooldown) then return false end
    local ok, info = pcall(C_Spell.GetSpellCooldown, GCDSpell())
    if not ok or type(info) ~= "table" then return false end
    local active = info.isActive
    if issecretvalue(active) then active = nil end
    if active == nil then
        local d = info.duration
        if Plain(d) then active = d > 0 end
    end
    return active, info
end

local function CastingNow()
    local c = UnitCastingInfo and UnitCastingInfo("player")
    if issecretvalue(c) or c ~= nil then return true end
    local ch = UnitChannelInfo and UnitChannelInfo("player")
    if issecretvalue(ch) or ch ~= nil then return true end
    return false
end

local function Direction(db, idleFull)
    local D = Enum and Enum.StatusBarTimerDirection
    if not D then return nil end
    if idleFull ~= nil then return idleFull and D.ElapsedTime or D.RemainingTime end
    return db.deplete and D.RemainingTime or D.ElapsedTime
end

-------------------------------------------------------------------------------
-- Visuals
-------------------------------------------------------------------------------
function RES:ApplyGCDVisibility()
    if not G.root then return end
    local db = DB()
    local show = db.enabled and true or false
    if show and not GUI:IsUnlocked() then
        if db.instanceOnly then
            local inInst = IsInInstance and IsInInstance()
            if not CDM.Bool(inInst, false) then show = false end
        end
        if show and not G.active and not db.alwaysShow then show = false end
    end
    G.root:SetAlpha(show and (db.alpha or 1) or 0)
end

local function Idle()
    local db = DB()
    G.active = nil
    local sb = G.sb
    if not sb then return end
    -- a finished timer keeps painting its last state: re-arm a fresh duration
    -- in the direction that paints the idle look, then set the plain value
    local dur = not Swapping() and C_Spell and C_Spell.GetSpellCooldownDuration and Num(C_Spell.GetSpellCooldownDuration, GCDSpell())
    if dur and sb.SetTimerDuration then pcall(sb.SetTimerDuration, sb, dur, nil, Direction(db, db.idleFull)) end
    if sb.ClearTimerDuration then pcall(sb.ClearTimerDuration, sb) end
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(db.idleFull and 1 or 0)
    RES:ApplyGCDVisibility()
end

-- ticker job while a GCD runs (hoisted: no closure per arm). The cooldown is
-- read only once it can have ended: before the plain end time it is still
-- running, and while the answers are secret a read tells nothing (the
-- engine-driven bar runs on its own; the window closes it at the latest).
local function GCDJob(t)
    if not G.active then return false end
    if Swapping() then
        if t > G.windowEnd then Idle() return false end
        return true
    end
    if t > G.windowEnd then
        Idle()
        return false
    end
    local endAt = G.endAt
    if (endAt and t < endAt) or (not endAt and G.engine) then
        -- still running: no query
    elseif ReadGCD() == false then
        Idle()
        return false
    end
    local m = G.manual
    if m then
        local f = math.min(1, math.max(0, (t - m.start) / m.dur))
        G.sb:SetValue(DB().deplete and (1 - f) or f)
    end
    return true
end

local function Arm(info)
    local db = DB()
    local sb = G.sb
    local now = GetTime()
    local armed = false
    local dur = C_Spell.GetSpellCooldownDuration and Num(C_Spell.GetSpellCooldownDuration, GCDSpell())
    if dur and sb.SetTimerDuration then
        armed = pcall(sb.SetTimerDuration, sb, dur, nil, Direction(db))
    end
    G.engine = armed or nil
    G.manual = nil
    -- plain end of this GCD (nil while the answers are secret)
    local s, d = info and info.startTime, info and info.duration
    if Plain(s) and Plain(d) and type(s) == "number" and type(d) == "number" then
        G.endAt = s + d
    else
        G.endAt = nil
    end
    if not armed and G.endAt and d > 0 then
        -- fallback: plain start / duration, driven by the ticker
        G.manual = { start = s, dur = d }
        sb:SetMinMaxValues(0, 1)
        armed = true
    end
    if not armed then return end
    local was = G.active
    G.active = true
    G.windowEnd = now + WINDOW
    if not was then RES:ApplyGCDVisibility() end
    RES:Job("gcd", GCDJob)
end

local function Capture(fromCooldownEvent)
    local db = DB()
    if not db.enabled or not G.sb then return end
    if Swapping() then return end   -- Forever dual-spec switch: no cooldown queries
    if db.instantOnly and CastingNow() then return end
    local active, info = ReadGCD()
    if active == true then
        -- the same GCD re-armed is harmless (same timeline)
        Arm(info)
    elseif active == nil and (not fromCooldownEvent or G.active) then
        -- secret answer: assume a GCD runs; the window closes it at the latest
        Arm(info)
    end
end

function RES:StyleGCD()
    if not G.root then return end
    local db = DB()
    local vertical = db.orientation == "VERTICAL"
    local w, h = db.width, db.height
    if vertical then w, h = h, w end
    G.root:SetSize(w, h)
    G.root:SetFrameStrata(db.strata or "MEDIUM")
    if G.lastW ~= w or G.lastH ~= h then
        G.lastW, G.lastH = w, h
        GUI:SetMoverSize(MOVER, w, h)
    end
    local bgR, bgG, bgB, bgA = RES:BackgroundColor({ bgMode = db.bgMode, bgColor = db.bgColor, colorMode = "" })
    RES.StyleBox(G.box, db, bgR, bgG, bgB, bgA)
    local inset = RES.BorderInset(G.root, db.border)
    local sb = G.sb
    sb:ClearAllPoints()
    sb:SetPoint("TOPLEFT", G.box, "TOPLEFT", inset, -inset)
    sb:SetPoint("BOTTOMRIGHT", G.box, "BOTTOMRIGHT", -inset, inset)
    sb:SetStatusBarTexture(RES:TextureFile(db.texture))
    RES.OrientBar(sb, vertical)
    sb:SetReverseFill(db.reverse and true or false)
    local r, g, b = CDM:ResolveColor(db.colorMode, db.color)
    sb:SetStatusBarColor(r, g, b, 1)
    -- spark rides the moving edge of the fill texture
    local spark = G.spark
    spark:ClearAllPoints()
    local fill = sb:GetStatusBarTexture()
    local edge
    if vertical then edge = db.reverse and "BOTTOM" or "TOP" else edge = db.reverse and "LEFT" or "RIGHT" end
    spark:SetPoint("CENTER", fill, edge, 0, 0)
    if vertical then
        spark:SetSize(w * 1.8, max(6, w * 0.6))
        spark:SetRotation(math.pi / 2)
    else
        spark:SetSize(max(6, h * 0.6), h * 1.8)
        spark:SetRotation(0)
    end
    local sc = db.sparkColor
    spark:SetVertexColor(sc[1], sc[2], sc[3], sc[4] or 1)
    spark:SetShown(db.spark and true or false)
end

function RES:RefreshGCD()
    if not G.root then return end
    local db = DB()
    GUI:SetMoverEnabled(MOVER, db.enabled and true or false)
    G.root:SetShown(db.enabled and true or false)
    self:StyleGCD()
    if GUI:IsUnlocked() and db.enabled and not G.active then
        G.sb:SetMinMaxValues(0, 1)
        G.sb:SetValue(0.6)
    elseif not G.active then
        Idle()
    end
    self:ApplyGCDVisibility()
end

-------------------------------------------------------------------------------
-- Setup
-------------------------------------------------------------------------------
local Events = {}
function RES:SetupGCD()
    if G.root then return end
    local holder = GUI:CreateMover(MOVER, "Resources: GCD", 240, 4, { "TOP", "CENTER", 0, -120 })
    local root = CreateFrame("Frame", nil, UIParent)
    root:SetPoint("CENTER", holder, "CENTER")
    root:EnableMouse(false)
    local box = CreateFrame("Frame", nil, root)
    box:SetAllPoints(root)
    GUI:CreateBackdrop(box)
    local sb = RES.NewStatusBar(box)
    local over = CreateFrame("Frame", nil, root)
    over:SetAllPoints(root)
    over:SetFrameLevel(sb:GetFrameLevel() + 4)
    local spark = over:CreateTexture(nil, "OVERLAY")
    spark:SetTexture(SPARK)
    spark:SetBlendMode("ADD")
    G.root, G.box, G.sb, G.spark = root, box, sb, spark
    if self.GCDEditTabs then GUI:SetMoverSettings(MOVER, self:GCDEditTabs()) end

    -- captures from cooldown / cast events: one per frame (hoisted callback +
    -- pending flag; any cast event in the burst makes it a hard capture).
    -- Channels report SUCCEEDED before CHANNEL_START, so the next frame suits.
    local capPending, capSoft = false, true
    local function CaptureFlush()
        capPending = false
        local soft = capSoft
        capSoft = true
        Capture(soft)
    end
    local function QueueCapture(fromCooldownEvent)
        if not fromCooldownEvent then capSoft = false end
        if capPending then return end
        capPending = true
        C_Timer.After(0, CaptureFlush)
    end
    GUI:RegisterEvent("SPELL_UPDATE_COOLDOWN", Events, function() QueueCapture(true) end)
    local function Hard()
        if DB().instantOnly then
            Idle()
        else
            QueueCapture(false)
        end
    end
    local function Stop()
        if not G.active then return end      -- nothing to end (spammed FAILED, bar off)
        if Swapping() then return end
        local active = ReadGCD()
        if active == false and G.active then Idle() end
    end
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_START", Events, Hard, "player")
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", Events, Hard, "player")
    pcall(GUI.RegisterUnitEvent, GUI, "UNIT_SPELLCAST_EMPOWER_START", Events, Hard, "player")
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", Events, function() QueueCapture(false) end, "player")
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_STOP", Events, Stop, "player")
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", Events, Stop, "player")
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", Events, Stop, "player")
    GUI:RegisterEvent("ZONE_CHANGED_NEW_AREA", Events, function() RES:ApplyGCDVisibility() end)
    self:RefreshGCD()
end

CDM.broken = nil
