-------------------------------------------------------------------------------
-- GravityUI - Slash commands & addon compartment
--   /gui (also /gravityui)  open options
--   /gui edit            toggle Edit Mode (move frames)
--   /gui kb              Quick Keybind Mode
--   /gui reset movers    reset all frame positions of this profile
--   /gui reset window    reset size / position / scale of the options window
--   /gui profile <name>  switch profile
--   /gui setup           setup wizard (UI scale, accent, start profile, modules)
--   /gui debug           toggle debug output
--   /gui block           list the frames under the mouse (click blockers)
-- Standalone (registered after login, only where no other addon owns the
-- command): /rl, /kb, /cdm, /alt, /guic, /gcl, /glog, /gravityreset, /bugs
--   /gui errors          Error Catcher window
-------------------------------------------------------------------------------
local _, GUI = ...

local SL = {}

-- is <cmd> registered by another slash command than <ownKey>?
local function Taken(cmd, ownKey)
    cmd = cmd:lower()
    local hash = rawget(_G, "hash_SlashCmdList")
    if type(hash) == "table" and hash[cmd:upper()] ~= nil then
        -- the hash also holds our own entries once used: compare functions
        if not (ownKey and hash[cmd:upper()] == SlashCmdList[ownKey]) then return true end
    end
    for key in pairs(SlashCmdList) do
        if key ~= ownKey and type(key) == "string" then
            local i = 1
            local s = rawget(_G, "SLASH_" .. key .. i)
            while s ~= nil do
                if type(s) == "string" and s:lower() == cmd then return true end
                i = i + 1
                s = rawget(_G, "SLASH_" .. key .. i)
            end
        end
    end
    return false
end

-- registers the free commands of <cmds> under <key>; returns the registered list
local registered = {}
local function Register(key, cmds, fn, checkFree)
    local n = 0
    for _, c in ipairs(cmds) do
        if not (checkFree and Taken(c, key)) then
            n = n + 1
            _G["SLASH_" .. key .. n] = c
            registered[c] = true
        end
    end
    if n > 0 then SlashCmdList[key] = fn end
    return n
end

-------------------------------------------------------------------------------
-- Actions
-------------------------------------------------------------------------------
local function QuickKeybind()
    if InCombatLockdown() then
        GUI:Print("Quick Keybind Mode is not available in combat.")
        return
    end
    local AB = GUI:GetModule("ActionBars")
    if AB and AB.ToggleQuickKeybind and AB:IsEnabled() then
        AB:ToggleQuickKeybind()
        return
    end
    -- Action Bars off: opening Blizzard's Quick Keybind frame from addon code
    -- would taint it (keybind callbacks on the action buttons) - point to the
    -- untainted way instead
    GUI:Print("Open Blizzard's Quick Keybind Mode via Esc > Options > Keybindings > Quick Keybind Mode.")
end

local function ResetWindow()
    if GUI.Options and GUI.Options.ResetWindow then GUI.Options:ResetWindow() end
    GUI:Print("Options window reset (size, position, scale).")
end

-- frames under the mouse, top first (finds invisible click blockers)
local function SafeGet(f, method)
    local fn = f[method]
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, f)
    if not ok or (issecretvalue and issecretvalue(v)) then return nil end
    return v
end

local function YesNo(v)
    if v == nil then return "?" end
    return v and "yes" or "no"
end

local function BlockReport()
    local foci
    if GetMouseFoci then
        local ok, list = pcall(GetMouseFoci)
        foci = ok and list or nil
    elseif GetMouseFocus then
        local ok, f = pcall(GetMouseFocus)
        foci = ok and { f } or nil
    end
    if type(foci) ~= "table" or #foci == 0 then
        GUI:Print("block: no frame under the mouse.")
        return
    end
    GUI:Print("block: frames under the mouse (top first):")
    for i, f in ipairs(foci) do
        local ok, line = pcall(function()
            if SafeGet(f, "IsForbidden") then return "<forbidden frame>" end
            local name = SafeGet(f, "GetDebugName") or SafeGet(f, "GetName") or "<anonymous>"
            local strata = SafeGet(f, "GetFrameStrata") or "?"
            local level = SafeGet(f, "GetFrameLevel")
            local alpha = SafeGet(f, "GetEffectiveAlpha")
            local mouse = SafeGet(f, "IsMouseEnabled")
            local click = SafeGet(f, "IsMouseClickEnabled")
            local shown = SafeGet(f, "IsShown")
            local visible = SafeGet(f, "IsVisible")
            return ("%s  [%s/%s]  mouse=%s click=%s shown=%s visible=%s alpha=%s"):format(
                tostring(name), tostring(strata), type(level) == "number" and tostring(level) or "?",
                YesNo(mouse), YesNo(click), YesNo(shown), YesNo(visible),
                type(alpha) == "number" and ("%.2f"):format(alpha) or "?")
        end)
        GUI:Print(("  %d. %s"):format(i, ok and line or "<error>"))
    end
end

-- Blizzard's Cooldown Manager settings (v1 /cdm). Only used where the game
-- has no /cdm of its own (that one wins and opens the window untainted).
local function ToggleCDMSettings()
    local s = _G.CooldownViewerSettings
    if not s and C_AddOns and C_AddOns.LoadAddOn then
        pcall(C_AddOns.LoadAddOn, "Blizzard_CooldownViewer")
        s = _G.CooldownViewerSettings
    end
    if not s then
        GUI:Print("Blizzard's Cooldown Manager settings are not available.")
        return
    end
    -- Show() from addon code would taint Blizzard's layout restore point
    -- (see CooldownManager\Viewers.lua): point to the untainted ways instead
    local cmd = rawget(_G, "SLASH_COOLDOWNMANAGER1")
    if type(cmd) == "string" and not (issecretvalue and issecretvalue(cmd)) then
        GUI:Print(("Type |cFF30D1FF%s|r to open Blizzard's Cooldown Manager settings."):format(cmd))
    else
        GUI:Print("Open Blizzard's Cooldown Manager settings from GravityUI > Cooldown Manager or the Edit Mode.")
    end
end

local function CombatLog(msg)
    local arg = GUI.Utils.Trim(msg or ""):lower()
    local CL = GUI:GetModule("CombatLogging")
    if arg == "toggle" then
        if CL and CL.ToggleManual then
            CL:ToggleManual()
        elseif LoggingCombat then
            LoggingCombat(not LoggingCombat())
        end
        local on = LoggingCombat and LoggingCombat()
        GUI:Print("Combat logging " .. (on and "|cff44ff88started|r." or "|cffff6644stopped|r."))
        return
    end
    if CL and CL.Status then
        local st = CL:Status()
        local who = st.logging and (st.owned and " (started by GravityUI)" or " (started by you or another addon)") or ""
        GUI:Print("Combat log: " .. (st.logging and "|cff44ff88active|r" or "|cffff6644off|r") .. who
            .. (st.delayed and " - stopping soon" or ""))
        if st.instance then
            GUI:Print(("Zone: %s - %s (%d) - %s - logs here: %s"):format(st.instance, st.difficulty or "?",
                st.difficultyID or 0, st.content or "not covered", st.want and "yes" or "no"))
        else
            GUI:Print("Zone: open world - nothing to log")
        end
        GUI:Print("Automatic logging: " .. (CL:IsEnabled() and "on" or "off (module disabled)"))
    elseif LoggingCombat then
        GUI:Print("Combat log: " .. (LoggingCombat() and "|cff44ff88active|r" or "|cffff6644off|r"))
    end
    GUI:Print("|cFF30D1FF/gcl toggle|r - start / stop logging")
end

-------------------------------------------------------------------------------
-- Help
-------------------------------------------------------------------------------
-- standalone commands: { command, alias or nil, description }
local STANDALONE = {
    { "/rl", nil, "reload the UI" },
    { "/kb", nil, "Quick Keybind Mode" },
    { "/cdm", nil, "Blizzard's Cooldown Manager settings" },
    { "/guialt", "/alt", "Alt Manager (also /galt)" },
    { "/gbr", "/guic", "Buff Reminder (raid | test | reset)" },
    { "/gcl", "/glog", "combat logging status (toggle = start / stop)" },
    { "/guiinv", nil, "Guild Tools: rank invite" },
    { "/guiroles", nil, "Guild Tools: promote the assistants now" },
    { "/gravitymarks", nil, "World Marks: show the Set Marks button" },
    { "/gravityreset", nil, "reset the options window" },
    { "/bugs", nil, "Error Catcher" },
}
-- registered by the modules themselves (always present)
local ALWAYS = { ["/guialt"] = true, ["/gbr"] = true, ["/guiinv"] = true, ["/guiroles"] = true, ["/gravitymarks"] = true }

local function Help()
    local c = GUI.slash
    local function Line(cmd, text) GUI:Print(("  |cFF30D1FF%s|r - %s"):format(cmd, text)) end
    GUI:Print("Commands:")
    Line(c, "open / close the options")
    Line(c .. " edit", "Edit Mode (move frames)")
    Line(c .. " kb", "Quick Keybind Mode")
    Line(c .. " profile <name>", "switch profile")
    Line(c .. " setup", "setup wizard (UI scale, accent color, start profile, modules)")
    Line(c .. " ef", "Party & Raid extra frames: add / remove your target")
    Line(c .. " reset movers", "reset all frame positions")
    Line(c .. " reset window", "reset size, position and scale of the options window")
    Line(c .. " perf", "Performance Monitor")
    Line(c .. " errors", "Error Catcher (caught Lua errors)")
    Line(c .. " nptest", "nameplate test mode (sample auras and casts)")
    Line(c .. " block", "list the frames under the mouse (finds click blockers)")
    Line(c .. " debug", "toggle debug output")
    local list = {}
    for _, e in ipairs(STANDALONE) do
        local cmd, alias = e[1], e[2]
        if ALWAYS[cmd] or registered[cmd] then
            local label = cmd
            if alias and registered[alias] then label = cmd .. " (" .. alias .. ")" end
            list[#list + 1] = ("|cFF30D1FF%s|r %s"):format(label, e[3])
        end
    end
    if #list > 0 then
        GUI:Print("Also:")
        for _, l in ipairs(list) do GUI:Print("  " .. l) end
    end
end
SL.Help = Help

-------------------------------------------------------------------------------
-- Main command
-------------------------------------------------------------------------------
local function Main(msg)
    msg = GUI.Utils.Trim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()

    if cmd == "" then
        GUI.Options:Toggle()
    elseif cmd == "help" or cmd == "?" then
        Help()
    elseif cmd == "edit" or cmd == "unlock" or cmd == "move" then
        GUI:ToggleUnlocked()
    elseif cmd == "kb" or cmd == "keybind" or cmd == "keybinds" then
        QuickKeybind()
    elseif cmd == "reset" and rest:lower() == "movers" then
        GUI:ResetAllMovers()
        GUI:Print("All frame positions reset.")
    elseif cmd == "reset" and rest:lower() == "window" then
        ResetWindow()
    elseif cmd == "block" then
        BlockReport()
    elseif cmd == "profile" and rest ~= "" then
        if GUI:ProfileExists(rest) then
            GUI:SetProfile(rest)
            GUI:Print("Profile:", rest)
        else
            GUI:Print("Unknown profile:", rest)
        end
    elseif cmd == "forever" and GUI.isForever then
        -- old opt-in command (5.07 and earlier): every module is on by default now
        GUI:Print("All modules are on by default on WoW Forever. Turn single modules on or off in /gui.")
    elseif cmd == "debug" then
        GUI.db.global.debug = not GUI.db.global.debug
        GUI:Print("Debug:", GUI.db.global.debug and "on" or "off")
    elseif cmd == "flight" then
        -- support: state of the flight timer (last flight stored or why not)
        local EX = GUI:GetModule("Extras")
        local ft = EX and EX.GetExtra and EX:GetExtra("flightTimer")
        if ft and ft.Report then ft:Report() else GUI:Print("Flight Timer is not available.") end
    elseif cmd == "setup" or cmd == "install" then
        -- the setup wizard (UI scale, accent, start, modules)
        if GUI.Welcome and GUI.Welcome.OpenSetup then GUI.Welcome:OpenSetup() end
    elseif cmd == "thdebug" then
        -- hidden (support): textures of the talking head
        local US = GUI:GetModule("UIStyling")
        if US and US.TalkingHeadDebug then US.TalkingHeadDebug() end
    elseif cmd == "textdebug" then
        -- hidden (support): text anchors of the boss frames
        local PR = GUI:GetModule("PartyRaid")
        if PR and PR.BossTextDebug then PR:BossTextDebug() end
    elseif cmd == "nptest" then
        local NP = GUI:GetModule("Nameplates")
        if NP and NP.Test and NP:IsEnabled() then NP.Test:Toggle() else GUI:Print("The Nameplates module is not enabled.") end
    elseif cmd == "perf" then
        -- Performance Monitor window; start / stop for macros
        local P = GUI.Perf
        local arg = rest:lower()
        if arg == "start" then
            if P then P:Start() GUI:Print("Profiling started.") end
        elseif arg == "stop" then
            if P then P:Stop() P:Report(15) end
        else
            local PM = GUI:GetModule("PerformanceMonitor")
            if PM then PM:ToggleWindow() elseif P then P:Toggle() end
        end
    elseif cmd == "errors" or cmd == "bugs" or cmd == "error" then
        -- Error Catcher window
        local EC = GUI:GetModule("ErrorCatcher")
        if EC then EC:Toggle() else GUI:Print("The Error Catcher is not available.") end
    elseif cmd == "ef" or cmd == "extra" then
        -- Party & Raid extra frames: add / remove your target (macro friendly)
        local PR = GUI:GetModule("PartyRaid")
        if not (PR and PR.ToggleExtraPlayer) then
            GUI:Print("Party & Raid is not available.")
        else
            local what, name = PR:ToggleExtraPlayer("target")
            if not what then
                GUI:Print("Extra Frames: target a player of your group first.")
            else
                local l = PR:L("extra")
                GUI:Print(("Extra Frames: %s %s.%s%s"):format(name, what == "added" and "|cff44ff88added|r" or "|cffff6644removed|r",
                    InCombatLockdown() and " Applies after combat." or "",
                    (l and not l.enabled) and " (Extra frames are off - Party & Raid > Extra Frames.)" or ""))
                GUI:NotifySettingsChanged()
            end
        end
    elseif cmd == "keys" then
        -- hidden (support): what the Cooldown Manager keybind scan sees
        local CDM = GUI:GetModule("CooldownManager")
        if CDM and CDM.DebugKeybinds then CDM:DebugKeybinds() end
    elseif cmd == "guildinvite" or cmd == "guiinv" then
        -- alias of /guiinv (Modules/GuildTools/Invite.lua)
        local GT = GUI:GetModule("GuildTools")
        if GT and GT.SlashInvite then GT.SlashInvite(rest) end
    elseif cmd == "test" and GUI.db.global.debug then
        -- Dev helper (M0, debug only): a themed demo frame registered with the mover system
        if not GUI._demo then
            local holder = GUI:CreateMover("Demo", "Demo Frame", 220, 60, { "CENTER", "CENTER", 0, -120 })
            local f = CreateFrame("Frame", nil, holder)
            f:SetAllPoints(holder)
            GUI:Style(f, "panel")
            local bar = CreateFrame("StatusBar", nil, f)
            bar:SetPoint("TOPLEFT", 4, -4)
            bar:SetPoint("BOTTOMRIGHT", -4, 22)
            bar:SetMinMaxValues(0, 100)
            bar:SetValue(72)
            GUI.Theme:Bind(bar, function(b, th)
                b:SetStatusBarTexture(th:Statusbar())
                b:SetStatusBarColor(th:Accent())
            end, "style")
            local txt = GUI.Widgets:Text(f, 12)
            txt:SetPoint("BOTTOMLEFT", 6, 5)
            txt:SetText("GravityUI · Demo")
            GUI._demo = f
        end
        GUI._demo:SetShown(not GUI._demo:IsShown() or not GUI._demoShown)
        GUI._demoShown = GUI._demo:IsShown()
        GUI:SetMoverEnabled("Demo", GUI._demoShown)
    else
        Help()
    end
end

-- main command: /gui and /gravityui
Register("GRAVITYUI", { "/gui", "/gravityui" }, Main)

-- standalone commands (v1 had them): registered one frame after login, when
-- every addon is loaded and enabled, and only where nobody else owns them
-- (the previous GravityUI registers the same commands itself)
local function Forward(key)
    return function(msg)
        local fn = SlashCmdList[key]
        if fn then fn(msg or "") end
    end
end

local function RegisterStandalone()
    Register("GRAVITYUI_RL", { "/rl" }, function() ReloadUI() end, true)
    Register("GRAVITYUI_KB", { "/kb" }, QuickKeybind, true)
    Register("GRAVITYUI_CDM", { "/cdm" }, ToggleCDMSettings, true)
    Register("GRAVITYUI_ALTALIAS", { "/alt" }, Forward("GRAVITYUIALT"), true)
    Register("GRAVITYUI_GUIC", { "/guic" }, Forward("GRAVITYUIBUFFS"), true)
    Register("GRAVITYUI_GCL", { "/gcl", "/glog" }, CombatLog, true)
    Register("GRAVITYUI_RESETWINDOW", { "/gravityreset" }, ResetWindow, true)
    -- /bugs: only where free and not next to BugSack (its users may expect it there)
    local bugSack = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("BugSack")
    if not bugSack then
        Register("GRAVITYUI_BUGS", { "/bugs" }, function()
            local EC = GUI:GetModule("ErrorCatcher")
            if EC then EC:Toggle() end
        end, true)
    end
end
GUI:On("GUI_READY", SL, function() C_Timer.After(0, RegisterStandalone) end)

-- Addon compartment (minimap addon menu)
function GravityUI_OnCompartmentClick(_, button)
    if button == "RightButton" then
        GUI:ToggleUnlocked()
    else
        GUI.Options:Toggle()
    end
end

function GravityUI_OnCompartmentEnter(_, frame)
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, frame) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(frame, "ANCHOR_LEFT")
    GameTooltip:AddLine("|cFF30D1FFGravity|rUI")
    GameTooltip:AddLine("Left-click: options", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Right-click: Edit Mode", 0.8, 0.8, 0.8)
    GameTooltip:Show()
end

function GravityUI_OnCompartmentLeave()
    GameTooltip:Hide()
end
