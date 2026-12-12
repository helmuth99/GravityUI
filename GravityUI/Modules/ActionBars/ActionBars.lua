-------------------------------------------------------------------------------
-- GravityUI - Action Bars (module core)
--
-- Own secure bar frames and own action buttons (ActionBarButtonTemplate +
-- SecureActionButtonTemplate) for bars 1-10, Blizzard's pet / stance buttons
-- reparented into our own secure bars, plus extra action / zone ability,
-- vehicle leave, micro menu and bag bar positioning.
--
-- Files:
--   ActionBars.lua  config, defaults, shared helpers, refresh entry points
--   Dispatch.lua    Blizzard broadcaster handling, cooldown / usable / range /
--                   proc glow dispatchers (secret-safe)
--   Buttons.lua     button creation, skin, texts, empty slots, quick keybind
--   Bars.lua        bar frames, layout, paging, visibility, fading, keybinds,
--                   stock bar disposal
--   Extra.lua       extra action / zone ability, vehicle leave, micro + bags
--   Options.lua     options page + Edit Mode panel tabs (same builders)
--
-- Rules: no fields / methods written onto Blizzard frames (weak tables only,
-- documented exceptions in Dispatch.lua), hooksecurefunc / HookScript only,
-- protected changes through GUI:RunOOC.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local T = GUI.Theme

-------------------------------------------------------------------------------
-- Key binding labels (Bindings.xml). Bar 9 / Bar 10 have no Blizzard command,
-- their keys are routed to our buttons via SetOverrideBindingClick.
-------------------------------------------------------------------------------
_G.BINDING_HEADER_GRAVITYUI_BAR9  = "GravityUI - Action Bar 9"
_G.BINDING_HEADER_GRAVITYUI_BAR10 = "GravityUI - Action Bar 10"
for i = 1, 12 do
    _G["BINDING_NAME_GRAVITYUI_BAR9_BUTTON" .. i]  = "Action Bar 9 Button " .. i
    _G["BINDING_NAME_GRAVITYUI_BAR10_BUTTON" .. i] = "Action Bar 10 Button " .. i
end

-------------------------------------------------------------------------------
-- Bar configuration
--   page        action page of the bar (slot = (page - 1) * 12 + index)
--   binding     binding command prefix (key text + override click routing)
--   nativeBind  Blizzard keeps routing the keys (pet / stance)
-------------------------------------------------------------------------------
local BARS = {
    { key = "MainBar", label = "Action Bar 1", short = "Bar 1", count = 12, page = 1,  binding = "ACTIONBUTTON",
      blizzBtnPrefix = "ActionButton", nativeMainBar = true, pos = { "BOTTOM", "BOTTOM", 0, 40 } },
    { key = "Bar2",  label = "Action Bar 2",  short = "Bar 2",  count = 12, page = 6,  binding = "MULTIACTIONBAR1BUTTON",
      blizzBtnPrefix = "MultiBarBottomLeftButton", pos = { "BOTTOMRIGHT", "BOTTOM", -226, 40 } },
    { key = "Bar3",  label = "Action Bar 3",  short = "Bar 3",  count = 12, page = 5,  binding = "MULTIACTIONBAR2BUTTON",
      blizzBtnPrefix = "MultiBarBottomRightButton", pos = { "BOTTOMLEFT", "BOTTOM", 226, 40 } },
    { key = "Bar4",  label = "Action Bar 4",  short = "Bar 4",  count = 12, page = 3,  binding = "MULTIACTIONBAR3BUTTON",
      blizzBtnPrefix = "MultiBarRightButton", pos = { "BOTTOM", "BOTTOM", 0, 80 } },
    { key = "Bar5",  label = "Action Bar 5",  short = "Bar 5",  count = 12, page = 4,  binding = "MULTIACTIONBAR4BUTTON",
      blizzBtnPrefix = "MultiBarLeftButton", pos = { "BOTTOM", "BOTTOM", 0, 120 } },
    { key = "Bar6",  label = "Action Bar 6",  short = "Bar 6",  count = 12, page = 13, binding = "MULTIACTIONBAR5BUTTON",
      blizzBtnPrefix = "MultiBar5Button", pos = { "RIGHT", "RIGHT", -4, 0 } },
    { key = "Bar7",  label = "Action Bar 7",  short = "Bar 7",  count = 12, page = 14, binding = "MULTIACTIONBAR6BUTTON",
      blizzBtnPrefix = "MultiBar6Button", pos = { "RIGHT", "RIGHT", -78, 0 } },
    { key = "Bar8",  label = "Action Bar 8",  short = "Bar 8",  count = 12, page = 15, binding = "MULTIACTIONBAR7BUTTON",
      blizzBtnPrefix = "MultiBar7Button", pos = { "BOTTOM", "BOTTOM", 0, 160 } },
    -- Bar 9 / Bar 10: extra bars without a native Blizzard frame
    { key = "Bar9",  label = "Action Bar 9",  short = "Bar 9",  count = 12, page = 2,  binding = "GRAVITYUI_BAR9_BUTTON",
      custom = true, pos = { "LEFT", "LEFT", 4, 0 } },
    { key = "Bar10", label = "Action Bar 10", short = "Bar 10", count = 12, page = 10, binding = "GRAVITYUI_BAR10_BUTTON",
      custom = true, pos = { "BOTTOM", "BOTTOM", 0, 200 } },
    { key = "PetBar",    label = "Pet Bar",    short = "Pet",    count = 10, binding = "BONUSACTIONBUTTON", nativeBind = true,
      blizzBtnPrefix = "PetActionButton", isPetBar = true, pos = { "BOTTOMRIGHT", "BOTTOM", -226, 110 } },
    { key = "StanceBar", label = "Stance Bar", short = "Stance", count = 10, binding = "SHAPESHIFTBUTTON", nativeBind = true,
      blizzBtnPrefix = "StanceButton", isStance = true, pos = { "BOTTOMLEFT", "BOTTOM", 226, 110 } },
}

local LOOKUP = {}
for i, info in ipairs(BARS) do
    info.index = i
    LOOKUP[info.key] = info
end

-- Special elements (not button bars)
local SPECIAL = {
    extra   = { key = "extra",   label = "Extra Action & Zone Ability", mover = "AB_ExtraAbilities", pos = { "BOTTOM", "BOTTOM", 0, 270 } },
    vehicle = { key = "vehicle", label = "Vehicle Leave Button",        mover = "AB_VehicleLeave",   pos = { "BOTTOMLEFT", "BOTTOM", 230, 160 } },
    micro   = { key = "micro",   label = "Micro Menu",                  mover = "AB_MicroBar",       pos = { "BOTTOMRIGHT", "BOTTOMRIGHT", -4, 4 }, frameName = "MicroMenuContainer" },
    bags    = { key = "bags",    label = "Bag Bar",                     mover = "AB_BagBar",         pos = { "BOTTOMRIGHT", "BOTTOMRIGHT", -4, 44 }, frameName = "BagsBar" },
}

-------------------------------------------------------------------------------
-- Defaults
-------------------------------------------------------------------------------
-- font = "" / outline = "global": inherit the module font (which inherits the theme)
local function Text(size, point, x, y, color)
    return { show = true, size = size, point = point, x = x, y = y, color = color, font = "", outline = "global" }
end

local function Fade()
    return { fadeAlpha = 0, fadeIn = 0.15, fadeOut = 0.3, delay = 0.5, showInCombat = false }
end

local function BarDefaults(o)
    local t = {
        enabled       = true,
        -- layout
        buttons       = 12,
        perRow        = 12,
        width         = 36,
        height        = 36,
        spacing       = 2,
        orientation   = "HORIZONTAL",       -- HORIZONTAL = fill rows first, VERTICAL = columns first
        growDirection = "TOPLEFT",          -- start corner: TOPLEFT | TOPRIGHT | BOTTOMLEFT | BOTTOMRIGHT
        -- visibility
        visibility       = "always",        -- always | combat | nocombat | mouseover | hidden | custom
        visibilityCustom = "[petbattle] hide; show",
        hidePetBattle = true,
        hideInVehicle = true,               -- bar 1 keeps showing (it pages to the vehicle abilities)
        hideMounted   = false,
        hideNoTarget  = false,
        hideNoEnemy   = false,
        dragShow      = true,               -- show while an action is on the cursor
        alpha         = 1,
        mouseover     = Fade(),
        clickThrough  = false,
        tooltip       = "always",           -- always | ooc | never
        showEmpty     = true,
        -- style
        iconZoom      = 0.08,
        backdrop      = { show = true, colorMode = "theme", color = { 0.06, 0.06, 0.07 }, alpha = 0.75 },
        border        = { size = 1, color = "theme", customColor = { 0, 0, 0 } },
        barBg         = { show = false, color = { 0, 0, 0 }, alpha = 0.5, padding = 3, border = true },
        -- texts
        hotkey        = Text(10, "TOPRIGHT", -2, -3, { 0.87, 0.87, 0.87 }),
        macro         = Text(9, "BOTTOM", 0, 3, { 0.75, 0.75, 0.75 }),
        count         = Text(11, "BOTTOMRIGHT", -2, 3, { 1, 1, 1 }),
        cooldown      = { text = true, size = 14, x = 0, y = 0, color = { 1, 1, 1 }, fit = true,
                          fitScale = 0.34,     -- number size relative to the button when fit is on
                          abbrev = true,       -- "2m" instead of "1:44" above one minute
                          swipeAlpha = 0.75, edge = true, font = "", outline = "global" },
    }
    t.hotkey.hideEmpty = false
    for k, v in pairs(o or {}) do t[k] = v end
    return t
end

local function Smaller(width, perRow, extra)
    local o = { width = width, height = width, perRow = perRow }
    for k, v in pairs(extra or {}) do o[k] = v end
    return o
end

local DEFAULTS = {
    global = {
        font            = "",               -- "" = theme font
        fontOutline     = "OUTLINE",
        abbreviateKeys  = true,
        lockModifier    = "shift",          -- shift | alt | ctrl | none (fully locked); unlocked = CVar off
        -- button states
        rangeColoring   = true,
        rangeColor      = { 0.85, 0.12, 0.12 },
        usableColoring  = true,
        manaColor       = { 0.45, 0.45, 1.0 },
        unusableColor   = { 0.4, 0.4, 0.4 },
        notLearnedColor = { 0.3, 0.3, 0.3 },
        desaturateUnusable = false,
        cooldownDesaturate = true,          -- desaturate icons on a real cooldown (not the GCD)
        -- feedback textures
        pushed          = { mode = "accent", color = { 1, 1, 1 }, alpha = 0.35 },
        highlight       = { mode = "white", color = { 1, 1, 1 }, alpha = 0.18 },
        checked         = { mode = "accent", color = { 1, 1, 1 }, alpha = 0.30 },
        -- proc glow
        glow            = { enabled = true, style = "proc", colorMode = "default", color = { 1, 0.8, 0.2 } },
        hideCastAnim    = true,             -- hide the cast / interrupt animations on our buttons
        -- mouseover
        linkMouseover   = false,            -- hovering one faded bar shows all faded bars
    },
    bars = {
        MainBar = BarDefaults({ hideInVehicle = false, paging = {}, pagingCustom = "",
                                disableFormPaging = false, disableSkyridingPaging = false }),
        Bar2    = BarDefaults(Smaller(30, 6, { visibility = "mouseover" })),
        Bar3    = BarDefaults(Smaller(30, 6, { visibility = "mouseover" })),
        Bar4    = BarDefaults(),
        Bar5    = BarDefaults(),
        Bar6    = BarDefaults(Smaller(34, 2, { visibility = "mouseover", orientation = "HORIZONTAL" })),
        Bar7    = BarDefaults(Smaller(34, 2, { visibility = "mouseover" })),
        Bar8    = BarDefaults(),
        Bar9    = BarDefaults(Smaller(34, 2, { visibility = "mouseover" })),
        Bar10   = BarDefaults({ enabled = false }),
        PetBar  = BarDefaults(Smaller(30, 10, { buttons = 10 })),
        StanceBar = BarDefaults(Smaller(28, 10, { buttons = 10 })),
    },
    extra = {
        enabled         = true,
        scale           = 1,
        hideArtwork     = true,
        zoneHideArtwork = true,
        skin            = true,
        hotkey          = true,
        hotkeySize      = 12,
        mirrorKeybind   = true,
    },
    vehicle = {
        enabled = true,
        size    = 32,
    },
    micro = { enabled = true, visibility = "always", scale = 1, alpha = 1, mouseover = Fade() },
    bags  = { enabled = true, visibility = "always", scale = 1, alpha = 1, mouseover = Fade() },
}
DEFAULTS.bars.PetBar.macro.show = false
DEFAULTS.bars.PetBar.count.show = false
DEFAULTS.bars.StanceBar.macro.show = false
DEFAULTS.bars.StanceBar.count.show = false
DEFAULTS.bars.StanceBar.hotkey.size = 9

local AB = GUI:NewModule("ActionBars", {
    label    = "Action Bars",
    desc     = "Action bars 1-10, pet and stance bar, extra action, zone ability, vehicle leave, micro menu and bags.",
    order    = 20,
    defaults = DEFAULTS,
})

AB.BARS     = BARS
AB.LOOKUP   = LOOKUP
AB.SPECIAL  = SPECIAL
AB.frames   = {}     -- barKey -> secure bar frame
AB.buttons  = {}     -- barKey -> { button, ... }
AB.slotButtons = {}  -- action slot -> own button (bars 1-10)
AB.active   = {}     -- own action buttons of enabled bars (dispatcher list)

-------------------------------------------------------------------------------
-- WoW Forever: dual spec (talent group) switch window. While it is open no
-- action / spell / cooldown / stance query runs and stance buttons are not
-- re-anchored (the client crashed on those during the switch); one full
-- refresh follows once it has settled. Always false on Retail.
-------------------------------------------------------------------------------
if GUI.isForever and GUI.Compat and GUI.Compat.IsTalentSwapping then
    local IsSwapping = GUI.Compat.IsTalentSwapping
    AB.Swapping = function() return IsSwapping() and true or false end
else
    AB.Swapping = function() return false end
end

-- Per-frame state lives here, never on the frames themselves.
local frameData = U.WeakTable()
function AB:FD(frame)
    local d = frameData[frame]
    if not d then
        d = {}
        frameData[frame] = d
    end
    return d
end

-------------------------------------------------------------------------------
-- DB access
-------------------------------------------------------------------------------
function AB:BarDB(key)
    return self.db.bars[key]
end

function AB:Global()
    return self.db.global
end

function AB:Info(key)
    return LOOKUP[key]
end

function AB:MaxButtons(key)
    return LOOKUP[key] and LOOKUP[key].count or 12
end

-- Number of buttons shown on a bar (clamped; stance follows the known forms)
function AB:NumButtons(key)
    local d = self:BarDB(key)
    local n = U.Clamp(tonumber(d.buttons) or 12, 1, self:MaxButtons(key))
    return n
end

function AB:IsBarEnabled(key)
    local d = self.db and self.db.bars[key]
    return d and d.enabled and true or false
end

-------------------------------------------------------------------------------
-- Theme helpers
-------------------------------------------------------------------------------
-- mode: theme | accent | class | custom | white | default
function AB:ResolveColor(mode, custom, fallbackKey)
    if mode == "accent" then return T:Accent() end
    if mode == "class" then
        local _, class = UnitClass("player")
        return U.ClassColor(class)
    end
    if mode == "white" then return 1, 1, 1 end
    if mode == "custom" and type(custom) == "table" then
        return custom[1] or 1, custom[2] or 1, custom[3] or 1
    end
    local r, g, b = T:Color(fallbackKey or "border")
    return r, g, b
end

-- Font hierarchy: theme (Global Settings) -> module font / outline ("" =
-- theme) -> per-text override in cfg (font "" / outline "global" = inherit).
function AB:ApplyFont(fs, size, cfg)
    if not fs then return end
    local g = self:Global()
    local face = (cfg and cfg.font and cfg.font ~= "") and cfg.font or g.font   -- "" -> theme font
    local flags = T:OutlineFlag(cfg and cfg.outline, g.fontOutline or "OUTLINE") or ""
    local path = T:Font(size, flags, face)
    fs:SetFont(path, size or 12, flags)
    if not fs:GetFont() then fs:SetFont(STANDARD_TEXT_FONT, size or 12, flags) end
    if flags == "" and T:Get().fontShadow then
        fs:SetShadowColor(0, 0, 0, 0.85)
        fs:SetShadowOffset(1, -1)
    else
        fs:SetShadowOffset(0, 0)
    end
end

-------------------------------------------------------------------------------
-- Hotkey text (abbreviated like "S1", "CM4", "WU")
-------------------------------------------------------------------------------
local KEY_REPLACEMENTS = {
    { "CTRL%-", "C" }, { "ALT%-", "A" }, { "SHIFT%-", "S" }, { "META%-", "M" },
    { "MOUSEWHEELUP", "WU" }, { "MOUSEWHEELDOWN", "WD" },
    { "NUMPADDECIMAL", "N." }, { "NUMPADPLUS", "N+" }, { "NUMPADMINUS", "N-" },
    { "NUMPADMULTIPLY", "N*" }, { "NUMPADDIVIDE", "N/" }, { "NUMPAD", "N" },
    { "BUTTON", "M" }, { "PAGEUP", "PU" }, { "PAGEDOWN", "PD" }, { "SPACE", "Spc" },
    { "INSERT", "Ins" }, { "HOME", "Hm" }, { "DELETE", "Del" }, { "CAPSLOCK", "Caps" },
    { "BACKSPACE", "Bs" }, { "ESCAPE", "Esc" }, { "ENTER", "Ent" }, { "TAB", "Tab" },
}

-- memoized per key and mode: the text only depends on the key string and the
-- abbreviate setting (called per button on every refresh / pet aura / stance)
local keyCache = { [true] = {}, [false] = {} }

function AB:FormatKey(key)
    if type(key) ~= "string" or key == "" then return "" end
    if issecretvalue and issecretvalue(key) then return key end
    local abbr = self:Global().abbreviateKeys and true or false
    local c = keyCache[abbr]
    local v = c[key]
    if v then return v end
    if not abbr then
        v = (GetBindingText and GetBindingText(key)) or key
    else
        v = key
        for _, r in ipairs(KEY_REPLACEMENTS) do
            v = v:gsub(r[1], r[2])
        end
    end
    c[key] = v
    return v
end

-------------------------------------------------------------------------------
-- Action button lock / pickup modifier (CVar lockActionBars + PICKUPACTION)
-------------------------------------------------------------------------------
local MODIFIER_MAP = { shift = "SHIFT", alt = "ALT", ctrl = "CTRL" }

function AB:GetLockMode()
    if GetCVar("lockActionBars") ~= "1" then return "unlocked" end
    return self:Global().lockModifier or "shift"
end

-- Sync WoW's PICKUPACTION modified click with our setting. The secure pickup
-- snippet on every button reads IsModifiedClick("PICKUPACTION").
function AB:ApplyPickupModifier(mode)
    local wowMod = MODIFIER_MAP[mode]
    if wowMod and not InCombatLockdown() then
        SetModifiedClick("PICKUPACTION", wowMod)
        local bindingSet = GetCurrentBindingSet and GetCurrentBindingSet()
        if bindingSet == 1 or bindingSet == 2 then
            SaveBindings(bindingSet)
        end
    end
end

function AB:SetLockMode(v)
    if v == "unlocked" then
        SetCVar("lockActionBars", "0")
    else
        SetCVar("lockActionBars", "1")
        self:Global().lockModifier = v
    end
    self:ApplyPickupModifier(v)
    self:ApplyPickupLock()
end

-- Propagate the fully-locked state to our buttons (read by the secure wrap)
function AB:ApplyPickupLock()
    local fully = (self:GetLockMode() == "none")
    GUI:RunOOC(function()
        for _, info in ipairs(BARS) do
            if not info.isPetBar and not info.isStance then
                for _, btn in ipairs(AB.buttons[info.key] or {}) do
                    btn:SetAttribute("gravFullyLocked", fully or nil)
                end
            end
        end
    end, "ab-pickuplock")
end

-------------------------------------------------------------------------------
-- Cast on key down (Blizzard CVar, read by the secure action button code)
-------------------------------------------------------------------------------
function AB:GetCastOnKeyDown()
    return GetCVar("ActionButtonUseKeyDown") == "1"
end

function AB:SetCastOnKeyDown(v)
    if InCombatLockdown() then return end
    SetCVar("ActionButtonUseKeyDown", v and "1" or "0")
    -- coalesced with the CVAR_UPDATE path (ApplyKeyDown runs once per frame)
    if self.isSetup then self:ApplyKeyDown() end
end

-------------------------------------------------------------------------------
-- Copy settings between bars (like unit frames). Bar specific values
-- (enabled, paging) and positions stay untouched; only keys both bars have
-- are copied, in place, so open option pages keep working.
-------------------------------------------------------------------------------
local COPY_SKIP = { enabled = true, paging = true, pagingCustom = true,
                    disableFormPaging = true, disableSkyridingPaging = true }

local function CopyInto(dst, src)
    for k, v in pairs(src) do
        if dst[k] ~= nil then
            if type(v) == "table" and type(dst[k]) == "table" then
                CopyInto(dst[k], v)
            else
                dst[k] = U.DeepCopy(v)
            end
        end
    end
end

function AB:CopyBarSettings(from, to)
    if from == to then return end
    local src, dst = self:BarDB(from), self:BarDB(to)
    if not (src and dst) then return end
    for k, v in pairs(src) do
        if not COPY_SKIP[k] and dst[k] ~= nil then
            if type(v) == "table" and type(dst[k]) == "table" then
                CopyInto(dst[k], v)
            else
                dst[k] = U.DeepCopy(v)
            end
        end
    end
    local max = self:MaxButtons(to)
    dst.buttons = U.Clamp(dst.buttons or max, 1, max)
    dst.perRow = U.Clamp(dst.perRow or max, 1, max)
    self:RefreshBar(to)
end

-------------------------------------------------------------------------------
-- Settings validation (also after profile switches / imports)
-------------------------------------------------------------------------------
local VISIBILITY = { always = true, combat = true, nocombat = true, mouseover = true, hidden = true, custom = true }

function AB:OnInitialize()
    local defaults = GUI.defaults.profile.actionbars
    self.db.global = self.db.global or U.DeepCopy(defaults.global)
    self.db.bars = self.db.bars or {}
    for _, info in ipairs(BARS) do
        local d = self.db.bars[info.key]
        if type(d) ~= "table" then
            d = U.DeepCopy(defaults.bars[info.key])
            self.db.bars[info.key] = d
        end
        U.MergeDefaults(d, defaults.bars[info.key])
        if not VISIBILITY[d.visibility] then d.visibility = "always" end
        d.buttons = U.Clamp(tonumber(d.buttons) or info.count, 1, info.count)
        d.perRow = U.Clamp(tonumber(d.perRow) or info.count, 1, info.count)
    end
    for key in pairs(SPECIAL) do
        self.db[key] = self.db[key] or U.DeepCopy(defaults[key])
        U.MergeDefaults(self.db[key], defaults[key])
    end
    U.MergeDefaults(self.db.global, defaults.global)
    self.db.global.cooldownDim, self.db.global.cooldownDimColor = nil, nil

    -- Blizzard's bars are disposed as early as possible (profile loaded,
    -- before any of our buttons exist) - only when the module is enabled.
    if self:IsEnabledInProfile() and not self.disposed and not InCombatLockdown() then
        self:Dispose()
    end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
-- WoW Forever: "Show Numbers for Cooldowns" defaults to off there (Retail:
-- on). Turned on once per account so the cooldown numbers of our buttons show;
-- afterwards the player's choice in Blizzard's options is respected.
function AB:ForeverCooldownNumbers()
    local g = GUI.db and GUI.db.global
    if not g or g.abForeverCdNumbers then return end
    g.abForeverCdNumbers = true
    if GetCVar("countdownForCooldowns") == "0" then pcall(SetCVar, "countdownForCooldowns", "1") end
end

function AB:OnEnable()
    if GUI.isForever then self:ForeverCooldownNumbers() end
    -- One tick after PLAYER_LOGIN (Edit Mode applies its layout first; doing
    -- this inside PLAYER_LOGIN runs into Edit Mode's secret taint). Secure
    -- frames can only be built out of combat: after a reload in combat the
    -- bars appear as soon as combat ends.
    C_Timer.After(0, function()
        GUI:RunOOC(function() AB:Setup() end, "ab-setup")
    end)
end

function AB:OnProfileChanged()
    self:OnInitialize()
    self:RefreshAll()
    if self.isSetup then
        -- lockModifier lives in the profile: re-sync PICKUPACTION + button lock
        self:ApplyPickupModifier(self:GetLockMode())
        self:ApplyPickupLock()
    end
end

-------------------------------------------------------------------------------
-- Live refresh after option changes
--   RefreshBar(key)    layout + visibility + paging + style of one bar
--   RefreshStyle(key)  look only (textures, fonts, colors) - combat safe
--   RefreshAll()
-------------------------------------------------------------------------------
function AB:RefreshStyle(key)
    if not self.isSetup then return end
    local btns = self.buttons[key]
    if not btns then return end
    for _, btn in ipairs(btns) do
        self:StyleButton(btn, key)
    end
    self:StyleBarBackground(key)
    self:UpdateBarContent(key)
end

function AB:RefreshBar(key)
    if not self.isSetup then return end
    if SPECIAL[key] then
        self:RefreshSpecial(key)
        return
    end
    GUI:RunOOC(function()
        AB:UpdateBar(key)
        AB:RebuildActiveList()
        AB:UpdateKeybinds()
        AB:RefreshStyle(key)
        AB:UpdateFadeTargets()
        AB:ReacquireRange()
        AB:QueueGlowRescan()
    end, "ab-bar-" .. key)
end

function AB:RefreshAll()
    if not self.isSetup then return end
    for _, info in ipairs(BARS) do self:RefreshBar(info.key) end
    for key in pairs(SPECIAL) do self:RefreshSpecial(key) end
    self:RefreshGlobal()
end

-- Global options (colors, fonts, glow, feedback textures)
function AB:RefreshGlobal()
    if not self.isSetup then return end
    for _, info in ipairs(BARS) do
        self:RefreshStyle(info.key)
    end
    self:RefreshAllKeybindText()
    self:RefreshGlowStyle()
    self:ReacquireRange()
    self:UpdateFadeTargets()
end

function AB:SetBarEnabled(key, enabled)
    self:BarDB(key).enabled = enabled and true or false
    GUI:SetMoverEnabled("AB_" .. key, enabled and true or false)
    self:RefreshBar(key)
end
