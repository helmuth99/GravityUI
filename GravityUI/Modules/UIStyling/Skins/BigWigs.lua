-------------------------------------------------------------------------------
-- GravityUI - UI Styling: BigWigs bar style
--
-- Registers a "GravityUI" bar style through BigWigs' public API
-- (BigWigsAPI:RegisterBarStyle) - pick it in BigWigs: /bw > Bars > Style.
-- Nothing of BigWigs is hooked or replaced; BigWigs calls ApplyStyle /
-- BarStopped for its own (pooled LibCandyBar) bars while the style is chosen.
--
--   * flat bar in the theme statusbar texture, dark background, pixel border
--     in the theme border color, cropped icon with its own border
--   * bar color: the accent color - unless the ability got its own color in
--     BigWigs (Colors per boss ability, or changed global bar colors). BigWigs'
--     untouched defaults (normal blue / emphasized red) are replaced; any other
--     color BigWigs sets is kept. Option: "BigWigs colors" keeps all of them.
-- Fonts stay BigWigs' setting (the Gravity fonts are registered with
-- LibSharedMedia, so they can be picked there).
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local W = GUI.Widgets

local STYLE_KEY = "GravityUI"
local SKIN
local registered = false

local styled = U.WeakTable()      -- bar -> true while our style is on it
local extras = U.WeakTable()      -- bar -> { icon border frame }
local colorHooked = U.WeakTable()
local colorGuard = false

-- BigWigs' default bar colors (Colors plugin): normal and emphasized
local DEFAULTS = { { 0.25, 0.33, 0.68 }, { 1, 0, 0 } }

local function Near(a, b) return math.abs(a - b) < 0.02 end

local function IsDefaultColor(r, g, b)
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return false end
    for _, c in ipairs(DEFAULTS) do
        if Near(r, c[1]) and Near(g, c[2]) and Near(b, c[3]) then return true end
    end
    return false
end

local function Active() return SKIN and SKIN:IsActive() end

-- GravityUI look ("line" style): a dark box with the texts, the progress as
-- a thin bar in the accent (or the ability's BigWigs) color along the bottom
-- edge. BigWigs' own fill stays (it drives the timer) but is transparent;
-- our line is anchored to its fill texture, so it follows without scripts.
-- "full" style: the whole bar filled flat in the color.
local bwColor = U.WeakTable()     -- bar -> last color BigWigs set
local LINE_PX = 7                 -- default height of the progress line (physical pixels)

local function Mode() return SKIN:DB().barStyle == "full" and "full" or "line" end

local function Paint(bar, r, g, b)
    local sb = bar.candyBarBar
    local e = extras[bar]
    colorGuard = true
    if Mode() == "line" and e and e.line then
        pcall(sb.SetStatusBarColor, sb, r, g, b, 0)
        e.line:SetVertexColor(r, g, b, 1)
        e.line:Show()
        if e.track then
            -- neutral track (a tinted one looked muddy under the colored line)
            e.track:SetVertexColor(1, 1, 1, 0.10)
            e.track:Show()
        end
    else
        pcall(sb.SetStatusBarColor, sb, r, g, b, 1)
        if e and e.line then e.line:Hide() end
        if e and e.track then e.track:Hide() end
    end
    colorGuard = false
end

-- accent instead of BigWigs' default colors; own BigWigs colors stay
local function Recolor(bar, r, g, b)
    if colorGuard or not styled[bar] or not Active() then return end
    local sb = bar.candyBarBar
    if not sb then return end
    if r == nil then
        local last = bwColor[bar]
        if last then
            r, g, b = last[1], last[2], last[3]
        else
            local ok, cr, cg, cb = pcall(sb.GetStatusBarColor, sb)
            if not ok then return end
            r, g, b = cr, cg, cb
        end
    end
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return end
    bwColor[bar] = { r, g, b }
    if SKIN:DB().barColor ~= "bigwigs" and IsDefaultColor(r, g, b) then
        r, g, b = T:Accent()
    end
    Paint(bar, r, g, b)
end

-- readable texts: theme font with outline (the size stays BigWigs' setting)
local function StyleText(fs)
    if not fs or not fs.GetFont then return end
    local _, size = fs:GetFont()
    size = (type(size) == "number" and size > 0) and size or 12
    local p, s, f = US:FontPath(size, "OUTLINE")
    pcall(fs.SetFont, fs, p, s, f)
    pcall(fs.SetShadowColor, fs, 0, 0, 0, 0.8)
    pcall(fs.SetShadowOffset, fs, 1, -1)
end

local function Border(frame, r, g, b)
    GUI:CreateBackdrop(frame)
    GUI:SetBackdropColor(frame, 0, 0, 0, 0)
    GUI:SetBorderSize(frame, 1)
    GUI:SetBorderColor(frame, r, g, b, 1)
end

local function ApplyStyle(bar)
    styled[bar] = true
    if not Active() then return end
    local br, bg, bb = T:Color("border")
    local pr, pg, pb = T:Color("panel")
    -- flat texture (no shading), dark panel-colored background
    if bar.SetTexture then pcall(bar.SetTexture, bar, GUI.Media.tex.white) end
    local back = bar.candyBarBackground
    if back then
        pcall(back.SetTexture, back, GUI.Media.tex.white)
        pcall(back.SetVertexColor, back, pr * 0.7, pg * 0.7, pb * 0.7, math.max(0, math.min(1, tonumber(SKIN:DB().bgAlpha) or 0.65)))
    end
    StyleText(bar.candyBarLabel)
    StyleText(bar.candyBarDuration)
    -- pixel border around the bar
    Border(bar, br, bg, bb)
    local e = extras[bar]
    if not e then
        e = { frame = CreateFrame("Frame", nil, bar) }
        local sh = bar:CreateTexture(nil, "BACKGROUND", nil, -8)
        sh:SetTexture(GUI.Media.tex.shadow)
        if sh.SetTextureSliceMargins then
            sh:SetTextureSliceMargins(16, 16, 16, 16)
            sh:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
        end
        sh:SetPoint("TOPLEFT", bar, "TOPLEFT", -5, 5)
        sh:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 5, -5)
        sh:SetVertexColor(0, 0, 0, 0.45)
        e.shadow = sh
        if bar.candyBarBar then
            -- track: the full line width in a neutral light grey (what is left
            -- of the timer), the colored line on top
            local track = bar.candyBarBar:CreateTexture(nil, "OVERLAY", nil, 5)
            track:SetTexture(GUI.Media.tex.white)
            e.track = track
            local line = bar.candyBarBar:CreateTexture(nil, "OVERLAY", nil, 6)
            line:SetTexture(GUI.Media.tex.white)
            e.line = line
        end
        extras[bar] = e
    end
    e.shadow:Show()
    if e.line and bar.candyBarBar then
        local sb = bar.candyBarBar
        local fill = sb:GetStatusBarTexture()
        e.line:ClearAllPoints()
        e.line:SetPoint("BOTTOMLEFT", sb, "BOTTOMLEFT", 0, 0)
        e.line:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT", 0, 0)
        local h = GUI:Pixel(bar) * math.max(1, math.min(16, tonumber(SKIN:DB().progressHeight) or LINE_PX))
        e.line:SetHeight(h)
        if e.track then
            e.track:ClearAllPoints()
            e.track:SetPoint("BOTTOMLEFT", sb, "BOTTOMLEFT", 0, 0)
            e.track:SetPoint("BOTTOMRIGHT", sb, "BOTTOMRIGHT", 0, 0)
            e.track:SetHeight(h)
        end
    end
    -- icon: cropped, own thin border
    local icon = bar.candyBarIconFrame
    if icon then
        pcall(icon.SetTexCoord, icon, 0.08, 0.92, 0.08, 0.92)
        e.frame:ClearAllPoints()
        e.frame:SetAllPoints(icon)
        e.frame:SetFrameLevel(bar:GetFrameLevel() + 2)
        Border(e.frame, br, bg, bb)
        e.frame:SetShown(icon:IsShown())
    end
    -- color: BigWigs sets / changes it (emphasize) through bar:SetColor
    if not colorHooked[bar] and type(bar.SetColor) == "function" then
        colorHooked[bar] = true
        hooksecurefunc(bar, "SetColor", function(b, r, g, bl) Recolor(b, r, g, bl) end)
    end
    Recolor(bar)
end

local function BarStopped(bar)
    styled[bar] = nil
    bwColor[bar] = nil
    local e = extras[bar]
    if e then
        e.frame:Hide()
        if e.shadow then e.shadow:Hide() end
        if e.line then e.line:Hide() end
        if e.track then e.track:Hide() end
    end
    local d = GUI:GetBackdrop(bar)
    if d then GUI:SetBorderSize(bar, 0) end
    local icon = bar.candyBarIconFrame
    if icon then pcall(icon.SetTexCoord, icon, 0, 1, 0, 1) end
end

local function Register()
    if registered then return end
    local api = rawget(_G, "BigWigsAPI")
    if not (api and type(api.RegisterBarStyle) == "function") then return end
    local ok, err = pcall(api.RegisterBarStyle, api, STYLE_KEY, {
        apiVersion = 1,
        version = 1,
        barSpacing = 3,
        barHeight = 20,
        GetSpacing = function() return 3 end,
        ApplyStyle = function(bar) local ok2, e = pcall(ApplyStyle, bar) if not ok2 then US.Report(e) end end,
        BarStopped = function(bar) local ok2, e = pcall(BarStopped, bar) if not ok2 then US.Report(e) end end,
        GetStyleName = function() return "GravityUI" end,
    })
    if ok then registered = true elseif US.Report then US.Report(err) end
end

SKIN = US:RegisterSkin({
    key = "bigwigs", label = "BigWigs Bars", order = 90,
    desc = "A \"GravityUI\" bar style for BigWigs: flat bars in the accent color, pixel borders, cropped icons.",
    group = "windows",
    addon = "BigWigs",
    default = "gravity",
    defaults = {
        barColor = "accent",   -- accent | bigwigs
        barStyle = "line",     -- line (dark box, thin progress line) | full (flat filled bar)
        progressHeight = 7,    -- progress line height in physical pixels (line style)
        bgAlpha = 0.65,        -- opacity of the dark bar background
    },
    note = "Choose it in BigWigs: /bw > Bars > Style > \"GravityUI\". Fonts and bar sizes stay BigWigs' settings "
        .. "(the Gravity fonts can be picked there).",

    setup = function() Register() end,
    apply = function() Register() end,
    restore = function() end,

    options = function(L, ref, H)
        local S = L:Section("BigWigs Bars")
        S:Dropdown("Bar style", {
            { value = "line", text = "Dark box, progress line" },
            { value = "full", text = "Filled bar (flat)" },
        }, H.Get(ref, "barStyle"), H.Set(ref, "barStyle"),
            "Dark box: the texts on a dark background, the progress as a thin line in the bar color along the bottom. "
            .. "Filled bar: the whole bar fills flat in the color.")
        S:DependsOn(S:Slider("Progress line height", 1, 16, 1, H.Get(ref, "progressHeight"), H.Set(ref, "progressHeight"),
            "Height of the progress line in the dark box style (physical pixels). New bars use it.", W.PX),
            function() return ref().barStyle ~= "full" end)
        S:Slider("Background opacity", 0, 1, 0.05, H.Get(ref, "bgAlpha"), H.Set(ref, "bgAlpha"),
            "Opacity of the dark background behind the texts. New bars use it.", W.PCT)
        S:Dropdown("Bar color", {
            { value = "accent",  text = "Accent (unless set in BigWigs)" },
            { value = "bigwigs", text = "BigWigs colors" },
        }, H.Get(ref, "barColor"), H.Set(ref, "barColor"),
            "Accent: bars use the accent color; abilities you gave their own color in BigWigs (and changed global "
            .. "bar colors) keep it. BigWigs colors: all colors as BigWigs sets them.")
        H.Note(S, "Changes apply to new bars. Pick the style in BigWigs: /bw > Bars > Style > \"GravityUI\". "
            .. "Bar width and height (also for emphasized bars) are BigWigs settings: /bw > Bars.")
    end,
})
