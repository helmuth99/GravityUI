-------------------------------------------------------------------------------
-- GravityUI v2 - Combat Alerts: options
-- One tab per registered alert type (Pet | Combat Status | Deaths). The alert
-- files build their own sections (A:Sections(L, O, edit)) with the helpers
-- below; the SAME builders feed the Edit Mode panel of each element (where
-- the panel adds "Position" itself), so both always edit the same values.
-- Getters resolve the profile lazily (profile switches / section resets);
-- every setter applies live through A:Refresh().
-------------------------------------------------------------------------------
local _, GUI = ...
local CA = GUI:GetModule("CombatAlerts")
if not CA then return end

local W = GUI.Widgets
local T = GUI.Theme

-------------------------------------------------------------------------------
-- Helpers handed to the alert builders
-------------------------------------------------------------------------------
local O = {}
CA.O = O

function O.Ref(alert, ...)
    local path = { ... }
    return function()
        local t = alert:DB()
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end

function O.Get(ref, k) return function() return ref()[k] end end
function O.Set(alert, ref, k) return function(v) ref()[k] = v; alert:Refresh() end end
function O.CGet(ref, k)
    return function() local c = ref()[k] or { 1, 1, 1, 1 } return c[1], c[2], c[3], c[4] or 1 end
end
function O.CSet(alert, ref, k)
    return function(r, g, b, a) ref()[k] = { r, g, b, a or 1 }; alert:Refresh() end
end

function O.Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

-- one line of text that re-reads fn() whenever settings change
function O.Status(S, fn)
    local width = S:GetWidth() - 28
    local f = CreateFrame("Frame", nil, S)
    f:SetSize(width, 18)
    local fs = W:Text(f, 12)
    fs:SetPoint("LEFT")
    fs:SetWidth(width)
    fs:SetJustifyH("LEFT")
    function f:Refresh() fs:SetText(fn() or "") end
    f:Refresh()
    f.layoutHeight = 18
    return f
end

-- font override chain: font ("" = theme font), outline ("global" = outlined), size
function O.Font(S, alert, ref, minSize, maxSize)
    S:Dropdown("Font", function() return T:FontOverrideItems() end, O.Get(ref, "font"), O.Set(alert, ref, "font"),
        "Global font = the theme font (Global Settings > Theme).")
    S:Dropdown("Outline", T.OUTLINE_OVERRIDE_ITEMS, O.Get(ref, "outline"), O.Set(alert, ref, "outline"),
        "Global outline keeps the text outlined like every screen alert.")
    S:Slider("Font size", minSize or 10, maxSize or 60, 1, O.Get(ref, "size"), O.Set(alert, ref, "size"))
end

local function SoundItems()
    local out = { { value = "None", text = "None" } }
    for _, it in ipairs(W:MediaItems("sound")) do out[#out + 1] = it end
    return out
end

-- sound dropdown: plays the chosen sound once
function O.Sound(S, alert, ref, key, label, tip)
    S:Dropdown(label or "Sound", SoundItems, O.Get(ref, key), function(v)
        ref()[key] = v
        CA:PlaySound(v, ref().soundChannel)
        alert:Refresh()
    end, tip)
end

-- page only: exact offsets of the element (the Edit Mode panel has its own)
function O.Position(L, alert)
    local key = alert.mover.key
    local S = L:Section("Position")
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
    S:Slider("X offset", -1000, 1000, 1, gx, sx, "Offset from the anchor point (Edit Mode: drag or arrow keys).")
    S:Slider("Y offset", -1000, 1000, 1, gy, sy)
    S:Button(nil, "Reset position", function() if Pos() then GUI:ResetMover(key) end end)
    S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end)
end

-------------------------------------------------------------------------------
-- Tabs
-------------------------------------------------------------------------------
local function Tab(alert, edit)
    return function(content, width)
        local L = W:Layout(content, width)
        if not CA:IsEnabled() then
            L:Text("|cffff5555The Combat Alerts module is disabled.|r Use the power button next to \"Combat Alerts\" in the sidebar.")
        end
        alert:Sections(L, O, edit)
        if not edit then O.Position(L, alert) end
        return L
    end
end

function CA:EditTabs(alert)
    return { { key = alert.key, label = alert.label, build = Tab(alert, true) } }
end

for _, a in ipairs(CA.alerts) do
    if a.holder then GUI:SetMoverSettings(a.mover.key, CA:EditTabs(a)) end
end

local tabs = {}
for _, a in ipairs(CA.alerts) do
    tabs[#tabs + 1] = { key = a.key, label = a.label, build = Tab(a, false) }
end

GUI.Options:RegisterPage({
    key = "combatalerts", label = "Combat Alerts", order = 52, group = "Modules",
    module = "CombatAlerts",
    desc = "Pet warnings (dead, missing, not attacking), +Combat / -Combat text and group death announcements.",
    keywords = "combat alerts pet warning summon pet dead missing not attacking hunter warlock unholy frost mage "
        .. "water elemental combat status +combat -combat enter leave combat death announcer deaths died group raid "
        .. "indicators sound",
    tabs = tabs,
})
