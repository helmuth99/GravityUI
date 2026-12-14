-------------------------------------------------------------------------------
-- GravityUI - Frame Mover: engine
--
-- How a window is moved without tainting it:
--   * Drag handle: an invisible frame of ours over the window's title region
--     (TitleContainer, BorderFrame.TitleContainer, Header ... or a strip
--     along the top edge). It takes the drag; the Blizzard frame never gets a
--     script, SetMovable, EnableMouse or a field written onto it.
--   * Dragging is our own cursor tracking (OnUpdate of our driver frame); no
--     StartMoving, no SetUserPlaced.
--   * Placement out of combat runs inside the restricted environment (a
--     SecureHandler of ours, Execute): the anchor is written by secure code,
--     so the panel layout and protected trees keep reading untainted
--     anchors. When that is not possible (in combat, or a window that is not
--     parented to UIParent) unprotected windows fall back to the plain widget
--     methods (Edit Mode style overrides are never called); protected ones
--     wait for the end of combat (combat queue).
--   * Blizzard's panel layout (ShowUIPanel / UpdateUIPanelPositions) is left
--     alone: UIPanelWindows is never changed. Each Blizzard SetPoint on a
--     managed window is answered by a post-hook that puts the saved position
--     back; ShowUIPanel / UpdateUIPanelPositions / OnShow re-apply as well.
--   * Load-on-demand windows: every ADDON_LOADED scans the table again (the
--     owner name is never trusted), and a window shown through ShowUIPanel
--     is picked up right then. Unknown panels can be auto-detected.
--   * Windows parked off screen or hidden by other addons (bag addons ...),
--     fullscreen and maximized windows are left alone.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local FM = GUI:GetModule("FrameMover")

local InCombatLockdown, GetCursorPosition, GetTime = InCombatLockdown, GetCursorPosition, GetTime
local IsControlKeyDown = IsControlKeyDown
local pcall, type, pairs, ipairs, abs, min, max = pcall, type, pairs, ipairs, math.abs, math.min, math.max
local issecretvalue = issecretvalue or function() return false end

local SCALE_MIN, SCALE_MAX, SCALE_STEP = 0.5, 2.0, 0.05
local PARK_LIMIT = 4000         -- offsets beyond this = parked off screen by other code
local KEEP_VISIBLE = 48         -- px of a window that always stay on screen
local FIGHT_LIMIT = 25          -- re-applies per second before we stop fighting

local state = U.WeakTable()     -- blizzard frame -> st (all our per-window data)
local hooked = {}               -- frame name -> blizzard frame
local drag = {}                 -- the active drag
local driver, header            -- our OnUpdate driver / SecureHandler
local globalsHooked = false

local function Secret(v)
    return v ~= nil and issecretvalue(v)
end

local function DB() return FM.DB() end

-------------------------------------------------------------------------------
-- Plain widget methods (Edit Mode style Lua overrides are never called)
-------------------------------------------------------------------------------
local base
local function Base()
    if not base then
        local probe = CreateFrame("Frame")
        local idx = getmetatable(probe).__index
        local function get(k)
            if type(idx) == "table" then return idx[k] end
            return idx(probe, k)
        end
        base = { SetPoint = get("SetPoint"), ClearAllPoints = get("ClearAllPoints"), SetScale = get("SetScale") }
    end
    return base
end

-------------------------------------------------------------------------------
-- Window checks
-------------------------------------------------------------------------------
local function Active(st)
    return st and FM:IsEnabled() and FM:IsWindowEnabled(st.entry.name)
end

local function Forbidden(frame)
    if not (frame and frame.IsForbidden) then return true end
    local f = frame:IsForbidden()
    return Secret(f) or f and true or false
end

-- protected (or flagged): placed only through the restricted environment
-- WoW Forever: UI panel windows may not report IsProtected() yet when they
-- are hooked, but Blizzard later sizes them with protected calls (e.g.
-- SetWidth in UpdateSize). An insecure anchor write taints the panel
-- manager's layout reads -> ADDON_ACTION_BLOCKED. Treat them as protected.
local function ForeverPanel(frame)
    if not GUI.isForever or not UIPanelWindows then return false end
    local name = frame.GetName and frame:GetName()
    if type(name) ~= "string" or Secret(name) then return false end
    return UIPanelWindows[name] ~= nil
end

local function Secured(frame, entry)
    if entry and entry.secure then return true end
    local p = frame:IsProtected()
    if Secret(p) then return true end
    if p then return true end
    return ForeverPanel(frame)
end

local function ScreenPx()
    local ues = UIParent:GetEffectiveScale()
    return UIParent:GetWidth() * ues, UIParent:GetHeight() * ues
end

-- frame size in screen px (nil when unreadable)
local function SizePx(frame)
    local w, h, es = frame:GetWidth(), frame:GetHeight(), frame:GetEffectiveScale()
    if not (w and h and es) or Secret(w) or Secret(h) or Secret(es) then return nil end
    return w * es, h * es, es
end

-- maximized map, fullscreen panels ...: never touched
local function Skipped(frame, st)
    local e = st.entry
    if e.skip then
        local ok, res = pcall(e.skip, frame)
        if not ok or res then return true end
    end
    local w, h = SizePx(frame)
    if not w then return true end
    local sw, sh = ScreenPx()
    return w >= sw * 0.98 and h >= sh * 0.9
end

local function Restricted(frame)
    return frame.IsAnchoringRestricted and frame:IsAnchoringRestricted() and true or false
end

-------------------------------------------------------------------------------
-- Geometry
-------------------------------------------------------------------------------
local function Frac(p)
    local x = p:find("LEFT") and 0 or (p:find("RIGHT") and 1 or 0.5)
    local y = p:find("TOP") and 1 or (p:find("BOTTOM") and 0 or 0.5)
    return x, y
end

-- keeps a rect (screen px, left/top) on screen; full = whole window inside
local function ClampRect(left, top, w, h, full)
    local sw, sh = ScreenPx()
    if full then
        if w <= sw then left = max(0, min(left, sw - w)) else left = min(0, max(left, sw - w)) end
        top = min(top, sh)
        top = max(top, min(h, sh))
    else
        left = max(KEEP_VISIBLE - w, min(left, sw - KEEP_VISIBLE))
        top = max(KEEP_VISIBLE, min(top, sh))
    end
    return left, top
end

-- saved offsets -> offsets that keep the window reachable (resolution or
-- UI scale changes since it was saved)
local function ClampPos(frame, point, relPoint, x, y)
    local w, h, es = SizePx(frame)
    if not w or es <= 0 then return x, y end
    local sw, sh = ScreenPx()
    local pfx, pfy = Frac(point)
    local rfx, rfy = Frac(relPoint)
    local left = rfx * sw + x * es - pfx * w
    local top = rfy * sh + y * es - pfy * h + h
    local cl, ct = ClampRect(left, top, w, h, false)
    if abs(cl - left) < 0.5 and abs(ct - top) < 0.5 then return x, y end
    return (cl + pfx * w - rfx * sw) / es, (ct - h + pfy * h - rfy * sh) / es
end

-- is the window anchored exactly like this already?
local function IsAt(frame, point, relPoint, x, y)
    if Restricted(frame) then return false end
    local n = frame:GetNumPoints()
    if Secret(n) or n ~= 1 then return false end
    local ok, p, rel, rp, px, py = pcall(frame.GetPoint, frame, 1)
    if not ok or Secret(p) or Secret(px) or Secret(py) or Secret(rel) then return false end
    if p ~= point or rp ~= relPoint then return false end
    if rel ~= nil and rel ~= UIParent then return false end
    return type(px) == "number" and type(py) == "number" and abs(px - x) < 0.05 and abs(py - y) < 0.05
end

-------------------------------------------------------------------------------
-- Placement
-------------------------------------------------------------------------------
local PLACE = [[
    local f = self:GetFrameRef("fm-target")
    if not f then return end
    f:ClearAllPoints()
    f:SetPoint(self:GetAttribute("fm-point"), "$parent", self:GetAttribute("fm-relpoint"),
        self:GetAttribute("fm-x"), self:GetAttribute("fm-y"))
]]
local SCALE = [[
    local f = self:GetFrameRef("fm-target")
    if f then f:SetScale(self:GetAttribute("fm-scale")) end
]]

local function EnsureHeader()
    if header then return true end
    if InCombatLockdown() then return false end
    header = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
    return header ~= nil and header.Execute ~= nil
end

-- restricted environment write; only for windows parented to UIParent
-- ("$parent" needs no frame handle of its own)
local function SecureRun(frame, body, attrs)
    if InCombatLockdown() or frame:GetParent() ~= UIParent or not EnsureHeader() then return false end
    if not pcall(header.SetFrameRef, header, "fm-target", frame) then return false end
    for k, v in pairs(attrs) do header:SetAttribute(k, v) end
    return (pcall(header.Execute, header, body))
end

local placeAttrs, scaleAttrs = {}, {}

local function Place(frame, st, point, relPoint, x, y)
    st.placing = true
    local done = false
    placeAttrs["fm-point"], placeAttrs["fm-relpoint"], placeAttrs["fm-x"], placeAttrs["fm-y"] = point, relPoint, x, y
    if SecureRun(frame, PLACE, placeAttrs) and (IsAt(frame, point, relPoint, x, y) or Restricted(frame)) then
        done = true
    elseif not Secured(frame, st.entry) then
        local b = Base()
        b.ClearAllPoints(frame)
        b.SetPoint(frame, point, UIParent, relPoint, x, y)
        done = true
    end
    st.placing = false
    return done
end

local function SetFrameScale(frame, st, scale)
    st.placing = true
    local done = false
    scaleAttrs["fm-scale"] = scale
    if SecureRun(frame, SCALE, scaleAttrs) then
        local s = frame:GetScale()
        done = Secret(s) or abs(s - scale) < 0.001
    end
    if not done and not Secured(frame, st.entry) then
        Base().SetScale(frame, scale)
        done = true
    end
    st.placing = false
    return done
end

-- protected window in combat: try again once combat ends (never out of
-- combat - RunOOC would run it right away and a failing write would loop)
local function Queue(frame, st)
    if not InCombatLockdown() then return end
    GUI:RunOOC(function() FM:Reapply(frame) end, "framemover:" .. st.entry.name)
end

-- back to the scale the window had before we touched it
local function RestoreScale(frame, st)
    if not (st.scaled and st.origScale) then return end
    if InCombatLockdown() and Secured(frame, st.entry) then
        GUI:RunOOC(function()
            if st.scaled and not (FM:IsEnabled() and FM:IsWindowEnabled(st.entry.name) and FM:GetScale(st.entry.name)) then
                if SetFrameScale(frame, st, st.origScale) then st.scaled = nil end
            end
        end, "framemover:scale:" .. st.entry.name)
        return
    end
    if SetFrameScale(frame, st, st.origScale) then st.scaled = nil end
end

-- re-apply storms (another addon fighting over the same window)
local function Fighting(st)
    local now = GetTime()
    if now - (st.fightT or 0) > 1 then st.fightT, st.fightN = now, 0 end
    st.fightN = st.fightN + 1
    if st.fightN > FIGHT_LIMIT then
        if not st.fightWarned then
            st.fightWarned = true
            GUI:Debug("Frame Mover: something else keeps moving " .. st.entry.name .. ", giving way.")
        end
        return true
    end
    return false
end

-- scale first: saved offsets are in the window's own (scaled) units
local function ApplyScale(frame, st, scale)
    local target = scale
    if not target then
        if not (st.scaled and st.origScale) then return true end
        target = st.origScale
    elseif st.origScale == nil then
        local s = frame:GetScale()
        if Secret(s) then return false end
        st.origScale = s
    end
    local cur = frame:GetScale()
    if Secret(cur) then return false end
    if abs(cur - target) >= 0.001 and not SetFrameScale(frame, st, target) then return false end
    st.scaled = scale and true or nil
    return true
end

function FM:Reapply(frame)
    local st = state[frame]
    if not st or st.placing or not Active(st) then return end
    if drag.frame == frame or st.parked then return end
    if not (frame:IsVisible() or st.entry.floating) or Skipped(frame, st) then return end
    local name = st.entry.name
    local pos, scale = self:GetPos(name), self:GetScale(name)
    if not pos and not scale and not st.scaled then return end
    if InCombatLockdown() and Secured(frame, st.entry) then Queue(frame, st) return end
    local cur = frame:GetScale()
    local needScale = scale and not Secret(cur) and abs(cur - scale) >= 0.001
    local x, y, rp
    if pos then
        rp = pos.relPoint or pos.point
        x, y = ClampPos(frame, pos.point, rp, pos.x, pos.y)
    end
    local needPlace = pos and not IsAt(frame, pos.point, rp, x, y)
    if not (needScale or needPlace or (not scale and st.scaled)) then return end
    -- only real writes count: something keeps moving the window back
    if Fighting(st) then return end
    if not ApplyScale(frame, st, scale) then Queue(frame, st) return end
    if pos then
        x, y = ClampPos(frame, pos.point, rp, pos.x, pos.y)
        if not IsAt(frame, pos.point, rp, x, y) and not Place(frame, st, pos.point, rp, x, y) then
            Queue(frame, st)
        end
    end
end

function FM:ReapplyAll()
    if not self:IsEnabled() then return end
    for _, frame in pairs(hooked) do
        if frame:IsVisible() then self:Reapply(frame) end
    end
end

-------------------------------------------------------------------------------
-- Blizzard's own spot (for resets) and parking by other code
-------------------------------------------------------------------------------
local function Remember(st, point, rel, relPoint, x, y)
    if type(rel) == "number" then rel, relPoint, x, y = nil, point, rel, relPoint
    elseif type(relPoint) == "number" then relPoint, x, y = point, relPoint, x end
    if type(point) ~= "string" or Secret(point) or Secret(x) or Secret(y) then return end
    if relPoint ~= nil and type(relPoint) ~= "string" then return end
    if rel == "UIParent" then rel = UIParent end
    st.home = { point = point, rel = rel, relPoint = relPoint or point, x = tonumber(x) or 0, y = tonumber(y) or 0 }
    st.parked = abs(st.home.x) > PARK_LIMIT or abs(st.home.y) > PARK_LIMIT
end

local function RememberCurrent(frame, st)
    if Restricted(frame) then return end
    local n = frame:GetNumPoints()
    if Secret(n) or n ~= 1 then return end
    local ok, p, rel, rp, x, y = pcall(frame.GetPoint, frame, 1)
    if ok then Remember(st, p, rel, rp, x, y) end
end

-- back to where Blizzard put the window (when it is open)
local function Restore(frame, st)
    RestoreScale(frame, st)
    local h = st.home
    if not (h and frame:IsShown()) or st.parked then return end
    if InCombatLockdown() and Secured(frame, st.entry) then return end
    if h.rel == nil or h.rel == UIParent then
        Place(frame, st, h.point, h.relPoint, h.x, h.y)
    elseif not Secured(frame, st.entry) and not InCombatLockdown() then
        local rel = type(h.rel) == "string" and _G[h.rel] or h.rel
        if type(rel) == "table" then
            st.placing = true
            local b = Base()
            b.ClearAllPoints(frame)
            b.SetPoint(frame, h.point, rel, h.relPoint, h.x, h.y)
            st.placing = false
        end
    end
end

-------------------------------------------------------------------------------
-- Drag handle
-------------------------------------------------------------------------------
local function TitleRegion(frame, e)
    local r
    if e.region then
        local ok, res = pcall(e.region, frame)
        if ok then r = res end
    end
    if not r then
        r = frame.TitleContainer
            or (frame.BorderFrame and frame.BorderFrame.TitleContainer)
            or frame.TitleBar or frame.Header or frame.HeaderFrame
    end
    if type(r) ~= "table" or type(r.GetObjectType) ~= "function" or type(r.GetWidth) ~= "function" then return nil end
    return r
end

local function AnchorHandle(frame, st)
    local h, e = st.handle, st.entry
    -- keep the anchors of the handle of a protected window during combat
    if st.mode and InCombatLockdown() and Secured(frame, e) then return end
    local r = TitleRegion(frame, e)
    local w, ht
    if r then
        w, ht = r:GetWidth(), r:GetHeight()
        if Secret(w) or Secret(ht) then r = nil end
    end
    h:ClearAllPoints()
    if e.fullHandle then
        -- the whole window, at its own level: every Blizzard button (and
        -- anything above it, like confirmation overlays) stays clickable,
        -- only the bare background takes the drag
        h:SetPoint("TOPLEFT", frame, "TOPLEFT", e.insetL or 0, 0)
        h:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(e.insetR or 0), 0)
        h:SetFrameStrata(frame:GetFrameStrata())
        h:SetFrameLevel(frame:GetFrameLevel())
        st.mode = "full"
    elseif r and (w or 0) > 40 and (ht or 0) > 8 then
        local owner = (r.GetFrameLevel and r) or frame
        h:SetPoint("TOPLEFT", r, "TOPLEFT", e.insetL or 0, 0)
        h:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -(e.insetR or 0), 0)
        h:SetFrameStrata(owner:GetFrameStrata())
        h:SetFrameLevel(min(9000, owner:GetFrameLevel() + 2))
        st.mode = "region"
    else
        -- bare strip along the top edge, at the window's own level: every
        -- Blizzard child (buttons, tabs) stays above it
        h:SetPoint("TOPLEFT", frame, "TOPLEFT", e.insetL or 8, -2)
        h:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(e.insetR or 32), -2)
        h:SetHeight(e.strip or 24)
        h:SetFrameStrata(frame:GetFrameStrata())
        h:SetFrameLevel(frame:GetFrameLevel())
        st.mode = "strip"
    end
end

local function UpdateHandle(frame, st)
    local h = st.handle
    -- a title region without a size yet (first show): try again for a moment
    if st.mode == "strip" and (st.checks or 0) < 8 then
        st.checks = (st.checks or 0) + 1
        AnchorHandle(frame, st)
    end
    local on = Active(st) and not Skipped(frame, st)
    if on then
        local a = frame:GetEffectiveAlpha()
        on = not Secret(a) and a > 0.05
    end
    on = on and true or false
    if on ~= st.mouseOn then
        h:EnableMouse(on)
        st.mouseOn = on
    end
    local wheel = on and DB().scaling and not st.entry.noScale and true or false
    if wheel ~= st.wheelOn then
        h:EnableMouseWheel(wheel)
        st.wheelOn = wheel
    end
end

local function ShowHint(h)
    local st = h.fmState
    if not (st and DB().hint and Active(st)) then return end
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, h) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(h, "ANCHOR_TOP")
    GameTooltip:AddLine(st.entry.label, 1, 1, 1)
    GameTooltip:AddLine("Drag: move window", 0.75, 0.77, 0.8)
    GameTooltip:AddLine("Ctrl + Right-click: reset", 0.75, 0.77, 0.8)
    if DB().scaling and not st.entry.noScale then
        local s = FM:GetScale(st.entry.name)
        GameTooltip:AddLine(("Ctrl + Mouse wheel: scale (%d%%)"):format(math.floor((s or 1) * 100 + 0.5)), 0.75, 0.77, 0.8)
    end
    GameTooltip:Show()
end

local function CreateHandle(frame, st)
    local h = CreateFrame("Frame", nil, frame)
    h.fmState = st
    h.fmFrame = frame
    st.handle = h
    st.mouseOn, st.wheelOn = true, false
    h:EnableMouse(true)
    h:EnableMouseWheel(false)
    h:RegisterForDrag("LeftButton")
    h:SetScript("OnDragStart", function(self) FM:StartDrag(self.fmFrame) end)
    h:SetScript("OnDragStop", function() FM:StopDrag() end)
    h:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" and IsControlKeyDown() then
            FM:ResetWindow(self.fmState.entry.name, true)
        elseif button == "LeftButton" and drag.frame == self.fmFrame then
            FM:StopDrag()
        end
    end)
    h:SetScript("OnMouseWheel", function(self, delta)
        if IsControlKeyDown() then FM:ScaleStep(self.fmFrame, delta) end
    end)
    h:SetScript("OnEnter", ShowHint)
    h:SetScript("OnLeave", GameTooltip_Hide)
    if not st.entry.noScripts then
        h:SetScript("OnHide", function(self)
            if drag.frame == self.fmFrame then FM:StopDrag() end
        end)
    end
    -- runs only while the window is open: follows maximize / fade / settings
    h:SetScript("OnUpdate", function(self, elapsed)
        self.fmT = (self.fmT or 0) + elapsed
        if self.fmT < 0.25 then return end
        self.fmT = 0
        UpdateHandle(self.fmFrame, self.fmState)
    end)
    AnchorHandle(frame, st)
    h:SetShown(Active(st))
end

function FM:RefreshHandles()
    for _, frame in pairs(hooked) do
        local st = state[frame]
        if st and st.handle then
            st.handle:SetShown(Active(st))
            if st.handle:IsShown() then UpdateHandle(frame, st) end
        end
    end
end

-------------------------------------------------------------------------------
-- Dragging (our own cursor tracking)
-------------------------------------------------------------------------------
local function Blocked()
    if UIErrorsFrame and UIErrorsFrame.AddMessage then
        UIErrorsFrame:AddMessage("Frame Mover: this window can't be moved in combat.", 1, 0.25, 0.25)
    end
end

local function DriverUpdate()
    local frame, st = drag.frame, drag.st
    if not frame then driver:Hide() return end
    if not frame:IsShown() then FM:StopDrag() return end
    if InCombatLockdown() and Secured(frame, st.entry) then FM:StopDrag() return end
    local cx, cy = GetCursorPosition()
    local left = drag.left + (cx - drag.cx)
    local top = drag.top + (cy - drag.cy)
    left, top = ClampRect(left, top, drag.w, drag.h, DB().clamp)
    if drag.lastL and abs(left - drag.lastL) < 0.01 and abs(top - drag.lastT) < 0.01 then return end
    drag.lastL, drag.lastT = left, top
    local es = frame:GetEffectiveScale()
    local _, sh = ScreenPx()
    local x, y = left / es, (top - sh) / es
    if Place(frame, st, "TOPLEFT", "TOPLEFT", x, y) then
        drag.x, drag.y = x, y
    end
end

local function EnsureDriver()
    if driver then return end
    driver = CreateFrame("Frame")
    driver:Hide()
    driver:SetScript("OnUpdate", DriverUpdate)
end

function FM:StartDrag(frame)
    local st = state[frame]
    if not st or drag.frame or not Active(st) or Skipped(frame, st) then return end
    if InCombatLockdown() and Secured(frame, st.entry) then Blocked() return end
    if Secured(frame, st.entry) and frame:GetParent() ~= UIParent then return end
    local l, t = frame:GetLeft(), frame:GetTop()
    local w, h, es = SizePx(frame)
    if not (l and t and w) or Secret(l) or Secret(t) then return end
    EnsureDriver()
    local cx, cy = GetCursorPosition()
    drag.frame, drag.st = frame, st
    drag.cx, drag.cy = cx, cy
    drag.left, drag.top, drag.w, drag.h = l * es, t * es, w, h
    drag.lastL, drag.lastT, drag.x, drag.y = nil, nil, nil, nil
    GameTooltip_Hide()
    driver:Show()
end

function FM:StopDrag()
    local frame, st = drag.frame, drag.st
    if driver then driver:Hide() end
    drag.frame, drag.st = nil, nil
    if not frame then return end
    if drag.x then
        self:SetPos(st.entry.name, "TOPLEFT", "TOPLEFT", drag.x, drag.y)
        GUI:NotifySettingsChanged()
    end
end

-------------------------------------------------------------------------------
-- Scaling (Ctrl + mouse wheel on the handle)
-------------------------------------------------------------------------------
function FM:ScaleStep(frame, delta)
    local st = state[frame]
    if not st or not Active(st) or not DB().scaling or st.entry.noScale or drag.frame then return end
    if InCombatLockdown() and Secured(frame, st.entry) then Blocked() return end
    local name = st.entry.name
    local cur = frame:GetScale()
    local l, t = frame:GetLeft(), frame:GetTop()
    local oes = frame:GetEffectiveScale()
    if Secret(cur) or not (l and t) or Secret(l) or Secret(t) then return end
    local from = self:GetScale(name) or cur
    local new = U.Round(U.Clamp(from + SCALE_STEP * (delta > 0 and 1 or -1), SCALE_MIN, SCALE_MAX), 2)
    if abs(new - from) < 0.001 then return end
    if st.origScale == nil then st.origScale = cur end
    if not SetFrameScale(frame, st, new) then return end
    st.scaled = true
    self:SetScale(name, new)
    -- keep the top-left corner where it is
    local es = frame:GetEffectiveScale()
    local _, sh = ScreenPx()
    local x, y = (l * oes) / es, (t * oes - sh) / es
    self:SetPos(name, "TOPLEFT", "TOPLEFT", x, y)
    Place(frame, st, "TOPLEFT", "TOPLEFT", x, y)
    if GameTooltip:IsOwned(st.handle) then ShowHint(st.handle) end
    GUI:NotifySettingsChanged()
end

-------------------------------------------------------------------------------
-- Resets
-------------------------------------------------------------------------------
function FM:ResetWindow(name, announce)
    self:ClearWindow(name)
    local frame = hooked[name]
    local st = frame and state[frame]
    if st then
        if drag.frame == frame then drag.frame, drag.st = nil, nil; if driver then driver:Hide() end end
        Restore(frame, st)
    end
    if announce then
        local e = self.byName[name]
        GUI:Print(("Frame Mover: %s reset."):format(e and e.label or name))
    end
    GUI:NotifySettingsChanged()
end

function FM:ResetAll()
    self:StopDrag()
    local db = DB()
    for _, store in ipairs({ db, self.session }) do
        wipe(store.positions)
        wipe(store.scales)
    end
    for _, frame in pairs(hooked) do
        local st = state[frame]
        if st then Restore(frame, st) end
    end
    GUI:Print("Frame Mover: all window positions have been reset.")
    GUI:NotifySettingsChanged()
end

-------------------------------------------------------------------------------
-- Hooking
-------------------------------------------------------------------------------
local function OnSetPoint(frame, point, rel, relPoint, x, y)
    local st = state[frame]
    if not st or st.placing then return end
    Remember(st, point, rel, relPoint, x, y)
    if FM:IsEnabled() then FM:Reapply(frame) end
end

local function OnShow(frame)
    local st = state[frame]
    if not st then return end
    if not FM:IsEnabled() then
        if st.handle then st.handle:Hide() end
        return
    end
    st.fightWarned, st.fightN, st.checks = nil, 0, 0
    if st.handle then
        AnchorHandle(frame, st)
        st.handle:SetShown(Active(st))
        if st.handle:IsShown() then UpdateHandle(frame, st) end
    end
    FM:Reapply(frame)
end

local function OnHide(frame)
    if drag.frame == frame then FM:StopDrag() end
end

local globalHooked = {}     -- global function name -> true

-- post-hooks on Blizzard functions that lay a window out (floating windows)
local function HookGlobals(entry)
    for _, fn in ipairs(entry.hooks or {}) do
        if not globalHooked[fn] and type(_G[fn]) == "function" then
            globalHooked[fn] = true
            hooksecurefunc(fn, function()
                for _, f in pairs(hooked) do
                    local s = state[f]
                    if s and s.entry.hooks then
                        for _, name in ipairs(s.entry.hooks) do
                            if name == fn then FM:Reapply(f) break end
                        end
                    end
                end
            end)
        end
    end
end

local function Hook(frame, entry)
    local st = { entry = entry }
    state[frame] = st
    hooked[entry.name] = frame
    RememberCurrent(frame, st)
    hooksecurefunc(frame, "SetPoint", OnSetPoint)
    -- floating windows shown inside a Blizzard layout pass get no script
    -- hook: the SetPoint post-hook and the layout function's post-hook do it
    if not entry.noScripts then
        frame:HookScript("OnShow", OnShow)
        frame:HookScript("OnHide", OnHide)
    end
    CreateHandle(frame, st)
    HookGlobals(entry)
    if frame:IsShown() then FM:Reapply(frame) end
end

function FM:TryHook(name)
    if hooked[name] then return hooked[name] end
    local entry = self.byName[name]
    if not entry then return nil end
    local frame = _G[name]
    if type(frame) ~= "table" or type(frame.GetObjectType) ~= "function" or Forbidden(frame) then return nil end
    if type(frame.HookScript) ~= "function" or type(frame.SetPoint) ~= "function" then return nil end
    Hook(frame, entry)
    return frame
end

function FM:Scan()
    if not self:IsEnabled() then return end
    for _, e in ipairs(self.WINDOWS) do
        if not hooked[e.name] then self:TryHook(e.name) end
    end
end

-- options: "open" | "ready" | "lod" (loads on demand) | "missing"
function FM:WindowStatus(e)
    local frame = hooked[e.name]
    if frame then return frame:IsShown() and "open" or "ready" end
    if type(_G[e.name]) == "table" then return "ready" end
    if e.auto then return "ready" end
    if e.addon and C_AddOns then
        if C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(e.addon) then return "missing" end
        if C_AddOns.DoesAddOnExist and C_AddOns.DoesAddOnExist(e.addon) == false then return "missing" end
        return "lod"
    end
    return "missing"
end

-------------------------------------------------------------------------------
-- Auto-detection of other Blizzard panels
-------------------------------------------------------------------------------
local AREAS = { left = true, center = true, doublewide = true, centerOrLeft = true }

local function PanelArea(frame, name)
    local def = UIPanelWindows and UIPanelWindows[name]
    if type(def) == "table" and type(def.area) == "string" then return def.area end
    if frame.GetAttribute then
        local a = frame:GetAttribute("UIPanelLayout-area")
        if type(a) == "string" and not Secret(a) then return a end
    end
    return nil
end

local function TitleOf(frame)
    local tc = frame.TitleContainer
    local fs = (tc and tc.TitleText) or frame.TitleText
    if fs and fs.GetText then
        local t = fs:GetText()
        if type(t) == "string" and not Secret(t) and t ~= "" then return t end
    end
    return nil
end

function FM:AddDetected(name, label)
    if self.byName[name] then return self.byName[name] end
    return self.AddWindow("detected", name, label or name, nil, { auto = true })
end

function FM:Detect(frame)
    if not DB().autoDetect or Forbidden(frame) then return end
    local name = frame:GetName()
    if type(name) ~= "string" or Secret(name) or self.EXCLUDE[name] or self.byName[name] then return end
    if _G[name] ~= frame or not AREAS[PanelArea(frame, name) or ""] then return end
    if frame.system ~= nil or frame.isManagedFrame then return end      -- Edit Mode system
    local label = TitleOf(frame) or name
    DB().detected[name] = label
    self:AddDetected(name, label)
    self:TryHook(name)
    if self.OnWindowListChanged then self:OnWindowListChanged() end
    GUI:NotifySettingsChanged()
end

function FM:LoadDetected()
    for name, label in pairs(DB().detected) do
        if type(name) == "string" and not self.EXCLUDE[name] then
            self:AddDetected(name, type(label) == "string" and label or name)
        end
    end
end

local function OnPanelShown(frame)
    if not FM:IsEnabled() or type(frame) ~= "table" or Forbidden(frame) then return end
    if state[frame] then FM:Reapply(frame) return end
    local name = frame.GetName and frame:GetName()
    if type(name) ~= "string" or Secret(name) then return end
    if FM.byName[name] then FM:TryHook(name) else FM:Detect(frame) end
end

local function InstallGlobalHooks()
    if globalsHooked then return end
    globalsHooked = true
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("UIParentPanelManager.ShowUIPanel", function(_, frame) OnPanelShown(frame) end, FM)
    elseif type(ShowUIPanel) == "function" then
        hooksecurefunc("ShowUIPanel", function(frame) OnPanelShown(frame) end)
    end
    -- every layout pass of the panel manager (SetUIPanel / MoveUIPanel / width changes)
    if type(UpdateUIPanelPositions) == "function" then
        hooksecurefunc("UpdateUIPanelPositions", function() FM:ReapplyAll() end)
    end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
local function OnCombat()
    if drag.frame and Secured(drag.frame, drag.st.entry) then FM:StopDrag() end
end

function FM:EngineEnable()
    EnsureDriver()
    if not EnsureHeader() then GUI:RunOOC(EnsureHeader, "framemover:header") end
    InstallGlobalHooks()
    self:RegisterEvent("ADDON_LOADED", function() FM:Scan() end)
    self:RegisterEvent("PLAYER_REGEN_DISABLED", OnCombat)
    self:RegisterEvent("UI_SCALE_CHANGED", function() FM:ReapplyAll() end)
    self:RegisterEvent("DISPLAY_SIZE_CHANGED", function() FM:ReapplyAll() end)
    self:LoadDetected()
    self:Scan()
    self:RefreshHandles()
    self:ReapplyAll()
end

function FM:EngineDisable()
    self:StopDrag()
    for _, frame in pairs(hooked) do
        local st = state[frame]
        if st then
            if st.handle then st.handle:Hide() end
            RestoreScale(frame, st)
        end
    end
end

function FM:EngineProfileChanged()
    self:StopDrag()
    self:LoadDetected()
    self:Scan()
    for _, frame in pairs(hooked) do
        local st = state[frame]
        if st and st.scaled and not self:GetScale(st.entry.name) then
            Restore(frame, st)
        end
    end
    self:RefreshHandles()
    self:ReapplyAll()
end

function FM:EngineRefresh()
    self:RefreshHandles()
    self:ReapplyAll()
end

function FM:OnWindowToggled(name, on)
    local frame = hooked[name]
    local st = frame and state[frame]
    if not st then GUI:NotifySettingsChanged() return end
    if on then
        self:RefreshHandles()
        self:Reapply(frame)
    else
        if drag.frame == frame then self:StopDrag() end
        RestoreScale(frame, st)
        self:RefreshHandles()
    end
    GUI:NotifySettingsChanged()
end
