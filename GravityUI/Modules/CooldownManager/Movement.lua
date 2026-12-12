-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: movement cooldowns
--   small text display ("Blink  12.3") of your class's movement abilities
--   while they are on cooldown. Secret-safe: only the clean isActive /
--   isOnGCD flags are tested; the remaining time goes from a duration object
--   straight into SetFormattedText.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local issecretvalue = CDM.issecretvalue
local Bool, SafeCall = CDM.Bool, CDM.SafeCall

local MOVER = "CDM_Movement"

-- class -> specID -> movement abilities
CDM.MOVEMENT = {
    DEATHKNIGHT = { [250] = { 48265, 212552 }, [251] = { 48265, 212552 }, [252] = { 48265, 444010, 444347, 212552 } },
    DEMONHUNTER = { [577] = { 195072 }, [581] = { 189110 }, [1480] = { 1234796 } },
    DRUID       = { [102] = { 102401, 252216, 1850 }, [103] = { 102401, 252216, 1850 },
                    [104] = { 102401, 252216, 106898, 1850 }, [105] = { 102401, 252216, 1850 } },
    EVOKER      = { [1467] = { 358267 }, [1468] = { 358267 }, [1473] = { 358267 } },
    HUNTER      = { [253] = { 186257, 781 }, [254] = { 186257, 781 }, [255] = { 186257, 781 } },
    MAGE        = { [62] = { 212653, 1953 }, [63] = { 212653, 1953 }, [64] = { 212653, 1953 } },
    MONK        = { [268] = { 115008, 109132, 119085, 361138 }, [269] = { 109132, 119085, 361138, 101545 },
                    [270] = { 109132, 119085, 361138 } },
    PALADIN     = { [65] = { 190784 }, [66] = { 190784 }, [70] = { 190784 } },
    PRIEST      = { [256] = { 121536, 73325 }, [257] = { 121536, 73325 }, [258] = { 121536, 73325 } },
    ROGUE       = { [259] = { 36554, 2983 }, [260] = { 195457, 2983 }, [261] = { 36554, 2983 } },
    SHAMAN      = { [262] = { 79206, 192063, 58875 }, [263] = { 192063, 58875 }, [264] = { 79206, 192063, 58875 } },
    WARLOCK     = { [265] = { 48020, 111400 }, [266] = { 48020, 111400 }, [267] = { 48020, 111400 } },
    WARRIOR     = { [71] = { 6544 }, [72] = { 6544 }, [73] = { 6544 } },
}

-- WoW Forever (classic classes, no specs): class -> movement abilities (rank 1
-- ids; every rank shares the cooldown)
CDM.MOVEMENT_FOREVER = {
    DRUID   = { 1850, 16979 },     -- Dash, Feral Charge
    MAGE    = { 1953 },            -- Blink
    ROGUE   = { 2983 },            -- Sprint
    WARRIOR = { 100, 20252 },      -- Charge, Intercept
}

local M = { lines = {}, list = {}, labels = {} }

local function DB() return CDM.db.movement end

-- abilities of the current class / spec (known ones only, user-disabled skipped)
function CDM:MovementSpells(all)
    local out = {}
    local _, class = UnitClass("player")
    local byClass = class and self.MOVEMENT[class]
    local list = byClass and self.specID and byClass[self.specID]
    if GUI.isForever then list = class and self.MOVEMENT_FOREVER[class] end
    if not list then return out end
    local seen = {}
    for _, id in ipairs(list) do
        -- Shimmer replaces Blink etc.: keep the first known form of a family
        if not seen[id] and (all or (self:IsKnownSpell(id) and not DB().off[id])) then
            seen[id] = true
            out[#out + 1] = id
            if not all and C_Spell then
                -- the replaced / replacing form of this ability stays known too: skip it
                local ov = C_Spell.GetOverrideSpell and CDM.ID(SafeCall(C_Spell.GetOverrideSpell, id))
                local base = C_Spell.GetBaseSpell and CDM.ID(SafeCall(C_Spell.GetBaseSpell, id))
                if ov then seen[ov] = true end
                if base then seen[base] = true end
            end
        end
    end
    return out
end

local function Line(i)
    local fs = M.lines[i]
    if not fs then
        fs = M.frame:CreateFontString(nil, "OVERLAY")
        fs:SetFontObject(GameFontHighlightSmall)   -- a font must exist before any SetText
        M.lines[i] = fs
        M.styleDirty = true
    end
    return fs
end

local function Style()
    local db = DB()
    local cfg = db.text
    for i, fs in ipairs(M.lines) do
        CDM:ApplyFont(fs, cfg)
        fs:ClearAllPoints()
        fs:SetPoint("TOP", M.frame, "TOP", 0, -(i - 1) * (cfg.size + 4))
        fs:SetJustifyH("CENTER")
    end
    M.styleDirty = nil
end

local function OnCooldown(id)
    local ok, info = pcall(C_Spell.GetSpellCooldown, id)
    if not ok or not info or issecretvalue(info) then return false end
    return Bool(info.isActive, false) and not Bool(info.isOnGCD, false)
end

-- wake test: true when the ticker may have something to show (a secret
-- answer counts as "maybe on cooldown")
local function MaybeOnCooldown(id)
    local ok, info = pcall(C_Spell.GetSpellCooldown, id)
    if not ok or not info then return false end
    if issecretvalue(info) then return true end
    local a, g = info.isActive, info.isOnGCD
    if issecretvalue(a) or issecretvalue(g) then return true end
    return (a and not g) and true or false
end

-- "prefix name" per spell, rebuilt when the prefix or the spell list changes
local function Label(id, prefix)
    if prefix ~= M.labelPrefix then
        wipe(M.labels)
        M.labelPrefix = prefix
    end
    local s = M.labels[id]
    if s then return s end
    local name = CDM:SpellName(id)
    s = prefix ~= "" and (prefix .. " " .. (name or "?")) or (name or "?")
    if name then M.labels[id] = s end   -- no name yet (data loading): retry next time
    return s
end

local acc, idle = 0, 0
local function Update()
    -- Forever dual-spec switch: no cooldown queries, keep the lines as they are
    if CDM.Swapping() then return 1 end
    local db = DB()
    local n = 0
    if db.enabled and (not db.onlyInCombat or CDM.inCombat) then
        for _, id in ipairs(M.list) do
            if OnCooldown(id) then
                local dur = C_Spell.GetSpellCooldownDuration and SafeCall(C_Spell.GetSpellCooldownDuration, id)
                if dur and dur.GetRemainingDuration then
                    n = n + 1
                    local fs = Line(n)
                    pcall(fs.SetFormattedText, fs, "%s  %.1f", Label(id, db.prefix), dur:GetRemainingDuration())
                    fs:Show()
                end
            end
        end
    end
    if GUI:IsUnlocked() and n == 0 and db.enabled then
        n = 1
        local fs = Line(1)
        fs:SetText((db.prefix ~= "" and (db.prefix .. " ") or "") .. "Mobility  8.5")
        fs:Show()
    end
    if M.styleDirty then Style() end
    for i = n + 1, #M.lines do M.lines[i]:Hide() end
    return n
end

local ticker = CreateFrame("Frame")
ticker:Hide()
ticker:SetScript("OnUpdate", function(self, e)
    acc = acc + e
    if acc < 0.1 then return end
    acc = 0
    if Update() == 0 then
        idle = idle + 0.1
        if idle > 1 and not GUI:IsUnlocked() then self:Hide() end
    else
        idle = 0
    end
end)

local function Wake()
    if not DB().enabled then return end
    idle = 0
    ticker:Show()
end

-- cooldown / cast events: wake only when a tracked ability is (maybe) on
-- cooldown; a running ticker keeps itself alive while lines show
local function WakeIfCooldown()
    if ticker:IsShown() then return end
    local db = DB()
    if not db.enabled then return end
    -- "only in combat": nothing to draw out of combat (combat start wakes it)
    if db.onlyInCombat and not CDM.inCombat and not GUI:IsUnlocked() then return end
    if CDM.Swapping() then return end
    for _, id in ipairs(M.list) do
        if MaybeOnCooldown(id) then
            Wake()
            return
        end
    end
end

local function OnOwnCast(_, _, _, _, spellID)
    if ticker:IsShown() then return end
    -- the cast of a tracked ability: wake (its cooldown may not be readable yet)
    if spellID and not issecretvalue(spellID) then
        for _, id in ipairs(M.list) do
            if id == spellID then Wake() return end
        end
    end
    WakeIfCooldown()
end

function CDM:RefreshMovement()
    if not M.frame then return end
    local db = DB()
    M.list = self:MovementSpells()
    wipe(M.labels)
    local h = (db.text.size + 4) * 3
    M.frame:SetSize(220, h)
    GUI:SetMoverSize(MOVER, 220, h)
    GUI:SetMoverEnabled(MOVER, db.enabled and true or false)
    M.frame:SetShown(db.enabled and true or false)
    M.frame:SetAlpha(db.alpha or 1)
    Style()
    Update()
    if db.enabled then Wake() else ticker:Hide() end
    if self.RefreshFreeMovement then self:RefreshFreeMovement() end
end

local Events = {}
function CDM:SetupMovement()
    if M.frame then return end
    local holder = GUI:CreateMover(MOVER, "Mobility", 220, 54, { "TOP", "CENTER", 0, 120 })
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetPoint("TOP", holder, "TOP")
    f:EnableMouse(false)
    M.frame = f
    if self.MovementEditTabs then GUI:SetMoverSettings(MOVER, self:MovementEditTabs()) end
    GUI:RegisterEvent("SPELL_UPDATE_COOLDOWN", Events, WakeIfCooldown)
    GUI:RegisterEvent("PLAYER_REGEN_DISABLED", Events, Wake)
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", Events, OnOwnCast, "player")
    GUI:On("CDM_SPEC_CHANGED", Events, function() CDM:RefreshMovement() end)
    GUI:On("UNLOCK_CHANGED", Events, function() CDM:RefreshMovement() end)
    self:AddHandler("SPELLS_CHANGED", function()
        if CDM.Swapping() then return end   -- AfterTalentSwap refreshes
        M.list = CDM:MovementSpells()
        wipe(M.labels)
    end)
    self:RefreshMovement()
    self:SetupFreeMovement()
end

-------------------------------------------------------------------------------
-- Free movement alert: "FREE MOVEMENT: 7.4s" while Time Spiral (a free cast
-- of your movement ability) or Spatial Paradox (casting while moving) is up.
--   * aura read by spell id (clean fields only; a secret / restricted aura
--     counts as present with an estimated time)
--   * combat fallback: Time Spiral lights the player's movement ability with
--     a proc glow (glow event ids are never secret) -> a 10 s window
--   * events only while enabled, the 10 Hz text ticker only while active
-------------------------------------------------------------------------------
local FM_MOVER = "CDM_FreeMovement"
local FREE, PARADOX = "FREE MOVEMENT", "SPATIAL PARADOX"
local FM_WINDOW = 10
-- Time Spiral lands under a different id per recipient class
local FM_AURAS = {}
for _, id in ipairs({ 375226, 375229, 375230, 375234, 375238, 375240, 375252, 375253, 375254, 375255,
                      375256, 375257, 375258, 374968 }) do
    FM_AURAS[#FM_AURAS + 1] = { id = id, label = FREE }
end
for _, id in ipairs({ 406732, 406789, 443328 }) do FM_AURAS[#FM_AURAS + 1] = { id = id, label = PARADOX } end
-- talents that light a movement ability for other reasons: casting one of
-- the listed spells ignores the next glow for a moment
local FM_GLOW_NOISE = {
    { talent = 427640, spells = { 198793, 370965, 195072 } },   -- Inertia
    { talent = 427794, spells = { 195072 } },                   -- Dash of Chaos
    { talent = 385899, spells = { 385899 } },                   -- Soulburn
}

local FM = { testUntil = 0, glowUntil = 0, suppressUntil = 0, auraSeen = 0, triggers = {}, noise = {} }

local function FMDB() return CDM.db.movement.freeMove end

local function ReadAura()
    local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    if not get then return nil end
    for _, a in ipairs(FM_AURAS) do
        local ok, aura = pcall(get, a.id)
        if ok and issecretvalue(aura) then
            return a.label, nil
        elseif ok and aura ~= nil then
            local okE, exp = pcall(function() return aura.expirationTime end)
            if okE and not issecretvalue(exp) and type(exp) == "number" and exp > 0 then
                return a.label, exp - GetTime()
            end
            return a.label, nil
        end
    end
    return nil
end

-- label + remaining seconds (plain numbers only) or nil
local function Current()
    local now = GetTime()
    if FM.testUntil > now then return FREE, FM.testUntil - now, true end
    local label, rem = ReadAura()
    if label then
        if FM.auraSeen == 0 then FM.auraSeen = now end
        return label, rem or math.max(0, FM.auraSeen + FM_WINDOW - now)
    end
    FM.auraSeen = 0
    if FM.glowUntil > now then return FREE, FM.glowUntil - now end
    return nil
end

local function PlayAlert()
    local db = FMDB()
    if not db.sound then return end
    local path = GUI.Media:Sound(db.soundFile)
    if path then
        PlaySoundFile(path, "Master")
    else
        PlaySound(SOUNDKIT.RAID_WARNING or 8959, "Master")
    end
end

local function FMStyle()
    local f = FM.frame
    if not f then return end
    local cfg = FMDB().text
    CDM:ApplyFont(f.text, cfg)
    f.text:ClearAllPoints()
    f.text:SetPoint("CENTER", f, "CENTER", cfg.x or 0, cfg.y or 0)
    local w, h = 320, (cfg.size or 22) + 10
    f:SetSize(w, h)
    GUI:SetMoverSize(FM_MOVER, w, h)
end

local fmAcc = 0
local fmTicker = CreateFrame("Frame")
fmTicker:Hide()

local function FMUpdate()
    local f = FM.frame
    if not f then return false end
    local db = FMDB()
    local label, rem, isTest = Current()
    if not db.enabled and not isTest then label = nil end
    if label then
        if not FM.active and not isTest then PlayAlert() end
        FM.active = true
        f.text:SetFormattedText("%s: %.1fs", label, math.max(0, rem or 0))
        local c = db.text.color or { 0, 0.85, 1 }
        if db.pulse then
            local p = (math.sin(GetTime() * 10) + 1) * 0.5
            f.text:SetTextColor(c[1] + (1 - c[1]) * p, c[2] + (1 - c[2]) * p, c[3] + (1 - c[3]) * p, 1)
        else
            f.text:SetTextColor(c[1], c[2], c[3], 1)
        end
        f:Show()
        return true
    end
    FM.active = false
    if GUI:IsUnlocked() and db.enabled then
        local c = db.text.color or { 0, 0.85, 1 }
        f.text:SetText(FREE .. ": 8.5s")
        f.text:SetTextColor(c[1], c[2], c[3], 1)
        f:Show()
    else
        f:Hide()
    end
    return false
end

fmTicker:SetScript("OnUpdate", function(self, e)
    fmAcc = fmAcc + e
    if fmAcc < 0.1 then return end
    fmAcc = 0
    if not FMUpdate() then self:Hide() end
end)

local function FMWake()
    fmAcc = 0.1
    fmTicker:Show()
end

local function RebuildNoise()
    wipe(FM.noise)
    for _, e in ipairs(FM_GLOW_NOISE) do
        if CDM:IsKnownSpell(e.talent) then
            for _, sid in ipairs(e.spells) do FM.noise[sid] = true end
        end
    end
    wipe(FM.triggers)
    local _, class = UnitClass("player")
    for _, list in pairs(class and CDM.MOVEMENT[class] or {}) do
        for _, id in ipairs(list) do FM.triggers[id] = true end
    end
end

local FMEvents = {}
local fmPending = false
local function OnAura()
    if fmPending then return end
    fmPending = true
    C_Timer.After(0, function()
        fmPending = false
        if Current() then FMWake() end
    end)
end

local function OnGlow(_, event, spellID)
    if issecretvalue(spellID) or not FM.triggers[spellID] then return end
    local now = GetTime()
    if event == "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW" then
        if now < FM.suppressUntil then return end
        FM.glowUntil = now + FM_WINDOW
        FMWake()
    elseif FM.glowUntil > now then
        -- free cast used or gone: the window ends with the glow
        FM.glowUntil = 0
        FMWake()
    end
end

local function OnSent(_, _, unit, _, _, spellID)
    if unit ~= "player" or issecretvalue(spellID) then return end
    if FM.noise[spellID] then FM.suppressUntil = GetTime() + 1.5 end
end

local fmRegistered = false
local function FMEventsFor(on)
    if on == fmRegistered then return end
    fmRegistered = on
    if on then
        RebuildNoise()
        GUI:RegisterUnitEvent("UNIT_AURA", FMEvents, OnAura, "player")
        GUI:RegisterUnitEvent("UNIT_SPELLCAST_SENT", FMEvents, OnSent, "player")
        GUI:RegisterEvent("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", FMEvents, OnGlow)
        GUI:RegisterEvent("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", FMEvents, OnGlow)
        GUI:RegisterEvent("TRAIT_CONFIG_UPDATED", FMEvents, RebuildNoise)
        GUI:RegisterEvent("PLAYER_ENTERING_WORLD", FMEvents, function() RebuildNoise(); OnAura() end)
    else
        GUI:UnregisterAllEvents(FMEvents)
        GUI:UnregisterUnitEvent("UNIT_AURA", FMEvents)
        GUI:UnregisterUnitEvent("UNIT_SPELLCAST_SENT", FMEvents)
        FM.glowUntil = 0
    end
end

-- 6 s preview with sound (also when the alert itself is off)
function CDM:TestFreeMovement(seconds)
    if not FM.frame then return end
    FM.testUntil = GetTime() + (seconds or 6)
    local db = FMDB()
    if db.sound then
        local path = GUI.Media:Sound(db.soundFile)
        if path then PlaySoundFile(path, "Master") else PlaySound(SOUNDKIT.RAID_WARNING or 8959, "Master") end
    end
    FMWake()
end

function CDM:RefreshFreeMovement()
    if not FM.frame then return end
    local db = FMDB()
    GUI:SetMoverEnabled(FM_MOVER, db.enabled and true or false)
    FMEventsFor(db.enabled and true or false)
    FMStyle()
    if FMUpdate() then FMWake() end
    if db.enabled then OnAura() end
end

function CDM:SetupFreeMovement()
    if FM.frame then return end
    -- WoW Forever: no Time Spiral / Spatial Paradox (alert and mover stay off)
    if GUI.isForever then return end
    local holder = GUI:CreateMover(FM_MOVER, "Free Movement Alert", 320, 32, { "BOTTOM", "CENTER", 0, 128 })
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetPoint("CENTER", holder, "CENTER")
    f:SetFrameStrata("HIGH")
    f:EnableMouse(false)
    f.text = f:CreateFontString(nil, "OVERLAY")
    f.text:SetFontObject(GameFontHighlightSmall)   -- a font must exist before any SetText
    f.text:SetJustifyH("CENTER")
    f:Hide()
    FM.frame = f
    if self.FreeMovementEditTabs then GUI:SetMoverSettings(FM_MOVER, self:FreeMovementEditTabs()) end
    -- UNLOCK_CHANGED: RefreshMovement already refreshes this alert
    self:RefreshFreeMovement()
end

CDM.broken = nil
