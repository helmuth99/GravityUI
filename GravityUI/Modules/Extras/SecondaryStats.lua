-------------------------------------------------------------------------------
-- GravityUI - Extras: Secondary Stats
-- A small window with your stats as text, like the character sheet:
--   Critical Strike   1,103 (30.0%)
--   Haste               835 (23.7%)   ...
-- Rows: crit, haste, mastery, versatility, leech, avoidance, speed and for
-- tanks dodge, parry, block, armor - each switchable. Optional thin bar under
-- every row (percent of 100), stat colors, title, background, border, fonts,
-- visibility (always / combat / out of combat / group / instance).
-- Edit Mode element "Secondary Stats"; can also be dragged while unlocked.
--
-- Midnight 12.x: in restricted combat the stat APIs return secret values.
-- Those only travel into SetFormattedText (engine-side formatting); sums and
-- thousands separators are used for plain values only. Bars take plain
-- values; a secret one is tried protected (12.2 refuses untagged secrets),
-- otherwise the bar keeps its last plain value.
-------------------------------------------------------------------------------
local _, GUI = ...
local EX = GUI:GetModule("Extras")
if not EX then return end

local T = GUI.Theme
local U = GUI.Utils
local issecretvalue = issecretvalue or function() return false end
local floor, max, min = math.floor, math.max, math.min

local TICK_KEY = "extras:secondarystats"
local INTERVAL = 0.25

local function C(r, g, b) return { r, g, b, 1 } end

-- every row: label, default on, stat color
local STATS = {
    { key = "crit",      label = STAT_CRITICAL_STRIKE or "Critical Strike", on = true,  color = C(1, 0.45, 0.2) },
    { key = "haste",     label = STAT_HASTE or "Haste",                     on = true,  color = C(1, 0.82, 0.2) },
    { key = "mastery",   label = STAT_MASTERY or "Mastery",                 on = true,  color = C(0.66, 0.4, 1) },
    { key = "vers",      label = STAT_VERSATILITY or "Versatility",         on = true,  color = C(0.3, 0.85, 1) },
    { key = "leech",     label = STAT_LIFESTEAL or "Leech",                 on = false, color = C(1, 0.3, 0.4) },
    { key = "avoidance", label = STAT_AVOIDANCE or "Avoidance",             on = false, color = C(0.4, 1, 0.5) },
    { key = "speed",     label = STAT_SPEED or "Speed",                     on = false, color = C(0.85, 0.85, 0.95) },
    { key = "dodge",     label = STAT_DODGE or "Dodge",                     on = true,  color = C(0.9, 0.75, 0.45), tank = true },
    { key = "parry",     label = STAT_PARRY or "Parry",                     on = true,  color = C(0.8, 0.6, 0.4),   tank = true },
    { key = "block",     label = STAT_BLOCK or "Block",                     on = true,  color = C(0.7, 0.7, 0.75),  tank = true },
    { key = "armor",     label = STAT_ARMOR or "Armor",                     on = false, color = C(0.6, 0.65, 0.7),  tank = true },
}

local rowDefaults, colorDefaults = {}, {}
for _, s in ipairs(STATS) do
    rowDefaults[s.key] = s.on
    colorDefaults[s.key] = s.color
end

local SS = EX:RegisterExtra({
    key = "secondaryStats",
    label = "Secondary Stats",
    order = 40,
    retailOnly = true,
    keywords = "secondary stats crit critical strike haste mastery versatility leech avoidance speed dodge parry block armor tank character sheet window",
    defaults = {
        enabled = false,
        locked = true,
        rows = rowDefaults,
        tankOnly = true,                 -- dodge / parry / block / armor only in a tank spec
        showRating = true,
        showPercent = true,
        decimals = 1,
        showTitle = true,
        title = "Secondary",
        width = 220,
        rowHeight = 18,
        spacing = 2,
        padding = 6,
        bars = true,
        barHeight = 3,
        barTexture = "",
        font = "",
        fontSize = 12,
        outline = "global",
        titleSize = 13,
        statColors = true,               -- bars in the stat colors
        colors = colorDefaults,
        labelColor = "white",            -- white | accent | class | stat | custom
        labelCustom = { 1, 1, 1, 1 },
        valueColor = "white",            -- white | accent | class | stat | custom
        valueCustom = { 1, 1, 1, 1 },
        titleColor = "accent",           -- accent | class | white | custom
        titleCustom = { 1, 1, 1, 1 },
        bgColor = { 0.03, 0.03, 0.045, 0.75 },
        border = "theme",                -- theme | accent | class | custom | none
        borderCustom = { 0, 0, 0, 1 },
        visibility = "always",           -- always | combat | nocombat | group | instance
        alpha = 1,
        oocAlpha = 1,                    -- out of combat
    },
    mover = { key = "EX_SecondaryStats", label = "Secondary Stats", w = 220, h = 120,
              default = { "LEFT", "LEFT", 300, 0 } },
})
SS.STATS = STATS

-------------------------------------------------------------------------------
-- Values
-------------------------------------------------------------------------------
local function Plain(v) return v ~= nil and not issecretvalue(v) end

local function Rating(id)
    if not (id and GetCombatRating) then return nil end
    local ok, v = pcall(GetCombatRating, id)
    if ok then return v end
end

local function Pass(ok, ...)
    if ok then return ... end
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    return Pass(pcall(fn, ...))
end

local SS_primaryCache   -- { primary, role } of the current spec (reset on spec / role change)
local function PrimaryStat()
    if SS_primaryCache then return SS_primaryCache[1], SS_primaryCache[2] end
    local CS = C_SpecializationInfo or {}
    local getSpec = CS.GetSpecialization or GetSpecialization
    local getInfo = CS.GetSpecializationInfo or GetSpecializationInfo
    local idx = Call(getSpec)
    if not (Plain(idx) and idx) then return nil, nil end
    local _, _, _, _, role, primary = Call(getInfo, idx)
    primary, role = Plain(primary) and primary or nil, Plain(role) and role or nil
    if primary or role then SS_primaryCache = { primary, role } end
    return primary, role
end

local function IsTank()
    local _, role = PrimaryStat()
    if role then return role == "TANK" end
    local r = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
    return Plain(r) and r == "TANK"
end

-- rating, percent (either may be secret / nil)
local READ = {
    crit = function()
        -- like Blizzard's character sheet: the highest of spell (lowest school
        -- from holy up), ranged and melee crit decides which rating is shown
        local spell
        for school = 2, (MAX_SPELL_SCHOOLS or 7) do
            local v = Call(GetSpellCritChance, school)
            if not Plain(v) or type(v) ~= "number" then spell = nil break end
            spell = spell and min(spell, v) or v
        end
        local ranged, melee = Call(GetRangedCritChance), Call(GetCritChance)
        if spell and Plain(ranged) and Plain(melee) and type(ranged) == "number" and type(melee) == "number" then
            if spell >= ranged and spell >= melee then return Rating(CR_CRIT_SPELL or 11), spell end
            if ranged >= melee then return Rating(CR_CRIT_RANGED or 10), ranged end
            return Rating(CR_CRIT_MELEE or 9), melee
        end
        -- secret chances (restricted combat): cannot compare - by primary stat
        local primary = PrimaryStat()
        if primary == (LE_UNIT_STAT_INTELLECT or 4) then
            return Rating(CR_CRIT_SPELL or 11), Call(GetSpellCritChance, 2)
        end
        return Rating(CR_CRIT_MELEE or 9), Call(GetCritChance)
    end,
    haste = function() return Rating(CR_HASTE_MELEE or 18), Call(GetHaste) end,
    mastery = function() return Rating(CR_MASTERY or 26), (Call(GetMasteryEffect)) end,
    vers = function()
        local id = CR_VERSATILITY_DAMAGE_DONE or 29
        local a = Call(GetCombatRatingBonus, id)
        local b = Call(GetVersatilityBonus, id)
        if Plain(a) and Plain(b) then return Rating(id), (a or 0) + (b or 0) end
        return Rating(id), a
    end,
    leech = function() return Rating(CR_LIFESTEAL or 17), Call(GetLifesteal) end,
    avoidance = function() return Rating(CR_AVOIDANCE or 21), Call(GetAvoidance) end,
    speed = function() return Rating(CR_SPEED or 14), Call(GetSpeed) end,
    dodge = function() return Rating(CR_DODGE or 3), Call(GetDodgeChance) end,
    parry = function() return Rating(CR_PARRY or 4), Call(GetParryChance) end,
    block = function() return Rating(CR_BLOCK or 5), Call(GetBlockChance) end,
    armor = function()
        local _, eff = Call(UnitArmor, "player")
        local pct
        if Plain(eff) and eff and C_PaperDollInfo and C_PaperDollInfo.GetArmorEffectiveness then
            local lvl = UnitEffectiveLevel and UnitEffectiveLevel("player")
            local e = Plain(lvl) and Call(C_PaperDollInfo.GetArmorEffectiveness, eff, lvl)
            if Plain(e) and type(e) == "number" then pct = e * 100 end
        end
        return eff, pct
    end,
}

-------------------------------------------------------------------------------
-- Colors
-------------------------------------------------------------------------------
local function Mode(mode, custom, stat)
    if mode == "accent" then return T:Accent() end
    if mode == "class" then
        local _, class = UnitClass("player")
        return U.ClassColor(class)
    end
    if mode == "stat" and stat then return stat[1] or 1, stat[2] or 1, stat[3] or 1 end
    if mode == "custom" then
        local c = custom or { 1, 1, 1 }
        return c[1] or 1, c[2] or 1, c[3] or 1
    end
    return 1, 1, 1
end

function SS:StatColor(key)
    local c = self:DB().colors[key] or colorDefaults[key] or C(1, 1, 1)
    return c
end

-------------------------------------------------------------------------------
-- Frames (children of the Edit Mode holder)
-------------------------------------------------------------------------------
function SS:Build()
    if self.frame then return end
    local holder = self:Holder()
    local f = CreateFrame("Frame", "GravityUI_SecondaryStats", holder)
    f:SetPoint("TOPLEFT", holder, "TOPLEFT")
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(10)
    f:EnableMouse(false)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function() SS:DragStart() end)
    f:SetScript("OnDragStop", function() SS:DragStop() end)
    f:Hide()
    GUI:CreateBackdrop(f)
    self.frame = f
    f.title = f:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(f.title, 13)
    f.title:SetJustifyH("LEFT")
    self.rows = {}
end

function SS:Row(i)
    local r = self.rows[i]
    if r then return r end
    local f = self.frame
    r = {}
    r.label = f:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(r.label, 12)
    r.label:SetJustifyH("LEFT")
    r.label:SetWordWrap(false)
    r.value = f:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(r.value, 12)
    r.value:SetJustifyH("RIGHT")
    r.value:SetWordWrap(false)
    r.bar = CreateFrame("StatusBar", nil, f)
    r.bar:SetMinMaxValues(0, 100)
    r.bar:SetValue(0)
    r.barBg = r.bar:CreateTexture(nil, "BACKGROUND")
    r.barBg:SetAllPoints()
    self.rows[i] = r
    return r
end

-- rows to show (settings + tank spec)
function SS:ActiveStats()
    local db = self:DB()
    local tank = IsTank()
    local out = {}
    for _, s in ipairs(STATS) do
        if db.rows[s.key] and not (s.tank and db.tankOnly and not tank) then out[#out + 1] = s end
    end
    return out
end

local function BarTexture(db)
    if db.barTexture and db.barTexture ~= "" then return GUI.Media:Statusbar(db.barTexture) end
    return T:Statusbar()
end

function SS:Layout()
    local db = self:DB()
    local f = self.frame
    local stats = self:ActiveStats()
    self.active = stats
    local w = max(80, tonumber(db.width) or 220)
    local pad = db.padding or 6
    local rh = max(10, db.rowHeight or 18)
    local gap = db.spacing or 2
    local barH = db.bars and max(1, db.barHeight or 3) or 0
    local outline = (db.outline and db.outline ~= "global") and db.outline or nil
    local y = -pad
    -- drawing layer: Low (below the action bars) unless the element has its
    -- own layer in Edit Mode (set on the holder, passed on to this window);
    -- the bars are child frames one level above the window
    local cs, cl = GUI:GetMoverLayer(self.mover.key)
    if not (cs or cl) then
        f:SetFrameStrata("LOW")
        f:SetFrameLevel(1)
    end
    local lvl = f:GetFrameLevel()
    for _, row in ipairs(self.rows) do row.bar:SetFrameLevel(lvl + 1) end
    -- title
    if db.showTitle and db.title and db.title ~= "" then
        T:ApplyFont(f.title, db.titleSize or 13, outline, nil, db.font)
        f.title:SetTextColor(Mode(db.titleColor, db.titleCustom))
        f.title:ClearAllPoints()
        f.title:SetPoint("TOPLEFT", f, "TOPLEFT", pad, y)
        f.title:SetPoint("RIGHT", f, "RIGHT", -pad, 0)
        f.title:SetText(db.title)
        f.title:Show()
        y = y - (db.titleSize or 13) - 4
    else
        f.title:Hide()
    end
    local tex = BarTexture(db)
    for i, s in ipairs(stats) do
        local r = self:Row(i)
        r.stat = s
        local sc = self:StatColor(s.key)
        T:ApplyFont(r.label, db.fontSize or 12, outline, nil, db.font)
        T:ApplyFont(r.value, db.fontSize or 12, outline, nil, db.font)
        r.label:SetTextColor(Mode(db.labelColor, db.labelCustom, sc))
        r.value:SetTextColor(Mode(db.valueColor, db.valueCustom, sc))
        r.label:ClearAllPoints()
        r.label:SetPoint("TOPLEFT", f, "TOPLEFT", pad, y)
        r.label:SetHeight(rh)
        r.value:ClearAllPoints()
        r.value:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, y)
        r.value:SetHeight(rh)
        r.label:SetPoint("RIGHT", r.value, "LEFT", -6, 0)
        r.label:SetText(s.label)
        r.label:Show()
        r.value:Show()
        y = y - rh
        if barH > 0 then
            r.bar:ClearAllPoints()
            r.bar:SetFrameLevel(lvl + 1)
            r.bar:SetPoint("TOPLEFT", f, "TOPLEFT", pad, y)
            r.bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, y)
            r.bar:SetHeight(barH)
            r.bar:SetStatusBarTexture(tex)
            local br, bg, bb
            if db.statColors then br, bg, bb = sc[1], sc[2], sc[3] else br, bg, bb = T:Accent() end
            r.bar:SetStatusBarColor(br, bg, bb, 1)
            r.barBg:SetColorTexture(br * 0.2, bg * 0.2, bb * 0.2, 0.5)
            r.bar:Show()
            y = y - barH - 1
        else
            r.bar:Hide()
        end
        y = y - gap
    end
    for i = #stats + 1, #self.rows do
        local r = self.rows[i]
        r.label:Hide(); r.value:Hide(); r.bar:Hide()
    end
    local h = -y + pad - gap
    f:SetSize(w, max(h, rh + pad * 2))
    self:SetHolderSize(w, max(h, rh + pad * 2))
    -- background + border
    local c = db.bgColor or { 0, 0, 0, 0.75 }
    GUI:SetBackdropColor(f, c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 0.75)
    local mode = db.border
    if mode == "none" then
        GUI:SetBorderSize(f, 0)
    else
        GUI:SetBorderSize(f, 1)
        if mode == "theme" then
            GUI:SetBorderColor(f, T:Color("border"))
        else
            local r, g, b = Mode(mode, db.borderCustom)
            GUI:SetBorderColor(f, r, g, b, 1)
        end
    end
end

-------------------------------------------------------------------------------
-- Painting
-------------------------------------------------------------------------------
local function Thousands(n)
    if BreakUpLargeNumbers then return BreakUpLargeNumbers(floor(n + 0.5)) end
    return tostring(floor(n + 0.5))
end

function SS:Paint()
    local f, db = self.frame, self:DB()
    if not (f and f:IsShown() and self.active) then return end
    local dec = db.decimals or 1
    local F = self:Formats(dec)
    local pctFmt = F.pct
    for i, s in ipairs(self.active) do
        local r = self.rows[i]
        local rating, pct = READ[s.key]()
        local showR, showP
        if s.key == "armor" then
            showR = rating ~= nil                         -- armor: the value itself
            showP = db.showPercent and pct ~= nil
        else
            showR = db.showRating and rating ~= nil
            showP = db.showPercent and pct ~= nil
        end
        local rPlain, pPlain = Plain(rating), Plain(pct)
        -- unchanged plain values (and settings): the row keeps its text / bar
        local plain = (rating == nil or rPlain ~= nil) and (pct == nil or pPlain ~= nil)
        local same = plain and r.mKey == s.key and r.mR == rPlain and r.mP == pPlain and r.mSR == showR
            and r.mSP == showP and r.mF == F and r.mBars == db.bars
        if plain then
            r.mKey, r.mR, r.mP, r.mSR, r.mSP, r.mF, r.mBars = s.key, rPlain, pPlain, showR, showP, F, db.bars
        else
            r.mKey = nil
        end
        if not same then
        if showR and showP then
            if rPlain and pPlain then
                r.value:SetFormattedText(F.both, Thousands(rating), pct)
            else
                r.value:SetFormattedText(F.bothSecret, rating, pct)
            end
        elseif showR then
            if rPlain then r.value:SetText(Thousands(rating)) else r.value:SetFormattedText("%d", rating) end
        elseif showP then
            r.value:SetFormattedText(pctFmt, pct)
        else
            r.value:SetText("")
        end
        if db.bars and pct ~= nil then
            if pPlain then
                r.bar:SetValue(min(100, max(0, pct)))
            else
                pcall(r.bar.SetValue, r.bar, pct)
            end
        end
        end
    end
end

local function OnTick() SS:Paint() end

-- format strings per decimals setting, built once (no concat per tick)
local FMT = {}
function SS:Formats(dec)
    local f = FMT[dec]
    if not f then
        local p = "%." .. dec .. "f%%"
        f = { pct = p, both = "%s (" .. p .. ")", bothSecret = "%d (" .. p .. ")" }
        FMT[dec] = f
    end
    return f
end

-------------------------------------------------------------------------------
-- Visibility
-------------------------------------------------------------------------------
local function Flag(v) return Plain(v) and v and true or false end

function SS:ShouldShow()
    if self:InEditMode() then return true end
    local db = self:DB()
    local vis = db.visibility
    local combat = SS.inCombat or InCombatLockdown() or Flag(UnitAffectingCombat("player"))
    if vis == "combat" and not combat then return false end
    if vis == "nocombat" and combat then return false end
    if vis == "group" and not Flag(IsInGroup()) then return false end
    if vis == "instance" then
        local inInst = IsInInstance()
        if not Flag(inInst) then return false end
    end
    return true
end

function SS:UpdateShown()
    local f = self.frame
    if not f then return end
    local show = self:Wanted() and self:ShouldShow()
    f:SetShown(show)
    if show then
        local db = self:DB()
        local a
        if self:InEditMode() then a = 1
        elseif SS.inCombat or InCombatLockdown() then a = db.alpha or 1
        else a = db.oocAlpha or 1 end
        f:SetAlpha(a)
        if not GUI.Tick:Has(TICK_KEY) then GUI.Tick:Add(TICK_KEY, OnTick, INTERVAL) end
        self:Paint()
    else
        GUI.Tick:Remove(TICK_KEY)
    end
    self:UpdateMouse()
end

-------------------------------------------------------------------------------
-- Dragging while "Lock position" is off (Edit Mode moves it always)
-------------------------------------------------------------------------------
function SS:UpdateMouse()
    local f = self.frame
    if not f then return end
    local can = f:IsShown() and not self:DB().locked and not GUI:IsUnlocked()
    f:EnableMouse(can and true or false)
    if not can and self.dragging then self:DragStop() end
end

function SS:DragStart()
    if self:DB().locked or GUI:IsUnlocked() or not self.holder or InCombatLockdown() then return end
    self.holder:SetMovable(true)
    self.holder:StartMoving()
    self.dragging = true
end

function SS:DragStop()
    if not self.dragging then return end
    self.dragging = false
    local h = self.holder
    h:StopMovingOrSizing()
    h:SetUserPlaced(false)
    local l, t = h:GetLeft(), h:GetTop()
    if not (l and t) then return end
    local s = h:GetEffectiveScale() / UIParent:GetEffectiveScale()
    GUI:SetMoverPosition(self.mover.key, {
        point = "TOPLEFT", rel = "UIParent", relPoint = "BOTTOMLEFT",
        x = l * s, y = t * s, auto = true,
    })
end

-------------------------------------------------------------------------------
-- Extra lifecycle
-------------------------------------------------------------------------------
function SS:Start()
    self:Build()
    -- (InCombatLockdown is still false inside PLAYER_REGEN_DISABLED)
    local function Vis(_, ev)
        if ev == "PLAYER_REGEN_DISABLED" then SS.inCombat = true
        elseif ev == "PLAYER_REGEN_ENABLED" then SS.inCombat = false end
        SS:UpdateShown()
    end
    local function Relayout() SS_primaryCache = nil; SS:Apply() end
    for _, ev in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE",
                          "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do
        GUI:RegisterEvent(ev, self, Vis)
    end
    GUI:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED", self, Relayout)
    GUI:RegisterEvent("PLAYER_ROLES_ASSIGNED", self, Relayout)
end

function SS:Stop()
    GUI.Tick:Remove(TICK_KEY)
    if self.dragging then self:DragStop() end
    if self.frame then
        self.frame:EnableMouse(false)
        self.frame:Hide()
    end
end

function SS:Apply()
    self:Build()
    self:Layout()
    self:UpdateShown()
end

-------------------------------------------------------------------------------
-- Options (page tab + Edit Mode panel)
-------------------------------------------------------------------------------
local function Items(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { value = e[1], text = e[2] } end
    return out
end
local TEXT_COLORS = Items({ { "white", "White" }, { "stat", "Stat color" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" } })
local TITLE_COLORS = Items({ { "accent", "Accent color" }, { "class", "Class color" }, { "white", "White" }, { "custom", "Custom" } })
local BORDERS = Items({ { "theme", "Theme border" }, { "accent", "Accent color" }, { "class", "Class color" }, { "custom", "Custom" }, { "none", "None" } })
local VIS = Items({ { "always", "Always" }, { "combat", "In combat" }, { "nocombat", "Out of combat" }, { "group", "In a group" }, { "instance", "In instances" } })
local OUTLINES = Items({ { "global", "Theme outline" }, { "", "None" }, { "OUTLINE", "Outline" }, { "THICKOUTLINE", "Thick outline" } })

local function Textures()
    local out = { { value = "", text = "Theme statusbar" } }
    for _, it in ipairs(GUI.Widgets:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

function SS:Sections(L, O, edit)
    local r = O.Ref(self)
    local W = GUI.Widgets
    local S = L:Section("Secondary Stats")
    O.Note(S, "Your stats as text in a small window, like the character sheet: keep an eye on crit, haste, mastery, versatility "
        .. "(and as a tank dodge, parry, block) in combat. Move it in Edit Mode or drag it while \"Lock position\" is off.")
    S:Toggle("Enable Secondary Stats", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    S:Toggle("Lock position", O.Get(r, "locked"), O.Set(self, r, "locked"), "Off: drag the window with the left mouse button (out of combat).")
    if not edit then S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end) end

    local rows = O.Ref(self, "rows")
    S = L:Section("Rows")
    for _, s in ipairs(STATS) do
        S:Toggle(s.label, O.Get(rows, s.key), O.Set(self, rows, s.key), s.tank and "Defense stat (tanks)." or nil)
    end
    S:Toggle("Defense only as tank", O.Get(r, "tankOnly"), O.Set(self, r, "tankOnly"),
        "Dodge, parry, block and armor only show in a tank specialization.")

    S = L:Section("Values")
    S:Toggle("Rating", O.Get(r, "showRating"), O.Set(self, r, "showRating"), "The rating number (1,103).")
    S:Toggle("Percent", O.Get(r, "showPercent"), O.Set(self, r, "showPercent"), "The percentage (30.0%).")
    S:Slider("Decimals", 0, 2, 1, O.Get(r, "decimals"), O.Set(self, r, "decimals"))

    S = L:Section("Layout")
    S:Slider("Width", 100, 500, 1, O.Get(r, "width"), O.Set(self, r, "width"), nil, W.PX)
    S:Slider("Row height", 10, 40, 1, O.Get(r, "rowHeight"), O.Set(self, r, "rowHeight"), nil, W.PX)
    S:Slider("Row spacing", 0, 20, 1, O.Get(r, "spacing"), O.Set(self, r, "spacing"), nil, W.PX)
    S:Slider("Padding", 0, 30, 1, O.Get(r, "padding"), O.Set(self, r, "padding"), nil, W.PX)
    S:Toggle("Title", O.Get(r, "showTitle"), O.Set(self, r, "showTitle"))
    S:DependsOn(S:Edit("Title text", O.Get(r, "title"), O.Set(self, r, "title")), function() return r().showTitle end)
    S:Toggle("Bars", O.Get(r, "bars"), O.Set(self, r, "bars"), "A thin bar under every row (percent of 100).")
    local barsOn = function() return r().bars end
    S:DependAll(barsOn,
        S:Slider("Bar height", 1, 12, 1, O.Get(r, "barHeight"), O.Set(self, r, "barHeight"), nil, W.PX),
        S:Dropdown("Bar texture", Textures, O.Get(r, "barTexture"), O.Set(self, r, "barTexture")),
        S:Toggle("Bars in stat colors", O.Get(r, "statColors"), O.Set(self, r, "statColors"), "Off: accent color."))

    S = L:Section("Font and Colors")
    S:Dropdown("Font", function() return T:FontOverrideItems() end, O.Get(r, "font"), O.Set(self, r, "font"))
    S:Dropdown("Outline", OUTLINES, O.Get(r, "outline"), O.Set(self, r, "outline"))
    S:Slider("Font size", 8, 24, 1, O.Get(r, "fontSize"), O.Set(self, r, "fontSize"))
    S:Slider("Title size", 8, 28, 1, O.Get(r, "titleSize"), O.Set(self, r, "titleSize"))
    S:Dropdown("Label color", TEXT_COLORS, O.Get(r, "labelColor"), O.Set(self, r, "labelColor"))
    S:DependsOn(S:Color("Custom label color", O.CGet(r, "labelCustom"), O.CSet(self, r, "labelCustom")),
        function() return r().labelColor == "custom" end)
    S:Dropdown("Value color", TEXT_COLORS, O.Get(r, "valueColor"), O.Set(self, r, "valueColor"))
    S:DependsOn(S:Color("Custom value color", O.CGet(r, "valueCustom"), O.CSet(self, r, "valueCustom")),
        function() return r().valueColor == "custom" end)
    S:Dropdown("Title color", TITLE_COLORS, O.Get(r, "titleColor"), O.Set(self, r, "titleColor"))
    S:DependsOn(S:Color("Custom title color", O.CGet(r, "titleCustom"), O.CSet(self, r, "titleCustom")),
        function() return r().titleColor == "custom" end)

    local colors = O.Ref(self, "colors")
    S = L:Section("Stat Colors")
    for _, s in ipairs(STATS) do
        S:Color(s.label, O.CGet(colors, s.key), O.CSet(self, colors, s.key))
    end

    S = L:Section("Background and Border")
    S:Color("Background", O.CGet(r, "bgColor"), O.CSet(self, r, "bgColor"), true)
    S:Dropdown("Border", BORDERS, O.Get(r, "border"), O.Set(self, r, "border"))
    S:DependsOn(S:Color("Custom border color", O.CGet(r, "borderCustom"), O.CSet(self, r, "borderCustom")),
        function() return r().border == "custom" end)

    S = L:Section("Visibility")
    S:Dropdown("Show", VIS, O.Get(r, "visibility"), O.Set(self, r, "visibility"))
    S:Slider("Opacity in combat", 0, 1, 0.05, O.Get(r, "alpha"), O.Set(self, r, "alpha"), nil, W.PCT)
    S:Slider("Opacity out of combat", 0, 1, 0.05, O.Get(r, "oocAlpha"), O.Set(self, r, "oocAlpha"), nil, W.PCT)
    O.Note(S, "In instance combat Blizzard hands addons the stats as protected values: the text keeps updating, thousands separators and the bars may pause until the fight ends.")
end
