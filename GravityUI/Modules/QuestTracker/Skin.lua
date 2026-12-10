-------------------------------------------------------------------------------
-- GravityUI - Quest Tracker: skin
-- Headers (font, color, divider line, tinted collapse buttons, click anywhere
-- to collapse), quest titles (state colors: focus / ready / normal, hover),
-- objective lines, progress + timer bars, quest item buttons, POI buttons,
-- quest type icons and an optional background.
--
-- Only widget methods on Blizzard's own regions; extra textures / frames are
-- referenced from weak tables. Fonts and textures are applied once per style
-- generation (pooled frames keep them), colors on every pass (Blizzard resets
-- them on hover and state changes). A /reload clears every trace.
-------------------------------------------------------------------------------
local _, GUI = ...
local QT = GUI:GetModule("QuestTracker")
local U = GUI.Utils
local T = GUI.Theme

local DB = QT.DB

local gen = 1
function QT:BumpStyle() gen = gen + 1 end

local function On()
    return QT:IsEnabled() and DB().skin and true or false
end

-------------------------------------------------------------------------------
-- Fonts: original font object remembered for the way back
-------------------------------------------------------------------------------
local fontGen = U.WeakTable()     -- fs -> gen the font was applied in
local fontKind = U.WeakTable()    -- fs -> kind it was applied as
local fontOrig = U.WeakTable()    -- fs -> Blizzard font object

local function StyleFont(fs, kind)
    if not (fs and fs.SetFont) then return end
    if On() then
        if fontGen[fs] == gen and fontKind[fs] == kind then return end
        if fontOrig[fs] == nil then
            local fo = fs:GetFontObject()
            -- only named font objects (an anonymous one could be the string's own instance)
            fontOrig[fs] = (fo and fo ~= fs and fo.GetName and fo:GetName()) and fo or false
        end
        local cfg = DB().texts[kind]
        T:ApplyTextFont(fs, cfg, cfg.size)
        fontGen[fs] = gen
        fontKind[fs] = kind
    elseif fontGen[fs] then
        fontGen[fs] = nil
        fontKind[fs] = nil
        local fo = fontOrig[fs]
        if fo then
            fs:SetFontObject(fo)
            local r, g, b, a = fo:GetTextColor()
            if r then fs:SetTextColor(r, g, b, a) end
        end
    end
end

-------------------------------------------------------------------------------
-- Blanked textures (SetTexture(""), atlas restored on the way back)
-------------------------------------------------------------------------------
local blanked = U.WeakTable()     -- tex -> { atlas, file }

local function Blank(tex, on)
    if not (tex and tex.SetTexture) then return end
    if on then
        if blanked[tex] then return end
        blanked[tex] = { atlas = tex.GetAtlas and tex:GetAtlas(), file = tex:GetTexture() }
        tex:SetTexture("")
    else
        local o = blanked[tex]
        if not o then return end
        blanked[tex] = nil
        if o.atlas then tex:SetAtlas(o.atlas, true) elseif o.file then tex:SetTexture(o.file) end
    end
end

-- alpha-hidden art (static textures of pooled bars / buttons)
local hiddenArt = U.WeakTable()   -- tex -> true

local function HideArt(tex, on)
    if not (tex and tex.SetAlpha) then return end
    if on then
        hiddenArt[tex] = true
        tex:SetAlpha(0)
    elseif hiddenArt[tex] then
        hiddenArt[tex] = nil
        tex:SetAlpha(1)
    end
end

-------------------------------------------------------------------------------
-- Headers (module headers + the main "All Objectives" header)
-------------------------------------------------------------------------------
local tinted = U.WeakTable()      -- texture -> true
local hitRect = U.WeakTable()     -- button -> true

local function Tint(tex, on, r, g, b)
    if not tex then return end
    if on then
        if tex.SetDesaturated then tex:SetDesaturated(true) end
        tex:SetVertexColor(r, g, b)
        tinted[tex] = true
    elseif tinted[tex] then
        tinted[tex] = nil
        if tex.SetDesaturated then tex:SetDesaturated(false) end
        tex:SetVertexColor(1, 1, 1)
    end
end

local function HeaderColor()
    local h = DB().headers
    return QT.ModeColor(h.color, h.custom)
end

function QT:StyleHeader(header)
    if type(header) ~= "table" or not header.GetObjectType then return end
    local on = On()
    local db = DB()
    local r, g, b = HeaderColor()

    local text = header.Text
    if text then
        StyleFont(text, "header")
        if on then text:SetTextColor(r, g, b) end
    end
    Blank(header.Background, on)
    Blank(header.Glow, on)
    Blank(header.Shine, on)

    local btn = header.MinimizeButton
    if btn then
        local tint = on and db.headers.tintButtons
        Tint(btn:GetNormalTexture(), tint, r, g, b)
        Tint(btn:GetPushedTexture(), tint, r, g, b)
        -- the whole header row toggles the section through Blizzard's own
        -- button (no addon code in the click path)
        if QT:IsEnabled() and db.headers.clickAnywhere then
            local hw, bw = QT.Num(header:GetWidth()), QT.Num(btn:GetWidth())
            if hw and bw and hw > bw then
                local extra = 0
                local fb = header.FilterButton
                if fb and fb:IsShown() then extra = (QT.Num(fb:GetWidth()) or 0) + 2 end
                btn:SetHitRectInsets(-(hw - bw - extra - 2), 0, 0, 0)
                hitRect[btn] = true
            end
        elseif hitRect[btn] then
            hitRect[btn] = nil
            btn:SetHitRectInsets(0, 0, 0, 0)
        end
    end
end

-- main header: faded (Blizzard re-shows it on every update, so never Hide)
local mainHidden = false
function QT:ApplyMainHeader()
    local otf = self.Frame()
    local header = otf and otf.Header
    if not header then return end
    local hide = self:IsEnabled() and DB().hideMainHeader
    if hide then
        header:SetAlpha(0)
        if header.MinimizeButton then header.MinimizeButton:EnableMouse(false) end
        if header.FilterButton then header.FilterButton:EnableMouse(false) end
        mainHidden = true
    elseif mainHidden then
        mainHidden = false
        header:SetAlpha(1)
        if header.MinimizeButton then header.MinimizeButton:EnableMouse(true) end
        if header.FilterButton then header.FilterButton:EnableMouse(true) end
    end
    self:StyleHeader(header)
end

function QT:MainHeaderHidden()
    return mainHidden
end

-------------------------------------------------------------------------------
-- Overlay frames on the tracker: background (lowest) + divider lines
-------------------------------------------------------------------------------
local bgFrame, decoFrame
local dividers = U.WeakTable()    -- header -> texture
local divGen = U.WeakTable()      -- divider texture -> gen its look was applied in
local divPx = U.WeakTable()       -- divider texture -> pixel size it was applied with

local function Deco(otf)
    if not decoFrame then
        decoFrame = CreateFrame("Frame", nil, otf)
        decoFrame:SetAllPoints(otf)
        decoFrame:EnableMouse(false)
    end
    decoFrame:SetFrameLevel((otf:GetFrameLevel() or 0) + 3)
    return decoFrame
end

-- px: GUI:Pixel(otf), computed once per sweep. The texture is anchored to its
-- header, so it only needs a redo when the settings (gen) or the scale change.
local function Divider(header, otf, show, px)
    local tex = dividers[header]
    if not show then
        if tex then tex:Hide() end
        return
    end
    if tex and divGen[tex] == gen and divPx[tex] == px then
        tex:Show()
        return
    end
    local d = DB().divider
    if not tex then
        tex = Deco(otf):CreateTexture(nil, "OVERLAY", nil, 7)
        tex:SetTexture(GUI.Media.tex.white)
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
        dividers[header] = tex
    end
    local y = -(d.offset or 0) * px
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, y)
    tex:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, y)
    tex:SetHeight(px * math.max(1, d.size or 1))
    local r, g, b = QT.ModeColor(d.color, d.custom)
    tex:SetVertexColor(r, g, b, d.alpha or 1)
    tex:Show()
    divGen[tex] = gen
    divPx[tex] = px
end

local function DividerWanted(header, visible)
    local d = DB().divider
    return On() and d.show and (d.size or 0) > 0 and visible and header:IsShown() and (header:GetAlpha() or 0) > 0
end

local nineHooked, nineGuard = false, false
local function ApplyNineSlice(otf, hide)
    local ns = otf.NineSlice
    if not ns then return end
    if not nineHooked then
        nineHooked = true
        hooksecurefunc(ns, "SetAlpha", function(self)
            if nineGuard then return end
            if On() and DB().background.show then
                nineGuard = true
                self:SetAlpha(0)
                nineGuard = false
            end
        end)
    end
    nineGuard = true
    if hide then
        ns:SetAlpha(0)
    else
        -- Blizzard's own value (Edit Mode opacity)
        local a = ObjectiveTrackerManager and QT.Num(ObjectiveTrackerManager.backgroundAlpha) or 0
        ns:SetAlpha(a)
    end
    nineGuard = false
end

local bgShown = false
local bgGen, bgTop, bgLevel, bgPx       -- inputs of the last full background pass
function QT:UpdateBackground()
    local otf = self.Frame()
    if not otf then return end
    local bgdb = DB().background
    local show = On() and bgdb.show and otf.NineSlice ~= nil
    if show then
        local level = otf:GetFrameLevel() or 0
        local top = 0
        if mainHidden and otf.Header then top = -(QT.Num(otf.Header:GetHeight()) or 0) end
        local px = GUI:Pixel(otf)
        -- nothing it depends on changed: the frame keeps its look (the NineSlice
        -- stays hidden through its SetAlpha hook)
        if bgShown and bgGen == gen and bgTop == top and bgLevel == level and bgPx == px then return end
        bgGen, bgTop, bgLevel, bgPx = gen, top, level, px
        if not bgFrame then
            bgFrame = CreateFrame("Frame", nil, otf)
            bgFrame:EnableMouse(false)
            bgFrame.line = bgFrame:CreateTexture(nil, "BORDER", nil, 6)
            bgFrame.line:SetTexture(GUI.Media.tex.white)
            bgFrame.line:SetSnapToPixelGrid(false)
            bgFrame.line:SetTexelSnappingBias(0)
        end
        bgFrame:SetFrameLevel(level)
        local left = DB().poi.show and 6 or 20
        bgFrame:ClearAllPoints()
        bgFrame:SetPoint("TOPLEFT", otf.NineSlice, "TOPLEFT", left, top)
        bgFrame:SetPoint("BOTTOMRIGHT", otf.NineSlice, "BOTTOMRIGHT", 0, 0)
        GUI:CreateBackdrop(bgFrame)
        GUI:SetBackdropColor(bgFrame, QT.Color(bgdb.color))
        GUI:SetBorderSize(bgFrame, bgdb.border or 0)
        GUI:SetBorderColor(bgFrame, QT.Color(bgdb.borderColor, { 0, 0, 0, 1 }))
        px = GUI:Pixel(bgFrame)
        bgFrame.line:ClearAllPoints()
        bgFrame.line:SetPoint("TOPLEFT")
        bgFrame.line:SetPoint("TOPRIGHT")
        bgFrame.line:SetHeight(px)
        local r, g, b = T:Accent()
        bgFrame.line:SetVertexColor(r, g, b, 1)
        bgFrame.line:SetShown(bgdb.accentLine and true or false)
        bgFrame:Show()
        ApplyNineSlice(otf, true)
        bgShown = true
    elseif bgShown then
        bgShown = false
        bgGen = nil
        if bgFrame then bgFrame:Hide() end
        ApplyNineSlice(otf, false)
    end
end

-------------------------------------------------------------------------------
-- Quest blocks: titles + objective lines
-------------------------------------------------------------------------------
local QUEST_MODULES = {
    "QuestObjectiveTracker", "CampaignQuestObjectiveTracker", "WorldQuestObjectiveTracker", "BonusObjectiveTracker",
}

local function IsQuestModule(m)
    if not m then return false end
    for _, name in ipairs(QUEST_MODULES) do
        if _G[name] == m then return true end
    end
    return false
end

local colored = U.WeakTable()     -- fs -> true (our color is on it)
local hover = U.WeakTable()       -- block -> true while the mouse is on its title

local function SetColor(fs, r, g, b)
    fs:SetTextColor(r, g, b)
    colored[fs] = true
end

-- back to the color Blizzard picked for the string (its colorStyle)
local function RestoreColor(fs)
    if not colored[fs] then return end
    colored[fs] = nil
    local cs = fs.colorStyle
    if type(cs) == "table" and cs.r then fs:SetTextColor(cs.r, cs.g, cs.b) end
end

local function TitleColor(block)
    local c = DB().colors
    local id = IsQuestModule(block.parentModule) and QT.Num(block.id) or nil
    local col = c.title
    if id then
        local info = QT.QuestClass(id)
        if id == QT.SuperTracked() then col = c.focus
        elseif info and info.done then col = c.complete end
    end
    local r, g, b = QT.Color(col)
    if hover[block] and c.hover then r, g, b = U.Shade(r, g, b, 0.35) end
    return r, g, b
end

local OTC = function(key) return _G.OBJECTIVE_TRACKER_COLOR and _G.OBJECTIVE_TRACKER_COLOR[key] end

local function StyleLine(line, on, hovered)
    local text = line.Text
    if not text then return end
    StyleFont(text, "objective")
    if line.Dash then StyleFont(line.Dash, "objective") end
    if not on then
        RestoreColor(text)
        if line.Dash then RestoreColor(line.Dash) end
        return
    end
    local cs = text.colorStyle
    if cs ~= nil and (cs == OTC("Failed") or cs == OTC("FailedHighlight") or cs == OTC("TimeLeft") or cs == OTC("TimeLeftHighlight")) then
        RestoreColor(text)       -- failed / running out: Blizzard's red stays
        return
    end
    local c = DB().colors
    local done = cs ~= nil and cs == OTC("Complete")
    local r, g, b = QT.Color(done and c.objectiveDone or c.objective)
    if hovered and c.hover then r, g, b = U.Shade(r, g, b, 0.25) end
    SetColor(text, r, g, b)
    if line.Dash then SetColor(line.Dash, r, g, b) end
end

-- fonts + colors of one block (cheap; also runs right inside AddBlock)
function QT:QuickStyleBlock(block)
    local m = block.parentModule
    if QT.IsWidgetModule(m) then return end
    local on = On()
    local title = block.HeaderText
    if title then
        StyleFont(title, "title")
        if on then SetColor(title, TitleColor(block)) else RestoreColor(title) end
    end
    local lines = block.usedLines
    if type(lines) == "table" then
        local hovered = hover[block]
        for _, line in pairs(lines) do
            if type(line) == "table" then StyleLine(line, on, hovered) end
        end
    end
end

-- title hover: Blizzard recolors title + lines on enter / leave
local hoverHooked = U.WeakTable()
local function HookHover(block)
    local hb = block.HeaderButton
    if not hb or hoverHooked[hb] then return end
    hoverHooked[hb] = true
    hb:HookScript("OnEnter", function()
        hover[block] = true
        if On() then QT:QuickStyleBlock(block) end
    end)
    hb:HookScript("OnLeave", function()
        hover[block] = nil
        if On() then QT:QuickStyleBlock(block) end
    end)
end

local wrapSet = U.WeakTable()     -- title fs -> true
local function TitleWrap(title, on)
    if not (title and title.SetWordWrap) then return end
    local single = on and not DB().titleWrap
    if single then
        title:SetWordWrap(false)
        wrapSet[title] = true
    elseif wrapSet[title] then
        wrapSet[title] = nil
        title:SetWordWrap(true)
    end
end

-------------------------------------------------------------------------------
-- POI buttons + quest type icons
-------------------------------------------------------------------------------
local poiState = U.WeakTable()    -- poi button -> "scaled" | "hidden"

local function RestorePOI(pb)
    local st = poiState[pb]
    if not st then return end
    poiState[pb] = nil
    pb:SetScale(1)
    if st == "hidden" then
        pb:SetAlpha(1)
        pb:EnableMouse(true)
    end
end

local function StylePOI(block, on)
    local pb = block.poiButton
    if type(pb) ~= "table" or not pb.SetScale then return end
    if not on then RestorePOI(pb) return end
    local p = DB().poi
    if p.show then
        if poiState[pb] == "hidden" then
            pb:SetAlpha(1)
            pb:EnableMouse(true)
        end
        pb:SetScale(p.scale or 1)
        poiState[pb] = "scaled"
    else
        -- alpha + mouse only: Show/Hide would re-register Blizzard's
        -- super-tracking callbacks from addon code
        pb:SetAlpha(0)
        pb:EnableMouse(false)
        poiState[pb] = "hidden"
    end
end

local ICONS = {
    campaign  = { "Crosshair_campaignquest_32", "Crosshair_campaignquestturnin_32", 16 },
    legendary = { "Crosshair_legendaryquest_32", "Crosshair_legendaryquestturnin_32", 16 },
    important = { "Crosshair_important_48", "Crosshair_importantturnin_48", 20 },
    recurring = { "Crosshair_Recurring_48", "Crosshair_Recurringturnin_48", 18 },
    meta      = { "Crosshair_Wrapper_48", "Crosshair_Wrapperturnin_48", 18 },
}
local icons = U.WeakTable()       -- block -> texture
local iconAtlas = U.WeakTable()   -- texture -> atlas it shows (size + anchor set with it)

local function TypeIcon(block, on)
    local ico = icons[block]
    local id = IsQuestModule(block.parentModule) and QT.Num(block.id) or nil
    local info = id and QT.QuestClass(id)
    local def = info and ICONS[info.key]
    local want = on and DB().typeIcons and not DB().poi.show and def and block.HeaderText
    if not want then
        if ico then ico:Hide() end
        return
    end
    if not ico then
        ico = block:CreateTexture(nil, "OVERLAY")
        icons[block] = ico
    end
    local atlas = info.done and def[2] or def[1]
    if iconAtlas[ico] ~= atlas then
        iconAtlas[ico] = atlas
        ico:SetAtlas(atlas)
        ico:SetSize(def[3], def[3])
        ico:ClearAllPoints()
        -- where Blizzard's POI button would sit: left of the title
        ico:SetPoint("TOPRIGHT", block.HeaderText, "TOPLEFT", -4, 3)
    end
    ico:Show()
end

-------------------------------------------------------------------------------
-- Icon zoom. Blizzard gives some icons a mask (e.g. the round reward icon of
-- some bonus objectives) and a masked texture refuses SetTexCoord with an
-- error: those keep Blizzard's look.
-------------------------------------------------------------------------------
local function IconCrop(icon, on)
    if not (icon and icon.SetTexCoord) then return end
    if icon.GetNumMaskTextures then
        local ok, n = pcall(icon.GetNumMaskTextures, icon)
        if not ok or (type(n) == "number" and n > 0) then return end
    end
    if on then
        pcall(icon.SetTexCoord, icon, 0.08, 0.92, 0.08, 0.92)
    else
        pcall(icon.SetTexCoord, icon, 0, 1, 0, 1)
    end
end

-------------------------------------------------------------------------------
-- Right-edge frames (quest item buttons, group finder buttons)
-------------------------------------------------------------------------------
local itemGen = U.WeakTable()     -- button -> gen (styled) | false

local function StyleItemButton(btn, on)
    local icon = btn.icon or btn.Icon
    if not icon then return end
    local want = on and DB().itemButtons.style
    if want then
        if itemGen[btn] == gen then return end
        itemGen[btn] = gen
        IconCrop(icon, true)
        HideArt(btn:GetNormalTexture(), true)
        HideArt(btn:GetPushedTexture(), true)
        GUI:CreateBackdrop(btn)
        local d = GUI:GetBackdrop(btn)
        d.bg:Show()
        GUI:SetBackdropColor(btn, 0, 0, 0, 0.6)
        GUI:SetBorderSize(btn, 1)
        GUI:SetBorderColor(btn, 0, 0, 0, 1)
        if btn.Count then StyleFont(btn.Count, "bar") end
    elseif itemGen[btn] then
        itemGen[btn] = nil
        IconCrop(icon, false)
        HideArt(btn:GetNormalTexture(), false)
        HideArt(btn:GetPushedTexture(), false)
        local d = GUI:GetBackdrop(btn)
        if d then
            d.bg:Hide()
            GUI:SetBorderSize(btn, 0)
        end
        if btn.Count then StyleFont(btn.Count, "bar") end
    end
end

local function StyleRightEdge(m, on)
    local frames = m.usedRightEdgeFrames
    if type(frames) ~= "table" then return end
    local cf = m.ContentsFrame
    local baseLevel = cf and QT.Num(cf:GetFrameLevel()) or nil
    for _, f in pairs(frames) do
        if type(f) == "table" and f.GetObjectType then
            -- blocks and their right-edge buttons are siblings at the same
            -- level: raised so the button wins the click
            if baseLevel and QT:IsEnabled() and (QT.Num(f:GetFrameLevel()) or 0) <= baseLevel + 1 then
                f:SetFrameLevel(baseLevel + 5)
            end
            if f.template == "QuestObjectiveItemButtonTemplate" or (f.Cooldown and f.HotKey) then
                StyleItemButton(f, on)
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Progress + timer bars
-------------------------------------------------------------------------------
local ART_KEYS = { "BorderLeft", "BorderRight", "BorderMid", "BarFrame", "IconBG", "BarBG" }
local barOrig = U.WeakTable()     -- statusbar -> { tex, r, g, b, a }
local barArt = U.WeakTable()      -- statusbar -> { textures we hid }
local barGen = U.WeakTable()      -- statusbar -> gen its texture / art / backdrop were applied in

local function StyleBar(holder, on, isTimer)
    local bar = holder.Bar or holder
    if not (bar and bar.SetStatusBarTexture) then return end
    local cfg = DB().bars
    local want = on and cfg.style
    local label = (bar.Label) or holder.Label
    if label then StyleFont(label, "bar") end
    if want then
        -- texture, art and backdrop: once per style generation (pooled bars
        -- keep them); colors + icon crop on every pass like the rest of the skin
        if barGen[bar] ~= gen then
            barGen[bar] = gen
            if not barOrig[bar] then
                local st = bar:GetStatusBarTexture()
                local r, g, b, a = bar:GetStatusBarColor()
                barOrig[bar] = { tex = st and st:GetTexture(), r = r, g = g, b = b, a = a }
            end
            local tex = (cfg.texture and cfg.texture ~= "") and GUI.Media:Statusbar(cfg.texture) or T:Statusbar()
            bar:SetStatusBarTexture(tex)
            -- Blizzard art: named borders + anonymous background fills
            local art = barArt[bar]
            if not art then
                art = {}
                local fill = bar:GetStatusBarTexture()
                for _, k in ipairs(ART_KEYS) do
                    if bar[k] then art[#art + 1] = bar[k] end
                end
                for _, rg in ipairs({ bar:GetRegions() }) do
                    if rg.IsObjectType and rg:IsObjectType("Texture") and rg ~= fill and rg ~= bar.Icon
                        and rg:GetDrawLayer() == "BACKGROUND" then
                        art[#art + 1] = rg
                    end
                end
                barArt[bar] = art
            end
            for _, t in ipairs(art) do HideArt(t, true) end
            GUI:CreateBackdrop(bar)
            local d = GUI:GetBackdrop(bar)
            d.bg:Show()
            GUI:SetBackdropColor(bar, QT.Color(cfg.bg))
            GUI:SetBorderSize(bar, cfg.border or 0)
            GUI:SetBorderColor(bar, 0, 0, 0, 1)
        end
        if isTimer then
            bar:SetStatusBarColor(QT.Color(cfg.timer))
        else
            local r, g, b = QT.ModeColor(cfg.color, cfg.custom)
            bar:SetStatusBarColor(r, g, b, 1)
        end
        IconCrop(bar.Icon, true)
    elseif barOrig[bar] then
        local o = barOrig[bar]
        barOrig[bar] = nil
        barGen[bar] = nil
        if o.tex then bar:SetStatusBarTexture(o.tex) end
        if o.r then bar:SetStatusBarColor(o.r, o.g, o.b, o.a or 1) end
        for _, t in ipairs(barArt[bar] or {}) do HideArt(t, false) end
        local d = GUI:GetBackdrop(bar)
        if d then
            d.bg:Hide()
            GUI:SetBorderSize(bar, 0)
        end
        IconCrop(bar.Icon, false)
    end
end

local function StyleBars(m, on)
    if type(m.usedProgressBars) == "table" then
        for _, pb in pairs(m.usedProgressBars) do
            if type(pb) == "table" and pb.GetObjectType then StyleBar(pb, on, false) end
        end
    end
    if type(m.usedTimerBars) == "table" then
        for _, tb in pairs(m.usedTimerBars) do
            if type(tb) == "table" and tb.GetObjectType then StyleBar(tb, on, true) end
        end
    end
end

-------------------------------------------------------------------------------
-- Sweep (deferred, one frame after Blizzard's layout). Full: every module;
-- partial: only the modules whose Update / AddBlock fired. The per-module
-- callbacks are hoisted (no closures per pass); sweepOn / sweepOtf / sweepPx
-- hold the state of the running pass.
-------------------------------------------------------------------------------
function QT:SkinBlock(block, on)
    self:QuickStyleBlock(block)
    TitleWrap(block.HeaderText, on)
    StylePOI(block, on)
    TypeIcon(block, on)
    if on then HookHover(block) end
end

local sweepOn, sweepOtf, sweepPx = false, nil, 1

local function SweepBlock(block)
    QT:SkinBlock(block, sweepOn)
end

local function SweepModule(m)
    local header = m.Header
    if header then
        QT:StyleHeader(header)
        local visible = m:IsShown() and (m.hasContents and true or false)
        Divider(header, sweepOtf, DividerWanted(header, visible), sweepPx)
    end
    if not QT.IsWidgetModule(m) then
        QT.EachBlock(m, SweepBlock)
        StyleBars(m, sweepOn)
        StyleRightEdge(m, sweepOn)
    end
end

-- dirty: nil = every module, else a set { module = true }
function QT:Sweep(dirty)
    local otf = self.Frame()
    if not otf then return end
    local on = On()
    sweepOn, sweepOtf, sweepPx = on, otf, GUI:Pixel(otf)
    self:ApplyMainHeader()
    if otf.Header then
        Divider(otf.Header, otf, DividerWanted(otf.Header, otf:IsShown() and not mainHidden), sweepPx)
    end
    if dirty then
        for m in pairs(dirty) do
            if type(m) == "table" and m.GetObjectType then SweepModule(m) end
        end
    else
        self.EachModule(SweepModule)
    end
    sweepOtf = nil
    self:UpdateBackground()
    if not self:IsEnabled() then
        -- module off: POI buttons that went back to Blizzard's pool
        for pb in pairs(poiState) do RestorePOI(pb) end
    end
    -- click-through: both callers run UpdateVisibility right after the sweep
end
