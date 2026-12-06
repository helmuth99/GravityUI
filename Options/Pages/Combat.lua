-------------------------------------------------------------------------------
-- GravityUI v2 - Options: Global Settings > Combat
-- (runtime: Core\Combat.lua, CVar access: Core\CVars.lua)
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets

GUI.GlobalTabs = GUI.GlobalTabs or {}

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

local function PingColor(ms)
    if ms > 150 then return "|cffff6644" end
    if ms > 80 then return "|cffffcc44" end
    return "|cff44ff88"
end

local function CVarToggle(S, name, entry, enabledFn)
    local CV = GUI.CVars
    local t = S:Toggle(entry.label,
        function()
            local v = CV:GetBool(name)
            if entry.invert then return not v end
            return v
        end,
        function(v)
            if entry.invert then v = not v end
            CV:Set(name, v)
        end, entry.tip)
    if enabledFn then
        local base = t.Refresh
        function t:Refresh()
            base(self)
            W:SetEnabled(self, enabledFn())
        end
        t:Refresh()
    end
    return t
end

local function BuildCombat(content, width)
    local C = GUI.Combat
    local CV = GUI.CVars
    local L = W:Layout(content, width)

    -- Combat text --------------------------------------------------------------
    local resolved = {}
    for _, e in ipairs(C.TEXT) do resolved[e.key] = C:Resolve(e) end
    local any = false
    for _ in pairs(resolved) do any = true break end
    local scaleName = CV:First(C.TEXT_SCALE)
    if any or scaleName then
        local S = L:Section("Combat Text")
        for _, e in ipairs(C.TEXT) do
            local name = resolved[e.key]
            if name then
                local parentName = e.parent and resolved[e.parent]
                CVarToggle(S, name, e, parentName and function() return CV:GetBool(parentName) end or nil)
            end
        end
        if scaleName then
            S:Slider("Combat text size", 0.5, 2.5, 0.1,
                function() return CV:GetNumber(scaleName, 1) end,
                function(v) CV:Set(scaleName, v) end,
                "Size of the floating combat text in the 3D world.", "%.1f")
        end
    end

    -- Spell queue window ---------------------------------------------------------
    if CV:Exists(C.SQW) then
        local S = L:Section("Spell Queue Window")
        S:Toggle("Automatic (spec & latency)", function() return C:IsAuto() end,
            function(v) C:SetAuto(v) end,
            "Calculates the window from your latency and your specialization's playstyle. Recalculated at login, after loading screens and when you change spec. Saved per character.")
        local slider = S:Slider("Spell queue window", 0, 400, 10,
            function() return C:GetSQW() end,
            function(v) C:SetSQW(v) end,
            "How early (in ms) the next ability can be queued while a cast or the global cooldown is running. Rule of thumb: your ping + 100 ms.",
            "%d ms")
        local base = slider.Refresh
        function slider:Refresh()
            base(self)
            W:SetEnabled(self, not C:IsAuto())
        end
        slider:Refresh()

        local lineW = S:FullControlWidth(150)
        S:Custom("Latency", InfoLine(S, lineW, function()
            local ms = C:Ping()
            return ("%s%d ms|r   ·   spec: %s (%s)   ·   suggested: |cff44ff88%d ms|r"):format(
                PingColor(ms), ms, C:SpecName(), C:ProfileName(), C:OptimalSQW())
        end), true, "Suggested = what Automatic would use right now.")

        local setBtn = S:Button(nil, "Set ping + 100 ms", function()
            local v = C:PingPlus100()
            C:SetSQW(v)
            GUI:Printf("Spell queue window set to %d ms (ping %d ms + 100 ms).", v, C:Ping())
        end, nil, "Sets the window once to your current ping + 100 ms.")
        function setBtn:Refresh() W:SetEnabled(self, not C:IsAuto()) end
        setBtn:Refresh()
        local defBtn = S:Button(nil, "Blizzard default", function()
            local def = CV:Default(C.SQW)
            if def then C:SetSQW(tonumber(def)) end
        end, nil, "Back to Blizzard's default (400 ms).")
        function defBtn:Refresh() W:SetEnabled(self, not C:IsAuto()) end
        defBtn:Refresh()
    end

    -- Helpers -----------------------------------------------------------------
    local S
    for _, e in ipairs(C.HELPERS) do
        local name = C:Resolve(e)
        if name then
            S = S or L:Section("Combat Helpers")
            CVarToggle(S, name, e)
        end
    end
    local cam = C:Resolve(C.CAMERA)
    if cam then
        S = S or L:Section("Combat Helpers")
        S:Slider(C.CAMERA.label, C.CAMERA.min, C.CAMERA.max, C.CAMERA.step,
            function() return CV:GetNumber(cam, 1.9) end,
            function(v) CV:Set(cam, v) end, C.CAMERA.tip, "%.1f")
    end

    local notes = L:Section("Notes")
    notes:Custom(nil, W:Label(notes,
        "These options change game settings directly (the same ones as in Blizzard's options), so they apply to "
        .. "every profile. Options your game version doesn't have are hidden. Changes made in combat are applied "
        .. "when combat ends.",
        11, "textDim", notes:GetWidth() - 28), true)
    return L
end

GUI.GlobalTabs.combat = { key = "combat", label = "Combat", build = BuildCombat }
