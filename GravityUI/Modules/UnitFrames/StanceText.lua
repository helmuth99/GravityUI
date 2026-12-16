-------------------------------------------------------------------------------
-- GravityUI - Player frame element: Stance Text
-- Shows the current stance / shapeshift form / stealth / aura of the player
-- as text ("[ BEAR ]"). Anchored to the Player frame by default; "Detach"
-- gives it an own Edit Mode mover.
--
-- Detection (no hardcoded names - every name comes from the spell API, so it
-- is localized):
--   * stance bar forms: GetShapeshiftFormInfo -> spellID -> C_Spell.GetSpellName
--     (druid forms, warrior stances, paladin auras, rogue stealth, shadowform)
--   * buffs without a form (metamorphosis, shadow dance ...): a short list of
--     spell IDs checked with C_UnitAuras.GetPlayerAuraBySpellID
-- Secret values: anything the client may hand out as a secret is checked with
-- issecretvalue before it is compared or used as a key; the final text is set
-- with SetFormattedText, so a secret name is never concatenated in Lua.
-------------------------------------------------------------------------------
local _, GUI = ...
local UF = GUI:GetModule("UnitFrames")
local T = GUI.Theme
local U = GUI.Utils

local MOVER_KEY = "UF_StanceText"
UF.STANCE_MOVER = MOVER_KEY

local ST = {}              -- event owner
local inCombat = false
local auraPending = false

-- classes that can have a stance / form / aura text
local CLASSES = { DRUID = true, WARRIOR = true, PALADIN = true, ROGUE = true, PRIEST = true, DEMONHUNTER = true }

-- buffs that change the "stance" without being a stance bar form (checked
-- first: they are more specific than the form, e.g. Shadow Dance > Stealth)
local AURA_FORMS = {
    ROGUE       = { 185422, 11327, 115192 },   -- Shadow Dance, Vanish, Subterfuge
    PRIEST      = { 194249, 232698 },          -- Voidform, Shadowform (fallback)
    DEMONHUNTER = { 162264, 187827 },          -- Metamorphosis (Havoc, Vengeance)
}

-- preview / Edit Mode sample when no form is known yet (spell IDs, localized)
local SAMPLE = { DRUID = 768, WARRIOR = 386164, PALADIN = 465, ROGUE = 1784, PRIEST = 232698, DEMONHUNTER = 162264 }

UF.STANCE_BRACKETS = {
    { value = "brackets", text = "[ STANCE ]",   fmt = "[ %s ]" },
    { value = "none",     text = "STANCE",       fmt = "%s" },
    { value = "hyphens",  text = "- STANCE -",   fmt = "- %s -" },
    { value = "arrows",   text = ">> STANCE <<", fmt = ">> %s <<" },
    { value = "colon",    text = ": STANCE :",   fmt = ": %s :" },
}
local FORMAT = {}
for _, b in ipairs(UF.STANCE_BRACKETS) do FORMAT[b.value] = b.fmt end

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function Secret(v)
    return issecretvalue ~= nil and issecretvalue(v) or false
end

-- "is there a value" without a boolean test on a (possibly) secret value
local function Has(v)
    return Secret(v) or v ~= nil
end

local function PlayerClass()
    local _, class = UnitClass("player")
    if Secret(class) then return nil end
    return class
end

local function SpellName(id)
    if Secret(id) or not id then return nil end
    if not (C_Spell and C_Spell.GetSpellName) then return nil end
    return C_Spell.GetSpellName(id)    -- may be secret; callers only format it
end

local function HasAura(id)
    local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    if not get then return false end
    local ok, aura = pcall(get, id)
    if not ok or Secret(aura) then return false end
    return aura ~= nil
end

local function NumForms()
    local n = GetNumShapeshiftForms and GetNumShapeshiftForms() or 0
    if Secret(n) or type(n) ~= "number" then return 0 end
    return n
end

-- spellID of the active stance bar form (nil = none / unknown)
local function ActiveFormSpell(numForms)
    if not GetShapeshiftFormInfo then return nil end
    for i = 1, numForms do
        local _, active, _, spellID = GetShapeshiftFormInfo(i)
        if not Secret(active) and active and not Secret(spellID) and spellID then
            return spellID
        end
    end
    -- fallback: the form index (some forms do not report isActive)
    local idx = GetShapeshiftForm and GetShapeshiftForm()
    if not Secret(idx) and type(idx) == "number" and idx > 0 then
        local _, _, _, spellID = GetShapeshiftFormInfo(idx)
        if not Secret(spellID) and spellID then return spellID end
    end
    return nil
end

-- name of the current stance (may be a secret string) + whether the player
-- has stances at all (decides if the "normal" text can show)
local function CurrentStance()
    local class = PlayerClass()
    for _, id in ipairs(class and AURA_FORMS[class] or {}) do
        if HasAura(id) then
            local name = SpellName(id)
            if Has(name) then return name, true end
        end
    end
    local n = NumForms()
    local spellID = ActiveFormSpell(n)
    if spellID then
        local name = SpellName(spellID)
        if Has(name) then return name, true end
    end
    -- Havoc: Blade Dance turns into Death Sweep while Metamorphosis is active
    if class == "DEMONHUNTER" and C_Spell and C_Spell.GetOverrideSpell then
        local ov = C_Spell.GetOverrideSpell(188499)
        if not Secret(ov) and ov == 210152 then
            return SpellName(162264), true
        end
    end
    return nil, n > 0 or class == "DEMONHUNTER"
end

local function SampleName()
    local name = CurrentStance()
    if Has(name) then return name end
    if NumForms() > 0 and GetShapeshiftFormInfo then
        local _, _, _, spellID = GetShapeshiftFormInfo(1)
        name = SpellName(spellID)
        if Has(name) then return name end
    end
    local class = PlayerClass()
    name = SpellName(class and SAMPLE[class])
    if Has(name) then return name end
    return "Stance"
end

-- UTF-8 aware uppercase for Latin-1 accents and Cyrillic (string.upper only
-- knows a-z, which would turn "Bärengestalt" into "BäRENGESTALT")
local function UpperLatin1(c)
    local b = c:byte()
    if b == 183 then return nil end            -- division sign
    return "\195" .. string.char(b - 32)
end
local function UpperCyrA(c) return "\208" .. string.char(c:byte() - 32) end
local function UpperCyrB(c) return "\208" .. string.char(c:byte() + 32) end

local function Upper(s)
    s = s:upper()
    s = s:gsub("\195([\160-\190])", UpperLatin1)
    s = s:gsub("\208([\176-\191])", UpperCyrA)
    s = s:gsub("\209([\128-\143])", UpperCyrB)
    s = s:gsub("\209\145", "\208\129")
    return s
end

local function Shorten(s)
    local loc = GetLocale and GetLocale() or "enUS"
    if loc:sub(1, 2) ~= "en" then return s end
    s = s:gsub("%s+Form$", "")
    s = s:gsub("%s+Stance$", "")
    s = s:gsub("%s+Aura$", "")
    return s
end

-- formatted names memoized per option combo (UNIT_AURA re-renders every 0.1 s);
-- wiped on settings changes (LayoutStanceText) and when it grows too large
local processCache = { {}, {}, {}, {} }
local processCount = 0
local function WipeProcessCache()
    for i = 1, 4 do wipe(processCache[i]) end
    processCount = 0
end

local function Process(name, cfg)
    if Secret(name) or type(name) ~= "string" then return name end
    local short, up = cfg.shortNames and true or false, cfg.upper and true or false
    if not short and not up then return name end
    local bucket = processCache[(short and 1 or 0) + (up and 2 or 0)]
    local out = bucket[name]
    if out then return out end
    out = name
    if short then out = Shorten(out) end
    if up then out = Upper(out) end
    if processCount >= 64 then WipeProcessCache() end
    bucket[name] = out
    processCount = processCount + 1
    return out
end

local function Cfg()
    return UF:UnitDB("player").stanceText
end

function UF:StanceSupported()
    local class = PlayerClass()
    return (class and CLASSES[class]) or NumForms() > 0 or false
end

-------------------------------------------------------------------------------
-- Build (called from CreateIndicators for the player frame)
-------------------------------------------------------------------------------
local function OnAuraTimer()
    auraPending = false
    UF:UpdateStanceText()
end

local function QueueAuraUpdate()
    if auraPending then return end
    local cfg = Cfg()
    if not (cfg and cfg.enabled) then return end
    auraPending = true
    C_Timer.After(0.1, OnAuraTimer)
end

local function Update() UF:UpdateStanceText() end
local function OnRegenDisabled() inCombat = true; Update() end
local function OnRegenEnabled() inCombat = false; Update() end

-- events only while the text is enabled (settings changes re-sync live)
local eventsOn = false
local function SyncEvents(on)
    on = on and true or false
    if on == eventsOn then return end
    eventsOn = on
    if on then
        inCombat = InCombatLockdown() and true or false
        GUI:RegisterEvent("UPDATE_SHAPESHIFT_FORM", ST, Update)
        GUI:RegisterEvent("UPDATE_SHAPESHIFT_FORMS", ST, Update)
        GUI:RegisterEvent("PLAYER_ENTERING_WORLD", ST, Update)
        GUI:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED", ST, Update)
        GUI:RegisterEvent("PLAYER_REGEN_DISABLED", ST, OnRegenDisabled)
        GUI:RegisterEvent("PLAYER_REGEN_ENABLED", ST, OnRegenEnabled)
        local class = PlayerClass()
        if class and AURA_FORMS[class] then
            GUI:RegisterUnitEvent("UNIT_AURA", ST, QueueAuraUpdate, "player")
        end
    else
        GUI:UnregisterAllEvents(ST)
        GUI:UnregisterAllUnitEvents(ST)
    end
end

function UF:CreateStanceText(frame)
    local cfg = Cfg()
    if not cfg then return end
    -- options preview frame (UnitFrames\Preview.lua): text only, no mover / events
    local preview = frame.guiPreview
    if not preview then
        local holder = GUI:CreateMover(MOVER_KEY, "Player Stance Text", 140, 24, { "CENTER", "CENTER", 0, -180 })
        self.stanceHolder = holder
        if self.StanceEditTabs then GUI:SetMoverSettings(MOVER_KEY, self:StanceEditTabs()) end
    end

    local layer = CreateFrame("Frame", nil, frame)
    layer:SetAllPoints(frame)
    local fs = layer:CreateFontString(nil, "OVERLAY")
    fs:SetWordWrap(false)
    T:ApplyTextFont(fs, cfg)     -- font must exist before the first SetText
    layer.text = fs
    layer:Hide()
    frame.GUIStance = layer
    if preview then return end

    SyncEvents(cfg.enabled)
    GUI:On("UNLOCK_CHANGED", ST, Update)
    GUI:On("EDITMODE_FILTER_CHANGED", ST, Update)
end

-------------------------------------------------------------------------------
-- Layout (position, font, color) - live, also in combat (no secure frames)
-------------------------------------------------------------------------------
local function Justify(point)
    if point:find("LEFT") then return "LEFT" end
    if point:find("RIGHT") then return "RIGHT" end
    return "CENTER"
end

function UF:LayoutStanceText(frame)
    frame = frame or self.frames.player
    local layer = frame and frame.GUIStance
    if not layer then return end
    local cfg = Cfg()
    local fs = layer.text
    local holder = self.stanceHolder
    local preview = frame.guiPreview
    local detached = cfg.detached and holder ~= nil
    if preview then
        -- the preview shows the attached text; a detached one sits elsewhere
        WipeProcessCache()
        T:ApplyTextFont(fs, cfg)
        fs:SetTextColor(self:ResolveColor(cfg.colorMode, cfg.customColor, "player"))
        fs:ClearAllPoints()
        fs:SetPoint(cfg.point, frame, cfg.relPoint, cfg.x, cfg.y)
        fs:SetJustifyH(Justify(cfg.point))
        layer:SetFrameLevel((frame.TextLayer or frame):GetFrameLevel() + 2)
        self:UpdateStanceText(frame)
        return
    end
    SyncEvents(cfg.enabled)
    WipeProcessCache()

    GUI:SetMoverEnabled(MOVER_KEY, (cfg.enabled and detached and self:StanceSupported()) and true or false)
    GUI:SetMoverSize(MOVER_KEY, math.max(60, U.Round(cfg.size * 8)), cfg.size + 8)

    T:ApplyTextFont(fs, cfg)
    fs:SetTextColor(self:ResolveColor(cfg.colorMode, cfg.customColor, "player"))
    fs:ClearAllPoints()
    if detached then
        layer:SetParent(holder)
        layer:ClearAllPoints()
        layer:SetAllPoints(holder)
        layer:SetFrameStrata(cfg.strata or "MEDIUM")
        layer:SetFrameLevel(10)
        fs:SetPoint("CENTER", holder, "CENTER", 0, 0)
        fs:SetJustifyH("CENTER")
    else
        layer:SetParent(frame)
        layer:ClearAllPoints()
        layer:SetAllPoints(frame)
        layer:SetFrameStrata(frame:GetFrameStrata())
        layer:SetFrameLevel((frame.TextLayer or frame):GetFrameLevel() + 2)
        fs:SetPoint(cfg.point, frame, cfg.relPoint, cfg.x, cfg.y)
        fs:SetJustifyH(Justify(cfg.point))
    end
    self:UpdateStanceText(frame)
end

-------------------------------------------------------------------------------
-- Text + visibility (events)
-------------------------------------------------------------------------------
local function Filtered(cfg)
    if not GUI:IsUnlocked() then return false end
    if cfg.detached then return GUI:IsMoverFiltered(MOVER_KEY) end
    return GUI:IsMoverFiltered("UF_player")
end

function UF:UpdateStanceText(frame)
    frame = frame or self.frames.player
    local layer = frame and frame.GUIStance
    if not layer then return end
    local cfg = Cfg()
    if not cfg.enabled or not self:StanceSupported() or (frame.guiPreview and cfg.detached) then
        layer:Hide()
        return
    end

    local name
    local preview = frame.guiPreview or GUI:IsUnlocked() or self.testMode or self.stancePreview
    if preview then
        if not frame.guiPreview and Filtered(cfg) then layer:Hide() return end
        name = SampleName()
    else
        if cfg.onlyCombat and not inCombat then layer:Hide() return end
        local hasForms
        name, hasForms = CurrentStance()
        if not Has(name) then
            if cfg.hideNormal or not hasForms then layer:Hide() return end
            name = (cfg.normalText and cfg.normalText ~= "") and cfg.normalText or "Normal"
        end
    end

    layer.text:SetFormattedText(FORMAT[cfg.bracketStyle] or "%s", Process(name, cfg))
    layer:Show()
end

function UF:RefreshStanceText()
    self:LayoutStanceText()
end

-- Options "Preview" (session only; Edit Mode / test mode preview on their own)
function UF:SetStancePreview(on)
    self.stancePreview = on and true or nil
    self:UpdateStanceText()
end

-- Detach: the first time, the mover starts where the text currently is
function UF:SetStanceDetached(on)
    local cfg = Cfg()
    on = on and true or false
    if on and not cfg.detached and not (GUI.db.profile.movers[MOVER_KEY]) then
        local frame = self.frames.player
        local fs = frame and frame.GUIStance and frame.GUIStance.text
        local cx, cy
        if fs and fs:IsVisible() then cx, cy = fs:GetCenter() end
        if cx and cy and not Secret(cx) and not Secret(cy) then
            local s = fs:GetEffectiveScale() / UIParent:GetEffectiveScale()
            local ux, uy = UIParent:GetCenter()
            GUI:SetMoverPosition(MOVER_KEY, { point = "CENTER", rel = "UIParent", relPoint = "CENTER",
                                              x = cx * s - ux, y = cy * s - uy, auto = true })
        end
    end
    cfg.detached = on
    self:RefreshStanceText()
end

-- Edit Mode "Elements" list: "Detach from frame" can be switched there
if GUI.RegisterOptionalMover then
    GUI:RegisterOptionalMover({
        position = true, key = MOVER_KEY, label = "Player Stance Text", page = "unitframes",
        desc = "The stance text gets its own element instead of sitting on the Player frame (Unit Frames > Stance Text > Detach from frame).",
        isEnabled = function() return Cfg().detached and true or false end,
        setEnabled = function(on) UF:SetStanceDetached(on) end,
        isAvailable = function()
            if not UF:IsEnabled() then return false, "Module Unit Frames is off" end
            if not Cfg().enabled then return false, "Stance text is off" end
            if not UF:StanceSupported() then return false, "No stances on this character" end
            return true
        end,
    })
end
