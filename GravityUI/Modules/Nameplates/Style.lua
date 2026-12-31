-------------------------------------------------------------------------------
-- GravityUI - Nameplates: oUF style + per-type layout
--
-- Geometry note: regions inside the nameplate tree are positioned with two
-- anchors (corner + corner or left + right) instead of one point plus a
-- size; widths come from the settings, never from measuring the plate.
-------------------------------------------------------------------------------
local _, GUI = ...
local NP = GUI:GetModule("Nameplates")
if not NP then return end
local T = GUI.Theme
local U = GUI.Utils

local issecretvalue = NP.issecretvalue
local Plain = NP.Plain
local type = type

local WHITE = GUI.Media.tex.white
local ARROW_TEX = [[Interface\Minimap\MiniMap-QuestArrow]]

NP.HEALTH_FORMATS = {
    { value = "percent", text = "Percent" },
    { value = "current", text = "Current" },
    { value = "curpct",  text = "Current | Percent" },
    { value = "pctcur",  text = "Percent | Current" },
    { value = "curmax",  text = "Current / Max" },
    { value = "deficit", text = "Missing health" },
}

-------------------------------------------------------------------------------
-- Placement helpers
-------------------------------------------------------------------------------
-- offset of a region's TOPLEFT corner relative to its own anchor point
local CORNER = {
    TOPLEFT = { 0, 0 }, TOP = { -0.5, 0 }, TOPRIGHT = { -1, 0 },
    LEFT = { 0, 0.5 }, CENTER = { -0.5, 0.5 }, RIGHT = { -1, 0.5 },
    BOTTOMLEFT = { 0, 1 }, BOTTOM = { -0.5, 1 }, BOTTOMRIGHT = { -1, 1 },
}

-- region (w x h) with its `point` on rel's `relPoint` + (x, y), two anchors
function NP.Place(region, point, rel, relPoint, x, y, w, h)
    local c = CORNER[point] or CORNER.CENTER
    local lx, ty = (x or 0) + c[1] * w, (y or 0) + c[2] * h
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", rel, relPoint, lx, ty)
    region:SetPoint("BOTTOMRIGHT", rel, relPoint, lx + w, ty - h)
end
local Place = NP.Place

-- icon / element beside the health bar: side -> (own point, health point)
local SIDE = {
    LEFT = { "RIGHT", "LEFT" }, RIGHT = { "LEFT", "RIGHT" },
    TOP = { "BOTTOM", "TOP" }, BOTTOM = { "TOP", "BOTTOM" },
    TOPLEFT = { "BOTTOMLEFT", "TOPLEFT" }, TOPRIGHT = { "BOTTOMRIGHT", "TOPRIGHT" },
    BOTTOMLEFT = { "TOPLEFT", "BOTTOMLEFT" }, BOTTOMRIGHT = { "TOPRIGHT", "BOTTOMRIGHT" },
    CENTER = { "CENTER", "CENTER" },
}
NP.SIDE = SIDE

function NP.PlaceBeside(region, rel, side, x, y, w, h)
    local s = SIDE[side] or SIDE.LEFT
    Place(region, s[1], rel, s[2], x, y, w, h)
end

-- FontString positioned by text slot; width box from the bar width (no measuring)
--   TOP / TOPLEFT / TOPRIGHT: above the bar; BOTTOM*: below; LEFT / CENTER / RIGHT: inside
local function PlaceText(fs, rel, pos, x, y, barW, widthPct)
    local w = math.max(10, barW * (widthPct or 100) / 100)
    local justify = "CENTER"
    if pos == "LEFT" or pos == "TOPLEFT" or pos == "BOTTOMLEFT" then justify = "LEFT"
    elseif pos == "RIGHT" or pos == "TOPRIGHT" or pos == "BOTTOMRIGHT" then justify = "RIGHT" end
    local left
    if justify == "LEFT" then left = 0 elseif justify == "RIGHT" then left = barW - w else left = (barW - w) / 2 end
    left = left + (x or 0)
    fs:ClearAllPoints()
    if pos == "TOP" or pos == "TOPLEFT" or pos == "TOPRIGHT" then
        fs:SetPoint("BOTTOMLEFT", rel, "TOPLEFT", left, y or 0)
        fs:SetPoint("BOTTOMRIGHT", rel, "TOPLEFT", left + w, y or 0)
    elseif pos == "BOTTOM" or pos == "BOTTOMLEFT" or pos == "BOTTOMRIGHT" or pos == "BELOW" then
        fs:SetPoint("TOPLEFT", rel, "BOTTOMLEFT", left, y or 0)
        fs:SetPoint("TOPRIGHT", rel, "BOTTOMLEFT", left + w, y or 0)
    else
        fs:SetPoint("LEFT", rel, "LEFT", left, y or 0)
        fs:SetPoint("RIGHT", rel, "LEFT", left + w, y or 0)
    end
    fs:SetJustifyH(justify)
    fs:SetWordWrap(false)
end
NP.PlaceText = PlaceText

local function IsAbove(pos) return pos == "TOP" or pos == "TOPLEFT" or pos == "TOPRIGHT" end
NP.IsAbove = IsAbove

-------------------------------------------------------------------------------
-- Text colors (secret class tokens go straight into C_ClassColor)
-------------------------------------------------------------------------------
function NP:ColorText(fs, cfg, unit)
    local mode = cfg.color
    if mode == "custom" then
        local c = cfg.customColor or { 1, 1, 1 }
        fs:SetTextColor(c[1], c[2], c[3])
        return
    end
    if (mode == "class" or mode == "reaction") and unit then
        if mode == "class" and Plain(UnitIsPlayer(unit)) then
            local _, cls = UnitClass(unit)
            if issecretvalue(cls) then
                local col = C_ClassColor and C_ClassColor.GetClassColor(cls)
                if col then fs:SetTextColor(col:GetRGB()) return end
            elseif cls then
                fs:SetTextColor(U.ClassColor(cls))
                return
            end
        end
        local reaction = Plain(UnitReaction(unit, "player"))
        local key = reaction and NP.REACTION_KEY[reaction]
        if not key then key = Plain(UnitIsEnemy("player", unit)) and "hostile" or "friendly" end
        fs:SetTextColor(self:ReactionColor(key))
        return
    end
    fs:SetTextColor(1, 1, 1)
end

-------------------------------------------------------------------------------
-- Construction (once per Blizzard nameplate)
-------------------------------------------------------------------------------
local function NewText(parent, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    -- a font before any text: FontStrings without one error on SetText
    T:ApplyFont(fs, 10, "OUTLINE")
    fs:SetWordWrap(false)
    return fs
end
NP.NewText = NewText

-- StatusBar with background. The border lives on its own child frame one
-- level above the bar: a border drawn on the bar itself sits under the fill.
local edges = setmetatable({}, { __mode = "k" })
local texEdges = setmetatable({}, { __mode = "k" })
local shadows = setmetatable({}, { __mode = "k" })
local clipped = setmetatable({}, { __mode = "k" })
local function Bar(parent, clips)
    local sb = CreateFrame("StatusBar", nil, parent)
    if clips then
        sb:SetClipsChildren(true)          -- e.g. absorb overflow stays inside the bar
        clipped[sb] = true
    end
    sb:SetStatusBarTexture(NP:Statusbar())
    GUI:CreateBackdrop(sb)
    GUI:SetBorderSize(sb, 0)
    local edge = CreateFrame("Frame", nil, sb)
    edge:SetAllPoints(sb)
    edge:SetFrameLevel(sb:GetFrameLevel() + 3)
    GUI:CreateBackdrop(edge)
    GUI:SetBackdropColor(edge, 0, 0, 0, 0)
    edges[sb] = edge
    local sh = (clips and parent or sb):CreateTexture(nil, "BACKGROUND", nil, -8)   -- outside a clipping bar
    sh:SetTexture(GUI.Media.tex.shadow)
    sh:SetTextureSliceMargins(16, 16, 16, 16)
    sh:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
    sh:SetPoint("TOPLEFT", sb, "TOPLEFT", -6, 6)
    sh:SetPoint("BOTTOMRIGHT", sb, "BOTTOMRIGHT", 6, -6)
    sh:SetVertexColor(0, 0, 0, 0.6)
    sh:Hide()
    shadows[sb] = sh
    return sb
end
NP.NewBar = Bar

-- border of a bar built with NP.NewBar: pixel lines (size in physical
-- pixels, 0 = none) or a LibSharedMedia border texture; optional soft shadow
function NP:SetEdge(sb, size, r, g, b, a)
    local edge = edges[sb]
    if not edge then return end
    local bd = self.db.border
    edge:SetFrameLevel(sb:GetFrameLevel() + 3)
    if shadows[sb] then shadows[sb]:SetShown(bd.shadow and sb:IsShown() and true or false) end
    local path = bd.style == "texture" and bd.texture ~= "" and GUI.LSM:Fetch("border", bd.texture, true)
    local tf = texEdges[sb]
    if path then
        if not tf then
            -- next to a clipping bar (health), on the bar otherwise (follows its visibility)
            tf = CreateFrame("Frame", nil, clipped[sb] and sb:GetParent() or sb, "BackdropTemplate")
            texEdges[sb] = tf
        end
        tf:SetFrameLevel(sb:GetFrameLevel() + 4)
        local es = bd.edgeSize or 8
        if tf.guiPath ~= path or tf.guiSize ~= es then
            tf.guiPath, tf.guiSize = path, es
            local out = es / 3
            tf:ClearAllPoints()
            tf:SetPoint("TOPLEFT", sb, "TOPLEFT", -out, out)
            tf:SetPoint("BOTTOMRIGHT", sb, "BOTTOMRIGHT", out, -out)
            tf:SetBackdrop({ edgeFile = path, edgeSize = es })
        end
        tf:SetShown(sb:IsShown())
        GUI:SetBorderSize(edge, 0)
        if r then tf:SetBackdropBorderColor(r, g, b, a or 1) end
        return
    end
    if tf then tf:Hide() end
    if size then GUI:SetBorderSize(edge, size) end
    if r then GUI:SetBorderColor(edge, r, g, b, a or 1) end
end

-- show / hide a bar together with its texture border
function NP:SetBarShown(sb, shown)
    sb:SetShown(shown)
    local tf = texEdges[sb]
    if tf then tf:SetShown(shown and self.db.border.style == "texture" and self.db.border.texture ~= "") end
    if shadows[sb] then shadows[sb]:SetShown(shown and self.db.border.shadow and true or false) end
end

-- overlay texture choices: "" = flat color, "stripes" (fine / medium /
-- wide, tiled), or a statusbar name
local STRIPE_TEX = { stripes = "stripe", stripesMedium = "stripeMedium", stripesWide = "stripeWide" }
function NP.IsTiled(name) return STRIPE_TEX[name or ""] ~= nil end
function NP:OverlayTexture(name)
    if not name or name == "" then return WHITE end
    local st = STRIPE_TEX[name]
    if st then return GUI.Media.tex[st] or GUI.Media.tex.stripe end
    return GUI.Media:Statusbar(name)
end

-------------------------------------------------------------------------------
-- Base kits: health bar + absorb + text layer (name / health / level, raid
-- marker, classification, quest). Built ahead of time on a hidden holder
-- (prewarm) and attached in the oUF style, so plates that appear in a crowd
-- pay no construction. Everything else is built on first need (EnsureParts).
-------------------------------------------------------------------------------
local basePool = {}
local baseHolder = CreateFrame("Frame")
baseHolder:Hide()

function NP:NewBaseKit()
    local root = CreateFrame("Frame", nil, baseHolder)
    local kit = { root = root }

    local health = Bar(root, true)
    -- oUF sizes its prediction widgets from GetWidth: never hand it a secret
    local realGetWidth = health.GetWidth
    health.GetWidth = function(bar)
        local w = realGetWidth(bar)
        if issecretvalue(w) or type(w) ~= "number" then
            return (kit.owner and NP:FD(kit.owner).healthW) or 100
        end
        return w
    end
    -- event registration only (UNIT_FACTION / UNIT_FLAGS / threat); colors are ours
    health.colorTapping, health.colorReaction, health.colorThreat, health.colorSelection = true, true, true, true
    health.UpdateColor = function(f, event, unit) NP:HealthColorPath(f, event, unit) end
    health.PostUpdate = function(bar, unit)
        local owner = bar.__owner or kit.owner
        if owner then NP:HealthPostUpdate(owner, unit) end
    end
    kit.health = health

    local absorb = CreateFrame("StatusBar", nil, health)
    absorb:SetStatusBarTexture(WHITE)
    kit.absorb = absorb
    -- "whole shield": the part of the shield beyond the missing health, drawn
    -- back over the health from its fill edge (a clip frame over the filled
    -- part shows only that excess of a bar filling left from the bar's end)
    local overClip = CreateFrame("Frame", nil, health)
    overClip:SetClipsChildren(true)
    overClip:Hide()
    local absorbOver = CreateFrame("StatusBar", nil, overClip)
    absorbOver:SetStatusBarTexture(WHITE)
    absorbOver:SetReverseFill(true)
    absorbOver:SetMinMaxValues(0, 1)
    absorbOver:SetValue(0)
    kit.overClip, kit.absorbOver = overClip, absorbOver
    local healAbsorb = CreateFrame("StatusBar", nil, health)
    healAbsorb:SetStatusBarTexture(WHITE)
    kit.healAbsorb = healAbsorb
    -- over-absorb indicator (alpha set by oUF from the "clamped" flag)
    local over = absorb:CreateTexture(nil, "OVERLAY", nil, 2)
    over:SetAlpha(0)
    kit.over = over
    if GUI.is122 then
        -- 12.2: the calculator's amounts / flags may lack the capability the
        -- setters ask for: guarded setters (Core\Absorbs.lua; the bar clips
        -- its children itself)
        GUI.Absorbs.Guard122(absorb, "DamageAbsorb", health)
        GUI.Absorbs.Guard122(healAbsorb, "HealAbsorb", health)
        GUI.Absorbs.Guard122(over, "OverDamageAbsorbIndicator", health)
    end
    -- shared absorb behavior (Core\Absorbs.lua): shield clamped to the
    -- missing health, heal absorb to the current health
    local E = Enum
    if E and E.UnitDamageAbsorbClampMode and E.UnitDamageAbsorbClampMode.MissingHealth then
        health.damageAbsorbClampMode = E.UnitDamageAbsorbClampMode.MissingHealth
    end
    if E and E.UnitHealAbsorbClampMode and E.UnitHealAbsorbClampMode.CurrentHealth then
        health.healAbsorbClampMode = E.UnitHealAbsorbClampMode.CurrentHealth
    end

    local layer = CreateFrame("Frame", nil, root)
    layer:SetAllPoints(root)
    kit.layer = layer
    kit.name = NewText(layer)
    kit.healthText = NewText(layer)
    kit.level = NewText(layer)

    local raid = layer:CreateTexture(nil, "OVERLAY", nil, 2)
    raid:SetTexture([[Interface\TargetingFrame\UI-RaidTargetingIcons]])
    raid:Hide()
    raid.Override = function(f) NP:UpdateRaidMarker(f) end
    kit.raid = raid

    local class = layer:CreateTexture(nil, "OVERLAY", nil, 1)
    class:Hide()
    kit.class = class

    local quest = layer:CreateTexture(nil, "OVERLAY", nil, 1)
    quest:SetAtlas("QuestNormal")
    quest:Hide()
    kit.quest = quest
    return kit
end

function NP:BasePoolSize() return #basePool end
function NP:PrewarmBase() basePool[#basePool + 1] = self:NewBaseKit() end

-- kit: an own kit (the options preview); nil = a spare one from the pool
function NP:AttachBaseKit(frame, kit)
    kit = kit or table.remove(basePool) or self:NewBaseKit()
    kit.owner = frame
    local root, health = kit.root, kit.health
    root:SetParent(frame)
    root:ClearAllPoints()
    root:SetAllPoints(frame)
    local level = frame:GetFrameLevel()
    root:SetFrameLevel(level)
    health:SetFrameLevel(level + 2)
    kit.absorb:SetFrameLevel(level + 3)
    kit.overClip:SetFrameLevel(level + 3)
    kit.absorbOver:SetFrameLevel(level + 3)
    kit.healAbsorb:SetFrameLevel(level + 3)
    kit.layer:SetFrameLevel(level + 8)
    root:Show()
    frame.Health = health
    -- the absorb widgets must exist before oUF enables the health element: it
    -- registers UNIT_ABSORB_AMOUNT_CHANGED / UNIT_HEAL_ABSORB_AMOUNT_CHANGED
    -- only for widgets present then (without them a shield only redrew with
    -- the next health change - hits on the shield showed nothing). The layout
    -- takes them off again where switched off.
    health.DamageAbsorb = kit.absorb
    health.HealAbsorb = kit.healAbsorb
    health.OverDamageAbsorbIndicator = kit.over
    frame.GUIAbsorb = kit.absorb
    frame.GUIAbsorbClip, frame.GUIAbsorbOver = kit.overClip, kit.absorbOver
    frame.GUIHealAbsorb, frame.GUIOverAbsorb = kit.healAbsorb, kit.over
    frame.GUILayer = kit.layer
    frame.GUIName, frame.GUIHealthText, frame.GUILevel = kit.name, kit.healthText, kit.level
    frame.RaidTargetIndicator = kit.raid
    frame.GUIClassification, frame.GUIQuest = kit.class, kit.quest
end

function NP:Style(frame)
    GUI.oUFPatch(frame)   -- before oUF enables the elements (Core\oUFPatches.lua)
    -- only the always-visible parts; castbar, auras, highlight decoration and
    -- the personal power bar follow on first need (EnsureParts)
    self:Step(self.AttachBaseKit, self, frame)
end

-- parts a plate type needs, built once per plate frame on first need. The
-- castbar comes from the kit pool (cheap); aura containers are queued on the
-- shared build driver when this frame's build budget is used up.
function NP:EnsureParts(frame, d, tdb)
    local full = tdb.show and not tdb.nameOnly
    if full and not frame.GUIGlow then self:Step(self.BuildDecor, self, frame, frame.Health) end
    if d.ptype == "personal" and not frame.GUIPower then
        self:Step(self.BuildPower, self, frame, frame:GetFrameLevel())
    end
    if full and tdb.castbar and not frame.Castbar then
        self:Step(self.BuildCastbar, self, frame)
        if d.unit and frame.Castbar and frame.Castbar.ForceUpdate then pcall(frame.Castbar.ForceUpdate, frame.Castbar) end
    end
    if full and not d.auras and self.NeedsAuras and self:NeedsAuras(d, tdb) then
        self:QueueBuild(frame)
    end
end

-- texts + icons above everything of the bar (kept for callers; part of the kit)
function NP:BuildTexts() end

-- execute tint, highlight wash, glow, arrows
function NP:BuildDecor(frame, health)
    local exec = health:CreateTexture(nil, "ARTWORK", nil, 3)
    exec:SetTexture(WHITE)
    exec:SetBlendMode("ADD")
    exec:Hide()
    frame.GUIExecute = exec

    local wash = health:CreateTexture(nil, "OVERLAY", nil, 6)
    wash:SetTexture(WHITE)
    wash:SetBlendMode("ADD")
    wash:SetAllPoints(health)
    wash:Hide()
    frame.GUIWash = wash

    -- target / focus texture overlay
    local overlay = health:CreateTexture(nil, "OVERLAY", nil, 5)
    overlay:SetAllPoints(health)
    overlay:Hide()
    frame.GUIOverlay = overlay
    -- focus overlay apart: a focus that is also the target keeps its stripes
    local overlayF = health:CreateTexture(nil, "OVERLAY", nil, 6)
    overlayF:SetAllPoints(health)
    overlayF:Hide()
    frame.GUIOverlayFocus = overlayF

    -- target / focus glow behind the bar
    local glow = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    glow:SetTexture(GUI.Media.tex.shadow)
    glow:SetTextureSliceMargins(16, 16, 16, 16)
    glow:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
    glow:Hide()
    frame.GUIGlow = glow

    -- arrows beside the target
    local arrows = {}
    for i = 1, 2 do
        local a = frame:CreateTexture(nil, "OVERLAY")
        a:SetTexture(ARROW_TEX)
        a:SetDesaturated(true)
        a:SetRotation(i == 1 and -math.pi / 2 or math.pi / 2)
        a:Hide()
        arrows[i] = a
    end
    frame.GUIArrows = arrows
    -- the first layout of this plate ran without the decoration: place it now
    local d = self:FD(frame)
    if d.ptype then self:Step(self.LayoutDecor, self, frame) end
end

-- personal power (element enabled only on the personal plate)
function NP:BuildPower(frame, level)
    local power = Bar(frame)
    power:SetFrameLevel(level + 2)
    power.colorPower = true
    power.skipTickColor = true     -- color unchanged by value ticks (Core\oUFPatches.lua)
    GUI.oUFPatch(frame)            -- already done in NP:Style; no-op then
    power:Hide()
    frame.GUIPower = power
end

-------------------------------------------------------------------------------
-- Layout (per plate type; re-run when the type or a setting changes)
-------------------------------------------------------------------------------
local Interp = Enum and Enum.StatusBarInterpolation

local function LayoutBase(self, frame, d, db, tdb)
    local w, h = tdb.width, tdb.height
    local health = frame.Health
    -- like Blizzard's own plates: castbar room at the bottom of the plate, the
    -- bar right above it (the plate's bottom edge sits at the unit)
    Place(health, "BOTTOM", frame, "BOTTOM", 0, self:BarBaseline(), w, h)
    -- a new texture path creates a new fill object: re-anchor its dependents
    local tex = self:Statusbar()
    if d.healthTex ~= tex then
        if d.healthTex then self:QueueAuraRebuild() end
        d.healthTex = tex
        health:SetStatusBarTexture(tex)
    end
    if Interp then
        health.smoothing = db.smooth and Interp.ExponentialEaseOut or Interp.Immediate
    end
    local bg = db.bgColor
    GUI:SetBackdropColor(health, bg[1], bg[2], bg[3], db.bgAlpha)
    d.borderSize = nil
    self:SetBarShown(health, not tdb.nameOnly and tdb.show)

    -- the fill texture object changes with SetStatusBarTexture: re-anchor
    local fill = health:GetStatusBarTexture()
    local A = GUI.Absorbs
    local ab = db.absorbs
    local sh, ha = ab.shield, ab.healAbsorb
    local abs = frame.GUIAbsorb
    abs:ClearAllPoints()
    -- the shield starts at the health fill edge and runs into the missing
    -- health (the bar clips what passes its end). "full" (whole shield): the
    -- shield is measured against the max health, and what does not fit into
    -- the missing health is drawn back over the health, ending at the fill
    -- edge - the striped part shrinks with every hit until it breaks.
    -- "missing": only the part that fits into the missing health.
    local full = sh.mode == "full"
    abs:SetPoint("TOPLEFT", fill, "TOPRIGHT")
    abs:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT")
    abs:SetWidth(w)
    abs:SetReverseFill(false)
    local clip, absOver = frame.GUIAbsorbClip, frame.GUIAbsorbOver
    clip:ClearAllPoints()
    clip:SetPoint("TOPLEFT", health, "TOPLEFT")
    clip:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
    absOver:ClearAllPoints()
    absOver:SetPoint("TOPRIGHT", health, "TOPRIGHT")
    absOver:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT")
    absOver:SetWidth(w)
    absOver:SetStatusBarTexture(A.ShieldTexture(sh, tex))
    absOver:SetStatusBarColor(sh.color[1], sh.color[2], sh.color[3], sh.alpha)
    local overOn = full and sh.enabled and true or false
    d.absorbOver = overOn or nil
    clip:SetShown(overOn)
    local CM = Enum and Enum.UnitDamageAbsorbClampMode
    local clamp = CM and (full and CM.MaximumHealth or CM.MissingHealth)
    if clamp and health.damageAbsorbClampMode ~= clamp then
        health.damageAbsorbClampMode = clamp
        -- the calculator is made once when oUF enables the element
        local calc = health.values
        if calc and calc.SetDamageAbsorbClampMode then pcall(calc.SetDamageAbsorbClampMode, calc, clamp) end
    end
    abs:SetStatusBarTexture(A.ShieldTexture(sh, tex))
    abs:SetStatusBarColor(sh.color[1], sh.color[2], sh.color[3], sh.alpha)
    if sh.enabled then
        health.DamageAbsorb = abs
        abs:Show()
    else
        health.DamageAbsorb = nil
        abs:Hide()
    end
    -- over-absorb indicator inside the bar end (the bar clips its children)
    local over = frame.GUIOverAbsorb
    local size = A.StyleOvershield(over, sh)
    over:ClearAllPoints()
    over:SetPoint("TOPRIGHT", health, "TOPRIGHT")
    over:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT")
    over:SetWidth(size)
    local glow = sh.enabled and sh.overshield
    health.OverDamageAbsorbIndicator = glow and over or nil
    over:SetShown(glow and true or false)
    -- heal absorb: from the fill edge backwards
    local hab = frame.GUIHealAbsorb
    hab:ClearAllPoints()
    hab:SetPoint("TOPRIGHT", fill, "TOPRIGHT")
    hab:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
    hab:SetWidth(w)
    hab:SetReverseFill(true)
    hab:SetStatusBarTexture(A.Texture(ha.texture, "flat", tex))
    hab:SetStatusBarColor(ha.color[1], ha.color[2], ha.color[3], ha.alpha)
    if ha.enabled then
        health.HealAbsorb = hab
        hab:Show()
    else
        health.HealAbsorb = nil
        hab:Hide()
    end

    self:LayoutDecor(frame)
end

-- glow / arrows / execute geometry (decoration is built on first need)
function NP:LayoutDecor(frame)
    local health = frame.Health
    local exec = frame.GUIExecute
    if not exec then return end
    exec:ClearAllPoints()
    exec:SetAllPoints(health:GetStatusBarTexture())
    local glow = frame.GUIGlow
    glow:ClearAllPoints()
    glow:SetPoint("TOPLEFT", health, "TOPLEFT", -7, 7)
    glow:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 7, -7)
    local as = self.db.highlight.target.arrowSize
    NP.PlaceBeside(frame.GUIArrows[1], health, "LEFT", -3, 0, as, as)
    NP.PlaceBeside(frame.GUIArrows[2], health, "RIGHT", 3, 0, as, as)
end

local function LayoutTexts(self, frame, _, _, tdb)
    local w = tdb.width
    local health = frame.Health
    local name, ht, lv = frame.GUIName, frame.GUIHealthText, frame.GUILevel
    local nc, hc, lc = tdb.name, tdb.health, tdb.level
    self:ApplyFont(name, nc)
    self:ApplyFont(ht, hc)
    self:ApplyFont(lv, lc)
    if tdb.nameOnly then
        local y = self:BarBaseline() + tdb.height / 2 + (nc.y or 0)
        name:ClearAllPoints()
        name:SetPoint("LEFT", frame, "BOTTOM", -w + (nc.x or 0), y)
        name:SetPoint("RIGHT", frame, "BOTTOM", w + (nc.x or 0), y)
        name:SetJustifyH("CENTER")
    else
        PlaceText(name, health, nc.position, nc.x, nc.y, w, nc.widthPct)
    end
    PlaceText(ht, health, hc.position, hc.x, hc.y, w, hc.widthPct)
    PlaceText(lv, health, lc.position, lc.x, lc.y, w, lc.widthPct)
    name:SetShown(tdb.show and nc.show)
    ht:SetShown(tdb.show and hc.show and not tdb.nameOnly)
    lv:SetShown(tdb.show and lc.show and not tdb.nameOnly)
end

local function LayoutIcons(_, frame, _, db, tdb)
    local health = frame.Health
    local ic = db.icons
    local rm, cl, qu = ic.raidMarker, ic.classification, ic.quest
    -- raid marker: the plate type's own place, or the Icons tab's
    local mp, mx, my = rm.point, rm.x, rm.y
    if tdb.markerPos and tdb.markerPos ~= "global" then
        mp, mx, my = tdb.markerPos, tdb.markerX or 0, tdb.markerY or 0
    end
    NP.PlaceBeside(frame.RaidTargetIndicator, tdb.nameOnly and frame.GUIName or health, mp, mx, my, NP:MarkerSize(tdb), NP:MarkerSize(tdb))
    NP.PlaceBeside(frame.GUIClassification, health, cl.point, cl.x, cl.y, cl.size, cl.size)
    NP.PlaceBeside(frame.GUIQuest, health, qu.point, qu.x, qu.y, qu.size, qu.size)
end

-- every part on its own: one failing part never blanks the rest of the plate
function NP:LayoutPlate(frame)
    local d = self:FD(frame)
    local db = self.db
    local tdb = self:TypeDB(d.ptype)
    d.healthW = tdb.width
    d.hidden = not tdb.show
    self:Step(self.EnsureParts, self, frame, d, tdb)
    local ok = self:Step(LayoutBase, self, frame, d, db, tdb)
    ok = self:Step(LayoutTexts, self, frame, d, db, tdb) and ok
    ok = self:Step(LayoutIcons, self, frame, d, db, tdb) and ok
    ok = self:Step(self.LayoutPower, self, frame, d, tdb) and ok
    if self.LayoutCastbar then ok = self:Step(self.LayoutCastbar, self, frame, d, tdb) and ok end
    if self.LayoutAuras then ok = self:Step(self.LayoutAuras, self, frame, d, tdb) and ok end
    return ok
end

function NP:LayoutPower(frame, d, tdb)
    local power = frame.GUIPower
    if not power then return end
    local want = d.ptype == "personal" and tdb.power and tdb.power.show and tdb.show
    if want then
        Place(power, "TOP", frame.Health, "BOTTOM", 0, -1, tdb.width, tdb.power.height)
        power:SetStatusBarTexture(self:Statusbar())
        local bg = self.db.bgColor
        GUI:SetBackdropColor(power, bg[1], bg[2], bg[3], self.db.bgAlpha)
        NP:SetEdge(power, self.db.border.size, self.db.border.color[1], self.db.border.color[2], self.db.border.color[3], 1)
        if not frame.Power then frame.Power = power end
        if not frame:IsElementEnabled("Power") then frame:EnableElement("Power") end
        power:Show()
    else
        if frame.Power and frame:IsElementEnabled("Power") then frame:DisableElement("Power") end
        power:Hide()
    end
end

-------------------------------------------------------------------------------
-- Content (texts / icons) for the current unit
-------------------------------------------------------------------------------
-- WoW Forever surnames (Forever > Surnames): "Name Surname" on player plates
local Surname = GUI.Compat.Surname
local PLAYER_TYPE = { friendlyPlayer = true, enemyPlayer = true }

function NP:UpdateName(frame)
    local d = self:FD(frame)
    local unit = d.unit
    if not unit then return end
    local fs = frame.GUIName
    local cfg = self:TypeDB(d.ptype).name
    -- UnitName may be secret: only handed to SetText / SetFormattedText
    local name = UnitName(unit)
    if PLAYER_TYPE[d.ptype] and name then
        local has, surname = Surname(unit, "nameplates")
        if has and pcall(fs.SetFormattedText, fs, "%s %s", name, surname) then
            self:ColorText(fs, cfg, unit)
            return
        end
    end
    fs:SetText(name)
    self:ColorText(fs, cfg, unit)
end

local LEVEL_BOSS = "|cffff4040??|r"
function NP:UpdateLevel(frame)
    local d = self:FD(frame)
    local unit = d.unit
    local fs = frame.GUILevel
    if not unit or not fs:IsShown() then return end
    local level = UnitEffectiveLevel and UnitEffectiveLevel(unit) or UnitLevel(unit)
    local cfg = self:TypeDB(d.ptype).level
    if issecretvalue(level) then
        fs:SetFormattedText("%s", level)
        self:ColorText(fs, cfg, unit)
        return
    end
    if not level or level <= 0 then
        fs:SetText(LEVEL_BOSS)
        return
    end
    fs:SetText(level)
    if cfg.color == "white" and not Plain(UnitIsPlayer(unit)) and GetCreatureDifficultyColor then
        local c = GetCreatureDifficultyColor(level)
        if c then fs:SetTextColor(c.r, c.g, c.b) return end
    end
    self:ColorText(fs, cfg, unit)
end

local DEAD_TEXT = DEAD or "Dead"
-- format strings per "decimals" setting, built once (no concat per health event)
local PCT_FMT    = { [true] = "%.1f%%", [false] = "%d%%" }
local CURPCT_FMT = { [true] = "%s | %.1f%%", [false] = "%s | %d%%" }
local PCTCUR_FMT = { [true] = "%.1f%% | %s", [false] = "%d%% | %s" }
local function HealthText(fs, unit, fmt, decimals)
    if Plain(UnitIsDeadOrGhost(unit)) then
        fs:SetText(DEAD_TEXT)
        return
    end
    local scale = CurveConstants and CurveConstants.ScaleTo100
    local dec = decimals and true or false
    if fmt == "current" then
        fs:SetText(AbbreviateNumbers(UnitHealth(unit)))
    elseif fmt == "curpct" then
        fs:SetFormattedText(CURPCT_FMT[dec], AbbreviateNumbers(UnitHealth(unit)), UnitHealthPercent(unit, true, scale))
    elseif fmt == "pctcur" then
        fs:SetFormattedText(PCTCUR_FMT[dec], UnitHealthPercent(unit, true, scale), AbbreviateNumbers(UnitHealth(unit)))
    elseif fmt == "curmax" then
        fs:SetFormattedText("%s / %s", AbbreviateNumbers(UnitHealth(unit)), AbbreviateNumbers(UnitHealthMax(unit)))
    elseif fmt == "deficit" then
        fs:SetText(C_StringUtil.TruncateWhenZero(UnitHealthMissing(unit, true)))
    else
        fs:SetFormattedText(PCT_FMT[dec], UnitHealthPercent(unit, true, scale))
    end
end

function NP:UpdateHealthText(frame, unit)
    local fs = frame.GUIHealthText
    if not fs or not fs:IsShown() then return end
    local d = self:FD(frame)
    local tdb = self:TypeDB(d.ptype)
    local ok = pcall(HealthText, fs, unit, tdb.healthFormat, tdb.healthDecimals)
    if not ok then fs:SetText("") end
end

-- "whole shield": the excess over the missing health, from the calculator
-- oUF just filled (values may be secret: straight into the bar)
local function UpdateAbsorbOver(frame)
    local calc = frame.Health and frame.Health.values
    local bar = frame.GUIAbsorbOver
    if not (calc and bar and calc.GetDamageAbsorbs) then return end
    bar:SetMinMaxValues(0, calc:GetMaximumHealth())
    local v = (calc:GetDamageAbsorbs())
    -- 12.2: the multi-value getter documents no capability (SetValue asks
    -- for Scalar): the total instead - the clamp to the maximum health is
    -- the bar's own (its range is the maximum health)
    if GUI.is122 and not GUI.Compat.Takes("calc:GetDamageAbsorbs", "Scalar", v) then
        v = calc:GetTotalDamageAbsorbs()
    end
    bar:SetValue(v)
end

-- oUF Health PostUpdate (after every health / max / absorb change)
function NP:HealthPostUpdate(frame, unit)
    if not unit or frame.__unit ~= unit then return end
    if self:FD(frame).absorbOver then pcall(UpdateAbsorbOver, frame) end
    self:UpdateHealthText(frame, unit)
    if self.UpdateExecute then self:Step(self.UpdateExecute, self, frame, unit) end
end

-- raid marker size of a plate type (0 = the Icons tab's size)
function NP:MarkerSize(tdb)
    local s = tdb and tdb.markerSize
    if type(s) == "number" and s > 0 then return s end
    return self.db.icons.raidMarker.size
end

function NP:UpdateRaidMarker(frame)
    local d = self:FD(frame)
    local tex = frame.RaidTargetIndicator
    local unit = frame.__unit
    local tdb = self:TypeDB(d.ptype)
    if not unit or not (tdb.show and tdb.icons and self.db.icons.raidMarker.enabled) then tex:Hide() return end
    -- the index may be secret: type() only, the texture call accepts it
    local index = GetRaidTargetIndex(unit)
    if type(index) == "nil" then
        tex:Hide()
    elseif GUI.is122 then
        -- 12.2: the secret index has no Quantity tag (SetRaidTargetIconTexture
        -- refuses it): drawn as an inline texture glyph at the marker size.
        -- 71601: now Index (SetSpriteSheetCell asks for Index) - can be
        -- simplified after an in-game test
        GUI.Compat.SetRaidMarker(tex, index, self:MarkerSize(tdb))
        tex:Show()
    else
        SetRaidTargetIconTexture(tex, index)
        tex:Show()
    end
end

local CLASS_ATLAS = {
    worldboss = "nameplates-icon-elite-gold", elite = "nameplates-icon-elite-gold",
    rareelite = "nameplates-icon-elite-silver", rare = "nameplates-icon-rareelite",
}
NP.CLASS_ATLAS = CLASS_ATLAS     -- (options preview)

function NP:UpdateIcons(frame)
    local d = self:FD(frame)
    local unit = d.unit
    local tdb = self:TypeDB(d.ptype)
    local ic = self.db.icons
    local on = unit and tdb.show and tdb.icons and not tdb.nameOnly
    local cls = frame.GUIClassification
    local atlas = on and ic.classification.enabled and (d.ptype == "enemyNPC" or d.ptype == "friendlyNPC")
        and CLASS_ATLAS[Plain(UnitClassification(unit)) or ""]
    if atlas then
        cls:SetAtlas(atlas)
        cls:Show()
    else
        cls:Hide()
    end
    local quest = on and ic.quest.enabled and d.ptype ~= "personal" and self:IsQuestMob(frame)
    frame.GUIQuest:SetShown(quest and true or false)
    self:UpdateRaidMarker(frame)
end

function NP:UpdatePlateContent(frame)
    local d = self:FD(frame)
    if not d.unit then return end
    self:Step(self.UpdateName, self, frame)
    self:Step(self.UpdateLevel, self, frame)
    self:Step(self.UpdateIcons, self, frame)
    self:UpdateHealthText(frame, d.unit)
    if self.UpdateExecute then self:Step(self.UpdateExecute, self, frame, d.unit, true) end
    if self.UpdateAuraVisibility then self:Step(self.UpdateAuraVisibility, self, frame, d) end
end

-------------------------------------------------------------------------------
-- Highlights: border, glow, arrows, wash (target > focus; mouseover wash)
-------------------------------------------------------------------------------
function NP:SetWash(d, wash, texName, c, alpha)
    texName = texName or ""
    if d.washTex ~= texName then
        d.washTex = texName
        wash:SetTexture(self:OverlayTexture(texName), "REPEAT", "REPEAT")
        wash:SetHorizTile(NP.IsTiled(texName))
        wash:SetVertTile(NP.IsTiled(texName))
        wash:SetBlendMode(texName == "" and "ADD" or "BLEND")
    end
    wash:SetVertexColor(c[1], c[2], c[3], alpha)
    wash:Show()
end
function NP:UpdateHighlight(frame)
    local d = self:FD(frame)
    local db = self.db
    local h = db.highlight
    local tg, fo, mo = h.target, h.focus, h.mouseover
    local health = frame.Health
    local tdb = self:TypeDB(d.ptype)
    local visible = tdb.show and not tdb.nameOnly

    if visible then
        local bc, size = db.border.color, db.border.size
        if d.isTarget and tg.border then
            bc, size = tg.borderColor, tg.borderSize
        elseif d.isFocus and fo.border then
            bc = fo.borderColor
        end
        if d.borderSize ~= size then
            d.borderSize = size
            self:SetEdge(health, size)
        end
        self:SetEdge(health, nil, bc[1], bc[2], bc[3], 1)
    end
    if not frame.GUIGlow then return end   -- decoration failed to build (error reported once)

    local glow = frame.GUIGlow
    local gc, ga
    if d.isTarget and tg.glow then gc, ga = tg.glowColor, tg.glowAlpha
    elseif d.isFocus and fo.glow then gc, ga = fo.glowColor, fo.glowAlpha end
    if gc and visible then
        glow:SetVertexColor(gc[1], gc[2], gc[3], ga)
        glow:Show()
    else
        glow:Hide()
    end

    local showArrows = d.isTarget and tg.arrows and tdb.show
    for _, a in ipairs(frame.GUIArrows) do
        if showArrows then a:SetVertexColor(tg.arrowColor[1], tg.arrowColor[2], tg.arrowColor[3], 1) end
        a:SetShown(showArrows and true or false)
    end

    local wash = frame.GUIWash
    if visible and d.isMouse and mo.enabled and not d.isTarget then
        self:SetWash(d, wash, mo.texture, mo.color, mo.alpha)
    elseif visible and d.isTarget and tg.wash then
        self:SetWash(d, wash, "", tg.washColor, tg.washAlpha)
    else
        wash:Hide()
    end

    -- texture overlays: target and focus each on their own texture, so a
    -- focus taken as target keeps its focus overlay (drawn above the target's)
    local function PaintOverlay(tex, ov, key)
        if not tex then return end
        if ov and visible then
            local name = ov.texture or ""
            if d[key] ~= name then
                d[key] = name
                tex:SetTexture(self:OverlayTexture(name), "REPEAT", "REPEAT")
                tex:SetHorizTile(NP.IsTiled(name))
                tex:SetVertTile(NP.IsTiled(name))
            end
            tex:SetVertexColor(ov.color[1], ov.color[2], ov.color[3], ov.alpha)
            tex:Show()
        else
            tex:Hide()
        end
    end
    PaintOverlay(frame.GUIOverlay, d.isTarget and tg.overlay.enabled and tg.overlay or nil, "overlayTex")
    PaintOverlay(frame.GUIOverlayFocus, d.isFocus and fo.overlay.enabled and fo.overlay or nil, "overlayTexF")
end
