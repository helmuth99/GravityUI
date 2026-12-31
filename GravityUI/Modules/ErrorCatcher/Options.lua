-------------------------------------------------------------------------------
-- GravityUI - Options: Error Catcher
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local M = GUI:GetModule("ErrorCatcher")
if not M then return end
local EC, G = M.EC, M.G

local function Set(key, after)
    return function(v)
        G()[key] = v and true or false
        if after then after() end
    end
end

local function Indicators() M:UpdateIndicators() end

local function ModeText()
    local mode = EC:Mode()
    if mode == "buggrabber" then
        return "|cff4dff66" .. GUI:Tr("BugGrabber is installed: GravityUI takes its errors over (also those from before GravityUI loaded). BugSack keeps working.") .. "|r"
    elseif mode == "own" then
        if not EC:HandlerActive() then
            return "|cffffc733" .. GUI:Tr("Another addon replaced the error handler after GravityUI: Lua errors may be missing here. Blocked actions are still caught.") .. "|r"
        end
        return "|cff4dff66" .. GUI:Tr("Active: GravityUI catches the errors itself.") .. "|r"
    end
    return "|cff9a9a9a" .. GUI:Tr("Off: errors go to the game's own error display.") .. "|r"
end

local function Build(content, width)
    local L = W:Layout(content, width)

    local S = L:Section("Error Catcher")
    W:SetTooltip(S:Button(nil, "Open Error Catcher", function() M:Open() end, "primary"), "Open Error Catcher",
        GUI:Tr("Also: %s errors (and /bugs when no other addon uses it), the Icon Catcher of the minimap or the Data Panels text \"Errors\"."):format(GUI.slash))
    W:SetTooltip(S:Button(nil, "Mark as seen", function() EC:MarkSeen() end), "Mark as seen",
        "The indicators go back to normal; the errors stay stored.")
    local mode = L:Text(ModeText())
    mode.text.guiNoTr = true
    function mode:Refresh() self.text:SetText(ModeText()) end

    S = L:Section("Capture")
    S:DependsOn(S:Toggle("Also show Blizzard's error frame", function() return G().blizzardFrame end, Set("blizzardFrame"),
        "Passes Lua errors on to Blizzard's own error window as well. It only appears when the game's \"Display Lua errors\" setting is on. Not available while BugGrabber is installed."),
        function() return EC:Mode() ~= "buggrabber" end)
    S:Toggle("Catch Lua warnings", function() return G().warnings end, Set("warnings"),
        "Also stores LUA_WARNING messages (mostly harmless notes, e.g. about deprecated functions).")

    S = L:Section("Notification")
    S:Toggle("Color the Icon Catcher red on new errors", function() return G().catcherTint end, Set("catcherTint", Indicators),
        "The toggle (icon or bar) of the Icon Catcher turns red while there are new errors. Needs the Minimap module with the Icon Catcher on.")
    S:Toggle("Chat message on the first new error", function() return G().chat end, Set("chat"),
        "One line per session, the first time an error is caught.")
    S:Toggle("Sound on the first new error", function() return G().sound end, Set("sound"),
        "Once per session, the first time an error is caught.")
    S:DependsOn(S:Dropdown("Sound", function()
            local out = { { value = "", text = "Blizzard (whisper)" } }
            for _, it in ipairs(W:MediaItems("sound")) do out[#out + 1] = it end
            return out
        end, function() return G().soundName or "" end, function(v)
            G().soundName = v
            -- preview
            local path = v ~= "" and v ~= "None" and GUI.Media:Sound(v)
            if path then pcall(PlaySoundFile, path, "Master")
            else pcall(PlaySound, (SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081, "Master") end
        end, "Played once per session on the first new error. Picking one plays it as a preview."),
        function() return G().sound end)

    S = L:Section("Stored errors")
    W:SetTooltip(S:DangerButton(nil, "Clear all", function() EC:Clear() end, GUI:Tr("Delete all stored errors?")),
        "Clear all", "Deletes every stored error of all sessions.")
    local function CountText()
        return GUI:Tr("Stored: %d of max. %d  -  this session: %d (%d from GravityUI)  -  session no. %d")
            :format(#EC:Entries(), EC.MAX_ENTRIES, EC:SessionCount(), EC:SessionCount(true), EC.session)
    end
    local counts = L:Text(CountText())
    counts.text.guiNoTr = true
    function counts:Refresh() self.text:SetText(CountText()) end

    L:Header("Reporting an error")
    L:Text("1. Open the Error Catcher (red Icon Catcher, Data Panels text \"Errors\" or /gui errors).")
    L:Text("2. Pick the error in the list - the tab \"GravityUI\" shows the ones GravityUI is involved in.")
    L:Text("3. Click Copy, press Ctrl+C and paste it in the GravityUI Discord with a short note what you were doing.")
    L:Text(GUI.DISCORD_URL)
    L:Text("The same error is counted (xN) instead of listed again. Up to 200 errors are kept across sessions (one session per login or reload); the oldest go first.")
    L:Text("Errors that happen before GravityUI is loaded - in addons that load earlier - can't be caught by GravityUI. With BugGrabber installed GravityUI takes over its errors, which also covers those.")
    return L
end

GUI.Options:RegisterPage({
    key = "errorcatcher", label = "Error Catcher", order = 98, group = "Modules",
    module = "ErrorCatcher",
    desc = "Catches Lua errors and blocked actions of all addons (replaces BugGrabber / BugSack): copyable report window, red Icon Catcher on new errors.",
    keywords = "error errors bug bugs buggrabber bugsack lua stack locals report taint blocked forbidden catcher",
    build = Build,
})
