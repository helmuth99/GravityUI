-------------------------------------------------------------------------------
-- GravityUI - Group Trackers
-- Three small group displays, each with its own Edit Mode element:
--   * Healer Mana   one row per healer of the group: icon, name, mana
--                   percent (+ "Drinking" while it can be read), optional bar
--   * Battle Res    shared battle resurrection charges with the recharge
--   * Bloodlust     Sated / Exhaustion lockout and the running lust buff
--
-- Midnight 12.x (secret values)
--   * Party / raid power can be secret in instances (always during a key):
--     UnitPowerPercent(unit, MANA, true, CurveConstants.ScaleTo100) goes
--     straight into FontString:SetFormattedText, UnitPower / UnitPowerMax
--     straight into StatusBar:SetMinMaxValues / SetValue. Lua never compares,
--     adds or concatenates these values.
--   * Charges / aura fields / roles / names may be secret: issecretvalue is
--     checked before any comparison; a secret field means "unknown". Running
--     timers come from the game's duration objects (Cooldown frames), our
--     own M:SS text is only used while the times are plain numbers.
--   * Every row listens to the power events of its own unit
--     (UNIT_POWER_FREQUENT / UNIT_MAXPOWER / UNIT_DISPLAYPOWER) and is rebound
--     after every roster change; a slow safety refresh covers missed events.
--   * Nothing is written onto Blizzard frames.
--
-- Files: GroupTrackers (module, defaults, shared helpers, state, events) -
--        HealerMana - Icons (battle res + bloodlust) - Options.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local issecretvalue = issecretvalue or function() return false end
local pcall, type = pcall, type

local function Txt(size, color, extra)
    local t = { show = true, font = "", outline = "global", size = size, color = color }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

local GT = GUI:NewModule("GroupTrackers", {
    label = "Group Trackers",
    desc  = "Healer mana, battle res charges and Bloodlust / Sated tracker for groups.",
    key   = "grouptrackers",
    order = 46,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        adoptedPR = false,         -- the former Party & Raid healer mana was taken over (once per profile)
        font    = "",              -- "" = theme font (module font for every text below)
        outline = "global",        -- global = theme outline
        healerMana = {
            enabled       = false,
            onlyIfHealer  = false,     -- only while I am a healer myself
            inDungeon     = true,      -- 5-player instances (incl. Mythic+)
            inRaid        = false,
            inWorld       = true,      -- groups outside dungeons / raids (open world, delves, scenarios)
            includePlayer = false,     -- list myself when I am a healer
            maxHealers    = 3,
            showOffline   = true,
            style    = "STACKED",      -- STACKED (name above mana) | INLINE (name and mana in one line)
            growth   = "DOWN",         -- DOWN | UP
            align    = "LEFT",         -- LEFT (icon left) | CENTER (icon left, names right aligned to the values) | RIGHT
            width    = 160,
            nameWidth = 0,             -- INLINE: fixed name column (0 = mana at the right edge)
            spacing  = 4,
            strata   = "MEDIUM",
            icon     = { mode = "spec", size = 24, zoom = 0.07, border = 1, borderColor = { 0, 0, 0, 1 } },  -- spec | class | none
            name     = Txt(11, { 1, 1, 1 }, { show = "always", classColor = true }),               -- always | raid | never
            mana     = Txt(12, { 0.4, 0.8, 1 }, { colorMode = "custom" }),                          -- custom | power | accent
            drinking = { show = true, color = { 0.33, 1, 0.47 } },
            offlineColor = { 0.5, 0.5, 0.5 },
            bar = { show = false, height = 3, texture = "", colorMode = "power", color = { 0, 0.55, 1, 1 },
                    bgColor = { 0, 0, 0, 0.5 } },
        },
        battleRes = {
            enabled    = false,
            visibility = "MPLUS_AND_RAID",     -- MPLUS_AND_RAID | MPLUS | RAID | ALWAYS | NEVER
            size       = 36,
            zoom       = 0.08,
            strata     = "MEDIUM",
            border     = { size = 1, color = { 0, 0, 0, 1 } },
            swipe      = true,
            desaturateEmpty = true,
            timer = Txt(12, { 1, 0.82, 0, 1 }, { point = "CENTER", x = 0, y = 0 }),
            count = Txt(11, { 1, 1, 1, 1 }, { point = "BOTTOMRIGHT", x = -2, y = 2, emptyColor = { 1, 0.2, 0.2, 1 } }),
        },
        bloodlust = {
            enabled    = false,
            visibility = "MPLUS_AND_RAID",
            size       = 36,
            zoom       = 0.08,
            strata     = "MEDIUM",
            border     = { size = 1, color = { 0, 0, 0, 1 } },
            swipe      = true,
            showBuff   = true,         -- the running lust buff (40 s) on top of the lockout
            showReady  = false,        -- show the lust icon while no lockout is running
            timer = Txt(12, { 1, 0.2, 0.2, 1 }, { point = "CENTER", x = 0, y = 0 }),
            buffColor = { 1, 0.9, 0.2, 1 },
        },
    },
})
GT.TICK_HM = "grouptrackers:hm"
GT.TICK_ICONS = "grouptrackers:icons"

function GT:DB() return GUI.db.profile.grouptrackers end

-------------------------------------------------------------------------------
-- Secret-safe helpers
-------------------------------------------------------------------------------
local function Plain(v)
    if v == nil or issecretvalue(v) then return nil end
    return v
end
GT.Plain = Plain

local function PlainNumber(v)
    if v == nil or issecretvalue(v) or type(v) ~= "number" then return nil end
    return v
end
GT.PlainNumber = PlainNumber

local function Bool(v, fallback)
    if v == nil or issecretvalue(v) then return fallback or false end
    return v and true or false
end
GT.Bool = Bool

local function SafeCall(fn, ...)
    if not fn then return nil end
    local ok, a, b, c, d, e = pcall(fn, ...)
    if ok then return a, b, c, d, e end
    return nil
end
GT.SafeCall = SafeCall
GT.issecretvalue = issecretvalue

-- "4:05" / "45" from plain seconds
function GT.FormatTime(s)
    if not s or s <= 0 then return "" end
    s = math.ceil(s)
    if s >= 60 then return ("%d:%02d"):format(math.floor(s / 60), s % 60) end
    return ("%d"):format(s)
end

-------------------------------------------------------------------------------
-- Fonts / colors
-------------------------------------------------------------------------------
-- font chain: theme (global) -> module font -> per-text font
function GT:ApplyFont(fs, cfg, size, fallbackOutline)
    if not fs then return end
    cfg = cfg or {}
    local T = GUI.Theme
    local db = self:DB()
    local face = (cfg.font and cfg.font ~= "") and cfg.font or db.font
    local outline = T:OutlineFlag(cfg.outline, T:OutlineFlag(db.outline, fallbackOutline))
    T:ApplyFont(fs, size or cfg.size or 12, outline, nil, (face and face ~= "") and face or nil)
end

-- color mode -> r, g, b: custom | power (mana color) | accent | class (needs class)
function GT:ModeColor(mode, custom, class)
    if mode == "accent" then return GUI.Theme:Accent() end
    if mode == "power" then
        local r, g, b = GUI.Colors:Get("power", "MANA")
        if r then return r, g, b end
    end
    if mode == "class" and class then
        local r, g, b = GUI.Colors:Class(class)
        if r then return r, g, b end
    end
    local c = custom or { 1, 1, 1 }
    return c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1
end

function GT:Statusbar(name)
    if name and name ~= "" then return GUI.Media:Statusbar(name) end
    return GUI.Theme:Statusbar()
end

-------------------------------------------------------------------------------
-- Preview (Edit Mode or the "Preview" switch while the options are open)
-------------------------------------------------------------------------------
GT.preview = false

function GT:InPreview()
    return self.preview or GUI:IsUnlocked()
end

function GT:SetPreview(on)
    self:HookOptionsWindow()
    self.preview = on and true or false
    self:Refresh()
    GUI:NotifySettingsChanged()
end

local optionsHooked = false
function GT:HookOptionsWindow()
    if optionsHooked then return end
    local f = GUI.Options and GUI.Options.frame
    if not f then return end
    optionsHooked = true
    f:HookScript("OnHide", function()
        if GT.preview then
            GT.preview = false
            if GT:IsEnabled() then GT:Refresh() end
        end
    end)
end

-------------------------------------------------------------------------------
-- Instance / key state (all reads secret-safe)
-------------------------------------------------------------------------------
GT.state = { challenge = false, instanceType = "none", inInstance = false }

function GT:UpdateState()
    local st = self.state
    local inInstance, itype = SafeCall(IsInInstance)
    st.inInstance = Bool(inInstance)
    st.instanceType = (st.inInstance and type(Plain(itype)) == "string") and itype or "none"
    st.challenge = C_ChallengeMode and Bool(SafeCall(C_ChallengeMode.IsChallengeModeActive)) or false
end

-- visibility modes of the battle res / bloodlust icons
function GT:ContextAllows(mode)
    if mode == "ALWAYS" then return true end
    if mode == "NEVER" then return false end
    local st = self.state
    local wantKey = (mode == "MPLUS_AND_RAID" or mode == "MPLUS")
    local wantRaid = (mode == "MPLUS_AND_RAID" or mode == "RAID")
    if wantKey and st.challenge and st.instanceType == "party" then return true end
    if wantRaid and st.instanceType == "raid" then return true end
    return false
end

-- my own role from my specialization (WoW Forever: the group role)
function GT.PlayerRole()
    if GUI.isForever then return GUI.Compat.GetRole() end
    local getSpec = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization) or GetSpecialization
    local spec = SafeCall(getSpec)
    spec = PlainNumber(spec)
    if not spec then return nil end
    if GetSpecializationRole then
        local role = Plain(SafeCall(GetSpecializationRole, spec))
        if role then return role end
    end
    local getInfo = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo) or GetSpecializationInfo
    local _, _, _, _, role = SafeCall(getInfo, spec)
    return Plain(role)
end

-------------------------------------------------------------------------------
-- Parts (HealerMana.lua / Icons.lua register here)
-------------------------------------------------------------------------------
GT.parts = {}
function GT:AddPart(part) self.parts[#self.parts + 1] = part end

-- trackers the running client has (WoW Forever: no battle res / bloodlust)
local PART_FEATURE = { battleRes = "battleres", bloodlust = "bloodlust" }
function GT:PartSupported(key)
    local feature = PART_FEATURE[key]
    return not feature or GUI:HasFeature(feature)
end

local function Each(method, ...)
    for _, p in ipairs(GT.parts) do
        if p[method] then
            local ok, err = pcall(p[method], p, ...)
            if not ok then geterrorhandler()(err) end
        end
    end
end
GT.Each = Each

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local EVENTS = {
    "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED",
    "PLAYER_SPECIALIZATION_CHANGED", "CHALLENGE_MODE_START", "CHALLENGE_MODE_COMPLETED", "CHALLENGE_MODE_RESET",
    "ENCOUNTER_START", "ENCOUNTER_END", "PLAYER_REGEN_ENABLED", "INSPECT_READY", "PLAYER_DEAD",
}

function GT:OnEvent(event, ...)
    if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" or event:find("^CHALLENGE_MODE")
        or event == "ENCOUNTER_START" or event == "ENCOUNTER_END" then
        self:UpdateState()
    end
    Each("OnEvent", event, ...)
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
-- every settings change (options / Edit Mode panel) lands here
function GT:Refresh()
    if not GUI.db or not self:IsEnabled() then return end
    self:UpdateState()
    self:SyncEvents()
    Each("Refresh")
end

-- the shared events only while at least one tracker is on
local function AnyTracker()
    local db = GT:DB()
    for _, key in ipairs({ "healerMana", "battleRes", "bloodlust" }) do
        if type(db[key]) == "table" and db[key].enabled and GT:PartSupported(key) then return true end
    end
    return false
end

function GT:SyncEvents()
    local want = (self:IsEnabled() and AnyTracker()) and true or false
    if want == (self.eventsOn or false) then return end
    self.eventsOn = want
    for _, e in ipairs(EVENTS) do
        if want then GUI:RegisterEvent(e, self, "OnEvent") else GUI:UnregisterEvent(e, self) end
    end
end

function GT:OnEnable()
    self:HookOptionsWindow()
    self:UpdateState()
    Each("Enable")
    self:Refresh()
end

function GT:OnDisable()
    self.preview = false
    for _, e in ipairs(EVENTS) do GUI:UnregisterEvent(e, self) end
    self.eventsOn = false
    GUI.Tick:Remove(self.TICK_HM)
    GUI.Tick:Remove(self.TICK_ICONS)
    Each("Disable")
end

function GT:OnProfileChanged()
    self:Refresh()
end

local function RefreshIfEnabled()
    if GT:IsEnabled() then GT:Refresh() end
end

-------------------------------------------------------------------------------
-- One-time takeover of the former Party & Raid healer mana display
-- (partyraid.healerMana + mover PR_healermana) - once per profile, only when
-- that display was on and ours was still off. The old keys are removed.
-------------------------------------------------------------------------------
-- Former Party & Raid healer mana -> Group Trackers healer mana
--   src  { mode, textSize, font, outline, spacing, showNames, classNames,
--          nameWidth, align, growth, colorMode, color }
--   hm   our healerMana table (full or sparse)
--   opts { moduleFont = font that src.font "" stood for,
--          themeOutline = outline that src.outline "global" stood for }
-- returns true when the display was on (mode ~= none)
local PR_MODES = {
    party = { dungeon = true, world = true, raid = false },
    raid  = { dungeon = false, world = false, raid = true },
    both  = { dungeon = true, world = true, raid = true },
}
local PR_OUTLINES = { global = true, [""] = true, OUTLINE = true, THICKOUTLINE = true }

local function PRNum(v)
    v = tonumber(v)
    if v == nil or v ~= v then return nil end
    return v
end

local function PRInt(v, lo, hi, fallback)
    v = PRNum(v)
    if not v then return fallback end
    return math.min(math.max(U.Round(v), lo), hi)
end

-- { r=, g=, b= } | { 1, 2, 3 } -> { r, g, b }
local function PRColor(c)
    if type(c) ~= "table" then return nil end
    local r, g, b = PRNum(c.r or c[1]), PRNum(c.g or c[2]), PRNum(c.b or c[3])
    if not (r and g and b) then return nil end
    return { r, g, b }
end

local function HealerManaFromPR(src, hm, opts)
    if type(src) ~= "table" or type(hm) ~= "table" then return false end
    local m = PR_MODES[src.mode]
    if not m then return false end
    opts = opts or {}
    local function Sec(k)
        if type(hm[k]) ~= "table" then hm[k] = {} end
        return hm[k]
    end
    hm.enabled = true
    hm.inDungeon, hm.inWorld, hm.inRaid = m.dungeon, m.world, m.raid
    hm.onlyIfHealer = false
    hm.includePlayer = true          -- the old list always contained yourself
    hm.maxHealers = 8                -- ... and every healer
    hm.showOffline = true
    hm.style = "INLINE"
    local align = type(src.align) == "string" and src.align:upper() or "LEFT"
    hm.align = (align == "CENTER" or align == "RIGHT") and align or "LEFT"
    hm.growth = (type(src.growth) == "string" and src.growth:upper() == "UP") and "UP" or "DOWN"
    local size = PRInt(src.textSize, 6, 40, 12)
    hm.spacing = PRInt(src.spacing, 0, 40, 2)
    local nw = PRInt(src.nameWidth, 10, 300, 80)
    hm.nameWidth = nw
    hm.width = PRInt(nw + 4 + math.floor(size * 3.2 + 0.5), 60, 400, 160)
    Sec("icon").mode = "none"
    local font = (type(src.font) == "string" and src.font ~= "") and src.font or opts.moduleFont
    font = (type(font) == "string") and font or ""
    local outline = src.outline
    if outline == nil or outline == "global" then outline = opts.themeOutline or "global" end
    if not PR_OUTLINES[outline] then outline = "global" end
    local col = PRColor(src.color) or { 1, 1, 1 }
    local show = src.showNames
    local name = Sec("name")
    name.show = (show == "always" or show == "never") and show or "raid"
    name.classColor = src.classNames ~= false
    name.color = { col[1], col[2], col[3] }    -- names without class color took the value color
    name.size, name.font, name.outline = size, font, outline
    local mana = Sec("mana")
    mana.size, mana.font, mana.outline = size, font, outline
    mana.colorMode = (src.colorMode == "power") and "power" or "custom"
    mana.color = col
    Sec("bar").show = false
    return true
end

function GT:AdoptPartyRaid()
    local p = GUI.db and GUI.db.profile
    if type(p) ~= "table" then return false end
    local gt = p.grouptrackers
    if type(gt) ~= "table" or gt.adoptedPR == true then return false end
    gt.adoptedPR = true
    local pr = type(p.partyraid) == "table" and p.partyraid or nil
    local src = pr and pr.healerMana
    local movers = type(p.movers) == "table" and p.movers or nil
    local adopted = false
    local map = HealerManaFromPR
    if type(src) == "table" and type(gt.healerMana) == "table" and not gt.healerMana.enabled then
        local general = type(pr.general) == "table" and pr.general or {}
        local theme = type(p.theme) == "table" and p.theme or {}
        adopted = map(src, gt.healerMana, { moduleFont = general.font, themeOutline = theme.fontOutline })
        if adopted and movers and type(movers.PR_healermana) == "table" and movers.GT_HealerMana == nil then
            movers.GT_HealerMana = U.DeepCopy(movers.PR_healermana)
        end
    end
    if pr then pr.healerMana = nil end
    if movers then movers.PR_healermana = nil end
    return adopted
end

function GT:OnInitialize()
    self:AdoptPartyRaid()
end

GUI:On("PROFILE_CHANGED", GT, function()
    if GT:AdoptPartyRaid() then
        if GUI:GetMover("GT_HealerMana") then GUI:ApplyAllMovers() end
        RefreshIfEnabled()
    end
end)

GUI:On("UNLOCK_CHANGED", GT, RefreshIfEnabled)
GUI:On("EDITMODE_FILTER_CHANGED", GT, RefreshIfEnabled)
GUI:On("THEME_CHANGED", GT, RefreshIfEnabled)
GUI:On("COLORS_CHANGED", GT, RefreshIfEnabled)
GUI:On("PIXEL_SCALE_CHANGED", GT, RefreshIfEnabled)
GUI:On("PROFILE_SECTION_RESET", GT, function(_, _, key)
    if key == "grouptrackers" then RefreshIfEnabled() end
end)
GUI:On("GUI_READY", GT, function() GT:HookOptionsWindow() end)
