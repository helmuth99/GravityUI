-------------------------------------------------------------------------------
-- GravityUI v2 - Mythic+: Kick Tracker data
-- Interrupt spells, cooldowns and modifiers (patch 12.x), and the rules for
-- which interrupt a group member has (class / spec / talents / demon).
-------------------------------------------------------------------------------
local _, GUI = ...
local MP = GUI:GetModule("MythicPlus")
if not MP then return end

local KD = {}
MP.KD = KD

-- cd = base cooldown in seconds
-- main     = the class / spec interrupt
-- specs    = only these specializations have it
-- talent   = it is a talent node (missing from a read tree = no interrupt)
-- extra    = an additional interrupt (own casts only, never assigned)
-- pet      = cast by the warlock's demon
-- mods     = { talent | spec, flat (s) | pct (%), landed = only after a successful interrupt }
KD.SPELLS = {
    [1766]   = { class = "ROGUE",       cd = 15, main = true },                                  -- Kick
    [2139]   = { class = "MAGE",        cd = 25, main = true, mods = { { talent = 382297, flat = -5 } } },   -- Counterspell (Quick Witted)
    [6552]   = { class = "WARRIOR",     cd = 15, main = true, mods = { { talent = 391271, pct = -10 } } },   -- Pummel (Honed Reflexes)
    [386071] = { class = "WARRIOR",     cd = 90, specs = { [73] = true }, talent = true, extra = true },     -- Disrupting Shout
    [15487]  = { class = "PRIEST",      cd = 30, specs = { [258] = true }, main = true },                    -- Silence
    [19647]  = { class = "WARLOCK",     cd = 24, pet = true, main = true },                                  -- Spell Lock (Felhunter)
    [89766]  = { class = "WARLOCK",     cd = 30, pet = true },                                               -- Axe Toss (Felguard)
    [132409] = { class = "WARLOCK",     cd = 24 },                                                           -- Spell Lock (Grimoire of Sacrifice)
    [47528]  = { class = "DEATHKNIGHT", cd = 15, main = true, talent = true, mods = { { talent = 378848, flat = -3, landed = true } } }, -- Mind Freeze (Coldthirst)
    [57994]  = { class = "SHAMAN",      cd = 12, main = true, talent = true, mods = { { spec = 264, flat = 18 } } },  -- Wind Shear (Restoration)
    [78675]  = { class = "DRUID",       cd = 60, specs = { [102] = true }, talent = true, mods = { { talent = 202918, flat = -15, landed = true } } }, -- Solar Beam (Light of the Sun)
    [106839] = { class = "DRUID",       cd = 15, specs = { [103] = true, [104] = true }, main = true, talent = true }, -- Skull Bash
    [96231]  = { class = "PALADIN",     cd = 15, specs = { [66] = true, [70] = true }, main = true, talent = true },   -- Rebuke
    [116705] = { class = "MONK",        cd = 15, specs = { [268] = true, [269] = true }, main = true, talent = true }, -- Spear Hand Strike
    [147362] = { class = "HUNTER",      cd = 24, specs = { [253] = true, [254] = true }, main = true, talent = true }, -- Counter Shot
    [187707] = { class = "HUNTER",      cd = 15, specs = { [255] = true }, talent = true },                  -- Muzzle
    [183752] = { class = "DEMONHUNTER", cd = 15, main = true },                                              -- Disrupt
    [351338] = { class = "EVOKER",      cd = 20, specs = { [1467] = true, [1473] = true }, main = true, talent = true }, -- Quell
}

-- casts that stand for an interrupt (demon commands, NPC variants)
KD.ALIAS = {
    [119910] = 19647,   -- Command Demon: Spell Lock
    [119898] = 19647,   -- Command Demon
    [171138] = 19647,   -- Grimoire: Felhunter
    [119914] = 89766,   -- Command Demon: Axe Toss
    [420090] = 96231,   -- Rebuke (follower variant)
}

-- talents that matter (read via inspect / IsPlayerSpell)
KD.WATCHED = { [108503] = true }   -- Grimoire of Sacrifice
for id, s in pairs(KD.SPELLS) do
    if s.talent then KD.WATCHED[id] = true end
    for _, m in ipairs(s.mods or {}) do
        if m.talent then KD.WATCHED[m.talent] = true end
    end
end

-- healer specs (no interrupt except Restoration Shaman)
KD.HEALER_SPEC = { DRUID = 105, EVOKER = 1468, MONK = 270, PALADIN = 65, PRIEST = 257, SHAMAN = 264 }

-- spec implied by the group role when the spec itself is unknown (only
-- where that decides the interrupt)
KD.ROLE_SPEC = {
    DRUID   = { TANK = 104 },
    PALADIN = { TANK = 66, DAMAGER = 70 },
    MONK    = { TANK = 268, DAMAGER = 269 },
    PRIEST  = { DAMAGER = 258 },
    EVOKER  = { DAMAGER = 1467 },
    WARRIOR = { TANK = 73 },
}

-- demon npc ids
KD.DEMON = { [417] = "felhunter", [17252] = "felguard", [58965] = "felguard", [110397] = "felguard" }

function KD.Resolve(id)
    if not id then return nil end
    if KD.SPELLS[id] then return id end
    return KD.ALIAS[id]
end

function KD.Icon(id)
    if not id then return 134400 end
    local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
    return tex or 134400
end

-- interrupt of a member; nil = unknown yet, false = none
--   talents = set of watched talent ids, nil = not read
function KD.Choose(class, specID, talents, demon, role)
    if not class then return nil end
    if not specID and role == "HEALER" then specID = KD.HEALER_SPEC[class] end
    if not specID and role and KD.ROLE_SPEC[class] then specID = KD.ROLE_SPEC[class][role] end
    if class == "WARLOCK" then
        if demon == "felhunter" then return 19647 end
        if demon == "felguard" then return 89766 end
        if talents and talents[108503] then return 132409 end
        if specID == 266 then return 89766 end
        return 19647
    end
    local best, other, needSpec = nil, nil, false
    for id, s in pairs(KD.SPELLS) do
        if s.class == class and not s.extra then
            if s.specs and not specID then
                needSpec = true
            elseif not s.specs or s.specs[specID] then
                if not (s.talent and talents and not talents[id]) then
                    if s.main then best = id else other = other or id end
                end
            end
        end
    end
    local pick = best or other
    if pick then return pick end
    if needSpec then return nil end
    return false
end

-- cooldowns for a member: cd (always), landed (after a successful kick),
-- minCd (shortest possible, every watched talent assumed - used only to
-- rule members out while talents are unknown)
function KD.Cooldowns(id, specID, talents)
    local s = KD.SPELLS[id]
    if not s then return nil end
    local function Calc(assumeAll, withLanded)
        local pct, flat = 0, 0
        for _, m in ipairs(s.mods or {}) do
            local has
            if m.spec then has = (specID == m.spec)
            elseif m.talent then has = assumeAll or (talents and talents[m.talent]) end
            if has and (withLanded or not m.landed) then
                pct = pct + (m.pct or 0)
                flat = flat + (m.flat or 0)
            end
        end
        local v = s.cd * (1 + pct / 100) + flat
        return math.max(0.5, math.floor(v * 100 + 0.5) / 100)
    end
    local cd = Calc(false, false)
    local landed = Calc(false, true)
    local minCd = talents and landed or Calc(true, true)
    return cd, landed, minCd
end

-- npc id from a pet GUID ("Pet-0-0000-0000-0000-417-0000000000")
function KD.NpcID(guid)
    if type(guid) ~= "string" or MP.Secret(guid) then return nil end
    local id = select(6, strsplit("-", guid))
    return tonumber(id)
end
