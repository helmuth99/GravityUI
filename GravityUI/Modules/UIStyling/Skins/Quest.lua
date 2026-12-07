-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Gossip + Quest skins
--   gossip  GossipFrame (NPC dialog): window, greeting text, option / quest
--           rows (pooled ScrollBox rows), Goodbye, scroll bar
--   quest   QuestFrame (accept / progress / reward / greeting panels):
--           window, panel backgrounds, texts, quest title buttons, required
--           items and rewards, buttons, scroll bars
-- Both replace the parchment with the flat background and switch the dark
-- parchment texts to the light text color (like Blizzard's dark "quest text
-- contrast" mode); "Keep parchment" leaves the page and its colors alone.
--
-- Text scale: Blizzard's quest font objects (QuestFont, QuestFontLeft,
-- QuestFontNormalSmall, QuestTitleFont) are resized, so every text and every
-- row height measured with them stays consistent. One setting (stored with
-- the quest skin) for both windows; it also affects other users of these
-- fonts (quest details in the world map, book pages).
--
-- QuestInfoFrame is shared with the world map quest details: its texts are
-- only lightened while it is shown inside the QuestFrame and put back as soon
-- as the map shows it.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
local W = GUI.Widgets
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Usable = US.Usable

local pcall, type, pairs, ipairs, wipe = pcall, type, pairs, ipairs, wipe
local abs, max = math.abs, math.max
local issecretvalue = issecretvalue or function() return false end

local function G(name) return rawget(_G, name) end

local QuestSkin, GossipSkin

-------------------------------------------------------------------------------
-- Light text (dark parchment colors -> light text color), revertible
-------------------------------------------------------------------------------
local lit = U.WeakTable()        -- font string -> { o = original rgba, set = rgb, fixed = bool, group = string }
local DARK = 0.42                -- brightest channel below this = parchment ink

local function Near(a, b) return abs(a - b) < 0.02 end

local function Readable(r, g, b)
    return type(r) == "number" and type(g) == "number" and type(b) == "number"
        and not (issecretvalue(r) or issecretvalue(g) or issecretvalue(b))
end

local function LightColor(skin)
    local r, g, b = US:TextColor(skin:DB())
    if r then return { r, g, b } end
    local tr, tg, tb = T:Color("text")
    return { tr, tg, tb }
end

-- parchment fonts carry a light brown / yellow shadow: plain black instead
-- (on the font string itself, the font objects stay Blizzard's)
local shaded = U.WeakTable()     -- font string -> { r, g, b, a, x, y }
local function Shade(fs)
    if type(fs.GetShadowColor) ~= "function" then return end
    if not shaded[fs] then
        local ok, r, g, b, a = pcall(fs.GetShadowColor, fs)
        local ok2, x, y = pcall(fs.GetShadowOffset, fs)
        if not (ok and ok2) or not Readable(r, g, b) then return end
        shaded[fs] = { r, g, b, (type(a) == "number" and not issecretvalue(a)) and a or 1, x or 0, y or 0 }
    end
    pcall(fs.SetShadowColor, fs, 0, 0, 0, 0.75)
    pcall(fs.SetShadowOffset, fs, 1, -1)
end

local function Unshade(fs)
    local o = shaded[fs]
    if not o then return end
    shaded[fs] = nil
    if Usable(fs) then
        pcall(fs.SetShadowColor, fs, o[1], o[2], o[3], o[4])
        pcall(fs.SetShadowOffset, fs, o[5], o[6])
    end
end

-- force: also bright texts, and a fixed color (inline |cff000000 codes of
-- quest titles are ignored, like in Blizzard's dark mode)
local function Lighten(fs, c, force, group)
    if not Usable(fs) or type(fs.GetTextColor) ~= "function" then return end
    local ok, r, g, b, a = pcall(fs.GetTextColor, fs)
    if not ok or not Readable(r, g, b) then return end
    a = (type(a) == "number" and not issecretvalue(a)) and a or 1
    local e = lit[fs]
    if e and Near(r, e.set[1]) and Near(g, e.set[2]) and Near(b, e.set[3]) then
        -- still ours: follow theme / option changes
        if force and not e.fixed then
            pcall(fs.SetFixedColor, fs, true)
            e.fixed = true
        end
        if not (Near(r, c[1]) and Near(g, c[2]) and Near(b, c[3])) then
            fs:SetTextColor(c[1], c[2], c[3], a)
            e.set = { c[1], c[2], c[3] }
        end
        Shade(fs)
        return
    end
    if not force and max(r, g, b) >= DARK then
        lit[fs] = nil                -- a real color (quality, red, white): Blizzard's
        return
    end
    lit[fs] = { o = { r, g, b, a }, set = { c[1], c[2], c[3] }, fixed = force and true or false, group = group }
    if force then pcall(fs.SetFixedColor, fs, true) end
    fs:SetTextColor(c[1], c[2], c[3], a)
    Shade(fs)
end

local function IsFontString(r)
    local ok, kind = pcall(r.GetObjectType, r)
    return ok and kind == "FontString"
end

local function LightenTree(frame, c, group, depth)
    depth = depth or 0
    if depth > 6 or not Usable(frame) or US.own[frame] then return end
    -- the shared QuestInfoFrame has its own group (reverted for the world map)
    if group ~= "info" and frame == G("QuestInfoFrame") then return end
    local regions = { frame:GetRegions() }
    for _, r in ipairs(regions) do
        if IsFontString(r) then Lighten(r, c, false, group) end
    end
    local children = { frame:GetChildren() }
    for _, ch in ipairs(children) do LightenTree(ch, c, group, depth + 1) end
end

local function AccentColor()
    local r, g, b = T:Accent()
    return { r, g, b }
end

-- headings of the quest pages / quest info (accent colored, fixed)
local HEADERS = { "CurrentQuestsText", "AvailableQuestsText", "QuestProgressTitleText", "QuestProgressRequiredItemsText",
                  "QuestInfoTitleHeader", "QuestInfoDescriptionHeader", "QuestInfoObjectivesHeader" }
local HEADER_SET = {}

local function Headers(group, onlyInfo)
    local c = AccentColor()
    for _, n in ipairs(HEADERS) do
        local fs = G(n)
        local isInfo = n:find("^QuestInfo") ~= nil
        if Usable(fs) and (onlyInfo == nil or onlyInfo == isInfo) then
            HEADER_SET[fs] = true
            Lighten(fs, c, true, isInfo and "info" or group)
        end
    end
    local rf = G("QuestInfoRewardsFrame")
    if onlyInfo ~= false and rf and Usable(rf.Header) then
        HEADER_SET[rf.Header] = true
        Lighten(rf.Header, c, true, "info")
    end
end

-- back to Blizzard's color where the text still shows ours
local function Revert(group)
    for fs, e in pairs(lit) do
        if e.group == group then
            if Usable(fs) then
                local ok, r, g, b = pcall(fs.GetTextColor, fs)
                if ok and Readable(r, g, b) and Near(r, e.set[1]) and Near(g, e.set[2]) and Near(b, e.set[3]) then
                    pcall(fs.SetTextColor, fs, e.o[1], e.o[2], e.o[3], e.o[4])
                end
                if e.fixed then pcall(fs.SetFixedColor, fs, false) end
            end
            Unshade(fs)
            lit[fs] = nil
        end
    end
end

-------------------------------------------------------------------------------
-- Text scale (quest font objects)
-------------------------------------------------------------------------------
local SCALE_FONTS = { "QuestFont", "QuestFontLeft", "QuestFontNormalSmall", "QuestTitleFont" }
local base = {}                  -- [name] = { path, size, flags } (Blizzard's size)
local lastSet = {}               -- [name] = size we set
local scaled = false

local function FontOf(name)
    local fo = G(name)
    if type(fo) == "table" and type(fo.GetFont) == "function" and type(fo.SetFont) == "function" then return fo end
end

local function ReadFont(fo)
    local ok, path, size, flags = pcall(fo.GetFont, fo)
    if ok and type(path) == "string" and type(size) == "number" and not issecretvalue(size) then
        return path, size, flags or ""
    end
end

local function SetScale(scale)
    if type(scale) ~= "number" or abs(scale - 1) < 0.001 then
        if scaled then
            for name, b in pairs(base) do
                local fo = FontOf(name)
                if fo then pcall(fo.SetFont, fo, b[1], b[2], b[3]) end
            end
            scaled = false
            wipe(lastSet)
        end
        return
    end
    for _, name in ipairs(SCALE_FONTS) do
        local fo = FontOf(name)
        if fo then
            if not scaled or not base[name] then
                local path, size, flags = ReadFont(fo)
                if path then base[name] = { path, size, flags } end
            end
            local b = base[name]
            if b then
                local size = b[2] * scale
                pcall(fo.SetFont, fo, b[1], size, b[3])
                lastSet[name] = size
            end
        end
    end
    scaled = true
end

local function UpdateTextScale()
    local active = (QuestSkin and QuestSkin:IsActive()) or (GossipSkin and GossipSkin:IsActive())
    local scale = active and QuestSkin and QuestSkin:DB().textScale or 1
    SetScale(scale)
end

-- Blizzard's own text size setting rewrites the font heights: take the new
-- heights as base (only where they changed) and scale again
local function OnBlizzardTextScale()
    if not scaled then return end
    for _, name in ipairs(SCALE_FONTS) do
        local fo = FontOf(name)
        if fo and lastSet[name] then
            local path, size, flags = ReadFont(fo)
            if path and abs(size - lastSet[name]) > 0.01 then base[name] = { path, size, flags } end
        end
    end
    -- scaled stays true: SetScale keeps the base sizes (only changed ones were renewed)
    UpdateTextScale()
end

local scaleOwner = {}
local scaleHooked = false
local function HookBlizzardTextScale()
    if scaleHooked then return end
    scaleHooked = true
    local reg = rawget(_G, "EventRegistry")
    if reg and reg.RegisterCallback then
        pcall(reg.RegisterCallback, reg, "TextSizeManager.OnTextScaleUpdated", OnBlizzardTextScale, scaleOwner)
    end
end

local function TextScaleOption(S, H)
    S:Slider("Text scale", 0.8, 1.6, 0.05,
        function() return QuestSkin:DB().textScale or 1 end,
        function(v)
            QuestSkin:DB().textScale = v
            UpdateTextScale()
        end,
        "Size of quest and gossip texts (Blizzard's quest fonts: also quest details in the world map and book pages). "
            .. "Open dialogs pick up new row heights the next time they open.", W.PCT)
    if H and H.Note then H.Note(S, "Shared by the Gossip and Quest windows.") end
end

-------------------------------------------------------------------------------
-- Shared window helpers
-------------------------------------------------------------------------------
local function Window(skin, frame, keep, keepParchment)
    skin:StripFrame(frame, { regions = true, keep = keep, insetBox = not keepParchment })
    skin:Box(frame, { kind = "window" })
    local name = frame.GetName and frame:GetName()
    local tc = frame.TitleContainer
    local title = (tc and tc.TitleText) or frame.TitleText or (name and G(name .. "TitleText"))
    if title then skin:Title(title) end
    local close = frame.CloseButton or (name and G(name .. "CloseButton"))
    if close then skin:CloseButton(close) end
end

local function Buttons(skin, list)
    for _, n in ipairs(list) do
        local b = G(n)
        if Usable(b) then skin:Button(b) end
    end
end

-- structural options: undo everything of the skin, then skin again
local function ReskinFn(skin, H, undo)
    return function()
        if skin:IsActive() then
            undo()
            skin:RestoreTracked()
            US:Call(skin, "apply")
        else
            H.Refresh()
        end
    end
end

-------------------------------------------------------------------------------
-- Gossip
-------------------------------------------------------------------------------
local function GossipRow(row)
    local skin = GossipSkin
    if skin:DB().keepParchment then return end
    local c = LightColor(skin)
    if row.GreetingText then
        -- registered with Blizzard's theme container: fixed color keeps it
        Lighten(row.GreetingText, c, true, "gossip")
    elseif type(row.GetFontString) == "function" then
        local fs = row:GetFontString()
        if fs then Lighten(fs, c, true, "gossip") end
    end
end

-- free space under the title: the content starts right below the title
-- strip while no friendship bar / portrait text needs that room
local LIFT = 34
local lifted = U.WeakTable()     -- frame -> { points, height }

local function Lift(frame, on)
    if not Usable(frame) then return end
    local o = lifted[frame]
    if on and not o then
        o = { points = {}, height = frame:GetHeight(), single = frame:GetNumPoints() == 1 }
        for i = 1, frame:GetNumPoints() do o.points[i] = { frame:GetPoint(i) } end
        lifted[frame] = o
        frame:ClearAllPoints()
        for _, p in ipairs(o.points) do
            local dy = (type(p[1]) == "string" and p[1]:find("TOP")) and LIFT or 0
            frame:SetPoint(p[1], p[2], p[3], p[4], (p[5] or 0) + dy)
        end
        if o.single and type(o.height) == "number" then frame:SetHeight(o.height + LIFT) end
    elseif not on and o then
        frame:ClearAllPoints()
        for _, p in ipairs(o.points) do frame:SetPoint(p[1], p[2], p[3], p[4], p[5]) end
        if o.single and type(o.height) == "number" then frame:SetHeight(o.height) end
        lifted[frame] = nil
    end
end

local function LiftGossip()
    local gf = G("GossipFrame")
    local panel = gf and gf.GreetingPanel
    if not (Usable(panel) and Usable(panel.ScrollBox)) then return end
    local bar = gf.FriendshipStatusBar
    local want = GossipSkin:IsActive() and not (Usable(bar) and bar:IsShown())
    Lift(panel.ScrollBox, want)
end

-- UpdateTheme (end of every GossipFrame:Update) puts the parchment colors back
local function OnGossipTheme(frame)
    local panel = frame and frame.GreetingPanel
    local box = panel and panel.ScrollBox
    if Usable(box) and type(box.ForEachFrame) == "function" then
        pcall(box.ForEachFrame, box, function(row) if Usable(row) then GossipSkin:Safe(GossipRow, row) end end)
    end
end

local function GossipUndo()
    -- Revert puts Blizzard's recorded colors back; no Blizzard method is called
    -- from here (an insecure UpdateTheme call would run Blizzard code tainted)
    Revert("gossip")
    local gf = G("GossipFrame")
    if gf and gf.GreetingPanel then Lift(gf.GreetingPanel.ScrollBox, false) end
end

local function GossipApply(skin)
    local gf = G("GossipFrame")
    if not Usable(gf) then return end
    local db = skin:DB()
    local keep = db.keepParchment and gf.Background and { [gf.Background] = true } or nil
    skin:Safe(Window, skin, gf, keep, db.keepParchment)
    local panel = gf.GreetingPanel
    if Usable(panel) then
        if not db.keepParchment then skin:FadeRegions(panel) end        -- material corners
        if Usable(panel.GoodbyeButton) then skin:Button(panel.GoodbyeButton) end
        if Usable(panel.ScrollBar) then skin:ScrollBar(panel.ScrollBar) end
        if Usable(panel.ScrollBox) then skin:EachRow(panel.ScrollBox, GossipRow) end
    end
    skin:SecureHook(gf, "UpdateTheme", OnGossipTheme, "gossip-theme")
    local bar = gf.FriendshipStatusBar
    if Usable(bar) then
        skin:HookScript(bar, "OnShow", LiftGossip, "gossip-lift-show")
        skin:HookScript(bar, "OnHide", LiftGossip, "gossip-lift-hide")
    end
    skin:HookScript(gf, "OnShow", LiftGossip, "gossip-lift")
    LiftGossip()
    UpdateTextScale()
end

-------------------------------------------------------------------------------
-- Quest
-------------------------------------------------------------------------------
local PANELS = { "QuestFrameRewardPanel", "QuestFrameProgressPanel", "QuestFrameDetailPanel", "QuestFrameGreetingPanel" }
local SCROLLS = { "QuestRewardScrollFrame", "QuestProgressScrollFrame", "QuestDetailScrollFrame", "QuestGreetingScrollFrame" }
local QUEST_BUTTONS = { "QuestFrameCompleteQuestButton", "QuestFrameGoodbyeButton", "QuestFrameCompleteButton",
                        "QuestFrameDeclineButton", "QuestFrameAcceptButton", "QuestFrameGreetingGoodbyeButton" }
local REWARD_INSET = { 40, 1, 2, 1 }     -- name area right of the 39 px icon

-- item buttons of rewards / required items (LargeItemButtonTemplate)
local function RewardButton(skin, btn)
    if not Usable(btn) then return end
    if btn.NameFrame then skin:Fade(btn.NameFrame) end
    skin:Box(btn, { kind = "panel", inset = REWARD_INSET })
    skin:ItemButton(btn)
end

local function RewardButtons(skin)
    local rf = G("QuestInfoRewardsFrame")
    local list = rf and rf.RewardButtons
    if type(list) ~= "table" then return end
    for _, btn in ipairs(list) do RewardButton(skin, btn) end
end

local function IsQuestFrameInfo(parent)
    return parent ~= nil and (parent == G("QuestDetailScrollChildFrame") or parent == G("QuestRewardScrollChildFrame"))
end

-- quest details of the world map: light text only while the map skin has
-- faded their parchment (Skins\WorldMap.lua)
local function IsMapInfo(parent)
    local qmf = G("QuestMapFrame")
    local d = qmf and qmf.DetailsFrame
    if not (parent and Usable(d)) then return false end
    local f = parent
    for _ = 1, 5 do
        if f == d then
            local map = US:GetSkin("worldmap")
            return map and map:IsActive() and not (map:DB().keepDetailsParchment) or false
        end
        f = f.GetParent and f:GetParent()
        if not f then return false end
    end
    return false
end

local function InfoLight(parent)
    return IsQuestFrameInfo(parent) or IsMapInfo(parent)
end

-- QuestInfo_Display(template, parentFrame, ...): QuestFrame or world map
local lastInfoParent
local function OnQuestInfo(_, parentFrame)
    local skin = QuestSkin
    lastInfoParent = parentFrame
    if IsQuestFrameInfo(parentFrame) then skin:Safe(RewardButtons, skin) end
    if InfoLight(parentFrame) and not skin:DB().keepParchment then
        -- QuestInfo_Display re-parents its elements to parentFrame (scroll
        -- child of the QuestFrame panel / the map details): walk both
        local c = LightColor(skin)
        LightenTree(parentFrame, c, "info")
        LightenTree(G("QuestInfoFrame"), c, "info")
        Headers("quest", true)
    else
        Revert("info")
    end
end

-- Blizzard's own color setters of the QuestFrame pages (also called without
-- a panel show, e.g. QUEST_LOG_UPDATE re-runs the greeting setup)
local function OnSetTextColor(fs)
    if QuestSkin:DB().keepParchment or not Usable(fs) then return end
    Lighten(fs, HEADER_SET[fs] and AccentColor() or LightColor(QuestSkin), HEADER_SET[fs] and true or false, "quest")
end

local function OnSetTitleTextColor(fs)
    if QuestSkin:DB().keepParchment or not Usable(fs) then return end
    HEADER_SET[fs] = true
    Lighten(fs, AccentColor(), true, "quest")
end

-- panel OnShow (after Blizzard set the material colors)
local function ColorPanel(panel)
    local skin = QuestSkin
    if not Usable(panel) or skin:DB().keepParchment then return end
    local c = LightColor(skin)
    LightenTree(panel, c, "quest")
    Headers("quest", false)
    -- quest title buttons of the greeting panel carry inline black color codes
    local pool = panel.titleButtonPool
    if type(pool) == "table" and type(pool.EnumerateActive) == "function" then
        for btn in pool:EnumerateActive() do
            local fs = Usable(btn) and btn.GetFontString and btn:GetFontString()
            if fs then Lighten(fs, c, true, "quest") end
        end
    end
end

local QUEST_SCROLLS_LIFT = SCROLLS

local function LiftQuest(on)
    for _, n in ipairs(QUEST_SCROLLS_LIFT) do Lift(G(n), on) end
end

local function QuestUndo()
    Revert("quest")
    Revert("info")
    LiftQuest(false)
end

local function QuestApply(skin)
    local qf = G("QuestFrame")
    if not Usable(qf) then return end
    local db = skin:DB()
    skin:Safe(Window, skin, qf, nil, db.keepParchment)
    for _, n in ipairs(PANELS) do
        local p = G(n)
        if Usable(p) then
            if not db.keepParchment then skin:FadeRegions(p) end      -- parchment, material, seal background
            skin:HookScript(p, "OnShow", ColorPanel, "quest-panel")
        end
    end
    for _, n in ipairs(SCROLLS) do
        local sf = G(n)
        if Usable(sf) and Usable(sf.ScrollBar) then skin:ScrollBar(sf.ScrollBar) end
    end
    local brk = G("QuestGreetingFrameHorizontalBreak")
    if brk and not db.keepParchment then skin:Fade(brk) end
    Buttons(skin, QUEST_BUTTONS)
    for i = 1, 6 do skin:Safe(RewardButton, skin, G("QuestProgressItem" .. i)) end
    skin:SecureHook("QuestInfo_Display", OnQuestInfo, "quest-info")
    skin:SecureHook("QuestInfo_ShowRewards", function()
        -- rewards re-set without a display (QUEST_ITEM_UPDATE): last display parent
        if lastInfoParent then OnQuestInfo(nil, lastInfoParent) end
    end, "quest-rewards")
    skin:SecureHook("QuestFrame_SetTextColor", OnSetTextColor, "quest-textcolor")
    skin:SecureHook("QuestFrame_SetTitleTextColor", OnSetTitleTextColor, "quest-titlecolor")
    skin:SecureHook("QuestFrameGreetingPanel_OnShow", function() ColorPanel(G("QuestFrameGreetingPanel")) end, "quest-greeting")
    skin:SecureHook("QuestFrameProgressItems_Update", function() ColorPanel(G("QuestFrameProgressPanel")) end, "quest-progress")
    LiftQuest(true)

    -- open right now: color what is shown
    if qf:IsShown() then
        for _, n in ipairs(PANELS) do
            local p = G(n)
            if Usable(p) and p:IsShown() then ColorPanel(p) end
        end
        local info = G("QuestInfoFrame")
        if Usable(info) and IsQuestFrameInfo(info:GetParent()) then OnQuestInfo(nil, info:GetParent()) end
    end
    UpdateTextScale()
end

-------------------------------------------------------------------------------
-- Registration
-------------------------------------------------------------------------------
GossipSkin = US:RegisterSkin({
    key = "gossip", label = "Gossip", order = 45,
    desc = "NPC dialog: greeting text, options and quest list.",
    group = "windows",
    default = "gravity",
    defaults = {
        keepParchment = false,    -- keep the parchment page and its dark text
    },
    setup = function() HookBlizzardTextScale() end,
    apply = GossipApply,
    restore = function()
        GossipUndo()
        UpdateTextScale()
    end,
    options = function(L, ref, H, skin)
        local S = L:Section("Gossip")
        S:Toggle("Keep parchment", H.Get(ref, "keepParchment"), H.Set(ref, "keepParchment", ReskinFn(skin, H, GossipUndo)),
            "Blizzard's parchment page with its dark text instead of the flat background with light text.")
        TextScaleOption(S, H)
    end,
    note = "Option and quest texts use one color without the parchment (like Blizzard's dark text contrast mode). "
        .. "The friendship bar keeps Blizzard's look.",
})

QuestSkin = US:RegisterSkin({
    key = "quest", label = "Quest", order = 46,
    desc = "Quest dialog: accept, progress, rewards and the quest greeting.",
    group = "windows",
    default = "gravity",
    defaults = {
        keepParchment = false,    -- keep the parchment / material page and its dark text
        textScale = 1,            -- quest font objects (shared with the gossip window)
    },
    setup = function() HookBlizzardTextScale() end,
    apply = QuestApply,
    restore = function()
        QuestUndo()
        UpdateTextScale()
    end,
    options = function(L, ref, H, skin)
        local S = L:Section("Quest")
        S:Toggle("Keep parchment", H.Get(ref, "keepParchment"), H.Set(ref, "keepParchment", ReskinFn(skin, H, QuestUndo)),
            "Blizzard's parchment / material page with its dark text instead of the flat background with light text.")
        TextScaleOption(S, H)
    end,
    note = "Reward buttons are shared with the quest details of the world map and keep the flat look there "
        .. "(their texts are put back to Blizzard's colors). The NPC model frame keeps Blizzard's look.",
})
