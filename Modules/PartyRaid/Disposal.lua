-------------------------------------------------------------------------------
-- GravityUI v2 - Party & Raid: Blizzard group frames
--
-- Blizzard's compact raid / party frames are parked under a hidden parent
-- (plain widget SetParent, never Edit Mode's Lua overrides) and lose their
-- events. A post-hook on SetParent puts them back when Blizzard re-parents
-- them; protected frames are only touched out of combat. Nothing is replaced
-- and no keys are written onto Blizzard frames (state lives in weak tables).
-- PartyFrame itself is handled by oUF when our party header spawns
-- (events off + blocked roleset). Turning this off again needs a /reload.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
local U = GUI.Utils

local parked = U.WeakTable()
local hidden
local base

local function Base()
    if not base then
        local meta = getmetatable(CreateFrame("Frame")).__index
        base = { SetParent = meta.SetParent }
    end
    return base
end

local function Hidden()
    if not hidden then
        hidden = CreateFrame("Frame", "GravityUIv2_PRHiddenParent", UIParent)
        hidden:SetAllPoints(UIParent)
        hidden:Hide()
    end
    return hidden
end

local function Park(frame)
    if not frame or parked[frame] then return end
    if InCombatLockdown() and frame.IsProtected and frame:IsProtected() then
        GUI:RunOOC(function() Park(frame) end)
        return
    end
    parked[frame] = true
    pcall(frame.UnregisterAllEvents, frame)
    Base().SetParent(frame, Hidden())
    hooksecurefunc(frame, "SetParent", function(f, p)
        if p == hidden then return end
        GUI:RunOOC(function()
            if f:GetParent() ~= hidden then Base().SetParent(f, Hidden()) end
        end)
    end)
end
PR.ParkBlizzardFrame = Park

local function ParkRaid()
    local g = PR:G()
    if PR:L("raid").enabled and g.hideBlizzardRaid then
        Park(_G.CompactRaidFrameContainer)
    end
    -- the raid manager side panel is not touched here: Quality of Life >
    -- Autohide fades it (alpha only, independent of this parking)
end

local function ParkParty()
    local g = PR:G()
    if not (PR:L("party").enabled and g.hideBlizzardParty) then return end
    Park(_G.CompactPartyFrame)
end

function PR:DisposeBlizzard()
    if EventUtil and EventUtil.ContinueOnAddOnLoaded then
        EventUtil.ContinueOnAddOnLoaded("Blizzard_CompactRaidFrames", function()
            GUI:RunOOC(function() ParkRaid() ParkParty() end, "pr-dispose")
        end)
    end
    GUI:RunOOC(function() ParkRaid() ParkParty() end, "pr-dispose")
end

-- oUF disables Blizzard's party frames when a party header spawns; the
-- option "Hide Blizzard party frames" decides whether that may happen
function PR:WithBlizzardPartyKept(fn, ...)
    local oUF = GUI.oUF
    if self:G().hideBlizzardParty then return fn(...) end
    local orig = oUF.DisableBlizzard
    oUF.DisableBlizzard = function() end
    local ok, a = pcall(fn, ...)
    oUF.DisableBlizzard = orig
    if not ok then geterrorhandler()(a) end
    return a
end
