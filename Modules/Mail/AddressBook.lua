-------------------------------------------------------------------------------
-- GravityUI v2 - Mail: Address Book (Send Mail tab)
--
-- Own button next to the To field, Blizzard menu (MenuUtil) with:
--   Last recipient, Add / Remove contact (the name in the To field),
--   Contacts, Recent, Alts, Friends (character + Battle.net), Guild.
-- Only characters on the own or a connected realm are listed (mail cannot
-- reach other realms). Clicking a name fills the To field.
--
-- Alts: own record of every character logged in with GravityUI v2 plus the
-- Alt Manager's characters when that data exists. Recent: names of mails
-- sent successfully (SendMail hook + MAIL_SEND_SUCCESS).
-------------------------------------------------------------------------------
local _, GUI = ...
local MAIL = GUI:GetModule("Mail")
if not MAIL then return end
local W = GUI.Widgets
local DB, G = MAIL.DB, MAIL.G
local Str = MAIL.Str

local AB = MAIL:Part("addressbook", {})
MAIL.AddressBook = AB

local MAX_ENTRIES = 250       -- per list
local SCROLL_AT   = 20        -- lists longer than this scroll
local SCROLL_H    = 400

local abOwner = {}
local button
local pendingTo
local hooked = false

local function NameBox() return rawget(_G, "SendMailNameEditBox") end

local function CurrentName()
    local eb = NameBox()
    if not eb then return nil end
    return MAIL.CleanName(eb:GetText())
end

function AB.Fill(target)
    local eb = NameBox()
    target = Str(target)
    if not (eb and target) then return end
    eb:SetText(target)
    local subj = rawget(_G, "SendMailSubjectEditBox")
    if subj and subj:IsVisible() then subj:SetFocus() end
end

local function MyFaction()
    local f = rawget(_G, "UnitFactionGroup")
    return f and Str((f("player"))) or nil
end

local function IsMe(name, realm)
    return MAIL.SameName(name, Str(UnitName("player")) or "") and MAIL.IsMyRealm(realm)
end

local function Dim(text) return "|cff808080" .. text .. "|r" end

local function ByOnlineName(a, b)
    if (a.online and true or false) ~= (b.online and true or false) then return a.online and true or false end
    return a.sort < b.sort
end

-- localized class name -> class file (Battle.net only gives the localized one)
local classByName
local function ClassFile(localized)
    if not localized then return nil end
    if not classByName then
        classByName = {}
        for _, t in ipairs({ rawget(_G, "LOCALIZED_CLASS_NAMES_MALE"), rawget(_G, "LOCALIZED_CLASS_NAMES_FEMALE") }) do
            if type(t) == "table" then
                for file, loc in pairs(t) do classByName[loc] = file end
            end
        end
    end
    return classByName[localized]
end

-------------------------------------------------------------------------------
-- Lists: { text, target, sort, online }
-------------------------------------------------------------------------------
function AB.Contacts()
    local out = {}
    for _, n in ipairs(G().contacts) do
        if Str(n) then out[#out + 1] = { text = n, target = n, sort = n:lower() } end
    end
    return out
end

function AB.Recent()
    local out = {}
    for i, n in ipairs(G().recent) do
        if Str(n) then out[#out + 1] = { text = n, target = n, sort = ("%03d"):format(i) } end
    end
    return out
end

function AB.Alts()
    local out, seen = {}, {}
    local mine = MyFaction()
    local function Add(name, realm, class, level, faction)
        name, realm = Str(name), Str(realm)
        if not (name and realm) or IsMe(name, realm) or not MAIL.IsConnected(realm) then return end
        local key = name:lower() .. "-" .. MAIL.RealmKey(realm)
        if seen[key] then return end
        faction = Str(faction)
        local other = faction and mine and faction ~= mine
        if other and not DB().abOtherFaction then return end
        seen[key] = true
        local label = MAIL.ClassText(MAIL.IsMyRealm(realm) and name or (name .. "-" .. realm), Str(class))
        local info = {}
        if tonumber(level) then info[#info + 1] = tostring(level) end
        if other then info[#info + 1] = "|cffff6060" .. faction .. "|r" end
        out[#out + 1] = {
            text = label .. (#info > 0 and ("  " .. Dim(table.concat(info, " "))) or ""),
            target = MAIL.Target(name, realm), sort = name:lower(),
        }
    end
    local am = GUI.db.global.altmanager
    if type(am) == "table" and type(am.characters) == "table" then
        for _, c in pairs(am.characters) do
            if type(c) == "table" then Add(c.name, c.realm, c.class, c.level, c.faction) end
        end
    end
    for _, a in pairs(G().alts) do
        if type(a) == "table" then Add(a.name, a.realm, a.class, a.level, a.faction) end
    end
    table.sort(out, ByOnlineName)
    return out
end

function AB.Friends()
    local out, seen = {}, {}
    local function Add(name, realm, class, online, note)
        if IsMe(name, realm) or not MAIL.IsConnected(realm) then return end
        local target = MAIL.Target(name, realm)
        local key = target:lower()
        if seen[key] then return end
        seen[key] = true
        local label = MAIL.ClassText(MAIL.IsMyRealm(realm) and name or target, class)
        if not online then label = Dim(MAIL.IsMyRealm(realm) and name or target) end
        out[#out + 1] = { text = label .. (note and ("  " .. Dim(note)) or ""), target = target, sort = name:lower(), online = online }
    end

    local FL = rawget(_G, "C_FriendList")
    if FL and FL.GetNumFriends and FL.GetFriendInfoByIndex then
        for i = 1, tonumber(FL.GetNumFriends()) or 0 do
            local f = FL.GetFriendInfoByIndex(i)
            local name, realm = MAIL.Split(f and f.name)
            if name then
                local class
                local byGUID = rawget(_G, "GetPlayerInfoByGUID")
                if byGUID and Str(f.guid) then
                    local ok, _, file = pcall(byGUID, f.guid)
                    if ok then class = Str(file) end
                end
                Add(name, realm, class, f.connected and true or false)
            end
        end
    end

    -- Battle.net friends playing Retail on a connected realm, same faction
    local BN = rawget(_G, "C_BattleNet")
    local num = rawget(_G, "BNGetNumFriends") and tonumber((BNGetNumFriends())) or 0
    if BN and BN.GetFriendNumGameAccounts and BN.GetFriendGameAccountInfo then
        local mine = MyFaction()
        local wow = rawget(_G, "BNET_CLIENT_WOW") or "WoW"
        local retail = rawget(_G, "WOW_PROJECT_MAINLINE") or 1
        for i = 1, num do
            local acc = BN.GetFriendAccountInfo and BN.GetFriendAccountInfo(i)
            local accName = acc and Str(acc.accountName)
            for j = 1, tonumber(BN.GetFriendNumGameAccounts(i)) or 0 do
                local g = BN.GetFriendGameAccountInfo(i, j)
                if g and g.isOnline and g.clientProgram == wow and (g.wowProjectID == nil or g.wowProjectID == retail) then
                    local name, realm = Str(g.characterName), Str(g.realmName)
                    local faction = Str(g.factionName)
                    if name and realm and (not (faction and mine) or faction == mine) then
                        Add(name, realm, ClassFile(Str(g.className)), true, accName)
                    end
                end
            end
        end
    end
    table.sort(out, ByOnlineName)
    return out
end

function AB.Guild()
    local out = {}
    if not IsInGuild() then return out end
    local offline = DB().abGuildOffline
    for i = 1, tonumber(GetNumGuildMembers()) or 0 do
        local full, _, _, level, _, _, _, _, online, _, class = GetGuildRosterInfo(i)
        local name, realm = MAIL.Split(full)
        if name and (online or offline) and not IsMe(name, realm) and MAIL.IsConnected(realm) then
            local target = MAIL.Target(name, realm)
            local shown = MAIL.IsMyRealm(realm) and name or target
            local label = online and MAIL.ClassText(shown, Str(class)) or Dim(shown)
            out[#out + 1] = {
                text = label .. (tonumber(level) and ("  " .. Dim(tostring(level))) or ""),
                target = target, sort = name:lower(), online = online and true or false,
            }
        end
    end
    table.sort(out, ByOnlineName)
    return out
end

-------------------------------------------------------------------------------
-- Menu
-------------------------------------------------------------------------------
local function AddList(root, title, list, empty)
    local sub = root:CreateButton(("%s  %s"):format(title, Dim("(" .. #list .. ")")))
    if #list == 0 then
        sub:CreateTitle(empty)
        return
    end
    if #list > SCROLL_AT and sub.SetScrollMode then sub:SetScrollMode(SCROLL_H) end
    for i = 1, math.min(#list, MAX_ENTRIES) do
        local e = list[i]
        sub:CreateButton(e.text, function() AB.Fill(e.target) end)
    end
end

local function Generator(_, root)
    local db = DB()
    if root.SetTag then root:SetTag("MENU_GRAVITYUI_MAIL_ADDRESSBOOK") end
    root:CreateTitle("Address Book")
    local last = db.abRecent and Str(G().recent[1])
    if last then
        root:CreateButton("Last recipient: |cffffffff" .. last .. "|r", function() AB.Fill(last) end)
    end
    local cur = CurrentName()
    if cur then
        if MAIL:HasContact(cur) then
            root:CreateButton("Remove contact: |cffffffff" .. cur .. "|r", function()
                if MAIL:RemoveContact(cur) then MAIL:Print(("Removed %s from your contacts."):format(cur)) end
                GUI:Fire("MAIL_CONTACTS_CHANGED")
            end)
        else
            root:CreateButton("Add contact: |cffffffff" .. cur .. "|r", function()
                local n = MAIL:AddContact(cur)
                if n then MAIL:Print(("Added %s to your contacts."):format(n)) end
                GUI:Fire("MAIL_CONTACTS_CHANGED")
            end)
        end
    end
    root:CreateDivider()
    if db.abContacts then AddList(root, "Contacts", AB.Contacts(), "No contacts yet - type a name, then \"Add contact\".") end
    if db.abRecent then AddList(root, "Recent", AB.Recent(), "Nothing sent yet.") end
    if db.abAlts then AddList(root, "Alts", AB.Alts(), "No alts on connected realms yet.") end
    if db.abFriends then AddList(root, "Friends", AB.Friends(), "No friends on connected realms.") end
    if db.abGuild then
        AddList(root, "Guild", AB.Guild(), IsInGuild() and (db.abGuildOffline and "Nobody found." or "Nobody else online.") or "Not in a guild.")
    end
end

function AB.Open(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    if DB().abGuild and IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster()       -- server throttled, refreshes the list for next time
    end
    MenuUtil.CreateContextMenu(owner, Generator)
end

-------------------------------------------------------------------------------
-- Button & recent recipients
-------------------------------------------------------------------------------
local function Build()
    if button then return button end
    local eb, frame = NameBox(), rawget(_G, "SendMailFrame")
    if not (eb and frame) then return nil end
    local b = W:Button(frame, "", 22, 22, function(self) AB.Open(self) end)
    b:ClearAllPoints()
    -- Postal's Black Book sits right of the To field: ours goes next to it
    local postal = rawget(_G, "Postal_BlackBookButton")
    if postal and postal.GetObjectType then
        b:SetPoint("LEFT", postal, "RIGHT", 2, 0)
    else
        b:SetPoint("LEFT", eb, "RIGHT", 4, 0)
    end
    b:SetFrameLevel(eb:GetFrameLevel() + 2)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 3, -3)
    icon:SetPoint("BOTTOMRIGHT", -3, 3)
    icon:SetTexture([[Interface\Icons\INV_Letter_15]])
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    W:SetTooltip(b, "Address Book",
        "Alts, friends, guild members, contacts and recent recipients on your connected realms. Click a name to fill in the To field.")
    button = b
    return b
end

local function OnSendMail(target)
    if MAIL:IsEnabled() then pendingTo = Str(target) end
end

local function OnSendSuccess()
    if pendingTo and MAIL:IsEnabled() then MAIL:AddRecent(pendingTo) end
    pendingTo = nil
end

local function ShowButton(on)
    if on then
        local b = Build()
        if b then b:Show() end
    elseif button then
        button:Hide()
    end
end

function AB:Update(active)
    MAIL.Events(abOwner, active, OnSendSuccess, "MAIL_SEND_SUCCESS")
    if active and not hooked and type(rawget(_G, "SendMail")) == "function" then
        hooked = true
        hooksecurefunc("SendMail", OnSendMail)
    end
    ShowButton(active and DB().addressBook and true or false)
end

function AB:OnMailShow()
    if MAIL:IsEnabled() and DB().addressBook then ShowButton(true) end
end
