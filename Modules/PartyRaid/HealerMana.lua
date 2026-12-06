-------------------------------------------------------------------------------
-- GravityUI v2 - Party & Raid: healer mana display + player group label
--
-- Two small text displays, both plain (non-secure) frames, so they may be
-- rebuilt at any time, also in combat:
--   Healer Mana   one row per healer of the group (your role from your
--                 specialization, everybody else from the assigned role;
--                 secret roles count as unknown) with the mana percentage.
--                 UnitPowerPercent(unit, mana, true, ScaleTo100) goes straight
--                 into SetFormattedText, which is safe with secret values.
--                 Every row listens to the power events of its own unit.
--   Player Group  your raid subgroup ("3" or "Group 3"), hidden outside
--                 raids; the (possibly secret) subgroup is only formatted.
-- Each display has its own mover (PR_healermana / PR_playergroup) and a
-- preview with fake data.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
local U = GUI.Utils
local X = PR.Extra

local issecretvalue = PR.issecretvalue
local Plain = PR.Plain

local HM_MOVER, HM_LABEL = "PR_healermana", "Healer Mana"
local PG_MOVER, PG_LABEL = "PR_playergroup", "Player Group"

-------------------------------------------------------------------------------
-- Defaults
-------------------------------------------------------------------------------
PR.DEFAULTS.healerMana = {
    mode       = "none",          -- none | party | raid | both
    textSize   = 12,
    font       = "",              -- "" = Party & Raid font
    outline    = "global",
    spacing    = 2,
    showNames  = "raid",          -- never | raid | always
    classNames = true,            -- class colored names
    nameWidth  = 80,
    align      = "LEFT",          -- LEFT | CENTER | RIGHT
    growth     = "DOWN",          -- DOWN | UP
    colorMode  = "custom",        -- custom | power (mana color)
    color      = { 1, 1, 1 },
}

PR.DEFAULTS.playerGroup = {
    enabled   = false,
    format    = "number",         -- number | full ("Group 3")
    textSize  = 12,
    font      = "",
    outline   = "global",
    colorMode = "accent",         -- accent | class | custom
    color     = { 1, 1, 1 },
    padding   = 4,
    background = { enabled = true, color = { 0, 0, 0, 0.6 } },
    border     = { size = 1, colorMode = "custom", color = { 0, 0, 0 } },   -- accent | class | custom
}

local MANA = (Enum.PowerType and Enum.PowerType.Mana) or 0
local MANA_COLOR = { 0.0, 0.55, 1.0 }

local function ScaleTo100() return CurveConstants and CurveConstants.ScaleTo100 end

-- class color of a unit; a secret class still colors through the engine
local function ClassRGB(unit, class)
    if not class then return nil end
    if issecretvalue(class) then
        local c = C_ClassColor and C_ClassColor.GetClassColor(class)
        if c then return c:GetRGB() end
        return nil
    end
    return U.ClassColor(class)
end

local function Role(unit)
    if Plain(UnitIsUnit(unit, "player")) then
        local r = X.PlayerRole()
        if r then return r end
    end
    return Plain(UnitGroupRolesAssigned(unit))
end

-------------------------------------------------------------------------------
-- Healer mana
-------------------------------------------------------------------------------
local HM = { rows = {} }
PR.healerMana = HM

local function HMActive(c)
    if c.mode == "none" then return false end
    if IsInRaid() then return c.mode == "raid" or c.mode == "both" end
    if IsInGroup() then return c.mode == "party" or c.mode == "both" end
    return false
end

local function Healers()
    local out = {}
    local units = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
    elseif IsInGroup() then
        units = { "player", "party1", "party2", "party3", "party4" }
    end
    for _, u in ipairs(units) do
        if UnitExists(u) and Role(u) == "HEALER" then out[#out + 1] = u end
    end
    return out
end

local function UpdateValue(r)
    if r.fakeMana then
        r.value:SetFormattedText("%d%%", r.fakeMana)
    elseif r.unit and UnitPowerPercent and ScaleTo100() then
        r.value:SetFormattedText("%d%%", UnitPowerPercent(r.unit, MANA, true, ScaleTo100()))
    else
        r.value:SetText("")
    end
end

local function OnRowEvent(r) UpdateValue(r) end

local function Row(i)
    local r = HM.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, HM.frame)
    r.name = r:CreateFontString(nil, "OVERLAY")
    r.name:SetWordWrap(false)
    r.value = r:CreateFontString(nil, "OVERLAY")
    r.value:SetWordWrap(false)
    r:SetScript("OnEvent", OnRowEvent)
    HM.rows[i] = r
    return r
end

-- unit (or fake entry) of one row
local function Bind(r, unit, fake)
    r:UnregisterAllEvents()
    r.unit, r.fakeMana = unit, nil
    local name, class
    if fake then
        name, class, r.fakeMana = fake[1], fake[2], fake[3]
    elseif unit then
        name = UnitName(unit)
        if name and not issecretvalue(name) then name = Ambiguate(name, "short") end
        local _, cl = UnitClass(unit)
        class = cl
        r:RegisterUnitEvent("UNIT_POWER_UPDATE", unit)
        r:RegisterUnitEvent("UNIT_MAXPOWER", unit)
        r:RegisterUnitEvent("UNIT_DISPLAYPOWER", unit)
    end
    r.name:SetText(name or "")
    r.class = class
    UpdateValue(r)
end

local function StyleRow(r, c, showNames, rw, rh, nw, gap, vw)
    local cfg = { font = c.font, outline = c.outline }
    PR:ApplyFont(r.name, cfg, c.textSize)
    PR:ApplyFont(r.value, cfg, c.textSize)
    r:SetSize(rw, rh)
    r.name:ClearAllPoints()
    r.value:ClearAllPoints()
    r.name:SetShown(showNames)
    r.name:SetWidth(math.max(nw, 1))
    r.value:SetWidth(vw)
    if c.align == "RIGHT" then
        r.value:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        r.value:SetJustifyH("RIGHT")
        r.name:SetPoint("RIGHT", r.value, "LEFT", -gap, 0)
        r.name:SetJustifyH("RIGHT")
    else
        r.name:SetPoint("LEFT", r, "LEFT", 0, 0)
        r.name:SetJustifyH(c.align == "CENTER" and "RIGHT" or "LEFT")
        r.value:SetPoint("LEFT", r, "LEFT", nw + gap, 0)
        r.value:SetJustifyH("LEFT")
    end
    local vc = (c.colorMode == "power") and MANA_COLOR or (c.color or { 1, 1, 1 })
    r.value:SetTextColor(vc[1], vc[2], vc[3])
    local cr, cg, cb
    if c.classNames then cr, cg, cb = ClassRGB(r.unit, r.class) end
    if cr then r.name:SetTextColor(cr, cg, cb) else r.name:SetTextColor(vc[1], vc[2], vc[3]) end
end

local FAKE_HEALERS = { { "Brisa", "PRIEST", 87 }, { "Corvan", "SHAMAN", 54 }, { "Delia", "DRUID", 23 } }

function PR:UpdateHealerMana()
    local c = self:L("healerMana")
    if not HM.frame then
        if c.mode == "none" then return end
        local size = U.Clamp(tonumber(c.textSize) or 12, 6, 40)
        HM.holder = GUI:CreateMover(HM_MOVER, HM_LABEL, 120, 5 * (size + 2), { "CENTER", "CENTER", 320, 0 })
        if PR.ExtraEditTabs then GUI:SetMoverSettings(HM_MOVER, PR:ExtraEditTabs("healerMana")) end
        HM.frame = CreateFrame("Frame", "GravityUIv2_HealerMana", UIParent)
        HM.frame:SetFrameStrata("LOW")
    end
    local f = HM.frame
    local preview = X.PreviewWanted() and c.mode ~= "none"
    local list = {}
    if preview then
        for i, e in ipairs(FAKE_HEALERS) do list[i] = { fake = e } end
    elseif HMActive(c) then
        for i, u in ipairs(Healers()) do list[i] = { unit = u } end
    end
    local size = U.Clamp(tonumber(c.textSize) or 12, 6, 40)
    local s = tonumber(c.spacing) or 2
    local names = c.showNames == "always" or (c.showNames == "raid" and (IsInRaid() or preview))
    local nw = names and U.Clamp(tonumber(c.nameWidth) or 80, 10, 300) or 0
    local gap = names and 4 or 0
    local vw = math.floor(size * 2.6 + 0.5)
    local rw, rh = nw + gap + vw, size + 2
    local up = c.growth == "UP"
    for i, e in ipairs(list) do
        local r = Row(i)
        Bind(r, e.unit, e.fake)
        StyleRow(r, c, names, rw, rh, nw, gap, vw)
        r:ClearAllPoints()
        if up then
            r:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, (i - 1) * (rh + s))
        else
            r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(i - 1) * (rh + s))
        end
        r:Show()
    end
    for i = #list + 1, #HM.rows do
        local r = HM.rows[i]
        r:UnregisterAllEvents()
        r.unit, r.fakeMana = nil, nil
        r:Hide()
    end
    local n = math.max(#list, 1)
    f:SetSize(rw, n * rh + (n - 1) * s)
    f:ClearAllPoints()
    f:SetPoint(up and "BOTTOMLEFT" or "TOPLEFT", HM.holder, up and "BOTTOMLEFT" or "TOPLEFT")
    f:SetShown(#list > 0)
    GUI:SetMoverSize(HM_MOVER, rw, 5 * rh + 4 * s)
    GUI:SetMoverEnabled(HM_MOVER, c.mode ~= "none")
end

-------------------------------------------------------------------------------
-- Player group label
-------------------------------------------------------------------------------
local PG = {}
PR.playerGroup = PG

local function AccentRGB()
    local T = GUI.Theme
    if T and T.Accent then return T:Accent() end
    return 0.19, 0.82, 1
end

local function ModeRGB(mode, custom)
    if mode == "accent" then return AccentRGB() end
    if mode == "class" then
        local _, class = UnitClass("player")
        local r, g, b = ClassRGB("player", class)
        if r then return r, g, b end
    end
    local c = custom or { 1, 1, 1 }
    return c[1], c[2], c[3], c[4]
end

function PR:UpdatePlayerGroup()
    local c = self:L("playerGroup")
    if not PG.frame then
        if not c.enabled then return end
        PG.holder = GUI:CreateMover(PG_MOVER, PG_LABEL, 30, 22, { "CENTER", "CENTER", 0, 200 })
        if PR.ExtraEditTabs then GUI:SetMoverSettings(PG_MOVER, PR:ExtraEditTabs("playerGroup")) end
        local f = CreateFrame("Frame", "GravityUIv2_PlayerGroup", UIParent)
        f:SetFrameStrata("LOW")
        f:SetAllPoints(PG.holder)
        GUI:CreateBackdrop(f)
        f.text = f:CreateFontString(nil, "OVERLAY")
        f.text:SetPoint("CENTER")
        f.text:SetWordWrap(false)
        PG.frame = f
    end
    local f = PG.frame
    local fmt = (c.format == "full") and (GROUP_NUMBER or "Group %d") or "%d"
    local size = U.Clamp(tonumber(c.textSize) or 12, 6, 40)
    PR:ApplyFont(f.text, { font = c.font, outline = c.outline }, size)
    -- size from the widest plain sample ("8"), then the real value
    f.text:SetFormattedText(fmt, 8)
    local tw = Plain(f.text:GetStringWidth()) or size
    local pad = tonumber(c.padding) or 4
    GUI:SetMoverSize(PG_MOVER, math.ceil(tw + pad * 2), math.ceil(size + pad * 2))
    local sub
    local preview = X.PreviewWanted() and c.enabled
    if preview then
        sub = 1
    elseif c.enabled and IsInRaid() then
        local idx = Plain(UnitInRaid("player"))
        if idx then
            local _, _, s = GetRaidRosterInfo(idx)
            sub = s
        end
    end
    if sub == nil then
        f:Hide()
    else
        f.text:SetFormattedText(fmt, sub)
        f:Show()
    end
    f.text:SetTextColor(ModeRGB(c.colorMode, c.color))
    local bg = c.background or {}
    local bc = bg.color or { 0, 0, 0, 0.6 }
    if bg.enabled then GUI:SetBackdropColor(f, bc[1], bc[2], bc[3], bc[4] or 0.6) else GUI:SetBackdropColor(f, 0, 0, 0, 0) end
    local b = c.border or {}
    GUI:SetBorderSize(f, math.max(tonumber(b.size) or 0, 0))
    local r, g, bl = ModeRGB(b.colorMode, b.color)
    GUI:SetBorderColor(f, r, g, bl, 1)
    GUI:SetMoverEnabled(PG_MOVER, c.enabled and true or false)
end

-------------------------------------------------------------------------------
-- Triggers (registered on the first layout pass of the enabled module)
-------------------------------------------------------------------------------
local events = {}
local pending = false

function PR:RefreshTextDisplays()
    if pending then return end
    pending = true
    C_Timer.After(0, function()
        pending = false
        PR:Step(PR.UpdateHealerMana, PR)
        PR:Step(PR.UpdatePlayerGroup, PR)
    end)
end

local function Queue() PR:RefreshTextDisplays() end

local function Init()
    if events.ready then return end
    events.ready = true
    for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "PLAYER_SPECIALIZATION_CHANGED",
                          "PLAYER_ENTERING_WORLD", "UNIT_NAME_UPDATE" }) do
        GUI:RegisterEvent(ev, events, Queue)
    end
    GUI:On("SETTINGS_CHANGED", events, Queue)
    GUI:On("THEME_CHANGED", events, Queue)
    X.OnPreviewHide(Queue)
end

PR:AddHook("groupLayout", function()
    Init()
    PR:UpdateHealerMana()
    PR:UpdatePlayerGroup()
end)
PR:AddHook("previewLayout", function()
    if events.ready then Queue() end
end)
