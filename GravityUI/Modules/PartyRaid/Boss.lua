-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: boss frames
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
local MOVER, LABEL = "PR_boss", "Healable NPCs"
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
    -- castbar of the boss (oUF castbar element, below / above every button)
    t.castbar = {
        enabled = false, position = "BELOW", height = 12, gap = 2, icon = true, time = true, textSize = 10,
        colorMode = "accent", color = { 1, 0.7, 0.2 }, lockedColor = { 0.55, 0.55, 0.55 },
    }
    return t
end
PR.DEFAULTS.boss = Defaults()

-------------------------------------------------------------------------------
-- Boss auras: the "Debuffs" / "Buffs" choices of the options (auto = by the
-- display: enemies -> your debuffs + all their buffs, friendly encounter
-- NPCs -> all debuffs, no buff row - the buff indicators show your HoTs)
-- are written into the aura rows, so the aura code needs no boss branch.
-------------------------------------------------------------------------------
local function SyncBossAuras(l)
    local a = type(l) == "table" and l.auras
    if type(a) ~= "table" or type(a.debuffs) ~= "table" or type(a.buffs) ~= "table" then return end
    local enemies = l.display == "all"
    local dm = a.bossDebuffs or "auto"
    -- auto with "All boss units" serves both kinds at once: your debuffs on
    -- enemies, dispellable / boss debuffs on friendly encounter NPCs
    if dm == "auto" then dm = enemies and "mixed" or "all" end
    local d = a.debuffs
    if dm == "off" then
        d.enabled = false
    else
        d.enabled = true
        if dm == "mine" or dm == "mixed" then
            d.mode = "custom"
            if type(d.categories) ~= "table" then d.categories = {} end
            for k in pairs(d.categories) do d.categories[k] = false end
            d.categories.castbyme = true
            if dm == "mixed" then
                d.categories.dispel, d.categories.boss, d.categories.important = true, true, true
            end
        elseif dm == "dispel" then
            d.mode = "dispellable"
        else
            d.mode = "all"
        end
    end
    local bm = a.bossBuffs or "auto"
    if bm == "auto" then bm = enemies and "all" or "off" end
    local b = a.buffs
    b.hideIndicatorSpells = true     -- your HoTs show in the buff indicators
    if bm == "off" then
        b.enabled = false
    else
        b.enabled = true
        b.filter = (bm == "mine") and "own" or "all"
    end
end
PR.SyncBossAuras = function(self) SyncBossAuras(self:L(KIND)) end

-- saved boss sections from before 5.08: the new aura layout once, when the
-- boss frames are off (switched-on frames keep what the player set up)
do
    local validate = PR.Validate
    function PR:Validate(...)
        local r = validate(self, ...)
        local b = type(self.db) == "table" and self.db.boss
        if type(b) == "table" then
            -- 5.08: enemy bosses moved to Unit Frames > Boss; these frames are the
            -- healable encounter NPCs only (click casting + buff indicators).
            -- Frames that showed every boss unit were used as enemy boss frames:
            -- off once (Unit Frames > Boss takes over)
            if not b.healableModel then
                b.healableModel = 1
                if b.display == "all" then b.enabled = false end
            end
            b.display, b.hideBlizzard = "friendly", false
            if type(b.castbar) == "table" then b.castbar.enabled = false end
        end
        if type(b) == "table" and type(b.auras) == "table" then
            if not b.auraModel then
                b.auraModel = 2
                if not b.enabled and X.BossAuraLayout then X.BossAuraLayout(b.auras) end
            end
            SyncBossAuras(b)
        end
        return r
    end
end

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
    local ok, ctrl = pcall(CreateFrame, "Frame", "GravityUI_BossController", UIParent, "SecureHandlerAttributeTemplate")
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
    B.container = X.Container(MOVER, LABEL, "GravityUI_BossContainer", KIND, cw, ch, DEFAULT_POS, "SecureFrameTemplate")
    local hide = (l.display == "all" and l.hideBlizzard) and true or false
    for i = 1, COUNT do
        local f = X.Spawn("boss" .. i, "GravityUI_Boss" .. i, KIND, not hide)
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

-------------------------------------------------------------------------------
-- Layout (out of combat)
-------------------------------------------------------------------------------
local function IsHealer()
    return X.PlayerRole() == "HEALER"
end

-- room for the castbar between the buttons (vertical growth only)
local function CastExtra(l)
    local c = l.castbar
    if type(c) == "table" and c.enabled and (l.growth == "DOWN" or l.growth == "UP") then
        return (tonumber(c.height) or 12) + (tonumber(c.gap) or 2)
    end
    return 0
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
    h = h + CastExtra(l)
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

-- the sample NPCs into root (pool): the Edit Mode / test preview and the
-- options preview (max: at most this many, OptionsPreview.lua)
local function PlaceSamples(root, pool, max)
    local l = PR:L(KIND)
    local w, h = X.Size(KIND)
    h = h + CastExtra(l)
    local s = PR:SpacingOf(KIND)
    local corner = X.Corner(l.growth)
    local dx, dy = X.Step(l.growth, w, h, s)
    local used = 0
    for _, b in ipairs(BOSSES) do
        local friendly = b[3] >= 5
        if (l.display == "all" or friendly) and used < (max or #BOSSES) then
            used = used + 1
            local e = X.Fake(used, b[1], "WARRIOR", b[2], { reaction = b[3], powerType = friendly and "MANA" or "RAGE" })
            X.Place(X.PreviewFrame(pool, root, KIND, used), corner, root, corner, dx * (used - 1), dy * (used - 1), e)
        end
    end
    X.HidePool(pool, used + 1)
    return used
end
PR.previewPlacers = PR.previewPlacers or {}
PR.previewPlacers[KIND] = PlaceSamples

local function LayoutPreview()
    local l = PR:L(KIND)
    local want, dim = X.PreviewMode(KIND, l.enabled)
    if not want then
        HidePreview()
        return
    end
    local w, h = X.Size(KIND)
    h = h + CastExtra(l)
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
    PlaceSamples(root, PV.pool)
    root:Show()
    if B.container then B.container:SetAlpha(0) end
end

PR:AddHook("previewLayout", LayoutPreview)

-------------------------------------------------------------------------------
-- Castbar (boss frames): oUF castbar element below / above every button.
-- Duration objects drive the fill (secret-safe); the interruptible state may
-- be secret, so its color goes through C_CurveUtil.EvaluateColorFromBoolean.
-------------------------------------------------------------------------------
local T = GUI.Theme
local castColors = setmetatable({}, { __mode = "k" })
local function CastCfg() return PR:L(KIND).castbar end

local function CastColors(cb)
    local c = castColors[cb]
    if not c then
        c = { fill = CreateColor(1, 1, 1, 1), locked = CreateColor(0.55, 0.55, 0.55, 1), failed = CreateColor(1, 0.25, 0.25, 1) }
        castColors[cb] = c
    end
    return c
end

local function UpdateCastColors(cb)
    local cfg, c = CastCfg(), CastColors(cb)
    local r, g, b
    if cfg.colorMode == "custom" and type(cfg.color) == "table" then
        r, g, b = cfg.color[1] or 1, cfg.color[2] or 1, cfg.color[3] or 1
    else
        r, g, b = T:Accent()
    end
    c.fill:SetRGBA(r, g, b, 1)
    local lc = type(cfg.lockedColor) == "table" and cfg.lockedColor or { 0.55, 0.55, 0.55 }
    c.locked:SetRGBA(lc[1] or 0.55, lc[2] or 0.55, lc[3] or 0.55, 1)
end

local function ColorCast(el, _, notInterruptible)
    local c = CastColors(el)
    if issecretvalue and issecretvalue(notInterruptible) then
        if C_CurveUtil and C_CurveUtil.EvaluateColorFromBoolean then
            el:SetStatusBarColor(C_CurveUtil.EvaluateColorFromBoolean(notInterruptible, c.locked, c.fill):GetRGBA())
        else
            el:SetStatusBarColor(c.fill:GetRGBA())
        end
    elseif notInterruptible then
        el:SetStatusBarColor(c.locked:GetRGBA())
    else
        el:SetStatusBarColor(c.fill:GetRGBA())
    end
end

local function PostCastStart(el, unit, _, notInterruptible)
    if el.TimeText then el.TimeText:SetAlpha(1) end
    ColorCast(el, unit, notInterruptible)
end

local function PostCastFail(el)
    el:SetStatusBarColor(CastColors(el).failed:GetRGBA())
    if el.TimeText then el.TimeText:SetAlpha(0) end
end

PR:AddHook("build", function(frame)
    local d = PR:FD(frame)
    if d.kind ~= KIND or d.bossCast then return end
    local cb = CreateFrame("StatusBar", nil, frame)
    cb:SetStatusBarTexture(T:Statusbar())
    cb:SetMinMaxValues(0, 1)
    cb:SetValue(0)
    GUI:CreateBackdrop(cb)
    local iconFrame = CreateFrame("Frame", nil, cb)
    GUI:CreateBackdrop(iconFrame)
    GUI:SetBackdropColor(iconFrame, 0, 0, 0, 1)
    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local layer = CreateFrame("Frame", nil, cb)
    layer:SetAllPoints(cb)
    layer:SetFrameLevel(cb:GetFrameLevel() + 5)
    local text = layer:CreateFontString(nil, "OVERLAY")
    local time = layer:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(text, 10)
    T:ApplyFont(time, 10)
    text:SetWordWrap(false)
    cb.Text, cb.TimeText, cb.Icon, cb.IconFrame, cb.TextLayer = text, time, icon, iconFrame, layer
    cb.timeToHold = 0.6
    cb.smoothing = Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate or nil
    cb.PostCastStart = PostCastStart
    cb.PostCastInterruptible = ColorCast
    cb.PostCastFail = PostCastFail
    cb.PostCastInterrupted = PostCastFail
    cb:Hide()
    d.bossCast = cb
end)

-- real buttons: the element is handed to oUF while the button is styled
PR:AddHook("style", function(frame)
    local d = PR:FD(frame)
    if d.kind ~= KIND or not d.bossCast or d.preview then return end
    local cfg = CastCfg()
    if cfg.time then d.bossCast.Time = d.bossCast.TimeText end
    if cfg.enabled then frame.Castbar = d.bossCast end
end)

PR:AddHook("layout", function(frame)
    local d = PR:FD(frame)
    local cb = d.bossCast
    if not cb then return end
    local cfg = CastCfg()
    local h = tonumber(cfg.height) or 12
    local gap = tonumber(cfg.gap) or 2
    local px = GUI:Pixel(cb)
    local iconW = cfg.icon and (h + px) or 0
    cb:ClearAllPoints()
    if cfg.position == "ABOVE" then
        cb:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", iconW, gap)
        cb:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 0, gap)
    else
        cb:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", iconW, -gap)
        cb:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", 0, -gap)
    end
    cb:SetHeight(h)
    cb:SetStatusBarTexture(PR:BarTexture(KIND))
    GUI:SetBackdropColor(cb, 0.05, 0.05, 0.06, 0.85)
    GUI:SetBorderColor(cb, T:Color("border"))
    GUI:SetBorderColor(cb.IconFrame, T:Color("border"))
    cb.IconFrame:ClearAllPoints()
    cb.IconFrame:SetPoint("TOPRIGHT", cb, "TOPLEFT", -px, 0)
    cb.IconFrame:SetSize(h, h)
    cb.IconFrame:SetShown(cfg.icon and true or false)
    cb.Icon:ClearAllPoints()
    cb.Icon:SetPoint("TOPLEFT", px, -px)
    cb.Icon:SetPoint("BOTTOMRIGHT", -px, px)
    local size = tonumber(cfg.textSize) or 10
    T:ApplyFont(cb.Text, size, "OUTLINE")
    T:ApplyFont(cb.TimeText, size, "OUTLINE")
    cb.Text:SetTextColor(1, 1, 1)
    cb.TimeText:SetTextColor(1, 1, 1)
    cb.Text:ClearAllPoints()
    cb.Text:SetPoint("LEFT", cb.TextLayer, "LEFT", 3, 0)
    cb.Text:SetPoint("RIGHT", cb.TextLayer, "RIGHT", cfg.time and -30 or -3, 0)
    cb.Text:SetJustifyH("LEFT")
    cb.TimeText:ClearAllPoints()
    cb.TimeText:SetPoint("RIGHT", cb.TextLayer, "RIGHT", -3, 0)
    cb.TimeText:SetJustifyH("RIGHT")
    cb.TimeText:SetShown(cfg.time and true or false)
    UpdateCastColors(cb)
    if d.preview or not frame.guiStyled then return end
    -- live switches: oUF binds the time text only while enabling the element
    local live = frame:IsElementEnabled("Castbar")
    local wantTime = cfg.time and cb.TimeText or nil
    if cb.Time ~= wantTime then
        if live then frame:DisableElement("Castbar") end
        cb.Time = wantTime
        if live then frame:EnableElement("Castbar") end
    end
    if cfg.enabled and not frame:IsElementEnabled("Castbar") then
        frame.Castbar = cb
        frame:EnableElement("Castbar")
    elseif not cfg.enabled and frame:IsElementEnabled("Castbar") then
        frame:DisableElement("Castbar")
        cb:Hide()
    end
end)

-- preview: every other boss casts something
local PREVIEW_CASTS = { "Shadow Bolt Volley", "Crushing Slam", "Unstable Rift" }
PR:AddHook("preview", function(frame)
    local d = PR:FD(frame)
    local cb = d.bossCast
    if not cb then return end
    local e = d.fake
    local idx = e and e.index or 1
    if not CastCfg().enabled or idx % 2 == 0 or (e and (e.dead or e.offline)) then
        cb:Hide()
        return
    end
    UpdateCastColors(cb)
    local c = CastColors(cb)
    cb:SetMinMaxValues(0, 1)
    cb:SetValue(0.3 + (idx % 3) * 0.22)
    cb:SetStatusBarColor((idx % 3 == 2 and c.locked or c.fill):GetRGBA())
    cb.Text:SetText(PREVIEW_CASTS[idx % 3 + 1])
    cb.TimeText:SetText("1.4")
    cb.Icon:SetTexture(136243)
    cb:Show()
end)

-- support: where the texts of the boss buttons really sit (/gui textdebug)
function PR:BossTextDebug()
    local list = {}
    for _, f in pairs(B.frames) do list[#list + 1] = f end
    for _, f in ipairs(PV.pool) do if f:IsShown() then list[#list + 1] = f end end
    if not list[1] then self:Print("No boss frames (turn on the preview).") return end
    for i = 1, math.min(#list, 2) do
        local f = list[i]
        local d = self:FD(f)
        self:Print(("frame %d: %s  w=%.1f  health w=%.1f"):format(i, d.preview and "preview" or "real", f:GetWidth() or 0,
            d.health and d.health:GetWidth() or 0))
        for _, slot in ipairs({ "power", "health", "name" }) do
            local fs = d.texts and d.texts[slot]
            if fs and fs:IsShown() then
                local p, rel, rp, x, y = fs:GetPoint(1)
                local relName = (rel == d.health and "health") or (rel == f and "frame") or (rel and rel.GetName and rel:GetName()) or tostring(rel)
                self:Print(("  %s: %s -> %s %s (%s, %s)  points=%d  width=%.1f  string=%.1f  justify=%s  left=%.1f right=%.1f (frame %.1f..%.1f)"):format(
                    slot, tostring(p), relName, tostring(rp), tostring(x), tostring(y), fs:GetNumPoints(), fs:GetWidth() or 0,
                    fs:GetStringWidth() or 0, tostring(fs:GetJustifyH()), fs:GetLeft() or 0, fs:GetRight() or 0,
                    f:GetLeft() or 0, f:GetRight() or 0))
            end
        end
    end
end
