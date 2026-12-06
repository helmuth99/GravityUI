-------------------------------------------------------------------------------
-- GravityUI - Options: Combat Logging
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local CL = GUI:GetModule("CombatLogging")
local DB = CL.DB

local TIPS = {
    mplus = "Keystone runs: logging starts with the key and ends after you leave the dungeon.",
    mythicDungeon = "Mythic dungeons without a keystone.",
    heroicDungeon = "Heroic dungeons.",
    normalDungeon = "Normal dungeons (not follower dungeons).",
    timewalking = "Timewalking dungeons and raids.",
    delves = "Delves.",
    raidMythic = "Mythic raids (fixed and flexible Mythic).",
    raidHeroic = "Heroic raids.",
    raidNormal = "Normal raids (and older raid sizes).",
    raidLFR = "Raid Finder.",
    arena = "Arenas (rated and skirmish).",
    ratedBG = "Rated battlegrounds.",
    blitz = "Battleground Blitz (rated solo battlegrounds).",
}

local function Info(parent, width, fn)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 18)
    local fs = W:Text(f, 12)
    fs:SetPoint("LEFT")
    fs:SetWidth(width)
    function f:Refresh() fs:SetText(fn() or "") end
    f:Refresh()
    return f
end

local function Content(S, group)
    for _, c in ipairs(CL.CONTENT) do
        if c.group == group and GUI:ClientSupports(c) then
            local tip = TIPS[c.key]
            if GUI.isForever and c.forever then tip = nil end
            S:Toggle(c.label, function() return DB()[c.key] end,
                function(v) DB()[c.key] = v and true or false; CL:Apply() end, tip)
        end
    end
end

local function Yes(v) return v and "|cff44ff88yes|r" or "|cffff6644no|r" end

local function Build(content, width)
    local L = W:Layout(content, width)
    local CV = GUI.CVars

    local S = L:Section("Dungeons")
    Content(S, "dungeon")
    S = L:Section("Raids")
    Content(S, "raid")
    if not GUI.isForever then      -- WoW Forever: no arenas / rated PvP
        S = L:Section("PvP")
        Content(S, "pvp")
    end

    S = L:Section("Behaviour")
    S:Toggle("Turn on Advanced Combat Logging", function() return DB().advanced end,
        function(v) DB().advanced = v and true or false end,
        "Switches Advanced Combat Logging on whenever a log starts (needed by Warcraft Logs).")
    if CV:Exists("advancedCombatLogging") then
        S:Toggle("Advanced Combat Logging (game)", function() return CV:GetBool("advancedCombatLogging") end,
            function(v) CV:Set("advancedCombatLogging", v) end,
            "The game setting itself (System > Network in Blizzard's options).")
    end
    S:Toggle("Chat message", function() return DB().notify end,
        function(v) DB().notify = v and true or false end,
        "Prints a line in chat when logging starts or stops.")
    S:Toggle("Only in a group", function() return DB().groupOnly end,
        function(v) DB().groupOnly = v and true or false; CL:Apply() end,
        "Skips solo runs (e.g. farming old raids).")
    S:Slider("Keep logging after leaving", 0, 120, 5, function() return DB().stopDelay end,
        function(v) DB().stopDelay = v end,
        "Seconds the log keeps running after you leave (e.g. for recording tools). 0 = stop at once.", "%d s")

    S = L:Section("Status")
    local lineW = S:FullControlWidth(120)
    S:Custom("Combat log", Info(S, lineW, function()
        local st = CL:Status()
        local who = st.logging and (st.owned and "  (started by GravityUI)" or "  (started by you or another addon)") or ""
        return (st.logging and "|cff44ff88active|r" or "|cffff6644off|r") .. who .. (st.delayed and "  - stopping soon" or "")
    end), true, "Logs are written to World of Warcraft\\_retail_\\Logs\\WoWCombatLog.txt.")
    S:Custom("Zone", Info(S, lineW, function()
        local st = CL:Status()
        if not st.instance then return "open world - nothing to log" end
        return ("%s  ·  %s (%d)  ·  %s  ·  logs here: %s"):format(st.instance, st.difficulty or "?", st.difficultyID or 0,
            st.content or "not covered", Yes(st.want))
    end), true, "What the module sees right now.")
    local btn = S:Button(nil, "Start / stop logging", function() CL:ToggleManual() end, nil,
        "Same as /combatlog. Stopping a log GravityUI started keeps it off until the next instance.")
    function btn:Refresh() W:SetEnabled(self, LoggingCombat ~= nil) end
    btn:Refresh()

    S = L:Section("Notes")
    S:Custom(nil, W:Label(S,
        "A log you started yourself (or another addon started) is never stopped by GravityUI. Other addons that "
        .. "share the combat log through LibCombatLogging keep logging while they need it. Mythic+ keystones need "
        .. "\"Mythic+\"; \"Mythic dungeons\" is only the keyless difficulty.",
        11, "textDim", S:GetWidth() - 28), true)
    return L
end

GUI.Options:RegisterPage({
    key = "combatlogging", label = "Combat Logging", order = 56, group = "Modules",
    module = "CombatLogging",
    desc = "Starts the combat log in the content you choose (for Warcraft Logs and similar sites).",
    keywords = "combat log logging warcraft logs wcl advanced combatlog mythic raid dungeon arena",
    build = Build,
})
