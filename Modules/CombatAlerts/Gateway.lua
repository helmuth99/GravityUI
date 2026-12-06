-------------------------------------------------------------------------------
-- GravityUI - Combat Alerts: Gateway Usable
-- "Gateway usable!" while you stand in range of a Demonic Gateway. The game
-- has no event for that: the Gateway Control Shard (item 188152, a
-- Mythic+ / raid consumable every class can carry) becomes usable while a
-- gateway is in reach. A light ticker reads that state, and only while the
-- alert is on, the shard is in your bags and (optionally) you are in a
-- group. Same idea as GravityUI v1's "Gateway Usable" text.
--
-- Midnight 12.x: the item answers go through Bool / Plain (a secret answer
-- counts as "not usable"); nothing protected is called.
-------------------------------------------------------------------------------
local _, GUI = ...
local CA = GUI:GetModule("CombatAlerts")
if not CA then return end
-- Forever: no Demonic Gateway / Gateway Control Shard - the alert is not registered
if GUI.isForever then return end

local Plain, Bool, Call = CA.Plain, CA.Bool, CA.Call

local SHARD = 188152
local TICK = 0.3

local A = CA:RegisterAlert({
    key = "gateway", label = "Gateway", order = 45,
    desc = "\"Gateway usable!\" while a Demonic Gateway is in reach (Gateway Control Shard in your bags).",
    mover = { key = "CA_Gateway", label = "Gateway Usable", w = 240, h = 36, default = { "CENTER", "CENTER", 0, 250 } },
    defaults = {
        enabled = false,
        onlyGroup = true,             -- v1: only while in a group
        text = "Gateway usable!",
        font = "", outline = "global", size = 28,
        color = { 0.2, 1, 0.4, 1 },
        pulse = true,
        strata = "HIGH",
        sound = "None", soundChannel = "Master",
    },
})

function A:Prepare()
    if self.frame then return end
    self.frame = CA:NewTextFrame(self:Holder())
end

function A:TextOf()
    local t = self:DB().text
    if type(t) ~= "string" or t == "" then t = self.defaults.text end
    return t
end

function A:Style()
    local f, db = self.frame, self:DB()
    f:SetFrameStrata(CA.Strata(db.strata))
    CA:StyleText(f.text, db)
    f.text:SetTextColor(CA.Color(db.color, { 0.2, 1, 0.4, 1 }))
    f.text:SetText(self:TextOf())
    local w, h = CA:MeasureText(f.text, { self:TextOf() })
    self:SetHolderSize(w + 16, h + 8)
end

function A:ShowText(static)
    local f = self.frame
    f.pulse:Stop()
    f:SetAlpha(1)
    f:Show()
    if self:DB().pulse and not static then f.pulse:Play() end
end

function A:HideText()
    local f = self.frame
    if not f then return end
    f.pulse:Stop()
    f:Hide()
    f:SetAlpha(1)
    self.showing = nil
end

-------------------------------------------------------------------------------
-- Detection
-------------------------------------------------------------------------------
local function HasShard()
    local n = C_Item and C_Item.GetItemCount and Plain(Call(C_Item.GetItemCount, SHARD))
    return (tonumber(n) or 0) > 0
end

local function ShardUsable()
    local fn = (C_Item and C_Item.IsUsableItem) or rawget(_G, "IsUsableItem")
    return Bool(Call(fn, SHARD), false)
end

function A:Check()
    if GUI:IsUnlocked() then return end
    local usable = ShardUsable()
    if usable and not self.usable then
        self:ShowText()
        self.showing = "real"
        local db = self:DB()
        CA:PlaySound(db.sound, db.soundChannel, "gateway", 2)
    elseif not usable and self.usable then
        self:HideText()
    end
    self.usable = usable
end

function A:StopTicker()
    if self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end
    self.usable = false
    if self.showing == "real" then self:HideText() end
end

-- gateways come from warlocks of the own group (or yourself)
local function WarlockAround()
    if CA.class == "WARLOCK" then return true end
    local raid = IsInRaid()
    local n = raid and GetNumGroupMembers() or (GetNumSubgroupMembers and GetNumSubgroupMembers() or 0)
    for i = 1, n do
        local _, class = UnitClass((raid and "raid" or "party") .. i)
        if Plain(class) == "WARLOCK" then return true end
    end
    return false
end

-- the ticker only runs while it can find anything
function A:Evaluate()
    if self.warlock == nil then self.warlock = WarlockAround() end
    local want = self.running and not GUI:IsUnlocked()
        and (not self:DB().onlyGroup or IsInGroup())
        and self.warlock
        and HasShard()
    if want and not self.ticker then
        self.ticker = C_Timer.NewTicker(TICK, function() A:Check() end)
        self:Check()
    elseif not want and self.ticker then
        self:StopTicker()
    end
end

local function OnEvent(self, event)
    if event ~= "BAG_UPDATE_DELAYED" then self.warlock = nil end   -- roster / zone: ask again
    self:Evaluate()
end

function A:Start()
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "BAG_UPDATE_DELAYED" }) do
        GUI:RegisterEvent(e, self, OnEvent)
    end
end

function A:Stop()
    GUI:UnregisterAllEvents(self)
    self:StopTicker()
    self:HideText()
end

function A:Apply()
    if not self.frame then return end
    self:Style()
    if self:InEditMode() then
        self:StopTicker()
        self:ShowText(true)
        self.showing = "sample"
    elseif self.showing == "sample" or self.showing == "test" then
        self:HideText()
    end
    self:Evaluate()
end

-- options preview: 4 seconds, like the real thing
function A:Test()
    self:Style()
    self:ShowText()
    self.showing = "test"
    local db = self:DB()
    CA:PlaySound(db.sound, db.soundChannel)
    local token = {}
    self.testToken = token
    C_Timer.After(4, function()
        if A.testToken == token and A.showing == "test" then A:HideText() end
    end)
end

-------------------------------------------------------------------------------
-- Options (page tab "Gateway" + Edit Mode panel)
-------------------------------------------------------------------------------
function A:Sections(L, O, edit)
    local r = O.Ref(self)
    local S = L:Section("Gateway Usable")
    S:Toggle("Enable gateway alert", O.Get(r, "enabled"), O.Set(self, r, "enabled"),
        "Shows a text while a Demonic Gateway is in reach.")
    S:Button(nil, "Preview", function() self:RunTest() end)
    if not edit then S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end) end
    S:Toggle("Only in a group", O.Get(r, "onlyGroup"), O.Set(self, r, "onlyGroup"))
    S:Custom(nil, O.Status(S, function()
        if HasShard() then return "|cff40ff70Gateway Control Shard found in your bags.|r" end
        return "|cffffb040No Gateway Control Shard in your bags - the alert needs it (item " .. SHARD .. ").|r"
    end), true)
    O.Note(S, "The game has no gateway event: the Gateway Control Shard becomes usable near a gateway, "
        .. "so it has to be in your bags.")

    S = L:Section("Text")
    S:Edit("Text", O.Get(r, "text"), O.Set(self, r, "text"), true)
    S:Color("Text color", O.CGet(r, "color"), O.CSet(self, r, "color"), true)
    S:Toggle("Pulse", O.Get(r, "pulse"), O.Set(self, r, "pulse"))
    O.Font(S, self, r, 12, 64)
    S:Dropdown("Frame strata", CA.STRATA, O.Get(r, "strata"), O.Set(self, r, "strata"))

    S = L:Section("Sound")
    O.Sound(S, self, r, "sound", "Sound", "Plays when a gateway comes into reach.")
    S:Dropdown("Sound channel", CA.CHANNELS, O.Get(r, "soundChannel"), O.Set(self, r, "soundChannel"))
end

