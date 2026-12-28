-------------------------------------------------------------------------------
-- GravityUI - Client compatibility (Retail / WoW Forever)
--
-- WoW Forever ("camelot") runs the Retail engine with classic content:
-- Interface 16xxx, WOW_PROJECT_CAMELOT, one specialization per class (dual
-- spec through talent groups), character names with a surname instead of a
-- realm, no Mythic+, Delves, Warband bank, Skyriding, Housing ...
--
-- On Retail every wrapper here returns exactly what the code used before.
--
--   GUI.isForever / GUI.isRetail / GUI.game ("retail" | "forever")
--   GUI:ClientSupports(def)        def.clients = { retail = true, forever = false } | def.retailOnly
--   GUI:HasFeature(name)           "mplus", "delves", "warbank", "skyriding", "housing", "vault",
--                                  "extraActionBar", "bloodlust", "battleres", "swingTimer", ...
--   GUI.UNSUPPORTED_TEXT           "Not available in WoW Forever"
--
--   Compat.CharKey()               SavedVariables key of this character
--   Compat.CharName()              display name (Forever: "Name Surname"), realm (nil on Forever)
--   Compat.GetSpecIndex() / GetSpecID() / GetSpecInfo(idx) / GetSpecName()
--   Compat.GetRole()               "TANK" | "HEALER" | "DAMAGER" | nil
--   Compat.GetTalentGroup() / GetNumTalentGroups()
--   Compat.ProfileSpecKey()        key of per-spec profiles (Retail: spec ID, Forever: talent group)
--   Compat.ProfileSpecList()       { { id, name, icon }, ... } for that key
--   Compat.GetGCDSpell()           reference spell of the global cooldown
--   Compat.IsTalentSwapping() / OnTalentSwapDone(fn)   (Forever dual-spec switch guard)
-------------------------------------------------------------------------------
local _, GUI = ...

local C = {}
GUI.Compat = C

local type, pcall, tonumber = type, pcall, tonumber

-------------------------------------------------------------------------------
-- Client detection
-------------------------------------------------------------------------------
local toc = tonumber(GUI.tocVersion) or 0
local camelot = rawget(_G, "WOW_PROJECT_CAMELOT")
GUI.isForever = (toc >= 16000 and toc < 20000)
    or (camelot ~= nil and WOW_PROJECT_ID == camelot) or false
if GUI.isForever then GUI.isRetail = false end
GUI.game = GUI.isForever and "forever" or "retail"

-- Retail 12.2 (PTR, toc 120200 and up). Every change made for 12.2 checks
-- GUI.is122, so live 12.1 and WoW Forever keep running exactly the code they
-- run today. At the 12.2 launch the old paths go and the flag with them.
GUI.is122 = (not GUI.isForever) and toc >= 120200 or false

-- 12.2: Blizzard frames with access restrictions (e.g. the Cooldown Manager
-- items) refuse every call from addon code while their cooldowns / auras are
-- secret. true = our code may call the object's methods right now.
function C.CanAccess(obj)
    if type(obj) ~= "table" then return false end
    local fn = obj.CanBeAccessedInContext
    if type(fn) ~= "function" then return true end      -- (before 12.2: no restrictions)
    local ok, v = pcall(fn, obj)
    if not ok or (issecretvalue and issecretvalue(v)) then return false end
    return v == true
end

-- 12.2: raid target markers. GetRaidTargetIndex is secret for addon code and
-- carries no Quantity tag: SetRaidTargetIconTexture (sprite cell / tex
-- coords) refuses it and SetTexture refuses a secret path. The marker is drawn
-- as an inline texture in a FontString of ours instead (SetFormattedText
-- formats the secret on the C side), centred on the marker texture. The
-- texture stays the box: anchors, size and Show / Hide (mirrored onto the
-- glyph) remain the caller's; its own art is held at alpha 0. Only for our
-- own textures, only called behind GUI.is122.
-- (71601: GetRaidTargetIndex now carries Index and SetSpriteSheetCell asks
-- for Index - SetRaidTargetIconTexture may take it; can be simplified after
-- in-game test)
--   C.SetRaidMarker(tex, index, size)  index: plain or secret (nil clears);
--                                      size: glyph size (nil = follow the
--                                      texture height)
--   C.RaidMarkerOverride               oUF RaidTargetIndicator.Override
do
    local MARKER_FMT = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%d:0|t"
    local glyphs = setmetatable({}, { __mode = "k" })     -- texture -> font string
    local sizes = setmetatable({}, { __mode = "k" })      -- font string -> font size
    local fixed = setmetatable({}, { __mode = "k" })      -- texture -> caller passes the size

    local function PlainSize(v)
        if (issecretvalue and issecretvalue(v)) or type(v) ~= "number" or v <= 0 then return nil end
        return v
    end

    local function SetGlyphSize(fs, size)
        if sizes[fs] == size then return end
        sizes[fs] = size
        fs:SetFont(STANDARD_TEXT_FONT, size, "")
    end

    local function Glyph(tex)
        local fs = glyphs[tex]
        if fs then return fs end
        local layer, sub = tex:GetDrawLayer()
        fs = tex:GetParent():CreateFontString(nil, layer or "OVERLAY")
        if sub then pcall(fs.SetDrawLayer, fs, layer or "OVERLAY", sub) end
        fs:SetPoint("CENTER", tex, "CENTER", 0, 0)
        fs:SetJustifyH("CENTER")
        fs:SetShown(tex:IsShown())
        hooksecurefunc(tex, "Show", function() fs:Show() end)
        hooksecurefunc(tex, "Hide", function() fs:Hide() end)
        hooksecurefunc(tex, "SetShown", function(_, shown) fs:SetShown(shown) end)
        -- re-layouts resize the box: the glyph follows unless sized by the caller
        hooksecurefunc(tex, "SetSize", function(_, _, h)
            h = PlainSize(h)
            if h and not fixed[tex] then SetGlyphSize(fs, h) end
        end)
        hooksecurefunc(tex, "SetHeight", function(_, h)
            h = PlainSize(h)
            if h and not fixed[tex] then SetGlyphSize(fs, h) end
        end)
        tex:SetAlpha(0)
        glyphs[tex] = fs
        return fs
    end

    function C.SetRaidMarker(tex, index, size)
        local fs = Glyph(tex)
        size = PlainSize(size)
        fixed[tex] = size and true or nil
        SetGlyphSize(fs, size or PlainSize(tex:GetHeight()) or 16)
        if type(index) == "nil" then fs:SetText("") return end
        fs:SetFormattedText(MARKER_FMT, index)
    end

    -- oUF's own element update tests the index and hands it to
    -- SetRaidTargetIconTexture, both refused for the secret index on 12.2
    function C.RaidMarkerOverride(frame)
        local el = frame.RaidTargetIndicator
        if not el then return end
        local unit = frame.__unit
        local index
        if unit then index = GetRaidTargetIndex(unit) end
        if type(index) == "nil" then
            el:Hide()
        else
            C.SetRaidMarker(el, index)
            el:Show()
        end
    end
end

GUI.UNSUPPORTED_TEXT = "Not available in WoW Forever"

-------------------------------------------------------------------------------
-- 12.2 (PTR 71601+): secret values carry capabilities (Enum.SecretCapability:
-- Scalar, Index, Format, Toggle, Color, Asset). A setter takes a secret only
-- when it carries the capability the setter asks for:
--   SetValue / SetMinMaxValues / SetDesaturation .. Scalar
--   SetAlphaFromBoolean / Evaluate*FromBoolean ...... Toggle
--   SetAlpha / SetVertexColor / SetTextColor /
--   SetStatusBarColor / SetSwipeColor ............... Color
--   SetTexture / SetAtlas ............................ Asset
--   number formatters (AbbreviateNumbers ...) ........ Format
-- Values read back from our own regions (colors, alphas) carry none.
-- Shared helpers, every caller behind GUI.is122:
--   C.Takes(source, cap, v)   may v go where cap ("Scalar" | "Toggle") is
--                             asked? plain v: true; a secret is tried once per
--                             source (the API it came from) on a hidden bar of
--                             ours (pcall) - a source Blizzard opens in a later
--                             build works again by itself
--   C.StepAlpha(v, from)      alpha 0 below `from`, 1 from it up, for a Scalar
--                             secret (count / duration): a step color curve
--                             answers a color, whose alpha SetAlpha takes
--   C.CountAlpha(count)       StepAlpha(count, 1): show a count from 1 up
--   C.SafeSet(obj, method, ...)  pcall'd setter call, false when refused
-------------------------------------------------------------------------------
if GUI.is122 then
    local probe
    local takes = {}
    function C.Takes(source, cap, v)
        if not (issecretvalue and issecretvalue(v)) then return true end
        local key = tostring(source) .. ":" .. tostring(cap)
        local ok = takes[key]
        if ok == nil then
            if not probe then
                probe = CreateFrame("StatusBar")
                probe:Hide()
            end
            if cap == "Toggle" then
                ok = pcall(probe.SetAlphaFromBoolean, probe, v, 1, 0)
            elseif cap == "Color" then
                ok = pcall(probe.SetAlpha, probe, v)
                probe:SetAlpha(1)
            else
                ok = pcall(probe.SetValue, probe, v)
            end
            takes[key] = ok and true or false
        end
        return ok
    end

    local stepCurves = {}
    function C.StepAlpha(v, from)
        from = from or 1
        local c = stepCurves[from]
        if not c then
            c = C_CurveUtil.CreateColorCurve()
            c:SetType(Enum.LuaCurveType.Step)
            c:AddPoint(0, CreateColor(1, 1, 1, 0))
            c:AddPoint(from, CreateColor(1, 1, 1, 1))
            stepCurves[from] = c
        end
        local ok, col = pcall(c.Evaluate, c, v)
        if not ok or not col then return 1 end
        return col.a
    end
    function C.CountAlpha(count) return C.StepAlpha(count, 1) end

    function C.SafeSet(obj, method, ...)
        local fn = obj and obj[method]
        if type(fn) ~= "function" then return false end
        return pcall(fn, obj, ...)
    end
end

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function Plain(v)
    if v ~= nil and issecretvalue and issecretvalue(v) then return nil end
    return v
end
C.Plain = Plain

local function SafeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f = pcall(fn, ...)
    if ok then return a, b, c, d, e, f end
    return nil
end
C.SafeCall = SafeCall

-------------------------------------------------------------------------------
-- Client gating (modules, skins, sub-features, migrators)
--   def.retailOnly = true            -> off on Forever
--   def.clients = { retail = true }  -> only the listed clients (value true)
-------------------------------------------------------------------------------
function GUI:ClientSupports(def)
    if type(def) ~= "table" then return true end
    if def.retailOnly and self.game ~= "retail" then return false end
    if type(def.clients) == "table" then
        return def.clients[self.game] == true
    end
    return true
end

-- Retail content (Mythic+, Delves, Warband bank, Skyriding, Housing, Great
-- Vault, extra action bar, bloodlust / battle res tracking, pandemic, hero
-- talents, assisted combat, mastery / versatility) does not exist on Forever.
-- On Retail every feature is reported as present (no behavior change there).
-- Forever-only features: "swingTimer".
local FOREVER_ONLY = { swingTimer = true }

function GUI:HasFeature(name)
    if self.isForever then
        if name == "swingTimer" then return rawget(_G, "C_SwingTimer") ~= nil end
        return false
    end
    return not FOREVER_ONLY[name]
end

-------------------------------------------------------------------------------
-- Character key / names
-- Retail: "Name - Realm" (unchanged). Forever: same rule as AceDB-3.0 (so the
-- keys match GravityUI v1): with regional unique names "Name Surname".
-------------------------------------------------------------------------------
local function ForeverUniqueNames()
    local fn = rawget(_G, "RegionalUniqueNamesEnabled")
    return type(fn) == "function" and SafeCall(fn) == true
end

local function ForeverName()
    local fn = rawget(_G, "UnitNameUnmodified") or UnitName
    local name, surname = SafeCall(fn, "player")
    name, surname = Plain(name), Plain(surname)
    if type(name) ~= "string" or name == "" then
        name = Plain(UnitName("player"))
    end
    return name, surname
end

-- WoW Forever surnames on frames / plates. GUI.surnameCtx is set by the
-- Forever module (Modules\Forever\Surnames.lua): { nameplates = true,
-- unitframes = true, party = true, raid = true } - nil on Retail / when off.
-- C.Surname(unit, ctx) -> has, surname (surname may be secret: only for
-- string.format / SetFormattedText). On Retail the second UnitName return
-- is the realm: never used (no surnameCtx there).
GUI.surnameCtx = nil
local issecret = issecretvalue or function() return false end
function C.Surname(unit, ctx)
    local s = GUI.surnameCtx
    if not (s and s[ctx]) or unit == nil then return false end
    local ok, _, sur = pcall(UnitName, unit)
    if not ok then return false end
    if issecret(sur) then return true, sur end
    if type(sur) == "string" and sur ~= "" then return true, sur end
    -- your own surname: UnitNameUnmodified (as the character key reads it)
    if unit == "player" then
        local fn = rawget(_G, "UnitNameUnmodified")
        if type(fn) == "function" then
            local ok2, _, sur2 = pcall(fn, "player")
            if ok2 and not issecret(sur2) and type(sur2) == "string" and sur2 ~= "" then return true, sur2 end
        end
    end
    return false
end
C.ForeverUniqueNames = ForeverUniqueNames

-- surname by (short, plain) character name - for lists that only know names
-- (damage meter). GUI.surnameNames: name -> surname of the group members,
-- filled by the Forever module while ctx is on.
GUI.surnameNames = nil
function C.SurnameByName(name, ctx)
    local s, map = GUI.surnameCtx, GUI.surnameNames
    if not (s and s[ctx] and map) or type(name) ~= "string" or issecret(name) then return nil end
    return map[name]
end

-- UnitSpellTargetName for the castbar target texts. WoW Forever already
-- delivers "Name Surname" for players: with Surnames on and its castbar
-- switch off the name is cut to the first word (players only - NPC names
-- keep their spaces). Secret values pass through unchanged.
function C.SpellTargetName(unit)
    local n = UnitSpellTargetName(unit)
    local s = GUI.surnameCtx
    if not s or s.castbars then return n end
    -- cast on you: your own name (UnitName returns the surname separately);
    -- also covers a secret target name
    if PlayerIsSpellTarget then
        local okM, me = pcall(PlayerIsSpellTarget, unit)
        if okM and not issecret(me) and me == true then
            local okN, own = pcall(UnitName, "player")
            if okN and type(own) == "string" and not issecret(own) and own ~= "" then return own end
        end
    end
    if type(n) ~= "string" then return n end
    if issecret(n) then
        -- secret name (enemy casts): cannot be cut. Find the unit it is cast
        -- at and show that unit's name (UnitName returns the surname apart)
        local isTarget = rawget(_G, "UnitIsSpellTarget")
        if type(isTarget) == "function" then
            local prefix, count = "party", 4
            if IsInRaid() then prefix, count = "raid", 40 end
            for i = 1, count do
                local u = prefix .. i
                local okT, hit = pcall(isTarget, unit, u)
                if okT and not issecret(hit) and hit == true then
                    local okN, nm = pcall(UnitName, u)
                    if okN and type(nm) ~= "nil" then return nm end
                end
            end
        end
        -- else the caster's own target when it is a player (not when both
        -- classes are readable and differ - then it casts at someone else)
        local tu = unit .. "target"
        local okE, ex = pcall(UnitIsPlayer, tu)
        if okE and not issecret(ex) and ex == true then
            local okC, cls = pcall(UnitSpellTargetClass or function() return nil end, unit)
            local okU, _, tcls = pcall(UnitClass, tu)
            local differ = okC and okU and type(cls) == "string" and type(tcls) == "string"
                and not issecret(cls) and not issecret(tcls) and cls ~= tcls
            if not differ then
                local okN, nm = pcall(UnitName, tu)
                if okN and type(nm) ~= "nil" then return nm end
            end
        end
        return n
    end
    local first = n:match("^(%S+)%s")
    if not first then return n end
    -- players only (NPC names keep their spaces): class known, or your name
    local okP, own = pcall(UnitName, "player")
    if okP and type(own) == "string" and not issecret(own) and first == own then return first end
    if not UnitSpellTargetClass then return n end
    local ok, cls = pcall(UnitSpellTargetClass, unit)
    if not ok or type(cls) ~= "string" or issecret(cls) or cls == "" then return n end
    return first
end

function C.CharKey()
    if GUI.isForever and ForeverUniqueNames() then
        local name, surname = ForeverName()
        name = name or "Unknown"
        if type(surname) == "string" and surname ~= "" then
            return name .. " " .. surname
        end
        return name
    end
    local name = UnitName("player")
    local realm = GetRealmName() or ""
    return (name or "Unknown") .. " - " .. realm
end

-- display name + realm of this character (realm nil on Forever: no realms)
function C.CharName()
    if GUI.isForever and ForeverUniqueNames() then
        local name, surname = ForeverName()
        if type(surname) == "string" and surname ~= "" then name = (name or "?") .. " " .. surname end
        return name, nil
    end
    return Plain(UnitName("player")), Plain(GetRealmName())
end

-- stable "realm" of this character: GetRealmName() on Retail; on Forever
-- (no realms, GetRealmName names the current server) the rule set, the
-- same value AceDB-3.0 uses as realm key: "PvE", "PvP", "RP", "RP-PvP", "Hardcore"
function C.RealmName()
    if not (GUI.isForever and ForeverUniqueNames()) then return Plain(GetRealmName()) end
    local GR, E = rawget(_G, "C_GameRules"), rawget(_G, "Enum")
    local R = E and E.GameRule
    local function On(rule)
        return GR and GR.IsGameRuleActive and rule ~= nil and SafeCall(GR.IsGameRuleActive, rule) == true
    end
    if R then
        if On(R.HardcoreRuleset) then return "Hardcore" end
        local rp, pvp = On(R.RPRuleset), On(R.PvPRuleset)
        if rp and pvp then return "RP-PvP" end
        if rp then return "RP" end
        if pvp then return "PvP" end
    end
    return "PvE"
end

-------------------------------------------------------------------------------
-- Specializations / roles / talent groups
-- Forever: C_SpecializationInfo exists, but every class has exactly one
-- (starter) spec; roles come from the group role the player picked.
-------------------------------------------------------------------------------
local function SI() return rawget(_G, "C_SpecializationInfo") end

function C.GetSpecIndex()
    local si = SI()
    local idx = si and SafeCall(si.GetSpecialization)
    if idx == nil then idx = SafeCall(rawget(_G, "GetSpecialization")) end
    idx = tonumber(Plain(idx))
    if idx and idx > 0 then return idx end
    return nil
end

function C.GetSpecInfo(idx, ...)
    if not idx then return nil end
    local si = SI()
    local fn = (si and si.GetSpecializationInfo) or rawget(_G, "GetSpecializationInfo")
    return SafeCall(fn, idx, ...)
end

function C.GetSpecID()
    local idx = C.GetSpecIndex()
    if not idx then return nil end
    local id = tonumber(Plain((C.GetSpecInfo(idx))))
    if id and id > 0 then return id end
    return nil
end

function C.GetSpecName()
    local idx = C.GetSpecIndex()
    if not idx then return nil end
    local _, name = C.GetSpecInfo(idx)
    return Plain(name)
end

local function GroupRole()
    local role = Plain(SafeCall(rawget(_G, "UnitGroupRolesAssigned"), "player"))
    if role == "TANK" or role == "HEALER" or role == "DAMAGER" then return role end
    return nil
end
C.GroupRole = GroupRole

function C.GetRole()
    if GUI.isForever then return GroupRole() end
    local idx = C.GetSpecIndex()
    if not idx then return nil end
    local si = SI()
    local fn = rawget(_G, "GetSpecializationRole") or (si and si.GetSpecializationRole)
    local role = Plain(SafeCall(fn, idx))
    if role == nil then role = Plain(select(5, C.GetSpecInfo(idx))) end
    return role
end

-- active talent group; nil while the client does not know it yet
local function RawTalentGroup()
    local si = SI()
    local g = si and SafeCall(si.GetActiveSpecGroup)
    if g == nil then g = SafeCall(rawget(_G, "GetActiveSpecGroup")) end
    if g == nil then g = SafeCall(rawget(_G, "GetActiveTalentGroup")) end
    g = tonumber(Plain(g))
    if g and g > 0 then return g end
    return nil
end

function C.GetTalentGroup()
    return RawTalentGroup() or 1
end

function C.GetNumTalentGroups()
    local n = SafeCall(rawget(_G, "GetNumSpecGroups"))
    if n == nil then n = SafeCall(rawget(_G, "GetNumTalentGroups")) end
    n = tonumber(Plain(n))
    if n and n > 0 then return n end
    return 1
end

local function TalentGroupName(i)
    if i == 1 then return rawget(_G, "TALENT_SPEC_PRIMARY") or "Primary Talents" end
    if i == 2 then return rawget(_G, "TALENT_SPEC_SECONDARY") or "Secondary Talents" end
    return "Talent Group " .. i
end
C.TalentGroupName = TalentGroupName

-- Key of per-spec profiles: spec ID on Retail, talent group (1 / 2) on
-- Forever (spec IDs and talent groups never collide). nil = not known yet.
function C.ProfileSpecKey()
    if GUI.isForever then return RawTalentGroup() end
    return C.GetSpecID()
end

-- the choices for that key (Forever: both talent groups, even before dual
-- spec is learned, so they can be set up in advance)
function C.ProfileSpecList()
    local out = {}
    if GUI.isForever then
        for i = 1, math.max(2, C.GetNumTalentGroups()) do
            out[#out + 1] = { id = i, name = TalentGroupName(i) }
        end
        return out
    end
    local n = tonumber(Plain(SafeCall(rawget(_G, "GetNumSpecializations")))) or 0
    for i = 1, n do
        local id, name, _, icon = C.GetSpecInfo(i)
        id = tonumber(Plain(id))
        if id and id > 0 then out[#out + 1] = { id = id, name = Plain(name) or ("Spec " .. i), icon = Plain(icon) } end
    end
    return out
end

-------------------------------------------------------------------------------
-- Global cooldown reference spell
-- Retail: 61304. Forever reports nothing on 61304; the first candidate the
-- client knows is used (checked through C_Spell.GetSpellInfo).
-------------------------------------------------------------------------------
local GCD_RETAIL = 61304
local GCD_FOREVER = { 29515, 1283885, 61304 }
local gcdSpell

function C.GetGCDSpell()
    if not GUI.isForever then return GCD_RETAIL end
    if gcdSpell then return gcdSpell end
    local CS = rawget(_G, "C_Spell")
    if CS and CS.GetSpellInfo then
        for _, id in ipairs(GCD_FOREVER) do
            local info = SafeCall(CS.GetSpellInfo, id)
            if info then
                gcdSpell = id
                return id
            end
        end
    end
    return GCD_FOREVER[1]   -- not cached: the spell data may still be loading
end

-------------------------------------------------------------------------------
-- Forever dual-spec switch guard. The client rebuilds action slots, spells
-- and forms during the switch; heavy queries in that window crashed it.
-- Retail: never "swapping".
-------------------------------------------------------------------------------
do
    local swapping, token = false, 0
    local done = {}

    function C.IsTalentSwapping() return swapping end

    function C.OnTalentSwapDone(fn)
        if type(fn) == "function" then done[#done + 1] = fn end
    end

    if GUI.isForever then
        local function Finish(my)
            if my ~= token then return end
            swapping = false
            for _, fn in ipairs(done) do
                local ok, err = pcall(fn)
                if not ok then geterrorhandler()(err) end
            end
        end
        local function Begin(settle)
            swapping = true
            token = token + 1
            local my = token
            C_Timer.After(settle, function() Finish(my) end)
        end
        local DUAL_SPEC_SPELLS = { [63644] = true, [63645] = true }
        -- the API calls the talent UI uses to switch groups (whichever exist):
        -- the window opens before the first slot event of the switch
        local function HookSwitch(tbl, name)
            if type(tbl) == "table" and type(tbl[name]) == "function" then
                pcall(hooksecurefunc, tbl, name, function() Begin(10) end)
            end
        end
        HookSwitch(_G, "SetActiveTalentGroup")
        HookSwitch(_G, "SetActiveSpecGroup")
        HookSwitch(rawget(_G, "C_SpecializationInfo"), "SetActiveSpecGroup")
        HookSwitch(rawget(_G, "C_SpecializationInfo"), "SetActiveTalentGroup")
        HookSwitch(rawget(_G, "C_Talent"), "SetActiveTalentGroup")
        local f = CreateFrame("Frame")
        pcall(f.RegisterEvent, f, "ACTIVE_TALENT_GROUP_CHANGED")
        for _, e in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
            pcall(f.RegisterUnitEvent, f, e, "player")
        end
        f:SetScript("OnEvent", function(_, event, _, _, spellID)
            if event == "ACTIVE_TALENT_GROUP_CHANGED" then
                Begin(1.5)
                return
            end
            spellID = Plain(spellID)
            if spellID and DUAL_SPEC_SPELLS[spellID] then
                if event == "UNIT_SPELLCAST_START" then
                    Begin(15)
                elseif swapping then
                    Begin(2)
                end
            end
        end)
    end
end
