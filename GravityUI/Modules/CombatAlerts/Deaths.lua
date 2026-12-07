-------------------------------------------------------------------------------
-- GravityUI - Combat Alerts: Deaths
-- On-screen message when a group / raid member dies ("Name died!", name in
-- class color), up to N stacked messages that fade in, hold and fade out.
--
-- Detection (Midnight 12.x, no combat log): UNIT_HEALTH / UNIT_FLAGS /
-- UNIT_CONNECTION per group unit (own small frames, RegisterUnitEvent, two
-- units each) + a roster scan. A member counts as dead when
-- UnitIsDeadOrGhost answers a plain true; a secret answer leaves the last
-- known state untouched (no message, no reset). Only the alive -> dead
-- transition announces, once per member; being alive again re-arms it.
-- Members already dead when first seen (joining, loading screen) are not
-- announced.
--   * Feign Death: hunters are checked with UnitIsFeignDeath; feigning or an
--     unreadable answer = not dead.
--   * Spirit of Redemption: while the priest's spirit buff is readable the
--     state is left alone; the death is announced when the spirit ends.
--   * Released ghosts stay "dead" (no second message), offline players are
--     skipped.
-- Names: UnitName may be secret in restricted content; the screen still
-- shows it (SetFormattedText takes secret values), class color needs a
-- plain class. Chat output needs a plain name and is skipped otherwise, and
-- also while the game blocks addon chat (C_ChatInfo.InChatMessagingLockdown).
-------------------------------------------------------------------------------
local _, GUI = ...
local CA = GUI:GetModule("CombatAlerts")
if not CA then return end

local T = GUI.Theme
local Plain, Bool, Call = CA.Plain, CA.Bool, CA.Call
local issecretvalue = issecretvalue or function() return false end
local GetTime, pcall, type, ipairs = GetTime, pcall, type, ipairs

local A = CA:RegisterAlert({
    key = "deaths", label = "Deaths", order = 30,
    desc = "A message when a group or raid member dies.",
    mover = { key = "CA_Deaths", label = "Death Announcer", w = 400, h = 32, default = { "CENTER", "CENTER", 0, 140 } },
    defaults = {
        enabled = false,
        inDungeon = true,             -- 5-player instances
        inRaid = true,                -- raid instances
        inGroup = true,               -- any other group / raid (open world, delves, arenas, battlegrounds, scenarios)
        includeSelf = true,           -- your own death
        format = "%s died!",
        classColor = true,
        color = { 1, 1, 1, 1 },
        icon = false,                 -- skull icon in front of the message
        font = "", outline = "global", size = 24,
        hold = 3, fadeIn = 0.15, fadeOut = 0.4,
        maxLines = 5, spacing = 4,
        grow = "DOWN",                -- newest on top, older below (UP: older above)
        strata = "HIGH",
        sound = "None", soundChannel = "Master",
        wipeMute = true,              -- no sound for mass deaths (more than 3 within 5 s)
        chat = "DISABLED",            -- DISABLED | SELF | PARTY | RAID | AUTO
    },
})

local SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local SPIRIT_OF_REDEMPTION = 27827
local DEBOUNCE = 2
local TEST_PLAYERS = {
    { "Shadowpriest", "PRIEST" }, { "Protwarrior", "WARRIOR" }, { "Frostmage", "MAGE" }, { "Restodruid", "DRUID" },
    { "Havocdh", "DEMONHUNTER" }, { "Blooddk", "DEATHKNIGHT" }, { "Retpaladin", "PALADIN" }, { "Mistweaver", "MONK" },
    { "Eleshaman", "SHAMAN" }, { "Destrolock", "WARLOCK" }, { "Presevoker", "EVOKER" }, { "Beastmaster", "HUNTER" },
    { "Outlawrogue", "ROGUE" },
}
A.CHAT = {
    { value = "DISABLED", text = "Disabled" }, { value = "SELF", text = "Only me (chat frame)" },
    { value = "PARTY", text = "Party chat" }, { value = "RAID", text = "Raid chat" }, { value = "AUTO", text = "Automatic (instance / raid / party)" },
}
A.GROW = { { value = "DOWN", text = "Newest on top" }, { value = "UP", text = "Newest at the bottom" } }

-------------------------------------------------------------------------------
-- Lines
-------------------------------------------------------------------------------
A.lines, A.active = {}, {}

local function NewLine(parent)
    local l = CreateFrame("Frame", nil, parent)
    l:EnableMouse(false)
    local fs = l:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(fs, 24, "OUTLINE")
    fs:SetPoint("CENTER")
    fs:SetWordWrap(false)
    l.text = fs
    local icon = l:CreateTexture(nil, "OVERLAY")
    icon:SetTexture(SKULL)
    icon:SetPoint("RIGHT", fs, "LEFT", -6, 0)
    icon:Hide()
    l.icon = icon
    local ag = l:CreateAnimationGroup()
    local a1 = ag:CreateAnimation("Alpha")
    a1:SetFromAlpha(0); a1:SetToAlpha(1); a1:SetOrder(1)
    local a2 = ag:CreateAnimation("Alpha")
    a2:SetFromAlpha(1); a2:SetToAlpha(1); a2:SetOrder(2)
    local a3 = ag:CreateAnimation("Alpha")
    a3:SetFromAlpha(1); a3:SetToAlpha(0); a3:SetOrder(3)
    ag:SetScript("OnFinished", function() A:Release(l) end)
    l.anim, l.fadeIn, l.holdAnim, l.fadeOut = ag, a1, a2, a3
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

function A:Line(i)
    local l = self.lines[i]
    if not l then
        l = NewLine(self.container)
        self.lines[i] = l
        self:StyleLine(l)
    end
    return l
end

function A:StyleLine(l)
    local db = self:DB()
    CA:StyleText(l.text, db)
    l.text:SetTextColor(CA.Color(db.color))
    local s = math.floor((db.size or 24) * 0.9)
    l.icon:SetSize(s, s)
    l.fadeIn:SetDuration(math.max(0.01, db.fadeIn or 0.15))
    l.holdAnim:SetDuration(math.max(0.1, db.hold or 3))
    l.fadeOut:SetDuration(math.max(0.01, db.fadeOut or 0.4))
end

function A:Style()
    local db = self:DB()
    self.container:SetFrameStrata(CA.Strata(db.strata))
    for _, l in ipairs(self.lines) do self:StyleLine(l) end
    local lh = self:LineHeight()
    local w = math.max(300, (db.size or 24) * 16)
    self:SetHolderSize(w, lh)
    self:Layout()
end

-- newest first; line 1 sits on the holder, the others stack away from it
function A:Layout()
    local db = self:DB()
    local lh, gap = self:LineHeight(), db.spacing or 4
    local w = self.holderW or 400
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
end

function A:FreeLine()
    local max = math.max(1, math.min(10, self:DB().maxLines or 5))
    while #self.active >= max do self:Release(self.active[#self.active]) end
    local i = 1
    while true do
        local l = self:Line(i)
        if not l.busy then return l end
        i = i + 1
    end
end

-- name may be secret: it only travels through SetFormattedText
local function SplitFormat(fmt)
    if type(fmt) ~= "string" or not fmt:find("%s", 1, true) then fmt = "%s died!" end
    local i = fmt:find("%s", 1, true)
    return fmt:sub(1, i - 1), fmt:sub(i + 2)
end

local function Escape(s) return (s:gsub("%%", "%%%%")) end

function A:SetMessage(l, name, classFile)
    local db = self:DB()
    local pre, post = SplitFormat(db.format)
    local hex = db.classColor and CA.ClassHex(classFile) or nil
    local open, close = hex and ("|cff" .. hex) or "", hex and "|r" or ""
    -- the user's text is a format string like in v1 ("%%" = %); broken ones are shown literally
    if not pcall(l.text.SetFormattedText, l.text, pre .. open .. "%s" .. close .. post, name) then
        pcall(l.text.SetFormattedText, l.text, Escape(pre) .. open .. "%s" .. close .. Escape(post), name)
    end
    l.icon:SetShown(db.icon and true or false)
end

-- animated: real deaths / test button; static: Edit Mode samples
function A:Push(name, classFile, static)
    local l = self:FreeLine()
    self:StyleLine(l)
    self:SetMessage(l, name, classFile)
    l.busy = true
    table.insert(self.active, 1, l)
    self:Layout()
    l.anim:Stop()
    l:SetAlpha(1)
    l:Show()
    if not static then l.anim:Play() end
end

function A:ShowSamples()
    self:ClearLines()
    local n = math.min(3, math.max(1, math.min(10, self:DB().maxLines or 5)))
    for i = n, 1, -1 do
        local p = TEST_PLAYERS[i]
        self:Push(p[1], p[2], true)
    end
    self.samples = true
end

-------------------------------------------------------------------------------
-- Sound / chat
-------------------------------------------------------------------------------
local wipeStart, wipeCount = 0, 0
local WIPE_WINDOW, WIPE_LIMIT = 5, 3

function A:Sound()
    local db = self:DB()
    if GUI.Media:Sound(db.sound) == nil then return end
    local now = GetTime()
    if now - wipeStart > WIPE_WINDOW then
        wipeStart, wipeCount = now, 1
    else
        wipeCount = wipeCount + 1
    end
    if db.wipeMute and wipeCount > WIPE_LIMIT then return end
    CA:PlaySound(db.sound, db.soundChannel, "deaths", 1.5)
end

local SendChat = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage

local function GroupChannel(pref)
    local inst = LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
    if pref == "PARTY" then
        local home = LE_PARTY_CATEGORY_HOME and IsInGroup(LE_PARTY_CATEGORY_HOME) or (not LE_PARTY_CATEGORY_HOME and IsInGroup())
        if home then return "PARTY" end
        if inst then return "INSTANCE_CHAT" end
        return nil
    end
    if pref == "RAID" then
        if IsInRaid() then return "RAID" end
        if inst then return "INSTANCE_CHAT" end
        if IsInGroup() then return "PARTY" end
        return nil
    end
    if inst then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return nil
end

function A:Chat(plainName, classFile)
    local mode = self:DB().chat
    if mode == "DISABLED" or not plainName then return end
    local pre, post = SplitFormat(self:DB().format)
    local hex = CA.ClassHex(classFile)
    if mode == "SELF" then
        CA:Print(pre .. (hex and ("|cff" .. hex .. plainName .. "|r") or plainName) .. post)
        return
    end
    if C_ChatInfo and Bool(Call(C_ChatInfo.InChatMessagingLockdown), true) then return end
    local channel = GroupChannel(mode)
    if not channel then
        CA:Print(pre .. plainName .. post)
        return
    end
    pcall(SendChat, (pre .. plainName .. post):sub(1, 255), channel)
end

-------------------------------------------------------------------------------
-- Detection
-------------------------------------------------------------------------------
A.state, A.recent = {}, {}

function A:ContextAllowed()
    local db = self:DB()
    local inInstance, itype = IsInInstance()
    if Bool(inInstance) then
        itype = Plain(itype)
        if itype == "party" then return db.inDungeon and true or false end
        if itype == "raid" then return db.inRaid and true or false end
        return db.inGroup and true or false
    end
    return (IsInGroup() or IsInRaid()) and db.inGroup and true or false
end

local function UnitKey(unit)
    local guid = Plain(UnitGUID(unit))
    return guid or unit
end

-- true dead | false alive | nil cannot tell right now
local function DeadState(unit)
    if not Bool(UnitExists(unit)) then return nil end
    if Bool(UnitIsPlayer(unit), true) and Plain(UnitIsConnected(unit)) == false then return nil end
    local dead = UnitIsDeadOrGhost(unit)
    if dead == nil then return false end
    if issecretvalue(dead) then return nil end
    if not dead then return false end
    local class = Plain(select(2, UnitClass(unit)))
    if class == nil or class == "HUNTER" then
        local feign = Call(UnitIsFeignDeath, unit)
        if feign ~= nil then
            if issecretvalue(feign) then return nil end
            if feign then return false end
        end
    end
    if class == "PRIEST" and C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName then
        local name = C_Spell and Plain(Call(C_Spell.GetSpellName, SPIRIT_OF_REDEMPTION))
        if name then
            local aura = Call(C_UnitAuras.GetAuraDataBySpellName, unit, name, "HELPFUL")
            if aura ~= nil and not issecretvalue(aura) then return nil end
        end
    end
    return true
end

function A:Announce(unit, key)
    local now = GetTime()
    if self.recent[key] and now - self.recent[key] < DEBOUNCE then return end
    self.recent[key] = now
    for k, t in pairs(self.recent) do
        if now - t > 10 then self.recent[k] = nil end
    end
    if not self:ContextAllowed() or GUI:IsUnlocked() then return end
    local name = UnitName(unit)
    local classFile = select(2, UnitClass(unit))
    local plain = Plain(name)
    if name == nil then name, plain = UNKNOWN or "Unknown", UNKNOWN or "Unknown" end
    if self.samples then self:ClearLines(); self.samples = nil end
    self:Push(name, Plain(classFile))
    self:Sound()
    self:Chat(plain, Plain(classFile))
end

-- token -> state key (GUID or token), rebuilt by Scan on roster changes, so
-- the per-health-tick path needs no UnitGUID call
local tokenKey = {}
local rosterQueued = false

function A:Process(unit, initial)
    -- fast path (UNIT_HEALTH of 39 raid members): a member known alive who
    -- is still not dead / ghost (plain false) changes nothing - the full
    -- check below would also end in state = false. Only while the token map
    -- is current (no roster scan pending); secret / nil / true answers and
    -- unknown tokens take the full path.
    if not initial and not rosterQueued then
        local k = tokenKey[unit]
        if k and self.state[k] == false then
            local raw = UnitIsDeadOrGhost(unit)
            if not issecretvalue(raw) and raw == false then return end
        end
    end
    local dead = DeadState(unit)
    if dead == nil then return end
    local key = UnitKey(unit)
    local was = self.state[key]
    self.state[key] = dead
    if initial or was == nil then return end
    if dead and was == false then self:Announce(unit, key) end
end

-- tracked units: player (optional) + party1-4 / raid1-40 without yourself
function A:Units()
    local list = {}
    if self:DB().includeSelf then list[1] = "player" end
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

-- own unit-event frames, two units each (RegisterUnitEvent filters per frame)
A.watchers = {}
local UNIT_EVENTS = { "UNIT_HEALTH", "UNIT_FLAGS", "UNIT_CONNECTION" }

local function OnUnitEvent(_, _, unit)
    if unit then A:Process(unit) end
end

function A:Watch(units)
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
            f:SetScript("OnEvent", OnUnitEvent)
            self.watchers[n] = f
        end
        f:UnregisterAllEvents()
        for _, e in ipairs(UNIT_EVENTS) do
            if units[i + 1] then f:RegisterUnitEvent(e, units[i], units[i + 1]) else f:RegisterUnitEvent(e, units[i]) end
        end
    end
    for i = n + 1, #self.watchers do self.watchers[i]:UnregisterAllEvents() end
end

function A:Unwatch()
    self.watchSig = nil
    for _, f in ipairs(self.watchers) do f:UnregisterAllEvents() end
end

function A:Scan(initial)
    local units = self:Units()
    self.scannedSelf = self:DB().includeSelf and true or false
    local seen = {}
    wipe(tokenKey)
    for _, u in ipairs(units) do
        if Bool(UnitExists(u)) then
            local key = UnitKey(u)
            seen[key] = true
            tokenKey[u] = key
            -- keyed by the token (secret GUID): the token may belong to someone
            -- else after a roster change, so only a fresh baseline is taken
            self:Process(u, initial or key == u)
        end
    end
    for key in pairs(self.state) do
        if not seen[key] then self.state[key] = nil end
    end
    self:Watch(units)
end

-- roster updates come in bursts: one scan for all of them
local function RosterScan()
    rosterQueued = false
    if A.running then A:Scan(false) end
end

local function OnEvent(self, event)
    if event == "PLAYER_ENTERING_WORLD" then
        self:Scan(true)
    elseif event == "GROUP_ROSTER_UPDATE" then
        if not rosterQueued then
            rosterQueued = true
            C_Timer.After(0.2, RosterScan)
        end
    elseif self:DB().includeSelf then   -- PLAYER_DEAD / PLAYER_ALIVE / PLAYER_UNGHOST
        self:Process("player")
    end
end

function A:Start()
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
        GUI:RegisterEvent(e, self, OnEvent)
    end
    wipe(self.state)
    self:Scan(true)
end

function A:Stop()
    GUI:UnregisterAllEvents(self)
    self:Unwatch()
    wipe(self.state)
    self:ClearLines()
    self.samples = nil
end

function A:Apply()
    if not self.container then return end
    self:Style()
    -- "your own death" changed: the tracked units change
    if self.running and (self:DB().includeSelf and true or false) ~= self.scannedSelf then self:Scan(true) end
    if self:InEditMode() then
        self:ShowSamples()
    elseif self.samples then
        self:ClearLines()
        self.samples = nil
    else
        self:Layout()
    end
end

-- options "Test": one more sample death, like a real one (sound + own chat frame only)
local testIndex = 0
function A:Test()
    self:Style()
    if self.samples then self:ClearLines(); self.samples = nil end
    testIndex = testIndex % #TEST_PLAYERS + 1
    local p = TEST_PLAYERS[testIndex]
    self:Push(p[1], p[2])
    self:Sound()
    if self:DB().chat ~= "DISABLED" then
        local pre, post = SplitFormat(self:DB().format)
        CA:Print("(test) " .. pre .. "|cff" .. (CA.ClassHex(p[2]) or "ffffff") .. p[1] .. "|r" .. post)
    end
end

-------------------------------------------------------------------------------
-- Options (page tab "Deaths" + Edit Mode panel)
-------------------------------------------------------------------------------
function A:Sections(L, O, edit)
    local r = O.Ref(self)
    local S = L:Section("Death Announcer")
    S:Toggle("Enable death announcer", O.Get(r, "enabled"), O.Set(self, r, "enabled"),
        "A message whenever a group or raid member dies.")
    S:Button(nil, "Test", function() self:RunTest() end, nil, "Adds a sample death (sound included; chat only to your own chat frame).")
    S:Button(nil, "Clear messages", function() self:ClearLines(); self.samples = nil end)
    if not edit then S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end) end
    O.Note(S, "Uses the members' health / dead state (no combat log). Feign Death and Spirit of Redemption are not "
        .. "reported as deaths; every member is announced once until resurrected.")

    S = L:Section("Triggers")
    S:Toggle("In dungeons", O.Get(r, "inDungeon"), O.Set(self, r, "inDungeon"))
    S:Toggle("In raids", O.Get(r, "inRaid"), O.Set(self, r, "inRaid"))
    S:Toggle("Always in a group / raid", O.Get(r, "inGroup"), O.Set(self, r, "inGroup"),
        "Open world, delves, arenas, battlegrounds and scenarios.")
    S:Toggle("Announce my own death", O.Get(r, "includeSelf"), O.Set(self, r, "includeSelf"))

    S = L:Section("Message")
    S:Edit("Message", O.Get(r, "format"), O.Set(self, r, "format"), true, "%s = the player's name, e.g. \"%s died!\".")
    S:Toggle("Class color for player names", O.Get(r, "classColor"), O.Set(self, r, "classColor"))
    S:Color("Text color", O.CGet(r, "color"), O.CSet(self, r, "color"), true)
    S:Toggle("Skull icon", O.Get(r, "icon"), O.Set(self, r, "icon"))

    S = L:Section("Display")
    O.Font(S, self, r, 12, 48)
    S:Slider("Display duration", 1, 10, 0.5, O.Get(r, "hold"), O.Set(self, r, "hold"), "Seconds at full alpha.", "%.1f s")
    S:Slider("Fade in", 0, 1, 0.05, O.Get(r, "fadeIn"), O.Set(self, r, "fadeIn"), nil, "%.2f s")
    S:Slider("Fade out", 0, 2, 0.05, O.Get(r, "fadeOut"), O.Set(self, r, "fadeOut"), nil, "%.2f s")
    S:Slider("Max. messages", 1, 10, 1, O.Get(r, "maxLines"), O.Set(self, r, "maxLines"),
        "Messages shown at the same time; the oldest makes room.")
    S:Slider("Message spacing", 0, 20, 1, O.Get(r, "spacing"), O.Set(self, r, "spacing"))
    S:Dropdown("Stacking", self.GROW, O.Get(r, "grow"), O.Set(self, r, "grow"))
    O.Strata(S, self, r)

    S = L:Section("Sound")
    O.Sound(S, self, r, "sound", "Sound", "Plays with every announced death.")
    S:Dropdown("Sound channel", CA.CHANNELS, O.Get(r, "soundChannel"), O.Set(self, r, "soundChannel"))
    S:Toggle("Mute during wipes", O.Get(r, "wipeMute"), O.Set(self, r, "wipeMute"),
        "No sound once more than 3 members died within 5 seconds.")

    if not edit then
        S = L:Section("Chat")
        S:Dropdown("Chat output", self.CHAT, O.Get(r, "chat"), O.Set(self, r, "chat"))
        O.Note(S, "Group chat is skipped while the game blocks addon chat messages (e.g. during boss encounters "
            .. "or Mythic+ in Midnight) and when the game hides the player's name.")
    end
end
