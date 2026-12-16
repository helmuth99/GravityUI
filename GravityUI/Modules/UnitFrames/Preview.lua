-------------------------------------------------------------------------------
-- GravityUI - Unit Frames: live preview on the options page
--
-- Sample frames in the options' fixed preview strip (Options.lua, page field
-- "preview"), built by the real code: UF:Style (health, power, texts,
-- absorbs, indicators, portrait, class resource, castbar, stance text, arena
-- icons) and UF:Layout / UF:LayoutCastbar / UF:ShowTestCast on every
-- refresh. The frames are plain Buttons marked guiPreview: no unit, no secure
-- template, no oUF; the few oUF calls of the style code are answered by
-- stubs here (Tag renders sample values, aura containers are plain frames
-- with sample icons). Style / Castbar / StanceText / Arena skip their movers,
-- global names and registries for these frames.
--
-- The open tab decides what is shown (Player, Target, ... Boss / Arena: three
-- stacked frames like the real group). Every visible element has an
-- invisible click area: hover = highlight + tooltip, click = jump to its
-- setting (the options search jump).
-- Size: in-game size (UI scale), scaled down together to fit the strip.
-------------------------------------------------------------------------------
local _, GUI = ...
local UF = GUI:GetModule("UnitFrames")
if not UF then return end

local T = GUI.Theme
local U = GUI.Utils
local W = GUI.Widgets
local math, type, pairs, ipairs, pcall = math, type, pairs, ipairs, pcall

local P = { slots = {}, frames = {} }

UF.OptionsPreview = {
    height = 160,
    build = function(host, api) return P:Build(host, api) end,
    skipTabs = { general = true },   -- General: settings for all of them, no sample
}

-------------------------------------------------------------------------------
-- Sample data
-------------------------------------------------------------------------------
local HEALTH, SHIELD, HEAL_ABSORB, PREDICT, MAXLOSS, POWER = 0.68, 0.36, 0.10, 0.08, 0.05, 0.62
local DEBUFF_SPELLS = { 589, 172, 980, 348, 8921, 1943, 118, 853 }
local BUFF_SPELLS = { 17, 774, 1126, 21562, 6673, 1459, 33763, 139 }
local DURATIONS = { "12", "5", "28", "1m", "3", "17", "9", "44" }
local RAID_ICONS = [[Interface\TargetingFrame\UI-RaidTargetingIcons]]
local LEADER_ICON = [[Interface\GroupFrame\UI-Group-LeaderIcon]]
local CLASS_CIRCLES = [[Interface\TargetingFrame\UI-Classes-Circles]]
local REACTION_INDEX = { hostile = 2, unfriendly = 3, neutral = 4, friendly = 5 }
local CLASSIFICATION_KEY = { elite = "elite", rareelite = "elite", rare = "rare", worldboss = "boss" }
local CLASSIFICATION_TEXT = {
    worldboss = "|cffff4040Boss|r", rareelite = "|cffd0d0ffRare Elite|r",
    elite = "|cffffc733Elite|r", rare = "|cffd0d0ffRare|r",
}
local LEVEL_SUFFIX = { worldboss = "|cffff4040B|r", rareelite = "|cffd0d0ff+R|r", elite = "+", rare = "|cffd0d0ffR|r" }
local CLASS_RES = {
    ROGUE = "COMBO_POINTS", DRUID = "COMBO_POINTS", PALADIN = "HOLY_POWER", MONK = "CHI",
    WARLOCK = "SOUL_SHARDS", MAGE = "ARCANE_CHARGES", EVOKER = "ESSENCE",
}

local function Noop() end

-- protected call; each distinct error is reported once (refreshes run on every change)
local reported = {}
local function Step(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and not reported[tostring(err)] then
        reported[tostring(err)] = true
        geterrorhandler()(err)
    end
    return ok
end

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function PlayerName()
    local ok, n = pcall(UnitName, "player")
    n = ok and Plain(n)
    return type(n) == "string" and n or "Player"
end

local function PlayerClass()
    local ok, _, cls = pcall(UnitClass, "player")
    cls = ok and Plain(cls)
    return type(cls) == "string" and cls or "WARRIOR"
end

local function PlayerLevel()
    local ok, l = pcall(UnitLevel, "player")
    l = ok and Plain(l)
    return (type(l) == "number" and l > 0) and l or 80
end

local function PlayerPowerToken()
    local ok, _, token = pcall(UnitPowerType, "player")
    token = ok and Plain(token)
    return type(token) == "string" and token or "MANA"
end

local function PlayerRole()
    local spec = GetSpecialization and Plain(GetSpecialization())
    local ok, role = false, nil
    if spec and GetSpecializationRole then ok, role = pcall(GetSpecializationRole, spec) end
    role = ok and Plain(role)
    return (role == "TANK" or role == "HEALER") and role or "DAMAGER"
end

local function PetName()
    local ok, n = pcall(UnitName, "pet")
    n = ok and Plain(n)
    return type(n) == "string" and n ~= "" and n or GUI:Tr("Pet")
end

local function SpellTex(id)
    local fn = C_Spell and C_Spell.GetSpellTexture
    local ok, t = false, nil
    if fn then ok, t = pcall(fn, id) end
    if ok and t then return t end
    return 134400
end

local function Abbrev(n)
    if AbbreviateNumbers then
        local ok, s = pcall(AbbreviateNumbers, n)
        if ok and type(s) == "string" then return s end
    end
    if n >= 1e6 then return ("%.2fM"):format(n / 1e6) end
    if n >= 1e3 then return ("%dK"):format(math.floor(n / 1e3 + 0.5)) end
    return tostring(math.floor(n))
end

local function ColorObj(r, g, b)
    return { GetRGB = function() return r, g, b end }
end

local function OUFColor(group, key)
    local o = GUI.oUF
    local c = o and o.colors and o.colors[group] and o.colors[group][key]
    if type(c) == "table" and c.GetRGB then
        local ok, r, g, b = pcall(c.GetRGB, c)
        if ok and type(r) == "number" then return r, g, b end
    end
end

local function ClassRGB(token) return U.ClassColor(token) end

local function ReactionRGB(key)
    local r, g, b = OUFColor("reaction", REACTION_INDEX[key or "hostile"] or 2)
    if r then return r, g, b end
    r, g, b = GUI.Colors:Get("reaction", key or "hostile")
    if r then return r, g, b end
    return 0.8, 0.14, 0.14
end

local function PowerRGB(token)
    local r, g, b = OUFColor("power", token)
    if r then return r, g, b end
    r, g, b = GUI.Colors:Get("power", token)
    if r then return r, g, b end
    local c = PowerBarColor and PowerBarColor[token]
    if type(c) == "table" and c.r then return c.r, c.g, c.b end
    return 0, 0.55, 1
end

local function Hex(r, g, b)
    return ("|cff%02x%02x%02x"):format((r or 1) * 255, (g or 1) * 255, (b or 1) * 255)
end

-------------------------------------------------------------------------------
-- Samples: player-like (own name / class / level) or NPCs
-------------------------------------------------------------------------------
local function PlayerSample()
    return { name = PlayerName(), class = PlayerClass(), player = true, reaction = "friendly",
             level = PlayerLevel(), powerToken = PlayerPowerToken(), leader = true, role = PlayerRole(),
             combat = true, resting = true, status = "AFK", dispel = true, maxhp = 850000 }
end

local function EnemySample(classif)
    return { name = GUI:Tr("Enemy Name"), reaction = "hostile", level = PlayerLevel() + 1, classif = classif,
             powerToken = "MANA", maxhp = 1250000 }
end

local function BossSample(i)
    return { name = GUI:Tr("Boss") .. " " .. i, reaction = "hostile", level = -1, classif = "worldboss",
             powerToken = "MANA", maxhp = 25000000 }
end

local function ArenaSample(i)
    local s = PlayerSample()
    s.name = GUI:Tr("Enemy Name") .. " " .. i
    s.reaction, s.leader, s.role, s.combat, s.resting, s.status, s.dispel = "hostile", nil, nil, nil, nil, nil, nil
    return s
end

local function PetSample()
    return { name = PetName(), reaction = "friendly", level = PlayerLevel(), powerToken = "FOCUS", maxhp = 400000 }
end

-------------------------------------------------------------------------------
-- Sample tags (the real presets of UF.TEXTS, filled with the sample values)
-------------------------------------------------------------------------------
local function HP(s) return math.floor((s.maxhp or 1000000) * HEALTH + 0.5) end

local TAGS = {
    ["gui:name"] = function(s) return s.name end,
    ["gui:namecolor"] = function(s)
        if s.player and s.class then return Hex(ClassRGB(s.class)) end
        return Hex(ReactionRGB(s.reaction))
    end,
    ["gui:hp"] = function(s) return Abbrev(HP(s)) end,
    ["gui:perhp"] = function() return ("%d%%"):format(math.floor(HEALTH * 100 + 0.5)) end,
    ["gui:missinghp"] = function(s) return Abbrev((s.maxhp or 1000000) - HP(s)) end,
    ["gui:maxhp"] = function(s) return Abbrev(s.maxhp or 1000000) end,
    ["gui:power"] = function() return Abbrev(POWER * 100000) end,
    ["gui:perpp"] = function() return ("%d%%"):format(math.floor(POWER * 100 + 0.5)) end,
    ["gui:maxpower"] = function() return Abbrev(100000) end,
    ["gui:status"] = function(s) return s.status end,
    ["gui:classification"] = function(s) return CLASSIFICATION_TEXT[s.classif or ""] end,
    ["gui:powercolor"] = function(s) return Hex(PowerRGB(s.powerToken or "MANA")) end,
    ["gui:level"] = function(s)
        local level = s.level or PlayerLevel()
        if level <= 0 then return "|cffff4040??|r" end
        local suffix = LEVEL_SUFFIX[s.classif or ""] or ""
        if s.player or not GetCreatureDifficultyColor then return level .. suffix end
        local ok, c = pcall(GetCreatureDifficultyColor, level)
        if not (ok and type(c) == "table" and c.r) then return level .. suffix end
        return ("|cff%02x%02x%02x%d|r%s"):format(c.r * 255, c.g * 255, c.b * 255, level, suffix)
    end,
}
TAGS["gui:hpns"], TAGS["gui:perhpns"], TAGS["gui:missinghpns"], TAGS["gui:maxhpns"] =
    TAGS["gui:hp"], TAGS["gui:perhp"], TAGS["gui:missinghp"], TAGS["gui:maxhp"]

local function RenderTag(tag, s)
    if not tag or tag == "" then return "" end
    return (tag:gsub("%[([^%]]+)%]", function(k)
        local fn = TAGS[k]
        local v = fn and s and fn(s)
        return v ~= nil and tostring(v) or ""
    end))
end

local function TagUpdate(fs)
    local f = fs.guiPvFrame
    fs:SetText(RenderTag(fs.guiPvTag, f and f.guiSample))
end

-------------------------------------------------------------------------------
-- oUF stubs on the preview frames
-------------------------------------------------------------------------------
-- aura containers: plain frames (sample icons drawn by DrawAuras). Rows are
-- re-made on every paint (pooled); the debuff type highlight container only
-- when its look changes (UF:LayoutDispel)
local function FakeAuras(frame, opts)
    opts = opts or {}
    local el
    if opts.layoutLimit then
        frame.guiFakeIdx = (frame.guiFakeIdx or 0) + 1
        el = frame.guiFakePool[frame.guiFakeIdx]
        if not el then
            el = CreateFrame("Frame", nil, frame)
            el:SetFrameLevel(frame:GetFrameLevel() + 12)
            el.icons = {}
            frame.guiFakePool[frame.guiFakeIdx] = el
        end
    else
        el = CreateFrame("Frame", nil, frame)
        el.icons = {}
    end
    el.guiOpts, el.guiSlots, el.guiPainted = opts, {}, nil
    el.AddGroup = Noop
    el.AddSlot = function(self, _, o) self.guiSlots[#self.guiSlots + 1] = o end
    el.SetEnabled, el.SetUnit, el.ForceUpdate, el.PostUpdate = Noop, Noop, Noop, nil
    el.GetUnit = function() return nil end
    el:Show()
    return el
end

local function Stub(f)
    f.guiPreview = true
    f.guiFakePool, f.guiFakeIdx = {}, 0
    f.RegisterEvent, f.UnregisterEvent = Noop, Noop
    f.Tag = function(_, fs, tag)
        fs.guiPvTag, fs.guiPvFrame = tag, f
        fs.UpdateTag = TagUpdate
    end
    f.Untag = function(_, fs) fs.guiPvTag = nil end
    f.IsElementEnabled = function() return false end
    f.EnableElement, f.DisableElement, f.UpdateAllElements = Noop, Noop, Noop
    f.CreateAurasElement = FakeAuras
end

-------------------------------------------------------------------------------
-- Sample aura icons (look of the real buttons: Elements.lua StyleAuraButton)
-------------------------------------------------------------------------------
local function PlaceIconText(fs, point)
    point = point or "CENTER"
    local x = point:find("LEFT") and 1 or point:find("RIGHT") and -1 or 0
    local y = point:find("TOP") and -1 or point:find("BOTTOM") and 1 or 0
    fs:ClearAllPoints()
    fs:SetPoint(point, x, y)
    fs:SetJustifyH(point:find("LEFT") and "LEFT" or point:find("RIGHT") and "RIGHT" or "CENTER")
end

local function NewIcon(el)
    local ic = CreateFrame("Frame", nil, el)
    GUI:CreateBackdrop(ic)
    GUI:SetBackdropColor(ic, 0, 0, 0, 1)
    GUI:SetBorderColor(ic, 0, 0, 0, 1)
    ic.tex = ic:CreateTexture(nil, "ARTWORK")
    ic.tex:SetAllPoints()
    ic.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    ic.cd = CreateFrame("Cooldown", nil, ic, "CooldownFrameTemplate")
    ic.cd:SetAllPoints(ic.tex)
    if ic.cd.SetDrawEdge then ic.cd:SetDrawEdge(false) end
    local layer = CreateFrame("Frame", nil, ic)
    layer:SetAllPoints(ic)
    layer:SetFrameLevel(ic.cd:GetFrameLevel() + 2)
    ic.count = layer:CreateFontString(nil, "OVERLAY")
    ic.time = layer:CreateFontString(nil, "OVERLAY")
    return ic
end

local function DrawAuras(el, cfg, spells)
    if not (el and cfg) then return end
    local o = el.guiOpts or {}
    local size, sp = cfg.size or 20, cfg.spacing or 0
    local count = math.min(cfg.max or 1, 8)
    local limit = o.layoutLimit or count * (size + sp)
    local per = math.max(1, math.floor((limit + sp) / (size + sp) + 0.001))
    local anchor = o.initialAnchor or "BOTTOMLEFT"
    local dx = (o.growthX == "LEFT") and -1 or 1
    local dy = (o.growthY == "UP") and 1 or -1
    local now = GetTime()
    for i = 1, math.max(count, #el.icons) do
        local ic = el.icons[i]
        if i > count then
            if ic then ic:Hide() end
        else
            if not ic then
                ic = NewIcon(el)
                el.icons[i] = ic
            end
            local col, row = (i - 1) % per, math.floor((i - 1) / per)
            ic:SetSize(size, size)
            ic:ClearAllPoints()
            ic:SetPoint(anchor, el, anchor, col * (size + sp) * dx, row * (size + sp) * dy)
            ic.tex:SetTexture(SpellTex(spells[(i - 1) % #spells + 1]))
            if ic.cd.SetHideCountdownNumbers then ic.cd:SetHideCountdownNumbers(cfg.duration and true or false) end
            ic.cd:SetCooldown(now - (i * 3) % 15, 20)
            T:ApplyTextFont(ic.count, cfg, cfg.stackSize, "OUTLINE")
            PlaceIconText(ic.count, cfg.stackPoint or "BOTTOMRIGHT")
            ic.count:SetText((i % 3 == 2) and tostring(i) or "")
            T:ApplyTextFont(ic.time, cfg, cfg.durationSize, "OUTLINE")
            PlaceIconText(ic.time, cfg.durationPoint or "TOPLEFT")
            ic.time:SetText(cfg.duration and DURATIONS[(i - 1) % #DURATIONS + 1] or "")
            ic:Show()
        end
    end
end

-------------------------------------------------------------------------------
-- Paint one sample frame with the current settings
-------------------------------------------------------------------------------
local function BorderColor(f, unit, s)
    local udb = UF:UnitDB(unit)
    local bdb = udb.border
    local r, g, b = UF:ResolveColor(bdb.color, bdb.customColor, s.player and "player" or nil, "border")
    if bdb.classification and s.classif then
        local key = CLASSIFICATION_KEY[s.classif]
        local c = key and UF.db.classificationColors[key]
        if c then r, g, b = c[1], c[2], c[3] end
    end
    f.guiBorderColor = { r, g, b }
    GUI:SetBorderColor(f, r, g, b, 1)
    if f.PowerSep then f.PowerSep:SetVertexColor(r, g, b, 1) end
end

local function PlaceCastHolder(f, unit, udb)
    local cb = f.guiCastbar
    if not cb or (UF.GROUP_OF and UF.GROUP_OF[unit]) then return end
    local cdb = udb.castbar
    local h = cb.guiHolder
    local pos = GUI:GetMoverPosition("Castbar_" .. unit)
    local attached = pos and pos.rel == "mover:UF_" .. unit
    h:ClearAllPoints()
    if attached then
        h:SetSize(pos.matchWidth and udb.width or cdb.width, cdb.height)
        h:SetPoint(pos.point or "TOP", f, pos.relPoint or "BOTTOM", tonumber(pos.x) or 0, tonumber(pos.y) or -4)
    else
        -- own Edit Mode position: shown below the frame (and what hangs below it)
        local below = 6
        local cp = udb.classPower
        if f.GUIClassPowerContainer and cp and cp.enabled and cp.position == "BOTTOM" then
            below = below + (cp.height or 0) + (cp.offset or 0)
        end
        for _, a in ipairs({ udb.debuffs, udb.buffs }) do
            if a and a.enabled and a.anchor == "BOTTOM" then below = math.max(below, (a.size or 0) + 10 + (a.y or 0) * -1) end
        end
        h:SetSize(cdb.width, cdb.height)
        h:SetPoint("TOP", f, "BOTTOM", 0, -below)
    end
end

local function Paint(f, unit, s)
    local udb = UF:UnitDB(unit)
    f.guiSample = s
    -- aura rows: fresh sample containers (structure follows the settings)
    if f.GUIDebuffs then f.GUIDebuffs:Hide() end
    if f.GUIBuffs then f.GUIBuffs:Hide() end
    f.GUIDebuffs, f.GUIBuffs = nil, nil
    f.guiFakeIdx = 0
    UF:CreateAuras(f, unit)

    -- the real layout: size, border, power, texts, absorbs, indicators,
    -- portrait, class resource, auras, dispel highlight, arena icons
    UF:Layout(f, unit)
    local cb = f.guiCastbar
    if cb then
        UF:LayoutCastbar(cb, unit, f)
        PlaceCastHolder(f, unit, udb)
    end

    -- health + absorbs (sample amounts)
    local health = f.Health
    local hp = HEALTH
    health:SetMinMaxValues(0, 1)
    health:SetValue(hp)
    local r, g, b
    if s.player and s.class then r, g, b = ClassRGB(s.class) else r, g, b = ReactionRGB(s.reaction) end
    if health.PostUpdateColor then health.PostUpdateColor(health, nil, ColorObj(r, g, b)) end
    for _, e in ipairs({ { f.GUIAbsorb, math.min(SHIELD, 1 - hp) }, { f.GUIHealAbsorb, math.min(HEAL_ABSORB, hp) },
                         { f.GUIPrediction, PREDICT }, { f.GUIMaxLoss, MAXLOSS } }) do
        if e[1] then
            e[1]:SetMinMaxValues(0, 1)
            e[1]:SetValue(e[2])
        end
    end
    if f.GUIHealAbsorb then f.GUIHealAbsorb:SetFrameLevel(health:GetFrameLevel() + 2) end
    if f.GUIOverAbsorb then f.GUIOverAbsorb:SetAlpha((SHIELD > 1 - hp) and 1 or 0) end
    local st = f.GUIStrips
    if st then
        for key, v in pairs({ shieldBar = SHIELD, healAbsorbBar = HEAL_ABSORB }) do
            if st[key] then
                st[key]:SetMinMaxValues(0, 1)
                st[key]:SetValue(v)
            end
        end
    end
    BorderColor(f, unit, s)

    -- power
    local power = f.GUIPower
    if power and power:IsShown() then
        power:SetMinMaxValues(0, 1)
        power:SetValue(POWER)
        local pr, pg, pb = PowerRGB(s.powerToken or "MANA")
        power:SetStatusBarColor(pr, pg, pb)
        if power.PostUpdateColor then power.PostUpdateColor(power, nil, ColorObj(pr, pg, pb)) end
    end

    -- indicators (the layout placed them; shown like oUF would for the sample)
    if f.GUIRaid then
        if udb.raidMarker.enabled then
            f.GUIRaid:SetTexture(RAID_ICONS)
            f.GUIRaid:SetTexCoord(0.75, 1, 0.25, 0.5)   -- skull
            f.GUIRaid:Show()
        else
            f.GUIRaid:Hide()
        end
    end
    if f.GUILeader then
        if udb.leader.enabled and s.leader then
            if not f.GUILeader:GetTexture() then f.GUILeader:SetTexture(LEADER_ICON) end
            f.GUILeader:Show()
        else
            f.GUILeader:Hide()
        end
    end
    if f.GUIRole then
        local rc = udb.role
        f.GUIRole:Hide()
        if rc and rc.enabled and s.role and f.GUIRole.PostUpdate then f.GUIRole.PostUpdate(f.GUIRole, s.role) end
    end
    if f.GUICombat then f.GUICombat:SetShown((udb.combat and udb.combat.enabled and s.combat) and true or false) end
    if f.GUIRestingText then
        f.GUIRestingText:Hide()
        f.GUIRestingTex:Hide()
        if udb.resting.enabled and s.resting and f.GUIResting then f.GUIResting:Show() end
    end

    -- portrait (your character as the sample)
    local p = f.Portrait
    if p and f.GUIPortraitHolder then
        local mode = f.GUIPortraitMode
        if mode == "3d" then
            pcall(p.SetUnit, p, "player")
            if p.SetPortraitZoom then pcall(p.SetPortraitZoom, p, 1) end
        elseif mode == "class" then
            local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[s.class or PlayerClass()]
            p:SetTexture(CLASS_CIRCLES)
            if coords then p:SetTexCoord(coords[1], coords[2], coords[3], coords[4]) end
        elseif SetPortraitTexture then
            pcall(SetPortraitTexture, p, "player")
            p:SetTexCoord(0.12, 0.88, 0.12, 0.88)
        end
        f.GUIPortraitHolder:Show()
    end

    -- class resource: 3 filled
    local bars = f.GUIClassPower
    if bars and f.GUIClassPowerContainer and f.GUIClassPowerContainer:IsShown() then
        local n = bars.guiMax or 5
        local cp = udb.classPower
        local cr, cg, cbl
        if cp.colorMode == "power" then
            local key = CLASS_RES[PlayerClass()] or "COMBO_POINTS"
            cr, cg, cbl = GUI.Colors:Get("resource", key)
            if not cr then cr, cg, cbl = 1, 0.8, 0.2 end
        end
        for i = 1, #bars do
            local bar = bars[i]
            bar:SetMinMaxValues(0, 1)
            bar:SetValue(i <= 3 and 1 or 0)
            if cr then bar:SetStatusBarColor(cr, cg, cbl) end
            bar:SetShown(i <= n)
        end
    end

    -- auras (sample icons) + debuff type highlight (the real visual, one type)
    DrawAuras(f.GUIDebuffs, udb.debuffs, DEBUFF_SPELLS)
    DrawAuras(f.GUIBuffs, udb.buffs, BUFF_SPELLS)
    local de = f.GUIDispel
    if de then
        if s.dispel then
            if not de.guiPainted and de.guiSlots and de.guiSlots[1] and de.guiSlots[1].initializeFrame then
                local btn = CreateFrame("Frame", nil, de)
                pcall(de.guiSlots[1].initializeFrame, btn)
                de.guiPainted = true
            end
            de:Show()
        else
            de:Hide()
        end
    end

    -- castbar: the test cast of Edit Mode
    if cb then
        UF:ShowTestCast(cb, unit)
        local z = cb.guiSafeZone
        if z then
            local cdb = udb.castbar
            if cb:IsShown() and cdb.latency ~= false then
                local rev = cdb.reverse and true or false
                z:ClearAllPoints()
                z:SetPoint(rev and "TOPLEFT" or "TOPRIGHT")
                z:SetPoint(rev and "BOTTOMLEFT" or "BOTTOMRIGHT")
                z:SetWidth(math.max(2, (cdb.width or 100) * 0.12))
                z:Show()
            else
                z:Hide()
            end
        end
    end
    f:SetAlpha(1)
end

-------------------------------------------------------------------------------
-- Samples per tab
-------------------------------------------------------------------------------
local function Slot(id, key, units, samples, label)
    return { id = id, key = key, units = units, samples = samples, label = label }
end

local function Variants(ctx)
    local tab = ctx.tab
    local list = {}
    local function Add(s) list[#list + 1] = s end
    if tab == "player" or tab == "general" or tab == nil then
        Add(Slot("player", "player", { "player" }, { PlayerSample() }, "Player"))
        if tab ~= "player" then
            Add(Slot("target", "target", { "target" }, { EnemySample("elite") }, "Target"))
        end
    elseif tab == "target" then
        Add(Slot("target", "target", { "target" }, { EnemySample("elite") }, "Target"))
    elseif tab == "targettarget" then
        Add(Slot("targettarget", "targettarget", { "targettarget" }, { PlayerSample() }, "Target of Target"))
    elseif tab == "focus" then
        Add(Slot("focus", "focus", { "focus" }, { EnemySample() }, "Focus"))
    elseif tab == "focustarget" then
        Add(Slot("focustarget", "focustarget", { "focustarget" }, { PlayerSample() }, "Focus Target"))
    elseif tab == "pet" then
        Add(Slot("pet", "pet", { "pet" }, { PetSample() }, "Pet"))
    elseif tab == "boss" then
        Add(Slot("boss", "boss", { "boss1", "boss2", "boss3" }, { BossSample(1), BossSample(2), BossSample(3) }, "Boss"))
    elseif tab == "arena" and UF.ARENA_SUPPORTED then
        Add(Slot("arena", "arena", { "arena1", "arena2", "arena3" }, { ArenaSample(1), ArenaSample(2), ArenaSample(3) }, "Arena"))
    end
    return list
end

-------------------------------------------------------------------------------
-- Measuring (container units, relative to the container's center)
-------------------------------------------------------------------------------
local function Visible(r, top)
    while r and r ~= top do
        if not r:IsShown() then return false end
        r = r:GetParent()
    end
    return r == top
end

local function Extend(b, r, top)
    if not (r and Visible(r, top)) then return end
    local l, rr, t, bt = r:GetLeft(), r:GetRight(), r:GetTop(), r:GetBottom()
    if not (l and rr and t and bt) then return end
    if l < b[1] then b[1] = l end
    if rr > b[2] then b[2] = rr end
    if t > b[3] then b[3] = t end
    if bt < b[4] then b[4] = bt end
end

local function FrameRegions(f)
    local list = { f, f.GUIPortraitHolder, f.GUIClassPowerContainer, f.GUIDebuffs, f.GUIBuffs,
                   f.GUIRaid, f.GUILeader, f.GUIRole, f.GUICombat, f.GUIResting }
    local cb = f.guiCastbar
    if cb then list[#list + 1] = cb.guiHolder; list[#list + 1] = cb.IconFrame end
    if f.GUIStance then list[#list + 1] = f.GUIStance.text end
    if f.GUIStrips then list[#list + 1] = f.GUIStrips.shieldBar; list[#list + 1] = f.GUIStrips.healAbsorbBar end
    if f.GUIArena then list[#list + 1] = f.GUIArena.spec; list[#list + 1] = f.GUIArena.trinket end
    return list
end

local function Measure(slot)
    local c = slot.container
    local b = { math.huge, -math.huge, -math.huge, math.huge }
    for _, f in ipairs(slot.frames) do
        for _, r in pairs(FrameRegions(f)) do
            if r then Extend(b, r, c) end
        end
    end
    local cx, cy = c:GetCenter()
    local w, h = b[2] - b[1], b[3] - b[4]
    if not (cx and cy) or w <= 1 or h <= 1 then
        local cw, ch = c:GetSize()
        return math.max(cw or 1, 1), math.max(ch or 1, 1), 0, 0
    end
    return w, h, (b[1] + b[2]) / 2 - cx, (b[3] + b[4]) / 2 - cy
end

-------------------------------------------------------------------------------
-- Jump targets (options page "unitframes"; English titles, see Options.lua)
-------------------------------------------------------------------------------
local function Tgt(tab, sub, section, label, fallback)
    return { page = "unitframes", tab = tab, sub = sub, section = section, label = label, fallback = fallback }
end

local TEXT_SECTION = { left = "Left Text", right = "Right Text", center = "Center Text" }
local TEXT_LABEL = { left = "Left text", right = "Right text", center = "Center text" }

local function BarTarget(key, unit, s, ctx)
    local frame = Tgt(key, "frame", "Frame")
    if ctx.tab == "general" then return Tgt("general", nil, "Health Colors", nil, frame) end
    local d = UF:UnitDB(unit).dispel
    if ctx.sub == "auras" and s.dispel and d and d.mode ~= "off" then return Tgt(key, "auras", "Dispel Highlight") end
    return frame
end

-------------------------------------------------------------------------------
-- Click areas
-------------------------------------------------------------------------------
local function SpotPaint(b, hot)
    local r, g, bl = T:Accent()
    GUI:SetBackdropColor(b, r, g, bl, hot and 0.2 or 0)
    GUI:SetBorderColor(b, r, g, bl, hot and 0.95 or 0)
end

local function NewSpot(f)
    local b = CreateFrame("Button", nil, f)
    GUI:CreateBackdrop(b)
    SpotPaint(b, false)
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnEnter", function(self)
        SpotPaint(self, true)
        -- the health bar shows the frame's own mouseover effect too
        local hf = self.guiHover
        if hf and hf:GetScript("OnEnter") then pcall(hf:GetScript("OnEnter"), hf) end
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(GUI:Tr(self.guiLabel or ""), 1, 1, 1)
        local path = P.api and P.api.Path and P.api.Path(self.guiTarget, " > ") or ""
        if path ~= "" then GameTooltip:AddLine(path, T:Accent()) end
        GameTooltip:AddLine(GUI:Tr("Click: go to this setting"), 0.6, 0.62, 0.66)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        SpotPaint(self, false)
        local hf = self.guiHover
        if hf and hf:GetScript("OnLeave") then pcall(hf:GetScript("OnLeave"), hf) end
        GameTooltip_Hide()
    end)
    b:SetScript("OnClick", function(self)
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
        GameTooltip_Hide()
        SpotPaint(self, false)
        local target = self.guiTarget
        if target and P.api and P.api.Jump then P.api.Jump(target) end
    end)
    return b
end

local function Spot(f, level, label, target, anchor, hover)
    if not anchor or not target then return end
    f.guiPvN = (f.guiPvN or 0) + 1
    f.guiPvSpots = f.guiPvSpots or {}
    local b = f.guiPvSpots[f.guiPvN]
    if not b then
        b = NewSpot(f)
        f.guiPvSpots[f.guiPvN] = b
    end
    b:ClearAllPoints()
    if type(anchor) == "function" then anchor(b) else b:SetAllPoints(anchor) end
    b:SetFrameLevel(f:GetFrameLevel() + 40 + level)
    b.guiLabel, b.guiTarget, b.guiHover = label, target, hover
    SpotPaint(b, false)
    b:Show()
end

-- the drawn text only (text boxes are wider than the text)
local function TextAnchor(fs)
    if not (fs and fs:IsVisible()) then return nil end
    local txt = fs:GetText()
    if not txt or txt == "" then return nil end
    local w = fs:GetStringWidth() or 0
    local box = fs:GetWidth()
    if box and box > 0 and w > box then w = box end
    if w < 3 then return nil end
    local h = fs:GetStringHeight() or 10
    if h < 6 then h = 10 end
    local j = fs:GetJustifyH()
    return function(b)
        b:SetSize(w + 4, h + 2)
        if j == "LEFT" then
            b:SetPoint("LEFT", fs, "LEFT", -2, 0)
        elseif j == "RIGHT" then
            b:SetPoint("RIGHT", fs, "RIGHT", 2, 0)
        else
            b:SetPoint("CENTER", fs, "CENTER", 0, 0)
        end
    end
end

local function Shown(r) return r and r:IsVisible() and r or nil end

local function Spots(f, unit, key, s, ctx)
    f.guiPvN = 0
    local udb = UF:UnitDB(unit)
    local ab = UF:Absorbs()
    local health = f.Health
    local frameTgt = Tgt(key, "frame", "Frame")

    -- border ring around the frame (lowest), health bar, absorbs
    Spot(f, -2, "Border", Tgt(key, "frame", "Border"), function(b)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", -3, 3)
        b:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 3, -3)
    end)
    Spot(f, 1, "Health bar", BarTarget(key, unit, s, ctx), health, f)
    local fill = health:GetStatusBarTexture()
    if ab.shield.enabled and fill then
        local rev = udb.healthReverse
        Spot(f, 2, "Absorb shield", Tgt("general", nil, "Absorb Shields", nil, frameTgt), function(b)
            if rev then
                b:SetPoint("TOPLEFT", health, "TOPLEFT")
                b:SetPoint("BOTTOMRIGHT", fill, "BOTTOMLEFT")
            else
                b:SetPoint("TOPLEFT", fill, "TOPRIGHT")
                b:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT")
            end
        end)
    end
    if ab.healAbsorb.enabled and f.GUIHealAbsorb and f.GUIHealAbsorb:IsShown() then
        Spot(f, 3, "Heal absorb", Tgt("general", nil, "Heal Absorbs", nil, frameTgt), f.GUIHealAbsorb:GetStatusBarTexture())
    end
    Spot(f, 2, "Power bar", Tgt(key, "frame", "Power Bar"), Shown(f.GUIPower))

    -- texts
    for slot, fs in pairs(f.GUITexts or {}) do
        Spot(f, 4, TEXT_LABEL[slot], Tgt(key, "texts", TEXT_SECTION[slot]), TextAnchor(fs))
    end
    Spot(f, 4, "Power text", Tgt(key, "texts", "Power Bar Text"), TextAnchor(f.PowerText))

    -- icons
    Spot(f, 3, "Portrait", Tgt(key, "icons", "Portrait"), Shown(f.GUIPortraitHolder))
    Spot(f, 5, "Raid marker", Tgt(key, "icons", "Raid Marker"), Shown(f.GUIRaid))
    Spot(f, 5, "Leader icon", Tgt(key, "icons", "Leader Icon"), Shown(f.GUILeader))
    Spot(f, 5, "Role icon", Tgt(key, "icons", "Role Icon"), Shown(f.GUIRole))
    Spot(f, 5, "Combat icon", Tgt(key, "icons", "Combat Indicator"), Shown(f.GUICombat))
    Spot(f, 5, "Resting icon", Tgt(key, "icons", "Resting Indicator"), Shown(f.GUIResting))
    Spot(f, 4, "Class resource", Tgt("player", "icons", "Class Resource"), Shown(f.GUIClassPowerContainer))
    if f.GUIStance then
        Spot(f, 5, "Stance text", Tgt("player", "stance", "Stance Text"), TextAnchor(f.GUIStance.text))
    end
    if f.GUIArena then
        Spot(f, 4, "Specialization icon", Tgt(key, "icons", "Specialization Icon"), Shown(f.GUIArena.spec))
        Spot(f, 4, "PvP trinket", Tgt(key, "icons", "PvP Trinket"), Shown(f.GUIArena.trinket))
    end

    -- castbar
    local cb = f.guiCastbar
    if cb and cb:IsVisible() then
        Spot(f, 1, "Castbar", Tgt(key, "castbar", "Castbar"), cb)
        Spot(f, 3, "Spell icon", Tgt(key, "castbar", "Castbar", "Spell icon"), Shown(cb.IconFrame))
        Spot(f, 4, "Spell name", Tgt(key, "castbar", "Castbar Texts", "Spell name"), TextAnchor(cb.Text))
        Spot(f, 4, "Cast time", Tgt(key, "castbar", "Castbar Texts", "Cast time"), TextAnchor(cb.TimeText))
        Spot(f, 3, "Latency", Tgt(key, "castbar", "Castbar Colors", "Show latency"), Shown(cb.guiSafeZone))
        local tick = cb.guiTicks and cb.guiTicks[1]
        if tick and tick:IsVisible() then
            Spot(f, 5, "Channel ticks", Tgt(key, "castbar", "Castbar Colors", "Channel ticks"), function(b)
                b:SetPoint("TOPLEFT", tick, "TOPLEFT", -3, 0)
                b:SetPoint("BOTTOMRIGHT", tick, "BOTTOMRIGHT", 3, 0)
            end)
        end
    end

    -- auras
    Spot(f, 4, "Debuffs", Tgt(key, "auras", "Debuffs"), Shown(f.GUIDebuffs))
    Spot(f, 4, "Buffs", Tgt(key, "auras", "Buffs"), Shown(f.GUIBuffs))

    for i = f.guiPvN + 1, #(f.guiPvSpots or {}) do f.guiPvSpots[i]:Hide() end
end

-------------------------------------------------------------------------------
-- Frames / slots
-------------------------------------------------------------------------------
local function FrameFor(self, unit, container)
    local f = self.frames[unit]
    if f then return f end
    f = CreateFrame("Button", nil, container)
    f:SetFrameLevel(container:GetFrameLevel() + 2)
    Stub(f)
    if not Step(UF.Style, UF, f, unit) then f.guiBroken = true end
    self.frames[unit] = f
    return f
end

local function SlotRecord(self, id)
    local rec = self.slots[id]
    if rec then return rec end
    local c = CreateFrame("Frame", nil, self.host)
    c:SetFrameLevel(self.host:GetFrameLevel() + 2)
    c:SetSize(10, 10)
    local label = W:Text(self.host, 10, "textDim")
    label:SetJustifyH("CENTER")
    rec = { container = c, label = label, frames = {} }
    self.slots[id] = rec
    return rec
end

-- frames inside a slot: one centered, or a boss / arena stack like the real group
local function ArrangeSlot(rec, slot)
    local c = rec.container
    local udb = UF:UnitDB(slot.units[1])
    if #slot.units == 1 then
        c:SetSize(udb.width, udb.height)
        local f = rec.frames[1]
        f:ClearAllPoints()
        f:SetPoint("CENTER", c, "CENTER", 0, 0)
        return
    end
    local extra = UF:GroupCastExtra(slot.key)
    local sp = tonumber(udb.spacing) or 0
    local step = udb.height + extra + sp
    local n = #slot.units
    c:SetSize(udb.width, math.max(1, step * n - sp))
    local up = udb.growth == "UP"
    for i, f in ipairs(rec.frames) do
        f:ClearAllPoints()
        if up then
            f:SetPoint("BOTTOM", c, "BOTTOM", 0, extra + (i - 1) * step)
        else
            f:SetPoint("TOP", c, "TOP", 0, -(i - 1) * step)
        end
    end
end

local PAD_X, PAD_TOP, PAD_BOTTOM, LABEL_H = 10, 4, 3, 13

function P:Refresh(ctx)
    local host = self.host
    if not (host and UF.db and UF.db.units) then return end
    ctx = ctx or self.ctx or {}
    self.ctx = ctx
    local list = Variants(ctx)
    local used = {}
    for _, slot in ipairs(list) do
        local rec = SlotRecord(self, slot.id)
        used[slot.id] = true
        rec.slot = slot
        wipe(rec.frames)
        for i, unit in ipairs(slot.units) do
            local f = FrameFor(self, unit, rec.container)
            rec.frames[i] = f
            f:Show()
        end
    end
    for id, rec in pairs(self.slots) do
        if not used[id] then
            rec.container:Hide()
            rec.label:Hide()
        end
    end
    local n = #list
    if n == 0 then return end

    local W0, H0 = host:GetWidth() or 0, host:GetHeight() or 0
    if W0 < 100 then W0 = 760 end
    if H0 < 40 then H0 = 136 end
    local slotW = (W0 - 2 * PAD_X) / n
    local rowH = H0 - PAD_TOP - PAD_BOTTOM

    local hostScale = host:GetEffectiveScale() or 1
    local base = (UIParent:GetEffectiveScale() or 1) / (hostScale > 0 and hostScale or 1)
    base = math.max(0.05, base)
    local function PaintSlot(rec)
        for i, f in ipairs(rec.frames) do
            Step(Paint, f, rec.slot.units[i], rec.slot.samples[i])
        end
        ArrangeSlot(rec, rec.slot)
    end

    local fit = 1
    for _, slot in ipairs(list) do
        local rec = self.slots[slot.id]
        local c = rec.container
        c:SetScale(base)
        c:ClearAllPoints()
        c:SetPoint("CENTER", host, "CENTER", 0, 0)
        c:Show()
        PaintSlot(rec)
        rec.bw, rec.bh, rec.cx, rec.cy = Measure(rec)
        fit = math.min(fit, (slotW - 8) / (rec.bw * base), (rowH - LABEL_H - 2) / (rec.bh * base))
    end
    fit = math.max(0.15, math.min(1, fit))

    for i, slot in ipairs(list) do
        local rec = self.slots[slot.id]
        local c = rec.container
        local k = base * fit
        if fit < 0.98 then
            c:SetScale(k)
            PaintSlot(rec)    -- pixel borders for the final scale
        end
        local sx = PAD_X + (i - 0.5) * slotW
        local sy = -(PAD_TOP + (rowH - LABEL_H) / 2)
        c:ClearAllPoints()
        c:SetPoint("CENTER", host, "TOPLEFT", sx / k - rec.cx, sy / k - rec.cy)
        local lb = rec.label
        lb:ClearAllPoints()
        lb:SetPoint("TOP", host, "TOPLEFT", sx, sy - rec.bh * k / 2 - 1)
        lb:SetWidth(math.max(20, slotW - 4))
        lb:SetText(GUI:Tr(slot.label))
        lb:Show()
        for j, f in ipairs(rec.frames) do
            Step(Spots, f, slot.units[j], slot.key, slot.samples[j], ctx)
        end
    end
end

function P:Build(host, api)
    self.host, self.api = host, api or {}
    return self
end
