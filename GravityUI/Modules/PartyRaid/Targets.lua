-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: party target frames
--
-- Small frames for party1target .. party4target (+ your own target as an
-- option), single oUF buttons (oUF polls the *target units twice a second;
-- UNIT_TARGET of the owners refreshes them at once). Two placements:
--   attached  every frame sits beside the party button that shows its owner;
--             the owners are found by the "unit" attribute of the party
--             header buttons and re-anchored out of combat after every
--             roster / layout pass and whenever a party button gets another
--             unit (a re-sort during combat is picked up when combat ends)
--   free      one column in its own mover ("Party Target Frames")
-- The container follows the visibility of the party frames (same macro), so
-- the targets only show while the party frames do.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
local X = PR.Extra

local issecretvalue = PR.issecretvalue

local KIND = "targets"
local MOVER, LABEL = "PR_targets", "Party Target Frames"
local DEFAULT_POS = { "TOPLEFT", "TOPLEFT", 190, -200 }

-------------------------------------------------------------------------------
-- Defaults
-------------------------------------------------------------------------------
local function Defaults()
    local t = X.GroupDefaults(70, 33)
    t.spacing = 3
    t.health.colorMode = "class"      -- players: class color, NPCs: reaction color
    local n = t.texts.name
    n.point, n.x, n.y, n.size, n.maxLength, n.color = "CENTER", 0, 0, 10, 10, "custom"
    t.icons.raidMarker.size = 12
    t.enabled = false
    t.includeOwn = false              -- your own target beside your frame
    t.mode = "attached"               -- attached | free
    t.side = "RIGHT"                  -- RIGHT | LEFT | BELOW (attached)
    t.gap = 4
    t.x, t.y = 0, 0
    t.growth = "DOWN"                 -- free column
    return t
end
PR.DEFAULTS.targets = Defaults()

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local T = { frames = {} }
PR.partyTargets = T
local events = {}
local events2 = {}          -- second owner: RegisterUnitEvent takes two units per frame

local function OnUnitTarget(_, _, unit)
    if type(unit) ~= "string" or issecretvalue(unit) then return end
    local i = tonumber(unit:match("^party(%d)$"))
    local f = i and T.frames[i]
    if f and f:IsVisible() and f.UpdateAllElements then f:UpdateAllElements("UNIT_TARGET") end
end

local function Create()
    local l = PR:L(KIND)
    local w, h = X.Size(KIND)
    local cw, ch = X.LineSize(5, l.growth, w, h, PR:SpacingOf(KIND))
    T.container = X.Container(MOVER, LABEL, "GravityUI_PartyTargetContainer", KIND, cw, ch, DEFAULT_POS)
    local c = T.container
    for i = 1, 4 do
        local f = X.Spawn("party" .. i .. "target", "GravityUI_PartyTarget" .. i, KIND, true)
        if f then
            f:SetParent(c)
            f:SetFrameStrata(c:GetFrameStrata())
            PR:FD(f).watched = true      -- oUF:Spawn registered the unit watch
            -- eventless unit: oUF polls a full UpdateAllElements (default every
            -- 0.5 s). Target changes already update at once via UNIT_TARGET
            -- (OnUnitTarget), so the poll only refreshes health / auras of the
            -- same target: 1 s halves that work (documented oUF re-register)
            if GUI.oUF and GUI.oUF.HandleEventlessUnit then
                f.onUpdateFrequency = 1.0
                GUI.oUF:HandleEventlessUnit(f)
            end
            T.frames[i] = f
        end
    end
    local f = X.Spawn("target", "GravityUI_PartyTargetSelf", KIND, true)
    if f then
        f:SetParent(c)
        f:SetFrameStrata(c:GetFrameStrata())
        PR:FD(f).watched = true
        T.self = f
    end
    -- only the four owners (not every nameplate / raid unit)
    GUI:RegisterUnitEvent("UNIT_TARGET", events, OnUnitTarget, "party1", "party2")
    GUI:RegisterUnitEvent("UNIT_TARGET", events2, OnUnitTarget, "party3", "party4")
end

-------------------------------------------------------------------------------
-- Layout (out of combat)
-------------------------------------------------------------------------------
local function AttachPoint(l)
    local gap, x, y = PR:SpacingOf(KIND, "gap"), tonumber(l.x) or 0, tonumber(l.y) or 0
    if l.side == "LEFT" then return "RIGHT", "LEFT", -gap + x, y end
    if l.side == "BELOW" then return "TOP", "BOTTOM", x, -gap + y end
    return "LEFT", "RIGHT", gap + x, y
end
X.TargetAttachPoint = AttachPoint

-- a party button got another unit (header re-sort / roster): re-anchor on
-- the next frame, after combat when it happened in combat
local reanchorPending = false
local function QueueReanchor()
    if InCombatLockdown() then
        PR.layoutDirty = true          -- the core layout pass runs after combat
        return
    end
    if reanchorPending then return end
    reanchorPending = true
    C_Timer.After(0, function()
        reanchorPending = false
        GUI:RunOOC(function() PR:LayoutTargets() end, "pr-targets")
    end)
end

local function WatchUnit(b)
    local d = PR:FD(b)
    if d.targetHook then return end
    d.targetHook = true
    b:HookScript("OnAttributeChanged", function(_, name)
        if name == "unit" and PR:L(KIND).enabled and PR:L(KIND).mode ~= "free" then QueueReanchor() end
    end)
end

-- unit -> shown party button
local function PartyButtons()
    local out = {}
    local H = PR.headers and PR.headers.party or {}
    if H.main then
        for _, b in ipairs(PR.HeaderChildren(H.main)) do
            WatchUnit(b)
            local u = b:GetAttribute("unit")
            if type(u) == "string" and b:IsShown() then out[u] = b end
        end
    end
    if H.self and H.self:IsShown() then out.player = H.self end
    return out
end

local function Anchor(f, b, p, rp, x, y)
    if b then
        f:ClearAllPoints()
        f:SetPoint(p, b, rp, x, y)
        X.Watch(f, true)
    else
        X.Watch(f, false)
    end
end

local function LayoutAttached(l)
    local buttons = PartyButtons()
    local p, rp, x, y = AttachPoint(l)
    for i, f in pairs(T.frames) do Anchor(f, buttons["party" .. i], p, rp, x, y) end
    if T.self then Anchor(T.self, l.includeOwn and buttons.player or nil, p, rp, x, y) end
end

local function LayoutFree(l, w, h)
    local c = T.container
    local corner = X.Corner(l.growth)
    local dx, dy = X.Step(l.growth, w, h, PR:SpacingOf(KIND))
    local slot = 0
    if T.self then
        if l.includeOwn then
            Anchor(T.self, c, corner, corner, 0, 0)
            slot = 1
        else
            X.Watch(T.self, false)
        end
    end
    for i = 1, 4 do
        local f = T.frames[i]
        if f then
            Anchor(f, c, corner, corner, dx * slot, dy * slot)
            slot = slot + 1
        end
    end
end

function PR:LayoutTargets()
    if InCombatLockdown() then return end
    local l = self:L(KIND)
    if not T.container then
        if not l.enabled then return end
        Create()
        if not T.container then return end
    end
    local c = T.container
    X.SetStrata(c, KIND)
    for _, f in pairs(T.frames) do X.SetStrata(f, KIND) end
    if T.self then X.SetStrata(T.self, KIND) end
    -- same visibility as the party frames (hidden when those are off)
    local pc = self.containers and self.containers.party
    local partyMacro = (pc and self:L("party").enabled) and self:FD(pc).macro or "hide"
    X.SetDriver(c, l.enabled and (partyMacro or "hide") or "hide")
    local w, h = X.Size(KIND)
    local attached = l.mode ~= "free"
    if attached then LayoutAttached(l) else LayoutFree(l, w, h) end
    GUI:SetMoverSize(MOVER, X.LineSize(l.includeOwn and 5 or 4, l.growth, w, h, PR:SpacingOf(KIND)))
    GUI:SetMoverEnabled(MOVER, (l.enabled and not attached) and true or false)
end

PR:AddHook("groupLayout", function() PR:LayoutTargets() end)

-------------------------------------------------------------------------------
-- Preview: beside the party preview frames (attached) or in the mover
-------------------------------------------------------------------------------
local PV = { pool = {} }
local MOBS = {
    { "Training Dummy", 100, 4 }, { "Gnoll Raider", 68, 2 }, { "Kobold Tunneler", 34, 2 },
    { "Harpy Shrieker", 81, 2 }, { "Murloc Hunter", 52, 2 },
}

local function HidePreview()
    if PV.root then PV.root:Hide() end
    if T.container then T.container:SetAlpha(1) end
end

local function Mob(i)
    local m = MOBS[(i - 1) % #MOBS + 1]
    return X.Fake(i, m[1], "WARRIOR", m[2], { reaction = m[3], powerType = "RAGE" })
end

-- the sample targets into root (pool): beside the frames of partyPool
-- (attached) or in a line (free; root placed into holder when given).
-- The Edit Mode / test preview and the options preview (OptionsPreview.lua)
local function PlaceSamples(root, pool, max, partyPool, holder)
    local l = PR:L(KIND)
    local attached = l.mode ~= "free"
    local w, h = X.Size(KIND)
    local used, first = 0, nil
    if attached then
        local p, rp, x, y = AttachPoint(l)
        for _, pf in ipairs(partyPool or {}) do
            local e = pf:IsShown() and PR:FD(pf).fake
            if e and (l.includeOwn or not e.isPlayer) and used < (max or 5) then
                used = used + 1
                local f = X.PreviewFrame(pool, root, KIND, used)
                X.Place(f, p, pf, rp, x, y, Mob(used))
                first = first or f
            end
        end
    else
        local corner = X.Corner(l.growth)
        local dx, dy = X.Step(l.growth, w, h, PR:SpacingOf(KIND))
        local n = l.includeOwn and 5 or 4
        local fw, fh = X.LineSize(n, l.growth, w, h, PR:SpacingOf(KIND))
        if holder then X.PlaceRoot(root, holder, { position = "free" }, fw, fh) end
        n = math.min(n, max or n)
        for i = 1, n do
            used = i
            X.Place(X.PreviewFrame(pool, root, KIND, i), corner, root, corner, dx * (i - 1), dy * (i - 1), Mob(i))
        end
    end
    X.HidePool(pool, used + 1)
    return used, first
end
PR.previewPlacers = PR.previewPlacers or {}
PR.previewPlacers[KIND] = PlaceSamples

local function LayoutPreview()
    local l = PR:L(KIND)
    local attached = l.mode ~= "free"
    local partyShown = PR:IsPreviewShown("party") and PR:L("party").enabled
    local want, dim = X.PreviewMode(KIND, l.enabled and true or false)
    if not (want and (partyShown or not attached)) then
        HidePreview()
        return
    end
    local w, h = X.Size(KIND)
    local holder = X.Holder(MOVER, LABEL, w, h * 5, DEFAULT_POS)
    if not PV.root then
        PV.root = X.PreviewRoot(holder)
        X.OnPreviewHide(HidePreview)
    end
    local root = PV.root
    root:SetFrameStrata(attached and (PR:L("party").strata or "LOW") or (l.strata or "LOW"))
    local _, first = PlaceSamples(root, PV.pool, nil, PR.preview and PR.preview.party, holder)
    X.PreviewCaption(root, LABEL, dim, attached, attached and first or nil)
    root:Show()
    if T.container then T.container:SetAlpha(0) end
end

PR:AddHook("previewLayout", LayoutPreview)
