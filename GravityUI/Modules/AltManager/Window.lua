-------------------------------------------------------------------------------
-- GravityUI - Alt Manager: dashboard window
--
-- Two layouts (option "Layout"):
--   columns (default, v1 style)  characters side by side in a sticky header
--               (class colored name, spec icon, item level), data as rows
--               below grouped in sections (Character, Great Vault, Prey,
--               Delves, Mythic+, Raids, Currencies) with a sticky label
--               column. Drag a character header to reorder.
--   rows        one row per character, data as sortable columns.
-- Both: horizontal scroll (Shift + wheel, header wheel, slim bar), vertical
-- scroll by rows (only the visible rows exist), per-cell tooltips, title bar
-- buttons, footer with totals, resize grip.
--
-- Dungeon teleports: a single SecureActionButton parented to UIParent is laid
-- over the hovered dungeon header / label out of combat (right-click =
-- teleport, left-click = sort). It is never a child of / anchored to the
-- dashboard, so the window stays a plain frame (closable with Escape in combat).
-------------------------------------------------------------------------------
local _, GUI = ...
local AM = GUI:GetModule("AltManager")
if not AM then return end

local W = GUI.Widgets
local T = GUI.Theme
local Cols = AM.Columns
local floor, max, min = math.floor, math.max, math.min

local Win = { rows = {}, headers = {}, caps = {}, seps = {}, crows = {}, cheads = {}, colbgs = {},
              lines = {}, offset = 0, scrollX = 0, fontVer = 1 }
AM.Window = Win

local ICON = GUI.mediaPath .. "DamageMeter\\"
local NAME_W, LABEL_W, PAD, BAR = 176, 196, 10, 5
local GROUP_H, HEAD_H, TITLE_H, FOOT_H = 18, 26, 44, 30
local f

local function DB() return AM:DB() end
local function RowH() return DB().density == "compact" and 20 or 27 end
local function HeaderH() return (DB().groupBand and GROUP_H or 0) + HEAD_H end
local function Mode() return DB().layout == "rows" and "rows" or "columns" end
local function CharW() return DB().density == "compact" and 104 or 124 end
local function CHeadH() return DB().density == "compact" and 36 or 44 end

-------------------------------------------------------------------------------
-- Fonts (per-text overrides; applied before any SetText)
-------------------------------------------------------------------------------
local function EnsureFont(fs, which)
    if fs.amVer == Win.fontVer and fs.amWhich == which then return end
    local cfg = DB().fonts[which] or {}
    T:ApplyTextFont(fs, cfg, cfg.size or 12, nil, "text")
    fs.amVer, fs.amWhich = Win.fontVer, which
end

local function NewText(parent, which, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    EnsureFont(fs, which)
    fs:SetJustifyH(justify or "CENTER")
    fs:SetWordWrap(false)
    return fs
end

-------------------------------------------------------------------------------
-- Small widgets
-------------------------------------------------------------------------------
local function IconButton(parent, icon, tip, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(24, 24)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetSize(16, 16)
    b.tex:SetPoint("CENTER")
    b.tex:SetTexture(ICON .. icon)
    T:Bind(b, function(_, th) b.tex:SetVertexColor(th:Color("textDim")) end, "style")
    b:SetScript("OnEnter", function(self)
        self.tex:SetVertexColor(T:Accent())
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(type(tip) == "function" and tip() or tip, 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        self.tex:SetVertexColor(T:Color("textDim"))
        GameTooltip:Hide()
    end)
    b:SetScript("OnClick", function(self, button)
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        onClick(self, button)
    end)
    b:SetFrameLevel(parent:GetFrameLevel() + 5)
    return b
end

-- slim scrollbar: bar:Set(pos, range, visibleFraction); onDrag(pos)
local function SlimBar(parent, vertical, onDrag)
    local bar = CreateFrame("Frame", nil, parent)
    local track = W:Tex(bar, "BACKGROUND")
    track:SetAllPoints()
    local thumb = CreateFrame("Frame", nil, bar)
    thumb:EnableMouse(true)
    local tt = W:Tex(thumb, "ARTWORK")
    tt:SetAllPoints()
    T:Bind(bar, function(_, th)
        track:SetVertexColor(th:Color("panelLight"))
        local r, g, b = th:Accent()
        tt:SetVertexColor(r, g, b, 0.85)
    end, "style")
    bar.pos, bar.range, bar.len, bar.tl = 0, 0, 1, 1
    function bar:Set(pos, range, frac)
        if range <= 0 then self:Hide() return end
        self:Show()
        local len = vertical and self:GetHeight() or self:GetWidth()
        if not len or len <= 0 then len = 100 end
        local tl = max(18, len * min(1, frac))
        local off = (len - tl) * (pos / range)
        thumb:ClearAllPoints()
        if vertical then
            thumb:SetPoint("TOPLEFT", 0, -off)
            thumb:SetPoint("TOPRIGHT", 0, -off)
            thumb:SetHeight(tl)
        else
            thumb:SetPoint("TOPLEFT", off, 0)
            thumb:SetPoint("BOTTOMLEFT", off, 0)
            thumb:SetWidth(tl)
        end
        self.pos, self.range, self.len, self.tl = pos, range, len, tl
    end
    thumb:SetScript("OnMouseDown", function(self)
        local x, y = GetCursorPosition()
        local start = vertical and y or x
        local startPos = bar.pos
        local scale = self:GetEffectiveScale()
        self:SetScript("OnUpdate", function()
            local cx, cy = GetCursorPosition()
            local delta = ((vertical and (start - cy)) or (cx - start)) / scale
            local free = bar.len - bar.tl
            if free > 0 then onDrag(startPos + delta / free * bar.range) end
        end)
    end)
    thumb:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    thumb:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    return bar
end

-- sort chevron (two strokes) pointing up (asc) or down (desc)
local function Chevron(parent)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(8, 6)
    c.a = W:Tex(c, "OVERLAY")
    c.b = W:Tex(c, "OVERLAY")
    c.a:SetSize(5, 1.5)
    c.b:SetSize(5, 1.5)
    function c:SetDir(desc)
        local s = desc and 1 or -1
        self.a:ClearAllPoints(); self.a:SetPoint("CENTER", -1.6, 0); self.a:SetRotation(math.rad(-40 * s))
        self.b:ClearAllPoints(); self.b:SetPoint("CENTER", 1.6, 0); self.b:SetRotation(math.rad(40 * s))
    end
    function c:SetColor(r, g, b)
        self.a:SetVertexColor(r, g, b, 1)
        self.b:SetVertexColor(r, g, b, 1)
    end
    c:SetDir(true)
    c:Hide()
    return c
end

-------------------------------------------------------------------------------
-- Context menu (own themed popup)
-------------------------------------------------------------------------------
local menu, catcher
local MENU_W, MENU_ROW = 210, 22

local function CloseMenu()
    if menu then menu:Hide() end
    if catcher then catcher:Hide() end
end

local function MenuRow(i)
    local r = menu.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, menu)
    r:SetHeight(MENU_ROW)
    r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * MENU_ROW)
    r:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * MENU_ROW)
    r.hl = W:Tex(r, "BACKGROUND")
    r.hl:SetAllPoints()
    r.hl:Hide()
    r.text = W:Text(r, 12)
    r.text:SetPoint("LEFT", 8, 0)
    r.text:SetPoint("RIGHT", -8, 0)
    r:SetScript("OnEnter", function(self)
        if not self.item or self.item.header then return end
        local cr, cg, cb = T:Accent()
        self.hl:SetVertexColor(cr, cg, cb, 0.18)
        self.hl:Show()
    end)
    r:SetScript("OnLeave", function(self) self.hl:Hide() end)
    r:SetScript("OnClick", function(self)
        local it = self.item
        if not it or it.header then return end
        CloseMenu()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        if it.fn then it.fn() end
    end)
    menu.rows[i] = r
    return r
end

local function OpenMenu(items)
    if not menu then
        catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("FULLSCREEN_DIALOG")
        catcher:SetFrameLevel(1)
        catcher:RegisterForClicks("AnyUp")
        catcher:SetScript("OnClick", CloseMenu)
        catcher:Hide()
        menu = CreateFrame("Frame", nil, UIParent)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetFrameLevel(20)
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        GUI:Style(menu, "window")
        menu.rows = {}
        menu:Hide()
    end
    for _, r in ipairs(menu.rows) do r:Hide() end
    for i, it in ipairs(items) do
        local r = MenuRow(i)
        r.item = it
        r.text:SetText(it.text)
        if it.header then
            r.text:SetTextColor(T:Accent())
        elseif it.danger then
            r.text:SetTextColor(1, 0.45, 0.45)
        else
            r.text:SetTextColor(T:Color("text"))
        end
        r:Show()
    end
    menu:SetSize(MENU_W, #items * MENU_ROW + 8)
    local x, y = GetCursorPosition()
    local s = UIParent:GetEffectiveScale()
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s + 2, y / s - 2)
    catcher:Show()
    menu:Show()
end

-- shared Yes / No dialog (Widgets/Base.lua)
local function Confirm(text, fn)
    GUI.Widgets:Confirm(text, fn)
end

function Win:CharMenu(c)
    if not c then return end
    local key = c.key
    local cols = Mode() == "columns"
    local items = {
        { header = true, text = AM.ClassName(c) .. " |cff8a8f99- " .. (c.realm or "") .. "|r" },
        { text = c.hidden and "Show on the dashboard" or "Hide from the dashboard",
          fn = function() AM:SetHidden(key, not c.hidden) end },
        { text = cols and "Move left" or "Move up", fn = function() AM:MoveCharacter(key, -1) end },
        { text = cols and "Move right" or "Move down", fn = function() AM:MoveCharacter(key, 1) end },
        { text = "Remove character data", danger = true, fn = function()
            Confirm(("Remove all Alt Manager data of %s?\nThe character is added again when you log in on it."):format(c.name or key),
                function() AM:RemoveCharacter(key) end)
        end },
        { text = "Alt Manager settings", fn = function() AM:OpenOptions("characters") end },
    }
    OpenMenu(items)
end

-------------------------------------------------------------------------------
-- Teleport overlay (secure, out of combat only)
-------------------------------------------------------------------------------
local tp

local function HeaderTooltip(owner, col)
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, owner) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    if col.headerTip then
        local ok, err = pcall(col.headerTip, GameTooltip)
        if not ok then geterrorhandler()(err) end
    else
        GameTooltip:AddLine(col.label or "", 1, 1, 1)
    end
    GameTooltip:Show()
end

local function Teleporter()
    if tp then return tp end
    tp = CreateFrame("Button", "GravityUI_AltManagerTeleport", UIParent, "SecureActionButtonTemplate")
    tp:SetFrameStrata("DIALOG")
    tp:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    tp:SetAttribute("type2", "spell")
    tp:EnableMouseWheel(true)
    tp:HookScript("OnClick", function(self, button)
        if button == "LeftButton" and self.colKey then Win:SortBy(self.colKey) end
    end)
    tp:SetScript("OnEnter", function(self)
        if self.header then Win:HeaderHover(self.header, true) end
        if self.col then HeaderTooltip(self, self.col) end
    end)
    tp:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        if self.header then Win:HeaderHover(self.header, false) end
        Win:HideTeleport()
    end)
    tp:SetScript("OnMouseWheel", function(_, d)
        Win:HideTeleport()
        if Mode() == "columns" and not IsShiftKeyDown() then Win:ScrollRows(-d) else Win:ScrollX(-d * 60) end
    end)
    tp:Hide()
    return tp
end

-- last moment before the lockdown: protected frames can still be hidden
-- (registered only while the overlay is up)
local function TeleportRegen()
    if tp:IsShown() then tp:Hide() end
    GUI:UnregisterEvent("PLAYER_REGEN_DISABLED", tp)
end

function Win:ShowTeleport(header)
    local col = header.col
    if not (col and col.teleport) or InCombatLockdown() then return false end
    local l, b, w, h = header:GetLeft(), header:GetBottom(), header:GetWidth(), header:GetHeight()
    local clip = header.clip or self.colClip
    local cl, cr = clip:GetLeft(), clip:GetRight()
    if not (l and b and cl and cr) then return false end
    local left, right = max(l, cl), min(l + w, cr)
    if right - left < 6 then return false end
    local t = Teleporter()
    local s = header:GetEffectiveScale() / UIParent:GetEffectiveScale()
    t:ClearAllPoints()
    t:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * s, b * s)
    t:SetSize((right - left) * s, h * s)
    t:SetAttribute("spell2", col.teleport)
    t.colKey, t.col, t.header = col.key, col, header
    t:Show()
    GUI:RegisterEvent("PLAYER_REGEN_DISABLED", t, TeleportRegen)
    return true
end

function Win:HideTeleport()
    if tp and tp:IsShown() and not InCombatLockdown() then
        tp:Hide()
        tp.header, tp.col, tp.colKey = nil, nil, nil
        GUI:UnregisterEvent("PLAYER_REGEN_DISABLED", tp)
    end
end

-------------------------------------------------------------------------------
-- Construction
-------------------------------------------------------------------------------
function Win:Build()
    if f then return f end
    local db = DB()
    f = W:Window("GravityUI_AltManager", db.window.width or 1000, db.window.height or 460, "Alt Manager")
    self.frame = f
    f:SetResizable(true)
    if f.SetResizeBounds then f:SetResizeBounds(560, 220) end
    f.titleBar:SetHeight(TITLE_H)
    f.titleBar:HookScript("OnDragStop", function() Win:SavePosition() end)
    f:HookScript("OnShow", function() Win:OnShow() end)
    f:HookScript("OnHide", function() Win:OnHide() end)

    local sub = W:Text(f.titleBar, 11, "textDim")
    sub:SetPoint("LEFT", f.title, "RIGHT", 12, -1)
    self.subtitle = sub

    -- title bar buttons (right to left, next to the close button)
    local settings = IconButton(f.titleBar, "gear", "Settings", function() AM:OpenOptions() end)
    settings:SetPoint("RIGHT", f.close, "LEFT", -4, 0)
    local density = IconButton(f.titleBar, "width", function()
        return DB().density == "compact" and "Comfortable rows" or "Compact rows"
    end, function()
        local d = DB()
        d.density = (d.density == "compact") and "comfortable" or "compact"
        Win:Refresh(true)
        GUI:NotifySettingsChanged()
    end)
    density:SetPoint("RIGHT", settings, "LEFT", -2, 0)
    local layout = IconButton(f.titleBar, "menu", function()
        return Mode() == "columns" and "Characters as rows" or "Characters as columns"
    end, function()
        local d = DB()
        d.layout = (Mode() == "columns") and "rows" or "columns"
        Win:Refresh(true)
        GUI:NotifySettingsChanged()
    end)
    layout:SetPoint("RIGHT", density, "LEFT", -2, 0)
    local announce = IconButton(f.titleBar, "report", "Announce the keystones of all characters\n(group chat, else printed here)",
        function() if AM.Collect then AM.Collect:AnnounceAll() end end)
    announce:SetPoint("RIGHT", layout, "LEFT", -2, 0)
    local refresh = IconButton(f.titleBar, "reset", "Refresh this character's data", function()
        if AM.Collect and AM:IsEnabled() then AM.Collect:QueueAll(0, true) end
        AM:Refresh()
    end)
    refresh:SetPoint("RIGHT", announce, "LEFT", -2, 0)

    -- body
    local body = CreateFrame("Frame", nil, f)
    body:SetPoint("TOPLEFT", PAD, -(TITLE_H + 8))
    body:SetPoint("BOTTOMRIGHT", -PAD, FOOT_H)
    body:EnableMouseWheel(true)
    body:SetScript("OnMouseWheel", function(_, d)
        if IsShiftKeyDown() then Win:ScrollX(-d * 60) else Win:ScrollRows(-d * (IsControlKeyDown() and 5 or 1)) end
    end)
    GUI:CreateBackdrop(body)
    self.body = body

    local nameClip = CreateFrame("Frame", nil, body)
    nameClip:SetPoint("TOPLEFT", 1, -1)
    nameClip:SetPoint("BOTTOMLEFT", 1, BAR + 3)
    nameClip:SetWidth(NAME_W)
    nameClip:SetClipsChildren(true)
    self.nameClip = nameClip

    local colClip = CreateFrame("Frame", nil, body)
    colClip:SetPoint("TOPLEFT", nameClip, "TOPRIGHT", 0, 0)
    colClip:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -(BAR + 3), BAR + 3)
    colClip:SetClipsChildren(true)
    self.colClip = colClip

    local canvas = CreateFrame("Frame", nil, colClip)
    canvas:SetPoint("TOPLEFT")
    canvas:SetSize(10, 10)
    self.canvas = canvas

    -- name column header (sortable by name)
    local nh = CreateFrame("Button", nil, nameClip)
    nh:RegisterForClicks("LeftButtonUp")
    nh:SetPoint("TOPLEFT")
    nh:SetPoint("TOPRIGHT")
    nh.bg = W:Tex(nh, "BACKGROUND")
    nh.bg:SetAllPoints()
    nh.fs = NewText(nh, "header", "LEFT")
    nh.fs:SetPoint("BOTTOMLEFT", 10, 7)
    nh.arrow = Chevron(nh)
    nh.arrow:SetPoint("LEFT", nh.fs, "RIGHT", 5, 0)
    nh.col = Cols.NAME
    nh:SetScript("OnClick", function() Win:SortBy("name") end)
    nh:SetScript("OnEnter", function(self) Win:HeaderHover(self, true); HeaderTooltip(self, Cols.NAME) end)
    nh:SetScript("OnLeave", function(self) Win:HeaderHover(self, false); GameTooltip:Hide() end)
    self.nameHeader = nh

    -- characters-as-columns layout: top-left corner + drop marker for dragging
    local corner = CreateFrame("Frame", nil, nameClip)
    corner:SetPoint("TOPLEFT")
    corner:SetPoint("TOPRIGHT")
    corner:EnableMouse(true)
    corner.bg = W:Tex(corner, "BACKGROUND")
    corner.bg:SetAllPoints()
    corner.fs = NewText(corner, "header", "LEFT")
    corner.fs:SetPoint("TOPLEFT", 10, -8)
    corner.fs:SetPoint("RIGHT", -6, 0)
    corner.sub = W:Text(corner, 10, "textDim")
    corner.sub:SetPoint("TOPLEFT", corner.fs, "BOTTOMLEFT", 0, -4)
    corner.sub:SetPoint("RIGHT", -6, 0)
    corner:SetScript("OnEnter", function(self)
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Characters", 1, 1, 1)
        GameTooltip:AddLine("Drag a character header to change the order (custom order).", 0.85, 0.87, 0.9, true)
        GameTooltip:AddLine("Right-click a character: hide, remove, move left / right.", 0.85, 0.87, 0.9, true)
        GameTooltip:AddLine("Left-click a row label: sort the characters by it.", 0.85, 0.87, 0.9, true)
        GameTooltip:Show()
    end)
    corner:SetScript("OnLeave", function() GameTooltip:Hide() end)
    corner:Hide()
    self.corner = corner
    self.dropLine = W:Tex(canvas, "OVERLAY")
    self.dropLine:SetWidth(2)
    self.dropLine:Hide()
    -- header separators
    self.headLine = W:Tex(body, "OVERLAY")
    self.headLine:SetHeight(1)
    self.nameLine = W:Tex(body, "OVERLAY")
    self.nameLine:SetWidth(1)
    self.nameLine:SetPoint("TOPLEFT", nameClip, "TOPRIGHT", 0, 0)
    self.nameLine:SetPoint("BOTTOMLEFT", nameClip, "BOTTOMRIGHT", 0, 0)

    -- scrollbars
    self.vbar = SlimBar(body, true, function(pos) Win:SetOffset(floor(pos + 0.5)) end)
    self.vbar:SetWidth(BAR)
    self.vbar:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -2, BAR + 4)
    self.hbar = SlimBar(body, false, function(pos) Win:SetScrollX(pos) end)
    self.hbar:SetHeight(BAR)
    self.hbar:SetPoint("BOTTOMLEFT", colClip, "BOTTOMLEFT", 0, -(BAR + 1))
    self.hbar:SetPoint("BOTTOMRIGHT", colClip, "BOTTOMRIGHT", 0, -(BAR + 1))

    self.empty = W:Text(body, 12, "textDim")
    self.empty:SetPoint("CENTER", 0, -10)
    self.empty:SetJustifyH("CENTER")
    self.empty:Hide()

    -- footer
    self.footL = W:Text(f, 11, "textDim")
    self.footL:SetPoint("BOTTOMLEFT", PAD + 4, 10)
    self.footR = W:Text(f, 11, "textDim")
    self.footR:SetPoint("BOTTOMRIGHT", -30, 10)
    self.footR:SetJustifyH("RIGHT")
    self.footR:SetText("Right-click a name: options  ·  Shift + wheel: scroll sideways")

    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip.tex = grip:CreateTexture(nil, "OVERLAY")
    grip.tex:SetAllPoints()
    grip.tex:SetTexture(ICON .. "resize")
    grip.tex:SetAlpha(0.5)
    grip:SetScript("OnEnter", function(self) self.tex:SetAlpha(1) end)
    grip:SetScript("OnLeave", function(self) self.tex:SetAlpha(0.5) end)
    grip:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then f:StartSizing("BOTTOMRIGHT") end
    end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        Win:SavePosition()
        Win:Refresh(true)
    end)
    f:HookScript("OnSizeChanged", function()
        if f:IsShown() and Win.ctx then
            Win:Layout()
            Win:Render()
        end
    end)

    T:Bind(f, function(_, th)
        local pr, pg, pb = th:Color("panel")
        GUI:SetBackdropColor(body, pr, pg, pb, 0.55)
        GUI:SetBorderColor(body, th:Color("border"))
        local r, g, b = th:Accent()
        Win.headLine:SetVertexColor(r, g, b, 0.45)
        Win.nameLine:SetVertexColor(1, 1, 1, 0.06)
        nh.bg:SetVertexColor(pr, pg, pb, 0.9)
        corner.bg:SetVertexColor(pr, pg, pb, 0.9)
        Win.dropLine:SetVertexColor(r, g, b, 1)
        Win.fontVer = Win.fontVer + 1
        if f:IsShown() and Win.ctx then Win:Refresh(true) end
    end, "altmanager")

    self:ApplySettings()
    return f
end

function Win:ApplySettings()
    if not f then return end
    local db = DB()
    local wdb = db.window
    f:SetScale(db.scale or 1)
    f:ClearAllPoints()
    f:SetPoint(wdb.point or "CENTER", UIParent, wdb.relPoint or "CENTER", wdb.x or 0, wdb.y or 0)
    f:SetSize(max(560, wdb.width or 1000), max(220, wdb.height or 460))
    self.fontVer = self.fontVer + 1
end

function Win:SavePosition()
    if not f then return end
    local point, _, relPoint, x, y = f:GetPoint(1)
    local wdb = DB().window
    if point then
        wdb.point, wdb.relPoint = point, relPoint or point
        wdb.x, wdb.y = floor((x or 0) + 0.5), floor((y or 0) + 0.5)
    end
    wdb.width, wdb.height = floor(f:GetWidth() + 0.5), floor(f:GetHeight() + 0.5)
end

function Win:ResetPosition()
    local wdb = DB().window
    local d = GUI.defaults.profile.altmanager.window
    for k, v in pairs(d) do wdb[k] = v end
    self:ApplySettings()
    self:Refresh(true)
end

-------------------------------------------------------------------------------
-- Rows / cells
-------------------------------------------------------------------------------
local function Tooltip(owner, fn, c, ctx)
    if not fn or not c then return end
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, owner) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local ok, err = pcall(fn, c, ctx, GameTooltip)
    if not ok then geterrorhandler()(err) end
    GameTooltip:Show()
end

local function NewRow(i)
    local r = { index = i, cells = {} }
    local nb = CreateFrame("Button", nil, Win.nameClip)
    nb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.name = nb
    r.nbg = W:Tex(nb, "BACKGROUND")
    r.nbg:SetAllPoints()
    r.mark = W:Tex(nb, "ARTWORK")
    r.mark:SetWidth(2)
    r.mark:SetPoint("TOPLEFT")
    r.mark:SetPoint("BOTTOMLEFT")
    r.icon = nb:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetPoint("LEFT", 9, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.fs = NewText(nb, "name", "LEFT")
    r.fs:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.fs:SetPoint("RIGHT", -4, 0)
    nb:SetScript("OnEnter", function()
        Win:Hover(r, true)
        Tooltip(nb, Cols.CharTip, r.char, Win.ctx)
    end)
    nb:SetScript("OnLeave", function()
        Win:Hover(r, false)
        GameTooltip:Hide()
    end)
    nb:SetScript("OnClick", function(_, button)
        if button == "RightButton" then Win:CharMenu(r.char) end
    end)

    local data = CreateFrame("Frame", nil, Win.canvas)
    r.data = data
    r.dbg = W:Tex(data, "BACKGROUND")
    r.dbg:SetAllPoints()
    Win.rows[i] = r
    return r
end

local function Cell(r, j)
    local b = r.cells[j]
    if b then return b end
    b = CreateFrame("Button", nil, r.data)
    b:RegisterForClicks("RightButtonUp")
    b.fs = NewText(b, "cell", "CENTER")
    b.fs:SetPoint("LEFT", 3, 0)
    b.fs:SetPoint("RIGHT", -3, 0)
    b:SetScript("OnEnter", function(self)
        Win:Hover(r, true)
        if self.col then Tooltip(self, self.col.tip, r.char, Win.ctx) end
    end)
    b:SetScript("OnLeave", function()
        Win:Hover(r, false)
        GameTooltip:Hide()
    end)
    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then Win:CharMenu(r.char) end
    end)
    r.cells[j] = b
    return b
end

local function HeaderCell(j)
    local b = Win.headers[j]
    if b then return b end
    b = CreateFrame("Button", nil, Win.canvas)
    b:RegisterForClicks("LeftButtonUp")
    b:EnableMouseWheel(true)
    b.hl = W:Tex(b, "BACKGROUND")
    b.hl:SetAllPoints()
    b.hl:Hide()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(14, 14)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.fs = NewText(b, "header", "CENTER")
    b.arrow = Chevron(b)
    b:SetScript("OnClick", function(self) if self.col then Win:SortBy(self.col.key) end end)
    b:SetScript("OnEnter", function(self)
        Win:HeaderHover(self, true)
        if self.col and self.col.teleport and Win:ShowTeleport(self) then return end
        if self.col then HeaderTooltip(self, self.col) end
    end)
    b:SetScript("OnLeave", function(self)
        Win:HeaderHover(self, false)
        GameTooltip:Hide()
    end)
    b:SetScript("OnMouseWheel", function(_, d) Win:ScrollX(-d * 60) end)
    Win.headers[j] = b
    return b
end

local function GroupCap(i)
    local c = Win.caps[i]
    if c then return c end
    c = CreateFrame("Frame", nil, Win.canvas)
    c.fs = NewText(c, "header", "LEFT")
    c.fs:SetPoint("LEFT", 8, 1)
    c.fs:SetPoint("RIGHT", -4, 1)
    c.line = W:Tex(c, "ARTWORK")
    c.line:SetHeight(1)
    c.line:SetPoint("BOTTOMLEFT", 4, 0)
    c.line:SetPoint("BOTTOMRIGHT", -4, 0)
    Win.caps[i] = c
    return c
end

local function Sep(i)
    local s = Win.seps[i]
    if s then return s end
    s = W:Tex(Win.canvas, "ARTWORK")
    s:SetWidth(1)
    Win.seps[i] = s
    return s
end

function Win:HeaderHover(b, on)
    if not b.hl then return end
    if on then
        b.hl:SetVertexColor(1, 1, 1, 0.05)
        b.hl:Show()
    else
        b.hl:Hide()
    end
end

function Win:Hover(r, on)
    self.hoverRow = on and r or nil
    self:PaintRow(r)
end

function Win:PaintRow(r)
    local db = DB()
    if r.isHeader then
        local pr, pg, pb = T:Color("panel")
        r.nbg:SetVertexColor(pr, pg, pb, 0.95)
        r.dbg:SetVertexColor(1, 1, 1, 0.035)
        return
    end
    if self.hoverRow == r and (r.char or r.col) then
        local cr, cg, cb = T:Accent()
        r.nbg:SetVertexColor(cr, cg, cb, 0.14)
        r.dbg:SetVertexColor(cr, cg, cb, 0.14)
    elseif db.zebra and (self.offset + r.index) % 2 == 0 then
        r.nbg:SetVertexColor(1, 1, 1, 0.028)
        r.dbg:SetVertexColor(1, 1, 1, 0.028)
    else
        r.nbg:SetVertexColor(0, 0, 0, 0)
        r.dbg:SetVertexColor(0, 0, 0, 0)
    end
end

-------------------------------------------------------------------------------
-- Layout: column positions, header, row pool, scroll ranges
-------------------------------------------------------------------------------
function Win:RowsLayout()
    local cols = self.cols or {}
    local rowH, headH = RowH(), HeaderH()
    local groupBand = DB().groupBand
    self.nameClip:SetWidth(NAME_W)
    self.nameHeader:Show()

    -- columns
    local x = 0
    for _, col in ipairs(cols) do
        col.x = x
        x = x + col.width
    end
    self.totalW = x
    self.canvas:SetWidth(max(x, 10))

    local clipW = self.colClip:GetWidth() or 0
    local clipH = self.colClip:GetHeight() or 0
    self.canvas:SetHeight(max(clipH, 10))
    self.maxX = max(0, x - clipW)
    self.scrollX = math.min(self.scrollX, self.maxX)
    self.canvas:ClearAllPoints()
    self.canvas:SetPoint("TOPLEFT", self.colClip, "TOPLEFT", -self.scrollX, 0)

    -- name header + separators
    local nh = self.nameHeader
    nh:SetHeight(headH)
    self.headLine:ClearAllPoints()
    self.headLine:SetPoint("TOPLEFT", self.body, "TOPLEFT", 1, -headH - 1)
    self.headLine:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", -1, -headH - 1)
    self.vbar:ClearAllPoints()
    self.vbar:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", -2, -headH - 4)
    self.vbar:SetPoint("BOTTOMRIGHT", self.body, "BOTTOMRIGHT", -2, BAR + 4)

    -- column headers
    for j, col in ipairs(cols) do
        local b = HeaderCell(j)
        b.col = col
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", col.x, -(headH - HEAD_H))
        b:SetSize(col.width, HEAD_H)
        EnsureFont(b.fs, "header")
        b.fs:ClearAllPoints()
        b.icon:ClearAllPoints()
        if col.icon and col.iconOnly then
            b.icon:SetTexture(col.icon)
            b.icon:SetPoint("BOTTOM", 0, 6)
            b.icon:Show()
            b.fs:SetText("")
        elseif col.icon then
            b.icon:SetTexture(col.icon)
            b.icon:SetPoint("BOTTOMLEFT", 5, 6)
            b.icon:Show()
            b.fs:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 3, 1)
            b.fs:SetPoint("RIGHT", -2, 0)
            b.fs:SetJustifyH("LEFT")
            b.fs:SetText(col.label or "")
        else
            b.icon:Hide()
            b.fs:SetPoint("BOTTOMLEFT", 2, 7)
            b.fs:SetPoint("BOTTOMRIGHT", -2, 7)
            b.fs:SetJustifyH(col.align or "CENTER")
            b.fs:SetText(col.label or "")
        end
        b.arrow:ClearAllPoints()
        b.arrow:SetPoint("TOP", 0, -2)
        b:Show()
    end
    for j = #cols + 1, #self.headers do self.headers[j]:Hide() end

    -- category band + separators
    local gi, si = 0, 0
    local i = 1
    while i <= #cols do
        local g = cols[i].group
        local startX, w = cols[i].x, 0
        local j = i
        while j <= #cols and cols[j].group == g do
            w = w + cols[j].width
            j = j + 1
        end
        if groupBand then
            gi = gi + 1
            local cap = GroupCap(gi)
            cap:ClearAllPoints()
            cap:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", startX, 0)
            cap:SetSize(w, GROUP_H)
            EnsureFont(cap.fs, "header")
            local label = g
            for _, gr in ipairs(Cols.GROUPS) do if gr.key == g then label = gr.label end end
            cap.fs:SetText(label)
            cap.fs:SetTextColor(T:Accent())
            local r, gg, b = T:Accent()
            cap.line:SetVertexColor(r, gg, b, 0.35)
            cap:Show()
        end
        if startX > 0 then
            si = si + 1
            local s = Sep(si)
            s:ClearAllPoints()
            s:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", startX, -2)
            s:SetPoint("BOTTOMLEFT", self.canvas, "BOTTOMLEFT", startX, 0)
            s:SetVertexColor(1, 1, 1, 0.06)
            s:Show()
        end
        i = j
    end
    for k = gi + 1, #self.caps do self.caps[k]:Hide() end
    for k = si + 1, #self.seps do self.seps[k]:Hide() end

    -- rows
    local avail = max(0, clipH - headH - 2)
    local visible = max(1, floor(avail / rowH))
    self.visible = visible
    local count = #(self.list or {})
    self.maxOffset = max(0, count - visible)
    self.offset = math.min(self.offset, self.maxOffset)
    for r = 1, visible do
        local row = self.rows[r] or NewRow(r)
        local y = -(headH + 2) - (r - 1) * rowH
        row.name:ClearAllPoints()
        row.name:SetPoint("TOPLEFT", self.nameClip, "TOPLEFT", 0, y)
        row.name:SetSize(NAME_W, rowH)
        row.data:ClearAllPoints()
        row.data:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, y)
        row.data:SetSize(max(x, 10), rowH)
        for j, col in ipairs(self.cols) do
            local cell = Cell(row, j)
            cell.col = col
            cell:ClearAllPoints()
            cell:SetPoint("TOPLEFT", row.data, "TOPLEFT", col.x, 0)
            cell:SetSize(col.width, rowH)
            cell.fs:SetJustifyH(col.align or "CENTER")
        end
        for j = #self.cols + 1, #row.cells do row.cells[j]:Hide() end
    end
    for r = visible + 1, #self.rows do
        self.rows[r].name:Hide()
        self.rows[r].data:Hide()
    end
    self:UpdateBars()
end

function Win:UpdateBars()
    local count = Mode() == "columns" and #self.lines or #(self.list or {})
    self.vbar:Set(self.offset, self.maxOffset or 0, (self.visible or 1) / max(1, count))
    local clipW = self.colClip:GetWidth() or 1
    self.hbar:Set(self.scrollX, self.maxX or 0, clipW / max(1, self.totalW or 1))
end

-------------------------------------------------------------------------------
-- Render: texts of the visible rows
-------------------------------------------------------------------------------
local function ClassIcon(c)
    if c.spec and c.spec.icon then return c.spec.icon end
    return "Interface\\Icons\\ClassIcon_" .. (c.class or "WARRIOR")
end

function Win:RowsRender()
    if not (f and self.ctx) then return end
    local ctx = self.ctx
    local db = DB()
    local list = self.list or {}
    local ar, ag, ab = T:Accent()

    -- name header + sort indicator
    local nh = self.nameHeader
    EnsureFont(nh.fs, "header")
    nh.fs:SetText(("Character  |cff8a8f99%d|r"):format(#list))
    local sortKey = db.sort.key
    if sortKey == "name" then
        nh.fs:SetTextColor(ar, ag, ab)
        nh.arrow:SetDir(db.sort.desc)
        nh.arrow:SetColor(ar, ag, ab)
        nh.arrow:Show()
    else
        nh.fs:SetTextColor(T:Color("text"))
        nh.arrow:Hide()
    end
    for _, b in ipairs(self.headers) do
        if b:IsShown() and b.col then
            EnsureFont(b.fs, "header")
            if b.col.key == sortKey then
                b.fs:SetTextColor(ar, ag, ab)
                b.arrow:SetDir(db.sort.desc)
                b.arrow:SetColor(ar, ag, ab)
                b.arrow:Show()
            else
                b.fs:SetTextColor(T:Color("textDim"))
                b.arrow:Hide()
            end
        end
    end

    for i = 1, self.visible or 0 do
        local r = self.rows[i]
        local c = list[self.offset + i]
        r.char = c
        if c then
            r.name:Show()
            r.data:Show()
            EnsureFont(r.fs, "name")
            r.icon:SetTexture(ClassIcon(c))
            r.icon:SetDesaturated(c.hidden and true or false)
            r.fs:SetText(Cols.NameText(c))
            local cur = c.key == ctx.current
            r.mark:SetVertexColor(ar, ag, ab, 1)
            r.mark:SetShown(cur)
            local alpha = c.hidden and 0.55 or 1
            r.name:SetAlpha(alpha)
            r.data:SetAlpha(alpha)
            for j, col in ipairs(self.cols) do
                local cell = r.cells[j]
                EnsureFont(cell.fs, "cell")
                local ok, txt = pcall(col.text, c, ctx)
                cell.fs:SetText(ok and txt or Cols.DASH)
                cell:Show()
            end
        else
            r.name:Hide()
            r.data:Hide()
        end
        self:PaintRow(r)
    end

    -- empty state
    if #list == 0 then
        local n = Cols:Totals(ctx)
        self.empty:SetText(n == 0 and "No characters recorded yet.\nLog in on your characters to fill the dashboard."
            or "Every character is filtered out.\nSee Alt Manager > Columns & Filters.")
        self.empty:Show()
    else
        self.empty:Hide()
    end
    self:UpdateBars()
    self:UpdateTexts()
end

function Win:UpdateTexts()
    if not (f and self.ctx) then return end
    local ctx = self.ctx
    local n, gold, warband = Cols:Totals(ctx)
    local hidden = self.hidden or 0
    local parts = { ("%d characters"):format(n) }
    if hidden > 0 then parts[1] = parts[1] .. (" (%d hidden)"):format(hidden) end
    parts[#parts + 1] = "Gold " .. Cols.Hex(Cols.COLORS.gold, AM.Money(gold))
    if warband then parts[#parts + 1] = "Warband " .. Cols.Hex(Cols.COLORS.gold, AM.Money(warband)) end
    self.footL:SetText(table.concat(parts, "  ·  "))
    if Mode() == "columns" then
        self.footR:SetText("Drag a character to reorder  ·  Right-click: options  ·  Shift + wheel: scroll sideways")
    else
        self.footR:SetText("Right-click a name: options  ·  Shift + wheel: scroll sideways")
    end
    local reset = AM:Data().weeklyReset or 0
    local now = time()
    if reset > now then
        self.subtitle:SetText("Weekly reset in " .. AM.Countdown(reset - now))
    else
        self.subtitle:SetText("")
    end
end

-------------------------------------------------------------------------------
-- Characters as columns (v1 style)
-------------------------------------------------------------------------------
local function NewCRow(i)
    local r = { index = i, cells = {} }
    local lb = CreateFrame("Button", nil, Win.nameClip)
    lb:RegisterForClicks("LeftButtonUp")
    lb.clip = Win.nameClip
    r.label = lb
    r.nbg = W:Tex(lb, "BACKGROUND")
    r.nbg:SetAllPoints()
    r.line = W:Tex(lb, "ARTWORK")
    r.line:SetHeight(1)
    r.line:SetPoint("BOTTOMLEFT", 6, 0)
    r.line:SetPoint("BOTTOMRIGHT", -6, 0)
    r.icon = lb:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(15, 15)
    r.icon:SetPoint("LEFT", 8, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.fs = NewText(lb, "header", "LEFT")
    r.arrow = Chevron(lb)
    r.arrow:SetPoint("RIGHT", -8, 0)
    lb:SetScript("OnClick", function()
        if r.col then Win:SortBy(r.col.key) end
    end)
    lb:SetScript("OnEnter", function(self)
        if not r.col then return end
        Win:Hover(r, true)
        lb.col = r.col
        if r.col.teleport and Win:ShowTeleport(lb) then return end
        HeaderTooltip(self, r.col)
    end)
    lb:SetScript("OnLeave", function()
        Win:Hover(r, false)
        GameTooltip:Hide()
    end)
    local data = CreateFrame("Frame", nil, Win.canvas)
    r.data = data
    r.dbg = W:Tex(data, "BACKGROUND")
    r.dbg:SetAllPoints()
    Win.crows[i] = r
    return r
end

local function CCell(r, j)
    local b = r.cells[j]
    if b then return b end
    b = CreateFrame("Button", nil, r.data)
    b:RegisterForClicks("RightButtonUp")
    b.fs = NewText(b, "cell", "CENTER")
    b.fs:SetPoint("LEFT", 4, 0)
    b.fs:SetPoint("RIGHT", -4, 0)
    b.pips = {}
    b:SetScript("OnEnter", function(self)
        Win:Hover(r, true)
        if r.col and self.char then Tooltip(self, r.col.tip, self.char, Win.ctx) end
    end)
    b:SetScript("OnLeave", function()
        Win:Hover(r, false)
        GameTooltip:Hide()
    end)
    b:SetScript("OnClick", function(self, button)
        if button == "RightButton" then Win:CharMenu(self.char) end
    end)
    r.cells[j] = b
    return b
end

-- boss pips (raid rows): true = killed
local PIP, PIP_GAP = 7, 3
local function SetPips(cell, list)
    local n = list and #list or 0
    local w = cell:GetWidth() or 0
    local total = n * PIP + max(0, n - 1) * PIP_GAP
    local ok = n > 0 and total <= w - 8
    for i, p in ipairs(cell.pips) do
        if not ok or i > n then p:Hide() end
    end
    if not ok then return false end
    local x0 = floor((w - total) / 2)
    for i = 1, n do
        local p = cell.pips[i]
        if not p then
            p = W:Tex(cell, "ARTWORK")
            cell.pips[i] = p
        end
        p:SetSize(PIP, PIP)
        p:ClearAllPoints()
        p:SetPoint("LEFT", x0 + (i - 1) * (PIP + PIP_GAP), 0)
        if list[i] then p:SetVertexColor(0.29, 0.87, 0.5, 1) else p:SetVertexColor(1, 1, 1, 0.13) end
        p:Show()
    end
    return true
end

local function CharHead(j)
    local h = Win.cheads[j]
    if h then return h end
    h = CreateFrame("Button", nil, Win.canvas)
    h:RegisterForClicks("RightButtonUp")
    h:RegisterForDrag("LeftButton")
    h:EnableMouseWheel(true)
    h.bg = W:Tex(h, "BACKGROUND")
    h.bg:SetAllPoints()
    h.bar = W:Tex(h, "ARTWORK")
    h.bar:SetHeight(2)
    h.bar:SetPoint("TOPLEFT")
    h.bar:SetPoint("TOPRIGHT")
    h.icon = h:CreateTexture(nil, "ARTWORK")
    h.icon:SetSize(16, 16)
    h.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    h.fs = NewText(h, "name", "LEFT")
    h.sub = W:Text(h, 10, "textDim")
    h.sub:SetJustifyH("CENTER")
    h:SetScript("OnEnter", function(self)
        if Win.dragKey then return end
        self.bg:SetVertexColor(1, 1, 1, 0.06)
        if self.char then Tooltip(self, Cols.CharTip, self.char, Win.ctx) end
    end)
    h:SetScript("OnLeave", function(self)
        Win:PaintHead(self)
        GameTooltip:Hide()
    end)
    h:SetScript("OnClick", function(self, button)
        if button == "RightButton" then Win:CharMenu(self.char) end
    end)
    h:SetScript("OnMouseWheel", function(_, d) Win:ScrollX(-d * CharW()) end)
    h:SetScript("OnDragStart", function(self)
        if not self.char then return end
        GameTooltip:Hide()
        Win.dragKey = self.char.key
        self:SetScript("OnUpdate", function() Win:UpdateDrop() end)
    end)
    h:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        Win:FinishDrop()
    end)
    Win.cheads[j] = h
    return h
end

local function ColBg(j)
    local c = Win.colbgs[j]
    if c then return c end
    c = { tint = W:Tex(Win.canvas, "BACKGROUND", 1), sep = W:Tex(Win.canvas, "ARTWORK") }
    c.sep:SetWidth(1)
    Win.colbgs[j] = c
    return c
end

function Win:PaintHead(h)
    local c = h.char
    local cur = c and self.ctx and c.key == self.ctx.current
    if cur then
        local r, g, b = T:Accent()
        h.bg:SetVertexColor(r, g, b, 0.14)
        h.bar:SetVertexColor(r, g, b, 1)
        h.bar:Show()
    else
        local pr, pg, pb = T:Color("panel")
        h.bg:SetVertexColor(pr, pg, pb, 0.9)
        h.bar:Hide()
    end
end

-- drag & drop of a character header: insertion index under the cursor
function Win:DropIndex()
    local left = self.canvas:GetLeft()
    if not left then return nil end
    local x = GetCursorPosition() / self.canvas:GetEffectiveScale() - left
    local n = #(self.list or {})
    return math.max(1, math.min(n + 1, floor(x / CharW() + 0.5) + 1))
end

function Win:UpdateDrop()
    local idx = self:DropIndex()
    if not idx then return end
    local d = self.dropLine
    d:ClearAllPoints()
    d:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", (idx - 1) * CharW() - 1, 0)
    d:SetHeight(max(10, (self.colClip:GetHeight() or 0)))
    d:Show()
end

function Win:FinishDrop()
    local key = self.dragKey
    self.dragKey = nil
    self.dropLine:Hide()
    if not key then return end
    local idx = self:DropIndex()
    local pos
    for i, c in ipairs(self.list or {}) do if c.key == key then pos = i break end end
    if not (idx and pos) then return end
    if idx > pos then idx = idx - 1 end
    if idx ~= pos then AM:MoveCharacterTo(key, idx) end
end

function Win:ColsLayout()
    local rowH, headH, cw = RowH(), CHeadH(), CharW()
    local chars = self.list or {}
    self.nameClip:SetWidth(LABEL_W)
    local total = #chars * cw
    self.totalW = total
    self.canvas:SetWidth(max(total, 10))
    local clipW = self.colClip:GetWidth() or 0
    local clipH = self.colClip:GetHeight() or 0
    self.canvas:SetHeight(max(clipH, 10))
    self.maxX = max(0, total - clipW)
    self.scrollX = math.min(self.scrollX, self.maxX)
    self.canvas:ClearAllPoints()
    self.canvas:SetPoint("TOPLEFT", self.colClip, "TOPLEFT", -self.scrollX, 0)

    self.corner:SetHeight(headH)
    self.corner:Show()
    self.headLine:ClearAllPoints()
    self.headLine:SetPoint("TOPLEFT", self.body, "TOPLEFT", 1, -headH - 1)
    self.headLine:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", -1, -headH - 1)
    self.vbar:ClearAllPoints()
    self.vbar:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", -2, -headH - 4)
    self.vbar:SetPoint("BOTTOMRIGHT", self.body, "BOTTOMRIGHT", -2, BAR + 4)

    -- character headers + column tint / separators
    for j = 1, #chars do
        local h = CharHead(j)
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", (j - 1) * cw, 0)
        h:SetSize(cw, headH)
        h.icon:ClearAllPoints()
        h.fs:ClearAllPoints()
        h.sub:ClearAllPoints()
        h.icon:SetPoint("TOPLEFT", 6, -6)
        h.fs:SetPoint("LEFT", h.icon, "RIGHT", 4, 0)
        h.fs:SetPoint("RIGHT", h, "RIGHT", -4, 0)
        h.sub:SetPoint("BOTTOMLEFT", 4, 5)
        h.sub:SetPoint("BOTTOMRIGHT", -4, 5)
        h:Show()
        local bg = ColBg(j)
        bg.tint:ClearAllPoints()
        bg.tint:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", (j - 1) * cw, -headH)
        bg.tint:SetPoint("BOTTOMLEFT", self.canvas, "BOTTOMLEFT", (j - 1) * cw, 0)
        bg.tint:SetWidth(cw)
        bg.sep:ClearAllPoints()
        bg.sep:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", j * cw - 1, 0)
        bg.sep:SetPoint("BOTTOMLEFT", self.canvas, "BOTTOMLEFT", j * cw - 1, 0)
        bg.sep:SetVertexColor(1, 1, 1, 0.05)
        bg.sep:Show()
    end
    for j = #chars + 1, #self.cheads do self.cheads[j]:Hide() end
    for j = #chars + 1, #self.colbgs do
        self.colbgs[j].tint:Hide()
        self.colbgs[j].sep:Hide()
    end

    -- rows
    local avail = max(0, clipH - headH - 2)
    local visible = max(1, floor(avail / rowH))
    self.visible = visible
    self.maxOffset = max(0, #self.lines - visible)
    self.offset = math.min(self.offset, self.maxOffset)
    for i = 1, visible do
        local r = self.crows[i] or NewCRow(i)
        local y = -(headH + 2) - (i - 1) * rowH
        r.label:ClearAllPoints()
        r.label:SetPoint("TOPLEFT", self.nameClip, "TOPLEFT", 0, y)
        r.label:SetSize(LABEL_W, rowH)
        r.data:ClearAllPoints()
        r.data:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, y)
        r.data:SetSize(max(total, 10), rowH)
        for j = 1, #chars do
            local cell = CCell(r, j)
            cell:ClearAllPoints()
            cell:SetPoint("TOPLEFT", r.data, "TOPLEFT", (j - 1) * cw, 0)
            cell:SetSize(cw, rowH)
        end
        for j = #chars + 1, #r.cells do r.cells[j]:Hide() end
    end
    for i = visible + 1, #self.crows do
        self.crows[i].label:Hide()
        self.crows[i].data:Hide()
    end
    self:UpdateBars()
end

function Win:ColsRender()
    if not (f and self.ctx) then return end
    local ctx = self.ctx
    local db = DB()
    local chars = self.list or {}
    local ar, ag, ab = T:Accent()
    local sortKey = db.sort.key

    local corner = self.corner
    EnsureFont(corner.fs, "header")
    corner.fs:SetText(("Characters  |cff8a8f99%d|r"):format(#chars))
    corner.sub:SetText(sortKey == "custom" and "custom order - drag to reorder" or "drag to reorder")

    for j, c in ipairs(chars) do
        local h = self.cheads[j]
        h.char = c
        EnsureFont(h.fs, "name")
        h.icon:SetTexture(ClassIcon(c))
        h.icon:SetDesaturated(c.hidden and true or false)
        h.fs:SetText(Cols.NameText(c))
        -- name on top, specialization below (item level / realm have own rows)
        local spec = type(c.spec) == "table" and c.spec or nil
        h.sub:SetText(spec and spec.name or "")
        if spec and spec.icon then h.icon:SetTexture(spec.icon) end
        h:SetAlpha(c.hidden and 0.55 or 1)
        self:PaintHead(h)
        local bg = self.colbgs[j]
        if c.key == ctx.current then
            bg.tint:SetVertexColor(ar, ag, ab, 0.05)
            bg.tint:Show()
        else
            bg.tint:Hide()
        end
    end

    for i = 1, self.visible or 0 do
        local r = self.crows[i]
        local line = self.lines[self.offset + i]
        r.col = line and line.col or nil
        r.isHeader = line and line.header or nil
        r.char = nil
        if not line then
            r.label:Hide()
            r.data:Hide()
        else
            r.label:Show()
            r.data:Show()
            EnsureFont(r.fs, "header")
            r.fs:ClearAllPoints()
            if line.header then
                r.icon:Hide()
                r.arrow:Hide()
                r.fs:SetPoint("LEFT", 8, 0)
                r.fs:SetPoint("RIGHT", -6, 0)
                r.fs:SetText(line.label)
                r.fs:SetTextColor(ar, ag, ab)
                r.line:SetVertexColor(ar, ag, ab, 0.35)
                r.line:Show()
                for j = 1, #chars do r.cells[j]:Hide() end
            else
                local col = line.col
                r.line:Hide()
                if col.icon then
                    r.icon:SetTexture(col.icon)
                    r.icon:Show()
                    r.fs:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
                else
                    r.icon:Hide()
                    r.fs:SetPoint("LEFT", 14, 0)
                end
                r.fs:SetPoint("RIGHT", -18, 0)
                r.fs:SetText(col.long or col.label or "")
                if col.key == sortKey then
                    r.fs:SetTextColor(ar, ag, ab)
                    r.arrow:SetDir(db.sort.desc)
                    r.arrow:SetColor(ar, ag, ab)
                    r.arrow:Show()
                else
                    r.fs:SetTextColor(T:Color("text"))
                    r.arrow:Hide()
                end
                for j, c in ipairs(chars) do
                    local cell = r.cells[j]
                    cell.char = c
                    EnsureFont(cell.fs, "cell")
                    local pips = col.pips and select(2, pcall(col.pips, c, ctx))
                    if type(pips) == "table" and SetPips(cell, pips) then
                        cell.fs:SetText("")
                    else
                        SetPips(cell, nil)
                        local ok, txt = pcall(col.text, c, ctx)
                        cell.fs:SetText(ok and txt or Cols.DASH)
                    end
                    cell:SetAlpha(c.hidden and 0.55 or 1)
                    cell:Show()
                end
            end
        end
        self:PaintRow(r)
    end

    if #chars == 0 then
        local n = Cols:Totals(ctx)
        self.empty:SetText(n == 0 and "No characters recorded yet.\nLog in on your characters to fill the dashboard."
            or "Every character is filtered out.\nSee Alt Manager > Columns & Filters.")
        self.empty:Show()
    else
        self.empty:Hide()
    end
    self:UpdateBars()
    self:UpdateTexts()
end

-- frames of the layout that is not active
function Win:HideOtherLayout()
    if Mode() == "columns" then
        self.nameHeader:Hide()
        for _, r in ipairs(self.rows) do r.name:Hide(); r.data:Hide() end
        for _, h in ipairs(self.headers) do h:Hide() end
        for _, c in ipairs(self.caps) do c:Hide() end
        for _, s in ipairs(self.seps) do s:Hide() end
    else
        self.corner:Hide()
        self.dropLine:Hide()
        for _, r in ipairs(self.crows) do r.label:Hide(); r.data:Hide() end
        for _, h in ipairs(self.cheads) do h:Hide() end
        for _, c in ipairs(self.colbgs) do c.tint:Hide(); c.sep:Hide() end
    end
end

function Win:Layout()
    if Mode() == "columns" then self:ColsLayout() else self:RowsLayout() end
end

function Win:Render()
    if Mode() == "columns" then self:ColsRender() else self:RowsRender() end
end

-------------------------------------------------------------------------------
-- Scrolling / sorting
-------------------------------------------------------------------------------
function Win:SetOffset(o)
    o = math.max(0, math.min(self.maxOffset or 0, o))
    if o == self.offset then return end
    self.offset = o
    self:Render()
end

function Win:ScrollRows(delta)
    self:SetOffset(self.offset + delta)
end

function Win:SetScrollX(x)
    x = math.max(0, math.min(self.maxX or 0, x))
    if x == self.scrollX then return end
    self.scrollX = x
    self:HideTeleport()
    self.canvas:ClearAllPoints()
    self.canvas:SetPoint("TOPLEFT", self.colClip, "TOPLEFT", -x, 0)
    self:UpdateBars()
end

function Win:ScrollX(delta)
    self:SetScrollX(self.scrollX + delta)
end

local STRING_SORT = { name = true, realm = true }
function Win:SortBy(key)
    local s = DB().sort
    if s.key == key then
        s.desc = not s.desc
    else
        s.key = key
        s.desc = not STRING_SORT[key] and key ~= "custom"
    end
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    self:Refresh(true)
    GUI:NotifySettingsChanged()
end

-------------------------------------------------------------------------------
-- Show / hide / refresh
-------------------------------------------------------------------------------
function Win:Refresh()
    if not (f and f:IsShown()) then
        self.dirty = true
        return
    end
    self.dirty = nil
    local ctx = Cols:Context()
    self.ctx = ctx
    self.cols = Cols:Build(ctx)
    self.list, self.hidden = Cols:List(ctx)
    -- characters-as-columns: data fields become rows, grouped with section headers
    local lines = {}
    local group
    for _, col in ipairs(self.cols) do
        if col.group ~= group then
            group = col.group
            local label = group
            for _, g in ipairs(Cols.GROUPS) do if g.key == group then label = g.label end end
            lines[#lines + 1] = { header = true, label = label }
        end
        lines[#lines + 1] = { col = col }
    end
    self.lines = lines
    if self.mode ~= Mode() then
        self.mode = Mode()
        self.offset, self.scrollX = 0, 0
        self:HideTeleport()
    end
    self:HideOtherLayout()
    self:Layout()
    self:Render()
end

function Win:OnShow()
    if AM.Collect then AM.Collect:CheckWeeklyReset() end
    self:Refresh(true)
    -- once more after the first layout pass (clip sizes are final then)
    C_Timer.After(0, function() if Win:IsShown() then Win:Refresh(true) end end)
    GUI.Tick:Add("altmanager:window", function()
        if AM.Collect and AM.Collect:CheckWeeklyReset() then Win:Refresh(true) else Win:UpdateTexts() end
    end, 30)
end

function Win:OnHide()
    GUI.Tick:Remove("altmanager:window")
    CloseMenu()
    self:HideTeleport()
    GameTooltip:Hide()
end

function Win:Open()
    self:Build()
    if not f:IsShown() then f:Show() else f:Raise() end
end

function Win:Close()
    if f and f:IsShown() then f:Hide() end
end

function Win:Toggle()
    self:Build()
    if f:IsShown() then f:Hide() else f:Show() end
end

function Win:IsShown()
    return f and f:IsShown() or false
end
