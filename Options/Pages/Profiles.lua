-------------------------------------------------------------------------------
-- GravityUI v2 - Options: Profiles, Import / Export
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local U = GUI.Utils

local FULL = "__profile"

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

local state = { newName = "", copyFrom = nil, delete = nil, scope = FULL, importName = "" }

-------------------------------------------------------------------------------
local function BuildProfiles(content, width)
    local L = W:Layout(content, width)

    local S = L:Section("Active Profile")
    S:Dropdown("Profile for this character", function() return ProfileItems() end,
        function() return GUI:GetProfileName() end,
        function(v) GUI:SetProfile(v) end)
    S:Skip()
    S:Edit("New profile name", function() return state.newName end, function(v) state.newName = v end)
    local function Create(copy)
        local n = U.Trim(state.newName or "")
        if n == "" then return GUI:Print("Enter a profile name first.") end
        if not GUI:NewProfile(n, copy and GUI:GetProfileName() or nil) then
            return GUI:Print("A profile with that name already exists.")
        end
        GUI:Print("Created and activated profile:", n)
    end
    S:Button(nil, "Create empty", function() Create(false) end)
    S:Skip()
    S:Button(nil, "Create as copy of current", function() Create(true) end, "primary")

    S = L:Section("Copy / Delete / Reset")
    S:Dropdown("Copy settings from", function() return ProfileItems(true) end,
        function() return state.copyFrom end, function(v) state.copyFrom = v end)
    S:Button(nil, "Copy into current", function()
        if not state.copyFrom then return end
        Confirm(("Overwrite the current profile with |cff30d1ff%s|r?"):format(state.copyFrom), function()
            GUI:CopyProfile(state.copyFrom)
        end)
    end)
    S:Dropdown("Delete profile", function() return ProfileItems(true) end,
        function() return state.delete end, function(v) state.delete = v end)
    S:Button(nil, "Delete", function()
        if not state.delete then return end
        Confirm(("Delete profile |cffff5555%s|r?"):format(state.delete), function()
            GUI:DeleteProfile(state.delete)
            state.delete = nil
            L:Refresh()
        end)
    end, "danger")
    S:Button("Current profile", "Reset to defaults", function()
        Confirm("Reset the current profile to defaults?", function() GUI:ResetProfile() end)
    end, "danger")
    return L
end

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
        "Empty = use the name stored in the string. An existing profile with that name is overwritten.")
    local importBox = W:MultiLineBox(content, width - 28, 90)
    S:Button(nil, "Import", function()
        local payload, err = GUI:DecodeString(importBox:GetText())
        if not payload then return GUI:Print("|cffff5555Import failed:|r", err) end
        if payload.kind == "profile" then
            local n = U.Trim(state.importName or "")
            if n == "" then n = payload.name or "Imported" end
            local what = ("the profile |cff30d1ff%s|r%s"):format(n,
                GUI:ProfileExists(n) and " (|cffff5555overwrites existing|r)" or "")
            Confirm("Import " .. what .. "?", function()
                local ok, e = GUI:ImportPayload(payload, n)
                if ok then GUI:Print("Imported profile:", n) else GUI:Print("|cffff5555Import failed:|r", e) end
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
    desc = "Switch, copy and share profiles - complete or per module.",
    keywords = "profile import export share string copy delete reset",
    tabs = {
        { key = "profiles", label = "Profiles", build = BuildProfiles },
        { key = "sharing", label = "Import / Export", build = BuildSharing },
    },
})
