-------------------------------------------------------------------------------
-- GravityUI - Boot
-- ADDON_LOADED  -> DB ready, modules initialized
-- PLAYER_LOGIN  -> movers positioned, modules enabled
-------------------------------------------------------------------------------
local ADDON_NAME, GUI = ...

local Boot = {}

function Boot:ADDON_LOADED(_, name)
    if name ~= ADDON_NAME then return end
    GUI:UnregisterEvent("ADDON_LOADED", Boot)

    GUI:InitDB()
    -- Error Catcher: errors caught so far move into the SavedVariables
    if GUI.ErrorCapture then GUI.ErrorCapture:AttachDB() end
    if GUI.Locale then GUI.Locale:Fix() end   -- language fixed: other languages freed
    GUI.Colors:Apply()    -- profile color overrides into the shared oUF colors
    GUI:InitializeModules()
    -- shared look of unit / group frames (migrates the profile once)
    if GUI.FrameStyle then GUI.FrameStyle:Ensure() end
    GUI.Theme:Changed()   -- apply profile theme to everything created so far
end

function Boot:PLAYER_LOGIN()
    GUI:UnregisterEvent("PLAYER_LOGIN", Boot)
    GUI:ApplyAllMovers()
    GUI:EnableModules()
    GUI.loggedIn = true
    GUI:Fire("GUI_READY")

    if not GUI.db.global.welcomed then
        GUI.db.global.welcomed = true
        GUI:Print("loaded. Type |cFF30D1FF" .. GUI.slash .. "|r to open the options.")
    end
end

GUI:RegisterEvent("ADDON_LOADED", Boot)
GUI:RegisterEvent("PLAYER_LOGIN", Boot)
