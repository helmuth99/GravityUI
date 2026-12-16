-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: extra frames (roles + chosen players)
--
-- A second copy of chosen raid members in its own mover ("Extra Frames"),
-- kind "extra" with a complete layout table of its own. oUF group headers
-- under one container (visibility driver on the container):
--   tanks    groupFilter on the assigned roles (tanks / healers / damage
--            dealers, optionally also the raid roles MAINTANK /
--            MAINASSIST); follows role changes in combat by itself
--   players  nameList of the chosen players (names as the raid roster shows
--            them: "Name" or "Name-Realm"); changed out of combat only.
--            A break entry ("--") in the list starts the next block: one
--            header per block (players, players2 ... up to MAX_BLOCKS)
-- Every header continues after the previous one in the wrap direction.
-- Headers are created and pre-spawned out of combat on the first layout
-- pass that wants them. l.specs (empty = every spec) hides the container
-- for the other specializations of your class.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
local U = GUI.Utils
local X = PR.Extra

local issecretvalue = PR.issecretvalue
local Plain = PR.Plain

local KIND = "extra"
local MOVER, LABEL = "PR_extra", "Extra Frames"
local DEFAULT_POS = { "BOTTOMLEFT", "BOTTOMLEFT", 40, 520 }
local CAP_TANKS, CAP_ROLES, CAP_PLAYERS = 8, 30, 10
local MAX_BLOCKS = 4
local BREAK = "--"                -- break entry in the chosen players list
PR.EXTRA_BREAK = BREAK
PR.EXTRA_MAX_BLOCKS = MAX_BLOCKS
local COLUMN_ANCHOR = { RIGHT = "LEFT", LEFT = "RIGHT", DOWN = "TOP", UP = "BOTTOM" }

-------------------------------------------------------------------------------
-- Defaults: the raid look (icons, texts, power, dispel, range)
-------------------------------------------------------------------------------
local function Defaults()
    local t = X.GroupDefaults(100, 44)
    local raid = PR.LayoutDefaults("raid")
    for _, k in ipairs({ "icons", "texts", "power", "dispel", "range" }) do t[k] = U.DeepCopy(raid[k]) end
    t.spacing = 2
    t.enabled = false
    t.showIn = "raid"             -- raid | group (parties as well)
    t.tanks = true                -- members with the assigned role TANK
    t.healers = false             -- ... HEALER
    t.damagers = false            -- ... DAMAGER
    t.mainTanks = false           -- also the raid roles main tank / main assist
    t.excludeSelf = false         -- never show yourself
    t.hideOffline = false         -- offline members are left out (applied out of combat)
    t.players = {}                -- chosen players (roster names, BREAK = next block)
    t.favorites = {}              -- [name] = true: stays on the list (auto remove)
    t.autoRemove = false          -- players without star leave the list with the group
    t.specs = {}                  -- [specID] = true; none of your class = every spec
    t.growth = "DOWN"             -- inside a column
    t.wrapAfter = 5               -- frames per column, 0 = no wrap
    t.wrapGrowth = "RIGHT"        -- where the next column goes
    t.wrapSpacing = 6
    return t
end
PR.DEFAULTS.extra = Defaults()
table.insert(X.KINDS, KIND)       -- later sections (auras) are copied in as well

-------------------------------------------------------------------------------
-- Headers
-------------------------------------------------------------------------------
local E = { prespawned = {} }
PR.extraFrames = E

local function Wrap(l, cap)
    -- wrap along the growth = one line, no columns (PR.WrapOf)
    if PR.WrapsInLine(l) then return cap, 1 end
    local per = math.floor(tonumber(l.wrapAfter) or 0)
    if per <= 0 then per = cap end
    per = U.Clamp(per, 1, cap)
    return per, math.ceil(cap / per)
end

-- chosen players split at the break entries: { { names }, ... } (at most
-- MAX_BLOCKS; later breaks are ignored, empty blocks dropped)
local function Blocks(l)
    local blocks, cur = {}, {}
    for _, n in ipairs(type(l.players) == "table" and l.players or {}) do
        if n == BREAK then
            if #cur > 0 and #blocks < MAX_BLOCKS - 1 then
                blocks[#blocks + 1] = cur
                cur = {}
            end
        elseif type(n) == "string" and n ~= "" then
            cur[#cur + 1] = n
        end
    end
    if #cur > 0 then blocks[#blocks + 1] = cur end
    return blocks
end

local function NameList(l, i)
    local b = Blocks(l)[i or 1]
    return b and table.concat(b, ",") or ""
end

local function BlockKey(i) return i == 1 and "players" or ("players" .. i) end

-- assigned roles shown by the role header ("" = none)
local function RoleFilter(l)
    local f = {}
    if l.tanks then f[#f + 1] = "TANK" end
    if l.healers then f[#f + 1] = "HEALER" end
    if l.damagers then f[#f + 1] = "DAMAGER" end
    if l.tanks and l.mainTanks then f[#f + 1] = "MAINTANK"; f[#f + 1] = "MAINASSIST" end
    return table.concat(f, ",")
end

local function RoleCap(l)
    return (l.healers or l.damagers) and CAP_ROLES or CAP_TANKS
end

-- your specialization may show the frames (specs of other classes in the
-- list do not count: a profile shared with another class shows everywhere)
local function SpecAllowed(l)
    local specs = type(l.specs) == "table" and l.specs or nil
    if not specs or not next(specs) then return true end
    local cur = PR.CurrentSpecID and PR:CurrentSpecID()
    if not cur then return true end
    if specs[cur] then return true end
    local _, class = UnitClass("player")
    for _, sid in ipairs((PR.CLASS_SPECS or {})[class or ""] or {}) do
        if specs[sid] then return false end
    end
    return true
end
PR.ExtraSpecAllowed = function(_, l) return SpecAllowed(l) end

-- roster name of a player unit ("Name" or "Name-Realm"), nil if unknown
local function RosterName(unit)
    if not (UnitExists(unit) and Plain(UnitIsPlayer(unit))) then return nil end
    local name, realm = UnitName(unit)
    if issecretvalue(name) or issecretvalue(realm) or not name then return nil end
    -- (WoW Forever: the second return is the surname, not a realm)
    if realm and realm ~= "" and not GUI.isForever then name = name .. "-" .. realm end
    return name
end

-- "Hide offline": the group read out of combat. members: in roster order
-- { name, role, online }, online[name] (also by the short name)
local function ReadRoster()
    local members, online = {}, {}
    local units = {}
    local raid = Plain(IsInRaid())
    if raid then
        for i = 1, (GetNumGroupMembers() or 0) do units[#units + 1] = "raid" .. i end
    else
        units[1] = "player"
        for i = 1, (GetNumSubgroupMembers and GetNumSubgroupMembers() or 0) do units[#units + 1] = "party" .. i end
    end
    for i, unit in ipairs(units) do
        local name = RosterName(unit)
        if name then
            local con = UnitIsConnected and UnitIsConnected(unit)
            local on = true
            if con ~= nil and not issecretvalue(con) then on = con and true or false end
            local role = Plain(UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)) or "NONE"
            local raidRole
            if raid and GetRaidRosterInfo then
                local r = select(10, GetRaidRosterInfo(i))
                if r and not issecretvalue(r) then raidRole = r end
            end
            members[#members + 1] = { name = name, role = role, raidRole = raidRole, online = on, isPlayer = Plain(UnitIsUnit(unit, "player")) and true or false }
            online[name] = on
            local short = name:match("^([^%-]+)")
            if short and online[short] == nil then online[short] = on end
        end
    end
    return members, online
end

-- the role header as a name list of the online members (tanks > healers >
-- damage dealers); used while "Hide offline" is on
local function RoleNames(l)
    local members = ReadRoster()
    local order = { TANK = 1, HEALER = 2, DAMAGER = 3 }
    local want = { TANK = l.tanks, HEALER = l.healers, DAMAGER = l.damagers }
    local picked = {}
    for idx, m in ipairs(members) do
        local ok = want[m.role]
        local rank = order[m.role] or 1
        if not ok and l.tanks and l.mainTanks and (m.raidRole == "MAINTANK" or m.raidRole == "MAINASSIST") then ok, rank = true, 1 end
        if ok and m.online and not (l.excludeSelf and m.isPlayer) then
            picked[#picked + 1] = { name = m.name, rank = rank, idx = idx }
        end
    end
    table.sort(picked, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.idx < b.idx
    end)
    local names = {}
    for _, p in ipairs(picked) do names[#names + 1] = p.name end
    return table.concat(names, ",")
end
PR.ExtraRoleNames = function(_, l) return RoleNames(l) end

-- breaks only between players (no leading, trailing or double breaks)
local function TidyBreaks(list)
    for i = #list, 1, -1 do
        if list[i] == BREAK and (i == 1 or i == #list or list[i - 1] == BREAK) then table.remove(list, i) end
    end
    if list[1] == BREAK then table.remove(list, 1) end
end

-- "Remove players who leave the group": a chosen player without star that
-- was in the group this session and is gone for GRACE seconds (roster updates
-- can miss a member for a moment) leaves the list. Never in combat; players
-- never seen in the group stay (e.g. right after a login).
local seen, missing = {}, {}
local GRACE = 3
local recheckQueued = false
local function AutoRemove(l)
    if not (l.enabled and l.autoRemove) or InCombatLockdown() then return false end
    local list = type(l.players) == "table" and l.players
    if not list or #list == 0 then return false end
    local _, present = ReadRoster()
    local fav = type(l.favorites) == "table" and l.favorites or {}
    local now, changed, recheck = GetTime(), false, false
    for i = #list, 1, -1 do
        local n = list[i]
        if n ~= BREAK then
            if present[n] ~= nil then
                seen[n], missing[n] = true, nil
            elseif seen[n] and not fav[n] then
                if not missing[n] then
                    missing[n], recheck = now, true
                elseif now - missing[n] >= GRACE then
                    table.remove(list, i)
                    seen[n], missing[n] = nil, nil
                    changed = true
                else
                    recheck = true
                end
            end
        end
    end
    if changed then TidyBreaks(list) end
    if recheck and not recheckQueued then
        recheckQueued = true
        C_Timer.After(GRACE + 0.5, function()
            recheckQueued = false
            PR:OnRosterChanged()
        end)
    end
    return changed
end
PR.ExtraAutoRemove = function(_, l) return AutoRemove(l) end

local function BaseAttrs(l, cap)
    local per, cols = Wrap(l, cap)
    local point, x, y = PR.UnitPoint(l.growth, PR:SpacingOf(KIND))
    return {
        showRaid = true, showParty = (l.showIn == "group"), showPlayer = not l.excludeSelf, showSolo = false,
        point = point, xOffset = x, yOffset = y,
        unitsPerColumn = per, maxColumns = cols,
        columnSpacing = PR:SpacingOf(KIND, "wrapSpacing"),
        columnAnchorPoint = COLUMN_ANCHOR[PR.WrapOf(l)] or "LEFT",
    }
end

local function TankAttrs(l)
    local a = BaseAttrs(l, RoleCap(l))
    if l.hideOffline then
        -- a name list of the online members (follows roles out of combat)
        a.nameList = RoleNames(l)
        a.groupFilter = false
        a.sortMethod = "NAMELIST"
        a.groupBy = false
        a.groupingOrder = false
        return a
    end
    a.nameList = false
    local f = RoleFilter(l)
    a.groupFilter = f ~= "" and f or "TANK"
    a.sortMethod = "INDEX"
    -- several roles: tanks first, then healers, then damage dealers
    local n = (l.tanks and 1 or 0) + (l.healers and 1 or 0) + (l.damagers and 1 or 0)
    if n > 1 then
        a.groupBy = "ASSIGNEDROLE"
        a.groupingOrder = "TANK,HEALER,DAMAGER,NONE"
    else
        -- false (not nil): SetAttrs skips nil, a grouping set before must go
        a.groupBy = false
        a.groupingOrder = false
    end
    return a
end

local function PlayerAttrs(l, i)
    local a = BaseAttrs(l, CAP_PLAYERS)
    local list = NameList(l, i)
    if l.hideOffline and list ~= "" then
        local _, online = ReadRoster()
        local keep = {}
        for name in list:gmatch("[^,]+") do
            if online[name] ~= false then keep[#keep + 1] = name end
        end
        list = table.concat(keep, ",")
    end
    a.nameList = list
    a.sortMethod = "NAMELIST"
    return a
end

local function Macro(l)
    if not l.enabled or not SpecAllowed(l) then return "hide" end
    if l.showIn == "group" then return "[@raid1,exists][@party1,exists] show; hide" end
    return "[@raid1,exists] show; hide"
end

local function Footprint(l)
    local w, h = X.Size(KIND)
    local per = Wrap(l, CAP_PLAYERS)
    local total = (l.healers or l.damagers) and 10 or 6
    local s, cs = PR:SpacingOf(KIND), PR:SpacingOf(KIND, "wrapSpacing")
    if X.IsVertical(l.growth) == X.IsVertical(PR.WrapOf(l)) then return X.LineSize(total, l.growth, w, h, s) end
    local along, across = math.min(per, total), math.ceil(total / per) + 1
    if X.IsVertical(l.growth) then
        return across * w + (across - 1) * cs, along * h + (along - 1) * s
    end
    return along * w + (along - 1) * s, across * h + (across - 1) * cs
end

local function Prespawn(key, n)
    local hdr, c = E[key], E.container
    if n <= (E.prespawned[key] or 0) then return end
    local wasShown = c:IsShown()
    c:Show()
    PR.spawnKind = KIND
    hdr:SetAttribute("startingIndex", -(n - 1))
    hdr:Show()
    hdr:SetAttribute("startingIndex", 1)
    PR.spawnKind = nil
    if not wasShown then c:Hide() end
    E.prespawned[key] = n
end

local function NewHeader(key, name, attrs, cap)
    local oUF = GUI.oUF
    X.EnsureStyle()
    oUF:SetActiveStyle(X.STYLE)
    local w, h = X.Size(KIND)
    attrs["oUF-initialConfigFunction"] = ("self:SetWidth(%d) self:SetHeight(%d)"):format(math.floor(w + 0.5), math.floor(h + 0.5))
    local orig = oUF.DisableBlizzard
    oUF.DisableBlizzard = function() end     -- never touch Blizzard's party frames
    PR.spawnKind = KIND
    local ok, hdr = pcall(oUF.SpawnHeader, oUF, name, nil, attrs)
    PR.spawnKind = nil
    oUF.DisableBlizzard = orig
    if not ok then
        geterrorhandler()(hdr)
        return
    end
    PR:FD(hdr).kind = KIND
    hdr:SetParent(E.container)
    hdr:SetFrameStrata(E.container:GetFrameStrata())
    E[key] = hdr
    Prespawn(key, cap)
end

local function Create(l)
    local oUF = GUI.oUF
    if not (oUF and oUF.SpawnHeader) then return end
    local fw, fh = Footprint(l)
    E.container = X.Container(MOVER, LABEL, "GravityUI_ExtraContainer", KIND, fw, fh, DEFAULT_POS)
    NewHeader("tanks", "GravityUI_ExtraTanks", TankAttrs(l), RoleCap(l))
    NewHeader("players", "GravityUI_ExtraPlayers", PlayerAttrs(l, 1), CAP_PLAYERS)
end

-- further blocks of chosen players: created when the list first has them
local function EnsureBlock(l, i)
    local key = BlockKey(i)
    if not E[key] then NewHeader(key, "GravityUI_ExtraPlayers" .. i, PlayerAttrs(l, i), CAP_PLAYERS) end
    return E[key]
end

-------------------------------------------------------------------------------
-- Layout (out of combat)
-------------------------------------------------------------------------------
local OPP = { TOP = "BOTTOM", BOTTOM = "TOP", LEFT = "RIGHT", RIGHT = "LEFT" }

-- the players header continues after the tanks header in the wrap direction
local function Follow(l, corner)
    local v, h = corner:match("^(TOP)") or "BOTTOM", corner:find("RIGHT") and "RIGHT" or "LEFT"
    local ws = PR:SpacingOf(KIND, "wrapSpacing")
    local wg = PR.WrapOf(l)
    if wg == "RIGHT" or wg == "LEFT" then
        return v .. h, v .. OPP[h], (wg == "RIGHT") and ws or -ws, 0
    end
    return v .. h, OPP[v] .. h, 0, (wg == "UP") and ws or -ws
end

function PR:LayoutExtra()
    if InCombatLockdown() then return end
    local l = self:L(KIND)
    if AutoRemove(l) then GUI:NotifySettingsChanged() end
    if not E.container then
        if not l.enabled then return end
        Create(l)
        if not E.container then return end
    end
    local c = E.container
    X.SetStrata(c, KIND)
    local _, _, corner = PR.Directions(l.growth, PR.WrapOf(l))
    local T = E.tanks
    local prev                    -- last shown header: the next one follows it
    if T then
        local ta = TankAttrs(l)
        local on = RoleFilter(l) ~= "" and (not l.hideOffline or ta.nameList ~= "")
        if on then Prespawn("tanks", RoleCap(l)) end
        X.SetStrata(T, KIND)
        X.SetAttrs(T, ta)
        T:ClearAllPoints()
        T:SetPoint(corner, c, corner, 0, 0)
        T:SetShown(on)
        if on then prev = T end
    end
    local nBlocks = #Blocks(l)
    for i = 1, MAX_BLOCKS do
        local P = (i <= nBlocks) and EnsureBlock(l, i) or E[BlockKey(i)]
        if P then
            local pa = PlayerAttrs(l, i)
            X.SetStrata(P, KIND)
            X.SetAttrs(P, pa)
            P:ClearAllPoints()
            if prev then
                local p, rp, x, y = Follow(l, corner)
                P:SetPoint(p, prev, rp, x, y)
            else
                P:SetPoint(corner, c, corner, 0, 0)
            end
            local on = i <= nBlocks and pa.nameList ~= ""
            P:SetShown(on)
            if on then prev = P end
        end
    end
    X.SetDriver(c, Macro(l))
    GUI:SetMoverSize(MOVER, Footprint(l))
    GUI:SetMoverEnabled(MOVER, l.enabled and true or false)
end

PR:AddHook("groupLayout", function() PR:LayoutExtra() end)

-- "Hide offline": a member going on- / offline re-reads the lists (the
-- roster pass waits for the end of combat by itself)
local CONN = {}
GUI:RegisterEvent("UNIT_CONNECTION", CONN, function()
    local l = PR:IsEnabled() and PR:L(KIND)
    if l and l.enabled and l.hideOffline then PR:OnRosterChanged() end
end)

local function PlayerList(self)
    local l = self:L(KIND)
    if type(l.players) ~= "table" then l.players = {} end
    return l.players
end

local function Favorites(self)
    local l = self:L(KIND)
    if type(l.favorites) ~= "table" then l.favorites = {} end
    return l.favorites
end

function PR:IsExtraFavorite(name)
    return name and Favorites(self)[name] and true or false
end

-- star: the player stays on the list ("Remove players who leave the group")
function PR:ToggleExtraFavorite(name)
    if not name or name == BREAK then return end
    local fav = Favorites(self)
    fav[name] = not fav[name] or nil
    return fav[name] and true or false
end

-- adds your current target (a player) to the chosen players
function PR:AddExtraPlayer(unit)
    local name = RosterName(unit or "target")
    if not name then return false end
    local list = PlayerList(self)
    for _, n in ipairs(list) do if n == name then return false, "exists" end end
    list[#list + 1] = name
    self:RefreshLayout()
    return true, name
end

-- adds the unit or removes it when it is on the list already (/gui ef)
-- returns "added" | "removed" | nil, name
function PR:ToggleExtraPlayer(unit)
    local name = RosterName(unit or "target")
    if not name then return nil end
    local list = PlayerList(self)
    for i, n in ipairs(list) do
        if n == name then
            table.remove(list, i)
            Favorites(self)[name] = nil
            TidyBreaks(list)
            self:RefreshLayout()
            return "removed", name
        end
    end
    list[#list + 1] = name
    self:RefreshLayout()
    return "added", name
end

-- list editing for the options (index based; breaks are entries too)
function PR:MoveExtraPlayer(i, dir)
    local list = PlayerList(self)
    local j = i + dir
    if not list[i] or not list[j] then return end
    list[i], list[j] = list[j], list[i]
    self:RefreshLayout()
end

function PR:RemoveExtraPlayer(i)
    local list = PlayerList(self)
    if not list[i] then return end
    local name = table.remove(list, i)
    if name ~= BREAK then Favorites(self)[name] = nil end
    self:RefreshLayout()
end

function PR:AddExtraBreak()
    local list = PlayerList(self)
    local breaks = 0
    for _, n in ipairs(list) do if n == BREAK then breaks = breaks + 1 end end
    if breaks >= MAX_BLOCKS - 1 or #list == 0 or list[#list] == BREAK then return false end
    list[#list + 1] = BREAK
    self:RefreshLayout()
    return true
end

-------------------------------------------------------------------------------
-- Preview
-------------------------------------------------------------------------------
local PV = { pool = {} }
local FAKE = {
    { "Garrik", "WARRIOR", 88, "TANK" }, { "Hollis", "PALADIN", 61, "TANK" },
    { "Ilsa", "PRIEST", 100, "HEALER" }, { "Joren", "MAGE", 47, "DAMAGER" }, { "Kessa", "ROGUE", 73, "DAMAGER" },
}

local function HidePreview()
    if PV.root then PV.root:Hide() end
    if E.container then E.container:SetAlpha(1) end
end

-- the sample players into root (pool): the Edit Mode / test preview and the
-- options preview (max: at most this many, OptionsPreview.lua)
local function PlaceSamples(root, pool, max)
    local l = PR:L(KIND)
    local w, h = X.Size(KIND)
    local list = {}
    if l.tanks then list[1], list[2] = FAKE[1], FAKE[2] end
    if l.healers then list[#list + 1] = FAKE[3] end
    if l.damagers then list[#list + 1] = FAKE[4]; list[#list + 1] = FAKE[5] end
    local nNames = 0
    for _, b in ipairs(Blocks(l)) do nNames = nNames + #b end
    local nPlayers = math.min(nNames, 3)
    -- nothing chosen yet: sample players, so the look can be set up
    if #list == 0 and nPlayers == 0 then nPlayers = 3 end
    for i = 1, nPlayers do list[#list + 1] = FAKE[2 + i] end
    local per = Wrap(l, CAP_PLAYERS)
    local _, _, corner = PR.Directions(l.growth, PR.WrapOf(l))
    local s, cs = PR:SpacingOf(KIND), PR:SpacingOf(KIND, "wrapSpacing")
    local dx, dy = X.Step(l.growth, w, h, s)
    local cx, cy = X.Step(PR.WrapOf(l), w, h, cs)
    local parallel = X.IsVertical(l.growth) == X.IsVertical(PR.WrapOf(l))
    local n = math.min(#list, max or #list)
    for i = 1, n do
        local e = list[i]
        local col, row = math.floor((i - 1) / per), (i - 1) % per
        local x, y
        if parallel then x, y = dx * (i - 1), dy * (i - 1) else x, y = dx * row + cx * col, dy * row + cy * col end
        local fake = X.Fake(i, e[1], e[2], e[3], { role = e[4] })
        X.Place(X.PreviewFrame(pool, root, KIND, i), corner, root, corner, x, y, fake)
    end
    X.HidePool(pool, n + 1)
    return n
end
PR.previewPlacers = PR.previewPlacers or {}
PR.previewPlacers[KIND] = PlaceSamples

local function LayoutPreview()
    local l = PR:L(KIND)
    local want, dim = X.PreviewMode(KIND, l.enabled and true or false)
    if not want then
        HidePreview()
        return
    end
    local fw, fh = Footprint(l)
    local holder = X.Holder(MOVER, LABEL, fw, fh, DEFAULT_POS)
    if not PV.root then
        PV.root = X.PreviewRoot()
        X.OnPreviewHide(HidePreview)
    end
    local root = PV.root
    X.SetStrata(root, KIND)
    X.PlaceRoot(root, holder, l, fw, fh)       -- always free (own mover)
    X.PreviewCaption(root, LABEL, dim, false)
    PlaceSamples(root, PV.pool)
    root:Show()
    if E.container then E.container:SetAlpha(0) end
end

PR:AddHook("previewLayout", LayoutPreview)
