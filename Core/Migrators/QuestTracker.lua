-------------------------------------------------------------------------------
-- GravityUI - Migration: Quest Tracker
--
--   v1         : styling.objectives ("UI Styling > Objective Tracker").
--                v1 owned the tracker, so its converter runs second and wins
--                (v1 stores only changed values; its defaults are merged in
--                first). The instance autohide of v1 (uiimprovements.
--                hideObjectiveTracker*) belongs to Quality of Life and is
--                converted by that migrator.
--   legacy_eui : the suite's quest tracker module (its profile copy,
--                section questTracker); its defaults
--                only count while that addon actually ran. Its Unlock Mode
--                position becomes the Quest Tracker mover.
--
-- Only the "questtracker" section and the QuestTracker mover are written:
-- the generic single-module import replaces whole sections, so settings of
-- other modules (Quality of Life quest automation / instance autohide) are
-- reported as hints instead.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H

local SRC = "EllesmereUIQuestTracker"
local R = "questtracker"
local MOVER = "QuestTracker"

local function Bool(v) return v and true or false end
local function RGB(c) return H.Color(c) end

-------------------------------------------------------------------------------
-- v1
-------------------------------------------------------------------------------
-- v1 defaults of every key read here (taken from the v1 source)
local V1 = {
    objectiveTrackerSkinning = true, modernSkinning = true, autoHideWhenEmpty = true, hideMasterHeader = true,
    showQuestIcons = true, poiIconScale = 0.75,
    headerColorType = "accent", customHeaderColor = { 1, 1, 1, 1 },
    lineColorType = "accent", customLineColor = { 0.047, 0.824, 0.624, 1 },
    dividerThickness = 2, dividerSpacing = 3,
    customTitleColor = { 1.0, 0.910, 0.471, 1 }, customFocusColor = { 0.871, 0.251, 1.0, 1 },
    customCompletedColor = { 0.251, 1.0, 0.349, 1 }, customObjectiveColor = { 0.720, 0.720, 0.720, 1 },
    headerFontSize = 14, titleFontSize = 14, objectiveFontSize = 12,
    width = 262, height = 410,
    backgroundOpacity = 0.8, disableThemeColorForBackground = false, customBackgroundColor = { 0, 0.5, 1, 1 },
    disableThemeColorForHeaderFont = false, customHeaderFontColor = { 1, 1, 1, 1 },
}
local COLOR_MODES = { accent = "accent", class = "class", custom = "custom" }

-- keys of an older v1 version, no longer read by v1 itself
local V1_LEGACY = {
    "enabled", "modernStyle", "moduleFontSize", "textFontSize", "moduleColor", "titleColor", "textColor",
    "customColor", "colorfulProgress", "useThemeColorForTitles", "disableThemeColorForObjectives", "hideBorder",
}

local function FromV1(v1, out, ctx)
    local styling = type(v1.styling) == "table" and v1.styling or {}
    local raw = type(styling.objectives) == "table" and styling.objectives or {}
    local s = H.V1(raw, V1)
    local qt = H.Section(out, R)

    if not s.objectiveTrackerSkinning then
        -- v1 left the tracker alone: so does v2 (module off)
        H.Section(out, "modules").QuestTracker = false
        ctx:Mapped(R, "styling.objectives.objectiveTrackerSkinning = false", "modules.QuestTracker = false")
        return
    end
    qt.skin = true
    -- v1 never moved the tracker: keep a mover position taken over from the suite
    if qt.move == nil then qt.move = false end
    ctx:Mapped(R, "styling.objectives.objectiveTrackerSkinning", "questtracker.skin (position stays with Blizzard's Edit Mode, like v1)")

    local modern = s.modernSkinning ~= false
    qt.hideMainHeader = modern and Bool(s.hideMasterHeader) or false
    ctx:Mapped(R, "hideMasterHeader", "questtracker.hideMainHeader")

    qt.poi = { show = Bool(s.showQuestIcons), scale = H.Clamp(s.poiIconScale, 0.5, 1.2) or 0.75 }
    qt.typeIcons = modern
    ctx:Mapped(R, "showQuestIcons/poiIconScale", "questtracker.poi.show/scale (+ type icons)")

    qt.headers = { color = COLOR_MODES[s.headerColorType] or "accent", custom = RGB(s.customHeaderColor) or { 1, 1, 1 } }
    ctx:Mapped(R, "headerColorType/customHeaderColor", "questtracker.headers.color/custom")
    qt.divider = {
        show = modern, size = H.Clamp(s.dividerThickness, 1, 5) or 2,
        color = COLOR_MODES[s.lineColorType] or "accent", custom = RGB(s.customLineColor) or { 0.047, 0.824, 0.624 },
    }
    ctx:Mapped(R, "dividerThickness/lineColorType/customLineColor", "questtracker.divider.*")
    if raw.dividerSpacing ~= nil then
        ctx:Unmapped(R, "dividerSpacing", "v1 pushed quest titles down by it (they overlapped the next quest); GravityUI offers a line offset instead")
    end

    qt.colors = {
        title = RGB(s.customTitleColor), focus = RGB(s.customFocusColor),
        complete = RGB(s.customCompletedColor), objective = RGB(s.customObjectiveColor),
    }
    ctx:Mapped(R, "customTitleColor/FocusColor/CompletedColor/ObjectiveColor", "questtracker.colors.*")
    -- v1 colored every objective line the same
    qt.colors.objectiveDone = RGB(s.customObjectiveColor)
    ctx:Mapped(R, "customObjectiveColor", "questtracker.colors.objectiveDone (v1 had one color for all lines)")

    -- v1 forced an outline on every tracker text and used the theme font
    local function Txt(size) return { font = "", outline = "OUTLINE", size = H.Clamp(size, 8, 24) } end
    if modern then
        qt.texts = { header = Txt(s.headerFontSize), title = Txt(s.titleFontSize), objective = Txt(s.objectiveFontSize) }
        qt.titleWrap = false
        ctx:Mapped(R, "headerFontSize/titleFontSize/objectiveFontSize", "questtracker.texts.* (outline kept)")
        ctx:Mapped(R, "modern skin: single-line titles", "questtracker.titleWrap = false")
    else
        -- classic skin: themed header panels -> background, fixed fonts
        qt.texts = { header = Txt(14) }
        local c = s.disableThemeColorForBackground and RGB(s.customBackgroundColor) or { 0.055, 0.059, 0.071 }
        qt.background = { show = true, color = { c[1], c[2], c[3], H.Alpha(s.backgroundOpacity) or 0.8 } }
        if s.disableThemeColorForHeaderFont then
            qt.headers.color = "custom"
            qt.headers.custom = RGB(s.customHeaderFontColor) or { 1, 1, 1 }
        end
        ctx:Mapped(R, "modernSkinning = false (classic panels)", "questtracker.background + header color")
        ctx:Unmapped(R, "cosmeticBar", "the accent bar of the classic header panels has no GravityUI counterpart")
    end

    -- dropped (with reasons)
    if raw.autoHideWhenEmpty ~= nil then
        ctx:Unmapped(R, "autoHideWhenEmpty", "Blizzard hides the empty tracker itself since 11.0")
    end
    if raw.width ~= nil then
        ctx:Unmapped(R, "width", "v1 only clipped quest titles to it; Blizzard's tracker sections have a fixed width")
    end
    if raw.height ~= nil then ctx:Unmapped(R, "height", "not used by v1") end
    for _, k in ipairs(V1_LEGACY) do
        if raw[k] ~= nil then ctx:Unmapped(R, k, "setting of an older v1 version, no longer used by v1") end
    end
    ctx:Mapped(R, "uiimprovements.hideObjectiveTracker*", "Quality of Life > Autohide (qol migrator), shown on Quest Tracker > Visibility")
end

-------------------------------------------------------------------------------
-- legacy_eui
-------------------------------------------------------------------------------
-- defaults the suite used while a key was unset
local EUI = {
    forceOnScreen = true, visibility = "always", hideInRaidMode = "boss",
    headerFontSize = 13, titleFontSize = 12, objectiveFontSize = 10,
    headerR = 1, headerG = 1, headerB = 1, lineR = 1, lineG = 1, lineB = 1,
    showTopLine = true, lineAlpha = 100,
    bgAlpha = 0.75, bgR = 0.035, bgG = 0.035, bgB = 0.035,
    showQuestIcons = false,
    titleR = 1.0, titleG = 0.910, titleB = 0.471,
    completedR = 0.251, completedG = 1.0, completedB = 0.349,
    focusR = 0.871, focusG = 0.251, focusB = 1.0,
    wowheadQuestLinks = false, wowheadQuestClientLanguage = false, wowheadQuestComments = false,
    height = 600,
}
local VIS = { always = "always", never = "never", mouseover = "mouseover", in_combat = "combat", out_of_combat = "nocombat" }
local RAID = { boss = "raid", never = "off" }
local FONT_OUTLINE = { outline = "OUTLINE", thick = "THICKOUTLINE", thickoutline = "THICKOUTLINE", none = "", shadow = "" }

local function ModuleFont(eui)
    local fonts = type(eui.root.fonts) == "table" and eui.root.fonts or nil
    local mf = fonts and type(fonts.moduleFonts) == "table" and fonts.moduleFonts or nil
    local e = mf and (mf.questTracker or mf[SRC])
    if type(e) ~= "table" then return nil end
    local font = H.Font(e.font)
    local outline = (e.outline and e.outline ~= "__global") and FONT_OUTLINE[e.outline] or nil
    if not font and not outline then return nil end
    return { font = font, outline = outline }
end

local function ColorFrom(s, prefix, classKey, accentKey)
    if s[classKey] then return "class", nil end
    if s[accentKey] ~= false then return "accent", nil end
    return "custom", { H.Num(s[prefix .. "R"], 1), H.Num(s[prefix .. "G"], 1), H.Num(s[prefix .. "B"], 1) }
end

local function FromEUI(eui, out, ctx)
    local mod = eui:Module(SRC)
    local raw = type(mod) == "table" and (type(mod.questTracker) == "table" and mod.questTracker or mod) or nil
    local ran = M.IsLoaded(SRC)
    if not raw or (next(raw) == nil and not ran) then return end
    -- unset keys = the suite's defaults, but only while its addon ran
    local s = {}
    for k, v in pairs(raw) do s[k] = v end
    if ran then for k, v in pairs(EUI) do if s[k] == nil then s[k] = v end end end
    local qt = H.Section(out, R)
    local function Has(k) return s[k] ~= nil end

    if Has("forceOnScreen") then qt.clamp = Bool(s.forceOnScreen) ctx:Mapped(R, "forceOnScreen", "questtracker.clamp") end
    if Has("visibility") then
        local v = VIS[s.visibility]
        qt.visibility = qt.visibility or {}
        qt.visibility.mode = v or "always"
        if v then ctx:Mapped(R, "visibility", "questtracker.visibility.mode")
        else ctx:Unmapped(R, "visibility = " .. tostring(s.visibility), "group / skyriding visibility rules are not part of the tracker") end
    end
    if type(s.visibilityModes) == "table" and next(s.visibilityModes) then
        ctx:Unmapped(R, "visibilityModes", "combined visibility rules: set one mode under Quest Tracker > Visibility")
    end
    if Has("hideInRaidMode") then
        qt.visibility = qt.visibility or {}
        if RAID[s.hideInRaidMode] then
            qt.visibility.encounter = RAID[s.hideInRaidMode]
            ctx:Mapped(R, "hideInRaidMode", "questtracker.visibility.encounter")
        else
            ctx:Unmapped(R, "hideInRaidMode = always", "use Quality of Life > Autohide > Raids (shown on Quest Tracker > Visibility)")
        end
        ctx:Unmapped(R, "arena auto-hide", "use Quality of Life > Autohide > Arenas")
    end

    -- texts
    local mf = ModuleFont(eui)
    local texts = {}
    for key, src in pairs({ header = "headerFontSize", title = "titleFontSize", objective = "objectiveFontSize" }) do
        local t = {}
        if Has(src) then t.size = H.Clamp(s[src], 8, 24) end
        local face = H.Font(s.font)
        if face then t.font = face elseif mf and mf.font then t.font = mf.font end
        if mf and mf.outline then t.outline = mf.outline end
        if next(t) then texts[key] = t end
    end
    if next(texts) then qt.texts = texts ctx:Mapped(R, "font / *FontSize", "questtracker.texts.*") end

    -- colors
    if Has("headerR") or Has("headerShowClassColor") or Has("headerUseAccent") then
        local mode, custom = ColorFrom(s, "header", "headerShowClassColor", "headerUseAccent")
        qt.headers = { color = mode, custom = custom }
        ctx:Mapped(R, "header color", "questtracker.headers.color/custom")
    end
    if Has("lineR") or Has("lineShowClassColor") or Has("lineUseAccent") or Has("lineAlpha") then
        local mode, custom = ColorFrom(s, "line", "lineShowClassColor", "lineUseAccent")
        qt.divider = { show = true, size = 1, color = mode, custom = custom, alpha = H.Alpha(s.lineAlpha) or 1 }
        ctx:Mapped(R, "line color / lineAlpha", "questtracker.divider (1 px lines like the suite)")
    end
    local colors = {}
    for key, p in pairs({ title = "title", complete = "completed", focus = "focus" }) do
        if Has(p .. "R") then colors[key] = { H.Num(s[p .. "R"], 1), H.Num(s[p .. "G"], 1), H.Num(s[p .. "B"], 1) } end
    end
    if next(colors) then qt.colors = colors ctx:Mapped(R, "title / completed / focus color", "questtracker.colors.*") end

    -- background
    if Has("bgAlpha") or Has("bgR") then
        local a = H.Alpha(s.bgAlpha) or 0.75
        qt.background = {
            show = a > 0, color = { H.Num(s.bgR, 0.035), H.Num(s.bgG, 0.035), H.Num(s.bgB, 0.035), a },
            accentLine = s.showTopLine ~= false,
        }
        local size = H.Num(s.bgBorderSizePx) or H.Num(s.bgBorderSize)
        if size and size > 0 then
            qt.background.border = H.Clamp(size, 0, 3)
            local c = H.Color(s.bgBorderColor, true)
            if c then qt.background.borderColor = c end
        end
        ctx:Mapped(R, "bgAlpha / bgR,G,B / showTopLine / bgBorder*", "questtracker.background")
        if s.bgGradientEnabled then ctx:Unmapped(R, "bgGradientEnabled", "no gradient background in GravityUI") end
        if s.bgCornerRadius or s.bgBorderTexture then ctx:Unmapped(R, "bgCornerRadius / bgBorderTexture", "GravityUI uses a pixel border") end
    end

    if Has("showQuestIcons") then
        qt.poi = { show = Bool(s.showQuestIcons) }
        qt.typeIcons = true
        ctx:Mapped(R, "showQuestIcons", "questtracker.poi.show (+ type icons)")
    end
    if Has("hideAllObjectivesHeader") or ran then
        local v = s.hideAllObjectivesHeader
        if v == nil then v = not (s.useBlizzardStyle or s.useClassicStyle) end
        qt.hideMainHeader = Bool(v)
        ctx:Mapped(R, "hideAllObjectivesHeader", "questtracker.hideMainHeader")
    end
    if s.useBlizzardStyle or s.useClassicStyle then
        qt.skin = false
        ctx:Mapped(R, "useBlizzardStyle / useClassicStyle", "questtracker.skin = false")
    end

    -- extras
    if Has("wowheadQuestLinks") then
        qt.links = { enabled = Bool(s.wowheadQuestLinks), locale = Bool(s.wowheadQuestClientLanguage),
                     comments = Bool(s.wowheadQuestComments) }
        ctx:Mapped(R, "wowheadQuestLinks (+Language/Comments)", "questtracker.links")
    end
    if type(s.questItemHotkey) == "string" and s.questItemHotkey ~= "" then
        qt.itemKey = { enabled = true, key = s.questItemHotkey }
        ctx:Mapped(R, "questItemHotkey", "questtracker.itemKey")
    end
    if s.autoAccept or s.autoTurnIn then
        ctx:Unmapped(R, "autoAccept / autoTurnIn", "quest automation lives in Quality of Life > Quests")
    end

    -- Unlock Mode position (top edge) -> mover; their height only places it
    local pos = s.position
    if type(pos) == "table" and (pos.point or pos[1]) then
        local h = H.Clamp(s.height, 200, 1200) or 600
        local L = M.Layout.For(ctx, eui)
        L:Add("EQT_Tracker", 260, h, {
            point = pos.point or pos[1], relPoint = pos.relPoint or pos.relativePoint or pos[2],
            x = H.Num(pos.x or pos[3], 0), y = H.Num(pos.y or pos[4], 0),
        }, MOVER)
        local mpos, how = L:ToMover("EQT_Tracker", { point = "TOPRIGHT" })
        if mpos then
            ctx:SetMover(out, MOVER, mpos)
            qt.move = true
            ctx:Mapped(R, "position", "movers." .. MOVER .. " (" .. how .. ") + questtracker.move")
        end
        if s.height ~= nil then
            ctx:Unmapped(R, "height", "the height stays Blizzard's Edit Mode setting (Objective Tracker > Height)")
        end
    end
end

GUI:RegisterMigrator("questtracker", {
    label = "Quest Tracker",
    order = 52,
    available = function() return GUI.defaults.profile.questtracker ~= nil end,
    fromEUI = FromEUI,
    fromV1 = FromV1,
    replacesAddons = { "EllesmereUIQuestTracker" },
})
