-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: Blizzard viewers
--   viewer shells, hooks (installed once, guarded), item anchoring with a
--   deferred restore queue, offscreen parking, the Tracked Bars viewer park,
--   Blizzard settings panel callbacks and the Edit Mode layout check.
--
-- Never: Hide / SetParent / SetScale on pool frames, field writes on them,
-- calls into Blizzard paint methods. Geometry writes that answer a Blizzard
-- layout are deferred by one frame (Edit Mode / layout measuring).
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local issecretvalue = CDM.issecretvalue
local U = GUI.Utils

local PARK_X, PARK_Y = -10000, 10000

-------------------------------------------------------------------------------
-- Viewer lookup
-------------------------------------------------------------------------------
function CDM:Viewer(name)
    local v = _G[name]
    if type(v) == "table" and v.GetObjectType then return v end
    return nil
end

function CDM:IsSettingsOpen()
    local s = _G.CooldownViewerSettings
    if not s or not s.IsShown then return false end
    local ok, shown = pcall(s.IsShown, s)
    return ok and not issecretvalue(shown) and shown or false
end

-------------------------------------------------------------------------------
-- Anchoring Blizzard / own item frames
--   PlaceFrame stamps the expected anchor BEFORE writing, so the SetPoint
--   hook can tell our writes from Blizzard's.
-------------------------------------------------------------------------------
local function ScaleRatio(f, container)
    local ok, fe = pcall(f.GetEffectiveScale, f)
    local ce = container:GetEffectiveScale()
    if not ok or issecretvalue(fe) or type(fe) ~= "number" or fe <= 0 or not ce or ce <= 0 then return 1 end
    return fe / ce
end

local function ApplyAnchor(f, d)
    local a = d.anchor
    if not a then return end
    d.writing = true
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", a.rel, "TOPLEFT", a.x, a.y)
    f:SetSize(a.w, a.h)
    d.writing = nil
    d.moved = nil
end

-- x, y: offsets from the container's top left (container units, y down)
-- Unchanged target and nobody else touched the frame since our last write
-- (d.moved: foreign SetPoint hook / viewer layout pass): the writes are skipped.
function CDM:PlaceFrame(f, container, x, y, w, h)
    local d = self:FD(f)
    local s = d.blizz and ScaleRatio(f, container) or 1
    local nx, ny, nw, nh = x / s, -y / s, w / s, h / s
    local a = d.anchor
    if a and not d.moved and not d.parked and a.rel == container
        and a.x == nx and a.y == ny and a.w == nw and a.h == nh then
        d.scale = s
        return
    end
    a = a or {}
    a.rel, a.x, a.y, a.w, a.h = container, nx, ny, nw, nh
    d.anchor, d.scale, d.parked = a, s, nil
    ApplyAnchor(f, d)
end

function CDM:ParkFrame(f)
    local d = self:FD(f)
    d.anchor = nil
    pcall(f.SetAlpha, f, 0)
    if d.parked then return end
    d.parked = true
    d.writing = true
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", PARK_X, PARK_Y)
    d.writing = nil
end

-- deferred restore after Blizzard moved one of our frames
local pending, pendingScheduled = {}, false
local function FlushRestores()
    pendingScheduled = false
    for f in pairs(pending) do
        pending[f] = nil
        local d = CDM:PeekFD(f)
        if d and not d.writing then
            if d.anchor and d.claimGen == CDM.passGen then
                ApplyAnchor(f, d)
            elseif d.parked then
                d.parked = nil
                CDM:ParkFrame(f)
            else
                CDM:QueueReanchor(true)
            end
        end
    end
end

local function QueueRestore(f)
    pending[f] = true
    if pendingScheduled then return end
    pendingScheduled = true
    C_Timer.After(0, FlushRestores)
end

-- a foreign ClearAllPoints alone: the next pass must write again
local function OnItemCleared(f)
    local d = CDM:PeekFD(f)
    if d and not d.writing then d.moved = true end
end

local function OnItemSetPoint(f, _, rel)
    local d = CDM:PeekFD(f)
    if not d or d.writing then return end
    d.moved = true      -- foreign write: the next PlaceFrame writes again
    if d.anchor and rel == d.anchor.rel then return end
    QueueRestore(f)
end

-- re-assert every claimed anchor (after a viewer layout pass)
function CDM:ReassertAnchors(viewer)
    for f, d in pairs(self.claimed or {}) do
        if d.anchor and (not viewer or d.viewer == viewer) then QueueRestore(f) end
    end
end

-------------------------------------------------------------------------------
-- Instance hooks (lazy, once per frame; mixin hooks miss existing instances)
-------------------------------------------------------------------------------
local hookedItems = U.WeakTable()

function CDM:HookItem(f, family)
    if hookedItems[f] then return end
    hookedItems[f] = true
    hooksecurefunc(f, "SetPoint", OnItemSetPoint)
    hooksecurefunc(f, "ClearAllPoints", OnItemCleared)
    if family == "buff" and f.OnActiveStateChanged then
        hooksecurefunc(f, "OnActiveStateChanged", function() CDM:QueueReanchor(true) end)
    end
end

-------------------------------------------------------------------------------
-- Viewer hooks
-------------------------------------------------------------------------------
local hookedViewers = U.WeakTable()
local lastBuffDirect = 0
local sigParts, sigNums, viewerSigs = {}, {}, {}
local floor = math.floor

-- content / order signature of a viewer pool (cooldownID @ layoutIndex set).
-- Plain integer pairs are packed into numbers and compared against the
-- previous sorted list (no strings per item); anything else falls back to
-- the string signature. Returns changed.
local function SigChanged(pool, name)
    wipe(sigNums)
    local numeric = true
    for f in pool:EnumerateActive() do
        local c, l = f.cooldownID, f.layoutIndex
        if not issecretvalue(c) and not issecretvalue(l) then
            if type(c) == "number" and type(l) == "number" and c >= 0 and c < 2147483648 and l >= 0
                and l < 65536 and c == floor(c) and l == floor(l) then
                sigNums[#sigNums + 1] = c * 65536 + l
            else
                numeric = false
                break
            end
        end
    end
    local prev = viewerSigs[name]
    if numeric then
        table.sort(sigNums)
        local n = #sigNums
        local same = type(prev) == "table" and #prev == n
        if same then
            for i = 1, n do
                if prev[i] ~= sigNums[i] then same = false break end
            end
        end
        if same then return false end
        local t = type(prev) == "table" and prev or {}
        wipe(t)
        for i = 1, n do t[i] = sigNums[i] end
        viewerSigs[name] = t
        return true
    end
    wipe(sigParts)
    for f in pool:EnumerateActive() do
        local c, l = f.cooldownID, f.layoutIndex
        if not issecretvalue(c) and not issecretvalue(l) then
            sigParts[#sigParts + 1] = tostring(c) .. "@" .. tostring(l)
        end
    end
    table.sort(sigParts)
    local sig = table.concat(sigParts, ",")
    if sig == prev then return false end
    viewerSigs[name] = sig
    return true
end

local function OnViewerLayout(info)
    if not CDM.isSetup then return end
    if info.family == "bar" then
        if CDM.WakeTracking then CDM:WakeTracking() end
        return
    end
    -- the layout pass may have moved / resized our icons: never skip their next placement
    for _, d in pairs(CDM.claimed) do
        if d.viewer == info.name then d.moved = true end
    end
    -- a layout pass may mean Blizzard's settings changed (order / content).
    -- Buff churn never changes the settings: the buff pool only matters while
    -- Blizzard's buff list could not be read from the settings data.
    local isBuff = info.family == "buff"
    local v = (not isBuff or CDM.blizzBuffsSrc ~= "settings") and CDM:Viewer(info.name)
    local pool = v and v.itemFramePool
    local changed = false
    if pool and pool.EnumerateActive then
        changed = SigChanged(pool, info.name)
    end
    if changed then
        if isBuff then CDM.blizzBuffDirty = true else CDM.blizzDirty = true end
    end
    if info.family == "buff" then
        -- buffs are dynamic: reanchor right away (tiny guard collapses churn)
        local now = GetTime()
        if now - lastBuffDirect >= 0.05 then
            lastBuffDirect = now
            CDM:QueueReanchor(true)
        else
            CDM:QueueReanchor()
        end
    else
        CDM:ReassertAnchors(CDM:Viewer(info.name))
        -- content / order changed (settings edit, transform, new talent): full pass
        if changed then CDM:QueueReanchor() end
    end
end

local function HookViewer(info)
    local v = CDM:Viewer(info.name)
    if not v or hookedViewers[v] then return v ~= nil end
    hookedViewers[v] = true
    if v.RefreshLayout then
        hooksecurefunc(v, "RefreshLayout", function() OnViewerLayout(info) end)
    end
    local pool = v.itemFramePool
    if pool and pool.Acquire then
        hooksecurefunc(pool, "Acquire", function()
            if info.family == "buff" then CDM:QueueReanchor(true) end
            if info.tracking and CDM.WakeTracking then CDM:WakeTracking() end
        end)
    end
    -- new buff frames never flash at Blizzard's position (only after the first pass)
    if info.family == "buff" and v.OnAcquireItemFrame then
        hooksecurefunc(v, "OnAcquireItemFrame", function(_, item)
            -- 12.2: the item refuses our calls (its viewer is at alpha 0, its twin shows)
            if GUI.is122 then
                if CDM.initialPassDone then CDM:QueueReanchor(true) end
                return
            end
            if CDM.initialPassDone and item and item.SetAlpha and not CDM:IsSettingsOpen() then
                pcall(item.SetAlpha, item, 0)
                CDM:QueueReanchor(true)
            end
        end)
    end
    return true
end

local mixinsHooked = false
local function HookMixins()
    if mixinsHooked then return end
    mixinsHooked = true
    local function hook(mixin, fn)
        if type(mixin) == "table" and mixin.OnCooldownIDSet then hooksecurefunc(mixin, "OnCooldownIDSet", fn) end
    end
    hook(_G.CooldownViewerBuffIconItemMixin, function() CDM:QueueReanchor(true) end)
    hook(_G.CooldownViewerBuffBarItemMixin, function() if CDM.WakeTracking then CDM:WakeTracking() end end)
    local bump = function() CDM.resGen = (CDM.resGen or 0) + 1 end
    hook(_G.CooldownViewerEssentialItemMixin, bump)
    hook(_G.CooldownViewerUtilityItemMixin, bump)
end

local panelHooked = false
local function HookSettingsPanel()
    if panelHooked or not EventRegistry or not EventRegistry.RegisterCallback then return end
    panelHooked = true
    -- every edit in Blizzard's settings window (also fires on external updates:
    -- cheap here, it only queues a pass)
    pcall(EventRegistry.RegisterCallback, EventRegistry, "CooldownViewerSettings.OnDataChanged", function()
        CDM.blizzDirty = true
        C_Timer.After(0, function()
            CDM:QueueReanchor()
            GUI:Fire("CDM_CHANGED")
        end)
    end, CDM)
    EventRegistry:RegisterCallback("CooldownViewerSettings.OnHide", function()
        CDM.blizzDirty = true
        C_Timer.After(0.1, function() CDM:Changed(false) end)
        C_Timer.After(0.4, function() CDM:Changed(false) end)
    end, CDM)
end

local editModeHooked = false
local function HookEditMode()
    if editModeHooked or not _G.EditModeManagerFrame then return end
    editModeHooked = true
    hooksecurefunc(_G.EditModeManagerFrame, "Hide", function()
        C_Timer.After(0.1, function()
            CDM:ApplyViewerShells()
            CDM:Changed(false)
        end)
    end)
end

function CDM:InstallViewerHooks()
    for _, info in ipairs(self.VIEWERS) do HookViewer(info) end
    HookViewer({ name = self.BUFFBAR_VIEWER, family = "bar", tracking = true })
    HookMixins()
    HookSettingsPanel()
    HookEditMode()
end

-------------------------------------------------------------------------------
-- Shells: icon viewers stay in place at alpha 1 (their icons inherit the
-- viewer's visibility); the Tracked Bars viewer is parked offscreen.
-------------------------------------------------------------------------------
local buffBarGuard = false
local buffBarHooked = false

function CDM:ParkBuffBarViewer()
    local v = self:Viewer(self.BUFFBAR_VIEWER)
    if not v then return end
    if not self:TrackingEnabled() then return end
    pcall(v.SetAlpha, v, 0)
    if not buffBarHooked then
        buffBarHooked = true
        local function repark()
            if buffBarGuard then return end
            -- one frame later: re-parking inline would carry taint into Edit Mode's pass
            C_Timer.After(0, function() CDM:ParkBuffBarViewer() end)
        end
        hooksecurefunc(v, "SetPoint", repark)
        if v.SetAllPoints then hooksecurefunc(v, "SetAllPoints", repark) end
    end
    if InCombatLockdown() then
        -- Blizzard re-anchored it in combat: park again right after combat
        GUI:RunOOC(function() CDM:ParkBuffBarViewer() end, "cdm-bbpark")
        return
    end
    local ok, l, t = pcall(function() return v:GetLeft(), v:GetTop() end)
    if ok and not issecretvalue(l) and not issecretvalue(t) and l and t and l < PARK_X + 10 then return end
    buffBarGuard = true
    pcall(function()
        v:ClearAllPoints()
        v:SetPoint("TOPLEFT", UIParent, "TOPLEFT", PARK_X, PARK_Y)
    end)
    buffBarGuard = false
end

function CDM:TrackingEnabled()
    return self.db and self.db.tracking and self.db.tracking.enabled and true or false
end

function CDM:ApplyViewerShells()
    if not self.isSetup then return end
    self:InstallViewerHooks()
    GUI:RunOOC(function()
        for _, info in ipairs(CDM.VIEWERS) do
            local v = CDM:Viewer(info.name)
            if v then pcall(v.EnableMouse, v, false) end
        end
        CDM:ParkBuffBarViewer()
    end, "cdm-shells")
    if InCombatLockdown() then self:ParkBuffBarViewer() end
end

-- viewer alpha vote: a viewer goes to alpha 0 only when every bar showing its
-- icons is hidden (icons inherit the viewer's alpha)
function CDM:ApplyViewerAlpha(votes)
    -- 12.2: the viewers stay at alpha 0, the twins show the icons (Twins.lua)
    if GUI.is122 and self.ViewerAlpha122 and self:ViewerAlpha122() then return end
    for _, info in ipairs(self.VIEWERS) do
        local v = self:Viewer(info.name)
        if v then
            local want = (votes[info.name] == false) and 0 or 1
            pcall(v.SetAlpha, v, want)
        end
    end
end

-------------------------------------------------------------------------------
-- Proc alerts (hooked before PLAYER_LOGIN: Blizzard re-fires active procs)
-------------------------------------------------------------------------------
CDM.procOn = U.WeakTable()
local alertsHooked = false

local function IsViewerItem(frame)
    if type(frame) ~= "table" then return false end
    local ok, v = pcall(function() return frame.viewerFrame end)
    if not ok or v == nil then return false end
    for _, info in ipairs(CDM.VIEWERS) do
        if _G[info.name] == v then return true end
    end
    return false
end

function CDM:InstallAlertHooks()
    if alertsHooked then return end
    local M = _G.ActionButtonSpellAlertManager
    if not M or not M.ShowAlert then return end
    alertsHooked = true
    hooksecurefunc(M, "ShowAlert", function(_, frame)
        if not IsViewerItem(frame) then return end
        -- 12.2: the item and its alert frame refuse our calls: the glow goes to its twin
        if GUI.is122 and CDM.TwinAlert then
            CDM:TwinAlert(frame, true)
            return
        end
        CDM.procOn[frame] = true
        if CDM.UpdateProcGlow then CDM:UpdateProcGlow(frame) end
    end)
    if M.HideAlert then
        hooksecurefunc(M, "HideAlert", function(_, frame)
            if GUI.is122 and CDM.TwinAlert then
                CDM:TwinAlert(frame, false)      -- (cheap: only items it saw shown)
                return
            end
            if not CDM.procOn[frame] then return end
            CDM.procOn[frame] = nil
            if CDM.UpdateProcGlow then CDM:UpdateProcGlow(frame) end
        end)
    end
end

-------------------------------------------------------------------------------
-- Opening Blizzard's Cooldown Manager settings without taint
--   Show() from addon code would run Blizzard's OnShow tainted (it creates the
--   layout restore point there - a later "Revert" would carry the taint into
--   the layout). Instead one shared SecureActionButton runs Blizzard's own
--   slash command (SLASH_COOLDOWNMANAGER1) as a macro: the hardware click
--   executes Blizzard's handler securely. The secure button is laid over the
--   visible options button while the mouse is on it (out of combat only, no
--   anchoring to our frames, so nothing of ours becomes protected).
--   CDM:AttachSettingsOpener(button[, tip])   used by every such button
--   CDM:ToggleBlizzardSettings()              fallback click (combat / no command): hint only
-------------------------------------------------------------------------------
local opener

local function SettingsSlash()
    local c = rawget(_G, "SLASH_COOLDOWNMANAGER1")
    if type(c) == "string" and not issecretvalue(c) and c:sub(1, 1) == "/" then return c end
    return nil
end
CDM.SettingsSlash = SettingsSlash

local function ParkOpener()
    if not opener or InCombatLockdown() then return end
    local t = opener.target
    opener.target = nil
    opener:Hide()
    opener:ClearAllPoints()
    if t and not t.isDisabled then GUI:SetBorderColor(t, GUI.Theme:Color("border")) end
end

local function Opener()
    if opener then return opener end
    if InCombatLockdown() then return nil end
    local b = CreateFrame("Button", "GravityUI_CDMSettingsOpener", UIParent, "SecureActionButtonTemplate")
    b:SetFrameStrata("TOOLTIP")
    b:SetFrameLevel(100)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type", "macro")
    b:Hide()
    b:SetScript("OnEnter", function(self)
        local t = self.target
        if not t then return end
        GUI:SetBorderColor(t, GUI.Theme:Accent())
        if self.tip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self.title or "Blizzard settings", 1, 1, 1)
            GameTooltip:AddLine(self.tip, 0.75, 0.77, 0.8, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function()
        GameTooltip_Hide()
        ParkOpener()
    end)
    b:SetScript("PostClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        C_Timer.After(0.1, ParkOpener)
    end)
    -- a protected frame can only be hidden before the lockdown starts
    GUI:RegisterEvent("PLAYER_REGEN_DISABLED", b, function() ParkOpener() end)
    opener = b
    return b
end

-- lay the secure button over `target` (absolute screen position, no anchor to it)
local function PlaceOpener(target)
    if InCombatLockdown() or target.isDisabled or not target:IsVisible() then return end
    local cmd = SettingsSlash()
    if not cmd then return end
    local b = Opener()
    if not b then return end
    local l, bt, w, h = target:GetRect()
    if not l then return end
    local s = target:GetEffectiveScale() / UIParent:GetEffectiveScale()
    b:SetAttribute("macrotext", cmd)
    b:ClearAllPoints()
    b:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l * s, bt * s)
    b:SetSize(w * s, h * s)
    b.target = target
    b.tip = U.FrameData(target).cdmOpenerTip
    b.title = target.text and target.text:GetText() or nil
    b:Show()
end

function CDM:AttachSettingsOpener(target, tip)
    if not target then return target end
    local fd = U.FrameData(target)
    fd.cdmOpenerTip = tip
    if fd.cdmOpener then return target end
    fd.cdmOpener = true
    target:HookScript("OnEnter", PlaceOpener)
    target:HookScript("OnHide", function(self)
        if opener and opener.target == self then ParkOpener() end
    end)
    return target
end

-- normal click on the visible button: only reached when the secure overlay is
-- not up (combat, command unavailable). Never Show() the panel from here.
function CDM:ToggleBlizzardSettings()
    if InCombatLockdown() then
        self:Print("Blizzard's Cooldown Manager settings can't be opened from GravityUI in combat.")
        return
    end
    local cmd = SettingsSlash()
    if cmd then
        self:Print(("Type %s in chat to open Blizzard's Cooldown Manager settings."):format(cmd))
    else
        self:Print("Open Blizzard's Cooldown Manager settings with its key binding (Key Bindings > Interface) or from Edit Mode.")
    end
end

-------------------------------------------------------------------------------
-- Edit Mode layout check: the viewers must stay "Always" visible (a hidden
-- viewer hides / freezes our icons) and the buff icon viewer has to hide
-- inactive buffs. Detect and ask; never save or reload on our own.
-------------------------------------------------------------------------------
local function EditModeEnums()
    local E = Enum
    if not (C_EditMode and C_EditMode.GetLayouts and E and E.EditModeSystem and E.EditModeSystem.CooldownViewer
            and E.EditModeCooldownViewerSetting and E.CooldownViewerVisibleSetting
            and E.EditModeCooldownViewerSystemIndices) then
        return nil
    end
    return {
        system   = E.EditModeSystem.CooldownViewer,
        vis      = E.EditModeCooldownViewerSetting.VisibleSetting,
        always   = E.CooldownViewerVisibleSetting.Always,
        hide     = E.EditModeCooldownViewerSetting.HideWhenInactive,
        buffIcon = E.EditModeCooldownViewerSystemIndices.BuffIcon,
        buffBar  = E.EditModeCooldownViewerSystemIndices.BuffBar,
        names    = {
            [E.EditModeCooldownViewerSystemIndices.Essential or -1] = "Essential Cooldowns",
            [E.EditModeCooldownViewerSystemIndices.Utility or -2]   = "Utility Cooldowns",
            [E.EditModeCooldownViewerSystemIndices.BuffIcon or -3]  = "Tracked Buffs",
            [E.EditModeCooldownViewerSystemIndices.BuffBar or -4]   = "Tracked Bars",
        },
    }
end

-- returns layoutInfo (with presets merged in front, the format the client
-- expects back), the active layout and the list of problems
local function ScanLayout()
    local E = EditModeEnums()
    if not E then return nil end
    local ok, info = pcall(C_EditMode.GetLayouts)
    if not ok or type(info) ~= "table" or type(info.layouts) ~= "table" then return nil end
    local presets = {}
    local M = _G.EditModePresetLayoutManager
    if M and M.GetCopyOfPresetLayouts then
        local ok2, p = pcall(M.GetCopyOfPresetLayouts, M)
        if ok2 and type(p) == "table" then presets = p end
    end
    local merged = {}
    for _, l in ipairs(presets) do merged[#merged + 1] = l end
    for _, l in ipairs(info.layouts) do merged[#merged + 1] = l end
    info.layouts = merged
    local idx = info.activeLayout
    if type(idx) ~= "number" then return nil end
    local layout = merged[idx]
    if not layout or type(layout.systems) ~= "table" then return nil end
    local isPreset = idx <= #presets
    local problems, fixes = {}, {}
    for _, sys in ipairs(layout.systems) do
        if sys.system == E.system and type(sys.settings) == "table" then
            local relevant = sys.systemIndex ~= E.buffBar or CDM:TrackingEnabled()
            for _, s in ipairs(sys.settings) do
                if relevant and s.setting == E.vis and s.value ~= E.always then
                    problems[#problems + 1] = (E.names[sys.systemIndex] or "Cooldown viewer") .. ": visibility is not \"Always\""
                    fixes[#fixes + 1] = { s = s, value = E.always }
                elseif s.setting == E.hide and sys.systemIndex == E.buffIcon and s.value ~= 1 then
                    problems[#problems + 1] = "Tracked Buffs: \"Hide when inactive\" is off"
                    fixes[#fixes + 1] = { s = s, value = 1 }
                end
            end
        end
    end
    return info, layout, problems, fixes, isPreset
end

StaticPopupDialogs["GRAVITYUI_CDM_LAYOUT"] = {
    text = "%s",
    button1 = "Fix & Reload",
    button2 = "Not now",
    button3 = "Don't ask again",
    OnAccept = function() CDM:FixEditModeLayout() end,
    OnAlt = function() GUI.db.global.cdmLayoutCheckOff = true end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

StaticPopupDialogs["GRAVITYUI_CDM_LAYOUT_MANUAL"] = {
    text = "%s",
    button1 = OKAY,
    button2 = "Don't ask again",
    OnCancel = function(_, _, reason)
        if reason == "clicked" then GUI.db.global.cdmLayoutCheckOff = true end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local MANUAL = "Open Blizzard's Edit Mode (Esc > Edit Mode), select the Cooldown Manager frames and set "
    .. "|cffffffffVisibility|r to |cffffffffAlways|r (Tracked Buffs: enable |cffffffffHide when inactive|r)."

function CDM:CheckEditModeLayout(force)
    if not self.db.editModeCheck and not force then return end
    if GUI.db.global.cdmLayoutCheckOff and not force then return end
    if InCombatLockdown() then
        GUI:RunOOC(function() CDM:CheckEditModeLayout(force) end, "cdm-layoutcheck")
        return
    end
    local info, _, problems, _, isPreset = ScanLayout()
    if not info then
        if force then self:Print("The Edit Mode layout could not be read.") end
        return
    end
    if #problems == 0 then
        GUI.db.global.cdmLayoutFixPending = nil
        if force then self:Print("Edit Mode layout: everything is set up correctly.") end
        return
    end
    local list = "|cFF30D1FFGravity|rUI Cooldown Manager\n\nYour Edit Mode layout hides Blizzard's cooldown viewers:\n\n"
        .. table.concat(problems, "\n") .. "\n\n"
    if isPreset or GUI.db.global.cdmLayoutFixPending then
        -- presets can't be saved / the last fix did not stick: manual steps only
        StaticPopup_Show("GRAVITYUI_CDM_LAYOUT_MANUAL", list .. MANUAL)
        return
    end
    StaticPopup_Show("GRAVITYUI_CDM_LAYOUT", list .. "Fix the layout and reload the UI now?")
end

function CDM:FixEditModeLayout()
    if InCombatLockdown() then self:Print("Not available in combat.") return end
    local info, _, problems, fixes, isPreset = ScanLayout()
    if not info or isPreset or #problems == 0 then return end
    for _, f in ipairs(fixes) do f.s.value = f.value end
    local ok, err = pcall(C_EditMode.SaveLayouts, info)
    if not ok then
        self:Print("Saving the Edit Mode layout failed:", tostring(err))
        StaticPopup_Show("GRAVITYUI_CDM_LAYOUT_MANUAL", MANUAL)
        return
    end
    -- loop breaker: if the problem is still there next session, show manual steps
    GUI.db.global.cdmLayoutFixPending = true
    ReloadUI()
end

CDM.broken = nil
