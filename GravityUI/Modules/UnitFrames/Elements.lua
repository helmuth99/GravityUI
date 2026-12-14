-------------------------------------------------------------------------------
-- GravityUI - Unit frame elements: indicators, portrait, class power, auras,
-- dispel highlight
-------------------------------------------------------------------------------
local _, GUI = ...
local UF = GUI:GetModule("UnitFrames")
local T = GUI.Theme

local function Place(region, frame, cfg)
    region:ClearAllPoints()
    region:SetSize(cfg.size, cfg.size)
    region:SetPoint("CENTER", frame, cfg.point, cfg.x, cfg.y)
end

-------------------------------------------------------------------------------
-- Indicators
-------------------------------------------------------------------------------
function UF:CreateIndicators(frame, unit)
    local udb = self:UnitDB(unit)
    local layer = frame.TextLayer

    local raid = layer:CreateTexture(nil, "OVERLAY", nil, 2)
    -- 12.2: the secret raid target index has no Quantity tag: own update
    -- (inline texture glyph) instead of oUF's SetRaidTargetIconTexture
    if GUI.is122 then raid.Override = GUI.Compat.RaidMarkerOverride end
    frame.GUIRaid = raid
    if udb.raidMarker.enabled then frame.RaidTargetIndicator = raid end

    if unit == "player" or unit == "target" or unit == "focus" then
        local leader = layer:CreateTexture(nil, "OVERLAY", nil, 2)
        frame.GUILeader = leader
        if udb.leader.enabled then frame.LeaderIndicator = leader end
    end

    -- group role (shared icon styles + colors, GUI.Colors). oUF passes the
    -- role as Enum.LFGRole, nil when it is secret or none -> hidden
    if udb.role and unit ~= "pet" then
        local role = layer:CreateTexture(nil, "OVERLAY", nil, 2)
        role:Hide()
        role.PostUpdate = function(el, r)
            local cfg = UF:UnitDB(unit).role
            local idx = GUI.Colors:RoleIndex(r)
            local show = idx and ((idx == 1 and cfg.tank) or (idx == 2 and cfg.healer) or (idx == 3 and cfg.dps))
            if show then
                GUI.Colors:ApplyRoleIcon(el, idx, cfg.style, cfg.color, { cfg.tankColor, cfg.healerColor, cfg.dpsColor })
                el:Show()
            elseif idx then
                el:Hide()
            end
        end
        frame.GUIRole = role
        if udb.role.enabled then frame.GroupRoleIndicator = role end
    end

    if unit == "player" then
        -- combat: blizzard atlas or a soft colored dot (same texture object)
        local combat = layer:CreateTexture(nil, "OVERLAY", nil, 2)
        frame.GUICombat = combat
        if udb.combat.enabled then frame.CombatIndicator = combat end

        -- resting: modern pulsing "zzz" text or the blizzard texture.
        -- Both widgets exist so the style can be switched live.
        local rcfg = udb.resting
        local holder = CreateFrame("Frame", nil, layer)
        holder:SetSize(30, 16)
        local fs = holder:CreateFontString(nil, "OVERLAY")
        fs:SetPoint("CENTER")
        T:ApplyFont(fs, rcfg.size, "OUTLINE")   -- font must exist before SetText
        fs:SetText("zzz")
        holder.text = fs
        local ag = holder:CreateAnimationGroup()
        ag:SetLooping("BOUNCE")
        local a = ag:CreateAnimation("Alpha")
        a:SetFromAlpha(1)
        a:SetToAlpha(0.35)
        a:SetDuration(1.1)
        a:SetSmoothing("IN_OUT")
        holder.pulse = ag
        holder:SetScript("OnShow", function(self) if UF:UnitDB("player").resting.pulse then self.pulse:Play() end end)
        holder:SetScript("OnHide", function(self) self.pulse:Stop() end)
        holder:Hide()
        frame.GUIRestingText = holder
        local tex = layer:CreateTexture(nil, "OVERLAY", nil, 2)
        tex:SetTexture([[Interface\CharacterFrame\UI-StateIcon]])
        tex:SetTexCoord(0, 0.5, 0, 0.421875)
        tex:Hide()
        frame.GUIRestingTex = tex
        frame.GUIResting = (rcfg.style == "text") and holder or tex
        if rcfg.enabled then frame.RestingIndicator = frame.GUIResting end

        -- stance / form text (StanceText.lua)
        if self.CreateStanceText then self:CreateStanceText(frame) end
    end
end

local function ToggleElement(frame, element, widgetKey, widget, enabled)
    if enabled then
        if not frame[element] then frame[element] = widget end
        if frame.guiStyled and not frame:IsElementEnabled(element) then frame:EnableElement(element) end
    else
        if frame:IsElementEnabled(element) then frame:DisableElement(element) end
        if widget then widget:Hide() end
    end
end

-- role icon "hide in combat": alpha only (no protected calls)
function UF:UpdateRoleCombat(frame, unit)
    if not frame then
        for u, f in pairs(self.frames) do self:UpdateRoleCombat(f, u) end
        return
    end
    local tex = frame.GUIRole
    local cfg = tex and self:UnitDB(unit).role
    if not cfg then return end
    tex:SetAlpha((cfg.hideInCombat and self.inCombat) and 0 or 1)
end

function UF:LayoutIndicators(frame, unit)
    local udb = self:UnitDB(unit)

    Place(frame.GUIRaid, frame, udb.raidMarker)
    ToggleElement(frame, "RaidTargetIndicator", nil, frame.GUIRaid, udb.raidMarker.enabled)

    if frame.GUILeader then
        Place(frame.GUILeader, frame, udb.leader)
        ToggleElement(frame, "LeaderIndicator", nil, frame.GUILeader, udb.leader.enabled)
    end

    if frame.GUIRole then
        local rc = udb.role
        Place(frame.GUIRole, frame, rc)
        -- the oUF secret-role fallback path reads these atlases
        local atl = GUI.Colors.ROLE_ATLAS[rc.style] or GUI.Colors.ROLE_ATLAS.modern
        frame.GUIRole.tankAtlas, frame.GUIRole.healerAtlas, frame.GUIRole.damageAtlas = atl[1], atl[2], atl[3]
        ToggleElement(frame, "GroupRoleIndicator", nil, frame.GUIRole, rc.enabled)
        if rc.enabled and frame.guiStyled and frame:IsElementEnabled("GroupRoleIndicator") and frame.GUIRole.ForceUpdate then
            frame.GUIRole:ForceUpdate()
        end
        self:UpdateRoleCombat(frame, unit)
    end

    if frame.GUICombat then
        local c = udb.combat
        Place(frame.GUICombat, frame, c)
        if c.style == "dot" then
            frame.GUICombat:SetTexture(GUI.Media.tex.glow)
            frame.GUICombat:SetVertexColor(c.color[1], c.color[2], c.color[3], 1)
        else
            frame.GUICombat:SetAtlas("UI-HUD-UnitFrame-Player-CombatIcon")
            frame.GUICombat:SetVertexColor(1, 1, 1, 1)
        end
        ToggleElement(frame, "CombatIndicator", nil, frame.GUICombat, c.enabled)
    end

    if frame.GUIRestingText then
        local r = udb.resting
        local want = (r.style == "text") and frame.GUIRestingText or frame.GUIRestingTex
        -- live style switch: swap the widget behind the oUF element
        if frame.GUIResting ~= want then
            if frame:IsElementEnabled("RestingIndicator") then frame:DisableElement("RestingIndicator") end
            frame.GUIResting:Hide()
            frame.GUIResting = want
            frame.RestingIndicator = nil
        end
        local w = frame.GUIResting
        w:ClearAllPoints()
        w:SetPoint("CENTER", frame, r.point, r.x, r.y)
        if w.text then
            T:ApplyFont(w.text, r.size, "OUTLINE")
            w.text:SetTextColor(r.color[1], r.color[2], r.color[3])
            w:SetSize(r.size * 2.4, r.size + 4)
            if w:IsShown() then
                if r.pulse then w.pulse:Play() else w.pulse:Stop(); w:SetAlpha(1) end
            end
        else
            w:SetSize(r.size, r.size)
        end
        ToggleElement(frame, "RestingIndicator", nil, w, r.enabled)
    end
end

-------------------------------------------------------------------------------
-- Portrait (2D / 3D / class icon) - attached next to the frame
-------------------------------------------------------------------------------
function UF:CreatePortrait(frame, unit)
    local mode = self:UnitDB(unit).portrait.mode
    if mode == "none" then return end
    local holder = CreateFrame("Frame", nil, frame)
    GUI:CreateBackdrop(holder)
    T:Bind(holder, function(h, th)
        GUI:SetBackdropColor(h, th:Color("panel"))
        GUI:SetBorderColor(h, th:Color("border"))
    end, "style")
    local p
    if mode == "3d" then
        p = CreateFrame("PlayerModel", nil, holder)
    else
        p = holder:CreateTexture(nil, "ARTWORK")
        if mode == "class" then p.showClass = true end
    end
    p:SetPoint("TOPLEFT", 1, -1)
    p:SetPoint("BOTTOMRIGHT", -1, 1)
    if p.SetTexCoord then p:SetTexCoord(0.12, 0.88, 0.12, 0.88) end
    frame.Portrait = p
    frame.GUIPortraitHolder = holder
    frame.GUIPortraitMode = mode
end

-- live portrait mode change: drop the old widget, build the new one
function UF:RebuildPortrait(frame, unit)
    local mode = self:UnitDB(unit).portrait.mode
    if (frame.GUIPortraitMode or "none") == mode then return end
    if frame.GUIPortraitHolder then
        if frame:IsElementEnabled("Portrait") then frame:DisableElement("Portrait") end
        frame.GUIPortraitHolder:Hide()
        frame.GUIPortraitHolder = nil
        frame.Portrait = nil
    end
    frame.GUIPortraitMode = "none"
    self:CreatePortrait(frame, unit)
    if frame.Portrait then
        self:LayoutPortrait(frame, unit)
        frame:EnableElement("Portrait")
    end
end

function UF:LayoutPortrait(frame, unit)
    local holder = frame.GUIPortraitHolder
    if not holder then return end
    local pcfg = self:UnitDB(unit).portrait
    local size = self:UnitDB(unit).height
    holder:ClearAllPoints()
    holder:SetSize(size, size)
    if pcfg.side == "RIGHT" then
        holder:SetPoint("LEFT", frame, "RIGHT", pcfg.gap, 0)
    else
        holder:SetPoint("RIGHT", frame, "LEFT", -pcfg.gap, 0)
    end
end

-------------------------------------------------------------------------------
-- Class power (combo points, holy power, chi, shards, essence) / DK runes
-------------------------------------------------------------------------------
local function ClassPowerColor(element)
    local cfg = UF:UnitDB("player").classPower
    if cfg.colorMode == "power" then return end
    local r, g, b
    if cfg.colorMode == "accent" then r, g, b = T:Accent()
    elseif cfg.colorMode == "class" then r, g, b = UF:UnitClassColor("player")
    else r, g, b = cfg.customColor[1], cfg.customColor[2], cfg.customColor[3] end
    if not r then return end
    for i = 1, #element do element[i]:SetStatusBarColor(r, g, b) end
end

function UF:CreateClassPower(frame)
    local _, class = UnitClass("player")
    local isDK = (class == "DEATHKNIGHT")
    local container = CreateFrame("Frame", nil, frame)
    container:SetHeight(8)
    local count = isDK and 6 or 10
    local bars = {}
    for i = 1, count do
        local bar = self:Bar(container)
        GUI:CreateBackdrop(bar)
        GUI:SetBackdropColor(bar, 0.06, 0.06, 0.07, 0.9)
        T:Bind(bar, function(b, th) GUI:SetBorderColor(b, th:Color("border")) end, "style")
        bars[i] = bar
    end
    bars.PostUpdateColor = ClassPowerColor
    if isDK then
        bars.colorSpec = true
        bars.sortOrder = "asc"
        if self:UnitDB("player").classPower.enabled then frame.Runes = bars end
        frame.GUIClassPowerElement = "Runes"
    else
        bars.PostUpdate = function(element, cur, max, hasCurChanged, hasMaxChanged)
            if hasMaxChanged and max and max > 0 then UF:LayoutClassPower(frame, max) end
        end
        if self:UnitDB("player").classPower.enabled then frame.ClassPower = bars end
        frame.GUIClassPowerElement = "ClassPower"
    end
    frame.GUIClassPower = bars
    frame.GUIClassPowerContainer = container
end

function UF:LayoutClassPower(frame, visibleMax)
    local cfg = self:UnitDB("player").classPower
    local bars = frame.GUIClassPower
    local container = frame.GUIClassPowerContainer
    local width = self:UnitDB("player").width
    local n = visibleMax or bars.guiMax or (frame.GUIClassPowerElement == "Runes" and 6 or 5)
    if not issecretvalue or not issecretvalue(n) then bars.guiMax = n end
    n = bars.guiMax or 5
    if n < 1 then n = 1 end
    container:ClearAllPoints()
    container:SetHeight(cfg.height)
    if cfg.position == "BOTTOM" then
        container:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, -cfg.offset)
        container:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", 0, -cfg.offset)
    else
        container:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 0, cfg.offset)
        container:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 0, cfg.offset)
    end
    local bw = (width - cfg.spacing * (n - 1)) / n
    for i = 1, #bars do
        local bar = bars[i]
        bar:ClearAllPoints()
        bar:SetSize(bw, cfg.height)
        bar:SetPoint("LEFT", container, "LEFT", (i - 1) * (bw + cfg.spacing), 0)
    end

    local element = frame.GUIClassPowerElement
    if cfg.enabled then
        if not frame[element] then frame[element] = bars end
        if frame.guiStyled and not frame:IsElementEnabled(element) then frame:EnableElement(element) end
        container:Show()
    else
        if frame:IsElementEnabled(element) then frame:DisableElement(element) end
        container:Hide()
    end
    ClassPowerColor(bars)
end

-------------------------------------------------------------------------------
-- Auras (Blizzard aura containers via oUF; secret-safe by design)
-------------------------------------------------------------------------------
-- small inset from the icon edge, pointing inwards (CENTER: none)
local function PlaceIconText(fs, point)
    point = point or "CENTER"
    local x = point:find("LEFT") and 1 or point:find("RIGHT") and -1 or 0
    local y = point:find("TOP") and -1 or point:find("BOTTOM") and 1 or 0
    fs:ClearAllPoints()
    fs:SetPoint(point, x, y)
    fs:SetJustifyH(point:find("LEFT") and "LEFT" or point:find("RIGHT") and "RIGHT" or "CENTER")
end

local function StyleAuraButton(element, button)
    if button.Icon then button.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    GUI:CreateBackdrop(button)
    GUI:SetBackdropColor(button, 0, 0, 0, 1)
    GUI:SetBorderColor(button, 0, 0, 0, 1)
    local cfg = element.guiCfg
    -- Blizzard's own countdown numbers ("Show numbers for cooldowns" CVar)
    -- ignore our font settings: our Duration text replaces them when it is
    -- on; when it is off, Blizzard's numbers stay as the fallback
    if button.Cooldown and button.Cooldown.SetHideCountdownNumbers then
        button.Cooldown:SetHideCountdownNumbers(cfg.duration and true or false)
    end
    if button.Count then
        T:ApplyTextFont(button.Count, cfg, cfg.stackSize, "OUTLINE")
        PlaceIconText(button.Count, cfg.stackPoint or "BOTTOMRIGHT")
    end
    if button.Time then
        T:ApplyTextFont(button.Time, cfg, cfg.durationSize, "OUTLINE")
        PlaceIconText(button.Time, cfg.durationPoint or "TOPLEFT")
    end
end

local function NewAuraElement(self, frame, unit, cfg, filter)
    local side = cfg.anchor == "LEFT" or cfg.anchor == "RIGHT"
    local top = cfg.anchor ~= "BOTTOM"
    local left = cfg.growth == "LEFT"
    local initial = (top and "BOTTOM" or "TOP") .. (left and "RIGHT" or "LEFT")
    local limit = self:UnitDB(unit).width
    if side then
        -- beside the frame: rows growing away from it (one row unless "per row" is set);
        -- further rows below the first (default) or above it
        left = cfg.anchor == "LEFT"
        top = cfg.rowGrow == "UP"
        initial = (top and "BOTTOM" or "TOP") .. (left and "RIGHT" or "LEFT")
    end
    limit = UF.AuraLineSize(cfg, limit)
    local ok, auras = pcall(frame.CreateAurasElement, frame, {
        initialAnchor = initial,
        growthX = left and "LEFT" or "RIGHT",
        growthY = top and "UP" or "DOWN",
        layoutLimit = limit,
    })
    if not ok or not auras then
        GUI:Debug("Auras unavailable:", tostring(auras))
        return
    end
    auras.guiCfg = cfg
    auras.size = cfg.size
    auras.elementSpacing = cfg.spacing
    auras.lineSpacing = cfg.spacing
    auras.showCount = true
    auras.showDuration = cfg.duration
    auras.durationFormatter = GUI.AuraDurationFormatter(cfg.durationFormat)
    auras.tooltipAnchor = "ANCHOR_TOP"
    auras.PostCreateButton = StyleAuraButton
    auras:AddGroup(filter, { maxFrameCount = cfg.max })
    return auras
end

function UF:CreateAuras(frame, unit)
    local udb = self:UnitDB(unit)
    if udb.debuffs.enabled then
        frame.GUIDebuffs = NewAuraElement(self, frame, unit, udb.debuffs,
            udb.debuffs.onlyPlayer and "HARMFUL|PLAYER" or "HARMFUL")
    end
    if udb.buffs.enabled then
        frame.GUIBuffs = NewAuraElement(self, frame, unit, udb.buffs,
            udb.buffs.onlyPlayer and "HELPFUL|PLAYER" or "HELPFUL")
    end
end

-- Retire an aura container: oUF keeps a reference, so make it inert instead
local function KillAuras(auras)
    if not auras then return end
    pcall(auras.SetEnabled, auras, false)
    auras:Hide()
    auras:ClearAllPoints()
    local noop = function() end
    auras.SetUnit, auras.ForceUpdate, auras.SetEnabled, auras.PostUpdate = noop, noop, noop, nil
    auras.GetUnit = function() return nil end
end

-- Aura settings change live: debounced rebuild (no reload needed)
local rebuildTimers = {}
function UF:QueueAuraRebuild(unit)
    local grp = self.GROUPS and self.GROUPS[unit]
    if grp then
        for _, u in ipairs(grp.units) do self:QueueAuraRebuild(u) end
        return
    end
    if rebuildTimers[unit] then rebuildTimers[unit]:Cancel() end
    rebuildTimers[unit] = C_Timer.NewTimer(0.35, function()
        rebuildTimers[unit] = nil
        GUI:RunOOC(function() UF:RebuildAuras(unit) end, "uf-auras-" .. unit)
    end)
end

function UF:RebuildAuras(unit)
    local frame = self.frames[unit]
    if not frame then return end
    KillAuras(frame.GUIDebuffs)
    KillAuras(frame.GUIBuffs)
    frame.GUIDebuffs, frame.GUIBuffs = nil, nil
    self:CreateAuras(frame, unit)
    self:LayoutAuras(frame, unit)
    local u = self:FrameUnit(frame)
    for _, a in ipairs({ frame.GUIDebuffs or false, frame.GUIBuffs or false }) do
        if a then
            pcall(a.SetEnabled, a, true)
            if u then pcall(a.SetUnit, a, u) end
        end
    end
    -- oUF only activates the Auras element when a container existed at spawn
    if (frame.GUIDebuffs or frame.GUIBuffs) and frame.guiStyled and not frame:IsElementEnabled("Auras") then
        frame:EnableElement("Auras")
    end
end

-- width of one aura row: "per row" icons when set, else the frame width
-- (above / below) or all icons in one row (beside the frame)
function UF.AuraLineSize(cfg, frameWidth)
    local step = (cfg.size or 20) + (cfg.spacing or 0)
    local per = tonumber(cfg.perRow) or 0
    if per > 0 then return math.min(per, cfg.max or per) * step end
    if cfg.anchor == "LEFT" or cfg.anchor == "RIGHT" then return (cfg.max or 1) * step end
    return frameWidth
end

local function PlaceAuras(auras, frame, cfg, width, side)
    if not auras then return end
    auras:ClearAllPoints()
    local line = UF.AuraLineSize(cfg, width)
    if cfg.anchor == "LEFT" or cfg.anchor == "RIGHT" then
        local w = line
        if auras.SetFlowLayoutMaximumLineSize then auras:SetFlowLayoutMaximumLineSize(w) end
        -- rows downwards: the first row at the frame's top; upwards: at its bottom
        local v = cfg.rowGrow == "UP" and "BOTTOM" or "TOP"
        -- room taken by icons on that side of the frame (arena spec / trinket)
        local dx = side and side[cfg.anchor] or 0
        if cfg.anchor == "LEFT" then
            auras:SetPoint(v .. "RIGHT", frame, v .. "LEFT", -4 - dx + cfg.x, cfg.y)
        else
            auras:SetPoint(v .. "LEFT", frame, v .. "RIGHT", 4 + dx + cfg.x, cfg.y)
        end
        auras:SetSize(math.max(w, 1), cfg.size)
        return
    end
    -- row wrap follows the frame width live (or "per row" icons)
    if auras.SetFlowLayoutMaximumLineSize then auras:SetFlowLayoutMaximumLineSize(line) end
    local top = cfg.anchor ~= "BOTTOM"
    if top then
        auras:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", cfg.x, 6 + cfg.y)
        auras:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", cfg.x, 6 + cfg.y)
    else
        auras:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", cfg.x, -6 + cfg.y)
        auras:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", cfg.x, -6 + cfg.y)
    end
    auras:SetHeight(cfg.size)
end

function UF:LayoutAuras(frame, unit)
    local udb = self:UnitDB(unit)
    local side = self.ArenaSideRoom and self:ArenaSideRoom(unit) or nil
    PlaceAuras(frame.GUIDebuffs, frame, udb.debuffs, udb.width, side)
    PlaceAuras(frame.GUIBuffs, frame, udb.buffs, udb.width, side)
end

-------------------------------------------------------------------------------
-- Dispel highlight (same technique as Party & Raid): one engine aura slot
-- per debuff type. The engine shows a slot while a matching debuff exists;
-- everything visible is built in the creation window (initializeFrame), Lua
-- never reads the debuff type (secret-safe). Modes per frame:
--   off   nothing
--   all   every debuff type - friendly units only (on enemies these would
--         mostly be your own damage-over-time effects)
--   mine  only what you can dispel (HARMFUL|RAID_PLAYER_DISPELLABLE, the
--         engine knows your dispels on Retail and WoW Forever); Poison
--         Cleansing Totem counts all poisons, like on the group frames
-- Colors: GUI.Colors:DispelColor (the Party & Raid dispel colors).
-------------------------------------------------------------------------------
local DISPEL_POISON_TOTEM = 383013

-- the look (overlay / opacity / border / icon): the Party & Raid party frames'
-- settings while "Same look as Party & Raid" is on (default), else the frame's own
local function DispelLook(unit)
    local dc = UF:UnitDB(unit).dispel
    if UF.db.dispelLikeGroup ~= false then
        local PR = GUI:GetModule("PartyRaid")
        if PR and PR.db and PR.L then
            local ok, l = pcall(PR.L, PR, "party")
            local pd = ok and type(l) == "table" and l.dispel
            if type(pd) == "table" and pd.overlay then return pd end
        end
    end
    return dc
end
UF.DispelLook = function(_, unit) return DispelLook(unit) end

local function DispelVisual(frame, button, dtype, prio, unit)
    local dc = DispelLook(unit)
    local health = frame.Health
    local r, g, b = GUI.Colors:DispelColor(dtype)
    button:SetSize(1, 1)
    if button.EnableMouse then button:EnableMouse(false) end
    -- above the health fill + absorbs, below the texts (TextLayer = health + 6)
    button:SetFrameLevel(health:GetFrameLevel() + 6 - prio)
    if dc.overlay ~= "none" then
        local ov = button:CreateTexture(nil, "ARTWORK", nil, 2)
        if dc.overlay == "fill" then
            ov:SetPoint("TOPLEFT", health:GetStatusBarTexture(), "TOPLEFT")
            ov:SetPoint("BOTTOMRIGHT", health:GetStatusBarTexture(), "BOTTOMRIGHT")
        else
            ov:SetAllPoints(health)
        end
        ov:SetTexture(dc.overlay == "gradient" and GUI.Media.tex.fadeV or GUI.Media.tex.white)
        ov:SetVertexColor(r, g, b, tonumber(dc.alpha) or 0.35)
    end
    if (tonumber(dc.border) or 0) > 0 then
        local bf = CreateFrame("Frame", nil, button)
        bf:SetAllPoints(frame)
        bf:SetFrameLevel(health:GetFrameLevel() + 7)
        GUI:CreateBackdrop(bf)
        GUI:SetBackdropColor(bf, 0, 0, 0, 0)
        GUI:SetBorderSize(bf, dc.border)
        GUI:SetBorderColor(bf, r, g, b, 1)
    end
    local ic = dc.icon
    if ic and ic.enabled then
        local it = button:CreateTexture(nil, "OVERLAY", nil, 3)
        it:SetAtlas("RaidFrame-Icon-Debuff" .. dtype)
        it:SetSize(ic.size, ic.size)
        it:SetPoint("CENTER", health, ic.point, ic.x, ic.y)
    end
end

-- "all": only on units you can help (secret answer: shown)
local function DispelGate(el)
    local frame = el.__owner
    local unit = frame and UF:FrameUnit(frame)
    local udb = el.guiUnit and UF:UnitDB(el.guiUnit)
    if not (unit and udb and udb.dispel.mode == "all") then
        el:SetAlpha(1)
        return
    end
    local can = UnitCanAssist("player", unit)
    if issecretvalue and issecretvalue(can) then el:SetAlpha(1) return end
    el:SetAlpha(can and 1 or 0)
end

function UF:DispelSig(unit)
    local mode = self:UnitDB(unit).dispel.mode
    local dc = DispelLook(unit)
    local ic = dc.icon or {}
    local parts = { mode, dc.overlay, tostring(dc.alpha), tostring(dc.border), tostring(ic.enabled),
                    tostring(ic.size), tostring(ic.point), tostring(ic.x), tostring(ic.y) }
    for _, t in ipairs(GUI.Colors.DISPEL_TYPES) do
        parts[#parts + 1] = ("%.2f,%.2f,%.2f"):format(GUI.Colors:DispelColor(t))
    end
    return table.concat(parts, "|")
end

function UF:CreateDispel(frame, unit)
    local dc = self:UnitDB(unit).dispel
    if not dc or dc.mode == "off" or not frame.CreateAurasElement then return end
    -- the Party & Raid look changes: rebuild the unit frames' highlights too
    if not UF.dispelHooked then
        local PR = GUI:GetModule("PartyRaid")
        if PR and PR.Refresh then
            UF.dispelHooked = true
            hooksecurefunc(PR, "Refresh", function()
                if UF.db.dispelLikeGroup == false then return end
                C_Timer.After(0, function()
                    for _, f in pairs(UF.frames) do
                        if f.GUIDispel and f.guiUnit and f.guiDispelSig ~= UF:DispelSig(f.guiUnit) then
                            UF:LayoutDispel(f, f.guiUnit)
                        end
                    end
                end)
            end)
        end
    end
    local ok, el = pcall(frame.CreateAurasElement, frame, { initialAnchor = "TOPLEFT" })
    if not ok or not el then return end
    el:SetAllPoints(frame.Health)
    el:SetFrameLevel(frame.Health:GetFrameLevel() + 1)
    el.disableMouse = true
    el.disableCooldown = true
    el.PostUpdate = DispelGate
    el.guiUnit = unit
    local pct = IsPlayerSpell and IsPlayerSpell(DISPEL_POISON_TOTEM)
    for prio, dtype in ipairs(GUI.Colors.DISPEL_TYPES) do
        local filter = "HARMFUL"
        if dc.mode == "mine" and not (dtype == "Poison" and pct) then filter = "HARMFUL|RAID_PLAYER_DISPELLABLE" end
        pcall(el.AddSlot, el, filter, {
            candidateFilters = { includeDispelTypes = { [dtype] = true } },
            initializeFrame = function(button) pcall(DispelVisual, frame, button, dtype, prio, unit) end,
        })
    end
    frame.GUIDispel = el
    frame.guiDispelSig = self:DispelSig(unit)
end

-- visuals are fixed at creation: rebuild when they changed (out of combat)
function UF:LayoutDispel(frame, unit)
    if frame.GUIDispel and frame.guiDispelSig == self:DispelSig(unit) then
        DispelGate(frame.GUIDispel)
        return
    end
    if not frame.GUIDispel and self:UnitDB(unit).dispel.mode == "off" then return end
    if InCombatLockdown() then
        GUI:RunOOC(function() UF:LayoutDispel(frame, unit) end, "uf-dispel-" .. unit)
        return
    end
    KillAuras(frame.GUIDispel)
    frame.GUIDispel, frame.guiDispelSig = nil, nil
    self:CreateDispel(frame, unit)
    local el = frame.GUIDispel
    if not el then return end
    local u = self:FrameUnit(frame)
    pcall(el.SetEnabled, el, true)
    if u then pcall(el.SetUnit, el, u) end
    DispelGate(el)
    -- oUF only activates the Auras element when a container existed at spawn
    if frame.guiStyled and not frame:IsElementEnabled("Auras") then frame:EnableElement("Auras") end
end
