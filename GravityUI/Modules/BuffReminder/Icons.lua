-------------------------------------------------------------------------------
-- GravityUI - Buff Reminder: reminder bar
--   * visual icons (plain frames) on a container that follows the mover
--     "BR_Reminders" - they can change freely in combat;
--   * one secure action button per icon on a separate click layer, set up
--     out of combat only and hidden when combat starts (left-click applies
--     the buff / item; middle-click hides the reminder until the next
--     loading screen; buffs I miss ask for them in chat);
--   * important reminders (raid buffs I can cast, beacons) may follow the
--     mouse cursor instead.
-------------------------------------------------------------------------------
local _, GUI = ...
local BR = GUI:GetModule("BuffReminder")
if not BR then return end

local T = GUI.Theme
local U = GUI.Utils
local LCG = LibStub and LibStub("LibCustomGlow-1.0", true)

local MOVER = "BR_Reminders"
BR.REMINDER_MOVER = MOVER
local PREVIEW_COUNT = 5

local R = { icons = {}, clicks = {}, cursorIcons = {}, shownKeys = {}, firstPass = true }
BR.R = R

local function DB() return BR.DB() end
local function Disp() return DB().display end

-------------------------------------------------------------------------------
-- Glow
-------------------------------------------------------------------------------
local function GlowColor(g)
    if g.colorMode == "accent" then local r, gg, b = T:Accent() return { r, gg, b, 1 } end
    if g.colorMode == "class" then local r, gg, b = U.ClassColor(BR.class) return { r, gg, b, 1 } end
    if g.colorMode == "custom" then local c = g.color return { c[1], c[2], c[3], c[4] or 1 } end
    return nil
end
BR.GlowColor = GlowColor

local function StopGlow(host)
    if not LCG or not host then return end
    pcall(LCG.ProcGlow_Stop, host, "gbr")
    pcall(LCG.ButtonGlow_Stop, host)
    pcall(LCG.PixelGlow_Stop, host, "gbr")
    pcall(LCG.AutoCastGlow_Stop, host, "gbr")
end
BR.StopGlow = StopGlow

local function StartGlow(host, style, color)
    if not LCG or not host or style == "none" then return end
    if style == "button" then
        pcall(LCG.ButtonGlow_Start, host, color)
    elseif style == "pixel" then
        pcall(LCG.PixelGlow_Start, host, color, 8, 0.25, nil, 2, 0, 0, false, "gbr")
    elseif style == "autocast" then
        pcall(LCG.AutoCastGlow_Start, host, color, 4, 0.125, 1, 0, 0, "gbr")
    else
        GUI.Utils.ProcGlowStart(LCG, host, { color = color, key = "gbr", startAnim = false })
    end
end
BR.StartGlow = StartGlow

-------------------------------------------------------------------------------
-- Tooltip / clicks (shared by visual icons and secure buttons)
-------------------------------------------------------------------------------
local function ShowTooltip(owner, e)
    if not e or not DB().reminders.tooltips then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local tip = e.tip or {}
    local ok = false
    if tip.item then ok = pcall(GameTooltip.SetItemByID, GameTooltip, tip.item)
    elseif tip.spell then ok = pcall(GameTooltip.SetSpellByID, GameTooltip, tip.spell) end
    if not ok then GameTooltip:AddLine(tip.text or e.label or "", 1, 1, 1, true) end
    if e.tipExtra then GameTooltip:AddLine(e.tipExtra, 1, 0.75, 0.2, true) end
    if not e.preview then
        if e.action then GameTooltip:AddLine("Left-click: apply (out of combat)", 0.6, 0.8, 1) end
        GameTooltip:AddLine("Middle-click: hide until the next loading screen", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local lastHint = 0
local function HandleClick(e, button, fromSecure)
    if not e or e.preview then return end
    if button == "MiddleButton" then
        BR.dismissed[e.key] = true
        GameTooltip:Hide()
        BR:RequestRefresh(0)
        return
    end
    if button ~= "LeftButton" then return end
    if e.request then
        if e.key == "consumable:healthstone" then BR:RequestBuff("healthstone", e.request)
        else BR:RequestBuff(e.key, e.request) end
    elseif e.action and not fromSecure and DB().reminders.combatHint and GetTime() - lastHint > 2.5 then
        lastHint = GetTime()
        if UIErrorsFrame then UIErrorsFrame:AddMessage("Click to use is disabled in combat.", 1, 0.3, 0.3) end
    end
end

-------------------------------------------------------------------------------
-- Visual icon
-------------------------------------------------------------------------------
local function NewIcon(parent)
    local o = {}
    local f = CreateFrame("Button", nil, parent)
    f:RegisterForClicks("AnyUp")
    o.frame = f
    o.ring = f:CreateTexture(nil, "BACKGROUND")       -- round border (circle shape)
    o.ring:SetTexture(GUI.Media.tex.circle)
    o.ring:Hide()
    o.tex = f:CreateTexture(nil, "ARTWORK")
    o.tex:SetPoint("TOPLEFT")
    o.tex:SetPoint("BOTTOMRIGHT")
    o.mask = f:CreateMaskTexture()
    o.mask:SetTexture(GUI.Media.tex.circle, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    o.mask:SetAllPoints(o.tex)
    o.border = CreateFrame("Frame", nil, f)
    o.border:SetAllPoints(f)
    GUI:CreateBackdrop(o.border, { shadow = true })
    GUI:SetBackdropColor(o.border, 0, 0, 0, 0)
    o.glow = CreateFrame("Frame", nil, f)
    o.glow:SetAllPoints(f)
    o.quality = o.border:CreateTexture(nil, "OVERLAY")
    o.quality:SetSize(14, 14)
    o.quality:SetPoint("TOPLEFT", -2, 2)
    o.quality:Hide()
    o.count = o.border:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(o.count, 12, "OUTLINE")       -- a font before any SetText
    o.name = f:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(o.name, 12)
    f:SetScript("OnEnter", function(self) ShowTooltip(self, o.entry) end)
    f:SetScript("OnLeave", GameTooltip_Hide)
    f:SetScript("OnClick", function(_, button) HandleClick(o.entry, button, false) end)
    return o
end

local TEXT_POINTS = {
    BOTTOM = { "TOP", "BOTTOM" }, TOP = { "BOTTOM", "TOP" }, CENTER = { "CENTER", "CENTER" },
    LEFT = { "RIGHT", "LEFT" }, RIGHT = { "LEFT", "RIGHT" },
}

-- icon width / height for the current shape
local function IconSize(d)
    local s = math.max(8, math.floor((d.size or 40) + 0.5))
    if d.shape == "cropped" then return s, math.max(6, math.floor(s * (1 - (d.crop or 10) / 100) + 0.5)) end
    return s, s
end

-- style one icon from the display settings (once per settings change)
local function StyleIcon(o, d, w, h)
    local f = o.frame
    f:SetSize(w, h)
    local shape = d.shape or "square"
    local z = (shape == "none") and 0 or (d.zoom or 0.07)
    if shape == "cropped" then
        local cut = (1 - h / w) / 2 * (1 - 2 * z)
        o.tex:SetTexCoord(z, 1 - z, z + cut, 1 - z - cut)
    else
        o.tex:SetTexCoord(z, 1 - z, z, 1 - z)
    end
    local round = shape == "circle"
    if round and not o.masked then
        o.tex:AddMaskTexture(o.mask)
        o.masked = true
    elseif not round and o.masked then
        o.tex:RemoveMaskTexture(o.mask)
        o.masked = false
    end
    local b = d.border
    local size = (b.style == "none") and 0 or (b.size or 1)
    local c = b.color
    if round then
        GUI:SetBorderSize(o.border, 0)
        GUI:SetShadowShown(o.border, false)
        local px = GUI:Pixel(f) * size
        o.ring:ClearAllPoints()
        o.ring:SetPoint("TOPLEFT", -px, px)
        o.ring:SetPoint("BOTTOMRIGHT", px, -px)
        o.ring:SetVertexColor(c[1], c[2], c[3], c[4] or 1)
        o.ring:SetShown(size > 0)
    else
        o.ring:Hide()
        GUI:SetBorderSize(o.border, size)
        GUI:SetBorderColor(o.border, c[1], c[2], c[3], c[4] or 1)
        GUI:SetShadowShown(o.border, b.style == "shadow")
    end
    -- texts
    local n, cnt = d.name, d.count
    T:ApplyTextFont(o.name, n, n.size)
    local col = n.color or { 1, 1, 1, 1 }
    o.name:SetTextColor(col[1], col[2], col[3], col[4] or 1)
    o.name:ClearAllPoints()
    local tp = TEXT_POINTS[n.anchor] or TEXT_POINTS.BOTTOM
    o.name:SetPoint(tp[1], f, tp[2], n.x or 0, n.y or 0)
    o.name:SetShown(n.show and true or false)
    T:ApplyTextFont(o.count, cnt, cnt.size, "OUTLINE")
    o.count:ClearAllPoints()
    o.count:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", (cnt.x or 0) + 1, (cnt.y or 0) - 1)
end

-- fill one icon with an entry
local function FillIcon(o, e, glow)
    o.entry = e
    o.tex:SetTexture(e.icon or 134400)
    o.tex:SetDesaturated(e.desat and true or false)
    o.name:SetText(e.label or "")
    local d = Disp()
    local text, color
    if e.badge then
        text, color = e.badge, { 1, 1, 1 }
    elseif d.count.show and e.count then
        text, color = tostring(e.count), e.countColor or { 1, 1, 1 }
    end
    o.count:SetText(text or "")
    if color then o.count:SetTextColor(color[1], color[2], color[3], 1) end
    if e.quality and o.quality.SetAtlas then
        local ok = pcall(o.quality.SetAtlas, o.quality, ("Professions-Icon-Quality-Tier%d-Small"):format(e.quality))
        o.quality:SetShown(ok)
    else
        o.quality:Hide()
    end
    local style = (not e.eating) and glow or "none"
    if o.glowStyle ~= style then
        StopGlow(o.glow)
        o.glowStyle = style
        if style ~= "none" then StartGlow(o.glow, style, GlowColor(d.glow)) end
    end
    o.frame:Show()
end

local function Icon(i)
    local o = R.icons[i]
    if not o then
        o = NewIcon(R.bar)
        R.icons[i] = o
        o.styled = nil
    end
    return o
end

-------------------------------------------------------------------------------
-- Secure click buttons (out of combat only)
-------------------------------------------------------------------------------
local ATTRS = { "type1", "spell1", "item1", "macrotext1", "unit1" }

local function Click(i)
    local b = R.clicks[i]
    if b or InCombatLockdown() then return b end
    b = CreateFrame("Button", "GravityUI_BuffReminderClick" .. i, R.clickLayer, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("useOnKeyDown", false)
    local idx = i
    b:HookScript("OnClick", function(_, button)
        local o = R.icons[idx]
        HandleClick(o and o.entry, button, true)
    end)
    b:SetScript("OnEnter", function(self)
        local o = R.icons[idx]
        ShowTooltip(self, o and o.entry)
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    R.clicks[i] = b
    return b
end

local function SetAction(b, a)
    for _, k in ipairs(ATTRS) do b:SetAttribute(k, nil) end
    if not a then return end
    if a.type == "spell" then
        b:SetAttribute("type1", "spell")
        b:SetAttribute("spell1", a.spell)
        if a.unit then b:SetAttribute("unit1", a.unit) end
    elseif a.type == "item" then
        b:SetAttribute("type1", "item")
        b:SetAttribute("item1", "item:" .. a.item)
    elseif a.type == "macro" then
        b:SetAttribute("type1", "macro")
        b:SetAttribute("macrotext1", a.macro)
    end
end

-------------------------------------------------------------------------------
-- Cursor icons
-------------------------------------------------------------------------------
local function CursorIcon(i)
    local o = R.cursorIcons[i]
    if not o then
        o = NewIcon(R.cursor)
        o.frame:EnableMouse(false)
        R.cursorIcons[i] = o
    end
    return o
end

local function CursorWanted()
    local r = DB().reminders
    if not r.cursor or GUI:IsUnlocked() then return false end
    if r.cursorCombatOnly and not BR.inCombat then return false end
    return true
end

-------------------------------------------------------------------------------
-- Setup / style / render
-------------------------------------------------------------------------------
local function HolderSize()
    local d = Disp()
    local w, h = IconSize(d)
    local textH = 0
    if d.name.show and (d.name.anchor == "BOTTOM" or d.name.anchor == "TOP") then
        textH = (d.name.size or 12) + math.abs(d.name.y or 0)
    end
    return PREVIEW_COUNT * w + (PREVIEW_COUNT - 1) * (d.spacing or 0), h + textH, textH
end

function BR:SetupReminders()
    if R.bar then return end
    local w, h = HolderSize()
    local holder = GUI:CreateMover(MOVER, "Buff Reminders", w, h, { "CENTER", "CENTER", 0, 200 })
    R.holder = holder
    R.bar = CreateFrame("Frame", "GravityUI_BuffReminder", UIParent)
    R.bar:SetAllPoints(holder)
    R.clickLayer = CreateFrame("Frame", "GravityUI_BuffReminderClicks", UIParent)
    R.clickLayer:SetAllPoints(holder)
    R.cursor = CreateFrame("Frame", "GravityUI_BuffReminderCursor", UIParent)
    R.cursor:SetSize(1, 1)
    R.cursor:SetFrameStrata("TOOLTIP")
    R.cursor:SetFrameLevel(90)
    R.cursor:Hide()
    local lastX, lastY
    R.cursor:SetScript("OnUpdate", function(self)
        local x, y = GetCursorPosition()
        if x == lastX and y == lastY then return end   -- resting cursor: nothing to move
        lastX, lastY = x, y
        local s = UIParent:GetEffectiveScale()
        self:ClearAllPoints()
        self:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", x / s, y / s + 34)
    end)
    R.cursor:HookScript("OnShow", function() lastX, lastY = nil, nil end)
    if self.EditTabs then GUI:SetMoverSettings(MOVER, self:EditTabs("reminders")) end
end

function BR:StyleReminders()
    if not R.bar then return end
    local d = Disp()
    local w, h = HolderSize()
    GUI:SetMoverSize(MOVER, w, h)
    GUI:SetMoverEnabled(MOVER, self:IsEnabled())
    R.bar:SetFrameStrata(d.strata or "MEDIUM")
    R.bar:SetAlpha(d.alpha or 1)
    if not InCombatLockdown() then
        R.clickLayer:SetFrameStrata(d.strata or "MEDIUM")
        R.clickLayer:SetFrameLevel(R.bar:GetFrameLevel() + 20)
    end
    R.styleGen = (R.styleGen or 0) + 1
    for _, o in ipairs(R.icons) do StopGlow(o.glow); o.glowStyle = nil end
    for _, o in ipairs(R.cursorIcons) do StopGlow(o.glow); o.glowStyle = nil end
end

local function Offset(i, n, d, w, textH, holderW)
    local sp = d.spacing or 0
    local total = n * w + (n - 1) * sp
    local x0
    if d.grow == "RIGHT" then x0 = 0
    elseif d.grow == "LEFT" then x0 = holderW - total
    else x0 = (holderW - total) / 2 end
    local top = (d.name.show and d.name.anchor == "TOP") and textH or 0
    return x0 + (i - 1) * (w + sp), -top
end

local function Place(o, i, n, d, w, textH, holderW)
    o.frame:ClearAllPoints()
    o.frame:SetPoint("TOPLEFT", R.bar, "TOPLEFT", Offset(i, n, d, w, textH, holderW))
end

function BR:RenderReminders(list)
    if not R.bar then return end
    local d = Disp()
    local unlocked = GUI:IsUnlocked()
    if unlocked then
        list = self:PreviewList()
        for _, e in ipairs(list) do e.preview = true end
    end

    -- important reminders ride the cursor
    local barList, curList = list, {}
    if CursorWanted() then
        barList = {}
        for _, e in ipairs(list) do
            if e.important then curList[#curList + 1] = e else barList[#barList + 1] = e end
        end
    end

    local w, h = IconSize(d)
    local holderW, _, textH = HolderSize()
    local glow = d.glow.type or "none"
    for i, e in ipairs(barList) do
        local o = Icon(i)
        if o.styled ~= R.styleGen then StyleIcon(o, d, w, h); o.styled = R.styleGen end
        Place(o, i, #barList, d, w, textH, holderW)
        FillIcon(o, e, glow)
        o.frame:EnableMouse(not unlocked)
    end
    for i = #barList + 1, #R.icons do
        local o = R.icons[i]
        o.entry = nil
        o.frame:Hide()
        if o.glowStyle and o.glowStyle ~= "none" then StopGlow(o.glow); o.glowStyle = nil end
    end
    R.bar:SetShown(#barList > 0)

    -- cursor
    for i, e in ipairs(curList) do
        local o = CursorIcon(i)
        if o.styled ~= R.styleGen then StyleIcon(o, d, w, h); o.styled = R.styleGen end
        o.frame:ClearAllPoints()
        o.frame:SetPoint("BOTTOM", R.cursor, "BOTTOM", (i - (#curList + 1) / 2) * (w + 4), 0)
        FillIcon(o, e, glow)
    end
    for i = #curList + 1, #R.cursorIcons do
        R.cursorIcons[i].frame:Hide()
        R.cursorIcons[i].entry = nil
    end
    R.cursor:SetShown(#curList > 0)

    -- secure buttons (out of combat): anchored to the click layer, never to
    -- the icons (an anchor target of a secure frame cannot move in combat)
    if not InCombatLockdown() then
        local n = (not unlocked) and #barList or 0
        for i = 1, n do
            local b = Click(i)
            if b then
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", R.clickLayer, "TOPLEFT", Offset(i, n, d, w, textH, holderW))
                b:SetSize(w, h)
                SetAction(b, barList[i].action)
                b:Show()
            end
        end
        for i = n + 1, #R.clicks do
            SetAction(R.clicks[i], nil)
            R.clicks[i]:Hide()
        end
        R.clickLayer:SetShown(n > 0 and not BR.inCombat)
    end

    -- sounds for reminders that just appeared (never on the first pass)
    if not unlocked then
        local now, played = {}, {}
        for _, e in ipairs(list) do
            now[e.key] = true
            if not R.firstPass and not R.shownKeys[e.key] and not played[e.cat] then
                played[e.cat] = true
                BR:PlayCategorySound(e.cat)
            end
        end
        R.shownKeys = now
        R.firstPass = false
    end
end

function BR:EnterCombat()
    if R.clickLayer and not InCombatLockdown() then R.clickLayer:Hide() end
    if self.ReadyCheckEnterCombat then self:ReadyCheckEnterCombat() end
    if self.RaidStatusEnterCombat then self:RaidStatusEnterCombat() end
end

function BR:LeaveCombat()
    -- RenderReminders on the next refresh restores the click layer
    if self.ReadyCheckLeaveCombat then self:ReadyCheckLeaveCombat() end
end

function BR:HideReminders()
    if not R.bar then return end
    R.bar:Hide()
    R.cursor:Hide()
    for _, o in ipairs(R.icons) do StopGlow(o.glow); o.glowStyle = nil end
    GUI:SetMoverEnabled(MOVER, false)
    GUI:RunOOC(function()
        if R.clickLayer then R.clickLayer:Hide() end
    end, "br:clicks")
end
