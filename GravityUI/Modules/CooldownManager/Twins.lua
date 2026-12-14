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
--                             slot, aura instance), asked for the record's spell
--   secret desaturation    -> Blizzard's own rule from its plain source flags
--                             and the spell's plain isActive / isOnGCD
--   secret "count shown"   -> the count through C_StringUtil.TruncateWhenZero
-- Proc glows: the alert manager hooks (Viewers.lua) hand the item here; the
-- glow runs on its twin (the item's alert frame is restricted too).
-- Tracked Bars: TB.Bind122 / TB.Unbind122 below feed TrackingBars.lua's own
-- StatusBars the same way (hooks on the bar item's parts).
--
-- Rules: no fields on Blizzard frames (weak tables below), hooksecurefunc
-- only, issecretvalue before every test of a value read off an item.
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

-- a secret time on the item: the twin takes the game's timer for it. A
-- cooldown icon's aura time that can't be had shows the spell's own
-- cooldown instead (in the cooldown color: SwipeStyle restyles it per bar).
local function ArmSecret(item, tw, family)
    local cd = tw.Cooldown
    local obj, isAura = SourceTimer(item, tw, family)
    if obj and pcall(cd.SetCooldownFromDurationObject, cd, obj) then return end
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
    if Truncate then
        local ok, s = pcall(Truncate, Field(item, "cooldownChargesCount"))
        if ok then
            pcall(cc.Current.SetText, cc.Current, s)
            return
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
            if tw then tw.Cooldown:Clear() end
        end)
        H(cd, "SetCooldown", function(_, start, dur, mod)
            local tw = TwinFor(item)
            if not tw then return end
            if issecretvalue(start) or issecretvalue(dur) or issecretvalue(mod) then
                ArmSecret(item, tw, family)
                return
            end
            pcall(tw.Cooldown.SetCooldown, tw.Cooldown, start, dur, mod)
        end)
        H(cd, "SetCooldownFromDurationObject", function(_, obj, ...)
            local tw = TwinFor(item)
            if tw then pcall(tw.Cooldown.SetCooldownFromDurationObject, tw.Cooldown, obj, ...) end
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
    if family == "cd" then PlainSwipe(item, tw) end
    local start, dur = item.Cooldown:GetCooldownTimes()
    if not issecretvalue(start) and not issecretvalue(dur) and type(start) == "number" and type(dur) == "number"
        and dur > 0 then
        tw.Cooldown:SetCooldown(start / 1000, dur / 1000)
    else
        tw.Cooldown:Clear()
    end
    if family == "cd" then
        local cc = item.ChargeCount
        local shown = cc:IsShown()
        if not issecretvalue(shown) then tw.ChargeCount:SetShown(shown and true or false) end
        tw.ChargeCount.Current:SetText(cc.Current:GetText())
        local oor = item.OutOfRange:IsShown()
        if not issecretvalue(oor) then tw.OutOfRange:SetShown(oor and true or false) end
    else
        tw.Applications.Applications:SetText(item.Applications.Applications:GetText())
    end
end

local function PrimeOwn(tw, item, family)
    tw.Icon:SetTexture(OwnTexture(item, tw))
    local cd = tw.Cooldown
    if family == "buff" then
        local obj = SourceTimer(item, tw, "buff")
        if not (obj and pcall(cd.SetCooldownFromDurationObject, cd, obj)) then cd:Clear() end
        tw.Applications.Applications:SetText("")
        return
    end
    PlainSwipe(item, tw)
    local st, du = Field(item, "cooldownStartTime"), Field(item, "cooldownDuration")
    if issecretvalue(st) or issecretvalue(du) then
        ArmSecret(item, tw, "cd")
    elseif type(st) == "number" and type(du) == "number" and st > 0 and du > 0 then
        cd:SetCooldown(st, du)
    else
        cd:Clear()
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
-- items are fed by hooks on the items' parts. Secret aura times arm the bar
-- from the aura's duration object (StatusBar:SetTimerDuration).
-------------------------------------------------------------------------------
local TB = CDM.TB
if TB then
    local barOf  = U.WeakTable()     -- bar item -> our bar
    local itemOf = U.WeakTable()     -- our bar -> bar item
    local DIR = Enum and Enum.StatusBarTimerDirection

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
            return
        end
        -- no timer to be had: a full bar while the aura is up
        b.timed = nil
        b.sb:SetMinMaxValues(0, 1)
        b.sb:SetValue(1)
    end

    local function Hook122(item)
        local bar = Field(item, "Bar")
        if bar then
            Hook(bar, "SetMinMaxValues", function(_, mn, mx)
                local b = barOf[item]
                if not b then return end
                if issecretvalue(mn) or issecretvalue(mx) then ArmBar(b, item) return end
                b.armKey, b.armT, b.timed = nil, nil, nil
                pcall(b.sb.SetMinMaxValues, b.sb, mn, mx)
            end)
            Hook(bar, "SetValue", function(_, v)
                local b = barOf[item]
                if not b then return end
                if issecretvalue(v) then ArmBar(b, item) return end
                if not b.timed then pcall(b.sb.SetValue, b.sb, v) end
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
                    if b then pcall(b.icon.SetTexture, b.icon, t) end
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
    end

    -- a bar took another item: hooks, then one paint (read off the item while
    -- it answers, else from its record and the game's timers)
    function TB.Bind122(b, item)
        TB.Unbind122(b)
        local prev = barOf[item]
        if prev and prev ~= b then itemOf[prev] = nil end
        barOf[item], itemOf[b] = b, item
        b.armKey, b.armT, b.timed = nil, nil, nil
        Hook122(item)
        if CanAccess(item) and TB.Mirror and pcall(TB.Mirror, b, item, GetTime()) then return end
        local sid = RecordSpell(item, nil, CD_KEYS)
        local S = C_Spell
        if sid and S then
            local okN, name = pcall(S.GetSpellName, sid)
            if okN then pcall(b.name.SetText, b.name, name) end
            local okT, t = pcall(S.GetSpellTexture, sid)
            if okT then pcall(b.icon.SetTexture, b.icon, t) end
        end
        b.time:SetText("")
        b.stacks:SetText("")
        ArmBar(b, item)
    end
end

CDM.broken = nil
