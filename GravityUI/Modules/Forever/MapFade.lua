-------------------------------------------------------------------------------
-- GravityUI - Forever: Map Fade
-- Two small world map helpers:
--   Fade while moving   the game's own map fade (CVar "mapFade": the map
--                       turns see-through while you move). Held while on;
--                       switched off, the value from before comes back.
--   Background opacity  the black behind the maximized world map
--                       (WorldMapFrame.BlackoutFrame) at the chosen opacity.
-- The CVar goes through GUI.CVars (out of combat). The value from before is
-- kept account-wide (GUI.db.global), so it survives a reload and goes back
-- even when another profile has the feature off. The background only gets
-- SetAlpha (no protected call); the world map loads on demand, so this waits
-- for Blizzard_WorldMap when needed.
-------------------------------------------------------------------------------
local _, GUI = ...
if not GUI.isForever then return end
local FV = GUI:GetModule("Forever")
if not FV then return end

local CV = GUI.CVars
local CVAR = "mapFade"

local MF = FV:RegisterFeature({
    key = "mapFade",
    label = "Map Fade",
    order = 80,
    desc = "Fades the world map while you move and sets the opacity of the black behind the maximized map.",
    keywords = "world map fade moving transparent opacity blackout background",
    defaults = {
        enabled = false,
        fade = true,            -- hold the mapFade CVar on
        blackout = false,       -- own opacity for the black behind the maximized map
        blackoutAlpha = 0.4,    -- 0 - 1
    },
})

-------------------------------------------------------------------------------
-- CVar: hold / give back
-------------------------------------------------------------------------------
local function Store()
    local g = GUI.db and GUI.db.global
    return g
end

local function HoldFade()
    local g = Store()
    if not (g and CV:Exists(CVAR)) then return end
    local cur = CV:Get(CVAR)
    if g.foreverMapFadePrev == nil then g.foreverMapFadePrev = cur or "0" end
    if not CV:Equal(cur, "1") then CV:Set(CVAR, "1") end
end

local function ReleaseFade()
    local g = Store()
    if not (g and g.foreverMapFadePrev ~= nil) then return end
    local prev = g.foreverMapFadePrev
    g.foreverMapFadePrev = nil
    if CV:Exists(CVAR) and not CV:Equal(CV:Get(CVAR), prev) then CV:Set(CVAR, prev) end
end

-- a value held by a session that ended with the feature off (other profile,
-- module off): give it back once at login
local releaser = {}
GUI:RegisterEvent("PLAYER_ENTERING_WORLD", releaser, function()
    GUI:UnregisterEvent("PLAYER_ENTERING_WORLD", releaser)
    if not (MF.running and MF:DB().fade) then ReleaseFade() end
end)

-------------------------------------------------------------------------------
-- Background behind the maximized map
-------------------------------------------------------------------------------
local touched = false     -- the alpha is ours (set back to 1 when done)
local hookedShow = false

local function Blackout()
    local map = rawget(_G, "WorldMapFrame")
    local b = map and map.BlackoutFrame
    if not b then return nil end
    return b.Blackout or b
end

local function ApplyBlackout()
    local tex = Blackout()
    if not tex then return false end
    local db = MF:DB()
    if MF.running and db.blackout then
        local a = tonumber(db.blackoutAlpha) or 0.4
        tex:SetAlpha(math.max(0, math.min(1, a)))
        touched = true
    elseif touched then
        tex:SetAlpha(1)
        touched = false
    end
    return true
end

local function HookMap()
    if hookedShow then return end
    local map = rawget(_G, "WorldMapFrame")
    if not (map and map.HookScript) then return end
    hookedShow = true
    -- re-applied on every open (the map may rebuild its frames)
    map:HookScript("OnShow", function()
        if MF.running or touched then ApplyBlackout() end
    end)
end

local function WatchMapLoad()
    GUI:RegisterEvent("ADDON_LOADED", MF, function(_, _, name)
        if name ~= "Blizzard_WorldMap" and not rawget(_G, "WorldMapFrame") then return end
        if not Blackout() then return end
        GUI:UnregisterEvent("ADDON_LOADED", MF)
        HookMap()
        ApplyBlackout()
    end)
end

-------------------------------------------------------------------------------
-- Feature lifecycle
-------------------------------------------------------------------------------
function MF:Apply()
    if self:DB().fade then HoldFade() else ReleaseFade() end
    if self:DB().blackout or touched then
        if Blackout() then
            HookMap()
            ApplyBlackout()
        else
            WatchMapLoad()
        end
    end
end

function MF:Stop()
    ReleaseFade()
    if touched then ApplyBlackout() end
end

-------------------------------------------------------------------------------
-- Options (page tab)
-------------------------------------------------------------------------------
function MF:Sections(L, O)
    local r = O.Ref(self)
    local W = GUI.Widgets
    local S = L:Section("Map Fade")
    O.Note(S, "World map helpers: the game's own fade while you move (no Blizzard options page offers it) "
        .. "and the opacity of the black behind the maximized map.")
    S:Toggle("Enable Map Fade", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    local function on() return r().enabled end

    S = L:Section("Fade")
    S:DependsOn(S:Toggle("Fade the map while moving", O.Get(r, "fade"), O.Set(self, r, "fade"),
        "Sets the game's \"mapFade\" option while on; switched off, your previous value comes back."), on)
    if not CV:Exists(CVAR) then O.Note(S, "|cffff8800The map fade option is not available in this client.|r") end

    S = L:Section("Background")
    S:DependsOn(S:Toggle("Own background opacity", O.Get(r, "blackout"), O.Set(self, r, "blackout"),
        "The black behind the maximized world map at your opacity (0 = the game world shows through)."), on)
    S:DependsOn(S:Slider("Opacity", 0, 1, 0.05, O.Get(r, "blackoutAlpha"), O.Set(self, r, "blackoutAlpha"), nil, W.PCT),
        function() return r().enabled and r().blackout end)
end
