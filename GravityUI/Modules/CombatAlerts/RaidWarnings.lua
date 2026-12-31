-------------------------------------------------------------------------------
-- GravityUI - Combat Alerts: Raid Warnings
-- Big on-screen message when a group member puts down something the group
-- can use: Soulwell, Summoning Ritual, Feast, Repair Bot, Refreshment Table,
-- Demonic Gateway, Mage Portal and own extra spells ("Soulwell created by
-- Name"). Up to N stacked messages that fade in, hold and fade out.
--
-- Sources (each one deduplicated: same spell + same player within 3 s):
--   * your own casts (UNIT_SPELLCAST_SUCCEEDED of "player")
--   * casts of the other group members, read directly when the game reveals
--     the spell (own small unit-event frames, two units each). Inside
--     encounters / Mythic+ the spell ID of others is a secret value in
--     Midnight -> those casts are simply not seen.
--   * GravityUI users (v1 and v2) send "RW:<spellID>:<category>" on the
--     addon prefix "GravityUI" when they cast one of these spells - the same
--     message as v1 and its macro for players without the addon.
--
-- Midnight 12.x: spell IDs, names, addon message fields may be secret.
-- Secret values are never compared or concatenated: the player's name only
-- travels into SetFormattedText; dedupe / class lookup need a plain name and
-- are skipped otherwise. Addon messages are not sent while the game blocks
-- addon chat (C_ChatInfo.InChatMessagingLockdown).
-------------------------------------------------------------------------------
local _, GUI = ...
local CA = GUI:GetModule("CombatAlerts")
if not CA then return end

local Plain, Bool, Call = CA.Plain, CA.Bool, CA.Call
local issecretvalue = issecretvalue or function() return false end
local GetTime, pcall, type, ipairs, pairs, tonumber = GetTime, pcall, type, ipairs, pairs, tonumber

local PREFIX = "GravityUI"
local DEDUPE = 3

local A = CA:RegisterAlert({
    key = "raidwarn", label = "Raid Warnings", order = 40,
    desc = "A message when a group member puts down a Soulwell, Feast, Repair Bot, Portal ...",
    dynamic = true,                   -- options tab rebuilds itself (custom spell list)
    mover = { key = "CA_RaidWarn", label = "Raid Warnings", w = 420, h = 32, default = { "CENTER", "CENTER", 0, 190 } },
    defaults = {
        enabled = true,
        inParty = true,
        inRaid = true,
        events = {
            soulwell = true, ritual = true, feast = true, repair = true,
            magetable = true, gateway = true, portal = false, extra = true,
        },
        customSpells = {},            -- [spellID] = category
        detectGroup = true,           -- read the casts of other members directly (when not secret)
        broadcast = true,             -- tell GravityUI users about my own casts
        receive = true,               -- show what GravityUI users send
        icon = true,                  -- spell icon in front of the message
        classColor = true,
        color = { 1, 1, 0, 1 },
        font = "", outline = "global", size = 24,
        hold = 3, fadeIn = 0.2, fadeOut = 0.5,
        maxLines = 3, spacing = 4,
        grow = "DOWN",
        strata = "HIGH",
        sound = "None", soundChannel = "Master",
    },
})

-------------------------------------------------------------------------------
-- Spells
-------------------------------------------------------------------------------
A.CATEGORIES = {
    { key = "soulwell",  label = "Soulwells",                 text = "Soulwell created by %s" },
    { key = "ritual",    label = "Summoning Rituals",         text = "Summoning Ritual started by %s" },
    { key = "feast",     label = "Feasts",                    text = "{spell} placed by %s" },
    { key = "repair",    label = "Repair Bots",               text = "{spell} placed by %s" },
    { key = "magetable", label = "Refreshment Tables (Mage)", text = "Refreshment Table created by %s" },
    { key = "gateway",   label = "Demonic Gateways",          text = "Demonic Gateway placed by %s" },
    { key = "portal",    label = "Mage Portals",              text = "Portal: {spell} opened by %s" },
    { key = "extra",     label = "Other spells (custom / macro)", text = "{spell} used by %s" },
}
local CAT = {}
for _, c in ipairs(A.CATEGORIES) do CAT[c.key] = c end

-- spell ID -> category (same list as GravityUI v1)
local TRACKED = {}
local function Track(cat, ids) for _, id in ipairs(ids) do TRACKED[id] = cat end end
Track("soulwell", { 29893 })
Track("ritual", { 698 })
Track("magetable", { 190336 })
Track("gateway", { 111771 })
Track("repair", { 67826, 199109, 199115, 126459, 161414, 261602, 300203, 22700, 44389, 54710 })
-- group portals only (the mage's Portal flyouts; personal teleports open nothing)
Track("portal", { 10059, 11416, 11417, 11418, 11419, 11420,            -- Stormwind, Ironforge, Orgrimmar, Undercity, Darnassus, Thunder Bluff
    32266, 32267, 33691, 35717, 49360, 49361,                          -- Exodar, Silvermoon (TBC), Shattrath x2, Theramore, Stonard
    53142, 88345, 88346, 120146, 132620, 132626,                       -- Dalaran (Northrend), Tol Barad x2, Ancient Dalaran, Vale x2
    176244, 176246, 224871, 281400, 281402,                            -- Warspear, Stormshield, Dalaran (Broken Isles), Boralus, Dazar'alor
    344597, 395289, 446534, 1259194 })                                 -- Oribos, Valdrakken, Dornogal, Silvermoon City (Midnight)
Track("feast", { 201351, 201352, 259409, 259410, 297048, 308458, 308462, 327706, 327821, 383063, 382426, 396092,
    433066, 462213, 242745, 266985, 127892,
    1259657, 1278915, 1259658, 1278929, 1237104, 1278909, 1259659, 1278895 })   -- Midnight feasts
A.TRACKED = TRACKED

function A:Category(spellID)
    local c = TRACKED[spellID]
    if c then return c end
    local custom = self:DB().customSpells
    if not (custom and next(custom)) then return nil end   -- untracked casts: no string per cast
    c = custom[spellID] or custom[tostring(spellID)]
    if c and CAT[c] then return c end
    return nil
end

local function SpellName(id)
    local name = C_Spell and Plain(Call(C_Spell.GetSpellName, id))
    if type(name) ~= "string" or name == "" then return nil end
    return name
end

local function SpellIcon(id)
    local icon = C_Spell and Plain(Call(C_Spell.GetSpellTexture, id))
    return icon or 134400
end

-------------------------------------------------------------------------------
-- Lines
-------------------------------------------------------------------------------
A.lines, A.active = {}, {}

local function NewLine(parent)
    local l = CreateFrame("Frame", nil, parent)
    l:EnableMouse(false)
    local fs = l:CreateFontString(nil, "OVERLAY")
    GUI.Theme:ApplyFont(fs, 24, "OUTLINE")
    fs:SetPoint("CENTER")
    fs:SetWordWrap(false)
    l.text = fs
    local icon = l:CreateTexture(nil, "OVERLAY")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetPoint("RIGHT", fs, "LEFT", -6, 0)
    icon:Hide()
    l.icon = icon
    local ag = l:CreateAnimationGroup()
    local fin = ag:CreateAnimation("Alpha")
    fin:SetFromAlpha(0); fin:SetToAlpha(1); fin:SetOrder(1)
    local hold = ag:CreateAnimation("Alpha")
    hold:SetFromAlpha(1); hold:SetToAlpha(1); hold:SetOrder(2)
    local fout = ag:CreateAnimation("Alpha")
    fout:SetFromAlpha(1); fout:SetToAlpha(0); fout:SetOrder(3)
    ag:SetScript("OnFinished", function() A:Release(l) end)
    l.anim, l.fadeIn, l.holdAnim, l.fadeOut = ag, fin, hold, fout
    l:Hide()
    return l
end

function A:Prepare()
    if self.container then return end
    local holder = self:Holder()
    local c = CreateFrame("Frame", nil, holder)
    c:SetAllPoints(holder)
    c:EnableMouse(false)
    self.container = c
end

function A:LineHeight()
    return math.ceil((self:DB().size or 24) + 8)
end

function A:StyleLine(l)
    local db = self:DB()
    CA:StyleText(l.text, db)
    l.text:SetTextColor(CA.Color(db.color, { 1, 1, 0, 1 }))
    local s = math.floor((db.size or 24) * 1.0)
    l.icon:SetSize(s, s)
    l.fadeIn:SetDuration(math.max(0.01, db.fadeIn or 0.2))
    l.holdAnim:SetDuration(math.max(0.1, db.hold or 3))
    l.fadeOut:SetDuration(math.max(0.01, db.fadeOut or 0.5))
end

function A:Line(i)
    local l = self.lines[i]
    if not l then
        l = NewLine(self.container)
        self.lines[i] = l
        self:StyleLine(l)
    end
    return l
end

function A:Style()
    local db = self:DB()
    self.container:SetFrameStrata(CA.Strata(db.strata))
    for _, l in ipairs(self.lines) do self:StyleLine(l) end
    self:SetHolderSize(math.max(320, (db.size or 24) * 18), self:LineHeight())
    self:Layout()
end

function A:Layout()
    local db = self:DB()
    local lh, gap = self:LineHeight(), db.spacing or 4
    local w = self.holderW or 420
    local dir = (db.grow == "UP") and 1 or -1
    for i, l in ipairs(self.active) do
        l:ClearAllPoints()
        l:SetSize(w, lh)
        l:SetPoint("CENTER", self.container, "CENTER", 0, dir * (i - 1) * (lh + gap))
    end
end

function A:Release(l)
    l.anim:Stop()
    l:Hide()
    l.busy = nil
    for i, x in ipairs(self.active) do
        if x == l then table.remove(self.active, i) break end
    end
    self:Layout()
end

function A:ClearLines()
    for _, l in ipairs(self.lines) do
        l.anim:Stop()
        l:Hide()
        l.busy = nil
    end
    wipe(self.active)
    self.samples = nil
end

function A:FreeLine()
    local max = math.max(1, math.min(10, self:DB().maxLines or 3))
    while #self.active >= max do self:Release(self.active[#self.active]) end
    local i = 1
    while true do
        local l = self:Line(i)
        if not l.busy then return l end
        i = i + 1
    end
end

local function Escape(s) return (s:gsub("%%", "%%%%")) end

-- format with "%s" = player; the (plain) spell name is baked in escaped,
-- the player's name (maybe secret) only goes through SetFormattedText
function A:SetMessage(l, spellID, cat, name, classFile)
    local db = self:DB()
    local c = CAT[cat] or CAT.extra
    local fmt = c.text
    local hex = db.classColor and CA.ClassHex(classFile) or nil
    if hex then fmt = fmt:gsub("%%s", function() return "|cff" .. hex .. "%s|r" end) end
    local sname = SpellName(spellID)
    -- portals: the text brings its own "Portal:" ("Portal: Orgrimmar" -> "Orgrimmar")
    if cat == "portal" and sname then
        local _, e = sname:find(":%s*")
        if not e then _, e = sname:find("\239\188\154%s*") end   -- full-width colon (zhCN / zhTW)
        if e and e < #sname then sname = sname:sub(e + 1) end
    end
    local spell = Escape(sname or c.label)
    fmt = fmt:gsub("{spell}", function() return spell end)
    if not pcall(l.text.SetFormattedText, l.text, fmt, name) then
        l.text:SetText(SpellName(spellID) or c.label)
    end
    if db.icon then
        l.icon:SetTexture(SpellIcon(spellID))
        l.icon:Show()
    else
        l.icon:Hide()
    end
end

-- animated: real casts / test button; static: Edit Mode samples
function A:Push(spellID, cat, name, classFile, static)
    local l = self:FreeLine()
    self:StyleLine(l)
    self:SetMessage(l, spellID, cat, name, classFile)
    l.busy = true
    table.insert(self.active, 1, l)
    self:Layout()
    l.anim:Stop()
    l:SetAlpha(1)
    l:Show()
    if not static then l.anim:Play() end
end

local SAMPLES = {
    { 29893, "soulwell", "Destrolock", "WARLOCK" },
    { 1259657, "feast", "Restodruid", "DRUID" },
    { 67826, "repair", "Protwarrior", "WARRIOR" },
    { 190336, "magetable", "Frostmage", "MAGE" },
    { 698, "ritual", "Afflilock", "WARLOCK" },
}

function A:ShowSamples()
    self:ClearLines()
    local n = math.min(3, math.max(1, math.min(10, self:DB().maxLines or 3)))
    for i = n, 1, -1 do
        local s = SAMPLES[i]
        self:Push(s[1], s[2], s[3], s[4], true)
    end
    self.samples = true
end

-------------------------------------------------------------------------------
-- Filters, dedupe, display
-------------------------------------------------------------------------------
function A:ContextAllowed()
    local db = self:DB()
    if IsInRaid() then return db.inRaid and true or false end
    if IsInGroup() then return db.inParty and true or false end
    return false
end

A.recent = {}
-- true = the same spell of the same player was shown just now
function A:Duplicate(spellID, who)
    local key = spellID .. ":" .. (who or "?")
    local now = GetTime()
    for k, t in pairs(self.recent) do
        if now - t > 30 then self.recent[k] = nil end
    end
    if self.recent[key] and now - self.recent[key] < DEDUPE then return true end
    self.recent[key] = now
    return false
end

-- name: may be secret (screen only); plainShort: plain short name or nil
function A:Announce(spellID, cat, name, plainShort, classFile)
    if GUI:IsUnlocked() or not self:ContextAllowed() then return end
    local db = self:DB()
    if db.events and db.events[cat] == false then return end
    if self:Duplicate(spellID, plainShort) then return end
    if self.samples then self:ClearLines() end
    if name == nil then name = UNKNOWN or "Unknown" end
    self:Push(spellID, cat, name, classFile)
    CA:PlaySound(db.sound, db.soundChannel, "raidwarn", 1)
end

-------------------------------------------------------------------------------
-- Comms (same message as GravityUI v1)
-------------------------------------------------------------------------------
local function GroupChannel()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return nil
end

local function Lockdown()
    return C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and Bool(Call(C_ChatInfo.InChatMessagingLockdown), true)
end

function A:Broadcast(spellID, cat)
    if not (self:DB().broadcast and C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    if Lockdown() then return end
    local ch = GroupChannel()
    if not ch then return end
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, ("RW:%d:%s"):format(spellID, cat), ch)
end

local function MyNames()
    local name = Plain(UnitName("player"))
    local realm = Plain(Call(GetNormalizedRealmName))
    return name, (name and realm) and (name .. "-" .. realm) or nil
end

local function OnAddonMessage(self, _, prefix, message, _, sender)
    if prefix == nil or message == nil or sender == nil then return end
    if issecretvalue(prefix) or issecretvalue(message) or issecretvalue(sender) then return end
    if prefix ~= PREFIX or type(message) ~= "string" or type(sender) ~= "string" then return end
    if not self:DB().receive then return end
    local idText, catText = message:match("^RW:(%d+):?(%a*)")
    local spellID = tonumber(idText)
    if not spellID then return end
    local me, meFull = MyNames()
    if sender == me or sender == meFull then return end
    local cat = self:Category(spellID)
        or (catText ~= "" and CAT[catText] and catText)
        or "extra"
    local short = sender:match("^([^%-]+)") or sender
    self:Announce(spellID, cat, short, short, self.classOf[short])
end

-------------------------------------------------------------------------------
-- Casts
-------------------------------------------------------------------------------
local function OnOwnCast(self, _, _, _, spellID)
    spellID = Plain(spellID)
    if type(spellID) ~= "number" or not IsInGroup() then return end
    local cat = self:Category(spellID)
    if not cat then return end
    local name = UnitName("player")
    local plain = Plain(name)
    self:Announce(spellID, cat, name, plain, CA.class)
    self:Broadcast(spellID, cat)
end

local function OnGroupCast(_, _, unit, _, spellID)
    spellID = Plain(spellID)
    if not unit or type(spellID) ~= "number" then return end
    local cat = A:Category(spellID)
    if not cat then return end
    local name = UnitName(unit)
    A:Announce(spellID, cat, name, Plain(name), Plain(select(2, UnitClass(unit))))
end

-- other members: party1-4 / raid1-40 without yourself
function A:GroupUnits()
    local list = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local u = "raid" .. i
            if Plain(UnitIsUnit(u, "player")) ~= true then list[#list + 1] = u end
        end
    elseif IsInGroup() then
        for i = 1, GetNumGroupMembers() - 1 do list[#list + 1] = "party" .. i end
    end
    return list
end

A.watchers = {}
A.classOf = {}

function A:Unwatch()
    self.watchSig = nil
    for _, f in ipairs(self.watchers) do f:UnregisterAllEvents() end
end

-- class colors for names that arrive by addon message + direct cast frames
function A:Scan()
    wipe(self.classOf)
    local units = self:GroupUnits()
    for _, u in ipairs(units) do
        local n, c = Plain(UnitName(u)), Plain(select(2, UnitClass(u)))
        if type(n) == "string" and c then self.classOf[n] = c end
    end
    if not (self.running and self:DB().detectGroup) then
        self:Unwatch()
        return
    end
    -- same units as last time: the frames already listen
    local sig = table.concat(units, ",")
    if sig == self.watchSig then return end
    self.watchSig = sig
    local n = 0
    for i = 1, #units, 2 do
        n = n + 1
        local f = self.watchers[n]
        if not f then
            f = CreateFrame("Frame")
            f:SetScript("OnEvent", OnGroupCast)
            self.watchers[n] = f
        end
        f:UnregisterAllEvents()
        if units[i + 1] then
            f:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", units[i], units[i + 1])
        else
            f:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", units[i])
        end
    end
    for i = n + 1, #self.watchers do self.watchers[i]:UnregisterAllEvents() end
end

-- roster updates come in bursts: one scan for all of them
local rosterQueued = false
local function RosterScan()
    rosterQueued = false
    if A.running then A:Scan() end
end

local function OnRoster(self, event)
    if event ~= "GROUP_ROSTER_UPDATE" then self:Scan() return end
    if rosterQueued then return end
    rosterQueued = true
    C_Timer.After(0.2, RosterScan)
end

function A:Start()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix and not self.prefixed then
        self.prefixed = pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    end
    GUI:RegisterEvent("CHAT_MSG_ADDON", self, OnAddonMessage)
    GUI:RegisterEvent("GROUP_ROSTER_UPDATE", self, OnRoster)
    GUI:RegisterEvent("PLAYER_ENTERING_WORLD", self, OnRoster)
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", self, OnOwnCast, "player")
    self:Scan()
end

function A:Stop()
    GUI:UnregisterAllEvents(self)
    GUI:UnregisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", self)
    self:Unwatch()
    wipe(self.recent)
    self:ClearLines()
end

function A:Apply()
    if not self.container then return end
    self:Style()
    if self.running then self:Scan() end   -- "read casts directly" may have changed
    if self:InEditMode() then
        self:ShowSamples()
    elseif self.samples then
        self:ClearLines()
    else
        self:Layout()
    end
end

-- options "Test": one more sample message, like a real one (sound included)
local testIndex = 0
function A:Test()
    self:Style()
    if self.samples then self:ClearLines() end
    testIndex = testIndex % #SAMPLES + 1
    local s = SAMPLES[testIndex]
    self:Push(s[1], s[2], s[3], s[4])
    CA:PlaySound(self:DB().sound, self:DB().soundChannel)
end

-------------------------------------------------------------------------------
-- Custom spells
-------------------------------------------------------------------------------
function A:AddCustom(id, cat)
    id = tonumber(id)
    if not id or id <= 0 or not CAT[cat] then return false end
    if not SpellName(id) then
        CA:Print(("Unknown spell ID %d."):format(id))
        return false
    end
    self:DB().customSpells[id] = cat
    return true
end

function A:RemoveCustom(id)
    local list = self:DB().customSpells
    list[id] = nil
    list[tostring(id)] = nil
end

function A:CustomList()
    local out = {}
    for id, cat in pairs(self:DB().customSpells or {}) do
        local n = tonumber(id)
        if n then out[#out + 1] = { id = n, cat = CAT[cat] and cat or "extra" } end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

-------------------------------------------------------------------------------
-- Options (page tab "Raid Warnings" + Edit Mode panel)
-------------------------------------------------------------------------------
local MACRO = '/run C_ChatInfo.SendAddonMessage("GravityUI","RW:SPELL_ID",IsInGroup(2)and"INSTANCE_CHAT"or IsInRaid()and"RAID"or"PARTY")'

local CAT_ITEMS = {}
for _, c in ipairs(A.CATEGORIES) do CAT_ITEMS[#CAT_ITEMS + 1] = { value = c.key, text = c.label } end
A.newCat = "feast"

local function SpellRow(W, parent, width, entry, onRemove)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 26)
    local tex = f:CreateTexture(nil, "ARTWORK")
    tex:SetSize(22, 22)
    tex:SetPoint("LEFT", 0, 0)
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    tex:SetTexture(SpellIcon(entry.id))
    local fs = W:Text(f, 12)
    fs:SetPoint("LEFT", tex, "RIGHT", 8, 0)
    fs:SetText(("%s  |cFF808080%d  -  %s|r"):format(SpellName(entry.id) or "Unknown spell", entry.id, CAT[entry.cat].label))
    local b = W:Button(f, "Remove", 80, 20, onRemove, "danger")
    b:SetPoint("RIGHT", 0, 0)
    f.layoutHeight = 26
    return f
end

function A:Sections(L, O, edit, D)
    local W = GUI.Widgets
    local r = O.Ref(self)
    local ev = O.Ref(self, "events")
    local S = L:Section("Raid Warnings")
    S:Toggle("Enable raid warnings", O.Get(r, "enabled"), O.Set(self, r, "enabled"),
        "A message when a group member puts down a Soulwell, Feast, Repair Bot, Refreshment Table, Portal ...")
    S:Button(nil, "Test", function() self:RunTest() end, nil, "Adds a sample message (sound included).")
    S:Button(nil, "Clear messages", function() self:ClearLines() end)
    if not edit then S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end) end
    O.Note(S, "Only in a party or raid. Not Blizzard's /rw raid warnings - those are untouched.")

    S = L:Section("Group Types")
    S:Toggle("In a party", O.Get(r, "inParty"), O.Set(self, r, "inParty"))
    S:Toggle("In a raid", O.Get(r, "inRaid"), O.Set(self, r, "inRaid"))

    S = L:Section("Events")
    for _, c in ipairs(self.CATEGORIES) do
        -- Forever: warlocks have no Demonic Gateway
        if not (GUI.isForever and c.key == "gateway") then
            S:Toggle(c.label, O.Get(ev, c.key), O.Set(self, ev, c.key))
        end
    end

    S = L:Section("Detection")
    S:Toggle("Read group casts directly", O.Get(r, "detectGroup"), O.Set(self, r, "detectGroup"),
        "Sees the casts of every member, also without GravityUI - as long as the game reveals the spell "
        .. "(not inside boss encounters / Mythic+ in Midnight).")
    S:Toggle("Tell GravityUI users about my casts", O.Get(r, "broadcast"), O.Set(self, r, "broadcast"),
        "Sends a short addon message to your group when you cast one of these spells.")
    S:Toggle("Show messages of GravityUI users", O.Get(r, "receive"), O.Set(self, r, "receive"),
        "Also from older GravityUI versions and from the macro below.")
    if not edit then
        S:Edit("Macro for players without GravityUI", function() return MACRO end, function() end, true,
            "Replace SPELL_ID with the spell's ID. Addon messages are blocked while the game locks addon chat "
            .. "(boss encounters, Mythic+).")
    end

    S = L:Section("Message")
    S:Toggle("Spell icon", O.Get(r, "icon"), O.Set(self, r, "icon"))
    S:Toggle("Class color for player names", O.Get(r, "classColor"), O.Set(self, r, "classColor"))
    S:Color("Text color", O.CGet(r, "color"), O.CSet(self, r, "color"), true)

    S = L:Section("Display")
    O.Font(S, self, r, 12, 64)
    S:Slider("Display duration", 1, 10, 0.5, O.Get(r, "hold"), O.Set(self, r, "hold"), "Seconds at full alpha.", "%.1f s")
    S:Slider("Fade in", 0, 1, 0.05, O.Get(r, "fadeIn"), O.Set(self, r, "fadeIn"), nil, "%.2f s")
    S:Slider("Fade out", 0, 2, 0.05, O.Get(r, "fadeOut"), O.Set(self, r, "fadeOut"), nil, "%.2f s")
    S:Slider("Max. messages", 1, 10, 1, O.Get(r, "maxLines"), O.Set(self, r, "maxLines"),
        "Messages shown at the same time; the oldest makes room.")
    S:Slider("Message spacing", 0, 20, 1, O.Get(r, "spacing"), O.Set(self, r, "spacing"))
    S:Dropdown("Stacking", { { value = "DOWN", text = "Newest on top" }, { value = "UP", text = "Newest at the bottom" } },
        O.Get(r, "grow"), O.Set(self, r, "grow"))
    O.Strata(S, self, r)

    S = L:Section("Sound")
    O.Sound(S, self, r, "sound", "Sound", "Plays with every message.")
    S:Dropdown("Sound channel", CA.CHANNELS, O.Get(r, "soundChannel"), O.Set(self, r, "soundChannel"))

    if edit or not D then return end
    local function Re() C_Timer.After(0, function() D:Rebuild() end) end
    S = L:Section("Custom Spells")
    S:Dropdown("Category for new spells", CAT_ITEMS, function() return self.newCat end, function(v) self.newCat = v end)
    S:Edit("Add spell ID", function() return "" end, function(v)
        local added = false
        for id in tostring(v or ""):gmatch("%d+") do
            if self:AddCustom(id, self.newCat) then added = true end
        end
        if added then Re() end
    end, false, "Type a spell ID and press Enter (several IDs: separate them with spaces or commas).")
    local list = self:CustomList()
    if #list == 0 then O.Note(S, "No own spells yet. The built-in list covers Soulwells, Rituals, Feasts, Repair Bots, "
        .. "Refreshment Tables, Demonic Gateways and Mage Portals.") end
    for _, e in ipairs(list) do
        local id = e.id
        S:Custom(nil, SpellRow(W, S, S:GetWidth() - 28, e, function() self:RemoveCustom(id); Re() end), true)
    end
end
