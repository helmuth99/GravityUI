-------------------------------------------------------------------------------
-- GravityUI - Combat Alerts
-- Big on-screen texts around combat. Every alert type is one tab of the
-- options page and one Edit Mode element:
--   Pet            pet dead / missing, pet not attacking         (Pet.lua)
--   Combat Status  "+Combat" / "-Combat" when combat starts / ends (CombatStatus.lua)
--   Deaths         a group / raid member died                    (Deaths.lua)
--   Raid Warnings  Soulwell / Feast / Repair Bot / Portal ... put down (RaidWarnings.lua)
--   Gateway        "Gateway usable!" near a Demonic Gateway      (Gateway.lua)
--
-- Alert types register themselves (new type = one file + its Modules.xml line):
--   local A = CA:RegisterAlert({
--       key = "pet", label = "Pet", order = 10,
--       defaults = { enabled = true, ... },               -> profile.combatalerts.pet
--       mover = { key = "CA_Pet", label = "Pet Warning", w = 400, h = 40,
--                 default = { "CENTER", "CENTER", 0, -100 } },
--   })
--   function A:Start() end      -- switched on (module + own toggle): events, frames
--   function A:Stop() end       -- switched off: events off, frames hidden
--   function A:Apply() end      -- settings / theme / Edit Mode changed (while on)
--   function A:Test(kind) end   -- options preview buttons
--   function A:Sections(L, O, edit) end   -- option sections (page tab + Edit Mode)
-- The module owns the lifecycle (CA:SyncAlert); A:Refresh() applies a
-- setting live from the options or the Edit Mode panel.
--
-- Midnight 12.x: every game value that may be secret goes through Plain /
-- Bool before Lua compares it; names reach the screen via SetFormattedText.
-- Content frames are children of the Edit Mode holder, so the Edit Mode
-- filter (holder alpha) hides them together with the element.
-------------------------------------------------------------------------------
local _, GUI = ...

local issecretvalue = issecretvalue or function() return false end
local pcall, type, ipairs = pcall, type, ipairs

local DEFAULTS = {}

local CA = GUI:NewModule("CombatAlerts", {
    label = "Combat Alerts",
    desc  = "Pet warnings, combat start / end text, group death announcements and raid warnings.",
    key   = "combatalerts",
    order = 52,
    enabledByDefault = true,
    liveToggle = true,
    defaults = DEFAULTS,
})

CA.class = select(2, UnitClass("player"))
CA.alerts = {}
CA.byKey = {}

function CA:DB() return GUI.db.profile.combatalerts end

-------------------------------------------------------------------------------
-- Secret-safe helpers (shared by the alert files)
-------------------------------------------------------------------------------
local function Plain(v)
    if v == nil or issecretvalue(v) then return nil end
    return v
end
CA.Plain = Plain

-- nil -> false, secret -> secretFallback
local function Bool(v, secretFallback)
    if v ~= nil and issecretvalue(v) then return secretFallback and true or false end
    return v and true or false
end
CA.Bool = Bool

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then return nil end
    return a, b, c, d
end
CA.Call = Call

function CA.Known(spellID)
    if not spellID then return false end
    if Bool(Call(IsPlayerSpell, spellID)) then return true end
    if C_SpellBook and Bool(Call(C_SpellBook.IsSpellKnownOrInSpellBook, spellID)) then return true end
    if Bool(Call(IsSpellKnown, spellID)) then return true end
    return false
end

function CA.SpecID()
    local idx = (C_SpecializationInfo and Plain(Call(C_SpecializationInfo.GetSpecialization)))
        or Plain(Call(GetSpecialization))
    if not idx then return 0 end
    local id = (C_SpecializationInfo and Plain(Call(C_SpecializationInfo.GetSpecializationInfo, idx)))
        or Plain(Call(GetSpecializationInfo, idx))
    return tonumber(id) or 0
end

-- true / false, nil = the game does not tell right now (secret / unavailable)
function CA.PlayerAura(spellID)
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return nil end
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
    if not ok or (aura ~= nil and issecretvalue(aura)) then return nil end
    return aura ~= nil
end

function CA.Color(c, fallback)
    c = c or fallback or { 1, 1, 1, 1 }
    return c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1
end

function CA.ClassHex(classFile)
    if type(classFile) ~= "string" or issecretvalue(classFile) then return nil end
    return GUI.Utils.ToHex(GUI.Utils.ClassColor(classFile))
end

local lastSound = {}
-- name: LibSharedMedia sound ("None" = off); throttle: seconds per alert key
function CA:PlaySound(name, channel, throttleKey, throttle)
    local path = GUI.Media:Sound(name)
    if not path then return end
    if throttleKey then
        local now = GetTime()
        if lastSound[throttleKey] and now - lastSound[throttleKey] < (throttle or 1) then return end
        lastSound[throttleKey] = now
    end
    pcall(PlaySoundFile, path, channel or "Master")
end

-- dropdown items shared by the option builders
CA.STRATA = {
    { value = "BACKGROUND", text = "Background" }, { value = "LOW", text = "Low" },
    { value = "MEDIUM", text = "Medium" }, { value = "HIGH", text = "High" },
    { value = "DIALOG", text = "Dialog" }, { value = "FULLSCREEN", text = "Fullscreen" },
    { value = "FULLSCREEN_DIALOG", text = "Fullscreen dialog" }, { value = "TOOLTIP", text = "Tooltip" },
}
CA.CHANNELS = {
    { value = "Master", text = "Master" }, { value = "SFX", text = "Sound effects" },
    { value = "Ambience", text = "Ambience" }, { value = "Dialog", text = "Dialog" }, { value = "Music", text = "Music" },
}
local VALID_STRATA = {}
for _, it in ipairs(CA.STRATA) do VALID_STRATA[it.value] = true end
function CA.Strata(v) return VALID_STRATA[v] and v or "HIGH" end

-------------------------------------------------------------------------------
-- Text frames (children of the Edit Mode holder)
-------------------------------------------------------------------------------
-- frame + centered font string + optional pulse (looping alpha bounce)
function CA:NewTextFrame(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(parent)
    f:EnableMouse(false)
    local fs = f:CreateFontString(nil, "OVERLAY")
    GUI.Theme:ApplyFont(fs, 14, "OUTLINE")   -- a font before any SetText
    fs:SetPoint("CENTER")
    fs:SetJustifyH("CENTER")
    fs:SetWordWrap(false)
    f.text = fs
    local pulse = f:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local a = pulse:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(0.35)
    a:SetDuration(0.6)
    f.pulse = pulse
    f:Hide()
    return f
end

-- font from the per-text override chain (font "" = theme font, outline
-- "global" = outlined like every screen alert)
function CA:StyleText(fs, cfg, size)
    GUI.Theme:ApplyTextFont(fs, cfg, size or cfg.size, "OUTLINE")
end

-- width / height a font string needs for each of the given texts
function CA:MeasureText(fs, texts)
    local w, h = 0, 0
    local old = fs:GetText()
    for _, t in ipairs(texts) do
        fs:SetText(t ~= "" and t or " ")
        w = math.max(w, fs:GetUnboundedStringWidth() or 0)
        h = math.max(h, fs:GetStringHeight() or 0)
    end
    fs:SetText(old or "")
    return math.ceil(w), math.ceil(h)
end

-------------------------------------------------------------------------------
-- Alert registry
-------------------------------------------------------------------------------
local Alert = {}
Alert.__index = Alert

function Alert:DB() return GUI.db.profile.combatalerts[self.key] end

function Alert:Wanted()
    return CA:IsEnabled() and GUI.db and self:DB().enabled and true or false
end

-- Edit Mode shows samples (unless the element is filtered out)
function Alert:InEditMode()
    return GUI:IsUnlocked() and not GUI:IsMoverFiltered(self.mover.key)
end

function Alert:Holder()
    if not self.holder then
        local m = self.mover
        self.holder = GUI:CreateMover(m.key, m.label, m.w, m.h, m.default)
        GUI:SetMoverEnabled(m.key, false)
        if CA.EditTabs then GUI:SetMoverSettings(m.key, CA:EditTabs(self)) end
    end
    return self.holder
end

function Alert:SetHolderSize(w, h)
    if not self.holder then return end
    w, h = math.max(40, math.ceil(w)), math.max(12, math.ceil(h))
    if self.holderW ~= w or self.holderH ~= h then
        self.holderW, self.holderH = w, h
        GUI:SetMoverSize(self.mover.key, w, h)
    end
end

function Alert:Refresh()
    CA:SyncAlert(self)
end

-- options preview buttons (module must be on: a disabled module creates no frames)
function Alert:RunTest(kind)
    if not CA:IsEnabled() then
        CA:Print("Enable the Combat Alerts module first (power button in the sidebar).")
        return
    end
    self:Holder()
    if self.Prepare then self:Prepare() end
    if self.Test then self:Test(kind) end
end

function Alert:Start() end
function Alert:Stop() end
function Alert:Apply() end

function CA:RegisterAlert(def)
    assert(type(def) == "table" and def.key and def.mover, "RegisterAlert needs key + mover")
    setmetatable(def, Alert)
    def.order = def.order or (#self.alerts + 1) * 10
    DEFAULTS[def.key] = def.defaults or { enabled = true }
    self.byKey[def.key] = def
    self.alerts[#self.alerts + 1] = def
    table.sort(self.alerts, function(a, b) return a.order < b.order end)
    -- Edit Mode "Elements" list: the alert can be switched on / off there
    -- (also while it is off)
    if GUI.RegisterOptionalMover then
        GUI:RegisterOptionalMover({
            key = def.mover.key, label = def.mover.label or def.label or def.key, category = "Combat Alerts",
            desc = def.desc, page = "combatalerts", tab = def.key,
            isEnabled = function() return GUI.db and def:DB().enabled and true or false end,
            setEnabled = function(on)
                def:DB().enabled = on and true or false
                def:Refresh()
            end,
            isAvailable = function()
                if not CA:IsEnabled() then return false, "Module Combat Alerts is off" end
                return true
            end,
        })
    end
    return def
end

-- start / stop / apply one alert so it matches module + own toggle
function CA:SyncAlert(a)
    if not GUI.db then return end
    if a:Wanted() then
        a:Holder()
        GUI:SetMoverEnabled(a.mover.key, true)
        if a.Prepare then a:Prepare() end
        if not a.running then
            a.running = true
            local ok, err = pcall(a.Start, a)
            if not ok then geterrorhandler()(err) end
        end
        local ok, err = pcall(a.Apply, a)
        if not ok then geterrorhandler()(err) end
    else
        if a.running then
            a.running = false
            local ok, err = pcall(a.Stop, a)
            if not ok then geterrorhandler()(err) end
        end
        GUI:UnregisterAllEvents(a)
        if a.holder then GUI:SetMoverEnabled(a.mover.key, false) end
    end
end

function CA:Refresh()
    if not GUI.db then return end
    for _, a in ipairs(self.alerts) do self:SyncAlert(a) end
end

-------------------------------------------------------------------------------
-- Overlap with Buff Reminder: its "Missing pet" icon covers the dead /
-- missing case, so the big pet text stays quiet while that icon is active;
-- kind "passive": its "Passive pet" icon is active (pet set to passive), which
-- covers the "not attacking" case. Buff Reminder runs on WoW Forever too.
-------------------------------------------------------------------------------
function CA:BuffReminderCoversPet(kind)
    local br = GUI:GetModule("BuffReminder")
    if not (br and br:IsEnabled()) then return false end
    local db = GUI.db.profile.buffreminder
    local r, sp = db and db.reminders, db and db.specials
    local key = (kind == "passive") and "pet_passive" or "pet"
    if not (r and r.enabled and sp and sp.enabled and sp.enabled[key]) then return false end
    if kind == "passive" then
        if not br.PetPassive then return false end
        local ok, passive = pcall(br.PetPassive, br)
        if not (ok and passive) then return false end
    end
    if br.pass and br.ShowCategory then
        local ok, show = pcall(br.ShowCategory, br, "pets")
        if ok and show == false then return false end
    end
    -- Buff Reminder hides everything (resting, vehicle, flying, pet battle): no icon there
    if br.HardHidden then
        local ok, hidden = pcall(br.HardHidden, br)
        if ok and hidden then return false end
    end
    return true
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
function CA:OnEnable()
    self:Refresh()
end

function CA:OnDisable()
    for _, a in ipairs(self.alerts) do self:SyncAlert(a) end
end

function CA:OnProfileChanged()
    self:Refresh()
end

local function RefreshIfOn()
    if CA:IsEnabled() then CA:Refresh() end
end

GUI:On("UNLOCK_CHANGED", CA, RefreshIfOn)
GUI:On("EDITMODE_FILTER_CHANGED", CA, RefreshIfOn)
GUI:On("THEME_CHANGED", CA, RefreshIfOn)
GUI:On("PIXEL_SCALE_CHANGED", CA, RefreshIfOn)
GUI:On("PROFILE_SECTION_RESET", CA, function(_, _, key)
    if key == "combatalerts" then RefreshIfOn() end
end)
