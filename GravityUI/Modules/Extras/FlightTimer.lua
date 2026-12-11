-------------------------------------------------------------------------------
-- GravityUI - Extras: Flight Timer
-- Remaining time of a flight master (taxi) flight, as a small bar (Edit Mode
-- element "Flight Timer"): "Destination – 1:23".
--   * the route (start node -> destination node) is taken when a destination
--     is picked (hooksecurefunc TakeTaxiNode; the start is the map's CURRENT
--     node), the flight starts with PLAYER_CONTROL_LOST (or as soon as the
--     player is on the taxi) and ends with PLAYER_CONTROL_GAINED / leaving
--     the taxi
--   * first flight of a route: an estimate from the route's geometry (every
--     hop of GetNumRoutes, node positions of the taxi map -> world yards via
--     C_Map.GetWorldPosFromMapPos) / the flight pace + takeoff / landing
--     time, shown as "~1:23"; during the flight it is corrected from the
--     player's position on the route (once a second, estimate only)
--   * every route's duration is learned account-wide (global.flighttimer):
--     a learned route counts down exactly; the pace (straight-line yards per
--     second, per client) is calibrated by every complete flight, so later
--     estimates of unknown routes get better. No geometry -> elapsed time
--     and "(learning)"
--   * a flight that was cut short (early landing request, never really on
--     the taxi, reload mid-air) teaches nothing
-- Route keys are built from the node names (realm independent, the same for
-- every character of the account on one game language).
-- Costs nothing on the ground: the ticker only runs during a flight; the
-- hooks only store the picked route. Works on every client that has the
-- taxi API (existence checks, no Retail-only calls).
-- Midnight 12.x: UnitOnTaxi / node data only count when plain (issecretvalue).
-------------------------------------------------------------------------------
local _, GUI = ...
local EX = GUI:GetModule("Extras")
if not EX then return end

local T = GUI.Theme
local issecretvalue = issecretvalue or function() return false end
local pcall, type, floor, max, min, abs, sqrt = pcall, type, math.floor, math.max, math.min, math.abs, math.sqrt
local GetTime = GetTime

local TICK_KEY = "extras:flighttimer"
local TICK_INTERVAL = 0.1
local PENDING_WINDOW = 5        -- seconds a picked destination waits for the takeoff
local MISSED_LANDING = 3        -- seconds in before "not on the taxi" ends the flight
local MIN_LEARN = 5             -- shorter flights are not learned
-- Estimate: the game gives no flight duration, only the nodes of a route. The
-- taxi flies curved paths at about 30 yards per second (Classic-era measure);
-- measured along the straight hops between the nodes that is about 27 yd/s
-- (paths ~10-15 % longer). Takeoff spiral + landing add a few seconds. Both
-- are starting values: every complete flight calibrates the pace.
local DEFAULT_PACE = 27         -- straight-line yards per second
local OVERHEAD = 4              -- seconds for takeoff + landing
local LIVE_INTERVAL = 1         -- seconds between live corrections
local LIVE_AFTER = 6            -- no correction during the takeoff
local LIVE_MAX_OFF = 1500       -- yards off the route -> position not trusted
local SAMPLE = { name = "Stormwind", left = 83, total = 140 }

GUI:RegisterGlobalDefaults("flighttimer", { routes = {}, pace = {} })

local FT = EX:RegisterExtra({
    key = "flightTimer",
    label = "Flight Timer",
    order = 30,
    keywords = "flight timer taxi flight master flightmaster flight path gryphon wyvern travel time remaining eta",
    defaults = {
        enabled = true,
        width = 240,
        height = 26,
        style = "line",             -- line: dark box + thin bar at the bottom | full: the box is the bar
        barHeight = 4,              -- thin bar (style "line")
        size = 12,                  -- text size
        font = "",                  -- "" = theme font
        outline = "global",         -- "global" = outlined
        useAccent = true,
        color = { 0.2, 0.6, 1, 1 },
        showBar = true,             -- false = text only
        showDestination = true,
        showTime = true,
        approx = true,              -- "~" in front of estimated times
        liveCorrection = true,      -- correct estimates from the position on the route
        showIcon = true,            -- gryphon / wyvern icon left of the bar
        layout = "split",           -- split: destination left, time right | center: "Destination - 1:23"
    },
    mover = { key = "EX_FlightTimer", label = "Flight Timer", w = 240, h = 26,
              default = { "TOP", "TOP", 0, -140 } },
    ownOptionalMover = true,   -- Edit Mode list entry registered below
})

FT.flight = nil      -- { name, key, start, eta, learned, geo, mult, hop, early, seenTaxi, resumed }
FT.pending = nil     -- { name, key, geo, clicked }

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
    return nil
end

local function Plain(v)
    if v == nil or issecretvalue(v) then return nil end
    return v
end

-- true / false, nil = unknown (secret or no answer: the control events decide)
local function TaxiState()
    local v = Call(rawget(_G, "UnitOnTaxi"), "player")
    if v == nil or issecretvalue(v) then return nil end
    return v and true or false
end

local function OnTaxi()
    return TaxiState() == true
end

local function NodeName(slot)
    local n = Plain(Call(rawget(_G, "TaxiNodeName"), slot))
    if type(n) ~= "string" or n == "" then return nil end
    return n
end

-- "Stormwind, Elwynn" -> "Stormwind"
local function ShortName(name)
    if type(name) ~= "string" then return "" end
    return ((name:match("^([^,]+)") or name):gsub("%s+$", ""))
end

local function KeyPart(name)
    return (name:lower():gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

local function CurrentNode()
    local num = Plain(Call(rawget(_G, "NumTaxiNodes")))
    if type(num) == "number" then
        for i = 1, num do
            if Plain(Call(rawget(_G, "TaxiNodeGetType"), i)) == "CURRENT" then
                local n = NodeName(i)
                if n then return n end
            end
        end
    end
    -- Retail flight map: the node list knows the current node too
    local TM = rawget(_G, "C_TaxiMap")
    local mapID = Plain(Call(rawget(_G, "GetTaxiMapID")))
    local nodes = TM and type(mapID) == "number" and Call(TM.GetAllTaxiNodes, mapID)
    local cur = Enum and Enum.FlightPathState and Enum.FlightPathState.Current
    if type(nodes) == "table" and cur ~= nil then
        for _, n in ipairs(nodes) do
            if type(n) == "table" and Plain(n.state) == cur then
                local name = Plain(n.name)
                if type(name) == "string" and name ~= "" then return name end
            end
        end
    end
    return nil
end

local function FormatTime(s)
    s = max(0, floor(s + 0.5))
    if s >= 3600 then
        return ("%d:%02d:%02d"):format(floor(s / 3600), floor(s / 60) % 60, s % 60)
    end
    return ("%d:%02d"):format(floor(s / 60), s % 60)
end
FT.FormatTime = FormatTime

-------------------------------------------------------------------------------
-- Learned durations (account-wide): routes[key] = { avg, last, n }
-------------------------------------------------------------------------------
local function Store()
    local g = GUI.db.global
    g.flighttimer = type(g.flighttimer) == "table" and g.flighttimer or {}
    if type(g.flighttimer.routes) ~= "table" then g.flighttimer.routes = {} end
    if type(g.flighttimer.pace) ~= "table" then g.flighttimer.pace = {} end
    return g.flighttimer
end

local function Routes()
    return Store().routes
end

-- learned seconds of a route for this character (stored without speed perks)
function FT:Learned(key, mult)
    local r = key and Routes()[key]
    local avg = type(r) == "table" and tonumber(r.avg)
    if avg and avg > 0 then return avg / (mult or 1) end
    return nil
end

-- close to the known time: move halfway (landing jitter); far off: the
-- route changed, take the new time
function FT:Learn(key, secs)
    if not key or secs < MIN_LEARN then return end
    local routes = Routes()
    local r = type(routes[key]) == "table" and routes[key] or nil
    local avg = r and tonumber(r.avg)
    if avg and avg > 0 and abs(secs - avg) <= avg * 0.1 then
        avg = avg + (secs - avg) * 0.5
    else
        avg = secs
    end
    routes[key] = { avg = floor(avg * 10 + 0.5) / 10, last = floor(secs * 10 + 0.5) / 10, n = ((r and tonumber(r.n)) or 0) + 1 }
end

function FT:LearnedCount()
    local n = 0
    for _ in pairs(Routes()) do n = n + 1 end
    return n
end

function FT:ResetLearned()
    local s = Store()
    wipe(s.routes)
    wipe(s.pace)
    GUI:Print("Flight Timer: learned flight times reset.")
end

-- straight-line pace of this client (calibrated)
function FT:Pace()
    local v = tonumber(Store().pace[GUI.game or "retail"])
    if v and v > 5 and v < 150 then return v end
    return DEFAULT_PACE
end

-- a complete flight with a known geometry: move the pace a quarter of the
-- way toward what it measured (far-off values = bad data, ignored)
function FT:Calibrate(yards, secs, mult)
    local air = secs - OVERHEAD
    if not yards or yards <= 0 or air < MIN_LEARN then return end
    local measured = yards / air / (mult or 1)
    local pace = self:Pace()
    if measured < pace * 0.6 or measured > pace * 1.6 then return end
    Store().pace[GUI.game or "retail"] = floor((pace + (measured - pace) * 0.25) * 100 + 0.5) / 100
end

-------------------------------------------------------------------------------
-- Speed perks: WoW Forever's Legacy perk "Frequent Flier" (tree 1188, node
-- 110300) makes taxis 20 % faster for that character. Missing API / no
-- answer = no perk.
-------------------------------------------------------------------------------
local function SpeedMult()
    if not GUI.isForever then return 1 end
    local CT = rawget(_G, "C_Traits")
    if not CT then return 1 end
    local config = Plain(Call(CT.GetConfigIDByTreeID, 1188))
    local node = config and Call(CT.GetNodeInfo, config, 110300)
    local rank = type(node) == "table" and Plain(node.activeRank)
    return (type(rank) == "number" and rank > 0) and 1.2 or 1
end

-------------------------------------------------------------------------------
-- Route geometry (while the taxi map is open):
--   { mapID, yards, points = { { x, y, wx, wy, cum }, ... } }
-- x / y = position on the taxi map (top-left origin), wx / wy = world yards,
-- cum = straight-line yards from the start. nil when anything is missing.
-------------------------------------------------------------------------------
local function World(mapID, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local _, w = Call(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    if type(w) ~= "table" then return nil end
    local wx, wy = Plain(w.x), Plain(w.y)
    if type(wx) == "number" and type(wy) == "number" then return wx, wy end
    return nil
end

-- slot -> { x, y } from the taxi map's node list (Retail flight map)
local function SlotPositions(mapID)
    local out = {}
    local TM = rawget(_G, "C_TaxiMap")
    local nodes = TM and Call(TM.GetAllTaxiNodes, mapID)
    if type(nodes) ~= "table" then return out end
    for _, n in ipairs(nodes) do
        local s, p = type(n) == "table" and Plain(n.slotIndex), type(n) == "table" and n.position
        if s and type(p) == "table" then
            local x, y = Plain(p.x), Plain(p.y)
            if type(x) == "number" and type(y) == "number" then out[s] = { x, y } end
        end
    end
    return out
end

local function SlotPos(pos, slot)
    local p = slot and pos[slot]
    if p then return p[1], p[2] end
    -- classic taxi frame: bottom-left origin
    local x, y = Call(rawget(_G, "TaxiNodePosition"), slot)
    x, y = Plain(x), Plain(y)
    if type(x) == "number" and type(y) == "number" then return x, 1 - y end
    return nil
end

-- start / end of one hop (x, y top-left origin)
local function HopEnds(pos, slot, hop)
    local nodeSlot = rawget(_G, "TaxiGetNodeSlot")
    if nodeSlot then
        local a, b = Plain(Call(nodeSlot, slot, hop, true)), Plain(Call(nodeSlot, slot, hop, false))
        local sx, sy = SlotPos(pos, a)
        local dx, dy = SlotPos(pos, b)
        if sx and dx then return sx, sy, dx, dy end
    end
    -- per-hop coordinates of the classic taxi frame (bottom-left origin)
    local sx = Plain(Call(rawget(_G, "TaxiGetSrcX"), slot, hop))
    local sy = Plain(Call(rawget(_G, "TaxiGetSrcY"), slot, hop))
    local dx = Plain(Call(rawget(_G, "TaxiGetDestX"), slot, hop))
    local dy = Plain(Call(rawget(_G, "TaxiGetDestY"), slot, hop))
    if type(sx) == "number" and type(sy) == "number" and type(dx) == "number" and type(dy) == "number" then
        return sx, 1 - sy, dx, 1 - dy
    end
    return nil
end

function FT:RouteGeometry(slot)
    local hops = Plain(Call(rawget(_G, "GetNumRoutes"), slot))
    if type(hops) ~= "number" or hops < 1 or hops > 50 then return nil end
    local mapID = Plain(Call(rawget(_G, "GetTaxiMapID")))
    if type(mapID) ~= "number" then return nil end
    local pos = SlotPositions(mapID)
    local pts = {}
    local function Add(x, y)
        local wx, wy = World(mapID, x, y)
        if not wx then return false end
        pts[#pts + 1] = { x = x, y = y, wx = wx, wy = wy }
        return true
    end
    for hop = 1, hops do
        local sx, sy, dx, dy = HopEnds(pos, slot, hop)
        if not sx then return nil end
        if hop == 1 and not Add(sx, sy) then return nil end
        if not Add(dx, dy) then return nil end
    end
    local yards = 0
    pts[1].cum = 0
    for i = 2, #pts do
        local a, b = pts[i - 1], pts[i]
        yards = yards + sqrt((b.wx - a.wx) ^ 2 + (b.wy - a.wy) ^ 2)
        b.cum = yards
    end
    if yards < 50 then return nil end
    return { mapID = mapID, yards = yards, points = pts }
end

function FT:Estimate(geo, mult)
    if not geo then return nil end
    return geo.yards / (self:Pace() * (mult or 1)) + OVERHEAD
end

-- straight-line yards still to fly, from the player's position on the taxi
-- map (nil when the position is unknown / far off the route). The hop index
-- only moves forward, so crossing paths cannot jump back.
function FT:RemainingYards(fl)
    local geo = fl.geo
    local GP = C_Map and C_Map.GetPlayerMapPosition
    local v = geo and GP and Call(GP, geo.mapID, "player")
    if type(v) ~= "table" then return nil end
    local x, y = Plain(v.x), Plain(v.y)
    if type(x) ~= "number" or type(y) ~= "number" then return nil end
    local px, py = World(geo.mapID, x, y)
    if not px then return nil end
    local pts = geo.points
    local best, bestDist, bestT
    for i = fl.hop or 1, min((fl.hop or 1) + 1, #pts - 1) do
        local a, b = pts[i], pts[i + 1]
        local ex, ey = b.wx - a.wx, b.wy - a.wy
        local len2 = ex * ex + ey * ey
        local t = len2 > 0 and ((px - a.wx) * ex + (py - a.wy) * ey) / len2 or 1
        t = min(1, max(0, t))
        local d = sqrt((a.wx + ex * t - px) ^ 2 + (a.wy + ey * t - py) ^ 2)
        if not bestDist or d < bestDist then best, bestDist, bestT = i, d, t end
    end
    if not best or bestDist > LIVE_MAX_OFF then return nil end
    if best > (fl.hop or 1) then fl.hop = best end
    local a, b = pts[best], pts[best + 1]
    return (b.cum - a.cum) * (1 - bestT) + (geo.yards - b.cum)
end

-------------------------------------------------------------------------------
-- Frames (children of the Edit Mode holder)
-------------------------------------------------------------------------------
function FT:Build()
    if self.frame then return end
    local holder = self:Holder()
    local f = CreateFrame("Frame", nil, holder)
    f:SetPoint("CENTER", holder, "CENTER")
    f:SetFrameStrata("MEDIUM")
    f:EnableMouse(false)
    f:Hide()
    self.frame = f

    -- icon box (left) + bar box, like a timer bar
    local iconBox = CreateFrame("Frame", nil, f)
    GUI:CreateBackdrop(iconBox)
    local icon = iconBox:CreateTexture(nil, "ARTWORK")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    self.iconBox, self.icon = iconBox, icon

    local barBox = CreateFrame("Frame", nil, f)
    GUI:CreateBackdrop(barBox)
    self.barBox = barBox

    local fill = CreateFrame("StatusBar", nil, barBox)
    fill:SetMinMaxValues(0, 1)
    fill:SetValue(0)
    self.fill = fill
    local spark = fill:CreateTexture(nil, "OVERLAY")
    spark:SetColorTexture(1, 1, 1, 0.7)
    self.spark = spark

    local over = CreateFrame("Frame", nil, barBox)
    over:SetAllPoints(barBox)
    over:SetFrameLevel(fill:GetFrameLevel() + 2)
    local function FS(justify)
        local fs = over:CreateFontString(nil, "OVERLAY")
        T:ApplyFont(fs, 12, "OUTLINE")   -- a font before any SetText
        fs:SetJustifyH(justify)
        fs:SetWordWrap(false)
        return fs
    end
    self.text = FS("CENTER")     -- layout "center"
    self.nameText = FS("LEFT")   -- layout "split"
    self.timeText = FS("RIGHT")
end

function FT:FillColor()
    local db = self:DB()
    local c = db.color or { 0.2, 0.6, 1, 1 }
    if db.useAccent then
        local r, g, b = T:Accent()
        return r, g, b, c[4] or 1
    end
    return c[1] or 0.2, c[2] or 0.6, c[3] or 1, c[4] or 1
end

local ICON_ALLIANCE = "Interface\\Icons\\Ability_Mount_Gryphon_01"
local ICON_HORDE = "Interface\\Icons\\Ability_Mount_Wyvern_01"

function FT:Layout()
    local db = self:DB()
    local w, h = db.width or 240, db.height or 18
    local f = self.frame
    f:SetSize(w, h)
    self:SetHolderSize(w, h)

    local bar = db.showBar ~= false
    local px = GUI:Pixel(f)
    local gap = px
    local showIcon = db.showIcon ~= false
    local box = self.barBox
    local bgR, bgG, bgB = T:Color("bg")
    local function Boxed(fr, on)
        if on then
            GUI:SetBackdropColor(fr, bgR, bgG, bgB, 0.85)
            GUI:SetBorderSize(fr, 1)
            GUI:SetBorderColor(fr, T:Color("border"))
        else
            GUI:SetBackdropColor(fr, 0, 0, 0, 0)
            GUI:SetBorderSize(fr, 0)
        end
    end
    -- icon: square on the left, the bar takes the rest
    self.iconBox:ClearAllPoints()
    self.iconBox:SetShown(showIcon)
    box:ClearAllPoints()
    if showIcon then
        self.iconBox:SetPoint("TOPLEFT", f, "TOPLEFT")
        self.iconBox:SetSize(h, h)
        self.icon:ClearAllPoints()
        self.icon:SetPoint("TOPLEFT", self.iconBox, "TOPLEFT", px, -px)
        self.icon:SetPoint("BOTTOMRIGHT", self.iconBox, "BOTTOMRIGHT", -px, px)
        local faction = Plain(Call(rawget(_G, "UnitFactionGroup"), "player"))
        self.icon:SetTexture(faction == "Horde" and ICON_HORDE or ICON_ALLIANCE)
        Boxed(self.iconBox, true)
        box:SetPoint("TOPLEFT", self.iconBox, "TOPRIGHT", gap, 0)
    else
        box:SetPoint("TOPLEFT", f, "TOPLEFT")
    end
    box:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT")
    -- style "line" (default, like boss timer bars): dark box with the texts,
    -- a thin bar along its bottom edge. "full": the whole box is the bar.
    local line = db.style ~= "full"
    local lineH = max(2, db.barHeight or 4)
    Boxed(box, true)
    if not line and bar then
        local fr, fg, fb = self:FillColor()
        GUI:SetBackdropColor(box, fr * 0.18, fg * 0.18, fb * 0.18, 0.85)
    elseif not bar then
        Boxed(box, false)
    end

    self.fill:ClearAllPoints()
    if line then
        self.fill:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", px, px)
        self.fill:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -px, px)
        self.fill:SetHeight(lineH)
    else
        self.fill:SetPoint("TOPLEFT", box, "TOPLEFT", px, -px)
        self.fill:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -px, px)
    end
    self.fill:SetStatusBarTexture(T:Statusbar())
    self.fill:SetShown(bar)
    -- track behind the thin bar
    if not self.track then
        self.track = box:CreateTexture(nil, "BORDER")
        self.track:SetColorTexture(1, 1, 1, 1)
    end
    self.track:ClearAllPoints()
    self.track:SetPoint("TOPLEFT", self.fill, "TOPLEFT")
    self.track:SetPoint("BOTTOMRIGHT", self.fill, "BOTTOMRIGHT")
    self.track:SetVertexColor(0, 0, 0, 0.5)
    self.track:SetShown(line and bar)
    -- thin spark at the fill edge (full bar only)
    local tex = self.fill:GetStatusBarTexture()
    self.spark:ClearAllPoints()
    if tex then
        self.spark:SetPoint("TOPLEFT", tex, "TOPRIGHT", 0, 0)
        self.spark:SetPoint("BOTTOMLEFT", tex, "BOTTOMRIGHT", 0, 0)
    end
    self.spark:SetWidth(max(px, 1))
    self.sparkOff = line

    local split = db.layout ~= "center"
    local font = { font = db.font, outline = db.outline }
    for _, fs in ipairs({ self.text, self.nameText, self.timeText }) do
        T:ApplyTextFont(fs, font, db.size or 12, "OUTLINE")
        fs:SetTextColor(1, 1, 1, 1)
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(1, -1)
        fs:ClearAllPoints()
    end
    -- texts centered in the space above the thin bar
    local ty = (line and bar) and (lineH + px) / 2 or 0
    self.text:SetPoint("LEFT", box, "LEFT", 6, ty)
    self.text:SetPoint("RIGHT", box, "RIGHT", -6, ty)
    self.timeText:SetPoint("RIGHT", box, "RIGHT", -6, ty)
    self.nameText:SetPoint("LEFT", box, "LEFT", 6, ty)
    self.nameText:SetPoint("RIGHT", self.timeText, "LEFT", -6, 0)
    self.text:SetShown(not split)
    self.nameText:SetShown(split)
    self.timeText:SetShown(split)
end

-------------------------------------------------------------------------------
-- Painting
-------------------------------------------------------------------------------
-- name, seconds shown, progress 0..1 (nil = unknown), learning, approx (estimate)
function FT:SetDisplay(name, secs, progress, learning, approx)
    local db = self:DB()
    local r, g, b, a = self:FillColor()
    if progress then
        self.fill:SetStatusBarColor(r, g, b, a)
        -- the bar drains with the time left (like boss timer bars)
        self.fill:SetValue(min(1, max(0, 1 - progress)))
    else
        self.fill:SetStatusBarColor(r, g, b, a * 0.35)   -- learning: dim full bar
        self.fill:SetValue(1)
    end
    local timeStr
    if db.showTime ~= false then
        local prefix = (approx and db.approx ~= false) and "~" or ""
        timeStr = prefix .. FormatTime(secs) .. (learning and " (learning)" or "")
    elseif learning then
        timeStr = "(learning)"
    end
    local showName = db.showDestination ~= false and name and name ~= ""
    if db.layout ~= "center" then
        self.nameText:SetText(showName and name or "")
        self.timeText:SetText(timeStr or "")
        self.spark:SetShown(not self.sparkOff and progress ~= nil and progress > 0 and progress < 1)
        return
    end
    self.spark:SetShown(not self.sparkOff and progress ~= nil and progress > 0 and progress < 1)
    local parts = {}
    if showName then parts[#parts + 1] = name end
    if timeStr then parts[#parts + 1] = timeStr end
    self.text:SetText(table.concat(parts, " – "))
end

function FT:PaintFlight()
    local fl = self.flight
    local elapsed = GetTime() - fl.start
    if fl.eta then
        self:SetDisplay(fl.name, fl.eta - elapsed, elapsed / fl.eta, false, not fl.learned)
    else
        self:SetDisplay(fl.name, elapsed, nil, true)
    end
end

local function OnTick()
    FT:Tick()
end

function FT:Paint()
    local f = self.frame
    if not f then return end
    if self.flight then
        f:Show()
        self:PaintFlight()
        if not GUI.Tick:Has(TICK_KEY) then GUI.Tick:Add(TICK_KEY, OnTick, TICK_INTERVAL) end
        return
    end
    GUI.Tick:Remove(TICK_KEY)
    if self:InEditMode() then
        self:SetDisplay(SAMPLE.name, SAMPLE.left, 1 - SAMPLE.left / SAMPLE.total, false)
        f:Show()
    else
        f:Hide()
    end
end

-------------------------------------------------------------------------------
-- Flight state
-------------------------------------------------------------------------------
function FT:StartFlight(p, resumed, byControl)
    self.pending = nil
    local mult = SpeedMult()
    local learned = p and self:Learned(p.key, mult)
    local geo = p and p.geo
    self.flight = {
        name = p and p.name or "Flight",
        key = p and p.key,
        start = GetTime(),
        eta = learned or self:Estimate(geo, mult),
        learned = learned and true or false,
        geo = geo,
        mult = mult,
        hop = 1,
        nextLive = 0,
        resumed = resumed,
        seenTaxi = OnTaxi(),
        byControl = byControl,
    }
    self:Build()
    self:Paint()
end

-- landed (or the flight ended otherwise): learn unless it was cut short.
-- FT.last: what happened with the last flight (/gui flight)
function FT:EndFlight()
    local fl = self.flight
    if not fl then return end
    self.flight = nil
    local secs = GetTime() - fl.start
    local why
    if fl.resumed then why = "started before a reload / login"
    elseif fl.early then why = "cut short (early landing)"
    elseif not (fl.seenTaxi or fl.byControl) then why = "never confirmed on the taxi"
    elseif not fl.key then why = "start node unknown"
    elseif secs < MIN_LEARN then why = "shorter than " .. MIN_LEARN .. " s" end
    if not why then
        self:Learn(fl.key, secs * (fl.mult or 1))
        if fl.geo then self:Calibrate(fl.geo.yards, secs, fl.mult) end
    end
    self.last = { name = fl.name, key = fl.key, secs = secs, eta = fl.eta, learned = fl.learned,
                  stored = not why, why = why, geo = fl.geo ~= nil }
    self:Paint()
end

-- /gui flight: state of the flight timer (support)
function FT:Report()
    local P = function(...) GUI:Print("Flight Timer:", ...) end
    local st = TaxiState()
    P(("on taxi: %s  ·  learned routes: %d  ·  pace: %.1f yd/s"):format(
        st == nil and "unknown" or tostring(st), self:LearnedCount(), self:Pace()))
    if self.flight then
        local fl = self.flight
        P(("flying to %s (%s)  ·  %s  ·  elapsed %s"):format(fl.name, fl.key or "no route key",
            fl.learned and "learned time" or (fl.geo and "estimate" or "no estimate"), FormatTime(GetTime() - fl.start)))
    end
    local l = self.last
    if l then
        P(("last flight: %s  ·  %s  ·  %s"):format(l.name or "?", FormatTime(l.secs or 0),
            l.stored and "stored" or ("not stored: " .. tostring(l.why))))
    elseif not self.flight then
        P("no flight since the last reload.")
    end
end

-- estimate only: re-time the rest from the position on the route (smoothed)
function FT:LiveCorrect(fl, now)
    if fl.learned or not fl.geo or fl.early or self:DB().liveCorrection == false then return end
    if now < fl.nextLive then return end
    fl.nextLive = now + LIVE_INTERVAL
    local elapsed = now - fl.start
    if elapsed < LIVE_AFTER then return end
    local rest = self:RemainingYards(fl)
    if not rest then return end
    local want = elapsed + rest / (self:Pace() * (fl.mult or 1)) + OVERHEAD * 0.5
    fl.eta = fl.eta and (fl.eta + (want - fl.eta) * 0.3) or want
end

function FT:Tick()
    local fl = self.flight
    if not fl or not self.frame then
        GUI.Tick:Remove(TICK_KEY)
        return
    end
    local now = GetTime()
    local st = TaxiState()
    if st then
        fl.seenTaxi = true
        self:LiveCorrect(fl, now)
    elseif st == false and now - fl.start > MISSED_LANDING then
        -- the landing edge was missed (or the takeoff never happened)
        self:EndFlight()
        return
    elseif st == nil then
        -- taxi state not readable: the control events end the flight
        self:LiveCorrect(fl, now)
    end
    self:PaintFlight()
end

-- a waiting takeoff: start as soon as the player is on the taxi
function FT:WatchTakeoff()
    if self.watching then return end
    self.watching = true
    local ticker
    ticker = C_Timer.NewTicker(0.25, function()
        local p = FT.pending
        if FT.flight or not p or not FT.running or GetTime() - p.clicked > PENDING_WINDOW then
            FT.watching = false
            ticker:Cancel()
            if p and not FT.flight and GetTime() - p.clicked > PENDING_WINDOW then FT.pending = nil end
            return
        end
        if OnTaxi() then
            FT.watching = false
            ticker:Cancel()
            FT:StartFlight(p)
        end
    end)
end

-------------------------------------------------------------------------------
-- Hooks / events
-------------------------------------------------------------------------------
local hooked = false

local function OnTakeTaxiNode(slot)
    if not FT.running or FT.flight then return end
    local dest = NodeName(slot)
    if not dest then return end
    local from = CurrentNode()
    local key = from and (KeyPart(from) .. ">" .. KeyPart(dest)) or nil
    local ok, geo = pcall(FT.RouteGeometry, FT, slot)
    FT.pending = { name = ShortName(dest), key = key, geo = ok and geo or nil, clicked = GetTime() }
    FT:WatchTakeoff()
end

local function OnEarlyLanding()
    local fl = FT.flight
    if not fl then return end
    fl.early = true
    -- the taxi lands at the next node: the countdown ends there (estimate)
    if fl.geo then
        local rest = FT:RemainingYards(fl)
        local pts = fl.geo.points
        local nxt = pts[min((fl.hop or 1) + 1, #pts)]
        if rest and nxt then
            local toNext = rest - (fl.geo.yards - nxt.cum)
            fl.eta = (GetTime() - fl.start) + max(0, toNext) / (FT:Pace() * (fl.mult or 1)) + OVERHEAD * 0.5
            fl.learned = false
        end
    end
end

function FT:Hook()
    if hooked then return end
    hooked = true
    if type(rawget(_G, "TakeTaxiNode")) == "function" then hooksecurefunc("TakeTaxiNode", OnTakeTaxiNode) end
    if type(rawget(_G, "TaxiRequestEarlyLanding")) == "function" then
        hooksecurefunc("TaxiRequestEarlyLanding", OnEarlyLanding)
    end
end

function FT:OnEvent(event)
    if event == "PLAYER_CONTROL_LOST" then
        local p = self.pending
        if p and not self.flight and GetTime() - p.clicked < PENDING_WINDOW then self:StartFlight(p, nil, true)
        elseif self.flight and not self.flight.resumed then self.flight.byControl = true end
    elseif event == "PLAYER_CONTROL_GAINED" then
        if self.flight and TaxiState() ~= true then self:EndFlight() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- reload / login in the air: elapsed time only, nothing is learned
        if not self.flight and OnTaxi() then
            self:StartFlight(nil, true)
        elseif self.flight and not OnTaxi() then
            self.flight.early = true
            self:EndFlight()
        end
    end
end

local EVENTS = { "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED", "PLAYER_ENTERING_WORLD" }

-------------------------------------------------------------------------------
-- Extra lifecycle (Modules/Extras/Extras.lua)
-------------------------------------------------------------------------------
function FT:Start()
    self:Hook()
    self:Build()
    for _, e in ipairs(EVENTS) do GUI:RegisterEvent(e, self, "OnEvent") end
    if not self.flight and OnTaxi() then self:StartFlight(nil, true) end
end

function FT:Stop()
    for _, e in ipairs(EVENTS) do GUI:UnregisterEvent(e, self) end
    GUI.Tick:Remove(TICK_KEY)
    self.flight, self.pending = nil, nil
    if self.frame then self.frame:Hide() end
end

function FT:Apply()
    -- timer-bar look (5.17): the old default heights (18 / 22) become the
    -- new default once; a height set by the player stays
    local db = self:DB()
    if db.lookV ~= 2 then
        if db.height == 18 or db.height == 22 then db.height = 26 end
        db.lookV = 2
    end
    self:Build()
    self:Layout()
    self:Paint()
end

-------------------------------------------------------------------------------
-- Edit Mode "Elements" list: switch the element on / off there
-------------------------------------------------------------------------------
if GUI.RegisterOptionalMover then
    GUI:RegisterOptionalMover({
        key = FT.mover.key, label = FT.mover.label, category = "Extras",
        desc = "Remaining time of flight master flights.",
        page = "extras", tab = "flightTimer",
        isEnabled = function() return GUI.db and FT:DB().enabled and true or false end,
        setEnabled = function(on)
            FT:DB().enabled = on and true or false
            FT:Refresh()
        end,
        isAvailable = function()
            if not EX:IsEnabled() then return false, "Module Extras is off" end
            return true
        end,
    })
end

-------------------------------------------------------------------------------
-- Options (page tab + Edit Mode panel; helpers from Modules/Extras/Options.lua)
-------------------------------------------------------------------------------
function FT:Sections(L, O, edit)
    local r = O.Ref(self)
    local S = L:Section("Flight Timer")
    O.Note(S, "Shows the remaining time of a flight master flight: \"Destination – 1:23\". A route flown for the "
        .. "first time is estimated from its length (\"~1:23\") and corrected from your position during the "
        .. "flight; every complete flight stores the route's real time (account-wide) and calibrates the "
        .. "estimate. Flights cut short (early landing) are not stored.")
    S:Toggle("Enable Flight Timer", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    local function On() return r().enabled end
    S:DependAll(On,
        S:Toggle("Show bar", O.Get(r, "showBar"), O.Set(self, r, "showBar"), "Off: text only."),
        S:Toggle("Show destination", O.Get(r, "showDestination"), O.Set(self, r, "showDestination")),
        S:Toggle("Show time", O.Get(r, "showTime"), O.Set(self, r, "showTime")))
    S:DependsOn(S:Toggle("Mark estimates (~)", O.Get(r, "approx"), O.Set(self, r, "approx"),
        "A \"~\" in front of the time until the route's real time is known."),
        function() return On() and r().showTime end)
    S:DependsOn(S:Toggle("Live correction", O.Get(r, "liveCorrection"), O.Set(self, r, "liveCorrection"),
        "Re-times an estimate once a second from your position on the route."), On)
    S:DangerButton(nil, "Reset learned times", function() FT:ResetLearned() end,
        "Forget every learned flight time and the calibrated pace of the account?",
        "Forgets every learned flight time and the calibrated pace of the account.")
    S:Button(nil, "Show status", function() FT:Report() end, nil,
        "Prints the state of the last flight to the chat (stored or why not) - also " .. GUI.slash .. " flight.")
    if not edit then S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end) end

    S = L:Section("Appearance")
    S:Dropdown("Layout", { { value = "split", text = "Destination left, time right" }, { value = "center", text = "Centered: Destination - 1:23" } },
        O.Get(r, "layout"), O.Set(self, r, "layout"))
    S:Dropdown("Style", { { value = "line", text = "Thin bar below the texts" }, { value = "full", text = "Full bar behind the texts" } },
        O.Get(r, "style"), O.Set(self, r, "style"))
    S:DependsOn(S:Slider("Bar height", 2, 12, 1, O.Get(r, "barHeight"), O.Set(self, r, "barHeight"), nil, GUI.Widgets.PX),
        function() return r().style ~= "full" end)
    S:Toggle("Icon", O.Get(r, "showIcon"), O.Set(self, r, "showIcon"), "Gryphon / wyvern icon left of the bar.")
    S:Slider("Width", 100, 500, 1, O.Get(r, "width"), O.Set(self, r, "width"), nil, GUI.Widgets.PX)
    S:Slider("Height", 8, 40, 1, O.Get(r, "height"), O.Set(self, r, "height"), nil, GUI.Widgets.PX)
    S:Slider("Font size", 8, 24, 1, O.Get(r, "size"), O.Set(self, r, "size"))
    S:Dropdown("Font", function() return T:FontOverrideItems() end, O.Get(r, "font"), O.Set(self, r, "font"),
        "Global font = the theme font (Global Settings > Theme).")
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, O.Get(r, "outline"), O.Set(self, r, "outline"),
        "Global outline keeps the text outlined.")
    S:Toggle("Accent color", O.Get(r, "useAccent"), O.Set(self, r, "useAccent"), "Bar in the theme accent color.")
    S:DependsOn(S:Color("Bar color", O.CGet(r, "color"), O.CSet(self, r, "color"), true),
        function() return r().showBar and not r().useAccent end)
end
