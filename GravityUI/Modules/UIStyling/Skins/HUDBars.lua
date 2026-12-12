-------------------------------------------------------------------------------
-- GravityUI - UI Styling: HUD bars
--
--   timerbars   Blizzard's mirror timers (breath, fatigue, feign death:
--               MirrorTimerContainer.mirrorTimers, Blizzard_MirrorTimer):
--               cast bar art faded, flat bar with box, global bar texture,
--               color by timer type, theme font, optional text inside the
--               bar, optional bar width / height. Only the bar (a child of
--               the timer frame) is resized - the timer frames themselves
--               are layout children of an Edit Mode system and keep their
--               size, so Blizzard's layout and Edit Mode stay untouched.
--               Every Setup re-applies the atlas: post-hook per timer frame.
--   widgetbars  UI widget status bars (UIWidgetTemplateStatusBar) in the top
--               center, below minimap and power bar widget areas: texture kit
--               art (background, border, label strip) faded, flat bar with
--               box, global bar texture, Blizzard's tint color kept (or the
--               global bar color), theme font. Widgets are pooled and set up
--               again on every update: post-hooks on the containers'
--               ProcessWidget / UpdateWidgetLayout, idempotent.
--               No "min height": Setup sizes the widget from the bar height
--               before any post-hook runs, a later resize would break the
--               container layout.
-- Bar values are never read (they may be secret); nothing is written onto
-- Blizzard frames, original anchors / sizes live in weak tables.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
local W = GUI.Widgets
if not US then return end

local U = GUI.Utils

local type, ipairs, pairs, pcall, unpack = type, ipairs, pairs, pcall, unpack
local issecretvalue = issecretvalue or function() return false end
local Usable = US.Usable

local function FadeKeys(skin, frame, keys)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then skin:Fade(r) end
    end
end

local function Num(v, fallback)
    if type(v) ~= "number" or issecretvalue(v) then return fallback end
    return v
end

local savedPoints = U.WeakTable()     -- region -> original anchors
local savedSize = U.WeakTable()       -- bar -> { w, h }

local function SavePoints(r)
    if savedPoints[r] then return end
    local pts = {}
    for i = 1, r:GetNumPoints() do pts[i] = { r:GetPoint(i) } end
    savedPoints[r] = pts
end

local function RestorePoints(r)
    local pts = r and savedPoints[r]
    if not pts then return end
    savedPoints[r] = nil
    r:ClearAllPoints()
    for _, p in ipairs(pts) do
        local point, rel, relPoint, x, y = unpack(p)
        r:SetPoint(point, rel or r:GetParent(), relPoint, x or 0, y or 0)
    end
end

-------------------------------------------------------------------------------
-- Mirror timers
-------------------------------------------------------------------------------
local TIMER_COLORS = {
    BREATH     = { 0.0, 0.55, 1.0 },
    EXHAUSTION = { 1.0, 0.85, 0.1 },
    FEIGNDEATH = { 1.0, 0.7, 0.0 },
    DEATH      = { 1.0, 0.7, 0.0 },
}

local timerType = U.WeakTable()        -- timer frame -> last timer type (plain string)

local function Timers()
    local c = _G.MirrorTimerContainer
    if not Usable(c) or type(c.mirrorTimers) ~= "table" then return {} end
    return c.mirrorTimers
end

local function SkinTimer(skin, frame, kind)
    if not Usable(frame) then return end
    local bar = frame.StatusBar
    if not Usable(bar) then return end
    local db = skin:DB()
    if type(kind) == "string" and not issecretvalue(kind) then timerType[frame] = kind end

    skin:FadeRegions(frame)                          -- text box, background, frame art
    skin:StatusBar(bar, { box = true, inset = { -1, -1, -1, -1 }, keepColor = db.colorByType ~= false })
    if db.colorByType ~= false then
        local c = TIMER_COLORS[timerType[frame] or ""] or TIMER_COLORS.EXHAUSTION
        pcall(bar.SetStatusBarColor, bar, c[1], c[2], c[3], 1)
    end

    -- size of the bar only (the timer frame keeps its size: layout child)
    local w, h = Num(db.barWidth, 0), Num(db.barHeight, 0)
    if w > 0 or h > 0 then
        if savedSize[bar] == nil then savedSize[bar] = { bar:GetWidth(), bar:GetHeight() } end
        local o = savedSize[bar]
        bar:SetSize(w > 0 and math.max(60, w) or o[1], h > 0 and math.max(4, h) or o[2])
    elseif savedSize[bar] then
        bar:SetSize(savedSize[bar][1], savedSize[bar][2])
        savedSize[bar] = nil
    end

    local text = frame.Text
    if Usable(text) then
        skin:Text(text, { outline = "OUTLINE" })
        if db.textInside ~= false then
            SavePoints(text)
            text:ClearAllPoints()
            text:SetPoint("CENTER", bar, "CENTER", 0, 0)
        else
            RestorePoints(text)
        end
    end
end

US:RegisterSkin({
    key = "timerbars", label = "Timer Bars", order = 92,
    desc = "Breath, fatigue and feign death timers: flat bars in the global bar style.",
    group = "windows",
    addon = "Blizzard_MirrorTimer",
    default = "gravity",
    defaults = {
        colorByType = true,      -- breath blue, fatigue yellow, feign death orange
        textInside  = true,      -- timer text centered on the bar
        barWidth    = 0,         -- 0 = Blizzard's width
        barHeight   = 0,         -- 0 = Blizzard's height
    },
    setup = function(skin)
        for _, frame in ipairs(Timers()) do
            if Usable(frame) then
                skin:SecureHook(frame, "Setup", function(f, kind) SkinTimer(skin, f, kind) end, "mirror-setup")
            end
        end
    end,
    apply = function(skin)
        for _, frame in ipairs(Timers()) do SkinTimer(skin, frame) end
    end,
    restore = function()
        for _, frame in ipairs(Timers()) do
            if Usable(frame) then
                RestorePoints(frame.Text)
                local bar = frame.StatusBar
                if Usable(bar) and savedSize[bar] then
                    bar:SetSize(savedSize[bar][1], savedSize[bar][2])
                    savedSize[bar] = nil
                end
            end
        end
    end,
    options = function(L, ref, H)
        local S = L:Section("Timer Bars")
        S:Toggle("Color by type", H.Get(ref, "colorByType"), H.Set(ref, "colorByType"),
            "Breath blue, fatigue yellow, feign death orange. Off: global bar color.")
        S:Toggle("Text inside the bar", H.Get(ref, "textInside"), H.Set(ref, "textInside"))
        S:Slider("Bar width", 0, 400, 1, H.Get(ref, "barWidth"), H.Set(ref, "barWidth"), "0 = Blizzard's width.", W.PX)
        S:Slider("Bar height", 0, 24, 1, H.Get(ref, "barHeight"), H.Set(ref, "barHeight"), "0 = Blizzard's height.", W.PX)
        H.Note(S, "Position: Blizzard Edit Mode (Timer Bars).")
    end,
    note = "Only the bars are resized; the timer frames keep their size (Blizzard Edit Mode layout).",
})

-------------------------------------------------------------------------------
-- UI widget status bars
-------------------------------------------------------------------------------
local CONTAINERS = { "UIWidgetTopCenterContainerFrame", "UIWidgetBelowMinimapContainerFrame",
                     "UIWidgetPowerBarContainerFrame" }
local BAR_ART = { "BGLeft", "BGRight", "BGCenter", "BorderLeft", "BorderRight", "BorderCenter", "BackgroundGlow" }

local function IsStatusBarWidget(w)
    if not Usable(w) then return false end
    local bar = w.Bar
    if not Usable(bar) or not bar.BGCenter then return false end
    local ok, kind = pcall(bar.GetObjectType, bar)
    return ok and kind == "StatusBar"
end

-- widgets skinned in the current apply generation (light path on later updates)
local widgetGen, widgetID = U.WeakTable(), U.WeakTable()
local gen = 0

-- constant option tables (no new table per widget update)
local OPT_KEEP, OPT_RECOLOR = { keepColor = true }, { keepColor = false }
local OPT_BOX_KEEP = { box = true, inset = { -1, -1, -1, -1 }, keepColor = true }
local OPT_BOX_RECOLOR = { box = true, inset = { -1, -1, -1, -1 }, keepColor = false }
local OPT_OUTLINE = { outline = "OUTLINE" }
local LABEL_ART = { "LabelBG", "LabelBGDivider" }

local function SkinWidget(skin, w)
    if not IsStatusBarWidget(w) then return end
    local db = skin:DB()
    local bar = w.Bar
    local id = w.widgetID
    if issecretvalue(id) then id = nil end
    if widgetGen[w] == gen and id ~= nil and widgetID[w] == id then
        -- already skinned: Blizzard may have reset the bar texture / color
        skin:StatusBar(bar, (db.keepTint ~= false) and OPT_KEEP or OPT_RECOLOR)
        return
    end
    widgetGen[w], widgetID[w] = gen, id
    FadeKeys(skin, bar, BAR_ART)
    FadeKeys(skin, w, LABEL_ART)
    skin:StatusBar(bar, (db.keepTint ~= false) and OPT_BOX_KEEP or OPT_BOX_RECOLOR)
    if Usable(w.Label) then skin:Text(w.Label) end
    if Usable(bar.Label) then skin:Text(bar.Label, OPT_OUTLINE) end
end

local function SkinContainer(skin, c)
    if not Usable(c) or type(c.widgetFrames) ~= "table" then return end
    for _, w in pairs(c.widgetFrames) do SkinWidget(skin, w) end
end

US:RegisterSkin({
    key = "widgetbars", label = "Widget Bars", order = 93,
    desc = "Progress bars of world events, delves and scenarios: flat bars in the global bar style.",
    group = "windows",
    default = "gravity",
    defaults = {
        keepTint = true,         -- Blizzard's bar color (red / yellow / green ... carries meaning)
    },
    setup = function(skin)
        for _, name in ipairs(CONTAINERS) do
            local c = _G[name]
            if Usable(c) then
                skin:SecureHook(c, "ProcessWidget", function(self, widgetID)
                    local frames = self.widgetFrames
                    local w = type(frames) == "table" and widgetID ~= nil and not issecretvalue(widgetID)
                        and frames[widgetID] or nil
                    if w then SkinWidget(skin, w) end
                end, "widgetbars-process")
                skin:SecureHook(c, "UpdateWidgetLayout", function(self) SkinContainer(skin, self) end,
                    "widgetbars-layout")
            end
        end
    end,
    apply = function(skin)
        gen = gen + 1
        for _, name in ipairs(CONTAINERS) do SkinContainer(skin, _G[name]) end
    end,
    options = function(L, ref, H)
        local S = L:Section("Widget Bars")
        S:Toggle("Keep Blizzard's bar color", H.Get(ref, "keepTint"), H.Set(ref, "keepTint"),
            "The bar color often carries meaning (red, yellow, green). Off: global bar color.")
        H.Note(S, "Texture and color come from the global bar style (Window Skins > Bars).")
    end,
    note = "Top center, below minimap and power bar widget areas. Double bars, spark and glow pulses keep "
        .. "Blizzard's art.",
})
