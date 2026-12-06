-------------------------------------------------------------------------------
-- GravityUI v2 - Extras: Flight Timer
-- Remaining time of a flight master (taxi) flight, as a small bar (Edit Mode
-- element "Flight Timer"): "Destination – 1:23".
--   * the route (start node -> destination node) is taken when a destination
--     is picked (hooksecurefunc TakeTaxiNode; the start is the map's CURRENT
--     node), the flight starts with PLAYER_CONTROL_LOST (or as soon as the
--     player is on the taxi) and ends with PLAYER_CONTROL_GAINED / leaving
--     the taxi
--   * every route's duration is learned account-wide (global.flighttimer):
--     a known route counts down, an unknown one shows the elapsed time and
--     "(learning)"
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
local pcall, type, floor, max, min, abs = pcall, type, math.floor, math.max, math.min, math.abs
local GetTime = GetTime

local TICK_KEY = "extras:flighttimer"
local TICK_INTERVAL = 0.1
local PENDING_WINDOW = 5        -- seconds a picked destination waits for the takeoff
local MISSED_LANDING = 3        -- seconds in before "not on the taxi" ends the flight
local MIN_LEARN = 5             -- shorter flights are not learned
local SAMPLE = { name = "Stormwind", left = 83, total = 140 }

GUI:RegisterGlobalDefaults("flighttimer", { routes = {} })

local FT = EX:RegisterExtra({
    key = "flightTimer",
    label = "Flight Timer",
    order = 30,
    keywords = "flight timer taxi flight master flightmaster flight path gryphon wyvern travel time remaining eta",
    defaults = {
        enabled = true,
        width = 240,
        height = 18,
        size = 12,                  -- text size
        font = "",                  -- "" = theme font
        outline = "global",         -- "global" = outlined
        useAccent = true,
        color = { 0.2, 0.6, 1, 1 },
        showBar = true,             -- false = text only
        showDestination = true,
        showTime = true,
    },
    mover = { key = "EX_FlightTimer", label = "Flight Timer", w = 240, h = 18,
              default = { "TOP", "TOP", 0, -140 } },
})

FT.flight = nil      -- { name, key, start, eta, early, seenTaxi, resumed }
FT.pending = nil     -- { name, key, clicked }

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

local function OnTaxi()
    return Plain(Call(rawget(_G, "UnitOnTaxi"), "player")) and true or false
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
    if type(num) ~= "number" then return nil end
    for i = 1, num do
        if Plain(Call(rawget(_G, "TaxiNodeGetType"), i)) == "CURRENT" then return NodeName(i) end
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
local function Routes()
    local g = GUI.db.global
    g.flighttimer = type(g.flighttimer) == "table" and g.flighttimer or {}
    if type(g.flighttimer.routes) ~= "table" then g.flighttimer.routes = {} end
    return g.flighttimer.routes
end

function FT:Learned(key)
    local r = key and Routes()[key]
    local avg = type(r) == "table" and tonumber(r.avg)
    if avg and avg > 0 then return avg end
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
    wipe(Routes())
    GUI:Print("Flight Timer: learned flight times reset.")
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
    GUI:CreateBackdrop(f)
    self.frame = f

    local fill = CreateFrame("StatusBar", nil, f)
    fill:SetMinMaxValues(0, 1)
    fill:SetValue(0)
    self.fill = fill

    local over = CreateFrame("Frame", nil, f)
    over:SetAllPoints(f)
    over:SetFrameLevel(fill:GetFrameLevel() + 2)
    local text = over:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(text, 12, "OUTLINE")   -- a font before any SetText
    text:SetPoint("LEFT", f, "LEFT", 4, 0)
    text:SetPoint("RIGHT", f, "RIGHT", -4, 0)
    text:SetJustifyH("CENTER")
    text:SetWordWrap(false)
    self.text = text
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

function FT:Layout()
    local db = self:DB()
    local w, h = db.width or 240, db.height or 18
    local f = self.frame
    f:SetSize(w, h)
    self:SetHolderSize(w, h)

    local bar = db.showBar ~= false
    if bar then
        local r, g, b = T:Color("bg")
        GUI:SetBackdropColor(f, r, g, b, 0.85)
        GUI:SetBorderSize(f, 1)
        GUI:SetBorderColor(f, T:Color("border"))
    else
        GUI:SetBackdropColor(f, 0, 0, 0, 0)
        GUI:SetBorderSize(f, 0)
    end
    local px = GUI:Pixel(f)
    self.fill:ClearAllPoints()
    self.fill:SetPoint("TOPLEFT", f, "TOPLEFT", px, -px)
    self.fill:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -px, px)
    self.fill:SetStatusBarTexture(T:Statusbar())
    self.fill:SetShown(bar)

    T:ApplyTextFont(self.text, { font = db.font, outline = db.outline }, db.size or 12, "OUTLINE")
    self.text:SetTextColor(1, 1, 1, 1)
end

-------------------------------------------------------------------------------
-- Painting
-------------------------------------------------------------------------------
-- name, seconds shown, progress 0..1 (nil = unknown), learning
function FT:SetDisplay(name, secs, progress, learning)
    local db = self:DB()
    local r, g, b, a = self:FillColor()
    if progress then
        self.fill:SetStatusBarColor(r, g, b, a)
        self.fill:SetValue(min(1, max(0, progress)))
    else
        self.fill:SetStatusBarColor(r, g, b, a * 0.35)   -- learning: dim full bar
        self.fill:SetValue(1)
    end
    local parts = {}
    if db.showDestination ~= false and name and name ~= "" then parts[#parts + 1] = name end
    if db.showTime ~= false then
        parts[#parts + 1] = FormatTime(secs) .. (learning and " (learning)" or "")
    elseif learning then
        parts[#parts + 1] = "(learning)"
    end
    self.text:SetText(table.concat(parts, " – "))
end

function FT:PaintFlight()
    local fl = self.flight
    local elapsed = GetTime() - fl.start
    if fl.eta then
        self:SetDisplay(fl.name, fl.eta - elapsed, elapsed / fl.eta, false)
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
function FT:StartFlight(p, resumed)
    self.pending = nil
    self.flight = {
        name = p and p.name or "Flight",
        key = p and p.key,
        start = GetTime(),
        eta = p and self:Learned(p.key) or nil,
        resumed = resumed,
        seenTaxi = OnTaxi(),
    }
    self:Build()
    self:Paint()
end

-- landed (or the flight ended otherwise): learn unless it was cut short
function FT:EndFlight()
    local fl = self.flight
    if not fl then return end
    self.flight = nil
    local secs = GetTime() - fl.start
    if fl.key and fl.seenTaxi and not fl.early and not fl.resumed then self:Learn(fl.key, secs) end
    self:Paint()
end

function FT:Tick()
    local fl = self.flight
    if not fl or not self.frame then
        GUI.Tick:Remove(TICK_KEY)
        return
    end
    local on = OnTaxi()
    if on then
        fl.seenTaxi = true
    elseif GetTime() - fl.start > MISSED_LANDING then
        -- the landing edge was missed (or the takeoff never happened)
        self:EndFlight()
        return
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
    FT.pending = { name = ShortName(dest), key = key, clicked = GetTime() }
    FT:WatchTakeoff()
end

local function OnEarlyLanding()
    if FT.flight then FT.flight.early = true end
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
        if p and not self.flight and GetTime() - p.clicked < PENDING_WINDOW then self:StartFlight(p) end
    elseif event == "PLAYER_CONTROL_GAINED" then
        if self.flight and not OnTaxi() then self:EndFlight() end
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
    O.Note(S, "Shows the remaining time of a flight master flight: \"Destination – 1:23\". Every route's time is "
        .. "learned on its first complete flight (account-wide); until then the elapsed time is shown with "
        .. "\"(learning)\". Flights cut short (early landing) are not learned.")
    S:Toggle("Enable Flight Timer", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    S:Toggle("Show bar", O.Get(r, "showBar"), O.Set(self, r, "showBar"), "Off: text only.")
    S:Toggle("Show destination", O.Get(r, "showDestination"), O.Set(self, r, "showDestination"))
    S:Toggle("Show time", O.Get(r, "showTime"), O.Set(self, r, "showTime"))
    S:Button(nil, "Reset learned times", function() FT:ResetLearned() end, nil,
        "Forgets every learned flight time of the account.")
    if not edit then S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end) end

    S = L:Section("Appearance")
    S:Slider("Width", 100, 500, 1, O.Get(r, "width"), O.Set(self, r, "width"))
    S:Slider("Height", 8, 40, 1, O.Get(r, "height"), O.Set(self, r, "height"))
    S:Slider("Text size", 8, 24, 1, O.Get(r, "size"), O.Set(self, r, "size"))
    S:Dropdown("Font", function() return T:FontOverrideItems() end, O.Get(r, "font"), O.Set(self, r, "font"),
        "Global font = the theme font (Global Settings > Theme).")
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, O.Get(r, "outline"), O.Set(self, r, "outline"),
        "Global outline keeps the text outlined.")
    S:Toggle("Accent color", O.Get(r, "useAccent"), O.Set(self, r, "useAccent"), "Bar in the theme accent color.")
    O.EnabledIf(S:Color("Bar color", O.CGet(r, "color"), O.CSet(self, r, "color"), true),
        function() return not r().useAccent end)
end
