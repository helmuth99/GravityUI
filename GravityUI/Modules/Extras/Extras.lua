-------------------------------------------------------------------------------
-- GravityUI - Extras
-- A home for small standalone features that do not justify a module of
-- their own. The module has the usual power button; inside, every extra is
-- one tab of the options page, has its own "Enable" switch and (when it
-- draws something) its own Edit Mode element (group "Extras").
--
-- Extras register themselves (new extra = one file + its Modules.xml line):
--   local X = EX:RegisterExtra({
--       key = "liquidLuster", label = "Liquid Luster", order = 10,
--       desc = "...",                                   -- page tab note
--       defaults = { enabled = false, ... },            -> profile.extras.liquidLuster
--       mover = { key = "EX_LiquidLuster", label = "Liquid Luster Bar", w = 260, h = 20,
--                 default = { "CENTER", "CENTER", 0, -200 } },   -- optional
--       retailOnly = true,                              -- optional, see GUI:ClientSupports
--       ownOptionalMover = true,                        -- optional: no generic Edit Mode list entry
--   })
--   function X:Start() end      -- switched on (module + own toggle): events, frames
--   function X:Stop() end       -- switched off: events off, frames hidden
--   function X:Apply() end      -- settings / theme / Edit Mode changed (while on)
--   function X:Sections(L, O, edit) end   -- option sections (page tab + Edit Mode)
-- The module owns the lifecycle (EX:SyncExtra); X:Refresh() applies a
-- setting live from the options or the Edit Mode panel.
-- Content frames are children of the Edit Mode holder, so the Edit Mode
-- filter (holder alpha) hides them together with the element.
-------------------------------------------------------------------------------
local _, GUI = ...

local pcall, ipairs = pcall, ipairs

local DEFAULTS = {}

local EX = GUI:NewModule("Extras", {
    label = "Extras",
    desc  = "Small standalone extras (Liquid Luster bar, Quick Salvage, Flight Timer, Secondary Stats, Waypoint Arrow, ...), each with its own switch.",
    key   = "extras",
    order = 90,
    enabledByDefault = true,
    liveToggle = true,
    defaults = DEFAULTS,
})

EX.extras = {}
EX.byKey = {}

function EX:DB() return GUI.db.profile.extras end

-------------------------------------------------------------------------------
-- Extra registry
-------------------------------------------------------------------------------
local Extra = {}
Extra.__index = Extra

function Extra:DB() return GUI.db.profile.extras[self.key] end

-- false when the running client lacks the content (WoW Forever)
function Extra:IsSupported()
    return GUI:ClientSupports(self)
end

function Extra:Wanted()
    if not self:IsSupported() then return false end
    return EX:IsEnabled() and GUI.db and self:DB().enabled and true or false
end

-- Edit Mode shows samples (unless the element is filtered out)
function Extra:InEditMode()
    if not self.mover then return false end
    return GUI:IsUnlocked() and not GUI:IsMoverFiltered(self.mover.key)
end

-- Edit Mode holder (created on first use: a disabled extra creates nothing)
function Extra:Holder()
    if not self.mover then return nil end
    if not self.holder then
        local m = self.mover
        self.holder = GUI:CreateMover(m.key, m.label, m.w, m.h, m.default)
        GUI:SetMoverEnabled(m.key, false)
        if EX.EditTabs then GUI:SetMoverSettings(m.key, EX:EditTabs(self)) end
    end
    return self.holder
end

function Extra:SetHolderSize(w, h)
    if not self.holder then return end
    w, h = math.max(1, w), math.max(1, h)
    if self.holderW ~= w or self.holderH ~= h then
        self.holderW, self.holderH = w, h
        GUI:SetMoverSize(self.mover.key, w, h)
    end
end

function Extra:Refresh()
    EX:SyncExtra(self)
end

function Extra:Start() end
function Extra:Stop() end
function Extra:Apply() end

function EX:RegisterExtra(def)
    assert(type(def) == "table" and def.key, "RegisterExtra needs a key")
    assert(not self.byKey[def.key], "Extra already registered: " .. tostring(def.key))
    setmetatable(def, Extra)
    def.label = def.label or def.key
    def.order = def.order or (#self.extras + 1) * 10
    DEFAULTS[def.key] = def.defaults or { enabled = false }
    self.byKey[def.key] = def
    self.extras[#self.extras + 1] = def
    table.sort(self.extras, function(a, b) return a.order < b.order end)
    -- Edit Mode "Elements" list: an extra with an element can be switched on /
    -- off there (also while it is off); not listed where the client lacks it.
    -- ownOptionalMover = true: the extra registers its own entry (Flight Timer).
    if def.mover and not def.ownOptionalMover and GUI.RegisterOptionalMover and def:IsSupported() then
        GUI:RegisterOptionalMover({
            key = def.mover.key, label = def.mover.label or def.label, category = "Extras",
            desc = def.desc, page = "extras", tab = def.key,
            isEnabled = function() return GUI.db and def:DB().enabled and true or false end,
            setEnabled = function(on)
                def:DB().enabled = on and true or false
                def:Refresh()
            end,
            isAvailable = function()
                if not EX:IsEnabled() then return false, "Module Extras is off" end
                return true
            end,
        })
    end
    return def
end

function EX:GetExtra(key) return self.byKey[key] end

-- start / stop / apply one extra so it matches module + own toggle
function EX:SyncExtra(x)
    if not GUI.db then return end
    if x:Wanted() then
        x:Holder()
        if x.mover then GUI:SetMoverEnabled(x.mover.key, true) end
        if not x.running then
            x.running = true
            local ok, err = pcall(x.Start, x)
            if not ok then geterrorhandler()(err) end
        end
        local ok, err = pcall(x.Apply, x)
        if not ok then geterrorhandler()(err) end
    else
        if x.running then
            x.running = false
            local ok, err = pcall(x.Stop, x)
            if not ok then geterrorhandler()(err) end
        end
        GUI:UnregisterAllEvents(x)
        if x.holder then GUI:SetMoverEnabled(x.mover.key, false) end
    end
end

function EX:Refresh()
    if not GUI.db then return end
    for _, x in ipairs(self.extras) do self:SyncExtra(x) end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
function EX:OnEnable()
    self:Refresh()
end

function EX:OnDisable()
    for _, x in ipairs(self.extras) do self:SyncExtra(x) end
end

function EX:OnProfileChanged()
    self:Refresh()
end

local function RefreshIfOn()
    if EX:IsEnabled() then EX:Refresh() end
end

GUI:On("UNLOCK_CHANGED", EX, RefreshIfOn)
GUI:On("EDITMODE_FILTER_CHANGED", EX, RefreshIfOn)
GUI:On("THEME_CHANGED", EX, RefreshIfOn)
GUI:On("PIXEL_SCALE_CHANGED", EX, RefreshIfOn)
GUI:On("PROFILE_SECTION_RESET", EX, function(_, _, key)
    if key == "extras" then RefreshIfOn() end
end)
