-------------------------------------------------------------------------------
-- GravityUI - Forever
-- Small helpers for WoW Forever only (mana cost preview on
-- the player frame, hunter pet happiness, surnames, uprank, quest rewards,
-- gathering skill, map fade, auto companion). On Retail none of these files
-- does anything: no module, no defaults, no options page, no Edit Mode
-- elements (every file returns right away there).
--
-- The module has the usual power button; inside, every feature is one tab
-- of the options page, has its own "Enable" switch (off by default) and
-- (when it draws something) its own Edit Mode element (group "Forever").
--
-- Features register themselves (new feature = one file + its Modules.xml line):
--   local X = FV:RegisterFeature({
--       key = "petHappiness", label = "Pet Happiness", order = 30,
--       desc = "...", keywords = "...",
--       defaults = { enabled = false, ... },            -> profile.forever.petHappiness
--       mover = { key = "FV_PetHappiness", label = "Pet Happiness", w = 24, h = 24,
--                 default = { "CENTER", "CENTER", 0, -200 } },   -- optional
--       available = function(self) return ok, reason end,      -- optional (API / class)
--   })
--   function X:Start() end      -- switched on (module + own toggle): events, frames
--   function X:Stop() end       -- switched off: events off, frames hidden
--   function X:Apply() end      -- settings / theme / Edit Mode changed (while on)
--   function X:UsesMover() end  -- optional: false = no Edit Mode element right now
--   function X:Sections(L, O, edit) end   -- option sections (page tab + Edit Mode)
-- The module owns the lifecycle (FV:SyncFeature); X:Refresh() applies a
-- setting live from the options or the Edit Mode panel.
-------------------------------------------------------------------------------
local _, GUI = ...
if not GUI.isForever then return end

local pcall, ipairs = pcall, ipairs

local DEFAULTS = {}

local FV = GUI:NewModule("Forever", {
    label = "Forever",
    desc  = "WoW Forever helpers: mana cost preview on the player frame, pet happiness, surnames on frames and plates, "
        .. "uprank on the action bars, best quest reward, gathering skill in tooltips, map fade, auto companion. Each with its own switch.",
    key   = "forever",
    order = 96,
    enabledByDefault = true,
    liveToggle = true,
    clients = { forever = true },
    defaults = DEFAULTS,
})

FV.features = {}
FV.byKey = {}

function FV:DB() return GUI.db.profile.forever end

-------------------------------------------------------------------------------
-- Shared helpers
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue or function() return false end

-- plain (non-secret, non-nil) value
function FV.Plain(v) return v ~= nil and not issecretvalue(v) end

-- run fn at most once per `delay` seconds (event bursts -> one update)
function FV.Throttled(delay, fn)
    local pending = false
    local function Run()
        pending = false
        local ok, err = pcall(fn)
        if not ok then geterrorhandler()(err) end
    end
    return function()
        if pending then return end
        pending = true
        C_Timer.After(delay, Run)
    end
end

-------------------------------------------------------------------------------
-- Feature registry
-------------------------------------------------------------------------------
local Feature = {}
Feature.__index = Feature

function Feature:DB() return GUI.db.profile.forever[self.key] end

function Feature:IsSupported()
    return GUI:ClientSupports(self)
end

-- API / class check of the feature (ok, reason)
function Feature:IsAvailable()
    if not self:IsSupported() then return false, GUI.UNSUPPORTED_TEXT end
    if not self.available then return true end
    local ok, avail, reason = pcall(self.available, self)
    if not ok then return false end
    return avail ~= false, reason
end

function Feature:Wanted()
    if not (GUI.db and FV:IsEnabled() and self:DB().enabled) then return false end
    return (self:IsAvailable()) and true or false
end

function Feature:UsesMover() return self.mover ~= nil end

-- Edit Mode shows samples (unless the element is filtered out)
function Feature:InEditMode()
    if not (self.mover and self:UsesMover()) then return false end
    return GUI:IsUnlocked() and not GUI:IsMoverFiltered(self.mover.key)
end

-- Edit Mode holder (created on first use: a disabled feature creates nothing)
function Feature:Holder()
    if not self.mover then return nil end
    if not self.holder then
        local m = self.mover
        self.holder = GUI:CreateMover(m.key, m.label, m.w, m.h, m.default)
        GUI:SetMoverEnabled(m.key, false)
        if FV.EditTabs then GUI:SetMoverSettings(m.key, FV:EditTabs(self)) end
    end
    return self.holder
end

function Feature:SetHolderSize(w, h)
    if not self.holder then return end
    w, h = math.max(1, w), math.max(1, h)
    if self.holderW ~= w or self.holderH ~= h then
        self.holderW, self.holderH = w, h
        GUI:SetMoverSize(self.mover.key, w, h)
    end
end

function Feature:Refresh()
    FV:SyncFeature(self)
end

function Feature:Start() end
function Feature:Stop() end
function Feature:Apply() end

function FV:RegisterFeature(def)
    assert(type(def) == "table" and def.key, "RegisterFeature needs a key")
    assert(not self.byKey[def.key], "Forever feature already registered: " .. tostring(def.key))
    setmetatable(def, Feature)
    def.label = def.label or def.key
    def.order = def.order or (#self.features + 1) * 10
    DEFAULTS[def.key] = def.defaults or { enabled = false }
    self.byKey[def.key] = def
    self.features[#self.features + 1] = def
    table.sort(self.features, function(a, b) return a.order < b.order end)
    -- Edit Mode "Elements" list: a feature with an element can be switched
    -- on / off there (also while it is off)
    if def.mover and GUI.RegisterOptionalMover then
        GUI:RegisterOptionalMover({
            key = def.mover.key, label = def.mover.label or def.label, category = "Forever",
            desc = def.desc, page = "forever", tab = def.key,
            isEnabled = function()
                return GUI.db and def:DB().enabled and def:UsesMover() and true or false
            end,
            setEnabled = function(on)
                def:DB().enabled = on and true or false
                if on and def.OnMoverSwitchedOn then def:OnMoverSwitchedOn() end
                def:Refresh()
            end,
            isAvailable = function()
                if not FV:IsEnabled() then return false, "Module Forever is off" end
                return def:IsAvailable()
            end,
        })
    end
    return def
end

function FV:GetFeature(key) return self.byKey[key] end

local function Protected(fn, x)
    local ok, err = pcall(fn, x)
    if not ok then geterrorhandler()(err) end
end

-- start / stop / apply one feature so it matches module + own toggle
function FV:SyncFeature(x)
    if not GUI.db then return end
    if x:Wanted() then
        if x.mover then
            if x:UsesMover() then
                x:Holder()
                GUI:SetMoverEnabled(x.mover.key, true)
            elseif x.holder then
                GUI:SetMoverEnabled(x.mover.key, false)
            end
        end
        if not x.running then
            x.running = true
            Protected(x.Start, x)
        end
        Protected(x.Apply, x)
    else
        if x.running then
            x.running = false
            Protected(x.Stop, x)
        end
        GUI:UnregisterAllEvents(x)
        GUI:UnregisterAllUnitEvents(x)
        if x.holder then GUI:SetMoverEnabled(x.mover.key, false) end
    end
end

function FV:Refresh()
    if not GUI.db then return end
    for _, x in ipairs(self.features) do self:SyncFeature(x) end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
function FV:OnEnable()
    self:Refresh()
end

function FV:OnDisable()
    for _, x in ipairs(self.features) do self:SyncFeature(x) end
end

function FV:OnProfileChanged()
    self:Refresh()
end

local function RefreshIfOn()
    if FV:IsEnabled() then FV:Refresh() end
end

GUI:On("UNLOCK_CHANGED", FV, RefreshIfOn)
GUI:On("EDITMODE_FILTER_CHANGED", FV, RefreshIfOn)
GUI:On("THEME_CHANGED", FV, RefreshIfOn)
GUI:On("PIXEL_SCALE_CHANGED", FV, RefreshIfOn)
GUI:On("PROFILE_SECTION_RESET", FV, function(_, _, key)
    if key == "forever" then RefreshIfOn() end
end)
