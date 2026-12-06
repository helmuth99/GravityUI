-------------------------------------------------------------------------------
-- GravityUI v2 - Migration: Combat Alerts
--
--   v1: screenindicators.petWarnings   (Indicators > Pet Info)       -> combatalerts.pet
--       screenindicators.combatStatus  (Indicators > Combat Status)  -> combatalerts.status
--       deathAnnouncer                 (Indicators > Death Announcer)-> combatalerts.deaths
--       raidWarnings                   (Indicators > Raid Warnings)  -> combatalerts.raidwarn
--       raidWarnings.gateway_usable    (Raid Warnings > Gateway)     -> combatalerts.gateway
--       (raidWarnings.textInfos = durability text -> Quality of Life migrator)
--       AceDB stores only changed values, so the v1 defaults are merged in
--       first (taken from the v1 source, core/defaults.lua).
--   The external suite only keeps a mover position for its own group death
--   alert (no enable / appearance data), so nothing is taken from it: no
--   fromEUI.
--
-- Positions win: v1 centered every text on UIParent (xOffset / yOffset or
-- x / y, v1 UI units); the v2 holders are centered on the text as well
-- (Deaths: on the first message line, like v1's mover), so the center maps
-- 1:1 via ctx:Pos.
-- Fonts: Pet Info / Combat Status used v1's global font -> "" (theme font);
-- the Death Announcer's own font is kept unless it is v1's global font.
-- replacesAddons stays empty: v1 is turned off by the import itself.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H

local MOD = "combatalerts"

local V1_PET = {
    enabled = true, fontSize = 28, xOffset = 0, yOffset = -100,
    petDeadWarning = true, petAttackWarning = true,
    petDeadText = "*** SUMMON PET ***", petAttackText = "*** PET NOT ATTACKING ***",
    useThemeColor = true, warningColor = { 1, 1, 1, 1 }, strata = "TOOLTIP",
}
local V1_STATUS = {
    enabled = true, fontSize = 14, xOffset = 0, yOffset = -20, displayTime = 0.8, fadeTime = 0.3,
    enterCombatColor = { 0, 0.57254904508591, 0.98823535442352, 1 }, leaveCombatColor = { 1, 1, 1, 1 },
}
local V1_DEATHS = {
    enabled = false, inDungeon = true, inRaid = true, inGroup = true, useClassColor = true,
    messageFormat = "%s died!", fontSize = 24, font = "Gravity", fontOutline = "OUTLINE",
    textColor = { 1, 1, 1, 1 }, duration = 3.0, x = 0, y = 140,
    soundEnabled = false, soundFile = "Warning", soundChannel = "Master", chatAnnouncement = "DISABLED",
}

local V1_RW = {
    enabled = true, showInGroup = true, showInRaid = true, soundEnabled = true,
    font = "Gravity", fontSize = 24, color = { 1, 1, 0, 1 },
    soundFile = "Sound\\Interface\\RaidWarning.ogg", x = 0, y = 150,
    events = { soulwell = true, ritual = true, feast = true, repair = true, magetable = true, gateway = true, portal = false },
    customSpells = {},
    gateway_usable = { enabled = false, fontSize = 28, color = { 0.2, 1.0, 0.4, 1 }, x = 0, y = 200, soundEnabled = false },
}
local RW_CATEGORIES = { soulwell = true, ritual = true, feast = true, repair = true, magetable = true,
                        gateway = true, portal = true, extra = true }

local STRATA = { BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true, DIALOG = true,
                 FULLSCREEN = true, FULLSCREEN_DIALOG = true, TOOLTIP = true }
local CHANNELS = { Master = true, SFX = true, Ambience = true, Dialog = true, Music = true }
local CHAT = { DISABLED = true, SELF = true, PARTY = true, RAID = true, AUTO = true }
local OUTLINES = { OUTLINE = "global", THICKOUTLINE = "THICKOUTLINE", NONE = "", [""] = "" }

local function Bool(v) return v and true or false end

local function Text(v, fallback)
    if type(v) ~= "string" or v == "" then return fallback end
    return v
end

local function Size(v, lo, hi, fallback)
    v = H.Clamp(v, lo, hi)
    return v and math.floor(v + 0.5) or fallback
end

local function Sound(enabled, name)
    name = H.Media(name)
    if not enabled or not name or name == "None" then return "None" end
    return name
end

-- v1 sound values may be file paths (its default) - only LibSharedMedia names carry over
local function LSMSound(enabled, name)
    name = H.Media(name)
    if name and (name:find("\\", 1, true) or name:find("/", 1, true)) then return "None", true end
    return Sound(enabled, name), false
end

-- v1 font of a text: its own font unless it is v1's global font -> "" (theme font)
local function V1Font(name, general)
    local font = H.Font(name)
    if not font or font == "Gravity" or font == H.Font(general.font) then return "" end
    return font
end

local function FromV1(v1, out, ctx)
    local si = type(v1.screenindicators) == "table" and v1.screenindicators or {}
    local ca = H.Section(out, MOD)

    -- Pet Info --------------------------------------------------------------
    local p = H.V1(si.petWarnings, V1_PET)
    local col = H.Color(p.warningColor, true) or { 1, 1, 1, 1 }
    ca.pet = {
        enabled = Bool(p.enabled),
        dead = Bool(p.petDeadWarning),
        attack = Bool(p.petAttackWarning),
        deadText = Text(p.petDeadText, V1_PET.petDeadText),
        attackText = Text(p.petAttackText, V1_PET.petAttackText),
        font = "", outline = "global",
        size = Size(p.fontSize, 10, 60, 28),
        useAccent = Bool(p.useThemeColor),
        color = col,
        attackColor = { col[1], col[2], col[3], col[4] },
        strata = STRATA[p.strata] and p.strata or "TOOLTIP",
    }
    ctx:Mapped(MOD, "screenindicators.petWarnings (enable, warning types, texts, font size, colors, strata)",
        "combatalerts.pet (one v1 color -> both warning colors)")
    ctx:SetMover(out, "CA_Pet", ctx:Pos("v1", "CENTER", "UIParent", "CENTER", H.Num(p.xOffset, 0), H.Num(p.yOffset, -100)))
    ctx:Mapped(MOD, "petWarnings.xOffset/yOffset", "movers.CA_Pet (CENTER of UIParent)")

    -- Combat Status ---------------------------------------------------------
    local s = H.V1(si.combatStatus, V1_STATUS)
    ca.status = {
        enabled = Bool(s.enabled),
        font = "", outline = "global",
        size = Size(s.fontSize, 10, 60, 14),
        hold = H.Clamp(s.displayTime, 0.2, 5) or 0.8,
        fade = H.Clamp(s.fadeTime, 0.1, 2) or 0.3,
        enterColor = H.Color(s.enterCombatColor, true) or { 0, 0.573, 0.988, 1 },
        leaveColor = H.Color(s.leaveCombatColor, true) or { 1, 1, 1, 1 },
    }
    ctx:Mapped(MOD, "screenindicators.combatStatus (enable, font size, display / fade time, colors)", "combatalerts.status")
    ctx:SetMover(out, "CA_Status", ctx:Pos("v1", "CENTER", "UIParent", "CENTER", H.Num(s.xOffset, 0), H.Num(s.yOffset, -20)))
    ctx:Mapped(MOD, "combatStatus.xOffset/yOffset", "movers.CA_Status (CENTER of UIParent)")

    -- Death Announcer -------------------------------------------------------
    local d = H.V1(v1.deathAnnouncer, V1_DEATHS)
    local general = type(v1.general) == "table" and v1.general or {}
    local font = H.Font(d.font)
    if not font or font == "Gravity" or font == H.Font(general.font) then font = "" end
    ca.deaths = {
        enabled = Bool(d.enabled),
        inDungeon = Bool(d.inDungeon), inRaid = Bool(d.inRaid), inGroup = Bool(d.inGroup),
        includeSelf = true,
        format = (type(d.messageFormat) == "string" and d.messageFormat:find("%s", 1, true)) and d.messageFormat or "%s died!",
        classColor = d.useClassColor ~= false,
        color = H.Color(d.textColor, true) or { 1, 1, 1, 1 },
        font = font,
        outline = OUTLINES[d.fontOutline] or "global",
        size = Size(d.fontSize, 12, 48, 24),
        hold = H.Clamp(d.duration, 1, 10) or 3,
        sound = Sound(d.soundEnabled, d.soundFile),
        soundChannel = CHANNELS[d.soundChannel] and d.soundChannel or "Master",
        chat = CHAT[d.chatAnnouncement] and d.chatAnnouncement or "DISABLED",
    }
    ctx:Mapped(MOD, "deathAnnouncer (enable, triggers, message, class color, font / outline / size, color, "
        .. "duration, sound, channel, chat)", "combatalerts.deaths (v1 also announced your own death)")
    ctx:SetMover(out, "CA_Deaths", ctx:Pos("v1", "CENTER", "UIParent", "CENTER", H.Num(d.x, 0), H.Num(d.y, 140)))
    ctx:Mapped(MOD, "deathAnnouncer.x/y", "movers.CA_Deaths (CENTER of UIParent, first message line)")

    -- Raid Warnings ---------------------------------------------------------
    local rw = H.V1(v1.raidWarnings, V1_RW)
    local ev = type(rw.events) == "table" and rw.events or {}
    local custom = {}
    for id, cat in pairs(type(rw.customSpells) == "table" and rw.customSpells or {}) do
        local n = tonumber(id)
        if n and n > 0 and RW_CATEGORIES[cat] then custom[n] = cat end
    end
    local rwSound, rwPath = LSMSound(rw.soundEnabled, rw.soundFile)
    local rwFont = V1Font(rw.font, general)
    ca.raidwarn = {
        enabled = Bool(rw.enabled),
        inParty = Bool(rw.showInGroup), inRaid = Bool(rw.showInRaid),
        events = {
            soulwell = Bool(ev.soulwell), ritual = Bool(ev.ritual), feast = Bool(ev.feast), repair = Bool(ev.repair),
            magetable = Bool(ev.magetable), gateway = Bool(ev.gateway), portal = Bool(ev.portal), extra = true,
        },
        customSpells = custom,
        color = H.Color(rw.color, true) or { 1, 1, 0, 1 },
        font = rwFont, outline = "global",
        size = Size(rw.fontSize, 12, 64, 24),
        maxLines = 1,                 -- v1 showed one message at a time
        hold = 3, fadeIn = 0.2, fadeOut = 0.5,
        sound = rwSound, soundChannel = "Master",
    }
    ctx:Mapped(MOD, "raidWarnings (enable, party / raid filter, events, custom spells, font / size, color, sound)",
        "combatalerts.raidwarn (one message at a time like v1; more under Display)")
    if rwPath and rw.soundEnabled then
        ctx:Unmapped(MOD, "raidWarnings.soundFile", "a sound file path, not a LibSharedMedia sound - pick one under Raid Warnings > Sound")
    end
    ctx:SetMover(out, "CA_RaidWarn", ctx:Pos("v1", "CENTER", "UIParent", "CENTER", H.Num(rw.x, 0), H.Num(rw.y, 150)))
    ctx:Mapped(MOD, "raidWarnings.x/y", "movers.CA_RaidWarn (CENTER of UIParent)")

    -- Gateway Usable --------------------------------------------------------
    local gw = type(rw.gateway_usable) == "table" and rw.gateway_usable or V1_RW.gateway_usable
    local gwSound = LSMSound(gw.soundEnabled, gw.soundFile)
    local gwFont = gw.font and V1Font(gw.font, general) or rwFont
    ca.gateway = {
        enabled = Bool(rw.enabled) and Bool(gw.enabled),
        onlyGroup = true,
        font = gwFont, outline = "global",
        size = Size(gw.fontSize, 12, 64, 28),
        color = H.Color(gw.color, true) or { 0.2, 1, 0.4, 1 },
        pulse = true,
        sound = gwSound, soundChannel = "Master",
    }
    ctx:Mapped(MOD, "raidWarnings.gateway_usable (enable, font size, color, sound)",
        "combatalerts.gateway (v1 only ran it while Raid Warnings were on)")
    ctx:SetMover(out, "CA_Gateway", ctx:Pos("v1", "CENTER", "UIParent", "CENTER", H.Num(gw.x, 0), H.Num(gw.y, 200)))
    ctx:Mapped(MOD, "gateway_usable.x/y", "movers.CA_Gateway (CENTER of UIParent)")
end

GUI:RegisterMigrator(MOD, {
    label = "Combat Alerts",
    order = 62,
    available = function() return GUI.defaults.profile.combatalerts ~= nil end,
    replacesAddons = {},
    fromV1 = FromV1,
})
