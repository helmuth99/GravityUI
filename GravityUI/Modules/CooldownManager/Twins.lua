-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: item twins (Retail 12.2 only)
--
-- On 12.2 Blizzard's Cooldown Manager items refuse every call from addon code
-- while cooldowns / auras are secret (instanced combat, and from the first
-- frame after a /reload inside one): they can be neither placed nor skinned
-- nor read there. Each item of the three icon viewers gets a twin instead: a
-- frame of ours with the item's anatomy (Icon, Cooldown, OutOfRange,
-- ChargeCount.Current or Applications.Applications), one per viewer +
-- cooldownID. The reanchor pass takes the twin wherever it took the item
-- (identity, routing, layout, skin, glows, keybinds: CDM:TwinFrames). The
-- items stay where Blizzard lays them out, inside viewers held at alpha 0
-- (never hidden: items only get their events while the viewer is shown).
--
-- Blizzard's item keeps deciding everything. Every write it makes to its own
-- parts is replayed on the twin's parts by a post-hook on that part. A hook
-- only reads its arguments and the item's plain Lua fields; engine methods of
-- an item are only called while GUI.Compat.CanAccess(item) says so (the
-- first paint of a twin, Prime). Values addon code may not pass on (12.2):
--   secret cooldown times  -> the game's duration object for the source
--                             Blizzard chose (spell cooldown, charges, totem
--                             slot), asked for the record's spell; a secret
--                             aura time (no object for it) is drawn by the
--                             game in an engine aura container slot over the
--                             twin ("The aura timer" below)
--   secret desaturation    -> Blizzard's own rule from its plain source flags
--                             and the spell's plain isActive / isOnGCD
--   secret "count shown"   -> the count through C_StringUtil.TruncateWhenZero
-- Proc glows: the alert manager hooks (Viewers.lua) hand the item here; the
-- glow runs on its twin (the item's alert frame is restricted too).
-- Tracked Bars: TB.Bind122 / TB.Unbind122 below feed TrackingBars.lua's own
-- StatusBars the same way (hooks on the bar item's parts; secret aura times
-- through an engine slot's SetDurationBar / SetDurationText).
--
-- Rules: no fields on Blizzard frames (weak tables below), hooksecurefunc
-- only, issecretvalue before every test of a value read off an item.
--
-- 12.2 (PTR 71601): Blizzard removed the access restrictions of the item
-- templates, so CanAccess(item) may answer true in combat too. The twins stay
-- until that is tested in game; the first paint off an answering item
-- (PrimeFromItem) handles the secret parts the way PrimeOwn does.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
if not GUI.is122 then return end            -- live 12.1 / WoW Forever: nothing below exists
CDM.broken = true

local U = GUI.Utils
local issecretvalue = CDM.issecretvalue
local ID = CDM.ID
local CanAccess = GUI.Compat.CanAccess
local pcall, type, ipairs, pairs = pcall, type, ipairs, pairs

-------------------------------------------------------------------------------
-- State (twins are permanent frames of ours; Blizzard frames only as weak keys)
-------------------------------------------------------------------------------
local twinByCd    = {}                                   -- viewer name -> { [cooldownID] = twin }
local rec         = {}                                   -- twin -> { viewer, family, seen, gone, primeOwed, countSecret }
local twinOf      = U.WeakTable()                        -- item -> twin
local srcOf       = setmetatable({}, { __mode = "kv" })  -- twin -> item
local boundCd     = U.WeakTable()                        -- item -> cooldownID bound (false = none)
local itemViewer  = U.WeakTable()                        -- item -> viewer name (from the pass)
local procItem    = U.WeakTable()                        -- item -> its spell alert is shown
local hookedParts = U.WeakTable()                        -- part -> { [method] = true }
local hookedItems = U.WeakTable()                        -- item -> every forwarder installed

-------------------------------------------------------------------------------
-- Reads off Blizzard tables (pcall'd; secret values handed back as they are)
-------------------------------------------------------------------------------
local function GetField(t, k) return t[k] end

local function Field(t, k)
    if t == nil then return nil end
    local ok, v = pcall(GetField, t, k)
    if ok then return v end
    return nil
end

-- plain value or nil
local function Plain(t, k)
    local v = Field(t, k)
    if issecretvalue(v) then return nil end
    return v
end

local function Flag(t, k) return Plain(t, k) == true end

local function Record(item)
    local ci = Plain(item, "cooldownInfo")
    return type(ci) == "table" and ci or nil
end

-- the spell Blizzard asks for (its GetSpellID / GetSpellChargeInfo order),
-- plain ids only; else the clean id the pass resolved for the twin
local CD_KEYS     = { "overrideTooltipSpellID", "overrideSpellID", "spellID" }
local CHARGE_KEYS = { "overrideSpellID", "spellID" }

local function RecordSpell(item, tw, keys)
    local ci = (item and Record(item)) or (tw and tw.cooldownInfo)
    if type(ci) == "table" then
        for _, k in ipairs(keys) do
            local v = ID(Plain(ci, k))
            if v then return v end
        end
    end
    local d = tw and CDM:PeekFD(tw)
    return d and d.sid or nil
end

-------------------------------------------------------------------------------
-- Duration objects (the game's own timers: secret-safe on our widgets)
-------------------------------------------------------------------------------
local function SafeObj(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, obj = pcall(fn, ...)
    if not ok or issecretvalue(obj) or type(obj) == "nil" then return nil end
    return obj
end

local function TotemDuration(item)
    local td = Plain(item, "totemData")
    if type(td) ~= "table" then return nil end
    local slot = Plain(td, "slot")
    if type(slot) ~= "number" then return nil end
    return SafeObj(GetTotemDuration, slot)
end

local function AuraDuration(item)
    local id = Field(item, "auraInstanceID")
    if not issecretvalue(id) and id == nil then return nil end
    local unit = Plain(item, "auraDataUnit")
    if type(unit) ~= "string" then unit = "player" end
    local A = C_UnitAuras
    return A and SafeObj(A.GetAuraDuration, unit, id) or nil
end

-- timer for the source the item shows; 2nd return: the source is an aura
local function SourceTimer(item, tw, family)
    if family == "buff" then
        return TotemDuration(item) or AuraDuration(item), true
    end
    if Flag(item, "wasSetFromAura") then
        return TotemDuration(item) or AuraDuration(item), true
    end
    local S = C_Spell
    if not S then return nil end
    if Flag(item, "wasSetFromCharges") then
        local sid = RecordSpell(item, tw, CHARGE_KEYS)
        return sid and SafeObj(S.GetSpellChargeDuration, sid) or nil
    end
    local sid = RecordSpell(item, tw, CD_KEYS)
    return sid and SafeObj(S.GetSpellCooldownDuration, sid) or nil
end

-------------------------------------------------------------------------------
-- The aura timer. An aura's secret time reaches no frame of ours (SetCooldown
-- takes no secret from addon code, and no duration object is handed out
-- while aura data is restricted: even the auraInstanceID is secret). The
-- game can draw it: a twin whose entry tracks an aura gets one-slot engine
-- aura containers (per unit) filtered to the entry's aura spell ids; the
-- engine shows a slot's button only while a matching aura is up and drives
-- the Cooldown (SetDurationCooldown) and countdown text (SetDurationText)
-- registered with it. The slot carries no icon: the twin's art stays.
-- Blizzard's item still decides that an aura is on display (its secret
-- SetCooldown): the slot is seen only while the twin's own Cooldown has no
-- timer for a secret aura time (rec.auraTimer), at the twin's opacity, and
-- only for the unit the item names (every unit while that is secret).
-- Engine subtree rules: a container sits on a proxy of ours (UIParent child,
-- placed over the twin by numbers, never in the twin's or a bar's frame tree
-- or anchor family); the proxy never shows, hides or rescales (alpha only);
-- a slot is styled in its creation window only (its button refuses our
-- calls outside it while auras are secret), so a changed look builds the
-- container again - out of combat (creation itself is legal in combat).
-------------------------------------------------------------------------------
local SWIPE = GUI.Media:Statusbar("Gravity Flat")
local PLAYER_ONLY = { player = { "HELPFUL" } }
local WITH_TARGET = { player = { "HELPFUL" }, target = { "HARMFUL|PLAYER", "HELPFUL|PLAYER" } }
local shownProxies = {}          -- proxy -> the frame it covers (visible: placed every frame)
local targetUnits = {}           -- owner (twin / our bar) -> its target container
local liveBars = {}              -- our tracked bar -> true while its engine slot stands in
local BarRefresh                 -- (Tracked Bars section)
local slotSerial = 0
local placer = CreateFrame("Frame")
placer:Hide()

-- a proxy over a frame of ours, in UIParent units (compare-guarded)
local function PlaceProxy(p, f)
    local l, b, w, h = f:GetRect()
    if not l or not w or w <= 0 then return end
    local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
    l, b, w, h = l * s, b * s, w * s, h * s
    if p.gx == l and p.gy == b and p.gw == w and p.gh == h then return end
    p.gx, p.gy, p.gw, p.gh = l, b, w, h
    p:ClearAllPoints()
    p:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, b)
    p:SetSize(w, h)
end

placer:SetScript("OnUpdate", function(self)
    if BarRefresh then
        for b in pairs(liveBars) do BarRefresh(b) end
    end
    if not next(shownProxies) and not next(liveBars) then self:Hide() return end
    for p, f in pairs(shownProxies) do PlaceProxy(p, f) end
end)

local function NewProxy()
    local p = CreateFrame("Frame", nil, UIParent)
    p:SetFrameStrata("MEDIUM")
    p:EnableMouse(false)
    p:SetSize(1, 1)
    p:SetAlpha(0)
    return p
end

-- the aura ids an entry tracks (Blizzard's copy of the entry, never secret)
-- with their override / base forms, and whether the aura can sit on the
-- target too. nil: no aura (2nd return: the entry could not be read now).
local function IncludeFor(cdID, needHasAura)
    local V = C_CooldownViewer
    if not cdID or not (V and V.GetCooldownViewerCooldownInfo) then return nil end
    local ok, info = pcall(V.GetCooldownViewerCooldownInfo, cdID)
    if not ok or issecretvalue(info) or type(info) ~= "table" then return nil, true end
    if needHasAura and Plain(info, "hasAura") ~= true then return nil end
    local ids, list = {}, {}
    local function add(v)
        v = ID(v)
        if v and not ids[v] then
            ids[v] = true
            list[#list + 1] = v
        end
    end
    add(Plain(info, "spellID"))
    add(Plain(info, "overrideSpellID"))
    add(Plain(info, "overrideTooltipSpellID"))
    local linked = Plain(info, "linkedSpellIDs")
    if type(linked) == "table" then
        for _, v in ipairs(linked) do
            if not issecretvalue(v) then add(v) end
        end
    end
    local S = C_Spell
    if S then
        for i = 1, #list do
            if S.GetOverrideSpell then add(CDM.SafeCall(S.GetOverrideSpell, list[i])) end
            if S.GetBaseSpell then add(CDM.SafeCall(S.GetBaseSpell, list[i])) end
        end
    end
    if #list == 0 then return nil end
    table.sort(list)
    local target = Plain(info, "selfAura") ~= true
    return { ids = ids, target = target, idSig = table.concat(list, ","), sig = table.concat(list, ",") .. (target and "+t" or "") }
end

-- one container per unit on its proxy; body(button, proxy, look) styles a
-- slot in its creation window (armored: an error there would abort the
-- engine's whole frame batch)
local function NewContainer(proxy, unit, filters, ids, body, look)
    local ok, ac = pcall(CreateFrame, "AuraContainer", nil, proxy, "CustomAuraContainerTemplate")
    if not ok or not ac then return nil end
    ac:SetPoint("CENTER", proxy, "CENTER", 0, 0)
    ac:SetSize(1, 1)
    local function Init(button)
        local okI, err = pcall(body, button, proxy, look)
        if not okI then geterrorhandler()(err) end
    end
    local keys = {}
    for _, filter in ipairs(filters) do
        slotSerial = slotSerial + 1
        local key = "GUICDMTwin" .. slotSerial
        if pcall(ac.AddAuraSlot, ac, key, filter, {
            candidateFilters = { includeSpellIDs = ids },
            initializeFrame = Init,
        }) then
            keys[#keys + 1] = key
        end
    end
    if #keys == 0 then
        pcall(ac.Hide, ac)
        return nil
    end
    pcall(ac.SetUnit, ac, unit)
    pcall(ac.SetEnabled, ac, true)
    pcall(ac.UpdateAllAuras, ac)
    return ac, keys
end

-- another entry on an existing container (a setter: legal in combat)
local function SetUnitIds(u, ids)
    if not u.ac then return false end
    for _, key in ipairs(u.keys or {}) do
        if not pcall(u.ac.SetAuraSlotCandidateFilters, u.ac, key, { includeSpellIDs = ids }) then return false end
    end
    return true
end

local function ReleaseUnit(u)
    local ac = u.ac
    if not ac then return end
    u.ac = nil
    pcall(ac.SetEnabled, ac, false)
    for _, key in ipairs(u.keys or {}) do pcall(ac.SetAuraSlotEnabled, ac, key, false) end
    pcall(ac.Hide, ac)
    u.keys = nil
end

local function LoadAuraContainer()
    if C_AddOns and C_AddOns.IsAddOnLoaded and not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
        pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
    end
end

-- the containers a host (twin / our bar) needs for an entry: per unit, built
-- on its proxy; level: the proxies' frame level. Returns true when built.
local function BuildHost(host, owner, inc, body, look, lvl, refresh)
    LoadAuraContainer()
    local units = inc.target and WITH_TARGET or PLAYER_ONLY
    for un, u in pairs(host.units) do
        ReleaseUnit(u)
        if not units[un] then
            u.alpha = 0
            u.proxy:SetAlpha(0)
            shownProxies[u.proxy] = nil
        end
    end
    targetUnits[owner] = nil
    local any = false
    for un, filters in pairs(units) do
        local u = host.units[un]
        if not u then
            u = { proxy = NewProxy(), alpha = 0 }
            host.units[un] = u
        end
        u.proxy:SetFrameLevel(lvl)
        u.ac, u.keys = NewContainer(u.proxy, un, filters, inc.ids, body, look)
        if u.ac then
            any = true
            if un == "target" then targetUnits[owner] = { ac = u.ac, refresh = refresh } end
        end
    end
    host.idSig = inc.idSig
    return any
end

local targetWatch
local function WatchTarget()
    if targetWatch then return end
    targetWatch = CreateFrame("Frame")
    targetWatch:RegisterEvent("PLAYER_TARGET_CHANGED")
    -- a target container follows UNIT_AURA of its unit only: a new target
    -- needs a full parse (as Blizzard's target frame does)
    targetWatch:SetScript("OnEvent", function()
        for owner, t in pairs(targetUnits) do
            pcall(t.ac.UpdateAllAuras, t.ac)
            if t.refresh then t.refresh(owner) end
        end
    end)
end

-- a host's proxies at opacity `want`, gated to the unit the item names
local function HostAlpha(host, item, want, cover)
    local unit
    if want > 0 then
        local u = item and Field(item, "auraDataUnit")
        if not issecretvalue(u) and type(u) == "string" then unit = u end
    end
    for un, u in pairs(host.units) do
        local al = (want > 0 and u.ac and (unit == nil or unit == un)) and want or 0
        if u.alpha ~= al then
            u.alpha = al
            u.proxy:SetAlpha(al)
        end
        if al > 0 then
            PlaceProxy(u.proxy, cover)
            shownProxies[u.proxy] = cover
        else
            shownProxies[u.proxy] = nil
        end
    end
    if next(shownProxies) or next(liveBars) then placer:Show() end
end

local function HostReady(host)
    if not host then return false end
    for _, u in pairs(host.units) do
        if u.ac then return true end
    end
    return false
end

-- opacity of a twin's timers (twin opacity, aura on display, item's unit)
local function AuraRefresh(tw)
    local r = rec[tw]
    local a = r and r.aura
    if not a then return end
    local al = 0
    if r.auraTimer then
        al = tw:GetAlpha()
        -- 12.2: an alpha read back carries no capability (never compared or passed on)
        if issecretvalue(al) then al = 1 end
    end
    HostAlpha(a, srcOf[tw], al, tw)
end

local function SetAuraTimer(tw, on)
    local r = rec[tw]
    on = on or nil
    if r.auraTimer == on and not on then return end
    r.auraTimer = on
    AuraRefresh(tw)      -- (also while on: the item's unit may have changed)
end

local function HasAuraTimer(tw)
    return HostReady(rec[tw].aura)
end

-- the entry's aura ids, kept until spells change (unreadable: asked again)
local function AuraInclude(tw, r)
    if r.incGen == CDM.resGen then return r.inc end
    local inc, unreadable = IncludeFor(tw.cooldownID, r.family == "cd")
    r.inc, r.incGen = inc, (not unreadable) and CDM.resGen or nil
    return inc
end

-- the slot's look from the twin's bar (as SkinIcon / SwipeStyle draw the
-- twin's own Cooldown) and its fingerprint
local function AuraLook(tw, r)
    local d = CDM:PeekFD(tw)
    local bar = d and d.barKey and CDM:BarDB(d.barKey)
    if not bar then return nil end
    local lookKey = d.barKey .. ":" .. tostring(CDM.styleGen or 0)
    if r.lookKey == lookKey then return r.look, r.lsigC end
    local cr, cg, cb, ca
    if r.family == "buff" or bar.activeSwipe == "none" then
        cr, cg, cb, ca = 0, 0, 0, bar.swipeAlpha
    elseif bar.activeSwipe == "custom" then
        local c = bar.activeColor
        cr, cg, cb, ca = c[1], c[2], c[3], c[4] or 0.7
    else
        -- Blizzard's own aura color (a plain constant)
        local K = rawget(_G, "CooldownViewerConstants")
        local c = type(K) == "table" and K.ITEM_AURA_COLOR
        local okC = type(c) == "table" and not issecretvalue(c.r) and type(c.r) == "number"
        if okC then cr, cg, cb, ca = c.r, c.g, c.b, c.a or 1 else cr, cg, cb, ca = 1, 0.95, 0.57, 0.7 end
    end
    local t = bar.cooldownText
    local size = t.size or 14
    if t.fit ~= false and bar.iconSize then
        size = math.max(6, math.floor(bar.iconSize * (t.fitScale or 0.34) + 0.5))
    end
    local col = t.color or {}
    local look = {
        r = cr, g = cg, b = cb, a = ca or 0.7,
        reverse = r.family == "buff",
        edge = bar.swipeEdge and true or false,
        text = t.show and true or false, cfg = t, size = size,
    }
    local sig = table.concat({
        r.family, cr, cg, cb, look.a, tostring(look.edge), tostring(look.text), size,
        tostring(t.font), tostring(t.outline), tostring(CDM.db.font), tostring(CDM.db.fontOutline),
        tostring(t.point), tostring(t.x), tostring(t.y), tostring(col[1]), tostring(col[2]), tostring(col[3]),
    }, "|")
    r.lookKey, r.look, r.lsigC = lookKey, look, sig
    return look, sig
end

-- the engine's duration text: our numbers (9 ... 89, 2m), else its default
local function BindDurationText(button, fs)
    local f = U.AuraDurationFormatter and U.AuraDurationFormatter("number")
    if f and pcall(button.SetDurationText, button, fs, { textFormatter = f }) then return end
    pcall(button.SetDurationText, button, fs, {})
end

-- a twin's slot in its creation window (every call into the button is legal here)
local function InitIconSlot(button, proxy, look)
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", proxy, "TOPLEFT", 0, 0)             -- two points: the proxy sizes it
    button:SetPoint("BOTTOMRIGHT", proxy, "BOTTOMRIGHT", 0, 0)
    if button.EnableMouse then button:EnableMouse(false) end
    if button.SetMouseMotionEnabled then pcall(button.SetMouseMotionEnabled, button, false) end
    if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
    local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    cd:SetAllPoints(button)
    cd:EnableMouse(false)
    pcall(cd.SetSwipeTexture, cd, SWIPE)
    cd:SetSwipeColor(look.r, look.g, look.b, look.a)
    cd:SetDrawEdge(look.edge)
    pcall(cd.SetDrawBling, cd, false)
    cd:SetReverse(look.reverse)
    cd:SetHideCountdownNumbers(true)       -- (a Cooldown the game drives draws none: the text below)
    button:SetDurationCooldown(cd)
    if look.text then
        local holder = CreateFrame("Frame", nil, button)
        holder:SetAllPoints(button)
        holder:SetFrameLevel(cd:GetFrameLevel() + 2)
        local fs = holder:CreateFontString(nil, "OVERLAY")
        fs:SetFontObject(GameFontHighlightSmall)   -- a font must exist before the binding
        CDM:ApplyFont(fs, look.cfg, look.size)
        local pt = look.cfg.point or "CENTER"
        fs:SetPoint(pt, button, pt, look.cfg.x or 0, look.cfg.y or 0)
        BindDurationText(button, fs)
    end
end

-- end of a pass, placed twins: build the timers the entry needs (a first
-- build goes on in combat too: a /reload mid-pull must have them; another
-- entry only swaps the slots' ids); a changed look or unit set builds the
-- containers again after combat
local function AuraJudge(tw, r)
    local inc = AuraInclude(tw, r)
    if not inc then return end
    local look, lsig = AuraLook(tw, r)
    if not look then return end
    local sig = inc.sig .. "#" .. lsig
    local a = r.aura
    if a and a.sig == sig then return end
    if a and a.waitOOC then
        if InCombatLockdown() then return end     -- (refused in combat: once more after it)
        a.waitOOC = nil
    end
    if a and a.sig and a.lsig == lsig and a.target == inc.target then
        local ok = true
        for _, u in pairs(a.units) do
            if not SetUnitIds(u, inc.ids) then ok = false end
        end
        if ok then
            a.sig = sig
            return
        end
    end
    if a and a.sig and InCombatLockdown() then
        GUI:RunOOC(function() CDM:QueueReanchor() end, "cdm-twin-aura")
        return
    end
    if not a then
        a = { units = {} }
        r.aura = a
    end
    local ok, built = pcall(BuildHost, a, tw, inc, InitIconSlot, look, tw:GetFrameLevel() + 1, AuraRefresh)
    if ok and built then
        a.sig, a.lsig, a.target = sig, lsig, inc.target
        r.primeOwed = true      -- (a secret aura time on display now reaches the new slot)
        if targetUnits[tw] then WatchTarget() end
    else
        a.sig = nil
        if not ok then geterrorhandler()(built) end
        -- (creation refused here: once more after combat)
        if InCombatLockdown() then
            a.waitOOC = true
            GUI:RunOOC(function() CDM:QueueReanchor() end, "cdm-twin-aura")
        end
    end
    AuraRefresh(tw)
end

-- a secret time on the item: the twin takes the game's timer for it. An
-- aura's time with no such object is drawn by the twin's aura timer (above);
-- a cooldown icon without one shows the spell's own cooldown instead (in
-- the cooldown color: SwipeStyle restyles it per bar).
local function ArmSecret(item, tw, family)
    local cd = tw.Cooldown
    local obj, isAura = SourceTimer(item, tw, family)
    if obj and pcall(cd.SetCooldownFromDurationObject, cd, obj) then
        SetAuraTimer(tw, false)
        return
    end
    if isAura and HasAuraTimer(tw) then
        cd:Clear()
        SetAuraTimer(tw, true)
        return
    end
    SetAuraTimer(tw, false)
    if isAura and family == "cd" and C_Spell then
        local sid = RecordSpell(item, tw, CD_KEYS)
        local o = sid and SafeObj(C_Spell.GetSpellCooldownDuration, sid)
        if o and pcall(cd.SetCooldownFromDurationObject, cd, o) then
            cd:SetSwipeColor(0, 0, 0, 0.7)
            return
        end
    end
    cd:Clear()
end

-- Blizzard's rule for the flag (CacheCooldownValues): never while a charge
-- is in hand or a totem / an aura on the player is on display; otherwise
-- the spell is on a real cooldown (isActive and not isOnGCD)
local function DerivedDesat(item, tw)
    if Flag(item, "wasSetFromCharges") then return false end
    local aura = Flag(item, "wasSetFromAura")
    if aura then
        local td = Field(item, "totemData")
        if issecretvalue(td) or td ~= nil then return false end
        local unit = Field(item, "auraDataUnit")
        if issecretvalue(unit) or unit == "player" then return false end
    end
    if not (aura or Flag(item, "wasSetFromCooldown") or Flag(item, "wasSetFromItem")) then return false end
    local S = C_Spell
    local sid = RecordSpell(item, tw, CD_KEYS)
    if not sid or not S or not S.GetSpellCooldown then return false end
    local ok, info = pcall(S.GetSpellCooldown, sid)
    if not ok or issecretvalue(info) or type(info) ~= "table" then return false end
    local a, g = info.isActive, info.isOnGCD
    if issecretvalue(a) or issecretvalue(g) then return false end
    return (a and not g) and true or false
end

-- the count while its "shown" flag is hidden from us: empty at 0
local Truncate = C_StringUtil and C_StringUtil.TruncateWhenZero
local function PaintSecretCount(item, tw)
    rec[tw].countSecret = true
    local cc = tw.ChargeCount
    cc:Show()
    local n = Field(item, "cooldownChargesCount")
    if Truncate then
        local ok, s = pcall(Truncate, n)
        if ok then
            pcall(cc.Current.SetText, cc.Current, s)
            return
        end
    end
    -- 12.2 (71601): TruncateWhenZero asks for the Format capability; charges
    -- carry it, a cast count (C_Spell.GetSpellCastCount) does not. The game's
    -- own display string of the spell stands in (SetText takes any secret;
    -- it may read "0" where Blizzard's item hides the count)
    local S = C_Spell
    if issecretvalue(n) and S and S.GetSpellDisplayCount then
        local sid = RecordSpell(item, tw, CHARGE_KEYS)
        if sid then
            local ok, s = pcall(S.GetSpellDisplayCount, sid)
            if ok and pcall(cc.Current.SetText, cc.Current, s) then return end
        end
    end
    cc.Current:SetText("")
end

-- art by our own reads: the equipped item, else the record's spell
local function OwnTexture(item, tw)
    local ci = (item and Record(item)) or tw.cooldownInfo
    local slot = type(ci) == "table" and ID(Plain(ci, "equipSlot")) or nil
    if slot and GetInventoryItemTexture then
        local ok, t = pcall(GetInventoryItemTexture, "player", slot)
        if ok and not issecretvalue(t) and t then return t end
    end
    local sid = RecordSpell(item, tw, CD_KEYS)
    if sid and C_Spell and C_Spell.GetSpellTexture then
        local ok, t = pcall(C_Spell.GetSpellTexture, sid)
        if ok and not issecretvalue(t) and t then return t end
    end
    return 134400
end

local function SyncFields(item, tw)
    tw.cooldownInfo = Plain(item, "cooldownInfo")
    tw.layoutIndex  = Plain(item, "layoutIndex")
    tw.isActive     = Field(item, "isActive")      -- (secret = active for the pass)
end

-------------------------------------------------------------------------------
-- Binding: a twin belongs to one viewer + cooldownID for good; which pooled
-- item holds that cooldownID can change at any time (also between passes),
-- so every forwarder asks TwinFor, which follows the item's cooldownID.
-------------------------------------------------------------------------------
local function Rebind(item, cdID)
    local old = twinOf[item]
    if old and srcOf[old] == item then
        srcOf[old] = nil
        if CDM.procOn[old] then
            CDM.procOn[old] = nil
            CDM:UpdateProcGlow(old)
        end
    end
    local map = cdID and twinByCd[itemViewer[item] or ""]
    local tw = map and map[cdID] or nil
    twinOf[item] = tw
    boundCd[item] = cdID or false
    if tw then
        local prev = srcOf[tw]
        if prev and prev ~= item then
            twinOf[prev] = nil
            boundCd[prev] = nil
        end
        srcOf[tw] = item
        local r = rec[tw]
        r.primeOwed, r.countSecret = true, nil
        SyncFields(item, tw)
        SetAuraTimer(tw, false)
        local on = procItem[item] and true or nil
        if CDM.procOn[tw] ~= on then
            CDM.procOn[tw] = on
            CDM:UpdateProcGlow(tw)
        end
    end
    return tw
end

local function TwinFor(item)
    local c = Field(item, "cooldownID")
    if issecretvalue(c) then return twinOf[item] end
    c = ID(c) or false
    if boundCd[item] ~= c then return Rebind(item, c) end
    return twinOf[item]
end

-------------------------------------------------------------------------------
-- Forwarders (installed by the pass, once per part). An install calls
-- nothing on the item: hooksecurefunc stores its wrapper in the part's
-- table, so it also goes on an item that refuses our calls; a refused
-- install is asked again by the next pass.
-------------------------------------------------------------------------------
local function Hook(obj, name, fn)
    if type(obj) ~= "table" then return true end
    local set = hookedParts[obj]
    if set and set[name] then return true end
    local okM, m = pcall(GetField, obj, name)
    if not okM or type(m) ~= "function" then return true end
    if not pcall(hooksecurefunc, obj, name, fn) then return false end
    set = set or {}
    hookedParts[obj] = set
    set[name] = true
    return true
end

local function Call(obj, m, ...)
    local fn = obj and obj[m]
    if fn then pcall(fn, obj, ...) end
end

local CD_FLAGS = { "SetDrawSwipe", "SetDrawEdge", "SetUseAuraDisplayTime" }

local function InstallForwarders(item, family)
    if hookedItems[item] then return end
    local ok = true
    local function H(obj, name, fn)
        if not Hook(obj, name, fn) then ok = false end
    end

    local cd = Field(item, "Cooldown")
    if cd then
        H(cd, "Clear", function()
            local tw = TwinFor(item)
            if not tw then return end
            tw.Cooldown:Clear()
            SetAuraTimer(tw, false)
        end)
        H(cd, "SetCooldown", function(_, start, dur, mod)
            local tw = TwinFor(item)
            if not tw then return end
            if issecretvalue(start) or issecretvalue(dur) or issecretvalue(mod) then
                ArmSecret(item, tw, family)
                return
            end
            pcall(tw.Cooldown.SetCooldown, tw.Cooldown, start, dur, mod)
            SetAuraTimer(tw, false)
        end)
        H(cd, "SetCooldownFromDurationObject", function(_, obj, ...)
            local tw = TwinFor(item)
            if not tw then return end
            pcall(tw.Cooldown.SetCooldownFromDurationObject, tw.Cooldown, obj, ...)
            SetAuraTimer(tw, false)
        end)
        H(cd, "SetSwipeColor", function(_, r, g, b, a)
            local tw = TwinFor(item)
            if not tw or issecretvalue(r) or issecretvalue(g) or issecretvalue(b) or issecretvalue(a) then return end
            pcall(tw.Cooldown.SetSwipeColor, tw.Cooldown, r, g, b, a)
        end)
        for _, m in ipairs(CD_FLAGS) do
            H(cd, m, function(_, v)
                local tw = TwinFor(item)
                if tw and not issecretvalue(v) then Call(tw.Cooldown, m, v) end
            end)
        end
        H(cd, "Pause", function()
            local tw = TwinFor(item)
            if tw then Call(tw.Cooldown, "Pause") end
        end)
        H(cd, "Resume", function()
            local tw = TwinFor(item)
            if tw then Call(tw.Cooldown, "Resume") end
        end)
    end

    local tex = Field(item, "Icon")
    if tex then
        H(tex, "SetTexture", function(_, t)
            local tw = TwinFor(item)
            if not tw then return end
            if not pcall(tw.Icon.SetTexture, tw.Icon, t) then tw.Icon:SetTexture(OwnTexture(item, tw)) end
        end)
        H(tex, "SetDesaturated", function(_, on)
            local tw = TwinFor(item)
            if not tw then return end
            if issecretvalue(on) then on = DerivedDesat(item, tw) end
            tw.Icon:SetDesaturated(on and true or false)
        end)
        H(tex, "SetVertexColor", function(_, r, g, b, a)
            local tw = TwinFor(item)
            if not tw or issecretvalue(r) or issecretvalue(g) or issecretvalue(b) or issecretvalue(a) then return end
            pcall(tw.Icon.SetVertexColor, tw.Icon, r, g, b, a)
        end)
    end

    if family == "cd" then
        local cc = Field(item, "ChargeCount")
        if cc then
            H(cc, "SetShown", function(_, on)
                local tw = TwinFor(item)
                if not tw then return end
                if issecretvalue(on) then
                    PaintSecretCount(item, tw)
                    return
                end
                rec[tw].countSecret = nil
                tw.ChargeCount:SetShown(on and true or false)
            end)
            local cur = Field(cc, "Current")
            if cur then
                H(cur, "SetText", function(_, text)
                    local tw = TwinFor(item)
                    -- (with the shown flag secret the SetShown forwarder owns the text)
                    if tw and not rec[tw].countSecret then pcall(tw.ChargeCount.Current.SetText, tw.ChargeCount.Current, text) end
                end)
            end
        end
        local oor = Field(item, "OutOfRange")
        if oor then
            H(oor, "SetShown", function(_, on)
                local tw = TwinFor(item)
                if tw and not issecretvalue(on) then tw.OutOfRange:SetShown(on and true or false) end
            end)
        end
    else
        local ap = Field(item, "Applications")
        local fs = ap and Field(ap, "Applications")
        if fs then
            H(fs, "SetText", function(_, text)
                local tw = TwinFor(item)
                if tw then pcall(tw.Applications.Applications.SetText, tw.Applications.Applications, text) end
            end)
        end
        H(item, "OnActiveStateChanged", function()
            local tw = TwinFor(item)
            if tw then tw.isActive = Field(item, "isActive") end
            CDM:QueueReanchor(true)
        end)
    end
    if ok then hookedItems[item] = true end
end

-------------------------------------------------------------------------------
-- First paint: a freshly bound twin shows nothing until Blizzard's next write.
-- An item that answers us is read off its own parts; one that refuses is
-- painted from its plain fields and the game's timers.
-------------------------------------------------------------------------------
local function PlainSwipe(item, tw)
    local c = Plain(item, "cooldownSwipeColor")
    if type(c) ~= "table" then return end
    local r, g, b, a = Plain(c, "r"), Plain(c, "g"), Plain(c, "b"), Plain(c, "a")
    if type(r) == "number" and type(g) == "number" and type(b) == "number" then
        tw.Cooldown:SetSwipeColor(r, g, b, type(a) == "number" and a or 1)
    end
end

local function PrimeFromItem(tw, item, family)
    local itex = item.Icon
    local t = itex:GetTexture()
    if issecretvalue(t) or not t then t = OwnTexture(item, tw) end
    tw.Icon:SetTexture(t)
    local de = itex:IsDesaturated()
    if not issecretvalue(de) then tw.Icon:SetDesaturated(de and true or false) end
    local r, g, b, a = itex:GetVertexColor()
    if not (issecretvalue(r) or issecretvalue(g) or issecretvalue(b) or issecretvalue(a)) and type(r) == "number" then
        tw.Icon:SetVertexColor(r, g, b, a or 1)
    end
    -- 12.2 (71601): an item answers in combat now while its values stay
    -- secret: those parts are painted as PrimeOwn paints them
    if issecretvalue(de) then tw.Icon:SetDesaturated(DerivedDesat(item, tw)) end
    if family == "cd" then PlainSwipe(item, tw) end
    local start, dur = item.Cooldown:GetCooldownTimes()
    if issecretvalue(start) or issecretvalue(dur) then
        ArmSecret(item, tw, family)                 -- (sets the aura timer itself)
    elseif type(start) == "number" and type(dur) == "number" and dur > 0 then
        tw.Cooldown:SetCooldown(start / 1000, dur / 1000)
        SetAuraTimer(tw, false)
    else
        tw.Cooldown:Clear()
        SetAuraTimer(tw, false)
    end
    if family == "cd" then
        local cc = item.ChargeCount
        local shown = cc:IsShown()
        if issecretvalue(shown) then
            PaintSecretCount(item, tw)
        else
            rec[tw].countSecret = nil
            tw.ChargeCount:SetShown(shown and true or false)
            tw.ChargeCount.Current:SetText(cc.Current:GetText())
        end
        local oor = item.OutOfRange:IsShown()
        if issecretvalue(oor) then oor = Field(item, "spellOutOfRange") end
        if not issecretvalue(oor) then tw.OutOfRange:SetShown(oor and true or false) end
    else
        tw.Applications.Applications:SetText(item.Applications.Applications:GetText())
    end
end

local function PrimeOwn(tw, item, family)
    tw.Icon:SetTexture(OwnTexture(item, tw))
    local cd = tw.Cooldown
    if family == "buff" then
        -- an aura on display (its instance id, secret or not): its timer
        local id = Field(item, "auraInstanceID")
        local td = Field(item, "totemData")
        if issecretvalue(id) or id ~= nil or issecretvalue(td) or td ~= nil then
            ArmSecret(item, tw, "buff")
        else
            cd:Clear()
            SetAuraTimer(tw, false)
        end
        tw.Applications.Applications:SetText("")
        return
    end
    PlainSwipe(item, tw)
    local st, du = Field(item, "cooldownStartTime"), Field(item, "cooldownDuration")
    if issecretvalue(st) or issecretvalue(du) then
        ArmSecret(item, tw, "cd")
    elseif type(st) == "number" and type(du) == "number" and st > 0 and du > 0 then
        cd:SetCooldown(st, du)
        SetAuraTimer(tw, false)
    else
        cd:Clear()
        SetAuraTimer(tw, false)
    end
    tw.Icon:SetDesaturated(DerivedDesat(item, tw))
    local shown = Field(item, "cooldownChargesShown")
    if issecretvalue(shown) then
        PaintSecretCount(item, tw)
    else
        rec[tw].countSecret = nil
        tw.ChargeCount:SetShown(shown and true or false)
        if shown then pcall(tw.ChargeCount.Current.SetText, tw.ChargeCount.Current, Field(item, "cooldownChargesCount")) end
    end
    local oor = Field(item, "spellOutOfRange")
    if not issecretvalue(oor) then tw.OutOfRange:SetShown(oor and true or false) end
end

local function Prime(tw, item, family)
    if CanAccess(item) and pcall(PrimeFromItem, tw, item, family) then return end
    local ok, err = pcall(PrimeOwn, tw, item, family)
    if not ok then geterrorhandler()(err) end
end

-------------------------------------------------------------------------------
-- The twin frame
-------------------------------------------------------------------------------
local function TwinSpellID(self)
    local item = srcOf[self]
    local ci = (item and Record(item)) or self.cooldownInfo
    if type(ci) ~= "table" then return nil end
    return ID(Plain(ci, "overrideSpellID")) or ID(Plain(ci, "spellID"))
end

local function TwinIsActive(self) return self.isActive end

-- tooltip from our own reads (the item's tooltip method caches into its
-- record and into GameTooltip: never called from here)
local function OnEnter(self)
    local d = CDM:PeekFD(self)
    local bar = d and d.barKey and CDM:BarDB(d.barKey)
    if not bar or not bar.tooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local ok = false
    if d.equipSlot then ok = pcall(GameTooltip.SetInventoryItem, GameTooltip, "player", d.equipSlot) end
    if not ok then
        local sid = (d.ids and d.ids[1]) or d.sid
        if sid then pcall(GameTooltip.SetSpellByID, GameTooltip, sid) end
    end
    GameTooltip:Show()
end

local function NewTwin(info, cdID)
    local fam = info.family
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(36, 36)
    f:EnableMouse(false)
    f.Icon = f:CreateTexture(nil, "ARTWORK")
    f.Icon:SetAllPoints(f)
    local cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    cd:SetAllPoints(f)
    cd:EnableMouse(false)
    cd:SetDrawEdge(false)
    if fam == "buff" then cd:SetReverse(true) end
    f.Cooldown = cd
    if fam == "cd" then
        local oor = f:CreateTexture(nil, "OVERLAY")
        oor:SetAllPoints(f)
        oor:SetAtlas("UI-CooldownManager-OORshadow")
        oor:SetVertexColor(1, 1, 1, 0.5)
        oor:Hide()
        f.OutOfRange = oor
        local cc = CreateFrame("Frame", nil, f)
        cc:SetAllPoints(f)
        cc.Current = cc:CreateFontString(nil, "OVERLAY")
        cc.Current:SetFontObject(GameFontHighlightSmall)   -- a font must exist before any SetText
        cc.Current:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
        cc:Hide()
        f.ChargeCount = cc
    else
        local ap = CreateFrame("Frame", nil, f)
        ap:SetAllPoints(f)
        ap.Applications = ap:CreateFontString(nil, "OVERLAY")
        ap.Applications:SetFontObject(GameFontHighlightSmall)   -- a font must exist before any SetText
        ap.Applications:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
        f.Applications = ap
    end
    -- what the module reads off an item
    f.cooldownID = cdID
    f.viewerFrame = CDM:Viewer(info.name)
    f.GetSpellID = TwinSpellID
    f.IsActive = TwinIsActive
    f:SetScript("OnEnter", OnEnter)
    f:SetScript("OnLeave", GameTooltip_Hide)
    -- the bar's opacity / a park reaches the twin's aura timer too
    hooksecurefunc(f, "SetAlpha", AuraRefresh)
    CDM:FD(f).twin = true
    rec[f] = { viewer = info.name, family = fam }
    return f
end

-------------------------------------------------------------------------------
-- Reanchor pass hooks
-------------------------------------------------------------------------------
-- twin standing in for a pool item (nil: the item holds no cooldown)
function CDM:TwinForPass(item, info)
    itemViewer[item] = info.name
    InstallForwarders(item, info.family)
    local c = Field(item, "cooldownID")
    if issecretvalue(c) then c = boundCd[item] or nil else c = ID(c) end
    if not c then return nil end
    local map = twinByCd[info.name]
    if not map then
        map = {}
        twinByCd[info.name] = map
    end
    local tw = map[c]
    if not tw then
        tw = NewTwin(info, c)
        map[c] = tw
    end
    if twinOf[item] ~= tw or srcOf[tw] ~= item then
        Rebind(item, c)
    else
        SyncFields(item, tw)
    end
    rec[tw].seen = self.passGen
    return tw
end

-- iterator over the twins of a viewer pool (replaces pool:EnumerateActive()
-- in the collect step)
local passLists = {}
function CDM:TwinFrames(pool, info)
    local list = passLists[info.name]
    if list then wipe(list) else list = {} passLists[info.name] = list end
    for item in pool:EnumerateActive() do
        local tw = self:TwinForPass(item, info)
        if tw then list[#list + 1] = tw end
    end
    local i = 0
    return function()
        i = i + 1
        return list[i]
    end
end

-- a placed twin lives on its bar's container (like own entry frames)
function CDM:SeatTwin(tw, key)
    local cont = self.containers[key]
    if not cont then return end
    local lvl = cont:GetFrameLevel() + 2
    local d = self:FD(tw)
    if d.ownParent ~= cont or d.ownLvl ~= lvl or tw:GetParent() ~= cont then
        tw:SetParent(cont)
        tw:SetFrameStrata("MEDIUM")
        tw:SetFrameLevel(lvl)
        d.ownParent, d.ownLvl = cont, lvl
    end
end

-- end of a pass: twins whose item left the pools are parked and unbound;
-- freshly bound twins that got placed are painted once
function CDM:TwinsAfterPass()
    local gen = self.passGen
    for tw, r in pairs(rec) do
        if r.seen ~= gen then
            if not r.gone then
                r.gone = true
                local item = srcOf[tw]
                if item then
                    srcOf[tw] = nil
                    if twinOf[item] == tw then
                        twinOf[item] = nil
                        boundCd[item] = nil
                    end
                end
                if self.procOn[tw] then
                    self.procOn[tw] = nil
                    self:UpdateProcGlow(tw)
                end
                self:FD(tw).barKey = nil
                self:ParkFrame(tw)
            end
        else
            r.gone = nil
            -- (timers first: a fresh build owes a first paint, which may need them)
            if self.claimed[tw] then AuraJudge(tw, r) end
            if r.primeOwed and self.claimed[tw] then
                local item = srcOf[tw]
                if item then
                    r.primeOwed = nil
                    Prime(tw, item, r.family)
                end
            end
        end
    end
end

-- proc alert on an item (manager hooks in Viewers.lua): the glow goes to its twin
function CDM:TwinAlert(item, on)
    if not on and not procItem[item] then return end      -- (HideAlert fires for every button)
    procItem[item] = on or nil
    local tw = TwinFor(item)
    if not tw then return end
    on = on or nil
    if self.procOn[tw] == on then return end
    self.procOn[tw] = on
    self:UpdateProcGlow(tw)
end

function CDM:TwinOf(item)
    return TwinFor(item)
end

-------------------------------------------------------------------------------
-- Viewer alpha: the icon viewers stay at 0 (their items never draw); a write
-- of Blizzard's (Edit Mode opacity) is answered one frame later. While Edit
-- Mode is open the viewers take the module's normal alpha vote, so Edit
-- Mode's selection boxes show.
-------------------------------------------------------------------------------
local editMode, zeroing, rezeroPending = false, false, false
local alphaHooked = U.WeakTable()

local function Rezero()
    rezeroPending = false
    if not editMode then CDM:ViewerAlpha122() end
end

local function OnViewerAlpha(_, a)
    if zeroing or editMode or rezeroPending then return end
    if not issecretvalue(a) and a == 0 then return end
    rezeroPending = true
    C_Timer.After(0, Rezero)
end

-- true = handled (viewers at 0); false = Edit Mode, use the vote
function CDM:ViewerAlpha122()
    if editMode then return false end
    zeroing = true
    for _, info in ipairs(self.VIEWERS) do
        local v = self:Viewer(info.name)
        if v then
            if not alphaHooked[v] then
                alphaHooked[v] = true
                hooksecurefunc(v, "SetAlpha", OnViewerAlpha)
            end
            pcall(v.SetAlpha, v, 0)
        end
    end
    zeroing = false
    return true
end

if EventRegistry and EventRegistry.RegisterCallback then
    local owner = {}
    EventRegistry:RegisterCallback("EditMode.Enter", function()
        editMode = true
        if CDM.isSetup then CDM:ApplyVisibility() end
    end, owner)
    EventRegistry:RegisterCallback("EditMode.Exit", function()
        editMode = false
        if CDM.isSetup then CDM:ViewerAlpha122() end
    end, owner)
end

-------------------------------------------------------------------------------
-- Tracked Bars (TrackingBars.lua): our StatusBars bound to the viewer's bar
-- items are fed by hooks on the items' parts. A secret aura time is drawn
-- by the game: each bar has one-slot engine containers (per unit, on
-- proxies over the bar's StatusBar) filtered to its entry's aura ids; the
-- slot's button carries a StatusBar of its own (SetDurationBar: the fill
-- from the aura's own time) and our duration text (SetDurationText). While
-- the slot stands in, our bar's fill and time text give way to it. Plain
-- values keep the plain mirror.
-------------------------------------------------------------------------------
local TB = CDM.TB
if TB then
    local barOf  = U.WeakTable()     -- bar item -> our bar
    local itemOf = U.WeakTable()     -- our bar -> bar item
    local engine = {}                -- our bar -> its slot host { units, sig, lsig, target, forItem }
    local DIR = Enum and Enum.StatusBarTimerDirection
    local SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"

    -- the slot's look from our bar (TrackingBars' StyleBar wrote it)
    local function BarLook(b)
        local db = CDM.db.tracking
        local st = b.sb:GetStatusBarTexture()
        local file = st and st:GetTexture()
        if issecretvalue(file) then file = nil end
        local r, g, bl = b.sb:GetStatusBarColor()
        if issecretvalue(r) or type(r) ~= "number" then r, g, bl = 1, 0.5, 0.25 end
        local sp, t = db.spark, db.timeText
        local sc, tc = sp.color or {}, t.color or {}
        local look = {
            file = file, r = r, g = g or 1, b = bl or 1,
            spark = sp.show and true or false, sparkColor = sc, h = db.height or 18,
            text = t.show and true or false, cfg = t,
        }
        local sig = table.concat({
            tostring(file), r, g or 1, bl or 1, tostring(look.spark), tostring(sc[1]), tostring(sc[2]), tostring(sc[3]),
            tostring(sc[4]), look.h, tostring(look.text), tostring(t.font), tostring(t.size), tostring(t.outline),
            tostring(t.point), tostring(t.x), tostring(t.y), tostring(tc[1]), tostring(tc[2]), tostring(tc[3]),
            tostring(CDM.db.font), tostring(CDM.db.fontOutline),
        }, "|")
        return look, sig
    end

    -- a bar's slot in its creation window
    local function InitBarSlot(button, proxy, look)
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", proxy, "TOPLEFT", 0, 0)
        button:SetPoint("BOTTOMRIGHT", proxy, "BOTTOMRIGHT", 0, 0)
        if button.EnableMouse then button:EnableMouse(false) end
        if button.SetMouseMotionEnabled then pcall(button.SetMouseMotionEnabled, button, false) end
        if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
        local sb = CreateFrame("StatusBar", nil, button)
        sb:SetAllPoints(button)
        if look.file then sb:SetStatusBarTexture(look.file) end
        sb:SetStatusBarColor(look.r, look.g, look.b, 1)
        sb:SetMinMaxValues(0, 1)
        if look.spark then
            local over = CreateFrame("Frame", nil, sb)
            over:SetAllPoints(sb)
            over:SetFrameLevel(sb:GetFrameLevel() + 2)
            local sp = over:CreateTexture(nil, "OVERLAY")
            sp:SetTexture(SPARK)
            sp:SetBlendMode("ADD")
            sp:SetSize(math.max(6, look.h * 0.5), look.h * 1.7)
            local c = look.sparkColor
            sp:SetVertexColor(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
            sp:SetPoint("CENTER", sb:GetStatusBarTexture(), "RIGHT", 0, 0)
        end
        local I = Enum and Enum.StatusBarInterpolation
        button:SetDurationBar(sb, { interpolation = I and I.Immediate, direction = DIR and DIR.RemainingTime })
        if look.text then
            local holder = CreateFrame("Frame", nil, button)
            holder:SetAllPoints(button)
            holder:SetFrameLevel(sb:GetFrameLevel() + 4)
            local fs = holder:CreateFontString(nil, "OVERLAY")
            fs:SetFontObject(GameFontHighlightSmall)   -- a font must exist before the binding
            CDM:ApplyFont(fs, look.cfg)
            local pt = look.cfg.point or "RIGHT"
            fs:SetPoint(pt, button, pt, look.cfg.x or 0, look.cfg.y or 0)
            BindDurationText(button, fs)
        end
    end

    -- the slot's opacity: our bar's, while the slot stands in (every frame
    -- while it does: the bar block fades / moves without telling us)
    BarRefresh = function(b)
        local host = engine[b]
        if not host then return end
        local a = 0
        if b.engineOn and b:IsVisible() then a = b:GetEffectiveAlpha() end
        -- 12.2: an alpha read back carries no capability (OnUpdate: never an error)
        if issecretvalue(a) then a = 1 end
        HostAlpha(host, itemOf[b], a, b.sb)
        if a == 0 and not b.engineOn then liveBars[b] = nil end
    end

    -- the slot stands in for our fill and time text (on) or gives way (off)
    local function BarEngine(b, on)
        on = on or nil
        if b.engineOn == on then return end
        b.engineOn = on
        if on then
            b.sb:SetMinMaxValues(0, 1)
            b.sb:SetValue(0)
            b.time:SetAlpha(0)
            b.spark:SetAlpha(0)
            liveBars[b] = true
            placer:Show()
        else
            b.time:SetAlpha(1)
            b.spark:SetAlpha(1)
        end
        BarRefresh(b)
    end

    -- the slots for the entry a bar shows now: another entry only swaps the
    -- ids (legal in combat); a changed look or unit set builds after combat
    local function EnsureBarEngine(b, item)
        local inc = IncludeFor(ID(Plain(item, "cooldownID")), false)
        local host = engine[b]
        if not inc then
            if host then host.forItem = nil end
            return
        end
        local look, lsig = BarLook(b)
        if host and host.lsig == lsig and host.target == inc.target and HostReady(host) then
            local ok = true
            if host.idSig ~= inc.idSig then
                for _, u in pairs(host.units) do
                    if not SetUnitIds(u, inc.ids) then ok = false end
                end
                if ok then host.idSig = inc.idSig end
            end
            if ok then
                host.forItem = item
                return
            end
        end
        if host and host.lsig and InCombatLockdown() then
            host.forItem = nil
            GUI:RunOOC(function() if TB.Restyle122 then TB.Restyle122() end end, "cdm-tb-aura")
            return
        end
        if not host then
            host = { units = {} }
            engine[b] = host
        end
        local ok, built = pcall(BuildHost, host, b, inc, InitBarSlot, look, b.sb:GetFrameLevel(), BarRefresh)
        if ok and built then
            host.lsig, host.target, host.forItem = lsig, inc.target, item
            if targetUnits[b] then WatchTarget() end
        else
            host.lsig, host.forItem = nil, nil
            if not ok then geterrorhandler()(built) end
            if InCombatLockdown() then
                GUI:RunOOC(function() if TB.Restyle122 then TB.Restyle122() end end, "cdm-tb-aura")
            end
        end
    end

    local function ArmBar(b, item)
        local now = GetTime()
        local key = Field(item, "auraInstanceID")
        if issecretvalue(key) then key = nil end
        if key ~= nil and b.armKey == key then return end
        if key == nil and b.armT and now - b.armT < 0.5 then return end
        b.armKey, b.armT = key, now
        local obj = TotemDuration(item) or AuraDuration(item)
        if obj and b.sb.SetTimerDuration and pcall(b.sb.SetTimerDuration, b.sb, obj, nil, DIR and DIR.RemainingTime) then
            b.timed = true
            BarEngine(b, false)
            return
        end
        b.timed = nil
        local host = engine[b]
        if host and host.forItem == item and HostReady(host) then
            BarEngine(b, true)
            return
        end
        -- no timer to be had: a full bar while the aura is up
        BarEngine(b, false)
        b.sb:SetMinMaxValues(0, 1)
        b.sb:SetValue(1)
    end

    -- the record spell's art (a bar icon the item's own art cannot reach)
    local function SpellArt(item)
        local sid = RecordSpell(item, nil, CD_KEYS)
        local S = C_Spell
        if not (sid and S and S.GetSpellTexture) then return nil end
        local ok, t = pcall(S.GetSpellTexture, sid)
        if ok then return t end
        return nil
    end

    -- 12.2 (71601): the item answers now while its bar's values stay secret,
    -- and Blizzard's buff bar values carry no Scalar: true = the game's timer
    -- has to stand in (ArmBar), as for a secret write of the item's
    local function BarValueSecret(item)
        local bar = Field(item, "Bar")
        if not bar then return false end
        local okV, v = pcall(bar.GetValue, bar)
        local okM, mn, mx = pcall(bar.GetMinMaxValues, bar)
        if not okV or not okM then return true end
        return issecretvalue(v) or issecretvalue(mn) or issecretvalue(mx)
    end

    local function Hook122(item)
        local bar = Field(item, "Bar")
        if bar then
            Hook(bar, "SetMinMaxValues", function(_, mn, mx)
                local b = barOf[item]
                if not b then return end
                if issecretvalue(mn) or issecretvalue(mx) then ArmBar(b, item) return end
                b.armKey, b.armT, b.timed = nil, nil, nil
                BarEngine(b, false)
                pcall(b.sb.SetMinMaxValues, b.sb, mn, mx)
            end)
            Hook(bar, "SetValue", function(_, v)
                local b = barOf[item]
                if not b then return end
                if issecretvalue(v) then ArmBar(b, item) return end
                if not b.timed and not b.engineOn then pcall(b.sb.SetValue, b.sb, v) end
            end)
            local name = Field(bar, "Name")
            if name then
                Hook(name, "SetText", function(_, t)
                    local b = barOf[item]
                    if b then pcall(b.name.SetText, b.name, t) end
                end)
            end
            local dur = Field(bar, "Duration")
            if dur then
                Hook(dur, "SetText", function(_, t)
                    local b = barOf[item]
                    if b and CDM.db.tracking.timeText.show then pcall(b.time.SetText, b.time, t) end
                end)
            end
        end
        local icon = Field(item, "Icon")
        if icon then
            local tex = Field(icon, "Icon")
            if tex then
                Hook(tex, "SetTexture", function(_, t)
                    local b = barOf[item]
                    if not b then return end
                    -- 12.2: SetTexture asks for the Asset capability: a refused
                    -- art leaves the record spell's (never the last item's)
                    if not pcall(b.icon.SetTexture, b.icon, t) then
                        local art = SpellArt(item)
                        if art then pcall(b.icon.SetTexture, b.icon, art) end
                    end
                end)
            end
            local apps = Field(icon, "Applications")
            if apps then
                Hook(apps, "SetText", function(_, t)
                    local b = barOf[item]
                    if b then pcall(b.stacks.SetText, b.stacks, t) end
                end)
            end
        end
    end

    function TB.Unbind122(b)
        local item = itemOf[b]
        if item and barOf[item] == b then barOf[item] = nil end
        itemOf[b] = nil
        BarEngine(b, false)
        if engine[b] then engine[b].forItem = nil end
    end

    -- a bar took another item: hooks, slots, then one paint (read off the
    -- item while it answers, else from its record and the game's timers)
    function TB.Bind122(b, item)
        TB.Unbind122(b)
        local prev = barOf[item]
        if prev and prev ~= b then
            itemOf[prev] = nil
            BarEngine(prev, false)
        end
        barOf[item], itemOf[b] = b, item
        b.armKey, b.armT, b.timed = nil, nil, nil
        Hook122(item)
        local okE, errE = pcall(EnsureBarEngine, b, item)
        if not okE then geterrorhandler()(errE) end
        local sid = RecordSpell(item, nil, CD_KEYS)
        local S = C_Spell
        -- 12.2: name and art from our own reads first; a first paint off the
        -- item overwrites them only where the game takes its values
        local function OwnIdentity()
            if not (sid and S) then return end
            local okN, name = pcall(S.GetSpellName, sid)
            if okN then pcall(b.name.SetText, b.name, name) end
            local okT, t = pcall(S.GetSpellTexture, sid)
            if okT then pcall(b.icon.SetTexture, b.icon, t) end
        end
        if CanAccess(item) and TB.Mirror then
            OwnIdentity()
            if pcall(TB.Mirror, b, item, GetTime()) then
                -- 12.2 (71601): a secret bar value went nowhere: the game's timer
                if BarValueSecret(item) then ArmBar(b, item) end
                return
            end
        end
        OwnIdentity()
        b.time:SetText("")
        b.stacks:SetText("")
        ArmBar(b, item)
    end

    -- the bars' look changed (RefreshTracking): their slots follow
    function TB.Restyle122()
        for b, item in pairs(itemOf) do
            local ok, err = pcall(EnsureBarEngine, b, item)
            if not ok then geterrorhandler()(err) end
        end
    end
end

CDM.broken = nil
