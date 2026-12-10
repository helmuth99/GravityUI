-------------------------------------------------------------------------------
-- GravityUI - Buff Reminder: raid status (from GravityUI v1, reworked)
--   One row per group member: ready check answer, durability, food, flask,
--   augment rune, weapon enhancement, vantus rune (raids) and the six raid
--   buffs. Buttons: announce what is missing to group chat, whisper each
--   player their missing items, refresh.
--
-- Where the data comes from (Midnight):
--   * buffs of group members: aura API, out of restricted moments only
--     (C_Secrets); a value that cannot be read is shown as "?" - never as
--     missing. Raid buffs / flasks stay readable through their spell IDs.
--   * durability and weapon enhancements of OTHER players are not readable
--     by any API: GravityUI users share theirs via addon messages (prefix
--     GUI2BR, out of combat, not during addon message lockdown). Durability
--     from LibOpenRaid (bundled by other addons) is used when present.
-------------------------------------------------------------------------------
local _, GUI = ...
local BR = GUI:GetModule("BuffReminder")
if not BR then return end

local T = GUI.Theme
local U = GUI.Utils
local Plain, Call = BR.Plain, BR.Call
local issecretvalue = BR.issecretvalue

local MOVER = "BR_RaidStatus"
BR.RAIDSTATUS_MOVER = MOVER
local PREFIX = "GUI2BR"
local PAD, TITLE_H, HEADER_H, STATUS_W, NAME_W = 6, 26, 22, 18, 112
local READY = "Interface\\RaidFrame\\ReadyCheck-Ready"
local NOTREADY = "Interface\\RaidFrame\\ReadyCheck-NotReady"
local WAITING = "Interface\\RaidFrame\\ReadyCheck-Waiting"

local RS = { rows = {}, members = {}, remote = {}, rc = {} }
BR.RS = RS

local function DB() return BR.DB().raidstatus end
local function LOR() return LibStub and LibStub("LibOpenRaid-1.0", true) end

-------------------------------------------------------------------------------
-- Columns
-------------------------------------------------------------------------------
local function IconSize()
    return math.max(12, (DB().rowHeight or 20) - 2)
end

local function Columns()
    local db, D = DB(), BR.Data
    local c = db.columns
    local cols = {}
    if c.durability then cols[#cols + 1] = { key = "dur", w = math.max(34, math.floor((db.fontSize or 12) * 3.2)), text = "Dur", label = "Durability" } end
    if c.food then cols[#cols + 1] = { key = "food", icon = D.FOOD_ICON, timed = true, label = "Food" } end
    if c.flask then cols[#cols + 1] = { key = "flask", icon = D.FLASK_ICON, timed = true, label = "Flask" } end
    if c.rune then cols[#cols + 1] = { key = "rune", icon = D.RUNE_ICON, label = D.RUNE_LABEL or "Augment rune" } end
    if c.weapon then cols[#cols + 1] = { key = "weapon", icon = D.WEAPON_ICON, timed = true, label = "Weapon enhancement" } end
    if c.vantus and RS.vantus then cols[#cols + 1] = { key = "vantus", icon = D.VANTUS_ICON, label = "Vantus rune" } end
    if c.buffs then
        for _, b in ipairs(D.RAID_BUFFS) do
            cols[#cols + 1] = { key = "buff:" .. b.key, buff = b, icon = BR:SpellIcon(b.spell), label = BR:SpellName(b.spell) }
        end
    end
    -- width = icon + spacing (+ timer width when the timer sits beside the icon)
    local icon, sp = IconSize(), math.max(0, db.iconSpacing or 2)
    local tw = (db.timer.pos == "beside") and BR:TimerWidth(db.timer) or 0
    for _, col in ipairs(cols) do
        col.w = col.w or (icon + sp + (col.timed and tw or 0))
    end
    return cols
end

-------------------------------------------------------------------------------
-- Comms (GravityUI users share durability + weapon state)
-------------------------------------------------------------------------------
local function Lockdown()
    if InCombatLockdown() then return true end
    local fn = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    if not fn then return false end
    local ok, v = pcall(fn)
    if not ok or issecretvalue(v) then return true end
    return v and true or false
end

local function MyDurability()
    local cur, max = 0, 0
    for slot = 1, 18 do
        local c, m = Call(GetInventoryItemDurability, slot)
        c, m = Plain(c), Plain(m)
        if c and m and m > 0 then cur, max = cur + c, max + m end
    end
    if max == 0 then return nil end
    return math.floor(cur / max * 100 + 0.5)
end

-- "1" enhanced, "0" missing, "-" no weapon in that slot ; minutes left
local function MyWeapon(slot)
    if not BR:WeaponCategory(slot) then return "-", 0 end
    local has, rem = BR.WeaponEnchant(slot)
    if has then return "1", math.floor((rem or 0) / 60) end
    return "0", 0
end

local lastSend = 0
function BR:SendRaidStatus(request)
    if not DB().share and not request then return end
    if Lockdown() then return end
    local channel = self:GroupChannel()
    if not channel or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    local msg
    if request then
        msg = "Q"
    else
        if GetTime() - lastSend < 2 then return end
        lastSend = GetTime()
        local mh, mhm = MyWeapon(16)
        local oh, ohm = MyWeapon(17)
        msg = ("S:%d:%s:%d:%s:%d"):format(MyDurability() or -1, mh, mhm, oh, ohm)
    end
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, channel)
end

local function OnAddonMessage(_, _, prefix, text, _, sender)
    if issecretvalue(prefix) or prefix ~= PREFIX or not BR:IsEnabled() then return end
    if type(text) ~= "string" or issecretvalue(text) or issecretvalue(sender) then return end
    local name = Ambiguate and Ambiguate(sender, "none") or sender
    if text == "Q" then
        if DB().share then C_Timer.After(0.5 + math.random() * 1.5, function() BR:SendRaidStatus() end) end
        return
    end
    local dur, mh, mhm, oh, ohm = text:match("^S:(%-?%d+):([01%-]):(%d+):([01%-]):(%d+)")
    if not dur then return end
    RS.remote[name] = { dur = tonumber(dur), mh = mh, mhm = tonumber(mhm), oh = oh, ohm = tonumber(ohm), t = GetTime() }
    if RS.frame and RS.frame:IsShown() then BR:ScanRaidStatus(true) end
end

-------------------------------------------------------------------------------
-- Scan
-------------------------------------------------------------------------------
local function MaxGroup()
    local _, itype, _, maxP = BR:InstanceInfo()
    if itype == "party" then return 1 end
    if itype == "raid" and maxP and maxP > 0 then return math.ceil(maxP / 5) end
    return 8
end

local function UnitFullName(unit)
    local n = Plain(Call(GetUnitName, unit, true))
    return type(n) == "string" and n or nil
end

local function Timed(state, info)
    if state and info and info.rem then
        return { s = (info.rem < (DB().warnMinutes or 10) * 60) and "low" or true, rem = info.rem }
    end
    return { s = state }
end

local function ScanUnit(unit, group)
    local D = BR.Data
    local m = { unit = unit, group = group or 1 }
    local full = UnitFullName(unit)
    m.full = full
    m.name = full and (Ambiguate and Ambiguate(full, "short") or full) or "?"
    local _, class = UnitClass(unit)
    m.class = Plain(class)
    m.online = Plain(UnitIsConnected(unit)) ~= false
    m.dead = Plain(UnitIsDeadOrGhost(unit)) and true or false
    m.isPlayer = UnitIsUnit(unit, "player")
    if not m.online then return m end

    -- food (Well Fed icon) / eating
    local fs, fi
    if GUI.isForever then fs, fi = BR:FvWellFed(unit)
    else fs, fi = BR:UnitAuraIcon(unit, D.WELL_FED_ICON) end
    m.food = Timed(fs, fi)
    if fs == false then
        for icon in pairs(D.EATING_ICONS) do
            if BR:UnitAuraIcon(unit, icon) then m.food = { s = "eating" } end
        end
    end
    m.flask = Timed(BR:UnitAura(unit, nil, D.FLASK_BUFFS))
    m.rune = { s = (BR:UnitAura(unit, nil, D.RUNE_BUFFS)) }
    if RS.vantus then m.vantus = { s = (BR:UnitAura(unit, nil, D.VANTUS_BUFFS)) } end
    m.buffs = {}
    for _, b in ipairs(D.RAID_BUFFS) do
        if GUI.isForever then m.buffs[b.key] = (BR:FamilyAura(unit, b))     -- rank families
        else m.buffs[b.key] = (BR:UnitAura(unit, nil, b.auraSet)) end
    end

    -- durability / weapon
    if m.isPlayer then
        m.dur = MyDurability()
        local mh, mhm = MyWeapon(16)
        local oh = MyWeapon(17)
        if mh == "0" or oh == "0" then
            m.weapon = { s = false }
        elseif mh == "1" then
            m.weapon = { s = (mhm < 10) and "low" or true, rem = mhm * 60 }
        end
    else
        local r = full and (RS.remote[full] or RS.remote[m.name])
        if r then
            m.dur = (r.dur and r.dur >= 0) and r.dur or nil
            if r.mh == "0" or r.oh == "0" then m.weapon = { s = false }
            elseif r.mh == "1" then m.weapon = { s = (r.mhm or 0) < 10 and "low" or true, rem = (r.mhm or 0) * 60 } end
            m.comms = true
        end
        if not m.dur then
            local lib = LOR()
            local gear = lib and lib.GetUnitGear and Call(lib.GetUnitGear, unit)
            if type(gear) == "table" and type(gear.durability) == "number" then m.dur = math.floor(gear.durability + 0.5) end
        end
    end
    return m
end

-- quick: coalesced (0.4 s). Aura changes only re-read the members whose
-- UNIT_AURA fired (partial); roster / comms / show / ready check changes and
-- partial scans older than FULL_AGE re-read everyone (timer texts of the
-- untouched rows are minutes, refreshed by those full passes).
local FULL_AGE = 30
local dirtyUnits = {}
local fullWanted = true
local lastFull = 0
local unitIndex = {}             -- unit -> index in RS.members

local function QuickFlush()
    RS.pending = false
    if RS.frame:IsShown() then BR:ScanRaidStatus(false, not fullWanted) end
end

function BR:ScanRaidStatus(quick, partial)
    if not RS.frame then return end
    if not partial then fullWanted = true end
    if quick then
        if RS.pending then return end
        RS.pending = true
        C_Timer.After(0.4, QuickFlush)
        return
    end
    if RS.test or GUI:IsUnlocked() then self:RenderRaidStatus() return end
    if partial and RS.members and next(unitIndex) and GetTime() - lastFull < FULL_AGE then
        self:BeginPass()
        for unit in pairs(dirtyUnits) do
            local i = unitIndex[unit]
            local old = i and RS.members[i]
            if old and old.unit == unit and UnitExists(unit) then RS.members[i] = ScanUnit(unit, old.group) end
        end
        wipe(dirtyUnits)
        self:RenderRaidStatus()
        return
    end
    fullWanted = false
    lastFull = GetTime()
    wipe(dirtyUnits)
    self:BeginPass()
    local P = self.pass
    RS.vantus = P.instanceType == "raid" and self.Data.VANTUS_ITEMS[P.instanceID] ~= nil
    local list = {}
    if IsInRaid() then
        local maxG = MaxGroup()
        for i = 1, (GetNumGroupMembers() or 0) do
            local _, _, sub = Call(GetRaidRosterInfo, i)
            sub = Plain(sub) or 1
            if sub <= maxG and UnitExists("raid" .. i) then list[#list + 1] = ScanUnit("raid" .. i, sub) end
        end
    else
        list[1] = ScanUnit("player", 1)
        for i = 1, (GetNumSubgroupMembers() or 0) do
            if UnitExists("party" .. i) then list[#list + 1] = ScanUnit("party" .. i, 1) end
        end
    end
    -- who can provide each raid buff
    RS.providers = {}
    for _, b in ipairs(self.Data.RAID_BUFFS) do
        for _, m in ipairs(list) do if m.class == b.class then RS.providers[b.key] = true end end
    end
    RS.members = list
    wipe(unitIndex)
    for i, m in ipairs(list) do unitIndex[m.unit] = i end
    self:RenderRaidStatus()
end

-------------------------------------------------------------------------------
-- Missing summary (announce / whisper / sorting)
-------------------------------------------------------------------------------
local function MissingOf(m)
    local out = {}
    if not m.online then return out end
    if m.food and (m.food.s == false) then out[#out + 1] = "food" end
    if m.flask and (m.flask.s == false) then out[#out + 1] = "flask" end
    if m.rune and m.rune.s == false then out[#out + 1] = GUI.isForever and "elixir" or "augment rune" end
    if m.weapon and m.weapon.s == false then out[#out + 1] = "weapon oil" end
    if m.vantus and m.vantus.s == false and DB().columns.vantus then out[#out + 1] = "vantus rune" end
    if m.dur and m.dur < (DB().durabilityWarn or 30) then out[#out + 1] = ("repair (%d%%)"):format(m.dur) end
    return out
end

local function MissingScore(m)
    local n = #MissingOf(m)
    if m.buffs then
        for k, v in pairs(m.buffs) do
            if v == false and RS.providers and RS.providers[k] then n = n + 0.1 end
        end
    end
    return n
end

local CLASS_ORDER = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, DEATHKNIGHT = 6, SHAMAN = 7,
                      MAGE = 8, WARLOCK = 9, MONK = 10, DRUID = 11, DEMONHUNTER = 12, EVOKER = 13 }

local function Sorted(list)
    local mode = DB().sort
    local out = {}
    for i, m in ipairs(list) do m.index = i out[#out + 1] = m end
    if mode == "name" then
        table.sort(out, function(a, b) return a.name < b.name end)
    elseif mode == "class" then
        table.sort(out, function(a, b)
            local ca, cb = CLASS_ORDER[a.class or ""] or 99, CLASS_ORDER[b.class or ""] or 99
            if ca ~= cb then return ca < cb end
            return a.name < b.name
        end)
    elseif mode == "missing" then
        for _, m in ipairs(out) do m.score = MissingScore(m) end
        table.sort(out, function(a, b)
            if a.score ~= b.score then return a.score > b.score end
            return a.index < b.index
        end)
    else
        table.sort(out, function(a, b)
            if a.group ~= b.group then return a.group < b.group end
            return a.index < b.index
        end)
    end
    return out
end

local function AnnounceChannel()
    local a = DB().announce
    if a == "raid" and IsInRaid() then return "RAID" end
    if a == "party" and IsInGroup() then return "PARTY" end
    if a == "instance" and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    return BR:GroupChannel()
end

function BR:AnnounceMissing()
    local channel = AnnounceChannel()
    if not channel then GUI:Print("Not in a group.") return end
    local byWhat, order = {}, {}
    for _, m in ipairs(RS.members) do
        for _, what in ipairs(MissingOf(m)) do
            local key = what:match("^repair") and "repair" or what
            if not byWhat[key] then byWhat[key] = {} order[#order + 1] = key end
            table.insert(byWhat[key], m.name)
        end
    end
    if #order == 0 then
        self:Chat(GUI.isForever and "Everyone has food, flask, elixir and weapon oil."
            or "Everyone has food, flask, rune and weapon oil.", channel)
        return
    end
    local lines = {}
    for _, key in ipairs(order) do
        local label = key == "repair" and "Repair" or ("Missing " .. key)
        local line = label .. ": " .. table.concat(byWhat[key], ", ")
        while #line > 250 do
            local cut = line:sub(1, 250):match("^.*(), ") or 250
            lines[#lines + 1] = line:sub(1, cut - 1)
            line = label .. ": " .. line:sub(cut + 2)
        end
        lines[#lines + 1] = line
    end
    for i, l in ipairs(lines) do
        if i == 1 then self:Chat(l, channel)
        else C_Timer.After((i - 1) * 0.3, function() BR:Chat(l, channel) end) end
    end
end

function BR:WhisperMissing()
    local n = 0
    for _, m in ipairs(RS.members) do
        local miss = MissingOf(m)
        if #miss > 0 and not m.isPlayer and m.full then
            n = n + 1
            local target, text = m.full, "Please check your consumables - missing: " .. table.concat(miss, ", ") .. "."
            C_Timer.After((n - 1) * 0.3, function() BR:Chat(text, "WHISPER", target) end)
        end
    end
    if n == 0 then GUI:Print("Nobody is missing anything.") end
end

-------------------------------------------------------------------------------
-- Widgets
-------------------------------------------------------------------------------
local function CellTooltip(self)
    local c = self.cellInfo
    if not c then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(c.label or "", 1, 1, 1)
    if c.text then GameTooltip:AddLine(c.text, 0.8, 0.8, 0.8, true) end
    GameTooltip:Show()
end

local function NewCell(row)
    local c = CreateFrame("Frame", nil, row)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    c.text = c:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(c.text, 10, "OUTLINE")
    c.shade = BR:NewShade(c, c.icon)
    c:EnableMouse(true)
    c:SetScript("OnEnter", CellTooltip)
    c:SetScript("OnLeave", GameTooltip_Hide)
    return c
end

local function NewRow(parent)
    local r = CreateFrame("Frame", nil, parent)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetTexture(GUI.Media.tex.white)
    r.bg:SetAllPoints()
    r.status = r:CreateTexture(nil, "ARTWORK")
    r.name = r:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(r.name, 12)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.cells = {}
    return r
end

local function Row(i)
    local r = RS.rows[i]
    if not r then
        r = NewRow(RS.body)
        RS.rows[i] = r
    end
    return r
end

local function StateText(st, timed)
    if st == nil then return "Unknown (not readable right now)" end
    if st == "eating" then return "Eating" end
    if st == false then return "Missing" end
    if timed then return "Active" end
    return "Active"
end

local function FillCell(c, col, m, size)
    local db = DB()
    c:SetSize(col.w, size)
    c.icon:ClearAllPoints()
    c.icon:SetPoint("LEFT", 0, 0)
    c.icon:SetSize(size - 2, size - 2)
    c.text:ClearAllPoints()
    c.text:SetTextColor(1, 1, 1)
    c.shade:Hide()
    c.icon:SetAlpha(1)
    c.icon:SetDesaturated(false)
    c.icon:SetVertexColor(1, 1, 1)
    local info = { label = (m.name or "") .. " - " .. col.label }
    if col.key == "dur" then
        c.icon:Hide()
        c.text:SetPoint("CENTER")
        T:ApplyFont(c.text, db.fontSize - 1)
        if m.dur then
            c.text:SetText(m.dur .. "%")
            if m.dur < 20 then c.text:SetTextColor(1, 0.2, 0.2)
            elseif m.dur < (db.durabilityWarn or 30) then c.text:SetTextColor(1, 0.8, 0.2)
            else c.text:SetTextColor(0.75, 0.75, 0.75) end
            info.text = m.dur .. "%" .. ((m.comms or m.isPlayer) and "" or " (LibOpenRaid)")
        else
            c.text:SetText("-")
            c.text:SetTextColor(0.5, 0.5, 0.5)
            info.text = "Unknown: only shared by players using GravityUI (or an addon with LibOpenRaid)."
        end
        c.cellInfo = info
        return
    end
    c.icon:Show()
    c.icon:SetTexture(col.icon)
    T:ApplyFont(c.text, math.max(8, db.fontSize - 2), "OUTLINE")
    c.text:SetText("")
    local st, rem
    if col.buff then
        st = m.buffs and m.buffs[col.buff.key]
        if not (RS.providers and RS.providers[col.buff.key]) and st ~= true then
            c.icon:SetAlpha(0.12)
            c.icon:SetDesaturated(true)
            info.text = "Nobody in the group can provide this buff."
            c.cellInfo = info
            return
        end
    else
        local d = m[col.key]
        st, rem = d and d.s, d and d.rem
        if col.key == "weapon" and d == nil and not m.isPlayer then
            info.text = "Unknown: only shared by players using GravityUI."
        end
    end
    if not m.online then st = nil end
    if st == nil then
        c.icon:SetAlpha(0.25)
        c.icon:SetDesaturated(true)
        c.text:SetPoint("CENTER", c.icon, "CENTER")
        c.text:SetText("?")
        c.text:SetTextColor(0.7, 0.7, 0.7)
    elseif st == false then
        c.icon:SetDesaturated(true)
        c.icon:SetAlpha(0.35)
        c.icon:SetVertexColor(1, 0.4, 0.4)
    elseif st == "eating" then
        c.icon:SetTexture(133950)
    end
    if rem and col.timed then
        BR:StyleTimer(c.text, c.shade, c.icon, db.timer, size - 2, true)
        c.text:SetText(BR.FmtTime(rem))
        if st == "low" then c.text:SetTextColor(1, 0.3, 0.3)
        elseif rem < (db.warnMinutes or 10) * 120 then c.text:SetTextColor(1, 0.78, 0.25) end
    end
    info.text = info.text or (StateText(st, col.timed) .. (rem and (" - " .. BR.FmtTime(rem) .. " left") or ""))
    c.cellInfo = info
end

-------------------------------------------------------------------------------
-- Render
-------------------------------------------------------------------------------
local function FakeMembers()
    local classes = { "WARRIOR", "PRIEST", "MAGE", "DRUID", "PALADIN", "EVOKER", "ROGUE", "SHAMAN" }
    if GUI.isForever then classes[6] = "HUNTER" end
    local names = { "Thorgrim", "Lumina", "Arcanis", "Fernleaf", "Valorian", "Chromie", "Shade", "Stormcall" }
    local list = {}
    for i, class in ipairs(classes) do
        local m = { name = names[i], class = class, online = i ~= 7, dead = i == 5, group = math.ceil(i / 5),
                    isPlayer = i == 1, buffs = {} }
        m.food = (i % 3 == 0) and { s = false } or { s = (i == 4) and "low" or true, rem = (i == 4) and 240 or 1800 }
        m.flask = (i % 4 == 0) and { s = false } or { s = true, rem = 3000 - i * 200 }
        m.rune = { s = i % 2 == 0 }
        m.weapon = (i == 6) and { s = nil } or { s = i ~= 3, rem = 1200 }
        m.dur = (i == 2) and 14 or (i == 6 and nil or 100 - i * 6)
        for j, b in ipairs(BR.Data.RAID_BUFFS) do m.buffs[b.key] = (i + j) % 5 ~= 0 end
        list[i] = m
        RS.rc[m.name] = (i == 3) and "notready" or ((i == 7) and "waiting" or "ready")
    end
    RS.providers = {}
    for _, b in ipairs(BR.Data.RAID_BUFFS) do RS.providers[b.key] = true end
    return list
end

function BR:RenderRaidStatus()
    if not RS.frame or not RS.frame:IsShown() then return end
    local db = DB()
    local preview = RS.test or GUI:IsUnlocked()
    local members = preview and FakeMembers() or RS.members
    if preview then RS.vantus = true end
    local cols = Columns()
    local rowH = math.max(14, db.rowHeight or 20)
    local width = PAD * 2 + STATUS_W + NAME_W
    for _, col in ipairs(cols) do width = width + col.w end
    width = math.max(width, 330)

    -- header
    RS.headers = RS.headers or {}
    local x = PAD + STATUS_W + NAME_W
    for i, col in ipairs(cols) do
        local h = RS.headers[i]
        if not h then
            h = NewCell(RS.header)
            RS.headers[i] = h
        end
        h:ClearAllPoints()
        h:SetPoint("LEFT", RS.header, "LEFT", x, 0)
        h:SetSize(col.w, HEADER_H)
        local bad, unknown = 0, 0
        for _, m in ipairs(members) do
            if m.online then
                local st
                if col.key == "dur" then st = m.dur and (m.dur >= (db.durabilityWarn or 30)) or nil
                elseif col.buff then
                    st = true
                    if RS.providers and RS.providers[col.buff.key] and m.buffs then st = m.buffs[col.buff.key] end
                else st = m[col.key] and m[col.key].s end
                if st == false then bad = bad + 1 elseif st == nil then unknown = unknown + 1 end
            end
        end
        h.icon:ClearAllPoints()
        h.text:ClearAllPoints()
        local iconSize = IconSize()
        local hs = math.min(HEADER_H - 6, iconSize)
        -- header icon sits exactly above the row icons of its column
        h.icon:SetPoint("LEFT", h, "LEFT", math.floor((iconSize - hs) / 2), 0)
        h.text:SetPoint("BOTTOMLEFT", h.icon, "BOTTOMRIGHT", -3, -2)
        T:ApplyFont(h.text, 10, "OUTLINE")
        if col.key == "dur" then
            h.icon:Hide()
            h.text:ClearAllPoints()
            h.text:SetPoint("CENTER")
            h.text:SetText(col.text)
            h.text:SetTextColor(T:Color("textDim"))
        else
            h.icon:Show()
            h.icon:SetSize(hs, hs)
            h.icon:SetTexture(col.icon)
            h.icon:SetDesaturated(false)
            h.icon:SetAlpha(1)
            h.icon:SetVertexColor(1, 1, 1)
            h.text:SetText(bad > 0 and tostring(bad) or "")
            h.text:SetTextColor(1, 0.3, 0.3)
        end
        h.cellInfo = { label = col.label, text = (bad > 0 and (bad .. " missing") or "Everyone OK")
            .. (unknown > 0 and (", " .. unknown .. " unknown") or "") }
        h:Show()
        x = x + col.w
    end
    for i = #cols + 1, #RS.headers do RS.headers[i]:Hide() end

    -- rows
    local sorted = Sorted(members)
    for i, m in ipairs(sorted) do
        local r = Row(i)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", RS.body, "TOPLEFT", 0, -(i - 1) * (rowH + 1))
        r:SetSize(width - PAD * 2, rowH)
        local cr, cg, cb = U.ClassColor(m.class)
        r.bg:SetVertexColor(cr, cg, cb, 0.16)
        r.status:ClearAllPoints()
        r.status:SetPoint("LEFT", 2, 0)
        r.status:SetSize(rowH - 6, rowH - 6)
        local rc = RS.rc[m.name]
        if not m.online then
            r.status:SetTexture("Interface\\CharacterFrame\\Disconnect-Icon")
            r.status:Show()
        elseif rc == "ready" then r.status:SetTexture(READY) r.status:Show()
        elseif rc == "notready" then r.status:SetTexture(NOTREADY) r.status:Show()
        elseif rc == "waiting" then r.status:SetTexture(WAITING) r.status:Show()
        else r.status:Hide() end
        T:ApplyFont(r.name, db.fontSize)
        r.name:ClearAllPoints()
        r.name:SetPoint("LEFT", STATUS_W + 2, 0)
        r.name:SetWidth(NAME_W - 6)
        r.name:SetText(m.name or "?")
        if not m.online then r.name:SetTextColor(0.5, 0.5, 0.5)
        elseif m.dead then r.name:SetTextColor(1, 0.25, 0.25)
        else r.name:SetTextColor(cr, cg, cb) end
        local cx = STATUS_W + NAME_W
        for j, col in ipairs(cols) do
            local c = r.cells[j]
            if not c then
                c = NewCell(r)
                r.cells[j] = c
            end
            c:ClearAllPoints()
            c:SetPoint("LEFT", r, "LEFT", cx, 0)
            FillCell(c, col, m, rowH)
            c:Show()
            cx = cx + col.w
        end
        for j = #cols + 1, #r.cells do r.cells[j]:Hide() end
        r:Show()
    end
    for i = #sorted + 1, #RS.rows do RS.rows[i]:Hide() end

    local height = TITLE_H + HEADER_H + PAD * 2 + math.max(1, #sorted) * (rowH + 1)
    RS.frame:SetSize(width, height)
    RS.frame:SetScale(db.scale or 1)
    GUI:SetMoverSize(MOVER, width * (db.scale or 1), height * (db.scale or 1))
    self:UpdateRaidStatusTitle()
end

function BR:UpdateRaidStatusTitle()
    if not RS.frame then return end
    local text
    local preview = RS.test or GUI:IsUnlocked()
    local members = preview and FakeMembers() or RS.members
    local ready, total, afk, notready = 0, 0, 0, 0
    for _, m in ipairs(members) do
        if m.online then
            total = total + 1
            local rc = RS.rc[m.name]
            if rc == "ready" then ready = ready + 1
            elseif rc == "notready" then notready = notready + 1
            elseif rc == "waiting" then afk = afk + 1 end
        end
    end
    if RS.rcActive then
        local left = RS.rcEnd and math.max(0, math.floor(RS.rcEnd - GetTime())) or 0
        text = ("%d/%d ready  |cff808080%ds|r"):format(ready, total, left)
    elseif RS.rcDone then
        if notready > 0 then text = ("|cffff4040%d not ready|r"):format(notready)
        elseif afk > 0 then text = ("|cffffd040%d AFK|r"):format(afk)
        else text = "|cff40ff40Everyone is ready|r" end
    else
        text = ("%d players"):format(total)
    end
    RS.info:SetText(text .. (preview and "  |cff808080(preview)|r" or ""))
end

-------------------------------------------------------------------------------
-- Show / hide
-------------------------------------------------------------------------------
function BR:ShowRaidStatus(manual)
    if not RS.frame then return end
    RS.previewShown = nil
    -- opened by hand outside Edit Mode: survives leaving Edit Mode later
    if manual and not GUI:IsUnlocked() then RS.manualShown = true end
    RS.frame:Show()
    if RS.hideTimer and manual then RS.hideTimer:Cancel(); RS.hideTimer = nil end
    self:ScanRaidStatus()
end

function BR:HideRaidStatus()
    if RS.hideTimer then RS.hideTimer:Cancel(); RS.hideTimer = nil end
    if RS.ticker then RS.ticker:Cancel(); RS.ticker = nil end
    RS.test = false
    RS.manualShown = nil
    if RS.frame then RS.frame:Hide() end
end

function BR:ToggleRaidStatus()
    if RS.frame and RS.frame:IsShown() then
        self:HideRaidStatus()
    elseif self:IsEnabled() and DB().enabled then
        self:ShowRaidStatus(true)
    end
end

local function HideLater(delay)
    if RS.hideTimer then RS.hideTimer:Cancel(); RS.hideTimer = nil end
    if not delay or delay <= 0 then return end
    RS.hideTimer = C_Timer.NewTimer(delay, function()
        RS.hideTimer = nil
        -- still in Edit Mode: try again shortly (closing then is our job)
        if GUI:IsUnlocked() then HideLater(2) return end
        BR:HideRaidStatus()
    end)
end

function BR:RaidStatusReadyCheck(initiator, timeLeft)
    self:SendRaidStatus()
    local db = DB()
    RS.test = false
    wipe(RS.rc)
    RS.rcActive, RS.rcDone = true, false
    RS.rcEnd = GetTime() + (timeLeft or 35)
    if self.pass then self.pass.units = nil end     -- the roster may have changed since the last pass
    for _, e in ipairs(self:Units()) do
        local full = UnitFullName(e.unit)
        local name = full and (Ambiguate and Ambiguate(full, "short") or full)
        if name then
            local st = Plain(Call(GetReadyCheckStatus, e.unit))
            RS.rc[name] = st or "waiting"
            if initiator and not issecretvalue(initiator) and (Ambiguate and Ambiguate(initiator, "short") == name) then
                RS.rc[name] = "ready"
            end
        end
    end
    local lib = LOR()
    if lib and lib.RequestAllData then pcall(lib.RequestAllData) end
    if not db.enabled or db.autoShow == "never" or not IsInGroup() then return end
    if db.autoShow == "leader" and not (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then return end
    if db.hideInCombat and InCombatLockdown() then return end
    if RS.hideTimer then RS.hideTimer:Cancel(); RS.hideTimer = nil end
    self:ShowRaidStatus()
    if RS.ticker then RS.ticker:Cancel() end
    RS.ticker = C_Timer.NewTicker(1, function()
        if not RS.rcActive then
            if RS.ticker then RS.ticker:Cancel(); RS.ticker = nil end
            return
        end
        BR:UpdateRaidStatusTitle()
    end)
end

function BR:RaidStatusConfirm(unit, isReady)
    if type(unit) ~= "string" or issecretvalue(unit) then return end
    local full = UnitFullName(unit)
    local name = full and (Ambiguate and Ambiguate(full, "short") or full)
    if name then RS.rc[name] = Plain(isReady) and "ready" or "notready" end
    if RS.frame and RS.frame:IsShown() then self:RenderRaidStatus() end
end

function BR:RaidStatusFinished()
    RS.rcActive, RS.rcDone = false, true
    if RS.frame and RS.frame:IsShown() then
        self:ScanRaidStatus()
        HideLater(DB().hideDelay)
    end
end

function BR:RaidStatusAura(unit)
    -- unit: "player" or a group token (filtered by the caller)
    if RS.frame and RS.frame:IsShown() and not RS.test then
        local u = unit
        -- the player's row is keyed by its group token in a raid
        if u == "player" then
            if not IsInRaid() then dirtyUnits.player = true end
            for token, i in pairs(unitIndex) do
                if RS.members[i] and RS.members[i].isPlayer then dirtyUnits[token] = true end
            end
        else
            dirtyUnits[u] = true
        end
        self:ScanRaidStatus(true, true)
    end
end

function BR:RaidStatusRoster()
    if RS.frame and RS.frame:IsShown() and not RS.test then self:ScanRaidStatus(true) end
end

function BR:RaidStatusEnterCombat()
    if DB().hideInCombat and RS.frame and RS.frame:IsShown() and not GUI:IsUnlocked() then self:HideRaidStatus() end
end

function BR:TestRaidStatus()
    if not RS.frame then return end
    RS.test = true
    RS.rcActive, RS.rcDone = true, false
    RS.rcEnd = GetTime() + 20
    RS.frame:Show()
    self:RenderRaidStatus()
    HideLater(25)
end

-------------------------------------------------------------------------------
-- Setup
-------------------------------------------------------------------------------
local function TitleButton(parent, text, w, fn, tip)
    local b = GUI.Widgets:Button(parent, text, w, 18, fn)
    if tip then GUI.Widgets:SetTooltip(b, text, tip) end
    return b
end

-- registered on every enable, removed on disable (BR:TeardownRaidStatus)
local function RegisterRaidStatusEvents()
    GUI:RegisterEvent("CHAT_MSG_ADDON", RS, OnAddonMessage)
    local countdownOK = not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid("START_PLAYER_COUNTDOWN")
    if countdownOK then GUI:RegisterEvent("START_PLAYER_COUNTDOWN", RS, function(_, _, _, timeRemaining)
        if not (BR:IsEnabled() and DB().hideOnPull and RS.frame:IsShown()) or GUI:IsUnlocked() then return end
        local t = Plain(timeRemaining)
        HideLater(math.max(0.1, (type(t) == "number" and t or 3) - 3))
    end) end
    -- answer requests / share when the gear changes
    GUI:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", RS, function()
        if BR:IsEnabled() and RS.frame:IsShown() then BR:ScanRaidStatus(true) end
    end)
end

function BR:TeardownRaidStatus()
    GUI:UnregisterAllEvents(RS)
end

function BR:SetupRaidStatus()
    if RS.frame then RegisterRaidStatusEvents() return end
    RS.holder = GUI:CreateMover(MOVER, "Raid Status", 420, 220, { "TOPLEFT", "TOPLEFT", 20, -80 })
    local f = CreateFrame("Frame", "GravityUI_RaidStatus", UIParent)
    f:SetPoint("TOPLEFT", RS.holder, "TOPLEFT")
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(40)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    GUI:Style(f, "window")
    f:Hide()
    RS.frame = f

    local title = CreateFrame("Frame", nil, f)
    title:SetPoint("TOPLEFT")
    title:SetPoint("TOPRIGHT")
    title:SetHeight(TITLE_H)
    title:EnableMouse(true)
    title:RegisterForDrag("LeftButton")
    title:SetScript("OnDragStart", function()
        if InCombatLockdown() then return end
        RS.holder:SetMovable(true)
        RS.holder:StartMoving()
    end)
    title:SetScript("OnDragStop", function()
        RS.holder:StopMovingOrSizing()
        RS.holder:SetUserPlaced(false)
        local l, t = RS.holder:GetLeft(), RS.holder:GetTop()
        if l and t then
            local s = RS.holder:GetEffectiveScale() / UIParent:GetEffectiveScale()
            GUI:SetMoverPosition(MOVER, { point = "TOPLEFT", rel = "UIParent", relPoint = "BOTTOMLEFT",
                x = l * s, y = t * s, auto = false })
        end
    end)
    local name = GUI.Widgets:AccentText(title, 13)
    name:SetPoint("LEFT", 8, 0)
    name:SetText("Raid Status")
    RS.info = title:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(RS.info, 11)
    RS.info:SetText("")
    RS.info:SetPoint("LEFT", name, "RIGHT", 10, 0)

    local close = TitleButton(title, "x", 20, function() BR:HideRaidStatus() end)
    close:SetPoint("RIGHT", -4, 0)
    local refresh = TitleButton(title, "Refresh", 58, function()
        BR:SendRaidStatus(true)
        BR:SendRaidStatus()
        local lib = LOR()
        if lib and lib.RequestAllData then pcall(lib.RequestAllData) end
        C_Timer.After(1.5, function() BR:ScanRaidStatus() end)
        BR:ScanRaidStatus()
    end, "Asks GravityUI users for their durability and weapon state and reads all buffs again.")
    refresh:SetPoint("RIGHT", close, "LEFT", -4, 0)
    local whisper = TitleButton(title, "Whisper", 58, function() BR:WhisperMissing() end,
        "Whispers every player what they are missing (food, flask, rune, weapon oil, repair).")
    whisper:SetPoint("RIGHT", refresh, "LEFT", -4, 0)
    local announce = TitleButton(title, "Announce", 64, function() BR:AnnounceMissing() end,
        "Posts who is missing what to group chat.")
    announce:SetPoint("RIGHT", whisper, "LEFT", -4, 0)
    RS.info:SetPoint("RIGHT", announce, "LEFT", -6, 0)
    RS.info:SetJustifyH("LEFT")

    RS.header = CreateFrame("Frame", nil, f)
    RS.header:SetPoint("TOPLEFT", PAD, -TITLE_H)
    RS.header:SetPoint("TOPRIGHT", -PAD, -TITLE_H)
    RS.header:SetHeight(HEADER_H)
    RS.body = CreateFrame("Frame", nil, f)
    RS.body:SetPoint("TOPLEFT", PAD, -(TITLE_H + HEADER_H + 2))
    RS.body:SetPoint("BOTTOMRIGHT", -PAD, PAD)

    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
    RegisterRaidStatusEvents()
    if self.EditTabs then GUI:SetMoverSettings(MOVER, self:EditTabs("raidstatus")) end
end

function BR:ApplyRaidStatus()
    if not RS.frame then return end
    local db = DB()
    GUI:SetMoverEnabled(MOVER, db.enabled and true or false)
    if GUI:IsUnlocked() and db.enabled then
        if not RS.frame:IsShown() then RS.previewShown = true end
        RS.frame:Show()
        self:RenderRaidStatus()
    elseif not GUI:IsUnlocked() and RS.frame:IsShown() then
        -- stale states must not keep the window: a ready check whose time ran
        -- out (missed READY_CHECK_FINISHED) and a test without its timer
        if RS.rcActive and not (RS.rcEnd and GetTime() < RS.rcEnd + 2) then
            RS.rcActive, RS.rcDone = false, true
        end
        if RS.test and not RS.hideTimer then RS.test = false end
        -- leaving Edit Mode: the window only stays for a running ready check,
        -- test mode or when it was opened by hand before entering Edit Mode
        if not RS.rcActive and not RS.test and not RS.manualShown and not RS.hideTimer then
            RS.previewShown = nil
            self:HideRaidStatus()
            return
        end
        if RS.test then self:RenderRaidStatus() else self:ScanRaidStatus() end
        if not db.enabled then self:HideRaidStatus() end
    end
end

-------------------------------------------------------------------------------
-- Edit Mode "Elements" list: switch the raid status window on / off there
-- (also while it is off)
-------------------------------------------------------------------------------
if GUI.RegisterOptionalMover then
    GUI:RegisterOptionalMover({
        key = MOVER, label = "Raid Status", category = "Buff Reminder",
        desc = "Raid window with buffs, consumables, durability and ready check state of every member.",
        page = "buffreminder", tab = "raidstatus",
        isEnabled = function() return GUI.db and DB().enabled and true or false end,
        setEnabled = function(on)
            DB().enabled = on and true or false
            BR:Apply()
        end,
        isAvailable = function()
            if not BR:IsEnabled() then return false, "Module Buff Reminder is off" end
            return true
        end,
    })
end
