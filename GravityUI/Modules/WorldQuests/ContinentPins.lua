-------------------------------------------------------------------------------
-- GravityUI - World Quests: own pins on continent maps
--   Blizzard shows world quest pins only on zone maps. On a continent map
--   this draws one slim pin per world quest of the list (the filtered list
--   while "Map pins follow the list filters" is on): round reward icon in a
--   ring (quality / type color, red / orange while the time runs out when
--   time colors are on, accent on the super tracked quest), optional amount
--   below (same option as the pin icons).
--   Hover: the list tooltip + the list row lights up; left click: like the
--   list (super track + map to the zone, out of combat), Shift: watch,
--   right click: the list's menu.
--
-- Why own frames on the map canvas and not an own data provider:
--   * WorldMapFrame:AddDataProvider + AcquirePin (HereBeDragons-Pins way)
--     writes into the canvas' dataProviders / pinPools tables from addon
--     code and runs Blizzard's pin setup on addon-made pins - MapCanvas then
--     calls CheckMouseButtonPassthrough -> SetPassThroughButtons on them,
--     which is protected in combat (HBD overrides that method on its pins).
--   * Own frames (children of WorldMapFrame.ScrollContainer.Child, own pool)
--     touch no Blizzard table at all: Blizzard only gets read (canvas size,
--     canvas scale / zoom, pin frame level of world quests, map rects).
--   Scaling copies Blizzard's pin math (1 / canvas scale, a little growth
--   with zoom, global pin scale) and re-runs on the map's canvas scale /
--   size callbacks (hooksecurefunc).
-- Updates: with the list refresh (map open, coalesced); positions on zoom.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI:GetModule("WorldQuests")
if not M then return end

local T = GUI.Theme
local Num, Call = M.Num, M.Call
local ipairs, pairs, type = ipairs, pairs, type

local BASE = 22                   -- pin size before scaling
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

local free, active = {}, {}       -- own frame pool
local byQuest = {}                -- questID -> active pin
local rects = {}                  -- "zone:continent" -> { minX, maxX, minY, maxY } | false

local function DB() return M:DB() end
local function Map() return rawget(_G, "WorldMapFrame") end
local function Canvas()
    local map = Map()
    local sc = map and map.ScrollContainer
    return sc and sc.Child or nil
end

local function Accessible(obj)
    if not GUI.is122 then return true end
    return GUI.Compat.CanAccess(obj)
end

-------------------------------------------------------------------------------
-- Position on the continent
-------------------------------------------------------------------------------
local function Rect(zone, cont)
    local key = zone .. ":" .. cont
    local r = rects[key]
    if r == nil then
        local a, b, c, d = Call(C_Map.GetMapRectOnMap, zone, cont)
        a, b, c, d = Num(a), Num(b), Num(c), Num(d)
        r = (a and b and c and d and b > a and d > c) and { a, b, c, d } or false
        rects[key] = r
    end
    return r or nil
end

local function Inside01(x, y) return x and y and x > 0 and x < 1 and y > 0 and y < 1 end

local function Position(e, cont)
    -- the quest's position on its own map, converted with that map's rect on the continent
    local zm, zx, zy = M:QuestPosition(e)
    if zm and zm ~= cont then
        local r = Rect(zm, cont)
        if r then
            local x, y = r[1] + zx * (r[2] - r[1]), r[3] + zy * (r[4] - r[3])
            if Inside01(x, y) then return x, y end
        end
    end
    local x, y = Call(C_TaskQuest.GetQuestLocation, e.questID, cont)
    x, y = Num(x), Num(y)
    if Inside01(x, y) then return x, y end
    return nil
end

-------------------------------------------------------------------------------
-- Scale like Blizzard's pins (counter the canvas scale, grow a bit with zoom)
-------------------------------------------------------------------------------
local function PinScale(map)
    local cs = Num(Call(map.GetCanvasScale, map)) or 1
    if cs <= 0 then cs = 1 end
    local zp = Num(Call(map.GetCanvasZoomPercent, map)) or 0
    local gs = Num(Call(map.GetGlobalPinScale, map)) or 1
    return (1 / cs) * (1 + 0.25 * zp) * gs * (DB().pinScale or 1)
end

local function Place(p, canvas, s)
    p:SetScale(s)
    p:ClearAllPoints()
    p:SetPoint("CENTER", canvas, "TOPLEFT", (canvas:GetWidth() * p.x) / s, -(canvas:GetHeight() * p.y) / s)
end

local function PinLevel(map, canvas)
    local mgr = Call(map.GetPinFrameLevelsManager, map)
    if type(mgr) == "table" and type(mgr.GetValidFrameLevel) == "function" then
        local lvl = Num(Call(mgr.GetValidFrameLevel, mgr, "PIN_FRAME_LEVEL_WORLD_QUEST", 1))
        if lvl and lvl > 0 then return lvl end
    end
    return (canvas:GetFrameLevel() or 1) + 300
end

-------------------------------------------------------------------------------
-- Pins
-------------------------------------------------------------------------------
local function OnPinEnter(self)
    local e = self.entry
    if not e then return end
    M:ShowTooltip(self, e)
    if M.HighlightRow then M:HighlightRow(e.questID) end
end

local function OnPinLeave()
    GameTooltip:Hide()
    if M.HighlightRow then M:HighlightRow(nil) end
end

local function OnPinClick(self, button)
    local e = self.entry
    if not e then return end
    if button == "RightButton" then
        GameTooltip:Hide()
        M:RowMenu(self, e)
        return
    end
    if IsShiftKeyDown() then
        if not M:TryChatLink(e) then M:ToggleWatch(e) end
        return
    end
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    M:SuperTrack(e)
    if DB().zoomOnClick then M:ShowOnMap(e) end
end

local function NewPin(canvas)
    local p = CreateFrame("Button", nil, canvas)
    p:SetSize(BASE, BASE)
    p:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    p.ring = p:CreateTexture(nil, "BACKGROUND")
    p.ring:SetAllPoints()
    p.ring:SetTexture(GUI.Media.tex.circle)
    p.dark = p:CreateTexture(nil, "BORDER")
    p.dark:SetPoint("TOPLEFT", 2, -2)
    p.dark:SetPoint("BOTTOMRIGHT", -2, 2)
    p.dark:SetTexture(GUI.Media.tex.circle)
    p.dark:SetVertexColor(0, 0, 0, 0.9)
    p.icon = p:CreateTexture(nil, "ARTWORK")
    p.icon:SetPoint("TOPLEFT", 3, -3)
    p.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    if p.icon.SetMask then pcall(p.icon.SetMask, p.icon, MASK) end
    p.hl = p:CreateTexture(nil, "HIGHLIGHT")
    p.hl:SetPoint("TOPLEFT", -3, 3)
    p.hl:SetPoint("BOTTOMRIGHT", 3, -3)
    p.hl:SetTexture(GUI.Media.tex.circle)
    p.hl:SetBlendMode("ADD")
    p.amount = p:CreateFontString(nil, "OVERLAY")
    p.amount:SetPoint("TOP", p, "BOTTOM", 0, -1)
    p:SetScript("OnEnter", OnPinEnter)
    p:SetScript("OnLeave", OnPinLeave)
    p:SetScript("OnClick", OnPinClick)
    return p
end

local function RingColor(e, db)
    if M:IsSuperTracked(e.questID) then return T:Accent() end
    if db.timeColors then
        local r, g, b = M.TimeColor(e.minutes)
        if r then return r, g, b end
    end
    local WQ = Enum and Enum.WorldQuestQuality
    if WQ and e.quality == WQ.Epic then return 0.75, 0.4, 1 end
    if WQ and e.quality == WQ.Rare then return 0.25, 0.6, 1 end
    if e.elite then return 1, 0.82, 0 end
    return 0.8, 0.8, 0.82
end

local function Paint(p, e, db)
    local main = e.haveRewards and e.main
    if main and main.icon then
        p.icon:SetTexture(main.icon)
        p.icon:SetDesaturated(false)
    else
        p.icon:SetTexture(M.WAIT_ICON)
        p.icon:SetDesaturated(true)
    end
    p.ring:SetVertexColor(RingColor(e, db))
    local ar, ag, ab = T:Accent()
    p.hl:SetVertexColor(ar, ag, ab, 0.45)
    if db.pinAmount and main then
        T:ApplyFont(p.amount, 10, "OUTLINE")
        local text = M.AmountText(main)
        p.amount:SetText(text)
        p.amount:SetTextColor(M.RewardColor(main))
        p.amount:SetShown(text ~= "")
    else
        p.amount:Hide()
    end
end

local function Release(i)
    local p = active[i]
    active[i] = nil
    p:Hide()
    p.entry = nil
    free[#free + 1] = p
end

function M:HideContinentPins()
    for i = #active, 1, -1 do Release(i) end
    wipe(byQuest)
end

function M:ContinentPin(q)
    return q and byQuest[q] or nil
end

-- shown on continent maps only (zone maps have Blizzard's pins)
function M:ContinentPinsWanted()
    local db = self:DB()
    if not (self:IsEnabled() and db.continentPins) then return false end
    local map = Map()
    if not (map and map:IsShown()) then return false end
    local info = Call(C_Map.GetMapInfo, Num(Call(map.GetMapID, map)) or 0)
    local CONT = (Enum and Enum.UIMapType and Enum.UIMapType.Continent) or 2
    return type(info) == "table" and Num(info.mapType) == CONT or false
end

function M:UpdateContinentPins()
    local map, canvas = Map(), Canvas()
    if not (map and canvas and Accessible(canvas) and self:ContinentPinsWanted()
        and self.mode == "continent" and not self.shownMapID and self.mapID) then
        self:HideContinentPins()
        return
    end
    local db = self:DB()
    local cont = self.mapID
    local list = (db.pinFilters and self.filtered) or self.list
    local s = PinScale(map)
    local level = PinLevel(map, canvas)
    wipe(byQuest)
    local n = 0
    for _, e in ipairs(list) do
        local x, y = Position(e, cont)
        if x then
            n = n + 1
            local p = active[n]
            if not p then
                p = table.remove(free) or NewPin(canvas)
                active[n] = p
            end
            if p:GetParent() ~= canvas then p:SetParent(canvas) end
            p.entry, p.x, p.y = e, x, y
            Paint(p, e, db)
            p:SetFrameLevel(level)
            Place(p, canvas, s)
            p:Show()
            byQuest[e.questID] = p
        end
    end
    for i = #active, n + 1, -1 do Release(i) end
end

-- zoom / canvas size: scale + position only
function M:LayoutContinentPins()
    if #active == 0 then return end
    local map, canvas = Map(), Canvas()
    if not (map and canvas) then return end
    local s = PinScale(map)
    for _, p in ipairs(active) do Place(p, canvas, s) end
end

-- (called once from HookMap)
function M:HookContinentPins(map)
    local function Relayout()
        if M:IsEnabled() and #active > 0 then M:LayoutContinentPins() end
    end
    if type(map.OnCanvasScaleChanged) == "function" then hooksecurefunc(map, "OnCanvasScaleChanged", Relayout) end
    if type(map.OnCanvasSizeChanged) == "function" then hooksecurefunc(map, "OnCanvasSizeChanged", Relayout) end
end
