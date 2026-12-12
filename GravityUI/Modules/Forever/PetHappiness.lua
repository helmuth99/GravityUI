-------------------------------------------------------------------------------
-- GravityUI - Forever: Pet Happiness
-- Your hunter pet's happiness as an icon (happy / content / unhappy) with a
-- tooltip (state, damage it deals, loyalty, diet). Two places:
--   frame       on the GravityUI pet frame - the oUF element "Happiness"
--               (Libs\oUF\elements\happiness.lua) does the updates
--   standalone  an own Edit Mode element "Pet Happiness" (group "Forever")
-- Only for hunters and only where the client has pet happiness (feature
-- check, no version check).
-------------------------------------------------------------------------------
local _, GUI = ...
if not GUI.isForever then return end
local FV = GUI:GetModule("Forever")
if not FV then return end

local Plain = FV.Plain
local pcall, type, floor = pcall, type, math.floor

local function HappinessAPI()
    local PI = rawget(_G, "C_PetInfo")
    return (PI and PI.GetPetHappiness) or rawget(_G, "GetPetHappiness")
end

local function PlayerClass()
    local fn = rawget(_G, "UnitClassBase")
    local class = fn and fn("player")
    if not (Plain(class) and class) then class = select(2, UnitClass("player")) end
    return Plain(class) and class or nil
end

local PH = FV:RegisterFeature({
    key = "petHappiness",
    label = "Pet Happiness",
    order = 30,
    desc = "Your hunter pet's happiness as an icon with a tooltip, on the pet frame or as an own element.",
    keywords = "pet happiness happy content unhappy hunter loyalty diet food feed",
    defaults = {
        enabled = false,
        mode = "frame",                 -- frame (GravityUI pet frame) | standalone (own element)
        size = 18,
        anchor = "TOPRIGHT",            -- point on the pet frame
        x = 2,
        y = 2,
        onlyUnhappy = false,            -- hide while the pet is happy
        tooltip = true,
    },
    mover = { key = "FV_PetHappiness", label = "Pet Happiness", w = 20, h = 20,
              default = { "CENTER", "CENTER", 0, -170 } },
    available = function()
        if not HappinessAPI() then return false, "Pet happiness is not available in this client" end
        if PlayerClass() ~= "HUNTER" then return false, "Hunters only" end
        return true
    end,
})
PH.ownPosition = true     -- the position section only applies to the own element

function PH:UsesMover()
    return GUI.db and self:DB().mode == "standalone" or false
end

-- switched on from the Edit Mode element list: as own element
function PH:OnMoverSwitchedOn()
    self:DB().mode = "standalone"
end

-------------------------------------------------------------------------------
-- Values / icons
-------------------------------------------------------------------------------
-- happiness (1 unhappy, 2 content, 3 happy), damage %, loyalty rate (plain or nil)
local function Read()
    local fn = HappinessAPI()
    if not fn then return nil end
    local ok, h, dmg, loyalty = pcall(fn)
    if not ok or not Plain(h) or type(h) ~= "number" then return nil end
    return h, Plain(dmg) and dmg or nil, Plain(loyalty) and loyalty or nil
end

local function Flag(v) return Plain(v) and v and true or false end

local function HunterPet()
    if not Flag(UnitExists("pet")) then return false end
    if HasPetUI then
        local ok, _, isHunter = pcall(HasPetUI)
        if ok and Plain(isHunter) then return isHunter and true or false end
    end
    return true
end

local ATLAS = { [1] = "UI-PetMad", [2] = "UI-PetNeutral", [3] = "UI-PetHappiness" }
local FALLBACK = "Interface\\PetPaperDollFrame\\UI-PetHappiness"
local COORDS = {
    [1] = { 0.375, 0.5625, 0, 0.359375 }, [2] = { 0.1875, 0.375, 0, 0.359375 }, [3] = { 0, 0.1875, 0, 0.359375 },
}
local NAMES = { [1] = "Unhappy", [2] = "Content", [3] = "Happy" }

local atlasOK
local function SetIcon(tex, h)
    if not ATLAS[h] then return false end
    if atlasOK == nil then
        local CT = rawget(_G, "C_Texture")
        local ok, info = false, nil
        if CT and CT.GetAtlasInfo then ok, info = pcall(CT.GetAtlasInfo, ATLAS[3]) end
        atlasOK = (ok and info ~= nil) and true or false
    end
    if atlasOK then
        tex:SetTexCoord(0, 1, 0, 1)
        tex:SetAtlas(ATLAS[h])
    else
        local c = COORDS[h]
        tex:SetTexture(FALLBACK)
        tex:SetTexCoord(c[1], c[2], c[3], c[4])
    end
    return true
end

local function StateText(h)
    return rawget(_G, "PET_HAPPINESS" .. h) or NAMES[h] or ""
end

-------------------------------------------------------------------------------
-- Tooltip
-------------------------------------------------------------------------------
local function Line(text) GameTooltip:AddLine(text, 1, 0.82, 0, true) end

local function FoodTypes()
    local PI = rawget(_G, "C_PetInfo")
    if PI and PI.GetPetFoodTypes then
        local ok, list = pcall(PI.GetPetFoodTypes)
        if ok and type(list) == "table" then return list end
    end
    local fn = rawget(_G, "GetPetFoodTypes")
    if fn then
        local res = { pcall(fn) }
        if table.remove(res, 1) then return res end
    end
    return nil
end

local function OnEnter(self)
    if not (PH:DB().tooltip and self.icon:IsShown()) then return end
    local h, dmg, loyalty = Read()
    if self.sample or not h then h, dmg, loyalty = 3, 125, 0 end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(StateText(h), 1, 1, 1)
    if dmg then
        local fmt = rawget(_G, "PET_DAMAGE_PERCENTAGE") or "Damage: %d%%"
        local ok, s = pcall(string.format, fmt, floor(dmg + 0.5))
        if ok then Line(s) end
    end
    local PI = rawget(_G, "C_PetInfo")
    local loyaltyFn = (PI and PI.GetPetLoyalty) or rawget(_G, "GetPetLoyalty")
    if loyaltyFn then
        local ok, name = pcall(loyaltyFn)
        if ok and Plain(name) and type(name) == "string" and name ~= "" then Line(name) end
    end
    if loyalty and loyalty < 0 then Line(rawget(_G, "LOSING_LOYALTY") or "Losing loyalty")
    elseif loyalty and loyalty > 0 then Line(rawget(_G, "GAINING_LOYALTY") or "Gaining loyalty") end
    local diet = not self.sample and FoodTypes()
    if diet and #diet > 0 then
        local ok, text = pcall(table.concat, diet, rawget(_G, "PET_FOOD_DELIMIT") or ", ")
        if ok then
            local fmt = rawget(_G, "PET_DIET_TEMPLATE") or "Diet: %s"
            local ok2, s = pcall(string.format, fmt, text)
            if ok2 then Line(s) end
        end
    end
    GameTooltip:Show()
end

local function OnLeave() GameTooltip:Hide() end

-- icon frame: tooltip on hover, clicks pass through (pet frame stays clickable)
local function NewWidget(parent)
    local w = CreateFrame("Frame", nil, parent)
    w:SetSize(18, 18)
    w.icon = w:CreateTexture(nil, "OVERLAY")
    w.icon:SetAllPoints()
    if w.SetMouseClickEnabled and w.SetMouseMotionEnabled then
        w:SetMouseClickEnabled(false)
        w:SetMouseMotionEnabled(true)
    end
    w:SetScript("OnEnter", OnEnter)
    w:SetScript("OnLeave", OnLeave)
    return w
end

-------------------------------------------------------------------------------
-- Mode "frame": oUF element on the GravityUI pet frame
-------------------------------------------------------------------------------
local function PetFrame()
    local UF = GUI:GetModule("UnitFrames")
    if not (UF and UF:IsEnabled() and UF.frames) then return nil end
    local f = UF.frames.pet
    if f and f.EnableElement and f.IsElementEnabled then return f end
    return nil
end

-- Edit Mode preview on the pet frame (Unit Frames test mode)
local function FrameSample()
    local UF = GUI:GetModule("UnitFrames")
    return GUI:IsUnlocked() and UF and UF.testMode and true or false
end

-- Happiness.PostUpdate: "only when not happy", icon fallback, preview
local function PostUpdate(element, happiness)
    local w = PH.attached
    if w then w.sample = nil end
    if FrameSample() then
        SetIcon(element, 3)
        element:Show()
        if w then w.sample = true end
        return
    end
    if not element:IsShown() then return end
    if not (Plain(happiness) and ATLAS[happiness]) then element:Hide() return end
    if PH:DB().onlyUnhappy and happiness == 3 then element:Hide() return end
    if not atlasOK then SetIcon(element, happiness) end
end

-- clients with the global GetPetHappiness only: own update for the element
local function OverrideUpdate(frame, _, unit)
    if frame.__unit ~= unit then return end
    local element = frame.Happiness
    local h = Read()
    if h and SetIcon(element, h) then element:Show() else element:Hide() end
    PostUpdate(element, h)
end

function PH:Attach()
    local frame = PetFrame()
    if not frame then return end
    local w = self.attached
    if not w or w.owner ~= frame then
        if InCombatLockdown() then
            GUI:RunOOC(function() if PH.running then PH:Apply() end end, "fv-pethappiness")
            return
        end
        if w then self:Detach() end
        w = NewWidget(frame)
        w.owner = frame
        w.icon.PostUpdate = PostUpdate
        local PI = rawget(_G, "C_PetInfo")
        if not (PI and PI.GetPetHappiness) then w.icon.Override = OverrideUpdate end
        self.attached = w
    end
    local db = self:DB()
    local size = math.max(8, tonumber(db.size) or 18)
    w:SetSize(size, size)
    w:SetFrameLevel(frame:GetFrameLevel() + 12)
    w:ClearAllPoints()
    w:SetPoint(db.anchor or "TOPRIGHT", frame, db.anchor or "TOPRIGHT", tonumber(db.x) or 0, tonumber(db.y) or 0)
    w:Show()
    frame.Happiness = w.icon
    if not frame:IsElementEnabled("Happiness") then frame:EnableElement("Happiness") end
    if frame:IsElementEnabled("Happiness") then
        if w.icon.ForceUpdate then w.icon:ForceUpdate() end
    elseif FrameSample() then
        PostUpdate(w.icon)
    else
        -- the frame sits on another unit (Edit Mode test mode ending): retry
        w.icon:Hide()
        if not self.retry then
            self.retry = true
            C_Timer.After(0.5, function()
                PH.retry = nil
                if PH.running and PH:DB().mode == "frame" then PH:Attach() end
            end)
        end
    end
end

function PH:Detach()
    local w = self.attached
    if not w then return end
    local frame = w.owner
    if frame and frame:IsElementEnabled("Happiness") then frame:DisableElement("Happiness") end
    if frame and frame.Happiness == w.icon then frame.Happiness = nil end
    w.icon:Hide()
    w:Hide()
end

-------------------------------------------------------------------------------
-- Mode "standalone": own Edit Mode element
-------------------------------------------------------------------------------
function PH:UpdateSolo()
    local w = self.solo
    if not w then return end
    local db = self:DB()
    local size = math.max(8, tonumber(db.size) or 18)
    w:SetSize(size, size)
    self:SetHolderSize(size, size)
    w.sample = nil
    if self:InEditMode() then
        SetIcon(w.icon, 3)
        w.icon:Show()
        w.sample = true
        w:Show()
        return
    end
    local h = HunterPet() and Read()
    if h and not (db.onlyUnhappy and h == 3) and SetIcon(w.icon, h) then
        w.icon:Show()
        w:Show()
    else
        w:Hide()
    end
end

function PH:ShowSolo()
    if not self.solo then
        local holder = self:Holder()
        self.solo = NewWidget(holder)
        self.solo:SetPoint("CENTER", holder, "CENTER")
        self.solo:Hide()
    end
    self:UpdateSolo()
end

-------------------------------------------------------------------------------
-- Feature lifecycle
-------------------------------------------------------------------------------
function PH:Start()
    GUI:RegisterUnitEvent("UNIT_HAPPINESS", self, function()
        if PH:DB().mode == "standalone" then PH:UpdateSolo() end
    end, "pet")
    -- pet summoned / dismissed, pet frame spawned later: (re)attach
    local function Again() PH:Apply() end
    GUI:RegisterUnitEvent("UNIT_PET", self, Again, "player")
    GUI:RegisterEvent("PLAYER_ENTERING_WORLD", self, Again)
end

function PH:Stop()
    self:Detach()
    if self.solo then self.solo:Hide() end
end

function PH:Apply()
    if self:DB().mode == "standalone" then
        self:Detach()
        self:ShowSolo()
    else
        if self.solo then self.solo:Hide() end
        self:Attach()
    end
end

-------------------------------------------------------------------------------
-- Options (page tab + Edit Mode panel)
-------------------------------------------------------------------------------
local MODES = {
    { value = "frame", text = "On the pet frame" },
    { value = "standalone", text = "Own element (Edit Mode)" },
}
local ANCHORS = {
    { value = "TOPRIGHT", text = "Top right" }, { value = "TOPLEFT", text = "Top left" },
    { value = "BOTTOMRIGHT", text = "Bottom right" }, { value = "BOTTOMLEFT", text = "Bottom left" },
    { value = "RIGHT", text = "Right" }, { value = "LEFT", text = "Left" },
    { value = "TOP", text = "Top" }, { value = "BOTTOM", text = "Bottom" }, { value = "CENTER", text = "Center" },
}

function PH:Sections(L, O, edit)
    local r = O.Ref(self)
    local W = GUI.Widgets
    local S = L:Section("Pet Happiness")
    O.Note(S, "Your hunter pet's happiness as an icon: happy, content or unhappy. Hover it for details "
        .. "(damage your pet deals, loyalty, diet).")
    local ok, reason = self:IsAvailable()
    if not ok and reason then O.Note(S, "|cffff8800" .. reason .. ".|r") end
    S:Toggle("Enable Pet Happiness", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    S:Dropdown("Show", MODES, O.Get(r, "mode"), O.Set(self, r, "mode"))
    if not edit then
        S:DependsOn(S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end),
            function() return r().mode == "standalone" end)
    end

    S = L:Section("Icon")
    S:Slider("Size", 10, 48, 1, O.Get(r, "size"), O.Set(self, r, "size"), nil, W.PX)
    S:Toggle("Only when not happy", O.Get(r, "onlyUnhappy"), O.Set(self, r, "onlyUnhappy"),
        "Hidden while your pet is happy.")
    S:Toggle("Tooltip", O.Get(r, "tooltip"), O.Set(self, r, "tooltip"), "Details when you hover the icon.")

    S = L:Section("On the Pet Frame")
    local onFrame = function() return r().mode == "frame" end
    S:DependAll(onFrame,
        S:Dropdown("Anchor", ANCHORS, O.Get(r, "anchor"), O.Set(self, r, "anchor")),
        S:Slider("Offset X", -100, 100, 1, O.Get(r, "x"), O.Set(self, r, "x")),
        S:Slider("Offset Y", -100, 100, 1, O.Get(r, "y"), O.Set(self, r, "y")))
    O.Note(S, "Needs the Unit Frames module with the pet frame switched on.")
    if not edit then O.Position(L, self) end
end
