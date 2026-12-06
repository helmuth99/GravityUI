-------------------------------------------------------------------------------
-- GravityUI v2 - Profile system
-- Per-specialization profiles, using the profile of another character
-- (share or copy), the first-login suggestion for new characters and the
-- import API for shipped ("community") profiles.
--
-- Stored data (all inside GravityUIv2DB, account-wide file):
--   char[charKey].profilesys = {
--       specEnabled = bool, specMap = { [specID] = profileName },
--       lastSpec = specID, name, realm, class, classID,
--       specs = { { id, name, icon }, ... }, lastSeen = time(),
--       suggest = true while the first-login suggestion is still open,
--       syncedFrom / syncMode = last "use the profile of" action }
--   global.profilesys = { notify, suggest, main = charKey|nil }
--   profileBackups    = { { name, time, reason, data }, ... }   newest first
--   profileMeta       = { [profileName] = { source, key, imported, addon } }
--
-- Every switch goes through GUI:SetProfile -> PROFILE_CHANGED, so all modules
-- update live. In combat the switch is queued until combat ends (DB.lua).
--
--   P:GetActiveSpecID() / P:GetClassSpecs()
--   P:IsSpecEnabled() / P:SetSpecEnabled(on)
--   P:GetSpecProfile(specID) / P:SetSpecProfile(specID, name|nil)
--   P:CheckSpec(reason)
--   P:GetCharacters(includeSelf) / P:DescribeSpecMap(entry)
--   P:UseCharacterProfile(charKey, "share"|"copy", opts) -> ok, profileName|err
--   P:GetMain() / P:SetMain(charKey|nil) / P:GetSuggestionSource()
--   P:ForgetCharacter(charKey)
--   P:ImportProfileString(name, str, opts) -> ok, profileName|err
--   P:Backup(name, reason) / P:GetBackups() / P:RestoreBackup(index, asName)
--   P:RegisterCommunityProfile(def) / P:GetCommunityProfiles()
--   P:ImportCommunityProfile(key, opts)
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local P = {}
GUI.Profiles = P

local MAX_BACKUPS = 10
local ACCENT = "|cff30d1ff"

-- Character settings (char DB) that "use the profile of" may take along.
-- Everything else in the char DB is state (chat history, M+ timer, break
-- timers, CVar backups) and always stays with its own character.
P.CHAR_SETTINGS = {
    { key = "combat", label = "Auto spell queue window" },
}

GUI:RegisterGlobalDefaults("profilesys", {
    notify  = true,     -- chat notice when the spec switches the profile
    suggest = true,     -- first-login suggestion on new characters
})

local function Opts()
    return GUI.db.global.profilesys
end

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function Plain(v)
    if v ~= nil and issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function SafeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
    return nil
end

-- per-character record (create = make it when missing)
local function Rec(key, create)
    local sv = GUI.sv
    if not (sv and key) then return nil end
    local c = sv.char[key]
    if type(c) ~= "table" then
        if not create then return nil end
        c = {}
        sv.char[key] = c
    end
    local r = c.profilesys
    if type(r) ~= "table" then
        if not create then return nil end
        r = {}
        c.profilesys = r
    end
    if type(r.specMap) ~= "table" then r.specMap = {} end
    return r
end
P.GetRecord = function(_, key, create) return Rec(key, create) end

local function MyRec()
    return Rec(GUI.charKey, true)
end

local function DefaultName()
    return GUI.DEFAULT_PROFILE or "Default"
end

function P:UniqueName(base)
    base = U.Trim(base or "")
    if base == "" then base = "Profile" end
    local profiles = GUI.sv.profiles
    if not profiles[base] then return base end
    local i = 2
    while profiles[base .. " " .. i] do i = i + 1 end
    return base .. " " .. i
end

local function ShortName(key)
    local r = Rec(key)
    if r and r.name then return r.name end
    return (key and key:match("^(.-) %- ")) or key or "?"
end

function P:CharLabel(key, withRealm)
    local r = Rec(key)
    local name = ShortName(key)
    if withRealm then
        local realm = (r and r.realm) or (key and key:match(" %- (.+)$"))
        if realm and realm ~= "" then name = name .. " - " .. realm end
    end
    if r and r.class then
        local cr, cg, cb = U.ClassColor(r.class)
        if cr then return U.Colorize(name, cr, cg, cb) end
    end
    return name
end

function P:NotifyEnabled()
    return GUI.db and Opts().notify ~= false
end

-------------------------------------------------------------------------------
-- Specializations
-------------------------------------------------------------------------------
local SI = C_SpecializationInfo

local function SpecIndex()
    local idx = SI and SafeCall(SI.GetSpecialization)
    if idx == nil then idx = SafeCall(GetSpecialization) end
    idx = tonumber(Plain(idx))
    if idx and idx > 0 then return idx end
    return nil
end

local function SpecInfo(idx)
    local fn = (SI and SI.GetSpecializationInfo) or GetSpecializationInfo
    local id, name, _, icon = SafeCall(fn, idx)
    id = tonumber(Plain(id))
    if id and id > 0 then return id, Plain(name), Plain(icon) end
    return nil
end

function P:GetActiveSpecID()
    local idx = SpecIndex()
    if not idx then return nil end
    return (SpecInfo(idx))
end

-- specs of the logged-in class; falls back to the list stored last session
function P:GetClassSpecs()
    local out = {}
    local n = tonumber(Plain(SafeCall(GetNumSpecializations))) or 0
    for i = 1, n do
        local id, name, icon = SpecInfo(i)
        if id then out[#out + 1] = { id = id, name = name or ("Spec " .. i), icon = icon } end
    end
    if #out == 0 then
        local r = Rec(GUI.charKey)
        if r and type(r.specs) == "table" then
            for _, s in ipairs(r.specs) do out[#out + 1] = s end
        end
    end
    return out
end

local function SpecName(entrySpecs, specID)
    if type(entrySpecs) == "table" then
        for _, s in ipairs(entrySpecs) do
            if s.id == specID then return s.name end
        end
    end
    return "Spec " .. tostring(specID)
end

function P:IsSpecEnabled()
    local r = Rec(GUI.charKey)
    return r and r.specEnabled == true or false
end

function P:SetSpecEnabled(on)
    local r = MyRec()
    r.specEnabled = on and true or false
    if r.specEnabled then
        -- start with every unassigned spec on the current profile
        for _, s in ipairs(self:GetClassSpecs()) do
            if not r.specMap[s.id] then r.specMap[s.id] = GUI:GetProfileName() end
        end
        self:CheckSpec("toggle")
    end
end

function P:GetSpecProfile(specID)
    local r = Rec(GUI.charKey)
    return r and r.specMap[specID] or nil
end

function P:SetSpecProfile(specID, name)
    if not specID then return end
    local r = MyRec()
    if name == "" then name = nil end
    if name and not GUI:ProfileExists(name) then return end
    r.specMap[specID] = name
    -- changing the mapping of the active spec applies it right away
    if r.specEnabled and specID == self:GetActiveSpecID() then self:CheckSpec("assign") end
end

-- Called from GUI:InitDB before anything is built: pick the profile of the
-- spec (live API or the spec of the last session). No PROFILE_CHANGED yet.
function P:PickInitialProfile(sv, key, current, isNew)
    local c = sv.char[key]
    if type(c) ~= "table" then return current end
    if isNew then
        c.profilesys = type(c.profilesys) == "table" and c.profilesys or {}
        c.profilesys.suggest = true
    end
    local r = c.profilesys
    if not (type(r) == "table" and r.specEnabled and type(r.specMap) == "table") then return current end
    local spec = self:GetActiveSpecID() or tonumber(r.lastSpec)
    local want = spec and r.specMap[spec]
    if want and sv.profiles[want] then return want end
    return current
end

-- Switch to the profile of the active spec (when enabled). Safe to call any
-- time; in combat the switch is queued until combat ends.
function P:CheckSpec(reason)
    if not (GUI.loggedIn and GUI.sv) then return end
    local spec = self:GetActiveSpecID()
    if not spec then return end
    local r = MyRec()
    r.lastSpec = spec
    if not r.specEnabled then return end
    local want = r.specMap[spec]
    if not want then return end
    if not GUI:ProfileExists(want) then
        r.specMap[spec] = DefaultName()
        GUI:Printf("Profile |cffff5555%s|r of your %s specialization no longer exists - using %s%s|r.",
            want, SpecName(r.specs, spec), ACCENT, DefaultName())
        want = DefaultName()
    end
    if GUI.pendingProfile then
        if GUI.pendingProfile == want then return end
    elseif want == GUI:GetProfileName() then
        return
    end
    self.lastSpecReason = reason
    GUI:SetProfile(want, "spec")
end

local specCheckPending = false
function P:QueueSpecCheck(reason)
    if specCheckPending then return end
    specCheckPending = true
    -- the spec API can lag a moment behind the event
    C_Timer.After(0.3, function()
        specCheckPending = false
        P:CheckSpec(reason)
    end)
end

-------------------------------------------------------------------------------
-- Characters
-------------------------------------------------------------------------------
function P:RecordCharacter()
    local r = MyRec()
    local name = Plain(UnitName("player"))
    local realm = Plain(GetRealmName())
    local _, classFile, classID = UnitClass("player")
    if name then r.name = name end
    if realm then r.realm = realm end
    if Plain(classFile) then r.class = classFile end
    if tonumber(Plain(classID)) then r.classID = classID end
    local live = {}
    local n = tonumber(Plain(SafeCall(GetNumSpecializations))) or 0
    for i = 1, n do
        local id, sname, icon = SpecInfo(i)
        if id then live[#live + 1] = { id = id, name = sname, icon = icon } end
    end
    if #live > 0 then r.specs = live end
    local spec = self:GetActiveSpecID()
    if spec then r.lastSpec = spec end
    r.lastSeen = time()
end

-- Known characters = every character that has a v2 profile assignment.
function P:GetCharacters(includeSelf)
    local sv = GUI.sv
    local main = Opts().main
    local myRec = Rec(GUI.charKey)
    local out = {}
    for key, prof in pairs(sv.profileKeys) do
        if includeSelf or key ~= GUI.charKey then
            local r = Rec(key)
            out[#out + 1] = {
                key = key,
                name = ShortName(key),
                label = self:CharLabel(key, true),
                class = r and r.class,
                profile = prof,
                specEnabled = r and r.specEnabled or false,
                specMap = r and r.specMap or {},
                specs = r and r.specs,
                lastSeen = r and tonumber(r.lastSeen) or 0,
                isMain = key == main,
                isSelf = key == GUI.charKey,
                sameClass = (r and r.class and myRec and myRec.class == r.class) or false,
            }
        end
    end
    table.sort(out, function(a, b)
        if a.isMain ~= b.isMain then return a.isMain end
        if a.lastSeen ~= b.lastSeen then return a.lastSeen > b.lastSeen end
        return a.key < b.key
    end)
    return out
end

function P:GetCharacter(key)
    for _, e in ipairs(self:GetCharacters(true)) do
        if e.key == key then return e end
    end
end

-- "Frost: Raid · Fire: Mythic+" (nil when per-spec profiles are off)
function P:DescribeSpecMap(entry)
    if not (entry and entry.specEnabled) then return nil end
    local parts, seen = {}, {}
    if type(entry.specs) == "table" then
        for _, s in ipairs(entry.specs) do
            local p = entry.specMap[s.id]
            if p then
                parts[#parts + 1] = (s.name or "?") .. ": " .. p
                seen[s.id] = true
            end
        end
    end
    for id, p in pairs(entry.specMap) do
        if not seen[id] then parts[#parts + 1] = SpecName(entry.specs, id) .. ": " .. p end
    end
    if #parts == 0 then return nil end
    return table.concat(parts, "  ·  ")
end

function P:GetMain()
    local m = Opts().main
    if m and GUI.sv.profileKeys[m] then return m end
    return nil
end

function P:SetMain(key)
    if key == "" then key = nil end
    Opts().main = key
end

-- Character whose profile is suggested to a new character: the marked main,
-- otherwise the character played most recently (before this one).
function P:GetSuggestionSource()
    local me = GUI.charKey
    local main = self:GetMain()
    if main and main ~= me then return main end
    local best, bestSeen
    for key in pairs(GUI.sv.profileKeys) do
        if key ~= me then
            local r = Rec(key)
            local seen = r and tonumber(r.lastSeen) or 0
            if not best or seen > bestSeen or (seen == bestSeen and key < best) then
                best, bestSeen = key, seen
            end
        end
    end
    if best and bestSeen == 0 then
        -- no session data yet (characters from before this version): take the
        -- character whose profile is used by most characters
        local count = {}
        for _, p in pairs(GUI.sv.profileKeys) do count[p] = (count[p] or 0) + 1 end
        local bestCount = -1
        for key, p in pairs(GUI.sv.profileKeys) do
            if key ~= me and (count[p] > bestCount or (count[p] == bestCount and key < best)) then
                best, bestCount = key, count[p]
            end
        end
    end
    return best
end

local function CopySpecMap(srcRec, myRec, mode, myName, target)
    local sv = GUI.sv
    local copies = {}
    local map = {}
    for specID, pname in pairs(srcRec.specMap) do
        if sv.profiles[pname] then
            if mode == "copy" then
                local copied = copies[pname]
                if not copied then
                    if pname == target.src then
                        copied = target.name
                    else
                        copied = P:UniqueName(pname .. " (" .. myName .. ")")
                        sv.profiles[copied] = U.DeepCopy(sv.profiles[pname])
                        sv.profileMeta[copied] = { source = "character", key = target.charKey, imported = time() }
                    end
                    copies[pname] = copied
                end
                map[specID] = copied
            else
                map[specID] = pname
            end
        end
    end
    myRec.specMap = map
    myRec.specEnabled = next(map) ~= nil
end

-- Use the profile of another character.
--   mode "share": both characters use the very same profile (changes apply to both)
--   mode "copy" : an independent copy becomes this character's profile
-- opts.specs        take over the spec assignments too (same class only)
-- opts.charSettings copy the character settings in P.CHAR_SETTINGS
-- opts.name         name of the copy (copy mode)
function P:UseCharacterProfile(key, mode, opts)
    opts = opts or {}
    local sv = GUI.sv
    if key == GUI.charKey then return false, "That is this character" end
    local src = sv.profileKeys[key]
    if not (src and sv.profiles[src]) then return false, "That character has no profile" end
    mode = (mode == "copy") and "copy" or "share"

    local myRec, srcRec = MyRec(), Rec(key)
    local myName = ShortName(GUI.charKey)
    local target = src
    if mode == "copy" then
        local wanted = opts.name and U.Trim(opts.name) or ""
        if wanted == "" then wanted = src .. " (" .. myName .. ")" end
        target = self:UniqueName(wanted)
        sv.profiles[target] = U.DeepCopy(sv.profiles[src])
        sv.profileMeta[target] = { source = "character", key = key, imported = time() }
    end

    local sameClass = srcRec and srcRec.class and myRec.class and srcRec.class == myRec.class
    if opts.specs and sameClass and srcRec.specEnabled then
        CopySpecMap(srcRec, myRec, mode, myName, { src = src, name = target, charKey = key })
        local spec = self:GetActiveSpecID()
        if spec and myRec.specMap[spec] then target = myRec.specMap[spec] end
    elseif myRec.specEnabled then
        -- keep the per-spec setup, but the active spec now uses the new profile
        local spec = self:GetActiveSpecID()
        if spec then myRec.specMap[spec] = target end
    end

    if opts.charSettings then
        local from, to = sv.char[key], sv.char[GUI.charKey]
        if type(from) == "table" and type(to) == "table" then
            for _, cs in ipairs(self.CHAR_SETTINGS) do
                if type(from[cs.key]) == "table" then
                    to[cs.key] = U.DeepCopy(from[cs.key])
                    local defaults = GUI.defaults.char[cs.key]
                    if defaults then U.MergeDefaults(to[cs.key], defaults) end
                end
            end
            GUI.db.char = to
            if GUI.Combat and GUI.Combat.ApplyAutoSQW then
                GUI:RunOOC(function() GUI.Combat:ApplyAutoSQW() end, "profile-charsettings")
            end
        end
    end

    myRec.syncedFrom, myRec.syncMode = key, mode
    myRec.suggest = nil
    if target ~= GUI:GetProfileName() or GUI.pendingProfile then
        GUI:SetProfile(target, "sync")
    end
    GUI:Fire("PROFILE_LIST_CHANGED")
    return true, target
end

-- Remove a character from the list (its profile is kept).
function P:ForgetCharacter(key)
    if not key or key == GUI.charKey then return false end
    local sv = GUI.sv
    sv.profileKeys[key] = nil
    if type(sv.char[key]) == "table" then sv.char[key].profilesys = nil end
    if Opts().main == key then Opts().main = nil end
    GUI:Fire("PROFILE_LIST_CHANGED")
    return true
end

-------------------------------------------------------------------------------
-- Keeping references valid (rename / delete / login)
-------------------------------------------------------------------------------
-- returns notes like "Name: Frost" for every reassigned spec mapping
function P:OnProfileDeleted(name, fallback)
    local notes = {}
    for key, c in pairs(GUI.sv.char) do
        local r = type(c) == "table" and c.profilesys
        if type(r) == "table" and type(r.specMap) == "table" then
            for specID, p in pairs(r.specMap) do
                if p == name then
                    r.specMap[specID] = fallback
                    notes[#notes + 1] = ShortName(key) .. " (" .. SpecName(r.specs, specID) .. ")"
                end
            end
        end
    end
    GUI.sv.profileMeta[name] = nil
    return notes
end

function P:OnProfileRenamed(old, new)
    for _, c in pairs(GUI.sv.char) do
        local r = type(c) == "table" and c.profilesys
        if type(r) == "table" and type(r.specMap) == "table" then
            for specID, p in pairs(r.specMap) do
                if p == old then r.specMap[specID] = new end
            end
        end
    end
    local meta = GUI.sv.profileMeta
    meta[new], meta[old] = meta[old], nil
end

-- Assignments pointing to profiles that no longer exist -> Default (+ notice)
function P:ValidateReferences()
    local sv = GUI.sv
    local fallback = DefaultName()
    local notes = {}
    for key, p in pairs(sv.profileKeys) do
        if not sv.profiles[p] then
            sv.profileKeys[key] = fallback
            notes[#notes + 1] = ShortName(key)
        end
    end
    for key, c in pairs(sv.char) do
        local r = type(c) == "table" and c.profilesys
        if type(r) == "table" and type(r.specMap) == "table" then
            for specID, p in pairs(r.specMap) do
                if not sv.profiles[p] then
                    r.specMap[specID] = fallback
                    notes[#notes + 1] = ShortName(key) .. " (" .. SpecName(r.specs, specID) .. ")"
                end
            end
        end
    end
    if #notes > 0 then
        sv.profiles[fallback] = sv.profiles[fallback] or {}
        GUI:Printf("Missing profiles replaced by %s%s|r for: %s", ACCENT, fallback, table.concat(notes, ", "))
    end
    return notes
end

-------------------------------------------------------------------------------
-- Import API (strings, backups, shipped community profiles)
-------------------------------------------------------------------------------
function P:Backup(name, reason)
    local data = GUI.sv.profiles[name]
    if not data then return false end
    local list = GUI.sv.profileBackups
    table.insert(list, 1, { name = name, time = time(), reason = reason or "manual", data = U.DeepCopy(data) })
    for i = #list, MAX_BACKUPS + 1, -1 do list[i] = nil end
    return true
end

function P:GetBackups()
    return GUI.sv.profileBackups
end

-- Restore a backup (as its own name or asName); the profile it overwrites is
-- backed up first, so a restore can be undone as well.
function P:RestoreBackup(index, asName)
    local b = GUI.sv.profileBackups[index]
    if not b then return false, "No such backup" end
    local name = asName and U.Trim(asName) ~= "" and U.Trim(asName) or b.name
    local data = U.DeepCopy(b.data)
    if GUI.sv.profiles[name] then self:Backup(name, "restore") end
    if name == GUI:GetProfileName() then
        GUI:ReplaceProfile(name, data, "restore")
    else
        GUI.sv.profiles[name] = data
    end
    GUI:Fire("PROFILE_LIST_CHANGED")
    return true, name
end

-- Import a full profile string.
-- opts.overwrite  replace an existing profile of that name (after a backup);
--                 default: import under a free name ("Name 2")
-- opts.backup     false = no backup of an overwritten profile (default true)
-- opts.activate   false = only store it (default true: switch to it)
-- opts.source / opts.sourceKey / opts.version   stored in profileMeta
function P:ImportProfileString(name, str, opts)
    opts = opts or {}
    local payload, err = GUI:DecodeString(str)
    if not payload then return false, err end
    if payload.kind ~= "profile" then return false, "Not a complete profile" end
    name = U.Trim(name or "")
    if name == "" then name = payload.name or "Imported" end
    local sv = GUI.sv
    if sv.profiles[name] and not opts.overwrite then name = self:UniqueName(name) end
    if sv.profiles[name] and opts.backup ~= false then self:Backup(name, opts.source or "import") end

    local data = U.DeepCopy(payload.data)
    U.MergeDefaults(data, GUI.defaults.profile)
    sv.profileMeta[name] = {
        source = opts.source or "string", key = opts.sourceKey, version = opts.version,
        imported = time(), addon = payload.addon,
    }
    if name == GUI:GetProfileName() then
        GUI:ReplaceProfile(name, data, "import")
    else
        sv.profiles[name] = data
        if opts.activate ~= false then GUI:SetProfile(name, "import") end
    end
    GUI:Fire("PROFILE_LIST_CHANGED")
    return true, name
end

-- Shipped profiles for the (future) gallery. def = { key, name, author, desc,
-- image (texture path), tags = { ... }, version, string = "!GUI2!..." }
P.community = {}

function P:RegisterCommunityProfile(def)
    assert(type(def) == "table" and def.key and def.string, "RegisterCommunityProfile: key and string required")
    def.name = def.name or def.key
    self.community[def.key] = def
end

function P:GetCommunityProfiles()
    local out = {}
    for _, def in pairs(self.community) do out[#out + 1] = def end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

function P:ImportCommunityProfile(key, opts)
    local def = self.community[key]
    if not def then return false, "Unknown community profile" end
    local o = {}
    for k, v in pairs(opts or {}) do o[k] = v end
    o.source, o.sourceKey, o.version = "community", key, def.version
    return self:ImportProfileString(o.name or def.name, def.string, o)
end

-------------------------------------------------------------------------------
-- First login of a new character: suggestion window
-------------------------------------------------------------------------------
local popup

local function BuildPopup()
    local W = GUI.Widgets
    local f = W:Window("GravityUIv2ProfileSuggest", 440, 264, "Profile for this character")
    f:SetFrameStrata("DIALOG")
    f:ClearAllPoints()
    f:SetPoint("CENTER", 0, 120)

    local text = W:Label(f, "", 13, "text", 400)
    text:SetPoint("TOPLEFT", 20, -60)
    f.textFrame = text

    f.state = { specs = true }
    local specs = W:Toggle(f, "Also use its specialization profiles",
        function() return f.state.specs end, function(v) f.state.specs = v end)
    specs:SetPoint("TOPLEFT", 20, -134)
    f.specsToggle = specs

    local hint = W:Label(f, "Share: both characters use the same profile, changes apply to both.\n"
        .. "Copy: an independent copy just for this character.", 11, "textDim", 400)
    hint:SetPoint("TOPLEFT", 20, -170)

    local function Answer(mode)
        f.answered = true
        local key = f.source
        f:Hide()
        if mode and key then
            local ok, res = P:UseCharacterProfile(key, mode, { specs = f.state.specs and f.specsAllowed })
            if ok then
                GUI:Printf("This character now %s profile %s%s|r.", mode == "share" and "shares the" or "uses its own copy",
                    ACCENT, res)
            else
                GUI:Print("|cffff5555Could not apply the profile:|r", res)
            end
        end
    end
    local share = W:Button(f, "Share", 120, nil, function() Answer("share") end, "primary")
    share:SetPoint("BOTTOMLEFT", 20, 18)
    local copy = W:Button(f, "Copy", 120, nil, function() Answer("copy") end)
    copy:SetPoint("LEFT", share, "RIGHT", 10, 0)
    local no = W:Button(f, "No, thanks", 120, nil, function() Answer(nil) end)
    no:SetPoint("LEFT", copy, "RIGHT", 10, 0)

    f:HookScript("OnHide", function()
        local r = MyRec()
        r.suggest = nil
        if not f.answered then
            GUI:Print("You can use the profile of another character any time: Options > Profiles > Other characters.")
        end
    end)
    return f
end

function P:ShowSuggestion(key)
    if not key then return end
    popup = popup or BuildPopup()
    local e = self:GetCharacter(key)
    if not e then return end
    popup.source, popup.answered = key, false
    popup.specsAllowed = e.sameClass and e.specEnabled
    popup.textFrame.text:SetText(("First login of %s with GravityUI.\n\nUse the profile of %s (%s%s|r)?")
        :format(self:CharLabel(GUI.charKey), e.label, ACCENT, e.profile))
    popup.specsToggle:SetShown(popup.specsAllowed and true or false)
    if popup.specsToggle.Refresh then popup.specsToggle:Refresh() end
    popup:Show()
end

function P:MaybeSuggest()
    local r = MyRec()
    if not r.suggest then return end
    if Opts().suggest == false then r.suggest = nil return end
    -- the first-start window of a fresh install has priority
    local M = GUI.Migration
    if M and M.IsDone and not M:IsDone() then return end
    local src = self:GetSuggestionSource()
    local srcProfile = src and GUI.sv.profileKeys[src]
    if not srcProfile or srcProfile == GUI:GetProfileName() and not (Rec(src) or {}).specEnabled then
        r.suggest = nil
        return
    end
    GUI:RunOOC(function() P:ShowSuggestion(src) end, "profile-suggest")
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local ev = {}

local function EventValid(e)
    if C_EventUtils and C_EventUtils.IsEventValid then
        return C_EventUtils.IsEventValid(e) and true or false
    end
    return e == "PLAYER_SPECIALIZATION_CHANGED"
end

GUI:On("GUI_READY", P, function()
    local sv = GUI.sv
    sv.profileBackups = type(sv.profileBackups) == "table" and sv.profileBackups or {}
    sv.profileMeta = type(sv.profileMeta) == "table" and sv.profileMeta or {}
    P:RecordCharacter()
    P:ValidateReferences()
    P:CheckSpec("login")

    -- PLAYER_SPECIALIZATION_CHANGED is the spec switch (the event Blizzard's
    -- Edit Mode uses for its per-spec layouts); the others are only extra
    -- triggers - CheckSpec does nothing when the spec did not change.
    -- TRAIT_CONFIG_UPDATED (talent loadouts) is not a spec change.
    for _, e in ipairs({ "PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED" }) do
        if EventValid(e) then
            GUI:RegisterEvent(e, ev, function(_, event, unit)
                if event == "PLAYER_SPECIALIZATION_CHANGED" and unit and unit ~= "player" then return end
                P:QueueSpecCheck("spec")
            end)
        end
    end
    C_Timer.After(3, function() P:MaybeSuggest() end)
end)

GUI:RegisterEvent("PLAYER_LOGOUT", P, function()
    if not GUI.sv then return end
    local r = Rec(GUI.charKey)
    if r then
        r.lastSeen = time()
        local spec = P:GetActiveSpecID()
        if spec then r.lastSpec = spec end
    end
end)

GUI:On("PROFILE_CHANGED", P, function(_, _, name, reason)
    if reason == "spec" and P:NotifyEnabled() then
        local spec = P:GetActiveSpecID()
        local r = Rec(GUI.charKey)
        GUI:Printf("Specialization %s: switched to profile %s%s|r.", spec and SpecName(r and r.specs, spec) or "?", ACCENT, name)
    end
end)
