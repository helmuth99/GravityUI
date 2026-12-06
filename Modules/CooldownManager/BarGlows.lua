-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: Bar Glows
--   glow an ability's action buttons (GravityUI action bars) and its icons on
--   our bars while a buff is active - or while it is missing.
-- The active state comes from Blizzard's buff viewers (combat-safe: tracked
-- buffs are computed by Blizzard), with a plain aura lookup as fallback.
-- Per spec: specs[id].barGlows = { { trigger, mode, target, style,
--   colorMode, color, combat }, ... }
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local issecretvalue = CDM.issecretvalue
local ID, SafeCall = CDM.ID, CDM.SafeCall
local U = GUI.Utils

local BG = {}
local overlays = U.WeakTable()     -- button / icon -> overlay frame
local lit = U.WeakTable()          -- overlay -> signature
local buttonMap = {}               -- ability spellID -> { button, ... }
local mapDirty = true
local activeCache = {}

-------------------------------------------------------------------------------
-- Data
-------------------------------------------------------------------------------
function CDM:BarGlowList(create)
    local s = self:SpecDB(create)
    return s and s.barGlows or nil
end

function CDM:AddBarGlow()
    local list = self:BarGlowList(true)
    if not list then
        self:Print("Your " .. self.SPEC_WORD .. " is not known yet - try again in a moment.")
        return nil
    end
    local g = self.db.barGlow
    local e = { trigger = 0, mode = "active", target = 0, style = g.style, colorMode = g.colorMode,
                color = U.DeepCopy(g.color), combat = false }
    list[#list + 1] = e
    self:RefreshBarGlows()
    return e
end

function CDM:RemoveBarGlow(e)
    local list = self:BarGlowList(false)
    if not list then return end
    for i = #list, 1, -1 do
        if list[i] == e then table.remove(list, i) end
    end
    self:RefreshBarGlows()
end

-------------------------------------------------------------------------------
-- Active buffs (viewer frames first, plain aura read as fallback)
-------------------------------------------------------------------------------
local function FrameActive(item)
    local ok, iid = pcall(function() return item.auraInstanceID end)
    if ok then
        if issecretvalue(iid) then return true end
        if iid ~= nil then return true end
    end
    local ok2, w = pcall(function() return item.wasSetFromAura end)
    if ok2 and not issecretvalue(w) and w == true then return true end
    return false
end

local function RebuildActive()
    wipe(activeCache)
    for _, name in ipairs({ "BuffIconCooldownViewer", CDM.BUFFBAR_VIEWER }) do
        local v = CDM:Viewer(name)
        local pool = v and v.itemFramePool
        if pool and pool.EnumerateActive then
            for item in pool:EnumerateActive() do
                if FrameActive(item) then
                    local ids = CDM:ResolveFrame(item)
                    for _, id in ipairs(ids) do activeCache[id] = true end
                end
            end
        end
    end
end

local function BuffActive(id)
    if activeCache[id] then return true end
    if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
        if ok and aura ~= nil then return true end
    end
    return false
end

-------------------------------------------------------------------------------
-- Targets
-------------------------------------------------------------------------------
local function SameSpell(a, b)
    if not a or not b then return false end
    if a == b then return true end
    local gb = C_Spell and C_Spell.GetBaseSpell
    if not gb then return false end
    local ba, bb = ID(SafeCall(gb, a)), ID(SafeCall(gb, b))
    return (ba and ba == b) or (bb and bb == a) or (ba ~= nil and ba == bb) or false
end

local function Targets()
    local out = {}
    for _, e in ipairs(CDM:BarGlowList(false) or {}) do
        local t = ID(e.target)
        if t then out[t] = true end
    end
    return out
end

local function RebuildButtonMap()
    mapDirty = false
    wipe(buttonMap)
    local targets = Targets()
    if not next(targets) then return end
    local AB = GUI:GetModule("ActionBars")
    if not (AB and AB:IsEnabled() and AB.active) then return end
    for _, btn in ipairs(AB.active) do
        local ok, slot = pcall(btn.GetAttribute, btn, "action")
        if ok and type(slot) == "number" and not issecretvalue(slot) then
            local sid = CDM.SlotSpell(slot)
            if sid then
                for t in pairs(targets) do
                    if SameSpell(sid, t) then
                        buttonMap[t] = buttonMap[t] or {}
                        table.insert(buttonMap[t], btn)
                    end
                end
            end
        end
    end
end

local function Overlay(owner)
    local o = overlays[owner]
    if not o then
        o = CreateFrame("Frame", nil, owner)
        o:SetAllPoints(owner)
        o:EnableMouse(false)
        overlays[owner] = o
    end
    o:SetFrameLevel(owner:GetFrameLevel() + 12)
    return o
end

-- our icons showing an ability (cached per reanchor pass)
local iconMap, iconGen = {}, -1
local function IconsFor(t)
    if iconGen ~= CDM.passGen then
        wipe(iconMap)
        iconGen = CDM.passGen
    end
    local list = iconMap[t]
    if list then return list end
    list = {}
    for f, d in pairs(CDM.claimed or {}) do
        for _, id in ipairs(d.ids or {}) do
            if SameSpell(id, t) then
                list[#list + 1] = f
                break
            end
        end
    end
    iconMap[t] = list
    return list
end

-------------------------------------------------------------------------------
-- Evaluation
-------------------------------------------------------------------------------
local want = {}    -- overlay -> entry (reused)
BG.sigs = setmetatable({}, { __mode = "k" })    -- entry -> glow signature

local function SigOf(e)
    local s = BG.sigs[e]
    if not s then
        s = tostring(e.style) .. tostring(e.colorMode) .. table.concat(e.color or {}, ",")
        BG.sigs[e] = s
    end
    return s
end

local function Evaluate()
    if CDM.Swapping() then return end   -- Forever dual-spec switch: no action slot reads
    if mapDirty then RebuildButtonMap() end
    RebuildActive()
    wipe(want)
    for _, e in ipairs(CDM:BarGlowList(false) or {}) do
        local trig, t = ID(e.trigger), ID(e.target)
        if trig and t and (not e.combat or CDM.inCombat) then
            local active = BuffActive(trig)
            local on = (e.mode == "missing") and not active or (e.mode ~= "missing" and active)
            if on then
                for _, btn in ipairs(buttonMap[t] or {}) do
                    if btn:IsVisible() then
                        local o = Overlay(btn)
                        want[o] = want[o] or e
                    end
                end
                for _, f in ipairs(IconsFor(t)) do
                    if CDM.claimed[f] then
                        local o = Overlay(f)
                        want[o] = want[o] or e
                    end
                end
            end
        end
    end
    for o, sig in pairs(lit) do
        local e = want[o]
        if not e or SigOf(e) ~= sig then
            CDM:StopGlow(o, "gcdmbg")
            lit[o] = nil
        end
    end
    for o, e in pairs(want) do
        if not lit[o] then
            CDM:StartGlow(o, e.style, CDM:GlowColor(e.colorMode, e.color), "gcdmbg")
            lit[o] = SigOf(e)
        end
    end
end

local ticker = CreateFrame("Frame")
ticker:Hide()
local acc = 0
ticker:SetScript("OnUpdate", function(_, el)
    acc = acc + el
    if acc < 0.1 then return end
    acc = 0
    local ok, err = pcall(Evaluate)
    if not ok then geterrorhandler()(err) end
end)

-- the ticker only runs while an entry with trigger + target can glow now
local function UpdateTicker()
    local any, anyNow = false, false
    for _, e in ipairs(CDM:BarGlowList(false) or {}) do
        if ID(e.trigger) and ID(e.target) then
            any = true
            if not e.combat or CDM.inCombat then anyNow = true end
        end
    end
    if not anyNow and ticker:IsShown() then
        -- clear the glows of entries that stop applying (combat ended)
        local ok, err = pcall(Evaluate)
        if not ok then geterrorhandler()(err) end
    end
    ticker:SetShown(anyNow)
    return any
end

function CDM:RefreshBarGlows()
    if not self.isSetup then return end
    mapDirty = true
    iconGen = -1
    for o in pairs(lit) do
        CDM:StopGlow(o, "gcdmbg")
        lit[o] = nil
    end
    -- glow signatures (style / color) are rebuilt once per refresh, not per tick
    wipe(BG.sigs)
    UpdateTicker()
end

function CDM:SetupBarGlows()
    local dirty = function() mapDirty = true end
    for _, ev in ipairs({ "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR",
                          "UPDATE_SHAPESHIFT_FORM", "SPELLS_CHANGED", "PLAYER_ENTERING_WORLD" }) do
        pcall(GUI.RegisterEvent, GUI, ev, BG, function() C_Timer.After(0.2, dirty) end)
    end
    GUI:On("CDM_SPEC_CHANGED", BG, function() CDM:RefreshBarGlows() end)
    -- combat-only entries: ticker on / off at the combat edges
    self:AddHandler("PLAYER_REGEN_DISABLED", UpdateTicker)
    self:AddHandler("PLAYER_REGEN_ENABLED", UpdateTicker)
    self:RefreshBarGlows()
end

CDM.broken = nil
