-------------------------------------------------------------------------------
-- GravityUI - Extras: Aura Tracker
-- Your own list of buffs on you, shown as icons with swipe, remaining time,
-- stacks and a name above, plus a sound when one lands (and optionally when
-- it fades). Typical use: Power Infusion (10060), Pain Suppression, Blessing
-- of Sacrifice - whoever casts them. Edit Mode element "Aura Tracker"; only
-- active auras show (samples in Edit Mode and with the Test button).
--
-- Entries (profile.extras.auraTracker.entries, in display order):
--   { enabled, name, spells = "10060, 12345", showName, sound, removeSound }
-- The icon is the first spell's; the other ids count as the same aura.
--
-- Retail (12.x): aura data on you is secret in instanced combat, so no Lua
-- of ours reads it. The game draws it instead:
--   display  one engine aura container (CustomAuraContainerTemplate) on our
--            holder with one aura group per entry (HELPFUL, includeSpellIDs =
--            the entry's ids, one frame). The engine shows a group's button
--            only while a matching aura is up, packs the shown buttons in a
--            flow layout (growth direction from the settings) and drives the
--            Cooldown (SetDurationCooldown), the countdown text
--            (SetDurationText + NumericRuleFormatter) and the stack count
--            (SetApplicationCount) we hand it. Name, icon and border are
--            static parts, made in the button's creation window (Init).
--            A changed look builds a new container (out of combat).
--   sound    engine aura sounds (C_UnitAuras.AddAuraSound, trigger Added /
--            Removed, unit player, per spell id, throttled): the game plays
--            the file when the aura lands, also in M+ / raid combat. Must be
--            registered out of instanced combat: changes wait for its end.
-- 12.2: the count binding takes GUI.AuraCountFormatter122() (no "1" on auras
-- that never stack); nothing secret passes through our code.
-- Fallbacks (WoW Forever, or a client without the engine pieces): own icons
-- with a CooldownFrame fed from plain aura data, UNIT_AURA (addedAuras /
-- removedAuraInstanceIDs) for the sounds; secret values are skipped there.
-- No ticker, no OnUpdate: everything is event driven or engine side.
-------------------------------------------------------------------------------
local _, GUI = ...
local EX = GUI:GetModule("Extras")
if not EX then return end

local T = GUI.Theme
local U = GUI.Utils
local issecretvalue = issecretvalue or function() return false end
local pcall, type, ipairs, tonumber, tostring = pcall, type, ipairs, tonumber, tostring
local max, min, floor = math.max, math.min, math.floor

local PI_SPELL = 10060             -- Power Infusion
local SOUND_THROTTLE = 2           -- seconds: no second sound for the same entry
local TEST_TIME = 12               -- seconds the Test button shows the samples
local REBUILD_DELAY = 0.25         -- coalesce slider drags before a new container
local MAX_ENTRIES = 40

local AT = EX:RegisterExtra({
    key = "auraTracker",
    label = "Aura Tracker",
    order = 35,
    dynamic = true,                -- options tab rebuilds itself (entry list)
    desc = "Your own buffs as icons with remaining time and a sound when they land (Power Infusion, Pain Suppression, ...).",
    keywords = "aura tracker buff buffs power infusion pi pain suppression blessing of sacrifice external externals "
        .. "icon icons sound alert timer personal auras miniauras",
    defaults = {
        enabled = false,
        seeded = false,                -- Power Infusion added once on the first start
        entries = {},
        grow = "RIGHT",                -- RIGHT | LEFT | UP | DOWN
        iconSize = 40,
        spacing = 4,
        names = true,                  -- name above the icons (per entry: showName)
        nameSize = 12,
        swipe = true,
        reverse = true,                -- the dark part grows while the aura runs down
        swipeAlpha = 0.6,
        showTime = true,
        timeSize = 14,
        showCount = true,
        countSize = 12,
        font = "",
        outline = "OUTLINE",
        border = "theme",              -- theme | accent | class | custom | none
        borderCustom = { 0, 0, 0, 1 },
        soundChannel = "Master",
    },
    mover = { key = "EX_AuraTracker", label = "Aura Tracker", w = 40, h = 54,
              default = { "CENTER", "CENTER", 0, 180 } },
})

-------------------------------------------------------------------------------
-- Client pieces
-------------------------------------------------------------------------------
-- engine aura container (Retail): the display path for secret aura data
local function ContainerClient()
    return not GUI.isForever and C_UnitAuras ~= nil
end

-- engine aura sounds (Retail): the sound path for secret aura data
local function EngineSounds()
    local A, E = C_UnitAuras, Enum
    return not GUI.isForever and A ~= nil and type(A.AddAuraSound) == "function"
        and type(A.RemoveAuraSound) == "function" and E ~= nil and E.UnitAuraSoundTrigger ~= nil
end

local function LoadAuraContainer()
    local A = C_AddOns
    if A and A.IsAddOnLoaded and A.LoadAddOn and not A.IsAddOnLoaded("Blizzard_AuraContainer") then
        pcall(A.LoadAddOn, "Blizzard_AuraContainer")
    end
end

local function Plain(v) return v ~= nil and not issecretvalue(v) end

-------------------------------------------------------------------------------
-- Entries
-------------------------------------------------------------------------------
-- "10060, 12345 x" -> { 10060, 12345 } (valid positive ids, no duplicates)
local function ParseIDs(text)
    local out, seen = {}, {}
    for s in tostring(text or ""):gmatch("%d+") do
        local id = tonumber(s)
        if id and id > 0 and id < 2 ^ 31 and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    return out
end
AT.ParseIDs = ParseIDs

local function SpellName(id)
    local S = C_Spell
    if S and S.GetSpellName then
        local ok, n = pcall(S.GetSpellName, id)
        if ok and Plain(n) and n ~= "" then return n end
    end
    if GetSpellInfo then
        local ok, n = pcall(GetSpellInfo, id)
        if ok and Plain(n) and type(n) == "string" and n ~= "" then return n end
    end
    return nil
end

local function SpellIcon(id)
    local S = C_Spell
    if S and S.GetSpellTexture then
        local ok, t = pcall(S.GetSpellTexture, id)
        if ok and Plain(t) and t then return t end
    end
    if GetSpellTexture then
        local ok, t = pcall(GetSpellTexture, id)
        if ok and Plain(t) and t then return t end
    end
    return nil
end

function AT.NewEntry(name, spells, sound)
    return { enabled = true, name = name or "", spells = spells or "", showName = true,
             sound = sound or "None", removeSound = "None" }
end

function AT:PowerInfusionEntry()
    return AT.NewEntry("PI", tostring(PI_SPELL), "Gravity: Bam")
end

function AT:Entries()
    local db = self:DB()
    if type(db.entries) ~= "table" then db.entries = {} end
    return db.entries
end

function AT:AddEntry(e)
    local list = self:Entries()
    if #list >= MAX_ENTRIES then return false end
    list[#list + 1] = e
    return true
end

function AT:RemoveEntry(i)
    local list = self:Entries()
    if list[i] then table.remove(list, i) end
end

function AT:MoveEntry(i, delta)
    local list = self:Entries()
    local j = i + delta
    if not (list[i] and list[j]) then return false end
    list[i], list[j] = list[j], list[i]
    return true
end

-- the first start puts Power Infusion in (the reason this extra exists);
-- a list the user emptied later stays empty
function AT:Seed()
    local db = self:DB()
    if db.seeded then return end
    db.seeded = true
    if #self:Entries() == 0 then self:AddEntry(self:PowerInfusionEntry()) end
end

-- text above the icon: own name, else the first spell's name
function AT.EntryLabel(e, ids)
    local n = e and e.name
    if type(n) == "string" and n ~= "" then return n end
    ids = ids or ParseIDs(e and e.spells)
    return (ids[1] and SpellName(ids[1])) or ""
end

-- enabled entries with at least one id, in display order
function AT:ActiveList()
    local out, byId = {}, {}
    for i, e in ipairs(self:Entries()) do
        if type(e) == "table" and e.enabled ~= false then
            local ids = ParseIDs(e.spells)
            if #ids > 0 then
                local set = {}
                for _, id in ipairs(ids) do
                    set[id] = true
                    if not byId[id] then byId[id] = #out + 1 end
                end
                out[#out + 1] = {
                    src = i, ids = ids, set = set,
                    label = AT.EntryLabel(e, ids), showName = e.showName ~= false,
                    icon = SpellIcon(ids[1]),
                    sound = e.sound or "None", removeSound = e.removeSound or "None",
                }
            end
        end
    end
    return out, byId
end

-------------------------------------------------------------------------------
-- Look (resolved once per Apply; a changed fingerprint builds the engine
-- container again - its buttons are styled in their creation window only)
-------------------------------------------------------------------------------
local function Color(mode, custom)
    if mode == "accent" then return T:Accent() end
    if mode == "class" then
        local _, class = UnitClass("player")
        return U.ClassColor(class)
    end
    if mode == "custom" then
        local c = custom or { 0, 0, 0, 1 }
        return c[1] or 0, c[2] or 0, c[3] or 0
    end
    local r, g, b = T:Color("border")
    return r, g, b
end

local GROW = {
    RIGHT = { axis = "H", point = "LEFT",   dx = 1,  dy = 0,  gx = 1,  gy = -1 },
    LEFT  = { axis = "H", point = "RIGHT",  dx = -1, dy = 0,  gx = -1, gy = -1 },
    DOWN  = { axis = "V", point = "TOP",    dx = 0,  dy = -1, gx = 1,  gy = -1 },
    UP    = { axis = "V", point = "BOTTOM", dx = 0,  dy = 1,  gx = 1,  gy = 1 },
}

function AT:Look()
    local db = self:DB()
    local s = max(16, min(128, floor(tonumber(db.iconSize) or 40)))
    local anyName = false
    if db.names then
        for _, e in ipairs(self.list or {}) do
            if e.showName and e.label ~= "" then anyName = true break end
        end
    end
    local nameSize = max(6, min(32, floor(tonumber(db.nameSize) or 12)))
    local nameH = anyName and (nameSize + 4) or 0
    local L = {
        size = s, nameH = nameH, cw = s, ch = s + nameH,
        spacing = max(0, min(50, floor(tonumber(db.spacing) or 4))),
        grow = GROW[db.grow] or GROW.RIGHT,
        names = db.names and true or false, nameSize = nameSize,
        swipe = db.swipe and true or false, reverse = db.reverse and true or false,
        swipeAlpha = tonumber(db.swipeAlpha) or 0.6,
        showTime = db.showTime and true or false, timeSize = max(6, min(40, floor(tonumber(db.timeSize) or 14))),
        showCount = db.showCount and true or false, countSize = max(6, min(32, floor(tonumber(db.countSize) or 12))),
        font = db.font or "", outline = (db.outline ~= "global") and db.outline or nil,
        border = db.border ~= "none",
    }
    local br, bg, bb = Color(db.border, db.borderCustom)
    L.br, L.bg, L.bb = tonumber(br) or 0, tonumber(bg) or 0, tonumber(bb) or 0
    -- fingerprint of everything an engine button carries
    local parts = {
        s, nameH, L.spacing, tostring(db.grow), tostring(L.names), nameSize, tostring(L.swipe), tostring(L.reverse),
        L.swipeAlpha, tostring(L.showTime), L.timeSize, tostring(L.showCount), L.countSize, L.font,
        tostring(L.outline), tostring(L.border), L.br, L.bg, L.bb, tostring(T:Font(12)),
    }
    for _, e in ipairs(self.list or {}) do
        parts[#parts + 1] = table.concat(e.ids, ",") .. "|" .. e.label .. "|" .. tostring(e.showName) .. "|" .. tostring(e.icon)
    end
    L.sig = table.concat(parts, "#")
    return L
end

-- p.* parts in the current look (own icons: every settings change; engine
-- buttons: once, in their creation window)
local function Style(p, e, L)
    local box = p.box
    box:SetSize(L.size, L.size)
    GUI:SetBackdropColor(box, 0, 0, 0, 0.6)
    if L.border then
        GUI:SetBorderSize(box, 1)
        GUI:SetBorderColor(box, L.br, L.bg, L.bb, 1)
    else
        GUI:SetBorderSize(box, 0)
    end
    local inset = L.border and GUI:Pixel(box) or 0
    local icon = p.icon
    icon:ClearAllPoints()
    icon:SetPoint("TOPLEFT", box, "TOPLEFT", inset, -inset)
    icon:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -inset, inset)
    icon:SetTexture(e.icon or 134400)          -- (unknown spell: question mark; engine: the aura's own)
    local cd = p.cd
    if cd then
        cd:SetDrawSwipe(L.swipe)
        cd:SetSwipeColor(0, 0, 0, L.swipeAlpha)
        cd:SetReverse(L.reverse)
        -- engine: the game's Cooldown draws no numbers (our text instead);
        -- own icons: the CooldownFrame counts down itself
        cd:SetHideCountdownNumbers(p.engine or not L.showTime)
    end
    p.top:SetFrameLevel((cd or box):GetFrameLevel() + 2)
    if p.time then T:ApplyFont(p.time, L.timeSize, L.outline, nil, L.font) end
    if p.count then
        T:ApplyFont(p.count, L.countSize, L.outline, nil, L.font)
        p.count:SetShown(L.showCount)
    end
    if p.name then
        local fs = p.name
        T:ApplyFont(fs, L.nameSize, L.outline, nil, L.font)
        fs:SetWidth(max(L.size + 30, L.size * 2))
        fs:SetText(e.label)
        fs:SetShown(L.names and e.showName and e.label ~= "" and L.nameH > 0)
    end
end

-------------------------------------------------------------------------------
-- Icon anatomy (shared by our own icons and the engine buttons)
--   parent: our icon frame, or the engine button (in its creation window)
--   engine: the game drives cooldown / time / count (only the parts the look
--           asks for are made); own icons get every part (shown / hidden by
--           Style) and the CooldownFrame shows its own countdown numbers
-------------------------------------------------------------------------------
local function Dress(parent, e, L, engine)
    local p = { engine = engine and true or false }
    local box = CreateFrame("Frame", nil, parent)
    box:SetPoint("BOTTOM", parent, "BOTTOM", 0, 0)
    box:EnableMouse(false)
    GUI:CreateBackdrop(box)
    p.box = box
    local icon = box:CreateTexture(nil, "ARTWORK")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    p.icon = icon
    if L.swipe or not engine then
        local cd = CreateFrame("Cooldown", nil, box, "CooldownFrameTemplate")
        cd:SetPoint("TOPLEFT", icon, "TOPLEFT")
        cd:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT")
        cd:EnableMouse(false)
        cd:SetDrawEdge(false)
        pcall(cd.SetDrawBling, cd, false)
        p.cd = cd
    end
    -- texts above the swipe
    local top = CreateFrame("Frame", nil, parent)
    top:SetAllPoints(parent)
    top:EnableMouse(false)
    p.top = top
    local function Text()
        local fs = top:CreateFontString(nil, "OVERLAY")
        T:ApplyFont(fs, 12, L.outline, nil, L.font)   -- a font must exist before any binding / text
        fs:SetTextColor(1, 1, 1, 1)
        return fs
    end
    if engine and L.showTime then
        p.time = Text()
        p.time:SetPoint("CENTER", box, "CENTER", 0, 0)
    end
    if L.showCount or not engine then
        p.count = Text()
        p.count:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -2, 2)
        p.count:SetJustifyH("RIGHT")
    end
    if (L.names and e.showName and e.label ~= "" and L.nameH > 0) or not engine then
        p.name = Text()
        p.name:SetPoint("BOTTOM", box, "TOP", 0, 2)
        p.name:SetJustifyH("CENTER")
        p.name:SetWordWrap(false)
    end
    Style(p, e, L)
    return p
end

-- countdown numbers of our own CooldownFrames in the configured font
local function StyleCountdown(cd, L)
    if not (cd and cd.GetCountdownFontString) then return end
    local ok, fs = pcall(cd.GetCountdownFontString, cd)
    if not ok or not fs then return end
    T:ApplyFont(fs, L.timeSize, L.outline, nil, L.font)
    fs:ClearAllPoints()
    fs:SetPoint("CENTER", cd, "CENTER", 0, 0)
    if cd.SetCountdownAbbrevThreshold then pcall(cd.SetCountdownAbbrevThreshold, cd, 90) end
end

-------------------------------------------------------------------------------
-- Frames (children of the Edit Mode holder)
-------------------------------------------------------------------------------
function AT:Build()
    if self.frame then return end
    local holder = self:Holder()
    local f = CreateFrame("Frame", nil, holder)
    f:SetAllPoints(holder)
    f:EnableMouse(false)
    self.frame = f
    -- the engine container's parent: opacity only (never shown / hidden
    -- while running), so the engine keeps its state through samples
    local live = CreateFrame("Frame", nil, f)
    live:SetAllPoints(f)
    live:EnableMouse(false)
    self.live = live
    self.icons = {}
    self.instances = {}
end

-- own icon i (samples, WoW Forever, fallback): one frame per position,
-- restyled on every settings change (never re-created)
function AT:OwnIcon(i, e, L)
    local ic = self.icons[i]
    if not ic then
        local f = CreateFrame("Frame", nil, self.frame)
        f:EnableMouse(false)
        f:SetFrameLevel(self.frame:GetFrameLevel() + 5)
        ic = { frame = f, parts = Dress(f, e, L, false) }
        ic.parts.cd:SetScript("OnCooldownDone", function()
            -- samples keep running while they are shown
            if AT.sampling and f:IsShown() then AT:SampleCooldown(ic, i) end
        end)
        self.icons[i] = ic
    else
        Style(ic.parts, e, L)
    end
    ic.frame:SetSize(L.cw, L.ch)
    return ic
end

local function PlaceIcon(f, k, L, parent)
    local g = L.grow
    f:ClearAllPoints()
    f:SetPoint(g.point, parent, g.point, g.dx * k * (L.cw + L.spacing), g.dy * k * (L.ch + L.spacing))
end

function AT:Layout()
    self.list, self.byId = self:ActiveList()
    local L = self:Look()
    self.look = L
    local n = max(1, #self.list)
    local w, h
    if L.grow.axis == "H" then
        w, h = n * L.cw + (n - 1) * L.spacing, L.ch
    else
        w, h = L.cw, n * L.ch + (n - 1) * L.spacing
    end
    self.w, self.h = w, h
    self:SetHolderSize(w, h)
    -- own icons: dressed for the current look (hidden until painted)
    for i, e in ipairs(self.list) do
        local ic = self:OwnIcon(i, e, L)
        ic.frame:Hide()
        StyleCountdown(ic.parts.cd, L)
    end
    for i = #self.list + 1, #self.icons do
        if self.icons[i] then self.icons[i].frame:Hide() end
    end
end

-------------------------------------------------------------------------------
-- Engine container (Retail)
-------------------------------------------------------------------------------
local function BindDurationText(button, fs)
    local f = GUI.AuraDurationFormatter and GUI.AuraDurationFormatter("number")
    if f and pcall(button.SetDurationText, button, fs, { textFormatter = f }) then return end
    pcall(button.SetDurationText, button, fs, {})
end

local function BindCount(button, fs)
    local opts = {}
    -- 12.2: without a formatter the client writes "1" on every aura
    if GUI.is122 and GUI.AuraCountFormatter122 then opts.formatter = GUI.AuraCountFormatter122() end
    if not pcall(button.SetApplicationCount, button, fs, opts) then
        pcall(button.SetApplicationCount, button, fs, {})
    end
end

-- a button in its creation window (every call into it is legal here)
local function InitButton(button, e, L)
    button:SetSize(L.cw, L.ch)
    if button.EnableMouse then button:EnableMouse(false) end
    if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
    if button.SetMouseMotionEnabled then pcall(button.SetMouseMotionEnabled, button, false) end
    local p = Dress(button, e, L, true)
    if not e.icon and button.SetIcon then pcall(button.SetIcon, button, p.icon) end
    if p.cd and button.SetDurationCooldown then pcall(button.SetDurationCooldown, button, p.cd) end
    if p.time and button.SetDurationText then BindDurationText(button, p.time) end
    if p.count and button.SetApplicationCount then BindCount(button, p.count) end
end

function AT:RetireContainer()
    local ac = self.ac
    if not ac then return end
    self.ac, self.acSig = nil, nil
    pcall(ac.SetEnabled, ac, false)
    pcall(ac.Hide, ac)
end

local gen = 0
-- true: built (or nothing to show); false: the client refused -> own icons
function AT:BuildContainer(L)
    self:RetireContainer()
    self.acSig = L.sig
    if #self.list == 0 then return true end
    LoadAuraContainer()
    local ok, ac = pcall(CreateFrame, "AuraContainer", nil, self.live, "CustomAuraContainerTemplate")
    if not ok or not ac then return false end
    local g = L.grow
    ac:ClearAllPoints()
    ac:SetPoint(g.point, self.live, g.point, 0, 0)
    ac:SetSize(self.w, self.h)
    local FLA = AnchorUtil and AnchorUtil.FlowLayoutAxis
    local axis = (g.axis == "H") and (FLA and FLA.Horizontal or 0) or (FLA and FLA.Vertical or 1)
    if ac.SetFlowLayoutAxis then pcall(ac.SetFlowLayoutAxis, ac, axis) end
    if ac.SetFlowLayoutAnchorPoint then pcall(ac.SetFlowLayoutAnchorPoint, ac, g.point) end
    if ac.SetFlowLayoutGrowthDirection then pcall(ac.SetFlowLayoutGrowthDirection, ac, g.gx, g.gy) end
    if ac.SetFlowLayoutPadding then pcall(ac.SetFlowLayoutPadding, ac, 0, 0, 0, 0) end
    if ac.SetFlowLayoutMaximumLineSize then
        pcall(ac.SetFlowLayoutMaximumLineSize, ac, (g.axis == "H" and self.w or self.h) + L.cw + L.ch)
    end
    local SM = rawget(_G, "AuraContainerSortMethod")
    local SD = rawget(_G, "AuraContainerSortDirection")
    gen = gen + 1
    local added = 0
    for i, e in ipairs(self.list) do
        local function Init(button)
            local okI, err = pcall(InitButton, button, e, L)
            if not okI then geterrorhandler()(err) end
        end
        if pcall(ac.AddAuraGroup, ac, "GUIAT" .. gen .. "_" .. i, "HELPFUL", {
            maxFrameCount = 1,
            sortMethod = SM and SM.ExpirationOnly or 5,
            sortDirection = SD and SD.Normal or 0,
            candidateFilters = { includeSpellIDs = e.set },
            initializeFrame = Init,
            layout = {
                elementWidth = L.cw, elementHeight = L.ch,
                elementSpacing = L.spacing, lineSpacing = L.spacing,
                groupSpacing = L.spacing, layoutIndex = i,
            },
        }) then
            added = added + 1
        end
    end
    if added == 0 then
        pcall(ac.Hide, ac)
        return false
    end
    pcall(ac.SetUnit, ac, "player")
    pcall(ac.SetEnabled, ac, true)
    if ac.UpdateAllAuras then pcall(ac.UpdateAllAuras, ac) end
    self.ac = ac
    return true
end

function AT:EnsureContainer(now)
    if self.mode ~= "container" then return end
    local L = self.look
    if self.acSig == L.sig then return end
    -- a running container: restyled after combat, slider drags coalesced
    if self.acSig ~= nil then
        if InCombatLockdown() then
            GUI:RunOOC(function() if AT.running then AT:EnsureContainer(true) end end, "extras:auratracker:build")
            return
        end
        if not now then
            if self.rebuildQueued then return end
            self.rebuildQueued = true
            C_Timer.After(REBUILD_DELAY, function()
                AT.rebuildQueued = false
                if AT.running then AT:EnsureContainer(true) end
            end)
            return
        end
    end
    if not self:BuildContainer(L) then
        -- the client refused the engine container: own icons from plain data
        self.mode = "own"
        self:RetireContainer()
        self:WatchAuras()
    end
    self:Paint()
end

-------------------------------------------------------------------------------
-- Own icons from plain aura data (WoW Forever / fallback). Secret values are
-- skipped: the icon then stays hidden (Retail falls back here only when the
-- engine container is missing).
-------------------------------------------------------------------------------
-- fn(spellId, instanceID, applications, duration, expirationTime) per buff
local function ScanBuffs(fn)
    local A = C_UnitAuras
    if A and A.GetAuraDataByIndex then
        for i = 1, 255 do
            local ok, a = pcall(A.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok or type(a) ~= "table" then break end
            fn(a.spellId, a.auraInstanceID, a.applications, a.duration, a.expirationTime)
        end
    elseif UnitBuff then
        for i = 1, 40 do
            local ok, name, _, count, _, dur, exp, _, _, _, sid = pcall(UnitBuff, "player", i)
            if not ok or not name then break end
            fn(sid, nil, count, dur, exp)
        end
    end
end

function AT:ReadAuras()
    local found = {}
    local byId = self.byId or {}
    ScanBuffs(function(sid, inst, apps, dur, exp)
        if not Plain(sid) then return end
        local k = byId[sid]
        if k and not found[k] then
            found[k] = {
                apps = Plain(apps) and apps or 0,
                dur = Plain(dur) and dur or 0,
                exp = Plain(exp) and exp or 0,
            }
        end
        if k and Plain(inst) then self.instances[inst] = k end
    end)
    return found
end

function AT:PaintOwn()
    local L = self.look
    local found = self:ReadAuras()
    local k = 0
    for i = 1, #self.list do
        local ic, a = self.icons[i], found[i]
        if ic and a then
            local p = ic.parts
            if a.dur > 0 and a.exp > 0 then
                p.cd:SetCooldown(a.exp - a.dur, a.dur)
                StyleCountdown(p.cd, L)
            else
                p.cd:Clear()
            end
            if p.count then p.count:SetText(a.apps > 1 and tostring(a.apps) or "") end
            PlaceIcon(ic.frame, k, L, self.frame)
            ic.frame:Show()
            k = k + 1
        elseif ic then
            ic.frame:Hide()
        end
    end
end

-------------------------------------------------------------------------------
-- Samples (Edit Mode, Test button): our own icons, every entry
-------------------------------------------------------------------------------
function AT:SampleCooldown(ic, i)
    local dur = 20
    ic.parts.cd:SetCooldown(GetTime() - (3 + (i - 1) * 4) % 16, dur)
    StyleCountdown(ic.parts.cd, self.look)
end

function AT:PaintSamples()
    local L = self.look
    for i = 1, #self.list do
        local ic = self.icons[i]
        if ic then
            self:SampleCooldown(ic, i)
            if ic.parts.count then ic.parts.count:SetText(i == 2 and "2" or "") end
            PlaceIcon(ic.frame, i - 1, L, self.frame)
            ic.frame:Show()
        end
    end
end

function AT:HideOwn()
    for _, ic in ipairs(self.icons or {}) do ic.frame:Hide() end
end

function AT:Testing()
    return self.testUntil ~= nil and GetTime() < self.testUntil
end

function AT:Paint()
    if not self.frame then return end
    self.frame:Show()
    local sample = self:InEditMode() or self:Testing()
    self.sampling = sample
    if sample then
        self.live:SetAlpha(0)
        self:PaintSamples()
        return
    end
    if self.mode == "container" then
        self:HideOwn()
        self.live:SetAlpha(1)
    else
        self.live:SetAlpha(0)
        self:PaintOwn()
    end
end

-- the first entry's sound that is set (gain, else fade)
function AT:PlayFirst(list)
    for _, e in ipairs(list or {}) do
        for _, name in ipairs({ e.sound, e.removeSound }) do
            if GUI.Media:Sound(name) then
                self:PlayFile(name)
                return
            end
        end
    end
end

function AT:Test()
    if not self.running then
        -- (switched off: the sound only)
        self:PlayFirst(self:ActiveList())
        return
    end
    self.testUntil = GetTime() + TEST_TIME
    self.testToken = (self.testToken or 0) + 1
    local token = self.testToken
    C_Timer.After(TEST_TIME + 0.05, function()
        if AT.testToken ~= token then return end
        AT.testUntil = nil
        if AT.running then AT:Paint() end
    end)
    self:Paint()
    self:PlayFirst(self.list)
end

-------------------------------------------------------------------------------
-- Sounds
-------------------------------------------------------------------------------
local CHANNELS = { Master = true, SFX = true, Music = true, Ambience = true, Dialog = true }

function AT:Channel()
    local c = self:DB().soundChannel
    return CHANNELS[c] and c or "Master"
end

function AT:PlayFile(name)
    local path = GUI.Media:Sound(name)
    if path then pcall(PlaySoundFile, path, self:Channel()) end
end

-- engine registrations wanted now: list of { trigger, spellID, file } + fingerprint
function AT:SoundJobs()
    local E = Enum.UnitAuraSoundTrigger
    local jobs, parts = {}, { self:Channel() }
    for _, e in ipairs(self.list or {}) do
        for kind, name in pairs({ gain = e.sound, remove = e.removeSound }) do
            local file = GUI.Media:Sound(name)
            if file then
                local trig = (kind == "gain") and E.Added or E.Removed
                for _, id in ipairs(e.ids) do
                    jobs[#jobs + 1] = { trig, id, file }
                    parts[#parts + 1] = tostring(trig) .. ":" .. id .. ":" .. tostring(file)
                end
            end
        end
    end
    table.sort(parts)
    return jobs, table.concat(parts, "|")
end

function AT:ClearSounds()
    local h = self.soundHandles
    self.soundHandles, self.soundSig = nil, nil
    if not h then return end
    local A = C_UnitAuras
    for _, id in ipairs(h) do pcall(A.RemoveAuraSound, id) end
end

-- engine aura sounds (Retail): registered out of combat (the call is a
-- blocked action in instanced combat); they stay registered through combat
function AT:SyncSounds()
    if not self.running or self.soundMode ~= "engine" then return end
    local jobs, sig = self:SoundJobs()
    if sig == self.soundSig then return end
    if InCombatLockdown() then
        GUI:RunOOC(function() if AT.running then AT:SyncSounds() end end, "extras:auratracker:sounds")
        return
    end
    self:ClearSounds()
    local A, chan = C_UnitAuras, self:Channel()
    local handles, okCount = {}, 0
    for _, j in ipairs(jobs) do
        local info = { unitToken = "player", spellID = j[2], outputChannel = chan, throttleSeconds = SOUND_THROTTLE }
        if type(j[3]) == "number" then info.soundFileID = j[3] else info.soundFileName = j[3] end
        local ok, h = pcall(A.AddAuraSound, j[1], info)
        if ok and Plain(h) and h then
            handles[#handles + 1] = h
            okCount = okCount + 1
        end
    end
    self.soundHandles, self.soundSig = handles, sig
    if #jobs > 0 and okCount == 0 then
        -- the engine took none: sounds from UNIT_AURA where the data is plain
        self:ClearSounds()
        self.soundMode = "events"
        self:WatchAuras()
    end
end

-- fallback sounds (UNIT_AURA): plain spell ids only, no second sound for the
-- same entry within SOUND_THROTTLE seconds
function AT:PlayFor(k, kind)
    local e = self.list and self.list[k]
    if not e then return end
    local name = (kind == "gain") and e.sound or e.removeSound
    if not GUI.Media:Sound(name) then return end
    self.lastSound = self.lastSound or {}
    local key = kind .. k
    local now = GetTime()
    if self.lastSound[key] and now - self.lastSound[key] < SOUND_THROTTLE then return end
    self.lastSound[key] = now
    self:PlayFile(name)
end

function AT:AuraSounds(info)
    if type(info) ~= "table" or info.isFullUpdate then
        -- (login / zoning: auras already up are learned without a sound)
        wipe(self.instances)
        self:ReadAuras()
        return
    end
    local byId = self.byId or {}
    if type(info.addedAuras) == "table" then
        for _, a in ipairs(info.addedAuras) do
            if type(a) == "table" then
                local sid, inst = a.spellId, a.auraInstanceID
                if Plain(sid) then
                    local k = byId[sid]
                    if k then
                        if Plain(inst) then self.instances[inst] = k end
                        self:PlayFor(k, "gain")
                    end
                end
            end
        end
    end
    if type(info.removedAuraInstanceIDs) == "table" then
        for _, inst in ipairs(info.removedAuraInstanceIDs) do
            if Plain(inst) then
                local k = self.instances[inst]
                if k then
                    self.instances[inst] = nil
                    self:PlayFor(k, "remove")
                end
            end
        end
    end
end

function AT:OnUnitAura(_, unit, info)
    if unit ~= "player" or not self.running then return end
    if self.soundMode == "events" then
        local ok, err = pcall(self.AuraSounds, self, info)
        if not ok then geterrorhandler()(err) end
    end
    if self.mode == "own" and not self.sampling then self:PaintOwn() end
end

-- UNIT_AURA only where a fallback needs it
function AT:WatchAuras()
    if self.mode == "own" or self.soundMode == "events" then
        GUI:RegisterUnitEvent("UNIT_AURA", self, "OnUnitAura", "player")
        wipe(self.instances)
        self:ReadAuras()
    end
end

if GUI.LSM and GUI.LSM.RegisterCallback then
    -- a media addon registering late: an engine sound waiting for its file
    local owner = {}
    GUI.LSM.RegisterCallback(owner, "LibSharedMedia_Registered", function(_, mediatype)
        if mediatype == "sound" and AT.running then AT:SyncSounds() end
    end)
end

-------------------------------------------------------------------------------
-- Extra lifecycle
-------------------------------------------------------------------------------
function AT:Start()
    self:Seed()
    self:Build()
    self.mode = ContainerClient() and "container" or "own"
    self.soundMode = EngineSounds() and "engine" or "events"
    self.acSig = nil
    self:WatchAuras()
    GUI:RegisterEvent("PLAYER_ENTERING_WORLD", self, function()
        if AT.mode == "container" and AT.ac and AT.ac.UpdateAllAuras then pcall(AT.ac.UpdateAllAuras, AT.ac) end
        if AT.mode == "own" or AT.soundMode == "events" then
            wipe(AT.instances)
            AT:ReadAuras()
            AT:Paint()
        end
    end)
end

function AT:Stop()
    GUI:UnregisterAllUnitEvents(self)
    self:ClearSounds()
    self:RetireContainer()
    self.testUntil, self.sampling = nil, false
    if self.instances then wipe(self.instances) end
    self:HideOwn()
    if self.frame then self.frame:Hide() end
end

function AT:Apply()
    self:Seed()             -- (also a profile switched to while running)
    self:Build()
    self:Layout()
    if self.mode == "own" or self.soundMode == "events" then
        -- (positions may have moved: the fallback's aura map is learned again)
        wipe(self.instances)
        self:ReadAuras()
    end
    self:EnsureContainer(self.acSig == nil)
    self:SyncSounds()
    self:Paint()
end

-------------------------------------------------------------------------------
-- Options (page tab + Edit Mode panel)
-------------------------------------------------------------------------------
local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end
local GROW_ITEMS = Items({ { "RIGHT", "Right" }, { "LEFT", "Left" }, { "UP", "Up" }, { "DOWN", "Down" } })
local BORDERS = Items({ { "theme", "Theme border" }, { "accent", "Accent color" }, { "class", "Class color" },
    { "custom", "Custom" }, { "none", "None" } })
local OUTLINES = Items({ { "global", "Theme outline" }, { "", "None" }, { "OUTLINE", "Outline" }, { "THICKOUTLINE", "Thick outline" } })
local CHANNEL_ITEMS = Items({ { "Master", "Master" }, { "SFX", "Sound effects" }, { "Ambience", "Ambience" },
    { "Dialog", "Dialog" }, { "Music", "Music" } })

local function SoundItems()
    local out = { { value = "None", text = "None" } }
    for _, it in ipairs(GUI.Widgets:MediaItems("sound")) do out[#out + 1] = it end
    return out
end

function AT:EntrySection(L, O, i, Re)
    local function E() return self:Entries()[i] end
    local e = E()
    if type(e) ~= "table" then return end
    local ids = ParseIDs(e.spells)
    local title = AT.EntryLabel(e, ids)
    if title == "" then title = "New aura" end
    local S = L:Section(title)
    S:Toggle("Enable", function() local x = E() return x and x.enabled ~= false end,
        function(v) local x = E() if x then x.enabled = v and true or false; self:Refresh() end end)
    S:Toggle("Show name", function() local x = E() return x and x.showName ~= false end,
        function(v) local x = E() if x then x.showName = v and true or false; self:Refresh() end end,
        "The text above the icon.")
    S:Edit("Name", function() local x = E() return x and x.name or "" end, function(v)
        local x = E()
        if not x then return end
        v = tostring(v or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if v == (x.name or "") then return end
        x.name = v
        self:Refresh()
        Re()
    end, false, "Empty: the spell's name.")
    S:Edit("Spell IDs", function() local x = E() return x and x.spells or "" end, function(v)
        local x = E()
        if not x then return end
        local list = ParseIDs(v)
        local norm = table.concat(list, ", ")
        if norm == (x.spells or "") then return end
        x.spells = norm
        self:Refresh()
        Re()
    end, false, "One or more spell IDs, separated by commas. The icon comes from the first one.")
    local function SoundSetter(key)
        return function(v)
            local x = E()
            if not x then return end
            x[key] = v
            self:PlayFile(v)
            self:Refresh()
        end
    end
    S:Dropdown("Sound when gained", SoundItems, function() local x = E() return x and x.sound or "None" end,
        SoundSetter("sound"))
    S:Dropdown("Sound when it fades", SoundItems, function() local x = E() return x and x.removeSound or "None" end,
        SoundSetter("removeSound"))
    if #ids == 0 then O.Note(S, "|cffff8040" .. GUI:Tr("No valid spell ID yet - this entry is not shown.") .. "|r") end
    local list = self:Entries()
    if i > 1 then S:Button(nil, "Move up", function() if self:MoveEntry(i, -1) then self:Refresh(); Re() end end) end
    if i < #list then S:Button(nil, "Move down", function() if self:MoveEntry(i, 1) then self:Refresh(); Re() end end) end
    S:DangerButton(nil, "Remove", function() self:RemoveEntry(i); self:Refresh(); Re() end)
end

function AT:Sections(L, O, edit, D)
    local W = GUI.Widgets
    local r = O.Ref(self)
    local S = L:Section("Aura Tracker")
    O.Note(S, "Shows your chosen buffs on you as icons with remaining time and plays a sound when one lands - "
        .. "Power Infusion, Pain Suppression, Blessing of Sacrifice ..., no matter who casts them. Only active auras show.")
    S:Toggle("Enable Aura Tracker", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    S:Button(nil, "Test", function() self:Test() end, nil, "Shows sample icons for a few seconds and plays the first sound.")
    if not edit then S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end) end

    S = L:Section("Layout")
    S:Dropdown("Growth direction", GROW_ITEMS, O.Get(r, "grow"), O.Set(self, r, "grow"))
    S:Slider("Icon size", 16, 128, 1, O.Get(r, "iconSize"), O.Set(self, r, "iconSize"), nil, W.PX)
    S:Slider("Spacing", 0, 50, 1, O.Get(r, "spacing"), O.Set(self, r, "spacing"), nil, W.PX)
    S:Toggle("Cooldown swipe", O.Get(r, "swipe"), O.Set(self, r, "swipe"), "The dark sweep over the icon for the time that has passed.")
    S:DependAll(function() return r().swipe end,
        S:Toggle("Reverse direction", O.Get(r, "reverse"), O.Set(self, r, "reverse")),
        S:Slider("Swipe opacity", 0.1, 1, 0.05, O.Get(r, "swipeAlpha"), O.Set(self, r, "swipeAlpha"), nil, W.PCT))
    S:Dropdown("Border", BORDERS, O.Get(r, "border"), O.Set(self, r, "border"))
    S:DependsOn(S:Color("Custom border color", O.CGet(r, "borderCustom"), O.CSet(self, r, "borderCustom")),
        function() return r().border == "custom" end)

    S = L:Section("Texts")
    S:Dropdown("Font", function() return T:FontOverrideItems() end, O.Get(r, "font"), O.Set(self, r, "font"))
    S:Dropdown("Outline", OUTLINES, O.Get(r, "outline"), O.Set(self, r, "outline"))
    S:Toggle("Names", O.Get(r, "names"), O.Set(self, r, "names"), "The name of each entry above its icon.")
    S:DependsOn(S:Slider("Name font size", 6, 32, 1, O.Get(r, "nameSize"), O.Set(self, r, "nameSize")),
        function() return r().names end)
    S:Toggle("Duration text", O.Get(r, "showTime"), O.Set(self, r, "showTime"))
    S:DependsOn(S:Slider("Duration font size", 6, 40, 1, O.Get(r, "timeSize"), O.Set(self, r, "timeSize")),
        function() return r().showTime end)
    S:Toggle("Stack Count", O.Get(r, "showCount"), O.Set(self, r, "showCount"))
    S:DependsOn(S:Slider("Stack font size", 6, 32, 1, O.Get(r, "countSize"), O.Set(self, r, "countSize")),
        function() return r().showCount end)

    S = L:Section("Sound")
    S:Dropdown("Sound channel", CHANNEL_ITEMS, O.Get(r, "soundChannel"), O.Set(self, r, "soundChannel"))
    O.Note(S, "On Retail the game plays the sounds itself when the aura lands, also in Mythic+ and raid combat. "
        .. "Sound changes made in combat apply when it ends.")

    if edit or not D then
        O.Note(S, "The tracked auras are set up on the Extras page of the options (tab Aura Tracker).")
        return
    end
    local function Re() C_Timer.After(0, function() D:Rebuild() end) end
    S = L:Section("Tracked Auras")
    S:Button(nil, "Add Power Infusion", function()
        if self:AddEntry(self:PowerInfusionEntry()) then self:Refresh(); Re() end
    end, nil, "Power Infusion (10060), named \"PI\", with a sound.")
    S:Button(nil, "Add aura", function()
        if self:AddEntry(AT.NewEntry("", "", "None")) then self:Refresh(); Re() end
    end, nil, "A new entry: fill in the spell ID(s).")
    O.Note(S, "Only buffs on you. Find a spell ID on wowhead.com (the number in the address of the spell's page).")
    local list = self:Entries()
    if #list == 0 then O.Note(S, "No auras yet.") end
    for i = 1, #list do self:EntrySection(L, O, i, Re) end
end
