-------------------------------------------------------------------------------
-- GravityUI - Extras: options
-- One tab per registered extra. The extra files build their own sections
-- (X:Sections(L, O, edit)) with the helpers below; the SAME builders feed the
-- Edit Mode panel of the extra's element (where the panel adds "Position"
-- itself), so both always edit the same values.
-- Getters resolve the profile lazily (profile switches / section resets);
-- every setter applies live through X:Refresh().
-------------------------------------------------------------------------------
local _, GUI = ...
local EX = GUI:GetModule("Extras")
if not EX then return end

local W = GUI.Widgets

-------------------------------------------------------------------------------
-- Helpers handed to the extra builders
-------------------------------------------------------------------------------
local O = {}
EX.O = O

function O.Ref(extra, ...)
    local path = { ... }
    return function()
        local t = extra:DB()
        for _, k in ipairs(path) do t = t[k] end
        return t
    end
end

function O.Get(ref, k) return function() return ref()[k] end end
function O.Set(extra, ref, k) return function(v) ref()[k] = v; extra:Refresh() end end
function O.CGet(ref, k)
    return function() local c = ref()[k] or { 1, 1, 1, 1 } return c[1], c[2], c[3], c[4] or 1 end
end
function O.CSet(extra, ref, k)
    return function(r, g, b, a) ref()[k] = { r, g, b, a or 1 }; extra:Refresh() end
end

function O.Note(S, text)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

-- page only: exact offsets of the element (the Edit Mode panel has its own)
function O.Position(L, extra)
    local key = extra.mover.key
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
    S:Slider("Offset X", -1000, 1000, 1, gx, sx, "Offset from the anchor point (Edit Mode: drag or arrow keys).")
    S:Slider("Offset Y", -1000, 1000, 1, gy, sy)
    S:Button(nil, "Reset position", function() if Pos() then GUI:ResetMover(key) end end)
end

-------------------------------------------------------------------------------
-- Tabs
-------------------------------------------------------------------------------
-- extra.dynamic: the tab can rebuild itself (lists that grow / shrink);
-- X:Sections gets the rebuild handle as 4th argument
local function DynamicTab(extra, edit)
    return function(content, width)
        local D = {}
        function D:Rebuild()
            if self.page then self.page:Hide() end
            local page = CreateFrame("Frame", nil, content)
            page:SetPoint("TOPLEFT")
            page:SetWidth(width + 16)
            local L = W:Layout(page, width)
            if not extra:IsSupported() then
                L:Text("|cff888888" .. GUI.UNSUPPORTED_TEXT .. ".|r")
            else
                extra:Sections(L, O, edit, self)
                if not edit and extra.mover then O.Position(L, extra) end
            end
            L:CloseSection()
            content:SetHeight(page:GetHeight())
            self.page, self.L = page, L
        end
        function D:Refresh()
            if self.L then self.L:Refresh() end
        end
        D:Rebuild()
        return D
    end
end

local function Tab(extra, edit)
    if extra.dynamic and extra.Sections then return DynamicTab(extra, edit) end
    return function(content, width)
        local L = W:Layout(content, width)
        if not extra:IsSupported() then
            L:Text("|cff888888" .. GUI.UNSUPPORTED_TEXT .. ".|r")
            return L
        end
        if extra.Sections then extra:Sections(L, O, edit) end
        if not edit and extra.mover then O.Position(L, extra) end
        return L
    end
end

function EX:EditTabs(extra)
    return { { key = extra.key, label = extra.label, build = Tab(extra, true) } }
end

for _, x in ipairs(EX.extras) do
    if x.holder and x.mover then GUI:SetMoverSettings(x.mover.key, EX:EditTabs(x)) end
end

local tabs = {}
local keywords = { "extras misc miscellaneous small features" }
for _, x in ipairs(EX.extras) do
    tabs[#tabs + 1] = { key = x.key, label = x.label, build = Tab(x, false) }
    if x.keywords then keywords[#keywords + 1] = x.keywords end
end

GUI.Options:RegisterPage({
    key = "extras", label = "Extras", order = 95, group = "Modules",
    module = "Extras",
    desc = "Small standalone extras, each with its own switch: Liquid Luster potion bar, Quick Salvage, Flight Timer, Secondary Stats window, Waypoint Arrow (/way).",
    keywords = table.concat(keywords, " "),
    tabs = tabs,
})
