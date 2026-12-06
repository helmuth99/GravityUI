-------------------------------------------------------------------------------
-- GravityUI v2 - Slash commands & addon compartment
--   /gui2                 open options
--   /gui2 edit            toggle Edit Mode (move frames)
--   /gui2 reset movers    reset all frame positions of this profile
--   /gui2 profile <name>  switch profile
--   /gui2 debug           toggle debug output
-------------------------------------------------------------------------------
local _, GUI = ...

local function Help()
    GUI:Print("Commands:")
    GUI:Print("  |cFF30D1FF/gui2|r - open options")
    GUI:Print("  |cFF30D1FF/gui2 edit|r - Edit Mode (move frames)")
    GUI:Print("  |cFF30D1FF/gui2 reset movers|r - reset all frame positions")
    GUI:Print("  |cFF30D1FF/gui2 profile <name>|r - switch profile")
    GUI:Print("  |cFF30D1FF/gui2 debug|r - toggle debug output")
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
    elseif cmd == "import" and rest:lower():match("^nameplates") then
        -- hidden (dev): re-apply the old nameplate settings of the external
        -- suite to the active profile; "undo" restores the backup
        local NP = GUI:GetModule("Nameplates")
        if not NP then return end
        local ok, text, unmapped
        if rest:lower():match("undo%s*$") then
            ok, text = NP:UndoImport()
        else
            ok, text, unmapped = NP:ImportOldSettings()
        end
        GUI:Print(text)
        if ok and type(unmapped) == "table" then
            for _, u in ipairs(unmapped) do GUI:Print("  |cFF808080not mapped:|r " .. u) end
            GUI:Print("Undo with |cFF30D1FF/gui2 import nameplates undo|r")
        end
    elseif cmd == "import" then
        -- hidden (dev / transition): import ONE module's settings of the
        -- external suite into the active profile; "undo" restores the backup
        local M = GUI.Migration
        if not (M and M.ImportIntoActive) then return end
        local key, undo = rest:lower():match("^(%S*)%s*(%S*)$")
        if not key or key == "" then
            GUI:Print("Usage: |cFF30D1FF/gui2 import <module> [undo]|r - modules: " .. table.concat(M:ImportableKeys(), ", "))
            return
        end
        local ok, text, unmapped
        if undo == "undo" then
            ok, text = M:UndoImportInto(key)
        else
            ok, text, unmapped = M:ImportIntoActive(key)
        end
        GUI:Print(text)
        if ok and type(unmapped) == "table" then
            for _, u in ipairs(unmapped) do GUI:Print("  |cFF808080not mapped:|r " .. tostring(u)) end
            GUI:Print("Undo with |cFF30D1FF/gui2 import " .. key .. " undo|r")
        end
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
