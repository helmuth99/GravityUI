-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: extra frames (tanks + chosen players)
--
-- A second copy of chosen raid members in its own mover ("Extra Frames"),
-- kind "extra" with a complete layout table of its own. Two oUF group
-- headers under one container (visibility driver on the container):
--   tanks    groupFilter on the assigned role TANK (optionally also the
--            raid roles MAINTANK / MAINASSIST); follows role changes in
--            combat by itself
--   players  nameList of the chosen players (names as the raid roster shows
--            them: "Name" or "Name-Realm"); changed out of combat only
-- The players header continues after the tanks header in the wrap
-- direction. Both headers are created and pre-spawned out of combat on the
-- first layout pass that wants them.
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
local CAP_TANKS, CAP_PLAYERS = 8, 10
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
    t.mainTanks = false           -- also the raid roles main tank / main assist
    t.excludeSelf = false         -- never show yourself
    t.players = {}                -- chosen players (roster names)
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
    local per = math.floor(tonumber(l.wrapAfter) or 0)
    if per <= 0 then per = cap end
    per = U.Clamp(per, 1, cap)
    return per, math.ceil(cap / per)
end

local function NameList(l)
    local names = {}
    for _, n in ipairs(type(l.players) == "table" and l.players or {}) do
        if type(n) == "string" and n ~= "" then names[#names + 1] = n end
    end
    return table.concat(names, ",")
end

local function BaseAttrs(l, cap)
    local per, cols = Wrap(l, cap)
    local point, x, y = PR.UnitPoint(l.growth, PR:SpacingOf(KIND))
    return {
        showRaid = true, showParty = (l.showIn == "group"), showPlayer = not l.excludeSelf, showSolo = false,
        point = point, xOffset = x, yOffset = y,
        unitsPerColumn = per, maxColumns = cols,
        columnSpacing = PR:SpacingOf(KIND, "wrapSpacing"),
        columnAnchorPoint = COLUMN_ANCHOR[l.wrapGrowth] or "LEFT",
    }
end

local function TankAttrs(l)
    local a = BaseAttrs(l, CAP_TANKS)
    a.groupFilter = l.mainTanks and "TANK,MAINTANK,MAINASSIST" or "TANK"
    a.sortMethod = "INDEX"
    return a
end

local function PlayerAttrs(l)
    local a = BaseAttrs(l, CAP_PLAYERS)
    a.nameList = NameList(l)
    a.sortMethod = "NAMELIST"
    return a
end

local function Macro(l)
    if not l.enabled then return "hide" end
    if l.showIn == "group" then return "[@raid1,exists][@party1,exists] show; hide" end
    return "[@raid1,exists] show; hide"
end

local function Footprint(l)
    local w, h = X.Size(KIND)
    local per = Wrap(l, CAP_PLAYERS)
    local total = 6
    local s, cs = PR:SpacingOf(KIND), PR:SpacingOf(KIND, "wrapSpacing")
    if X.IsVertical(l.growth) == X.IsVertical(l.wrapGrowth) then return X.LineSize(total, l.growth, w, h, s) end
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
    E.container = X.Container(MOVER, LABEL, "GravityUIv2_ExtraContainer", KIND, fw, fh, DEFAULT_POS)
    NewHeader("tanks", "GravityUIv2_ExtraTanks", TankAttrs(l), CAP_TANKS)
    NewHeader("players", "GravityUIv2_ExtraPlayers", PlayerAttrs(l), CAP_PLAYERS)
end

-------------------------------------------------------------------------------
-- Layout (out of combat)
-------------------------------------------------------------------------------
local OPP = { TOP = "BOTTOM", BOTTOM = "TOP", LEFT = "RIGHT", RIGHT = "LEFT" }

-- the players header continues after the tanks header in the wrap direction
local function Follow(l, corner)
    local v, h = corner:match("^(TOP)") or "BOTTOM", corner:find("RIGHT") and "RIGHT" or "LEFT"
    local ws = PR:SpacingOf(KIND, "wrapSpacing")
    local wg = l.wrapGrowth
    if wg == "RIGHT" or wg == "LEFT" then
        return v .. h, v .. OPP[h], (wg == "RIGHT") and ws or -ws, 0
    end
    return v .. h, OPP[v] .. h, 0, (wg == "UP") and ws or -ws
end

function PR:LayoutExtra()
    if InCombatLockdown() then return end
    local l = self:L(KIND)
    if not E.container then
        if not l.enabled then return end
        Create(l)
        if not E.container then return end
    end
    local c = E.container
    X.SetStrata(c, KIND)
    local _, _, corner = PR.Directions(l.growth, l.wrapGrowth)
    local T, P = E.tanks, E.players
    if T then
        X.SetStrata(T, KIND)
        X.SetAttrs(T, TankAttrs(l))
        T:ClearAllPoints()
        T:SetPoint(corner, c, corner, 0, 0)
        T:SetShown(l.tanks and true or false)
    end
    if P then
        X.SetStrata(P, KIND)
        X.SetAttrs(P, PlayerAttrs(l))
        P:ClearAllPoints()
        if T and l.tanks then
            local p, rp, x, y = Follow(l, corner)
            P:SetPoint(p, T, rp, x, y)
        else
            P:SetPoint(corner, c, corner, 0, 0)
        end
        P:SetShown(NameList(l) ~= "")
    end
    X.SetDriver(c, Macro(l))
    GUI:SetMoverSize(MOVER, Footprint(l))
    GUI:SetMoverEnabled(MOVER, l.enabled and true or false)
end

PR:AddHook("groupLayout", function() PR:LayoutExtra() end)

-- adds your current target (a player) to the chosen players
function PR:AddExtraPlayer(unit)
    unit = unit or "target"
    if not (UnitExists(unit) and Plain(UnitIsPlayer(unit))) then return false end
    local name, realm = UnitName(unit)
    if issecretvalue(name) or issecretvalue(realm) or not name then return false end
    if realm and realm ~= "" then name = name .. "-" .. realm end
    local l = self:L(KIND)
    if type(l.players) ~= "table" then l.players = {} end
    for _, n in ipairs(l.players) do if n == name then return false, "exists" end end
    l.players[#l.players + 1] = name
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
    local w, h = X.Size(KIND)
    local list = {}
    if l.tanks then list[1], list[2] = FAKE[1], FAKE[2] end
    local nPlayers = math.min(#(type(l.players) == "table" and l.players or {}), 3)
    -- nothing chosen yet: sample players, so the look can be set up
    if #list == 0 and nPlayers == 0 then nPlayers = 3 end
    for i = 1, nPlayers do list[#list + 1] = FAKE[2 + i] end
    local per = Wrap(l, CAP_PLAYERS)
    local _, _, corner = PR.Directions(l.growth, l.wrapGrowth)
    local s, cs = PR:SpacingOf(KIND), PR:SpacingOf(KIND, "wrapSpacing")
    local dx, dy = X.Step(l.growth, w, h, s)
    local cx, cy = X.Step(l.wrapGrowth, w, h, cs)
    local parallel = X.IsVertical(l.growth) == X.IsVertical(l.wrapGrowth)
    for i, e in ipairs(list) do
        local col, row = math.floor((i - 1) / per), (i - 1) % per
        local x, y
        if parallel then x, y = dx * (i - 1), dy * (i - 1) else x, y = dx * row + cx * col, dy * row + cy * col end
        local fake = X.Fake(i, e[1], e[2], e[3], { role = e[4] })
        X.Place(X.PreviewFrame(PV.pool, root, KIND, i), corner, root, corner, x, y, fake)
    end
    X.HidePool(PV.pool, #list + 1)
    root:Show()
    if E.container then E.container:SetAlpha(0) end
end

PR:AddHook("previewLayout", LayoutPreview)
