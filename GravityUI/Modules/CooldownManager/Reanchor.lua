-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: identity, routing and the reanchor pass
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
CDM.passGen      = 0
CDM.resGen       = 0

local cleanSid = {}      -- cooldownID -> last clean live spell id

-------------------------------------------------------------------------------
-- Identity
-------------------------------------------------------------------------------
local function GetField(t, k) return t[k] end

-- (hoisted getter: no closure per read)
local function FieldRead(t, k)
    local ok, v = pcall(GetField, t, k)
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
-- fieldsOnly (12.2): never call the frame's methods, its plain fields only
function CDM:ResolveFrame(f, fieldsOnly)
    local d = self:FD(f)
    local cdID = CooldownID(f)
    local live
    if f.GetSpellID and not fieldsOnly then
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

-- bar currently claiming one of these ids (nil = viewer default)
function CDM:RouteOf(family, ids)
    if self.routeDirty then self:BuildRoute() end
    return RouteFor(family, ids)
end

-------------------------------------------------------------------------------
-- Blizzard's list for a built-in bar (what Blizzard's Cooldown Settings show)
--   1. settings data provider: the ALREADY-BUILT display data only (never the
--      getters that rebuild it - they taint), and only while not dirty
--   2. the viewer's pool (one item per tracked cooldown, also inactive buffs)
--   3. the static category catalog (known spells)
-- Entries: { cdID, sid, ids, known } in Blizzard's order.
-------------------------------------------------------------------------------
local CAT = Enum and Enum.CooldownViewerCategory or {}
local BAR_CATS = {
    cooldowns = { CAT.Essential or 0, CAT.SpecAgnosticEssential or 5, CAT.EquipSlotEssential or 7 },
    utility   = { CAT.Utility or 1 },
    buffs     = { CAT.TrackedBuff or 2, CAT.GroupBuff or 4, CAT.SpecAgnosticTracked or 6, CAT.EquipSlotTracked or 8 },
}
local BAR_VIEWER = { cooldowns = "EssentialCooldownViewer", utility = "UtilityCooldownViewer", buffs = "BuffIconCooldownViewer" }
CDM.BAR_CATS = BAR_CATS
CDM.blizzDirty = true
local blizzCache = {}

-- blizzDirty: every list is stale; blizzBuffDirty: only a pool-read buff list
local function SyncBlizzCache()
    if CDM.blizzDirty then
        wipe(blizzCache)
        CDM.blizzDirty = false
    end
    if CDM.blizzBuffDirty then
        CDM.blizzBuffDirty = false
        local c = blizzCache.buffs
        if c and c.src ~= "settings" then blizzCache.buffs = nil end
    end
end

local function DisplayData()
    local s = _G.CooldownViewerSettings
    if not s or type(s.GetDataProvider) ~= "function" then return nil end
    local ok, p = pcall(s.GetDataProvider, s)
    if not ok or type(p) ~= "table" then return nil end
    if type(p.IsDirty) == "function" then
        local okD, dirty = pcall(p.IsDirty, p)
        if not okD or issecretvalue(dirty) or dirty then return nil end
    end
    if type(p.GetDisplayData) ~= "function" then return nil end
    local okG, dd = pcall(p.GetDisplayData, p)
    if not okG or type(dd) ~= "table" or issecretvalue(dd) then return nil end
    if type(dd.orderedCooldownIDs) ~= "table" or type(dd.cooldownInfoByID) ~= "table" then return nil end
    return dd
end

local function ApiInfo(cdID)
    if not cdID or not C_CooldownViewer or not C_CooldownViewer.GetCooldownViewerCooldownInfo then return nil end
    local ok, info = pcall(C_CooldownViewer.GetCooldownViewerCooldownInfo, cdID)
    if not ok or type(info) ~= "table" or issecretvalue(info) then return nil end
    return info
end

local function MakeEntry(cdID, info, live)
    local ids, seen = {}, {}
    local function add(v)
        v = ID(v)
        if v and not seen[v] then
            seen[v] = true
            ids[#ids + 1] = v
        end
    end
    if info then
        add(FieldRead(info, "overrideSpellID"))
        add(FieldRead(info, "spellID"))
        local linked = FieldRead(info, "linkedSpellIDs")
        if type(linked) == "table" then
            for _, l in ipairs(linked) do add(l) end
        end
    end
    add(live)
    if cdID and not live then add(cleanSid[cdID]) end
    local sid = (info and ID(FieldRead(info, "spellID"))) or ids[1]
    if not sid then return nil end
    local known = info == nil or FieldRead(info, "isKnown") ~= false
    return { cdID = cdID, sid = sid, ids = ids, known = known }
end

function CDM:BlizzardList(key)
    local cats = BAR_CATS[key]
    if not cats then return {}, "none" end
    SyncBlizzCache()
    local c = blizzCache[key]
    if c and c.spec == self.specID then return c.list, c.src end
    local list, src = {}, nil
    local seen = {}

    local dd = DisplayData()
    if dd then
        local want = {}
        for _, cat in ipairs(cats) do want[cat] = true end
        for _, raw in ipairs(dd.orderedCooldownIDs) do
            local cdID = ID(raw)
            local mi = cdID and dd.cooldownInfoByID[cdID]
            local cat = type(mi) == "table" and FieldRead(mi, "category")
            if cat ~= nil and want[cat] and not seen[cdID] then
                seen[cdID] = true
                local e = MakeEntry(cdID, ApiInfo(cdID))
                if e and e.known then list[#list + 1] = e end
            end
        end
        src = "settings"
    end

    if not src then
        local v = self:Viewer(BAR_VIEWER[key])
        local pool = v and v.itemFramePool
        if pool and pool.EnumerateActive then
            local tmp = {}
            for f in pool:EnumerateActive() do
                local cdID = CooldownID(f)
                local live
                if f.GetSpellID then
                    local ok, x = pcall(f.GetSpellID, f)
                    if ok then live = ID(x) end
                end
                local e = MakeEntry(cdID, ApiInfo(cdID), live)
                if e and not (cdID and seen[cdID]) then
                    if cdID then seen[cdID] = true end
                    e.li = LayoutIndex(f, self:FD(f))
                    tmp[#tmp + 1] = e
                end
            end
            table.sort(tmp, function(a, b) return a.li < b.li end)
            if #tmp > 0 then list, src = tmp, "viewer" end
        end
    end

    if not src and C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCategorySet then
        for _, cat in ipairs(cats) do
            local ok, set = pcall(C_CooldownViewer.GetCooldownViewerCategorySet, cat, false)
            if ok and type(set) == "table" and not issecretvalue(set) then
                for _, raw in ipairs(set) do
                    local cdID = ID(raw)
                    if cdID and not seen[cdID] then
                        seen[cdID] = true
                        local e = MakeEntry(cdID, ApiInfo(cdID))
                        if e and e.known then list[#list + 1] = e end
                    end
                end
            end
        end
        src = "catalog"
    end

    -- cached until the lists are marked dirty (an empty read is never cached)
    if #list > 0 then
        blizzCache[key] = { list = list, src = src, spec = self.specID }
    else
        blizzCache[key] = nil
    end
    if key == "buffs" then self.blizzBuffsSrc = src end
    return list, src or "none"
end

-- order lookup of Blizzard's list (cached with the list)
local function BlizzardOrder(key)
    local list = CDM:BlizzardList(key)
    local c = blizzCache[key]
    if c and c.list == list and c.byCD then return c.byCD, c.byID end
    local byCD, byID = {}, {}
    for i, e in ipairs(list) do
        if e.cdID then byCD[e.cdID] = byCD[e.cdID] or i end
        for _, id in ipairs(e.ids) do byID[id] = byID[id] or i end
    end
    if c and c.list == list then c.byCD, c.byID = byCD, byID end
    return byCD, byID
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
--   Scratch tables are reused. Everything published on CDM (barItems,
--   layoutItems, claimed, nativeIDs / nativeSlots) and the item tables come
--   from two alternating buffers: the previous pass's tables stay intact
--   while the next pass builds (they are read during the pass), and readers
--   always look the published tables up fresh.
-------------------------------------------------------------------------------
local buf = {
    { lists = {}, layout = {}, native = {}, slots = {}, items = {} },
    { lists = {}, layout = {}, native = {}, slots = {}, items = {} },
}
local bufIndex = 1
local claimBuf = { CDM.claimed, {} }
local scratch = { synced = {}, blizzOrder = {}, used = {}, overflowIn = {}, votes = {}, keySet = {} }
local itemCount = 0

-- every field is assigned, so a recycled item never carries stale data
local function NewItem(b, frame, sid, ids, viewer, li, order, tie, own, entry)
    itemCount = itemCount + 1
    local it = b.items[itemCount]
    if not it then
        it = {}
        b.items[itemCount] = it
    end
    it.frame, it.sid, it.ids, it.viewer, it.li = frame, sid, ids, viewer, li
    it.order, it.tie, it.own, it.entry = order, tie, own, entry
    return it
end

local function Fresh(t, key)
    local v = t[key]
    if v then wipe(v) else v = {} t[key] = v end
    return v
end

function CDM:Reanchor()
    if not self.isSetup then return end
    -- (runs while Blizzard's settings window is open too: edits there show live;
    -- every write happens from our own deferred driver, never inside their code)
    if not self.specID then self.specID = self:LiveSpecID() end
    if self.routeDirty or self.routeSpec ~= self.specID or self.routeGen ~= self.resGen then
        self:BuildRoute()
    end
    self.passGen = self.passGen + 1
    local gen = self.passGen
    bufIndex = 3 - bufIndex
    local B = buf[bufIndex]
    itemCount = 0
    local s = self:SpecDB(false)
    local hidden = s and s.hidden
    local keys = self:BarKeys()
    local lists = B.lists
    local keySet = scratch.keySet
    wipe(keySet)
    for _, key in ipairs(keys) do
        keySet[key] = true
        Fresh(lists, key)
        if not self.containers[key] then self:EnsureBar(key) end
    end
    -- recycled buffer: drop bars that no longer exist (lists[key] marks a live bar)
    for k in pairs(lists) do
        if not keySet[k] then lists[k] = nil end
    end
    local native, nativeSlots = B.native, B.slots
    wipe(native); wipe(nativeSlots)
    local tie = 0
    -- built-in bars: synced with Blizzard's settings (order) or our own list (content)
    local synced, blizzOrder = scratch.synced, scratch.blizzOrder
    wipe(synced)
    for _, key in ipairs(self.BUILTIN) do
        synced[key] = self:IsSynced(key)
        if synced[key] then
            local byCD, byID = BlizzardOrder(key)
            local bo = blizzOrder[key]
            if not bo then bo = {} blizzOrder[key] = bo end
            bo.byCD, bo.byID = byCD, byID
        end
    end

    -- 1. collect Blizzard frames ------------------------------------------------
    for _, info in ipairs(self.VIEWERS) do
        local v = self:Viewer(info.name)
        local pool = v and v.itemFramePool
        if pool and pool.EnumerateActive then
            -- 12.2: the items refuse our calls, their twins stand in (Twins.lua)
            local iter, st, ctl
            if GUI.is122 and self.TwinFrames then
                iter, st, ctl = self:TwinFrames(pool, info)
            else
                iter, st, ctl = pool:EnumerateActive()
            end
            for f in iter, st, ctl do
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
                    local order = OrderFor(key, ids)
                    if synced[key] then
                        local bo = blizzOrder[key]
                        local bi = d.cdID and bo.byCD[d.cdID]
                        if not bi then
                            for _, id in ipairs(ids) do
                                bi = bo.byID[id]
                                if bi then break end
                            end
                        end
                        order = bi or (order and 50000 + order) or nil
                    elseif synced[key] == false and not order and #ids > 0 then
                        -- own list: Blizzard's new entries are not added automatically
                        key = nil
                    end
                    if key then
                        tie = tie + 1
                        local list = lists[key]
                        list[#list + 1] = NewItem(B, f, sid, ids, info.name, LayoutIndex(f, d), order, tie)
                        d.barKey = key
                    end
                end
                if not key then
                    d.barKey = nil
                    self:ParkFrame(f)
                end
            end
        end
    end
    self.nativeIDs, self.nativeSlots = native, nativeSlots

    -- 2. inject own frames -------------------------------------------------------
    local used = scratch.used
    wipe(used)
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
                            -- own frame: only we parent / level it (re-checked against the live parent)
                            local cont = self.containers[key]
                            local lvl = cont:GetFrameLevel() + 2
                            local od = self:FD(f)
                            if od.ownParent ~= cont or od.ownLvl ~= lvl or f:GetParent() ~= cont then
                                f:SetParent(cont)
                                f:SetFrameStrata("MEDIUM")
                                f:SetFrameLevel(lvl)
                                od.ownParent, od.ownLvl = cont, lvl
                            end
                            self:UpdateOwnFrame(f)
                            f:Show()
                            tie = tie + 1
                            local list = lists[key]
                            list[#list + 1] = NewItem(B, f, self:FD(f).sid, nil, nil, nil,
                                                      synced[key] and (50000 + i) or i, tie, true, e)
                        end
                    end
                end
            end
        end
    end
    self.anyHideMissing = anyHideMissing
    self:ReleaseUnusedOwn(used)

    -- 3. sort + overflow -----------------------------------------------------------
    local layout, overflowIn = B.layout, scratch.overflowIn
    for _, l in pairs(overflowIn) do wipe(l) end
    for _, key in ipairs(keys) do
        Fresh(layout, key)
        table.sort(lists[key], Less)
    end
    for k in pairs(layout) do
        if not keySet[k] then layout[k] = nil end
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
    local claimed = (prev == claimBuf[1]) and claimBuf[2] or claimBuf[1]
    wipe(claimed)
    local votes = scratch.votes
    wipe(votes)
    for _, key in ipairs(keys) do
        self.barItems[key] = lists[key]
        self.layoutItems[key] = layout[key]
        for _, it in ipairs(layout[key]) do
            local d = self:FD(it.frame)
            d.claimGen = gen
            d.barKey = key
            if not it.own then d.ids, d.sid = it.ids, it.sid end
            if GUI.is122 and d.twin then self:SeatTwin(it.frame, key) end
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
    if GUI.is122 and self.TwinsAfterPass then self:TwinsAfterPass() end
    self.initialPassDone = true
    self:RefreshOwnEvents()
    GUI:Fire("CDM_UPDATED")
end

CDM.broken = nil
