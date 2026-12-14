-------------------------------------------------------------------------------
-- GravityUI - Chat: messages
--
--   timestamps   Blizzard's showTimestamps CVar with a colored format: the
--                stamp is added inside Blizzard's own (untainted) message
--                handler, so it also works for secret lines
--   links        message filter (ChatFrameUtil.AddMessageEventFilter) turns
--                web addresses into |Haddon:...|h links; Blizzard skips every
--                filter for lines carrying secret values, and the filter
--                checks issecretvalue itself before touching the text
--   names        sender class colors through the chatClassColorOverride CVar;
--                group member names inside messages colored by the filter
--   channels     short channel names: Blizzard's prefix globals stay
--                untouched (writing them would taint every chat line); the
--                already formatted plain lines are shortened afterwards
--                with the chat window's own TransformMessages, outside
--                chat lockdown only, never for whispers / secret lines
--   tooltips     item / spell / ... link tooltips on mouseover (HookScript)
--   whisper      own sound for incoming whispers (own event frame)
--   copy         copy window with the plain lines of a window
--   history      plain lines of the last session (per character)
--   (chat bubbles live in UI Styling > Chat Bubbles)
-------------------------------------------------------------------------------
local _, GUI = ...
local CH = GUI:GetModule("Chat")
if not CH then return end

local U = GUI.Utils
local W = GUI.Widgets
local DB = CH.DB
local issecretvalue = CH.issecretvalue

local function GlobalStore()
    local g = GUI.db.global.chat
    if type(g) ~= "table" then
        g = { cvars = {} }
        GUI.db.global.chat = g
    end
    g.cvars = g.cvars or {}
    return g
end

-------------------------------------------------------------------------------
-- Managed CVars: the user's value is kept and restored when the module /
-- the option lets go of it
-------------------------------------------------------------------------------
local function ManageCVar(name, value)
    if not GetCVar or not SetCVar then return end
    local store = GlobalStore().cvars
    if value == nil then
        if store[name] ~= nil then
            local old = store[name]
            store[name] = nil
            if GetCVar(name) ~= old then pcall(SetCVar, name, old) end
        end
        return
    end
    if store[name] == nil then store[name] = GetCVar(name) or "" end
    if GetCVar(name) ~= value then pcall(SetCVar, name, value) end
end

-------------------------------------------------------------------------------
-- Timestamps
-------------------------------------------------------------------------------
CH.TIME_FORMATS = {
    { value = "%H:%M", text = "24-hour (15:27)" },
    { value = "%H:%M:%S", text = "24-hour with seconds (15:27:09)" },
    { value = "%I:%M %p", text = "12-hour (03:27 PM)" },
    { value = "%I:%M:%S %p", text = "12-hour with seconds (03:27:09 PM)" },
    { value = "%I:%M", text = "12-hour without AM/PM (03:27)" },
    { value = "%I:%M:%S", text = "12-hour without AM/PM, seconds (03:27:09)" },
}
CH.TIME_STYLES = {
    { value = "pipe", text = "15:27 | message" },
    { value = "space", text = "15:27 message" },
    { value = "brackets", text = "[15:27] message" },
}

function CH:TimestampFormat()
    local d = DB().timestamps
    local hex = U.ToHex(CH.Color(d.color, { 0.761, 0.773, 0.737 }))
    local fmt = d.format or "%H:%M"
    if d.style == "brackets" then
        return "|cff" .. hex .. "[" .. fmt .. "]|r "
    elseif d.style == "space" then
        return "|cff" .. hex .. fmt .. "|r "
    end
    return "|cff" .. hex .. fmt .. "|r | "
end

local function ApplyTimestamps()
    if CH:IsEnabled() and DB().timestamps.enabled then
        ManageCVar("showTimestamps", CH:TimestampFormat())
    else
        ManageCVar("showTimestamps", nil)
    end
end

-------------------------------------------------------------------------------
-- Class colors (sender names)
-------------------------------------------------------------------------------
local CLASS_CVAR = { all = "0", none = "1" }

local function ApplyClassColors()
    local mode = CH:IsEnabled() and DB().names.classColor or "blizzard"
    ManageCVar("chatClassColorOverride", CLASS_CVAR[mode])
end

-------------------------------------------------------------------------------
-- Plain text segments (outside |H links, |T / |A textures, |K tokens)
-------------------------------------------------------------------------------
local CLOSE = { H = "|h", T = "|t", A = "|a", K = "|k" }

local function EachPlain(msg, fn)
    if not msg:find("|", 1, true) then return fn(msg) end
    local out, pos, n = {}, 1, #msg
    while pos <= n do
        local s = msg:find("|[HTAK]", pos)
        if not s then
            out[#out + 1] = fn(msg:sub(pos))
            break
        end
        if s > pos then out[#out + 1] = fn(msg:sub(pos, s - 1)) end
        local kind = msg:sub(s + 1, s + 1)
        local e
        if kind == "H" then
            local a = msg:find("|h", s + 2, true)
            local b = a and msg:find("|h", a + 2, true)
            e = b and b + 1
        else
            local c = msg:find(CLOSE[kind], s + 2, true)
            e = c and c + 1
        end
        if not e then
            out[#out + 1] = msg:sub(s)
            break
        end
        out[#out + 1] = msg:sub(s, e)
        pos = e + 1
    end
    return table.concat(out)
end
CH.EachPlain = EachPlain

-------------------------------------------------------------------------------
-- Clickable links
-------------------------------------------------------------------------------
local linkHex = "00bfff"

local function LinkWord(word)
    if word:find("|", 1, true) then return word end
    local core, trail = word:match("^(.-)([%.,;:!%?%)%]\"']*)$")
    if not core or core == "" then return word end
    local lower = core:lower()
    local isUrl = lower:find("^%a[%w%+%.%-]*://%S+") or lower:find("^www%.[%w%-_]+%.%a%a")
    if not isUrl then return word end
    return ("|cff%s|Haddon:%s:url:%s|h[%s]|h|r%s"):format(linkHex, CH.LINK, core, core, trail)
end

local function LinkifyPlain(text)
    if not (text:find("://", 1, true) or text:find("www.", 1, true)) then return text end
    return (text:gsub("%S+", LinkWord))
end

local function Linkify(msg)
    if not (msg:find("://", 1, true) or msg:find("www.", 1, true)) then return msg end
    return EachPlain(msg, LinkifyPlain)
end
CH.Linkify = Linkify

-------------------------------------------------------------------------------
-- Group member names inside messages
-------------------------------------------------------------------------------
local roster = {}
local NAME_EVENTS = {
    CHAT_MSG_SAY = true, CHAT_MSG_YELL = true, CHAT_MSG_PARTY = true, CHAT_MSG_PARTY_LEADER = true,
    CHAT_MSG_RAID = true, CHAT_MSG_RAID_LEADER = true, CHAT_MSG_RAID_WARNING = true,
    CHAT_MSG_INSTANCE_CHAT = true, CHAT_MSG_INSTANCE_CHAT_LEADER = true,
}

local function AddUnit(unit)
    if not UnitExists(unit) then return end
    local name = UnitName(unit)
    local _, class = UnitClass(unit)
    if type(name) ~= "string" or issecretvalue(name) or name == "" then return end
    if type(class) ~= "string" or issecretvalue(class) then return end
    roster[name] = U.ToHex(U.ClassColor(class))
end

local function BuildRoster()
    wipe(roster)
    if not (CH:IsEnabled() and DB().names.inMessages) then return end
    if IsInRaid and IsInRaid() then
        for i = 1, 40 do AddUnit("raid" .. i) end
    elseif IsInGroup and IsInGroup() then
        for i = 1, 4 do AddUnit("party" .. i) end
    end
    AddUnit("player")
end

local function ColorWord(w)
    local hex = roster[w]
    if hex then return "|cff" .. hex .. w .. "|r" end
    return nil
end

-- hoisted gsub callback (was a new closure per filtered message)
local function ColorPlain(text)
    return (text:gsub("[%a\128-\255]+", ColorWord))
end

-- roster storms (raid forming, many GROUP_ROSTER_UPDATE in a row): at most
-- one rebuild per 0.5 s (coalesced)
local rosterQueued = false
local function RosterFlush()
    rosterQueued = false
    BuildRoster()
end

local function QueueRoster()
    if rosterQueued then return end
    rosterQueued = true
    C_Timer.After(0.5, RosterFlush)
end

-------------------------------------------------------------------------------
-- The message filter
-------------------------------------------------------------------------------
local FILTER_EVENTS = {
    "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE",
    "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING",
    "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER",
    "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM", "CHAT_MSG_BN_WHISPER", "CHAT_MSG_BN_WHISPER_INFORM",
    "CHAT_MSG_CHANNEL", "CHAT_MSG_COMMUNITIES_CHANNEL",
}

local function Filter(_, event, msg, ...)
    if not CH:IsEnabled() then return false end
    if type(msg) ~= "string" or issecretvalue(msg) then return false end
    local d = DB()
    local out = msg
    if d.urls.enabled then out = Linkify(out) end
    if d.names.inMessages and NAME_EVENTS[event] and next(roster) then out = EachPlain(out, ColorPlain) end
    if out ~= msg then return false, out, ... end
    return false
end

local filtersAdded = false
local function AddFilters()
    if filtersAdded then return end
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or rawget(_G, "ChatFrame_AddMessageEventFilter")
    if type(add) ~= "function" then return end
    filtersAdded = true
    for _, ev in ipairs(FILTER_EVENTS) do add(ev, Filter) end
end

-------------------------------------------------------------------------------
-- Link click -> copy window
-------------------------------------------------------------------------------
local linkWin

local function ShowLink(url)
    if not linkWin then
        linkWin = W:Window("GravityUI_ChatLink", 480, 112, "Copy link")
        linkWin:SetFrameStrata("DIALOG")
        local box = W:EditBox(linkWin, nil, 450)
        box:SetPoint("TOPLEFT", 15, -56)
        local eb = box.editBox
        eb:SetScript("OnEscapePressed", function() linkWin:Hide() end)
        eb:SetScript("OnEnterPressed", function() linkWin:Hide() end)
        eb:SetScript("OnKeyDown", function(_, key)
            if key == "C" and IsControlKeyDown() then C_Timer.After(0.1, function() linkWin:Hide() end) end
        end)
        local hint = W:Text(linkWin, 11, "textDim")
        hint:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -6)
        hint:SetText("Ctrl+C copies the link and closes this window.")
        linkWin.eb = eb
    end
    linkWin.eb:SetText(url)
    linkWin:Show()
    linkWin.eb:SetFocus()
    linkWin.eb:HighlightText()
end
CH.ShowLink = ShowLink

local function OnLink(link)
    if type(link) ~= "string" or issecretvalue(link) then return end
    local url = link:match("^addon:" .. CH.LINK .. ":url:(.+)$")
    if url then ShowLink(url) end
end

local linkHooked = false
local function HookLinks()
    if linkHooked then return end
    linkHooked = true
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("SetItemRef", function(_, link) OnLink(link) end, CH)
    else
        hooksecurefunc("SetItemRef", function(link) OnLink(link) end)
    end
end

-------------------------------------------------------------------------------
-- Short channel names (post-processing of plain, already formatted lines)
-------------------------------------------------------------------------------
local SHORT = {
    CHAT_MSG_PARTY = "P", CHAT_MSG_PARTY_LEADER = "PL", CHAT_MSG_PARTY_GUIDE = "PG",
    CHAT_MSG_RAID = "R", CHAT_MSG_RAID_LEADER = "RL", CHAT_MSG_RAID_WARNING = "RW",
    CHAT_MSG_INSTANCE_CHAT = "I", CHAT_MSG_INSTANCE_CHAT_LEADER = "IL",
    CHAT_MSG_GUILD = "G", CHAT_MSG_OFFICER = "O", CHAT_MSG_CHANNEL = true,
}
-- Blizzard may rebuild masked group lines from their stored data
local MASKED = { CHAT_MSG_PARTY = true, CHAT_MSG_PARTY_LEADER = true, CHAT_MSG_RAID = true,
                 CHAT_MSG_RAID_LEADER = true, CHAT_MSG_RAID_WARNING = true }

local lettersCache = {}
-- "LookingForGroup" -> "LFG", "Trade" -> "T", "mychannel" -> "My"
local function Letters(base)
    local c = lettersCache[base]
    if c then return c end
    local caps = base:gsub("[^%u]", "")
    if caps == "" then
        local first = base:match("^[%a\128-\255][\128-\191]*") or base:sub(1, 1)
        local second = base:sub(#first + 1):match("^[%a\128-\255][\128-\191]*") or ""
        caps = first:upper() .. second
    end
    lettersCache[base] = caps
    return caps
end

local function ShortLabel(event, args)
    local s = SHORT[event]
    if s ~= true then return s end
    if DB().channels.letters then
        local base = CH.Str(args[9])
        if base and base ~= "" then return Letters(base) end
    end
    local num = CH.Num(args[8])
    if not num then
        local raw = CH.Str(args[8])
        num = raw and tonumber(raw)
    end
    return num and tostring(num) or nil
end

local raidWarningLabel
local function RaidWarningLabel()
    if raidWarningLabel == nil then
        local g = rawget(_G, "CHAT_RAID_WARNING_GET")
        raidWarningLabel = type(g) == "string" and g:match("%[(.-)%]") or false
    end
    return raidWarningLabel
end

local function Escape(s)
    return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

-- gsub callback (no closure per line): label of the line being shortened
local curLabel
local function ReplaceLabel(a, old, c)
    if old == curLabel then return nil end
    return a .. "[" .. curLabel .. "]" .. c
end

local rwPattern          -- escaped raid warning label (constant per session)
local function Shorten(message, event, args)
    local label = ShortLabel(event, args)
    if not label then return nil end
    curLabel = label
    local new = message:gsub("(|Hchannel:[^|]+|h)%[([^%]]*)%](|h)", ReplaceLabel, 1)
    if new ~= message then return new end
    if event == "CHAT_MSG_RAID_WARNING" then
        local rw = RaidWarningLabel()
        if rw and rw ~= "" then
            rwPattern = rwPattern or ("%[" .. Escape(rw) .. "%]")
            new = message:gsub(rwPattern, "[" .. label .. "]", 1)
            if new ~= message then return new end
        end
    end
    return nil
end

local maskingOn = false
local function Candidate(message, event, args)
    if type(event) ~= "string" or not SHORT[event] then return nil end
    if type(message) ~= "string" or issecretvalue(message) then return nil end
    if type(args) ~= "table" then return nil end
    if maskingOn and MASKED[event] then return nil end
    return Shorten(message, event, args)
end

-- the predicate's result is reused by the transform of the same line
-- (Blizzard calls transform right after a true predicate), so every line is
-- shortened once per pass instead of twice
local lastMsg, lastNew
local function Predicate(message, _, _, _, _, _, _, event, args)
    local new = Candidate(message, event, args)
    if new then
        lastMsg, lastNew = message, new
        return true
    end
    return false
end

local function Transform(message, r, g, b, infoID, accessID, typeID, event, args, ...)
    local new
    if lastMsg ~= nil and type(message) == "string" and not issecretvalue(message) and message == lastMsg then
        new = lastNew
    else
        new = Candidate(message, event, args)
    end
    lastMsg, lastNew = nil, nil
    return new or message, r, g, b, infoID, accessID, typeID, event, args, ...
end

local shortDirty, shortLast = false, 0

local function ShortenFrame(cf)
    if type(cf.TransformMessages) == "function" and cf.historyBuffer then
        local ok, err = pcall(cf.TransformMessages, cf, Predicate, Transform)
        if not ok and GUI.db.global.debug then geterrorhandler()(err) end
    end
end

local function ShortenPass()
    shortDirty = false
    if not (CH:IsEnabled() and DB().channels.short) or CH.Lockdown() then return end
    maskingOn = GetCVarBool and GetCVarBool("groupMessageMasking") or false
    CH.EachFrame(ShortenFrame)
    lastMsg, lastNew = nil, nil
end

-- short names: one pass right after the message (next frame), at most
-- every 0.1 s (event driven; was a poll)
local shortQueued = false
local function ShortFlush()
    shortQueued = false
    if not shortDirty then return end
    shortLast = GetTime()
    ShortenPass()
end

local function QueueShort()
    shortDirty = true
    if shortQueued then return end
    shortQueued = true
    C_Timer.After(math.max(0, 0.1 - (GetTime() - shortLast)), ShortFlush)
end

-------------------------------------------------------------------------------
-- Link tooltips
-------------------------------------------------------------------------------
local TIP_TYPES = {
    item = true, spell = true, achievement = true, quest = true, enchant = true, talent = true,
    currency = true, instancelock = true, mount = true, transmogappearance = true, transmogillusion = true,
    keystone = true, azessence = true, conduit = true, mawpower = true, outfit = false,
}
local tipHooked = U.WeakTable()
local tipOwner

local function OnLinkEnter(frame, link)
    if not (CH:IsEnabled() and DB().linkTooltips) then return end
    if type(link) ~= "string" or issecretvalue(link) then return end
    local kind = link:match("^(%a+):")
    if not (kind and TIP_TYPES[kind]) then return end
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, frame) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(frame, "ANCHOR_CURSOR")
    if pcall(GameTooltip.SetHyperlink, GameTooltip, link) then
        GameTooltip:Show()
        tipOwner = frame
    else
        GameTooltip:Hide()
    end
end

local function OnLinkLeave(frame)
    if tipOwner == frame then
        tipOwner = nil
        GameTooltip:Hide()
    end
end

local function HookTooltipFrame(cf)
    if tipHooked[cf] then return end
    tipHooked[cf] = true
    cf:HookScript("OnHyperlinkEnter", OnLinkEnter)
    cf:HookScript("OnHyperlinkLeave", OnLinkLeave)
end

local function HookTooltips()
    if not DB().linkTooltips then return end
    CH.EachFrame(HookTooltipFrame)     -- hoisted callback (runs on every scan)
end

-------------------------------------------------------------------------------
-- Whisper sound
-------------------------------------------------------------------------------
local TELL_SOUND = 567421      -- Blizzard's whisper sound file
local lastWhisper = 0

-- the mute outlives a /reload: the flag lives in the saved variables
local function ApplyWhisperMute()
    local d = DB().whisper
    local want = CH:IsEnabled() and d.sound and d.sound ~= "None" and d.replace and true or false
    local store = GlobalStore()
    if want then
        if MuteSoundFile then MuteSoundFile(TELL_SOUND) end
        store.tellMuted = true
    elseif store.tellMuted then
        if UnmuteSoundFile then UnmuteSoundFile(TELL_SOUND) end
        store.tellMuted = nil
    end
end

-- the AFK screen announces whispers itself while it is shown (own
-- notification and sound): skip ours then, so a whisper never sounds twice
local function AFKScreenShown()
    local afk = GUI:GetModule("AFKScreen")
    return afk and afk.IsShown and afk:IsEnabled() and afk:IsShown() and true or false
end

function CH:PlayWhisperSound(force)
    local d = DB().whisper
    if not d.sound or d.sound == "None" then return end
    if not force and AFKScreenShown() then return end
    local now = GetTime()
    if not force and now - lastWhisper < 5 then return end
    lastWhisper = now
    local path = GUI.Media:Sound(d.sound)
    if path then PlaySoundFile(path, "Master") end
end

-------------------------------------------------------------------------------
-- Copy window
-------------------------------------------------------------------------------
local copyWin

local function Clean(text)
    local ok, res = pcall(function()
        local s = text
        s = s:gsub("|TInterface\\TargetingFrame\\UI%-RaidTargetingIcon_(%d)[^|]*|t", "{rt%1}")
        s = s:gsub("|T[^|]*|t", "")
        s = s:gsub("|A[^|]*|a", "")
        s = s:gsub("|K[^|]*|k", "?")
        s = s:gsub("|H[^|]*|h(.-)|h", "%1")
        s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
        s = s:gsub("|cn[^:]*:", "")
        s = s:gsub("|r", "")
        return s
    end)
    return ok and res or nil
end

function CH:CopyLines(cf)
    local lines = {}
    local n = CH.Num(cf.GetNumMessages and cf:GetNumMessages()) or 0
    for i = 1, n do
        local text = cf:GetMessageInfo(i)
        if type(text) == "string" and not issecretvalue(text) then
            local clean = Clean(text)
            if clean and clean ~= "" then lines[#lines + 1] = clean end
        end
    end
    return lines
end

function CH:ShowCopyWindow(cf)
    if not copyWin then
        copyWin = W:Window("GravityUI_ChatCopy", 660, 500, "Copy chat")
        copyWin:SetFrameStrata("DIALOG")
        local box = W:MultiLineBox(copyWin, 630, 392)
        box:SetPoint("TOPLEFT", 15, -56)
        copyWin.box = box
        local sel = W:Button(copyWin, "Select all", 120, 26, function() box:HighlightAll() end, "primary")
        sel:SetPoint("BOTTOMLEFT", 15, 14)
        local hint = W:Text(copyWin, 11, "textDim")
        hint:SetPoint("LEFT", sel, "RIGHT", 12, 0)
        hint:SetText("Select the text, then Ctrl+C. Lines hidden by Blizzard's chat restrictions are left out.")
    end
    local lines = self:CopyLines(cf)
    copyWin.box:SetText(#lines > 0 and table.concat(lines, "\n") or "(no lines to copy)")
    copyWin:Show()
    copyWin.box:HighlightAll()
end

-------------------------------------------------------------------------------
-- Chat history (per character, plain lines only)
-------------------------------------------------------------------------------
local MARKER = "|cff808080-- previous session --|r"
local restored = false

local function HistoryStore()
    local c = GUI.db.char.chat
    if type(c) ~= "table" then
        c = { history = {} }
        GUI.db.char.chat = c
    end
    c.history = c.history or {}
    return c.history
end

local function Keep(text)
    if type(text) ~= "string" or issecretvalue(text) or text == "" or text == MARKER then return false end
    -- Battle.net name tokens are only valid for this session
    if text:find("|K", 1, true) or text:find("|HBNplayer", 1, true) then return false end
    return true
end

local function SaveHistory()
    if not (GUI.db and CH:IsEnabled()) then return end
    local d = DB().history
    local store = HistoryStore()
    wipe(store)
    if not d.enabled then return end
    local limit = math.max(10, math.min(500, d.lines or 100))
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local cf = _G["ChatFrame" .. i]
        -- not the combat log
        if cf and i ~= 2 and cf.GetNumMessages then
            local n = CH.Num(cf:GetNumMessages()) or 0
            local lines = {}
            for j = math.max(1, n - limit + 1), n do
                local text, r, g, b = cf:GetMessageInfo(j)
                if Keep(text) then
                    lines[#lines + 1] = { text, CH.Num(r) or 1, CH.Num(g) or 1, CH.Num(b) or 1 }
                end
            end
            if #lines > 0 then store[i] = lines end
        end
    end
end

local function RestoreHistory()
    if restored then return end
    restored = true
    if not DB().history.enabled then return end
    local store = HistoryStore()
    for i, lines in pairs(store) do
        local cf = _G["ChatFrame" .. i]
        if cf and type(lines) == "table" and #lines > 0 then
            if type(cf.BackFillMessage) == "function" then
                pcall(cf.BackFillMessage, cf, MARKER)
                for j = #lines, 1, -1 do
                    local l = lines[j]
                    pcall(cf.BackFillMessage, cf, l[1], l[2], l[3], l[4])
                end
            else
                for _, l in ipairs(lines) do cf:AddMessage(l[1], l[2], l[3], l[4]) end
                cf:AddMessage(MARKER)
            end
        end
    end
    wipe(store)
end

function CH:OnEnterWorld()
    BuildRoster()
    -- once per session, after Blizzard filled the windows
    if not restored then C_Timer.After(2, RestoreHistory) end
end

-------------------------------------------------------------------------------
-- Events (own frame: wake the chat, whisper sound, roster, short names)
-------------------------------------------------------------------------------
local WAKE_EVENTS = {
    "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID",
    "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING", "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
    "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_CHANNEL", "CHAT_MSG_WHISPER", "CHAT_MSG_BN_WHISPER",
    "CHAT_MSG_WHISPER_INFORM", "CHAT_MSG_BN_WHISPER_INFORM", "CHAT_MSG_PARTY_GUIDE",
}

local evFrame
local function OnEvent(_, event)
    if not CH:IsEnabled() then return end
    if event == "GROUP_ROSTER_UPDATE" then
        QueueRoster()
        return
    elseif event == "PLAYER_LOGOUT" then
        SaveHistory()
        return
    end
    CH:Wake()
    if SHORT[event] then QueueShort() end
    if event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_BN_WHISPER" then CH:PlayWhisperSound() end
end

function CH:EnableMessages()
    if not evFrame then
        evFrame = CreateFrame("Frame")
        evFrame:SetScript("OnEvent", OnEvent)
    end
    for _, ev in ipairs(WAKE_EVENTS) do pcall(evFrame.RegisterEvent, evFrame, ev) end
    evFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
    evFrame:RegisterEvent("PLAYER_LOGOUT")
    AddFilters()
    HookLinks()
    if self.HookEditBoxEvents then self:HookEditBoxEvents() end
end

function CH:DisableMessages()
    if evFrame then evFrame:UnregisterAllEvents() end
    -- no save at logout while off: an old history must not come back later
    if GUI.db then wipe(HistoryStore()) end
    ApplyTimestamps()
    ApplyClassColors()
    ApplyWhisperMute()
    wipe(roster)
end

-- every settings change
function CH:ApplyMessages()
    local d = DB()
    linkHex = U.ToHex(CH.Color(d.urls.color, { 0, 0.75, 1 }))
    ApplyTimestamps()
    ApplyClassColors()
    ApplyWhisperMute()
    BuildRoster()
    HookTooltips()
    if d.channels.short then QueueShort() end
end

CH:OnScan("messages", function()
    if DB().linkTooltips then HookTooltips() end
end)
