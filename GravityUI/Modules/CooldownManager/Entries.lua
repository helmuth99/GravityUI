-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: own entry frames
--   custom spells / racials (only when Blizzard doesn't track them: "native
--   first"), trinket slots, items / item presets and cast-timer buffs.
-- Own frames are plain frames with a CooldownFrameTemplate child, fed by
-- duration objects (secret-safe) or plain item cooldowns, and decorated by
-- the same SkinIcon as Blizzard's frames. Events are registered on demand.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local issecretvalue = CDM.issecretvalue
local ID, Bool, SafeCall = CDM.ID, CDM.Bool, CDM.SafeCall

CDM.ownActive  = {}    -- token -> frame
CDM.buffTimers = {}    -- spellID -> { start, dur }
local free = {}
local Events = {}      -- event owner for the on-demand events

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local function OnEnter(f)
    local d = CDM:PeekFD(f)
    local bar = d and d.barKey and CDM:BarDB(d.barKey)
    if not bar or not bar.tooltip or not d.entry then return end
    GameTooltip:SetOwner(f, "ANCHOR_RIGHT")
    local e = d.entry
    if e.t == "slot" then
        GameTooltip:SetInventoryItem("player", e.slot)
    elseif d.itemID then
        GameTooltip:SetItemByID(d.itemID)
    elseif d.sid then
        GameTooltip:SetSpellByID(d.sid)
    end
    GameTooltip:Show()
end

local function NewOwnFrame()
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(36, 36)
    f.Icon = f:CreateTexture(nil, "ARTWORK")
    f.Icon:SetAllPoints(f)
    f.Cooldown = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    f.Cooldown:SetAllPoints(f)
    f.Cooldown:SetDrawEdge(false)
    f.Cooldown:EnableMouse(false)
    local function Repaint() CDM:UpdateOwnFrame(f) end   -- made once per frame
    f.Cooldown:SetScript("OnCooldownDone", function()
        -- no expiry events for item / spell cooldowns: repaint here
        C_Timer.After(0, Repaint)
    end)
    local over = CreateFrame("Frame", nil, f)
    over:SetAllPoints(f)
    over:SetFrameLevel(f:GetFrameLevel() + 5)
    f.Count = over:CreateFontString(nil, "OVERLAY")
    f.Count:SetFontObject(GameFontHighlightSmall)   -- a font must exist before any SetText
    f:EnableMouse(false)
    f:SetScript("OnEnter", OnEnter)
    f:SetScript("OnLeave", GameTooltip_Hide)
    CDM:FD(f).own = true
    return f
end

function CDM:AcquireOwn(token, key, entry)
    local f = self.ownActive[token]
    if not f then
        f = table.remove(free) or NewOwnFrame()
        self.ownActive[token] = f
    end
    local d = self:FD(f)
    d.entry, d.token, d.barKey = entry, token, key
    return f
end

function CDM:ReleaseUnusedOwn(used)
    for token, f in pairs(self.ownActive) do
        if not used[token] then
            self.ownActive[token] = nil
            local d = self:FD(f)
            if d.procSig then
                self:StopGlow(d.glow, "gcdmproc")
                d.procSig = nil
            end
            self.procOn[f] = nil
            d.anchor, d.entry, d.token, d.sid, d.ids, d.itemID = nil, nil, nil, nil, nil, nil
            f:Hide()
            f:ClearAllPoints()
            f:SetParent(UIParent)
            free[#free + 1] = f
        end
    end
end

-------------------------------------------------------------------------------
-- Presence ("does this entry show right now?")
-------------------------------------------------------------------------------
local function OnUseItem(itemID)
    if not C_Item or not C_Item.GetItemSpell then return true end
    local ok, name, spellID = pcall(C_Item.GetItemSpell, itemID)
    if not ok then return true end
    if issecretvalue(name) or issecretvalue(spellID) then return true end
    return (name ~= nil) or (spellID ~= nil)
end

local function ItemCount(id)
    if not C_Item or not C_Item.GetItemCount then return 0 end
    local n = SafeCall(C_Item.GetItemCount, id, false, true)
    return type(n) == "number" and n or 0
end

-- ("is any variant of this spell tracked natively": id, override, base)
local function NativelyAny(id)
    local n = CDM.nativeIDs
    if not n then return false end
    if n[id] then return true end
    if C_Spell then
        local o = C_Spell.GetOverrideSpell and ID(SafeCall(C_Spell.GetOverrideSpell, id))
        if o and o ~= id and n[o] then return true end
        local b = C_Spell.GetBaseSpell and ID(SafeCall(C_Spell.GetBaseSpell, id))
        if b and b ~= id and n[b] then return true end
    end
    return false
end

-- variant list of a spell (id, override, base), kept per frame: rebuilt only
-- when the live override / base answer changed (the lookups still run, so
-- overrides stay exact; no table per update)
local function FrameVariants(d, id)
    local o, b
    if C_Spell then
        o = C_Spell.GetOverrideSpell and ID(SafeCall(C_Spell.GetOverrideSpell, id))
        b = C_Spell.GetBaseSpell and ID(SafeCall(C_Spell.GetBaseSpell, id))
    end
    local t = d.varList
    if t and d.varId == id and d.varO == o and d.varB == b then return t end
    t = { id }
    if o and o ~= id then t[#t + 1] = o end
    if b and b ~= id then t[#t + 1] = b end
    d.varList, d.varId, d.varO, d.varB = t, id, o, b
    return t
end

function CDM:OwnPresent(entry, key)
    local bar = self:BarDB(key)
    if not bar then return false end
    local t = entry.t
    if t == "spell" then
        -- on buff bars a spell entry only routes Blizzard's buff icon (no own frame)
        if self:BarFamily(key) == "buff" then return false end
        local id = ID(entry.id)
        if not id or NativelyAny(id) then return false end
        return self:IsKnownSpell(id)
    elseif t == "racial" then
        local id = self:ResolveRacial()
        return id ~= nil and not NativelyAny(id)
    elseif t == "slot" then
        local itemID = ID(GetInventoryItemID("player", entry.slot))
        if not itemID then return false end
        if self.nativeSlots and self.nativeSlots[entry.slot] then return false end
        return bar.showPassive or OnUseItem(itemID)
    elseif t == "item" then
        local id = ID(entry.id)
        if not id then return false end
        return not bar.hideMissing or ItemCount(id) > 0
    elseif t == "preset" then
        local id = self:ResolvePreset(entry.key)
        if not id then return false end
        return not bar.hideMissing or ItemCount(id) > 0
    elseif t == "buff" then
        local tm = self.buffTimers[entry.id]
        return tm ~= nil and GetTime() < tm.start + tm.dur
    end
    return false
end

-------------------------------------------------------------------------------
-- Cooldown painting
-------------------------------------------------------------------------------
local function ClearCD(cd)
    pcall(cd.Clear, cd)
end

-- Change-checked writes on OUR frame's own widgets (nobody else writes them).
-- Secret values are passed straight through and reset the cache.
local function SetCount(f, d, v)
    if issecretvalue(v) then
        d.countVal = nil
        f.Count:SetText(v)
        return
    end
    if d.countVal == v then return end
    d.countVal = v
    f.Count:SetText(v)
end

local function SetDesat(f, d, on)
    on = on and true or false
    if d.desatVal == on then return end
    d.desatVal = on
    f.Icon:SetDesaturated(on)
end

local function SetIcon(f, d, tex)
    if issecretvalue(tex) then
        d.texVal = nil
        f.Icon:SetTexture(tex)
        return
    end
    if d.texVal == tex then return end
    d.texVal = tex
    f.Icon:SetTexture(tex)
end

local function PushSpell(f, d, sid, bar)
    local cd = f.Cooldown
    local S = C_Spell
    local okI, info = pcall(S.GetSpellCooldown, sid)
    if not okI or issecretvalue(info) then info = nil end
    local active = info and Bool(info.isActive, false)
    local gcd = info and Bool(info.isOnGCD, false)
    local okC, ch = false, nil
    if S.GetSpellCharges then okC, ch = pcall(S.GetSpellCharges, sid) end
    if not okC or issecretvalue(ch) then ch = nil end
    local maxC = ch and ch.maxCharges
    if issecretvalue(maxC) then maxC = nil end
    local desat = false
    if type(maxC) == "number" and maxC > 1 then
        SetCount(f, d, ch.currentCharges)       -- secret passes straight through
        local recharging = Bool(ch.isActive, false)
        if recharging and S.GetSpellChargeDuration then
            local dur = SafeCall(S.GetSpellChargeDuration, sid)
            if dur then cd:SetCooldownFromDurationObject(dur) else ClearCD(cd) end
        else
            ClearCD(cd)
        end
        desat = active and not gcd
    else
        SetCount(f, d, "")
        if active and not gcd then
            local dur = S.GetSpellCooldownDuration and SafeCall(S.GetSpellCooldownDuration, sid)
            if dur then
                cd:SetCooldownFromDurationObject(dur)
            elseif info and not issecretvalue(info.startTime) and not issecretvalue(info.duration) then
                cd:SetCooldown(info.startTime or 0, info.duration or 0)
            end
            desat = true
        else
            ClearCD(cd)
        end
    end
    SetDesat(f, d, desat and bar.desaturate ~= false)
end

local function PushItemCD(f, start, dur, enable, bar)
    local cd = f.Cooldown
    if issecretvalue(start) or issecretvalue(dur) or issecretvalue(enable) then
        pcall(cd.SetCooldown, cd, start, dur)
        return false
    end
    local on = (enable == 1 or enable == true) and type(dur) == "number" and dur > 1.5
    if on then cd:SetCooldown(start, dur) else ClearCD(cd) end
    return on and bar.desaturate ~= false
end

function CDM:UpdateOwnFrame(f)
    local d = self:PeekFD(f)
    local e = d and d.entry
    local bar = e and self:BarDB(d.barKey)
    if not bar then return end
    local cd = f.Cooldown
    if d.revVal ~= false then
        d.revVal = false
        cd:SetReverse(false)
    end
    d.sid, d.itemID, d.ids = nil, nil, nil
    local t = e.t
    if t == "spell" or t == "racial" then
        local sid = (t == "racial") and self:ResolveRacial() or ID(e.id)
        if not sid then return end
        d.sid, d.ids = sid, FrameVariants(d, sid)
        SetIcon(f, d, self:SpellIcon(sid) or 134400)
        PushSpell(f, d, sid, bar)
    elseif t == "slot" then
        local itemID = ID(GetInventoryItemID("player", e.slot))
        d.itemID = itemID
        SetIcon(f, d, GetInventoryItemTexture("player", e.slot) or 136528)
        SetCount(f, d, "")
        local start, dur, enable = GetInventoryItemCooldown("player", e.slot)
        SetDesat(f, d, PushItemCD(f, start, dur, enable, bar))
        if itemID and C_Item and C_Item.GetItemSpell then
            local _, sid = pcall(C_Item.GetItemSpell, itemID)
            if ID(sid) then d.ids = { sid } end
        end
    elseif t == "item" or t == "preset" then
        local id = (t == "item") and ID(e.id) or self:ResolvePreset(e.key)
        if not id then return end
        d.itemID = id
        SetIcon(f, d, self:ItemIcon(id) or 134400)
        local n = ItemCount(id)
        SetCount(f, d, (bar.itemCount and n > 0) and n or "")
        local start, dur, enable = 0, 0, 0
        if C_Container and C_Container.GetItemCooldown then
            start, dur, enable = C_Container.GetItemCooldown(id)
        end
        local desat = PushItemCD(f, start, dur, enable, bar)
        SetDesat(f, d, desat or n == 0)
    elseif t == "buff" then
        local sid = ID(e.id)
        d.sid, d.ids = sid, sid and { sid } or nil
        SetIcon(f, d, self:SpellIcon(sid) or 134400)
        SetCount(f, d, "")
        SetDesat(f, d, false)
        local tm = sid and self.buffTimers[sid]
        if tm then
            d.revVal = true
            cd:SetReverse(true)
            cd:SetCooldown(tm.start, tm.dur)
        else
            ClearCD(cd)
        end
    end
    if d.keyText and bar.keybind.show then self:SetKeyText(d, self:KeyForFrame(d) or "") end
    if d.cdFontPending then self:StyleCountdown(f) end
end

function CDM:UpdateAllOwn()
    if self.Swapping() then return end   -- Forever dual-spec switch: no cooldown queries
    for _, f in pairs(self.ownActive) do
        local ok, err = pcall(self.UpdateOwnFrame, self, f)
        if not ok then geterrorhandler()(err) end
    end
end

-- one coalesced next-frame repaint for bursts of cooldown / charge / bag /
-- cast events (they often arrive several per frame)
local ownPending = false
local function FlushOwn()
    ownPending = false
    CDM:UpdateAllOwn()
end
local function QueueAllOwn()
    if ownPending then return end
    ownPending = true
    C_Timer.After(0, FlushOwn)
end

-------------------------------------------------------------------------------
-- Cast-timer buffs
-------------------------------------------------------------------------------
-- cached list; rebuilt when the entries / bars change (CDM:Changed bumps
-- orderGen), the spec changes or the spec store is swapped (profile)
local buffList, buffGen, buffSpec, buffStore = {}, nil, nil, nil
local function BuffEntries()
    local s = CDM:SpecDB(false)
    if buffGen == (CDM.orderGen or 0) and buffSpec == CDM.specID and buffStore == s then
        return buffList
    end
    local out = {}
    buffList, buffGen, buffSpec, buffStore = out, CDM.orderGen or 0, CDM.specID, s
    if not s then return out end
    for key, b in pairs(s.bars) do
        if CDM:BarDB(key) and CDM:BarFamily(key) == "buff" then
            for _, e in ipairs(b.entries or {}) do
                if e.t == "buff" and ID(e.id) and (tonumber(e.dur) or 0) > 0 then out[#out + 1] = e end
            end
        end
    end
    return out
end

local function ReanchorFast() CDM:QueueReanchor(true) end

local function OnCast(_, _, unit, _, spellID)
    if unit ~= "player" or issecretvalue(spellID) or not ID(spellID) then return end
    local base = C_Spell and C_Spell.GetBaseSpell and ID(SafeCall(C_Spell.GetBaseSpell, spellID))
    local started = false
    for _, e in ipairs(BuffEntries()) do
        if e.id == spellID or e.id == base then
            CDM.buffTimers[e.id] = { start = GetTime(), dur = tonumber(e.dur) }
            started = true
            C_Timer.After(tonumber(e.dur) + 0.05, ReanchorFast)
        end
    end
    if started then CDM:QueueReanchor(true) end
    if next(CDM.ownActive) then QueueAllOwn() end
end

-------------------------------------------------------------------------------
-- On-demand events
-------------------------------------------------------------------------------
local function OnCooldownEvent()
    QueueAllOwn()
end

local function OnBags()
    QueueAllOwn()
    -- "hide if missing" items may appear / disappear
    if CDM.anyHideMissing then CDM:QueueReanchor() end
end

local function OnOverlay(_, event, spellID)
    if issecretvalue(spellID) then return end
    for _, f in pairs(CDM.ownActive) do
        local d = CDM:PeekFD(f)
        if d and d.sid and d.sid == spellID then
            CDM.procOn[f] = (event == "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW") or nil
            CDM:UpdateProcGlow(f)
        end
    end
end

local registered = false
function CDM:RefreshOwnEvents()
    if not self.isSetup then return end
    local want = next(self.ownActive) ~= nil or #BuffEntries() > 0
    if want == registered then return end
    registered = want
    if want then
        for _, ev in ipairs({ "SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_CHARGES", "BAG_UPDATE_COOLDOWN" }) do
            pcall(GUI.RegisterEvent, GUI, ev, Events, OnCooldownEvent)
        end
        pcall(GUI.RegisterEvent, GUI, "BAG_UPDATE_DELAYED", Events, OnBags)
        pcall(GUI.RegisterEvent, GUI, "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", Events, OnOverlay)
        pcall(GUI.RegisterEvent, GUI, "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", Events, OnOverlay)
        pcall(GUI.RegisterUnitEvent, GUI, "UNIT_SPELLCAST_SUCCEEDED", Events, OnCast, "player")
    else
        GUI:UnregisterAllEvents(Events)
        GUI:UnregisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", Events)
    end
end

function CDM:SetupEntries()
    self:RefreshOwnEvents()
end

CDM.broken = nil
