-------------------------------------------------------------------------------
-- GravityUI - Group Trackers: Healer Mana
--
-- One row per healer of the group: icon (spec / class), name, mana percent,
-- optional "Drinking" tag and an optional mana bar.
--
-- Why this is secret-safe (Midnight 12.x, Mythic+ / raid):
--   * the percentage is never read by Lua: UnitPowerPercent(unit, MANA, true,
--     CurveConstants.ScaleTo100) is handed to FontString:SetFormattedText;
--     the bar gets UnitPower / UnitPowerMax through SetMinMaxValues / SetValue
--   * no "only update when the value changed" cache (that needs a compare)
--   * every row registers UNIT_POWER_FREQUENT / UNIT_MAXPOWER /
--     UNIT_DISPLAYPOWER for its own unit and is rebound after every roster
--     change; a 1 s safety refresh keeps the text alive if an event is missed
--   * "Drinking" is only read while aura data is readable (C_Secrets +
--     issecretvalue per field). During a key the aura data of group members
--     is secret, then the tag stays off (unknown) - the mana value itself
--     keeps updating.
-------------------------------------------------------------------------------
local _, GUI = ...
local GT = GUI:GetModule("GroupTrackers")
if not GT then return end

local U = GUI.Utils
local Plain, PlainNumber, Bool, SafeCall = GT.Plain, GT.PlainNumber, GT.Bool, GT.SafeCall
local issecretvalue = GT.issecretvalue
local pcall, type, ipairs, wipe = pcall, type, ipairs, wipe

local MOVER, LABEL = "GT_HealerMana", "Healer Mana Tracker"
local MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
local FALLBACK_ICON = 134400
local DRINKING = "Drinking"

local HM = { rows = {}, specCache = {}, queue = {}, tried = {} }
GT.HealerMana = HM
HM.MOVER = MOVER
GT:AddPart(HM)

local function C() return GT:DB().healerMana end

local getSpec = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization) or GetSpecialization
local getSpecInfo = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo) or GetSpecializationInfo
local getSpecByID = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfoByID) or GetSpecializationInfoByID
local getInspectSpec = (C_SpecializationInfo and C_SpecializationInfo.GetInspectSpecialization) or GetInspectSpecialization

-------------------------------------------------------------------------------
-- Drinking detection (only with readable aura data)
-------------------------------------------------------------------------------
local DRINK_IDS = { 430, 431, 432, 1133, 1135, 1137, 22734, 27089, 34291, 43182, 43183, 46755, 57073, 72623,
                    80167, 87959, 104270, 167152, 192002, 225743, 257427, 274914, 369162, 396920 }
local REGEN_IDS = { [29166] = true, [64901] = true }     -- Innervate, Symbol of Hope
local DRINK_ICONS = { [132794] = true, [132800] = true, [132805] = true, [134062] = true, [134071] = true,
                      [134073] = true, [4638734] = true, [4638735] = true }
local DRINK_WORDS = { "drink", "trink", "refreshment", "erfrischung", "boisson", "boire", "beber", "bebida",
                      "bevanda", "rinfresco" }
local drinkIDs, drinkNames

local function BuildDrinkData()
    if drinkIDs then return end
    drinkIDs, drinkNames = {}, {}
    for _, id in ipairs(DRINK_IDS) do
        drinkIDs[id] = true
        local n = C_Spell and C_Spell.GetSpellName and Plain(SafeCall(C_Spell.GetSpellName, id))
        if type(n) == "string" and n ~= "" then drinkNames[n:lower()] = true end
    end
end

local function AurasSecret()
    if C_Secrets and C_Secrets.ShouldAurasBeSecret then
        local ok, v = pcall(C_Secrets.ShouldAurasBeSecret)
        if ok and Bool(v) then return true end
    end
    return false
end

local function ScanDrinking(unit)
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return false end
    if AurasSecret() then return false end
    BuildDrinkData()
    for i = 1, 40 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
        if not ok then break end
        if not issecretvalue(a) then
            if a == nil then break end
            if type(a) == "table" then
                local id = PlainNumber(a.spellId)
                if id and (drinkIDs[id] or REGEN_IDS[id]) then return true end
                local icon = PlainNumber(a.icon)
                if icon and DRINK_ICONS[icon] then return true end
                local name = Plain(a.name)
                if type(name) == "string" then
                    local l = name:lower()
                    if drinkNames[l] then return true end
                    for _, w in ipairs(DRINK_WORDS) do
                        if l:find(w, 1, true) then return true end
                    end
                end
            end
        end
    end
    return false
end

local function IsDrinking(unit)
    local ok, v = pcall(ScanDrinking, unit)
    return ok and v == true
end

-------------------------------------------------------------------------------
-- Group scan
-------------------------------------------------------------------------------
local function IsPlayerUnit(unit)
    if unit == "player" then return true end
    return Plain(SafeCall(UnitIsUnit, unit, "player")) == true
end

local function IsHealer(unit, me)
    if me then
        local r = GT.PlayerRole()
        if r then return r == "HEALER" end
    end
    return Plain(SafeCall(UnitGroupRolesAssigned, unit)) == "HEALER"
end

local function Wanted(c)
    if not c.enabled then return false end
    if not Bool(IsInGroup()) then return false end
    if c.onlyIfHealer and GT.PlayerRole() ~= "HEALER" then return false end
    if Bool(IsInRaid()) then return c.inRaid and true or false end
    if GT.state.instanceType == "party" then return c.inDungeon and true or false end
    return c.inWorld and true or false
end

local function MaxHealers(c) return U.Clamp(tonumber(c.maxHealers) or 3, 1, 8) end

local function Healers(c)
    local out, units = {}, {}
    local max = MaxHealers(c)
    if Bool(IsInRaid()) then
        for i = 1, PlainNumber(GetNumGroupMembers()) or 0 do units[#units + 1] = "raid" .. i end
    else
        units = { "player", "party1", "party2", "party3", "party4" }
    end
    for _, u in ipairs(units) do
        if #out >= max then break end
        if Bool(UnitExists(u)) then
            local me = IsPlayerUnit(u)
            if (not me or c.includePlayer) and IsHealer(u, me) then out[#out + 1] = u end
        end
    end
    return out
end

local function PlayerSpecID()
    local spec = PlainNumber(SafeCall(getSpec))
    if not spec then return nil end
    return PlainNumber(SafeCall(getSpecInfo, spec))
end

-------------------------------------------------------------------------------
-- Icons
-------------------------------------------------------------------------------
local function SpecIcon(specID)
    if not specID or not getSpecByID then return nil end
    local _, _, _, icon = SafeCall(getSpecByID, specID)
    icon = Plain(icon)
    if type(icon) == "number" or type(icon) == "string" then return icon end
    return nil
end

local function SetClassIcon(tex, class)
    local atlas = "classicon-" .. class:lower()
    if C_Texture and C_Texture.GetAtlasInfo and SafeCall(C_Texture.GetAtlasInfo, atlas) then
        tex:SetAtlas(atlas)
        return true
    end
    local tc = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    if tc then
        tex:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
        tex:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
        return true
    end
    return false
end

local function UpdateIcon(r, c)
    local st, ic = r.st, c.icon
    local z = U.Clamp(tonumber(ic.zoom) or 0.07, 0, 0.3)
    local tex = (ic.mode == "spec") and SpecIcon(st.specID) or nil
    if tex then
        r.icon:SetTexture(tex)
        r.icon:SetTexCoord(z, 1 - z, z, 1 - z)
    elseif not (st.class and SetClassIcon(r.icon, st.class)) then
        r.icon:SetTexture(FALLBACK_ICON)
        r.icon:SetTexCoord(z, 1 - z, z, 1 - z)
    end
    local off = (not st.fake) and st.connected == false
    r.icon:SetDesaturated(off)
    r.icon:SetVertexColor(off and 0.5 or 1, off and 0.5 or 1, off and 0.5 or 1)
end

-------------------------------------------------------------------------------
-- Inspect queue (spec icons of other healers; out of combat only)
-------------------------------------------------------------------------------
function HM:QueueInspect(r)
    local st = r.st
    if st.fake or st.me or st.specID or not st.guid or not st.unit then return end
    if C().icon.mode ~= "spec" then return end
    -- one try per player every 15 s (out of range / not inspectable)
    local last = self.tried[st.guid]
    if last and GetTime() - last < 15 then return end
    for _, q in ipairs(self.queue) do
        if q.guid == st.guid then return end
    end
    self.queue[#self.queue + 1] = { guid = st.guid, unit = st.unit }
    self:NextInspect()
end

function HM:NextInspect()
    if self.inspecting or InCombatLockdown() then return end   -- resumes on PLAYER_REGEN_ENABLED
    if InspectFrame and InspectFrame:IsShown() then return end -- never disturb a manual inspect
    -- shared with the Mythic+ kick tracker: one NotifyInspect at a time
    if GUI.inspectOwner ~= nil and GUI.inspectOwner ~= "HealerMana" and GetTime() < (GUI.inspectUntil or 0) then
        if #self.queue > 0 and not self.inspectRetry then
            self.inspectRetry = true
            C_Timer.After(1, function() HM.inspectRetry = false; HM:NextInspect() end)
        end
        return
    end
    while #self.queue > 0 do
        local q = table.remove(self.queue, 1)
        local unit = q.unit
        if Bool(UnitExists(unit)) and Plain(SafeCall(UnitGUID, unit)) == q.guid and Bool(SafeCall(CanInspect, unit)) then
            self.inspecting = q.guid
            self.tried[q.guid] = GetTime()
            GUI.inspectOwner, GUI.inspectUntil = "HealerMana", GetTime() + 2
            SafeCall(NotifyInspect, unit)
            C_Timer.After(2, function()
                if HM.inspecting == q.guid then
                    HM.inspecting = nil
                    if GUI.inspectOwner == "HealerMana" then GUI.inspectOwner = nil end
                    HM:NextInspect()
                end
            end)
            return
        end
    end
end

function HM:OnInspectReady(guid)
    guid = Plain(guid)
    if not guid or guid ~= self.inspecting then return end
    self.inspecting = nil
    if GUI.inspectOwner == "HealerMana" then GUI.inspectOwner = nil end
    for _, r in ipairs(self.rows) do
        local st = r.st
        if r:IsShown() and st.guid == guid and st.unit then
            local spec = PlainNumber(SafeCall(getInspectSpec, st.unit))
            if spec and spec > 0 then
                self.specCache[guid] = spec
                st.specID = spec
                UpdateIcon(r, C())
            end
        end
    end
    C_Timer.After(0.2, function() HM:NextInspect() end)
end

-------------------------------------------------------------------------------
-- Values (secret-safe)
-------------------------------------------------------------------------------
local function Suffix(c, drinking)
    if not (drinking and c.drinking.show) then return "" end
    local d = c.drinking.color or { 0.33, 1, 0.47 }
    return ("  |cff%s%s|r"):format(U.ToHex(d[1], d[2], d[3]), DRINKING)
end

local function ApplyValueColor(r, c, offline)
    if offline then
        local o = c.offlineColor or { 0.5, 0.5, 0.5 }
        r.value:SetTextColor(o[1], o[2], o[3])
    else
        r.value:SetTextColor(GT:ModeColor(c.mana.colorMode, c.mana.color))
    end
end

function HM:UpdateValue(r)
    local c = C()
    local st = r.st
    if st.fake then
        r.value:SetFormattedText("%d%%%s", st.fake[4], Suffix(c, st.fake[5]))
        r.bar:SetMinMaxValues(0, 100)
        r.bar:SetValue(st.fake[4])
        return
    end
    local unit = st.unit
    if not unit then r.value:SetText("") return end

    local connected = Bool(SafeCall(UnitIsConnected, unit), true)
    if connected ~= st.connected then
        st.connected = connected
        ApplyValueColor(r, c, not connected)
        UpdateIcon(r, c)
    end
    if not connected then
        r.value:SetText(c.showOffline and (PLAYER_OFFLINE or "Offline") or "")
        r.bar:SetMinMaxValues(0, 1)
        r.bar:SetValue(0)
        return
    end

    local suffix = Suffix(c, st.drinking)
    local done = false
    if UnitPowerPercent and CurveConstants and CurveConstants.ScaleTo100 then
        local okP, pct = pcall(UnitPowerPercent, unit, MANA, true, CurveConstants.ScaleTo100)
        if okP then done = pcall(r.value.SetFormattedText, r.value, "%.0f%%%s", pct, suffix) end
    end
    if not done then
        -- old clients only: plain numbers can still be computed in Lua
        local cur, max = PlainNumber(SafeCall(UnitPower, unit, MANA)), PlainNumber(SafeCall(UnitPowerMax, unit, MANA))
        if cur and max and max > 0 then
            r.value:SetFormattedText("%.0f%%%s", cur / max * 100, suffix)
        else
            r.value:SetText("")
        end
    end
    if c.bar.show then
        local okM, max = pcall(UnitPowerMax, unit, MANA)
        local okV, cur = pcall(UnitPower, unit, MANA)
        if okM and okV then
            pcall(r.bar.SetMinMaxValues, r.bar, 0, max)
            pcall(r.bar.SetValue, r.bar, cur)
        end
    end
end

function HM:UpdateDrinking(r)
    local st = r.st
    st.auraDirty = nil
    if st.fake or not st.unit then return end
    local d = C().drinking.show and IsDrinking(st.unit) or false
    if d ~= (st.drinking or false) then
        st.drinking = d
        self:UpdateValue(r)
    end
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------
local function OnRowEvent(r, event)
    if event == "UNIT_AURA" then
        r.st.auraDirty = true
        return
    end
    if event == "UNIT_NAME_UPDATE" then
        HM:Queue()
        return
    end
    -- power ticks (several per second per healer in combat) only mark the
    -- row; the 0.1 s tick renders it (<= 10 Hz text, at most 0.1 s later)
    if event == "UNIT_POWER_FREQUENT" or event == "UNIT_MAXPOWER" then
        r.st.valueDirty = true
        return
    end
    HM:UpdateValue(r)
end

local function NewRow()
    local r = CreateFrame("Frame", nil, HM.frame)
    r.st = {}
    r.iconFrame = CreateFrame("Frame", nil, r)
    GUI:CreateBackdrop(r.iconFrame)
    r.icon = r.iconFrame:CreateTexture(nil, "ARTWORK")
    r.bar = CreateFrame("StatusBar", nil, r)
    r.barBg = r.bar:CreateTexture(nil, "BACKGROUND")
    r.barBg:SetAllPoints()
    r.text = CreateFrame("Frame", nil, r)
    r.text:SetAllPoints()
    r.name = r.text:CreateFontString(nil, "OVERLAY")
    r.name:SetWordWrap(false)
    r.value = r.text:CreateFontString(nil, "OVERLAY")
    r.value:SetWordWrap(false)
    r:SetScript("OnEvent", OnRowEvent)
    return r
end

local function Row(i)
    local r = HM.rows[i]
    if not r then
        r = NewRow()
        HM.rows[i] = r
    end
    return r
end

local function Bind(r, unit, fake, c)
    r:UnregisterAllEvents()
    local st = r.st
    wipe(st)
    if fake then
        st.fake = fake
        st.name, st.class, st.specID = fake[1], fake[2], fake[3]
        st.connected = true
        return
    end
    st.unit = unit
    st.guid = Plain(SafeCall(UnitGUID, unit))
    local name = SafeCall(UnitName, unit)
    if not issecretvalue(name) and type(name) == "string" and Ambiguate then name = Ambiguate(name, "short") end
    st.name = name                      -- may be secret: only handed to SetText
    local _, class = SafeCall(UnitClass, unit)
    class = Plain(class)
    st.class = (type(class) == "string") and class or nil
    st.me = IsPlayerUnit(unit)
    if st.me then
        st.specID = PlayerSpecID()
    elseif st.guid then
        st.specID = HM.specCache[st.guid]
    end
    st.connected = Bool(SafeCall(UnitIsConnected, unit), true)
    st.drinking = c.drinking.show and IsDrinking(unit) or false
    r:RegisterUnitEvent("UNIT_POWER_FREQUENT", unit)
    r:RegisterUnitEvent("UNIT_MAXPOWER", unit)
    r:RegisterUnitEvent("UNIT_DISPLAYPOWER", unit)
    r:RegisterUnitEvent("UNIT_CONNECTION", unit)
    r:RegisterUnitEvent("UNIT_NAME_UPDATE", unit)
    if c.drinking.show then r:RegisterUnitEvent("UNIT_AURA", unit) end
end

-- geometry shared by every row
local function Geometry(c, preview)
    local g = {}
    g.iconOn = c.icon.mode ~= "none"
    g.isz = g.iconOn and U.Clamp(tonumber(c.icon.size) or 24, 8, 64) or 0
    g.names = c.name.show == "always" or (c.name.show == "raid" and (preview or Bool(IsInRaid())))
    g.ns = U.Clamp(tonumber(c.name.size) or 11, 6, 32)
    g.ms = U.Clamp(tonumber(c.mana.size) or 12, 6, 40)
    g.barH = c.bar.show and U.Clamp(tonumber(c.bar.height) or 3, 1, 20) or 0
    g.stacked = c.style ~= "INLINE"
    local textH
    if g.stacked then
        textH = (g.names and (g.ns + 2) or 0) + g.ms + 2
    else
        textH = math.max(g.names and g.ns or 0, g.ms) + 4
    end
    g.textH = textH
    g.w = U.Clamp(tonumber(c.width) or 160, 60, 400)
    g.h = math.max(g.isz, textH + g.barH)
    g.spacing = U.Clamp(tonumber(c.spacing) or 4, 0, 40)
    g.right = c.align == "RIGHT"
    g.center = c.align == "CENTER"
    g.nameW = U.Clamp(tonumber(c.nameWidth) or 0, 0, 300)
    g.gap = g.iconOn and 6 or 0
    return g
end

local function Style(r, c, g)
    r:SetSize(g.w, g.h)
    local right = g.right
    local side = right and "RIGHT" or "LEFT"
    local sign = right and -1 or 1

    -- icon
    r.iconFrame:SetShown(g.iconOn)
    if g.iconOn then
        r.iconFrame:ClearAllPoints()
        r.iconFrame:SetPoint(side, r, side, 0, 0)
        r.iconFrame:SetSize(g.isz, g.isz)
        local b = U.Clamp(tonumber(c.icon.border) or 1, 0, 4)
        GUI:SetBorderSize(r.iconFrame, b)
        local bc = c.icon.borderColor or { 0, 0, 0, 1 }
        GUI:SetBorderColor(r.iconFrame, bc[1], bc[2], bc[3], bc[4] or 1)
        GUI:SetBackdropColor(r.iconFrame, 0, 0, 0, 1)
        local px = b > 0 and GUI:Pixel(r.iconFrame) * b or 0
        r.icon:ClearAllPoints()
        r.icon:SetPoint("TOPLEFT", px, -px)
        r.icon:SetPoint("BOTTOMRIGHT", -px, px)
        UpdateIcon(r, c)
    end

    -- texts
    GT:ApplyFont(r.name, c.name, g.ns, "OUTLINE")
    GT:ApplyFont(r.value, c.mana, g.ms, "OUTLINE")
    local left = g.isz + g.gap
    local areaW = math.max(g.w - left, 10)
    local areaH = g.h - g.barH
    r.name:ClearAllPoints()
    r.value:ClearAllPoints()
    r.name:SetShown(g.names)
    if g.stacked then
        local pad = math.floor((areaH - g.textH) / 2 + 0.5)
        local corner = right and "TOPRIGHT" or "TOPLEFT"
        local y = -(pad + 1)
        if g.names then
            r.name:SetPoint(corner, r, corner, sign * left, y)
            y = y - (g.ns + 2)
        end
        r.value:SetPoint(corner, r, corner, sign * left, y)
        r.name:SetWidth(areaW)
        r.value:SetWidth(areaW)
        r.name:SetJustifyH(g.center and "CENTER" or side)
        r.value:SetJustifyH(g.center and "CENTER" or side)
    else
        local vw = math.floor(g.ms * 3.2 + 0.5)
        local cy = -areaH / 2
        local corner = right and "TOPRIGHT" or "TOPLEFT"
        local far = right and "TOPLEFT" or "TOPRIGHT"
        local nameJustify = (right or g.center) and "RIGHT" or "LEFT"
        r.name:SetPoint(side, r, corner, sign * left, cy)
        r.name:SetJustifyH(nameJustify)
        if g.nameW > 0 then
            -- fixed name column, the value right behind it
            local nw = g.names and g.nameW or 0
            r.name:SetWidth(math.max(nw, 1))
            local vx = left + nw + (g.names and 4 or 0)
            r.value:SetPoint(side, r, corner, sign * vx, cy)
            r.value:SetWidth(vw)
            r.value:SetJustifyH(side)
        else
            r.name:SetWidth(math.max(areaW - vw - 4, 1))
            r.value:SetPoint(right and "LEFT" or "RIGHT", r, far, 0, cy)
            r.value:SetWidth(vw)
            r.value:SetJustifyH(right and "LEFT" or "RIGHT")
        end
    end
    local nm = r.st.name
    if issecretvalue(nm) then r.name:SetText(nm) else r.name:SetText(nm or "") end
    local nr, ng, nb
    if c.name.classColor and r.st.class then nr, ng, nb = GUI.Colors:Class(r.st.class) end
    if not nr then
        local nc = c.name.color or { 1, 1, 1 }
        nr, ng, nb = nc[1], nc[2], nc[3]
    end
    r.name:SetTextColor(nr, ng, nb)
    ApplyValueColor(r, c, (not r.st.fake) and r.st.connected == false)

    -- bar
    r.bar:SetShown(c.bar.show and true or false)
    if c.bar.show then
        r.bar:ClearAllPoints()
        if right then
            r.bar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
            r.bar:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -left, 0)
        else
            r.bar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", left, 0)
            r.bar:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
        end
        r.bar:SetHeight(g.barH)
        r.bar:SetStatusBarTexture(GT:Statusbar(c.bar.texture))
        r.bar:SetStatusBarColor(GT:ModeColor(c.bar.colorMode, c.bar.color))
        local bg = c.bar.bgColor or { 0, 0, 0, 0.5 }
        r.barBg:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 0.5)
    end
    r.text:SetFrameLevel(r.bar:GetFrameLevel() + 2)
end

-------------------------------------------------------------------------------
-- Build / refresh
-------------------------------------------------------------------------------
-- name, class, spec, mana %, drinking
local FAKE = {
    { "Brisa", "PRIEST", 257, 52, true }, { "Corvan", "SHAMAN", 264, 88 }, { "Delia", "DRUID", 105, 74 },
    { "Elwin", "PALADIN", 65, 31 }, { "Fenna", "MONK", 270, 95 }, { "Gorim", "EVOKER", 1468, 60 },
    { "Hale", "PRIEST", 256, 43 }, { "Iska", "SHAMAN", 264, 100 },
}

function HM:Build()
    if self.holder then return end
    self.holder = GUI:CreateMover(MOVER, LABEL, 160, 80, { "CENTER", "CENTER", 0, 200 })
    if GT.EditTabsFor then GUI:SetMoverSettings(MOVER, GT:EditTabsFor("healerMana")) end
    self.frame = CreateFrame("Frame", "GravityUI_GroupTrackers_HealerMana", self.holder)
    self.frame:SetAllPoints(self.holder)
end

-- roster signature of the bound healers (unit token + GUID per row); nil
-- when a GUID is unknown (then the rows are always rebound)
local sigParts = {}
local function RosterSig(list)
    wipe(sigParts)
    for i, e in ipairs(list) do
        local guid = e.unit and Plain(SafeCall(UnitGUID, e.unit))
        if type(guid) ~= "string" then return nil end
        sigParts[i] = e.unit .. "=" .. guid
    end
    return table.concat(sigParts, ";")
end

-- rosterOnly: called for a roster / role / zone event (HM:Queue(true)). Raid
-- rosters fire GROUP_ROSTER_UPDATE constantly (subgroup moves, joins of
-- non-healers...): when the same healers sit on the same unit tokens, the
-- rows keep their binding and style. Settings / name / spec changes always
-- run the full pass.
function HM:Refresh(rosterOnly)
    local c = C()
    local enabled = c.enabled and GT:IsEnabled()
    if not self.holder then
        if not enabled then return end
        self:Build()
    end
    GUI:SetMoverEnabled(MOVER, enabled and true or false)
    local preview = enabled and GT:InPreview()
    local list = {}
    if preview then
        if not GUI:IsMoverFiltered(MOVER) then
            for i = 1, MaxHealers(c) do list[i] = { fake = FAKE[i] } end
        end
    elseif enabled and Wanted(c) then
        for i, u in ipairs(Healers(c)) do list[i] = { unit = u } end
    end
    local sig = (not preview) and RosterSig(list) or nil
    if rosterOnly and sig and sig == self.rosterSig then
        -- same rows: only retry spec inspects that failed before (throttled)
        for i = 1, #list do
            local r = self.rows[i]
            if r then self:QueueInspect(r) end
        end
        return
    end
    self.rosterSig = sig

    local g = Geometry(c, preview)
    local f = self.frame
    f:SetFrameStrata(c.strata or "MEDIUM")
    local up = c.growth == "UP"
    for i, e in ipairs(list) do
        local r = Row(i)
        Bind(r, e.unit, e.fake, c)
        Style(r, c, g)
        r:ClearAllPoints()
        local off = (i - 1) * (g.h + g.spacing)
        if up then
            r:SetPoint(g.right and "BOTTOMRIGHT" or "BOTTOMLEFT", f, g.right and "BOTTOMRIGHT" or "BOTTOMLEFT", 0, off)
        else
            r:SetPoint(g.right and "TOPRIGHT" or "TOPLEFT", f, g.right and "TOPRIGHT" or "TOPLEFT", 0, -off)
        end
        self:UpdateValue(r)
        r:Show()
        self:QueueInspect(r)
    end
    for i = #list + 1, #self.rows do
        local r = self.rows[i]
        r:UnregisterAllEvents()
        wipe(r.st)
        r:Hide()
    end
    local n = MaxHealers(c)
    GUI:SetMoverSize(MOVER, g.w, n * g.h + (n - 1) * g.spacing)
    f:SetShown(#list > 0)
    self.live = (#list > 0) and not preview
    self:SyncTick()
end

-- coalesced rebuild (roster / role / zone changes). rosterOnly: may keep
-- the rows when the healer roster is unchanged (any other caller in the
-- same window makes it a full pass)
local function QueueFire()
    HM.pending = false
    local full = HM.queueFull
    HM.queueFull = nil
    if GT:IsEnabled() then HM:Refresh(not full) end
end

function HM:Queue(rosterOnly)
    if not rosterOnly then self.queueFull = true end
    if self.pending then return end
    self.pending = true
    C_Timer.After(0.1, QueueFire)
end

-------------------------------------------------------------------------------
-- Ticker (0.1 s): coalesced power updates (valueDirty), aura rescans every
-- 0.25 s (UNIT_AURA marks rows dirty) and the 1 s safety refresh
-------------------------------------------------------------------------------
local acc, auraAcc = 0, 0
local function OnTick(elapsed)
    elapsed = elapsed or 0
    acc = acc + elapsed
    auraAcc = auraAcc + elapsed
    local full = acc >= 1
    if full then acc = 0 end
    local aura = auraAcc >= 0.25
    if aura then auraAcc = 0 end
    for _, r in ipairs(HM.rows) do
        local st = r.st
        if st.unit and r:IsShown() then
            if aura and st.auraDirty then HM:UpdateDrinking(r) end
            if full or st.valueDirty then
                st.valueDirty = nil
                HM:UpdateValue(r)
            end
        end
    end
end

function HM:SyncTick()
    if self.live and GT:IsEnabled() then
        if not GUI.Tick:Has(GT.TICK_HM) then GUI.Tick:Add(GT.TICK_HM, OnTick, 0.1) end
    else
        GUI.Tick:Remove(GT.TICK_HM)
    end
end

-------------------------------------------------------------------------------
-- Part interface
-------------------------------------------------------------------------------
local REBUILD = {
    GROUP_ROSTER_UPDATE = true, PLAYER_ROLES_ASSIGNED = true, PLAYER_ENTERING_WORLD = true,
    ZONE_CHANGED_NEW_AREA = true, CHALLENGE_MODE_START = true, CHALLENGE_MODE_COMPLETED = true,
    CHALLENGE_MODE_RESET = true,
}

local function NextInspectLater() HM:NextInspect() end

function HM:OnEvent(event, arg1)
    if not C().enabled then return end
    if REBUILD[event] then
        self:Queue(true)
    elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
        if arg1 and arg1 ~= "player" and not issecretvalue(arg1) then
            local guid = Plain(SafeCall(UnitGUID, arg1))
            if guid then self.specCache[guid] = nil end
        end
        self:Queue()
    elseif event == "INSPECT_READY" then
        self:OnInspectReady(arg1)
    elseif event == "PLAYER_REGEN_ENABLED" then
        -- inspects are not urgent: off the regen frame (combat queue replay
        -- and many module handlers run there); NextInspect re-checks combat
        C_Timer.After(1, NextInspectLater)
    end
end

function HM:Enable()
    if C().enabled then self:Build() end
end

function HM:Disable()
    GUI.Tick:Remove(GT.TICK_HM)
    self.live = false
    self.rosterSig = nil      -- rows are unbound below: the next refresh rebinds
    wipe(self.queue)
    self.inspecting = nil
    if GUI.inspectOwner == "HealerMana" then GUI.inspectOwner = nil end
    for _, r in ipairs(self.rows) do
        r:UnregisterAllEvents()
        wipe(r.st)
        r:Hide()
    end
    if self.frame then self.frame:Hide() end
    if self.holder then GUI:SetMoverEnabled(MOVER, false) end
end

-------------------------------------------------------------------------------
-- Edit Mode "Elements" list: switch the tracker on / off there (also while
-- it is off)
-------------------------------------------------------------------------------
if GUI.RegisterOptionalMover then
    GUI:RegisterOptionalMover({
        key = MOVER, label = LABEL, category = "Group Trackers",
        desc = "Mana of the healers in your group or raid.",
        page = "grouptrackers", tab = "healermana",
        isEnabled = function() return GUI.db and C().enabled and true or false end,
        setEnabled = function(on)
            C().enabled = on and true or false
            GT:Refresh()
        end,
        isAvailable = function()
            if not GT:IsEnabled() then return false, "Module Group Trackers is off" end
            return true
        end,
    })
end
