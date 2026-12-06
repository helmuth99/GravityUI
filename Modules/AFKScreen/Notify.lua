-------------------------------------------------------------------------------
-- GravityUI v2 - AFK Screen: notifications while away
-- While the AFK screen is shown, important events are collected in a list on
-- the screen (icon, time, text), each one with its own switch, optional
-- sound (LibSharedMedia) and optional taskbar flash (FlashClientIcon).
-- Whispers count as unread until the screen is left; leaving prints a short
-- summary to the chat (optional).
--
-- Events that need an answer (queue pops, invites, ready check, summon,
-- resurrection, role check) hand over to A:HandleAction(), which closes the
-- screen or reveals Blizzard's dialog - even when their notification is
-- switched off. Nothing here accepts, declines or clicks anything.
--
-- Secret values (Midnight): chat messages and names may be secret (e.g. in
-- instances / encounters). They are never compared, concatenated or
-- formatted in Lua: such an entry keeps the raw values and hands them to
-- FontString:SetFormattedText; the chat summary shows a neutral line.
-------------------------------------------------------------------------------
local _, GUI = ...
local A = GUI:GetModule("AFKScreen")
if not A then return end

local T = GUI.Theme
local U = GUI.Utils
local issecretvalue = issecretvalue or function() return false end
local Plain, Bool, SafeCall = A.Plain, A.Bool, A.SafeCall
local pcall, select, type, unpack, GetTime, floor = pcall, select, type, unpack, GetTime, math.floor

local N = { entries = {}, unread = 0, rows = {}, throttle = {}, bf = {} }
A.Notify = N

local WHISPER = { 1, 0.5, 1 }
local DANGER = { 1, 0.35, 0.35 }
local MAX_STORED = 100

-------------------------------------------------------------------------------
-- Catalog (options build from it; order = options order)
--   action  : needs an answer -> A:HandleAction()
--   icon    : atlas / spell / file (first one that exists)
-------------------------------------------------------------------------------
N.EVENTS = {
    { key = "whisper", label = "Whispers", title = "Whisper", neutral = "New whisper message",
      desc = "Character and Battle.net whispers: sender (class colored when known) and message.",
      icon = { file = "Interface\\ChatFrame\\UI-ChatWhisperIcon" }, color = WHISPER },
    { key = "lfgProposal", label = "Dungeon / raid finder ready", title = "Group ready", neutral = "Your group is ready",
      action = true, icon = { atlas = "groupfinder-eye-single" } },
    { key = "roleCheck", label = "Role check", title = "Role check", neutral = "Confirm your role for the queue",
      action = true, icon = { atlas = "UI-LFG-RoleIcon-Generic" } },
    { key = "pvpReady", label = "PvP queue ready", title = "PvP ready", neutral = "Your PvP queue is ready",
      action = true, icon = { atlas = "UI-HUD-UnitFrame-Player-PVP-FFAIcon" } },
    { key = "partyInvite", label = "Group invite", title = "Group invite", neutral = "You were invited to a group",
      action = true, icon = { atlas = "groupfinder-icon-friend" } },
    { key = "premadeInvite", label = "Premade group invite (application accepted)", title = "Premade invite",
      neutral = "A premade group invited you", action = true, icon = { atlas = "groupfinder-icon-greencheckmark" } },
    { key = "applicant", label = "New applicants (your premade group)", title = "Applicant",
      neutral = "New applicant for your group", icon = { atlas = "UI-LFG-PendingMark" } },
    { key = "readyCheck", label = "Ready check", title = "Ready check", neutral = "A ready check was started",
      action = true, icon = { atlas = "UI-LFG-ReadyMark" } },
    { key = "summon", label = "Summon", title = "Summon", neutral = "Somebody summons you",
      action = true, icon = { atlas = "Raid-Icon-SummonPending" } },
    { key = "resurrect", label = "Resurrection", title = "Resurrection", neutral = "Somebody wants to resurrect you",
      action = true, icon = { spell = 2006 } },
    { key = "trade", label = "Trade", title = "Trade", neutral = "A trade was opened with you",
      icon = { file = "Interface\\Icons\\inv_misc_coin_01" } },
    { key = "duel", label = "Duel request", title = "Duel", neutral = "You were challenged to a duel",
      icon = { spell = 7266 } },
    { key = "guildInvite", label = "Guild invite", title = "Guild invite", neutral = "You were invited to a guild",
      icon = { atlas = "communities-icon-invitemail" } },
    { key = "combat", label = "Combat started", title = "Combat", neutral = "You entered combat",
      desc = "Combat always closes the AFK screen; this entry shows up in the summary (sound / flash still help).",
      icon = { atlas = "UI-HUD-UnitFrame-Player-CombatIcon" }, color = DANGER },
    { key = "attacked", label = "You are being attacked", title = "Attacked", neutral = "Something is attacking you",
      icon = { atlas = "UI-HUD-UnitFrame-Player-CombatIcon" }, color = DANGER },
}
local BY_KEY = {}
for _, d in ipairs(N.EVENTS) do BY_KEY[d.key] = d end
N.BY_KEY = BY_KEY

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local FALLBACK_ICON = 134400   -- question mark

local function SetIcon(tex, icon)
    tex:SetTexCoord(0, 1, 0, 1)
    if icon.atlas and C_Texture and C_Texture.GetAtlasInfo and SafeCall(C_Texture.GetAtlasInfo, icon.atlas) then
        tex:SetAtlas(icon.atlas)
        return
    end
    if icon.spell and C_Spell and C_Spell.GetSpellTexture then
        local id = SafeCall(C_Spell.GetSpellTexture, icon.spell)
        if Plain(id) and id then
            tex:SetTexture(id)
            tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            return
        end
    end
    if icon.file then
        tex:SetTexture(icon.file)
        return
    end
    tex:SetTexture(FALLBACK_ICON)
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end

-- Secret values are never tested for truth, compared or concatenated: every
-- check asks issecretvalue first and only looks at plain values.
-- Has: a value worth showing (secret = yes, it may hold text)
local function Has(v)
    if issecretvalue(v) then return true end
    return (type(v) == "string" and v ~= "") or type(v) == "number"
end

-- display name + whether there is one; secret values pass through untouched
local function Who(v)
    if issecretvalue(v) then return v, true end
    if type(v) ~= "string" or v == "" then return nil, false end
    if Ambiguate then v = Ambiguate(v, "short") end
    return v, true
end

local function ClassHex(class)
    if not Plain(class) or type(class) ~= "string" then return nil end
    local r, g, b = GUI.Colors:Class(class)
    if not r then return nil end
    return U.ToHex(r, g, b)
end

local classByName
local function ClassToken(localized)
    if not Plain(localized) or type(localized) ~= "string" then return nil end
    if not classByName then
        classByName = {}
        for token, n in pairs(LOCALIZED_CLASS_NAMES_MALE or {}) do classByName[n] = token end
        for token, n in pairs(LOCALIZED_CLASS_NAMES_FEMALE or {}) do classByName[n] = token end
    end
    return classByName[localized]
end

local function Hex(c) return U.ToHex(c[1], c[2], c[3]) end

local function TitleColor(def)
    if def.color then return def.color[1], def.color[2], def.color[3] end
    if def.action then return T:Accent() end
    return T:Color("text")
end

-------------------------------------------------------------------------------
-- Entries
-------------------------------------------------------------------------------
-- fmt: plain format string (nil = the neutral text); ... = values, may be secret
function N:Add(key, sample, fmt, ...)
    local def = BY_KEY[key]
    if not def then return end
    local n = fmt and select("#", ...) or 0
    local e = { key = key, def = def, time = A:ClockText(), fmt = fmt or def.neutral, args = { ... }, n = n,
                sample = sample, fresh = true }
    for i = 1, n do
        local v = e.args[i]
        if issecretvalue(v) then
            e.secret = true
        elseif v == nil then
            e.args[i] = "?"
        end
    end
    if not e.secret then
        local ok, text = pcall(string.format, e.fmt, unpack(e.args, 1, n))
        e.text = ok and text or def.neutral
    end
    if key == "whisper" then self.unread = self.unread + 1 end
    local list = self.entries
    list[#list + 1] = e
    if #list > MAX_STORED then table.remove(list, 1) end
    self:Render()
end

function N:Alert(key, ev, force)
    local now = GetTime()
    local last = self.throttle[key]
    if not force and last and now - last < 2 then return end
    self.throttle[key] = now
    if ev.sound and ev.sound ~= "None" then
        local path = GUI.Media:Sound(ev.sound)
        if path then PlaySoundFile(path, A:DB().notify.channel or "Master") end
    end
    if ev.flash and FlashClientIcon and not force then FlashClientIcon() end
end

-- options: "Test" button
function N:TestSound(key)
    local ev = A:DB().notify.events[key]
    if ev then self:Alert(key, ev, true) end
end

-- an event arrived while the screen is shown
function N:Fire(key, fmt, ...)
    local def = BY_KEY[key]
    if not def or not A.state.active then return end
    local db = A:DB().notify
    local ev = db.events[key]
    if db.enabled and ev and ev.enabled then
        self:Add(key, false, fmt, ...)
        self:Alert(key, ev)
    end
    if def.action then A:HandleAction() end
end

-------------------------------------------------------------------------------
-- Game events (registered only while the screen is shown)
-------------------------------------------------------------------------------
function N:OnWhisper(msg, sender, guid, bnID, isBN)
    local hex
    if isBN then
        if Plain(bnID) and C_BattleNet and C_BattleNet.GetAccountInfoByID then
            local info = SafeCall(C_BattleNet.GetAccountInfoByID, bnID)
            local game = Plain(info) and type(info) == "table" and info.gameAccountInfo or nil
            if type(game) == "table" then hex = ClassHex(ClassToken(game.className)) end
        end
    elseif Plain(guid) and type(guid) == "string" and guid ~= "" and GetPlayerInfoByGUID then
        local _, class = SafeCall(GetPlayerInfoByGUID, guid)
        hex = ClassHex(class)
    end
    -- Battle.net names are protected name strings: shown as they are
    local who, hasWho
    if isBN then
        who, hasWho = sender, Has(sender)
    else
        who, hasWho = Who(sender)
    end
    if not hasWho or not Has(msg) then
        self:Fire("whisper")
        return
    end
    local fmt = hex and ("|cff" .. hex .. "%s|r: %s") or "%s: %s"
    self:Fire("whisper", fmt, who, msg)
end

local H = {}

H.CHAT_MSG_WHISPER = function(self, msg, sender, ...)
    self:OnWhisper(msg, sender, (select(10, ...)), nil, false)
end

H.CHAT_MSG_BN_WHISPER = function(self, msg, sender, ...)
    self:OnWhisper(msg, sender, nil, (select(11, ...)), true)
end

H.LFG_PROPOSAL_SHOW = function(self)
    local ok, exists, _, _, _, name = pcall(GetLFGProposal)
    if ok and Bool(exists) and Plain(name) and type(name) == "string" and name ~= "" then
        self:Fire("lfgProposal", "%s is ready - enter now", name)
    else
        self:Fire("lfgProposal")
    end
end

H.LFG_ROLE_CHECK_SHOW = function(self)
    self:Fire("roleCheck")
end

H.UPDATE_BATTLEFIELD_STATUS = function(self, index)
    if not Plain(index) or type(index) ~= "number" or not GetBattlefieldStatus then return end
    local ok, status, mapName = pcall(GetBattlefieldStatus, index)
    if ok and Plain(status) and status == "confirm" then
        if self.bf[index] then return end   -- the event repeats while the queue waits
        self.bf[index] = true
        if Plain(mapName) and type(mapName) == "string" and mapName ~= "" then
            self:Fire("pvpReady", "%s is ready - enter now", mapName)
        else
            self:Fire("pvpReady")
        end
    else
        self.bf[index] = nil
    end
end

H.PARTY_INVITE_REQUEST = function(self, name)
    local who, has = Who(name)
    if has then self:Fire("partyInvite", "%s invites you to a group", who) else self:Fire("partyInvite") end
end

H.LFG_LIST_APPLICATION_STATUS_UPDATED = function(self, _, newStatus, _, groupName)
    if not Plain(newStatus) or newStatus ~= "invited" then return end
    if Has(groupName) then
        self:Fire("premadeInvite", "%s invited you - accept in the dialog", groupName)
    else
        self:Fire("premadeInvite")
    end
end

H.LFG_LIST_APPLICANT_LIST_UPDATED = function(self, newPending, newPendingWithData)
    if not (Bool(newPending) and Bool(newPendingWithData)) then return end
    if not (C_LFGList and C_LFGList.HasActiveEntryInfo and Bool(SafeCall(C_LFGList.HasActiveEntryInfo))) then return end
    local now = GetTime()
    if self.lastApplicant and now - self.lastApplicant < 5 then return end
    self.lastApplicant = now
    local _, active = SafeCall(C_LFGList.GetNumApplicants)
    if Plain(active) and type(active) == "number" and active > 0 then
        self:Fire("applicant", "New applicant for your group (%d pending)", active)
    else
        self:Fire("applicant")
    end
end

H.READY_CHECK = function(self, initiator)
    local who, has = Who(initiator)
    if has then self:Fire("readyCheck", "%s started a ready check", who) else self:Fire("readyCheck") end
end

H.CONFIRM_SUMMON = function(self)
    local info = C_SummonInfo or {}
    local who, has = Who(SafeCall(info.GetSummonConfirmSummoner))
    local area = SafeCall(info.GetSummonConfirmAreaName)
    if has and Has(area) then
        self:Fire("summon", "%s summons you to %s", who, area)
    elseif has then
        self:Fire("summon", "%s summons you", who)
    else
        self:Fire("summon")
    end
end

H.RESURRECT_REQUEST = function(self, inviter)
    local who, has = Who(inviter)
    if has then self:Fire("resurrect", "%s wants to resurrect you", who) else self:Fire("resurrect") end
end

H.TRADE_SHOW = function(self)
    local who, has = Who((SafeCall(UnitName, "NPC")))
    if has then self:Fire("trade", "%s opened a trade with you", who) else self:Fire("trade") end
end

H.DUEL_REQUESTED = function(self, name)
    local who, has = Who(name)
    if has then self:Fire("duel", "%s challenges you to a duel", who) else self:Fire("duel") end
end

H.GUILD_INVITE_REQUEST = function(self, inviter, guildName)
    local who, has = Who(inviter)
    if has and Has(guildName) then
        self:Fire("guildInvite", "%s invites you to <%s>", who, guildName)
    elseif has then
        self:Fire("guildInvite", "%s invites you to a guild", who)
    else
        self:Fire("guildInvite")
    end
end

function N:OnEvent(event, ...)
    local h = H[event]
    if h then h(self, ...) end
end

-- damage taken by the player (payload may be secret: then it is ignored)
function N:OnUnitCombat(_, _, action)
    if not Plain(action) or type(action) ~= "string" then return end
    if action == "HEAL" or action == "ENERGIZE" then return end
    local now = GetTime()
    if self.lastHit and now - self.lastHit < 10 then return end
    self.lastHit = now
    self:Fire("attacked", "Something is attacking you!")
end

function N:SetActive(on)
    if on == self.active then return end
    self.active = on
    for event in pairs(H) do
        if not on then
            GUI:UnregisterEvent(event, self)
        elseif A.ValidEvent(event) then
            GUI:RegisterEvent(event, self, "OnEvent")
        end
    end
    if on then
        if A.ValidEvent("UNIT_COMBAT") then GUI:RegisterUnitEvent("UNIT_COMBAT", self, "OnUnitCombat", "player") end
    else
        GUI:UnregisterUnitEvent("UNIT_COMBAT", self)
    end
end

-------------------------------------------------------------------------------
-- Session
-------------------------------------------------------------------------------
local function Enabled(key)
    local db = A:DB().notify
    local ev = db.events[key]
    return db.enabled and ev and ev.enabled
end

function N:AddSamples()
    local function Name(class, name)
        local hex = ClassHex(class)
        return hex and ("|cff" .. hex .. name .. "|r") or name
    end
    local samples = {
        { "whisper", "%s: %s", Name("SHAMAN", "Thrall"), "Are you coming to the raid tonight?" },
        { "applicant", "New applicant for your group (%d pending)", 2 },
        { "readyCheck", "%s started a ready check", "Jaina" },
        { "whisper", "%s: %s", Name("PALADIN", "Turalyon"), "Summons are up at the meeting stone." },
        { "summon", "%s summons you to %s", "Khadgar", "Dalaran" },
        { "lfgProposal", "%s is ready - enter now", "Random Dungeon" },
    }
    for _, s in ipairs(samples) do
        if Enabled(s[1]) then self:Add(s[1], true, unpack(s, 2)) end
    end
end

function N:Begin(preview)
    wipe(self.entries)
    wipe(self.throttle)
    wipe(self.bf)
    self.unread = 0
    self.lastApplicant, self.lastHit = nil, nil
    self:Layout()
    if preview then self:AddSamples() end
    self:SetActive(true)
    self:Render()
end

function N:Finish(wasPreview)
    self:SetActive(false)
    if not wasPreview and A:DB().notify.summary then self:PrintSummary() end
    wipe(self.entries)
    self.unread = 0
    if self.box then self.box:Hide() end
end

function N:PrintSummary()
    local list = self.entries
    local counts, order = {}, {}
    for _, e in ipairs(list) do
        if not e.sample then
            if not counts[e.key] then
                counts[e.key] = 0
                order[#order + 1] = e.key
            end
            counts[e.key] = counts[e.key] + 1
        end
    end
    if #order == 0 then return end
    local parts = {}
    for _, k in ipairs(order) do
        local c = counts[k]
        parts[#parts + 1] = (c > 1) and (c .. "x " .. BY_KEY[k].title) or BY_KEY[k].title
    end
    local mins = floor((GetTime() - (A.state.startTime or GetTime())) / 60)
    A:Print(("While you were away (%d min): %s"):format(mins, table.concat(parts, ", ")))
    local first = math.max(1, #list - 9)
    for i = first, #list do
        local e = list[i]
        if not e.sample then
            local text = (not e.secret and e.text) or e.def.neutral
            A:Print(("|cff808080%s|r |cff%s%s|r %s"):format(e.time, Hex({ TitleColor(e.def) }), e.def.title, text))
        end
    end
end

-------------------------------------------------------------------------------
-- List on the screen
-------------------------------------------------------------------------------
local function FS(parent, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(fs, 12)
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

function N:Build(parent)
    if self.box then return end
    local box = CreateFrame("Frame", nil, parent)
    box:SetFrameLevel(parent:GetFrameLevel() + 20)
    GUI:CreateBackdrop(box, { shadow = true })
    box.head = FS(box)
    box.head:SetPoint("TOPLEFT", 12, -10)
    box.badge = FS(box, "RIGHT")
    box.badge:SetPoint("TOPRIGHT", -12, -10)
    box.line = box:CreateTexture(nil, "ARTWORK")
    box.line:SetHeight(1)
    box.line:SetPoint("TOPLEFT", 10, -30)
    box.line:SetPoint("TOPRIGHT", -10, -30)
    box.empty = FS(box)
    box.more = FS(box)
    box:Hide()
    self.box = box
end

function N:Row(i)
    local r = self.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, self.box)
    r.flash = r:CreateTexture(nil, "BACKGROUND")
    r.flash:SetAllPoints()
    r.flash:SetColorTexture(1, 1, 1, 1)
    r.flash:SetAlpha(0)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetPoint("TOPLEFT", 4, -4)
    r.title = FS(r)
    r.title:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 0)
    r.time = FS(r, "RIGHT")
    r.time:SetPoint("TOPRIGHT", -4, -4)
    r.title:SetPoint("RIGHT", r.time, "LEFT", -6, 0)
    r.text = FS(r)
    r.text:SetWordWrap(true)
    r.text:SetJustifyV("TOP")
    r.text:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
    r.text:SetPoint("BOTTOMRIGHT", -4, 2)
    if r.text.SetMaxLines then r.text:SetMaxLines(2) end

    -- new entry: the row fades in and flashes once
    local fade = r:CreateAnimationGroup()
    local a = fade:CreateAnimation("Alpha")
    a:SetFromAlpha(0)
    a:SetToAlpha(1)
    a:SetDuration(0.35)
    r.fade = fade
    local flash = r.flash:CreateAnimationGroup()
    local fa = flash:CreateAnimation("Alpha")
    fa:SetFromAlpha(0.35)
    fa:SetToAlpha(0)
    fa:SetDuration(1.4)
    r.flashAnim = flash

    self.rows[i] = r
    return r
end

function N:Layout()
    local box = self.box
    if not box then return end
    local db = A:DB().notify
    local size = db.fontSize or 12
    self.rowH = math.max(34, size * 3 + 12)
    box:SetWidth(db.width or 380)
    box:ClearAllPoints()
    local parent = box:GetParent()
    if db.position == "TOPLEFT" then
        box:SetPoint("TOPLEFT", parent, "TOPLEFT", 30, -30)
    elseif db.position == "TOP" then
        box:SetPoint("TOP", parent, "TOP", 0, -30)
    else
        box:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -30, -30)
    end
end

local function SetEntryText(fs, e)
    if e.secret then
        if not pcall(fs.SetFormattedText, fs, e.fmt, unpack(e.args, 1, e.n)) then fs:SetText(e.def.neutral) end
    else
        fs:SetText(e.text or e.def.neutral)
    end
end

function N:Render()
    local box = self.box
    if not box then return end
    local adb = A:DB()
    local db = adb.notify
    if not db.enabled or not A.state.active then
        box:Hide()
        return
    end
    box:Show()
    local fcfg = adb.font
    local size = db.fontSize or 12
    local ar, ag, ab = T:Accent()

    local br, bg, bb = T:Color("bg")
    GUI:SetBackdropColor(box, br, bg, bb, 0.85)
    GUI:SetBorderColor(box, T:Color("border"))
    box.line:SetColorTexture(ar, ag, ab, 0.35)

    T:ApplyTextFont(box.head, fcfg, size + 1)
    box.head:SetTextColor(ar, ag, ab)
    box.head:SetText("NOTIFICATIONS")
    T:ApplyTextFont(box.badge, fcfg, size)
    box.badge:SetTextColor(WHISPER[1], WHISPER[2], WHISPER[3])
    if self.unread > 0 then
        box.badge:SetText(self.unread == 1 and "1 unread whisper" or (self.unread .. " unread whispers"))
    else
        box.badge:SetText("")
    end

    local list = self.entries
    local total = #list
    local shown = math.min(total, db.maxRows or 8)
    local rowH = self.rowH or 40
    local y = -36
    for i = 1, shown do
        local e = list[total - i + 1]
        local r = self:Row(i)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", box, "TOPLEFT", 8, y)
        r:SetPoint("RIGHT", box, "RIGHT", -8, 0)
        r:SetHeight(rowH)
        r.icon:SetSize(rowH - 8, rowH - 8)
        SetIcon(r.icon, e.def.icon)
        T:ApplyTextFont(r.title, fcfg, size)
        T:ApplyTextFont(r.time, fcfg, math.max(6, size - 1), nil, "textDim")
        T:ApplyTextFont(r.text, fcfg, size)
        r.title:SetTextColor(TitleColor(e.def))
        r.title:SetText(e.def.title)
        r.time:SetText(e.time)
        r.text:SetTextColor(T:Color("text"))
        SetEntryText(r.text, e)
        r.flash:SetColorTexture(ar, ag, ab, 1)
        r:Show()
        if e.fresh then
            e.fresh = false
            if i == 1 then
                r.fade:Stop()
                r.fade:Play()
                r.flashAnim:Stop()
                r.flashAnim:Play()
            end
        end
        y = y - rowH - 4
    end
    for i = shown + 1, #self.rows do self.rows[i]:Hide() end

    T:ApplyTextFont(box.empty, fcfg, size, nil, "textDim")
    if total == 0 then
        box.empty:ClearAllPoints()
        box.empty:SetPoint("TOPLEFT", box, "TOPLEFT", 12, y - 2)
        box.empty:SetText("Nothing new so far.")
        box.empty:Show()
        y = y - size - 10
    else
        box.empty:Hide()
    end
    T:ApplyTextFont(box.more, fcfg, math.max(6, size - 1), nil, "textDim")
    if total > shown then
        box.more:ClearAllPoints()
        box.more:SetPoint("TOPLEFT", box, "TOPLEFT", 12, y - 2)
        box.more:SetText(("+ %d earlier"):format(total - shown))
        box.more:Show()
        y = y - size - 8
    else
        box.more:Hide()
    end
    box:SetHeight(-y + 6)
end
