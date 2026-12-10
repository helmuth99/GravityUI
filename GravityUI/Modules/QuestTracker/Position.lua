-------------------------------------------------------------------------------
-- GravityUI - Quest Tracker: position, scale, clamping
--
-- "Move with GravityUI Edit Mode": the tracker follows the Quest Tracker
-- element of GravityUI's Edit Mode (snapping, anchoring, pixel nudging).
-- It is re-anchored with the plain widget methods (Edit Mode overrides
-- SetPoint / ClearAllPoints in Lua), out of combat, one frame after Blizzard
-- placed it, relative to UIParent (no addon frame in Blizzard's anchor chain,
-- so a layout saved by Blizzard's Edit Mode never references our frames).
--
-- While the tracker sits in Blizzard's right column (its default position)
-- the right-column manager re-places it on every tracker update, so it is
-- left alone; "Detach from the right column" writes a custom position into
-- the active (non-preset) Blizzard Edit Mode layout once - the documented
-- C_EditMode API - and asks for a reload.
--
-- The height stays Blizzard's (Edit Mode > Objective Tracker > Height): a
-- size change from addon code would run the tracker's OnSizeChanged ->
-- MarkDirty under addon taint. Only the anchor and the scale are touched.
-------------------------------------------------------------------------------
local _, GUI = ...
local QT = GUI:GetModule("QuestTracker")
local U = GUI.Utils

local DB = QT.DB
local POINT = "TOPRIGHT"

local function Frame() return QT.Frame() end

-- in Blizzard's right column (managed, re-placed on every tracker update)?
function QT:IsManaged()
    local otf = Frame()
    if not otf or not otf.IsInDefaultPosition then return false end
    local ok, res = pcall(otf.IsInDefaultPosition, otf)
    return ok and res and true or false
end

function QT:MoveEnabled()
    return self:IsEnabled() and DB().move and Frame() ~= nil and not self:IsManaged()
end

-- a frame's corner in screen pixels
local function Corner(frame, point)
    local l, b, w, h = frame:GetRect()
    l, b, w, h = QT.Num(l), QT.Num(b), QT.Num(w), QT.Num(h)
    if not (l and b and w and h) then return nil end
    local s = frame:GetEffectiveScale()
    local x = point:find("LEFT") and l or (point:find("RIGHT") and (l + w)) or (l + w / 2)
    local y = point:find("TOP") and (b + h) or (point:find("BOTTOM") and b) or (b + h / 2)
    return x * s, y * s
end

-- reserved slot of the faded main header (content starts below it)
local function HeaderGap(otf)
    if not (QT.MainHeaderHidden and QT:MainHeaderHidden()) then return 0 end
    return QT.Num(otf.topModulePadding) or 0
end

local function Scale() return math.max(0.5, math.min(2, DB().scale or 1)) end

-- element size in UIParent units
local function MoverSize(otf)
    local s = Scale()
    local w = (QT.Num(otf:GetWidth()) or 260) * s
    local h = math.max(60, (QT.Num(otf:GetHeight()) or 600) - HeaderGap(otf)) * s
    return math.max(30, U.Round(w)), math.max(30, U.Round(h))
end

-------------------------------------------------------------------------------
-- Scale + clamping (plain methods, out of combat)
-------------------------------------------------------------------------------
local scaled, clampOrig = false, nil

function QT:ApplyScale()
    local otf = Frame()
    if not otf then return end
    local want = self:IsEnabled() and Scale() or 1
    if want == 1 and not scaled then return end
    GUI:RunOOC(function()
        local f = Frame()
        if not f then return end
        local s = QT:IsEnabled() and Scale() or 1
        QT.Base().SetScale(f, s)
        scaled = (s ~= 1)
    end, "qt:scale")
end

function QT:ApplyClamp()
    local otf = Frame()
    if not (otf and otf.SetClampedToScreen) then return end
    if clampOrig == nil then clampOrig = otf:IsClampedToScreen() and true or false end
    local want = clampOrig
    if self:IsEnabled() then want = DB().clamp and true or false end
    if (otf:IsClampedToScreen() and true or false) ~= want then otf:SetClampedToScreen(want) end
end

-------------------------------------------------------------------------------
-- Position + height
-------------------------------------------------------------------------------
local moveGuard = false
local anchoredByUs = false   -- the tracker sits on our coordinates (not Blizzard's)

function QT:ApplyPosition()
    if not self:MoveEnabled() then return end
    local holder = GUI:GetMover(self.MOVER)
    if not holder then return end
    GUI:RunOOC(function()
        local f = Frame()
        if not (f and QT:MoveEnabled()) then return end
        local hx, hy = Corner(holder, POINT)
        local s = QT.Num(f:GetEffectiveScale())
        if not (hx and s and s > 0) then return end
        local B = QT.Base()
        moveGuard = true
        B.ClearAllPoints(f)
        B.SetPoint(f, POINT, UIParent, "BOTTOMLEFT", hx / s, hy / s + HeaderGap(f))
        moveGuard = false
        anchoredByUs = true
    end, "qt:pos")
end

-- first time: put the element where the tracker is now, so nothing jumps
local function CaptureIntoMover()
    if GUI.db.profile.movers[QT.MOVER] then return end
    local otf = Frame()
    local fx, fy = Corner(otf, POINT)
    local ux, uy = Corner(UIParent, POINT)
    if not (fx and ux) then return end
    local us = UIParent:GetEffectiveScale()
    local gap = HeaderGap(otf) * otf:GetEffectiveScale()
    GUI:SetMoverPosition(QT.MOVER, {
        point = POINT, relPoint = POINT, rel = "UIParent",
        x = (fx - ux) / us, y = (fy - uy - gap) / us, auto = false,
    })
end

function QT:SetupMover()
    self:ApplyScale()
    local otf = Frame()
    if not otf then return end
    local on = self:MoveEnabled()
    -- profile change / section reset to move = off: back to Blizzard's spot
    if not on and anchoredByUs then self:RestoreBlizzardPosition() end
    if not GUI:GetMover(self.MOVER) then
        if not on then return end          -- created on first use only
        local w, h = MoverSize(otf)
        GUI:CreateMover(self.MOVER, "Quest Tracker", w, h, { POINT, POINT, -90, -260 })
        local O = QT.Options
        if O and O.EditTabs then GUI:SetMoverSettings(self.MOVER, O.EditTabs()) end
    end
    GUI:SetMoverEnabled(self.MOVER, on)
    if on then
        -- Blizzard tracker positioned by coordinates (not anchored to the holder):
        -- register it so the Edit Mode "Show" filter fades it out with the element
        if GUI.SetMoverContent then GUI:SetMoverContent(self.MOVER, otf) end
        GUI:SetMoverSize(self.MOVER, MoverSize(otf))
        CaptureIntoMover()
        self:ApplyPosition()
    end
end

-- back to the position of Blizzard's Edit Mode layout
function QT:RestoreBlizzardPosition()
    local otf = Frame()
    if not otf then return end
    if self:IsManaged() then anchoredByUs = false return end
    GUI:RunOOC(function()
        local f = Frame()
        local info = f and f.systemInfo
        local a = type(info) == "table" and info.anchorInfo
        local rel = a and (type(a.relativeTo) == "string" and _G[a.relativeTo] or a.relativeTo)
        local B = QT.Base()
        local ok = a and a.point and rel and pcall(function()
            local s = f:GetScale() or 1
            moveGuard = true
            B.ClearAllPoints(f)
            B.SetPoint(f, a.point, rel, a.relativePoint or a.point, (a.offsetX or 0) / s, (a.offsetY or 0) / s)
            moveGuard = false
        end)
        moveGuard = false
        if ok then anchoredByUs = false end
        if not ok then
            GUI:Print("Reload the UI to return the quest tracker to its Blizzard Edit Mode position.")
        end
    end, "qt:pos")
end

function QT:SetMoveEnabled(enabled)
    DB().move = enabled and true or false
    self:SetupMover()   -- restores Blizzard's position when turned off
end

function QT:DisablePosition()
    if GUI:GetMover(self.MOVER) then GUI:SetMoverEnabled(self.MOVER, false) end
    if anchoredByUs then self:RestoreBlizzardPosition() end
    self:ApplyScale()
    self:ApplyClamp()
end

-------------------------------------------------------------------------------
-- Detach from Blizzard's right column: custom position in the active layout
-------------------------------------------------------------------------------
local function ActiveLayout()
    if not (C_EditMode and C_EditMode.GetLayouts and Enum and Enum.EditModeSystem) then return nil, "noapi" end
    local info = C_EditMode.GetLayouts()
    if type(info) ~= "table" or type(info.layouts) ~= "table" then return nil, "noapi" end
    local presets = {}
    local PM = _G.EditModePresetLayoutManager
    if PM and PM.GetCopyOfPresetLayouts then presets = PM:GetCopyOfPresetLayouts() or {} end
    local active = tonumber(info.activeLayout) or 0
    if active <= #presets then return nil, "preset" end
    local merged = {}
    for _, l in ipairs(presets) do merged[#merged + 1] = l end
    for _, l in ipairs(info.layouts) do merged[#merged + 1] = l end
    info.layouts = merged
    local layout = merged[active]
    if type(layout) ~= "table" or type(layout.systems) ~= "table" then return nil, "noapi" end
    return info, layout
end

function QT:DetachFromRightColumn()
    if InCombatLockdown() then
        GUI:Print("Not in combat.")
        return false
    end
    local otf = Frame()
    if not otf then return false end
    if not self:IsManaged() then
        GUI:Print("The quest tracker is already placed freely.")
        return true
    end
    if EditModeManagerFrame and EditModeManagerFrame:IsShown() then
        GUI:Print("Close Blizzard's Edit Mode first.")
        return false
    end
    local info, layout = ActiveLayout()
    if not info then
        if layout == "preset" then
            GUI:Print("Your Blizzard Edit Mode layout is a preset (Modern / Classic). Copy it in Blizzard's Edit Mode "
                .. "(Esc > Edit Mode > layout dropdown > Copy), or drag the Objective Tracker there once and save.")
        else
            GUI:Print("Blizzard's Edit Mode layouts are not available right now.")
        end
        return false
    end
    local sys
    for _, s in ipairs(layout.systems) do
        if s.system == Enum.EditModeSystem.ObjectiveTracker then sys = s break end
    end
    local fx, fy = Corner(otf, "TOPRIGHT")
    local ux, uy = Corner(UIParent, "TOPRIGHT")
    if not (sys and fx and ux) then
        GUI:Print("The quest tracker could not be found in the active Blizzard Edit Mode layout.")
        return false
    end
    -- UIParent units: Blizzard applies them as offset / frame scale
    local us = UIParent:GetEffectiveScale()
    sys.isInDefaultPosition = false
    sys.anchorInfo = {
        point = "TOPRIGHT", relativeTo = "UIParent", relativePoint = "TOPRIGHT",
        offsetX = U.Round((fx - ux) / us, 1), offsetY = U.Round((fy - uy) / us, 1),
    }
    sys.anchorInfo2 = nil
    local ok = pcall(C_EditMode.SaveLayouts, info)
    if not ok then
        GUI:Print("Blizzard's Edit Mode layout could not be saved.")
        return false
    end
    GUI:Print("The quest tracker now has a custom position in your Blizzard Edit Mode layout. Reload to finish.")
    GUI:RequestReload()
    return true
end

-------------------------------------------------------------------------------
-- Hooks (installed once from QT:HookTracker)
-------------------------------------------------------------------------------
local queued = false
local function QueueReposition()
    if moveGuard or queued or not QT:MoveEnabled() then return end
    queued = true
    -- one frame later: never re-anchor inside Blizzard's own layout pass
    C_Timer.After(0, function()
        queued = false
        QT:ApplyPosition()
    end)
end

function QT:HookPosition(otf)
    local H = self.HookOnce
    H(otf, "ApplySystemAnchor", QueueReposition)
    H(otf, "SetPoint", QueueReposition)
    -- Blizzard's Edit Mode height setting: the element follows the size
    otf:HookScript("OnSizeChanged", function()
        if QT:MoveEnabled() then GUI:SetMoverSize(QT.MOVER, MoverSize(otf)) end
    end)
    local em = _G.EditModeManagerFrame
    if em then
        hooksecurefunc(em, "Hide", function()
            C_Timer.After(0.1, QueueReposition)
        end)
    end
end

GUI:On("MOVER_MOVED", QT, function(_, _, key)
    if key == QT.MOVER then QueueReposition() end
end)

-- Edit Mode "Elements" list: "Move with GravityUI Edit Mode" can be switched there
if GUI.RegisterOptionalMover then
    GUI:RegisterOptionalMover({
        position = true, key = QT.MOVER, label = "Quest Tracker", page = "questtracker",
        desc = "The objective tracker follows the Quest Tracker element instead of Blizzard's Edit Mode (Quest Tracker > Move with GravityUI Edit Mode).",
        isEnabled = function() return DB().move and true or false end,
        setEnabled = function(on) QT:SetMoveEnabled(on) end,
        isAvailable = function()
            if not QT:IsEnabled() then return false, "Module Quest Tracker is off" end
            if QT:IsManaged() then return false, "In Blizzard's right column (see options)" end
            return true
        end,
    })
end
