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
local function GetField(t, k) return t[k] end

-- (hoisted getter: no closures per read)
local function FrameActive(item)
    local ok, iid = pcall(GetField, item, "auraInstanceID")
    if ok then
        if issecretvalue(iid) then return true end
        if iid ~= nil then return true end
    end
    local ok2, w = pcall(GetField, item, "wasSetFromAura")
    if ok2 and not issecretvalue(w) and w == true then return true end
    return false
end

local activeViewers
local function RebuildActive()
    -- 12.2: the buff items refuse our reads while auras are secret: the last
    -- clean state stays, the aura lookup below fills in
    if CDM.is122 and CDM:ItemsLocked() then
        CDM:OweLift()
        return
    end
    wipe(activeCache)
    activeViewers = activeViewers or { "BuffIconCooldownViewer", CDM.BUFFBAR_VIEWER }
    for _, name in ipairs(activeViewers) do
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

local QueueEvaluate      -- forward (button show / hide hooks)
local showHooked = U.WeakTable()
local function OnButtonShown() QueueEvaluate() end

-- glows only paint on visible buttons: re-evaluate when a mapped button shows
-- / hides (replaces the 10 Hz poll's visibility pickup). Our action buttons
-- are secure: hooked out of combat only (deferred otherwise).
local hookQueued = false
local function HookShow(btn)
    if showHooked[btn] then return end
    if InCombatLockdown() then
        if not hookQueued then
            hookQueued = true
            GUI:RunOOC(function()
                hookQueued = false
                mapDirty = true
                QueueEvaluate()
            end, "cdm-barglow-hooks")
        end
        return
    end
    showHooked[btn] = true
    btn:HookScript("OnShow", OnButtonShown)
    btn:HookScript("OnHide", OnButtonShown)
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
                        HookShow(btn)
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

-- 12.2: a lock starts (the last dispatch our calls reach the items): glows on
-- Cooldown Manager items go down, they could not be stopped inside the lock
if CDM.is122 then
    table.insert(CDM.onLockStart, function()
        for owner, o in pairs(overlays) do
            local d = lit[o] and CDM:PeekFD(owner)
            if d and d.blizz then
                CDM:StopGlow(o, "gcdmbg")
                lit[o] = nil
            end
        end
    end)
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

local NO_LIST = {}
local function Evaluate()
    if CDM.Swapping() then return end   -- Forever dual-spec switch: no action slot reads
    if mapDirty then RebuildButtonMap() end
    RebuildActive()
    wipe(want)
    for _, e in ipairs(CDM:BarGlowList(false) or NO_LIST) do
        local trig, t = ID(e.trigger), ID(e.target)
        if trig and t and (not e.combat or CDM.inCombat) then
            local active = BuffActive(trig)
            local on = (e.mode == "missing") and not active or (e.mode ~= "missing" and active)
            if on then
                for _, btn in ipairs(buttonMap[t] or NO_LIST) do
                    if btn:IsVisible() then
                        local o = Overlay(btn)
                        want[o] = want[o] or e
                    end
                end
                for _, f in ipairs(IconsFor(t)) do
                    -- 12.2: no glow on a refusing item (could not be taken down)
                    if CDM.claimed[f] and not CDM:Skip(f) then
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

-- Event driven (was a 10 Hz poll): one coalesced evaluation 0.1 s after
-- any trigger - player auras, a reanchor pass (icons), slot / page changes
-- (button map), mapped buttons showing / hiding, combat edges, settings.
local canGlow = false     -- an entry with trigger + target can glow right now
local evalPending = false
local auraOn = false

local function RunEvaluate()
    evalPending = false
    -- nothing can glow and nothing is lit: nothing to do
    if not canGlow and not next(lit) then return end
    local ok, err = pcall(Evaluate)
    if not ok then geterrorhandler()(err) end
end

QueueEvaluate = function()
    if evalPending then return end
    if not canGlow and not next(lit) then return end
    evalPending = true
    C_Timer.After(0.1, RunEvaluate)
end

local function OnAura() QueueEvaluate() end

-- evaluation follows whenever an entry can glow now (and once more to clear
-- the glows of entries that stop applying, e.g. at the end of combat)
local function UpdateTicker()
    local any, anyNow = false, false
    for _, e in ipairs(CDM:BarGlowList(false) or NO_LIST) do
        if ID(e.trigger) and ID(e.target) then
            any = true
            if not e.combat or CDM.inCombat then anyNow = true end
        end
    end
    canGlow = anyNow
    if anyNow ~= auraOn then
        auraOn = anyNow
        if anyNow then
            GUI:RegisterUnitEvent("UNIT_AURA", BG, OnAura, "player")
        else
            GUI:UnregisterUnitEvent("UNIT_AURA", BG)
        end
    end
    QueueEvaluate()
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

-- button map: rebuilt 0.2 s after the LAST slot / page change (trailing
-- debounce, one timer); unchanged slot contents are ignored
local dirtyPending, dirtyAt = false, 0
local function DirtyFlush()
    local rest = 0.2 - (GetTime() - dirtyAt)
    if rest > 0.01 then C_Timer.After(rest, DirtyFlush) return end
    dirtyPending = false
    mapDirty = true
    QueueEvaluate()
end
local function QueueDirty()
    dirtyAt = GetTime()
    if dirtyPending then return end
    dirtyPending = true
    C_Timer.After(0.2, DirtyFlush)
end

function CDM:SetupBarGlows()
    local slots = CDM.NewSlotCache()
    pcall(GUI.RegisterEvent, GUI, "ACTIONBAR_SLOT_CHANGED", BG, function(_, _, slot)
        if CDM.SlotChanged(slots, slot) then QueueDirty() end
    end)
    for _, ev in ipairs({ "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR",
                          "UPDATE_SHAPESHIFT_FORM", "SPELLS_CHANGED", "PLAYER_ENTERING_WORLD" }) do
        pcall(GUI.RegisterEvent, GUI, ev, BG, QueueDirty)
    end
    GUI:On("CDM_SPEC_CHANGED", BG, function() CDM:RefreshBarGlows() end)
    -- a reanchor pass changes which icons show an ability
    GUI:On("CDM_UPDATED", BG, function() QueueEvaluate() end)
    -- combat-only entries: re-evaluated at the combat edges
    self:AddHandler("PLAYER_REGEN_DISABLED", UpdateTicker)
    self:AddHandler("PLAYER_REGEN_ENABLED", UpdateTicker)
    self:RefreshBarGlows()
end

CDM.broken = nil
