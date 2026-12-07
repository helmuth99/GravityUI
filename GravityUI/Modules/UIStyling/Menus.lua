-------------------------------------------------------------------------------
-- GravityUI - UI Styling: menus
-- Blizzard's menu system (right-click / context menus, dropdown lists of
-- WowStyle dropdown buttons, unit menus): flat background + pixel border,
-- accent hover highlight, quiet dividers, accent titles, theme font and a
-- short fade-in.
--
-- How it hooks (taint-safe):
--   * EventRegistry "MenuProxy.OnShow" fires for every menu frame (root menus
--     and submenus) after Blizzard filled it. EventRegistry runs callbacks
--     through secureexecuterange, so nothing leaks back into Blizzard code.
--     No menu description callbacks are used (AddMenuAcquiredCallback would
--     put addon code into the menu pipeline).
--   * Menu frames are pooled: every show is skinned again (idempotent), our
--     regions live on own child frames (an open menu refuses new regions).
--   * Element frames are recolored only (existing highlight / divider /
--     font string regions); Blizzard re-creates them on every init, so a
--     disabled skin is gone with the next menu.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local pcall, select, type = pcall, select, type
local issecretvalue = issecretvalue or function() return false end

local Usable = US.Usable
local WHITE = GUI.Media.tex.white

-- Menu element regions are handed out by Blizzard's compositor: it swaps the
-- region's metatable for one whose __index reports every forbidden key
-- (SetFont, ...) through the error handler - even READING region.SetFont
-- errors, and pcall does not catch it. So: regions that still carry the
-- engine's own metatable get every call; compositor regions (foreign
-- metatable) never get the font calls, and nothing forbidden is indexed.
local probe = CreateFrame("Frame")
local BASE_MT = {
    FontString = getmetatable(probe:CreateFontString()),
    Texture    = getmetatable(probe:CreateTexture()),
    Frame      = getmetatable(probe),
}
local RISKY = { SetFont = true, SetFontObject = true, SetFontHeight = true }
local function Call(obj, kind, method, ...)
    if not obj then return false end
    if kind == "Frame" then   -- element frames (buttons): nothing forbidden we use
        local fn = obj[method]
        if type(fn) ~= "function" then return false end
        return pcall(fn, obj, ...)
    end
    local base = BASE_MT[kind]
    if not base then return false end
    if getmetatable(obj) ~= base then
        if RISKY[method] then return false end
        -- other keys pass the compositor; still only the engine's own method
        local fn = obj[method]
        if type(fn) ~= "function" or fn ~= base.__index[method] then return false end
        return pcall(fn, obj, ...)
    end
    return pcall(base.__index[method], obj, ...)
end

local skin
local seenMenus = U.WeakTable()       -- menu frame -> true (ReinitializeAll hooked)
local enterHooked = U.WeakTable()     -- element frame -> true
local animating = U.WeakTable()       -- menu frame -> start time

-------------------------------------------------------------------------------
-- Fade-in (own driver frame, runs only while a menu animates)
-------------------------------------------------------------------------------
local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self)
    local now = GetTime()
    local dur = math.max(0.01, (skin and skin:DB().duration) or 0.15)
    local any = false
    for menu, start in pairs(animating) do
        local p = (now - start) / dur
        if p >= 1 or not Usable(menu) then
            pcall(menu.SetAlpha, menu, 1)
            animating[menu] = nil
        else
            -- a menu that turned restricted refuses SetAlpha: never leave it half faded
            if not pcall(menu.SetAlpha, menu, p) then
                animating[menu] = nil
                pcall(menu.SetAlpha, menu, 1)
            else
                any = true
            end
        end
    end
    if not any then self:Hide() end
end)

local function Animate(menu)
    local db = skin:DB()
    -- 5.08: the fade could leave unit menus half transparent; off once (option stays)
    if not db.animV2 then
        db.animV2 = true
        db.animation = "none"
    end
    if db.animation ~= "fade" or animating[menu] then return end
    local ok, a = pcall(menu.GetAlpha, menu)
    if not ok or issecretvalue(a) then return end
    if not pcall(menu.SetAlpha, menu, 0) then return end
    -- the alpha must read back plain, else the fade can't be driven
    local ok2, a2 = pcall(menu.GetAlpha, menu)
    if not ok2 or issecretvalue(a2) then
        pcall(menu.SetAlpha, menu, 1)
        return
    end
    animating[menu] = GetTime()
    driver:Show()
    -- safety net: whatever happens to the driver, the menu ends fully visible
    C_Timer.After((db.duration or 0.15) + 0.2, function()
        animating[menu] = nil
        if menu then pcall(menu.SetAlpha, menu, 1) end
    end)
end

-------------------------------------------------------------------------------
-- Elements
-------------------------------------------------------------------------------
-- regions recolored while a menu is open (pooled: reset when it hides)
local touched = {}          -- region -> "vc" (vertex color) | "text" (text color)

local function Touch(region, kind)
    if region then touched[region] = kind end
end

local function ResetTouched()
    for region, kind in pairs(touched) do
        if kind == "vc" then
            Call(region, "Texture", "SetVertexColor", 1, 1, 1, 1)
        elseif kind == "text" then
            Call(region, "FontString", "SetTextColor", 1, 1, 1, 1)
        end
    end
    wipe(touched)
end

local function HoverColor(el)
    local hl = el.highlight
    if not (skin:DB().hover and Usable(hl)) then return end
    local r, g, b = T:Accent()
    Call(hl, "Texture", "SetTexture", WHITE)
    Call(hl, "Texture", "SetVertexColor", r, g, b, skin:DB().hoverAlpha or 0.25)
    Touch(hl, "vc")
end

local function SkinElement(el)
    if not Usable(el) then return end
    local db = skin:DB()
    if el.highlight then HoverColor(el) end
    if not enterHooked[el] then
        enterHooked[el] = true
        Call(el, "Frame", "HookScript", "OnEnter", function(e) if skin:IsActive() then HoverColor(e) end end)
    end
    local div = el.divider
    if db.dividers and Usable(div) then
        Call(div, "Texture", "SetTexture", WHITE)
        Call(div, "Texture", "SetVertexColor", 1, 1, 1, 0.09)
        Touch(div, "vc")
    end
    local fs = el.fontString
    if Usable(fs) then
        if db.font and US:DB().fonts.enabled then
            local ok, path, size, flags = Call(fs, "FontString", "GetFont")
            if ok and type(path) == "string" and not issecretvalue(size) then
                local p = US:FontPath(size or 12, flags or "")
                Call(fs, "FontString", "SetFont", p, size or 12, flags or "")
            end
        end
        -- titles: plain frames (no highlight) with a font string
        if db.titles and not el.highlight and not el.divider then
            local r, g, b = T:Accent()
            Call(fs, "FontString", "SetTextColor", r, g, b)
            Touch(fs, "text")
        end
    end
end

local function EachChild(frame, fn)
    local objs = { frame:GetChildren() }
    for i = 1, #objs do
        local c = objs[i]
        if c then fn(c) end
    end
end

-- Blizzard's menu background: pooled textures, faded on every show without
-- tracking (the pool resets them when the menu is released)
local function FadeMenuArt(menu)
    local SafeCall = US.SafeCall
    local objs = { menu:GetRegions() }
    for i = 1, #objs do
        local r = objs[i]
        if r and not US.own[r] then
            local ok, kind = SafeCall(r, "GetObjectType")
            if ok and kind == "Texture" then SafeCall(r, "SetAlpha", 0) end
        end
    end
end

-------------------------------------------------------------------------------
-- Menu frame
-------------------------------------------------------------------------------
-- a pooled menu frame that comes back restricted (e.g. an NPC unit menu in an
-- instance) still carries the box of the last skinned menu - it covered the
-- entries and made them look greyed out: hidden while the menu is restricted
local function HideOwnBox(menu)
    local box = skin and skin.GetBox and skin:GetBox(menu)
    if not box then return end
    for _, k in ipairs({ "bg", "title", "accent", "shadow", "ring", "under", "over" }) do
        local r = box[k]
        if r and r.Hide then pcall(r.Hide, r) end
    end
    for _, tex in pairs(box.border or {}) do pcall(tex.Hide, tex) end
end

local function SkinMenu(menu)
    if not (skin and skin:IsActive()) or not Usable(menu) then return false end
    -- probe: restricted menus answer secret / error on plain getters
    local ok, w = pcall(menu.GetWidth, menu)
    if not ok or issecretvalue(w) then
        HideOwnBox(menu)
        return false
    end
    FadeMenuArt(menu)
    skin:Box(menu, { kind = "window", child = true, accent = skin:DB().accent, title = false })
    EachChild(menu, function(c)
        if US.own[c] then return end
        if c == menu.ScrollBox then
            local target = c.ScrollTarget
            if Usable(target) then EachChild(target, function(row) EachChild(row, SkinElement) end) end
        elseif c ~= menu.ScrollBar then
            SkinElement(c)
        end
    end)
    if menu.ScrollBar then skin:ScrollBar(menu.ScrollBar) end
    if not seenMenus[menu] then
        seenMenus[menu] = true
        -- content refresh (e.g. a checkbox was clicked): elements are re-created
        if type(menu.ReinitializeAll) == "function" then
            pcall(hooksecurefunc, menu, "ReinitializeAll", function(m)
                if skin:IsActive() then C_Timer.After(0, function() SkinMenu(m) end) end
            end)
        end
    end
    return true
end

local function OnMenuShow(_, menu)
    if not (skin and skin:IsActive()) then return end
    -- pooled menu frames: never start from an alpha a previous menu left behind
    if not animating[menu] and menu then pcall(menu.SetAlpha, menu, 1) end
    -- restricted menus (secret geometry) are left alone, also not faded
    if SkinMenu(menu) then Animate(menu) end
    -- second pass: layouts that finish after the show
    C_Timer.After(0, function() SkinMenu(menu) end)
end

-- all menus closed: give recolored pooled regions their defaults back
local function OnMenuHide(_, menu)
    if animating[menu] then
        animating[menu] = nil
        if Usable(menu) then pcall(menu.SetAlpha, menu, 1) end
    end
    C_Timer.After(0, function()
        local mgr = Menu and Menu.GetManager and Menu.GetManager()
        local ok, open = false, false
        if mgr and mgr.IsAnyMenuOpen then ok, open = pcall(mgr.IsAnyMenuOpen, mgr) end
        if not (ok and open) then ResetTouched() end
    end)
end

-------------------------------------------------------------------------------
-- Registration
-------------------------------------------------------------------------------
local ANIM = { { value = "fade", text = "Fade in" }, { value = "none", text = "None" } }

skin = US:RegisterSkin({
    key = "menus", label = "Menus & Dropdown Lists", order = 10, group = "menus",
    desc = "Right-click menus, unit menus and the lists of dropdown buttons (Blizzard menu system).",
    defaults = {
        animation = "none", duration = 0.15,
        hover = true, hoverAlpha = 0.25,
        dividers = true, titles = true, font = true, accent = false,
    },
    note = "Menus follow the global background / border settings. Menu entries keep Blizzard's layout; only "
        .. "colors and the font face change.",
    setup = function(s)
        if EventRegistry and EventRegistry.RegisterCallback then
            EventRegistry:RegisterCallback("MenuProxy.OnShow", OnMenuShow, s)
            EventRegistry:RegisterCallback("MenuProxy.OnHide", OnMenuHide, s)
        end
    end,
    apply = function(s)
        -- reskin an open menu right away
        local mgr = Menu and Menu.GetManager and Menu.GetManager()
        if mgr and mgr.GetOpenMenu then
            local ok, menu = pcall(mgr.GetOpenMenu, mgr)
            if ok and menu then SkinMenu(menu) end
        end
    end,
    restore = function()
        for menu in pairs(animating) do
            if Usable(menu) then pcall(menu.SetAlpha, menu, 1) end
        end
        wipe(animating)
        ResetTouched()
    end,
    options = function(L, ref, H)
        local S = L:Section("Menus")
        S:Dropdown("Open animation", ANIM, H.Get(ref, "animation"), H.Set(ref, "animation"))
        S:Slider("Animation time", 0.05, 0.4, 0.01, H.Get(ref, "duration"), H.Set(ref, "duration"), "Seconds.", "%.2f")
        S:Toggle("Accent hover", H.Get(ref, "hover"), H.Set(ref, "hover"), "Highlight of the entry under the mouse in the accent color.")
        S:Slider("Hover strength", 0.05, 0.6, 0.05, H.Get(ref, "hoverAlpha"), H.Set(ref, "hoverAlpha"), nil, "%.2f")
        S:Toggle("Quiet dividers", H.Get(ref, "dividers"), H.Set(ref, "dividers"), "Thin, dim separator lines.")
        S:Toggle("Accent titles", H.Get(ref, "titles"), H.Set(ref, "titles"), "Menu headings in the accent color.")
        S:Toggle("Theme font", H.Get(ref, "font"), H.Set(ref, "font"), "Same size as Blizzard's, only the font face changes.")
        S:Toggle("Accent line", H.Get(ref, "accent"), H.Set(ref, "accent"), "Accent bar on top of every menu.")
    end,
})
