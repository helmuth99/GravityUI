-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Blizzard Elements (move / scale HUD elements)
--
--   Blizzard HUD elements that Blizzard's own Edit Mode does not manage get
--   an optional GravityUI Edit Mode element + scale:
--     Boss Banner, Error Messages (UIErrorsFrame), Zone Text, Return to
--     Graveyard (GhostFrame); WoW Forever: World Refresh Timer
--     (ShardTransferImminentFrame, also given a flat look; left alone when
--     EllesmereUIBlizzardSkin positions / skins it)
--   * per element "Move with GravityUI" (default off) + scale 0.3 - 2. While
--     off there is no Edit Mode element and Blizzard's anchor / scale stay.
--   * moving: the element is anchored to our holder with the plain widget
--     methods; every Blizzard SetPoint is answered by a post-hook.
--     Protected frames only out of combat. Original anchors / scale are kept
--     in weak tables and put back on restore; nothing is written onto
--     Blizzard frames.
--   * elements that belong to Blizzard's Edit Mode (durability, vehicle
--     seats, archaeology, timer bars, loss of control, talking head, raid
--     warnings, loot, encounter bar) are listed with a note only.
--   * the UI widget areas live in the skin "Encounter Power Bar"; event
--     toasts and achievement / loot alerts in "Alerts & Toasts"; extra /
--     zone abilities in Action Bars, the objective tracker in Quest Tracker
--     and the queue status eye in Minimap (each element has one place).
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
local W = GUI.Widgets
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
    -- WoW Forever: shard transfer warning ("World refresh in 10 Minutes"), a
    -- social toast from Blizzard_SocialToast that Blizzard anchors once (its
    -- OnLoad) above ChatAlertFrame; its minimize button hangs off its left side
    { id = "shardTransfer", frame = "ShardTransferImminentFrame", mover = "BlizzShardTransfer",
      label = "World Refresh Timer", forever = true, flat = true,
      button = "ShardTransferImminentMinimizeButton",
      desc = "WoW Forever: the \"World refresh in ... Minutes\" notice.", w = 250, h = 50, point = "CENTER",
      default = { "BOTTOMLEFT", "BOTTOMLEFT", 160, 300 } },
    -- 12.2: the Calibration Chamber (training room) encounter panel, loaded on
    -- demand (Blizzard_TrainingRoom) and laid out by Blizzard's right-side
    -- managed frame container below the minimap
    { id = "trainingRoom", frame = "TrainingRoomEncounterPanel", mover = "BlizzTrainingRoom",
      label = "Calibration Chamber Panel", retail = true, addon = "Blizzard_TrainingRoom",
      desc = "The encounter timer / reset cooldowns panel in the Calibration Chamber.", w = 304, h = 159,
      point = "TOP", default = { "TOPRIGHT", "TOPRIGHT", -40, -260 } },
}

-- other addons that already position an element (read only)
local function ForeignOwner(el)
    if el.id ~= "shardTransfer" then return nil end
    if not (C_AddOns and C_AddOns.IsAddOnLoaded) then return nil end
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "EllesmereUIBlizzardSkin")
    -- that suite anchors the toast to its own Unlock Mode box and skins it
    if ok and loaded and rawget(_G, "EllesmereUI_ShardTransferAnchor") ~= nil then return "EllesmereUI" end
    return nil
end

-- offered on this client at all (Forever-only elements are left out on Retail)
local function Offered(el)
    if el.retail and GUI.isForever then return false end
    return not el.forever or GUI.isForever
end

-- Blizzard Edit Mode elements: note only (extra / zone abilities, objective
-- tracker and queue status are handled by GravityUI modules, see the note)
local EDIT_MODE = {
    "Durability", "Vehicle Seats", "Archaeology Bar", "Timer Bars (breath / fatigue)", "Loss of Control",
    "Talking Head", "Raid Warnings / Boss Emotes", "Loot Window", "Encounter Bar",
}

local SKIN
local savedPoints = U.WeakTable()    -- element frame -> original anchors
local savedScale = U.WeakTable()     -- element frame -> original scale
local tabsSet = {}                    -- mover key -> true (Edit Mode tab registered)

local function Frame(el)
    if not Offered(el) then return nil end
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
    return SKIN:IsActive() and SKIN:DB()[el.id .. "Move"] and not EditModeOwned(f) and not ForeignOwner(el)
        and true or false
end

-- flat look for elements that have none of their own (Blizzard art faded,
-- theme box and font; tracked by the kit, undone on restore)
local function Style(el)
    if not el.flat then return end
    local f = Frame(el)
    if not f or not SKIN:IsActive() or ForeignOwner(el) then return end
    SKIN:FadeNineSlice(f)
    SKIN:FadeRegions(f)
    SKIN:Box(f, { kind = "window", title = false, accent = false })
    if f.Text then SKIN:Text(f.Text) end
    local b = el.button and rawget(_G, el.button)
    if US.Usable(b) then
        SKIN:FadeNineSlice(b)
        SKIN:FadeRegions(b, { layers = { BACKGROUND = true, BORDER = true } })
        SKIN:Box(b, { kind = "control", title = false })
    end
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
    if SKIN:IsActive() and not EditModeOwned(f) and not ForeignOwner(el) and abs(scale - 1) > 0.001 then
        if savedScale[f] == nil then savedScale[f] = Num(f:GetScale(), 1) end
        RawSetScale(f, scale)
    elseif savedScale[f] ~= nil then
        RawSetScale(f, savedScale[f])
        savedScale[f] = nil
    end
end

local function PlaceAll()
    for _, el in ipairs(ELEMENTS) do
        if Offered(el) then
            Place(el)
            Style(el)
        end
    end
end

-------------------------------------------------------------------------------
-- Options (options window + Edit Mode tab of each element)
-------------------------------------------------------------------------------
ElementRows = function(S, ref, H, el)
    if not Offered(el) then return end
    local f = Frame(el)
    -- (load-on-demand elements: switchable before Blizzard loads them)
    if not f and not el.addon then
        H.Note(S, el.label .. ": not available on this client.")
        return
    end
    local owner = ForeignOwner(el)
    if owner then
        H.Note(S, el.label .. ": positioned and styled by " .. owner .. " (its Unlock Mode) - left to it.")
        return
    end
    if f and EditModeOwned(f) then
        H.Note(S, el.label .. ": part of Blizzard's Edit Mode - use Blizzard's Edit Mode.")
        return
    end
    S:Toggle(el.label .. ": move with GravityUI", H.Get(ref, el.id .. "Move"), H.Set(ref, el.id .. "Move"),
        el.desc .. " Adds an element to the GravityUI Edit Mode; off = Blizzard's position.")
    S:Slider(el.label .. ": scale", 0.3, 2, 0.05, H.Get(ref, el.id .. "Scale"), H.Set(ref, el.id .. "Scale"),
        "100% = Blizzard's size. Applied out of combat when the element is protected.", W.PCT)
end

local defaults = {}
for _, el in ipairs(ELEMENTS) do
    if Offered(el) then
        defaults[el.id .. "Move"] = false
        defaults[el.id .. "Scale"] = 1
    end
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
        local hooked = {}
        local function HookElement(el)
            local f = Frame(el)
            if not f or hooked[el.id] then return false end
            hooked[el.id] = true
            skin:SecureHook(f, "SetPoint", function()
                if WantMove(el, f) then Place(el) end
            end, "element-pos-" .. el.id)
            if el.flat then
                skin:HookScript(f, "OnShow", function() Style(el) end, "element-style-" .. el.id)
            end
            return true
        end
        local late = false
        for _, el in ipairs(ELEMENTS) do
            if not HookElement(el) and el.addon and Offered(el) then late = true end
        end
        -- load-on-demand elements (e.g. the Calibration Chamber panel): hooked
        -- and placed when their Blizzard addon loads
        if late then
            GUI:On("UISTYLING_ADDON_LOADED", ELEMENTS, function()
                for _, el in ipairs(ELEMENTS) do
                    if el.addon and Offered(el) and HookElement(el) and skin:IsActive() then
                        Place(el)
                        Style(el)
                    end
                end
            end)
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
            .. "see \"Encounter Power Bar\". Loot rolls: see \"Loot Rolls\". Extra & Zone Abilities: Action Bars "
            .. "(GravityUI Edit Mode). Objective tracker: Quest Tracker. Queue status (eye): Minimap.")
        S:Button(nil, "Open Edit Mode", function() if GUI.SetUnlocked then GUI:SetUnlocked(true) end end)
        S = L:Section("Blizzard Edit Mode")
        H.Note(S, "These belong to Blizzard's Edit Mode (Esc > Edit Mode) and are moved / sized there: "
            .. table.concat(EDIT_MODE, ", ") .. ".")
    end,
})

-- Edit Mode "Elements" list: "move with GravityUI" per element can be switched there
if US.OptionalElement then
    for _, el in ipairs(ELEMENTS) do
        if Offered(el) then
            US:OptionalElement("blizzelements", { key = el.mover, label = el.label,
                desc = el.desc .. " (Blizzard Elements > move with GravityUI)",
                get = function(db) return db[el.id .. "Move"] end,
                set = function(db, on) db[el.id .. "Move"] = on end })
        end
    end
end
