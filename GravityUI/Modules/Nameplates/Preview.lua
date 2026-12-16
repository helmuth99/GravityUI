-------------------------------------------------------------------------------
-- GravityUI - Nameplates: live preview on the options page
--
-- Sample plates in the options' fixed preview strip (Options.lua, page field
-- "preview"), drawn by the real building blocks: NP:NewBaseKit /
-- AttachBaseKit, BuildDecor, BuildPower, BuildCastbar and NP:LayoutPlate
-- (base, texts, icons, power, castbar, aura row placement), NP:UpdateHighlight,
-- the test mode's aura samples (NP.Test.DrawSamples) and the class resource
-- pips (NP.LayoutClassPowerSet). Only the content is sample data: names,
-- 70 % health with an absorb shield and a heal absorb, a cast, auras.
--
-- Plain frames, no unit, no secure templates, nothing registered with oUF or
-- the plate registry (NP.plates): settings refreshes of the real plates never
-- touch these, and these never touch real ones. The options page decides
-- when to refresh (settings / profile / theme / color changes, tab switches).
--
-- Which samples show depends on the open tab (enemy, friendly, castbar
-- states, highlight states, health colors, threat colors, ...). Every visible
-- element has an invisible click area: hover = highlight + tooltip, click =
-- jump to its setting (the options search jump).
-- Size: in-game size (UI scale x plate scale x target / cast scale), scaled
-- down to fit the strip.
-------------------------------------------------------------------------------
local _, GUI = ...
local NP = GUI:GetModule("Nameplates")
if not NP then return end

local T = GUI.Theme
local W = GUI.Widgets
local U = GUI.Utils
local math, type, pairs, ipairs, pcall = math, type, pairs, ipairs, pcall

local P = { plates = {} }

NP.OptionsPreview = {
    height = 132,
    build = function(host, api) return P:Build(host, api) end,
    skipTabs = { general = true },   -- General: settings for all of them, no sample
}

-------------------------------------------------------------------------------
-- Client features (WoW Forever / Retail)
-------------------------------------------------------------------------------
local HAS_IMPORTANT = C_Spell and C_Spell.IsSpellImportant and true or false        -- important-cast flag
local HAS_KICK = C_Spell and C_Spell.GetSpellCooldownDuration and true or false     -- interrupt marker / tint
local HAS_EXECUTE = C_CurveUtil and C_CurveUtil.CreateColorCurve and true or false  -- execute range tint
local HAS_AURAS = AuraContainerSortMethod ~= nil                                    -- aura containers

-------------------------------------------------------------------------------
-- Sample data
-------------------------------------------------------------------------------
local HEALTH, SHIELD, HEAL_ABSORB = 0.70, 0.40, 0.10
local MAX_HP = 1250000
local CAST_LEN, KICK_AT = 2.6, 0.82
local SPELL = { cast = 686, lock = 118, important = 5143 }
local SPELL_FALLBACK = { [686] = "Shadow Bolt", [118] = "Polymorph", [5143] = "Arcane Missiles" }
local SAMPLE_CLASS = { enemyPlayer = "MAGE", friendlyPlayer = "PALADIN" }
local TYPE_NAME = {
    enemyNPC = "Enemy NPC", enemyPlayer = "Enemy player", friendlyNPC = "Friendly NPC",
    friendlyPlayer = "Friendly player", personal = "Personal resource",
}
local ENEMY = { enemyNPC = true, enemyPlayer = true }
local NPC = { enemyNPC = true, friendlyNPC = true }
local PLAYER_TYPE = { enemyPlayer = true, friendlyPlayer = true }
local LEVEL_BOSS = "|cffff4040??|r"
local DEBUFF_TYPE_COLORS = { { 0.2, 0.6, 1 }, { 0.6, 0, 1 }, { 0.6, 0.4, 0 }, { 0, 0.6, 0 } }
local STEAL_COLOR = { 0.45, 0.8, 1 }

local function Noop() end

local function Plain(v)
    if NP.issecretvalue(v) then return nil end
    return v
end

local function SpellName(id)
    local fn = C_Spell and C_Spell.GetSpellName
    local ok, n = false, nil
    if fn then ok, n = pcall(fn, id) end
    if ok and type(n) == "string" and n ~= "" then return n end
    return SPELL_FALLBACK[id] or "Unknown spell"
end

local function SpellTex(id)
    local fn = C_Spell and C_Spell.GetSpellTexture
    local ok, t = false, nil
    if fn then ok, t = pcall(fn, id) end
    if ok and t then return t end
    return 134400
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

local function ClassRGB(token)
    local r, g, b = U.ClassColor(token)
    if r then return r, g, b end
    return 1, 1, 1
end

local function PlayerLevel()
    local ok, l = pcall(UnitLevel, "player")
    l = ok and Plain(l)
    return (type(l) == "number" and l > 0) and l or 80
end

local function Abbrev(n)
    if AbbreviateNumbers then
        local ok, s = pcall(AbbreviateNumbers, n)
        if ok and type(s) == "string" then return s end
    end
    if n >= 1e6 then return ("%.2fM"):format(n / 1e6) end
    if n >= 1e3 then return ("%dK"):format(math.floor(n / 1e3 + 0.5)) end
    return tostring(n)
end

-------------------------------------------------------------------------------
-- Jump targets (options page "nameplates"; English titles of the sections /
-- rows, see Options.lua)
-------------------------------------------------------------------------------
local function Tgt(tab, sub, section, label)
    return { page = "nameplates", tab = tab, sub = sub, section = section, label = label }
end
local TYPE_TAB = {
    enemyNPC = { "enemy", "npc" }, enemyPlayer = { "enemy", "player" },
    friendlyNPC = { "friendly", "npc" }, friendlyPlayer = { "friendly", "player" },
    personal = { "friendly", "personal" },
}
local function TypeTgt(ptype, section, label)
    local t = TYPE_TAB[ptype] or TYPE_TAB.enemyNPC
    return Tgt(t[1], t[2], section or NP.TYPE_LABEL[ptype], label)
end

-------------------------------------------------------------------------------
-- Samples per tab. Flags: ptype, label, target / focus / mouse / faded,
-- full (cast + auras + icons), cast = cast | lock | kicked | kickcd |
-- important, kick (interrupt marker), raid, classif, quest, classPower, hp,
-- reaction, mob, tapped, threat, trash, minor, combat, debuffColor,
-- clickArea, barTarget (jump target of the health bar)
-------------------------------------------------------------------------------
local function Full(v)
    v.full = true
    v.cast = v.cast or "cast"
    v.raid, v.quest = true, true
    v.classif = v.classif or "elite"
    return v
end

local function Variants(ctx)
    local tab, sub = ctx.tab, ctx.sub
    local db = NP.db
    local list = {}
    local function Add(v)
        v.ptype = v.ptype or "enemyNPC"
        list[#list + 1] = v
        return v
    end

    if tab == "general" then
        if sub == "highlights" then
            Add({ label = "Target", target = true })
            Add({ label = "Focus", focus = true })
            Add({ label = "Mouseover", mouse = true })
        elseif sub == "icons" then
            Add({ label = "Enemy NPC", raid = true, classif = "elite", quest = true })
            Add({ label = "Rare", classif = "rare" })
        elseif sub == "classpower" then
            Add({ label = "Target", target = true, classPower = true })
        else
            Add(Full({ label = "Target", target = true }))
            Add({ label = "Other plates", faded = true, barTarget = Tgt("general", "look", "Opacity", "Non-target opacity") })
        end
    elseif tab == "enemy" then
        local pt = sub == "player" and "enemyPlayer" or "enemyNPC"
        Add(Full({ ptype = pt, label = TYPE_NAME[pt] }))
        if pt == "enemyNPC" and (NP:TypeDB(pt).minorScale or 1) ~= 1 then
            Add({ ptype = pt, label = "Minor enemy", minor = true, classif = "minus",
                  barTarget = TypeTgt(pt, nil, "Scale of minor enemies") })
        end
    elseif tab == "friendly" then
        local pt = (sub == "player" and "friendlyPlayer") or (sub == "personal" and "personal") or "friendlyNPC"
        if pt == "personal" then
            Add({ ptype = pt, label = TYPE_NAME[pt] })
        else
            Add(Full({ ptype = pt, label = TYPE_NAME[pt], classif = "none" }))
        end
    elseif tab == "castbar" then
        local cfg = db.castbar
        if sub == "colors" then
            Add({ label = "Interruptible", cast = "cast" })
            Add({ label = "Not interruptible", cast = "lock" })
            Add({ label = "Interrupted / failed", cast = "kicked" })
            if HAS_KICK and cfg.kickTint then Add({ label = "Interrupt on cooldown", cast = "kickcd", kick = true }) end
            if HAS_IMPORTANT and cfg.importantColor then Add({ label = "Important cast", cast = "important" }) end
        else
            Add({ label = "Interruptible", cast = "cast" })
            Add({ label = "Not interruptible", cast = "lock" })
            if HAS_KICK and cfg.kickTick.enabled then Add({ label = "Interrupt on cooldown", cast = "kickcd", kick = true }) end
            if HAS_IMPORTANT and cfg.importantGlow then Add({ label = "Important cast", cast = "important" }) end
        end
    elseif tab == "auras" then
        Add(Full({ label = "Enemy NPC" }))
    elseif tab == "colors" then
        local c = db.colors
        if sub == "threat" then
            local t = db.threat
            local on = t.enabled and NP:TypeDB("enemyNPC").threat
            local off = Tgt("colors", "threat", "Threat Colors", "Enable threat colors")
            if t.role ~= "dps" then
                -- (a state with its own color switched off shows the normal color: say so)
                local tk = t.tank
                local normal = { aggro = not tk.aggroEnabled, offTank = not tk.offTankEnabled }
                for _, e in ipairs({ { "aggro", "Holding aggro" }, { "losing", "Losing aggro" }, { "noAggro", "No aggro" }, { "offTank", "Off-tank" } }) do
                    local note = e[1] == "aggro" and normal.aggro and "normal color"
                        or e[1] == "offTank" and normal.offTank and "like No aggro" or nil
                    Add({ label = e[2], prefix = "Tank", note = note, threat = "tank:" .. e[1], combat = true,
                          barTarget = on and Tgt("colors", "threat", "As a Tank", e[2]) or off })
                end
            end
            if t.role ~= "tank" then
                for _, e in ipairs({ { "aggro", "You have aggro" }, { "near", "About to pull aggro" }, { "safe", "Safe" } }) do
                    local note = e[1] == "safe" and not t.dps.safeEnabled and "normal color" or nil
                    Add({ label = e[2], prefix = "DPS / Healer", note = note, threat = "dps:" .. e[1], combat = true,
                          barTarget = on and Tgt("colors", "threat", "As Damage / Healer", e[2]) or off })
                end
            end
        elseif sub == "debuffcolors" then
            local bd = c.byDebuff
            local entries = (HAS_AURAS and bd.enabled and NP.TintEntries) and NP.TintEntries() or {}
            if #entries == 0 then
                Add({ label = "Enemy NPC", barTarget = Tgt("colors", "debuffcolors", "Health Color by Debuff", "Enable") })
            else
                for i = 1, math.min(#entries, 6) do
                    local e = entries[i]
                    local name = SpellName(e.spell)
                    Add({ label = name, debuffColor = e.color,
                          barTarget = Tgt("colors", "debuffcolors", ("%s (%d)"):format(name, e.spell), "Color") })
                end
            end
        else
            local R = "Reaction Colors"
            Add({ label = "Hostile", reaction = "hostile", barTarget = Tgt("colors", "health", R, "Hostile") })
            Add({ label = "Unfriendly", reaction = "unfriendly", barTarget = Tgt("colors", "health", R, "Unfriendly") })
            Add({ label = "Neutral", reaction = "neutral", barTarget = Tgt("colors", "health", R, "Neutral") })
            Add({ ptype = "friendlyNPC", label = "Friendly", reaction = "friendly", barTarget = Tgt("colors", "health", R, "Friendly") })
            if NP:TypeDB("enemyNPC").mobColors then
                local M = "Mob Types (Enemy NPCs)"
                Add({ label = "Boss", mob = "boss", classif = "worldboss", barTarget = Tgt("colors", "health", M, "Boss") })
                Add({ label = "Mini-boss / lieutenant", mob = "miniboss", classif = "elite", barTarget = Tgt("colors", "health", M, "Mini-boss / lieutenant") })
                Add({ label = "Caster", mob = "caster", barTarget = Tgt("colors", "health", M, "Caster") })
            end
            if c.tapped.enabled then Add({ label = "Tapped", tapped = true, barTarget = Tgt("colors", "health", "Tapped Units", "Tapped color") }) end
            if HAS_EXECUTE and c.execute.enabled then
                Add({ label = "Execute range", hp = math.max(0.02, (c.execute.percent or 20) / 100 - 0.05),
                      barTarget = Tgt("colors", "health", "Execute Range", "Execute color") })
            end
            if c.target.enabled then Add({ label = "Target", target = true, barTarget = Tgt("colors", "health", "Special Units", "Target color") }) end
            if c.focus.enabled then Add({ label = "Focus", focus = true, barTarget = Tgt("colors", "health", "Special Units", "Focus color") }) end
            if c.quest.enabled then Add({ label = "Quest mob", quest = true, barTarget = Tgt("colors", "health", "Special Units", "Quest mob color") }) end
            if c.trash.enabled then Add({ label = "Minor enemy", trash = true, classif = "normal", barTarget = Tgt("colors", "health", "Minor Enemies", "Minor enemy color") }) end
        end
    elseif tab == "advanced" then
        Add({ label = "Enemy NPC", cast = "cast", clickArea = true })
    else
        Add(Full({ label = "Enemy NPC" }))
    end
    return list
end

-------------------------------------------------------------------------------
-- Sample plate (built once, re-laid out on every refresh)
-------------------------------------------------------------------------------
local function NewPlate(host)
    local f = CreateFrame("Frame", nil, host)
    f:SetFrameLevel(host:GetFrameLevel() + 2)
    -- the layout code asks oUF questions on the personal power bar: plain answers
    f.IsElementEnabled = function() return true end
    f.EnableElement, f.DisableElement = Noop, Noop
    NP:AttachBaseKit(f, NP:NewBaseKit())
    NP:BuildDecor(f, f.Health)
    NP:BuildPower(f, f:GetFrameLevel())
    NP:BuildCastbar(f, true)
    NP:FD(f).auras = {}                -- fake aura rows (no aura containers here)
    local area = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    area:SetAllPoints(f)
    area:Hide()
    local label = W:Text(host, 10, "textDim")
    label:SetJustifyH("CENTER")
    return { frame = f, rows = {}, spots = {}, nspots = 0, area = area, label = label }
end

-- fake aura row: a plain frame with the fields NP:LayoutAuras and the test
-- mode's sample drawing read (guiCfg / guiKind or guiTrack)
local function Row(p, key)
    local el = p.rows[key]
    if not el then
        el = CreateFrame("Frame", nil, p.frame)
        el:SetFrameLevel(p.frame:GetFrameLevel() + 9)
        el.icons = {}
        p.rows[key] = el
    end
    return el
end

local function SyncRows(p, v)
    local d = NP:FD(p.frame)
    local a = NP.db.auras
    wipe(d.auras)
    for _, el in pairs(p.rows) do el:Hide() end
    if not (HAS_AURAS and v.full) then return end
    for _, kind in ipairs({ "debuffs", "buffs", "cc" }) do
        local cfg = a[kind]
        if cfg.enabled then
            local el = Row(p, kind)
            el.guiCfg, el.guiKind, el.guiTrack = cfg, kind, nil
            el.showCount = a.stacks.show and kind ~= "cc"
            el.showDuration = a.duration.show
            d.auras[kind] = el
        end
    end
    for _, g in ipairs(a.tracking and a.tracking.groups or {}) do
        if g.enabled and #g.spells > 0 and g.placement == "own" then
            local key = "track" .. g.id
            local el = Row(p, key)
            el.guiCfg, el.guiKind, el.guiTrack = nil, nil, g
            el.showCount, el.showDuration = g.stacks.show, g.duration.show
            d.auras[key] = el
        end
    end
end

local function CastShown(v, tdb)
    return v.cast ~= nil and tdb.castbar and tdb.show and not tdb.nameOnly
end

local function PlateScale(v, tdb)
    local db = NP.db
    local s = tdb.scale or 1
    if v.target then
        s = s * (db.highlight.target.scale or 1)
    elseif v.minor and v.ptype == "enemyNPC" then
        s = s * (tdb.minorScale or 1)
    end
    local cs = db.castbar.castScale or 1
    if cs ~= 1 and CastShown(v, tdb) then s = s * cs end
    return s
end

local function ReactionKey(v)
    if v.reaction then return v.reaction end
    return ENEMY[v.ptype] and "hostile" or "friendly"
end

-- text color like NP:ColorText, for a sample unit
local function TextColor(fs, cfg, v)
    local mode = cfg.color
    if mode == "custom" then
        local c = cfg.customColor or { 1, 1, 1 }
        fs:SetTextColor(c[1], c[2], c[3])
    elseif mode == "class" or mode == "reaction" then
        if mode == "class" and v.class then
            fs:SetTextColor(ClassRGB(v.class))
        else
            fs:SetTextColor(NP:ReactionColor(ReactionKey(v)))
        end
    else
        fs:SetTextColor(1, 1, 1)
    end
end

local function HealthText(fmt, decimals, hp)
    local cur = math.floor(MAX_HP * hp + 0.5)
    local pct = decimals and ("%.1f%%"):format(hp * 100) or ("%d%%"):format(math.floor(hp * 100 + 0.5))
    if fmt == "current" then return Abbrev(cur) end
    if fmt == "curpct" then return Abbrev(cur) .. " | " .. pct end
    if fmt == "pctcur" then return pct .. " | " .. Abbrev(cur) end
    if fmt == "curmax" then return Abbrev(cur) .. " / " .. Abbrev(MAX_HP) end
    if fmt == "deficit" then return Abbrev(MAX_HP - cur) end
    return pct
end

-- threat color of a sample state (nil = the normal colors stay), like NP:ThreatColor
local function ThreatSample(state)
    local t = NP.db.threat
    local role, key = tostring(state):match("^(%a+):(%a+)$")
    if role == "tank" then
        local c = t.tank
        if key == "aggro" then return c.aggroEnabled and c.aggro or nil end
        if key == "losing" then return c.losing end
        if key == "offTank" then return c.offTankEnabled and c.offTank or c.noAggro end
        return c.noAggro
    end
    local c = t.dps
    if key == "aggro" then return c.aggro end
    if key == "near" then return c.near end
    return c.safeEnabled and c.safe or nil
end

local function Darken(v, r, g, b)
    if NP.db.colors.darkenOOC and not v.combat then return r * 0.6, g * 0.6, b * 0.6 end
    return r, g, b
end

-- health color in the order of NP:ResolveHealthColor, for a sample unit
local function HealthRGB(v, tdb)
    local db = NP.db
    local c = db.colors
    local pt = v.ptype
    if v.debuffColor and ENEMY[pt] then
        local e = v.debuffColor
        return e[1] or 1, e[2] or 1, e[3] or 1
    end
    if pt == "personal" then return ClassRGB(PlayerClass()) end
    if v.tapped and c.tapped.enabled then return NP:TappedColor() end
    if v.threat and pt == "enemyNPC" and tdb.threat and db.threat.enabled then
        local col = ThreatSample(v.threat)
        if col then return col[1], col[2], col[3] end
    end
    if v.focus and c.focus.enabled then local x = c.focus.color return x[1], x[2], x[3] end
    if v.target and c.target.enabled then local x = c.target.color return x[1], x[2], x[3] end
    if v.quest and c.quest.enabled and NPC[pt] then local x = c.quest.color return x[1], x[2], x[3] end
    if tdb.healthColor == "custom" then local x = tdb.customColor return x[1], x[2], x[3] end
    if tdb.healthColor == "class" and v.class then return ClassRGB(v.class) end
    if pt == "enemyNPC" then
        local kind = (tdb.mobColors or c.trash.enabled) and v.mob or nil
        if c.trash.enabled and v.trash and kind ~= "boss" and kind ~= "miniboss" then
            local x = c.trash.color
            return Darken(v, x[1], x[2], x[3])
        end
        local mc = tdb.mobColors and kind and c.mobTypes[kind]
        if mc then return Darken(v, mc[1], mc[2], mc[3]) end
    end
    local r, g, b = NP:ReactionColor(ReactionKey(v))
    if pt == "enemyNPC" then return Darken(v, r, g, b) end
    return r, g, b
end

-------------------------------------------------------------------------------
-- Castbar sample
-------------------------------------------------------------------------------
local function UpdateCast(p, now)
    local cb = p.frame.Castbar
    local prog = 1
    if p.v.cast ~= "kicked" then
        prog = 0.05 + (((now - (p.castStart or now)) % CAST_LEN) / CAST_LEN) * 0.9
    end
    cb:SetMinMaxValues(0, 1)
    cb:SetValue(prog)
    cb.Time:SetText(p.v.cast == "kicked" and "" or ("%.1f"):format((1 - prog) * CAST_LEN))
    local k = cb.GUIKick
    if p.kick then
        -- the marker stays where the interrupt gets ready; past it: ready, no marker
        local left = KICK_AT - prog
        if left > 0 then
            k.pos:SetMinMaxValues(0, 1)
            k.mark:SetMinMaxValues(0, 1)
            k.pos:SetValue(prog)
            k.mark:SetValue(left)
            k.tick:SetAlpha(1)
            k:Show()
        else
            k:Hide()
        end
    end
end

local function PaintCast(p, v, tdb)
    local f = p.frame
    local cb = f.Castbar
    local d = NP:FD(f)
    p.casting, p.kick = nil, nil
    if not v.cast or d.noCast then
        cb:Hide()
        return
    end
    local cfg = NP.db.castbar
    local col = cfg.colors
    local state = v.cast
    local notInt = state == "lock"
    local c
    if state == "kicked" then c = col.kicked
    elseif notInt then c = col.notInterruptible
    elseif state == "kickcd" and cfg.kickTint and HAS_KICK then c = col.kickOnCD
    elseif state == "important" and cfg.importantColor and HAS_IMPORTANT then c = col.important
    else c = col.interruptible end
    cb:SetStatusBarColor(c[1], c[2], c[3])
    local id = SPELL[state] or SPELL.cast
    cb.Icon:SetTexture(SpellTex(id))
    local spell = SpellName(id)
    local tg = cfg.target
    if state == "kicked" then
        local txt = INTERRUPTED or "Interrupted"
        if cfg.showInterrupter then txt = ("%s (%s)"):format(txt, PlayerName()) end
        cb.Text:SetText(txt)
        NP:ColorText(cb.Text, cfg.name, nil)
        cb.GUITarget:SetText("")
    elseif cfg.combineTarget then
        -- "Spell > Target": spell in the text color, target in its class color
        local tn = cfg.name
        local cc = tn.color == "custom" and tn.customColor or { 1, 1, 1 }
        local hex = ("%02x%02x%02x"):format((cc[1] or 1) * 255, (cc[2] or 1) * 255, (cc[3] or 1) * 255)
        cb.Text:SetFormattedText("|cff" .. hex .. "%s|r |cff999999>|r %s", spell, PlayerName())
        cb.Text:SetTextColor(ClassRGB(PlayerClass()))
        cb.GUITarget:SetText("")
    else
        cb.Text:SetText(spell)
        NP:ColorText(cb.Text, cfg.name, nil)
        if tg.show then
            cb.GUITarget:SetText(PlayerName())
            if tg.color == "class" then
                cb.GUITarget:SetTextColor(ClassRGB(PlayerClass()))
            else
                NP:ColorText(cb.GUITarget, tg, nil)
            end
        else
            cb.GUITarget:SetText("")
        end
    end
    cb.GUIShield:SetShown(cfg.shield and notInt and true or false)
    cb.GUILock:SetAlpha((cfg.lockStripes and notInt) and 1 or 0)
    cb.GUIImportant:SetAlpha((cfg.importantGlow and HAS_IMPORTANT and state == "important") and 1 or 0)
    cb.Spark:SetShown(state ~= "kicked")
    p.kick = (v.kick and HAS_KICK and cfg.kickTick.enabled and ENEMY[v.ptype] and not notInt) and true or nil
    if not p.kick then cb.GUIKick:Hide() end
    cb:Show()
    p.casting = true
    p.castStart = p.castStart or (GetTime() - (p.index or 1) * 0.7)
    UpdateCast(p, GetTime())
end

-------------------------------------------------------------------------------
-- Paint one sample with the current settings
-------------------------------------------------------------------------------
local function Paint(p)
    local v = p.v
    local f = p.frame
    local db = NP.db
    local tdb = NP:TypeDB(v.ptype)
    local d = NP:FD(f)
    d.ptype = v.ptype
    d.isTarget, d.isFocus, d.isMouse = v.target and true or false, v.focus and true or false, v.mouse and true or false
    d.casting = false
    v.class = v.class or (v.ptype == "personal" and PlayerClass()) or SAMPLE_CLASS[v.ptype]
    f:SetSize(NP:PlateSize())
    SyncRows(p, v)

    -- the real layout (base, absorbs, texts, icons, power, castbar, aura rows)
    NP:LayoutPlate(f)
    -- (the castbar layout pins the plate's strata once: keep the window's)
    local parent = f:GetParent()
    local strata = parent and parent:GetFrameStrata()
    if strata and f:GetFrameStrata() ~= strata then f:SetFrameStrata(strata) end

    local bar = tdb.show and not tdb.nameOnly
    -- aura rows: NP:LayoutAuras placed them (and hid them: no unit); samples inside
    local DrawSamples = NP.Test and NP.Test.DrawSamples
    for key, el in pairs(d.auras) do
        local on
        if el.guiTrack then on = bar and el.guiTrack.types and el.guiTrack.types[v.ptype]
        else on = bar and tdb.auras and tdb.auras[key] end
        if on and DrawSamples then
            DrawSamples(el, el)
            local cfg = el.guiCfg
            if cfg and key == "debuffs" and cfg.typeBorder then
                for i, ic in ipairs(el.icons) do
                    local c = DEBUFF_TYPE_COLORS[(i - 1) % #DEBUFF_TYPE_COLORS + 1]
                    GUI:SetBorderColor(ic, c[1], c[2], c[3], 1)
                end
            elseif cfg and key == "buffs" and cfg.stealable and el.icons[1] then
                GUI:SetBorderColor(el.icons[1], STEAL_COLOR[1], STEAL_COLOR[2], STEAL_COLOR[3], 1)
            end
            el:Show()
        else
            el:Hide()
        end
    end

    -- texts
    local hp = v.hp or HEALTH
    local name = f.GUIName
    if v.ptype == "personal" then
        name:SetText(PlayerName())
    else
        name:SetText(GUI:Tr(ENEMY[v.ptype] and "Enemy Name" or "Friendly Name"))
    end
    TextColor(name, tdb.name, v)
    local lv = f.GUILevel
    if v.classif == "worldboss" or v.mob == "boss" then
        lv:SetText(LEVEL_BOSS)
    else
        local level = PlayerLevel() + ((v.minor or v.trash) and -8 or 0)
        lv:SetText(level)
        if tdb.level.color == "white" and not PLAYER_TYPE[v.ptype] and GetCreatureDifficultyColor then
            local ok, c = pcall(GetCreatureDifficultyColor, level)
            if ok and type(c) == "table" and c.r then lv:SetTextColor(c.r, c.g, c.b) else TextColor(lv, tdb.level, v) end
        else
            TextColor(lv, tdb.level, v)
        end
    end
    f.GUIHealthText:SetText(HealthText(tdb.healthFormat, tdb.healthDecimals, hp))
    TextColor(f.GUIHealthText, tdb.health, v)

    -- icons (raid marker: skull; elite / rare; quest)
    local ic = db.icons
    local icons = tdb.show and tdb.icons
    local raid = f.RaidTargetIndicator
    if icons and v.raid and ic.raidMarker.enabled then
        raid:SetTexCoord(0.75, 1, 0.25, 0.5)
        raid:Show()
    else
        raid:Hide()
    end
    local atlas = icons and bar and ic.classification.enabled and NPC[v.ptype] and NP.CLASS_ATLAS and NP.CLASS_ATLAS[v.classif or ""]
    if atlas then
        f.GUIClassification:SetAtlas(atlas)
        f.GUIClassification:Show()
    else
        f.GUIClassification:Hide()
    end
    f.GUIQuest:SetShown((icons and bar and v.quest and ic.quest.enabled and NPC[v.ptype]) and true or false)

    -- health, absorb shield (fills the missing health; "whole shield" draws
    -- the rest back over the health), heal absorb
    local health = f.Health
    health:SetMinMaxValues(0, 1)
    health:SetValue(hp)
    local ab = db.absorbs
    local sh = ab.shield
    local full = sh.mode == "full"
    f.GUIAbsorb:SetMinMaxValues(0, 1)
    f.GUIAbsorb:SetValue(full and SHIELD or math.min(SHIELD, 1 - hp))
    f.GUIAbsorbOver:SetMinMaxValues(0, 1)
    f.GUIAbsorbOver:SetValue(SHIELD)
    f.GUIHealAbsorb:SetMinMaxValues(0, 1)
    f.GUIHealAbsorb:SetValue(math.min(HEAL_ABSORB, hp))
    f.GUIHealAbsorb:SetFrameLevel(health:GetFrameLevel() + 2)
    -- over-absorb mark: the shield does not fit (missing health / max health)
    local overflow = (full and SHIELD > 1) or ((not full) and SHIELD > 1 - hp)
    f.GUIOverAbsorb:SetAlpha(overflow and 1 or 0)
    health:SetStatusBarColor(HealthRGB(v, tdb))
    NP:UpdateHighlight(f)
    local exec = f.GUIExecute
    if exec then
        local e = db.colors.execute
        if HAS_EXECUTE and e.enabled and ENEMY[v.ptype] and bar and hp * 100 <= (e.percent or 20) then
            exec:SetVertexColor(e.color[1], e.color[2], e.color[3], 1)
            exec:Show()
        else
            exec:Hide()
        end
    end

    PaintCast(p, v, tdb)

    -- class resource on the target
    local cpc = db.classPower
    if v.classPower and cpc.enabled and ENEMY[v.ptype] and bar and NP.NewClassPowerSet then
        p.cp = p.cp or NP.NewClassPowerSet(f)
        local ok, _, key = pcall(NP.ClassPowerKind)
        p.cp.key = (ok and key) or "COMBO_POINTS"
        p.cp.max = 5
        NP.LayoutClassPowerSet(p.cp, f, d)
        for i = 1, p.cp.max do p.cp.pips[i]:SetValue(3) end
        p.cp.holder:Show()
    elseif p.cp then
        p.cp.holder:Hide()
    end

    -- personal power bar
    local power = f.GUIPower
    if power and power:IsShown() then
        power:SetMinMaxValues(0, 1)
        power:SetValue(0.65)
        local ok, _, token = pcall(UnitPowerType, "player")
        token = ok and Plain(token)
        local r, g, b = GUI.Colors:Get("power", type(token) == "string" and token or "MANA")
        power:SetStatusBarColor(r or 0, g or 0.55, b or 1)
    end

    -- clickable area (Advanced)
    if v.clickArea then
        local r, g, b = T:Accent()
        p.area:SetColorTexture(r or 0, g or 0.6, b or 1, 0.22)
        p.area:Show()
    else
        p.area:Hide()
    end

    local alpha = 1
    if v.faded and db.alpha.nonTarget < 1 then alpha = db.alpha.nonTarget end
    if not tdb.show then alpha = 0 end
    f:SetAlpha(alpha)
    local text = GUI:Tr(v.label)
    if v.prefix then text = GUI:Tr(v.prefix) .. ": " .. text end
    if v.note then text = text .. " (" .. GUI:Tr(v.note) .. ")" end
    p.label:SetText(text .. (tdb.show and "" or (" - " .. GUI:Tr("Hidden"))))
end

-------------------------------------------------------------------------------
-- Measuring (in plate units, relative to the plate's center)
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

-- width, height, center offset x / y of everything drawn
local function Measure(p)
    local f = p.frame
    local b = { math.huge, -math.huge, -math.huge, math.huge }
    local cb = f.Castbar
    local arrows = f.GUIArrows or {}
    for _, r in ipairs({ f.Health, f.GUIPower, cb, cb and cb.GUIIconFrame, f.GUIName, f.GUIHealthText, f.GUILevel,
                         f.RaidTargetIndicator, f.GUIClassification, f.GUIQuest, f.GUIGlow, arrows[1], arrows[2],
                         p.cp and p.cp.holder or false, p.area }) do
        if r then Extend(b, r, f) end
    end
    if cb and (cb.GUITarget:GetText() or "") ~= "" then Extend(b, cb.GUITarget, f) end
    for _, el in pairs(NP:FD(f).auras) do Extend(b, el, f) end
    local cx, cy = f:GetCenter()
    local w, h = b[2] - b[1], b[3] - b[4]
    if not (cx and cy) or w <= 1 or h <= 1 then
        local pw, ph = NP:PlateSize()
        return pw, ph, 0, 0
    end
    return w, h, (b[1] + b[2]) / 2 - cx, (b[3] + b[4]) / 2 - cy
end

-------------------------------------------------------------------------------
-- Click areas
-------------------------------------------------------------------------------
local function SpotPaint(b, hot)
    local r, g, bl = T:Accent()
    GUI:SetBackdropColor(b, r, g, bl, hot and 0.2 or 0)
    GUI:SetBorderColor(b, r, g, bl, hot and 0.95 or 0)
end

local function NewSpot(p)
    local b = CreateFrame("Button", nil, p.frame)
    GUI:CreateBackdrop(b)
    SpotPaint(b, false)
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnEnter", function(self)
        SpotPaint(self, true)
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

-- anchor: a region (whole area) or function(button) placing it
local function Spot(p, level, label, target, anchor)
    if not anchor or not target then return end
    p.nspots = p.nspots + 1
    local b = p.spots[p.nspots]
    if not b then
        b = NewSpot(p)
        p.spots[p.nspots] = b
    end
    b:ClearAllPoints()
    if type(anchor) == "function" then anchor(b) else b:SetAllPoints(anchor) end
    b:SetFrameLevel(p.frame:GetFrameLevel() + 30 + level)
    b.guiLabel, b.guiTarget = label, target
    SpotPaint(b, false)
    b:Show()
end

-- the drawn text only (the text boxes span the whole bar)
local function TextAnchor(fs)
    if not (fs and fs:IsShown()) then return nil end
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

local function Shown(r) return r and r:IsShown() and r or nil end

local function BarTarget(v, ctx)
    if v.barTarget then return v.barTarget end
    local tab, sub = ctx.tab, ctx.sub
    if tab == "general" then
        if sub == "highlights" then
            return Tgt("general", "highlights", (v.focus and "Focus") or (v.mouse and "Mouseover") or "Target")
        elseif sub == "look" or sub == nil then
            return Tgt("general", "look", "Bar Style")
        end
    elseif tab == "advanced" then
        return Tgt("advanced", nil, "Clickable Area")
    end
    return TypeTgt(v.ptype)
end

local CAST_ROW = {
    cast = "Interruptible", lock = "Not interruptible", kicked = "Interrupted / failed",
    kickcd = "Interrupt on cooldown", important = "Important cast",
}

local function Spots(p, ctx)
    p.nspots = 0
    local v, f = p.v, p.frame
    local tdb = NP:TypeDB(v.ptype)
    local db = NP.db
    if tdb.show then
        local health = f.Health
        local pt = v.ptype
        if health:IsShown() then
            Spot(p, 1, "Health bar", BarTarget(v, ctx), health)
            local fill = health:GetStatusBarTexture()
            if db.absorbs.shield.enabled and fill then
                Spot(p, 2, "Absorb shield", Tgt("general", "look", "Absorb Shields"), function(b)
                    b:SetPoint("TOPLEFT", fill, "TOPRIGHT")
                    b:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT")
                end)
            end
            if db.absorbs.healAbsorb.enabled and f.GUIHealAbsorb:IsShown() then
                Spot(p, 3, "Heal absorb", Tgt("general", "look", "Heal Absorbs"), f.GUIHealAbsorb:GetStatusBarTexture())
            end
            if f.GUIGlow and f.GUIGlow:IsShown() then
                local focus = v.focus and not v.target
                Spot(p, 0, focus and "Focus glow" or "Target glow",
                    Tgt("general", "highlights", focus and "Focus" or "Target", "Glow"), f.GUIGlow)
            end
            for _, a in ipairs(f.GUIArrows or {}) do
                if a:IsShown() then Spot(p, 3, "Target arrows", Tgt("general", "highlights", "Target", "Arrows beside the target"), a) end
            end
        end
        Spot(p, 4, "Name", TypeTgt(pt, "Name"), TextAnchor(f.GUIName))
        Spot(p, 4, "Health text", TypeTgt(pt, "Health Text"), TextAnchor(f.GUIHealthText))
        Spot(p, 4, "Level", TypeTgt(pt, "Level"), TextAnchor(f.GUILevel))
        -- on a plate type's tab: its own Raid Marker section (place / size)
        local typeTab = (ctx.tab == "enemy" or ctx.tab == "friendly") and pt ~= "personal"
        Spot(p, 5, "Raid marker", typeTab and TypeTgt(pt, "Raid Marker") or Tgt("general", "icons", "Raid Marker"),
            Shown(f.RaidTargetIndicator))
        Spot(p, 5, "Elite / rare indicator", Tgt("general", "icons", "Elite / Rare Indicator"), Shown(f.GUIClassification))
        Spot(p, 5, "Quest indicator", Tgt("general", "icons", "Quest Indicator"), Shown(f.GUIQuest))

        local cb = f.Castbar
        if cb and cb:IsShown() then
            local colors = ctx.tab == "castbar" and ctx.sub == "colors"
            Spot(p, 1, "Castbar", colors and Tgt("castbar", "colors", "Castbar Colors", CAST_ROW[v.cast])
                or Tgt("castbar", "bar", "Castbar"), cb)
            Spot(p, 4, "Spell icon", Tgt("castbar", "bar", "Spell Icon"), Shown(cb.GUIIconFrame))
            Spot(p, 4, "Spell name", Tgt("castbar", "texts", "Spell Name"), TextAnchor(cb.Text))
            Spot(p, 4, "Cast time", Tgt("castbar", "texts", "Cast Time"), TextAnchor(cb.Time))
            Spot(p, 4, "Spell target", Tgt("castbar", "texts", "Spell Target"), TextAnchor(cb.GUITarget))
            Spot(p, 6, "Uninterruptible shield", Tgt("castbar", "bar", "Castbar", "Shield on uninterruptible casts"), Shown(cb.GUIShield))
            if p.kick then
                local tick = cb.GUIKick.tick
                Spot(p, 7, "Interrupt marker", Tgt("castbar", "bar", "Interrupt Marker"), function(b)
                    b:SetPoint("TOPLEFT", tick, "TOPLEFT", -3, 1)
                    b:SetPoint("BOTTOMRIGHT", tick, "BOTTOMRIGHT", 3, -1)
                end)
            end
            if (cb.GUIImportant:GetAlpha() or 0) > 0 then
                Spot(p, 0, "Important cast glow", Tgt("castbar", "bar", "Important Casts"), cb.GUIImportant)
            end
        end

        local rowLabel = { debuffs = { "Debuffs", "debuffs", "Debuffs" }, buffs = { "Buffs", "buffs", "Buffs" },
                           cc = { "Crowd control", "cc", "Crowd Control" } }
        for key, el in pairs(NP:FD(f).auras) do
            if el:IsShown() then
                local r = rowLabel[key]
                if r then
                    Spot(p, 5, r[1], Tgt("auras", r[2], r[3]), el)
                else
                    Spot(p, 5, "Tracking group", Tgt("auras", "tracking", "Custom Tracking"), el)
                end
            end
        end
        if p.cp and p.cp.holder:IsShown() then
            Spot(p, 5, "Class resource", Tgt("general", "classpower", "Class Resource on the Target"), p.cp.holder)
        end
        if f.GUIPower and f.GUIPower:IsShown() then
            Spot(p, 2, "Power bar", Tgt("friendly", "personal", "Personal Resource", "Power bar"), f.GUIPower)
        end
        if v.clickArea then
            Spot(p, -1, "Clickable area", Tgt("advanced", nil, "Clickable Area"), f)
        end
    end
    for i = p.nspots + 1, #p.spots do p.spots[i]:Hide() end
end

-------------------------------------------------------------------------------
-- Arrangement: one row (up to 6 samples) or a grid, in-game size, scaled
-- down together when the strip is too small
-------------------------------------------------------------------------------
local PAD_X, PAD_TOP, PAD_BOTTOM, LABEL_H = 10, 4, 3, 13

function P:Refresh(ctx)
    local host = self.host
    if not (host and NP.db and NP.db.types) then return end
    ctx = ctx or self.ctx or {}
    self.ctx = ctx
    local list = Variants(ctx)
    local n = #list
    for i, v in ipairs(list) do
        local p = self.plates[i]
        if not p then
            p = NewPlate(host)
            p.index = i
            self.plates[i] = p
        end
        if p.v and (p.v.cast ~= v.cast) then p.castStart = nil end
        p.v = v
    end
    for i = n + 1, #self.plates do
        local p = self.plates[i]
        p.frame:Hide()
        p.label:Hide()
        p.casting = nil
    end

    local W0, H0 = host:GetWidth() or 0, host:GetHeight() or 0
    if W0 < 100 then W0 = 760 end
    if H0 < 40 then H0 = 110 end
    local perRow = n
    if n > 6 then perRow = math.ceil(n / math.ceil(n / 6)) end
    local rows = math.ceil(n / math.max(1, perRow))
    local slotW = (W0 - 2 * PAD_X) / math.max(1, perRow)
    local rowH = (H0 - PAD_TOP - PAD_BOTTOM) / math.max(1, rows)

    -- in-game size: UI scale x plate scale, relative to the options window
    local hostScale = host:GetEffectiveScale() or 1
    local base = (UIParent:GetEffectiveScale() or 1) / (hostScale > 0 and hostScale or 1)
    local fit = 1
    for i = 1, n do
        local p = self.plates[i]
        local tdb = NP:TypeDB(p.v.ptype)
        p.k = math.max(0.05, base * PlateScale(p.v, tdb))
        local f = p.frame
        f:SetScale(p.k)
        f:ClearAllPoints()
        f:SetPoint("CENTER", host, "CENTER", 0, 0)
        f:Show()
        NP:Step(Paint, p)
        p.bw, p.bh, p.cx, p.cy = Measure(p)
        fit = math.min(fit, (slotW - 8) / (p.bw * p.k), (rowH - LABEL_H - 2) / (p.bh * p.k))
    end
    fit = math.max(0.2, math.min(1, fit))

    local any = false
    for i = 1, n do
        local p = self.plates[i]
        local f = p.frame
        local k = p.k * fit
        if fit < 0.98 then
            f:SetScale(k)
            NP:Step(Paint, p)     -- pixel borders for the final scale
        end
        local col = (i - 1) % perRow
        local row = math.floor((i - 1) / perRow)
        -- a short last row stays centered
        local inRow = math.min(perRow, n - row * perRow)
        local x0 = PAD_X + (W0 - 2 * PAD_X - inRow * slotW) / 2
        local sx = x0 + (col + 0.5) * slotW
        local sy = -(PAD_TOP + row * rowH + (rowH - LABEL_H) / 2)
        f:ClearAllPoints()
        f:SetPoint("CENTER", host, "TOPLEFT", sx / k - p.cx, sy / k - p.cy)
        local lb = p.label
        lb:ClearAllPoints()
        lb:SetPoint("TOP", host, "TOPLEFT", sx, sy - p.bh * k / 2 - 1)
        lb:SetWidth(math.max(20, slotW - 4))
        if lb.SetWordWrap then lb:SetWordWrap(false) end
        lb:Show()
        NP:Step(Spots, p, ctx)
        if p.casting then any = true end
    end
    self.anim:SetShown(any)
end

function P:Build(host, api)
    self.host, self.api = host, api or {}
    local anim = CreateFrame("Frame", nil, host)
    anim:Hide()
    local acc = 0
    anim:SetScript("OnUpdate", function(_, dt)
        acc = acc + (dt or 0)
        if acc < 0.033 then return end
        acc = 0
        local now = GetTime()
        for _, p in ipairs(P.plates) do
            if p.casting and p.frame:IsShown() then NP:Step(UpdateCast, p, now) end
        end
    end)
    self.anim = anim
    return self
end
