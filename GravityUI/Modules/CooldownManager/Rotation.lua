-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: Rotation Assist
--   standalone display icon for Blizzard's assisted combat suggestion
--   (C_AssistedCombat, display only - no secure button) with GCD swipe and
--   keybind text, plus an optional highlight on our cooldown icons.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local issecretvalue = CDM.issecretvalue
local ID, SafeCall, Bool = CDM.ID, CDM.SafeCall, CDM.Bool
local U = GUI.Utils

local MOVER = "CDM_RotationIcon"
local R = {}

-- reference spell of the global cooldown (61304 on Retail)
local function GCDSpell()
    local C = GUI.Compat
    return (C and C.GetGCDSpell and C.GetGCDSpell()) or 61304
end

local function DB() return CDM.db.rotation end

local function NextSpell()
    local AC = C_AssistedCombat
    if not AC or not AC.GetNextCastSpell then return nil end
    local ok, s = pcall(AC.GetNextCastSpell, true)
    if not ok then return nil end
    return ID(s)
end

local function Available()
    local AC = C_AssistedCombat
    if not AC then return false end
    if AC.IsAvailable then
        local ok, v = pcall(AC.IsAvailable)
        if ok and not issecretvalue(v) and v == false then return false end
    end
    return true
end

local function SameSpell(a, b)
    if not a or not b then return false end
    if a == b then return true end
    local gb = C_Spell and C_Spell.GetBaseSpell
    if not gb then return false end
    local ba, bb = ID(SafeCall(gb, a)), ID(SafeCall(gb, b))
    return (ba and ba == b) or (bb and bb == a) or (ba ~= nil and ba == bb) or false
end

-------------------------------------------------------------------------------
-- Icon
-------------------------------------------------------------------------------
local function Build()
    local holder = GUI:CreateMover(MOVER, "Rotation Helper", DB().size, DB().size, { "CENTER", "CENTER", -260, -190 })
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetPoint("CENTER", holder, "CENTER")
    f:SetFrameStrata("MEDIUM")
    f:EnableMouse(false)
    f.Icon = f:CreateTexture(nil, "ARTWORK")
    f.Icon:SetAllPoints(f)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.bg:SetTexture(GUI.Media.tex.white)
    f.bg:SetVertexColor(0, 0, 0, 0.6)
    f.Cooldown = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    f.Cooldown:SetAllPoints(f)
    f.Cooldown:SetDrawEdge(false)
    f.Cooldown:SetDrawBling(false)
    f.Cooldown:SetHideCountdownNumbers(true)
    f.Cooldown:EnableMouse(false)
    f.border = CreateFrame("Frame", nil, f)
    f.border:SetAllPoints(f)
    f.border:SetFrameLevel(f.Cooldown:GetFrameLevel() + 2)
    GUI:CreateBackdrop(f.border)
    GUI:SetBackdropColor(f.border, 0, 0, 0, 0)
    f.key = f.border:CreateFontString(nil, "OVERLAY")
    f.key:SetFontObject(GameFontHighlightSmall)   -- a font must exist before any SetText
    f:Hide()
    R.frame = f
    if CDM.RotationEditTabs then GUI:SetMoverSettings(MOVER, CDM:RotationEditTabs()) end
end

local function Style()
    local f = R.frame
    if not f then return end
    local db = DB()
    f:SetSize(db.size, db.size)
    GUI:SetMoverSize(MOVER, db.size, db.size)
    local z = db.zoom or 0.08
    f.Icon:SetTexCoord(z, 1 - z, z, 1 - z)
    GUI:SetBorderSize(f.border, db.border.size or 1)
    GUI:SetBorderColor(f.border, CDM:ResolveColor(db.border.colorMode, db.border.color))
    f.Cooldown:SetSwipeTexture(GUI.Media:Statusbar("Gravity Flat"))
    f.Cooldown:SetSwipeColor(0, 0, 0, 0.7)
    local kb = db.keybind
    CDM:ApplyFont(f.key, kb)
    f.key:ClearAllPoints()
    f.key:SetPoint(kb.point or "TOPRIGHT", f, kb.point or "TOPRIGHT", kb.x or 0, kb.y or 0)
    f.key:SetShown(kb.show and true or false)
end

local function WantShown()
    local db = DB()
    if not db.enabled then return false end
    if GUI:IsUnlocked() then return true end
    if db.onlyInCombat and not CDM.inCombat then return false end
    if CDM.InVehicle and CDM.InVehicle() then return false end
    if C_PetBattles and SafeCall(C_PetBattles.IsInBattle) then return false end
    return Available()
end

function CDM:RefreshRotationKeybind()
    local f = R.frame
    if f and R.spell then f.key:SetText(self:KeyForSpell(R.spell) or "") end
end

-------------------------------------------------------------------------------
-- Highlight on our icons
-------------------------------------------------------------------------------
local lit = U.WeakTable()
local lastSpell, lastGen, lastOn

local function UpdateHighlight(spell)
    local h = DB().highlight
    local on = h.enabled and spell
    -- only when the suggestion or our icons changed
    if spell == lastSpell and lastGen == CDM.passGen and lastOn == (on and true or false) then return end
    lastSpell, lastGen, lastOn = spell, CDM.passGen, on and true or false
    for f, d in pairs(CDM.claimed or {}) do
        local want = false
        if on and d.ids then
            for _, id in ipairs(d.ids) do
                if SameSpell(id, spell) then want = true break end
            end
        end
        if want and not lit[f] then
            if not d.assist then
                d.assist = CreateFrame("Frame", nil, f)
                d.assist:SetAllPoints(f)
                d.assist:EnableMouse(false)
            end
            d.assist:SetFrameLevel(f:GetFrameLevel() + 5)
            lit[f] = true
            CDM:StartGlow(d.assist, h.style, { h.color[1], h.color[2], h.color[3], h.color[4] or 1 }, "gcdmassist")
        elseif not want and lit[f] then
            lit[f] = nil
            if d.assist then CDM:StopGlow(d.assist, "gcdmassist") end
        end
    end
    -- frames that left our bars
    for f in pairs(lit) do
        if not (CDM.claimed and CDM.claimed[f]) then
            lit[f] = nil
            local d = CDM:PeekFD(f)
            if d and d.assist then CDM:StopGlow(d.assist, "gcdmassist") end
        end
    end
end

-------------------------------------------------------------------------------
-- Update loop (10 Hz in combat, 2 Hz out of combat, while anything uses it;
-- event callbacks wake it early). The GCD swipe is armed from
-- SPELL_UPDATE_COOLDOWN (one pass per frame), not per tick.
-------------------------------------------------------------------------------
local elapsedT = 0
local PLACEHOLDER = -1          -- "edit mode placeholder icon" marker
local shown                     -- spell id (plain, from ID) / PLACEHOLDER the icon + key show

local function ArmSwipe()
    local f = R.frame
    if not f then return end
    local db = DB()
    if db.showGCD and C_Spell and C_Spell.GetSpellCooldown then
        local gcd = GCDSpell()
        local ok, info = pcall(C_Spell.GetSpellCooldown, gcd)
        local active = ok and info and not issecretvalue(info) and Bool(info.isActive, false)
        local dur = active and C_Spell.GetSpellCooldownDuration and SafeCall(C_Spell.GetSpellCooldownDuration, gcd)
        if dur then f.Cooldown:SetCooldownFromDurationObject(dur) else f.Cooldown:Clear() end
    else
        f.Cooldown:Clear()
    end
end

-- force: re-apply icon / key / swipe even when the suggestion is unchanged
local function Update(force)
    local f = R.frame
    local spell = NextSpell()   -- plain id or nil (ID drops secrets)
    R.spell = spell
    if f then
        if WantShown() then
            if GUI:IsUnlocked() and not spell then
                if force or shown ~= PLACEHOLDER then
                    shown = PLACEHOLDER
                    f.Icon:SetTexture(134400)
                    f.key:SetText("")
                end
            elseif spell then
                if force or shown ~= spell then
                    shown = spell
                    f.Icon:SetTexture(CDM:SpellIcon(spell) or 134400)
                    f.key:SetText(CDM:KeyForSpell(spell) or "")
                end
            end
            if force then ArmSwipe() end
            f:SetShown(spell ~= nil or GUI:IsUnlocked())
        else
            f:Hide()
        end
    end
    UpdateHighlight(spell)
end

local ticker = CreateFrame("Frame")
ticker:Hide()
ticker:SetScript("OnUpdate", function(_, e)
    elapsedT = elapsedT + e
    if elapsedT < (CDM.inCombat and 0.1 or 0.5) then return end
    elapsedT = 0
    Update(false)
end)

-- GCD swipe + (out of combat) suggestion after a cast: one pass per frame
local CDEv = {}
local cdPending, cdOn = false, false
local function CooldownFlush()
    cdPending = false
    if not (cdOn and ticker:IsShown()) then return end
    if DB().enabled then ArmSwipe() end
    if not CDM.inCombat then Update(false) end
end
local function OnCooldownEvent()
    if cdPending then return end
    cdPending = true
    C_Timer.After(0, CooldownFlush)
end
local function CooldownEvents(on)
    if on == cdOn then return end
    cdOn = on
    if on then
        GUI:RegisterEvent("SPELL_UPDATE_COOLDOWN", CDEv, OnCooldownEvent)
    else
        GUI:UnregisterEvent("SPELL_UPDATE_COOLDOWN", CDEv)
    end
end

function CDM:RefreshRotation()
    if not R.frame then return end
    Style()
    -- restart highlights with the current style
    for f in pairs(lit) do
        local d = CDM:PeekFD(f)
        if d and d.assist then CDM:StopGlow(d.assist, "gcdmassist") end
        lit[f] = nil
    end
    lastSpell, lastGen = false, nil
    shown = nil
    local db = DB()
    GUI:SetMoverEnabled(MOVER, db.enabled and true or false)
    local active = db.enabled or db.highlight.enabled
    if not active then
        ticker:Hide()
        CooldownEvents(false)
        R.frame:Hide()
        UpdateHighlight(nil)
    else
        self:UpdateRotationVisibility()
    end
end

-- visibility edges (combat, vehicle, pet battle, target ...): no restyle, no
-- glow restart. The ticker only runs while the icon or the highlight can show.
function CDM:UpdateRotationVisibility()
    if not R.frame then return end
    local db = DB()
    if not (db.enabled or db.highlight.enabled) then
        ticker:Hide()
        CooldownEvents(false)
        return
    end
    Update(true)
    local need = WantShown() or (db.highlight.enabled and Available())
    ticker:SetShown(need and true or false)
    CooldownEvents(need and true or false)
end

function CDM:SetupRotation()
    if R.frame then return end
    -- WoW Forever: no Assisted Combat / Assisted Highlight (icon, mover and highlight stay off)
    if not GUI:HasFeature("assistedCombat") then return end
    Build()
    if EventRegistry and EventRegistry.RegisterCallback then
        for _, ev in ipairs({ "AssistedCombatManager.OnAssistedHighlightSpellChange",
                              "AssistedCombatManager.RotationSpellsUpdated",
                              "AssistedCombatManager.OnSetUseAssistedHighlight" }) do
            pcall(EventRegistry.RegisterCallback, EventRegistry, ev, function()
                CDM:UpdateRotationVisibility()
            end, R)
        end
    end
    self:RefreshRotation()
end

CDM.broken = nil
