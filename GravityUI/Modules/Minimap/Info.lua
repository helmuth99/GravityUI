-------------------------------------------------------------------------------
-- GravityUI - Minimap: info texts
--   zone text, clock (+ time / reset / lockout / Great Vault tooltip),
--   coordinates, performance (FPS + latency) and instance difficulty text.
-- All texts are own frames on the map overlay; their positions use the same
-- point / offset format as the Blizzard elements (arrange mode moves them).
-- Fonts follow theme -> module font -> per-text override; the font is always
-- set before the first SetText.
-------------------------------------------------------------------------------
local _, GUI = ...
local MM = GUI:GetModule("Minimap")
local U = GUI.Utils
local T = GUI.Theme

local issecretvalue = issecretvalue or function() return false end

MM.TEXTS = {
    { key = "zone",       label = "Zone Text" },
    { key = "clock",      label = "Clock" },
    { key = "coords",     label = "Coordinates" },
    { key = "fps",        label = "Performance" },
    { key = "difficulty", label = "Difficulty Text" },
}

local frames = {}   -- key -> text frame (own)
local updaters = {} -- key -> fn(frame, cfg)

MM.ARRANGE_TEXTS = MM.ARRANGE_TEXTS or {}
for _, t in ipairs(MM.TEXTS) do
    MM.ARRANGE_TEXTS[#MM.ARRANGE_TEXTS + 1] = { key = t.key, label = t.label, frame = function() return frames[t.key] end }
end

local function Safe(v)
    if v == nil or issecretvalue(v) then return nil end
    return v
end

local function JustifyFor(point)
    if point:find("LEFT") then return "LEFT" end
    if point:find("RIGHT") then return "RIGHT" end
    return "CENTER"
end

-- set text and size the frame around it (zone text spans the map width)
local function SetText(f, text)
    local fs = f.fs
    if f.lastText == text then return end
    f.lastText = text
    fs:SetText(text or "")
    if f.key == "zone" then return end
    local w = math.max(fs:GetUnboundedStringWidth() + 4, 8)
    f:SetWidth(w)
end

-------------------------------------------------------------------------------
-- Colors
-------------------------------------------------------------------------------
local DIFF_COLORS = {
    normal = { 0.12, 1, 0 }, heroic = { 0, 0.44, 0.87 }, mythic = { 0.64, 0.21, 0.93 },
    mplus = { 1, 0.5, 0 }, lfr = { 0.62, 0.62, 0.62 }, tw = { 0, 0.8, 1 }, delve = { 0.9, 0.8, 0.5 },
    story = { 0.8, 0.8, 0.8 },
}

local function TextColor(cfg, category)
    local mode = cfg.colorMode
    if mode == "accent" then return T:Accent() end
    if mode == "class" then
        local _, class = UnitClass("player")
        return U.ClassColor(class)
    end
    if mode == "pvp" then
        local ok, pvpType = pcall(C_PvP.GetZonePVPInfo)
        pvpType = ok and Safe(pvpType) or nil
        local c = pvpType and cfg.pvp and cfg.pvp[pvpType]
        if not c and (pvpType == "combat") then c = cfg.pvp and cfg.pvp.hostile end
        if c then return c[1], c[2], c[3] end
    end
    if mode == "difficulty" then
        local c = category and DIFF_COLORS[category]
        if c then return c[1], c[2], c[3] end
    end
    local c = cfg.color or { 1, 1, 1 }
    return c[1] or 1, c[2] or 1, c[3] or 1
end

-------------------------------------------------------------------------------
-- Zone
-------------------------------------------------------------------------------
updaters.zone = function(f, cfg)
    local text = GetMinimapZoneText and GetMinimapZoneText() or (GetZoneText and GetZoneText()) or ""
    text = Safe(text) or ""
    if cfg.allCaps then text = text:upper() end
    f.fs:SetTextColor(TextColor(cfg))
    SetText(f, text)
end

-------------------------------------------------------------------------------
-- Clock
-------------------------------------------------------------------------------
local function Use24h(cfg)
    if cfg.format == "24h" then return true end
    if cfg.format == "12h" then return false end
    local CV = GUI.CVars
    return CV and CV:GetBool("timeMgrUseMilitaryTime") or false
end

local function FormatTime(h, m, cfg)
    if Use24h(cfg) then return ("%02d:%02d"):format(h, m) end
    local suffix = ""
    if cfg.ampm then suffix = (h < 12) and " AM" or " PM" end
    h = h % 12
    if h == 0 then h = 12 end
    return ("%d:%02d%s"):format(h, m, suffix)
end

local function LocalTime()
    local t = date("*t")
    return t.hour, t.min
end

local function ClockTime(cfg)
    if cfg.source == "realm" then return GetGameTime() end
    return LocalTime()
end

updaters.clock = function(f, cfg)
    local h, m = ClockTime(cfg)
    f.fs:SetTextColor(TextColor(cfg))
    SetText(f, FormatTime(h or 0, m or 0, cfg))
end

local function Seconds(fnName)
    local DT = C_DateAndTime
    local fn = DT and DT[fnName]
    if not fn then return nil end
    local ok, v = pcall(fn)
    return ok and Safe(v) or nil
end

local function AddLockouts(tt)
    if InCombatLockdown() or not GetNumSavedInstances then return end
    local ok, n = pcall(GetNumSavedInstances)
    n = ok and Safe(n) or 0
    local added = false
    for i = 1, n do
        local okI, name, _, _, _, locked, extended, _, _, _, diffName, numEnc, progress = pcall(GetSavedInstanceInfo, i)
        if okI and Safe(name) and (Safe(locked) or Safe(extended)) then
            if not added then
                tt:AddLine(" ")
                tt:AddLine("Saved instances", T:Accent())
                added = true
            end
            local right = Safe(diffName) or ""
            if Safe(numEnc) and numEnc > 0 then right = ("%s  %d/%d"):format(right, Safe(progress) or 0, numEnc) end
            tt:AddDoubleLine(name, right, 1, 1, 1, 0.75, 0.75, 0.75)
        end
    end
end

local VAULT_ROWS = {
    { label = "Raids", enum = "Raid", fallback = 3 },
    { label = "Dungeons", enum = "Activities", fallback = 1 },
    { label = "World", enum = "World", fallback = 6 },
}

local function AddVault(tt)
    if not GUI:HasFeature("vault") then return end   -- WoW Forever: no Great Vault
    local WR = C_WeeklyRewards
    if InCombatLockdown() or not (WR and WR.GetActivities) then return end
    local E = Enum and Enum.WeeklyRewardChestThresholdType or {}
    local lines = {}
    for _, row in ipairs(VAULT_ROWS) do
        local ok, acts = pcall(WR.GetActivities, E[row.enum] or row.fallback)
        if ok and type(acts) == "table" and #acts > 0 then
            local done = 0
            for _, a in ipairs(acts) do
                local p, th = Safe(a.progress), Safe(a.threshold)
                if p and th and p >= th then done = done + 1 end
            end
            lines[#lines + 1] = { row.label, ("%d / %d"):format(done, #acts), done }
        end
    end
    if #lines == 0 then return end
    tt:AddLine(" ")
    tt:AddLine("Great Vault", T:Accent())
    for _, l in ipairs(lines) do
        local g = l[3] > 0 and 1 or 0.6
        tt:AddDoubleLine(l[1], l[2], 1, 1, 1, l[3] > 0 and 0.2 or 0.6, g, l[3] > 0 and 0.35 or 0.6)
    end
end

local function ClockTooltip(f)
    local cfg = MM.db.texts.clock
    if RequestRaidInfo and not InCombatLockdown() then pcall(RequestRaidInfo) end
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, f) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(f, "ANCHOR_BOTTOMLEFT")
    GameTooltip:AddLine("Time", 1, 1, 1)
    local lh, lm = LocalTime()
    local rh, rm = GetGameTime()
    GameTooltip:AddDoubleLine("Local time", FormatTime(lh, lm, cfg), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Realm time", FormatTime(rh or 0, rm or 0, cfg), 0.8, 0.8, 0.8, 1, 1, 1)
    local daily, weekly = Seconds("GetSecondsUntilDailyReset"), Seconds("GetSecondsUntilWeeklyReset")
    if (daily or weekly) and SecondsToTime then
        GameTooltip:AddLine(" ")
        if daily then GameTooltip:AddDoubleLine("Daily reset", SecondsToTime(daily, true), 0.8, 0.8, 0.8, 1, 1, 1) end
        if weekly then GameTooltip:AddDoubleLine("Weekly reset", SecondsToTime(weekly, true), 0.8, 0.8, 0.8, 1, 1, 1) end
    end
    AddLockouts(GameTooltip)
    AddVault(GameTooltip)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Left-click: calendar", 0.5, 0.8, 1)
    GameTooltip:AddLine("Right-click: clock / stopwatch", 0.5, 0.8, 1)
    if GUI:HasFeature("vault") then GameTooltip:AddLine("Shift-click: Great Vault", 0.5, 0.8, 1) end
    GameTooltip:Show()
end

function MM:ToggleGreatVault()
    if InCombatLockdown() or not GUI:HasFeature("vault") then return end
    if not _G.WeeklyRewardsFrame and C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_WeeklyRewards") end
    local wf = _G.WeeklyRewardsFrame
    if not wf then return end
    if wf:IsShown() then
        if HideUIPanel then HideUIPanel(wf) else wf:Hide() end
    elseif ShowUIPanel then
        ShowUIPanel(wf)
    end
end

-------------------------------------------------------------------------------
-- Coordinates
-------------------------------------------------------------------------------
local lastX, lastY
updaters.coords = function(f, cfg)
    local text = "--"
    local okM, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    mapID = okM and Safe(mapID)
    if mapID then
        local okP, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
        if okP and pos then
            local x, y = Safe(pos.x), Safe(pos.y)
            if x and y and (x ~= 0 or y ~= 0) then
                if f.lastText and lastX and math.abs(x - lastX) < 0.00005 and math.abs(y - lastY) < 0.00005 then
                    f.fs:SetTextColor(TextColor(cfg))
                    return
                end
                lastX, lastY = x, y
                local p = U.Clamp(math.floor(tonumber(cfg.precision) or 1), 0, 2)
                local fmt = "%." .. p .. "f, %." .. p .. "f"
                text = fmt:format(x * 100, y * 100)
            end
        end
    end
    f.fs:SetTextColor(TextColor(cfg))
    SetText(f, text)
end

-------------------------------------------------------------------------------
-- Performance (FPS + latency)
-------------------------------------------------------------------------------
local function Grade(v, good, ok)
    if v >= good then return "|cff33ff33" end
    if v >= ok then return "|cffffd100" end
    return "|cffff3333"
end

updaters.fps = function(f, cfg)
    local parts = {}
    if cfg.showFPS ~= false then
        local fps = math.floor((GetFramerate() or 0) + 0.5)
        local s = fps .. " fps"
        if cfg.colorize then s = Grade(fps, 60, 30) .. fps .. "|r fps" end
        parts[#parts + 1] = s
    end
    if cfg.showLatency ~= false then
        local _, _, home, world = GetNetStats()
        local ms = math.max(home or 0, world or 0)
        local s = ms .. " ms"
        if cfg.colorize then s = Grade(-ms, -100, -200) .. ms .. "|r ms" end
        parts[#parts + 1] = s
    end
    f.fs:SetTextColor(TextColor(cfg))
    SetText(f, table.concat(parts, "  "))
end

local function PerfTooltip(f)
    local _, _, home, world = GetNetStats()
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, f) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(f, "ANCHOR_BOTTOMLEFT")
    GameTooltip:AddLine("Performance", 1, 1, 1)
    GameTooltip:AddDoubleLine("Frame rate", ("%.0f fps"):format(GetFramerate() or 0), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Latency (home)", (home or 0) .. " ms", 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Latency (world)", (world or 0) .. " ms", 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- Instance difficulty as text
-------------------------------------------------------------------------------
-- difficultyID -> short tag, color category, show the group size
local DIFF = {
    [1] = { "N", "normal" }, [2] = { "H", "heroic" }, [23] = { "M", "mythic" },
    [24] = { "TW", "tw" }, [33] = { "TW", "tw", true }, [151] = { "TW", "tw", true },
    [3] = { "N", "normal", true }, [4] = { "N", "normal", true }, [5] = { "H", "heroic", true },
    [6] = { "H", "heroic", true }, [9] = { "", "normal", true }, [148] = { "", "normal", true },
    [7] = { "LFR", "lfr" }, [17] = { "LFR", "lfr" },
    [14] = { "N", "normal", true }, [15] = { "H", "heroic", true }, [16] = { "M", "mythic", true },
    [205] = { "F", "story" }, [220] = { "S", "story" },
    [12] = { "S", "normal" }, [38] = { "S", "normal" }, [11] = { "HS", "heroic" }, [39] = { "HS", "heroic" },
    [40] = { "MS", "mythic" },
}

function MM:DifficultyText()
    local inInstance = IsInInstance()
    if not Safe(inInstance) then return nil end
    local ok, _, _, id, diffName, maxPlayers = pcall(GetInstanceInfo)
    if not ok then return nil end
    id = Safe(id)
    if not id or id == 0 then return nil end
    if id == 8 then
        local level
        if C_ChallengeMode and C_ChallengeMode.GetActiveKeystoneInfo then
            local okK, l = pcall(C_ChallengeMode.GetActiveKeystoneInfo)
            level = okK and Safe(l) or nil
        end
        return "M+" .. ((level and level > 0) and level or ""), "mplus"
    end
    if id == 208 then
        local tier = type(Safe(diffName)) == "string" and diffName:match("%d+") or nil
        return "D" .. (tier or ""), "delve"
    end
    local d = DIFF[id]
    if not d then
        local n = Safe(diffName)
        return (type(n) == "string" and n ~= "") and n:sub(1, 3) or nil, "normal"
    end
    local count = ""
    if d[3] then
        local size = (id == 14 or id == 15) and GetNumGroupMembers() or Safe(maxPlayers)
        if size and size > 0 then count = tostring(size) end
    end
    return count .. d[1], d[2]
end

updaters.difficulty = function(f, cfg)
    local text, cat = MM:DifficultyText()
    f.fs:SetTextColor(TextColor(cfg, cat))
    SetText(f, text or "")
end

local function DifficultyTooltip(f)
    local ok, name, _, _, diffName = pcall(GetInstanceInfo)
    if not ok or not Safe(name) then return end
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, f) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(f, "ANCHOR_BOTTOMLEFT")
    GameTooltip:AddLine(name, 1, 1, 1)
    if Safe(diffName) then GameTooltip:AddLine(diffName, 0.8, 0.8, 0.8) end
    GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local TICKS = { clock = 1, coords = 0.25, fps = 1 }

local function Build(key)
    local f = frames[key]
    if f then return f end
    f = CreateFrame("Button", nil, MM.overlay)
    f.key = key
    local fs = f:CreateFontString(nil, "OVERLAY")
    fs:SetAllPoints(f)
    fs:SetWordWrap(false)
    f.fs = fs
    MM:ApplyFont(fs, MM.db.texts[key])   -- font before any SetText
    f:SetSize(40, 14)
    f:RegisterForClicks("AnyUp")
    if key == "clock" then
        f:SetScript("OnClick", function(_, button)
            if button == "LeftButton" and IsShiftKeyDown() then
                MM:ToggleGreatVault()
            elseif button == "LeftButton" then
                MM:RunClickAction("calendar")
            else
                MM:RunClickAction("clock")
            end
        end)
        f:SetScript("OnEnter", ClockTooltip)
        f:SetScript("OnLeave", GameTooltip_Hide)
    elseif key == "fps" then
        f:SetScript("OnEnter", PerfTooltip)
        f:SetScript("OnLeave", GameTooltip_Hide)
    elseif key == "difficulty" then
        f:SetScript("OnEnter", DifficultyTooltip)
        f:SetScript("OnLeave", GameTooltip_Hide)
    end
    -- only texts with a tooltip / click take the mouse (zone and coordinates
    -- let clicks and pings through to the map)
    f:EnableMouse(key == "clock" or key == "fps" or key == "difficulty")
    -- ticks skip the text while the minimap is hidden: catch up when it shows
    f:SetScript("OnShow", function(self) MM:UpdateText(self.key) end)
    frames[key] = MM:Own(f)
    return f
end

function MM:UpdateText(key)
    local f, cfg = frames[key], self.db.texts[key]
    if not (f and cfg and cfg.show and f:IsVisible()) then return end
    local fn = updaters[key]
    if fn then
        local ok, err = pcall(fn, f, cfg)
        if not ok then geterrorhandler()(err) end
    end
end

function MM:LayoutText(key)
    local cfg = self.db.texts[key]
    if not (cfg and self.overlay) then return end
    if not cfg.show then
        if frames[key] then frames[key]:Hide() end
        if TICKS[key] then self:Untick("text-" .. key) end
        return
    end
    local f = Build(key)
    self:ApplyFont(f.fs, cfg)
    local size = cfg.size or 12
    f:SetHeight(size + 4)
    f.fs:SetJustifyH(JustifyFor(cfg.point))
    if key == "zone" then f:SetWidth(self.db.size) end
    f:ClearAllPoints()
    local x, y = self:ClampOffset(cfg.point, cfg.x, cfg.y, 1, 40)
    f:SetPoint(cfg.point, Minimap, cfg.point, x, y)
    f:SetFrameLevel(self.overlay:GetFrameLevel() + 6)
    f.lastText = nil
    f:Show()
    self:UpdateText(key)
    if TICKS[key] then
        self:Tick("text-" .. key, function() MM:UpdateText(key) end, TICKS[key])
    end
end

function MM:RefreshInfo()
    if not self.isSetup then return end
    for _, t in ipairs(self.TEXTS) do self:LayoutText(t.key) end
    if self.arranging then self:UpdatePlaceholders() end
end

function MM:SetupInfo()
    self:RefreshInfo()
    for _, ev in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do
        self:Listen(ev, function()
            MM:UpdateText("zone")
            MM:UpdateText("difficulty")
            lastX, lastY = nil, nil
            MM:UpdateText("coords")
        end)
    end
    for _, ev in ipairs({ "PLAYER_DIFFICULTY_CHANGED", "UPDATE_INSTANCE_INFO", "GROUP_ROSTER_UPDATE",
                          "CHALLENGE_MODE_START", "CHALLENGE_MODE_COMPLETED", "CHALLENGE_MODE_RESET" }) do
        self:Listen(ev, function() MM.Later("diff-text", function() MM:UpdateText("difficulty") end, 0.2) end)
    end
    self:Listen("CVAR_UPDATE", function() MM:UpdateText("clock") end)
end
