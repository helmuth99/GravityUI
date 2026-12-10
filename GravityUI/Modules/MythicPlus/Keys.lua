-------------------------------------------------------------------------------
-- GravityUI - Mythic+: group keys
--   * Group key list (Edit Mode element "Group Keys"): every party member's
--     keystone, a click on the icon casts that dungeon's teleport.
--   * Chat responder: !key / !keys (your keystone link) and !score.
--
-- Where keys come from (Midnight 12.x):
--   * your own: C_MythicPlus.GetOwnedKeystone* (+ the bag link for tooltips)
--   * others: addon messages, the LibKeystone protocol (prefix "LibKS",
--     request "R", reply "level,mapID,rating") which BigWigs / LittleWigs and
--     most UI suites speak, plus GravityUI v1's "KEY:map:level". When another
--     addon carries the LibKeystone library, its callbacks are used instead
--     of our own replies (no double answers).
--   * Blizzard has no API for party members' keystones.
-- Restrictions: nothing is sent while chat messaging is locked down (keys,
-- encounters, restricted maps) - requests wait for the lockdown to end;
-- secret chat payloads are ignored. PARTY addon messages need a home group.
-------------------------------------------------------------------------------
local _, GUI = ...
local MP = GUI:GetModule("MythicPlus")
if not MP or not MP.Dungeons then return end

local T = GUI.Theme
local D = MP.Dungeons
local Secret, PlainString, Bool = MP.Secret, MP.PlainString, MP.Bool

local K = { keys = {}, rows = {} }
MP.Keys = K

local PREFIX_LKS = "LibKS"
local PREFIX_V1 = "GravityUI"
local THROTTLE = 3
local MAX_ROWS = 5

local function DB() return MP:DB().keys end

-------------------------------------------------------------------------------
-- Messaging guards
-------------------------------------------------------------------------------
local function Restricted(kind)
    local R, E = C_RestrictedActions, Enum and Enum.AddOnRestrictionType
    if not (R and R.IsAddOnRestrictionActive and E and E[kind]) then return false end
    local ok, v = pcall(R.IsAddOnRestrictionActive, E[kind])
    return ok and Bool(v) or false
end

function K.ChatLocked()
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, v = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok and Bool(v, true) then return true end
    end
    return Restricted("Chat")
end

local function HomeGroup()
    if LE_PARTY_CATEGORY_HOME then return Bool(IsInGroup(LE_PARTY_CATEGORY_HOME)) end
    return Bool(IsInGroup())
end

local function GroupChannel()
    if HomeGroup() then return "PARTY" end
    if LE_PARTY_CATEGORY_INSTANCE and Bool(IsInGroup(LE_PARTY_CATEGORY_INSTANCE)) then return "INSTANCE_CHAT" end
    return nil
end

local function Lib()
    return LibStub and LibStub("LibKeystone", true) or nil
end

local function Short(name)
    if type(name) ~= "string" or Secret(name) then return nil end
    if Ambiguate then
        local ok, n = pcall(Ambiguate, name, "none")
        if ok and type(n) == "string" then return n end
    end
    return name
end

local function UnitKeyName(unit)
    local name, realm = UnitName(unit)
    name, realm = PlainString(name), PlainString(realm)
    if not name then return nil end
    if realm and realm ~= "" then name = name .. "-" .. realm end
    return Short(name)
end

-------------------------------------------------------------------------------
-- Sending (throttled per prefix, queued during lockdown)
-------------------------------------------------------------------------------
local lastSent, queued = {}, {}

local function Send(prefix, msg, channel)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) or not channel then return end
    if K.ChatLocked() then
        queued[prefix .. "\31" .. msg] = { prefix, msg, channel }
        return
    end
    local now = GetTime()
    local key = prefix .. channel
    if lastSent[key] and now - lastSent[key] < THROTTLE then
        if not queued[prefix .. "\31" .. msg] then
            queued[prefix .. "\31" .. msg] = { prefix, msg, channel }
            C_Timer.After(THROTTLE - (now - lastSent[key]) + 0.1, function() K:Flush() end)
        end
        return
    end
    lastSent[key] = now
    pcall(C_ChatInfo.SendAddonMessage, prefix, msg, channel)
end

function K:Flush()
    if K.ChatLocked() then return end
    local list = queued
    queued = {}
    for _, q in pairs(list) do Send(q[1], q[2], GroupChannel() or q[3]) end
end

function K:SendOwnKey()
    if not DB().share then return end
    local channel = GroupChannel()
    if not channel then return end
    local map, level = D.OwnedKey()
    -- LibKeystone replies itself when its library is loaded
    if not Lib() and channel == "PARTY" then
        Send(PREFIX_LKS, ("%d,%d,%d"):format(level or 0, map or 0, math.floor(D.Rating())), "PARTY")
    end
    if map then Send(PREFIX_V1, ("KEY:%d:%d"):format(map, level), channel) end
end

local lastRequest, lastSize = 0, 0
function K:Request(force)
    -- roster updates fire often (roles, loot, ...): ask again only for a new
    -- group size or after 15 s
    local size = GetNumGroupMembers and GetNumGroupMembers() or 0
    local now = GetTime()
    if not force and size == lastSize and now - lastRequest < 15 then return end
    lastRequest, lastSize = now, size
    -- asking only pays off while the list is shown (sharing / !keys need no answers)
    if DB().enabled then
        local L = Lib()
        if L and L.Request and HomeGroup() and not K.ChatLocked() then
            pcall(L.Request, "PARTY")
        elseif HomeGroup() then
            Send(PREFIX_LKS, "R", "PARTY")
        end
    end
    self:SendOwnKey()
end

-------------------------------------------------------------------------------
-- Receiving
-------------------------------------------------------------------------------
function K:Store(name, map, level, rating)
    name = Short(name)
    if not name then return end
    map, level = tonumber(map), tonumber(level)
    if map and map > 0 and level and level > 0 then
        self.keys[name] = { map = map, level = level, rating = tonumber(rating), t = GetTime() }
    elseif map == 0 then
        self.keys[name] = { none = true, rating = tonumber(rating), t = GetTime() }
    end
    self:Queue()
end

local function IsMe(name)
    local me = UnitKeyName("player")
    return name and me and (name == me or name:match("^[^%-]+") == me)
end

function K:OnAddonMessage(prefix, text, _, sender)
    if Secret(prefix) or Secret(text) or Secret(sender) then return end
    if prefix ~= PREFIX_LKS and prefix ~= PREFIX_V1 then return end
    local name = Short(sender)
    if not name or IsMe(name) then return end
    if prefix == PREFIX_LKS then
        if text == "R" then
            if not Lib() then self:SendOwnKey() end
            return
        end
        local lvl, map, rating = text:match("^(%-?%d+),(%-?%d+),?(%-?%d*)$")
        if lvl then self:Store(name, map, lvl, rating) end
    else
        local map, lvl = text:match("KEY:(%d+):(%d+)")
        if not map then map, lvl = text:match("keystone:%d+:(%d+):(%d+)") end
        if map then self:Store(name, map, lvl) end
    end
end

local libRegistered = false
function K:HookLib()
    if libRegistered then return end
    local L = Lib()
    if not (L and L.Register) then return end
    libRegistered = true
    L.Register(K, function(level, map, rating, name, channel)
        if channel ~= "GUILD" and not IsMe(Short(name)) then K:Store(name, map, level, rating) end
    end)
end

-------------------------------------------------------------------------------
-- Chat responder (!key, !keys, !score)
-------------------------------------------------------------------------------
local REPLY = {
    CHAT_MSG_PARTY = "PARTY", CHAT_MSG_PARTY_LEADER = "PARTY",
    CHAT_MSG_RAID = "RAID", CHAT_MSG_RAID_LEADER = "RAID",
    CHAT_MSG_INSTANCE_CHAT = "INSTANCE_CHAT", CHAT_MSG_INSTANCE_CHAT_LEADER = "INSTANCE_CHAT",
    CHAT_MSG_WHISPER = "WHISPER",
}
local lastReply = {}

local function SendChat(text, channel, target)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
    if send then pcall(send, text, channel, nil, target) end
end

function K:OnChat(event, msg, sender)
    if not (MP:IsEnabled() and DB().chat) then return end
    if Secret(msg) or Secret(sender) or type(msg) ~= "string" then return end
    local cmd = msg:lower():match("^%s*(![%a]+)")
    if cmd ~= "!key" and cmd ~= "!keys" and cmd ~= "!score" then return end
    local channel = REPLY[event]
    if not channel then return end
    if K.ChatLocked() or (IsEncounterInProgress and Bool(IsEncounterInProgress())) then return end
    local target = channel == "WHISPER" and Short(sender) or nil
    if channel == "WHISPER" and not target then return end
    -- several "!keys" in a row (or several GravityUI users typing it) -> one answer
    local id = cmd .. channel .. (target or "")
    local now = GetTime()
    if lastReply[id] and now - lastReply[id] < 5 then return end
    lastReply[id] = now
    if cmd == "!score" then
        SendChat(("%s M+ rating: %d"):format(UnitName("player") or "", math.floor(D.Rating())), channel, target)
        return
    end
    local map, level, link = D.OwnedKey()
    if link then
        -- the raw bag link, unmodified: the client only keeps keystone links clickable as is
        SendChat(link, channel, target)
    elseif map then
        SendChat(("Keystone: %s +%d"):format(D.Name(map), level), channel, target)
    elseif IsMe(Short(sender)) then
        SendChat("No keystone.", channel, target)
    end
end

-------------------------------------------------------------------------------
-- List data
-------------------------------------------------------------------------------
local PREVIEW_CLASSES = { "PRIEST", "HUNTER", "DEATHKNIGHT", "SHAMAN", "MONK" }

function K:Entries()
    local out = {}
    if self.preview then
        local pool = D.Pool()
        if #pool == 0 then pool = { 586, 584, 585, 587, 588 } end
        for i = 1, MAX_ROWS do
            local class = PREVIEW_CLASSES[i]
            out[i] = { name = MP.ClassName(class), class = class, map = pool[(i - 1) % #pool + 1],
                       level = 16 - i, rating = 3200 - i * 90, leader = i == 3 }
        end
        return out
    end
    local units = { "player" }
    if not Bool(IsInRaid()) then
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end
    for _, unit in ipairs(units) do
        if UnitExists(unit) then
            local name = UnitKeyName(unit)
            if name then
                local _, class = UnitClass(unit)
                local e = { name = name:gsub("%-.*$", ""), class = PlainString(class), leader = Bool(UnitIsGroupLeader(unit)), unit = unit }
                if unit == "player" then
                    e.map, e.level, e.link = D.OwnedKey()
                    e.rating = D.Rating()
                    e.none = not e.map
                else
                    local k = self.keys[name]
                    if k then e.map, e.level, e.rating, e.none = k.map, k.level, k.rating, k.none
                    else e.unknown = true end
                end
                out[#out + 1] = e
            end
        end
    end
    return out
end

-------------------------------------------------------------------------------
-- List frame
-------------------------------------------------------------------------------
local function NewFS(parent)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(fs, 12)        -- a font before any SetText
    fs:SetWordWrap(false)
    return fs
end

function K:Build()
    if self.frame then return end
    local holder = GUI:CreateMover(MP.KEYS_MOVER, "Group Keys", 240, 230, { "LEFT", "LEFT", 20, -170 })
    if MP.KeysEditTabs then GUI:SetMoverSettings(MP.KEYS_MOVER, MP:KeysEditTabs()) end
    self.holder = holder
    local f = CreateFrame("Frame", "GravityUI_GroupKeys", UIParent)
    f:SetFrameStrata("MEDIUM")
    f:SetPoint("TOPLEFT", holder, "TOPLEFT")
    f:SetSize(240, 230)
    GUI:CreateBackdrop(f)
    f:Hide()
    f.title = NewFS(f)
    f.title:SetText("Group Keys")
    f.accent = f:CreateTexture(nil, "ARTWORK")
    f.accent:SetTexture(GUI.Media.tex.white)
    MP:MakeDraggable(f, MP.KEYS_MOVER, function() return DB().drag end)
    self.frame = f
end

-- rows hold secure buttons: created / changed out of combat only
function K:Row(i)
    local r = self.rows[i]
    if r then return r end
    local f = self.frame
    r = CreateFrame("Frame", nil, f)
    r.btn = CreateFrame("Button", "GravityUI_GroupKeyButton" .. i, r, "SecureActionButtonTemplate")
    r.btn:RegisterForClicks("AnyUp", "AnyDown")
    GUI:CreateBackdrop(r.btn)
    GUI:SetBackdropColor(r.btn, 0, 0, 0, 0)
    r.icon = r.btn:CreateTexture(nil, "ARTWORK")
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.cd = CreateFrame("Cooldown", nil, r.btn, "CooldownFrameTemplate")
    r.cd:SetAllPoints(r.btn)
    r.cd:SetHideCountdownNumbers(true)
    r.cd:SetDrawEdge(false)
    r.top = CreateFrame("Frame", nil, r.btn)
    r.top:SetAllPoints()
    r.top:SetFrameLevel(r.cd:GetFrameLevel() + 2)
    r.level = NewFS(r.top)
    r.lead = r.top:CreateTexture(nil, "OVERLAY")
    r.lead:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
    r.lead:SetSize(14, 14)
    r.lead:SetPoint("TOPLEFT", -3, 3)
    r.dungeon = NewFS(r)
    r.player = NewFS(r)
    r.rating = NewFS(r)
    r.btn:SetScript("OnEnter", function(b)
        local e = r.entry
        if not e then return end
        GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
        if e.link then
            GameTooltip:SetHyperlink(e.link)
        elseif e.map and e.level then
            GameTooltip:AddLine(("%s  +%d"):format(D.Name(e.map), e.level), 1, 1, 1)
        else
            GameTooltip:AddLine(e.unknown and "No data (needs an addon that shares keystones)" or "No keystone", 0.8, 0.8, 0.8)
        end
        local sid = e.map and D.Spell(e.map)
        if sid and DB().teleport then
            if not D.Known(sid) then GameTooltip:AddLine("Teleport not learned", 1, 0.3, 0.3)
            elseif D.Cooldown(sid) then GameTooltip:AddLine("Teleport on cooldown", 1, 0.8, 0)
            else GameTooltip:AddLine("Click: teleport to the dungeon", 0.3, 1, 0.5) end
        end
        GameTooltip:Show()
    end)
    r.btn:SetScript("OnLeave", GameTooltip_Hide)
    self.rows[i] = r
    return r
end

local LEVEL_COLORS = { { 12, 1, 0.5, 0 }, { 10, 0.64, 0.21, 0.93 }, { 7, 0, 0.44, 0.87 }, { 4, 0.12, 1, 0 } }
local function LevelColor(level)
    for _, c in ipairs(LEVEL_COLORS) do
        if level >= c[1] then return c[2], c[3], c[4] end
    end
    return 1, 1, 1
end

function K:Layout()
    local f = self.frame
    local db = DB()
    local list = self:Entries()
    local w, rh, sp = db.width, db.rowHeight, db.spacing
    local pad = 8
    f:SetScale(db.scale)
    f:SetWidth(w)
    -- drag on title / background (the icon buttons keep their clicks)
    f:EnableMouse(db.drag and true or false)
    local bgR, bgG, bgB = T:Color("bg")
    GUI:SetBackdropColor(f, bgR, bgG, bgB, db.background and db.bgAlpha or 0)
    local br, bg, bb = T:Color("border")
    GUI:SetBorderColor(f, br, bg, bb, db.background and 1 or 0)
    local y = -pad
    if db.header then
        T:ApplyTextFont(f.title, db.title)
        f.title:SetTextColor(T:Accent())
        f.title:ClearAllPoints()
        f.title:SetPoint("TOPLEFT", f, "TOPLEFT", pad, y)
        f.title:Show()
        y = y - (db.title.size or 13) - 6
        f.accent:ClearAllPoints()
        f.accent:SetPoint("TOPLEFT", f, "TOPLEFT", pad, y + 2)
        f.accent:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, y + 2)
        f.accent:SetHeight(GUI:Pixel(f))
        local ar, ag, ab = T:Accent()
        f.accent:SetVertexColor(ar, ag, ab, 0.5)
        f.accent:Show()
        y = y - 4
    else
        f.title:Hide()
        f.accent:Hide()
    end
    local icon = rh - 4
    for i, e in ipairs(list) do
        local r = self:Row(i)
        r.entry = e
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", f, "TOPLEFT", pad, y)
        r:SetSize(w - pad * 2, rh)
        r.btn:ClearAllPoints()
        r.btn:SetPoint("LEFT", r, "LEFT", 0, 0)
        r.btn:SetSize(icon, icon)
        local px = GUI:Pixel(r.btn)
        r.icon:ClearAllPoints()
        r.icon:SetPoint("TOPLEFT", px, -px)
        r.icon:SetPoint("BOTTOMRIGHT", -px, px)
        GUI:SetBorderColor(r.btn, 0, 0, 0, 1)
        local sid = e.map and D.Spell(e.map)
        r.icon:SetTexture(e.map and D.Icon(sid, e.map) or 134400)
        local known = sid and D.Known(sid)
        r.icon:SetDesaturated(sid ~= nil and not known)
        r.icon:SetAlpha((sid and not known) and 0.6 or 1)
        local s, d
        if sid then s, d = D.Cooldown(sid) end
        if s and d then r.cd:SetCooldown(s, d) else r.cd:Clear() end
        if db.teleport and sid then
            r.btn:SetAttribute("type", "spell")
            r.btn:SetAttribute("spell", sid)
        else
            r.btn:SetAttribute("type", nil)
            r.btn:SetAttribute("spell", nil)
        end
        T:ApplyTextFont(r.level, db.level)
        r.level:ClearAllPoints()
        r.level:SetPoint("CENTER", r.btn, "CENTER", 0, -1)
        r.level:SetText(e.level and ("+" .. e.level) or "?")
        if e.level and db.levelColors then r.level:SetTextColor(LevelColor(e.level)) else r.level:SetTextColor(1, 1, 1) end
        r.lead:SetShown(e.leader and true or false)
        T:ApplyTextFont(r.dungeon, db.dungeon)
        T:ApplyTextFont(r.player, db.player)
        T:ApplyTextFont(r.rating, db.player)
        r.dungeon:ClearAllPoints()
        r.dungeon:SetPoint("TOPLEFT", r.btn, "TOPRIGHT", 8, -2)
        r.dungeon:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        local dname = e.map and D.Name(e.map) or (e.unknown and "No data" or "No keystone")
        dname = dname:gsub("^Operation: ", ""):gsub("^Tazavesh: ", "")
        r.dungeon:SetText(dname)
        r.dungeon:SetTextColor(1, 1, 1)
        r.player:ClearAllPoints()
        r.player:SetPoint("BOTTOMLEFT", r.btn, "BOTTOMRIGHT", 8, 2)
        r.player:SetText(e.name or "")
        r.player:SetTextColor(MP.ClassColor(e.class))
        r.rating:ClearAllPoints()
        r.rating:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 2)
        r.rating:SetText((db.rating and e.rating and e.rating > 0) and tostring(math.floor(e.rating)) or "")
        r.rating:SetTextColor(0.6, 0.6, 0.6)
        r:Show()
        y = y - rh - sp
    end
    for i = #list + 1, #self.rows do
        self.rows[i].entry = nil
        self.rows[i]:Hide()
    end
    local h = -y + pad - sp
    f:SetHeight(h)
    local hw, hh = math.floor(w * db.scale + 0.5), math.floor(h * db.scale + 0.5)
    if hw ~= self.hw or hh ~= self.hh then
        self.hw, self.hh = hw, hh
        GUI:SetMoverSize(MP.KEYS_MOVER, hw, hh)
    end
    return #list
end

-- party (not raid) outside instances, or after a finished key until you leave
function K:ShouldShow()
    local db = DB()
    if not (MP:IsEnabled() and db.enabled) then return false end
    if MP:Filtered(MP.KEYS_MOVER) then return false end
    if self.preview then return true end
    if not Bool(IsInGroup()) or Bool(IsInRaid()) then return false end
    if self.postRun and db.postRun then return true end
    local inInstance = Bool(IsInInstance())
    local scenario = C_Scenario and C_Scenario.IsInScenario and Bool(C_Scenario.IsInScenario())
    return not inInstance and not scenario
end

function K:Update()
    if not self.frame then return end
    GUI:RunOOC(function()
        K.queued = false
        local show = K:ShouldShow()
        if show and K:Layout() > 0 then K.frame:Show() else K.frame:Hide() end
    end, "mp:keys")
end

function K:Queue()
    if self.queued then return end
    self.queued = true
    C_Timer.After(0.2, function() K:Update() end)
end

-------------------------------------------------------------------------------
-- Events / lifecycle
-------------------------------------------------------------------------------
function K:OnEvent(event, ...)
    if event == "CHAT_MSG_ADDON" then
        self:OnAddonMessage(...)
    elseif REPLY[event] then
        self:OnChat(event, ...)
    elseif event == "GROUP_ROSTER_UPDATE" then
        if not Bool(IsInGroup()) then wipe(self.keys) end
        self:Request()
        self:Queue()
        -- roster events come in bursts (raids): one delayed re-check per burst
        if not self.rosterLater then
            self.rosterLater = true
            C_Timer.After(2, function()
                K.rosterLater = false
                K:Queue()
            end)
        end
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        if self.postRun and not Bool(IsInInstance()) then self.postRun = false end
        self:HookLib()
        self:Request()
        self:Queue()
    elseif event == "BAG_UPDATE_DELAYED" then
        -- the API answers without a bag scan; the scan only covers a missing answer
        local map = C_MythicPlus and C_MythicPlus.GetOwnedKeystoneChallengeMapID and MP.PlainNumber(C_MythicPlus.GetOwnedKeystoneChallengeMapID())
        local level = C_MythicPlus and C_MythicPlus.GetOwnedKeystoneLevel and MP.PlainNumber(C_MythicPlus.GetOwnedKeystoneLevel())
        if not map or map == 0 or not level or level == 0 then map, level = D.OwnedKey() end
        if map ~= self.lastMap or level ~= self.lastLevel then
            self.lastMap, self.lastLevel = map, level
            self:SendOwnKey()
            self:Queue()
        end
    elseif event == "CHALLENGE_MODE_COMPLETED" then
        self.postRun = true
        C_Timer.After(5, function() K:Request(true); K:Queue() end)
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- still allowed here (lockdown starts after this event): the list holds secure buttons
        if self.frame and self.frame:IsShown() then self.frame:Hide() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        self:Queue()
    elseif event == "ADDON_LOADED" then
        self:HookLib()
    elseif event == "ADDON_RESTRICTION_STATE_CHANGED" then
        C_Timer.After(1, function() K:Flush() end)
    end
end

local EVENTS = { "CHAT_MSG_ADDON", "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
                 "BAG_UPDATE_DELAYED", "CHALLENGE_MODE_COMPLETED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
                 "ADDON_LOADED", "ADDON_RESTRICTION_STATE_CHANGED" }

function K:Refresh()
    self:Build()
    local db = DB()
    local on = MP:IsEnabled()
    GUI:SetMoverEnabled(MP.KEYS_MOVER, on and db.enabled)
    self.preview = on and db.enabled and (MP.previewKeys or GUI:IsUnlocked()) or false
    local map
    if on then
        if not self.prefixes and C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
            self.prefixes = true
            C_ChatInfo.RegisterAddonMessagePrefix(PREFIX_LKS)
            C_ChatInfo.RegisterAddonMessagePrefix(PREFIX_V1)
        end
        map = {}
        if db.enabled or db.chat or db.share then
            for _, e in ipairs(EVENTS) do map[e] = "OnEvent" end
        end
        if db.chat then
            for e in pairs(REPLY) do map[e] = "OnEvent" end
        end
        self:HookLib()
    end
    MP:SetEvents(K, map)
    self:Update()
end

function K:Disable()
    MP:SetEvents(K, nil)
    local L = Lib()
    if libRegistered and L and L.Unregister then pcall(L.Unregister, K) end
    libRegistered = false
    self.preview = false
    if self.frame then GUI:RunOOC(function() K.frame:Hide() end, "mp:keys") end
    GUI:SetMoverEnabled(MP.KEYS_MOVER, false)
end
