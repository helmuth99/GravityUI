-------------------------------------------------------------------------------
-- GravityUI - Combat Alerts: Pet
-- Big center text when the pet is dead / missing ("*** SUMMON PET ***") or
-- stands idle while you fight ("*** PET NOT ATTACKING ***").
--
-- Who needs a pet (Midnight 12.x):
--   Hunter       Beast Mastery / Survival; Marksmanship only with Unbreakable
--                Bond (its pet talent); not before Call Pet is learned
--   Warlock      every spec, except while Grimoire of Sacrifice is active
--                (talent known + its buff up; unreadable buff = no warning)
--   Death Knight Unholy (permanent ghoul from Raise Dead)
--   Mage         Frost, only while Summon Water Elemental is known
-- Each class can be switched off. Quiet while mounted / flying, in a vehicle,
-- on a taxi, dead or a ghost, in a pet battle, shortly after dismounting /
-- loading screens / resurrecting (pets come back on their own) and,
-- optionally, in rest areas.
--
-- "Not attacking": you are in combat with an attackable target and the pet
-- has not started attacking for the set delay (PET_ATTACK_START / STOP,
-- IsPetAttackActive, pettarget). "Pet attacks another target" compares
-- pettarget with target via UnitIsUnit - only when the game answers with a
-- plain value; a secret answer counts as "same target" (no false alarm).
-------------------------------------------------------------------------------
local _, GUI = ...
local CA = GUI:GetModule("CombatAlerts")
if not CA then return end

local T = GUI.Theme
local W = GUI.Widgets
local Plain, Bool, Call, Known = CA.Plain, CA.Bool, CA.Call, CA.Known
local issecretvalue = issecretvalue or function() return false end
local GetTime = GetTime

local A = CA:RegisterAlert({
    key = "pet", label = "Pet", order = 10,
    desc = "Warnings when your pet is dead, missing or not attacking.",
    mover = { key = "CA_Pet", label = "Pet Warning", w = 400, h = 40, default = { "CENTER", "CENTER", 0, -100 } },
    defaults = {
        enabled = true,
        dead = true,                  -- pet dead / missing
        attack = true,                -- pet not attacking
        deadText = "*** SUMMON PET ***",
        attackText = "*** PET NOT ATTACKING ***",
        attackDelay = 1.5,            -- seconds idle in combat before the warning
        otherTarget = false,          -- also warn when the pet attacks another target
        classes = { HUNTER = true, WARLOCK = true, DEATHKNIGHT = true, MAGE = true },
        hideResting = false,
        avoidDuplicate = true,        -- quiet while Buff Reminder shows its pet icons (missing / passive)
        font = "", outline = "global", size = 28,
        useAccent = true,
        color = { 1, 1, 1, 1 },       -- dead / missing
        attackColor = { 1, 1, 1, 1 }, -- not attacking
        strata = "HIGH",
        pulse = true,
        sound = "None", soundChannel = "Master",
    },
})

A.SPELL = {
    CALL_PET = 883, UNBREAKABLE_BOND = 1223323,
    SUMMON_IMP = 688, SACRIFICE_TALENT = 108503, SACRIFICE_AURA = 196099,
    RAISE_DEAD = 46584, WATER_ELEMENTAL = 31687,
}
A.SPEC = { MARKSMANSHIP = 254, UNHOLY = 252, FROST_MAGE = 64 }
A.CLASSES = {
    { key = "HUNTER", label = "Hunter", tip = "Beast Mastery and Survival. Marksmanship only with the Unbreakable Bond talent." },
    { key = "WARLOCK", label = "Warlock", tip = "Every spec. Quiet while Grimoire of Sacrifice is active." },
    { key = "DEATHKNIGHT", label = "Unholy Death Knight", tip = "The permanent ghoul (Raise Dead)." },
    { key = "MAGE", label = "Frost Mage", tip = "Only while Summon Water Elemental is known." },
}

local TICK = "combatalerts:pet"
local GRACE = 3          -- seconds after dismount / vehicle / taxi / resurrect / loading screen
local TEST_TIME = 3

-------------------------------------------------------------------------------
-- Detection
-------------------------------------------------------------------------------
function A:NeedsPet()
    local db = self:DB()
    local class = CA.class
    if not db.classes[class] then return false end
    local S = self.SPELL
    if class == "HUNTER" then
        if not Known(S.CALL_PET) then return false end
        if CA.SpecID() == self.SPEC.MARKSMANSHIP and not Known(S.UNBREAKABLE_BOND) then return false end
        return true
    elseif class == "WARLOCK" then
        if not Known(S.SUMMON_IMP) then return false end
        if Known(S.SACRIFICE_TALENT) and CA.PlayerAura(S.SACRIFICE_AURA) ~= false then return false end
        return true
    elseif class == "DEATHKNIGHT" then
        return CA.SpecID() == self.SPEC.UNHOLY and Known(S.RAISE_DEAD)
    elseif class == "MAGE" then
        return CA.SpecID() == self.SPEC.FROST_MAGE and Known(S.WATER_ELEMENTAL)
    end
    return false
end

-- NeedsPet only changes with spells / spec / talents (and the Sacrifice buff):
-- cached, dropped by those events and by settings changes
function A:NeedsPetCached()
    if self.needsCache == nil then self.needsCache = self:NeedsPet() and true or false end
    return self.needsCache
end

function A:Busy()
    if Bool(UnitIsDeadOrGhost("player"), true) then return true end
    if Bool(Call(IsMounted), true) then return true end
    if Bool(Call(UnitInVehicle, "player"), true) or Bool(Call(UnitHasVehicleUI, "player"), true) then return true end
    if Bool(Call(UnitOnTaxi, "player"), true) then return true end
    if C_PetBattles and Bool(Call(C_PetBattles.IsInBattle), true) then return true end
    if self:DB().hideResting and Bool(Call(IsResting)) then return true end
    if GetTime() < (self.graceUntil or 0) then return true end
    return false
end

function A:PetAttacking()
    if self.attackFlag then return true end
    if Bool(Call(IsPetAttackActive), true) then return true end
    return Bool(UnitExists("pettarget"), true)
end

-- in combat with an attackable target while the pet does nothing (or,
-- optionally, hits something else)
function A:Idle()
    if not Bool(UnitAffectingCombat("player")) then return false end
    if not Bool(UnitExists("target")) then return false end
    if not Bool(UnitCanAttack("player", "target")) then return false end
    if Bool(UnitIsDead("target"), true) then return false end
    if not self:PetAttacking() then return true end
    if self:DB().otherTarget and Bool(UnitExists("pettarget")) then
        local same = Plain(UnitIsUnit("pettarget", "target"))
        if same == false then return true end
    end
    return false
end

-- nil | "dead" | "attack"
function A:Evaluate()
    local db = self:DB()
    self.needs = self:NeedsPetCached()
    if not self.needs or self:Busy() then
        self.idleSince = nil
        return nil
    end
    local exists = Bool(UnitExists("pet"), true)
    local dead = exists and Bool(UnitIsDead("pet"))
    local idle = db.attack and exists and not dead and self:Idle()
    local now = GetTime()
    if idle then self.idleSince = self.idleSince or now else self.idleSince = nil end
    if db.dead and (not exists or dead) then
        if db.avoidDuplicate and CA:BuffReminderCoversPet() then return nil end
        return "dead"
    end
    if idle and now - self.idleSince >= (db.attackDelay or 0) then
        -- a passive pet is already shown by Buff Reminder's "Passive pet" icon
        if db.avoidDuplicate and CA:BuffReminderCoversPet("passive") then return nil end
        return "attack"
    end
    return nil
end

-------------------------------------------------------------------------------
-- Display
-------------------------------------------------------------------------------
function A:Prepare()
    if self.frame then return end
    self.frame = CA:NewTextFrame(self:Holder())
end

function A:TextOf(kind)
    local db = self:DB()
    local t = (kind == "attack") and db.attackText or db.deadText
    if type(t) ~= "string" or t == "" then
        t = (kind == "attack") and self.defaults.attackText or self.defaults.deadText
    end
    return t
end

function A:ColorOf(kind)
    local db = self:DB()
    local c = (kind == "attack") and db.attackColor or db.color
    local r, g, b, a = CA.Color(c)
    if db.useAccent then r, g, b = T:Accent() end
    return r, g, b, a
end

function A:Style()
    local f, db = self.frame, self:DB()
    f:SetFrameStrata(CA.Strata(db.strata))
    CA:StyleText(f.text, db)
    local w, h = CA:MeasureText(f.text, { self:TextOf("dead"), self:TextOf("attack") })
    self:SetHolderSize(w + 16, h + 10)
    self.shownText = nil             -- restyled: next Render sets text + color again
end

-- kind: nil hides; text / color are only set when they changed
function A:Render(kind)
    local f = self.frame
    if not f then return end
    if not kind then
        if f:IsShown() then
            f.pulse:Stop()
            f:Hide()
        end
        self.shownText = nil
        return
    end
    local text = self:TextOf(kind)
    local r, g, b, a = self:ColorOf(kind)
    local c = self.shownColor
    if not c then c = {} self.shownColor = c end
    if text ~= self.shownText or c[1] ~= r or c[2] ~= g or c[3] ~= b or c[4] ~= a then
        f.text:SetText(text)
        f.text:SetTextColor(r, g, b, a)
        self.shownText, c[1], c[2], c[3], c[4] = text, r, g, b, a
    end
    if not f:IsShown() then f:Show() end
    if self:DB().pulse then
        if not f.pulse:IsPlaying() then f.pulse:Play() end
    else
        f.pulse:Stop()
    end
end

function A:PlayAlertSound()
    local db = self:DB()
    CA:PlaySound(db.sound, db.soundChannel, "pet", 2)
end

function A:SampleKind()
    local db = self:DB()
    if db.dead or not db.attack then return "dead" end
    return "attack"
end

function A:Update()
    if not self.frame then return end
    -- the real state (sound only when a real warning appears)
    local real
    if self.running and not GUI:IsUnlocked() then real = self:Evaluate() end
    if real ~= self.real then
        if real and not self.testKind then self:PlayAlertSound() end
        self.real = real
    end
    if self.testKind then
        self:Render(self.testKind)
    elseif self.running and self:InEditMode() then
        self:Render(self:SampleKind())
    else
        self:Render(real)
    end
    self:Wake()
end

-------------------------------------------------------------------------------
-- Ticker: only in combat for the "not attacking" check (pet target / target
-- death have no event here); everything else follows events, the end of a
-- grace period gets a one-shot timer
-------------------------------------------------------------------------------
local function OnTick() A:Update() end

local function GraceDone()
    A.graceTimerAt = nil
    if A.running then A:Update() end
end

function A:Wake()
    if not self.running or not self:DB().classes[CA.class] or not self.needs then
        GUI.Tick:Remove(TICK)
        self.tickRate = nil
        return
    end
    local now, untilT = GetTime(), self.graceUntil or 0
    if untilT > now and self.graceTimerAt ~= untilT then
        self.graceTimerAt = untilT
        C_Timer.After(untilT - now + 0.05, GraceDone)
    end
    local poll = self:DB().attack and (Bool(UnitAffectingCombat("player")) or self.idleSince)
    if not poll then
        GUI.Tick:Remove(TICK)
        self.tickRate = nil
        return
    end
    if self.tickRate ~= 0.2 or not GUI.Tick:Has(TICK) then
        self.tickRate = 0.2
        GUI.Tick:Add(TICK, OnTick, 0.2)
    end
end

local pending = false
local function Flush()
    pending = false
    if A.running then A:Update() end
end

function A:Request()
    if pending then return end
    pending = true
    C_Timer.After(0, Flush)
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local EVENTS = {
    "UNIT_PET", "PET_ATTACK_START", "PET_ATTACK_STOP", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "PLAYER_TARGET_CHANGED", "PLAYER_MOUNT_DISPLAY_CHANGED", "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE",
    "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_UPDATE_RESTING", "PET_BATTLE_OPENING_START",
    "PET_BATTLE_CLOSE", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "PLAYER_SPECIALIZATION_CHANGED",
    "TRAIT_CONFIG_UPDATED", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED",
}
local GRACE_EVENTS = {
    PLAYER_ALIVE = true, PLAYER_UNGHOST = true, PLAYER_ENTERING_WORLD = true, PLAYER_CONTROL_GAINED = true,
    PET_BATTLE_CLOSE = true, UNIT_EXITED_VEHICLE = true,
}
local UNIT_FILTER = { UNIT_PET = true, UNIT_ENTERED_VEHICLE = true, UNIT_EXITED_VEHICLE = true }
local NEEDS_EVENTS = {
    SPELLS_CHANGED = true, PLAYER_SPECIALIZATION_CHANGED = true, TRAIT_CONFIG_UPDATED = true, PLAYER_ENTERING_WORLD = true,
}

local function OnEvent(self, event, unit)
    if UNIT_FILTER[event] and unit ~= "player" then return end
    if NEEDS_EVENTS[event] then self.needsCache = nil end
    if event == "PET_ATTACK_START" then
        self.attackFlag = true
    elseif event == "PET_ATTACK_STOP" or event == "UNIT_PET" then
        self.attackFlag = Bool(Call(IsPetAttackActive))
    elseif event == "PLAYER_REGEN_ENABLED" then
        self.attackFlag = false
        self.idleSince = nil
    elseif event == "PLAYER_MOUNT_DISPLAY_CHANGED" then
        if not Bool(Call(IsMounted), true) then self.graceUntil = GetTime() + GRACE end
    end
    if GRACE_EVENTS[event] then self.graceUntil = GetTime() + GRACE end
    self:Request()
end

local function OnPetUnit(self) self:Request() end
-- UNIT_HEALTH: only the dead / alive flip matters here (the rest follows
-- UNIT_PET / UNIT_FLAGS and the combat tick); a secret answer evaluates
local function OnPetHealth(self)
    local dead = UnitIsDead("pet")
    if dead ~= nil and issecretvalue(dead) then
        self.petDeadSeen = nil
        self:Request()
        return
    end
    dead = dead and true or false
    if dead == self.petDeadSeen then return end
    self.petDeadSeen = dead
    self:Request()
end
-- warlock: Grimoire of Sacrifice buff decides whether a demon is needed -
-- only a change of that buff re-evaluates (UNIT_AURA fires for every aura);
-- an unreadable answer (nil) always re-evaluates
local function OnPlayerAura(self)
    local has = CA.PlayerAura(A.SPELL.SACRIFICE_AURA)
    if has ~= nil and has == self.sacrificeSeen then return end
    self.sacrificeSeen = has
    self.needsCache = nil
    self:Request()
end

function A:Start()
    self.needsCache = nil
    self.sacrificeSeen = nil
    if not self:DB().classes[CA.class] then return end   -- other classes: Edit Mode sample only
    for _, e in ipairs(EVENTS) do GUI:RegisterEvent(e, self, OnEvent) end
    if CA.class == "WARLOCK" then GUI:RegisterUnitEvent("UNIT_AURA", self, OnPlayerAura, "player") end
    GUI:RegisterUnitEvent("UNIT_HEALTH", self, OnPetHealth, "pet")
    GUI:RegisterUnitEvent("UNIT_FLAGS", self, OnPetUnit, "pet")
    self.attackFlag = Bool(Call(IsPetAttackActive))
    self.unitEvents = true
end

function A:Stop()
    GUI:UnregisterAllEvents(self)
    if self.unitEvents then
        GUI:UnregisterUnitEvent("UNIT_AURA", self)
        GUI:UnregisterUnitEvent("UNIT_HEALTH", self)
        GUI:UnregisterUnitEvent("UNIT_FLAGS", self)
        self.unitEvents = nil
    end
    GUI.Tick:Remove(TICK)
    self.tickRate, self.idleSince, self.real, self.petDeadSeen = nil, nil, nil, nil
    if not self.testKind then self:Render(nil) end
end

function A:Apply()
    if not self.frame then return end
    self.needsCache = nil            -- class toggles may have changed
    -- class toggles may have changed: (re)subscribe
    local wantEvents = self:DB().classes[CA.class] and true or false
    if wantEvents ~= (self.unitEvents or false) then
        self:Stop()
        self:Start()
    end
    self:Style()
    self:Update()
end

-- options preview: "dead" | "attack" for a few seconds
function A:Test(kind)
    self:Style()
    self.testKind = (kind == "attack") and "attack" or "dead"
    self:Render(self.testKind)
    self:PlayAlertSound()
    if self.testTimer then self.testTimer:Cancel() end
    self.testTimer = C_Timer.NewTimer(TEST_TIME, function()
        A.testTimer = nil
        A.testKind = nil
        A:Update()
    end)
end

-------------------------------------------------------------------------------
-- Options (page tab "Pet" + Edit Mode panel of "Pet Warning")
-------------------------------------------------------------------------------
function A:Sections(L, O, edit)
    local r = O.Ref(self)
    local S = L:Section("Pet Warnings")
    S:Toggle("Enable pet warnings", O.Get(r, "enabled"), O.Set(self, r, "enabled"),
        "Big center text when your pet is dead, missing or not attacking.")
    S:Button(nil, "Test: Dead / Missing", function() self:RunTest("dead") end)
    S:Button(nil, "Test: Not Attacking", function() self:RunTest("attack") end)
    if not edit then S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end) end
    O.Note(S, "Hunter (Marksmanship only with Unbreakable Bond), Warlock (not while Grimoire of Sacrifice is active), "
        .. "Unholy Death Knight and Frost Mage with Water Elemental. Quiet while mounted, flying, in a vehicle, on a taxi, "
        .. "dead, in a pet battle and for a few seconds after dismounting or loading screens.")

    S = L:Section("Warning Types")
    S:Toggle("Pet dead / missing", O.Get(r, "dead"), O.Set(self, r, "dead"))
    S:Toggle("Pet not attacking", O.Get(r, "attack"), O.Set(self, r, "attack"),
        "In combat with an attackable target while your pet has not started attacking.")
    S:DependsOn(S:Slider("Not attacking delay", 0, 5, 0.5, O.Get(r, "attackDelay"), O.Set(self, r, "attackDelay"),
        "Seconds the pet may stand idle before the warning shows (pulls, pet travel time).", W.SEC),
        function() return r().attack end)
    S:DependsOn(S:Toggle("Pet attacks another target", O.Get(r, "otherTarget"), O.Set(self, r, "otherTarget"),
        "Also warn when the pet fights something else than your target. Only works while the game reveals "
        .. "the pet's target; in restricted combat situations this check is skipped."),
        function() return r().attack end)

    S = L:Section("Custom Warning Text")
    S:DependsOn(S:Edit("Dead / missing text", O.Get(r, "deadText"), O.Set(self, r, "deadText"), true),
        function() return r().dead end)
    S:DependsOn(S:Edit("Not attacking text", O.Get(r, "attackText"), O.Set(self, r, "attackText"), true),
        function() return r().attack end)

    if not edit then
        local cr = O.Ref(self, "classes")
        S = L:Section("Classes")
        for _, c in ipairs(self.CLASSES) do
            -- Forever: no death knights, no Water Elemental mages
            if not (GUI.isForever and (c.key == "DEATHKNIGHT" or c.key == "MAGE")) then
                S:Toggle(c.label, O.Get(cr, c.key), O.Set(self, cr, c.key), c.tip)
            end
        end

        S = L:Section("Conditions")
        S:Toggle("Hide in rest areas", O.Get(r, "hideResting"), O.Set(self, r, "hideResting"), "Cities and inns.")
        -- Buff Reminder runs on WoW Forever too (same pet icons there)
        S:Toggle("Avoid duplicates with Buff Reminder", O.Get(r, "avoidDuplicate"), O.Set(self, r, "avoidDuplicate"),
            "Buff Reminder has its own \"Missing pet\" and \"Passive pet\" icons. While the missing pet icon is "
            .. "active, the dead / missing text stays quiet; while the passive pet icon is active, the not attacking "
            .. "warning stays quiet (a pet that is not passive still triggers it).")
        S:Custom(nil, O.Status(S, function()
            if not CA:BuffReminderCoversPet() then
                return "Buff Reminder's pet icon is off: the dead / missing text is used."
            end
            if self:DB().avoidDuplicate then
                return "|cffffcc44Buff Reminder shows the missing pet|r - the dead / missing text is quiet."
            end
            return "|cffff6644Both warn about a missing pet|r (Buff Reminder icon + this text)."
        end), true)
        S:Button(nil, "Use the big text instead", function()
            local db = GUI.db.profile.buffreminder
            if db and db.specials and db.specials.enabled then
                db.specials.enabled.pet = false
                local br = GUI:GetModule("BuffReminder")
                if br and br:IsEnabled() and br.RequestRefresh then br:RequestRefresh(0) end
            end
            self:Refresh()
        end, nil, "Turns off Buff Reminder's \"Missing pet\" icon (Buff Reminder > Class Extras).")
    end

    S = L:Section("Appearance")
    O.Font(S, self, r, 10, 60)
    S:Toggle("Use theme color", O.Get(r, "useAccent"), O.Set(self, r, "useAccent"), "Both warnings use the accent color.")
    S:DependAll(function() return not r().useAccent end,
        S:Color("Dead / missing color", O.CGet(r, "color"), O.CSet(self, r, "color"), true),
        S:Color("Not attacking color", O.CGet(r, "attackColor"), O.CSet(self, r, "attackColor"), true))
    S:Toggle("Pulse", O.Get(r, "pulse"), O.Set(self, r, "pulse"), "The text softly blinks while it is shown.")
    O.Strata(S, self, r)

    S = L:Section("Sound")
    O.Sound(S, self, r, "sound", "Sound when it appears", "Plays once when a warning appears.")
    S:Dropdown("Sound channel", CA.CHANNELS, O.Get(r, "soundChannel"), O.Set(self, r, "soundChannel"))
end
