-------------------------------------------------------------------------------
-- GravityUI - Options: Frame Mover (General | Windows)
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local T = GUI.Theme
local U = GUI.Utils
local FM = GUI:GetModule("FrameMover")
local DB = FM.DB

local TOGGLE_W, RESET_W = 34, 64

local function Toggle(S, label, key, tip, setter)
    return S:Toggle(label,
        function() return DB()[key] end,
        function(v)
            if setter then setter(v and true or false) else DB()[key] = v and true or false end
            FM:Changed()
        end,
        tip)
end

local function Note(L, title, text)
    local S = L:Section(title)
    S:Custom(nil, W:Label(S, text, 11, "textDim", S:GetWidth() - 28), true)
end

-------------------------------------------------------------------------------
-- General
-------------------------------------------------------------------------------
local function BuildGeneral(content, width)
    local L = W:Layout(content, width)
    local S = L:Section("Frame Mover")
    Toggle(S, "Remember positions", "remember",
        "Windows keep their place and scale across sessions. Off: until the next reload or logout.",
        function(v) FM:SetRemember(v) end)
    Toggle(S, "Keep windows on screen", "clamp",
        "A dragged window always stays fully on screen. Off: it may hang over the edge (its title bar stays reachable).")
    Toggle(S, "Scale with Ctrl + mouse wheel", "scaling",
        "Ctrl + mouse wheel over a title bar scales the window (50 - 200%).")
    Toggle(S, "Detect other Blizzard windows", "autoDetect",
        "Blizzard panels that are not in the window list become movable the first time they open.")
    Toggle(S, "Title bar hint", "hint",
        "Shows the mouse controls in a tooltip while hovering a title bar.")
    S:DangerButton("Reset all windows", "Reset all", function() FM:ResetAll() end,
        "Reset every window to Blizzard's position and scale?",
        "Every window goes back to Blizzard's position and scale.")

    Note(L, "How to use",
        "Left-drag the title bar of a Blizzard window to move it. Ctrl + Right-click the title bar resets the window, "
        .. "Ctrl + mouse wheel scales it. Windows opened for the first time are picked up as their addon loads, "
        .. "no reload needed.\n\n"
        .. "Protected windows (Group Finder, Talents & Spellbook, Guild & Communities, battleground scoreboard) "
        .. "can't be moved in combat; a position change asked for in combat is applied when combat ends. "
        .. "Turn off other window mover addons to avoid both fighting over the same window.")
    return L
end

-------------------------------------------------------------------------------
-- Windows
-------------------------------------------------------------------------------
local STATUS_TEXT = { lod = "loads on demand", missing = "not in this client", open = "open" }

local function RowLabel(e)
    local text = GUI:Tr(e.label)
    if FM:HasData(e.name) then
        local s = FM:GetScale(e.name)
        local what = s and GUI:Tr("moved, %d%%"):format(math.floor(s * 100 + 0.5)) or GUI:Tr("moved")
        text = ("%s  |cFF%s(%s)|r"):format(text, U.ToHex(T:Accent()), what)
    end
    local st = STATUS_TEXT[FM:WindowStatus(e)]
    if st then text = ("%s  |cFF808080%s|r"):format(text, GUI:Tr(st)) end
    return text
end

local function RowTip(e)
    local lines = { GUI:Tr("Frame: %s"):format(e.name) }
    if e.addon then lines[#lines + 1] = GUI:Tr("Loaded with: %s"):format(e.addon) end
    if e.secure then lines[#lines + 1] = GUI:Tr("Protected: not movable in combat.") end
    if e.auto then lines[#lines + 1] = GUI:Tr("Detected automatically.") end
    lines[#lines + 1] = GUI:Tr("Switch: let Frame Mover handle this window. Reset: back to Blizzard's position.")
    return table.concat(lines, "\n")
end

local function RowControl(S, e)
    local f = CreateFrame("Frame", nil, S)
    f:SetSize(TOGGLE_W + 10 + RESET_W, W.CONTROL_H)
    local tg = W:Toggle(f, nil,
        function() return FM:IsWindowEnabled(e.name) end,
        function(v) FM:SetWindowEnabled(e.name, v) end)
    tg:SetPoint("LEFT")
    local rb = W:Button(f, "Reset", RESET_W, W.CONTROL_H - 2, function() FM:ResetWindow(e.name) end)
    rb:SetPoint("RIGHT")
    function f:Refresh()
        tg:Refresh()
        W:SetEnabled(rb, FM:HasData(e.name))
        local cell = self:GetParent()
        if cell and cell.label then cell.label:SetText(RowLabel(e)) end
    end
    return f
end

local function BuildWindows(content, width)
    local L = W:Layout(content, width)
    for _, g in ipairs(FM.GROUPS) do
        local list = {}
        for _, e in ipairs(FM.WINDOWS) do
            if e.group == g.key then list[#list + 1] = e end
        end
        if #list > 0 then
            table.sort(list, function(a, b) return a.label < b.label end)
            local S = L:Section(g.label)
            for _, e in ipairs(list) do
                local ctrl = S:Custom(e.label, RowControl(S, e), false, RowTip(e))
                ctrl:Refresh()
            end
        end
    end
    Note(L, "Notes",
        "Load-on-demand windows show \"loads on demand\" until Blizzard loads them the first time you open them. "
        .. "\"Not in this client\" means the window does not exist in this game version. "
        .. "Switching a window off gives it back to Blizzard (its saved position is kept).")
    return L
end

GUI.Options:RegisterPage({
    key = "framemover", label = "Frame Mover", order = 59, group = "Modules",
    module = "FrameMover",
    desc = "Move Blizzard windows by dragging their title bar; positions are remembered per profile.",
    keywords = "frame mover move drag window windows panel blizzard position scale bank merchant character "
        .. "talents spellbook collections map professions auction housing great vault calendar",
    tabs = {
        { key = "general", label = "General", build = BuildGeneral },
        { key = "windows", label = "Windows", build = BuildWindows },
    },
})

-- a window detected for the first time joins the Windows list right away
function FM:OnWindowListChanged()
    local O = GUI.Options
    if O and O.frame and O.InvalidatePages then O:InvalidatePages() end
end
