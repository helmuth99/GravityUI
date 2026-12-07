-------------------------------------------------------------------------------
-- GravityUI - Action Bars: shaman totem bar (WoW Forever only)
--
-- Blizzard's call totem bar (MultiCastActionBarFrame: Call of the Elements,
-- the four element slots with their totem buttons and flyouts, Totemic
-- Recall) stays Blizzard's: its own secure code fills, pages, shows and hides
-- it. While "Manage totem bar" is on we only
--   * pin the bar frame to our Edit Mode holder (plain widget methods - the
--     frame is an Edit Mode system; the overrides would taint the anchor pass),
--   * lay the shown buttons out in a row / column at our size and spacing,
--   * skin the buttons (art faded, icon cropped, our border, theme fonts for
--     the keybind and cooldown numbers),
--   * fade it like our other bars (always / mouseover / hidden).
-- Every anchor / scale / parent write happens out of combat (GUI:RunOOC);
-- Blizzard's in-combat re-anchors are answered once combat ends. Nothing is
-- written onto Blizzard frames (all state in weak tables), no statehidden.
-- Off: Blizzard's bar is never touched (turning it off asks for a reload).
-- Shamans only; Retail never loads any of this (no MultiCast bar there).
-------------------------------------------------------------------------------
local _, GUI = ...
local AB = GUI:GetModule("ActionBars")
if not AB or not GUI.isForever then return end

local U, T = GUI.Utils, GUI.Theme
local issecretvalue = issecretvalue or function() return false end
local pcall, ipairs, max, floor = pcall, ipairs, math.max, math.floor

local KEY, MOVER = "totem", "AB_TotemBar"
local BTN = 30          -- Blizzard's button size inside the bar (its own units)
local ZOOM = 0.08

-- Forever-only special element + defaults (Retail profiles never see them)
AB.SPECIAL[KEY] = { key = KEY, label = "Call Totem Bar", mover = MOVER, pos = { "BOTTOM", "BOTTOM", -150, 130 } }
GUI.defaults.profile.actionbars[KEY] = {
    enabled     = true,
    visibility  = "always",            -- always | mouseover | hidden
    size        = 32,                   -- button size in pixels
    spacing     = 2,
    orientation = "HORIZONTAL",         -- HORIZONTAL | VERTICAL
    alpha       = 1,
    mouseover   = { fadeAlpha = 0, fadeIn = 0.15, fadeOut = 0.3, delay = 0.5, showInCombat = false },
    skin        = true,
    hotkey      = true,
    hotkeySize  = 10,
    timer       = true,                 -- cooldown numbers
    timerSize   = 12,
    flyoutSide  = "RIGHT",              -- vertical bar: flyout to the RIGHT / LEFT
}

local TB = {}
AB.TotemBar = TB

local function DB() return AB.db[KEY] end
local function Bar() return _G.MultiCastActionBarFrame end
local function IsShaman()
    local _, class = UnitClass("player")
    return class == "SHAMAN"
end

-- Blizzard's buttons (looked up lazily: the bar is created by FrameXML)
local SUMMON, RECALL
local SLOT, ACT = {}, {}
local function Buttons()
    SUMMON = _G.MultiCastSummonSpellButton
    RECALL = _G.MultiCastRecallSpellButton
    for i = 1, 4 do SLOT[i] = _G["MultiCastSlotButton" .. i] end
    for i = 1, 12 do ACT[i] = _G["MultiCastActionButton" .. i] end
end

local function Each(fn)
    if SUMMON then fn(SUMMON, "MULTICASTSUMMONBUTTON1") end
    if RECALL then fn(RECALL, "MULTICASTRECALLBUTTON1") end
    for i = 1, 12 do
        if ACT[i] then fn(ACT[i], "MULTICASTACTIONBUTTON" .. i) end
    end
end

function AB:TotemBarWanted()
    local cfg = DB()
    return cfg and cfg.enabled and IsShaman() and Bar() ~= nil or false
end

-------------------------------------------------------------------------------
-- Look
-------------------------------------------------------------------------------
local savedAlpha = setmetatable({}, { __mode = "k" })   -- faded texture -> alpha before
local unmasked   = setmetatable({}, { __mode = "k" })   -- icon -> removed mask
local overlay    = setmetatable({}, { __mode = "k" })   -- button -> our border / text frame

local function Fade(tex)
    if not tex or not tex.SetAlpha then return end
    if savedAlpha[tex] == nil then
        local a = tex:GetAlpha()
        if issecretvalue(a) then a = 1 end
        savedAlpha[tex] = a
    end
    tex:SetAlpha(0)
end

local function Unfade(tex)
    local a = tex and savedAlpha[tex]
    if a == nil then return end
    tex:SetAlpha(a)
    savedAlpha[tex] = nil
end

-- Blizzard's art of a button: icon frame, slot art / background, element ring
local function Art(btn, fn)
    fn(btn.GetNormalTexture and btn:GetNormalTexture())
    fn(btn.SlotArt)
    fn(btn.SlotBackground)
    fn(btn.overlayTex)
    local name = btn.GetName and btn:GetName()
    if name and (btn == SUMMON or btn == RECALL) then fn(_G[name .. "Highlight"]) end
end

local function Overlay(btn)
    local o = overlay[btn]
    if o then return o end
    o = CreateFrame("Frame", nil, btn)
    o:SetAllPoints(btn)
    GUI:CreateBackdrop(o)
    o.key = o:CreateFontString(nil, "OVERLAY")
    o.key:SetPoint("TOPRIGHT", o, "TOPRIGHT", -1, -2)
    overlay[btn] = o
    return o
end

local function SkinButton(btn, cfg, scale, bind)
    local o = Overlay(btn)
    if cfg.skin then
        Art(btn, Fade)
        local icon = btn.icon or btn.Icon
        if icon then
            local mask = btn.IconMask
            if mask and not unmasked[icon] and icon.RemoveMaskTexture then
                if pcall(icon.RemoveMaskTexture, icon, mask) then unmasked[icon] = mask end
            end
            pcall(icon.SetTexCoord, icon, ZOOM, 1 - ZOOM, ZOOM, 1 - ZOOM)
        end
        o:SetFrameLevel(btn:GetFrameLevel() + 3)
        o:Show()
        GUI:SetBackdropColor(o, 0, 0, 0, 0)
        GUI:SetBorderSize(o, 1)
        GUI:SetBorderColor(o, T:Color("border"))
    else
        Art(btn, Unfade)
        local icon = btn.icon or btn.Icon
        if icon and unmasked[icon] then
            pcall(icon.AddMaskTexture, icon, unmasked[icon])
            unmasked[icon] = nil
            pcall(icon.SetTexCoord, icon, 0, 1, 0, 1)
        end
        GUI:SetBorderSize(o, 0)
    end
    -- keybind: our own text (theme font, abbreviated like the other bars)
    local hk = btn.HotKey
    local key = bind and GetBindingKey(bind)
    if cfg.hotkey and key then
        if hk then hk:SetAlpha(0) end
        -- the overlay sits inside the scaled bar: counter-scale the font size
        AB:ApplyFont(o.key, max(6, floor((cfg.hotkeySize or 10) / scale + 0.5)))
        o.key:SetTextColor(1, 1, 1, 1)
        o.key:SetText(AB:FormatKey(key))
        o.key:Show()
    else
        o.key:Hide()
        if hk then hk:SetAlpha(cfg.hotkey and 1 or 0) end
    end
    -- cooldown numbers
    local cd = btn.cooldown or btn.Cooldown
    if cd and cd.SetHideCountdownNumbers then
        cd:SetHideCountdownNumbers(not cfg.timer)
        local fs = cd.GetCountdownFontString and cd:GetCountdownFontString()
        if fs and cfg.timer then AB:ApplyFont(fs, max(6, floor((cfg.timerSize or 12) / scale + 0.5))) end
    end
end

function AB:SkinTotemBar()
    if not TB.owned then return end
    local cfg = DB()
    local scale = TB.scale or 1
    Each(function(btn, bind) SkinButton(btn, cfg, scale, bind) end)
    if cfg.skin then
        for i = 1, 4 do if SLOT[i] then Fade(SLOT[i].overlayTex) end end
    end
end

-------------------------------------------------------------------------------
-- Layout (out of combat only)
-------------------------------------------------------------------------------
local order = {}

local function ButtonUnit()
    local s = SLOT[1] and SLOT[1]:GetWidth()
    if type(s) == "number" and not issecretvalue(s) and s > 1 then return s end
    return BTN
end

local function Layout()
    local bar, holder, cfg = Bar(), TB.holder, DB()
    if not (bar and holder) then return end
    local B = AB:Base()
    local unit = ButtonUnit()
    local scale = (cfg.size or 32) / unit
    TB.scale = scale
    local gap = (cfg.spacing or 2) / scale
    local vertical = cfg.orientation == "VERTICAL"

    wipe(order)
    if SUMMON and SUMMON:IsShown() then order[#order + 1] = SUMMON end
    local n = bar.numActiveSlots
    if type(n) ~= "number" or issecretvalue(n) then n = 4 end
    for i = 1, n do if SLOT[i] then order[#order + 1] = SLOT[i] end end
    if RECALL and RECALL:IsShown() then order[#order + 1] = RECALL end
    local count = max(1, #order)

    -- every button hangs from the holder (Edit Mode may move the bar frame in
    -- combat; the buttons stay where we put them). Blizzard's bar update
    -- re-anchors the first slot by BOTTOMLEFT and Totemic Recall by LEFT
    -- (without clearing): the same points are used here, so an update that
    -- lands in combat moves them but never stretches them between two anchors.
    for i, b in ipairs(order) do
        local off = (i - 1) * (unit + gap)
        local x, y = vertical and 0 or off, vertical and -off or 0
        b:ClearAllPoints()
        if b == RECALL then
            b:SetPoint("LEFT", holder, "TOPLEFT", x, y - unit / 2)
        else
            b:SetPoint("BOTTOMLEFT", holder, "TOPLEFT", x, y - unit)
        end
    end
    -- the totem buttons of every flyout page sit on their element slot
    local first = (SUMMON and order[1] == SUMMON) and 1 or 0
    for i = 1, 12 do
        local b = ACT[i]
        if b then
            local off = (first + (i - 1) % 4) * (unit + gap)
            b:ClearAllPoints()
            b:SetPoint("CENTER", holder, "TOPLEFT", (vertical and 0 or off) + unit / 2, -(vertical and off or 0) - unit / 2)
        end
    end

    local len = count * unit + (count - 1) * gap
    if vertical then bar:SetSize(unit, len) else bar:SetSize(len, unit) end
    B.SetScale(bar, scale)
    B.ClearAllPoints(bar)
    B.SetPoint(bar, "TOPLEFT", holder, "TOPLEFT", 0, 0)
    -- holder in screen units (the bar's buttons are scaled)
    local px = count * (cfg.size or 32) + (count - 1) * (cfg.spacing or 2)
    if vertical then
        GUI:SetMoverSize(MOVER, cfg.size or 32, px)
    else
        GUI:SetMoverSize(MOVER, px, cfg.size or 32)
    end
end

-- hidden: the bar goes under our hidden parent (its key bindings keep
-- casting); back to its own parent otherwise
local function ApplyParent()
    local bar, cfg = Bar(), DB()
    if not bar then return end
    local B = AB:Base()
    local hide = cfg.visibility == "hidden" and not GUI:IsUnlocked()
    if hide and not TB.parked then
        TB.homeParent = TB.homeParent or bar:GetParent()
        B.SetParent(bar, AB:HiddenParent())
        TB.parked = true
    elseif not hide and TB.parked then
        B.SetParent(bar, TB.homeParent or UIParent)
        TB.parked = false
    end
end

function AB:RefreshTotemBar()
    if not TB.owned then return end
    if self.Swapping() then return end          -- re-run after the talent switch
    GUI:RunOOC(function()
        if not TB.owned then return end
        Layout()
        ApplyParent()
        AB:SkinTotemBar()
        AB:UpdateFadeTargets()
    end, "ab-totem")
end

-------------------------------------------------------------------------------
-- Flyout side for a vertical bar (the flyout frame and its arrow are not
-- secure; Blizzard re-adds its point on every open)
-------------------------------------------------------------------------------
local function OnFlyoutArrow(arrow, _, parent)
    if not (TB.owned and arrow and parent) or arrow:GetParent() ~= parent then return end
    local cfg = DB()
    if cfg.orientation ~= "VERTICAL" then return end
    arrow:ClearAllPoints()
    if cfg.flyoutSide == "LEFT" then
        arrow:SetPoint("RIGHT", parent, "LEFT", 0, 0)
    else
        arrow:SetPoint("LEFT", parent, "RIGHT", 0, 0)
    end
end

local function OnFlyoutToggle(flyout, _, parent)
    if not (TB.owned and flyout and parent) or not flyout:IsShown() then return end
    local cfg = DB()
    if cfg.orientation ~= "VERTICAL" then return end
    flyout:ClearAllPoints()
    if cfg.flyoutSide == "LEFT" then
        flyout:SetPoint("BOTTOMRIGHT", parent, "BOTTOMLEFT", -2, 0)
    else
        flyout:SetPoint("BOTTOMLEFT", parent, "BOTTOMRIGHT", 2, 0)
    end
end

-------------------------------------------------------------------------------
-- Setup (once, out of combat)
-------------------------------------------------------------------------------
function AB:SetupTotemBar()
    if TB.setup or not self:TotemBarWanted() then return end
    if InCombatLockdown() then
        GUI:RunOOC(function() AB:SetupTotemBar() end, "ab-totem-setup")
        return
    end
    TB.setup = true
    Buttons()
    local bar = Bar()
    local info = self.SPECIAL[KEY]
    TB.holder = GUI:CreateMover(MOVER, info.label, 200, DB().size or 32, info.pos)
    TB.holder:EnableMouse(false)
    if self.EditTabs then GUI:SetMoverSettings(MOVER, self:EditTabs(KEY)) end
    TB.owned = true

    -- Edit Mode must not select / drag it, and the bare frame takes no clicks
    if bar.Selection then
        Fade(bar.Selection)
        self:SafeEnableMouse(bar.Selection, false)
        hooksecurefunc(bar.Selection, "Show", function(sel) sel:SetAlpha(0) end)
    end
    self:SafeEnableMouse(bar, false)

    -- Blizzard re-anchors the system (layout apply, bottom bar stack, snap
    -- break) and re-lays its first slot / recall on every bar update
    local function Again() AB.Later("totem-refresh", function() AB:RefreshTotemBar() end) end
    if bar.ApplySystemAnchor then hooksecurefunc(bar, "ApplySystemAnchor", Again) end
    if bar.BreakFrameSnap then hooksecurefunc(bar, "BreakFrameSnap", Again) end
    local mgr = _G.EditModeManagerFrame
    if mgr and mgr.UpdateBottomActionBarPositions then
        hooksecurefunc(mgr, "UpdateBottomActionBarPositions", Again)
    end
    if _G.MultiCastActionBarFrame_Update then hooksecurefunc("MultiCastActionBarFrame_Update", Again) end
    if _G.MultiCastFlyoutFrameOpenButton_Show then
        hooksecurefunc("MultiCastFlyoutFrameOpenButton_Show", OnFlyoutArrow)
    end
    if _G.MultiCastFlyoutFrame and _G.MultiCastFlyoutFrame_ToggleFlyout then
        hooksecurefunc("MultiCastFlyoutFrame_ToggleFlyout", OnFlyoutToggle)
    end

    -- mouseover fading: hover edges of the bar's buttons
    local function Hover() AB:OnBarHover(KEY) end
    Each(function(btn)
        pcall(btn.HookScript, btn, "OnEnter", Hover)
        pcall(btn.HookScript, btn, "OnLeave", Hover)
    end)
    for i = 1, 4 do
        if SLOT[i] then
            pcall(SLOT[i].HookScript, SLOT[i], "OnEnter", Hover)
            pcall(SLOT[i].HookScript, SLOT[i], "OnLeave", Hover)
        end
    end

    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "UPDATE_BINDINGS", "PLAYER_ENTERING_WORLD" }) do ev:RegisterEvent(e) end
    ev:SetScript("OnEvent", function(_, e)
        if e == "UPDATE_BINDINGS" then
            AB:SkinTotemBar()
        else
            AB:RefreshTotemBar()
        end
    end)
    GUI:On("UNLOCK_CHANGED", TB, function() AB:RefreshTotemBar() end)
    GUI:On("THEME_CHANGED", TB, function() AB:SkinTotemBar() end)
    if GUI.Compat.OnTalentSwapDone then GUI.Compat.OnTalentSwapDone(function() AB:RefreshTotemBar() end) end

    self:RefreshTotemBar()
end

-- fade target (alpha on Blizzard's bar frame, like the micro menu / bag bar)
function AB:TotemFadeTarget()
    local bar = Bar()
    if TB.owned and bar then
        self.fadeTargets[KEY] = { frame = bar, cfg = function() return AB.db[KEY] end }
    else
        self.fadeTargets[KEY] = nil
    end
end
