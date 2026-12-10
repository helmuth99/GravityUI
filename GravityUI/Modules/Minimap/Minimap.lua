-------------------------------------------------------------------------------
-- GravityUI - Minimap (module core)
--
-- Square / round minimap built around Blizzard's Minimap widget, Blizzard
-- minimap buttons placed freely on the map, info texts and the Icon Catcher
-- (a drawer for addon minimap buttons).
--
-- Files:
--   Minimap.lua    defaults, shared helpers, the map itself (container, shape,
--                  border, size, zoom, rotation, visibility, mouse clicks)
--   Elements.lua   Blizzard minimap buttons (calendar, mail, crafting orders,
--                  tracking, difficulty, expansion button, addon compartment,
--                  zoom buttons, queue eye) + drag placeholders ("arrange")
--   Info.lua       zone / clock / coordinates / performance / difficulty texts
--   Catcher.lua    addon button detection + capture (LibDBIcon, child scans,
--                  include / ignore lists, Addon Compartment entries)
--   Drawer.lua     the drawer (toggle button / bar, flyout layout, skins)
--   Options.lua    options page + Edit Mode panel tabs (same builders)
--
-- Rules (Minimap lives inside MinimapCluster, a Blizzard Edit Mode system
-- frame; the same goes for the queue eye and the expansion button):
--   * no fields / methods are written onto Blizzard frames - state lives in
--     weak side tables (MM:FD), hooks are hooksecurefunc / HookScript only
--   * Blizzard frames are moved with the base widget methods (MM:Base()),
--     never through Lua overrides of SetPoint / SetParent / ClearAllPoints
--   * nothing Blizzard-owned is Hide()n: unwanted elements are reparented to
--     a hidden frame, purely visual art is faded to alpha 0
--   * turning the module off needs a /reload (Blizzard's minimap returns)
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local T = GUI.Theme

-------------------------------------------------------------------------------
-- Defaults
-------------------------------------------------------------------------------
-- Blizzard element on the map: point / x / y relative to the same point of
-- the map, scale of the element.
local function Element(show, point, x, y, scale, extra)
    local t = { show = show, point = point, x = x, y = y, scale = scale or 1 }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

-- Info text. font "" / outline "global" = module font (which follows the theme)
local function Text(show, point, x, y, size, color, extra)
    local t = { show = show, point = point, x = x, y = y, size = size, color = color,
                colorMode = "custom", font = "", outline = "global" }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

local DEFAULTS = {
    -- map
    size            = 260,
    scale           = 1,
    shape           = "SQUARE",          -- SQUARE | ROUND
    strata          = "LOW",
    border          = { size = 1, colorMode = "custom", color = { 0, 0, 0, 1 } },   -- size in physical pixels
    hideBlizzardArt = true,              -- compass ring + north tag
    rotate          = false,
    wheelZoom       = true,
    autoZoom        = 10,                -- seconds until the map zooms out again (0 = off)
    hideQuestBlobs  = true,
    middleClick     = "calendar",        -- none | calendar | tracking | clock
    rightClick      = "none",
    -- visibility
    visibility      = "always",          -- always | mouseover | nocombat
    hideInHousing   = false,
    hideHousingArt  = false,             -- fade Blizzard's round housing art on the square map
    fadeAlpha       = 0,
    fadeIn          = 0.15,
    fadeOut         = 0.3,
    fadeDelay       = 0.5,
    -- module font for the info texts
    font            = "",                -- "" = theme font
    fontOutline     = "OUTLINE",
    -- Blizzard elements
    elements = {
        calendar    = Element(false, "TOPRIGHT", -27.5, -1),
        mail        = Element(true,  "BOTTOMLEFT", 0, 0),
        crafting    = Element(true,  "LEFT", 0, 90),
        tracking    = Element(true,  "TOPLEFT", 0, 0),
        difficulty  = Element(true,  "TOPRIGHT", 0, -0.5),
        missions    = Element(true,  "BOTTOMRIGHT", 4, -4, 0.8, { catch = false }),   -- expansion button (Midnight: Omnium Folio)
        compartment = Element(true,  "TOPRIGHT", -1, -113),
        zoom        = Element(false, "TOPRIGHT", -30.5, -233),
        queue       = Element(true,  "BOTTOMLEFT", 1, 0, 0.8),
    },
    -- info texts
    texts = {
        zone = Text(true, "TOP", 0, -1, 15, { 1, 0.82, 0 }, {
            colorMode = "accent",        -- accent | class | pvp | custom
            allCaps   = false,
            pvp = {
                sanctuary = { 0.41, 0.8, 0.94 }, arena = { 1, 0.1, 0.1 }, friendly = { 0.1, 1, 0.1 },
                hostile   = { 1, 0.1, 0.1 },     contested = { 1, 0.7, 0 },
            },
        }),
        clock = Text(false, "TOPRIGHT", -116, -196.5, 12, { 1, 1, 1 }, {
            source = "local",            -- local | realm
            format = "auto",             -- auto (Blizzard setting) | 24h | 12h
            ampm   = false,
        }),
        coords = Text(false, "TOPRIGHT", -114, -235, 12, { 1, 1, 1 }, { precision = 1 }),
        fps = Text(false, "BOTTOMRIGHT", -4, 4, 11, { 1, 1, 1 }, {
            showFPS = true, showLatency = true, colorize = true,
        }),
        difficulty = Text(false, "TOPLEFT", 4, -4, 13, { 1, 1, 1 }, { colorMode = "difficulty" }),
    },
    -- Icon Catcher
    catcher = {
        enabled        = true,
        style          = "BUTTON",       -- BUTTON | BAR
        -- toggle button
        buttonSize     = 30,
        icon           = "logo",         -- logo | gear | bag | map
        iconColorMode  = "accent",       -- accent | class | white | custom
        iconColor      = { 1, 1, 1 },
        showBackground = true,
        -- toggle bar
        barLength      = 100,
        barThickness   = 6,
        barVertical    = false,
        barColorMode   = "accent",       -- accent | class | custom
        barColor       = { 0.1, 0.1, 0.1 },
        -- behaviour
        openOn         = "click",        -- click | hover
        closeDelay     = 1,              -- seconds the mouse may be away before the drawer closes (0 = stays open)
        fade           = false,          -- fade the toggle out while unused
        fadeDelay      = 10,
        fadeAlpha      = 0,
        -- flyout
        perRow         = 4,
        iconSize       = 30,
        spacing        = 2,
        padding        = 2,
        grow           = "AUTO",         -- AUTO | DOWN | UP | LEFT | RIGHT
        showNames      = false,          -- one column with the addon names
        skin           = false,          -- flat square skin (ring / background stripped)
        masque         = false,
        pinned         = {},             -- [id] = true -> always visible next to the toggle
        -- detection
        scanChildren   = true,           -- buttons parented to the minimap (not only LibDBIcon ones)
        showHidden     = false,          -- also show LibDBIcon buttons their addon hid
        compartment    = false,          -- entries of the Addon Compartment as buttons
        ownButton      = true,           -- GravityUI button in the drawer
        include        = "",             -- extra frame names, comma separated
        ignore         = {},             -- [name] = true -> stays on the minimap
    },
}

local MM = GUI:NewModule("Minimap", {
    label    = "Minimap",
    desc     = "Square or round minimap, Blizzard minimap buttons, info texts and the Icon Catcher for addon buttons.",
    order    = 25,
    defaults = DEFAULTS,
})

MM.DEFAULTS = DEFAULTS
MM.MOVER = "Minimap"
MM.CATCHER_MOVER = "MinimapIconCatcher"

-- Per-frame state lives here, never on the frames themselves.
local frameData = U.WeakTable()
function MM:FD(frame)
    local d = frameData[frame]
    if not d then
        d = {}
        frameData[frame] = d
    end
    return d
end

-- Frames created by this module (excluded from every button scan)
MM.own = U.WeakTable()
function MM:Own(frame)
    if frame then self.own[frame] = true end
    return frame
end

-------------------------------------------------------------------------------
-- Small helpers
-------------------------------------------------------------------------------
-- run fn once on the next frame (coalesced per key)
local pending = {}
function MM.Later(key, fn, delay)
    if pending[key] then return end
    pending[key] = true
    C_Timer.After(delay or 0, function()
        pending[key] = nil
        local ok, err = pcall(fn)
        if not ok then geterrorhandler()(err) end
    end)
end

-- Base widget methods. Edit Mode systems (and frames living inside them)
-- may carry Lua overrides of SetPoint / SetParent / ClearAllPoints; calling
-- those from addon code taints the anchor pass, so Blizzard frames are moved
-- with the plain widget methods.
local base
function MM:Base()
    if not base then
        local probe = CreateFrame("Frame")
        local mt = getmetatable(probe)
        local idx = mt and mt.__index
        local function M(k)
            if type(idx) == "table" then return idx[k] end
            return probe[k]
        end
        base = {
            SetPoint = M("SetPoint"), ClearAllPoints = M("ClearAllPoints"), SetParent = M("SetParent"),
            SetScale = M("SetScale"), SetAlpha = M("SetAlpha"), SetSize = M("SetSize"),
            SetFrameStrata = M("SetFrameStrata"), SetFrameLevel = M("SetFrameLevel"),
        }
    end
    return base
end

-- Blizzard's indicator frames (mail, crafting orders) call
-- self:GetParent():Layout() on their events; our own frames that adopt them
-- answer with no-ops (own frames only - nothing set on Blizzard frames)
local function noop() end
local function LayoutStubs(f)
    f.Layout, f.MarkDirty, f.MarkClean = noop, noop, noop
    return f
end

-- Hidden parent for Blizzard elements the user does not want (no Hide()).
function MM:Hidden()
    if not self.hidden then
        local f = CreateFrame("Frame", "GravityUI_MinimapHidden", UIParent)
        f:SetAllPoints(UIParent)
        f:Hide()
        self.hidden = self:Own(LayoutStubs(f))
    end
    return self.hidden
end

-- mode: theme | accent | class | white | custom
function MM:ResolveColor(mode, custom, fallbackKey)
    if mode == "accent" then return T:Accent() end
    if mode == "class" then
        local _, class = UnitClass("player")
        return U.ClassColor(class)
    end
    if mode == "white" then return 1, 1, 1 end
    if mode == "custom" and type(custom) == "table" then
        return custom[1] or 1, custom[2] or 1, custom[3] or 1
    end
    local r, g, b = T:Color(fallbackKey or "border")
    return r, g, b
end

-- Font hierarchy: theme -> module font / outline ("" = theme) -> per-text
-- override (font "" / outline "global" = inherit).
function MM:ApplyFont(fs, cfg, sizeOverride)
    if not fs then return end
    local d = self.db
    cfg = cfg or {}
    local size = sizeOverride or cfg.size or 12
    local face = (cfg.font and cfg.font ~= "") and cfg.font or d.font
    local flags = T:OutlineFlag(cfg.outline, d.fontOutline or "OUTLINE") or ""
    local path = T:Font(size, flags, face)
    fs:SetFont(path, size, flags)
    if not fs:GetFont() then fs:SetFont(STANDARD_TEXT_FONT, size, flags) end
    if flags == "" and T:Get().fontShadow then
        fs:SetShadowColor(0, 0, 0, 0.85)
        fs:SetShadowOffset(1, -1)
    else
        fs:SetShadowOffset(0, 0)
    end
end

-- Shared ticker (Core\Ticker.lua when present, C_Timer otherwise)
local tickers = {}
function MM:Tick(key, fn, interval)
    self:Untick(key)
    local id = "minimap:" .. key
    if GUI.Tick and GUI.Tick.Add then
        GUI.Tick:Add(id, fn, interval)
        tickers[key] = true
    else
        tickers[key] = C_Timer.NewTicker(interval or 1, function() fn(interval or 1) end)
    end
end

function MM:Untick(key)
    local t = tickers[key]
    if not t then return end
    if t == true then
        if GUI.Tick and GUI.Tick.Remove then GUI.Tick:Remove("minimap:" .. key) end
    elseif t.Cancel then
        t:Cancel()
    end
    tickers[key] = nil
end

-- Several files listen to the same game events: one registration per event,
-- every listener of this module is called.
local listeners = {}
function MM:Listen(event, fn)
    local list = listeners[event]
    if not list then
        list = {}
        listeners[event] = list
        GUI:RegisterEvent(event, self, function(_, ev, ...)
            for _, f in ipairs(listeners[ev] or {}) do
                local ok, err = pcall(f, ev, ...)
                if not ok then geterrorhandler()(err) end
            end
        end)
    end
    list[#list + 1] = fn
end

-------------------------------------------------------------------------------
-- Settings validation (also after profile switches / resets / imports)
-------------------------------------------------------------------------------
local SHAPES = { SQUARE = true, ROUND = true }
local VIS = { always = true, mouseover = true, nocombat = true }

function MM:Validate()
    local d = self.db
    U.MergeDefaults(d, GUI.defaults.profile.minimap)
    if not SHAPES[d.shape] then d.shape = "SQUARE" end
    if not VIS[d.visibility] then d.visibility = "always" end
    d.size = U.Clamp(tonumber(d.size) or 260, 80, 600)
    d.scale = U.Clamp(tonumber(d.scale) or 1, 0.3, 3)
    if type(d.catcher.ignore) ~= "table" then d.catcher.ignore = {} end
    if type(d.catcher.pinned) ~= "table" then d.catcher.pinned = {} end
    -- the expansion button (Midnight: "Omnium Folio") and the Addon
    -- Compartment were parked by early defaults; both hold features other
    -- frames don't offer, so they are switched on once
    if not d._blizzButtonsVisible then
        d._blizzButtonsVisible = true
        d.elements.missions.show = true
        d.elements.compartment.show = true
    end
    if type(d.catcher.include) ~= "string" then d.catcher.include = "" end
end

-------------------------------------------------------------------------------
-- The map
-------------------------------------------------------------------------------
local SQUARE_MASK = "Interface\\BUTTONS\\WHITE8X8"
local ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

function MM:GetShape()
    return (self.db and self.db.shape == "ROUND") and "ROUND" or "SQUARE"
end

function MM:BuildMap()
    if self.box then return end
    local holder = GUI:GetMover(self.MOVER)
    local box = CreateFrame("Frame", "GravityUI_MinimapFrame", UIParent)
    box:SetPoint("CENTER", holder, "CENTER", 0, 0)
    box:SetFrameStrata(self.db.strata or "LOW")
    box:SetFrameLevel(1)
    GUI:CreateBackdrop(box)
    GUI:SetBackdropColor(box, 0, 0, 0, 0)
    -- round border: a filled circle behind the round map
    local ring = box:CreateTexture(nil, "BACKGROUND", nil, -6)
    ring:SetTexture(GUI.Media.tex.circle)
    ring:SetPoint("CENTER")
    ring:Hide()
    self.box, self.ring = self:Own(box), ring

    -- overlay above the map: info texts + Blizzard elements live here
    local ov = CreateFrame("Frame", "GravityUI_MinimapOverlay", Minimap)
    ov:SetAllPoints(Minimap)
    self.overlay = self:Own(LayoutStubs(ov))

    -- wheel layer: the map's own hit area is round, so the corners of the
    -- square map would ignore the wheel. Wheel only - clicks and motion still
    -- reach the map, its pins and buttons.
    local layer = CreateFrame("Frame", nil, Minimap)
    layer:SetAllPoints(Minimap)
    layer:EnableMouse(false)
    self.wheelLayer = self:Own(layer)
end

-- Keep Minimap inside our container (base widget methods, keyed + deferred)
function MM:CaptureMap()
    local box = self.box
    if not box then return end
    local fd = self:FD(Minimap)
    if fd.capturing then return end
    -- protected (e.g. via its anchor family): only out of combat
    if Minimap:IsProtected() and InCombatLockdown() then
        GUI:RunOOC(function() MM:CaptureMap() end, "mm-capture-map")
        return
    end
    fd.capturing = true
    local B = self:Base()
    if Minimap:GetParent() ~= box then B.SetParent(Minimap, box) end
    B.ClearAllPoints(Minimap)
    B.SetPoint(Minimap, "CENTER", box, "CENTER", 0, 0)
    if Minimap:GetScale() ~= 1 then B.SetScale(Minimap, 1) end
    B.SetFrameStrata(Minimap, self.db.strata or "LOW")
    B.SetFrameLevel(Minimap, box:GetFrameLevel() + 2)
    if self.overlay then self.overlay:SetFrameLevel(Minimap:GetFrameLevel() + 10) end
    fd.capturing = false
end

function MM:HookMap()
    local fd = self:FD(Minimap)
    if fd.hooked then return end
    fd.hooked = true
    local function Recapture()
        if not fd.capturing then MM.Later("map-capture", function() MM:CaptureMap() end) end
    end
    hooksecurefunc(Minimap, "SetPoint", Recapture)
    hooksecurefunc(Minimap, "SetParent", Recapture)
    hooksecurefunc(Minimap, "SetScale", Recapture)
end

local function RefreshRender()
    -- a zoom step forces the map texture to re-render at the new size
    if not (Minimap.GetZoom and Minimap.GetZoomLevels) then return end
    local z = Minimap:GetZoom()
    local maxZ = (Minimap:GetZoomLevels() or 1) - 1
    if maxZ < 1 then return end
    if z < maxZ then
        Minimap:SetZoom(z + 1)
    else
        Minimap:SetZoom(z - 1)
    end
    Minimap:SetZoom(z)
end

-- size, scale, border, shape
function MM:LayoutMap()
    local box = self.box
    if not box then return end
    local d = self.db
    local B = self:Base()
    box:SetScale(d.scale)
    box:SetFrameStrata(d.strata or "LOW")
    local px = GUI:Pixel(box)
    local bsize = math.max(0, tonumber(d.border.size) or 0)
    local bpx = bsize * px
    local full = d.size + 2 * bpx
    box:SetSize(full, full)
    local w, h = Minimap:GetSize()
    local resized = math.abs((w or 0) - d.size) > 0.01 or math.abs((h or 0) - d.size) > 0.01
    if resized then B.SetSize(Minimap, d.size, d.size) end

    local r, g, b = self:ResolveColor(d.border.colorMode, d.border.color)
    local a = (type(d.border.color) == "table" and d.border.colorMode == "custom") and (d.border.color[4] or 1) or 1
    if d.shape == "ROUND" then
        GUI:SetBorderSize(box, 0)
        self.ring:SetSize(full, full)
        self.ring:SetVertexColor(r, g, b, a)
        self.ring:SetShown(bsize > 0)
    else
        self.ring:Hide()
        GUI:SetBorderSize(box, bsize)
        GUI:SetBorderColor(box, r, g, b, a)
    end
    self:ApplyShape()
    self:CaptureMap()
    GUI:SetMoverSize(self.MOVER, full * d.scale, full * d.scale)
    if resized then RefreshRender() end
    GUI:Fire("MINIMAP_LAYOUT_CHANGED")
end

local shapeDefined = false
function MM:ApplyShape()
    local square = self:GetShape() == "SQUARE"
    local mask = square and SQUARE_MASK or ROUND_MASK
    Minimap:SetMaskTexture(mask)
    -- indoor maps (hybrid minimap) carry their own circle mask
    local hybrid = _G.HybridMinimap
    if hybrid and hybrid.CircleMask and hybrid.CircleMask.SetTexture then
        hybrid.CircleMask:SetTexture(mask)
    end
    -- ring outlines of quest / dig site areas only fit the round map
    local ring = (square or self.db.hideQuestBlobs) and 0 or 1
    if Minimap.SetArchBlobRingScalar then Minimap:SetArchBlobRingScalar(ring) end
    if Minimap.SetQuestBlobRingScalar then Minimap:SetQuestBlobRingScalar(ring) end
    if Minimap.SetTaskBlobRingScalar then Minimap:SetTaskBlobRingScalar(ring) end
    -- read by LibDBIcon and other button libraries (a definition of another
    -- addon is left alone)
    if not shapeDefined and not rawget(_G, "GetMinimapShape") then
        shapeDefined = true
        _G.GetMinimapShape = function() return MM:GetShape() end
    end
    -- buttons still on the map follow the new shape
    if self.RefreshLibButtons then self:RefreshLibButtons() end
end

-- compass ring / north tag: alpha only (other addons read the compass rotation)
function MM:ApplyArt()
    local a = self.db.hideBlizzardArt and 0 or 1
    -- (MinimapCompassTextureUnderlay: WoW Forever's fixed ring under the compass)
    local ART = GUI.isForever and { "MinimapCompassTexture", "MinimapNorthTag", "MinimapCompassTextureUnderlay" }
        or { "MinimapCompassTexture", "MinimapNorthTag" }
    for _, name in ipairs(ART) do
        local tex = _G[name]
        if tex and tex.SetAlpha then tex:SetAlpha(a) end
    end
    local backdrop = _G.MinimapBackdrop
    if backdrop and backdrop.SetAlpha then backdrop:SetAlpha(1) end
    -- Blizzard header (zone text button, top border) and clock: always ours
    local B, hidden = self:Base(), self:Hidden()
    local cluster = _G.MinimapCluster
    for _, f in ipairs({ cluster and cluster.BorderTop, cluster and cluster.ZoneTextButton, _G.TimeManagerClockButton }) do
        if f and f:GetParent() ~= hidden then B.SetParent(f, hidden) end
    end
    -- blizzard's own minimap edit mode selection would sit over an empty area
    if cluster and cluster.Selection then cluster.Selection:SetAlpha(0) end
end

function MM:ApplyQuestBlobs()
    local CV = GUI.CVars
    local want = self.db.hideQuestBlobs and "0" or "1"
    for _, name in ipairs({ "minimapShowQuestBlobs", "showMinimapQuestBlobs" }) do
        if CV and CV:Exists(name) and not CV:Equal(CV:Get(name), want) then CV:Set(name, want) end
    end
end

function MM:ApplyRotation(force)
    local CV = GUI.CVars
    if not (CV and CV:Exists("rotateMinimap")) then return end
    local want = self.db.rotate and "1" or "0"
    -- applied once per session (or on a user change): raid tools may rotate
    -- the map during encounters and must not be overridden by a refresh
    if (force or not self.rotationApplied) and not CV:Equal(CV:Get("rotateMinimap"), want) then
        CV:Set("rotateMinimap", want)
    end
    self.rotationApplied = true
end

-------------------------------------------------------------------------------
-- Zoom: mouse wheel (own layer over the whole square) + automatic zoom out
-------------------------------------------------------------------------------
local function WheelZoom(_, delta)
    if not MM.db.wheelZoom then return end
    local z, maxZ = Minimap:GetZoom(), (Minimap:GetZoomLevels() or 1) - 1
    if delta > 0 and z < maxZ then
        Minimap:SetZoom(z + 1)
    elseif delta < 0 and z > 0 then
        Minimap:SetZoom(z - 1)
    end
    MM:RestartAutoZoom()
end

function MM:SetupZoom()
    local layer = self.wheelLayer
    if layer and not layer:GetScript("OnMouseWheel") then
        layer:SetScript("OnMouseWheel", WheelZoom)
        self:Listen("MINIMAP_UPDATE_ZOOM", function() MM:RestartAutoZoom() end)
        -- Blizzard's zoom buttons (when shown)
        for _, b in ipairs({ Minimap.ZoomIn or _G.MinimapZoomIn, Minimap.ZoomOut or _G.MinimapZoomOut }) do
            if b and b.HookScript then b:HookScript("OnClick", function() MM:RestartAutoZoom() end) end
        end
    end
    -- the layer handles the wheel; the map itself never zooms twice
    Minimap:EnableMouseWheel(false)
    if layer then
        layer:SetFrameLevel(Minimap:GetFrameLevel() + 1)
        layer:EnableMouseWheel(self.db.wheelZoom and true or false)
    end
    self:RestartAutoZoom()
end

function MM:RestartAutoZoom()
    if self.zoomTimer then self.zoomTimer:Cancel(); self.zoomTimer = nil end
    local secs = tonumber(self.db.autoZoom) or 0
    if secs <= 0 or not Minimap.GetZoom or Minimap:GetZoom() == 0 then return end
    self.zoomTimer = C_Timer.NewTimer(secs, function()
        MM.zoomTimer = nil
        Minimap:SetZoom(0)
        local zin, zout = Minimap.ZoomIn, Minimap.ZoomOut
        if zin and zin.Enable then zin:Enable() end
        if zout and zout.Disable then zout:Disable() end
    end)
end

-------------------------------------------------------------------------------
-- Mouse clicks on the map (middle / right button actions)
-------------------------------------------------------------------------------
function MM:RunClickAction(action)
    if action == "calendar" then
        if ToggleCalendar then ToggleCalendar() end
    elseif action == "tracking" then
        local tr = _G.MinimapCluster and _G.MinimapCluster.Tracking
        local btn = tr and tr.Button
        if btn and btn.OpenMenu then pcall(btn.OpenMenu, btn) end
    elseif action == "clock" then
        if not _G.TimeManagerFrame and C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_TimeManager") end
        if _G.TimeManager_Toggle then _G.TimeManager_Toggle() end
    end
end

-- (the map's round hit area receives these; left click keeps pinging)
function MM:SetupClicks()
    local fd = self:FD(Minimap)
    if fd.clicksHooked then return end
    fd.clicksHooked = true
    Minimap:HookScript("OnMouseUp", function(_, button)
        if button == "MiddleButton" then
            MM:RunClickAction(MM.db.middleClick)
        elseif button == "RightButton" then
            MM:RunClickAction(MM.db.rightClick)
        end
    end)
end

-------------------------------------------------------------------------------
-- Visibility (always / mouseover fade / hidden in combat / hidden in houses).
-- The engine draws blips regardless of frame alpha, so a fully faded or
-- hidden map really hides OUR container (a plain addon frame - legal in
-- combat); Minimap itself is never hidden.
-------------------------------------------------------------------------------
local fader
local function FadeTo(target, duration)
    local box = MM.box
    if not box then return end
    fader = fader or CreateFrame("Frame")
    if target > 0 and not box:IsShown() then
        box:SetAlpha(0)
        box:Show()
    end
    local from = box:GetAlpha()
    local function Done()
        box:SetAlpha(target)
        if target <= 0.01 then box:Hide() end
        fader:SetScript("OnUpdate", nil)
    end
    if math.abs(from - target) < 0.01 then Done() return end
    local t = 0
    duration = math.max(duration or 0, 0.01)
    fader:SetScript("OnUpdate", function(_, elapsed)
        t = t + elapsed
        local p = math.min(t / duration, 1)
        box:SetAlpha(from + (target - from) * p)
        if p >= 1 then Done() end
    end)
end

-- false = the map must not be shown at all right now
function MM:WantShown()
    local d = self.db
    if d.visibility == "nocombat" and (self.inCombat or InCombatLockdown()) then return false end
    if d.hideInHousing and self.InHousing and self:InHousing() then return false end
    return true
end

local hoverOut = 0
-- The rect test only runs when the cursor moved (or once a second: the map
-- may move under a resting cursor); a hidden container gets no OnEnter, so
-- this stays a poll, but a resting cursor costs one GetCursorPosition.
local curX, curY, curAt, overHolder = nil, nil, 0, false
local function HoverPoll(elapsed)
    local d, box = MM.db, MM.box
    if not box or d.visibility ~= "mouseover" or not MM:WantShown() then return end
    local x, y = GetCursorPosition()
    local now = GetTime()
    if x ~= curX or y ~= curY or now - curAt >= 1 then
        curX, curY, curAt = x, y, now
        -- the holder keeps its rect while the container is hidden
        local holder = GUI:GetMover(MM.MOVER)
        overHolder = (holder and holder:IsMouseOver(4, -4, -4, 4)) and true or false
    end
    local over = overHolder or (MM.IsDrawerOpen and MM:IsDrawerOpen())
    if over then
        hoverOut = 0
        if not box:IsShown() or box:GetAlpha() < 1 then FadeTo(1, d.fadeIn) end
    else
        hoverOut = hoverOut + (elapsed or 0.1)
        if hoverOut >= (d.fadeDelay or 0) and box:IsShown() and box:GetAlpha() > d.fadeAlpha + 0.01 then
            FadeTo(d.fadeAlpha, d.fadeOut)
        end
    end
end

function MM:UpdateVisibility()
    local d, box = self.db, self.box
    if not box then return end
    self:Untick("hover")
    if GUI:IsUnlocked() or self.arranging then
        FadeTo(1, 0)
    elseif not self:WantShown() then
        FadeTo(0, d.fadeOut)
    elseif d.visibility == "mouseover" then
        hoverOut = 0
        curX = nil                       -- measure on the first poll
        self:Tick("hover", HoverPoll, 0.1)
        HoverPoll(0)
    else
        FadeTo(1, d.fadeIn)
    end
end

-------------------------------------------------------------------------------
-- Movers (created early so other elements can anchor to "mover:Minimap")
-------------------------------------------------------------------------------
function MM:CreateMovers()
    if self.moversCreated then return end
    self.moversCreated = true
    local d = self.db
    local full = d.size + 2
    GUI:CreateMover(self.MOVER, "Minimap", full * d.scale, full * d.scale,
        { "TOPRIGHT", "TOPRIGHT", -9, -8 })
    GUI:CreateMover(self.CATCHER_MOVER, "Icon Catcher", d.catcher.buttonSize, d.catcher.buttonSize,
        { point = "RIGHT", rel = "mover:" .. self.MOVER, relPoint = "LEFT", x = -4, y = -40, auto = false })
    if self.EditTabs then
        GUI:SetMoverSettings(self.MOVER, self:EditTabs("map"))
        GUI:SetMoverSettings(self.CATCHER_MOVER, self:EditTabs("catcher"))
    end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
function MM:OnInitialize()
    self:Validate()
    if self:IsEnabledInProfile() then self:CreateMovers() end
    GUI:On("PROFILE_SECTION_RESET", self, function(_, _, key)
        if key ~= MM.key then return end
        MM.db = GUI.db.profile[MM.key]
        MM:OnProfileChanged()
    end)
end

function MM:OnEnable()
    if not _G.Minimap then return end
    self:CreateMovers()
    -- one tick after PLAYER_LOGIN: Edit Mode applies its layout first
    C_Timer.After(0, function()
        GUI:RunOOC(function() MM:Setup() end, "minimap-setup")
    end)
end

function MM:Setup()
    if self.isSetup or not _G.Minimap then return end
    self.isSetup = true
    self:BuildMap()
    self:HookMap()
    self:LayoutMap()
    self:ApplyArt()
    self:ApplyQuestBlobs()
    self:ApplyRotation()
    self:SetupZoom()
    self:SetupClicks()
    if self.SetupElements then self:SetupElements() end
    if self.SetupInfo then self:SetupInfo() end
    if self.SetupCatcher then self:SetupCatcher() end
    self:UpdateVisibility()

    self:Listen("PLAYER_REGEN_DISABLED", function() MM.inCombat = true; MM:UpdateVisibility() end)
    self:Listen("PLAYER_REGEN_ENABLED", function() MM.inCombat = false; MM:UpdateVisibility() end)
    self:Listen("PLAYER_ENTERING_WORLD", function()
        MM.Later("pew-art", function() MM:ApplyArt(); MM:ApplyShape(); MM:CaptureMap() end, 0.5)
    end)
    self:Listen("ADDON_LOADED", function(_, name)
        if name == "Blizzard_HybridMinimap" then
            MM:ApplyShape()
        elseif name == "Blizzard_TimeManager" then
            MM:ApplyArt()
        end
    end)
    GUI:On("THEME_CHANGED", self, function() MM:RefreshStyle() end)
    GUI:On("PIXEL_SCALE_CHANGED", self, function() MM:LayoutMap() end)
    GUI:On("UNLOCK_CHANGED", self, function() MM:UpdateVisibility() end)
end

function MM:OnProfileChanged()
    self:Validate()
    self.rotationApplied = false
    self:RefreshAll()
end

-------------------------------------------------------------------------------
-- Live refresh after option changes
-------------------------------------------------------------------------------
function MM:RefreshMap()
    if not self.isSetup then return end
    self:LayoutMap()
    self:ApplyArt()
    self:ApplyQuestBlobs()
    self:SetupZoom()
    self:UpdateVisibility()
    -- elements / texts are positioned relative to the map size
    if self.RefreshElements then self:RefreshElements() end
    if self.RefreshInfo then self:RefreshInfo() end
end

-- colors / fonts only (theme changes)
function MM:RefreshStyle()
    if not self.isSetup then return end
    self:LayoutMap()
    if self.RefreshInfo then self:RefreshInfo() end
    if self.RefreshDrawer then self:RefreshDrawer() end
end

function MM:RefreshAll()
    if not self.isSetup then return end
    self:RefreshMap()
    self:ApplyRotation()
    if self.RefreshCatcher then self:RefreshCatcher() end
end
