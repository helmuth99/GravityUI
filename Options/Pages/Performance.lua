-------------------------------------------------------------------------------
-- GravityUI - Options: Global Settings > Performance
-- (runtime: Core\Performance.lua, CVar access: Core\CVars.lua)
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets

GUI.GlobalTabs = GUI.GlobalTabs or {}

local GREEN, ORANGE, DIM = "|cff33dd77", "|cffff9933", "|cff8a8f99"

-- Slider drags would write the CVar on every tick (render scale reallocates
-- each time): keep the latest value and write it once the drag settles. The
-- getter returns the pending value so refreshes don't snap the slider back.
local pendingCVar = {}
local function DeferredGet(cvar, default)
    return function()
        local p = pendingCVar[cvar]
        if p ~= nil then return p end
        return GUI.CVars:GetNumber(cvar, default)
    end
end
local function DeferredSet(cvar)
    return function(v)
        local first = pendingCVar[cvar] == nil
        pendingCVar[cvar] = v
        if not first then return end
        C_Timer.After(0.3, function()
            local val = pendingCVar[cvar]
            pendingCVar[cvar] = nil
            if val ~= nil then GUI.CVars:Set(cvar, val) end
        end)
    end
end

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

-- Button that needs a second click within 4 seconds (destructive actions)
local function ConfirmButton(S, label, text, fn, tip)
    local b
    local armed = false
    b = S:Button(label, text, function()
        if not armed then
            armed = true
            b.text:SetText("Click again")
            C_Timer.After(4, function()
                if armed then
                    armed = false
                    b.text:SetText(text)
                end
            end)
            return
        end
        armed = false
        b.text:SetText(text)
        fn()
    end, "danger", tip)
    return b
end

local function BuildPerformance(content, width)
    local P = GUI.Performance
    local CV = GUI.CVars
    local L = W:Layout(content, width)

    -- Presets -------------------------------------------------------------------
    local S = L:Section("Graphics Preset")
    local textW = S:GetWidth() - 28
    S:Dropdown("Preset", P:PresetItems(),
        function() return P:Selected().key end,
        function(v) P:Select(v) end,
        "The preset that is compared below and applied with the button.")
    S:Button(nil, "Apply preset", function()
        P:ApplyPreset(P:Selected().key)
    end, "primary", "Writes the preset's graphics settings. Your current settings are backed up first (once), so Restore can bring them back.")

    local desc = W:Label(S, "", 11, "textDim", textW)
    function desc:Refresh()
        self.text:SetText(P:Selected().desc)
    end
    desc:Refresh()
    S:Custom(nil, desc, true)

    S:Custom("Status", InfoLine(S, S:FullControlWidth(150), function()
        local m, t = P:Compare()
        if t == 0 then return DIM .. "No graphics settings available.|r" end
        local state
        if m == t then
            state = GREEN .. ("All %d settings match %s.|r"):format(t, P:Selected().label)
        else
            state = ORANGE .. ("%d of %d settings differ from %s.|r"):format(t - m, t, P:Selected().label)
        end
        if P:HasBackup() then state = state .. DIM .. "   ·   backup saved|r" end
        return state
    end), true)

    local restore = S:Button("Previous settings", "Restore", function()
        P:Restore()
    end, nil, "Writes back the settings you had before the first preset was applied, then deletes the backup.")
    function restore:Refresh() W:SetEnabled(self, P:HasBackup()) end
    restore:Refresh()
    ConfirmButton(S, "Blizzard defaults", "Reset", function() P:ResetToBlizzard() end,
        "Sets every graphics setting listed below to Blizzard's default. Your current values are backed up first, Restore brings them back.")

    -- Current vs preset ----------------------------------------------------------
    for _, g in ipairs(P.GROUPS) do
        local list = P:Available(g.key)
        if #list > 0 then
            local sec = L:Section(g.label)
            for _, s in ipairs(list) do
                local line = InfoLine(sec, 190, function()
                    local cur = CV:Get(s.cvar)
                    local want = P:Selected().values[s.cvar]
                    local curText = P:Display(s, cur)
                    if not want then return curText end
                    if CV:Equal(cur, want) then return GREEN .. curText .. "|r" end
                    return ORANGE .. curText .. "|r" .. DIM .. "  →  " .. P:Display(s, want) .. "|r"
                end, 11)
                sec:Custom(s.label, line, false, "Current value (green = matches the preset, orange = differs; the arrow shows the preset's value).")
            end
        end
    end

    -- Frame rate limits --------------------------------------------------------
    local limits = {}
    for _, lim in ipairs(P.LIMITS) do
        if CV:Exists(lim.toggle) and CV:Exists(lim.value) then limits[#limits + 1] = lim end
    end
    if #limits > 0 then
        local sec = L:Section("Frame Rate Limits")
        for _, lim in ipairs(limits) do
            sec:Toggle(lim.label, function() return CV:GetBool(lim.toggle) end,
                function(v) CV:Set(lim.toggle, v) end, lim.tip)
            local sl = sec:Slider("Limit", lim.min, lim.max, lim.step,
                DeferredGet(lim.value, lim.max),
                DeferredSet(lim.value), nil, "%d fps")
            local base = sl.Refresh
            function sl:Refresh()
                base(self)
                W:SetEnabled(self, CV:GetBool(lim.toggle))
            end
            sl:Refresh()
        end
    end

    -- Image -----------------------------------------------------------------------
    local image = {
        { cvar = "renderScale", label = "Render scale", min = 0.33, max = 2, step = 0.01, fmt = "%.2f",
          tip = "Resolution the 3D world is rendered at (1.00 = native). Lower values raise FPS, the interface stays sharp." },
        { cvar = "Contrast", label = "Contrast", min = 0, max = 100, step = 1, fmt = "%d" },
        { cvar = "Brightness", label = "Brightness", min = 0, max = 100, step = 1, fmt = "%d" },
        { cvar = "Gamma", label = "Gamma", min = 0.3, max = 2.8, step = 0.05, fmt = "%.2f" },
    }
    local sec
    for _, it in ipairs(image) do
        if CV:Exists(it.cvar) then
            sec = sec or L:Section("Image")
            sec:Slider(it.label, it.min, it.max, it.step,
                DeferredGet(it.cvar, it.min),
                DeferredSet(it.cvar), it.tip, it.fmt)
        end
    end
    if CV:Exists("ResampleAlwaysSharpen") then
        sec = sec or L:Section("Image")
        sec:Toggle("Image sharpening", function() return CV:GetBool("ResampleAlwaysSharpen") end,
            function(v) CV:Set("ResampleAlwaysSharpen", v) end,
            "Sharpens the picture, most useful with a render scale below 1.00.")
    end

    -- Notes -------------------------------------------------------------------
    local notes = L:Section("Notes")
    notes:Custom(nil, W:Label(notes,
        "Every value is read live from the game, so changes in Blizzard's settings show up here. Graphics settings "
        .. "are saved by the game for this computer; the backup is account-wide. Nothing is changed in combat and "
        .. "nothing is re-applied at login. Some changes need a moment (or a /reload) before the GPU picks them up.",
        11, "textDim", textW), true)
    notes:Button(nil, "Open Performance Monitor", function()
        local PM = GUI:GetModule("PerformanceMonitor")
        if PM then PM:Show() end
    end, nil, "How much CPU time each GravityUI module uses (Modules > Performance Monitor).")

    return L
end

GUI.GlobalTabs.performance = { key = "performance", label = "Performance", build = BuildPerformance }
