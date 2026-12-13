-------------------------------------------------------------------------------
-- GravityUI - UI Styling: World Map (Blizzard_WorldMap)
-- Only the window around the map: frame box (border, accent line, title
-- strip), title, close button, kit maximize / minimize glyphs, the nav bar
-- art, and the quest log side panel (QuestMapFrame: side tabs, quest list,
-- headers, search, details buttons / borders, campaign overview, events,
-- map legend). The map canvas and its overlay buttons are never touched.
--
-- Shared with Skins\Quest.lua: QuestInfoFrame (quest texts) and the quest
-- reward buttons are styled by the "quest" skin. This file does not touch
-- them; the details / rewards parchment stays so their dark texts remain
-- readable.
--
-- Layering: BorderFrame (HIGH strata) lies over the map, so its box is
-- border-only; the background (and shadow, title strip) is drawn on
-- WorldMapFrame itself, below the canvas.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local T = GUI.Theme

local type, ipairs, pcall = type, ipairs, pcall
local Usable = US.Usable
local rewardShadow      -- { label, r, g, b, a }: Blizzard's shadow of the rewards label
local issecret = issecretvalue or function() return false end

-- the quest details' rewards box back to Blizzard's place (parent + anchors
-- captured before it moved into the scroll text, see SkinQuestLog)
local rewardsHome       -- { frame, parent, points }
local function RewardsHome()
    local home = rewardsHome
    if not home then return end
    rewardsHome = nil
    local f = home.frame
    pcall(function()
        if f:GetParent() ~= home.parent then f:SetParent(home.parent) end
        if home.level then f:SetFrameLevel(home.level) end
        f:ClearAllPoints()
        for _, p in ipairs(home.points) do f:SetPoint(unpack(p)) end
    end)
end

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function FadeKeys(skin, frame, keys, keep)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then
            if keep then skin:KeepFaded(r) else skin:Fade(r) end
        end
    end
end

local function TextIf(skin, fs, opts)
    if fs then skin:Text(fs, opts) end
end

local function Btn(skin, b, opts)
    if Usable(b) then skin:Button(b, opts) end
end

local function SB(skin, sb)
    if Usable(sb) then skin:ScrollBar(sb) end
end

-- QuestLogBorderFrameTemplate: ornate frame on its own level -> thin border
local function LogBorder(skin, bf)
    if not Usable(bf) then return end
    FadeKeys(skin, bf, { "Border", "TopDetail", "Shadow" })
    skin:Box(bf, { kind = "border", inset = { 3, 7, 3, 6 }, square = true })
end

-- event scheduler rows (pooled): headers, ongoing cards, scheduled cards,
-- date labels. Blizzard art faded, own flat cards, light texts.
local function EventRow(skin, row)
    if not Usable(row) then return end
    if row.Name then
        FadeKeys(skin, row, { "Background", "Background2" }, true)
        skin:Box(row, { kind = "panel", inset = { 2, 1, 2, 1 }, square = true })
        skin:Text(row.Name)
        if row.Location then
            local r, g, b = T:Color("textDim")
            skin:Text(row.Location, { color = { r, g, b } })
        end
    elseif row.Label then
        local bg = row.Background
        local ok, atlas = false, nil
        if bg and bg.GetAtlas then ok, atlas = pcall(bg.GetAtlas, bg) end
        if row.Timeline or (ok and atlas == "event-scheduler-title-tab") then
            -- section headers ("Ongoing Events", "Event Schedule")
            FadeKeys(skin, row, { "Background" }, true)
            local r, g, b = T:Accent()
            skin:Text(row.Label, { color = { r, g, b } })
        else
            skin:Text(row.Label)
        end
    end
end

-------------------------------------------------------------------------------
-- Nav bar (NavBarTemplate): art faded, home + path buttons flat
-------------------------------------------------------------------------------
local NAV_ART = { "InsetBorderBottomLeft", "InsetBorderBottomRight", "InsetBorderBottom", "InsetBorderLeft",
                  "InsetBorderRight" }

local function NavButton(skin, b)
    if not Usable(b) then return end
    FadeKeys(skin, b, { "arrowUp", "arrowDown", "selected" })
    skin:Button(b)
end

local function NavBar(skin, nav)
    if not Usable(nav) then return end
    FadeKeys(skin, nav, NAV_ART)
    skin:FadeRegions(nav, { layers = { BACKGROUND = true, BORDER = true, ARTWORK = true } })
    if Usable(nav.overlay) then skin:FadeRegions(nav.overlay) end
    NavButton(skin, nav.home or nav.homeButton)
    if type(nav.navList) == "table" then
        for _, b in ipairs(nav.navList) do
            if b ~= nav.home then NavButton(skin, b) end
        end
    end
end

-------------------------------------------------------------------------------
-- Quest log side panel (QuestMapFrame)
-------------------------------------------------------------------------------
local function TabState(skin, tab, hover)
    if not skin:GetBox(tab) then return end
    local sel = tab.SelectedTexture and tab.SelectedTexture:IsShown()
    if hover or sel then
        skin:BoxBorder(tab, T:Accent())
    else
        local r, g, b, a = T:Color("border")
        skin:BoxBorder(tab, r, g, b, a or 1)
    end
end

local function SideTab(skin, tab)
    if not Usable(tab) then return end
    FadeKeys(skin, tab, { "Background", "SelectedTexture", "HighlightTexture" })
    skin:Box(tab, { kind = "control", inset = { 2, 2, 5, 2 } })
    skin:HookScript(tab, "OnEnter", function(self) TabState(skin, self, true) end, "wm-tab-enter")
    skin:HookScript(tab, "OnLeave", function(self) TabState(skin, self, false) end, "wm-tab-leave")
    if type(tab.SetChecked) == "function" then
        skin:SecureHook(tab, "SetChecked", function(self) TabState(skin, self, false) end, "wm-tab-checked")
    end
    TabState(skin, tab, false)
end

local function QuestHeader(skin, h)
    if not Usable(h) then return end
    skin:Button(h)                      -- art faded, flat box, theme font objects
end

local HEADER_POOLS = { "headerFramePool", "covenantCallingsHeaderFramePool" }
local function QuestHeaders(skin)
    local sf = QuestScrollFrame
    if not Usable(sf) then return end
    for _, k in ipairs(HEADER_POOLS) do
        local pool = sf[k]
        if type(pool) == "table" and type(pool.EnumerateActive) == "function" then
            local ok, iter, state, start = pcall(pool.EnumerateActive, pool)
            if ok and iter then
                for h in iter, state, start do QuestHeader(skin, h) end
            end
        end
    end
end

local function SkinQuestLog(skin)
    local q = QuestMapFrame
    if not Usable(q) then return end
    FadeKeys(skin, q, { "VerticalSeparator" })
    for _, k in ipairs({ "QuestsTab", "EventsTab", "MapLegendTab" }) do SideTab(skin, q[k]) end
    if type(q.TabButtons) == "table" then
        for _, tab in ipairs(q.TabButtons) do SideTab(skin, tab) end
    end

    local qf = q.QuestsFrame
    if Usable(qf) then
        local sf = qf.ScrollFrame
        if Usable(sf) then
            FadeKeys(skin, sf, { "Background", "Edge" })
            SB(skin, sf.ScrollBar)
            if Usable(sf.SearchBox) then skin:EditBox(sf.SearchBox) end
            LogBorder(skin, sf.BorderFrame)
            TextIf(skin, sf.NoSearchResultsText)
            TextIf(skin, sf.EmptyText)
            local story = sf.Contents and sf.Contents.StoryHeader
            if Usable(story) then
                FadeKeys(skin, story, { "Background", "HighlightTexture" })
                skin:Box(story, { kind = "panel", inset = { 2, 6, 2, 2 } })
                TextIf(skin, story.Text)
                TextIf(skin, story.Progress)
            end
        end
        local d = qf.DetailsFrame
        if Usable(d) then
            -- parchment faded (Skins\Quest.lua lightens the quest texts while it
            -- is faded); "Keep details parchment" keeps Blizzard's page + dark text
            if not skin:DB().keepDetailsParchment then
                FadeKeys(skin, d, { "Bg", "SealMaterialBG", "BackgroundTexture" })
                local rc = d.RewardsFrameContainer
                if Usable(rc) then
                    skin:FadeRegions(rc)
                    local rf = rc.RewardsFrame
                    if Usable(rf) then
                        -- banner / tile art -> flat panel with an accent heading;
                        -- opaque: the long quest text scrolls underneath (Blizzard's
                        -- art covered it too)
                        FadeKeys(skin, rf, { "Top", "Bottom", "Background" }, true)
                        skin:Box(rf, { kind = "panel", square = true, alpha = 1 })
                        if rf.Label then
                            local r, g, b = T:Accent()
                            skin:Text(rf.Label, { color = { r, g, b } })
                            -- parchment font shadow -> plain black (restored on Off)
                            local lbl = rf.Label
                            if not rewardShadow then
                                local ok, sr, sg, sb, sa = pcall(lbl.GetShadowColor, lbl)
                                if ok and type(sr) == "number" then
                                    rewardShadow = { lbl, sr, sg, sb, sa or 1 }
                                    -- registered once per capture (not on every apply)
                                    skin:OnRestore(function()
                                        local o = rewardShadow
                                        if o then pcall(o[1].SetShadowColor, o[1], o[2], o[3], o[4], o[5]) end
                                        rewardShadow = nil
                                    end)
                                end
                            end
                            pcall(lbl.SetShadowColor, lbl, 0, 0, 0, 0.75)
                        end
                    end
                end
            end
            LogBorder(skin, d.BorderFrame)
            -- rewards after the text: Blizzard pins its rewards box over the
            -- bottom of the text area (the text runs on behind it) and keeps the
            -- same height free at the end of the text (QuestInfoSpacerFrame).
            -- The box moves into that room inside the scroll child, so the
            -- rewards scroll with the text like in the quest window, held at
            -- full height (Blizzard shrinks it while not scrolled to the end).
            -- Widget calls only on unprotected frames: parent, anchors, height.
            local rcf = d.RewardsFrameContainer
            local contents = d.ScrollFrame and d.ScrollFrame.Contents
            if Usable(rcf) and Usable(contents) then
                local function Hold()
                    if not (skin:IsActive() and skin:DB().fullRewards) or rcf:GetParent() ~= contents then return end
                    local rf = rcf.RewardsFrame
                    if not (rf and rf.GetHeight) then return end
                    local ok, h = pcall(rf.GetHeight, rf)
                    if not ok or type(h) ~= "number" or issecret(h) or h <= 0 then return end
                    local ok2, cur = pcall(rcf.GetHeight, rcf)
                    if ok2 and cur ~= h then pcall(rcf.SetHeight, rcf, h) end
                end
                local function Flow()
                    if not (skin:IsActive() and skin:DB().fullRewards) then
                        RewardsHome()
                        return
                    end
                    local spacer = rawget(_G, "QuestInfoSpacerFrame")
                    if not (Usable(spacer) and spacer:GetParent() == contents) then return end
                    if not rewardsHome then
                        local home = { parent = rcf:GetParent(), frame = rcf, points = {}, level = rcf:GetFrameLevel() }
                        for i = 1, rcf:GetNumPoints() do home.points[i] = { rcf:GetPoint(i) } end
                        rewardsHome = home
                        skin:OnRestore(RewardsHome)
                    end
                    if rcf:GetParent() ~= contents then rcf:SetParent(contents) end
                    rcf:ClearAllPoints()
                    rcf:SetPoint("TOPLEFT", spacer, "TOPLEFT")
                    Hold()
                end
                -- after each quest's details (SetRewardsHeight runs inside) and
                -- after Blizzard's sizing on every scroll (its callbacks run from
                -- these scripts; ours run right after them)
                skin:SecureHook("QuestMapFrame_ShowQuestDetails", Flow, "wm-rewardsflow")
                if Usable(d.ScrollFrame) then
                    skin:HookScript(d.ScrollFrame, "OnVerticalScroll", Hold, "wm-rewardsflow")
                    skin:HookScript(d.ScrollFrame, "OnScrollRangeChanged", Hold, "wm-rewardsflow")
                end
                -- the quest window takes the shared spacer: the box stops following it
                skin:SecureHook("QuestInfo_Display", function()
                    local spacer = rawget(_G, "QuestInfoSpacerFrame")
                    if rcf:GetParent() == contents and not (Usable(spacer) and spacer:GetParent() == contents) then
                        rcf:ClearAllPoints()
                        rcf:SetPoint("TOPLEFT", contents, "BOTTOMLEFT")
                    end
                end, "wm-rewardsflow")
                if d:IsVisible() then Flow() end
            end
            if Usable(d.BackFrame) then
                skin:FadeRegions(d.BackFrame)       -- top frame art (ARTWORK layer)
                Btn(skin, d.BackFrame.BackButton)
            end
            for _, k in ipairs({ "AbandonButton", "ShareButton", "TrackButton" }) do Btn(skin, d[k]) end
            if Usable(d.ScrollFrame) then SB(skin, d.ScrollFrame.ScrollBar) end
        end
        local co = qf.CampaignOverview
        if Usable(co) then
            LogBorder(skin, co.BorderFrame)
            if Usable(co.ScrollFrame) then
                FadeKeys(skin, co.ScrollFrame, { "TopShadow", "BottomShadow" })
                SB(skin, co.ScrollFrame.ScrollBar)
            end
        end
    end

    local ev = q.EventsFrame
    if Usable(ev) then
        LogBorder(skin, ev.BorderFrame)
        skin:FadeRegions(ev)                    -- own art of the events panel
        if Usable(ev.ScrollBox) then
            FadeKeys(skin, ev.ScrollBox, { "Background" })
            -- own dark page under the event cards
            skin:Box(ev.ScrollBox, { kind = "inset", alpha = 0.9, square = true })
            skin:EachRow(ev.ScrollBox, function(row) EventRow(skin, row) end)
        end
        SB(skin, ev.ScrollBar)
        TextIf(skin, ev.TitleText)
        if ev.ScrollBox then TextIf(skin, ev.ScrollBox.EmptyText) end
    end

    local lg = q.MapLegend
    if Usable(lg) then
        LogBorder(skin, lg.BorderFrame)
        local sf = lg.ScrollFrame
        if Usable(sf) then
            FadeKeys(skin, sf, { "Background" })
            SB(skin, sf.ScrollBar)
            TextIf(skin, sf.ScrollChild and sf.ScrollChild.TitleText)
        end
    end

    local qs = q.QuestSessionManagement
    if Usable(qs) then
        FadeKeys(skin, qs, { "BG" })
        TextIf(skin, qs.CommandText)
        TextIf(skin, qs.HelpText)
    end

    QuestHeaders(skin)
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local function StripBorder(skin, bf)
    skin:StripFrame(bf)
    FadeKeys(skin, bf, { "InsetBorderTop", "Underlay" })
end

local function SkinWindow(skin)
    local wm = WorldMapFrame
    local bf = wm and wm.BorderFrame
    if not (Usable(wm) and Usable(bf)) then return end
    StripBorder(skin, bf)
    -- background, shadow and title strip under the map; border + accent above it
    skin:Box(wm, { kind = "window", accent = false })
    skin:Box(bf, { kind = "window", bg = false, title = false, shadow = false })
    local title = bf.TitleContainer and bf.TitleContainer.TitleText
    if title then skin:Title(title) end
    if Usable(bf.CloseButton) then skin:CloseButton(bf.CloseButton) end
    local mm = bf.MaximizeMinimizeFrame
    if Usable(mm) then
        skin:Glyph(mm.MaximizeButton, "max")
        skin:Glyph(mm.MinimizeButton, "min")
    end
    NavBar(skin, wm.NavBar)
    -- maximize / minimize re-applies the nine slice layout and the portrait
    if type(bf.SetBorder) == "function" then
        skin:SecureHook(bf, "SetBorder", function(self) StripBorder(skin, self) end, "wm-setborder")
    end
end

local function Apply(skin)
    skin:Safe(SkinWindow, skin)
    skin:Safe(SkinQuestLog, skin)
    skin:SecureHook("QuestLogQuests_Update", function() QuestHeaders(skin) end, "wm-questlog")
    skin:SecureHook("NavBar_AddButton", function(nav)
        local wm = WorldMapFrame
        if Usable(wm) and nav == wm.NavBar then NavBar(skin, nav) end
    end, "wm-navbar")
end

US:RegisterSkin({
    key = "worldmap", label = "World Map", order = 60,
    desc = "Map frame, title, maximize / minimize and the quest log side panel. The map itself stays untouched.",
    addon = "Blizzard_WorldMap",
    default = "gravity",
    defaults = { keepDetailsParchment = false, fullRewards = true },
    apply = Apply,
    note = "Quest texts in the details are lightened by the Quest skin while the details parchment is faded.",
    options = function(L, ref, H, skin)
        local S = L:Section("Quest Details")
        S:Toggle("Keep details parchment", H.Get(ref, "keepDetailsParchment"), H.Set(ref, "keepDetailsParchment", function()
            if skin:IsActive() then
                skin:RestoreTracked()
                US:Call(skin, "apply")
                local q = US:GetSkin("quest")
                if q and q:IsActive() then US:Call(q, "apply") end
            end
        end), "Blizzard's parchment page with dark text in the quest details of the map.")
        S:Toggle("Rewards after the text", H.Get(ref, "fullRewards"), H.Set(ref, "fullRewards", function()
            if skin:IsActive() then US:Call(skin, "apply") end
        end), "The rewards of the quest details follow the end of the quest text and scroll with it (like the quest window), always in full. Off: Blizzard's box over the bottom of the text that grows while you scroll down.")
    end,
})
