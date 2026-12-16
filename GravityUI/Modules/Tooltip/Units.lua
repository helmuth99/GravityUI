-------------------------------------------------------------------------------
-- GravityUI - Tooltip: units (players + NPCs)
--
-- Runs in the Unit post-call (mouseover in the world, unit frames, nameplates
-- - every unit tooltip, including SetWorldCursor ones that never call
-- SetUnit). Order: resolve unit -> name -> guild -> level / class -> faction
-- -> extra lines (realm, mount, target, item level, M+ rating).
--
-- Midnight 12.x
--   * Every API answer is checked with issecretvalue; secret answers are
--     treated as "unknown". Line texts are only rewritten when they are plain;
--     a secret line keeps Blizzard's text (it may still be recolored when it
--     can be identified without reading it, e.g. the name line).
--   * Names / titles go through SetFormattedText (secret-safe), never through
--     string operations of our own.
--   * Inspect (item level, spec of others): NotifyInspect only out of combat,
--     with CanInspect, while no Inspect window is open, at most one request
--     per 1.5 s, cached per GUID (10 min). The tooltip is never re-set from
--     our code (a tainted SetUnit would rebuild it with secret data); late
--     results are appended to the visible tooltip with AddLine.
--   * Mount: helpful auras of the player; aura data of other units can be
--     secret (instances / combat) - then no mount line is shown.
-------------------------------------------------------------------------------
local _, GUI = ...
local TT = GUI:GetModule("Tooltip")
if not TT then return end

local U = GUI.Utils
local issecretvalue = issecretvalue or function() return false end
local pcall, type, tostring, min = pcall, type, tostring, math.min
local GetTime = GetTime

local PlainString, PlainNumber, PlainBool, Call = TT.PlainString, TT.PlainNumber, TT.PlainBool, TT.Call
local Line, PlainText, Colorize = TT.Line, TT.PlainText, TT.Colorize

local Units = {}
TT.Units = Units

local LEVEL_WORD = (type(LEVEL) == "string" and LEVEL ~= "") and LEVEL or "Level"
local PLAYER_WORD = (type(PLAYER) == "string" and PLAYER ~= "") and PLAYER or "Player"
local READY_ICON = "|TInterface\\RaidFrame\\ReadyCheck-Ready:0|t"
local NOTREADY_ICON = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:0|t"

local function Escape(s) return (s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")) end

local function IsSecretText(fs)
    if not fs then return false end
    local ok, t = pcall(fs.GetText, fs)
    return ok and issecretvalue(t)
end

-- field of a table handed over by Blizzard (nil when secret)
local function Field(t, k)
    if t == nil or issecretvalue(t) or type(t) ~= "table" then return nil end
    local v = t[k]
    if issecretvalue(v) then return nil end
    return v
end
TT.Field = Field

-- "Label: value" line; a secret value (e.g. a target name) is never put into
-- a string of our own: an empty line is added and the value only travels
-- through SetFormattedText of that line
local function InfoLine(tt, label, value, hex)
    if issecretvalue(value) then
        if not pcall(tt.AddLine, tt, " ") then return end
        local fs = Line(tt, TT.NumLines(tt))
        if fs then pcall(fs.SetFormattedText, fs, "|cffaaaaaa%s:|r |cff%s%s|r", label, hex or "ffffff", value) end
        return
    end
    pcall(tt.AddLine, tt, ("|cffaaaaaa%s:|r |cff%s%s|r"):format(label, hex or "ffffff", value))
end
Units.InfoLine = InfoLine

-------------------------------------------------------------------------------
-- Unit + info
-------------------------------------------------------------------------------
function Units:Resolve(tt, data)
    local _, unit, guid = Call(tt.GetUnit, tt)
    unit, guid = PlainString(unit), PlainString(guid)
    if not guid then guid = PlainString(Field(data, "guid")) end
    if unit and not PlainBool(Call(UnitExists, unit)) then unit = nil end
    if not unit and guid and UnitTokenFromGUID then
        unit = PlainString(Call(UnitTokenFromGUID, guid))
    end
    return unit, guid
end

function Units:Info(unit, guid)
    local i = {}
    if unit then
        i.isPlayer = PlainBool(Call(UnitIsPlayer, unit))
        local lc, ct = Call(UnitClass, unit)
        i.localClass, i.class = PlainString(lc), PlainString(ct)
        i.level = PlainNumber(Call(UnitLevel, unit))
        i.effLevel = UnitEffectiveLevel and PlainNumber(Call(UnitEffectiveLevel, unit)) or i.level
        i.race = PlainString((Call(UnitRace, unit)))
        i.reaction = PlainNumber(Call(UnitReaction, unit, "player"))
        i.tapped = PlainBool(Call(UnitIsTapDenied, unit))
        i.isSelf = PlainBool(Call(UnitIsUnit, unit, "player"))
    end
    -- the GUID path also works when the token is missing or restricted;
    -- player GUIDs only (a pet must never get its owner's class)
    if not i.class and guid and guid:find("^Player%-") and GetPlayerInfoByGUID then
        local lc, ct, _, race = Call(GetPlayerInfoByGUID, guid)
        if PlainString(ct) then
            i.class, i.localClass, i.isPlayer = ct, PlainString(lc), true
            i.race = i.race or PlainString(race)
        end
    end
    -- NPCs can carry a class token (training dummies): class only for players
    if not i.isPlayer then i.class, i.localClass = nil, nil end
    return i
end

function Units.ReactionColor(reaction)
    local key = (reaction <= 2 and "hostile") or (reaction == 3 and "unfriendly") or (reaction == 4 and "neutral") or "friendly"
    return GUI.Colors:Get("reaction", key)
end

-- class (players), tapped / reaction (NPCs); v1 fallback by friend / enemy
function Units:UnitColor(i, unit)
    if i.isPlayer and i.class then return U.ClassColor(i.class) end
    if i.tapped then
        local r, g, b = GUI.Colors:Get("misc", "tapped")
        if r then return r, g, b end
    end
    if i.reaction then
        local r, g, b = Units.ReactionColor(i.reaction)
        if r then return r, g, b end
    end
    if unit then
        if PlainBool(Call(UnitIsFriend, "player", unit)) then return 0.0, 0.8, 0.0 end
        if PlainBool(Call(UnitIsEnemy, "player", unit)) then return 0.9, 0.2, 0.2 end
    end
    return 1.0, 0.8, 0.0
end

-------------------------------------------------------------------------------
-- Name line
-------------------------------------------------------------------------------
function Units:NameLine(tt, i, unit, r, g, b)
    local db = TT:DB()
    local fs = Line(tt, 1)
    if not fs then return end
    if i.isPlayer then
        if unit then
            local base
            if db.showTitles then
                base = Call(UnitPVPName, unit)
                if not issecretvalue(base) and (base == nil or base == "") then base = nil end
            end
            if base == nil then
                base = (Call(UnitName, unit))
                if not issecretvalue(base) and (base == nil or base == "") then base = nil end
            end
            -- WoW Forever: the second UnitName return is the surname (no realms):
            -- "Name Surname" like Blizzard's own tooltip
            if GUI.isForever then
                if base ~= nil and not issecretvalue(base) then
                    local _, sur = Call(UnitName, unit)
                    sur = PlainString(sur)
                    if sur and not base:find(sur, 1, true) then base = base .. " " .. sur end
                end
            -- without the Server line the realm stays in the name (Name-Realm)
            elseif not db.showServer and base ~= nil and not issecretvalue(base) then
                local _, realm = Call(UnitName, unit)
                realm = PlainString(realm)
                if realm then base = base .. "-" .. realm end
            end
            local tag = ""
            if db.showAFK then
                if PlainBool(Call(UnitIsAFK, unit)) then
                    tag = " |cffffff00" .. (CHAT_FLAG_AFK or "<AFK>") .. "|r"
                elseif PlainBool(Call(UnitIsDND, unit)) then
                    tag = " |cffff8800" .. (CHAT_FLAG_DND or "<DND>") .. "|r"
                end
            end
            -- base may be secret: SetFormattedText passes it through untouched
            if base ~= nil then pcall(fs.SetFormattedText, fs, "%s%s", base, tag) end
        end
        if db.classColorName and r and i.class then fs:SetTextColor(r, g, b) end
    elseif db.npcNameColor and r and unit then
        fs:SetTextColor(r, g, b)
    end
end

-------------------------------------------------------------------------------
-- Guild line: recolor Blizzard's line (+ rank); add it where Blizzard left
-- it out (instances). Untouched while the guild or the lines are secret.
-------------------------------------------------------------------------------
function Units:GuildLine(tt, st, unit)
    local db = TT:DB()
    if not db.showGuildInfo or not unit then return end
    local gName, gRank = Call(GetGuildInfo, unit)
    local name = PlainString(gName)
    if not name then return end
    local rank = PlainString(gRank)
    local mate = db.guildmateHighlight and PlainBool(Call(UnitIsInMyGuild, unit))
    local text = Colorize("<" .. name .. ">", mate and db.guildmateColor or db.guildColor)
    if db.showGuildRank and rank then text = text .. " " .. Colorize("[" .. rank .. "]", db.rankColor) end

    local secretSeen = false
    for idx = 2, min(TT.NumLines(tt), 4) do
        local fs = Line(tt, idx)
        local t = PlainText(fs)
        if t then
            if t:find(name, 1, true) then
                fs:SetText(text)
                fs:SetTextColor(1, 1, 1)
                st.guildIdx = idx
                return
            end
        elseif IsSecretText(fs) then
            secretSeen = true
        end
    end
    if not secretSeen and not st.guild then
        tt:AddLine(text)
        st.guild = true
    end
end

-------------------------------------------------------------------------------
-- Level / race / class lines
-------------------------------------------------------------------------------
local function LevelString(i)
    local lvl = i.level
    if not lvl or lvl <= 0 then return "??" end
    return tostring(lvl)
end

-- v1 thresholds (used when the game's difficulty color is not available)
local function V1DiffColor(level)
    local own = PlainNumber(Call(UnitLevel, "player")) or 1
    local diff = level - own
    if diff >= 5 then return { 1.0, 0.1, 0.1 } end
    if diff >= 3 then return { 1.0, 0.5, 0.0 } end
    if diff >= -2 then return { 1.0, 1.0, 0.0 } end
    if diff >= -4 then return { 0.1, 1.0, 0.1 } end
    return { 0.6, 0.6, 0.6 }
end

local function DiffColor(i)
    local level = i.effLevel or i.level
    if not level or level <= 0 then return { 1.0, 0.1, 0.1 } end
    if GetCreatureDifficultyColor then
        local c = Call(GetCreatureDifficultyColor, level)
        if type(c) == "table" and PlainNumber(c.r) then return { c.r, c.g, c.b } end
    end
    return V1DiffColor(level)
end

local function ColorLevel(text, i)
    local s = LevelString(i)
    local pattern = (s == "??") and "%?%?" or ("%f[%d]" .. s .. "%f[%D]")
    local out = text:gsub(pattern, Colorize(s, DiffColor(i)), 1)
    return out
end

function Units:SpecName(st)
    local i, guid, unit = st.info, st.guid, st.unit
    if not i then return nil end
    -- WoW Forever: one (starter) spec per class - its name adds nothing
    if GUI.isForever then return nil end
    if i.isSelf then
        local idx = PlainNumber(Call(GetSpecialization))
        if idx then return PlainString(select(2, Call(GetSpecializationInfo, idx))) end
        return nil
    end
    local id
    local c = guid and self.Inspect:Get(guid)
    if c then id = c.spec end
    if not id and unit and not InCombatLockdown() then
        id = PlainNumber(Call(GetInspectSpecialization, unit))
    end
    if id and id > 0 then return PlainString(select(2, Call(GetSpecializationInfoByID, id))) end
    return nil
end

local function SpliceClass(text, i, spec)
    local label = i.localClass
    local s, e
    if spec then
        s, e = text:find(spec .. " " .. i.localClass, 1, true)
        if s then label = spec .. " " .. i.localClass end
    end
    if not s then
        s, e = text:find(i.localClass, 1, true)
        if not s then return text end
        if spec then label = spec .. " " .. i.localClass end
    end
    return text:sub(1, s - 1) .. Colorize(label, { U.ClassColor(i.class) }) .. text:sub(e + 1)
end

local function Compact(text)
    local out = text:gsub("^" .. Escape(LEVEL_WORD) .. "%s+", "")
    out = out:gsub("%s*%(" .. Escape(PLAYER_WORD) .. "%)", "")
    return out
end

function Units:LevelLines(tt, st, i, unit)
    local db = TT:DB()
    if not unit then return end
    local wantClass = db.showSpecAndClass and i.isPlayer and i.localClass and i.class
    if not (db.showColoredLevel or wantClass or (db.compactLevel and i.isPlayer)) then return end
    local lvl = LevelString(i)
    local lvlPattern = (lvl == "??") and "%?%?" or ("%f[%d]" .. lvl .. "%f[%D]")
    for idx = 2, min(TT.NumLines(tt), 6) do
        if idx ~= st.guildIdx then
            local t = PlainText(Line(tt, idx))
            if t then
                if not st.levelIdx and t:find(LEVEL_WORD, 1, true) and t:find(lvlPattern) then
                    st.levelIdx, st.levelOrig = idx, t
                elseif wantClass and not st.classIdx and t:find(i.localClass, 1, true) then
                    st.classIdx, st.classOrig = idx, t
                end
            end
        end
    end
    self:RenderLevel(tt, st)
end

-- (re)builds the level / class lines from the original plain texts, so a
-- spec arriving later (inspect) can be added without doubling colors
function Units:RenderLevel(tt, st)
    local db = TT:DB()
    local i = st.info
    if not i then return end
    local wantClass = db.showSpecAndClass and i.isPlayer and i.localClass and i.class
    local spec = wantClass and self:SpecName(st) or nil
    if st.levelIdx and st.levelOrig then
        local fs = Line(tt, st.levelIdx)
        local out = st.levelOrig
        if db.showColoredLevel then out = ColorLevel(out, i) end
        if wantClass then out = SpliceClass(out, i, spec) end
        if db.compactLevel and i.isPlayer then out = Compact(out) end
        if fs and out ~= st.levelOrig then fs:SetText(out) end
    end
    if st.classIdx and st.classOrig and wantClass then
        local fs = Line(tt, st.classIdx)
        local out = SpliceClass(st.classOrig, i, spec)
        if fs and out ~= st.classOrig then
            fs:SetText(out)
            fs:SetTextColor(1, 1, 1)
        end
    end
end

-------------------------------------------------------------------------------
-- Faction line (Alliance / Horde), localized via UnitFactionGroup
-------------------------------------------------------------------------------
function Units:FactionLine(tt, st, unit)
    local db = TT:DB()
    if not db.showFaction or not unit then return end
    local group, localized = Call(UnitFactionGroup, unit)
    group, localized = PlainString(group), PlainString(localized)
    if not group then return end
    local color = (group == "Alliance" and db.allianceColor) or (group == "Horde" and db.hordeColor) or nil
    if not color then return end
    local needle = localized or (group == "Alliance" and FACTION_ALLIANCE) or FACTION_HORDE
    if not needle then return end
    for idx = 2, min(TT.NumLines(tt), 8) do
        if idx ~= st.guildIdx then
            local fs = Line(tt, idx)
            if PlainText(fs) == needle then
                fs:SetTextColor(color[1] or 1, color[2] or 1, color[3] or 1)
                return
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Extra lines
-------------------------------------------------------------------------------
function Units:ServerLine(tt, st, unit)
    -- (WoW Forever has no realms: the second UnitName return is the surname)
    if GUI.isForever or not TT:DB().showServer or st.server then return end
    -- realm is only returned for players of another realm
    local _, realm = Call(UnitName, unit)
    realm = PlainString(realm)
    if realm then
        InfoLine(tt, "Server", realm)
        st.server = true
    end
end

function Units:MountLine(tt, st, unit)
    local db = TT:DB()
    if not db.showMount or st.mount then return end
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex and C_MountJournal and C_MountJournal.GetMountFromSpell) then return end
    for idx = 1, 40 do
        local aura = Call(C_UnitAuras.GetAuraDataByIndex, unit, idx, "HELPFUL")
        if issecretvalue(aura) or aura == nil then return end
        local sid = aura.spellId
        if issecretvalue(sid) then return end      -- this unit's auras are restricted right now
        local mountID = sid and PlainNumber(Call(C_MountJournal.GetMountFromSpell, sid))
        if mountID then
            local name, _, icon, _, _, _, _, _, _, _, collected
            if C_MountJournal.GetMountInfoByID then
                name, _, icon, _, _, _, _, _, _, _, collected = Call(C_MountJournal.GetMountInfoByID, mountID)
            end
            name = PlainString(name) or PlainString(Field(aura, "name"))
                or (C_Spell and C_Spell.GetSpellName and PlainString(Call(C_Spell.GetSpellName, sid)))
            if not name then return end
            local text = name
            icon = PlainNumber(icon) or PlainString(icon)
            if icon then text = ("|T%s:0|t %s"):format(tostring(icon), text) end
            local owned = PlainBool(collected)
            if db.mountOwned and owned ~= nil then text = text .. " " .. (owned and READY_ICON or NOTREADY_ICON) end
            InfoLine(tt, "Mount", text)
            st.mount = true
            return
        end
    end
end

function Units:TargetLine(tt, st, unit)
    if not TT:DB().showTarget or st.target then return end
    local tu = unit .. "target"
    if not PlainBool(Call(UnitExists, tu)) then return end
    st.target = true
    local label = TARGET or "Target"
    if PlainBool(Call(UnitIsUnit, tu, "player")) then
        InfoLine(tt, label, ">> " .. (YOU or "You") .. " <<", "ff3333")
        return
    end
    local name = (Call(UnitName, tu))
    if not issecretvalue(name) and (name == nil or name == "") then return end
    local ti = self:Info(tu, nil)
    local r, g, b = self:UnitColor(ti, tu)
    InfoLine(tt, label, name, TT.Hex(r, g, b))
end

function Units:ItemLevelLines(tt, st, i, unit, guid)
    local db = TT:DB()
    local cache = guid and self.Inspect:Get(guid)
    if db.showItemLevel and not st.ilvl then
        local ilvl
        if i.isSelf then
            local _, equipped = Call(GetAverageItemLevel)
            ilvl = PlainNumber(equipped)
            -- WoW Forever: no Blizzard value (nil / 0, not secret) -> own average of the equipped items
            if GUI.isForever and not (ilvl and ilvl > 0) and GUI.AverageItemLevel and not issecretvalue(equipped) then
                local avg = GUI:AverageItemLevel("player")
                ilvl = avg and math.floor(avg + 0.5) or nil
            end
        else
            ilvl = cache and cache.ilvl
        end
        if ilvl and ilvl > 0 then
            InfoLine(tt, "Item Level", ("%d"):format(ilvl))
            st.ilvl = true
        end
    end
    if not i.isSelf and guid and not cache and (db.showItemLevel or db.showSpecAndClass) then
        self.Inspect:Request(unit, guid)
    end
    if db.showMythicScore and not st.score and GUI:HasFeature("mplus") and C_PlayerInfo and C_PlayerInfo.GetPlayerMythicPlusRatingSummary then
        local summary = Call(C_PlayerInfo.GetPlayerMythicPlusRatingSummary, unit)
        local score = PlainNumber(Field(summary, "currentSeasonScore"))
        if score and score > 0 then
            local hex = "ffffff"
            if C_ChallengeMode and C_ChallengeMode.GetDungeonScoreRarityColor then
                local c = Call(C_ChallengeMode.GetDungeonScoreRarityColor, score)
                if type(c) == "table" and PlainNumber(c.r) then hex = TT.Hex(c.r, c.g, c.b) end
            end
            InfoLine(tt, "M+ Score", ("%d"):format(score), hex)
            st.score = true
        end
    end
end

-------------------------------------------------------------------------------
-- Post-call
-------------------------------------------------------------------------------
function Units:Process(tt, data)
    local db = TT:DB()
    local st = TT:State(tt)
    local unit, guid = self:Resolve(tt, data)
    local i = self:Info(unit, guid)
    st.unit, st.guid, st.info = unit, guid, i

    local r, g, b
    if unit or i.class then r, g, b = self:UnitColor(i, unit) end
    if tt == GameTooltip then TT.Health:SetUnit(unit, guid, r, g, b) end
    if db.classBorder and r then TT.Style:SetBorderOverride(tt, r, g, b) end

    self:NameLine(tt, i, unit, r, g, b)
    if i.isPlayer then self:GuildLine(tt, st, unit) end
    self:LevelLines(tt, st, i, unit)
    self:FactionLine(tt, st, unit)
    if i.isPlayer and unit then
        self:ServerLine(tt, st, unit)
        self:MountLine(tt, st, unit)
        self:ItemLevelLines(tt, st, i, unit, guid)
    end
    if unit then self:TargetLine(tt, st, unit) end
    TT.IDs:Unit(tt, data, guid)
    TT.Style:ApplyFonts(tt)  -- fonts of the added lines (skin: all-types post-call)
end

-- results that arrive while the tooltip is still up
function Units:LateUpdate(guid)
    local tt = GameTooltip
    if not tt or TT.Forbidden(tt) or not tt:IsShown() then return end
    if GUI.is122 and not TT.Usable(tt) then return end   -- 12.2: protected in combat
    local st = TT:State(tt)
    if st.guid ~= guid or not st.info then return end
    local db = TT:DB()
    local c = self.Inspect:Get(guid)
    if not c then return end
    local changed = false
    if db.showItemLevel and not st.ilvl and c.ilvl then
        InfoLine(tt, "Item Level", ("%d"):format(c.ilvl))
        st.ilvl = true
        changed = true
    end
    if db.showSpecAndClass and c.spec and (st.levelIdx or st.classIdx) then
        self:RenderLevel(tt, st)
        changed = true
    end
    if changed then
        TT.Style:Apply(tt)
        tt:Show()            -- already shown: only re-measures the tooltip
    end
end

-- v1 re-set the tooltip after combat; here the missing parts are requested /
-- appended instead (re-setting it from addon code would taint the rebuild)
function Units:OnCombatEnd()
    local tt = GameTooltip
    if not TT:IsEnabled() or not tt or TT.Forbidden(tt) or not tt:IsShown() then return end
    if GUI.is122 and not TT.Usable(tt) then return end   -- 12.2: protected (still locked)
    local st = TT:State(tt)
    if not (st.info and st.info.isPlayer and st.unit and st.guid) then return end
    if not PlainBool(Call(UnitExists, st.unit)) then return end
    local before = TT.NumLines(tt)
    self:MountLine(tt, st, st.unit)
    self:ItemLevelLines(tt, st, st.info, st.unit, st.guid)
    if TT.NumLines(tt) ~= before then
        TT.Style:Apply(tt)
        tt:Show()
    end
end

-------------------------------------------------------------------------------
-- Inspect queue (item level + spec of other players)
-------------------------------------------------------------------------------
local Inspect = { cache = {}, count = 0, last = 0 }
Units.Inspect = Inspect
local INTERVAL, TTL, TIMEOUT = 1.5, 600, 4

function Inspect:Get(guid)
    local c = guid and self.cache[guid]
    if c and GetTime() - c.t < TTL then return c end
    return nil
end

local function InspectOpen()
    local f = _G.InspectFrame
    return f and f.IsShown and f:IsShown() or false
end

function Inspect:Request(unit, guid)
    if not (NotifyInspect and unit and guid) then return end
    if InCombatLockdown() or InspectOpen() or self:Get(guid) then return end
    if not PlainBool(Call(CanInspect, unit, false)) then return end
    local now = GetTime()
    if self.pending and now - self.pendingAt < TIMEOUT then return end
    -- one NotifyInspect at a time across modules (GUI.inspectOwner: Mythic+
    -- kicks, healer mana, raid setup): wait for another owner's live request
    local busyUntil = 0
    if GUI.inspectOwner ~= nil and GUI.inspectOwner ~= "Tooltip" then busyUntil = GUI.inspectUntil or 0 end
    local wait = math.max(self.last + INTERVAL, busyUntil) - now
    if wait > 0 then
        if not self.timer then
            self.timer = C_Timer.NewTimer(wait, function()
                Inspect.timer = nil
                if not TT:IsEnabled() or not GameTooltip:IsShown() then return end
                local st = TT:State(GameTooltip)
                if st.guid == guid and st.unit then Inspect:Request(st.unit, guid) end
            end)
        end
        return
    end
    self.pending, self.pendingAt, self.pendingUnit, self.last = guid, now, unit, now
    GUI.inspectOwner, GUI.inspectUntil = "Tooltip", now + TIMEOUT
    pcall(NotifyInspect, unit)
end

function Inspect:Store(guid, ilvl, spec)
    if self.count > 300 then
        local now = GetTime()
        for k, c in pairs(self.cache) do
            if now - c.t >= TTL then self.cache[k] = nil; self.count = self.count - 1 end
        end
    end
    if not self.cache[guid] then self.count = self.count + 1 end
    self.cache[guid] = { ilvl = ilvl, spec = spec, t = GetTime() }
end

-- WoW Forever: own average of the inspected items (Core\ItemLevel.lua) when
-- Blizzard has no inspect item level (nil / 0): ilvl or nil, pending
local function OwnAverage(unit)
    if not GUI.AverageItemLevel then return nil, false end
    local avg, _, pending = GUI:AverageItemLevel(unit)
    if pending then return nil, true end
    if avg and avg > 0 then return math.floor(avg + 0.5), false end
    return nil, false
end

-- WoW Forever: item data of the last inspect arrived - finish its waiting average
local function OnItemDataLoaded()
    local w = Inspect.wait
    if not (w and TT:IsEnabled()) then return end
    if PlainString(Call(UnitGUID, w.unit)) ~= w.guid then Inspect.wait = nil return end
    local ilvl, pending = OwnAverage(w.unit)
    if pending then return end                  -- still loading: next message
    Inspect.wait = nil
    local c = Inspect.cache[w.guid]
    if not (c and ilvl) then return end
    c.ilvl = ilvl
    Units:LateUpdate(w.guid)
end
if GUI.isForever then GUI:On("ITEMLEVEL_DATA_LOADED", Inspect, OnItemDataLoaded) end

function Units:OnInspectReady(guid)
    if not TT:IsEnabled() then return end
    guid = PlainString(guid)
    if not guid then return end
    local I = Inspect
    local unit
    if I.pendingUnit and PlainString(Call(UnitGUID, I.pendingUnit)) == guid then
        unit = I.pendingUnit
    elseif UnitTokenFromGUID then
        unit = PlainString(Call(UnitTokenFromGUID, guid))
    end
    if guid == I.pending then
        I.pending, I.pendingUnit = nil, nil
        if GUI.inspectOwner == "Tooltip" then GUI.inspectOwner = nil end
    end
    if not unit then return end
    local ilvl = C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel
        and PlainNumber(Call(C_PaperDollInfo.GetInspectItemLevel, unit)) or nil
    local spec = PlainNumber(Call(GetInspectSpecialization, unit))
    if ilvl and ilvl <= 0 then ilvl = nil end
    if spec and spec <= 0 then spec = nil end
    if GUI.isForever and not ilvl then
        -- WoW Forever: no Blizzard value (nil / 0 - not when the game hides it
        -- as a secret) -> own average of the inspected items (readable now);
        -- items still loading -> stored without it and filled in once their
        -- data has arrived (no new inspect request for this player)
        local raw = C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel
            and Call(C_PaperDollInfo.GetInspectItemLevel, unit)
        local pending = false
        if not issecretvalue(raw) then ilvl, pending = OwnAverage(unit) end
        if pending then
            I.wait = { guid = guid, unit = unit }
            I:Store(guid, nil, spec)
            self:LateUpdate(guid)
            return
        end
        I.wait = nil            -- done, or another player's items are readable now
    end
    if not (ilvl or spec) then return end
    I:Store(guid, ilvl and math.floor(ilvl + 0.5) or nil, spec)
    self:LateUpdate(guid)
end
