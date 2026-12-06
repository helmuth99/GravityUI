-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Adventure Guide (Blizzard_EncounterJournal)
-- Window box, tabs, search box, nav bar art, instance selection (flat
-- instance buttons with border + hover), boss list, encounter loot list
-- (flat rows, square cropped icons with quality border), dropdowns and
-- scroll bars.
--
-- The parchment pages (instance lore, encounter overview / abilities) keep
-- Blizzard's background by default: their texts are dark and colored by
-- Blizzard (color codes inside the texts), a dark page would make them
-- unreadable. Every Blizzard key is optional (the frame changed a lot over
-- the expansions); nothing is written onto Blizzard frames.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local T = GUI.Theme

local type, ipairs = type, ipairs
local Usable = US.Usable

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function G(name)
    local f = _G[name]
    if Usable(f) then return f end
    return nil
end

local function FadeKeys(skin, frame, keys, keep)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then
            if keep then skin:KeepFaded(r) else skin:Fade(r) end
        end
    end
end

local function TextIf(skin, fs, opts)
    if fs then skin:Text(fs, opts) end
end

local function DD(skin, dd)
    if Usable(dd) then skin:Dropdown(dd) end
end

local function SB(skin, sb)
    if Usable(sb) then skin:ScrollBar(sb) end
end

local function Inset(skin, f)
    if not Usable(f) then return end
    skin:FadeNineSlice(f)
    if f.Bg then skin:Fade(f.Bg) end
    skin:FadeRegions(f, { layers = { BACKGROUND = true, BORDER = true } })
    skin:Box(f, { kind = "inset" })
end

local function ButtonArt(skin, b)
    for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
        local fn = b[getter]
        if fn then
            local ok, tex = pcall(fn, b)
            if ok and tex then skin:KeepFaded(tex) end
        end
    end
end

local function HoverBorder(skin, b, id)
    skin:HookScript(b, "OnEnter", function(self)
        if skin:GetBox(self) then skin:BoxBorder(self, T:Accent()) end
    end, id .. "-enter")
    skin:HookScript(b, "OnLeave", function(self)
        if skin:GetBox(self) then
            local r, g, bl, a = US:Border(skin:DB())     -- same color as the "border" box
            skin:BoxBorder(self, r, g, bl, a or 1)
        end
    end, id .. "-leave")
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------
-- instance selection (EncounterInstanceButtonTemplate): picture + name
local function InstanceButton(skin, b)
    if not Usable(b) then return end
    ButtonArt(skin, b)
    skin:Box(b, { kind = "border" })
    HoverBorder(skin, b, "ej-instance")
    TextIf(skin, b.name or b.Name)
    TextIf(skin, b.range)
end

-- boss list (EncounterBossButtonTemplate): flat button, creature portrait stays
local function BossButton(skin, b)
    if not Usable(b) then return end
    skin:Button(b, { noFont = true })
    TextIf(skin, b.text or b.Text)
end

-- encounter loot (EncounterItemTemplate)
local LOOT_DIM = { "slot", "armorType", "boss" }
local function LootRow(skin, row)
    if not Usable(row) then return end
    FadeKeys(skin, row, { "bossTexture", "bosslessTexture", "Background", "background" })
    skin:Box(row, { kind = "panel", inset = { 0, 1, 0, 1 } })
    local icon = row.icon or row.Icon
    if icon then skin:ItemButton(row, { icon = icon }) end
    TextIf(skin, row.name or row.Name)                      -- keeps Blizzard's quality color
    local r, g, b = T:Color("textDim")
    for _, k in ipairs(LOOT_DIM) do
        -- light text on the dark row (Blizzard draws these dark on its light row art)
        TextIf(skin, row[k], { color = { r, g, b, 1 } })
    end
end

-------------------------------------------------------------------------------
-- Panels
-------------------------------------------------------------------------------
local TAB_KEYS = { "JourneysTab", "MonthlyActivitiesTab", "suggestTab", "dungeonsTab", "raidsTab", "LootJournalTab",
                   "TutorialsTab" }
local TAB_NAMES = { "EncounterJournalJourneysTab", "EncounterJournalMonthlyActivitiesTab", "EncounterJournalSuggestTab",
                    "EncounterJournalDungeonTab", "EncounterJournalRaidTab", "EncounterJournalLootJournalTab",
                    "EncounterJournalTutorialsTab" }
local NAV_ART = { "InsetBorderBottomLeft", "InsetBorderBottomRight", "InsetBorderBottom", "InsetBorderLeft",
                  "InsetBorderRight" }

-- nav bar (NavBarTemplate): art faded, home + path buttons flat (same as the world map)
local function NavButton(skin, b)
    if not Usable(b) then return end
    FadeKeys(skin, b, { "arrowUp", "arrowDown", "selected" })
    skin:Button(b)
end

local function NavBar(skin, nav)
    if not Usable(nav) then return end
    FadeKeys(skin, nav, NAV_ART)
    if Usable(nav.overlay) then skin:FadeRegions(nav.overlay) end
    skin:FadeRegions(nav, { layers = { BACKGROUND = true, BORDER = true, ARTWORK = true } })
    NavButton(skin, nav.home or nav.homeButton)
    if type(nav.navList) == "table" then
        for _, b in ipairs(nav.navList) do
            if b ~= (nav.homeButton or nav.home) then NavButton(skin, b) end
        end
    end
end

local function SkinWindow(skin, ej)
    skin:StripFrame(ej)
    skin:Box(ej, { kind = "window" })
    local title = (ej.TitleContainer and ej.TitleContainer.TitleText) or _G.EncounterJournalTitleText
    if title then skin:Title(title) end
    local close = ej.CloseButton or G("EncounterJournalCloseButton")
    if Usable(close) then skin:CloseButton(close) end
    Inset(skin, ej.inset or ej.Inset or G("EncounterJournalInset"))
    local search = ej.searchBox or G("EncounterJournalSearchBox")
    if Usable(search) then skin:EditBox(search) end
    local nav = ej.navBar or G("EncounterJournalNavBar")
    NavBar(skin, nav)
    local seen = {}
    local function Tab(tab)
        if Usable(tab) and not seen[tab] then
            seen[tab] = true
            skin:Tab(tab)
        end
    end
    for _, k in ipairs(TAB_KEYS) do Tab(ej[k]) end
    for _, n in ipairs(TAB_NAMES) do Tab(G(n)) end
    if type(ej.Tabs) == "table" then for _, tab in ipairs(ej.Tabs) do Tab(tab) end end
end

local function SkinInstanceSelect(skin, ej, keepPages)
    local sel = ej.instanceSelect or G("EncounterJournalInstanceSelect")
    if not Usable(sel) then return end
    if not keepPages then FadeKeys(skin, sel, { "bg", "Background" })
    else skin:Unfade(sel.bg) skin:Unfade(sel.Background) end
    DD(skin, sel.ExpansionDropdown or sel.tierDropdown)
    SB(skin, sel.ScrollBar)
    if Usable(sel.ScrollBox) then skin:EachRow(sel.ScrollBox, function(b) InstanceButton(skin, b) end) end
end

local function SkinEncounter(skin, ej, keepPages)
    local enc = ej.encounter or G("EncounterJournalEncounterFrame")
    if not Usable(enc) then return end
    local inst = enc.instance
    if Usable(inst) then
        if not keepPages then FadeKeys(skin, inst, { "bg" }) else skin:Unfade(inst.bg) end
        SB(skin, inst.LoreScrollBar)
        local lore = inst.loreScroll or inst.LoreScrollFrame
        if Usable(lore) then SB(skin, lore.ScrollBar) end
    end
    local info = enc.info
    if not Usable(info) then return end
    if not keepPages then FadeKeys(skin, info, { "bg" }) else skin:Unfade(info.bg) end
    DD(skin, info.difficulty)
    for _, k in ipairs({ "overviewScroll", "detailsScroll" }) do
        local sf = info[k]
        if Usable(sf) then SB(skin, sf.ScrollBar) end
    end
    SB(skin, info.BossesScrollBar)
    if Usable(info.BossesScrollBox) then
        skin:EachRow(info.BossesScrollBox, function(b) BossButton(skin, b) end)
    end
    local loot = info.LootContainer or info.lootScroll
    if Usable(loot) then
        DD(skin, loot.filter)
        DD(skin, loot.slotFilter)
        SB(skin, loot.ScrollBar or loot.scrollBar)
        if Usable(loot.ScrollBox) then skin:EachRow(loot.ScrollBox, function(row) LootRow(skin, row) end) end
    end
end

local function Apply(skin)
    local ej = EncounterJournal
    if not Usable(ej) then return end
    local keepPages = skin:DB().keepPages ~= false
    skin:Safe(SkinWindow, skin, ej)
    skin:Safe(SkinInstanceSelect, skin, ej, keepPages)
    skin:Safe(SkinEncounter, skin, ej, keepPages)
    -- path buttons are created per visited page
    skin:SecureHook("NavBar_AddButton", function(nav)
        local j = EncounterJournal
        if Usable(j) and nav == (j.navBar or _G.EncounterJournalNavBar) then NavBar(skin, nav) end
    end, "ej-navbar")
end

US:RegisterSkin({
    key = "adventureguide", label = "Adventure Guide", order = 55,
    desc = "Encounter journal: instance selection, boss list, loot list, tabs and search.",
    addon = "Blizzard_EncounterJournal",
    default = "gravity",
    defaults = {
        keepPages = true,      -- keep the parchment pages (lore, overview, abilities)
    },
    apply = Apply,
    options = function(L, ref, H)
        local S = L:Section("Adventure Guide")
        S:Toggle("Keep parchment pages", H.Get(ref, "keepPages"), H.Set(ref, "keepPages"),
            "The lore and ability pages keep Blizzard's parchment. Their texts are dark, so turning this off "
            .. "can make them hard to read.")
    end,
    note = "Suggested content, Traveler's Log, Journeys and item sets keep Blizzard's look.",
})
