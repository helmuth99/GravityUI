-------------------------------------------------------------------------------
-- GravityUI v2 - Options: Sound Alerts
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local T = GUI.Theme
local SA = GUI:GetModule("SoundAlerts")
local DB = SA.DB

local CHANNEL_ITEMS = {}
for _, c in ipairs(SA.CHANNELS) do CHANNEL_ITEMS[#CHANNEL_ITEMS + 1] = { value = c, text = c } end

local HOWTO = table.concat({
    "1.  Open Blizzard's Cooldown Manager settings (button above).",
    "2.  Right-click a spell or aura and choose \"Add alert\" - or the gear icon of an existing alert.",
    "3.  Type: Sound. In the sound list open the submenu \"GravityUI\" and pick a sound. "
        .. "The speaker icon next to each entry plays a sample.",
    "4.  Click the add / save button of the alert and close the Cooldown Manager settings.",
    "5.  GravityUI offers a UI reload: Blizzard loads the new sound after it. Until then the "
        .. "previously selected Blizzard sound plays.",
}, "\n")

local NOTES = "Blizzard plays nothing for a GravityUI sound by itself: with this module off such alerts stay silent "
    .. "(they keep their sound and play again once it is back on). The sounds are stored in Blizzard's layout "
    .. "(saved by the game) and in GravityUI's account-wide list of sound names. Alerts only fire while Blizzard's "
    .. "Cooldown Manager is on; GravityUI's Cooldown Manager keeps Blizzard's viewers running, so they fire with it "
    .. "too. Blizzard's own alert list (right-click on a spell) shows no name for GravityUI sounds."

local function Info(parent, width, fn)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 18)
    local fs = W:Text(f, 12)
    fs:SetPoint("LEFT")
    fs:SetWidth(width)
    function f:Refresh() fs:SetText(fn() or "") end
    f:Refresh()
    return f
end

local function YesNo(v, yes, no)
    if v then return T:AccentText(yes or "yes") end
    return no or "no"
end

local function OpenTip()
    local cmd = SA:SlashCommand()
    local tip = "Opens Blizzard's Cooldown Manager settings (not in combat)."
    if cmd then
        tip = tip .. " Typing " .. cmd .. " in chat opens them as well, without any addon involved."
    end
    return tip
end

local function Build(content, width)
    local L = W:Layout(content, width)

    local S = L:Section("General")
    S:Toggle("Enable", function() return SA:IsEnabledInProfile() end,
        function(v) GUI:SetModuleEnabled("SoundAlerts", v and true or false) end,
        "Adds the GravityUI submenu to the sound list of Blizzard's alerts and plays the chosen sounds. "
            .. "Takes effect at once, no reload.")
    S:Dropdown("Sound channel", CHANNEL_ITEMS, function() return SA:Channel() end,
        function(v) DB().channel = v end,
        "Volume channel the GravityUI sounds play on (Blizzard's own alert sounds keep theirs).")
    -- opened through the Cooldown Manager's secure opener (Blizzard's own slash
    -- command run by a SecureActionButton): Show() from addon code would taint
    -- Blizzard's settings window and its restore point
    local CDM = GUI:GetModule("CooldownManager")
    local open = S:Button(nil, "Open Cooldown Manager settings", function()
        if CDM and CDM.ToggleBlizzardSettings then CDM:ToggleBlizzardSettings() end
    end, nil, OpenTip())
    if CDM and CDM.AttachSettingsOpener then CDM:AttachSettingsOpener(open, OpenTip()) end
    function open:Refresh() W:SetEnabled(self, SA:CanOpenBlizzardSettings()) end
    open:Refresh()

    S = L:Section("How to use")
    S:Custom(nil, W:Label(S, HOWTO, 12, "text", S:GetWidth() - 28), true)

    S = L:Section("Status")
    local lineW = S:FullControlWidth(150)
    S:Custom("Cooldown Manager", Info(S, lineW, function()
        local st = SA:Status()
        if not st.api then return "not available on this client" end
        return ("available: %s  ·  turned on: %s  ·  hooks: %s"):format(
            YesNo(st.available), YesNo(st.enabled), YesNo(st.hooks, "ready", "waiting"))
    end), true, "Blizzard's Cooldown Manager has to be turned on in the game options, otherwise no alert fires.")
    S:Custom("Sounds", Info(S, lineW, function()
        return ("%d LibSharedMedia sounds in the GravityUI submenu"):format(SA:Status().sounds)
    end), true, "GravityUI's own sounds plus every sound other addons register with LibSharedMedia.")
    S:Custom("Waiting for reload", Info(S, lineW, function()
        local st = SA:Status()
        if st.applied == 0 and st.waiting == 0 then return "nothing" end
        return ("%s saved  ·  %d not saved yet"):format(T:AccentText(tostring(st.applied)), st.waiting)
    end), true, "GravityUI sounds picked in this session. Saved ones become active after a reload; "
        .. "not saved yet = Blizzard has not stored the alert (the settings window is still open).")
    local reload = S:Button(nil, "Reload UI", function() ReloadUI() end, nil,
        "Loads the GravityUI sounds saved in this session into Blizzard's Cooldown Manager.")
    function reload:Refresh() W:SetEnabled(self, SA:AppliedCount() > 0) end
    reload:Refresh()

    S = L:Section("Notes")
    S:Custom(nil, W:Label(S, NOTES, 11, "textDim", S:GetWidth() - 28), true)
    return L
end

GUI.Options:RegisterPage({
    key = "soundalerts", label = "Sound Alerts", order = 37, group = "Modules",
    module = "SoundAlerts",
    desc = "Your own sounds (LibSharedMedia) for the alerts of Blizzard's Cooldown Manager.",
    keywords = "sound alert alerts cooldown manager cdm cooldownviewer blizzard sharedmedia lsm audio play channel",
    build = Build,
})
