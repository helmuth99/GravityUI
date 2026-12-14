-------------------------------------------------------------------------------
-- GravityUI - Tooltip
-- Enhances Blizzard's game tooltips:
--   * anchor     Edit Mode position (element "Tooltip" with a sample tooltip
--                as preview), follow the cursor, Blizzard's default or
--                beside Damage Meter window 1 (above / below / left / right)
--   * visibility hide in (boss) combat with a peek modifier, per context
--                (world, action bars, bags, unit frames, cooldown manager)
--   * players    class colored names, titles, AFK / DND, guild + rank,
--                level by difficulty, spec + class, faction, realm, mount,
--                target, item level (inspect) and Mythic+ rating
--   * NPCs       reaction colored names, level by difficulty, NPC ID
--   * health bar texture, height, position, class / reaction color, text
--   * style      flat background + pixel border, fonts (font override
--                chain), scale, border by class / item quality
--   * IDs        spell, aura, item, NPC, icon, texture and more
--
-- Midnight 12.x notes
--   * Taint: only TooltipDataProcessor.AddTooltipPostCall, hooksecurefunc
--     and HookScript are used. Nothing is written onto Blizzard frames (all
--     per-tooltip state lives in weak tables), GameTooltip_SetDefaultAnchor
--     is post-hooked, never replaced. Tooltips are never hidden with :Hide()
--     from our code (that would run GameTooltip_OnHide tainted): a suppressed
--     tooltip is faded to alpha 0 and restored on its next show / hide.
--   * Secret values: unit names, guilds, levels, health and tooltip line
--     texts can be secret in instances / combat. Every text that is read,
--     compared or rebuilt is checked with issecretvalue first; a secret text
--     is left exactly as Blizzard drew it (only recolored where the line can
--     be identified without reading it). Secret values that are only passed
--     on go through SetFormattedText / AddLine, which accept them.
--   * The health bar is driven by Blizzard (UnitPercentHealthFromGUID, secret
--     in restricted content). It is restyled (texture, size, color, alpha),
--     never hidden with :Hide(); the text reads UnitHealthPercent with
--     CurveConstants.ScaleTo100 straight into SetFormattedText.
-- This file: module, defaults, secret-safe helpers, per-tooltip state,
-- context visibility, anchoring, hooks and lifecycle.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local issecretvalue = issecretvalue or function() return false end
local pcall, type, ipairs = pcall, type, ipairs
local strmatch = string.match

local function Font(size) return { font = "", outline = "global", size = size } end

local TT = GUI:NewModule("Tooltip", {
    label = "Tooltip",
    desc  = "Styles and enhances the game tooltips: anchor, player / NPC info, health bar and IDs.",
    key   = "tooltip",
    order = 66,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        -- Anchor
        anchor       = "MOVER",                 -- MOVER (Edit Mode element) | CURSOR | BLIZZARD | DM_ABOVE | DM_BELOW | DM_LEFT | DM_RIGHT
        cursorAnchor = "ANCHOR_CURSOR_RIGHT",   -- ANCHOR_CURSOR | ANCHOR_CURSOR_RIGHT | ANCHOR_CURSOR_LEFT
        cursorX = 0, cursorY = 0,
        dmGap    = 4,                           -- DM_*: gap to Damage Meter window 1 (px)
        dmAlignH = "RIGHT",                     -- DM_ABOVE / DM_BELOW: LEFT | CENTER | RIGHT edges aligned
        dmAlignV = "BOTTOM",                    -- DM_LEFT / DM_RIGHT: TOP | CENTER | BOTTOM edges aligned
        growth  = "AUTO",                       -- AUTO (by screen position) | UP | DOWN
        scale   = 1,
        -- Visibility
        combat    = "SHOW",                     -- SHOW | HIDE (in combat) | BOSS (in boss encounters)
        combatKey = "SHIFT",                    -- NONE | SHIFT | CTRL | ALT: shows a hidden tooltip while held
        visibility = { npcs = "SHOW", abilities = "SHOW", items = "SHOW", frames = "SHOW", cdm = "SHOW" },
        -- Names
        classColorName = true,                  -- players: class color
        npcNameColor   = true,                  -- NPCs: reaction color
        showTitles     = true,                  -- name with title (UnitPVPName)
        showAFK        = true,                  -- <AFK> / <DND> after the name
        -- Guild
        showGuildInfo = true,
        showGuildRank = true,
        guildColor    = { 0.2, 0.9, 0.2, 1 },
        rankColor     = { 0.69, 0.69, 0.69, 1 },
        guildmateHighlight = false,
        guildmateColor = { 0.25, 0.78, 1, 1 },
        -- Level / class / faction
        showColoredLevel = true,
        showSpecAndClass = true,
        compactLevel     = false,               -- "90 Tauren Warrior" instead of "Level 90 Tauren Warrior (Player)"
        showFaction      = true,                -- color the Alliance / Horde line
        allianceColor    = { 0.4, 0.6, 1, 1 },
        hordeColor       = { 1, 0.3, 0.3, 1 },
        -- Extra lines
        showServer      = true,                 -- cross-realm players only
        showMount       = true,
        mountOwned      = true,                 -- check / cross: do you own that mount
        showTarget      = true,
        showItemLevel   = true,                 -- inspect (out of combat, throttled, cached)
        showMythicScore = true,
        -- Health bar
        hideHealthBar       = false,
        useClassColorHealth = true,             -- players class, NPCs reaction
        healthColor         = { 0, 1, 0, 1 },   -- used when class color is off
        healthBarTexture    = "",               -- "" = theme statusbar
        healthBarHeight     = 4,
        healthBarPos        = "BOTTOM",         -- BOTTOM (below the tooltip) | TOP (above)
        healthBarGap        = 0,                -- physical pixels between tooltip and bar
        healthBarBorder     = true,
        healthBarBg         = { 0, 0, 0, 0.6 },
        healthText          = "PERCENT",        -- NONE | PERCENT | CURRENT | BOTH
        healthTextFont      = { font = "", outline = "global", size = 10, point = "CENTER", x = 0, y = 0, color = { 1, 1, 1, 1 } },
        -- Style
        customStyle   = true,
        styleAll      = true,                   -- also item links, compare and other game tooltips
        bgColor       = { 0, 0, 0, 1 },
        bgAlpha       = 0.6,
        useThemeColor = false,                  -- border in the accent color
        borderColor   = { 0, 0, 0, 1 },
        borderSize    = 1,
        classBorder   = false,                  -- border in the class / reaction color of the unit
        qualityBorder = false,                  -- border in the item quality color
        fontOverride  = true,
        fonts = { header = Font(13), text = Font(12) },
        -- IDs
        showSpellID   = true,
        showAuraID    = true,
        showNPCID     = true,
        showItemID    = false,
        showIconID    = true,
        showTextureID = false,
        showOtherIDs  = false,                  -- currency, mount, quest, achievement, toy
        showMaxStack  = false,
        useThemeColorID = true,
        idColor       = { 0.7, 0.7, 0.7, 1 },
        idModifier    = "NONE",                 -- NONE | SHIFT | CTRL | ALT
    },
})
TT.MOVER = "Tooltip"

function TT:DB() return GUI.db.profile.tooltip end

-------------------------------------------------------------------------------
-- Secret-safe helpers (shared by every file of the module)
-------------------------------------------------------------------------------
local function Plain(v)
    if issecretvalue(v) then return false end
    return v ~= nil
end
TT.Plain = Plain

local function PlainString(v)
    if issecretvalue(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end
TT.PlainString = PlainString

local function PlainNumber(v)
    if issecretvalue(v) or type(v) ~= "number" then return nil end
    return v
end
TT.PlainNumber = PlainNumber

-- true / false for plain values, nil when unknown (nil or secret)
local function PlainBool(v)
    if v == nil or issecretvalue(v) then return nil end
    return v and true or false
end
TT.PlainBool = PlainBool

local function Pass(ok, ...)
    if ok then return ... end
    return nil
end

-- pcall that returns every result (nil on error)
local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    return Pass(pcall(fn, ...))
end
TT.Call = Call

-- plain text of a font string (nil when empty or secret)
function TT.PlainText(fs)
    if not fs then return nil end
    local ok, t = pcall(fs.GetText, fs)
    if not ok then return nil end
    return PlainString(t)
end

function TT.Hex(r, g, b) return U.ToHex(r or 1, g or 1, b or 1) end

function TT.Colorize(text, c, fallback)
    c = type(c) == "table" and c or fallback or { 1, 1, 1 }
    return ("|cff%s%s|r"):format(U.ToHex(c[1] or 1, c[2] or 1, c[3] or 1), text)
end

function TT.IsModifierDown(key)
    if key == "SHIFT" then return IsShiftKeyDown() end
    if key == "CTRL" then return IsControlKeyDown() end
    if key == "ALT" then return IsAltKeyDown() end
    return false
end

function TT.Forbidden(frame)
    if not frame then return true end
    local ok, forbidden = pcall(frame.IsForbidden, frame)
    return (not ok) or forbidden == true
end

-- 12.2: tainted code may not call most methods of a protected tooltip (one
-- owned by a secure button) in combat, and access-restricted owners (Cooldown
-- Manager items) refuse every call. false = leave the tooltip as Blizzard
-- drew it right now (styled again on its next show / after combat).
local TooltipUsable = U.TooltipUsable
function TT.Usable(tt, owner)
    if not GUI.is122 then return true end
    return TooltipUsable(tt, owner)
end

-- left / right line font strings of a tooltip (found ones cached per
-- tooltip: no name concatenation per line and call)
local lineCache = U.WeakTable()      -- tooltip -> { L = { [i] = fs }, R = { [i] = fs } }
function TT.Line(tt, i, right)
    if not tt then return nil end
    local c = lineCache[tt]
    local fs = c and (right and c.R or c.L)[i]
    if fs then return fs end
    local name = tt.GetName and tt:GetName()
    if type(name) ~= "string" then return nil end
    fs = _G[name .. (right and "TextRight" or "TextLeft") .. i]
    if fs then
        if not c then
            c = { L = {}, R = {} }
            lineCache[tt] = c
        end
        local side = right and c.R or c.L
        side[i] = fs
    end
    return fs
end

function TT.NumLines(tt)
    local n = Call(tt.NumLines, tt)
    return PlainNumber(n) or 0
end

-- errors inside tooltip callbacks are reported once each (no spam per hover)
local reported = {}
function TT:Safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and err ~= nil then
        local key = tostring(err)
        if not reported[key] then
            reported[key] = true
            geterrorhandler()(err)
        end
    end
end

-------------------------------------------------------------------------------
-- Per-tooltip state (weak table, reset whenever Blizzard clears the tooltip)
-------------------------------------------------------------------------------
local states = U.WeakTable()
local clearHooked = U.WeakTable()

function TT:State(tt)
    local s = states[tt]
    if not s then
        s = {}
        states[tt] = s
    end
    return s
end

function TT:HookTooltip(tt)
    if clearHooked[tt] or TT.Forbidden(tt) then return end
    clearHooked[tt] = true
    pcall(tt.HookScript, tt, "OnTooltipCleared", function(t)
        local s = states[t]
        if s then wipe(s) end
        if TT:IsEnabled() and TT.Style then TT.Style:ResetBorder(t) end
    end)
    -- skinned once per show: the next show re-skins it
    pcall(tt.HookScript, tt, "OnHide", function(t)
        if TT.Style then TT.Style:Invalidate(t) end
    end)
end

-------------------------------------------------------------------------------
-- Visibility (GameTooltip only): combat, contexts, peek modifier
-------------------------------------------------------------------------------
local CONTEXT_PATTERNS = {
    { "cdm", { "EssentialCooldownViewer", "UtilityCooldownViewer", "BuffIconCooldownViewer", "BuffBarCooldownViewer" }, true },
    { "abilities", { "ActionButton", "MultiBar", "PetActionButton", "StanceButton", "OverrideActionBar",
                     "ExtraActionButton", "ZoneAbility", "PossessButton", "BT4Button", "DominosActionButton",
                     "ElvUI_Bar", "^GravityUIButton" } },
    { "items", { "ContainerFrame", "BagSlot", "BankFrame", "ReagentBank", "BagItem", "Baganator", "AccountBank",
                 "BankPanel", "^CharacterBag" } },
    { "frames", { "UnitFrame", "PlayerFrame", "TargetFrame", "FocusFrame", "PartyMemberFrame", "CompactRaidFrame",
                  "CompactPartyFrame", "NamePlate", "Gravity.*Frame", "^GravityUI_Player",
                  "^GravityUI_Target", "^GravityUI_Focus", "^GravityUI_Pet", "^GravityUI_Party", "^GravityUI_Raid",
                  "^GravityUI_Boss", "^GravityUI_Extra" } },
}
TT.CONTEXTS = { "npcs", "abilities", "items", "frames", "cdm" }

local function FrameName(f)
    if not f or TT.Forbidden(f) then return "" end
    local n = Call(f.GetName, f)
    return PlainString(n) or ""
end

local function Parent(f)
    if not f or TT.Forbidden(f) then return nil end
    local p = Call(f.GetParent, f)
    if p and not TT.Forbidden(p) then return p end
    return nil
end

-- "npcs" (world / units), "abilities", "items", "frames", "cdm" or "other"
-- (cached per owner while the GameTooltip stays up: action button / aura
-- tooltips re-evaluate on every refresh; dropped on hide)
local ctxCache = U.WeakTable()       -- owner -> context

local function ResolveContext(owner)
    if TT.Forbidden(owner) then return "other" end
    local name = FrameName(owner)
    local parent = Parent(owner)
    local parentName = FrameName(parent)
    for _, entry in ipairs(CONTEXT_PATTERNS) do
        for _, p in ipairs(entry[2]) do
            if strmatch(name, p) or (entry[3] and strmatch(parentName, p)) then return entry[1] end
        end
    end
    -- structure: secure action buttons / unit buttons of any addon
    local action = Call(owner.GetAttribute, owner, "action")
    if action ~= nil and not issecretvalue(action) then return "abilities" end
    local unit = Call(owner.GetAttribute, owner, "unit")
    if PlainString(unit) then return "frames" end
    return "other"
end

function TT:Context(owner)
    if owner == nil or owner == UIParent or owner == WorldFrame then return "npcs" end
    if type(owner) ~= "table" then return ResolveContext(owner) end
    -- 12.2: owners that refuse our calls are Cooldown Manager items (not
    -- cached: the name match is only possible while they are accessible)
    if GUI.is122 and not GUI.Compat.CanAccess(owner) then return "cdm" end
    local ctx = ctxCache[owner]
    if not ctx then
        ctx = ResolveContext(owner)
        ctxCache[owner] = ctx
    end
    return ctx
end

function TT:ClearContextCache()
    wipe(ctxCache)
end

local function InBossCombat()
    if IsEncounterInProgress then
        local v = PlainBool(Call(IsEncounterInProgress))
        if v ~= nil then return v end
    end
    return false
end

function TT:ShouldShow(owner)
    local db = self:DB()
    local inCombat = PlainBool(Call(UnitAffectingCombat, "player")) or InCombatLockdown()
    local combatHide = (db.combat == "HIDE" and inCombat) or (db.combat == "BOSS" and inCombat and InBossCombat())
    if combatHide then
        return db.combatKey ~= "NONE" and TT.IsModifierDown(db.combatKey) or false
    end
    local ctx = self:Context(owner)
    if ctx == "other" then return true end
    local v = db.visibility and db.visibility[ctx] or "SHOW"
    if v == "SHOW" then return true end
    if v == "HIDE" then return false end
    return TT.IsModifierDown(v)
end

TT.suppressed = false
local SHOPPING = { "ShoppingTooltip1", "ShoppingTooltip2" }

local function SetShoppingAlpha(a)
    for _, n in ipairs(SHOPPING) do
        local t = _G[n]
        if t and not TT.Forbidden(t) and t:IsShown() then
            -- 12.2: protected in combat (compare tooltips of a secure button)
            if not GUI.is122 or TooltipUsable(t) then t:SetAlpha(a) end
        end
    end
end

function TT:EvaluateVisibility()
    local tt = GameTooltip
    if not tt or TT.Forbidden(tt) then return end
    -- 12.2: a protected tooltip in combat cannot be faded / restored by us;
    -- the state is evaluated again on its next show / after combat
    if GUI.is122 and not TooltipUsable(tt) then return end
    if not self:IsEnabled() or not tt:IsShown() then
        if self.suppressed then self:Unsuppress() end
        return
    end
    local owner = Call(tt.GetOwner, tt)
    local show = self:ShouldShow(owner)
    if not show then
        if not self.suppressed then
            self.suppressed = true
            self:WatchModifiers(true)
        end
        tt:SetAlpha(0)
        SetShoppingAlpha(0)
    elseif self.suppressed then
        self:Unsuppress()
    end
end

function TT:Unsuppress()
    self.suppressed = false
    self:WatchModifiers(false)
    local tt = GameTooltip
    if tt and not TT.Forbidden(tt) then
        -- 12.2: blocked on a protected tooltip in combat (alpha comes back
        -- with the next EvaluateVisibility / show)
        if not GUI.is122 or TooltipUsable(tt) then tt:SetAlpha(1) end
    end
    SetShoppingAlpha(1)
end

-- while a tooltip is suppressed: pressing the peek / context key shows it
local modOwner = {}
function TT:WatchModifiers(on)
    if on then
        GUI:RegisterEvent("MODIFIER_STATE_CHANGED", modOwner, function() TT:EvaluateVisibility() end)
    else
        GUI:UnregisterEvent("MODIFIER_STATE_CHANGED", modOwner)
    end
end

-------------------------------------------------------------------------------
-- Anchoring
-------------------------------------------------------------------------------
-- corner of the Edit Mode element the tooltip is attached to
function TT:AnchorCorner()
    local db = self:DB()
    local pos = GUI.db.profile.movers[self.MOVER]
    local point = type(pos) == "table" and (pos.point or pos[1]) or "BOTTOMRIGHT"
    if type(point) ~= "string" then point = "BOTTOMRIGHT" end
    local h = (point:find("LEFT") and "LEFT") or (point:find("RIGHT") and "RIGHT") or nil
    local v = (point:find("TOP") and "TOP") or (point:find("BOTTOM") and "BOTTOM") or nil
    if not (h and v) then
        local holder = GUI:GetMover(self.MOVER)
        local cx, cy = holder and holder:GetCenter()
        local uw, uh = UIParent:GetSize()
        if PlainNumber(cx) and PlainNumber(cy) then
            local s = holder:GetEffectiveScale() / UIParent:GetEffectiveScale()
            cx, cy = cx * s, cy * s
            h = h or (cx > uw / 2 and "RIGHT" or "LEFT")
            v = v or (cy > uh / 2 and "TOP" or "BOTTOM")
        end
        h, v = h or "RIGHT", v or "BOTTOM"
    end
    if db.growth == "UP" then v = "BOTTOM" elseif db.growth == "DOWN" then v = "TOP" end
    return v .. h
end

local CURSOR_ANCHORS = { ANCHOR_CURSOR = true, ANCHOR_CURSOR_RIGHT = true, ANCHOR_CURSOR_LEFT = true }

-- anchor modes beside Damage Meter window 1 (read-only use of that module)
TT.DM_ANCHORS = { DM_ABOVE = true, DM_BELOW = true, DM_LEFT = true, DM_RIGHT = true }

function TT:IsMeterAnchor()
    return self.DM_ANCHORS[self:DB().anchor] and true or false
end

-- the visible frame of Damage Meter window 1, nil when the module is off or
-- the window is parked / hidden (then the Edit Mode position is used)
function TT:MeterFrame()
    local DM = GUI.GetModule and GUI:GetModule("DamageMeter")
    if type(DM) ~= "table" or not DM.IsEnabled or not DM:IsEnabled() then return nil end
    local w = type(DM.windows) == "table" and DM.windows[1]
    if type(w) ~= "table" or not w.root then return nil end
    if w.IsDisplayed then
        local ok, shown = pcall(w.IsDisplayed, w)
        if not ok or not shown then return nil end
    elseif not w.root:IsVisible() then
        return nil
    end
    return w.root
end

-- point, relPoint, x, y for a frame attached beside the meter; gap in the
-- meter's pixels (scale = effective scale of the attached frame / meter)
function TT:MeterPoints(scale)
    local db = self:DB()
    local gap = PlainNumber(db.dmGap) or 4
    if PlainNumber(scale) and scale > 0 then gap = gap / scale end
    local mode = db.anchor
    if mode == "DM_ABOVE" or mode == "DM_BELOW" then
        local h = db.dmAlignH
        if h ~= "LEFT" and h ~= "CENTER" then h = "RIGHT" end
        if h == "CENTER" then h = "" end
        if mode == "DM_ABOVE" then return "BOTTOM" .. h, "TOP" .. h, 0, gap end
        return "TOP" .. h, "BOTTOM" .. h, 0, -gap
    end
    local v = db.dmAlignV
    if v ~= "TOP" and v ~= "CENTER" then v = "BOTTOM" end
    if v == "CENTER" then v = "" end
    if mode == "DM_LEFT" then return v .. "RIGHT", v .. "LEFT", -gap, 0 end
    return v .. "LEFT", v .. "RIGHT", gap, 0
end

-- attach a frame beside the meter; false when the meter isn't shown
function TT:AttachToMeter(frame)
    local meter = self:MeterFrame()
    if not meter then return false end
    local fs, ms = frame:GetEffectiveScale(), meter:GetEffectiveScale()
    local scale = (PlainNumber(fs) and PlainNumber(ms) and ms > 0) and (fs / ms) or 1
    local p, rp, x, y = self:MeterPoints(scale)
    frame:ClearAllPoints()
    frame:SetPoint(p, meter, rp, x, y)
    return true
end

local function AttachToMover(tt)
    local holder = GUI:GetMover(TT.MOVER)
    if holder then
        local corner = TT:AnchorCorner()
        tt:ClearAllPoints()
        tt:SetPoint(corner, holder, corner)
    end
end

function TT:OnDefaultAnchor(tt, parent)
    if not self:IsEnabled() or not tt or TT.Forbidden(tt) then return end
    if parent and TT.Forbidden(parent) then return end
    -- 12.2: an owner that refuses our calls (a hovered Cooldown Manager item)
    -- or a protected tooltip in combat: Blizzard's anchoring stands
    if GUI.is122 and not TooltipUsable(tt, parent) then return end
    local db = self:DB()
    if db.anchor == "CURSOR" then
        local a = CURSOR_ANCHORS[db.cursorAnchor] and db.cursorAnchor or "ANCHOR_CURSOR_RIGHT"
        pcall(tt.SetOwner, tt, parent or UIParent, a, db.cursorX or 0, db.cursorY or 0)
    elseif db.anchor == "MOVER" then
        AttachToMover(tt)
    elseif self.DM_ANCHORS[db.anchor] then
        -- meter off / hidden: the Edit Mode position
        if not self:AttachToMeter(tt) then AttachToMover(tt) end
    end
    if tt == GameTooltip then self:EvaluateVisibility() end
end

-------------------------------------------------------------------------------
-- Tooltip callbacks
-------------------------------------------------------------------------------
-- named game tooltips styled on show (also covers SetText-only tooltips)
TT.STATIC_TOOLTIPS = { "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2",
                       "ItemRefShoppingTooltip1", "ItemRefShoppingTooltip2", "EmbeddedItemTooltip",
                       "GameNoHeaderTooltip", "GameSmallHeaderTooltip", "QuickKeybindTooltip" }

-- every data tooltip (all types): style + visibility
function TT:OnAnyData(tt)
    if not self:IsEnabled() or TT.Forbidden(tt) then return end
    if GUI.is122 and not TooltipUsable(tt) then return end   -- 12.2: protected in combat
    self:HookTooltip(tt)
    self.Style:Apply(tt)
    if tt == GameTooltip then self:EvaluateVisibility() end
end

function TT:OnShowTooltip(tt)
    if not self:IsEnabled() or TT.Forbidden(tt) then return end
    if GUI.is122 and not TooltipUsable(tt) then return end   -- 12.2: protected in combat
    self:HookTooltip(tt)
    self.Style:Apply(tt)
    if tt == GameTooltip then
        self:EvaluateVisibility()
    elseif self.suppressed and (tt == _G.ShoppingTooltip1 or tt == _G.ShoppingTooltip2) then
        tt:SetAlpha(0)
    end
end

function TT:OnHideTooltip(tt)
    if tt == GameTooltip then self:ClearContextCache() end
    if tt == GameTooltip and self.suppressed then
        self:Unsuppress()
    elseif tt == _G.ShoppingTooltip1 or tt == _G.ShoppingTooltip2 then
        if not TT.Forbidden(tt) and tt:GetAlpha() == 0 then
            -- 12.2: protected in combat (reset on its next show)
            if not GUI.is122 or TooltipUsable(tt) then tt:SetAlpha(1) end
        end
    end
end

-------------------------------------------------------------------------------
-- Hooks (installed once, on the first enable; every hook checks IsEnabled)
-------------------------------------------------------------------------------
local hooksInstalled = false

local function PostCall(kind, fn)
    local TDP = TooltipDataProcessor
    if not (TDP and TDP.AddTooltipPostCall) or kind == nil then return end
    TDP.AddTooltipPostCall(kind, function(tt, data)
        if not TT:IsEnabled() or not tt or TT.Forbidden(tt) then return end
        -- 12.2: no lines / colors on a protected tooltip in combat (e.g. a
        -- unit tooltip of a secure unit frame): it stays as Blizzard drew it
        if GUI.is122 and not TooltipUsable(tt) then return end
        TT:Safe(fn, tt, data)
    end)
end

function TT:InstallHooks()
    if hooksInstalled then return end
    hooksInstalled = true

    if type(GameTooltip_SetDefaultAnchor) == "function" then
        hooksecurefunc("GameTooltip_SetDefaultAnchor", function(tt, parent)
            if TT:IsEnabled() then TT:Safe(TT.OnDefaultAnchor, TT, tt, parent) end
        end)
    end

    local TDP = TooltipDataProcessor
    local TY = Enum and Enum.TooltipDataType
    if TDP and TY then
        local function Any(tt, data) TT:OnAnyData(tt, data) end
        if TDP.AllTypes then
            PostCall(TDP.AllTypes, Any)
        else
            for _, k in ipairs({ "Item", "Spell", "Unit", "UnitAura", "Currency", "Mount", "Macro", "Toy",
                                 "Achievement", "Quest", "Object", "Corpse", "BattlePet", "CompanionPet" }) do
                if TY[k] then PostCall(TY[k], Any) end
            end
        end
        PostCall(TY.Unit, function(tt, data) TT.Units:Process(tt, data) end)
        PostCall(TY.Spell, function(tt, data) TT.IDs:Spell(tt, data, "spell") end)
        if TY.Ability then PostCall(TY.Ability, function(tt, data) TT.IDs:Spell(tt, data, "spell") end) end
        PostCall(TY.UnitAura, function(tt, data) TT.IDs:Spell(tt, data, "aura") end)
        PostCall(TY.Item, function(tt, data) TT.IDs:Item(tt, data) end)
        PostCall(TY.Macro, function(tt, data) TT.IDs:Macro(tt, data) end)
        PostCall(TY.Currency, function(tt, data) TT.IDs:Other(tt, data, "Currency ID") end)
        PostCall(TY.Mount, function(tt, data) TT.IDs:Other(tt, data, "Mount ID") end)
        PostCall(TY.Quest, function(tt, data) TT.IDs:Other(tt, data, "Quest ID") end)
        PostCall(TY.Achievement, function(tt, data) TT.IDs:Other(tt, data, "Achievement ID") end)
        PostCall(TY.Toy, function(tt, data) TT.IDs:Other(tt, data, "Toy ID") end)
    end

    for _, name in ipairs(self.STATIC_TOOLTIPS) do
        local tt = _G[name]
        if type(tt) == "table" and tt.HookScript and not TT.Forbidden(tt) then
            tt:HookScript("OnShow", function(t)
                if TT:IsEnabled() then TT:Safe(TT.OnShowTooltip, TT, t) end
            end)
            tt:HookScript("OnHide", function(t) TT:Safe(TT.OnHideTooltip, TT, t) end)
            self:HookTooltip(tt)
        end
    end

    self.Health:InstallHooks()
end

-------------------------------------------------------------------------------
-- Options preview (the "Preview" switch while the options are open)
-------------------------------------------------------------------------------
TT.preview = false

function TT:SetPreview(on)
    self:HookOptionsWindow()
    self.preview = on and true or false
    self.Preview:Refresh()
    GUI:NotifySettingsChanged()
end

local optionsHooked = false
function TT:HookOptionsWindow()
    if optionsHooked then return end
    local f = GUI.Options and GUI.Options.frame
    if not f then return end
    optionsHooked = true
    f:HookScript("OnHide", function()
        if TT.preview then
            TT.preview = false
            if TT:IsEnabled() then TT.Preview:Refresh() end
        end
    end)
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
local function StyleShownTooltips()
    for _, name in ipairs(TT.STATIC_TOOLTIPS) do
        local tt = _G[name]
        if type(tt) == "table" and tt.IsShown and not TT.Forbidden(tt) and tt:IsShown() then
            -- 12.2: protected in combat (styled on its next show)
            if not GUI.is122 or TooltipUsable(tt) then TT.Style:Apply(tt) end
        end
    end
end

-- every settings change (options / Edit Mode panel) lands here
function TT:Refresh()
    if not GUI.db or not self:IsEnabled() then return end
    -- the meter modes keep the element: it is the fallback while the meter is hidden
    local anchor = self:DB().anchor
    GUI:SetMoverEnabled(self.MOVER, anchor == "MOVER" or self.DM_ANCHORS[anchor] == true)
    self.Style:RefreshAll()
    StyleShownTooltips()
    self.Health:Layout()
    self.Preview:Refresh()
    self:EvaluateVisibility()
end

function TT:OnEnable()
    self:HookOptionsWindow()
    self.Preview:Build()
    self:InstallHooks()
    self:RegisterEvent("INSPECT_READY", function(_, _, guid) TT.Units:OnInspectReady(guid) end)
    self:RegisterEvent("PLAYER_REGEN_DISABLED", function() TT:EvaluateVisibility() end)
    if GUI.is122 then
        -- 12.2: tooltips shown in combat may have been left unstyled
        -- (protected): style the ones still up
        self:RegisterEvent("PLAYER_REGEN_ENABLED", function()
            TT:EvaluateVisibility(); TT.Units:OnCombatEnd()
            TT:Safe(StyleShownTooltips)
        end)
    else
        self:RegisterEvent("PLAYER_REGEN_ENABLED", function() TT:EvaluateVisibility(); TT.Units:OnCombatEnd() end)
    end
    self:RegisterEvent("ENCOUNTER_START", function() TT:EvaluateVisibility() end)
    self:RegisterEvent("ENCOUNTER_END", function() TT:EvaluateVisibility() end)
    self:Refresh()
end

function TT:OnDisable()
    self.preview = false
    if self.suppressed then self:Unsuppress() end
    self.Style:RestoreAll()
    self.Health:Restore()
    self.Preview:Refresh()
    GUI:SetMoverEnabled(self.MOVER, false)
end

function TT:OnProfileChanged()
    self:Refresh()
end

GUI:On("UNLOCK_CHANGED", TT, function() if TT:IsEnabled() then TT.Preview:Refresh() end end)
GUI:On("EDITMODE_FILTER_CHANGED", TT, function() if TT:IsEnabled() then TT.Preview:Refresh() end end)
GUI:On("MOVER_MOVED", TT, function(_, _, key) if key == TT.MOVER and TT:IsEnabled() then TT.Preview:Refresh() end end)
GUI:On("THEME_CHANGED", TT, function() if TT:IsEnabled() then TT:Refresh() end end)
GUI:On("COLORS_CHANGED", TT, function() if TT:IsEnabled() then TT:Refresh() end end)
GUI:On("PIXEL_SCALE_CHANGED", TT, function() if TT:IsEnabled() then TT:Refresh() end end)
GUI:On("PROFILE_SECTION_RESET", TT, function(_, _, key)
    if key == "tooltip" and TT:IsEnabled() then TT:Refresh() end
end)
GUI:On("GUI_READY", TT, function() TT:HookOptionsWindow() end)
