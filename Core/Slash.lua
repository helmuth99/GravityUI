-------------------------------------------------------------------------------
-- GravityUI v2 - Slash commands & addon compartment
--   /gui2                 open options
--   /gui2 edit            toggle Edit Mode (move frames)
--   /gui2 reset movers    reset all frame positions of this profile
--   /gui2 profile <name>  switch profile
--   /gui2 debug           toggle debug output
--   /gui2 import [<module> [v1|eui|all] [undo]]  import one module's old settings
-------------------------------------------------------------------------------
local _, GUI = ...

local function Help()
    GUI:Print("Commands:")
    GUI:Print("  |cFF30D1FF/gui2|r - open options")
    GUI:Print("  |cFF30D1FF/gui2 edit|r - Edit Mode (move frames)")
    GUI:Print("  |cFF30D1FF/gui2 reset movers|r - reset all frame positions")
    GUI:Print("  |cFF30D1FF/gui2 profile <name>|r - switch profile")
    GUI:Print("  |cFF30D1FF/gui2 debug|r - toggle debug output")
    GUI:Print("  |cFF30D1FF/gui2 import|r - import one module's settings of GravityUI v1 / EllesmereUI")
end

SLASH_GRAVITYUIV21 = GUI.slash
SlashCmdList["GRAVITYUIV2"] = function(msg)
    msg = GUI.Utils.Trim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()

    if cmd == "" then
        GUI.Options:Toggle()
    elseif cmd == "edit" or cmd == "unlock" or cmd == "move" then
        GUI:ToggleUnlocked()
    elseif cmd == "reset" and rest:lower() == "movers" then
        GUI:ResetAllMovers()
        GUI:Print("All frame positions reset.")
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
        --   /gui2 import                          list modules with data
        --   /gui2 import <module> [v1|eui|all]    (default all)
        --   /gui2 import <module> [v1|eui|all] undo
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
            GUI:Print("Usage: |cFF30D1FF/gui2 import <module> [v1|eui|all] [undo]|r")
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
        if ok then GUI:Print("Undo with |cFF30D1FF/gui2 import " .. tostring(k) .. " undo|r") end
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
            txt:SetText("GravityUI v2 · Demo")
            GUI._demo = f
        end
        GUI._demo:SetShown(not GUI._demo:IsShown() or not GUI._demoShown)
        GUI._demoShown = GUI._demo:IsShown()
        GUI:SetMoverEnabled("Demo", GUI._demoShown)
    else
        Help()
    end
end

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
    GameTooltip:AddLine("|cFF30D1FFGravity|rUI |cFF808080v2|r")
    GameTooltip:AddLine("Left-click: options", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Right-click: Edit Mode", 0.8, 0.8, 0.8)
    GameTooltip:Show()
end

function GravityUIv2_OnCompartmentLeave()
    GameTooltip:Hide()
end
