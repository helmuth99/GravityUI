-------------------------------------------------------------------------------
-- GravityUI - Bags: window frame + layout engine (shared by bags and bank)
--
--   local win = B:NewWindow({
--       key = "Bags", name = "GravityUIBags", title = "Bags",
--       mover = { "BOTTOMRIGHT", "BOTTOMRIGHT", -60, 120 },
--       settings = function() return B.DB() end,      -- columns / iconSize / spacing / scale / flow / maxHeight / locked
--       collect = function(win) return sections end,  -- { { key, title, entries = { { w, rec, ctx } } } }
--   })
-- Window parts: header (title, search, icon buttons), optional bar row
-- (bag bar / bank tabs), scrolling content, footer (money, currencies, free
-- slots, buttons). Positioned through an Edit Mode mover; the window is
-- anchored to the mover with the mover's point, so it grows away from it.
-------------------------------------------------------------------------------
local _, GUI = ...
local B = GUI:GetModule("Bags")
if not B then return end

local U, T, W = GUI.Utils, GUI.Theme, GUI.Widgets
local S = B.Slots
local math, ipairs, pairs, type = math, ipairs, pairs, type

local HEADER_H, FOOTER_H, BTN = 30, 24, 20

local Win = {}
Win.__index = Win
B.WindowMethods = Win

-------------------------------------------------------------------------------
-- Small widgets
-------------------------------------------------------------------------------
local function Tip(frame, title, text)
    frame:HookScript("OnEnter", function(self)
        local t1 = type(title) == "function" and title() or title
        if not t1 then return end
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(t1, 1, 1, 1)
        local t2 = type(text) == "function" and text() or text
        if t2 then GameTooltip:AddLine(t2, 0.75, 0.77, 0.8, true) end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", GameTooltip_Hide)
end
B.Tip = Tip

-- flat glyph button (white glyphs of Media\Icons tinted: dim, hover / active = accent)
-- icon = glyph name ("gear" -> Media\Icons\bags_gear) or a texture path
function B.Glyph(name)
    if type(name) == "string" and not name:find("\\") then return GUI.mediaPath .. "Icons\\bags_" .. name end
    return name
end

function B.IconButton(parent, icon, title, text, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(BTN, BTN)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local t = b:CreateTexture(nil, "ARTWORK")
    t:SetPoint("TOPLEFT", 2, -2)
    t:SetPoint("BOTTOMRIGHT", -2, 2)
    t:SetTexture(B.Glyph(icon))
    local active, hover = false, false
    local function Paint()
        if active or hover then
            t:SetVertexColor(T:Accent())
        else
            t:SetVertexColor(T:Color("textDim"))
        end
    end
    T:Bind(b, function() Paint() end, "style")
    b:SetScript("OnEnter", function() hover = true Paint() end)
    b:SetScript("OnLeave", function() hover = false Paint() end)
    b:SetScript("OnMouseDown", function() t:SetPoint("TOPLEFT", 3, -3) t:SetPoint("BOTTOMRIGHT", -1, 1) end)
    b:SetScript("OnMouseUp", function() t:SetPoint("TOPLEFT", 2, -2) t:SetPoint("BOTTOMRIGHT", -2, 2) end)
    b:SetScript("OnClick", function(self, mouse)
        PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856)
        onClick(self, mouse)
    end)
    Tip(b, title, text)
    local api = { frame = b, icon = t }
    function api:SetActive(on)
        active = on and true or false
        Paint()
    end
    return api
end

-- flat text button (footer)
function B.TextButton(parent, text, onClick, width)
    local b = W:Button(parent, text, width or 80, 18, onClick)
    return b
end

-------------------------------------------------------------------------------
-- Window construction
-------------------------------------------------------------------------------
function B:NewWindow(def)
    local win = setmetatable({ def = def, key = def.key, widgets = {}, titles = {}, placed = {}, dirty = true }, Win)

    local f = CreateFrame("Frame", def.name, UIParent)
    f:SetFrameStrata("MEDIUM")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetSize(300, 200)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    f:Hide()
    GUI:CreateBackdrop(f, { shadow = true })
    win.frame = f

    -- header ------------------------------------------------------------------
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    header:SetHeight(HEADER_H)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() win:StartDrag() end)
    header:SetScript("OnDragStop", function() win:StopDrag() end)
    win.header = header
    local title = header:CreateFontString(nil, "OVERLAY")
    title:SetFontObject(GameFontNormal)   -- a font before any SetText (restyled later)
    title:SetPoint("LEFT", 10, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText(def.title or "")
    win.title = title
    local accent = header:CreateTexture(nil, "ARTWORK")
    accent:SetTexture(GUI.Media.tex.white)
    accent:SetPoint("BOTTOMLEFT", 1, 0)
    accent:SetPoint("BOTTOMRIGHT", -1, 0)
    accent:SetHeight(1)
    win.accent = accent

    local close = W:CloseButton(header, function() win:Hide() end)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -4, 0)
    win.close = close
    win.headerButtons = {}
    win.lastHeader = close

    -- search ------------------------------------------------------------------
    local sb = CreateFrame("EditBox", nil, header)
    sb:SetAutoFocus(false)
    sb:SetHeight(20)
    sb:SetTextInsets(20, 6, 0, 0)
    sb:SetMaxLetters(80)
    GUI:CreateBackdrop(sb)
    local mag = sb:CreateTexture(nil, "OVERLAY")
    mag:SetAtlas("common-search-magnifyingglass")
    mag:SetSize(12, 12)
    mag:SetPoint("LEFT", 5, 0)
    mag:SetAlpha(0.7)
    local ph = sb:CreateFontString(nil, "OVERLAY")
    ph:SetFontObject(GameFontDisableSmall)
    ph:SetPoint("LEFT", 20, 0)
    ph:SetText(SEARCH or "Search")
    win.search, win.searchHint = sb, ph
    sb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    sb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    sb:SetScript("OnTextChanged", function(self, user)
        local text = self:GetText() or ""
        ph:SetShown(text == "" and not self:HasFocus())
        if user then B:SetSearch(text, win) end
    end)
    sb:SetScript("OnEditFocusGained", function() ph:Hide() end)
    sb:SetScript("OnEditFocusLost", function(self) ph:SetShown((self:GetText() or "") == "") end)
    Tip(sb, SEARCH or "Search", "Name, type or Blizzard search terms (e.g. \"boe\", \"reagent\"). Shared by bags and bank.")

    -- bar row (bag bar / bank tabs) ---------------------------------------------
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, 0)
    bar:SetHeight(1)
    bar:Hide()
    win.bar = bar

    -- content -------------------------------------------------------------------
    local sf, content = W:ScrollArea(f)
    win.scroll, win.content = sf, content

    -- footer --------------------------------------------------------------------
    local footer = CreateFrame("Frame", nil, f)
    footer:SetPoint("BOTTOMLEFT")
    footer:SetPoint("BOTTOMRIGHT")
    footer:SetHeight(FOOTER_H)
    win.footer = footer
    local money = CreateFrame("Button", nil, footer)
    money:SetHeight(FOOTER_H)
    money:SetPoint("LEFT", 8, 0)
    local mtext = money:CreateFontString(nil, "OVERLAY")
    mtext:SetFontObject(GameFontHighlightSmall)   -- a font before any SetText
    mtext:SetPoint("LEFT")
    win.money, win.moneyText = money, mtext
    money:SetScript("OnEnter", function(self) win:MoneyTooltip(self) end)
    money:SetScript("OnLeave", GameTooltip_Hide)
    local free = footer:CreateFontString(nil, "OVERLAY")
    free:SetFontObject(GameFontHighlightSmall)   -- a font before any SetText
    free:SetPoint("RIGHT", -8, 0)
    win.freeText = free
    win.currencies = {}
    win.footerButtons = {}

    -- behaviour -------------------------------------------------------------------
    f:SetScript("OnShow", function()
        PlaySound(SOUNDKIT and SOUNDKIT.IG_BACKPACK_OPEN or 862)
        win:Anchor()
        win:Refresh(win.styleDirty and "all" or "items", true)
        if def.onShow then def.onShow(win) end
    end)
    f:SetScript("OnHide", function()
        PlaySound(SOUNDKIT and SOUNDKIT.IG_BACKPACK_CLOSE or 863)
        if win.search:HasFocus() then win.search:ClearFocus() end
        if def.onHide then def.onHide(win) end
    end)
    if def.name then tinsert(UISpecialFrames, def.name) end

    -- mover -------------------------------------------------------------------
    win.holder = GUI:CreateMover(def.key, def.moverLabel or def.title, 300, 200, def.mover)
    if B.EditTabs then GUI:SetMoverSettings(def.key, B.EditTabs(def.key)) end

    win:ApplyStyle()
    return win
end

-------------------------------------------------------------------------------
-- Header / footer extensions
-------------------------------------------------------------------------------
function Win:AddHeaderButton(icon, title, text, onClick)
    local b = B.IconButton(self.header, icon, title, text, onClick)
    b.frame:SetPoint("RIGHT", self.lastHeader, "LEFT", -4, 0)
    self.lastHeader = b.frame
    self.headerButtons[#self.headerButtons + 1] = b
    return b
end

function Win:AddFooterButton(text, onClick, width)
    local b = B.TextButton(self.footer, text, onClick, width)
    b:Hide()
    self.footerButtons[#self.footerButtons + 1] = b
    return b
end

-------------------------------------------------------------------------------
-- Position: anchored to the mover holder with the mover's own point
-------------------------------------------------------------------------------
local function MoverPoint(key, default)
    local pos = GUI.db and GUI.db.profile.movers[key]
    if type(pos) == "table" then
        return pos.point or pos[1] or "CENTER"
    end
    return default and default[1] or "CENTER"
end

function Win:Anchor()
    local p = MoverPoint(self.key, self.def.mover)
    local f = self.frame
    f:ClearAllPoints()
    f:SetPoint(p, self.holder, p, 0, 0)
end

-- drag the window directly (unless locked): moves the mover holder and
-- stores the new offsets for the mover's point
function Win:StartDrag()
    local s = self.def.settings()
    if s.locked or GUI:IsUnlocked() then return end
    local h = self.holder
    h:SetMovable(true)
    h:StartMoving()
    self.dragging = true
end

local function Corner(frame, point)
    local l, b, w, h = frame:GetRect()
    if not l then return nil end
    local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    l, b, w, h = l * s, b * s, w * s, h * s
    local x = (point:find("LEFT") and l) or (point:find("RIGHT") and (l + w)) or (l + w / 2)
    local y = (point:find("TOP") and (b + h)) or (point:find("BOTTOM") and b) or (b + h / 2)
    return x, y
end

function Win:StopDrag()
    if not self.dragging then return end
    self.dragging = false
    local h = self.holder
    h:StopMovingOrSizing()
    h:SetUserPlaced(false)
    local p = MoverPoint(self.key, self.def.mover)
    local hx, hy = Corner(h, p)
    local ux, uy = Corner(UIParent, p)
    if not (hx and ux) then return end
    local px = GUI:Pixel(UIParent)
    local pos = { point = p, rel = "UIParent", relPoint = p, auto = false,
                  x = U.Round(U.Round((hx - ux) / px) * px, 4), y = U.Round(U.Round((hy - uy) / px) * px, 4) }
    GUI.db.profile.movers[self.key] = pos
    h:ClearAllPoints()
    h:SetPoint(p, UIParent, p, pos.x, pos.y)
    self:Anchor()
    GUI:Fire("MOVER_MOVED", self.key)
    GUI:NotifySettingsChanged()
end

-------------------------------------------------------------------------------
-- Style (theme / color overrides / fonts)
-------------------------------------------------------------------------------
function Win:ApplyStyle()
    local db = B.DB()
    local bg, border = B:Colors()
    local f = self.frame
    GUI:SetBackdropColor(f, bg[1], bg[2], bg[3], bg[4] or 0.94)
    GUI:SetBorderColor(f, border[1], border[2], border[3], border[4] or 1)
    GUI:SetShadowShown(f, T:Get().shadows)
    local r, g, b = T:Accent()
    self.accent:SetVertexColor(r, g, b, 0.6)
    B.ApplyFont(self.title, { font = db.titleFont and db.titleFont.font, outline = db.titleFont and db.titleFont.outline,
                              size = ((db.titleFont and db.titleFont.size) or 12) + 1 })
    self.title:SetTextColor(T:Color("text"))
    local sb = self.search
    local pr, pg, pb, pa = T:Color("panelLight")
    GUI:SetBackdropColor(sb, pr, pg, pb, pa)
    GUI:SetBorderColor(sb, T:Color("border"))
    T:ApplyFont(sb, 11, nil, "text")
    T:ApplyFont(self.searchHint, 11, nil, "textDim")
    T:ApplyFont(self.moneyText, 12, nil, "text")
    T:ApplyFont(self.freeText, 11, nil, "textDim")
    for _, fs in ipairs(self.titles) do self:StyleTitle(fs) end
    for _, c in ipairs(self.currencies) do T:ApplyFont(c.text, 11, nil, "text") end
end

function Win:StyleTitle(fs)
    local db = B.DB()
    B.ApplyFont(fs, db.titleFont)
    if db.titleAccent then
        fs:SetTextColor(T:Accent())
    else
        fs:SetTextColor(T:Color("text"))
    end
end

-------------------------------------------------------------------------------
-- Widgets of this window
-------------------------------------------------------------------------------
local function Key(bag, slot) return bag * 1000 + slot end

function Win:Widget(bag, slot, create)
    local k = Key(bag, slot)
    local w = self.widgets[k]
    if not w and create then
        w = S:Create(self.content, bag, slot, { tag = self.key, preClick = self.def.preClick })
        if w then
            self.widgets[k] = w
            w.holder:Hide()
        end
    end
    return w
end

-- create every widget of the given containers (out of combat)
function Win:EnsureWidgets(bags)
    if InCombatLockdown() then return end
    for _, bag in ipairs(bags) do
        for slot = 1, B.Data:NumSlots(bag) do self:Widget(bag, slot, true) end
    end
end

-------------------------------------------------------------------------------
-- Layout
-------------------------------------------------------------------------------
local function TitleHeight(db)
    return ((db.titleFont and db.titleFont.size) or 12) + 8
end

function Win:TitleString(i)
    local fs = self.titles[i]
    if not fs then
        fs = self.content:CreateFontString(nil, "OVERLAY")
        fs:SetFontObject(GameFontHighlightSmall)   -- a font before any SetText
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        self:StyleTitle(fs)
        self.titles[i] = fs
    end
    return fs
end

-- sections: { { title = string|nil, entries = { { w, rec, ctx } }, minCells = n } }
function Win:Layout(sections, s)
    local db = B.DB()
    s = s or self.def.settings()
    local size = math.floor(tonumber(s.iconSize) or 36)
    local sp = math.floor(tonumber(s.spacing) or 4)
    local cols = math.max(4, math.floor(tonumber(s.columns) or 12))
    local cell = size + sp
    local width = cols * cell - sp
    local hasTitles = false
    for _, sec in ipairs(sections) do if sec.title and #sec.entries > 0 then hasTitles = true break end end
    local titleH = hasTitles and TitleHeight(db) or 0
    local gapX = math.max(10, sp * 3)
    local gapY = math.max(6, sp * 2)
    local flow = s.flow ~= false and hasTitles

    local placed = {}
    local x, y, rowH = 0, 0, 0
    local titleIdx = 0
    if not self.probe then
        self.probe = self.content:CreateFontString(nil, "OVERLAY")
        self.probe:SetFontObject(GameFontHighlightSmall)   -- a font before any SetText
        self.probe:Hide()
    end
    local probe = self.probe
    B.ApplyFont(probe, db.titleFont)
    for _, sec in ipairs(sections) do
        local n = #sec.entries
        if n > 0 then
            local wCells = cols
            if flow then
                local need = n
                if sec.title then
                    probe:SetText(sec.title)
                    local tw = (probe.GetUnboundedStringWidth and probe:GetUnboundedStringWidth() or probe:GetStringWidth()) + 4
                    need = math.max(need, math.ceil((tw + sp) / cell))
                end
                wCells = math.min(cols, math.max(need, sec.minCells or 1))
            end
            local secW = wCells * cell - sp
            if x > 0 and x + secW > width + 0.5 then
                y = y + rowH + gapY
                x, rowH = 0, 0
            end
            local rows = math.ceil(n / wCells)
            local secTitleH = sec.title and titleH or 0
            if sec.title then
                titleIdx = titleIdx + 1
                local fs = self:TitleString(titleIdx)
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -y)
                fs:SetWidth(secW)
                fs:SetText(sec.title)
                fs:Show()
            end
            for i, e in ipairs(sec.entries) do
                local col = (i - 1) % wCells
                local row = math.floor((i - 1) / wCells)
                local w = e.w
                if w.size ~= size then S:Style(w, size, db) end
                w.holder:ClearAllPoints()
                w.holder:SetPoint("TOPLEFT", self.content, "TOPLEFT", x + col * cell, -(y + secTitleH + row * cell))
                w.holder:Show()
                S:Update(w, e.rec, e.ctx, db)
                if e.free then
                    S:SetFreeCount(w, e.free, e.freeKind)
                elseif w.freeHit then
                    w.freeHit:Hide()
                end
                placed[w] = true
            end
            local h = secTitleH + rows * cell - sp
            if h > rowH then rowH = h end
            if flow then
                x = x + secW + gapX
            else
                y = y + rowH + gapY
                x, rowH = 0, 0
            end
        end
    end
    local height = y + rowH
    if height < size then height = size end
    for i = titleIdx + 1, #self.titles do self.titles[i]:Hide() end
    for _, w in pairs(self.widgets) do
        if not placed[w] then
            w.holder:Hide()
            w.rec = nil
        end
    end
    self.placed = placed
    self:Resize(width, height, s)
end

function Win:Resize(width, height, s)
    local pad = B.DB().padding or 8
    local barH = self.bar:IsShown() and self.bar:GetHeight() or 0
    local chrome = HEADER_H + barH + FOOTER_H + pad * 2
    local maxH = UIParent:GetHeight() * U.Clamp((tonumber(s.maxHeight) or 80) / 100, 0.3, 1) / (s.scale or 1)
    local visible = math.min(height, math.max(80, maxH - chrome))
    local scrolls = height > visible + 0.5
    local extra = scrolls and 10 or 0          -- room for the scroll bar right of the icons
    local f = self.frame
    f:SetScale(U.Clamp(tonumber(s.scale) or 1, 0.5, 2))
    local minW = self.minWidth or 260
    local fw = math.max(width + pad * 2 + extra, minW)
    f:SetSize(fw, chrome + visible)
    local sf = self.scroll
    sf:ClearAllPoints()
    sf:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -(HEADER_H + barH + pad))
    sf:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, FOOTER_H + pad)
    -- not scrolling: the content stays a bit lower than the scroll frame, so
    -- rounding never shows the scroll bar over the right column
    self.content:SetSize(fw - pad * 2 - extra, scrolls and height or math.max(1, visible - 2))
    if sf.ScrollTo then sf:ScrollTo(sf:GetVerticalScroll()) end
    -- search box fills the space between title and buttons
    local sb = self.search
    sb:ClearAllPoints()
    local tw = (self.title:GetStringWidth() or 40) + 18
    sb:SetPoint("LEFT", self.header, "LEFT", tw, 0)
    sb:SetPoint("RIGHT", self.lastHeader, "LEFT", -6, 0)
    GUI:SetMoverSize(self.key, fw * f:GetScale(), (chrome + visible) * f:GetScale())
    self:LayoutFooter()
end

-------------------------------------------------------------------------------
-- Footer: money, tracked currencies, free slots, buttons
-------------------------------------------------------------------------------
function Win:MoneyTooltip(owner)
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, owner) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(owner, "ANCHOR_TOPLEFT")
    B:GoldTooltip(GameTooltip)
    if self.def.moneyTooltip then self.def.moneyTooltip(self, GameTooltip) end
    GameTooltip:Show()
end

local function CurrencyWidget(win, i)
    local c = win.currencies[i]
    if c then return c end
    local b = CreateFrame("Button", nil, win.footer)
    b:SetHeight(FOOTER_H)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(14, 14)
    icon:SetPoint("LEFT")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local text = b:CreateFontString(nil, "OVERLAY")
    text:SetFontObject(GameFontHighlightSmall)   -- a font before any SetText
    text:SetPoint("LEFT", icon, "RIGHT", 3, 0)
    T:ApplyFont(text, 11, nil, "text")
    c = { frame = b, icon = icon, text = text }
    b:SetScript("OnEnter", function(self)
        if not c.id then return end
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if GameTooltip.SetCurrencyByID then
            GameTooltip:SetCurrencyByID(c.id)
        else
            GameTooltip:AddLine(c.name or "")
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    win.currencies[i] = c
    return c
end

function Win:LayoutFooter()
    local db = B.DB()
    local footer = self.footer
    local x = 8
    if db.showMoney ~= false and not self.def.noMoney then
        self.moneyText:SetText(B.Money(GetMoney()))
        self.money:SetWidth(self.moneyText:GetStringWidth() + 2)
        self.money:Show()
        x = x + self.money:GetWidth() + 12
    else
        self.money:Hide()
    end
    -- right side: free slots, then buttons (right to left)
    local right = 8
    local freeTxt = self.def.freeText and self.def.freeText(self) or ""
    self.freeText:SetText(freeTxt)
    if freeTxt ~= "" then right = right + self.freeText:GetStringWidth() + 10 end
    local hit = self.freeHit
    if not hit then
        hit = CreateFrame("Frame", nil, footer)
        hit:EnableMouse(true)
        hit:SetScript("OnEnter", function(h)
            if not self.def.freeTip then return end
            if GUI.is122 and not GUI.TooltipUsable(GameTooltip, h) then return end   -- 12.2: protected tooltip / owner in combat
            GameTooltip:SetOwner(h, "ANCHOR_TOPRIGHT")
            self.def.freeTip(self, GameTooltip)
            GameTooltip:Show()
        end)
        hit:SetScript("OnLeave", GameTooltip_Hide)
        self.freeHit = hit
    end
    hit:ClearAllPoints()
    hit:SetPoint("RIGHT", self.freeText, "RIGHT", 2, 0)
    hit:SetSize(self.freeText:GetStringWidth() + 4, FOOTER_H)
    hit:SetShown(freeTxt ~= "")
    for _, b in ipairs(self.footerButtons) do
        if b:IsShown() then
            b:ClearAllPoints()
            b:SetPoint("RIGHT", footer, "RIGHT", -right, 0)
            right = right + b:GetWidth() + 6
        end
    end
    -- currencies in the remaining space
    local n = 0
    local CI = C_CurrencyInfo
    local avail = footer:GetWidth() - right - x
    if db.showCurrencies ~= false and not self.def.noCurrencies and CI and CI.GetBackpackCurrencyInfo then
        for i = 1, 10 do
            local ok, info = pcall(CI.GetBackpackCurrencyInfo, i)
            if not ok or not info then break end
            local c = CurrencyWidget(self, i)
            c.id, c.name = info.currencyTypesID, info.name
            c.icon:SetTexture(info.iconFileID)
            local q = B.Safe(info.quantity) or 0
            c.text:SetText(BreakUpLargeNumbers and BreakUpLargeNumbers(q) or tostring(q))
            local cw = 18 + c.text:GetStringWidth()
            if cw > avail then break end
            c.frame:SetWidth(cw)
            c.frame:ClearAllPoints()
            c.frame:SetPoint("LEFT", footer, "LEFT", x, 0)
            c.frame:Show()
            x = x + cw + 10
            avail = avail - cw - 10
            n = i
        end
    end
    for i = n + 1, #self.currencies do self.currencies[i].frame:Hide() end
end

function Win:UpdateFooter()
    if self.frame:IsShown() then self:LayoutFooter() end
end

-------------------------------------------------------------------------------
-- Refresh pipeline
-------------------------------------------------------------------------------
function Win:Refresh(kind, force)
    if not self.frame:IsShown() then
        self.dirty = true
        if kind == "style" or kind == "all" then self.styleDirty = true end
        return
    end
    if kind == "style" or kind == "all" or self.styleDirty then
        self.styleDirty = nil
        self:Anchor()
        self:ApplyStyle()
        local db = B.DB()
        local size = self.def.settings().iconSize
        for _, w in pairs(self.widgets) do S:Style(w, size, db) end
    end
    self.dirty = false
    local sections = self.def.collect(self)
    self:Layout(sections)
    if self.def.afterRefresh then self.def.afterRefresh(self, kind, force) end
end

function Win:Show() self.frame:Show() end
function Win:Hide() self.frame:Hide() end
function Win:IsShown() return self.frame:IsShown() end
function Win:Toggle() if self:IsShown() then self:Hide() else self:Show() end end

function Win:UpdateLock(bag, slot)
    local w = self.widgets[Key(bag, slot)]
    if w and self.placed[w] then S:UpdateLock(w) end
end

function Win:UpdateCooldowns()
    if not self.frame:IsShown() then return end
    for w in pairs(self.placed) do S:UpdateCooldown(w) end
end

function Win:UpdateSearch()
    if not self.frame:IsShown() then return end
    for w in pairs(self.placed) do S:UpdateSearch(w) end
end

function Win:SetMarkMode(on)
    self.markMode = on and true or false
    for _, w in pairs(self.widgets) do
        if on or w.mark then S:SetMarkMode(w, on) end
    end
end

-------------------------------------------------------------------------------
-- Search (Blizzard's item search: shared by every bag window)
-------------------------------------------------------------------------------
function B:SetSearch(text, from)
    text = text or ""
    self.searchText = text
    if C_Container and C_Container.SetItemSearch then C_Container.SetItemSearch(text) end
    for _, w in ipairs(self.windows) do
        if w ~= from and w.search and (w.search:GetText() or "") ~= text then
            w.search:SetText(text)
        end
    end
end

function B:ClearSearch()
    if (self.searchText or "") ~= "" then self:SetSearch("") end
end

-- only a real search dims items (Blizzard may flag containers as filtered otherwise)
function B:SearchActive()
    return (self.searchText or "") ~= ""
end
