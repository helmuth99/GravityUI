-------------------------------------------------------------------------------
-- GravityUI v2 - Mythic+: teleport reminder
-- Joining a Group Finder group (or listing one yourself) for a dungeon with a
-- teleport shows a small popup with a one-click teleport button (Edit Mode
-- element "Teleport Reminder"). It goes away when you enter the dungeon,
-- leave the group, cast the teleport, enter combat or close it.
-- Secret-value / taint safety: the dungeon is read from the joined search
-- result (readable once joined) or your own active listing, every field is
-- checked; the spell written to the secure button is always our own plain
-- spell ID. The popup holds a secure button, so it is shown / hidden and
-- re-attributed out of combat only (hiding at PLAYER_REGEN_DISABLED is still
-- allowed).
-------------------------------------------------------------------------------
local _, GUI = ...
local MP = GUI:GetModule("MythicPlus")
if not MP or not MP.Dungeons then return end

local T = GUI.Theme
local D = MP.Dungeons
local Secret, PlainNumber, PlainString, Bool = MP.Secret, MP.PlainNumber, MP.PlainString, MP.Bool

local RM = {}
MP.Reminder = RM

local function DB() return MP:DB().reminder end

local pending       -- { spell, name, map }
local shownSpell    -- dedup: the dungeon already offered for this group

-------------------------------------------------------------------------------
-- Frame
-------------------------------------------------------------------------------
local function NewFS(parent, size)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(fs, size or 12)    -- a font before any SetText
    fs:SetWordWrap(false)
    return fs
end

function RM:Build()
    if self.frame then return end
    local holder = GUI:CreateMover(MP.REMINDER_MOVER, "Teleport Reminder", 220, 130, { "CENTER", "CENTER", 0, 150 })
    if MP.ReminderEditTabs then GUI:SetMoverSettings(MP.REMINDER_MOVER, MP:ReminderEditTabs()) end
    self.holder = holder
    local f = CreateFrame("Frame", "GravityUIv2_TeleportReminder", UIParent)
    f:SetFrameStrata("DIALOG")
    f:SetPoint("CENTER", holder, "CENTER")
    f:SetSize(220, 130)
    GUI:Style(f, "window")
    f:EnableMouse(true)
    f.accent = f:CreateTexture(nil, "ARTWORK")
    f.accent:SetTexture(GUI.Media.tex.white)
    f.title = NewFS(f, 11)
    f.title:SetText("Teleport Reminder")
    f.name = NewFS(f, 13)
    f.name:SetWordWrap(true)
    f.name:SetJustifyH("CENTER")
    local close = CreateFrame("Button", nil, f)
    close:SetSize(16, 16)
    close:SetPoint("TOPRIGHT", -5, -5)
    close.text = NewFS(close, 12)
    close.text:SetPoint("CENTER")
    close.text:SetText("x")
    close:SetScript("OnClick", function() RM:Dismiss() end)
    close:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    close:SetScript("OnLeave", function(s) s.text:SetTextColor(T:Color("textDim")) end)
    f.close = close

    local b = CreateFrame("Button", "GravityUIv2_TeleportReminderButton", f, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type", "spell")
    GUI:Style(b, "control")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetHideCountdownNumbers(true)
    b.cd:SetDrawEdge(false)
    b.cd:SetDrawBling(false)
    b.label = NewFS(b, 12)
    b.label:SetText("Teleport")
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetTexture(GUI.Media.tex.white)
    b.hl:SetVertexColor(1, 1, 1, 0.08)
    b.hl:SetAllPoints()
    b:SetScript("OnEnter", function(s)
        local p = pending or RM.sample
        if not p then return end
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        if not D.Known(p.spell) then
            GameTooltip:AddLine("Teleport not learned", 1, 0.3, 0.3)
            GameTooltip:AddLine("You haven't unlocked this dungeon's teleport yet.", 0.8, 0.8, 0.8, true)
        elseif D.Cooldown(p.spell) then
            GameTooltip:AddLine("Teleport on cooldown", 1, 0.8, 0)
        else
            GameTooltip:AddLine("Teleport to " .. (p.name or "the dungeon"), 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    f.button = b

    local off = CreateFrame("Button", nil, f)
    off:SetSize(120, 14)
    off.text = NewFS(off, 10)
    off.text:SetPoint("CENTER")
    off.text:SetText("Turn this reminder off")
    off.text:SetTextColor(0.5, 0.5, 0.5)
    off:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 0.3, 0.3) end)
    off:SetScript("OnLeave", function(s) s.text:SetTextColor(0.5, 0.5, 0.5) end)
    off:SetScript("OnClick", function()
        DB().enabled = false
        GUI:Print("Teleport reminder turned off (Mythic+ > Teleports > Reminder).")
        MP:Refresh()
        GUI:NotifySettingsChanged()
    end)
    f.off = off
    MP:MakeDraggable(f, MP.REMINDER_MOVER, function() return DB().drag end)
    f:Hide()
    self.frame = f
end

function RM:Layout(p)
    local f = self.frame
    local db = DB()
    local w = db.width
    f:SetScale(db.scale)
    f:SetWidth(w)
    local ar, ag, ab = T:Accent()
    f.accent:ClearAllPoints()
    f.accent:SetPoint("TOPLEFT")
    f.accent:SetPoint("BOTTOMLEFT")
    f.accent:SetWidth(2)
    f.accent:SetVertexColor(ar, ag, ab, 1)
    T:ApplyTextFont(f.title, db.title)
    f.title:SetTextColor(ar, ag, ab)
    f.title:ClearAllPoints()
    f.title:SetPoint("TOPLEFT", 10, -8)
    f.close.text:SetTextColor(T:Color("textDim"))
    T:ApplyTextFont(f.name, db.name)
    f.name:SetWidth(w - 20)
    f.name:ClearAllPoints()
    f.name:SetPoint("TOP", f, "TOP", 0, -10 - (db.title.size or 11) - 8)
    f.name:SetText(p.name or "")
    local nameH = math.max(db.name.size or 13, f.name:GetStringHeight() or 13)
    local b = f.button
    local bh = db.buttonHeight
    -- a protected frame may only anchor to frames, never to regions (texts)
    local top = 10 + (db.title.size or 11) + 8 + nameH + 8
    b:ClearAllPoints()
    b:SetPoint("TOP", f, "TOP", 0, -top)
    b:SetSize(w - 20, bh)
    local isz = bh - 12
    b.icon:ClearAllPoints()
    b.icon:SetPoint("LEFT", b, "LEFT", 6, 0)
    b.icon:SetSize(isz, isz)
    b.icon:SetTexture(D.Icon(p.spell, p.map))
    local known = D.Known(p.spell)
    b.icon:SetDesaturated(not known)
    b.icon:SetAlpha(known and 1 or 0.5)
    b.cd:ClearAllPoints()
    b.cd:SetPoint("LEFT", b, "LEFT", 6, 0)
    b.cd:SetSize(isz, isz)
    local s, d = D.Cooldown(p.spell)
    if s then b.cd:SetCooldown(s, d) else b.cd:Clear() end
    T:ApplyTextFont(b.label, db.button)
    b.label:ClearAllPoints()
    b.label:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
    b.label:SetText(known and "Teleport" or "Teleport (not learned)")
    b.label:SetTextColor(known and 1 or 0.6, known and 1 or 0.6, known and 1 or 0.6)
    b:SetAttribute("spell", p.spell)
    local h = top + bh + 10
    if db.offLink then
        f.off:ClearAllPoints()
        f.off:SetPoint("TOP", f, "TOP", 0, -(top + bh + 4))
        f.off:Show()
        h = h + 18
    else
        f.off:Hide()
    end
    f:SetHeight(h)
    local hw, hh = math.floor(w * db.scale + 0.5), math.floor(h * db.scale + 0.5)
    if hw ~= self.hw or hh ~= self.hh then
        self.hw, self.hh = hw, hh
        GUI:SetMoverSize(MP.REMINDER_MOVER, hw, hh)
    end
end

function RM:Sample()
    local pool = D.Pool()
    for _, map in ipairs(pool) do
        local sid = D.Spell(map)
        if sid then return { spell = sid, name = D.Name(map), map = map } end
    end
    return { spell = 1286807, name = D.Name(586), map = 586 }
end

-- show / hide out of combat (the popup holds a secure button)
function RM:Update()
    if not self.frame then return end
    GUI:RunOOC(function()
        local db = DB()
        local on = MP:IsEnabled() and db.enabled
        local preview = on and (MP.previewReminder or GUI:IsUnlocked()) and not MP:Filtered(MP.REMINDER_MOVER)
        local p = (on and pending) or (preview and RM:Sample()) or nil
        RM.sample = (not pending and preview) and p or nil
        if p then
            RM:Layout(p)
            RM.frame:Show()
        else
            RM.frame:Hide()
        end
    end, "mp:reminder")
end

function RM:Dismiss()
    pending = nil
    self:Update()
end

-------------------------------------------------------------------------------
-- Which dungeon?
-------------------------------------------------------------------------------
local function FromActivity(activityID)
    local map, name = D.MapFromActivity(activityID)
    local sid = map and D.Spell(map)
    if sid then return { spell = sid, name = name or D.Name(map), map = map } end
    return nil
end

local function JoinedGroup(resultID)
    if not (C_LFGList and C_LFGList.GetSearchResultInfo) or Secret(resultID) then return nil end
    local ok, info = pcall(C_LFGList.GetSearchResultInfo, resultID)
    if not ok or type(info) ~= "table" then return nil end
    local act = PlainNumber(info.activityID)
    if not act and type(info.activityIDs) == "table" and not Secret(info.activityIDs) then
        act = PlainNumber(info.activityIDs[1])
    end
    return act and FromActivity(act)
end

local function OwnListing()
    if not (C_LFGList and C_LFGList.GetActiveEntryInfo) then return nil end
    local ok, info = pcall(C_LFGList.GetActiveEntryInfo)
    if not ok or type(info) ~= "table" then return nil end
    local act = PlainNumber(info.activityID)
    if not act and type(info.activityIDs) == "table" and not Secret(info.activityIDs) then
        act = PlainNumber(info.activityIDs[1])
    end
    return act and FromActivity(act)
end

local function InDungeon()
    local inInstance, itype = IsInInstance()
    return Bool(inInstance) and PlainString(itype) == "party"
end

function RM:Offer(p, force)
    if not p then return end
    if not force and p.spell == shownSpell then return end
    shownSpell = p.spell
    if InDungeon() then return end
    pending = p
    self:Update()
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
function RM:OnEvent(event, ...)
    if event == "LFG_LIST_JOINED_GROUP" then
        local resultID = ...
        self:Offer(JoinedGroup(resultID), true)
    elseif event == "LFG_LIST_ACTIVE_ENTRY_UPDATE" then
        if DB().onListing then self:Offer(OwnListing(), false) end
    elseif event == "GROUP_ROSTER_UPDATE" then
        if not Bool(IsInGroup()) then
            pending, shownSpell = nil, nil
            self:Update()
        end
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        if InDungeon() then
            if pending then shownSpell = pending.spell end
            pending = nil
            self:Update()
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- still allowed at this point; a pending prompt comes back after combat
        if self.frame and self.frame:IsShown() then self.frame:Hide() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        self:Update()
    end
end

local EVENTS = {}
for _, e in ipairs({ "LFG_LIST_JOINED_GROUP", "LFG_LIST_ACTIVE_ENTRY_UPDATE", "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD",
                     "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do EVENTS[e] = "OnEvent" end

local castFrame = CreateFrame("Frame")
castFrame:SetScript("OnEvent", function(_, _, _, _, spellID)
    if pending and PlainNumber(spellID) == pending.spell then
        pending = nil
        RM:Update()
    end
end)

function RM:Refresh()
    self:Build()
    local on = MP:IsEnabled() and DB().enabled
    GUI:SetMoverEnabled(MP.REMINDER_MOVER, on and true or false)
    MP:SetEvents(RM, on and EVENTS or nil)
    if on then
        castFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        -- a /reload must not offer the current listing again
        if not self.seeded then
            self.seeded = true
            local p = OwnListing()
            if p then shownSpell = p.spell end
        end
    else
        castFrame:UnregisterAllEvents()
        pending = nil
    end
    self:Update()
end

function RM:Disable()
    MP:SetEvents(RM, nil)
    castFrame:UnregisterAllEvents()
    pending = nil
    self:Update()
    GUI:SetMoverEnabled(MP.REMINDER_MOVER, false)
end
