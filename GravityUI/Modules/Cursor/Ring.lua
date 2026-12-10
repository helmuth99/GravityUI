-------------------------------------------------------------------------------
-- GravityUI - Cursor & Crosshair: everything on the cursor
--   ring + reticle, GCD swipe over the ring, cast / channel progress ring,
--   taunt and dispel cooldown numbers next to the cursor.
-- One root frame follows the cursor (C.Track); every element is anchored to
-- it, so there is exactly one SetPoint per moving frame.
-------------------------------------------------------------------------------
local _, GUI = ...
local C = GUI:GetModule("Cursor")
local DB, Plain, Track = C.DB, C.Plain, C.Track

local pcall, GetTime = pcall, GetTime

-- GCD reference spell (Retail 61304; Forever probed by Compat at runtime)
local function GCDSpell() return GUI.Compat.GetGCDSpell() end
local GCD_WINDOW = 1.7          -- longest possible GCD + margin

-- taunts (tank specs only) and dispels, first known spell wins
local TAUNTS = { 355, 62124, 56222, 6795, 115546, 185245 }
local DISPELS = {
    115450, 4987, 527, 360823, 88423, 77130,          -- healer dispels
    213634, 218164, 213644, 2782, 475, 365585, 51886, -- dps / tank dispels
}
local PET_DISPELS = { 89808 }   -- Singe Magic (imp)

local R = C:Part("ring", {})
local root, ringTex, reticle, gcd, castHolder, castTrack, cast
local offX, offY = 0, 0
local wanted = false
local previewUntil = 0

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local function NewCooldown(parent)
    local cd = CreateFrame("Cooldown", nil, parent, "CooldownFrameTemplate")
    cd:EnableMouse(false)
    cd:SetDrawEdge(false)
    if cd.SetDrawBling then cd:SetDrawBling(false) end
    -- the ring texture's own alpha shapes the swipe; the stencil edge would
    -- only add jagged steps at cursor sizes
    if cd.SetUseCircularEdge then cd:SetUseCircularEdge(false) end
    return cd
end

local function Build()
    if root then return end
    root = CreateFrame("Frame", "GravityUI_Cursor", UIParent)
    root:SetFrameStrata("TOOLTIP")
    root:SetFrameLevel(60)
    root:SetSize(1, 1)
    root:EnableMouse(false)
    root:Hide()

    ringTex = root:CreateTexture(nil, "ARTWORK")
    ringTex:SetPoint("CENTER")

    gcd = NewCooldown(root)
    gcd:SetPoint("CENTER")
    gcd:SetFrameLevel(root:GetFrameLevel() + 2)
    gcd:SetDrawSwipe(true)
    gcd:SetHideCountdownNumbers(true)

    castHolder = CreateFrame("Frame", nil, root)
    castHolder:SetPoint("CENTER")
    castHolder:SetFrameLevel(root:GetFrameLevel() + 1)
    castHolder:Hide()
    castTrack = castHolder:CreateTexture(nil, "BACKGROUND")
    castTrack:SetAllPoints()
    cast = NewCooldown(castHolder)
    cast:SetAllPoints()
    cast:SetDrawSwipe(true)
    cast:SetHideCountdownNumbers(true)

    local top = CreateFrame("Frame", nil, root)
    top:SetAllPoints()
    top:SetFrameLevel(root:GetFrameLevel() + 4)
    reticle = top:CreateTexture(nil, "OVERLAY")
    reticle:SetPoint("CENTER")
end

-------------------------------------------------------------------------------
-- Following the cursor
-------------------------------------------------------------------------------
local function Follow(x, y, moved)
    if moved then root:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x + offX, y + offY) end
    return false
end

local function AnyElement(db)
    return db.ring.enabled or db.gcd.enabled or db.cast.enabled or db.taunt.enabled or db.dispel.enabled
end

local function Wanted(db)
    if previewUntil > GetTime() then return true end
    if not AnyElement(db) then return false end
    if db.hideMounted and C.mounted then return false end
    return C:ShowMode(db.show)
end

local function Alpha(db)
    if previewUntil > GetTime() then return 1 end
    local steer = Track.steering
    if db.mouselook == "hide" and steer then return 0 end
    if db.mouselook == "only" and not steer then return 0 end
    return C.inCombat and (db.alphaCombat or 1) or (db.alphaIdle or 1)
end

-------------------------------------------------------------------------------
-- GCD swipe
-------------------------------------------------------------------------------
local gcdActive = false
local gcdCheckAt, gcdCheckQueued = 0, false   -- one pending fallback check, pushed by every arm

local function RingFade(on)
    local db = DB()
    ringTex:SetAlpha(on and db.gcd.enabled and (1 - (db.gcd.fadeRing or 0)) or 1)
end

local function GCDIdle()
    gcdActive = false
    gcd:Clear()
    RingFade(false)
end

local function OnGCDDone()
    if gcdActive then
        gcdActive = false
        RingFade(false)
    end
end

-- true / false when known, nil while the game only answers with secrets
local function ReadGCD()
    if not (C_Spell and C_Spell.GetSpellCooldown) then return false end
    local ok, info = pcall(C_Spell.GetSpellCooldown, GCDSpell())
    if not ok or type(info) ~= "table" then return false end
    local active = Plain(info.isActive)
    if active == nil then
        local d = Plain(info.duration)
        if type(d) == "number" then active = d > 0 end
    end
    return active, info
end

-- fallback end of the GCD swipe, GCD_WINDOW after the last arm
local function GCDCheck()
    gcdCheckQueued = false
    local left = gcdCheckAt - GetTime()
    if left > 0.01 then
        gcdCheckQueued = true
        C_Timer.After(left, GCDCheck)
        return
    end
    if gcdActive and ReadGCD() ~= true then GCDIdle() end
end

local function ArmGCD(hard)
    if not gcd or not DB().gcd.enabled then return end
    local active, info = ReadGCD()
    if active == false then
        if gcdActive then GCDIdle() end
        return
    end
    -- a secret answer from a plain cooldown event only refreshes a running GCD
    if active == nil and not hard and not gcdActive then return end
    local armed = false
    if C_Spell.GetSpellCooldownDuration then
        local ok, dur = pcall(C_Spell.GetSpellCooldownDuration, GCDSpell())
        if ok and dur then armed = pcall(gcd.SetCooldownFromDurationObject, gcd, dur, false) end
    end
    if not armed and info then
        local s, d = Plain(info.startTime), Plain(info.duration)
        if type(s) == "number" and type(d) == "number" and d > 0 then
            gcd:SetCooldown(s, d)
            armed = true
        end
    end
    if not armed then return end
    gcdActive = true
    RingFade(true)
    gcdCheckAt = GetTime() + GCD_WINDOW
    if not gcdCheckQueued then
        gcdCheckQueued = true
        C_Timer.After(GCD_WINDOW, GCDCheck)
    end
end

local GCDEv = {}
-- every cooldown / cast event of a burst: one ArmGCD next frame (hoisted
-- callback + pending flag); any cast start in the burst makes it a hard arm
local gcdPending, gcdHard = false, false
local function GCDFlush()
    gcdPending = false
    local hard = gcdHard
    gcdHard = false
    if wanted then ArmGCD(hard) end
end
local function QueueGCD(hard)
    if hard then gcdHard = true end
    if gcdPending then return end
    gcdPending = true
    C_Timer.After(0, GCDFlush)
end
local function GCDSoft() QueueGCD(false) end
local function GCDHard() QueueGCD(true) end
local function GCDStop()
    if gcdActive and ReadGCD() == false then GCDIdle() end
end

local function GCDEvents(on)
    if on then
        GUI:RegisterEvent("SPELL_UPDATE_COOLDOWN", GCDEv, GCDSoft)
        GUI:RegisterUnitEvent("UNIT_SPELLCAST_START", GCDEv, GCDHard, "player")
        GUI:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", GCDEv, GCDHard, "player")
        GUI:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", GCDEv, GCDHard, "player")
        GUI:RegisterUnitEvent("UNIT_SPELLCAST_STOP", GCDEv, GCDStop, "player")
        GUI:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", GCDEv, GCDStop, "player")
        GUI:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", GCDEv, GCDStop, "player")
    else
        GUI:UnregisterEvent("SPELL_UPDATE_COOLDOWN", GCDEv)
        for _, ev in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_SUCCEEDED",
            "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
            GUI:UnregisterUnitEvent(ev, GCDEv)
        end
    end
end

-------------------------------------------------------------------------------
-- Cast / channel progress
-------------------------------------------------------------------------------
local castMode          -- "cast" | "channel" | "empower" | nil
local castPreview = false

local function CastDuration(mode)
    if mode == "channel" then return UnitChannelDuration and UnitChannelDuration("player") end
    if mode == "empower" then
        if UnitEmpoweredChannelDuration then return UnitEmpoweredChannelDuration("player", true) end
        return UnitChannelDuration and UnitChannelDuration("player")
    end
    return UnitCastingDuration and UnitCastingDuration("player")
end

local function CastStop()
    castMode = nil
    castPreview = false
    if cast then
        cast:Clear()
        castHolder:Hide()
    end
end

local function CastStart(mode)
    local db = DB().cast
    if not (cast and db.enabled) then return end
    if mode ~= "cast" and not db.channels then
        CastStop()
        return
    end
    local armed = false
    local ok, dur = pcall(CastDuration, mode)
    if ok and dur then armed = pcall(cast.SetCooldownFromDurationObject, cast, dur, false) end
    if not armed then
        -- fallback: plain start / end times (the player's own cast)
        local fn = (mode == "cast") and UnitCastingInfo or UnitChannelInfo
        if fn then
            local _, _, _, s, e = fn("player")
            s, e = Plain(s), Plain(e)
            if type(s) == "number" and type(e) == "number" and e > s then
                cast:SetCooldown(s / 1000, (e - s) / 1000)
                armed = true
            end
        end
    end
    if not armed then return end
    castMode = mode
    castPreview = false
    -- casts fill up, channels drain (the option flips both)
    local fill = (mode == "cast")
    if db.reverse then fill = not fill end
    cast:SetReverse(fill)
    castHolder:Show()
end

-- nil = nothing, "cast" / "channel"; secret answers count as "still casting"
local function Casting()
    local c = UnitCastingInfo and UnitCastingInfo("player")
    if (issecretvalue and issecretvalue(c)) or c ~= nil then return "cast" end
    local ch = UnitChannelInfo and UnitChannelInfo("player")
    if (issecretvalue and issecretvalue(ch)) or ch ~= nil then return "channel" end
    return nil
end

local CastEv = {}
local CAST_EVENTS = {
    UNIT_SPELLCAST_START = "cast", UNIT_SPELLCAST_DELAYED = "cast",
    UNIT_SPELLCAST_CHANNEL_START = "channel", UNIT_SPELLCAST_CHANNEL_UPDATE = "channel",
    UNIT_SPELLCAST_EMPOWER_START = "empower", UNIT_SPELLCAST_EMPOWER_UPDATE = "empower",
    UNIT_SPELLCAST_STOP = false, UNIT_SPELLCAST_FAILED = false, UNIT_SPELLCAST_INTERRUPTED = false,
    UNIT_SPELLCAST_CHANNEL_STOP = false, UNIT_SPELLCAST_EMPOWER_STOP = false,
}

local function OnCastEvent(_, event)
    local mode = CAST_EVENTS[event]
    if mode then
        CastStart(mode)
        return
    end
    if castPreview then return end
    -- a failed press of another spell must not end the running cast
    local still = Casting()
    if not still then
        CastStop()
    elseif castMode and still ~= castMode and castMode ~= "empower" then
        CastStart(still)
    end
end

local function CastEvents(on)
    for ev in pairs(CAST_EVENTS) do
        if on then
            pcall(GUI.RegisterUnitEvent, GUI, ev, CastEv, OnCastEvent, "player")
        else
            pcall(GUI.UnregisterUnitEvent, GUI, ev, CastEv)
        end
    end
end

-------------------------------------------------------------------------------
-- Taunt / dispel cooldown numbers
-------------------------------------------------------------------------------
local texts = {}    -- kind -> { frame, cd, fs, spell, previewUntil }

local function Known(id, pet)
    if pet then
        if C_SpellBook and C_SpellBook.IsSpellInSpellBook and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet then
            local ok, r = pcall(C_SpellBook.IsSpellInSpellBook, id, Enum.SpellBookSpellBank.Pet)
            if ok and Plain(r) then return true end
        end
        return false
    end
    if IsPlayerSpell then
        local ok, r = pcall(IsPlayerSpell, id)
        if ok and Plain(r) then return true end
    end
    if C_SpellBook and C_SpellBook.IsSpellInSpellBook then
        local ok, r = pcall(C_SpellBook.IsSpellInSpellBook, id)
        if ok and Plain(r) then return true end
    end
    return false
end

local function SpecRole()
    -- Forever: one spec per class, the role is the group role; solo (no
    -- role assigned) counts as tank so warriors / druids keep their taunt
    if GUI.isForever then return GUI.Compat.GetRole() or "TANK" end
    local CSI = C_SpecializationInfo
    local getSpec = (CSI and CSI.GetSpecialization) or rawget(_G, "GetSpecialization")
    local getInfo = (CSI and CSI.GetSpecializationInfo) or rawget(_G, "GetSpecializationInfo")
    if not (getSpec and getInfo) then return nil end
    local spec = getSpec()
    if not spec then return nil end
    local _, _, _, _, role = getInfo(spec)
    return role
end

local function FindSpell(kind)
    if kind == "taunt" then
        if SpecRole() ~= "TANK" then return nil end
        for _, id in ipairs(TAUNTS) do if Known(id) then return id end end
        return nil
    end
    for _, id in ipairs(DISPELS) do if Known(id) then return id end end
    for _, id in ipairs(PET_DISPELS) do if Known(id, true) then return id end end
    return nil
end

local function TextObj(kind)
    local t = texts[kind]
    if t then return t end
    local f = CreateFrame("Frame", nil, root)
    f:SetSize(48, 24)
    f:SetFrameLevel(root:GetFrameLevel() + 5)
    local cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    cd:SetAllPoints()
    cd:EnableMouse(false)
    cd:SetDrawSwipe(false)
    cd:SetDrawEdge(false)
    if cd.SetDrawBling then cd:SetDrawBling(false) end
    cd:SetHideCountdownNumbers(false)
    local fs = cd.GetCountdownFontString and cd:GetCountdownFontString()
    if not fs then
        for _, region in ipairs({ cd:GetRegions() }) do
            if region.GetObjectType and region:GetObjectType() == "FontString" then fs = region break end
        end
    end
    t = { frame = f, cd = cd, fs = fs, previewUntil = 0 }
    texts[kind] = t
    return t
end

local function StyleText(kind)
    local t = texts[kind]
    if not t then return end
    local db = DB()[kind]
    t.frame:ClearAllPoints()
    t.frame:SetPoint("CENTER", root, "CENTER", db.x or 0, db.y or 0)
    if t.fs then
        GUI.Theme:ApplyFont(t.fs, db.size or 18, "OUTLINE")
        t.fs:SetTextColor(C.Color(db.colorMode, db.color))
    end
end

-- the plain cooldown state last armed (t.sOk + t.sA/sG/sS/sD); a changed or
-- secret state re-arms
local function UpdateText(kind, force)
    local t = texts[kind]
    if not t or t.previewUntil > GetTime() then return end
    local id = t.spell
    if not id then
        t.sOk = nil
        t.cd:Clear()
        t.frame:Hide()
        return
    end
    local onGCD, inactive = false, false
    local plain, a, g, s, d = false
    if C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, id)
        if ok and type(info) == "table" then
            onGCD = Plain(info.isOnGCD) == true
            inactive = Plain(info.isActive) == false
            a, g, s, d = info.isActive, info.isOnGCD, info.startTime, info.duration
            plain = not (issecretvalue and (issecretvalue(a) or issecretvalue(g) or issecretvalue(s) or issecretvalue(d)))
        end
    end
    -- unchanged plain state: the armed cooldown is still right
    if plain and not force and t.sOk and t.sA == a and t.sG == g and t.sS == s and t.sD == d then return end
    if plain then
        t.sOk, t.sA, t.sG, t.sS, t.sD = true, a, g, s, d
    else
        t.sOk = nil
    end
    if onGCD or inactive then
        t.cd:Clear()
    else
        local ok, dur = pcall(C_Spell.GetSpellCooldownDuration, id)
        if not (ok and dur and pcall(t.cd.SetCooldownFromDurationObject, t.cd, dur, false)) then t.cd:Clear() end
    end
    t.frame:Show()
end

local TextEv = {}
local function ScanTexts()
    for kind, t in pairs(texts) do
        t.spell = DB()[kind].enabled and FindSpell(kind) or nil
        UpdateText(kind, true)
    end
end

-- SPELL_UPDATE_COOLDOWN bursts: one text pass next frame
local textPending = false
local function TextFlush()
    textPending = false
    if not wanted then return end
    for kind in pairs(texts) do UpdateText(kind) end
end
local function QueueTexts()
    if textPending then return end
    textPending = true
    C_Timer.After(0, TextFlush)
end

local function TextEvents(on)
    if on then
        GUI:RegisterEvent("SPELL_UPDATE_COOLDOWN", TextEv, QueueTexts)
        local pending = false
        local function Rescan()
            if pending then return end
            -- Forever: no spell queries during a dual spec switch (re-run after)
            if GUI.Compat.IsTalentSwapping() then return end
            pending = true
            C_Timer.After(0.25, function()
                pending = false
                if C:IsEnabled() then ScanTexts() end
            end)
        end
        GUI:RegisterEvent("SPELLS_CHANGED", TextEv, Rescan)
        GUI:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED", TextEv, Rescan)
        GUI:RegisterUnitEvent("UNIT_PET", TextEv, Rescan, "player")
    else
        for _, ev in ipairs({ "SPELL_UPDATE_COOLDOWN", "SPELLS_CHANGED", "PLAYER_SPECIALIZATION_CHANGED" }) do
            GUI:UnregisterEvent(ev, TextEv)
        end
        GUI:UnregisterUnitEvent("UNIT_PET", TextEv)
    end
end

if GUI.isForever then
    GUI.Compat.OnTalentSwapDone(function()
        if C:IsEnabled() and wanted then ScanTexts() end
    end)
end

-------------------------------------------------------------------------------
-- Apply / visibility
-------------------------------------------------------------------------------
local function Style()
    local db = DB()
    offX, offY = db.offsetX or 0, db.offsetY or 0

    -- ring + reticle
    local rdb = db.ring
    local rr, rg, rb = C.Color(rdb.colorMode, rdb.color)
    local size = rdb.size or 20
    local ringPath = C.RingTexture(rdb.style)
    ringTex:SetTexture(ringPath)
    ringTex:SetSize(size, size)
    ringTex:SetVertexColor(rr, rg, rb, 1)
    ringTex:SetShown(rdb.enabled and true or false)
    local rpath = C.TEX.reticle[rdb.reticle]
    if rdb.enabled and rpath then
        reticle:SetTexture(rpath)
        local rs = rdb.reticleSize or 10
        reticle:SetSize(rs, rs)
        reticle:SetVertexColor(rr, rg, rb, 1)
        reticle:Show()
    else
        reticle:Hide()
    end

    -- GCD: swipe in the ring's shape and size
    local g = db.gcd
    gcd:SetSize(size, size)
    gcd:SetSwipeTexture(ringPath)
    local gr, gg, gb
    if g.colorMode == "ring" then gr, gg, gb = rr, rg, rb else gr, gg, gb = C.Color(g.colorMode, g.color) end
    gcd:SetSwipeColor(gr, gg, gb, g.alpha or 1)
    gcd:SetReverse(g.reverse and true or false)
    gcd:SetShown(g.enabled and true or false)
    if not g.enabled and gcdActive then GCDIdle() end
    RingFade(gcdActive)

    -- cast ring
    local cdb = db.cast
    local cs = cdb.size or 34
    local castPath = C.RingTexture(cdb.style)
    local cr, cg, cb = C.Color(cdb.colorMode, cdb.color)
    castHolder:SetSize(cs, cs)
    castTrack:SetTexture(castPath)
    castTrack:SetVertexColor(cr, cg, cb, cdb.track or 0)
    cast:SetSwipeTexture(castPath)
    cast:SetSwipeColor(cr, cg, cb, cdb.alpha or 1)
    if not cdb.enabled then CastStop() end

    for kind in pairs(texts) do StyleText(kind) end
end

function R:State()
    if not root then return end
    local db = DB()
    local want = wanted and Wanted(db)
    if want then
        if not root:IsShown() then
            root:Show()
            Track:Kick()
        end
        local a = Alpha(db)
        root:SetAlpha(a)
        if not Track:Has("ring") then Track:Add("ring", Follow) end
        -- every frame while the ring is seen, so it reacts to the first pixel
        Track:SetIdleRate(a > 0 and 0 or 1 / 30)
    else
        root:Hide()
        Track:Remove("ring")
        Track:SetIdleRate(1 / 30)
    end
    Track:WantSteer("ring", want and db.mouselook ~= "show" and previewUntil <= GetTime())
end

function R:Apply(active)
    local db = DB()
    wanted = active and AnyElement(db) and true or false
    if not wanted then
        GCDEvents(false)
        CastEvents(false)
        TextEvents(false)
        CastStop()
        if root then
            if gcdActive then GCDIdle() end
            for _, t in pairs(texts) do
                t.sOk = nil
                t.cd:Clear()
                t.frame:Hide()
            end
            root:Hide()
        end
        Track:Remove("ring")
        Track:WantSteer("ring", false)
        Track:SetIdleRate(1 / 30)
        return
    end
    Build()
    if not gcd:GetScript("OnCooldownDone") then gcd:SetScript("OnCooldownDone", OnGCDDone) end
    -- cooldown texts are created only once one of them is switched on
    for _, kind in ipairs({ "taunt", "dispel" }) do
        if db[kind].enabled then TextObj(kind) end
        if texts[kind] and not db[kind].enabled then
            texts[kind].sOk = nil
            texts[kind].cd:Clear()
            texts[kind].frame:Hide()
        end
    end
    Style()
    GCDEvents(db.gcd.enabled)
    CastEvents(db.cast.enabled)
    TextEvents(db.taunt.enabled or db.dispel.enabled)
    ScanTexts()
    if db.gcd.enabled then ArmGCD(false) end
    if db.cast.enabled and not castPreview then
        local now = Casting()
        if now then CastStart(now) end
    end
    Track:Kick()
    self:State()
end

-------------------------------------------------------------------------------
-- Previews (options buttons)
-------------------------------------------------------------------------------
local function HoldPreview(seconds)
    previewUntil = math.max(previewUntil, GetTime() + seconds)
    R:State()
    C_Timer.After(seconds + 0.05, function()
        if previewUntil <= GetTime() and C:IsEnabled() then R:State() end
    end)
end

-- kind: "taunt" | "dispel"
function C:PreviewText(kind)
    if not self:IsEnabled() or not DB()[kind].enabled or not root then return end
    local t = TextObj(kind)
    StyleText(kind)
    t.previewUntil = GetTime() + 8
    t.cd:SetCooldown(GetTime(), 8)
    t.frame:Show()
    HoldPreview(8)
    C_Timer.After(8.05, function()
        if t.previewUntil <= GetTime() then
            t.cd:Clear()
            if C:IsEnabled() then UpdateText(kind, true) end
        end
    end)
end

function C:PreviewCast()
    if not self:IsEnabled() or not DB().cast.enabled or not cast then return end
    local db = DB().cast
    cast:SetCooldown(GetTime(), 2.5)
    cast:SetReverse(not db.reverse)
    castMode, castPreview = "cast", true
    castHolder:Show()
    HoldPreview(2.6)
    C_Timer.After(2.6, function()
        if castPreview then CastStop() end
    end)
end
