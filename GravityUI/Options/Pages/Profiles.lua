-------------------------------------------------------------------------------
-- GravityUI - Options: Profiles, Import / Export
--   Profiles tab   : Active profile | Specializations | Copy / Delete / Reset
--   Characters tab : every character with its profile (+ per-spec) | New characters
--   Community tab  : shipped profiles (Options/Pages/ProfilesCommunity.lua),
--                    only when at least one is registered
--   Import / Export tab
-- The logic lives in Core/DB.lua and Core/Profiles.lua (GUI.Profiles).
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local T = GUI.Theme
local U = GUI.Utils
local P = GUI.Profiles

local FULL = "__profile"
local ACCENT = "|cff30d1ff"

local function ProfileItems(exceptCurrent)
    local out = {}
    for _, name in ipairs(GUI:GetProfiles()) do
        if not (exceptCurrent and name == GUI:GetProfileName()) then
            out[#out + 1] = { value = name, text = name, raw = true }   -- (names: never translated)
        end
    end
    return out
end

local function ScopeItems()
    local out = { { value = FULL, text = "Entire profile (all modules)" }, { value = "theme", text = "Theme" } }
    for _, m in GUI:IterateModules() do
        if m.info.defaults then
            out[#out + 1] = { value = m.key, text = m.info.label }
        end
    end
    return out
end

local state = {
    newName = "", renameTo = "", copyFrom = nil, delete = nil, scope = FULL, importName = "", backup = nil,
}

-- structural changes (character list, renamed profiles): rebuild the pages
local invalidatePending = false
local function Invalidate()
    -- rename fires PROFILE_RENAMED + PROFILE_LIST_CHANGED: rebuild only once
    if invalidatePending then return end
    invalidatePending = true
    C_Timer.After(0, function()
        invalidatePending = false
        local O = GUI.Options
        if O and O.InvalidatePages then O:InvalidatePages() end
    end)
end
GUI:On("PROFILE_LIST_CHANGED", state, Invalidate)
GUI:On("PROFILE_RENAMED", state, Invalidate)

local function SpecLabel(s, active)
    local icon = s.icon and ("|T" .. s.icon .. ":14:14:0:0:64:64:5:59:5:59|t ") or ""
    return icon .. (s.name or "?") .. (active and "  |cff808080(active)|r" or "")
end

-- WoW Forever: one spec per class, per-spec profiles follow the talent group (dual spec)
local TXT = GUI.isForever and {
    section     = "Talent Groups",
    perSpec     = "Use a different profile per talent group",
    perSpecTip  = "Per character. Switching your talent group (dual spec) switches the profile automatically and live. ",
    noData      = "Talent group data is not available yet.",
    charToggle  = "Per talent group",
    charTip     = "Use a different profile for each talent group of this character.",
    charDDTip   = "This character uses per-talent-group profiles - set them below.",
    charUnknown = "Talent groups are known after the next login of this character.",
} or {
    section     = "Specializations",
    perSpec     = "Use a different profile per specialization",
    perSpecTip  = "Per character. Switching your specialization switches the profile automatically and live. ",
    noData      = "Specialization data is not available yet.",
    charToggle  = "Per specialization",
    charTip     = "Use a different profile for each specialization of this character.",
    charDDTip   = "This character uses per-specialization profiles - set them below.",
    charUnknown = "Specializations are known after the next login of this character.",
}

-- full-width multi-line text row inside a section, re-read on every refresh
local function InfoRow(S, lines, getText)
    local w = S:GetWidth() - 28
    local f = W:Label(S, "", 12, "textDim", w)
    f:SetHeight(lines * 15)
    f.layoutHeight = lines * 15
    f.text:SetJustifyH("LEFT")
    function f:Refresh() f.text:SetText(getText() or "") end
    f:Refresh()
    S:Custom(nil, f, true)
    return f
end

-------------------------------------------------------------------------------
-- Profiles tab
-------------------------------------------------------------------------------
local function BuildActive(L)
    local S = L:Section("Active Profile")
    S:Dropdown("Profile for this character", function() return ProfileItems() end,
        function() return GUI:GetProfileName() end,
        function(v)
            GUI:SetProfile(v)
            -- with per-spec profiles the choice also becomes the active spec's profile
            if P:IsSpecEnabled() then
                local spec = P:GetActiveSpecID()
                if spec then P:SetSpecProfile(spec, v) end
            end
        end,
        "Positions of all movable frames are part of the profile.")
    S:Skip()
    S:Edit("New profile name", function() return state.newName end, function(v) state.newName = v end)
    local function Create(copy)
        local n = U.Trim(state.newName or "")
        if n == "" then return GUI:Print("Enter a profile name first.") end
        if not GUI:NewProfile(n, copy and GUI:GetProfileName() or nil) then
            return GUI:Print("A profile with that name already exists.")
        end
        if P:IsSpecEnabled() then
            local spec = P:GetActiveSpecID()
            if spec then P:SetSpecProfile(spec, n) end
        end
        state.newName = ""
        GUI:Print("Created and activated profile:", n)
    end
    S:Button(nil, "Create empty", function() Create(false) end)
    S:Skip()
    S:Button(nil, "Create as copy of current", function() Create(true) end, "primary")
    S:Edit("Rename current profile to", function() return state.renameTo end, function(v) state.renameTo = v end)
    S:Button(nil, "Rename", function()
        local old = GUI:GetProfileName()
        local ok, err = GUI:RenameProfile(old, state.renameTo)
        if not ok then return GUI:Print("|cffff5555Rename failed:|r", err) end
        GUI:Printf("Profile renamed: %s -> %s%s|r (character and spec assignments updated).", old, ACCENT, GUI:GetProfileName())
        state.renameTo = ""
    end)
end

local function BuildSpecs(L)
    local S = L:Section(TXT.section)
    S:Toggle(TXT.perSpec,
        function() return P:IsSpecEnabled() end,
        function(v) P:SetSpecEnabled(v) end,
        TXT.perSpecTip
            .. "In combat the switch happens right after combat.")
    S:Toggle("Chat notice on automatic switch",
        function() return GUI.db.global.profilesys.notify ~= false end,
        function(v) GUI.db.global.profilesys.notify = v and true or false end,
        "Account-wide.")
    local specs = P:GetClassSpecs()
    if #specs == 0 then
        InfoRow(S, 1, function() return TXT.noData end)
        return
    end
    local active = P:GetActiveSpecID()
    for _, s in ipairs(specs) do
        local specID = s.id
        local dd = S:Dropdown(SpecLabel(s, specID == active), function() return ProfileItems() end,
            function() return P:GetSpecProfile(specID) or "" end,
            function(v) P:SetSpecProfile(specID, v) end)
        S:DependsOn(dd, function() return P:IsSpecEnabled() end)
    end
end

-------------------------------------------------------------------------------
-- Characters tab: every known character with its profile assignment.
-- Characters with the same profile share it automatically. Changes to other
-- characters are stored now and apply at their next login.
-------------------------------------------------------------------------------
local ROW_H = 62
local SPEC_H = 32
local DD_W = 200

local function CharName(key)
    local e = P:GetCharacter(key)
    return e and e.name or key
end

-- "Copy…": copy the character's current profile under a new name + assign it
local copyDlg
local function ShowCopyDialog(key)
    if not copyDlg then
        local d = W:Window("GravityUIProfileCopy", 440, 200, "Copy profile")
        d:SetFrameStrata("FULLSCREEN_DIALOG")   -- above the options window (Edit Mode: FULLSCREEN)
        d:SetFrameLevel(200)
        d.info = W:Label(d, "", 12, "text", 400)
        d.info:SetPoint("TOPLEFT", 20, -58)
        d.edit = W:EditBox(d, "New profile name", 400, function() return d.name end, function(v) d.name = v end)
        d.edit:SetPoint("TOPLEFT", 20, -96)
        local ok = W:Button(d, "Copy and assign", 160, nil, function()
            local name = d.edit.editBox:GetText()
            local done, res = P:CopyProfileForCharacter(d.key, name)
            if not done then return GUI:Print("|cffff5555Copy failed:|r", res) end
            d:Hide()
            GUI:Printf("Created %s%s|r and assigned it to %s%s.", ACCENT, res, P:CharLabel(d.key, false),
                d.key == GUI.charKey and "" or " (applies at its next login)")
        end, "primary")
        ok:SetPoint("BOTTOMLEFT", 20, 18)
        local cancel = W:Button(d, CANCEL or "Cancel", 120, nil, function() d:Hide() end)
        cancel:SetPoint("LEFT", ok, "RIGHT", 10, 0)
        copyDlg = d
    end
    local d = copyDlg
    local src = (key == GUI.charKey) and GUI:GetProfileName() or GUI.sv.profileKeys[key]
    d.key = key
    d.name = P:UniqueName((src or "Profile") .. " " .. CharName(key))
    d.info.text:SetText(("Creates a copy of %s%s|r and assigns it to %s. The copy is independent - change it freely.")
        :format(ACCENT, src or "?", P:CharLabel(key, false)))
    d.edit:Refresh()
    d:Show()
    d.edit.editBox:SetFocus()
    d.edit.editBox:HighlightText()
end

local function SectionTitle(parent, text, width)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 30)
    local head = W:AccentText(f, 11)
    head:SetPoint("TOPLEFT", 2, -10)
    head:SetText(GUI:Upper(GUI:Tr(text)))
    local line = W:Tex(f, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("LEFT", head, "RIGHT", 10, 0)
    line:SetPoint("RIGHT", f, "RIGHT")
    T:Bind(f, function(_, th)
        local r, g, b = th:Accent()
        line:SetVertexColor(r, g, b, 0.22)
    end, "style")
    return f
end

local function Tip(frame, title, text)
    frame:HookScript("OnEnter", function(self)
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(GUI:Tr(title), 1, 1, 1)
        GameTooltip:AddLine(GUI:Tr(type(text) == "function" and text() or text), 0.75, 0.77, 0.8, true)
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", GameTooltip_Hide)
end

local function CharRow(parent, width, e, relayout)
    local key, isSelf = e.key, e.isSelf
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, ROW_H)
    GUI:CreateBackdrop(row)
    local stripe = W:Tex(row, "ARTWORK")
    stripe:SetPoint("TOPLEFT", 1, -1)
    stripe:SetPoint("BOTTOMLEFT", 1, 1)
    stripe:SetWidth(3)
    local cr, cg, cb = U.ClassColor(e.class)
    stripe:SetVertexColor(cr or 0.5, cg or 0.5, cb or 0.5, 1)
    T:Bind(row, function(_, th)
        local pr, pg, pb = th:Color("panel")
        GUI:SetBackdropColor(row, pr, pg, pb, 0.75)
        if isSelf then
            local r, g, b = th:Accent()
            GUI:SetBorderColor(row, r, g, b, 0.7)
        else
            GUI:SetBorderColor(row, th:Color("border"))
        end
    end, "style")

    -- line 1: name, realm, main star, tags
    local name = W:Text(row, 14)
    name:SetPoint("TOPLEFT", 16, -12)
    name:SetText(P:CharLabel(key, false))
    local realm = W:Text(row, 11, "textDim")
    realm:SetPoint("LEFT", name, "RIGHT", 6, -1)
    realm:SetText((key:match(" %- (.+)$")) or "")
    local star = CreateFrame("Button", nil, row)
    star:SetSize(16, 16)
    star:SetPoint("LEFT", realm, "RIGHT", 8, 1)
    local st = star:CreateTexture(nil, "ARTWORK")
    st:SetAllPoints()
    st:SetTexture(GUI.Media.tex.star)
    local function StarColor(hover)
        if e.isMain then st:SetVertexColor(1, 0.82, 0.2, 1)
        elseif hover then st:SetVertexColor(1, 0.82, 0.2, 0.6)
        else st:SetVertexColor(0.45, 0.47, 0.5, 0.5) end
    end
    StarColor(false)
    star:SetScript("OnEnter", function() StarColor(true) end)
    star:SetScript("OnLeave", function() StarColor(false) end)
    Tip(star, "Main character", function()
        return e.isMain and "Main character - click to unmark."
            or "Click to mark as main character: its profile is suggested on the first login of a new character."
    end)
    star:SetScript("OnClick", function()
        P:SetMain(not e.isMain and key or nil)
        GUI:Fire("PROFILE_LIST_CHANGED")
    end)
    local anchor = star
    if e.isMain then
        local m = W:AccentText(row, 10)
        m:SetPoint("LEFT", star, "RIGHT", 4, 0)
        m:SetText("MAIN")
        anchor = m
    end
    if isSelf then
        local me = W:AccentText(row, 10)
        me:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
        me:SetText("THIS CHARACTER")
    end

    -- line 2: per specialization switch + hint
    local specs, known = P:GetCharSpecs(key)
    local toggle = W:Toggle(row, TXT.charToggle,
        function() return P:IsCharSpecEnabled(key) end,
        function(v)
            P:SetCharSpecEnabled(key, v)
            relayout()
            GUI:NotifySettingsChanged()
        end,
        TXT.charTip)
    toggle:SetPoint("TOPLEFT", 14, -32)
    local hint = W:Text(row, 10, "textDim")
    hint:SetPoint("LEFT", toggle, "RIGHT", 14, 0)
    if isSelf then
        hint:SetText("Changes apply right away.")
    else
        local last = P:LastPlayedText(key)
        hint:SetText((last and ("Last played " .. last) or "Last played: unknown")
            .. "  ·  changes apply at its next login.")
    end
    hint:SetAlpha(0.8)

    -- right: profile dropdown, Copy…, forget
    local rightX = -10
    if not isSelf then
        local x = W:CloseButton(row, function()
            W:Confirm(("Remove %s from this list?\nIts profile is kept. The character shows up again after its next login.")
                :format(P:CharLabel(key, true)), function() P:ForgetCharacter(key) end)
        end)
        x:SetSize(22, 22)
        x:SetPoint("TOPRIGHT", -4, -4)
        Tip(x, "Forget character", "For deleted or transferred characters. Its profile is kept.")
        rightX = -34
    end
    local copy = W:Button(row, "Copy...", 72, nil, function() ShowCopyDialog(key) end)
    copy:SetPoint("TOPRIGHT", rightX, -18)
    Tip(copy, "Copy as new profile", "Copies the profile of this character under a new name and assigns the copy to it.")
    local dd = W:Dropdown(row, nil, DD_W, function() return ProfileItems() end,
        function() return isSelf and GUI:GetProfileName() or GUI.sv.profileKeys[key] end,
        function(v)
            P:SetCharacterProfile(key, v)
            if not isSelf then
                GUI:Printf("Profile of %s: %s%s|r (applies at its next login).", P:CharLabel(key, false), ACCENT, v)
            end
            GUI:NotifySettingsChanged()
        end)
    dd:SetPoint("RIGHT", copy, "LEFT", -8, 0)
    Tip(dd, "Profile", function()
        if not isSelf and P:IsCharSpecEnabled(key) then
            return TXT.charDDTip
        end
        return "Characters with the same profile share it: changes apply to all of them."
    end)
    local label = W:Text(row, 10, "textDim")
    label:SetPoint("BOTTOMLEFT", dd, "TOPLEFT", 2, 3)
    label:SetText("PROFILE")

    -- per-spec dropdowns (shown while "Per specialization" is on)
    local box = CreateFrame("Frame", nil, row)
    box:SetPoint("TOPLEFT", 0, -ROW_H + 4)
    box:SetPoint("TOPRIGHT", 0, -ROW_H + 4)
    local specWidgets = {}
    local active = isSelf and P:GetActiveSpecID() or nil
    if known then
        for i, s in ipairs(specs) do
            local y = -(i - 1) * SPEC_H
            local sl = W:Text(box, 12)
            sl:SetPoint("TOPLEFT", 40, y - 8)
            sl:SetText(SpecLabel(s, s.id == active))
            local sdd = W:Dropdown(box, nil, DD_W, function() return ProfileItems() end,
                function() return P:GetCharSpecProfile(key, s.id) or "" end,
                function(v) P:SetCharSpecProfile(key, s.id, v) GUI:NotifySettingsChanged() end)
            sdd:SetPoint("TOPRIGHT", box, "TOPRIGHT", rightX - 80, y - 2)
            specWidgets[#specWidgets + 1] = sdd
        end
        box:SetHeight(#specs * SPEC_H + 6)
    else
        local u = W:Text(box, 11, "textDim")
        u:SetPoint("TOPLEFT", 40, -6)
        u:SetText(TXT.charUnknown)
        u:SetAlpha(0.7)
        box:SetHeight(26)
    end

    function row:Update()
        local expanded = P:IsCharSpecEnabled(key)
        box:SetShown(expanded)
        local h = ROW_H + (expanded and box:GetHeight() or 0)
        local changed = math.abs(self:GetHeight() - h) > 0.5
        self:SetHeight(h)
        W:SetEnabled(dd, isSelf or not expanded)
        W:SetEnabled(toggle, known or P:IsCharSpecEnabled(key))
        return changed
    end
    function row:Refresh()
        toggle:Refresh()
        dd:Refresh()
        for _, w in ipairs(specWidgets) do w:Refresh() end
        return self:Update()
    end
    row:Update()
    return row
end

local function CharacterList(content, width)
    local list = CreateFrame("Frame", nil, content)
    list:SetWidth(width)
    local title = SectionTitle(list, "Characters", width)
    title:SetPoint("TOPLEFT")
    local entries = P:GetCharacters(true)
    table.sort(entries, function(a, b)
        if a.isSelf ~= b.isSelf then return a.isSelf end
        if a.isMain ~= b.isMain then return a.isMain end
        if a.lastSeen ~= b.lastSeen then return a.lastSeen > b.lastSeen end
        return a.key < b.key
    end)
    local rows = {}
    local none
    function list:Relayout()
        local y = -30
        for _, r in ipairs(rows) do
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, y)
            y = y - r:GetHeight() - 8
        end
        if none then
            none:ClearAllPoints()
            none:SetPoint("TOPLEFT", 2, y - 4)
            y = y - none:GetHeight() - 8
        end
        self:SetHeight(-y)
        self.layoutHeight = -y
        if self.after then self.after(-y) end
    end
    local function relayout() list:Relayout() end
    for _, e in ipairs(entries) do rows[#rows + 1] = CharRow(list, width, e, relayout) end
    if #entries <= 1 then
        none = W:Label(list, "No other characters known yet. Log in once with GravityUI on another character - "
            .. "it then shows up here.", 12, "textDim", width)
    end
    function list:Refresh()
        local changed = false
        for _, r in ipairs(rows) do
            if r:Refresh() then changed = true end
        end
        if changed then self:Relayout() end
    end
    list:Relayout()
    return list
end

local function MainItems()
    local out = { { value = "", text = "Automatic (the character you played last)" } }
    for _, e in ipairs(P:GetCharacters(true)) do
        out[#out + 1] = { value = e.key, text = e.label .. (e.isSelf and "  |cff808080(this character)|r" or "") }
    end
    return out
end

local function BuildCharacters(content, width)
    local L = W:Layout(content, width)
    L:Text("Pick a profile for each of your characters. Characters with the same profile share it - a change "
        .. "applies to all of them. For an own variant use Copy... (or create a copy on the Profiles tab and assign it here).")
    local list = CharacterList(content, L.width)
    L:Add(list)
    local _, _, _, _, listY = list:GetPoint(1)

    local S = L:Section("New Characters & Cleanup")
    S:Dropdown("Main character", MainItems,
        function() return P:GetMain() or "" end,
        function(v) P:SetMain(v) GUI:Fire("PROFILE_LIST_CHANGED") end,
        "Its profile is suggested on the first login of a new character. You can also click the star of a character.")
    S:Toggle("Suggest the main's profile on new characters",
        function() return GUI.db.global.profilesys.suggest ~= false end,
        function(v) GUI.db.global.profilesys.suggest = v and true or false end,
        "First login of a new character: a small window offers the main character's profile "
            .. "(use it, copy it as own profile, or keep the default).")
    -- cleanup: this character and the main always stay; profiles are kept
    local function Cleanup(keys, what)
        if #keys == 0 then
            GUI:Print("No characters to remove (" .. what .. ").")
            return
        end
        local names = {}
        for i = 1, math.min(#keys, 8) do names[i] = P:CharLabel(keys[i], true) end
        if #keys > 8 then names[#names + 1] = ("... and %d more"):format(#keys - 8) end
        W:Confirm(("Remove %d characters from this list?\n\n%s\n\nTheir profiles are kept. A character shows up "
            .. "again after its next login."):format(#keys, table.concat(names, "\n")), function()
            local n = P:ForgetCharacters(keys)
            GUI:Printf("Removed %d characters from the list.", n)
        end)
    end
    S:Button("Not played for 3 months", "Remove", function()
        Cleanup(P:CleanupCandidates("old", 90), "not played for 3 months")
    end, nil, "Removes characters you haven't played for 3 months (also those without a recorded login). "
        .. "This character and the main stay. Profiles are kept.")
    S:Button("All except this character and the main", "Remove", function()
        Cleanup(P:CleanupCandidates("others"), "no other characters")
    end, nil, "Keeps only this character and the main character in the list. Profiles are kept; the others "
        .. "show up again at their next login.")
    L:CloseSection()
    -- the section follows the list, which grows when specs are expanded
    S:ClearAllPoints()
    S:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 0, -16)
    list.after = function(h)
        content:SetHeight(-(listY or 0) + h + 16 + S.layoutHeight + W.PADDING)
    end
    list.after(list:GetHeight())
    return L
end

local function BackupItems()
    local out = {}
    for _, b in ipairs(P:GetBackups() or {}) do
        out[#out + 1] = { value = b, text = ("%s  |cff808080%s · %s|r"):format(b.name, date("%d.%m. %H:%M", b.time or 0), b.reason or "") }
    end
    return out
end

local function BuildManage(L)
    local S = L:Section("Copy / Delete / Reset")
    S:Dropdown("Copy settings from", function() return ProfileItems(true) end,
        function() return state.copyFrom end, function(v) state.copyFrom = v end)
    S:DependsOn(S:Button(nil, "Copy into current", function()
        if not state.copyFrom then return end
        W:Confirm(("Overwrite the current profile with |cff30d1ff%s|r?"):format(state.copyFrom), function()
            P:Backup(GUI:GetProfileName(), "copy")
            GUI:CopyProfile(state.copyFrom)
        end)
    end), function() return state.copyFrom ~= nil end)
    S:Dropdown("Delete profile", function() return ProfileItems(true) end,
        function() return state.delete end, function(v) state.delete = v end,
        "Characters and specializations that use it switch to Default.")
    S:DependsOn(S:Button(nil, "Delete", function()
        if not state.delete then return end
        W:Confirm(("Delete profile |cffff5555%s|r?"):format(state.delete), function()
            P:Backup(state.delete, "delete")
            GUI:DeleteProfile(state.delete)
            state.delete = nil
            L:Refresh()
        end)
    end, "danger"), function() return state.delete ~= nil end)
    S:Dropdown("Restore backup", BackupItems,
        function()
            for _, e in ipairs(P:GetBackups() or {}) do
                if e == state.backup then return e end
            end
            return nil
        end, function(v) state.backup = v end,
        "Profiles are backed up automatically before they are overwritten, imported into, deleted or reset (last " .. (P.MAX_BACKUPS or 5) .. ").")
    S:Button(nil, "Restore", function()
        local b, index = state.backup, nil
        for i, entry in ipairs(P:GetBackups() or {}) do
            if entry == b then index = i end
        end
        if not index then return end
        W:Confirm(("Restore the backup of |cff30d1ff%s|r?%s"):format(b.name,
            GUI:ProfileExists(b.name) and "\nThe current version is backed up first." or ""), function()
            local ok, res = P:RestoreBackup(index)
            state.backup = nil
            if ok then GUI:Print("Backup restored:", res) else GUI:Print("|cffff5555Restore failed:|r", res) end
        end)
    end)
    S:DangerButton("Current profile", "Reset to defaults", function()
        P:Backup(GUI:GetProfileName(), "reset")
        GUI:ResetProfile()
    end, "Reset the current profile to defaults?", "Every module of the current profile goes back to the defaults (a backup is made first).")
    if P.HasStandard and P:HasStandard() then
        S:DangerButton(nil, "Reset to GravityUI Standard", function()
            local ok, err = P:ApplyStandard()
            if ok then GUI:Print("Profile is back to GravityUI Standard.") else GUI:Print("|cffff5555Failed:|r", err) end
        end, "Replace the current profile with GravityUI Standard?",
            "The shipped GravityUI setup (settings, modules on / off and positions). A backup is made first.")
    end
end

-- Starting point: a saved copy of this profile to go back to later (whole
-- profile here, single modules with "Reset module" on their page)
local function BuildBaseline(L)
    local S = L:Section("Starting Point")
    InfoRow(S, 1, function()
        local b = P:GetBaseline()
        if not b then
            return "|cff808080No starting point saved for this profile yet.|r"
        end
        return ("Saved %s"):format(date("%d.%m.%Y %H:%M", b.time or 0))
    end)
    S:Button(nil, "Save as starting point", function()
        local function Save()
            P:SaveBaseline()
            GUI:Print("Starting point saved for", GUI:GetProfileName())
            L:Refresh()
        end
        if P:GetBaseline() then
            W:Confirm("Replace the saved starting point with the profile as it is now?", Save)
        else
            Save()
        end
    end, nil, "Saves the profile as it is now. Later the whole profile (below) or single modules (\"Reset module\" on their page) can go back to it.")
    S:DependsOn(S:DangerButton(nil, "Back to starting point", function()
        local ok, err = P:RestoreBaseline()
        if ok then GUI:Print("Profile is back to its starting point.") else GUI:Print("|cffff5555Failed:|r", err) end
    end, "Replace the current profile with its saved starting point?", "A backup of the current state is made first."),
        function() return P:GetBaseline() ~= nil end)
end

local function BuildProfiles(content, width)
    local L = W:Layout(content, width)
    BuildActive(L)
    BuildSpecs(L)
    BuildManage(L)
    BuildBaseline(L)
    return L
end

-------------------------------------------------------------------------------
-- Import dialog (every import: Import / Export tab and community profiles)
--   P:ShowImportPicker(payload, opts)
--     payload        decoded string: a complete profile or a single module
--     opts.title     window title      opts.what   "the string" / profile name (info text)
--     opts.onImport  function(keys, target, name, isFull) -> ok, result|err
--                    (default: the string import below)
-- Complete profiles: every part is selected at first; all selected = the
-- complete profile, fewer = only those modules. Target: the current profile
-- (backed up first) or a new profile with a name.
-------------------------------------------------------------------------------
local PICK_W, PICK_H, PICK_ROW = 560, 640, 28
local picker

local function UndoHint()
    return "Undo: Profiles & Sharing > Import / Export > Undo last import."
end

-- default import of a decoded string
local function ImportDecoded(payload, keys, target, name, isFull)
    if payload.kind == "module" then
        return P:ImportSection(payload, { target = target, name = name })
    end
    if isFull then
        if target == "new" then
            return P:ImportProfileString(name, payload, { overwrite = false })
        end
        return P:ImportProfileString(GUI:GetProfileName(), payload, { overwrite = true })
    end
    return P:ImportPartial(payload, keys, { target = target, name = name })
end

local function Picker()
    if picker then return picker end
    local d = W:Window("GravityUIImportPicker", PICK_W, PICK_H, "Import")
    d:SetFrameStrata("FULLSCREEN_DIALOG")   -- above the options window (Edit Mode: FULLSCREEN)
    d:SetFrameLevel(200)
    d.sel, d.rows, d.target = {}, {}, "current"

    d.info = W:Label(d, "", 12, "text", PICK_W - 40)
    d.info:SetPoint("TOPLEFT", 20, -56)
    d.all = W:Button(d, "Select all", 110, nil, function() d:SetAll(true) end)
    d.all:SetPoint("TOPLEFT", d.info, "BOTTOMLEFT", 0, -10)
    d.none = W:Button(d, "Select none", 110, nil, function() d:SetAll(false) end)
    d.none:SetPoint("LEFT", d.all, "RIGHT", 8, 0)
    d.count = W:Text(d, 11, "textDim")
    d.count:SetPoint("LEFT", d.none, "RIGHT", 12, 0)

    local sa = W:ScrollArea(d)
    sa:SetPoint("TOPLEFT", d.all, "BOTTOMLEFT", 0, -10)
    sa:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -20, 150)
    d.scroll = sa

    d.targetDD = W:Dropdown(d, "Import into", 250, function()
        return { { value = "current", text = "The current profile" },
                 { value = "new", text = "A new profile" } }
    end, function() return d.target end, function(v) d.target = v d:Update() end)
    d.targetDD:SetPoint("BOTTOMLEFT", 20, 92)
    d.nameEdit = W:EditBox(d, "Name of the new profile", 250, function() return d.autoName or "" end, function() end)
    d.nameEdit:SetPoint("LEFT", d.targetDD, "RIGHT", 16, 0)
    d.hint = W:Label(d, "", 11, "textDim", PICK_W - 40)
    d.hint:SetPoint("BOTTOMLEFT", 20, 54)

    function d:Selected()
        local keys = {}
        for _, part in ipairs(self.parts or {}) do
            if self.sel[part.key] then keys[#keys + 1] = part.key end
        end
        return keys, #keys == #(self.parts or {})
    end

    -- name proposal for the new profile (replaced while the user has not typed one)
    function d:AutoName()
        local cur = GUI:GetProfileName()
        local _, all = self:Selected()
        local n
        if self.payload.kind == "module" then
            n = cur .. " + " .. (self.parts[1] and self.parts[1].label or "module")
        elseif all then
            n = self.srcName ~= "" and self.srcName or "Imported"
        else
            n = cur .. " + " .. (self.srcName ~= "" and self.srcName or "import")
        end
        return P:UniqueName(n)
    end

    function d:CurrentName()
        local eb = self.nameEdit.editBox
        local t = eb and U.Trim(eb:GetText() or "") or ""
        return t ~= "" and t or self:AutoName()
    end

    d.ok = W:Button(d, "Import", 150, nil, function()
        local keys, all = d:Selected()
        if #keys == 0 then return GUI:Print("Select at least one part.") end
        local isFull = d.payload.kind == "profile" and all
        local target = d.target
        local name = target == "new" and d:CurrentName() or nil
        local cur = GUI:GetProfileName()
        local what = isFull and "the complete profile"
            or (d.payload.kind == "module" and ("the module " .. ACCENT .. (d.parts[1] and d.parts[1].label or "?") .. "|r"))
            or (("%d part(s)"):format(#keys))
        local into = target == "new" and ("the new profile " .. ACCENT .. name .. "|r")
            or ("your current profile " .. ACCENT .. cur .. "|r" .. (isFull and " (|cffff5555replaced completely|r)" or ""))
        W:Confirm(("Import %s into %s?\n\n%s"):format(what, into,
            target == "new" and "Your current profile stays as it is." or ("A backup is made first - " .. UndoHint())), function()
            local ok, res = d.onImport(keys, target, name, isFull)
            if ok then
                d:Hide()
                GUI:Printf("Imported into %s%s|r. %s", ACCENT, tostring(res), UndoHint())
            else
                GUI:Print("|cffff5555Import failed:|r", res)
            end
        end)
    end, "primary")
    d.ok:SetPoint("BOTTOMLEFT", 20, 18)
    local cancel = W:Button(d, CANCEL or "Cancel", 110, nil, function() d:Hide() end)
    cancel:SetPoint("LEFT", d.ok, "RIGHT", 10, 0)

    function d:SetAll(on)
        for _, part in ipairs(self.parts or {}) do self.sel[part.key] = on and true or nil end
        self:Update()
    end

    function d:Update()
        local keys, all = self:Selected()
        local n, isModule = #keys, self.payload.kind == "module"
        local isFull = not isModule and all
        self.count:SetText(isModule and "" or (("%d of %d selected%s"):format(n, #self.parts,
            isFull and "  -  |cff30d1ffcomplete profile|r" or "")))
        for _, r in ipairs(self.rows) do if r:IsShown() then r:Refresh() end end
        self.targetDD:Refresh()
        -- the name proposal follows the choice until the user typed an own one
        local eb = self.nameEdit.editBox
        local auto = self:AutoName()
        if eb and (U.Trim(eb:GetText() or "") == "" or eb:GetText() == self.autoName) then eb:SetText(auto) end
        self.autoName = auto
        self.nameEdit:SetShown(self.target == "new")
        local hint
        if self.target == "new" then
            hint = isFull and "A new profile with everything from the string; it becomes active. Your current profile stays as it is."
                or "A new profile: a copy of your current one plus the chosen modules; it becomes active. Your current profile stays as it is."
        else
            hint = isFull and "Your current profile is replaced completely by the string (a backup is made first)."
                or "Only the chosen modules (settings, on / off and frame positions) are replaced - everything else stays (a backup is made first)."
        end
        self.hint.text:SetText(hint)
        W:SetEnabled(self.ok, n > 0)
    end

    function d:Build()
        local child = self.scroll.child
        local colW = math.floor((PICK_W - 40 - 16) / 2)
        child:SetWidth(colW * 2 + 4)
        for _, r in ipairs(self.rows) do r:Hide() end
        for i, part in ipairs(self.parts) do
            local r = self.rows[i]
            if not r then
                r = W:Toggle(child, "", function() return r ~= nil and d.sel[r.key] or false end,
                    function(v) d.sel[r.key] = v and true or nil d:Update() end)
                self.rows[i] = r
            end
            r.key = part.key
            r.label:SetText(part.label .. (part.present and "" or "  |cff808080(defaults)|r"))
            r:SetWidth(colW - 8)
            r:ClearAllPoints()
            local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
            r:SetPoint("TOPLEFT", col * colW, -line * PICK_ROW)
            r:Show()
            W:SetEnabled(r, self.payload.kind ~= "module")
        end
        child:SetHeight(math.ceil(#self.parts / 2) * PICK_ROW + 4)
        self.all:SetShown(self.payload.kind ~= "module")
        self.none:SetShown(self.payload.kind ~= "module")
    end
    picker = d
    return d
end

function P:ShowImportPicker(payload, opts)
    opts = opts or {}
    local d = Picker()
    d.payload = payload
    d.srcName = type(payload.name) == "string" and U.Trim(payload.name) or ""
    if payload.kind == "module" then
        local mod = GUI:GetModuleByKey(payload.key)
        local label = mod and mod.info.label or (payload.key == "theme" and "Theme") or tostring(payload.key)
        d.parts = { { key = payload.key, label = label, present = true } }
    else
        d.parts = self:ImportParts(payload)
    end
    d.onImport = opts.onImport or function(keys, target, name, isFull)
        return ImportDecoded(payload, keys, target, name, isFull)
    end
    wipe(d.sel)
    for _, part in ipairs(d.parts) do d.sel[part.key] = true end
    d.target, d.autoName = "current", nil
    if d.nameEdit.editBox then d.nameEdit.editBox:SetText("") end
    if d.title then d.title:SetText(opts.title or "Import") end
    local what = opts.what or (d.srcName ~= "" and (ACCENT .. d.srcName .. "|r")) or "the string"
    if payload.kind == "module" then
        d.info.text:SetText(("Module settings from %s - with frame positions and on / off state "
            .. "(strings made before 5.11: settings only)."):format(what))
    else
        d.info.text:SetText(("Choose what to take over from %s. Everything selected = the complete profile. "
            .. "Modules marked |cff808080(defaults)|r use the default settings in it."):format(what))
    end
    d:Build()
    d:Update()
    d:Show()
end

-------------------------------------------------------------------------------
-- Import / Export tab
-------------------------------------------------------------------------------
local function BuildSharing(content, width)
    local L = W:Layout(content, width)

    local S = L:Section("Export")
    S:Dropdown("What to export", ScopeItems,
        function() return state.scope end, function(v) state.scope = v end,
        "Export the whole profile or only one module - e.g. just your unit frames (with its frame positions).")
    local exportBox = W:MultiLineBox(content, width - 28, 90)
    S:Button(nil, "Generate export string", function()
        local str, err
        if state.scope == FULL then str, err = GUI:ExportProfile() else str, err = GUI:ExportSection(state.scope) end
        if not str then return GUI:Print("|cffff5555Export failed:|r", err) end
        exportBox:SetText(str)
        exportBox:HighlightAll()
    end, "primary")
    L:Add(exportBox)

    S = L:Section("Import")
    local importBox = W:MultiLineBox(content, width - 28, 90)
    S:Button(nil, "Import...", function()
        local payload, err = GUI:DecodeString(importBox:GetText())
        if not payload then return GUI:Print("|cffff5555Import failed:|r", err) end
        P:ShowImportPicker(payload)
    end, "primary", "Opens the import window: everything or only some modules, into your current profile "
        .. "or a new profile with its own name.")
    S:DependsOn(S:Button(nil, "Undo last import", function()
        local li = P:GetLastImport()
        if not li then return end
        local parts = {}
        if li.replaced then parts[#parts + 1] = ("|cff30d1ff%s|r goes back to its state before the import"):format(li.replaced) end
        if li.created then parts[#parts + 1] = ("the imported profile |cffff5555%s|r is removed (a backup is kept)"):format(li.created) end
        if li.prev ~= GUI:GetProfileName() then parts[#parts + 1] = ("|cff30d1ff%s|r becomes active again"):format(li.prev) end
        W:Confirm(("Undo the last import (%s)?\n\n%s."):format(date("%d.%m. %H:%M", li.time or 0), table.concat(parts, ",\n")), function()
            local ok, res = P:UndoLastImport()
            if ok then GUI:Print("Import undone.") else GUI:Print("|cffff5555Undo failed:|r", res) end
        end)
    end, nil, "Reverts the last import of any kind: the overwritten profile comes back from its backup, a profile "
        .. "the import created is removed and your previous profile is active again. Older states: Profiles tab > Restore backup."),
        function() return P:GetLastImport() ~= nil end)
    L:Text("Paste a GravityUI string below (a complete profile or a single module), then click Import...")
    L:Add(importBox)
    return L
end

GUI.Options:RegisterPage({
    key = "profiles", label = "Profiles & Sharing", order = 2, quick = true,
    desc = "Switch, copy and share profiles - per specialization, between characters, complete or per module.",
    keywords = "profile import export share string copy delete reset rename specialization spec character alt main sync backup community gallery",
    tabs = (function()
        local tabs = {
            { key = "profiles", label = "Profiles", build = BuildProfiles },
            { key = "characters", label = "Characters", build = BuildCharacters },
        }
        local CU = GUI.ProfilesCommunityUI
        if CU and P:HasCommunityProfiles() then
            tabs[#tabs + 1] = { key = "community", label = "Community Profiles", build = CU.Build }
        end
        tabs[#tabs + 1] = { key = "sharing", label = "Import / Export", build = BuildSharing }
        return tabs
    end)(),
})
