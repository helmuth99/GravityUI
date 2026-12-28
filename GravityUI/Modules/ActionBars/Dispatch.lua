-------------------------------------------------------------------------------
-- GravityUI - Action Bars: live button state
--   one central dispatcher (content, cooldowns, charges, counts), range,
--   usable colors, proc glows, assisted highlight, pet / stance painting,
--   bar dormancy and the control events (bindings, grid, vehicle, combat).
-- Secret values (12.x): cooldowns only through duration objects, issecretvalue
-- before every comparison, reads that may throw are pcall'd.
-------------------------------------------------------------------------------
local _, GUI = ...
local AB = GUI:GetModule("ActionBars")

local issecretvalue = issecretvalue or function() return false end
local GetTime, pcall, ipairs, pairs = GetTime, pcall, ipairs, pairs

local CAB = C_ActionBar or {}
local IsUsable = CAB.IsUsableAction or IsUsableAction
local InRange = CAB.IsActionInRange or IsActionInRange
local GetDisplayCount = CAB.GetActionDisplayCount
local LCG = LibStub and LibStub("LibCustomGlow-1.0", true)

local function Secret(v) return issecretvalue(v) end

-- WoW Forever: dual spec switch window (always false on Retail, see ActionBars.lua)
local FOREVER = GUI.isForever and true or false
-- Retail 12.2 (PTR): secret tags + access restricted proc alerts (see the 12.2 spots)
local IS122 = GUI.is122 and true or false
local CanAccess = GUI.Compat.CanAccess
local Hold = AB.Swapping
-- Retail content the Forever client does not have
local HAS_ASSIST = GUI:HasFeature("assistedCombat")

-- HasAction that never throws; unknown / secret counts as "has an action"
local function HasActionSafe(a)
    if not a then return false end
    local ok, v = pcall(HasAction, a)
    if not ok or Secret(v) then return true end
    return v and true or false
end

-------------------------------------------------------------------------------
-- Small schedulers
-------------------------------------------------------------------------------
local nextFrame = {}   -- key -> fn waiting for the next frame
local runners = {}     -- key -> timer callback (one closure per key, made once)
-- run fn once on the next frame (coalesced per key; the first fn wins)
local function Later(key, fn)
    if nextFrame[key] then return end
    nextFrame[key] = fn
    local run = runners[key]
    if not run then
        run = function()
            local f = nextFrame[key]
            nextFrame[key] = nil
            if f then f() end
        end
        runners[key] = run
    end
    C_Timer.After(0, run)
end
AB.Later = Later

-- leading edge + exactly one trailing flush (the final state always paints)
local function Throttle(interval, fn)
    local last, trailing = 0, false
    local function Trail()       -- hoisted: no closure per trailing schedule
        trailing = false
        last = GetTime()
        fn()
    end
    return function()
        local now = GetTime()
        if now - last >= interval then
            last = now
            fn()
        elseif not trailing then
            trailing = true
            C_Timer.After(interval - (now - last), Trail)
        end
    end
end

-------------------------------------------------------------------------------
-- Slot -> buttons map (fast path; every hit re-checks the live attribute, so
-- a stale map can only skip, never paint the wrong button)
-------------------------------------------------------------------------------
local slotMap, slotMapDirty = {}, true

function AB:MarkSlotMapDirty() slotMapDirty = true end

local function ButtonsForSlot(slot)
    if slotMapDirty then
        wipe(slotMap)
        for _, btn in ipairs(AB.active) do
            local a = btn:GetAttribute("action")
            if a then
                slotMap[a] = slotMap[a] or {}
                table.insert(slotMap[a], btn)
            end
        end
        slotMapDirty = false
    end
    return slotMap[slot]
end

-------------------------------------------------------------------------------
-- Usable / range / cooldown icon coloring
-------------------------------------------------------------------------------
local function NotLearnedImpl(a)
    local kind, id, sub = GetActionInfo(a)
    if Secret(kind) or Secret(id) then return false end
    local spellID = (kind == "spell" and id) or (kind == "macro" and sub == "spell" and id) or nil
    if not spellID or spellID == 0 then return false end
    if IsSpellKnownOrOverridesKnown then return not IsSpellKnownOrOverridesKnown(spellID) end
    if IsPlayerSpell then return not IsPlayerSpell(spellID) end
    return false
end

local function NotLearned(a)
    local ok, res = pcall(NotLearnedImpl, a)
    return ok and res and true or false
end

-- "ok" | "mana" | "unusable" | "notlearned" | nil (unknown / secret)
local function UsableState(a)
    if not IsUsable then return "ok" end
    local ok, u, nm = pcall(IsUsable, a)
    if not ok or Secret(u) or Secret(nm) then return nil end
    if u then return "ok" end
    if nm then return "mana" end
    if NotLearned(a) then return "notlearned" end
    return "unusable"
end

-- Change-checked icon writes (the cooldown pass re-colors every visible
-- button up to 10x a second). The last color / desaturation WE wrote is kept
-- in fd; every write by anyone else (Blizzard's UpdateUsable / hover code)
-- runs the texture post-hooks below and drops that cache, so a skipped write
-- can never leave a stale color behind. Secret values are never compared.
local iconWriting = false
local ICON_SETTERS = { "SetVertexColor", "SetDesaturated", "SetDesaturation",
                       "SetVertexColorFromBoolean", "SetDesaturationFromBoolean", "SetDesaturatedFromBoolean" }

local function HookIconWrites(icon, fd)
    fd.icHooked = true
    local function Foreign()
        if not iconWriting then fd.icR, fd.icD = nil, nil end
    end
    for _, m in ipairs(ICON_SETTERS) do
        if type(icon[m]) == "function" then hooksecurefunc(icon, m, Foreign) end
    end
end

local function IconColor(icon, fd, r, g, b)
    if fd.icR == r and fd.icG == g and fd.icB == b then return end
    iconWriting = true
    icon:SetVertexColor(r, g, b)
    iconWriting = false
    fd.icR, fd.icG, fd.icB = r, g, b
end

-- fd.icD: true / false = SetDesaturated, a plain number = SetDesaturation
local function IconDesat(icon, fd, on)
    if fd.icD == on then return end
    iconWriting = true
    icon:SetDesaturated(on)
    iconWriting = false
    fd.icD = on
end

local function IconDesatValue(icon, fd, v)
    if Secret(v) then
        -- 12.2: SetDesaturation refuses untagged secrets (RefreshCooldownVisual
        -- never sends one there; kept as a guard). 71601: the duration curve
        -- result is Scalar now - can be simplified after in-game test.
        if IS122 then return end
        -- secret: passed straight to the setter, never compared or cached
        iconWriting = true
        icon:SetDesaturation(v)
        iconWriting = false
        fd.icD = nil
        return
    end
    if fd.icD == v then return end
    iconWriting = true
    icon:SetDesaturation(v)
    iconWriting = false
    fd.icD = v
end

-- force: forget the write cache first (paths where Blizzard may have reset
-- the icon through code we can't see)
function AB:ApplyIconColor(btn, force)
    local fd = self:FD(btn)
    if not fd.own or not fd.barKey then return end
    if Hold() then return end
    local icon = btn.icon
    if not icon then return end
    if not fd.icHooked then HookIconWrites(icon, fd) end
    if force then fd.icR, fd.icD = nil, nil end
    local g = self:Global()
    if fd.empty then
        IconColor(icon, fd, 1, 1, 1)
        IconDesat(icon, fd, false)
        return
    end
    local desat = false
    if fd.rangeOut and g.rangeColoring then
        local c = g.rangeColor
        IconColor(icon, fd, c[1], c[2], c[3])
    else
        local state = UsableState(btn:GetAttribute("action"))
        if state == nil then
            -- secret: leave Blizzard's own coloring
        elseif not g.usableColoring or state == "ok" then
            IconColor(icon, fd, 1, 1, 1)
        elseif state == "mana" then
            local c = g.manaColor
            IconColor(icon, fd, c[1], c[2], c[3])
        elseif state == "notlearned" then
            local c = g.notLearnedColor
            IconColor(icon, fd, c[1], c[2], c[3])
            desat = true
        else
            local c = g.unusableColor
            IconColor(icon, fd, c[1], c[2], c[3])
            desat = g.desaturateUnusable and true or false
        end
    end
    if desat then
        IconDesat(icon, fd, true)
    elseif fd.cdDesatSet then
        IconDesatValue(icon, fd, fd.cdDesatVal)
    else
        IconDesat(icon, fd, false)
    end
end

-- Step curve over the TOTAL cooldown duration: 0 for the global cooldown,
-- 1 for real cooldowns. Evaluated by the client, so secret durations work.
local dimCurve
local function DimCurve()
    if dimCurve ~= nil then return dimCurve or nil end
    dimCurve = false
    if C_CurveUtil and C_CurveUtil.CreateCurve and Enum and Enum.LuaCurveType then
        local ok, c = pcall(C_CurveUtil.CreateCurve)
        if ok and c then
            pcall(c.SetType, c, Enum.LuaCurveType.Step)
            pcall(c.AddPoint, c, 0, 0)
            pcall(c.AddPoint, c, 1.65, 1)     -- GCD (1.5 s) + margin
            dimCurve = c
        end
    end
    return dimCurve or nil
end

-- WoW Forever fallback without a curve: isOnGCD can arrive as nil during the
-- global cooldown there ("not nil" greyed the button). Only a clearly longer
-- than GCD cooldown counts. nil = unknown (secret).
local function ForeverRealCooldown(info)
    if not info or not info.isActive then return false end
    local gcd = info.isOnGCD
    if Secret(gcd) then return nil end
    if gcd ~= nil then return not gcd end
    local dur = info.duration
    if type(dur) == "number" and not Secret(dur) then return dur > 1.6 end
    return false
end

-- 12.2: SetDesaturation takes a secret only with the Quantity tag, and a
-- duration object's curve result carries none. With the result secret the
-- plain (never secret) isOnGCD of the same cooldown read decides: grey
-- unless only the global cooldown runs. Returns ok, value.
-- 71601: EvaluateTotalDuration's result carries Scalar now (SetDesaturation
-- takes it) - can be simplified after in-game test.
local function PlainDesat122(info)
    if type(info) ~= "table" or not info.isActive then return false, nil end
    local gcd = info.isOnGCD
    if Secret(gcd) then return false, nil end
    return true, (gcd == true) and 0 or 1
end

function AB:RefreshCooldownVisual(btn)
    local fd = self:FD(btn)
    fd.cdDesatVal, fd.cdDesatSet = nil, nil
    if self:Global().cooldownDesaturate and fd.cdLive then
        local curve = fd.cdDur and DimCurve()
        if curve and fd.cdDur.EvaluateTotalDuration then
            local ok, v = pcall(fd.cdDur.EvaluateTotalDuration, fd.cdDur, curve, 0)
            if IS122 and ok and Secret(v) then ok, v = PlainDesat122(fd.cdInfo) end
            if ok then fd.cdDesatVal, fd.cdDesatSet = v, true end
        elseif FOREVER then
            local real = ForeverRealCooldown(fd.cdInfo)
            if real ~= nil then fd.cdDesatVal, fd.cdDesatSet = real and 1 or 0, true end
        end
    end
    self:ApplyIconColor(btn)
end

-------------------------------------------------------------------------------
-- Cooldowns / charges / counts / content
-------------------------------------------------------------------------------
local function ChargeCooldown(btn)
    local fd = AB:FD(btn)
    if not fd.chargeCD then
        local cd = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
        cd:SetAllPoints(btn.cooldown or btn)
        cd:SetFrameLevel(((btn.cooldown and btn.cooldown:GetFrameLevel()) or btn:GetFrameLevel()) + 1)
        pcall(cd.SetDrawSwipe, cd, false)
        pcall(cd.SetDrawEdge, cd, true)
        pcall(cd.SetHideCountdownNumbers, cd, true)
        cd:EnableMouse(false)
        fd.chargeCD = cd
    end
    return fd.chargeCD
end

-- Per-slot "no charges" cache: GetActionCharges builds a table per call and
-- most slots never have charges. A clean "no charges" answer is reused until
-- a charge / content / icon event (chargeGen), a slot change (RefreshButton)
-- or 1 s passes. Slots WITH charges are read on every pass as before.
local chargeGen = 0
local function InvalidateCharges() chargeGen = chargeGen + 1 end

local function PaintCharges(btn, a)
    local fd = AB:FD(btn)
    if not CAB.GetActionCharges then return end
    if fd.noChgSlot == a and fd.noChgGen == chargeGen and GetTime() < fd.noChgUntil then
        return     -- chargeCD was cleared when the answer was cached
    end
    local ok, ch = pcall(CAB.GetActionCharges, a)
    local max = ok and ch and ch.maxCharges
    if max and not Secret(max) and max > 1 then
        fd.noChgSlot = nil
        local ccd = ChargeCooldown(btn)
        local dur = CAB.GetActionChargeDuration and CAB.GetActionChargeDuration(a)
        local active = ch.isActive
        if dur and (Secret(active) or active) then
            ccd:SetCooldownFromDurationObject(dur)
        else
            pcall(ccd.Clear, ccd)
        end
    else
        if fd.chargeCD then pcall(fd.chargeCD.Clear, fd.chargeCD) end
        if ok and not Secret(max) then
            fd.noChgSlot, fd.noChgGen, fd.noChgUntil = a, chargeGen, GetTime() + 1
        else
            fd.noChgSlot = nil
        end
    end
end

function AB:PushCooldown(btn, a)
    if Hold() then return end
    local fd = self:FD(btn)
    local cd = btn.cooldown
    local info = CAB.GetActionCooldown and CAB.GetActionCooldown(a)
    -- (12.2: its plain isOnGCD stands in for a secret curve result, RefreshCooldownVisual)
    if FOREVER or IS122 then fd.cdInfo = info end
    -- isActive is never secret; the duration object carries the secret timing
    if info and info.isActive then
        local dur = CAB.GetActionCooldownDuration and CAB.GetActionCooldownDuration(a)
        if dur and cd then cd:SetCooldownFromDurationObject(dur) end
        fd.cdLive, fd.cdDur = true, dur
        if fd.cdFontPending then
            C_Timer.After(0, function() AB:ApplyCooldownFont(btn) end)
        end
    else
        if cd then pcall(cd.Clear, cd) end
        fd.cdLive, fd.cdDur = nil, nil
    end
    PaintCharges(btn, a)
    self:RefreshCooldownVisual(btn)
end

local function PaintCount(btn, a, has)
    local c = btn.Count
    if not c then return end
    if not has then c:SetText("") return end
    local v
    if GetDisplayCount then
        local ok, res = pcall(GetDisplayCount, a)
        if not ok then return end
        v = res
    else
        return
    end
    -- test secrecy BEFORE any nil / zero coercion (coercing first threw and froze the count)
    if Secret(v) then
        c:SetText(v)
    else
        c:SetText(v or "")
    end
end

local function PaintName(btn, a, has)
    local n = btn.Name
    if not n then return end
    if not has then n:SetText("") return end
    local ok, t = pcall(GetActionText, a)
    if not ok then return end
    if Secret(t) then n:SetText(t) else n:SetText(t or "") end
end

-- Content repaint after slot / page / spec changes. Never calls the mixin's
-- Update / UpdateAction: those SetAttribute in combat and push secret
-- cooldown values through tainted code.
function AB:RefreshButton(btn)
    if Hold() then return end
    local fd = self:FD(btn)
    local a = btn:GetAttribute("action")
    if not a then return end
    local has = HasActionSafe(a)
    fd.empty = not has
    fd.noChgSlot = nil          -- content changed: re-read the charges
    local icon = btn.icon
    if icon then
        if has then
            icon:SetTexture(GetActionTexture(a))
            icon:Show()
        else
            icon:Hide()
        end
    end
    PaintName(btn, a, has)
    PaintCount(btn, a, has)
    if has then
        self:PushCooldown(btn, a)
    else
        if btn.cooldown then pcall(btn.cooldown.Clear, btn.cooldown) end
        if fd.chargeCD then pcall(fd.chargeCD.Clear, fd.chargeCD) end
        fd.cdLive, fd.cdDur, fd.cdDesatVal, fd.cdDesatSet = nil, nil, nil, nil
        -- stale checked state on vehicle / override pages
        if btn.GetChecked then pcall(btn.SetChecked, btn, false) end
    end
    self:ApplyIconColor(btn)
    self:UpdateHotkeyText(btn)
end

function AB:UpdateBarContent(key)
    local info = self:Info(key)
    if not info or not self.buttons[key] then return end
    if info.isPetBar then self:PaintPet() return end
    if info.isStance then self:PaintStance() return end
    for _, btn in ipairs(self.buttons[key]) do self:RefreshButton(btn) end
end

local passSerial = 0          -- counts cooldown passes (cast kick skip)
local function CooldownPass()
    if Hold() then return end
    passSerial = passSerial + 1
    for _, btn in ipairs(AB.active) do
        if btn:IsVisible() and not AB:FD(btn).empty then
            local a = btn:GetAttribute("action")
            if a then AB:PushCooldown(btn, a) end
        end
    end
end
local RequestCooldownPass = Throttle(0.1, CooldownPass)

-- "cast kick": one next-frame pass that bypasses the throttle. Skipped when a
-- pass already ran AFTER the latest kick request (e.g. the leading edge of the
-- same frame's SPELL_UPDATE_COOLDOWN): that pass read the same, current data.
local kickSerial = -1
local function CastKick()
    if passSerial ~= kickSerial then return end
    CooldownPass()
end
local function RequestCastKick()
    kickSerial = passSerial
    Later("castkick", CastKick)
end

local function CountPass()
    if Hold() then return end
    for _, btn in ipairs(AB.active) do
        local a = btn:GetAttribute("action")
        if a then PaintCount(btn, a, not AB:FD(btn).empty) end
    end
end

local IconPass = Throttle(0.5, function()
    if Hold() then return end
    for _, btn in ipairs(AB.active) do
        local a = btn:GetAttribute("action")
        if a and not AB:FD(btn).empty and btn.icon then btn.icon:SetTexture(GetActionTexture(a)) end
    end
    AB:QueueGlowRescan()
end)

-- Re-sync the checked highlight (targeting spells, auto attack, auto repeat)
local function SyncOne(btn)
    local a = btn:GetAttribute("action")
    local on = IsCurrentAction(a) or IsAutoRepeatAction(a)
    if Secret(on) then return end
    -- macros (e.g. @cursor) can report "current" long after the
    -- spell was placed: only while really targeting
    if on and GetActionInfo(a) == "macro" and not IsAutoRepeatAction(a)
        and not (SpellIsTargeting and SpellIsTargeting()) then
        on = false
    end
    btn:SetChecked(on and true or false)
    -- release a stale locked pushed state (ground target cancelled with ESC)
    if not on and btn:GetButtonState() == "PUSHED" and not IsMouseButtonDown() then
        btn:SetButtonState("NORMAL", false)
    end
end

local function SyncChecked()
    if Hold() then return end
    for _, btn in ipairs(AB.active) do
        if btn:IsShown() and not AB:FD(btn).empty then
            pcall(SyncOne, btn)
        end
    end
end

-- one trailing re-sync 0.15 s after the last request (coalesced)
local syncPending, syncReq = false, 0
local function SyncCheckedDelayed()
    local rest = 0.15 - (GetTime() - syncReq)
    if rest > 0.01 then C_Timer.After(rest, SyncCheckedDelayed) return end
    syncPending = false
    SyncChecked()
end
local function QueueSyncChecked()
    syncReq = GetTime()
    if syncPending then return end
    syncPending = true
    C_Timer.After(0.15, SyncCheckedDelayed)
end

function AB:FullRefresh()
    if not self.isSetup then return end
    if Hold() then return end
    self:MarkSlotMapDirty()
    for _, btn in ipairs(self.active) do self:RefreshButton(btn) end
    self:PaintPet()
    self:PaintStance()
    self:ReacquireRange()
    self:QueueGlowRescan()
    self:QueueAssist()
    SyncChecked()
end

-- insecure follow-up of a secure page swap (bar's state-page edge)
function AB:OnPageChanged(key)
    self:MarkSlotMapDirty()
    Later("page-" .. key, function()
        AB:UpdateBarContent(key)
        AB:ReacquireRange()
        AB:QueueGlowRescan()
        AB:QueueAssist()
    end)
end

-- hidden bars stop their buttons' events; revealed bars repaint from live state
function AB:SetBarDormant(key, dormant)
    local info = self:Info(key)
    local list = self.buttons[key]
    if not info or not list then return end
    if info.isPetBar or info.isStance then
        if not dormant then Later("reveal-" .. key, function() AB:UpdateBarContent(key) end) end
        return
    end
    for _, btn in ipairs(list) do
        if dormant then
            self:UnregisterButtonEvents(btn, self.ACTION_EVENTS)
        else
            self:RegisterButtonEvents(btn, self.ACTION_EVENTS)
        end
    end
    Later("reveal-" .. key, function()
        if not dormant then AB:UpdateBarContent(key) end
        AB:ReacquireRange()
        AB:QueueGlowRescan()
    end)
end

-------------------------------------------------------------------------------
-- Range: EnableActionRangeCheck per slot -> ACTION_RANGE_CHECK_UPDATE. The
-- enable sends no initial event, so every acquire is followed by a sweep.
-------------------------------------------------------------------------------
local rangeSlots = {}

local function SetRangeOut(btn, out)
    local fd = AB:FD(btn)
    if (fd.rangeOut or false) == out then return end
    fd.rangeOut = out or nil
    if not out and btn.UpdateUsable then
        -- let Blizzard restore its usable dim, our hook re-colors afterwards
        pcall(btn.UpdateUsable, btn)
    end
    AB:ApplyIconColor(btn)
end

function AB:RangeSweep()
    if not self.isSetup then return end
    if Hold() then return end
    local on = self:Global().rangeColoring
    for _, btn in ipairs(self.active) do
        local out = false
        local a = btn:GetAttribute("action")
        if on and a and InRange and not self:FD(btn).empty and btn:IsVisible() then
            local ok, r = pcall(InRange, a)
            if ok and not Secret(r) and r == false then out = true end
        end
        SetRangeOut(btn, out)
    end
end

function AB:ReacquireRange()
    if not self.isSetup then return end
    if Hold() then return end
    local want = {}
    if self:Global().rangeColoring and CAB.EnableActionRangeCheck then
        for _, btn in ipairs(self.active) do
            local a = btn:GetAttribute("action")
            if a and btn:IsVisible() and not self:FD(btn).empty then want[a] = true end
        end
    end
    if CAB.EnableActionRangeCheck then
        for slot in pairs(rangeSlots) do
            if not want[slot] then
                pcall(CAB.EnableActionRangeCheck, slot, false)
                rangeSlots[slot] = nil
            end
        end
        for slot in pairs(want) do
            if not rangeSlots[slot] then
                pcall(CAB.EnableActionRangeCheck, slot, true)
                rangeSlots[slot] = true
            end
        end
    end
    self:RangeSweep()
end

-- range acquire + sweep for one changed slot only (slot change fast path)
local NO_BUTTONS = {}
local function RangeForSlot(slot)
    local list = ButtonsForSlot(slot) or NO_BUTTONS
    local on = AB:Global().rangeColoring
    local want = false
    for _, btn in ipairs(list) do
        if btn:GetAttribute("action") == slot then
            local out = false
            if on and not AB:FD(btn).empty and btn:IsVisible() then
                want = true
                if InRange then
                    local ok, r = pcall(InRange, slot)
                    if ok and not Secret(r) and r == false then out = true end
                end
            end
            SetRangeOut(btn, out)
        end
    end
    if CAB.EnableActionRangeCheck then
        if want and not rangeSlots[slot] then
            pcall(CAB.EnableActionRangeCheck, slot, true)
            rangeSlots[slot] = true
        elseif not want and rangeSlots[slot] then
            pcall(CAB.EnableActionRangeCheck, slot, false)
            rangeSlots[slot] = nil
        end
    end
end

local function OnRangeEvent(slot, inRange, checksRange)
    if Secret(slot) then AB:RangeSweep() return end
    if Secret(inRange) or Secret(checksRange) then return end
    local out = (checksRange and not inRange) and true or false
    local list = ButtonsForSlot(slot)
    if not list then return end
    for _, btn in ipairs(list) do
        if btn:GetAttribute("action") == slot then SetRangeOut(btn, out and AB:Global().rangeColoring) end
    end
end

-------------------------------------------------------------------------------
-- Proc glows: own wrapper per button, only the button's CURRENT spell is
-- matched (base / override fallbacks give phantom glows).
-------------------------------------------------------------------------------
local glowing = {}

local function SpellIDOf(btn)
    local a = btn:GetAttribute("action")
    if not a or not HasActionSafe(a) then return nil end
    local kind, sid, sub = GetActionInfo(a)
    if Secret(kind) or Secret(sid) then return nil end
    if kind == "spell" then return sid end
    if kind == "macro" then
        if sub == "spell" then return sid end
        local name = GetActionText(a)
        local index = (not Secret(name)) and name and GetMacroIndexByName(name)
        if index and index > 0 then
            if GetMacroItem and GetMacroItem(index) then return nil end
            return GetMacroSpell and GetMacroSpell(index)
        end
    end
    return nil
end

local function ButtonSpellID(btn)
    local ok, id = pcall(SpellIDOf, btn)
    if ok and not Secret(id) then return id end
    return nil
end

local function GlowWrapper(btn)
    local fd = AB:FD(btn)
    if not fd.glow then
        local w = CreateFrame("Frame", nil, btn)
        w:SetAllPoints(btn)
        w:SetFrameLevel(btn:GetFrameLevel() + 10)
        w:EnableMouse(false)
        fd.glow = w
    end
    return fd.glow
end

local function GlowColor()
    local g = AB:Global().glow
    if g.colorMode == "default" then return nil end
    local r, gg, b = AB:ResolveColor(g.colorMode, g.color)
    return { r, gg, b, 1 }
end

local function StopGlow(btn)
    local w = AB:FD(btn).glow
    if not w or not LCG then return end
    pcall(LCG.ProcGlow_Stop, w, "gui")
    pcall(LCG.ButtonGlow_Stop, w)
    pcall(LCG.PixelGlow_Stop, w, "gui")
    pcall(LCG.AutoCastGlow_Stop, w, "gui")
end

local function StartGlow(btn)
    if not LCG then return end
    local g = AB:Global().glow
    local w = GlowWrapper(btn)
    local color = GlowColor()
    if g.style == "button" then
        pcall(LCG.ButtonGlow_Start, w, color)
    elseif g.style == "pixel" then
        pcall(LCG.PixelGlow_Start, w, color, 8, 0.25, nil, 2, 0, 0, false, "gui")
    elseif g.style == "autocast" then
        pcall(LCG.AutoCastGlow_Start, w, color, 4, 0.125, 1, 0, 0, "gui")
    else
        GUI.Utils.ProcGlowStart(LCG, w, { color = color, key = "gui", startAnim = false })
    end
end

local function ShowGlow(btn)
    if glowing[btn] or not AB:Global().glow.enabled then return end
    glowing[btn] = true
    StartGlow(btn)
end

local function HideGlow(btn)
    if not glowing[btn] then return end
    glowing[btn] = nil
    StopGlow(btn)
end

local function Overlayed(id)
    local iso = C_SpellActivationOverlay and C_SpellActivationOverlay.IsSpellOverlayed
    if not iso or not id then return false end
    local ok, v = pcall(iso, id)
    return ok and not Secret(v) and v and true or false
end

local function GlowRescan(withFallback)
    if Hold() then return end
    for btn in pairs(glowing) do
        local id = ButtonSpellID(btn)
        if not id or not Overlayed(id) or not btn:IsVisible() then HideGlow(btn) end
    end
    if not AB:Global().glow.enabled then return end
    for _, btn in ipairs(AB.active) do
        if not glowing[btn] and btn:IsVisible() then
            local id = ButtonSpellID(btn)
            local on = id and Overlayed(id)
            if not on and id and withFallback then
                -- login scan only: procs that started before we existed
                local findOv = C_SpellBook and C_SpellBook.FindSpellOverrideByID
                local getBase = C_Spell and C_Spell.GetBaseSpell
                local ov, base
                if findOv then
                    local ok, v = pcall(findOv, id)
                    if ok then ov = v end
                end
                if getBase then
                    local ok, v = pcall(getBase, id)
                    if ok then base = v end
                end
                on = ((not Secret(ov)) and ov and ov ~= id and Overlayed(ov))
                    or ((not Secret(base)) and base and base ~= id and Overlayed(base))
            end
            if on then ShowGlow(btn) end
        end
    end
end

local glowLast, glowPending = 0, false
function AB:QueueGlowRescan()
    if glowPending then return end
    glowPending = true
    local wait = math.max(0, 0.25 - (GetTime() - glowLast))
    C_Timer.After(wait, function()
        glowPending = false
        glowLast = GetTime()
        GlowRescan(false)
    end)
end

function AB:RefreshGlowStyle()
    for btn in pairs(glowing) do
        StopGlow(btn)
        if self:Global().glow.enabled then StartGlow(btn) else glowing[btn] = nil end
    end
    self:QueueGlowRescan()
end

local glowHideScratch = {}
local function OnGlowEvent(event, spellID)
    if Secret(spellID) then AB:QueueGlowRescan() return end
    if event == "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW" then
        if not AB:Global().glow.enabled then return end
        for _, btn in ipairs(AB.active) do
            if btn:IsVisible() and ButtonSpellID(btn) == spellID then ShowGlow(btn) end
        end
    else
        local hide = glowHideScratch
        for btn in pairs(glowing) do
            local id = ButtonSpellID(btn)
            if not id or id == spellID or not Overlayed(id) then hide[#hide + 1] = btn end
        end
        for _, btn in ipairs(hide) do HideGlow(btn) end
        wipe(hide)
    end
end

-------------------------------------------------------------------------------
-- Assisted highlight. Our buttons are not in Blizzard's broadcaster list, so
-- the assisted combat manager never highlights them: paint it ourselves.
-------------------------------------------------------------------------------
local assisted = {}

local function SameSpell(a, b)
    if not a or not b then return false end
    if a == b then return true end
    local gb = C_Spell and C_Spell.GetBaseSpell
    if not gb then return false end
    local ba, bb = gb(a), gb(b)
    if Secret(ba) or Secret(bb) then return false end
    return (ba and ba == b) or (bb and bb == a) or (ba and bb and ba == bb) or false
end

local function UpdateAssist()
    if not HAS_ASSIST or Hold() then return end
    local spell
    local cvar = C_CVar and C_CVar.GetCVarBool and C_CVar.GetCVarBool("assistedCombatHighlight")
    if cvar and C_AssistedCombat and C_AssistedCombat.GetNextCastSpell then
        local ok, s = pcall(C_AssistedCombat.GetNextCastSpell)
        if ok and not Secret(s) and type(s) == "number" and s > 0 then spell = s end
    end
    for _, btn in ipairs(AB.active) do
        local want = false
        if spell and btn:IsVisible() then
            local okSame, same = pcall(SameSpell, ButtonSpellID(btn), spell)
            want = okSame and same
        end
        if want and not assisted[btn] then
            assisted[btn] = true
            if LCG then pcall(LCG.PixelGlow_Start, GlowWrapper(btn), { 0.2, 0.6, 1, 1 }, 10, 0.2, nil, 2, 0, 0, false, "assist") end
        elseif not want and assisted[btn] then
            assisted[btn] = nil
            if LCG then pcall(LCG.PixelGlow_Stop, GlowWrapper(btn), "assist") end
        end
    end
end
local AssistThrottled = Throttle(0.15, UpdateAssist)
function AB:QueueAssist() AssistThrottled() end

local function HookAssist()
    if not HAS_ASSIST then return end
    if AB.assistHooked or not EventRegistry or not EventRegistry.RegisterCallback then return end
    AB.assistHooked = true
    for _, ev in ipairs({ "AssistedCombatManager.OnAssistedHighlightSpellChange",
                          "AssistedCombatManager.OnSetUseAssistedHighlight", "ActionButton.OnActionChanged" }) do
        pcall(EventRegistry.RegisterCallback, EventRegistry, ev, function() AB:QueueAssist() end, AB)
    end
end

-------------------------------------------------------------------------------
-- Pet / stance painting (their Blizzard bars are unregistered)
-------------------------------------------------------------------------------
-- Pet / stance cooldowns: CooldownFrame_Set compares its arguments, so
-- secret values go straight to the widget setter instead.
local function SetPlainCooldown(cd, start, duration, enable)
    if Secret(start) or Secret(duration) or Secret(enable) then
        pcall(cd.SetCooldown, cd, start, duration)
    elseif CooldownFrame_Set then
        CooldownFrame_Set(cd, start, duration, enable)
    end
end

-- Clear "active" marker for pet stances (Assist / Defensive / Passive), pet
-- commands and shapeshift forms: an accent border + soft fill drawn by us on
-- a child frame, independent of Blizzard's (faint) checked texture. The
-- references live in our weak side table, never on the Blizzard button.
local function ActiveMark(btn, on)
    local fd = AB:FD(btn)
    local m = fd.activeMark
    if not m then
        if not on then return end
        m = CreateFrame("Frame", nil, btn)
        m:SetAllPoints(btn)
        m:SetFrameLevel(btn:GetFrameLevel() + 4)
        m:EnableMouse(false)
        GUI:CreateBackdrop(m)
        GUI:SetBackdropColor(m, 0, 0, 0, 0)
        GUI:SetBorderSize(m, 2)
        local fill = m:CreateTexture(nil, "ARTWORK")
        fill:SetAllPoints(m)
        fill:SetTexture(GUI.Media.tex.white)
        fill:SetBlendMode("ADD")
        fd.activeMark, fd.activeFill = m, fill
    end
    if on then
        local cfg = AB.db and AB.db.global and AB.db.global.checked
        local r, g, b = 0, 0.643, 1
        if cfg then r, g, b = AB:ResolveColor(cfg.mode, cfg.color) end
        GUI:SetBorderColor(m, r, g, b, 1)
        fd.activeFill:SetVertexColor(r, g, b, 0.22)
    end
    m:SetShown(on and true or false)
end

local function PaintPetButton(btn, i)
    local name, texture, isToken, isActive, autoCastAllowed, autoCastEnabled = GetPetActionInfo(i)
    local icon = btn.icon or btn.Icon
    if icon then
        if texture then
            icon:SetTexture(isToken and _G[texture] or texture)
            icon:Show()
        else
            icon:Hide()
        end
    end
    btn:SetChecked(isActive and true or false)
    ActiveMark(btn, isActive and texture and true or false)
    local ac = btn.AutoCastOverlay
    if ac then
        ac:SetShown(autoCastAllowed and true or false)
        if ac.ShowAutoCastEnabled then ac:ShowAutoCastEnabled(autoCastEnabled and true or false) end
    end
    if icon and texture then
        local usable = GetPetActionSlotUsable and GetPetActionSlotUsable(i)
        if usable then
            icon:SetVertexColor(1, 1, 1)
            icon:SetDesaturated(false)
        else
            icon:SetVertexColor(0.4, 0.4, 0.4)
            icon:SetDesaturated(true)
        end
    end
    if btn.cooldown and GetPetActionCooldown then
        local start, duration, enable = GetPetActionCooldown(i)
        SetPlainCooldown(btn.cooldown, start, duration, enable)
    end
    local _ = name
end

function AB:PaintPet()
    if Hold() then return end
    local list = self.buttons.PetBar
    if not list or not self:IsBarEnabled("PetBar") then return end
    for i, btn in ipairs(list) do
        pcall(PaintPetButton, btn, i)
        self:UpdateHotkeyText(btn)
    end
end

local function PaintStanceButton(btn, i)
    local texture, isActive, isCastable = GetShapeshiftFormInfo(i)
    local icon = btn.icon or btn.Icon
    if not icon and FOREVER then
        local n = btn:GetName()
        icon = n and _G[n .. "Icon"]
    end
    if icon then
        if texture then icon:SetTexture(texture) end
        icon:Show()
        if not Secret(isCastable) then
            icon:SetDesaturated(not isCastable)
            local v = isCastable and 1 or 0.4
            icon:SetVertexColor(v, v, v)
        end
    end
    if not Secret(isActive) then
        btn:SetChecked(isActive and true or false)
        ActiveMark(btn, isActive and true or false)
    end
    if btn.cooldown and GetShapeshiftFormCooldown then
        local start, duration, enable = GetShapeshiftFormCooldown(i)
        SetPlainCooldown(btn.cooldown, start, duration, enable)
    elseif FOREVER and GetShapeshiftFormCooldown then
        local n = btn:GetName()
        local cd = n and _G[n .. "Cooldown"]
        if cd then
            local start, duration, enable = GetShapeshiftFormCooldown(i)
            SetPlainCooldown(cd, start, duration, enable)
        end
    end
end

function AB:PaintStance()
    if Hold() then return end
    local list = self.buttons.StanceBar
    if not list or not self:IsBarEnabled("StanceBar") then return end
    local n = (GetNumShapeshiftForms and GetNumShapeshiftForms()) or 0
    for i, btn in ipairs(list) do
        if i <= n then pcall(PaintStanceButton, btn, i) end
        self:UpdateHotkeyText(btn)
    end
end

-- number of forms changed (learned / talents / spec): relayout out of combat
function AB:CheckStanceCount()
    if Hold() then return end      -- re-checked once the dual spec switch settled
    local n = (GetNumShapeshiftForms and GetNumShapeshiftForms()) or 0
    if n == self.lastForms then return end
    self.lastForms = n
    GUI:RunOOC(function()
        if AB:IsBarEnabled("StanceBar") then
            AB:LayoutBar("StanceBar")
            AB:ApplyVisibility("StanceBar")
            AB:PaintStance()
        end
    end, "ab-stance-count")
end

-------------------------------------------------------------------------------
-- WoW Forever: stance guard. Blizzard's stance bar code still runs there on
-- shapeshift events (StanceBar:Update / Layout / UpdateShownButtons) and
-- pulls the adopted StanceButtons back into its hidden bar or hides them.
-- Re-assert our layout (out of combat) and paint the forms ourselves, after
-- Blizzard's handler ran. Never inside a dual spec switch.
-------------------------------------------------------------------------------
local stancePending, stanceReanchor = false, false

local function ReanchorStance()
    if InCombatLockdown() then
        stanceReanchor = true
        return
    end
    stanceReanchor = false
    for _, btn in ipairs(AB.buttons.StanceBar or {}) do
        local L = AB:FD(btn).stanceLayout
        if L and L.frame then
            if btn:GetParent() ~= L.frame then btn:SetParent(L.frame) end
            local ok, p, rel = pcall(btn.GetPoint, btn, 1)
            if not ok or Secret(p) or Secret(rel) or btn:GetNumPoints() ~= 1 or p ~= L.point or rel ~= L.frame then
                btn:ClearAllPoints()
                btn:SetPoint(L.point, L.frame, L.point, L.x, L.y)
            end
            local cw, ch = btn:GetSize()
            if Secret(cw) or Secret(ch) or cw ~= L.w or ch ~= L.h then btn:SetSize(L.w, L.h) end
            if L.show then
                if not btn:IsShown() then btn:Show() end
            elseif btn:IsShown() then
                btn:Hide()
            end
        end
    end
end

local function StanceGuard()
    stancePending = false
    if not AB.isSetup or not AB:IsBarEnabled("StanceBar") or Hold() then return end
    ReanchorStance()
    AB:PaintStance()
end

function AB:QueueStanceGuard()
    if not FOREVER or stancePending then return end
    stancePending = true
    C_Timer.After(0, StanceGuard)
end

local function HookStanceBar()
    if not FOREVER or AB.stanceHooked then return end
    AB.stanceHooked = true
    local function Q() AB:QueueStanceGuard() end
    local sb = _G.StanceBar
    if sb then
        for _, m in ipairs({ "Update", "UpdateState", "Layout", "UpdateShownButtons" }) do
            if type(sb[m]) == "function" then hooksecurefunc(sb, m, Q) end
        end
    end
    for _, fn in ipairs({ "StanceBar_Update", "StanceBar_UpdateState", "ShapeshiftBar_Update", "ShapeshiftBar_UpdateState" }) do
        if type(_G[fn]) == "function" then hooksecurefunc(fn, Q) end
    end
end

-------------------------------------------------------------------------------
-- Blizzard override / vehicle buttons: cooldown + hotkey on entry
-------------------------------------------------------------------------------
local function PaintOverrideButtons()
    for i = 1, 6 do
        local btn = _G["OverrideActionBarButton" .. i]
        if btn then
            AB:ForceCooldownPaint(btn)
            local hk = btn.HotKey
            local key = GetBindingKey("ACTIONBUTTON" .. i)
            if hk and key then
                hk:SetText(AB:FormatKey(key))
                hk:Show()
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Event wiring
-------------------------------------------------------------------------------
local CONTENT_EVENTS = {
    PLAYER_ENTERING_WORLD = true, UPDATE_SHAPESHIFT_FORM = true, UPDATE_VEHICLE_ACTIONBAR = true,
    UPDATE_OVERRIDE_ACTIONBAR = true, ACTIONBAR_PAGE_CHANGED = true, UPDATE_BONUS_ACTIONBAR = true,
    SPELLS_CHANGED = true,
}
local PET_PAINT = {
    PET_BAR_UPDATE = true, PET_BAR_UPDATE_COOLDOWN = true, PET_BAR_UPDATE_USABLE = true, PET_UI_UPDATE = true,
    PET_ATTACK_START = true, PET_ATTACK_STOP = true, PLAYER_CONTROL_LOST = true, PLAYER_CONTROL_GAINED = true,
    PLAYER_FARSIGHT_FOCUS_CHANGED = true,
}
local STANCE_PAINT = {
    UPDATE_SHAPESHIFT_FORMS = true, UPDATE_SHAPESHIFT_COOLDOWN = true, UPDATE_SHAPESHIFT_USABLE = true,
}
local VEHICLE_EVENTS = {
    UNIT_ENTERED_VEHICLE = true, UNIT_EXITED_VEHICLE = true, UPDATE_VEHICLE_ACTIONBAR = true,
    UPDATE_OVERRIDE_ACTIONBAR = true, UPDATE_EXTRA_ACTIONBAR = true,
}

local dirtySlots = {}
local slotStamp = {}          -- slot -> time of its last flush
local slotTimerPending = false

local function DoFull() AB:FullRefresh() end
local function DoPet() AB:PaintPet() end
-- Forever: the stance guard re-anchors (out of combat) before it paints
local function DoStance() if FOREVER then AB:QueueStanceGuard() else AB:PaintStance() end end
local function DoBindRoute() AB:UpdateKeybinds() end

-- WoW Forever: usable state can change without a follow-up
-- ACTIONBAR_UPDATE_USABLE there (target change, values read stale at event
-- time) -> buttons stayed greyed out. One throttled re-check.
local usablePending = false
local function UsableRecheck(delay)
    if usablePending then return end
    usablePending = true
    C_Timer.After(delay or 0.2, function()
        usablePending = false
        if not AB.isSetup or Hold() then return end
        for _, btn in ipairs(AB.active) do
            if btn:IsVisible() and not AB:FD(btn).empty then AB:ApplyIconColor(btn) end
        end
    end)
end

-- action identity per slot: a flush whose slots kept their action (the
-- assisted combat slot refreshes ~4 times a second with the same spell) needs
-- no glow rescan / key route. Macros and secret answers always count as changed.
local identKind, identId, identSub = {}, {}, {}
local function IdentityChanged(slot)
    local ok, kind, id, sub = pcall(GetActionInfo, slot)
    if not ok or Secret(kind) or Secret(id) or Secret(sub) or kind == "macro" then
        identKind[slot] = nil
        return true
    end
    if identKind[slot] == kind and identId[slot] == id and identSub[slot] == sub and kind ~= nil then return false end
    identKind[slot], identId[slot], identSub[slot] = kind, id, sub
    return true
end

local function FlushSlots()
    if not next(dirtySlots) then return end
    local now = GetTime()
    local anyChanged = false
    for slot in pairs(dirtySlots) do
        slotStamp[slot] = now
        if IdentityChanged(slot) then anyChanged = true end
        local list = ButtonsForSlot(slot)
        if list then
            for _, btn in ipairs(list) do
                if btn:GetAttribute("action") == slot then AB:RefreshButton(btn) end
            end
        end
        RangeForSlot(slot)
    end
    wipe(dirtySlots)
    AB:QueueAssist()
    if anyChanged then
        AB:QueueGlowRescan()
        -- flyout slots route their key as a click
        Later("bindroute", DoBindRoute)
    end
end

local function SlotTimerFlush()
    slotTimerPending = false
    FlushSlots()
end

local function OnSlotChanged(slot)
    if Secret(slot) or not slot or slot == 0 then
        Later("full", DoFull)
        Later("bindroute", DoBindRoute)
        return
    end
    dirtySlots[slot] = true
    -- per-slot throttle: the assisted combat slot fires ~11 times a second;
    -- a slot flushed less than 0.25 s ago waits for ONE shared trailing flush
    if GetTime() - (slotStamp[slot] or 0) < 0.25 then
        if not slotTimerPending then
            slotTimerPending = true
            C_Timer.After(0.25, SlotTimerFlush)
        end
    else
        Later("slots", FlushSlots)
    end
end

local function OnEvent(_, event, arg1, arg2, arg3)
    -- Forever: ignore the event flood of a dual spec switch; one full refresh
    -- runs once it has settled (AB:AfterTalentSwap)
    if Hold() then return end
    if event == "ACTIONBAR_UPDATE_COOLDOWN" or event == "SPELL_UPDATE_COOLDOWN" then
        -- Blizzard fires no action bar event when a cooldown is shortened /
        -- reset: SPELL_UPDATE_COOLDOWN counts as an action bar cooldown event
        RequestCooldownPass()
        -- Forever: stance buttons show the global cooldown too
        if FOREVER and event == "ACTIONBAR_UPDATE_COOLDOWN" then Later("stance", DoStance) end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_STOP"
        or event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_EMPOWER_STOP" then
        RequestCastKick()
        QueueSyncChecked()
    elseif event == "CURRENT_SPELL_CAST_CHANGED" or event == "START_AUTOREPEAT_SPELL" or event == "STOP_AUTOREPEAT_SPELL"
        or event == "PLAYER_ENTER_COMBAT" or event == "PLAYER_LEAVE_COMBAT" then
        Later("checked", SyncChecked)
        QueueSyncChecked()
    elseif event == "SPELL_UPDATE_CHARGES" then
        InvalidateCharges()
        Later("count", CountPass)   -- several per frame: one count pass
        RequestCooldownPass()
    elseif event == "BAG_UPDATE_DELAYED" then
        Later("count", CountPass)
    elseif event == "SPELL_UPDATE_ICON" then
        InvalidateCharges()     -- an override spell can bring other charges
        IconPass()
    elseif event == "ACTIONBAR_SLOT_CHANGED" then
        OnSlotChanged(arg1)
    elseif event == "ACTION_RANGE_CHECK_UPDATE" then
        OnRangeEvent(arg1, arg2, arg3)
    elseif event == "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW" or event == "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE" then
        OnGlowEvent(event, arg1)
    elseif PET_PAINT[event] or (event == "UNIT_PET" and arg1 == "player") or (event == "UNIT_AURA" and arg1 == "pet") then
        Later("pet", DoPet)
    elseif STANCE_PAINT[event] then
        Later("stance", DoStance)
        if event == "UPDATE_SHAPESHIFT_FORMS" then AB:CheckStanceCount() end
    elseif FOREVER and (event == "ACTIONBAR_UPDATE_USABLE" or event == "SPELL_UPDATE_USABLE") then
        UsableRecheck(0.2)
    elseif FOREVER and event == "PLAYER_TARGET_CHANGED" then
        UsableRecheck(0.05)
    end

    if CONTENT_EVENTS[event] then
        InvalidateCharges()
        -- content events arrive before secure paging settles: one frame later
        Later("full", DoFull)
        if event == "SPELLS_CHANGED" or event == "PLAYER_ENTERING_WORLD" then AB:CheckStanceCount() end
        if event == "PLAYER_ENTERING_WORLD" or event == "UPDATE_SHAPESHIFT_FORM" then
            Later("stance", DoStance)
            Later("pet", DoPet)
        end
        if event == "UPDATE_SHAPESHIFT_FORM" then
            -- range data is stale during a form shift
            C_Timer.After(0.1, function() AB:RangeSweep() end)
        end
    end
    if VEHICLE_EVENTS[event] and (event ~= "UNIT_ENTERED_VEHICLE" and event ~= "UNIT_EXITED_VEHICLE" or arg1 == "player") then
        Later("vehicle", function()
            AB:UpdateBroadcasterNeed()
            PaintOverrideButtons()
        end)
    end
end

-------------------------------------------------------------------------------
-- Control events (bindings, grid, combat edges, CVars, housing editor)
-------------------------------------------------------------------------------
local function OnControl(_, event, arg1)
    if event == "ACTIONBAR_SHOWGRID" then
        AB:QueueGrid(true)
    elseif event == "ACTIONBAR_HIDEGRID" then
        AB:QueueGrid(false)
    elseif event == "UPDATE_BINDINGS" then
        AB:InvalidatePressKeys()
        if AB.housingOpen then return end
        Later("bindings", function()
            AB:UpdateKeybinds()
            AB:RefreshAllKeybindText()
            if AB.RefreshExtraKeybinds then AB:RefreshExtraKeybinds() end
        end)
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- zoning briefly reports vehicleui / overridebar and clears overrides
        C_Timer.After(0.2, function() AB:UpdateKeybinds(true) end)
        Later("broadcaster", function() AB:UpdateBroadcasterNeed() end)
        C_Timer.After(0.1, function() GlowRescan(true) end)
        C_Timer.After(2, function() GlowRescan(true) end)
    elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" then
        AB:UpdateBroadcasterNeed()     -- cooldown secrecy may change at combat edges
        AB:EvaluateAllFades()
        AB:QueueAssist()
        if event == "PLAYER_REGEN_ENABLED" then
            AB:ReassertEmpower()
            if AB.FixExtraMouse then AB:FixExtraMouse() end
            if FOREVER and stanceReanchor then AB:QueueStanceGuard() end
        end
    elseif event == "CVAR_UPDATE" then
        if arg1 == "ActionButtonUseKeyDown" then
            AB:ApplyKeyDown()
        elseif arg1 == "assistedCombatHighlight" then
            AB:QueueAssist()
        end
    elseif event == "HOUSE_EDITOR_MODE_CHANGED" then
        AB:InvalidatePressKeys()
        if AB:IsHousingEditorActive() then
            AB.housingOpen = true
            AB:ClearKeybinds()
        else
            AB.housingOpen = nil
            AB:UpdateKeybinds(true)   -- defers itself in combat
            if AB.ApplyZoneKeybind then AB:ApplyZoneKeybind() end
        end
    elseif event == "ADDON_LOADED" and arg1 == "Blizzard_QuickKeybind" then
        AB:HookQuickKeybindFrame()
    end
end

function AB:StartDispatcher()
    if self.dispatcher then return end
    local d = CreateFrame("Frame")
    for _, ev in ipairs({
        "ACTIONBAR_UPDATE_COOLDOWN", "SPELL_UPDATE_COOLDOWN", "CURRENT_SPELL_CAST_CHANGED",
        "START_AUTOREPEAT_SPELL", "STOP_AUTOREPEAT_SPELL", "PLAYER_ENTER_COMBAT", "PLAYER_LEAVE_COMBAT",
        "SPELL_UPDATE_CHARGES", "SPELL_UPDATE_ICON", "BAG_UPDATE_DELAYED", "ACTIONBAR_SLOT_CHANGED",
        "PLAYER_ENTERING_WORLD", "UPDATE_SHAPESHIFT_FORM", "UPDATE_VEHICLE_ACTIONBAR", "UPDATE_OVERRIDE_ACTIONBAR",
        "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "SPELLS_CHANGED", "UPDATE_EXTRA_ACTIONBAR",
        "ACTION_RANGE_CHECK_UPDATE", "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE",
        "PET_BAR_UPDATE", "PET_BAR_UPDATE_COOLDOWN", "PET_BAR_UPDATE_USABLE", "PET_UI_UPDATE",
        "PET_ATTACK_START", "PET_ATTACK_STOP", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED",
        "PLAYER_FARSIGHT_FOCUS_CHANGED",
        "UPDATE_SHAPESHIFT_FORMS", "UPDATE_SHAPESHIFT_COOLDOWN", "UPDATE_SHAPESHIFT_USABLE",
    }) do
        pcall(d.RegisterEvent, d, ev)
    end
    for _, ev in ipairs({ "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_INTERRUPTED",
                          "UNIT_SPELLCAST_EMPOWER_STOP", "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE", "UNIT_PET" }) do
        pcall(d.RegisterUnitEvent, d, ev, "player")
    end
    if FOREVER then
        -- usable re-check (see UsableRecheck)
        for _, ev in ipairs({ "ACTIONBAR_UPDATE_USABLE", "SPELL_UPDATE_USABLE", "PLAYER_TARGET_CHANGED" }) do
            pcall(d.RegisterEvent, d, ev)
        end
    end
    -- second frame for pet auras (unit filter per frame)
    local pa = CreateFrame("Frame")
    pcall(pa.RegisterUnitEvent, pa, "UNIT_AURA", "pet")
    pa:SetScript("OnEvent", OnEvent)
    d:SetScript("OnEvent", OnEvent)
    self.dispatcher = d

    local c = CreateFrame("Frame")
    for _, ev in ipairs({ "ACTIONBAR_SHOWGRID", "ACTIONBAR_HIDEGRID", "UPDATE_BINDINGS", "PLAYER_ENTERING_WORLD",
                          "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "CVAR_UPDATE", "ADDON_LOADED" }) do
        pcall(c.RegisterEvent, c, ev)
    end
    if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid("HOUSE_EDITOR_MODE_CHANGED") then
        c:RegisterEvent("HOUSE_EDITOR_MODE_CHANGED")
    end
    c:SetScript("OnEvent", OnControl)
    self.control = c

    -- Blizzard's proc alert on our buttons: alpha 0, we draw our own glow
    -- (not hidden - its durations keep running)
    if _G.ActionButtonSpellAlertManager and _G.ActionButtonSpellAlertManager.ShowAlert then
        hooksecurefunc(_G.ActionButtonSpellAlertManager, "ShowAlert", function(_, btn)
            if btn and AB:FD(btn).own and btn.SpellActivationAlert then
                if IS122 then
                    -- 12.2: the alert (ActionButtonSpellAlertTemplate) refuses addon
                    -- calls while auras are secret; our buttons never request one
                    -- there (AB:Own122, Buttons.lua), this only fades older ones.
                    -- 71601: the restriction is gone (CanAccess true); kept until
                    -- tested in game
                    local alert = btn.SpellActivationAlert
                    if CanAccess(alert) then alert:SetAlpha(0) end
                else
                    btn.SpellActivationAlert:SetAlpha(0)
                end
            end
        end)
    end
    HookAssist()
    HookStanceBar()

    GUI:On("UNLOCK_CHANGED", self, function()
        GUI:RunOOC(function()
            AB:ApplyAllVisibility()
            AB:UpdateVehicleButton()
            AB:ApplyBlizzBarVisibility("micro")
            AB:ApplyBlizzBarVisibility("bags")
            AB:ApplyGrid()
        end, "ab-unlock")
        AB:EvaluateAllFades()
    end)
    GUI:On("THEME_CHANGED", self, function() AB:RefreshGlobal() end)
    self.lastForms = (GetNumShapeshiftForms and GetNumShapeshiftForms()) or 0
end

-------------------------------------------------------------------------------
-- WoW Forever: one full refresh once a dual spec switch has settled (all
-- work skipped inside the window is caught up here). Registered at load, so a
-- setup that was deferred by the switch resumes as well.
-------------------------------------------------------------------------------
function AB:AfterTalentSwap()
    if self.setupAfterSwap then
        self.setupAfterSwap = nil
        GUI:RunOOC(function() AB:Setup() end, "ab-setup")
        return
    end
    if not self.isSetup then return end
    if self.stanceLayoutAfterSwap then
        self.stanceLayoutAfterSwap = nil
        self:RefreshBar("StanceBar")     -- build / layout / visibility / style (out of combat)
    end
    self:CheckStanceCount()          -- the switch can change the forms
    self:FullRefresh()
    self:QueueStanceGuard()
    QueueSyncChecked()
    if self.keybindsAfterSwap then
        self.keybindsAfterSwap = nil
        self:UpdateKeybinds(true)
    else
        Later("bindroute", DoBindRoute)  -- flyout slots may have changed
    end
end

if FOREVER and GUI.Compat and GUI.Compat.OnTalentSwapDone then
    GUI.Compat.OnTalentSwapDone(function() AB:AfterTalentSwap() end)
end
