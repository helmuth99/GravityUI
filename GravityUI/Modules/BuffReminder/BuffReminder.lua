-------------------------------------------------------------------------------
-- GravityUI - Buff Reminder
--   * Reminders: icons for missing raid buffs, class auras / extras and
--     consumables. Left-click applies them out of combat (secure buttons),
--     middle-click hides one until the next loading screen. Never shown in
--     rested areas.
--   * Ready Check: my consumables next to Blizzard's ready check (v1 feature).
--   * Raid Status: food / flask / rune / weapon / durability / raid buffs of
--     every group member, with announce and whisper buttons (v1 feature).
--
-- Files: Data (tables) - BuffReminder (state, aura helpers, events) -
--        Collect (what is missing) - Icons (reminder bar) - ReadyCheck -
--        RaidStatus (+ addon comms) - Options.
--
-- Midnight rules (secret values):
--   * every aura read goes through pcall + issecretvalue; a secret field
--     means "unknown", never "missing";
--   * index scans of auras are only done while C_Secrets says auras are not
--     secret; in restricted moments only GetPlayerAuraBySpellID is used and a
--     miss is only trusted for spell IDs Blizzard keeps readable (raid buffs,
--     flasks, poisons, imbues);
--   * consumables that cannot be verified count as present (no false alarms
--     in combat / during a key).
--   * nothing is written onto Blizzard frames; per-frame state lives in our
--     own tables.
-------------------------------------------------------------------------------
local _, GUI = ...

local function Where(openWorld)
    return { open_world = openWorld, raid_mythic = true, raid_heroic = true, raid_normal_lfr = true,
             dungeon_mythic = true, dungeon_nonmythic = true, timewalking = true, delve = true, lair = true,
             scenario = true, in_combat = true }
end

-- WoW Forever: defaults of the keys only the classic catalogue (Data.lua) uses.
-- Retail: the table is returned untouched.
local function ForeverDefaults(d)
    if not GUI.isForever then return d end
    local function Put(t, k, v) if t[k] == nil then t[k] = v end end
    Put(d.raidbuffs.enabled, "spirit", true)
    Put(d.raidbuffs.enabled, "shadowprot", false)
    for k, v in pairs({ fv_blessing = true, fv_pala_aura = true, fv_rfury = false, fv_inner_fire = true,
                        fv_mage_armor = true, fv_demon_armor = true, fv_aspect = true, fv_trueshot = true,
                        fv_thorns = false }) do
        Put(d.auras.enabled, k, v)
    end
    for k, v in pairs({ mindnumbing = true, frostbrand = true, rockbiter = true }) do Put(d.specials.enabled, k, v) end
    Put(d.consumables.enabled, "elixir", true)
    Put(d.lastUsed, "elixir", 0)
    return d
end

local BR = GUI:NewModule("BuffReminder", {
    label = "Buff Reminder",
    desc  = "Missing buffs and consumables, ready check consumables and the raid status window.",
    key   = "buffreminder",
    order = 50,
    enabledByDefault = true,
    liveToggle = true,
    defaults = ForeverDefaults({
        reminders = {
            enabled = true,
            showUnder = 5,            -- minutes; 0 = only when expired
            showUnderPreKey = 40,     -- minutes, before a Mythic+ key starts
            tooltips = true,
            cursor = false,           -- important reminders follow the mouse
            cursorCombatOnly = false,
            combatHint = true,        -- "click to use is disabled in combat"
        },
        display = {
            size = 40, shape = "square", zoom = 0.07, crop = 10,
            grow = "CENTER", spacing = 8, strata = "MEDIUM", alpha = 1,
            border = { style = "pixel", size = 1, color = { 0, 0, 0, 1 } },
            name  = { show = true, font = "", outline = "global", size = 12, color = { 1, 1, 1, 1 }, anchor = "BOTTOM", x = 0, y = -5 },
            count = { show = true, font = "", outline = "global", size = 14, x = 0, y = 0 },
            glow  = { type = "none", colorMode = "default", color = { 1, 0.79, 0.14, 1 } },
        },
        raidbuffs = {
            enabled = { motw = true, bshout = true, fort = true, ai = true, bronze = true, sky = true },
            othersMissing = true,     -- I can cast it: remind when group members miss it
            iAmMissing = false,       -- someone else can cast it and I miss it
            request = true,           -- left-click on a buff I miss asks for it in chat
            requestText = "",         -- "" = "<spell> please!"; [spell] = spell name
        },
        auras = {
            enabled = { moonkin_form = false, symbiotic = true, battle_stance = true, berserk_stance = true,
                        def_stance = true, shadowform = true, devo_aura = true, bol = true, bof = true,
                        som = true, blistering_scales = true, bestow_weyrnstone = true, timelessness = true,
                        soulstone = false },
        },
        specials = {
            enabled = { deadly = true, amplifying = true, instant = true, wound = true,
                        numbing = true, atrophic = true, crippling = true,
                        rite_adj = true, rite_sanc = true,
                        flametongue = true, windfury = true, earthliving = true, tidecaller = true, tstrike = true,
                        es_orbit = true, ls_ws_orbit = true, shield_basic = true, es_ally = false,
                        pet = true, pet_passive = true, wrong_pet = true },
            demons = { felguard = true, imp = false, voidwalker = false, sayaad = false, felhunter = false },
        },
        consumables = {
            enabled = { flask = true, food = true, weapon_enchant = true, augment_rune = true, healthstone = true,
                        inky_black = true, coaches_whistle = true, runeforge = true },
            preferredFlask = "last",  -- "last" | flask key
            preferredFood = 0,        -- 0 = last used | item ID
            preferredWeapon = "last", -- "last" | weapon item key
            showWithoutItem = true,
            inkyZones = "",           -- comma separated map IDs
        },
        where = {
            raidbuffs = Where(false), auras = Where(true), consumables = Where(false),
            rogue = Where(true), paladin = Where(true), shaman = Where(true), pets = Where(true), warlock = Where(true),
        },
        sounds = { raidbuffs = "None", auras = "None", consumables = "None", rogue = "None",
                   paladin = "None", shaman = "None", pets = "None", warlock = "None" },
        readycheck = {
            enabled = true,
            attach = true,            -- sit on top of Blizzard's ready check window
            hideOnAnswer = true,      -- close together with Blizzard's window (after you answered)
            size = 36, spacing = 3,
            clickable = true,
            showTime = true, showCount = true, showMarks = true,
            expiring = 10,            -- minutes: orange glow below
            items = { food = true, flask = true, mh = true, oh = true, rune = true, healthstone = true,
                      damage = true, heal = true, vantus = true },
            time  = { font = "", outline = "global", size = 11, pos = "inside" },   -- inside | center | above | beside
            count = { font = "", outline = "global", size = 11 },
            lowMana = { enabled = true, threshold = 80, duration = 10, font = "", outline = "global", size = 48,
                        color = { 0, 0.82, 1, 1 } },   -- position: Edit Mode element "Low Mana Warning" (BR_LowMana)
        },
        raidstatus = {
            enabled = true,
            autoShow = "always",      -- always | leader | never
            hideDelay = 15,           -- seconds after the ready check (0 = keep open)
            hideOnPull = true,
            hideInCombat = true,
            scale = 1, rowHeight = 20, fontSize = 12, iconSpacing = 2,
            timer = { pos = "inside", font = "", outline = "global", size = 9 },   -- inside | center | beside
            sort = "group",           -- group | name | class | missing
            warnMinutes = 10,         -- food / flask below = warning color
            durabilityWarn = 30,      -- percent
            columns = { durability = true, food = true, flask = true, rune = true, weapon = true,
                        vantus = true, buffs = true },
            share = true,             -- send my durability / weapon state to group members (GravityUI)
            announce = "auto",        -- auto | raid | party | say
        },
        lastUsed = { flask = 0, food = 0, weapon = 0, damage = 0, heal = 0 },
    }),
})

local U = GUI.Utils
BR.U = U

local issecretvalue = issecretvalue or function() return false end
BR.issecretvalue = issecretvalue

function BR.DB() return GUI.db.profile.buffreminder end
local function DB() return GUI.db.profile.buffreminder end

-------------------------------------------------------------------------------
-- Small safe helpers
-------------------------------------------------------------------------------
local function Plain(v)
    if v == nil or issecretvalue(v) then return nil end
    return v
end
BR.Plain = Plain

function BR.Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
    if not ok then return nil end
    return a, b, c, d, e, f, g, h
end
local Call = BR.Call

function BR:Known(spellID)
    if not spellID then return false end
    if IsPlayerSpell and Call(IsPlayerSpell, spellID) then return true end
    if C_SpellBook and C_SpellBook.IsSpellKnownOrInSpellBook and Call(C_SpellBook.IsSpellKnownOrInSpellBook, spellID) then
        return true
    end
    if IsSpellKnown and Call(IsSpellKnown, spellID) then return true end
    return false
end

function BR:SpellName(id)
    return (C_Spell and Plain(Call(C_Spell.GetSpellName, id))) or ("Spell " .. tostring(id))
end

function BR:SpellIcon(id)
    return (C_Spell and Plain(Call(C_Spell.GetSpellTexture, id))) or 134400
end

function BR:ItemName(id)
    return (C_Item and Plain(Call(C_Item.GetItemNameByID, id))) or ("Item " .. tostring(id))
end

function BR:ItemIcon(id)
    return (C_Item and Plain(Call(C_Item.GetItemIconByID, id))) or 134400
end

function BR:ItemQuality(id)
    local fn = C_TradeSkillUI and C_TradeSkillUI.GetItemCraftedQualityByItemInfo
    local q = Plain(Call(fn, id))
    return type(q) == "number" and q > 0 and q or nil
end

-------------------------------------------------------------------------------
-- Player state
-------------------------------------------------------------------------------
BR.class = select(2, UnitClass("player"))
BR.dismissed = {}      -- [reminder key] = true until the next loading screen
BR.inCombat = false

function BR:UpdateSpec()
    if GUI.isForever then
        -- one spec per class: the class decides, the role is the group role
        self.specID = nil
        self.role = GUI.Compat.GetRole()
        return
    end
    local idx = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization and Call(C_SpecializationInfo.GetSpecialization))
        or Call(GetSpecialization)
    local id, role
    if idx then
        if C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo then
            local a, _, _, _, r = Call(C_SpecializationInfo.GetSpecializationInfo, idx)
            id, role = a, r
        end
        if not id then
            local a, _, _, _, r = Call(GetSpecializationInfo, idx)
            id, role = a, r
        end
    end
    self.specID = Plain(id)
    self.role = Plain(role) or (GetSpecializationRole and idx and Plain(Call(GetSpecializationRole, idx))) or nil
end

-------------------------------------------------------------------------------
-- Instance / content state
-------------------------------------------------------------------------------
BR.preKey = false
local preKeyInstance

local function ActiveKey()
    if GUI.isForever then return false end     -- no Mythic+ on WoW Forever
    return C_ChallengeMode and C_ChallengeMode.IsChallengeModeActive and Call(C_ChallengeMode.IsChallengeModeActive) and true or false
end

function BR:InstanceInfo()
    local name, itype, diff, _, maxP, _, _, instID, _, _, worldTier = Call(GetInstanceInfo)
    return Plain(name), Plain(itype) or "none", Plain(diff) or 0, Plain(maxP) or 0, Plain(instID) or 0, Plain(worldTier)
end

-- Mythic 0 / keystone lobby: from zoning in until the first pull
function BR:UpdatePreKey()
    local _, itype, diff, _, instID = self:InstanceInfo()
    local lobby = itype == "party" and (diff == 23 or (diff == 8 and not ActiveKey()))
    if lobby then
        if instID ~= preKeyInstance then
            preKeyInstance = instID
            self.preKey = true
        end
    else
        preKeyInstance = nil
        self.preKey = false
    end
end

local function Housing()
    if GUI.isForever then return false end     -- no housing on WoW Forever
    return C_Housing and C_Housing.IsInsideHouseOrPlot and Call(C_Housing.IsInsideHouseOrPlot) and true or false
end

-- which "Where to show" bucket the player is in (nil = PvP: always shown)
function BR:Bucket(P)
    local itype, diff = P.instanceType, P.difficulty
    if P.activeKey or (itype == "party" and (diff == 23 or diff == 8)) then return "dungeon_mythic" end
    if itype == "party" then
        if diff == 24 then return "timewalking" end
        return "dungeon_nonmythic"
    end
    if itype == "raid" then
        if diff == 33 or diff == 24 then return "timewalking" end
        if diff == 16 or diff == 233 then return "raid_mythic" end
        if diff == 15 or diff == 5 or diff == 6 then return "raid_heroic" end
        return "raid_normal_lfr"
    end
    if diff == 208 then return "delve" end
    if itype == "scenario" then
        if Housing() then return "open_world" end
        if P.worldTier then return "lair" end
        return "scenario"
    end
    if itype == "pvp" or itype == "arena" then return nil end
    return "open_world"
end

-------------------------------------------------------------------------------
-- Aura access (one cache per evaluation pass)
-------------------------------------------------------------------------------
function BR:AurasRestricted()
    if C_Secrets and C_Secrets.ShouldAurasBeSecret then
        local ok, v = pcall(C_Secrets.ShouldAurasBeSecret)
        if ok and not issecretvalue(v) then return v and true or false end
        return true
    end
    -- older clients: probe one index read
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", 1, "HELPFUL")
        if not ok then return true end
        if a and issecretvalue(a.spellId) then return true end
    end
    return false
end

-- spell IDs Blizzard keeps readable in restricted moments: a miss is real
local WHITELIST
local function Whitelist()
    if WHITELIST then return WHITELIST end
    local D = BR.Data
    WHITELIST = {}
    if GUI.isForever then return WHITELIST end  -- WoW Forever keeps none of them readable
    for _, b in ipairs(D.RAID_BUFFS) do for _, id in ipairs(b.auras) do WHITELIST[id] = true end end
    for id in pairs(D.FLASK_BUFFS) do WHITELIST[id] = true end
    for _, list in pairs(D.POISONS) do for _, p in ipairs(list) do WHITELIST[p.spell] = true end end
    for _, id in ipairs({ 474754, 369459, 20707, 389581, 383798 }) do WHITELIST[id] = true end
    return WHITELIST
end

local function ReadAura(a)
    if type(a) ~= "table" then return nil end
    local info = {}
    info.spellId = Plain(a.spellId)
    info.icon = Plain(a.icon)
    info.instance = Plain(a.auraInstanceID)
    local exp, dur = Plain(a.expirationTime), Plain(a.duration)
    if type(exp) == "number" and exp > 0 then
        info.exp = exp            -- kept: cached unit reads refresh rem from it
        info.rem = exp - GetTime()
        info.dur = (type(dur) == "number" and dur > 0) and dur or nil
    end
    info.source = Plain(a.sourceUnit)
    local name = Plain(a.name)
    if type(name) == "string" and name ~= "" then info.name = name end
    local mine = Plain(a.isFromPlayerOrPlayerPet)
    if mine ~= nil then info.mine = mine and true or false end
    return info
end
BR.ReadAura = ReadAura

local function ScanUnit(unit, filter)
    local byId, byIcon = {}, {}
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil end
    for i = 1, 80 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
        if not ok then return nil end
        if not a then break end
        local info = ReadAura(a)
        if info then
            if info.spellId then
                local old = byId[info.spellId]
                if not old or (info.rem or 1e9) > (old.rem or 1e9) then byId[info.spellId] = info end
            end
            if info.icon then
                local old = byIcon[info.icon]
                if not old or (info.rem or 1e9) > (old.rem or 1e9) then byIcon[info.icon] = info end
            end
        end
    end
    return { byId = byId, byIcon = byIcon }
end

-------------------------------------------------------------------------------
-- Group member aura reads, kept across passes (the player is read fresh
-- every pass). A raid used to be re-read completely (40 units, up to 80
-- index reads or one pcall per spell ID each) on every group UNIT_AURA;
-- now only the unit whose UNIT_AURA fired is read again. A unit's entry is
-- dropped on its UNIT_AURA, all of them on roster changes / zoning / when
-- the secret state flips, and after CACHE_AGE seconds (safety net: units
-- coming back into visibility). Timers (rem) of reused reads are refreshed
-- from the stored expiration time.
-------------------------------------------------------------------------------
local CACHE_AGE = 10
local UNKNOWN = {}               -- cached state nil ("cannot tell")
local WEAK_K = { __mode = "k" }
local unitCache = {}             -- [unit] = { t, remAt, scan, mine, sets = { [set] = state }, infos = { [set] = info } }
local cacheSecret                -- aurasSecret the cached reads were made with

local function RefreshRem(map, now)
    for _, info in pairs(map) do
        if info.exp then info.rem = info.exp - now end
    end
end

local function UnitEntry(unit, P)
    local secret = P.aurasSecret and true or false
    if cacheSecret ~= secret then
        wipe(unitCache)
        cacheSecret = secret
    end
    local now = GetTime()
    local e = unitCache[unit]
    if e and now - e.t > CACHE_AGE then e = nil end
    if not e then
        e = { t = now, remAt = now, sets = setmetatable({}, WEAK_K), infos = setmetatable({}, WEAK_K) }
        unitCache[unit] = e
    elseif e.remAt ~= now then
        e.remAt = now
        if e.scan then RefreshRem(e.scan.byId, now); RefreshRem(e.scan.byIcon, now) end
        if e.mine then RefreshRem(e.mine.byId, now) end
        RefreshRem(e.infos, now)
    end
    return e
end

-- full HELPFUL scan of a group member (false while auras are secret)
local function UnitScan(unit, P)
    local e = UnitEntry(unit, P)
    local scan = e.scan
    if scan == nil then
        scan = (not P.aurasSecret) and ScanUnit(unit, "HELPFUL") or false
        e.scan = scan
    end
    return scan
end

function BR:DropUnitAuras(unit)
    if unit then unitCache[unit] = nil else wipe(unitCache) end
end

-- start of an evaluation pass
local itemsScratch = {}          -- item counts of the pass (wiped, not rebuilt)
function BR:BeginPass()
    if GUI.isForever then self.role = GUI.Compat.GetRole() end   -- group role can change any time
    local P = {}
    P.inCombat = self.inCombat or InCombatLockdown() and true or false
    P.activeKey = ActiveKey()
    P.restricted = P.inCombat or P.activeKey
    P.aurasSecret = self:AurasRestricted()
    local _, itype, diff, maxP, instID, worldTier = self:InstanceInfo()
    P.instanceType, P.difficulty, P.maxPlayers, P.instanceID, P.worldTier = itype, diff, maxP, instID, worldTier
    P.inInstance = itype ~= "none" and not Housing()
    P.pvp = itype == "pvp" or itype == "arena"
    P.inGroup = IsInGroup() and true or false
    P.inRaid = IsInRaid() and true or false
    P.preKey = self.preKey and not P.activeKey
    P.bucket = self:Bucket(P)
    P.units, P.items = nil, wipe(itemsScratch)
    if not P.aurasSecret then P.player = ScanUnit("player", "HELPFUL") end
    self.pass = P
    return P
end

-- state, info for the first of `ids` on me (state nil = cannot tell)
function BR:PlayerAura(ids)
    local P = self.pass
    local scan = P and P.player
    for _, id in ipairs(ids) do
        if scan then
            local info = scan.byId[id]
            if info then return true, info end
        else
            local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
            if ok and a ~= nil then return true, ReadAura(a) or {} end
        end
    end
    if scan then return false end
    local wl = Whitelist()
    for _, id in ipairs(ids) do
        if not wl[id] then return nil end
    end
    return false
end

-- player aura by set (keys = spell IDs)
function BR:PlayerAuraSet(set)
    local P = self.pass
    if P and P.player then
        for id, info in pairs(P.player.byId) do
            if set[id] then return true, info end
        end
        return false
    end
    -- restricted: targeted lookups straight from the set (no temp list)
    local wl = Whitelist()
    local allReadable = true
    for id in pairs(set) do
        local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
        if ok and a ~= nil then return true, ReadAura(a) or {} end
        if not wl[id] then allReadable = false end
    end
    if allReadable then return false end
    return nil
end

-------------------------------------------------------------------------------
-- Vantus rune: the known buff IDs first; when they miss in a readable scan,
-- the buff name ("Vantus Rune: <boss>") is matched against the localized
-- prefix of the raid's vantus item name ("Vantus Rune: Shadow" -> "Vantus
-- Rune"). Covers new raids whose buff IDs are not in the table yet. Only
-- readable (non-secret) scans are matched; nothing is read in restricted
-- moments.
-------------------------------------------------------------------------------
local vantusPrefix = {}          -- [itemID] = localized prefix | false (no usable prefix)
local function VantusPrefix(itemID)
    local p = vantusPrefix[itemID]
    if p ~= nil then return p or nil end
    if not (C_Item and C_Item.GetItemNameByID) then return nil end
    local ok, name = pcall(C_Item.GetItemNameByID, itemID)
    name = ok and Plain(name) or nil
    if type(name) ~= "string" or name == "" then
        if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
        return nil                -- not loaded yet: asked again next pass
    end
    local a = name:find(":", 1, true)
    local b = name:find("\239\188\154", 1, true)      -- full-width colon (zhCN / zhTW)
    local cut = (a and b) and math.min(a, b) or a or b
    p = cut and name:sub(1, cut - 1):gsub("%s+$", "") or ""
    vantusPrefix[itemID] = (#p >= 4) and p or false
    return vantusPrefix[itemID] or nil
end

local function NameMatch(scan, prefix)
    if not (scan and prefix) then return nil end
    local n = #prefix
    for _, info in pairs(scan.byId) do
        if info.name and info.name:sub(1, n) == prefix then return info end
    end
    return nil
end

-- state, info of the vantus rune buff (unit nil = player; nil = cannot tell)
function BR:VantusAura(unit, items)
    local D = self.Data
    local state, info
    if unit then state, info = self:UnitAura(unit, nil, D.VANTUS_BUFFS)
    else state, info = self:PlayerAuraSet(D.VANTUS_BUFFS) end
    if state ~= false then return state, info end
    local P = self.pass
    items = items or (P and D.VANTUS_ITEMS[P.instanceID])
    if not (P and items and items[1]) then return state, info end
    local scan
    if not unit or UnitIsUnit(unit, "player") then scan = P.player
    elseif not P.aurasSecret then scan = UnitScan(unit, P) or nil end
    local hit = NameMatch(scan, VantusPrefix(items[1]))
    if hit then return true, hit end
    return state, info
end

-- player aura by icon (Well Fed); nil = cannot tell
function BR:PlayerAuraIcon(icon)
    local P = self.pass
    if not (P and P.player) then return nil end
    local info = P.player.byIcon[icon]
    if info then return true, info end
    return false
end

-- auras of a group member (state nil = unknown)
function BR:UnitAura(unit, ids, set)
    if UnitIsUnit(unit, "player") then
        if set then return self:PlayerAuraSet(set) end
        return self:PlayerAura(ids)
    end
    local P = self.pass
    local scan = UnitScan(unit, P)
    if scan then
        if set then
            for id, info in pairs(scan.byId) do if set[id] then return true, info end end
            return false
        end
        for _, id in ipairs(ids) do
            local info = scan.byId[id]
            if info then return true, info end
        end
        return false
    end
    -- restricted: targeted lookup for readable spell IDs where the client
    -- offers one; the outcome is cached per unit and set (see UnitEntry)
    local fn = C_UnitAuras and C_UnitAuras.GetUnitAuraBySpellID
    if not fn then return nil end
    local key = set or ids
    local e = UnitEntry(unit, P)
    local cached = e.sets[key]
    if cached ~= nil then
        if cached == UNKNOWN then return nil end
        return cached, e.infos[key]
    end
    local state, info = self:UnitAuraLookup(fn, unit, ids, set)
    if state == nil then e.sets[key] = UNKNOWN else e.sets[key] = state end
    e.infos[key] = info
    return state, info
end

function BR:UnitAuraLookup(fn, unit, ids, set)
    local wl = Whitelist()
    local allReadable = true
    if set then
        for id in pairs(set) do
            local ok, a = pcall(fn, unit, id, "HELPFUL")
            if ok and a ~= nil then return true, ReadAura(a) or {} end
            if not wl[id] then allReadable = false end
        end
    else
        for _, id in ipairs(ids) do
            local ok, a = pcall(fn, unit, id, "HELPFUL")
            if ok and a ~= nil then return true, ReadAura(a) or {} end
            if not wl[id] then allReadable = false end
        end
    end
    if allReadable then return false end
    return nil
end

-- is any aura in `set` mine on this unit? (nil = unknown)
function BR:MyAuraOn(unit, set)
    local P = self.pass
    local e = UnitEntry(unit, P)
    local scan = e.mine
    if scan == nil then
        scan = (not P.aurasSecret) and ScanUnit(unit, "HELPFUL|PLAYER") or false
        e.mine = scan
    end
    if not scan then return nil end
    for id, info in pairs(scan.byId) do
        if set[id] then return true, info end
    end
    return false
end

-- icon shown in my aura list (Well Fed / eating) on another unit
function BR:UnitAuraIcon(unit, icon)
    if UnitIsUnit(unit, "player") then return self:PlayerAuraIcon(icon) end
    local scan = UnitScan(unit, self.pass)
    if not scan then return nil end
    local info = scan.byIcon[icon]
    if info then return true, info end
    return false
end

-- shapeshift / stance bar: is a form with one of these spell IDs active? (nil = not on the bar)
function BR:FormState(set)
    local n = Plain(Call(GetNumShapeshiftForms)) or 0
    local found = nil
    for i = 1, n do
        local _, active, _, spellID = Call(GetShapeshiftFormInfo, i)
        spellID = Plain(spellID)
        if spellID and set[spellID] then
            if Plain(active) then return true end
            found = false
        end
    end
    return found
end

-------------------------------------------------------------------------------
-- WoW Forever: spell ranks
--   A buff family (Data.lua) lists every rank and group version (auraSet)
--   and the spells whose names cover all of them (names). The ID set is read
--   from the pass scan; the name lookup also finds ranks / NPC casts the list
--   misses. Secret or not yet loaded names = unknown, never 'missing'.
-------------------------------------------------------------------------------
local spellNames = {}
local function FamilyName(id)
    local n = spellNames[id]
    if n then return n end
    n = C_Spell and Plain(Call(C_Spell.GetSpellName, id))
    if type(n) ~= "string" or n == "" then return nil end
    spellNames[id] = n
    return n
end

-- highest known spell of a rank list (lowest rank first), nil = none known
function BR:HighestKnown(list)
    if not list then return nil end
    for i = #list, 1, -1 do
        if self:Known(list[i]) then return list[i] end
    end
    return nil
end

-- state, info of a family on a unit (state nil = cannot tell)
function BR:FamilyAura(unit, fam)
    local P = self.pass
    local scan
    if UnitIsUnit(unit, "player") then
        scan = P and P.player
    elseif P then
        scan = UnitScan(unit, P)
    end
    if scan then
        for id, info in pairs(scan.byId) do
            if fam.auraSet[id] then return true, info end
        end
    end
    local byName = C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName
    if not (byName and fam.names) then
        if scan then return false end
        return nil
    end
    local complete = true
    for _, id in ipairs(fam.names) do
        local name = FamilyName(id)
        if name then
            local ok, a = pcall(byName, unit, name, "HELPFUL")
            if not ok or issecretvalue(a) then return nil end
            if a then return true, ReadAura(a) or {} end
        else
            complete = false
        end
    end
    if not complete then return nil end
    return false
end

-- Well Fed on a unit: the food icon, the 'Well Fed' name or a food buff
-- with its own name (state nil = cannot tell)
function BR:FvWellFed(unit)
    local D = self.Data
    local s, info = self:UnitAuraIcon(unit, D.WELL_FED_ICON)
    if s then return true, info end
    local s2, info2 = self:FamilyAura(unit, D.WELL_FED_FAMILY)
    if s2 then return true, info2 end
    if s == nil or s2 == nil then return nil end
    return false
end

-------------------------------------------------------------------------------
-- Group
-------------------------------------------------------------------------------
-- list of { unit, class, role, self } for every group member (me included);
-- one list and its entry tables are reused pass after pass (no 40 tables +
-- closure per pass)
local unitList, unitPool = {}, {}
local function AddUnit(unit)
    if not UnitExists(unit) then return end
    local _, class = UnitClass(unit)
    local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
    local n = #unitList + 1
    local e = unitPool[n]
    if not e then
        e = {}
        unitPool[n] = e
    end
    e.unit, e.class, e.role, e.isPlayer = unit, Plain(class), Plain(role), UnitIsUnit(unit, "player")
    unitList[n] = e
end

function BR:Units()
    local P = self.pass
    if P and P.units then return P.units end
    wipe(unitList)
    if IsInRaid() then
        for i = 1, (GetNumGroupMembers() or 0) do AddUnit("raid" .. i) end
    else
        AddUnit("player")
        for i = 1, (GetNumSubgroupMembers() or 0) do AddUnit("party" .. i) end
    end
    if P then P.units = unitList end
    return unitList
end

-- connected, alive player
function BR:UnitValid(unit)
    if not UnitExists(unit) then return false end
    if not Plain(UnitIsPlayer(unit)) then return false end
    if UnitIsConnected and Plain(UnitIsConnected(unit)) == false then return false end
    if Plain(UnitIsDeadOrGhost(unit)) then return false end
    return true
end

function BR:UnitInRange(unit)
    if UnitIsUnit(unit, "player") then return true end
    if UnitInRange then
        local ok, inRange, checked = pcall(UnitInRange, unit)
        if ok and not issecretvalue(inRange) and not issecretvalue(checked) and checked then
            return inRange and true or false
        end
    end
    if UnitIsVisible then
        local v = Call(UnitIsVisible, unit)
        if v ~= nil and not issecretvalue(v) then return v and true or false end
    end
    return true
end

-- does this unit profit from a filtered raid buff?
function BR:Benefits(entry, kind)
    if not kind then return true end
    local D = self.Data
    if entry.isPlayer and self.specID then return D.BENEFIT_SPECS[kind][self.specID] and true or false end
    local class = entry.class
    if not class then return true end
    if not D.BENEFIT_CLASSES[kind][class] then return false end
    local ex = D.BENEFIT_ROLE_EXCLUDE[kind][class]
    local role = entry.isPlayer and self.role or entry.role
    if ex and role and ex[role] then return false end
    return true
end

function BR:ClassInGroup(class, validOnly, rangeOnly)
    for _, e in ipairs(self:Units()) do
        if e.class == class and not e.isPlayer then
            if (not validOnly or self:UnitValid(e.unit)) and (not rangeOnly or self:UnitInRange(e.unit)) then return true end
        end
    end
    return false
end

-------------------------------------------------------------------------------
-- Thresholds ("Show below")
-------------------------------------------------------------------------------
function BR:Threshold()
    local r = DB().reminders
    local P = self.pass
    return ((P and P.preKey) and r.showUnderPreKey or r.showUnder or 0) * 60
end

-- rem / dur in seconds; true when the aura is about to run out
function BR:Under(rem, dur)
    local P = self.pass
    if not rem or (P and (P.inCombat or P.activeKey)) then return false end
    local thr = self:Threshold()
    if thr <= 0 then return false end
    if dur and dur > 0 and dur < thr then return false end      -- short buffs never remind early
    -- WoW Forever: many buffs last exactly 5 min (= the default threshold)
    if GUI.isForever and dur and dur > 0 and dur <= thr then return false end
    if rem < thr then return true end
    local wake = rem - thr
    if not self.nextExpiry or wake < self.nextExpiry then self.nextExpiry = wake end
    return false
end

-------------------------------------------------------------------------------
-- Where to show / sounds
-------------------------------------------------------------------------------
function BR:ShowCategory(cat)
    local w = DB().where[cat]
    if type(w) ~= "table" then return true end
    local P = self.pass
    if P.inCombat and w.in_combat == false then return false end
    if P.bucket and w[P.bucket] == false then return false end
    return true
end

function BR:PlayCategorySound(cat)
    local name = DB().sounds[cat]
    local path = name and GUI.Media:Sound(name)
    if path then PlaySoundFile(path, "Master") end
end

-------------------------------------------------------------------------------
-- Items / bags
-------------------------------------------------------------------------------
function BR:ItemCount(id)
    local P = self.pass
    local c = P and P.items[id]
    if c then return c end
    c = (C_Item and Plain(Call(C_Item.GetItemCount, id))) or 0
    if P then P.items[id] = c end
    return c
end

function BR:FirstOwned(list)
    for _, id in ipairs(list) do
        if self:ItemCount(id) > 0 then return id end
    end
    return nil
end

-- last used consumables: compare bag counts against the previous snapshot
local snapshot
local function Watched()
    local D = BR.Data
    local w = {}
    for _, f in ipairs(D.FLASKS) do for _, id in ipairs(f.items) do w[id] = "flask" end end
    for _, id in ipairs(D.FOODS) do w[id] = "food" end
    for id in pairs(D.WEAPON_ITEM_SET) do w[id] = "weapon" end
    for _, id in ipairs(D.DAMAGE_POTIONS) do w[id] = "damage" end
    for _, id in ipairs(D.MANA_POTIONS) do w[id] = "damage" end
    for _, id in ipairs(D.HEAL_POTIONS) do w[id] = "heal" end
    for _, id in ipairs(D.ELIXIR_ITEMS or {}) do w[id] = "elixir" end   -- WoW Forever only
    return w
end
local watched, watchedIDs
local spare = {}

function BR:SnapshotBags(compare)
    if not watched then
        watched, watchedIDs = Watched(), {}
        for id in pairs(watched) do watchedIDs[#watchedIDs + 1] = id end
    end
    -- two buffers swap roles: no new table per bag update
    local now = spare
    wipe(now)
    local GetCount = C_Item and C_Item.GetItemCount
    for i = 1, #watchedIDs do
        local id = watchedIDs[i]
        -- (plain item IDs: the call cannot fail, no pcall per item)
        now[id] = (GetCount and Plain(GetCount(id))) or 0
    end
    if compare and snapshot then
        local last = DB().lastUsed
        for id, n in pairs(now) do
            if n < (snapshot[id] or 0) then last[watched[id]] = id end
        end
    end
    spare = snapshot or {}
    snapshot = now
end

-------------------------------------------------------------------------------
-- Chat helpers (requests, announces, whispers)
-------------------------------------------------------------------------------
local SendChat = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage

function BR:GroupChannel()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return nil
end

function BR:Chat(msg, channel, target)
    if not msg or msg == "" or not channel then return false end
    local ok = pcall(SendChat, msg, channel, nil, target)
    return ok
end

local requestThrottle = {}
function BR:RequestBuff(key, spellName)
    if not DB().raidbuffs.request then return end
    local now = GetTime()
    if requestThrottle[key] and now - requestThrottle[key] < 10 then return end
    local channel = self:GroupChannel()
    if not channel then return end
    requestThrottle[key] = now
    local custom = U.Trim(DB().raidbuffs.requestText or "")
    local msg
    if custom ~= "" and custom:lower():find("[spell]", 1, true) then
        msg = custom:gsub("%[[Ss][Pp][Ee][Ll][Ll]%]", function() return spellName end)
    else
        msg = spellName .. " please!"
    end
    self:Chat(msg:sub(1, 255), channel)
end

-------------------------------------------------------------------------------
-- Refresh scheduling
-------------------------------------------------------------------------------
local expiryTimer, ticker = nil, nil
local refreshTimer, refreshDue = nil, nil

local function RunRefresh()
    refreshTimer, refreshDue = nil, nil
    if not BR:IsEnabled() then return end
    -- WoW Forever dual-spec switch: no spell queries now (OnTalentSwapDone refreshes)
    if GUI.Compat.IsTalentSwapping() then return end
    BR:Refresh()
end

-- one pending refresh; a request due earlier than the pending one moves it
-- forward (a slow group request never delays a player aura change), later
-- requests ride along
function BR:RequestRefresh(delay)
    if not self:IsEnabled() then return end
    delay = delay or 0.2
    local due = GetTime() + delay
    if refreshDue and refreshDue <= due + 0.01 then return end
    if refreshTimer then refreshTimer:Cancel() end
    refreshDue = due
    refreshTimer = C_Timer.NewTimer(delay, RunRefresh)
end

function BR:Refresh()
    if not GUI.db then return end
    local list = (self.Collect and self:Collect()) or {}
    if self.RenderReminders then self:RenderReminders(list) end
    if expiryTimer then expiryTimer:Cancel(); expiryTimer = nil end
    if self.nextExpiry then
        expiryTimer = C_Timer.NewTimer(math.max(1, self.nextExpiry + 0.5), function()
            expiryTimer = nil
            BR:RequestRefresh(0)
        end)
    end
    self:SyncWatchers()
end

-- what the last pass needs: the 20 s safety ticker (range changes of group
-- members) and SPELL_UPDATE_COOLDOWN (soulstone) only run while used
local cooldownOn = false
local OnSimple
local function OnTicker() BR:RequestRefresh(0) end
function BR:SyncWatchers()
    local on = self:IsEnabled()
    local wantTicker = on and self.groupAuraWatch and IsInGroup()
    if wantTicker and not ticker then
        ticker = C_Timer.NewTicker(20, OnTicker)
    elseif not wantTicker and ticker then
        ticker:Cancel(); ticker = nil
    end
    local wantCd = (on and self.cooldownWatch) and true or false
    if wantCd ~= cooldownOn and OnSimple then
        cooldownOn = wantCd
        if wantCd then GUI:RegisterEvent("SPELL_UPDATE_COOLDOWN", self, OnSimple)
        else GUI:UnregisterEvent("SPELL_UPDATE_COOLDOWN", self) end
    end
end

-- everything visual follows the settings (options / Edit Mode / profile)
function BR:Apply()
    if not self:IsEnabled() then return end
    if self.StyleReminders then self:StyleReminders() end
    if self.ApplyReadyCheck then self:ApplyReadyCheck() end
    if self.ApplyRaidStatus then self:ApplyRaidStatus() end
    self:Refresh()
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local E = {}
BR.E = E
local lastDismount = 0
BR.groupAuraWatch = false   -- set by Collect when group auras matter

function E.PLAYER_ENTERING_WORLD()
    wipe(BR.dismissed)
    BR:DropUnitAuras()
    BR:WatchGroupAuras()
    BR.inCombat = InCombatLockdown() and true or false
    BR:UpdateSpec()
    BR:UpdatePreKey()
    BR:RequestRefresh(0.5)
    C_Timer.After(2, function() if BR:IsEnabled() then BR:UpdatePreKey(); BR:RequestRefresh(0) end end)
end

function E.ZONE_CHANGED_NEW_AREA()
    BR:UpdatePreKey()
    BR:RequestRefresh(0.5)
end

function E.PLAYER_REGEN_DISABLED()
    BR.inCombat = true
    BR.preKey = false
    if BR.EnterCombat then BR:EnterCombat() end
    BR:RequestRefresh(0)
end

function E.PLAYER_REGEN_ENABLED()
    BR.inCombat = false
    if BR.LeaveCombat then BR:LeaveCombat() end
    BR:RequestRefresh(0.3)
end

function E.ENCOUNTER_START()
    BR.inCombat = true
    BR.preKey = false
    BR:RequestRefresh(0)
end

function E.ENCOUNTER_END()
    BR.inCombat = InCombatLockdown() and true or false
    BR:RequestRefresh(0.5)
end

function E.CHALLENGE_MODE_START()
    BR.preKey = false
    BR:RequestRefresh(0.5)
end

function E.SPELLS_CHANGED() BR:UpdateSpec(); BR:RequestRefresh(0.5) end
E.PLAYER_SPECIALIZATION_CHANGED = E.SPELLS_CHANGED
E.PLAYER_TALENT_UPDATE = E.SPELLS_CHANGED
E.TRAIT_CONFIG_UPDATED = E.SPELLS_CHANGED

function E.BAG_UPDATE_DELAYED()
    BR:SnapshotBags(true)
    BR:RequestRefresh(0.3)
    if BR.UpdateReadyCheckFrame then BR:UpdateReadyCheckFrame() end
end

function E.PLAYER_MOUNT_DISPLAY_CHANGED()
    if not IsMounted() then
        lastDismount = GetTime()
        C_Timer.After(2.1, function() BR:RequestRefresh(0) end)
    end
    BR:RequestRefresh(0.2)
end

function BR:RecentlyDismounted() return GetTime() - lastDismount < 2 end

-- group unit tokens (lookup instead of two pattern finds per event)
local GROUP_UNITS = {}
for i = 1, 4 do GROUP_UNITS["party" .. i] = true end
for i = 1, 40 do GROUP_UNITS["raid" .. i] = true end
BR.GROUP_UNITS = GROUP_UNITS

-- Combat: auras of others come through targeted lookups (one pcall per
-- spell ID); a raid's aura churn is coalesced to one pass per 1.5 s there
-- (only the changed units are read again, see UnitEntry)
local GROUP_DELAY, GROUP_DELAY_COMBAT = 0.4, 1.5

function E.UNIT_AURA(unit)
    if unit == "player" then
        unitCache.player = nil
        BR:RequestRefresh(0.2)
        if BR.UpdateReadyCheckFrame then BR:UpdateReadyCheckFrame(true) end
    elseif type(unit) ~= "string" or issecretvalue(unit) or not GROUP_UNITS[unit] then
        return      -- nameplates / target / boss units: nothing here reads them
    else
        unitCache[unit] = nil
        if BR.groupAuraWatch then
            BR:RequestRefresh(BR.inCombat and GROUP_DELAY_COMBAT or GROUP_DELAY)
        end
    end
    if BR.RaidStatusAura then BR:RaidStatusAura(unit) end
end

function E.READY_CHECK(...)
    if BR.OnReadyCheck then BR:OnReadyCheck(...) end
end
function E.READY_CHECK_CONFIRM(...)
    if BR.OnReadyCheckConfirm then BR:OnReadyCheckConfirm(...) end
end
function E.READY_CHECK_FINISHED(...)
    if BR.OnReadyCheckFinished then BR:OnReadyCheckFinished(...) end
end

local SIMPLE = {
    "PLAYER_UPDATE_RESTING", "PLAYER_LEVEL_CHANGED", "GROUP_ROSTER_UPDATE",
    "WEAPON_ENCHANT_CHANGED", "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PET_BAR_UPDATE", "UPDATE_SHAPESHIFT_FORM",
    "UPDATE_SHAPESHIFT_FORMS", "CHALLENGE_MODE_COMPLETED", "CHALLENGE_MODE_RESET", "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW",
    "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", "PLAYER_MAP_CHANGED", "GROUP_JOINED", "GROUP_LEFT",
}
-- player-only unit events: registered for "player" (the engine filters, no
-- dispatch for every other unit)
local PLAYER_UNIT = { "UNIT_INVENTORY_CHANGED", "UNIT_PET", "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE" }
-- WoW Forever: roles come from the group role
if GUI.isForever then SIMPLE[#SIMPLE + 1] = "PLAYER_ROLES_ASSIGNED" end

-- SPELL_UPDATE_COOLDOWN: registered by SyncWatchers while cooldownWatch is set
function OnSimple(_, event, unit)
    if (event == "UNIT_INVENTORY_CHANGED" or event == "UNIT_PET" or event == "UNIT_ENTERED_VEHICLE"
        or event == "UNIT_EXITED_VEHICLE") and unit ~= "player" then return end
    if event == "SPELL_UPDATE_COOLDOWN" and not BR.cooldownWatch then return end
    if event == "GROUP_ROSTER_UPDATE" or event == "GROUP_JOINED" or event == "GROUP_LEFT" then
        -- tokens may point at other people now
        BR:DropUnitAuras()
        BR:WatchGroupAuras()
    end
    if event == "GROUP_ROSTER_UPDATE" and BR.RaidStatusRoster then BR:RaidStatusRoster() end
    BR:RequestRefresh(0.4)
    if (event == "UNIT_INVENTORY_CHANGED" or event == "WEAPON_ENCHANT_CHANGED") and BR.UpdateReadyCheckFrame then
        BR:UpdateReadyCheckFrame(true)
    end
end

-- unknown events (renamed by a patch) are skipped instead of erroring
local function Valid(event)
    if C_EventUtils and C_EventUtils.IsEventValid then
        local ok, v = pcall(C_EventUtils.IsEventValid, event)
        return ok and v and true or false
    end
    return true
end

-- UNIT_AURA: own frames, two units each (RegisterUnitEvent filters per
-- frame), for the player and the current group tokens only - nameplate /
-- target / boss aura events never reach this module
local auraWatchers = {}
local auraSig
local auraUnits = {}

local function OnUnitAura(_, _, unit)
    E.UNIT_AURA(unit)
end

function BR:WatchGroupAuras()
    wipe(auraUnits)
    auraUnits[1] = "player"
    if IsInRaid() then
        for i = 1, (GetNumGroupMembers() or 0) do auraUnits[#auraUnits + 1] = "raid" .. i end
    elseif IsInGroup() then
        for i = 1, (GetNumSubgroupMembers() or 0) do auraUnits[#auraUnits + 1] = "party" .. i end
    end
    local sig = #auraUnits .. (IsInRaid() and "r" or "p")
    if sig == auraSig then return end
    auraSig = sig
    local n = 0
    for i = 1, #auraUnits, 2 do
        n = n + 1
        local f = auraWatchers[n]
        if not f then
            f = CreateFrame("Frame")
            f:SetScript("OnEvent", OnUnitAura)
            auraWatchers[n] = f
        end
        f:UnregisterAllEvents()
        if auraUnits[i + 1] then
            f:RegisterUnitEvent("UNIT_AURA", auraUnits[i], auraUnits[i + 1])
        else
            f:RegisterUnitEvent("UNIT_AURA", auraUnits[i])
        end
    end
    for i = n + 1, #auraWatchers do auraWatchers[i]:UnregisterAllEvents() end
end

function BR:UnwatchGroupAuras()
    auraSig = nil
    for _, f in ipairs(auraWatchers) do f:UnregisterAllEvents() end
end

-- one shared dispatcher for the E handlers (was a wrapper closure per event)
local function OnE(_, event, ...)
    local f = E[event]
    if f then f(...) end
end

function BR:RegisterAll()
    for ev, fn in pairs(E) do
        if type(fn) == "function" and ev ~= "UNIT_AURA" and ev:match("^[A-Z_]+$") and Valid(ev) then
            GUI:RegisterEvent(ev, self, OnE)
        end
    end
    for _, ev in ipairs(SIMPLE) do
        if not E[ev] and Valid(ev) then GUI:RegisterEvent(ev, self, OnSimple) end
    end
    for _, ev in ipairs(PLAYER_UNIT) do
        if Valid(ev) then GUI:RegisterUnitEvent(ev, self, OnSimple, "player") end
    end
    self:WatchGroupAuras()
end

-------------------------------------------------------------------------------
-- Timer texts (raid status cells + ready check slots share one option set:
--   pos = "inside" (bottom, on a dark strip) | "center" | "beside" | "above")
-------------------------------------------------------------------------------
local probe
function BR:TimerWidth(cfg)
    if not probe then
        probe = UIParent:CreateFontString(nil, "OVERLAY")
        GUI.Theme:ApplyFont(probe, 10, "OUTLINE")
        probe:Hide()
    end
    GUI.Theme:ApplyTextFont(probe, cfg, cfg.size, "OUTLINE")
    probe:SetText("59m")
    return math.ceil(probe:GetUnboundedStringWidth() or 18) + 4
end

-- dark gradient strip at the bottom of an icon (contrast for inside timers)
function BR:NewShade(parent, icon)
    local t = parent:CreateTexture(nil, "ARTWORK", nil, 3)
    t:SetTexture(GUI.Media.tex.white)
    t:SetPoint("BOTTOMLEFT", icon, "BOTTOMLEFT")
    t:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT")
    if t.SetGradient and CreateColor then
        pcall(t.SetGradient, t, "VERTICAL", CreateColor(0, 0, 0, 0.85), CreateColor(0, 0, 0, 0))
    else
        t:SetVertexColor(0, 0, 0, 0.6)
    end
    t:Hide()
    return t
end

-- font + position of one timer text; shown = there is a time to show
function BR:StyleTimer(fs, shade, icon, cfg, iconH, shown)
    GUI.Theme:ApplyTextFont(fs, cfg, cfg.size, "OUTLINE")
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetShadowOffset(1, -1)
    fs:ClearAllPoints()
    local pos = cfg.pos or "inside"
    if pos == "center" then
        fs:SetPoint("CENTER", icon, "CENTER", 0, 0)
    elseif pos == "beside" then
        fs:SetPoint("LEFT", icon, "RIGHT", 2, 0)
    elseif pos == "above" then
        fs:SetPoint("BOTTOM", icon, "TOP", 0, 2)
    else
        fs:SetPoint("BOTTOM", icon, "BOTTOM", 0, 1)
    end
    if shade then
        shade:SetHeight(math.max(4, math.floor((iconH or 20) * 0.5)))
        shade:SetShown(shown and pos == "inside")
    end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
function BR:OnInitialize()
    self:UpdateSpec()
end

function BR:OnEnable()
    self:UpdateSpec()
    self:UpdatePreKey()
    if self.SetupReminders then self:SetupReminders() end
    if self.SetupReadyCheck then self:SetupReadyCheck() end
    if self.SetupRaidStatus then self:SetupRaidStatus() end
    self:RegisterAll()
    C_Timer.After(1, function() if BR:IsEnabled() then BR:SnapshotBags(false) end end)
    self:Apply()
end

function BR:OnDisable()
    GUI:UnregisterAllEvents(self)
    GUI:UnregisterAllUnitEvents(self)
    self:UnwatchGroupAuras()
    self:DropUnitAuras()
    cooldownOn = false
    if refreshTimer then refreshTimer:Cancel(); refreshTimer, refreshDue = nil, nil end
    if self.TeardownRaidStatus then self:TeardownRaidStatus() end
    if ticker then ticker:Cancel(); ticker = nil end
    if expiryTimer then expiryTimer:Cancel(); expiryTimer = nil end
    if self.HideReminders then self:HideReminders() end
    if self.HideReadyCheck then self:HideReadyCheck() end
    if self.HideRaidStatus then self:HideRaidStatus() end
    -- no empty Edit Mode boxes for a disabled module
    if self.READYCHECK_MOVER then GUI:SetMoverEnabled(self.READYCHECK_MOVER, false) end
    if self.RAIDSTATUS_MOVER then GUI:SetMoverEnabled(self.RAIDSTATUS_MOVER, false) end
    if self.LOWMANA_MOVER then GUI:SetMoverEnabled(self.LOWMANA_MOVER, false) end
    if self.HideLowMana then self:HideLowMana() end
end

function BR:OnProfileChanged()
    self:Apply()
end

-- WoW Forever: one full pass once a dual-spec switch has settled
if GUI.isForever then
    GUI.Compat.OnTalentSwapDone(function()
        if BR:IsEnabled() then BR:UpdateSpec(); BR:RequestRefresh(0) end
    end)
end

GUI:On("PROFILE_SECTION_RESET", BR, function(_, _, key)
    if key == "buffreminder" and BR:IsEnabled() then BR:Apply() end
end)
GUI:On("UNLOCK_CHANGED", BR, function()
    if BR:IsEnabled() then BR:Apply() end
end)
GUI:On("EDITMODE_FILTER_CHANGED", BR, function()
    if BR:IsEnabled() and BR.UpdateLowManaPreview then BR:UpdateLowManaPreview() end
end)
GUI:On("THEME_CHANGED", BR, function()
    if BR:IsEnabled() then BR:Apply() end
end)
GUI:On("COLORS_CHANGED", BR, function()
    if BR:IsEnabled() and BR.RenderRaidStatus then BR:RenderRaidStatus() end
end)
