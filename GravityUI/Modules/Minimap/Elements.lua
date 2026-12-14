-------------------------------------------------------------------------------
-- GravityUI - Minimap: Blizzard minimap buttons + arrange placeholders
--
-- Every element is a Blizzard frame. It is moved onto our overlay (a child
-- of Minimap) with base widget methods and re-captured whenever Blizzard
-- re-anchors / re-parents it (post-hooks, deferred one frame). Elements the
-- user does not want go to a hidden parent - never Hide(), never Show():
-- conditional elements (mail, crafting orders, difficulty, queue eye,
-- expansion button) keep showing / hiding themselves through Blizzard code.
-- The queue eye is the exception: "off" hands it back to Blizzard's own
-- position (it must never disappear while you are queued).
-------------------------------------------------------------------------------
local _, GUI = ...
local MM = GUI:GetModule("Minimap")
local T = GUI.Theme

local function Cluster() return _G.MinimapCluster end

-- conditional = Blizzard decides when it is visible (we never Show it)
-- release     = "off" returns it to Blizzard instead of hiding it
MM.ELEMENTS = {
    { key = "calendar", label = "Calendar", icon = [[Interface\Icons\INV_Misc_PocketWatch_01]],
      get = function() return _G.GameTimeFrame end },
    { key = "mail", label = "Mail", icon = [[Interface\Icons\INV_Letter_15]], conditional = true,
      get = function() local c = Cluster() return c and c.IndicatorFrame and c.IndicatorFrame.MailFrame end },
    { key = "crafting", label = "Crafting Orders", icon = [[Interface\Icons\Trade_Engineering]], conditional = true,
      retailOnly = true,   -- WoW Forever: no crafting orders
      get = function()
          local c = Cluster()
          return c and ((c.IndicatorFrame and c.IndicatorFrame.CraftingOrderFrame) or c.CraftingOrderFrame)
      end },
    { key = "tracking", label = "Tracking", icon = [[Interface\Icons\INV_Misc_Spyglass_02]],
      get = function() local c = Cluster() return c and c.Tracking end },
    { key = "difficulty", label = "Instance Difficulty", icon = [[Interface\Icons\INV_Misc_Bone_Skull_02]], conditional = true,
      get = function() local c = Cluster() return (c and c.InstanceDifficulty) or _G.MiniMapInstanceDifficulty end },
    { key = "missions", label = "Expansion Button (Omnium Folio)", icon = [[Interface\Icons\INV_Misc_Map02]], conditional = true,
      retailOnly = true,   -- WoW Forever: no expansion landing page button
      catchable = true, get = function() return _G.ExpansionLandingPageMinimapButton end },
    { key = "compartment", label = "Addon Compartment", icon = [[Interface\Icons\INV_Crate_03]],
      get = function() return _G.AddonCompartmentFrame end },
    { key = "zoom", label = "Zoom Buttons", icon = [[Interface\Icons\INV_Misc_Monocle_01]],
      get = function() return Minimap.ZoomIn or _G.MinimapZoomIn end,
      partner = function() return Minimap.ZoomOut or _G.MinimapZoomOut end },
    { key = "queue", label = "Queue Status Eye", icon = [[Interface\LFGFrame\LFG-Eye]], conditional = true, release = true,
      get = function() return _G.QueueStatusButton end },
}

local LOOKUP = {}
for _, def in ipairs(MM.ELEMENTS) do LOOKUP[def.key] = def end
MM.ELEMENT_LOOKUP = LOOKUP

-------------------------------------------------------------------------------
-- Positions: point of the element on the same point of the map + offset.
-- Offsets are in the element's own units (its scale applies), like v1.
-------------------------------------------------------------------------------
local function AnchorXY(point, w, h)
    local x = (point:find("LEFT") and -w / 2) or (point:find("RIGHT") and w / 2) or 0
    local y = (point:find("TOP") and h / 2) or (point:find("BOTTOM") and -h / 2) or 0
    return x, y
end

-- keep the element within the map (+ a margin outside: 10 for buttons, more for texts)
function MM:ClampOffset(point, x, y, scale, margin)
    local size = self.db.size
    local half = size / 2 + (margin or 10)
    scale = (scale and scale > 0) and scale or 1
    local ax, ay = AnchorXY(point, size, size)
    local tx = math.max(-half, math.min(half, ax + (x or 0) * scale))
    local ty = math.max(-half, math.min(half, ay + (y or 0) * scale))
    return (tx - ax) / scale, (ty - ay) / scale
end

local function SavePoints(f)
    local pts = {}
    for i = 1, (f:GetNumPoints() or 0) do
        local p, rel, rp, x, y = f:GetPoint(i)
        pts[i] = { p, rel, rp, x, y }
    end
    return pts
end

-- original parent / points / scale (for elements handed back to Blizzard).
-- Taken each time the element comes under our control. (Own FD keys: the
-- Icon Catcher keeps its own "orig" / "hooked" on the same frame.)
local function Remember(f)
    local fd = MM:FD(f)
    if not fd.elOrig or fd.released then
        fd.elOrig = { parent = f:GetParent(), points = SavePoints(f), scale = f:GetScale() }
    end
    return fd
end

local function Restore(f)
    local fd = MM:FD(f)
    local o = fd.elOrig
    if not o then return end
    local B = MM:Base()
    if o.parent and f:GetParent() ~= o.parent then B.SetParent(f, o.parent) end
    B.ClearAllPoints(f)
    for _, p in ipairs(o.points) do
        if p[1] then B.SetPoint(f, p[1], p[2], p[3], p[4] or 0, p[5] or 0) end
    end
    B.SetScale(f, o.scale or 1)
end

function MM:PlaceElement(key)
    local def = LOOKUP[key]
    local f = def and def.get()
    local ov = self.overlay
    if not (f and ov) then return end
    local cfg = self.db.elements[key]
    local fd = MM:FD(f)
    if fd.placing then return end
    -- protected (e.g. via its anchor family): only out of combat
    if f.IsProtected and f:IsProtected() and InCombatLockdown() then
        GUI:RunOOC(function() MM:PlaceElement(key) end, "mm-el-" .. key)
        return
    end
    -- Blizzard button handed to the Icon Catcher drawer (base methods, never hidden)
    if def.catchable and self.WantBlizzardCaught and self:WantBlizzardCaught(key) then
        self:HandToCatcher(key, f)
        return
    end
    if self.catcherCaught and self.catcherCaught[f] then
        -- catch switched off: the catcher releases it, then it is placed again
        if self.ApplyCatches then self:ApplyCatches() end
        if self.catcherCaught[f] then return end
    end
    -- handed back to Blizzard: leave it alone until it is switched on again
    if def.release and not cfg.show and fd.released then return end
    if cfg.show or def.release then Remember(f) end
    fd.placing = true
    local B = self:Base()
    local partner = def.partner and def.partner()
    if cfg.show then
        fd.released = false
        local scale = cfg.scale or 1
        local x, y = self:ClampOffset(cfg.point, cfg.x, cfg.y, scale)
        if f:GetParent() ~= ov then B.SetParent(f, ov) end
        B.ClearAllPoints(f)
        B.SetPoint(f, cfg.point, Minimap, cfg.point, x, y)
        B.SetScale(f, scale)
        B.SetFrameLevel(f, ov:GetFrameLevel() + 2)
        if partner then
            local pfd = Remember(partner)
            pfd.placing = true
            if partner:GetParent() ~= ov then B.SetParent(partner, ov) end
            B.ClearAllPoints(partner)
            B.SetPoint(partner, "LEFT", f, "RIGHT", 2, 0)
            B.SetScale(partner, scale)
            B.SetFrameLevel(partner, ov:GetFrameLevel() + 2)
            pfd.placing = false
        end
    elseif def.release then
        Restore(f)
        fd.released = true
    else
        local hidden = self:Hidden()
        if f:GetParent() ~= hidden then B.SetParent(f, hidden) end
        if partner and partner:GetParent() ~= hidden then B.SetParent(partner, hidden) end
    end
    fd.placing = false
end

-- Re-capture after Blizzard moves / re-parents the element (deferred, keyed)
local function HookElement(key, f)
    local fd = MM:FD(f)
    if fd.elHooked then return end
    fd.elHooked = true
    local function Recapture()
        if fd.placing or (MM.catcherCaught and MM.catcherCaught[f]) then return end
        MM.Later("el-" .. key, function() MM:PlaceElement(key) end)
    end
    hooksecurefunc(f, "SetPoint", Recapture)
    hooksecurefunc(f, "SetParent", Recapture)
end

function MM:PlaceAllElements()
    for _, def in ipairs(self.ELEMENTS) do
        local f = def.get()
        if f then
            HookElement(def.key, f)
            local p = def.partner and def.partner()
            if p then HookElement(def.key, p) end
            -- protected frames (should none of these be) wait for combat to end
            if f.IsProtected and f:IsProtected() and InCombatLockdown() then
                GUI:RunOOC(function() MM:PlaceElement(def.key) end, "mm-el-" .. def.key)
            else
                self:PlaceElement(def.key)
            end
        end
    end
end

-------------------------------------------------------------------------------
-- The empty minimap cluster: invisible, mouse-dead, but left alive (it is an
-- Edit Mode system frame; never hidden or moved).
-------------------------------------------------------------------------------
function MM:QuietCluster()
    local c = Cluster()
    if not c then return end
    local B = self:Base()
    B.SetAlpha(c, 0)
    if not (c.IsProtected and c:IsProtected() and InCombatLockdown()) then
        if c.EnableMouse then c:EnableMouse(false) end
    end
    local sel = c.Selection
    if sel then
        B.SetAlpha(sel, 0)
        if sel.EnableMouse and not InCombatLockdown() then sel:EnableMouse(false) end
        local fd = self:FD(sel)
        if not fd.hooked then
            fd.hooked = true
            hooksecurefunc(sel, "Show", function(s)
                s:SetAlpha(0)
                if not InCombatLockdown() and s.EnableMouse then s:EnableMouse(false) end
            end)
        end
    end
end

-------------------------------------------------------------------------------
-- Housing (12.x): inside houses / plots Blizzard swaps the map content for a
-- round housing illustration on MinimapBackdrop. On the square map it is
-- faded out (our container background shows instead).
-------------------------------------------------------------------------------
local function HousingRegions()
    local out = {}
    local bd = _G.MinimapBackdrop
    if not (bd and bd.GetRegions) then return out end
    for _, r in ipairs({ bd:GetRegions() }) do
        local atlas = r.GetAtlas and r:GetAtlas()
        if type(atlas) == "string" and atlas:lower():find("housing", 1, true) then out[#out + 1] = r end
    end
    return out
end

function MM:InHousing()
    local H = _G.C_Housing
    if not H then return false end
    for _, fn in ipairs({ "IsInsideHouseOrPlot", "IsInsideHouse" }) do
        if H[fn] then
            local ok, v = pcall(H[fn])
            if ok and v == true then return true end
        end
    end
    return false
end

-- Blizzard shows MinimapBackdrop.StaticOverlayTexture (atlas
-- "ui-hud-minimap-housing-indoor-static-bg") inside houses. Left alone by
-- default; optionally faded on the square map.
function MM:UpdateHousing()
    local regions = HousingRegions()
    local square = self:GetShape() == "SQUARE"
    local fade = square and self.db.hideHousingArt
    local active = false
    for _, r in ipairs(regions) do
        if r:IsShown() then active = true end
        r:SetAlpha(fade and 0 or 1)
    end
    -- dark fill behind the square map while the housing art is suppressed
    if self.box then
        if active and fade then
            local r, g, b = T:Color("bg")
            GUI:SetBackdropColor(self.box, r, g, b, 1)
        else
            GUI:SetBackdropColor(self.box, 0, 0, 0, 0)
        end
    end
    if self.UpdateVisibility then self:UpdateVisibility() end
end

-------------------------------------------------------------------------------
-- Arrange mode: draggable placeholders for every shown element / text. A drop
-- snaps to the nearest of the map's nine anchor points (whole pixels).
-------------------------------------------------------------------------------
local placeholders = {}

local function PointPos(frame, point)
    local l, b, w, h = frame:GetRect()
    if not l then return nil end
    local s = frame:GetEffectiveScale()
    local x = (point:find("LEFT") and l) or (point:find("RIGHT") and (l + w)) or (l + w / 2)
    local y = (point:find("TOP") and (b + h)) or (point:find("BOTTOM") and b) or (b + h / 2)
    return x * s, y * s
end

local ANCHORS = { "CENTER", "TOP", "BOTTOM", "LEFT", "RIGHT", "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }

-- placeholder dropped: nearest map anchor, offset of the placeholder's same point
local function SaveDrop(ph)
    local cfg = ph.cfg()
    local cx, cy = PointPos(ph, "CENTER")
    if not cx then return end
    local best, bestD
    for _, p in ipairs(ANCHORS) do
        local mx, my = PointPos(Minimap, p)
        if mx then
            local d = (cx - mx) ^ 2 + (cy - my) ^ 2
            if not bestD or d < bestD then best, bestD = p, d end
        end
    end
    if not best then return end
    local px, py = PointPos(ph, best)
    local mx, my = PointPos(Minimap, best)
    local unit = Minimap:GetEffectiveScale() * (ph.isText and 1 or (cfg.scale or 1))
    local x, y = (px - mx) / unit, (py - my) / unit
    cfg.point = best
    cfg.x = math.floor(x * 2 + 0.5) / 2
    cfg.y = math.floor(y * 2 + 0.5) / 2
    if ph.isText then
        if MM.RefreshInfo then MM:RefreshInfo() end
    else
        MM:PlaceElement(ph.key)
    end
    MM:UpdatePlaceholders()
    GUI:NotifySettingsChanged()
end

local function Placeholder(key, label, icon, cfgFn, isText)
    local ph = placeholders[key]
    if ph then return ph end
    ph = CreateFrame("Frame", nil, UIParent)
    ph:SetFrameStrata("FULLSCREEN_DIALOG")
    ph:SetFrameLevel(50)
    ph:SetMovable(true)
    ph:EnableMouse(true)
    ph:RegisterForDrag("LeftButton")
    ph:SetClampedToScreen(true)
    GUI:CreateBackdrop(ph)
    local tex = ph:CreateTexture(nil, "ARTWORK")
    tex:SetPoint("TOPLEFT", 2, -2)
    tex:SetPoint("BOTTOMRIGHT", -2, 2)
    tex:SetTexture(icon or [[Interface\Icons\INV_Misc_QuestionMark]])
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    tex:SetAlpha(isText and 0.35 or 0.85)
    local fs = ph:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(fs, 10, "OUTLINE")
    fs:SetPoint("BOTTOM", ph, "TOP", 0, 2)
    fs:SetText(label)
    ph.key, ph.cfg, ph.isText = key, cfgFn, isText
    ph:SetScript("OnDragStart", function(self)
        if InCombatLockdown() then return end
        self:StartMoving()
    end)
    ph:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        self:SetUserPlaced(false)
        SaveDrop(self)
    end)
    ph:SetScript("OnEnter", function(self)
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(label, 1, 1, 1)
        GameTooltip:AddLine("Drag onto the minimap. Snaps to the nearest corner / edge.", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    ph:SetScript("OnLeave", GameTooltip_Hide)
    placeholders[key] = MM:Own(ph)
    return ph
end

-- texts registered by Info.lua: { key, label, frame = fn }
MM.ARRANGE_TEXTS = MM.ARRANGE_TEXTS or {}

function MM:UpdatePlaceholders()
    local on = self.arranging and self.isSetup and not InCombatLockdown()
    local seen = {}
    if on then
        local r, g, b = T:Accent()
        local function Show(ph, cfg, w, h, scale)
            seen[ph] = true
            ph:SetScale(scale)
            ph:SetSize(math.max(w or 0, 16), math.max(h or 0, 16))
            ph:ClearAllPoints()
            ph:SetPoint(cfg.point, Minimap, cfg.point, cfg.x or 0, cfg.y or 0)
            GUI:SetBackdropColor(ph, r, g, b, 0.35)
            GUI:SetBorderColor(ph, r, g, b, 1)
            ph:Show()
        end
        local mScale = Minimap:GetEffectiveScale() / UIParent:GetEffectiveScale()
        for _, def in ipairs(self.ELEMENTS) do
            local cfg = self.db.elements[def.key]
            local f0 = def.get()
            if cfg.show and not (f0 and self.catcherCaught and self.catcherCaught[f0]) then
                local ph = Placeholder(def.key, def.label, def.icon, function() return MM.db.elements[def.key] end)
                local f = def.get()
                local w, h = 24, 24
                if f then
                    local fw, fh = f:GetSize()
                    if fw and fw > 4 then w, h = fw, fh end
                    if def.partner and def.partner() then w = w * 2 + 2 end
                end
                Show(ph, cfg, w, h, mScale * (cfg.scale or 1))
            end
        end
        for _, t in ipairs(self.ARRANGE_TEXTS) do
            local cfg = self.db.texts[t.key]
            if cfg and cfg.show then
                local ph = Placeholder("text:" .. t.key, t.label, nil, function() return MM.db.texts[t.key] end, true)
                local f = t.frame and t.frame()
                local w, h = 40, 14
                if f then
                    local fw, fh = f:GetSize()
                    if fw and fw > 4 then w, h = fw, fh end
                end
                Show(ph, cfg, w, h, mScale)
            end
        end
    end
    for _, ph in pairs(placeholders) do
        if not seen[ph] then ph:Hide() end
    end
end

function MM:SetArrange(on)
    if on and InCombatLockdown() then
        GUI:Print("Arranging the minimap elements is not available in combat.")
        return
    end
    self.arranging = on and true or false
    self:UpdatePlaceholders()
end

function MM:IsArranging()
    return self.arranging == true
end

-------------------------------------------------------------------------------
-- Setup / refresh
-------------------------------------------------------------------------------
function MM:SetupElements()
    self:QuietCluster()
    self:PlaceAllElements()
    self:UpdateHousing()
    -- late creators: TimeManager (clock), compartment, hybrid map, queue eye
    self:Listen("ADDON_LOADED", function(_, name)
        if name and name:find("^Blizzard_") then
            MM.Later("el-all", function() MM:PlaceAllElements() end, 0.1)
        end
    end)
    self:Listen("PLAYER_ENTERING_WORLD", function()
        MM.Later("el-pew", function()
            MM:QuietCluster()
            MM:PlaceAllElements()
            MM:UpdateHousing()
        end, 0.5)
    end)
    for _, ev in ipairs({ "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED" }) do
        self:Listen(ev, function() MM.Later("el-housing", function() MM:UpdateHousing() end, 0.5) end)
    end
    self:Listen("PLAYER_REGEN_DISABLED", function() if MM.arranging then MM:SetArrange(false) end end)
    -- Blizzard's Edit Mode re-applies its layout on exit / layout switches
    self:Listen("EDIT_MODE_LAYOUTS_UPDATED", function()
        MM.Later("el-editmode", function() MM:QuietCluster(); MM:PlaceAllElements(); MM:CaptureMap() end, 0.1)
    end)
    if EventRegistry and EventRegistry.RegisterCallback then
        pcall(EventRegistry.RegisterCallback, EventRegistry, "EditMode.Exit", function()
            MM.Later("el-editmode", function() MM:QuietCluster(); MM:PlaceAllElements(); MM:CaptureMap() end, 0.1)
        end, MM)
    end
    GUI:On("UNLOCK_CHANGED", self.ELEMENTS, function(_, _, unlocked)
        if not unlocked and MM.arranging then MM:SetArrange(false) end
    end)
end

function MM:RefreshElements()
    if not self.isSetup then return end
    self:PlaceAllElements()
    self:UpdateHousing()
    self:UpdatePlaceholders()
end
