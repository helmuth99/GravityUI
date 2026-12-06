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
-- pass runs on PLAYER_SPECIALIZATION_CHANGED). The slots are fixed: boss3
-- alone shows in the third slot.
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
    return t
end
PR.DEFAULTS.boss = Defaults()

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local B = { frames = {} }
PR.bossFrames = B

local function Create(l)
    local w, h = X.Size(KIND)
    local cw, ch = X.LineSize(COUNT, l.growth, w, h, tonumber(l.spacing) or 4)
    B.container = X.Container(MOVER, LABEL, "GravityUIv2_BossContainer", KIND, cw, ch, DEFAULT_POS)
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
end

PR:AddHook("style", function(frame)
    local d = PR:FD(frame)
    if d.kind == KIND then d.health.UpdateColor = X.NPCHealthColor end
end)

-------------------------------------------------------------------------------
-- Layout (out of combat)
-------------------------------------------------------------------------------
local function IsHealer()
    local CS = C_SpecializationInfo
    local spec = (CS and CS.GetSpecialization and CS.GetSpecialization()) or (GetSpecialization and GetSpecialization())
    if not spec then return false end
    local role
    if GetSpecializationRole then
        role = GetSpecializationRole(spec)
    elseif CS and CS.GetSpecializationInfo then
        role = select(5, CS.GetSpecializationInfo(spec))
    end
    return role == "HEALER"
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
    local s = tonumber(l.spacing) or 4
    local corner = X.Corner(l.growth)
    local dx, dy = X.Step(l.growth, w, h, s)
    for i, f in pairs(B.frames) do
        X.SetStrata(f, KIND)
        f:ClearAllPoints()
        f:SetPoint(corner, c, corner, dx * (i - 1), dy * (i - 1))
        SetVisibility(f, i, l.display)
    end
    GUI:SetMoverSize(MOVER, X.LineSize(COUNT, l.growth, w, h, s))
    GUI:SetMoverEnabled(MOVER, l.enabled and true or false)
end

PR:AddHook("groupLayout", function() PR:LayoutBoss() end)

-------------------------------------------------------------------------------
-- Preview
-------------------------------------------------------------------------------
local PV = { pool = {} }
local BOSSES = {
    { "Captive Ancient", 46, 5 }, { "Wounded Sentinel", 81, 5 }, { "Gorvak the Sunderer", 63, 2 },
    { "Ashen Colossus", 100, 2 }, { "Veiled Seer", 27, 2 },
}

local function HidePreview()
    if PV.root then PV.root:Hide() end
    if B.container then B.container:SetAlpha(1) end
end

local function LayoutPreview()
    local l = PR:L(KIND)
    local holder = GUI:GetMover(MOVER)
    if not (X.PreviewWanted() and l.enabled and holder) then
        HidePreview()
        return
    end
    if not PV.root then
        PV.root = X.PreviewRoot(holder)
        X.OnPreviewHide(HidePreview)
    end
    local root = PV.root
    X.SetStrata(root, KIND)
    local w, h = X.Size(KIND)
    local corner = X.Corner(l.growth)
    local dx, dy = X.Step(l.growth, w, h, tonumber(l.spacing) or 4)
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
