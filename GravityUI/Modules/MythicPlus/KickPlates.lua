-------------------------------------------------------------------------------
-- GravityUI - Mythic+: Kick Tracker nameplate icons + focus announce
-- When the engine is SURE who kicked, that member's icon moves onto the
-- kicked enemy's nameplate (your own icon the moment you cast, onto your
-- target). It shows the interrupt cooldown (swipe + countdown) and stays on
-- the plate once ready ("last kicker of this mob") until the kicker kicks
-- another mob or the plate goes away. Ready kickers sit nearest the plate.
-- Hosts: GravityUI nameplates (health bar) when that module runs, otherwise
-- Blizzard's / another addon's base plate (forbidden plates show nothing).
-- Icons are parented to our own frame and only anchored to the plate.
-------------------------------------------------------------------------------
local _, GUI = ...
local MP = GUI:GetModule("MythicPlus")
if not MP or not MP.KE then return end

local T = GUI.Theme
local KD, KE = MP.KD, MP.KE
local PlainNumber, Plain = MP.PlainNumber, MP.Plain

local KP = { icons = {} }
MP.KP = KP

local function PDB() return MP:KickDB().plates end

local lift = CreateFrame("Frame", "GravityUI_KickPlateIcons", UIParent)
lift:SetFrameStrata("HIGH")
lift:SetSize(1, 1)
lift:SetPoint("CENTER")
lift:Hide()                -- shown by KP:Refresh only while live / preview

-------------------------------------------------------------------------------
-- Plate host for a nameplate token
-------------------------------------------------------------------------------
function KP:Host(unit)
    if not unit then return nil end
    local NP = GUI:GetModule("Nameplates")
    if NP and NP:IsEnabled() and type(NP.plates) == "table" then
        for frame in pairs(NP.plates) do
            if frame.unit == unit and frame.IsShown and frame:IsShown() then
                return frame.Health or frame, true
            end
        end
    end
    local base = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit)
    if base and not (base.IsForbidden and base:IsForbidden()) then return base, false end
    return nil
end

local function Hostile(unit)
    local v = UnitCanAttack("player", unit)
    if MP.Secret(v) then return true end
    return v and true or false
end

-------------------------------------------------------------------------------
-- Icons
-------------------------------------------------------------------------------
local function NewIcon()
    local f = CreateFrame("Frame", nil, lift)
    GUI:CreateBackdrop(f)
    GUI:SetBackdropColor(f, 0, 0, 0, 1)
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    f.cd:SetHideCountdownNumbers(true)
    f.cd:SetDrawEdge(false)
    f.top = CreateFrame("Frame", nil, f)
    f.top:SetAllPoints()
    f.time = f.top:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(f.time, 11, "OUTLINE")   -- a font before any SetText
    f:Hide()
    return f
end

function KP:Icon(key)
    local f = self.icons[key]
    if not f then
        f = NewIcon()
        self.icons[key] = f
    end
    return f
end

local function SetPicture(f)
    local db = PDB()
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if db.style == "class" and f.class then
        f.tex:SetTexCoord(0, 1, 0, 1)
        f.tex:SetAtlas("classicon-" .. f.class:lower())
    elseif db.style == "spec" and f.specIcon then
        f.tex:SetTexture(f.specIcon)
    else
        f.tex:SetTexture(KD.Icon(f.kick))
    end
end

function KP:Style(f)
    local db = PDB()
    local size = db.size
    f:SetSize(size, size)
    local px = GUI:Pixel(UIParent)
    f.tex:ClearAllPoints()
    f.tex:SetPoint("TOPLEFT", px, -px)
    f.tex:SetPoint("BOTTOMRIGHT", -px, px)
    f.cd:ClearAllPoints()
    f.cd:SetAllPoints(f.tex)
    f.cd:SetDrawSwipe(db.swipe)
    SetPicture(f)
    if db.classBorder and f.class then
        GUI:SetBorderColor(f, MP.ClassColor(f.class))
    else
        GUI:SetBorderColor(f, 0, 0, 0, 1)
    end
    T:ApplyTextFont(f.time, db.timer, nil, "OUTLINE")
    f.time:ClearAllPoints()
    local p = db.timerPos or "CENTER"
    f.time:SetPoint(p, f, p, db.timerX, db.timerY)
    f.top:SetFrameLevel(f.cd:GetFrameLevel() + 2)
end

function KP:Cooldown(f)
    if f.previewStart then return f.previewStart, f.previewDur end
    if f.unit then return KE:Cooldown(f.unit) end
    return nil
end

function KP:UpdateIcon(f, now)
    local start, dur = self:Cooldown(f)
    local db = PDB()
    if start and dur and now < start + dur then
        local rem = start + dur - now
        f.time:SetText(rem < 10 and ("%.1f"):format(rem) or tostring(math.ceil(rem)))
        f.time:SetShown(db.showTimer)
        f.tex:SetDesaturated(db.desaturate)
        if f.cdStart ~= start then
            f.cdStart = start
            f.cd:SetCooldown(start, dur)
        end
        return true
    end
    f.time:SetText("")
    f.tex:SetDesaturated(false)
    if f.cdStart then
        f.cdStart = nil
        f.cd:Clear()
    end
    return false
end

-- place every icon of one plate in a row (ready ones nearest the plate)
function KP:LayoutPlate(plate)
    if not plate then return end
    local list = {}
    for _, f in pairs(self.icons) do
        if f.plate == plate then list[#list + 1] = f end
    end
    if #list == 0 then return end
    local host, ours = self:Host(plate)
    if not host then
        for _, f in ipairs(list) do f:Hide() end
        return
    end
    local now = GetTime()
    table.sort(list, function(a, b)
        local ra, rb = not self:Cooldown(a), not self:Cooldown(b)
        if ra ~= rb then return ra end
        return (a.arrival or 0) < (b.arrival or 0)
    end)
    local db = PDB()
    local x, y = db.x, db.y
    if not ours then x, y = db.otherX, db.otherY end
    local size, gap = db.size, 2
    local total = #list * size + (#list - 1) * gap
    for i, f in ipairs(list) do
        -- our own plates may host the icons; foreign plates are only anchored to
        if db.onTop or not ours then
            f:SetParent(lift)
            f:SetIgnoreParentScale(false)
            f:SetScale(1)
            f:SetFrameStrata("HIGH")
        else
            f:SetParent(host)
            f:SetIgnoreParentScale(true)
            f:SetScale(UIParent:GetEffectiveScale())
            f:SetFrameLevel((host:GetFrameLevel() or 1) + 20)
        end
        self:Style(f)
        f:ClearAllPoints()
        local prev = list[i - 1]
        local a = db.anchor
        if a == "RIGHT" then
            if prev then f:SetPoint("LEFT", prev, "RIGHT", gap, 0) else f:SetPoint("LEFT", host, "RIGHT", x, y) end
        elseif a == "TOP" then
            if prev then f:SetPoint("LEFT", prev, "RIGHT", gap, 0) else f:SetPoint("BOTTOMLEFT", host, "TOP", x - total / 2, y + 2) end
        elseif a == "BOTTOM" then
            if prev then f:SetPoint("LEFT", prev, "RIGHT", gap, 0) else f:SetPoint("TOPLEFT", host, "BOTTOM", x - total / 2, y - 2) end
        else
            if prev then f:SetPoint("RIGHT", prev, "LEFT", -gap, 0) else f:SetPoint("RIGHT", host, "LEFT", x, y) end
        end
        self:UpdateIcon(f, now)
        f:Show()
    end
    if KP.SetRunning then KP.SetRunning(true) else self.running = true end
end

function KP:Drop(f)
    f.plate = nil
    f.previewStart, f.previewDur = nil, nil
    f:Hide()
end

function KP:DropPlate(plate)
    for _, f in pairs(self.icons) do
        if f.plate == plate then self:Drop(f) end
    end
end

function KP:DropAll()
    for _, f in pairs(self.icons) do self:Drop(f) end
end

function KP:RelayoutAll()
    local seen = {}
    for _, f in pairs(self.icons) do
        if f.plate and not seen[f.plate] then
            seen[f.plate] = true
            self:LayoutPlate(f.plate)
        end
    end
end

local acc = 0
local changed = {}
-- the countdown driver is its own frame, shown only while an icon counts down
-- (the lift frame stays shown whenever live: it parents the icons)
local ticker = CreateFrame("Frame")
ticker:Hide()
local function SetRunning(on)
    KP.running = on and true or false
    ticker:SetShown(KP.running and lift:IsShown())
end
KP.SetRunning = SetRunning

ticker:SetScript("OnUpdate", function(_, elapsed)
    if not KP.running then ticker:Hide() return end
    acc = acc + elapsed
    if acc < 0.1 then return end
    acc = 0
    local now, any = GetTime(), false
    wipe(changed)
    for _, f in pairs(KP.icons) do
        if f.plate and f:IsShown() then
            local was = f.cdStart ~= nil
            local on = KP:UpdateIcon(f, now)
            any = any or on
            if was ~= on then changed[f.plate] = true end
        end
    end
    for plate in pairs(changed) do KP:LayoutPlate(plate) end   -- ready ones move nearer
    SetRunning(any)
end)

-------------------------------------------------------------------------------
-- Engine callbacks
-------------------------------------------------------------------------------
local handlers = {}

function handlers.kick(plate, kicker)
    if not (plate and kicker) then return end
    local m = KE:Member(kicker)
    if not (m and m.kick) then return end
    if not Hostile(plate) then return end
    local f = KP:Icon(m.guid or kicker)
    local old = f.plate
    f.plate, f.unit, f.class, f.kick, f.specIcon, f.arrival = plate, kicker, m.class, m.kick, m.specIcon, GetTime()
    f.previewStart, f.previewDur = nil, nil
    if old and old ~= plate then KP:LayoutPlate(old) end
    KP:LayoutPlate(plate)
end

function handlers.cooldown(unit)
    local m = KE:Member(unit)
    local f = m and KP.icons[m.guid or unit]
    if f and f.plate then KP:LayoutPlate(f.plate) end
end

function handlers.roster()
    local keep = {}
    for _, unit in ipairs(KE.GROUP) do
        local m = KE:Member(unit)
        if m and m.guid then keep[m.guid] = unit end
    end
    for key, f in pairs(KP.icons) do
        if f.unit and not keep[key] then KP:Drop(f)
        elseif keep[key] then f.unit = keep[key] end
    end
end

-------------------------------------------------------------------------------
-- Preview: sample icons on your target's plate
-------------------------------------------------------------------------------
function KP:ShowPreview()
    self:DropAll()
    local plate = KE:TargetPlate()
    if not (plate and Hostile(plate)) then return end
    local now = GetTime()
    local a = self:Icon("preview1")
    a.plate, a.unit, a.class, a.kick, a.arrival = plate, nil, "WARRIOR", 6552, now
    local b = self:Icon("preview2")
    b.plate, b.unit, b.class, b.kick, b.arrival = plate, nil, "MAGE", 2139, now + 0.01
    b.previewStart, b.previewDur = now - 11, 20
    self:LayoutPlate(plate)
end

-------------------------------------------------------------------------------
-- Focus announce at ready checks (Mythic dungeons, before the key starts)
-------------------------------------------------------------------------------
KP.DEFAULT_ANNOUNCE = "My focus kick is {marker}"

function KP:AnnounceText()
    local k = MP:KickDB()
    local n = tonumber(k.focusMarker) or 0
    if n < 1 or n > 8 then return nil end
    local text = (k.announceText and k.announceText ~= "") and k.announceText or self.DEFAULT_ANNOUNCE
    return (text:gsub("{marker}", "{rt" .. n .. "}"))
end

function KP:OnReadyCheck()
    local k = MP:KickDB()
    if not (MP:IsEnabled() and k.enabled) then return end
    local text = self:AnnounceText()
    if not text or not IsInGroup() or IsInRaid() then return end
    local _, itype, diff = GetInstanceInfo()
    if Plain(itype) ~= "party" or PlainNumber(diff) ~= 23 or MP:KeyActive() then return end
    local channel = (LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)) and "INSTANCE_CHAT" or "PARTY"
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
    if send then pcall(send, text, channel) end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
local function OnPlateRemoved(_, _, unit) KP:DropPlate(unit) end
local function OnTargetChanged() KP:ShowPreview() end
local function OnReadyCheck() KP:OnReadyCheck() end

function KP:Refresh()
    local k = MP:KickDB()
    local wanted = MP:IsEnabled() and k.enabled
    local platesOn = wanted and k.plates.show
    local preview = platesOn and MP:PreviewKick() and not MP:Filtered(MP.KICK_MOVER)
    local live = platesOn and not MP:PreviewKick() and MP:KickAllowed()
    if live then KE:Subscribe(KP, handlers) else KE:Unsubscribe(KP) end
    local map = {}
    if live or preview then map.NAME_PLATE_UNIT_REMOVED = OnPlateRemoved end
    if preview then map.PLAYER_TARGET_CHANGED = OnTargetChanged end
    if wanted and (tonumber(k.focusMarker) or 0) > 0 then map.READY_CHECK = OnReadyCheck end
    MP:SetEvents(KP, map)
    if preview then
        self:ShowPreview()
    elseif self.icons.preview1 then
        self:Drop(self.icons.preview1)
        self:Drop(self.icons.preview2)
    end
    if not (live or preview) then self:DropAll() end
    lift:SetShown(live or preview)
    SetRunning(self.running)
    self:RelayoutAll()
end

function KP:Disable()
    KE:Unsubscribe(KP)
    MP:SetEvents(KP, nil)
    self:DropAll()
    lift:Hide()
    SetRunning(false)
end
