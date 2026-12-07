-------------------------------------------------------------------------------
-- GravityUI - Combat Alerts: Combat Status
-- Short text when combat starts ("+Combat") and ends ("-Combat"): shows at
-- full alpha for the display duration, then fades out. Driven by
-- PLAYER_REGEN_DISABLED / ENABLED (plain events, nothing secret involved).
--
-- Overlaps: the Damage Meter's combat timer (Edit Mode "Combat Timer") and
-- the Data Panels "Combat" text are running fight clocks, Global Settings >
-- Combat only edits game CVars. The
-- one real duplicate is Blizzard's own floating combat text "combat state"
-- ("+Combat" / "-Combat" above the character): its CVar can be switched off
-- right on this tab.
-------------------------------------------------------------------------------
local _, GUI = ...
local CA = GUI:GetModule("CombatAlerts")
if not CA then return end

local T = GUI.Theme

local A = CA:RegisterAlert({
    key = "status", label = "Combat Status", order = 20,
    desc = "\"+Combat\" / \"-Combat\" when combat starts and ends.",
    mover = { key = "CA_Status", label = "Combat Status Text", w = 160, h = 24, default = { "CENTER", "CENTER", 0, -20 } },
    defaults = {
        enabled = true,
        enterText = "+Combat",
        leaveText = "-Combat",
        hold = 0.8,                   -- seconds at full alpha
        fade = 0.3,                   -- fade out
        font = "", outline = "global", size = 14,
        enterAccent = false,          -- "+Combat" in the theme color
        enterColor = { 0, 0.573, 0.988, 1 },
        leaveColor = { 1, 1, 1, 1 },
        strata = "HIGH",
        enterSound = "None", leaveSound = "None", soundChannel = "Master",
    },
})

-- Blizzard's floating combat text "+Combat" / "-Combat" (game setting)
A.BLIZZARD_CVARS = { "floatingCombatTextCombatState_v2", "floatingCombatTextCombatState" }

function A:Prepare()
    if self.frame then return end
    local f = CA:NewTextFrame(self:Holder())
    local ag = f:CreateAnimationGroup()
    local hold = ag:CreateAnimation("Alpha")
    hold:SetFromAlpha(1)
    hold:SetToAlpha(1)
    hold:SetOrder(1)
    local out = ag:CreateAnimation("Alpha")
    out:SetFromAlpha(1)
    out:SetToAlpha(0)
    out:SetOrder(2)
    ag:SetScript("OnFinished", function()
        f:Hide()
        f:SetAlpha(1)
        A.showing = nil
    end)
    f.anim, f.holdAnim, f.fadeAnim = ag, hold, out
    self.frame = f
end

function A:TextOf(enter)
    local db = self:DB()
    local t = enter and db.enterText or db.leaveText
    if type(t) ~= "string" or t == "" then t = enter and self.defaults.enterText or self.defaults.leaveText end
    return t
end

function A:ColorOf(enter)
    local db = self:DB()
    if enter then
        local r, g, b, a = CA.Color(db.enterColor)
        if db.enterAccent then r, g, b = T:Accent() end
        return r, g, b, a
    end
    return CA.Color(db.leaveColor)
end

function A:Style()
    local f, db = self.frame, self:DB()
    f:SetFrameStrata(CA.Strata(db.strata))
    CA:StyleText(f.text, db)
    f.holdAnim:SetDuration(math.max(0.05, db.hold or 0.8))
    f.fadeAnim:SetDuration(math.max(0.05, db.fade or 0.3))
    local w, h = CA:MeasureText(f.text, { self:TextOf(true), self:TextOf(false) })
    self:SetHolderSize(w + 16, h + 8)
end

-- one combat change: text, color, hold, fade; sound unless silent
function A:Flash(enter, silent)
    local f = self.frame
    if not f then return end
    f.anim:Stop()
    f.text:SetText(self:TextOf(enter))
    f.text:SetTextColor(self:ColorOf(enter))
    f:SetAlpha(1)
    f:Show()
    f.anim:Play()
    self.showing = enter and "enter" or "leave"
    if not silent then
        local db = self:DB()
        CA:PlaySound(enter and db.enterSound or db.leaveSound, db.soundChannel)
    end
end

-- Edit Mode: static "+Combat" sample
function A:ShowSample()
    local f = self.frame
    f.anim:Stop()
    f.text:SetText(self:TextOf(true))
    f.text:SetTextColor(self:ColorOf(true))
    f:SetAlpha(1)
    f:Show()
    self.showing = "sample"
end

function A:HideAll()
    local f = self.frame
    if not f then return end
    f.anim:Stop()
    f:Hide()
    f:SetAlpha(1)
    self.showing = nil
end

local function OnEvent(self, event)
    if GUI:IsUnlocked() then return end
    self:Flash(event == "PLAYER_REGEN_DISABLED")
end

function A:Start()
    GUI:RegisterEvent("PLAYER_REGEN_DISABLED", self, OnEvent)
    GUI:RegisterEvent("PLAYER_REGEN_ENABLED", self, OnEvent)
end

function A:Stop()
    GUI:UnregisterAllEvents(self)
    self:HideAll()
end

function A:Apply()
    if not self.frame then return end
    self:Style()
    if self:InEditMode() then
        self:ShowSample()
    elseif self.showing == "sample" then
        self:HideAll()
    end
end

-- options preview: "enter" | "leave" (plays like the real thing)
function A:Test(kind)
    self:Style()
    self:Flash(kind ~= "leave")
end

-------------------------------------------------------------------------------
-- Options (page tab "Combat Status" + Edit Mode panel)
-------------------------------------------------------------------------------
function A:Sections(L, O, edit)
    local r = O.Ref(self)
    local S = L:Section("Combat Status")
    S:Toggle("Enable combat status text", O.Get(r, "enabled"), O.Set(self, r, "enabled"),
        "A short text when combat starts and ends.")
    S:Button(nil, "Test +Combat", function() self:RunTest("enter") end)
    S:Button(nil, "Test -Combat", function() self:RunTest("leave") end)
    if not edit then S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end) end
    O.Note(S, "Not the same as the Damage Meter's combat timer or the Data Panels \"Combat\" text "
        .. "(both are running fight clocks).")

    S = L:Section("Texts")
    S:Edit("Enter combat text", O.Get(r, "enterText"), O.Set(self, r, "enterText"), true)
    S:Edit("Leave combat text", O.Get(r, "leaveText"), O.Set(self, r, "leaveText"), true)

    S = L:Section("Appearance & Timing")
    O.Font(S, self, r, 10, 60)
    S:Slider("Display duration", 0.2, 5, 0.1, O.Get(r, "hold"), O.Set(self, r, "hold"),
        "Seconds at full alpha before the fade starts.", "%.1f s")
    S:Slider("Fade duration", 0.1, 2, 0.1, O.Get(r, "fade"), O.Set(self, r, "fade"), nil, "%.1f s")
    S:Toggle("+Combat in theme color", O.Get(r, "enterAccent"), O.Set(self, r, "enterAccent"))
    S:DependsOn(S:Color("Enter combat color", O.CGet(r, "enterColor"), O.CSet(self, r, "enterColor"), true),
        function() return not r().enterAccent end)
    S:Color("Leave combat color", O.CGet(r, "leaveColor"), O.CSet(self, r, "leaveColor"), true)
    O.Strata(S, self, r)

    S = L:Section("Sound")
    O.Sound(S, self, r, "enterSound", "Enter combat sound")
    O.Sound(S, self, r, "leaveSound", "Leave combat sound")
    S:Dropdown("Sound channel", CA.CHANNELS, O.Get(r, "soundChannel"), O.Set(self, r, "soundChannel"))

    local cv = GUI.CVars and GUI.CVars:First(self.BLIZZARD_CVARS)
    if cv and not edit then
        S = L:Section("Blizzard Combat Text")
        S:Toggle("Blizzard's +Combat / -Combat", function() return GUI.CVars:GetBool(cv) end,
            function(v) GUI.CVars:Set(cv, v) end,
            "The game's own floating combat text shows \"+Combat\" / \"-Combat\" above your character too. "
            .. "Turn it off to avoid two texts (game setting, applies to every profile).")
    end
end
