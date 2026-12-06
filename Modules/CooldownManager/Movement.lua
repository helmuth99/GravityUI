-------------------------------------------------------------------------------
-- GravityUI v2 - Cooldown Manager: movement cooldowns
--   small text display ("Blink  12.3") of your class's movement abilities
--   while they are on cooldown. Secret-safe: only the clean isActive /
--   isOnGCD flags are tested; the remaining time goes from a duration object
--   straight into SetFormattedText.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local issecretvalue = CDM.issecretvalue
local Bool, SafeCall = CDM.Bool, CDM.SafeCall

local MOVER = "CDM_Movement"

-- class -> specID -> movement abilities
CDM.MOVEMENT = {
    DEATHKNIGHT = { [250] = { 48265, 212552 }, [251] = { 48265, 212552 }, [252] = { 48265, 444010, 444347, 212552 } },
    DEMONHUNTER = { [577] = { 195072 }, [581] = { 189110 }, [1480] = { 1234796 } },
    DRUID       = { [102] = { 102401, 252216, 1850 }, [103] = { 102401, 252216, 1850 },
                    [104] = { 102401, 252216, 106898, 1850 }, [105] = { 102401, 252216, 1850 } },
    EVOKER      = { [1467] = { 358267 }, [1468] = { 358267 }, [1473] = { 358267 } },
    HUNTER      = { [253] = { 186257, 781 }, [254] = { 186257, 781 }, [255] = { 186257, 781 } },
    MAGE        = { [62] = { 212653, 1953 }, [63] = { 212653, 1953 }, [64] = { 212653, 1953 } },
    MONK        = { [268] = { 115008, 109132, 119085, 361138 }, [269] = { 109132, 119085, 361138, 101545 },
                    [270] = { 109132, 119085, 361138 } },
    PALADIN     = { [65] = { 190784 }, [66] = { 190784 }, [70] = { 190784 } },
    PRIEST      = { [256] = { 121536, 73325 }, [257] = { 121536, 73325 }, [258] = { 121536, 73325 } },
    ROGUE       = { [259] = { 36554, 2983 }, [260] = { 195457, 2983 }, [261] = { 36554, 2983 } },
    SHAMAN      = { [262] = { 79206, 192063, 58875 }, [263] = { 192063, 58875 }, [264] = { 79206, 192063, 58875 } },
    WARLOCK     = { [265] = { 48020, 111400 }, [266] = { 48020, 111400 }, [267] = { 48020, 111400 } },
    WARRIOR     = { [71] = { 6544 }, [72] = { 6544 }, [73] = { 6544 } },
}

local M = { lines = {}, list = {} }

local function DB() return CDM.db.movement end

-- abilities of the current class / spec (known ones only, user-disabled skipped)
function CDM:MovementSpells(all)
    local out = {}
    local _, class = UnitClass("player")
    local byClass = class and self.MOVEMENT[class]
    local list = byClass and self.specID and byClass[self.specID]
    if not list then return out end
    local seen = {}
    for _, id in ipairs(list) do
        -- Shimmer replaces Blink etc.: keep the first known form of a family
        if not seen[id] and (all or (self:IsKnownSpell(id) and not DB().off[id])) then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    return out
end

local function Line(i)
    local fs = M.lines[i]
    if not fs then
        fs = M.frame:CreateFontString(nil, "OVERLAY")
        fs:SetFontObject(GameFontHighlightSmall)   -- a font must exist before any SetText
        M.lines[i] = fs
        M.styleDirty = true
    end
    return fs
end

local function Style()
    local db = DB()
    local cfg = db.text
    for i, fs in ipairs(M.lines) do
        CDM:ApplyFont(fs, cfg)
        fs:ClearAllPoints()
        fs:SetPoint("TOP", M.frame, "TOP", 0, -(i - 1) * (cfg.size + 4))
        fs:SetJustifyH("CENTER")
    end
    M.styleDirty = nil
end

local function OnCooldown(id)
    local ok, info = pcall(C_Spell.GetSpellCooldown, id)
    if not ok or not info or issecretvalue(info) then return false end
    return Bool(info.isActive, false) and not Bool(info.isOnGCD, false)
end

local acc, idle = 0, 0
local function Update()
    local db = DB()
    local n = 0
    if db.enabled and (not db.onlyInCombat or CDM.inCombat) then
        for _, id in ipairs(M.list) do
            if OnCooldown(id) then
                local dur = C_Spell.GetSpellCooldownDuration and SafeCall(C_Spell.GetSpellCooldownDuration, id)
                if dur and dur.GetRemainingDuration then
                    n = n + 1
                    local fs = Line(n)
                    local name = CDM:SpellName(id) or "?"
                    pcall(fs.SetFormattedText, fs, "%s  %.1f", db.prefix ~= "" and (db.prefix .. " " .. name) or name, dur:GetRemainingDuration())
                    fs:Show()
                end
            end
        end
    end
    if GUI:IsUnlocked() and n == 0 and db.enabled then
        n = 1
        local fs = Line(1)
        fs:SetText((db.prefix ~= "" and (db.prefix .. " ") or "") .. "Movement  8.5")
        fs:Show()
    end
    if M.styleDirty then Style() end
    for i = n + 1, #M.lines do M.lines[i]:Hide() end
    return n
end

local ticker = CreateFrame("Frame")
ticker:Hide()
ticker:SetScript("OnUpdate", function(self, e)
    acc = acc + e
    if acc < 0.1 then return end
    acc = 0
    if Update() == 0 then
        idle = idle + 0.1
        if idle > 1 and not GUI:IsUnlocked() then self:Hide() end
    else
        idle = 0
    end
end)

local function Wake()
    if not DB().enabled then return end
    idle = 0
    ticker:Show()
end

function CDM:RefreshMovement()
    if not M.frame then return end
    local db = DB()
    M.list = self:MovementSpells()
    local h = (db.text.size + 4) * 3
    M.frame:SetSize(220, h)
    GUI:SetMoverSize(MOVER, 220, h)
    GUI:SetMoverEnabled(MOVER, db.enabled and true or false)
    M.frame:SetShown(db.enabled and true or false)
    M.frame:SetAlpha(db.alpha or 1)
    Style()
    Update()
    if db.enabled then Wake() else ticker:Hide() end
end

local Events = {}
function CDM:SetupMovement()
    if M.frame then return end
    local holder = GUI:CreateMover(MOVER, "CDM: Movement Cooldowns", 220, 54, { "TOP", "CENTER", 0, 120 })
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetPoint("TOP", holder, "TOP")
    f:EnableMouse(false)
    M.frame = f
    if self.MovementEditTabs then GUI:SetMoverSettings(MOVER, self:MovementEditTabs()) end
    GUI:RegisterEvent("SPELL_UPDATE_COOLDOWN", Events, Wake)
    GUI:RegisterEvent("PLAYER_REGEN_DISABLED", Events, Wake)
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", Events, Wake, "player")
    GUI:On("CDM_SPEC_CHANGED", Events, function() CDM:RefreshMovement() end)
    GUI:On("UNLOCK_CHANGED", Events, function() CDM:RefreshMovement() end)
    self:AddHandler("SPELLS_CHANGED", function() M.list = CDM:MovementSpells() end)
    self:RefreshMovement()
end

CDM.broken = nil
