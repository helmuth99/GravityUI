-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: wide character / inspect layout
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
L.MODEL_W = 180      -- model lane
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
    local tw = U.Clamp(tonumber(textWidth) or 140, 100, 220)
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
-- Stats panel (character): own rows, Blizzard's stat functions fill them
-------------------------------------------------------------------------------
local STAT_COLORS = {
    CRITCHANCE = { 0.98, 0.45, 0.09 }, HASTE = { 0.92, 0.72, 0.05 }, MASTERY = { 0.58, 0.40, 0.98 },
    VERSATILITY = { 0.10, 0.74, 0.84 }, LIFESTEAL = { 0.90, 0.28, 0.32 }, AVOIDANCE = { 0.40, 0.80, 0.40 },
    SPEED = { 0.80, 0.80, 0.86 },
}

-- sections: rows are PAPERDOLL_STATINFO keys ("PRIMARY" / "POWERSTAT" resolved per spec)
local SECTIONS = {
    { title = nil, rows = { "HEALTH", "POWER" } },
    { title = "Attributes", rows = { "PRIMARY", "STAMINA", "ARMOR" } },
    { title = "Secondary", bars = true, rows = { "CRITCHANCE", "HASTE", "MASTERY", "VERSATILITY" } },
    { title = "Attack", rows = { "POWERSTAT", "ATTACK_ATTACKSPEED" } },
    { title = "Defense", hideZero = true, rows = { "DODGE", "PARRY", "BLOCK", "STAGGER" } },
    { title = "General", bars = true, rows = { "LIFESTEAL", "AVOIDANCE", "SPEED" } },
}
local PRIMARY_KEYS = { [1] = "STRENGTH", [2] = "AGILITY", [4] = "INTELLECT" }

local function PrimaryStat()
    local spec = C_SpecializationInfo and Call(C_SpecializationInfo.GetSpecialization)
    if not spec or type(C_SpecializationInfo.GetSpecializationInfo) ~= "function" then return nil end
    local ok, _, _, _, _, _, primary = pcall(C_SpecializationInfo.GetSpecializationInfo, spec, false, false, nil,
        Call(UnitSex, "player"))
    return ok and PlainNumber(primary) or nil
end

local function RowEnter(row)
    local cfg = L.statsCfg
    if not cfg or cfg.showTooltips == false then return end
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
--      showTooltips, barTexture, barAlpha
function L.UpdateStats(p, cfg)
    if not (p and type(PAPERDOLL_STATINFO) == "table") then return end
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
        local shownInSection = {}
        for _, key in ipairs(sec.rows) do
            local keys = { key }
            if key == "PRIMARY" then
                keys = primary and { PRIMARY_KEYS[primary] } or { "STRENGTH", "AGILITY", "INTELLECT" }
            elseif key == "POWERSTAT" then
                keys = { primary == 4 and "SPELLPOWER" or "ATTACK_AP" }
            end
            for _, k in ipairs(keys) do
                local info = PAPERDOLL_STATINFO[k]
                if info and type(info.updateFunc) == "function" then
                    nRow = nRow + 1
                    local r = p.rows[nRow]
                    if not r then
                        r = NewRow(p, size)
                        p.rows[nRow] = r
                    end
                    SetFont(r.Label, size, "")
                    SetFont(r.Value, size, "")
                    r.onEnterFunc, r.UpdateTooltip, r.tooltip, r.tooltip2, r.tooltip3 = nil, nil, nil, nil, nil
                    r:Show()
                    local ok, num = pcall(info.updateFunc, r, "player")
                    num = ok and PlainNumber(num) or nil
                    local visible = ok and r:IsShown()
                    if visible and sec.hideZero and (not num or num <= 0) then visible = false end
                    if visible then
                        r.statKey, r.statNum, r.withBar = k, num, (sec.bars and cfg.bars) and true or false
                        shownInSection[#shownInSection + 1] = r
                    else
                        r:Hide()
                    end
                end
            end
        end
        if #shownInSection > 0 then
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
            for _, r in ipairs(shownInSection) do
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
                local bar = r.bar
                if r.withBar then
                    bar:ClearAllPoints()
                    bar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 2, 1)
                    bar:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -2, 1)
                    bar:SetHeight(barH)
                    if cfg.barTexture then pcall(bar.SetStatusBarTexture, bar, cfg.barTexture) end
                    local c = STAT_COLORS[r.statKey] or { 0.8, 0.8, 0.8 }
                    bar:SetStatusBarColor(c[1], c[2], c[3], cfg.barAlpha or 1)
                    bar:SetValue(min(100, max(0, r.statNum or 0)))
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
