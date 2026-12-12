-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: Resources - swing timer
--   Main hand / off hand / ranged bars that run with the auto attack swing.
--   Data comes from the game's own swing timer (PLAYER_SWING with the swing
--   duration, PLAYER_SWING_RANGE_UPDATE, C_SwingTimer) - WoW Forever has it.
--   Retail (Midnight) gives addons no swing data (no combat log): the bar
--   stays off there until the game offers C_SwingTimer, the options say so.
--   The fill is a duration object on the status bar (game-driven, smooth);
--   the light 20 Hz resource ticker only ends the swing and writes the text.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken or not CDM.RES then return end
CDM.broken = true

local RES = CDM.RES
local issecretvalue = issecretvalue or function() return false end
local pcall, type, ipairs, max, format = pcall, type, ipairs, math.max, string.format

local MOVER = "RES_Swing"
local SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"

local SW = { rows = {} }
RES.Swing = SW

local function DB() return RES:SwingDB() end

local function Available()
    return rawget(_G, "C_SwingTimer") ~= nil
end
RES.SwingAvailable = Available

local function SwingTypes()
    local E = Enum and Enum.PlayerSwingType
    return (E and E.MainHand) or 0, (E and E.OffHand) or 1, (E and E.Ranged) or 2
end

-- rows top to bottom; opt = profile switch, hKey = height setting
local MAIN, OFF, RANGED = SwingTypes()
local ROWS = {
    { key = "main",   type = MAIN,   opt = "mainHand", hKey = "height" },
    { key = "off",    type = OFF,    opt = "offHand",  hKey = "offHeight" },
    { key = "ranged", type = RANGED, opt = "ranged",   hKey = "height" },
}
local BY_TYPE = {}
for _, r in ipairs(ROWS) do BY_TYPE[r.type] = r end

local function Num(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v, v2 = pcall(fn, ...)
    if not ok then return nil end
    if issecretvalue(v) then v = nil end
    if issecretvalue(v2) then v2 = nil end
    return v, v2
end

local function HasOffHand()
    local _, off = Num(UnitAttackSpeed, "player")
    return type(off) == "number" and off > 0
end

local function HasRanged()
    local speed = Num(UnitRangedDamage, "player")
    return type(speed) == "number" and speed > 0
end

local function Equipped(r)
    if r.key == "off" then return HasOffHand() end
    if r.key == "ranged" then return HasRanged() end
    return true
end

local function Direction(deplete)
    local D = Enum and Enum.StatusBarTimerDirection
    if not D then return nil end
    return deplete and D.RemainingTime or D.ElapsedTime
end

-------------------------------------------------------------------------------
-- State
-------------------------------------------------------------------------------
SW.autoAttack = false    -- melee auto attack on (PLAYER_ENTER_COMBAT / LEAVE)
SW.autoRepeat = false    -- Auto Shot / Shoot (wand) on

local function Idle(row)
    row.active, row.manual, row.endTime = nil, nil, nil
    local sb = row.sb
    local deplete = DB().deplete
    -- a finished timer keeps painting its last state: an expired duration in
    -- the direction that paints the idle look, then the plain value
    if row.d and sb.SetTimerDuration then
        if pcall(row.d.SetTimeFromStart, row.d, GetTime() - 1, 0.001) then
            local D = Enum and Enum.StatusBarTimerDirection
            if D then pcall(sb.SetTimerDuration, sb, row.d, nil, deplete and D.ElapsedTime or D.RemainingTime) end
        end
    end
    if sb.ClearTimerDuration then pcall(sb.ClearTimerDuration, sb) end
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(deplete and 1 or 0)
    row.text:SetText("")
end

-------------------------------------------------------------------------------
-- Visibility / layout
-------------------------------------------------------------------------------
-- mover / root size: the switched-on rows this character can use (the
-- off-hand / ranged rows only with such a weapon equipped) - the same rows
-- the Edit Mode sample shows; changes only with the gear, not per swing
local function SizeSwing(db)
    local total, n = 0, 0
    for _, r in ipairs(ROWS) do
        if db[r.opt] and Equipped(r) then
            total = total + (db[r.hKey] or db.height)
            n = n + 1
        end
    end
    total = total + max(0, n - 1) * (db.spacing or 0)
    if total <= 0 then total = db.height end
    if SW.lastW ~= db.width or SW.lastH ~= total then
        SW.lastW, SW.lastH = db.width, total
        SW.root:SetSize(db.width, total)
        GUI:SetMoverSize(MOVER, db.width, total)
    end
end

local function RowWanted(r, db)
    if not db[r.opt] then return false end
    if GUI:IsUnlocked() then return Equipped(r) end
    if r.active then return true end
    if not Equipped(r) then return false end
    if db.alwaysShow then return true end
    if r.key == "ranged" then return SW.autoRepeat end
    return db.showAttacking and SW.autoAttack or false
end

function RES:LayoutSwing()
    if not SW.root then return end
    local db = DB()
    SizeSwing(db)
    local y = 0
    local any = false
    for _, r in ipairs(ROWS) do
        local row = SW.rows[r.key]
        local show = RowWanted(row, db)
        row.frame:SetShown(show)
        if show then
            local h = db[r.hKey] or db.height
            row.frame:ClearAllPoints()
            row.frame:SetPoint("TOPLEFT", SW.root, "TOPLEFT", 0, -y)
            row.frame:SetSize(db.width, h)
            row.frame:SetAlpha((db.checkRange and row.outOfRange and not GUI:IsUnlocked()) and (db.rangeAlpha or 0.35) or 1)
            y = y + h + (db.spacing or 0)
            any = true
        end
    end
    SW.any = any
    self:ApplySwingVisibility()
end

function RES:ApplySwingVisibility()
    if not SW.root then return end
    local db = DB()
    local show = db.enabled and SW.any and true or false
    if show and not GUI:IsUnlocked() then
        if db.instanceOnly then
            local inInst = IsInInstance and IsInInstance()
            if not CDM.Bool(inInst, false) then show = false end
        end
        if RES:InPetBattle() or RES:InVehicle() then show = false end
    end
    SW.root:SetAlpha(show and (db.alpha or 1) or 0)
end

-------------------------------------------------------------------------------
-- Timer
-------------------------------------------------------------------------------
local function Tick(now)
    local db = DB()
    local keep, ended = false, false
    for _, r in ipairs(ROWS) do
        local row = SW.rows[r.key]
        if row.active then
            local left = row.endTime - now
            if left <= 0 then
                Idle(row)
                ended = true
            else
                keep = true
                if row.manual then
                    local f = 1 - left / row.dur
                    row.sb:SetValue(db.deplete and (1 - f) or f)
                end
                if row.textOn then row.text:SetFormattedText("%.1f", left) end
            end
        end
    end
    if ended then RES:LayoutSwing() end
    return keep
end

local function Arm(row, dur)
    local db = DB()
    local sb = row.sb
    local now = GetTime()
    local armed = false
    if sb.SetTimerDuration and C_DurationUtil and C_DurationUtil.CreateDuration then
        row.d = row.d or C_DurationUtil.CreateDuration()
        if pcall(row.d.SetTimeFromStart, row.d, now, dur) then
            armed = pcall(sb.SetTimerDuration, sb, row.d, nil, Direction(db.deplete))
        end
    end
    row.manual = not armed or nil
    if row.manual then sb:SetMinMaxValues(0, 1) end
    row.active, row.dur, row.endTime = true, dur, now + dur
    local wasShown = row.frame:IsShown()
    if not wasShown then RES:LayoutSwing() end
    RES:Job("swing", Tick)
end

local function OnSwing(dur, swingType)
    local db = DB()
    if not (db.enabled and SW.root) then return end
    local row = BY_TYPE[swingType]
    row = row and SW.rows[row.key]
    if not row or not db[row.opt] then return end
    if issecretvalue(dur) or type(dur) ~= "number" or dur <= 0 then return end
    Arm(row, dur)
end

-------------------------------------------------------------------------------
-- Blizzard's own swing timer (CVar showSwingTimer); the old value is kept in
-- the profile and put back when ours is turned off again
-------------------------------------------------------------------------------
local function GetCV(name)
    local fn = (C_CVar and C_CVar.GetCVar) or GetCVar
    return Num(fn, name)
end
local function SetCV(name, v)
    local fn = (C_CVar and C_CVar.SetCVar) or SetCVar
    if fn then pcall(fn, name, v) end
end

function RES:ApplyBlizzardSwing()
    if not Available() then return end
    local db = DB()
    local cur = GetCV("showSwingTimer")
    if cur == nil then return end
    if db.enabled and db.hideBlizzard then
        if tostring(cur) ~= "0" then
            db.blizzSaved = tostring(cur)
            SetCV("showSwingTimer", "0")
        end
    elseif db.blizzSaved then
        SetCV("showSwingTimer", db.blizzSaved)
        db.blizzSaved = nil
    end
end

-------------------------------------------------------------------------------
-- Style
-------------------------------------------------------------------------------
local function StyleRow(row, db)
    local r = row.def
    local bgR, bgG, bgB, bgA = RES:BackgroundColor({ bgMode = db.bgMode, bgColor = db.bgColor, colorMode = "" })
    RES.StyleBox(row.frame, db, bgR, bgG, bgB, bgA)
    local inset = RES.BorderInset(row.frame, db.border)
    local sb = row.sb
    sb:ClearAllPoints()
    sb:SetPoint("TOPLEFT", row.frame, "TOPLEFT", inset, -inset)
    sb:SetPoint("BOTTOMRIGHT", row.frame, "BOTTOMRIGHT", -inset, inset)
    sb:SetStatusBarTexture(RES:TextureFile(db.texture))
    sb:SetReverseFill(db.reverse and true or false)
    local cr, cg, cb
    if r.key == "off" then
        cr, cg, cb = CDM:ResolveColor(db.offColorMode, db.offColor)
    else
        cr, cg, cb = CDM:ResolveColor(db.colorMode, db.color)
    end
    sb:SetStatusBarColor(cr, cg, cb, 1)
    local h = db[r.hKey] or db.height
    local spark = row.spark
    spark:ClearAllPoints()
    spark:SetPoint("CENTER", sb:GetStatusBarTexture(), db.reverse and "LEFT" or "RIGHT", 0, 0)
    spark:SetSize(max(6, h * 0.6), h * 1.8)
    local sc = db.sparkColor
    spark:SetVertexColor(sc[1], sc[2], sc[3], sc[4] or 1)
    spark:SetShown(db.spark and true or false)
    -- timer text: main hand and ranged only (the off hand bar is thin)
    local t = db.timer
    row.textOn = t.show ~= false and r.key ~= "off"
    CDM:ApplyFont(row.text, t)
    row.text:ClearAllPoints()
    row.text:SetPoint(t.point or "RIGHT", row.frame, t.point or "RIGHT", t.x or 0, t.y or 0)
    row.text:SetShown(row.textOn)
end

local function Row(r)
    local row = SW.rows[r.key]
    if row then return row end
    local f = CreateFrame("Frame", nil, SW.root)
    f:EnableMouse(false)
    GUI:CreateBackdrop(f)
    local sb = RES.NewStatusBar(f)
    local over = CreateFrame("Frame", nil, f)
    over:SetAllPoints(f)
    over:SetFrameLevel(sb:GetFrameLevel() + 4)
    local spark = over:CreateTexture(nil, "OVERLAY")
    spark:SetTexture(SPARK)
    spark:SetBlendMode("ADD")
    local text = over:CreateFontString(nil, "OVERLAY")
    text:SetFontObject(GameFontHighlightSmall)
    text:SetWordWrap(false)
    f:Hide()
    row = { def = r, key = r.key, type = r.type, opt = r.opt, frame = f, sb = sb, spark = spark, text = text }
    SW.rows[r.key] = row
    return row
end

function RES:RefreshSwing()
    if not SW.root then return end
    local db = DB()
    GUI:SetMoverEnabled(MOVER, db.enabled and true or false)
    SW.root:SetShown(db.enabled and true or false)
    SW.root:SetFrameStrata(db.strata or "MEDIUM")
    SizeSwing(db)
    for _, r in ipairs(ROWS) do
        local row = Row(r)
        StyleRow(row, db)
        if GUI:IsUnlocked() and not row.active then
            row.sb:SetMinMaxValues(0, 1)
            row.sb:SetValue(0.6)
            if row.textOn then row.text:SetText("1.4") end
        elseif not row.active then
            Idle(row)
        end
        pcall(C_SwingTimer and C_SwingTimer.EnableRangeCheck, r.type, (db.enabled and db.checkRange) and true or false)
    end
    self:ApplyBlizzardSwing()
    self:LayoutSwing()
end

-------------------------------------------------------------------------------
-- Setup (only where the game has swing data)
-------------------------------------------------------------------------------
local Events = {}
function RES:SetupSwing()
    if SW.root or not Available() then return end
    local holder = GUI:CreateMover(MOVER, "Resources: Swing Timer", 240, 10, { "TOP", "CENTER", 0, -190 })
    local root = CreateFrame("Frame", nil, UIParent)
    root:SetPoint("TOP", holder, "TOP")
    root:EnableMouse(false)
    SW.root = root
    for _, r in ipairs(ROWS) do Row(r) end
    if self.SwingEditTabs then GUI:SetMoverSettings(MOVER, self:SwingEditTabs()) end

    local function Reg(ev, fn) pcall(GUI.RegisterEvent, GUI, ev, Events, fn) end
    Reg("PLAYER_SWING", function(_, _, dur, swingType) OnSwing(dur, swingType) end)
    Reg("PLAYER_SWING_RANGE_UPDATE", function(_, _, swingType, inRange, checks)
        local r = BY_TYPE[swingType]
        local row = r and SW.rows[r.key]
        if not row then return end
        local out = false
        if not issecretvalue(checks) and checks and not issecretvalue(inRange) then out = not inRange end
        if row.outOfRange ~= out then
            row.outOfRange = out
            RES:LayoutSwing()
        end
    end)
    Reg("PLAYER_ENTER_COMBAT", function() SW.autoAttack = true; RES:LayoutSwing() end)
    Reg("PLAYER_LEAVE_COMBAT", function() SW.autoAttack = false; RES:LayoutSwing() end)
    Reg("START_AUTOREPEAT_SPELL", function() SW.autoRepeat = true; RES:LayoutSwing() end)
    Reg("STOP_AUTOREPEAT_SPELL", function() SW.autoRepeat = false; RES:LayoutSwing() end)
    pcall(GUI.RegisterUnitEvent, GUI, "UNIT_INVENTORY_CHANGED", Events, function() RES:LayoutSwing() end, "player")
    Reg("ZONE_CHANGED_NEW_AREA", function() RES:ApplySwingVisibility() end)
    self:RefreshSwing()
end

CDM.broken = nil
