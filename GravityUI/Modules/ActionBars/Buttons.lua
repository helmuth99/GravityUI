-------------------------------------------------------------------------------
-- GravityUI - Action Bars: buttons
--   * own buttons for bars 1-10 (ActionBarButtonTemplate + SecureActionButtonTemplate)
--   * Blizzard's stance / pet buttons adopted into our bars
--   * restricted snippets (paging, empty slots, press-and-hold)
--   * skin, texts, cooldown look, hotkey text, quick keybind, key press flash
-------------------------------------------------------------------------------
local _, GUI = ...
local AB = GUI:GetModule("ActionBars")
local T = GUI.Theme

local issecretvalue = issecretvalue or function() return false end

-- Events that stay on each own button: cheap, handled by Blizzard's mixin
-- (checked state, usability, counts). Deliberately NOT: ACTIONBAR_SLOT_CHANGED,
-- ACTIONBAR_UPDATE_COOLDOWN (the central dispatcher owns them; assisted
-- combat dirties a slot ~11 times a second) and loss-of-control events.
AB.ACTION_EVENTS = { "ACTIONBAR_UPDATE_STATE", "ACTIONBAR_UPDATE_USABLE", "PLAYER_ENTERING_WORLD",
                     "UPDATE_SHAPESHIFT_FORM", "SPELL_UPDATE_CHARGES", "UPDATE_INVENTORY_ALERTS",
                     "PLAYER_EQUIPMENT_CHANGED", "PLAYER_TARGET_CHANGED" }
AB.STANCE_EVENTS = { "UPDATE_SHAPESHIFT_FORMS", "UPDATE_SHAPESHIFT_FORM", "ACTIONBAR_PAGE_CHANGED",
                     "PLAYER_ENTERING_WORLD", "UPDATE_SHAPESHIFT_COOLDOWN" }
AB.PET_EVENTS = { "PET_BAR_UPDATE", "PET_BAR_UPDATE_COOLDOWN", "PET_BAR_UPDATE_USABLE",
                  "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED", "PLAYER_FARSIGHT_FOCUS_CHANGED",
                  "PLAYER_ENTERING_WORLD", "PET_BAR_SHOWGRID", "PET_BAR_HIDEGRID" }

-------------------------------------------------------------------------------
-- Restricted snippets. Built by concatenation only (never string.format on
-- whole snippets - '%' in bodies would break).
-------------------------------------------------------------------------------
-- Press-and-hold (empower) attribute. Unreadable / empty / unresolved slots
-- KEEP the current value (writing false mid-combat stripped hold-release).
-- typerelease is never touched (Blizzard sets it once).
local EMPOWER = [[
    local slot = self:GetAttribute("action")
    if slot and IsPressHoldReleaseSpell then
        local kind, id, sub = GetActionInfo(slot)
        local spellID
        if kind == "spell" then
            spellID = id
        elseif kind == "macro" and sub == "spell" then
            spellID = id
        end
        if spellID then
            if IsPressHoldReleaseSpell(spellID) then
                self:SetAttribute("pressAndHoldAction", true)
            else
                self:SetAttribute("pressAndHoldAction", false)
            end
        elseif kind and kind ~= "spell" and kind ~= "macro" then
            self:SetAttribute("pressAndHoldAction", false)
        end
    end
]]

-- Empty slot / cutoff handling. Empty slots are "parked" (alpha 0, mouse
-- off) but stay shown, so combat page swaps never leave a hidden button.
-- Mouse is restored INSIDE the snippet before Show: insecure EnableMouse is
-- blocked in combat (slot visible but deaf to the mouse).
local SHOWN = [[
    local mode = self:GetAttribute("gui-showempty")
    if mode then
        if self:GetAttribute("gui-cutoff") then
            self:SetAttribute("statehidden", true)
            self:Hide()
        else
            local vis = (mode == 1) or (self:GetAttribute("gui-grid") == 1) or HasAction(self:GetAttribute("action"))
            if self:GetAttribute("statehidden") then self:SetAttribute("statehidden", nil) end
            if vis then
                if self:GetAttribute("gui-parked") then
                    self:SetAttribute("gui-parked", nil)
                    self:SetAlpha(1)
                    if not self:GetAttribute("gui-noclick") then self:EnableMouse(true) end
                end
            else
                if not self:GetAttribute("gui-parked") then
                    self:SetAttribute("gui-parked", 1)
                    self:SetAlpha(0)
                    self:EnableMouse(false)
                end
            end
            self:Show()
        end
    end
]]

local function PageSnippet(index)
    -- ID 0 + explicit action: CalculateAction uses the attribute, never actionpage
    return "local page = tonumber(message) or 1\n" ..
           "self:SetAttribute(\"action\", " .. index .. " + (page - 1) * 12)\n" ..
           SHOWN .. EMPOWER
end

local GRID_SNIPPET = "self:SetAttribute(\"gui-grid\", tonumber(message) or 0)\n" .. SHOWN
local REFRESH_SNIPPET = SHOWN .. EMPOWER

-- Pickup / drag wrap: a mouse click casts on release and a drag never casts,
-- keybinds keep their configured edge. The post body only runs when the pre
-- body returns a message, so it is returned on the up edge only.
local PICKUP_PRE = [[
    if self:GetAttribute("gravFullyLocked") then return end
    local flipped = self:GetAttribute("gravPickupFlipped")
    if down then
        if IsModifiedClick("PICKUPACTION") and self:IsUnderMouse() then
            if self:GetAttribute("useOnKeyDown") ~= false then
                self:SetAttribute("gravPickupFlipped", true)
                self:SetAttribute("useOnKeyDown", false)
            end
        elseif flipped then
            self:SetAttribute("gravPickupFlipped", false)
            self:SetAttribute("useOnKeyDown", self:GetAttribute("gui-keydown") ~= false)
        end
    elseif flipped then
        return nil, "restore"
    end
]]
local PICKUP_POST = [[
    self:SetAttribute("gravPickupFlipped", false)
    self:SetAttribute("useOnKeyDown", self:GetAttribute("gui-keydown") ~= false)
]]

-------------------------------------------------------------------------------
-- Own action buttons (bars 1-10)
-------------------------------------------------------------------------------
local function NOOP() end

-- WoW Forever: keep the engine side action -> button registration in sync.
-- The template's OnLoad registers the button with the action it computed at
-- creation (no "action" attribute yet -> bogus slot); when talents / dual spec
-- rebuild the action slots the client walks those registrations and crashed
-- (ACCESS_VIOLATION). Re-registered with every action change.
local RegisterActionUI = C_ActionBar and C_ActionBar.RegisterActionUIButton
function AB:SyncActionUIButton(btn, action)
    if not (GUI.isForever and RegisterActionUI) then return end
    action = tonumber(action)
    if not action or action < 1 then return end
    pcall(RegisterActionUI, btn, action, btn.cooldown)
end

function AB:RegisterButtonEvents(btn, list, unitEvents)
    for _, ev in ipairs(list) do pcall(btn.RegisterEvent, btn, ev) end
    if unitEvents then
        pcall(btn.RegisterUnitEvent, btn, "UNIT_PET", "player")
        pcall(btn.RegisterUnitEvent, btn, "UNIT_FLAGS", "pet")
    end
end

function AB:UnregisterButtonEvents(btn, list, unitEvents)
    for _, ev in ipairs(list) do pcall(btn.UnregisterEvent, btn, ev) end
    if unitEvents then
        pcall(btn.UnregisterEvent, btn, "UNIT_PET")
        pcall(btn.UnregisterEvent, btn, "UNIT_FLAGS")
    end
end

-------------------------------------------------------------------------------
-- 12.2: Blizzard's action button changes, on our own buttons only
--   * Proc alert: ActionButtonSpellAlertTemplate refuses addon calls while
--     auras are secret. An alert the mixin requested then could neither be
--     faded (ShowAlert hook, Dispatch.lua) nor hidden again: the proc end
--     never reaches our buttons (ActionBarActionEventsFrame is quiet, and
--     12.2 keeps a requested alert across Update / charge / cooldown events).
--     Our buttons never request one; our own glow (Dispatch.lua) covers procs.
--     71601 removed the access restriction, but Blizzard's RefreshSpellAlert
--     still tests a secret cooldown IsActive once an alert is requested (it
--     runs as our code on our buttons): the request stays off.
--   * Ping attribute: with the request replaced, the rest of Blizzard's
--     UpdateAction runs as our code and its write of "ping-receiver" is
--     refused in combat. Our buttons write it themselves (Blizzard's rule:
--     an action takes pings, an empty slot lets them through), in combat
--     once combat ends.
--   * Shown lists: the broadcasters send cooldown / loss of control / icon
--     events only to buttons in their new shownFrames lists, which the
--     template's OnShow fills under our execution (tainted entries, as in the
--     frames list: AB:RemoveFromBroadcaster). Taken out on every show.
-------------------------------------------------------------------------------
if GUI.is122 then
    local function NoSpellAlert(self)
        self.spellAlertRequested = false
    end

    local pingOwed = {}
    local function ApplyPing(btn)
        local a = btn:GetAttribute("action")
        local ok, has = pcall(HasAction, a)
        if not ok or issecretvalue(has) then has = true end    -- unknown: takes pings
        if has then
            btn:SetAttribute("ping-receiver", true)
        else
            btn:SetAttribute("ping-receiver", nil)
        end
    end
    local function FlushPing()
        for btn in pairs(pingOwed) do
            pingOwed[btn] = nil
            ApplyPing(btn)
        end
    end
    local function OwnPingAttributes(self)
        if InCombatLockdown() then
            pingOwed[self] = true
            GUI:RunOOC(FlushPing, "ab-ping122")
            return
        end
        pingOwed[self] = nil
        ApplyPing(self)
    end

    local function DropFromShownLists(btn) AB:RemoveFromShownLists(btn) end

    -- once per button, out of combat (CreateActionButton)
    function AB:Own122(btn)
        btn.UpdateSpellAlert = NoSpellAlert
        btn.RequestSpellAlert = NoSpellAlert
        btn.UpdatePingAttributes = OwnPingAttributes
        btn:HookScript("OnShow", DropFromShownLists)
        self:RemoveFromShownLists(btn)
    end
end

-- out of combat only
function AB:CreateActionButton(info, index, parent)
    local slot = (info.page - 1) * 12 + index
    local name = "GravityUIButton" .. slot
    local btn = _G[name]
    if not btn then
        btn = CreateFrame("CheckButton", name, parent, "ActionBarButtonTemplate, SecureActionButtonTemplate")
    end
    local fd = self:FD(btn)
    fd.barKey, fd.index, fd.slot, fd.own = info.key, index, slot, true

    if not fd.built then
        fd.built = true
        -- Only the art refresh is neutralised (it re-applies atlases and the
        -- round IconMask on every call). Update / UpdateAction / UpdateUsable
        -- stay Blizzard's: OnAttributeChanged -> UpdateAction keeps the icon
        -- right after secure page swaps and the per-button events keep checked
        -- and usable state live. We never call them ourselves.
        btn.UpdateButtonArt = NOOP
        -- 12.2: no Blizzard proc alert / own ping attribute / out of the
        -- broadcasters' shown lists (AB:Own122). Before the action attribute,
        -- whose change runs the mixin's Update.
        if GUI.is122 then self:Own122(btn) end

        -- the central dispatcher owns slot changes and cooldowns
        btn:UnregisterEvent("ACTIONBAR_SLOT_CHANGED")
        btn:UnregisterEvent("ACTIONBAR_UPDATE_COOLDOWN")
        self:RemoveFromBroadcaster(btn)
        self:RegisterButtonEvents(btn, self.ACTION_EVENTS)

        -- Pickup modifier wrap (once; wrapping again after a reload or in
        -- combat taints the restricted environment -> attribute guard)
        if not btn:GetAttribute("gravPickupWrap") then
            btn:SetAttribute("gravPickupWrap", true)
            SecureHandlerWrapScript(btn, "OnClick", btn, PICKUP_PRE, PICKUP_POST)
        end

        -- PickupAction / PlaceAction are protected on addon buttons in combat
        -- (ADDON_ACTION_BLOCKED): silently ignore drags in combat.
        local origDrag = btn:GetScript("OnDragStart")
        if origDrag then
            btn:SetScript("OnDragStart", function(self, ...)
                if InCombatLockdown() then return end
                origDrag(self, ...)
            end)
        end
        local origReceive = btn:GetScript("OnReceiveDrag")
        if origReceive then
            btn:SetScript("OnReceiveDrag", function(self, ...)
                if InCombatLockdown() then return end
                origReceive(self, ...)
            end)
        end

        self:HookButton(btn)
        btn:SetAttribute("_childupdate-empower", EMPOWER)
        btn:SetAttribute("_childupdate-grid", GRID_SNIPPET)
        btn:SetAttribute("_childupdate-refresh", REFRESH_SNIPPET)
        if info.nativeMainBar then
            btn:SetAttribute("_childupdate-page", PageSnippet(index))
        end
        if GUI.isForever then
            btn:HookScript("OnAttributeChanged", function(self, name, value)
                if name == "action" then AB:SyncActionUIButton(self, value) end
            end)
        end
    end

    btn:SetParent(parent)
    btn:SetID(0)
    -- bar 1: start on the page the driver already resolved (login in a form)
    local action = slot
    if info.nativeMainBar then
        local page = tonumber(parent:GetAttribute("state-page"))
        if page then action = index + (page - 1) * 12 end
    end
    btn:SetAttribute("action", action)
    if GUI.isForever then self:SyncActionUIButton(btn, action) end
    btn.commandName = info.binding .. index          -- Quick Keybind (own button)
    btn:RegisterForClicks("AnyDown", "AnyUp")        -- empower needs key down
    btn:SetAttribute("gui-keydown", self:GetCastOnKeyDown())
    btn:SetAttribute("useOnKeyDown", self:GetCastOnKeyDown())
    -- bars built after Setup (enabled live) need the lock state too
    btn:SetAttribute("gravFullyLocked", (self:GetLockMode() == "none") or nil)
    self:InitQuickKeybind(btn)
    self.slotButtons[slot] = btn
    return btn
end

-- Hooks on our own buttons (each once)
function AB:HookButton(btn)
    local fd = self:FD(btn)
    if fd.hooked then return end
    fd.hooked = true

    -- no bar event fires when a cooldown ends: re-run the cooldown visuals
    if btn.cooldown then
        btn.cooldown:HookScript("OnCooldownDone", function()
            local d = AB:FD(btn)
            local now = GetTime()
            if d.cdDoneAt and now - d.cdDoneAt < 0.1 then return end   -- never loop on zero-length swipes
            d.cdDoneAt = now
            local a = btn:GetAttribute("action")
            if a and not d.empty then AB:PushCooldown(btn, a) else AB:RefreshCooldownVisual(btn) end
        end)
    end
    -- Blizzard re-applies its own usable colors: put ours (and the range tint) back
    if btn.UpdateUsable then
        hooksecurefunc(btn, "UpdateUsable", function(self) AB:ApplyIconColor(self) end)
    end
    -- Blizzard's hotkey refresh writes unformatted text
    if btn.UpdateHotkeys then
        hooksecurefunc(btn, "UpdateHotkeys", function(self) AB:QueueHotkey(self) end)
    end
    -- hover: tooltip mode + re-assert desaturation / hotkey color (Blizzard's
    -- hover update resets them)
    btn:HookScript("OnEnter", function(self)
        local d = AB:FD(self)
        local mode = d.barKey and AB:BarDB(d.barKey).tooltip
        if mode == "never" or (mode == "ooc" and InCombatLockdown()) then
            -- 12.2: a protected tooltip (combat) refuses our calls - Blizzard's tooltip stays then
            if (not GUI.is122 or GUI.TooltipUsable(GameTooltip, self)) and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end
        AB:QueueHotkey(self)
        AB:ApplyIconColor(self, true)   -- forced: Blizzard's hover code may have reset it
        AB:OnButtonHover(self, true)
    end)
    btn:HookScript("OnLeave", function(self) AB:OnButtonHover(self, false) end)
    self:HookCastAnimations(btn)
    self:HookHotkeyColor(btn)
end

-------------------------------------------------------------------------------
-- Stance / pet: Blizzard's buttons adopted into our bars (out of combat)
-------------------------------------------------------------------------------
function AB:AdoptBlizzardButton(info, index, parent)
    local btn = _G[info.blizzBtnPrefix .. index]
    if not btn then return nil end
    local fd = self:FD(btn)
    fd.barKey, fd.index = info.key, index
    -- Forever: never write "statehidden" onto Blizzard's buttons (tainted
    -- attribute read by its secure paths); only clear a value that is set
    if not GUI.isForever then
        btn:SetAttributeNoHandler("statehidden", nil)
    elseif btn:GetAttribute("statehidden") then
        btn:SetAttributeNoHandler("statehidden", nil)
    end
    if not fd.adopted then
        fd.adopted = true
        if info.isPetBar then
            self:RegisterButtonEvents(btn, self.PET_EVENTS, true)
        else
            self:RegisterButtonEvents(btn, self.STANCE_EVENTS)
        end
        self:HookHotkeyColor(btn)
        -- Blizzard's own hotkey refresh would overwrite our formatted text
        for _, m in ipairs({ "UpdateHotkeys", "SetHotkeys" }) do
            if type(btn[m]) == "function" then
                hooksecurefunc(btn, m, function(self) AB:QueueHotkey(self) end)
            end
        end
        if type(btn.UpdateButtonArt) == "function" then
            hooksecurefunc(btn, "UpdateButtonArt", function(self) AB:QueueMaskFix(self) end)
        end
        btn:HookScript("OnEnter", function(self)
            local mode = AB:BarDB(info.key).tooltip
            if mode == "never" or (mode == "ooc" and InCombatLockdown()) then
                -- 12.2: a protected tooltip (combat) refuses our calls
                if (not GUI.is122 or GUI.TooltipUsable(GameTooltip, self)) and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
            else
                AB:ShowAdoptedTooltip(self, info)
            end
            AB:OnButtonHover(self, true)
        end)
        btn:HookScript("OnLeave", function(self) AB:OnButtonHover(self, false) end)
    end
    btn:SetParent(parent)
    if info.isPetBar then
        btn:SetID(index)
    end
    return btn
end

-- Tooltip for adopted pet / stance buttons. Blizzard's pet button tooltip
-- only shows when PetActionBar:Update() stored the ability name on the
-- button (tooltipName). That bar is unregistered (we paint the pet buttons
-- ourselves), so the name is missing or stale -> no tooltip. Ask the game for
-- the tooltip of the slot directly instead (tooltip methods are fine in
-- combat and write nothing onto Blizzard's frames). Stance: only as a
-- fallback when Blizzard's own OnEnter showed nothing.
function AB:ShowAdoptedTooltip(btn, info)
    if btn:IsForbidden() or GameTooltip:IsForbidden() then return end
    -- 12.2: no calls on a protected tooltip / secure owner in combat
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, btn) then return end
    local id = self:FD(btn).index or btn:GetID()
    if info.isPetBar then
        -- empty pet slot: no tooltip (an empty box otherwise)
        local okInfo, name, texture = pcall(GetPetActionInfo, id)
        if not okInfo or (not issecretvalue(name) and not issecretvalue(texture) and not name and not texture) then
            if GameTooltip:IsOwned(btn) then GameTooltip:Hide() end
            return
        end
        GameTooltip_SetDefaultAnchor(GameTooltip, btn)
        if pcall(GameTooltip.SetPetAction, GameTooltip, id) then GameTooltip:Show() else GameTooltip:Hide() end
    elseif info.isStance then
        if GameTooltip:IsOwned(btn) and GameTooltip:IsShown() then return end
        GameTooltip_SetDefaultAnchor(GameTooltip, btn)
        if pcall(GameTooltip.SetShapeshift, GameTooltip, id) then GameTooltip:Show() end
    end
end

-------------------------------------------------------------------------------
-- Skin
-------------------------------------------------------------------------------
-- Neutralise the round icon mask. Blizzard re-adds it on page / bonus bar
-- swaps (UpdateButtonArt); a collapsed mask clips nothing.
local function KillMask(btn)
    local mask = btn.IconMask
    local icon = btn.icon or btn.Icon
    if not mask then return end
    if icon then pcall(icon.RemoveMaskTexture, icon, mask) end
    mask:Hide()
    mask:ClearAllPoints()
    mask:SetSize(0.001, 0.001)
end

local maskQueue, maskPending = {}, false
function AB:QueueMaskFix(btn)
    maskQueue[btn] = true
    if maskPending then return end
    maskPending = true
    C_Timer.After(0, function()
        maskPending = false
        for b in pairs(maskQueue) do KillMask(b) end
        wipe(maskQueue)
    end)
end

-- keep a Blizzard art texture at alpha 0 (hook arg may be secret -> treat as non-zero)
local function ForceZeroAlpha(tex)
    if not tex then return end
    tex:SetAlpha(0)
    local fd = AB:FD(tex)
    if fd.zeroHooked then return end
    fd.zeroHooked = true
    local busy = false
    hooksecurefunc(tex, "SetAlpha", function(self, a)
        if busy then return end
        if issecretvalue(a) or a ~= 0 then
            busy = true
            self:SetAlpha(0)
            busy = false
        end
    end)
end

local function SquareTexture(tex, btn, inset, layerBlend)
    if not tex then return end
    tex:SetTexture(GUI.Media.tex.white)
    tex:SetTexCoord(0, 1, 0, 1)
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", btn, "TOPLEFT", inset, -inset)
    tex:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -inset, inset)
    if layerBlend then tex:SetBlendMode(layerBlend) end
end

local function StripArt(btn)
    local fd = AB:FD(btn)
    if fd.stripped then return end
    fd.stripped = true
    local nt = btn:GetNormalTexture()
    if nt then
        nt:SetAlpha(0)
        ForceZeroAlpha(nt)
    end
    KillMask(btn)
    ForceZeroAlpha(btn.SlotBackground)
    ForceZeroAlpha(btn.SlotArt)
    ForceZeroAlpha(btn.BorderShadow)
    ForceZeroAlpha(btn.FlyoutBorderShadow)
    GUI:CreateBackdrop(btn)
end

-- Cast / interrupt animations: alpha 0 AND Hide synchronously in OnShow (a
-- deferred hide blinks one frame). The cast anim's OnHide resets the swipe
-- color -> re-apply ours afterwards.
function AB:HookCastAnimations(btn)
    for _, k in ipairs({ "SpellCastAnimFrame", "InterruptDisplay" }) do
        local f = btn[k]
        if f and f.HookScript then
            f:HookScript("OnShow", function(self)
                if AB:Global().hideCastAnim and not self:IsForbidden() then
                    self:SetAlpha(0)
                    self:Hide()
                else
                    self:SetAlpha(1)
                end
            end)
            f:HookScript("OnHide", function()
                AB:ApplySwipe(btn)
            end)
        end
    end
end

-- Blizzard tints the hotkey red for out of range: keep our color
function AB:HookHotkeyColor(btn)
    local hk = btn.HotKey
    if not hk then return end
    local fd = self:FD(hk)
    if fd.colorHooked then return end
    fd.colorHooked = true
    local busy = false
    hooksecurefunc(hk, "SetVertexColor", function(self)
        if busy then return end
        busy = true
        self:SetVertexColor(1, 1, 1, 1)
        busy = false
    end)
end

function AB:ApplySwipe(btn)
    local cd = btn.cooldown
    local key = self:FD(btn).barKey
    if not cd or not key then return end
    local c = self:BarDB(key).cooldown
    pcall(cd.SetSwipeColor, cd, 0, 0, 0, c.swipeAlpha or 0.75)
    pcall(cd.SetDrawEdge, cd, c.edge and true or false)
end

local function FeedbackColor(cfg)
    local r, g, b = AB:ResolveColor(cfg.mode, cfg.color)
    return r, g, b, cfg.alpha or 0.3
end

local JUSTIFY = { TOPLEFT = "LEFT", LEFT = "LEFT", BOTTOMLEFT = "LEFT",
                  TOPRIGHT = "RIGHT", RIGHT = "RIGHT", BOTTOMRIGHT = "RIGHT" }

local function StyleText(fs, btn, cfg)
    if not fs or not cfg then return end
    AB:ApplyFont(fs, cfg.size, cfg)
    fs:ClearAllPoints()
    fs:SetPoint(cfg.point or "CENTER", btn, cfg.point or "CENTER", cfg.x or 0, cfg.y or 0)
    fs:SetJustifyH(JUSTIFY[cfg.point] or "CENTER")
    local c = cfg.color or { 1, 1, 1 }
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    -- visibility through alpha: Blizzard's own refresh calls Show / Hide
    fs:SetAlpha(cfg.show and 1 or 0)
end

-- Full look of one button (combat safe: only textures / fonts / colors,
-- no protected calls)
function AB:StyleButton(btn, key)
    local d = self:BarDB(key)
    local g = self:Global()
    StripArt(btn)

    local px = GUI:Pixel(btn)
    local bsize = d.border.size or 1
    local inset = bsize * px

    -- slot background + border
    local bd = GUI:GetBackdrop(btn)
    if bd then
        local br, bgc, bb
        if d.backdrop.colorMode == "custom" then
            local c = d.backdrop.color
            br, bgc, bb = c[1], c[2], c[3]
        else
            br, bgc, bb = T:Color("bg")
        end
        GUI:SetBackdropColor(btn, br, bgc, bb, d.backdrop.alpha or 0.75)
        bd.bg:SetShown(d.backdrop.show and true or false)
        GUI:SetBorderSize(btn, bsize)
        GUI:SetBorderColor(btn, self:ResolveColor(d.border.color, d.border.customColor, "border"))
    end

    -- icon
    local icon = btn.icon or btn.Icon
    if icon then
        local z = d.iconZoom or 0.08
        icon:SetTexCoord(z, 1 - z, z, 1 - z)
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", btn, "TOPLEFT", inset, -inset)
        icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -inset, inset)
    end

    -- feedback textures (square, inside the border)
    local ht = btn:GetHighlightTexture()
    if ht then
        SquareTexture(ht, btn, inset, "ADD")
        ht:SetVertexColor(FeedbackColor(g.highlight))
    end
    local pt = btn:GetPushedTexture()
    if pt then
        SquareTexture(pt, btn, inset, "BLEND")
        pt:SetVertexColor(FeedbackColor(g.pushed))
    end
    local ct = btn.GetCheckedTexture and btn:GetCheckedTexture()
    if ct then
        SquareTexture(ct, btn, inset, "BLEND")
        ct:SetVertexColor(FeedbackColor(g.checked))
    end
    for _, k in ipairs({ "Flash", "NewActionTexture", "Border" }) do
        local t = btn[k]
        if t and t.ClearAllPoints then
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", btn, "TOPLEFT", inset, -inset)
            t:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -inset, inset)
        end
    end
    if btn.QuickKeybindHighlightTexture then
        local r, gg, b = T:Accent()
        btn.QuickKeybindHighlightTexture:SetColorTexture(r, gg, b, 0.35)
    end

    -- cooldown look
    local cd = btn.cooldown
    if cd then
        cd:ClearAllPoints()
        cd:SetPoint("TOPLEFT", btn, "TOPLEFT", inset, -inset)
        cd:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -inset, inset)
        pcall(cd.SetHideCountdownNumbers, cd, not d.cooldown.text)
        self:ApplySwipe(btn)
        self:ApplyCooldownFont(btn)
    end
    local ccd = self:FD(btn).chargeCD
    if ccd then
        ccd:ClearAllPoints()
        ccd:SetAllPoints(cd or btn)
        pcall(ccd.SetHideCountdownNumbers, ccd, true)
    end

    -- texts
    StyleText(btn.HotKey, btn, d.hotkey)
    StyleText(btn.Name, btn, d.macro)
    StyleText(btn.Count, btn, d.count)
    if btn.HotKey then btn.HotKey:SetVertexColor(1, 1, 1, 1) end
    self:UpdateHotkeyText(btn)
end

-- Countdown numbers font of a cooldown frame (lazily created by the client)
local function CountdownText(cd)
    if cd.GetCountdownFontString then
        local ok, fs = pcall(cd.GetCountdownFontString, cd)
        if ok and fs then return fs end
    end
    for i = 1, cd:GetNumRegions() do
        local r = select(i, cd:GetRegions())
        if r and r.GetObjectType and r:GetObjectType() == "FontString" then return r end
    end
end

function AB:ApplyCooldownFont(btn)
    local cd = btn.cooldown
    local key = self:FD(btn).barKey
    if not cd or not key then return end
    local c = self:BarDB(key).cooldown
    local fs = CountdownText(cd)
    if not fs then
        -- not created yet: try again once the first cooldown ran
        self:FD(btn).cdFontPending = true
        return
    end
    self:FD(btn).cdFontPending = nil
    local size = c.size or 14
    if c.fit then
        -- scales with the button: ~1/3 of its height keeps "1:44" inside
        local w, h = btn:GetSize()
        local dim = math.min(w or 36, h or 36)
        size = math.max(6, math.floor(dim * (c.fitScale or 0.34) + 0.5))
    end
    -- above one minute show "2m" instead of "1:44" (client side formatting)
    if cd.SetCountdownAbbrevThreshold then
        pcall(cd.SetCountdownAbbrevThreshold, cd, (c.abbrev ~= false) and 60 or 86400)
    end
    self:ApplyFont(fs, size, c)
    fs:ClearAllPoints()
    fs:SetPoint("CENTER", cd, "CENTER", c.x or 0, c.y or 0)
    local col = c.color or { 1, 1, 1 }
    fs:SetTextColor(col[1], col[2], col[3])
end

-------------------------------------------------------------------------------
-- Hotkey text (from GetBindingKey of the Blizzard / custom command)
-------------------------------------------------------------------------------
function AB:UpdateHotkeyText(btn)
    local hk = btn.HotKey
    local fd = self:FD(btn)
    if not hk or not fd.barKey then return end
    local info = self:Info(fd.barKey)
    local d = self:BarDB(fd.barKey)
    local key = GetBindingKey(info.binding .. fd.index)
    local text = self:FormatKey(key)
    hk:SetText(text)
    hk:Show()
    local show = d.hotkey.show and text ~= ""
    if show and d.hotkey.hideEmpty and fd.own and fd.empty then show = false end
    hk:SetAlpha(show and 1 or 0)
end

-- coalesced: Blizzard refresh paths fire many times per frame
local hotkeyQueue, hotkeyPending = {}, false
function AB:QueueHotkey(btn)
    hotkeyQueue[btn] = true
    if hotkeyPending then return end
    hotkeyPending = true
    C_Timer.After(0, function()
        hotkeyPending = false
        for b in pairs(hotkeyQueue) do AB:UpdateHotkeyText(b) end
        wipe(hotkeyQueue)
    end)
end

function AB:RefreshAllKeybindText()
    for _, list in pairs(self.buttons) do
        for _, btn in ipairs(list) do self:UpdateHotkeyText(btn) end
    end
end

-------------------------------------------------------------------------------
-- Quick Keybind mode
-------------------------------------------------------------------------------
function AB:InitQuickKeybind(btn)
    if btn:IsForbidden() or not _G.QuickKeybindButtonTemplateMixin then return end
    local fd = self:FD(btn)
    if fd.qkb then return end
    fd.qkb = true
    if not btn.QuickKeybindButtonOnClick then
        Mixin(btn, _G.QuickKeybindButtonTemplateMixin)
    end
    if not btn.QuickKeybindHighlightTexture then
        local tex = btn:CreateTexture(nil, "OVERLAY")
        tex:SetAllPoints(btn)
        tex:SetBlendMode("ADD")
        tex:Hide()
        btn.QuickKeybindHighlightTexture = tex
    end
    -- hooks only: never call the mixin's OnShow eagerly (it registers
    -- callbacks that SetScript on a secure button)
    btn:HookScript("OnClick", function(self, button)
        if AB.qkbActive and self.QuickKeybindButtonOnClick then self:QuickKeybindButtonOnClick(button) end
    end)
    btn:HookScript("OnEnter", function(self)
        if AB.qkbActive and self.QuickKeybindButtonOnEnter then self:QuickKeybindButtonOnEnter() end
    end)
    btn:HookScript("OnLeave", function(self)
        if AB.qkbActive and self.QuickKeybindButtonOnLeave then self:QuickKeybindButtonOnLeave() end
    end)
end

local function SetQKBEffects(btn, show)
    if btn:IsForbidden() then return end
    if btn.DoModeChange then
        pcall(btn.DoModeChange, btn, show)
    elseif btn.QuickKeybindHighlightTexture then
        btn.QuickKeybindHighlightTexture:SetShown(show)
    end
    if btn.UpdateMouseWheelHandler then pcall(btn.UpdateMouseWheelHandler, btn) end
end

function AB:SetQuickKeybindMode(show)
    show = show and true or false
    if not show and not self.qkbActive then return end
    self.qkbActive = show
    -- visuals now (also in combat)
    for _, info in ipairs(self.BARS) do
        if not info.isPetBar and not info.isStance then
            for _, btn in ipairs(self.buttons[info.key] or {}) do SetQKBEffects(btn, show) end
        end
    end
    self:UpdateFadeTargets()
    -- protected part: clicks must not cast while binding; bars forced visible
    GUI:RunOOC(function()
        local on = AB.qkbActive
        for _, info in ipairs(AB.BARS) do
            if not info.isPetBar and not info.isStance then
                for _, btn in ipairs(AB.buttons[info.key] or {}) do
                    btn:SetAttribute("type", (not on) and "action" or nil)
                end
            end
        end
        AB:ApplyAllVisibility()
        AB:ApplyGrid()
        if not on then
            AB:UpdateKeybinds(true)
            AB:RefreshAllKeybindText()
            if AB.RefreshExtraKeybinds then AB:RefreshExtraKeybinds() end
        end
    end, "ab-qkb")
end

function AB:HookQuickKeybindFrame()
    if self.qkbHooked then return end
    local qkb = _G.QuickKeybindFrame
    if not qkb then return end
    self.qkbHooked = true
    qkb:HookScript("OnShow", function() AB:SetQuickKeybindMode(true) end)
    qkb:HookScript("OnHide", function() AB:SetQuickKeybindMode(false) end)
    if qkb:IsShown() then self:SetQuickKeybindMode(true) end
end

function AB:ToggleQuickKeybind()
    if InCombatLockdown() then return end
    if C_AddOns and not C_AddOns.IsAddOnLoaded("Blizzard_QuickKeybind") then
        pcall(C_AddOns.LoadAddOn, "Blizzard_QuickKeybind")
    end
    self:HookQuickKeybindFrame()
    local qkb = _G.QuickKeybindFrame
    if not qkb then return end
    if GUI.Options and GUI.Options.frame and GUI.Options.frame:IsShown() then GUI.Options.frame:Hide() end
    if qkb:IsShown() then HideUIPanel(qkb) else ShowUIPanel(qkb) end
end

-------------------------------------------------------------------------------
-- Key press flash. Natively routed keys never put our button into the PUSHED
-- state: hook Blizzard's press functions and map them to our buttons. A
-- small poll releases the state if the key-up never arrives.
-------------------------------------------------------------------------------
local MULTI_PAGE = { MultiBarBottomLeft = 6, MultiBarBottomRight = 5, MultiBarRight = 3, MultiBarLeft = 4,
                     MultiBar5 = 13, MultiBar6 = 14, MultiBar7 = 15 }
local pressed = {}      -- btn -> base keys
local poll

local function BaseKey(key)
    if type(key) ~= "string" then return nil end
    if key:sub(-1) == "-" then return "-" end          -- the minus key itself
    return key:match("([^%-]+)$")
end

local function Release(btn)
    pressed[btn] = nil
    pcall(btn.SetButtonState, btn, "NORMAL", false)
end

-- base keys per button, cached (every key press used to allocate a table and
-- run GetBindingKey + pattern matching). Invalidated by UPDATE_BINDINGS /
-- the housing editor (AB:InvalidatePressKeys) and by a changed command name.
-- The cached list is shared read-only by `pressed`.
local pressKeys = setmetatable({}, { __mode = "k" })
local pressGen = 0
function AB:InvalidatePressKeys() pressGen = pressGen + 1 end

local function PressKeys(btn)
    local cmd = btn.commandName or ""
    local e = pressKeys[btn]
    if e and e.gen == pressGen and e.cmd == cmd then return e end
    local k1, k2 = GetBindingKey(cmd)
    e = { BaseKey(k1), BaseKey(k2) }
    e.gen, e.cmd = pressGen, cmd
    pressKeys[btn] = e
    return e
end

local function Press(btn)
    if not btn then return end
    pcall(btn.SetButtonState, btn, "PUSHED", true)
    pressed[btn] = PressKeys(btn)
    if not poll then
        poll = CreateFrame("Frame")
        poll:SetScript("OnUpdate", function(self)
            local any = false
            for b, keys in pairs(pressed) do
                local held = false
                for _, k in ipairs(keys) do
                    local ok, down = pcall(IsKeyDown, k)
                    if not ok or down then held = true end   -- unknown key names: wait for the up hook
                end
                if held then any = true else Release(b) end
            end
            if not any then self:Hide() end
        end)
    end
    poll:Show()
end

local function MainButton(id)
    local list = AB.buttons.MainBar
    return list and list[tonumber(id)]
end

function AB:HookKeyPress()
    if self.pressHooked then return end
    self.pressHooked = true
    if _G.ActionButtonDown then
        hooksecurefunc("ActionButtonDown", function(id) Press(MainButton(id)) end)
    end
    if _G.ActionButtonUp then
        hooksecurefunc("ActionButtonUp", function(id) local b = MainButton(id) if b then Release(b) end end)
    end
    if _G.MultiActionButtonDown then
        hooksecurefunc("MultiActionButtonDown", function(bar, id)
            local page = MULTI_PAGE[bar]
            if page then Press(AB.slotButtons[(page - 1) * 12 + id]) end
        end)
    end
    if _G.MultiActionButtonUp then
        hooksecurefunc("MultiActionButtonUp", function(bar, id)
            local page = MULTI_PAGE[bar]
            local b = page and AB.slotButtons[(page - 1) * 12 + id]
            if b then Release(b) end
        end)
    end
end
