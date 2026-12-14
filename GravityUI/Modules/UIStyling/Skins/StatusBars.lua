-------------------------------------------------------------------------------
-- GravityUI - UI Styling: XP / reputation / honor bar (v1 "XP/Rep")
--
--   * own bar (experience below max level + watched reputation: plain,
--     friendship, renown, paragon; classic GetWatchedFactionInfo fallback
--     for WoW Forever + honor level: always / in PvP only / off) with the
--     window look of UI Styling (background / border, overrides), texture,
--     colors, text, tooltip; visible bars are stacked in a chosen order
--   * Edit Mode element "XP / Reputation Bar" (mover key "XPRep") with a
--     "Bar" settings tab (same builder as the options window)
--   * visibility: always / on mouse over / hidden; text always / on mouse
--     over / never; frame strata
--   * optional: Blizzard's status tracking bars made invisible (alpha only,
--     kept at 0 while the option is on; never hidden or re-anchored - they
--     are Blizzard Edit Mode systems). They still react to the mouse.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
local W = GUI.Widgets
if not US then return end

local T = GUI.Theme

local type, ipairs, pcall, floor, max, min, format = type, ipairs, pcall, math.floor, math.max, math.min, string.format
local issecretvalue = issecretvalue or function() return false end

local MOVER = "XPRep"
local BLIZZARD_BARS = { "StatusTrackingBarManager", "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer" }

local function Plain(v)
    return not issecretvalue(v) and v ~= nil
end

local function Num(v, fallback)
    if type(v) ~= "number" or issecretvalue(v) then return fallback end
    return v
end

local function Str(v)
    if type(v) ~= "string" or issecretvalue(v) or v == "" then return nil end
    return v
end

local function Try(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e = pcall(fn, ...)
    if not ok then return nil end
    return a, b, c, d, e
end

local function Short(v)
    if AbbreviateLargeNumbers then
        local ok, s = pcall(AbbreviateLargeNumbers, v)
        if ok and Str(s) then return s end
    end
    return tostring(floor(v + 0.5))
end

-------------------------------------------------------------------------------
-- Data (plain numbers only; anything secret / missing counts as "no data")
-------------------------------------------------------------------------------
local function AtMaxLevel()
    if IsPlayerAtEffectiveMaxLevel then
        local v = Try(IsPlayerAtEffectiveMaxLevel)
        if Plain(v) then return v and true or false end
    end
    local lvl = Num(UnitLevel("player"), 1)
    local cap = Num(Try(GetMaxLevelForPlayerExpansion), 80)
    return lvl >= cap
end

local function XPData()
    if AtMaxLevel() then return nil end
    if IsXPUserDisabled then
        local off = Try(IsXPUserDisabled)
        if Plain(off) and off then return nil end
    end
    local cur, mx = Num(UnitXP("player")), Num(UnitXPMax("player"))
    if not (cur and mx and mx > 0) then return nil end
    return { cur = cur, max = mx, rested = Num(Try(GetXPExhaustion), 0) or 0, level = Num(UnitLevel("player"), 0) }
end

local function RepData()
    if not (C_Reputation and C_Reputation.GetWatchedFactionData) then
        -- WoW Forever / older clients: the classic API
        local get = rawget(_G, "GetWatchedFactionInfo")
        if type(get) ~= "function" then return nil end
        local ok, name, reaction, lo, hi, cur = pcall(get)
        if not ok or not Str(name) then return nil end
        reaction = Num(reaction, 4)
        lo, hi, cur = Num(lo, 0), Num(hi, 1), Num(cur, 0)
        local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[reaction]
        local out = { name = name, standing = Str(_G["FACTION_STANDING_LABEL" .. reaction]) or "",
                      cur = cur - lo, max = max(1, hi - lo),
                      r = c and c.r or 0.3, g = c and c.g or 0.7, b = c and c.b or 1 }
        out.cur = max(0, min(out.cur, out.max))
        return out
    end
    local d = Try(C_Reputation.GetWatchedFactionData)
    if type(d) ~= "table" or not Str(d.name) or not Num(d.factionID) or d.factionID == 0 then return nil end
    local out = { name = d.name, id = d.factionID }
    local reaction = Num(d.reaction, 4)
    local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[reaction]
    out.r, out.g, out.b = c and c.r or 0.3, c and c.g or 0.7, c and c.b or 1
    out.standing = Str(_G["FACTION_STANDING_LABEL" .. reaction]) or ""
    local lo, hi, cur = Num(d.currentReactionThreshold, 0), Num(d.nextReactionThreshold, 1), Num(d.currentStanding, 0)
    out.cur, out.max = cur - lo, max(1, hi - lo)
    local isMajor = C_Reputation.IsMajorFaction and Try(C_Reputation.IsMajorFaction, d.factionID)
    if Plain(isMajor) and isMajor and C_MajorFactions then
        local m = Try(C_MajorFactions.GetMajorFactionData, d.factionID)
        if type(m) == "table" then
            out.standing = format("Renown %d", Num(m.renownLevel, 0))
            out.cur, out.max = Num(m.renownReputationEarned, 0), max(1, Num(m.renownLevelThreshold, 1))
            out.r, out.g, out.b = 0, 0.75, 0.95
        end
    elseif C_GossipInfo and C_GossipInfo.GetFriendshipReputation then
        local f = Try(C_GossipInfo.GetFriendshipReputation, d.factionID)
        if type(f) == "table" and Num(f.friendshipFactionID, 0) > 0 then
            out.standing = Str(f.reaction) or out.standing
            local flo, fhi, fcur = Num(f.reactionThreshold, 0), Num(f.nextThreshold), Num(f.standing, 0)
            if fhi and fhi > flo then out.cur, out.max = fcur - flo, fhi - flo else out.cur, out.max = 1, 1 end
        end
    end
    local isParagon = C_Reputation.IsFactionParagon and Try(C_Reputation.IsFactionParagon, d.factionID)
    local major = Plain(isMajor) and isMajor
    if Plain(isParagon) and isParagon and (reaction >= 8 or major) then
        local value, threshold, _, rewardPending, tooLow = Try(C_Reputation.GetFactionParagonInfo, d.factionID)
        value, threshold = Num(value), Num(threshold)
        if value and threshold and threshold > 0 and not (Plain(tooLow) and tooLow) then
            out.standing = (Plain(rewardPending) and rewardPending) and "Paragon (reward ready)" or "Paragon"
            out.cur, out.max = value % threshold, threshold
        end
    end
    out.cur = max(0, min(out.cur, out.max))
    return out
end

-- honor (retail PvP honor levels; existence-checked for other clients)
local function HonorAPI()
    return type(rawget(_G, "UnitHonor")) == "function" and type(rawget(_G, "UnitHonorMax")) == "function"
end

-- battleground / arena or War Mode on
local function InPvP()
    local _, kind = Try(IsInInstance)
    if Plain(kind) and (kind == "pvp" or kind == "arena") then return true end
    if C_PvP and C_PvP.IsWarModeActive then
        local on = Try(C_PvP.IsWarModeActive)
        if Plain(on) and on then return true end
    end
    return false
end

local function HonorData(db)
    if not HonorAPI() then return nil end
    local mode = db.honorMode or "pvp"
    if mode == "off" or (mode == "pvp" and not InPvP()) then return nil end
    local cur, mx = Num(Try(rawget(_G, "UnitHonor"), "player")), Num(Try(rawget(_G, "UnitHonorMax"), "player"))
    if not (cur and mx and mx > 0) then return nil end
    return { cur = max(0, min(cur, mx)), max = mx, level = Num(Try(rawget(_G, "UnitHonorLevel"), "player"), 0) }
end

-------------------------------------------------------------------------------
-- Bar
-------------------------------------------------------------------------------
local frame, xpBar, repBar, honorBar, xpText, repText, honorText, events
local owner = {}                -- GUI:On owner
local preview = false
local hovered = false
local pending = false
local blizzFaded = false
local alphaGuard = false
local settingsSet = false       -- Edit Mode tab registered

-- stacking order (top -> bottom)
local ORDERS = {
    xrh = { "xp", "rep", "honor" }, xhr = { "xp", "honor", "rep" }, rxh = { "rep", "xp", "honor" },
    rhx = { "rep", "honor", "xp" }, hxr = { "honor", "xp", "rep" }, hrx = { "honor", "rep", "xp" },
}
local ORDER_ITEMS = { { "xrh", "XP, Reputation, Honor" }, { "xhr", "XP, Honor, Reputation" },
                      { "rxh", "Reputation, XP, Honor" }, { "rhx", "Reputation, Honor, XP" },
                      { "hxr", "Honor, XP, Reputation" }, { "hrx", "Honor, Reputation, XP" } }

local function BarTexture(db)
    if type(db.texture) == "string" and db.texture ~= "" then return GUI.Media:Statusbar(db.texture) end
    return US:Bar() or T:Statusbar()
end

local function Color(c, fr, fg, fb)
    if type(c) ~= "table" then return fr, fg, fb, 1 end
    return c[1] or fr, c[2] or fg, c[3] or fb, c[4] or 1
end

local function ShowTooltip(skin)
    if skin:DB().tooltip == false then return end
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, frame) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(frame, "ANCHOR_TOP")
    local x, r = XPData(), RepData()
    local hn = HonorData(skin:DB())
    if not x and not r and not hn then
        GameTooltip:SetText("No experience / reputation / honor to show", 1, 1, 1)
    end
    if x then
        GameTooltip:AddLine(format("Level %d", x.level), 1, 1, 1)
        GameTooltip:AddDoubleLine("Experience", format("%s / %s (%.1f%%)", Short(x.cur), Short(x.max), x.cur / x.max * 100),
            0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("To next level", Short(x.max - x.cur), 0.8, 0.8, 0.8, 1, 1, 1)
        if x.rested > 0 then GameTooltip:AddDoubleLine("Rested", Short(x.rested), 0.8, 0.8, 0.8, 0.3, 0.62, 1) end
    end
    if r then
        if x then GameTooltip:AddLine(" ") end
        GameTooltip:AddLine(r.name, 1, 1, 1)
        GameTooltip:AddDoubleLine(r.standing, format("%s / %s", Short(r.cur), Short(r.max)), r.r, r.g, r.b, 1, 1, 1)
    end
    if hn then
        if x or r then GameTooltip:AddLine(" ") end
        GameTooltip:AddLine(format("Honor Level %d", hn.level), 1, 1, 1)
        GameTooltip:AddDoubleLine("Honor", format("%s / %s (%.1f%%)", Short(hn.cur), Short(hn.max), hn.cur / hn.max * 100),
            0.8, 0.8, 0.8, 1, 1, 1)
    end
    GameTooltip:Show()
end

local Update   -- forward

local function Build(skin)
    if frame then return end
    frame = CreateFrame("Frame", "GravityUI_XPRepBar", UIParent)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:Hide()
    US.own[frame] = true
    xpBar = CreateFrame("StatusBar", nil, frame)
    repBar = CreateFrame("StatusBar", nil, frame)
    honorBar = CreateFrame("StatusBar", nil, frame)
    xpText = xpBar:CreateFontString(nil, "OVERLAY")
    xpText:SetPoint("CENTER")
    repText = repBar:CreateFontString(nil, "OVERLAY")
    repText:SetPoint("CENTER")
    honorText = honorBar:CreateFontString(nil, "OVERLAY")
    honorText:SetPoint("CENTER")
    frame:SetScript("OnEnter", function()
        hovered = true
        Update(skin)
        ShowTooltip(skin)
    end)
    frame:SetScript("OnLeave", function()
        hovered = false
        GameTooltip_Hide()
        Update(skin)
    end)
    events = CreateFrame("Frame")
end

local function FadeBlizzard(skin, on)
    alphaGuard = true
    for _, name in ipairs(BLIZZARD_BARS) do
        local f = _G[name]
        if US.Usable(f) then
            if on then
                skin:Fade(f)
            elseif blizzFaded then
                skin:Unfade(f)          -- Blizzard's original alpha (not a hard 1)
            end
        end
    end
    blizzFaded = on and true or false
    alphaGuard = false
end

local function SetFonts(db)
    local p, s, f = US:FontPath(Num(db.fontSize, 10), db.fontOutline or "OUTLINE")
    for _, fs in ipairs({ xpText, repText, honorText }) do
        pcall(fs.SetFont, fs, p, s, f)
        if not fs:GetFont() then pcall(fs.SetFont, fs, STANDARD_TEXT_FONT, s, f) end
    end
end

local function Layout(skin)
    local db = skin:DB()
    local holder = GUI:GetMover(MOVER) or GUI:CreateMover(MOVER, "XP / Reputation Bar", Num(db.width, 500),
        Num(db.height, 14), { "BOTTOM", "BOTTOM", 0, 2 })
    GUI:SetMoverEnabled(MOVER, skin:IsActive())
    frame:ClearAllPoints()
    frame:SetAllPoints(holder)
    frame:SetFrameStrata(db.strata or "MEDIUM")
    local tex = BarTexture(db)
    for _, b in ipairs({ xpBar, repBar, honorBar }) do
        b:SetStatusBarTexture(tex)
        skin:Box(b, { kind = "window", inset = { -1, -1, -1, -1 }, accent = false, title = false, shadow = false,
                      square = true })
    end
    SetFonts(db)
    if not settingsSet and GUI.SetMoverSettings and skin.editTabs then
        settingsSet = true
        GUI:SetMoverSettings(MOVER, skin.editTabs)
    end
end

Update = function(skin)
    if not frame then return end
    local db = skin:DB()
    if not skin:IsActive() then frame:Hide() return end
    preview = GUI:IsUnlocked()
    if db.visibility == "hidden" and not preview then frame:Hide() return end

    local x = (db.showXP ~= false) and XPData() or nil
    local r = (db.showRep ~= false) and RepData() or nil
    local hn = HonorData(db)
    if preview then
        x = x or { cur = 4500, max = 10000, rested = 2500, level = 10 }
        r = r or { name = "Preview Faction", standing = "Friendly", cur = 10500, max = 21000, r = 0, g = 0.6, b = 0.1 }
        if not hn and HonorAPI() and db.honorMode ~= "off" then hn = { cur = 1234, max = 5000, level = 12 } end
    end

    if x then
        xpBar:SetMinMaxValues(0, x.max)
        xpBar:SetValue(x.cur)
        local cr, cg, cb, ca
        if x.rested > 0 then cr, cg, cb, ca = Color(db.restedColor, 0, 0.4, 0.9)
        else cr, cg, cb, ca = Color(db.xpColor, 0.6, 0, 0.6) end
        xpBar:SetStatusBarColor(cr, cg, cb, ca)
        local text = format("XP: %s / %s (%d%%)", Short(x.cur), Short(x.max), floor(x.cur / x.max * 100))
        if x.rested > 0 then text = text .. format("  R: %d%%", floor(min(150, x.rested / x.max * 100))) end
        xpText:SetText(text)
    end
    if r then
        repBar:SetMinMaxValues(0, r.max)
        repBar:SetValue(r.cur)
        if db.repByStanding then
            repBar:SetStatusBarColor(r.r, r.g, r.b, 1)
        else
            repBar:SetStatusBarColor(Color(db.repColor, 0, 0.6, 0.1))
        end
        local label = (r.standing ~= "") and format("%s (%s)", r.name, r.standing) or r.name
        repText:SetText(format("%s: %s / %s (%d%%)", label, Short(r.cur), Short(r.max), floor(r.cur / r.max * 100)))
    end
    if hn then
        honorBar:SetMinMaxValues(0, hn.max)
        honorBar:SetValue(hn.cur)
        honorBar:SetStatusBarColor(Color(db.honorColor, 0.9, 0.3, 0.1))
        honorText:SetText(format("Honor Level %d - %s / %s (%d%%)", hn.level, Short(hn.cur), Short(hn.max),
            floor(hn.cur / hn.max * 100)))
    end

    -- layout: visible bars stacked in the chosen order
    local w, h = Num(db.width, 500), Num(db.height, 14)
    local gap = 2
    local data = { xp = x, rep = r, honor = hn }
    local bars = { xp = xpBar, rep = repBar, honor = honorBar }
    local shown = {}
    for _, k in ipairs(ORDERS[db.barOrder or "xrh"] or ORDERS.xrh) do
        local b = bars[k]
        b:ClearAllPoints()
        b:SetShown(data[k] ~= nil)
        if data[k] then shown[#shown + 1] = b end
    end
    if #shown == 0 then
        frame:Hide()
        return
    end
    for i, b in ipairs(shown) do
        local y = -(i - 1) * (h + gap)
        b:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
        b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, y)
        b:SetHeight(h)
    end
    local total = #shown * h + (#shown - 1) * gap
    GUI:SetMoverSize(MOVER, w, total)

    -- visibility / text
    local barAlpha = 1
    if db.visibility == "mouseover" and not preview and not hovered then barAlpha = 0 end
    frame:SetAlpha(barAlpha)
    local mode = db.textMode or "hover"
    local textOn = mode == "always" or preview or (mode == "hover" and hovered)
    xpText:SetAlpha(textOn and 1 or 0)
    repText:SetAlpha(textOn and 1 or 0)
    honorText:SetAlpha(textOn and 1 or 0)
    frame:Show()
end

local EVENTS = { "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "UPDATE_FACTION", "PLAYER_LEVEL_UP", "PLAYER_UPDATE_RESTING",
                 "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", "ENABLE_XP_GAIN", "DISABLE_XP_GAIN", "PLAYER_ENTERING_WORLD",
                 "HONOR_XP_UPDATE", "HONOR_LEVEL_UPDATE", "ZONE_CHANGED_NEW_AREA", "WAR_MODE_STATUS_UPDATE" }

local function EnableEvents(skin, on)
    if not events then return end
    events:UnregisterAllEvents()
    events:SetScript("OnEvent", nil)
    if not on then return end
    for _, e in ipairs(EVENTS) do pcall(events.RegisterEvent, events, e) end
    pcall(events.RegisterUnitEvent, events, "PLAYER_FLAGS_CHANGED", "player")   -- War Mode toggled
    events:SetScript("OnEvent", function()
        -- reputation events come in bursts: one update per 0.1 s
        if pending then return end
        pending = true
        C_Timer.After(0.1, function()
            pending = false
            Update(skin)
        end)
    end)
end

-------------------------------------------------------------------------------
-- Skin
-------------------------------------------------------------------------------
local Options   -- forward (below)

US:RegisterSkin({
    key = "xprep", label = "XP / Reputation Bar", order = 70,
    desc = "Own experience / reputation / honor bar in the GravityUI look (Edit Mode element).",
    group = "windows",
    default = "gravity",
    defaults = {
        width        = 500,
        height       = 14,
        texture      = "",               -- "" = global bar style
        fontSize     = 10,
        fontOutline  = "OUTLINE",
        showXP       = true,
        showRep      = true,
        visibility   = "always",         -- always | mouseover | hidden
        textMode     = "hover",          -- hover | always | none
        tooltip      = true,
        strata       = "MEDIUM",
        xpColor      = { 0.6, 0, 0.6, 1 },
        restedColor  = { 0, 0.4, 0.9, 1 },
        repColor     = { 0, 0.6, 0.1, 1 },
        repByStanding = false,           -- reputation colored by standing instead of repColor
        honorMode    = "pvp",            -- always | pvp (battleground / arena / War Mode) | off
        honorColor   = { 0.9, 0.3, 0.1, 1 },
        barOrder     = "xrh",            -- see ORDERS
        hideBlizzard = false,            -- Blizzard's status tracking bars invisible
    },
    v1 = "styling.xpRep.enabled", v1Default = true,
    note = "Move the bar in Edit Mode (\"XP / Reputation Bar\"). Blizzard's bars, when made invisible, still show "
        .. "their tooltip on mouse over; they can also be placed in Blizzard's Edit Mode.",

    setup = function(skin)
        Build(skin)
        GUI:On("UNLOCK_CHANGED", owner, function() if skin:IsActive() then Update(skin) end end)
        for _, name in ipairs(BLIZZARD_BARS) do
            local f = _G[name]
            if US.Usable(f) then
                skin:SecureHook(f, "SetAlpha", function(bf, a)
                    if alphaGuard or not blizzFaded or type(a) ~= "number" or issecretvalue(a) or a <= 0 then return end
                    alphaGuard = true
                    bf:SetAlpha(0)
                    alphaGuard = false
                end, "blizz-alpha-" .. name)
            end
        end
    end,

    apply = function(skin)
        local db = skin:DB()
        Layout(skin)
        FadeBlizzard(skin, db.hideBlizzard and true or false)
        EnableEvents(skin, true)
        Update(skin)
    end,

    restore = function(skin)
        blizzFaded = false              -- RestoreTracked puts the alpha back
        EnableEvents(skin, false)
        if frame then frame:Hide() end
        if GUI:GetMover(MOVER) then GUI:SetMoverEnabled(MOVER, false) end
    end,

    options = function(L, ref, H)
        Options(L, ref, H, false)
    end,
})

-------------------------------------------------------------------------------
-- Options (the same builder for the options window and the Edit Mode tab)
-------------------------------------------------------------------------------
Options = function(L, ref, H, inEditMode)
    local S = L:Section("Bar")
    S:Toggle("Show experience", H.Get(ref, "showXP"), H.Set(ref, "showXP"), "Below max level only.")
    S:Toggle("Show reputation", H.Get(ref, "showRep"), H.Set(ref, "showRep"), "The watched faction.")
    if HonorAPI() then
        S:Dropdown("Show honor", H.Items({ { "always", "Always" }, { "pvp", "In PvP only" }, { "off", "Off" } }),
            H.Get(ref, "honorMode"), H.Set(ref, "honorMode"),
            "In PvP only: in battlegrounds, arenas and while War Mode is on.")
    end
    S:Dropdown("Bar order", H.Items(ORDER_ITEMS), H.Get(ref, "barOrder"), H.Set(ref, "barOrder"),
        "Top to bottom. Hidden bars leave no gap.")
    S:Slider("Width", 100, 1600, 1, H.Get(ref, "width"), H.Set(ref, "width"), nil, W.PX)
    S:Slider("Height", 4, 40, 1, H.Get(ref, "height"), H.Set(ref, "height"), "Height of each bar.", W.PX)
    S:Dropdown("Texture", function()
        local out = { { value = "", text = "Global bar style" } }
        for _, it in ipairs(GUI.Widgets:MediaItems("statusbar")) do out[#out + 1] = it end
        return out
    end, H.Get(ref, "texture"), H.Set(ref, "texture"))
    S:Dropdown("Visibility", H.Items({ { "always", "Always" }, { "mouseover", "On mouse over" },
                                       { "hidden", "Hidden" } }),
        H.Get(ref, "visibility"), H.Set(ref, "visibility"))
    S:Dropdown("Frame strata", H.Items({ { "BACKGROUND", "Background" }, { "LOW", "Low" }, { "MEDIUM", "Medium" },
                                         { "HIGH", "High" } }),
        H.Get(ref, "strata"), H.Set(ref, "strata"), W.TIP_STRATA)
    S:Toggle("Tooltip", H.Get(ref, "tooltip"), H.Set(ref, "tooltip"), "Details on mouse over.")

    S = L:Section("Text")
    local hasText = function() return ref().textMode ~= "none" end
    S:Dropdown("Show text", H.Items({ { "hover", "On mouse over" }, { "always", "Always" }, { "none", "Never" } }),
        H.Get(ref, "textMode"), H.Set(ref, "textMode"), "When the value text on the bars is shown.")
    S:DependsOn(S:Slider("Font size", 6, 24, 1, H.Get(ref, "fontSize"), H.Set(ref, "fontSize")), hasText)
    S:DependsOn(S:Dropdown("Outline", H.Items({ { "", "None" }, { "OUTLINE", "Outline" }, { "THICKOUTLINE", "Thick outline" } }),
        H.Get(ref, "fontOutline"), H.Set(ref, "fontOutline")), hasText)

    S = L:Section("Colors")
    S:Color("Experience", H.CGet(ref, "xpColor"), H.CSet(ref, "xpColor"), true)
    S:Color("Rested experience", H.CGet(ref, "restedColor"), H.CSet(ref, "restedColor"), true,
        "Bar color while rested experience is left.")
    S:DependsOn(S:Color("Reputation", H.CGet(ref, "repColor"), H.CSet(ref, "repColor"), true),
        function() return not ref().repByStanding end)
    S:Toggle("Reputation by standing", H.Get(ref, "repByStanding"), H.Set(ref, "repByStanding"),
        "Blizzard's standing colors (renown: blue) instead of the color above.")
    if HonorAPI() then
        S:Color("Honor", H.CGet(ref, "honorColor"), H.CSet(ref, "honorColor"), true)
    end

    S = L:Section("Blizzard Bars")
    local setHide = H.Set(ref, "hideBlizzard")
    S:Toggle("Show Blizzard's XP / rep bars", function() return not ref().hideBlizzard end,
        function(v) setHide(not v) end,
        "Off: Blizzard's status tracking bars (experience / reputation) are made invisible (alpha only); "
        .. "they still react to the mouse.")
    if not inEditMode then
        S:Button(nil, "Open Edit Mode", function() if GUI.SetUnlocked then GUI:SetUnlocked(true) end end)
    end
end

-- Edit Mode tab of the mover (registered on the first layout, when the mover exists)
local XPSkin = US:GetSkin("xprep")
XPSkin.editTabs = {
    { key = "bar", label = "Bar", build = function(content, width)
        local L = GUI.Widgets:Layout(content, width)
        local OH = US.OptionHelpers
        if not OH then return L end
        local function RS()
            US:UpdateSkin(XPSkin)
            if GUI.NotifySettingsChanged then GUI:NotifySettingsChanged() end
        end
        local H = { Get = OH.Get, Set = function(r, k, after) return OH.Set(r, k, after or RS) end,
                    CGet = OH.CGet, CSet = function(r, k, after) return OH.CSet(r, k, after or RS) end,
                    Note = OH.Note, Items = OH.Items, Refresh = RS }
        Options(L, function() return XPSkin:DB() end, H, true)
        return L
    end },
}
