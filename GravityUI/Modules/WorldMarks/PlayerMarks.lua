-------------------------------------------------------------------------------
-- GravityUI - World Marks: raid & dungeon marks
--
--   Raid     a raid icon per raid member (by name) + custom targets (bosses /
--            NPCs by exact name)
--   Dungeon  an icon for the tank and one for the healer of a 5-player group
--
-- Marking is restricted in Midnight (SetRaidTarget needs a secure action), so
-- a "Set Marks" button appears with the ready check: a secure macro button
-- built out of combat ("/tm [@raid5] !6" lines - unit tokens, no names in the
-- macro for group members; "!" never toggles an icon off). It disappears when
-- clicked, when the ready check ends, when you answer it / close Blizzard's
-- ready check window (not for the leader who started it) and when combat
-- starts. Macros longer than 255 characters are chained with /click.
-------------------------------------------------------------------------------
local _, GUI = ...
local WM = GUI:GetModule("WorldMarks")
if not WM then return end

local U = GUI.Utils
local T = GUI.Theme

local PM = { chain = {} }
WM.PM = PM

local MACRO_LIMIT = 255
local function DB() return WM:MarksDB() end

-------------------------------------------------------------------------------
-- Names (secret-safe; realm-qualified for other realms)
-------------------------------------------------------------------------------
local function FullName(unit)
    return WM.PlainString(GetUnitName(unit, true))
end
PM.FullName = FullName

local function Short(name)
    return name and (name:match("^[^%-]+")) or name
end

local function GroupUnits()
    local out = {}
    if WM:InRaid() then
        for i = 1, WM.PlainNumber(GetNumGroupMembers()) or 0 do out[#out + 1] = "raid" .. i end
    else
        out[1] = "player"
        for i = 1, 4 do out[#out + 1] = "party" .. i end
    end
    return out
end
PM.GroupUnits = GroupUnits

-- stored key ("Name" or "Name-Realm") -> unit token in the current group
function PM:UnitByName(key)
    if type(key) ~= "string" or key == "" then return nil end
    local hasRealm = key:find("-", 1, true) ~= nil
    local fallback
    for _, unit in ipairs(GroupUnits()) do
        if WM.Bool(UnitExists(unit)) then
            local full = FullName(unit)
            if full then
                if full == key then return unit, full end
                if not hasRealm and Short(full) == key and not fallback then fallback = unit end
                if hasRealm and not full:find("-", 1, true) and Short(key) == full then fallback = fallback or unit end
            end
        end
    end
    if fallback then return fallback, FullName(fallback) end
    return nil
end

-------------------------------------------------------------------------------
-- Assignments + macro
-------------------------------------------------------------------------------
-- { { unit = , name = , mark = , custom = } } for the current group
function PM:Assignments()
    local db = DB()
    local list, used = {}, {}
    if WM:InRaid() then
        local keys = {}
        for key in pairs(db.raid.players) do keys[#keys + 1] = key end
        table.sort(keys)
        for _, key in ipairs(keys) do
            local mark = tonumber(db.raid.players[key])
            if mark and mark >= 1 and mark <= 8 and not used[mark] then
                local unit, name = self:UnitByName(key)
                if unit then
                    list[#list + 1] = { unit = unit, name = name or key, mark = mark }
                    used[mark] = true
                end
            end
        end
        table.sort(list, function(a, b) return a.mark < b.mark end)
        for _, t in ipairs(db.raid.targets) do
            local mark = tonumber(t.mark)
            if type(t.name) == "string" and t.name ~= "" and mark and mark >= 1 and mark <= 8 and not used[mark] then
                list[#list + 1] = { name = t.name, mark = mark, custom = true }
                used[mark] = true
            end
        end
    elseif WM:InGroup() then
        for _, unit in ipairs(GroupUnits()) do
            if WM.Bool(UnitExists(unit)) then
                local role = WM.PlainString(UnitGroupRolesAssigned(unit))
                local mark = role and tonumber(db.dungeon[role])
                if mark and mark >= 1 and mark <= 8 and not used[mark] then
                    list[#list + 1] = { unit = unit, name = FullName(unit) or unit, mark = mark }
                    used[mark] = true
                end
            end
        end
    end
    return list
end

function PM:Lines(list)
    local tm = WM.SlashTM()
    local lines = {}
    for _, a in ipairs(list) do
        if a.custom then
            -- clear first: a failed /targetexact must not mark the old target
            lines[#lines + 1] = WM.SlashClearTarget()
            lines[#lines + 1] = WM.SlashTargetExact() .. " " .. a.name
            lines[#lines + 1] = ("%s [@target,exists] !%d"):format(tm, a.mark)
        else
            lines[#lines + 1] = ("%s [@%s] !%d"):format(tm, a.unit, a.mark)
        end
    end
    return lines
end

local function ChainButton(i)
    local b = PM.chain[i]
    if b then return b end
    b = CreateFrame("Button", "GravityUI_WMSetMarks" .. i, UIParent, "SecureActionButtonTemplate")
    b:SetSize(1, 1)
    b:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -50, 50)
    b:SetAlpha(0)
    b:EnableMouse(false)
    b:RegisterForClicks("AnyDown", "AnyUp")
    -- "/click" sends the release phase: act on it
    b:SetAttribute("useOnKeyDown", false)
    PM.chain[i] = b
    PM.chainMax = math.max(PM.chainMax or 1, i)
    return b
end

-- splits the lines into <= 255 character chunks chained with /click
function PM:SplitMacro(lines)
    local reserve = #(WM.SlashClick() .. " GravityUI_WMSetMarks99") + 1
    local chunks, cur = {}, ""
    for _, l in ipairs(lines) do
        local add = (cur == "") and l or (cur .. "\n" .. l)
        if #add > MACRO_LIMIT - reserve and cur ~= "" then
            chunks[#chunks + 1] = cur
            cur = l
        else
            cur = add
        end
    end
    if cur ~= "" then chunks[#chunks + 1] = cur end
    return chunks
end

function PM:ApplyMacro(lines)
    local chunks = self:SplitMacro(lines)
    local b = self.button
    for i = 1, math.max(#chunks, self.chainMax or 1) do
        local target = (i == 1) and b or ChainButton(i)
        local text = chunks[i]
        if text and chunks[i + 1] then
            text = text .. "\n" .. WM.SlashClick() .. " " .. ChainButton(i + 1):GetName()
        end
        target:SetAttribute("type", text and "macro" or nil)
        target:SetAttribute("macrotext", text)
    end
end

-------------------------------------------------------------------------------
-- The button
-------------------------------------------------------------------------------
function PM:Create()
    if self.button then return true end
    if InCombatLockdown() then return false end
    local holder = GUI:CreateMover(WM.MARKS_MOVER, "Set Marks Button", 150, 26, { "TOP", "CENTER", 0, -70 })
    if WM.MarksEditTabs then GUI:SetMoverSettings(WM.MARKS_MOVER, WM:MarksEditTabs()) end
    local b = CreateFrame("Button", "GravityUI_WMSetMarks", UIParent, "SecureActionButtonTemplate")
    b:SetPoint("CENTER", holder, "CENTER")
    b:SetFrameStrata("DIALOG")
    b:SetFrameLevel(50)
    b:RegisterForClicks("AnyDown", "AnyUp")
    WM:StyleButton(b, { variant = "primary" })
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(WM.MarkerTexture(8))
    icon:SetSize(16, 16)
    U.FrameData(b).markIcon = icon
    local fs = WM:ButtonText(b, DB().button.text)
    fs:SetText("Set Marks")
    b.text = fs
    b:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Set Marks", 1, 1, 1)
        local list = PM.shownList or {}
        if PM.preview then
            GameTooltip:AddLine("Preview - clicking does nothing.", 0.75, 0.77, 0.8, true)
        end
        for _, a in ipairs(list) do
            GameTooltip:AddLine(WM.MarkerIcon(a.mark) .. "  " .. (Ambiguate and Ambiguate(a.name, "short") or a.name), 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", GameTooltip_Hide)
    b:HookScript("PostClick", function() PM:Clicked() end)
    b:Hide()
    self.button = b
    self.holder = holder
    return true
end

function PM:Style()
    local b = self.button
    local cfg = DB().button
    local w, h = math.max(60, cfg.width or 150), math.max(16, cfg.height or 26)
    GUI:SetMoverSize(WM.MARKS_MOVER, w, h)
    T:ApplyTextFont(b.text, cfg.text, cfg.text.size, nil, "text")
    local icon = U.FrameData(b).markIcon
    icon:SetSize(h - 10, h - 10)
    local tw = b.text:GetUnboundedStringWidth() or 60
    icon:ClearAllPoints()
    icon:SetPoint("CENTER", b, "CENTER", -(tw / 2) - 4, 0)
    b.text:ClearAllPoints()
    b.text:SetPoint("CENTER", b, "CENTER", (h - 10) / 2 + 2, 0)
    WM:PaintButton(b)
    GUI:RunOOC(function() b:SetSize(w, h) end, "wm-marks-size")
end

-------------------------------------------------------------------------------
-- Position: at Blizzard's ready check window (above / below / left / right,
-- distance + offset), else at the Edit Mode position. Below the window the
-- countdown bar of UI Styling counts as part of it. The secure button is
-- NOT anchored to Blizzard's frame (that would tie the two together in
-- combat): its spot is computed from the window's rectangle and set on
-- UIParent, out of combat only.
-------------------------------------------------------------------------------
local function ReadyCheckWindow()
    local f = _G.ReadyCheckListenerFrame
    if type(f) == "table" and f.IsVisible and f:IsVisible() then return f end
    return nil
end

-- rectangle of a frame in UIParent units (nil when not laid out yet)
local function Rect(f)
    local l, r, t, bt = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
    if not (l and r and t and bt) then return nil end
    local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return l * s, r * s, t * s, bt * s
end

function PM:Place()
    local b = self.button
    if not b then return end
    if InCombatLockdown() then
        GUI:RunOOC(function() PM:Place() end, "wm-marks-place")
        return
    end
    local cfg = DB().button
    local rc = cfg.rcAttach and ReadyCheckWindow()
    local l, r, t, bt
    if rc then l, r, t, bt = Rect(rc) end
    b:ClearAllPoints()
    if not l then
        b:SetPoint("CENTER", self.holder, "CENTER")
        return
    end
    local side = cfg.rcSide or "below"
    local gap, off = cfg.rcGap or 6, cfg.rcOffset or 0
    if side == "below" then
        local US = GUI:GetModule("UIStyling")
        local PT = US and US.PopupTimer
        local bar = PT and PT.ShownFrame and PT.ShownFrame("readycheck")
        if bar then
            local _, _, _, bb = Rect(bar)
            if bb and bb < bt then bt = bb end
        end
        b:SetPoint("TOP", UIParent, "BOTTOMLEFT", (l + r) / 2 + off, bt - gap)
    elseif side == "above" then
        b:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", (l + r) / 2 + off, t + gap)
    elseif side == "left" then
        b:SetPoint("RIGHT", UIParent, "BOTTOMLEFT", l - gap, (t + bt) / 2 + off)
    else
        b:SetPoint("LEFT", UIParent, "BOTTOMLEFT", r + gap, (t + bt) / 2 + off)
    end
end

function PM:ShowButton(list, preview)
    if not self:Create() then return end
    self.shownList = list
    self.preview = preview and true or false
    self.shownAt = GetTime()
    if preview then
        self:ApplyMacro({})
    else
        self:ApplyMacro(self:Lines(list))
    end
    self:Style()
    self:Place()
    self.button:SetAlpha(1)
    self.button:Show()
    GUI:SetMoverEnabled(WM.MARKS_MOVER, true)
    -- Blizzard's window and our countdown bar below it appear with the same
    -- event: place again once both are laid out
    C_Timer.After(0, function() PM:Place() end)
    C_Timer.After(0.2, function() PM:Place() end)
    -- the ready check lasts 35 s: never linger longer
    local token = self.shownAt
    C_Timer.After(40, function()
        if PM.shownAt == token and not WM:Previewing("marks") then PM:Hide() end
    end)
end

function PM:Hide()
    local b = self.button
    if not b or not b:IsShown() then return end
    if WM:Previewing("marks") and self.preview then return end
    self.shownList = nil
    if InCombatLockdown() then
        b:SetAlpha(0)
        GUI:RunOOC(function() b:Hide(); b:SetAlpha(1) end, "wm-marks-hide")
        return
    end
    b:Hide()
end

function PM:Clicked()
    if self.preview then
        WM:Notify("Set Marks preview - nothing was marked.")
        return
    end
    local list = self.shownList or {}
    self.preview = false
    self:Hide()
    if not DB().announce or #list == 0 then return end
    local parts = {}
    for _, a in ipairs(list) do
        parts[#parts + 1] = WM.MarkerIcon(a.mark) .. " " .. (Ambiguate and Ambiguate(a.name, "short") or a.name)
    end
    WM:Notify("Marks set: " .. table.concat(parts, "  "))
end

-------------------------------------------------------------------------------
-- Ready check flow
-------------------------------------------------------------------------------
function PM:CanShow()
    if not DB().enabled or InCombatLockdown() then return false end
    if not WM:InGroup() or not WM:CanMark() then return false end
    return true
end

function PM:READY_CHECK(_, initiator)
    if not self:CanShow() then return end
    local list = self:Assignments()
    if #list == 0 then return end
    local me = WM.PlainString(UnitName("player"))
    initiator = WM.PlainString(initiator)
    self.byMe = (WM.selfReadyCheck and GetTime() - WM.selfReadyCheck < 5)
        or (initiator and me and Short(initiator) == me) or false
    self:ShowButton(list)
    self:HookReadyCheckFrame()
end

function PM:READY_CHECK_FINISHED()
    self:Hide()
end

function PM:READY_CHECK_CONFIRM(_, unit)
    if self.byMe or self.preview then return end
    unit = WM.PlainString(unit)
    if unit and WM.Bool(UnitIsUnit(unit, "player")) then self:Hide() end
end

-- closing / answering Blizzard's ready check window hides ours too (the
-- leader who started the check gets no window, so it never applies there)
function PM:HookReadyCheckFrame()
    if self.hooked then return end
    local f = _G.ReadyCheckFrame
    if type(f) ~= "table" or not f.HookScript then return end
    self.hooked = true
    f:HookScript("OnHide", function()
        if PM.byMe or PM.preview then return end
        if PM.button and PM.button:IsShown() then PM:Hide() end
    end)
end

function PM:ManualShow()
    if not DB().enabled then WM:Notify("Raid & Dungeon Marks are turned off (World Marks options).") return end
    if InCombatLockdown() then WM:Notify("Not available in combat.") return end
    if not WM:InGroup() then WM:Notify("You are not in a group.") return end
    if not WM:CanMark() then WM:Notify("Requires raid leader or assistant.") return end
    local list = self:Assignments()
    if #list == 0 then WM:Notify("No marks configured for this group.") return end
    self.byMe = true
    self:ShowButton(list)
    WM:Notify("Click 'Set Marks' to apply.")
end

-------------------------------------------------------------------------------
-- Part lifecycle
-------------------------------------------------------------------------------
function PM:Enable()
    GUI:RegisterEvent("READY_CHECK", PM)
    GUI:RegisterEvent("READY_CHECK_FINISHED", PM)
    GUI:RegisterEvent("READY_CHECK_CONFIRM", PM)
    self.wasRaid = WM:InRaid()
end

function PM:Refresh()
    if not self:Create() then
        GUI:RunOOC(function() if WM:IsEnabled() then PM:Refresh() end end, "wm-marks-create")
        return
    end
    self:Style()
    if self.button:IsShown() then self:Place() end
    local preview = WM:Previewing("marks") and DB().enabled
    if preview then
        if not (self.button:IsShown() and self.preview) then
            local list = self:Assignments()
            if #list == 0 then list = { { name = "Tank", mark = 6 }, { name = "Healer", mark = 1 } } end
            GUI:RunOOC(function() PM:ShowButton(list, true) end, "wm-marks-preview")
        end
    elseif self.preview then
        self.preview = false
        GUI:RunOOC(function() PM:Hide() end, "wm-marks-preview")
    end
    GUI:SetMoverEnabled(WM.MARKS_MOVER, DB().enabled and true or false)
end

function PM:GroupChanged()
    local raid = WM:InRaid()
    if self.wasRaid and not raid and DB().clearOnLeave then wipe(DB().raid.players) end
    self.wasRaid = raid
    if self.button and self.button:IsShown() and not self.preview and not WM:CanMark() then self:Hide() end
end

-- PLAYER_REGEN_DISABLED runs before the lockdown: Hide still works
function PM:CombatStart()
    if self.button and self.button:IsShown() then
        self.preview = false
        self.shownList = nil
        self.button:Hide()
    end
end

function PM:Disable()
    GUI:UnregisterAllEvents(PM)
    if self.button then
        self.preview = false
        GUI:SetMoverEnabled(WM.MARKS_MOVER, false)
        self:Hide()
    end
end
