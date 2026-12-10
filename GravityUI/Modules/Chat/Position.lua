-------------------------------------------------------------------------------
-- GravityUI - Chat: position + size of the main chat window
--
-- ChatFrame1 is a Blizzard Edit Mode system: by default Blizzard's Edit Mode
-- places and sizes it (docked windows follow it). "Move with GravityUI Edit
-- Mode" makes it follow the Chat element of GravityUI's Edit Mode instead:
--   * re-anchored with the plain widget methods (Edit Mode overrides
--     SetPoint / ClearAllPoints in Lua), out of combat, one frame after
--     Blizzard placed it, relative to UIParent (no addon frame in
--     Blizzard's anchor chain)
--   * an own size is set as a second anchor corner, never with SetSize
--     (a size change from addon code would run Blizzard's dock resize
--     under addon taint); width / height 0 keep Blizzard's Edit Mode size
-- Turning it off returns the window to its Blizzard Edit Mode position.
-------------------------------------------------------------------------------
local _, GUI = ...
local CH = GUI:GetModule("Chat")
if not CH then return end

local U = GUI.Utils
local DB = CH.DB
local POINT = "BOTTOMLEFT"

local function Frame() return CH.Main() end

function CH:MoveEnabled()
    return self:IsEnabled() and DB().move and Frame() ~= nil
end

-- a frame's corner in screen pixels
local function Corner(frame, point)
    local l, b, w, h = frame:GetRect()
    l, b, w, h = CH.Num(l), CH.Num(b), CH.Num(w), CH.Num(h)
    if not (l and b and w and h) then return nil end
    local s = frame:GetEffectiveScale()
    local x = point:find("LEFT") and l or (point:find("RIGHT") and (l + w)) or (l + w / 2)
    local y = point:find("TOP") and (b + h) or (point:find("BOTTOM") and b) or (b + h / 2)
    return x * s, y * s
end

-- wanted size in UI units (0 = the size Blizzard gave the window)
function CH:ChatSize()
    local cf = Frame()
    local d = DB()
    local w, h = d.width or 0, d.height or 0
    if cf then
        if w <= 0 then w = CH.Num(cf:GetWidth()) or 430 end
        if h <= 0 then h = CH.Num(cf:GetHeight()) or 120 end
    end
    return math.max(100, U.Round(w)), math.max(40, U.Round(h))
end

-------------------------------------------------------------------------------
-- Position
-------------------------------------------------------------------------------
local moveGuard = false
local sized = false
local posApplied = false     -- ChatFrame1 currently sits at the GravityUI position

function CH:ApplyPosition()
    if not self:MoveEnabled() then return end
    local holder = GUI:GetMover(self.MOVER)
    if not holder then return end
    GUI:RunOOC(function()
        local f = Frame()
        if not (f and CH:MoveEnabled()) then return end
        local hx, hy = Corner(holder, POINT)
        local s = CH.Num(f:GetEffectiveScale())
        if not (hx and s and s > 0) then return end
        local d = DB()
        local B = CH.Base()
        local x, y = hx / s, hy / s
        moveGuard = true
        B.ClearAllPoints(f)
        B.SetPoint(f, POINT, UIParent, "BOTTOMLEFT", x, y)
        posApplied = true
        if (d.width or 0) > 0 or (d.height or 0) > 0 then
            local w, h = CH:ChatSize()
            B.SetPoint(f, "TOPRIGHT", UIParent, "BOTTOMLEFT", x + w, y + h)
            sized = true
        else
            sized = false
        end
        moveGuard = false
    end, "chat:pos")
end

-- first time: put the element where the window is now, so nothing jumps
local function CaptureIntoMover()
    if GUI.db.profile.movers[CH.MOVER] then return end
    local cf = Frame()
    local fx, fy = Corner(cf, POINT)
    local ux, uy = Corner(UIParent, POINT)
    if not (fx and ux) then return end
    local us = UIParent:GetEffectiveScale()
    GUI:SetMoverPosition(CH.MOVER, {
        point = POINT, relPoint = POINT, rel = "UIParent",
        x = (fx - ux) / us, y = (fy - uy) / us, auto = false,
    })
end

function CH:SetupMover()
    local cf = Frame()
    if not cf then return end
    local on = self:MoveEnabled()
    -- turned off by a profile switch / section reset: back to Blizzard's place
    if not on and posApplied then self:RestoreBlizzardPosition() end
    if not GUI:GetMover(self.MOVER) then
        if not on then return end           -- created on first use only
        local w, h = self:ChatSize()
        GUI:CreateMover(self.MOVER, "Chat", w, h, { POINT, POINT, 32, 34 })
        local O = CH.Options
        if O and O.EditTabs then GUI:SetMoverSettings(self.MOVER, O.EditTabs()) end
        self:HookPosition()
    end
    GUI:SetMoverEnabled(self.MOVER, on)
    if on then
        GUI:SetMoverSize(self.MOVER, self:ChatSize())
        CaptureIntoMover()
        self:ApplyPosition()
    end
end

-- back to the position / size of Blizzard's Edit Mode layout
function CH:RestoreBlizzardPosition()
    local cf = Frame()
    if not cf then return end
    GUI:RunOOC(function()
        local f = Frame()
        local info = f and f.systemInfo
        local a = type(info) == "table" and info.anchorInfo
        local rel = a and (type(a.relativeTo) == "string" and _G[a.relativeTo] or a.relativeTo)
        local B = CH.Base()
        local ok = a and a.point and rel and pcall(function()
            local s = f:GetScale() or 1
            moveGuard = true
            B.ClearAllPoints(f)
            B.SetPoint(f, a.point, rel, a.relativePoint or a.point, (a.offsetX or 0) / s, (a.offsetY or 0) / s)
            moveGuard = false
        end)
        moveGuard = false
        sized = false
        posApplied = false
        if not ok then
            GUI:Print("Reload the UI to return the chat to its Blizzard Edit Mode position.")
        end
    end, "chat:pos")
end

function CH:SetMoveEnabled(enabled)
    DB().move = enabled and true or false
    self:SetupMover()
    if not enabled and not posApplied then self:RestoreBlizzardPosition() end
end

function CH:SetChatSize(w, h)
    local d = DB()
    if w then d.width = math.max(0, U.Round(w)) end
    if h then d.height = math.max(0, U.Round(h)) end
    if not self:MoveEnabled() then return end
    if (d.width or 0) <= 0 and (d.height or 0) <= 0 and sized then
        -- back to Blizzard's size: one anchor again
        self:ApplyPosition()
    end
    GUI:SetMoverSize(self.MOVER, self:ChatSize())
    self:ApplyPosition()
end

function CH:DisablePosition()
    if GUI:GetMover(self.MOVER) then GUI:SetMoverEnabled(self.MOVER, false) end
    if posApplied then self:RestoreBlizzardPosition() end
end

-------------------------------------------------------------------------------
-- Hooks (Edit Mode system methods of ChatFrame1, installed once)
-------------------------------------------------------------------------------
local queued = false
local function QueueReposition()
    if moveGuard or queued or not CH:MoveEnabled() then return end
    queued = true
    -- one frame later: never re-anchor inside Blizzard's own layout pass
    C_Timer.After(0, function()
        queued = false
        CH:ApplyPosition()
    end)
end

local hooked = false
function CH:HookPosition()
    if hooked then return end
    local cf = Frame()
    if not cf then return end
    hooked = true
    for _, method in ipairs({ "ApplySystemAnchor", "UpdateSystem" }) do
        if type(cf[method]) == "function" then hooksecurefunc(cf, method, QueueReposition) end
    end
    local em = rawget(_G, "EditModeManagerFrame")
    if em and type(em.Hide) == "function" then
        hooksecurefunc(em, "Hide", function() C_Timer.After(0.1, QueueReposition) end)
    end
end

GUI:On("MOVER_MOVED", CH, function(_, _, key)
    if key == CH.MOVER then QueueReposition() end
end)

-- Edit Mode "Elements" list: "Move with GravityUI Edit Mode" can be switched there
if GUI.RegisterOptionalMover then
    GUI:RegisterOptionalMover({
        position = true, key = CH.MOVER, label = "Chat", page = "chat",
        desc = "The main chat window follows the Chat element instead of Blizzard's Edit Mode (Chat > Move with GravityUI Edit Mode).",
        isEnabled = function() return DB().move and true or false end,
        setEnabled = function(on) CH:SetMoveEnabled(on) end,
        isAvailable = function()
            if not CH:IsEnabled() then return false, "Module Chat is off" end
            return true
        end,
    })
end
