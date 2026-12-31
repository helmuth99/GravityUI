-------------------------------------------------------------------------------
-- GravityUI - Extras: Waypoint Arrow + /way
-- Two parts with their own switches (both inside the extra's "Enable"):
--
--   /way      sets Blizzard's map pin (C_Map.SetUserWaypoint) and super
--             tracks it, so Blizzard's own world marker shows up as well:
--               /way 45.2 67.8 [title]          current zone
--               /way 45,2 67,8 [title]          decimal commas work too
--               /way Isle of Dorn 45 67 [title] zone by name (or #uiMapID)
--               /way                            pin at your position
--               /way clear | reset              removes the pin
--             Only registered while TomTom (or another addon owning /way)
--             is NOT loaded; the handler checks again on every call and
--             hands the command over when TomTom showed up later.
--
--   Arrow     Edit Mode element "Waypoint Arrow": direction, distance (yards)
--             and estimated time to whatever is super tracked (map pin,
--             quest, vignette / area POI via C_Navigation, optionally your
--             corpse while you are a ghost). Hidden on arrival (radius),
--             while nothing is tracked and inside instances (no position).
--             Color follows the deviation: green straight ahead -> red behind.
--
-- Math: player and target are converted to world coordinates
-- (C_Map.GetWorldPosFromMapPos: x = north, y = west). Bearing = atan2(west,
-- north) uses the same convention as GetPlayerFacing (0 = north, counter
-- clockwise), so rotation = bearing - facing goes straight into SetRotation.
--
-- Midnight 12.x: positions / facing can be restricted or secret (instances):
-- every value is checked with issecretvalue before any math; a secret or
-- missing value hides the arrow. Nothing protected is called, no Blizzard
-- frame is touched. Updates run on the shared ticker only while the arrow is
-- shown (0.05 s) or a target exists but is out of reach (1 s); without a
-- target only events wake it up.
-------------------------------------------------------------------------------
local _, GUI = ...
local EX = GUI:GetModule("Extras")
if not EX then return end

local T = GUI.Theme
local issecretvalue = issecretvalue or function() return false end
local type, tonumber, pcall, pairs, ipairs = type, tonumber, pcall, pairs, ipairs
local floor, max, min, abs, sqrt, pi = math.floor, math.max, math.min, math.abs, math.sqrt, math.pi
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
local GetTime = GetTime

local ARROW_TEX     = "Interface\\AddOns\\GravityUI\\Media\\Textures\\Arrow"
local TICK_KEY      = "extras:waypoint"
local FAST          = 0.05     -- arrow visible
local SLOW          = 1        -- target known, arrow hidden (arrived / other continent)
local RESOLVE_EVERY = 0.5      -- re-read the tracked target
local SLASH_KEY     = "GRAVITYUIWAY"
local MAX_MAP_ID    = 4000     -- zone name lookup range (built once, on first use)

local WP = EX:RegisterExtra({
    key = "waypoint",
    label = "Waypoint Arrow",
    order = 50,
    keywords = "waypoint arrow way tomtom coordinates coords map pin navigation quest corpse distance direction",
    desc = "/way command (Blizzard map pin) and an arrow with distance to the tracked target.",
    defaults = {
        enabled = false,
        slash = true,              -- /way (only without TomTom)
        arrow = true,              -- the arrow element
        size = 48,                 -- arrow size (px)
        showText = true,           -- distance line
        showTime = true,           -- estimated time on the distance line
        showTitle = true,          -- title / quest name below
        fontSize = 12,
        font = "",                 -- "" = theme font
        arrival = 10,              -- yards: hide on arrival
        clearOnArrival = true,     -- remove a pin set by /way on arrival
        corpse = true,             -- point to the corpse while a ghost
        preview = true,            -- sample in Edit Mode
        locked = false,            -- false: the arrow can be dragged directly
        colorMode = "direction",   -- direction (green > yellow > red) | directionCustom | accent | class | custom
        colorAhead  = { 0, 1, 0.15, 1 },
        colorSide   = { 1, 1, 0.15, 1 },
        colorBehind = { 1, 0, 0.15, 1 },
        color       = { 1, 1, 1, 1 },          -- colorMode "custom"
        distColor   = { 1, 1, 1, 1 },
        titleColor  = { 0.8, 0.8, 0.8, 1 },
    },
    mover = { key = "EX_Waypoint", label = "Waypoint Arrow", w = 160, h = 84,
              default = { "TOP", "TOP", 0, -150 } },
})

WP.target = {}        -- { kind, mapID, x, y, cont, wx, wy, title, direct }
WP.tickMode = nil     -- nil | "fast" | "slow"
WP.ourPin = nil       -- { mapID, x, y, title } of the last pin set by /way

-------------------------------------------------------------------------------
-- Secret-safe helpers
-------------------------------------------------------------------------------
local function Plain(v)
    if v == nil or issecretvalue(v) then return nil end
    return v
end

-- protected API call; secret results come back as nil (safe to test)
local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if not ok then return nil end
    return Plain(a), Plain(b), Plain(c)
end

-- x, y of a Vector2D (nil when missing / secret / 0,0)
local function VecXY(v)
    if v == nil or issecretvalue(v) or type(v) ~= "table" then return nil end
    local x, y = Plain(v.x), Plain(v.y)
    if type(x) ~= "number" or type(y) ~= "number" then return nil end
    if x == 0 and y == 0 then return nil end
    return x, y
end

local function InInstance()
    if not IsInInstance then return false end
    local inside, kind = IsInInstance()
    if issecretvalue(inside) or issecretvalue(kind) then return true end
    return inside and kind ~= "none" or false
end

-- player's map + map position (nil where the position is restricted)
local function PlayerPos()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local mapID = Plain(Call(C_Map.GetBestMapForUnit, "player"))
    if type(mapID) ~= "number" then return nil end
    local x, y = VecXY((Call(C_Map.GetPlayerMapPosition, mapID, "player")))
    if not x then return nil end
    return mapID, x, y
end

-- continentID, worldX (north), worldY (west)
local scratchVec
local function World(mapID, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    scratchVec = scratchVec or CreateVector2D(0, 0)
    scratchVec.x, scratchVec.y = x, y
    local cont, pos = Call(C_Map.GetWorldPosFromMapPos, mapID, scratchVec)
    cont = Plain(cont)
    if cont == nil or pos == nil or issecretvalue(pos) then return nil end
    local wx, wy = Plain(pos.x), Plain(pos.y)
    if type(wx) ~= "number" or type(wy) ~= "number" then return nil end
    return cont, wx, wy
end

local function MapName(mapID)
    local info = C_Map and C_Map.GetMapInfo and Call(C_Map.GetMapInfo, mapID)
    return info and Plain(info.name) or ("#" .. tostring(mapID))
end

local function QuestTitle(questID)
    if not (C_QuestLog and C_QuestLog.GetTitleForQuestID) then return nil end
    local title = Plain(Call(C_QuestLog.GetTitleForQuestID, questID))
    if type(title) == "string" and title ~= "" then return title end
    return nil
end

-------------------------------------------------------------------------------
-- Target resolution
-------------------------------------------------------------------------------
-- next navigation waypoint of the super tracked thing on the given map
local function NavPoint(mapID)
    if not (C_Navigation and C_Navigation.GetNextWaypointForMap) then return nil end
    local x, y, desc = Call(C_Navigation.GetNextWaypointForMap, mapID)
    x, y = Plain(x), Plain(y)
    if type(x) ~= "number" or type(y) ~= "number" or (x == 0 and y == 0) then return nil end
    desc = Plain(desc)
    if type(desc) ~= "string" or desc == "" then desc = nil end
    return x, y, desc
end

-- quest fallback (clients without C_Navigation data for the quest)
local function QuestPoint(questID, mapID)
    if C_QuestLog and C_QuestLog.GetNextWaypointForMap then
        local x, y = Call(C_QuestLog.GetNextWaypointForMap, questID, mapID)
        x, y = Plain(x), Plain(y)
        if type(x) == "number" and type(y) == "number" and not (x == 0 and y == 0) then return x, y end
    end
    if C_QuestLog and C_QuestLog.GetQuestsOnMap then
        local list = Call(C_QuestLog.GetQuestsOnMap, mapID)
        if type(list) == "table" and not issecretvalue(list) then
            for _, q in ipairs(list) do
                if Plain(q.questID) == questID then
                    local x, y = Plain(q.x), Plain(q.y)
                    if type(x) == "number" and type(y) == "number" then return x, y end
                end
            end
        end
    end
    if C_TaskQuest and C_TaskQuest.GetQuestLocation then
        local x, y = Call(C_TaskQuest.GetQuestLocation, questID, mapID)
        x, y = Plain(x), Plain(y)
        if type(x) == "number" and type(y) == "number" and not (x == 0 and y == 0) then return x, y end
    end
    return nil
end

function WP:PinTitle(mapID, x, y)
    local p = self.ourPin
    if p and p.mapID == mapID and abs(p.x - x) < 0.0005 and abs(p.y - y) < 0.0005 then
        return p.title, true
    end
    return nil, false
end

-- stores the target and its world position; false when it has none
function WP:SetTarget(kind, mapID, x, y, title, direct)
    local cont, wx, wy = World(mapID, x, y)
    if not cont then return false end
    local key = ("%s:%d:%.4f:%.4f"):format(kind, mapID, x, y)
    if key ~= self.targetKey then
        -- a new target: the closing speed starts over
        self.targetKey = key
        self.lastDist, self.speed = nil, nil
        self.arrivedPrinted = nil
        self.wasAway = false
    end
    local t = self.target
    t.kind, t.mapID, t.x, t.y, t.title, t.direct = kind, mapID, x, y, title, direct and true or false
    t.cont, t.wx, t.wy = cont, wx, wy
    return true
end

function WP:Resolve(pm)
    local found = pm and self:FindTarget(pm) or false
    if not found then
        self.target.kind = nil
        self.targetKey = nil
    end
    -- pending: something is tracked, its position is not known (yet)
    local pending = not found and C_SuperTrack and Call(C_SuperTrack.IsSuperTrackingAnything) or false
    return found, pending and true or false
end

function WP:FindTarget(pm)
    local db = self:DB()

    -- corpse while a ghost
    local ghost = UnitIsGhost and Plain(UnitIsGhost("player"))
    if db.corpse and ghost and C_DeathInfo and C_DeathInfo.GetCorpseMapPosition then
        local x, y = VecXY((Call(C_DeathInfo.GetCorpseMapPosition, pm)))
        if x and self:SetTarget("corpse", pm, x, y, CORPSE or "Corpse", true) then return true end
    end

    local ST = C_SuperTrack
    if not ST then return false end
    if not db.corpse and Call(ST.IsSuperTrackingCorpse) then return false end

    -- map pin: straight to the pin while it is on this continent
    local pinTitle
    if Call(ST.IsSuperTrackingUserWaypoint) and C_Map.HasUserWaypoint and Call(C_Map.HasUserWaypoint) then
        local point = Call(C_Map.GetUserWaypoint)
        local mapID = point and Plain(point.uiMapID)
        local x, y = VecXY(point and point.position)
        if mapID and x then
            pinTitle = self:PinTitle(mapID, x, y)
            local pinCont = World(mapID, x, y)
            local hereCont = World(pm, 0.5, 0.5)
            if pinCont and pinCont == hereCont
                and self:SetTarget("way", mapID, x, y, pinTitle or (MAP_PIN or "Map Pin"), true) then
                return true
            end
        end
    end

    if not Call(ST.IsSuperTrackingAnything) then return false end
    local kind, title = "pin", nil
    local questID = Plain(Call(ST.GetSuperTrackedQuestID))
    if Call(ST.IsSuperTrackingUserWaypoint) then
        kind, title = "way", pinTitle or (MAP_PIN or "Map Pin")
    elseif Call(ST.IsSuperTrackingCorpse) then
        kind, title = "corpse", CORPSE or "Corpse"
    elseif type(questID) == "number" and questID > 0 then
        kind, title = "quest", QuestTitle(questID)
    end
    local x, y, desc = NavPoint(pm)
    if x then return self:SetTarget(kind, pm, x, y, title or desc, false) end
    if kind == "quest" then
        x, y = QuestPoint(questID, pm)
        if x then return self:SetTarget(kind, pm, x, y, title, false) end
    end
    return false
end

-------------------------------------------------------------------------------
-- Frames (children of the Edit Mode holder; built on first use)
-------------------------------------------------------------------------------
function WP:Build()
    if self.frame then return end
    local holder = self:Holder()
    local f = CreateFrame("Frame", nil, holder)
    f:SetAllPoints(holder)
    f:EnableMouse(false)
    f:Hide()
    self.frame = f

    -- dark copy behind the arrow, a bit larger: reads on bright ground
    local shadow = f:CreateTexture(nil, "ARTWORK", nil, 1)
    shadow:SetTexture(ARROW_TEX, nil, nil, "TRILINEAR")
    shadow:SetVertexColor(0, 0, 0, 0.7)
    self.shadow = shadow

    local arrow = f:CreateTexture(nil, "ARTWORK", nil, 2)
    arrow:SetTexture(ARROW_TEX, nil, nil, "TRILINEAR")
    self.arrow = arrow

    local dist = f:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(dist, 12, "OUTLINE")
    dist:SetJustifyH("CENTER")
    dist:SetTextColor(1, 1, 1, 1)
    self.distText = dist

    local title = f:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(title, 11, "OUTLINE")
    title:SetJustifyH("CENTER")
    title:SetTextColor(0.8, 0.8, 0.8, 1)
    title:SetWordWrap(false)
    self.titleText = title

    -- drag handle over the arrow (outside Edit Mode, while not locked)
    local grip = CreateFrame("Button", nil, f)
    grip:SetFrameLevel(f:GetFrameLevel() + 5)
    grip:RegisterForDrag("LeftButton")
    grip:RegisterForClicks("RightButtonUp")
    grip:SetScript("OnDragStart", function()
        if WP:DB().locked then return end
        GameTooltip_Hide()
        GUI:StartMoverDrag(WP.mover.key)
    end)
    grip:SetScript("OnDragStop", function() GUI:StopMoverDrag(WP.mover.key) end)
    grip:SetScript("OnClick", function(_, button)
        if button ~= "RightButton" or WP:DB().locked then return end
        WP:DB().locked = true
        WP:UpdateGrip()
        GameTooltip_Hide()
        GUI:Print(GUI:Tr("Waypoint arrow locked. Unlock it in Extras > Waypoint Arrow."))
        GUI:NotifySettingsChanged()
    end)
    grip:SetScript("OnEnter", function(self)
        if GUI.is122 and GUI.TooltipUsable and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(GUI:Tr("Waypoint Arrow"), 1, 1, 1)
        GameTooltip:AddLine(GUI:Tr("Drag: move  ·  Right-click: lock"), 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", GameTooltip_Hide)
    self.grip = grip
    GUI:On("UNLOCK_CHANGED", self, function() WP:UpdateGrip() end)
    self:UpdateGrip()
end

-- mouse only while it can be dragged (Edit Mode has its own overlay)
function WP:UpdateGrip()
    local g = self.grip
    if not g then return end
    local on = not self:DB().locked and not GUI:IsUnlocked()
    g:EnableMouse(on)
    g:SetShown(on)
end

function WP:Layout()
    local db = self:DB()
    local size = max(16, tonumber(db.size) or 48)
    local fs = max(6, tonumber(db.fontSize) or 12)
    local w = max(size, 160)
    local h = size
    if db.showText then h = h + fs + 4 end
    if db.showTitle then h = h + fs + 3 end
    self:SetHolderSize(w, h)

    self.arrow:ClearAllPoints()
    self.arrow:SetSize(size, size)
    self.arrow:SetPoint("TOP", self.frame, "TOP", 0, 0)
    local pad = max(2, floor(size * 0.08 + 0.5))
    self.shadow:ClearAllPoints()
    self.shadow:SetSize(size + pad, size + pad)
    self.shadow:SetPoint("CENTER", self.arrow, "CENTER", 0, -1)

    T:ApplyFont(self.distText, fs, "OUTLINE", nil, db.font)
    T:ApplyFont(self.titleText, max(6, fs - 1), "OUTLINE", nil, db.font)
    local dc, tc = db.distColor or { 1, 1, 1, 1 }, db.titleColor or { 0.8, 0.8, 0.8, 1 }
    self.distText:SetTextColor(dc[1], dc[2], dc[3], dc[4] or 1)
    self.titleText:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1)
    self.distText:ClearAllPoints()
    self.distText:SetPoint("TOP", self.arrow, "BOTTOM", 0, -3)
    self.distText:SetShown(db.showText and true or false)
    self.titleText:ClearAllPoints()
    if db.showText then
        self.titleText:SetPoint("TOP", self.distText, "BOTTOM", 0, -2)
    else
        self.titleText:SetPoint("TOP", self.arrow, "BOTTOM", 0, -3)
    end
    self.titleText:SetWidth(w)
    self.titleText:SetShown(db.showTitle and true or false)

    self.grip:ClearAllPoints()
    self.grip:SetSize(size, size)
    self.grip:SetPoint("CENTER", self.arrow, "CENTER", 0, 0)
    self:UpdateGrip()
end

-------------------------------------------------------------------------------
-- Painting
-------------------------------------------------------------------------------
-- deviation 0 (ahead) .. pi (behind) -> green, yellow, red (or own colors)
local function Mix(a, b, t)
    return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t
end

local function DeviationColor(d, db)
    local t = d / pi
    if db and db.colorMode == "directionCustom" then
        local a, s, b = db.colorAhead or { 0, 1, 0.15 }, db.colorSide or { 1, 1, 0.15 }, db.colorBehind or { 1, 0, 0.15 }
        if t < 0.5 then return Mix(a, s, t * 2) end
        return Mix(s, b, (t - 0.5) * 2)
    end
    if t < 0.5 then return t * 2, 1, 0.15 end
    return 1, 1 - (t - 0.5) * 2, 0.15
end

-- fixed arrow color (nil: follows the direction)
local function FixedColor(db)
    local m = db.colorMode
    if m == "accent" then return T:Accent() end
    if m == "class" then
        local _, cls = UnitClass("player")
        local c = cls and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)[cls]
        if c then return c.r, c.g, c.b end
        return 1, 1, 1
    end
    if m == "custom" then
        local c = db.color or { 1, 1, 1 }
        return c[1], c[2], c[3]
    end
    return nil
end

local function FormatTime(sec)
    sec = floor(sec + 0.5)
    if sec >= 3600 then return ("%d:%02d:%02d"):format(floor(sec / 3600), floor(sec % 3600 / 60), sec % 60) end
    if sec >= 60 then return ("%d:%02d"):format(floor(sec / 60), sec % 60) end
    return ("%ds"):format(sec)
end

function WP:SetArrow(rot)
    self.arrow:SetRotation(rot)
    self.shadow:SetRotation(rot)
    local d = abs(((rot + pi) % (2 * pi)) - pi)
    local db = self:DB()
    local r, g, b = FixedColor(db)
    if r then self.arrow:SetVertexColor(r, g, b) else self.arrow:SetVertexColor(DeviationColor(d, db)) end
end

function WP:SetTexts(dist, eta, title)
    local db = self:DB()
    if db.showText then
        if db.showTime and eta then
            self.distText:SetFormattedText("%d yd  |cffaaaaaa%s|r", floor(dist + 0.5), FormatTime(eta))
        else
            self.distText:SetFormattedText("%d yd", floor(dist + 0.5))
        end
    end
    if db.showTitle then self.titleText:SetText(title or "") end
end

function WP:ShowSample()
    self:SetArrow(0.6)
    self:SetTexts(245, 32, "Waypoint (preview)")
end

function WP:SetTick(mode)
    if self.tickMode == mode then return end
    self.tickMode = mode
    if mode == "fast" then
        GUI.Tick:Add(TICK_KEY, function(e) WP:Step(e) end, FAST)
    elseif mode == "slow" then
        GUI.Tick:Add(TICK_KEY, function(e) WP:Step(e) end, SLOW)
    else
        GUI.Tick:Remove(TICK_KEY)
    end
end

-- nothing tracked / no position: hidden, events wake it up
function WP:Idle()
    self:SetTick(nil)
    self.lastDist, self.speed, self.lastStep = nil, nil, nil
    if self.frame then self.frame:Hide() end
end

-- target known but not shown (arrived, other continent): slow re-check
function WP:Wait()
    self:SetTick("slow")
    self.lastDist, self.speed, self.lastStep = nil, nil, nil
    if self.frame then self.frame:Hide() end
end

function WP:Arrived()
    local t = self.target
    if self.arrivedPrinted then return end
    self.arrivedPrinted = true
    local db = self:DB()
    -- only after walking up to it (a pin set right where you stand stays)
    if t.kind == "way" and t.direct and db.clearOnArrival and self.wasAway then
        local _, ours = self:PinTitle(t.mapID, t.x, t.y)
        if ours and C_Map and C_Map.ClearUserWaypoint then
            self.ourPin = nil
            Call(C_Map.ClearUserWaypoint)
            GUI:Print("Arrived at your waypoint" .. (t.title and (": " .. t.title) or "") .. ".")
        end
    end
end

-- one update: resolve (throttled), position, facing, draw
function WP:Step()
    local f = self.frame
    if not f then return end
    local db = self:DB()
    local now = GetTime()
    if InInstance() then return self:Idle() end
    local pm, px, py = PlayerPos()
    if not pm then return self:Idle() end

    if now >= (self.nextResolve or 0) or pm ~= self.lastMap then
        self.nextResolve = now + RESOLVE_EVERY
        self.lastMap = pm
        local found, pending = self:Resolve(pm)
        if not found then
            if pending then return self:Wait() end
            return self:Idle()
        end
    end
    local t = self.target
    if not t.kind then return self:Idle() end

    local pc, wx, wy = World(pm, px, py)
    if not pc or pc ~= t.cont then return self:Wait() end
    local facing = Plain(GetPlayerFacing and GetPlayerFacing())
    if type(facing) ~= "number" then return self:Wait() end

    local dN, dW = t.wx - wx, t.wy - wy
    local dist = sqrt(dN * dN + dW * dW)
    if dist <= (tonumber(db.arrival) or 10) then
        self:Arrived()
        return self:Wait()
    end
    self.arrivedPrinted = nil
    self.wasAway = true

    -- closing speed (smoothed) -> estimated time
    local last, lastStep = self.lastDist, self.lastStep
    if last and lastStep and now > lastStep then
        local v = (last - dist) / (now - lastStep)
        if abs(v) > 150 then
            self.speed = nil              -- teleport / target jump
        else
            self.speed = self.speed and (self.speed * 0.85 + v * 0.15) or v
        end
    end
    self.lastDist, self.lastStep = dist, now
    local eta = self.speed and self.speed > 0.5 and dist / self.speed or nil

    self:SetArrow(atan2(dW, dN) - facing)
    self:SetTexts(dist, eta, t.title)
    self:SetTick("fast")
    f:Show()
end

function WP:Paint()
    local f = self.frame
    if not f then return end
    local db = self:DB()
    if not db.arrow then return self:Idle() end
    if db.preview and self:InEditMode() then
        self:SetTick(nil)
        self:ShowSample()
        f:Show()
        return
    end
    self.nextResolve = 0
    self:Step()
end

function WP:OnEvent()
    if not self.frame then return end
    -- the pin set by /way was replaced / removed
    if self.ourPin and C_Map and C_Map.HasUserWaypoint and not Call(C_Map.HasUserWaypoint) then self.ourPin = nil end
    self:Paint()
end

local EVENTS = {
    "SUPER_TRACKING_CHANGED", "SUPER_TRACKING_PATH_UPDATED", "USER_WAYPOINT_UPDATED", "QUEST_POI_UPDATE",
    "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
    "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
}

function WP:Events(on)
    for _, ev in ipairs(EVENTS) do
        if on then GUI:RegisterEvent(ev, self, "OnEvent") else GUI:UnregisterEvent(ev, self) end
    end
end

-------------------------------------------------------------------------------
-- /way
-------------------------------------------------------------------------------
local function TomTomLoaded()
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local loaded = Call(C_AddOns.IsAddOnLoaded, "TomTom")
        if loaded then return true end
    end
    return rawget(_G, "TomTom") ~= nil
end

-- key of another addon's slash command that claims /way (TomTom & co.)
local function OtherWayOwner()
    if type(SlashCmdList) ~= "table" then return nil end
    for key in pairs(SlashCmdList) do
        if key ~= SLASH_KEY and type(key) == "string" then
            local i = 1
            local cmd = rawget(_G, "SLASH_" .. key .. i)
            while cmd do
                if type(cmd) == "string" and cmd:lower() == "/way" then return key end
                i = i + 1
                cmd = rawget(_G, "SLASH_" .. key .. i)
            end
        end
    end
    return nil
end

local function Trim(s) return (s or ""):match("^%s*(.-)%s*$") end

-- "45.2" / "45,2" -> 45.2 (nil when not a number)
local function Num(s)
    if type(s) ~= "string" then return nil end
    s = s:gsub(",", ".")
    if not s:match("^%d+%.?%d*$") and not s:match("^%.%d+$") then return nil end
    return tonumber(s)
end

-- zone names -> uiMapIDs (zones, micro zones, continents)
local zoneList
local function BuildZoneList()
    zoneList = {}
    if not (C_Map and C_Map.GetMapInfo) then return end
    local ZONE, MICRO, CONT = 3, 5, 2
    if Enum and Enum.UIMapType then
        ZONE, MICRO, CONT = Enum.UIMapType.Zone or 3, Enum.UIMapType.Micro or 5, Enum.UIMapType.Continent or 2
    end
    local rank = { [ZONE] = 3, [MICRO] = 2, [CONT] = 1 }
    for id = 1, MAX_MAP_ID do
        local info = Call(C_Map.GetMapInfo, id)
        local name = info and Plain(info.name)
        local r = info and rank[Plain(info.mapType)]
        if r and type(name) == "string" and name ~= "" then
            zoneList[#zoneList + 1] = { id = id, lname = name:lower(), rank = r }
        end
    end
end

local function ContinentOf(mapID)
    local CONT = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2
    local guard = 0
    while mapID and mapID > 0 and guard < 12 do
        local info = Call(C_Map.GetMapInfo, mapID)
        if not info then return nil end
        if info.mapType == CONT then return mapID end
        mapID = info.parentMapID
        guard = guard + 1
    end
    return nil
end

local function FindZone(name)
    if not zoneList then BuildZoneList() end
    local lname = name:lower()
    local here = ContinentOf(Plain(Call(C_Map.GetBestMapForUnit, "player")))
    local best, bestScore
    for pass = 1, 3 do
        for _, z in ipairs(zoneList) do
            local hit
            if pass == 1 then hit = z.lname == lname
            elseif pass == 2 then hit = z.lname:sub(1, #lname) == lname
            else hit = z.lname:find(lname, 1, true) ~= nil end
            if hit and Call(C_Map.CanSetUserWaypointOnMap, z.id) then
                -- same continent first, then zone > micro > continent, then newer maps
                local score = (here and ContinentOf(z.id) == here and 100 or 0) + z.rank * 10 + z.id / MAX_MAP_ID
                if not bestScore or score > bestScore then best, bestScore = z.id, score end
            end
        end
        if best then return best end
    end
    return nil
end

-- msg -> mapID (or nil = current), x, y (0-100), title; nil + error text
local function ParseWay(msg)
    local tokens = {}
    for tok in msg:gmatch("%S+") do tokens[#tokens + 1] = tok end
    local xi, x, y
    -- two number tokens ("45.2 67.8", "45,2 67,8", "45.2, 67.8")
    for i = 1, #tokens - 1 do
        local a = Num((tokens[i]:gsub(",$", "")))
        local b = Num((tokens[i + 1]:gsub(",$", "")))
        if a and b then xi, x, y = i, a, b break end
    end
    local skip = 2
    if not xi then
        -- one token with a comma separator ("45.2,67.8" / "45,67")
        for i = 1, #tokens do
            local a, b = tokens[i]:match("^([%d%.]+),([%d%.]+)$")
            if a and Num(a) and Num(b) then xi, x, y, skip = i, Num(a), Num(b), 1 break end
        end
    end
    if not xi then return nil, nil, nil, nil, "Usage: /way [zone] x y [title]  |  /way  |  /way clear" end
    if x < 0 or x > 100 or y < 0 or y > 100 then return nil, nil, nil, nil, "Coordinates must be between 0 and 100." end

    local zone = Trim(table.concat(tokens, " ", 1, xi - 1))
    local title = Trim(table.concat(tokens, " ", xi + skip))
    local mapID
    if zone ~= "" then
        local id = zone:match("^#(%d+)$")
        mapID = id and tonumber(id) or FindZone(zone)
        if not mapID then return nil, nil, nil, nil, ("Unknown zone \"%s\"."):format(zone) end
    end
    return mapID or false, x, y, title ~= "" and title or nil
end

function WP:SetPin(mapID, x, y, title)
    if not (C_Map and C_Map.SetUserWaypoint and C_Map.CanSetUserWaypointOnMap) then
        GUI:Print("Map pins are not available on this client.")
        return
    end
    if not Call(C_Map.CanSetUserWaypointOnMap, mapID) then
        GUI:Print(("A map pin cannot be placed on %s."):format(MapName(mapID)))
        return
    end
    local point
    if UiMapPoint and UiMapPoint.CreateFromCoordinates then
        point = UiMapPoint.CreateFromCoordinates(mapID, x, y)
    else
        point = { uiMapID = mapID, position = CreateVector2D(x, y) }
    end
    -- remember before setting: USER_WAYPOINT_UPDATED fires right away
    self.ourPin = { mapID = mapID, x = x, y = y, title = title }
    if not Call(C_Map.SetUserWaypoint, point) then
        self.ourPin = nil
        GUI:Print("The map pin could not be set.")
        return
    end
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        Call(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    local link = C_Map.GetUserWaypointHyperlink and Plain(Call(C_Map.GetUserWaypointHyperlink))
    GUI:Print(("Waypoint: |cffffffff%s %.1f, %.1f|r%s %s"):format(MapName(mapID), x * 100, y * 100,
        title and (" - " .. title) or "", type(link) == "string" and link or ""))
end

function WP:Way(msg)
    msg = Trim(msg)
    local cmd = msg:lower()
    if cmd == "clear" or cmd == "reset" then
        self.ourPin = nil
        if C_Map and C_Map.ClearUserWaypoint then Call(C_Map.ClearUserWaypoint) end
        GUI:Print("Waypoint removed.")
        return
    end
    if msg == "" then
        if InInstance() then
            GUI:Print("Your position is not available here.")
            return
        end
        local pm, px, py = PlayerPos()
        if not pm then
            GUI:Print("Your position is not available here.")
            return
        end
        self:SetPin(pm, px, py, nil)
        return
    end
    local mapID, x, y, title, err = ParseWay(msg)
    if err then GUI:Print(err) return end
    if not mapID then
        mapID = Plain(Call(C_Map.GetBestMapForUnit, "player"))
        if type(mapID) ~= "number" then
            GUI:Print("Your current zone is not available here - add a zone name.")
            return
        end
    end
    self:SetPin(mapID, x / 100, y / 100, title)
end

-- the registered handler: TomTom (or another /way owner) always wins
local function OnSlash(msg)
    local other = OtherWayOwner()
    if other or TomTomLoaded() then
        local fn = other and SlashCmdList[other]
        if type(fn) == "function" then return fn(msg) end
        return
    end
    if not WP.slashOn then
        GUI:Print("/way is turned off (Extras > Waypoint Arrow).")
        return
    end
    WP:Way(msg or "")
end

function WP:RegisterSlash()
    if self.slashOn then return end
    if TomTomLoaded() or OtherWayOwner() then return end
    self.slashOn = true
    _G["SLASH_" .. SLASH_KEY .. "1"] = "/way"
    SlashCmdList[SLASH_KEY] = OnSlash
end

-- (a command already resolved by the chat frame keeps calling OnSlash, which
-- then answers "turned off" / forwards to TomTom)
function WP:UnregisterSlash()
    if not self.slashOn then return end
    self.slashOn = false
    SlashCmdList[SLASH_KEY] = nil
    _G["SLASH_" .. SLASH_KEY .. "1"] = nil
end

-------------------------------------------------------------------------------
-- Extra lifecycle (Modules/Extras/Extras.lua)
-------------------------------------------------------------------------------
function WP:Start() end

function WP:Stop()
    self:UnregisterSlash()
    self:Events(false)
    self:Idle()
    self.target.kind = nil
end

function WP:Apply()
    local db = self:DB()
    if db.slash then self:RegisterSlash() else self:UnregisterSlash() end
    if db.arrow then
        self:Build()
        self:Layout()
        self:Events(true)
        self:Paint()
    else
        self:Events(false)
        self:Idle()
        if self.holder then GUI:SetMoverEnabled(self.mover.key, false) end
    end
end

-------------------------------------------------------------------------------
-- Options (page tab + Edit Mode panel; helpers from Modules/Extras/Options.lua)
-------------------------------------------------------------------------------
function WP:Sections(L, O, edit)
    local r = O.Ref(self)
    local W = GUI.Widgets
    local S = L:Section("Waypoint Arrow")
    O.Note(S, "/way sets Blizzard's map pin (Blizzard's world marker shows too); the arrow points to whatever "
        .. "you track: map pin, quest, corpse.\n\n"
        .. "- /way 45.2 67.8 [title], /way 45,2 67,8, /way Zone name 45 67, /way #uiMapID 45 67\n"
        .. "- /way = pin at your position, /way clear = remove the pin\n"
        .. "- The arrow hides on arrival, without a tracked target and inside instances.")
    S:Toggle("Enable", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    S:Toggle("/way command", O.Get(r, "slash"), O.Set(self, r, "slash"),
        "Registers /way while TomTom (or another addon with /way) is not loaded. TomTom always has priority.")
    S:Toggle("Show arrow", O.Get(r, "arrow"), O.Set(self, r, "arrow"),
        "The arrow element (Edit Mode: \"Waypoint Arrow\").")
    if TomTomLoaded() then
        O.Note(S, "|cffffaa33TomTom is loaded:|r /way belongs to TomTom. The arrow still follows Blizzard's tracked pin.")
    end
    if not edit then S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end) end

    local arrowOn = function() return r().arrow end
    S = L:Section("Arrow")
    S:DependAll(arrowOn,
        S:Slider("Arrow size", 24, 128, 2, O.Get(r, "size"), O.Set(self, r, "size"), nil, W.PX),
        S:Slider("Arrival radius", 3, 50, 1, O.Get(r, "arrival"), O.Set(self, r, "arrival"),
            "The arrow hides inside this distance to the target.", "%d yd"),
        S:Toggle("Remove /way pin on arrival", O.Get(r, "clearOnArrival"), O.Set(self, r, "clearOnArrival"),
            "Only pins set with /way are removed; pins you placed on the map stay."),
        S:Toggle("Track corpse", O.Get(r, "corpse"), O.Set(self, r, "corpse"),
            "Points to your corpse while you are a ghost."),
        S:Toggle("Edit Mode preview", O.Get(r, "preview"), O.Set(self, r, "preview"),
            "Shows a sample arrow while Edit Mode is open."),
        S:Toggle("Lock position", O.Get(r, "locked"), O.Set(self, r, "locked"),
            "Off: drag the arrow with the left mouse button to move it (right-click locks it). On: clicks go through the arrow; move it in Edit Mode."))

    S = L:Section("Colors")
    local custom = function() return r().arrow and r().colorMode == "directionCustom" end
    S:DependsOn(S:Dropdown("Arrow color", {
            { value = "direction", text = "Direction (green > yellow > red)" },
            { value = "directionCustom", text = "Direction (own colors)" },
            { value = "accent", text = "Accent color" },
            { value = "class", text = "Class color" },
            { value = "custom", text = "Custom color" },
        }, O.Get(r, "colorMode"), O.Set(self, r, "colorMode"),
        "Direction: the color shows how far you face away from the target."), arrowOn)
    S:DependsOn(S:Color("Custom color", O.CGet(r, "color"), O.CSet(self, r, "color")),
        function() return r().arrow and r().colorMode == "custom" end)
    S:DependsOn(S:Color("Straight ahead", O.CGet(r, "colorAhead"), O.CSet(self, r, "colorAhead")), custom)
    S:DependsOn(S:Color("To the side", O.CGet(r, "colorSide"), O.CSet(self, r, "colorSide")), custom)
    S:DependsOn(S:Color("Behind you", O.CGet(r, "colorBehind"), O.CSet(self, r, "colorBehind")), custom)
    S:DependAll(arrowOn,
        S:Color("Distance text", O.CGet(r, "distColor"), O.CSet(self, r, "distColor")),
        S:Color("Title text", O.CGet(r, "titleColor"), O.CSet(self, r, "titleColor")))

    S = L:Section("Text")
    S:DependAll(arrowOn,
        S:Toggle("Show distance", O.Get(r, "showText"), O.Set(self, r, "showText")),
        S:Toggle("Show title", O.Get(r, "showTitle"), O.Set(self, r, "showTitle"),
            "The /way title, the quest name or \"Map Pin\" below the distance."))
    S:DependsOn(S:Toggle("Show estimated time", O.Get(r, "showTime"), O.Set(self, r, "showTime"),
        "Time to arrival from your current closing speed (only while you move towards the target)."),
        function() return r().arrow and r().showText end)
    S:Skip()
    S:DependAll(arrowOn,
        S:Slider("Font size", 8, 24, 1, O.Get(r, "fontSize"), O.Set(self, r, "fontSize")),
        S:Dropdown("Font", function() return T:FontOverrideItems() end, O.Get(r, "font"), O.Set(self, r, "font"),
            "Global font = the theme font (Global Settings > Theme)."))
end
