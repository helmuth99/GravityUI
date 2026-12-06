-------------------------------------------------------------------------------
-- GravityUI v2 - Frame Mover (core)
-- Move Blizzard windows by dragging their title bar.
--
--   Left-drag the title bar   move the window
--   Ctrl + Right-click        reset the window (position and scale)
--   Ctrl + mouse wheel        scale the window (optional)
--
-- Files of this module:
--   FrameMover.lua  module, settings, position store (this file)
--   Windows.lua     data table of supported windows (name -> owner addon,
--                   title region, flags)
--   Engine.lua      hooks, drag handles, placement, combat queue
--   Options.lua     options page (General | Windows)
--
-- Storage: per profile (like every other position in GravityUI), so a
-- profile carries its window layout along when it is copied or exported.
-- "Remember positions" off keeps placements for the session only.
--
-- Taint rules (Midnight 12.x, see Engine.lua for the details):
--   * nothing is written onto Blizzard frames or tables; per-frame state
--     lives in weak tables of ours
--   * hooksecurefunc / HookScript only, no SetScript on Blizzard frames
--   * no SetAttribute on UIPanelWindows data, UIPanelWindows is never
--     changed: Blizzard places a panel, we put ours back afterwards
--   * out of combat windows are placed through the restricted (secure)
--     environment, so their anchors are never written by addon code
--   * protected windows are never touched in combat (queued instead)
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local FM = GUI:NewModule("FrameMover", {
    label = "Frame Mover",
    desc  = "Move Blizzard windows by dragging their title bar.",
    key   = "framemover",
    order = 59,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        remember   = true,     -- keep positions across sessions (off = until reload)
        clamp      = true,     -- keep dragged windows fully on screen
        scaling    = true,     -- Ctrl + mouse wheel on the title bar scales the window
        autoDetect = true,     -- other Blizzard panels become movable as they open
        hint       = false,    -- tooltip on the title bars
        windows    = {},       -- [frameName] = false  (window switched off)
        positions  = {},       -- [frameName] = { point, relPoint, x, y }
        scales     = {},       -- [frameName] = scale
        detected   = {},       -- [frameName] = label  (auto-detected windows)
    },
})

local function DB()
    return GUI.db.profile.framemover
end
FM.DB = DB

-- session store (used while "Remember positions" is off)
FM.session = { positions = {}, scales = {} }

-------------------------------------------------------------------------------
-- Position store
-------------------------------------------------------------------------------
function FM:Store()
    local db = DB()
    if db.remember then return db end
    return self.session
end

function FM:GetPos(name)
    local p = self:Store().positions[name]
    if type(p) == "table" and type(p.point) == "string" and tonumber(p.x) and tonumber(p.y) then
        return p
    end
    return nil
end

function FM:SetPos(name, point, relPoint, x, y)
    self:Store().positions[name] = {
        point = point, relPoint = relPoint or point,
        x = U.Round(x, 2), y = U.Round(y, 2),
    }
end

function FM:GetScale(name)
    local s = tonumber(self:Store().scales[name])
    if s and s > 0 then return s end
    return nil
end

function FM:SetScale(name, scale)
    self:Store().scales[name] = scale and U.Round(scale, 2) or nil
end

function FM:ClearWindow(name)
    local store = self:Store()
    store.positions[name] = nil
    store.scales[name] = nil
end

function FM:HasData(name)
    return self:GetPos(name) ~= nil or self:GetScale(name) ~= nil
end

-- "Remember positions" switch: the current placements move along, so a
-- window does not jump when the setting changes.
function FM:SetRemember(on)
    local db = DB()
    on = on and true or false
    if db.remember == on then return end
    local from = db.remember and db or self.session
    local to = on and db or self.session
    for k in pairs(to.positions) do to.positions[k] = nil end
    for k in pairs(to.scales) do to.scales[k] = nil end
    for k, v in pairs(from.positions) do to.positions[k] = v end
    for k, v in pairs(from.scales) do to.scales[k] = v end
    if not on then
        for k in pairs(db.positions) do db.positions[k] = nil end
        for k in pairs(db.scales) do db.scales[k] = nil end
    end
    db.remember = on
end

-------------------------------------------------------------------------------
-- Per-window switch
-------------------------------------------------------------------------------
function FM:IsWindowEnabled(name)
    return DB().windows[name] ~= false
end

function FM:SetWindowEnabled(name, on)
    if on then DB().windows[name] = nil else DB().windows[name] = false end
    if self.OnWindowToggled then self:OnWindowToggled(name, on and true or false) end
end

-------------------------------------------------------------------------------
-- Lifecycle (the engine does the work)
-------------------------------------------------------------------------------
function FM:OnEnable()
    if self.EngineEnable then self:EngineEnable() end
end

function FM:OnDisable()
    if self.EngineDisable then self:EngineDisable() end
end

function FM:OnProfileChanged()
    if self.EngineProfileChanged then self:EngineProfileChanged() end
end

-- settings changed from the options: re-apply live
function FM:Changed()
    if self:IsEnabled() and self.EngineRefresh then self:EngineRefresh() end
    GUI:NotifySettingsChanged()
end
