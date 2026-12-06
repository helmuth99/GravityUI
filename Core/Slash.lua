-------------------------------------------------------------------------------
-- GravityUI - Slash commands & addon compartment
--   /gui (also /gravityui, /gui2)  open options
--   /gui edit            toggle Edit Mode (move frames)
--   /gui kb              Quick Keybind Mode
--   /gui reset movers    reset all frame positions of this profile
--   /gui reset window    reset size / position / scale of the options window
--   /gui profile <name>  switch profile
--   /gui debug           toggle debug output
--   /gui block           list the frames under the mouse (click blockers)
--   /gui import [<module> [v1|eui|all] [undo]]  import one module's old settings
-- Standalone (registered after login, only where no other addon owns the
-- command): /rl, /kb, /cdm, /alt, /guic, /gcl, /glog, /gravityreset
--
-- While the previous GravityUI is loaded it owns /gui and /gravityui: then
-- the main command stays /gui2 (GUI.slash, Core/Init.lua).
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
    -- Action Bars off: Blizzard's own Quick Keybind frame
    if C_AddOns and C_AddOns.IsAddOnLoaded and not C_AddOns.IsAddOnLoaded("Blizzard_QuickKeybind") then
        pcall(C_AddOns.LoadAddOn, "Blizzard_QuickKeybind")
    end
    local qkb = _G.QuickKeybindFrame
    if not qkb then
        GUI:Print("Quick Keybind Mode is not available.")
        return
    end
    if GUI.Options and GUI.Options.frame and GUI.Options.frame:IsShown() then GUI.Options.frame:Hide() end
    if qkb:IsShown() then HideUIPanel(qkb) else ShowUIPanel(qkb) end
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
    { "/guialt", "/alt", "Alt Manager" },
    { "/gbr", "/guic", "Buff Reminder (raid | test | reset)" },
    { "/gcl", "/glog", "combat logging status (toggle = start / stop)" },
    { "/guiinv", nil, "Guild Tools: rank invite" },
    { "/guiroles", nil, "Guild Tools: role check" },
    { "/gravitymarks", nil, "World Marks: show the Set Marks button" },
    { "/gravityreset", nil, "reset the options window" },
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
    Line(c .. " import", "import one module's settings of GravityUI v1 / EllesmereUI")
    Line(c .. " reset movers", "reset all frame positions")
    Line(c .. " reset window", "reset size, position and scale of the options window")
    Line(c .. " perf", "Performance Monitor")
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
    elseif cmd == "debug" then
        GUI.db.global.debug = not GUI.db.global.debug
        GUI:Print("Debug:", GUI.db.global.debug and "on" or "off")
    elseif cmd == "migrate" then
        -- hidden (testing): re-open the first-start welcome / import window
        if GUI.Migration then GUI.Migration:ShowWelcome(true) end
    elseif cmd == "import" then
        -- import ONE module's settings of GravityUI v1 and / or the external
        -- suite into the active profile (backup + undo per module):
        --   /gui import                          list modules with data
        --   /gui import <module> [v1|eui|all]    (default all)
        --   /gui import <module> [v1|eui|all] undo
        local M = GUI.Migration
        if not (M and M.ImportIntoActive) then return end
        local words = {}
        for w in rest:lower():gmatch("%S+") do words[#words + 1] = w end
        local undo, mode = false, "all"
        local name = {}
        for _, w in ipairs(words) do
            if w == "undo" then undo = true
            elseif w == "v1" or w == "eui" or w == "all" then mode = w
            else name[#name + 1] = w end
        end
        local key = table.concat(name, " ")
        if key == "" then
            local items, missing = M:ImportList()
            GUI:Print("Usage: |cFF30D1FF" .. GUI.slash .. " import <module> [v1|eui|all] [undo]|r")
            GUI:Print("Modules with settings to import: " .. (#items > 0 and table.concat(items, ", ") or "none"))
            for _, m in ipairs(missing) do GUI:Print("|cFF808080" .. m .. "|r") end
            return
        end
        if undo then
            local ok, text, k = M:UndoImportInto(key)
            -- backups of the old nameplate-only command
            local NP = GUI:GetModule("Nameplates")
            if not ok and k == "nameplates" and NP and NP.UndoImport and GUI.db.global.npBackup then
                ok, text = NP:UndoImport()
            end
            GUI:Print(text)
            return
        end
        local ok, text, unmapped, hints, k = M:ImportIntoActive(key, mode)
        GUI:Print(text)
        if ok and type(unmapped) == "table" then
            for _, u in ipairs(unmapped) do GUI:Print("  |cFF808080not mapped:|r " .. tostring(u)) end
        end
        for _, h in ipairs(hints or {}) do GUI:Print("|cFFFFAA00" .. h .. "|r") end
        if ok then GUI:Print("Undo with |cFF30D1FF" .. GUI.slash .. " import " .. tostring(k) .. " undo|r") end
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
    elseif cmd == "keys" then
        -- hidden (support): what the Cooldown Manager keybind scan sees
        local CDM = GUI:GetModule("CooldownManager")
        if CDM and CDM.DebugKeybinds then CDM:DebugKeybinds() end
    elseif cmd == "guildinvite" or cmd == "guiinv" then
        -- alias of /guiinv (Modules/GuildTools/Invite.lua)
        local GT = GUI:GetModule("GuildTools")
        if GT and GT.SlashInvite then GT.SlashInvite(rest) end
    elseif cmd == "test" then
        -- Dev helper (M0): a themed demo frame registered with the mover system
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

-- main command: /gui, /gravityui and /gui2 (old macros); only /gui2 while the
-- previous GravityUI owns the other two (GUI.v1OwnsSlash, Core/Init.lua)
if GUI.v1OwnsSlash then
    Register("GRAVITYUIV2", { "/gui2" }, Main)
else
    Register("GRAVITYUIV2", { "/gui", "/gravityui", "/gui2" }, Main)
end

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
    Register("GRAVITYUIV2_RL", { "/rl" }, function() ReloadUI() end, true)
    Register("GRAVITYUIV2_KB", { "/kb" }, QuickKeybind, true)
    Register("GRAVITYUIV2_CDM", { "/cdm" }, ToggleCDMSettings, true)
    Register("GRAVITYUIV2_ALTALIAS", { "/alt" }, Forward("GRAVITYUIV2ALT"), true)
    Register("GRAVITYUIV2_GUIC", { "/guic" }, Forward("GRAVITYUIV2BUFFS"), true)
    Register("GRAVITYUIV2_GCL", { "/gcl", "/glog" }, CombatLog, true)
    Register("GRAVITYUIV2_RESETWINDOW", { "/gravityreset" }, ResetWindow, true)
end
GUI:On("GUI_READY", SL, function() C_Timer.After(0, RegisterStandalone) end)

-- Addon compartment (minimap addon menu)
function GravityUIv2_OnCompartmentClick(_, button)
    if button == "RightButton" then
        GUI:ToggleUnlocked()
    else
        GUI.Options:Toggle()
    end
end

function GravityUIv2_OnCompartmentEnter(_, frame)
    GameTooltip:SetOwner(frame, "ANCHOR_LEFT")
    GameTooltip:AddLine("|cFF30D1FFGravity|rUI")
    GameTooltip:AddLine("Left-click: options", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Right-click: Edit Mode", 0.8, 0.8, 0.8)
    GameTooltip:Show()
end

function GravityUIv2_OnCompartmentLeave()
    GameTooltip:Hide()
end
