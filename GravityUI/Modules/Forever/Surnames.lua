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
    desc = "Shows the surname of players after their name on nameplates, unit frames, party and raid frames.",
    keywords = "surname last name family name nameplates unit frames party raid",
    defaults = {
        enabled = false,
        nameplates = true,
        unitframes = true,
        party = true,
        raid = false,            -- (small frames: off by default)
    },
    available = function()
        if GUI.Compat.ForeverUniqueNames() then return true end
        return false, "Surnames are not enabled in this game region"
    end,
})

local CONTEXTS = { "nameplates", "unitframes", "party", "raid" }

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
    })
end

function SN:Stop()
    SetContexts(nil)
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
            "Raid frames: the surname follows the name (raid frames are small: off by default)."))
    O.Note(S, "Long names are cut by the width of the name text: widen the text or pick a shorter name format where needed.")
end
