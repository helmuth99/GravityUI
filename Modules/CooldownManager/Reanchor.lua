-------------------------------------------------------------------------------
-- GravityUI v2 - Cooldown Manager: identity, routing and the reanchor pass
--
-- One throttled pass (CDM:QueueReanchor) does everything:
--   collect   every active viewer item -> identity (cooldownID keyed) -> bar
--   inject    own frames for entries Blizzard doesn't track ("native first")
--   sort      user order (entry index), then Blizzard's layoutIndex
--   overflow  icons beyond "max icons" move to another bar for this pass only
--   apply     layout, skin, alpha; unclaimed Blizzard frames are parked
--
-- Identity never trusts secret or missing data: a blind read returns nothing
-- and is not cached; the clean spell id per cooldownID heals on every clean
-- read. The route map is rebuilt only when the user's lists change.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local issecretvalue = CDM.issecretvalue
local ID, SafeCall = CDM.ID, CDM.SafeCall

CDM.claimed      = {}    -- frame -> FD of every icon placed by the last pass
CDM.viewerCounts = {}    -- viewer name -> active frames seen
CDM.passGen      = 0
CDM.resGen       = 0

local cleanSid = {}      -- cooldownID -> last clean live spell id

-------------------------------------------------------------------------------
-- Identity
-------------------------------------------------------------------------------
local function FieldRead(t, k)
    local ok, v = pcall(function() return t[k] end)
    if not ok or issecretvalue(v) then return nil end
    return v
end

local function CooldownID(f)
    local id = ID(FieldRead(f, "cooldownID"))
    if id then return id end
    local ci = FieldRead(f, "cooldownInfo")
    if type(ci) == "table" then return ID(FieldRead(ci, "cooldownID")) end
    return nil
end

-- returns the frame's clean id list and its canonical (base) spell id
function CDM:ResolveFrame(f)
    local d = self:FD(f)
    local cdID = CooldownID(f)
    local live
    if f.GetSpellID then
        local ok, v = pcall(f.GetSpellID, f)
        if ok then live = ID(v) end
    end
    if cdID and live then cleanSid[cdID] = live end
    if d.cdID == cdID and d.resGen == self.resGen and d.ids and (live == nil or d.live == live) then
        return d.ids, d.sid
    end

    local ids, seen = {}, {}
    local function add(v)
        v = ID(v)
        if v and not seen[v] then
            seen[v] = true
            ids[#ids + 1] = v
        end
    end
    local info
    if cdID and C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo then
        local ok, v = pcall(C_CooldownViewer.GetCooldownViewerCooldownInfo, cdID)
        if ok and type(v) == "table" and not issecretvalue(v) then info = v end
    end
    add(live)
    local base
    d.equipSlot = nil
    if info then
        add(FieldRead(info, "overrideSpellID"))
        add(FieldRead(info, "spellID"))
        local linked = FieldRead(info, "linkedSpellIDs")
        if type(linked) == "table" then
            for _, l in ipairs(linked) do add(l) end
        end
        base = ID(FieldRead(info, "spellID"))
        d.equipSlot = ID(FieldRead(info, "equipSlot"))
    end
    if cdID and not live then add(cleanSid[cdID]) end
    local n = #ids
    if C_Spell then
        for i = 1, n do
            if C_Spell.GetBaseSpell then add(SafeCall(C_Spell.GetBaseSpell, ids[i])) end
            if C_Spell.GetOverrideSpell then add(SafeCall(C_Spell.GetOverrideSpell, ids[i])) end
        end
    end
    local sid = base or ids[1]
    if #ids == 0 then
        -- nothing readable (login, spec swap, secret window): never cache a blind answer
        d.cdID, d.ids, d.sid = nil, nil, nil
        return ids, nil
    end
    d.cdID, d.resGen, d.ids, d.sid, d.live = cdID, self.resGen, ids, sid, live
    return ids, sid
end

local function LayoutIndex(f, d)
    local li = FieldRead(f, "layoutIndex")
    if type(li) == "number" then
        d.lastLI, d.lastLICd = li, d.cdID
        return li
    end
    -- not laid out yet: hold the last position only while the frame shows the same spell
    if d.lastLI and d.lastLICd == d.cdID then return d.lastLI end
    return 999
end

local function IsShown(f)
    local ok, v = pcall(f.IsShown, f)
    if not ok then return false end
    if issecretvalue(v) then return true end
    return v and true or false
end

-- buff items: only active ones take a slot (inactive ones may stay shown when
-- Blizzard's "hide when inactive" is off; unknown / secret = active)
local function BuffActive(f)
    if not f.IsActive then return true end
    local ok, v = pcall(f.IsActive, f)
    if not ok or issecretvalue(v) then return true end
    return v and true or false
end

-------------------------------------------------------------------------------
-- Route map (per viewer family: the same spell can be a cooldown and a buff)
-------------------------------------------------------------------------------
local exact = { cd = {}, buff = {} }
local variant = { cd = {}, buff = {} }
local orderIndex = {}    -- barKey -> { [spellID] = index, ["k:" .. entryKey] = index }

function CDM:BuildRoute()
    wipe(exact.cd); wipe(exact.buff); wipe(variant.cd); wipe(variant.buff)
    wipe(orderIndex)
    local s = self:SpecDB(false)
    -- built-ins first, custom bars later: later bars win
    for _, key in ipairs(self:BarKeys()) do
        local fam = self:BarFamily(key)
        local idx = {}
        orderIndex[key] = idx
        local b = s and s.bars[key]
        for i, e in ipairs(b and b.entries or {}) do
            local ek = self:EntryKey(e)
            if ek then idx["k:" .. ek] = idx["k:" .. ek] or i end
            local id = e.t == "spell" and ID(e.id)
            if id then
                exact[fam][id] = key
                idx[id] = idx[id] or i
                if C_Spell then
                    for _, fn in ipairs({ C_Spell.GetOverrideSpell, C_Spell.GetBaseSpell }) do
                        local v = fn and ID(SafeCall(fn, id))
                        if v and v ~= id then
                            variant[fam][v] = variant[fam][v] or key
                            idx[v] = idx[v] or i
                        end
                    end
                end
            end
        end
    end
    self.routeDirty = false
    self.routeSpec = self.specID
    self.routeGen = self.resGen
end

local function RouteFor(fam, ids)
    local ex, va = exact[fam], variant[fam]
    for _, id in ipairs(ids) do
        local k = ex[id]
        if k then return k end
    end
    for _, id in ipairs(ids) do
        local k = va[id]
        if k then return k end
    end
    return nil
end

local function OrderFor(key, ids)
    local idx = orderIndex[key]
    if not idx then return nil end
    for _, id in ipairs(ids) do
        local i = idx[id]
        if i then return i end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Sorting
-------------------------------------------------------------------------------
local VIEWER_RANK = { EssentialCooldownViewer = 1, UtilityCooldownViewer = 2, BuffIconCooldownViewer = 3 }

local function SortKey(it)
    if it.order then return it.order end
    -- not in the user's list: Blizzard order after the assigned icons
    return 100000 + (VIEWER_RANK[it.viewer] or 4) * 10000 + (it.li or 999)
end

local function Less(a, b)
    local ka, kb = SortKey(a), SortKey(b)
    if ka ~= kb then return ka < kb end
    local la, lb = a.li or 999, b.li or 999
    if la ~= lb then return la < lb end
    return (a.tie or 0) < (b.tie or 0)
end

-------------------------------------------------------------------------------
-- The pass
-------------------------------------------------------------------------------
function CDM:Reanchor()
    if not self.isSetup then return end
    if self:IsSettingsOpen() then return end   -- resumes from the panel's OnHide callback
    if not self.specID then self.specID = self:LiveSpecID() end
    if self.routeDirty or self.routeSpec ~= self.specID or self.routeGen ~= self.resGen then
        self:BuildRoute()
    end
    self.passGen = self.passGen + 1
    local gen = self.passGen
    local s = self:SpecDB(false)
    local hidden = s and s.hidden
    local keys = self:BarKeys()
    local lists = {}
    for _, key in ipairs(keys) do
        lists[key] = {}
        if not self.containers[key] then self:EnsureBar(key) end
    end
    local native, nativeSlots = {}, {}
    local tie = 0

    -- 1. collect Blizzard frames ------------------------------------------------
    for _, info in ipairs(self.VIEWERS) do
        local v = self:Viewer(info.name)
        local pool = v and v.itemFramePool
        if pool and pool.EnumerateActive then
            local count = 0
            for f in pool:EnumerateActive() do
                count = count + 1
                local d = self:FD(f)
                d.blizz, d.viewer, d.isBuff = true, info.name, info.family == "buff"
                self:HookItem(f, info.family)
                local shown = IsShown(f)
                local include
                if info.family == "buff" then
                    include = shown and BuffActive(f)
                else
                    include = shown or FieldRead(f, "cooldownInfo") ~= nil
                end
                local ids, sid = self:ResolveFrame(f)
                for _, id in ipairs(ids) do native[id] = true end
                if d.equipSlot then nativeSlots[d.equipSlot] = true end
                local key
                if include then
                    local isHidden = false
                    if hidden and #ids > 0 then
                        local h = hidden[info.family]
                        for _, id in ipairs(ids) do
                            if h[id] then isHidden = true break end
                        end
                    end
                    if not isHidden then
                        key = (#ids > 0 and RouteFor(info.family, ids)) or info.bar
                        local bd = lists[key] and self:BarDB(key)
                        if not bd or not bd.enabled or self:BarFamily(key) ~= info.family then key = nil end
                    end
                end
                if key then
                    tie = tie + 1
                    local list = lists[key]
                    list[#list + 1] = {
                        frame = f, sid = sid, ids = ids, viewer = info.name,
                        li = LayoutIndex(f, d), order = OrderFor(key, ids), tie = tie,
                    }
                    d.barKey = key
                else
                    d.barKey = nil
                    self:ParkFrame(f)
                end
            end
            self.viewerCounts[info.name] = count
        end
    end
    self.nativeIDs, self.nativeSlots, self.nativeItems = native, nativeSlots, {}

    -- 2. inject own frames -------------------------------------------------------
    local used = {}
    local anyHideMissing = false
    if s then
        for _, key in ipairs(keys) do
            local bar = self:BarDB(key)
            local b = s.bars[key]
            if bar and bar.enabled and b and b.entries then
                if bar.hideMissing then anyHideMissing = true end
                for i, e in ipairs(b.entries) do
                    if self:EntryAllowed(key, e) and self:OwnPresent(e, key) then
                        local token = key .. ":" .. self:EntryKey(e)
                        if not used[token] then
                            used[token] = true
                            local f = self:AcquireOwn(token, key, e)
                            f:SetParent(self.containers[key])
                            f:SetFrameStrata("MEDIUM")
                            f:SetFrameLevel(self.containers[key]:GetFrameLevel() + 2)
                            self:UpdateOwnFrame(f)
                            f:Show()
                            tie = tie + 1
                            local list = lists[key]
                            list[#list + 1] = { frame = f, own = true, entry = e, sid = self:FD(f).sid, order = i, tie = tie }
                        end
                    end
                end
            end
        end
    end
    self.anyHideMissing = anyHideMissing
    self:ReleaseUnusedOwn(used)

    -- 3. sort + overflow -----------------------------------------------------------
    local layout, overflowIn = {}, {}
    for _, key in ipairs(keys) do
        layout[key] = {}
        table.sort(lists[key], Less)
    end
    for _, key in ipairs(keys) do
        local bar = self:BarDB(key)
        local cap = (self:BarFamily(key) == "cd") and (bar.maxIcons or 0) or 0
        local target = bar.overflowTo
        local tbd = (target ~= "" and target ~= key) and self:BarDB(target) or nil
        local canOverflow = tbd and tbd.enabled and (tbd.overflowTo or "") == "" and self:BarFamily(target) == "cd"
        for i, it in ipairs(lists[key]) do
            if cap > 0 and i > cap then
                if canOverflow then
                    overflowIn[target] = overflowIn[target] or {}
                    table.insert(overflowIn[target], it)
                elseif it.own then
                    it.frame:Hide()
                else
                    self:FD(it.frame).barKey = nil
                    self:ParkFrame(it.frame)
                end
            else
                table.insert(layout[key], it)
            end
        end
    end
    for target, list in pairs(overflowIn) do
        for _, it in ipairs(list) do table.insert(layout[target], it) end
    end

    -- 4. apply -----------------------------------------------------------------------
    local prev = self.claimed
    local claimed = {}
    local votes = {}
    for _, key in ipairs(keys) do
        self.barItems[key] = lists[key]
        self.layoutItems[key] = layout[key]
        for _, it in ipairs(layout[key]) do
            local d = self:FD(it.frame)
            d.claimGen = gen
            d.barKey = key
            if not it.own then d.ids, d.sid = it.ids, it.sid end
            claimed[it.frame] = d
        end
        self:LayoutBar(key)
        local alpha = self:BarAlpha(key)
        self.barAlpha[key] = alpha
        for _, it in ipairs(layout[key]) do
            self:SkinIcon(it.frame, key)
            pcall(it.frame.SetAlpha, it.frame, alpha)
            if it.viewer then votes[it.viewer] = votes[it.viewer] or (alpha > 0) end
        end
    end
    -- frames claimed before but gone now (released / re-routed elsewhere)
    for f, d in pairs(prev) do
        if not claimed[f] and d.claimGen ~= gen then
            d.anchor = nil
            if d.procSig then
                self:StopGlow(d.glow, "gcdmproc")
                d.procSig = nil
            end
        end
    end
    self.claimed = claimed
    self:ApplyViewerAlpha(votes)
    self.initialPassDone = true
    self:RefreshOwnEvents()
    GUI:Fire("CDM_UPDATED")
end

CDM.broken = nil
