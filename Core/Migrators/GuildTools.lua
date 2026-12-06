-------------------------------------------------------------------------------
-- GravityUI v2 - Migration: Guild Tools
--
--   v1: uiimprovements.tools (Features > Guildtools)
--         guildInviteRanks = { [rankIndex] = true }   (0 = Guild Master)
--         autoAssistNames  = "A, B-Realm, C"          (comma separated)
--         autoTankNames    = "..."                    (never used by v1)
--   The external suite has no guild tools: no fromEUI.
--
-- v1 promoted the listed players whenever names were set, so autoAssist is
-- switched on when the list is not empty. replacesAddons stays empty: v1 is
-- turned off by the import itself, not per module.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H

local MAX_RANKS = 10

local function Trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- "A, B - Realm; c" -> { "A", "B-Realm", "C" } (no duplicates)
local function ParseNames(text)
    local out, seen = {}, {}
    if type(text) ~= "string" then return out end
    for raw in text:gmatch("[^,;\n]+") do
        local n = Trim(raw):gsub("%s*%-%s*", "-")
        n = n:gsub("^%l", string.upper)
        local k = n:lower()
        if n ~= "" and not n:find("^%-") and not seen[k] then
            seen[k] = true
            out[#out + 1] = n
        end
    end
    return out
end

local function FromV1(v1, out, ctx)
    local ui = type(v1.uiimprovements) == "table" and v1.uiimprovements or nil
    local tools = ui and type(ui.tools) == "table" and ui.tools or nil
    if not tools then return end        -- v1 defaults: nothing selected
    local gt = H.Section(out, "guildtools")

    -- invite ranks (v1 stored 0-based rank indices, saved as a sparse array)
    local ranks = {}
    local n = 0
    if type(tools.guildInviteRanks) == "table" then
        for k, v in pairs(tools.guildInviteRanks) do
            local i = tonumber(k)
            if v and i and i >= 0 and i < MAX_RANKS and i == math.floor(i) then
                ranks[i] = true
                n = n + 1
            end
        end
    end
    gt.ranks = ranks
    ctx:Mapped("guildtools", "uiimprovements.tools.guildInviteRanks", ("guildtools.ranks (%d ranks)"):format(n))

    -- assistants: comma list -> list, the feature was always on while names were set
    local names = ParseNames(tools.autoAssistNames)
    gt.assist = names
    gt.autoAssist = #names > 0
    ctx:Mapped("guildtools", "uiimprovements.tools.autoAssistNames",
        ("guildtools.assist (%d names) + guildtools.autoAssist"):format(#names))

    if type(tools.autoTankNames) == "string" and Trim(tools.autoTankNames) ~= "" then
        ctx:Unmapped("guildtools", "uiimprovements.tools.autoTankNames",
            "main tank assignment is protected by the game (SetPartyAssignment) - v1 stored the list but never used it")
    end
end

GUI:RegisterMigrator("guildtools", {
    label = "Guild Tools",
    order = 57,
    available = function() return GUI.defaults.profile.guildtools ~= nil end,
    fromV1 = FromV1,
    replacesAddons = {},
})
