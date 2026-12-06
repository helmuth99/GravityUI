-------------------------------------------------------------------------------
-- GravityUI - Options: Performance Monitor
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local PM = GUI:GetModule("PerformanceMonitor")
if not PM then return end
local G = PM.G

local function Apply() PM:ApplySettings(); PM:Refresh() end

local function Build(content, width)
    local L = W:Layout(content, width)
    if not PM:IsEnabled() then
        L:Text("|cffff5555The Performance Monitor is turned off.|r Use the power button next to \"Performance Monitor\" in the sidebar.")
    end

    local S = L:Section("Performance Monitor")
    S:Button(nil, "Open monitor", function() PM:Show() end, "primary", "Also: " .. GUI.slash .. " perf (window), " .. GUI.slash .. " perf start | stop (macros).")
    S:Button(nil, "Reset position", function() PM:ResetPosition() end)
    S:Toggle("Start on pull, stop when it ends", function() return G().auto end,
        function(v) G().auto = v and true or false; PM:UpdateAuto(); PM:Refresh() end,
        "Boss encounters and Mythic+ keys. The result stays in the window until Reset or the next start.")
    S:Skip()

    S = L:Section("Window")
    S:Slider("Rows", 5, 40, 1, function() return G().rows end, function(v) G().rows = v; Apply() end)
    S:Slider("Scale", 0.5, 2, 0.05, function() return G().scale end, function(v) G().scale = v; Apply() end)
    S:Slider("Opacity", 0.2, 1, 0.05, function() return G().alpha end, function(v) G().alpha = v; Apply() end)

    local r, a = PM.ROW_LIMITS, PM.ALL_LIMITS
    L:Text(("Traffic lights: a row is |cff4dd966green|r below %s ms per measured second and a slowest call below %s ms, "
        .. "|cffffc733yellow|r below %s ms/s and %s ms, otherwise |cffff5252red|r - the worse of both counts. "
        .. "The whole addon (header) uses %s / %s ms/s and its busiest frame %s / %s ms. One frame at 60 FPS is 16.7 ms.")
        :format(r[1], r[3], r[2], r[4], a[1], a[2], a[3], a[4]))
    L:Text("While nothing is measured the monitor costs nothing: measuring swaps GravityUI's event dispatcher for a timed one "
        .. "and puts it back afterwards. The window is only built when you open it; results are not saved.")
    return L
end

GUI.Options:RegisterPage({
    key = "perfmonitor", label = "Performance Monitor", order = 97, group = "Modules",
    module = "PerformanceMonitor",
    desc = "Small profiler window: which GravityUI module costs how much, live, also in raids and dungeons.",
    keywords = "performance monitor profiler profile cpu ms fps lag stutter debug measure",
    build = Build,
})
