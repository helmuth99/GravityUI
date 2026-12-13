-------------------------------------------------------------------------------
-- GravityUI - World Marks: tools panel
--
-- A themed panel (not a flat dropdown) opened from the bar's Tools button or
-- the key binding. Sections with small accent headers (click = collapse):
--   TIMERS    pull / break preset chips + custom value, cancel countdown
--   GROUP     ready check, role check, everyone assist, convert, disband
--   SETUP     default arrangement, split groups, undo (Setup.lua)
--   MARKERS   clear world markers, clear raid icons (secure rows)
--   INSTANCE  dungeon / raid difficulty (segmented), reset instances
--   MISC      raid manager, options
-- Rows are greyed with a tooltip reason when not allowed; destructive rows
-- use the danger style and ask first. The panel holds two secure rows, so it
-- only opens out of combat and closes when combat starts (the
-- PLAYER_REGEN_DISABLED handler still runs before the lockdown).
-------------------------------------------------------------------------------
local _, GUI = ...
local WM = GUI:GetModule("WorldMarks")
if not WM then return end

local U = GUI.Utils
local T = GUI.Theme
local W = GUI.Widgets

local Tools = { rows = {}, sections = {} }
WM.Tools = Tools

local WIDTH, ROW_H, HEAD_H, PAD = 284, 24, 20, 8

local DIFF_DUNGEON = { { 1, "Normal" }, { 2, "Heroic" }, { 23, "Mythic" } }
local DIFF_RAID = { { 14, "Normal" }, { 15, "Heroic" }, { 16, "Mythic" } }

-- section key, title, entries (key, label, icon)
Tools.SECTIONS = {
    { key = "timers", title = "Timers", entries = {
        { key = "pull", label = "Pull", kind = "chips" },
        { key = "break", label = "Break", kind = "chips" },
        { key = "cancelPull", label = "Cancel countdown", icon = "Interface\\Buttons\\UI-GroupLoot-Pass-Up" },
    } },
    { key = "group", title = "Group", entries = {
        { key = "readyCheck", label = "Ready Check", icon = "Interface\\RaidFrame\\ReadyCheck-Ready", noCrop = true },
        { key = "roleCheck", label = "Role Check", icon = "Interface\\Icons\\Achievement_GuildPerk_EverybodysFriend" },
        { key = "everyoneAssist", label = "Everyone is Assistant", icon = "Interface\\GroupFrame\\UI-Group-AssistantIcon", noCrop = true },
        { key = "convert", label = "Convert to Raid", icon = "Interface\\Icons\\Achievement_GuildPerk_Mobilization" },
        { key = "disband", label = "Disband Group", icon = "Interface\\Icons\\Ability_Vanish", danger = true },
    } },
    { key = "setup", title = "Setup Manager", entries = {
        { key = "arrange", label = "Default Arrangement", icon = "Interface\\Icons\\INV_Misc_GroupLooking" },
        { key = "split", label = "Split Groups", icon = "Interface\\Icons\\Ability_Warrior_DefensiveStance" },
        { key = "undo", label = "Undo Arrangement", icon = "Interface\\Buttons\\UI-RefreshButton", noCrop = true },
    } },
    { key = "markers", title = "Markers", entries = {
        { key = "clearWorld", label = "Clear World Markers", icon = "Interface\\Icons\\Spell_Fire_Flare", secure = true },
        { key = "clearIcons", label = "Clear Raid Icons", icon = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", noCrop = true, secure = true },
    } },
    { key = "instance", title = "Instance", entries = {
        { key = "dungeonDifficulty", label = "Dungeon", kind = "segments", list = DIFF_DUNGEON },
        { key = "raidDifficulty", label = "Raid", kind = "segments", list = DIFF_RAID },
        { key = "resetInstances", label = "Reset All Instances", icon = "Interface\\Icons\\INV_Misc_Rune_01", danger = true },
    } },
    { key = "misc", title = "Misc", entries = {
        { key = "raidManager", label = "Open Raid Manager", icon = "Interface\\Icons\\INV_Misc_Book_09" },
        { key = "options", label = "World Marks Options", icon = "Interface\\Icons\\INV_Misc_Gear_01" },
    } },
}

-- labels for the options page (show / hide entries)
function Tools:EntryList()
    local out = {}
    for _, s in ipairs(self.SECTIONS) do
        for _, e in ipairs(s.entries) do out[#out + 1] = { section = s.key, key = e.key, label = e.label } end
    end
    return out
end

local function DB() return WM:ToolsDB() end

-------------------------------------------------------------------------------
-- Rules: reason a row is unavailable (nil = allowed)
-------------------------------------------------------------------------------
local function NeedLeader()
    if WM:InCombat() then return "Not available in combat." end
    if not WM:InGroup() then return "You are not in a group." end
    if not WM:IsLeader() then return "Requires group leader." end
    return nil
end

local function DifficultyBlock()
    if WM:InCombat() then return "Not available in combat." end
    if WM:InGroup() and not WM:IsLeader() then return "Requires group leader." end
    return nil
end

local function GroupSize()
    local n = WM.PlainNumber(GetNumGroupMembers()) or 0
    return n
end

Tools.RULES = {
    pull = function() return WM:PullBlock() end,
    ["break"] = function() return WM:BreakBlock() end,
    cancelPull = function()
        if not WM:PullRunning() then return "No countdown is running." end
        return WM:PullBlock()
    end,
    readyCheck = function() return WM:LeadBlock(true) end,
    roleCheck = function() return WM:LeadBlock(true) end,
    everyoneAssist = function()
        local b = NeedLeader()
        if b then return b end
        if not WM:InRaid() then return "Only in a raid group." end
        return nil
    end,
    convert = function()
        local b = NeedLeader()
        if b then return b end
        if WM:InRaid() and GroupSize() > 5 then return "A raid can only become a party with 5 or fewer members." end
        local allowed = C_PartyInfo and C_PartyInfo.AllowedToDoPartyConversion
        if allowed and not WM.Bool(allowed(not WM:InRaid())) then return "The group can't be converted right now." end
        return nil
    end,
    disband = function() return NeedLeader() end,
    arrange = function() return WM.Setup and WM.Setup:Block() end,
    split = function() return WM.Setup and WM.Setup:Block() end,
    undo = function()
        if not (WM.Setup and WM.Setup:CanUndo()) then return "Nothing to undo." end
        return WM.Setup:Block()
    end,
    clearWorld = function() if not WM:CanMark() then return "Requires raid leader or assistant." end end,
    clearIcons = function() if not WM:CanMark() then return "Requires raid leader or assistant." end end,
    dungeonDifficulty = DifficultyBlock,
    raidDifficulty = DifficultyBlock,
    resetInstances = function()
        if WM:InCombat() then return "Not available in combat." end
        if WM:InGroup() and not WM:IsLeader() then return "Requires group leader." end
        if WM.Bool((IsInInstance())) then return "Leave the instance first." end
        return nil
    end,
    raidManager = function() return nil end,
    options = function() return nil end,
}

local TIPS = {
    cancelPull = "Stops the running pull countdown for everyone.",
    readyCheck = "Asks everyone in the group whether they are ready.",
    roleCheck = "Asks everyone to confirm their role.",
    everyoneAssist = "Gives every raid member assistant rights (marks, ready checks, countdowns).",
    convert = "Turns the party into a raid group or a small raid back into a party.",
    disband = "Removes every member from the group, then you leave as well.",
    arrange = "Sorts groups into a default order (tanks - melee - ranged - healer).",
    split = "Splits the group evenly into 2 groups. It will even out tanks, melee, ranged and healers, as well as trying to balance the groups by class and specs.",
    undo = "Restores the group layout from before the last arrangement.",
    clearWorld = "Removes every world marker.",
    clearIcons = "Removes every raid target icon.",
    dungeonDifficulty = "Dungeon difficulty for the next dungeon you enter.",
    raidDifficulty = "Raid difficulty.",
    resetInstances = "Resets all non-saved instances (your group's announce of the reset follows the Quality of Life settings).",
    raidManager = "Opens Blizzard's raid tab of the social window.",
    options = "Opens the World Marks options.",
}

-------------------------------------------------------------------------------
-- Actions
-------------------------------------------------------------------------------
local function Members()
    local out = {}
    local me = WM.PlainString(UnitName("player"))
    if WM:InRaid() then
        for i = 1, GroupSize() do
            local name = WM.PlainString((GetRaidRosterInfo(i)))
            if name and name ~= me then out[#out + 1] = name end
        end
    else
        for i = 1, 4 do
            local u = "party" .. i
            if WM.Bool(UnitExists(u)) then
                local name = WM.PlainString(GetUnitName(u, true))
                if name then out[#out + 1] = name end
            end
        end
    end
    return out
end

local function Disband()
    if NeedLeader() then return end
    local uninvite = (C_PartyInfo and C_PartyInfo.UninviteUnit) or UninviteUnit
    local list = Members()
    for _, name in ipairs(list) do uninvite(name) end
    local leave = (C_PartyInfo and C_PartyInfo.LeaveParty) or LeaveParty
    if leave then leave() end
    WM:Notify(("Group disbanded (%d removed)."):format(#list))
end

Tools.ACTIONS = {
    cancelPull = function() WM:CancelPull() end,
    readyCheck = function() WM:ReadyCheck() end,
    roleCheck = function() WM:RoleCheck() end,
    everyoneAssist = function()
        local set = C_PartyInfo and C_PartyInfo.SetEveryoneIsAssistant or SetEveryoneIsAssistant
        if set then set(not (IsEveryoneAssistant and WM.Bool(IsEveryoneAssistant()))) end
    end,
    convert = function()
        if WM:InRaid() then
            local f = (C_PartyInfo and C_PartyInfo.ConvertToParty) or ConvertToParty
            if f then f() end
        else
            local f = (C_PartyInfo and C_PartyInfo.ConvertToRaid) or ConvertToRaid
            if f then f() end
        end
    end,
    disband = function()
        Tools:Close()
        WM:Confirm("Disband the group?\nEveryone is removed, then you leave.", "Disband", Disband)
    end,
    arrange = function() WM.Setup:Arrange("DEFAULT") end,
    split = function() WM.Setup:Arrange("SPLIT") end,
    undo = function() WM.Setup:Undo() end,
    resetInstances = function()
        Tools:Close()
        WM:Confirm("Reset all instances?", "Reset", function()
            if not Tools.RULES.resetInstances() then ResetInstances() end
        end)
    end,
    raidManager = function()
        Tools:Close()
        if ToggleRaidFrame then ToggleRaidFrame() elseif ToggleFriendsFrame then ToggleFriendsFrame(3) end
    end,
    options = function()
        Tools:Close()
        if GUI.Options then GUI.Options:Open("worldmarks") end
    end,
}

-------------------------------------------------------------------------------
-- Building
-------------------------------------------------------------------------------
local function RowTooltip(self)
    local e = self.entry
    if not e then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(self.titleText or e.label, 1, 1, 1)
    local tip = TIPS[e.key]
    if tip then GameTooltip:AddLine(tip, 0.75, 0.77, 0.8, true) end
    if (e.key == "arrange" or e.key == "split") and WM.Setup then
        WM.Setup:AddPreview(GameTooltip, e.key == "split" and "SPLIT" or "DEFAULT")
    end
    local block = Tools.RULES[e.key] and Tools.RULES[e.key]()
    if block then GameTooltip:AddLine(block, 1, 0.35, 0.35, true) end
    GameTooltip:Show()
end

local function ApplyRowFont(fs, size)
    local cfg = DB().text
    T:ApplyTextFont(fs, cfg, size or cfg.size, nil, "text")
end

local function ActionRow(parent, e)
    local b = CreateFrame("Button", e.secure and ("GravityUI_WMTool_" .. e.key) or nil, parent,
        e.secure and "SecureActionButtonTemplate" or nil)
    b:SetHeight(ROW_H)
    b.entry = e
    if e.secure then b:RegisterForClicks("AnyDown", "AnyUp") else b:RegisterForClicks("LeftButtonUp") end
    WM:StyleButton(b, { plain = true, variant = e.danger and "danger" or nil })
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", 6, 0)
    icon:SetTexture(e.icon)
    if not e.noCrop then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    U.FrameData(b).icon = icon
    local fs = b:CreateFontString(nil, "OVERLAY")
    ApplyRowFont(fs)
    fs:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    fs:SetPoint("RIGHT", -24, 0)
    fs:SetJustifyH("LEFT")
    fs:SetText(e.label)
    U.FrameData(b).label = fs
    if e.danger then U.FrameData(b).color = { 0.95, 0.3, 0.3 } end
    -- check mark (everyone assist)
    local check = b:CreateTexture(nil, "OVERLAY")
    check:SetSize(14, 14)
    check:SetPoint("RIGHT", -6, 0)
    check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    check:Hide()
    b.check = check

    if e.secure then
        if e.key == "clearWorld" then
            b:SetAttribute("type", "macro")
            b:SetAttribute("macrotext", WM.ClearAllWorldMacro())
        else
            b:SetAttribute("type", "raidtarget")
            b:SetAttribute("action", "clear-all")
        end
        b:HookScript("PostClick", function() if WM.Bar then WM.Bar:QueueActive() end end)
    else
        b:SetScript("OnClick", function(self)
            if U.FrameData(self).disabled then return end
            WM.PlayClick()
            local fn = Tools.ACTIONS[e.key]
            if fn then fn() end
            C_Timer.After(0.2, function() Tools:UpdateStates() end)
        end)
    end
    b:HookScript("OnEnter", RowTooltip)
    b:HookScript("OnLeave", GameTooltip_Hide)
    return b
end

local function SmallButton(parent, w)
    local c = CreateFrame("Button", nil, parent)
    c:SetSize(w or 30, 18)
    WM:StyleButton(c)
    c.text = c:CreateFontString(nil, "OVERLAY")
    ApplyRowFont(c.text, 11)
    c.text:SetPoint("CENTER")
    U.FrameData(c).label = c.text
    U.FrameData(c).activeText = true
    return c
end

-- "Pull   [5] [10] [15] [..]"  /  running: "Pull 7s   [Stop]"
local function ChipRow(parent, e)
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight(ROW_H)
    f.entry = e
    f:EnableMouse(true)
    local fs = f:CreateFontString(nil, "OVERLAY")
    ApplyRowFont(fs)
    fs:SetPoint("LEFT", 8, 0)
    fs:SetJustifyH("LEFT")
    fs:SetText(e.label)
    f.label = fs
    f.chips = {}
    for i = 1, 4 do
        local c = SmallButton(f, 30)
        c:SetScript("OnClick", function(self)
            if f.disabled or not self.value then return end
            WM.PlayClick()
            if e.key == "pull" then WM:StartPull(self.value) else WM:StartBreak(self.value) end
            C_Timer.After(0.1, function() Tools:UpdateTimers() end)
        end)
        c:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(e.key == "pull" and ("Pull in %d seconds"):format(self.value or 0)
                or ("Break: %d minutes"):format(self.value or 0), 1, 1, 1)
            if f.reason then GameTooltip:AddLine(f.reason, 1, 0.35, 0.35, true) end
            GameTooltip:Show()
        end)
        c:HookScript("OnLeave", GameTooltip_Hide)
        f.chips[i] = c
    end
    local custom = SmallButton(f, 26)
    custom.text:SetText("...")
    custom:SetScript("OnClick", function(self)
        if f.disabled then return end
        WM.PlayClick()
        if e.key == "pull" then WM:OpenPullInput(self) else WM:OpenBreakInput(self) end
    end)
    custom:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(e.key == "pull" and "Custom pull timer" or "Custom break", 1, 1, 1)
        GameTooltip:AddLine("Type a value, Enter starts it.", 0.75, 0.77, 0.8, true)
        GameTooltip:Show()
    end)
    custom:HookScript("OnLeave", GameTooltip_Hide)
    f.custom = custom
    local stop = SmallButton(f, 56)
    stop.text:SetText("Stop")
    U.FrameData(stop).color = { 0.95, 0.3, 0.3 }
    stop:SetScript("OnClick", function()
        WM.PlayClick()
        if e.key == "pull" then WM:CancelPull() else WM:CancelBreak() end
        C_Timer.After(0.1, function() Tools:UpdateTimers() end)
    end)
    f.stop = stop
    f:SetScript("OnEnter", function(self)
        if not self.reason then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(e.label, 1, 1, 1)
        GameTooltip:AddLine(self.reason, 1, 0.35, 0.35, true)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", GameTooltip_Hide)
    return f
end

-- "Dungeon   [Normal][Heroic][Mythic]"
local function SegmentRow(parent, e)
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight(ROW_H)
    f.entry = e
    f:EnableMouse(true)
    local fs = f:CreateFontString(nil, "OVERLAY")
    ApplyRowFont(fs)
    fs:SetPoint("LEFT", 8, 0)
    fs:SetText(e.label)
    f.label = fs
    f.segs = {}
    local prev
    for i = #e.list, 1, -1 do
        local item = e.list[i]
        local s = SmallButton(f, 56)
        s.value = item[1]
        s.text:SetText(item[2])
        if prev then s:SetPoint("RIGHT", prev, "LEFT", -2, 0) else s:SetPoint("RIGHT", f, "RIGHT", -6, 0) end
        prev = s
        s:SetScript("OnClick", function(self)
            if f.disabled then return end
            WM.PlayClick()
            if e.key == "dungeonDifficulty" then SetDungeonDifficultyID(self.value)
            else SetRaidDifficultyID(self.value) end
            C_Timer.After(0.3, function() Tools:UpdateStates() end)
        end)
        s:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(e.label .. ": " .. item[2], 1, 1, 1)
            if TIPS[e.key] then GameTooltip:AddLine(TIPS[e.key], 0.75, 0.77, 0.8, true) end
            if f.reason then GameTooltip:AddLine(f.reason, 1, 0.35, 0.35, true) end
            GameTooltip:Show()
        end)
        s:HookScript("OnLeave", GameTooltip_Hide)
        f.segs[i] = s
    end
    return f
end

-- collapsed sections: saved, or only for this opening of the panel
local sessionCollapsed = {}
local function CollapsedSet()
    local db = DB()
    return db.rememberCollapsed and db.collapsed or sessionCollapsed
end

local function SectionHeader(parent, s)
    local h = CreateFrame("Button", nil, parent)
    h:SetHeight(HEAD_H)
    local fs = h:CreateFontString(nil, "OVERLAY")
    local cfg = DB().header
    T:ApplyTextFont(fs, cfg, cfg.size)
    fs:SetPoint("LEFT", 6, 0)
    fs:SetText(GUI:Upper(GUI:Tr(s.title)))
    h.label = fs
    local line = W:Tex(h, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("LEFT", fs, "RIGHT", 8, 0)
    line:SetPoint("RIGHT", -18, 0)
    h.line = line
    local arrow = h:CreateFontString(nil, "OVERLAY")
    T:ApplyTextFont(arrow, cfg, cfg.size)
    arrow:SetPoint("RIGHT", -6, 0)
    arrow:SetText("-")
    h.arrow = arrow
    h:SetScript("OnClick", function()
        local c = CollapsedSet()
        c[s.key] = not c[s.key] or nil
        WM.PlayClick()
        Tools:Layout()
    end)
    return h
end

function Tools:Build()
    if self.panel then return end
    local p = CreateFrame("Frame", "GravityUI_WMToolsPanel", UIParent)
    p:SetSize(WIDTH, 100)
    p:SetFrameStrata("DIALOG")
    p:SetFrameLevel(20)
    p:SetToplevel(true)
    p:SetClampedToScreen(true)
    p:EnableMouse(true)
    GUI:Style(p, "window")
    tinsert(UISpecialFrames, "GravityUI_WMToolsPanel")

    local title = p:CreateFontString(nil, "OVERLAY")
    p.title = title
    title:SetPoint("TOPLEFT", 10, -9)
    local close = W:CloseButton(p, function() Tools:Close() end)
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -3, -3)
    local accent = W:Tex(p, "ARTWORK")
    accent:SetPoint("TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", -1, -1)
    accent:SetHeight(2)
    p.accent = accent

    -- click outside closes
    local catcher = CreateFrame("Button", nil, p)
    catcher:SetFrameStrata("DIALOG")
    catcher:SetFrameLevel(1)
    catcher:SetAllPoints(UIParent)
    catcher:RegisterForClicks("AnyUp")
    catcher:SetScript("OnClick", function() Tools:Close() end)
    p.catcher = catcher

    for _, s in ipairs(self.SECTIONS) do
        local sec = { def = s, header = SectionHeader(p, s), rows = {} }
        for _, e in ipairs(s.entries) do
            local row
            if e.kind == "chips" then row = ChipRow(p, e)
            elseif e.kind == "segments" then row = SegmentRow(p, e)
            else row = ActionRow(p, e) end
            row:SetFrameLevel(p:GetFrameLevel() + 2)
            sec.rows[#sec.rows + 1] = row
            self.rows[e.key] = row
        end
        self.sections[#self.sections + 1] = sec
    end

    p:SetScript("OnHide", function()
        GUI.Tick:Remove("worldmarks:tools")
        wipe(sessionCollapsed)
        GameTooltip:Hide()
        if WM.Bar then WM.Bar.hovered = false; WM.Bar:UpdateFade() end
    end)
    p:Hide()
    self.panel = p
end

-------------------------------------------------------------------------------
-- Layout / styling (out of combat - the panel holds secure rows)
-------------------------------------------------------------------------------
local function EntryShown(key)
    return not DB().hidden[key]
end

function Tools:Style()
    local p = self.panel
    local db = DB()
    T:ApplyTextFont(p.title, db.text, (db.text.size or 12) + 1, nil, "text")
    p.title:SetText(T:AccentText("Raid Tools"))
    p.accent:SetVertexColor(T:Accent())
    for _, sec in ipairs(self.sections) do
        local h = sec.header
        T:ApplyTextFont(h.label, db.header, db.header.size)
        T:ApplyTextFont(h.arrow, db.header, db.header.size)
        local r, g, b = T:Accent()
        h.label:SetTextColor(r, g, b)
        h.arrow:SetTextColor(r, g, b)
        h.line:SetVertexColor(r, g, b, 0.25)
        for _, row in ipairs(sec.rows) do
            local fd = U.FrameData(row)
            if fd.label then ApplyRowFont(fd.label) end
            if row.label then ApplyRowFont(row.label) end
            for _, c in ipairs(row.chips or {}) do ApplyRowFont(c.text, 11) end
            for _, c in ipairs(row.segs or {}) do ApplyRowFont(c.text, 11) end
            if row.custom then ApplyRowFont(row.custom.text, 11) end
            if row.stop then ApplyRowFont(row.stop.text, 11) end
        end
    end
end

function Tools:Layout()
    local p = self.panel
    if not p or InCombatLockdown() then return end
    local db = DB()
    local y = -30
    local innerW = WIDTH - PAD * 2
    for _, sec in ipairs(self.sections) do
        local key = sec.def.key
        local any = false
        for _, row in ipairs(sec.rows) do if EntryShown(row.entry.key) then any = true end end
        local show = db.sections[key] ~= false and any
        sec.header:SetShown(show)
        local collapsed = CollapsedSet()[key] and true or false
        if show then
            sec.header:ClearAllPoints()
            sec.header:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, y)
            sec.header:SetWidth(innerW)
            sec.header.arrow:SetText(collapsed and "+" or "-")
            y = y - HEAD_H - 2
        end
        for _, row in ipairs(sec.rows) do
            local vis = show and not collapsed and EntryShown(row.entry.key)
            row:SetShown(vis)
            if vis then
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, y)
                row:SetWidth(innerW)
                y = y - ROW_H - 1
            end
        end
        if show then y = y - 6 end
    end
    p:SetHeight(-y + PAD - 4)
    p:SetScale(db.scale or 1)
    if not db.rememberCollapsed then wipe(db.collapsed) end
    self:UpdateStates()
end

-------------------------------------------------------------------------------
-- States (enabled / reason / labels / current difficulty)
-------------------------------------------------------------------------------
local function SetRowEnabled(row, reason)
    local disabled = reason ~= nil
    row.reason = reason
    if row.chips or row.segs then
        row.disabled = disabled
        row.label:SetAlpha(disabled and 0.5 or 1)
        for _, c in ipairs(row.chips or {}) do WM:SetButtonState(c, "disabled", disabled) end
        for _, c in ipairs(row.segs or {}) do WM:SetButtonState(c, "disabled", disabled) end
        if row.custom then WM:SetButtonState(row.custom, "disabled", disabled) end
    else
        WM:SetButtonState(row, "disabled", disabled)
    end
end

local TIMER_KEYS = { "pull", "break" }
function Tools:UpdateTimers()
    if not self:IsOpen() then return end
    for _, key in ipairs(TIMER_KEYS) do
        local row = self.rows[key]
        if row and row:IsShown() then
            local running, rem, presets
            if key == "pull" then
                running, rem, presets = WM:PullRunning(), WM:PullRemaining(), WM:PullDB().presets
            else
                running, rem, presets = WM:BreakRunning(), WM:BreakRemaining(), WM:BreakDB().presets
            end
            if running then
                row.label:SetText(key == "pull" and ("Pull  " .. T:AccentText(("%ds"):format(math.ceil(rem))))
                    or ("Break  " .. T:AccentText(WM.Clock(rem))))
            else
                row.label:SetText(key == "pull" and "Pull" or "Break")
            end
            -- chips right-aligned: [p1][p2][p3][p4][...] or [Stop]
            local prev
            row.stop:SetShown(running)
            row.custom:SetShown(not running)
            if running then
                row.stop:ClearAllPoints()
                row.stop:SetPoint("RIGHT", row, "RIGHT", -6, 0)
            else
                row.custom:ClearAllPoints()
                row.custom:SetPoint("RIGHT", row, "RIGHT", -6, 0)
                prev = row.custom
            end
            for i = 4, 1, -1 do
                local c = row.chips[i]
                local v = presets[i]
                if not running and v and v > 0 then
                    c.value = v
                    c.text:SetText(tostring(v))
                    c:ClearAllPoints()
                    c:SetPoint("RIGHT", prev, "LEFT", -2, 0)
                    prev = c
                    c:Show()
                else
                    c:Hide()
                end
            end
        end
    end
    local cp = self.rows.cancelPull
    if cp and cp:IsShown() then SetRowEnabled(cp, self.RULES.cancelPull()) end
end

function Tools:UpdateStates()
    if not self:IsOpen() then return end
    for key, row in pairs(self.rows) do
        local rule = self.RULES[key]
        SetRowEnabled(row, rule and rule() or nil)
    end
    -- labels / checks
    local conv = self.rows.convert
    local convText = WM:InRaid() and "Convert to Party" or "Convert to Raid"
    U.FrameData(conv).label:SetText(convText)
    conv.titleText = convText
    local disband = self.rows.disband
    local disText = WM:InRaid() and "Disband Raid" or "Disband Group"
    U.FrameData(disband).label:SetText(disText)
    disband.titleText = disText
    local ea = self.rows.everyoneAssist
    ea.check:SetShown(WM:InRaid() and IsEveryoneAssistant and WM.Bool(IsEveryoneAssistant()) or false)
    ea.check:SetVertexColor(T:Accent())
    -- current difficulty = active segment
    local dd = WM.PlainNumber(GetDungeonDifficultyID and GetDungeonDifficultyID())
    local rd = WM.PlainNumber(GetRaidDifficultyID and GetRaidDifficultyID())
    for _, s in ipairs(self.rows.dungeonDifficulty.segs) do WM:SetButtonState(s, "active", s.value == dd) end
    for _, s in ipairs(self.rows.raidDifficulty.segs) do WM:SetButtonState(s, "active", s.value == rd) end
    self:UpdateTimers()
end

-------------------------------------------------------------------------------
-- Open / close
-------------------------------------------------------------------------------
function Tools:IsOpen()
    return self.panel and self.panel:IsShown() or false
end

function Tools:Open(anchor)
    if InCombatLockdown() then
        WM:Notify("The tools panel is not available in combat.")
        return
    end
    self:Build()
    self:Style()
    self:Layout()
    WM:PlaceNear(self.panel, anchor or (WM.Bar and WM.Bar.buttons.tools), 4)
    self.panel:Show()
    self.panel:Raise()
    self:UpdateStates()
    GUI.Tick:Add("worldmarks:tools", function() Tools:UpdateTimers() end, 0.25)
    if WM.Bar then WM.Bar.hovered = true; WM.Bar:UpdateFade() end
    if WM.Setup then WM.Setup:ScanSpecs() end
end

function Tools:Close()
    if not self:IsOpen() or InCombatLockdown() then return end
    self.panel:Hide()
end

function Tools:Toggle(anchor)
    if self:IsOpen() then self:Close() else self:Open(anchor) end
end

-------------------------------------------------------------------------------
-- Part lifecycle
-------------------------------------------------------------------------------
function Tools:Refresh()
    if self:IsOpen() then
        self:Style()
        self:Layout()
    end
end

function Tools:GroupChanged()
    self:UpdateStates()
end

-- PLAYER_REGEN_DISABLED runs before the lockdown: protected Hide still works
function Tools:CombatStart()
    if self:IsOpen() then self.panel:Hide() end
    WM:CloseNumberPopup()
end

function Tools:Disable()
    if self:IsOpen() and not InCombatLockdown() then self.panel:Hide() end
end
