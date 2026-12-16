-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: pet frames
--
-- One oUF pet header (SecureGroupPetHeaderTemplate: oUF marks it as a pet
-- header, its buttons show partypetN / raidpetN / pet) under a plain
-- container that carries the visibility state driver (a driver on the header
-- itself would re-run the whole header every time it re-evaluates). The
-- header shows party pets, raid pets and your own pet as configured, grows
-- in columns and sits in its own mover ("Pet Frames") or beside the party /
-- raid frames (position "attached"). All buttons are
-- created up front, out of combat; the header is created on the first layout
-- pass that wants pets (login or the option, always out of combat).
-- The buttons use the shared group style with the kind "pets".
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
local U = GUI.Utils
local X = PR.Extra

local KIND = "pets"
local MOVER, LABEL = "PR_pets", "Pet Frames"
local DEFAULT_POS = { "TOPLEFT", "TOPLEFT", 270, -260 }   -- right of the party frames + their targets
local COLUMN_ANCHOR = { RIGHT = "LEFT", LEFT = "RIGHT", DOWN = "TOP", UP = "BOTTOM" }

-------------------------------------------------------------------------------
-- Defaults
-------------------------------------------------------------------------------
local function Defaults()
    local t = X.GroupDefaults(80, 26)
    t.spacing = 2
    t.range.enabled = true
    t.health.colorMode = "custom"
    local n = t.texts.name
    n.point, n.x, n.y, n.size, n.maxLength, n.color = "LEFT", 3, 0, 9, 8, "custom"
    local st = t.texts.status
    st.enabled, st.point, st.x, st.y, st.size = true, "RIGHT", -2, 0, 9
    t.icons.raidMarker.size = 12
    t.party = false               -- pets of party members
    t.raid = false                -- pets of raid members
    t.includeOwn = true           -- your own pet
    t.growth = "DOWN"             -- inside a column
    t.columnGrowth = "RIGHT"      -- where the next column goes
    t.unitsPerColumn = 5
    t.maxColumns = 8
    t.columnSpacing = 4
    t.position = "free"           -- free (own mover PR_pets) | attached (beside the group frames)
    t.attachTo = "auto"           -- auto | party | raid
    t.attachSide = "RIGHT"        -- RIGHT | LEFT | BELOW | ABOVE
    t.attachGap = 8
    return t
end
PR.DEFAULTS.pets = Defaults()

-------------------------------------------------------------------------------
-- Header
-------------------------------------------------------------------------------
local P = { prespawned = 0 }
PR.petFrames = P

local function Counts(l)
    local upc = U.Clamp(math.floor(tonumber(l.unitsPerColumn) or 5), 1, 40)
    local cols = U.Clamp(math.floor(tonumber(l.maxColumns) or 8), 1, 8)
    -- column direction along the growth: one line of the same count (PR.WrapOf)
    if PR.WrapsInLine(l, "growth", "columnGrowth") then return math.min(upc * cols, 40), 1 end
    return upc, cols
end

-- buttons needed: 5 in parties (4 pets + yours), 40 in raids
local function Capacity(l)
    local upc, cols = Counts(l)
    return math.min(upc * cols, l.raid and 40 or 5)
end

local function Attrs(l)
    local upc, cols = Counts(l)
    local point, x, y = PR.UnitPoint(l.growth, PR:SpacingOf(KIND))
    return {
        showPlayer = l.includeOwn and true or false,
        showParty = l.party and true or false,
        showRaid = l.raid and true or false,
        showSolo = false,
        point = point, xOffset = x, yOffset = y,
        unitsPerColumn = upc, maxColumns = cols,
        columnSpacing = PR:SpacingOf(KIND, "columnSpacing"),
        columnAnchorPoint = COLUMN_ANCHOR[PR.WrapOf(l, "growth", "columnGrowth")] or "LEFT",
        sortMethod = "INDEX",
    }
end

local function Macro(l)
    if l.party and l.raid then return "[@raid1,exists][@party1,exists] show; hide" end
    if l.raid then return "[@raid1,exists] show; hide" end
    if l.party then return "[@raid1,exists] hide; [@party1,exists] show; hide" end
    return "hide"
end

-- area of all pet buttons (mover size)
local function Footprint(l)
    local w, h = X.Size(KIND)
    local upc = Counts(l)
    local total = Capacity(l)
    local s, cs = PR:SpacingOf(KIND), PR:SpacingOf(KIND, "columnSpacing")
    if X.IsVertical(l.growth) == X.IsVertical(l.columnGrowth) then
        return X.LineSize(total, l.growth, w, h, s)
    end
    local along = math.min(upc, total)
    local across = math.ceil(total / upc)
    if X.IsVertical(l.growth) then
        return across * w + (across - 1) * cs, along * h + (along - 1) * s
    end
    return along * w + (along - 1) * s, across * h + (across - 1) * cs
end

-- creates n buttons right away (header must be visible while doing so)
local function Prespawn(n)
    local hdr, c = P.header, P.container
    if n <= P.prespawned then return end
    local wasShown = c:IsShown()
    c:Show()
    PR.spawnKind = KIND
    hdr:SetAttribute("startingIndex", -(n - 1))
    hdr:Show()
    hdr:SetAttribute("startingIndex", 1)
    PR.spawnKind = nil
    if not wasShown then c:Hide() end
    P.prespawned = n
end

local function Create(l)
    local oUF = GUI.oUF
    if not (oUF and oUF.SpawnHeader) then return end
    local fw, fh = Footprint(l)
    P.container = X.Container(MOVER, LABEL, "GravityUI_PetContainer", KIND, fw, fh, DEFAULT_POS)
    X.EnsureStyle()
    oUF:SetActiveStyle(X.STYLE)
    local attrs = Attrs(l)
    local w, h = X.Size(KIND)
    attrs["oUF-initialConfigFunction"] = ("self:SetWidth(%d) self:SetHeight(%d)"):format(math.floor(w + 0.5), math.floor(h + 0.5))
    -- a header with showParty would take Blizzard's party frames away
    local orig = oUF.DisableBlizzard
    oUF.DisableBlizzard = function() end
    PR.spawnKind = KIND
    local ok, hdr = pcall(oUF.SpawnHeader, oUF, "GravityUI_PetHeader", "SecureGroupPetHeaderTemplate", attrs)
    PR.spawnKind = nil
    oUF.DisableBlizzard = orig
    if not ok then
        geterrorhandler()(hdr)
        return
    end
    PR:FD(hdr).kind = KIND      -- before any button exists (style kind)
    hdr:SetParent(P.container)
    hdr:SetFrameStrata(P.container:GetFrameStrata())
    P.header = hdr
    Prespawn(Capacity(l))
end

-------------------------------------------------------------------------------
-- Layout (out of combat, after every group layout pass)
-------------------------------------------------------------------------------
function PR:LayoutPets()
    if InCombatLockdown() then return end
    local l = self:L(KIND)
    local want = (l.party or l.raid) and true or false
    if not P.header then
        if not want then return end
        Create(l)
        if not P.header then return end
    end
    local hdr, c = P.header, P.container
    X.SetStrata(c, KIND)
    X.SetStrata(hdr, KIND)
    X.SetAttrs(hdr, Attrs(l))
    Prespawn(Capacity(l))
    local fw, fh = Footprint(l)
    local attached = X.Anchor(c, GUI:GetMover(MOVER), l, fw, fh)
    local _, _, corner = PR.Directions(l.growth, PR.WrapOf(l, "growth", "columnGrowth"))
    hdr:ClearAllPoints()
    hdr:SetPoint(corner, c, corner, 0, 0)
    hdr:Show()
    X.SetDriver(c, Macro(l))
    GUI:SetMoverSize(MOVER, fw, fh)
    GUI:SetMoverEnabled(MOVER, want and not attached)
end

PR:AddHook("groupLayout", function() PR:LayoutPets() end)

-------------------------------------------------------------------------------
-- Preview
-------------------------------------------------------------------------------
local PV = { pool = {} }
local PETS = {
    { "Felguard", "WARLOCK", 92 }, { "Risen Ghoul", "DEATHKNIGHT", 58 }, { "Wolf", "HUNTER", 100 },
    { "Water Elemental", "MAGE", 41 }, { "Imp", "WARLOCK", 77 }, { "Spirit Beast", "HUNTER", 100 },
    { "Treant", "DRUID", 66 }, { "Voidwalker", "WARLOCK", 49 }, { "Earth Elemental", "SHAMAN", 100 },
    { "Raptor", "HUNTER", 83 },
}

local function HidePreview()
    if PV.root then PV.root:Hide() end
    if P.container then P.container:SetAlpha(1) end
end

-- the sample pets into root (pool): the Edit Mode / test preview and the
-- options preview (max: at most this many, OptionsPreview.lua)
local function PlaceSamples(root, pool, max)
    local l = PR:L(KIND)
    local w, h = X.Size(KIND)
    local upc = Counts(l)
    local n = math.min(Capacity(l), (l.raid and not l.party) and 10 or 5, max or 10)
    local _, _, corner = PR.Directions(l.growth, PR.WrapOf(l, "growth", "columnGrowth"))
    local s, cs = PR:SpacingOf(KIND), PR:SpacingOf(KIND, "columnSpacing")
    local dx, dy = X.Step(l.growth, w, h, s)
    local parallel = X.IsVertical(l.growth) == X.IsVertical(l.columnGrowth)
    local cx, cy = X.Step(l.columnGrowth, w, h, cs)
    for i = 1, n do
        local col, row = math.floor((i - 1) / upc), (i - 1) % upc
        local x, y
        if parallel then
            x, y = dx * (i - 1), dy * (i - 1)
        else
            x, y = dx * row + cx * col, dy * row + cy * col
        end
        local pet = PETS[(i - 1) % #PETS + 1]
        local e = X.Fake(i, pet[1], pet[2], pet[3], { powerType = "FOCUS", dead = (i == 7) or nil })
        if i == 7 then e.hp = 0 end
        X.Place(X.PreviewFrame(pool, root, KIND, i), corner, root, corner, x, y, e)
    end
    X.HidePool(pool, n + 1)
    return n
end
PR.previewPlacers = PR.previewPlacers or {}
PR.previewPlacers[KIND] = PlaceSamples

local function LayoutPreview()
    local l = PR:L(KIND)
    local want, dim = X.PreviewMode(KIND, (l.party or l.raid) and true or false)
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
    -- where the container sits (free or attached), without needing it
    local attached = X.PlaceRoot(root, holder, l, fw, fh)
    X.PreviewCaption(root, LABEL, dim, attached)
    PlaceSamples(root, PV.pool)
    root:Show()
    if P.container then P.container:SetAlpha(0) end
end

PR:AddHook("previewLayout", LayoutPreview)
