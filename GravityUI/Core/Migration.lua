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
--       module         = "CooldownManager",   -- optional: v2 module (default: the one with key == def.key)
--       aliases        = { "np" },             -- optional extra names (unused)
--   })
--   eui = { root, profile, addons, layout, name } (see M:EUIProfileData)
--   v1  = the v1 AceDB profile table; ctx.v1db / ctx.v1Global for the rest.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local M = {}
GUI.Migration = M

-- 2: the external suite can be imported on its own (without v1 data)
M.VERSION = 2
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

local function IsAvailable(def)
    if not def.available then return true end
    local ok, res = pcall(def.available)
    return ok and res and true or false
end

-- v2 runs the migrator's module on this client? (WoW Forever: retail-only
-- modules stay off - their settings are still written, the replaced addons
-- of the suite are not turned off)
local function ClientSupported(def)
    if not GUI:ClientSupports(def) then return false end
    local m = (def.module and GUI:GetModule(def.module)) or (GUI.GetModuleByKey and GUI:GetModuleByKey(def.key))
    if m and m.IsSupported and not m:IsSupported() then return false end
    return true
end
M.ClientSupported = ClientSupported

-- addons of the suite that are never turned off: the WoW Forever essentials
-- have no counterpart in GravityUI. KEEP_ON lists more per client (WoW Forever:
-- the suite's window skins cover Forever windows GravityUI has no skin for yet).
local KEEP_ON = {
    forever = { EllesmereUIBlizzardSkin = true },
}
local function NeverDisable(name)
    if type(name) ~= "string" then return false end
    local keep = KEEP_ON[GUI.game]
    if keep and keep[name] then return true end
    return name:find("Forever", 1, true) ~= nil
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

-- GravityUI v1 (AceDB). GravityUI_DB is listed in our own SavedVariables (the
-- same SavedVariables file v1 used), so it is read without v1 being loaded.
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

-- profiles of the suite that hold module data, sorted (the active one first)
function M:EUIProfiles()
    local db = self:EUIDB()
    if not db then return {} end
    local list = {}
    for name, prof in pairs(db.profiles) do
        if type(name) == "string" and type(prof) == "table" and HasContent(prof.addons) then
            list[#list + 1] = name
        end
    end
    local active = self:EUIActiveProfile(db)
    table.sort(list, function(a, b)
        if a == active then return true end
        if b == active then return false end
        return a < b
    end)
    return list
end

function M:HasEUI()
    return #self:EUIProfiles() > 0
end

-- what the welcome window offers: "v1" (v1 + the suite as companion),
-- "eui" (only the suite) or nil
function M:ImportSource()
    if self:HasV1() then return "v1" end
    if self:HasEUI() then return "eui" end
    return nil
end

-------------------------------------------------------------------------------
-- Import
-------------------------------------------------------------------------------
local function UniqueName(sv, base, tag)
    base = (base and base ~= "") and base or "Imported"
    tag = tag or "v1"
    if not sv.profiles[base] then return base end
    local name = ("%s (%s)"):format(base, tag)
    local i = 2
    while sv.profiles[name] do
        name = ("%s (%s %d)"):format(base, tag, i)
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
            if not ClientSupported(def) and (eui or v1) then
                ctx:Unmapped(def.key, def.label, GUI.UNSUPPORTED_TEXT .. " - settings kept in the profile")
            end
        end
    end
    -- Frame Style is worked out from the converted values when the profile loads
    out.framestyle = { model = 0 }
    return out, eui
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
    if sv and not v1db and self:HasEUI() then return self:ImportEUI(opts) end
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

-- writes the per-character values of the global converters for every
-- character that now uses one of the imported profiles
local function ApplyCharValues(sv, charValues, result)
    if type(charValues) ~= "table" then return end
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

-- Only the external suite (no v1 data): its active profile (or opts.profile)
-- becomes a new profile. The suite uses one profile for the whole account,
-- so every character still on the untouched default profile gets it too.
function M:ImportEUI(opts)
    opts = opts or {}
    local sv = GUI.sv
    local result = { profiles = {}, disabled = {}, errors = {}, reports = {}, source = "eui" }
    local list = self:EUIProfiles()
    local src = opts.profile
    if not (src and tContains(list, src)) then src = list[1] end
    if not (sv and src) then
        result.errors[1] = "no settings to import found"
        return result
    end

    local gctx = self:NewContext({ report = {}, global = true })
    local globalOut = U.DeepCopy(sv.global or {})
    self:BuildGlobal(src, gctx, result.errors, globalOut)
    local charValues = globalOut.__char
    globalOut.__char = nil
    local targetScale = self:TargetScale(globalOut)
    result.reports.__global = gctx.report

    local name = UniqueName(sv, src, "imported")
    local ctx = self:NewContext({
        targetScale = targetScale,
        scales = self:SourceScales(src, targetScale),
        profileName = name,
    })
    local prof = self:BuildProfile(src, ctx, result.errors)
    sv.profiles[name] = prof
    result.profiles[1] = { from = src, to = name }
    result.reports[name] = ctx.report
    result.contexts = { [name] = ctx }

    for k, v in pairs(globalOut) do
        if not U.Equals(v, sv.global[k]) then sv.global[k] = v end
    end

    local myKey = GUI.charKey or U.PlayerKey()
    local default = GUI.DEFAULT_PROFILE or "Default"
    for char, p in pairs(sv.profileKeys) do
        if p == default then sv.profileKeys[char] = name end
    end
    sv.profileKeys[myKey] = name
    result.active = name
    ApplyCharValues(sv, charValues, result)

    result.disabled = self:DisableReplacedAddons()

    local g = sv.global
    g.migration = g.migration or {}
    g.migration.done = true
    g.migration.version = self.VERSION
    g.migration.imported = true
    g.migration.source = "eui"
    g.migration.date = date and date("%Y-%m-%d %H:%M") or nil
    g.migration.profiles = { name }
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
        if def.replacesAddons and IsAvailable(def) and ClientSupported(def) then
            for _, name in ipairs(def.replacesAddons) do
                if not seen[name] and not NeverDisable(name) then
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
    GUI:RunOOC(function() GUI.Welcome:Show(force) end, "migration-welcome")
end

-- users without v1 data who saw the welcome before the suite could be
-- imported on its own get the offer once more
function M:ShouldReoffer()
    local g = GUI.sv and GUI.sv.global
    local mig = g and g.migration
    if type(mig) ~= "table" or mig.imported then return false end
    if (tonumber(mig.version) or 1) >= 2 then return false end
    return not self:HasV1() and self:HasEUI()
end

GUI:On("GUI_READY", M, function()
    if M:IsDone() and not M:ShouldReoffer() then return end
    C_Timer.After(2, function() M:ShowWelcome(true) end)
end)
