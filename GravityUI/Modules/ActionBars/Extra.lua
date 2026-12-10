-------------------------------------------------------------------------------
-- GravityUI - Action Bars: extra action button + zone ability, vehicle
-- leave button, micro menu and bag bar.
--
-- Blizzard-owned frames are never given fields or replaced methods. They are
-- moved with the plain widget methods (AB:Base()) because Edit Mode systems
-- override SetPoint / ClearAllPoints / SetParent in Lua, and calling those
-- overrides from addon code taints the anchor pass.
-------------------------------------------------------------------------------
local _, GUI = ...
local AB = GUI:GetModule("ActionBars")
local T = GUI.Theme

local issecretvalue = issecretvalue or function() return false end

-- WoW Forever has no extra action bar / zone ability: Blizzard's frames there
-- are left alone completely (no mover, no hooks, no keybind mirror).
local NO_EXTRA = not GUI:HasFeature("extraActionBar")
AB.NO_EXTRA = NO_EXTRA

-------------------------------------------------------------------------------
-- Flat skin for Blizzard-owned buttons (extra action / zone ability)
-------------------------------------------------------------------------------
function AB:SkinBlizzardButton(btn, on)
    if not btn then return end
    local fd = self:FD(btn)
    local icon = btn.icon or btn.Icon
    if on then
        if not fd.skinned then
            fd.skinned = true
            GUI:CreateBackdrop(btn)
        end
        local nt = btn.GetNormalTexture and btn:GetNormalTexture()
        if nt then nt:SetAlpha(0) end
        local px = GUI:Pixel(btn)
        GUI:SetBackdropColor(btn, T:Color("bg"))
        GUI:SetBorderSize(btn, 1)
        GUI:SetBorderColor(btn, T:Color("border"))
        GUI:GetBackdrop(btn).bg:Show()
        if icon then
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            icon:ClearAllPoints()
            icon:SetPoint("TOPLEFT", btn, "TOPLEFT", px, -px)
            icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -px, px)
        end
    elseif fd.skinned then
        local bd = GUI:GetBackdrop(btn)
        if bd then
            bd.bg:Hide()
            GUI:SetBorderSize(btn, 0)
        end
        local nt = btn.GetNormalTexture and btn:GetNormalTexture()
        if nt then nt:SetAlpha(1) end
        if icon then icon:SetTexCoord(0, 1, 0, 1) end
    end
end

-------------------------------------------------------------------------------
-- Extra action button + zone ability (one Blizzard container holds both)
-------------------------------------------------------------------------------
local function ZoneButton()
    local zf = _G.ZoneAbilityFrame
    if not zf then return nil end
    if zf.SpellButton then return zf.SpellButton end
    local container = zf.SpellButtonContainer
    if container and container.EnumerateActive then
        for btn in container:EnumerateActive() do return btn end
    end
    return nil
end

local function ForEachZoneButton(fn)
    local zf = _G.ZoneAbilityFrame
    if not zf then return end
    if zf.SpellButton then fn(zf.SpellButton) return end
    local container = zf.SpellButtonContainer
    if container and container.EnumerateActive then
        for btn in container:EnumerateActive() do fn(btn) end
    end
end

-- ExtraActionBarFrame is a 256x128 mouse-enabled frame that the container
-- parents above our bars. Only ExtraActionButton1 needs the mouse; the rest
-- swallows clicks and hover on our buttons underneath. Blizzard's secure code
-- turns its mouse back on in combat -> off again after every combat.
function AB:FixExtraMouse()
    if NO_EXTRA then return end
    if not self.db.extra.enabled or InCombatLockdown() then return end
    local f = _G.ExtraActionBarFrame
    if f and f.IsMouseEnabled and f:IsMouseEnabled() then f:EnableMouse(false) end
end

function AB:StyleExtra()
    if NO_EXTRA then return end
    local cfg = self.db.extra
    local eab = _G.ExtraActionButton1
    if eab then
        if eab.style then eab.style:SetAlpha(cfg.hideArtwork and 0 or 1) end
        self:SkinBlizzardButton(eab, cfg.skin)
    end
    local zf = _G.ZoneAbilityFrame
    if zf and zf.Style then zf.Style:SetAlpha(cfg.zoneHideArtwork and 0 or 1) end
    ForEachZoneButton(function(btn)
        local art = btn.Style or btn.NormalTexture
        if art and art.SetAlpha then art:SetAlpha(cfg.zoneHideArtwork and 0 or 1) end
        AB:SkinBlizzardButton(btn, cfg.skin)
    end)
end

-- Hotkey + cooldown of ExtraActionButton1. Written AFTER Blizzard's update
-- and only when a key exists (Blizzard blanks it while GetBindingKey is nil).
function AB:RefreshExtraButton()
    if NO_EXTRA then return end
    local eab = _G.ExtraActionButton1
    if not eab or not self.db.extra.enabled then return end
    local cfg = self.db.extra
    local hk = eab.HotKey
    if hk then
        local key = GetBindingKey("EXTRAACTIONBUTTON1")
        if key and cfg.hotkey then
            hk:SetText(self:FormatKey(key))
            self:ApplyFont(hk, cfg.hotkeySize or 12)
            hk:ClearAllPoints()
            hk:SetPoint("TOPRIGHT", eab, "TOPRIGHT", -2, -3)
            hk:SetTextColor(1, 1, 1, 1)
            hk:SetAlpha(1)
            hk:Show()
        elseif not cfg.hotkey then
            hk:SetAlpha(0)
        end
    end
    self:ForceCooldownPaint(eab)
    self:UpdateBroadcasterNeed()
end

-- Keep the container in our holder (out of combat, keyed)
function AB:CaptureExtra()
    if NO_EXTRA then return end
    GUI:RunOOC(function()
        local c = _G.ExtraAbilityContainer
        local holder = GUI:GetMover("AB_ExtraAbilities")
        if not (c and holder) then return end
        local B = AB:Base()
        if c:GetParent() ~= holder then B.SetParent(c, holder) end
        B.ClearAllPoints(c)
        B.SetPoint(c, "CENTER", holder, "CENTER", 0, 0)
        B.SetScale(c, AB.db.extra.scale or 1)
        if c.Selection then
            c.Selection:SetAlpha(0)
            AB:SafeEnableMouse(c.Selection, false)
        end
        AB:StyleExtra()
        AB:FixExtraMouse()
    end, "ab-extra-capture")
end

-- Zone ability keybind mirror: the extra action button key also clicks the
-- zone ability button while no extra action button is up (click routing, no
-- spell-name macro: names are localized and ambiguous).
local function ZoneKeyText(btn, text)
    if not btn then return end
    local fd = AB:FD(btn)
    if not fd.hotkey then
        fd.hotkey = btn:CreateFontString(nil, "OVERLAY")
        fd.hotkey:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -2, -3)
    end
    AB:ApplyFont(fd.hotkey, AB.db.extra.hotkeySize or 12)
    fd.hotkey:SetTextColor(1, 1, 1, 1)
    fd.hotkey:SetText(text or "")
    fd.hotkey:SetShown(text and text ~= "" and AB.db.extra.hotkey or false)
end

function AB:ApplyZoneKeybind()
    if NO_EXTRA then return end
    if not self.db.extra.enabled then return end
    if InCombatLockdown() then
        GUI:RunOOC(function() AB:ApplyZoneKeybind() end, "ab-zonekey")
        return
    end
    if not self.zoneOwner then self.zoneOwner = CreateFrame("Frame") end
    ClearOverrideBindings(self.zoneOwner)
    -- housing editor: all our override bindings stay cleared
    if self.housingOpen then return end
    local zoneBtn = ZoneButton()
    if not self.db.extra.mirrorKeybind then ZoneKeyText(zoneBtn, nil) return end
    local k1, k2 = GetBindingKey("EXTRAACTIONBUTTON1")
    if not k1 or not zoneBtn then return end
    local text = self:FormatKey(k1)
    local hasExtra = (C_ActionBar and C_ActionBar.HasExtraActionBar) or HasExtraActionBar
    local extraUp = _G.ExtraActionButton1 and _G.ExtraActionButton1:IsShown() and hasExtra and hasExtra()
    if extraUp then
        -- the extra action button keeps its key
        ZoneKeyText(zoneBtn, text)
        return
    end
    local name = zoneBtn:GetName()
    if not name then
        if not self.zoneProxy then
            local p = CreateFrame("Button", "GravityUI_ZoneAbilityProxy", UIParent, "SecureActionButtonTemplate")
            p:SetSize(1, 1)
            p:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 0, 0)
            p:SetAlpha(0)
            p:EnableMouse(false)
            p:RegisterForClicks("AnyDown", "AnyUp")
            self.zoneProxy = p
        end
        self.zoneProxy:SetAttribute("type", "click")
        self.zoneProxy:SetAttribute("clickbutton", zoneBtn)
        name = "GravityUI_ZoneAbilityProxy"
    end
    SetOverrideBindingClick(self.zoneOwner, false, k1, name, "LeftButton")
    if k2 then SetOverrideBindingClick(self.zoneOwner, false, k2, name, "LeftButton") end
    ZoneKeyText(zoneBtn, text)
end

function AB:RefreshExtraKeybinds()
    self:RefreshExtraButton()
    self:ApplyZoneKeybind()
end

function AB:SetupExtra()
    if NO_EXTRA then return end
    local cfg = self.db.extra
    if not cfg.enabled or self.extraSetup then return end
    local info = self.SPECIAL.extra
    if not _G.ExtraAbilityContainer and C_AddOns and C_AddOns.LoadAddOn then
        pcall(C_AddOns.LoadAddOn, "Blizzard_ExtraActionButton")
    end
    local c = _G.ExtraAbilityContainer
    if not c then return end
    self.extraSetup = true
    local holder = GUI:CreateMover(info.mover, info.label, 128, 64, info.pos)
    holder:EnableMouse(false)
    if self.EditTabs then GUI:SetMoverSettings(info.mover, self:EditTabs("extra")) end

    -- The container's OnShow puts it back into the bottom managed column
    -- (even in combat), and our holder's Show / Hide would run those handlers
    -- tainted. Cleared handlers run nothing - the one exception to the
    -- "never SetScript a Blizzard frame" rule.
    c:SetScript("OnShow", nil)
    c:SetScript("OnHide", nil)

    -- re-capture whenever Blizzard re-anchors / re-parents / shows it
    if c.ApplySystemAnchor then
        hooksecurefunc(c, "ApplySystemAnchor", function() AB.Later("extra-capture", function() AB:CaptureExtra() end) end)
    end
    hooksecurefunc(c, "SetParent", function(_, parent)
        if parent ~= holder then AB.Later("extra-capture", function() AB:CaptureExtra() end) end
    end)
    -- a method hook still fires with the OnShow script cleared
    hooksecurefunc(c, "Show", function()
        AB.Later("extra-capture", function() AB:CaptureExtra() end)
        AB.Later("extra-refresh", function() AB:RefreshExtraButton() end)
    end)
    if c.Selection then
        hooksecurefunc(c.Selection, "Show", function(sel)
            sel:SetAlpha(0)
            AB:SafeEnableMouse(sel, false)
        end)
    end
    if c.AddFrame then
        -- zone ability already up + extra button appears fires only AddFrame;
        -- one frame later so the action is assigned first
        hooksecurefunc(c, "AddFrame", function()
            C_Timer.After(0, function()
                AB:FixExtraMouse()
                AB:StyleExtra()
                AB:RefreshExtraKeybinds()
            end)
        end)
    end
    if _G.ZoneAbilityFrame then
        _G.ZoneAbilityFrame:HookScript("OnShow", function()
            C_Timer.After(0.2, function()
                AB:StyleExtra()
                AB:ApplyZoneKeybind()
            end)
        end)
    end

    -- UPDATE_BINDINGS is handled by the dispatcher (Dispatch.lua)
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "UPDATE_EXTRA_ACTIONBAR" }) do
        ev:RegisterEvent(e)
    end
    ev:SetScript("OnEvent", function(_, e)
        AB:FixExtraMouse()
        C_Timer.After(e == "UPDATE_EXTRA_ACTIONBAR" and 0 or 1, function() AB:RefreshExtraKeybinds() end)
    end)

    self:CaptureExtra()
    -- catch up after a fast reload (hooks registered after Show already fired)
    if _G.ExtraActionButton1 and _G.ExtraActionButton1:IsShown() then self:RefreshExtraButton() end
    C_Timer.After(0.5, function() AB:ApplyZoneKeybind() end)
end

-------------------------------------------------------------------------------
-- Vehicle leave button (own secure button, macro /leavevehicle)
-------------------------------------------------------------------------------
local VEHICLE_DRIVER = "[canexitvehicle] show; hide"

function AB:SetupVehicle()
    if self.vehicleBtn then return end
    local info, cfg = self.SPECIAL.vehicle, self.db.vehicle
    local holder = GUI:CreateMover(info.mover, info.label, cfg.size, cfg.size, info.pos)
    if self.EditTabs then GUI:SetMoverSettings(info.mover, self:EditTabs("vehicle")) end

    local btn = CreateFrame("Button", "GravityUI_VehicleLeaveButton", UIParent, "SecureActionButtonTemplate")
    btn:SetAllPoints(holder)
    btn:SetFrameStrata("HIGH")
    btn:SetFrameLevel(20)
    -- one edge only: the macro must not run twice per click
    btn:RegisterForClicks("AnyUp")
    btn:SetAttribute("useOnKeyDown", false)
    -- /leavevehicle runs through the secure path and covers every vehicle
    -- type (VehicleExit is protected)
    btn:SetAttribute("type", "macro")
    btn:SetAttribute("macrotext", "/leavevehicle")
    GUI:CreateBackdrop(btn)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\Vehicles\\UI-Vehicles-Button-Exit-Up")
    icon:SetTexCoord(0.14, 0.86, 0.14, 0.86)
    icon:SetPoint("TOPLEFT", 3, -3)
    icon:SetPoint("BOTTOMRIGHT", -3, 3)

    local hovering = false
    T:Bind(btn, function(b, th)
        GUI:SetBackdropColor(b, th:Color("bg"))
        if hovering then GUI:SetBorderColor(b, th:Accent()) else GUI:SetBorderColor(b, th:Color("border")) end
    end, "style")
    btn:SetScript("OnEnter", function(self)
        hovering = true
        GUI:SetBorderColor(self, T:Accent())
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(LEAVE_VEHICLE or "Leave Vehicle", 1, 1, 1)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function(self)
        hovering = false
        GUI:SetBorderColor(self, T:Color("border"))
        GameTooltip_Hide()
    end)
    self.vehicleBtn = btn
    self:UpdateVehicleButton()
end

function AB:UpdateVehicleButton()
    local btn = self.vehicleBtn
    if not btn then return end
    GUI:RunOOC(function()
        local cfg = AB.db.vehicle
        GUI:SetMoverEnabled("AB_VehicleLeave", cfg.enabled and true or false)
        GUI:SetMoverSize("AB_VehicleLeave", cfg.size, cfg.size)
        UnregisterStateDriver(btn, "visibility")
        if not cfg.enabled then
            btn:Hide()
        elseif GUI:IsUnlocked() then
            btn:Show()     -- visible while placing it in Edit Mode
        else
            RegisterStateDriver(btn, "visibility", VEHICLE_DRIVER)
        end
    end, "ab-vehicle")
end

-------------------------------------------------------------------------------
-- Micro menu / bag bar: moved into our holder with base widget methods,
-- re-captured after Edit Mode re-anchors them. Faded on the Blizzard frame
-- itself (Blizzard's layout overrides alpha set on a holder).
-------------------------------------------------------------------------------
function AB:CaptureBlizzBar(key)
    local info, cfg = self.SPECIAL[key], self.db[key]
    local frame = _G[info.frameName]
    local holder = GUI:GetMover(info.mover)
    if not (frame and holder and cfg.enabled) then return end
    local fd = self:FD(frame)
    if fd.capturing then return end
    fd.capturing = true
    local B = self:Base()
    B.SetScale(frame, cfg.scale or 1)
    B.ClearAllPoints(frame)
    B.SetPoint(frame, "CENTER", holder, "CENTER", 0, 0)
    fd.capturing = false
    local w, h = frame:GetSize()
    if issecretvalue(w) or issecretvalue(h) then return end
    if w and h and w > 1 and h > 1 then
        GUI:SetMoverSize(info.mover, w * (cfg.scale or 1), h * (cfg.scale or 1))
    end
end

-- Show / Hide on these Edit Mode frames go through protected base calls:
-- only on a real change and only out of combat.
function AB:ApplyBlizzBarVisibility(key)
    local info, cfg = self.SPECIAL[key], self.db[key]
    local frame = _G[info.frameName]
    if not frame or not cfg.enabled then return end
    GUI:RunOOC(function()
        -- (the Designed Bar's game menu can stand in for the micro menu)
        local want = (cfg.visibility ~= "hidden" and not (key == "micro" and AB.microHiddenByBar)) or GUI:IsUnlocked()
        if want and not frame:IsShown() then
            frame:Show()
        elseif not want and frame:IsShown() then
            frame:Hide()
        end
    end, "ab-blizzvis-" .. key)
end

function AB:SetupBlizzBar(key)
    local info, cfg = self.SPECIAL[key], self.db[key]
    local frame = _G[info.frameName]
    if not cfg.enabled or not frame then return end
    local fd = self:FD(frame)
    if fd.managed then return end
    fd.managed = true
    local w, h = frame:GetSize()
    if issecretvalue(w) or issecretvalue(h) then w, h = nil, nil end
    GUI:CreateMover(info.mover, info.label, (w and w > 1) and w or 200, (h and h > 1) and h or 40, info.pos)
    if self.EditTabs then GUI:SetMoverSettings(info.mover, self:EditTabs(key)) end

    -- mouseover fading: hover edges of the bar and its buttons (no polling;
    -- OnBarHover's leave timer re-checks the ground truth). Only frames that
    -- already take the mouse get the hook: an OnEnter script makes a frame
    -- mouse-enabled, and decoration on top of a button (e.g. the blue
    -- notification badge of a micro button) would then swallow its clicks.
    local function Hover() AB:OnBarHover(key) end
    local function TakesMouse(f)
        local ok, on = pcall(f.IsMouseEnabled, f)
        if ok and on then return true end
        if f.IsMouseMotionEnabled then
            ok, on = pcall(f.IsMouseMotionEnabled, f)
            if ok and on then return true end
        end
        return false
    end
    local function HookHover(f, depth)
        if TakesMouse(f) then
            pcall(f.HookScript, f, "OnEnter", Hover)
            pcall(f.HookScript, f, "OnLeave", Hover)
        end
        if depth < 3 and f.GetChildren then
            for _, child in ipairs({ f:GetChildren() }) do HookHover(child, depth + 1) end
        end
    end
    HookHover(frame, 0)

    -- (built once per key: these hooks fire on every SetPoint / size change)
    local captureKey, visKey = "capture-" .. key, "blizzvis-" .. key
    local function Capture() AB:CaptureBlizzBar(key) end
    local function ApplyVis() AB:ApplyBlizzBarVisibility(key) end
    local function Recapture() AB.Later(captureKey, Capture) end
    if frame.ApplySystemAnchor then hooksecurefunc(frame, "ApplySystemAnchor", Recapture) end
    if frame.UpdateSystemSettingSize then hooksecurefunc(frame, "UpdateSystemSettingSize", Recapture) end
    hooksecurefunc(frame, "SetPoint", function()
        if not fd.capturing then Recapture() end
    end)
    frame:HookScript("OnSizeChanged", Recapture)
    hooksecurefunc(frame, "Show", function()
        if AB.db[key].visibility == "hidden" and not GUI:IsUnlocked() then
            AB.Later(visKey, ApplyVis)
        end
    end)
    -- the bag bar is re-shown by Blizzard on every loading screen
    if key == "bags" and _G.MainActionBar_InitializeMKB then
        hooksecurefunc("MainActionBar_InitializeMKB", function()
            AB.Later("blizzvis-bags", function() AB:ApplyBlizzBarVisibility("bags") end)
        end)
    end
    self:CaptureBlizzBar(key)
    self:ApplyBlizzBarVisibility(key)
end

-- fade targets for the micro menu / bag bar (hover edges hooked in SetupBlizzBar)
function AB:BlizzBarFadeTargets()
    for _, key in ipairs({ "micro", "bags" }) do
        local info, cfg = self.SPECIAL[key], self.db[key]
        local frame = _G[info.frameName]
        if frame and cfg.enabled and self:FD(frame).managed then
            self.fadeTargets[key] = { frame = frame, cfg = function() return AB.db[key] end }
        else
            self.fadeTargets[key] = nil
        end
    end
    if self.TotemFadeTarget then self:TotemFadeTarget() end   -- WoW Forever (Totem.lua)
end

-------------------------------------------------------------------------------
-- Entry points
-------------------------------------------------------------------------------
function AB:SetupSpecial()
    if InCombatLockdown() then
        GUI:RunOOC(function() AB:SetupSpecial() end, "ab-special")
        return
    end
    self:SetupExtra()
    self:SetupVehicle()
    self:SetupBlizzBar("micro")
    self:SetupBlizzBar("bags")
    if self.SetupTotemBar then self:SetupTotemBar() end   -- WoW Forever (Totem.lua)
    self:UpdateFadeTargets()
end

function AB:RefreshSpecial(key)
    if key == "extra" then
        if self.extraSetup then
            self:CaptureExtra()
            self:RefreshExtraKeybinds()
        end
    elseif key == "vehicle" then
        self:UpdateVehicleButton()
    elseif key == "micro" or key == "bags" then
        self:CaptureBlizzBar(key)
        self:ApplyBlizzBarVisibility(key)
        self:UpdateFadeTargets()
    elseif key == "totem" and self.RefreshTotemBar then
        self:RefreshTotemBar()
    end
end
