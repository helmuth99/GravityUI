-------------------------------------------------------------------------------
-- GravityUI - Changelog
-- Shown on the Info page of the options (Options\Pages\Info.lua).
--
-- Newest entry first. Every entry:
--   version = "5.01", date = "YYYY-MM-DD", title = "short headline",
--   notes   = { { "new" | "improved" | "fixed", "text" }, ... }
--
-- The Info page opens once by itself whenever CL:CurrentKey() changes: the
-- packaged addon version, or - in a development checkout ("dev") - the
-- version of the newest entry here. So adding an entry is enough to
-- announce it to testers.
-------------------------------------------------------------------------------
local _, GUI = ...

local CL = {}
GUI.Changelog = CL

CL.entries = {
    {
        version = "5.48",
        date    = "2026-12-31",
        title   = "Damage Meter: death recap, death reports, potions, compare and kill / wipe",
        notes   = {
            { "fixed", "Damage Meter > Deaths: clicking a death always opens the death recap - for every group member, also in combat. It now shows who hit (or healed) them, environmental damage by name and marks avoidable / deadly hits. Recaps are kept as soon as a death shows up, so they stay readable later; if the game has no recap for a death, the panel says so instead of doing nothing." },
            { "new", "Damage Meter death recap: a \"Killed by\" line (spell, source, overkill), absorbed amounts per hit and a tooltip per hit (blocked, resisted, health before the hit, critical / avoidable / deadly). The chat icon in the recap posts the death to Say / Party / Raid / Instance / Guild or a whisper (out of combat)." },
            { "new", "Damage Meter > Switch meter type > Potions & Healthstones: who used a healing potion or healthstone in a fight and how much it healed - with a used / not used report." },
            { "new", "New module Utilities > Error Catcher (on by default, unobtrusive) - replaces BugGrabber / BugSack: catches Lua errors and blocked actions with stack and locals, counts repeats, keeps them per session. Window with filters GravityUI / Other addons / All, Copy and Clear (/gui errors). The Icon Catcher toggle turns red on new errors - left-click opens the window; plus an \"Errors\" data text. With BugGrabber installed it takes over BugGrabber's errors instead of competing." },
            { "new", "UI Styling > Character: hold Alt over an equipment slot - every item in the swap menu shows its item level in its quality color (option \"Item level in the swap menu\")." },
            { "new", "New module Interface > World Quests (retail, off by default) - replaces World Quest Tab: a panel at the world map lists every world quest of the zone or continent with reward (gear with item level, gold, currencies, reputation), type and time left; sort, filter by reward, search, reward totals. Click: track and show, Shift-click: watch, right-click: menu with map pin. Reward icons on the map pins (option)." },
            { "new", "Damage Meter breakdown window: new \"Potions\" tab - who in the group used a healing potion or healthstone in the segment, with item icons and the amount healed (\"Not used\" in orange), report to chat; the Potions block of the Overview opens it." },
            { "new", "Damage Meter breakdown window: new \"Death\" tab with the same recap table (Killed by, paging through the player's deaths, Report and Copy); the Death block of the Overview opens it. The recap also shows whether a potion / healthstone was used in the segment, and your own deaths list your defensives, potions and healthstones with their time (option \"Show my defensives in my death recap\")." },
            { "new", "Nameplates > Highlights: two more overlay textures - \"Stripes (medium)\" and \"Stripes (wide)\" with wider diagonal bands, e.g. for the focus overlay." },
            { "new", "Damage Meter: the death recap opens in its own window (movable, resizable) - time before death, spell, attacker, amount with absorbed / blocked / resisted and health before each hit, the killing blow highlighted, \"Death 2 / 5\" to page through the deaths of the segment, Report to chat and Copy. Option \"Clicking a death opens\" keeps the old view inside the meter." },
            { "new", "Extras > Waypoint Arrow: drag the arrow directly with the left mouse button to move it - no Edit Mode needed. Right-click or \"Lock position\" locks it (then clicks go through the arrow). New Colors section: direction colors (default or your own), accent, class or a custom color, plus the colors of the distance and title text." },
            { "new", "Damage Meter breakdown window: new \"Overview\" page - everything at a glance (summary, damage and healing spells, targets, damage taken, interrupts / dispels, death with \"Killed by\", potions). Click a block or a spell to open the full tab. A collapsible player list on the left switches players. Options: start page and player list (Damage Meter > Breakdown)." },
            { "new", "Damage Meter breakdown window: \"Compare\" puts two players (or one player in two segments) side by side, spell by spell with the difference (out of combat)." },
            { "new", "Damage Meter: boss segments show a kill or wipe mark in the segment menus, window title and reports (option under Data > Reports & Segments). Report lines can be set (1-25, default 5), and the spells of a player can be reported from the breakdown." },
        },
    },
    {
        version = "5.47",
        date    = "2026-12-31",
        title   = "Aura Tracker, one search bar, Damage Meter button order and 12.2 Season 3 prepared",
        notes   = {
            { "new", "Extras > Aura Tracker (off by default): track your own buffs such as Power Infusion as icons with cooldown swipe, remaining time, stacks and an optional name - plus a sound when the buff is gained or fades. Add any aura by spell ID, \"Add Power Infusion\" sets it up in one click; own position in Edit Mode." },
            { "improved", "Options: one search bar instead of two - a large search field at the top of the window with a switch \"All / <module>\" to search every setting or only the open module. Nothing found in the module? One click searches all modules instead." },
            { "new", "Damage Meter > Style > Header > Button Order: arrange the header buttons (new / close window, reset, meter type, segment, settings) the way you like - e.g. reset all data at the far end. \"Default order\" puts them back." },
            { "improved", "Patch 12.2 (Midnight Season 3) prepared: teleports for Thraegar's Stand and The Stonecore (Mythic+ and Travel), Prismcrests in the Alt Manager, Vantus Rune for The Worldcore, the new augment rune and healing potion in the Buff Reminder. Dungeon short names no longer start with \"THE\"." },
            { "fixed", "Raid Warnings: portal announcements now react to real portals (incl. Silvermoon City and Dornogal) instead of personal teleports, and no longer read \"Portal: Portal: ...\". Travel: Mage teleport Silvermoon City and the Shadowlands raid teleports added, raid names localized. Cooldown Manager: Haranir racial Thorn Bloom." },
            { "improved", "The one-time import of settings from GravityUI v1 and EllesmereUI is removed (the transition is over) - a much smaller addon. The setup wizard for new users stays as it is; importing GravityUI profile strings, community profiles and GravityUI Standard are unchanged, and your profiles load exactly as before." },
            { "improved", "The GravityUI v1 detection is gone as well (it never applied any more), and GravityUI no longer keeps the old v1 saved variables (GravityUI_DB) - your GravityUI 2.0 data is not touched." },
        },
    },
    {
        version = "5.46",
        date    = "2026-12-31",
        title   = "Focus overlay, Secondary Stats crit, 12.2 damage meter bars and Calibration Chamber",
        notes   = {
            { "improved", "12.2 PTR: the Damage Meter bars follow the amounts in combat again (build 71601 hands them out as usable values) instead of staying full until the fight ends. Death recap health keeps its fixed bar." },
            { "fixed", "Nameplates > Highlights: the focus texture overlay (e.g. stripes) stays on when you take your focus as target - target and focus overlays now show together instead of the target's replacing the focus one." },
            { "fixed", "Extras > Secondary Stats: the crit rating matches the character sheet again (e.g. hunters showed a far too high value) - the row picks spell, ranged or melee crit the same way Blizzard does." },
            { "new", "12.2 PTR: UI Styling > Blizzard Elements > \"Calibration Chamber Panel\" - the encounter timer / reset cooldowns panel of the new Calibration Chamber can be moved and scaled in the GravityUI Edit Mode (it sat below our elements under the minimap)." },
        },
    },
    {
        version = "5.45",
        date    = "2026-12-28",
        title   = "12.2 PTR: new secret value rules (build 71601)",
        notes   = {
            { "fixed", "12.2 PTR (build 71601): GravityUI follows the new rules for hidden combat values - heal prediction and absorbs on unit, group and nameplate frames, Party & Raid health gradients, nameplate off-tank and execute colors, aura stack counts, class icon portraits, Cooldown Manager twins and tracking bars, Resources (heal prediction, threshold colors, hide while resting), World Marks, Targeted Spells. Where the game hides a value, the element falls back cleanly instead of erroring. Live and WoW Forever are unchanged." },
        },
    },
    {
        version = "5.44",
        date    = "2026-12-25",
        title   = "New items stay new until the bags close",
        notes   = {
            { "fixed", "Bags: new items stay in \"New Items\" until you close the bags - they jumped into their category right away when the game dropped its new flag on its own (e.g. the mouse resting over the slot)." },
        },
    },
    {
        version = "5.43",
        date    = "2026-12-20",
        title   = "Chat arrow key recall, Forever reagent bags, no quest automation in the Standard",
        notes   = {
            { "fixed", "WoW Forever > Bags: free slots of special bags (quiver, ammo pouch, soul and profession bags) count apart again when the game reports no bag type for them - the bag's own item decides now. Before, they were counted as normal free slots." },
            { "new", "WoW Forever > Bags: reagent bags (e.g. Woolen Reagent Bag) get their own free slot tile with the reagent icon like on Retail, and the footer / its tooltip list them as reagent slots." },
            { "fixed", "GravityUI Standard (setup wizard \"Fresh start\", \"Reset module\") no longer switches on automatic quest accept / turn in - it stays off unless you turn it on (Quality of Life > General > Quests)." },
            { "fixed", "Chat > Input Box: \"Arrow keys browse sent lines\" works again - the Midnight input box no longer recalls anything on plain Up / Down, so GravityUI keeps its own list of the lines you sent. Secure commands (/cast, /ping ...) and recall during encounters / Mythic+ stay on Alt + Up / Down (the game's own recall, safe for protected commands)." },
        },
    },
    {
        version = "5.42",
        date    = "2026-12-16",
        title   = "Extra Frames blocks on their own, readable mail text",
        notes   = {
            { "new", "Party & Raid > Extra Frames > Extra Layout: \"Place blocks separately\" (off by default) - the tanks and every block of chosen players (split by a break in the list) get their own mover in Edit Mode and can be placed one by one, e.g. the tanks next to the raid frames and your Augmentation targets in the middle. They start where they are now; size, growth and wrap stay shared. Switched off, everything is as before." },
            { "fixed", "UI Styling > Mail: the text of an opened letter is readable again (it showed in the dark parchment color on the dark window - Blizzard sets it again for every letter)." },
        },
    },
    {
        version = "5.41",
        date    = "2026-12-16",
        title   = "Offline & dead colors everywhere, Tradeable Loot bag category",
        notes   = {
            { "new", "Global Settings > Unit / Party / Raid Frames > Health > Offline & Dead: offline color, dead color and dimming now apply to every frame - the Unit Frames (target, focus, target of target ...) get them too instead of a fixed gray. Your Party & Raid colors are taken over, Party & Raid looks the same." },
            { "fixed", "UI Styling > Bonus Roll: a small icon on the item shows the loot specialization the roll goes to - also with \"Current specialization\" (Blizzard only showed it for a chosen loot spec, and it was hidden below the styled icon)." },
            { "fixed", "Buff Reminder > Ready Check: the consumables window closes again once you answered the ready check (\"Hide once you answered\") - it stayed until the ready check ended." },
            { "fixed", "Party & Raid > Extra Frames, Co-Tank, Pets and merged raid groups: a wrap / column direction along the growth (e.g. Down + Down, Up + Down) made frames overlap or stretch to a huge size. It now means one line without columns, continuing in the growth direction; directions across the growth (Down + Right ...) wrap into columns as before." },
            { "new", "Bags: new category \"Tradeable Loot\" - bound loot you may still trade (Blizzard's trade timer), at the top of the bag and the bank. Handy as master looter or when handing out raid loot. Can be switched off or moved like every category." },
        },
    },
    {
        version = "5.40",
        date    = "2026-12-16",
        title   = "WoW Forever: surnames in the tooltip",
        notes   = {
            { "fixed", "WoW Forever: the player tooltip shows \"Name Surname\" like Blizzard's tooltip - the surname was shown as a server (\"Name-Surname\" or a Server line). The Server option is hidden on WoW Forever (no realms)." },
            { "fixed", "WoW Forever: Extra Frames match players by their name again (the surname was taken for a realm)." },
        },
    },
    {
        version = "5.39",
        date    = "2026-12-16",
        title   = "Centered frames after profile imports, 12.2 PTR fix",
        notes   = {
            { "fixed", "12.2 PTR: buff duration bars of the Resources (Cooldown Manager) show their timer with one decimal (9.4) again - the old text format was refused by the new aura binding, which fell back to Blizzard's default text." },
            { "fixed", "Profile import (community profiles, GravityUI Standard, profile and module strings): frames made for the middle of the screen - e.g. the Cooldown Manager bars - stay centered on another resolution or UI scale. Positions are rebased to the screen region they had on the exporting screen; new export strings carry their screen size for this." },
            { "fixed", "Cooldown Manager / Resources: a bar in the middle of the screen now hangs from the screen center instead of the screen edge of its growth direction (a bar growing to the right was measured from the left edge). Converted once from where it is now, nothing moves." },
        },
    },
    {
        version = "5.38",
        date    = "2026-12-16",
        title   = "Party & Raid live preview",
        notes   = {
            { "new", "Party & Raid: live preview at the top of the options page like on the Unit Frames and nameplates - Party (5 frames), Raid (one group with your raid settings and size tier), Party Targets, Pets, Healable NPCs, Extra Frames and Co-Tank, the chosen group on Auras > Frame Auras and the group of the open buff indicator. Drawn with your current settings, updating with every change. Click any part (health, power, absorbs, texts, icons, auras, buff indicators ...) to jump to its setting. No preview on General and Click Casting; can be collapsed; costs nothing while the options are closed." },
        },
    },
    {
        version = "5.37",
        date    = "2026-12-16",
        title   = "Raid marker size per plate type",
        notes   = {
            { "new", "Nameplates > Enemy / Friendly > Raid Marker: own size per plate type (0 = size from General > Icons)." },
            { "fixed", "Nameplates preview: a click on the raid marker of an Enemy / Friendly tab opens that plate type's Raid Marker section (it opened General > Icons)." },
        },
    },
    {
        version = "5.35",
        date    = "2026-12-16",
        title   = "Live previews, global frame style in Global Settings",
        notes   = {
            { "improved", "GravityUI Standard (Retail and WoW Forever) and the community profiles \"Cronix - DK\" and \"Cronix - Forever\" updated to the current setup (global frame style, Co-Tank frames and the reorganized auras included)." },
            { "new", "Nameplates: live preview at the top of the options page - sample plates drawn with your current settings (bar, absorbs, texts, icons, castbar with interrupt marker, auras, highlights, class resource, health and threat colors), matching the open tab and updating with every change. It stays in place while the settings scroll; click any part of a sample to jump to its setting. Can be collapsed." },
            { "new", "Nameplates > Enemy / Friendly > Raid Marker: each plate type can place the raid marker on its own (e.g. above the name of friendly players), or keep the place from General > Icons." },
            { "new", "Nameplates > Advanced > Clickable Area: \"Grow evenly up and down\" - a set height adds the extra room above and below the bars, so they sit in the middle of the clickable area (before, a larger height only grew upwards)." },
            { "improved", "Nameplates > Colors & Threat > Threat: the preview names the role of every sample (Tank / DPS / Healer) and says when a state shows the normal color because its own color is switched off." },
            { "new", "Nameplates > Auras > Texts: remaining time and stack count get a position (9 points on the icon) and X / Y offsets - also per custom tracking group with its own placement. Default stays: time in the center, stacks bottom right." },
            { "improved", "Frame Style moved into Global Settings > Unit / Party / Raid Frames (Health, Absorbs & Prediction, Bars & Fonts, Range & Dispel, Role Icons). Per category one switch per frame group decides whether it uses the global style or its own. The Unit Frames and Party & Raid pages point there. Nothing changes on your frames." },
            { "new", "Global Settings > Unit / Party / Raid Frames > Role Icons: \"Show role icons for\" - tank / healer / damage per group frame (party, raid, extra frames, co-tank) in one place." },
            { "new", "Unit Frames: live preview at the top of the options page like on the nameplates - the frame of the open tab (Player, Target, Target of Target, Focus, Focus Target, Pet, Boss, Arena) drawn with your current settings and sample data, updating with every change. Click any part (health, power, texts, icons, portrait, castbar, auras ...) to jump to its setting. Can be collapsed; costs nothing while the options are closed." },
            { "improved", "Nameplates / Unit Frames: no preview on the General tab (its settings apply to every plate / frame) - the preview shows up once a plate or frame tab is chosen." },
        },
    },
    {
        version = "5.34",
        date    = "2026-12-15",
        title   = "Readable language list",
        notes   = {
            { "fixed", "Global Settings > Language: Korean and Chinese showed only boxes in the list - they use Blizzard's font of that language now, and every language shows its English name too (e.g. \"Deutsch - German\")." },
            { "fixed", "Performance: the unit, group and nameplate health / power bars skip recoloring on every health and power tick again - this optimization was lost in the released builds, which always get the newest oUF. It now works on top of any oUF version." },
            { "fixed", "Memory: only the active language stays loaded after login (in some cases all translations stayed in memory for the whole session)." },
            { "new", "WoW Forever: average item level like on Retail - in the character window header (wide layout), in the inspect window header and in the player tooltip. Every equipped item except shirt and tabard counts (relic / ranged slot included, empty slots not), a two-handed weapon twice. The Item Level data text shows it too." },
            { "new", "WoW Forever: UI Styling > Inspect now styles the inspect window like the character sheet - flat window, side tabs, slots with item name, item level, enchant and gems next to them, item color backdrops, wide layout with the weapons in a row below the model, and the average item level in the header. The PvP and Guild pages get the window look, their content stays Blizzard's." },
        },
    },
    {
        version = "5.33",
        date    = "2026-12-15",
        title   = "Frame Style, Co-Tank frames, 4 new languages",
        notes   = {
            { "new", "Languages: Russian, Korean, Simplified Chinese and Traditional Chinese (Global Settings > Language, or automatically with your game language). Korean and Chinese texts use Blizzard's font for those letters, on Russian the Gotham font is replaced by Gravity (it has no Cyrillic letters)." },
            { "new", "Fonts: \"Gravity Vixar\" added to the font lists." },
            { "improved", "Global Settings > Colors: the role colors (tank, healer, damage) can be changed there now - used by the GravityUI role icons and role letters set to \"Role colors\"." },
            { "new", "Frames & Bars > Frame Style: one place for the look of the Unit Frames and every Party & Raid frame group (party, raid, extra frames, co-tank, pets, targets, healable NPCs) - health colors (incl. gradient and background), absorbs & incoming heals, bar texture / smooth bars / frame font / default outline, out of range opacity, dispel highlight look with the debuff type colors, and the role icon look. Every category shows which frames use it; a frame group can switch on \"Use own style\" (in its options and in Edit Mode) and goes \"Back to global\" with one click. \"Reset module\" puts Unit Frames / Party & Raid back on the global style. Your current look is taken over unchanged: what most frames share becomes the global style, frames that differ keep their values as own style. \"Use Unit Frames health colors\" and \"Same look as Party & Raid\" are replaced by it; the debuff type colors moved here from Party & Raid > General." },
            { "new", "Party & Raid > Extra Frames > Co-Tank: a ready-made co-tank frame - your other tank(s) with their debuffs in an own movable group, only while you play a tank spec (all adjustable: show in raids / parties, main tanks, size, growth and wrap, your own frame first / last / sorted when \"Exclude self\" is off). Buff indicators can show on it too (Show on > Co-Tank frames). Off by default." },
            { "improved", "Party & Raid options: auras and buff indicators reorganized. Auras > Frame Auras has every frame group (Party, Raid, Extra Frames, Co-Tank, Healable NPCs, Pets) behind one selector, each with the same sections in the same order (debuffs, big debuffs, tiles & effects, buffs, private auras, buff indicators on these frames) - Extra Frames, Co-Tank and Pets get the full aura settings there. Buff indicators and buff filters have their own tab \"Buff Indicators\"; Missing Buffs stays under Auras. Only the places in the options changed - your settings stay as they are. Edit Mode right-click on a Party & Raid element opens its own tab." },
        },
    },
    {
        version = "5.32",
        date    = "2026-12-14",
        title   = "12.2 preparation",
        notes   = {
            { "improved", "Retail 12.2 (PTR): Cooldown Manager prepared - Blizzard's cooldown icons refuse addon access in instanced combat on 12.2, so GravityUI shows its own copies of them there (same look, cooldowns, charges, procs and tracked bars). Live 12.1 and WoW Forever are unchanged." },
            { "improved", "Retail 12.2 (PTR): the rest prepared as well - raid markers, damage meter bars, Mythic+ (enemy forces, kick tracker, targeted spells), castbar kick marker, resources, boss frames, action bars (cooldown desaturation, proc glows, pings), Skyriding, tooltips in combat and the guild bank skin follow the new 12.2 rules. Live 12.1 and WoW Forever are unchanged." },
        },
    },
    {
        version = "5.31",
        date    = "2026-12-14",
        title   = "Edit Mode: right-click opens the options",
        notes   = {
            { "new", "Edit Mode: right-click an element to open the options page of its module - right on the matching tab where there is one (e.g. Unit Frames > Player, Cooldown Manager > Resources). Left-click selects as before." },
            { "new", "Data Panels > Designed Bars: \"Match anchor width\" in Edit Mode works for designed bars too (like data panels) - e.g. a bar under the minimap takes the minimap's width." },
            { "improved", "Designed Bars > Teleports > Toys & items: toys this character cannot use (e.g. the other faction's beacon, engineering toys without Engineering) are hidden - \"Only usable toys\", on by default." },
            { "improved", "Buff indicators: \"Show in\" becomes \"Show on\" with one tick per frame group - Party frames, Raid frames, Extra Frames, Healable NPCs, Pets. Each indicator decides itself where it shows (e.g. Ebon Might only on Extra Frames); the list shows it in the summary (e.g. \"Party, Extra Frames\"). Extra Frames, Healable NPCs and Pets list the indicators with the same ticks; their old \"Buff indicators\" choices (like the raid frames / only the chosen ones / on / off) are gone - your current setup is taken over unchanged." },
            { "new", "Party & Raid > Auras > Party Buffs / Raid Buffs: \"Buff Indicators on These Frames\" - one switch per indicator shows and sets whether it runs on these frames." },
        },
    },
    {
        version = "5.30",
        date    = "2026-12-13",
        title   = "Fixes",
        notes   = {
            { "fixed", "UI Styling > World Map: long quest texts in the quest details no longer show through the rewards box while scrolling - the rewards box is opaque again (like Blizzard's art)." },
            { "fixed", "WoW Forever: Surnames > Castbar targets off: enemy casts still showed the target's surname on the castbars (e.g. nameplate \"Spell > Target\"), as Blizzard sends protected names - now casts at you show your name only, and casts at other players the name of the caster's target." },
            { "fixed", "Data Panels > Gold: WoW Forever and Retail list only their own characters (gold totals per client); WoW Forever has no WoW Token line any more, and leftovers of your Forever character from older versions are cleaned up." },
            { "improved", "UI Styling > World Map > Rewards after the text: the rewards of the quest details follow the end of the quest text and scroll with it (like the quest window), always in full - no text behind the rewards box any more. On by default, can be switched off." },
        },
    },
    {
        version = "5.29",
        date    = "2026-12-13",
        title   = "Surnames on castbars",
        notes   = {
            { "new", "WoW Forever: Surnames > Castbar targets - the target names on castbars (\"Spell > Target\" on unit frames and nameplates) show the surname only when switched on. Off by default: player targets show their name only, so the castbar text stays short." },
        },
    },
    {
        version = "5.28",
        date    = "2026-12-13",
        title   = "Localization",
        notes   = {
            { "new", "Global Settings > Theme > Language: the GravityUI options can now be shown in other languages - Automatic (game language), English, Deutsch, Français, Español, Italiano or Português (BR). A change needs a reload." },
            { "new", "Translations for German, French, Spanish (also used for Mexican Spanish clients), Italian and Brazilian Portuguese: options, dropdowns, tooltips and Edit Mode. Texts without a translation yet stay English; more languages (e.g. Simplified Chinese) can follow." },
            { "improved", "The community profile \"Cronix - DK\" is updated to Cronix' current Retail setup." },
        },
    },
    {
        version = "5.27",
        date    = "2026-12-13",
        title   = "Fixes",
        notes   = {
            { "fixed", "WoW Forever: Surnames in the damage meter: switched on, your own surname shows too; switched off, players show their name only (Blizzard's data already carries the surnames of others)." },
        },
    },
    {
        version = "5.26",
        date    = "2026-12-13",
        title   = "Targeted Spells, waypoint arrow, more Forever helpers",
        notes   = {
            { "new", "Mythic+ > Targeted Spells: every enemy cast in range as a bar list - spell, target (class color), remaining time, raid marker, interruptible / not interruptible colors, optional \"kick ready\" tint; filters \"only casts on me\" / \"only interruptible\", dungeons only by default. Off by default." },
            { "new", "Extras > Waypoint Arrow: /way x y [title], /way zone x y, /way clear set Blizzard's map pin (TomTom keeps /way when loaded); a movable arrow points to the tracked waypoint, quest or your corpse with distance and time, hidden on arrival and in instances. Off by default." },
            { "new", "Unit Frames > Castbar Texts: \"Spell > Target\" shows who the cast is aimed at (target in class color), per castbar, off by default." },
            { "fixed", "Buffs & Debuffs: duration texts that still turned Blizzard's yellow (long buffs with the smaller duration font) get the own color again - the color is re-applied after every font change, like in GravityUI v1." },
            { "fixed", "Options: pages with many tabs (e.g. Forever) no longer run past the window - the tabs wrap into a second row (like the sub-tabs)." },
            { "new", "Quality of Life > Bulk buy: Shift-click an item at a merchant opens an amount window (Max button, price preview) and buys beyond the stack limit. Off by default." },
            { "improved", "WoW Forever: the community profile \"Cronix - Forever\" is updated to Cronix' current setup." },
            { "new", "WoW Forever: six new extras in Utilities > Forever, each off by default: Uprank (a newly learned higher spell rank replaces the lower ranks on your action bars, out of combat, optional chat note; \"Swap automatically\" off: only a chat hint where to drag the new rank), Quest Rewards (marks the reward with the highest vendor value), Gathering Skill (herb / ore tooltips show the required skill, colored by skill-up chance), Map Fade (map fades while moving, own opacity for the dark background behind the big map), Quest Sparkles (the sparkle effect on lootable quest objects, kept through graphics presets) and Auto Companion (summons your companion pet again after death, loading screens or flights - never in combat, instances, mounted or stealthed)." },
        },
    },
    {
        version = "5.25",
        date    = "2026-12-12",
        title   = "Fixes",
        notes   = {
            { "fixed", "Buffs & Debuffs: some duration texts stayed Blizzard's yellow with an own duration color - durations Blizzard colors from hidden (secret) data were skipped; they get the own color now too." },
            { "new", "WoW Forever: Forever > Surnames > Damage meter - group members (and you) get their surname in the damage meter rows, tooltips and breakdown (switchable)." },
        },
    },
    {
        version = "5.24",
        date    = "2026-12-12",
        title   = "Edit Mode search",
        notes   = {
            { "new", "UI Styling > Loot Rolls > Style \"Compact bar\": slim strip with the item icon outside on the left (item level on it), name + BoE above a full-width timer in the item quality and small roll buttons in a row; height, background color, item level and BoE adjustable. The flat box stays the default." },
            { "new", "Edit Mode: the element list has a search field - type a few letters to find an element, Enter picks the first match. Long dropdowns everywhere (fonts, textures, ...) get the same search." },
            { "fixed", "WoW Forever: Surnames on party / raid frames were cut off by the frame's \"Max letters\" - the surname now follows the name after its format and letter limit." },
            { "fixed", "Swing Timer: the Edit Mode box counted the off-hand / ranged rows even without such a weapon (e.g. 30 px tall at a 10 px bar) - it now matches the rows your character actually shows." },
            { "improved", "WoW Forever: Forever > Threat removed - the game gives no reliable threat data there." },
            { "improved", "WoW Forever: GravityUI Standard and the community profile \"Cronix - Forever\" updated to Cronix' current setup." },
        },
    },
    {
        version = "5.23",
        date    = "2026-12-12",
        title   = "Forever module, Bonus Roll skin",
        notes   = {
            { "improved", "World Marks > Set Marks button: sits at Blizzard's ready check window now (below its countdown bar, no longer inside it) - side (below / above / left / right), distance and offset adjustable; without a window (the player who started the check) it keeps its Edit Mode position." },
            { "new", "UI Styling > Bonus Roll: the bonus roll window after a boss in the GravityUI look - flat window, flat timer bar, theme fonts (roll / pass buttons stay Blizzard's and keep working: no own frames above them)." },
            { "new", "WoW Forever: new module Utilities > Forever (only loaded on WoW Forever) with three extras, each off by default: Threat (movable bar with your threat on the target, optional group list like a small threat meter), Mana Cost (the cost of the spell you are casting is marked on the player power bar) and Pet Happiness (hunter pet happiness icon on the pet frame or as its own element, with tooltip)." },
            { "new", "WoW Forever: Forever > Surnames shows the surname of players after their name (\"Name Surname\") on nameplates, unit frames (player, target, focus, ...), party frames and raid frames - each switchable, off by default." },
            { "improved", "WoW Forever: the GravityUI Standard (Fresh start in the setup wizard, Reset module) and the community profile \"Cronix - Forever\" use Cronix' current WoW Forever setup." },
        },
    },
    {
        version = "5.22",
        date    = "2026-12-12",
        title   = "RCLootCouncil skin",
        notes   = {
            { "new", "UI Styling > RCLootCouncil: its windows in the GravityUI look - flat windows with the accent line, flat title tab in the theme font, flat buttons, tables with a flat background and a slim scroll bar (on by default when RCLootCouncil is loaded). RCLootCouncil's own skin setting stays and comes back when turned off." },
            { "fixed", "Lua error \"attempt to compare local 'r2' (a secret number value)\" (Theme.lua) shortly after a fresh login - texts whose color comes from hidden data are left alone by the login text refresh." },
            { "improved", "Performance (combat): unit frame texts check the unit before visibility, unit frame health / all power bars no longer repaint their color on every value tick, nameplates redraw the highlight only on the plates whose target / focus / mouseover state changed, the class resource on the target plate ignores energy / mana ticks, action bar key texts are cached, the assisted-combat slot no longer triggers full glow / key rescans when its spell stays the same, charge counts are counted once per frame, Grimoire of Sacrifice checks, GCD bar, raid warning and swing timer do less per event." },
            { "improved", "Performance (idle): click casting rebuilds its bindings once per burst (looting, spell updates), group roster changes reuse one pending pass, Secondary Stats only rewrites rows whose values changed, the mobility tracker stays asleep out of combat with \"Only in combat\"." },
            { "improved", "Performance (background): CVar changes by Blizzard / other addons and combat logging checks no longer trigger settings refreshes while no settings window is open, the travel bar skips bag scans without a hearthstone / teleport button, Buff Reminder counts consumables without per-item overhead, the kick tracker matches nameplate units from a cache, delve bounty maps are recognized once per item, minimap texts pause while the minimap is hidden, widget bar skins and the release protection text create no garbage per update." },
        },
    },
    {
        version = "5.21",
        date    = "2026-12-11",
        title   = "Kick Tracker colors",
        notes   = {
            { "new", "Damage Meter > player breakdown: new tab \"Targets\" - your damage per enemy (enemies of the same name merged, e.g. \"Add x12\"), with a Boss / Adds split in the summary (skull = encounter boss) and the spells you used on the selected target. Listed after combat (the values are secret during combat)." },
            { "fixed", "Damage Meter > Enemy Damage Taken: the attackers of an enemy (click / tooltip) showed 0 for everyone, and the top targets of a player stayed empty - the attacker's damage is read from the right field now (per second from the segment duration); enemies with a hidden GUID are looked up too." },
            { "new", "Mythic+ > Kick Tracker > Bars: bar color (class color as before, accent color or a custom color), border color, and colors for the name and the countdown (white as before, class color or custom). The darkened background follows the bar color." },
            { "fixed", "Buffs & Debuffs: after a fresh login some durations of Blizzard's buff icons turned yellow again despite an own duration color (the login text refresh of 5.20 brought back the font's own color) - colors are kept now and the buttons are styled once more after the login." },
        },
    },
    {
        version = "5.20",
        date    = "2026-12-11",
        title   = "Fix",
        notes   = {
            { "fixed", "Fresh login (game start): texts that were set while the font was still loading stayed empty until they changed - e.g. Custom Panels (durability, gold, time ...), unit frame texts and the World Marks buttons. They are set again shortly after the login; /reload was not affected." },
        },
    },
    {
        version = "5.19",
        date    = "2026-12-11",
        title   = "Extra Frames: auras, favorites, offline",
        notes   = {
            { "new", "Extra Frames > Auras (also in Edit Mode): buff indicators all / only the chosen ones / off, debuffs, big debuffs, private auras and buff icons switchable - e.g. only your Ebon Might on the extra frames. Chosen indicators show there even while switched off (off = not on the party / raid frames); the new \"Show in\" option \"Only where chosen (Extra Frames)\" does the same for switched-on ones." },
            { "new", "Extra Frames: \"Hide offline players\" - offline members get no extra frame (chosen players and automatic roles; changes during combat apply after the fight)." },
            { "new", "Extra Frames: favorites - a star on every chosen player. With \"Remove players who leave the group\" (off by default) players without a star leave the list once they left your group or raid; favorites always stay." },
        },
    },
    {
        version = "5.18",
        date    = "2026-12-11",
        title   = "Extra Frames like Spotlights",
        notes   = {
            { "new", "Party & Raid > Extra Frames: automatic roles - tanks, healers and / or damage dealers (e.g. every Prescience / Ebon Might target), sorted tanks > healers > damage; follow role changes in combat." },
            { "new", "Extra Frames: show only for chosen specializations (e.g. only as Augmentation; none switched on = every spec)." },
            { "new", "Extra Frames: the chosen players as a list with Up / Down / Remove and \"Add new column\" breaks - the players after a break get their own column (up to 4 blocks)." },
            { "new", "/gui ef adds your target to the Extra Frames or removes it (handy as a macro; applies after combat when used in combat)." },
            { "improved", "Options: the Edit Mode button sits fixed below the search and stays in view while the page list scrolls." },
        },
    },
    {
        version = "5.17",
        date    = "2026-12-11",
        title   = "Designed Bars & Setup",
        notes   = {
            { "new", "Data Panels > Designed Bars: ready-made info bars in the GravityUI look (off by default). As many as you like - e.g. a top and a bottom bar or a few small ones (overview with one card per bar, templates for new bars). Full screen width or your own width, modules left / center / right with their own icons, accent hover with an underline, big clock in the middle. Background, accent line, icon and value colors, font, spacing, dividers and visibility can be set." },
            { "new", "Designed Bar modules: every data text plus the game menu (Blizzard's micro buttons; hides Blizzard's micro menu while it is on the bar), the hearthstone (left click uses it, right click picks the stone - hearthstone toys too, or a random toy) and a teleport list with categories: current season dungeons, older dungeons per expansion, hearthstones, raids, class and race spells, toys and items (hover a category to unfold it; every category can be switched off)." },
            { "new", "Designed Bars: icons can be switched off for a whole bar (\"Show icons\") or per module (Icon switch in the module list) - text only where you want it. Labels in front of the values like on the panels (\"Friends: 4\"), per bar or per module (Style button: icon, label, value color). Warning colors (FPS, latency ...) can be switched off per bar, own label color per bar; \"Like Data Panels (Style)\" shows where a bar takes over the panel look." },
            { "new", "Designed Bars > Visibility: \"Lock in combat\" (per bar) - clicks on the bar do nothing in combat (no game menu, hearthstone or teleport by accident)." },
            { "new", "Extras > Secondary Stats: your stats as text in a movable window like the character sheet (crit, haste, mastery, versatility, leech, avoidance, speed; for tanks dodge, parry, block, armor). Rows, rating / percent, bars, stat colors, fonts, background, border and visibility can be set (below the action bars by default)." },
            { "new", "Edit Mode: every element has a Layer section on its Position tab - frame strata (Background / Low / Medium / High / Dialog) and frame level, e.g. to put a window below or above the action bars. Element default keeps the element's own layer." },
            { "new", "Options: search box for the current module in the page header (stays at the top while the page scrolls) - lists the matching settings of this module across all its tabs, click or Enter jumps there. The search at the top left still searches everything." },
            { "new", "Mythic+ > Group Finder: leader rating and best key on every Premade Groups dungeon row, sorting by the leader's own rating (shown at the top right of the row); for your own Mythic+ listing the applicants' best key, sorting by rating, finished applications hidden, note icon and a red row for roles already taken. With Raider.IO installed also the main's rating (\"Main\", info only - not used for sorting). Option changes apply to the visible rows right away; the new sort order follows with the next refresh." },
            { "new", "Unit Frames > Auras (player, target, focus, boss ...): \"Icons per row\" - e.g. 3 debuffs in the first row, from the 4th on a second row; beside the frame the rows grow down or up (\"Rows grow\"). 0 = automatic as before." },
            { "fixed", "Edit Mode: the options window (e.g. opened with \"Options\" in the elements list) is no longer covered by the element boxes." },
            { "fixed", "Party frames with \"Your own frame: Hide myself\": the Edit Mode box (and centering) counts 4 frames instead of 5." },
            { "new", "Unit Frames: Arena enemy frames (Retail, off by default) - like the boss frames with castbar, debuffs, spec / class icon, arena preparation (spec before the gates open) and a PvP trinket icon where the game provides it. Own Edit Mode element and options tab." },
            { "new", "Unit Frames: Focus Target frame (off by default), styled like Target of Target, own Edit Mode element and options tab." },
            { "fixed", "Flight Timer learns reliably: flights also count when the game does not tell the taxi state (the takeoff / landing events decide), the start node is found on the new flight map too. /gui flight (or \"Show status\") tells whether the last flight was stored and why not." },
            { "improved", "Flight Timer in the boss timer look: dark box with the destination left and the time right, a thin bar along the bottom that drains with the time left, gryphon / wyvern icon (can be switched off). Style (thin bar or full bar behind the texts) and bar height adjustable; height 26 (the old default heights are moved over once)." },
            { "new", "Homepage link www.gravity-guild.eu: globe button next to Discord in the options footer, on the Info overview and in Getting Started." },
            { "new", "Unit Frames > Copy settings lists the Boss and Arena frames too (as source and target)." },
            { "improved", "Info > Getting Started: \"Quick setup\" step (opens /gui setup). Edit Mode: resetting an element asks first; tooltips for Center X / Center Y / Reset." },
            { "fixed", "Close buttons (X) of styled windows (e.g. the AddOn list) react on the whole button again - bigger click area, above the title bar." },
            { "new", "Edit Mode elements list: elements that are switched off stay in the list and can be turned on there (\"Enable\") - Low Mana Warning, Ready Check Consumables, Raid Status, Healer Mana, Bloodlust / Battle Res, M+ Timer / Keys / Kick Tracker / Teleport Reminder, World Marks bar / marks / break timer, Mobility / Free Movement / Rotation Helper / Aura Timers, GCD / Totems / Swing Timer, Damage Meter timer and spell history, Combat Alerts, Extras, party / raid extra frames, castbars, action bars, icon catcher, durability warning." },
            { "new", "Setup for new installs: UI scale (GravityUI layout / razor-sharp / game scale), accent color, how to start (Fresh start with GravityUI Standard, plain defaults or a community profile) and which modules to use (recommended ones on), then one reload. Existing GravityUI users don't get it; anyone can open it with /gui setup." },
            { "new", "GravityUI Standard: the shipped setup. \"Reset module\" now offers GravityUI Standard (settings, on / off and positions), your own starting point or the plain defaults - always with a backup first. Profiles > Reset to GravityUI Standard for the whole profile." },
            { "new", "Profiles & Sharing > Starting Point: save your profile as it is now and go back to it later - the whole profile, or single modules with \"Reset module\"." },
            { "new", "Tooltip: anchor above, below, left or right of the Damage Meter (gap and alignment adjustable; falls back to the tooltip position while the meter is hidden)." },
            { "new", "Low Mana Warning is an Edit Mode element now (your previous offset is kept)." },
            { "improved", "Sliders where 0 means automatic / no limit show \"Auto\" / \"No limit\". Nameplate max distance follows the game's limit (60 yd, WoW Forever 45). UI scale preset renamed to \"GravityUI layout (0.64)\"." },
            { "fixed", "Performance: stance text, chat tab widths, world marks timer while hidden, data panel texts while every panel showing them is hidden, action bar extras." },
            { "fixed", "Nameplates: clickable area bigger by default (the wider enemy bar + 20, height with castbar room, bar and the name above it - before 170 x 40). The size is put back when the game sets its own (e.g. on the first login when nameplate settings get written). New on Advanced > Clickable Area: \"Show clickable area\" tints the area of every plate."  },
            { "fixed", "Performance on boss pulls: the Damage Meter starts one new fight when ENCOUNTER_START and combat start come together (was two) and redraws one frame later instead of inside the busy pull frame; the same after combat ends. Nameplates update their states on combat start a moment later too." },
            { "fixed", "Performance: the Designed Bar teleport list is only rebuilt on bag changes when a teleport item or the hearthstone came or went (not on every loot / consumable); Secondary Stats builds its number formats once and caches the spec." },
            { "fixed", "Performance (less work in combat and while questing): Quest Tracker only restyles the tracker part that changed and skips styling that is already in place (throttled in combat); Bloodlust / Battle Res read and repaint only on real changes and no longer restyle on boss pulls; the pet alert no longer re-evaluates on every pet health change; tooltips are styled once per show; Cooldown Manager GCD bars, rotation helper, movement and resource bars, and the cursor ring GCD do far fewer updates; M+ key checks and the Buff Reminder cursor icon are lighter." },
            { "fixed", "Combat start: \"hide role / leader icons in combat\" (party / raid), \"Minimap: out of combat only\" and the Secondary Stats combat opacity now apply right at the pull (the game reports the lockdown a moment later)." },
        },
    },
    {
        version = "5.16",
        date    = "2026-12-09",
        title   = "Fixes",
        notes   = {
            { "fixed", "Quest tracker: Lua error \"Cannot set tex coords when texture has mask\" on bonus objective progress bars with a round reward icon." },
            { "fixed", "Lua error \"Attempt to access forbidden object\" (Pixel.lua) when hovering some widgets with an item tooltip in instances." },
            { "improved", "Buff Reminder > Ready Check: the consumables bar closes together with Blizzard's ready check window once you answered (new option \"Hide once you answered\", on by default)." },
            { "fixed", "Buff Reminder > Ready Check: time left and bag count no longer overlap (\"5149\") - with the time inside the icon the count sits top left." },
            { "improved", "Nameplates > Absorbs: new \"Shield display\" - whole shield (measured against the max health; what does not fit into the missing health is drawn back over the health from its edge, so it shrinks with every hit until it breaks) or as before only in the missing health. Default on nameplates: whole shield." },
            { "fixed", "Nameplates: shields did not update while they were being hit (only with the next health change) - the bar now follows every absorb change." },
        },
    },
    {
        version = "5.15",
        date    = "2026-12-09",
        title   = "Fixes",
        notes   = {
            { "fixed", "Bags: items from the guild bank (and other item sources) can be dropped on the \"Free Slots\" tile; a tile whose slot was just filled uses the next free slot." },
        },
    },
    {
        version = "5.14",
        date    = "2026-12-09",
        title   = "Maintenance",
        notes   = {
            { "improved", "Internal: libraries in the same state as in the released package (no changes in game)." },
        },
    },
    {
        version = "5.13",
        date    = "2026-12-09",
        title   = "Import window and undo",
        notes   = {
            { "new", "New import window for every string and community profile: everything or only some modules (settings, on / off and frame positions), into your current profile or a new profile with its own name. Single-module exports now carry their frame positions and on / off state too." },
            { "new", "\"Undo last import\" on Import / Export: an overwritten profile comes back from its backup, a profile the import created is removed and your previous profile is active again. Every import now makes a backup first." },
            { "improved", "Profile backups: the last 5 are kept (was 10) - smaller saved variables." },
            { "improved", "Profiles & Sharing > Characters: the \"never played\" cleanup button is gone - \"Not played for 3 months\" covers those characters too." },
            { "improved", "Community profile \"Cronix - DK\": updated profile and Blizzard Edit Mode layout." },
        },
    },
    {
        version = "5.12",
        date    = "2026-12-09",
        title   = "Character list cleanup",
        notes   = {
            { "improved", "Profiles & Sharing > Characters: every character shows when you last played it, and the list can be cleaned up in one go - characters not played for 3 months, never played with GravityUI 2, or all except this character and the main (profiles are kept)." },
            { "improved", "Loads on the 12.2 test realm (PTR). Adjustments for 12.2 follow once Blizzard's changes there are final." },
        },
    },
    {
        version = "5.11",
        date    = "2026-12-08",
        title   = "Fixes",
        notes   = {
            { "improved", "Unit frames: the debuff type highlight (e.g. bleed) looks like on the party frames by default - overlay, opacity and border come from Party & Raid (Unit Frames > Auras > \"Same look as Party & Raid\")." },
            { "fixed", "Proc glows on action bars, Cooldown Manager and Buff Reminder: some buttons showed a thick, static yellow frame instead of the animated glow." },
            { "fixed", "Right-click menus of NPCs in instances looked greyed out / half transparent (especially after a player menu)." },
            { "fixed", "Unit frame status texts: Lua errors in instances (AFK / DND are secret there)." },
            { "fixed", "Buffs & Debuffs: long durations like \"28 h\" stayed yellow with a custom duration color." },
            { "new", "Nameplates > Advanced: \"NPC names\" - show the names of all NPCs, also on the game's own friendly plates in dungeons and raids (otherwise only on target / mouseover)." },
        },
    },
    {
        version = "5.10",
        date    = "2026-12-08",
        title   = "Boss frames and buff indicators",
        notes   = {
            { "new", "Unit Frames > Boss: boss1-5 built like Target / Focus - castbar below every frame, your debuffs on the left, the boss's buffs on the right, texts, icons, copy settings, own mover and Edit Mode test frames. On by default, replaces Blizzard's boss frames." },
            { "improved", "Party & Raid reorganized: Portrait and Party Targets on the Party tab, Portrait and Group Label on the Raid tab, new tab Extra Frames (Pets, Healable NPCs, Extra Frames). The old boss frames are now \"Healable NPCs\" (friendly encounter NPCs with click casting and buff indicators, own mover, off by default; frames that showed all boss units are turned off once); buff indicators no longer show on party targets." },
            { "improved", "Party & Raid > Auras > Buff Indicators reworked: preview switches on the page (the indicator you edit shows on every preview frame with an accent outline), indicators as cards, your class's buffs as clickable icons, three clear steps (which buffs / look / when active) and \"Quick setup\" for your current specialization." },
            { "fixed", "Options: scrollbars could often not be grabbed (rows covered them); wider grab area, click on the bar jumps there." },
            { "fixed", "AFK screen: minimap icons no longer float on the screen." },
            { "improved", "Community profile Cronix - DK updated." },
        },
    },
    {
        version = "5.09",
        date    = "2026-12-07",
        title   = "Faster options search",
        notes   = {
            { "improved", "Options search: no more freeze of several seconds on the first search (pages are indexed in the background), the search field clears after picking a result and when the window closes." },
        },
    },
    {
        version = "5.08",
        date    = "2026-12-07",
        title   = "WoW Forever: full UI",
        notes   = {
            { "improved", "WoW Forever: Action Bars, Bags, Cooldown Manager and Buff Reminder are now on by default like on Retail - no more /gui forever opt-in. Modules you turned off yourself stay off." },
            { "new", "Cooldown Manager > Resources > Swing Timer (WoW Forever): main hand, off hand and ranged bars (Auto Shot, wands) from the game's own swing timer - own mover, dims out of range, can hide Blizzard's swing timer. Not shown on Retail (no swing data for addons there)." },
        },
    },
    {
        version = "5.07",
        date    = "2026-12-07",
        title   = "BigWigs bar style",
        notes   = {
            { "new", "UI Styling: \"GravityUI\" bar style for BigWigs (/bw > Bars > Style) - flat bars in the accent color, pixel borders, cropped icons; abilities with their own color in BigWigs keep it." },
            { "improved", "Community profile Cronix - DK updated (GravityUI and BigWigs strings - the BigWigs part uses the new bar style)." },
        },
    },
    {
        version = "5.05",
        date    = "2026-12-07",
        title   = "Cleanup",
        notes   = {
            { "improved", "Quest Tracker: one place for the hide rules (Quest Tracker > Visibility) and one switch for Mythic+ instead of two. Quality of Life > Autohide links there while the Quest Tracker module is on." },
            { "fixed", "Talking head: leftover Blizzard art (portrait ring, strip on the right) hidden." },
            { "improved", "Options: settings that only matter while another one is on are greyed out, values show their unit (%, px, s), opacity and scale in percent, consistent names and many new tooltips on every page." },
            { "new", "Options: \"Reset module\" button on every module page, one shared \"module is turned off\" banner with an Enable button, modules sorted A-Z in each category." },
            { "improved", "Options: every destructive button asks first (theme / color resets, delete, clear lists)." },
            { "fixed", "Quality of Life \"Sell junk\" now sells the Bags junk list (marked items, unmarked greys kept) while the Bags module is on." },
            { "fixed", "Friendly nameplates: Quality of Life and Nameplates no longer fight over the setting (new \"Hidden\" choice in Nameplates > Advanced)." },
            { "fixed", "Nameplates: the Clickable Area settings are applied again." },
            { "improved", "Class resource shown twice (Unit Frames and Resources): hint and one-click switch on both pages; \"Cast on key down\" lives in Global Settings > Combat." },
            { "improved", "Clock formats (Minimap, Data Panels, AFK screen) can follow the game's 12/24h setting; no chat whisper sound while the AFK screen is shown; pet warnings no longer duplicate Buff Reminder's passive pet warning." },
            { "improved", "Performance: raid frames, unit frame texts, action bars, Cooldown Manager, Aura Timers, Buff Reminder, chat, nameplates (interrupt marker, execute color), Mythic+ timer, damage meter and data texts do far less work per event and per frame - smoother raids and Mythic+, less idle CPU." },
            { "improved", "No hitch after combat: queued work is spread over a few frames, after-combat inspects and scans are staggered." },
            { "fixed", "Buffs & Debuffs: long auras (e.g. \"2 d\") no longer keep Blizzard's gold duration color with \"Own colors\"." },
            { "new", "Unit Frames: \"Status in health texts\" (General) - with a Status text on the frame, health texts show 0 | 0% instead of a second \"Dead\"." },
            { "new", "Nameplates: test mode - sample auras (every row and tracking group) and a looping sample cast on every visible nameplate. Switch on the Castbar and Auras tabs or with /gui nptest." },
        },
    },
    {
        version = "5.04",
        date    = "2026-12-07",
        title   = "Fixes",
        notes   = {
            { "fixed", "Micro menu: buttons with a blue notification badge can be clicked again." },
            { "fixed", "Achievements: progress bars in a darkened accent color with white text, titles and values centered in the bar." },
            { "improved", "Reputation: bar colors darkened - standing colors stay, just less glaring." },
            { "fixed", "Character window: the class-colored name only on the character tab - Reputation and Currency titles stay white." },
        },
    },
    {
        version = "5.03",
        date    = "2026-12-07",
        title   = "Import from your current UI",
        notes   = {
            { "fixed", "Settings of your current UI suite (action bars incl. positions, unit frames, cooldowns, nameplates ...) can now be imported without GravityUI 1.x data. The welcome window offers it once more on the next login; any time with /gui migrate." },
            { "improved", "Edit Mode snapping works live while dragging, with guide lines: edges and centers of other elements, screen edges and center, and the grid while it is shown. Hold Shift to place freely." },
            { "improved", "Smoother login: the bag window is prepared over several frames instead of all at once." },
        },
    },
    {
        version = "5.01",
        date    = "2026-12-07",
        title   = "GravityUI 2.0 - a complete rewrite",
        notes   = {
            { "new", "Completely rebuilt interface: unit frames, party & raid, action bars, nameplates, Cooldown Manager, damage meter, minimap, chat, tooltip, bags and 20+ more modules - one look, one place for every setting." },
            { "new", "One Edit Mode for everything: move and configure every element in place, search all elements, enable optional ones (alerts, banners, widgets, prey bar ...) and hide what you don't need while editing." },
            { "new", "Theme: accent color presets or any custom color, class colors, fonts, textures and shadows - applied live to every module." },
            { "new", "Profiles per character and specialization, import / export strings and Community Profiles with screenshots and optional Edit Mode, BigWigs and Northern Sky Raid Tools setups." },
            { "new", "UI Styling: Blizzard windows, popups, menus, Game Menu, character sheet, talking head, alerts and loot in the GravityUI look; movable and scalable Blizzard elements." },
            { "new", "Absorbs, heal absorbs, max health reduction and dispel highlight with the same options on unit frames, party & raid and nameplates." },
            { "new", "Performance Monitor: see live what every module costs - also in raids and dungeons." },
            { "new", "Extras: Flight Timer (remaining flight time from the first flight), Quick Salvage and Liquid Luster." },
            { "new", "WoW Forever support: most modules work with the same look; Action Bars, Bags, Cooldown Manager and Buff Reminder as opt-in (/gui forever)." },
            { "improved", "Lightweight by design: event driven, no idle timers, pooled and prewarmed nameplates." },
            { "improved", "Your GravityUI 1.x settings are taken over automatically on the first start." },
        },
    },
}

-- how many entries the Info page lists (older ones are not shown)
CL.MAX_SHOWN = 10

function CL:Latest()
    return self.entries[1]
end

-- Key that decides whether the Info page counts as "new" for this install
function CL:CurrentKey()
    local v = GUI.version
    if v and v ~= "" and v ~= "dev" then return v end
    local e = self.entries[1]
    return "dev:" .. (e and e.version or "?")
end

-- { new = n, improved = n, fixed = n }
function CL:Counts(entry)
    local out = { new = 0, improved = 0, fixed = 0 }
    for _, n in ipairs(entry and entry.notes or {}) do
        out[n[1]] = (out[n[1]] or 0) + 1
    end
    return out
end
