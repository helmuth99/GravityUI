-------------------------------------------------------------------------------
-- GravityUI - Forever: options
-- One tab per registered feature. The feature files build their own
-- sections (X:Sections(L, O, edit)) with the helpers below; the SAME
-- builders feed the Edit Mode panel of the feature's element (where the
-- panel adds "Position" itself), so both always edit the same values.
-- Getters resolve the profile lazily (profile switches / section resets);
-- every setter applies live through X:Refresh().
-------------------------------------------------------------------------------
local _, GUI = ...
if not GUI.isForever then return end
local FV = GUI:GetModule("Forever")
if not FV then return end

local W = GUI.Widgets

-------------------------------------------------------------------------------
-- Helpers handed to the feature builders (same shape as the Extras helpers)
-------------------------------------------------------------------------------
local O = {}
FV.O = O

function O.Ref(feature, ...)
    local path = { ... }
    return function()
        local t = feature:DB()
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end

function O.Get(ref, k) return function() return ref()[k] end end
function O.Set(feature, ref, k) return function(v) ref()[k] = v; feature:Refresh() end end
function O.CGet(ref, k)
    return function() local c = ref()[k] or { 1, 1, 1, 1 } return c[1], c[2], c[3], c[4] or 1 end
end
function O.CSet(feature, ref, k)
    return function(r, g, b, a) ref()[k] = { r, g, b, a or 1 }; feature:Refresh() end
end

function O.Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

-- page only: exact offsets of the element (the Edit Mode panel has its own)
function O.Position(L, feature)
    local key = feature.mover.key
    local S = L:Section("Position")
    if feature.ownPosition then O.Note(S, "Applies to the own element (Edit Mode).") end
    local function Pos() return GUI:GetMoverPosition(key) end
    local function Axis(axis)
        return function() local p = Pos() return p and p[axis] or 0 end,
            function(v)
                local p = Pos()
                if not p then return end
                p[axis] = v
                GUI:SetMoverPosition(key, p)
            end
    end
    local gx, sx = Axis("x")
    local gy, sy = Axis("y")
    S:Slider("Offset X", -1000, 1000, 1, gx, sx, "Offset from the anchor point (Edit Mode: drag or arrow keys).")
    S:Slider("Offset Y", -1000, 1000, 1, gy, sy)
    S:Button(nil, "Reset position", function() if Pos() then GUI:ResetMover(key) end end)
end

-------------------------------------------------------------------------------
-- Tabs
-------------------------------------------------------------------------------
local function Tab(feature, edit)
    return function(content, width)
        local L = W:Layout(content, width)
        if not feature:IsSupported() then
            L:Text("|cff888888" .. GUI.UNSUPPORTED_TEXT .. ".|r")
            return L
        end
        if feature.Sections then feature:Sections(L, O, edit) end
        if not edit and feature.mover and not feature.ownPosition then O.Position(L, feature) end
        return L
    end
end

function FV:EditTabs(feature)
    return { { key = feature.key, label = feature.label, build = Tab(feature, true) } }
end

for _, x in ipairs(FV.features) do
    if x.holder and x.mover then GUI:SetMoverSettings(x.mover.key, FV:EditTabs(x)) end
end

local tabs = {}
local keywords = { "forever classic helpers" }
for _, x in ipairs(FV.features) do
    tabs[#tabs + 1] = { key = x.key, label = x.label, build = Tab(x, false) }
    if x.keywords then keywords[#keywords + 1] = x.keywords end
end

-- while the Forever page is open the elements may show samples (FV.pageOpen)
local function SetPageOpen(on)
    on = on and true or false
    if FV.pageOpen == on then return end
    FV.pageOpen = on
    if FV:IsEnabled() then FV:Refresh() end
end

local hookedWindow = false
local function HookWindow()
    local f = GUI.Options and GUI.Options.frame
    if hookedWindow or not f then return end
    hookedWindow = true
    f:HookScript("OnHide", function() SetPageOpen(false) end)
end

GUI.Options:RegisterPage({
    key = "forever", label = "Forever", order = 96, group = "Modules",
    module = "Forever",
    desc = "WoW Forever helpers, each with its own switch: mana cost preview on the player frame, hunter pet happiness, surnames, "
        .. "uprank on the action bars, best quest reward, gathering skill in tooltips, map fade, auto companion.",
    keywords = table.concat(keywords, " "),
    tabs = tabs,
    onEnter = function() HookWindow(); SetPageOpen(true) end,
    onLeave = function() SetPageOpen(false) end,
})
