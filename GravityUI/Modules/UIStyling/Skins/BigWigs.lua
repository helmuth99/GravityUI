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

-- accent instead of BigWigs' default colors
local function Recolor(bar, r, g, b)
    if colorGuard or not styled[bar] or not Active() then return end
    if SKIN:DB().barColor == "bigwigs" then return end
    local sb = bar.candyBarBar
    if not sb then return end
    if r == nil then
        local ok, cr, cg, cb = pcall(sb.GetStatusBarColor, sb)
        if not ok then return end
        r, g, b = cr, cg, cb
    end
    if not IsDefaultColor(r, g, b) then return end
    local ar, ag, ab = T:Accent()
    colorGuard = true
    pcall(sb.SetStatusBarColor, sb, ar, ag, ab, 1)
    colorGuard = false
end

local function Border(frame, r, g, b)
    GUI:CreateBackdrop(frame)
    GUI:SetBackdropColor(frame, 0, 0, 0, 0.55)
    GUI:SetBorderSize(frame, 1)
    GUI:SetBorderColor(frame, r, g, b, 1)
end

local function ApplyStyle(bar)
    styled[bar] = true
    if not Active() then return end
    local br, bg, bb = T:Color("border")
    -- bar texture + background
    local tex = T:Statusbar()
    if bar.SetTexture then pcall(bar.SetTexture, bar, tex) end
    local back = bar.candyBarBackground
    if back then
        pcall(back.SetTexture, back, tex)
        pcall(back.SetVertexColor, back, 0.06, 0.06, 0.07, 0.8)
    end
    -- border around the whole bar (icon included: BigWigs places the icon
    -- inside the bar frame)
    Border(bar, br, bg, bb)
    local d = GUI:GetBackdrop(bar)
    if d and d.bg then d.bg:SetAlpha(0) end      -- the candybar background already fills it
    -- icon: cropped, own thin border
    local icon = bar.candyBarIconFrame
    if icon then
        pcall(icon.SetTexCoord, icon, 0.08, 0.92, 0.08, 0.92)
        local e = extras[bar]
        if not e then
            e = { frame = CreateFrame("Frame", nil, bar) }
            extras[bar] = e
        end
        e.frame:ClearAllPoints()
        e.frame:SetAllPoints(icon)
        e.frame:SetFrameLevel(bar:GetFrameLevel() + 2)
        Border(e.frame, br, bg, bb)
        local ed = GUI:GetBackdrop(e.frame)
        if ed and ed.bg then ed.bg:SetAlpha(0) end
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
    local e = extras[bar]
    if e then e.frame:Hide() end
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
    },
    note = "Choose it in BigWigs: /bw > Bars > Style > \"GravityUI\". Fonts and bar sizes stay BigWigs' settings "
        .. "(the Gravity fonts can be picked there).",

    setup = function() Register() end,
    apply = function() Register() end,
    restore = function() end,

    options = function(L, ref, H)
        local S = L:Section("BigWigs Bars")
        S:Dropdown("Bar color", {
            { value = "accent",  text = "Accent (unless set in BigWigs)" },
            { value = "bigwigs", text = "BigWigs colors" },
        }, H.Get(ref, "barColor"), H.Set(ref, "barColor"),
            "Accent: bars use the accent color; abilities you gave their own color in BigWigs (and changed global "
            .. "bar colors) keep it. BigWigs colors: all colors as BigWigs sets them.")
        H.Note(S, "Changes apply to new bars. Pick the style in BigWigs: /bw > Bars > Style > \"GravityUI\".")
    end,
})
