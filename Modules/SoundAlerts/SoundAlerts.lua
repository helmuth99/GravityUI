-------------------------------------------------------------------------------
-- GravityUI v2 - Sound Alerts
-- Every LibSharedMedia sound in the sound list of Blizzard's Cooldown Manager
-- alerts (submenu "GravityUI" of the alert's sound dropdown, with a play
-- sample button per entry), played when Blizzard fires the alert.
--
-- Storage
--   Blizzard keeps an alert as { type, event, payload } in its layout data
--   (CBOR -> Deflate -> Base64 string, C_CooldownViewer.SetLayoutData, saved
--   by the game, read again at login). A GravityUI sound is a negative
--   payload: Blizzard does not validate payloads (only type / event), shows an
--   empty name for it and plays nothing (no error, no fallback sound).
--   payload -> sound name: GravityUIv2DB.global.soundalerts (account-wide,
--   like Blizzard's account layouts; new payloads from -300000 down).
--   Payloads imported from v1 (-200000 and below, numbered per v1 profile)
--   stay per profile in profile.soundalerts.legacy.
--
-- Taint (why the new sound needs one reload)
--   Every value an addon writes into Blizzard's alert tables is tainted.
--   Blizzard reads the payload while the viewers run (duplicate check, alert
--   playback, layout refresh); that execution is tainted from then on and the
--   next test of a secret value fails ("secret boolean 'hasTotem' tainted by
--   GravityUI" in GetTotemInfo). Blizzard's own setters do not help: called
--   from addon code they write tainted values as well. So this module never
--   writes into Blizzard's live data:
--     * picking a GravityUI sound only remembers the choice (module state),
--     * Blizzard saves the alert with the sound selected before,
--     * right after Blizzard wrote its layout string, the stored copy is
--       patched (payload -> GravityUI payload) and written back,
--     * at the next reload / login Blizzard reads the patched data itself
--       (untainted). A confirmation dialog offers the reload; until then the
--       previously selected Blizzard sound plays.
--   Only hooksecurefunc / Menu.ModifyMenu, no fields on Blizzard frames, no
--   replaced Blizzard functions.
-------------------------------------------------------------------------------
local _, GUI = ...

local SA = GUI:NewModule("SoundAlerts", {
    label = "Sound Alerts",
    desc  = "Own sounds for the alerts of Blizzard's Cooldown Manager.",
    key   = "soundalerts",
    order = 37,
    enabledByDefault = false,
    liveToggle = true,
    defaults = {
        channel = "Master",
        -- imported from v1 (numbers were allocated per v1 profile)
        legacy = { payloads = {}, names = {} },
    },
})

GUI:RegisterGlobalDefaults("soundalerts", {
    payloads = {},          -- [negative payload] = LibSharedMedia sound name
    names = {},             -- [sound name] = payload (one payload per sound)
    nextPayload = -300000,
})

local issecretvalue = issecretvalue or function() return false end
local type, tonumber, tostring, pairs, ipairs = type, tonumber, tostring, pairs, ipairs

local MENU_LABEL = "GravityUI"
local PAYLOAD_TAG = "COOLDOWN_VIEWER_ALERT_PAYLOAD"
local FIRST_PAYLOAD = -300000
local OWN_PREFIX = "Gravity: "
-- v1 names whose v2 counterpart is registered under another name
local ALIAS = { ["Big Kiss"] = "bigkiss" }
-- layout string: "<encoding version>|<data>" (Blizzard serializer, encoding 1)
local SAVE_LAYOUTS, SAVE_LAYOUT_ALERTS = 3, 3

SA.CHANNELS = { "Master", "SFX", "Music", "Ambience", "Dialog" }
local VALID_CHANNEL = {}
for _, c in ipairs(SA.CHANNELS) do VALID_CHANNEL[c] = true end

local function DB() return GUI.db.profile.soundalerts end
local function GDB() return GUI.db.global.soundalerts end
SA.DB, SA.GDB = DB, GDB

function SA:Channel()
    local c = DB().channel
    return VALID_CHANNEL[c] and c or "Master"
end

-------------------------------------------------------------------------------
-- Payloads and sounds
-------------------------------------------------------------------------------
-- saved maps may carry the numeric key as a string
local function Lookup(t, payload)
    if type(t) ~= "table" then return nil end
    local v = t[payload]
    if v == nil then v = t[tostring(payload)] end
    return v
end

local function IsCustomPayload(p)
    return type(p) == "number" and not issecretvalue(p) and p < 0
end
SA.IsCustomPayload = IsCustomPayload

function SA:SoundName(payload)
    if not IsCustomPayload(payload) then return nil end
    local legacy = DB().legacy
    local name = Lookup(legacy and legacy.payloads, payload) or Lookup(GDB().payloads, payload)
    return type(name) == "string" and name ~= "" and name or nil
end

function SA:SoundPath(name)
    if type(name) ~= "string" or name == "" then return nil end
    local LSM = GUI.LSM
    local path = LSM:Fetch("sound", name, true)
    if path then return path end
    -- v1 registered its sounds without the prefix
    if not name:find("^" .. OWN_PREFIX) then
        return LSM:Fetch("sound", OWN_PREFIX .. (ALIAS[name] or name), true)
    end
    return nil
end

function SA:DisplayName(name)
    return (tostring(name or ""):gsub("^" .. OWN_PREFIX, ""))
end

function SA:Label(name)
    if not name then return MENU_LABEL .. ": (missing)" end
    if self:SoundPath(name) then return MENU_LABEL .. ": " .. self:DisplayName(name) end
    return MENU_LABEL .. ": " .. self:DisplayName(name) .. " (missing)"
end

-- payload for a sound name (stable: the same sound keeps its number)
function SA:PayloadFor(name)
    local g = GDB()
    local p = tonumber(Lookup(g.names, name))
    if p and p < 0 and Lookup(g.payloads, p) == name then return p end
    p = tonumber(g.nextPayload) or FIRST_PAYLOAD
    if p > FIRST_PAYLOAD then p = FIRST_PAYLOAD end
    while Lookup(g.payloads, p) ~= nil do p = p - 1 end
    g.payloads[p] = name
    g.names[name] = p
    g.nextPayload = p - 1
    return p
end

-- all LibSharedMedia sounds, sorted (copy: LSM's list is shared)
function SA:SoundNames()
    local list = {}
    for _, n in ipairs(GUI.Media:List("sound") or {}) do
        if n ~= "None" then list[#list + 1] = n end
    end
    table.sort(list, function(a, b)
        local la, lb = a:lower(), b:lower()
        if la ~= lb then return la < lb end
        return a < b
    end)
    return list
end

function SA:PlayName(name)
    local path = self:SoundPath(name)
    if not path then return false end
    PlaySoundFile(path, self:Channel())
    return true
end

-------------------------------------------------------------------------------
-- Blizzard side (read only)
-------------------------------------------------------------------------------
local function EditFrame()
    local f = rawget(_G, "CooldownViewerSettingsEditAlert")
    if type(f) == "table" and f.GetObjectType then return f end
    return nil
end

local function SoundType()
    local E = Enum and Enum.CooldownViewerAlertType
    return E and E.Sound
end

-- type, event, payload of an alert ({ type, event, payload })
local function Values(alert)
    if type(alert) ~= "table" then return nil end
    local gt, ge, gp = CooldownViewerAlert_GetType, CooldownViewerAlert_GetEvent, CooldownViewerAlert_GetPayload
    local t = gt and gt(alert) or alert[1]
    local e = ge and ge(alert) or alert[2]
    local p = gp and gp(alert) or alert[3]
    if issecretvalue(t) or issecretvalue(e) or issecretvalue(p) then return nil end
    return t, e, p
end

-------------------------------------------------------------------------------
-- State of this session
--   choice  : GravityUI sound picked in the open edit dialog (not saved yet)
--   pending : patches for Blizzard's stored layout string, re-applied after
--             every Blizzard save until the next reload
-------------------------------------------------------------------------------
local choice
local pending = {}
SA.pending = pending

local function FindPending(cooldownID, t, e, p)
    for i = #pending, 1, -1 do
        local q = pending[i]
        if q.cooldownID == cooldownID and q.type == t and q.event == e and q.from == p then return q end
    end
    return nil
end

function SA:AppliedCount()
    local n = 0
    for _, q in ipairs(pending) do
        if q.applied then n = n + 1 end
    end
    return n
end

function SA:WaitingCount()
    local n = 0
    for _, q in ipairs(pending) do
        if not q.applied then n = n + 1 end
    end
    return n
end

-- label of the sound dropdown in the edit dialog (nil = Blizzard's own)
function SA:DialogLabel()
    local f = EditFrame()
    if not f then return nil end
    local t, e, p = Values(f.workingCopyOfAlert)
    if t == nil or t ~= SoundType() then return nil end
    if choice and choice.from == p then return self:Label(choice.name) end
    local q = FindPending(f.cooldownID, t, e, p)
    if q then return self:Label(q.name) .. " (after reload)" end
    if IsCustomPayload(p) then return self:Label(self:SoundName(p)) end
    return nil
end

local function OnPayloadText(dropdown)
    if not SA:IsEnabled() or type(dropdown) ~= "table" then return end
    local label = SA:DialogLabel()
    local fs = dropdown.Text
    if label and fs and fs.SetText then fs:SetText(label) end
end

local function Choose(name)
    local f = EditFrame()
    if not f then return end
    local t, _, p = Values(f.workingCopyOfAlert)
    if t == nil or t ~= SoundType() then return end
    local payload = SA:PayloadFor(name)
    -- the alert already uses this sound (stored, untainted): nothing to patch
    if p == payload then
        choice = nil
    else
        choice = { name = name, payload = payload, from = p }
    end
    if f.PayloadDropdown then OnPayloadText(f.PayloadDropdown) end
end

-------------------------------------------------------------------------------
-- Dropdown submenu (Menu.ModifyMenu runs inside Blizzard's securecall)
-------------------------------------------------------------------------------
local function AddSampleButton(button, name)
    local MT = MenuTemplates
    if not (MT and MT.AttachUtilityButton and MT.SetUtilityButtonClickHandler) then return end
    local b = MT.AttachUtilityButton(button)
    if b.Texture then b.Texture:Hide() end
    if CooldownViewerAlert_SetupTypeButton and SoundType() then
        CooldownViewerAlert_SetupTypeButton(b, SoundType())
    end
    if MT.SetUtilityButtonAnchor and MenuVariants and MenuVariants.GearButtonAnchor then
        MT.SetUtilityButtonAnchor(b, MenuVariants.GearButtonAnchor, button)
    end
    if MT.SetUtilityButtonTooltipText then
        MT.SetUtilityButtonTooltipText(b, COOLDOWN_VIEWER_SETTINGS_ALERT_MENU_PLAY_SAMPLE or "Play sample")
    end
    MT.SetUtilityButtonClickHandler(b, function() SA:PlayName(name) end)
    if button.Layout then button:Layout() end
end

local function ModifyPayloadMenu(owner, root)
    if not SA:IsEnabled() or type(root) ~= "table" then return end
    local f = EditFrame()
    if not f or owner ~= f.PayloadDropdown then return end
    local t, _, p = Values(f.workingCopyOfAlert)
    if t == nil or t ~= SoundType() then return end

    -- buttons, not radios: Blizzard's selection scan never runs addon code
    if root.CreateDivider then root:CreateDivider() end
    local sub = root:CreateButton(MENU_LABEL)
    if sub.SetScrollMode then sub:SetScrollMode(400) end
    local names = SA:SoundNames()
    if #names == 0 then
        if sub.CreateTitle then sub:CreateTitle("No sounds registered") end
        return
    end
    local current = choice and choice.name or SA:SoundName(p)
    for _, name in ipairs(names) do
        local text = (name == current) and GUI.Theme:AccentText(name) or name
        local entry = sub:CreateButton(text, function() Choose(name) end)
        entry:AddInitializer(function(button) AddSampleButton(button, name) end)
    end
end

-------------------------------------------------------------------------------
-- Playback (hooksecurefunc: Blizzard's call stays untainted)
-------------------------------------------------------------------------------
local function OnPlayAlert(_, _, alert)
    if not SA:IsEnabled() then return end
    local t, _, p = Values(alert)
    if t == nil or t ~= SoundType() or not IsCustomPayload(p) then return end
    local name = SA:SoundName(p)
    if name then SA:PlayName(name) end
end

-------------------------------------------------------------------------------
-- Saving: remember the choice when Blizzard stores the alert ...
-------------------------------------------------------------------------------
local function OnAddCurrentAlert(f)
    local c = choice
    choice = nil
    if not c or type(f) ~= "table" then return end
    local t, e, p = Values(f.workingCopyOfAlert)
    -- another sound was picked afterwards (Blizzard's or another type)
    if t == nil or t ~= SoundType() or p ~= c.from then return end
    local cooldownID = f.cooldownID
    if type(cooldownID) ~= "number" or issecretvalue(cooldownID) then return end
    local layoutID, index
    local lm = f.owner and f.owner.GetLayoutManager and f.owner:GetLayoutManager()
    if lm and lm.GetActiveLayoutID then layoutID = lm:GetActiveLayoutID() end
    -- did Blizzard take the alert? (a new alert identical to an existing one is
    -- refused silently). Read only: AccessOnly never creates anything.
    local mode = Enum.CDMLayoutMode and Enum.CDMLayoutMode.AccessOnly
    local alerts = lm and lm.GetAlerts and mode and lm:GetAlerts(cooldownID, mode)
    if type(alerts) == "table" then
        local live = f.isNewAlert and f.workingCopyOfAlert or f.originalAlert
        for i, a in ipairs(alerts) do
            if rawequal(a, live) then index = i break end
        end
        if not index then
            SA:Print(("The sound \"%s\" was not stored: Blizzard refused the alert because the same alert already "
                .. "exists. Pick another Blizzard sound first, then the GravityUI sound."):format(SA:DisplayName(c.name)))
            return
        end
    end
    -- one patch per alert: a newer choice replaces the older one
    for i = #pending, 1, -1 do
        local q = pending[i]
        if q.cooldownID == cooldownID and q.type == t and q.event == e and q.from == p then table.remove(pending, i) end
    end
    pending[#pending + 1] = {
        layoutID = layoutID, cooldownID = cooldownID, index = index,
        type = t, event = e, from = p, to = c.payload, name = c.name,
    }
    GUI:NotifySettingsChanged()
end

-------------------------------------------------------------------------------
-- ... and patch the stored copy right after Blizzard wrote it
-------------------------------------------------------------------------------
local function Decode(str)
    local ver, body = str:match("^(%d+)|(.+)$")
    if ver ~= "1" or not body then return nil end
    local E = C_EncodingUtil
    local decoded = E.DecodeBase64(body)
    if not decoded then return nil end
    local inflated = E.DecompressString(decoded, Enum.CompressionMethod.Deflate)
    if not inflated then return nil end
    local data = E.DeserializeCBOR(inflated)
    return type(data) == "table" and data or nil
end

local function Encode(data)
    local E = C_EncodingUtil
    local serialized = E.SerializeCBOR(data)
    local compressed = serialized and E.CompressString(serialized, Enum.CompressionMethod.Deflate)
    local encoded = compressed and E.EncodeBase64(compressed)
    if type(encoded) ~= "string" then return nil end
    return "1|" .. encoded
end

-- returns the patched string (nil = nothing changed) and the matched patches
local function Patch(str)
    local data = Decode(str)
    if not data then error("unknown layout data format", 0) end
    local layouts = data[SAVE_LAYOUTS]
    local hits = {}
    if type(layouts) ~= "table" then return nil, hits end
    for _, q in ipairs(pending) do
        local function Matches(a)
            return type(a) == "table" and a[1] == q.type and a[2] == q.event and a[3] == q.from
        end
        -- same layout + same position (Blizzard writes the alerts in list order)
        -- first, then the same layout, then a unique match in any layout
        local exact, inLayout, any, count = nil, nil, nil, 0
        for _, specLayouts in pairs(layouts) do
            if type(specLayouts) == "table" then
                for layoutID, layout in pairs(specLayouts) do
                    local byCooldown = type(layout) == "table" and layout[SAVE_LAYOUT_ALERTS]
                    local list = type(byCooldown) == "table" and byCooldown[q.cooldownID]
                    if type(list) == "table" then
                        local sameLayout = q.layoutID ~= nil and layoutID == q.layoutID
                        if sameLayout and q.index and Matches(list[q.index]) then exact = list[q.index] end
                        for _, a in ipairs(list) do
                            if Matches(a) then
                                count = count + 1
                                any = a
                                if sameLayout and not inLayout then inLayout = a end
                            end
                        end
                    end
                end
            end
        end
        local target = exact or inLayout or (count == 1 and any) or nil
        if target then
            target[3] = q.to
            hits[#hits + 1] = q
        end
    end
    if #hits == 0 then return nil, hits end
    local out = Encode(data)
    if not out then error("could not encode the layout data", 0) end
    return out, hits
end

local writing = false
local function OnLayoutWritten(serializer, data)
    if writing or #pending == 0 then return end
    if type(serializer) ~= "table" or serializer.persistenceObject ~= nil then return end
    if type(data) ~= "string" or data == "" then return end
    if not (C_EncodingUtil and C_CooldownViewer and C_CooldownViewer.SetLayoutData) then return end

    local ok, out, hits = pcall(Patch, data)
    if not ok then
        SA:Print("Could not store the GravityUI sound in Blizzard's layout: " .. tostring(out))
        return
    end
    local matched, newly = {}, 0
    for _, q in ipairs(hits or {}) do
        matched[q] = true
        if not q.applied then newly = newly + 1 end
    end
    if out then
        writing = true
        local okSet, err = pcall(C_CooldownViewer.SetLayoutData, out)
        writing = false
        if not okSet then
            SA:Print("Could not store the GravityUI sound in Blizzard's layout: " .. tostring(err))
            return
        end
        for q in pairs(matched) do q.applied = true end
    end
    for _, q in ipairs(pending) do
        if not matched[q] and not q.applied and not q.warned then
            q.warned = true
            SA:Print(("The sound \"%s\" was not stored: Blizzard did not save that alert (changes discarded?)."):format(SA:DisplayName(q.name)))
        end
    end
    if newly > 0 then SA:PromptReload() end
    GUI:NotifySettingsChanged()
end

-------------------------------------------------------------------------------
-- Reload prompt (confirmation only, never forced)
-------------------------------------------------------------------------------
StaticPopupDialogs["GRAVITYUIV2_SOUNDALERTS_RELOAD"] = {
    text = "GravityUI - Sound Alerts\n\nThe GravityUI sound is saved in Blizzard's Cooldown Manager layout. "
        .. "Blizzard loads it after a UI reload - until then the previously selected Blizzard sound plays.\n\nReload now?",
    button1 = RELOADUI or "Reload UI",
    button2 = LATER or "Later",
    OnAccept = function() ReloadUI() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

function SA:PromptReload()
    -- after Blizzard's settings window finished closing
    C_Timer.After(0.2, function()
        if InCombatLockdown() then
            SA:RegisterEvent("PLAYER_REGEN_ENABLED", function()
                SA:UnregisterEvent("PLAYER_REGEN_ENABLED")
                SA:PromptReload()
            end)
            return
        end
        StaticPopup_Show("GRAVITYUIV2_SOUNDALERTS_RELOAD")
    end)
end

-------------------------------------------------------------------------------
-- Opening Blizzard's settings (plain Show like the Cooldown Manager module;
-- typing the slash command is the variant without any addon involvement)
-------------------------------------------------------------------------------
function SA:BlizzardSettings()
    local s = rawget(_G, "CooldownViewerSettings")
    if type(s) == "table" and s.Show then return s end
    return nil
end

function SA:CanOpenBlizzardSettings()
    return self:BlizzardSettings() ~= nil
end

function SA:SlashCommand()
    local cmd = rawget(_G, "SLASH_COOLDOWNMANAGER1")
    return type(cmd) == "string" and cmd or nil
end

-- Never Show() Blizzard's settings from addon code (taints its OnShow /
-- restore point); the options button opens them through the Cooldown
-- Manager's secure macro overlay, this is only the fallback hint.
function SA:OpenBlizzardSettings()
    local CDM = GUI:GetModule("CooldownManager")
    if CDM and CDM.ToggleBlizzardSettings then
        CDM:ToggleBlizzardSettings()
    elseif SLASH_COOLDOWNMANAGER1 then
        self:Print("Type " .. SLASH_COOLDOWNMANAGER1 .. " to open Blizzard's Cooldown Manager settings.")
    end
end

-------------------------------------------------------------------------------
-- Hooks (installed once; every hook checks IsEnabled)
-------------------------------------------------------------------------------
local hooked = { menu = false, play = false, dialog = false, saver = false }

function SA:HooksReady()
    return hooked.menu and hooked.play and hooked.dialog and hooked.saver
end

function SA:InstallHooks()
    if not hooked.menu and Menu and Menu.ModifyMenu then
        hooked.menu = true
        Menu.ModifyMenu(PAYLOAD_TAG, ModifyPayloadMenu)
    end
    if not hooked.play and type(rawget(_G, "CooldownViewerAlert_PlayAlert")) == "function" then
        hooked.play = true
        hooksecurefunc("CooldownViewerAlert_PlayAlert", OnPlayAlert)
    end
    local f = EditFrame()
    if not hooked.dialog and f and f.DisplayForAlert and f.AddCurrentAlert and f.PayloadDropdown then
        hooked.dialog = true
        hooksecurefunc(f, "DisplayForAlert", function() choice = nil end)
        hooksecurefunc(f, "AddCurrentAlert", OnAddCurrentAlert)
        if f.PayloadDropdown.UpdateText then
            hooksecurefunc(f.PayloadDropdown, "UpdateText", OnPayloadText)
        end
    end
    local s = self:BlizzardSettings()
    local serializer = s and s.GetSerializer and s:GetSerializer()
    if not hooked.saver and type(serializer) == "table" and serializer.SetSerializedData then
        hooked.saver = true
        hooksecurefunc(serializer, "SetSerializedData", OnLayoutWritten)
    end
    return self:HooksReady()
end

local BLIZZARD_ADDONS = { Blizzard_CooldownViewer = true, Blizzard_CooldownViewerSettings = true }

-- Blizzard_CooldownViewer (settings + alerts included since 12.x) is a normal
-- Blizzard addon and loaded before us; ADDON_LOADED covers clients where it
-- (or the former Blizzard_CooldownViewerSettings) arrives later. Never loaded
-- from here: Blizzard code should not run inside an addon call.
function SA:OnEnable()
    if self:InstallHooks() then return end
    self:RegisterEvent("ADDON_LOADED", function(_, _, name)
        if BLIZZARD_ADDONS[name] and SA:InstallHooks() then SA:UnregisterEvent("ADDON_LOADED") end
    end)
end

function SA:OnDisable()
    -- hooks stay installed but idle; the submenu disappears with the next
    -- opening of the dropdown. Saved patches of this session stay active.
    choice = nil
end

function SA:Status()
    local available = C_CooldownViewer and C_CooldownViewer.IsCooldownViewerAvailable
    local ok, isAvailable = false, false
    if available then ok, isAvailable = pcall(available) end
    return {
        api = C_CooldownViewer ~= nil and EditFrame() ~= nil,
        available = ok and isAvailable and true or false,
        enabled = GetCVar and GetCVar("cooldownViewerEnabled") == "1" or false,
        hooks = self:HooksReady(),
        sounds = #self:SoundNames(),
        applied = self:AppliedCount(),
        waiting = self:WaitingCount(),
    }
end
