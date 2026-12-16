-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: co-tank frames
--
-- The other tank(s) of the group in their own mover ("Co-Tank Frames"),
-- kind "cotank" with a complete layout table of its own (built like the
-- extra frames). oUF group headers under one container (visibility driver
-- on the container):
--   tanks  groupFilter on the assigned role TANK (optionally also the raid
--          roles MAINTANK / MAINASSIST); follows role changes in combat by
--          itself. Includes you only with "Your frame" = sorted.
--   self   your own frame (nameList of your name) before or after the tanks
--          header in the growth direction; only while "Exclude self" is off
--          and "Your frame" is first / last.
-- Headers are created and pre-spawned out of combat on the first layout pass
-- that wants them. "Only while I am a tank" hides the container unless your
-- specialization is a tank one; l.specs (empty = every spec) works like on
-- the extra frames.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
local U = GUI.Utils
local X = PR.Extra

local issecretvalue = PR.issecretvalue

local KIND = "cotank"
local MOVER, LABEL = "PR_cotank", "Co-Tank Frames"
local DEFAULT_POS = { "LEFT", "LEFT", 40, 0 }
local CAP_TANKS = 6
local COLUMN_ANCHOR = { RIGHT = "LEFT", LEFT = "RIGHT", DOWN = "TOP", UP = "BOTTOM" }
local OPP = { TOP = "BOTTOM", BOTTOM = "TOP", LEFT = "RIGHT", RIGHT = "LEFT" }

-------------------------------------------------------------------------------
-- Defaults: the raid look (icons, texts, power, dispel, range), debuffs on
-------------------------------------------------------------------------------
local function Defaults()
    local t = X.GroupDefaults(150, 40)
    local raid = PR.LayoutDefaults("raid")
    for _, k in ipairs({ "icons", "texts", "power", "dispel", "range" }) do t[k] = U.DeepCopy(raid[k]) end
    t.spacing = 2
    t.enabled = false
    t.showIn = "group"            -- raid | group (parties as well)
    t.mainTanks = false           -- also the raid roles main tank / main assist
    t.excludeSelf = true          -- never show yourself
    t.selfPos = "first"           -- your frame (exclude self off): first | last | sorted
    t.onlyTank = true             -- only while your specialization is a tank
    t.specs = {}                  -- [specID] = true; none of your class = every spec
    t.growth = "DOWN"             -- inside a column
    t.wrapAfter = 5               -- frames per column, 0 = no wrap
    t.wrapGrowth = "RIGHT"        -- where the next column goes
    t.wrapSpacing = 6
    return t
end
PR.DEFAULTS.cotank = Defaults()
table.insert(X.KINDS, KIND)       -- later sections (auras) are copied in as well

-- aura rows: debuffs, big debuffs and private auras on, buff icons off;
-- debuffs a bit bigger with time text (tank swaps)
X.AURA_ROWS[KIND] = { debuffs = true, bigDebuffs = true, private = true, buffs = false }
X.AURA_LAYOUT[KIND] = function(a)
    local d, big, pv = a.debuffs, a.bigDebuffs, a.private
    if type(d) == "table" then
        d.mode, d.size, d.max = "all", 20, 4
        if type(d.duration) == "table" then d.duration.text = true end
    end
    if type(big) == "table" then big.size = 24 end
    if type(pv) == "table" then pv.size = 20 end
end

-------------------------------------------------------------------------------
-- Headers
-------------------------------------------------------------------------------
local E = { prespawned = {} }
PR.coTankFrames = E

local function Wrap(l, cap)
    -- wrap along the growth = one line, no columns (PR.WrapOf)
    if PR.WrapsInLine(l) then return cap, 1 end
    local per = math.floor(tonumber(l.wrapAfter) or 0)
    if per <= 0 then per = cap end
    per = U.Clamp(per, 1, cap)
    return per, math.ceil(cap / per)
end

-- your frame: nil (excluded) | "first" | "last" | "sorted"
local function SelfMode(l)
    if l.excludeSelf then return nil end
    if l.selfPos == "last" or l.selfPos == "sorted" then return l.selfPos end
    return "first"
end

-- your specialization may show the frames ("Only while I am a tank" + specs)
local function Allowed(l)
    if l.onlyTank and X.PlayerRole() ~= "TANK" then return false end
    return PR:ExtraSpecAllowed(l)
end

-- your roster name ("Name"), nil if unknown
local function OwnName()
    local name = UnitName("player")
    if not name or issecretvalue(name) then return nil end
    return name
end

local function BaseAttrs(l, cap)
    local per, cols = Wrap(l, cap)
    local point, x, y = PR.UnitPoint(l.growth, PR:SpacingOf(KIND))
    return {
        showRaid = true, showParty = (l.showIn == "group"), showSolo = false,
        point = point, xOffset = x, yOffset = y,
        unitsPerColumn = per, maxColumns = cols,
        columnSpacing = PR:SpacingOf(KIND, "wrapSpacing"),
        columnAnchorPoint = COLUMN_ANCHOR[PR.WrapOf(l)] or "LEFT",
    }
end

local function TankAttrs(l)
    local a = BaseAttrs(l, CAP_TANKS)
    a.showPlayer = SelfMode(l) == "sorted"
    a.nameList = false
    a.groupFilter = l.mainTanks and "TANK,MAINTANK,MAINASSIST" or "TANK"
    a.sortMethod = "INDEX"
    -- false (not nil): SetAttrs skips nil
    a.groupBy = false
    a.groupingOrder = false
    -- no tank shown: the header shrinks to nothing (your frame after it moves up)
    a.minWidth, a.minHeight = 0.1, 0.1
    return a
end

local function SelfAttrs(l)
    local a = BaseAttrs(l, 1)
    a.showPlayer = true
    a.groupFilter = false
    a.nameList = OwnName() or ""
    a.sortMethod = "NAMELIST"
    a.minWidth, a.minHeight = 0.1, 0.1
    return a
end

local function Macro(l)
    if not l.enabled or not Allowed(l) then return "hide" end
    if l.showIn == "group" then return "[@raid1,exists][@party1,exists] show; hide" end
    return "[@raid1,exists] show; hide"
end

-- for tests / other files
PR.CoTankAttrs = function(_, l) return TankAttrs(l), SelfAttrs(l) end
PR.CoTankMacro = function(_, l) return Macro(l) end
PR.CoTankSelfMode = function(_, l) return SelfMode(l) end

-- mover / preview size: two tanks (+ your frame)
local function Count(l)
    return 2 + (SelfMode(l) and 1 or 0)
end

local function Footprint(l)
    local w, h = X.Size(KIND)
    local total = Count(l)
    local per = Wrap(l, CAP_TANKS)
    local s, cs = PR:SpacingOf(KIND), PR:SpacingOf(KIND, "wrapSpacing")
    if per >= total or X.IsVertical(l.growth) == X.IsVertical(PR.WrapOf(l)) then return X.LineSize(total, l.growth, w, h, s) end
    local along, across = per, math.ceil(total / per)
    if X.IsVertical(l.growth) then
        return across * w + (across - 1) * cs, along * h + (along - 1) * s
    end
    return along * w + (along - 1) * s, across * h + (across - 1) * cs
end

local function Prespawn(key, n)
    local hdr, c = E[key], E.container
    if not hdr or n <= (E.prespawned[key] or 0) then return end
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
    return hdr
end

local function Create(l)
    local oUF = GUI.oUF
    if not (oUF and oUF.SpawnHeader) then return end
    local fw, fh = Footprint(l)
    E.container = X.Container(MOVER, LABEL, "GravityUI_CoTankContainer", KIND, fw, fh, DEFAULT_POS)
    NewHeader("tanks", "GravityUI_CoTankTanks", TankAttrs(l), CAP_TANKS)
end

-------------------------------------------------------------------------------
-- Layout (out of combat)
-------------------------------------------------------------------------------
-- the next frame continues after prev in the growth direction (one spacing)
local function After(l, corner)
    local v, h = corner:match("^(TOP)") or "BOTTOM", corner:find("RIGHT") and "RIGHT" or "LEFT"
    local s = PR:SpacingOf(KIND)
    local g = l.growth
    if g == "RIGHT" or g == "LEFT" then
        return v .. h, v .. OPP[h], (g == "RIGHT") and s or -s, 0
    end
    return v .. h, OPP[v] .. h, 0, (g == "UP") and s or -s
end

function PR:LayoutCoTank()
    if InCombatLockdown() then return end
    local l = self:L(KIND)
    if not E.container then
        if not l.enabled then return end
        Create(l)
        if not E.container then return end
    end
    local c = E.container
    X.SetStrata(c, KIND)
    local _, _, corner = PR.Directions(l.growth, PR.WrapOf(l))
    local mode = SelfMode(l)
    local own = (mode == "first" or mode == "last") and OwnName() ~= nil
    if own and not E.self then NewHeader("self", "GravityUI_CoTankSelf", SelfAttrs(l), 1) end
    local T, S = E.tanks, E.self
    if S then
        X.SetStrata(S, KIND)
        X.SetAttrs(S, SelfAttrs(l))
        S:ClearAllPoints()
    end
    if T then
        X.SetStrata(T, KIND)
        X.SetAttrs(T, TankAttrs(l))
        T:ClearAllPoints()
    end
    local p, rp, x, y = After(l, corner)
    if own and S and T and mode == "first" then
        S:SetPoint(corner, c, corner, 0, 0)
        T:SetPoint(p, S, rp, x, y)
    elseif own and S and T then
        T:SetPoint(corner, c, corner, 0, 0)
        S:SetPoint(p, T, rp, x, y)
    else
        if T then T:SetPoint(corner, c, corner, 0, 0) end
        if S then S:SetPoint(corner, c, corner, 0, 0) end
    end
    if T then T:Show() end
    if S then S:SetShown(own) end
    X.SetDriver(c, Macro(l))
    GUI:SetMoverSize(MOVER, Footprint(l))
    GUI:SetMoverEnabled(MOVER, l.enabled and true or false)
end

PR:AddHook("groupLayout", function() PR:LayoutCoTank() end)

-------------------------------------------------------------------------------
-- Preview
-------------------------------------------------------------------------------
local PV = { pool = {} }
local FAKE = { { "Garrik", "WARRIOR", 72, "TANK" }, { "Hollis", "PALADIN", 54, "TANK" } }

local function HidePreview()
    if PV.root then PV.root:Hide() end
    if E.container then E.container:SetAlpha(1) end
end

-- the sample tanks into root (pool): the Edit Mode / test preview and the
-- options preview (max: at most this many, OptionsPreview.lua)
local function PlaceSamples(root, pool, max)
    local l = PR:L(KIND)
    local w, h = X.Size(KIND)
    local list = { FAKE[1], FAKE[2] }
    local mode = SelfMode(l)
    if mode then
        local _, class = UnitClass("player")
        local me = { OwnName() or "You", class or "WARRIOR", 100, "TANK", true }
        if mode == "last" then list[#list + 1] = me else table.insert(list, 1, me) end
    end
    local per = Wrap(l, CAP_TANKS)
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
        local fake = X.Fake(i, e[1], e[2], e[3], { role = e[4], isPlayer = e[5] or nil })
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
