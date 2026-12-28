-------------------------------------------------------------------------------
-- GravityUI - Nameplates: health colors, threat, execute range, quest mobs
--
-- Priority (first match wins):
--   tapped > threat (enemy NPCs, see below) > focus color > target color >
--   quest mob > player class / custom color > mob type (boss, mini-boss,
--   caster) > reaction
-- Threat: UnitThreatSituation is used only while it is a plain number. The
-- off-tank check folds a possibly secret "is tanking" flag per color channel
-- with C_CurveUtil.EvaluateColorValueFromBoolean; the result only goes into
-- SetStatusBarColor (never compared or cached).
-------------------------------------------------------------------------------
local _, GUI = ...
local NP = GUI:GetModule("Nameplates")
if not NP then return end
local U = GUI.Utils

local issecretvalue = NP.issecretvalue
local Plain = NP.Plain
local type, ipairs, pcall = type, ipairs, pcall

local EV = C_CurveUtil and C_CurveUtil.EvaluateColorValueFromBoolean

-------------------------------------------------------------------------------
-- Role / group helpers
-------------------------------------------------------------------------------
function NP:IsTank()
    local role = self.db.threat.role
    if role == "tank" then return true end
    if role == "dps" then return false end
    if self.roleDirty or self.tankCache == nil then
        self.roleDirty = false
        local spec = GetSpecialization and GetSpecialization()
        local r = spec and GetSpecializationRole and GetSpecializationRole(spec)
        self.tankCache = r == "TANK"
    end
    return self.tankCache
end

function NP:OtherTanks()
    if self.tanksDirty or not self.tanks then
        self.tanksDirty = false
        local list = {}
        local raid = IsInRaid()
        local n = GetNumGroupMembers() or 0
        for i = 1, n do
            local u = (raid and "raid" or "party") .. i
            if UnitExists(u) and not Plain(UnitIsUnit(u, "player")) and Plain(UnitGroupRolesAssigned(u)) == "TANK" then
                list[#list + 1] = u
                if #list >= 3 then break end
            end
        end
        self.tanks = list
    end
    return self.tanks
end

function NP:ThreatActive()
    local t = self.db.threat
    if not t.enabled then return false end
    if t.where == "always" then return true end
    if t.where == "group" then return IsInGroup() or UnitExists("pet") end
    local inInstance, kind = IsInInstance()
    return inInstance and (kind == "party" or kind == "raid" or kind == "scenario") or false
end

-- r, g, b folded towards the off-tank color for every other tank that holds
-- the mob (flags may be secret; evaluated by the client)
--
-- 12.2: a secret isTanking carries no Toggle capability (EV refuses it).
-- The scaled threat percent (Scalar) is 100 exactly for the unit the mob is
-- on, so a step color curve (base color below 100, off-tank color from 100)
-- answers the same, as a Color the bar takes. Curve points cannot be
-- secret: only while r, g, b are still plain (the first such tank counts).
local offTankCurves, offTankCurveCount = {}, 0
local function OffTankCurve(r, g, b, oc)
    local key = ("%.3f,%.3f,%.3f|%.3f,%.3f,%.3f"):format(r, g, b, oc[1], oc[2], oc[3])
    local c = offTankCurves[key]
    if c then return c end
    -- a dragged color picker makes a pair per step: start over then
    if offTankCurveCount >= 32 then wipe(offTankCurves) offTankCurveCount = 0 end
    c = C_CurveUtil.CreateColorCurve()
    c:SetType(Enum.LuaCurveType.Step)
    c:AddPoint(0, CreateColor(r, g, b, 1))
    c:AddPoint(100, CreateColor(oc[1], oc[2], oc[3], 1))
    offTankCurves[key] = c
    offTankCurveCount = offTankCurveCount + 1
    return c
end

local function OffTankFold122(r, g, b, oc, pct)
    if issecretvalue(r) or issecretvalue(g) or issecretvalue(b) or type(pct) ~= "number" then return r, g, b end
    local ok, col = pcall(OffTankCurve, r, g, b, oc)
    if ok and col then ok, col = pcall(col.Evaluate, col, pct) end
    if not (ok and col) then return r, g, b end
    return col:GetRGB()
end

local function OffTankFold(unit, r, g, b, oc)
    for _, tok in ipairs(NP:OtherTanks()) do
        local ok, isTanking, _, pct = pcall(UnitDetailedThreatSituation, tok, unit)
        if ok and GUI.is122 and not GUI.Compat.Takes("UnitDetailedThreatSituation:isTanking", "Toggle", isTanking) then
            r, g, b = OffTankFold122(r, g, b, oc, pct)
        elseif ok and type(isTanking) == "boolean" then
            if EV then
                r = EV(isTanking, oc[1], r)
                g = EV(isTanking, oc[2], g)
                b = EV(isTanking, oc[3], b)
            elseif not issecretvalue(isTanking) and isTanking then
                r, g, b = oc[1], oc[2], oc[3]
            end
        end
    end
    return r, g, b
end

-- threat color or nil; 4th return = possibly secret (fold)
function NP:ThreatColor(unit)
    local status = UnitThreatSituation("player", unit)
    if issecretvalue(status) or type(status) ~= "number" then return nil end
    local t = self.db.threat
    if self:IsTank() then
        local c = t.tank
        if status >= 3 then
            if c.aggroEnabled then return c.aggro[1], c.aggro[2], c.aggro[3] end
            return nil
        end
        if status >= 1 then return c.losing[1], c.losing[2], c.losing[3] end
        local r, g, b = c.noAggro[1], c.noAggro[2], c.noAggro[3]
        if c.offTankEnabled and #self:OtherTanks() > 0 then
            r, g, b = OffTankFold(unit, r, g, b, c.offTank)
            return r, g, b, true
        end
        return r, g, b
    end
    -- damage dealers / healers: only meaningful when somebody else can tank
    if t.where ~= "always" and not (IsInGroup() or UnitExists("pet")) then return nil end
    local c = t.dps
    if status >= 2 then return c.aggro[1], c.aggro[2], c.aggro[3] end
    if status == 1 then return c.near[1], c.near[2], c.near[3] end
    if c.safeEnabled then return c.safe[1], c.safe[2], c.safe[3] end
    return nil
end

-------------------------------------------------------------------------------
-- Mob type (enemy NPCs)
-------------------------------------------------------------------------------
local function MobType(unit)
    local cls = Plain(UnitClassification(unit))
    if cls == "worldboss" or Plain(UnitIsBossMob and UnitIsBossMob(unit)) then return "boss" end
    local level = Plain(UnitEffectiveLevel and UnitEffectiveLevel(unit))
    if level and level < 0 then return "boss" end
    if UnitIsLieutenant and Plain(UnitIsLieutenant(unit)) then return "miniboss" end
    if cls == "elite" or cls == "rareelite" then
        local mine = Plain(UnitEffectiveLevel and UnitEffectiveLevel("player"))
        if level and mine and level > mine then return "miniboss" end
    end
    local mana = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
    if UnitHasPowerType then
        if Plain(NP.SafeCall(UnitHasPowerType, unit, mana)) then return "caster" end
    elseif Plain(UnitPowerType(unit)) == mana then
        return "caster"
    end
    return nil
end
NP.MobType = MobType

-------------------------------------------------------------------------------
-- Resolve
-------------------------------------------------------------------------------
local function ClassColorOf(unit)
    local _, cls = UnitClass(unit)
    if issecretvalue(cls) then
        local col = C_ClassColor and C_ClassColor.GetClassColor(cls)
        if col then
            local r, g, b = col:GetRGB()
            return r, g, b, true
        end
        return nil
    end
    if cls then return U.ClassColor(cls) end
end

function NP:ResolveHealthColor(frame, unit, d)
    local db = self.db
    local c = db.colors
    local ptype = d.ptype
    local tdb = self:TypeDB(ptype)

    if ptype == "personal" then
        local r, g, b, secret = ClassColorOf("player")
        if secret or r then return r, g, b, secret end
    end
    if c.tapped.enabled and not Plain(UnitPlayerControlled(unit)) and Plain(UnitIsTapDenied(unit)) then
        local r, g, b = self:TappedColor()
        return r, g, b
    end
    if ptype == "enemyNPC" and tdb.threat and self:ThreatActive() then
        local r, g, b, secret = self:ThreatColor(unit)
        if secret or r then return r, g, b, secret end
    end
    if d.isFocus and c.focus.enabled then
        return c.focus.color[1], c.focus.color[2], c.focus.color[3]
    end
    if d.isTarget and c.target.enabled then
        return c.target.color[1], c.target.color[2], c.target.color[3]
    end
    if c.quest.enabled and self:IsQuestMob(frame) then
        return c.quest.color[1], c.quest.color[2], c.quest.color[3]
    end
    local mode = tdb.healthColor
    if mode == "custom" then
        return tdb.customColor[1], tdb.customColor[2], tdb.customColor[3]
    end
    if mode == "class" and Plain(UnitIsPlayer(unit)) then
        local r, g, b, secret = ClassColorOf(unit)
        if secret or r then return r, g, b, secret end
    end
    if ptype == "enemyNPC" then
        local kind = (tdb.mobColors or c.trash.enabled) and MobType(unit) or nil
        -- trash (non-elite) color: below boss / mini-boss, above caster
        if c.trash.enabled and kind ~= "boss" and kind ~= "miniboss" then
            local cls = Plain(UnitClassification(unit))
            if (cls == "normal" or cls == "minus" or cls == "trivial")
                and (not c.trash.dungeonOnly or select(2, IsInInstance()) == "party") then
                local t = c.trash.color
                return self:Darken(unit, t[1], t[2], t[3])
            end
        end
        local mc = tdb.mobColors and kind and c.mobTypes[kind]
        if mc then return self:Darken(unit, mc[1], mc[2], mc[3]) end
    end
    local reaction = Plain(UnitReaction(unit, "player"))
    local key = reaction and NP.REACTION_KEY[reaction]
    if not key then key = Plain(UnitIsEnemy("player", unit)) and "hostile" or "friendly" end
    local r, g, b = self:ReactionColor(key)
    if ptype == "enemyNPC" then return self:Darken(unit, r, g, b) end
    return r, g, b
end

-- out-of-combat enemies a bit darker (a secret / unknown state counts as "out of combat")
function NP:Darken(unit, r, g, b)
    if self.db.colors.darkenOOC and Plain(UnitAffectingCombat(unit)) ~= true then
        return r * 0.6, g * 0.6, b * 0.6
    end
    return r, g, b
end

function NP:UpdateHealthColor(frame)
    local d = self:FD(frame)
    local unit = d.unit or frame.__unit
    if not unit or not d.ptype then return end
    -- bar hidden (name-only / hidden type): nothing to color; a later layout
    -- that shows the bar is followed by a full oUF / forced color update
    if not frame.Health:IsShown() then return end
    -- r / g / b may be secret (folded threat, secret class): never test them
    local r, g, b, secret = self:ResolveHealthColor(frame, unit, d)
    if secret or r then frame.Health:SetStatusBarColor(r, g, b) end
end

-- health-only events: the color does not depend on health
local HEALTH_ONLY = {
    UNIT_HEALTH = true, UNIT_MAXHEALTH = true, UNIT_HEAL_PREDICTION = true,
    UNIT_ABSORB_AMOUNT_CHANGED = true, UNIT_HEAL_ABSORB_AMOUNT_CHANGED = true,
    UNIT_MAX_HEALTH_MODIFIERS_CHANGED = true,
}

-- oUF Health.UpdateColor override (faction / flags / threat events + forced updates)
function NP:HealthColorPath(frame, event, unit)
    if HEALTH_ONLY[event] then return end
    if not unit or frame.__unit ~= unit then return end
    if event == "UNIT_FACTION" or event == "UNIT_FLAGS" then self:Step(self.CheckType, self, frame) end
    self:Step(self.UpdateHealthColor, self, frame)
    if event == "UNIT_FLAGS" or event == "UNIT_THREAT_LIST_UPDATE" then
        self:Step(self.UpdateAlphaScale, self, frame)   -- out-of-combat fade
    end
end

-------------------------------------------------------------------------------
-- Execute range: color curve on health percent (red below the threshold,
-- black above; the overlay uses ADD blending so black adds nothing)
-------------------------------------------------------------------------------
-- the curve is a step at execT: below = execOn, above = black; with a plain
-- health percent the same answer is found in Lua (no Color object per event)
local execState = setmetatable({}, { __mode = "k" })   -- frame -> 1 (on) / 0 (off) applied
local execAt = setmetatable({}, { __mode = "k" })      -- frame -> last curve evaluation

function NP:RebuildExecuteCurve()
    self.execCurve = nil
    wipe(execState)
    local e = self.db.colors.execute
    if not (e.enabled and C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return end
    local curve = C_CurveUtil.CreateColorCurve()
    local t = U.Clamp((tonumber(e.percent) or 20) / 100, 0.01, 0.99)
    local on = CreateColor(e.color[1], e.color[2], e.color[3], 1)
    local off = CreateColor(0, 0, 0, 1)
    curve:AddPoint(0, on)
    curve:AddPoint(t, on)
    curve:AddPoint(t + 0.0001, off)
    curve:AddPoint(1, off)
    self.execCurve = curve
    self.execT = t
    self.execOn = { on:GetRGBA() }
end

local EXEC_OFF = { 0, 0, 0, 1 }
local EXEC_THROTTLE = 0.1

local function ApplyExecute(tex, unit, curve)
    local col
    if GUI.is122 then
        -- 12.2: UnitHealthPercent with a curve answers Scalar / Format only
        -- (no Color for SetVertexColor): the curve is evaluated with the
        -- percent itself (Scalar), which answers a Color with that capability
        col = curve:Evaluate(UnitHealthPercent(unit, true))
    else
        col = UnitHealthPercent(unit, true, curve)
    end
    tex:SetVertexColor(col:GetRGBA())
end

-- secret health: the curve path (a Color object per call) runs at most every
-- EXEC_THROTTLE per plate; a skipped update is replayed once at the end, so
-- the overlay always ends on the current state (at most 0.1 s late)
local execPending, execQueued = {}, false
local function FlushExecute()
    execQueued = false
    for frame, unit in pairs(execPending) do
        execPending[frame] = nil
        if frame.__unit == unit then NP:Step(NP.UpdateExecute, NP, frame, unit, true) end
    end
end

-- force: no throttle (plate setup / replay)
function NP:UpdateExecute(frame, unit, force)
    local tex = frame.GUIExecute
    if not tex then return end
    local d = self:FD(frame)
    local curve = self.execCurve
    if not (curve and (d.ptype == "enemyNPC" or d.ptype == "enemyPlayer")) then
        execState[frame] = nil
        tex:Hide()
        return
    end
    local okP, pct = pcall(UnitHealthPercent, unit, true)
    if okP and type(pct) == "number" and not issecretvalue(pct) then
        local t = self.execT
        local state = (pct <= t and 1) or (pct >= t + 0.0001 and 0) or nil
        if state then
            if execState[frame] ~= state or not tex:IsShown() then
                execState[frame] = state
                local c = (state == 1) and self.execOn or EXEC_OFF
                tex:SetVertexColor(c[1], c[2], c[3], c[4])
                tex:Show()
            end
            return
        end
    end
    execState[frame] = nil
    local now = GetTime()
    if not force then
        local last = execAt[frame]
        if last and now - last < EXEC_THROTTLE then
            execPending[frame] = unit
            if not execQueued then
                execQueued = true
                C_Timer.After(EXEC_THROTTLE, FlushExecute)
            end
            return
        end
    end
    execAt[frame] = now
    if pcall(ApplyExecute, tex, unit, curve) then tex:Show() else tex:Hide() end
end

-------------------------------------------------------------------------------
-- Quest mobs (open world only; tooltip scan, every field secret-checked)
-------------------------------------------------------------------------------
local function ScanQuest(unit)
    local data = C_TooltipInfo and C_TooltipInfo.GetUnit(unit)
    if issecretvalue(data) or type(data) ~= "table" then return false end
    local lines = data.lines
    if issecretvalue(lines) or type(lines) ~= "table" then return false end
    local LT = Enum and Enum.TooltipDataLineType
    local objective = LT and LT.QuestObjective
    if not objective then return false end
    for _, line in ipairs(lines) do
        if not issecretvalue(line) and type(line) == "table" then
            local kind = line.type
            if not issecretvalue(kind) and kind == objective then
                local done = line.completed
                if not issecretvalue(done) and done == false then return true end
            end
        end
    end
    return false
end

local function QuestEligible(d)
    local db = NP.db
    return d.unit and not NP.inInstance and (d.ptype == "enemyNPC" or d.ptype == "friendlyNPC")
        and not NP:TypeDB(d.ptype).nameOnly
        and (db.colors.quest.enabled or db.icons.quest.enabled) and true or false
end

-- tooltip scans run batched, a few per frame (never in the plate-add path)
local QUEST_SCANS_PER_FRAME = 4
local questQueue, questScanPending = {}, false
local function RunQuestScans()
    questScanPending = false
    local n = 0
    for frame, unit in pairs(questQueue) do
        questQueue[frame] = nil
        local d = NP:FD(frame)
        if d.unit == unit then
            local q = false
            if QuestEligible(d) then
                local ok, res = pcall(ScanQuest, unit)
                q = ok and res == true
            end
            local was = d.quest or false
            d.quest = q
            if q ~= was then
                NP:Step(NP.UpdateIcons, NP, frame)
                NP:Step(NP.UpdateHealthColor, NP, frame)
            end
            n = n + 1
            if n >= QUEST_SCANS_PER_FRAME then break end
        end
    end
    if next(questQueue) and not questScanPending then
        questScanPending = true
        C_Timer.After(0, RunQuestScans)
    end
end

local function QueueQuestScan(frame, unit)
    questQueue[frame] = unit
    if not questScanPending then
        questScanPending = true
        C_Timer.After(0, RunQuestScans)
    end
end

-- cached result; unknown = false until the batched scan has run
function NP:IsQuestMob(frame)
    local d = self:FD(frame)
    if d.quest ~= nil then return d.quest end
    if not QuestEligible(d) then return false end
    QueueQuestScan(frame, d.unit)
    return false
end

local questPending = false
function NP:QueueQuestRefresh()
    if questPending then return end
    questPending = true
    C_Timer.After(0.5, function()
        questPending = false
        for frame in pairs(NP.plates) do
            local d = NP:FD(frame)
            -- rescan; the old result stays visible until the new one is in
            if d.quest ~= nil and d.unit then QueueQuestScan(frame, d.unit) end
        end
    end)
end
