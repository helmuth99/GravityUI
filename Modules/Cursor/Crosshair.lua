-------------------------------------------------------------------------------
-- GravityUI - Cursor & Crosshair: crosshair, range engine, distance text
--
-- Crosshair at the screen center (optional x / y offset, no mover - it is
-- a center marker by design). Sizes are physical pixels, so it stays crisp
-- at every UI scale. Styles: cross (optional center gap), x, dot, circle.
--
-- Range engine (12.x safe, no hardcoded per-class spell lists):
--   * a ladder of the player's own harmful, non-passive spellbook spells
--     grouped by max range (spells with a minimum range are skipped - they
--     answer "out of range" when the target is too close); asked through the
--     live override so talent range changes are picked up automatically
--   * a few fixed-range items as fallback (C_Item.IsItemInRange is only
--     asked for attackable targets - for other units it is a protected call
--     in combat)
--   * every answer is used only while it is a plain boolean; a secret / nil
--     answer keeps the last known state
--   * cutoff "auto": melee specs (and druid cat / bear form) = melee range,
--     everyone else = the longest harmful spell range up to 45 yd
-- The range ticker (shared GUI.Tick, 0.15 s) only runs while the crosshair
-- is wanted and a target exists.
-------------------------------------------------------------------------------
local _, GUI = ...
local C = GUI:GetModule("Cursor")
local DB, Plain = C.DB, C.Plain

local pcall, floor, max, abs = pcall, math.floor, math.max, math.abs

local X = C:Part("crosshair", {})
local TICK_KEY = "cursor:range"
local TICK_RATE = 0.15

-------------------------------------------------------------------------------
-- Range engine
-------------------------------------------------------------------------------
local E = { ladder = {}, merged = {}, built = false }
C.Range = E

local MELEE_SPECS = {
    [71] = true, [72] = true, [73] = true,              -- warrior
    [66] = true, [70] = true,                           -- paladin protection / retribution
    [103] = true, [104] = true,                         -- druid feral / guardian
    [250] = true, [251] = true, [252] = true,           -- death knight
    [577] = true, [581] = true,                         -- demon hunter havoc / vengeance
    [259] = true, [260] = true, [261] = true,           -- rogue
    [268] = true, [269] = true,                         -- monk brewmaster / windwalker
    [255] = true,                                       -- hunter survival
    [263] = true,                                       -- shaman enhancement
}

-- fixed-range items (game data): any id answering is enough
local ITEMS = {
    { range = 5,  ids = { 37727, 8149, 63427 } },
    { range = 8,  ids = { 34368, 33278 } },
    { range = 10, ids = { 32321 } },
    { range = 15, ids = { 33069 } },
    { range = 20, ids = { 10645 } },
    { range = 25, ids = { 24268 } },
    { range = 30, ids = { 835, 34191 } },
    { range = 35, ids = { 24269 } },
    { range = 40, ids = { 28767 } },
    { range = 45, ids = { 23836 } },
    { range = 50, ids = { 116139 } },
    { range = 60, ids = { 32825 } },
    { range = 80, ids = { 35278 } },
}

local MAX_PER_RUNG = 3

-- Forever: one spec per class (no Retail spec IDs) - melee by class;
-- paladins count as melee unless they play the healer role
local FOREVER_MELEE = { WARRIOR = true, ROGUE = true, PALADIN = true }

local function ForeverMelee()
    local _, class = UnitClass("player")
    if not FOREVER_MELEE[class] then return false end
    if class == "PALADIN" and GUI.Compat.GetRole() == "HEALER" then return false end
    return true
end

local function SpecID()
    local CSI = C_SpecializationInfo
    local getSpec = (CSI and CSI.GetSpecialization) or rawget(_G, "GetSpecialization")
    local getInfo = (CSI and CSI.GetSpecializationInfo) or rawget(_G, "GetSpecializationInfo")
    if not (getSpec and getInfo) then return nil end
    local idx = getSpec()
    if not idx then return nil end
    return (getInfo(idx))
end

function E:Dirty()
    self.built = false
    self.autoCutoff = nil
end

function E:Build()
    self.built = true
    self.autoCutoff = nil
    local ladder = self.ladder
    wipe(ladder)
    local SB = C_SpellBook
    if not (SB and SB.GetNumSpellBookSkillLines and SB.GetSpellBookSkillLineInfo and SB.GetSpellBookItemInfo
        and C_Spell and C_Spell.GetSpellInfo and Enum.SpellBookItemType) then
        self:Merge()
        return
    end
    local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
    local SPELL = Enum.SpellBookItemType.Spell
    local byRange = {}
    for li = 1, SB.GetNumSpellBookSkillLines() do
        local line = SB.GetSpellBookSkillLineInfo(li)
        local off = line and line.offSpecID
        if line and not line.shouldHide and not (off and off ~= 0) and line.itemIndexOffset and line.numSpellBookItems then
            for i = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
                local info = SB.GetSpellBookItemInfo(i, bank)
                local sid = info and info.spellID
                if sid and info.itemType == SPELL and not info.isPassive and not info.isOffSpec
                    and (not C_Spell.IsSpellHarmful or Plain(C_Spell.IsSpellHarmful(sid)) == true) then
                    local si = C_Spell.GetSpellInfo(sid)
                    local maxR, minR = si and Plain(si.maxRange), si and Plain(si.minRange)
                    if type(maxR) == "number" and not (type(minR) == "number" and minR > 0) then
                        local r = floor(maxR + 0.5)
                        if r > 0 and r <= 100 then
                            local rung = byRange[r]
                            if not rung then
                                rung = { range = r, spells = {} }
                                byRange[r] = rung
                                ladder[#ladder + 1] = rung
                            end
                            if #rung.spells < MAX_PER_RUNG then rung.spells[#rung.spells + 1] = sid end
                        end
                    end
                end
            end
        end
    end
    table.sort(ladder, function(a, b) return a.range < b.range end)
    self:Merge()
end

-- spell rungs + item rungs in one ascending list (spells win on equal range)
function E:Merge()
    local m = self.merged
    wipe(m)
    local seen = {}
    for _, rung in ipairs(self.ladder) do
        m[#m + 1] = { range = rung.range, rung = rung }
        seen[rung.range] = true
    end
    for _, it in ipairs(ITEMS) do
        if not seen[it.range] then m[#m + 1] = { range = it.range, item = it } end
    end
    table.sort(m, function(a, b) return a.range < b.range end)
end

function E:Ensure()
    -- Forever: no spellbook walk during a dual spec switch (keeps the old ladder)
    if not self.built and not GUI.Compat.IsTalentSwapping() then self:Build() end
end

local function AskSpell(sid, unit)
    if not (C_Spell and C_Spell.IsSpellInRange) then return nil end
    local live = sid
    if C_Spell.GetOverrideSpell then
        local ok, o = pcall(C_Spell.GetOverrideSpell, sid)
        if ok and Plain(o) then live = o end
    end
    local ok, r = pcall(C_Spell.IsSpellInRange, live, unit)
    if not ok then return nil end
    r = Plain(r)
    if r == true or r == false then return r end
    return nil
end

local function RungAnswer(rung, unit)
    for _, sid in ipairs(rung.spells) do
        local a = AskSpell(sid, unit)
        if a ~= nil then return a end
    end
    return nil
end

-- caller guarantees an attackable unit (protected call otherwise)
local function ItemAnswer(item, unit)
    if not (C_Item and C_Item.IsItemInRange) then return nil end
    local sawFalse = false
    for _, id in ipairs(item.ids) do
        local ok, r = pcall(C_Item.IsItemInRange, id, unit)
        if ok then
            r = Plain(r)
            if r == true then return true end
            if r == false then sawFalse = true end
        end
    end
    if sawFalse then return false end
    return nil
end

local function EntryAnswer(e, unit)
    if e.rung then return RungAnswer(e.rung, unit) end
    return ItemAnswer(e.item, unit)
end

-- cutoff in yards for the crosshair settings
function E:Cutoff(rdb)
    if rdb.mode == "melee" then return 5 end
    if rdb.mode == "custom" then return max(5, floor(rdb.yards or 40)) end
    if GetShapeshiftFormID then
        local form = Plain(GetShapeshiftFormID())
        if form == 1 or form == 5 or form == 8 then return 5 end     -- cat / bear
    end
    self:Ensure()
    if self.autoCutoff then return self.autoCutoff end
    local cut
    local melee
    if GUI.isForever then melee = ForeverMelee() else melee = MELEE_SPECS[SpecID() or 0] end
    if melee then
        cut = 5
    else
        for _, rung in ipairs(self.ladder) do
            if rung.range > 5 and rung.range <= 45 then cut = rung.range end
        end
        cut = cut or 40
    end
    self.autoCutoff = cut
    return cut
end

-- true = beyond the cutoff, false = within, nil = unknown
function E:IsOut(unit, cutoff)
    self:Ensure()
    -- 1. a spell (or item) of exactly that range
    local exact, below, above
    for _, e in ipairs(self.merged) do
        local d = abs(e.range - cutoff)
        if d <= 1 and (not exact or d < abs(exact.range - cutoff) or (e.rung and not exact.rung)) then
            exact = e
        end
        if e.range < cutoff - 1 then below = e end
        if e.range > cutoff + 1 and not above then above = e end
    end
    if exact then
        local a = EntryAnswer(exact, unit)
        if a ~= nil then return not a end
    end
    -- 2. bracket it: in range of a shorter check = within; out of range of a
    --    longer check = beyond
    if below and EntryAnswer(below, unit) == true then return false end
    if above and EntryAnswer(above, unit) == false then return true end
    return nil
end

-- distance bracket: lo, hi (either may be nil)
function E:Bracket(unit)
    self:Ensure()
    local lo
    for _, e in ipairs(self.merged) do
        local a = EntryAnswer(e, unit)
        if a == true then return lo, e.range end
        if a == false then lo = e.range end
    end
    return lo, nil
end

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local frame, textFrame, distText
local arms, borders = {}, {}
local dot, dotBorder, cdot, cdotBorder
local outOfRange          -- last plain state: true / false / nil (unknown / no target)
local lastLo, lastHi
local hasTarget = false
local active = false

local function NewTex(layer, sub)
    local t = frame:CreateTexture(nil, layer, nil, sub)
    t:SetTexture(GUI.Media.tex.white)
    return t
end

local function Build()
    if frame then return end
    frame = CreateFrame("Frame", "GravityUIv2_Crosshair", UIParent)
    frame:SetSize(1, 1)
    frame:EnableMouse(false)
    frame:SetFrameLevel(5)
    frame:Hide()
    for i = 1, 4 do
        borders[i] = NewTex("BACKGROUND", 0)
        arms[i] = NewTex("ARTWORK", 0)
    end
    dotBorder = NewTex("BACKGROUND", 1)
    dot = NewTex("ARTWORK", 1)
    cdotBorder = NewTex("BORDER", 0)
    cdot = NewTex("OVERLAY", 0)

    textFrame = CreateFrame("Frame", nil, UIParent)
    textFrame:SetSize(1, 1)
    textFrame:EnableMouse(false)
    textFrame:Hide()
    distText = textFrame:CreateFontString(nil, "OVERLAY")
    distText:SetPoint("CENTER")
end

local function Place(tex, x, y, w, h, rot)
    tex:ClearAllPoints()
    tex:SetPoint("CENTER", frame, "CENTER", x, y)
    tex:SetSize(max(w, 0.01), max(h, 0.01))
    tex:SetRotation(rot or 0)
    tex:Show()
end

local function Layout()
    local db = DB().crosshair
    local px = GUI:Pixel(frame)
    local size = max(1, floor((db.size or 9) + 0.5)) * px
    local th = max(1, floor((db.thickness or 2) + 0.5)) * px
    local gap = max(0, floor((db.gap or 0) + 0.5)) * px
    local b = max(0, floor((db.border or 0) + 0.5)) * px
    local style = db.style or "cross"

    frame:SetFrameStrata(db.strata or "HIGH")
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", db.offsetX or 0, db.offsetY or 0)

    for i = 1, 4 do arms[i]:Hide() borders[i]:Hide() end
    dot:Hide() dotBorder:Hide()

    if style == "cross" or style == "x" then
        local d = gap + size / 2
        local spots
        if style == "cross" then
            spots = { { -d, 0, 0 }, { d, 0, 0 }, { 0, d, 1 }, { 0, -d, 1 } }
        else
            local q = d * 0.70711
            spots = { { -q, q, -1 }, { q, -q, -1 }, { q, q, 2 }, { -q, -q, 2 } }
        end
        for i, s in ipairs(spots) do
            local x, y, kind = s[1], s[2], s[3]
            local w, h, rot = size, th, 0
            if kind == 1 then w, h = th, size end
            if kind == -1 then rot = -math.pi / 4 elseif kind == 2 then rot = math.pi / 4 end
            Place(arms[i], x, y, w, h, rot)
            if b > 0 then Place(borders[i], x, y, w + 2 * b, h + 2 * b, rot) end
        end
    elseif style == "dot" then
        dot:SetTexture(C.TEX.reticle.dot)
        dotBorder:SetTexture(C.TEX.reticle.dot)
        -- the dot texture is a 28 px disc inside 64 px: scale the quad
        local q = size * 2 * 64 / 56
        Place(dot, 0, 0, q, q)
        if b > 0 then
            local qb = (size + b) * 2 * 64 / 56
            Place(dotBorder, 0, 0, qb, qb)
        end
    else -- circle
        dot:SetTexture(C.RingTexture("thin"))
        dotBorder:SetTexture(C.RingTexture("thick"))
        local q = size * 2
        Place(dot, 0, 0, q, q)
        if b > 0 then Place(dotBorder, 0, 0, q + 2 * b, q + 2 * b) end
    end

    if db.centerDot and style ~= "dot" then
        local s = max(th, 2 * px)
        Place(cdot, 0, 0, s, s)
        if b > 0 then Place(cdotBorder, 0, 0, s + 2 * b, s + 2 * b) else cdotBorder:Hide() end
    else
        cdot:Hide()
        cdotBorder:Hide()
    end

    local br, bg, bb, ba = C.ColorA(db.borderColor, 1)
    for i = 1, 4 do borders[i]:SetVertexColor(br, bg, bb, ba) end
    dotBorder:SetVertexColor(br, bg, bb, ba)
    cdotBorder:SetVertexColor(br, bg, bb, ba)

    -- distance text
    local ddb = db.distance
    textFrame:SetFrameStrata(db.strata or "HIGH")
    textFrame:ClearAllPoints()
    textFrame:SetPoint("CENTER", frame, "CENTER", 0, ddb.offsetY or -18)
    GUI.Theme:ApplyFont(distText, ddb.size or 12, "OUTLINE")
end

local function Recolor()
    local db = DB().crosshair
    local r, g, b, a
    local rdb = db.range
    local useRange = outOfRange == true and rdb.enabled and (not rdb.combatOnly or C.inCombat)
    if useRange then
        r, g, b, a = C.ColorA(rdb.color, 1)
    else
        r, g, b = C.Color(db.colorMode, db.color)
        a = (db.color and db.color[4]) or 1
    end
    for i = 1, 4 do arms[i]:SetVertexColor(r, g, b, a) end
    dot:SetVertexColor(r, g, b, a)
    cdot:SetVertexColor(r, g, b, a)
end

-------------------------------------------------------------------------------
-- Visibility + range ticker
-------------------------------------------------------------------------------
local function Attackable()
    if not UnitExists("target") then return false end
    if Plain(UnitCanAttack("player", "target")) ~= true then return false end
    if Plain(UnitIsDeadOrGhost("target")) == true then return false end
    return true
end

local function ShownByMode(db)
    return active and db.enabled and C:ShowMode(db.show)
end

local function NeedsRange(db)
    return db.range.enabled or db.onlyOutOfRange or db.distance.enabled
end

local function UpdateShown()
    local db = DB().crosshair
    local show = ShownByMode(db)
    if show and db.onlyOutOfRange then show = (outOfRange == true) end
    frame:SetShown(show and true or false)
    local text = ShownByMode(db) and db.distance.enabled and hasTarget and (lastLo or lastHi) and true or false
    textFrame:SetShown(text)
end

local function SetDistance(lo, hi)
    if lo == lastLo and hi == lastHi then return end
    lastLo, lastHi = lo, hi
    if hi and lo then
        distText:SetFormattedText("%d-%d yd", lo, hi)
    elseif hi then
        distText:SetFormattedText("0-%d yd", hi)
    elseif lo then
        distText:SetFormattedText("%d+ yd", lo)
    else
        distText:SetText("")
    end
end

local function RangeTick()
    local db = DB().crosshair
    local att = Attackable()
    local out
    if att then
        out = E:IsOut("target", E:Cutoff(db.range))
        if out == nil then out = outOfRange end    -- keep the last plain answer
        if db.distance.enabled then SetDistance(E:Bracket("target")) end
    else
        out = nil
        SetDistance(nil, nil)
    end
    local changed = (att ~= hasTarget) or (out ~= outOfRange)
    hasTarget = att
    if out ~= outOfRange then
        outOfRange = out
        Recolor()
    end
    if changed or db.distance.enabled then UpdateShown() end
end

local function ResetRange()
    outOfRange, hasTarget = nil, false
    SetDistance(nil, nil)
end

local function SyncTicker()
    local db = DB().crosshair
    local want = ShownByMode(db) and NeedsRange(db) and UnitExists("target")
    if want then
        if not GUI.Tick:Has(TICK_KEY) then GUI.Tick:Add(TICK_KEY, RangeTick, TICK_RATE, true) end
    else
        GUI.Tick:Remove(TICK_KEY)
        if outOfRange ~= nil or hasTarget then
            ResetRange()
            Recolor()
        end
    end
    UpdateShown()
end

local Ev = {}
local function Events(on)
    if on then
        GUI:RegisterEvent("PLAYER_TARGET_CHANGED", Ev, function()
            ResetRange()
            Recolor()
            local had = GUI.Tick:Has(TICK_KEY)   -- a new subscription fires at once
            SyncTicker()
            if had and GUI.Tick:Has(TICK_KEY) then RangeTick() end
        end)
        local function Dirty() E:Dirty() end
        GUI:RegisterEvent("SPELLS_CHANGED", Ev, Dirty)
        GUI:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED", Ev, Dirty)
        GUI:RegisterEvent("TRAIT_CONFIG_UPDATED", Ev, Dirty)
        if GUI.isForever then GUI:RegisterEvent("PLAYER_ROLES_ASSIGNED", Ev, Dirty) end   -- melee by role
    else
        for _, ev in ipairs({ "PLAYER_TARGET_CHANGED", "SPELLS_CHANGED", "PLAYER_SPECIALIZATION_CHANGED", "TRAIT_CONFIG_UPDATED" }) do
            GUI:UnregisterEvent(ev, Ev)
        end
        if GUI.isForever then GUI:UnregisterEvent("PLAYER_ROLES_ASSIGNED", Ev) end
    end
end

function X:State()
    if not frame then return end
    Recolor()       -- combat-only range color depends on the combat state
    SyncTicker()
end

function X:Apply(isActive)
    local db = DB().crosshair
    active = isActive and db.enabled and true or false
    if not active then
        Events(false)
        GUI.Tick:Remove(TICK_KEY)
        if frame then
            frame:Hide()
            textFrame:Hide()
        end
        ResetRange()
        return
    end
    Build()
    Layout()
    Events(NeedsRange(db))
    E:Dirty()
    ResetRange()
    Recolor()
    SyncTicker()
end
