-------------------------------------------------------------------------------
-- GravityUI - Chat: windows
--
--   * chat box: an own flat background frame behind every window (strata
--     BACKGROUND, child of the window so it shows / hides with it); Blizzard's
--     window art is hidden (its fade only animates textures that are shown)
--   * chat font face / outline / size (size through Blizzard's own C storage
--     SetChatWindowSize, so Blizzard's font size menu keeps working)
--   * Blizzard's side buttons, scroll bar and jump button: alpha 0 + no mouse
--     (never re-parented, never hidden from inside Blizzard code); the poll
--     loop re-asserts the alpha Blizzard's mouseover fade animates
--   * message fade, clamping
--   * own copy button, scroll-to-bottom button, jump-to-bottom timer and the
--     optional quick button bar
-------------------------------------------------------------------------------
local _, GUI = ...
local CH = GUI:GetModule("Chat")
if not CH then return end

local U = GUI.Utils
local T = GUI.Theme
local DB = CH.DB
local State = CH.State

local ART = {
    "Background", "TopLeftTexture", "BottomLeftTexture", "TopRightTexture", "BottomRightTexture",
    "LeftTexture", "RightTexture", "BottomTexture", "TopTexture",
    "ButtonFrameBackground", "ButtonFrameTopLeftTexture", "ButtonFrameBottomLeftTexture",
    "ButtonFrameTopRightTexture", "ButtonFrameBottomRightTexture", "ButtonFrameLeftTexture",
    "ButtonFrameRightTexture", "ButtonFrameBottomTexture", "ButtonFrameTopTexture",
}

-- global Blizzard chat buttons hidden with "Hide chat buttons"
local GLOBAL_BUTTONS = {
    "ChatFrameMenuButton", "ChatFrameChannelButton", "ChatFrameToggleVoiceDeafenButton",
    "ChatFrameToggleVoiceMuteButton", "TextToSpeechButtonFrame", "TextToSpeechButton", "QuickJoinToastButton",
}

-------------------------------------------------------------------------------
-- Hidden widgets (alpha 0 + no mouse); the original state is restored later
-------------------------------------------------------------------------------
local hidden = U.WeakTable()     -- widget -> { alpha, mouse }

local function Conceal(w, depth)
    if type(w) ~= "table" or not w.SetAlpha then return end
    if not hidden[w] then
        local mouse = w.IsMouseEnabled and w:IsMouseEnabled()
        hidden[w] = { mouse = (mouse == true) }
    end
    if w:GetAlpha() > 0 then w:SetAlpha(0) end
    if w.EnableMouse and w.IsMouseEnabled and w:IsMouseEnabled() then
        pcall(w.EnableMouse, w, false)
    end
    depth = depth or 0
    if depth < 2 and w.GetChildren then
        for _, child in ipairs({ w:GetChildren() }) do Conceal(child, depth + 1) end
    end
end

local function Reveal(w)
    local s = hidden[w]
    if not s then return end
    hidden[w] = nil
    w:SetAlpha(1)
    if s.mouse and w.EnableMouse then pcall(w.EnableMouse, w, true) end
end

local function RevealAll()
    for w in pairs(hidden) do Reveal(w) end
end

-- the poll keeps them invisible while Blizzard's fades animate their alpha
local function KeepConcealed()
    for w in pairs(hidden) do
        if w:GetAlpha() > 0 then w:SetAlpha(0) end
    end
end

-------------------------------------------------------------------------------
-- Blizzard window art
-------------------------------------------------------------------------------
local artHidden = U.WeakTable()  -- texture -> true (was shown)

local function HideArt(cf)
    local name = cf:GetName()
    if not name then return end
    for _, key in ipairs(ART) do
        local tex = _G[name .. key]
        if tex and tex.IsShown and tex:IsShown() then
            artHidden[tex] = true
            tex:Hide()
        end
    end
end

local function ShowArt()
    for tex in pairs(artHidden) do
        artHidden[tex] = nil
        tex:Show()
    end
end

-------------------------------------------------------------------------------
-- Background box
-------------------------------------------------------------------------------
local boxes = U.WeakTable()      -- chat frame -> own background frame

local function BorderColor(cfg)
    if cfg.borderMode == "accent" then
        local r, g, b = T:Accent()
        return r, g, b, 1
    elseif cfg.borderMode == "custom" then
        return CH.Color(cfg.borderColor, { 0, 0, 0, 1 })
    end
    return CH.Color(cfg.color, { 0, 0, 0, 0.25 })    -- "match": the background color
end
CH.BorderColor = BorderColor

-- top edge of the tab row: the dock spans the main window, a floating
-- window's tab starts at its left edge
local function TopAnchor(cf)
    if CH.IsDocked(cf) then
        local dock = CH.Dock()
        if dock then return dock end
    end
    return CH.TabOf(cf) or cf
end

-- the combat log's filter bar sits above the window (Blizzard parents it to
-- the combat log tab and moves the window down by its height)
local function QuickBar(cf)
    local q = cf.CombatLogQuickButtonFrame
    if type(q) == "table" and q.IsShown and q:IsShown() then return q end
    return nil
end
CH.QuickBar = QuickBar

local quickArt = U.WeakTable()       -- filter bar background texture -> true

local function StyleQuickBar(q)
    local tex = _G[(q:GetName() or "") .. "Texture"]
    if tex and tex.SetAlpha and tex:GetAlpha() > 0 then
        quickArt[tex] = true
        tex:SetAlpha(0)
    end
end

local function StyleBox(cf)
    local cfg = DB().background
    local box = boxes[cf]
    if not box then
        box = CreateFrame("Frame", nil, cf)
        box:SetFrameStrata("BACKGROUND")
        box:EnableMouse(false)
        GUI:CreateBackdrop(box)
        boxes[cf] = box
    end
    box:ClearAllPoints()
    local quick = QuickBar(cf)
    if quick then StyleQuickBar(quick) end
    if cfg.behindTabs then
        -- docked tabs sit 2 above the main window, 28 high (see Tabs.lua)
        if CH.IsDocked(cf) and CH.Main() then
            box:SetPoint("TOPLEFT", CH.Main(), "TOPLEFT", -8, 30)
        else
            box:SetPoint("TOPLEFT", TopAnchor(cf), "TOPLEFT", -8, -4)
        end
    elseif quick then
        box:SetPoint("TOPLEFT", quick, "TOPLEFT", -8, -1)
    else
        box:SetPoint("TOPLEFT", cf, "TOPLEFT", -8, 2)
    end
    box:SetPoint("BOTTOMRIGHT", cf, "BOTTOMRIGHT", 8, -8)
    GUI:SetBackdropColor(box, CH.Color(cfg.color, { 0, 0, 0, 0.25 }))
    GUI:SetBorderSize(box, math.max(0, math.min(4, cfg.border or 0)))
    GUI:SetBorderColor(box, BorderColor(cfg))
    box:SetShown(cfg.show ~= false)
end

function CH:Box(cf)
    return boxes[cf]
end

-------------------------------------------------------------------------------
-- Font
-------------------------------------------------------------------------------
function CH:ChatFontSize(cf)
    local size = DB().text.size or 0
    if size > 0 then return size end
    return self.WindowFontSize(cf)
end

local function StyleFont(cf)
    local cfg = DB().text
    local size = CH:ChatFontSize(cf)
    -- forced size: stored the way Blizzard's own font size menu stores it
    local id = CH.Num(cf:GetID())
    if (cfg.size or 0) > 0 and id and id >= 1 and id <= (NUM_CHAT_WINDOWS or 10) and SetChatWindowSize then
        if CH.WindowFontSize(cf) ~= size then pcall(SetChatWindowSize, id, size) end
    end
    local path, sz, flags = CH.Font(cfg, size)
    local s = State(cf)
    if s.font ~= path or s.size ~= sz or s.flags ~= flags then
        local ok = pcall(cf.SetFont, cf, path, sz, flags)
        if not ok then pcall(cf.SetFont, cf, STANDARD_TEXT_FONT, sz, flags) end
        s.font, s.size, s.flags = path, sz, flags
    end
    if cfg.shadow then
        cf:SetShadowColor(0, 0, 0, 0.85)
        cf:SetShadowOffset(1, -1)
    else
        cf:SetShadowOffset(0, 0)
    end
end

-- back to Blizzard's font object for the window size
local function RestoreFont(cf)
    local s = State(cf)
    if not s.font then return end
    s.font, s.size, s.flags = nil, nil, nil
    local fontObj = rawget(_G, "ChatFontNormal")
    local path, _, flags = fontObj and fontObj:GetFont()
    if path then pcall(cf.SetFont, cf, path, CH.WindowFontSize(cf), flags or "") end
    cf:SetShadowOffset(1, -1)
end

-------------------------------------------------------------------------------
-- Fade / clamp (original values kept for the restore)
-------------------------------------------------------------------------------
local function Call(obj, method, ...)
    local fn = obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, a = pcall(fn, obj, ...)
    if ok then return a end
    return nil
end

local function StyleFade(cf)
    local s = State(cf)
    if s.fadeOrig == nil then
        s.fadeOrig = { fading = Call(cf, "GetFading"), visible = CH.Num(Call(cf, "GetTimeVisible")),
                       duration = CH.Num(Call(cf, "GetFadeDuration")) }
    end
    local f = DB().fade
    if f.enabled then
        Call(cf, "SetFading", true)
        Call(cf, "SetTimeVisible", math.max(1, f.delay or 15))
        Call(cf, "SetFadeDuration", 3)
    else
        Call(cf, "SetFading", false)
    end
end

local function RestoreFade(cf)
    local s = State(cf)
    local o = s.fadeOrig
    if not o then return end
    s.fadeOrig = nil
    Call(cf, "SetFading", o.fading ~= false)
    if o.visible then Call(cf, "SetTimeVisible", o.visible) end
    if o.duration then Call(cf, "SetFadeDuration", o.duration) end
end

local function StyleClamp(cf)
    local s = State(cf)
    if s.clampOrig == nil then s.clampOrig = cf:IsClampedToScreen() and true or false end
    local want = not DB().unclamp
    if (cf:IsClampedToScreen() and true or false) ~= want then cf:SetClampedToScreen(want) end
end

local function RestoreClamp(cf)
    local s = State(cf)
    if s.clampOrig == nil then return end
    if (cf:IsClampedToScreen() and true or false) ~= s.clampOrig then cf:SetClampedToScreen(s.clampOrig) end
    s.clampOrig = nil
end

-------------------------------------------------------------------------------
-- Own buttons: copy (top right), scroll to bottom (bottom right)
-------------------------------------------------------------------------------
local copyButtons = U.WeakTable()
local scrollButtons = U.WeakTable()

local function FlatButton(parent, size, icon)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b:SetFrameLevel(parent:GetFrameLevel() + 6)
    GUI:CreateBackdrop(b)
    GUI:SetBackdropColor(b, 0.08, 0.08, 0.1, 0.85)
    GUI:SetBorderColor(b, 0, 0, 0, 1)
    local tex = b:CreateTexture(nil, "ARTWORK")
    tex:SetPoint("CENTER")
    tex:SetSize(size - 4, size - 4)
    tex:SetTexture(icon)
    b.icon = tex
    b:SetScript("OnEnter", function(self)
        GUI:SetBorderColor(self, T:Accent())
        if self.tip then
            if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.tip, 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        GUI:SetBorderColor(self, 0, 0, 0, 1)
        GameTooltip_Hide()
    end)
    return b
end
CH.FlatButton = FlatButton

local function CopyButton(cf)
    local b = copyButtons[cf]
    if not b then
        b = FlatButton(cf, 20, "Interface\\Buttons\\UI-GuildButton-PublicNote-Up")
        b:SetPoint("TOPRIGHT", cf, "TOPRIGHT", 4, -2)
        b.tip = "Copy chat"
        b:SetScript("OnClick", function() if CH.ShowCopyWindow then CH:ShowCopyWindow(cf) end end)
        copyButtons[cf] = b
    end
    return b
end

local function ScrollButton(cf)
    local b = scrollButtons[cf]
    if not b then
        b = FlatButton(cf, 22, "Interface\\ChatFrame\\UI-ChatIcon-ScrollEnd-Up")
        b:SetPoint("BOTTOMRIGHT", cf, "BOTTOMRIGHT", 4, -2)
        b.tip = "Scroll to the newest message"
        b:SetScript("OnClick", function()
            Call(cf, "ScrollToBottom")
            b:Hide()
        end)
        b:Hide()
        scrollButtons[cf] = b
    end
    return b
end

-- lines scrolled up (0 = at the newest message)
local function ScrollOffset(cf)
    return CH.Num(Call(cf, "GetScrollOffset")) or 0
end

-------------------------------------------------------------------------------
-- Skin pass
-------------------------------------------------------------------------------
local skinned = U.WeakTable()

-- scrolling with the wheel (cursor may rest): scroll button right away
-- (defined before SkinFrame, which hooks it)
local wheelHooked = U.WeakTable()
local function OnWheel() CH:Hot() end
local function HookWheel(cf)
    if wheelHooked[cf] then return end
    wheelHooked[cf] = true
    if cf.HasScript and cf:HasScript("OnMouseWheel") then pcall(cf.HookScript, cf, "OnMouseWheel", OnWheel) end
end

local function HideButtons(cf)
    for _, w in ipairs({ cf.buttonFrame, cf.ScrollBar, cf.ScrollToBottomButton }) do Conceal(w) end
end

local function SkinFrame(cf)
    skinned[cf] = true
    HookWheel(cf)
    HideArt(cf)
    StyleBox(cf)
    StyleFont(cf)
    StyleFade(cf)
    StyleClamp(cf)
    if DB().buttons.hide then HideButtons(cf) end
    local mode = DB().buttons.copy
    local copy = CopyButton(cf)
    copy:SetShown(mode ~= "disabled")
    copy:SetAlpha(mode == "always" and 0.35 or 0)
    if not DB().buttons.scroll then ScrollButton(cf):Hide() end
end

function CH:SkinFrames()
    local hide = DB().buttons.hide
    if not hide then RevealAll() end
    self.EachFrame(SkinFrame)
    if not hide then return end
    for _, name in ipairs(GLOBAL_BUTTONS) do
        local w = _G[name]
        if w then Conceal(w) end
    end
    local dock = self.Dock()
    if dock and dock.overflowButton then Conceal(dock.overflowButton) end
end

function CH:RestoreFrames()
    RevealAll()
    ShowArt()
    for tex in pairs(quickArt) do
        quickArt[tex] = nil
        tex:SetAlpha(1)
    end
    for cf in pairs(skinned) do
        RestoreFont(cf)
        RestoreFade(cf)
        RestoreClamp(cf)
        if boxes[cf] then boxes[cf]:Hide() end
        if copyButtons[cf] then copyButtons[cf]:Hide() end
        if scrollButtons[cf] then scrollButtons[cf]:Hide() end
    end
    wipe(skinned)
end

-------------------------------------------------------------------------------
-- Poll: buttons, jump to bottom; scan: windows opened since the last pass
-------------------------------------------------------------------------------
local scrolledSince = U.WeakTable()

-- EachFrame callback of the poll (upvalues instead of a closure per tick)
local pd, pOver, pNow
local function PollFrame(cf)
    local d, over, now = pd, pOver, pNow
    if not skinned[cf] or not cf:IsVisible() then return end
    -- copy button on hover
    local copy = copyButtons[cf]
    if copy and d.buttons.copy == "hover" then
        local a = (over or copy:IsMouseOver()) and 0.6 or 0
        if copy:IsMouseOver() then a = 1 end
        if math.abs(copy:GetAlpha() - a) > 0.01 then copy:SetAlpha(a) end
    end
    local offset = ScrollOffset(cf)
    -- scroll button
    if d.buttons.scroll then
        local b = ScrollButton(cf)
        local want = offset > 0
        if b:IsShown() ~= want then b:SetShown(want) end
    end
    -- jump to the newest message after a while
    if d.jump.enabled and offset > 0 then
        local since = scrolledSince[cf]
        if not since then
            scrolledSince[cf] = now
        elseif now - since >= (d.jump.delay or 10) and not cf:IsMouseOver() then
            Call(cf, "ScrollToBottom")
            scrolledSince[cf] = nil
        end
    else
        scrolledSince[cf] = nil
    end
end

CH:OnPoll("frames", function(self)
    if self:IsHot() then return end      -- the fast lane below runs it
    local d = DB()
    if d.buttons.hide then KeepConcealed() end
    pd = d
    pOver = (d.buttons.copy == "hover") and self:MouseOverChat()
    pNow = GetTime()
    self.EachFrame(PollFrame)
end)

-- fast lane only while "hot" (cursor moved, wheel, chat activity in the
-- last seconds): Blizzard's button fades and the copy button hover start
-- from those; a resting cursor leaves it to the 5 Hz pass above
CH:OnFast("frames", function(self)
    if not self:IsHot() then return end
    local d = DB()
    if d.buttons.hide then KeepConcealed() end
    pd = d
    pOver = (d.buttons.copy == "hover") and self:MouseOverChat()
    pNow = GetTime()
    self.EachFrame(PollFrame)
end)

local quickShown = U.WeakTable()
local scanFresh = false
local function ScanFrame(cf)
    if not skinned[cf] then scanFresh = true end
    -- Blizzard re-shows its art when a window is (un)docked or recolored
    local name = cf:GetName()
    local bg = name and _G[name .. "Background"]
    if bg and bg:IsShown() then scanFresh = true end
    -- the combat log filter bar was switched on / off
    local q = QuickBar(cf) and true or false
    if quickShown[cf] ~= nil and quickShown[cf] ~= q then scanFresh = true end
    quickShown[cf] = q
end

CH:OnScan("frames", function(self)
    scanFresh = false
    self.EachFrame(ScanFrame)
    if scanFresh then self:Queue() end
end)

-------------------------------------------------------------------------------
-- Quick button bar (main window): copy, friends, guild, channels, settings
-------------------------------------------------------------------------------
local bar
local BAR_BUTTONS = {
    { key = "copy", tip = "Copy chat", icon = "Interface\\Buttons\\UI-GuildButton-PublicNote-Up",
      click = function() local cf = SELECTED_CHAT_FRAME or CH.Main(); if CH.ShowCopyWindow and cf then CH:ShowCopyWindow(cf) end end },
    { key = "friends", tip = "Friends", icon = "Interface\\FriendsFrame\\UI-Toast-FriendOnlineIcon",
      click = function() if ToggleFriendsFrame then ToggleFriendsFrame(1) end end },
    { key = "guild", tip = "Guild & Communities", icon = "Interface\\GossipFrame\\TabardGossipIcon",
      click = function() if ToggleGuildFrame then ToggleGuildFrame() end end },
    { key = "channels", tip = "Chat channels", icon = "Interface\\ChatFrame\\UI-ChatIcon-Chat-Up",
      click = function() if ToggleChannelFrame then ToggleChannelFrame() end end },
    { key = "settings", tip = "GravityUI settings", icon = GUI.mediaPath .. "Logo\\icon",
      click = function() if GUI.Options and GUI.Options.Open then GUI.Options:Open("chat") end end },
}

local function OnlineCounts(key)
    if key == "friends" then
        local n = 0
        if C_FriendList and C_FriendList.GetNumOnlineFriends then n = CH.Num(C_FriendList.GetNumOnlineFriends()) or 0 end
        if BNGetNumFriends then
            local _, online = BNGetNumFriends()
            n = n + (CH.Num(online) or 0)
        end
        return n
    elseif key == "guild" then
        if IsInGuild and IsInGuild() and GetNumGuildMembers then
            local _, online = GetNumGuildMembers()
            return CH.Num(online) or 0
        end
    end
    return nil
end

local function BuildBar()
    bar = CreateFrame("Frame", "GravityUI_ChatBar", UIParent)
    bar:SetFrameStrata("LOW")
    bar:SetClampedToScreen(true)
    bar:SetSize(24, 24)
    bar.buttons = {}
    for _, def in ipairs(BAR_BUTTONS) do
        local b = FlatButton(bar, 22, def.icon)
        b.tip = def.tip
        b.key = def.key
        b:SetScript("OnClick", def.click)
        local count = b:CreateFontString(nil, "OVERLAY")
        T:ApplyFont(count, 9, "OUTLINE")
        count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 1, 0)
        b.count = count
        bar.buttons[#bar.buttons + 1] = b
    end
end

function CH:UpdateBar()
    local d = DB().bar
    local cf = self.Main()
    local on = self:IsEnabled() and d.enabled and cf ~= nil
    if not on then
        if bar then bar:Hide() end
        return
    end
    if not bar then BuildBar() end
    local anchor = boxes[cf] or cf
    bar:ClearAllPoints()
    local prev
    local shown = 0
    for _, b in ipairs(bar.buttons) do
        b:ClearAllPoints()
        if d[b.key] then
            shown = shown + 1
            if prev then
                b:SetPoint("TOP", prev, "BOTTOM", 0, -4)
            else
                b:SetPoint("TOP", bar, "TOP", 0, -1)
            end
            b:Show()
            prev = b
        else
            b:Hide()
        end
    end
    bar:SetHeight(math.max(24, shown * 26))
    if d.side == "left" then
        bar:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -3, 0)
    else
        bar:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 3, 0)
    end
    bar:SetShown(shown > 0)
    self:UpdateBarCounts()
end

function CH:UpdateBarCounts()
    if not bar then return end
    local show = DB().bar.counts
    for _, b in ipairs(bar.buttons) do
        local n = show and OnlineCounts(b.key)
        b.count:SetText((n and n > 0) and tostring(n) or "")
    end
end

function CH:BarMouseOver()
    return bar and bar:IsVisible() and bar:IsMouseOver() or false
end

local barAlpha = 1
local barCur             -- alpha this file set on the bar (no GetAlpha per tick)
function CH:SetBarAlpha(a)
    barAlpha = a
end

-- fast lane: the mouseover fade animates; idle when at its target
CH:OnFast("bar", function(self)
    if not bar or not bar:IsShown() then return end
    local a = barAlpha
    if DB().bar.mouseover and not self:MouseOverChat() then a = 0 end
    local cur = barCur or bar:GetAlpha()
    if math.abs(cur - a) > 0.01 then
        cur = cur + (a - cur) * 0.35
        if math.abs(cur - a) < 0.03 then cur = a end
        bar:SetAlpha(cur)
    end
    barCur = cur
end)

-- online counts follow the friend / guild events (coalesced), no polling
local countsQueued = false
local function FlushCounts()
    countsQueued = false
    if CH:IsEnabled() and bar and bar:IsShown() and DB().bar.counts then CH:UpdateBarCounts() end
end

local function OnSocialEvent()
    if countsQueued or not (bar and bar:IsShown() and DB().bar.counts) then return end
    countsQueued = true
    C_Timer.After(0.5, FlushCounts)
end

local SOCIAL_EVENTS = {
    "FRIENDLIST_UPDATE", "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_ACCOUNT_ONLINE", "BN_FRIEND_ACCOUNT_OFFLINE",
    "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE",
}

function CH:EnableBarCounts()
    for _, ev in ipairs(SOCIAL_EVENTS) do self:RegisterEvent(ev, OnSocialEvent) end
end
