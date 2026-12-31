-------------------------------------------------------------------------------
-- GravityUI - Error Catcher (module)
--
-- Own replacement for BugGrabber + BugSack. The capture itself lives in
-- Core\ErrorCapture.lua (first file of the addon, so it already runs while
-- GravityUI loads); this module adds:
--   * the window (Window.lua): filter GravityUI / other addons / all, session
--     choice, list + copyable detail (message, stack, locals)
--   * the Icon Catcher of the Minimap module as indicator: toggle turns red
--     on new errors, tooltip line, left- / Shift-click opens the window, and
--     an own "Error Catcher" button in the drawer (red + count)
--   * the Data Panels text "Errors"
--   * optional chat line / sound on the first new error of a session
--   * /gui errors (and /bugs where no other addon owns it, Core\Slash.lua)
-- Opening the window marks the errors as seen (indicators back to normal);
-- they stay stored until "Clear".
-- Settings are account-wide (global.errorcatcher), like the Performance
-- Monitor: a support tool, not part of a profile.
-------------------------------------------------------------------------------
local _, GUI = ...
local EC = GUI.ErrorCapture
if not EC then return end

local M = GUI:NewModule("ErrorCatcher", {
    label = "Error Catcher",
    desc  = "Catches Lua errors and blocked actions of all addons (replaces BugGrabber / BugSack): copyable report window, red Icon Catcher on new errors.",
    key   = "errorcatcher",
    order = 98,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {},
})
M.EC = EC

GUI:RegisterGlobalDefaults("errorcatcher", {
    blizzardFrame = false,      -- also pass Lua errors on to Blizzard's error frame
    warnings      = false,      -- catch LUA_WARNING too
    catcherTint   = true,       -- Icon Catcher toggle red on new errors
    drawerButton  = true,       -- own button in the Icon Catcher drawer
    chat          = false,      -- chat line on the first new error of a session
    sound         = false,      -- sound on the first new error of a session
    filter        = "all",      -- window: gui | other | all
    sessionView   = "current",  -- window: current | previous | all
})
local function G() return GUI.db.global.errorcatcher end
M.G = G

local RED = { 1, 0.27, 0.27 }
M.RED = RED
local BUG_ICON = [[Interface\Icons\Spell_Nature_InsectSwarm]]
M.BUG_ICON = BUG_ICON

-------------------------------------------------------------------------------
-- Open / close (the window itself: Window.lua)
-------------------------------------------------------------------------------
function M:Open()
    if not self:IsEnabled() then
        GUI:Print(GUI:Tr("The Error Catcher is turned off (Options > Error Catcher)."))
        return
    end
    if self.ShowWindow then self:ShowWindow() end
    EC:MarkSeen()
end

function M:Toggle()
    if self.IsWindowShown and self:IsWindowShown() then self:HideWindow() else self:Open() end
end

-------------------------------------------------------------------------------
-- Context menu (drawer button)
-------------------------------------------------------------------------------
function M:ShowMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        GUI.Options:Open("errorcatcher")
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(GUI:Tr("Error Catcher"))
        root:CreateButton(GUI:Tr("Open"), function() M:Open() end)
        root:CreateButton(GUI:Tr("Mark as seen"), function() EC:MarkSeen() end)
        root:CreateButton(GUI:Tr("Clear all"), function() M:ConfirmClearAll() end)
        root:CreateButton(GUI:Tr("Options"), function() GUI.Options:Open("errorcatcher") end)
    end)
end

function M:ConfirmClearAll()
    GUI.Widgets:Confirm(GUI:Tr("Delete all stored errors?"), function() EC:Clear() end)
end

-------------------------------------------------------------------------------
-- Tooltip lines shared by the drawer button / data text
-------------------------------------------------------------------------------
function M:StatusLines(tt)
    local n, g = EC.newCount, EC.newGui
    if n > 0 then
        tt:AddLine(GUI:Tr("%d new errors (%d from GravityUI)"):format(n, g), RED[1], RED[2], RED[3])
    else
        tt:AddLine(GUI:Tr("No new errors"), 0.6, 0.6, 0.6)
    end
    local s = EC:SessionCount()
    if s > 0 then tt:AddLine(GUI:Tr("This session: %d"):format(s), 0.8, 0.8, 0.8) end
    if EC.dropped > 0 then tt:AddLine(GUI:Tr("Not stored (error flood): %d"):format(EC.dropped), 1, 0.82, 0.2) end
    if EC:Mode() == "buggrabber" then tt:AddLine(GUI:Tr("Errors come from BugGrabber"), 0.6, 0.6, 0.6) end
end

-------------------------------------------------------------------------------
-- Icon Catcher (Minimap module): toggle tint, tooltip, clicks, drawer button
-------------------------------------------------------------------------------
local MM = GUI:GetModule("Minimap")

local function HasNew() return M:IsEnabled() and EC.newCount > 0 end

if MM and MM.RegisterToggleExtension then
    MM:RegisterToggleExtension("errorcatcher", {
        tint = function()
            if HasNew() and G().catcherTint then return RED[1], RED[2], RED[3] end
            return nil
        end,
        tooltip = function(tt)
            if not M:IsEnabled() then return end
            tt:AddLine(" ")
            tt:AddLine(GUI:Tr("Error Catcher"), 1, 1, 1)
            M:StatusLines(tt)
        end,
        -- Open on "Mouseover": the left click is free -> always the window.
        -- Open on "Click": the left click opens the drawer; only while there
        -- are new errors (toggle red) it opens the window instead. Shift-click
        -- always opens the window.
        clicks = function(cfg)
            if not M:IsEnabled() then return nil end
            local list = {}
            if cfg.openOn == "hover" then
                list[#list + 1] = { button = "LeftButton", label = "open the Error Catcher", fn = function() M:Open() end }
            else
                if HasNew() then
                    list[#list + 1] = { button = "LeftButton", label = "open the Error Catcher (new errors)", fn = function() M:Open() end }
                end
                list[#list + 1] = { button = "LeftButton", shift = true, label = "open the Error Catcher", fn = function() M:Open() end }
            end
            return list
        end,
    })
end

if MM and MM.RegisterDrawerButton then
    MM:RegisterDrawerButton({
        id = "GravityUI_ErrorCatcherButton", label = "Error Catcher", icon = BUG_ICON, crop = true,
        want = function() return M:IsEnabled() and G().drawerButton and true or false end,
        onClick = function(btn, button)
            if button == "RightButton" then M:ShowMenu(btn) else M:Open() end
        end,
        onEnter = function(btn)
            if GUI.is122 and not GUI.TooltipUsable(GameTooltip, btn) then return end   -- 12.2: protected tooltip / owner in combat
            GameTooltip:SetOwner(btn, "ANCHOR_LEFT")
            GameTooltip:AddLine(GUI:Tr("Error Catcher"), 1, 1, 1)
            M:StatusLines(GameTooltip)
            GameTooltip:AddLine(GUI:Tr("Left-click: open"), 0.8, 0.8, 0.8)
            GameTooltip:AddLine(GUI:Tr("Right-click: menu"), 0.8, 0.8, 0.8)
            GameTooltip:Show()
        end,
        -- red icon + count while there are new errors (own button: own fields)
        update = function(btn)
            if not btn.badge then
                local fs = btn:CreateFontString(nil, "OVERLAY")
                GUI.Theme:ApplyFont(fs, 11, "OUTLINE")
                fs:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
                fs:SetTextColor(1, 1, 1)
                btn.badge = fs
            end
            local n = HasNew() and EC.newCount or 0
            if n > 0 then
                btn.icon:SetVertexColor(1, 0.35, 0.35)
                btn.badge:SetText(n > 99 and "99+" or tostring(n))
                btn.badge:Show()
            else
                btn.icon:SetVertexColor(1, 1, 1)
                btn.badge:Hide()
            end
        end,
    })
end

local function RefreshCatcher()
    if MM and MM.RefreshExtensions and MM:IsEnabled() then MM:RefreshExtensions() end
end

-------------------------------------------------------------------------------
-- Data Panels text "Errors"
-------------------------------------------------------------------------------
local DP = GUI:GetModule("DataPanels")

if DP and DP.RegisterText then
    DP:RegisterText("errors", {
        label = "Errors", short = "Err", category = "System",
        desc = "Lua errors caught by the Error Catcher this session, red while there are new ones. Click opens the window.",
        value = function()
            if not M:IsEnabled() then return "off", 0.6, 0.6, 0.6 end
            if EC.newCount > 0 then return tostring(EC.newCount), RED[1], RED[2], RED[3] end
            return tostring(EC:SessionCount()), 0.6, 0.6, 0.6
        end,
        tooltip = function(tt)
            if not M:IsEnabled() then
                tt:AddLine(GUI:Tr("The Error Catcher is turned off (Options > Error Catcher)."), 0.6, 0.6, 0.6, true)
                return
            end
            M:StatusLines(tt)
        end,
        clicks = {
            { button = "LeftButton", label = "Open Error Catcher", fn = function() M:Open() end },
            { button = "RightButton", label = "Mark as seen", fn = function() EC:MarkSeen() end },
        },
    })
end

local function RefreshDataText()
    if DP and DP:IsEnabled() and DP.usedTexts and DP.usedTexts.errors then DP:MarkDirty("errors") end
end

-------------------------------------------------------------------------------
-- Notification on the first new error of a session (chat / sound, opt-in)
-------------------------------------------------------------------------------
local notified = false
local notifyPending = false

local function Notify()
    if notified or not M:IsEnabled() or EC.newCount == 0 then return end
    if not GUI.loggedIn then
        notifyPending = true
        return
    end
    notified = true
    local g = G()
    if g.chat then
        GUI:Print(GUI:Tr("A Lua error was caught. Type %s to view it."):format("|cFF30D1FF" .. GUI.slash .. " errors|r"))
    end
    if g.sound then
        pcall(PlaySound, (SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081, "Master")
    end
end

function M:UpdateIndicators()
    RefreshCatcher()
    RefreshDataText()
end

GUI:On("ERRORCATCHER_CHANGED", M, function(_, _, hadNew)
    M:UpdateIndicators()
    if hadNew then Notify() end
    if M.RefreshWindow then M:RefreshWindow() end
    -- options page shows the counts (only while the options window is open:
    -- SETTINGS_CHANGED also wakes other listeners)
    local of = GUI.Options and GUI.Options.frame
    if of and of:IsShown() then GUI:NotifySettingsChanged() end
end)

GUI:On("GUI_READY", M, function()
    M:UpdateIndicators()
    if notifyPending then
        notifyPending = false
        Notify()
    end
end)

GUI:On("THEME_CHANGED", M, function() RefreshCatcher() end)

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
function M:OnEnable()
    EC:Enable()
    self:UpdateIndicators()
end

function M:OnDisable()
    EC:Disable()
    if self.HideWindow then self:HideWindow() end
    self:UpdateIndicators()
end
