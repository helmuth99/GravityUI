-------------------------------------------------------------------------------
-- GravityUI - UI Styling
-- Reskins Blizzard windows, menus, popups and chat bubbles in the GravityUI
-- look (flat background, pixel border, accent line, theme font).
--
--   UIStyling.lua  module, defaults, style resolution, skin registry,
--                  addon-load dispatch, lifecycle
--   Kit.lua        skin primitives every skin uses (fade Blizzard art, box,
--                  buttons, tabs, scroll bars, edit boxes, icons, fonts) with
--                  change tracking, so most skins restore live
--   Menus.lua      Blizzard menu system (context menus, dropdown menus) and
--                  dropdown buttons: look, open animation, hover highlight
--   Popups.lua     static popups (StaticPopup1-4)
--   Bubbles.lua    chat bubbles (font, skin outside instances, CVars)
--   Skins\*.lua    one file per Blizzard window (group)
--   Options.lua    options page (Window Skins, Tooltips & Menus, Chat
--                  Bubbles, Skyriding link)
--
-- A skin registers itself with US:RegisterSkin (see below). Its look comes
-- from the global style settings (border, background, bar, accent line,
-- link color) plus the per-window preset ("gravity", "minimal", "off") and
-- the per-window overrides.
--
-- Taint rules (Midnight 12.x)
--   * nothing is written onto Blizzard frames or tables: every per-frame
--     state lives in weak tables, Blizzard functions are never replaced
--   * only hooksecurefunc / HookScript / EventRegistry / Menu callbacks
--   * Blizzard art is faded (SetAlpha 0), never re-parented; own textures
--     are created on the frames (regions, no Lua fields)
--   * frames that are protected in combat are only touched out of combat
--     (GUI:RunOOC); texts that may be secret are never read or compared
--   * no permanent OnUpdate: skins run once per frame (weak flag) and again
--     on theme / setting changes
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local T = GUI.Theme

local pcall, type, pairs, ipairs = pcall, type, pairs, ipairs

local function Override()
    return {
        bg = false, bgColor = { 0.07, 0.07, 0.07, 0.95 },      -- own background color
        border = "global", borderColor = { 1, 1, 1, 1 },        -- global | none | custom
        text = false, textColor = { 1, 1, 1, 1 },               -- own text color (titles / buttons)
    }
end

local US = GUI:NewModule("UIStyling", {
    label = "UI Styling",
    desc  = "Reskins Blizzard windows, menus, popups and chat bubbles in the GravityUI look.",
    key   = "uistyling",
    order = 67,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        disabled = false,                -- "Disable Window Skins" (per-window choices are kept)
        preset   = "gravity",            -- last choice of "Apply to all"
        -- border: pixel | none ; color: theme | accent | class | custom
        border     = { style = "pixel", size = 1, color = "theme", custom = { 0, 0, 0, 1 } },
        -- background: theme (theme window color) | custom ; alpha applies to both
        background = { style = "theme", color = { 0.067, 0.067, 0.067 }, alpha = 0.95 },
        titleBar   = true,               -- darker strip behind window titles
        shadow     = true,               -- soft shadow around windows
        -- status bars in windows: keep (Blizzard) | flat | theme | custom (texture) ; color: accent | class | custom | keep
        bar        = { style = "flat", texture = "", color = "accent", custom = { 0, 0.64, 1, 1 }, alpha = 0.95 },
        -- accent line on top of windows + underline of the active tab
        accentBar  = { enabled = true, color = "accent", custom = { 0, 0.64, 1, 1 }, size = 2, tabs = true },
        linkColor  = { enabled = true, color = "accent", custom = { 0, 0.64, 1, 1 } },  -- no option (yet); kept for migrated profiles
        radius     = 0,
        fonts      = { enabled = true, font = "", outline = "global" },              -- theme font on titles, buttons, tabs
        windows    = {},                 -- [skinKey] = { style = ..., override = {...}, ...skin defaults }
        bubbles    = {
            enabled = true, font = "", outline = "OUTLINE", size = 8,             -- bubble font
            skin = false, bgColor = { 0, 0, 0, 0.75 }, border = "accent", borderColor = { 0, 0, 0, 1 }, hideTail = true,
            compact = true, padding = 5,                                          -- box hugs the text
        },
        bubblesMigrated = false,         -- chat.bubbles moved here (one time, per profile)
    },
})

US.Override = Override
US.STYLES = {
    { value = "gravity", text = "GravityUI" },
    { value = "minimal", text = "Minimal" },
    { value = "off",     text = "Off (Blizzard)" },
}
US.STYLE_OK = { gravity = true, minimal = true, off = true }

function US:DB() return GUI.db.profile.uistyling end

-------------------------------------------------------------------------------
-- Colors (resolved from the global settings + per-window preset / overrides)
-------------------------------------------------------------------------------
local function ColorMode(mode, custom)
    if mode == "accent" then
        local r, g, b = T:Accent()
        return r, g, b, 1
    elseif mode == "class" then
        local _, class = UnitClass("player")
        local r, g, b = U.ClassColor(class)
        return r, g, b, 1
    end
    local c = type(custom) == "table" and custom or { 1, 1, 1, 1 }
    return c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1
end
US.ColorMode = ColorMode

-- background of a styled window: r, g, b, a
function US:Background(win)
    local db = self:DB()
    local o = win and win.override
    if o and o.bg then
        local c = o.bgColor or {}
        return c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 0.95
    end
    local bg = db.background
    local r, g, b
    if bg.style == "custom" then
        local c = bg.color or {}
        r, g, b = c[1] or 0, c[2] or 0, c[3] or 0
    else
        r, g, b = T:Color("bg")
    end
    local a = bg.alpha or 0.94
    if win and win.style == "minimal" then a = a * 0.8 end
    return r, g, b, a
end

-- border: r, g, b, a, size (physical pixels, 0 = none)
function US:Border(win)
    local db = self:DB()
    local o = win and win.override
    if win and win.style == "minimal" then return 0, 0, 0, 0, 0 end
    if o and o.border == "none" then return 0, 0, 0, 0, 0 end
    local size = db.border.size or 1
    if o and o.border == "custom" then
        local c = o.borderColor or {}
        return c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1, math.max(1, size)
    end
    if db.border.style == "none" or size <= 0 then return 0, 0, 0, 0, 0 end
    if db.border.color == "theme" then
        local r, g, b, a = T:Color("border")
        return r, g, b, a, size
    end
    local r, g, b, a = ColorMode(db.border.color, db.border.custom)
    return r, g, b, a, size
end

-- shadow / title strip of windows
function US:Shadow(win)
    if win and win.style == "minimal" then return false end
    return self:DB().shadow and true or false
end

function US:TitleBar(win)
    if win and win.style == "minimal" then return false end
    return self:DB().titleBar and true or false
end

-- accent line on top of windows: shown, r, g, b, size
function US:AccentBar(win)
    local ab = self:DB().accentBar
    if not ab.enabled or (win and win.style == "minimal") then return false end
    local r, g, b = ColorMode(ab.color, ab.custom)
    return true, r, g, b, ab.size or 2
end

-- text color override of a window (nil = keep the game's colors)
function US:TextColor(win)
    local o = win and win.override
    if o and o.text then
        local c = o.textColor or {}
        return c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1
    end
    return nil
end

-- status bars inside windows: texture (nil = keep), r, g, b, a (nil = keep)
function US:Bar()
    local bar = self:DB().bar
    if bar.style == "keep" then return nil end
    local tex = GUI.Media.tex.white
    if bar.style == "theme" then
        tex = T:Statusbar()
    elseif bar.style == "custom" then
        tex = (bar.texture and bar.texture ~= "") and GUI.Media:Statusbar(bar.texture) or T:Statusbar()
    end
    if bar.color == "keep" then return tex end
    local r, g, b = ColorMode(bar.color, bar.custom)
    if bar.color == "accent" then r, g, b = r * 0.8, g * 0.8, b * 0.8 end
    return tex, r, g, b, bar.alpha or 0.95
end

function US:FontPath(size, outline)
    local f = self:DB().fonts
    return T:Font(size, T:OutlineFlag(f.outline, outline), f.font)
end

-------------------------------------------------------------------------------
-- Skin registry
--   US:RegisterSkin({
--       key = "gamemenu", label = "Game Menu", desc = "...", order = 10,
--       group = "windows" | "menus",        -- options tab
--       addon = "Blizzard_InspectUI",       -- load-on-demand Blizzard addon (or list)
--       default = "gravity",                -- default preset
--       defaults = { ... },                 -- extra per-window settings
--       v1 = "styling.gamemenu.enabled", v1Default = true, -- v1 owns it -> stay off
--       combat = true,                      -- apply / restore only out of combat
--       setup = function(skin) end,         -- once (hooks), when first active
--       apply = function(skin) end,         -- (re)apply look, idempotent
--       restore = function(skin) end | "reload",  -- after the tracked changes are undone
--       options = function(S, ref, skin) end,     -- extra rows in the expanded window row
--       note = "...",                       -- limits shown in the options
--       retailOnly = true,                  -- or clients = { ... }: see GUI:ClientSupports
--   })
-------------------------------------------------------------------------------
US.skins, US.skinList = {}, {}

local Skin = {}
US.SkinMethods = Skin
local SkinMeta = { __index = Skin }

function US:RegisterSkin(def)
    assert(type(def) == "table" and def.key, "UIStyling: skin needs a key")
    assert(not self.skins[def.key], "UIStyling: duplicate skin " .. tostring(def.key))
    setmetatable(def, SkinMeta)
    def.group = def.group or "windows"
    def.order = def.order or 100
    def.default = def.default or "gravity"
    def.US = self
    local d = { style = def.default, override = Override() }
    if def.defaults then
        for k, v in pairs(def.defaults) do d[k] = U.DeepCopy(v) end
    end
    self.info.defaults.windows[def.key] = d
    self.skins[def.key] = def
    self.skinList[#self.skinList + 1] = def
    table.sort(self.skinList, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.key < b.key
    end)
    if self.ready then self:UpdateSkin(def) end
    return def
end

function US:GetSkin(key) return self.skins[key] end

function US:IterateSkins(group)
    local out = {}
    for _, s in ipairs(self.skinList) do
        if not group or s.group == group then out[#out + 1] = s end
    end
    return ipairs(out)
end

-- per-window settings (lazy: profile switches / resets keep working)
function Skin:DB()
    local w = US:DB().windows
    local d = w[self.key]
    if type(d) ~= "table" then
        d = U.DeepCopy(US.info.defaults.windows[self.key] or { style = self.default })
        w[self.key] = d
    end
    if type(d.override) ~= "table" then d.override = Override() end
    return d
end

function Skin:Style()
    local s = self:DB().style
    if not US.STYLE_OK[s] then s = self.default end
    return s
end

function Skin:V1Owned()
    if not self.v1 then return false end
    return GUI:IsV1FeatureActive(self.v1, self.v1Default ~= false)
end

-- false when the window does not exist on the running client (WoW Forever)
function Skin:IsSupported()
    return GUI:ClientSupports(self)
end

-- wanted by the settings (ignores load state)
function Skin:Wanted()
    if not US:IsEnabled() then return false end
    if not self:IsSupported() then return false end
    local db = US:DB()
    if db.disabled and self.group == "windows" then return false end
    if self:Style() == "off" then return false end
    if self:V1Owned() then return false end
    return true
end

-- styled right now (hooks check this before touching anything)
function Skin:IsActive()
    return self.applied == true and self:Wanted()
end

-- Edit Mode "Elements" list: an optional element (own position) of a skin.
--   US:OptionalElement("alerts", { key = moverKey, label = ..., desc = ...,
--       get = function(db) return db.customPosition end,
--       set = function(db, on) db.customPosition = on end })
-- Enabling writes the skin setting and re-applies the skin (same as its
-- options toggle); available only while the skin itself is active.
function US:OptionalElement(skinKey, def)
    if not GUI.RegisterOptionalMover then return end
    local function S() return US.skins[skinKey] end
    GUI:RegisterOptionalMover({
        position = true, key = def.key, label = def.label, desc = def.desc, page = "uistyling",
        isEnabled = function()
            local skin = S()
            return skin and def.get(skin:DB()) and true or false
        end,
        setEnabled = function(on)
            local skin = S()
            if not skin then return end
            def.set(skin:DB(), on and true or false)
            US:UpdateSkin(skin)
        end,
        isAvailable = function()
            local skin = S()
            if not skin then return false, "Not available" end
            if not US:IsEnabled() then return false, "Module UI Styling is off" end
            if not skin:IsSupported() then return false, "Not on this client" end
            if not skin:IsActive() then return false, "Skin \"" .. tostring(skin.label) .. "\" is off" end
            return true
        end,
    })
end

local function AddonsLoaded(addon)
    if not addon then return true end
    local list = type(addon) == "table" and addon or { addon }
    for _, name in ipairs(list) do
        if not (C_AddOns and C_AddOns.IsAddOnLoaded(name)) then return false end
    end
    return true
end

local reported = {}
local function Report(err)
    local key = tostring(err)
    if reported[key] then return end
    reported[key] = true
    geterrorhandler()(err)
end
US.Report = Report

function US:Call(skin, fnName, ...)
    local fn = skin[fnName]
    if type(fn) ~= "function" then return true end
    local ok, err = pcall(fn, skin, ...)
    if not ok then Report(err) end
    return ok
end

local function Activate(skin)
    if not skin.setupDone then
        skin.setupDone = true
        US:Call(skin, "setup")
    end
    skin.applied = true
    US:Call(skin, "apply")
end

local function Deactivate(skin)
    skin.applied = false
    if skin.restore == "reload" then
        skin:RestoreTracked()
        GUI:RequestReload()
        return
    end
    US:Call(skin, "restore")
    skin:RestoreTracked()
end

-- bring one skin in line with its settings
function US:UpdateSkin(skin)
    if not self.ready then return end
    local want = skin:Wanted() and AddonsLoaded(skin.addon)
    if skin.combat and InCombatLockdown() then
        GUI:RunOOC(function() US:UpdateSkin(skin) end, "uistyling-" .. skin.key)
        return
    end
    if want then
        Activate(skin)
    elseif skin.applied then
        Deactivate(skin)
    end
end

function US:UpdateAll()
    for _, skin in ipairs(self.skinList) do self:UpdateSkin(skin) end
end

-- v1 owns some windows: tell once which ones stay with v1
function US:CheckV1()
    if not GUI:IsV1Loaded() then return end
    local names = {}
    for _, skin in ipairs(self.skinList) do
        if skin:Style() ~= "off" and skin:V1Owned() then names[#names + 1] = skin.label end
    end
    if #names > 0 then
        GUI:NotifyV1Conflict("uistyling", "GravityUI v1 styles " .. table.concat(names, ", ")
            .. " - these stay with v1 until it is disabled there (v1: UI Styling, then /reload).")
    end
end

-------------------------------------------------------------------------------
-- Addon load dispatch (one listener for every load-on-demand window)
-------------------------------------------------------------------------------
local loader = {}
GUI:RegisterEvent("ADDON_LOADED", loader, function(_, _, name)
    if not US.ready or not US:IsEnabled() then return end
    for _, skin in ipairs(US.skinList) do
        local a = skin.addon
        local match = a == name
        if type(a) == "table" then
            for _, n in ipairs(a) do if n == name then match = true end end
        end
        if match then US:UpdateSkin(skin) end
    end
    GUI:Fire("UISTYLING_ADDON_LOADED", name)
end)

-------------------------------------------------------------------------------
-- Chat bubble settings moved here from the Chat module (one time per profile)
-------------------------------------------------------------------------------
function US:MigrateBubbles()
    local p = GUI.db and GUI.db.profile
    if not p then return end
    local db = p.uistyling
    if type(db) ~= "table" or db.bubblesMigrated then return end
    db.bubblesMigrated = true
    local old = type(p.chat) == "table" and p.chat.bubbles
    if type(old) == "table" then
        local b = db.bubbles
        if old.enabled ~= nil then b.enabled = old.enabled and true or false end
        if type(old.font) == "string" then b.font = old.font end
        if type(old.outline) == "string" then b.outline = old.outline end
        if type(old.size) == "number" then b.size = old.size end
        p.chat.bubbles = nil
    end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
-- every settings change lands here (debounced: slider drags re-apply once per frame)
local refreshPending = false
local function RefreshNow()
    refreshPending = false
    if not GUI.db or not US.ready then return end
    if US.RefreshFontObjects then US:RefreshFontObjects() end
    US:UpdateAll()
    if US.Bubbles then US.Bubbles:Apply() end
    GUI:Fire("UISTYLING_REFRESH")
end

function US:Refresh()
    if not GUI.db or not self.ready or refreshPending then return end
    refreshPending = true
    C_Timer.After(0, RefreshNow)
end

function US:OnInitialize()
    self:MigrateBubbles()
end

function US:OnEnable()
    self.ready = true
    self:CheckV1()
    self:UpdateAll()
    if self.Bubbles then self.Bubbles:Enable() end
end

function US:OnDisable()
    for _, skin in ipairs(self.skinList) do
        if skin.applied then
            if skin.combat and InCombatLockdown() then
                GUI:RunOOC(function() if not US:IsEnabled() and skin.applied then Deactivate(skin) end end,
                    "uistyling-" .. skin.key)
            else
                Deactivate(skin)
            end
        end
    end
    if self.Bubbles then self.Bubbles:Disable() end
end

function US:OnProfileChanged()
    self:MigrateBubbles()
    self:Refresh()
end

GUI:On("PROFILE_CHANGED", loader, function() US:MigrateBubbles() end)
GUI:On("THEME_CHANGED", US, function() if US:IsEnabled() then US:Refresh() end end)
GUI:On("COLORS_CHANGED", US, function() if US:IsEnabled() then US:Refresh() end end)
GUI:On("PIXEL_SCALE_CHANGED", US, function() if US:IsEnabled() then US:Refresh() end end)
GUI:On("PROFILE_SECTION_RESET", US, function(_, _, key)
    if key == "uistyling" and US:IsEnabled() then US:Refresh() end
end)
