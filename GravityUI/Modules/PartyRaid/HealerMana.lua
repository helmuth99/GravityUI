-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: player group label
--
--   Player Group  your raid subgroup ("3" or "Group 3"), hidden outside
--                 raids; the (possibly secret) subgroup is only formatted.
-- Plain (non-secure) frame, so it may be rebuilt at any time, also in combat;
-- own mover (PR_playergroup) and a preview with fake data.
-- The healer mana list that lived here moved to Group Trackers (one
-- implementation, Modules/GroupTrackers/HealerMana.lua); existing settings
-- are taken over there once per profile (GroupTrackers:AdoptPartyRaid).
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
local U = GUI.Utils
local X = PR.Extra

local issecretvalue = PR.issecretvalue
local Plain = PR.Plain

local PG_MOVER, PG_LABEL = "PR_playergroup", "Player Group"

-------------------------------------------------------------------------------
-- Defaults
-------------------------------------------------------------------------------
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

-- class color of a unit; a secret class still colors through the engine
local function ClassRGB(unit, class)
    if issecretvalue(class) then
        local c = C_ClassColor and C_ClassColor.GetClassColor(class)
        if c then return c:GetRGB() end
        return nil
    end
    if not class then return nil end
    return U.ClassColor(class)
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
        local f = CreateFrame("Frame", "GravityUI_PlayerGroup", UIParent)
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
    PR:ApplyFont(f.text, { font = c.font, outline = c.outline }, size, "raid")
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
    if not issecretvalue(sub) and sub == nil then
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
        PR:Step(PR.UpdatePlayerGroup, PR)
    end)
end

local function Queue() PR:RefreshTextDisplays() end

local function Init()
    if events.ready then return end
    events.ready = true
    for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD" }) do
        GUI:RegisterEvent(ev, events, Queue)
    end
    GUI:On("SETTINGS_CHANGED", events, Queue)
    GUI:On("THEME_CHANGED", events, Queue)
    X.OnPreviewHide(Queue)
end

PR:AddHook("groupLayout", function()
    Init()
    PR:UpdatePlayerGroup()
end)
PR:AddHook("previewLayout", function()
    if events.ready then Queue() end
end)
