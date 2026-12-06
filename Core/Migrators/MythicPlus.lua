-------------------------------------------------------------------------------
-- GravityUI v2 - Migration: Mythic+ timer + kick tracker (external suite)
-- and the teleport features (GravityUI v1, see FromV1 at the end)
-- (profile key mythicplus, movers MP_Timer / MP_KickBars / MP_GroupKeys /
--  MP_TeleportReminder, account-wide split records global.mythicplus)
--
-- Timer / kick tracker: the external suite's Mythic+ module ("legacy_eui");
-- v1 had none. Teleporter / group keys / reminder: v1 only.
-- The source stores only values that differ from its defaults, flat in its
-- module table (kick tracker in .kickTracker). Our defaults equal the
-- source defaults, so only stored keys are converted; keys whose source
-- default follows another key (forces bar height -> timer bar height,
-- threshold sizes -> threshold base size ...) are resolved here.
-- Positions: { centerX, centerY } = frame center relative to the UIParent
-- center (timer: scaled frame, kick bars: unscaled 4-row container).
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

local SRC = "EllesmereUIMythicTimer"

local function Defaults()
    return GUI.defaults.profile.mythicplus
end

-- what the source's format setting actually rendered while a key ran
local FORMAT = {
    REMAINING_TOTAL = "elapsed_limit",
    ELAPSED         = "remaining",
    ELAPSED_DETAIL  = "remaining_detail",
    REMAINING       = "elapsed",
}
local TIMER_POS = { center = "CENTER", topleft = "TOPLEFT", topright = "TOPRIGHT", bottomleft = "BOTTOMLEFT", bottomright = "BOTTOMRIGHT" }
local FONT_OUTLINE = { outline = "OUTLINE", thick = "THICKOUTLINE", none = "", shadow = "" }
local ANCHORS = { LEFT = true, RIGHT = true, TOP = true, BOTTOM = true }

local function Rgb(c) return H.Color(c) end
local function Rgba(c) return H.Color(c, true) end
local function Bool(v) if v == nil then return nil end return v and true or false end
local function Int(v) v = H.Num(v) return v and U.Round(v) or nil end
local function Pick(v, ok) if ok[v] then return v end return nil end

-- module font of the suite for this module (fonts.moduleFonts) -> { font, outline }
local function ModuleFont(eui)
    local fonts = type(eui.root.fonts) == "table" and eui.root.fonts or nil
    local mf = fonts and type(fonts.moduleFonts) == "table" and fonts.moduleFonts or nil
    if not mf then return nil end
    local e = mf[SRC] or mf.mythicTimer
    if type(e) ~= "table" then
        for _, v in pairs(mf) do
            if type(v) == "table" and v.folder == SRC then e = v break end
        end
    end
    if type(e) ~= "table" then return nil end
    local font = H.Font(e.font)
    local outline = (e.outline and e.outline ~= "__global") and FONT_OUTLINE[e.outline] or nil
    if not font and not outline then return nil end
    return { font = font, outline = outline }
end

local function FromEUI(eui, out, ctx)
    if not Defaults() then return end
    local s = eui:Module(SRC)
    if type(s) ~= "table" then return end
    local mp = H.Section(out, "mythicplus")
    local t = H.Section(mp, "timer")
    local R = "mythicplus"
    local function C(key, path, conv) return ctx:Copy(R, s, key, t, path, conv) end

    ------------------------------------------------------------------ timer
    C("enabled", "enabled", Bool)
    C("alignAllText", "align", function(v) return Pick(v, { LEFT = true, RIGHT = true }) end)
    C("scale", "scale", function(v) return H.Clamp(v, 0.5, 2) end)
    C("frameWidth", "width", function(v) return H.Clamp(Int(v), 180, 420) end)
    C("barWidth", "barWidth", function(v) return H.Clamp(Int(v), 120, 420) end)
    C("standaloneAlpha", "bgAlpha", H.Alpha)
    C("rowGap", "rowGap", Int)
    C("showAccent", "accentStrip", Bool)

    -- bar borders: only the pixel style exists here
    C("customBorderStyle", "border.enabled", Bool)
    if s.borderSize ~= nil then
        local px = H.Num(s.borderSizePx) or H.Num(s.borderSize)
        if px and px > 0 then
            H.Set(t, "border.size", math.max(1, math.min(8, U.Round(px))))
            ctx:Mapped(R, "borderSize", "timer.border.size")
        elseif s.customBorderStyle then
            H.Set(t, "border.enabled", false)
            ctx:Mapped(R, "borderSize (0)", "timer.border.enabled = false")
        end
    end
    if s.borderR or s.borderG or s.borderB or s.borderA then
        H.Set(t, "border.color", { H.Num(s.borderR, 0), H.Num(s.borderG, 0), H.Num(s.borderB, 0), H.Num(s.borderA, 1) })
        ctx:Mapped(R, "borderR/G/B/A", "timer.border.color")
    end
    C("borderApplyToForces", "border.forces", Bool)
    if s.borderTexture and s.borderTexture ~= "solid" then ctx:Unmapped(R, "borderTexture " .. tostring(s.borderTexture), "pixel borders only") end
    if s.barCornerRadius then ctx:Unmapped(R, "barCornerRadius", "square bars only") end

    -- title / affixes
    C("showTitle", "title.show", Bool)
    C("showDungeonName", "title.dungeon", Bool)
    C("showKeyLevelOnTimer", "title.levelOnClock", Bool)
    C("keyLevelTimerSpacing", "title.levelSpacing", Int)
    C("titleSize", "title.text.size", Int)
    C("titleUseAccent", "title.useAccent", Bool)
    C("titleColor", "title.color", Rgb)
    C("showAffixes", "affixes.show", Bool)
    C("affixSize", "affixes.text.size", Int)
    C("affixTextColor", "affixes.color", Rgb)
    C("titleAffixPosition", "titlePos", function(v) return (v == "BELOW_TIMER" and "BELOW") or (v == "ABOVE_TIMER" and "ABOVE") or nil end)
    C("titleAffixDeathGap", "gaps.aboveDeaths", Int)
    local sandwich = H.Num(s.titleAffixSandwichGap)
    if s.titleAffixTimerGap ~= nil or sandwich then
        H.Set(t, "gaps.belowClock", Int(s.titleAffixTimerGap) or Int(sandwich))
        ctx:Mapped(R, "titleAffixTimerGap", "timer.gaps.belowClock")
    end
    if s.titleAffixBarGap ~= nil or sandwich then
        H.Set(t, "gaps.belowBar", Int(s.titleAffixBarGap) or Int(sandwich))
        ctx:Mapped(R, "titleAffixBarGap", "timer.gaps.belowBar")
    end

    -- deaths
    if s.deathsInTitle then
        H.Set(t, "deaths.show", false)
        ctx:Mapped(R, "deathsInTitle", "timer.deaths.show = false")
    end
    C("deathTextColor", "deaths.color", Rgb)

    -- clock
    C("timerTextSize", "clock.text.size", function(v) return H.Clamp(Int(v), 10, 32) end)
    C("timerDisplayMode", "clock.format", function(v) return FORMAT[v] or "elapsed" end)
    C("timerFont", "clock.text.font", function(v) return H.Font(v) or "" end)
    C("timerExpiredColor", "clock.expiredColor", Rgb)

    -- timer bar
    C("showTimerBar", "bar.show", Bool)
    C("timerInBar", "bar.inside", Bool)
    C("barHeightExpanded", "bar.insideHeight", Int)
    C("barFillAlphaExpanded", "bar.insideAlpha", H.Alpha)
    C("timerInBarLeftText", "bar.insideLeft", Bool)
    C("barHeight", "bar.height", function(v) return H.Clamp(Int(v), 4, 30) end)
    C("barTexture", "bar.texture", H.Statusbar)
    C("barBgTexture", "bar.bgTexture", H.Statusbar)
    C("timerBarGradientEnabled", "bar.gradient.enabled", Bool)
    C("timerBarGradientDir", "bar.gradient.dir", function(v) return Pick(v, { HORIZONTAL = true, VERTICAL = true }) end)
    C("timerBarGradientColor", "bar.gradient.color", Rgb)
    C("timerBarStyle", "bar.style", function(v) return Pick(v, { TICKS = true, SEGMENTS = true }) end)
    C("tickAlpha", "bar.tickAlpha", H.Alpha)
    C("timerBarSegmentGap", "bar.segmentGap", Int)
    if s.timerTickColor or s.tickWhite then
        H.Set(t, "bar.tickCustom", true)
        H.Set(t, "bar.tickColor", (not s.tickWhite and Rgb(s.timerTickColor)) or { 1, 1, 1 })
        ctx:Mapped(R, "timerTickColor / tickWhite", "timer.bar.tickCustom + tickColor")
    end
    C("timerBarUseCustomColor", "bar.customColor", Bool)
    C("timerBarColor", "bar.color", Rgb)
    if s.timerBarTextColor then ctx:Unmapped(R, "timerBarTextColor", "in-bar clock uses the clock color") end

    -- thresholds (+3 = segment 1, +2 = segment 2, +1 = segment 3)
    local baseSize = Int(s.thresholdSize)
    local baseX, baseY = H.Num(s.thresholdTextOffsetX), H.Num(s.thresholdTextOffsetY)
    for _, e in ipairs({ { "plus3", "PlusThree", "showPlusThreeTimer", { "timerSegment1Color", "timerPlusThreeColor" } },
                         { "plus2", "PlusTwo", "showPlusTwoTimer", { "timerSegment2Color", "timerPlusTwoColor" } },
                         { "plus1", "PlusOne", "showThreshRemaining", { "timerSegment3Color" } } }) do
        local k, n = e[1], e[2]
        C(e[3], "thresholds." .. k .. ".show", Bool)
        C("threshold" .. n .. "TextWhite", "thresholds." .. k .. ".white", Bool)
        local size = Int(s["threshold" .. n .. "Size"]) or baseSize
        if size then H.Set(t, "thresholds." .. k .. ".size", H.Clamp(size, 6, 20)); ctx:Mapped(R, "threshold" .. n .. "Size", "timer.thresholds." .. k .. ".size") end
        local ox = H.Num(s["threshold" .. n .. "TextOffsetX"]) or baseX
        local oy = H.Num(s["threshold" .. n .. "TextOffsetY"]) or baseY
        if ox then H.Set(t, "thresholds." .. k .. ".x", U.Round(ox)) end
        if oy then H.Set(t, "thresholds." .. k .. ".y", U.Round(oy)) end
        for _, ck in ipairs(e[4]) do
            local c = Rgb(s[ck])
            if c then
                H.Set(t, "thresholds." .. k .. ".color", c)
                ctx:Mapped(R, ck, "timer.thresholds." .. k .. ".color")
                break
            end
        end
    end

    -- forces
    C("showEnemyBar", "forces.show", Bool)
    local fh = Int(s.enemyBarHeight) or Int(s.barHeight)
    if fh then H.Set(t, "forces.height", H.Clamp(fh, 4, 30)); ctx:Mapped(R, "enemyBarHeight (or barHeight)", "timer.forces.height") end
    C("enemyForcesTextFormat", "forces.format", function(v)
        return Pick(v, { PERCENT = true, COUNT = true, COUNT_PERCENT = true, COUNT_REMAINING = true, REMAINING = true })
    end)
    if s.hideEnemyForcesLabel or s.showEnemyText == false then
        H.Set(t, "forces.label", false)
        ctx:Mapped(R, "hideEnemyForcesLabel / showEnemyText", "timer.forces.label = false")
    elseif s.hideEnemyForcesLabel == false then
        H.Set(t, "forces.label", true)
    end
    local fsz = Int(s.enemyForcesTextSize) or Int(s.objectivesSize)
    if fsz then H.Set(t, "forces.text.size", H.Clamp(fsz, 8, 24)); ctx:Mapped(R, "enemyForcesTextSize (or objectivesSize)", "timer.forces.text.size") end
    C("enemyForcesTextOffsetX", "forces.textX", Int)
    C("enemyForcesTextOffsetY", "forces.textY", Int)
    C("enemyForcesPctPos", "forces.pctPos", function(v) return Pick(v, { LABEL = true, BAR = true, BESIDE = true }) end)
    C("enemyForcesPos", "forces.pos", function(v) return Pick(v, { BOTTOM = true, UNDER_BAR = true }) end)
    C("enemyBarTexture", "forces.texture", H.Statusbar)
    C("enemyBarBgTexture", "forces.bgTexture", H.Statusbar)
    C("enemyBarUseAccent", "forces.useAccent", Bool)
    C("enemyBarColor", "forces.color", Rgb)
    C("enemyBarGradientEnabled", "forces.gradient.enabled", Bool)
    C("enemyBarGradientDir", "forces.gradient.dir", function(v) return Pick(v, { HORIZONTAL = true, VERTICAL = true }) end)
    C("enemyBarGradientColor", "forces.gradient.color", Rgb)
    C("enemyBarGradientEndMode", "forces.gradient.toAccent", function(v) return v == "accent" end)
    C("showPullBar", "forces.pull.show", Bool)
    C("pullBarAlpha", "forces.pull.alpha", H.Alpha)
    C("pullBarUseBarColor", "forces.pull.useBarColor", Bool)
    C("pullBarColor", "forces.pull.color", Rgb)

    -- bosses
    C("showObjectives", "objectives.show", Bool)
    C("objectiveTextOffsetX", "objectives.x", Int)
    C("objectiveTextOffsetY", "objectives.y", Int)
    C("objectivesSize", "objectives.text.size", function(v) return H.Clamp(Int(v), 8, 20) end)
    C("showObjectiveTimes", "objectives.times", Bool)
    C("objectiveTimePosition", "objectives.timePos", function(v) return Pick(v, { LEFT = true, RIGHT = true }) end)
    C("objectiveGap", "objectives.gap", function(v) return H.Clamp(Int(v), 0, 12) end)
    C("objectiveCompareMode", "objectives.compare", function(v)
        return Pick(v, { NONE = true, DUNGEON = true, LEVEL = true, LEVEL_AFFIX = true })
    end)
    C("showUpcomingSplitTargets", "objectives.alwaysSplits", Bool)
    C("objectiveCompareStrict", "objectives.strict", Bool)
    C("showFastestRunSplits", "objectives.fastest", Bool)
    C("objectiveCompareDeltaOnly", "objectives.deltaOnly", Bool)
    C("objectiveTextColor", "objectives.color", Rgb)
    C("objectiveCompletedColor", "objectives.doneColor", Rgb)
    C("splitFasterColor", "objectives.fasterColor", Rgb)
    C("splitSlowerColor", "objectives.slowerColor", Rgb)

    -- module font of the suite -> every timer text without its own font
    local mf = ModuleFont(eui)
    if mf then
        for _, path in ipairs({ "title.text", "affixes.text", "deaths.text", "clock.text", "thresholds.text", "forces.text", "objectives.text" }) do
            if mf.font and not (path == "clock.text" and H.Get(t, "clock.text.font")) then H.Set(t, path .. ".font", mf.font) end
            if mf.outline then H.Set(t, path .. ".outline", mf.outline) end
        end
        ctx:Mapped(R, "fonts.moduleFonts", "timer texts font / outline")
    end

    -- position: center of the scaled frame -> top corner of our holder
    local L = M.Layout.For(ctx, eui)
    local scale = H.Num(s.scale, 1)
    local width = H.Num(s.frameWidth, 260)
    local pos = s.standalonePos
    if type(pos) == "table" and (pos.centerX or pos.x) then
        local src
        if pos.centerX then
            src = { point = "CENTER", relPoint = "CENTER", x = H.Num(pos.centerX, 0), y = H.Num(pos.centerY, 0) }
        else
            src = { point = pos.point or pos[1], relPoint = pos.relPoint or pos[2], x = H.Num(pos.x or pos[3], 0), y = H.Num(pos.y or pos[4], 0) }
        end
        L:Add("EMT_MythicTimer", width * scale, 200 * scale, src, "MP_Timer")
        local corner = (s.alignAllText == "LEFT") and "TOPLEFT" or "TOPRIGHT"
        local mpos, how = L:ToMover("EMT_MythicTimer", { point = corner })
        if mpos then
            ctx:SetMover(out, "MP_Timer", mpos)
            ctx:Mapped(R, "standalonePos", "movers.MP_Timer (" .. how .. ")")
        end
    end

    ------------------------------------------------------------------ kick tracker
    local k = s.kickTracker
    if type(k) == "table" then
        local kt = H.Section(mp, "kick")
        local function K(key, path, conv) return ctx:Copy(R, k, key, kt, path, conv) end
        K("enabled", "enabled", Bool)
        if type(k.whereToShow) == "table" then
            if k.whereToShow.dungeon_mythic ~= nil then H.Set(kt, "where.mythic", k.whereToShow.dungeon_mythic and true or false) end
            if k.whereToShow.arena ~= nil then H.Set(kt, "where.arena", k.whereToShow.arena and true or false) end
            ctx:Mapped(R, "kickTracker.whereToShow", "kick.where")
        end
        K("focusMarker", "focusMarker", function(v) return H.Clamp(Int(v), 0, 8) end)
        K("announceText", "announceText", function(v) return type(v) == "string" and v:sub(1, 80) or nil end)
        -- nameplate icons
        K("showPlates", "plates.show", Bool)
        K("iconStyle", "plates.style", function(v) return Pick(v, { kick = true, spec = true, class = true }) end)
        K("size", "plates.size", function(v) return H.Clamp(Int(v), 16, 48) end)
        K("anchor", "plates.anchor", function(v) return Pick(v, ANCHORS) end)
        K("offsetX", "plates.x", Int)
        K("offsetY", "plates.y", Int)
        K("otherOffsetX", "plates.otherX", Int)
        K("otherOffsetY", "plates.otherY", Int)
        K("showTimer", "plates.showTimer", Bool)
        K("timerPos", "plates.timerPos", function(v) return TIMER_POS[v] end)
        K("timerSize", "plates.timer.size", Int)
        K("timerX", "plates.timerX", Int)
        K("timerY", "plates.timerY", Int)
        K("swipe", "plates.swipe", Bool)
        K("classBorder", "plates.classBorder", Bool)
        K("desaturate", "plates.desaturate", Bool)
        K("aboveOverlap", "plates.onTop", Bool)
        -- the source shifts the default X offset with the side
        if k.anchor and k.offsetX == nil then
            local nx = ({ LEFT = -4, RIGHT = 4, TOP = 0, BOTTOM = 0 })[k.anchor]
            if nx then H.Set(kt, "plates.x", nx) end
        end
        -- bars
        K("showBars", "bars.show", Bool)
        K("barWidth", "bars.width", function(v) return H.Clamp(Int(v), 80, 600) end)
        K("barHeight", "bars.height", function(v) return H.Clamp(Int(v), 6, 60) end)
        K("barSpacing", "bars.spacing", function(v) return H.Clamp(Int(v), 0, 20) end)
        K("barGrowUp", "bars.growUp", Bool)
        K("texture", "bars.texture", H.Statusbar)
        K("barBgMode", "bars.bgMode", function(v) return Pick(v, { class = true, custom = true }) end)
        K("barBgColor", "bars.bgColor", Rgba)
        K("barBorderSize", "bars.borderSize", function(v) return H.Clamp(Int(v), 0, 5) end)
        K("barShowIcon", "bars.showIcon", Bool)
        K("barIconOnRight", "bars.iconRight", Bool)
        K("barShowName", "bars.showName", Bool)
        K("barShowTimer", "bars.showTimer", Bool)
        K("barShowMarker", "bars.showMarker", Bool)
        K("barNameSize", "bars.name.size", Int)
        K("barTimerSize", "bars.timer.size", Int)
        K("barIncludeSelf", "bars.includeSelf", Bool)
        if mf then
            for _, path in ipairs({ "bars.name", "bars.timer", "plates.timer" }) do
                if mf.font then H.Set(kt, path .. ".font", mf.font) end
                if mf.outline then H.Set(kt, path .. ".outline", mf.outline) end
            end
        end
        -- position: center of the (unscaled) 4-row container
        local bp = k.barPos
        if type(bp) == "table" and bp.centerX then
            local bw = H.Num(k.barWidth, 200)
            local bh = H.Num(k.barHeight, 22)
            local sp = H.Num(k.barSpacing, 2)
            L:Add("EMT_KickBars", bw, bh * 4 + sp * 3,
                { point = "CENTER", relPoint = "CENTER", x = H.Num(bp.centerX, 0), y = H.Num(bp.centerY, 0) }, "MP_KickBars")
            local kpos, how = L:ToMover("EMT_KickBars", { point = "CENTER" })
            if kpos then
                ctx:SetMover(out, "MP_KickBars", kpos)
                ctx:Mapped(R, "kickTracker.barPos", "movers.MP_KickBars (" .. how .. ")")
            end
        end
    end
end

-- boss split records / fastest runs (account-wide)
local function GlobalFromEUI(eui, g, ctx)
    local s = eui:Module(SRC)
    if type(s) ~= "table" then return end
    local best, fastest = s.bestObjectiveSplits, s.fastestRunSplits
    if type(best) ~= "table" and type(fastest) ~= "table" then return end
    local mp = H.Section(g, "mythicplus")
    mp.best = type(mp.best) == "table" and mp.best or {}
    mp.fastest = type(mp.fastest) == "table" and mp.fastest or {}
    local n = 0
    for scope, list in pairs(type(best) == "table" and best or {}) do
        if type(list) == "table" then
            local dst = mp.best[scope] or {}
            for i, v in pairs(list) do
                local tv = H.Num(v)
                if type(i) == "number" and tv and (not dst[i] or tv < dst[i]) then dst[i] = tv end
            end
            mp.best[scope] = dst
            n = n + 1
        end
    end
    for scope, run in pairs(type(fastest) == "table" and fastest or {}) do
        if type(run) == "table" and H.Num(run.overallRunTime) then
            local total = H.Num(run.overallRunTime)
            local cur = mp.fastest[scope]
            if not (cur and H.Num(cur.total) and cur.total <= total) then
                local copy = { total = total }
                for i, v in pairs(run) do
                    if type(i) == "number" and H.Num(v) then copy[i] = H.Num(v) end
                end
                mp.fastest[scope] = copy
            end
            n = n + 1
        end
    end
    if n > 0 then ctx:Mapped("mythicplus", "bestObjectiveSplits / fastestRunSplits", "global.mythicplus (" .. n .. " records)") end
end

-------------------------------------------------------------------------------
-- GravityUI v1: M+ Teleport (profile.uiimprovements) - teleporter, group key
-- list, chat responder, Group Finder teleport reminder. v1 stored only values
-- that differ from its defaults (every switch defaults to on).
-------------------------------------------------------------------------------
local function FromV1(v1, out, ctx)
    local s = type(v1.uiimprovements) == "table" and v1.uiimprovements or nil
    if not s then return end
    local mp = H.Section(out, "mythicplus")
    local R = "mythicplus"
    local function On(key) if s[key] == nil then return true end return s[key] ~= false end
    H.Set(mp, "teleports.enabled", On("mplusTeleportEnabled"))
    H.Set(mp, "keys.enabled", On("groupKeyListEnabled"))
    H.Set(mp, "keys.chat", On("groupChatCommands"))
    H.Set(mp, "reminder.enabled", On("lfgTeleportReminder"))
    ctx:Mapped(R, "v1 mplusTeleportEnabled / groupKeyListEnabled / groupChatCommands / lfgTeleportReminder",
        "teleports.enabled / keys.enabled / keys.chat / reminder.enabled")

    -- group key list: v1 look (300 wide, 42 px rows, 14 / 12 / 16 pt texts)
    H.Set(mp, "keys.width", 300)
    H.Set(mp, "keys.rowHeight", 42)
    H.Set(mp, "keys.title.size", 14)
    H.Set(mp, "keys.dungeon.size", 14)
    H.Set(mp, "keys.level.size", 16)
    if s.groupkeysHideBackground ~= nil then H.Set(mp, "keys.background", not s.groupkeysHideBackground) end
    if s.groupkeysHideTitleBar ~= nil then H.Set(mp, "keys.header", not s.groupkeysHideTitleBar) end
    local scale = H.Clamp(H.Num(s.groupkeysLibraryScale) or H.Num(s.libraryScale) or 1, 0.5, 2)
    H.Set(mp, "keys.scale", U.Round(scale, 2))
    ctx:Mapped(R, "v1 groupkeysHideBackground / groupkeysHideTitleBar / groupkeysLibraryScale", "keys.background / header / scale")
    -- offsets of the scaled v1 window are in its own (scaled) units
    local p = s.groupkeysLibraryPos
    if type(p) == "table" and p.point then
        ctx:SetMover(out, "MP_GroupKeys", ctx:Pos("v1", p.point, "UIParent", p.relativePoint or p.point,
            H.Num(p.x, 0) * scale, H.Num(p.y, 0) * scale))
        ctx:Mapped(R, "v1 groupkeysLibraryPos", "movers.MP_GroupKeys")
    else
        ctx:SetMover(out, "MP_GroupKeys", ctx:Pos("v1", "TOPLEFT", "UIParent", "TOPLEFT", 100 * scale, -200 * scale))
        ctx:Mapped(R, "v1 group key list default position", "movers.MP_GroupKeys")
    end
    if s.groupkeysLibraryLocked ~= nil then ctx:Unmapped(R, "v1 groupkeysLibraryLocked", "frames move in Edit Mode only") end

    local r = s.lfgTeleportPos
    if type(r) == "table" and (r.p or r.point) then
        local point = r.p or r.point
        ctx:SetMover(out, "MP_TeleportReminder", ctx:Pos("v1", point, "UIParent", r.rp or r.relativePoint or point,
            H.Num(r.x, 0), H.Num(r.y, 0)))
        ctx:Mapped(R, "v1 lfgTeleportPos", "movers.MP_TeleportReminder")
    end
    for _, k in ipairs({ "dungeonLibraryPos", "raidLibraryPos", "dungeonLibraryEnabled", "raidLibraryEnabled" }) do
        if s[k] ~= nil then ctx:Unmapped(R, "v1 " .. k, "removed in v1 already") end
    end
end

GUI:RegisterMigrator("mythicplus", {
    label = "Mythic+",
    order = 60,
    available = function() return Defaults() ~= nil end,
    replacesAddons = { "EllesmereUIMythicTimer" },
    fromEUI = FromEUI,
    globalFromEUI = GlobalFromEUI,
    fromV1 = FromV1,
})
