-------------------------------------------------------------------------------
-- GravityUI - Edit Mode (movers)
--
-- Every movable element is anchored to a "holder" owned by the mover system:
--   local holder = GUI:CreateMover("UF_player", "Player Frame", 240, 48,
--                                  { "BOTTOM", "BOTTOM", -280, 220 })
--   myFrame:SetPoint("CENTER", holder)
--   GUI:SetMoverSize("UF_player", w, h)     -- keep holder in sync with content
--
-- Positions (profile.movers[key]):
--   { point, rel, relPoint, x, y, auto }
--   rel  = "UIParent" | "mover:<key>" (another GravityUI element) | global frame name
--   auto = true -> anchor point is picked by screen region after dragging
--
-- Edit Mode: drag, magnetic snapping (frames / screen center), arrow keys
-- (1 physical pixel, Shift = 10), and a properties panel with exact X/Y,
-- anchor point, relative point and "anchor to" another frame.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local T = GUI.Theme

local movers = {}      -- key -> mover object
local moverOrder = {}
local unlocked = false
local selected

local GRID_SIZE = 16
local GRID_STEP = GRID_SIZE * 2   -- spacing of the drawn grid lines (from the screen center)
local SNAP_PX = 12               -- snap range in physical pixels

GUI.MOVER_POINTS = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }

-------------------------------------------------------------------------------
-- Position data
-------------------------------------------------------------------------------
local function Normalize(pos)
    if not pos then return nil end
    if pos.point then return pos end
    -- legacy / default array form { point, relPoint, x, y }
    return { point = pos[1], relPoint = pos[2], x = pos[3] or 0, y = pos[4] or 0, rel = "UIParent", auto = true }
end

local function GetPos(m)
    local stored = GUI.db and GUI.db.profile.movers[m.key]
    if stored and not stored.point then
        stored = Normalize(stored)
        GUI.db.profile.movers[m.key] = stored
    end
    return stored or Normalize(m.default)
end

-- Offsets are stored in UI units but always land on the physical pixel grid,
-- so elements stay crisp and Edit Mode can show/edit whole pixels.
local function PixelSize()
    return GUI:Pixel(UIParent)
end

local function SnapToPixel(v)
    local px = PixelSize()
    return U.Round(U.Round((v or 0) / px) * px, 4)
end

local function SetPos(m, pos)
    pos.x = SnapToPixel(pos.x)
    pos.y = SnapToPixel(pos.y)
    -- the element's drawing layer (Edit Mode > Layer) stays with every move
    local old = GUI.db.profile.movers[m.key]
    if old and old ~= pos then
        if pos.strata == nil then pos.strata = old.strata end
        if pos.level == nil then pos.level = old.level end
    end
    GUI.db.profile.movers[m.key] = pos
end

-- does following the anchor chain from 'relKey' lead back to mover 'm'?
local function CreatesCycle(m, rel)
    local seen = {}
    while rel and rel:sub(1, 6) == "mover:" do
        local key = rel:sub(7)
        if key == m.key or seen[key] then return true end
        seen[key] = true
        local other = movers[key]
        if not other then return false end
        rel = GetPos(other).rel
    end
    return false
end

local function ResolveRel(m, pos)
    local rel = pos.rel or "UIParent"
    if rel == "UIParent" then return UIParent, true end
    if rel:sub(1, 6) == "mover:" then
        local other = movers[rel:sub(7)]
        if other and other ~= m and not CreatesCycle(m, rel) then return other.holder, true end
        return UIParent, false
    end
    local f = _G[rel]
    if type(f) == "table" and f.GetObjectType and f.GetRect and f ~= m.holder then
        return f, true
    end
    return UIParent, false
end

-- matchWidth: exactly ONE OnSizeChanged hook per anchor frame (HookScript
-- can't be removed, so re-targeting A -> B -> A used to stack a new closure
-- on A every time). The shared hook resizes every mover currently following
-- that frame (m.sizeHooked == rf). Weak keys: no fields on Blizzard frames.
local sizeHookedFrames = setmetatable({}, { __mode = "k" })   -- [relFrame] = { [m] = true }

local function OnAnchorSizeChanged(rf)
    local set = sizeHookedFrames[rf]
    if not set then return end
    for m in pairs(set) do
        if m.sizeHooked == rf and m.onResize and GetPos(m).matchWidth then
            local nw = rf:GetWidth()
            if nw and nw > 1 then m.onResize(U.Round(nw)) end
        end
    end
end

local function HookAnchorSize(m, relFrame)
    m.sizeHooked = relFrame
    local set = sizeHookedFrames[relFrame]
    if not set then
        set = {}
        sizeHookedFrames[relFrame] = set
        relFrame:HookScript("OnSizeChanged", OnAnchorSizeChanged)
    end
    set[m] = true
end

local function ApplyPosition(m)
    local pos = GetPos(m)
    GUI:RunOOC(function()
        local relFrame, ok = ResolveRel(m, pos)
        m.holder:ClearAllPoints()
        if ok then
            m.holder:SetPoint(pos.point, relFrame, pos.relPoint, pos.x, pos.y)
            -- optional: follow the width of the anchor frame (e.g. castbar under its unit frame)
            if pos.matchWidth and m.onResize and relFrame ~= UIParent then
                local w = relFrame:GetWidth()
                if w and w > 1 then m.onResize(U.Round(w)) end
                if m.sizeHooked ~= relFrame then HookAnchorSize(m, relFrame) end
            end
        else
            -- target not available (yet): fall back to the screen but keep the setting
            m.holder:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
            m.pendingRel = true
        end
    end, "mover:" .. m.key)
end

-- coordinates of a frame's anchor point in UIParent units
local function PointXY(frame, point)
    local l, b, w, h = frame:GetRect()
    if not l then return nil end
    local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    l, b, w, h = l * s, b * s, w * s, h * s
    local x = (point:find("LEFT") and l) or (point:find("RIGHT") and (l + w)) or (l + w / 2)
    local y = (point:find("TOP") and (b + h)) or (point:find("BOTTOM") and b) or (b + h / 2)
    return x, y
end

-- Pick an anchor point by screen region (thirds)
local function RegionPoint(frame)
    local cx, cy = frame:GetCenter()
    if not cx then return "CENTER" end
    local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    cx, cy = cx * s, cy * s
    local uw, uh = UIParent:GetSize()
    local horiz = (cx < uw / 3 and "LEFT") or (cx > uw * 2 / 3 and "RIGHT") or ""
    local vert = (cy < uh / 3 and "BOTTOM") or (cy > uh * 2 / 3 and "TOP") or ""
    local p = vert .. horiz
    return p == "" and "CENTER" or p
end
-- (also used by elements that keep their own point on a growth edge: the
-- screen point they hang from stays resolution independent - CDM bars)
GUI.MoverRegionPoint = RegionPoint

-- Positions from another screen (imports): every element hanging from the
-- screen gets the screen point of its region there (thirds, like a dragged
-- element), with the same place on that screen. An element in the middle then
-- hangs from the CENTER and stays centered on any resolution / UI scale (an
-- offset from the left edge of a wider screen would push it to the side).
-- w, h = size of the source screen in UI units. Changes the tables in place.
local function ScreenPointXY(w, h, p)
    local x = (p:find("LEFT") and 0) or (p:find("RIGHT") and w) or (w / 2)
    local y = (p:find("TOP") and h) or (p:find("BOTTOM") and 0) or (h / 2)
    return x, y
end
function GUI:RebaseMoverPositions(list, w, h)
    if type(list) ~= "table" or type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return end
    for _, pos in pairs(list) do
        if type(pos) == "table" and type(pos.point) == "string" and type(pos.relPoint) == "string"
            and (pos.rel == nil or pos.rel == "UIParent") then
            local bx, by = ScreenPointXY(w, h, pos.relPoint)
            local ax, ay = bx + (tonumber(pos.x) or 0), by + (tonumber(pos.y) or 0)
            local horiz = (ax < w / 3 and "LEFT") or (ax > w * 2 / 3 and "RIGHT") or ""
            local vert = (ay < h / 3 and "BOTTOM") or (ay > h * 2 / 3 and "TOP") or ""
            local rp = vert .. horiz
            if rp == "" then rp = "CENTER" end
            if rp ~= pos.relPoint then
                local nx, ny = ScreenPointXY(w, h, rp)
                pos.relPoint, pos.x, pos.y = rp, U.Round(ax - nx, 4), U.Round(ay - ny, 4)
            end
        end
    end
end

-- Recalculate offsets for the holder's current screen position, keeping the anchor
local function CapturePosition(m)
    local pos = U.DeepCopy(GetPos(m))
    if pos.auto and (pos.rel or "UIParent") == "UIParent" then
        local p = RegionPoint(m.holder)
        pos.point, pos.relPoint = p, p
    end
    local relFrame = ResolveRel(m, pos)
    local hx, hy = PointXY(m.holder, pos.point)
    local tx, ty = PointXY(relFrame, pos.relPoint)
    if not (hx and tx) then return pos end
    pos.x, pos.y = hx - tx, hy - ty
    return pos
end

-------------------------------------------------------------------------------
-- Magnetic snapping (live while dragging, with guide lines)
--   targets: edges + centers of the other visible elements, screen edges and
--   center, and the grid lines while the grid is shown. Shift = no snapping.
-------------------------------------------------------------------------------
local function Rect(frame)
    local l, b, w, h = frame:GetRect()
    if not l then return nil end
    local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return l * s, b * s, w * s, h * s
end

-- does mover o follow mover m (directly or through a chain)? Those move
-- together with m and are no snap targets.
local function FollowsMover(o, m)
    local pos = GetPos(o)
    local rel, seen = pos and pos.rel, {}
    while rel and rel:sub(1, 6) == "mover:" do
        local key = rel:sub(7)
        if key == m.key then return true end
        if seen[key] then return false end
        seen[key] = true
        local other = movers[key]
        if not other then return false end
        rel = GetPos(other).rel
    end
    return false
end

-- snap targets, collected once per drag (the other elements do not move)
local function SnapTargets(m)
    local uw, uh = UIParent:GetSize()
    local tx, ty = { 0, uw / 2, uw }, { 0, uh / 2, uh }
    for _, o in ipairs(moverOrder) do
        if o ~= m and not o.disabled and o.holder:IsVisible() and o.overlay and o.overlay:IsShown()
            and not FollowsMover(o, m) then
            local l, b, w, h = Rect(o.holder)
            if l then
                tx[#tx + 1], tx[#tx + 2], tx[#tx + 3] = l, l + w / 2, l + w
                ty[#ty + 1], ty[#ty + 2], ty[#ty + 3] = b, b + h / 2, b + h
            end
        end
    end
    return tx, ty
end

-- best correction for one axis: edges = own left/center/right (or bottom/...),
-- targets = fixed lines, gridCenter = screen center when the grid snaps too
local function BestDelta(edges, targets, gridCenter, range)
    local best, line
    for _, v in ipairs(edges) do
        for _, c in ipairs(targets) do
            local d = c - v
            if math.abs(d) <= range and (not best or math.abs(d) < math.abs(best)) then best, line = d, c end
        end
    end
    if gridCenter and not best then
        for _, v in ipairs(edges) do
            local c = gridCenter + U.Round((v - gridCenter) / GRID_STEP) * GRID_STEP
            local d = c - v
            if math.abs(d) <= range and (not best or math.abs(d) < math.abs(best)) then best, line = d, c end
        end
    end
    return best or 0, line
end

-- guide lines (accent colored) at the lines the element snapped to
local guideV, guideH
local function ShowGuides(x, y)
    if not guideV then
        local f = CreateFrame("Frame", nil, UIParent)
        f:SetAllPoints(UIParent)
        f:SetFrameStrata("FULLSCREEN")
        guideV = f:CreateTexture(nil, "OVERLAY")
        guideH = f:CreateTexture(nil, "OVERLAY")
        for _, t in ipairs({ guideV, guideH }) do
            t:SetTexture(GUI.Media.tex.white)
            if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) t:SetTexelSnappingBias(0) end
        end
    end
    local px = PixelSize()
    local r, g, b = T:Accent()
    local parent = guideV:GetParent()
    guideV:SetShown(x ~= nil)
    guideH:SetShown(y ~= nil)
    if x then
        guideV:ClearAllPoints()
        guideV:SetPoint("TOP", parent, "TOPLEFT", x, 0)
        guideV:SetPoint("BOTTOM", parent, "BOTTOMLEFT", x, 0)
        guideV:SetWidth(px)
        guideV:SetVertexColor(r, g, b, 0.9)
    end
    if y then
        guideH:ClearAllPoints()
        guideH:SetPoint("LEFT", parent, "BOTTOMLEFT", 0, y)
        guideH:SetPoint("RIGHT", parent, "BOTTOMRIGHT", 0, y)
        guideH:SetHeight(px)
        guideH:SetVertexColor(r, g, b, 0.9)
    end
end

local function HideGuides()
    if guideV then guideV:Hide() guideH:Hide() end
end

-- cursor in UIParent units
local function CursorXY()
    local x, y = GetCursorPosition()
    local s = UIParent:GetEffectiveScale()
    return x / s, y / s
end

-- live drag (replaces StartMoving so snapping is visible while dragging)
local drag
local dragDriver = CreateFrame("Frame")
dragDriver:Hide()

local function DragUpdate()
    local d = drag
    if not d then return end
    if InCombatLockdown() then
        -- combat started mid-drag: stop, the element snaps back on its saved spot
        drag = nil
        dragDriver:Hide()
        HideGuides()
        ApplyPosition(d.m)
        return
    end
    local cx, cy = CursorXY()
    local l = d.l + (cx - d.cx)
    local b = d.b + (cy - d.cy)
    local gx, gy
    if GUI.db.global.moverSnap ~= false and not IsShiftKeyDown() then
        local range = SNAP_PX * PixelSize()
        local gridOn = GUI.db.global.moverGrid ~= false
        local uw, uh = UIParent:GetSize()
        local dx, lx = BestDelta({ l, l + d.w / 2, l + d.w }, d.tx, gridOn and uw / 2 or nil, range)
        local dy, ly = BestDelta({ b, b + d.h / 2, b + d.h }, d.ty, gridOn and uh / 2 or nil, range)
        l, b = l + dx, b + dy
        gx, gy = lx, ly
    end
    local s = d.scale
    d.m.holder:ClearAllPoints()
    d.m.holder:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l / s, b / s)
    if gx or gy then ShowGuides(gx, gy) else HideGuides() end
end
dragDriver:SetScript("OnUpdate", DragUpdate)

local function BeginDrag(m)
    local l, b, w, h = Rect(m.holder)
    if not l then return false end
    local cx, cy = CursorXY()
    local tx, ty = SnapTargets(m)
    drag = {
        m = m, l = l, b = b, w = w, h = h, cx = cx, cy = cy, tx = tx, ty = ty,
        scale = m.holder:GetEffectiveScale() / UIParent:GetEffectiveScale(),
    }
    dragDriver:Show()
    return true
end

local function EndDrag()
    local d = drag
    if d then DragUpdate() end
    drag = nil
    dragDriver:Hide()
    HideGuides()
    return d ~= nil
end

-------------------------------------------------------------------------------
-- Overlay (visible in Edit Mode only)
-------------------------------------------------------------------------------
local panel  -- properties panel (forward)

local function UpdateOverlayColors(m)
    local r, g, b = T:Accent()
    local isSel = (selected == m)
    GUI:SetBackdropColor(m.overlay, r, g, b, isSel and 0.45 or 0.2)
    GUI:SetBorderColor(m.overlay, isSel and 1 or r, isSel and 1 or g, isSel and 1 or b, isSel and 1 or 0.8)
end

local function Select(m)
    local prev = selected
    selected = m
    if prev and prev.overlay then UpdateOverlayColors(prev) end
    if m and m.overlay then UpdateOverlayColors(m) end
    if panel then panel:Refresh() end
end

local function Moved(m)
    if panel and selected == m then panel:Refresh() end
    GUI:Fire("MOVER_MOVED", m.key)
    GUI:NotifySettingsChanged()
end

local function Nudge(m, dx, dy)
    local pos = U.DeepCopy(GetPos(m))
    pos.x, pos.y = pos.x + dx, pos.y + dy
    SetPos(m, pos)
    ApplyPosition(m)
    Moved(m)
end

-- while the options window (HIGH) is open in Edit Mode the overlays sit one
-- strata below it (MEDIUM, high level: still above most elements) instead of
-- above everything (DIALOG). (Same strata + low level was not reliable: the
-- window's own level is not fixed.)
local overlaysBehind = false
local function OverlayLayer(o)
    if overlaysBehind then
        o:SetFrameStrata("MEDIUM")
        o:SetFrameLevel(100)
    else
        o:SetFrameStrata("DIALOG")
        o:SetFrameLevel(100)
    end
    -- an element's own layer (set on its holder) must not pull the overlay down
    if o.SetFixedFrameStrata then o:SetFixedFrameStrata(true) end
    if o.SetFixedFrameLevel then o:SetFixedFrameLevel(true) end
end

function GUI:SetMoverOverlaysBehind(on)
    on = on and true or false
    if overlaysBehind == on then return end
    overlaysBehind = on
    for _, m in ipairs(moverOrder) do
        if m.overlay then OverlayLayer(m.overlay) end
    end
end

-- right-click on an element: the options page of its module (and the tab of
-- that element when one has its name, e.g. Unit Frames > Player)
local FOLDER_PAGE = { Auras = { "general", "auras" } }
local FOLDER_OF_GROUP = { Resources = "CooldownManager" }   -- + the reverse of GROUP_OF_FOLDER (below)
-- last resort (no folder from the call stack): key prefixes of the modules
local FOLDER_OF_PREFIX = {
    AB = "ActionBars", BR = "BuffReminder", CA = "CombatAlerts", CDM = "CooldownManager", RES = "CooldownManager",
    DM = "DamageMeter", DP = "DataPanels", EX = "Extras", MP = "MythicPlus", WM = "WorldMarks",
    Bags = "Bags", Bank = "Bags", Minimap = "Minimap", MinimapIconCatcher = "Minimap",
    Skyriding = "Skyriding", Tooltip = "Tooltip", LootRolls = "UIStyling", XPRep = "UIStyling",
}
-- element -> tab (+ sub-tab) of its page: fixed rules by mover key first,
-- then the element's name against the tab / sub-tab names
local KEY_TABS = {
    { "^AB_MainBar$", "bars1", "MainBar" }, { "^AB_Bar([2-5])$", "bars1", "Bar%1" }, { "^AB_Bar(%d+)$", "bars2", "Bar%1" },
    { "^AB_PetBar$", "petstance", "PetBar" }, { "^AB_StanceBar$", "petstance", "StanceBar" },
    { "^AB_VehicleLeave$", "special", "vehicle" },
    { "^BR_Reminders$", "reminders" }, { "^BR_ReadyCheck$", "readycheck" }, { "^BR_LowMana$", "readycheck" },
    { "^BR_RaidStatus$", "raidstatus" },
    { "^CA_Pet$", "pet" }, { "^CA_Status$", "status" }, { "^CA_RaidWarn$", "raidwarn" },
    { "^CDM_TrackingBars$", "auratimers" }, { "^CDM_Movement$", "mobility" }, { "^CDM_FreeMovement$", "mobility" },
    { "^CDM_RotationIcon$", "rotation" }, { "^CDM_", "groups" },
    { "^RES_classres$", "resources", "classres" }, { "^RES_power$", "resources", "power" },
    { "^RES_health$", "resources", "health" }, { "^RES_GCD$", "resources", "gcd" },
    { "^RES_Totems$", "resources", "totems" }, { "^RES_Stack$", "resources", "layout" },
    { "^RES_", "resources", "extras" },
    { "^DM_Win", "windows" },
    { "^DP_designedbar", "bar" }, { "^DP_", "panels" },
    { "^MP_Timer$", "timer" }, { "^MP_KickBars$", "kick" }, { "^MP_GroupKeys$", "teleports", "keys" },
    { "^MP_TeleportReminder$", "teleports", "reminder" },
    { "^WM_Bar$", "bar" }, { "^WM_Break$", "timers", "break" }, { "^WM_Pull", "timers", "pull" },
    { "^WM_SetMarks$", "marks" },
    { "^MinimapIconCatcher$", "catcher" }, { "^Minimap$", "general" },
    { "^Bank$", "bank" },
    { "^PR_party$", "party", "frame" }, { "^PR_raid$", "raid" }, { "^PR_cotank$", "extras", "cotank" },
    { "^PR_extra$", "extras", "extra" }, { "^PR_extra_", "extras", "extra" }, { "^PR_boss$", "extras", "boss" }, { "^PR_pets$", "extras", "pets" },
    { "^PR_targets$", "party", "targets" }, { "^PR_playergroup$", "raid", "playergroup" },
    { "^UF_boss$", "boss", "frame" }, { "^UF_arena$", "arena", "frame" },
    { "^UF_(%a+)$", "%1", "frame" }, { "^Castbar_(%a+)$", "%1", "castbar" },
}

local function FindTab(page, key)
    for _, t in ipairs(page.tabs or {}) do
        if t.key == key or (type(key) == "string" and type(t.key) == "string" and t.key:lower() == key:lower()) then return t end
    end
end

local function FindSub(tab, key)
    for _, s in ipairs(tab and tab.subtabs or {}) do
        if s.key == key or (type(key) == "string" and type(s.key) == "string" and s.key:lower() == key:lower()) then return s end
    end
end

-- "Designed Bar: Minimap Bar" -> "minimap bar", "Player Castbar" -> "player castbar"
local function Plain(label)
    label = type(label) == "string" and label:lower() or ""
    return (label:gsub("^[%w ]-:%s*", ""))
end

local function MoverTab(m, page)
    if type(page.tabs) ~= "table" then return nil end
    local key = type(m.key) == "string" and m.key or ""
    for _, r in ipairs(KEY_TABS) do
        local caps = { key:match(r[1]) }
        if caps[1] then
            local function Fill(s) return (s:gsub("%%(%d)", function(i) return caps[tonumber(i)] or "" end)) end
            local t = FindTab(page, Fill(r[2]))
            if t then
                local s = r[3] and FindSub(t, Fill(r[3]))
                return t.key, s and s.key or nil
            end
        end
    end
    -- by name: a tab named like the element, else a sub-tab named like it
    local full = type(m.label) == "string" and m.label:lower() or ""
    local plain = Plain(m.label)
    for _, t in ipairs(page.tabs) do
        local tl = type(t.label) == "string" and t.label:lower() or nil
        if tl and (tl == full or tl == plain) then return t.key end
    end
    for _, t in ipairs(page.tabs) do
        for _, s in ipairs(t.subtabs or {}) do
            local sl = type(s.label) == "string" and s.label:lower() or nil
            if sl and (sl == full or sl == plain or full:find(sl, 1, true)) and #sl > 3 then return t.key, s.key end
        end
    end
    for _, t in ipairs(page.tabs) do
        local tl = type(t.label) == "string" and t.label:lower() or nil
        if tl and #tl > 3 and (full:find(tl, 1, true) or plain:find(tl, 1, true)) then return t.key end
    end
    return nil
end

local function MoverPage(m)
    local O = GUI.Options
    local folder = m.folder or FOLDER_OF_GROUP[m.group]
    if not folder and type(m.key) == "string" then
        folder = FOLDER_OF_PREFIX[m.key] or FOLDER_OF_PREFIX[m.key:match("^(%u+)_") or ""]
    end
    if not (O and O.pages and folder) then return nil end
    local fixed = FOLDER_PAGE[folder]
    if fixed then return O.pages[fixed[1]] and fixed[1], fixed[2] end
    local page
    for _, p in pairs(O.pages) do
        if p.module == folder or p.key == folder:lower() then page = p break end
    end
    if not page then return nil end
    local tab, sub = MoverTab(m, page)
    return page.key, tab, sub
end

local function OpenMoverOptions(m)
    local key, tab, sub = MoverPage(m)
    if not key then return end
    GUI.Options:Open(key, tab)
    if sub and GUI.Options.Select then pcall(GUI.Options.Select, GUI.Options, key, tab, sub) end
end

-- page / tab behind an element (nil: none)
function GUI:MoverOptionsPage(key)
    local m = movers[key]
    if m then return MoverPage(m) end
end

local function CreateOverlay(m)
    local o = CreateFrame("Button", nil, m.holder)
    o:SetAllPoints(m.holder)
    OverlayLayer(o)
    o:RegisterForClicks("AnyUp")
    o:RegisterForDrag("LeftButton")
    GUI:CreateBackdrop(o)

    local label = o:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(label, 11, "OUTLINE")
    label:SetPoint("CENTER")
    label:SetText(GUI:Tr(m.label))
    o.label = label

    o:SetScript("OnDragStart", function()
        if InCombatLockdown() then return end
        Select(m)
        BeginDrag(m)
    end)
    o:SetScript("OnDragStop", function()
        if not EndDrag() then return end
        if InCombatLockdown() then ApplyPosition(m) return end
        SetPos(m, CapturePosition(m))
        ApplyPosition(m)
        Moved(m)
    end)
    o:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            Select(m)
            OpenMoverOptions(m)
        else
            Select(m)
        end
    end)
    o:SetScript("OnEnter", function(self)
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(GUI:Tr(m.label), 1, 1, 1)
        GameTooltip:AddLine(GUI:Tr("Click: select  ·  Drag: move"), 0.7, 0.7, 0.7)
        if MoverPage(m) then
            GameTooltip:AddLine(GUI:Tr("Right-click: module options"), 0.7, 0.7, 0.7)
        end
        GameTooltip:AddLine(GUI:Tr("Arrow keys: 1 pixel  ·  Shift: 10 pixels"), 0.7, 0.7, 0.7)
        GameTooltip:AddLine(GUI:Tr("Hold Shift while dragging: no snapping"), 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    o:SetScript("OnLeave", GameTooltip_Hide)

    m.overlay = o
    UpdateOverlayColors(m)
    o:Hide()
end

-------------------------------------------------------------------------------
-- Public API
-------------------------------------------------------------------------------
-- Edit Mode filter groups: derived from the module folder that created the
-- mover (no change needed in the modules), resources split off by label.
local GROUP_OF_FOLDER = {
    UnitFrames = "Unit Frames", PartyRaid = "Party & Raid", ActionBars = "Action Bars",
    CooldownManager = "Cooldown Manager", DamageMeter = "Damage Meter", MythicPlus = "Mythic+",
    BuffReminder = "Buff Reminder", WorldMarks = "World Marks", DataPanels = "Data Panels",
    Minimap = "Minimap", QuestTracker = "Quest Tracker", Auras = "Buffs & Debuffs",
    Skyriding = "Skyriding", Cursor = "Cursor", AltManager = "Alt Manager",
    GroupTrackers = "Group Trackers",
    CombatAlerts = "Combat Alerts",
    AFKScreen = "AFK Screen", Chat = "Chat", Tooltip = "Tooltip", Mail = "Mail",
    UIStyling = "UI Styling",
    Extras = "Extras", QualityOfLife = "Quality of Life", Forever = "Forever",
}
for folder, group in pairs(GROUP_OF_FOLDER) do FOLDER_OF_GROUP[group] = FOLDER_OF_GROUP[group] or folder end
local function DetectGroup(label)
    local stack = debugstack and debugstack(3, 2, 0) or ""
    local folder = stack:match("Modules[/\\]([%w_]+)[/\\]")
    if type(label) == "string" and label:find("^Resources:") then return "Resources", folder end
    return (folder and (GROUP_OF_FOLDER[folder] or folder)) or "Other", folder
end

local EDIT_PRESETS = {
    { key = "all",    label = "All" },
    { key = "combat", label = "Combat HUD", groups = { "Unit Frames", "Action Bars", "Cooldown Manager", "Resources", "Skyriding", "Combat Alerts", "Extras", "Forever" } },
    { key = "group",  label = "Group & Raid", groups = { "Party & Raid", "Buff Reminder", "World Marks", "Mythic+", "Damage Meter", "Group Trackers" } },
    { key = "info",   label = "Info & Map", groups = { "Minimap", "Data Panels", "Quest Tracker", "Buffs & Debuffs", "Chat", "Tooltip", "Mail", "Bags", "AFK Screen", "UI Styling", "Other" } },
}

-- global.editFilter (account-wide):
--   hidden   = { [group] = true }     categories switched off
--   elements = { [moverKey] = true }  single elements hidden ("Hide in Edit Mode")
--   preset   = key of the last preset / "custom"
local function FilterDB()
    local g = GUI.db and GUI.db.global
    if not g then return { hidden = {}, elements = {} } end
    g.editFilter = g.editFilter or { hidden = {} }
    g.editFilter.hidden = g.editFilter.hidden or {}
    g.editFilter.elements = g.editFilter.elements or {}
    return g.editFilter
end

local function IsElementHidden(m)
    return m and FilterDB().elements[m.key] and true or false
end

-- shown in Edit Mode only if its category is on AND the element is not hidden
local function IsFiltered(m)
    if not m then return false end
    local db = FilterDB()
    return ((m.group and db.hidden[m.group]) or db.elements[m.key]) and true or false
end

-- registered, active elements hidden one by one
local function HiddenElementCount()
    local n = 0
    for _, m in ipairs(moverOrder) do
        if not m.disabled and IsElementHidden(m) then n = n + 1 end
    end
    return n
end

local function AnyFiltered()
    for _, m in ipairs(moverOrder) do
        if IsFiltered(m) then return true end
    end
    return false
end

-------------------------------------------------------------------------------
-- Filter: element content
-- Many elements parent their content to UIParent and only ANCHOR it to the
-- holder, so fading the holder alone leaves the content (and its Edit Mode
-- preview) on screen. While Edit Mode is open, everything that belongs to a
-- filtered element is faded to alpha 0:
--   * the holder (its children inherit the alpha)
--   * frames registered with GUI:SetMoverContent(key, ...)
--   * frames anchored to a holder / registered content, found by a scan that
--     follows anchor chains a few levels deep. A frame anchored to several
--     elements stays visible as long as one of them is shown.
-- Alpha only: no Hide/Show/SetParent/EnableMouse, so secure frames (unit
-- frames, action bars, group headers) and Blizzard frames are never touched
-- beyond their alpha. State lives in weak tables, never as fields on frames.
-- A SetAlpha post-hook keeps hidden frames at 0 and remembers the value the
-- module asked for meanwhile; that value is restored on Done / filter off.
-------------------------------------------------------------------------------
local issecret = issecretvalue or function() return false end
local fHidden = setmetatable({}, { __mode = "k" })  -- frame -> true while forced to 0
local fAlpha  = setmetatable({}, { __mode = "k" })  -- frame -> alpha to restore
local fHooked = setmetatable({}, { __mode = "k" })  -- frame -> SetAlpha hook installed
local holderOf = setmetatable({}, { __mode = "k" }) -- holder -> mover
local alphaGuard = false
local SCAN_DEPTH, SCAN_RECHECK = 4, 0.75
local scanF, scanFirst, scanRel = {}, {}, {}        -- reused scan buffers
local scanOwner, scanWant, scanInherit = {}, {}, {}  -- reused result buffers
local contentQueued
local contentEvents = {}                            -- owner for GUI:On

local function OnSetAlpha(f, a)
    if alphaGuard or not fHidden[f] then return end
    if a ~= nil and not issecret(a) then fAlpha[f] = a end
    alphaGuard = true
    pcall(f.SetAlpha, f, 0)
    alphaGuard = false
end

local function HideContent(f)
    if fHidden[f] then
        -- alpha changed through a path the hook does not see (e.g. a base
        -- widget method): take it as the value to restore, force 0 again
        local ok, a = pcall(f.GetAlpha, f)
        if ok and a ~= nil and not issecret(a) and a > 0 then
            fAlpha[f] = a
            alphaGuard = true
            pcall(f.SetAlpha, f, 0)
            alphaGuard = false
        end
        return
    end
    local ok, a = pcall(f.GetAlpha, f)
    if not ok or a == nil or issecret(a) then return end
    if not fHooked[f] then
        if not pcall(hooksecurefunc, f, "SetAlpha", OnSetAlpha) then return end
        fHooked[f] = true
    end
    fAlpha[f] = a
    fHidden[f] = true
    alphaGuard = true
    pcall(f.SetAlpha, f, 0)
    alphaGuard = false
end

local function RestoreContent(f)
    if not fHidden[f] then return end
    local a = fAlpha[f]
    fHidden[f], fAlpha[f] = nil, nil
    alphaGuard = true
    pcall(f.SetAlpha, f, a or 1)
    alphaGuard = false
end

local function RestoreAllContent()
    for f in pairs(fHidden) do RestoreContent(f) end
end

-- frames worth looking at: not forbidden, no tooltips, not another element's
-- holder (that one follows its own filter state), not a child of a holder
-- (inherits the holder's alpha anyway)
local function Scannable(f)
    if holderOf[f] then return false end
    if f.IsForbidden and f:IsForbidden() then return false end
    local okT, ot = pcall(f.GetObjectType, f)
    if not okT or ot == "GameTooltip" then return false end
    local okP, parent = pcall(f.GetParent, f)
    if okP and parent ~= nil and not issecret(parent) and holderOf[parent] then return false end
    return true
end

-- frame -> owning mover for every holder, registered content and every frame
-- anchored (directly or through a short chain) to one of them
local function CollectOwners()
    local owner = scanOwner
    wipe(owner)
    for _, m in ipairs(moverOrder) do
        owner[m.holder] = m
    end
    for _, m in ipairs(moverOrder) do
        if m.content and not m.disabled then
            for _, f in ipairs(m.content) do
                if owner[f] == nil then owner[f] = m end
            end
        end
    end
    if not EnumerateFrames then return owner end

    -- one pass over all frames: remember their (non-secret) anchor targets
    local nf, nr = 0, 0
    local f = EnumerateFrames()
    while f do
        if owner[f] == nil and Scannable(f) then
            local okN, n = pcall(f.GetNumPoints, f)
            if okN and not issecret(n) and type(n) == "number" and n > 0 then
                local first = nr + 1
                for i = 1, n do
                    local ok, _, rel = pcall(f.GetPoint, f, i)
                    if ok and rel ~= nil and not issecret(rel) and type(rel) == "table" and rel ~= UIParent then
                        nr = nr + 1
                        scanRel[nr] = rel
                    end
                end
                if nr >= first then
                    nf = nf + 1
                    scanF[nf], scanFirst[nf] = f, first
                end
            end
        end
        f = EnumerateFrames(f)
    end
    scanFirst[nf + 1] = nr + 1

    -- follow anchor chains; prefer a shown owner over a filtered one
    for _ = 1, SCAN_DEPTH do
        local changed = false
        for i = 1, nf do
            local fr = scanF[i]
            if owner[fr] == nil then
                local pick
                for k = scanFirst[i], scanFirst[i + 1] - 1 do
                    local o = owner[scanRel[k]]
                    if o and (pick == nil or (IsFiltered(pick) and not IsFiltered(o))) then pick = o end
                end
                if pick then
                    owner[fr] = pick
                    changed = true
                end
            end
        end
        if not changed then break end
    end
    for i = 1, nf + 1 do scanF[i], scanFirst[i] = nil, nil end
    for i = 1, nr do scanRel[i] = nil end
    return owner
end

local function RefreshContent()
    if not (unlocked and AnyFiltered()) then
        RestoreAllContent()
        return
    end
    -- event driven only (filter / unlock / settings / SetMoverContent);
    -- previews created later are caught by the one-shot re-checks
    local want, inherit = scanWant, scanInherit
    wipe(want)
    wipe(inherit)
    for f, m in pairs(CollectOwners()) do
        if IsFiltered(m) then want[f] = true end
    end
    wipe(scanOwner)
    -- children of faded frames inherit the alpha: leave them alone
    for f in pairs(want) do
        local ok, parent = pcall(f.GetParent, f)
        if ok and parent ~= nil and not issecret(parent) and want[parent] then inherit[f] = true end
    end
    for f in pairs(inherit) do want[f] = nil end
    for f in pairs(fHidden) do
        if not want[f] then RestoreContent(f) end
    end
    for f in pairs(want) do HideContent(f) end
    wipe(want)
    wipe(inherit)
end

local function QueueRefreshContent(delay)
    if contentQueued or not unlocked then return end
    contentQueued = true
    C_Timer.After(delay or 0, function()
        contentQueued = false
        RefreshContent()
    end)
end

-- settings changes can rebuild / re-anchor previews
GUI:On("SETTINGS_CHANGED", contentEvents, function()
    if unlocked and AnyFiltered() then QueueRefreshContent(0.25) end
end)

-------------------------------------------------------------------------------
-- Layer (frame strata / frame level) per element, Edit Mode > Position >
-- Layer. Stored with the position (profile.movers[key].strata / .level, nil =
-- the element's own layer). Applied to the holder (its children follow) and
-- to every frame anchored to the element (same scan as the filter above), out
-- of combat. The original layer of every touched frame is remembered and put
-- back when the element returns to its own layer.
-------------------------------------------------------------------------------
local layerOrig = setmetatable({}, { __mode = "k" })   -- frame -> { strata, level }
local layerTargets = {}                                -- mover -> { frames }
local layerQueued
local layerGen = 0
local layerEvents = {}

local function GetLayer(m)
    local stored = GUI.db and GUI.db.profile.movers[m.key]
    if not stored then return nil, nil end
    return stored.strata, stored.level
end

local function AnyLayer()
    for _, m in ipairs(moverOrder) do
        local s, l = GetLayer(m)
        if s or l then return true end
    end
    return false
end

-- remembers the frame's own layer and the layers of its children (the
-- holder's strata / level is passed on to them; they get theirs back on Restore)
local function Remember(f, isChild, depth)
    if layerOrig[f] then return end
    local okS, s = pcall(f.GetFrameStrata, f)
    local okL, l = pcall(f.GetFrameLevel, f)
    layerOrig[f] = { okS and not issecret(s) and s or nil, okL and not issecret(l) and l or nil, child = isChild }
    depth = depth or 0
    if depth >= 6 or not f.GetChildren then return end
    local kids = { pcall(f.GetChildren, f) }
    if not kids[1] then return end
    for i = 2, #kids do
        local c = kids[i]
        if type(c) == "table" and not issecret(c) and c.GetFrameStrata and not (c.IsForbidden and c:IsForbidden())
            and not (c.IsFixedFrameStrata and c:IsFixedFrameStrata()) then
            Remember(c, true, depth + 1)
        end
    end
end

local function Restore(f, depth)
    local o = layerOrig[f]
    if not o then return end
    layerOrig[f] = nil
    if o[1] then pcall(f.SetFrameStrata, f, o[1]) end
    if o[2] then pcall(f.SetFrameLevel, f, o[2]) end
    depth = depth or 0
    if depth >= 6 or not f.GetChildren then return end
    local kids = { pcall(f.GetChildren, f) }
    if not kids[1] then return end
    for i = 2, #kids do
        local c = kids[i]
        if type(c) == "table" and not issecret(c) and layerOrig[c] then Restore(c, depth + 1) end
    end
end

-- frames that carry an element: its holder + the top-most frames anchored to
-- it (children of those follow their parent)
local function ScanLayerTargets()
    wipe(layerTargets)
    local owners = CollectOwners()
    local mine = {}
    for f, m in pairs(owners) do
        local s, l = GetLayer(m)
        if (s or l) and not (f.IsForbidden and f:IsForbidden()) then mine[f] = m end
    end
    wipe(scanOwner)
    for f, m in pairs(mine) do
        local ok, parent = pcall(f.GetParent, f)
        if not (ok and parent ~= nil and not issecret(parent) and mine[parent] == m) then
            local list = layerTargets[m]
            if not list then list = {} layerTargets[m] = list end
            list[#list + 1] = f
        end
    end
end

local function ApplyLayerTo(m)
    local strata, level = GetLayer(m)
    for _, f in ipairs(layerTargets[m] or {}) do
        if strata or level then
            Remember(f)
            local o = layerOrig[f]
            pcall(f.SetFrameStrata, f, strata or o[1] or "MEDIUM")
            if level then pcall(f.SetFrameLevel, f, level)
            elseif o[2] then pcall(f.SetFrameLevel, f, o[2]) end
        end
    end
end

local function ApplyLayers(rescan)
    GUI:RunOOC(function()
        if rescan then
            if AnyLayer() then ScanLayerTargets() else wipe(layerTargets) end
        end
        local keep = {}
        for m, list in pairs(layerTargets) do
            local s, l = GetLayer(m)
            if s or l then
                for _, f in ipairs(list) do keep[f] = true end
            end
        end
        -- frames no longer carrying a custom layer get their own back
        -- (children through their parent)
        for f, o in pairs(layerOrig) do
            if not keep[f] and not o.child then Restore(f) end
        end
        for m in pairs(layerTargets) do ApplyLayerTo(m) end
    end, "mover-layers")
end

-- rescan + apply a moment later (modules build / re-layout their frames on
-- the same triggers); nothing at all while no element has its own layer
local function QueueLayers(delay, restart)
    if layerQueued and not restart then return end
    if not AnyLayer() and not next(layerOrig) then return end
    layerQueued = true
    layerGen = layerGen + 1
    local gen = layerGen
    C_Timer.After(delay or 0.5, function()
        if gen ~= layerGen then return end   -- a newer request (slider drag) replaced this one
        layerQueued = false
        ApplyLayers(true)
    end)
end

function GUI:GetMoverLayer(key)
    local m = movers[key]
    if not m then return nil, nil end
    return GetLayer(m)
end

function GUI:SetMoverLayer(key, strata, level)
    local m = movers[key]
    if not (m and GUI.db) then return end
    local pos = U.DeepCopy(GetPos(m))
    pos.strata = (strata ~= nil and strata ~= "") and strata or nil
    pos.level = (tonumber(level) and tonumber(level) > 0) and tonumber(level) or nil
    GUI.db.profile.movers[key] = pos
    -- slider drags: known frames right away, the full scan once it settles
    if layerTargets[m] then ApplyLayers(false) end
    QueueLayers(0.3, true)
    GUI:Fire("MOVER_LAYER_CHANGED", key)
    GUI:NotifySettingsChanged()
end

GUI:On("SETTINGS_CHANGED", layerEvents, function() QueueLayers(1) end)
GUI:On("PROFILE_CHANGED", layerEvents, function() QueueLayers(1, true) end)
GUI:RegisterEvent("PLAYER_ENTERING_WORLD", layerEvents, function() QueueLayers(3) end)
GUI:On("UNLOCK_CHANGED", layerEvents, function() QueueLayers(0.5) end)

-- overlays of filtered elements are hidden, their content faded out (see
-- above); modules with own preview logic react to EDITMODE_FILTER_CHANGED.
-- Everything returns on Done.
local hiddenHintRefresh  -- set by the Edit Mode bar ("N hidden")

local function ApplyFilter()
    for _, m in ipairs(moverOrder) do
        if m.overlay then m.overlay:SetShown(unlocked and not m.disabled and not IsFiltered(m)) end
    end
    if selected and IsFiltered(selected) then Select(nil) end
    if hiddenHintRefresh then hiddenHintRefresh() end
    GUI:Fire("EDITMODE_FILTER_CHANGED")
    RefreshContent()
    -- previews built in reaction to the filter change: one re-check
    if unlocked and AnyFiltered() then QueueRefreshContent(SCAN_RECHECK) end
end

-- Frames that belong to an element but are NOT anchored to its holder (e.g.
-- Blizzard frames positioned by coordinates, content anchored elsewhere).
-- They are faded out together with the element while it is filtered in Edit
-- Mode (alpha only). Additive; nil / non-frame arguments are ignored.
function GUI:SetMoverContent(key, ...)
    local m = movers[key]
    if not m then return end
    m.content = m.content or {}
    for i = 1, select("#", ...) do
        local f = select(i, ...)
        if type(f) == "table" and f.SetAlpha and f.GetAlpha then
            local dup = false
            for _, g in ipairs(m.content) do
                if g == f then dup = true break end
            end
            if not dup then m.content[#m.content + 1] = f end
        end
    end
    if unlocked then QueueRefreshContent() end
end

function GUI:IsMoverFiltered(key)
    return unlocked and IsFiltered(movers[key]) or false
end

-- Hide / show ONE element in Edit Mode (overlay + preview / content, like the
-- category filter). Saved account-wide, nothing changes outside Edit Mode.
function GUI:SetMoverHidden(key, hidden)
    if type(key) ~= "string" then return end
    local db = FilterDB()
    hidden = hidden and true or nil
    if db.elements[key] == hidden then return end
    db.elements[key] = hidden
    ApplyFilter()
end

function GUI:IsMoverHidden(key)
    return FilterDB().elements[key] and true or false
end

function GUI:GetHiddenMoverCount()
    return HiddenElementCount()
end

-------------------------------------------------------------------------------
-- Optional elements: movers that only exist while a module setting is on
-- ("Custom position", "Move with GravityUI", "Own position", ...). Modules
-- register them, so the Edit Mode lists them and switches them on / off
-- directly (no searching through option pages):
--   GUI:RegisterOptionalMover({
--       key = "Alerts",                 -- mover key
--       label = "Alerts", desc = "...", -- list text / tooltip
--       category = "UI Styling",        -- optional, default: module folder
--       isEnabled = function() return db.customPosition end,
--       setEnabled = function(on) ... end,   -- the module's own setter (applies live)
--       isAvailable = function() return ok, "Module X is off" end,  -- optional
--       page = "uistyling", tab = nil,  -- options page behind the "Options" button
--   })
-- Callbacks run protected; a failing getter counts as "not available".
-------------------------------------------------------------------------------
local optional, optionalOrder = {}, {}

local function OptCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil end
    return a, b
end

-- available, enabled, reason
local function OptionalState(o)
    local avail, reason = true, nil
    if o.isAvailable then
        local a, r = OptCall(o.isAvailable)
        avail = a and true or false
        if type(r) == "string" then reason = r end
    end
    local on = OptCall(o.isEnabled) and true or false
    return avail, on, reason
end

function GUI:RegisterOptionalMover(def)
    if type(def) ~= "table" or type(def.key) ~= "string" then return end
    local o = optional[def.key]
    if not o then
        o = {}
        optional[def.key] = o
        optionalOrder[#optionalOrder + 1] = o
    end
    for k, v in pairs(def) do o[k] = v end
    o.label = o.label or def.key
    o.category = o.category or DetectGroup(o.label)
    if hiddenHintRefresh then hiddenHintRefresh() end
end

function GUI:GetOptionalMover(key)
    return optional[key]
end

-- switch an optional element on (it appears right away and gets selected) or
-- off (the module puts the frame back to its default position)
function GUI:SetOptionalMoverEnabled(key, on)
    local o = optional[key]
    if not o or InCombatLockdown() then return end
    on = on and true or false
    if on and not (OptionalState(o)) then return end
    OptCall(o.setEnabled, on)
    GUI:NotifySettingsChanged()
    if on then
        -- make sure it is not filtered away
        local db = FilterDB()
        db.elements[key] = nil
        local m = movers[key]
        local g = (m and m.group) or o.category
        if g and db.hidden[g] then
            db.hidden[g] = nil
            db.preset = "custom"
        end
        ApplyFilter()
        -- the module may create / enable the mover a moment later
        local tries = 0
        local function Pick()
            local mm = movers[key]
            if unlocked and mm and not mm.disabled and not IsFiltered(mm) then
                Select(mm)
                if hiddenHintRefresh then hiddenHintRefresh() end
                return
            end
            tries = tries + 1
            if tries < 6 and unlocked then C_Timer.After(0.15, Pick) end
        end
        Pick()
    else
        if selected and selected.key == key then Select(nil) end
        ApplyFilter()
    end
end

function GUI:CreateMover(key, label, width, height, default)
    local m = movers[key]
    if m then return m.holder end
    m = { key = key, label = label or key, default = default or { "CENTER", "CENTER", 0, 0 } }
    m.group, m.folder = DetectGroup(label)
    local holder = CreateFrame("Frame", "GravityUI_Mover_" .. key, UIParent)
    holder:SetSize(width or 100, height or 30)
    holder:SetClampedToScreen(true)
    if holder.SetDontSavePosition then holder:SetDontSavePosition(true) end
    m.holder = holder
    holderOf[holder] = m
    movers[key] = m
    moverOrder[#moverOrder + 1] = m

    CreateOverlay(m)
    if self.db then ApplyPosition(m) end
    if unlocked then ApplyFilter() end
    return holder
end

function GUI:SetMoverSize(key, width, height)
    local m = movers[key]
    if not m then return end
    GUI:RunOOC(function()
        m.holder:SetSize(width, height)
        if panel and selected == m then panel:Refresh() end
    end, "moversize:" .. key)
end

function GUI:GetMover(key)
    return movers[key] and movers[key].holder
end

-- Elements whose width can follow their anchor frame register a resize handler
function GUI:SetMoverResizeHandler(key, fn)
    local m = movers[key]
    if m then
        m.onResize = fn
        if self.db then ApplyPosition(m) end
    end
end

function GUI:SetMoverEnabled(key, enabled)
    local m = movers[key]
    if not m then return end
    m.disabled = not enabled
    if m.overlay then m.overlay:SetShown(unlocked and enabled and not IsFiltered(m)) end
    if not enabled and selected == m then Select(nil) end
    if unlocked and hiddenHintRefresh and IsElementHidden(m) then hiddenHintRefresh() end
end

-- Rename an element (e.g. a user-named bar); updates the overlay and the panel
function GUI:SetMoverLabel(key, label)
    local m = movers[key]
    if not m or not label or m.label == label then return end
    m.label = label
    if m.overlay and m.overlay.label then m.overlay.label:SetText(GUI:Tr(label)) end
    if panel and panel:IsShown() then panel:Refresh() end
end

function GUI:ResetMover(key)
    local m = movers[key]
    if not m then return end
    -- position back to default, the element's layer stays
    local old = GUI.db.profile.movers[key]
    if old and (old.strata or old.level) then
        local pos = U.DeepCopy(Normalize(m.default))
        pos.strata, pos.level = old.strata, old.level
        GUI.db.profile.movers[key] = pos
    else
        GUI.db.profile.movers[key] = nil
    end
    ApplyPosition(m)
    Moved(m)
end

function GUI:ResetAllMovers()
    -- positions back to default, layers (Edit Mode > Layer) stay
    local keep = {}
    for key, pos in pairs(GUI.db.profile.movers) do
        if type(pos) == "table" and (pos.strata or pos.level) then keep[key] = pos end
    end
    wipe(GUI.db.profile.movers)
    for key, old in pairs(keep) do
        local m = movers[key]
        if m then
            local pos = U.DeepCopy(Normalize(m.default))
            pos.strata, pos.level = old.strata, old.level
            GUI.db.profile.movers[key] = pos
        end
    end
    for _, m in ipairs(moverOrder) do
        ApplyPosition(m)
        GUI:Fire("MOVER_MOVED", m.key)
    end
    if panel then panel:Refresh() end
    GUI:NotifySettingsChanged()
end

function GUI:IsUnlocked()
    return unlocked
end

function GUI:ApplyAllMovers()
    for _, m in ipairs(moverOrder) do ApplyPosition(m) end
end


-------------------------------------------------------------------------------
-- Edit Mode panel - attached below the Edit Mode bar.
-- Tabs: "Position" (anchor / offsets) + element tabs registered by the owning
-- module via GUI:SetMoverSettings(key, tabs). Modules pass the SAME builders
-- they use in the options window, so both always edit the same values.
-------------------------------------------------------------------------------
function GUI:SetMoverSettings(key, tabs)
    local m = movers[key]
    if m then m.settingsTabs = tabs end
end

local function MoverItems()
    local out = {}
    for _, m in ipairs(moverOrder) do
        if not m.disabled and not (unlocked and IsFiltered(m)) then out[#out + 1] = { value = m.key, text = m.label } end
    end
    table.sort(out, function(a, b) return a.text < b.text end)
    return out
end

local function PointItems()
    local out = {}
    for _, p in ipairs(GUI.MOVER_POINTS) do out[#out + 1] = { value = p, text = p:sub(1, 1) .. p:sub(2):lower() } end
    return out
end

local function AnchorItemsFor(m)
    return function()
        local out = { { value = "UIParent", text = "Screen" } }
        for _, o in ipairs(moverOrder) do
            local rel = "mover:" .. o.key
            if o ~= m and not o.disabled and not CreatesCycle(m, rel) then
                out[#out + 1] = { value = rel, text = o.label }
            end
        end
        local pos = GetPos(m)
        if pos.rel and pos.rel ~= "UIParent" and pos.rel:sub(1, 6) ~= "mover:" then
            out[#out + 1] = { value = pos.rel, text = pos.rel .. " (custom)" }
        end
        return out
    end
end

-- values shown/entered in Edit Mode are physical pixels
local function Fmt(v)
    return tostring(U.Round((v or 0) / PixelSize()))
end

-- change the anchor while keeping the element where it is on screen
local function Reanchor(m, fn)
    local pos = U.DeepCopy(GetPos(m))
    fn(pos)
    pos.auto = false
    local relFrame = ResolveRel(m, pos)
    local hx, hy = PointXY(m.holder, pos.point)
    local tx, ty = PointXY(relFrame, pos.relPoint)
    if hx and tx then pos.x, pos.y = hx - tx, hy - ty end
    SetPos(m, pos)
    ApplyPosition(m)
    Moved(m)
end

local function Update(m, fn)
    local pos = U.DeepCopy(GetPos(m))
    fn(pos)
    SetPos(m, pos)
    ApplyPosition(m)
    Moved(m)
end

-- "Position" tab for one element
local function PositionTab(m)
    return function(content, width)
        local W = GUI.Widgets
        local L = W:Layout(content, width)

        local S = L:Section("Anchor")
        S:Dropdown("Anchor to", AnchorItemsFor(m),
            function() return GetPos(m).rel or "UIParent" end,
            function(v) Reanchor(m, function(pos) pos.rel = v end) end,
            "Screen or another element. The element stays where it is; the offsets are recalculated.")

        -- custom frame name (frame of another addon)
        local custom = CreateFrame("Frame", nil, S)
        custom:SetSize(206, 24)
        local eb = W:EditBox(custom, nil, 136, function() return "" end, nil)
        eb:SetPoint("LEFT")
        local ph = W:Text(eb.editBox, 11, "textDim")
        ph:SetPoint("LEFT", 8, 0)
        ph:SetText("Frame name…")
        eb.editBox:HookScript("OnTextChanged", function(self) ph:SetShown(self:GetText() == "") end)
        local go = W:Button(custom, "Anchor", 64, 24, function()
            local name = U.Trim(eb.editBox:GetText() or "")
            if name == "" then return end
            if type(_G[name]) ~= "table" or not _G[name].GetRect then
                GUI:Print("Frame not found:", name)
                return
            end
            Reanchor(m, function(pos) pos.rel = name end)
            eb.editBox:SetText("")
        end)
        go:SetPoint("LEFT", eb, "RIGHT", 6, 0)
        S:Custom("Other addon frame", custom, true, "Anchor to any frame by its global name, e.g. a frame of another addon.")

        -- picking a point snaps the element onto it (offsets back to 0), so the
        -- choice is visible right away; fine-tune with X/Y or nudge afterwards
        local function SnapToPoints(fn)
            return function(v)
                Update(m, function(pos) fn(pos, v); pos.x, pos.y, pos.auto = 0, 0, false end)
            end
        end
        S:Dropdown("Point", PointItems,
            function() return GetPos(m).point end,
            SnapToPoints(function(pos, v) pos.point = v end),
            "Point of this element that is attached. The element jumps onto the chosen points (offsets reset to 0).")
        S:Dropdown("Relative point", PointItems,
            function() return GetPos(m).relPoint end,
            SnapToPoints(function(pos, v) pos.relPoint = v end),
            "Point of the anchor frame it attaches to. The element jumps onto the chosen points (offsets reset to 0).")
        local match = S:Toggle("Match anchor width",
            function() return GetPos(m).matchWidth or false end,
            function(v) Update(m, function(pos) pos.matchWidth = v and true or nil end) end,
            "Only for elements that support it (e.g. castbars) while anchored to another frame.")
        S:Button(nil, "Snap below anchor", function()
            if (GetPos(m).rel or "UIParent") == "UIParent" then
                GUI:Print("Choose an \"Anchor to\" frame first.")
                return
            end
            Update(m, function(pos)
                pos.point, pos.relPoint, pos.x, pos.y, pos.auto = "TOP", "BOTTOM", 0, -GUI:Pixel(UIParent) * 4, false
                if m.onResize then pos.matchWidth = true end
            end)
        end)

        S = L:Section("Offset")
        local function Commit(axis)
            return function(text)
                local v = tonumber(text)
                if not v then GUI:NotifySettingsChanged() return end
                Update(m, function(pos) pos[axis] = v * PixelSize(); pos.auto = false end)
            end
        end
        S:Edit("X (pixels)", function() return Fmt(GetPos(m).x) end, Commit("x"))
        S:Edit("Y (pixels)", function() return Fmt(GetPos(m).y) end, Commit("y"))

        local function Step() return GUI:Pixel(UIParent) * (IsShiftKeyDown() and 10 or 1) end
        local nudge = CreateFrame("Frame", nil, S)
        nudge:SetSize(4 * 40 + 3 * 4, 24)
        for i, n in ipairs({ { "<", -1, 0 }, { ">", 1, 0 }, { "^", 0, 1 }, { "v", 0, -1 } }) do
            local b = W:Button(nudge, n[1], 40, 24, function() Nudge(m, n[2] * Step(), n[3] * Step()) end)
            b:SetPoint("LEFT", (i - 1) * 44, 0)
        end
        S:Custom("Nudge", nudge, false, "1 physical pixel per click, 10 with Shift. Arrow keys work too.")

        local tools = CreateFrame("Frame", nil, S)
        tools:SetSize(3 * 80 + 2 * 6, 24)
        local cx = W:Button(tools, "Center X", 80, 24, function()
            Reanchor(m, function(pos) pos.rel, pos.point, pos.relPoint = "UIParent", "CENTER", "CENTER" end)
            Update(m, function(pos) pos.x = 0 end)
        end)
        cx:SetPoint("LEFT")
        local cy = W:Button(tools, "Center Y", 80, 24, function()
            Reanchor(m, function(pos) pos.rel, pos.point, pos.relPoint = "UIParent", "CENTER", "CENTER" end)
            Update(m, function(pos) pos.y = 0 end)
        end)
        cy:SetPoint("LEFT", cx, "RIGHT", 6, 0)
        local rs = W:Button(tools, "Reset", 80, 24, function()
            W:Confirm(("Move \"%s\" back to its default position?"):format(m.label or m.key), function()
                GUI:ResetMover(m.key)
            end)
        end, "danger")
        rs:SetPoint("LEFT", cy, "RIGHT", 6, 0)
        W:SetTooltip(cx, "Center X", "Centers the element horizontally on the screen (anchor: screen center).")
        W:SetTooltip(cy, "Center Y", "Centers the element vertically on the screen (anchor: screen center).")
        W:SetTooltip(rs, "Reset position", "Moves this element back to its default position (asks first). "
            .. "Only this element; its settings and its layer stay.")
        S:Custom(nil, tools, true)

        S = L:Section("Layer")
        S:Dropdown("Frame strata", {
                { value = "", text = "Element default" }, { value = "BACKGROUND", text = "Background" },
                { value = "LOW", text = "Low" }, { value = "MEDIUM", text = "Medium" },
                { value = "HIGH", text = "High" }, { value = "DIALOG", text = "Dialog" },
            },
            function() return (GetLayer(m)) or "" end,
            function(v) local _, l = GetLayer(m); GUI:SetMoverLayer(m.key, v, l) end,
            W.TIP_STRATA .. " Action bars and unit frames are on Medium: Low puts an element below them, High above. "
            .. "Overrides the element's own strata setting. Element default: its own layer again (fully after a /reload).")
        S:Slider("Frame level", 0, 200, 1,
            function() local _, l = GetLayer(m); return l or 0 end,
            function(v) local s = GetLayer(m); GUI:SetMoverLayer(m.key, s, v) end,
            "Order within the same strata: higher is drawn on top. 0 = element default.",
            function(v) return v == 0 and "Default" or tostring(v) end)

        local base = L.Refresh
        function L:Refresh()
            base(self)
            local canMatch = m.onResize and (GetPos(m).rel or "UIParent") ~= "UIParent"
            W:SetEnabled(match, canMatch and true or false)
        end
        return L
    end
end

local PANEL_H, PANEL_EMPTY_H = 520, 44

-- settings area height: as tall as PANEL_H, but never past the screen bottom
local function PanelHeight(p)
    local bar = p:GetParent()
    local bottom = bar and bar:GetBottom()
    if not bottom then return PANEL_H end
    return math.floor(math.max(240, math.min(PANEL_H, bottom - 4 - 8)))
end

local function BuildPanel(bar)
    local W = GUI.Widgets
    local p = CreateFrame("Frame", "GravityUI_EditPanel", bar)
    p:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -4)
    p:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -4)
    p:SetHeight(PANEL_EMPTY_H)
    p:EnableMouse(true)
    GUI:Style(p, "window")

    -- header: element picker + size / anchor info
    local picker = W:Dropdown(p, nil, 230, MoverItems,
        function() return selected and selected.key end,
        function(v) Select(movers[v]) end)
    picker.searchable = true      -- type to find an element
    picker:SetPoint("TOPLEFT", 10, -10)
    -- collapse / expand the settings area (remembered); collapsed = only the
    -- header row, for when you just want to move things around
    local collapse = W:Button(p, "", 92, 22, function()
        GUI.db.global.editPanelCollapsed = not GUI.db.global.editPanelCollapsed
        p.forceRebuild = true
        p:Refresh()
    end)
    collapse:SetPoint("TOPRIGHT", -10, -11)
    -- hide this one element while editing (category filter, per element)
    local hideBtn = W:Button(p, "Hide", 64, 22, function()
        if selected then GUI:SetMoverHidden(selected.key, true) end
    end)
    hideBtn:SetPoint("RIGHT", collapse, "LEFT", -6, 0)
    W:SetTooltip(hideBtn, "Hide in Edit Mode",
        "Hides this element (frame and preview) while editing. The element itself stays unchanged in the game. Show it again under \"Show\" > Elements.")
    -- optional elements: "Custom position" ones switch moving off again,
    -- feature elements (low mana warning, timers ...) switch off completely
    local offBtn = W:Button(p, "Disable moving", 110, 22, function()
        if selected then GUI:SetOptionalMoverEnabled(selected.key, false) end
    end, "danger")
    offBtn:SetPoint("RIGHT", hideBtn, "LEFT", -6, 0)
    offBtn:HookScript("OnEnter", function(self)
        local o = selected and optional[selected.key]
        if not o then return end
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        if o.position then
            GameTooltip:AddLine(GUI:Tr("Disable moving"), 1, 1, 1)
            GameTooltip:AddLine(GUI:Tr("Turns the element's own position off: the frame goes back to its default (Blizzard) position. Enable it again under \"Show\" > Elements."), 0.75, 0.77, 0.8, true)
        else
            GameTooltip:AddLine(GUI:Tr("Turn off"), 1, 1, 1)
            GameTooltip:AddLine(GUI:Tr("Switches %s off (same as its option). Turn it on again under \"Show\" > Elements."):format(GUI:Tr(o.label or "the element")), 0.75, 0.77, 0.8, true)
        end
        GameTooltip:Show()
    end)
    offBtn:HookScript("OnLeave", GameTooltip_Hide)
    offBtn:Hide()
    local info = W:Text(p, 11, "textDim")
    info:SetPoint("LEFT", picker, "RIGHT", 12, 0)
    info:SetPoint("RIGHT", offBtn, "LEFT", -10, 0)
    info:SetJustifyH("RIGHT")

    local empty = W:Text(p, 12, "textDim")
    empty:SetPoint("LEFT", picker, "RIGHT", 12, 0)
    empty:SetText("Click an element on screen or pick it from the list.")

    -- tab bar
    local tabBar = CreateFrame("Frame", nil, p)
    tabBar:SetPoint("TOPLEFT", 6, -42)
    tabBar:SetPoint("TOPRIGHT", -6, -42)
    tabBar:SetHeight(28)
    local tabLine = W:Tex(tabBar, "BACKGROUND")
    tabLine:SetPoint("BOTTOMLEFT")
    tabLine:SetPoint("BOTTOMRIGHT")
    tabLine:SetHeight(1)
    tabLine:SetVertexColor(1, 1, 1, 0.07)
    tabBar.buttons = {}

    local area = CreateFrame("Frame", nil, p)
    area:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", 0, -4)
    area:SetPoint("BOTTOMRIGHT", -6, 6)

    p.cache = {}       -- [moverKey .. ":" .. tabKey] = { scroll, layout }
    p.lastTab = {}     -- [moverKey] = tabKey

    local function TabsFor(m)
        local tabs = { { key = "position", label = "Position", build = PositionTab(m) } }
        for _, t in ipairs(m.settingsTabs or {}) do tabs[#tabs + 1] = t end
        return tabs
    end

    local current   -- holder currently shown

    local function ShowTab(m, tab)
        if current then current.scroll:Hide() end
        local key = m.key .. ":" .. tab.key
        local h = p.cache[key]
        if not h then
            local sf, child = W:ScrollArea(area)
            sf:SetAllPoints(area)
            local w = area:GetWidth()
            if not w or w < 100 then w = p:GetWidth() - 12 end
            child:SetWidth(w)
            h = { scroll = sf }
            local ok, res = pcall(tab.build, child, w - 10)
            if not ok then geterrorhandler()(res) else h.layout = res end
            if res and res.CloseSection then res:CloseSection() end
            p.cache[key] = h
        end
        h.scroll:Show()
        if h.layout and h.layout.Refresh then h.layout:Refresh() end
        current = h
        p.lastTab[m.key] = tab.key
        local r, g, b = T:Accent()
        for _, btn in ipairs(tabBar.buttons) do
            local active = btn:IsShown() and btn.tab.key == tab.key
            btn.line:SetVertexColor(r, g, b, 1)
            btn.line:SetShown(active)
            if active then btn.text:SetTextColor(1, 1, 1) else btn.text:SetTextColor(T:Color("textDim")) end
        end
    end

    local function LayoutTabs(m)
        for _, b in ipairs(tabBar.buttons) do b:Hide() end
        local x, row = 0, 0
        local tabs = TabsFor(m)
        for i, tab in ipairs(tabs) do
            local b = tabBar.buttons[i]
            if not b then
                b = CreateFrame("Button", nil, tabBar)
                b:SetHeight(28)
                b.text = W:Text(b, 12)
                b.text:SetPoint("CENTER", 0, 1)
                b.line = W:Tex(b, "ARTWORK")
                b.line:SetHeight(2)
                b.line:SetPoint("BOTTOMLEFT", 4, 0)
                b.line:SetPoint("BOTTOMRIGHT", -4, 0)
                b:SetScript("OnClick", function(self)
                    PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
                    if selected then ShowTab(selected, self.tab) end
                end)
                tabBar.buttons[i] = b
            end
            b.tab = tab
            b.text:SetText(tab.label)
            b:SetWidth(math.max(64, b.text:GetUnboundedStringWidth() + 24))
            -- too many tabs for one line: wrap into further rows
            local avail = tabBar:GetWidth()
            if not avail or avail < 100 then avail = (p:GetWidth() or 760) - 12 end
            if x > 0 and x + b:GetWidth() > avail then
                x, row = 0, row + 1
            end
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", x, -row * 28)
            b:Show()
            x = x + b:GetWidth() + 2
        end
        tabBar:SetHeight(28 * (row + 1))
        local want = p.lastTab[m.key]
        local tab = tabs[1]
        for _, t in ipairs(tabs) do if t.key == want then tab = t end end
        return tab
    end

    local shownFor
    function p:Refresh()
        picker:Refresh()
        local m = selected
        if not m then
            if current then current.scroll:Hide(); current = nil end
            shownFor = nil
            tabBar:Hide()
            info:Hide()
            collapse:Hide()
            hideBtn:Hide()
            offBtn:Hide()
            empty:Show()
            self:SetHeight(PANEL_EMPTY_H)
            return
        end
        empty:Hide()
        info:Show()
        collapse:Show()
        hideBtn:Show()
        offBtn:SetShown(optional[m.key] ~= nil)
        if optional[m.key] then
            offBtn.text:SetText(optional[m.key].position and "Disable moving" or "Turn off")
        end
        local collapsed = GUI.db.global.editPanelCollapsed
        collapse.text:SetText(collapsed and "Settings +" or "Settings -")
        if collapsed then
            if current then current.scroll:Hide(); current = nil end
            shownFor = nil
            tabBar:Hide()
            self:SetHeight(PANEL_EMPTY_H)
        else
            tabBar:Show()
            self:SetHeight(PanelHeight(self))
        end
        local w, h = m.holder:GetSize()
        local pos = GetPos(m)
        local relText = (pos.rel == "UIParent" or not pos.rel) and GUI:Tr("Screen")
            or (pos.rel:sub(1, 6) == "mover:" and (movers[pos.rel:sub(7)] and GUI:Tr(movers[pos.rel:sub(7)].label) or pos.rel))
            or pos.rel
        info:SetText(("%d × %d   ·   %s → %s %s   ·   X %s  Y %s"):format(w + 0.5, h + 0.5,
            pos.point:lower(), relText, pos.relPoint:lower(), Fmt(pos.x), Fmt(pos.y)))
        if collapsed then return end
        if shownFor ~= m or self.forceRebuild then
            self.forceRebuild = nil
            shownFor = m
            ShowTab(m, LayoutTabs(m))
        elseif current and current.layout and current.layout.Refresh then
            current.layout:Refresh()
        end
    end

    -- values changed anywhere (options window, other tab, drag) -> re-read
    GUI:On("SETTINGS_CHANGED", p, function() if p:IsShown() then p:Refresh() end end)
    return p
end

-------------------------------------------------------------------------------
-- Programmatic positioning (used by module options, e.g. "attach castbar")
-------------------------------------------------------------------------------
function GUI:GetMoverPosition(key)
    local m = movers[key]
    return m and U.DeepCopy(GetPos(m)) or nil
end

function GUI:SetMoverPosition(key, pos)
    local m = movers[key]
    if not m then return end
    SetPos(m, pos)
    ApplyPosition(m)
    Moved(m)
end

-- dragging an element directly, outside Edit Mode (e.g. the waypoint arrow):
-- same snapping and saving as the Edit Mode overlay; not in combat
function GUI:StartMoverDrag(key)
    local m = movers[key]
    if not m or drag or unlocked or InCombatLockdown() then return false end
    return BeginDrag(m)
end

function GUI:StopMoverDrag(key)
    local m = movers[key]
    if not (m and drag and drag.m == m) then return end
    EndDrag()
    if InCombatLockdown() then ApplyPosition(m) return end
    SetPos(m, CapturePosition(m))
    ApplyPosition(m)
    Moved(m)
end

function GUI:AttachMover(key, targetKey, point, relPoint, x, y, matchWidth)
    local m = movers[key]
    if not m or not movers[targetKey] then return end
    local pos = {
        point = point or "TOP", relPoint = relPoint or "BOTTOM",
        rel = "mover:" .. targetKey, x = x or 0, y = y or 0,
        matchWidth = (matchWidth and m.onResize) and true or nil, auto = false,
    }
    if CreatesCycle(m, pos.rel) then return end
    self:SetMoverPosition(key, pos)
end

function GUI:DetachMover(key)
    local m = movers[key]
    if not m then return end
    Reanchor(m, function(pos)
        pos.rel = "UIParent"
        pos.matchWidth = nil
    end)
    local pos = U.DeepCopy(GetPos(m))
    pos.auto = true
    SetPos(m, pos)
end

-------------------------------------------------------------------------------
-- Edit Mode chrome: grid + top bar + key handling
-------------------------------------------------------------------------------
local grid, bar, keyCatcher

local function BuildGrid()
    grid = CreateFrame("Frame", nil, UIParent)
    grid:SetAllPoints(UIParent)
    grid:SetFrameStrata("BACKGROUND")
    grid.lines = {}
    grid:Hide()
end

local function LayoutGrid()
    for _, l in ipairs(grid.lines) do l:Hide() end
    local w, h = UIParent:GetSize()
    local i = 0
    local function Line()
        i = i + 1
        local l = grid.lines[i]
        if not l then
            l = grid:CreateTexture(nil, "BACKGROUND")
            l:SetTexture(GUI.Media.tex.white)
            grid.lines[i] = l
        end
        l:ClearAllPoints()
        l:Show()
        return l
    end
    local px = GUI:Pixel(grid)
    local r, g, b = T:Accent()
    local cx, cy = w / 2, h / 2
    for x = 0, w, GRID_SIZE * 2 do
        for _, xx in ipairs({ cx + x, cx - x }) do
            if xx >= 0 and xx <= w then
                local l = Line()
                l:SetPoint("TOPLEFT", grid, "TOPLEFT", xx, 0)
                l:SetPoint("BOTTOMLEFT", grid, "BOTTOMLEFT", xx, 0)
                l:SetWidth(px)
                if x == 0 then l:SetVertexColor(r, g, b, 0.6) else l:SetVertexColor(1, 1, 1, 0.07) end
            end
        end
    end
    for y = 0, h, GRID_SIZE * 2 do
        for _, yy in ipairs({ cy + y, cy - y }) do
            if yy >= 0 and yy <= h then
                local l = Line()
                l:SetPoint("BOTTOMLEFT", grid, "BOTTOMLEFT", 0, yy)
                l:SetPoint("BOTTOMRIGHT", grid, "BOTTOMRIGHT", 0, yy)
                l:SetHeight(px)
                if y == 0 then l:SetVertexColor(r, g, b, 0.6) else l:SetVertexColor(1, 1, 1, 0.07) end
            end
        end
    end
end

local function BuildBar()
    local W = GUI.Widgets
    bar = CreateFrame("Frame", "GravityUI_EditModeBar", UIParent)
    bar:SetSize(640, 44)
    bar:SetPoint("TOP", 0, -30)
    bar:SetFrameStrata("FULLSCREEN_DIALOG")
    bar:SetClampedToScreen(true)
    bar:EnableMouse(true)
    bar:SetMovable(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", bar.StartMoving)
    bar:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing(); self:SetUserPlaced(false)
        -- the settings area grows/shrinks with the space below the bar
        local p = _G.GravityUI_EditPanel
        if p and p.Refresh and p:IsShown() then p:Refresh() end
    end)
    GUI:Style(bar, "window")

    local logo = bar:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(GUI.Media.tex.logoS)
    logo:SetSize(28, 28)
    logo:SetPoint("LEFT", 10, 0)

    local title = W:AccentText(bar, 14)
    title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    title:SetText("Edit Mode")

    local done = W:Button(bar, "Done", 86, 26, function() GUI:SetUnlocked(false) end, "primary")
    done:SetPoint("RIGHT", -10, 0)

    local snap = W:Toggle(bar, "Snap", function() return GUI.db.global.moverSnap ~= false end,
        function(v) GUI.db.global.moverSnap = v end,
        "Snap to the edges and centers of other elements, the screen edges and center - and to the grid while it is shown. Hold Shift while dragging to place freely.")
    snap:SetPoint("RIGHT", done, "LEFT", -16, 0)

    local gridT = W:Toggle(bar, "Grid", function() return GUI.db.global.moverGrid ~= false end,
        function(v)
            GUI.db.global.moverGrid = v
            grid:SetShown(unlocked and v)
        end)
    gridT:SetPoint("RIGHT", snap, "LEFT", -16, 0)

    -- Show filter: presets + one switch per group, so a full screen stays editable
    local filterPanel
    local showBtn
    local function FilterLabel()
        local db = FilterDB()
        if db.preset and db.preset ~= "custom" then
            for _, p in ipairs(EDIT_PRESETS) do
                if p.key == db.preset then return GUI:Tr("Show: %s"):format(GUI:Tr(p.label)) end
            end
        end
        local any = next(db.hidden) ~= nil
        return any and "Show: Custom" or "Show: All"
    end
    local function GroupsInUse()
        local seen, out = {}, {}
        for _, m in ipairs(moverOrder) do
            if m.group and not seen[m.group] then
                seen[m.group] = 0
                out[#out + 1] = m.group
            end
            if m.group then seen[m.group] = seen[m.group] + 1 end
        end
        table.sort(out, function(a, b) return GUI:Lower(GUI:Tr(a)) < GUI:Lower(GUI:Tr(b)) end)
        return out, seen
    end

    local TAB_H = 32
    local ELEM_W, LIST_H, ROW_H, HEAD_H = 460, 340, 22, 22

    -- "Elements" tab: every registered, active element with its own switch
    -- (category AND element must be on for it to show in Edit Mode)
    local function BuildElementsTab(fp)
        local e = CreateFrame("Frame", nil, fp)
        e:SetPoint("TOPLEFT", 0, -TAB_H)
        e:SetSize(ELEM_W, 66 + LIST_H)
        e.hiddenOnly = false
        e.items = {}

        local search = W:EditBox(e, nil, 170, nil, nil)
        search:SetPoint("TOPLEFT", 12, -6)
        local ph = W:Text(search.editBox, 11, "textDim")
        ph:SetPoint("LEFT", 8, 0)
        ph:SetText("Search…")
        search.editBox:HookScript("OnTextChanged", function(self)
            ph:SetShown((self:GetText() or "") == "")
            e:RefreshList()
        end)
        e.search = search

        local hiddenOnly = W:Toggle(e, "Hidden only", function() return e.hiddenOnly end,
            function(v) e.hiddenOnly = v and true or false; e:RefreshList() end,
            "List only the elements hidden one by one, to show them again quickly.")
        hiddenOnly:SetPoint("LEFT", search, "RIGHT", 14, 0)
        e.hiddenToggle = hiddenOnly

        -- applies to the active elements of the current list (search / "Hidden only")
        local function SetAll(hide)
            local db = FilterDB()
            for _, it in ipairs(e.items) do
                if it.kind == "active" then db.elements[it.key] = hide and true or nil end
            end
            ApplyFilter()
            e:RefreshList()
        end
        local showAll = W:Button(e, "Show all", 90, 22, function() SetAll(false) end)
        showAll:SetPoint("TOPLEFT", 12, -38)
        W:SetTooltip(showAll, "Show all", "Shows every element in the list below (search and \"Hidden only\" apply).")
        local hideAll = W:Button(e, "Hide all", 90, 22, function() SetAll(true) end)
        hideAll:SetPoint("LEFT", showAll, "RIGHT", 6, 0)
        W:SetTooltip(hideAll, "Hide all", "Hides every element in the list below (search and \"Hidden only\" apply).")
        local count = W:Text(e, 11, "textDim")
        count:SetPoint("LEFT", hideAll, "RIGHT", 10, 0)
        count:SetPoint("RIGHT", e, "RIGHT", -12, 0)
        count:SetJustifyH("RIGHT")

        local sf, child = W:ScrollArea(e)
        sf:SetPoint("TOPLEFT", 6, -66)
        sf:SetSize(ELEM_W - 12, LIST_H)
        child:SetWidth(ELEM_W - 12)
        local emptyText = W:Text(child, 12, "textDim")
        emptyText:SetPoint("TOPLEFT", 10, -8)

        -- pooled rows / headers: the list is rebuilt on every keystroke
        local heads, rows = {}, {}
        local function Head(i)
            local h = heads[i]
            if not h then
                h = W:Text(child, 11, "textDim")
                heads[i] = h
            end
            return h
        end
        -- one compact row: [visibility switch] label ........ note [button]
        local function Row(i)
            local r = rows[i]
            if not r then
                r = CreateFrame("Frame", nil, child)
                r:SetSize(ELEM_W - 40, ROW_H)
                r.toggle = W:Toggle(r, nil,
                    function() return not (r and r.key and FilterDB().elements[r.key]) end,
                    function(v) if r and r.key then GUI:SetMoverHidden(r.key, not v) end end)
                r.toggle:SetPoint("LEFT", 0, 0)
                r.btn = W:Button(r, "Enable", 70, 18, function() if r.onClick then r.onClick() end end)
                r.btn:SetPoint("RIGHT", -2, 0)
                r.btn:HookScript("OnEnter", function(self)
                    if not r.tipTitle then return end
                    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:AddLine(GUI:Tr(r.tipTitle), 1, 1, 1)
                    if r.tipText then GameTooltip:AddLine(GUI:Tr(r.tipText), 0.75, 0.77, 0.8, true) end
                    GameTooltip:Show()
                end)
                r.btn:HookScript("OnLeave", GameTooltip_Hide)
                r.note = W:Text(r, 10, "textDim")
                r.note:SetPoint("RIGHT", r.btn, "LEFT", -6, 0)
                r.note:SetJustifyH("RIGHT")
                r.text = W:Text(r, 12)
                r.text:SetPoint("LEFT", 42, 0)
                r.text:SetPoint("RIGHT", r.note, "LEFT", -6, 0)
                rows[i] = r
            end
            return r
        end

        local function OpenPage(o)
            if o.page and GUI.Options and GUI.Options.Open then GUI.Options:Open(o.page, o.tab) end
        end

        -- fill a row for one list item
        local function Fill(r, it)
            local o = it.o
            r.key, r.onClick, r.tipTitle, r.tipText = nil, nil, nil, nil
            r.text:SetText(it.label)
            r.note:SetText("")
            if it.kind == "active" then
                r.key = it.key
                r.toggle:Show()
                r.toggle:Refresh()
                r.text:SetTextColor(T:Color("text"))
                if o then
                    r.btn.text:SetText("Off")
                    r.onClick = function() GUI:SetOptionalMoverEnabled(it.key, false) end
                    if o.position then
                        r.tipTitle, r.tipText = "Disable moving", GUI:Tr("Back to the default position.") .. " " .. GUI:Tr(o.desc or "")
                    else
                        r.tipTitle, r.tipText = "Turn off", (o.desc or "")
                    end
                    r.btn:Show()
                else
                    r.btn:Hide()
                end
                return
            end
            -- optional element that is not active right now
            r.toggle:Hide()
            r.text:SetTextColor(T:Color("textDim"))
            r.tipText = o.desc
            if not it.avail then
                r.note:SetText(it.reason or "Not available")
                r.btn.text:SetText("Options")
                r.tipTitle = o.page and "Open options" or nil
                r.onClick = function() OpenPage(o) end
                r.btn:SetShown(o.page ~= nil)
            elseif it.on then
                r.note:SetText("on, not shown now")
                r.btn.text:SetText("Off")
                r.tipTitle = o.position and "Disable moving" or "Turn off"
                r.onClick = function() GUI:SetOptionalMoverEnabled(it.key, false) end
                r.btn:Show()
            else
                r.btn.text:SetText("Enable")
                r.tipTitle = o.position and GUI:Tr("Move %s with GravityUI"):format(GUI:Tr(it.label)) or GUI:Tr("Turn %s on"):format(GUI:Tr(it.label))
                r.onClick = function() GUI:SetOptionalMoverEnabled(it.key, true) end
                r.btn:Show()
            end
        end

        function e:UpdateCount()
            local n = HiddenElementCount()
            count:SetText(n > 0 and GUI:Tr("%d hidden"):format(n) or "")
        end

        local function Matches(q, label, group)
            if q == "" then return true end
            for _, t in ipairs({ tostring(label), tostring(group or "") }) do
                if GUI:Lower(t):find(q, 1, true) or GUI:Lower(GUI:Tr(t)):find(q, 1, true) then return true end
            end
            return false
        end

        -- items: active elements (visibility switch) + optional elements that
        -- are not active right now (Enable / Options)
        function e:RefreshList()
            local db = FilterDB()
            local q = GUI:Lower(self.search.editBox:GetText() or "")
            q = (q:gsub("^%s+", ""):gsub("%s+$", ""))
            wipe(self.items)
            local stats = {}   -- group -> { n, hidden, optional }
            local function Stat(g)
                local s = stats[g]
                if not s then s = { 0, 0, 0 }; stats[g] = s end
                return s
            end
            for _, m in ipairs(moverOrder) do
                local g = m.group or "Other"
                if not m.disabled and Matches(q, m.label, g) then
                    local hid = db.elements[m.key] and true or false
                    local s = Stat(g)
                    s[1] = s[1] + 1
                    if hid then s[2] = s[2] + 1 end
                    if not self.hiddenOnly or hid then
                        self.items[#self.items + 1] = { kind = "active", key = m.key, label = tostring(m.label),
                                                        group = g, o = optional[m.key] }
                    end
                end
            end
            if not self.hiddenOnly then
                for _, o in ipairs(optionalOrder) do
                    local m = movers[o.key]
                    local g = (m and m.group) or o.category or "Other"
                    if not (m and not m.disabled) and Matches(q, o.label, g) then
                        local avail, on, reason = OptionalState(o)
                        Stat(g)[3] = Stat(g)[3] + 1
                        self.items[#self.items + 1] = { kind = "optional", key = o.key, label = tostring(o.label),
                                                        group = g, o = o, avail = avail, on = on, reason = reason }
                    end
                end
            end
            -- (sorted by the shown, translated names)
            table.sort(self.items, function(a, b)
                if a.group ~= b.group then return GUI:Lower(GUI:Tr(a.group)) < GUI:Lower(GUI:Tr(b.group)) end
                if a.kind ~= b.kind then return a.kind == "active" end
                return GUI:Lower(GUI:Tr(a.label)) < GUI:Lower(GUI:Tr(b.label))
            end)
            for _, h in ipairs(heads) do h:Hide() end
            for _, r in ipairs(rows) do r:Hide(); r.key = nil end
            local y, nh, nr, lastGroup = -4, 0, 0, nil
            for _, it in ipairs(self.items) do
                local g = it.group
                if g ~= lastGroup then
                    lastGroup = g
                    nh = nh + 1
                    local h = Head(nh)
                    local s = stats[g] or { 0, 0, 0 }
                    local parts = { tostring(s[1]) }
                    if s[2] > 0 then parts[#parts + 1] = GUI:Tr("%d hidden"):format(s[2]) end
                    if s[3] > 0 then parts[#parts + 1] = GUI:Tr("%d optional"):format(s[3]) end
                    if db.hidden[g] then parts[#parts + 1] = GUI:Tr("category hidden") end
                    h:ClearAllPoints()
                    h:SetPoint("TOPLEFT", 8, y - 6)
                    h:SetText(GUI:Tr(g) .. "  |cFF808080" .. table.concat(parts, " \194\183 ") .. "|r")
                    h:Show()
                    y = y - HEAD_H
                end
                nr = nr + 1
                local r = Row(nr)
                Fill(r, it)
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", 14, y)
                r:Show()
                y = y - ROW_H
            end
            emptyText:SetText(self.hiddenOnly and "No hidden elements." or "No elements match.")
            emptyText:SetShown(#self.items == 0)
            child:SetHeight(math.max(1, -y + 4))
            if sf.ScrollTo then sf:ScrollTo(sf:GetVerticalScroll() or 0) end
            self:UpdateCount()
        end
        -- module settings changed elsewhere (options window, Enable / Off): re-read
        GUI:On("SETTINGS_CHANGED", e, function() if e:IsVisible() then e:RefreshList() end end)
        e:Hide()
        return e
    end

    local function TabButton(fp, label, key, x)
        local b = CreateFrame("Button", nil, fp)
        b:SetSize(100, 26)
        b:SetPoint("TOPLEFT", x, -4)
        b.text = W:Text(b, 12)
        b.text:SetPoint("CENTER", 0, 1)
        b.text:SetText(label)
        b.line = W:Tex(b, "ARTWORK")
        b.line:SetHeight(2)
        b.line:SetPoint("BOTTOMLEFT", 6, 0)
        b.line:SetPoint("BOTTOMRIGHT", -6, 0)
        b.key = key
        b:SetScript("OnClick", function()
            PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
            fp.tab = key
            fp:Rebuild()
        end)
        return b
    end
    local function BuildFilterPanel()
        filterPanel = CreateFrame("Frame", nil, bar)
        filterPanel:SetFrameStrata("FULLSCREEN_DIALOG")
        filterPanel:SetFrameLevel(bar:GetFrameLevel() + 30)
        filterPanel:EnableMouse(true)
        GUI:Style(filterPanel, "window")
        filterPanel.rows = {}
        filterPanel.tab = "categories"
        filterPanel.tabs = {
            TabButton(filterPanel, "Categories", "categories", 8),
            TabButton(filterPanel, "Elements", "elements", 110),
        }
        local tabLine = W:Tex(filterPanel, "BACKGROUND")
        tabLine:SetPoint("TOPLEFT", 6, -TAB_H + 2)
        tabLine:SetPoint("TOPRIGHT", -6, -TAB_H + 2)
        tabLine:SetHeight(1)
        tabLine:SetVertexColor(1, 1, 1, 0.07)
        function filterPanel:Rebuild()
            for _, r in ipairs(self.rows) do r:Hide() end
            wipe(self.rows)
            local ar, ag, ab = T:Accent()
            for _, tb in ipairs(self.tabs) do
                local active = tb.key == self.tab
                tb.line:SetVertexColor(ar, ag, ab, 1)
                tb.line:SetShown(active)
                if active then tb.text:SetTextColor(1, 1, 1) else tb.text:SetTextColor(T:Color("textDim")) end
            end
            if self.tab == "elements" then
                if self.head then self.head:Hide() end
                if self.sub then self.sub:Hide() end
                self.elements = self.elements or BuildElementsTab(self)
                self.elements:Show()
                self.elements:RefreshList()
                self:SetSize(ELEM_W, TAB_H + 66 + LIST_H + 8)
                showBtn.text:SetText(FilterLabel())
                return
            end
            if self.elements then self.elements:Hide() end
            local db = FilterDB()
            local y = -10 - TAB_H
            local head = self.head or W:Text(self, 11, "textDim")
            self.head = head
            head:Show()
            head:SetPoint("TOPLEFT", 12, y)
            head:SetText("Presets")
            y = y - 18
            local x = 12
            for _, p in ipairs(EDIT_PRESETS) do
                local b = W:Button(self, p.label, 96, 22, function()
                    wipe(db.hidden)
                    if p.groups then
                        local keep = {}
                        for _, g in ipairs(p.groups) do keep[g] = true end
                        for _, g in ipairs((GroupsInUse())) do
                            if not keep[g] then db.hidden[g] = true end
                        end
                    end
                    db.preset = p.key
                    ApplyFilter()
                    self:Rebuild()
                end, (db.preset == p.key or (p.key == "all" and not db.preset and next(db.hidden) == nil)) and "primary" or nil)
                b:SetPoint("TOPLEFT", x, y)
                self.rows[#self.rows + 1] = b
                x = x + 100
            end
            y = y - 32
            local sub = self.sub or W:Text(self, 11, "textDim")
            self.sub = sub
            sub:Show()
            sub:SetPoint("TOPLEFT", 12, y)
            sub:SetText("Elements")
            y = y - 20
            local groups, counts = GroupsInUse()
            local colW = 200
            for i, g in ipairs(groups) do
                local col = (i - 1) % 2
                local row = math.floor((i - 1) / 2)
                local t = W:Toggle(self, ("%s  |cFF808080(%d)|r"):format(GUI:Tr(g), counts[g] or 0),
                    function() return not db.hidden[g] end,
                    function(v)
                        db.hidden[g] = (not v) or nil
                        db.preset = "custom"
                        ApplyFilter()
                        showBtn.text:SetText(FilterLabel())
                    end)
                t:SetPoint("TOPLEFT", 12 + col * colW, y - row * 26)
                self.rows[#self.rows + 1] = t
            end
            local rows = math.ceil(#groups / 2)
            self:SetSize(math.max(420, 24 + 2 * colW), -y + rows * 26 + 12)
            showBtn.text:SetText(FilterLabel())
        end
        filterPanel:Hide()
    end
    local function OpenFilter(tab, hiddenOnly)
        if not filterPanel then BuildFilterPanel() end
        if tab then filterPanel.tab = tab end
        if tab == "elements" and hiddenOnly ~= nil then
            filterPanel.elements = filterPanel.elements or BuildElementsTab(filterPanel)
            filterPanel.elements.hiddenOnly = hiddenOnly and true or false
            filterPanel.elements.hiddenToggle:Refresh()
        end
        filterPanel:ClearAllPoints()
        filterPanel:SetPoint("TOPRIGHT", showBtn, "BOTTOMRIGHT", 0, -6)
        filterPanel:Rebuild()
        filterPanel:Show()
    end
    showBtn = W:Button(bar, "Show: All", 132, 26, function()
        if filterPanel and filterPanel:IsShown() then filterPanel:Hide() return end
        OpenFilter()
    end)
    showBtn:SetPoint("RIGHT", gridT, "LEFT", -16, 0)
    W:SetTooltip(showBtn, "Show elements", "Hide groups of elements or single elements while editing (e.g. only the combat HUD). Nothing changes outside Edit Mode.")

    -- "N hidden": elements hidden one by one; click lists them to show them again
    local hint = W:Button(bar, "Hidden", 76, 22, function() OpenFilter("elements", true) end)
    hint:SetPoint("RIGHT", showBtn, "LEFT", -8, 0)
    W:SetTooltip(hint, "Hidden elements", "Elements hidden one by one in Edit Mode. Click to list them and show them again.")
    hint:Hide()
    hiddenHintRefresh = function()
        local n = HiddenElementCount()
        hint.text:SetText(GUI:Tr("%d hidden"):format(n))
        hint:SetShown(n > 0)
        showBtn.text:SetText(FilterLabel())
        if filterPanel and filterPanel:IsShown() and filterPanel.tab == "elements" and filterPanel.elements then
            filterPanel.elements:RefreshList()
        end
    end
    bar:HookScript("OnShow", function()
        showBtn.text:SetText(FilterLabel())
        hiddenHintRefresh()
    end)
    bar:HookScript("OnHide", function() if filterPanel then filterPanel:Hide() end end)
    W:SetTooltip(bar, "Edit Mode", "Drag the bar to move this window.")
    bar:Hide()

    panel = BuildPanel(bar)

    -- Arrow keys nudge the selected element by one physical pixel
    keyCatcher = CreateFrame("Frame", nil, bar)
    keyCatcher:EnableKeyboard(true)
    keyCatcher:SetPropagateKeyboardInput(true)
    keyCatcher:SetScript("OnKeyDown", function(self, key)
        if InCombatLockdown() then return end
        if GetCurrentKeyBoardFocus() then
            self:SetPropagateKeyboardInput(true)
            return
        end
        local step = GUI:Pixel(UIParent) * (IsShiftKeyDown() and 10 or 1)
        local d = ({ UP = { 0, step }, DOWN = { 0, -step }, LEFT = { -step, 0 }, RIGHT = { step, 0 } })[key]
        if d and selected then
            self:SetPropagateKeyboardInput(false)
            Nudge(selected, d[1], d[2])
        elseif key == "ESCAPE" then
            self:SetPropagateKeyboardInput(false)
            GUI:SetUnlocked(false)
        else
            self:SetPropagateKeyboardInput(true)
        end
    end)
end

function GUI:SetUnlocked(state)
    if state and InCombatLockdown() then
        self:Print("Edit Mode is not available in combat.")
        return
    end
    if not grid then BuildGrid() end
    if not bar then BuildBar() end
    -- leaving Edit Mode while dragging: keep where the element is right now
    if not state and drag then
        local m = drag.m
        if EndDrag() and not InCombatLockdown() then
            SetPos(m, CapturePosition(m))
            Moved(m)
        end
        ApplyPosition(m)
    end
    unlocked = state and true or false
    if unlocked then LayoutGrid() end
    grid:SetShown(unlocked and self.db.global.moverGrid ~= false)
    bar:SetShown(unlocked)
    if unlocked then
        ApplyFilter()
        for _, m in ipairs(moverOrder) do
            if m.overlay then UpdateOverlayColors(m) end
        end
    else
        for _, m in ipairs(moverOrder) do
            if m.overlay then m.overlay:Hide() end
        end
        -- filter only applies in Edit Mode: restore every faded alpha BEFORE the
        -- modules hear UNLOCK_CHANGED (they hide their previews in the same frame)
        RefreshContent()
    end
    if not unlocked then Select(nil) else panel:Refresh() end
    self:Fire("UNLOCK_CHANGED", unlocked)
    if unlocked then
        -- previews built in reaction to UNLOCK_CHANGED: catch them right away
        RefreshContent()
        QueueRefreshContent(0.5)
    end
end

function GUI:ToggleUnlocked()
    self:SetUnlocked(not unlocked)
end

-- Leave Edit Mode automatically when combat starts
GUI:RegisterEvent("PLAYER_REGEN_DISABLED", movers, function()
    if unlocked then GUI:SetUnlocked(false) end
end)

-- Frames of other addons may appear later: retry pending custom anchors
GUI:RegisterEvent("PLAYER_ENTERING_WORLD", moverOrder, function()
    C_Timer.After(2, function()
        for _, m in ipairs(moverOrder) do
            if m.pendingRel then
                m.pendingRel = nil
                ApplyPosition(m)
            end
        end
    end)
end)

GUI:On("PROFILE_CHANGED", movers, function() GUI:ApplyAllMovers() end)

-- UI scale / resolution changed: saved offsets were on the old pixel grid.
-- Re-snap them to the new one (moves by less than one pixel) and re-apply.
GUI:On("PIXEL_SCALE_CHANGED", movers, function()
    if not GUI.db then return end
    local stored = GUI.db.profile.movers
    for _, m in ipairs(moverOrder) do
        local pos = stored[m.key]
        if pos and pos.point then SetPos(m, pos) end
        ApplyPosition(m)
    end
    if panel and panel:IsShown() then panel:Refresh() end
end)
GUI:On("THEME_CHANGED", movers, function()
    for _, m in ipairs(moverOrder) do
        if m.overlay then UpdateOverlayColors(m) end
    end
    if unlocked and grid then LayoutGrid() end
end)
