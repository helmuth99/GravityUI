-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: portraits + shared helpers of the extra groups
--
-- Portraits (party / raid buttons): 2D face, 3D model or class icon, either
-- attached outside the button (left / right of it) or as a translucent
-- overlay inside the health bar. Every button gets one Texture; the
-- PlayerModel is only created when 3D is used for the first time. The oUF
-- Portrait element always points at the active widget (element swap:
-- disable, replace, enable). 3D models don't follow the alpha of their
-- parents, so a light ticker mirrors the effective alpha (range fade,
-- preview transparency, inside opacity) onto every visible model.
--
-- The second half holds helpers shared by Pets.lua / Targets.lua / Boss.lua:
-- style registration, single unit spawns, containers + movers, visibility
-- drivers, header attribute writes, NPC colors and the preview frames of the
-- extra groups. Everything protected runs out of combat only.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
local U = GUI.Utils

local issecretvalue = PR.issecretvalue
local Plain = PR.Plain

-------------------------------------------------------------------------------
-- Defaults (party + raid layout tables)
-------------------------------------------------------------------------------
local function PortraitDefaults()
    return {
        mode   = "none",       -- none | 2d | 3d | class
        style  = "attached",   -- attached (outside the frame) | inside (overlay in the health bar)
        side   = "LEFT",       -- LEFT | RIGHT
        size   = 0,            -- 0 = frame height (attached) / health bar height (inside)
        gap    = 2,            -- attached only
        alpha  = 0.4,          -- inside only
        border = { size = 1, classColor = false, color = { 0, 0, 0 } },
    }
end
PR.PortraitDefaults = PortraitDefaults
PR.DEFAULTS.party.portrait = PortraitDefaults()
PR.DEFAULTS.raid.portrait = PortraitDefaults()

local SUPPORTED = { party = true, raid = true }
local VALID_MODE = { none = true, ["2d"] = true, ["3d"] = true, class = true }

local function Cfg(kind)
    if not SUPPORTED[kind] then return nil end
    local l = PR:L(kind)
    return l and l.portrait
end

-------------------------------------------------------------------------------
-- Painting helpers
-------------------------------------------------------------------------------
local CROP = 0.12
local QUESTION = [[Interface\Icons\INV_Misc_QuestionMark]]

local function Crop(tex) tex:SetTexCoord(CROP, 1 - CROP, CROP, 1 - CROP) end

-- class icon; a secret / unknown class shows a question mark
local function PaintClass(tex, class)
    if class and not issecretvalue(class) and class ~= "" then
        tex:SetAtlas("classicon-" .. class)
    else
        tex:SetTexture(QUESTION)
        Crop(tex)
    end
end

-- oUF Portrait override for the Texture widget (2D face / class icon)
local function TextureOverride(frame, _, unit)
    local own = frame.__unit
    if not own or (unit and unit ~= own) then return end
    local el = frame.Portrait
    local p = PR:FD(frame).portrait
    if not (el and p) then return end
    if p.mode == "class" then
        local _, class = UnitClass(own)
        PaintClass(el, class)
    elseif SetPortraitTexture then
        SetPortraitTexture(el, own)
        Crop(el)
    end
    el:SetDesaturated(Plain(UnitIsConnected(own)) == false)
end

-------------------------------------------------------------------------------
-- 3D alpha mirror (models ignore the alpha of their parents)
-------------------------------------------------------------------------------
local models = setmetatable({}, { __mode = "k" })   -- [PlayerModel] = holder
-- last alpha mirrored per model: the 5 Hz tick only calls the setter when it
-- changed. Cleared on OnShow / OnModelLoaded (a (re)loaded model may come
-- back at full alpha), so a fresh model always gets the alpha again.
local modelAlpha = setmetatable({}, { __mode = "k" })
local mirror

local function MirrorAlpha()
    local any = false
    for model, holder in pairs(models) do
        if model:IsVisible() then
            any = true
            local a = Plain(holder:GetEffectiveAlpha()) or 1
            if modelAlpha[model] ~= a then
                modelAlpha[model] = a
                if model.SetModelAlpha then model:SetModelAlpha(a) else model:SetAlpha(a) end
            end
        end
    end
    if not any and mirror then
        mirror:Cancel()
        mirror = nil
    end
end

local function EnsureMirror()
    if not mirror then mirror = C_Timer.NewTicker(0.2, MirrorAlpha) end
end

local function ModelShown(m)
    modelAlpha[m] = nil
    EnsureMirror()
end

local function ModelLoaded(m) modelAlpha[m] = nil end

local function Model(p)
    if p.model then return p.model end
    local m = CreateFrame("PlayerModel", nil, p.holder)
    m:Hide()
    -- the mirror stops while no model is visible; becoming visible restarts it
    m:SetScript("OnShow", ModelShown)
    m:HookScript("OnModelLoaded", ModelLoaded)
    p.model = m
    models[m] = p.holder
    return m
end

-------------------------------------------------------------------------------
-- Element swap (real buttons): frame.Portrait = active widget or nil
-------------------------------------------------------------------------------
local function Swap(frame, d, mode)
    local p = d.portrait
    local want
    if mode == "3d" then
        want = Model(p)
        p.tex:Hide()
        EnsureMirror()
    elseif mode == "2d" or mode == "class" then
        want = p.tex
        if p.model then
            p.model:Hide()
            p.model:ClearModel()
        end
    elseif p.model then
        p.model:Hide()
        p.model:ClearModel()
    end
    local styled = frame.guiStyled and frame.EnableElement
    if frame.Portrait == want then
        local changed = p.mode ~= mode
        p.mode = mode
        if want and changed and styled and frame:IsElementEnabled("Portrait") and want.ForceUpdate then
            want:ForceUpdate()
        end
        return
    end
    if styled and frame:IsElementEnabled("Portrait") then frame:DisableElement("Portrait") end
    frame.Portrait = want
    p.mode = mode
    -- before the style finished oUF enables the element by itself
    if want and styled then
        frame:EnableElement("Portrait")
        if frame.__unit and want.ForceUpdate then want:ForceUpdate() end
    end
end

-------------------------------------------------------------------------------
-- Geometry + border
-------------------------------------------------------------------------------
local function Geometry(frame, d, cfg)
    local p = d.portrait
    local holder = p.holder
    local l = PR:L(d.kind)
    local _, h = PR:ButtonSize(d.kind, frame)
    local px = GUI:Pixel(frame)
    local bsize = math.max(tonumber(cfg.border and cfg.border.size) or 0, 0)
    holder:ClearAllPoints()
    GUI:SetBorderSize(holder, bsize)
    local size = tonumber(cfg.size) or 0
    if cfg.style == "inside" then
        local ih = math.max(PR.Extra.HealthHeight(d, l, h, px), 1)
        local width = (size > 0) and size or ih
        if cfg.side == "RIGHT" then
            holder:SetPoint("TOPRIGHT", d.health, "TOPRIGHT")
            holder:SetPoint("BOTTOMRIGHT", d.health, "BOTTOMRIGHT")
        else
            holder:SetPoint("TOPLEFT", d.health, "TOPLEFT")
            holder:SetPoint("BOTTOMLEFT", d.health, "BOTTOMLEFT")
        end
        holder:SetWidth(width)
        holder:SetFrameLevel(d.health:GetFrameLevel() + 1)
        holder:SetAlpha(U.Clamp(tonumber(cfg.alpha) or 0.4, 0.05, 1))
        GUI:SetBackdropColor(holder, 0, 0, 0, 0)
    else
        local s = (size > 0) and size or h
        holder:SetSize(s, s)
        local gap = (tonumber(cfg.gap) or 0) * px
        if cfg.side == "RIGHT" then
            holder:SetPoint("LEFT", frame, "RIGHT", gap, 0)
        else
            holder:SetPoint("RIGHT", frame, "LEFT", -gap, 0)
        end
        holder:SetFrameLevel(frame:GetFrameLevel() + 2)
        holder:SetAlpha(1)
        GUI:SetBackdropColor(holder, 0, 0, 0, 0.6)
    end
    local inner = px * bsize
    local widgets = { p.tex }
    if p.model then widgets[2] = p.model end
    for _, w in ipairs(widgets) do
        w:ClearAllPoints()
        w:SetPoint("TOPLEFT", holder, "TOPLEFT", inner, -inner)
        w:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -inner, inner)
    end
end

local function UpdateBorder(frame, d, cfg)
    local p = d.portrait
    if not (p and cfg) then return end
    local b = cfg.border or {}
    local c = b.color or { 0, 0, 0 }
    local r, g, bl = c[1], c[2], c[3]
    if b.classColor then
        if d.preview then
            if d.fake and d.fake.class then r, g, bl = U.ClassColor(d.fake.class) end
        elseif d.classColor then
            r, g, bl = d.classColor[1], d.classColor[2], d.classColor[3]
        end
    end
    GUI:SetBorderColor(p.holder, r, g, bl, 1)
end

-------------------------------------------------------------------------------
-- Hooks
-------------------------------------------------------------------------------
PR:AddHook("build", function(frame)
    local d = PR:FD(frame)
    if not SUPPORTED[d.kind] then return end
    local holder = CreateFrame("Frame", nil, frame)
    holder:SetFrameLevel(frame:GetFrameLevel() + 2)
    GUI:CreateBackdrop(holder)
    GUI:SetBackdropColor(holder, 0, 0, 0, 0.6)
    holder:Hide()
    local tex = holder:CreateTexture(nil, "ARTWORK")
    tex.Override = TextureOverride
    d.portrait = { holder = holder, tex = tex, mode = "none" }
end)

PR:AddHook("layout", function(frame)
    local d = PR:FD(frame)
    local p = d.portrait
    if not p then return end
    local cfg = Cfg(d.kind)
    local mode = cfg and cfg.mode or "none"
    if not VALID_MODE[mode] then mode = "none" end
    if d.preview then
        p.mode = mode
        if p.model then p.model:Hide() end
    else
        Swap(frame, d, mode)
    end
    if mode == "none" then
        p.holder:Hide()
        return
    end
    Geometry(frame, d, cfg)
    UpdateBorder(frame, d, cfg)
    p.holder:Show()
end)

-- class colored border follows the unit
PR:AddHook("unit", function(frame)
    local d = PR:FD(frame)
    if d.portrait and d.portrait.mode ~= "none" then UpdateBorder(frame, d, Cfg(d.kind)) end
end)

-- preview: your own slot shows your face, everybody else a class icon
PR:AddHook("preview", function(frame)
    local d = PR:FD(frame)
    local p, e = d.portrait, d.fake
    if not (p and e) or p.mode == "none" then return end
    local tex = p.tex
    tex:Show()
    if p.mode ~= "class" and e.isPlayer and SetPortraitTexture then
        SetPortraitTexture(tex, "player")
        Crop(tex)
    else
        PaintClass(tex, e.class)
    end
    tex:SetDesaturated(e.offline and true or false)
    UpdateBorder(frame, d, Cfg(d.kind))
end)

-------------------------------------------------------------------------------
-- Shared helpers of the extra groups (pets / party targets / boss)
-------------------------------------------------------------------------------
local X = {}
PR.Extra = X
X.STYLE = "GravityUI_Group"      -- the style Headers.lua registers

-- the group style (also when neither party nor raid frames registered it)
function X.EnsureStyle()
    if PR.styleRegistered then return end
    PR.styleRegistered = true
    GUI.oUF:RegisterStyle(X.STYLE, function(frame, unit) PR:Style(frame, unit) end)
end

function X.IsVertical(dir) return dir == "UP" or dir == "DOWN" end

-- height of the health bar inside a button of height h (same reservations
-- as PR:LayoutHealth: border, power bar + its border, name bar + divider)
function X.HealthHeight(d, l, h, px)
    local inset = px * math.max(tonumber(l.border.size) or 0, 0)
    local p = l.power or {}
    local pH, sepH = 0, 0
    if d.powerShown then
        pH = tonumber(p.height) or 0
        local style = PR.PowerBorderStyle and PR.PowerBorderStyle(p) or (p.separator and "divider" or "none")
        if style ~= "none" then sepH = px * math.max(tonumber(p.borderSize) or 1, 1) end
    end
    local nb = l.nameBar
    local nbH = 0
    if nb and nb.enabled then
        nbH = math.max(tonumber(nb.height) or 18, 4) + (nb.divider and px or 0)
    end
    return h - inset * 2 - pH - sepH - nbH
end

-- offset from one slot to the next
function X.Step(dir, w, h, s)
    if dir == "UP" then return 0, h + s end
    if dir == "RIGHT" then return w + s, 0 end
    if dir == "LEFT" then return -(w + s), 0 end
    return 0, -(h + s)
end

-- corner of the first slot
function X.Corner(dir)
    if dir == "UP" then return "BOTTOMLEFT" end
    if dir == "LEFT" then return "TOPRIGHT" end
    return "TOPLEFT"
end

-- size of n slots in one line
function X.LineSize(n, dir, w, h, s)
    n = math.max(n, 1)
    if X.IsVertical(dir) then return w, n * h + (n - 1) * s end
    return n * w + (n - 1) * s, h
end

function X.Size(kind)
    local l = PR:L(kind)
    return U.Clamp(tonumber(l.width) or 80, 20, 400), U.Clamp(tonumber(l.height) or 30, 10, 200)
end

-- layout table of an extra group: the raid look without the raid-only keys
local RAID_ONLY = { "enabled", "showSolo", "sort", "unitGrowth", "groupGrowth", "groupSpacing", "groupsPerLine",
                    "centered", "mergeGroups", "groups", "groupOrder", "collapseEmpty", "tiersHiddenGroups", "tiers" }
local RAID_ONLY_SET = {}
for _, k in ipairs(RAID_ONLY) do RAID_ONLY_SET[k] = true end

function X.GroupDefaults(width, height)
    local t = PR.LayoutDefaults("raid")
    for _, k in ipairs(RAID_ONLY) do t[k] = nil end
    t.width, t.height = width, height
    for k, ic in pairs(t.icons) do ic.enabled = (k == "raidMarker") end
    for _, cfg in pairs(t.texts) do cfg.enabled = false end
    t.texts.name.enabled = true
    t.power.tank, t.power.healer, t.power.dps = false, false, false
    t.dispel.enabled = false
    t.range.enabled = false
    return t
end

-- sections other files add to the raid defaults (e.g. auras) are copied into
-- the extra groups before every validation, so the load order of those files
-- doesn't matter. Aura rows start lighter than on raid frames (only the
-- "enabled" switches are touched; the schema belongs to the auras file).
X.KINDS = { "pets", "targets", "boss" }
local AURA_ROWS = {
    pets    = { debuffs = true, bigDebuffs = false, private = false, buffs = false },
    targets = { debuffs = false, bigDebuffs = false, private = false, buffs = false },
    boss    = { debuffs = true, bigDebuffs = false, private = false, buffs = true },
}
X.AURA_ROWS = AURA_ROWS           -- later groups add their rows
X.AURA_LAYOUT = {}                -- [kind] = fn(auras): own aura defaults of a later group

-- boss frames: auras outside the left edge, buffs on top, debuffs below
-- (bossDebuffs / bossBuffs "auto" are turned into the row settings by
-- Boss.lua, depending on friendly / all boss units)
function X.BossAuraLayout(a)
    if type(a) ~= "table" then return end
    a.indicators, a.bossDebuffs, a.bossBuffs = "auto", "auto", "auto"
    local d, b = a.debuffs, a.buffs
    if type(d) == "table" then
        d.point, d.growth, d.x, d.y, d.perRow, d.size, d.max = "BOTTOMLEFT", "LEFT", -3, 0, 0, 20, 4
        d.ccFirst = false
    end
    if type(b) == "table" then
        b.point, b.growth, b.x, b.y, b.perRow, b.size, b.max = "TOPLEFT", "LEFT", -3, 0, 0, 16, 4
        b.hideIndicatorSpells = true
    end
    if type(a.bigDebuffs) == "table" then a.bigDebuffs.enabled = false end
    if type(a.private) == "table" then a.private.enabled = false end
end
local function FillDefaults()
    local D = PR.DEFAULTS
    for _, kind in ipairs(X.KINDS) do
        local t = D[kind]
        if type(t) == "table" then
            for k, v in pairs(D.raid) do
                if t[k] == nil and type(v) == "table" and k ~= "portrait" and not RAID_ONLY_SET[k] then
                    t[k] = U.DeepCopy(v)
                    if k == "auras" then
                        for row, on in pairs(AURA_ROWS[kind] or {}) do
                            if type(t.auras[row]) == "table" and t.auras[row].enabled ~= nil then t.auras[row].enabled = on end
                        end
                        t.auras.indicators = "auto"
                        if kind == "boss" then X.BossAuraLayout(t.auras) end
                        if X.AURA_LAYOUT[kind] then X.AURA_LAYOUT[kind](t.auras) end
                    end
                end
            end
        end
    end
end
X.FillDefaults = FillDefaults
local validate = PR.Validate
function PR:Validate(...)
    FillDefaults()
    return validate(self, ...)
end

-- mover + container that carries the visibility driver (template: e.g.
-- SecureFrameTemplate when restricted code anchors to the container)
function X.Container(key, label, name, kind, w, h, pos, template)
    local holder = GUI:CreateMover(key, label, w, h, pos)
    local c = CreateFrame("Frame", name, UIParent, template)
    c:SetAllPoints(holder)
    c:SetFrameStrata(PR:L(kind).strata or "LOW")
    PR:FD(c).kind = kind
    if PR.ExtraEditTabs then GUI:SetMoverSettings(key, PR:ExtraEditTabs(kind)) end
    return c, holder
end

-- role of your own specialization (nil when unknown)
function X.PlayerRole()
    if GUI.isForever then return GUI.Compat.GetRole() end   -- one spec per class: the group role
    local CS = C_SpecializationInfo
    local spec = (CS and CS.GetSpecialization and CS.GetSpecialization()) or (GetSpecialization and GetSpecialization())
    if not spec then return nil end
    if GetSpecializationRole then return Plain(GetSpecializationRole(spec)) end
    if CS and CS.GetSpecializationInfo then return Plain((select(5, CS.GetSpecializationInfo(spec)))) end
end

-------------------------------------------------------------------------------
-- Attaching an extra group (pets / boss) to the party or raid block: the
-- container is anchored beside the area the group buttons occupy (measured
-- from the growth corner of the group container), out of combat only.
-- l.position "free" | "attached", l.attachTo "auto" | "party" | "raid",
-- l.attachSide RIGHT | LEFT | BELOW | ABOVE, l.attachGap pixels
-------------------------------------------------------------------------------
-- area of the raid groups that are on screen right now
local function RaidExtent()
    local l = PR:L("raid")
    local w, h = PR:ButtonSize("raid")
    local n = 0
    if IsInRaid() then
        local members = GetNumGroupMembers()
        if l.mergeGroups then
            n = math.ceil(members / 5)
        else
            local occ = {}
            for i = 1, members do
                local _, _, sub = GetRaidRosterInfo(i)
                sub = Plain(sub)
                if sub then occ[sub] = true end
            end
            for g = 1, 8 do
                if l.groups[g] and (occ[g] or not l.collapseEmpty) then n = n + 1 end
            end
        end
    end
    if n < 1 then n = 4 end
    return PR:RaidFootprint(math.min(n, 8), w, h)
end

-- container, growth corner and occupied size of the group block
local function GroupBlock(which)
    local kind = which
    if kind ~= "party" and kind ~= "raid" then
        kind = (IsInRaid() and not (PR.PartyInRaid and PR:PartyInRaid())) and "raid" or "party"
    end
    local C = PR.containers or {}
    if not (C[kind] and PR:L(kind).enabled) then
        local other = (kind == "raid") and "party" or "raid"
        if C[other] and PR:L(other).enabled then kind = other end
    end
    local c = C[kind]
    if not c then return nil end
    if kind == "party" then
        local l = PR:L("party")
        local w, h = PR:PartyFootprint()
        local corner = (l.growth == "UP" and "BOTTOMLEFT") or (l.growth == "LEFT" and "TOPRIGHT") or "TOPLEFT"
        return c, corner, w, h
    end
    local l = PR:L("raid")
    local _, _, corner = PR.Directions(l.unitGrowth, l.groupGrowth)
    local w, h = RaidExtent()
    return c, corner, w, h
end

-- free: the container covers its mover; attached: beside the group block.
-- which: block for attachTo "auto" (previews: the one being previewed).
-- Returns true when attached.
function X.Anchor(c, holder, l, fw, fh, which)
    local g, corner, w, h
    if l.position == "attached" then
        local to = l.attachTo
        if (to == nil or to == "auto") and which then to = which end
        g, corner, w, h = GroupBlock(to)
    end
    local d = PR:FD(c)
    if not g then
        if d.anchorSig ~= "free" then
            d.anchorSig = "free"
            c:ClearAllPoints()
            c:SetAllPoints(holder)
        end
        return false
    end
    local left = corner:find("RIGHT") and -w or 0
    local top = corner:find("BOTTOM") and h or 0
    local right, bottom = left + w, top - h
    local gap = (tonumber(l.attachGap) or 0) * GUI:Pixel(c)
    local side = l.attachSide
    local p, x, y
    if side == "LEFT" then p, x, y = "TOPRIGHT", left - gap, top
    elseif side == "BELOW" then p, x, y = "TOPLEFT", left, bottom - gap
    elseif side == "ABOVE" then p, x, y = "BOTTOMLEFT", left, top + gap
    else p, x, y = "TOPLEFT", right + gap, top end
    local sig = table.concat({ tostring(g), corner, p, x, y, fw, fh }, "|")
    if d.anchorSig ~= sig then
        d.anchorSig = sig
        c:ClearAllPoints()
        c:SetSize(fw, fh)
        c:SetPoint(p, g, corner, x, y)
    end
    return true
end

function X.SetDriver(frame, macro)
    local d = PR:FD(frame)
    if d.macro == macro then return end
    d.macro = macro
    RegisterStateDriver(frame, "visibility", macro)
end

function X.SetStrata(frame, kind)
    local s = PR:L(kind).strata or "LOW"
    if frame:GetFrameStrata() ~= s then frame:SetFrameStrata(s) end
end

-- single unit button through oUF (out of combat). keepBlizzard: oUF must not
-- disable the Blizzard frame of that unit (target, boss)
function X.Spawn(unit, name, kind, keepBlizzard)
    local oUF = GUI.oUF
    if not (oUF and oUF.Spawn) then return nil end
    X.EnsureStyle()
    oUF:SetActiveStyle(X.STYLE)
    local orig = oUF.DisableBlizzard
    if keepBlizzard then oUF.DisableBlizzard = function() end end
    PR.spawnKind = kind
    local ok, f = pcall(oUF.Spawn, oUF, unit, name)
    PR.spawnKind = nil
    oUF.DisableBlizzard = orig
    if not ok then
        geterrorhandler()(f)
        return nil
    end
    PR:FD(f).kind = kind
    return f
end

-- unit watch on / off (off also hides the button)
function X.Watch(f, on)
    local d = PR:FD(f)
    if on then
        if not d.watched then
            RegisterUnitWatch(f)
            d.watched = true
        end
    else
        if d.watched then
            UnregisterUnitWatch(f)
            d.watched = false
        end
        f:Hide()
    end
end

-- secure header attributes: compare first, one re-layout
local POINT_KEYS = { point = true, xOffset = true, yOffset = true, columnAnchorPoint = true, columnSpacing = true }
function X.SetAttrs(hdr, attrs)
    local changed, pointChanged = false, false
    for k, v in pairs(attrs) do
        if hdr:GetAttribute(k) ~= v then
            changed = true
            if POINT_KEYS[k] then pointChanged = true end
        end
    end
    if not changed then return false end
    local shown = hdr:IsShown()
    if shown then hdr:Hide() end
    if pointChanged then
        for _, c in ipairs(PR.HeaderChildren(hdr)) do c:ClearAllPoints() end
    end
    for k, v in pairs(attrs) do
        if hdr:GetAttribute(k) ~= v then hdr:SetAttribute(k, v) end
    end
    if shown then hdr:Show() end
    return true
end

-------------------------------------------------------------------------------
-- NPC colors (party targets / boss): the shared health coloring
-- (GUI.Colors:UnitHealthRGB) already gives players their class color and
-- NPCs their reaction / tapped color, exactly like the Unit Frames.
-------------------------------------------------------------------------------
function X.ReactionRGB(reaction)
    local c = reaction and GUI.oUF.colors.reaction and GUI.oUF.colors.reaction[reaction]
    if c and c.GetRGB then return c:GetRGB() end
end

-- (preview: fake NPCs get their reaction color in PR:PaintPreview)

-------------------------------------------------------------------------------
-- Preview frames of the extra groups (plain frames, same build + layout
-- code as the real buttons, painted by PR:PaintPreview)
-------------------------------------------------------------------------------
local previewHiders = {}
local combatOwner = {}

-- previews are wanted while any party / raid preview or Edit Mode is shown
function X.PreviewWanted()
    if InCombatLockdown() then return false end
    local s = PR.previewShown or {}
    return (s.party or s.raid or PR.previewEdit) and true or false
end

-- fn hides one group's preview (combat start); registered on first use
function X.OnPreviewHide(fn)
    previewHiders[#previewHiders + 1] = fn
    if #previewHiders == 1 then
        GUI:RegisterEvent("PLAYER_REGEN_DISABLED", combatOwner, function()
            for _, hide in ipairs(previewHiders) do PR:Step(hide) end
        end)
    end
end

-- preview of one extra group: wanted, dimmed. A disabled group previews
-- (dimmed) only when the preview was switched on on its own options tab.
function X.PreviewMode(kind, enabled)
    if not X.PreviewWanted() then return false, false end
    if enabled then return true, false end
    if PR.previewFocus == kind then return true, true end
    return false, false
end

-- the mover of an extra group without its (secure) frames: disabled groups
-- create no frames, their preview still needs a place. Stays disabled until
-- the group's layout pass enables it.
function X.Holder(key, label, w, h, pos)
    local holder = GUI:GetMover(key)
    if holder then return holder end
    holder = GUI:CreateMover(key, label, w, h, pos)
    GUI:SetMoverEnabled(key, false)
    return holder
end

-- block an attached preview sits beside (attachTo "auto"): the previewed one
function X.PreviewBlock()
    if PR.previewEdit then return nil end
    local s = PR.previewShown or {}
    if s.raid and not s.party then return "raid" end
    if s.party and not s.raid then return "party" end
end

-- plain root of a preview, positioned by X.PlaceRoot on every layout
function X.PreviewRoot(holder)
    local root = CreateFrame("Frame", nil, UIParent)
    root:SetSize(1, 1)
    if holder then root:SetAllPoints(holder) end
    root:SetFrameLevel(50)
    root:Hide()
    return root
end

-- the preview sits where the real frames would: in the mover (free) or
-- beside the previewed party / raid block (attached). Independent of the
-- secure container (it may not exist). Returns true when attached.
function X.PlaceRoot(root, holder, l, fw, fh)
    local attached = X.Anchor(root, holder, l, fw, fh, X.PreviewBlock())
    if not attached then
        -- free: the mover of a group without frames was never sized
        local hw, hh = holder:GetSize()
        if math.abs((hw or 0) - fw) > 0.5 or math.abs((hh or 0) - fh) > 0.5 then holder:SetSize(fw, fh) end
    end
    return attached
end

-- caption above a preview: what it is and why it has no mover of its own
-- (attached / disabled); disabled previews are dimmed. Not shown in Edit
-- Mode where the group's own mover overlay names it. anchor: frame the
-- caption sits on (default: the root).
function X.PreviewCaption(root, label, dim, attached, anchor)
    local d = PR:FD(root)
    local fs = d.caption
    if not fs then
        local hold = CreateFrame("Frame", nil, root)
        hold:SetAllPoints(root)
        hold:SetFrameLevel(root:GetFrameLevel() + 45)
        fs = hold:CreateFontString(nil, "OVERLAY")
        d.caption = fs
    end
    root:SetAlpha(dim and 0.45 or 1)
    local text
    if dim then
        text = label .. " |cffff8080(disabled)|r"
    elseif attached then
        text = label .. " |cffaaaaaa(attached)|r"
    elseif not PR.previewEdit then
        text = label
    end
    if not text then
        fs:Hide()
        return
    end
    PR:ApplyFont(fs, { outline = "global" }, 10)
    fs:SetTextColor(1, 1, 1, 0.9)
    fs:SetText(text)
    fs:ClearAllPoints()
    fs:SetPoint("BOTTOMLEFT", anchor or root, "TOPLEFT", 0, 3)
    fs:Show()
end

local function PreviewEnter(f)
    PR:FD(f).hovered = true
    PR:UpdateBorderColors(f)
end
local function PreviewLeave(f)
    PR:FD(f).hovered = false
    PR:UpdateBorderColors(f)
end

function X.PreviewFrame(pool, root, kind, i)
    if pool[i] then return pool[i] end
    local f = CreateFrame("Button", nil, root)
    f:SetSize(80, 30)
    local d = PR:FD(f)
    d.preview, d.kind = true, kind
    PR:BuildButton(f)
    -- the preview painter expects the dispel samples of the group previews
    local dt = d.health:CreateTexture(nil, "ARTWORK", nil, 3)
    dt:SetTexture(GUI.Media.tex.white)
    dt:Hide()
    d.previewDispel = dt
    local db = CreateFrame("Frame", nil, f)
    db:SetAllPoints(f)
    db:SetFrameLevel(f:GetFrameLevel() + 9)
    GUI:CreateBackdrop(db)
    GUI:SetBackdropColor(db, 0, 0, 0, 0)
    db:Hide()
    d.previewDispelBorder = db
    f:SetScript("OnEnter", PreviewEnter)
    f:SetScript("OnLeave", PreviewLeave)
    pool[i] = f
    return f
end

function X.Place(f, point, rel, relPoint, x, y, e)
    local d = PR:FD(f)
    d.fake, d.fakeRole = e, e.role or "NONE"
    f:ClearAllPoints()
    f:SetPoint(point, rel, relPoint, x, y)
    f:Show()
    PR:LayoutButton(f)
end

function X.HidePool(pool, from)
    for i = from or 1, #pool do pool[i]:Hide() end
end

-- fake member entry (fields the preview painter reads)
function X.Fake(i, name, class, hp, o)
    local e = {
        index = 100 + i, name = name, class = class, role = "NONE", hp = hp,
        power = 40 + (i * 17) % 60, powerType = "MANA",
        absorb = 0, healAbsorb = 0, prediction = 0, group = 1,
    }
    for k, v in pairs(o or {}) do e[k] = v end
    return e
end
