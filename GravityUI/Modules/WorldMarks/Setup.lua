-------------------------------------------------------------------------------
-- GravityUI - World Marks: setup manager
--
--   Default arrangement  tanks -> melee -> ranged -> healers (configurable
--                        order), filling group 1, then 2, ...
--   Split groups         two even halves ("1-2 | 3-4" or "odd | even"
--                        groups); tanks, healers, melee and ranged are
--                        spread first, then classes and specs.
--   Undo                 restores the layout from before the last run.
--
-- Roles come from the raid roster; melee vs ranged needs the spec: own spec,
-- a small out-of-combat inspect queue (cached per GUID), LibOpenRaid when
-- loaded, and a class guess as the last resort.
-- Moves run one at a time (SetRaidSubgroup / SwapRaidSubgroup), each waits
-- for the roster update; combat or losing assist aborts with a report.
-------------------------------------------------------------------------------
local _, GUI = ...
local WM = GUI:GetModule("WorldMarks")
if not WM then return end

local U = GUI.Utils

local Setup = { specs = {} }
WM.Setup = Setup

local TANK_SPECS = { [73] = true, [66] = true, [250] = true, [268] = true, [104] = true, [581] = true }
local HEAL_SPECS = { [65] = true, [256] = true, [257] = true, [264] = true, [270] = true, [105] = true, [1468] = true }
local MELEE_SPECS = {
    [71] = true, [72] = true, [70] = true, [255] = true, [259] = true, [260] = true, [261] = true,
    [251] = true, [252] = true, [263] = true, [269] = true, [103] = true, [577] = true,
}
-- class guess when the spec is unknown (hybrids default to their common pick)
local MELEE_CLASSES = { WARRIOR = true, ROGUE = true, DEATHKNIGHT = true, PALADIN = true, MONK = true, DEMONHUNTER = true }

local CATS = { "TANK", "MELEE", "RANGED", "HEALER" }
local ABBR = { TANK = "T", MELEE = "M", RANGED = "R", HEALER = "H" }
local CAT_NAMES = { TANK = "Tanks", MELEE = "Melee", RANGED = "Ranged", HEALER = "Healers" }
Setup.CATS, Setup.CAT_NAMES = CATS, CAT_NAMES

local function DB() return WM:SetupDB() end

-------------------------------------------------------------------------------
-- Specs
-------------------------------------------------------------------------------
local function OwnSpec()
    local idx = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization and C_SpecializationInfo.GetSpecialization())
        or (GetSpecialization and GetSpecialization())
    if not idx then return nil end
    local id = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo and C_SpecializationInfo.GetSpecializationInfo(idx))
        or (GetSpecializationInfo and GetSpecializationInfo(idx))
    return WM.PlainNumber(id)
end

local function OpenRaidSpec(unit)
    local lib = LibStub and LibStub("LibOpenRaid-1.0", true)
    if not (lib and type(lib.GetUnitInfo) == "function") then return nil end
    local ok, info = pcall(lib.GetUnitInfo, unit)
    if ok and type(info) == "table" then
        local id = WM.PlainNumber(info.specId)
        if id and id > 0 then return id end
    end
    return nil
end

function Setup:SpecOf(unit)
    -- Forever: one spec per class, its ID says nothing about the role (class guess instead)
    if GUI.isForever then return nil end
    if WM.Bool(UnitIsUnit(unit, "player")) then return OwnSpec() end
    local guid = WM.PlainString(UnitGUID(unit))
    if guid and self.specs[guid] then return self.specs[guid] end
    local id = OpenRaidSpec(unit)
    if id and guid then self.specs[guid] = id end
    return id
end

local function Category(role, spec, class)
    if role == "TANK" or (role ~= "HEALER" and role ~= "DAMAGER" and spec and TANK_SPECS[spec]) then return "TANK" end
    if role == "HEALER" or (role ~= "DAMAGER" and spec and HEAL_SPECS[spec]) then return "HEALER" end
    if spec then return MELEE_SPECS[spec] and "MELEE" or "RANGED" end
    return (class and MELEE_CLASSES[class]) and "MELEE" or "RANGED"
end

-------------------------------------------------------------------------------
-- Inspect queue (out of combat, throttled, only while useful)
-------------------------------------------------------------------------------
function Setup:ScanSpecs()
    if GUI.isForever then return end   -- no useful specs to inspect there (see SpecOf)
    if not DB().inspect or not WM:InRaid() or InCombatLockdown() then return end
    local queue = {}
    for i = 1, WM.PlainNumber(GetNumGroupMembers()) or 0 do
        local unit = "raid" .. i
        local guid = WM.PlainString(UnitGUID(unit))
        if guid and not self.specs[guid] and not WM.Bool(UnitIsUnit(unit, "player"))
            and WM.Bool(UnitIsConnected(unit)) and not OpenRaidSpec(unit) then
            queue[#queue + 1] = unit
        end
    end
    if #queue == 0 then return end
    self.queue = queue
    GUI:RegisterEvent("INSPECT_READY", Setup, function(_, _, guid) Setup:InspectReady(guid) end)
    GUI.Tick:Add("worldmarks:inspect", function() Setup:InspectNext() end, 1.5, true)
end

function Setup:StopScan()
    self.queue, self.pending = nil, nil
    if GUI.inspectOwner == "WorldMarks" then GUI.inspectOwner = nil end
    GUI.Tick:Remove("worldmarks:inspect")
    GUI:UnregisterEvent("INSPECT_READY", Setup)
end

function Setup:InspectNext()
    if InCombatLockdown() or not WM:InRaid() then self:StopScan() return end
    if InspectFrame and InspectFrame:IsShown() then return end   -- the player inspects someone
    -- one NotifyInspect at a time across modules (Mythic+ kicks, healer
    -- mana, tooltip): another owner's live request waits for the next tick
    local now = GetTime()
    if GUI.inspectOwner ~= nil and GUI.inspectOwner ~= "WorldMarks" and now < (GUI.inspectUntil or 0) then return end
    local q = self.queue
    if not q or #q == 0 then self:StopScan() return end
    local unit = table.remove(q, 1)
    local guid = WM.PlainString(UnitGUID(unit))
    if guid and not self.specs[guid] and WM.Bool(CanInspect(unit)) then
        self.pending = { unit = unit, guid = guid }
        GUI.inspectOwner, GUI.inspectUntil = "WorldMarks", now + 3
        NotifyInspect(unit)
    end
end

function Setup:InspectReady(guid)
    local p = self.pending
    guid = WM.PlainString(guid)
    if not (p and guid and guid == p.guid) then return end
    self.pending = nil
    local id = WM.PlainNumber(GetInspectSpecialization(p.unit))
    if id and id > 0 then self.specs[guid] = id end
    -- only clear the inspect data while the request is still ours: clearing
    -- would cancel another module's request
    if GUI.inspectOwner == "WorldMarks" then
        GUI.inspectOwner = nil
        if not (InspectFrame and InspectFrame:IsShown()) and ClearInspectPlayer then ClearInspectPlayer() end
    end
end

-------------------------------------------------------------------------------
-- Roster + plan
-------------------------------------------------------------------------------
function Setup:Block()
    if WM:InCombat() then return "Not available in combat." end
    if not WM:InRaid() then return "Only in a raid group." end
    if not WM:IsAssist() then return "Requires raid leader or assistant." end
    if self.job then return "An arrangement is running." end
    return nil
end

function Setup:CanUndo()
    return self.undo ~= nil
end

function Setup:Roster()
    local out = {}
    for i = 1, WM.PlainNumber(GetNumGroupMembers()) or 0 do
        local name, _, subgroup, _, _, class, _, _, _, _, _, combatRole = GetRaidRosterInfo(i)
        name, subgroup = WM.PlainString(name), WM.PlainNumber(subgroup)
        class, combatRole = WM.PlainString(class), WM.PlainString(combatRole)
        if name and subgroup then
            local unit = "raid" .. i
            if not combatRole or combatRole == "NONE" then
                local r = WM.PlainString(UnitGroupRolesAssigned(unit))
                if r and r ~= "NONE" then combatRole = r end
            end
            local spec = self:SpecOf(unit)
            out[#out + 1] = {
                index = i, name = name, group = subgroup, class = class or "UNKNOWN",
                spec = spec or 0, cat = Category(combatRole, spec, class),
            }
        end
    end
    return out
end

local function Ranks()
    local r = {}
    for i, c in ipairs(DB().order or CATS) do if not r[c] then r[c] = i end end
    for i, c in ipairs(CATS) do r[c] = r[c] or (10 + i) end
    return r
end

local function Sorter(rank)
    return function(a, b)
        if rank[a.cat] ~= rank[b.cat] then return rank[a.cat] < rank[b.cat] end
        if a.class ~= b.class then return a.class < b.class end
        if a.spec ~= b.spec then return a.spec < b.spec end
        return a.name < b.name
    end
end

-- returns target { [name] = group }, roster
function Setup:Plan(mode)
    local roster = self:Roster()
    local n = #roster
    if n == 0 then return nil, roster end
    local rank = Ranks()
    table.sort(roster, Sorter(rank))
    local target = {}

    if mode ~= "SPLIT" then
        for i, m in ipairs(roster) do target[m.name] = math.floor((i - 1) / 5) + 1 end
        return target, roster
    end

    local sizeA = math.ceil(n / 2)
    local sides = {
        { cap = sizeA, list = {}, cat = {}, class = {}, spec = {} },
        { cap = n - sizeA, list = {}, cat = {}, class = {}, spec = {} },
    }
    local balance = DB().balanceClasses
    local function Score(s, m)
        return (s.cat[m.cat] or 0) * 1000
            + (balance and (s.class[m.class] or 0) * 30 or 0)
            + (balance and m.spec > 0 and (s.spec[m.spec] or 0) * 10 or 0)
            + #s.list
    end
    -- scarce roles first, so they are split evenly before the room runs out
    for _, cat in ipairs({ "TANK", "HEALER", "MELEE", "RANGED" }) do
        for _, m in ipairs(roster) do
            if m.cat == cat then
                local a, b = sides[1], sides[2]
                local pick
                if #a.list >= a.cap then pick = b
                elseif #b.list >= b.cap then pick = a
                else pick = (Score(b, m) < Score(a, m)) and b or a end
                pick.list[#pick.list + 1] = m
                pick.cat[m.cat] = (pick.cat[m.cat] or 0) + 1
                pick.class[m.class] = (pick.class[m.class] or 0) + 1
                pick.spec[m.spec] = (pick.spec[m.spec] or 0) + 1
            end
        end
    end

    local gA, gB = math.ceil(#sides[1].list / 5), math.ceil(#sides[2].list / 5)
    local groups = { {}, {} }
    if DB().splitMode == "ODDEVEN" then
        for i = 1, gA do groups[1][i] = i * 2 - 1 end
        for i = 1, gB do groups[2][i] = i * 2 end
    else
        for i = 1, gA do groups[1][i] = i end
        for i = 1, gB do groups[2][i] = gA + i end
    end
    for si, s in ipairs(sides) do
        table.sort(s.list, Sorter(rank))
        for i, m in ipairs(s.list) do
            target[m.name] = groups[si][math.floor((i - 1) / 5) + 1] or 8
        end
    end
    return target, roster
end

-- per group: { [group] = { members } } in plan order
local function ByGroup(target, roster)
    local out = {}
    for _, m in ipairs(roster) do
        local g = target[m.name]
        if g then
            out[g] = out[g] or {}
            table.insert(out[g], m)
        end
    end
    return out
end

local function Counts(list)
    local c = {}
    for _, m in ipairs(list) do c[m.cat] = (c[m.cat] or 0) + 1 end
    local parts = {}
    for _, cat in ipairs(CATS) do
        if c[cat] then parts[#parts + 1] = c[cat] .. ABBR[cat] end
    end
    return table.concat(parts, " ")
end

function Setup:Summary(target, roster)
    local by = ByGroup(target, roster)
    local parts = {}
    for g = 1, 8 do
        if by[g] then parts[#parts + 1] = ("G%d %s"):format(g, Counts(by[g])) end
    end
    return table.concat(parts, "  |  ")
end

local function Colored(m)
    local r, g, b = U.ClassColor(m.class)
    local short = Ambiguate and Ambiguate(m.name, "short") or m.name
    return U.Colorize(short, r, g, b)
end

-- planned layout in a tooltip (Tools panel hover)
function Setup:AddPreview(tt, mode)
    if self:Block() then return end
    local target, roster = self:Plan(mode)
    if not target then return end
    local by = ByGroup(target, roster)
    tt:AddLine(" ")
    tt:AddLine("Planned layout  (T tank  M melee  R ranged  H healer)", 0.6, 0.62, 0.66)
    for g = 1, 8 do
        local list = by[g]
        if list then
            local names = {}
            for _, m in ipairs(list) do names[#names + 1] = Colored(m) end
            tt:AddDoubleLine(("Group %d  %s"):format(g, Counts(list)), table.concat(names, ", "), 1, 1, 1, 1, 1, 1)
        end
    end
end

-------------------------------------------------------------------------------
-- Running the moves
-------------------------------------------------------------------------------
local LABEL = { DEFAULT = "Default arrangement", SPLIT = "Split groups", UNDO = "Undo" }

function Setup:Arrange(mode)
    local block = self:Block()
    if block then WM:Notify(block) return end
    local target, roster = self:Plan(mode)
    if not target then WM:Notify("Nobody to arrange.") return end
    local snap = {}
    for _, m in ipairs(roster) do snap[m.name] = m.group end
    self.undo = snap
    self:Run(target, roster, mode)
end

function Setup:Undo()
    local block = self:Block()
    if block then WM:Notify(block) return end
    if not self.undo then WM:Notify("Nothing to undo.") return end
    local target = self.undo
    self.undo = nil
    self:Run(target, self:Roster(), "UNDO")
end

function Setup:Run(target, roster, mode)
    local order = {}
    for _, m in ipairs(roster) do if target[m.name] then order[#order + 1] = m.name end end
    self.job = { target = target, order = order, roster = roster, mode = mode, moves = 0, max = #order * 3 + 10 }
    GUI:RegisterEvent("GROUP_ROSTER_UPDATE", Setup, function() if Setup.job then Setup.job.dirty = true end end)
    GUI.Tick:Add("worldmarks:setup", function() Setup:Step() end, 0.3, true)
end

function Setup:Finish(err)
    local job = self.job
    self.job = nil
    GUI.Tick:Remove("worldmarks:setup")
    GUI:UnregisterEvent("GROUP_ROSTER_UPDATE", Setup)
    if not job then return end
    if err then
        WM:Notify(("%s stopped: %s (%d moves done)."):format(LABEL[job.mode] or "Arrangement", err, job.moves))
    elseif DB().summary then
        WM:Notify(("%s: %d players, %d moves.  %s"):format(LABEL[job.mode] or "Arrangement", #job.order, job.moves,
            self:Summary(job.target, self:Roster())))
    end
    if WM.Tools then WM.Tools:UpdateStates() end
end

function Setup:Step()
    local job = self.job
    if not job then GUI.Tick:Remove("worldmarks:setup") return end
    if InCombatLockdown() then self:Finish("combat started") return end
    if not WM:InRaid() then self:Finish("you left the raid") return end
    if not WM:IsAssist() then self:Finish("you lost assistant rights") return end
    -- one move at a time: wait for the roster update (or a timeout)
    if job.waiting then
        if not job.dirty and GetTime() - job.waiting < 1.5 then return end
        job.waiting, job.dirty = nil, false
    end

    local cur, idx, count = {}, {}, {}
    for i = 1, WM.PlainNumber(GetNumGroupMembers()) or 0 do
        local name, _, sub = GetRaidRosterInfo(i)
        name, sub = WM.PlainString(name), WM.PlainNumber(sub)
        if name and sub then
            cur[name], idx[name] = sub, i
            count[sub] = (count[sub] or 0) + 1
        end
    end

    for _, name in ipairs(job.order) do
        local want = job.target[name]
        local have = cur[name]
        if have and want and have ~= want then
            -- mark the wait first: the roster event may arrive during the call
            job.waiting, job.dirty = GetTime(), false
            if (count[want] or 0) < 5 then
                SetRaidSubgroup(idx[name], want)
            else
                -- full: swap with someone who doesn't belong there
                local other
                for n2, g2 in pairs(cur) do
                    if g2 == want and job.target[n2] ~= want then other = n2 break end
                end
                if not other then self:Finish("group " .. want .. " is full") return end
                SwapRaidSubgroup(idx[name], idx[other])
            end
            job.moves = job.moves + 1
            if job.moves > job.max then self:Finish("too many moves") end
            return
        end
    end
    self:Finish(nil)
end

-------------------------------------------------------------------------------
-- Part lifecycle
-------------------------------------------------------------------------------
function Setup:CombatStart()
    self:StopScan()
    if self.job then self:Finish("combat started") end
end

function Setup:GroupChanged()
    if not WM:InRaid() then
        self.undo = nil
        if next(self.specs) and not WM:InGroup() then wipe(self.specs) end
    end
end

function Setup:Disable()
    self:StopScan()
    if self.job then self:Finish("module disabled") end
    GUI:UnregisterAllEvents(Setup)
end
