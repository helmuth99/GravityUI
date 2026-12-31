-------------------------------------------------------------------------------
-- GravityUI - Profile system
-- Per-specialization profiles, using the profile of another character
-- (share or copy), the first-login suggestion for new characters and the
-- import API for shipped ("community") profiles.
--
-- Stored data (all inside GravityUIDB, account-wide file):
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
--   P:GetCharacters(includeSelf)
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

local MAX_BACKUPS = 5
local ACCENT = "|cff30d1ff"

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

-- WoW Forever has one spec per class: per-spec profiles follow the active
-- talent group (dual spec) there, keyed 1 / 2 (Core/Compat.lua)
function P:GetActiveSpecID()
    if GUI.isForever then return GUI.Compat.ProfileSpecKey() end
    local idx = SpecIndex()
    if not idx then return nil end
    return (SpecInfo(idx))
end

-- specs of the logged-in class; falls back to the list stored last session
function P:GetClassSpecs()
    local out = {}
    if GUI.isForever then return GUI.Compat.ProfileSpecList() end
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
    local name, realm
    if GUI.isForever then
        name, realm = GUI.Compat.CharName()   -- "Name Surname", no realm
        r.realm = nil
    else
        name = Plain(UnitName("player"))
        realm = Plain(GetRealmName())
    end
    local _, classFile, classID = UnitClass("player")
    if name then r.name = name end
    if realm then r.realm = realm end
    if Plain(classFile) then r.class = classFile end
    if tonumber(Plain(classID)) then r.classID = classID end
    local live = {}
    if GUI.isForever then
        live = GUI.Compat.ProfileSpecList()
    else
        local n = tonumber(Plain(SafeCall(GetNumSpecializations))) or 0
        for i = 1, n do
            local id, sname, icon = SpecInfo(i)
            if id then live[#live + 1] = { id = id, name = sname, icon = icon } end
        end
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

-- Bulk cleanup of the list (profiles are kept; a removed character shows up
-- again after its next login). Never this character or the main.
--   "unplayed": no login recorded by this version (carried over from older
--               versions / other addons, or not logged in since)
--   "old"     : not played for `days` days (unplayed ones included)
--   "others"  : everyone else
-- Returns the matching keys, sorted by name.
function P:CleanupCandidates(mode, days)
    local me, main = GUI.charKey, self:GetMain()
    local cutoff = time() - (days or 90) * 86400
    local out = {}
    for key in pairs(GUI.sv.profileKeys) do
        if key ~= me and key ~= main then
            local r = Rec(key)
            local seen = r and tonumber(r.lastSeen) or 0
            if mode == "others" or (mode == "unplayed" and seen == 0) or (mode == "old" and seen < cutoff) then
                out[#out + 1] = key
            end
        end
    end
    table.sort(out)
    return out
end

function P:ForgetCharacters(keys)
    local n = 0
    for _, key in ipairs(keys or {}) do
        if key ~= GUI.charKey and GUI.sv.profileKeys[key] ~= nil then
            GUI.sv.profileKeys[key] = nil
            local c = GUI.sv.char[key]
            if type(c) == "table" then c.profilesys = nil end
            if Opts().main == key then Opts().main = nil end
            n = n + 1
        end
    end
    if n > 0 then GUI:Fire("PROFILE_LIST_CHANGED") end
    return n
end

-- "today" / "yesterday" / "12 days ago" / "5 months ago" / nil (never recorded)
function P:LastPlayedText(key)
    local r = Rec(key)
    local seen = r and tonumber(r.lastSeen) or 0
    if seen <= 0 then return nil end
    local days = math.floor((time() - seen) / 86400)
    if days <= 0 then return "today" end
    if days == 1 then return "yesterday" end
    if days < 60 then return days .. " days ago" end
    if days < 730 then return math.floor(days / 30) .. " months ago" end
    return math.floor(days / 365) .. " years ago"
end

-------------------------------------------------------------------------------
-- Assigning profiles to any character (Characters tab). The logged-in
-- character changes live; other characters pick it up at their next login.
-------------------------------------------------------------------------------
-- Specs of any character: live (this character), stored list, else the class
-- API via the stored classID. Second return: false = unknown until next login.
function P:GetCharSpecs(key)
    if key == GUI.charKey then
        local specs = self:GetClassSpecs()
        return specs, #specs > 0
    end
    local r = Rec(key)
    if r and type(r.specs) == "table" and #r.specs > 0 then return r.specs, true end
    if GUI.isForever then
        local list = GUI.Compat.ProfileSpecList()
        return list, #list > 0
    end
    local out = {}
    local classID = r and tonumber(r.classID)
    if classID and GetSpecializationInfoForClassID then
        local n = (SI and SI.GetNumSpecializationsForClassID and SafeCall(SI.GetNumSpecializationsForClassID, classID))
            or (GetNumSpecializationsForClassID and SafeCall(GetNumSpecializationsForClassID, classID))
        for i = 1, tonumber(Plain(n)) or 0 do
            local id, name, _, icon = SafeCall(GetSpecializationInfoForClassID, classID, i)
            id = tonumber(Plain(id))
            if id then out[#out + 1] = { id = id, name = Plain(name), icon = Plain(icon) } end
        end
    end
    return out, #out > 0
end

function P:IsCharSpecEnabled(key)
    local r = Rec(key)
    return r and r.specEnabled == true or false
end

function P:GetCharSpecProfile(key, specID)
    local r = Rec(key)
    return r and r.specMap[specID] or nil
end

function P:SetCharacterProfile(key, name)
    if not (key and name and GUI:ProfileExists(name)) then return false end
    if key == GUI.charKey then
        GUI:SetProfile(name)
        -- with per-spec profiles the choice also becomes the active spec's profile
        if self:IsSpecEnabled() then
            local spec = self:GetActiveSpecID()
            if spec then self:SetSpecProfile(spec, name) end
        end
        return true
    end
    if not GUI.sv.profileKeys[key] then return false end
    GUI.sv.profileKeys[key] = name
    return true
end

function P:SetCharSpecEnabled(key, on)
    if key == GUI.charKey then return self:SetSpecEnabled(on) end
    local r = Rec(key, true)
    r.specEnabled = on and true or false
    if r.specEnabled then
        local base = GUI.sv.profileKeys[key] or DefaultName()
        for _, s in ipairs((self:GetCharSpecs(key))) do
            if not r.specMap[s.id] then r.specMap[s.id] = base end
        end
    end
end

function P:SetCharSpecProfile(key, specID, name)
    if key == GUI.charKey then return self:SetSpecProfile(specID, name) end
    if not specID or (name and not GUI:ProfileExists(name)) then return end
    Rec(key, true).specMap[specID] = name
end

-- Copy the character's current profile under a new name and assign the copy
-- to that character (with per-spec profiles: to its active / last spec).
function P:CopyProfileForCharacter(key, newName)
    local sv = GUI.sv
    local src = (key == GUI.charKey) and GUI:GetProfileName() or sv.profileKeys[key]
    if not (src and sv.profiles[src]) then return false, "That character has no profile" end
    newName = U.Trim(newName or "")
    if newName == "" then return false, "Enter a name first" end
    if sv.profiles[newName] then return false, "A profile with that name already exists" end
    sv.profiles[newName] = U.DeepCopy(sv.profiles[src])
    sv.profileMeta[newName] = { source = "character", key = key, imported = time() }
    if key ~= GUI.charKey then
        local r = Rec(key)
        if r and r.specEnabled and r.lastSpec then r.specMap[r.lastSpec] = newName end
    end
    self:SetCharacterProfile(key, newName)
    GUI:Fire("PROFILE_LIST_CHANGED")
    return true, newName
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
    if type(GUI.sv.profileBaselines) == "table" then GUI.sv.profileBaselines[name] = nil end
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
    local bl = GUI.sv.profileBaselines
    if type(bl) == "table" then bl[new], bl[old] = bl[old], nil end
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
    local list = GUI.sv.profileBackups
    -- older versions kept more: trimmed on the next read
    if type(list) == "table" then
        for i = #list, MAX_BACKUPS + 1, -1 do list[i] = nil end
    end
    return list
end
P.MAX_BACKUPS = MAX_BACKUPS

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
    local payload, err = str, nil
    if type(str) ~= "table" then payload, err = GUI:DecodeString(str) end
    if not payload then return false, err end
    if payload.kind ~= "profile" then return false, "Not a complete profile" end
    name = U.Trim(name or "")
    if name == "" then name = type(payload.name) == "string" and U.Trim(payload.name) or "" end
    if name == "" then name = "Imported" end
    local sv = GUI.sv
    if sv.profiles[name] and not opts.overwrite then name = self:UniqueName(name) end
    local existed = sv.profiles[name] ~= nil
    if existed and opts.backup ~= false then self:Backup(name, opts.source or "import") end
    self:RememberImport(existed and nil or name, existed and name or nil)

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

-------------------------------------------------------------------------------
-- Partial import: only some parts of a complete profile string
--   P:ImportParts(payload)                 -> { { key, label, present }, ... }
--   P:ImportPartial(str|payload, keys, opts) -> ok, profileName | err
-- Parts: "__look" (theme + colors + frame style) and every module (its section, its on / off
-- state and the positions of its frames). A part missing in the string means
-- "defaults" there (exports strip defaults) and is imported as such.
-------------------------------------------------------------------------------
P.LOOK = "__look"
local LOOK_SECTIONS = { "theme", "colors", "framestyle" }

-- mover key -> module key owning it (unknown movers are never touched)
local MOVER_PREFIX = {
    { "AB_", "actionbars" }, { "Auras_", "auras" }, { "BR_", "buffreminder" }, { "CA_", "combatalerts" },
    { "Castbar_", "unitframes" }, { "UF_", "unitframes" }, { "CDM_", "cooldownmanager" },
    { "RES_", "cooldownmanager" }, { "DM_", "damagemeter" }, { "DP_", "datapanels" }, { "EX_", "extras" },
    { "GT_", "grouptrackers" }, { "MP_", "mythicplus" }, { "PR_", "partyraid" }, { "QoL_", "qol" },
    { "WM_", "worldmarks" }, { "Blizz", "uistyling" }, { "Widget", "uistyling" },
}
local MOVER_EXACT = {
    Bags = "bags", Bank = "bags", Chat = "chat", Minimap = "minimap", MinimapIconCatcher = "minimap",
    QuestTracker = "questtracker", Skyriding = "skyriding", Tooltip = "tooltip", Alerts = "uistyling",
    Toasts = "uistyling", LootRolls = "uistyling", XPRep = "uistyling", EncounterPowerBar = "uistyling",
}
function P.MoverOwner(mk)
    if type(mk) ~= "string" then return nil end
    if MOVER_EXACT[mk] then return MOVER_EXACT[mk] end
    for _, p in ipairs(MOVER_PREFIX) do
        if mk:sub(1, #p[1]) == p[1] then return p[2] end
    end
    return nil
end

function P:ImportParts(payload)
    local data = type(payload) == "table" and type(payload.data) == "table" and payload.data or {}
    local mods = type(data.modules) == "table" and data.modules or {}
    local out = { { key = self.LOOK, label = "Look (theme, colors & global style)",
                    present = data.theme ~= nil or data.colors ~= nil or data.framestyle ~= nil } }
    for _, m in GUI:IterateModules() do
        if m.info.defaults and m:IsSupported() then
            out[#out + 1] = { key = m.key, name = m.name, label = m.info.label,
                              present = data[m.key] ~= nil or mods[m.name] ~= nil }
        end
    end
    return out
end

-- opts.target   "current" (default: into the active profile, backed up first)
--               | "new" (a copy of the active profile plus the parts, activated)
-- opts.name     name of the new profile ("new")
-- opts.source / opts.sourceKey / opts.version   stored in profileMeta ("new")
-- opts.keepMovers / opts.keepEnabled   leave positions / on-off state as they
--               are (single-module strings made before they carried them)
-- keys may also name plain sections ("theme") of single-section strings.
function P:ImportPartial(str, keys, opts)
    opts = opts or {}
    local payload, err = str, nil
    if type(str) ~= "table" then payload, err = GUI:DecodeString(str) end
    if not payload then return false, err end
    if payload.kind ~= "profile" then return false, "Not a complete profile" end
    local want, n = {}, 0
    for _, k in ipairs(keys or {}) do
        if not want[k] then want[k] = true n = n + 1 end
    end
    if n == 0 then return false, "Nothing selected" end

    local src = payload.data
    local srcMods = type(src.modules) == "table" and src.modules or {}
    local srcMovers = type(src.movers) == "table" and src.movers or {}
    local cur = GUI:GetProfileName()
    local data = U.DeepCopy(GUI.sv.profiles[cur] or {})
    data.modules = type(data.modules) == "table" and data.modules or {}
    data.movers = type(data.movers) == "table" and data.movers or {}
    local function Take(section)
        data[section] = src[section] ~= nil and U.DeepCopy(src[section]) or nil   -- nil = defaults
    end
    if want[self.LOOK] then
        for _, s in ipairs(LOOK_SECTIONS) do Take(s) end
    end
    local isModule = {}
    for _, m in GUI:IterateModules() do
        isModule[m.key] = true
        if want[m.key] then
            Take(m.key)
            -- nil = the module's default state
            if not opts.keepEnabled then data.modules[m.name] = srcMods[m.name] end
        end
    end
    for k in pairs(want) do
        if k ~= self.LOOK and not isModule[k] and k ~= "movers" and k ~= "modules" and GUI.defaults.profile[k] then
            Take(k)
        end
    end
    -- frame positions of the chosen modules (missing in the string = default position)
    local mkeys = {}
    if not opts.keepMovers then
        for mk in pairs(data.movers) do mkeys[mk] = true end
        for mk in pairs(srcMovers) do mkeys[mk] = true end
    end
    for mk in pairs(mkeys) do
        local owner = P.MoverOwner(mk)
        if owner and want[owner] then
            data.movers[mk] = srcMovers[mk] ~= nil and U.DeepCopy(srcMovers[mk]) or nil
        end
    end

    -- Frame Style: module sections carry the look they show (or go back to the
    -- global style on "Reset module"); old strings keep the frame style
    if GUI.FrameStyle and GUI.FrameStyle.PrepareImport then
        GUI.FrameStyle:PrepareImport(data, src, want, self.LOOK, opts)
    end

    local name = cur
    self:RememberImport(nil, nil)
    if opts.target == "new" then
        local base = opts.name and U.Trim(opts.name) or ""
        if base == "" then base = cur .. " + " .. ((type(payload.name) == "string" and U.Trim(payload.name) ~= "") and payload.name or "import") end
        name = self:UniqueName(base)
        U.MergeDefaults(data, GUI.defaults.profile)
        GUI.sv.profiles[name] = data
        GUI.sv.profileMeta[name] = { source = opts.source or "string", key = opts.sourceKey, version = opts.version,
                                     imported = time(), addon = payload.addon, partial = true }
        Opts().lastImport.created = name
        GUI:SetProfile(name, "import")
    else
        self:Backup(cur, "before import")
        Opts().lastImport.replaced = cur
        GUI:ReplaceProfile(cur, data, "import")
    end
    GUI:Fire("PROFILE_LIST_CHANGED")
    return true, name
end

-------------------------------------------------------------------------------
-- Single-module / single-section strings (GUI:ExportSection), into the active
-- profile or a new one (a copy of the active profile plus the module)
-- opts.target "current" | "new", opts.name
-------------------------------------------------------------------------------
function P:ImportSection(payload, opts)
    opts = opts or {}
    if type(payload) ~= "table" or payload.kind ~= "module" then return false, "Not a module string" end
    local key = payload.key
    if type(key) ~= "string" or not GUI.defaults.profile[key] then
        return false, "This module does not exist in your GravityUI version"
    end
    local mod = GUI:GetModuleByKey(key)
    local data = { [key] = payload.data, modules = {}, movers = type(payload.movers) == "table" and payload.movers or {} }
    if mod and payload.enabled ~= nil then data.modules[mod.name] = payload.enabled end
    return self:ImportPartial({ kind = "profile", name = payload.name, addon = payload.addon, data = data }, { key }, {
        target = opts.target, name = opts.name, source = opts.source or "string",
        keepMovers = type(payload.movers) ~= "table",          -- strings from before 5.11
        keepEnabled = payload.enabled == nil,
    })
end

-------------------------------------------------------------------------------
-- Undo of the last import (any kind): the profile it overwrote comes back from
-- its backup, a profile it created is removed (backed up first) and the
-- profile active before is active again.
-------------------------------------------------------------------------------
function P:RememberImport(created, replaced)
    Opts().lastImport = { time = time(), prev = GUI:GetProfileName(), created = created, replaced = replaced }
end

-- the last import, while it can still be undone (nil otherwise)
function P:GetLastImport()
    local li = Opts().lastImport
    if type(li) ~= "table" or not li.prev then return nil end
    if not (li.created and GUI.sv.profiles[li.created]) and not li.replaced and li.prev == GUI:GetProfileName() then
        return nil   -- nothing left to undo
    end
    return li
end

function P:UndoLastImport()
    local li = self:GetLastImport()
    if not li then return false, "Nothing to undo" end
    if InCombatLockdown() then return false, "Not possible in combat" end
    local sv = GUI.sv
    if li.replaced then
        local index
        for i, b in ipairs(self:GetBackups() or {}) do
            if b.name == li.replaced and (b.time or 0) >= (li.time or 0) - 2 then index = i break end
        end
        if not index then return false, "The backup of " .. li.replaced .. " is gone (only the last " .. MAX_BACKUPS .. " are kept)" end
        local ok, err = self:RestoreBackup(index)
        if not ok then return false, err end
    end
    if sv.profiles[li.prev] and GUI:GetProfileName() ~= li.prev then GUI:SetProfile(li.prev, "undo") end
    if li.created and sv.profiles[li.created] and li.created ~= GUI:GetProfileName() then
        self:Backup(li.created, "undone import")
        GUI:DeleteProfile(li.created)
    end
    Opts().lastImport = nil
    GUI:Fire("PROFILE_LIST_CHANGED")
    return true, li.prev
end

-------------------------------------------------------------------------------
-- GravityUI Standard: the shipped starting setup (Profiles\standard.lua)
--   "Fresh start" in the setup wizard, and what "Reset module" goes back to.
--   def = { version, retail = "<community key>" | string = "!GUI2!...",
--           forever = "<community key>" | foreverString = "!GUI2!..." }
-- Without a usable string everything falls back to the plain code defaults.
-------------------------------------------------------------------------------
P.standardDef = nil
local standardCache

function P:RegisterStandard(def)
    if type(def) ~= "table" then return end
    self.standardDef = def
    standardCache = nil
end

function P:StandardString()
    local def = self.standardDef
    if type(def) ~= "table" then return nil end
    local str, ref
    if GUI.isForever then
        str, ref = def.foreverString, def.forever
    else
        str, ref = def.string, def.retail
    end
    if (type(str) ~= "string" or not str:find("^%s*!GUI2!")) and type(ref) == "string" then
        local c = self.community[ref]
        str = c and c.string
    end
    if type(str) == "string" and str:find("^%s*!GUI2!") then return str end
    return nil
end

function P:HasStandard()
    return self:StandardString() ~= nil
end

-- decoded once per session
function P:StandardPayload()
    if standardCache ~= nil then return standardCache or nil end
    local str = self:StandardString()
    local payload = str and GUI:DecodeString(str)
    if type(payload) ~= "table" or payload.kind ~= "profile" or type(payload.data) ~= "table" then
        standardCache = false
        return nil
    end
    -- the standard never automates quests (accept / turn in stay off - the
    -- shipped string was made on a profile that had them on); a community
    -- profile keeps what its author set
    local qol = payload.data.qol
    if type(qol) == "table" then qol.questAccept, qol.questTurnIn = nil, nil end
    standardCache = payload
    return payload
end

-- the whole profile = GravityUI Standard (backup first). opts.keepLook: the
-- theme / colors of the profile stay (accent picked in the setup wizard)
function P:ApplyStandard(opts)
    opts = opts or {}
    local payload = self:StandardPayload()
    if not payload then return false, "GravityUI Standard is not available" end
    local cur = GUI:GetProfileName()
    local p = { kind = "profile", name = payload.name, addon = payload.addon, data = U.DeepCopy(payload.data) }
    if opts.keepLook and GUI.sv.profiles[cur] then
        for _, s in ipairs({ "theme", "colors" }) do
            p.data[s] = GUI.sv.profiles[cur][s] ~= nil and U.DeepCopy(GUI.sv.profiles[cur][s]) or nil
        end
    end
    return self:ImportProfileString(cur, p, { overwrite = true, source = "standard",
        version = self.standardDef and self.standardDef.version })
end

-- one module / section back to GravityUI Standard: its settings, its on / off
-- state and its frame positions (backup first, undo like every import)
function P:ResetToStandard(key)
    local payload = self:StandardPayload()
    if not payload then return false, "GravityUI Standard is not available" end
    return self:ImportPartial(payload, { key }, { target = "current", source = "standard" })
end

-------------------------------------------------------------------------------
-- Starting point per profile (Profiles & Sharing): a saved copy of the
-- profile the player is happy with; later the whole profile or single
-- modules go back to it.
-------------------------------------------------------------------------------
local function Baselines()
    GUI.sv.profileBaselines = type(GUI.sv.profileBaselines) == "table" and GUI.sv.profileBaselines or {}
    return GUI.sv.profileBaselines
end

function P:GetBaseline(name)
    local b = Baselines()[name or GUI:GetProfileName()]
    return type(b) == "table" and type(b.data) == "table" and b or nil
end

function P:SaveBaseline(name)
    name = name or GUI:GetProfileName()
    local data = GUI.sv.profiles[name]
    if not data then return false end
    Baselines()[name] = { time = time(), data = U.DeepCopy(data), addon = GUI.version }
    GUI:Fire("PROFILE_LIST_CHANGED")
    return true
end

function P:DeleteBaseline(name)
    Baselines()[name or GUI:GetProfileName()] = nil
    GUI:Fire("PROFILE_LIST_CHANGED")
end

-- key = nil: the whole profile; otherwise one module / section
function P:RestoreBaseline(key)
    local b = self:GetBaseline()
    if not b then return false, "No starting point saved for this profile" end
    if InCombatLockdown() then return false, "Not possible in combat" end
    local cur = GUI:GetProfileName()
    if not key then
        self:Backup(cur, "before starting point")
        self:RememberImport(nil, cur)
        local data = U.DeepCopy(b.data)
        U.MergeDefaults(data, GUI.defaults.profile)
        GUI:ReplaceProfile(cur, data, "import")
        GUI:Fire("PROFILE_LIST_CHANGED")
        return true, cur
    end
    return self:ImportPartial({ kind = "profile", name = cur, addon = b.addon, data = b.data }, { key },
        { target = "current", source = "baseline" })
end

-- Shipped profiles (Profiles\<key>\profile.lua, see Profiles\README.md):
-- def = {
--   key, name, author, version, updated,
--   short = "one line for the card", desc = "long description (detail view)",
--   class = "DEATHKNIGHT", specs = { 250, 252 } (spec IDs), roles = { "TANK", "DAMAGER", "HEALER" },
--   images = { "screen1", "screen2" }  -- files in Profiles\<key>\ (TGA/BLP, no extension needed) or full paths
--   thumb = "screen1" (default: first image), imageAspect = 2 (width / height of the images),
--   addons = { "Details", { name = "Plater", optional = true } },  -- other addons the profile expects
--   resolution = "2560x1440", uiScale = 0.64,
--   clients = { retail = true }   -- game versions it is made for ({ forever = true } for WoW
--                                 -- Forever); without the field: Retail only
--   string = "!GUI2!..."   -- export string; nil/"" = listed, but not importable yet
--   -- optional additional setups (empty / nil = not shown):
--   editMode      = "...",  -- Blizzard Edit Mode layout export string
--   editModeName  = "...",  -- layout name (default: name)
--   bigwigs       = "...",  -- BigWigs profile string (BigWigsAPI.RegisterProfile)
--   bigwigsBosses = "...",  -- BigWigs boss options string (BigWigsAPI.ImportBossOptions)
--   extras = { { title = "Northern Sky Raid Tools", addon = "NorthernSkyRaidTools",
--                string = "...", note = "how to import it there" } },   -- copy-only strings
-- }
P.community = {}
local COMMUNITY_PATH = "Interface\\AddOns\\" .. (GUI.name or "GravityUI") .. "\\Profiles\\"

function P:CommunityPath(key, file)
    if type(file) ~= "string" or file == "" then return nil end
    if file:find("[\\/]") then return file end
    return COMMUNITY_PATH .. key .. "\\" .. file
end

function P:RegisterCommunityProfile(def)
    assert(type(def) == "table" and type(def.key) == "string", "RegisterCommunityProfile: key required")
    def.name = def.name or def.key
    def.roles = type(def.roles) == "table" and def.roles or {}
    def.specs = type(def.specs) == "table" and def.specs or {}
    def.addons = type(def.addons) == "table" and def.addons or {}
    local paths = {}
    for _, f in ipairs(type(def.images) == "table" and def.images or {}) do
        local p = self:CommunityPath(def.key, f)
        if p then paths[#paths + 1] = p end
    end
    def.imagePaths = paths
    def.thumbPath = self:CommunityPath(def.key, def.thumb) or paths[1]
    -- additional setups: keep only non-empty strings
    local function S(v) return (type(v) == "string" and v:find("%S")) and v or nil end
    def.editMode, def.bigwigs, def.bigwigsBosses = S(def.editMode), S(def.bigwigs), S(def.bigwigsBosses)
    local extras = {}
    for _, e in ipairs(type(def.extras) == "table" and def.extras or {}) do
        if type(e) == "table" and S(e.string) then
            e.title = e.title or e.addon or "Addon string"
            extras[#extras + 1] = e
        end
    end
    def.extras = extras
    def.hasAdditional = (def.editMode or def.bigwigs or def.bigwigsBosses or #extras > 0) and true or false
    -- game versions: strings / Edit Mode layouts of one client do not fit the other
    if type(def.clients) ~= "table" or next(def.clients) == nil then def.clients = { retail = true } end
    if GUI.ClientSupports then
        def.supported = GUI:ClientSupports({ clients = def.clients })
    else
        def.supported = def.clients[GUI.isForever and "forever" or "retail"] == true
    end
    def.clientLabel = def.clients.retail and "Retail" or (def.clients.forever and "WoW Forever") or "other game version"
    self.community[def.key] = def
end

-- Profiles for this game version (includeOther = also the other versions).
function P:GetCommunityProfiles(includeOther)
    local out = {}
    for _, def in pairs(self.community) do
        if includeOther or def.supported then out[#out + 1] = def end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

function P:HasCommunityProfiles()
    for _, def in pairs(self.community) do
        if def.supported then return true end
    end
    return false
end

function P:HasOtherClientProfiles()
    for _, def in pairs(self.community) do
        if not def.supported then return true end
    end
    return false
end

function P:IsCommunityAvailable(def)
    if type(def) == "string" then def = self.community[def] end
    return type(def) == "table" and def.supported ~= false and type(def.string) == "string"
        and def.string:find("^%s*!GUI2!") ~= nil
end

-- Import a shipped profile, always as a NEW profile (never overwrites).
-- opts.name      profile name (default: the profile's name, made unique)
-- opts.activate  switch to it right away (default true; ignored with opts.spec)
-- opts.spec      assign it to this specialization (enables per-spec profiles;
--                it becomes active only when that spec is the active one)
-- Before switching, the active profile is backed up.
function P:ImportCommunityProfile(key, opts)
    local def = self.community[key]
    if not def then return false, "Unknown community profile" end
    if def.supported == false then return false, "This profile is made for " .. def.clientLabel end
    if not self:IsCommunityAvailable(def) then return false, "This profile is not available yet" end
    -- everything into the active profile (opts.target "current", backed up first)
    if type(opts) == "table" and opts.target == "current" and type(opts.parts) ~= "table" then
        return self:ImportProfileString(GUI:GetProfileName(), def.string, { overwrite = true,
            source = "community", sourceKey = key, version = def.version })
    end
    -- only some modules (opts.parts, opts.target "current" | "new", opts.name)
    if type(opts) == "table" and type(opts.parts) == "table" then
        return self:ImportPartial(def.string, opts.parts, { target = opts.target, name = opts.name,
            source = "community", sourceKey = key, version = def.version })
    end
    local o = {}
    for k, v in pairs(opts or {}) do o[k] = v end
    o.source, o.sourceKey, o.version = "community", key, def.version
    o.overwrite = false
    local spec = tonumber(o.spec)
    local prev = GUI:GetProfileName()
    if spec then o.activate = false end
    if o.activate ~= false then self:Backup(prev, "before community import") end
    local ok, res = self:ImportProfileString(o.name or def.name, def.string, o)
    if ok and spec then
        local r = MyRec()
        if not r.specEnabled then
            r.specEnabled = true
            for _, s in ipairs(self:GetClassSpecs()) do
                if not r.specMap[s.id] then r.specMap[s.id] = prev end
            end
        end
        r.specMap[spec] = res
        self:CheckSpec("assign")
    end
    return ok, res
end

-------------------------------------------------------------------------------
-- Additional setups of shipped profiles
--
-- Blizzard Edit Mode: there is no taint-free way to add a layout while playing.
-- C_EditMode.SaveLayouts / SetActiveLayout are not protected, but the layout
-- update they trigger runs Blizzard's Edit Mode code (it moves protected
-- frames such as the action bars) inside our call. So the import writes a new
-- ACCOUNT layout through the low-level API (never through EditModeManagerFrame
-- methods, never into its tables), only out of combat, and the caller reloads
-- the UI right away - after the reload Blizzard loads and reconciles the
-- layout itself, clean. Copying the string for Blizzard's own import dialog
-- (Edit Mode > Layouts > Import) is always offered as well.
-------------------------------------------------------------------------------
function P:CanImportEditMode()
    local E = C_EditMode
    if not (E and E.ConvertStringToLayoutInfo and E.GetLayouts and E.SaveLayouts and E.SetActiveLayout) then
        return false, "The Edit Mode API is not available"
    end
    if InCombatLockdown() then return false, "Not possible in combat" end
    local presets = EditModePresetLayoutManager
    if not (presets and presets.GetCopyOfPresetLayouts) then return false, "Edit Mode is not loaded yet" end
    local mgr = EditModeManagerFrame
    if not (mgr and mgr.accountSettings) then return false, "Edit Mode is not ready yet - try again in a moment" end
    return true
end

-- Adds the layout as a new account layout (free name, never overwrites).
-- Returns true, layoutName. The caller must ReloadUI() right after success.
function P:ImportEditModeLayout(str, layoutName, activate)
    local can, why = self:CanImportEditMode()
    if not can then return false, why end
    local E = C_EditMode
    local okC, info = pcall(E.ConvertStringToLayoutInfo, str)
    if not (okC and type(info) == "table") then return false, "This Edit Mode string is invalid or from another game version" end
    local okL, saved = pcall(E.GetLayouts)
    if not (okL and type(saved) == "table" and type(saved.layouts) == "table") then return false, "Could not read your Edit Mode layouts" end
    local okP, presets = pcall(EditModePresetLayoutManager.GetCopyOfPresetLayouts, EditModePresetLayoutManager)
    if not (okP and type(presets) == "table") then return false, "Could not read the preset layouts" end

    local LT = Enum.EditModeLayoutType
    local used, accounts = {}, 0
    for _, l in ipairs(saved.layouts) do
        if l.layoutName then used[l.layoutName] = true end
        if l.layoutType == LT.Account then accounts = accounts + 1 end
    end
    local max = Constants and Constants.EditModeConsts and Constants.EditModeConsts.EditModeMaxLayoutsPerType
    if max and accounts >= max then
        return false, ("You already have %d account layouts (maximum) - delete one in Edit Mode first"):format(max)
    end
    local base = U.Trim(layoutName or "")
    if base == "" or (E.IsValidLayoutName and not E.IsValidLayoutName(base)) then base = "GravityUI" end
    local name, i = base, 2
    while used[name] do name = base .. " " .. i i = i + 1 end

    info.layoutType = LT.Account
    info.layoutName = name
    -- same order as the game: presets, account layouts, character layouts
    local layouts = {}
    for _, l in ipairs(presets) do layouts[#layouts + 1] = l end
    local presetCount = #layouts
    for _, l in ipairs(saved.layouts) do layouts[#layouts + 1] = l end
    local slot = #layouts + 1
    for idx = presetCount + 1, #layouts do
        if layouts[idx].layoutType == LT.Character then slot = idx break end
    end
    table.insert(layouts, slot, info)
    local active = tonumber(saved.activeLayout) or 1
    if activate then
        active = slot
    elseif active >= slot then
        active = active + 1
    end
    local okS, err = pcall(E.SaveLayouts, { layouts = layouts, activeLayout = active })
    if not okS then return false, "Saving the layout failed: " .. tostring(err) end
    if activate then pcall(E.SetActiveLayout, slot) end
    return true, name
end

-- BigWigs: its official API shows BigWigs' own confirmation dialog.
function P:BigWigsAvailable()
    local api = rawget(_G, "BigWigsAPI")
    return type(api) == "table" and type(api.RegisterProfile) == "function"
end

-- kind "profile" (RegisterProfile) or "bosses" (ImportBossOptions);
-- callback(accepted) is called by BigWigs when the user decided.
function P:ImportBigWigs(str, profileName, kind, callback)
    if not self:BigWigsAvailable() then return false, "BigWigs is not loaded" end
    if InCombatLockdown() then return false, "Not possible in combat" end
    local api = rawget(_G, "BigWigsAPI")
    local ok, err
    if kind == "bosses" then
        ok, err = pcall(api.ImportBossOptions, "GravityUI", str, callback)
    else
        local n = U.Trim(profileName or "")
        if #n < 2 then n = nil elseif #n > 50 then n = n:sub(1, 50) end
        ok, err = pcall(api.RegisterProfile, "GravityUI", str, n, callback)
    end
    if not ok then
        -- strip "File.lua:123: " prefixes of the error message
        local msg, n = tostring(err), 1
        while n > 0 do msg, n = msg:gsub("^[^%s]-:%d+: ", "") end
        return false, msg
    end
    return true
end

-------------------------------------------------------------------------------
-- First login of a new character: suggestion window
-------------------------------------------------------------------------------
local popup

local function BuildPopup()
    local W = GUI.Widgets
    local f = W:Window("GravityUIProfileSuggest", 470, 220, "Profile for this character")
    f:SetFrameStrata("DIALOG")
    f:ClearAllPoints()
    f:SetPoint("CENTER", 0, 120)

    local text = W:Label(f, "", 13, "text", 430)
    text:SetPoint("TOPLEFT", 20, -60)
    f.textFrame = text

    local hint = W:Label(f, "", 11, "textDim", 430)
    hint:SetPoint("TOPLEFT", 20, -128)
    f.hint = hint

    local function Answer(mode)
        f.answered = true
        local key = f.source
        f:Hide()
        if mode and key then
            -- "use" = assign the same profile (+ spec assignments of the same class)
            local ok, res = P:UseCharacterProfile(key, mode == "use" and "share" or "copy", { specs = true })
            if ok then
                GUI:Printf("This character now uses %s %s%s|r.", mode == "use" and "the profile" or "its own copy", ACCENT, res)
            else
                GUI:Print("|cffff5555Could not apply the profile:|r", res)
            end
        end
    end
    f.use = W:Button(f, "Use profile", 150, nil, function() Answer("use") end, "primary")
    f.use:SetPoint("BOTTOMLEFT", 20, 18)
    f.copy = W:Button(f, "Copy it as own profile", 160, nil, function() Answer("copy") end)
    f.copy:SetPoint("LEFT", f.use, "RIGHT", 10, 0)
    local no = W:Button(f, "No, keep default", 120, nil, function() Answer(nil) end)
    no:SetPoint("LEFT", f.copy, "RIGHT", 10, 0)

    f:HookScript("OnHide", function()
        local r = MyRec()
        r.suggest = nil
        if not f.answered then
            GUI:Print("You can assign profiles to your characters any time: Options > Profiles & Sharing > Characters.")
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
    popup.textFrame.text:SetText(("First login of %s with GravityUI.\n\nUse the profile of %s (%s%s|r)?")
        :format(self:CharLabel(GUI.charKey), e.label, ACCENT, e.profile))
    local hint = "Use: this character gets the same profile - changes apply to both.\n"
        .. "Copy: an independent copy just for this character."
    if e.sameClass and e.specEnabled then hint = hint .. "\nIts specialization profiles are taken over as well." end
    popup.hint.text:SetText(hint)
    local label = ("Use %s's profile"):format(e.name)
    popup.use.text:SetText(label)
    popup.use:SetWidth(math.max(150, math.ceil(popup.use.text:GetUnboundedStringWidth() + 28)))
    -- 20 + use + 10 + copy 160 + 10 + no 120 + 20
    popup:SetWidth(math.max(470, popup.use:GetWidth() + 340))
    popup:Show()
end

function P:MaybeSuggest()
    local r = MyRec()
    if not r.suggest then return end
    if Opts().suggest == false then r.suggest = nil return end
    -- the first-start window of a fresh install has priority
    local g = GUI.sv and GUI.sv.global
    if g and g.setupDone ~= true then return end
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
    if reason ~= "spec" then
        -- any manual switch (dropdown, slash command, import, ...) while per-spec
        -- profiles are on becomes the profile of the active spec, so the next
        -- spec check does not switch straight back
        local r = Rec(GUI.charKey)
        local spec = r and r.specEnabled and P:GetActiveSpecID()
        if spec and name and GUI:ProfileExists(name) then r.specMap[spec] = name end
        return
    end
    if reason == "spec" and P:NotifyEnabled() then
        local spec = P:GetActiveSpecID()
        local r = Rec(GUI.charKey)
        GUI:Printf("Specialization %s: switched to profile %s%s|r.", spec and SpecName(r and r.specs, spec) or "?", ACCENT, name)
    end
end)
