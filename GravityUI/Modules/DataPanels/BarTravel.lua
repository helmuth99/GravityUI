-------------------------------------------------------------------------------
-- GravityUI - Data Panels: Designed Bar - secure modules
--
--   hearth     hearthstone button (item or hearthstone toy, automatic, a
--              fixed one or a random toy); right click picks the stone
--   teleports  list of every known teleport (class / race spells, teleport
--              toys + items, Mythic+ dungeon teleports) in a popup
--   menu       game menu: Blizzard's micro buttons as secure "click" buttons
--
-- All buttons are our own secure buttons. They are created, filled and
-- moved only out of combat; in combat they keep working (the popup opens
-- and closes through a secure snippet).
-------------------------------------------------------------------------------
local _, GUI = ...
local DP = GUI:GetModule("DataPanels")
if not (DP and DP.Bar and DP.H) then return end

local BAR, H, T = DP.Bar, DP.H, GUI.Theme
local DB = BAR.DB
local floor, max, min, ceil, format = math.floor, math.max, math.min, math.ceil, string.format
local ICON_PATH = GUI.mediaPath .. "Bar\\"

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function CDText(rem)
    if rem >= 3600 then return H.Duration(rem) end
    return format("%d:%02d", floor(rem / 60), floor(rem % 60))
end

local function Remaining(s, d)
    s, d = H.Num(s), H.Num(d)
    if not (s and d) or d <= 1.5 or s <= 0 then return nil end
    local rem = s + d - GetTime()
    return rem > 0 and rem or nil
end

local function ItemCD(id)
    local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not fn then return nil end
    return Remaining(H.Try(fn, id))
end

local function SpellCD(id)
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = H.Try(C_Spell.GetSpellCooldown, id)
        if type(info) == "table" then return Remaining(info.startTime, info.duration) end
        return nil
    end
    if GetSpellCooldown then return Remaining(H.Try(GetSpellCooldown, id)) end
end

local function HasToy(id)
    return PlayerHasToy and H.Bool(H.Try(PlayerHasToy, id), false) or false
end

local function ItemCount(id)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    return fn and H.Num(H.Try(fn, id)) or 0
end

local function Known(spellID)
    if IsPlayerSpell and H.Bool(H.Try(IsPlayerSpell, spellID), false) then return true end
    if C_SpellBook and C_SpellBook.IsSpellKnown and H.Bool(H.Try(C_SpellBook.IsSpellKnown, spellID), false) then return true end
    return false
end

local function SpellInfo(id)
    local name = C_Spell and C_Spell.GetSpellName and H.Str(H.Try(C_Spell.GetSpellName, id))
    local icon = C_Spell and C_Spell.GetSpellTexture and H.Try(C_Spell.GetSpellTexture, id)
    if not name and GetSpellInfo then
        local n, _, ic = H.Try(GetSpellInfo, id)
        name, icon = H.Str(n), icon or ic
    end
    return name or ("Spell " .. id), icon or 134400
end

local pendingItems = false
local function ItemInfo(id)
    if C_ToyBox and C_ToyBox.GetToyInfo then
        local _, name, icon = H.Try(C_ToyBox.GetToyInfo, id)
        if H.Str(name) then return name, icon or 134400 end
    end
    local name = C_Item and C_Item.GetItemNameByID and H.Str(H.Try(C_Item.GetItemNameByID, id))
    local icon = C_Item and C_Item.GetItemIconByID and H.Try(C_Item.GetItemIconByID, id)
    if not name then
        pendingItems = true
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    end
    return name or ("Item " .. id), icon or 134400
end
BAR.ItemInfo = ItemInfo

-------------------------------------------------------------------------------
-- HEARTHSTONE
-------------------------------------------------------------------------------
local HEARTH_ITEM = 6948
-- hearthstone toys (an ID the client does not know simply never counts as owned)
local HEARTH_TOYS = {
    54452, 64488, 93672, 142542, 162973, 163045, 165669, 165670, 165802, 166746, 166747,
    168907, 172179, 180290, 182773, 183716, 184353, 188952, 190196, 190237, 193588,
    200630, 206195, 208704, 209035, 210455, 212337, 228940, 235016, 236687, 245970,
    246565, 250411,
}
BAR.HEARTH_ITEM = HEARTH_ITEM

-- owned hearthstones: { { id, kind = "item" | "toy" }, ... } (the item first)
function BAR:HearthList()
    local out = {}
    if ItemCount(HEARTH_ITEM) > 0 then out[#out + 1] = { id = HEARTH_ITEM, kind = "item" } end
    if C_ToyBox and PlayerHasToy then
        for _, id in ipairs(HEARTH_TOYS) do
            if HasToy(id) then out[#out + 1] = { id = id, kind = "toy" } end
        end
    end
    return out
end

local function Owned(e)
    if not e then return false end
    if e.kind == "toy" then return HasToy(e.id) end
    return ItemCount(e.id) > 0
end

function BAR:HearthChoice()
    local cfg = DB().hearth
    local list = self:HearthList()
    if #list == 0 then return nil end
    if cfg.random then
        if self.randomPick and Owned(self.randomPick) then return self.randomPick end
        local pool = {}
        for _, e in ipairs(list) do if e.kind == "toy" then pool[#pool + 1] = e end end
        if #pool == 0 then pool = list end
        self.randomPick = pool[math.random(#pool)]
        return self.randomPick
    end
    local want = tonumber(cfg.item) or 0
    if want ~= 0 then
        for _, e in ipairs(list) do if e.id == want then return e end end
    end
    return list[1]
end

function BAR:ApplyHearth()
    local obj = self.modules.hearth
    if not obj then return end
    if InCombatLockdown() then
        GUI:RunOOC(function() BAR:ApplyHearth() end, "dp-bar-hearth")
        return
    end
    local b = obj.btn
    local e = self:HearthChoice()
    b:SetAttribute("type1", nil)
    b:SetAttribute("item", nil)
    b:SetAttribute("toy", nil)
    if e then
        if e.kind == "toy" then
            b:SetAttribute("type1", "toy")
            b:SetAttribute("toy", e.id)
        else
            b:SetAttribute("type1", "item")
            b:SetAttribute("item", "item:" .. e.id)
        end
    end
    obj.current = e
end

local function BindLocation()
    return GetBindLocation and H.Str(H.Try(GetBindLocation)) or nil
end

DP:RegisterText("hearth", {
    label = "Hearthstone", short = "Hearth", category = "Travel", barOnly = true,
    desc = "Your hearthstone: bind location and cooldown. Left click uses it, right click picks the hearthstone (toys too).",
    events = { "HEARTHSTONE_BOUND", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_COOLDOWN" },
    interval = 1,
    value = function()
        local loc = BindLocation() or "Hearthstone"
        local rem = ItemCD(HEARTH_ITEM)
        if rem then return loc .. "  " .. CDText(rem), 0.6, 0.6, 0.6 end
        return loc
    end,
    tooltip = function(tt)
        H.Tooltip2(tt, "Bind location", BindLocation() or "-")
        local e = BAR:HearthChoice()
        if e then
            local name = ItemInfo(e.id)
            H.Tooltip2(tt, "Uses", name)
        else
            tt:AddLine("No hearthstone in your bags or toy box.", 1, 0.3, 0.3)
        end
        if DB().hearth.random then H.Tooltip2(tt, "Mode", "Random toy") end
        local rem = ItemCD(HEARTH_ITEM)
        if rem then H.Tooltip2(tt, "Cooldown", CDText(rem), 1, 0.5, 0.3) else H.Tooltip2(tt, "Cooldown", "Ready", 0.3, 1, 0.5) end
    end,
    clicks = {
        { button = "LeftButton", label = "Use" },
        { button = "RightButton", label = "Choose the hearthstone" },
    },
})

function BAR:HearthMenu(owner)
    local cfg = DB().hearth
    local list = self:HearthList()
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        -- no menu API: step through the owned stones
        if #list == 0 then return end
        local idx = 0
        for i, e in ipairs(list) do if e.id == cfg.item then idx = i end end
        cfg.random = false
        cfg.item = list[idx % #list + 1].id
        self:ApplyHearth()
        return
    end
    GameTooltip:Hide()
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Hearthstone")
        root:CreateRadio("Automatic", function() return not cfg.random and (tonumber(cfg.item) or 0) == 0 end, function()
            cfg.random, cfg.item = false, 0
            BAR:ApplyHearth()
        end)
        root:CreateRadio("Random toy", function() return cfg.random and true or false end, function()
            cfg.random = true
            BAR.randomPick = nil
            BAR:ApplyHearth()
        end)
        if #list > 0 then root:CreateDivider() end
        for _, e in ipairs(list) do
            local name, icon = ItemInfo(e.id)
            root:CreateRadio(H.Icon(icon, 14) .. " " .. name, function() return not cfg.random and cfg.item == e.id end, function()
                cfg.random, cfg.item = false, e.id
                BAR:ApplyHearth()
            end)
        end
    end)
end

function BAR:NewHearthModule()
    local obj = { key = "hearth" }
    local btn = CreateFrame("Button", nil, self.frame, "SecureActionButtonTemplate")
    btn:RegisterForClicks("AnyUp", "AnyDown")
    BAR.WrapLock(btn)
    self:Decorate(obj, btn)
    btn:SetScript("OnEnter", function(b)
        BAR.SetHot(obj, true)
        BAR.Hover(true)
        if not GUI:IsUnlocked() then DP:ShowTooltip(b, "hearth") end
    end)
    btn:SetScript("OnLeave", function(b)
        BAR.SetHot(obj, false)
        DP:HideTooltip(b, "hearth")
        BAR.Hover(false)
    end)
    btn:SetScript("PostClick", function(b, button, down)
        if down then return end
        if DB().combatLock and InCombatLockdown() then return end
        if button == "RightButton" then
            BAR:HearthMenu(b)
        elseif button == "LeftButton" and DB().hearth.random then
            BAR.randomPick = nil
            BAR:ApplyHearth()
        end
    end)
    C_Timer.After(0, function() BAR:ApplyHearth() end)
    return obj
end

-------------------------------------------------------------------------------
-- TELEPORTS
-------------------------------------------------------------------------------
-- class and race teleports
local CLASS_SPELLS = {
    -- Mage: teleports
    3561, 3562, 3565, 32271, 49359, 33690, 53140, 88342, 132621, 176248, 224869, 281403,
    344587, 395277, 446540, 120145, 193759, 3567, 3563, 3566, 32272, 49358, 35715, 88344,
    132627, 176242, 281404,
    193753, 18960,      -- Druid: Dreamwalk, Moonglade
    50977,              -- Death Knight: Death Gate
    126892,             -- Monk: Zen Pilgrimage
    556,                -- Shaman: Astral Recall
    312372, 265225,     -- Vulpera: Return to Camp, Dark Iron: Mole Machine
}
-- teleport toys and items
local TP_ITEMS = {
    140192, 110560, 48933, 87215, 112059, 151652, 168807, 168808, 172924, 198156, 221966,
    18986, 18984, 30542, 30544, 64457,
}

local ROW_H, COL_W, PAD = 20, 230, 8

-- { { header = "..." } | { kind = "spell" | "toy" | "item", id, name, icon }, ... }
function BAR:TeleportList()
    local out = {}
    local class = {}
    for _, sid in ipairs(CLASS_SPELLS) do
        if Known(sid) then
            local name, icon = SpellInfo(sid)
            class[#class + 1] = { kind = "spell", id = sid, name = name, icon = icon }
        end
    end
    local items = {}
    for _, id in ipairs(TP_ITEMS) do
        local kind = HasToy(id) and "toy" or (ItemCount(id) > 0 and "item") or nil
        if kind then
            local name, icon = ItemInfo(id)
            items[#items + 1] = { kind = kind, id = id, name = name, icon = icon }
        end
    end
    local dungeons = {}
    local MP = GUI:GetModule("MythicPlus")
    local D = MP and MP.Dungeons
    if D and D.AllTeleports then
        for _, t in ipairs(D.AllTeleports()) do
            if D.Known(t.spell) then
                dungeons[#dungeons + 1] = { kind = "spell", id = t.spell, name = D.Name(t.map), icon = D.Icon(t.spell, t.map) }
            end
        end
    end
    local function ByName(a, b) return a.name < b.name end
    table.sort(items, ByName)
    table.sort(dungeons, ByName)
    local function Section(title, list)
        if #list == 0 then return end
        out[#out + 1] = { header = title }
        for _, e in ipairs(list) do out[#out + 1] = e end
    end
    Section("Class & race", class)
    Section("Toys & items", items)
    Section("Dungeons", dungeons)
    return out
end

local popup
local entries, headers = {}, {}

local function EntryCD(e)
    if e.kind == "spell" then return SpellCD(e.id) end
    return ItemCD(e.id)
end

local function UpdateCooldowns()
    for _, b in ipairs(entries) do
        if b:IsShown() and b.data then
            local rem = EntryCD(b.data)
            b.cd:SetText(rem and CDText(rem) or "")
            local a = rem and 0.5 or 1
            b.icon:SetAlpha(a)
            b.text:SetAlpha(a)
        end
    end
end

local function EntryTooltip(b)
    local e = b.data
    if not e then return end
    GameTooltip:SetOwner(b, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    local x = b:GetCenter()
    if x and x > UIParent:GetWidth() / 2 then
        GameTooltip:SetPoint("TOPRIGHT", b, "TOPLEFT", -4, 0)
    else
        GameTooltip:SetPoint("TOPLEFT", b, "TOPRIGHT", 4, 0)
    end
    if e.kind == "spell" and GameTooltip.SetSpellByID then
        GameTooltip:SetSpellByID(e.id)
    elseif e.kind == "toy" and GameTooltip.SetToyByItemID then
        GameTooltip:SetToyByItemID(e.id)
    elseif GameTooltip.SetItemByID then
        GameTooltip:SetItemByID(e.id)
    end
    GameTooltip:Show()
end

local function NewEntry()
    local b = CreateFrame("Button", nil, popup, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetSize(COL_W, ROW_H)
    b.hl = b:CreateTexture(nil, "BACKGROUND")
    b.hl:SetTexture(GUI.Media.tex.white)
    b.hl:SetAllPoints()
    b.hl:Hide()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(ROW_H - 4, ROW_H - 4)
    b.icon:SetPoint("LEFT", 4, 0)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.cd = b:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(b.cd, 11)
    b.cd:SetPoint("RIGHT", -6, 0)
    b.cd:SetTextColor(1, 0.5, 0.3)
    b.text = b:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(b.text, 12)
    b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
    b.text:SetPoint("RIGHT", b.cd, "LEFT", -4, 0)
    b.text:SetJustifyH("LEFT")
    b.text:SetWordWrap(false)
    b:SetScript("OnEnter", function(self)
        local r, g, bl = T:Accent()
        self.hl:SetVertexColor(r, g, bl, 0.18)
        self.hl:Show()
        EntryTooltip(self)
    end)
    b:SetScript("OnLeave", function(self)
        self.hl:Hide()
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    -- the popup closes after the click (on the button-up, after the action)
    -- ("Lock in combat": the click is dropped)
    popup:WrapScript(b, "OnClick", [=[
        if self:GetAttribute("gui-lock") and PlayerInCombat() then return false end
        if not down then return nil, "close" end
    ]=],
        [=[ if message == "close" then self:GetParent():Hide() end ]=])
    entries[#entries + 1] = b
    return b
end

local function Header(i)
    local fs = headers[i]
    if not fs then
        fs = popup:CreateFontString(nil, "OVERLAY")
        T:ApplyFont(fs, 11)
        headers[i] = fs
    end
    return fs
end

-- builds the popup rows (out of combat)
function BAR:BuildTeleports()
    if not popup then return end
    if InCombatLockdown() then
        self.tpDirty = true
        return
    end
    self.tpDirty = false
    pendingItems = false
    local list = self:TeleportList()
    self.tpCount = 0
    for _, b in ipairs(entries) do b:Hide(); b.data = nil end
    for _, fs in ipairs(headers) do fs:Hide() end
    local rows = #list
    if rows == 0 then
        list = { { header = "No teleports known" } }
        rows = 1
    end
    local maxRows = max(6, floor(UIParent:GetHeight() * 0.6 / ROW_H))
    local cols = ceil(rows / maxRows)
    local perCol = ceil(rows / cols)
    local ar, ag, ab = T:Accent()
    local nE, nH = 0, 0
    for i, e in ipairs(list) do
        local c, r = floor((i - 1) / perCol), (i - 1) % perCol
        local x, y = PAD + c * (COL_W + PAD), -(PAD + r * ROW_H)
        if e.header then
            nH = nH + 1
            local fs = Header(nH)
            fs:ClearAllPoints()
            fs:SetPoint("BOTTOMLEFT", popup, "TOPLEFT", x + 4, y - ROW_H + 3)
            fs:SetText(e.header)
            fs:SetTextColor(ar, ag, ab)
            fs:Show()
        else
            nE = nE + 1
            local b = entries[nE] or NewEntry()
            b.data = e
            b:SetAttribute("type", nil)
            b:SetAttribute("spell", nil)
            b:SetAttribute("toy", nil)
            b:SetAttribute("item", nil)
            if e.kind == "spell" then
                b:SetAttribute("type", "spell")
                b:SetAttribute("spell", e.id)
            elseif e.kind == "toy" then
                b:SetAttribute("type", "toy")
                b:SetAttribute("toy", e.id)
            else
                b:SetAttribute("type", "item")
                b:SetAttribute("item", "item:" .. e.id)
            end
            b.icon:SetTexture(e.icon)
            b.text:SetText(e.name)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", popup, "TOPLEFT", x, y)
            b:Show()
        end
    end
    self.tpCount = nE
    self:ApplyLock()
    popup:SetSize(PAD + cols * (COL_W + PAD), PAD * 2 + perCol * ROW_H)
    UpdateCooldowns()
end

local function EnsurePopup()
    if popup then return popup end
    popup = CreateFrame("Frame", "GravityUI_DesignedBarTeleports", UIParent, "SecureHandlerBaseTemplate")
    popup:SetFrameStrata("DIALOG")
    popup:SetClampedToScreen(true)
    popup:EnableMouse(true)
    popup:SetSize(COL_W + PAD * 2, ROW_H + PAD * 2)
    popup:Hide()
    GUI:Style(popup, "window")
    local elapsed, away = 0, 0
    popup:SetScript("OnShow", function(self)
        elapsed, away = 0, 0
        if (BAR.tpDirty or pendingItems) and not InCombatLockdown() then BAR:BuildTeleports() end
        UpdateCooldowns()
    end)
    popup:SetScript("OnUpdate", function(self, dt)
        elapsed = elapsed + dt
        if elapsed < 0.25 then return end
        UpdateCooldowns()
        -- out of combat: closes 1.5 s after the mouse left popup and button
        local obj = BAR.modules.teleports
        if self:IsMouseOver() or (obj and obj.btn:IsMouseOver()) then
            away = 0
        else
            away = away + elapsed
            if away > 1.5 and not InCombatLockdown() then self:Hide() end
        end
        elapsed = 0
    end)
    return popup
end

DP:RegisterText("teleports", {
    label = "Teleports", short = "Teleports", category = "Travel", barOnly = true,
    desc = "Every teleport you know in one list: class and race spells, teleport toys and items, Mythic+ dungeon teleports.",
    events = { "PLAYER_ENTERING_WORLD" },
    value = function() return "Teleports" end,
    tooltip = function(tt)
        H.Tooltip2(tt, "Known teleports", tostring(BAR.tpCount or 0))
    end,
    clicks = { { button = "LeftButton", label = "Open the list" } },
})

function BAR:NewTeleportModule()
    local obj = { key = "teleports" }
    EnsurePopup()
    local btn = CreateFrame("Button", nil, self.frame, "SecureHandlerClickTemplate")
    btn:RegisterForClicks("AnyUp")
    self:Decorate(obj, btn)
    btn:SetFrameRef("popup", popup)
    btn:SetAttribute("_onclick", [=[
        local p = self:GetFrameRef("popup")
        if p:IsShown() then p:Hide()
        elseif not (self:GetAttribute("gui-lock") and PlayerInCombat()) then p:Show() end
    ]=])
    btn:SetScript("OnEnter", function(b)
        BAR.SetHot(obj, true)
        BAR.Hover(true)
        if not GUI:IsUnlocked() and not popup:IsShown() then DP:ShowTooltip(b, "teleports") end
    end)
    btn:SetScript("OnLeave", function(b)
        BAR.SetHot(obj, false)
        DP:HideTooltip(b, "teleports")
        BAR.Hover(false)
    end)
    btn:HookScript("OnClick", function() GameTooltip:Hide() end)
    -- popup above or below the button, depending on the bar's screen half
    function obj:Place()
        popup:ClearAllPoints()
        local _, y = BAR.frame:GetCenter()
        if y and y > UIParent:GetHeight() / 2 then
            popup:SetPoint("TOP", self.btn, "BOTTOM", 0, -4)
        else
            popup:SetPoint("BOTTOM", self.btn, "TOP", 0, 4)
        end
    end
    self:BuildTeleports()
    return obj
end

-------------------------------------------------------------------------------
-- GAME MENU (micro buttons)
-------------------------------------------------------------------------------
local MICRO_FALLBACK = {
    "CharacterMicroButton", "ProfessionMicroButton", "PlayerSpellsMicroButton", "SpellbookMicroButton",
    "TalentMicroButton", "AchievementMicroButton", "QuestLogMicroButton", "HousingMicroButton",
    "GuildMicroButton", "SocialsMicroButton", "WorldMapMicroButton", "LFDMicroButton", "LFGMicroButton",
    "PVPMicroButton", "CollectionsMicroButton", "EJMicroButton", "StoreMicroButton", "MainMenuMicroButton",
    "HelpMicroButton",
}
local MICRO_INFO = {
    CharacterMicroButton    = { "m_character", "Character" },
    ProfessionMicroButton   = { "m_professions", "Professions" },
    PlayerSpellsMicroButton = { "m_spells", "Talents & Spellbook" },
    SpellbookMicroButton    = { "m_spells", "Spellbook" },
    TalentMicroButton       = { "spec", "Talents" },
    AchievementMicroButton  = { "m_achievement", "Achievements" },
    QuestLogMicroButton     = { "m_quest", "Quest Log" },
    HousingMicroButton      = { "m_housing", "Housing" },
    GuildMicroButton        = { "m_guild", "Guild & Communities" },
    SocialsMicroButton      = { "friends", "Social" },
    WorldMapMicroButton     = { "location", "World Map" },
    LFDMicroButton          = { "m_lfg", "Group Finder" },
    LFGMicroButton          = { "m_lfg", "Group Finder" },
    PVPMicroButton          = { "combat", "Player vs. Player" },
    CollectionsMicroButton  = { "m_collections", "Collections" },
    EJMicroButton           = { "m_journal", "Adventure Guide" },
    StoreMicroButton        = { "m_store", "Shop" },
    MainMenuMicroButton     = { "m_menu", "Game Menu" },
    HelpMicroButton         = { "m_help", "Help" },
}

function BAR.MicroButtons()
    local src = (type(MICRO_BUTTONS) == "table" and #MICRO_BUTTONS > 0) and MICRO_BUTTONS or MICRO_FALLBACK
    local out, seen = {}, {}
    for _, name in ipairs(src) do
        if type(name) == "string" and not seen[name] and type(_G[name]) == "table" then
            seen[name] = true
            out[#out + 1] = name
        end
    end
    return out
end

function BAR.MicroLabel(name)
    local info = MICRO_INFO[name]
    if info then return info[2] end
    local mb = _G[name]
    local tip = mb and H.Str(rawget(mb, "tooltipText"))
    return tip or name:gsub("MicroButton$", "")
end

local function MenuGap(db) return max(4, floor((db.spacing or 14) / 2)) end

function BAR:NewMenuModule()
    local obj = { key = "menu", subs = {} }
    local holder = CreateFrame("Frame", nil, self.frame)
    holder:SetFrameLevel(self.frame:GetFrameLevel() + 2)
    obj.btn = holder
    obj.div = self.frame:CreateTexture(nil, "ARTWORK")
    obj.div:SetTexture(GUI.Media.tex.white)
    obj.div:Hide()
    for _, name in ipairs(BAR.MicroButtons()) do
        local b = CreateFrame("Button", nil, holder, "SecureActionButtonTemplate")
        b:RegisterForClicks("AnyUp", "AnyDown")
        b:SetAttribute("type", "click")
        b:SetAttribute("clickbutton", _G[name])
        BAR.WrapLock(b)
        local sub = { key = name, name = name, btn = b }
        sub.icon = b:CreateTexture(nil, "ARTWORK")
        local info = MICRO_INFO[name]
        sub.icon:SetTexture(ICON_PATH .. (info and info[1] or "m_generic"))
        sub.icon:SetPoint("CENTER")
        sub.ul = b:CreateTexture(nil, "OVERLAY")
        sub.ul:SetTexture(GUI.Media.tex.white)
        sub.ul:Hide()
        b:SetScript("OnEnter", function(self)
            BAR.SetHot(sub, true)
            BAR.Hover(true)
            if GUI:IsUnlocked() then return end
            local tt = DP:TooltipOwner(self)
            tt:ClearLines()
            tt:AddLine(BAR.MicroLabel(name), T:Accent())
            local mb = _G[name]
            if mb and mb.IsEnabled and not H.Bool(mb:IsEnabled(), true) then
                tt:AddLine("Not available right now", 1, 0.3, 0.3)
            end
            tt:Show()
        end)
        b:SetScript("OnLeave", function(self)
            BAR.SetHot(sub, false)
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
            BAR.Hover(false)
        end)
        b:HookScript("OnClick", function() GameTooltip:Hide() end)
        obj.subs[#obj.subs + 1] = sub
    end

    function obj:Visible(db)
        local n = 0
        for _, s in ipairs(self.subs) do if not db.menuHidden[s.name] then n = n + 1 end end
        return n
    end

    function obj:Measure(db)
        local n = self:Visible(db)
        if n == 0 then return db.iconSize or 16 end
        local icon, gap = db.iconSize or 16, MenuGap(db)
        return (db.spacing or 14) + n * (icon + gap) - gap
    end

    function obj:Place(db, h)
        local icon, gap = db.iconSize or 16, MenuGap(db)
        local half = floor((db.spacing or 14) / 2)
        local sw = icon + gap
        local x = half - floor(gap / 2)
        local px = GUI:Pixel(self.btn)
        for _, s in ipairs(self.subs) do
            if db.menuHidden[s.name] then
                s.btn:Hide()
            else
                s.btn:ClearAllPoints()
                s.btn:SetPoint("TOPLEFT", self.btn, "TOPLEFT", x, 0)
                s.btn:SetSize(sw, h)
                s.icon:SetSize(icon, icon)
                s.ul:ClearAllPoints()
                s.ul:SetPoint("BOTTOM", s.btn, "BOTTOM", 0, 2 * px)
                s.ul:SetSize(icon + 4, max(px * 2, floor(h / 14 / px + 0.5) * px))
                s.btn:Show()
                x = x + sw
            end
        end
    end

    function obj:Restyle()
        local ar, ag, ab = T:Accent()
        for _, s in ipairs(self.subs) do
            s.ul:SetVertexColor(ar, ag, ab, 1)
            BAR.SetHot(s, s.hot)
        end
    end

    obj:Restyle()
    return obj
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local TEV = {}
local rebuildQueued = false

local function QueueRebuild()
    if rebuildQueued then return end
    rebuildQueued = true
    C_Timer.After(0.5, function()
        rebuildQueued = false
        if not BAR:IsActive() then return end
        GUI:RunOOC(function()
            if BAR.modules.teleports then BAR:BuildTeleports() end
            BAR:ApplyHearth()
        end, "dp-bar-travel")
    end)
end

-------------------------------------------------------------------------------
-- Lock in combat: every secure button of the bar drops clicks in combat
-- (checked in the secure snippets; the attribute is set out of combat)
-------------------------------------------------------------------------------
local lockHeader
local LOCK_PRE = [=[ if self:GetAttribute("gui-lock") and PlayerInCombat() then return false end ]=]

local function WrapLock(b)
    if not lockHeader then lockHeader = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate") end
    lockHeader:WrapScript(b, "OnClick", LOCK_PRE)
end
BAR.WrapLock = WrapLock

function BAR:ApplyLock()
    if InCombatLockdown() then
        GUI:RunOOC(function() BAR:ApplyLock() end, "dp-bar-lock")
        return
    end
    local on = DB().combatLock and true or false
    local function Set(b) if b then b:SetAttribute("gui-lock", on) end end
    local m = self.modules
    if m.hearth then Set(m.hearth.btn) end
    if m.teleports then Set(m.teleports.btn) end
    if m.menu then for _, s in ipairs(m.menu.subs) do Set(s.btn) end end
    for _, b in ipairs(entries) do Set(b) end
end

function BAR:EnableTravel()
    -- locked: the open teleport list closes when combat starts (still allowed
    -- in this event)
    GUI:RegisterEvent("PLAYER_REGEN_DISABLED", TEV, function()
        if DB().combatLock and popup and popup:IsShown() then pcall(popup.Hide, popup) end
    end)
    for _, ev in ipairs({ "SPELLS_CHANGED", "TOYS_UPDATED", "NEW_TOY_ADDED", "BAG_UPDATE_DELAYED" }) do
        GUI:RegisterEvent(ev, TEV, QueueRebuild)
    end
    GUI:RegisterEvent("GET_ITEM_INFO_RECEIVED", TEV, function()
        if pendingItems then QueueRebuild() end
    end)
end

function BAR:HideTravel()
    if popup and popup:IsShown() then
        if InCombatLockdown() then
            GUI:RunOOC(function() if not BAR:IsActive() then popup:Hide() end end, "dp-bar-tp-hide")
        else
            popup:Hide()
        end
    end
end

function BAR:RefreshTravel()
    if self.modules.hearth then self:ApplyHearth() end
    if self.modules.teleports then
        if InCombatLockdown() then self.tpDirty = true else self:BuildTeleports() end
    end
    if popup and not (self.modules.teleports and self.modules.teleports.shown) and popup:IsShown() and not InCombatLockdown() then
        popup:Hide()
    end
end
