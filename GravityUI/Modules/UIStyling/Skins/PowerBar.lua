-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Encounter power bar + UI widget containers
--
-- Encounter power bar (v1 "Power Bar")
--   * own flat bar (theme texture / color, value text, tooltip) for the
--     player's alternate power; Blizzard's PlayerPowerBarAlt is only faded
--     (alpha, kept at 0) - never hidden, unregistered or re-anchored
--   * position: follows Blizzard's bar (Blizzard Edit Mode "Encounter Bar")
--     or an own Edit Mode element "Encounter Power Bar"
--
-- UI widget containers (v1 "Widget ..." movers + scale)
--   UIWidgetTopCenterContainerFrame, UIWidgetBelowMinimapContainerFrame,
--   UIWidgetPowerBarContainerFrame: optional own Edit Mode element + scale.
--   * containers that belong to a Blizzard Edit Mode system (children of
--     EncounterBar or Edit Mode system frames) are never moved / scaled:
--     Blizzard's Edit Mode owns them (shown as a note in the options)
--   * moving: the container is anchored to our holder with the plain widget
--     methods (Lua overrides are never called); every Blizzard SetPoint is
--     answered by a post-hook. Protected frames only out of combat.
--   * original anchors / scale are kept in weak tables and put back on
--     restore; nothing is written onto Blizzard frames
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
local W = GUI.Widgets
if not US then return end

local U = GUI.Utils
local T = GUI.Theme

local type, ipairs, unpack, pcall, floor = type, ipairs, unpack, pcall, math.floor
local issecretvalue = issecretvalue or function() return false end

local ALT_POWER = (Enum and Enum.PowerType and Enum.PowerType.Alternate) or 10
local BAR_MOVER = "EncounterPowerBar"

local function Plain(v)
    return not issecretvalue(v) and v ~= nil
end

local function Num(v, fallback)
    if type(v) ~= "number" or issecretvalue(v) then return fallback end
    return v
end

-- plain widget methods (bypass Lua overrides and our own SetPoint post-hooks)
local probe = CreateFrame("Frame")
local RawClearAllPoints, RawSetPoint = probe.ClearAllPoints, probe.SetPoint

-------------------------------------------------------------------------------
-- Own encounter power bar
-------------------------------------------------------------------------------
local bar, barText, events
local owner = {}          -- GUI:On owner
local pbarFaded = false   -- Blizzard's bar made invisible by us
local alphaGuard = false

-- Blizzard's bar: alpha 0 while "Replace" is on, back to 1 when it is turned
-- off (own SetAlpha post-hook instead of KeepFaded, so the option can undo it)
local function FadeBlizzardBar(skin, on)
    local pbar = _G.PlayerPowerBarAlt
    if not US.Usable(pbar) then return end
    alphaGuard = true
    if on then
        skin:Fade(pbar)
        pbarFaded = true
    elseif pbarFaded then
        pbarFaded = false
        skin:Unfade(pbar)           -- Blizzard's original alpha (not a hard 1)
    end
    alphaGuard = false
end

local function BarColor(db)
    return US.ColorMode(db.barColor or "accent", db.barCustom)
end

local function BarTexture(db)
    if type(db.texture) == "string" and db.texture ~= "" then return GUI.Media:Statusbar(db.texture) end
    return US:Bar() or T:Statusbar()
end

local function ShowTooltip(self)
    if not GetUnitPowerBarStrings then return end
    local name, tip = GetUnitPowerBarStrings("player")
    if not Plain(name) then return end
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(name, 1, 1, 1)
    if Plain(tip) and tip ~= "" then GameTooltip:AddLine(tip, nil, nil, nil, true) end
    GameTooltip:Show()
end

local function BuildBar()
    if bar then return end
    bar = CreateFrame("StatusBar", "GravityUI_EncounterPowerBar", UIParent)
    bar:SetFrameStrata("MEDIUM")
    bar:SetFrameLevel(100)
    bar:SetClampedToScreen(true)
    bar:EnableMouse(true)
    bar:SetScript("OnEnter", ShowTooltip)
    bar:SetScript("OnLeave", GameTooltip_Hide)
    bar:Hide()
    barText = bar:CreateFontString(nil, "OVERLAY")
    barText:SetPoint("CENTER")
    US.own[bar] = true
    events = CreateFrame("Frame")
end

local function Holder(skin)
    local db = skin:DB()
    if not (db.replaceBar and db.barPosition == "own") then return nil end
    local h = GUI:GetMover(BAR_MOVER)
    if not h then
        h = GUI:CreateMover(BAR_MOVER, "Encounter Power Bar", Num(db.width, 250), Num(db.height, 20),
            { "TOP", "TOP", 0, -100 })
    end
    return h
end

local function LayoutBar(skin)
    local db = skin:DB()
    local w, h = Num(db.width, 250), Num(db.height, 20)
    bar:SetSize(w, h)
    bar:ClearAllPoints()
    local holder = Holder(skin)
    if holder then
        GUI:SetMoverSize(BAR_MOVER, w, h)
        bar:SetPoint("CENTER", holder, "CENTER")
    elseif US.Usable(_G.PlayerPowerBarAlt) then
        bar:SetPoint("CENTER", _G.PlayerPowerBarAlt, "CENTER")
    else
        bar:SetPoint("TOP", UIParent, "TOP", 0, -100)
    end
    if GUI:GetMover(BAR_MOVER) then
        GUI:SetMoverEnabled(BAR_MOVER, (db.replaceBar and db.barPosition == "own") and true or false)
    end
    bar:SetStatusBarTexture(BarTexture(db))
    local r, g, b = BarColor(db)
    bar:SetStatusBarColor(r, g, b, 1)
    skin:Box(bar, { kind = "window", inset = { -1, -1, -1, -1 }, accent = false, title = false, square = true })
    local p, s, f = US:FontPath(Num(db.fontSize, 11), "OUTLINE")
    pcall(barText.SetFont, barText, p, s, f)
    if not barText:GetFont() then pcall(barText.SetFont, barText, STANDARD_TEXT_FONT, s, f) end
end

local function UpdateBar(skin)
    if not bar then return end
    local db = skin:DB()
    if not (skin:IsActive() and db.replaceBar) then bar:Hide() return end
    local info = GetUnitPowerBarInfo and GetUnitPowerBarInfo("player")
    local preview = (not info) and GUI:IsUnlocked() and db.barPosition == "own"
    if not info and not preview then bar:Hide() return end

    local cur, mx, mn, name
    if info then
        cur, mx = UnitPower("player", ALT_POWER), UnitPowerMax("player", ALT_POWER)
        mn = (type(info) == "table") and Num(info.minPower, 0) or 0
        name = GetUnitPowerBarStrings and GetUnitPowerBarStrings("player")
    else
        cur, mx, mn, name = 50, 100, 0, "Encounter Power"
    end
    -- the widget methods accept secret values; Lua math only on plain numbers
    if not issecretvalue(mx) and mx == nil then mx = 1 end
    if not issecretvalue(cur) and cur == nil then cur = 0 end
    pcall(bar.SetMinMaxValues, bar, mn, mx)
    pcall(bar.SetValue, bar, cur)

    local fmt = db.textFormat or "percent"
    local label = (db.showName ~= false and Plain(name) and name ~= "") and name or nil
    barText:SetShown(fmt ~= "none")
    if fmt ~= "none" then
        if Plain(cur) and Plain(mx) and type(cur) == "number" and type(mx) == "number" then
            local pct = mx > 0 and floor(cur / mx * 100 + 0.5) or 0
            local v
            if fmt == "values" then v = ("%d / %d"):format(cur, mx)
            elseif fmt == "both" then v = ("%d / %d (%d%%)"):format(cur, mx, pct)
            else v = ("%d%%"):format(pct) end
            barText:SetText(label and (label .. ": " .. v) or v)
        else
            -- secret values: let the client format them, no math here
            if not pcall(barText.SetFormattedText, barText, "%d / %d", cur, mx) then
                barText:SetText(label or "")
            end
        end
    end
    bar:Show()
end

local function EnableEvents(skin, on)
    if not events then return end
    events:UnregisterAllEvents()
    events:SetScript("OnEvent", nil)
    if not on then return end
    events:RegisterUnitEvent("UNIT_POWER_UPDATE", "player")
    events:RegisterUnitEvent("UNIT_MAXPOWER", "player")
    events:RegisterUnitEvent("UNIT_POWER_BAR_SHOW", "player")
    events:RegisterUnitEvent("UNIT_POWER_BAR_HIDE", "player")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:SetScript("OnEvent", function(_, event, _, powerType)
        if event == "UNIT_POWER_UPDATE" and powerType ~= "ALTERNATE" then return end
        UpdateBar(skin)
    end)
end

-------------------------------------------------------------------------------
-- UI widget containers
-------------------------------------------------------------------------------
local WIDGETS = {
    { id = "topCenter",    frame = "UIWidgetTopCenterContainerFrame",    mover = "WidgetTopCenter",
      label = "Widgets: Top Center",    w = 250, h = 40, default = { "TOP", "TOP", 0, -200 } },
    { id = "belowMinimap", frame = "UIWidgetBelowMinimapContainerFrame", mover = "WidgetBelowMinimap",
      label = "Widgets: Below Minimap", w = 200, h = 40, default = { "TOPRIGHT", "TOPRIGHT", -200, -350 } },
    { id = "widgetPower",  frame = "UIWidgetPowerBarContainerFrame",     mover = "WidgetPowerBar",
      label = "Widgets: Power Bar",     w = 250, h = 40, default = { "TOP", "TOP", 0, -200 } },
}

local savedPoints = U.WeakTable()    -- container -> original anchors
local savedScale = U.WeakTable()     -- container -> original scale

local function Container(w)
    local f = _G[w.frame]
    if US.Usable(f) then return f end
    return nil
end

-- part of a Blizzard Edit Mode system: Blizzard positions it, we stay out
local function EditModeOwned(f)
    local ok, parent = pcall(f.GetParent, f)
    if ok and parent and parent == _G.EncounterBar then return true end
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

local function WantMove(skin, w, f)
    return skin:IsActive() and skin:DB()[w.id .. "Move"] and not EditModeOwned(f) and true or false
end

local function PlaceWidget(skin, w)
    local f = Container(w)
    if not f then return end
    if InCombatLockdown() and f:IsProtected() then
        GUI:RunOOC(function() PlaceWidget(skin, w) end, "uistyling-widget-" .. w.id)
        return
    end
    local db = skin:DB()
    local owned = EditModeOwned(f)
    -- position
    local move = WantMove(skin, w, f)
    if move then
        local holder = GUI:GetMover(w.mover) or GUI:CreateMover(w.mover, w.label, w.w, w.h, w.default)
        SavePoints(f)
        RawClearAllPoints(f)
        RawSetPoint(f, "TOP", holder, "TOP", 0, 0)
    else
        RestorePoints(f)
    end
    if GUI:GetMover(w.mover) then GUI:SetMoverEnabled(w.mover, move) end
    -- scale
    local scale = Num(db[w.id .. "Scale"], 1)
    if scale < 0.3 or scale > 2 then scale = 1 end
    if skin:IsActive() and not owned and math.abs(scale - 1) > 0.001 then
        if savedScale[f] == nil then savedScale[f] = Num(f:GetScale(), 1) end
        f:SetScale(scale)
    elseif savedScale[f] ~= nil then
        f:SetScale(savedScale[f])
        savedScale[f] = nil
    end
end

local function PlaceAllWidgets(skin)
    for _, w in ipairs(WIDGETS) do PlaceWidget(skin, w) end
end

-------------------------------------------------------------------------------
-- Skin
-------------------------------------------------------------------------------
US:RegisterSkin({
    key = "powerbar", label = "Encounter Power Bar", order = 60,
    desc = "Flat encounter / quest power bar; move and scale the UI widget areas.",
    group = "windows",
    default = "gravity",
    defaults = {
        replaceBar   = true,          -- own flat bar instead of Blizzard's (Blizzard's is faded)
        barPosition  = "blizzard",    -- blizzard (follows Blizzard's Encounter Bar) | own (Edit Mode element)
        width        = 250,
        height       = 20,
        texture      = "",            -- "" = global bar style
        barColor     = "accent",      -- accent | class | custom
        barCustom    = { 0, 0.64, 1, 1 },
        textFormat   = "percent",     -- percent | values | both | none
        showName     = true,
        fontSize     = 11,
        topCenterMove = false,    topCenterScale = 1,
        belowMinimapMove = false, belowMinimapScale = 1,
        widgetPowerMove = false,  widgetPowerScale = 1,
    },
    v1 = "styling.powerBar.enabled", v1Default = true,
    note = "Blizzard's own bar is only made invisible. Containers that belong to Blizzard's Edit Mode (e.g. the "
        .. "power bar widgets inside the Encounter Bar) are moved there.",

    setup = function(skin)
        BuildBar()
        GUI:On("UNLOCK_CHANGED", owner, function() if skin:IsActive() then UpdateBar(skin) end end)
        local pbar = _G.PlayerPowerBarAlt
        if US.Usable(pbar) then
            skin:SecureHook(pbar, "SetAlpha", function(f, a)
                if alphaGuard or not pbarFaded or type(a) ~= "number" or issecretvalue(a) or a <= 0 then return end
                alphaGuard = true
                f:SetAlpha(0)
                alphaGuard = false
            end, "pbar-alpha")
        end
        for _, w in ipairs(WIDGETS) do
            local f = Container(w)
            if f then
                skin:SecureHook(f, "SetPoint", function()
                    if WantMove(skin, w, f) then PlaceWidget(skin, w) end
                end, "widget-pos-" .. w.id)
            end
        end
    end,

    apply = function(skin)
        local db = skin:DB()
        FadeBlizzardBar(skin, db.replaceBar and true or false)
        LayoutBar(skin)
        EnableEvents(skin, db.replaceBar)
        UpdateBar(skin)
        PlaceAllWidgets(skin)
    end,

    restore = function(skin)
        pbarFaded = false             -- RestoreTracked puts the alpha back
        EnableEvents(skin, false)
        if bar then bar:Hide() end
        if GUI:GetMover(BAR_MOVER) then GUI:SetMoverEnabled(BAR_MOVER, false) end
        PlaceAllWidgets(skin)          -- not active any more: original anchors / scale
    end,

    options = function(L, ref, H)
        local S = L:Section("Encounter Power Bar")
        S:Toggle("Replace Blizzard's bar", H.Get(ref, "replaceBar"), H.Set(ref, "replaceBar"),
            "Flat bar for encounter / quest power. Blizzard's bar is made invisible while this is on.")
        local on = function() return ref().replaceBar end
        S:DependsOn(S:Dropdown("Position", H.Items({ { "blizzard", "Blizzard Encounter Bar (Blizzard Edit Mode)" },
                                         { "own", "Own element (GravityUI Edit Mode)" } }),
            H.Get(ref, "barPosition"), H.Set(ref, "barPosition")), on)
        S:DependsOn(S:Slider("Width", 80, 600, 1, H.Get(ref, "width"), H.Set(ref, "width"), nil, W.PX), on)
        S:DependsOn(S:Slider("Height", 6, 60, 1, H.Get(ref, "height"), H.Set(ref, "height"), nil, W.PX), on)
        S:DependsOn(S:Dropdown("Texture", function()
            local out = { { value = "", text = "Global bar style" } }
            for _, it in ipairs(GUI.Widgets:MediaItems("statusbar")) do out[#out + 1] = it end
            return out
        end, H.Get(ref, "texture"), H.Set(ref, "texture")), on)
        S:DependsOn(S:Dropdown("Bar color", H.Items({ { "accent", "Theme accent" }, { "class", "Class color" },
                                          { "custom", "Custom color" } }),
            H.Get(ref, "barColor"), H.Set(ref, "barColor")), on)
        S:DependsOn(S:Color("Custom bar color", H.CGet(ref, "barCustom"), H.CSet(ref, "barCustom"), nil, "Bar color \"Custom color\"."),
            function() return on() and ref().barColor == "custom" end)
        S:DependsOn(S:Dropdown("Text", H.Items({ { "percent", "Percent" }, { "values", "Current / max" },
                                     { "both", "Both" }, { "none", "None" } }),
            H.Get(ref, "textFormat"), H.Set(ref, "textFormat"), "Value text on the bar."), on)
        S:DependsOn(S:Toggle("Show power name", H.Get(ref, "showName"), H.Set(ref, "showName")), on)
        S:DependsOn(S:Slider("Font size", 6, 24, 1, H.Get(ref, "fontSize"), H.Set(ref, "fontSize")), on)

        S = L:Section("UI Widgets")
        H.Note(S, "Move: adds an Edit Mode element for the widget area. Areas that belong to Blizzard's Edit Mode "
            .. "are left to Blizzard.")
        for _, w in ipairs(WIDGETS) do
            local f = Container(w)
            if f and EditModeOwned(f) then
                H.Note(S, w.label .. ": part of a Blizzard Edit Mode system - move it in Blizzard's Edit Mode.")
            else
                S:Toggle(w.label .. ": move", H.Get(ref, w.id .. "Move"), H.Set(ref, w.id .. "Move"),
                    "Adds an element to the GravityUI Edit Mode; off = Blizzard's position.")
                S:Slider(w.label .. ": scale", 0.3, 2, 0.05, H.Get(ref, w.id .. "Scale"), H.Set(ref, w.id .. "Scale"),
                    "100% = Blizzard's size. Applied out of combat when the area is protected.", W.PCT)
            end
        end
        H.Note(S, "More Blizzard HUD elements (boss banner, error messages, zone text, ...): "
            .. "skin \"Blizzard Elements\".")
        S:Button(nil, "Open Edit Mode", function() if GUI.SetUnlocked then GUI:SetUnlocked(true) end end)
    end,
})

-- Edit Mode "Elements" list: own bar position + widget areas can be switched there
if US.OptionalElement then
    US:OptionalElement("powerbar", { key = BAR_MOVER, label = "Encounter Power Bar",
        desc = "Own encounter power bar at an own position (replaces Blizzard's bar; off: Blizzard's Encounter Bar position).",
        get = function(db) return db.replaceBar and db.barPosition == "own" end,
        set = function(db, on)
            if on then
                db.replaceBar = true
                db.barPosition = "own"
            else
                db.barPosition = "blizzard"
            end
        end })
    for _, w in ipairs(WIDGETS) do
        US:OptionalElement("powerbar", { key = w.mover, label = w.label,
            desc = "Blizzard's UI widget area at an own position (Encounter Power Bar > move).",
            get = function(db) return db[w.id .. "Move"] end,
            set = function(db, on) db[w.id .. "Move"] = on end })
    end
end
