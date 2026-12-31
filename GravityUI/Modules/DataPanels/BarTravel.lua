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

-- false only when the game says so (faction / class / profession toys)
local function ToyUsable(id)
    if not (C_ToyBox and C_ToyBox.IsToyUsable) then return true end
    return H.Bool(H.Try(C_ToyBox.IsToyUsable, id), true) ~= false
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

-- items whose name the client has not loaded yet (GET_ITEM_INFO_RECEIVED
-- rebuilds the teleport list once per such item)
local pendingIDs = {}
local function ItemInfo(id)
    if C_ToyBox and C_ToyBox.GetToyInfo then
        local _, name, icon = H.Try(C_ToyBox.GetToyInfo, id)
        if H.Str(name) then return name, icon or 134400 end
    end
    local name = C_Item and C_Item.GetItemNameByID and H.Str(H.Try(C_Item.GetItemNameByID, id))
    local icon = C_Item and C_Item.GetItemIconByID and H.Try(C_Item.GetItemIconByID, id)
    if not name then
        pendingIDs[id] = true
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
    if InCombatLockdown() then
        GUI:RunOOC(function() BAR:ApplyHearth() end, "dp-bar-hearth")
        return
    end
    local e = self:HearthChoice()
    for obj in self:Modules("hearth") do
        local b = obj.btn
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

function BAR:NewHearthModule(inst)
    local obj = { key = "hearth" }
    local btn = CreateFrame("Button", nil, inst.frame, "SecureActionButtonTemplate")
    btn:RegisterForClicks("AnyUp", "AnyDown")
    BAR.WrapLock(btn)
    inst:Decorate(obj, btn)
    btn:SetScript("OnEnter", function(b)
        BAR.SetHot(obj, true)
        inst:Hover(true)
        if not GUI:IsUnlocked() then DP:ShowTooltip(b, "hearth") end
    end)
    btn:SetScript("OnLeave", function(b)
        BAR.SetHot(obj, false)
        DP:HideTooltip(b, "hearth")
        inst:Hover(false)
    end)
    btn:SetScript("PostClick", function(b, button, down)
        if down then return end
        local db = inst:DB()
        if db and db.combatLock and InCombatLockdown() then return end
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
-- A narrow column of categories (current season, dungeons per expansion,
-- raids, class & race, toys & items); hovering a category unfolds its list
-- beside the column. Categories, lists and entries are secure frames built
-- out of combat; unfolding (_onenter) and closing work in combat as well.
-------------------------------------------------------------------------------
local EXPANSIONS = { "Classic", "The Burning Crusade", "Wrath of the Lich King", "Cataclysm", "Mists of Pandaria",
    "Warlords of Draenor", "Legion", "Battle for Azeroth", "Shadowlands", "Dragonflight", "The War Within", "Midnight" }
local function ExpName(i)
    return H.Str(_G["EXPANSION_NAME" .. ((i or 0) - 1)]) or EXPANSIONS[i] or "Other"
end

-- challenge map -> expansion the dungeon comes from
local DUNGEON_EXP = {}
for exp, maps in pairs({
    [3]  = { 556 },
    [4]  = { 438, 456, 507, 541, 592 },
    [5]  = { 2, 56, 57, 58, 59, 60, 76, 77, 78 },
    [6]  = { 161, 163, 164, 165, 166, 167, 168, 169 },
    [7]  = { 197, 198, 199, 200, 206, 207, 208, 209, 210, 227, 234, 239 },
    [8]  = { 244, 245, 246, 247, 248, 249, 250, 251, 252, 353, 369, 370 },
    [9]  = { 375, 376, 377, 378, 379, 380, 381, 382, 391, 392 },
    [10] = { 399, 400, 401, 402, 403, 404, 405, 406, 463, 464 },
    [11] = { 499, 500, 501, 502, 503, 504, 505, 506, 525, 542 },
    [12] = { 557, 558, 559, 560, 584, 585, 586, 587, 588, 593 },
}) do
    for _, m in ipairs(maps) do DUNGEON_EXP[m] = exp end
end

-- raid teleports (achievement rewards); ji = Encounter Journal instance
-- (localized raid name), name = fallback
local RAIDS = {
    { spell = 373190,  ji = 1190, name = "Castle Nathria" },
    { spell = 373191,  ji = 1193, name = "Sanctum of Domination" },
    { spell = 373192,  ji = 1195, name = "Sepulcher of the First Ones" },
    { spell = 432254,  ji = 1200, name = "Vault of the Incarnates" },
    { spell = 432257,  ji = 1208, name = "Aberrus, the Shadowed Crucible" },
    { spell = 432258,  ji = 1207, name = "Amirdrassil, the Dream's Hope" },
    { spell = 1226482, ji = 1296, name = "Liberation of Undermine" },
    { spell = 1239155, ji = 1302, name = "Manaforge Omega" },
}

local function RaidName(r)
    if r.ji and EJ_GetInstanceInfo then
        local ok, name = pcall(EJ_GetInstanceInfo, r.ji)
        name = ok and H.Str(name) or nil
        if name and name ~= "" then return name end
    end
    return r.name
end

-- class and race teleports (mage teleports in expansion order)
local CLASS_SPELLS = {
    3561, 3567, 3562, 3563, 3565, 3566, 49359, 49358,   -- Stormwind, Orgrimmar, Ironforge, Undercity, Darnassus, Thunder Bluff, Theramore, Stonard
    32271, 32272, 33690, 35715,                         -- Exodar, Silvermoon, Shattrath
    53140, 120145,                                      -- Dalaran (Northrend), Ancient Dalaran
    88342, 88344,                                       -- Tol Barad
    132621, 132627,                                     -- Vale of Eternal Blossoms
    176248, 176242,                                     -- Stormshield, Warspear
    224869, 193759,                                     -- Dalaran (Broken Isles), Hall of the Guardian
    281403, 281404,                                     -- Boralus, Dazar'alor
    344587,                                             -- Oribos
    395277,                                             -- Valdrakken
    446540,                                             -- Dornogal
    1259190,                                            -- Silvermoon City (Midnight)
    193753, 18960,                                      -- Druid: Dreamwalk, Moonglade
    50977,                                              -- Death Knight: Death Gate
    126892,                                             -- Monk: Zen Pilgrimage
    556,                                                -- Shaman: Astral Recall
    312372, 265225,                                     -- Vulpera: Return to Camp, Dark Iron: Mole Machine
}

-- teleport toys and items (only owned ones are listed)
local TP_ITEMS = {
    140192, 110560,                                                     -- Dalaran / Garrison Hearthstone
    18984, 18986, 30542, 30544, 48933, 87215, 112059, 151652,           -- engineering
    167075, 168807, 168808, 172924, 198156, 221966,
    40585, 40586, 44934, 44935, 45688, 45689, 45690, 45691,             -- Kirin Tor rings
    48954, 48955, 48956, 48957, 51557, 51558, 51559, 51560, 139599,
    144391, 144392, 166559, 166560,                                     -- other rings
    46874, 63378, 63379, 63206, 63207, 63352, 63353, 65274, 65360,      -- tabards, guild cloaks
    22589, 22630, 22631, 22632, 32757, 37863, 50287, 52251, 64457,      -- items
    95567, 95568, 103678, 118662, 118663, 128353, 129276, 136849,
    140324, 141605, 142469, 151016, 180817, 193000,
}

local ROW_H, CAT_W, COL_W, PAD, TITLE_H, GROUP_H = 22, 190, 230, 8, 22, 18

local function SpellEntry(sid, name)
    local n, icon = SpellInfo(sid)
    return { kind = "spell", id = sid, name = name or n, icon = icon }
end

local function ByName(a, b) return a.name < b.name end

-- { { group, label, icon, list = { entry, ... } }, ... }
function BAR:TeleportCategories()
    local cfg = DB().teleports
    local out = {}
    local function Add(group, label, list, sort)
        if #list == 0 then return end
        if sort then table.sort(list, ByName) end
        out[#out + 1] = { group = group, label = label, list = list, icon = list[1].icon }
    end
    local MP = GUI:GetModule("MythicPlus")
    local D = MP and MP.Dungeons
    -- Mythic+: current season, then older dungeons per expansion (newest first)
    local inSeason = {}
    if D and cfg.season then
        local list = {}
        for _, map in ipairs(D.Pool()) do
            local sid = D.Spell(map)
            if sid and D.Known(sid) then
                inSeason[sid] = true
                list[#list + 1] = { kind = "spell", id = sid, name = D.Name(map), icon = D.Icon(sid, map) }
            end
        end
        Add("Mythic+", "Current season", list, true)
    end
    if D and D.AllTeleports and cfg.dungeons then
        local byExp = {}
        for _, t in ipairs(D.AllTeleports()) do
            if not inSeason[t.spell] and D.Known(t.spell) then
                local e = DUNGEON_EXP[t.map] or 0
                byExp[e] = byExp[e] or {}
                table.insert(byExp[e], { kind = "spell", id = t.spell, name = D.Name(t.map), icon = D.Icon(t.spell, t.map) })
            end
        end
        for e = #EXPANSIONS, 1, -1 do
            if byExp[e] then Add("Dungeons", ExpName(e), byExp[e], true) end
        end
        if byExp[0] then Add("Dungeons", "Other", byExp[0], true) end
    end
    -- more
    if cfg.hearths then
        local list = {}
        for _, e in ipairs(self:HearthList()) do
            local name, icon = ItemInfo(e.id)
            list[#list + 1] = { kind = e.kind, id = e.id, name = name, icon = icon }
        end
        Add("More", "Hearthstones", list, true)
    end
    if cfg.raids then
        local list = {}
        for _, r in ipairs(RAIDS) do
            if Known(r.spell) then list[#list + 1] = SpellEntry(r.spell, RaidName(r)) end
        end
        Add("More", "Raids", list)
    end
    if cfg.class then
        local list = {}
        for _, sid in ipairs(CLASS_SPELLS) do
            if Known(sid) then list[#list + 1] = SpellEntry(sid) end
        end
        Add("More", "Class & race", list)
    end
    if cfg.toys then
        local list, seen = {}, {}
        for _, id in ipairs(TP_ITEMS) do
            local kind = HasToy(id) and "toy" or (ItemCount(id) > 0 and "item") or nil
            -- toys this character cannot use (other faction, profession ...)
            if kind == "toy" and cfg.usableOnly ~= false and not ToyUsable(id) then kind = nil end
            if kind and not seen[id] then
                seen[id] = true
                local name, icon = ItemInfo(id)
                list[#list + 1] = { kind = kind, id = id, name = name, icon = icon }
            end
        end
        Add("More", "Toys & items", list, true)
    end
    return out
end

local popup
local cats, panels, groups, allEntries = {}, {}, {}, {}

local function EntryCD(e)
    if e.kind == "spell" then return SpellCD(e.id) end
    return ItemCD(e.id)
end

local function UpdateCooldowns()
    for _, p in ipairs(panels) do
        if p:IsShown() then
            for _, b in ipairs(p.entries) do
                if b:IsShown() and b.data then
                    local rem = EntryCD(b.data)
                    b.cd:SetText(rem and CDText(rem) or "")
                    local a = rem and 0.5 or 1
                    b.icon:SetAlpha(a)
                    b.text:SetAlpha(a)
                end
            end
        end
    end
end

local function EntryTooltip(b)
    local e = b.data
    if not e then return end
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, b) then return end   -- 12.2: protected tooltip / owner in combat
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

local function Highlight(f)
    f.hl = f:CreateTexture(nil, "BACKGROUND")
    f.hl:SetTexture(GUI.Media.tex.white)
    f.hl:SetAllPoints()
    f.hl:Hide()
end

local function NewEntry(panel)
    local b = CreateFrame("Button", nil, panel, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetSize(COL_W, ROW_H)
    Highlight(b)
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
    -- the popup closes after the click (on the button-up, after the action);
    -- "Lock in combat": the click is dropped
    -- (plain secure buttons have no SetFrameRef method: the global helper sets the ref)
    SecureHandlerSetFrameRef(b, "popup", popup)
    popup:WrapScript(b, "OnClick", [=[
        if self:GetAttribute("gui-lock") and PlayerInCombat() then return false end
        if not down then return nil, "close" end
    ]=], [=[ if message == "close" then self:GetFrameRef("popup"):Hide() end ]=])
    panel.entries[#panel.entries + 1] = b
    allEntries[#allEntries + 1] = b
    return b
end

local function Panel(i)
    local p = panels[i]
    if p then return p end
    p = CreateFrame("Frame", nil, popup, "SecureHandlerBaseTemplate")
    p:SetFrameStrata("DIALOG")
    p:SetFrameLevel(popup:GetFrameLevel() + 10)
    p:SetClampedToScreen(true)
    p:EnableMouse(true)
    p:Hide()
    GUI:Style(p, "window")
    p.title = p:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(p.title, 12)
    p.title:SetPoint("TOPLEFT", PAD + 4, -PAD - 3)
    p.entries = {}
    p:SetScript("OnShow", function() UpdateCooldowns(); if BAR.RefreshCats then BAR.RefreshCats() end end)
    p:SetScript("OnHide", function() if BAR.RefreshCats then BAR.RefreshCats() end end)
    panels[i] = p
    return p
end

-- hovering a category: every list closes, its own list opens (secure)
local ENTER = [=[
    for i = 1, self:GetAttribute("npanels") or 0 do
        local f = self:GetFrameRef("panel" .. i)
        if f then f:Hide() end
    end
    local mine = self:GetFrameRef("mine")
    if mine then mine:Show() end
]=]

local function CatButton(i)
    local c = cats[i]
    if c then return c end
    c = CreateFrame("Frame", nil, popup, "SecureHandlerEnterLeaveTemplate")
    c:SetSize(CAT_W, ROW_H)
    c:EnableMouse(true)
    Highlight(c)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(ROW_H - 4, ROW_H - 4)
    c.icon:SetPoint("LEFT", 4, 0)
    c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    c.arrow = c:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(c.arrow, 12)
    c.arrow:SetPoint("RIGHT", -6, 0)
    c.count = c:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(c.count, 11)
    c.count:SetPoint("RIGHT", c.arrow, "LEFT", -4, 0)
    c.count:SetTextColor(0.55, 0.55, 0.6)
    c.text = c:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(c.text, 12)
    c.text:SetPoint("LEFT", c.icon, "RIGHT", 6, 0)
    c.text:SetPoint("RIGHT", c.count, "LEFT", -4, 0)
    c.text:SetJustifyH("LEFT")
    c.text:SetWordWrap(false)
    c:SetAttribute("_onenter", ENTER)
    c:HookScript("OnEnter", function(self) self.hover = true; BAR.RefreshCats() end)
    c:HookScript("OnLeave", function(self) self.hover = false; BAR.RefreshCats() end)
    cats[i] = c
    return c
end

local function GroupHeader(i)
    local fs = groups[i]
    if not fs then
        fs = popup:CreateFontString(nil, "OVERLAY")
        T:ApplyFont(fs, 11)
        groups[i] = fs
    end
    return fs
end

local function FillPanel(p, cat)
    local maxRows = max(6, floor(UIParent:GetHeight() * 0.6 / ROW_H))
    local n = #cat.list
    local cols = max(1, ceil(n / maxRows))
    local per = max(1, ceil(n / cols))
    p.title:SetText(cat.label)
    p.title:SetTextColor(T:Accent())
    for _, b in ipairs(p.entries) do b:Hide(); b.data = nil end
    for k, e in ipairs(cat.list) do
        local b = p.entries[k] or NewEntry(p)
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
        local c, r = floor((k - 1) / per), (k - 1) % per
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", p, "TOPLEFT", PAD + c * (COL_W + PAD), -(PAD + TITLE_H + r * ROW_H))
        b:Show()
    end
    p:SetSize(PAD + cols * (COL_W + PAD), PAD * 2 + TITLE_H + per * ROW_H)
end

-- lists beside the column: toward the screen center, growing away from the bar
function BAR:PlaceTeleportPanels()
    if not popup or InCombatLockdown() then return end
    local obj = self.modules.teleports
    local x = obj and obj.btn:GetCenter()
    local f = obj and obj.inst.frame
    local _, y = f and f:GetCenter()
    local left = x and x > UIParent:GetWidth() / 2
    local up = not (y and y > UIParent:GetHeight() / 2)
    for i, c in ipairs(cats) do
        local p = panels[i]
        if p then
            p:ClearAllPoints()
            local v = up and "BOTTOM" or "TOP"
            if left then
                p:SetPoint(v .. "RIGHT", c, v .. "LEFT", -PAD - 2, up and -PAD or PAD)
            else
                p:SetPoint(v .. "LEFT", c, v .. "RIGHT", PAD + 2, up and -PAD or PAD)
            end
        end
    end
end

-- builds the column and the lists (out of combat)
function BAR:BuildTeleports()
    if not popup then return end
    if InCombatLockdown() then
        self.tpDirty = true
        return
    end
    self.tpDirty = false
    wipe(pendingIDs)
    local list = self:TeleportCategories()
    for _, c in ipairs(cats) do c:Hide() end
    for _, p in ipairs(panels) do p:Hide() end
    for _, fs in ipairs(groups) do fs:Hide() end
    local ar, ag, ab = T:Accent()
    local y, nG, lastGroup, total = -PAD, 0, nil, 0
    for i, cat in ipairs(list) do
        if cat.group ~= lastGroup then
            lastGroup = cat.group
            nG = nG + 1
            local fs = GroupHeader(nG)
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD + 4, y - 3)
            fs:SetText(cat.group)
            fs:SetTextColor(ar, ag, ab)
            fs:Show()
            y = y - GROUP_H
        end
        local c = CatButton(i)
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, y)
        y = y - ROW_H
        c.icon:SetTexture(cat.icon)
        c.text:SetText(cat.label)
        c.count:SetText(#cat.list)
        c.arrow:SetText(">")
        local p = Panel(i)
        FillPanel(p, cat)
        c.panel = p
        c:SetFrameRef("mine", p)
        c:Show()
        total = total + #cat.list
    end
    local n = #list
    if n == 0 then
        local fs = GroupHeader(1)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD + 4, y - 3)
        fs:SetText("No teleports known")
        fs:SetTextColor(0.6, 0.6, 0.65)
        fs:Show()
        y = y - GROUP_H
    end
    -- every category and the bar buttons know every list (to close them)
    local holders = {}
    for m in self:Modules("teleports") do
        holders[#holders + 1] = m.btn
        m.btn:SetAttribute("openfirst", DB().teleports.openFirst and true or false)
    end
    for i = 1, n do holders[#holders + 1] = cats[i] end
    for _, h in ipairs(holders) do
        h:SetAttribute("npanels", n)
        for j = 1, n do h:SetFrameRef("panel" .. j, panels[j]) end
    end
    popup:SetSize(CAT_W + PAD * 2, -y + PAD)
    self.tpCount = total
    self:PlaceTeleportPanels()
    self:ApplyLock()
end

-- category highlight: right away on hover and whenever a list opens / closes
function BAR.RefreshCats()
    local ar, ag, ab = T:Accent()
    for _, c in ipairs(cats) do
        if c:IsShown() then
            local open = c.panel and c.panel:IsShown()
            c.hl:SetVertexColor(ar, ag, ab, open and 0.22 or 0.12)
            c.hl:SetShown(open or c.hover or false)
            c.arrow:SetTextColor(open and ar or 0.55, open and ag or 0.55, open and ab or 0.6)
        end
    end
end

local function EnsurePopup()
    if popup then return popup end
    popup = CreateFrame("Frame", "GravityUI_DesignedBarTeleports", UIParent, "SecureHandlerBaseTemplate")
    popup:SetFrameStrata("DIALOG")
    popup:SetClampedToScreen(true)
    popup:EnableMouse(true)
    popup:SetSize(CAT_W + PAD * 2, ROW_H + PAD * 2)
    popup:Hide()
    GUI:Style(popup, "window")
    local elapsed = 0
    local clickOwner = {}
    local function MouseOverList()
        if popup:IsMouseOver() then return true end
        for _, c in ipairs(cats) do
            if c:IsShown() and c.panel and c.panel:IsShown() and c.panel:IsMouseOver() then return true end
        end
        local obj = BAR.modules.teleports
        return obj and obj.btn:IsMouseOver() or false
    end
    -- a click anywhere outside closes the list (out of combat; the bar button
    -- itself toggles it)
    local function OnGlobalClick()
        if not popup:IsShown() or InCombatLockdown() then return end
        if MouseOverList() then return end
        popup:Hide()
    end
    popup:SetScript("OnShow", function()
        elapsed = 0
        if BAR.tpDirty and not InCombatLockdown() then BAR:BuildTeleports() end
        UpdateCooldowns()
        BAR.RefreshCats()
        GUI:RegisterEvent("GLOBAL_MOUSE_DOWN", clickOwner, OnGlobalClick)
    end)
    -- changes while the list was open: rebuilt once it is closed
    popup:SetScript("OnHide", function()
        GUI:UnregisterEvent("GLOBAL_MOUSE_DOWN", clickOwner)
        if BAR.tpDirty then
            C_Timer.After(0, function()
                if BAR.tpDirty and not InCombatLockdown() and not popup:IsShown() then BAR:BuildTeleports() end
            end)
        end
    end)
    popup:SetScript("OnUpdate", function(self, dt)
        elapsed = elapsed + dt
        if elapsed < 0.25 then return end
        elapsed = 0
        UpdateCooldowns()
    end)
    return popup
end

DP:RegisterText("teleports", {
    label = "Teleports", short = "Teleports", category = "Travel", barOnly = true, noLabel = true,
    desc = "Your teleports by category: current season dungeons, older dungeons per expansion, raids, class and race spells, toys and items. Hover a category to unfold it.",
    events = { "PLAYER_ENTERING_WORLD" },
    value = function() return "Teleports" end,
    tooltip = function(tt)
        H.Tooltip2(tt, "Known teleports", tostring(BAR.tpCount or 0))
    end,
    clicks = { { button = "LeftButton", label = "Open the list" } },
})

function BAR:NewTeleportModule(inst)
    local obj = { key = "teleports" }
    EnsurePopup()
    local btn = CreateFrame("Button", nil, inst.frame, "SecureHandlerClickTemplate")
    btn:RegisterForClicks("AnyUp")
    inst:Decorate(obj, btn)
    btn:SetFrameRef("popup", popup)
    btn:SetAttribute("_onclick", [=[
        local p = self:GetFrameRef("popup")
        if p:IsShown() then p:Hide() return end
        if self:GetAttribute("gui-lock") and PlayerInCombat() then return end
        for i = 1, self:GetAttribute("npanels") or 0 do
            local f = self:GetFrameRef("panel" .. i)
            if f then f:Hide() end
        end
        p:Show()
        if self:GetAttribute("openfirst") then
            local f = self:GetFrameRef("panel1")
            if f then f:Show() end
        end
    ]=])
    btn:SetScript("OnEnter", function(b)
        BAR.SetHot(obj, true)
        inst:Hover(true)
        if not GUI:IsUnlocked() and not popup:IsShown() then DP:ShowTooltip(b, "teleports") end
    end)
    btn:SetScript("OnLeave", function(b)
        BAR.SetHot(obj, false)
        DP:HideTooltip(b, "teleports")
        inst:Hover(false)
    end)
    btn:HookScript("OnClick", function() GameTooltip:Hide() end)
    -- column above or below the button, depending on the bar's screen half
    function obj:Place()
        popup:ClearAllPoints()
        local _, y = inst.frame:GetCenter()
        if y and y > UIParent:GetHeight() / 2 then
            popup:SetPoint("TOP", self.btn, "BOTTOM", 0, -4)
        else
            popup:SetPoint("BOTTOM", self.btn, "TOP", 0, 4)
        end
        BAR:PlaceTeleportPanels()
    end
    -- (the module is stored after this returns: build on the next frame)
    C_Timer.After(0, function() BAR:BuildTeleports() end)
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
    -- Retail: talents + spellbook are one button (PlayerSpells); the old
    -- Spellbook / Talent buttons may still exist hidden - not listed then
    if type(_G.PlayerSpellsMicroButton) == "table" then
        seen.SpellbookMicroButton, seen.TalentMicroButton = true, true
    end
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

function BAR:NewMenuModule(inst)
    local obj = { key = "menu", subs = {}, inst = inst }
    local holder = CreateFrame("Frame", nil, inst.frame)
    holder:SetFrameLevel(inst.frame:GetFrameLevel() + 2)
    obj.btn = holder
    obj.div = inst.frame:CreateTexture(nil, "ARTWORK")
    obj.div:SetTexture(GUI.Media.tex.white)
    obj.div:Hide()
    for _, name in ipairs(BAR.MicroButtons()) do
        local b = CreateFrame("Button", nil, holder, "SecureActionButtonTemplate")
        b:RegisterForClicks("AnyUp", "AnyDown")
        b:SetAttribute("type", "click")
        b:SetAttribute("clickbutton", _G[name])
        BAR.WrapLock(b)
        local sub = { key = name, name = name, btn = b, inst = inst }
        sub.icon = b:CreateTexture(nil, "ARTWORK")
        local info = MICRO_INFO[name]
        sub.icon:SetTexture(ICON_PATH .. (info and info[1] or "m_generic"))
        sub.icon:SetPoint("CENTER")
        sub.ul = b:CreateTexture(nil, "OVERLAY")
        sub.ul:SetTexture(GUI.Media.tex.white)
        sub.ul:Hide()
        b:SetScript("OnEnter", function(self)
            BAR.SetHot(sub, true)
            inst:Hover(true)
            if GUI:IsUnlocked() then return end
            if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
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
            inst:Hover(false)
        end)
        b:HookScript("OnClick", function() GameTooltip:Hide() end)
        obj.subs[#obj.subs + 1] = sub
    end

    function obj:Visible()
        local hidden = DB().menuHidden
        local n = 0
        for _, s in ipairs(self.subs) do if not hidden[s.name] then n = n + 1 end end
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
        local hidden = DB().menuHidden
        for _, s in ipairs(self.subs) do
            if hidden[s.name] then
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

-- which teleport items (and the hearthstone) are in the bags, as one number
-- (count + id sum: no strings / tables per bag update)
local function BagSignature()
    local n, sum = 0, 0
    if ItemCount(HEARTH_ITEM) > 0 then n, sum = 1, HEARTH_ITEM end
    for _, id in ipairs(TP_ITEMS) do
        if ItemCount(id) > 0 then n, sum = n + 1, sum + id end
    end
    return n * 100000000 + sum
end

local function QueueRebuild()
    if rebuildQueued then return end
    rebuildQueued = true
    C_Timer.After(0.5, function()
        rebuildQueued = false
        if not BAR:IsActive() then return end
        GUI:RunOOC(function()
            -- (no rebuild under the mouse: an open list is rebuilt when it closes)
            if BAR.modules.teleports then
                if popup and popup:IsShown() then BAR.tpDirty = true else BAR:BuildTeleports() end
            end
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
    local function Locked(obj)
        local db = obj and obj.inst and obj.inst:DB()
        return db and db.combatLock and true or false
    end
    for obj in self:Modules("hearth") do obj.btn:SetAttribute("gui-lock", Locked(obj)) end
    for obj in self:Modules("teleports") do obj.btn:SetAttribute("gui-lock", Locked(obj)) end
    for obj in self:Modules("menu") do
        local on = Locked(obj)
        for _, s in ipairs(obj.subs) do s.btn:SetAttribute("gui-lock", on) end
    end
    -- teleport list: the setting of the bar the teleports are on
    local tp = Locked(self:Special("teleports"))
    for _, b in ipairs(allEntries) do b:SetAttribute("gui-lock", tp) end
end

function BAR:EnableTravel()
    -- locked: the open teleport list closes when combat starts (still allowed
    -- in this event)
    GUI:RegisterEvent("PLAYER_REGEN_DISABLED", TEV, function()
        local obj = BAR:Special("teleports")
        local db = obj and obj.inst:DB()
        if db and db.combatLock and popup and popup:IsShown() then pcall(popup.Hide, popup) end
    end)
    GUI:RegisterEvent("PLAYER_REGEN_ENABLED", TEV, function()
        if BAR.tpDirty then QueueRebuild() end
    end)
    for _, ev in ipairs({ "SPELLS_CHANGED", "TOYS_UPDATED", "NEW_TOY_ADDED" }) do
        GUI:RegisterEvent(ev, TEV, QueueRebuild)
    end
    -- bags change all the time (loot, consumables): rebuild only when the set
    -- of teleport items / the hearthstone in the bags changed
    BAR.tpBagSig = BagSignature()
    GUI:RegisterEvent("BAG_UPDATE_DELAYED", TEV, function()
        -- no hearth / teleport button on a shown bar: nothing to rebuild
        -- (BAR:Refresh re-applies both when the bar setup changes)
        if not BAR:IsActive() or not (BAR.modules.hearth or BAR.modules.teleports) then return end
        local sig = BagSignature()
        if sig == BAR.tpBagSig then return end
        BAR.tpBagSig = sig
        QueueRebuild()
    end)
    GUI:RegisterEvent("GET_ITEM_INFO_RECEIVED", TEV, function(_, _, itemID)
        if itemID and pendingIDs[itemID] then
            pendingIDs[itemID] = nil
            QueueRebuild()
        end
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
    self.tpBagSig = BagSignature()
    if self.modules.hearth then self:ApplyHearth() end
    if self.modules.teleports then
        if InCombatLockdown() then self.tpDirty = true else self:BuildTeleports() end
    end
    if popup and not (self.modules.teleports and self.modules.teleports.shown) and popup:IsShown() and not InCombatLockdown() then
        popup:Hide()
    end
end
