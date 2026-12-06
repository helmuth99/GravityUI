-------------------------------------------------------------------------------
-- GravityUI v2 - Options: Guild Tools (Invite | Assist)
-- Getters resolve the profile lazily; the tabs are rebuilt when a name list
-- changes (rows are added / removed).
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local GT = GUI:GetModule("GuildTools")
if not GT then return end
local DB = GT.DB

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

local function Is(key) return function() return DB()[key] end end

local function Toggle(S, label, key, tip, dep)
    local t = S:Toggle(label,
        function() return DB()[key] end,
        function(v) GT:Set(key, v and true or false) end,
        tip)
    if dep then Dep(t, dep) end
    return t
end

-- tab rebuilt from scratch when its structure changes; Refresh (tab shown)
-- also asks for fresh roster data, roster updates only re-read the values
local function DynamicTab(id, build)
    return function(content, width)
        local D = {}
        function D:Rebuild()
            if self.page then self.page:Hide() end
            local page = CreateFrame("Frame", nil, content)
            page:SetPoint("TOPLEFT")
            page:SetWidth(width + 16)
            local L = W:Layout(page, width)
            self.enabled = GT:IsEnabled()
            if not self.enabled then
                L:Text("|cffff5555The Guild Tools module is disabled.|r Use the power button next to \"Guild Tools\" in the sidebar.")
            end
            build(L, self)
            L:CloseSection()
            content:SetHeight(page:GetHeight())
            self.page, self.L = page, L
        end
        function D:Update()
            if self.enabled ~= GT:IsEnabled() then self:Rebuild() end
            if self.L then self.L:Refresh() end
        end
        function D:Refresh()
            GT:RequestRoster()          -- throttled (10 s)
            self:Update()
        end
        function D:Later()
            C_Timer.After(0, function() D:Rebuild() end)
        end
        D:Rebuild()
        GT:OnChange("options:" .. id, function()
            if D.page and D.page:IsVisible() then D:Update() end
        end)
        return D
    end
end

-- one name of a list with a remove button (half a row)
local function NameRow(parent, width, name, onRemove)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 26)
    local fs = W:Text(f, 12)
    fs:SetPoint("LEFT", 0, 0)
    fs:SetPoint("RIGHT", -80, 0)
    fs:SetJustifyH("LEFT")
    fs:SetText(name)
    local b = W:Button(f, "Remove", 72, 20, onRemove, "danger")
    b:SetPoint("RIGHT", 0, 0)
    f.layoutHeight = 26
    return f
end

-- editable name list: add (comma separated), the whole list as text, rows
local function NameList(L, D, title, key, addTip, emptyText)
    local function List() return DB()[key] end
    local function Changed()
        GT:Apply()
        GT:Notify()
        D:Later()
    end
    local S = L:Section(title)
    S:Edit("Add names", function() return "" end, function(v)
        if GT.AddNames(List(), v) > 0 then Changed() end
    end, false, addTip)
    S:Button(nil, "Clear list", function()
        local n = #List()
        if n == 0 then return end
        Confirm(("Remove all %d names from the list?"):format(n), function()
            wipe(List())
            Changed()
        end)
    end, "danger")
    S:Edit("As text", function() return GT.JoinNames(List()) end, function(v)
        v = v or ""
        if v == GT.JoinNames(List()) then return end
        GT.SetNames(List(), v)
        Changed()
    end, true, "The whole list, comma separated. Paste a comma separated list here to replace it.")
    local list = List()
    if #list == 0 then
        L:Text(emptyText)
        return
    end
    for i, name in ipairs(list) do
        local index = i
        S:Custom(nil, NameRow(S, S.colW - 28, name, function()
            GT.RemoveName(List(), index)
            Changed()
        end))
    end
end

-------------------------------------------------------------------------------
-- Invite
-------------------------------------------------------------------------------
local function SetAllRanks(on)
    local ranks = DB().ranks
    local _, count = GT:Ranks()
    if count == 0 then count = GT.MAX_RANKS end
    for i = 0, GT.MAX_RANKS - 1 do
        ranks[i] = (on and i < count) and true or nil
    end
    GT:Notify()
    GUI:NotifySettingsChanged()
end

local function BuildInvite(L, D)
    local S = L:Section("Invite")
    local preview = W:Label(S, "", 12, "text", S:GetWidth() - 28)
    function preview:Refresh()
        local text
        if GT:IsInviting() then
            local sent, total = GT:InviteProgress()
            text = total > 0 and ("Inviting ... %d of %d sent."):format(sent, total) or "Reading the guild roster ..."
        else
            text = GT:PreviewText() .. "."
        end
        self.text:SetText(text)
    end
    preview:Refresh()
    S:Custom(nil, preview, true)
    local invite = S:Button(nil, "Invite selected ranks now", function() GT:InviteRanks() end, "primary",
        "Same as /guiinv: invites every online member of the ticked ranks. A party that gets too big becomes a raid.")
    Dep(invite, function() return GT:IsEnabled() and not GT:IsInviting() end)
    local stop = S:Button(nil, "Stop inviting", function() GT:StopInvites() end, "danger")
    Dep(stop, function() return GT:IsInviting() end)

    S = L:Section("Guild Ranks")
    for i = 0, GT.MAX_RANKS - 1 do
        local rank = i
        local t = S:Toggle(GT:RankLabel(rank),
            function() return DB().ranks[rank] end,
            function(v)
                DB().ranks[rank] = v and true or nil
                GT:Notify()
            end)
        local base = t.Refresh
        function t:Refresh()
            base(self)
            local _, count = GT:Ranks()
            local used = not IsInGuild() or count == 0 or rank < count
            local cell = self:GetParent()
            if cell and cell.label then
                cell.label:SetText(used and GT:RankLabel(rank) or ("Rank %d |cFF808080(not used)|r"):format(rank))
            end
            -- a stale tick on an unused rank can still be removed
            W:SetEnabled(self, used or DB().ranks[rank] and true or false)
        end
        t:Refresh()
    end
    S:Button(nil, "Select all", function() SetAllRanks(true) end)
    S:Button(nil, "Select none", function() SetAllRanks(false) end)

    S = L:Section("Filters & Behavior")
    Toggle(S, "Only max level characters", "maxLevelOnly", "Skips characters below the level cap (alts, new recruits).")
    Toggle(S, "Skip AFK / DND members", "skipAway", "Members flagged away or busy are not invited.")
    S:Slider("Delay between invites", 0.05, 2, 0.05,
        function() return DB().delay end,
        function(v) DB().delay = v end,
        "Time between two invites. Very short delays can run into the server's invite limit in big guilds.", "%.2f s")
    Toggle(S, "Ask before converting to a raid", "confirmRaid",
        "Shows a confirmation when the invites would turn your group (or you alone) into a raid.")
    Toggle(S, "Chat feedback", "feedback", "Prints a summary of every invite run and promotion. Errors always show.")

    NameList(L, D, "Never Invite", "exclude",
        "Type a name and press Enter. Several names: separate them with commas. Use Name-Realm for a character of another realm, a name alone matches any realm.",
        "Nobody listed - every online member of the ticked ranks is invited.")

    L:Text("|cFF30D1FF/guiinv|r invites, |cFF30D1FF/guiinv count|r shows how many would be invited, |cFF30D1FF/guiinv stop|r cancels. "
        .. "Members on the mobile app and members already in your group are skipped, a raid holds at most 40. "
        .. "You need to lead the group (or be a raid assistant). Not possible in dungeon / raid finder groups.")
    return D
end

-------------------------------------------------------------------------------
-- Assist
-------------------------------------------------------------------------------
local function RankItems()
    local _, count = GT:Ranks()
    if count == 0 then count = GT.MAX_RANKS end
    local out = {}
    for i = 0, count - 1 do out[#out + 1] = { value = i, text = GT:RankLabel(i) } end
    return out
end

local function BuildAssist(L, D)
    local S = L:Section("Raid Assistants")
    Toggle(S, "Promote automatically", "autoAssist",
        "Players of the list below (and guild officers, when switched on) become raid assistants as soon as they join your raid. Needs you to be the raid leader.")
    S:Button(nil, "Update roles now", function() GT:UpdateRolesNow() end, "primary",
        "Promotes everyone who should be an assistant right now - also players who were demoted before. Same as /guiroles.")

    S = L:Section("Guild Officers")
    Toggle(S, "Promote guild officers", "promoteRanks",
        "Also promotes guild members up to the chosen rank (rank 0 is the Guild Master).")
    local d = S:Dropdown("Up to rank", RankItems,
        function() return DB().promoteRank end,
        function(v) GT:Set("promoteRank", v) end,
        "Guild members of this rank and every rank above it are promoted.")
    Dep(d, Is("promoteRanks"))

    NameList(L, D, "Assistants", "assist",
        "Type a name and press Enter. Several names: separate them with commas. Use Name-Realm for a character of another realm, a name alone matches any realm.",
        "No names yet.")

    L:Text("Assistants only exist in raids, a 5-player party has none. Promotions wait until combat ends, and each player is promoted once "
        .. "per stay in the group, so demoting someone by hand sticks until they leave. Main tank assignment is protected by the game and "
        .. "cannot be automated.")
    return D
end

GUI.Options:RegisterPage({
    key = "guildtools", label = "Guild Tools", order = 57, group = "Modules",
    module = "GuildTools",
    desc = "Invite whole guild ranks with one click or /guiinv, and promote raid assistants automatically.",
    keywords = "guild invite guiinv guiroles rank ranks officer raider trial alt assist assistant promote leader raid convert roles exclude",
    tabs = {
        { key = "invite", label = "Invite", build = DynamicTab("invite", BuildInvite) },
        { key = "assist", label = "Assist", build = DynamicTab("assist", BuildAssist) },
    },
})
