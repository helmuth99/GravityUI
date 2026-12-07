-------------------------------------------------------------------------------
-- GravityUI - Options: Quality of Life (General + Autohide)
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local Q = GUI:GetModule("QualityOfLife")
local DB = Q.DB

local function P() return DB() end
local function A() return DB().autohide end
local function TR() return DB().autohide.tracker end
local function TC() return DB().transformCats end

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

-- toggle bound to tbl()[key]; re-applies the given feature(s) after a change
-- (WoW Forever: rows of features without content there are left out)
local function Toggle(S, label, tbl, key, feature, tip, dep)
    if GUI.isForever and Q.FOREVER_HIDE and Q.FOREVER_HIDE[key] then return nil end
    local t = S:Toggle(label,
        function() return tbl()[key] end,
        function(v) Q:Set(tbl(), key, v and true or false, feature) end,
        tip)
    if dep then Dep(t, dep) end
    return t
end

local function Dropdown(S, label, items, tbl, key, feature, tip, dep)
    local d = S:Dropdown(label, items,
        function() return tbl()[key] end,
        function(v) Q:Set(tbl(), key, v, feature) end,
        tip)
    if dep then Dep(d, dep) end
    return d
end

local function Slider(S, label, minV, maxV, step, tbl, key, feature, tip, fmt, dep, after)
    local s = S:Slider(label, minV, maxV, step,
        function() return tbl()[key] end,
        function(v)
            Q:Set(tbl(), key, v, feature)
            if after then after() end
        end,
        tip, fmt)
    if dep then Dep(s, dep) end
    return s
end

local function Edit(S, label, tbl, key, feature, tip, dep)
    local e = S:Edit(label,
        function() return tbl()[key] or "" end,
        function(v) Q:Set(tbl(), key, GUI.Utils.Trim(v or ""), feature) end,
        false, tip)
    if dep then Dep(e, dep) end
    return e
end

local function Note(L, text)
    local S = L:Section("Notes")
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

local function Is(tbl, key) return function() return tbl()[key] end end

-------------------------------------------------------------------------------
-- Prey hunt bar: options page section + Edit Mode element "Prey Hunt Bar"
-- (same builder, so both edit the same values)
-------------------------------------------------------------------------------
local PREY_POSITIONS = {
    { value = "widget", text = "Below Blizzard's prey widget" },
    { value = "own",    text = "Own position (Edit Mode)" },
}
local PREY_COLORS = {
    { value = "accent", text = "Accent color" },
    { value = "custom", text = "Custom color" },
}

local function PS() return DB().preyBarStyle end
local function PreyOn() return P().preyBar end
local function PreyGet(k) return function() return PS()[k] end end
local function PreySet(k) return function(v) PS()[k] = v; Q:RefreshPreyBar() end end

local function PreySection(L)
    local S = L:Section("Prey Hunt Bar")
    Dep(S:Dropdown("Position", PREY_POSITIONS, PreyGet("position"), PreySet("position"),
        "Below the widget: follows Blizzard's prey widget and only shows together with it. Own position: placed in Edit Mode (\"Prey Hunt Bar\") and shown whenever a hunt is active."), PreyOn)
    Dep(S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end, nil,
        "Shows a preview of the bar, also without an active hunt."), PreyOn)
    Dep(S:Slider("Width", 60, 400, 1, PreyGet("width"), PreySet("width")), PreyOn)
    Dep(S:Slider("Height", 6, 40, 1, PreyGet("height"), PreySet("height")), PreyOn)
    Dep(S:Toggle("Show title", function() return PS().title ~= false end,
        function(v) PS().title = v and true or false; Q:RefreshPreyBar() end, "The name of the hunt above the bar."), PreyOn)
    Dep(S:Slider("Text size", 6, 24, 1, PreyGet("size"), PreySet("size"), "Percent text; the title is one point larger."), PreyOn)
    Dep(S:Dropdown("Font", function() return GUI.Theme:FontOverrideItems() end, PreyGet("font"), PreySet("font"),
        "Global font = the theme font."), PreyOn)
    Dep(S:Dropdown("Outline", GUI.Theme.OUTLINE_OVERRIDE_ITEMS, PreyGet("outline"), PreySet("outline")), PreyOn)
    Dep(S:Dropdown("Bar color", PREY_COLORS, PreyGet("color"), PreySet("color")), PreyOn)
    Dep(S:Color("Custom color", function()
        local c = PS().customColor or { 0.85, 0.15, 0.15, 1 }
        return c[1], c[2], c[3], c[4] or 1
    end, function(r, g, b, a) PS().customColor = { r, g, b, a or 1 }; Q:RefreshPreyBar() end, true,
        "Used when the bar color is \"Custom color\"."), function() return PreyOn() and PS().color == "custom" end)
end

function Q.PreyEditTabs()
    return {
        { key = "bar", label = "Bar", build = function(content, width)
            local L = W:Layout(content, width)
            PreySection(L)
            return L
        end },
    }
end

-------------------------------------------------------------------------------
-- General
-------------------------------------------------------------------------------
local REPAIR_ITEMS = {
    { value = "off",      text = "Off" },
    { value = "personal", text = "Own gold" },
    { value = "guild",    text = "Guild bank first" },
}
local INVITE_ITEMS = {
    { value = "off",     text = "Off" },
    { value = "all",     text = "Everyone" },
    { value = "friends", text = "Friends" },
    { value = "guild",   text = "Guild members" },
    { value = "both",    text = "Friends & guild" },
}

local function BuildGeneral(content, width)
    local L = W:Layout(content, width)
    local S

    S = L:Section("Looting & Containers")
    Toggle(S, "Auto open containers", P, "openContainers", "openContainers",
        "Opens bags, caches and parcels. Pauses in combat and at merchants, mailboxes, banks and the auction house.")
    Toggle(S, "Fast auto loot", P, "fastLoot", "fastLoot",
        "Takes all loot at once. Hold your auto-loot key (Shift) to see the loot window.")
    Toggle(S, "Skip warbound containers", P, "openExcludeWarbound", "openContainers",
        "Keeps warbound containers closed so another character can open them.", Is(P, "openContainers"))
    Toggle(S, "Bonus roll confirmation", P, "bonusRollConfirm", "bonusRollConfirm",
        "Asks before a bonus roll is used and shows your loot specialization. Skipped in combat.")
    Toggle(S, "Keep capped Artisan payouts", P, "openHoldCappedPayouts", "openContainers",
        "Leaves Artisan payouts closed while their currency is at the cap.", Is(P, "openContainers"))
    Toggle(S, "Also confirm Pass", P, "bonusRollConfirmPass", "bonusRollConfirm",
        "Asks before passing on a bonus roll too.", Is(P, "bonusRollConfirm"))
    -- moving the bonus roll window is done by the Frame Mover module (same
    -- right-hand column as the other bonus roll rows)
    local function FMod() return GUI:GetModule("FrameMover") end
    local function FMOn() local m = FMod() return m and m:IsEnabled() end
    S:Skip()
    Dep(S:Toggle("Allow moving the bonus roll window",
        function() local m = FMod() return m and m:IsWindowEnabled("BonusRollFrame") end,
        function(v) local m = FMod() if m then m:SetWindowEnabled("BonusRollFrame", v and true or false) end end,
        "Drag the bonus roll window by its background (Roll, Pass and the confirmation stay clickable). "
        .. "The position is saved. Needs the Frame Mover module (Modules > Frame Mover)."), FMOn)
    S:Skip()
    Dep(S:Button("Bonus roll position", "Reset position",
        function() local m = FMod() if m then m:ResetWindow("BonusRollFrame", true) end end, nil,
        "Puts the bonus roll window back into Blizzard's loot roll stack. Needs the Frame Mover module."),
        function() local m = FMod() return m and m:IsEnabled() and m:HasData("BonusRollFrame") end)

    S = L:Section("Merchants & Auction House")
    Toggle(S, "Sell junk", P, "sellJunk", "merchant", "Sells all gray items when a merchant opens.")
    Dropdown(S, "Auto repair", REPAIR_ITEMS, P, "autoRepair", "merchant",
        "Repairs at repair merchants. Guild bank first falls back to your own gold.")
    Toggle(S, "Auction house: current expansion", P, "ahCurrentExpansion", "ahCurrentExpansion",
        "Turns on the \"Current Expansion Only\" filter when the auction house opens.")

    S = L:Section("Quests")
    local anyQuest = function() return P().questAccept or P().questTurnIn end
    Toggle(S, "Auto accept quests", P, "questAccept", "quests", "Accepts quests from NPCs.")
    Toggle(S, "Auto turn in quests", P, "questTurnIn", "quests",
        "Hands in finished quests. Reward choices and quests that cost gold stay manual.")
    Toggle(S, "Shift pauses automation", P, "questShiftPause", "quests",
        "Holding Shift at any time during an NPC visit keeps the whole visit manual.", anyQuest)
    Toggle(S, "Skip low-level quests", P, "questSkipTrivial", "quests",
        "Gray (low-level) quests are not accepted automatically.", Is(P, "questAccept"))

    S = L:Section("Dialogs & Cinematics")
    Toggle(S, "Select single dialog option", P, "gossipSingle", "quests",
        "Picks the only option of an NPC dialog. Never while the NPC offers or takes a quest.")
    Toggle(S, "Skip cinematics with one key", P, "cinematicKeys", "cinematics",
        "Escape skips cinematics and movies at once, without the extra confirmation.")
    Toggle(S, "Hold Shift to keep the dialog", P, "gossipShiftSkip", "quests",
        "No automatic selection while Shift is held.", Is(P, "gossipSingle"))
    Toggle(S, "Skip cinematics automatically", P, "cinematicAuto", "cinematics",
        "Pre-rendered cinematics and movies end at once; in-game scenes on the first key press (the game only allows that during a key press).")
    Toggle(S, "Not in instances", P, "gossipNoInstance", "quests",
        "No automatic selection inside dungeons, raids and delves.", Is(P, "gossipSingle"))
    Toggle(S, "Fill in delete confirmation", P, "deleteFill", "deleteFill",
        "Types the confirmation word for valuable items; you only press Delete.")
    Toggle(S, "Ignore low-level quests", P, "gossipIgnoreTrivial", "quests",
        "Gray quests offered by the NPC don't stop the selection.", Is(P, "gossipSingle"))

    S = L:Section("Death & Safety")
    Toggle(S, "Release protection", P, "releaseProtect", "releaseProtect",
        "Release Spirit only works after holding Alt or the mouse button for a moment.")
    Toggle(S, "Accept resurrections", P, "autoRes", "autoRes", "Accepts resurrection offers automatically.")
    Slider(S, "Hold time", 0.5, 3, 0.1, P, "releaseHold", "releaseProtect",
        "How long Alt / the mouse button must be held.", "%.1f s", Is(P, "releaseProtect"))
    Toggle(S, "Also in combat", P, "autoResCombat", "autoRes",
        "Also accepts a resurrection from someone in combat (battle res).", Is(P, "autoRes"))

    S = L:Section("Social & Group")
    Dropdown(S, "Accept group invites", INVITE_ITEMS, P, "acceptInvites", "acceptInvites",
        "Accepts party invites from these players.")
    Toggle(S, "Accept role checks", P, "roleCheck", "roleCheck",
        "Confirms dungeon finder role checks with your selected roles.")
    Toggle(S, "Invite on whisper", P, "whisperInvite", "whisperInvite",
        "Invites players who whisper one of the keywords (when you can invite).")
    Edit(S, "Keywords", P, "whisperKeywords", "whisperInvite",
        "Comma separated, not case sensitive. Whole words only.", Is(P, "whisperInvite"))
    Toggle(S, "From everyone", P, "whisperAll", "whisperInvite",
        "Anyone may use the keyword.", Is(P, "whisperInvite"))
    Toggle(S, "From friends", P, "whisperFriends", "whisperInvite",
        "Friends and Battle.net friends.", function() return P().whisperInvite and not P().whisperAll end)
    Toggle(S, "From guild members", P, "whisperGuild", "whisperInvite",
        "Members of your guild.", function() return P().whisperInvite and not P().whisperAll end)

    S = L:Section("Dungeons & Mythic+")
    Toggle(S, "Auto insert keystone", P, "insertKeystone", "insertKeystone",
        "Puts your keystone into the Font of Power when it opens (only the matching dungeon).")
    Toggle(S, "Announce instance resets", P, "resetAnnounce", "resetAnnounce",
        "Tells your group when an instance was reset (or could not be reset).")
    Toggle(S, "Double-click to sign up", P, "lfgDoubleClick", "lfgDoubleClick",
        "Double-click a group in the group finder to sign up with your saved roles. Shift keeps the dialog open.")
    Edit(S, "Reset message", P, "resetMessage", "resetAnnounce",
        "Optional custom text, %n = instance name. Empty = default text.", Is(P, "resetAnnounce"))
    Toggle(S, "Keep sign-up note", P, "signupNote", "signupNote",
        "Puts your last group finder note back into the sign-up dialog.")

    if not GUI.isForever then   -- WoW Forever: no Mythic difficulties
    S = L:Section("Difficulty")
    local WHEN = " Switched once at login / reload, when a group forms or ends, when you become leader and when the party becomes a raid - only solo or as leader, outside instances, out of combat and not in finder groups. Your own later change is kept until the next group or login."
    local function DiffToggle(label, key, tip)
        S:Toggle(label, function() return P()[key] end, function(v)
            Q:Set(P(), key, v and true or false, "difficulty")
            if v then Q:ApplyDifficultyNow() end
        end, tip)
    end
    DiffToggle("Dungeon difficulty Mythic", "difficultyDungeonMythic",
        "Sets the dungeon difficulty to Mythic." .. WHEN)
    DiffToggle("Raid difficulty Mythic", "difficultyRaidMythic",
        "Sets the raid difficulty to Mythic; flexible Mythic counts as Mythic and is kept." .. WHEN)
    Toggle(S, "Chat message", P, "difficultyNotify", "difficulty",
        "One short chat line when GravityUI changed the difficulty.",
        function() return P().difficultyDungeonMythic or P().difficultyRaidMythic end)
    end

    S = L:Section("Collections & Trainers")
    Toggle(S, "Train All button", P, "trainAll", "trainAll",
        "Adds a button to class and profession trainers that learns everything you can afford.")
    Toggle(S, "Auto unwrap collections", P, "unwrapCollections", "unwrapCollections",
        "Clears the \"new\" fanfare of mounts, pets and toys.")

    S = L:Section("Item Transforms")
    Toggle(S, "Remove transforms", P, "transforms", "transforms",
        "Cancels cosmetic transformations. Ones gained in combat are removed when combat ends.")
    for _, c in ipairs(Q:TransformCategories()) do
        Toggle(S, c.label, TC, c.key, "transforms", "Removed when \"Remove transforms\" is on.", Is(P, "transforms"))
    end

    S = L:Section("Interface")
    if not GUI.isForever then
        Toggle(S, "Prey hunt progress", P, "preyBar", "preyBar",
            "Shows the progress of your active Prey hunt as a bar (below Blizzard's prey widget or at an own position, see \"Prey Hunt Bar\").")
    end
    Toggle(S, "World map coordinates", P, "mapCoords", "mapCoords",
        "Shows player and cursor coordinates at the bottom of the world map.")
    Toggle(S, "Low durability warning", P, "durability", "durability",
        "Shows a warning when your gear needs repairs. Movable in Edit Mode (\"Low Durability Warning\").")
    Slider(S, "Warning threshold", 5, 75, 5, P, "durabilityThreshold", "durability",
        "Warn at or below this durability.", "%d%%", Is(P, "durability"), function() Q:RefreshDurability() end)
    Toggle(S, "Durability warning in combat", P, "durabilityCombat", "durability",
        "Off: the warning waits until combat ends.", Is(P, "durability"))
    local function DT() return DB().durabilityText end
    local function DurSet(k) return function(v) DT()[k] = v; Q:RefreshDurability() end end
    Dep(S:Dropdown("Durability font", function() return GUI.Theme:FontOverrideItems() end,
        function() return DT().font end, DurSet("font"), "Global font = the theme font."), Is(P, "durability"))
    Dep(S:Dropdown("Durability outline", GUI.Theme.OUTLINE_OVERRIDE_ITEMS,
        function() return DT().outline end, DurSet("outline")), Is(P, "durability"))
    Dep(S:Slider("Durability font size", 10, 48, 1, function() return DT().size end, DurSet("size")), Is(P, "durability"))
    Dep(S:Color("Durability label color", function()
        local c = DT().color or { 1, 0.31, 0.31, 1 }
        return c[1], c[2], c[3], c[4] or 1
    end, function(r, g, b, a) DT().color = { r, g, b, a or 1 }; Q:RefreshDurability() end, true,
        "Color of \"Low durability:\"; the alpha applies to the whole text."), Is(P, "durability"))
    Dep(S:Button(nil, "Preview durability warning", function() Q:PreviewDurability() end), Is(P, "durability"))
    Dep(S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end), Is(P, "durability"))

    if not GUI.isForever then PreySection(L) end

    return L
end

-------------------------------------------------------------------------------
-- Autohide
-------------------------------------------------------------------------------
local TRACKER_ROWS = {
    { "mythicPlus", "In Mythic+" }, { "mythicDungeon", "In Mythic dungeons" },
    { "heroicDungeon", "In Heroic dungeons" }, { "normalDungeon", "In Normal dungeons" },
    { "followerDungeon", "In Follower dungeons" }, { "delve", "In Delves" },
    { "raid", "In raids" }, { "pvp", "In battlegrounds" }, { "arena", "In arenas" },
}
local HISTORY_MODES = {
    { value = "hide",  text = "Hide completely" },
    { value = "close", text = "Close after delay" },
}

-- live game setting (CVar) toggle; invert = row means "hide"
local function CVarToggle(S, label, names, invert, tip)
    local CV = GUI.CVars
    local name = CV:First(names)
    if not name then return nil end
    return S:Toggle(label,
        function()
            local v = CV:GetBool(name)
            if invert then return not v end
            return v
        end,
        function(v)
            if invert then v = not v end
            CV:Set(name, v)
        end, tip)
end

local function BuildAutohide(content, width)
    local L = W:Layout(content, width)
    local S

    S = L:Section("Objective Tracker")
    -- one place for the tracker rules: while the Quest Tracker module runs,
    -- they live on its Visibility tab (same switches, not shown twice)
    local QT = GUI:GetModule("QuestTracker")
    if QT and QT:IsEnabled() then
        S:Custom(nil, W:Label(S, "The objective tracker's hide rules (always, per instance type, Mythic+) are on "
            .. "Quest Tracker > Visibility while the Quest Tracker module is enabled.", 11, "textDim", S:GetWidth() - 28), true)
        S:Button(nil, "Open Quest Tracker > Visibility", function() GUI.Options:Open("questtracker", "visibility") end)
    else
        Toggle(S, "Always", TR, "always", "tracker", "Hides the objective tracker everywhere.")
        local notAlways = function() return not TR().always end
        for _, r in ipairs(TRACKER_ROWS) do
            Toggle(S, r[2], TR, r[1], "tracker", "Hides the objective tracker in this content.", notAlways)
        end
    end

    S = L:Section("Minigames & Pet Battles")
    Toggle(S, "Hide UI in minigames", A, "minigame", "minigame",
        "Fades the objective tracker and unit frames during vehicle minigames and pet battles (not in dungeons or raids).")

    S = L:Section("Frames & Buttons")
    Toggle(S, "Raid frame manager", A, "raidManager", "raidManager",
        "Hides Blizzard's party / raid sidebar on the left screen edge.")
    Toggle(S, "Buff collapse button", A, "buffCollapse", "buffCollapse",
        "Hides the small arrow next to your buffs.")
    Toggle(S, "Talking head", A, "talkingHead", "talkingHead",
        "Hides the NPC talking head window.")
    Toggle(S, "Mute talking head", A, "talkingHeadMute", "talkingHead",
        "Stops the voice lines of the talking head.")
    Toggle(S, "World map blackout", A, "mapBlackout", "mapBlackout",
        "Removes the dark backdrop behind the maximized world map.")
    Toggle(S, "Guild chat privacy", A, "guildPrivacy", "guildPrivacy",
        "Covers the guild chat in the communities window until you click it (for streaming).")

    S = L:Section("Loot & Toasts")
    Toggle(S, "Group loot rolls window", A, "lootHistory", "lootHistory",
        "Hides the list of who rolled what (not the roll popups).")
    Toggle(S, "Loot toasts", A, "lootToasts", "toasts",
        "Hides the loot / money / upgrade alert toasts.")
    Dropdown(S, "Loot rolls window", HISTORY_MODES, A, "lootHistoryMode", "lootHistory",
        "Hide it completely or let it close by itself.", Is(A, "lootHistory"))
    Toggle(S, "Achievement toasts", A, "achievementToasts", "toasts",
        "Hides the achievement and criteria alert toasts.")
    Slider(S, "Close after", 1, 30, 1, A, "lootHistoryDelay", "lootHistory",
        "Seconds until the window closes.", "%d s",
        function() return A().lootHistory and A().lootHistoryMode == "close" end)

    S = L:Section("Messages & Tips")
    Toggle(S, "Error messages", A, "errors", "errors",
        "Hides the red error text. Important errors (bags or quest log full, not enough money) still show.")
    Toggle(S, "Only in combat", A, "errorsCombatOnly", "errors",
        "Error messages are only hidden while you are in combat.", Is(A, "errors"))
    Toggle(S, "Tutorials & help tips", A, "tutorials", "tutorials",
        "Turns off Blizzard's tutorials and closes help tips as they appear.")
    Toggle(S, "Screenshot message", A, "screenshot", "screenshot",
        "Hides the \"Screen captured\" message.")
    CVarToggle(S, "Lua error popups", { "scriptErrors" }, true,
        "Game setting: hides Lua error popups (same as Blizzard's option).")

    S = L:Section("Nameplates")
    CVarToggle(S, "Friendly player nameplates", { "nameplateShowFriendlyPlayers", "nameplateShowFriends" }, true,
        "Game setting: hides nameplates of friendly players. The Nameplates module can manage this too.")
    CVarToggle(S, "Friendly NPC nameplates", { "nameplateShowFriendlyNPCs", "nameplateShowFriendlyNpcs" }, true,
        "Game setting: hides nameplates of friendly NPCs. The Nameplates module can manage this too.")

    Note(L, "Blizzard frames are hidden with transparency, so nothing is blocked in combat and Blizzard's Edit Mode keeps "
        .. "working; while Edit Mode is open every hidden frame shows. A hidden objective tracker keeps its place on screen.")
    return L
end

GUI.Options:RegisterPage({
    key = "qol", label = "Quality of Life", order = 55, group = "Modules",
    module = "QualityOfLife",
    desc = "Automation and convenience for the default interface, plus hiding Blizzard elements.",
    keywords = "qol automation loot containers repair junk vendor quest gossip cinematic movie skip delete release "
        .. "resurrection invite whisper keystone group finder lfg reset auction trainer transform bonus roll prey "
        .. "coordinates durability repair warning edit mode autohide objective tracker talking head error tutorial privacy toast",
    tabs = {
        { key = "general",  label = "General",  build = BuildGeneral },
        { key = "autohide", label = "Autohide", build = BuildAutohide },
    },
})

-- Edit Mode "Elements" list: Prey Hunt Bar "Own position" can be switched there
if GUI.RegisterOptionalMover then
    GUI:RegisterOptionalMover({
        key = "QoL_PreyBar", label = "Prey Hunt Bar", page = "qol",
        desc = "The prey hunt bar at an own position instead of below Blizzard's prey widget (Quality of Life > Prey Hunt Bar > Position).",
        isEnabled = function() return PS().position == "own" end,
        setEnabled = function(on) PS().position = on and "own" or "widget"; Q:RefreshPreyBar() end,
        isAvailable = function()
            if not Q:IsEnabled() then return false, "Module Quality of Life is off" end
            if GUI.isForever then return false, "Not on this client" end
            if not PreyOn() then return false, "Prey Hunt Bar is off" end
            return true
        end,
    })
end
