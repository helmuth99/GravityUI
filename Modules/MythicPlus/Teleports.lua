-------------------------------------------------------------------------------
-- GravityUI - Mythic+: Teleporter (Mythic+ tab of the Group Finder)
-- Every dungeon icon of Blizzard's Challenges frame becomes clickable: a
-- secure overlay button casts that dungeon's teleport. Plus a short dungeon
-- label and an optional Great Vault button.
-- Taint rules: overlays are our own SecureActionButtons, created and changed
-- only out of combat (GUI:RunOOC); nothing is written onto Blizzard frames
-- (icon -> overlay lives in a weak table); hooks are hooksecurefunc /
-- HookScript only. Blizzard's tooltip of the icon is shown through its own
-- OnEnter script.
-------------------------------------------------------------------------------
local _, GUI = ...
local MP = GUI:GetModule("MythicPlus")
if not MP or not MP.Dungeons then return end

local U = GUI.Utils
local T = GUI.Theme
local D = MP.Dungeons

local TP = {}
MP.Teleporter = TP

local overlays = U.WeakTable()   -- Blizzard dungeon icon -> our overlay button

local function DB() return MP:DB().teleports end

local function Active() return MP:IsEnabled() and DB().enabled end

local function Highlight(o, sid)
    local hl = o.hl
    if not D.Known(sid) then hl:SetVertexColor(1, 0.2, 0.2, 0.3)
    elseif D.Cooldown(sid) then hl:SetVertexColor(1, 0.8, 0, 0.3)
    else hl:SetVertexColor(0.3, 1, 0.5, 0.3) end
    hl:Show()
end

local function NewOverlay(icon)
    local o = CreateFrame("Button", nil, icon, "SecureActionButtonTemplate")
    o:SetAllPoints(icon)
    o:SetFrameLevel(icon:GetFrameLevel() + 10)
    o:RegisterForClicks("AnyUp", "AnyDown")
    o:SetAttribute("type", "spell")
    o.hl = o:CreateTexture(nil, "OVERLAY")
    o.hl:SetTexture(GUI.Media.tex.white)
    o.hl:SetAllPoints()
    o.hl:Hide()
    o.label = o:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(o.label, 12, "OUTLINE")   -- a font before any SetText
    o.label:SetPoint("CENTER", 0, 0)
    o:SetScript("OnEnter", function(self)
        local sid = self:GetAttribute("spell")
        if sid and DB().highlight then Highlight(self, sid) end
        local fn = icon:GetScript("OnEnter")
        if fn then pcall(fn, icon) end
        if sid and GameTooltip:IsOwned(icon) then
            if not D.Known(sid) then GameTooltip:AddLine("Teleport not learned", 1, 0.3, 0.3)
            elseif D.Cooldown(sid) then GameTooltip:AddLine("Teleport on cooldown", 1, 0.8, 0)
            else GameTooltip:AddLine("Click: teleport to the dungeon", 0.3, 1, 0.5) end
            GameTooltip:Show()
        end
    end)
    o:SetScript("OnLeave", function(self)
        self.hl:Hide()
        local fn = icon:GetScript("OnLeave")
        if fn then pcall(fn, icon) else GameTooltip:Hide() end
    end)
    overlays[icon] = o
    return o
end

-- icon.mapID is Blizzard's plain field (read only)
local function IconMap(icon)
    local ok, id = pcall(function() return icon.mapID end)
    return ok and MP.PlainNumber(id) or nil
end

function TP:UpdateIcons()
    local cf = _G.ChallengesFrame
    if not (cf and type(cf.DungeonIcons) == "table") then return end
    GUI:RunOOC(function()
        local on = Active()
        local db = DB()
        for _, icon in ipairs(cf.DungeonIcons) do
            local map = IconMap(icon)
            local sid = on and map and D.Spell(map) or nil
            local o = overlays[icon]
            if sid then
                o = o or NewOverlay(icon)
                o:SetAttribute("spell", sid)
                o:Show()
                if db.labels then
                    T:ApplyTextFont(o.label, db.label, nil, "OUTLINE")
                    local short = D.Short(map)
                    o.label:SetText(short)
                    o.label:Show()
                else
                    o.label:Hide()
                end
            elseif o then
                o:SetAttribute("spell", nil)
                o:Hide()
            end
        end
        TP:UpdateVault()
    end, "mp:teleporter")
end

-------------------------------------------------------------------------------
-- Great Vault button (plain button; opens Blizzard's vault out of combat)
-------------------------------------------------------------------------------
local function ToggleVault()
    if InCombatLockdown() then return end
    if C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_WeeklyRewards") end
    local f = _G.WeeklyRewardsFrame
    if not f then return end
    if f:IsShown() then HideUIPanel(f) else ShowUIPanel(f) end
end

function TP:UpdateVault()
    local cf = _G.ChallengesFrame
    if not cf then return end
    local want = Active() and DB().vault
    if not want then
        if self.vault then self.vault:Hide() end
        return
    end
    local b = self.vault
    if not b then
        b = CreateFrame("Button", nil, cf)
        b:SetSize(120, 22)
        b:SetPoint("TOPLEFT", cf, "TOPLEFT", 8, -8)
        b:SetFrameLevel(cf:GetFrameLevel() + 20)
        GUI:Style(b, "control")
        b.accent = b:CreateTexture(nil, "ARTWORK")
        b.accent:SetTexture(GUI.Media.tex.white)
        b.accent:SetPoint("TOPLEFT")
        b.accent:SetPoint("BOTTOMLEFT")
        b.accent:SetWidth(2)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetTexture("Interface\\Icons\\inv_chest_blue")
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.icon:SetSize(14, 14)
        b.icon:SetPoint("LEFT", 8, 0)
        b.text = b:CreateFontString(nil, "OVERLAY")
        T:ApplyFont(b.text, 11)
        b.text:SetPoint("LEFT", b.icon, "RIGHT", 5, 0)
        b.text:SetText("Great Vault")
        b:SetScript("OnClick", ToggleVault)
        b:SetScript("OnEnter", function(s)
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOMRIGHT")
            GameTooltip:AddLine("Great Vault", 1, 1, 1)
            local ok, has = pcall(function() return C_WeeklyRewards and C_WeeklyRewards.HasAvailableRewards and C_WeeklyRewards.HasAvailableRewards() end)
            if ok and MP.Bool(has) then GameTooltip:AddLine("Rewards available!", 0.3, 1, 0.3) end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        self.vault = b
    end
    local r, g, bl = T:Accent()
    b.accent:SetVertexColor(r, g, bl, 1)
    b.text:SetTextColor(r, g, bl)
    b:Show()
end

-------------------------------------------------------------------------------
-- Hooks (installed once Blizzard_ChallengesUI exists)
-------------------------------------------------------------------------------
function TP:Hook()
    local cf = _G.ChallengesFrame
    if self.hooked or not cf then return end
    self.hooked = true
    if type(cf.Update) == "function" then
        hooksecurefunc(cf, "Update", function() if MP:IsEnabled() then TP:UpdateIcons() end end)
    end
    cf:HookScript("OnShow", function() if MP:IsEnabled() then TP:UpdateIcons() end end)
end

function TP:Refresh()
    if not self.watching then
        self.watching = true
        GUI:RegisterEvent("ADDON_LOADED", TP, function(_, _, name)
            if name == "Blizzard_ChallengesUI" then TP:Hook(); TP:UpdateIcons() end
        end)
        GUI:RegisterEvent("SPELLS_CHANGED", TP, function()
            if not InCombatLockdown() and D.LearnFromSpellbook() > 0 then TP:UpdateIcons() end
        end)
    end
    -- the spellbook scan runs once here; SPELLS_CHANGED covers later changes
    if not self.learned and not InCombatLockdown() then
        self.learned = true
        D.LearnFromSpellbook()
    end
    self:Hook()
    self:UpdateIcons()
end

function TP:Disable()
    GUI:UnregisterAllEvents(TP)
    self.watching = false
    self:UpdateIcons()   -- module off: overlays hide (out of combat)
end
