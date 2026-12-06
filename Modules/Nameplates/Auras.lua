-------------------------------------------------------------------------------
-- GravityUI v2 - Nameplates: auras
--
-- Blizzard's aura containers through oUF (frame:CreateAurasElement): the
-- client filters, sorts and paints the icons, Lua never reads aura data, so
-- secret auras are a non-issue. Three rows per plate: debuffs, buffs, crowd
-- control. Buttons can only be decorated while they are created, so any aura
-- setting change rebuilds the rows (debounced, out of combat).
-- Nothing is ever anchored TO a container (restricted once it holds groups).
-------------------------------------------------------------------------------
local _, GUI = ...
local NP = GUI:GetModule("Nameplates")
if not NP then return end

local KINDS = { "debuffs", "buffs", "cc" }
NP.AURA_KINDS = KINDS

local AF = AuraUtil and AuraUtil.AuraFilters
local IMPORTANT = AF and AF.Important or "IMPORTANT"
local DISPELLABLE = AF and AF.Dispellable or "DISPELLABLE"

local function Filter(...)
    return table.concat({ ... }, "|")
end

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

local function IconSize(cfg)
    local w = cfg.size
    local h = NP.db.auras.cropIcons and math.floor(w * 0.8 + 0.5) or w
    return w, h
end

local function RowWidth(kind, cfg)
    local n = cfg.max
    if kind == "buffs" and cfg.filter ~= "all" and cfg.filter ~= "dispellable" then n = n * 2 end
    return math.max(cfg.size, n * (cfg.size + cfg.spacing) - cfg.spacing)
end

-- decorate a fresh button (the only moment the client allows it)
local function StyleButton(element, button)
    local db = NP.db.auras
    local cfg = element.guiCfg
    local _, h = IconSize(cfg)
    if button.Icon then
        local crop = db.cropIcons and (1 - h / cfg.size) * 0.42 or 0
        button.Icon:SetTexCoord(0.08, 0.92, 0.08 + crop, 0.92 - crop)
    end
    GUI:CreateBackdrop(button)
    GUI:SetBackdropColor(button, 0, 0, 0, 1)
    local bc = NP.db.border.color
    GUI:SetBorderColor(button, bc[1], bc[2], bc[3], 1)
    if button.Count then
        NP:ApplyFont(button.Count, db.stacks)
        local c = db.stacks.color
        button.Count:SetTextColor(c[1], c[2], c[3])
        button.Count:ClearAllPoints()
        button.Count:SetPoint("BOTTOMRIGHT", 1, 0)
    end
    if button.Time then
        NP:ApplyFont(button.Time, db.duration)
        local c = db.duration.color
        button.Time:SetTextColor(c[1], c[2], c[3])
        button.Time:ClearAllPoints()
        button.Time:SetPoint("CENTER", 0, 0)
    end
    if button.Cooldown and button.Cooldown.SetHideCountdownNumbers then
        button.Cooldown:SetHideCountdownNumbers(true)
    end
    -- icons never eat targeting clicks; tooltips stay optional
    if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
end

local function NewRow(frame, kind, cfg, ccRow)
    local flow = (FLOW[cfg.anchor] or FLOW.TOP)[cfg.growth] or FLOW.TOP.CENTER
    local ok, el = pcall(frame.CreateAurasElement, frame, {
        initialAnchor = flow[1],
        growthX = flow[2],
        growthY = flow[3],
        layoutLimit = RowWidth(kind, cfg),
    })
    if not ok or not el then return nil end
    local db = NP.db.auras
    local w, h = IconSize(cfg)
    el.guiCfg = cfg
    el.guiKind = kind
    el.width, el.height = w, h
    el.elementSpacing = cfg.spacing
    el.lineSpacing = cfg.spacing
    el.groupSpacing = cfg.spacing
    el.showCount = db.stacks.show and kind ~= "cc"
    el.showDuration = db.duration.show
    el.disableMouse = not db.tooltips
    el.tooltipAnchor = "ANCHOR_TOP"
    if kind == "debuffs" then el.showDebuffBorder = cfg.typeBorder end
    if kind == "buffs" then el.showStealableBorder = cfg.stealable end
    el.PostCreateButton = StyleButton
    for _, g in ipairs(Groups(kind, cfg, ccRow)) do
        pcall(el.AddGroup, el, g[1], g[2])
    end
    el:Hide()
    return el
end

function NP:CreateAuras(frame)
    local d = self:FD(frame)
    local a = self.db.auras
    d.auras = {}
    local ccRow = a.cc.enabled
    for _, kind in ipairs(KINDS) do
        if a[kind].enabled then d.auras[kind] = NewRow(frame, kind, a[kind], ccRow) end
    end
end

-------------------------------------------------------------------------------
-- Layout / visibility
-------------------------------------------------------------------------------
function NP:LayoutAuras(frame, d, tdb)
    if not d.auras then return end
    local db = self.db
    local health = frame.Health
    local nc = tdb.name
    local above = (nc.show and NP.IsAbove(nc.position) and not tdb.nameOnly) and (nc.size + 2 + math.max(0, nc.y or 0)) or 0
    local castH = (tdb.castbar and tdb.show) and (db.castbar.gap + db.castbar.height) or 0
    for kind, el in pairs(d.auras) do
        local cfg = db.auras[kind]
        local _, h = IconSize(cfg)
        local rw = RowWidth(kind, cfg)
        -- rows above / below: centered, or pinned to the bar edge they grow away from
        local edge = (cfg.growth == "RIGHT" and "LEFT") or (cfg.growth == "LEFT" and "RIGHT") or ""
        if cfg.anchor == "BOTTOM" then
            NP.Place(el, "TOP" .. edge, health, "BOTTOM" .. edge, cfg.x, cfg.y - castH - 2, rw, h)
        elseif cfg.anchor == "LEFT" then
            NP.Place(el, "RIGHT", health, "LEFT", cfg.x, cfg.y, rw, h)
        elseif cfg.anchor == "RIGHT" then
            NP.Place(el, "LEFT", health, "RIGHT", cfg.x, cfg.y, rw, h)
        else
            NP.Place(el, "BOTTOM" .. edge, health, "TOP" .. edge, cfg.x, cfg.y + above, rw, h)
        end
    end
    self:UpdateAuraVisibility(frame, d)
end

function NP:UpdateAuraVisibility(frame, d)
    if not d.auras then return end
    local tdb = self:TypeDB(d.ptype)
    for kind, el in pairs(d.auras) do
        local on = tdb.show and not tdb.nameOnly and tdb.auras[kind] and d.unit ~= nil
        el:SetShown(on and true or false)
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
        end
        self:CreateAuras(frame)
        if d.ptype then
            local tdb = self:TypeDB(d.ptype)
            self:LayoutAuras(frame, d, tdb)
        end
        if d.auras then
            for _, el in pairs(d.auras) do
                pcall(el.SetEnabled, el, true)
                if d.unit then pcall(el.SetUnit, el, d.unit) end
            end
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
