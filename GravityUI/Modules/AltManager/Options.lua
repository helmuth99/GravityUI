-------------------------------------------------------------------------------
-- GravityUI - Options: Alt Manager
-- Tabs: General | Columns & Filters | Currencies | Characters
-- Every setter re-renders the dashboard right away (no reload).
-------------------------------------------------------------------------------
local _, GUI = ...
local AM = GUI:GetModule("AltManager")
if not AM then return end

local W = GUI.Widgets
local T = GUI.Theme
local S = AM.Season
local Cols = AM.Columns

local function P() return AM:DB() end
local function Sub(key) return function() return AM:DB()[key] end end

local function Refresh() AM:Refresh() end
local function FontsChanged()
    if AM.Window then AM.Window.fontVer = AM.Window.fontVer + 1 end
    AM:Refresh()
end
local function WindowChanged()
    if AM.Window then AM.Window:ApplySettings() end
    AM:Refresh()
end

local function Get(ref, k) return function() return ref()[k] end end
local function Set(ref, k, after)
    return function(v)
        ref()[k] = v
        if after then after() else Refresh() end
    end
end
-- boolean that defaults to "on" (nil / true = on)
local function GetOn(ref, k) return function() return ref()[k] ~= false end end
local function SetOn(ref, k, after)
    return function(v)
        ref()[k] = v and true or false
        if after then after() else Refresh() end
    end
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

local function Note(S_, text)
    S_:Custom(nil, W:Label(S_, text, 11, "textDim", S_:GetWidth() - 28), true)
end

local function IconText(icon, text)
    return ("|T%s:14:14:0:0:64:64:5:59:5:59|t %s"):format(tostring(icon or 134400), text or "")
end

local function Confirm(text, fn)
    if AM.Window and AM.Window.Confirm then AM.Window.Confirm(text, fn) else fn() end
end

-------------------------------------------------------------------------------
-- General
-------------------------------------------------------------------------------
local DENSITY = {
    { value = "comfortable", text = "Comfortable" },
    { value = "compact",     text = "Compact" },
}
local LAYOUT = {
    { value = "columns", text = "Characters as columns" },
    { value = "rows",    text = "Characters as rows" },
}

local function TextSection(L, title, which)
    local ref = function() return P().fonts[which] end
    local S_ = L:Section(title)
    S_:Dropdown("Font", function() return T:FontOverrideItems() end, Get(ref, "font"), Set(ref, "font", FontsChanged),
        "\"Global font\" uses the GravityUI theme font.")
    S_:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, Get(ref, "outline"), Set(ref, "outline", FontsChanged))
    S_:Slider("Font size", 8, 20, 1, Get(ref, "size"), Set(ref, "size", FontsChanged))
    return S_
end

local function BuildGeneral(content, width)
    local L = W:Layout(content, width)
    local S_

    S_ = L:Section("Dashboard")
    S_:Button("Dashboard", "Open Alt Manager", function() AM:Open() end, "primary",
        "Opens the account-wide character overview. Also: /guialt")
    S_:Button("This character", "Refresh data", function()
        S:Invalidate(true)   -- also re-detects the season's crests
        if AM.Collect and AM:IsEnabled() then AM.Collect:QueueAll(0, true) end
    end, nil, "Reads item level, keystone, vault, lockouts and currencies of this character again.")
    S_:Button("Keystones", "Announce to group", function() if AM.Collect then AM.Collect:AnnounceAll() end end, nil,
        "Posts every character's keystone to your group (party, raid or instance chat). Outside a group the list is printed to your chat frame. While chat is locked down (keys, encounters) the message waits.")
    S_:Button("Keystones", "Announce to guild", function() if AM.Collect then AM.Collect:AnnounceAll("GUILD") end end, nil,
        "Posts every character's keystone to guild chat.")

    S_ = L:Section("Behavior")
    S_:Toggle("Right-click on the GravityUI minimap button", Get(P, "openOnRightClick"), Set(P, "openOnRightClick"),
        "A right-click on GravityUI's own minimap / Icon Catcher button opens the Alt Manager (instead of its default right-click action).")
    S_:Toggle("Announce new keystone in group", Get(P, "announceKeystone"), Set(P, "announceKeystone"),
        "When your own keystone changes (new key, upgrade after a run) the link is posted to party / raid / instance chat. Waits while chat is locked down.")

    S_ = L:Section("Window")
    S_:Dropdown("Layout", LAYOUT, Get(P, "layout"), Set(P, "layout"),
        "Characters as columns: characters side by side at the top, the data as rows below (v1 style; drag a character to reorder).\nCharacters as rows: one row per character, the data as sortable columns.")
    S_:Dropdown("Row density", DENSITY, Get(P, "density"), Set(P, "density"))
    S_:Slider("Scale", 0.6, 1.5, 0.05, Get(P, "scale"), Set(P, "scale", WindowChanged), nil, "%.2f")
    S_:Toggle("Logged-in character on top", Get(P, "pinCurrent"), Set(P, "pinCurrent"))
    S_:Toggle("Striped rows", Get(P, "zebra"), Set(P, "zebra"))
    S_:Toggle("Category captions", Get(P, "groupBand"), Set(P, "groupBand"),
        "Shows the category (Great Vault, Mythic+, Raids ...) above the column headers.")
    S_:Button("Position & size", "Reset window", function() if AM.Window then AM.Window:ResetPosition() end end)

    TextSection(L, "Header text", "header")
    TextSection(L, "Name text", "name")
    TextSection(L, "Cell text", "cell")

    S_ = L:Section("Data")
    S_:Button("All characters", "Reset all data", function()
        Confirm("Delete the Alt Manager data of ALL characters?\nEvery character is recorded again when you log in on it.",
            function() AM:ResetAllData() end)
    end, "danger", "Deletes every stored character. The logged-in character is recorded again right away.")
    return L
end

-------------------------------------------------------------------------------
-- Columns & Filters
-------------------------------------------------------------------------------
local GROUP_TIPS = {
    vault = "Great Vault progress of the raid, dungeon and world tracks.",
    prey = "Prey hunts completed this week (Midnight).",
    delves = "Delve bounty maps in the bags and the companion level.",
    dungeons = "Best key of every dungeon of the current Mythic+ season (the pool is read from the game).",
    raids = "Raid lockouts of the season's raids per difficulty.",
    currencies = "Season crests and other currencies (choose them in the Currencies tab).",
}

local function BuildColumns(content, width)
    local L = W:Layout(content, width)
    local groups = Sub("groups")
    local columns = Sub("columns")

    local S_ = L:Section("Categories")
    for _, g in ipairs(Cols.GROUPS) do
        if g.key ~= "character" then
            S_:Toggle(g.label, GetOn(groups, g.key), SetOn(groups, g.key), GROUP_TIPS[g.key])
        end
    end

    for _, g in ipairs(Cols.GROUPS) do
        local any = false
        for _, t in ipairs(Cols.TOGGLES) do if t.group == g.key then any = true break end end
        if any then
            local sec = L:Section(g.label .. " data")
            for _, t in ipairs(Cols.TOGGLES) do
                if t.group == g.key then
                    local tog = sec:Toggle(t.label, GetOn(columns, t.key), SetOn(columns, t.key))
                    if g.key ~= "character" then
                        Dep(tog, function() return groups()[g.key] ~= false end)
                    end
                end
            end
        end
    end

    local filters = Sub("filters")
    S_ = L:Section("Filters")
    S_:Toggle("Only max level characters", Get(filters, "onlyMaxLevel"), Set(filters, "onlyMaxLevel"),
        "Hides characters below the level cap (the logged-in character always shows).")
    S_:Toggle("Show characters without rating", GetOn(filters, "showZeroRated"), SetOn(filters, "showZeroRated"))
    S_:Toggle("Show hidden characters", Get(filters, "showHidden"), Set(filters, "showHidden"),
        "Hidden characters show dimmed. Hide / show a character with a right-click on its name.")

    local sort = Sub("sort")
    S_ = L:Section("Sorting")
    S_:Dropdown("Sort by", Cols.SORT_ITEMS, Get(sort, "key"), Set(sort, "key"),
        "Click a column header (characters as rows) or a row label (characters as columns) to sort by it; click again to reverse.")
    S_:Toggle("Descending", Get(sort, "desc"), Set(sort, "desc"))
    return L
end

-------------------------------------------------------------------------------
-- Currencies
-------------------------------------------------------------------------------
local CURRENCY_TEXT = {
    { value = "quantity", text = "Amount" },
    { value = "progress", text = "Season progress (earned / cap)" },
}

local function HiddenGet(id) return function() return not P().hiddenCurrencies[id] end end
local function HiddenSet(id)
    return function(v)
        P().hiddenCurrencies[id] = (not v) and true or nil
        Refresh()
    end
end

-- list of custom currency IDs (last element of the tab: grows with the list)
local function CustomList(parent, width, onResize)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 30)
    f.rows = {}
    local empty = W:Label(f, "No custom currencies.", 11, "textDim", width - 28)
    empty:SetPoint("TOPLEFT", 14, -6)

    local function Row(i)
        local r = f.rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, f)
        r:SetSize(width, 30)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * 32)
        GUI:Style(r, "panel")
        r.text = W:Text(r, 12)
        r.text:SetPoint("LEFT", 12, 0)
        r.text:SetPoint("RIGHT", -230, 0)
        r.remove = W:Button(r, "Remove", 90, 22, function()
            local list = AM:Data().customCurrencies
            for k = #list, 1, -1 do if list[k] == r.id then table.remove(list, k) end end
            S:Invalidate()
            AM:Refresh()
            f:Refresh()
        end, "danger")
        r.remove:SetPoint("RIGHT", -10, 0)
        r.toggle = W:Toggle(r, nil, function() return r.id and not P().hiddenCurrencies[r.id] end, function(v)
            if r.id then HiddenSet(r.id)(v) end
        end)
        r.toggle:SetPoint("RIGHT", r.remove, "LEFT", -16, 0)
        r.shown = W:Text(r, 11, "textDim")
        r.shown:SetPoint("RIGHT", r.toggle, "LEFT", -8, 0)
        r.shown:SetText("Shown")
        f.rows[i] = r
        return r
    end

    function f:Refresh()
        local list = AM:Data().customCurrencies
        for _, r in ipairs(self.rows) do r:Hide() end
        for i, id in ipairs(list) do
            local r = Row(i)
            r.id = id
            local info, name = S.CurrencyInfo(id)
            r.text:SetText(IconText(info and info.iconFileID, (name or "Unknown currency") .. ("  |cff8a8f99(%d)|r"):format(id)))
            r.toggle:Refresh()
            r:Show()
        end
        empty:SetShown(#list == 0)
        local h = math.max(30, #list * 32)
        self:SetHeight(h)
        self.layoutHeight = h
        if onResize then onResize(h) end
    end
    return f
end

local function BuildCurrencies(content, width)
    local L = W:Layout(content, width)
    local S_ = L:Section("Display")
    S_:Dropdown("Cell text", CURRENCY_TEXT, Get(P, "currencyText"), Set(P, "currencyText"),
        "Season progress shows earned / cap for currencies with a season cap (crests). Red = cap reached.")
    S_:Toggle("Show the currency category", GetOn(Sub("groups"), "currencies"), SetOn(Sub("groups"), "currencies"))

    local tracked = S:Tracked()
    local ids, source = S:Crests()
    S_ = L:Section("Season crests")
    local family = S:CrestFamilyName() or "?"
    Note(S_, ("Detected crests: %s (IDs %s) - %s. The newest crest family of the client that is in use is picked automatically, so the next season's crests appear without an update.")
        :format(family, table.concat(ids, ", "), source == "detected" and "found in the currency table" or "built-in fallback"))
    for _, t in ipairs(tracked) do
        if t.kind == "crest" then
            local track = S.CREST_TRACKS[t.tier] and ("  |cff8a8f99" .. S.CREST_TRACKS[t.tier] .. " track|r") or ""
            S_:Toggle(IconText(t.icon, t.name) .. track, HiddenGet(t.id), HiddenSet(t.id))
        end
    end

    S_ = L:Section("Other currencies")
    local anyExtra = false
    for _, t in ipairs(tracked) do
        if t.kind ~= "crest" and t.kind ~= "custom" then
            anyExtra = true
            S_:Toggle(IconText(t.icon, t.name), HiddenGet(t.id), HiddenSet(t.id))
        end
    end
    if not anyExtra then Note(S_, "None of the built-in season currencies exists in this client.") end

    S_ = L:Section("Custom currencies")
    S_:Edit("Add currency by ID", function() return "" end, function(text)
        local id = tonumber(tostring(text or ""):match("%d+") or "")
        if not id then return end
        local info, name = S.CurrencyInfo(id)
        if not info then
            GUI:Print(("Alt Manager: there is no currency with the ID %d."):format(id))
            return
        end
        local list = AM:Data().customCurrencies
        for _, v in ipairs(list) do if v == id then return end end
        list[#list + 1] = id
        S:Invalidate()
        if AM.Collect and AM:IsEnabled() then AM.Collect:Queue("currencies", 0.2) end
        AM:Refresh()
        GUI:Print(("Alt Manager: tracking %s (%d)."):format(name, id))
        if content.customList then content.customList:Refresh() end
    end, false, "The currency ID from Wowhead (wowhead.com/currency=ID). Other characters show it after their next login.")
    Note(S_, "Custom currencies are account-wide; every character records them from its next login on.")

    L:CloseSection()
    local y0 = L.y
    local list = CustomList(content, L.width, function(h)
        content:SetHeight(-y0 + h + W.PADDING * 2)
    end)
    content.customList = list
    L:Add(list)
    list:Refresh()
    return L
end

-------------------------------------------------------------------------------
-- Characters
-------------------------------------------------------------------------------
-- one owner for the data hook: a rebuilt page replaces the old list's handler
local charListOwner = {}
local function CharacterList(parent, width, onResize)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 30)
    f.rows = {}
    local empty = W:Label(f, "No characters recorded yet.", 11, "textDim", width - 28)
    empty:SetPoint("TOPLEFT", 14, -6)

    local function Row(i)
        local r = f.rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, f)
        r:SetSize(width, 34)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * 36)
        GUI:Style(r, "panel")
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(20, 20)
        r.icon:SetPoint("LEFT", 10, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = W:Text(r, 12)
        r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 2)
        r.info = W:Text(r, 10, "textDim")
        r.info:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, -2)
        r.remove = W:Button(r, "Remove", 74, 22, function()
            local c = AM:Characters()[r.key]
            Confirm(("Remove all Alt Manager data of %s?"):format(c and c.name or r.key), function()
                AM:RemoveCharacter(r.key)
                f:Refresh()
            end)
        end, "danger")
        r.remove:SetPoint("RIGHT", -10, 0)
        r.hide = W:Button(r, "Hide", 64, 22, function()
            local c = AM:Characters()[r.key]
            if c then AM:SetHidden(r.key, not c.hidden) end
            f:Refresh()
        end)
        r.hide:SetPoint("RIGHT", r.remove, "LEFT", -6, 0)
        r.down = W:Button(r, "Down", 54, 22, function() AM:MoveCharacter(r.key, 1); f:Refresh() end)
        r.down:SetPoint("RIGHT", r.hide, "LEFT", -6, 0)
        r.up = W:Button(r, "Up", 44, 22, function() AM:MoveCharacter(r.key, -1); f:Refresh() end)
        r.up:SetPoint("RIGHT", r.down, "LEFT", -4, 0)
        f.rows[i] = r
        return r
    end

    function f:Refresh()
        local keys = AM:SortedKeys(true)
        local chars = AM:Characters()
        for _, r in ipairs(self.rows) do r:Hide() end
        for i, key in ipairs(keys) do
            local c = chars[key]
            local r = Row(i)
            r.key = key
            r.icon:SetTexture((c.spec and c.spec.icon) or ("Interface\\Icons\\ClassIcon_" .. (c.class or "WARRIOR")))
            r.icon:SetDesaturated(c.hidden and true or false)
            local tag = key == AM:PlayerKey() and "  |cff4ade80(logged in)|r" or (c.hidden and "  |cffff9933(hidden)|r" or "")
            r.name:SetText(AM.ClassName(c) .. "|cff8a8f99 - " .. (c.realm or "") .. "|r" .. tag)
            r.info:SetText(("Level %s  ·  item level %s  ·  rating %s  ·  seen %s"):format(
                tostring(c.level or "?"), c.ilvl and ("%.1f"):format(c.ilvl.equipped or 0) or "-",
                tostring(c.mplus and c.mplus.rating or 0), AM.Ago(c.lastSeen)))
            r.hide.text:SetText(c.hidden and "Show" or "Hide")
            r:Show()
        end
        empty:SetShown(#keys == 0)
        local h = math.max(30, #keys * 36)
        self:SetHeight(h)
        self.layoutHeight = h
        if onResize then onResize(h) end
    end
    GUI:On("ALTMANAGER_DATA_CHANGED", charListOwner, function() if f:IsVisible() then f:Refresh() end end)
    return f
end

local function BuildCharacters(content, width)
    local L = W:Layout(content, width)
    local S_ = L:Section("Characters")
    Note(S_, "Every character is recorded when you log in on it (Alt Manager enabled). Hidden characters keep their data but are not shown on the dashboard. Up / Down set the custom order (sorting switches to \"Custom order\").")
    S_:Button("Hidden characters", "Show all", function()
        for _, c in pairs(AM:Characters()) do c.hidden = nil end
        AM:DataChanged()
    end)
    S_:Button("Custom order", "Sort by custom order", function()
        local s = P().sort
        s.key, s.desc = "custom", false
        Refresh()
    end)
    L:CloseSection()
    local y0 = L.y
    local list = CharacterList(content, L.width, function(h)
        content:SetHeight(-y0 + h + W.PADDING * 2)
    end)
    L:Add(list)
    list:Refresh()
    return L
end

-------------------------------------------------------------------------------
GUI.Options:RegisterPage({
    key = "altmanager", label = "Alt Manager", order = 58, group = "Modules",
    module = "AltManager",
    desc = "Account-wide overview of all characters: keystones, Great Vault, raids, delves and currencies.  /guialt",
    keywords = "alt alts altmanager characters keystone keys vault raid lockout currency crest crests delve delves prey gold warband rating mythic",
    tabs = {
        { key = "general",    label = "General",           build = BuildGeneral },
        { key = "columns",    label = "Columns & Filters", build = BuildColumns },
        { key = "currencies", label = "Currencies",        build = BuildCurrencies },
        { key = "characters", label = "Characters",        build = BuildCharacters },
    },
})
