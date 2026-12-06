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
local SNAP_DIST = 8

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
                if not m.sizeHooked or m.sizeHooked ~= relFrame then
                    m.sizeHooked = relFrame
                    relFrame:HookScript("OnSizeChanged", function(rf)
                        local p = GetPos(m)
                        if p.matchWidth and m.onResize and m.sizeHooked == rf then
                            local nw = rf:GetWidth()
                            if nw and nw > 1 then m.onResize(U.Round(nw)) end
                        end
                    end)
                end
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
-- Magnetic snapping (applied on drop)
-------------------------------------------------------------------------------
local function Edges(frame)
    local l, b, w, h = frame:GetRect()
    if not l then return nil end
    local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    l, b, w, h = l * s, b * s, w * s, h * s
    return { l, l + w / 2, l + w }, { b, b + h / 2, b + h }
end

local function SnapDelta(m)
    local xs, ys = Edges(m.holder)
    if not xs then return 0, 0 end
    local uw, uh = UIParent:GetSize()
    local candX, candY = { 0, uw / 2, uw }, { 0, uh / 2, uh }
    for _, o in ipairs(moverOrder) do
        if o ~= m and not o.disabled and o.holder:IsShown() then
            local ox, oy = Edges(o.holder)
            if ox then
                for i = 1, 3 do candX[#candX + 1] = ox[i]; candY[#candY + 1] = oy[i] end
            end
        end
    end
    local bestX, bestY = SNAP_DIST + 1, SNAP_DIST + 1
    local dx, dy = 0, 0
    for _, v in ipairs(xs) do
        for _, c in ipairs(candX) do
            local d = c - v
            if math.abs(d) < math.abs(bestX) then bestX, dx = d, d end
        end
    end
    for _, v in ipairs(ys) do
        for _, c in ipairs(candY) do
            local d = c - v
            if math.abs(d) < math.abs(bestY) then bestY, dy = d, d end
        end
    end
    if math.abs(bestX) > SNAP_DIST then dx = 0 end
    if math.abs(bestY) > SNAP_DIST then dy = 0 end
    return dx, dy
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

local function CreateOverlay(m)
    local o = CreateFrame("Button", nil, m.holder)
    o:SetAllPoints(m.holder)
    o:SetFrameStrata("DIALOG")
    o:SetFrameLevel(100)
    o:RegisterForClicks("AnyUp")
    o:RegisterForDrag("LeftButton")
    GUI:CreateBackdrop(o)

    local label = o:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(label, 11, "OUTLINE")
    label:SetPoint("CENTER")
    label:SetText(m.label)
    o.label = label

    o:SetScript("OnDragStart", function()
        if InCombatLockdown() then return end
        Select(m)
        m.holder:SetMovable(true)
        m.holder:StartMoving()
    end)
    o:SetScript("OnDragStop", function()
        m.holder:StopMovingOrSizing()
        m.holder:SetUserPlaced(false)
        local pos = CapturePosition(m)
        if GUI.db.global.moverSnap ~= false then
            local dx, dy = SnapDelta(m)
            pos.x, pos.y = pos.x + dx, pos.y + dy
        end
        SetPos(m, pos)
        ApplyPosition(m)
        Moved(m)
    end)
    o:SetScript("OnClick", function() Select(m) end)
    o:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(m.label, 1, 1, 1)
        GameTooltip:AddLine("Click: select  ·  Drag: move", 0.7, 0.7, 0.7)
        GameTooltip:AddLine("Arrow keys: 1 pixel  ·  Shift: 10 pixels", 0.7, 0.7, 0.7)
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
    Extras = "Extras", QualityOfLife = "Quality of Life",
}
local function DetectGroup(label)
    if type(label) == "string" and label:find("^Resources:") then return "Resources" end
    local stack = debugstack and debugstack(3, 2, 0) or ""
    local folder = stack:match("Modules[/\\]([%w_]+)[/\\]")
    return (folder and (GROUP_OF_FOLDER[folder] or folder)) or "Other"
end

local EDIT_PRESETS = {
    { key = "all",    label = "All" },
    { key = "combat", label = "Combat HUD", groups = { "Unit Frames", "Action Bars", "Cooldown Manager", "Resources", "Skyriding", "Combat Alerts", "Extras" } },
    { key = "group",  label = "Group & Raid", groups = { "Party & Raid", "Buff Reminder", "World Marks", "Mythic+", "Damage Meter", "Group Trackers" } },
    { key = "info",   label = "Info & Map", groups = { "Minimap", "Data Panels", "Quest Tracker", "Buffs & Debuffs", "Chat", "Tooltip", "Mail", "Bags", "AFK Screen", "UI Styling", "Other" } },
}

local function FilterDB()
    local g = GUI.db and GUI.db.global
    if not g then return { hidden = {} } end
    g.editFilter = g.editFilter or { hidden = {} }
    g.editFilter.hidden = g.editFilter.hidden or {}
    return g.editFilter
end

local function IsFiltered(m)
    return m and m.group and FilterDB().hidden[m.group] and true or false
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

-- overlays of filtered elements are hidden, their content faded out (see
-- above); modules with own preview logic react to EDITMODE_FILTER_CHANGED.
-- Everything returns on Done.
local function ApplyFilter()
    for _, m in ipairs(moverOrder) do
        if m.overlay then m.overlay:SetShown(unlocked and not m.disabled and not IsFiltered(m)) end
    end
    if selected and IsFiltered(selected) then Select(nil) end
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

function GUI:CreateMover(key, label, width, height, default)
    local m = movers[key]
    if m then return m.holder end
    m = { key = key, label = label or key, default = default or { "CENTER", "CENTER", 0, 0 } }
    m.group = DetectGroup(label)
    local holder = CreateFrame("Frame", "GravityUIv2_Mover_" .. key, UIParent)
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
end

-- Rename an element (e.g. a user-named bar); updates the overlay and the panel
function GUI:SetMoverLabel(key, label)
    local m = movers[key]
    if not m or not label or m.label == label then return end
    m.label = label
    if m.overlay and m.overlay.label then m.overlay.label:SetText(label) end
    if panel and panel:IsShown() then panel:Refresh() end
end

function GUI:ResetMover(key)
    local m = movers[key]
    if not m then return end
    GUI.db.profile.movers[key] = nil
    ApplyPosition(m)
    Moved(m)
end

function GUI:ResetAllMovers()
    wipe(GUI.db.profile.movers)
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
        local rs = W:Button(tools, "Reset", 80, 24, function() GUI:ResetMover(m.key) end, "danger")
        rs:SetPoint("LEFT", cy, "RIGHT", 6, 0)
        S:Custom(nil, tools, true)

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
    local p = CreateFrame("Frame", "GravityUIv2_EditPanel", bar)
    p:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -4)
    p:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -4)
    p:SetHeight(PANEL_EMPTY_H)
    p:EnableMouse(true)
    GUI:Style(p, "window")

    -- header: element picker + size / anchor info
    local picker = W:Dropdown(p, nil, 230, MoverItems,
        function() return selected and selected.key end,
        function(v) Select(movers[v]) end)
    picker:SetPoint("TOPLEFT", 10, -10)
    -- collapse / expand the settings area (remembered); collapsed = only the
    -- header row, for when you just want to move things around
    local collapse = W:Button(p, "", 92, 22, function()
        GUI.db.global.editPanelCollapsed = not GUI.db.global.editPanelCollapsed
        p.forceRebuild = true
        p:Refresh()
    end)
    collapse:SetPoint("TOPRIGHT", -10, -11)
    local info = W:Text(p, 11, "textDim")
    info:SetPoint("LEFT", picker, "RIGHT", 12, 0)
    info:SetPoint("RIGHT", collapse, "LEFT", -10, 0)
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
            empty:Show()
            self:SetHeight(PANEL_EMPTY_H)
            return
        end
        empty:Hide()
        info:Show()
        collapse:Show()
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
        local relText = (pos.rel == "UIParent" or not pos.rel) and "Screen"
            or (pos.rel:sub(1, 6) == "mover:" and (movers[pos.rel:sub(7)] and movers[pos.rel:sub(7)].label or pos.rel))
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
    bar = CreateFrame("Frame", "GravityUIv2_EditModeBar", UIParent)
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
        local p = _G.GravityUIv2_EditPanel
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
        function(v) GUI.db.global.moverSnap = v end, "Snap to other elements and the screen center when dropping.")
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
                if p.key == db.preset then return "Show: " .. p.label end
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
        table.sort(out)
        return out, seen
    end
    local function BuildFilterPanel()
        filterPanel = CreateFrame("Frame", nil, bar)
        filterPanel:SetFrameStrata("FULLSCREEN_DIALOG")
        filterPanel:SetFrameLevel(bar:GetFrameLevel() + 30)
        filterPanel:EnableMouse(true)
        GUI:Style(filterPanel, "window")
        filterPanel.rows = {}
        function filterPanel:Rebuild()
            for _, r in ipairs(self.rows) do r:Hide() end
            wipe(self.rows)
            local db = FilterDB()
            local y = -10
            local head = self.head or W:Text(self, 11, "textDim")
            self.head = head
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
            sub:SetPoint("TOPLEFT", 12, y)
            sub:SetText("Elements")
            y = y - 20
            local groups, counts = GroupsInUse()
            local colW = 200
            for i, g in ipairs(groups) do
                local col = (i - 1) % 2
                local row = math.floor((i - 1) / 2)
                local t = W:Toggle(self, ("%s  |cFF808080(%d)|r"):format(g, counts[g] or 0),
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
    showBtn = W:Button(bar, "Show: All", 132, 26, function()
        if not filterPanel then BuildFilterPanel() end
        if filterPanel:IsShown() then filterPanel:Hide() return end
        filterPanel:ClearAllPoints()
        filterPanel:SetPoint("TOPRIGHT", showBtn, "BOTTOMRIGHT", 0, -6)
        filterPanel:Rebuild()
        filterPanel:Show()
    end)
    showBtn:SetPoint("RIGHT", gridT, "LEFT", -16, 0)
    W:SetTooltip(showBtn, "Show elements", "Hide groups of elements while editing (e.g. only the combat HUD). Nothing changes outside Edit Mode.")
    bar:HookScript("OnShow", function() showBtn.text:SetText(FilterLabel()) end)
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
