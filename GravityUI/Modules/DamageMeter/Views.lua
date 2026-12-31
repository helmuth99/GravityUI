-------------------------------------------------------------------------------
-- GravityUI - Damage Meter: views
--   Home screen     list of the bookmarked meter types (left click = show,
--                   "Customize" = choose / reorder the types)
--   Drill-down      click a row: spells (+ top targets), death recap or the
--                   attackers of an enemy; click anywhere to go back
--   Hover breakdown compact version of the drill-down in a shared tooltip
-- In combat details only open for rows with a plain GUID (your own row,
-- group members resolved by the bridge) and for deaths (recap IDs).
-------------------------------------------------------------------------------
local _, GUI = ...
local DM = GUI:GetModule("DamageMeter")
if not DM then return end

local T = GUI.Theme

local issecretvalue = DM.issecretvalue
local Plain, PlainString, BarValue = DM.Plain, DM.PlainString, DM.BarValue
local MT, TYPE_INFO = DM.MT, DM.TYPE_INFO
local floor, max, min = math.floor, math.max, math.min

local Window = DM.WindowMethods
local MELEE_ICON = 135274
local SECRET_MSG = "Details are secret during combat."
local ENEMY_RED = { 0.87, 0.19, 0.19 }
-- targets under a player's spells: a muted red next to the dark gray spell bars
local TARGET_RED = { 0.42, 0.12, 0.12 }

-------------------------------------------------------------------------------
-- Caches
-------------------------------------------------------------------------------
DM.targetCache = {}
function DM:ClearTargetCache() wipe(self.targetCache) end
function DM:ClearCaches()
    wipe(self.targetCache)
    wipe(self.deathStamps)
end

-------------------------------------------------------------------------------
-- Entry builders (plain tables; secret values only inside fmt args)
--   { icon, iconKind ("spell"|"source"|"class"), src, label = {fmt, ...},
--     value = {fmt, ...}, max, val, color = {r,g,b}, spellID }
-------------------------------------------------------------------------------
local function SpellIcon(id)
    if not (C_Spell and C_Spell.GetSpellTexture) then return MELEE_ICON end
    local ok, tex = pcall(C_Spell.GetSpellTexture, id)
    if ok and (issecretvalue(tex) or tex) then return tex end
    return MELEE_ICON
end

local function SpellName(id)
    if not (C_Spell and C_Spell.GetSpellName) then return nil end
    local ok, n = pcall(C_Spell.GetSpellName, id)
    if ok and (issecretvalue(n) or type(n) == "string") then return n end
    return nil
end
DM.SpellIcon, DM.SpellName = SpellIcon, SpellName

-- what a row of the main list points at
function DM:TargetOf(w, src)
    if type(src) ~= "table" then return nil end
    local meter = w:DB().meter
    local t = { meter = meter, src = src, name = DM:SourceName(src), class = PlainString(src.classFilename),
                isPlayer = src.isLocalPlayer == true, state = w:State() }
    if DM.preview or w.editPreview then return nil, "Test bars have no details." end
    if meter == MT.Deaths then
        local rid = Plain(src.deathRecapID)
        if not rid or rid <= 0 then return nil, "No death recap available." end
        t.recapID = rid
        return t
    end
    local guid = DM:ResolveGUID(src)
    local cid = Plain(src.sourceCreatureID)
    if not guid and not cid then return nil, SECRET_MSG end
    t.guid, t.cid = guid, cid
    return t
end

local function ClassRGB(class, fallbackAccent)
    local r, g, b = DM:ClassColor(class)
    if r then return { r, g, b } end
    if fallbackAccent then return { T:Accent() } end
    return { 0.5, 0.5, 0.5 }
end

local function PetLabel(spellName, pet)
    if PlainString(pet) and PlainString(spellName) then
        local fmt = DAMAGE_METER_SPELL_ENTRY_CREATURE or "%s (%s)"
        return { fmt, spellName, pet }
    end
    if not issecretvalue(spellName) and spellName == nil then return { "%s", "Unknown" } end
    return { "%s", spellName }
end

-- spells of one source
function DM:SpellEntries(target, limit)
    local data = self:GetSource(target.state, target.guid, target.cid, target.meter)
    local spells = data and data.combatSpells
    local out = {}
    if type(spells) ~= "table" then return out end
    local sum, plain = 0, true
    for _, s in ipairs(spells) do
        local v = s.totalAmount
        if issecretvalue(v) then plain = false break end
        sum = sum + (tonumber(v) or 0)
    end
    local maxV = data.maxAmount
    if not issecretvalue(maxV) and (type(maxV) ~= "number" or maxV <= 0) then
        maxV = BarValue(spells[1] and spells[1].totalAmount)
    end
    local color = ClassRGB(target.class, true)
    for i, s in ipairs(spells) do
        if limit and i > limit then break end
        local v = s.totalAmount
        local e = { icon = SpellIcon(s.spellID), iconKind = "spell", spellID = Plain(s.spellID), max = maxV, val = BarValue(v), color = color }
        e.label = PetLabel(SpellName(s.spellID), s.creatureName)
        if plain and sum > 0 then
            e.value = { "%s  %.1f%%", self:Abbrev(v), (tonumber(v) or 0) / sum * 100 }
        else
            e.value = { "%s", self:Abbrev(v) }
        end
        out[#out + 1] = e
    end
    return out
end

-- players that damaged an enemy (Enemy Damage Taken)
function DM:AttackerEntries(target, limit)
    local data = self:GetSource(target.state, target.guid, target.cid, MT.EnemyDamageTaken)
    local spells = data and data.combatSpells
    local out = {}
    if type(spells) ~= "table" then return out end
    local plain = true
    for _, s in ipairs(spells) do
        local d = s.combatSpellDetails
        local amt = d and d.amount
        if issecretvalue(amt) or issecretvalue(d and d.unitName) or issecretvalue(s.totalAmount) then plain = false break end
    end
    if plain then
        local byName, order = {}, {}
        for _, s in ipairs(spells) do
            local d = s.combatSpellDetails or {}
            local name = PlainString(d.unitName) or "?"
            local amt = DM.EnemyEntryAmount(s)
            local a = byName[name]
            if not a then
                a = { name = name, amount = 0, class = PlainString(d.unitClassFilename), spec = d.specIconID }
                byName[name] = a
                order[#order + 1] = a
            end
            a.amount = a.amount + amt
        end
        table.sort(order, function(x, y) return x.amount > y.amount end)
        local dur = tonumber(self:StateDuration(target.state)) or 0
        local top = order[1] and order[1].amount or 0
        for i, a in ipairs(order) do
            if limit and i > limit then break end
            local e = { iconKind = "source", src = { classFilename = a.class, specIconID = a.spec }, max = top, val = a.amount,
                        color = ClassRGB(a.class, true), label = { "%s", (Ambiguate and Ambiguate(a.name, "short")) or a.name } }
            if dur > 0 then
                e.value = { "%s (%s)", self:Abbrev(a.amount), self:Abbrev(a.amount / dur) }
            else
                e.value = { "%s", self:Abbrev(a.amount) }
            end
            out[#out + 1] = e
        end
        return out
    end
    -- secret: engine order, no merging
    local maxV = BarValue(spells[1] and spells[1].totalAmount)
    for i, s in ipairs(spells) do
        if limit and i > limit then break end
        local d = s.combatSpellDetails or {}
        local class = PlainString(d.unitClassFilename)
        local name = d.unitName
        if not issecretvalue(name) and name == nil then name = "?" end
        out[#out + 1] = { iconKind = "source", src = { classFilename = class, specIconID = d.specIconID }, max = maxV,
                          val = BarValue(s.totalAmount), color = ClassRGB(class, true), label = { "%s", name },
                          value = { "%s", self:Abbrev(s.totalAmount) } }
    end
    return out
end

-- top enemies hit by a player (Damage Done, out of combat only)
function DM:TargetEntries(target, limit)
    if InCombatLockdown() or target.meter ~= MT.DamageDone then return nil end
    local pname = target.isPlayer and UnitName("player") or PlainString(target.src and target.src.name)
    if not pname then return nil end
    local short = (Ambiguate and Ambiguate(pname, "short")) or pname
    local st = target.state
    local key = tostring(st.sessionID or ("t" .. tostring(st.session))) .. ":" .. pname
    local cached = self.targetCache[key]
    if cached then return cached end
    local session = self:GetSession({ meter = MT.EnemyDamageTaken, session = st.session, sessionID = st.sessionID })
    local enemies = session and session.combatSources
    if type(enemies) ~= "table" then return nil end
    local hits = {}
    for i, en in ipairs(enemies) do
        if i > 40 then break end
        local g, cid = en.sourceGUID, Plain(en.sourceCreatureID)   -- a secret GUID still works as API argument
        local ename = PlainString(en.name)
        if DM.HasEnemyID(g, cid) and ename then
            local data = self:GetSource(st, g, cid, MT.EnemyDamageTaken)
            local spells = data and data.combatSpells
            if type(spells) == "table" then
                local sum = 0
                for _, s in ipairs(spells) do
                    local d = s.combatSpellDetails
                    local un = d and PlainString(d.unitName)
                    if un and (un == pname or un == short or ((Ambiguate and Ambiguate(un, "short")) == short)) then
                        sum = sum + DM.EnemyEntryAmount(s)
                    end
                end
                if sum > 0 then
                    local h = hits[ename]
                    if h then h.amount = h.amount + sum else hits[ename] = { name = ename, amount = sum } end
                end
            end
        end
    end
    local order = {}
    for _, h in pairs(hits) do order[#order + 1] = h end
    table.sort(order, function(a, b) return a.amount > b.amount end)
    local out = {}
    local top = order[1] and order[1].amount or 0
    local dur = tonumber(Plain(session.durationSeconds)) or tonumber(self:StateDuration(st)) or 0
    for i = 1, min(limit or 3, #order) do
        local h = order[i]
        out[i] = { iconKind = "none", max = top, val = h.amount, color = TARGET_RED, label = { "%s", h.name },
                   value = dur > 0 and { "%s (%s)", self:Abbrev(h.amount), self:Abbrev(h.amount / dur) } or { "%s", self:Abbrev(h.amount) } }
    end
    self.targetCache[key] = out
    return out
end

-- Death recap data (C_DeathRecap, the same IDs Blizzard's own meter hands to
-- its recap frame - for every group member, not only you). The events come
-- newest first (killing blow = [1]), at most ~10 per death; currentHP is the
-- health before that hit. A recap read with plain values is kept here until
-- the meter is reset, so a death stays explainable even if the game later
-- stops handing out its recap (Details! keeps its own copy for the same
-- reason); secret recaps are read fresh every time. HasRecapEvents is the
-- cheap gate Blizzard's API offers.
local RECAP_FIELDS = { "event", "spellId", "spellName", "environmentalType", "amount", "overkill",
                       "currentHP", "timestamp", "sourceName", "hideCaster", "avoidable", "deadly",
                       "absorbed", "blocked", "resisted", "school", "critical" }
local RECAP_CACHE_MAX = 300
local NO_RECAP_MSG = "The game has no death recap for this death."
DM.recapCache, DM.recapTried, DM.recapCount = {}, {}, 0

function DM:ClearRecapCache()
    wipe(self.recapCache)
    wipe(self.recapTried)
    self.recapCount = 0
end

-- events (newest first) + max health of a death, or nil (no recap stored)
function DM:ReadRecap(recapID)
    if issecretvalue(recapID) or type(recapID) ~= "number" or recapID <= 0 then return nil end
    local c = self.recapCache[recapID]
    if c then return c.events, c.maxHP end
    local R = C_DeathRecap
    if not (R and R.GetRecapEvents) then return nil end
    if R.HasRecapEvents then
        local okHas, has = pcall(R.HasRecapEvents, recapID)
        if okHas and not issecretvalue(has) and has == false then return nil end
    end
    local ok, events = pcall(R.GetRecapEvents, recapID)
    if not ok or issecretvalue(events) or type(events) ~= "table" or #events == 0 then return nil end
    local maxHP
    if R.GetRecapMaxHealth then
        local okH, mh = pcall(R.GetRecapMaxHealth, recapID)
        if okH then maxHP = mh end
    end
    -- plain copy for the cache (any secret field: no copy)
    local plain, copy = not issecretvalue(maxHP), {}
    for i = 1, plain and #events or 0 do
        local e = events[i]
        if issecretvalue(e) or type(e) ~= "table" then plain = false break end
        local t = {}
        for _, k in ipairs(RECAP_FIELDS) do
            local v = e[k]
            if issecretvalue(v) then plain = false break end
            t[k] = v
        end
        if not plain then break end
        copy[i] = t
    end
    if not plain then return events, maxHP end
    if self.recapCount >= RECAP_CACHE_MAX then self:ClearRecapCache() end
    self.recapCache[recapID] = { events = copy, maxHP = maxHP }
    self.recapCount = self.recapCount + 1
    return copy, maxHP
end

-- read the recaps of a Deaths list as soon as the deaths show up (each ID at
-- most every 3 s until it is kept)
function DM:WarmRecaps(list)
    if type(list) ~= "table" or not C_DeathRecap then return end
    local now = GetTime()
    for _, s in ipairs(list) do
        local rid = Plain(s.deathRecapID)
        if type(rid) == "number" and rid > 0 and not self.recapCache[rid] then
            local t = self.recapTried[rid]
            if not t or now - t >= 3 then
                self.recapTried[rid] = now
                self:ReadRecap(rid)
            end
        end
    end
end

function DM:NoRecapText() return GUI:Tr(NO_RECAP_MSG) end

local function AtlasMarkup(atlas)
    if not (CreateAtlasMarkup and C_Texture and C_Texture.GetAtlasInfo) then return nil end
    local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
    if not ok or not info then return nil end
    return CreateAtlasMarkup(atlas, 12, 12)
end
local MARK_AVOIDABLE, MARK_DEADLY

local function IsHeal(ev) return ev == "SPELL_HEAL" or ev == "SPELL_PERIODIC_HEAL" end

-- shown name of a recap event: spell, melee or environment (may be secret)
local function RecapEventName(e, ev, heal)
    local name = e.spellName
    if ev == "ENVIRONMENTAL_DAMAGE" then
        -- falling, drowning, lava ...: Blizzard's localized action names
        local env = PlainString(e.environmentalType)
        name = env and (_G["ACTION_ENVIRONMENTAL_DAMAGE_" .. env:upper()] or env) or name
    end
    if not issecretvalue(name) and (type(name) ~= "string" or name == "") then
        name = heal and "Heal" or (ev == "SWING_DAMAGE" and (ACTION_SWING or "Melee")) or "Unknown"
    end
    return name
end

-- attacker / healer of a recap event, nil when hidden or unknown
local function RecapCaster(e)
    local hide, caster = e.hideCaster, e.sourceName
    if issecretvalue(hide) or hide == true then return nil end
    if issecretvalue(caster) or (type(caster) == "string" and caster ~= "") then return caster end
    return nil
end

-- the killing blow: newest event that is no heal (events are newest first)
function DM:KillingBlow(recapID)
    local events = self:ReadRecap(recapID)
    if not events then return nil end
    for i = 1, #events do
        local e = events[i]
        if not IsHeal(Plain(e.event)) then return e end
    end
    return nil
end

-- "Killed by <spell> (<caster>): <amount>, <overkill> overkill" (false: none)
function DM:KilledByText(fs, recapID)
    local e = self:KillingBlow(recapID)
    if not e then fs:SetText("") return false end
    local name = RecapEventName(e, Plain(e.event), false)
    local caster = RecapCaster(e)
    local amt = self:Abbrev(e.amount)
    local over = Plain(e.overkill)
    if type(over) == "number" and over > 0 then
        local o = self:Abbrev(over)
        if caster then
            fs:SetFormattedText(GUI:Tr("Killed by %s (%s): %s, %s overkill"), name, caster, amt, o)
        else
            fs:SetFormattedText(GUI:Tr("Killed by %s: %s, %s overkill"), name, amt, o)
        end
    elseif caster then
        fs:SetFormattedText(GUI:Tr("Killed by %s (%s): %s"), name, caster, amt)
    else
        fs:SetFormattedText(GUI:Tr("Killed by %s: %s"), name, amt)
    end
    return true
end

-- hover details of one recap hit (plain values only, else nil)
local function RecapInfo(self, e, heal, caster, pct)
    local amt, over, ab, bl, rs = e.amount, e.overkill, e.absorbed, e.blocked, e.resisted
    local vals = { amt, over, ab, bl, rs, caster, e.avoidable, e.deadly, e.critical }
    for k = 1, 9 do
        if issecretvalue(vals[k]) then return nil end
    end
    local info = {}
    local function Add(label, v) info[#info + 1] = { GUI:Tr(label), v } end
    if type(amt) == "number" then Add(heal and "Healing" or "Damage", self:Abbrev(amt)) end
    if type(over) == "number" and over > 0 then Add("Overkill", self:Abbrev(over)) end
    if type(ab) == "number" and ab > 0 then Add("Absorbed", self:Abbrev(ab)) end
    if type(bl) == "number" and bl > 0 then Add("Blocked", self:Abbrev(bl)) end
    if type(rs) == "number" and rs > 0 then Add("Resisted", self:Abbrev(rs)) end
    if pct then Add("Health before the hit", ("%d%%"):format(pct)) end
    if caster then Add(heal and "Healer" or "Attacker", caster) end
    if e.critical == true then Add("Critical", GUI:Tr("Yes")) end
    if e.avoidable == true then Add("Avoidable", GUI:Tr("Yes")) end
    if e.deadly == true then Add("Deadly", GUI:Tr("Yes")) end
    return #info > 0 and info or nil
end

-- structured hits of a death recap, chronological (killing blow last); the
-- base of the drill-down rows (RecapEntries) and the recap window (Recap.lua).
-- Fields that may be secret: name, caster, icon, amount, hp, maxHP; the
-- rest is plain or nil.
function DM:RecapRows(recapID, limit)
    local out = {}
    local events, maxHP = self:ReadRecap(recapID)
    if not events then return out end
    if MARK_AVOIDABLE == nil then
        MARK_AVOIDABLE = AtlasMarkup("damagemeters-avoidabledamage-icon") or false
        MARK_DEADLY = AtlasMarkup("icons_16x16_deadly") or false
    end
    local list = {}
    for i = #events, 1, -1 do list[#list + 1] = events[i] end
    local first = 1
    if limit and #list > limit then first = #list - limit + 1 end
    local last = list[#list]
    local tLast = last and Plain(last.timestamp)
    local fatal
    for i = #list, 1, -1 do
        if not IsHeal(Plain(list[i].event)) then fatal = i break end
    end
    local mhOK = issecretvalue(maxHP) or (type(maxHP) == "number" and maxHP > 0)
    for i = first, #list do
        local e = list[i]
        local ev = Plain(e.event)
        local heal = IsHeal(ev)
        local ts = Plain(e.timestamp)
        local icon = MELEE_ICON
        if issecretvalue(e.spellId) or e.spellId ~= nil then icon = SpellIcon(e.spellId) end
        local row = { e = e, heal = heal, name = RecapEventName(e, ev, heal), caster = RecapCaster(e), icon = icon,
                      spellID = Plain(e.spellId), amount = e.amount, fatal = i == fatal }
        if tLast and ts then row.tBefore = max(0, tLast - ts) end
        local hp = e.currentHP
        if (issecretvalue(hp) or type(hp) == "number") and mhOK then row.hp, row.maxHP = hp, maxHP end
        local php, pmh = Plain(hp), Plain(maxHP)
        if type(php) == "number" and type(pmh) == "number" and pmh > 0 then row.pct = floor(php / pmh * 100 + 0.5) end
        local over, ab, bl, rs = Plain(e.overkill), Plain(e.absorbed), Plain(e.blocked), Plain(e.resisted)
        if type(over) == "number" and over > 0 then row.over = over end
        if type(ab) == "number" and ab > 0 then row.ab = ab end
        if type(bl) == "number" and bl > 0 then row.bl = bl end
        if type(rs) == "number" and rs > 0 then row.rs = rs end
        local deadly, avoid = e.deadly, e.avoidable
        if not issecretvalue(deadly) and not issecretvalue(avoid) then
            row.mark = (deadly == true and MARK_DEADLY) or (avoid == true and MARK_AVOIDABLE) or nil
        end
        row.info = RecapInfo(self, e, heal, row.caster, row.pct)
        out[#out + 1] = row
    end
    return out
end

-- death recap rows of the drill-down / tooltips: chronological, killing blow last
function DM:RecapEntries(recapID, limit)
    local out = {}
    for _, row in ipairs(self:RecapRows(recapID, limit)) do
        local entry = { icon = row.icon, iconKind = "spell", spellID = row.spellID,
                        color = row.heal and { 0.1, 0.5, 0.1 } or { 0.6, 0.08, 0.08 } }
        -- label: [-time] spell [(attacker)] [avoidable / deadly mark]; the
        -- format is built from literals only, secret names stay arguments
        local fmt, a = "", {}
        if row.tBefore then fmt = "-%.1fs "; a[#a + 1] = row.tBefore end
        fmt = fmt .. "%s"; a[#a + 1] = row.name
        if row.caster then fmt = fmt .. " (%s)"; a[#a + 1] = row.caster end
        if row.mark then fmt = fmt .. " %s"; a[#a + 1] = row.mark end
        entry.label = { fmt, a[1], a[2], a[3], a[4] }
        if issecretvalue(row.hp) or row.hp ~= nil then
            entry.max, entry.val = row.maxHP, row.hp
            -- 12.2: a secret recap health draws an empty bar (a full one would read as full health)
            if GUI.is122 then entry.secretFill = 0 end
        else
            entry.max, entry.val = 1, 0
        end
        -- value: amount [overkill] [absorbed] [health %] (pieces as plain strings)
        local vf, va = (row.heal and "+" or "-") .. "%s", { self:Abbrev(row.amount) }
        if row.fatal and row.over then
            vf = vf .. " |cffff4040(%s)|r"; va[#va + 1] = GUI:Tr("%s overkill"):format(self:Abbrev(row.over))
        end
        if row.ab then
            vf = vf .. " |cff8fb8ff(%s)|r"; va[#va + 1] = GUI:Tr("%s absorbed"):format(self:Abbrev(row.ab))
        end
        if row.pct then vf = vf .. " (%d%%)"; va[#va + 1] = row.pct end
        entry.value = { vf, va[1], va[2], va[3], va[4] }
        entry.info = row.info
        out[#out + 1] = entry
    end
    return out
end

-------------------------------------------------------------------------------
-- Potions & Healthstones: what health potions / healthstones healed per
-- player (their Healing Done spells). Out of combat only: spell IDs are
-- secret in combat. Blizzard's data has no cast counts, only the amount.
-- The heal spells come from the Buff Reminder's item lists
-- (C_Item.GetItemSpell: current potions incl. 12.2, healthstones) plus
-- fixed heal spell IDs (Healthstone 6262; Midnight potions 1262857 /
-- 1234768 as used by Details!). Items whose data isn't cached yet are
-- requested and read again (at most every 10 s).
-------------------------------------------------------------------------------
local POTION_SPELLS_FIXED = { 6262, 1262857, 1234768 }
local potionSpells, potionMissing, potionTried

local function PotionSpells()
    if potionSpells and not potionMissing then return potionSpells end
    local now = GetTime()
    if potionSpells and potionTried and now - potionTried < 10 then return potionSpells end
    potionTried = now
    local set = potionSpells or {}
    for _, id in ipairs(POTION_SPELLS_FIXED) do set[id] = true end
    potionMissing = false
    local BR = GUI:GetModule("BuffReminder")
    local D = BR and BR.Data
    local GetSpellOfItem = (C_Item and C_Item.GetItemSpell) or rawget(_G, "GetItemSpell")
    if type(D) == "table" and GetSpellOfItem then
        for _, list in ipairs({ D.HEAL_POTIONS or {}, D.HEALTHSTONES or {} }) do
            for _, item in ipairs(list) do
                local ok, _, spellID = pcall(GetSpellOfItem, item)
                if ok and not issecretvalue(spellID) and type(spellID) == "number" then
                    set[spellID] = true
                else
                    potionMissing = true
                    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, item) end
                end
            end
        end
    end
    potionSpells = set
    return set
end
DM.PotionSpellSet = PotionSpells     -- also used by the own-cast log (Recap.lua)

-- players of a view with their potion / healthstone healing (plain, cached
-- until the data changes); nil in combat
function DM:PotionData(st)
    if InCombatLockdown() or type(st) ~= "table" then return nil end
    local key = "potions:" .. tostring(st.sessionID or ("t" .. tostring(st.session)))
    local cached = self.targetCache[key]
    if cached then return cached end
    local set = PotionSpells()
    local roster, order = {}, {}
    for _, m in ipairs({ MT.HealingDone, MT.DamageDone }) do
        local s = self:GetSession({ meter = m, session = st.session, sessionID = st.sessionID })
        local list = s and s.combatSources
        if type(list) == "table" then
            for _, src in ipairs(list) do
                local guid = self:ResolveGUID(src)
                local class = PlainString(src.classFilename)       -- players (enemies have none)
                if guid and class and not roster[guid] then
                    local p = { guid = guid, class = class, src = src, nameValue = self:SourceName(src),
                                sortName = PlainString(src.name) or "", amount = 0, spells = {} }
                    roster[guid] = p
                    order[#order + 1] = p
                end
            end
        end
    end
    local hst = { meter = MT.HealingDone, session = st.session, sessionID = st.sessionID }
    for _, p in ipairs(order) do
        local data = self:GetSource(hst, p.guid, nil, MT.HealingDone)
        local spells = data and data.combatSpells
        if type(spells) == "table" then
            for _, sp in ipairs(spells) do
                local id, v = sp.spellID, sp.totalAmount
                if not issecretvalue(id) and not issecretvalue(v) and set[id] then
                    p.amount = p.amount + (tonumber(v) or 0)
                    p.spells[#p.spells + 1] = id
                end
            end
        end
    end
    table.sort(order, function(a, b)
        if a.amount ~= b.amount then return a.amount > b.amount end
        return a.sortName < b.sortName
    end)
    self.targetCache[key] = order
    return order
end

function DM:PotionEntries(st)
    local out = {}
    local data = self:PotionData(st)
    if not data then return out end
    local top = 0
    for _, p in ipairs(data) do top = max(top, p.amount) end
    for _, p in ipairs(data) do
        local icons = ""
        for k, id in ipairs(p.spells) do
            if k > 3 then break end
            local tex = SpellIcon(id)
            if not issecretvalue(tex) and tex then icons = icons .. ("|T%s:0|t"):format(tostring(tex)) end
        end
        local used = p.amount > 0
        local e = { iconKind = "source", src = p.src, max = top > 0 and top or 1, val = p.amount,
                    color = used and ClassRGB(p.class, true) or { 0.25, 0.25, 0.25 }, label = { "%s", p.nameValue } }
        e.value = used and { "%s %s", icons, self:Abbrev(p.amount) } or { "%s", "-" }
        out[#out + 1] = e
    end
    return out
end

-- open the Potions & Healthstones list in the drill-down panel
function Window:OpenPotions()
    if DM.preview or self.editPreview then GUI:Print(GUI:Tr("Test bars have no details.")) return end
    if self.homeShown then self:HideHome(true) end
    self.bdTarget = { potions = true, state = self:State(), meter = MT.HealingDone }
    local p = self:EnsureBreakdown()
    p.scroll = 0
    self.breakdownOpen = true
    p:Show()
    if DM.HideTooltip then DM:HideTooltip() end
    self:RefreshBreakdown()
    self:Paint()
end

-- open the death recap of a Deaths source in the drill-down panel (from the
-- breakdown window's overview)
function Window:OpenRecapFor(src)
    if type(src) ~= "table" then return end
    local rid = Plain(src.deathRecapID)
    if type(rid) ~= "number" or rid <= 0 then return end
    if self.homeShown then self:HideHome(true) end
    self.bdTarget = { meter = MT.Deaths, src = src, name = DM:SourceName(src), class = PlainString(src.classFilename),
                      isPlayer = src.isLocalPlayer == true, state = self:State(), recapID = rid }
    local p = self:EnsureBreakdown()
    p.scroll = 0
    self.breakdownOpen = true
    p:Show()
    if DM.HideTooltip then DM:HideTooltip() end
    self:RefreshBreakdown()
    self:Paint()
end

-- entries for a target (+ the separate targets block)
function DM:EntriesFor(target, limit)
    if target.potions then return self:PotionEntries(target.state), nil, "potions" end
    if target.recapID then return self:RecapEntries(target.recapID, limit), nil, "recap" end
    if target.meter == MT.EnemyDamageTaken then return self:AttackerEntries(target, limit), nil, "attackers" end
    local spells = self:SpellEntries(target, limit)
    return spells, self:TargetEntries(target, 3), "spells"
end

function DM:TargetTitle(fs, target)
    if target.potions then
        fs:SetText(GUI:Tr("Potions & Healthstones"))
    elseif target.recapID then
        fs:SetFormattedText("%s's Death Recap", target.name)
    elseif target.meter == MT.EnemyDamageTaken then
        fs:SetFormattedText("%s's Damage Taken", target.name)
    else
        fs:SetFormattedText("%s's %s", target.name, DM:TypeLabel(target.meter))
    end
end

-------------------------------------------------------------------------------
-- Entry rows (drill-down + tooltip)
-------------------------------------------------------------------------------
local function NewEntryRow(parent, onClick)
    local r = CreateFrame("Button", nil, parent)
    r:RegisterForClicks("AnyUp")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.track = r:CreateTexture(nil, "BACKGROUND", nil, 1)
    r.track:SetTexture(GUI.Media.tex.white)
    r.track:SetVertexColor(0, 0, 0, 0.25)
    r.bar = CreateFrame("StatusBar", nil, r)
    r.bar:EnableMouse(false)
    local tf = CreateFrame("Frame", nil, r)
    tf:SetAllPoints()
    tf:SetFrameLevel(r.bar:GetFrameLevel() + 2)
    r.label = tf:CreateFontString(nil, "OVERLAY")
    r.value = tf:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(r.label, nil, 11)
    DM:ApplyFont(r.value, nil, 11)
    r.label:SetJustifyH("LEFT")
    r.label:SetWordWrap(false)
    r.value:SetJustifyH("RIGHT")
    r.value:SetWordWrap(false)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetTexture(GUI.Media.tex.white)
    r.hl:SetAllPoints()
    r.hl:SetVertexColor(1, 1, 1, 0.06)
    if onClick then r:SetScript("OnClick", onClick) end
    r:SetScript("OnEnter", function(self)
        if not self.allowSpellTip then return end
        local id = DM:DB().breakdown.spellTooltips and self.spellID or nil
        local info = self.info          -- death recap hit: plain detail lines
        if not (id or info) then return end
        GameTooltip:SetOwner(self, "ANCHOR_NONE")
        GameTooltip:SetPoint("TOPRIGHT", self, "TOPLEFT", -6, 0)
        if id then pcall(GameTooltip.SetSpellByID, GameTooltip, id) end
        if info then
            if id then GameTooltip:AddLine(" ") end
            for _, l in ipairs(info) do GameTooltip:AddDoubleLine(l[1], l[2], 0.7, 0.72, 0.76, 1, 1, 1) end
        end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", GameTooltip_Hide)
    return r
end

local function LayoutEntryRow(r, h, size, texture)
    r:SetHeight(h)
    r.icon:ClearAllPoints()
    r.icon:SetPoint("TOPLEFT")
    r.icon:SetSize(h, h)
    r.bar:ClearAllPoints()
    r.bar:SetPoint("TOPLEFT", h, 0)
    r.bar:SetPoint("BOTTOMRIGHT")
    r.bar:SetStatusBarTexture(texture)
    r.track:ClearAllPoints()
    r.track:SetAllPoints(r.bar)
    DM:ApplyFont(r.label, nil, size)
    DM:ApplyFont(r.value, nil, size)
    r.label:ClearAllPoints()
    r.label:SetPoint("LEFT", r.bar, "LEFT", 3, 0)
    r.label:SetPoint("RIGHT", r.value, "LEFT", -6, 0)
    r.value:ClearAllPoints()
    r.value:SetPoint("RIGHT", r.bar, "RIGHT", -3, 0)
end

local function Fmt(fs, t)
    if not t then fs:SetText("") return end
    fs:SetFormattedText(t[1], t[2], t[3], t[4], t[5])
end

local function PaintEntry(r, e)
    if e.iconKind == "spell" then
        r.icon:SetTexture(e.icon)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.icon:Show()
    elseif e.iconKind == "source" then
        DM.SetSourceIcon(r.icon, e.src, DM:DB().bars.iconStyle == "class" and "class" or "spec", 0.07)
        r.icon:Show()
    else
        r.icon:SetTexture(nil)
    end
    local m, v = e.max, e.val
    if not issecretvalue(m) and m == nil then m = 1 end
    if not issecretvalue(v) and v == nil then v = 0 end
    if GUI.is122 then
        -- 12.2: untagged secret amounts / recap health: fixed fill
        -- (e.secretFill: 0 for death recap health, else full)
        DM.SetBar122(r.bar, v, m, e.secretFill)
    else
        r.bar:SetMinMaxValues(0, m)
        r.bar:SetValue(v)
    end
    local c = e.color or { 0.5, 0.5, 0.5 }
    r.bar:SetStatusBarColor(c[1], c[2], c[3], 1)
    Fmt(r.label, e.label)
    Fmt(r.value, e.value)
    r.spellID = e.spellID
    r.info = e.info
    r:Show()
end

-------------------------------------------------------------------------------
-- Home screen: vertical list of the bookmarked meter types (category icon
-- tile, label, your current value, chevron). "Customize" turns the list into
-- an inline editor: tick the types to show, reorder them with the arrows.
-------------------------------------------------------------------------------
local ROW_H, ROW_GAP, PAD = 24, 2, 6

-- category color of a meter type (home icons)
function DM:TypeColor(t)
    local home = self:DB().home
    local mode = home.iconColors or "category"
    if mode == "accent" then return T:Accent() end
    if mode == "white" then return 0.92, 0.93, 0.95 end
    local info = TYPE_INFO[t]
    local c = info and home.colors and home.colors[info.key]
    if type(c) == "table" then return c[1] or 1, c[2] or 1, c[3] or 1 end
    return T:Accent()
end

-- your value for a meter type (secret values pass straight to the widget);
-- deaths = number of deaths, enemy damage taken = the top enemy
function DM:PreviewValue(fs, w, t)
    local st = w:State()
    st.meter, st.preview = t, nil
    local s = self:GetSession(st)
    local list = s and s.combatSources
    if type(list) ~= "table" or #list == 0 then fs:SetText("") return end
    if t == MT.Deaths then
        local n = 0
        for _, src in ipairs(list) do
            local rid = src.deathRecapID
            if not issecretvalue(rid) and type(rid) == "number" and rid > 0 and not self:IsFeigned(src) then n = n + 1 end
        end
        fs:SetText(n > 0 and tostring(n) or "")
        return
    end
    if t == MT.EnemyDamageTaken then
        fs:SetFormattedText("%s", self:Abbrev(list[1].totalAmount))
        return
    end
    for _, src in ipairs(list) do
        if src.isLocalPlayer == true then
            local info = TYPE_INFO[t]
            local v
            if info and info.perSec then v = src.amountPerSecond else v = src.totalAmount end
            fs:SetFormattedText("%s", self:Abbrev(v))
            return
        end
    end
    fs:SetText("")
end

local function SmallButton(parent, icon, rot, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(14, 14)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.tex:SetTexture(DM:Icon(icon))
    if rot then b.tex:SetRotation(rot) end
    b:SetScript("OnEnter", function(self) self.tex:SetVertexColor(1, 1, 1, 1) end)
    b:SetScript("OnLeave", function(self) self.tex:SetVertexColor(0.7, 0.72, 0.76, 1) end)
    b.tex:SetVertexColor(0.7, 0.72, 0.76, 1)
    b:SetScript("OnClick", onClick)
    return b
end

local function NewHomeRow(w, parent)
    local r = CreateFrame("Button", nil, parent)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetHeight(ROW_H)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetTexture(GUI.Media.tex.white)
    r.bg:SetAllPoints()
    r.bar = r:CreateTexture(nil, "ARTWORK")
    r.bar:SetTexture(GUI.Media.tex.white)
    r.bar:SetPoint("TOPLEFT")
    r.bar:SetPoint("BOTTOMLEFT")
    r.bar:SetWidth(2)
    r.check = CreateFrame("Frame", nil, r)
    r.check:SetSize(14, 14)
    r.check:SetPoint("LEFT", 8, 0)
    GUI:CreateBackdrop(r.check)
    r.check.mark = r.check:CreateTexture(nil, "OVERLAY")
    r.check.mark:SetPoint("TOPLEFT", -1, 1)
    r.check.mark:SetPoint("BOTTOMRIGHT", 1, -1)
    r.check.mark:SetTexture(DM:Icon("check"))
    r.tile = CreateFrame("Frame", nil, r)
    r.tile:SetSize(ROW_H - 6, ROW_H - 6)
    GUI:CreateBackdrop(r.tile)
    r.icon = r.tile:CreateTexture(nil, "OVERLAY")
    r.icon:SetPoint("TOPLEFT", 1, -1)
    r.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    r.label = r:CreateFontString(nil, "OVERLAY")
    r.label:SetJustifyH("LEFT")
    r.label:SetWordWrap(false)
    r.value = r:CreateFontString(nil, "OVERLAY")
    r.value:SetJustifyH("RIGHT")
    r.value:SetWordWrap(false)
    r.chev = r:CreateTexture(nil, "ARTWORK")
    r.chev:SetTexture(DM:Icon("back"))
    r.chev:SetTexCoord(1, 0, 0, 1)
    r.chev:SetSize(10, 10)
    r.chev:SetPoint("RIGHT", -7, 0)
    r.down = SmallButton(r, "arrow", math.pi, function() w:MoveBookmark(r.meter, 1) end)
    r.down:SetPoint("RIGHT", -6, 0)
    r.up = SmallButton(r, "arrow", nil, function() w:MoveBookmark(r.meter, -1) end)
    r.up:SetPoint("RIGHT", r.down, "LEFT", -3, 0)
    r:SetScript("OnEnter", function(self) self.hover = true; w:PaintHomeRow(self) end)
    r:SetScript("OnLeave", function(self) self.hover = false; w:PaintHomeRow(self) end)
    r:SetScript("OnClick", function(self, button)
        if button == "RightButton" then w:HideHome() return end
        if w.customizing then w:ToggleBookmark(self.meter) else w:SetMeter(self.meter) end
    end)
    r:SetScript("OnMouseWheel", function(_, d) w:ScrollHome(d) end)
    return r
end

function Window:PaintHomeRow(r)
    local ar, ag, ab = T:Accent()
    local active = not self.customizing and self:DB().meter == r.meter
    local pr, pg, pb = T:Color("panelLight")
    local a = 0.55
    if active then
        pr, pg, pb, a = pr + (ar - pr) * 0.12, pg + (ag - pg) * 0.12, pb + (ab - pb) * 0.12, 0.95
    end
    if r.hover then pr, pg, pb, a = pr + 0.05, pg + 0.05, pb + 0.05, math.min(1, a + 0.25) end
    r.bg:SetVertexColor(pr, pg, pb, a)
    r.bar:SetVertexColor(ar, ag, ab, 1)
    r.bar:SetShown(active)
    local cr, cg, cb = DM:TypeColor(r.meter)
    local dim = self.customizing and not r.checked
    GUI:SetBackdropColor(r.tile, cr * 0.25, cg * 0.25, cb * 0.25, dim and 0.4 or 0.9)
    GUI:SetBorderColor(r.tile, cr, cg, cb, dim and 0.3 or 0.6)
    r.icon:SetVertexColor(cr, cg, cb, dim and 0.45 or 1)
    if dim then r.label:SetTextColor(0.55, 0.57, 0.6, 1)
    elseif active then r.label:SetTextColor(1, 1, 1, 1)
    else r.label:SetTextColor(T:Color("text")) end
    r.value:SetTextColor(0.62, 0.64, 0.68, 1)
    r.chev:SetVertexColor(1, 1, 1, r.hover and 0.85 or 0.35)
    GUI:SetBackdropColor(r.check, T:Color("panel"))
    GUI:SetBorderColor(r.check, r.checked and ar or 0.4, r.checked and ag or 0.42, r.checked and ab or 0.46, 1)
    r.check.mark:SetVertexColor(ar, ag, ab, 1)
    r.check.mark:SetShown(r.checked and true or false)
end

-- reorder / show / hide meter types (customize mode)
function Window:MoveBookmark(t, dir)
    local list = DM:Bookmarks()
    for i, v in ipairs(list) do
        if v == t then
            local j = i + dir
            if j >= 1 and j <= #list then list[i], list[j] = list[j], list[i] end
            break
        end
    end
    DM:SetBookmarks(list)
end

function Window:ToggleBookmark(t)
    local list = DM:Bookmarks()
    for i, v in ipairs(list) do
        if v == t then
            if #list > 1 then table.remove(list, i) end
            DM:SetBookmarks(list)
            return
        end
    end
    list[#list + 1] = t
    DM:SetBookmarks(list)
end

function Window:EnsureHome()
    if self.home then return self.home end
    local w = self
    local h = CreateFrame("Frame", nil, self.frame)
    h:SetFrameLevel(self.frame:GetFrameLevel() + 25)
    h:EnableMouse(true)
    h:EnableMouseWheel(true)
    h:SetClipsChildren(true)
    h.bg = h:CreateTexture(nil, "BACKGROUND")
    h.bg:SetTexture(GUI.Media.tex.white)
    h.bg:SetAllPoints()
    h:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then w:HideHome() end end)
    h:SetScript("OnMouseWheel", function(_, d) w:ScrollHome(d) end)
    h:SetScript("OnEnter", function() w:OnHover(true) end)
    h.content = CreateFrame("Frame", nil, h)
    h.rows = {}
    -- customize / done
    local c = CreateFrame("Button", nil, h.content)
    c:SetHeight(ROW_H - 4)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(12, 12)
    c.icon:SetPoint("RIGHT", c, "CENTER", -24, 0)
    c.text = c:CreateFontString(nil, "OVERLAY")
    c.text:SetPoint("LEFT", c.icon, "RIGHT", 5, 0)
    c.line = c:CreateTexture(nil, "ARTWORK")
    c.line:SetTexture(GUI.Media.tex.white)
    c.line:SetPoint("TOPLEFT")
    c.line:SetPoint("TOPRIGHT")
    c.line:SetHeight(1)
    c:SetScript("OnEnter", function(self) self.hover = true; w:RefreshHome() end)
    c:SetScript("OnLeave", function(self) self.hover = false; w:RefreshHome() end)
    c:SetScript("OnClick", function()
        w.customizing = not w.customizing
        w:RefreshHome()
    end)
    c:SetScript("OnMouseWheel", function(_, d) w:ScrollHome(d) end)
    h.custom = c
    h.scroll = 0
    h:Hide()
    self.home = h
    return h
end

function Window:RefreshHome()
    local h = self.home
    if not (h and h:IsShown()) then return end
    local db = DM:DB()
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", self.frame, "TOPLEFT", self.borderPx or 0, -(self.hdrH or 22))
    h:SetPoint("BOTTOMRIGHT", -(self.borderPx or 0), self.borderPx or 0)
    local br, bgg, bb = DM:ColorOf(db.bg.color)
    h.bg:SetVertexColor(br, bgg, bb, math.max(0.85, db.bg.alpha or 0.75))
    local size = math.min(14, math.max(10, db.text.left.size or 12))
    -- rows: bookmarks, in customize mode followed by the hidden types
    local list, checked = {}, {}
    for _, t in ipairs(DM:Bookmarks()) do list[#list + 1] = t; checked[t] = true end
    if self.customizing then
        for _, t in ipairs(DM.TYPE_ORDER) do if not checked[t] then list[#list + 1] = t end end
    end
    local hw = DM.Num(h:GetWidth(), 0)
    local width = hw > 1 and hw or (DM.Num(self.root:GetWidth(), 200) - 2 * (self.borderPx or 0))
    h.content:SetWidth(width)
    local showValues = db.home.values and not self.customizing
    local y = -PAD
    for i, t in ipairs(list) do
        local r = h.rows[i] or NewHomeRow(self, h.content)
        h.rows[i] = r
        r.meter, r.checked = t, checked[t] or false
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", h.content, "TOPLEFT", PAD, y)
        r:SetPoint("TOPRIGHT", h.content, "TOPRIGHT", -PAD, y)
        r.icon:SetTexture(DM:TypeIcon(t))
        DM:ApplyFont(r.label, nil, size)
        DM:ApplyFont(r.value, nil, size - 1)
        r.label:SetText(DM:TypeLabel(t))
        local cz = self.customizing
        r.check:SetShown(cz)
        r.up:SetShown(cz and r.checked)
        r.down:SetShown(cz and r.checked)
        r.chev:SetShown(not cz)
        r.value:SetShown(showValues)
        r.tile:ClearAllPoints()
        if cz then r.tile:SetPoint("LEFT", r.check, "RIGHT", 6, 0) else r.tile:SetPoint("LEFT", 8, 0) end
        r.label:ClearAllPoints()
        r.label:SetPoint("LEFT", r.tile, "RIGHT", 7, 0)
        r.value:ClearAllPoints()
        r.value:SetPoint("RIGHT", r.chev, "LEFT", -6, 0)
        if cz then
            r.label:SetPoint("RIGHT", r.up, "LEFT", -6, 0)
        elseif showValues then
            r.label:SetPoint("RIGHT", r.value, "LEFT", -6, 0)
            DM:PreviewValue(r.value, self, t)
        else
            r.label:SetPoint("RIGHT", r.chev, "LEFT", -6, 0)
        end
        self:PaintHomeRow(r)
        r:Show()
        y = y - ROW_H - ROW_GAP
    end
    for i = #list + 1, #h.rows do h.rows[i]:Hide() end
    -- customize button
    local c = h.custom
    y = y - 2
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", h.content, "TOPLEFT", PAD, y)
    c:SetPoint("TOPRIGHT", h.content, "TOPRIGHT", -PAD, y)
    DM:ApplyFont(c.text, nil, size - 1)
    c.text:SetText(self.customizing and "Done" or "Customize")
    c.icon:SetTexture(DM:Icon(self.customizing and "check" or "gear"))
    local ar, ag, ab = T:Accent()
    local a = c.hover and 1 or 0.6
    c.icon:SetVertexColor(ar, ag, ab, a)
    c.text:SetTextColor(1, 1, 1, a)
    c.line:SetVertexColor(1, 1, 1, 0.06)
    y = y - (ROW_H - 4) - PAD
    local total = -y
    h.content:SetHeight(total)
    h.maxScroll = math.max(0, total - DM.Num(h:GetHeight(), 0))
    h.scroll = math.min(h.scroll or 0, h.maxScroll)
    h.content:ClearAllPoints()
    h.content:SetPoint("TOPLEFT", 0, h.scroll)
end

function Window:ScrollHome(d)
    local h = self.home
    if not h then return end
    h.scroll = math.min(h.maxScroll or 0, math.max(0, (h.scroll or 0) - d * (ROW_H + ROW_GAP) * 2))
    self:RefreshHome()
end

function Window:ShowHome()
    self:CloseBreakdown(true)
    local h = self:EnsureHome()
    self.homeShown = true
    self.customizing = false
    h:Show()
    self:RefreshHome()
    self:Paint()
end

function Window:HideHome(silent)
    self.homeShown = false
    self.customizing = false
    if self.home then self.home:Hide() end
    if not silent then self:Paint() end
end

function Window:ToggleHome()
    if self.breakdownOpen then self:CloseBreakdown() return end
    if self.homeShown then self:HideHome() else self:ShowHome() end
end

-------------------------------------------------------------------------------
-- Drill-down panel
-------------------------------------------------------------------------------
function Window:EnsureBreakdown()
    if self.bd then return self.bd end
    local w = self
    local p = CreateFrame("Button", nil, self.frame)
    p:RegisterForClicks("AnyUp")
    p:SetFrameLevel(self.frame:GetFrameLevel() + 22)
    p:SetClipsChildren(true)
    p:EnableMouseWheel(true)
    p.bg = p:CreateTexture(nil, "BACKGROUND")
    p.bg:SetTexture(GUI.Media.tex.white)
    p.bg:SetAllPoints()
    p:SetScript("OnClick", function() w:CloseBreakdown() end)
    p:SetScript("OnMouseWheel", function(_, d) w:ScrollBreakdown(d) end)
    p:SetScript("OnEnter", function() w:OnHover(true) end)
    p.head = CreateFrame("Button", nil, p)
    p.head:RegisterForClicks("AnyUp")
    p.head:SetPoint("TOPLEFT")
    p.head:SetPoint("TOPRIGHT")
    p.head:SetHeight(18)
    p.head:SetScript("OnClick", function() w:CloseBreakdown() end)
    p.back = p.head:CreateTexture(nil, "ARTWORK")
    p.back:SetTexture(DM:Icon("back"))
    p.back:SetSize(10, 10)
    p.back:SetPoint("LEFT", 5, 0)
    p.title = p.head:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(p.title, nil, 10)
    p.title:SetPoint("LEFT", p.back, "RIGHT", 5, 0)
    p.title:SetPoint("RIGHT", -22, 0)
    p.title:SetJustifyH("LEFT")
    p.title:SetWordWrap(false)
    -- report to chat (death recap, spells, potions)
    p.report = CreateFrame("Button", nil, p.head)
    p.report:SetSize(13, 13)
    p.report:SetPoint("RIGHT", -5, 0)
    p.report.tex = p.report:CreateTexture(nil, "ARTWORK")
    p.report.tex:SetAllPoints()
    p.report.tex:SetTexture(DM:Icon("report"))
    p.report.tex:SetVertexColor(0.7, 0.72, 0.76, 1)
    p.report:SetScript("OnEnter", function(self)
        self.tex:SetVertexColor(1, 1, 1, 1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(GUI:Tr("Report to chat"), 1, 1, 1)
        GameTooltip:AddLine(GUI:Tr("After combat: values are secret during combat."), 0.75, 0.77, 0.8, true)
        GameTooltip:Show()
    end)
    p.report:SetScript("OnLeave", function(self) self.tex:SetVertexColor(0.7, 0.72, 0.76, 1); GameTooltip_Hide() end)
    p.report:SetScript("OnClick", function(self)
        local target = w.bdTarget
        if not target then return end
        DM.Menu:Open(self, DM:ChannelMenu(function() return DM:TargetReportLines(target) end))
    end)
    p.content = CreateFrame("Frame", nil, p)
    p.rows = {}
    p.tRows = {}
    -- death recap: killing blow line above the hits
    p.kill = p.content:CreateFontString(nil, "OVERLAY")
    p.kill:SetJustifyH("LEFT")
    p.kill:SetWordWrap(false)
    p.kill:SetTextColor(1, 0.82, 0.3)
    p.divider = p.content:CreateTexture(nil, "ARTWORK")
    p.divider:SetTexture(GUI.Media.tex.white)
    p.divider:SetVertexColor(1, 1, 1, 0.15)
    p.tLabel = p.content:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(p.tLabel, nil, 10)
    p.tLabel:SetTextColor(0.6, 0.6, 0.6)
    p.tLabel:SetText("Targets")
    p.msg = p:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(p.msg, nil, 11)
    p.msg:SetPoint("CENTER")
    p.msg:SetTextColor(0.6, 0.62, 0.66)
    p.scroll = 0
    p:Hide()
    self.bd = p
    return p
end

function Window:OpenBreakdown(row)
    local target, why = DM:TargetOf(self, row.src)
    if not target then
        if why then GUI:Print(GUI:Tr(why)) end
        return
    end
    -- a death without recap data still opens: the panel says why
    if self.homeShown then self:HideHome(true) end
    self.bdTarget = target
    local p = self:EnsureBreakdown()
    p.scroll = 0
    self.breakdownOpen = true
    p:Show()
    if DM.HideTooltip then DM:HideTooltip() end
    self:RefreshBreakdown()
    self:Paint()
end

function Window:CloseBreakdown(silent)
    self.breakdownOpen = false
    self.bdTarget = nil
    if self.bd then self.bd:Hide() end
    if not silent then self:Paint() end
end

function Window:ScrollBreakdown(d)
    local p = self.bd
    if not p then return end
    p.scroll = min(p.maxScroll or 0, max(0, (p.scroll or 0) - d * 2 * (self.stride or 20)))
    p.content:ClearAllPoints()
    p.content:SetPoint("TOPLEFT", 0, -18 + p.scroll)
    p.content:SetPoint("TOPRIGHT", 0, -18 + p.scroll)
end

function Window:RefreshBreakdown()
    local p, target = self.bd, self.bdTarget
    if not (p and target and self.breakdownOpen) then return end
    -- the row may have moved: follow the same source by recap / GUID
    target.state = self:State()
    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", self.frame, "TOPLEFT", self.borderPx or 0, -(self.hdrH or 22))
    p:SetPoint("BOTTOMRIGHT", -(self.borderPx or 0), self.borderPx or 0)
    local br, bgg, bb = DM:ColorOf(DM:DB().bg.color)
    p.bg:SetVertexColor(br, bgg, bb, max(0.85, DM:DB().bg.alpha or 0.75))
    DM:TargetTitle(p.title, target)
    p.title:SetTextColor(1, 1, 1, 0.85)
    local entries, targets, kind = DM:EntriesFor(target, nil)
    local h = self.rowH or 18
    local stride = self.stride or (h + 2)
    local tex = DM:Statusbar(DM:DB().breakdown.texture)
    local size = DM:DB().text.left.size or 11
    local y = 0
    p.report:SetShown(kind == "recap" or kind == "spells" or kind == "potions")
    if kind == "recap" and #entries > 0 then
        DM:ApplyFont(p.kill, nil, size)
        p.kill:ClearAllPoints()
        p.kill:SetPoint("TOPLEFT", p.content, "TOPLEFT", 4, -2)
        p.kill:SetPoint("TOPRIGHT", p.content, "TOPRIGHT", -4, -2)
        if DM:KilledByText(p.kill, target.recapID) then
            p.kill:Show()
            y = -(size + 8)
        else
            p.kill:Hide()
        end
    else
        p.kill:Hide()
    end
    local n = min(#entries, 40)
    for i = 1, n do
        local r = p.rows[i]
        if not r then
            r = NewEntryRow(p.content, function() self:CloseBreakdown() end)
            r:SetScript("OnMouseWheel", function(_, d) self:ScrollBreakdown(d) end)
            p.rows[i] = r
        end
        LayoutEntryRow(r, h, size, tex)
        r.allowSpellTip = kind ~= "attackers"
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, y)
        r:SetPoint("TOPRIGHT", p.content, "TOPRIGHT", 0, y)
        PaintEntry(r, entries[i])
        y = y - stride
    end
    for i = n + 1, #p.rows do p.rows[i]:Hide() end
    local tn = targets and #targets or 0
    p.divider:SetShown(tn > 0)
    p.tLabel:SetShown(tn > 0)
    if tn > 0 then
        y = y - 4
        p.divider:ClearAllPoints()
        p.divider:SetPoint("TOPLEFT", p.content, "TOPLEFT", 4, y)
        p.divider:SetPoint("TOPRIGHT", p.content, "TOPRIGHT", -4, y)
        p.divider:SetHeight(1)
        y = y - 4
        DM:ApplyFont(p.tLabel, nil, max(8, size - 1))
        p.tLabel:ClearAllPoints()
        p.tLabel:SetPoint("TOPLEFT", p.content, "TOPLEFT", 4, y)
        y = y - 14
    end
    for i = 1, tn do
        local r = p.tRows[i]
        if not r then
            r = NewEntryRow(p.content, function() self:CloseBreakdown() end)
            p.tRows[i] = r
        end
        LayoutEntryRow(r, h, size, tex)
        r.allowSpellTip = false
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, y)
        r:SetPoint("TOPRIGHT", p.content, "TOPRIGHT", 0, y)
        PaintEntry(r, targets[i])
        y = y - stride
    end
    for i = tn + 1, #p.tRows do p.tRows[i]:Hide() end
    p.msg:SetWidth(max(60, DM.Num(p:GetWidth(), 200) - 20))
    local msg = ""
    if n == 0 then
        if kind == "recap" then msg = DM:NoRecapText()
        elseif kind == "potions" then
            msg = GUI:Tr(InCombatLockdown() and "Available after combat (the values are secret during combat)." or "No players in this view.")
        else msg = GUI:Tr("No details for this entry.") end
    end
    p.msg:SetText(msg)
    p.content:SetHeight(max(1, -y))
    local viewH = DM.Num(p:GetHeight(), 0) - 18
    p.maxScroll = max(0, -y - viewH)
    p.scroll = min(p.scroll or 0, p.maxScroll)
    p.content:ClearAllPoints()
    p.content:SetPoint("TOPLEFT", 0, -18 + p.scroll)
    p.content:SetPoint("TOPRIGHT", 0, -18 + p.scroll)
end

-- theme / look changes for the overlays
function Window:StyleViews()
    if self.homeShown then self:RefreshHome() end
    if self.breakdownOpen then self:RefreshBreakdown() end
end

-------------------------------------------------------------------------------
-- Hover breakdown (one tooltip frame for every window)
-------------------------------------------------------------------------------
local tip
local TIP_W, TIP_HEAD, TIP_ROW = 275, 20, 18

local function EnsureTip()
    if tip then return tip end
    tip = CreateFrame("Frame", "GravityUI_DamageMeterTooltip", UIParent)
    tip:SetFrameStrata("TOOLTIP")
    tip:SetClampedToScreen(true)
    tip:SetWidth(TIP_W)
    GUI:Style(tip, "window")
    tip.head = tip:CreateTexture(nil, "ARTWORK")
    tip.head:SetTexture(GUI.Media.tex.white)
    tip.head:SetPoint("TOPLEFT", 1, -1)
    tip.head:SetPoint("TOPRIGHT", -1, -1)
    tip.head:SetHeight(TIP_HEAD)
    tip.title = tip:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(tip.title, nil, 10)
    tip.title:SetPoint("LEFT", tip.head, "LEFT", 5, 0)
    tip.title:SetPoint("RIGHT", tip.head, "RIGHT", -5, 0)
    tip.title:SetJustifyH("LEFT")
    tip.title:SetWordWrap(false)
    tip.msg = tip:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(tip.msg, nil, 10)
    tip.msg:SetTextColor(0.62, 0.64, 0.68)
    tip.msg:SetPoint("TOP", tip.head, "BOTTOM", 0, -12)
    tip.msg:SetWidth(TIP_W - 20)
    tip.rows = {}
    tip.tRows = {}
    tip.divider = tip:CreateTexture(nil, "ARTWORK")
    tip.divider:SetTexture(GUI.Media.tex.white)
    tip.divider:SetVertexColor(1, 1, 1, 0.15)
    tip.tLabel = tip:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(tip.tLabel, nil, 9)
    tip.tLabel:SetTextColor(0.6, 0.6, 0.6)
    tip.tLabel:SetText("Targets")
    tip:Hide()
    return tip
end

local function AnchorTip(w, row)
    local mode = DM:DB().breakdown.anchor
    tip:ClearAllPoints()
    if mode == "center" then
        tip:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    elseif mode == "left" then
        tip:SetPoint("TOPRIGHT", w.frame, "TOPLEFT", -6, 0)
    elseif mode == "right" then
        tip:SetPoint("TOPLEFT", w.frame, "TOPRIGHT", 6, 0)
    else
        tip:SetPoint("BOTTOMRIGHT", row, "TOPRIGHT", 0, 2)
    end
end

function DM:ShowTooltip(w, row)
    local db = self:DB()
    if not db.breakdown.hover or w.homeShown or w.breakdownOpen or self.preview or w.editPreview then return end
    if not (row and row.src) then return end
    EnsureTip()
    tip.owner, tip.row = w, row
    local scale = tonumber(db.breakdown.scale) or 1
    tip:SetScale(max(0.5, min(2, scale)))
    local hr, hg, hb = DM:ColorOf(db.header.color)
    tip.head:SetVertexColor(hr, hg, hb, max(0.6, db.header.alpha or 1))
    if db.header.title.accent then tip.title:SetTextColor(T:Accent()) else tip.title:SetTextColor(DM:ColorOf(db.header.title.color)) end
    local target, why = DM:TargetOf(w, row.src)
    local y = -(TIP_HEAD + 2)
    local function Hide(list, from) for i = from, #list do list[i]:Hide() end end
    if not target then
        if tip.kill then tip.kill:Hide() end
        tip.title:SetFormattedText("%s", DM:SourceName(row.src))
        tip.msg:SetText(why or SECRET_MSG)
        tip.msg:Show()
        Hide(tip.rows, 1); Hide(tip.tRows, 1)
        tip.divider:Hide(); tip.tLabel:Hide()
        tip:SetHeight(TIP_HEAD + 40)
        AnchorTip(w, row)
        tip:Show()
        return
    end
    DM:TargetTitle(tip.title, target)
    tip.msg:Hide()
    -- death recap: killing blow line on top
    if not tip.kill then
        tip.kill = tip:CreateFontString(nil, "OVERLAY")
        DM:ApplyFont(tip.kill, nil, 10)
        tip.kill:SetJustifyH("LEFT")
        tip.kill:SetWordWrap(true)
        tip.kill:SetTextColor(1, 0.82, 0.3)
    end
    tip.kill:Hide()
    if target.recapID then
        tip.kill:ClearAllPoints()
        tip.kill:SetPoint("TOPLEFT", tip, "TOPLEFT", 6, y - 2)
        tip.kill:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -6, y - 2)
        if DM:KilledByText(tip.kill, target.recapID) then
            tip.kill:Show()
            y = y - (max(14, DM.Num(tip.kill:GetStringHeight(), 12)) + 6)
        end
    end
    local limit = db.breakdown.moreSpells and 15 or 8
    local entries, targets = DM:EntriesFor(target, limit)
    local tex = DM:Statusbar(db.breakdown.texture)
    for i, e in ipairs(entries) do
        local r = tip.rows[i] or NewEntryRow(tip)
        tip.rows[i] = r
        r:EnableMouse(false)
        LayoutEntryRow(r, TIP_ROW, 10, tex)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", tip, "TOPLEFT", 1, y)
        r:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -1, y)
        if not target.recapID and target.meter ~= MT.EnemyDamageTaken then e.color = { 0.2, 0.2, 0.2 } end
        PaintEntry(r, e)
        y = y - TIP_ROW - 1
    end
    Hide(tip.rows, #entries + 1)
    local tn = targets and #targets or 0
    tip.divider:SetShown(tn > 0)
    tip.tLabel:SetShown(tn > 0)
    if tn > 0 then
        y = y - 3
        tip.divider:ClearAllPoints()
        tip.divider:SetPoint("TOPLEFT", tip, "TOPLEFT", 5, y)
        tip.divider:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -5, y)
        tip.divider:SetHeight(1)
        y = y - 3
        tip.tLabel:ClearAllPoints()
        tip.tLabel:SetPoint("TOPLEFT", tip, "TOPLEFT", 5, y)
        y = y - 13
    end
    for i = 1, tn do
        local r = tip.tRows[i] or NewEntryRow(tip)
        tip.tRows[i] = r
        r:EnableMouse(false)
        LayoutEntryRow(r, TIP_ROW, 10, tex)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", tip, "TOPLEFT", 1, y)
        r:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -1, y)
        PaintEntry(r, targets[i])
        y = y - TIP_ROW - 1
    end
    Hide(tip.tRows, tn + 1)
    if #entries == 0 and tn == 0 then
        tip.msg:SetText(target.recapID and DM:NoRecapText() or GUI:Tr("No details yet."))
        tip.msg:Show()
        y = y - 30
    end
    tip:SetHeight(-y + 2)
    AnchorTip(w, row)
    tip:Show()
end

function DM:HideTooltip(row)
    if not tip then return end
    if row and tip.row ~= row then return end
    tip:Hide()
    tip.owner, tip.row = nil, nil
end

-- data refreshed while hovering: rebuild from the row's new source
function DM:RefreshTooltip(w)
    if not (tip and tip:IsShown() and tip.owner == w) then return end
    local row = tip.row
    if row and row:IsShown() and row:IsMouseOver() and row.src then
        self:ShowTooltip(w, row)
    else
        self:HideTooltip()
    end
end
