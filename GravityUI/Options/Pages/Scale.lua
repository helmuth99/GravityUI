-------------------------------------------------------------------------------
-- GravityUI - Options: Global Settings > UI Scale
-- (runtime: Core\Scale.lua)
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local T = GUI.Theme
local U = GUI.Utils

GUI.GlobalTabs = GUI.GlobalTabs or {}

-- one line of text that re-reads its value on every refresh
local function InfoLine(parent, width, fn, size)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 18)
    local fs = W:Text(f, size or 12)
    fs:SetPoint("LEFT")
    fs:SetWidth(width)
    function f:Refresh() fs:SetText(fn() or "") end
    f:Refresh()
    return f
end

local function ModeText()
    local S = GUI.Scale
    local mode = S:GetMode()
    if mode == "pixel" then return "Auto (pixel perfect, follows your resolution)" end
    if mode == "custom" then
        local key = S:ActivePresetKey()
        for _, p in ipairs(S.PRESETS) do
            if p.key == key then return "Preset: " .. p.label end
        end
        return ("Custom (%.4f)"):format(S:GetCustomScale())
    end
    return "Blizzard (GravityUI does not change the scale)"
end

local function BuildScale(content, width)
    local S = GUI.Scale
    local L = W:Layout(content, width)
    local pending      -- slider value not applied yet

    -- Current state -----------------------------------------------------------
    local sec = L:Section("Current")
    local lineW = sec:FullControlWidth(150)
    sec:Custom("Screen", InfoLine(sec, lineW, function()
        local w, h = S:ScreenSize()
        return ("%d × %d physical pixels"):format(w, h)
    end), true)
    sec:Custom("Active scale", InfoLine(sec, lineW, function()
        return ("%.4f   ·   %s"):format(S:Current(), ModeText())
    end), true)
    sec:Custom("Pixel factor", InfoLine(sec, lineW, function()
        local f = S:PixelFactor()
        local state = S:IsPixelPerfect() and T:AccentText("pixel perfect")
            or "|cffff9933not pixel perfect: 1px borders may look uneven|r"
        return ("1 UI unit = %.3f physical px   ·   %s"):format(f, state)
    end), true, "How many screen pixels one unit of the interface covers. Whole numbers keep 1px borders crisp.")

    -- Presets -------------------------------------------------------------------
    sec = L:Section("Presets")
    local rowW = sec:GetWidth() - 28
    local row = CreateFrame("Frame", nil, sec)
    row:SetSize(rowW, 26)
    local defs = {}
    for _, p in ipairs(S.PRESETS) do
        defs[#defs + 1] = { key = p.key, label = p.label, tip = p.tip, fn = function() S:ApplyPreset(p.key) end }
    end
    defs[#defs + 1] = { key = "auto", label = "Auto", fn = function() S:SetMode("pixel") end,
        tip = "Pixel perfect for your resolution: 768 ÷ screen height. Follows resolution changes automatically." }
    local gap = 6
    local bw = math.floor((rowW - gap * (#defs - 1)) / #defs)
    local buttons = {}
    for i, def in ipairs(defs) do
        local b = W:Button(row, def.label, bw, 24, function()
            def.fn()
            pending = nil
            GUI:NotifySettingsChanged()
        end)
        b:SetPoint("LEFT", (i - 1) * (bw + gap), 0)
        W:SetTooltip(b, def.label, def.tip)
        b.presetKey = def.key
        buttons[#buttons + 1] = b
    end
    function row:Refresh()
        local active = S:ActivePresetKey()
        for _, b in ipairs(buttons) do
            if b.presetKey == active then b.text:SetTextColor(T:Accent()) else b.text:SetTextColor(T:Color("text")) end
        end
    end
    row:Refresh()
    sec:Custom(nil, row, true)
    sec:Custom(nil, W:Label(sec, "GravityUI layout (0.64) matches GravityUI Standard and the community profiles. The other presets are pixel perfect for their resolution; Auto picks the right one for your screen.",
        11, "textDim", rowW), true)

    -- Custom --------------------------------------------------------------------
    sec = L:Section("Custom Scale")
    local function Current()
        if pending then return pending end
        if S:GetMode() == "custom" then return S:GetCustomScale() end
        return U.Round(S:Current(), 3)
    end
    sec:Slider("Global UI scale", S.MIN, S.MAX, 0.001, Current,
        function(v) pending = v end,
        "Pick a value, then press Apply. Values below 0.64 are applied by GravityUI on every login (Blizzard's own setting stops at 0.64).",
        "%.3f")
    sec:Button(nil, "Apply", function()
        S:SetMode("custom", Current())
        pending = nil
    end, "primary", "Use the slider value as a fixed UI scale.")
    sec:Custom("Pixel perfect value", InfoLine(sec, 200, function()
        local _, h = S:ScreenSize()
        return ("768 ÷ %d = %.4f"):format(h, S:PixelPerfectScale())
    end))
    sec:Button(nil, "Use Blizzard's scale", function()
        pending = nil
        S:SetMode("off")
    end, nil, "GravityUI stops managing the UI scale. Blizzard's setting (Options > Graphics > UI Scale) is used again.")

    -- Notes -------------------------------------------------------------------
    sec = L:Section("Notes")
    sec:Custom(nil, W:Label(sec,
        "The UI scale is account-wide: every character and profile uses it. It is applied out of combat and again "
        .. "whenever the resolution or Blizzard's UI scale changes. Inside Blizzard's range (0.64 - 1.15) the game "
        .. "setting is kept in sync, so loading screens match.",
        11, "textDim", rowW), true)

    return L
end

GUI.GlobalTabs.scale = { key = "scale", label = "UI Scale", build = BuildScale }
