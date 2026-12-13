-------------------------------------------------------------------------------
-- GravityUI - Forever: Quest Item Sparkles
-- The game's sparkle effect on lootable quest objects and items in the world
-- (CVar "outlineModeShowLootEffectWhenDisabled": the loot sparkles also show
-- while the object outline mode is off). Held while on; switched off, the
-- value from before comes back. Graphics presets (graphicsQuality /
-- raidGraphicsQuality) reset the CVar: it is set again after each change.
-- The value from before is kept account-wide (GUI.db.global), so it survives
-- a reload and goes back even when another profile has the feature off.
-------------------------------------------------------------------------------
local _, GUI = ...
if not GUI.isForever then return end
local FV = GUI:GetModule("Forever")
if not FV then return end

local CV = GUI.CVars
local CVAR = "outlineModeShowLootEffectWhenDisabled"
local WATCHED = { graphicsquality = true, raidgraphicsquality = true, [CVAR:lower()] = true }

local QS = FV:RegisterFeature({
    key = "questSparkles",
    label = "Quest Sparkles",
    order = 85,
    desc = "Shows the sparkle effect on lootable quest objects and items in the world.",
    keywords = "quest item sparkle loot effect glow object outline",
    defaults = { enabled = false },
    available = function()
        if CV:Exists(CVAR) then return true end
        return false, "The quest sparkle option is not available in this client"
    end,
})

local function Store() return GUI.db and GUI.db.global end

local function Hold()
    local g = Store()
    if not (g and CV:Exists(CVAR)) then return end
    local cur = CV:Get(CVAR)
    if g.foreverSparklesPrev == nil then g.foreverSparklesPrev = cur or "0" end
    if not CV:Equal(cur, "1") then CV:Set(CVAR, "1") end
end

local function Release()
    local g = Store()
    if not (g and g.foreverSparklesPrev ~= nil) then return end
    local prev = g.foreverSparklesPrev
    g.foreverSparklesPrev = nil
    if CV:Exists(CVAR) and not CV:Equal(CV:Get(CVAR), prev) then CV:Set(CVAR, prev) end
end

-- a value held by a session that ended with the feature off: back at login
local releaser = {}
GUI:RegisterEvent("PLAYER_ENTERING_WORLD", releaser, function()
    GUI:UnregisterEvent("PLAYER_ENTERING_WORLD", releaser)
    if not QS.running then Release() end
end)

-- graphics presets reset the CVar: set it again (next frame, after the preset)
local queued = false
local function Reapply()
    if queued then return end
    queued = true
    C_Timer.After(0.2, function()
        queued = false
        if QS.running then Hold() end
    end)
end

function QS:Start()
    GUI:RegisterEvent("CVAR_UPDATE", self, function(_, _, name)
        if type(name) == "string" and WATCHED[name:lower()] then Reapply() end
    end)
end

function QS:Apply()
    Hold()
end

function QS:Stop()
    Release()
end

-------------------------------------------------------------------------------
-- Options (page tab)
-------------------------------------------------------------------------------
function QS:Sections(L, O)
    local r = O.Ref(self)
    local S = L:Section("Quest Sparkles")
    O.Note(S, "The sparkle effect on lootable quest objects and items in the world, also while the object outlines are off. "
        .. "Graphics presets reset it - it is set again after each. Switched off, your previous value comes back.")
    local ok, reason = self:IsAvailable()
    if not ok and reason then O.Note(S, "|cffff8800" .. reason .. ".|r") end
    S:Toggle("Enable Quest Sparkles", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
end
