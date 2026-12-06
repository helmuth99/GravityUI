-------------------------------------------------------------------------------
-- GravityUI v2 - Options: Mail (General | Address Book)
-- Getters resolve the profile lazily; a tab is rebuilt when one of its lists
-- changes (rows are added / removed).
-------------------------------------------------------------------------------
local _, GUI = ...
local W, T = GUI.Widgets, GUI.Theme
local MAIL = GUI:GetModule("Mail")
if not MAIL then return end
local DB, G = MAIL.DB, MAIL.G

local function Confirm(text, fn)
    StaticPopup_Show("GRAVITYUIV2_CONFIRM", text, nil, { fn = fn })
end

-- enable state follows fn() (dependent rows)
local function Dep(ctrl, fn)
    local base = ctrl.Refresh
    function ctrl:Refresh()
        if base then base(self) end
        W:SetEnabled(self, fn() and true or false)
    end
    ctrl:Refresh()
    return ctrl
end

local function Is(...)
    local keys = { ... }
    return function()
        for _, k in ipairs(keys) do
            if not DB()[k] then return false end
        end
        return true
    end
end

local function Toggle(S, label, key, tip, dep)
    local t = S:Toggle(label,
        function() return DB()[key] end,
        function(v) MAIL:Set(key, v and true or false) end,
        tip)
    if dep then Dep(t, dep) end
    return t
end

local function Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

-- text that is re-read on every refresh
local function LiveText(S, fn)
    local l = W:Label(S, fn(), 12, "text", S:GetWidth() - 28)
    function l:Refresh() self.text:SetText(fn()) end
    S:Custom(nil, l, true)
    return l
end

-- one entry of a list with a remove button
local function Row(parent, width, text, button, onClick)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 26)
    local fs = W:Text(f, 12)
    fs:SetPoint("LEFT", 0, 0)
    fs:SetPoint("RIGHT", -86, 0)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    local b = W:Button(f, button, 78, 20, onClick, "danger")
    b:SetPoint("RIGHT", 0, 0)
    f.layoutHeight = 26
    return f
end

-- tab rebuilt from scratch when its structure changes
local function DynamicTab(id, build)
    return function(content, width)
        local D = {}
        function D:Rebuild()
            if self.page then self.page:Hide() end
            local page = CreateFrame("Frame", nil, content)
            page:SetPoint("TOPLEFT")
            page:SetWidth(width + 16)
            local L = W:Layout(page, width)
            self.enabled = MAIL:IsEnabled()
            if not self.enabled then
                L:Text("|cffff5555The Mail module is disabled.|r Use the power button next to \"Mail\" in the sidebar.")
            end
            build(L, self)
            L:CloseSection()
            content:SetHeight(page:GetHeight())
            self.page, self.L = page, L
        end
        function D:Refresh()
            if self.enabled ~= MAIL:IsEnabled() then self:Rebuild() return end
            if self.L then self.L:Refresh() end
        end
        function D:Later()
            C_Timer.After(0, function() D:Rebuild() end)
        end
        D:Rebuild()
        GUI:On("MAIL_CONTACTS_CHANGED", "mailoptions:" .. id, function()
            if D.page and D.page:IsVisible() then D:Later() end
        end)
        return D
    end
end

-------------------------------------------------------------------------------
-- General
-------------------------------------------------------------------------------
local function FontGet(key) return function() return DB().buttonFont[key] end end
local function FontSet(key)
    return function(v)
        DB().buttonFont[key] = v
        if MAIL.OpenAll then MAIL.OpenAll:ApplyFonts() end
    end
end

local function GoldText()
    local s = MAIL:GetGoldStats()
    local lines = {
        ("This session: %s from mail, gold change %s."):format(MAIL.Money(s.session),
            (s.change >= 0 and "+" or "-") .. MAIL.Money(math.abs(s.change))),
    }
    local r = s.lastRun
    if r then
        lines[#lines + 1] = ("Last Open All: %s and %s from %s."):format(MAIL.Money(r.gold),
            MAIL.Plural(r.items or 0, "item"), MAIL.Plural(r.mails or 0, "mail"))
    end
    return table.concat(lines, "\n")
end

local function ExpiryText()
    local list = MAIL:ExpiryList(3650)
    if #list == 0 then
        return "No mail with gold or items stored. Each character's mailbox is read when you open it."
    end
    local lines = {}
    for i, e in ipairs(list) do
        if i > 12 then
            lines[#lines + 1] = ("... and %d more"):format(#list - 12)
            break
        end
        lines[#lines + 1] = MAIL:ExpiryLine(e)
    end
    return table.concat(lines, "\n")
end

local function BuildGeneral(L, D)
    local postal = MAIL.OpenAll and MAIL.OpenAll.PostalLoaded()
    local S = L:Section("Open All")
    Toggle(S, "Open All button", "openAll",
        "Our Open All button replaces Blizzard's on the inbox. Click: gold and items. Right-click: gold only. "
        .. "Shift-click: also deletes empty letters. Click again to stop. COD and GM mails are never opened.")
    S:Slider("Keep bag slots free", 0, 20, 1,
        function() return DB().keepFree end,
        function(v) DB().keepFree = v end,
        "Items are only taken while more bag slots than this are free. Gold is always collected.", "%d")
    Toggle(S, "Chat summary", "summary",
        "\"Collected 1,234g and 23 items from 37 mails\" after every run. A bags full warning always shows.", Is("openAll"))
    Toggle(S, "Always delete empty letters", "deleteEmpty",
        "After collecting, mails without gold or items are deleted - also without Shift. Letters from players are only deleted when they have no text (see below).",
        Is("openAll"))
    Toggle(S, "Also delete letters with text from players", "deletePlayerText",
        "Applies to Shift-click and the option above. A mail is never deleted while it holds gold or items or is COD.",
        Is("openAll"))
    if postal then
        Note(S, "|cffffd100Postal is loaded:|r its Open All is used and our button stays hidden.")
    end

    S = L:Section("Open All Text")
    S:Dropdown("Font", function() return T:FontOverrideItems() end, FontGet("font"), FontSet("font"),
        "\"Global font\" uses the GravityUI theme font. Button and progress line.")
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, FontGet("outline"), FontSet("outline"))
    S:Slider("Font size", 8, 20, 1, FontGet("size"), FontSet("size"))

    S = L:Section("Gold")
    Toggle(S, "Gold report in chat", "trackGold",
        "When the mailbox closes: gold received from mail this visit, this session, and the session's total gold change. Skipped when the Open All summary already showed it.")
    LiveText(S, GoldText)

    S = L:Section("Mail Expiry")
    Toggle(S, "Warn at login", "expiryWarn",
        "Lists characters whose mail with gold or items runs out soon (returned to the sender or deleted). Read whenever a character opens the mailbox.")
    S:Slider("Warn when less than", 1, 30, 1,
        function() return DB().expiryDays end,
        function(v) DB().expiryDays = v end, nil, "%d days")
    S:Button(nil, "Check now", function() MAIL:CheckExpiry(true) end, "primary", "Prints the list to chat.")
    S:Button(nil, "Forget stored mail", function()
        Confirm("Forget the stored mail expiry of every character?", function()
            wipe(G().expiry)
            D:Later()
        end)
    end, "danger")
    LiveText(S, ExpiryText)
    return D
end

-------------------------------------------------------------------------------
-- Address Book
-------------------------------------------------------------------------------
local function AltText(a)
    local t = MAIL.ClassText(a.name .. "-" .. a.realm, a.class)
    if a.level then t = t .. ("  |cff808080%s%s|r"):format(a.level, a.faction and (" " .. a.faction) or "") end
    return t
end

local function BuildBook(L, D)
    local S = L:Section("Address Book")
    Toggle(S, "Address book button", "addressBook",
        "A button next to the To field on the Send Mail tab. Click a name to fill it in.")
    local on = Is("addressBook")
    Toggle(S, "Contacts", "abContacts", "Names you added. The menu adds or removes the name in the To field.", on)
    Toggle(S, "Recent recipients", "abRecent", ("The last %d names you sent mail to, plus \"Last recipient\" on top."):format(MAIL.RECENT_MAX), on)
    Toggle(S, "Alts", "abAlts", "Your characters (Alt Manager data and every character logged in with GravityUI v2) on connected realms.", on)
    Toggle(S, "Alts of the other faction", "abOtherFaction", "Shown with their faction - the game may refuse mail across factions.", Is("addressBook", "abAlts"))
    Toggle(S, "Friends", "abFriends", "Character friends and Battle.net friends playing on a connected realm (same faction).", on)
    Toggle(S, "Guild", "abGuild", "Online guild members on connected realms.", on)
    Toggle(S, "Offline guild members", "abGuildOffline", "Lists the whole guild roster, offline members dimmed.", Is("addressBook", "abGuild"))

    -- contacts
    S = L:Section("Contacts")
    S:Edit("Add names", function() return "" end, function(v)
        local added = 0
        for raw in tostring(v or ""):gmatch("[^,;\n]+") do
            if MAIL:AddContact(raw) then added = added + 1 end
        end
        if added > 0 then D:Later() end
    end, false, "Type a name and press Enter. Several names: separate them with commas. Use Name-Realm for a character of another (connected) realm.")
    S:Button(nil, "Clear contacts", function()
        local n = #G().contacts
        if n == 0 then return end
        Confirm(("Remove all %d contacts?"):format(n), function()
            wipe(G().contacts)
            D:Later()
        end)
    end, "danger")
    local contacts = G().contacts
    if #contacts == 0 then
        Note(S, "No contacts yet.")
    else
        for _, name in ipairs(contacts) do
            local n = name
            S:Custom(nil, Row(S, S.colW - 28, n, "Remove", function()
                MAIL:RemoveContact(n)
                D:Later()
            end))
        end
    end

    -- recent
    S = L:Section("Recent Recipients")
    local recent = G().recent
    if #recent == 0 then
        Note(S, "Nobody yet - names are added when a mail was sent successfully.")
    else
        S:Button(nil, "Clear recent", function()
            wipe(G().recent)
            D:Later()
        end, "danger")
        for i, name in ipairs(recent) do
            local index = i
            S:Custom(nil, Row(S, S.colW - 28, name, "Remove", function()
                table.remove(G().recent, index)
                D:Later()
            end))
        end
    end

    -- alts recorded by this module
    S = L:Section("Known Characters")
    local keys = {}
    for k, a in pairs(G().alts) do
        if type(a) == "table" and a.name and a.realm then keys[#keys + 1] = k end
    end
    table.sort(keys, function(a, b) return a:lower() < b:lower() end)
    if #keys == 0 then
        Note(S, "Characters are added when they log in.")
    else
        Note(S, "Characters this module has seen (the Alt Manager's characters are listed in the menu as well). Forget renamed or deleted ones here.")
        for _, k in ipairs(keys) do
            local key = k
            S:Custom(nil, Row(S, S.colW - 28, AltText(G().alts[key]), "Forget", function()
                G().alts[key] = nil
                if key == MAIL.CharKey() then MAIL:RecordCharacter() end
                D:Later()
            end))
        end
    end

    L:Text("Mail only reaches characters on your own or a connected realm, so the menu lists nothing else. Guild members and friends come from the game's lists when the menu opens.")
    return D
end

GUI.Options:RegisterPage({
    key = "mail", label = "Mail", order = 62, group = "Modules",
    module = "Mail",
    desc = "Open All with progress and summary, address book on the Send Mail tab, gold report and mail expiry warnings.",
    keywords = "mail mailbox inbox open all collect gold items cod postal address book contacts alts friends guild recent recipient send expiry expire delete letters",
    tabs = {
        { key = "general", label = "General", build = DynamicTab("general", BuildGeneral) },
        { key = "book", label = "Address Book", build = DynamicTab("book", BuildBook) },
    },
})
