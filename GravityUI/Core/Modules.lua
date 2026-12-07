-------------------------------------------------------------------------------
-- GravityUI - Module system
--
--   local M = GUI:NewModule("UnitFrames", {
--       label    = "Unit Frames",
--       desc     = "Player, Target, Target of Target and Focus frames",
--       order    = 10,
--       defaults = { ... },          -- stored in profile[key]
--       key      = "unitframes",     -- optional, defaults to lower-case name
--       enabledByDefault = true,
--       liveToggle = false,          -- true = Enable/Disable without /reload
--       clients = { retail = true, forever = false },  -- optional (or retailOnly = true)
--       foreverBeta = true,          -- off on WoW Forever, but the player may opt in (experimental)
--   })
--   function M:OnInitialize() end   -- once, after DB is ready (supported clients only)
--   function M:OnEnable() end       -- when enabled (login or live toggle)
--   function M:OnDisable() end      -- live toggle only
--   function M:OnProfileChanged() end
--
-- A disabled module must not create frames or register events.
-- A module the running client does not support (info.clients / retailOnly,
-- see GUI:ClientSupports) stays off: its profile value is kept untouched, so
-- the same profile works on Retail and WoW Forever.
-------------------------------------------------------------------------------
local _, GUI = ...

GUI.modules = {}
local ordered = {}

local Module = {}
Module.__index = Module

function Module:IsEnabled()
    return self.enabled == true
end

function Module:IsSupported()
    if GUI:ClientSupports(self.info) then return true end
    return self:ForeverBetaOn()
end

-- WoW Forever: a Retail-only module with an experimental Forever path the
-- player switched on (account-wide, global.foreverBeta[name]; needs a reload)
function Module:HasForeverBeta()
    return GUI.isForever and self.info.foreverBeta == true
end

function Module:ForeverBetaOn()
    if not self:HasForeverBeta() then return false end
    local g = GUI.db and GUI.db.global
    return g and type(g.foreverBeta) == "table" and g.foreverBeta[self.name] == true or false
end

function GUI:SetForeverBeta(name, on)
    local m = self.modules[name]
    if not (m and m:HasForeverBeta() and self.db) then return end
    local g = self.db.global
    g.foreverBeta = type(g.foreverBeta) == "table" and g.foreverBeta or {}
    g.foreverBeta[name] = on and true or nil
    self:RequestReload()
end

function Module:IsEnabledInProfile()
    if not self:IsSupported() then return false end
    local v = GUI.db.profile.modules[self.name]
    if v == nil then return self.info.enabledByDefault ~= false end
    return v
end

function Module:Enable()
    if self.enabled or not self:IsSupported() then return end
    self.enabled = true
    if self.OnEnable then
        local ok, err = pcall(self.OnEnable, self)
        if not ok then geterrorhandler()(err) end
    end
    GUI:Fire("MODULE_ENABLED", self.name)
end

function Module:Disable()
    if not self.enabled then return end
    self.enabled = false
    GUI:UnregisterAllEvents(self)
    GUI:UnregisterAllUnitEvents(self)
    if self.OnDisable then
        local ok, err = pcall(self.OnDisable, self)
        if not ok then geterrorhandler()(err) end
    end
    GUI:Fire("MODULE_DISABLED", self.name)
end

-- Convenience: module-scoped event helpers
function Module:RegisterEvent(event, handler) GUI:RegisterEvent(event, self, handler) end
function Module:UnregisterEvent(event) GUI:UnregisterEvent(event, self) end
function Module:RegisterUnitEvent(event, handler, u1, u2) GUI:RegisterUnitEvent(event, self, handler, u1, u2) end
function Module:Print(...) GUI:Print("|cFF808080[" .. self.info.label .. "]|r", ...) end

function GUI:NewModule(name, info)
    assert(not self.modules[name], "Module already exists: " .. name)
    info = info or {}
    info.label = info.label or name
    info.order = info.order or 100
    local m = setmetatable({ name = name, info = info, key = info.key or name:lower(), enabled = false }, Module)
    if info.defaults then
        self:RegisterDefaults(m.key, info.defaults)
    end
    self.modules[name] = m
    ordered[#ordered + 1] = m
    return m
end

function GUI:GetModule(name)
    return self.modules[name]
end

-- false when the running client does not support the module (WoW Forever)
function GUI:IsModuleSupported(name)
    local m = self.modules[name]
    return m == nil or m:IsSupported()
end

function GUI:IterateModules()
    table.sort(ordered, function(a, b)
        if a.info.order ~= b.info.order then return a.info.order < b.info.order end
        return a.name < b.name
    end)
    return ipairs(ordered)
end

-------------------------------------------------------------------------------
-- Lifecycle (called from Boot)
-------------------------------------------------------------------------------
-- startup cost per module (ms), shown by "/gui perf startup":
--   GUI.bootTimes = { { name, phase, ms }, ... }
GUI.bootTimes = {}
local function BootTime(name, phase, t0)
    local list = GUI.bootTimes
    list[#list + 1] = { name, phase, debugprofilestop() - t0 }
end
GUI.BootTime = BootTime

function GUI:InitializeModules()
    for _, m in self:IterateModules() do
        m.db = self.db.profile[m.key]
        if m.OnInitialize and m:IsSupported() then
            local t0 = debugprofilestop()
            local ok, err = pcall(m.OnInitialize, m)
            BootTime(m.name, "init", t0)
            if not ok then geterrorhandler()(err) end
        end
    end
end

function GUI:EnableModules()
    for _, m in self:IterateModules() do
        if m:IsEnabledInProfile() then
            local t0 = debugprofilestop()
            m:Enable()
            BootTime(m.name, "enable", t0)
        end
    end
end

-- Toggle from the options. Returns true when a reload is required.
function GUI:SetModuleEnabled(name, enabled)
    local m = self.modules[name]
    if not m then return false end
    if not m:IsSupported() then return false end
    self.db.profile.modules[name] = enabled and true or false
    if m.info.liveToggle then
        if enabled then m:Enable() else m:Disable() end
        return false
    end
    if enabled ~= m:IsEnabled() then
        self:RequestReload()
        return true
    end
    return false
end

GUI:On("PROFILE_CHANGED", GUI.modules, function()
    local needReload = false
    for _, m in GUI:IterateModules() do
        m.db = GUI.db.profile[m.key]
        local want = m:IsEnabledInProfile()
        if want ~= m:IsEnabled() then
            if m.info.liveToggle then
                if want then m:Enable() else m:Disable() end
            else
                needReload = true
            end
        elseif m:IsEnabled() and m.OnProfileChanged then
            local ok, err = pcall(m.OnProfileChanged, m)
            if not ok then geterrorhandler()(err) end
        end
    end
    if needReload then GUI:RequestReload() end
end)

-------------------------------------------------------------------------------
-- Reload prompt
-------------------------------------------------------------------------------
StaticPopupDialogs["GRAVITYUI_RELOAD"] = {
    text = "|cFF30D1FFGravity|rUI\n\nA UI reload is required to apply this change.",
    button1 = RELOADUI or "Reload UI",
    button2 = LATER or "Later",
    OnAccept = function() ReloadUI() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

function GUI:RequestReload()
    StaticPopup_Show("GRAVITYUI_RELOAD")
end
