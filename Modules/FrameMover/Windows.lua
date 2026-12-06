-------------------------------------------------------------------------------
-- GravityUI v2 - Frame Mover: supported windows
--
-- One entry per Blizzard window:
--   name    global frame name (checked against the live 12.x interface source)
--   label   shown in the options
--   addon   owning load-on-demand addon (nil = loaded at login). Used for the
--           status in the options only: frames are looked up again on every
--           ADDON_LOADED, so a renamed owner never leaves a window unhooked.
--   region  function(frame) -> title region the drag handle covers
--           (default: TitleContainer / BorderFrame.TitleContainer / TitleBar /
--           Header / HeaderFrame, else a strip along the top edge)
--   strip   height of the top strip when there is no title region (default 24)
--   insetL / insetR   keep clear of portraits, close / maximize buttons
--           (title region: added to the region's edges, default 0 / 0;
--           top strip: from the window's edges, default 8 / 32)
--   secure  always treat as protected: placed only through the restricted
--           environment and never in combat (windows whose trees handle
--           secret values or protected calls)
--   skip    function(frame) -> true while the window must be left alone
--           (maximized world map ...)
-------------------------------------------------------------------------------
local _, GUI = ...
local FM = GUI:GetModule("FrameMover")

FM.GROUPS = {
    { key = "character",   label = "Character & Spells" },
    { key = "social",      label = "Social & Group" },
    { key = "journals",    label = "Journals & Collections" },
    { key = "npc",         label = "Vendors & Services" },
    { key = "professions", label = "Professions & Items" },
    { key = "housing",     label = "Housing" },
    { key = "system",      label = "Map & System" },
    { key = "loot",        label = "Loot" },
    { key = "legacy",      label = "Legacy Content" },
    { key = "detected",    label = "Detected Windows" },
}

local function BorderTitle(f)
    return f.BorderFrame and f.BorderFrame.TitleContainer
end

local function MapMaximized(f)
    return f.IsMaximized and f:IsMaximized() and true or false
end

FM.WINDOWS = {}
FM.byName = {}

local function Add(group, name, label, addon, opts)
    local e = opts or {}
    e.group, e.name, e.label, e.addon = group, name, label, addon
    FM.WINDOWS[#FM.WINDOWS + 1] = e
    FM.byName[name] = e
    return e
end
FM.AddWindow = Add

-- Character & Spells -----------------------------------------------------------
Add("character", "CharacterFrame",         "Character Info")
Add("character", "PlayerSpellsFrame",      "Talents & Spellbook",   "Blizzard_PlayerSpells", { secure = true })
Add("character", "ProfessionsBookFrame",   "Professions Book",      "Blizzard_ProfessionsBook")
Add("character", "InspectFrame",           "Inspect",               "Blizzard_InspectUI")
Add("character", "DressUpFrame",           "Dressing Room",         nil, { insetR = 26 })
Add("character", "TransmogFrame",          "Transmogrification",    "Blizzard_Transmog")
Add("character", "CurrencyTransferMenu",   "Currency Transfer",     "Blizzard_TokenUI")
Add("character", "GenericTraitFrame",      "Trait Trees",           "Blizzard_GenericTraitUI")
Add("character", "ClickBindingFrame",      "Click Casting",         "Blizzard_ClickBindingUI")
Add("character", "MacroFrame",             "Macros",                "Blizzard_MacroUI")
Add("character", "CooldownViewerSettings", "Cooldown Manager Settings", "Blizzard_CooldownViewer")

-- Social & Group ----------------------------------------------------------------
Add("social", "FriendsFrame",              "Friends")
Add("social", "SocialUIFrame",             "Social",                "Blizzard_SocialUI")
Add("social", "CommunitiesFrame",          "Guild & Communities",   "Blizzard_Communities", { secure = true, insetR = 26 })
Add("social", "GuildControlUI",            "Guild Control",         "Blizzard_GuildControlUI")
Add("social", "GuildRenameFrame",          "Guild Rename",          "Blizzard_GuildRename")
Add("social", "GuildInviteFrame",          "Guild Invitation")
Add("social", "PVEFrame",                  "Group Finder",          nil, { secure = true })
Add("social", "ReadyCheckFrame",           "Ready Check")
Add("social", "ChannelFrame",              "Chat Channels",         "Blizzard_Channels")
Add("social", "PVPMatchScoreboard",        "Battleground Scoreboard", nil, { secure = true })
Add("social", "PVPMatchResults",           "Match Results",         nil, { secure = true })
Add("social", "ChallengesKeystoneFrame",   "Keystone Pedestal",     "Blizzard_ChallengesUI")
Add("social", "WeeklyRewardsFrame",        "Great Vault",           "Blizzard_WeeklyRewards", { strip = 44 })
Add("social", "DelvesDifficultyPickerFrame", "Delve Difficulty",    "Blizzard_DelvesDifficultyPicker")
Add("social", "DelvesCompanionConfigurationFrame", "Delve Companion", "Blizzard_DelvesCompanionConfiguration")
Add("social", "DelvesCompanionAbilityListFrame",   "Companion Abilities", "Blizzard_DelvesCompanionConfiguration")
Add("social", "CalendarFrame",             "Calendar",              "Blizzard_Calendar", { strip = 16, insetL = 40, insetR = 40 })

-- Journals & Collections ----------------------------------------------------------
Add("journals", "AchievementFrame",        "Achievements",          "Blizzard_AchievementUI",
    { region = function(f) return f.Header end, insetL = 40, insetR = 40 })
Add("journals", "CollectionsJournal",      "Collections",           "Blizzard_Collections")
Add("journals", "EncounterJournal",        "Adventure Guide",       "Blizzard_EncounterJournal")
Add("journals", "ExpansionLandingPage",    "Expansion Summary",     "Blizzard_ExpansionLandingPage", { strip = 40, insetL = 60, insetR = 60 })
Add("journals", "QuestLogPopupDetailFrame", "Quest Details")
Add("journals", "ChromieTimeFrame",        "Chromie Time",          "Blizzard_ChromieTimeUI", { strip = 40 })
Add("journals", "AlliedRacesFrame",        "Allied Races",          "Blizzard_AlliedRacesUI")

-- Vendors & Services ---------------------------------------------------------------
Add("npc", "MerchantFrame",                "Merchant")
Add("npc", "GossipFrame",                  "Gossip")
Add("npc", "QuestFrame",                   "Quest")
Add("npc", "BankFrame",                    "Bank")
Add("npc", "GuildBankFrame",               "Guild Bank",            "Blizzard_GuildBankUI")
Add("npc", "MailFrame",                    "Mailbox",               "Blizzard_MailFrame")
Add("npc", "OpenMailFrame",                "Open Mail",             "Blizzard_MailFrame")
Add("npc", "AuctionHouseFrame",            "Auction House",         "Blizzard_AuctionHouseUI")
Add("npc", "BlackMarketFrame",             "Black Market",          "Blizzard_BlackMarketUI")
Add("npc", "AccountStoreFrame",            "Account Store",         "Blizzard_AccountStore")
Add("npc", "ClassTrainerFrame",            "Trainer",               "Blizzard_TrainerUI")
Add("npc", "StableFrame",                  "Stable Master",         "Blizzard_StableUI")
Add("npc", "TradeFrame",                   "Trade")
Add("npc", "TabardFrame",                  "Tabard Designer")
Add("npc", "GuildRegistrarFrame",          "Guild Registrar")
Add("npc", "PetitionFrame",                "Petition")
Add("npc", "ItemTextFrame",                "Books & Letters")
Add("npc", "TaxiFrame",                    "Flight Master (classic)")
Add("npc", "FlightMapFrame",               "Flight Map",            "Blizzard_FlightMap", { region = BorderTitle })

-- Professions & Items ---------------------------------------------------------------
Add("professions", "ProfessionsFrame",     "Professions",           "Blizzard_Professions", { insetR = 26 })
Add("professions", "ProfessionsCustomerOrdersFrame", "Crafting Orders", "Blizzard_ProfessionsCustomerOrders")
Add("professions", "ItemUpgradeFrame",     "Item Upgrade",          "Blizzard_ItemUpgradeUI")
Add("professions", "ItemSocketingFrame",   "Item Socketing",        "Blizzard_ItemSocketingUI")
Add("professions", "ItemInteractionFrame", "Item Interaction",      "Blizzard_ItemInteractionUI")
Add("professions", "ScrappingMachineFrame", "Scrapping Machine",    "Blizzard_ScrappingMachineUI")
Add("professions", "ArchaeologyFrame",     "Archaeology",           "Blizzard_ArchaeologyUI")
Add("professions", "ObliterumForgeFrame",  "Obliterum Forge",       "Blizzard_ObliterumUI")

-- Housing ---------------------------------------------------------------------------
Add("housing", "HousingDashboardFrame",    "Housing Dashboard",     "Blizzard_HousingDashboard")
Add("housing", "HouseFinderFrame",         "House Finder",          "Blizzard_HousingHouseFinder")
Add("housing", "HouseListFrame",           "House List",            "Blizzard_HouseList")
Add("housing", "HousingCornerstonePurchaseFrame", "Cornerstone",    "Blizzard_HousingCornerstone")
Add("housing", "HousingCornerstoneVisitorFrame",  "Cornerstone (visitor)", "Blizzard_HousingCornerstone")
Add("housing", "HousingHouseSettingsFrame", "House Settings",       "Blizzard_HousingHouseSettings")
Add("housing", "HousingBulletinBoardFrame", "Bulletin Board",       "Blizzard_HousingBulletinBoard")
Add("housing", "HousingModelPreviewFrame", "Decor Preview",         "Blizzard_HousingModelPreview")
Add("housing", "HousingCharterFrame",      "Neighborhood Charter",  "Blizzard_HousingCharter")
Add("housing", "HousingCreateNeighborhoodCharterFrame", "Create Neighborhood", "Blizzard_HousingCreateNeighborhood")

-- Map & System ------------------------------------------------------------------------
Add("system", "WorldMapFrame",             "World Map",             "Blizzard_WorldMap",
    { region = BorderTitle, insetR = 26, skip = MapMaximized })
Add("system", "ContainerFrameCombinedBags", "Bags (combined)")
Add("system", "SettingsPanel",             "Game Options",          nil, { strip = 26, insetL = 12, insetR = 32 })
Add("system", "AddonList",                 "AddOns",                "Blizzard_AddOnList")
Add("system", "ChatConfigFrame",           "Chat Settings")
Add("system", "HelpFrame",                 "Customer Support",      "Blizzard_HelpFrame")
Add("system", "TimeManagerFrame",          "Clock & Stopwatch",     "Blizzard_TimeManager")
Add("system", "DeathRecapFrame",           "Death Recap",           "Blizzard_DeathRecap")

-- Loot -------------------------------------------------------------------------------------
-- BonusRollFrame (parent UIParent, DIALOG strata, 286x76, not mouse enabled) is
-- no UI panel: GroupLootContainer_Update anchors it into the loot roll stack
-- on every roll, add / remove and every 5 s while the prompt waits. It is
-- shown inside that layout pass, so it gets no script hook (noScripts): the
-- SetPoint post-hook plus a post-hook on GroupLootContainer_Update put it
-- back, and it is placed while still hidden (floating). The drag handle
-- covers the whole window at the window's own frame level, so Roll / Pass /
-- the journal link (one level higher) and the confirmation overlays of
-- Quality of Life (FULLSCREEN strata) stay clickable; only the background
-- drags. GroupLootContainer itself is laid out by the bottom managed frame
-- container (Edit Mode style layout), so it is not offered here.
Add("loot", "BonusRollFrame",              "Bonus Roll",            nil,
    { floating = true, noScripts = true, fullHandle = true, noScale = true, hooks = { "GroupLootContainer_Update" } })

-- Legacy Content ------------------------------------------------------------------------
Add("legacy", "GarrisonLandingPage",       "Garrison Report",       "Blizzard_GarrisonUI", { strip = 40, insetL = 40, insetR = 40 })
Add("legacy", "GarrisonMissionFrame",      "Garrison Missions",     "Blizzard_GarrisonUI", { strip = 30 })
Add("legacy", "GarrisonShipyardFrame",     "Shipyard",              "Blizzard_GarrisonUI", { strip = 30 })
Add("legacy", "GarrisonBuildingFrame",     "Garrison Architect",    "Blizzard_GarrisonUI", { strip = 30 })
Add("legacy", "GarrisonCapacitiveDisplayFrame", "Work Orders",      "Blizzard_GarrisonUI")
Add("legacy", "GarrisonRecruiterFrame",    "Follower Recruiter",    "Blizzard_GarrisonUI")
Add("legacy", "OrderHallMissionFrame",     "Class Hall Missions",   "Blizzard_GarrisonUI", { strip = 30 })
Add("legacy", "OrderHallTalentFrame",      "Class Hall Upgrades",   "Blizzard_OrderHallUI")
Add("legacy", "BFAMissionFrame",           "War Table (BfA)",       "Blizzard_GarrisonUI", { strip = 30 })
Add("legacy", "CovenantMissionFrame",      "Adventures (Shadowlands)", "Blizzard_GarrisonUI", { strip = 30 })
Add("legacy", "CovenantSanctumFrame",      "Covenant Sanctum",      "Blizzard_CovenantSanctum", { strip = 40 })
Add("legacy", "CovenantRenownFrame",       "Covenant Renown",       "Blizzard_CovenantRenown", { strip = 40 })
Add("legacy", "SoulbindViewer",            "Soulbinds",             "Blizzard_Soulbinds", { strip = 40 })
Add("legacy", "RuneforgeFrame",            "Runecarver",            "Blizzard_RuneforgeUI", { strip = 40 })
Add("legacy", "AzeriteEssenceUI",          "Heart of Azeroth",      "Blizzard_AzeriteEssenceUI")
Add("legacy", "AzeriteRespecFrame",        "Reforge Azerite",       "Blizzard_AzeriteRespecUI", { strip = 30 })
Add("legacy", "ArtifactFrame",             "Artifact",              "Blizzard_ArtifactUI", { strip = 40 })

-- Never made movable by auto-detection: fullscreen, Edit Mode or system panels
FM.EXCLUDE = {
    GameMenuFrame = true, EditModeManagerFrame = true, CinematicFrame = true,
    BarberShopFrame = true, PerksProgramFrame = true, LootFrame = true,
    TalkingHeadFrame = true, PlayerChoiceFrame = true, AnimaDiversionFrame = true,
    TorghastLevelPickerFrame = true, StoreFrame = true, CatalogShopFrame = true,
    SplashFrame = true, MovieFrame = true, WorldLootObjectListFrame = true,
}
