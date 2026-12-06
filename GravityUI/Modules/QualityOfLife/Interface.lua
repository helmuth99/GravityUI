-------------------------------------------------------------------------------
-- GravityUI - Quality of Life: interface helpers
--   preyBar     progress bar of the active Prey hunt (Midnight)
--   mapCoords   player / cursor coordinates on the world map
--   durability  low durability warning (movable Edit Mode element)
-------------------------------------------------------------------------------
local _, GUI = ...
local Q = GUI:GetModule("QualityOfLife")
local DB = Q.DB
local T = GUI.Theme

local function On(active, key)
    return active and DB()[key] and true or false
end

-------------------------------------------------------------------------------
-- Prey hunt progress (v1 "Widget Power"): a bar for the active Prey hunt,
-- below Blizzard's prey widget or at an own Edit Mode position. Event
-- driven, plus a slow ticker only while a hunt is running (progress can
-- change without an event). Not on WoW Forever (no Prey hunts there).
-------------------------------------------------------------------------------
local Prey = Q:Feature("preyBar", {})
local preyBar, preyTicker
local PREY_WIDGET_TYPE = 31   -- Enum.UIWidgetVisualizationType.PreyHuntProgress

local function PreyQuest()
    local QL = C_QuestLog
    local id = QL and QL.GetActivePreyQuest and QL.GetActivePreyQuest()
    if not id or id == 0 or Q.Secret(id) then return nil end
    return id
end

local function PreyWidgetPercent()
    local WM = C_UIWidgetManager
    if not (WM and WM.GetAllWidgetsBySetID and WM.GetPreyHuntProgressWidgetVisualizationInfo) then return nil end
    local wtype = (Enum and Enum.UIWidgetVisualizationType and Enum.UIWidgetVisualizationType.PreyHuntProgress) or PREY_WIDGET_TYPE
    for _, getter in ipairs({ "GetPowerBarWidgetSetID", "GetTopCenterWidgetSetID", "GetObjectiveTrackerWidgetSetID" }) do
        local setID = WM[getter] and WM[getter]()
        for _, w in ipairs(setID and WM.GetAllWidgetsBySetID(setID) or {}) do
            if w.widgetType == wtype then
                local info = WM.GetPreyHuntProgressWidgetVisualizationInfo(w.widgetID)
                if info and info.shownState == 1 then
                    local pct = info.progressPercentage or info.progressPercent
                    if type(pct) == "number" and not Q.Secret(pct) then return pct end
                    local stage = info.progressState
                    if type(stage) == "number" and not Q.Secret(stage) then return math.min(100, stage * 33.4) end
                end
            end
        end
    end
    return nil
end

local function PreyPercent(questID)
    if C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(questID) then return 100 end
    if GetQuestProgressBarPercent then
        local p = GetQuestProgressBarPercent(questID)
        if type(p) == "number" and not Q.Secret(p) and p > 0 then return p end
    end
    local w = PreyWidgetPercent()
    if w then return w end
    local objectives = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(questID)
    local have, need = 0, 0
    for _, o in ipairs(objectives or {}) do
        local f, r = tonumber(o.numFulfilled), tonumber(o.numRequired)
        if f and r and r > 0 then
            have, need = have + math.min(f, r), need + r
        elseif o.finished ~= nil then
            have, need = have + (o.finished and 1 or 0), need + 1
        end
    end
    if need > 0 then return have / need * 100 end
    return nil
end

-------------------------------------------------------------------------------
-- The bar: below Blizzard's prey widget (default) or at an own position
-- (Edit Mode element "Prey Hunt Bar", mover QoL_PreyBar). Size, title,
-- font (per-text override chain) and color live in preyBarStyle.
-------------------------------------------------------------------------------
local PREY_MOVER = "QoL_PreyBar"
local preyHolder, preyW, preyH

local function PreyStyle()
    local s = DB().preyBarStyle
    return type(s) == "table" and s or {}
end

local function OwnPosition()
    return PreyStyle().position == "own"
end

local function PreyColor()
    local s = PreyStyle()
    if s.color == "custom" and type(s.customColor) == "table" then
        local c = s.customColor
        return c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1
    end
    local r, g, b = T:Accent()
    return r, g, b, 1
end

local function StylePreyBar(b)
    local s = PreyStyle()
    local w = math.max(40, tonumber(s.width) or 160)
    local h = math.max(4, tonumber(s.height) or 14)
    local size = math.max(6, tonumber(s.size) or 10)
    b:SetSize(w, h)
    b:SetStatusBarTexture(T:Statusbar())
    b:SetStatusBarColor(PreyColor())
    GUI:SetBackdropColor(b, 0, 0, 0, 0.6)
    GUI:SetBorderColor(b, 0, 0, 0, 1)
    T:ApplyTextFont(b.title, s, size + 1, "OUTLINE")
    T:ApplyTextFont(b.value, s, size, "OUTLINE")
    b.title:SetShown(s.title ~= false)
    if preyHolder and (w ~= preyW or h ~= preyH) then
        preyW, preyH = w, h
        GUI:SetMoverSize(PREY_MOVER, w, h)
    end
end

local function EnsurePreyMover()
    if preyHolder then return preyHolder end
    preyHolder = GUI:CreateMover(PREY_MOVER, "Prey Hunt Bar", 160, 14, { "TOP", "TOP", 0, -150 })
    GUI:SetMoverEnabled(PREY_MOVER, false)
    if Q.PreyEditTabs then GUI:SetMoverSettings(PREY_MOVER, Q.PreyEditTabs()) end
    if preyBar then GUI:SetMoverContent(PREY_MOVER, preyBar) end
    return preyHolder
end

local function BuildPreyBar()
    if preyBar then return preyBar end
    local b = CreateFrame("StatusBar", nil, UIParent)
    b:SetSize(160, 14)
    b:SetMinMaxValues(0, 100)
    GUI:CreateBackdrop(b)
    b.title = b:CreateFontString(nil, "OVERLAY")
    b.title:SetPoint("BOTTOM", b, "TOP", 0, 3)
    b.value = b:CreateFontString(nil, "OVERLAY")
    b.value:SetPoint("CENTER")
    T:Bind(b, StylePreyBar, "style")
    b:Hide()
    preyBar = b
    if preyHolder then GUI:SetMoverContent(PREY_MOVER, b) end
    return b
end

-- places the bar; false = no place to show it right now
local function PlacePreyBar(b, preview)
    local anchor = _G.UIWidgetPowerBarContainerFrame
    b:ClearAllPoints()
    if OwnPosition() then
        b:SetPoint("CENTER", EnsurePreyMover(), "CENTER", 0, 0)
        return true
    end
    if anchor and anchor:IsShown() then
        b:SetPoint("TOP", anchor, "BOTTOM", 0, -16)
        return true
    end
    if preview then
        -- Edit Mode sample while Blizzard's widget is not on screen
        b:SetPoint("CENTER", EnsurePreyMover(), "CENTER", 0, 0)
        return true
    end
    return false
end

local function ShowPrey(title, pct, preview)
    local b = BuildPreyBar()
    if not PlacePreyBar(b, preview) then
        b:Hide()
        return
    end
    StylePreyBar(b)
    b.title:SetText(title)
    b:SetValue(pct)
    b.value:SetFormattedText("%d%%", math.floor(pct + 0.5))
    b:Show()
end

local function UpdatePrey()
    local on = Q:IsEnabled() and DB().preyBar and not GUI.isForever
    if on then
        EnsurePreyMover()
        GUI:SetMoverEnabled(PREY_MOVER, OwnPosition())
    elseif preyHolder then
        GUI:SetMoverEnabled(PREY_MOVER, false)
    end
    local qid = on and C_QuestLog and PreyQuest()
    if not qid then
        if preyTicker then preyTicker:Cancel() preyTicker = nil end
        if on and GUI:IsUnlocked() and not GUI:IsMoverFiltered(PREY_MOVER) then
            ShowPrey("Prey (preview)", 65, true)
        elseif preyBar then
            preyBar:Hide()
        end
        return
    end
    if not preyTicker then preyTicker = C_Timer.NewTicker(1, UpdatePrey) end
    local pct = PreyPercent(qid)
    if not pct then
        if GUI:IsUnlocked() and not GUI:IsMoverFiltered(PREY_MOVER) then
            ShowPrey("Prey (preview)", 65, true)
        elseif preyBar then
            preyBar:Hide()
        end
        return
    end
    local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(qid)
    if type(title) == "table" then title = title.title end
    if type(title) == "string" and not Q.Secret(title) then
        title = title:match("^%s*[Pp]rey:%s*(.-)%s*$") or title
    else
        title = "Prey"
    end
    ShowPrey(title, pct, GUI:IsUnlocked())
end

-- one delayed update per burst of events; while a hunt runs the ticker
-- covers progress, so the frequent quest log / widget events are skipped
local preyPending = false
local function PreyPendingUpdate()
    preyPending = false
    UpdatePrey()
end

local function OnPreyEvent(_, event, widgetInfo)
    if event == "QUEST_LOG_UPDATE" or event == "UPDATE_UI_WIDGET" then
        if preyTicker then return end
        if event == "UPDATE_UI_WIDGET" then
            if type(widgetInfo) ~= "table" or Q.Secret(widgetInfo) then return end
            local wt = widgetInfo.widgetType
            local want = (Enum and Enum.UIWidgetVisualizationType and Enum.UIWidgetVisualizationType.PreyHuntProgress) or PREY_WIDGET_TYPE
            if wt == nil or Q.Secret(wt) or wt ~= want then return end
        end
    end
    if preyPending then return end
    preyPending = true
    C_Timer.After(0.1, PreyPendingUpdate)
end

function Prey:Update(active)
    local on = On(active, "preyBar") and not GUI.isForever
    Q.Events(self, on, OnPreyEvent,
        "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "UPDATE_UI_WIDGET", "PLAYER_ENTERING_WORLD")
    UpdatePrey()
end

-- Edit Mode on/off, element filter, theme: preview / restyle
local function PreyRefresh()
    if preyBar or (Q:IsEnabled() and DB().preyBar) then UpdatePrey() end
end
GUI:On("UNLOCK_CHANGED", Prey, PreyRefresh)
GUI:On("EDITMODE_FILTER_CHANGED", Prey, PreyRefresh)

-- options: re-apply after a style / position setting changed
function Q:RefreshPreyBar()
    UpdatePrey()
end

-------------------------------------------------------------------------------
-- World map coordinates (player and cursor). Player positions are not
-- available inside instances; the text then shows "--".
-------------------------------------------------------------------------------
local Coords = Q:Feature("mapCoords", {})
local coordFrame

local function Fmt(x, y)
    if not x or not y or Q.Secret(x) or Q.Secret(y) then return "--" end
    return ("%.1f, %.1f"):format(x * 100, y * 100)
end

local function BuildCoords()
    if coordFrame or not WorldMapFrame then return coordFrame end
    local host = WorldMapFrame.ScrollContainer or WorldMapFrame
    local f = CreateFrame("Frame", nil, WorldMapFrame)
    f:SetSize(300, 18)
    f:SetPoint("BOTTOM", host, "BOTTOM", 0, 6)
    f:SetFrameLevel((host:GetFrameLevel() or 1) + 20)
    f.text = f:CreateFontString(nil, "OVERLAY")
    f.text:SetPoint("CENTER")
    T:Bind(f.text, function(fs, th) th:ApplyFont(fs, 12, "OUTLINE") end, "font")
    local elapsed = 0
    f:SetScript("OnUpdate", function(self, dt)
        elapsed = elapsed + dt
        if elapsed < 0.1 then return end
        elapsed = 0
        local px, py
        local MP = C_Map
        local mapID = MP and MP.GetBestMapForUnit and MP.GetBestMapForUnit("player")
        if mapID and MP.GetPlayerMapPosition then
            local pos = MP.GetPlayerMapPosition(mapID, "player")
            if pos and pos.GetXY then px, py = pos:GetXY() end
        end
        local cx, cy
        if host.IsMouseOver and host:IsMouseOver() and host.GetNormalizedCursorPosition then
            cx, cy = host:GetNormalizedCursorPosition()
            if cx and (cx < 0 or cx > 1 or cy < 0 or cy > 1) then cx, cy = nil, nil end
        end
        local accent = T:AccentHex()
        self.text:SetText(("|cff%sPlayer|r %s     |cff%sCursor|r %s"):format(accent, Fmt(px, py), accent, Fmt(cx, cy)))
    end)
    coordFrame = f
    return f
end

function Coords:Update(active)
    local on = On(active, "mapCoords")
    if on then
        Q.WhenLoaded("Blizzard_WorldMap", function()
            local f = BuildCoords()
            if f then f:SetShown(Q:IsEnabled() and DB().mapCoords) end
        end)
    elseif coordFrame then
        coordFrame:Hide()
    end
end

-------------------------------------------------------------------------------
-- Low durability warning (at or below the threshold; out of combat unless
-- "also in combat"). Own Edit Mode element "Low Durability Warning": the
-- text is a child of the mover holder, font from the per-text override
-- chain (durabilityText.font / outline / size), label in durabilityText.color.
-------------------------------------------------------------------------------
local Dura = Q:Feature("durability", {})
local DURA_MOVER = "QoL_Durability"
local duraHolder, duraText, duraW, duraH
local duraPreviewUntil = 0

local function LowestDurability()
    if not GetInventoryItemDurability then return nil end
    local low
    for slot = 1, 19 do
        local cur, max = GetInventoryItemDurability(slot)
        if cur and max and not Q.Secret(cur) and not Q.Secret(max) and max > 0 then
            local pct = cur / max * 100
            if not low or pct < low then low = pct end
        end
    end
    return low
end

local function DuraCfg()
    local c = DB().durabilityText
    return type(c) == "table" and c or {}
end

local function BuildDura()
    if duraText then return duraText end
    duraHolder = GUI:CreateMover(DURA_MOVER, "Low Durability Warning", 320, 28, { "TOP", "TOP", 0, -170 })
    GUI:SetMoverEnabled(DURA_MOVER, false)
    local f = CreateFrame("Frame", nil, duraHolder)
    f:SetAllPoints(duraHolder)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(false)
    local fs = f:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(fs, 18, "OUTLINE")
    fs:SetPoint("CENTER")
    fs:SetWordWrap(false)
    f.text = fs
    f:Hide()
    duraText = f
    return f
end

local function ShowDura(pct)
    local cfg = DuraCfg()
    local fs = duraText.text
    T:ApplyTextFont(fs, cfg, cfg.size or 18, "OUTLINE")
    local c = type(cfg.color) == "table" and cfg.color or { 1, 0.31, 0.31, 1 }
    fs:SetTextColor(1, 1, 1, c[4] or 1)
    fs:SetFormattedText("|cff%02x%02x%02xLow durability:|r %d%%  -  repair soon",
        math.floor((c[1] or 1) * 255 + 0.5), math.floor((c[2] or 0.31) * 255 + 0.5), math.floor((c[3] or 0.31) * 255 + 0.5),
        math.floor(pct + 0.5))
    local w = math.max(80, math.ceil((fs:GetUnboundedStringWidth() or 300) + 16))
    local h = math.max(16, math.ceil((fs:GetStringHeight() or 18) + 8))
    if w ~= duraW or h ~= duraH then
        duraW, duraH = w, h
        GUI:SetMoverSize(DURA_MOVER, w, h)
    end
    duraText:Show()
end

local function UpdateDurability()
    local db = DB()
    local on = Q:IsEnabled() and db.durability and true or false
    if not on then
        if duraText then
            duraText:Hide()
            GUI:SetMoverEnabled(DURA_MOVER, false)
        end
        return
    end
    BuildDura()
    GUI:SetMoverEnabled(DURA_MOVER, true)
    local threshold = db.durabilityThreshold or 25
    if GUI:IsUnlocked() then
        -- Edit Mode: a sample (unless the element is filtered out)
        if GUI:IsMoverFiltered(DURA_MOVER) then duraText:Hide() else ShowDura(math.min(threshold, 20)) end
        return
    end
    if GetTime() < duraPreviewUntil then
        ShowDura(math.min(threshold, 20))
        return
    end
    local low = (db.durabilityCombat or not InCombatLockdown()) and LowestDurability()
    if low and low <= threshold then
        ShowDura(low)
    else
        duraText:Hide()
    end
end

function Dura:Update(active)
    local on = On(active, "durability")
    Q.Events(self, on, function() C_Timer.After(0.2, UpdateDurability) end,
        "UPDATE_INVENTORY_DURABILITY", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD", "MERCHANT_CLOSED")
    UpdateDurability()
end

-- Edit Mode / theme changes: sample, filter, font
local function DuraRefresh()
    if duraText or (Q:IsEnabled() and DB().durability) then UpdateDurability() end
end
GUI:On("UNLOCK_CHANGED", Dura, DuraRefresh)
GUI:On("EDITMODE_FILTER_CHANGED", Dura, DuraRefresh)
GUI:On("THEME_CHANGED", Dura, DuraRefresh)

-- options: re-evaluate after a setting changed
function Q:RefreshDurability()
    UpdateDurability()
end

-- options preview: the warning for 5 seconds
function Q:PreviewDurability()
    if not (self:IsEnabled() and DB().durability) then
        self:Print("Turn on \"Low durability warning\" first.")
        return
    end
    duraPreviewUntil = GetTime() + 5
    UpdateDurability()
    C_Timer.After(5.05, UpdateDurability)
end
