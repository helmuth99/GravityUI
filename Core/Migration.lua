-------------------------------------------------------------------------------
-- GravityUI - First-start migration
--
-- On the very first start of v2 (account-wide flag global.migration) a single
-- welcome window is shown (Options/Welcome.lua). If data of GravityUI v1 is
-- available, it offers to import it. "Import" does, in one go:
--   1. converts the chosen v1 profile(s) into NEW v2 profile(s) (never
--      overwrites, never deletes v1 data) and keeps the character -> profile
--      assignments of v1,
--   2. silently adds every setting that can be mapped from the external UI
--      suite v1 was used together with ("legacy_eui", only while its base
--      addon is loaded) for modules GravityUI v2 provides itself,
--   3. turns off the addon modules of that suite which v2 replaces (for all
--      characters) and asks for a reload.
--
-- Merge rule (documented for every converter):
--   * legacy_eui converters run first, v1 converters run second; a value
--     written by a v1 converter wins.
--   * v1 converters only write features v1 actually owned and had switched on
--     (theme, fonts, colors, its own action bars / tracked bars / cooldown
--     text, UI scale ...). Modules v1 never had (unit frames, cooldown icon
--     groups, class resources) come from legacy_eui alone.
--
-- Converter registry (later modules add their own converters):
--   GUI:RegisterMigrator("nameplates", {
--       label          = "Nameplates",
--       order          = 50,
--       fromEUI        = function(eui, profileOut, ctx) end,   -- per profile
--       fromV1         = function(v1, profileOut, ctx) end,    -- per profile
--       globalFromEUI  = function(eui, globalOut, ctx) end,    -- account-wide, once
--       globalFromV1   = function(v1, globalOut, ctx) end,     -- account-wide, once
--       replacesAddons = { "<folder name>" },  -- turned off after an import
--       available      = function() return true end,           -- v2 side exists?
--       aliases        = { "np" },             -- optional extra names for /gui import
--   })
--   eui = { root, profile, addons, layout, name } (see M:EUIProfileData)
--   v1  = the v1 AceDB profile table; ctx.v1db / ctx.v1Global for the rest.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local M = {}
GUI.Migration = M

M.VERSION = 1
M.ALL = "__all"

-- base addon of the external suite (data source; never turned off while any
-- other module of it stays enabled)
local EUI_BASE = "EllesmereUI"
local EUI_PREFIX = "^EllesmereUI"

-------------------------------------------------------------------------------
-- Registry
-------------------------------------------------------------------------------
M.migrators = {}
local byKey = {}

function GUI:RegisterMigrator(key, def)
    assert(type(key) == "string" and type(def) == "table", "RegisterMigrator(key, def)")
    def.key = key
    def.label = def.label or key
    def.order = def.order or 100
    if byKey[key] then
        for i, d in ipairs(M.migrators) do
            if d == byKey[key] then table.remove(M.migrators, i) break end
        end
    end
    byKey[key] = def
    M.migrators[#M.migrators + 1] = def
    table.sort(M.migrators, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.key < b.key
    end)
    return def
end

function M:GetMigrator(key)
    return byKey[key]
end

local function IsAvailable(def)
    if not def.available then return true end
    local ok, res = pcall(def.available)
    return ok and res and true or false
end

-------------------------------------------------------------------------------
-- Shared conversion helpers (used by Core/Migrators/*.lua)
-------------------------------------------------------------------------------
local H = {}
M.H = H

function H.Num(v, fallback)
    v = tonumber(v)
    if v == nil or v ~= v then return fallback end
    return v
end

function H.Bool(v, fallback)
    if v == nil then return fallback end
    return v and true or false
end

function H.Clamp(v, lo, hi)
    v = tonumber(v)
    if not v then return nil end
    return math.min(math.max(v, lo), hi)
end

-- { r=, g=, b=, a= } | { 1, 2, 3, 4 } | r, g, b -> { r, g, b [, a] }
function H.Color(c, withAlpha)
    if type(c) ~= "table" then return nil end
    local r = H.Num(c.r or c[1])
    local g = H.Num(c.g or c[2])
    local b = H.Num(c.b or c[3])
    if not (r and g and b) then return nil end
    if withAlpha then
        return { r, g, b, H.Num(c.a or c[4], 1) }
    end
    return { r, g, b }
end

-- LibSharedMedia names may carry a source prefix ("sm:Name", "smf:Name")
function H.Media(name)
    if type(name) ~= "string" or name == "" then return nil end
    local stripped = name:gsub("^smf?:", "")
    if stripped == "" then return nil end
    return stripped
end

-- 0-100 percent or 0-1 fraction -> 0-1
function H.Alpha(v)
    v = H.Num(v)
    if not v then return nil end
    if v > 1 then v = v / 100 end
    return math.min(math.max(v, 0), 1)
end

-- nested set: H.Set(t, "units.player.width", 240)
function H.Set(t, path, value)
    if value == nil then return end
    local node = t
    local parts = {}
    for p in path:gmatch("[^%.]+") do parts[#parts + 1] = p end
    for i = 1, #parts - 1 do
        local k = parts[i]
        if type(node[k]) ~= "table" then node[k] = {} end
        node = node[k]
    end
    node[parts[#parts]] = value
end

function H.Get(t, path)
    local node = t
    for p in path:gmatch("[^%.]+") do
        if type(node) ~= "table" then return nil end
        local v = node[p]
        if v == nil then v = node[tonumber(p) or p] end
        node = v
    end
    return node
end

function H.Section(profile, key)
    if type(profile[key]) ~= "table" then profile[key] = {} end
    return profile[key]
end

-------------------------------------------------------------------------------
-- Context: one per created profile
-------------------------------------------------------------------------------
local Ctx = {}
Ctx.__index = Ctx

local function PhysicalSize()
    if GetPhysicalScreenSize then
        local w, h = GetPhysicalScreenSize()
        if h and h > 0 then return w or (h * 16 / 9), h end
    end
    return 1920, 1080
end
local function PhysicalHeight()
    local _, h = PhysicalSize()
    return h
end

function M:NewContext(info)
    local ctx = setmetatable({}, Ctx)
    for k, v in pairs(info or {}) do ctx[k] = v end
    ctx.report = ctx.report or {}
    if not ctx.physH then ctx.physW, ctx.physH = PhysicalSize() end
    ctx.targetScale = ctx.targetScale or self:TargetScale()
    ctx.scales = ctx.scales or {}
    return ctx
end

-- UI scale v2 will run with after the reload (set by the global migrators)
function M:TargetScale(globalOverride)
    local g = globalOverride or (GUI.db and GUI.db.global) or {}
    local s = g.uiscale
    if type(s) == "table" then
        if s.mode == "pixel" then return 768 / PhysicalHeight() end
        if s.mode == "custom" and tonumber(s.scale) then return tonumber(s.scale) end
    end
    if UIParent and UIParent.GetScale then
        local cur = UIParent:GetScale()
        if cur and cur > 0 then return cur end
    end
    return 1
end

-- size of one physical pixel in target UI units
function Ctx:Pixel()
    return 768 / self.physH / (self.targetScale or 1)
end

-- UI units of a source ("v1" | "eui") -> UI units of the target (same physical size)
function Ctx:Scale(v, src)
    v = tonumber(v)
    if not v then return nil end
    local s = self.scales and self.scales[src] or self.targetScale or 1
    return v * s / (self.targetScale or 1)
end

function Ctx:Snap(v)
    local px = self:Pixel()
    return U.Round(U.Round((v or 0) / px) * px, 4)
end

-- position in our mover format; offsets are UI units of the source src
function Ctx:Pos(src, point, rel, relPoint, x, y, extra)
    local pos = {
        point = point or "CENTER",
        rel = rel or "UIParent",
        relPoint = relPoint or point or "CENTER",
        x = self:Snap(self:Scale(x or 0, src)),
        y = self:Snap(self:Scale(y or 0, src)),
        auto = false,
    }
    if extra then for k, v in pairs(extra) do pos[k] = v end end
    return pos
end

function Ctx:SetMover(profile, key, pos)
    if not pos then return end
    H.Section(profile, "movers")[key] = pos
end

local function Bucket(ctx, module)
    local r = ctx.report[module]
    if not r then
        r = { mapped = {}, unmapped = {} }
        ctx.report[module] = r
    end
    return r
end

function Ctx:Mapped(module, src, dst)
    local r = Bucket(self, module)
    r.mapped[#r.mapped + 1] = dst and (tostring(src) .. " -> " .. tostring(dst)) or tostring(src)
end

function Ctx:Unmapped(module, src, why)
    local r = Bucket(self, module)
    r.unmapped[#r.unmapped + 1] = why and (tostring(src) .. " (" .. why .. ")") or tostring(src)
end

-- copy a value if present; returns true when something was written
function Ctx:Copy(module, srcTbl, srcKey, dstTbl, dstPath, conv)
    if type(srcTbl) ~= "table" then return false end
    local v = srcTbl[srcKey]
    if v == nil then return false end
    if conv then v = conv(v) end
    if v == nil then
        self:Unmapped(module, srcKey, "invalid value")
        return false
    end
    H.Set(dstTbl, dstPath, v)
    self:Mapped(module, srcKey, dstPath)
    return true
end

-------------------------------------------------------------------------------
-- Sources
-------------------------------------------------------------------------------
local function IsLoaded(name)
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, name)
        return ok and loaded and true or false
    end
    return false
end
M.IsLoaded = IsLoaded

-- GravityUI v1 (AceDB). Available when v1 is loaded next to the dev build or
-- after the rename (GravityUI_DB listed in our own SavedVariables).
function M:V1DB()
    local db = rawget(_G, "GravityUI_DB")
    if type(db) ~= "table" or type(db.profiles) ~= "table" then return nil end
    return db
end

local function HasContent(t)
    return type(t) == "table" and next(t) ~= nil
end

-- v1 profiles that hold settings, sorted (the current character's first)
function M:V1Profiles()
    local db = self:V1DB()
    if not db then return {} end
    local list = {}
    for name, prof in pairs(db.profiles) do
        if HasContent(prof) then list[#list + 1] = name end
    end
    local mine = self:V1ProfileOf(U.PlayerKey())
    table.sort(list, function(a, b)
        if a == mine then return true end
        if b == mine then return false end
        return a < b
    end)
    return list
end

function M:V1ProfileOf(charKey)
    local db = self:V1DB()
    if not db then return nil end
    local keys = type(db.profileKeys) == "table" and db.profileKeys or {}
    local p = keys[charKey]
    if p and db.profiles[p] then return p end
    if db.profiles.Default then return "Default" end
    return nil
end

function M:HasV1()
    return #self:V1Profiles() > 0
end

-- external suite: only while its base addon is loaded
function M:EUIDB()
    if not IsLoaded(EUI_BASE) then return nil end
    local db = rawget(_G, "EllesmereUIDB")
    if type(db) ~= "table" or type(db.profiles) ~= "table" then return nil end
    return db
end

-- profile name the suite uses for this character
function M:EUIActiveProfile(db)
    db = db or self:EUIDB()
    if not db then return nil end
    local name = db.activeProfile
    if type(name) == "string" and type(db.profiles[name]) == "table" then return name end
    if type(db.profiles.Default) == "table" then return "Default" end
    return next(db.profiles)
end

-- resolved data handed to fromEUI converters
--   preferName: the v1 profile name (same-named profile of the suite wins)
function M:EUIProfileData(preferName)
    local db = self:EUIDB()
    if not db then return nil end
    local name = (preferName and type(db.profiles[preferName]) == "table") and preferName or self:EUIActiveProfile(db)
    local prof = name and db.profiles[name]
    if type(prof) ~= "table" then return nil end
    local addons = type(prof.addons) == "table" and prof.addons or {}
    local layout = type(prof.unlockLayout) == "table" and prof.unlockLayout or {}
    return {
        root = db,
        name = name,
        profile = prof,
        addons = addons,
        layout = layout,
        -- module data: profile copy first, the module's own SavedVariables as fallback
        Module = function(_, addonName)
            local d = addons[addonName]
            if type(d) == "table" then return d end
            local sv = rawget(_G, addonName .. "DB")
            if type(sv) == "table" and next(sv) ~= nil then
                if type(sv.profiles) == "table" and type(sv.profiles[name]) == "table" then return sv.profiles[name] end
                return sv
            end
            return nil
        end,
    }
end

-------------------------------------------------------------------------------
-- Import
-------------------------------------------------------------------------------
local function UniqueName(sv, base)
    base = (base and base ~= "") and base or "Imported"
    if not sv.profiles[base] then return base end
    local name = base .. " (v1)"
    local i = 2
    while sv.profiles[name] do
        name = ("%s (v1 %d)"):format(base, i)
        i = i + 1
    end
    return name
end

local function RunConverter(def, field, src, out, ctx, errors)
    local fn = def[field]
    if not fn or src == nil then return end
    local ok, err = pcall(fn, src, out, ctx)
    if not ok then
        errors[#errors + 1] = ("%s.%s: %s"):format(def.key, field, tostring(err))
        ctx:Unmapped(def.key, field, "converter error: " .. tostring(err))
        if geterrorhandler then geterrorhandler()(err) end
    end
end

-- builds one v2 profile table (sparse: only mapped values; defaults fill the
-- rest when the profile is loaded)
function M:BuildProfile(v1Name, ctx, errors)
    local v1db = self:V1DB()
    local v1 = v1db and v1Name and v1db.profiles[v1Name] or nil
    local eui = self:EUIProfileData(v1Name)
    local out = { movers = {}, modules = {} }
    ctx.v1db = v1db
    ctx.v1Global = v1db and v1db.global or nil
    ctx.v1Name = v1Name
    ctx.eui = eui
    for _, def in ipairs(self.migrators) do
        if IsAvailable(def) then
            RunConverter(def, "fromEUI", eui, out, ctx, errors)
            RunConverter(def, "fromV1", v1, out, ctx, errors)
        end
    end
    return out, eui
end

-- One converter (external suite only) into a fresh sparse table, without
-- touching profiles, addons or the first-start flag (dev / re-apply commands).
-- Returns out, ctx, errors - or nil, reason ("unknown" | "nosource").
function M:RunSingle(key)
    local def = byKey[key]
    if not def or not def.fromEUI or not IsAvailable(def) then return nil, "unknown" end
    local eui = self:EUIProfileData()
    if not eui then return nil, "nosource" end
    local target = self:TargetScale()
    local ctx = self:NewContext({ targetScale = target, scales = self:SourceScales(nil, target) })
    ctx.eui = eui
    local out, errors = { movers = {}, modules = {} }, {}
    RunConverter(def, "fromEUI", eui, out, ctx, errors)
    return out, ctx, errors
end

-- account-wide settings (UI scale, performance ...) - once per import
function M:BuildGlobal(v1Name, ctx, errors, globalOut)
    local v1db = self:V1DB()
    local v1 = v1db and v1Name and v1db.profiles[v1Name] or nil
    local eui = self:EUIProfileData(v1Name)
    ctx.v1db = v1db
    ctx.v1Global = v1db and v1db.global or nil
    ctx.eui = eui
    for _, def in ipairs(self.migrators) do
        if IsAvailable(def) then
            RunConverter(def, "globalFromEUI", eui, globalOut, ctx, errors)
            RunConverter(def, "globalFromV1", v1, globalOut, ctx, errors)
        end
    end
end

-- UI scales the sources saved their positions under: { v1 = n, eui = n }
-- (migrators may provide sourceScales(v1, eui) -> v1Scale, euiScale)
function M:SourceScales(v1Name, fallback)
    local v1db = self:V1DB()
    local v1 = v1db and v1Name and v1db.profiles[v1Name] or nil
    local eui = self:EUIProfileData(v1Name)
    local out = { v1 = fallback, eui = fallback }
    for _, def in ipairs(self.migrators) do
        if def.sourceScales and IsAvailable(def) then
            local ok, a, b = pcall(def.sourceScales, v1, eui)
            if ok then
                if tonumber(a) and tonumber(a) > 0 then out.v1 = tonumber(a) end
                if tonumber(b) and tonumber(b) > 0 then out.eui = tonumber(b) end
            end
        end
    end
    return out
end

-- opts.profile: v1 profile name or M.ALL
-- Returns result = { profiles = { {from, to} }, active, disabled = {..}, errors, report }
function M:Import(opts)
    opts = opts or {}
    local sv = GUI.sv
    local v1db = self:V1DB()
    local result = { profiles = {}, disabled = {}, errors = {}, reports = {} }
    if not (sv and v1db) then
        result.errors[1] = "no data of the previous version found"
        return result
    end

    local myKey = GUI.charKey or U.PlayerKey()
    local myV1 = self:V1ProfileOf(myKey)
    local sources = {}
    if opts.profile == self.ALL then
        sources = self:V1Profiles()
    else
        local want = opts.profile or myV1
        if not (want and v1db.profiles[want]) then want = self:V1Profiles()[1] end
        if want then sources[1] = want end
    end
    if #sources == 0 then
        result.errors[1] = "no profile to import"
        return result
    end

    -- account-wide first: the target UI scale decides how offsets are converted
    local globalSource = (opts.profile == self.ALL) and (myV1 or sources[1]) or sources[1]
    local gctx = self:NewContext({ report = {}, global = true })
    local globalOut = U.DeepCopy(sv.global or {})
    self:BuildGlobal(globalSource, gctx, result.errors, globalOut)
    local charValues = globalOut.__char
    globalOut.__char = nil
    local targetScale = self:TargetScale(globalOut)
    result.reports.__global = gctx.report

    local map = {}
    for _, src in ipairs(sources) do
        local name = UniqueName(sv, src)
        local ctx = self:NewContext({
            targetScale = targetScale,
            scales = self:SourceScales(src, targetScale),
            profileName = name,
        })
        local prof = self:BuildProfile(src, ctx, result.errors)
        sv.profiles[name] = prof
        map[src] = name
        result.profiles[#result.profiles + 1] = { from = src, to = name }
        result.reports[name] = ctx.report
        result.contexts = result.contexts or {}
        result.contexts[name] = ctx
    end

    -- account-wide values: write only what the converters changed
    for k, v in pairs(globalOut) do
        if not U.Equals(v, sv.global[k]) then sv.global[k] = v end
    end

    -- character -> profile assignments of v1
    local keys = type(v1db.profileKeys) == "table" and v1db.profileKeys or {}
    for char, p in pairs(keys) do
        if map[p] then sv.profileKeys[char] = map[p] end
    end
    local active = map[myV1] or result.profiles[1].to
    sv.profileKeys[myKey] = active
    result.active = active

    -- per-character values (e.g. auto spell queue window) for every character
    -- that now uses an imported profile
    if type(charValues) == "table" then
        local imported = {}
        for _, p in ipairs(result.profiles) do imported[p.to] = true end
        for char, p in pairs(sv.profileKeys) do
            if imported[p] then
                sv.char[char] = sv.char[char] or {}
                for k, v in pairs(charValues) do
                    if type(v) == "table" and type(sv.char[char][k]) == "table" then
                        for kk, vv in pairs(v) do sv.char[char][k][kk] = U.DeepCopy(vv) end
                    else
                        sv.char[char][k] = U.DeepCopy(v)
                    end
                end
            end
        end
    end

    -- replaced modules of the external suite
    result.disabled = self:DisableReplacedAddons()

    local g = sv.global
    g.migration = g.migration or {}
    g.migration.done = true
    g.migration.version = self.VERSION
    g.migration.imported = true
    g.migration.date = date and date("%Y-%m-%d %H:%M") or nil
    g.migration.profiles = {}
    for _, p in ipairs(result.profiles) do g.migration.profiles[#g.migration.profiles + 1] = p.to end
    self.lastResult = result
    return result
end

-- "Start fresh" / "Get started"
function M:MarkDone(imported)
    local g = GUI.sv and GUI.sv.global
    if not g then return end
    g.migration = g.migration or {}
    g.migration.done = true
    g.migration.version = self.VERSION
    if not imported then g.migration.skipped = true end
end

function M:IsDone()
    local g = GUI.sv and GUI.sv.global
    return g and type(g.migration) == "table" and g.migration.done == true
end

-------------------------------------------------------------------------------
-- Turning off replaced addons (all characters; takes effect after reload)
-------------------------------------------------------------------------------
local function AddonExists(name)
    if not (C_AddOns and C_AddOns.GetAddOnInfo) then return false end
    local ok, n = pcall(C_AddOns.GetAddOnInfo, name)
    return ok and type(n) == "string" and n ~= ""
end

-- enabled for this character (nil-safe for both argument orders)
local function IsEnabled(name)
    if not (C_AddOns and C_AddOns.GetAddOnEnableState) then return IsLoaded(name) end
    local player = UnitName and UnitName("player") or nil
    local ok, state = pcall(C_AddOns.GetAddOnEnableState, name, player)
    if ok and type(state) == "number" then return state > 0 end
    ok, state = pcall(C_AddOns.GetAddOnEnableState, player, name)
    if ok and type(state) == "number" then return state > 0 end
    return IsLoaded(name)
end

local function Disable(name)
    -- character nil = every character (like "All characters" in the AddOn
    -- list); the current character is set explicitly as well
    local ok1 = pcall(C_AddOns.DisableAddOn, name)
    local player = UnitName and UnitName("player") or nil
    local ok2 = player and pcall(C_AddOns.DisableAddOn, name, player)
    return ok1 or ok2
end

function M:ReplacedAddonList()
    local list, seen = {}, {}
    for _, def in ipairs(self.migrators) do
        if def.replacesAddons and IsAvailable(def) then
            for _, name in ipairs(def.replacesAddons) do
                if not seen[name] then
                    seen[name] = true
                    list[#list + 1] = name
                end
            end
        end
    end
    return list
end

function M:DisableReplacedAddons()
    local out = {}
    if not (C_AddOns and C_AddOns.DisableAddOn) then return out end
    local disabled = {}
    for _, name in ipairs(self:ReplacedAddonList()) do
        if AddonExists(name) and (IsEnabled(name) or IsLoaded(name)) then
            if Disable(name) then
                disabled[name] = true
                out[#out + 1] = name
            end
        end
    end
    -- the base addon only goes when none of its modules stays enabled
    if #out > 0 and AddonExists(EUI_BASE) and C_AddOns.GetNumAddOns then
        local keepBase = false
        local okN, n = pcall(C_AddOns.GetNumAddOns)
        for i = 1, (okN and n or 0) do
            local okI, name = pcall(C_AddOns.GetAddOnInfo, i)
            if okI and type(name) == "string" and name ~= EUI_BASE and name:find(EUI_PREFIX)
                and not disabled[name] and IsEnabled(name) then
                keepBase = true
                break
            end
        end
        if not keepBase and Disable(EUI_BASE) then out[#out + 1] = EUI_BASE end
    end
    return out
end

-------------------------------------------------------------------------------
-- First start trigger (after login, once everything is set up)
-------------------------------------------------------------------------------
function M:ShowWelcome(force)
    if not GUI.Welcome then return end
    if InCombatLockdown() then
        GUI:RegisterEvent("PLAYER_REGEN_ENABLED", M, function()
            GUI:UnregisterEvent("PLAYER_REGEN_ENABLED", M)
            M:ShowWelcome(force)
        end)
        return
    end
    GUI.Welcome:Show(force)
end

GUI:On("GUI_READY", M, function()
    if M:IsDone() then return end
    C_Timer.After(2, function() M:ShowWelcome() end)
end)

-------------------------------------------------------------------------------
-- Per-module import into the ACTIVE profile
--   /gui import                         list modules + sources with data
--   /gui import <module> [v1|eui|all]   import (default all = same order and
--                                        priority as the full migration)
--   /gui import <module> undo           restore the backup
-- Every registered migrator takes part (fromV1 / fromEUI / globalFrom*).
-- Profile sections are overlaid (lists replaced), movers per key, account-wide
-- keys and per-character values (current character) only where they change.
-- A backup of everything touched goes to global.importBackup[<key>].
-- Replaced addons are NOT turned off here (only a hint).
-------------------------------------------------------------------------------
M.SOURCE_HINT = {
    v1 = "GravityUI v1 data is not loaded: enable the addon 'GravityUI' (v1) in the AddOn list for one reload "
        .. "(this version stays enabled), then run the command again.",
    eui = "EllesmereUI data is not loaded: enable the addon 'EllesmereUI' (the base addon is enough) in the AddOn "
        .. "list for one reload, then run the command again.",
}
M.SOURCE_LABEL = { v1 = "GravityUI v1", eui = "EllesmereUI" }

local function Supports(def, src)
    if src == "v1" then return (def.fromV1 or def.globalFromV1) and true or false end
    return (def.fromEUI or def.globalFromEUI) and true or false
end

function M:SourceLoaded(src)
    if src == "v1" then return self:V1DB() ~= nil end
    return self:EUIDB() ~= nil
end

-- migrators usable for a single import
function M:ImportCandidates()
    local out = {}
    for _, def in ipairs(self.migrators) do
        if (Supports(def, "v1") or Supports(def, "eui")) and IsAvailable(def) then out[#out + 1] = def end
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end

-- module name lookup: exact (key, label, aliases, module name / key / label)
-- > prefix > initials of the label > abbreviation of the key
local function Norm(s) return (tostring(s or ""):lower():gsub("[^%w]", "")) end

local function Initials(label)
    local t = {}
    for w in tostring(label or ""):gmatch("%a+") do t[#t + 1] = w:sub(1, 1):lower() end
    return table.concat(t)
end

local function IsAbbreviation(short, long)
    local i = 1
    for c in long:gmatch(".") do
        if c == short:sub(i, i) then
            i = i + 1
            if i > #short then return true end
        end
    end
    return false
end

local function NamesOf(def)
    local names = { Norm(def.key), Norm(def.label) }
    for _, a in ipairs(def.aliases or {}) do names[#names + 1] = Norm(a) end
    for name, m in pairs(GUI.modules or {}) do
        if type(m) == "table" and (m.key == def.key or Norm(name) == Norm(def.key)) then
            names[#names + 1] = Norm(name)
            names[#names + 1] = Norm(m.key)
            if m.info and m.info.label then names[#names + 1] = Norm(m.info.label) end
        end
    end
    return names
end

-- returns def | nil, { candidates } (ambiguous) | nil
function M:FindMigrator(input)
    local q = Norm(input)
    if q == "" then return nil end
    local list = self:ImportCandidates()
    local tiers = {
        function(def) for _, n in ipairs(NamesOf(def)) do if n == q then return true end end end,
        function(def) for _, n in ipairs(NamesOf(def)) do if n:sub(1, #q) == q then return true end end end,
        function(def) return Initials(def.label) == q end,
        function(def) local k = Norm(def.key) return #q >= 2 and k:sub(1, 1) == q:sub(1, 1) and IsAbbreviation(q, k) end,
        function(def) return #q >= 2 and IsAbbreviation(q, Norm(def.key)) end,
    }
    for _, test in ipairs(tiers) do
        local hits = {}
        for _, def in ipairs(list) do if test(def) then hits[#hits + 1] = def end end
        if #hits == 1 then return hits[1] end
        if #hits > 1 then return nil, hits end
    end
    return nil
end

local function QuietRun(def, field, src, out, ctx, errors)
    local fn = def[field]
    if not fn or src == nil then return end
    local ok, err = pcall(fn, src, out, ctx)
    if not ok and errors then errors[#errors + 1] = ("%s.%s: %s"):format(def.key, field, tostring(err)) end
end

local function HasProfileData(out)
    for k, v in pairs(out) do
        if type(v) == "table" and next(v) ~= nil and k ~= "modules" then return true end
    end
    return false
end

-- Runs ONE migrator for the given sources ({ v1 = bool, eui = bool }) into
-- scratch tables. opts.light skips the layout pass (data check only).
function M:RunModule(def, sources, opts)
    opts = opts or {}
    local sv = GUI.sv
    local v1db = sources.v1 and self:V1DB() or nil
    local v1Name = v1db and self:V1ProfileOf(GUI.charKey or U.PlayerKey()) or nil
    local v1 = v1db and v1Name and v1db.profiles[v1Name] or nil
    local eui = sources.eui and self:EUIProfileData(v1Name) or nil
    local errors = {}
    local run = opts.light and QuietRun or RunConverter

    -- account-wide part first (it may set the UI scale positions convert to)
    local gctx = self:NewContext({ global = true })
    gctx.v1db, gctx.v1Global, gctx.eui = v1db, v1db and v1db.global or nil, eui
    local gOut = U.DeepCopy(sv.global or {})
    run(def, "globalFromEUI", eui, gOut, gctx, errors)
    run(def, "globalFromV1", v1, gOut, gctx, errors)
    local charValues = gOut.__char
    gOut.__char = nil

    local target = self:TargetScale(gOut)
    local ctx = self:NewContext({ targetScale = target, scales = self:SourceScales(v1Name, target),
                                  profileName = GUI.db and GUI.db.profileName })
    ctx.v1db, ctx.v1Global, ctx.v1Name, ctx.eui = v1db, v1db and v1db.global or nil, v1Name, eui
    if not opts.light then
        -- every other converter once on a scratch profile: elements of other
        -- modules get registered, so anchors resolve like in the full migration
        local scratch = { movers = {}, modules = {} }
        for _, d in ipairs(self.migrators) do
            if d ~= def and IsAvailable(d) then
                QuietRun(d, "fromEUI", eui, scratch, ctx)
                QuietRun(d, "fromV1", v1, scratch, ctx)
            end
        end
        ctx.report = {}
    end
    local out = { movers = {}, modules = {} }
    run(def, "fromEUI", eui, out, ctx, errors)
    run(def, "fromV1", v1, out, ctx, errors)

    local globalChanged = false
    for k, v in pairs(gOut) do
        if not U.Equals(v, sv.global[k]) then globalChanged = true break end
    end
    local hasData = HasProfileData(out) or globalChanged or (type(charValues) == "table" and next(charValues) ~= nil)
    return { profile = out, global = gOut, char = charValues, ctx = ctx, gctx = gctx, errors = errors,
             hasData = hasData, v1Name = v1Name, euiName = eui and eui.name }
end

-- sources of a migrator that are loaded AND hold data for it
function M:SourcesWithData(def)
    local out = {}
    for _, src in ipairs({ "v1", "eui" }) do
        if Supports(def, src) and self:SourceLoaded(src) then
            local ok, res = pcall(self.RunModule, self, def, { [src] = true }, { light = true })
            if ok and res.hasData then out[#out + 1] = src end
        end
    end
    return out
end

-- lines for "/gui import" without arguments
function M:ImportList()
    local items = {}
    for _, def in ipairs(self:ImportCandidates()) do
        local srcs = self:SourcesWithData(def)
        if #srcs > 0 then items[#items + 1] = ("%s (%s)"):format(def.key, table.concat(srcs, ", ")) end
    end
    local missing = {}
    for _, src in ipairs({ "v1", "eui" }) do
        if not self:SourceLoaded(src) then missing[#missing + 1] = self.SOURCE_HINT[src] end
    end
    return items, missing
end

local function IsArray(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n > 0 and n == #t
end

-- deep overlay: values replace, tables merge, lists are replaced as a whole
local function Overlay(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" and type(dst[k]) == "table" and not IsArray(v) and not IsArray(dst[k]) then
            Overlay(dst[k], v)
        else
            dst[k] = U.DeepCopy(v)
        end
    end
end

local function Copy(v)
    if v == nil then return false end
    return U.DeepCopy(v)
end

-- Live apply after an import / undo: only the affected parts refresh.
-- Modules owning a touched section (or the migrator's key) re-read it
-- (OnProfileChanged), theme / colors / movers re-apply; a touched section
-- without a known owner falls back to a full PROFILE_CHANGED.
local function RefreshModule(m)
    m.db = GUI.db.profile[m.key]
    if m:IsEnabled() and m.OnProfileChanged then
        local ok, err = pcall(m.OnProfileChanged, m)
        if not ok then geterrorhandler()(err) end
    end
end

function M.RefreshAfterImport(def, touched)
    local byModuleKey = {}
    for _, m in GUI:IterateModules() do byModuleKey[m.key] = m end
    local done, unknown = {}, false
    local function Module(k)
        local m = byModuleKey[k]
        if m and not done[m] then
            done[m] = true
            RefreshModule(m)
        end
        return m ~= nil
    end
    for k in pairs(touched.sections or {}) do
        if k == "theme" then
            if GUI.Theme then GUI.Theme:Changed() end
        elseif k == "colors" then
            if GUI.Colors then GUI.Colors:Apply() end
        elseif k ~= "movers" and not Module(k) then
            unknown = true
        end
    end
    for k in pairs(touched.global or {}) do Module(k) end
    Module(def.key)
    if next(touched.movers or {}) then GUI:ApplyAllMovers() end
    if unknown then GUI:Fire("PROFILE_CHANGED", GUI.db.profileName) end
    GUI:NotifySettingsChanged()
end

-- writes a RunModule result into the active profile; returns counts or nil
function M:ApplyModuleResult(def, res, sourcesUsed)
    local sv, db = GUI.sv, GUI.db
    local profile = db.profile
    local backup = { time = date and date("%Y-%m-%d %H:%M") or "", profile = db.profileName,
                     sources = sourcesUsed, sections = {}, movers = {}, global = {}, char = {} }
    local n = { sections = 0, positions = 0, global = 0, char = 0 }

    for k, v in pairs(res.profile) do
        if k == "movers" then
            profile.movers = profile.movers or {}
            for mk, pos in pairs(v) do
                backup.movers[mk] = Copy(profile.movers[mk])
                profile.movers[mk] = U.DeepCopy(pos)
                n.positions = n.positions + 1
            end
        elseif k ~= "modules" and type(v) == "table" and next(v) ~= nil then
            backup.sections[k] = Copy(profile[k])
            if type(profile[k]) ~= "table" then profile[k] = {} end
            Overlay(profile[k], v)
            local d = GUI.defaults.profile[k]
            if type(d) == "table" then U.MergeDefaults(profile[k], d) end
            n.sections = n.sections + 1
        end
    end
    for k, v in pairs(res.global) do
        if k ~= "importBackup" and not U.Equals(v, sv.global[k]) then
            backup.global[k] = Copy(sv.global[k])
            sv.global[k] = U.DeepCopy(v)
            n.global = n.global + 1
        end
    end
    if type(res.char) == "table" and db.char then
        for k, v in pairs(res.char) do
            backup.char[k] = Copy(db.char[k])
            if type(v) == "table" and type(db.char[k]) == "table" then Overlay(db.char[k], v) else db.char[k] = U.DeepCopy(v) end
            n.char = n.char + 1
        end
    end
    if n.sections + n.positions + n.global + n.char == 0 then return nil end
    sv.global.importBackup = sv.global.importBackup or {}
    sv.global.importBackup[def.key] = backup
    M.RefreshAfterImport(def, backup)
    return n
end

local function ReplacedHint(def)
    local on = {}
    for _, name in ipairs(def.replacesAddons or {}) do
        if IsLoaded(name) or IsEnabled(name) then on[#on + 1] = name end
    end
    if #on == 0 then return nil end
    return ("Still enabled: %s - turn it off in the AddOn list to avoid two versions running."):format(table.concat(on, ", "))
end

-- input: module name / alias; mode: "all" (default) | "v1" | "eui"
-- returns ok, message, unmappedList, hints
function M:ImportIntoActive(input, mode)
    mode = (mode == "v1" or mode == "eui") and mode or "all"
    local def, ambiguous = self:FindMigrator(input)
    if not def then
        if ambiguous then
            local keys = {}
            for _, d in ipairs(ambiguous) do keys[#keys + 1] = d.key end
            return false, ("'%s' is ambiguous: %s"):format(tostring(input), table.concat(keys, ", "))
        end
        return false, ("Unknown module '%s'. Type %s import for the list."):format(tostring(input), GUI.slash)
    end
    local hints = {}
    local sources, wanted = {}, (mode == "all") and { "eui", "v1" } or { mode }
    for _, src in ipairs(wanted) do
        if not Supports(def, src) then
            if mode ~= "all" then
                return false, ("'%s' has no converter for %s settings."):format(def.key, self.SOURCE_LABEL[src])
            end
        elseif not self:SourceLoaded(src) then
            if mode ~= "all" then return false, self.SOURCE_HINT[src] end
            hints[#hints + 1] = self.SOURCE_LABEL[src] .. " part skipped - " .. self.SOURCE_HINT[src]
        else
            sources[src] = true
        end
    end
    if not (sources.v1 or sources.eui) then
        if #hints == 0 then return false, ("Nothing to import for '%s'."):format(def.key) end
        local plain = {}
        for _, src in ipairs(wanted) do
            if Supports(def, src) and not self:SourceLoaded(src) then plain[#plain + 1] = self.SOURCE_HINT[src] end
        end
        return false, table.concat(plain, " ")
    end
    local res = self:RunModule(def, sources)
    local used = {}
    for _, src in ipairs({ "v1", "eui" }) do if sources[src] then used[#used + 1] = src end end
    if not res.hasData then
        return false, ("The %s data has no settings for '%s'."):format(table.concat(used, " / "), def.key), nil, hints
    end
    local n = self:ApplyModuleResult(def, res, used)
    if not n then return false, ("The source has no settings for '%s'."):format(def.key), nil, hints end
    local mapped, unmapped = 0, {}
    for _, rep in ipairs({ res.ctx.report, res.gctx.report }) do
        for _, r in pairs(rep or {}) do
            mapped = mapped + #(r.mapped or {})
            for _, u in ipairs(r.unmapped or {}) do unmapped[#unmapped + 1] = u end
        end
    end
    local rh = ReplacedHint(def)
    if rh then hints[#hints + 1] = rh end
    local parts = {}
    if n.sections > 0 then parts[#parts + 1] = n.sections .. " setting group(s)" end
    if n.positions > 0 then parts[#parts + 1] = n.positions .. " position(s)" end
    if n.global > 0 then parts[#parts + 1] = n.global .. " account-wide value(s)" end
    if n.char > 0 then parts[#parts + 1] = n.char .. " character value(s)" end
    local text = ("'%s' imported from %s into profile '%s': %s; %d mapped, %d not mapped%s."):format(
        def.key, table.concat(used, " + "), GUI.db.profileName, table.concat(parts, ", "), mapped, #unmapped,
        (#res.errors > 0) and (", " .. #res.errors .. " converter error(s)") or "")
    return true, text, unmapped, hints, def.key
end

function M:UndoImportInto(input)
    local def = self:FindMigrator(input)
    local key = def and def.key or Norm(input)
    local all = GUI.sv.global.importBackup
    local b = all and all[key]
    if type(b) ~= "table" then return false, ("Nothing to undo for '%s'."):format(key), key end
    if b.profile ~= GUI.db.profileName then
        return false, ("The backup belongs to profile '%s'. Switch to it first."):format(tostring(b.profile)), key
    end
    local profile = GUI.db.profile
    for k, v in pairs(b.sections or {}) do
        profile[k] = v and U.DeepCopy(v) or nil
        local d = GUI.defaults.profile[k]
        if profile[k] == nil and type(d) == "table" then profile[k] = U.DeepCopy(d) end
    end
    profile.movers = profile.movers or {}
    for mk, pos in pairs(b.movers or {}) do
        profile.movers[mk] = pos and U.DeepCopy(pos) or nil
    end
    for k, v in pairs(b.global or {}) do
        GUI.sv.global[k] = v and U.DeepCopy(v) or nil
        local d = GUI.defaults.global[k]
        if GUI.sv.global[k] == nil and type(d) == "table" then GUI.sv.global[k] = U.DeepCopy(d) end
    end
    if GUI.db.char then
        for k, v in pairs(b.char or {}) do
            GUI.db.char[k] = v and U.DeepCopy(v) or nil
            local d = GUI.defaults.char[k]
            if GUI.db.char[k] == nil and type(d) == "table" then GUI.db.char[k] = U.DeepCopy(d) end
        end
    end
    all[key] = nil
    M.RefreshAfterImport(def or { key = key }, b)
    return true, ("'%s' restored (backup of %s)."):format(key, tostring(b.time)), key
end
