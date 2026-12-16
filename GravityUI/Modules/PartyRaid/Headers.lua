-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: group headers, layout, sorting, visibility
--
-- Party: one oUF group header (party1-4, optionally the player; raid1-5 in
-- arenas / small raids) plus a separate player button for "player first /
-- last" (never moved by header re-sorts, works when members join in combat).
-- Raid: 8 group headers (one per subgroup) or one merged header; only the
-- active set is built. All buttons are created up front (out of combat) so
-- the secure headers never have to create frames during a fight.
--
-- Rules for secure headers: every attribute write compares first and is
-- bracketed by Hide/Show (one re-layout with the final state), children lose
-- their points before point/offset attributes change, and everything here
-- runs out of combat only (GUI:RunOOC). In combat only the visibility state
-- drivers act; they test unit existence (@raid1 / @party1 / @raid10), so a
-- group joined mid-fight shows up immediately.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")

local Plain = PR.Plain
local NIL = {}          -- "clear this attribute"
local STYLE = "GravityUI_Group"

PR.MOVER = { party = "PR_party", raid = "PR_raid" }
PR.MOVER_LABEL = { party = "Party Frames", raid = "Raid Frames" }
local DEFAULT_POS = {
    party = { "TOPLEFT", "TOPLEFT", 40, -260 },
    raid  = { "BOTTOMLEFT", "BOTTOMLEFT", 40, 280 },
}

PR.containers = {}
PR.headers = { party = {}, raid = {} }
PR.activeTier = 20

local CLASS_ORDER = "WARRIOR,DEATHKNIGHT,PALADIN,MONK,PRIEST,SHAMAN,DRUID,ROGUE,MAGE,WARLOCK,HUNTER,DEMONHUNTER,EVOKER"

-------------------------------------------------------------------------------
-- Sizes
-------------------------------------------------------------------------------
-- tier for a member count (10 / 15 / 20 / 25 / 30 / 40)
function PR:TierFor(n)
    if n <= 10 then return 10 elseif n <= 15 then return 15 elseif n <= 20 then return 20
    elseif n <= 25 then return 25 elseif n <= 30 then return 30 end
    return 40
end

-- size of a raid tier: own override if enabled, else the next tier towards 20
local CASCADE = { [10] = { 10, 15 }, [15] = { 15 }, [25] = { 25 }, [30] = { 30, 25 }, [40] = { 40, 30, 25 } }
function PR:TierSize(tier)
    local l = self:L("raid")
    for _, t in ipairs(CASCADE[tier] or {}) do
        local o = l.tiers[t]
        if o and o.enabled then return o.width, o.height end
    end
    return l.width, l.height
end

function PR:ButtonSize(kind, frame)
    local d = frame and self:FD(frame)
    if d and d.previewSize then return d.previewSize[1], d.previewSize[2] end
    if kind == "raid" then return self:TierSize(self.activeTier or 20) end
    local l = self:L(kind)
    return l.width, l.height
end

-- members counted for the raid size tier
function PR:CountMembers()
    if not IsInRaid() then return GetNumGroupMembers() end
    local l = self:L("raid")
    if not l.tiersHiddenGroups then return GetNumGroupMembers() end
    local n = 0
    for i = 1, GetNumGroupMembers() do
        local _, _, sub = GetRaidRosterInfo(i)
        sub = Plain(sub)
        if not sub or l.groups[sub] then n = n + 1 end
    end
    return n > 0 and n or GetNumGroupMembers()
end

-------------------------------------------------------------------------------
-- Geometry helpers
-------------------------------------------------------------------------------
local function IsVertical(dir) return dir == "UP" or dir == "DOWN" end

-- spacing settings are physical pixels: -1 = neighbours share one border line
function PR:SpacingOf(kind, key)
    local l = self:L(kind)
    local px = GUI:Pixel(self.containers and self.containers[kind] or UIParent)
    return (tonumber(l[key or "spacing"]) or 0) * px
end

-- header point / offsets for a unit growth direction
local function UnitPoint(dir, spacing)
    if dir == "UP" then return "BOTTOM", 0, spacing end
    if dir == "RIGHT" then return "LEFT", spacing, 0 end
    if dir == "LEFT" then return "RIGHT", -spacing, 0 end
    return "TOP", 0, -spacing
end
PR.UnitPoint = UnitPoint

-- the corner groups grow away from
local function Directions(unitG, groupG)
    local h = (groupG == "LEFT" or groupG == "RIGHT") and groupG or ((unitG == "LEFT" or unitG == "RIGHT") and unitG or "RIGHT")
    local v = IsVertical(groupG) and groupG or (IsVertical(unitG) and unitG or "DOWN")
    return h, v, (v == "UP" and "BOTTOM" or "TOP") .. (h == "LEFT" and "RIGHT" or "LEFT")
end
PR.Directions = Directions

-- wrap direction of a group with columns (Extra Frames, Co-Tank, Pets, merged
-- raid): only a direction across the growth makes columns. One along it
-- (Down + Down, Up + Down ...) means one line: no columns (PR.WrapsInLine),
-- and the next header continues in the growth direction - before, the header
-- anchored its columns onto / into each other: frames stretched or overlapped.
-- gk / wk: the setting keys (default growth / wrapGrowth)
function PR.WrapsInLine(l, gk, wk)
    local g, w = l and l[gk or "growth"], l and l[wk or "wrapGrowth"]
    return not (w and IsVertical(g) ~= IsVertical(w))
end
function PR.WrapOf(l, gk, wk)
    if not PR.WrapsInLine(l, gk, wk) then return l[wk or "wrapGrowth"] end
    return (l and l[gk or "growth"]) or "DOWN"
end
PR.IsVerticalDir = IsVertical

-- size of one group of 5 (spacing in UI units, see SpacingOf)
function PR:GroupBox(w, h, unitG, spacing)
    if IsVertical(unitG) then return w, 5 * h + 4 * spacing end
    return 5 * w + 4 * spacing, h
end

-- offset of group slot i (0-based) from the corner
function PR:GroupSlot(i, l, bw, bh)
    local per = (l.groupsPerLine or 0) > 0 and l.groupsPerLine or 99
    local pos, line = i % per, math.floor(i / per)
    local h, v = Directions(l.unitGrowth, l.groupGrowth)
    local sx, sy = (h == "LEFT") and -1 or 1, (v == "UP") and 1 or -1
    local gs = (tonumber(l.groupSpacing) or 0) * GUI:Pixel(self.containers and self.containers.raid or UIParent)
    if IsVertical(l.groupGrowth) then
        return sx * line * (bw + gs), sy * pos * (bh + gs)
    end
    return sx * pos * (bw + gs), sy * line * (bh + gs)
end

-- area of n groups (raid mover / preview)
function PR:RaidFootprint(n, w, h)
    local l = self:L("raid")
    local gs = self:SpacingOf("raid", "groupSpacing")
    local bw, bh = self:GroupBox(w, h, l.unitGrowth, self:SpacingOf("raid"))
    local per = (l.groupsPerLine or 0) > 0 and math.min(l.groupsPerLine, n) or n
    local lines = math.ceil(n / per)
    local along, across
    if IsVertical(l.groupGrowth) then
        along, across = per * bh + (per - 1) * gs, lines * bw + (lines - 1) * gs
        return across, along
    end
    along, across = per * bw + (per - 1) * gs, lines * bh + (lines - 1) * gs
    return along, across
end

-- frame slots of the party: 5, or 4 when "Your own frame" hides the player
function PR:PartySlots()
    local l = self:L("party")
    return (l.sort and l.sort.player == "hide") and 4 or 5
end

function PR:PartyFootprint(n)
    local l = self:L("party")
    local s = self:SpacingOf("party")
    n = n or self:PartySlots()
    if IsVertical(l.growth) then return l.width, n * l.height + (n - 1) * s end
    return n * l.width + (n - 1) * s, l.height
end

-------------------------------------------------------------------------------
-- Secure attribute writes (compare first, one re-layout)
-------------------------------------------------------------------------------
local function Children(hdr)
    local out, i = {}, 1
    while true do
        local c = hdr:GetAttribute("child" .. i)
        if not c then break end
        out[#out + 1] = c
        i = i + 1
    end
    return out
end
PR.HeaderChildren = Children

local function SetAttrs(hdr, attrs)
    local changed, pointChanged = false, false
    for k, v in pairs(attrs) do
        local want = (v ~= NIL) and v or nil
        if hdr:GetAttribute(k) ~= want then
            changed = true
            if k == "point" or k == "xOffset" or k == "yOffset" or k == "columnAnchorPoint" or k == "columnSpacing" then
                pointChanged = true
            end
        end
    end
    if not changed then return false end
    local shown = hdr:IsShown()
    if shown then hdr:Hide() end
    if pointChanged then
        for _, c in ipairs(Children(hdr)) do c:ClearAllPoints() end
    end
    for k, v in pairs(attrs) do
        local want = (v ~= NIL) and v or nil
        if hdr:GetAttribute(k) ~= want then hdr:SetAttribute(k, want) end
    end
    if shown then hdr:Show() end
    return true
end

-------------------------------------------------------------------------------
-- Creation
-------------------------------------------------------------------------------
local function InitConfig(w, h)
    return ("self:SetWidth(%d) self:SetHeight(%d)"):format(math.floor(w + 0.5), math.floor(h + 0.5))
end

local function RegisterStyle()
    if PR.styleRegistered then return end
    PR.styleRegistered = true
    GUI.oUF:RegisterStyle(STYLE, function(frame, unit) PR:Style(frame, unit) end)
end

local function Container(kind)
    local c = PR.containers[kind]
    if c then return c end
    local l = PR:L(kind)
    local w, h
    if kind == "party" then w, h = PR:PartyFootprint() else w, h = PR:RaidFootprint(4, l.width, l.height) end
    local holder = GUI:CreateMover(PR.MOVER[kind], PR.MOVER_LABEL[kind], w, h, DEFAULT_POS[kind])
    c = CreateFrame("Frame", "GravityUI_" .. (kind == "party" and "Party" or "Raid") .. "Container", UIParent)
    c:SetAllPoints(holder)
    c:SetFrameStrata(l.strata or "LOW")
    PR:FD(c).kind = kind
    PR.containers[kind] = c
    PR.holders = PR.holders or {}
    PR.holders[kind] = holder
    if PR.EditTabs then GUI:SetMoverSettings(PR.MOVER[kind], PR:EditTabs(kind)) end
    return c
end

-- creates count buttons right away (header must be visible while doing so)
local function Prespawn(hdr, count)
    hdr:SetAttribute("startingIndex", -(count - 1))
    hdr:Show()
    hdr:SetAttribute("startingIndex", 1)
end

local function NewHeader(kind, name, attrs, prespawn)
    local oUF = GUI.oUF
    RegisterStyle()
    oUF:SetActiveStyle(STYLE)
    local container = Container(kind)
    local w, h = PR:ButtonSize(kind)
    attrs["oUF-initialConfigFunction"] = InitConfig(w, h)
    PR.spawnKind = kind
    local hdr = oUF:SpawnHeader(name, nil, attrs)
    PR:FD(hdr).kind = kind
    hdr:SetParent(container)
    hdr:SetFrameStrata(container:GetFrameStrata())
    if prespawn then
        local wasShown = container:IsShown()
        container:Show()
        Prespawn(hdr, prespawn)
        if not wasShown then container:Hide() end
    else
        hdr:Show()
    end
    PR.spawnKind = nil
    return hdr
end

local function PartyAttrs(l, spacing)
    local point, x, y = UnitPoint(l.growth, spacing)
    return {
        showParty = true, showRaid = true, showPlayer = true, showSolo = false,
        point = point, xOffset = x, yOffset = y,
        maxColumns = 1, unitsPerColumn = 5,
    }
end

local function RaidAttrs(l, group)
    local point, x, y = UnitPoint(l.unitGrowth, PR:SpacingOf("raid"))
    return {
        showRaid = true, showParty = false, showPlayer = true, showSolo = false,
        groupFilter = tostring(group), point = point, xOffset = x, yOffset = y,
        maxColumns = 1, unitsPerColumn = 5, sortMethod = "INDEX",
    }
end

-- the next column of five follows the group direction (also on the unit
-- axis: DOWN/DOWN is one continuous column, like the preview)
local COLUMN_ANCHOR = { RIGHT = "LEFT", LEFT = "RIGHT", DOWN = "TOP", UP = "BOTTOM" }

local function MergedAttrs(l)
    local point, x, y = UnitPoint(l.unitGrowth, PR:SpacingOf("raid"))
    -- group direction along the unit growth: one line (see PR.WrapOf)
    local line = PR.WrapsInLine(l, "unitGrowth", "groupGrowth")
    local colAnchor = COLUMN_ANCHOR[PR.WrapOf(l, "unitGrowth", "groupGrowth")] or "LEFT"
    return {
        showRaid = true, showParty = false, showPlayer = true, showSolo = false,
        groupFilter = "1,2,3,4,5,6,7,8", point = point, xOffset = x, yOffset = y,
        maxColumns = line and 1 or 8, unitsPerColumn = line and 40 or 5, columnSpacing = PR:SpacingOf("raid", "groupSpacing"),
        columnAnchorPoint = colAnchor,
        sortMethod = "INDEX",
    }
end

function PR:CreatePartyFrames()
    local l = self:L("party")
    local H = self.headers.party
    if H.main then return end
    H.main = self:WithBlizzardPartyKept(NewHeader, "party", "GravityUI_PartyHeader", PartyAttrs(l, self:SpacingOf("party")), 5)
    -- the player button for "first / last" (oUF single frame; Blizzard's
    -- player frame stays untouched - that is the Unit Frames module's job)
    local oUF = GUI.oUF
    RegisterStyle()
    oUF:SetActiveStyle(STYLE)
    local orig = oUF.DisableBlizzard
    oUF.DisableBlizzard = function() end
    self.spawnKind = "party"
    local ok, f = pcall(oUF.Spawn, oUF, "player", "GravityUI_PartyPlayer")
    self.spawnKind = nil
    oUF.DisableBlizzard = orig
    if ok and f then
        self:FD(f).kind = "party"
        self:FD(f).isSelf = true
        f:SetParent(self.containers.party)
        UnregisterUnitWatch(f)
        f:Hide()
        H.self = f
    end
end

function PR:CreateRaidFrames(merged)
    local l = self:L("raid")
    local H = self.headers.raid
    if merged then
        if not H.merged then
            H.merged = NewHeader("raid", "GravityUI_RaidMerged", MergedAttrs(l), 40)
        end
    elseif not H[1] then
        for g = 1, 8 do
            H[g] = NewHeader("raid", "GravityUI_RaidGroup" .. g, RaidAttrs(l, g), 5)
        end
    end
end

function PR:CreateGroupFrames()
    if self:L("party").enabled then self:CreatePartyFrames() end
    if self:L("raid").enabled then self:CreateRaidFrames(self:L("raid").mergeGroups) end
    if self.UpdateRangeSpells then self:UpdateRangeSpells() end
    self:UpdateLayout()
end

-------------------------------------------------------------------------------
-- Sorting
-------------------------------------------------------------------------------
local function BaseSort(l)
    local s = l.sort
    if s.mode == "ROLE" then
        return { groupBy = "ASSIGNEDROLE", groupingOrder = table.concat(s.roles, ",") .. ",NONE", sortMethod = "NAME" }
    elseif s.mode == "CLASS" then
        return { groupBy = "CLASS", groupingOrder = CLASS_ORDER, sortMethod = "NAME" }
    elseif s.mode == "NAME" then
        return { groupBy = NIL, groupingOrder = NIL, sortMethod = "NAME" }
    end
    return { groupBy = NIL, groupingOrder = NIL, sortMethod = "INDEX" }
end

-- raid roster entries { name, role, class, index, sub, isPlayer } (nil when
-- any name is unresolved or secret -> native order)
local function Roster()
    local out = {}
    local me = UnitName("player")
    for i = 1, GetNumGroupMembers() do
        local name, _, sub, _, _, class, _, _, _, _, _, role = GetRaidRosterInfo(i)
        if PR.issecretvalue(name) or PR.issecretvalue(sub) or not name then return nil end
        if PR.issecretvalue(class) then class = nil end
        local unit = "raid" .. i
        local short = Ambiguate(name, "none")
        if PR.issecretvalue(role) then role = nil end
        if not role or role == "" then
            local r = Plain(UnitGroupRolesAssigned(unit))
            role = (r and r ~= "NONE") and r or "NONE"
        end
        out[#out + 1] = { name = short, role = role, class = class or "", index = i, sub = sub,
                          isPlayer = (Ambiguate(name, "short") == me) }
    end
    return out
end

-- nameList for a set of roster entries ordered by the sort settings
local function NameList(entries, l, withUnknown)
    local s = l.sort
    local rolePri = {}
    for i, r in ipairs(s.roles) do rolePri[r] = i end
    rolePri.NONE = 9
    local classPri = {}
    local i = 0
    for c in CLASS_ORDER:gmatch("[^,]+") do i = i + 1; classPri[c] = i end
    table.sort(entries, function(a, b)
        if a.isPlayer ~= b.isPlayer then
            if s.player == "first" then return a.isPlayer end
            if s.player == "last" then return b.isPlayer end
        end
        if s.mode == "ROLE" then
            local ra, rb = rolePri[a.role] or 9, rolePri[b.role] or 9
            if ra ~= rb then return ra < rb end
            return a.name < b.name
        elseif s.mode == "CLASS" then
            local ca, cb = classPri[a.class] or 99, classPri[b.class] or 99
            if ca ~= cb then return ca < cb end
            return a.name < b.name
        elseif s.mode == "NAME" then
            return a.name < b.name
        end
        return a.index < b.index
    end)
    local names = {}
    for _, e in ipairs(entries) do
        if not (s.player == "hide" and e.isPlayer) then names[#names + 1] = e.name end
    end
    if withUnknown then names[#names + 1] = UNKNOWNOBJECT or "Unknown" end
    return table.concat(names, ",")
end

-- sort attributes for one raid header (group nil = merged header)
function PR:RaidSortAttrs(l, group, roster, filterStr)
    local attrs = BaseSort(l)
    attrs.groupFilter = group and tostring(group) or filterStr
    attrs.nameList = NIL
    local needList = l.sort.player ~= "default"
    if not needList or not roster or not IsInRaid() then return attrs end
    local mine
    for _, e in ipairs(roster) do if e.isPlayer then mine = e.sub end end
    if group and group ~= mine then return attrs end
    local set = {}
    for _, e in ipairs(roster) do
        if group then
            if e.sub == group then set[#set + 1] = e end
        elseif l.groups[e.sub] then
            set[#set + 1] = e
        end
    end
    self.sortUsesNames = true
    return { groupBy = NIL, groupingOrder = NIL, sortMethod = "NAMELIST", groupFilter = NIL,
             nameList = NameList(set, l, not group) }
end

-------------------------------------------------------------------------------
-- Visibility (state drivers on the containers)
-------------------------------------------------------------------------------
local MACROS = {
    raid = {
        group = { [true] = "[@raid1,exists] show; [@party1,exists] hide; show", [false] = "[@raid1,exists] show; hide" },
        small = { [true] = "[@raid10,exists] show; [@raid1,exists][@party1,exists] hide; show", [false] = "[@raid10,exists] show; hide" },
        arena = { [true] = "[@raid1,exists][@party1,exists] hide; show", [false] = "hide" },
    },
    party = {
        group = { [true] = "[@raid1,exists] hide; show", [false] = "[@raid1,exists] hide; [@party1,exists] show; hide" },
        small = { [true] = "[@raid10,exists] hide; show", [false] = "[@raid10,exists] hide; [@raid1,exists][@party1,exists] show; hide" },
        arena = { [true] = "show", [false] = "[@raid1,exists][@party1,exists] show; hide" },
    },
}

function PR:GroupMode()
    local _, itype = IsInInstance()
    if itype == "arena" then return "arena" end
    if self:L("party").enabled and self:L("party").smallRaid and itype ~= "pvp" then return "small" end
    return "group"
end

-- the party frames show raid members (arena / small raid)
function PR:PartyInRaid()
    local mode = self.mode or "group"
    if mode == "arena" then return true end
    return mode == "small" and IsInRaid() and GetNumGroupMembers() < 10
end

function PR:ApplyVisibility()
    self.mode = self:GroupMode()
    for _, kind in ipairs(self.KINDS) do
        local c = self.containers[kind]
        if c then
            local l = self:L(kind)
            local macro
            if not l.enabled then
                macro = "hide"
            else
                local m = MACROS[kind][self.mode]
                macro = m[l.showSolo and true or false]
                -- party frames off: the raid frames don't take over parties
                if kind == "raid" and not self:L("party").enabled and self.mode == "group" then
                    macro = l.showSolo and "[@raid1,exists] show; [@party1,exists] hide; show" or m[false]
                end
            end
            if self:FD(c).macro ~= macro then
                self:FD(c).macro = macro
                RegisterStateDriver(c, "visibility", macro)
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Party layout
-------------------------------------------------------------------------------
function PR:LayoutParty()
    local H = self.headers.party
    local c = self.containers.party
    if not (H.main and c) then return end
    local l = self:L("party")
    local w, h = l.width, l.height
    local inRaid = self:PartyInRaid()
    local pos = l.sort.player
    local useSelf = (pos == "first" or pos == "last") and not inRaid and H.self ~= nil
    local spacing = self:SpacingOf("party")
    local point, x, y = UnitPoint(l.growth, spacing)
    local attrs = BaseSort(l)
    attrs.point, attrs.xOffset, attrs.yOffset = point, x, y
    attrs.showPlayer = not (useSelf or pos == "hide")
    attrs.showSolo = l.showSolo and attrs.showPlayer or false
    attrs.showRaid = true
    attrs.groupFilter = (self.mode == "small") and "1" or NIL
    attrs.nameList = NIL
    SetAttrs(H.main, attrs)

    -- corner + slot step
    local corner
    if l.growth == "UP" then corner = "BOTTOMLEFT"
    elseif l.growth == "LEFT" then corner = "TOPRIGHT"
    else corner = "TOPLEFT" end
    local stepX, stepY = 0, 0
    if l.growth == "DOWN" then stepY = -(h + spacing)
    elseif l.growth == "UP" then stepY = h + spacing
    elseif l.growth == "RIGHT" then stepX = w + spacing
    else stepX = -(w + spacing) end

    local slots = self:PartySlots()
    local shown = math.max(1, math.min(5, IsInGroup() and GetNumGroupMembers() or 1))
    if pos == "hide" then shown = math.max(1, shown - 1) end
    local shift = l.centered and math.max(0, slots - shown) / 2 or 0

    local first = shift
    if useSelf and pos == "first" then first = shift + 1 end
    H.main:ClearAllPoints()
    H.main:SetPoint(corner, c, corner, stepX * first, stepY * first)

    local f = H.self
    if f then
        if useSelf and (IsInGroup() or l.showSolo) then
            RegisterUnitWatch(f)
            f:ClearAllPoints()
            local slot = shift
            if pos == "last" then slot = shift + (IsInGroup() and (shown - 1) or 0) end
            f:SetPoint(corner, c, corner, stepX * slot, stepY * slot)
        else
            UnregisterUnitWatch(f)
            f:Hide()
        end
    end
    GUI:SetMoverSize(self.MOVER.party, self:PartyFootprint())
end

-------------------------------------------------------------------------------
-- Raid layout
-------------------------------------------------------------------------------
local function OccupiedGroups()
    local occ = {}
    if not IsInRaid() then return nil end
    for i = 1, GetNumGroupMembers() do
        local _, _, sub = GetRaidRosterInfo(i)
        sub = Plain(sub)
        if not sub then return nil end
        occ[sub] = true
    end
    return occ
end

function PR:LayoutRaid()
    local H = self.headers.raid
    local c = self.containers.raid
    if not c then return end
    local l = self:L("raid")
    if l.mergeGroups and not H.merged then self:CreateRaidFrames(true) end
    if not l.mergeGroups and not H[1] then self:CreateRaidFrames(false) end
    local w, h = self:ButtonSize("raid")
    local bw, bh = self:GroupBox(w, h, l.unitGrowth, self:SpacingOf("raid"))
    local _, _, corner = Directions(l.unitGrowth, l.groupGrowth)
    local roster = (l.sort.player ~= "default") and Roster() or nil
    self.sortUsesNames = false

    local filter = {}
    for g = 1, 8 do if l.groups[g] then filter[#filter + 1] = tostring(g) end end
    local filterStr = (#filter > 0) and table.concat(filter, ",") or "9"

    if l.mergeGroups then
        for g = 1, 8 do if H[g] then H[g]:Hide() end end
        local hdr = H.merged
        local attrs = MergedAttrs(l)
        for k, v in pairs(self:RaidSortAttrs(l, nil, roster, filterStr)) do attrs[k] = v end
        SetAttrs(hdr, attrs)
        hdr:ClearAllPoints()
        hdr:SetPoint(corner, c, corner, 0, 0)
        hdr:Show()
        self:UpdateGroupNumbers(nil)
    else
        if H.merged then H.merged:Hide() end
        local occ = l.collapseEmpty and OccupiedGroups() or nil
        local slots = {}
        for _, g in ipairs(l.groupOrder) do
            if l.groups[g] and (not occ or occ[g]) then slots[#slots + 1] = g end
        end
        -- centering along the group axis inside the 4-group area
        local ox, oy = 0, 0
        if l.centered and IsInRaid() and #slots > 0 and #slots < 4 then
            local fw, fh = self:RaidFootprint(4, w, h)
            local uw, uh = self:RaidFootprint(#slots, w, h)
            local hdir, vdir = Directions(l.unitGrowth, l.groupGrowth)
            if IsVertical(l.groupGrowth) then oy = ((vdir == "UP") and 1 or -1) * (fh - uh) / 2
            else ox = ((hdir == "LEFT") and -1 or 1) * (fw - uw) / 2 end
        end
        local used = {}
        for i, g in ipairs(slots) do
            local hdr = H[g]
            used[g] = true
            local attrs = RaidAttrs(l, g)
            for k, v in pairs(self:RaidSortAttrs(l, g, roster)) do attrs[k] = v end
            SetAttrs(hdr, attrs)
            local x, y = self:GroupSlot(i - 1, l, bw, bh)
            hdr:ClearAllPoints()
            hdr:SetPoint(corner, c, corner, x + ox, y + oy)
            hdr:Show()
        end
        for g = 1, 8 do
            if H[g] and not used[g] then H[g]:Hide() end
        end
        self:UpdateGroupNumbers(slots)
    end
    GUI:SetMoverSize(self.MOVER.raid, self:RaidFootprint(4, l.width, l.height))
end

-------------------------------------------------------------------------------
-- Group numbers: a label per shown group next to its first button (raid,
-- separate groups). Plain font strings on a plain child of the container,
-- anchored to the group headers out of combat only.
-------------------------------------------------------------------------------
-- label point / header point per growth direction inside a group
local LABEL_POINT = { DOWN = { "BOTTOM", "TOP", 0, 2 }, UP = { "TOP", "BOTTOM", 0, -2 },
                      RIGHT = { "RIGHT", "LEFT", -2, 0 }, LEFT = { "LEFT", "RIGHT", 2, 0 } }

-- styles one label and anchors it at the first button side of `anchor`
-- (a group header, or the first preview frame of a group)
function PR:PaintGroupLabel(fs, anchor, group)
    local l = self:L("raid")
    local gn = l.groupNumbers
    local lp = LABEL_POINT[l.unitGrowth] or LABEL_POINT.DOWN
    self:ApplyFont(fs, { outline = "global" }, math.max(tonumber(gn.size) or 10, 6), "raid")
    local c = gn.color or { 1, 1, 1, 0.75 }
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    fs:SetText(tostring(group))
    fs:ClearAllPoints()
    fs:SetPoint(lp[1], anchor, lp[2], lp[3] + (tonumber(gn.x) or 0), lp[4] + (tonumber(gn.y) or 0))
    fs:Show()
end

-- slots: shown group numbers in header order (nil = none, merged list)
function PR:UpdateGroupNumbers(slots)
    local c = self.containers.raid
    if not c then return end
    local gn = self:L("raid").groupNumbers
    local labels = self.groupLabels or {}
    self.groupLabels = labels
    local n = 0
    if slots and gn and gn.enabled then
        local holder = self.groupLabelHolder
        if not holder then
            holder = CreateFrame("Frame", nil, c)
            holder:SetAllPoints(c)
            holder:SetFrameLevel(c:GetFrameLevel() + 40)
            self.groupLabelHolder = holder
        end
        for _, g in ipairs(slots) do
            local hdr = self.headers.raid[g]
            local first = hdr and hdr:GetAttribute("child1")
            if first and first:IsShown() then
                n = n + 1
                local fs = labels[n]
                if not fs then
                    fs = holder:CreateFontString(nil, "OVERLAY")
                    labels[n] = fs
                end
                self:PaintGroupLabel(fs, hdr, g)
            end
        end
    end
    for i = n + 1, #labels do labels[i]:Hide() end
end

-------------------------------------------------------------------------------
-- Sizes of every button (tier changes, slider drags)
-------------------------------------------------------------------------------
function PR:ApplySizes()
    if InCombatLockdown() then self.layoutDirty = true return end
    for frame, kind in pairs(self.frames) do
        local w, h = self:ButtonSize(kind, frame)
        if math.abs(frame:GetWidth() - w) > 0.01 or math.abs(frame:GetHeight() - h) > 0.01 then
            frame:SetSize(w, h)
        end
    end
end

-------------------------------------------------------------------------------
-- Full layout pass (out of combat)
-------------------------------------------------------------------------------
function PR:UpdateLayout()
    if not self.spawned then return end
    if InCombatLockdown() then self.layoutDirty = true return end
    local l = self:L("raid")
    local tier = IsInRaid() and self:TierFor(self:CountMembers()) or 20
    local tierChanged = tier ~= self.activeTier
    self.activeTier = tier
    for kind, c in pairs(self.containers) do
        local strata = self:L(kind).strata or "LOW"
        if c:GetFrameStrata() ~= strata then c:SetFrameStrata(strata) end
        for _, hdr in pairs(self.headers[kind] or {}) do
            if hdr:GetFrameStrata() ~= strata then hdr:SetFrameStrata(strata) end
        end
    end
    self:Step(self.ApplyVisibility, self)
    if self:L("party").enabled then self:Step(self.LayoutParty, self) end
    if l.enabled then self:Step(self.LayoutRaid, self) end
    if tierChanged then
        for frame, kind in pairs(self.frames) do
            if kind == "raid" then self:Step(self.LayoutButton, self, frame) end
        end
    end
    self:Step(self.ApplySizes, self)
    self:RunHooks("groupLayout")
    if self.LayoutPreview then self:Step(self.LayoutPreview, self) end
end

-- roster changes: debounced to one pass per frame (one flag, no new timer /
-- closure per event: raid forming fires dozens)
local rosterPending = false
local function RunRosterLayout()
    rosterPending = false
    GUI:RunOOC(function() PR:UpdateLayout() end, "pr-layout")
end

function PR:OnRosterChanged()
    -- range ticker only runs while grouped (not protected: also in combat)
    if self.UpdateRangeSpells then self:UpdateRangeSpells() end
    if InCombatLockdown() then self.layoutDirty = true return end
    if rosterPending then return end
    rosterPending = true
    C_Timer.After(0, RunRosterLayout)
end

function PR:QueueSortUpdate()
    self:OnRosterChanged()
end
