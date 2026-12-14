-------------------------------------------------------------------------------
-- GravityUI - UI Styling: wide character / inspect layout
-- Shared by Skins\Character.lua and Skins\Inspect.lua (US.CharLayout).
--
--   * an own "sheet" frame (child of the window) defines the styled area:
--     same as the window on other tabs, wider + a bit taller on the paper
--     doll (the window's own size is never changed - the UI panel manager
--     reads it; the sheet only re-anchors Blizzard regions)
--   * slot columns with room for the overlay texts, model in its own lane
--     between the text lanes (no overlaps), weapons in an own row below
--   * every moved Blizzard frame keeps its original anchors and gets them
--     back on restore / narrow mode (no reparenting, no fields on frames)
--   * header: item level (left) and Mythic+ rating (right, tooltip with the
--     best run per dungeon)
--   * stats panel for the character sheet: own rows filled by Blizzard's own
--     stat functions (values + tooltips), sections, colored stat bars
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Usable = US.Usable
local NewTex = US.NewTex

local pcall, type, pairs, ipairs, select, tonumber, tostring = pcall, type, pairs, ipairs, select, tonumber, tostring
local floor, max, min = math.floor, math.max, math.min
local issecretvalue = issecretvalue or function() return false end

local L = {}
US.CharLayout = L

-- geometry (UI units of the window)
L.SLOT = 37          -- slot button size
L.PITCH = 45         -- slot + gap (room for three text lines)
L.TOP = 64           -- first slot below the window top
L.MARGIN = 10        -- outer margin of the slot columns
L.GEMGAP = 11        -- gem column at the inner edge of the slots
L.MODEL_W = 150      -- model lane
L.STATS_W = 206      -- stats column (character)

local function PlainNumber(v)
    if type(v) ~= "number" or issecretvalue(v) then return nil end
    return v
end

local function PlainString(v)
    if type(v) ~= "string" or issecretvalue(v) then return nil end
    return v
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then return nil end
    return a, b, c, d
end
L.PlainNumber, L.PlainString, L.Call = PlainNumber, PlainString, Call

local function SetFont(fs, size, outline)
    local p, s, f = US:FontPath(size, outline)
    if not pcall(fs.SetFont, fs, p, s, f) or not fs:GetFont() then
        pcall(fs.SetFont, fs, STANDARD_TEXT_FONT, s or size, f or "")
    end
end
L.SetFont = SetFont

-- textWidth: width of one overlay text lane; withStats: stats column
function L.Geometry(textWidth, withStats)
    local tw = U.Clamp(tonumber(textWidth) or 120, 90, 220)
    local dollW = 2 * L.MARGIN + 2 * L.SLOT + 2 * L.GEMGAP + 2 * tw + L.MODEL_W
    local colH = 8 * L.PITCH - (L.PITCH - L.SLOT)
    local weaponsTop = L.TOP + colH + 10
    local h = weaponsTop + L.SLOT + 14
    local w = dollW + (withStats and (L.STATS_W + 6) or 0)
    return { tw = tw, dollW = dollW, colH = colH, weaponsTop = weaponsTop, h = h, w = w,
             modelX = L.MARGIN + L.SLOT + L.GEMGAP + tw }
end

-------------------------------------------------------------------------------
-- Layout instance (one per window)
-------------------------------------------------------------------------------
local Inst = {}
local InstMeta = { __index = Inst }

function L.New(window)
    local sheet = CreateFrame("Frame", nil, window)
    US.own[sheet] = true
    sheet:SetAllPoints(window)
    sheet:SetFrameLevel(window:GetFrameLevel())
    sheet:EnableMouse(false)
    return setmetatable({ window = window, sheet = sheet, saved = {}, wide = false }, InstMeta)
end

local function GetPoints(frame)
    local list = {}
    local n = frame:GetNumPoints() or 0
    for i = 1, n do list[i] = { frame:GetPoint(i) } end
    return list
end

function Inst:Save(frame)
    if self.saved[frame] == nil then self.saved[frame] = GetPoints(frame) end
end

-- points = { { point, relativeTo, relativePoint, x, y }, ... }
function Inst:Move(frame, points)
    if not Usable(frame) then return end
    self:Save(frame)
    frame:ClearAllPoints()
    for _, p in ipairs(points) do frame:SetPoint(p[1], p[2], p[3], p[4] or 0, p[5] or 0) end
end

-- same anchors, but relative to `to` wherever they were relative to `from`
function Inst:Retarget(frame, from, to)
    if not Usable(frame) then return end
    self:Save(frame)
    local list = self.saved[frame]
    local parent = frame.GetParent and frame:GetParent()
    frame:ClearAllPoints()
    for _, p in ipairs(list) do
        local rel = p[2]
        if rel == from or (rel == nil and parent == from) then rel = to end
        frame:SetPoint(p[1], rel, p[3], p[4] or 0, p[5] or 0)
    end
end

function Inst:RestoreAll()
    for frame, list in pairs(self.saved) do
        if Usable(frame) then
            frame:ClearAllPoints()
            for _, p in ipairs(list) do frame:SetPoint(p[1], p[2], p[3], p[4] or 0, p[5] or 0) end
        end
        self.saved[frame] = nil
    end
end

function Inst:Wide(w, h)
    local s = self.sheet
    s:ClearAllPoints()
    s:SetPoint("TOPLEFT", self.window, "TOPLEFT", 0, 0)
    s:SetSize(w, h)
    s:Show()
    self.wide = true
end

function Inst:Narrow()
    local s = self.sheet
    s:ClearAllPoints()
    s:SetAllPoints(self.window)
    self.wide = false
    if self.header then self.header:Hide() end
end

-- slot columns + weapons. prefix = "Character" | "Inspect"
local LEFT = { "Head", "Neck", "Shoulder", "Back", "Chest", "Shirt", "Tabard", "Wrist" }
local RIGHT = { "Hands", "Waist", "Legs", "Feet", "Finger0", "Finger1", "Trinket0", "Trinket1" }

function Inst:PlaceSlots(prefix, g)
    local s = self.sheet
    for i, name in ipairs(LEFT) do
        self:Move(_G[prefix .. name .. "Slot"], { { "TOPLEFT", s, "TOPLEFT", L.MARGIN, -(L.TOP + (i - 1) * L.PITCH) } })
    end
    for i, name in ipairs(RIGHT) do
        self:Move(_G[prefix .. name .. "Slot"], { { "TOPRIGHT", s, "TOPLEFT", g.dollW - L.MARGIN, -(L.TOP + (i - 1) * L.PITCH) } })
    end
    -- main hand left of the center, off hand stays chained to it (TOPRIGHT + 5)
    self:Move(_G[prefix .. "MainHandSlot"], { { "TOPLEFT", s, "TOPLEFT", floor(g.dollW / 2 - L.SLOT - 2.5), -g.weaponsTop } })
end

function Inst:PlaceModel(model, g)
    local s = self.sheet
    self:Move(model, { { "TOPLEFT", s, "TOPLEFT", g.modelX, -L.TOP },
                       { "BOTTOMRIGHT", s, "TOPLEFT", g.modelX + L.MODEL_W, -(L.TOP + g.colH) } })
end

-------------------------------------------------------------------------------
-- Mythic+ rating
-------------------------------------------------------------------------------
local function ScoreColor(score, specific)
    local fn = C_ChallengeMode and (specific and C_ChallengeMode.GetSpecificDungeonScoreRarityColor
        or C_ChallengeMode.GetDungeonScoreRarityColor)
    local c = fn and Call(fn, score)
    if type(c) == "table" and c.GetRGB then
        local r, g, b = c:GetRGB()
        return PlainNumber(r) or 1, PlainNumber(g) or 1, PlainNumber(b) or 1
    end
    return 1, 1, 1
end

-- score, r, g, b, runs ({ name, level, score, timed })
function L.MythicPlus(unit)
    local summary = C_PlayerInfo and Call(C_PlayerInfo.GetPlayerMythicPlusRatingSummary, unit)
    local score = type(summary) == "table" and PlainNumber(summary.currentSeasonScore) or nil
    if not score and unit == "player" and C_ChallengeMode then
        score = PlainNumber(Call(C_ChallengeMode.GetOverallDungeonScore))
    end
    if not score or score <= 0 then return nil end
    local r, g, b = ScoreColor(score)
    local runs = {}
    if type(summary) == "table" and type(summary.runs) == "table" then
        for _, run in ipairs(summary.runs) do
            if type(run) == "table" then
                local id = PlainNumber(run.challengeModeID)
                local name = id and C_ChallengeMode and PlainString(Call(C_ChallengeMode.GetMapUIInfo, id))
                local lvl, ms = PlainNumber(run.bestRunLevel), PlainNumber(run.mapScore)
                if name and lvl and ms and ms > 0 then
                    local timed = run.finishedSuccess
                    runs[#runs + 1] = { name = name, level = lvl, score = ms,
                                        timed = (type(timed) == "boolean") and timed or nil }
                end
            end
        end
        table.sort(runs, function(a, b2) return a.score > b2.score end)
    end
    return score, r, g, b, runs
end

local function MythicTooltip(owner)
    local unit = owner and L.headerUnit and L.headerUnit[owner]
    if type(unit) == "function" then unit = unit() end
    if not unit then return end
    local score, r, g, b, runs = L.MythicPlus(unit)
    if not score then return end
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, owner) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    GameTooltip:AddDoubleLine(DUNGEON_SCORE or "Mythic+ Rating", tostring(floor(score + 0.5)), 1, 1, 1, r, g, b)
    if runs and #runs > 0 then
        GameTooltip:AddLine(" ")
        for _, run in ipairs(runs) do
            local rr, rg, rb = ScoreColor(run.score, true)
            local lvl = "+" .. run.level
            if run.timed == false then lvl = "|cff999999" .. lvl .. "|r" end
            GameTooltip:AddDoubleLine(run.name, lvl .. "  " .. floor(run.score + 0.5), 0.9, 0.9, 0.9, rr, rg, rb)
        end
    end
    GameTooltip:Show()
end
L.headerUnit = U.WeakTable()

-------------------------------------------------------------------------------
-- Header: item level (left) + Mythic+ rating (right)
-------------------------------------------------------------------------------
function Inst:Header()
    if self.header then return self.header end
    local h = CreateFrame("Frame", nil, self.sheet)
    US.own[h] = true
    h:SetFrameLevel(self.window:GetFrameLevel() + 20)
    h:SetAllPoints(self.sheet)
    h:EnableMouse(false)
    h.ilvl = h:CreateFontString(nil, "OVERLAY")
    h.ilvlLabel = h:CreateFontString(nil, "OVERLAY")
    local mp = CreateFrame("Frame", nil, h)
    US.own[mp] = true
    mp:SetSize(150, 30)
    mp:EnableMouse(true)
    mp:SetScript("OnEnter", MythicTooltip)
    mp:SetScript("OnLeave", function() GameTooltip:Hide() end)
    h.mp = mp
    h.mpScore = mp:CreateFontString(nil, "OVERLAY")
    h.mpLabel = mp:CreateFontString(nil, "OVERLAY")
    self.header = h
    return h
end

-- ilvlText (string or nil), ilvlColor {r,g,b}; mythicUnit (unit or nil)
function Inst:UpdateHeader(g, ilvlText, ilvlColor, mythicUnit)
    local h = self:Header()
    local s = self.sheet
    for _, fs in ipairs({ h.ilvl, h.ilvlLabel, h.mpScore, h.mpLabel }) do
        SetFont(fs, fs == h.ilvl and 15 or (fs == h.mpScore and 15 or 10), "OUTLINE")
        fs:SetShadowOffset(1, -1)
        fs:SetShadowColor(0, 0, 0, 0.9)
    end
    local dr, dg, db = T:Color("textDim")
    -- item level
    h.ilvlLabel:ClearAllPoints()
    h.ilvlLabel:SetPoint("TOPLEFT", s, "TOPLEFT", 14, -28)
    h.ilvl:ClearAllPoints()
    h.ilvl:SetPoint("TOPLEFT", h.ilvlLabel, "BOTTOMLEFT", 0, -1)
    if ilvlText then
        h.ilvlLabel:SetText(STAT_AVERAGE_ITEM_LEVEL or "Item Level")
        h.ilvlLabel:SetTextColor(dr, dg, db, 1)
        h.ilvl:SetText(ilvlText)
        local c = ilvlColor or { 1, 1, 1 }
        h.ilvl:SetTextColor(c[1], c[2], c[3], 1)
        h.ilvlLabel:Show() h.ilvl:Show()
    else
        h.ilvlLabel:Hide() h.ilvl:Hide()
    end
    -- mythic+
    local mp = h.mp
    mp:ClearAllPoints()
    mp:SetPoint("TOPRIGHT", s, "TOPLEFT", g.dollW - 14, -28)
    h.mpLabel:ClearAllPoints()
    h.mpLabel:SetPoint("TOPRIGHT", mp, "TOPRIGHT", 0, 0)
    h.mpLabel:SetJustifyH("RIGHT")
    h.mpScore:ClearAllPoints()
    h.mpScore:SetPoint("TOPRIGHT", h.mpLabel, "BOTTOMRIGHT", 0, -1)
    h.mpScore:SetJustifyH("RIGHT")
    local score, r, gg, b = nil, 1, 1, 1
    if mythicUnit then score, r, gg, b = L.MythicPlus(mythicUnit) end
    if score then
        L.headerUnit[mp] = mythicUnit
        h.mpLabel:SetText(DUNGEON_SCORE or "Mythic+ Rating")
        h.mpLabel:SetTextColor(dr, dg, db, 1)
        h.mpScore:SetText(tostring(floor(score + 0.5)))
        h.mpScore:SetTextColor(r, gg, b, 1)
        mp:Show()
    else
        L.headerUnit[mp] = nil
        mp:Hide()
    end
    h:Show()
end

-------------------------------------------------------------------------------
-- Stats panel (character): own rows with own, secret-safe value readers
--
-- In combat (Midnight) the stat APIs can return secret numbers. Those may be
-- passed on to the game but not compared, added or concatenated in Lua.
-- So every value is shown with FontString:SetFormattedText (the game
-- formats secret numbers itself) and every bar gets the raw value through
-- StatusBar:SetValue (clamped by the bar). Lua-side formatting
-- (thousands separators, sums, max of several crit values) only runs when
-- all inputs are plain; otherwise a single-call fallback is used.
-------------------------------------------------------------------------------
local STAT_COLORS = {
    CRIT = { 0.98, 0.45, 0.09 }, HASTE = { 0.92, 0.72, 0.05 }, MASTERY = { 0.58, 0.40, 0.98 },
    VERS = { 0.10, 0.74, 0.84 }, LEECH = { 0.90, 0.28, 0.32 }, AVOID = { 0.40, 0.80, 0.40 },
    SPEED = { 0.80, 0.80, 0.86 },
}

local function IsNum(v) return type(v) == "number" end   -- type() is allowed on secret values
local function Secret(v) return issecretvalue(v) and true or false end

local function Get(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then return nil end
    return a, b, c, d
end

local function BreakUp(n)
    local s = Get(BreakUpLargeNumbers, floor(n + 0.5))
    return PlainString(s) or tostring(floor(n + 0.5))
end

local function PrimaryStat()
    local spec = C_SpecializationInfo and Call(C_SpecializationInfo.GetSpecialization)
    if not spec or type(C_SpecializationInfo.GetSpecializationInfo) ~= "function" then return nil end
    local ok, _, _, _, _, _, primary = pcall(C_SpecializationInfo.GetSpecializationInfo, spec, false, false, nil,
        Call(UnitSex, "player"))
    return ok and PlainNumber(primary) or nil
end
L.PrimaryStat = PrimaryStat

-- value readers: return pct (or value), rating (secondary stats), kind
-- kind: "int" (big number), "pct", "sec" (pct + rating), "dec" (2 decimals)
local READ = {}
READ.HEALTH = function() return Get(UnitHealthMax, "player"), nil, "int" end
READ.POWER = function()
    local pt = Get(UnitPowerType, "player")
    if not IsNum(pt) or Secret(pt) then return nil, nil, "int" end
    return Get(UnitPowerMax, "player", pt), nil, "int"
end
local function StatValue(index)
    local _, effective = Get(UnitStat, "player", index)
    return effective, nil, "int"
end
READ.STRENGTH = function() return StatValue(1) end
READ.AGILITY = function() return StatValue(2) end
READ.STAMINA = function() return StatValue(3) end
READ.INTELLECT = function() return StatValue(4) end
READ.ARMOR = function()
    local _, effective = Get(UnitArmor, "player")
    return effective, nil, "int"
end
READ.ATTACKPOWER = function()
    local base, pos, neg = Get(UnitAttackPower, "player")
    if IsNum(base) and not (Secret(base) or Secret(pos) or Secret(neg)) then
        return base + (PlainNumber(pos) or 0) + (PlainNumber(neg) or 0), nil, "int"
    end
    return base, nil, "int"   -- secret: base value only (sum not possible)
end
READ.SPELLPOWER = function() return Get(GetSpellBonusDamage, 2), nil, "int" end
READ.ATTACKSPEED = function() return (Get(UnitAttackSpeed, "player")), nil, "dec" end
READ.CRIT = function()
    local rating = Get(GetCombatRating, CR_CRIT_MELEE)
    local melee, ranged, spell = Get(GetCritChance), Get(GetRangedCritChance), Get(GetSpellCritChance, 2)
    if IsNum(melee) and IsNum(ranged) and IsNum(spell) and not (Secret(melee) or Secret(ranged) or Secret(spell)) then
        return max(melee, ranged, spell), rating, "sec"
    end
    if PrimaryStat() == 4 and IsNum(spell) then return spell, rating, "sec" end
    return melee, rating, "sec"
end
READ.HASTE = function() return Get(GetHaste), Get(GetCombatRating, CR_HASTE_MELEE), "sec" end
READ.MASTERY = function() return (Get(GetMasteryEffect)), Get(GetCombatRating, CR_MASTERY), "sec" end
READ.VERS = function()
    local bonus = Get(GetCombatRatingBonus, CR_VERSATILITY_DAMAGE_DONE)
    local extra = Get(GetVersatilityBonus, CR_VERSATILITY_DAMAGE_DONE)
    local rating = Get(GetCombatRating, CR_VERSATILITY_DAMAGE_DONE)
    if IsNum(bonus) and IsNum(extra) and not (Secret(bonus) or Secret(extra)) then
        return bonus + extra, rating, "sec"
    end
    return bonus, rating, "sec"
end
READ.LEECH = function() return Get(GetLifesteal), Get(GetCombatRating, CR_LIFESTEAL), "sec" end
READ.AVOID = function() return Get(GetAvoidance), Get(GetCombatRating, CR_AVOIDANCE), "sec" end
READ.SPEED = function() return Get(GetSpeed), Get(GetCombatRating, CR_SPEED), "sec" end
READ.DODGE = function() return Get(GetDodgeChance), nil, "pct" end
READ.PARRY = function() return Get(GetParryChance), nil, "pct" end
READ.BLOCK = function() return Get(GetBlockChance), nil, "pct" end

-- labels (Blizzard's localized strings) + the Blizzard stat key for tooltips
local META = {
    HEALTH = { label = function() return HEALTH end, info = "HEALTH" },
    POWER = { label = function()
        local _, token = Get(UnitPowerType, "player")
        token = PlainString(token)
        return (token and PlainString(_G[token])) or POWER_TYPE_POWER or "Power"
    end, info = "POWER" },
    STRENGTH = { label = function() return SPELL_STAT1_NAME end, info = "STRENGTH" },
    AGILITY = { label = function() return SPELL_STAT2_NAME end, info = "AGILITY" },
    STAMINA = { label = function() return SPELL_STAT3_NAME end, info = "STAMINA" },
    INTELLECT = { label = function() return SPELL_STAT4_NAME end, info = "INTELLECT" },
    ARMOR = { label = function() return STAT_ARMOR or ARMOR end, info = "ARMOR" },
    ATTACKPOWER = { label = function() return STAT_ATTACK_POWER end, info = "ATTACK_AP" },
    SPELLPOWER = { label = function() return STAT_SPELLPOWER end, info = "SPELLPOWER" },
    ATTACKSPEED = { label = function() return WEAPON_SPEED or STAT_ATTACK_SPEED_BASE_TOOLTIP end, info = "ATTACK_ATTACKSPEED" },
    CRIT = { label = function() return STAT_CRITICAL_STRIKE end, info = "CRITCHANCE" },
    HASTE = { label = function() return STAT_HASTE end, info = "HASTE" },
    MASTERY = { label = function() return STAT_MASTERY end, info = "MASTERY" },
    VERS = { label = function() return STAT_VERSATILITY end, info = "VERSATILITY" },
    LEECH = { label = function() return STAT_LIFESTEAL end, info = "LIFESTEAL" },
    AVOID = { label = function() return STAT_AVOIDANCE end, info = "AVOIDANCE" },
    SPEED = { label = function() return STAT_SPEED end, info = "SPEED" },
    DODGE = { label = function() return STAT_DODGE end, info = "DODGE" },
    PARRY = { label = function() return STAT_PARRY end, info = "PARRY" },
    BLOCK = { label = function() return STAT_BLOCK end, info = "BLOCK" },
}

local SECTIONS = {
    { title = nil, rows = { "HEALTH", "POWER" } },
    { title = "Attributes", rows = { "PRIMARY", "STAMINA", "ARMOR" } },
    { title = "Secondary", bars = true, rows = { "CRIT", "HASTE", "MASTERY", "VERS" } },
    { title = "Attack", rows = { "POWERSTAT", "ATTACKSPEED" } },
    { title = "Defense", hideZero = true, rows = { "DODGE", "PARRY", "BLOCK" } },
    { title = "General", bars = true, rows = { "LEECH", "AVOID", "SPEED" } },
}
-- constant key lists (no table churn per stats update)
local ALL_PRIMARY = { "STRENGTH", "AGILITY", "INTELLECT" }
local PRIMARY_LIST = { [1] = { "STRENGTH" }, [2] = { "AGILITY" }, [4] = { "INTELLECT" } }
local SPELLPOWER_LIST, ATTACKPOWER_LIST = { "SPELLPOWER" }, { "ATTACKPOWER" }
local SINGLE = setmetatable({}, { __index = function(t, k) local v = { k } t[k] = v return v end })
local shown = {}                  -- rows of the current section (reused)

-- "hide zero" rows decide their visibility only from plain values (kept in combat)
local zeroVisible = {}

-- writes the value text; fmt = "percent" | "rating" | "both" | "blizzard"
local function WriteValue(fs, kind, v, rating, fmt)
    if not IsNum(v) then fs:SetText("-") return end
    local secret = Secret(v) or Secret(rating)
    if kind == "int" then
        if secret then fs:SetFormattedText("%d", v) else fs:SetText(BreakUp(v)) end
    elseif kind == "dec" then
        fs:SetFormattedText("%.2f", v)
    elseif kind == "pct" then
        fs:SetFormattedText("%.2f%%", v)
    else -- "sec"
        local hasRating = IsNum(rating)
        if fmt == "rating" and hasRating then
            if secret then fs:SetFormattedText("%d", rating) else fs:SetText(BreakUp(rating)) end
        elseif fmt == "both" and hasRating then
            if secret then
                fs:SetFormattedText("%d (%.1f%%)", rating, v)
            else
                fs:SetFormattedText("%s (%.1f%%)", BreakUp(rating), v)
            end
        elseif fmt == "blizzard" then
            fs:SetFormattedText("%.0f%%", v)
        else
            fs:SetFormattedText("%.2f%%", v)
        end
    end
end

-- tooltip: Blizzard's own stat function on a hidden proxy frame, copied to the row
local proxy
local function Proxy()
    if proxy then return proxy end
    proxy = CreateFrame("Frame")
    US.own[proxy] = true
    proxy:Hide()
    proxy.Label = proxy:CreateFontString(nil, "OVERLAY")
    proxy.Value = proxy:CreateFontString(nil, "OVERLAY")
    SetFont(proxy.Label, 10, "")
    SetFont(proxy.Value, 10, "")
    return proxy
end

local function RowEnter(row)
    local cfg = L.statsCfg
    if not cfg or cfg.showTooltips == false or not row.statKey then return end
    local meta = META[row.statKey]
    local info = meta and type(PAPERDOLL_STATINFO) == "table" and PAPERDOLL_STATINFO[meta.info]
    if not (info and type(info.updateFunc) == "function") then return end
    local px = Proxy()
    px.onEnterFunc, px.UpdateTooltip, px.tooltip, px.tooltip2, px.tooltip3 = nil, nil, nil, nil, nil
    if not pcall(info.updateFunc, px, "player") then return end    -- secret in combat: no tooltip
    row.tooltip, row.tooltip2, row.tooltip3 = px.tooltip, px.tooltip2, px.tooltip3
    row.onEnterFunc, row.UpdateTooltip = px.onEnterFunc, nil
    if type(row.onEnterFunc) == "function" then
        pcall(row.onEnterFunc, row)
    elseif row.tooltip and type(PaperDollStatTooltip) == "function" then
        pcall(PaperDollStatTooltip, row)
    end
end
local function RowLeave() GameTooltip:Hide() end

local function Wheel(scroll, delta)
    local child = scroll:GetScrollChild()
    if not child then return end
    local maxV = max(0, (child:GetHeight() or 0) - (scroll:GetHeight() or 0))
    local v = U.Clamp((scroll:GetVerticalScroll() or 0) - delta * 30, 0, maxV)
    scroll:SetVerticalScroll(v)
end

function L.CreateStats(parent)
    local p = CreateFrame("Frame", nil, parent)
    US.own[p] = true
    p:EnableMouse(true)
    local scroll = CreateFrame("ScrollFrame", nil, p)
    US.own[scroll] = true
    scroll:SetPoint("TOPLEFT", p, "TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -6, 6)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", Wheel)
    scroll:SetScript("OnSizeChanged", function()
        if L.statsCfg and p:IsShown() then L.UpdateStats(p, L.statsCfg) end
    end)
    local child = CreateFrame("Frame", nil, scroll)
    US.own[child] = true
    child:SetSize(10, 10)
    scroll:SetScrollChild(child)
    p.scroll, p.child, p.rows, p.headers = scroll, child, {}, {}
    return p
end

local function NewRow(p, size)
    local r = CreateFrame("Frame", nil, p.child)
    US.own[r] = true
    r.Label = r:CreateFontString(nil, "OVERLAY")
    r.Value = r:CreateFontString(nil, "OVERLAY")
    SetFont(r.Label, size, "")
    SetFont(r.Value, size, "")
    r.Label:SetJustifyH("LEFT")
    r.Value:SetJustifyH("RIGHT")
    r.Label:SetWordWrap(false)
    r.Value:SetWordWrap(false)
    local bar = CreateFrame("StatusBar", nil, r)
    US.own[bar] = true
    bar:SetMinMaxValues(0, 100)
    bar:SetStatusBarTexture(GUI.Media.tex.white)
    local bg = NewTex(bar, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetVertexColor(0, 0, 0, 0.45)
    r.bar = bar
    r:EnableMouse(true)
    r:SetScript("OnEnter", RowEnter)
    r:SetScript("OnLeave", RowLeave)
    return r
end

local function NewHeader(p)
    local h = CreateFrame("Frame", nil, p.child)
    US.own[h] = true
    h.text = h:CreateFontString(nil, "OVERLAY")
    h.line = NewTex(h, "ARTWORK")
    return h
end

-- cfg: size, headerSize, labelColor {r,g,b}, headerColor {r,g,b}, bars (bool),
--      showTooltips, barTexture, barAlpha, format ("both" | "percent" | "rating" | "blizzard")
function L.UpdateStats(p, cfg)
    if not p then return end
    L.statsCfg = cfg
    local width = p.scroll:GetWidth() or 0
    if width < 60 then width = L.STATS_W - 24 end
    p.child:SetWidth(width)
    local size = cfg.size or 11
    local hsize = cfg.headerSize or 12
    local rowH = size + 5
    local barH = 3
    local primary = PrimaryStat()
    local nRow, nHead, y = 0, 0, 0
    for _, sec in ipairs(SECTIONS) do
        wipe(shown)
        for _, key in ipairs(sec.rows) do
            local keys = SINGLE[key]
            if key == "PRIMARY" then
                keys = (primary and PRIMARY_LIST[primary]) or ALL_PRIMARY
            elseif key == "POWERSTAT" then
                keys = primary == 4 and SPELLPOWER_LIST or ATTACKPOWER_LIST
            end
            for _, k in ipairs(keys) do
                local read = READ[k]
                local v, rating, kind = nil, nil, "int"
                if read then v, rating, kind = read() end
                local visible = IsNum(v)
                if visible and sec.hideZero then
                    if Secret(v) then
                        visible = zeroVisible[k] ~= false
                    else
                        visible = v > 0
                        zeroVisible[k] = visible
                    end
                end
                if visible then
                    nRow = nRow + 1
                    local r = p.rows[nRow]
                    if not r then
                        r = NewRow(p, size)
                        p.rows[nRow] = r
                    end
                    SetFont(r.Label, size, "")
                    SetFont(r.Value, size, "")
                    r.statKey = k
                    r.withBar = (sec.bars and cfg.bars) and true or false
                    local label = META[k] and META[k].label()
                    r.Label:SetText(PlainString(label) or k)
                    WriteValue(r.Value, kind, v, rating, cfg.format)
                    r.barValue = v
                    r:Show()
                    shown[#shown + 1] = r
                end
            end
        end
        if #shown > 0 then
            if sec.title then
                nHead = nHead + 1
                local h = p.headers[nHead]
                if not h then
                    h = NewHeader(p)
                    p.headers[nHead] = h
                end
                if y < 0 then y = y - 6 end
                SetFont(h.text, hsize, "OUTLINE")
                h.text:SetText(sec.title)
                h.text:SetTextColor(cfg.headerColor[1], cfg.headerColor[2], cfg.headerColor[3], 1)
                h:ClearAllPoints()
                h:SetPoint("TOPLEFT", p.child, "TOPLEFT", 0, y)
                h:SetSize(width, hsize + 6)
                h.text:ClearAllPoints()
                h.text:SetPoint("BOTTOMLEFT", h, "BOTTOMLEFT", 2, 3)
                h.line:ClearAllPoints()
                h.line:SetPoint("BOTTOMLEFT", h, "BOTTOMLEFT", 0, 0)
                h.line:SetPoint("BOTTOMRIGHT", h, "BOTTOMRIGHT", 0, 0)
                h.line:SetHeight(max(GUI:Pixel(h), 0.5))
                h.line:SetVertexColor(cfg.headerColor[1], cfg.headerColor[2], cfg.headerColor[3], 0.35)
                h:Show()
                y = y - (hsize + 9)
            end
            for _, r in ipairs(shown) do
                local hgt = rowH + (r.withBar and (barH + 2) or 0)
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", p.child, "TOPLEFT", 0, y)
                r:SetSize(width, hgt)
                r.Label:ClearAllPoints()
                r.Label:SetPoint("TOPLEFT", r, "TOPLEFT", 2, -2)
                r.Label:SetPoint("RIGHT", r.Value, "LEFT", -4, 0)
                r.Value:ClearAllPoints()
                r.Value:SetPoint("TOPRIGHT", r, "TOPRIGHT", -2, -2)
                local lc = cfg.labelColor
                r.Label:SetTextColor(lc[1], lc[2], lc[3], 1)
                r.Value:SetTextColor(1, 1, 1, 1)
                local bar = r.bar
                if r.withBar then
                    bar:ClearAllPoints()
                    bar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 2, 1)
                    bar:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -2, 1)
                    bar:SetHeight(barH)
                    if cfg.barTexture then pcall(bar.SetStatusBarTexture, bar, cfg.barTexture) end
                    local c = STAT_COLORS[r.statKey] or { 0.8, 0.8, 0.8 }
                    bar:SetStatusBarColor(c[1], c[2], c[3], cfg.barAlpha or 1)
                    bar:SetMinMaxValues(0, 100)
                    -- secret values are accepted by the bar (it clamps to 0..100 itself)
                    if not pcall(bar.SetValue, bar, r.barValue) then bar:SetValue(0) end
                    bar:Show()
                else
                    bar:Hide()
                end
                y = y - hgt
            end
        end
    end
    for i = nRow + 1, #p.rows do p.rows[i]:Hide() end
    for i = nHead + 1, #p.headers do p.headers[i]:Hide() end
    p.child:SetHeight(max(1, -y))
    Wheel(p.scroll, 0)
end

-------------------------------------------------------------------------------
-- Live updates while the window is shown (throttled; no OnUpdate)
-------------------------------------------------------------------------------
local STAT_EVENTS = {
    "COMBAT_RATING_UPDATE", "MASTERY_UPDATE", "SPEED_UPDATE", "LIFESTEAL_UPDATE", "AVOIDANCE_UPDATE",
    "SPELL_POWER_CHANGED", "PLAYER_DAMAGE_DONE_MODS", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_SPECIALIZATION_CHANGED",
}
local STAT_UNIT_EVENTS = {     -- player only (own unit-filtered frame)
    "UNIT_STATS", "UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER", "UNIT_SPELL_HASTE", "UNIT_ATTACK_SPEED",
    "UNIT_MAXHEALTH", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER", "UNIT_RESISTANCES",
}
local liveOwner = {}
local livePending, liveFn = false, nil
local LIVE_DELAY = 0.15
local refreshSeq, queuedSeq = 0, 0

-- the window's own stats update (PaperDollFrame_UpdateStats hook) refreshed
-- the panel: a queued live refresh is not needed any more
function L.MarkRefreshed()
    refreshSeq = refreshSeq + 1
end

local function LiveFlush()
    livePending = false
    if refreshSeq ~= queuedSeq then return end
    if liveFn then pcall(liveFn) end
end

local function OnStatEvent()
    if livePending or not liveFn then return end
    livePending = true
    queuedSeq = refreshSeq
    C_Timer.After(LIVE_DELAY, LiveFlush)
end

-- fn = refresh callback; registered only while the window is shown
function L.StartLive(fn)
    liveFn = fn
    for _, ev in ipairs(STAT_EVENTS) do pcall(GUI.RegisterEvent, GUI, ev, liveOwner, OnStatEvent) end
    for _, ev in ipairs(STAT_UNIT_EVENTS) do pcall(GUI.RegisterUnitEvent, GUI, ev, liveOwner, OnStatEvent, "player") end
end

function L.StopLive()
    liveFn = nil
    for _, ev in ipairs(STAT_EVENTS) do pcall(GUI.UnregisterEvent, GUI, ev, liveOwner) end
    for _, ev in ipairs(STAT_UNIT_EVENTS) do pcall(GUI.UnregisterUnitEvent, GUI, ev, liveOwner) end
end
