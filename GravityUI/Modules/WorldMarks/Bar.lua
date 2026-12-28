-------------------------------------------------------------------------------
-- GravityUI - World Marks: marker bar
--
-- Buttons (keys):
--   m1..m8       secure: raid target icon on the target ("raidtarget") and
--                world marker ("worldmarker"); which click does what follows
--                bar.clickMode
--   clearTarget  secure: clear the target's icon / all raid icons
--   clearWorld   secure: clear all world markers (macro, localized "/cwm all")
--   readyCheck   ready check (right-click: role check)
--   pull         pull countdown: left = default, right = custom duration,
--                middle = cancel, left on a running countdown = cancel
--   roleCheck    role check
--   tools        tools panel
--
-- Combat model: the bar frame holds secure buttons, so its position, size,
-- visibility and every secure attribute change only out of combat (keyed
-- GUI:RunOOC). Alpha (mouseover fade) and colors change any time.
-- "Hide in combat" is a state driver, so it works in combat.
-------------------------------------------------------------------------------
local _, GUI = ...
local WM = GUI:GetModule("WorldMarks")
if not WM then return end

local U = GUI.Utils
local T = GUI.Theme
local issecretvalue = issecretvalue or function() return false end

local Bar = { buttons = {} }
WM.Bar = Bar

local MARKER_KEYS = { "m1", "m2", "m3", "m4", "m5", "m6", "m7", "m8" }
local UTIL_KEYS = { "readyCheck", "pull", "roleCheck", "tools" }

local ICONS = {
    clearTarget = "Interface\\Buttons\\UI-GroupLoot-Pass-Up",
    clearWorld  = "Interface\\Icons\\Spell_Fire_Flare",
    readyCheck  = "Interface\\RaidFrame\\ReadyCheck-Ready",
    pull        = "Interface\\Icons\\Ability_Warrior_Charge",
    roleCheck   = "Interface\\Icons\\Achievement_GuildPerk_EverybodysFriend",
    tools       = "Interface\\Icons\\INV_Misc_Gear_01",
}

local LABELS = { readyCheck = "Ready Check", pull = "Pull", roleCheck = "Role Check", tools = "Tools" }

local function DB() return WM:BarDB() end

-------------------------------------------------------------------------------
-- Tooltips
-------------------------------------------------------------------------------
local function KeyText(command)
    local k = GetBindingKey and GetBindingKey(command)
    if not k then return nil end
    return (GetBindingText and GetBindingText(k)) or k
end

local function Line(tt, left, right)
    tt:AddDoubleLine(left, right, 0.6, 0.62, 0.66, 1, 1, 1)
end

local function MarkerTooltip(self)
    if not DB().tooltips then return end
    local i = U.FrameData(self).marker
    local m = WM.MARKERS[i]
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(WM.MarkerIcon(i, 16) .. "  " .. m.name, m.color[1], m.color[2], m.color[3])
    local icon, world = "Raid icon on your target (toggle)", "Place world marker"
    if DB().clickMode == "WORLD" then
        Line(GameTooltip, "Left-click", world)
        Line(GameTooltip, "Right-click", "Remove this world marker")
        Line(GameTooltip, "Shift + left", icon)
        Line(GameTooltip, "Shift + right", "Remove your target's icon")
    else
        Line(GameTooltip, "Left-click", icon)
        Line(GameTooltip, "Right-click", "Remove your target's icon")
        Line(GameTooltip, "Shift + left", world)
        Line(GameTooltip, "Shift + right", "Remove this world marker")
    end
    local key = KeyText("CLICK GravityUI_WMKey" .. i .. ":LeftButton")
    if key then Line(GameTooltip, "Key (world marker at cursor)", key) end
    if not WM:CanMark() then GameTooltip:AddLine("Requires raid leader or assistant.", 1, 0.35, 0.35, true) end
    GameTooltip:Show()
end

local TIPS = {
    clearTarget = function()
        GameTooltip:AddLine("Clear raid icons", 1, 1, 1)
        Line(GameTooltip, "Left-click", "Remove your target's icon")
        Line(GameTooltip, "Right-click", "Remove all raid icons")
        local key = KeyText("CLICK GravityUI_WMKeyIcons:LeftButton")
        if key then Line(GameTooltip, "Key (all icons)", key) end
        if not WM:CanMark() then GameTooltip:AddLine("Requires raid leader or assistant.", 1, 0.35, 0.35, true) end
    end,
    clearWorld = function()
        GameTooltip:AddLine("Clear world markers", 1, 1, 1)
        Line(GameTooltip, "Click", "Remove all world markers")
        local key = KeyText("CLICK GravityUI_WMKeyClear:LeftButton")
        if key then Line(GameTooltip, "Key", key) end
        if not WM:CanMark() then GameTooltip:AddLine("Requires raid leader or assistant.", 1, 0.35, 0.35, true) end
    end,
    readyCheck = function()
        GameTooltip:AddLine("Ready Check", 1, 1, 1)
        Line(GameTooltip, "Left-click", "Start a ready check")
        Line(GameTooltip, "Right-click", "Start a role check")
        local key = KeyText("GRAVITYUI_WM_READYCHECK")
        if key then Line(GameTooltip, "Key", key) end
        local block = WM:LeadBlock(true)
        if block then GameTooltip:AddLine(block, 1, 0.35, 0.35, true) end
    end,
    pull = function()
        local p = WM:PullDB()
        GameTooltip:AddLine("Pull Timer", 1, 1, 1)
        if WM:PullRunning() then
            Line(GameTooltip, "Remaining", ("%d s"):format(math.ceil(WM:PullRemaining())))
            if p.clickCancels then Line(GameTooltip, "Left-click", "Cancel the countdown") end
        else
            Line(GameTooltip, "Left-click", ("Start %d s countdown"):format(WM:PullDefault()))
        end
        Line(GameTooltip, "Right-click", "Custom duration")
        Line(GameTooltip, "Middle-click", "Cancel the countdown")
        local key = KeyText("GRAVITYUI_WM_PULL")
        if key then Line(GameTooltip, "Key", key) end
        local block = WM:PullBlock()
        if block then GameTooltip:AddLine(block, 1, 0.35, 0.35, true) end
    end,
    roleCheck = function()
        GameTooltip:AddLine("Role Check", 1, 1, 1)
        Line(GameTooltip, "Click", "Ask everyone to confirm their role")
        local block = WM:LeadBlock(true)
        if block then GameTooltip:AddLine(block, 1, 0.35, 0.35, true) end
    end,
    tools = function()
        GameTooltip:AddLine("Raid Tools", 1, 1, 1)
        Line(GameTooltip, "Left-click", "Open the tools panel")
        Line(GameTooltip, "Right-click", "World Marks options")
        local key = KeyText("GRAVITYUI_WM_TOOLS")
        if key then Line(GameTooltip, "Key", key) end
    end,
}

local function UtilTooltip(self)
    if not DB().tooltips then return end
    local fn = TIPS[self.wmKey]
    if not fn then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    fn()
    GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- Mouseover fade (alpha only - allowed in combat)
-------------------------------------------------------------------------------
local fader = CreateFrame("Frame")
fader:Hide()
local fade = { from = 1, to = 1, t = 0, dur = 0.2, cur = 1 }

fader:SetScript("OnUpdate", function(self, elapsed)
    fade.t = fade.t + elapsed
    local p = fade.dur > 0 and math.min(1, fade.t / fade.dur) or 1
    fade.cur = fade.from + (fade.to - fade.from) * p
    if Bar.frame then Bar.frame:SetAlpha(fade.cur) end
    if p >= 1 then self:Hide() end
end)

local function FadeTo(to, dur)
    if math.abs(fade.cur - to) < 0.001 and not fader:IsShown() then
        if Bar.frame then Bar.frame:SetAlpha(to) end
        return
    end
    fade.from, fade.to, fade.t, fade.dur = fade.cur, to, 0, dur or 0.2
    fader:Show()
end

function Bar:TargetAlpha()
    local vis = WM:VisDB()
    local a = vis.alpha or 1
    if WM:Previewing("bar") then return 1 end
    if vis.mouseover and not self.hovered then return (vis.fadeAlpha or 0) * a end
    return a
end

function Bar:UpdateFade(instant)
    if not self.frame then return end
    local to = self:TargetAlpha()
    if instant then
        fader:Hide()
        fade.cur = to
        self.frame:SetAlpha(to)
    else
        FadeTo(to, self.hovered and 0.15 or 0.3)
    end
end

local function HoverEnter()
    if Bar.hovered then return end
    Bar.hovered = true
    Bar:UpdateFade()
end

local function HoverLeave()
    C_Timer.After(0.25, function()
        if not Bar.frame then return end
        if Bar.frame:IsMouseOver() then return end
        if WM.Tools and WM.Tools:IsOpen() then return end
        Bar.hovered = false
        Bar:UpdateFade()
    end)
end

local function HookHover(b)
    b:HookScript("OnEnter", HoverEnter)
    b:HookScript("OnLeave", function()
        GameTooltip:Hide()
        HoverLeave()
    end)
end

-------------------------------------------------------------------------------
-- Building (out of combat, once)
-------------------------------------------------------------------------------
local function Icon(b, tex, inset)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", inset or 3, -(inset or 3))
    icon:SetPoint("BOTTOMRIGHT", -(inset or 3), inset or 3)
    icon:SetTexture(tex)
    U.FrameData(b).icon = icon
    return icon
end

local function SpellIcon(b, tex)
    local icon = Icon(b, tex, 3)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    return icon
end

-- the "placed" indicator rides its own frame: a secret boolean can only be
-- turned into alpha (SetAlphaFromBoolean), never branched on
local function ActiveHost(b, color)
    local host = CreateFrame("Frame", nil, b)
    host:SetAllPoints(b)
    host:SetFrameLevel(b:GetFrameLevel() + 3)
    host:SetAlpha(0)
    host:EnableMouse(false)
    local line = host:CreateTexture(nil, "OVERLAY")
    line:SetTexture(GUI.Media.tex.white)
    line:SetPoint("BOTTOMLEFT", 1, 1)
    line:SetPoint("BOTTOMRIGHT", -1, 1)
    line:SetHeight(2)
    local glow = host:CreateTexture(nil, "OVERLAY", nil, -1)
    glow:SetTexture(GUI.Media.tex.fadeV)
    glow:SetPoint("BOTTOMLEFT", 1, 3)
    glow:SetPoint("BOTTOMRIGHT", -1, 3)
    glow:SetHeight(8)
    local d = U.FrameData(host)
    d.line, d.glow, d.color = line, glow, color
    return host
end

local function PaintHost(host, useColor)
    local d = U.FrameData(host)
    local r, g, b
    if useColor and d.color then r, g, b = d.color[1], d.color[2], d.color[3] else r, g, b = T:Accent() end
    d.line:SetVertexColor(r, g, b, 1)
    d.glow:SetVertexColor(r, g, b, 0.35)
end

function Bar:CreateMarker(i)
    local b = CreateFrame("Button", "GravityUI_WMMarker" .. i, self.frame, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyDown", "AnyUp")
    b.wmKey = "m" .. i
    WM:StyleButton(b)
    Icon(b, WM.MarkerTexture(i), 3)
    local d = U.FrameData(b)
    d.marker = i
    d.host = ActiveHost(b, WM.MARKERS[i].color)
    b:HookScript("OnEnter", MarkerTooltip)
    b:HookScript("PostClick", function() Bar:QueueActive() end)
    HookHover(b)
    self.buttons[b.wmKey] = b
end

function Bar:CreateClear(key)
    local b = CreateFrame("Button", "GravityUI_WM_" .. key, self.frame, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyDown", "AnyUp")
    b.wmKey = key
    WM:StyleButton(b)
    if key == "clearWorld" then
        SpellIcon(b, ICONS.clearWorld)
        -- small red cross over the flare: "remove"
        for k, rot in ipairs({ 45, -45 }) do
            local x = b:CreateTexture(nil, "OVERLAY")
            x:SetTexture(GUI.Media.tex.white)
            x:SetSize(14, 2)
            x:SetPoint("CENTER", 0, 0)
            x:SetRotation(math.rad(rot))
            x:SetVertexColor(1, 0.25, 0.25, 0.95)
            U.FrameData(b)["x" .. k] = x
        end
    else
        Icon(b, ICONS.clearTarget, 4)
    end
    b:HookScript("OnEnter", UtilTooltip)
    b:HookScript("PostClick", function() Bar:QueueActive() end)
    HookHover(b)
    self.buttons[key] = b
end

function Bar:CreateUtility(key)
    local b = CreateFrame("Button", "GravityUI_WM_" .. key, self.frame)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
    b.wmKey = key
    WM:StyleButton(b)
    local icon = SpellIcon(b, ICONS[key])
    if key == "readyCheck" or key == "tools" then icon:SetTexCoord(0, 1, 0, 1) end
    local d = U.FrameData(b)
    d.activeText = true
    local fs = WM:ButtonText(b, DB().text, nil, "CENTER")
    fs:SetPoint("LEFT", 3, 0)
    fs:SetPoint("RIGHT", -3, 0)
    fs:SetText(LABELS[key])
    -- countdown number on the compact pull icon
    if key == "pull" then
        local n = b:CreateFontString(nil, "OVERLAY")
        T:ApplyTextFont(n, DB().text, 13, "OUTLINE")
        n:SetPoint("CENTER", 0, 0)
        n:SetText("")
        d.count = n
    end
    b:SetScript("OnClick", function(self, button) Bar:UtilClick(self.wmKey, button, self) end)
    b:HookScript("OnEnter", UtilTooltip)
    HookHover(b)
    self.buttons[key] = b
end

function Bar:UtilClick(key, button, b)
    WM.PlayClick()
    if key == "readyCheck" then
        if button == "RightButton" then WM:RoleCheck() else WM:ReadyCheck() end
    elseif key == "roleCheck" then
        WM:RoleCheck()
    elseif key == "pull" then
        if button == "MiddleButton" then
            WM:CancelPull()
        elseif button == "RightButton" then
            WM:OpenPullInput(b)
        elseif WM:PullRunning() and WM:PullDB().clickCancels then
            WM:CancelPull()
        else
            WM:StartPull(WM:PullDefault())
        end
    elseif key == "tools" then
        if button == "RightButton" then
            if GUI.Options then GUI.Options:Open("worldmarks") end
        elseif WM.Tools then
            WM.Tools:Toggle(b)
        end
    end
    if GameTooltip:IsOwned(b) then UtilTooltip(b) end
end

function Bar:Create()
    if self.frame then return true end
    if InCombatLockdown() then
        GUI:RunOOC(function() if WM:IsEnabled() then Bar:Create(); Bar:Refresh() end end, "wm-bar-create")
        return false
    end
    local holder = GUI:CreateMover(WM.BAR_MOVER, "World Marks", 280, 56, { "RIGHT", "RIGHT", -240, 120 })
    if WM.BarEditTabs then GUI:SetMoverSettings(WM.BAR_MOVER, WM:BarEditTabs()) end
    self.holder = holder

    local f = CreateFrame("Frame", "GravityUI_WorldMarksBar", UIParent, "SecureHandlerStateTemplate")
    f:SetPoint("CENTER", holder, "CENTER", 0, 0)
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(10)
    f:EnableMouse(true)
    GUI:CreateBackdrop(f)
    f:HookScript("OnEnter", HoverEnter)
    f:HookScript("OnLeave", HoverLeave)
    -- the 1 Hz marker tick only runs while the bar is visible (the [combat]
    -- hide state driver hides it without ApplyVisibility)
    f:HookScript("OnShow", function() Bar:SyncActiveTick(true) end)
    f:HookScript("OnHide", function() Bar:SyncActiveTick() end)
    self.frame = f

    for i = 1, 8 do self:CreateMarker(i) end
    self:CreateClear("clearTarget")
    self:CreateClear("clearWorld")
    for _, k in ipairs(UTIL_KEYS) do self:CreateUtility(k) end
    f:Hide()
    return true
end

-------------------------------------------------------------------------------
-- Secure actions (out of combat)
-------------------------------------------------------------------------------
local function SetMarkerActions(b, i, mode)
    local world = WM.MARKERS[i].world
    local function Target(prefix, suffix, action)
        b:SetAttribute(prefix .. "type" .. suffix, "raidtarget")
        b:SetAttribute(prefix .. "marker" .. suffix, i)
        b:SetAttribute(prefix .. "action" .. suffix, action)
    end
    local function World(prefix, suffix, action)
        b:SetAttribute(prefix .. "type" .. suffix, "worldmarker")
        b:SetAttribute(prefix .. "marker" .. suffix, world)
        b:SetAttribute(prefix .. "action" .. suffix, action)
    end
    if mode == "WORLD" then
        World("", "1", "set");           World("", "2", "clear")
        Target("shift-", "1", "toggle"); Target("shift-", "2", "clear")
    else
        Target("", "1", "toggle");       Target("", "2", "clear")
        World("shift-", "1", "set");     World("shift-", "2", "clear")
    end
end

function Bar:ApplyActions()
    local mode = DB().clickMode
    for i = 1, 8 do SetMarkerActions(self.buttons["m" .. i], i, mode) end
    local ct = self.buttons.clearTarget
    ct:SetAttribute("type1", "raidtarget")
    ct:SetAttribute("action1", "clear")
    ct:SetAttribute("type2", "raidtarget")
    ct:SetAttribute("action2", "clear-all")
    local cw = self.buttons.clearWorld
    cw:SetAttribute("type", "macro")
    cw:SetAttribute("macrotext", WM.ClearAllWorldMacro())
end

-------------------------------------------------------------------------------
-- Layout
-------------------------------------------------------------------------------
function Bar:Shown(key)
    local s = DB().show
    if key:sub(1, 1) == "m" and #key == 2 then return s.markers end
    return s[key] and true or false
end

-- positions { key, x, y, w, h, square } and the content size
function Bar:ComputeLayout()
    local db = DB()
    local s, sp = db.size, db.spacing
    local vertical = db.orientation == "VERTICAL"
    local per = math.max(1, math.floor(db.perLine or 10))
    local out = {}

    local cells = {}
    local order = {}
    for i = 1, 8 do order[i] = db.reverse and MARKER_KEYS[9 - i] or MARKER_KEYS[i] end
    for _, k in ipairs(order) do if self:Shown(k) then cells[#cells + 1] = k end end
    if self:Shown("clearTarget") then cells[#cells + 1] = "clearTarget" end
    if self:Shown("clearWorld") then cells[#cells + 1] = "clearWorld" end

    local utils = {}
    for _, k in ipairs(UTIL_KEYS) do if self:Shown(k) then utils[#utils + 1] = k end end

    local oneRow = db.layout == "ONE_ROW"
    if db.compact and oneRow then
        for _, k in ipairs(utils) do cells[#cells + 1] = k end
        utils = {}
    end

    local function Place(list, startLine)
        local lines = 0
        for idx, k in ipairs(list) do
            local line = math.floor((idx - 1) / per) + startLine
            local col = (idx - 1) % per
            local x, y = col * (s + sp), line * (s + sp)
            if vertical then x, y = y, x end
            out[#out + 1] = { k, x, y, s, s, true }
            lines = math.max(lines, line - startLine + 1)
        end
        return lines
    end

    local gridLines = Place(cells, 0)
    local across = math.min(#cells, per)
    local gridLong = across > 0 and (across * (s + sp) - sp) or 0          -- along the line
    local gridShort = gridLines > 0 and (gridLines * (s + sp) - sp) or 0   -- across lines

    local w, h
    if vertical then w, h = gridShort, gridLong else w, h = gridLong, gridShort end

    if #utils > 0 then
        local th = (db.textHeight and db.textHeight > 0) and db.textHeight or s
        if db.compact then
            local lines = Place(utils, gridLines)
            local long = math.min(#utils, per) * (s + sp) - sp
            local short = (gridLines + lines) * (s + sp) - sp
            if vertical then w, h = short, math.max(h, long) else w, h = math.max(w, long), short end
        elseif not oneRow then
            -- one line of text buttons sharing the grid's length
            local n = #utils
            if vertical then
                local x0 = (w > 0) and (w + sp) or 0
                local total = math.max(h, n * (s + sp) - sp)
                local each = (total - (n - 1) * sp) / n
                for i, k in ipairs(utils) do
                    out[#out + 1] = { k, x0, (i - 1) * (each + sp), db.textWidth, each, false }
                end
                w, h = x0 + db.textWidth, total
            else
                local y0 = (h > 0) and (h + sp) or 0
                local total = math.max(w, n * (db.textWidth * 0.75 + sp) - sp)
                local each = (total - (n - 1) * sp) / n
                for i, k in ipairs(utils) do
                    out[#out + 1] = { k, (i - 1) * (each + sp), y0, each, th, false }
                end
                w, h = total, y0 + th
            end
        else
            -- same line, fixed width text buttons after the markers
            if vertical then
                local y0 = (h > 0) and (h + sp) or 0
                local bw = math.max(w, db.textWidth)
                for i, k in ipairs(utils) do
                    out[#out + 1] = { k, 0, y0 + (i - 1) * (th + sp), bw, th, false }
                end
                w, h = bw, y0 + #utils * (th + sp) - sp
            else
                local x0 = (w > 0) and (w + sp) or 0
                for i, k in ipairs(utils) do
                    out[#out + 1] = { k, x0 + (i - 1) * (db.textWidth + sp), 0, db.textWidth, s, false }
                end
                w, h = x0 + #utils * (db.textWidth + sp) - sp, math.max(h, s)
            end
        end
    end
    return out, math.max(w, 1), math.max(h, 1)
end

function Bar:ApplyLayout()
    local db = DB()
    local f = self.frame
    local pad = db.padding or 0
    local list, w, h = self:ComputeLayout()
    local used = {}
    for _, e in ipairs(list) do
        local k, x, y, bw, bh, square = e[1], e[2], e[3], e[4], e[5], e[6]
        local b = self.buttons[k]
        used[k] = true
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f, "TOPLEFT", pad + x, -(pad + y))
        b:SetSize(bw, bh)
        local d = U.FrameData(b)
        if d.label then
            -- utility buttons: icon when square, text otherwise
            d.label:SetShown(not square)
            if d.icon then d.icon:SetShown(square) end
        end
        b:Show()
    end
    for k, b in pairs(self.buttons) do
        if not used[k] then b:Hide() end
    end
    local scale = db.scale or 1
    f:SetScale(scale)
    f:SetSize(w + pad * 2, h + pad * 2)
    GUI:SetMoverSize(WM.BAR_MOVER, (w + pad * 2) * scale, (h + pad * 2) * scale)
end

-------------------------------------------------------------------------------
-- Looks (any time)
-------------------------------------------------------------------------------
function Bar:ApplyStyle()
    local db = DB()
    local f = self.frame
    if db.background then
        local c = db.bgColor or { 0, 0, 0, 0.6 }
        GUI:SetBackdropColor(f, c[1], c[2], c[3], c[4] or 0.6)
    else
        GUI:SetBackdropColor(f, 0, 0, 0, 0)
    end
    GUI:SetBorderSize(f, db.border and 1 or 0)
    if db.borderAccent then
        GUI:SetBorderColor(f, T:Accent())
    else
        local c = db.borderColor or { 0, 0, 0, 1 }
        GUI:SetBorderColor(f, c[1], c[2], c[3], c[4] or 1)
    end
    for k, b in pairs(self.buttons) do
        local d = U.FrameData(b)
        d.plain = not db.buttonStyle
        if d.marker then
            d.color = db.markerColors and WM.MARKERS[d.marker].color or nil
            PaintHost(d.host, db.markerColors)
        end
        if d.label then T:ApplyTextFont(d.label, db.text, db.text.size, nil, "text") end
        if d.count then T:ApplyTextFont(d.count, db.text, math.max(10, (db.size or 26) * 0.5), "OUTLINE") end
        WM:PaintButton(b)
        if k == "pull" then self:UpdatePull() end
    end
    self:UpdatePermissions()
end

-- dim buttons that can't do anything right now (cosmetic only: secure
-- buttons are never disabled, so a promotion mid-combat works at once)
function Bar:UpdatePermissions()
    if not self.frame then return end
    local dim = DB().dimNoPermission
    local canMark, canLead = WM:CanMark(), WM:CanLead()
    for k, b in pairs(self.buttons) do
        local d = U.FrameData(b)
        local allowed = true
        if dim then
            if d.marker or k == "clearTarget" or k == "clearWorld" then allowed = canMark
            elseif k == "readyCheck" or k == "roleCheck" then allowed = canLead and WM:InGroup()
            elseif k == "pull" then allowed = canLead end
        end
        if d.icon then d.icon:SetAlpha(allowed and 1 or 0.35) end
        if d.label then d.label:SetAlpha(allowed and 1 or 0.45) end
    end
end

-------------------------------------------------------------------------------
-- Placed world markers
-------------------------------------------------------------------------------
function Bar:UpdateActive()
    if not (self.frame and self.frame:IsShown()) then return end
    local on = DB().activeHighlight and IsRaidMarkerActive
    for i = 1, 8 do
        local host = U.FrameData(self.buttons["m" .. i]).host
        if not on then
            host:SetAlpha(0)
        else
            local active = IsRaidMarkerActive(WM.MARKERS[i].world)
            if active == nil then
                host:SetAlpha(0)
            elseif issecretvalue(active) then
                if GUI.is122 then
                    -- 12.2: IsRaidMarkerActive carries no Toggle capability
                    -- (71601), SetAlphaFromBoolean refuses it: no highlight
                    -- while the answer is such a secret. Checked once per
                    -- source, pcall'd - never an error from this ticker.
                    local C = GUI.Compat
                    if not (C.Takes("IsRaidMarkerActive", "Toggle", active)
                        and C.SafeSet(host, "SetAlphaFromBoolean", active, 1, 0)) then
                        host:SetAlpha(0)
                    end
                elseif host.SetAlphaFromBoolean then host:SetAlphaFromBoolean(active, 1, 0) else host:SetAlpha(0) end
            else
                host:SetAlpha(active and 1 or 0)
            end
        end
    end
end

local activeQueued = false
function Bar:QueueActive()
    if activeQueued then return end
    activeQueued = true
    C_Timer.After(0.3, function()
        activeQueued = false
        Bar:UpdateActive()
    end)
end

-------------------------------------------------------------------------------
-- Pull button display
-------------------------------------------------------------------------------
function Bar:UpdatePull()
    local b = self.buttons.pull
    if not b then return end
    local d = U.FrameData(b)
    local running = WM:PullRunning()
    local remain = running and math.ceil(WM:PullRemaining()) or 0
    if running then
        d.label:SetText(("Pull %d"):format(remain))
        d.count:SetText(tostring(remain))
    else
        d.label:SetText(("Pull %d"):format(WM:PullDefault()))
        d.count:SetText("")
    end
    d.count:SetShown(running and d.icon and d.icon:IsShown() or false)
    WM:SetButtonState(b, "active", running)
end

-------------------------------------------------------------------------------
-- Visibility
-------------------------------------------------------------------------------
function Bar:WantShown()
    local db = DB()
    if not (WM:IsEnabled() and db.enabled) then return false end
    if WM:Previewing("bar") then return true end
    local mode = WM:VisDB().mode
    if mode == "GROUP" then return WM:InGroup()
    elseif mode == "RAID" then return WM:InRaid()
    elseif mode == "CANMARK" then return WM:InGroup() and WM:CanMark()
    elseif mode == "INSTANCE" then return WM:InInstance()
    end
    return true
end

function Bar:ApplyVisibility()
    local f = self.frame
    local want = self:WantShown()
    local combatHide = want and WM:VisDB().hideInCombat and not WM:Previewing("bar")
    if combatHide then
        if not self.driver then
            RegisterStateDriver(f, "visibility", "[combat] hide; show")
            self.driver = true
        end
    else
        if self.driver then
            UnregisterStateDriver(f, "visibility")
            self.driver = false
        end
        f:SetShown(want)
    end
    GUI:SetMoverEnabled(WM.BAR_MOVER, DB().enabled and WM:IsEnabled())
    self.activeWanted = (want and DB().activeHighlight) and true or false
    self:SyncActiveTick()
end

-- tick on while wanted and the bar is visible; on show one update right away
local function ActiveTick() Bar:UpdateActive() end
function Bar:SyncActiveTick(shown)
    local f = self.frame
    if self.activeWanted and f and f:IsVisible() then
        GUI.Tick:Add("worldmarks:active", ActiveTick, 1)
        if shown then self:UpdateActive() end
    else
        GUI.Tick:Remove("worldmarks:active")
    end
end

-------------------------------------------------------------------------------
-- Part lifecycle (called by WorldMarks.lua)
-------------------------------------------------------------------------------
function Bar:Refresh()
    if not self:Create() then return end
    self:ApplyStyle()
    self:UpdateFade(true)
    GUI:RunOOC(function()
        if not Bar.frame then return end
        Bar:ApplyActions()
        Bar:ApplyLayout()
        Bar:ApplyVisibility()
        Bar:UpdateActive()
        Bar:UpdatePull()
    end, "wm-bar-refresh")
end

function Bar:Enable()
    GUI:RegisterEvent("RAID_TARGET_UPDATE", Bar, function() Bar:QueueActive() end)
end

function Bar:GroupChanged()
    self:UpdatePermissions()
    if not self.frame then return end
    GUI:RunOOC(function() if Bar.frame then Bar:ApplyVisibility(); Bar:UpdateActive() end end, "wm-bar-vis")
end

function Bar:CombatEnd()
    self:UpdatePermissions()
end

function Bar:Disable()
    GUI:UnregisterAllEvents(Bar)
    self.activeWanted = false
    GUI.Tick:Remove("worldmarks:active")
    if not self.frame then return end
    GUI:SetMoverEnabled(WM.BAR_MOVER, false)
    GUI:RunOOC(function()
        if Bar.driver then
            UnregisterStateDriver(Bar.frame, "visibility")
            Bar.driver = false
        end
        Bar.frame:Hide()
    end, "wm-bar-refresh")
end
