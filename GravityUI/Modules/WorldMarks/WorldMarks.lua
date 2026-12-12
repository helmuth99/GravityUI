-------------------------------------------------------------------------------
-- GravityUI - World Marks
-- Raid tools in one live-toggle module:
--   * Bar.lua          marker bar: raid target icons / world markers, clear
--                      buttons, ready check, pull timer, role check, tools
--   * Timers.lua       pull countdown (Blizzard countdown) + break timer bar
--   * Tools.lua        tools panel (timers, group, setup manager, markers,
--                      instance, misc)
--   * Setup.lua        setup manager (default arrangement / split groups)
--   * PlayerMarks.lua  raid & dungeon marks + "Set Marks" button at ready checks
--   * Widgets.lua      module widgets (styled buttons, number input, confirm)
-- This file: module, defaults, shared helpers (permissions, secret values,
-- marker data, chat lockdown), key bindings, lifecycle.
--
-- Midnight (12.x) rules this module is built around:
--   * SetRaidTarget / PlaceRaidMarker / ClearRaidMarker / RemoveRaidTargets
--     are restricted: only secure action buttons ("raidtarget",
--     "worldmarker", "macro") mark anything. Their attributes are written out
--     of combat only (GUI:RunOOC).
--   * IsRaidMarkerActive is secret during chat messaging lockdown and
--     GetRaidTargetIndex returns secrets: never compared, only rendered
--     through the boolean -> alpha APIs.
--   * DoCountdown / DoReadyCheck / group changes need a click, leader or
--     assist, and are refused in combat or chat messaging lockdown.
-------------------------------------------------------------------------------
local _, GUI = ...

local issecretvalue = issecretvalue or function() return false end

-- group API locals (nil-safe outside a full game client, e.g. test runners)
local function False() return false end
local IsInGroup, IsInRaid = IsInGroup or False, IsInRaid or False
local UnitIsGroupLeader, UnitIsGroupAssistant = UnitIsGroupLeader or False, UnitIsGroupAssistant or False
local IsInInstance = IsInInstance or False

local function Text(size) return { size = size, font = "", outline = "global" } end

local WM = GUI:NewModule("WorldMarks", {
    label = "World Marks",
    desc  = "Marker bar, pull and break timers, raid tools and automatic raid / dungeon marks.",
    key   = "worldmarks",
    order = 47,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        bar = {
            enabled     = true,
            clickMode   = "TARGET",        -- TARGET: left = raid icon, Shift = world marker | WORLD: swapped
            reverse     = false,           -- Skull -> Star
            orientation = "HORIZONTAL",    -- HORIZONTAL | VERTICAL
            layout      = "TWO_ROWS",      -- TWO_ROWS (utility line below) | ONE_ROW
            compact     = false,           -- utility buttons as icons
            perLine     = 10,              -- marker buttons per line
            size        = 26,
            spacing     = 2,
            padding     = 2,
            textWidth   = 80,              -- text buttons in ONE_ROW / vertical layouts
            textHeight  = 0,               -- 0 = button size
            scale       = 1,
            show = {
                markers = true, clearTarget = true, clearWorld = true,
                readyCheck = true, pull = true, roleCheck = false, tools = true,
            },
            activeHighlight = true,        -- placed world markers light up
            markerColors    = true,        -- hover / active color of the marker
            dimNoPermission = true,        -- dim when you can't mark (raid without assist)
            tooltips        = true,
            buttonStyle     = true,        -- own background per button
            background      = true,
            bgColor         = { 0, 0, 0, 0.6 },
            border          = true,
            borderAccent    = true,
            borderColor     = { 0, 0, 0, 1 },
            text            = Text(11),
        },
        visibility = {
            mode         = "ALWAYS",       -- ALWAYS | GROUP | RAID | CANMARK | INSTANCE
            hideInCombat = false,
            mouseover    = false,
            fadeAlpha    = 0,
            alpha        = 1,
        },
        pull = {
            seconds      = 10,
            last         = 10,
            useLast      = false,          -- left-click uses the last custom duration
            presets      = { 5, 10, 15, 20 },
            clickCancels = true,           -- left-click on a running countdown cancels it
        },
        breakTimer = {
            minutes  = 10,
            last     = 10,
            presets  = { 5, 10, 15, 30 },
            announce = true,               -- DBM / BigWigs users see it too
            chat     = false,              -- "Break: 10 min" chat message
            warning  = false,              -- ... as raid warning when allowed
            receive  = false,              -- show breaks started by other leaders
            bar = {
                enabled = true, width = 260, height = 22, texture = "", useAccent = true,
                color = { 0.25, 0.7, 1 }, bgAlpha = 0.6, icon = true, sound = true,
                text = Text(12),
            },
        },
        tools = {
            scale = 1,
            sections = { timers = true, group = true, setup = true, markers = true, instance = true, misc = true },
            hidden = {},                   -- [entryKey] = true
            collapsed = {},                -- [sectionKey] = true
            rememberCollapsed = true,
            header = Text(10),
            text   = Text(12),
        },
        setup = {
            order          = { "TANK", "MELEE", "RANGED", "HEALER" },
            splitMode      = "HALVES",     -- HALVES (1-2 | 3-4) | ODDEVEN (1,3 | 2,4)
            balanceClasses = true,
            summary        = true,
            inspect        = true,         -- inspect raid members for their spec (melee / ranged)
        },
        marks = {
            enabled      = false,
            raid         = { players = {}, targets = {} },
            dungeon      = { TANK = 0, HEALER = 0 },
            clearOnLeave = true,
            announce     = true,
            button       = { width = 150, height = 26, text = Text(12),
                         -- placed at the ready check window (Edit Mode position: fallback
                         -- when there is no window, e.g. for the player who started the check)
                         rcAttach = true, rcSide = "below", rcGap = 6, rcOffset = 0 },
        },
    },
})

GUI:RegisterCharDefaults("worldmarks", { breakEnd = 0, breakTotal = 0, breakBy = "" })

WM.BAR_MOVER   = "WM_Bar"
WM.BREAK_MOVER = "WM_Break"
WM.MARKS_MOVER = "WM_SetMarks"

function WM:DB() return GUI.db.profile.worldmarks end
function WM:BarDB() return GUI.db.profile.worldmarks.bar end
function WM:VisDB() return GUI.db.profile.worldmarks.visibility end
function WM:PullDB() return GUI.db.profile.worldmarks.pull end
function WM:BreakDB() return GUI.db.profile.worldmarks.breakTimer end
function WM:ToolsDB() return GUI.db.profile.worldmarks.tools end
function WM:SetupDB() return GUI.db.profile.worldmarks.setup end
function WM:MarksDB() return GUI.db.profile.worldmarks.marks end
function WM:CharDB() return GUI.db.char.worldmarks end

-------------------------------------------------------------------------------
-- Secret-value helpers (Midnight): never compare / do math on a secret
-------------------------------------------------------------------------------
function WM.Plain(v)
    if v == nil or issecretvalue(v) then return nil end
    return v
end

function WM.Bool(v)
    if v == nil or issecretvalue(v) then return false end
    return v and true or false
end

function WM.PlainString(v)
    if v == nil or issecretvalue(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

function WM.PlainNumber(v)
    if v == nil or issecretvalue(v) or type(v) ~= "number" then return nil end
    return v
end

-------------------------------------------------------------------------------
-- Raid markers: symbol index 1-8 (Star .. Skull) -> world marker id + color
-------------------------------------------------------------------------------
WM.MARKERS = {
    { name = "Star",     world = 5, color = { 1.00, 0.92, 0.20 } },
    { name = "Circle",   world = 6, color = { 1.00, 0.55, 0.10 } },
    { name = "Diamond",  world = 3, color = { 0.80, 0.35, 1.00 } },
    { name = "Triangle", world = 2, color = { 0.20, 0.90, 0.25 } },
    { name = "Moon",     world = 7, color = { 0.75, 0.85, 1.00 } },
    { name = "Square",   world = 1, color = { 0.15, 0.60, 1.00 } },
    { name = "Cross",    world = 4, color = { 1.00, 0.20, 0.20 } },
    { name = "Skull",    world = 8, color = { 1.00, 1.00, 1.00 } },
}

function WM.MarkerTexture(i)
    return "Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. i
end

function WM.MarkerIcon(i, size)
    if not i or i < 1 or i > 8 then return "" end
    return ("|T%s:%d|t"):format(WM.MarkerTexture(i), size or 14)
end

-- dropdown items: none + the eight symbols
function WM.MarkerItems(noneText)
    local out = { { value = 0, text = noneText or "None" } }
    for i = 1, 8 do
        out[#out + 1] = { value = i, text = WM.MarkerIcon(i) .. "  " .. WM.MARKERS[i].name }
    end
    return out
end

-- Shortest registered (localized) slash command, so macros fit and work in
-- every client language
local function Slash(prefix, fallback)
    local best
    for i = 1, 6 do
        local s = _G[prefix .. i]
        if type(s) == "string" and s ~= "" and (not best or #s < #best) then best = s end
    end
    return best or fallback
end

function WM.SlashTM() return Slash("SLASH_TARGET_MARKER", "/tm") end
function WM.SlashCWM() return Slash("SLASH_CLEAR_WORLD_MARKER", "/cwm") end
function WM.SlashWM() return Slash("SLASH_WORLD_MARKER", "/wm") end
function WM.SlashTargetExact() return Slash("SLASH_TARGET_EXACT", "/targetexact") end
function WM.SlashClearTarget() return Slash("SLASH_CLEARTARGET", "/cleartarget") end
function WM.SlashClick() return Slash("SLASH_CLICK", "/click") end

-- macro text clearing every world marker (the slash handler compares the
-- localized ALL)
function WM.ClearAllWorldMacro()
    return WM.SlashCWM() .. " " .. string.lower(_G.ALL or "all")
end

-------------------------------------------------------------------------------
-- Group / permission state
-------------------------------------------------------------------------------
function WM:InGroup() return WM.Bool(IsInGroup()) end
function WM:InRaid() return WM.Bool(IsInRaid()) end

function WM:IsLeader()
    return WM.Bool(UnitIsGroupLeader("player"))
end

function WM:IsAssist()
    if self:IsLeader() or WM.Bool(UnitIsGroupAssistant("player")) then return true end
    return self:InRaid() and IsEveryoneAssistant and WM.Bool(IsEveryoneAssistant()) or false
end

-- raid target icons / world markers: raid = lead or assist, party / solo = anyone
function WM:CanMark()
    if self:InRaid() then return self:IsAssist() end
    return true
end

-- ready check, role check, countdown, break: raid = lead or assist, party = lead, solo = ok
function WM:CanLead()
    if not self:InGroup() then return true end
    if self:InRaid() then return self:IsAssist() end
    return self:IsLeader()
end

function WM:InCombat() return InCombatLockdown() and true or false end

function WM:ChatLocked()
    local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    return f and WM.Bool(f()) or false
end

function WM:EncounterActive()
    return IsEncounterInProgress and WM.Bool(IsEncounterInProgress()) or false
end

function WM:InInstance()
    local inInstance, itype = IsInInstance()
    if not WM.Bool(inInstance) then return false end
    itype = WM.Plain(itype)
    return itype == "party" or itype == "raid" or itype == "scenario" or itype == "pvp" or itype == "arena"
end

-- reason a "lead" action is unavailable right now (nil = allowed)
function WM:LeadBlock(needGroup)
    if self:InCombat() then return "Not available in combat." end
    if needGroup and not self:InGroup() then return "You are not in a group." end
    if not self:CanLead() then
        return self:InRaid() and "Requires raid leader or assistant." or "Requires party leader."
    end
    return nil
end

-- group chat channel for addon / chat messages
function WM:GroupChannel()
    if IsInGroup and WM.Bool(IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2)) then return "INSTANCE_CHAT" end
    if self:InRaid() then return "RAID" end
    return "PARTY"
end

function WM:Notify(msg)
    GUI:Print("|cFF808080[World Marks]|r " .. tostring(msg))
end

-------------------------------------------------------------------------------
-- Key bindings (Bindings.xml)
--   CLICK bindings drive dedicated secure buttons (world markers, clear)
--   plain bindings call the global functions below (pull, ready check ...)
-------------------------------------------------------------------------------
_G.BINDING_HEADER_GRAVITYUI_WM = "GravityUI - World Marks"
for i = 1, 8 do
    _G["BINDING_NAME_CLICK GravityUI_WMKey" .. i .. ":LeftButton"] = "World marker: " .. WM.MARKERS[i].name
end
_G["BINDING_NAME_CLICK GravityUI_WMKeyClear:LeftButton"] = "Clear all world markers"
_G["BINDING_NAME_CLICK GravityUI_WMKeyIcons:LeftButton"] = "Clear all raid target icons"
_G.BINDING_NAME_GRAVITYUI_WM_PULL       = "Pull timer (start / cancel)"
_G.BINDING_NAME_GRAVITYUI_WM_READYCHECK = "Ready check"
_G.BINDING_NAME_GRAVITYUI_WM_ROLECHECK  = "Role check"
_G.BINDING_NAME_GRAVITYUI_WM_BREAK      = "Break timer (start / cancel)"
_G.BINDING_NAME_GRAVITYUI_WM_TOOLS      = "Raid tools panel"

local function Enabled()
    if WM:IsEnabled() then return true end
    WM:Notify("The World Marks module is disabled.")
    return false
end

function GravityUI_WMPull()
    if not Enabled() then return end
    if WM:PullRunning() then WM:CancelPull() else WM:StartPull(WM:PullDefault()) end
end

function GravityUI_WMReadyCheck()
    if Enabled() then WM:ReadyCheck() end
end

function GravityUI_WMRoleCheck()
    if Enabled() then WM:RoleCheck() end
end

function GravityUI_WMBreak()
    if not Enabled() then return end
    if WM:BreakRunning() then WM:CancelBreak() else WM:StartBreak(WM:BreakDB().minutes) end
end

function GravityUI_WMTools()
    if Enabled() and WM.Tools then WM.Tools:Toggle() end
end

-- Dedicated, always shown (but invisible, mouse-off) secure buttons: a CLICK
-- binding needs a live button, and keeping them out of the bar means a hidden
-- or faded bar never changes what the keys do.
WM.keyButtons = {}

local function KeyButton(name)
    local b = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
    b:SetSize(1, 1)
    b:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -50, 50)
    b:SetAlpha(0)
    b:EnableMouse(false)
    -- down + up registered: the template fires exactly once, on the phase the
    -- ActionButtonUseKeyDown setting chooses
    b:RegisterForClicks("AnyDown", "AnyUp")
    return b
end

function WM:BuildKeyButtons()
    if self.keyButtons.built then return end
    if InCombatLockdown() then
        GUI:RunOOC(function() WM:BuildKeyButtons() end, "wm-keybuttons")
        return
    end
    self.keyButtons.built = true
    for i = 1, 8 do self.keyButtons[i] = KeyButton("GravityUI_WMKey" .. i) end
    self.keyButtons.clear = KeyButton("GravityUI_WMKeyClear")
    self.keyButtons.icons = KeyButton("GravityUI_WMKeyIcons")
    self:ApplyKeyButtons()
end

-- (re)write the actions (out of combat); disabled module = no action
function WM:ApplyKeyButtons()
    if not self.keyButtons.built then return end
    GUI:RunOOC(function()
        local on = WM:IsEnabled()
        for i = 1, 8 do
            local b = WM.keyButtons[i]
            if on then
                -- world marker at the cursor position, no targeting circle
                b:SetAttribute("type", "macro")
                b:SetAttribute("macrotext", ("%s [@cursor] %d"):format(WM.SlashWM(), WM.MARKERS[i].world))
            else
                b:SetAttribute("type", nil)
                b:SetAttribute("macrotext", nil)
            end
        end
        local c = WM.keyButtons.clear
        c:SetAttribute("type", on and "macro" or nil)
        c:SetAttribute("macrotext", on and WM.ClearAllWorldMacro() or nil)
        local ic = WM.keyButtons.icons
        ic:SetAttribute("type", on and "raidtarget" or nil)
        ic:SetAttribute("action", on and "clear-all" or nil)
    end, "wm-keybuttons-apply")
end

-------------------------------------------------------------------------------
-- Group actions used by bar, tools and bindings
-------------------------------------------------------------------------------
function WM:ReadyCheck()
    local block = self:LeadBlock(true)
    if block then self:Notify(block) return end
    self.selfReadyCheck = GetTime()
    if C_PartyInfo and C_PartyInfo.DoReadyCheck then C_PartyInfo.DoReadyCheck()
    elseif DoReadyCheck then DoReadyCheck() end
end

function WM:RoleCheck()
    local block = self:LeadBlock(true)
    if block then self:Notify(block) return end
    if InitiateRolePoll then InitiateRolePoll() end
end

-------------------------------------------------------------------------------
-- Preview: Edit Mode, or the "Preview" switches while the options are open
-------------------------------------------------------------------------------
WM.preview = { bar = false, breakBar = false, marks = false }

function WM:Previewing(kind)
    return self.preview[kind] or GUI:IsUnlocked()
end

function WM:SetPreview(kind, on)
    self:HookOptionsWindow()
    self.preview[kind] = on and true or false
    self:Refresh()
    GUI:NotifySettingsChanged()
end

local optionsHooked = false
function WM:HookOptionsWindow()
    if optionsHooked then return end
    local f = GUI.Options and GUI.Options.frame
    if not f then return end
    optionsHooked = true
    f:HookScript("OnHide", function()
        local any = false
        for k, v in pairs(WM.preview) do
            if v then any = true end
            WM.preview[k] = false
        end
        if any and WM:IsEnabled() then WM:Refresh() end
    end)
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
local parts = { "Bar", "Timers", "Tools", "Setup", "PM" }

local function Each(method, ...)
    for _, k in ipairs(parts) do
        local p = WM[k]
        if p and p[method] then
            local ok, err = pcall(p[method], p, ...)
            if not ok then geterrorhandler()(err) end
        end
    end
end

-- every settings change (options / Edit Mode panel) lands here
function WM:Refresh()
    if not GUI.db or not self:IsEnabled() then return end
    Each("Refresh")
end

-- group / zone changes, coalesced (GROUP_ROSTER_UPDATE bursts in raids)
local groupPending = false
function WM:GroupChanged()
    if groupPending then return end
    groupPending = true
    C_Timer.After(0.2, function()
        groupPending = false
        if WM:IsEnabled() then Each("GroupChanged") end
    end)
end

function WM:OnEnable()
    self:HookOptionsWindow()
    self:BuildKeyButtons()
    self:ApplyKeyButtons()
    for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED", "PLAYER_ROLES_ASSIGNED",
                          "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do
        self:RegisterEvent(ev, function() WM:GroupChanged() end)
    end
    self:RegisterEvent("PLAYER_REGEN_DISABLED", function() Each("CombatStart") end)
    self:RegisterEvent("PLAYER_REGEN_ENABLED", function() Each("CombatEnd") end)
    Each("Enable")
    self:Refresh()
end

function WM:OnDisable()
    Each("Disable")
    for k in pairs(self.preview) do self.preview[k] = false end
    self:ApplyKeyButtons()
end

function WM:OnProfileChanged()
    self:Refresh()
end

GUI:On("UNLOCK_CHANGED", WM, function()
    if WM:IsEnabled() then WM:Refresh() end
end)

GUI:On("THEME_CHANGED", WM, function()
    if WM:IsEnabled() then WM:Refresh() end
end)

GUI:On("PROFILE_SECTION_RESET", WM, function(_, _, key)
    if key == "worldmarks" and WM:IsEnabled() then WM:Refresh() end
end)

GUI:On("GUI_READY", WM, function() WM:HookOptionsWindow() end)

-- v1 command kept: shows the "Set Marks" button right now
SLASH_GRAVITYUIMARKS1 = "/gravitymarks"
SlashCmdList["GRAVITYUIMARKS"] = function()
    if not Enabled() then return end
    if WM.PM then WM.PM:ManualShow() end
end
