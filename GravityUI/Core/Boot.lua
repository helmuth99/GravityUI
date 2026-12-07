-------------------------------------------------------------------------------
-- GravityUI - Boot
-- ADDON_LOADED  -> DB ready, modules initialized
-- PLAYER_LOGIN  -> movers positioned, modules enabled
--
-- Startup profiling ("/gui perf startup"): the next login / reload is
-- measured from ADDON_LOADED until STARTUP_SECONDS after the first loading
-- screen - module init / enable times plus every event, hook and deferred
-- task in that window. The result is printed and stays in the Performance
-- Monitor (/gui perf).
-------------------------------------------------------------------------------
local ADDON_NAME, GUI = ...

local Boot = {}
local STARTUP_SECONDS = 20
local startupCapture = false

local function FinishStartupCapture()
    local P = GUI.Perf
    if not (startupCapture and P) then return end
    startupCapture = false
    P:Stop()
    -- init / enable per module (measured before the dispatch swap could see
    -- them); the totals are printed, not added (they contain the modules)
    local totals = {}
    for _, e in ipairs(GUI.bootTimes or {}) do
        if e[1] == "GravityUI" then
            totals[#totals + 1] = ("%s %.0f ms"):format(e[2], e[3])
            if e[3] > (P.peakFrame or 0) then P.peakFrame = e[3] end
        else
            local key = ("Startup: %s %s"):format(e[1], e[2])
            P.data[key] = { total = e[3], calls = 1, max = e[3], top = e[3], topCalls = 1, module = e[1] }
            P.topTotal = (P.topTotal or 0) + e[3]
        end
    end
    GUI:Print(("Startup profile (first %d s after the loading screen):"):format(STARTUP_SECONDS))
    if #totals > 0 then GUI:Print(table.concat(totals, "  ·  ")) end
    P:Report(15)
    GUI:Print("Details: " .. GUI.slash .. " perf  -  share a screenshot of it if the start feels slow.")
end

function Boot:ADDON_LOADED(_, name)
    if name ~= ADDON_NAME then return end
    GUI:UnregisterEvent("ADDON_LOADED", Boot)

    local t0 = debugprofilestop()
    GUI:InitDB()
    -- one-shot startup capture requested with "/gui perf startup"
    if GUI.db.global.perfStartup and GUI.Perf then
        GUI.db.global.perfStartup = nil
        startupCapture = true
        GUI.Perf:Start()
    end
    GUI.Colors:Apply()    -- profile color overrides into the shared oUF colors
    GUI:InitializeModules()
    GUI.Theme:Changed()   -- apply profile theme to everything created so far
    if GUI.BootTime then GUI.BootTime("GravityUI", "ADDON_LOADED total", t0) end
end

function Boot:PLAYER_LOGIN()
    GUI:UnregisterEvent("PLAYER_LOGIN", Boot)
    local t0 = debugprofilestop()
    GUI:ApplyAllMovers()
    if GUI.BootTime then GUI.BootTime("GravityUI", "movers", t0) end
    GUI:EnableModules()
    GUI.loggedIn = true
    GUI:Fire("GUI_READY")
    if GUI.BootTime then GUI.BootTime("GravityUI", "PLAYER_LOGIN total", t0) end

    if not GUI.db.global.welcomed then
        GUI.db.global.welcomed = true
        GUI:Print("loaded. Type |cFF30D1FF" .. GUI.slash .. "|r to open the options.")
    end
end

function Boot:PLAYER_ENTERING_WORLD()
    GUI:UnregisterEvent("PLAYER_ENTERING_WORLD", Boot)
    if startupCapture then C_Timer.After(STARTUP_SECONDS, FinishStartupCapture) end
end

-- "/gui perf startup"
function GUI:RequestStartupProfile()
    self.db.global.perfStartup = true
    self:Print("The next login or " .. "/reload" .. " is measured for " .. STARTUP_SECONDS
        .. " seconds after the loading screen. Reload now, wait, and the result is printed here.")
end

GUI:RegisterEvent("ADDON_LOADED", Boot)
GUI:RegisterEvent("PLAYER_LOGIN", Boot)
GUI:RegisterEvent("PLAYER_ENTERING_WORLD", Boot)
