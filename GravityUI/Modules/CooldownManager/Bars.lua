-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: bars
--   one container per bar (UIParent child, never takes the mouse) anchored by
--   its fixed growth edge to a mover holder; pixel-exact grid layout;
--   visibility / opacity / out-of-combat fade via alpha; bar background;
--   anchor to cursor.
-- Containers are plain frames: layout works in combat. Only the Edit Mode
-- holder size / position go through GUI:RunOOC (inside the mover API).
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local U = GUI.Utils
local SafeCall = CDM.SafeCall
local floor, ceil, max = math.floor, math.ceil, math.max

CDM.containers  = {}   -- barKey -> container frame (permanent reuse map)
CDM.barItems    = {}   -- barKey -> items routed to the bar (identity)
CDM.layoutItems = {}   -- barKey -> items laid out on the bar (incl. overflow)
CDM.barAlpha    = {}   -- barKey -> last applied alpha

local DEFAULT_POS = {
    cooldowns = { "TOP", "CENTER", 0, -170 },
    utility   = { "TOP", "CENTER", 0, -218 },
    buffs     = { "BOTTOM", "CENTER", 0, -164 },
}

-------------------------------------------------------------------------------
-- Growth edge: the saved anchor point is the edge that stays fixed
-------------------------------------------------------------------------------
function CDM:GrowPoint(key)
    local d = self:BarDB(key)
    if not d then return "CENTER" end
    local v, h
    if d.orientation == "VERTICAL" then
        v = (d.grow == "DOWN" and "TOP") or (d.grow == "UP" and "BOTTOM") or ""
        h = (d.rowGrow == "LEFT") and "RIGHT" or "LEFT"
    else
        h = (d.grow == "RIGHT" and "LEFT") or (d.grow == "LEFT" and "RIGHT") or ""
        v = (d.rowGrow == "UP") and "BOTTOM" or "TOP"
    end
    local p = v .. h
    return p == "" and "CENTER" or p
end

local function DefaultPos(key)
    if DEFAULT_POS[key] then return DEFAULT_POS[key] end
    local index = 1
    for i, k in ipairs(CDM.db.customOrder) do if k == key then index = i end end
    local p = CDM:GrowPoint(key)
    return { p, "CENTER", 0, 120 + 46 * (index - 1) }
end

local function PointXY(frame, point)
    local l, b, w, h = frame:GetRect()
    if not l then return nil end
    local x = (point:find("LEFT") and l) or (point:find("RIGHT") and (l + w)) or (l + w / 2)
    local y = (point:find("TOP") and (b + h)) or (point:find("BOTTOM") and b) or (b + h / 2)
    return x, y
end

-- keep the mover's own anchor point on the growth edge (only while it is
-- anchored to the screen; anchoring to other elements stays the user's call).
-- The screen point it hangs from follows the screen region (thirds), like
-- every other mover: a bar in the middle hangs from the screen's CENTER, so a
-- profile from another resolution / UI scale keeps it centered (before, a bar
-- growing to the right hung from the screen's left edge).
function CDM:EnsureMoverPoint(key, moverKey, point)
    if InCombatLockdown() then return end
    moverKey = moverKey or self:MoverKey(key)
    point = point or self:GrowPoint(key)
    local pos = GUI:GetMoverPosition(moverKey)
    if not pos or (pos.rel or "UIParent") ~= "UIParent" then return end
    local holder = GUI:GetMover(moverKey)
    if not holder then return end
    local rp = GUI.MoverRegionPoint and GUI.MoverRegionPoint(holder) or point
    if pos.point == point and pos.relPoint == rp and pos.auto == false then return end
    local hx, hy = PointXY(holder, point)
    local ux, uy = PointXY(UIParent, rp)
    if not hx or not ux then return end
    GUI:SetMoverPosition(moverKey, { point = point, relPoint = rp, rel = "UIParent", x = hx - ux, y = hy - uy, auto = false })
end

-------------------------------------------------------------------------------
-- Containers + movers
-------------------------------------------------------------------------------
local function FollowCursor(c)
    local d = CDM:BarDB(c.barKey)
    if not d then return end
    local x, y = GetCursorPosition()
    if x == c.curX and y == c.curY then return end
    c.curX, c.curY = x, y
    local s = UIParent:GetEffectiveScale()
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s + (d.cursor.x or 0), y / s + (d.cursor.y or 0))
end

function CDM:AnchorContainer(key)
    local c = self.containers[key]
    local d = self:BarDB(key)
    if not c or not d then return end
    if d.enabled and d.cursor.enabled and not GUI:IsUnlocked() then
        c.curX = nil
        -- hidden bars don't follow (ApplyBarAlpha switches it on again)
        c:SetScript("OnUpdate", (self.barAlpha[key] or 1) > 0 and FollowCursor or nil)
        return
    end
    c:SetScript("OnUpdate", nil)
    local p = self:GrowPoint(key)
    local holder = GUI:GetMover(self:MoverKey(key))
    c:ClearAllPoints()
    if holder then c:SetPoint(p, holder, p, 0, 0) else c:SetPoint("CENTER") end
end

function CDM:EnsureBar(key)
    if not self:BarDB(key) then return nil end
    local c = self.containers[key]
    local mk = self:MoverKey(key)
    if not c then
        GUI:CreateMover(mk, "Cooldowns: " .. self:BarLabel(key), 120, 36, DefaultPos(key))
        c = CreateFrame("Frame", nil, UIParent)
        c:SetSize(1, 1)
        c:SetFrameStrata("MEDIUM")
        c:EnableMouse(false)
        c.barKey = key
        local bg = CreateFrame("Frame", nil, c)
        bg:SetFrameStrata("LOW")
        bg:EnableMouse(false)
        GUI:CreateBackdrop(bg)
        bg:Hide()
        c.bg = bg
        self.containers[key] = c
        if self.EditTabs then GUI:SetMoverSettings(mk, self:EditTabs(key)) end
    end
    if GUI.SetMoverLabel then GUI:SetMoverLabel(mk, "Cooldowns: " .. self:BarLabel(key)) end
    self:AnchorContainer(key)
    local d = self:BarDB(key)
    GUI:SetMoverEnabled(mk, d.enabled and not d.cursor.enabled)
    c:Show()
    return c
end

-- a custom bar was deleted (frames can't be freed: keep the container)
function CDM:ReleaseBar(key)
    local c = self.containers[key]
    if c then
        c:SetScript("OnUpdate", nil)
        c.bg:Hide()
    end
    self.barItems[key], self.layoutItems[key] = nil, nil
    GUI:SetMoverEnabled(self:MoverKey(key), false)
end

-- after profile switches: movers of bars that don't exist here go quiet
function CDM:SyncMovers()
    for key in pairs(self.containers) do
        local d = self:BarDB(key)
        if d then
            self:EnsureBar(key)
        else
            self:ReleaseBar(key)
        end
    end
end

GUI:On("MOVER_MOVED", CDM.containers, function(_, _, moverKey)
    if type(moverKey) ~= "string" or moverKey:sub(1, 4) ~= "CDM_" then return end
    local key = moverKey:sub(5)
    if CDM.containers[key] then
        C_Timer.After(0, function() CDM:EnsureMoverPoint(key) end)
    end
end)

-------------------------------------------------------------------------------
-- Layout (integer physical pixels; icons placed from TOPLEFT)
-------------------------------------------------------------------------------
local NO_ITEMS = {}
local function Snap(v, px) return U.Round(v / px) * px end   -- hoisted: no closure per layout

function CDM:LayoutBar(key)
    local c = self.containers[key]
    local d = self:BarDB(key)
    if not c or not d then return end
    local items = self.layoutItems[key] or NO_ITEMS
    local px = GUI:Pixel(UIParent)
    local size, sp = Snap(d.iconSize, px), Snap(d.spacing, px)
    local n = #items
    local W, H

    if n == 0 then
        -- keep the stale size (transient while pools refill); Edit Mode shows one slot
        if GUI:IsUnlocked() or not c.sized then
            W, H = size, size
        else
            W, H = c:GetSize()
        end
    else
        local vertical = d.orientation == "VERTICAL"
        local perLine = ceil(n / U.Clamp(d.rows or 1, 1, 6))
        local lines = ceil(n / perLine)
        local step = size + sp
        local mainLen = perLine * step - sp
        local crossLen = lines * step - sp
        local grow, rowGrow = d.grow, d.rowGrow
        for i, it in ipairs(items) do
            local idx = i - 1
            local line, pos = floor(idx / perLine), idx % perLine
            local inLine = (line == lines - 1) and (n - line * perLine) or perLine
            local lineLen = inLine * step - sp
            local m
            if grow == "LEFT" or grow == "UP" then
                m = mainLen - size - pos * step
            elseif grow == "CENTER" then
                m = Snap((mainLen - lineLen) / 2, px) + pos * step
            else
                m = pos * step
            end
            local cr
            if rowGrow == "UP" or rowGrow == "LEFT" then
                cr = crossLen - size - line * step
            else
                cr = line * step
            end
            if vertical then
                self:PlaceFrame(it.frame, c, cr, m, size, size)
            else
                self:PlaceFrame(it.frame, c, m, cr, size, size)
            end
        end
        if vertical then W, H = crossLen, mainLen else W, H = mainLen, crossLen end
    end

    W, H = max(W or size, px), max(H or size, px)
    -- only we size the container: skip unchanged sizes
    if c.sizeW ~= W or c.sizeH ~= H then
        c.sizeW, c.sizeH = W, H
        c:SetSize(W, H)
    end
    c.sized = true
    if c.lastW ~= W or c.lastH ~= H then
        c.lastW, c.lastH = W, H
        GUI:SetMoverSize(self:MoverKey(key), W, H)
    end
    local p = self:GrowPoint(key)
    if c.growPoint ~= p then
        c.growPoint = p
        self:AnchorContainer(key)
        self:EnsureMoverPoint(key)
    end
    self:ApplyBarBackground(key)
end

-------------------------------------------------------------------------------
-- Bar background
-------------------------------------------------------------------------------
function CDM:ApplyBarBackground(key)
    local c = self.containers[key]
    local d = self:BarDB(key)
    if not c or not d then return end
    local bg = d.barBg
    local any = #(self.layoutItems[key] or {}) > 0
    if not bg.show or not (any or GUI:IsUnlocked()) then
        c.bg:Hide()
        return
    end
    local pad = bg.padding or 0
    c.bg:ClearAllPoints()
    c.bg:SetPoint("TOPLEFT", c, "TOPLEFT", -pad, pad)
    c.bg:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", pad, -pad)
    local col = bg.color
    GUI:SetBackdropColor(c.bg, col[1], col[2], col[3], col[4] or 0.5)
    GUI:SetBorderSize(c.bg, bg.border and 1 or 0)
    GUI:SetBorderColor(c.bg, GUI.Theme:Color("border"))
    c.bg:SetAlpha(self.barAlpha[key] or 1)
    c.bg:Show()
end

-------------------------------------------------------------------------------
-- Visibility (alpha only: icons stay children of Blizzard's viewers)
-------------------------------------------------------------------------------
local function InVehicle()
    if UnitHasVehicleUI and SafeCall(UnitHasVehicleUI, "player") then return true end
    local AB = C_ActionBar
    if AB then
        if AB.HasVehicleActionBar and SafeCall(AB.HasVehicleActionBar) then return true end
        if AB.HasOverrideActionBar and SafeCall(AB.HasOverrideActionBar) then return true end
    end
    return false
end
CDM.InVehicle = InVehicle

function CDM:BarVisible(key)
    local d = self:BarDB(key)
    if not d or not d.enabled then return false end
    if GUI:IsUnlocked() then return true end
    if d.visibility == "hidden" then return false end
    if d.visibility == "combat" and not self.inCombat then return false end
    if d.visibility == "nocombat" and self.inCombat then return false end
    if d.hidePetBattle and C_PetBattles and SafeCall(C_PetBattles.IsInBattle) then return false end
    if d.hideVehicle and InVehicle() then return false end
    if d.hideMounted and SafeCall(IsMounted) then return false end
    if d.hideNoTarget and not SafeCall(UnitExists, "target") then return false end
    return true
end

function CDM:BarAlpha(key)
    if not self:BarVisible(key) then return 0 end
    local d = self:BarDB(key)
    local a = d.alpha or 1
    if d.fadeOOC and not self.inCombat and not GUI:IsUnlocked() then a = math.min(a, d.oocAlpha or 0.4) end
    return a
end

function CDM:ApplyBarAlpha(key)
    local a = self:BarAlpha(key)
    self.barAlpha[key] = a
    for _, it in ipairs(self.layoutItems[key] or {}) do
        pcall(it.frame.SetAlpha, it.frame, a)
    end
    local c = self.containers[key]
    if c then
        c.bg:SetAlpha(a)
        local d = self:BarDB(key)
        if d and d.enabled and d.cursor.enabled and not GUI:IsUnlocked() then
            local want = a > 0 and FollowCursor or nil
            if c:GetScript("OnUpdate") ~= want then
                c.curX = nil
                c:SetScript("OnUpdate", want)
            end
        end
    end
end

function CDM:ApplyVisibility()
    if not self.isSetup then return end
    local votes = {}
    for _, key in ipairs(self:BarKeys()) do
        self:ApplyBarAlpha(key)
        local a = self.barAlpha[key] or 0
        for _, it in ipairs(self.layoutItems[key] or {}) do
            local v = it.viewer
            if v then votes[v] = votes[v] or (a > 0) end
        end
    end
    self:ApplyViewerAlpha(votes)
    if self.RefreshTrackingVisibility then self:RefreshTrackingVisibility() end
    if self.UpdateRotationVisibility then self:UpdateRotationVisibility() end
end

-------------------------------------------------------------------------------
-- Appearance refresh of one bar (option changes): skin + layout + alpha
-------------------------------------------------------------------------------
function CDM:RestyleBar(key)
    if not self.containers[key] then self:EnsureBar(key) end
    local d = self:BarDB(key)
    if not d then return end
    for _, it in ipairs(self.layoutItems[key] or {}) do
        if it.own and self.UpdateOwnFrame then self:UpdateOwnFrame(it.frame) end
        self:SkinIcon(it.frame, key)
    end
    self:AnchorContainer(key)
    GUI:SetMoverEnabled(self:MoverKey(key), d.enabled and not d.cursor.enabled)
    self:LayoutBar(key)
    self:ApplyBarAlpha(key)
end

CDM.broken = nil
