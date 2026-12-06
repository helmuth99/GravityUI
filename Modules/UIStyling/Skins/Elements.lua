-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Blizzard Elements (move / scale HUD elements)
--
--   Blizzard HUD elements that Blizzard's own Edit Mode does not manage get
--   an optional GravityUI Edit Mode element + scale:
--     Boss Banner, Error Messages (UIErrorsFrame), Zone Text, Return to
--     Graveyard (GhostFrame)
--   * per element "Move with GravityUI" (default off) + scale 0.3 - 2. While
--     off there is no Edit Mode element and Blizzard's anchor / scale stay.
--   * moving: the element is anchored to our holder with the plain widget
--     methods; every Blizzard SetPoint is answered by a post-hook.
--     Protected frames only out of combat. Original anchors / scale are kept
--     in weak tables and put back on restore; nothing is written onto
--     Blizzard frames.
--   * elements that belong to Blizzard's Edit Mode (durability, vehicle
--     seats, archaeology, timer bars, loss of control, talking head, raid
--     warnings, extra / zone abilities, loot, encounter bar, objective
--     tracker, queue status) are listed with a note only.
--   * the UI widget areas live in the skin "Encounter Power Bar"; event
--     toasts and achievement / loot alerts in "Alerts & Toasts" (no element
--     is moved by two places).
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils

local type, ipairs, unpack, pcall, abs = type, ipairs, unpack, pcall, math.abs
local issecretvalue = issecretvalue or function() return false end

local function Num(v, fallback)
    if type(v) ~= "number" or issecretvalue(v) then return fallback end
    return v
end

-- plain widget methods (bypass Lua overrides and our own SetPoint post-hooks)
local probe = CreateFrame("Frame")
local RawClearAllPoints, RawSetPoint, RawSetScale = probe.ClearAllPoints, probe.SetPoint, probe.SetScale

-- point = the element's point that sits on the same point of the holder
local ELEMENTS = {
    { id = "bossBanner",  frame = "BossBanner",            mover = "BlizzBossBanner",  label = "Boss Banner",
      desc = "Boss kill / loot banner.", w = 400, h = 110, point = "TOP", default = { "TOP", "TOP", 0, -120 } },
    { id = "errors",      frame = "UIErrorsFrame",         mover = "BlizzErrors",      label = "Error Messages",
      desc = "Red error / info messages in the upper screen.", w = 512, h = 60, point = "TOP",
      default = { "TOP", "TOP", 0, -122 } },
    { id = "zoneText",    frame = "ZoneTextFrame",         mover = "BlizzZoneText",    label = "Zone Text",
      desc = "Zone / sub zone / PvP text when entering an area.", w = 420, h = 90, point = "CENTER",
      default = { "TOP", "TOP", 0, -128 } },
    { id = "ghost",       frame = "GhostFrame",            mover = "BlizzGhost",       label = "Return to Graveyard",
      desc = "The \"Return to Graveyard\" button while dead.", w = 180, h = 46, point = "TOP",
      default = { "TOP", "TOP", 0, -100 } },
}

-- Blizzard Edit Mode elements: note only
local EDIT_MODE = {
    "Durability", "Vehicle Seats", "Archaeology Bar", "Timer Bars (breath / fatigue)", "Loss of Control",
    "Talking Head", "Raid Warnings / Boss Emotes", "Extra & Zone Abilities", "Loot Window", "Encounter Bar",
    "Objective Tracker", "Queue Status (eye)",
}

local SKIN
local savedPoints = U.WeakTable()    -- element frame -> original anchors
local savedScale = U.WeakTable()     -- element frame -> original scale
local tabsSet = {}                    -- mover key -> true (Edit Mode tab registered)

local function Frame(el)
    local f = rawget(_G, el.frame)
    if US.Usable(f) then return f end
    return nil
end

-- part of a Blizzard Edit Mode system (other clients / later patches)
local function EditModeOwned(f)
    return f.system ~= nil or f.systemInfo ~= nil
end

local function SavePoints(f)
    if savedPoints[f] then return end
    local pts = {}
    for i = 1, f:GetNumPoints() do pts[i] = { f:GetPoint(i) } end
    savedPoints[f] = pts
end

local function RestorePoints(f)
    local pts = savedPoints[f]
    if not pts then return end
    savedPoints[f] = nil
    RawClearAllPoints(f)
    for _, p in ipairs(pts) do
        local point, rel, relPoint, x, y = unpack(p)
        RawSetPoint(f, point, rel or UIParent, relPoint, x or 0, y or 0)
    end
end

local function Scale(db, el)
    local s = Num(db[el.id .. "Scale"], 1)
    if s < 0.3 or s > 2 then s = 1 end
    return s
end

local function WantMove(el, f)
    return SKIN:IsActive() and SKIN:DB()[el.id .. "Move"] and not EditModeOwned(f) and true or false
end

local ElementRows   -- forward (options builder)

local function EditTabs(el)
    return {
        { key = "element", label = "Element", build = function(content, width)
            local L = GUI.Widgets:Layout(content, width)
            local OH = US.OptionHelpers
            if not OH then return L end
            local function RS()
                US:UpdateSkin(SKIN)
                if GUI.NotifySettingsChanged then GUI:NotifySettingsChanged() end
            end
            local H = { Get = OH.Get, Set = function(r, k, after) return OH.Set(r, k, after or RS) end,
                        CGet = OH.CGet, CSet = function(r, k, after) return OH.CSet(r, k, after or RS) end,
                        Note = OH.Note, Items = OH.Items, Refresh = RS }
            local S = L:Section(el.label)
            ElementRows(S, function() return SKIN:DB() end, H, el)
            return L
        end },
    }
end

local function Place(el)
    local f = Frame(el)
    if not f then return end
    if InCombatLockdown() and f:IsProtected() then
        GUI:RunOOC(function() Place(el) end, "uistyling-element-" .. el.id)
        return
    end
    local db = SKIN:DB()
    local move = WantMove(el, f)
    if move then
        local holder = GUI:GetMover(el.mover) or GUI:CreateMover(el.mover, el.label, el.w, el.h, el.default)
        if not tabsSet[el.mover] and GUI.SetMoverSettings then
            tabsSet[el.mover] = true
            GUI:SetMoverSettings(el.mover, EditTabs(el))
        end
        SavePoints(f)
        RawClearAllPoints(f)
        RawSetPoint(f, el.point, holder, el.point, 0, 0)
    else
        RestorePoints(f)
    end
    if GUI:GetMover(el.mover) then GUI:SetMoverEnabled(el.mover, move) end
    -- scale (only when moved or explicitly changed; Blizzard Edit Mode systems never)
    local scale = Scale(db, el)
    if SKIN:IsActive() and not EditModeOwned(f) and abs(scale - 1) > 0.001 then
        if savedScale[f] == nil then savedScale[f] = Num(f:GetScale(), 1) end
        RawSetScale(f, scale)
    elseif savedScale[f] ~= nil then
        RawSetScale(f, savedScale[f])
        savedScale[f] = nil
    end
end

local function PlaceAll()
    for _, el in ipairs(ELEMENTS) do Place(el) end
end

-------------------------------------------------------------------------------
-- Options (options window + Edit Mode tab of each element)
-------------------------------------------------------------------------------
ElementRows = function(S, ref, H, el)
    local f = Frame(el)
    if not f then
        H.Note(S, el.label .. ": not available on this client.")
        return
    end
    if EditModeOwned(f) then
        H.Note(S, el.label .. ": part of Blizzard's Edit Mode - use Blizzard's Edit Mode.")
        return
    end
    S:Toggle(el.label .. ": move with GravityUI", H.Get(ref, el.id .. "Move"), H.Set(ref, el.id .. "Move"),
        el.desc .. " Adds an element to the GravityUI Edit Mode; off = Blizzard's position.")
    S:Slider(el.label .. ": scale", 0.3, 2, 0.05, H.Get(ref, el.id .. "Scale"), H.Set(ref, el.id .. "Scale"),
        "1 = Blizzard's size. Applied out of combat when the element is protected.", "%.2f")
end

local defaults = {}
for _, el in ipairs(ELEMENTS) do
    defaults[el.id .. "Move"] = false
    defaults[el.id .. "Scale"] = 1
end

SKIN = US:RegisterSkin({
    key = "blizzelements", label = "Blizzard Elements", order = 62,
    desc = "Move and scale Blizzard HUD elements that Blizzard's Edit Mode does not handle (Edit Mode elements).",
    group = "windows",
    default = "gravity",
    noOverride = true,
    defaults = defaults,
    note = "Off: Blizzard's position and size. Moved elements get an element in the GravityUI Edit Mode "
        .. "(position per profile).",

    setup = function(skin)
        for _, el in ipairs(ELEMENTS) do
            local f = Frame(el)
            if f then
                skin:SecureHook(f, "SetPoint", function()
                    if WantMove(el, f) then Place(el) end
                end, "element-pos-" .. el.id)
            end
        end
    end,

    apply = function()
        PlaceAll()
    end,

    restore = function()
        PlaceAll()          -- not active any more: original anchors / scale
    end,

    options = function(L, ref, H)
        local S = L:Section("Elements")
        for _, el in ipairs(ELEMENTS) do ElementRows(S, ref, H, el) end
        H.Note(S, "Event toasts and achievement / loot alerts: see \"Alerts & Toasts\". UI widget areas: "
            .. "see \"Encounter Power Bar\". Loot rolls: see \"Loot\".")
        S:Button(nil, "Open Edit Mode", function() if GUI.SetUnlocked then GUI:SetUnlocked(true) end end)
        S = L:Section("Blizzard Edit Mode")
        H.Note(S, "These belong to Blizzard's Edit Mode (Esc > Edit Mode) and are moved / sized there: "
            .. table.concat(EDIT_MODE, ", ") .. ".")
    end,
})

-- Edit Mode "Elements" list: "move with GravityUI" per element can be switched there
if US.OptionalElement then
    for _, el in ipairs(ELEMENTS) do
        US:OptionalElement("blizzelements", { key = el.mover, label = el.label,
            desc = el.desc .. " (Blizzard Elements > move with GravityUI)",
            get = function(db) return db[el.id .. "Move"] end,
            set = function(db, on) db[el.id .. "Move"] = on end })
    end
end
