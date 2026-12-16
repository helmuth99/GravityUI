-------------------------------------------------------------------------------
-- GravityUI - Arena enemy frames: extras on top of the boss-like group
-- (spawn / layout / castbars / auras live in UnitFrames.lua, Style.lua):
--   spec icon     GetArenaOpponentSpec + GetSpecializationInfoByID, class
--                 icon as fallback (also known before the gates open)
--   PvP trinket   C_PvP.GetArenaCrowdControlInfo after ARENA_COOLDOWNS_UPDATE.
--                 Used only while every value is plain: a secret spell ID /
--                 start / duration hides the icon (never compared or divided)
--   arena prep    the opponents' specializations before the gates open
--                 (oUF shows the frames on ARENA_PREP_OPPONENT_SPECIALIZATIONS
--                 and calls frame:PostUpdate - the spec name is shown then)
-- Retail only (WoW Forever has no arenas). Nothing here touches Blizzard's
-- arena frames: oUF disables them when our arena frames are spawned.
-------------------------------------------------------------------------------
local _, GUI = ...
local UF = GUI:GetModule("UnitFrames")
local T = GUI.Theme

local PREVIEW_TRINKET_SPELL = 336126   -- Gladiator's Medallion (test mode preview)
local PREVIEW_TRINKET_ICON = 1322720

local function Secret(v) return v ~= nil and issecretvalue and issecretvalue(v) end
local function Plain(v) if Secret(v) then return nil end return v end

local function ArenaIndex(unit)
    if type(unit) ~= "string" then return end
    return tonumber(unit:match("^arena(%d)$"))
end

-------------------------------------------------------------------------------
-- Data (every value checked for secrets before it is used)
-------------------------------------------------------------------------------
local function SpecInfo(specID)
    if type(specID) ~= "number" or specID <= 0 or type(GetSpecializationInfoByID) ~= "function" then return end
    local ok, _, name, _, icon, _, classFile = pcall(GetSpecializationInfoByID, specID)
    if not ok then return end
    icon, name, classFile = Plain(icon), Plain(name), Plain(classFile)
    if type(name) ~= "string" then name = nil end
    if type(classFile) ~= "string" then classFile = nil end
    return icon, name, classFile
end

-- icon, spec name, class file of an arena opponent (nil when unknown / secret)
local function OpponentSpec(index)
    if not index or type(GetArenaOpponentSpec) ~= "function" then return end
    local ok, specID = pcall(GetArenaOpponentSpec, index)
    if not ok then return end
    return SpecInfo(Plain(specID))
end

-- the player's own spec (test mode preview)
local function PlayerSpec()
    local C = GUI.Compat
    local id = C and C.SafeCall and C.SafeCall(C.GetSpecID) or nil
    return SpecInfo(Plain(id))
end

local function UnitClassFile(unit)
    if not unit then return end
    local ok, _, classFile = pcall(UnitClass, unit)
    classFile = ok and Plain(classFile) or nil
    if type(classFile) == "string" and classFile ~= "" then return classFile end
end

local function TrinketAPI()
    return C_PvP and type(C_PvP.GetArenaCrowdControlInfo) == "function"
end

function UF:ArenaTrinketSupported()
    return self.ARENA_SUPPORTED and TrinketAPI() and true or false
end

-- spellID, itemID, startMs, durationMs - all plain, or nil (secret / unknown).
-- Older clients returned spellID, start, duration (3 values): both handled.
local function Collect(ok, ...)
    if not ok then return 0 end
    return select("#", ...), ...
end

local function ReadCrowdControl(unit)
    if not TrinketAPI() then return end
    local n, a, b, c, d = Collect(pcall(C_PvP.GetArenaCrowdControlInfo, unit))
    if n == 0 then return end
    local spellID, itemID, start, duration
    if n >= 4 then
        spellID, itemID, start, duration = a, b, c, d
    else
        spellID, start, duration = a, b, c
    end
    if Secret(spellID) or Secret(itemID) or Secret(start) or Secret(duration) then return nil, nil, nil, nil, true end
    if type(spellID) ~= "number" then spellID = nil end
    if type(itemID) ~= "number" then itemID = nil end
    if type(start) ~= "number" then start = nil end
    if type(duration) ~= "number" then duration = nil end
    return spellID, itemID, start, duration
end

local function SpellIcon(spellID)
    if type(spellID) ~= "number" then return end
    local tex
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, t = pcall(C_Spell.GetSpellTexture, spellID)
        tex = ok and Plain(t) or nil
    end
    return tex
end

local function ItemIcon(itemID)
    if type(itemID) ~= "number" or not (C_Item and C_Item.GetItemIconByID) then return end
    local ok, t = pcall(C_Item.GetItemIconByID, itemID)
    return ok and Plain(t) or nil
end

-------------------------------------------------------------------------------
-- Widgets
-------------------------------------------------------------------------------
local function IconBox(frame)
    local box = CreateFrame("Frame", nil, frame)
    GUI:CreateBackdrop(box)
    T:Bind(box, function(b, th)
        GUI:SetBackdropColor(b, 0, 0, 0, 1)
        GUI:SetBorderColor(b, th:Color("border"))
    end, "style")
    local icon = box:CreateTexture(nil, "ARTWORK")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    box.icon = icon
    box:Hide()
    return box
end

local function ArenaPostUpdate(frame, event)
    UF:UpdateArenaExtras(frame, event)
end

function UF:CreateArenaExtras(frame, unit)
    local spec = IconBox(frame)
    local trinket = IconBox(frame)
    local cd = CreateFrame("Cooldown", nil, trinket, "CooldownFrameTemplate")
    cd:SetAllPoints(trinket.icon)
    if cd.SetDrawEdge then cd:SetDrawEdge(false) end
    if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(false) end
    trinket.cd = cd
    local prep = frame.TextLayer:CreateFontString(nil, "OVERLAY")
    prep:SetPoint("CENTER", frame.TextLayer, "CENTER", 0, 0)
    prep:SetWordWrap(false)
    prep:Hide()
    frame.GUIArena = { spec = spec, trinket = trinket, prep = prep, index = ArenaIndex(unit) }
    -- oUF calls it after every full update and during the arena prep
    frame.PostUpdate = ArenaPostUpdate
end

-- the side chain beside the frame: portrait (closest), spec icon, trinket
local function SideChain(udb)
    local size = udb.height
    local chain = { LEFT = {}, RIGHT = {} }
    local pt = udb.portrait
    if pt and pt.mode ~= "none" then
        local list = chain[pt.side == "RIGHT" and "RIGHT" or "LEFT"]
        list[#list + 1] = { key = "portrait", size = size, gap = tonumber(pt.gap) or 1 }
    end
    for _, key in ipairs({ "specIcon", "trinket" }) do
        local c = udb[key]
        if c and c.enabled then
            local list = chain[c.side == "RIGHT" and "RIGHT" or "LEFT"]
            list[#list + 1] = { key = key, size = size, gap = tonumber(c.gap) or 2 }
        end
    end
    return chain
end

-- room taken by the arena icons on each side (auras beside the frame move
-- outwards by that much; Elements.lua). Only icons beyond the frame's own
-- portrait count: aura offsets of the other frames ignore the portrait too.
function UF:ArenaSideRoom(unit)
    if not (self.IS_ARENA[unit] or unit == "arena") then return end
    local udb = self:UnitDB(unit)
    if not udb then return end
    local room = { LEFT = 0, RIGHT = 0 }
    for side, list in pairs(SideChain(udb)) do
        for _, e in ipairs(list) do
            if e.key ~= "portrait" then room[side] = room[side] + e.size + e.gap end
        end
    end
    return room
end

function UF:LayoutArenaExtras(frame, unit)
    local ax = frame.GUIArena
    if not ax then return end
    local udb = self:UnitDB(unit)
    local px = GUI:Pixel(frame)
    local widgets = { specIcon = ax.spec, trinket = ax.trinket }
    for side, list in pairs(SideChain(udb)) do
        local offset = 0
        for _, e in ipairs(list) do
            offset = offset + e.gap
            local w = widgets[e.key]
            if w then
                w:ClearAllPoints()
                w:SetSize(e.size, e.size)
                if side == "RIGHT" then
                    w:SetPoint("LEFT", frame, "RIGHT", offset, 0)
                else
                    w:SetPoint("RIGHT", frame, "LEFT", -offset, 0)
                end
                w.icon:ClearAllPoints()
                w.icon:SetPoint("TOPLEFT", px, -px)
                w.icon:SetPoint("BOTTOMRIGHT", -px, px)
            end
            offset = offset + e.size
        end
    end
    local pc = udb.prep or {}
    T:ApplyFont(ax.prep, tonumber(pc.size) or 11, "OUTLINE")
    ax.prep:SetWidth(math.max(20, math.floor(udb.width * 0.8)))
    self:UpdateArenaExtras(frame)
end

-------------------------------------------------------------------------------
-- Update
-------------------------------------------------------------------------------
local function ShowSpec(box, icon, classFile)
    if icon then
        box.icon:SetTexture(icon)
        box.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        box:Show()
    elseif classFile then
        box.icon:SetAtlas("classicon-" .. classFile)
        box.icon:SetTexCoord(0, 1, 0, 1)
        box:Show()
    else
        box:Hide()
    end
end

function UF:UpdateArenaTrinket(frame)
    local ax = frame.GUIArena
    if not ax then return end
    local udb = self:UnitDB(frame.guiUnit)
    local box = ax.trinket
    local tc = udb.trinket
    if not (tc and tc.enabled) then box:Hide() return end
    if self.testMode or frame.guiPreview then
        box.icon:SetTexture(SpellIcon(PREVIEW_TRINKET_SPELL) or PREVIEW_TRINKET_ICON)
        if not box.guiPreview then
            box.guiPreview = true
            box.cd:SetCooldown(GetTime() - 40, 120)
        end
        box:Show()
        return
    end
    if box.guiPreview then
        box.guiPreview = nil
        box.cd:Clear()
    end
    local unit = "arena" .. (ax.index or 0)
    if not ax.index or not TrinketAPI() then box:Hide() return end
    local spellID, itemID, start, duration, secret = ReadCrowdControl(unit)
    if secret then box:Hide() return end
    spellID = spellID or ax.ccSpell
    local tex = SpellIcon(spellID) or ItemIcon(itemID)
    if not tex then box:Hide() return end
    box.icon:SetTexture(tex)
    if start and duration and start > 0 and duration > 0 then
        box.cd:SetCooldown(start / 1000, duration / 1000)
    else
        box.cd:Clear()
    end
    box:Show()
end

function UF:UpdateArenaExtras(frame, event)
    local ax = frame.GUIArena
    if not ax then return end
    local udb = self:UnitDB(frame.guiUnit)
    if not udb then return end
    -- test mode and the options preview (UnitFrames\Preview.lua): own spec as sample
    local test = self.testMode or frame.guiPreview
    local unit = self:FrameUnit(frame)

    local icon, specName, classFile
    if test then
        icon, specName, classFile = PlayerSpec()
        classFile = classFile or UnitClassFile("player")
    else
        icon, specName, classFile = OpponentSpec(ax.index)
    end
    local sc = udb.specIcon
    if sc and sc.enabled then
        local cls = (sc.classFallback ~= false) and (classFile or UnitClassFile(unit)) or nil
        ShowSpec(ax.spec, icon, cls)
    else
        ax.spec:Hide()
    end

    -- arena prep: oUF passes the prep event to PostUpdate (the unit does not
    -- exist yet, the frame shows placeholder bars)
    local pc = udb.prep
    if not test and event == "ARENA_PREP_OPPONENT_SPECIALIZATIONS" and pc and pc.enabled and specName then
        local r, g, b = 1, 1, 1
        if classFile then
            local cr, cg, cb = GUI.Colors:Class(classFile)
            if cr then r, g, b = cr, cg, cb end
        end
        ax.prep:SetText(specName)
        ax.prep:SetTextColor(r, g, b)
        ax.prep:Show()
    else
        ax.prep:Hide()
    end

    if event == "ARENA_PREP_OPPONENT_SPECIALIZATIONS" and not test then
        ax.trinket:Hide()
    else
        self:UpdateArenaTrinket(frame)
    end
end

-------------------------------------------------------------------------------
-- Events: trinket (crowd control remover) cooldowns. Registered once the
-- arena frames exist; unknown events (other clients) are skipped.
-------------------------------------------------------------------------------
local eventFrame

local function FrameOf(unit)
    if type(unit) ~= "string" or Secret(unit) or not UF.IS_ARENA[unit] then return end
    return UF.frames[unit]
end

local function RequestSpell(unit)
    if C_PvP and type(C_PvP.RequestCrowdControlSpell) == "function" then
        pcall(C_PvP.RequestCrowdControlSpell, unit)
    end
end

local function OnEvent(_, event, unit, arg2)
    if event == "PLAYER_ENTERING_WORLD" then
        for _, u in ipairs(UF.ARENA_UNITS) do
            local f = UF.frames[u]
            if f and f.GUIArena then f.GUIArena.ccSpell = nil end
        end
        return
    end
    local frame = FrameOf(unit)
    if not frame or not frame.GUIArena then return end
    if event == "ARENA_CROWD_CONTROL_SPELL_UPDATE" then
        local id = Plain(arg2)
        frame.GUIArena.ccSpell = type(id) == "number" and id or nil
    elseif event == "ARENA_OPPONENT_UPDATE" then
        RequestSpell(unit)
    end
    if not UF.testMode then UF:UpdateArenaTrinket(frame) end
end

function UF:ArenaSpawned()
    if eventFrame or not TrinketAPI() then return end
    eventFrame = CreateFrame("Frame")
    for _, ev in ipairs({ "ARENA_COOLDOWNS_UPDATE", "ARENA_CROWD_CONTROL_SPELL_UPDATE", "ARENA_OPPONENT_UPDATE", "PLAYER_ENTERING_WORLD" }) do
        pcall(eventFrame.RegisterEvent, eventFrame, ev)
    end
    eventFrame:SetScript("OnEvent", OnEvent)
end
