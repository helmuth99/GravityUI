-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: store
--   bars (built-in + custom), typed entry lists per spec, hidden spells,
--   racial / item presets, repopulate and cross-spec sync.
--
-- Entries are typed tables (never id encodings), stored per spec and bar:
--   { t = "spell",  id = 12345 }          spell (Blizzard-tracked or own frame)
--   { t = "racial" }                      first racial ability of the character
--   { t = "slot",   slot = 13 }           equipment slot (trinkets)
--   { t = "item",   id = 5512 }           item by id
--   { t = "preset", key = "healthstone" } item family (best owned variant)
--   { t = "buff",   id = 12345, dur = 20 } cast-timer buff (buff bars)
-- Lists live in the profile keyed by specID and are only written by the
-- options; nothing here relies on array defaults.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local U = GUI.Utils
local ID, SafeCall = CDM.ID, CDM.SafeCall

-------------------------------------------------------------------------------
-- Spell / item info
-------------------------------------------------------------------------------
function CDM:SpellName(id)
    id = ID(id)
    if not id or not C_Spell or not C_Spell.GetSpellName then return nil end
    return SafeCall(C_Spell.GetSpellName, id)
end

function CDM:SpellIcon(id)
    id = ID(id)
    if not id or not C_Spell or not C_Spell.GetSpellTexture then return nil end
    return SafeCall(C_Spell.GetSpellTexture, id)
end

function CDM:ItemName(id)
    id = ID(id)
    if not id or not C_Item then return nil end
    return SafeCall(C_Item.GetItemNameByID, id)
end

function CDM:ItemIcon(id)
    id = ID(id)
    if not id or not C_Item then return nil end
    return SafeCall(C_Item.GetItemIconByID, id)
end

function CDM:IsKnownSpell(id)
    id = ID(id)
    if not id then return false end
    local SB = C_SpellBook
    if SB and SB.IsSpellKnownOrInSpellBook then
        if SafeCall(SB.IsSpellKnownOrInSpellBook, id) then return true end
        local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
        if bank and SafeCall(SB.IsSpellKnownOrInSpellBook, id, bank) then return true end
    end
    if IsPlayerSpell and SafeCall(IsPlayerSpell, id) then return true end
    if IsSpellKnown and SafeCall(IsSpellKnown, id) then return true end
    return false
end

-------------------------------------------------------------------------------
-- Presets
-------------------------------------------------------------------------------
-- race file token -> active racial abilities (first known one wins)
CDM.RACIALS = {
    Human = { 59752 }, Dwarf = { 20594 }, NightElf = { 58984 }, Gnome = { 20589 },
    Draenei = { 28880, 59542, 59543, 59544, 59545, 59547, 59548, 121093, 370626 },
    Worgen = { 68992 }, Pandaren = { 107079 },
    Orc = { 20572, 33697, 33702 }, Scourge = { 7744 }, Tauren = { 20549 }, Troll = { 26297 },
    BloodElf = { 28730, 25046, 50613, 69179, 80483, 129597, 155145, 202719, 232633 },
    Goblin = { 69041, 69070 }, Nightborne = { 260364 }, HighmountainTauren = { 255654 },
    VoidElf = { 256948 }, LightforgedDraenei = { 255647 }, ZandalariTroll = { 291944 },
    KulTiran = { 287712 }, DarkIronDwarf = { 265221 }, Vulpera = { 312411 }, MagharOrc = { 274738 },
    Mechagnome = { 312924 }, Dracthyr = { 368970, 357214 }, EarthenDwarf = { 436344 },
    -- Haranir: Thorn Bloom (ChrRaces lists the race file as "Harronir"; both spellings covered)
    Harronir = { 1237885 }, Haranir = { 1237885 },
}

-- item families (first owned id is shown, the first id is the identity)
CDM.PRESETS = {
    healthstone = { label = "Healthstone", ids = { 5512, 224464 } },
}
CDM.PRESET_ORDER = { "healthstone" }

if GUI.isForever then
    -- WoW Forever (classic content): classic racial ids, healthstone ranks (best first)
    for race, ids in pairs({ Human = { 20600 }, NightElf = { 20580 }, Troll = { 20554, 26296 } }) do
        local list = CDM.RACIALS[race]
        for _, id in ipairs(ids) do list[#list + 1] = id end
    end
    CDM.PRESETS.healthstone.ids = { 19013, 19012, 9421, 19011, 19010, 5510, 19009, 19008, 5509,
                                    19007, 19006, 5511, 19005, 19004, 5512 }
end

local racialCache, racialGen
function CDM:ResolveRacial()
    if racialGen == (self.resGen or 0) and racialCache ~= nil then return racialCache or nil end
    racialGen = self.resGen or 0
    racialCache = false
    local _, raceFile = UnitRace("player")
    local list = raceFile and self.RACIALS[raceFile]
    if list then
        for _, id in ipairs(list) do
            if self:IsKnownSpell(id) then racialCache = id return id end
        end
    end
    for _, ids in pairs(self.RACIALS) do
        for _, id in ipairs(ids) do
            if self:IsKnownSpell(id) then racialCache = id return id end
        end
    end
    return nil
end

-- best owned item of a preset (falls back to the first id)
function CDM:ResolvePreset(key)
    local p = self.PRESETS[key]
    if not p then return nil end
    if C_Item and C_Item.GetItemCount then
        for _, id in ipairs(p.ids) do
            local n = SafeCall(C_Item.GetItemCount, id, false, true)
            if n and n > 0 then return id end
        end
    end
    return p.ids[1]
end

-------------------------------------------------------------------------------
-- Entries
-------------------------------------------------------------------------------
local ENTRY_FAMILY = { racial = "cd", slot = "cd", item = "cd", preset = "cd", buff = "buff" }

function CDM:EntryKey(e)
    if type(e) ~= "table" then return nil end
    if e.t == "spell" then return "spell:" .. tostring(e.id) end
    if e.t == "racial" then return "racial" end
    if e.t == "slot" then return "slot:" .. tostring(e.slot) end
    if e.t == "item" then return "item:" .. tostring(e.id) end
    if e.t == "preset" then return "preset:" .. tostring(e.key) end
    if e.t == "buff" then return "buff:" .. tostring(e.id) end
    return nil
end

-- can this entry live on that bar?
function CDM:EntryAllowed(key, e)
    if type(e) ~= "table" then return false end
    local fam = self:BarFamily(key)
    if e.t == "spell" then return ID(e.id) ~= nil end
    return ENTRY_FAMILY[e.t] == fam
end

-- name, icon, short type text
function CDM:EntryInfo(e)
    if type(e) ~= "table" then return "?", nil, "" end
    if e.t == "spell" then
        return self:SpellName(e.id) or ("Spell " .. tostring(e.id)), self:SpellIcon(e.id), "Spell " .. tostring(e.id)
    elseif e.t == "buff" then
        return self:SpellName(e.id) or ("Spell " .. tostring(e.id)), self:SpellIcon(e.id),
            ("Cast timer %ss"):format(tostring(e.dur or 0))
    elseif e.t == "racial" then
        local id = self:ResolveRacial()
        return id and self:SpellName(id) or "Racial ability", id and self:SpellIcon(id) or 136243, "Racial"
    elseif e.t == "slot" then
        local itemID = GetInventoryItemID("player", e.slot)
        local tex = GetInventoryItemTexture("player", e.slot)
        local label = (e.slot == 13 and "Trinket 1") or (e.slot == 14 and "Trinket 2") or ("Slot " .. tostring(e.slot))
        return (itemID and self:ItemName(itemID)) or label, tex or 136528, label
    elseif e.t == "item" then
        return self:ItemName(e.id) or ("Item " .. tostring(e.id)), self:ItemIcon(e.id), "Item " .. tostring(e.id)
    elseif e.t == "preset" then
        local p = self.PRESETS[e.key]
        local id = self:ResolvePreset(e.key)
        return p and p.label or tostring(e.key), id and self:ItemIcon(id), "Item preset"
    end
    return "?", nil, ""
end

function CDM:GetEntries(key, create)
    local b = self:BarSpecDB(key, create)
    return b and b.entries or nil
end

-- index of an entry with the same identity on a bar
function CDM:FindEntry(key, ek)
    local list = self:GetEntries(key)
    if not list then return nil end
    for i, e in ipairs(list) do
        if self:EntryKey(e) == ek then return i, e end
    end
    return nil
end

-- remove an identity from every bar of a family (claim semantics: one home)
function CDM:ReleaseEntry(family, ek, exceptKey)
    local s = self:SpecDB(false)
    if not s then return end
    for barKey, b in pairs(s.bars) do
        if barKey ~= exceptKey and self:BarDB(barKey) and self:BarFamily(barKey) == family and b.entries then
            for i = #b.entries, 1, -1 do
                if self:EntryKey(b.entries[i]) == ek then table.remove(b.entries, i) end
            end
        end
    end
end

function CDM:IsHidden(family, id)
    local s = self:SpecDB(false)
    id = ID(id)
    return s and id and s.hidden[family][id] and true or false
end

function CDM:SetHidden(family, id, hidden)
    id = ID(id)
    if not id then return end
    local s = self:SpecDB(true)
    if not s then return end
    s.hidden[family][id] = hidden and true or nil
    self:Changed()
end

function CDM:HiddenList(family)
    local out = {}
    local s = self:SpecDB(false)
    if s then
        for id in pairs(s.hidden[family]) do out[#out + 1] = id end
    end
    table.sort(out)
    return out
end

-- Add (or move) an entry to the end of a bar (or before index `at`)
function CDM:AddEntry(key, e, at)
    if not self.specID then
        self:Print("Your " .. self.SPEC_WORD .. " is not known yet - try again in a moment.")
        return false
    end
    if not self:EntryAllowed(key, e) then return false end
    local fam = self:BarFamily(key)
    local ek = self:EntryKey(e)
    self:ReleaseEntry(fam, ek, key)
    local list = self:GetEntries(key, true)
    local idx = self:FindEntry(key, ek)
    if idx then table.remove(list, idx) end
    if e.t == "spell" or e.t == "buff" then
        local s = self:SpecDB(true)
        s.hidden[fam][e.id] = nil
    end
    if at and at >= 1 and at <= #list + 1 then
        table.insert(list, at, e)
    else
        list[#list + 1] = e
    end
    self:Changed()
    return true
end

function CDM:RemoveEntry(key, e)
    local list = self:GetEntries(key)
    if not list then return end
    for i = #list, 1, -1 do
        if list[i] == e then table.remove(list, i) end
    end
    self:Changed()
end

-- Remove a displayed icon: own entries are deleted, Blizzard-tracked spells
-- on a custom bar go back to their default bar, on a built-in bar they are
-- hidden (otherwise Blizzard's frame would come straight back).
function CDM:RemoveDisplayed(key, item)
    if not item then return end
    local fam = self:BarFamily(key)
    if item.entry and (item.own or not item.live or item.entry.t ~= "spell" or not self:IsBuiltin(key)) then
        self:RemoveEntry(key, item.entry)
        return
    end
    local sid = ID(item.sid) or (item.entry and ID(item.entry.id))
    if not sid then return end
    if item.entry then self:ReleaseEntry(fam, self:EntryKey(item.entry)) end
    self:ReleaseEntry(fam, "spell:" .. sid)
    self:SetHidden(fam, sid, true)
end

-- Move a displayed icon to another bar of the same family
function CDM:MoveDisplayed(key, item, toKey)
    if not item or key == toKey or self:BarFamily(toKey) ~= self:BarFamily(key) then return end
    if item.entry then
        local list = self:GetEntries(key)
        if list then
            for i = #list, 1, -1 do if list[i] == item.entry then table.remove(list, i) end end
        end
        self:AddEntry(toKey, item.entry)
    elseif ID(item.sid) then
        self:AddEntry(toKey, { t = "spell", id = item.sid })
    end
end

-- New order from the icon strip: items = { { entry = e | nil, sid = n }, ... }
function CDM:ReorderBar(key, items)
    local list = self:GetEntries(key, true)
    if not list then return end
    local used, out = {}, {}
    local byKey = {}
    for _, e in ipairs(list) do
        local ek = self:EntryKey(e)
        if ek and not byKey[ek] then byKey[ek] = e end
    end
    for _, it in ipairs(items) do
        local e = it.entry
        if not e and ID(it.sid) then
            e = byKey["spell:" .. it.sid] or { t = "spell", id = it.sid }
        end
        if e and not used[e] then
            used[e] = true
            out[#out + 1] = e
        end
    end
    -- entries that are not displayed right now (unlearned, missing items) keep their place at the end
    for _, e in ipairs(list) do
        if not used[e] then out[#out + 1] = e end
    end
    wipe(list)
    for i, e in ipairs(out) do list[i] = e end
    self:Changed()
end

-------------------------------------------------------------------------------
-- Bars
-------------------------------------------------------------------------------
function CDM:CreateBar(barType, name)
    if not self.FAMILY[barType] then barType = "cooldowns" end
    local db = self.db
    if #db.customOrder >= self.MAX_CUSTOM_BARS then
        self:Print(("You can create up to %d own groups."):format(self.MAX_CUSTOM_BARS))
        return nil
    end
    local key
    repeat
        key = "custom" .. db.nextCustomId
        db.nextCustomId = db.nextCustomId + 1
    until not db.bars[key] and not (GUI.db.profile.movers[self:MoverKey(key)])
    local d = self.BarDefaults(barType)
    d.type = barType
    name = name and U.Trim(name) or ""
    d.name = (name ~= "") and name or ("Group " .. (#db.customOrder + 1))
    db.bars[key] = d
    db.customOrder[#db.customOrder + 1] = key
    if self.isSetup then
        self:EnsureBar(key)
        if self.SyncMovers then self:SyncMovers() end
    end
    self:Changed()
    if self.RefreshOptionsBars then self:RefreshOptionsBars(key) end
    return key
end

function CDM:DeleteBar(key)
    if self:IsBuiltin(key) or not self:BarDB(key) then return end
    local db = self.db
    for i = #db.customOrder, 1, -1 do
        if db.customOrder[i] == key then table.remove(db.customOrder, i) end
    end
    db.bars[key] = nil
    for _, s in pairs(db.specs) do
        if type(s) == "table" and s.bars then s.bars[key] = nil end
    end
    for _, d in pairs(db.bars) do
        if d.overflowTo == key then d.overflowTo = "" end
    end
    GUI.db.profile.movers[self:MoverKey(key)] = nil
    if self.ReleaseBar then self:ReleaseBar(key) end
    if self.SyncMovers then self:SyncMovers() end
    self:Changed()
    if self.RefreshOptionsBars then self:RefreshOptionsBars() end
end

function CDM:RenameBar(key, name)
    local d = self:BarDB(key)
    if not d or self:IsBuiltin(key) then return end
    name = name and U.Trim(name) or ""
    if name == "" then return end
    d.name = name
    if GUI.SetMoverLabel then GUI:SetMoverLabel(self:MoverKey(key), "Cooldowns: " .. name) end
    if self.RefreshOptionsBars then self:RefreshOptionsBars(key) end
end

-- move a custom bar left / right in the display order
function CDM:MoveBar(key, delta)
    local order = self.db.customOrder
    for i, k in ipairs(order) do
        if k == key then
            local j = i + delta
            if j >= 1 and j <= #order then
                order[i], order[j] = order[j], order[i]
                -- the order is also the routing priority (later bars win)
                self:Changed()
                if self.RefreshOptionsBars then self:RefreshOptionsBars(key) end
            end
            return
        end
    end
end

-------------------------------------------------------------------------------
-- Repopulate / sync
-------------------------------------------------------------------------------
-- Current spec back to Blizzard's layout: built-in bar orders and hidden
-- spells are cleared. Custom bars and own entries stay untouched.
function CDM:Repopulate()
    local s = self:SpecDB(false)
    if not s then return end
    for _, key in ipairs(self.BUILTIN) do
        local b = s.bars[key]
        if b and b.entries then
            for i = #b.entries, 1, -1 do
                if b.entries[i].t == "spell" then table.remove(b.entries, i) end
            end
        end
    end
    wipe(s.hidden.cd)
    wipe(s.hidden.buff)
    self:Changed()
    GUI:NotifySettingsChanged()
end

local function ClassSpecIDs()
    local out = {}
    if GUI.isForever then
        -- WoW Forever: the store keys are the talent groups
        local C = GUI.Compat
        for _, e in ipairs(C and C.ProfileSpecList and C.ProfileSpecList() or {}) do
            if ID(e.id) then out[#out + 1] = e.id end
        end
        return out
    end
    local _, _, classID = UnitClass("player")
    if not classID or not GetNumSpecializationsForClassID then return out end
    local n = SafeCall(GetNumSpecializationsForClassID, classID) or 0
    for i = 1, n do
        local id = GetSpecializationInfoForClassID and SafeCall(GetSpecializationInfoForClassID, classID, i)
        if ID(id) then out[#out + 1] = id end
    end
    return out
end
CDM.ClassSpecIDs = ClassSpecIDs

-- Copy generic entries (racial, trinkets, items, presets) of the current spec
-- to every other spec of the class. Only additions, never removals.
function CDM:SyncGeneric()
    local src = self:SpecDB(false)
    if not src then return 0 end
    local added = 0
    for _, specID in ipairs(ClassSpecIDs()) do
        if specID ~= self.specID then
            for barKey, b in pairs(src.bars) do
                if self:BarDB(barKey) then
                    for _, e in ipairs(b.entries or {}) do
                        if e.t ~= "spell" and e.t ~= "buff" then
                            local dst = self:BarSpecDB(barKey, true, specID)
                            local ek = self:EntryKey(e)
                            local found = false
                            -- already anywhere in that spec?
                            for _, ob in pairs(self.db.specs[specID].bars) do
                                for _, oe in ipairs(ob.entries or {}) do
                                    if self:EntryKey(oe) == ek then found = true break end
                                end
                                if found then break end
                            end
                            if not found then
                                dst.entries[#dst.entries + 1] = U.DeepCopy(e)
                                added = added + 1
                            end
                        end
                    end
                end
            end
        end
    end
    return added
end

-------------------------------------------------------------------------------
-- Sync of the built-in bars with Blizzard's Cooldown Settings (per spec)
--   ON  (default) content + order follow Blizzard live; hide / move to
--       another bar still apply on top; own entries follow after Blizzard's
--   OFF our own list (snapshot taken when switching off); new Blizzard
--       entries are not added automatically
-------------------------------------------------------------------------------
function CDM:IsSynced(key)
    if not self:IsBuiltin(key) then return false end
    local b = self:BarSpecDB(key, false)
    return not (b and b.sync == false)
end

-- ids Blizzard can track for a bar at all (catalog incl. unlearned)
local function CatalogIDs(key)
    local set = {}
    local CV = C_CooldownViewer
    if not (CV and CV.GetCooldownViewerCategorySet and CV.GetCooldownViewerCooldownInfo) then return set end
    for _, cat in ipairs(CDM.BAR_CATS[key] or {}) do
        local ok, list = pcall(CV.GetCooldownViewerCategorySet, cat, true)
        if ok and type(list) == "table" then
            for _, cdID in ipairs(list) do
                local okI, info = pcall(CV.GetCooldownViewerCooldownInfo, cdID)
                if okI and type(info) == "table" then
                    for _, k in ipairs({ "spellID", "overrideSpellID" }) do
                        local okV, v = pcall(function() return info[k] end)
                        if okV and ID(v) then set[v] = true end
                    end
                end
            end
        end
    end
    return set
end

-- new entry list for a built-in bar from Blizzard's current list
--   returns list, orderChanged (custom order of tracked spells would be lost), count
function CDM:BlizzardEntries(key)
    local fam = self:BarFamily(key)
    local blizz = self:BlizzardList(key)
    local entries = self:GetEntries(key) or {}
    local tracked, trackable = {}, CatalogIDs(key)
    for _, b in ipairs(blizz) do
        for _, id in ipairs(b.ids) do tracked[id] = true end
    end
    local out, newOrder = {}, {}
    for _, b in ipairs(blizz) do
        local skip = false
        for _, id in ipairs(b.ids) do
            if self:IsHidden(fam, id) then skip = true break end
        end
        local owner = not skip and self:RouteOf(fam, b.ids)
        if owner and owner ~= key then skip = true end
        if not skip then
            out[#out + 1] = { t = "spell", id = b.sid }
            newOrder[#newOrder + 1] = b.sid
        end
    end
    local oldOrder = {}
    for _, e in ipairs(entries) do
        if e.t == "spell" and tracked[e.id] then
            oldOrder[#oldOrder + 1] = e.id
        elseif e.t ~= "spell" or not (tracked[e.id] or trackable[e.id]) then
            -- own entries (items, racial, custom spells Blizzard can't track) stay
            out[#out + 1] = e
        end
        -- spells Blizzard could track but no longer does are dropped
    end
    -- did the user have an own order of the tracked spells that differs?
    local changed = false
    if #oldOrder > 0 then
        local pos = {}
        for i, id in ipairs(newOrder) do pos[id] = i end
        local last = 0
        for _, id in ipairs(oldOrder) do
            local p = pos[id]
            if p then
                if p < last then changed = true break end
                last = p
            end
        end
    end
    return out, changed, #blizz
end

local function Replace(list, out)
    wipe(list)
    for i, e in ipairs(out) do list[i] = e end
end

function CDM:SetBarSync(key, on)
    if not self:IsBuiltin(key) then return end
    if not self.specID then
        self:Print("Your " .. self.SPEC_WORD .. " is not known yet - try again in a moment.")
        return
    end
    local b = self:BarSpecDB(key, true)
    if on then
        b.sync = nil
    else
        -- snapshot: our list starts as exactly what Blizzard shows right now
        local out, _, n = self:BlizzardEntries(key)
        if n > 0 then Replace(b.entries, out) end
        b.sync = false
    end
    self.blizzDirty = true
    self:Changed()
    GUI:NotifySettingsChanged()
end

-- import Blizzard's current list (adds missing, drops untracked, adopts order).
-- Returns "confirm" when a custom order would be lost and force is not set.
function CDM:SyncBarNow(key, force)
    if not self:IsBuiltin(key) or not self.specID then return end
    self.blizzDirty = true
    local out, changed, n = self:BlizzardEntries(key)
    if n == 0 then
        -- an empty read is never evidence for removals
        self:Print("Blizzard's list for this group could not be read (or is empty) - nothing changed.")
        self:Changed()
        return
    end
    if not self:IsSynced(key) then
        if changed and not force then return "confirm" end
        Replace(self:GetEntries(key, true), out)
    end
    self:Changed()
    GUI:NotifySettingsChanged()
end

CDM.broken = nil
