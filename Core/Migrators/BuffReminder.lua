-------------------------------------------------------------------------------
-- GravityUI v2 - Migration: Buff Reminder
-- (profile key buffreminder, movers BR_Reminders / BR_ReadyCheck / BR_RaidStatus)
--
-- Sources:
--   * legacy_eui: the external suite's buff reminder module, section
--     "Auras, Buffs & Consumables" only (its talent reminders and loadout
--     manager have no counterpart). The source stores only values that
--     differ from its defaults: the source defaults are merged in first.
--   * v1: GravityUI v1 "Consumables Tracker" (profile.screenindicators.
--     consumables): ready check frame + raid status window. v1 owns these
--     two features, so its values win there (merge rule in Core/Migration.lua);
--     the reminder bar comes from legacy_eui alone (v1 had none).
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

local SRC = "EllesmereUIAuraBuffReminders"

local function Defaults() return GUI.defaults.profile.buffreminder end

-- source defaults of every key read here
local SRC_DEF = {
    display = {
        iconShape = "none", remindersEnabled = true, glowType = 0, scale = 1, xOffset = 0, yOffset = 200,
        showText = true, showTooltips = true, textColor = { r = 1, g = 1, b = 1 }, textSize = 12, textXOffset = 0,
        textYOffset = -5, textAnchor = "BOTTOM", showCount = true, countSize = 16, countXOffset = 0, countYOffset = 0,
        iconSpacing = 14, growDirection = "CENTER", opacity = 1, frameStrata = "MEDIUM", cursorAttach = false,
        cursorAttachCombatOnly = false, borderTexture = "solid", borderSize = 1, borderR = 0, borderG = 0, borderB = 0,
        borderA = 1, showUnder = 5, showUnderMPlus = 40,
    },
    raidBuffs = {
        enabled = { motw = true, bshout = true, fort = true, ai = true, bronze = true, sky = true },
        whereToShow = { open_world = false },
        showWhen = { othersMissing = true, iAmMissing = false },
        requestOnClick = true, requestCustom = false,
    },
    auras = {
        enabled = { moonkin_form = false, symbiotic = true, battle_stance = true, def_stance = true, berserk_stance = true,
                    shadowform = true, devo_aura = true, bol = true, bof = true, som = true, blistering_scales = true,
                    bestow_weyrnstone = true, timelessness = true, soulstone = false },
        whereToShow = {},
    },
    consumables = {
        showWithoutItem = true,
        enabled = { deadly = true, instant = true, wound = true, amplifying = true, crippling = true, numbing = true,
                    atrophic = true, rite_adj = true, rite_sanc = true, flametongue = true, windfury = true,
                    earthliving = true, tidecaller = true, tstrike = true, es_ally = false, augment_rune = true,
                    weapon_enchant = true, inky_black = true, flask = true, food = true },
        whereToShow = { open_world = false },
        specialsWhereToShow = {}, warlockWhereToShow = {},
        wrongPetAllowed = { felguard = true },
        preferredFlask = "last_used", preferredFood = "last_used", preferredWeaponEnchant = "last_used",
        inkyBlackZones = "",
    },
}

-- source keys "nil = on"
local NIL_ON = { healthstone = true, coaches_whistle = true, runeforge = true, pet = true, pet_passive = true,
                 wrong_pet = true, es_orbit = true, ls_ws_orbit = true, shield_basic = true }

local SHAPE = { none = "none", cropped = "cropped", circle = "circle", square = "square", csquare = "square" }
local GLOW = { [0] = "none", [1] = "button", [2] = "pixel", [3] = "autocast", [4] = "pixel", [5] = "proc", [6] = "button" }
local GROW = { CENTER = "CENTER", LEFT = "LEFT", RIGHT = "RIGHT" }
local ANCHOR = { BOTTOM = true, TOP = true, CENTER = true, LEFT = true, RIGHT = true }
local STRATA = { BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true, DIALOG = true, FULLSCREEN = true,
                 FULLSCREEN_DIALOG = "FULLSCREEN", TOOLTIP = true }
-- the source's own sound catalogue -> our sounds of the same name
local SOUND = { airhorn = "Gravity: AirHorn", banana = "Gravity: BananaPeelSlip", bikehorn = "Gravity: BikeHorn",
                boxing = "Gravity: BoxingArenaSound", catmeow2 = "Gravity: CatMeow2", bite = "Gravity: BITE",
                water = "Gravity: WaterDrop", wilhelm = "Gravity: Wilhelm", siren = "Gravity: WarningSiren" }

-- source food keys -> item IDs (base, then "hearty_" + base in the same order)
local FOOD_BASE = {
    { "royal_roast", 242275, 242747 }, { "impossibly_royal_roast", 255847, 268679 }, { "flora_frenzy", 255848, 268680 },
    { "champions_bento", 242274, 242746 }, { "warped_wise_wings", 242285, 242757 }, { "void_kissed_fish_rolls", 242284, 242756 },
    { "sun_seared_lumifin", 242283, 242755 }, { "null_and_void_plate", 242282, 242754 }, { "glitter_skewers", 242281, 242753 },
    { "fel_kissed_filet", 242286, 242758 }, { "buttered_root_crab", 242280, 242752 }, { "arcano_cutlets", 242287, 242759 },
    { "tasty_smoked_tetra", 242278, 242750 }, { "crimson_calamari", 242277, 242749 }, { "braised_blood_hunter", 242276, 242748 },
    { "harandar_celebration", 255846, 266996 }, { "silvermoon_parade", 255845, 266985 }, { "queldorei_medley", 242272, 242744 },
    { "blooming_feast", 242273, 242745 }, { "sunwell_delight", 242293, 242765 }, { "hearthflame_supper", 242295, 242767 },
    { "fried_bloomtail", 242291, 242763 }, { "felberry_figs", 242294, 242766 }, { "eversong_pudding", 242292, 242764 },
    { "bloodthistle_wrapped_cutlets", 242296, 242768 }, { "wise_tails", 242290, 242762 }, { "twilight_anglers_medley", 242288, 242760 },
    { "spellfire_filet", 242289, 242761 }, { "spiced_biscuits", 242304, 242771 }, { "silvermoon_standard", 242305, 242772 },
    { "quick_sandwich", 242307, 242774 }, { "portable_snack", 242308, 242775 }, { "mana_infused_stew", 242303, 242770 },
    { "foragers_medley", 242306, 242773 }, { "farstrider_rations", 242309, 242776 }, { "bloom_skewers", 242302, 242769 },
    { "feast_of_knowledge", 275266, 275269 },
}
local FOOD_ID = {}
for _, f in ipairs(FOOD_BASE) do
    FOOD_ID[f[1]] = f[2]
    FOOD_ID["hearty_" .. f[1]] = f[3]
end

local FLASK_KEYS = { blood_knights = true, magisters = true, shattered_sun = true, thalassian_resistance = true, thalassian_horror = true }
local WEAPON_KEYS = { thalassian_phoenix_oil = true, smugglers_enchanted_edge = true, oil_of_dawn = true,
                      refulgent_weightstone = true, refulgent_whetstone = true, laced_zoomshots = true, weighted_boomshots = true }

local function Merged(src, key)
    local t = U.DeepCopy(type(src[key]) == "table" and src[key] or {})
    U.MergeDefaults(t, SRC_DEF[key] or {})
    return t
end

local function Int(v, fallback) v = H.Num(v) return v and U.Round(v) or fallback end
local function Rgba(c, fallback) return H.Color(c, true) or fallback end

-- sparse "false = hidden" table of the source -> our full bucket table
local function WhereFrom(t)
    local out = {}
    for _, b in ipairs({ "open_world", "raid_mythic", "raid_heroic", "raid_normal_lfr", "dungeon_mythic", "dungeon_nonmythic",
                         "timewalking", "delve", "lair", "scenario", "in_combat" }) do
        out[b] = not (type(t) == "table" and t[b] == false)
    end
    return out
end

local function SoundFrom(v)
    if type(v) ~= "string" or v == "" or v == "none" then return "None" end
    return SOUND[v] or H.Media(v) or "None"
end

-------------------------------------------------------------------------------
-- legacy_eui
-------------------------------------------------------------------------------
local function FromEUI(eui, out, ctx)
    local src = eui:Module(SRC)
    if type(src) ~= "table" then return end
    local br = H.Section(out, "buffreminder")
    local d = Merged(src, "display")
    local rb = Merged(src, "raidBuffs")
    local au = Merged(src, "auras")
    local co = Merged(src, "consumables")
    local themeFont = out.theme and out.theme.font

    -- behaviour
    br.reminders = {
        enabled = d.remindersEnabled ~= false,
        showUnder = Int(H.Clamp(d.showUnder, 0, 60), 5),
        showUnderPreKey = Int(H.Clamp(d.showUnderMPlus, 0, 60), 40),
        tooltips = d.showTooltips ~= false,
        cursor = d.cursorAttach and true or false,
        cursorCombatOnly = d.cursorAttachCombatOnly and true or false,
    }
    ctx:Mapped("buffreminder", "display.remindersEnabled/showUnder/showUnderMPlus/showTooltips/cursorAttach*",
        "buffreminder.reminders")

    -- display
    local scale = H.Num(d.scale, 1)
    if scale < 0.5 or scale > 3 then scale = 1 end
    local disp = {
        size = U.Round(40 * scale),
        shape = SHAPE[d.iconShape] or "square",
        grow = GROW[d.growDirection] or "CENTER",
        spacing = Int(H.Clamp(d.iconSpacing, 0, 50), 8),
        alpha = H.Clamp(H.Num(d.opacity, 1), 0, 1),
    }
    if not SHAPE[d.iconShape] then ctx:Unmapped("buffreminder", "display.iconShape=" .. tostring(d.iconShape), "shape not available, using square") end
    if H.Num(d.iconZoom) then disp.zoom = H.Clamp(d.iconZoom, 0, 0.2) end
    if H.Num(d.iconCropPercent) then disp.crop = Int(H.Clamp(d.iconCropPercent, 5, 40)) end
    local strata = STRATA[d.frameStrata]
    disp.strata = (strata == true and d.frameStrata) or (type(strata) == "string" and strata) or "MEDIUM"
    local style = (d.borderTexture == "shadow") and "shadow" or "pixel"
    if d.borderTexture ~= "solid" and d.borderTexture ~= "shadow" then
        ctx:Unmapped("buffreminder", "display.borderTexture=" .. tostring(d.borderTexture), "texture borders not available, pixel border used")
    end
    local bsize = H.Num(d.borderSizePx) or H.Num(d.borderSize, 1)
    if bsize <= 0 then style = "none" end
    disp.border = { style = style, size = Int(H.Clamp(bsize, 0, 6), 1),
                    color = { H.Num(d.borderR, 0), H.Num(d.borderG, 0), H.Num(d.borderB, 0), H.Num(d.borderA, 1) } }
    local nameFont = H.Font(d.nameFont or d.textFont)
    disp.name = {
        show = d.showText ~= false,
        size = Int(H.Clamp(d.textSize, 6, 32), 12),
        color = Rgba(d.textColor, { 1, 1, 1, 1 }),
        anchor = ANCHOR[d.textAnchor] and d.textAnchor or "BOTTOM",
        x = Int(d.textXOffset, 0), y = Int(d.textYOffset, -5),
        font = (nameFont and nameFont ~= themeFont) and nameFont or "",
    }
    local countFont = H.Font(d.countFont)
    disp.count = {
        show = d.showCount ~= false,
        size = Int(H.Clamp(d.countSize, 6, 32), 14),
        x = Int(d.countXOffset, 0), y = Int(d.countYOffset, 0),
        font = (countFont and countFont ~= themeFont) and countFont or "",
    }
    local gmode = d.glowColorMode
    if gmode ~= "custom" and gmode ~= "class" then gmode = "default" end
    disp.glow = { type = GLOW[H.Num(d.glowType, 0)] or "none", colorMode = gmode,
                  color = Rgba(d.glowColor, { 1, 0.79, 0.14, 1 }) }
    br.display = disp
    ctx:Mapped("buffreminder", "display (scale, shape, grow, spacing, strata, opacity, border, name, count, glow)",
        "buffreminder.display")

    -- raid buffs
    br.raidbuffs = {
        enabled = {},
        othersMissing = rb.showWhen.othersMissing ~= false,
        iAmMissing = rb.showWhen.iAmMissing and true or false,
        request = rb.requestOnClick ~= false,
        requestText = (rb.requestCustom and type(rb.requestText) == "string") and rb.requestText:sub(1, 200) or "",
    }
    for k in pairs(Defaults().raidbuffs.enabled) do br.raidbuffs.enabled[k] = rb.enabled[k] ~= false end
    ctx:Mapped("buffreminder", "raidBuffs.enabled/showWhen/requestOnClick/requestText", "buffreminder.raidbuffs")
    if rb.enabled.hmark ~= nil then ctx:Unmapped("buffreminder", "raidBuffs.enabled.hmark", "Hunter's Mark is not reminded") end

    -- class auras
    br.auras = { enabled = {} }
    for k, v in pairs(Defaults().auras.enabled) do
        local s = au.enabled[k]
        if s == nil then s = v end
        br.auras.enabled[k] = s and true or false
    end
    ctx:Mapped("buffreminder", "auras.enabled", "buffreminder.auras.enabled")

    -- consumables / class extras
    br.consumables = { enabled = {} }
    br.specials = { enabled = {}, demons = {} }
    for k, def in pairs(Defaults().consumables.enabled) do
        local v = co.enabled[k]
        if v == nil then
            if NIL_ON[k] then v = true else v = def end
        end
        br.consumables.enabled[k] = v and true or false
    end
    for k, def in pairs(Defaults().specials.enabled) do
        local v = co.enabled[k]
        if v == nil then
            if NIL_ON[k] then v = true else v = def end
        end
        br.specials.enabled[k] = v and true or false
    end
    local allowed = type(co.wrongPetAllowed) == "table" and co.wrongPetAllowed or {}
    for k in pairs(Defaults().specials.demons) do br.specials.demons[k] = allowed[k] and true or false end
    local c = br.consumables
    c.preferredFlask = FLASK_KEYS[co.preferredFlask] and co.preferredFlask or "last"
    c.preferredFood = FOOD_ID[co.preferredFood] or 0
    c.preferredWeapon = WEAPON_KEYS[co.preferredWeaponEnchant] and co.preferredWeaponEnchant or "last"
    c.showWithoutItem = co.showWithoutItem ~= false
    c.inkyZones = type(co.inkyBlackZones) == "string" and co.inkyBlackZones:gsub("[^%d,]", "") or ""
    ctx:Mapped("buffreminder", "consumables.enabled/preferred*/showWithoutItem/inkyBlackZones/wrongPetAllowed",
        "buffreminder.consumables / specials")
    for _, k in ipairs({ "ls", "ws", "es" }) do
        if co.enabled[k] ~= nil then ctx:Unmapped("buffreminder", "consumables.enabled." .. k, "legacy shield key, replaced by the current shield toggles") end
    end

    -- where to show + sounds
    local special = co.specialsWhereToShow
    br.where = {
        raidbuffs = WhereFrom(rb.whereToShow),
        auras = WhereFrom(au.whereToShow),
        consumables = WhereFrom(co.whereToShow),
        rogue = WhereFrom(co.rogueWhereToShow or special),
        paladin = WhereFrom(co.paladinWhereToShow or special),
        shaman = WhereFrom(co.shamanWhereToShow or special),
        pets = WhereFrom(co.petWhereToShow or special),
        warlock = WhereFrom(co.warlockWhereToShow),
    }
    br.sounds = {
        raidbuffs = SoundFrom(rb.sectionSound), auras = SoundFrom(au.sectionSound), consumables = SoundFrom(co.sectionSound),
        rogue = SoundFrom(co.rogueSound or co.specialsSound), paladin = SoundFrom(co.paladinSound or co.specialsSound),
        shaman = SoundFrom(co.shamanSound or co.specialsSound), pets = "None", warlock = "None",
    }
    ctx:Mapped("buffreminder", "*.whereToShow / *Sound", "buffreminder.where / sounds")

    -- low mana warning of the ready check
    local col = H.Color(co.rcManaWarnColor, true)
    local rcFont = H.Font(co.rcManaWarnFont)
    br.readycheck = { lowMana = {
        enabled = co.rcManaWarn ~= false,
        size = Int(H.Clamp(co.rcManaWarnSize, 10, 72), 48),
        x = Int(co.rcManaWarnX, 0), y = Int(co.rcManaWarnY, 0) - 45,   -- source sits 75 above center, ours 120
        color = col or { 0, 0.82, 1, 1 },
        font = (rcFont and rcFont ~= themeFont) and rcFont or "",
    } }
    ctx:Mapped("buffreminder", "consumables.rcManaWarn*", "buffreminder.readycheck.lowMana")

    -- last used items
    br.lastUsed = {
        flask = Int(src.lastUsedFlask, 0), food = Int(src.lastUsedFood, 0), weapon = Int(src.lastUsedWeaponEnchant, 0),
        damage = 0, heal = 0,
    }

    -- position of the reminder row: same edge, same offsets (relative to UIParent)
    local pos = src.unlockPos
    local L = M.Layout and M.Layout.For(ctx, eui)
    local w = disp.size * 5 + disp.spacing * 4
    local h = disp.size + (disp.name.show and (disp.name.size + math.abs(disp.name.y)) or 0)
    local point = (disp.grow == "RIGHT" and "LEFT") or (disp.grow == "LEFT" and "RIGHT") or "CENTER"
    if L and L:Anchor("EABR_Reminders") then
        L:Add("EABR_Reminders", w, h, type(pos) == "table" and pos or nil, "BR_Reminders")
        local mp, how = L:ToMover("EABR_Reminders", { point = point })
        if mp then
            ctx:SetMover(out, "BR_Reminders", mp)
            ctx:Mapped("buffreminder", "unlock anchor EABR_Reminders", "movers.BR_Reminders (" .. how .. ")")
        end
    elseif type(pos) == "table" and pos.point then
        local p = pos.point
        if p ~= "LEFT" and p ~= "RIGHT" and p ~= "CENTER" then p = point end
        ctx:SetMover(out, "BR_Reminders", ctx:Pos("eui", p, "UIParent", pos.relPoint or pos.point, H.Num(pos.x, 0), H.Num(pos.y, 0)))
        ctx:Mapped("buffreminder", "unlockPos", "movers.BR_Reminders")
    elseif H.Num(d.xOffset, 0) ~= 0 or H.Num(d.yOffset, 200) ~= 200 then
        ctx:SetMover(out, "BR_Reminders", ctx:Pos("eui", point, "UIParent", "CENTER", H.Num(d.xOffset, 0), H.Num(d.yOffset, 200)))
        ctx:Mapped("buffreminder", "display.xOffset/yOffset", "movers.BR_Reminders")
    end
    if d.beaconMPlus then ctx:Unmapped("buffreminder", "display.beaconMPlus", "needs the source's raid frames") end
    if d.borderCornerRadius or d.borderGradientEnabled then
        ctx:Unmapped("buffreminder", "display.borderCornerRadius/borderGradient*", "not available")
    end
end

-------------------------------------------------------------------------------
-- v1 (Consumables Tracker)
-------------------------------------------------------------------------------
local function FromV1(v1, out, ctx)
    local si = type(v1.screenindicators) == "table" and v1.screenindicators or nil
    local c = si and type(si.consumables) == "table" and si.consumables or nil
    if not c then return end
    local br = H.Section(out, "buffreminder")
    br.readycheck = type(br.readycheck) == "table" and br.readycheck or {}
    br.raidstatus = type(br.raidstatus) == "table" and br.raidstatus or {}
    -- v1 defaults: both frames off
    br.readycheck.enabled = c.enabled and true or false
    br.readycheck.attach = true
    br.raidstatus.enabled = c.showRaidFrame and true or false
    br.raidstatus.autoShow = "always"
    br.raidstatus.hideDelay = 15
    local scale = H.Clamp(H.Num(c.raidFrameScale), 0.5, 2)
    if scale then br.raidstatus.scale = U.Round(scale, 2) end
    ctx:Mapped("buffreminder", "screenindicators.consumables.enabled/showRaidFrame/raidFrameScale",
        "buffreminder.readycheck.enabled / raidstatus.enabled / raidstatus.scale")

    -- positions (v1 moved the frames by dragging them)
    local p = c.personalPos
    if type(p) == "table" and (p.point or p[1]) then
        ctx:SetMover(out, "BR_ReadyCheck", ctx:Pos("v1", p.point or p[1], "UIParent", p.relPoint or p[2] or p.point or p[1],
            H.Num(p.x or p[3], 0), H.Num(p.y or p[4], 0)))
        ctx:Mapped("buffreminder", "consumables.personalPos", "movers.BR_ReadyCheck")
    end
    local r = c.raidFramePos
    if type(r) == "table" and (r.point or r[1]) then
        -- offsets of the scaled v1 window are in its own (scaled) units
        local s = H.Num(c.raidFrameScale, 1)
        local point = r.point or r[1]
        ctx:SetMover(out, "BR_RaidStatus", ctx:Pos("v1", point, "UIParent", r.relPoint or r[2] or point,
            H.Num(r.x or r[3], 0) * s, H.Num(r.y or r[4], 0) * s))
        ctx:Mapped("buffreminder", "consumables.raidFramePos", "movers.BR_RaidStatus")
    end

    -- last used items: potions are v1 only, flask fills a gap
    br.lastUsed = type(br.lastUsed) == "table" and br.lastUsed or { flask = 0, food = 0, weapon = 0, damage = 0, heal = 0 }
    if H.Num(c.lastDmgPotItem) then br.lastUsed.damage = U.Round(c.lastDmgPotItem) end
    if H.Num(c.lastHealPotItem) then br.lastUsed.heal = U.Round(c.lastHealPotItem) end
    if H.Num(c.lastFlaskItem) and (br.lastUsed.flask or 0) == 0 then br.lastUsed.flask = U.Round(c.lastFlaskItem) end
    for k, v in pairs({ flask = 0, food = 0, weapon = 0, damage = 0, heal = 0 }) do
        if br.lastUsed[k] == nil then br.lastUsed[k] = v end
    end
    if c.reportToChat ~= nil then ctx:Unmapped("buffreminder", "consumables.reportToChat", "removed in v1; use the Announce button") end
    if type(v1.raidBuffs) == "table" then ctx:Unmapped("buffreminder", "raidBuffs (old v1 buff reminder)", "module was removed in v1") end
end

GUI:RegisterMigrator("buffreminder", {
    label = "Buff Reminder",
    order = 60,
    available = function() return Defaults() ~= nil end,
    replacesAddons = { SRC },     -- NOTE: also turns off its talent reminders / loadout manager
    fromEUI = FromEUI,
    fromV1 = FromV1,
})
