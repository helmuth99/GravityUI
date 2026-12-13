-------------------------------------------------------------------------------
-- GravityUI - Forever: Surnames
-- WoW Forever characters can carry a surname ("Name Surname"). This feature
-- adds it after the name on the GravityUI frames: player plates, unit frames
-- (player, target, focus, ...), party frames and raid frames - each switchable.
-- The frames ask GUI.Compat.Surname(unit, ctx); this file only fills
-- GUI.surnameCtx and refreshes the names. Needs the game's surname system
-- (RegionalUniqueNamesEnabled), otherwise the tab says so.
-------------------------------------------------------------------------------
local _, GUI = ...
if not GUI.isForever then return end
local FV = GUI:GetModule("Forever")
if not FV then return end

local pcall, next = pcall, next

local SN = FV:RegisterFeature({
    key = "surnames",
    label = "Surnames",
    order = 40,
    desc = "Shows the surname of players after their name on nameplates, unit frames, party / raid frames and the damage meter.",
    keywords = "surname last name family name nameplates unit frames party raid damage meter",
    defaults = {
        enabled = false,
        nameplates = true,
        unitframes = true,
        party = true,
        raid = false,            -- (small frames: off by default)
        damagemeter = true,
        castbars = false,        -- (cast target texts get long: off by default)
    },
    available = function()
        if GUI.Compat.ForeverUniqueNames() then return true end
        return false, "Surnames are not enabled in this game region"
    end,
})

local CONTEXTS = { "nameplates", "unitframes", "party", "raid", "damagemeter", "castbars" }

-- names on every GravityUI frame again (tags + plates)
local function RefreshNames()
    local oUF = GUI.oUF
    if oUF and oUF.objects then
        for _, obj in next, oUF.objects do
            if obj.UpdateTags then pcall(obj.UpdateTags, obj) end
        end
    end
    local NP = GUI:GetModule("Nameplates")
    if NP and NP:IsEnabled() and NP.Refresh then NP:Refresh() end
    local DM = GUI:GetModule("DamageMeter")
    if DM and DM:IsEnabled() and DM.RefreshAll then pcall(DM.RefreshAll, DM) end
end

-------------------------------------------------------------------------------
-- name -> surname of the group (damage meter rows only know names)
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue or function() return false end
local names = {}

local function AddUnit(unit)
    local ok, name, sur = pcall(UnitName, unit)
    if not ok or type(name) ~= "string" or issecretvalue(name) or issecretvalue(sur) then return end
    if (type(sur) ~= "string" or sur == "") and unit == "player" then
        -- your own surname: UnitNameUnmodified (as the character key reads it)
        local fn = rawget(_G, "UnitNameUnmodified")
        if type(fn) == "function" then
            local ok2, _, s2 = pcall(fn, "player")
            if ok2 and not issecretvalue(s2) then sur = s2 end
        end
    end
    if type(sur) == "string" and sur ~= "" then names[name] = sur end
end

local function BuildNames()
    wipe(names)
    AddUnit("player")
    if IsInRaid() then
        for i = 1, 40 do AddUnit("raid" .. i) end
    else
        for i = 1, 4 do AddUnit("party" .. i) end
    end
    GUI.surnameNames = names
end
local namesQueued = false
local function QueueNames()
    if namesQueued then return end
    namesQueued = true
    C_Timer.After(0.5, function()
        namesQueued = false
        if SN.running then BuildNames() end
    end)
end

function SN:Start()
    BuildNames()
    for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "UNIT_NAME_UPDATE" }) do
        GUI:RegisterEvent(ev, self, QueueNames)
    end
end

local function SetContexts(ctx)
    local old = GUI.surnameCtx
    GUI.surnameCtx = ctx
    local changed = (old == nil) ~= (ctx == nil)
    if not changed and old and ctx then
        for _, k in next, CONTEXTS do
            if (old[k] and true or false) ~= (ctx[k] and true or false) then changed = true break end
        end
    end
    if changed then RefreshNames() end
end

function SN:Apply()
    local db = self:DB()
    SetContexts({
        nameplates = db.nameplates and true or false,
        unitframes = db.unitframes and true or false,
        party = db.party and true or false,
        raid = db.raid and true or false,
        damagemeter = db.damagemeter and true or false,
        castbars = db.castbars and true or false,
    })
end

function SN:Stop()
    SetContexts(nil)
    GUI.surnameNames = nil
end

-------------------------------------------------------------------------------
-- Options (page tab)
-------------------------------------------------------------------------------
function SN:Sections(L, O)
    local r = O.Ref(self)
    local S = L:Section("Surnames")
    O.Note(S, "Shows the surname of players after their name (\"Name Surname\") on the GravityUI frames.")
    S:Toggle("Enable Surnames", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    local function on() return r().enabled end

    S = L:Section("Show On")
    S:DependAll(on,
        S:Toggle("Nameplates", O.Get(r, "nameplates"), O.Set(self, r, "nameplates"),
            "Friendly and enemy player nameplates."),
        S:Toggle("Unit frames", O.Get(r, "unitframes"), O.Set(self, r, "unitframes"),
            "Player, target, target of target, focus and the other unit frames with a name text."),
        S:Toggle("Party frames", O.Get(r, "party"), O.Set(self, r, "party"),
            "Party frames: the surname follows the name (after its format and letter limit)."),
        S:Toggle("Raid frames", O.Get(r, "raid"), O.Set(self, r, "raid"),
            "Raid frames: the surname follows the name (raid frames are small: off by default)."),
        S:Toggle("Damage meter", O.Get(r, "damagemeter"), O.Set(self, r, "damagemeter"),
            "Damage meter rows and breakdown: on = players with their surname (you too), off = names only."),
        S:Toggle("Castbar targets", O.Get(r, "castbars"), O.Set(self, r, "castbars"),
            "Target names on castbars (\"Spell > Target\" on unit frames and nameplates, Targeted Spells): on = players with their surname, off = names only."))
    O.Note(S, "Long names are cut by the width of the name text: widen the text or pick a shorter name format where needed.")
end
