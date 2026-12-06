-------------------------------------------------------------------------------
-- GravityUI v2 - Changelog
-- Shown on the Info page of the options (Options\Pages\Info.lua).
--
-- Newest entry first. Every entry:
--   version = "2.0.0-alpha.2", date = "YYYY-MM-DD", title = "short headline",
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
        version = "2.0.0-alpha.2",
        date    = "2026-12-06",
        title   = "UI Styling, Damage Meter breakdown and a lot of polish",
        notes   = {
            { "new", "Info page in the options: patch notes, a getting-started guide with direct links and an overview of every module." },
            { "new", "UI Styling: themed Blizzard windows, popups, menus, Game Menu and chat bubbles - from the character sheet to talents, collections, the Auction House and the world map." },
            { "new", "Damage Meter: player breakdown window with a sortable spell list, details pane and quick player, segment and metric switching." },
            { "new", "Chat: modern tabs, restyled chat box and input, timestamps, clickable links, copy chat, short channel names, class colors and idle fade." },
            { "new", "Tooltip: anchor modes, target of target, item level, Mythic+ rating, health text and IDs." },
            { "new", "Group Trackers (healer mana, battle res, Bloodlust), Combat Alerts, Sound Alerts, AFK Screen, Mail, Cursor & Crosshair and Frame Mover." },
            { "new", "Own GravityUI role icons (shield, cross, sword) - colorable and used by Unit Frames and Party & Raid." },
            { "new", "/gui2 import <module> for every module: bring over the settings of single modules from the previous GravityUI version - every import can be undone." },
            { "improved", "Cooldown Manager keybinds: macros, trinket macros (/use 13) and direct action buttons are resolved reliably." },
            { "improved", "Party & Raid: previews stay attached to the visible frames, with captions and dimmed previews for disabled features." },
            { "improved", "Aura durations use a compact number format (9, 2m) on Nameplates, Unit Frames and Party & Raid." },
            { "improved", "Unit Frames and Party & Raid share the same health color modes." },
            { "improved", "Edit Mode: element tabs wrap into rows and the show filter also hides previews." },
            { "improved", "Data Panels: gold display options and styled guild / friends lists." },
            { "improved", "All statusbar textures of the previous GravityUI version are available under their old names." },
            { "fixed", "Game client crash when disabling the Chat module." },
            { "fixed", "Action Bars: tooltips for pet and stance buttons." },
            { "fixed", "Raid Status window closes reliably after leaving Edit Mode." },
            { "fixed", "Quality of Life: no more errors from aura updates during combat." },
            { "fixed", "Mythic+ teleport reminder button works again." },
        },
    },
    {
        version = "2.0.0-alpha.1",
        date    = "2026-12-06",
        title   = "The complete interface, rebuilt",
        notes   = {
            { "new", "Rebuilt core: modules, profiles, a theme with live accent color, pixel-perfect borders and UI scale." },
            { "new", "Edit Mode for every element: drag, snap, anchor to other frames, exact offsets and show filter presets." },
            { "new", "Unit Frames (player, target, target of target, focus) with castbars and per-text font overrides." },
            { "new", "Action Bars 1-10 with pet and stance bar, extra action button and micro menu." },
            { "new", "Cooldown Manager: icon groups, aura timers, class resources, custom and tracked bars, rotation assist and mobility." },
            { "new", "Nameplates, Party & Raid frames (auras, click casting, boss frames), Minimap with Icon Catcher, Data Panels and Quest Tracker." },
            { "new", "Mythic+ timer, kick tracker and teleports, World Marks, Buff Reminder with raid status, Guild Tools, Alt Manager, Skyriding and Quality of Life." },
            { "new", "Own color picker (hex, RGB, alpha, saved colors) - optionally for every addon." },
            { "new", "First-start welcome with import of your previous GravityUI settings." },
            { "new", "Options window with categories, settings search and a Discord link." },
            { "improved", "Global Settings: UI scale, performance presets, combat and buff / debuff settings." },
            { "improved", "Cooldown numbers scale with icons and buttons." },
            { "fixed", "Castbars: interrupted / failed casts no longer freeze the remaining time." },
            { "fixed", "Nameplates are active right after /reload." },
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
