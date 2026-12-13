-------------------------------------------------------------------------------
-- GravityUI - Forever: Uprank
-- When you (or your pet) learn a higher rank of a spell, every lower rank of
-- that spell on your action bars is swapped for the new one - out of combat
-- only (in combat the swap waits for its end) and only with an empty cursor.
-- Optional chat line per spell ("Upranked X on 2 action slots").
--
-- How a new rank is noticed: the highest rank per spell name is kept for
-- this session (player, and per pet: family + name). SPELLS_CHANGED and the
-- "spell learned" event start one throttled spellbook read; a name whose
-- highest rank changed is queued for the swap. Spells that are new by name
-- (rank 1, or the book still loading after login) only set the baseline, so
-- a lower rank you put on a bar on purpose stays until the next rank comes.
-- "Uprank all now" swaps every lower rank on the bars at once.
--
-- The pet bar follows the pet's spellbook by itself; pet spells are only
-- swapped where they sit on your own action bars. Only plain API calls
-- (PickupSpell / PlaceAction / ClearCursor): no Blizzard function is touched.
-------------------------------------------------------------------------------
local _, GUI = ...
if not GUI.isForever then return end
local FV = GUI:GetModule("Forever")
if not FV then return end

local Plain = FV.Plain
local pcall, pairs, ipairs, next, type, tonumber, wipe = pcall, pairs, ipairs, next, type, tonumber, wipe

local MAX_ACTION_SLOT = 180

local function Book() return rawget(_G, "C_SpellBook") end

local function Banks()
    local E = rawget(_G, "Enum")
    local b = E and E.SpellBookSpellBank
    return (b and b.Player) or 0, (b and b.Pet) or 1
end

local UP = FV:RegisterFeature({
    key = "uprank",
    label = "Uprank",
    order = 50,
    desc = "Swaps lower ranks of a spell on your action bars for the new rank as soon as you or your pet learn it.",
    keywords = "uprank spell rank action bar trainer learn new rank pet replace",
    defaults = {
        enabled = false,
        report = true,          -- chat line per upranked spell
        auto = true,            -- swap on the bars (off: chat names spell + buttons only)
    },
    available = function()
        local B = Book()
        if not (B and B.GetSpellBookItemInfo and B.GetNumSpellBookSkillLines) then
            return false, "The spellbook API is not available in this client"
        end
        if not (rawget(_G, "GetActionInfo") and rawget(_G, "PlaceAction")) then
            return false, "The action bar API is not available in this client"
        end
        return true
    end,
})

-------------------------------------------------------------------------------
-- Small API wrappers (plain values or nil)
-------------------------------------------------------------------------------
local function Call(fn, ...)
    if not fn then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil end
    return a, b
end

local function SpellName(id)
    local CS = rawget(_G, "C_Spell")
    local name = Call(CS and CS.GetSpellName, id)
    if name == nil then name = Call(rawget(_G, "GetSpellInfo"), id) end
    return Plain(name) and type(name) == "string" and name or nil
end

-- rank number from the spell's subtext ("Rank 3", "Rang 3"), nil without one
local function RankOf(id)
    local CS = rawget(_G, "C_Spell")
    local sub = Call(CS and CS.GetSpellSubtext, id)
    if not (Plain(sub) and type(sub) == "string") then return nil end
    return tonumber(sub:match("(%d+)"))
end

local function SpellLink(id)
    local CS = rawget(_G, "C_Spell")
    local link = Call(CS and CS.GetSpellLink, id)
    if Plain(link) and type(link) == "string" then return link end
    return SpellName(id) or ("#" .. tostring(id))
end

-- the player knows this spell (lower ranks count as known); nil = no API
local function PlayerKnows(id)
    local B = Book()
    local v = Call(B and B.IsSpellKnown, id)
    if v == nil then v = Call(rawget(_G, "IsSpellKnown"), id) end
    if v == nil then v = Call(rawget(_G, "IsPlayerSpell"), id) end
    if v == nil then return nil end
    return Plain(v) and v and true or false
end

-------------------------------------------------------------------------------
-- Spellbook: highest rank per spell name
-------------------------------------------------------------------------------
local playerTop, petTop, petSlot = {}, {}, {}

-- keeps the higher rank of two book entries with the same name
local function Offer(top, ranks, name, id, lowFlag)
    if lowFlag == true then return end
    if lowFlag == false then
        top[name], ranks[name] = id, nil
        return
    end
    local r = RankOf(id) or 0
    if top[name] == nil or r > (ranks[name] or 0) then
        top[name], ranks[name] = id, r
    end
end

local ranksTmp = {}

local function ScanPlayer()
    wipe(playerTop)
    wipe(ranksTmp)
    local B = Book()
    if not B then return playerTop end
    local PLAYER = Banks()
    local E = rawget(_G, "Enum")
    local SPELL = E and E.SpellBookItemType and E.SpellBookItemType.Spell
    local lines = Call(B.GetNumSpellBookSkillLines) or 0
    for line = 1, lines do
        local li = Call(B.GetSpellBookSkillLineInfo, line)
        if type(li) == "table" and not li.offSpecID and Plain(li.itemIndexOffset) and Plain(li.numSpellBookItems) then
            for slot = li.itemIndexOffset + 1, li.itemIndexOffset + li.numSpellBookItems do
                local info = Call(B.GetSpellBookItemInfo, slot, PLAYER)
                if type(info) == "table" and not info.isPassive and (SPELL == nil or info.itemType == SPELL) then
                    local id, name = info.spellID, info.name
                    if Plain(id) and Plain(name) and type(name) == "string" then
                        local low
                        if B.IsSpellBookItemLowRank then low = Call(B.IsSpellBookItemLowRank, slot, PLAYER) end
                        if Plain(low) then low = low and true or false else low = nil end
                        Offer(playerTop, ranksTmp, name, id, low)
                    end
                end
            end
        end
    end
    return playerTop
end

-- the pet's highest ranks (+ the book slot of each); false: no pet spells
local function ScanPet()
    wipe(petTop)
    wipe(petSlot)
    wipe(ranksTmp)
    local B = Book()
    if not (B and B.HasPetSpells) then return false end
    local n = Call(B.HasPetSpells)
    if not (Plain(n) and type(n) == "number" and n > 0) then return false end
    local _, PET = Banks()
    for slot = 1, n do
        local info = Call(B.GetSpellBookItemInfo, slot, PET)
        if type(info) == "table" and not info.isPassive then
            local id, name = info.spellID, info.name
            if Plain(id) and Plain(name) and type(name) == "string" then
                petSlot[id] = slot
                local low
                if B.IsSpellBookItemLowRank then low = Call(B.IsSpellBookItemLowRank, slot, PET) end
                if Plain(low) then low = low and true or false else low = nil end
                Offer(petTop, ranksTmp, name, id, low)
            end
        end
    end
    return true
end

local function PetKey()
    local exists = UnitExists("pet")
    if not (Plain(exists) and exists) then return nil end
    local family = Call(rawget(_G, "UnitCreatureFamily"), "pet")
    local name = Call(UnitName, "pet")
    if not (Plain(name) and type(name) == "string") or name == rawget(_G, "UNKNOWNOBJECT") then return nil end
    if not (Plain(family) and type(family) == "string") then family = "?" end
    return family .. ":" .. name
end

-------------------------------------------------------------------------------
-- Session state: last highest rank per name, names waiting for the swap
-------------------------------------------------------------------------------
local known = { player = nil, pets = {} }
local pending = { player = {}, pet = {} }

local function Copy(t)
    local c = {}
    for k, v in pairs(t) do c[k] = v end
    return c
end

-- names whose highest rank changed (new names only set the baseline)
local function Diff(now, was, into)
    for name, id in pairs(now) do
        local old = was[name]
        if old ~= id then
            if old ~= nil then into[name] = true end
            was[name] = id
        end
    end
end

-------------------------------------------------------------------------------
-- Swap
-------------------------------------------------------------------------------
local counts = {}

local function Pickup(newID, fromPet)
    local B = Book()
    if fromPet then
        local slot = petSlot[newID]
        if not slot then return false end
        local _, PET = Banks()
        if B and B.PickupSpellBookItem then return pcall(B.PickupSpellBookItem, slot, PET) end
        local legacy = rawget(_G, "PickupSpellBookItem")
        if legacy then return pcall(legacy, slot, rawget(_G, "BOOKTYPE_PET") or "pet") end
        return false
    end
    local CS = rawget(_G, "C_Spell")
    if CS and CS.PickupSpell then return pcall(CS.PickupSpell, newID) end
    local legacy = rawget(_G, "PickupSpell")
    if legacy then return pcall(legacy, newID) end
    return false
end

local function Place(slot, newID, fromPet)
    if not Pickup(newID, fromPet) then ClearCursor() return false end
    pcall(PlaceAction, slot)
    ClearCursor()
    local kind, id = GetActionInfo(slot)
    if kind == "spell" and Plain(id) and id == newID then
        counts[newID] = (counts[newID] or 0) + 1
        return true
    end
    return false
end

-- notes (own bars on): new spell id -> { slots } instead of placing
local function Note(notes, newID, slot)
    local e = notes[newID]
    if not e then e = {}; notes[newID] = e end
    e[#e + 1] = slot
end

local function SwapSlot(slot, withPlayer, withPet, notes)
    local kind, id = GetActionInfo(slot)
    if kind ~= "spell" or not Plain(id) then return end
    local name = SpellName(id)
    if not name then return end
    local petNew = withPet and pending.pet[name] and petTop[name]
    if petNew and petNew ~= id and PlayerKnows(id) ~= true then
        if notes then Note(notes, petNew, slot) return end
        Place(slot, petNew, true)
        return
    end
    local new = withPlayer and pending.player[name] and playerTop[name]
    if new and new ~= id and PlayerKnows(id) ~= false then
        -- never "uprank" to a lower rank (book still loading)
        local rOld, rNew = RankOf(id), RankOf(new)
        if rOld and rNew and rOld >= rNew then return end
        if notes then Note(notes, new, slot) return end
        Place(slot, new, false)
    end
end

local function Report()
    if not UP:DB().report then return end
    for id, n in pairs(counts) do
        local CS = rawget(_G, "C_Spell")
        local rank = Call(CS and CS.GetSpellSubtext, id)
        local text = SpellLink(id)
        if Plain(rank) and type(rank) == "string" and rank ~= "" then text = text .. " (" .. rank .. ")" end
        GUI:Print(("Upranked %s on %d action slot%s."):format(text, n, n == 1 and "" or "s"))
    end
end

local retries = 0

-------------------------------------------------------------------------------
-- "Swap automatically" off: nothing is placed, the chat names the spell and
-- the buttons and you drag the new rank yourself (a drag is your own action;
-- fallback if the game ever blocks Blizzard's hidden bars after a swap).
-------------------------------------------------------------------------------
-- action page -> GravityUI bar number (pages of Action Bars 1-10)
local PAGE_BAR = { [1] = 1, [6] = 2, [5] = 3, [3] = 4, [4] = 5, [13] = 6, [14] = 7, [15] = 8, [2] = 9, [10] = 10 }

local function OwnBarsActive()
    -- (name kept: "hints only" mode) automatic swaps unless switched off
    return UP:DB().auto == false
end

local function SlotText(slot)
    local page = math.floor((slot - 1) / 12) + 1
    local bar = PAGE_BAR[page]
    local btn = (slot - 1) % 12 + 1
    if bar then return ("Bar %d #%d"):format(bar, btn) end
    return ("slot %d"):format(slot)
end

local function ReportNotes(notes, manual)
    local any = false
    for id, slots in pairs(notes) do
        any = true
        local CS = rawget(_G, "C_Spell")
        local rank = Call(CS and CS.GetSpellSubtext, id)
        local text = SpellLink(id)
        if Plain(rank) and type(rank) == "string" and rank ~= "" then text = text .. " (" .. rank .. ")" end
        local where = {}
        for i, s in ipairs(slots) do
            if i > 6 then where[#where + 1] = "..." break end
            where[#where + 1] = SlotText(s)
        end
        GUI:Print(("Uprank: %s is new - drag it from your spellbook onto %s."):format(text, table.concat(where, ", ")))
    end
    if not any and manual then
        GUI:Print("Uprank: your action bars already have the highest ranks.")
    end
end

-- out of combat (GUI:RunOOC), empty cursor; returns the number of swaps
function UP:Flush(manual)
    if not self.running then return end
    if not (next(pending.player) or next(pending.pet)) then return end
    if InCombatLockdown() then
        GUI:RunOOC(function() UP:Flush(manual) end, "fv-uprank")
        return
    end
    if Call(rawget(_G, "GetCursorInfo")) then
        -- something is on the cursor: try again shortly (a few times)
        retries = retries + 1
        if retries <= 20 then
            C_Timer.After(1, function() UP:Flush(manual) end)
        else
            retries = 0
            wipe(pending.player)
            wipe(pending.pet)
        end
        return
    end
    retries = 0
    local withPlayer = next(pending.player) ~= nil
    local withPet = next(pending.pet) ~= nil and ScanPet()
    if withPlayer then ScanPlayer() end
    wipe(counts)
    if OwnBarsActive() then
        local notes = {}
        for slot = 1, MAX_ACTION_SLOT do SwapSlot(slot, withPlayer, withPet, notes) end
        wipe(pending.player)
        wipe(pending.pet)
        ReportNotes(notes, manual)
        return 0
    end
    for slot = 1, MAX_ACTION_SLOT do SwapSlot(slot, withPlayer, withPet) end
    wipe(pending.player)
    wipe(pending.pet)
    local total = 0
    for _, n in pairs(counts) do total = total + n end
    if total > 0 then
        Report()
    elseif manual and self:DB().report then
        GUI:Print("Uprank: nothing to swap, your action bars already have the highest ranks.")
    end
    return total
end

-------------------------------------------------------------------------------
-- Checks (throttled: one spellbook read per burst of events)
-------------------------------------------------------------------------------
local wantPet = false

local function Check()
    if not UP.running then return end
    local top = ScanPlayer()
    if not known.player then
        known.player = Copy(top)
    else
        Diff(top, known.player, pending.player)
    end
    if wantPet then
        wantPet = false
        local key = PetKey()
        if key and ScanPet() then
            local was = known.pets[key]
            if not was then
                known.pets[key] = Copy(petTop)
            else
                Diff(petTop, was, pending.pet)
            end
        end
    end
    if next(pending.player) or next(pending.pet) then UP:Flush(false) end
end

local QueueCheck = FV.Throttled(0.5, Check)

local function OnSpells() wantPet = true QueueCheck() end
local function OnPet() wantPet = true QueueCheck() end

-- event known to the client (only checked where the client can tell)
local function ValidEvent(ev)
    local EU = rawget(_G, "C_EventUtils")
    if not (EU and EU.IsEventValid) then return false end
    local ok, v = pcall(EU.IsEventValid, ev)
    return ok and v and true or false
end

function UP:Start()
    retries = 0
    GUI:RegisterEvent("SPELLS_CHANGED", self, OnSpells)
    GUI:RegisterEvent("PET_BAR_UPDATE", self, OnPet)
    GUI:RegisterUnitEvent("UNIT_PET", self, OnPet, "player")
    for _, ev in ipairs({ "LEARNED_SPELL_IN_SKILL_LINE", "LEARNED_SPELL_IN_TAB" }) do
        if ValidEvent(ev) then GUI:RegisterEvent(ev, self, OnSpells) end
    end
    wantPet = true
    QueueCheck()
end

function UP:Stop()
    wipe(pending.player)
    wipe(pending.pet)
    -- the baseline goes too: switched on again later, it starts fresh
    known.player = nil
    wipe(known.pets)
end

-- every lower rank on the bars, right now (or after combat)
function UP:UprankAll()
    if not self.running then return end
    for name in pairs(ScanPlayer()) do pending.player[name] = true end
    if ScanPet() then
        for name in pairs(petTop) do pending.pet[name] = true end
    end
    self:Flush(true)
end

-------------------------------------------------------------------------------
-- Options (page tab)
-------------------------------------------------------------------------------
function UP:Sections(L, O)
    local r = O.Ref(self)
    local S = L:Section("Uprank")
    O.Note(S, "When you or your pet learn a higher rank of a spell, the lower ranks of that spell on your action bars "
        .. "are replaced by the new rank. Only out of combat: learned in combat, the swap follows when the fight ends.")
    O.Note(S, "|cffffd100Swap automatically|r off: nothing is placed, the chat names the new rank and the buttons and you drag it there yourself "
        .. "(use this if the game ever reports blocked action bar calls after a swap).")
    local ok, reason = self:IsAvailable()
    if not ok and reason then O.Note(S, "|cffff8800" .. reason .. ".|r") end
    S:Toggle("Enable Uprank", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    local function on() return r().enabled end
    S:DependsOn(S:Toggle("Report in chat", O.Get(r, "report"), O.Set(self, r, "report"),
        "One chat line per upranked spell and the number of action slots."), on)
    S:DependsOn(S:Toggle("Swap automatically", O.Get(r, "auto"), O.Set(self, r, "auto"),
        "Replaces the lower ranks on your bars by itself. Off: only a chat hint where to drag the new rank."), on)

    S = L:Section("Action Bars")
    O.Note(S, "A lower rank you place on a bar yourself stays until the next rank is learned. "
        .. "Pet spells are only swapped where they sit on your own action bars (the pet bar follows your pet).")
    S:DependsOn(S:Button(nil, "Uprank all now", function() UP:UprankAll() end, nil,
        "Replaces every lower rank on your action bars by the highest rank you (or your pet) know."), on)
end
