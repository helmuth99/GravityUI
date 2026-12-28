-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: Resources - class extras (spec trackers)
--   Guardian    Ironfur stacks / time left (tracked from your casts)
--   Protection  Ignore Pain: absorb shields against the 30% max health cap
--   (Warrior)
--   Augmentation Ebon Might time left
--   Fury        Whirlwind stacks
--   Arms        Sweeping Strikes stacks
--   Fire        Fire Blast charges with recharge fill / timer
--
-- Secret auras: Ebon Might, Whirlwind and Sweeping Strikes are drawn by the
-- game itself through an aura container slot (duration / stack bar bound
-- to our StatusBar), so Lua never reads their values. Without that API the
-- bar falls back to plain aura data when it is readable.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken or not CDM.RES then return end
CDM.broken = true

local RES = CDM.RES
local Plain = RES.Plain
local issecretvalue = issecretvalue or function() return false end
local floor, max, min, pcall, ipairs, tonumber, type = math.floor, math.max, math.min, pcall, ipairs, tonumber, type

local SPEC_GUARDIAN, SPEC_PROT_WARRIOR, SPEC_AUG = 104, 73, 1473
local SPEC_FURY, SPEC_ARMS, SPEC_FIRE = 72, 71, 63

local SPELL_IRONFUR, TALENT_URSOCS_ENDURANCE = 192081, 393611
local TALENT_GUARDIAN_OF_ELUNE, SPELL_MANGLE, SPELL_FRENZIED_REGEN = 155578, 33917, 22842
local SPELL_IGNORE_PAIN = 190456
local AURA_EBON_MIGHT = 395296
local AURA_WHIRLWIND, AURA_SWEEPING = 85739, 260708
local SPELL_FIRE_BLAST = 108853

local P_RAGE = (Enum and Enum.PowerType and Enum.PowerType.Rage) or 1

local function Num(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if ok then return v end
end

local function Spec() return RES.specID end
local function Trackers() return RES:BarDB("extra").trackers end

-------------------------------------------------------------------------------
-- Line helpers (separators between stacks, moving "time left" lines)
-------------------------------------------------------------------------------
local function LinePool(w, key)
    w[key] = w[key] or {}
    return w[key]
end

local function Line(w, pool, i, layer)
    local t = pool[i]
    if not t then
        t = w.over:CreateTexture(nil, "OVERLAY", nil, layer or 5)
        t:SetTexture(GUI.Media.tex.white)
        pool[i] = t
    end
    return t
end

-- line at fraction f (0..1) of the bar length
local function PlaceLine(w, t, f, r, g, b, a)
    local px = GUI:Pixel(w.root)
    local inset = RES.BorderInset(w.root, RES:BarDB(w.key).border)
    local len = (w.len or 100) - inset * 2
    local pos = floor((inset + len * f) / px + 0.5) * px
    t:ClearAllPoints()
    if w.vertical then
        t:SetPoint("BOTTOMLEFT", w.root, "BOTTOMLEFT", inset, pos)
        t:SetPoint("BOTTOMRIGHT", w.root, "BOTTOMRIGHT", -inset, pos)
        t:SetHeight(px)
    else
        t:SetPoint("TOPLEFT", w.root, "TOPLEFT", pos, -inset)
        t:SetPoint("BOTTOMLEFT", w.root, "BOTTOMLEFT", pos, inset)
        t:SetWidth(px)
    end
    t:SetVertexColor(r, g, b, a)
    t:Show()
end

local function Separators(w, n)
    local pool = LinePool(w, "sepLines")
    local c = 0
    if n and n > 1 then
        local r, g, b = RES:BorderColor(RES:BarDB(w.key).border)
        for i = 1, n - 1 do
            c = c + 1
            PlaceLine(w, Line(w, pool, c, 6), i / n, r, g, b, 1)
        end
    end
    for i = c + 1, #pool do pool[i]:Hide() end
end

local function MovingLines(w, list)
    local pool = LinePool(w, "moveLines")
    local c = 0
    if RES:BarDB(w.key).movingMarks then
        for _, f in ipairs(list) do
            if f > 0 and f < 1 then
                c = c + 1
                PlaceLine(w, Line(w, pool, c, 7), f, 1, 1, 1, 0.85)
            end
        end
    end
    for i = c + 1, #pool do pool[i]:Hide() end
end

local function HideLines(w)
    for _, key in ipairs({ "sepLines", "moveLines" }) do
        for _, t in ipairs(w[key] or {}) do t:Hide() end
    end
end

-------------------------------------------------------------------------------
-- Aura container slot: the game draws an aura's duration / stacks into our
-- StatusBar (works while aura data is secret)
-------------------------------------------------------------------------------
local AURA_API = (C_UnitAuras ~= nil)

local function ReleaseSlot(w)
    local ac = w.auraContainer
    if not ac then return end
    w.auraContainer = nil
    pcall(ac.SetEnabled, ac, false)
    ac:Hide()
end

-- kind: "duration" | "stacks"; maxStacks for stack bars
local function BuildSlot(w, spellID, kind, maxStacks)
    ReleaseSlot(w)
    if not AURA_API then return false end
    local ok, ac = pcall(CreateFrame, "AuraContainer", nil, w.fader, "CustomAuraContainerTemplate")
    if not ok or not ac then return false end
    ac:SetAllPoints(w.root)
    ac:SetFrameLevel(w.box:GetFrameLevel() + 2)
    local db = RES:BarDB(w.key)
    local tex = w.tex or RES:TextureFile(db.texture)
    local r, g, b = RES:BaseColor(w.key)
    local inset = RES.BorderInset(w.root, db.border)
    local vertical = w.vertical
    local width, height = w.root:GetSize()
    local fmt = db.textFormat
    local textCfg = db.text
    local bound = false
    local function Init(button)
        button:SetSize(width, height)
        button:ClearAllPoints()
        button:SetAllPoints(ac)
        if button.EnableMouse then button:EnableMouse(false) end
        if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
        if button.SetMouseMotionEnabled then pcall(button.SetMouseMotionEnabled, button, false) end
        local bar = RES.NewStatusBar(button)
        bar:SetPoint("TOPLEFT", button, "TOPLEFT", inset, -inset)
        bar:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -inset, inset)
        bar:SetStatusBarTexture(tex)
        RES.OrientBar(bar, vertical)
        bar:SetStatusBarColor(r, g, b, db.fillAlpha or 1)
        if kind == "duration" then
            local I = Enum and Enum.StatusBarInterpolation
            local D = Enum and Enum.StatusBarTimerDirection
            bound = pcall(button.SetDurationBar, button, bar, {
                interpolation = I and I.Immediate, direction = D and D.RemainingTime,
            })
        else
            bar:SetMinMaxValues(0, maxStacks or 1)
            bound = pcall(button.SetApplicationBar, button, bar, {})
            if not bound then bound = pcall(button.SetApplicationBar, button, bar) end
        end
        if fmt ~= "none" and textCfg.show ~= false then
            local holder = CreateFrame("Frame", nil, button)
            holder:SetAllPoints(button)
            holder:SetFrameLevel(bar:GetFrameLevel() + 3)
            local fs = holder:CreateFontString(nil, "OVERLAY")
            fs:SetFontObject(GameFontHighlightSmall)   -- a font must exist before the binding
            CDM:ApplyFont(fs, textCfg)
            fs:SetPoint(textCfg.point or "CENTER", button, textCfg.point or "CENTER", textCfg.x or 0, textCfg.y or 0)
            if kind == "duration" then
                -- the binding takes a NumericFormatter (textFormat would be a
                -- { formatString, components } table): 9.4 like the Lua text
                local f = GUI.AuraDurationFormatter and GUI.AuraDurationFormatter("decimal")
                if not (f and pcall(button.SetDurationText, button, fs, { textFormatter = f })) then
                    pcall(button.SetDurationText, button, fs, {})
                end
            else
                pcall(button.SetApplicationCount, button, fs, {})
            end
        end
    end
    local added = pcall(ac.AddAuraSlot, ac, "GUIRes" .. spellID, "HELPFUL", {
        candidateFilters = { includeSpellIDs = { [spellID] = true } },
        initializeFrame = Init,
    })
    if not added then
        ac:Hide()
        return false
    end
    pcall(ac.SetUnit, ac, "player")
    pcall(ac.SetEnabled, ac, true)
    w.auraContainer = ac
    w.slotFor = spellID .. kind
    return true
end

-- (re)build the slot out of combat; the look is fixed at build time
local function EnsureSlot(w, src)
    if not w.root:IsShown() then return end
    local sig = src.slotSpell .. src.slotKind .. tostring(w.styleGen) .. tostring(w.len) .. tostring(w.thick)
    if w.slotSig == sig and w.auraContainer then return end
    GUI:RunOOC(function()
        if RES.src.extra ~= src then return end
        w.slotSig = sig
        w.slotOK = BuildSlot(w, src.slotSpell, src.slotKind, src.n)
        if not w.slotOK then w.slotSig = nil end
        RES:Update("extra")
    end, "res-auraslot")
end

-------------------------------------------------------------------------------
-- Ironfur (Guardian, bear form): stacks tracked from your casts
-------------------------------------------------------------------------------
local ironfur = { ticks = {}, goeAt = nil }

local function IronfurDuration(now)
    local d = RES:Known(TALENT_URSOCS_ENDURANCE) and 9 or 7
    if ironfur.goeAt and now - ironfur.goeAt <= 15 then
        d = d + 3
        ironfur.goeAt = nil
    end
    return d
end

local function IronfurSource()
    local src = { id = "ironfur", mode = "bar", token = "IRONFUR", events = { UNIT_SPELLCAST_SUCCEEDED = true } }
    local function Draw(w, now)
        local ticks = ironfur.ticks
        for i = #ticks, 1, -1 do
            if ticks[i].expires <= now then table.remove(ticks, i) end
        end
        local best, lines = 0, {}
        for _, t in ipairs(ticks) do
            local f = (t.expires - now) / t.dur
            if f > best then best = f end
            lines[#lines + 1] = f
        end
        RES:SetBar(w, best, 1)
        local count = #ticks
        local r, g, b = RES:BaseColor(w.key)
        local card = RES:Card(w.key)
        if RES:Hit(card, count) then r, g, b = card.color[1], card.color[2], card.color[3] end
        RES:FillColor(w, r, g, b)
        MovingLines(w, lines)
        local fmt = RES:BarDB(w.key).textFormat
        if fmt == "time" and ticks[1] then
            local longest = 0
            for _, t in ipairs(ticks) do longest = max(longest, t.expires - now) end
            RES:SetText(w, "%.1f", longest)
        elseif fmt ~= "none" then
            if count > 0 then RES:SetText(w, "%d", count) else RES:SetText(w, nil) end
        end
        return count > 0
    end
    src.update = function(_, w) Draw(w, GetTime()) end
    src.tick = function(_, w, _, now) return Draw(w, now) end
    return src
end

local function OnCast(_, unit, _, spellID)
    if unit ~= "player" or not Plain(spellID) then return end
    local now = GetTime()
    if RES.class == "DRUID" then
        if spellID == SPELL_IRONFUR then
            local d = IronfurDuration(now)
            table.insert(ironfur.ticks, { expires = now + d, dur = d })
        elseif spellID == SPELL_MANGLE and RES:Known(TALENT_GUARDIAN_OF_ELUNE) then
            ironfur.goeAt = now
        elseif spellID == SPELL_FRENZIED_REGEN then
            ironfur.goeAt = nil
        end
    elseif RES.class == "WARRIOR" and spellID == SPELL_IGNORE_PAIN then
        RES.ipCastAt = now
    end
    RES:ArmTicker()
end

-------------------------------------------------------------------------------
-- Ignore Pain (Protection Warrior): absorbs vs the cap (30% of max health)
-- The StatusBar is drawn 1/0.3 times longer inside a clipping box, so
-- absorb / max health maps onto 0..cap without any math on secret values.
-------------------------------------------------------------------------------
local IP_CAP = 0.3
local IP_DURATION = 12

local function IgnorePainSource()
    local src = { id = "ignorepain", mode = "bar", token = "IGNORE_PAIN", scaleCap = IP_CAP,
                  events = { UNIT_ABSORB_AMOUNT_CHANGED = true, UNIT_MAXHEALTH = true, UNIT_SPELLCAST_SUCCEEDED = true } }
    local function Draw(w, now)
        local absorb = RES.Val(Num(UnitGetTotalAbsorbs, "player"), 0)
        local mx = UnitHealthMax("player")
        RES:SetBar(w, absorb, mx)
        local r, g, b = RES:BaseColor(w.key)
        local pct
        if Plain(absorb) and Plain(mx) and mx > 0 then pct = absorb / (mx * IP_CAP) * 100 end
        local card = RES:Card(w.key)
        if pct and RES:Hit(card, pct) then r, g, b = card.color[1], card.color[2], card.color[3] end
        RES:FillColor(w, r, g, b)
        local left = RES.ipCastAt and (RES.ipCastAt + IP_DURATION - now) or 0
        MovingLines(w, left > 0 and { left / IP_DURATION } or {})
        local fmt = RES:BarDB(w.key).textFormat
        if fmt == "time" then
            if left > 0 then RES:SetText(w, "%.1f", left) else RES:SetText(w, nil) end
        elseif fmt == "percent" and pct then
            RES:SetText(w, "%.0f%%", pct)
        elseif fmt ~= "none" then
            RES:SetText(w, "%s", RES.Abbr(absorb))
        end
        return left > 0
    end
    src.update = function(_, w) Draw(w, GetTime()) end
    src.tick = function(_, w, _, now) return Draw(w, now) end
    return src
end

-------------------------------------------------------------------------------
-- Aura driven trackers (Ebon Might duration, Whirlwind / Sweeping Strikes stacks)
-------------------------------------------------------------------------------
local function SlotSource(id, token, spellID, kind, maxStacks, nominal)
    local src = { id = id, mode = "bar", token = token, slotSpell = spellID, slotKind = kind, n = maxStacks,
                  separators = (kind == "stacks" and maxStacks and maxStacks <= 10) and maxStacks or nil,
                  events = { UNIT_AURA = true } }
    local function Fallback(w, now)
        -- plain aura data (outside restricted content) when no slot could be built
        local a = RES.Aura(spellID)
        if kind == "duration" then
            local exp, dur = a and a.expirationTime, a and a.duration
            if Plain(exp) and Plain(dur) and dur and dur > 0 and exp and exp > 0 then
                local left = max(0, exp - now)
                RES:SetBar(w, left, nominal or dur)
                if RES:BarDB(w.key).textFormat ~= "none" then RES:SetText(w, "%.1f", left) end
                return left > 0
            end
            RES:SetBar(w, 0, 1)
            RES:SetText(w, nil)
            return false
        end
        local cur = RES.Field(a, "applications", 0)
        -- 12.2: untagged secret stacks leave the bar empty (RES.Fill122); the text keeps them
        if GUI.is122 then RES:SetBar(w, RES.Fill122(cur), maxStacks or 1) else RES:SetBar(w, cur, maxStacks or 1) end
        if RES:BarDB(w.key).textFormat ~= "none" then RES:SetText(w, "%s", cur) end
        return false
    end
    src.update = function(_, w)
        EnsureSlot(w, src)
        if w.auraContainer and w.slotOK then
            RES:SetBar(w, 0, 1)
            RES:SetText(w, nil)
            return
        end
        Fallback(w, GetTime())
    end
    src.tick = function(_, w, _, now)
        if w.auraContainer and w.slotOK then return false end
        return Fallback(w, now)
    end
    return src
end

-------------------------------------------------------------------------------
-- Fire Blast charges (Fire Mage): pips + recharge fill via the game timer
-------------------------------------------------------------------------------
local function Charges()
    if not (C_Spell and C_Spell.GetSpellCharges) then return nil end
    local ok, info = pcall(C_Spell.GetSpellCharges, SPELL_FIRE_BLAST)
    if ok and type(info) == "table" then return info end
end

-- 12.2: plain lower bound of the Fire Blast charges while currentCharges is
-- secret (see FireBlastSource); 0 when the flags are secret as well
local function FireBlastFloor(info, n)
    local active = info and info.isActive
    if not Plain(active) then return 0 end
    if active == false then return n end
    local cd = C_Spell.GetSpellCooldown and Num(C_Spell.GetSpellCooldown, SPELL_FIRE_BLAST)
    if type(cd) ~= "table" or issecretvalue(cd) then return 0 end
    local cdActive, onGCD = cd.isActive, cd.isOnGCD
    if not (Plain(cdActive) and Plain(onGCD)) then return 0 end
    if cdActive == true and onGCD ~= true then return 0 end
    return 1
end

local function FireBlastSource()
    local info = Charges()
    local n = info and info.maxCharges
    if not Plain(n) or not n or n <= 0 then n = 3 end
    local src = { id = "fireblast", mode = "pips", n = n, token = "FIRE_BLAST", configure = RES.ConfigureDefault,
                  events = { SPELL_UPDATE_CHARGES = true, SPELL_UPDATE_COOLDOWN = true, UNIT_SPELLCAST_SUCCEEDED = true } }
    local function Recharge(w)
        if not w.recharge then
            local bar = RES.NewStatusBar(w.pipBox)
            bar:SetFrameLevel(w.pipBox:GetFrameLevel() + 8)
            w.recharge = bar
            local fs = w.over:CreateFontString(nil, "OVERLAY")
            fs:SetFontObject(GameFontHighlightSmall)
            w.rechargeText = fs
        end
        return w.recharge, w.rechargeText
    end
    src.update = function(_, w, s)
        info = Charges()
        local cur = RES.Field(info, "currentCharges", 0)
        if info and Plain(info.maxCharges) and info.maxCharges ~= s.n and info.maxCharges > 0 then
            RES:QueueResolve(0)
        end
        if GUI.is122 then
            -- 12.2: currentCharges has no Quantity tag; while secret the pips
            -- come from the plain flags: all when no recharge runs, none while
            -- the spell itself cools down (past the GCD), else at least one.
            -- The text keeps the exact count.
            -- 71601: now Scalar - can be simplified after in-game test.
            RES:SetPips(w, RES.Fill122(cur, FireBlastFloor(info, s.n)))
        else
            RES:SetPips(w, cur)
        end
        RES.PipText(w, cur, s.n)
        local bar, fs = Recharge(w)
        local db = RES:BarDB(w.key)
        local full = Plain(cur) and cur >= s.n
        local active = info and info.isActive
        if Plain(active) and active == false then full = true end
        if full then
            bar:Hide()
            fs:Hide()
            s.timer = nil
            return
        end
        -- position: on the next pip when the count is plain, else a strip along the bar
        bar:ClearAllPoints()
        local target = Plain(cur) and w.pips[floor(cur) + 1]
        if target then
            bar:SetAllPoints(target.sb)
        else
            bar:SetPoint("BOTTOMLEFT", w.pipBox, "BOTTOMLEFT")
            bar:SetPoint("BOTTOMRIGHT", w.pipBox, "BOTTOMRIGHT")
            bar:SetHeight(max(2, (w.thick or 8) * 0.25))
        end
        bar:SetStatusBarTexture(w.tex or RES:TextureFile(db.texture))
        RES.OrientBar(bar, w.vertical)
        local r, g, b = RES:BaseColor(w.key)
        bar:SetStatusBarColor(r * 0.6, g * 0.6, b * 0.6, db.fillAlpha or 1)
        local dur = C_Spell.GetSpellChargeDuration and Num(C_Spell.GetSpellChargeDuration, SPELL_FIRE_BLAST)
        local D = Enum and Enum.StatusBarTimerDirection
        if dur and bar.SetTimerDuration and pcall(bar.SetTimerDuration, bar, dur, nil, D and D.ElapsedTime) then
            bar:Show()
        else
            bar:Hide()
        end
        s.timer = dur
        if db.rechargeTimer and db.textFormat ~= "none" and dur and dur.GetRemainingDuration then
            CDM:ApplyFont(fs, db.text, max(6, (db.text.size or 11) - 1))
            fs:ClearAllPoints()
            fs:SetPoint("CENTER", target and target.frame or w.pipBox, "CENTER")
            fs:Show()
        else
            fs:Hide()
        end
    end
    src.tick = function(_, w, s)
        local dur, fs = s.timer, w.rechargeText
        if not dur or not fs or not fs:IsShown() then return false end
        local ok = pcall(fs.SetFormattedText, fs, "%.0f", dur:GetRemainingDuration())
        if not ok then fs:SetText("") end
        return true
    end
    return src
end

-------------------------------------------------------------------------------
-- Resolver + geometry hooks
-------------------------------------------------------------------------------
RES.resolvers.extra = function()
    local spec, tr = Spec(), Trackers()
    if spec == SPEC_GUARDIAN and tr.ironfur then
        local ptype = UnitPowerType("player")
        if Plain(ptype) and ptype == P_RAGE then return IronfurSource() end
        return nil
    end
    if spec == SPEC_PROT_WARRIOR and tr.ignorePain then return IgnorePainSource() end
    if spec == SPEC_AUG and tr.ebonMight then
        return SlotSource("ebonmight", "EBON_MIGHT", AURA_EBON_MIGHT, "duration", nil, 20)
    end
    if spec == SPEC_FURY and tr.whirlwind then
        return SlotSource("whirlwind", "WHIRLWIND", AURA_WHIRLWIND, "stacks", 4)
    end
    if spec == SPEC_ARMS and tr.sweeping then
        return SlotSource("sweeping", "SWEEPING_STRIKES", AURA_SWEEPING, "stacks", 18)
    end
    if spec == SPEC_FIRE and tr.fireBlast then return FireBlastSource() end
    return nil
end

RES.PostGeometry.extra = function(w, db)
    local src = RES:Source("extra")
    local inset = RES.BorderInset(w.root, db.border)
    -- Ignore Pain: longer bar inside a clipping box
    w.box:SetClipsChildren(src and src.scaleCap and true or false)
    w.sb:ClearAllPoints()
    if src and src.scaleCap then
        local len = max(1, (w.len or 100) - inset * 2) / src.scaleCap
        if w.vertical then
            w.sb:SetPoint("BOTTOMLEFT", w.box, "BOTTOMLEFT", inset, inset)
            w.sb:SetPoint("BOTTOMRIGHT", w.box, "BOTTOMRIGHT", -inset, inset)
            w.sb:SetHeight(len)
        else
            w.sb:SetPoint("TOPLEFT", w.box, "TOPLEFT", inset, -inset)
            w.sb:SetPoint("BOTTOMLEFT", w.box, "BOTTOMLEFT", inset, inset)
            w.sb:SetWidth(len)
        end
    else
        w.sb:SetPoint("TOPLEFT", w.box, "TOPLEFT", inset, -inset)
        w.sb:SetPoint("BOTTOMRIGHT", w.box, "BOTTOMRIGHT", -inset, inset)
    end
    if src and src.separators then Separators(w, src.separators) else Separators(w, 0) end
    if not (src and (src.id == "ironfur" or src.id == "ignorepain")) then MovingLines(w, {}) end
    if not (src and src.slotSpell) then
        ReleaseSlot(w)
        w.slotSig = nil
    end
    if w.recharge and not (src and src.id == "fireblast") then
        w.recharge:Hide()
        w.rechargeText:Hide()
    end
    if not src then HideLines(w) end
end

RES.PostStyle.extra = function(w)
    -- the slot's look is baked at build time: rebuild after style changes
    w.styleGen = (w.styleGen or 0) + 1
end

function RES:SetupExtras()
    self:Listen("UNIT_SPELLCAST_SUCCEEDED", OnCast)
    self:Listen("PLAYER_REGEN_ENABLED", function()
        -- forget stale Ironfur ticks after leaving combat for a while
        C_Timer.After(15, function()
            if not RES.inCombat then
                local now = GetTime()
                for i = #ironfur.ticks, 1, -1 do
                    if ironfur.ticks[i].expires <= now then table.remove(ironfur.ticks, i) end
                end
            end
        end)
    end)
    GUI:RegisterEvent("PLAYER_DEAD", ironfur, function() wipe(ironfur.ticks) ironfur.goeAt = nil end)
end

CDM.broken = nil
