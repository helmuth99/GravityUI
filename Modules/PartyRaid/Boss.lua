-------------------------------------------------------------------------------
-- GravityUI v2 - Party & Raid: boss frames
--
-- boss1 .. boss5 as single oUF buttons in their own mover ("Boss Frames").
-- Two displays:
--   friendly  only encounter NPCs you can heal (escort / heal-the-NPC
--             fights): every button has the state driver [@bossN,help]
--   all       every boss unit (unit watch); Blizzard's boss frames may be
--             hidden in this mode (oUF disables them at spawn -> reload)
-- "Only as a healer" hides the container unless your specialization is a
-- healer (re-evaluated out of combat after spec changes: the core layout
-- pass runs on PLAYER_SPECIALIZATION_CHANGED).
-- Visible bosses collapse into the first slots, also in combat: a secure
-- controller (SecureHandlerAttributeTemplate) gets one attribute driver per
-- boss and re-anchors the five buttons in restricted code whenever one of
-- them changes; it runs once out of combat after every layout pass. If the
-- controller can't be built, the buttons keep their fixed slots.
-- Position: own mover, or attached beside the party / raid frames.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
local X = PR.Extra

local KIND = "boss"
local MOVER, LABEL = "PR_boss", "Boss Frames"
local DEFAULT_POS = { "RIGHT", "RIGHT", -280, 120 }
local COUNT = 5

-------------------------------------------------------------------------------
-- Defaults
-------------------------------------------------------------------------------
local function Defaults()
    local t = X.GroupDefaults(120, 40)
    t.spacing = 4
    t.health.colorMode = "class"      -- NPCs: reaction color
    t.power.tank, t.power.healer, t.power.dps = true, true, true
    local n = t.texts.name
    n.point, n.x, n.y, n.size, n.maxLength, n.color = "LEFT", 4, 0, 11, 16, "custom"
    local hp = t.texts.health
    hp.enabled, hp.point, hp.x, hp.y, hp.size, hp.mode = true, "RIGHT", -4, 0, 11, "percent"
    t.texts.name.width, t.texts.health.width = 70, 40
    t.enabled = false
    t.display = "friendly"            -- friendly | all
    t.healersOnly = false
    t.growth = "DOWN"                 -- DOWN | UP | RIGHT | LEFT
    t.hideBlizzard = false            -- only with display "all" (needs a reload)
    t.collapse = true                 -- visible bosses fill the first slots
    t.position = "free"               -- free (own mover PR_boss) | attached
    t.attachTo = "auto"               -- auto | party | raid
    t.attachSide = "RIGHT"            -- RIGHT | LEFT | BELOW | ABOVE
    t.attachGap = 8
    return t
end
PR.DEFAULTS.boss = Defaults()

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local B = { frames = {} }
PR.bossFrames = B

-- restricted snippet: visible bosses first, the rest keep their own slot
local RELAYOUT = [[
    local point = self:GetAttribute("gui-point")
    local c = self:GetFrameRef("container")
    if not point or not c then return end
    local dx = self:GetAttribute("gui-dx") or 0
    local dy = self:GetAttribute("gui-dy") or 0
    local collapse = self:GetAttribute("gui-collapse")
    local slot = 0
    for i = 1, 5 do
        local f = self:GetFrameRef("boss" .. i)
        if f then
            local v = self:GetAttribute("state-boss" .. i)
            local n = i - 1
            if collapse and (v == 1 or v == "1") then
                n = slot
                slot = slot + 1
            end
            f:ClearAllPoints()
            f:SetPoint(point, c, point, dx * n, dy * n)
        end
    end
]]

local ON_CHANGE = [[
    if name == "state-boss1" or name == "state-boss2" or name == "state-boss3"
        or name == "state-boss4" or name == "state-boss5" then
        self:Run(self:GetAttribute("gui-relayout"))
    end
]]

local function CreateController()
    if not (SecureHandlerSetFrameRef and RegisterAttributeDriver) then return end
    local ok, ctrl = pcall(CreateFrame, "Frame", "GravityUIv2_BossController", UIParent, "SecureHandlerAttributeTemplate")
    if not ok or not ctrl then return end
    local built = pcall(function()
        SecureHandlerSetFrameRef(ctrl, "container", B.container)
        for i, f in pairs(B.frames) do SecureHandlerSetFrameRef(ctrl, "boss" .. i, f) end
        ctrl:SetAttribute("gui-relayout", RELAYOUT)
        ctrl:SetAttribute("_onattributechanged", ON_CHANGE)
    end)
    if built then B.ctrl = ctrl end
end

-- drivers + one run out of combat; false = fixed slots stay
local function RunController(l, point, dx, dy)
    local ctrl = B.ctrl
    if not ctrl then return false end
    return PR:Step(function()
        local display = (l.display == "all") and "all" or "friendly"
        if B.ctrlDisplay ~= display then
            for i = 1, COUNT do
                local cond = (display == "all") and "exists" or "help"
                RegisterAttributeDriver(ctrl, "state-boss" .. i, ("[@boss%d,%s] 1; 0"):format(i, cond))
            end
            B.ctrlDisplay = display
        end
        ctrl:SetAttribute("gui-point", point)
        ctrl:SetAttribute("gui-dx", dx)
        ctrl:SetAttribute("gui-dy", dy)
        ctrl:SetAttribute("gui-collapse", l.collapse ~= false)
        if SecureHandlerExecute then
            SecureHandlerExecute(ctrl, RELAYOUT)
        else
            ctrl:Execute(RELAYOUT)
        end
    end)
end

local function Create(l)
    local w, h = X.Size(KIND)
    local cw, ch = X.LineSize(COUNT, l.growth, w, h, PR:SpacingOf(KIND))
    -- protected container: the restricted controller anchors to it
    B.container = X.Container(MOVER, LABEL, "GravityUIv2_BossContainer", KIND, cw, ch, DEFAULT_POS, "SecureFrameTemplate")
    local hide = (l.display == "all" and l.hideBlizzard) and true or false
    for i = 1, COUNT do
        local f = X.Spawn("boss" .. i, "GravityUIv2_Boss" .. i, KIND, not hide)
        if f then
            f:SetParent(B.container)
            f:SetFrameStrata(B.container:GetFrameStrata())
            PR:FD(f).vis = "watch"       -- oUF:Spawn registered the unit watch
            B.frames[i] = f
        end
    end
    B.blizzardHidden = hide
    CreateController()
end

PR:AddHook("style", function(frame)
    local d = PR:FD(frame)
    if d.kind == KIND then d.health.UpdateColor = X.NPCHealthColor end
end)

-------------------------------------------------------------------------------
-- Layout (out of combat)
-------------------------------------------------------------------------------
local function IsHealer()
    return X.PlayerRole() == "HEALER"
end

-- per button: friendly bosses (state driver) or every boss (unit watch)
local function SetVisibility(f, i, display)
    local d = PR:FD(f)
    local want = (display == "all") and "watch" or "help"
    if d.vis == want then return end
    if want == "watch" then
        UnregisterStateDriver(f, "visibility")
        RegisterUnitWatch(f)
    else
        UnregisterUnitWatch(f)
        RegisterStateDriver(f, "visibility", ("[@boss%d,help] show; hide"):format(i))
    end
    d.vis = want
end

function PR:LayoutBoss()
    if InCombatLockdown() then return end
    local l = self:L(KIND)
    if not B.container then
        if not l.enabled then return end
        Create(l)
        if not B.container then return end
    end
    local c = B.container
    X.SetStrata(c, KIND)
    local active = l.enabled and (not l.healersOnly or IsHealer())
    X.SetDriver(c, active and "[petbattle] hide; show" or "hide")
    local w, h = X.Size(KIND)
    local s = PR:SpacingOf(KIND)
    local fw, fh = X.LineSize(COUNT, l.growth, w, h, s)
    local attached = X.Anchor(c, GUI:GetMover(MOVER), l, fw, fh)
    local corner = X.Corner(l.growth)
    local dx, dy = X.Step(l.growth, w, h, s)
    -- fixed slots first (fallback), then the controller collapses them
    for i, f in pairs(B.frames) do
        X.SetStrata(f, KIND)
        f:ClearAllPoints()
        f:SetPoint(corner, c, corner, dx * (i - 1), dy * (i - 1))
        SetVisibility(f, i, l.display)
    end
    RunController(l, corner, dx, dy)
    GUI:SetMoverSize(MOVER, fw, fh)
    GUI:SetMoverEnabled(MOVER, (l.enabled and not attached) and true or false)
end

PR:AddHook("groupLayout", function() PR:LayoutBoss() end)

-------------------------------------------------------------------------------
-- Preview
-------------------------------------------------------------------------------
local PV = { pool = {} }
-- reaction 5 = friendly (display "friendly" shows those three, "all" five)
local BOSSES = {
    { "Captive Ancient", 46, 5 }, { "Wounded Sentinel", 81, 5 }, { "Gorvak the Sunderer", 63, 2 },
    { "Bound Lightwarden", 58, 5 }, { "Ashen Colossus", 100, 2 },
}

local function HidePreview()
    if PV.root then PV.root:Hide() end
    if B.container then B.container:SetAlpha(1) end
end

local function LayoutPreview()
    local l = PR:L(KIND)
    local want, dim = X.PreviewMode(KIND, l.enabled)
    if not want then
        HidePreview()
        return
    end
    local w, h = X.Size(KIND)
    local s = PR:SpacingOf(KIND)
    local fw, fh = X.LineSize(COUNT, l.growth, w, h, s)
    local holder = X.Holder(MOVER, LABEL, fw, fh, DEFAULT_POS)
    if not PV.root then
        PV.root = X.PreviewRoot()
        X.OnPreviewHide(HidePreview)
    end
    local root = PV.root
    X.SetStrata(root, KIND)
    local attached = X.PlaceRoot(root, holder, l, fw, fh)
    X.PreviewCaption(root, LABEL, dim, attached)
    local corner = X.Corner(l.growth)
    local dx, dy = X.Step(l.growth, w, h, s)
    local used = 0
    for _, b in ipairs(BOSSES) do
        local friendly = b[3] >= 5
        if l.display == "all" or friendly then
            used = used + 1
            local e = X.Fake(used, b[1], "WARRIOR", b[2], { reaction = b[3], powerType = friendly and "MANA" or "RAGE" })
            X.Place(X.PreviewFrame(PV.pool, root, KIND, used), corner, root, corner, dx * (used - 1), dy * (used - 1), e)
        end
    end
    X.HidePool(PV.pool, used + 1)
    root:Show()
    if B.container then B.container:SetAlpha(0) end
end

PR:AddHook("previewLayout", LayoutPreview)
