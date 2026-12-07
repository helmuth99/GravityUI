-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Achievements skin
-- AchievementFrame (Blizzard_AchievementUI): window box incl. the header
-- (title, points), close button, tabs, search box with preview list and full
-- results, filter dropdown, category list, achievement cards with criteria /
-- progress bars / meta and progressive icons, summary page, statistics and
-- the comparison view (player / friend columns, summary bars, stat rows).
--
-- Blizzard switches every achievement card between saturated (earned, either
-- account-wide or character) and desaturated (not earned) through the card's
-- Saturate / Desaturate methods. That state is kept: the card border, an own
-- title strip and the icon border follow it (gold = earned, blue =
-- account-wide, neutral = not earned), the icon keeps Blizzard's
-- desaturation and the shield keeps its points. Texts Blizzard paints black
-- for the parchment (descriptions, finished criteria) get a light color and
-- are switched back on restore. Wrap-sensitive texts (descriptions, criteria)
-- keep their font: Blizzard computes the card heights from them.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Usable = US.Usable
local NewTex = US.NewTex

local pcall, type, pairs, ipairs = pcall, type, pairs, ipairs
local abs, floor = math.abs, math.floor
local issecretvalue = issecretvalue or function() return false end

local function G(name) return rawget(_G, name) end

local SKIN                                   -- the registered skin object

local HEADER_UP = 34                         -- window box reaches above the frame (header title / points)
local ROW_INSET = { 2, 1, 2, 1 }             -- achievement cards in the list
local SUMMARY_INSET = { 0, 2, 0, 2 }         -- latest achievements on the summary page
local CMP_INSET = { 1, 1, 1, 1 }             -- comparison player / friend cards

local COLOR_EARNED = { 1, 0.675, 0.125 }     -- ACHIEVEMENT_GOLD_BORDER_COLOR
local COLOR_ACCOUNT = { 0.129, 0.671, 0.875 } -- ACHIEVEMENT_BLUE_BORDER_COLOR
local LIGHT = { 0.906, 0.906, 0.906 }        -- replaces black parchment text (distinct value: safe restore)

local EMPTY = {}

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function PlainNumber(v)
    if type(v) ~= "number" or issecretvalue(v) then return nil end
    return v
end

local function List(t) return type(t) == "table" and t or EMPTY end

-- own textures shown by this file: SKIN:Own (hidden by the kit on restore)
local function Own(tex) SKIN:Own(tex) return tex end

local function FadeKeys(skin, frame, keys, keep)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then
            if keep then skin:KeepFaded(r) else skin:Fade(r) end
        end
    end
end

local function ElementData(row)
    if type(row.GetElementData) ~= "function" then return nil end
    local ok, ed = pcall(row.GetElementData, row)
    if ok and type(ed) == "table" then return ed end
    return nil
end

local function ButtonTextures(skin, btn)
    for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture" }) do
        local fn = btn[getter]
        if type(fn) == "function" then
            local ok, tex = pcall(fn, btn)
            if ok and tex then skin:KeepFaded(tex) end
        end
    end
end

-- gold border backdrops Blizzard lays over the content panes (unnamed children)
local function BackdropChildren(skin, frame)
    if not Usable(frame) then return end
    local kids = { frame:GetChildren() }
    for _, c in ipairs(kids) do
        if Usable(c) and type(c.SetBackdrop) == "function" and c.backdropInfo ~= nil then
            skin:FadeNineSlice(c)
            skin:FadeRegions(c)
        end
    end
end

-- content pane: Blizzard background art -> flat inset
local function Pane(skin, frame)
    if not Usable(frame) then return end
    skin:FadeNineSlice(frame)
    skin:FadeRegions(frame)
    BackdropChildren(skin, frame)
    skin:Box(frame, { kind = "inset" })
end

-- hover tint: own texture in the HIGHLIGHT layer (shown on mouse over and
-- while Blizzard locks the highlight)
local hoverTex = U.WeakTable()
local function HoverTex(btn, alpha, inset)
    local h = hoverTex[btn]
    if not h then
        h = NewTex(btn, "HIGHLIGHT")
        hoverTex[btn] = h
    end
    Own(h)
    inset = inset or 1
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", btn, "TOPLEFT", inset, -inset)
    h:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -inset, inset)
    local r, g, b = T:Accent()
    h:SetVertexColor(r, g, b, alpha)
    h:Show()
    return h
end

-------------------------------------------------------------------------------
-- Black parchment text -> light (restored only where it still shows ours)
-------------------------------------------------------------------------------
local darkFixed = U.WeakTable()

local function TextColor(fs)
    local ok, r, g, b = pcall(fs.GetTextColor, fs)
    if not ok then return nil end
    return PlainNumber(r), PlainNumber(g), PlainNumber(b)
end

local function FixDark(fs)
    if not Usable(fs) or type(fs.GetTextColor) ~= "function" then return end
    local r, g, b = TextColor(fs)
    if r and g and b and r < 0.1 and g < 0.1 and b < 0.1 then
        fs:SetTextColor(LIGHT[1], LIGHT[2], LIGHT[3], 1)
        fs:SetShadowOffset(1, -1)
        darkFixed[fs] = true
    end
end

local function UndoDark()
    for fs in pairs(darkFixed) do
        if Usable(fs) then
            local r, g, b = TextColor(fs)
            if r and g and b and abs(r - LIGHT[1]) < 0.003 and abs(g - LIGHT[2]) < 0.003 and abs(b - LIGHT[3]) < 0.003 then
                fs:SetTextColor(0, 0, 0, 1)
                fs:SetShadowOffset(0, 0)
            end
        end
        darkFixed[fs] = nil
    end
end

-------------------------------------------------------------------------------
-- Status bars (criteria progress, summary, comparison, search progress)
-------------------------------------------------------------------------------
-- Blizzard's bars are pure green (made for its dark, textured bar art); on
-- the flat GravityUI bar texture that turns neon - such greens become the
-- accent color, darkened so white text stays readable on every accent
-- (other colors stay as Blizzard sets them)
local ACCENT_DIM = 0.6
local colorGuard = false
local accentBars = U.WeakTable()          -- bars recolored to the accent (no fields on Blizzard frames)
local function IsBlizzGreen(r, g, b)
    return g > 0.45 and r < 0.25 and b < 0.25
end
local function SoftenColor(bar, force)
    if colorGuard or not (SKIN and SKIN:IsActive()) or SKIN:DB().keepBarColor == false then return end
    local ok, r, g, b = pcall(bar.GetStatusBarColor, bar)
    if not (ok and type(r) == "number" and type(g) == "number" and type(b) == "number") then return end
    if force or IsBlizzGreen(r, g, b) then
        local ar, ag, ab = T:Accent()
        ar, ag, ab = ar * ACCENT_DIM, ag * ACCENT_DIM, ab * ACCENT_DIM
        colorGuard = true
        pcall(bar.SetStatusBarColor, bar, ar, ag, ab, 1)
        colorGuard = false
        accentBars[bar] = { ar, ag, ab }
    else
        -- still our accent color (re-skin): keep following the accent;
        -- Blizzard set another color: leave it alone
        local last = accentBars[bar]
        if not (last and abs(last[1] - r) < 0.01 and abs(last[2] - g) < 0.01 and abs(last[3] - b) < 0.01) then
            accentBars[bar] = nil
        end
    end
end
local colorHooked = U.WeakTable()

local function StyleBar(skin, bar)
    if not Usable(bar) or type(bar.GetStatusBarTexture) ~= "function" then return end
    local fill = bar:GetStatusBarTexture()            -- the current fill texture stays visible
    skin:FadeRegions(bar, { keep = fill and { [fill] = true } or nil })
    skin:StatusBar(bar, { box = true, keepColor = skin:DB().keepBarColor ~= false })
    if not colorHooked[bar] and type(bar.SetStatusBarColor) == "function" then
        colorHooked[bar] = true
        hooksecurefunc(bar, "SetStatusBarColor", function(b) SoftenColor(b) end)
        -- accent changed: bars we recolored follow it live
        T:Bind(bar, function(b) if accentBars[b] then SoftenColor(b, true) end end, "accent")
    end
    SoftenColor(bar)
    if bar.Text then skin:Text(bar.Text) end
    if bar.Title then skin:Text(bar.Title) end
    if bar.Label then skin:Text(bar.Label) end
end

local function BarBorder(bar, hover)
    local skin = SKIN
    if not (skin and skin:GetBox(bar)) then return end
    if hover then
        local r, g, b = T:Accent()
        skin:BoxBorder(bar, r, g, b, 1)
    else
        local r, g, b = T:Color("border")
        skin:BoxBorder(bar, r, g, b, 0.6)
    end
end
local function BarEnter(btn) BarBorder(btn:GetParent(), true) end
local function BarLeave(btn) BarBorder(btn:GetParent(), false) end

-- summary category bars (named template: $parentLeft / Right / Middle / FillBar / Button)
local function SummaryBar(skin, bar)
    if not Usable(bar) then return end
    StyleBar(skin, bar)
    local name = bar:GetName()
    if name then
        -- title left, value right, both centered in the bar (the template
        -- anchors them for its taller border art: with the theme font they
        -- sat on the top edge). Main bar: $parentTitle, category bars:
        -- $parentLabel. White (Blizzard's yellow is hard to read on the bar).
        local title = G(name .. "Title") or G(name .. "Label") or bar.Title or bar.Label
        local text = G(name .. "Text") or bar.Text
        local tr, tg, tb = 1, 1, 1
        if Usable(title) then
            skin:Text(title)
            title:ClearAllPoints()
            title:SetPoint("LEFT", bar, "LEFT", 6, 0)
            if title.SetJustifyV then title:SetJustifyV("MIDDLE") end
            if tr then title:SetTextColor(tr, tg, tb, 1) end
        end
        if Usable(text) and text ~= title then
            skin:Text(text)
            text:ClearAllPoints()
            text:SetPoint("RIGHT", bar, "RIGHT", -6, 0)
            if text.SetJustifyV then text:SetJustifyV("MIDDLE") end
            if tr then text:SetTextColor(tr, tg, tb, 1) end
        end
        local btn = G(name .. "Button")
        if Usable(btn) then
            local hl = G(name .. "ButtonHighlight")
            if Usable(hl) then skin:FadeRegions(hl) end
            skin:HookScript(btn, "OnEnter", BarEnter, "ach-bar")
            skin:HookScript(btn, "OnLeave", BarLeave, "ach-bar")
        end
    end
    BarBorder(bar, false)
end

-------------------------------------------------------------------------------
-- Achievement cards (list rows, summary, comparison player / friend)
-------------------------------------------------------------------------------
local CARD_FADE = { "Background", "BottomLeftTsunami", "BottomRightTsunami", "TopLeftTsunami", "TopRightTsunami",
                    "Glow", "RewardBackground", "GuildCornerL", "GuildCornerR" }
local CARD_KEEP = { "TitleBar", "TopTsunami1", "BottomTsunami1" }      -- Blizzard re-alphas these

local cardStrip = U.WeakTable()     -- card -> own title strip (follows the faded TitleBar)

-- earned state of a card: nil (not earned) or a color
local function StateColor(card)
    local style = card.saturatedStyle
    if type(style) ~= "string" then return nil end
    return style == "account" and COLOR_ACCOUNT or COLOR_EARNED
end

local function PaintCard(card)
    local skin = SKIN
    if not (skin and Usable(card) and skin:GetBox(card)) then return end
    local states = skin:DB().stateColors ~= false
    local col = StateColor(card)
    local hl = card.Highlight
    local hover = Usable(hl) and hl:IsShown()

    if hover then
        local r, g, b = T:Accent()
        skin:BoxBorder(card, r, g, b, 1)
    elseif states and col then
        skin:BoxBorder(card, col[1], col[2], col[3], 0.9)
    else
        local r, g, b, a = T:Color("border")
        skin:BoxBorder(card, r, g, b, (a or 1) * 0.8)
    end

    local strip = cardStrip[card]
    if strip then
        if states and col then
            strip:SetVertexColor(col[1], col[2], col[3], 0.22)
        elseif states and card.accountWide then
            strip:SetVertexColor(COLOR_ACCOUNT[1], COLOR_ACCOUNT[2], COLOR_ACCOUNT[3], 0.08)
        else
            strip:SetVertexColor(0, 0, 0, 0.3)
        end
        strip:Show()
    end

    local icon = card.Icon and card.Icon.texture
    if icon then
        if states and col then
            skin:IconBorderColor(icon, col[1], col[2], col[3], 1)
        else
            skin:IconBorderColor(icon, T:Color("border"))
        end
    end

    if card.Description then FixDark(card.Description) end
end

local function OnCardHighlight(hl) PaintCard(hl:GetParent()) end

local function StyleCard(skin, card, inset)
    if not Usable(card) then return end
    skin:FadeNineSlice(card)                          -- backdrop border (state colored by Blizzard)
    FadeKeys(skin, card, CARD_FADE)
    FadeKeys(skin, card, CARD_KEEP, true)
    local hl = card.Highlight
    if Usable(hl) then
        skin:FadeRegions(hl)                          -- glow frame -> accent border instead
        skin:HookScript(hl, "OnShow", OnCardHighlight, "ach-hl")
        skin:HookScript(hl, "OnHide", OnCardHighlight, "ach-hl")
    end
    local ic = card.Icon
    if Usable(ic) then
        if ic.frame then skin:Fade(ic.frame) end
        if ic.bling then skin:Fade(ic.bling) end
        if ic.texture then skin:Icon(ic.texture, { parent = ic }) end
    end
    skin:Box(card, { kind = "panel", inset = inset })
    local tb = card.TitleBar
    if type(tb) == "table" and tb.GetObjectType then
        local strip = cardStrip[card]
        if not strip then
            strip = NewTex(card, "BACKGROUND", -5)
            cardStrip[card] = strip
        end
        Own(strip)
        strip:ClearAllPoints()
        strip:SetPoint("TOPLEFT", tb, "TOPLEFT", 0, 0)
        strip:SetPoint("BOTTOMRIGHT", tb, "BOTTOMRIGHT", 0, 0)
    end
    if card.Label then skin:Text(card.Label) end
    skin:SecureHook(card, "Saturate", PaintCard, "ach-sat")
    skin:SecureHook(card, "Desaturate", PaintCard, "ach-desat")
    PaintCard(card)
end

local function AchievementRow(row)
    local skin = SKIN
    StyleCard(skin, row, ROW_INSET)
    if Usable(row.Tracked) then skin:CheckBox(row.Tracked, { inset = 1, markInset = 4 }) end
end

local function ComparisonRow(row)
    StyleCard(SKIN, row.Player, CMP_INSET)
    StyleCard(SKIN, row.Friend, CMP_INSET)
end

local function SummaryCards()
    local skin = SKIN
    if not (skin and skin:IsActive()) then return end
    for i = 1, 3 do StyleCard(skin, G("AchievementFrameSummaryAchievement" .. i), SUMMARY_INSET) end
end

-------------------------------------------------------------------------------
-- Objectives of the expanded card (pooled: restyled after every display)
-------------------------------------------------------------------------------
local function StyleMeta(skin, m)
    if not Usable(m) then return end
    if m.Border then skin:Fade(m.Border) end
    if m.Icon then skin:Icon(m.Icon, { parent = m }) end   -- Blizzard's grey tint (not earned) stays
    if m.Label then FixDark(m.Label) end
end

local function StyleMini(skin, m)
    if not Usable(m) then return end
    if m.Border then skin:Fade(m.Border) end
    if m.Icon then skin:Icon(m.Icon, { parent = m }) end
end

local function OnCriteria(objectives)
    local skin = SKIN
    if not (skin and Usable(objectives)) then return end
    for _, c in ipairs(List(objectives.criterias)) do
        if Usable(c) and c.Name then FixDark(c.Name) end
    end
    for _, bar in ipairs(List(objectives.progressBars)) do StyleBar(skin, bar) end
    for _, m in ipairs(List(objectives.metas)) do StyleMeta(skin, m) end
end

local function OnProgressive(objectives)
    local skin = SKIN
    if not (skin and Usable(objectives)) then return end
    for _, m in ipairs(List(objectives.miniAchivements)) do StyleMini(skin, m) end
end

-------------------------------------------------------------------------------
-- Category list
-------------------------------------------------------------------------------
local catSel = U.WeakTable()        -- category button -> selected marker

local function PaintCategory(row, selected)
    local btn = row and row.Button
    local bar = btn and catSel[btn]
    if not bar then return end
    if selected == nil then
        local ed = ElementData(row)
        selected = ed and ed.selected
    end
    bar:SetShown(selected and true or false)
end

local function CategoryRow(row)
    local skin = SKIN
    local btn = row.Button
    if not Usable(btn) then return end
    if btn.Background then skin:Fade(btn.Background) end
    local ok, hlt = pcall(btn.GetHighlightTexture, btn)
    if ok and hlt then skin:Fade(hlt) end
    local ed = ElementData(row)
    skin:Box(btn, { kind = "panel", inset = { 1, 1, 1, 1 }, alpha = (ed and ed.isChild) and 0.25 or 0.55 })
    HoverTex(btn, 0.18, 2)                            -- hover + Blizzard's locked highlight (selection)
    local sel = catSel[btn]
    if not sel then
        sel = NewTex(btn, "OVERLAY", 6)
        catSel[btn] = sel
    end
    Own(sel)
    sel:ClearAllPoints()
    sel:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
    sel:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 1, 1)
    sel:SetWidth(2)
    sel:SetVertexColor(T:Accent())
    if btn.Label then skin:Text(btn.Label) end
    skin:SecureHook(row, "UpdateSelectionState", PaintCategory, "ach-cat-sel")
    PaintCategory(row)
end

-------------------------------------------------------------------------------
-- Statistics rows (own and comparison)
-------------------------------------------------------------------------------
local function StatRow(row)
    local skin = SKIN
    skin:FadeRegions(row, { layers = { BACKGROUND = true }, keepFaded = true })   -- stripes + header art
    local ed = ElementData(row)
    local header = (row.isHeader == true or (ed and ed.header)) and true or false
    local alpha
    if header then
        alpha = 0.85
    elseif ed and ed.colorIndex == 1 then
        alpha = 0.45
    else
        alpha = 0.2
    end
    skin:Box(row, { kind = "panel", inset = { 1, 1, 1, 1 }, alpha = alpha, accent = header })
    local ok, kind = pcall(row.GetObjectType, row)
    if ok and kind == "Button" then HoverTex(row, 0.12, 1) end
    if row.Title then skin:Text(row.Title) end
    if row.Value then skin:Text(row.Value) end
end

-------------------------------------------------------------------------------
-- Search: box, preview list, progress bar, full results
-------------------------------------------------------------------------------
local function PaintPreview(btn)
    local skin = SKIN
    if not (skin and Usable(btn) and skin:GetBox(btn)) then return end
    local sel = btn.SelectedTexture
    if sel and sel:IsShown() then
        local r, g, b = T:Accent()
        skin:BoxBorder(btn, r, g, b, 1)
    else
        local r, g, b, a = T:Color("border")
        skin:BoxBorder(btn, r, g, b, a or 1)
    end
end
local function OnPreviewSelect(tex) PaintPreview(tex:GetParent()) end

local function PreviewButton(skin, btn)
    if not Usable(btn) then return end
    ButtonTextures(skin, btn)
    if btn.IconFrame then skin:Fade(btn.IconFrame) end
    if btn.Icon then skin:Icon(btn.Icon, { parent = btn }) end
    skin:Box(btn, { kind = "control" })
    local sel = btn.SelectedTexture                   -- keyboard / mouse selection -> accent border
    if sel then
        skin:Fade(sel)
        skin:SecureHook(sel, "Show", OnPreviewSelect, "ach-preview")
        skin:SecureHook(sel, "Hide", OnPreviewSelect, "ach-preview")
    end
    if btn.Name then skin:Text(btn.Name) end
    if btn.Text then skin:Text(btn.Text) end
    PaintPreview(btn)
end

local function SkinSearch(skin, sb)
    if not Usable(sb) then return end
    local h = PlainNumber(sb:GetHeight()) or 20
    local pad = h > 22 and floor((h - 20) / 2) or 0   -- visible field is 20 high inside a taller box
    skin:EditBox(sb, { inset = { -4, pad, 0, pad } })
    local pc = sb.SearchPreviewContainer
    if Usable(pc) then
        skin:FadeRegions(pc)
        skin:Box(pc, { kind = "control" })
        for i = 1, 5 do PreviewButton(skin, pc["SearchPreview" .. i]) end
        PreviewButton(skin, pc.ShowAllSearchResults)
    end
    if Usable(sb.SearchProgressBar) then StyleBar(skin, sb.SearchProgressBar) end
end

local function ResultRow(row)
    local skin = SKIN
    ButtonTextures(skin, row)
    if row.IconFrame then skin:Fade(row.IconFrame) end
    if row.Icon then skin:Icon(row.Icon, { parent = row }) end
    skin:Box(row, { kind = "panel", inset = { 2, 2, 2, 2 } })
    HoverTex(row, 0.15, 3)
    for _, k in ipairs({ "Name", "Path", "ResultType" }) do
        if row[k] then skin:Text(row[k]) end
    end
end

local function SkinSearchResults(skin, sr)
    if not Usable(sr) then return end
    skin:FadeRegions(sr)                              -- rock background, frame corners / edges, streaks
    skin:Box(sr, { kind = "window", inset = { 0, 0, 0, 6 } })
    if sr.TitleText then skin:Title(sr.TitleText) end
    if sr.CloseButton then skin:CloseButton(sr.CloseButton) end
    if sr.ScrollBar then skin:ScrollBar(sr.ScrollBar) end
    skin:EachRow(sr.ScrollBox, ResultRow)
end

-------------------------------------------------------------------------------
-- Window parts
-------------------------------------------------------------------------------
local function SkinWindow(skin, f)
    skin:StripFrame(f, { regions = true })            -- backdrop, rock, metal / wood borders, parchment, watermark
    skin:Box(f, { kind = "window", inset = { 0, -HEADER_UP, 0, 0 }, titleHeight = HEADER_UP + 18 })
    local h = f.Header
    if Usable(h) then
        FadeKeys(skin, h, { "Left", "Right", "PointBorder", "RightDDLInset" })
        if h.Title then skin:Title(h.Title) end
        if h.Points then skin:Text(h.Points) end      -- Blizzard's color (green in guild view) stays
    end
    local close = G("AchievementFrameCloseButton")
    if close then skin:CloseButton(close) end
    for i = 1, 3 do
        local tab = G("AchievementFrameTab" .. i) or f["Tab" .. i]
        if Usable(tab) then skin:Tab(tab) end
    end
end

local function SkinHeaderDetails(skin, f)
    local hd = f.HeaderDetails
    if not Usable(hd) then return end
    if hd.TopTileStreaks then skin:Fade(hd.TopTileStreaks) end
    if Usable(hd.Back) then skin:Button(hd.Back) end
    local filters = hd.Filters
    if Usable(filters) then
        if Usable(filters.FilterDropdown) then skin:Dropdown(filters.FilterDropdown) end
        SkinSearch(skin, filters.SearchBox)
    end
end

local function SkinCategories(skin, f)
    local cats = f.Categories or G("AchievementFrameCategories")
    if not Usable(cats) then return end
    Pane(skin, cats)
    if cats.ScrollBar then skin:ScrollBar(cats.ScrollBar) end
    skin:EachRow(cats.ScrollBox, CategoryRow)
end

local function SkinAchievements(skin)
    local ach = G("AchievementFrameAchievements")
    if not Usable(ach) then return end
    Pane(skin, ach)
    if ach.ScrollBar then skin:ScrollBar(ach.ScrollBar) end
    skin:EachRow(ach.ScrollBox, AchievementRow)
end

local function SkinStats(skin)
    local st = G("AchievementFrameStats")
    if not Usable(st) then return end
    local bg = G("AchievementFrameStatsBG")
    if Usable(bg) then skin:FadeRegions(bg) end
    Pane(skin, st)
    if st.ScrollBar then skin:ScrollBar(st.ScrollBar) end
    skin:EachRow(st.ScrollBox, StatRow)
end

local function SkinSummary(skin)
    local s = G("AchievementFrameSummary")
    if not Usable(s) then return end
    Pane(skin, s)
    for _, n in ipairs({ "AchievementFrameSummaryAchievementsHeader", "AchievementFrameSummaryCategoriesHeader" }) do
        local hdr = G(n)
        if Usable(hdr) then
            skin:FadeRegions(hdr)
            skin:Box(hdr, { kind = "panel", alpha = 0.7 })
            local title = G(n .. "Title")
            if title then skin:Text(title) end
        end
    end
    SummaryBar(skin, G("AchievementFrameSummaryCategoriesStatusBar"))
    for i = 1, 12 do SummaryBar(skin, G("AchievementFrameSummaryCategoriesCategory" .. i)) end
    SummaryCards()
end

local function SkinComparison(skin)
    local c = G("AchievementFrameComparison")
    if not Usable(c) then return end
    Pane(skin, c)                                     -- background, dark overlay, watermark
    local hdr = G("AchievementFrameComparisonHeader")
    if Usable(hdr) then
        local bg = G("AchievementFrameComparisonHeaderBG")
        if bg then skin:Fade(bg) end                  -- portrait, name and points stay
        local name = G("AchievementFrameComparisonHeaderName")
        if name then skin:Text(name) end
        if hdr.Points then skin:Text(hdr.Points) end
    end
    local sum = c.Summary
    if Usable(sum) then
        for _, k in ipairs({ "Player", "Friend" }) do
            local col = sum[k]
            if Usable(col) then
                skin:FadeNineSlice(col)
                skin:FadeRegions(col)
                skin:Box(col, { kind = "panel", inset = CMP_INSET })
                StyleBar(skin, col.StatusBar)
            end
        end
    end
    local ac = c.AchievementContainer
    if Usable(ac) then
        if ac.ScrollBar then skin:ScrollBar(ac.ScrollBar) end
        skin:EachRow(ac.ScrollBox, ComparisonRow)
    end
    local sc = c.StatContainer
    if Usable(sc) then
        if sc.ScrollBar then skin:ScrollBar(sc.ScrollBar) end
        skin:EachRow(sc.ScrollBox, StatRow)
    end
end

-------------------------------------------------------------------------------
-- Registration
-------------------------------------------------------------------------------
local function Apply(skin)
    local f = G("AchievementFrame")
    if not Usable(f) then return end
    skin:Safe(SkinWindow, skin, f)
    skin:Safe(SkinHeaderDetails, skin, f)
    skin:Safe(SkinCategories, skin, f)
    skin:Safe(SkinAchievements, skin)
    skin:Safe(SkinStats, skin)
    skin:Safe(SkinSummary, skin)
    skin:Safe(SkinComparison, skin)
    skin:Safe(SkinSearchResults, skin, f.SearchResults)
    local obj = G("AchievementFrameAchievementsObjectives")
    if Usable(obj) then
        skin:Safe(OnCriteria, obj)
        skin:Safe(OnProgressive, obj)
    end
end

local function Restore()
    UndoDark()
end

SKIN = US:RegisterSkin({
    key = "achievements", label = "Achievements", order = 52,
    desc = "Achievement window: categories, achievement cards, summary, statistics, search and comparison.",
    group = "windows",
    addon = "Blizzard_AchievementUI",
    default = "gravity",
    defaults = {
        stateColors = true,       -- card border / title strip / icon border follow the earned state
        keepBarColor = true,      -- progress bars keep Blizzard's fill color (flat texture)
    },
    setup = function(skin)
        skin:SecureHook("AchievementObjectives_DisplayCriteria", OnCriteria, "ach-criteria")
        skin:SecureHook("AchievementObjectives_DisplayProgressiveAchievement", OnProgressive, "ach-progressive")
        skin:SecureHook("AchievementFrameSummary_UpdateAchievements", SummaryCards, "ach-summary")
    end,
    apply = Apply,
    restore = Restore,
    options = function(L, ref, H, skin)
        local S = L:Section("Achievements")
        S:Toggle("State colors", H.Get(ref, "stateColors"), H.Set(ref, "stateColors"),
            "Card border, title strip and icon border follow the achievement: gold = earned, blue = account-wide, "
            .. "neutral = not earned.")
        -- turning it back on needs Blizzard's colors back: undo, then skin again
        S:Toggle("Keep Blizzard bar colors", H.Get(ref, "keepBarColor"), H.Set(ref, "keepBarColor", function()
            if skin:IsActive() then
                Restore()
                skin:RestoreTracked()
                US:Call(skin, "apply")
            else
                H.Refresh()
            end
        end), "Progress bars keep Blizzard's green fill on the flat texture. Off: the global bar color.")
    end,
    note = "Shields with points, plus / minus and check marks, the guild tabard and the comparison portrait keep "
        .. "Blizzard's art. Descriptions and criteria keep their font (Blizzard sizes the cards from it).",
})
