-------------------------------------------------------------------------------
-- GravityUI - Nameplates: auras + custom tracking
--
-- Blizzard's aura containers through oUF (frame:CreateAurasElement): the
-- client filters, sorts and paints the icons, Lua never reads aura data, so
-- secret auras are a non-issue. Three rows per plate: debuffs, buffs, crowd
-- control. Buttons can only be decorated while they are created, so any aura
-- setting change rebuilds the rows (debounced, out of combat).
-- Nothing is ever anchored TO a container (restricted once it holds groups).
--
-- Custom tracking: each group is a spell ID allow-list handed to the client
-- as a candidate filter (includeSpellIDs) - the client matches the (possibly
-- secret) spell IDs itself. A group either gets its own container at its own
-- spot, or joins a regular row as an extra aura group (flows with it).
-- "Exclusive" groups also put their IDs on the regular rows' exclude lists.
-------------------------------------------------------------------------------
local _, GUI = ...
local NP = GUI:GetModule("Nameplates")
if not NP then return end

local KINDS = { "debuffs", "buffs", "cc" }

local AF = AuraUtil and AuraUtil.AuraFilters
local IMPORTANT = AF and AF.Important or "IMPORTANT"
local DISPELLABLE = AF and AF.Dispellable or "DISPELLABLE"

-- nil arguments are only allowed at the end
local function Filter(...)
    return table.concat({ ... }, "|")
end

-------------------------------------------------------------------------------
-- Tracking groups
-------------------------------------------------------------------------------
NP.TRACK_ANCHORS = {
    { value = "LEFT",   text = "Left of the bar" },
    { value = "RIGHT",  text = "Right of the bar" },
    { value = "TOP",    text = "Above the plate (over the name)" },
    { value = "BARTOP", text = "On top of the bar (under the name)" },
    { value = "CENTER", text = "Center of the bar" },
    { value = "BOTTOM", text = "Below the plate (under the castbar)" },
}
NP.TRACK_PLACEMENT = {
    { value = "own",     text = "Own position" },
    { value = "debuffs", text = "Inside the debuff row" },
    { value = "buffs",   text = "Inside the buff row" },
    { value = "cc",      text = "Inside the crowd control row" },
}

local function SpellSet(list)
    local s = {}
    for _, id in ipairs(list) do s[id] = true end
    return s
end

local function TrackFilter(g)
    return Filter(g.aura == "HELPFUL" and "HELPFUL" or "HARMFUL", "INCLUDE_NAME_PLATE_ONLY", g.onlyMine and "PLAYER" or nil)
end

-- enabled groups with spells (optionally only those of one placement)
local function ActiveTracking(placement)
    local out = {}
    local tr = NP.db.auras.tracking
    for _, g in ipairs(tr and tr.groups or {}) do
        if g.enabled and #g.spells > 0 and (not placement or g.placement == placement) then out[#out + 1] = g end
    end
    return out
end

-- spell IDs the regular rows must leave out: { HARMFUL = set, HELPFUL = set }
local function Exclusions()
    local ex = { HARMFUL = nil, HELPFUL = nil }
    for _, g in ipairs(ActiveTracking()) do
        if g.exclusive then
            local k = g.aura == "HELPFUL" and "HELPFUL" or "HARMFUL"
            ex[k] = ex[k] or {}
            for _, id in ipairs(g.spells) do ex[k][id] = true end
        end
    end
    return ex
end

-------------------------------------------------------------------------------
-- Regular rows
-------------------------------------------------------------------------------
-- groups per row: { filter, options }
local function Groups(kind, cfg, ccRow)
    local max = cfg.max
    if kind == "debuffs" then
        local noCC = ccRow and "!CROWD_CONTROL" or nil
        if cfg.filter == "all" then
            return { { noCC and Filter("HARMFUL", noCC) or "HARMFUL", { maxFrameCount = max } } }
        elseif cfg.filter == "mine" then
            return { { noCC and Filter("HARMFUL", "PLAYER", noCC) or Filter("HARMFUL", "PLAYER"), { maxFrameCount = max } } }
        end
        -- Blizzard's nameplate list: your debuffs flagged for nameplates
        local f = noCC and Filter("HARMFUL", "PLAYER", "INCLUDE_NAME_PLATE_ONLY", noCC) or Filter("HARMFUL", "PLAYER", "INCLUDE_NAME_PLATE_ONLY")
        return { { f, { maxFrameCount = max, candidateFilters = { nameplateShowPersonal = true } } } }
    elseif kind == "buffs" then
        if cfg.filter == "all" then
            return { { "HELPFUL", { maxFrameCount = max } } }
        elseif cfg.filter == "dispellable" then
            return { { Filter("HELPFUL", DISPELLABLE), { maxFrameCount = max } } }
        end
        -- important = dispellable OR flagged important (two groups: tokens AND together)
        return {
            { Filter("HELPFUL", DISPELLABLE), { maxFrameCount = max } },
            { Filter("HELPFUL", IMPORTANT, "!" .. DISPELLABLE), { maxFrameCount = max } },
        }
    end
    return { { Filter("HARMFUL", "CROWD_CONTROL"), { maxFrameCount = max } } }
end

-- flow layout per row anchor / growth
local FLOW = {
    TOP    = { CENTER = { "BOTTOM", "RIGHT", "UP" }, RIGHT = { "BOTTOMLEFT", "RIGHT", "UP" }, LEFT = { "BOTTOMRIGHT", "LEFT", "UP" } },
    BOTTOM = { CENTER = { "TOP", "RIGHT", "DOWN" }, RIGHT = { "TOPLEFT", "RIGHT", "DOWN" }, LEFT = { "TOPRIGHT", "LEFT", "DOWN" } },
    LEFT   = { CENTER = { "TOPRIGHT", "LEFT", "DOWN" }, RIGHT = { "TOPRIGHT", "LEFT", "DOWN" }, LEFT = { "TOPRIGHT", "LEFT", "DOWN" } },
    RIGHT  = { CENTER = { "TOPLEFT", "RIGHT", "DOWN" }, RIGHT = { "TOPLEFT", "RIGHT", "DOWN" }, LEFT = { "TOPLEFT", "RIGHT", "DOWN" } },
}
FLOW.BARTOP, FLOW.CENTER = FLOW.TOP, FLOW.TOP

local function IconSize(size)
    local h = NP.db.auras.cropIcons and math.floor(size * 0.8 + 0.5) or size
    return size, h
end

local function RowCount(kind, cfg)
    local n = cfg.max
    if kind == "buffs" and cfg.filter ~= "all" and cfg.filter ~= "dispellable" then n = n * 2 end
    for _, g in ipairs(ActiveTracking(kind)) do n = n + g.max end
    local inc = cfg.include
    if inc and #inc > 0 then n = n + math.min(#inc, cfg.max) end
    return n
end

local function Width(n, size, spacing)
    return math.max(size, n * (size + spacing) - spacing)
end

-- decorate a fresh button (the only moment the client allows it)
local function StyleButton(element, button, options)
    local db = NP.db.auras
    local track = (type(options) == "table" and options.guiTrack) or element.guiTrack
    local size = element.guiSize
    local _, h = IconSize(size)
    if button.Icon then
        local crop = db.cropIcons and (1 - h / size) * 0.42 or 0
        button.Icon:SetTexCoord(0.08, 0.92, 0.08 + crop, 0.92 - crop)
    end
    GUI:CreateBackdrop(button)
    GUI:SetBackdropColor(button, 0, 0, 0, 1)
    if track and track.border.custom then
        local c = track.border.color
        GUI:SetBorderSize(button, track.border.size or 1)
        GUI:SetBorderColor(button, c[1], c[2], c[3], 1)
    else
        local bc = NP.db.border.color
        GUI:SetBorderColor(button, bc[1], bc[2], bc[3], 1)
    end
    local scfg = track and track.stacks or db.stacks
    local dcfg = track and track.duration or db.duration
    if button.Count then
        NP:ApplyFont(button.Count, scfg)
        local c = scfg.color
        button.Count:SetTextColor(c[1], c[2], c[3])
        NP.PlaceAuraText(button.Count, scfg, "stacks")
    end
    if button.Time then
        NP:ApplyFont(button.Time, dcfg)
        local c = dcfg.color
        button.Time:SetTextColor(c[1], c[2], c[3])
        NP.PlaceAuraText(button.Time, dcfg, "duration")
    end
    if button.Cooldown and button.Cooldown.SetHideCountdownNumbers then
        button.Cooldown:SetHideCountdownNumbers(true)
    end
    -- icons never eat targeting clicks; tooltips stay optional
    if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
end

local function NewContainer(frame, flow, limit)
    local ok, el = pcall(frame.CreateAurasElement, frame, {
        initialAnchor = flow[1],
        growthX = flow[2],
        growthY = flow[3],
        layoutLimit = limit,
    })
    if not ok or not el then return nil end
    return el
end

local function Setup(el, size, spacing, showCount, showDuration)
    local w, h = IconSize(size)
    el.guiSize = size
    el.width, el.height = w, h
    el.elementSpacing = spacing
    el.lineSpacing = spacing
    el.groupSpacing = spacing
    el.showCount = showCount
    el.showDuration = showDuration
    el.durationFormatter = GUI.AuraDurationFormatter(NP.db.auras.duration.format)
    -- 12.2: the client draws an aura count from 1 up (live: from 2)
    if GUI.is122 then el.countFormatter = GUI.AuraCountFormatter122() end
    el.disableMouse = not NP.db.auras.tooltips
    el.tooltipAnchor = "ANCHOR_TOP"
    el.PostCreateButton = StyleButton
end

local function NewRow(frame, kind, cfg, ccRow, ex)
    local flow = (FLOW[cfg.anchor] or FLOW.TOP)[cfg.growth] or FLOW.TOP.CENTER
    local el = NewContainer(frame, flow, Width(RowCount(kind, cfg), cfg.size, cfg.spacing))
    if not el then return nil end
    local db = NP.db.auras
    el.guiCfg = cfg
    el.guiKind = kind
    Setup(el, cfg.size, cfg.spacing, db.stacks.show and kind ~= "cc", db.duration.show)
    if kind == "debuffs" then el.showDebuffBorder = cfg.typeBorder end
    if kind == "buffs" then el.showStealableBorder = cfg.stealable end
    -- tracking groups joined to this row come first
    for _, g in ipairs(ActiveTracking(kind)) do
        pcall(el.AddGroup, el, TrackFilter(g), { maxFrameCount = g.max,
            candidateFilters = { includeSpellIDs = SpellSet(g.spells) }, guiTrack = g })
    end
    -- the row's own "always show" list (split by caster), then its regular
    -- groups minus that list and minus the "never show" list
    local aura = kind == "buffs" and "HELPFUL" or "HARMFUL"
    local skip = {}
    for id in pairs(ex[aura] or {}) do skip[id] = true end
    for _, id in ipairs(cfg.exclude or {}) do skip[id] = true end
    local mine, any = {}, {}
    for _, e in ipairs(cfg.include or {}) do
        if type(e) == "table" and e.id and not skip[e.id] then
            if e.any then any[e.id] = true else mine[e.id] = true end
        end
    end
    for _, pair in ipairs({ { mine, "PLAYER" }, { any, false } }) do
        local set, who = pair[1], pair[2]
        if next(set) then
            pcall(el.AddGroup, el, Filter(aura, "INCLUDE_NAME_PLATE_ONLY", who or nil),
                { maxFrameCount = cfg.max, candidateFilters = { includeSpellIDs = set } })
            for id in pairs(set) do skip[id] = true end
        end
    end
    for _, grp in ipairs(Groups(kind, cfg, ccRow)) do
        local opts = grp[2]
        if next(skip) then
            opts.candidateFilters = opts.candidateFilters or {}
            local copy = {}
            for id in pairs(skip) do copy[id] = true end
            opts.candidateFilters.excludeSpellIDs = copy
        end
        pcall(el.AddGroup, el, grp[1], opts)
    end
    el:Hide()
    return el
end

local function NewTrackRow(frame, g)
    local flow
    if g.anchor == "LEFT" or g.anchor == "RIGHT" then
        flow = FLOW[g.anchor].CENTER
    else
        flow = FLOW.TOP[g.growth] or FLOW.TOP.CENTER
        if g.anchor == "BOTTOM" then flow = FLOW.BOTTOM[g.growth] or FLOW.BOTTOM.CENTER end
    end
    local el = NewContainer(frame, flow, Width(g.max, g.size, g.spacing))
    if not el then return nil end
    el.guiTrack = g
    Setup(el, g.size, g.spacing, g.stacks.show, g.duration.show)
    pcall(el.AddGroup, el, TrackFilter(g), { maxFrameCount = g.max,
        candidateFilters = { includeSpellIDs = SpellSet(g.spells) } })
    el:Hide()
    return el
end

-------------------------------------------------------------------------------
-- Health color by debuff: one invisible 1px button per configured spell; the
-- button carries a tinted copy of the health fill, so it shows exactly while
-- the client says the aura is there (no aura data read in Lua)
-------------------------------------------------------------------------------
local function TintEntries()
    local bd = NP.db.colors.byDebuff
    local out = {}
    if not (bd and bd.enabled) then return out end
    local _, class = UnitClass("player")
    for _, e in ipairs(bd.entries or {}) do
        if type(e) == "table" and type(e.spell) == "number" and e.spell > 0
            and (not e.class or e.class == "" or e.class == class) then
            out[#out + 1] = e
        end
    end
    return out
end
NP.TintEntries = TintEntries

local function TintButton(element, button, options)
    local c = (type(options) == "table" and options.guiTintColor) or { 1, 0, 1 }
    local frame = element.guiFrame
    local health = frame and frame.Health
    if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
    if button.Icon then button.Icon:SetAlpha(0) end
    if button.Count then button.Count:SetAlpha(0) end
    if button.Time then button.Time:SetAlpha(0) end
    if button.Cooldown then button.Cooldown:SetAlpha(0) end
    if not health then return end
    local tint = button:CreateTexture(nil, "ARTWORK", nil, 7)
    tint:SetTexture(NP:FD(frame).healthTex or NP:Statusbar())
    tint:SetVertexColor(c[1] or 1, c[2] or 1, c[3] or 1, 1)
    local fill = health:GetStatusBarTexture()
    tint:SetPoint("TOPLEFT", fill, "TOPLEFT")
    tint:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
end

local function NewTint(frame)
    local list = TintEntries()
    if #list == 0 then return nil end
    local el = NewContainer(frame, FLOW.TOP.CENTER, #list + 1)
    if not el then return nil end
    el.guiTint = true
    el.guiFrame = frame
    el.guiSize = 1
    el.width, el.height = 1, 1
    el.elementSpacing, el.lineSpacing, el.groupSpacing = 0, 0, 0
    el.showCount, el.showDuration = false, false
    el.disableMouse = true
    el.PostCreateButton = TintButton
    local onlyMine = NP.db.colors.byDebuff.onlyMine
    for _, e in ipairs(list) do
        pcall(el.AddGroup, el, Filter("HARMFUL", "INCLUDE_NAME_PLATE_ONLY", onlyMine and "PLAYER" or nil),
            { maxFrameCount = 1, candidateFilters = { includeSpellIDs = { [e.spell] = true } }, guiTintColor = e.color })
    end
    el:Hide()
    return el
end

function NP:CreateAuras(frame)
    local d = self:FD(frame)
    local a = self.db.auras
    d.auras = {}
    local ccRow = a.cc.enabled
    local ex = Exclusions()
    for _, kind in ipairs(KINDS) do
        if a[kind].enabled then d.auras[kind] = NewRow(frame, kind, a[kind], ccRow, ex) end
    end
    for _, g in ipairs(ActiveTracking("own")) do
        d.auras["track" .. g.id] = NewTrackRow(frame, g)
    end
    d.auras.tint = NewTint(frame)
end

-------------------------------------------------------------------------------
-- Layout / visibility
-------------------------------------------------------------------------------
-- every container placement is remembered (the test mode puts its sample
-- icons at the same spot; nothing may be anchored TO a container)
local placeArgs = setmetatable({}, { __mode = "k" })
local function PlaceEl(el, ...)
    placeArgs[el] = { ... }
    NP.Place(el, ...)
    if NP.OnAuraPlaced then NP.OnAuraPlaced(el) end
end
function NP.AuraPlacement(el) return placeArgs[el] end

local function PlaceTrack(el, g, health, above, castH)
    local _, h = IconSize(g.size)
    local rw = Width(g.max, g.size, g.spacing)
    local edge = (g.growth == "RIGHT" and "LEFT") or (g.growth == "LEFT" and "RIGHT") or ""
    local a = g.anchor
    if a == "LEFT" then
        PlaceEl(el, "RIGHT", health, "LEFT", g.x - 2, g.y, rw, h)
    elseif a == "RIGHT" then
        PlaceEl(el, "LEFT", health, "RIGHT", g.x + 2, g.y, rw, h)
    elseif a == "BOTTOM" then
        PlaceEl(el, "TOP" .. edge, health, "BOTTOM" .. edge, g.x, g.y - castH - 2, rw, h)
    elseif a == "CENTER" then
        PlaceEl(el, "CENTER", health, "CENTER", g.x, g.y, rw, h)
    elseif a == "BARTOP" then
        PlaceEl(el, "BOTTOM" .. edge, health, "TOP" .. edge, g.x, g.y + 2, rw, h)
    else
        PlaceEl(el, "BOTTOM" .. edge, health, "TOP" .. edge, g.x, g.y + 2 + above, rw, h)
    end
end

function NP:LayoutAuras(frame, d, tdb)
    if not d.auras then return end
    local db = self.db
    local health = frame.Health
    local nc = tdb.name
    local above = (nc.show and NP.IsAbove(nc.position) and not tdb.nameOnly) and (nc.size + 2 + math.max(0, nc.y or 0)) or 0
    local castH = (tdb.castbar and tdb.show) and (db.castbar.gap + db.castbar.height) or 0
    for kind, el in pairs(d.auras) do
        if el.guiTint then
            PlaceEl(el, "CENTER", health, "CENTER", 0, 0, 1, 1)
            pcall(el.SetFrameLevel, el, health:GetFrameLevel() + 1)
        elseif el.guiTrack then
            PlaceTrack(el, el.guiTrack, health, above, castH)
        else
            local cfg = db.auras[kind]
            local _, h = IconSize(cfg.size)
            local rw = Width(RowCount(kind, cfg), cfg.size, cfg.spacing)
            -- rows above / below: centered, or pinned to the bar edge they grow away from
            local edge = (cfg.growth == "RIGHT" and "LEFT") or (cfg.growth == "LEFT" and "RIGHT") or ""
            if cfg.anchor == "BOTTOM" then
                PlaceEl(el, "TOP" .. edge, health, "BOTTOM" .. edge, cfg.x, cfg.y - castH - 2, rw, h)
            elseif cfg.anchor == "LEFT" then
                PlaceEl(el, "RIGHT", health, "LEFT", cfg.x, cfg.y, rw, h)
            elseif cfg.anchor == "RIGHT" then
                PlaceEl(el, "LEFT", health, "RIGHT", cfg.x, cfg.y, rw, h)
            else
                PlaceEl(el, "BOTTOM" .. edge, health, "TOP" .. edge, cfg.x, cfg.y + above, rw, h)
            end
        end
    end
    self:UpdateAuraVisibility(frame, d)
end

-- Containers that can't be seen are switched off completely: no aura
-- processing for e.g. dozens of friendly name-only plates in a city. While
-- off, oUF's per-plate update (SetUnit / ForceUpdate / Enable on resume) hits
-- instance no-ops; the real methods come back when the container is needed.
local function noop() end
local function SetSuspended(el, off, unit)
    if (el.guiOff and true or false) == off then return end   -- unit changes stay with oUF
    if off then
        el.guiReal = el.guiReal or { SetEnabled = el.SetEnabled, SetUnit = el.SetUnit, ForceUpdate = el.ForceUpdate }
        pcall(el.guiReal.SetEnabled, el, false)
        el.SetEnabled, el.SetUnit, el.ForceUpdate = noop, noop, noop
        el.guiOff = true
    else
        local real = el.guiReal
        -- restore exactly what was there: oUF mixes some of these methods
        -- into the instance (Mixin), so clearing the field would leave nil
        if real then
            el.SetEnabled, el.SetUnit, el.ForceUpdate = real.SetEnabled, real.SetUnit, real.ForceUpdate
        else
            el.SetEnabled, el.SetUnit, el.ForceUpdate = nil, nil, nil
        end
        el.guiOff = nil
        pcall(el.SetEnabled, el, true)
        if unit and el:GetUnit() ~= unit then pcall(el.SetUnit, el, unit) end
    end
end

function NP:UpdateAuraVisibility(frame, d)
    if not d.auras then return end
    local tdb = self:TypeDB(d.ptype)
    local base = tdb.show and not tdb.nameOnly and d.unit ~= nil
    for kind, el in pairs(d.auras) do
        local on
        if el.guiTint then
            on = base and (d.ptype == "enemyNPC" or d.ptype == "enemyPlayer") and frame.Health:IsShown()
        elseif el.guiTrack then
            on = base and el.guiTrack.types[d.ptype]
        else
            on = base and tdb.auras[kind]
        end
        on = on and true or false
        el:SetShown(on)
        if d.unit then SetSuspended(el, not on, d.unit) end
    end
end

-------------------------------------------------------------------------------
-- Rebuild after settings changes
-------------------------------------------------------------------------------
local function KillRow(el)
    if not el then return end
    pcall(el.SetEnabled, el, false)
    el:Hide()
    el:ClearAllPoints()
    local noop = function() end
    el.SetUnit, el.ForceUpdate, el.SetEnabled, el.PostUpdate = noop, noop, noop, nil
    el.GetUnit = function() return nil end
end

function NP:RebuildAuras()
    for frame in pairs(self.plates) do
        local d = self:FD(frame)
        if d.auras then
            for _, el in pairs(d.auras) do KillRow(el) end
            self:CreateAuras(frame)
            if d.ptype then
                local tdb = self:TypeDB(d.ptype)
                self:LayoutAuras(frame, d, tdb)
            end
            for _, el in pairs(d.auras) do
                pcall(el.SetEnabled, el, true)
                if d.unit then pcall(el.SetUnit, el, d.unit) end
            end
        elseif d.ptype and d.unit then
            -- never built (e.g. name-only so far): only when the new settings need it
            local tdb = self:TypeDB(d.ptype)
            if tdb.show and not tdb.nameOnly and self:NeedsAuras(d, tdb) then self:QueueBuild(frame) end
        end
    end
end

-- does this plate type show any aura container at all?
function NP:NeedsAuras(d, tdb)
    local a = self.db.auras
    for _, kind in ipairs(KINDS) do
        if a[kind].enabled and tdb.auras and tdb.auras[kind] then return true end
    end
    for _, g in ipairs(ActiveTracking("own")) do
        if g.types and g.types[d.ptype] then return true end
    end
    if (d.ptype == "enemyNPC" or d.ptype == "enemyPlayer") and #TintEntries() > 0 then return true end
    return false
end

-- first aura build of a plate (shared build driver, Nameplates.lua)
function NP:BuildAurasNow(frame)
    local d = self:FD(frame)
    if d.auras or not d.ptype then return end
    self:CreateAuras(frame)
    if frame.EnableElement and frame.IsElementEnabled and not frame:IsElementEnabled("Auras") then
        frame:EnableElement("Auras")
    end
    self:LayoutAuras(frame, d, self:TypeDB(d.ptype))
    if d.unit then
        for _, el in pairs(d.auras) do
            if not el.guiOff and el:GetUnit() ~= d.unit then pcall(el.SetUnit, el, d.unit) end
        end
    end
end

local rebuildTimer
function NP:QueueAuraRebuild()
    if not self.spawned then return end
    if rebuildTimer then rebuildTimer:Cancel() end
    rebuildTimer = C_Timer.NewTimer(0.4, function()
        rebuildTimer = nil
        GUI:RunOOC(function() NP:RebuildAuras() end, "np-auras")
    end)
end

-- layout helpers for the test mode (TestMode.lua draws sample icons where
-- the client would put real ones)
NP.AuraLayout = { FLOW = FLOW, IconSize = IconSize }
