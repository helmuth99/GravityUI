-------------------------------------------------------------------------------
-- GravityUI - Forever: Mana Cost Preview
-- While you cast, the part of the power bar on the GravityUI player frame
-- that the spell will cost is marked: a half-transparent overlay from the
-- current fill edge backwards (follows reverse fill / vertical bars). A
-- second color warns when you cannot afford the spell.
-- Cost: C_Spell.GetSpellPowerCost (fallback GetSpellPowerCost), the entry
-- of the power type the bar shows. Without the Unit Frames module, the
-- player frame or its power bar the feature does nothing.
--
-- The overlay lives in an own clip frame on the oUF power bar (our frame,
-- no Blizzard frame is touched). Max power goes straight into the overlay's
-- StatusBar (secret-safe); comparisons only with plain values.
-------------------------------------------------------------------------------
local _, GUI = ...
if not GUI.isForever then return end
local FV = GUI:GetModule("Forever")
if not FV then return end

local T = GUI.Theme
local Plain = FV.Plain
local pcall, ipairs, type = pcall, ipairs, type

local CAST_EVENTS = {
    "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
    "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP",
}

local function CostAPI()
    local CS = rawget(_G, "C_Spell")
    return (CS and CS.GetSpellPowerCost) or rawget(_G, "GetSpellPowerCost")
end

local PC = FV:RegisterFeature({
    key = "powerCost",
    label = "Mana Cost",
    order = 20,
    desc = "Marks the mana (power) the spell you are casting will cost on the power bar of the GravityUI player frame.",
    keywords = "mana cost preview power bar spell cast player frame",
    defaults = {
        enabled = false,
        color = { 1, 1, 1, 0.45 },
        warn = true,                      -- other color when the spell is not affordable
        warnColor = { 1, 0.2, 0.2, 0.55 },
        texture = "",                     -- "" = theme statusbar
    },
    available = function()
        if CostAPI() then return true end
        return false, "The spell cost API is not available in this client"
    end,
})

-------------------------------------------------------------------------------
-- Power bar of the GravityUI player frame (nil: nothing to do)
-------------------------------------------------------------------------------
local function PowerBar()
    local UF = GUI:GetModule("UnitFrames")
    if not (UF and UF:IsEnabled() and UF.frames) then return nil end
    local frame = UF.frames.player
    local power = frame and frame.Power
    if not (power and power.GetStatusBarTexture) then return nil end
    if frame.IsElementEnabled and not frame:IsElementEnabled("Power") then return nil end
    if not power:IsVisible() then return nil end
    return power
end

local overlays = setmetatable({}, { __mode = "k" })   -- power bar -> { clip, bar }

local function Overlay(power)
    local o = overlays[power]
    if o then return o end
    local clip = CreateFrame("Frame", nil, power)
    clip:SetAllPoints(power)
    clip:SetClipsChildren(true)
    -- above the bar, below its text layer (+6)
    clip:SetFrameLevel(power:GetFrameLevel() + 2)
    local bar = CreateFrame("StatusBar", nil, clip)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    clip:Hide()
    o = { clip = clip, bar = bar }
    overlays[power] = o
    return o
end

local function HideAll()
    for _, o in pairs(overlays) do o.clip:Hide() end
end

-------------------------------------------------------------------------------
-- Cost of a spell in the given power type (may be secret; nil = none)
-------------------------------------------------------------------------------
local function SpellCost(spellID, ptype)
    local fn = CostAPI()
    if not fn then return nil end
    local ok, list = pcall(fn, spellID)
    if not ok or type(list) ~= "table" then return nil end
    for _, c in ipairs(list) do
        if type(c) == "table" then
            local t, cost = c.type, c.cost
            -- costs that only apply with an aura you do not have are skipped
            local aura, has = c.requiredAuraID, c.hasRequiredAura
            local skip = Plain(aura) and aura ~= 0 and Plain(has) and not has
            if not skip and Plain(t) and t == ptype and cost ~= nil then
                if not Plain(cost) then return cost end
                if cost > 0 then return cost end
            end
        end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Show / hide
-------------------------------------------------------------------------------
local function BarTexture(db)
    if db.texture and db.texture ~= "" then return GUI.Media:Statusbar(db.texture) end
    return T:Statusbar()
end

function PC:Show(spellID)
    local power = PowerBar()
    if not power then HideAll() return end
    local ptype = UnitPowerType("player")
    if not Plain(ptype) then HideAll() return end
    local cost = SpellCost(spellID, ptype)
    if cost == nil then HideAll() return end
    local db = self:DB()
    local o = Overlay(power)
    local bar, tex = o.bar, power:GetStatusBarTexture()
    if not tex then HideAll() return end
    -- grow from the fill edge back into the filled part
    local vertical = power.GetOrientation and power:GetOrientation() == "VERTICAL"
    local rev = power.GetReverseFill and power:GetReverseFill() and true or false
    bar:ClearAllPoints()
    if vertical then
        bar:SetOrientation("VERTICAL")
        bar:SetPoint("LEFT")
        bar:SetPoint("RIGHT")
        bar:SetPoint(rev and "BOTTOM" or "TOP", tex, rev and "BOTTOM" or "TOP")
        bar:SetHeight(math.max(1, power:GetHeight()))
    else
        bar:SetOrientation("HORIZONTAL")
        bar:SetPoint("TOP")
        bar:SetPoint("BOTTOM")
        bar:SetPoint(rev and "LEFT" or "RIGHT", tex, rev and "LEFT" or "RIGHT")
        bar:SetWidth(math.max(1, power:GetWidth()))
    end
    bar:SetReverseFill(not rev)
    bar:SetStatusBarTexture(BarTexture(db))
    local maxP = UnitPowerMax("player", ptype)
    if not pcall(bar.SetMinMaxValues, bar, 0, maxP) then HideAll() return end
    if not pcall(bar.SetValue, bar, cost) then HideAll() return end
    -- not affordable (plain values only)
    local c = db.color
    if db.warn and Plain(cost) then
        local cur = UnitPower("player", ptype)
        if Plain(cur) and cost > cur then c = db.warnColor end
    end
    c = c or { 1, 1, 1, 0.45 }
    bar:SetStatusBarColor(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 0.45)
    o.clip:Show()
    self.shownSpell = spellID
end

function PC:Hide()
    self.castGUID, self.shownSpell = nil, nil
    HideAll()
end

-- the cast in progress (enabling mid-cast, settings changed)
local function CurrentCast()
    if not UnitCastingInfo then return nil end
    local ok, name, _, _, _, _, _, castID, _, spellID = pcall(UnitCastingInfo, "player")
    if not ok or name == nil then return nil end
    return castID, spellID
end

-------------------------------------------------------------------------------
-- Feature lifecycle
-------------------------------------------------------------------------------
local function OnCast(_, ev, _, castGUID, spellID)
    if ev == "UNIT_SPELLCAST_START" then
        if spellID == nil or not Plain(spellID) then PC:Hide() return end
        PC.castGUID = Plain(castGUID) and castGUID or nil
        PC:Show(spellID)
        return
    end
    -- a channel pays up front: nothing left to preview
    if ev == "UNIT_SPELLCAST_CHANNEL_START" or ev == "UNIT_SPELLCAST_CHANNEL_STOP" then
        PC:Hide()
        return
    end
    -- events of another spell (an instant / a refused cast while casting)
    -- must not end the preview of the cast in progress
    if PC.castGUID and castGUID ~= nil and Plain(castGUID) and castGUID ~= PC.castGUID then
        return
    end
    PC:Hide()
end

local function OnPower()
    if PC.shownSpell then PC:Show(PC.shownSpell) end
end

function PC:Start()
    for _, ev in ipairs(CAST_EVENTS) do
        GUI:RegisterUnitEvent(ev, self, OnCast, "player")
    end
    GUI:RegisterUnitEvent("UNIT_DISPLAYPOWER", self, OnPower, "player")
    GUI:RegisterUnitEvent("UNIT_MAXPOWER", self, OnPower, "player")
    GUI:RegisterEvent("PLAYER_ENTERING_WORLD", self, function() PC:Hide() end)
end

function PC:Stop()
    self:Hide()
end

function PC:Apply()
    local castID, spellID = CurrentCast()
    if spellID ~= nil and Plain(spellID) then
        self.castGUID = Plain(castID) and castID or nil
        self:Show(spellID)
    else
        self:Hide()
    end
end

-------------------------------------------------------------------------------
-- Options (page tab)
-------------------------------------------------------------------------------
local function Textures()
    local out = { { value = "", text = "Theme statusbar" } }
    for _, it in ipairs(GUI.Widgets:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

function PC:Sections(L, O)
    local r = O.Ref(self)
    local S = L:Section("Mana Cost")
    O.Note(S, "While you cast, the part of your power bar the spell will cost is marked on the GravityUI player frame. "
        .. "Needs the Unit Frames module with the player frame and its power bar.")
    S:Toggle("Enable Mana Cost", O.Get(r, "enabled"), O.Set(self, r, "enabled"))

    S = L:Section("Look")
    S:Color("Color", O.CGet(r, "color"), O.CSet(self, r, "color"), true)
    S:Toggle("Warn when not affordable", O.Get(r, "warn"), O.Set(self, r, "warn"),
        "Other color when the spell costs more than you have.")
    S:DependsOn(S:Color("Warning color", O.CGet(r, "warnColor"), O.CSet(self, r, "warnColor"), true),
        function() return r().warn end)
    S:Dropdown("Texture", Textures, O.Get(r, "texture"), O.Set(self, r, "texture"))
    local UF = GUI:GetModule("UnitFrames")
    if not (UF and UF:IsEnabled()) then
        O.Note(S, "|cffff8800The Unit Frames module is off: nothing to mark.|r")
    end
end
