-------------------------------------------------------------------------------
-- GravityUI - Minimap: Icon Catcher (detection + capture)
--
-- Sources (all merged, deduplicated per frame):
--   1. LibDBIcon-1.0: lib.objects + the "LibDBIcon_IconCreated" callback. The
--      library is looked up lazily (GravityUI does not embed it; addons that
--      load after us bring it) and re-checked on every ADDON_LOADED.
--   2. Child scan of Minimap, MinimapBackdrop and MinimapCluster with sane
--      filters (mouse-enabled button-like frame, 14-72 px, has an icon
--      texture, not Blizzard, not a map pin, not protected, not ours).
--   3. Manual include list (global frame names, case-insensitive).
--   4. Optional: Addon Compartment entries as proxy buttons (addons that
--      only register a compartment entry).
--   5. Our own GravityUI button.
-- Timing: module enable, PLAYER_ENTERING_WORLD (+1 s, +5 s), ADDON_LOADED
-- (debounced), the LibDBIcon callback and a light poll that only rescans
-- when the child count of the minimap frames changes.
--
-- Capture never replaces methods of the button. It is moved with base widget
-- methods; post-hooks (hooksecurefunc) on SetPoint / ClearAllPoints /
-- SetParent / SetAlpha put it back when its owner re-anchors it, guarded by a
-- per-button busy flag in a weak side table. Visibility is never fought: the
-- drawer itself hides / shows its buttons, a button its owner hides simply
-- drops out of the layout. Release restores parent, points, scale, strata,
-- level and look.
-------------------------------------------------------------------------------
local _, GUI = ...
local MM = GUI:GetModule("Minimap")
local U = GUI.Utils

local CALLBACK_OWNER = "GravityUI_MinimapCatcher"

local known = U.WeakTable()    -- frame -> entry { id, label, source, ldb }
local caught = U.WeakTable()   -- frame -> true (currently in the drawer / row)
MM.catcherKnown, MM.catcherCaught = known, caught

local function CDB() return MM.db.catcher end

-------------------------------------------------------------------------------
-- Filters
-------------------------------------------------------------------------------
-- Blizzard children of the minimap frames that are never addon buttons
local BLIZZARD_NAMES = {
    MinimapBackdrop = true, MinimapCompassTexture = true, MinimapZoomIn = true, MinimapZoomOut = true,
    GameTimeFrame = true, TimeManagerClockButton = true, ExpansionLandingPageMinimapButton = true,
    AddonCompartmentFrame = true, QueueStatusButton = true, MiniMapMailFrame = true, MiniMapTracking = true,
    MiniMapInstanceDifficulty = true, GuildInstanceDifficulty = true, MiniMapChallengeMode = true,
    MinimapZoneTextButton = true, HybridMinimap = true, MinimapCluster = true, Minimap = true,
}

-- map pins / POIs drawn by other addons (never buttons)
local PIN_PATTERNS = { "Pin", "^HandyNotes", "^GatherMate", "^TomTom", "^Questie", "^HereBeDragons", "^HBD",
                       "Waypoint", "^Routes", "^Gatherer", "Node%d", "POI", "Blip", "Arrow", "^RareScanner" }

local NAME_PREFIXES = { "^LibDBIcon10_", "^Lib_GPI_Minimap_", "^LDB_" }
local NAME_SUFFIXES = { "_MinimapButton$", "MinimapButton$", "Minimap_Button$", "MiniMapButton$", "_Minimap$",
                        "MinimapIcon$", "Button$" }

local function IsPin(name)
    for _, p in ipairs(PIN_PATTERNS) do
        if name:find(p) then return true end
    end
    return false
end

local function Label(name)
    if not name or name == "" then return "?" end
    local s = name
    for _, p in ipairs(NAME_PREFIXES) do s = s:gsub(p, "") end
    for _, p in ipairs(NAME_SUFFIXES) do
        local t = s:gsub(p, "")
        if t ~= "" then s = t end
    end
    s = s:gsub("_", " ")
    return s ~= "" and s or name
end
MM.CatcherLabel = Label

-- frames we place ourselves (Blizzard elements)
-- GetScript errors for handlers a widget type does not have: ask HasScript first
local function Script(f, name)
    if f.HasScript and not f:HasScript(name) then return nil end
    return f:GetScript(name)
end

local function IsBlizzardElement(f)
    for _, def in ipairs(MM.ELEMENTS or {}) do
        if def.get() == f or (def.partner and def.partner() == f) then return true end
    end
    local c = _G.MinimapCluster
    if c then
        for _, k in ipairs({ "MinimapContainer", "BorderTop", "ZoneTextButton", "Tracking", "IndicatorFrame",
                             "InstanceDifficulty", "Selection", "PlayerCoords", "GamepadButtons", "GamepadHudBackground" }) do
            if c[k] == f then return true end
        end
    end
    -- 12.x: event link button on the backdrop (Blizzard positions it itself)
    local bd = _G.MinimapBackdrop
    if bd and bd.ExternalEventURLButton == f then return true end
    if f == Minimap.ZoomHitArea then return true end
    return false
end

local function HasIcon(f)
    if f.icon or f.Icon then return true end
    for _, r in ipairs({ f:GetRegions() }) do
        if r.IsObjectType and r:IsObjectType("Texture") and r:IsShown() then
            local tex = r:GetTexture()
            local atlas = r.GetAtlas and r:GetAtlas()
            if tex or atlas then return true end
        end
    end
    return false
end

local function IsCandidate(f)
    if not f or MM.own[f] or known[f] then return false end
    if f.IsForbidden and f:IsForbidden() then return false end
    if f.IsProtected and f:IsProtected() then return false end
    local name = f:GetName()
    if name then
        if BLIZZARD_NAMES[name] or name:find("^GravityUI") or IsPin(name) then return false end
        -- numbered frames are pins / pooled widgets (LibDBIcon names never end in a number)
        if name:find("%d$") and not name:find("^LibDBIcon10_") then return false end
    end
    if IsBlizzardElement(f) then return false end
    local isButton = f:IsObjectType("Button")
    local onClick = Script(f, "OnClick")
    local clickable = isButton or onClick or Script(f, "OnMouseUp") or Script(f, "OnMouseDown")
    if not clickable then return false end
    if f.IsMouseEnabled and not f:IsMouseEnabled() then return false end
    local w, h = f:GetSize()
    if not (w and h) or w < 14 or h < 14 or w > 72 or h > 72 then return false end
    if not name and not (isButton and onClick and w >= 20) then return false end
    return HasIcon(f)
end

-------------------------------------------------------------------------------
-- LibDBIcon
-------------------------------------------------------------------------------
local ldbHooked
local function LDB()
    local ls = rawget(_G, "LibStub")
    if not ls then return nil end
    local ok, lib = pcall(ls, "LibDBIcon-1.0", true)
    return ok and lib or nil
end
MM.LibDBIcon = LDB

function MM:HookLDB()
    local lib = LDB()
    if not lib or ldbHooked == lib then return lib end
    ldbHooked = lib
    if lib.RegisterCallback then
        lib.RegisterCallback(CALLBACK_OWNER, "LibDBIcon_IconCreated", function(_, button, name)
            if not (MM.isSetup and CDB().enabled) then return end
            MM:Consider(button, "ldb", name)
            MM:ApplyCatches()
        end)
    end
    return lib
end

-- buttons still on the map follow a shape change (only the ones not caught)
function MM:RefreshLibButtons()
    local lib = LDB()
    if not (lib and lib.objects and lib.Refresh) then return end
    for name, btn in pairs(lib.objects) do
        if not caught[btn] then pcall(lib.Refresh, lib, name) end
    end
end

-------------------------------------------------------------------------------
-- Registry
-------------------------------------------------------------------------------
function MM:Consider(f, source, name)
    if not f or type(f) ~= "table" or not f.GetObjectType then return end
    if f.IsForbidden and f:IsForbidden() then return end
    local e = known[f]
    if e then
        if source == "ldb" and not e.ldb then e.ldb, e.source = name, "ldb" end
        return e
    end
    local gname = f:GetName()
    local id = gname or (name and ("ldb:" .. name)) or tostring(f)
    e = { id = id, label = (source == "ldb" and name) or Label(gname or name), source = source, ldb = (source == "ldb") and name or nil }
    known[f] = e
    return e
end

-- comma separated names -> frames (exact first, case-insensitive fallback).
-- The lower-case index walks _G, so it is rebuilt at most every 10 s and
-- only while a name is still unresolved.
local lowerMap, lowerMapTime
local function ResolveName(name, allowRebuild)
    local f = rawget(_G, name)
    if type(f) == "table" and f.GetObjectType then return f end
    local now = GetTime()
    if not lowerMap or (allowRebuild and (now - (lowerMapTime or 0)) > 10) then
        lowerMap, lowerMapTime = {}, now
        for k, v in pairs(_G) do
            if type(k) == "string" and type(v) == "table" then
                local ok, isFrame = pcall(function() return v.GetObjectType ~= nil and v.SetPoint ~= nil end)
                if ok and isFrame then lowerMap[k:lower()] = k end
            end
        end
    end
    local real = lowerMap[name:lower()]
    f = real and rawget(_G, real)
    if type(f) == "table" and f.GetObjectType then return f end
    return nil
end

function MM:IncludeNames()
    local out = {}
    for part in (CDB().include or ""):gmatch("[^,;]+") do
        local n = U.Trim(part)
        if n ~= "" then out[#out + 1] = n end
    end
    return out
end

local childCounts = {}
local function ScanParents()
    local c = _G.MinimapCluster
    return { Minimap, _G.MinimapBackdrop, c, c and c.MinimapContainer }
end

function MM:ScanButtons()
    local cfg = CDB()
    -- 1. LibDBIcon
    local lib = self:HookLDB()
    if lib and type(lib.objects) == "table" then
        for name, btn in pairs(lib.objects) do self:Consider(btn, "ldb", name) end
    end
    -- 2. children of the minimap frames
    if cfg.scanChildren then
        for i, parent in ipairs(ScanParents()) do
            if parent and parent.GetChildren then
                childCounts[i] = parent:GetNumChildren()
                for _, child in ipairs({ parent:GetChildren() }) do
                    if IsCandidate(child) then self:Consider(child, "child") end
                end
            end
        end
    end
    -- 3. include list
    local rebuild = true
    self.unresolved = false
    for _, n in ipairs(self:IncludeNames()) do
        local f = ResolveName(n, rebuild)
        rebuild = false
        if f and not MM.own[f] and not (f.IsProtected and f:IsProtected()) then
            local e = self:Consider(f, "include")
            if e then e.included = true end
        elseif not f then
            self.unresolved = true
        end
    end
    -- 4. Addon Compartment entries
    if self.SyncCompartment then self:SyncCompartment() end
    -- 5. own button (+ drawer buttons of other modules, Drawer.lua)
    if self.EnsureOwnButton then self:EnsureOwnButton() end
    if self.EnsureExtraButtons then self:EnsureExtraButtons() end
end

-- cheap poll: rescan only when something new was parented to the map frames
local function ChildCountsChanged()
    if not CDB().scanChildren then return false end   -- counts are only taken while scanning children
    for i, parent in ipairs(ScanParents()) do
        if parent and parent.GetNumChildren and parent:GetNumChildren() ~= childCounts[i] then return true end
    end
    return false
end

function MM:QueueScan(delay)
    MM.Later("catcher-scan", function()
        if not (MM.isSetup and CDB().enabled) then return end
        MM:ScanButtons()
        MM:ApplyCatches()
    end, delay or 0.5)
end

-------------------------------------------------------------------------------
-- Should a known frame be in the drawer?
-------------------------------------------------------------------------------
function MM:WantCaught(f, e)
    local cfg = CDB()
    if not cfg.enabled then return false end
    if e.source == "blizzard" then return self:WantBlizzardCaught(e.element) end
    if cfg.ignore[e.id] then return false end
    if e.source == "own" then
        -- drawer buttons of other modules decide themselves (MM:RegisterDrawerButton)
        if e.want then
            local ok, v = pcall(e.want)
            return (ok and v) and true or false
        end
        return cfg.ownButton and true or false
    end
    if e.source == "compartment" then return cfg.compartment and true or false end
    if e.source == "child" and not cfg.scanChildren and not e.included then return false end
    if e.source == "include" or e.included then
        local still = false
        for _, n in ipairs(self:IncludeNames()) do
            if n:lower() == (f:GetName() or ""):lower() then still = true end
        end
        if not still and e.source == "include" then return false end
    end
    return true
end

-------------------------------------------------------------------------------
-- Blizzard buttons that may live in the drawer (only the expansion button /
-- Omnium Folio): moved with base methods like every element, never hidden;
-- Blizzard keeps showing / hiding it. Off -> it goes back onto the map.
-------------------------------------------------------------------------------
function MM:WantBlizzardCaught(key)
    local el = self.db.elements[key]
    return (self.isSetup and CDB().enabled and el and el.show and el.catch) and true or false
end

function MM:HandToCatcher(key, f)
    local e = self:Consider(f, "blizzard")
    if not e then return end
    e.element, e.id = key, f:GetName() or key
    local def = self.ELEMENT_LOOKUP and self.ELEMENT_LOOKUP[key]
    e.label = def and def.label or key
    self:Catch(f, e)
    self:QueueLayout()
end

-------------------------------------------------------------------------------
-- Capture / release
-------------------------------------------------------------------------------
local function SavePoints(f)
    local pts = {}
    for i = 1, (f:GetNumPoints() or 0) do
        local p, rel, rp, x, y = f:GetPoint(i)
        pts[i] = { p, rel, rp, x, y }
    end
    return pts
end

-- container + slot the layout assigned (Drawer.lua)
local function Reanchor(f)
    local fd = MM:FD(f)
    local slot = fd.slot
    local B = MM:Base()
    fd.busy = true
    if slot and slot.parent then
        if f:GetParent() ~= slot.parent then B.SetParent(f, slot.parent) end
        B.ClearAllPoints(f)
        B.SetPoint(f, slot.point, slot.parent, slot.point, slot.x, slot.y)
    else
        local panel = MM:DrawerPanel()
        if f:GetParent() ~= panel then B.SetParent(f, panel) end
        B.ClearAllPoints(f)
        B.SetPoint(f, "TOPLEFT", panel, "TOPLEFT", 0, 0)
    end
    fd.busy = false
end
MM.CatcherReanchor = Reanchor

local function InstallHooks(f)
    local fd = MM:FD(f)
    if fd.hooked then return end
    fd.hooked = true
    local function Moved(self)
        if caught[self] and not fd.busy then Reanchor(self) end
    end
    hooksecurefunc(f, "SetPoint", Moved)
    hooksecurefunc(f, "ClearAllPoints", Moved)
    hooksecurefunc(f, "SetParent", function(self, parent)
        if caught[self] and not fd.busy and (not fd.slot or parent ~= fd.slot.parent) then Reanchor(self) end
    end)
    -- LibDBIcon "show on mouseover" fades buttons to 0 - inside the drawer they stay visible
    hooksecurefunc(f, "SetAlpha", function(self, a)
        if caught[self] and not fd.busy and type(a) == "number" and a < 1 then
            fd.busy = true
            MM:Base().SetAlpha(self, 1)
            fd.busy = false
        end
    end)
    -- its fade animation bypasses SetAlpha: stop it while caught
    local fade = rawget(f, "fadeOut")
    if type(fade) == "table" and fade.Play then
        hooksecurefunc(fade, "Play", function(anim)
            if caught[f] then
                anim:Stop()
                MM:Base().SetAlpha(f, 1)
            end
        end)
    end
    f:HookScript("OnShow", function(self) if caught[self] then MM:QueueLayout() end end)
    f:HookScript("OnHide", function(self) if caught[self] then MM:QueueLayout() end end)
end

function MM:Catch(f, e)
    if caught[f] then return end
    if f.IsProtected and f:IsProtected() and InCombatLockdown() then
        GUI:RunOOC(function() MM:ApplyCatches() end, "mm-catcher-apply")
        return
    end
    local fd = self:FD(f)
    local blizzard = (e.source == "blizzard")
    if e.source ~= "own" and e.source ~= "compartment" and not fd.orig then
        local w, h = f:GetSize()
        fd.orig = {
            parent = f:GetParent(), points = SavePoints(f), scale = f:GetScale(), alpha = f:GetAlpha(),
            strata = f:GetFrameStrata(), level = f:GetFrameLevel(),
            fixedStrata = f.HasFixedFrameStrata and f:HasFixedFrameStrata() or false,
            fixedLevel = f.HasFixedFrameLevel and f:HasFixedFrameLevel() or false,
            w = w, h = h,
        }
    end
    caught[f] = true
    InstallHooks(f)
    -- LibDBIcon's fade animation would leave the button invisible
    local fade = rawget(f, "fadeOut")
    if type(fade) == "table" and fade.Stop then pcall(fade.Stop, fade) end
    fd.busy = true
    local B = self:Base()
    B.SetAlpha(f, 1)
    if f.RegisterForDrag and not blizzard then f:RegisterForDrag() end
    fd.busy = false
    if self.SkinCaught then self:SkinCaught(f, e) end
    -- straight into the (closed) drawer; the layout assigns the slot
    Reanchor(f)
end

function MM:Release(f, e)
    if not caught[f] then return end
    if f.IsProtected and f:IsProtected() and InCombatLockdown() then
        GUI:RunOOC(function() MM:ApplyCatches() end, "mm-catcher-apply")
        return
    end
    caught[f] = nil
    local fd = self:FD(f)
    fd.slot = nil
    if self.UnskinCaught then self:UnskinCaught(f, e) end
    local o = fd.orig
    local B = self:Base()
    fd.busy = true
    if not o then
        -- own / proxy buttons have no home: park them hidden
        B.SetParent(f, self:Hidden())
    else
        if f.SetFixedFrameStrata then f:SetFixedFrameStrata(false) end
        if f.SetFixedFrameLevel then f:SetFixedFrameLevel(false) end
        if o.parent then B.SetParent(f, o.parent) end
        B.ClearAllPoints(f)
        for _, p in ipairs(o.points) do
            if p[1] then B.SetPoint(f, p[1], p[2], p[3], p[4] or 0, p[5] or 0) end
        end
        B.SetScale(f, o.scale or 1)
        B.SetAlpha(f, o.alpha or 1)
        if o.strata then B.SetFrameStrata(f, o.strata) end
        if o.level then B.SetFrameLevel(f, o.level) end
        if f.SetFixedFrameStrata then f:SetFixedFrameStrata(o.fixedStrata and true or false) end
        if f.SetFixedFrameLevel then f:SetFixedFrameLevel(o.fixedLevel and true or false) end
        if f.RegisterForDrag and e and e.source ~= "blizzard" then f:RegisterForDrag("LeftButton") end
        fd.orig = nil
    end
    fd.busy = false
    -- Blizzard element: back onto the map at its own spot
    if e and e.source == "blizzard" and e.element then
        local key = e.element
        MM.Later("el-" .. key, function() MM:PlaceElement(key) end)
    end
    -- LibDBIcon puts its button back on the map edge (position, show / hide, drag)
    local lib = e and e.ldb and LDB()
    if lib and lib.Refresh then pcall(lib.Refresh, lib, e.ldb) end
end

function MM:ApplyCatches()
    if not self.isSetup then return end
    local n = 0
    for f, e in pairs(known) do
        n = n + 1
        if self:WantCaught(f, e) then self:Catch(f, e) else self:Release(f, e) end
    end
    self:QueueLayout()
    -- an open options page lists the detected buttons
    if n ~= self.knownCount then
        self.knownCount = n
        GUI:NotifySettingsChanged()
    end
end

function MM:ReleaseAll()
    for f, e in pairs(known) do self:Release(f, e) end
end

-------------------------------------------------------------------------------
-- Options support
-------------------------------------------------------------------------------
local SOURCE_TEXT = { ldb = "LibDBIcon", child = "Minimap button", include = "Include list",
                      compartment = "Addon Compartment", own = "GravityUI", blizzard = "Blizzard" }
MM.CATCHER_SOURCE_TEXT = SOURCE_TEXT

-- sorted list of every detected button (caught or not)
function MM:CatcherEntries()
    local list = {}
    for f, e in pairs(known) do
        list[#list + 1] = {
            frame = f, id = e.id, label = e.label, source = e.source, element = e.element,
            caught = caught[f] and true or false, ignored = CDB().ignore[e.id] and true or false,
            hidden = not f:IsShown(),
        }
    end
    table.sort(list, function(a, b)
        local la, lb = a.label:lower(), b.label:lower()
        if la ~= lb then return la < lb end
        return a.id < b.id
    end)
    return list
end

function MM:SetCatcherIgnored(id, ignored)
    CDB().ignore[id] = ignored and true or nil
    self:ApplyCatches()
end

-------------------------------------------------------------------------------
-- Setup / refresh
-------------------------------------------------------------------------------
function MM:SetupCatcher()
    if self.BuildDrawer then self:BuildDrawer() end
    self:RefreshCatcher()
    self:Listen("ADDON_LOADED", function() MM:QueueScan(0.5) end)
    self:Listen("PLAYER_ENTERING_WORLD", function()
        MM:QueueScan(1)
        C_Timer.After(5, function() MM:QueueScan(0) end)
    end)
    self:Listen("PLAYER_LOGIN", function() MM:QueueScan(1) end)
    self:SyncCatcherPoll()
end

-- late / lazily created buttons: rescan when the map frames gain children
-- (unresolved include names wait for ADDON_LOADED / a rescan, not the poll);
-- subscribed only while the catcher is enabled
local function CatcherPoll()
    if not CDB().enabled then return end
    if ChildCountsChanged() then MM:QueueScan(0) end
end

function MM:SyncCatcherPoll()
    if CDB().enabled then
        if not self.catcherPolling then
            self.catcherPolling = true
            self:Tick("catcher-poll", CatcherPoll, 3)
        end
    elseif self.catcherPolling then
        self.catcherPolling = false
        self:Untick("catcher-poll")
    end
end

function MM:RefreshCatcher()
    if not self.isSetup then return end
    self:SyncCatcherPoll()
    local cfg = CDB()
    GUI:SetMoverEnabled(self.CATCHER_MOVER, cfg.enabled and true or false)
    if cfg.enabled then self:ScanButtons() end
    self:ApplyCatches()
    if self.RefreshDrawer then self:RefreshDrawer() end
end
