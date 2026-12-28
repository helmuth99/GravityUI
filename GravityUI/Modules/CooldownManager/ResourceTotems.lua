-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: Resources - totem bar
--   Own icons for the totem slots (shaman totems, monk statues, druid
--   mushrooms, ... whatever the game puts into a totem slot).
--   Durations: GetTotemDuration -> Cooldown:SetCooldownFromDurationObject,
--   timer numbers are the cooldown's own countdown text (secret-safe).
--   Presence: GetTotemInfo; a secret "have totem" flag goes to
--   SetAlphaFromBoolean instead of Lua tests.
--   Right-click to destroy: invisible SecureActionButtons (type
--   "destroytotem"), placed out of combat on fixed slot positions.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken or not CDM.RES then return end
CDM.broken = true

local RES = CDM.RES
local issecretvalue = issecretvalue or function() return false end
local pcall, ipairs, max, floor, type = pcall, ipairs, math.max, math.floor, type

local MOVER = "RES_Totems"
local PREVIEW_ICON = "Interface\\Icons\\Spell_Nature_StoneSkinTotem"

local TB = { slots = {}, clicks = {} }
RES.TotemBar = TB

local function DB() return RES:TotemDB() end
local function NumSlots() return (type(MAX_TOTEMS) == "number" and MAX_TOTEMS > 0) and MAX_TOTEMS or 4 end

local function ClassAllowed()
    local db = DB()
    return db.enabled and db.classes[RES.class] ~= false
end

-- WoW Forever: GetTotemInfo reports "have" for the configured totem bar
-- slots too (no totem down: no name / icon) - only a slot with an icon counts.
-- Retail: the plain flag as it is.
local function Active(have, name, icon)
    if not GUI.isForever then return have end
    if not issecretvalue(have) and not have then return have end
    -- a plain empty icon / name wins over a (possibly secret) "have"
    if not issecretvalue(icon) and (icon == nil or icon == "" or icon == 0) then return false end
    if not issecretvalue(name) and name == "" then return false end
    return have
end

-------------------------------------------------------------------------------
-- Slot widgets
-------------------------------------------------------------------------------
local function ShowTooltip(owner, slot)
    if not DB().tooltip or GameTooltip:IsForbidden() then return end
    local ok, have, name, _, _, icon = pcall(GetTotemInfo, slot)
    if ok then have = Active(have, name, icon) end
    if not ok or (not issecretvalue(have) and not have) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMRIGHT")
    pcall(GameTooltip.SetTotem, GameTooltip, slot)
    GameTooltip:Show()
end

local function Slot(i)
    local s = TB.slots[i]
    if s then return s end
    local f = CreateFrame("Frame", nil, TB.root)
    GUI:CreateBackdrop(f)
    local icon = f:CreateTexture(nil, "ARTWORK")
    local cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    cd:SetDrawEdge(false)
    if cd.SetDrawBling then cd:SetDrawBling(false) end
    cd:SetReverse(false)
    f:SetScript("OnEnter", function(self) ShowTooltip(self, i) end)
    f:SetScript("OnLeave", GameTooltip_Hide)
    s = { frame = f, icon = icon, cd = cd, slot = i }
    TB.slots[i] = s
    return s
end

-- secure click catcher for one slot (created / moved out of combat only)
local function Click(i)
    local b = TB.clicks[i]
    if b then return b end
    if InCombatLockdown() then return nil end
    b = CreateFrame("Button", "GravityUI_TotemClick" .. i, UIParent, "SecureActionButtonTemplate")
    b:RegisterForClicks("RightButtonUp", "RightButtonDown")
    b:SetAttribute("type2", "destroytotem")
    b:SetAttribute("totem-slot", i)
    -- only right clicks are ours; everything else reaches the world below
    if b.SetPassThroughButtons then pcall(b.SetPassThroughButtons, b, "LeftButton", "MiddleButton", "Button4", "Button5") end
    b:SetScript("OnEnter", function(self) ShowTooltip(self, i) end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:Hide()
    TB.clicks[i] = b
    return b
end

local function StyleSlot(s)
    local db = DB()
    local size = db.iconSize
    s.frame:SetSize(size, size)
    GUI:SetBackdropColor(s.frame, 0, 0, 0, 1)
    GUI:SetBorderSize(s.frame, db.border.size or 1)
    local r, g, b = RES:BorderColor(db.border)
    GUI:SetBorderColor(s.frame, r, g, b, 1)
    local inset = RES.BorderInset(s.frame, db.border)
    s.icon:ClearAllPoints()
    s.icon:SetPoint("TOPLEFT", inset, -inset)
    s.icon:SetPoint("BOTTOMRIGHT", -inset, inset)
    local z = db.zoom or 0.08
    s.icon:SetTexCoord(z, 1 - z, z, 1 - z)
    s.cd:ClearAllPoints()
    s.cd:SetAllPoints(s.icon)
    s.cd:SetDrawSwipe(db.swipe and true or false)
    s.cd:SetSwipeColor(0, 0, 0, db.swipeAlpha or 0.6)
    s.cd:SetHideCountdownNumbers(not (db.timer.show ~= false))
    local fs = s.cd.GetCountdownFontString and s.cd:GetCountdownFontString()
    if fs then
        CDM:ApplyFont(fs, db.timer)
        fs:ClearAllPoints()
        fs:SetPoint(db.timer.point or "CENTER", s.frame, db.timer.point or "CENTER", db.timer.x or 0, db.timer.y or 0)
    end
    s.frame:EnableMouse(db.tooltip and not db.clickDestroy and true or false)
end

-------------------------------------------------------------------------------
-- Layout
-------------------------------------------------------------------------------
local function Offsets(index, count)
    local db = DB()
    local step = db.iconSize + db.spacing
    local total = count * db.iconSize + max(0, count - 1) * db.spacing
    local full = NumSlots() * db.iconSize + (NumSlots() - 1) * db.spacing
    local start = 0
    if db.grow == "CENTER" then start = (full - total) / 2
    elseif db.grow == "END" then start = full - total end
    return start + (index - 1) * step
end

local function Place(frame, pos)
    local db = DB()
    frame:ClearAllPoints()
    if db.orientation == "VERTICAL" then
        frame:SetPoint("TOP", TB.root, "TOP", 0, -pos)
    else
        frame:SetPoint("LEFT", TB.root, "LEFT", pos, 0)
    end
end

-- fixed layout: every slot keeps its place (needed for the secure buttons)
local function FixedLayout()
    local n = NumSlots()
    for i = 1, n do Place(Slot(i).frame, Offsets(i, n)) end
end

local function PlaceClicks()
    local db = DB()
    if InCombatLockdown() then TB.clicksDirty = true return end
    TB.clicksDirty = nil
    local want = db.clickDestroy and ClassAllowed()
    TB.anyClickShown = want and true or false
    for i = 1, NumSlots() do
        local b = want and Click(i) or TB.clicks[i]
        if b then
            if want then
                b:ClearAllPoints()
                b:SetAllPoints(Slot(i).frame)
                b:SetFrameStrata(db.strata or "MEDIUM")
                b:SetFrameLevel(TB.root:GetFrameLevel() + 10)
                b:Show()
            else
                b:Hide()
                b:ClearAllPoints()
            end
        end
    end
end

function RES:RefreshTotems()
    if not TB.root then return end
    local db = DB()
    -- secure click buttons are anchored to the slots: no geometry changes in combat
    if InCombatLockdown() and TB.anyClickShown then
        TB.clicksDirty = true
        self:UpdateTotems()
        self:ApplyTotemVisibility()
        return
    end
    local allowed = ClassAllowed()
    GUI:SetMoverEnabled(MOVER, db.enabled and true or false)
    local n = NumSlots()
    local size, sp = db.iconSize, db.spacing
    local long = n * size + (n - 1) * sp
    local w, h = long, size
    if db.orientation == "VERTICAL" then w, h = size, long end
    TB.root:SetSize(w, h)
    TB.root:SetFrameStrata(db.strata or "MEDIUM")
    if TB.lastW ~= w or TB.lastH ~= h then
        TB.lastW, TB.lastH = w, h
        GUI:SetMoverSize(MOVER, w, h)
    end
    TB.root:SetShown(allowed or (GUI:IsUnlocked() and db.enabled) or false)
    for i = 1, n do StyleSlot(Slot(i)) end
    FixedLayout()
    PlaceClicks()
    self:UpdateTotems()
    self:ApplyTotemVisibility()
    self:ApplyBlizzardTotemFrame()
end

function RES:UpdateTotems()
    if not TB.root or not TB.root:IsShown() then return end
    local db = DB()
    local n = NumSlots()
    if GUI:IsUnlocked() and not ClassAllowed() then
        for i = 1, n do
            local s = Slot(i)
            s.icon:SetTexture(PREVIEW_ICON)
            s.frame:SetAlpha(i <= 3 and 1 or 0.35)
            s.cd:Clear()
        end
        return
    end
    local collapse = db.collapse and not db.clickDestroy and not (InCombatLockdown() and TB.anyClickShown)
    local shown = 0
    local plain = true
    for i = 1, n do
        local s = Slot(i)
        local ok, have, name, _, _, icon = pcall(GetTotemInfo, i)
        if not ok then have = false else have = Active(have, name, icon) end
        local dur
        if GetTotemDuration then
            local okD, d = pcall(GetTotemDuration, i)
            if okD then dur = d end
        end
        if issecretvalue(have) then
            plain = false
            -- 12.2: haveTotem carries Toggle and the icon Asset (71601 docs);
            -- a refusal shows the slot with our own art instead of an error
            if GUI.is122 then
                if not GUI.Compat.SafeSet(s.frame, "SetAlphaFromBoolean", have, 1, 0) then s.frame:SetAlpha(1) end
                if not GUI.Compat.SafeSet(s.icon, "SetTexture", icon) then s.icon:SetTexture(PREVIEW_ICON) end
            else
                s.frame:SetAlphaFromBoolean(have, 1, 0)
                s.icon:SetTexture(icon)
            end
        else
            if have then
                shown = shown + 1
                s.icon:SetTexture(icon)
                s.frame:SetAlpha(1)
            else
                s.frame:SetAlpha(GUI:IsUnlocked() and 0.35 or 0)
            end
        end
        if dur and type(dur) ~= "boolean" and s.cd.SetCooldownFromDurationObject then
            if not pcall(s.cd.SetCooldownFromDurationObject, s.cd, dur) then s.cd:Clear() end
        else
            s.cd:Clear()
        end
    end
    -- packed layout (plain presence only); grow = CENTER / END needs the count
    if collapse and plain then
        local k = 0
        for i = 1, n do
            local s = TB.slots[i]
            local ok, have, name, _, _, icon = pcall(GetTotemInfo, i)
            if ok then have = Active(have, name, icon) end
            if ok and have and not issecretvalue(have) then
                k = k + 1
                Place(s.frame, Offsets(k, shown))
            end
        end
    elseif collapse and not plain then
        FixedLayout()
    end
end

function RES:ApplyTotemVisibility()
    if not TB.root then return end
    local db = DB()
    local a = db.alpha or 1
    if not GUI:IsUnlocked() and (RES:InPetBattle() or RES:InVehicle()) then a = 0 end
    TB.root:SetAlpha(a)
end

-- Blizzard's own totem frame: alpha only (no Hide / SetParent on it)
function RES:ApplyBlizzardTotemFrame()
    local tf = _G.TotemFrame
    if not tf or not TB.root then return end
    local hide = DB().hideBlizzard and ClassAllowed()
    if hide and not TB.tfHooked then
        TB.tfHooked = true
        tf:HookScript("OnShow", function(self)
            if TB.tfHidden then self:SetAlpha(0) end
        end)
    end
    if hide then
        TB.tfHidden = true
        tf:SetAlpha(0)
    elseif TB.tfHidden then
        TB.tfHidden = nil
        tf:SetAlpha(1)
    end
end

-------------------------------------------------------------------------------
-- Setup
-------------------------------------------------------------------------------
local Events = {}
function RES:SetupTotems()
    if TB.root then return end
    local holder = GUI:CreateMover(MOVER, "Resources: Totems", 128, 30, { "TOP", "CENTER", -200, -210 })
    local root = CreateFrame("Frame", nil, UIParent)
    root:SetPoint("CENTER", holder, "CENTER")
    root:EnableMouse(false)
    TB.root = root
    if self.TotemEditTabs then GUI:SetMoverSettings(MOVER, self:TotemEditTabs()) end
    GUI:RegisterEvent("PLAYER_TOTEM_UPDATE", Events, function() RES:UpdateTotems() end)
    GUI:RegisterEvent("PLAYER_ENTERING_WORLD", Events, function() C_Timer.After(1, function() RES:UpdateTotems() end) end)
    GUI:RegisterEvent("PLAYER_REGEN_ENABLED", Events, function()
        if TB.clicksDirty then RES:RefreshTotems() end
    end)
    self:RefreshTotems()
end

CDM.broken = nil
