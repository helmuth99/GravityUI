-------------------------------------------------------------------------------
-- GravityUI v2 - Options: Profiles, Import / Export
--   Profiles tab : Active profile | Specializations | Other characters |
--                  Copy / Delete / Reset
--   Import / Export tab
-- The logic lives in Core/DB.lua and Core/Profiles.lua (GUI.Profiles).
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local U = GUI.Utils
local P = GUI.Profiles

local FULL = "__profile"
local ACCENT = "|cff30d1ff"

StaticPopupDialogs["GRAVITYUIV2_CONFIRM"] = {
    text = "%s",
    button1 = YES,
    button2 = NO,
    OnAccept = function(self, data) if data and data.fn then data.fn() end end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function Confirm(text, fn)
    StaticPopup_Show("GRAVITYUIV2_CONFIRM", text, nil, { fn = fn })
end

local function ProfileItems(exceptCurrent)
    local out = {}
    for _, name in ipairs(GUI:GetProfiles()) do
        if not (exceptCurrent and name == GUI:GetProfileName()) then
            out[#out + 1] = { value = name, text = name }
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
    newName = "", renameTo = "", copyFrom = nil, delete = nil, scope = FULL, importName = "",
    char = nil, syncSpecs = true, syncChar = false, backup = nil,
}

-- structural changes (character list, renamed profiles): rebuild the pages
local function Invalidate()
    C_Timer.After(0, function()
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

local function EnabledWhen(widget, cond)
    local base = widget.Refresh
    function widget:Refresh()
        if base then base(self) end
        W:SetEnabled(self, cond() and true or false)
    end
    widget:Refresh()
    return widget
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
    local S = L:Section("Specializations")
    S:Toggle("Use a different profile per specialization",
        function() return P:IsSpecEnabled() end,
        function(v) P:SetSpecEnabled(v) end,
        "Per character. Switching your specialization switches the profile automatically and live. "
            .. "In combat the switch happens right after combat.")
    S:Toggle("Chat notice on automatic switch",
        function() return GUI.db.global.profilesys.notify ~= false end,
        function(v) GUI.db.global.profilesys.notify = v and true or false end,
        "Account-wide.")
    local specs = P:GetClassSpecs()
    if #specs == 0 then
        InfoRow(S, 1, function() return "Specialization data is not available yet." end)
        return
    end
    local active = P:GetActiveSpecID()
    for _, s in ipairs(specs) do
        local specID = s.id
        local dd = S:Dropdown(SpecLabel(s, specID == active), function() return ProfileItems() end,
            function() return P:GetSpecProfile(specID) or "" end,
            function(v) P:SetSpecProfile(specID, v) end)
        EnabledWhen(dd, function() return P:IsSpecEnabled() end)
    end
end

local function CharItems()
    local out = {}
    for _, e in ipairs(P:GetCharacters(false)) do
        out[#out + 1] = { value = e.key, text = e.label .. "  |cff808080·|r  " .. e.profile .. (e.isMain and "  |cff808080(main)|r" or "") }
    end
    return out
end

local function MainItems()
    local out = { { value = "", text = "Automatic (last played)" } }
    for _, e in ipairs(P:GetCharacters(true)) do
        out[#out + 1] = { value = e.key, text = e.label .. (e.isSelf and "  |cff808080(this character)|r" or "") }
    end
    return out
end

local function SelectedChar()
    if state.char then
        local e = P:GetCharacter(state.char)
        if e and not e.isSelf then return e end
    end
    local first = P:GetCharacters(false)[1]
    state.char = first and first.key or nil
    return first
end

local function CharDetails()
    local e = SelectedChar()
    if not e then return "" end
    local lines = { ("Profile: %s%s|r"):format(ACCENT, e.profile) }
    local map = P:DescribeSpecMap(e)
    lines[#lines + 1] = map and ("Specializations: " .. map) or "Specializations: one profile for all specs"
    if e.specEnabled and not e.sameClass then
        lines[#lines + 1] = "|cff808080Other class - its spec assignments cannot be taken over.|r"
    elseif e.profile == GUI:GetProfileName() then
        lines[#lines + 1] = "|cff808080This character already uses the same profile.|r"
    end
    return table.concat(lines, "\n")
end

local function BuildCharacters(L)
    local S = L:Section("Other Characters")
    if #P:GetCharacters(false) == 0 then
        InfoRow(S, 2, function()
            return "No other characters known yet. Log in once with GravityUI v2 on another character - "
                .. "then you can share or copy its profile here."
        end)
    else
        S:Dropdown("Use the profile of", CharItems,
            function() local e = SelectedChar() return e and e.key end,
            function(v) state.char = v end)
        S:Skip()
        InfoRow(S, 3, CharDetails)
        EnabledWhen(S:Toggle("Include specialization profiles",
            function() return state.syncSpecs end, function(v) state.syncSpecs = v end,
            "Same class only: take over its per-spec assignments as well (shared or copied)."),
            function() local e = SelectedChar() return e and e.sameClass and e.specEnabled end)
        local names = {}
        for _, cs in ipairs(P.CHAR_SETTINGS) do names[#names + 1] = cs.label end
        S:Toggle("Include character settings",
            function() return state.syncChar end, function(v) state.syncChar = v end,
            "Copies: " .. table.concat(names, ", ") .. ". Account-wide settings are shared anyway; "
                .. "character data like chat history or timers always stays with its character.")
        local function Run(mode)
            local e = SelectedChar()
            if not e then return end
            local text = mode == "share"
                and ("Share the profile %s%s|r of %s?\nChanges then apply to both characters."):format(ACCENT, e.profile, e.label)
                or ("Copy the profile %s%s|r of %s as an own profile for this character?"):format(ACCENT, e.profile, e.label)
            Confirm(text, function()
                local ok, res = P:UseCharacterProfile(e.key, mode, {
                    specs = state.syncSpecs and e.sameClass, charSettings = state.syncChar,
                })
                if ok then
                    GUI:Printf("%s profile %s%s|r.", mode == "share" and "Now sharing" or "Now using the copy", ACCENT, res)
                else
                    GUI:Print("|cffff5555Failed:|r", res)
                end
            end)
        end
        W:SetTooltip(S:Button(nil, "Share (same profile)", function() Run("share") end, "primary"),
            "Share", "Both characters use the same profile - changes apply to both.")
        W:SetTooltip(S:Button(nil, "Copy (own profile)", function() Run("copy") end),
            "Copy", "An independent copy - later changes stay on this character.")
    end
    S:Dropdown("Main character", MainItems,
        function() return P:GetMain() or "" end,
        function(v) P:SetMain(v) end,
        "Its profile is suggested on the first login of a new character. Automatic = the character you played last.")
    S:Toggle("Suggest on new characters",
        function() return GUI.db.global.profilesys.suggest ~= false end,
        function(v) GUI.db.global.profilesys.suggest = v and true or false end,
        "First login of a new character: ask whether to share or copy the main character's profile.")
    if #P:GetCharacters(false) > 0 then
        S:Button("Remove from this list", "Forget character", function()
            local e = SelectedChar()
            if not e then return end
            Confirm(("Remove %s from the character list?\nIts profile is kept."):format(e.label), function()
                P:ForgetCharacter(e.key)
                state.char = nil
            end)
        end, "danger", "For deleted or transferred characters. The character is listed again after its next login.")
    end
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
    S:Button(nil, "Copy into current", function()
        if not state.copyFrom then return end
        Confirm(("Overwrite the current profile with |cff30d1ff%s|r?"):format(state.copyFrom), function()
            P:Backup(GUI:GetProfileName(), "copy")
            GUI:CopyProfile(state.copyFrom)
        end)
    end)
    S:Dropdown("Delete profile", function() return ProfileItems(true) end,
        function() return state.delete end, function(v) state.delete = v end,
        "Characters and specializations that use it switch to Default.")
    S:Button(nil, "Delete", function()
        if not state.delete then return end
        Confirm(("Delete profile |cffff5555%s|r?"):format(state.delete), function()
            P:Backup(state.delete, "delete")
            GUI:DeleteProfile(state.delete)
            state.delete = nil
            L:Refresh()
        end)
    end, "danger")
    S:Dropdown("Restore backup", BackupItems,
        function()
            for _, e in ipairs(P:GetBackups() or {}) do
                if e == state.backup then return e end
            end
            return nil
        end, function(v) state.backup = v end,
        "Profiles are backed up automatically before they are overwritten, deleted or reset (last 10).")
    S:Button(nil, "Restore", function()
        local b, index = state.backup, nil
        for i, entry in ipairs(P:GetBackups() or {}) do
            if entry == b then index = i end
        end
        if not index then return end
        Confirm(("Restore the backup of |cff30d1ff%s|r?%s"):format(b.name,
            GUI:ProfileExists(b.name) and "\nThe current version is backed up first." or ""), function()
            local ok, res = P:RestoreBackup(index)
            state.backup = nil
            if ok then GUI:Print("Backup restored:", res) else GUI:Print("|cffff5555Restore failed:|r", res) end
        end)
    end)
    S:Button("Current profile", "Reset to defaults", function()
        Confirm("Reset the current profile to defaults?", function()
            P:Backup(GUI:GetProfileName(), "reset")
            GUI:ResetProfile()
        end)
    end, "danger")
end

local function BuildProfiles(content, width)
    local L = W:Layout(content, width)
    BuildActive(L)
    BuildSpecs(L)
    BuildCharacters(L)
    BuildManage(L)
    return L
end

-------------------------------------------------------------------------------
-- Import / Export tab
-------------------------------------------------------------------------------
local function BuildSharing(content, width)
    local L = W:Layout(content, width)

    local S = L:Section("Export")
    S:Dropdown("What to export", ScopeItems,
        function() return state.scope end, function(v) state.scope = v end,
        "Export the whole profile or only one module - e.g. just your unit frames.")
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
    S:Edit("Profile name (full profiles only)", function() return state.importName end,
        function(v) state.importName = v end, false,
        "Empty = use the name stored in the string. An existing profile with that name is overwritten (a backup is kept).")
    local importBox = W:MultiLineBox(content, width - 28, 90)
    S:Button(nil, "Import", function()
        local text = importBox:GetText()
        local payload, err = GUI:DecodeString(text)
        if not payload then return GUI:Print("|cffff5555Import failed:|r", err) end
        if payload.kind == "profile" then
            local n = U.Trim(state.importName or "")
            if n == "" then n = payload.name or "Imported" end
            local what = ("the profile |cff30d1ff%s|r%s"):format(n,
                GUI:ProfileExists(n) and " (|cffff5555overwrites existing|r, a backup is kept)" or "")
            Confirm("Import " .. what .. "?", function()
                local ok, e = P:ImportProfileString(n, text, { overwrite = true })
                if ok then GUI:Print("Imported profile:", e) else GUI:Print("|cffff5555Import failed:|r", e) end
            end)
        else
            local mod = GUI:GetModuleByKey(payload.key)
            local what = ("module settings |cff30d1ff%s|r into the current profile"):format(mod and mod.info.label or payload.key)
            Confirm("Import " .. what .. "?", function()
                local ok, e = GUI:ImportPayload(payload)
                if ok then GUI:Print("Imported", what) else GUI:Print("|cffff5555Import failed:|r", e) end
            end)
        end
    end, "primary")
    L:Text("Paste a GravityUI v2 string below, then click Import.")
    L:Add(importBox)
    return L
end

GUI.Options:RegisterPage({
    key = "profiles", label = "Profiles & Sharing", order = 2, quick = true,
    desc = "Switch, copy and share profiles - per specialization, between characters, complete or per module.",
    keywords = "profile import export share string copy delete reset rename specialization spec character alt main sync backup",
    tabs = {
        { key = "profiles", label = "Profiles", build = BuildProfiles },
        { key = "sharing", label = "Import / Export", build = BuildSharing },
    },
})
