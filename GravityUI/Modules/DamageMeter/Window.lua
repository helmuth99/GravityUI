-------------------------------------------------------------------------------
-- GravityUI - Damage Meter: windows
--
-- Window object i always uses the mover "DM_Win<i>" (Edit Mode element) and
-- shows DB window i (re-bound when a window in front of it is closed).
--
--   holder  mover holder (position / Edit Mode); size follows the window
--   root    anchored TOPLEFT to the holder, own size; never hidden while the
--           window is active (mouseover probe)
--   frame   the visible window: header, body (rows), home, drill-down
--
-- Rows are a virtual list: only the rows in view exist / are painted; the
-- mouse wheel moves the list by two rows.
-------------------------------------------------------------------------------
local _, GUI = ...
local DM = GUI:GetModule("DamageMeter")
if not DM then return end

local U = GUI.Utils
local T = GUI.Theme

local issecretvalue = DM.issecretvalue
local Plain, PlainString, BarValue = DM.Plain, DM.PlainString, DM.BarValue
local MT, TYPE_INFO = DM.MT, DM.TYPE_INFO
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local SNAP = 6
local POOL_MAX = 40
local ENEMY_RED = { 0.87, 0.19, 0.19 }

local Window = {}
Window.__index = Window
DM.WindowMethods = Window   -- Views.lua adds the home / drill-down methods

local function Px(frame) return GUI:Pixel(frame) end
local function SnapPx(v, frame)
    local px = Px(frame)
    return floor(v / px + 0.5) * px
end

-------------------------------------------------------------------------------
-- Class icons (square class sheet; atlas fallback)
-------------------------------------------------------------------------------
local CLASS_SHEET = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
local function SetClassIcon(tex, class, zoom)
    class = PlainString(class)
    if not class then tex:SetTexture(nil) return false end
    local c = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    if c then
        tex:SetTexture(CLASS_SHEET)
        local w, h = c[2] - c[1], c[4] - c[3]
        local z = zoom or 0
        tex:SetTexCoord(c[1] + w * z, c[2] - w * z, c[3] + h * z, c[4] - h * z)
        return true
    end
    local atlas = (GetClassAtlas and GetClassAtlas(class)) or ("classicon-" .. class:lower())
    tex:SetAtlas(atlas)
    return true
end
DM.SetClassIcon = SetClassIcon

-- spec icon (secret file IDs go straight into SetTexture), class icon fallback
-- (WoW Forever: always the class icon - one starter spec per class)
local function SetSourceIcon(tex, src, style, zoom)
    if style == "none" then tex:SetTexture(nil) return end
    if style == "spec" and not GUI.isForever then
        local id = src.specIconID
        if issecretvalue(id) or (type(id) == "number" and id ~= 0) then
            tex:SetTexture(id)
            tex:SetTexCoord(zoom, 1 - zoom, zoom, 1 - zoom)
            return
        end
    end
    SetClassIcon(tex, src.classFilename, zoom)
end
DM.SetSourceIcon = SetSourceIcon

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------
local function NewRow(W_, parent)
    local r = CreateFrame("Button", nil, parent)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.owner = W_
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.track = r:CreateTexture(nil, "BACKGROUND", nil, 1)
    r.bar = CreateFrame("StatusBar", nil, r)
    r.bar:SetMinMaxValues(0, 1)
    r.bar:SetValue(0)
    r.bar:EnableMouse(false)
    r.border = CreateFrame("Frame", nil, r)
    r.border:SetAllPoints(r)
    r.border:EnableMouse(false)
    GUI:CreateBackdrop(r.border)
    GUI:SetBackdropColor(r.border, 0, 0, 0, 0)
    r.follow = {}
    for _, k in ipairs({ "t", "b", "l", "r" }) do
        local t = r.bar:CreateTexture(nil, "OVERLAY", nil, 6)
        t:SetTexture(GUI.Media.tex.white)
        r.follow[k] = t
    end
    r.iconBorder = CreateFrame("Frame", nil, r)
    r.iconBorder:EnableMouse(false)
    GUI:CreateBackdrop(r.iconBorder)
    GUI:SetBackdropColor(r.iconBorder, 0, 0, 0, 0)
    r.sep = r:CreateTexture(nil, "OVERLAY")
    r.sep:SetTexture(GUI.Media.tex.white)
    r.iconSep = r:CreateTexture(nil, "OVERLAY")
    r.iconSep:SetTexture(GUI.Media.tex.white)
    r.marker = r.bar:CreateTexture(nil, "OVERLAY", nil, 7)
    r.marker:SetTexture(GUI.Media.tex.white)
    r.marker:SetVertexColor(1, 1, 1, 0.95)
    local tf = CreateFrame("Frame", nil, r)
    tf:SetAllPoints(r)
    tf:SetFrameLevel(r.bar:GetFrameLevel() + 3)
    tf:EnableMouse(false)
    r.textFrame = tf
    r.rankText = tf:CreateFontString(nil, "OVERLAY")
    r.name = tf:CreateFontString(nil, "OVERLAY")
    r.value = tf:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(r.rankText, nil, 11)
    DM:ApplyFont(r.name, nil, 11)
    DM:ApplyFont(r.value, nil, 11)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.value:SetJustifyH("RIGHT")
    r.value:SetWordWrap(false)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetTexture(GUI.Media.tex.white)
    r.hl:SetAllPoints()
    r.hl:SetVertexColor(1, 1, 1, 0.08)

    r:SetScript("OnClick", function(self, button)
        local w = self.owner
        if button == "RightButton" then w:ToggleHome() return end
        if not self.src then return end
        -- deaths: own death recap window (option), else the drill-down below
        if self.meter == MT.Deaths and DM.DeathsUseRecapWindow and DM:DeathsUseRecapWindow()
            and not w.editPreview and DM:OpenRecapWindow(self.src, w:State()) then return end
        -- breakdown window (default) for players; deaths / enemies / option: drill-down
        if DM:DB().clickAction ~= "drill" and DM.OpenBreakdownWindow and DM:OpenBreakdownWindow(w, self.src) then return end
        w:OpenBreakdown(self)
    end)
    r:SetScript("OnEnter", function(self)
        self.owner:OnHover(true)
        if self.src and DM.ShowTooltip then DM:ShowTooltip(self.owner, self) end
    end)
    r:SetScript("OnLeave", function(self)
        if DM.HideTooltip then DM:HideTooltip(self) end
    end)
    r:SetScript("OnMouseWheel", function(self, d) self.owner:Scroll(d) end)
    r.style = -1
    return r
end

-- layout of one row (only when the style generation changed)
local function StyleRow(w, r)
    if r.style == DM.gen then return end
    r.style = DM.gen
    -- restyle: the change-check caches of PaintRow / Paint start over
    r.cr, r.lr, r.vr, r.kr, r.y = nil, nil, nil, nil, nil
    local db = DM:DB()
    local bars, text = db.bars, db.text
    local h = w.rowH
    r:SetHeight(h)
    local iconW = w.iconW
    local look = db.look
    r.icon:ClearAllPoints()
    r.icon:SetPoint("TOPLEFT")
    r.icon:SetSize(max(iconW, 0.01), h)
    r.icon:SetShown(iconW > 0)
    r.bar:ClearAllPoints()
    r.bar:SetPoint("TOPLEFT", iconW, 0)
    r.bar:SetPoint("BOTTOMRIGHT")
    r.bar:SetStatusBarTexture(DM:Statusbar(bars.texture))
    r.bar:SetAlpha(bars.alpha or 1)
    -- track
    r.track:ClearAllPoints()
    if look == "blizzard" and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("ui-damagemeters-bar-shadowbg") then
        r.track:SetAtlas("ui-damagemeters-bar-shadowbg")
        r.track:SetPoint("TOPLEFT", r.bar, "TOPLEFT", -2, 2)
        r.track:SetPoint("BOTTOMRIGHT", r.bar, "BOTTOMRIGHT", 2, -2)
        r.track:SetVertexColor(1, 1, 1, 1)
        r.track:Show()
    else
        r.track:SetTexture(DM:Statusbar(bars.texture))
        r.track:SetPoint("TOPLEFT", r.bar, "TOPLEFT")
        r.track:SetPoint("BOTTOMRIGHT", r.bar, "BOTTOMRIGHT")
        r.track:SetShown((bars.track.alpha or 0) > 0)
    end
    -- borders
    local bs = bars.border.size or 0
    local px = Px(r)
    local follow = bs > 0 and bars.border.followFill
    local sepMode = bs > 0 and bars.border.separators and not follow
    local boxed = bs > 0 and not follow and not sepMode and look ~= "blizzard"
    GUI:SetBorderSize(r.border, boxed and bs or 0)
    if boxed then GUI:SetBorderColor(r.border, DM:ColorOf(bars.border.color)) end
    local fc = bars.border.color
    local fill = r.bar:GetStatusBarTexture()
    local left = bars.border.includeIcon and r or fill
    for k, t in pairs(r.follow) do
        t:ClearAllPoints()
        t:SetShown(follow and true or false)
        t:SetVertexColor(DM:ColorOf(fc))
        if k == "t" then
            t:SetPoint("TOPLEFT", left, "TOPLEFT"); t:SetPoint("TOPRIGHT", fill, "TOPRIGHT"); t:SetHeight(bs * px)
        elseif k == "b" then
            t:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT"); t:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT"); t:SetHeight(bs * px)
        elseif k == "l" then
            t:SetPoint("TOPLEFT", left, "TOPLEFT"); t:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT"); t:SetWidth(bs * px)
        else
            t:SetPoint("TOPRIGHT", fill, "TOPRIGHT"); t:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT"); t:SetWidth(bs * px)
        end
    end
    r.sep:ClearAllPoints()
    r.sep:SetPoint("TOPLEFT", r, "BOTTOMLEFT", 0, 0)
    r.sep:SetPoint("TOPRIGHT", r, "BOTTOMRIGHT", 0, 0)
    r.sep:SetHeight(max(px, bs * px))
    r.sep:SetVertexColor(DM:ColorOf(fc))
    r.sep:SetShown(sepMode and true or false)
    -- icon border / separator
    local ib = bars.iconBorder.size or 0
    r.iconBorder:ClearAllPoints()
    r.iconBorder:SetAllPoints(r.icon)
    GUI:SetBorderSize(r.iconBorder, (ib > 0 and iconW > 0) and ib or 0)
    GUI:SetBorderColor(r.iconBorder, DM:ColorOf(bars.iconBorder.color))
    r.iconSep:ClearAllPoints()
    r.iconSep:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 0, 0)
    r.iconSep:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 0, 0)
    r.iconSep:SetWidth(px)
    r.iconSep:SetVertexColor(DM:ColorOf(fc))
    r.iconSep:SetShown(bars.iconSeparator and iconW > 0 and true or false)
    r.marker:ClearAllPoints()
    r.marker:SetPoint("TOPLEFT", r.bar, "TOPLEFT")
    r.marker:SetPoint("BOTTOMLEFT", r.bar, "BOTTOMLEFT")
    r.marker:SetWidth(2)
    -- texts
    local lt, rt = text.left, text.right
    DM:ApplyFont(r.rankText, lt, lt.size)
    DM:ApplyFont(r.name, lt, lt.size)
    DM:ApplyFont(r.value, rt, rt.size)
    r.rankText:ClearAllPoints()
    r.rankText:SetPoint("LEFT", r.bar, "LEFT", 3 + (lt.x or 0), lt.y or 0)
    r.name:ClearAllPoints()
    if text.ranks then
        r.name:SetPoint("LEFT", r.rankText, "RIGHT", 2, 0)
    else
        r.name:SetPoint("LEFT", r.bar, "LEFT", 3 + (lt.x or 0), lt.y or 0)
    end
    r.name:SetPoint("RIGHT", r.value, "LEFT", -6, 0)
    r.value:ClearAllPoints()
    r.value:SetPoint("RIGHT", r.bar, "RIGHT", -3 + (rt.x or 0), rt.y or 0)
    r.rankText:SetShown(text.ranks and true or false)
end

local function ValueGradient(t)
    local u = 2 * t
    return min(1, u), min(1, 2 - u), 0
end

-- fills one row with a source of the session (values / names may be secret:
-- always set; colors are plain numbers: only set when they changed)
local function PaintRow(w, r, src, rank, maxV, meter, count, plainRank)
    local db = DM:DB()
    local bars, text = db.bars, db.text
    r.src, r.rank, r.meter = src, rank, meter
    if text.ranks then r.rankText:SetFormattedText("%d.", rank) end
    r.name:SetText(DM:SourceName(src))
    if meter == MT.Deaths then
        r.bar:SetMinMaxValues(0, 1)
        r.bar:SetValue(1)
    elseif GUI.is122 then
        -- 12.2: untagged secret amounts: fixed fill (DM.SetBar122)
        DM.SetBar122(r.bar, BarValue(src.totalAmount), maxV)
    else
        r.bar:SetMinMaxValues(0, maxV)
        r.bar:SetValue(BarValue(src.totalAmount))
    end
    -- fill color
    local class = PlainString(src.classFilename)
    local cr, cg, cb
    if bars.classColor then
        cr, cg, cb = DM:ClassColor(class)
        if not cr then
            if meter == MT.EnemyDamageTaken then cr, cg, cb = ENEMY_RED[1], ENEMY_RED[2], ENEMY_RED[3]
            elseif not class then cr, cg, cb = 0.5, 0.5, 0.5 end
        end
    end
    if not cr then
        if bars.useAccent then cr, cg, cb = T:Accent() else cr, cg, cb = DM:ColorOf(bars.color) end
    end
    if r.cr ~= cr or r.cg ~= cg or r.cb ~= cb then
        r.cr, r.cg, r.cb = cr, cg, cb
        r.bar:SetStatusBarColor(cr, cg, cb, 1)
    end
    -- track
    if r.track:IsShown() and db.look ~= "blizzard" then
        local tr = bars.track
        local kr, kg, kb = DM:ColorOf(tr.color)
        if tr.classColor then
            local xr, xg, xb = DM:ClassColor(class)
            if xr then kr, kg, kb = xr, xg, xb end
        end
        local ka = tr.alpha or 0
        if r.kr ~= kr or r.kg ~= kg or r.kb ~= kb or r.ka ~= ka then
            r.kr, r.kg, r.kb, r.ka = kr, kg, kb, ka
            r.track:SetVertexColor(kr, kg, kb, ka)
        end
    end
    -- icon
    if w.iconW > 0 then
        local z = bars.iconZoom or 0.07
        SetSourceIcon(r.icon, src, bars.iconStyle, z)
    end
    -- value
    if meter == MT.Deaths then
        r.value:SetText(DM:DeathTimeText(w, src))
    else
        DM:SetValueText(r.value, src.totalAmount, src.amountPerSecond, meter)
    end
    -- text colors
    local lt, rt = text.left, text.right
    local lr, lg, lb = DM:ColorOf(lt.color)
    if lt.classColor then
        local xr, xg, xb = DM:ClassColor(class)
        if xr then lr, lg, lb = xr, xg, xb end
    end
    if r.lr ~= lr or r.lg ~= lg or r.lb ~= lb then
        r.lr, r.lg, r.lb = lr, lg, lb
        r.name:SetTextColor(lr, lg, lb, 1)
        r.rankText:SetTextColor(lr, lg, lb, 1)
    end
    local vr, vg, vb = DM:ColorOf(rt.color)
    if rt.mode == "class" then
        local xr, xg, xb = DM:ClassColor(class)
        if xr then vr, vg, vb = xr, xg, xb end
    elseif rt.mode == "gradient" and meter ~= MT.Deaths then
        local t = 0
        local v, hi, lo = plainRank and plainRank.v, plainRank and plainRank.hi, plainRank and plainRank.lo
        if v and hi and lo and hi > lo then
            t = (hi - v) / (hi - lo)
        elseif count > 1 then
            t = (rank - 1) / (count - 1)
        end
        vr, vg, vb = ValueGradient(t)
    end
    if r.vr ~= vr or r.vg ~= vg or r.vb ~= vb then
        r.vr, r.vg, r.vb = vr, vg, vb
        r.value:SetTextColor(vr, vg, vb, 1)
    end
    r.marker:SetShown(db.playerMarker and src.isLocalPlayer == true)
    r:Show()
end

-------------------------------------------------------------------------------
-- Construction
-------------------------------------------------------------------------------
local function HeaderButton(w, icon, tip, onClick)
    local b = CreateFrame("Button", nil, w.header)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.hl = b:CreateTexture(nil, "BACKGROUND")
    b.hl:SetTexture(GUI.Media.tex.white)
    b.hl:SetPoint("TOPLEFT", 1, -1)
    b.hl:SetPoint("BOTTOMRIGHT", -1, 1)
    b.hl:Hide()
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.tex:SetTexture(icon)
    b.tip = tip
    b:SetScript("OnEnter", function(self)
        w:OnHover(true)
        if self.dim then return end
        w:PaintButton(self, true)
        if not DM.Menu:IsOpenFor(self) then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(type(self.tip) == "function" and self.tip() or self.tip, 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        w:PaintButton(self, false)
        GameTooltip_Hide()
    end)
    b:SetScript("OnMouseDown", function(self) if not self.dim then self.tex:SetPoint("TOPLEFT", 0, -1) end end)
    b:SetScript("OnMouseUp", function(self) self.tex:SetAllPoints() end)
    b:SetScript("OnClick", function(self, button)
        GameTooltip_Hide()
        if self.dim then return end
        onClick(self, button)
    end)
    return b
end

function DM:CreateWindow(i)
    local w = setmetatable({ index = i, rows = {}, offset = 0, count = 0 }, Window)
    local key = DM:MoverKey(i)
    local wdb = DM:WinDB(i)
    w.key = key
    w.holder = GUI:CreateMover(key, "Damage Meter " .. i, wdb.width, wdb.height,
        { "BOTTOMRIGHT", "BOTTOMRIGHT", -20 - (i - 1) * 30, 20 + (i - 1) * 30 })

    local root = CreateFrame("Frame", "GravityUI_DamageMeter" .. i, UIParent)
    root:SetPoint("TOPLEFT", w.holder, "TOPLEFT")
    root:SetSize(wdb.width, wdb.height)
    root:SetFrameStrata("MEDIUM")
    root:SetFrameLevel(10 + i * 5)
    w.root = root

    local f = CreateFrame("Frame", nil, root)
    f:SetAllPoints(root)
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:SetScript("OnEnter", function() w:OnHover(true) end)
    f:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then w:ToggleHome() end end)
    f:SetScript("OnMouseWheel", function(_, d) w:Scroll(d) end)
    f:SetScript("OnShow", function()
        if w.pending then w.pending = nil; w:Refresh() end
    end)
    w.frame = f

    w.bg = f:CreateTexture(nil, "BACKGROUND", nil, -6)
    w.bgTop = f:CreateTexture(nil, "BACKGROUND", nil, -5)    -- blizzard look: soft top gradient
    w.bgTop:SetTexture(GUI.Media.tex.white)

    -- header
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetPoint("TOPLEFT")
    hdr:SetPoint("TOPRIGHT")
    hdr:EnableMouse(true)
    hdr:RegisterForDrag("LeftButton")
    w.header = hdr
    w.hdrBg = hdr:CreateTexture(nil, "BACKGROUND", nil, -4)
    w.hdrBg:SetAllPoints()
    w.hdrLine = hdr:CreateTexture(nil, "BORDER")
    w.hdrLine:SetTexture(GUI.Media.tex.white)
    w.hdrLine:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT")
    w.hdrLine:SetPoint("TOPRIGHT", hdr, "BOTTOMRIGHT")
    w.title = hdr:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(w.title, nil, 11)
    w.title:SetJustifyH("LEFT")
    w.title:SetWordWrap(false)
    w.timer = hdr:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(w.timer, nil, 11)
    w.timer:SetJustifyH("LEFT")
    w.timer:SetTextColor(1, 1, 1, 0.7)
    hdr:SetScript("OnEnter", function() w:OnHover(true) end)
    hdr:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then w:ToggleHome() end
    end)
    hdr:SetScript("OnDragStart", function() w:StartDrag() end)
    hdr:SetScript("OnDragStop", function() w:StopDrag() end)

    w.btn = {
        settings = HeaderButton(w, DM:Icon("gear"), "Window settings", function(b) DM.Menu:Open(b, w:SettingsMenu()) end),
        segment = HeaderButton(w, DM:Icon("clock"), "Select segment", function(b) DM.Menu:Open(b, w:SegmentMenu()) end),
        mode = HeaderButton(w, DM:Icon("m_damage"), "Switch meter type", function(b) DM.Menu:Open(b, w:ModeMenu()) end),
        reset = HeaderButton(w, DM:Icon("reset"), "Reset all data", function() DM:ResetData() end),
        action = HeaderButton(w, DM:Icon("plus"), function() return w:ActionTip() end, function() w:WindowAction() end),
    }

    -- body: clipped list area
    local body = CreateFrame("Frame", nil, f)
    body:SetClipsChildren(true)
    body:EnableMouse(false)
    w.body = body
    w.sticky = NewRow(w, f)
    w.sticky:SetFrameLevel(f:GetFrameLevel() + 8)
    w.sticky:Hide()
    w.stickySep = f:CreateTexture(nil, "OVERLAY")
    w.stickySep:SetTexture(GUI.Media.tex.white)
    w.stickySep:SetVertexColor(0, 0, 0, 1)
    w.stickySep:Hide()
    w.empty = body:CreateFontString(nil, "OVERLAY")
    DM:ApplyFont(w.empty, nil, 11)
    w.empty:SetPoint("CENTER", body, "CENTER", 0, 0)
    w.empty:SetTextColor(0.6, 0.62, 0.66, 1)
    w.empty:SetWidth(200)

    -- window border (optionally below the header)
    w.borderFrame = CreateFrame("Frame", nil, f)
    w.borderFrame:EnableMouse(false)
    GUI:CreateBackdrop(w.borderFrame)
    GUI:SetBackdropColor(w.borderFrame, 0, 0, 0, 0)

    -- resize grip + lock
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -1, 1)
    grip:SetFrameLevel(f:GetFrameLevel() + 30)
    grip.tex = grip:CreateTexture(nil, "OVERLAY")
    grip.tex:SetAllPoints()
    grip.tex:SetTexture(DM:Icon("resize"))
    grip:SetAlpha(0)
    grip:SetScript("OnEnter", function(self) w:OnHover(true); if not w:IsLocked() then self:SetAlpha(0.8) end end)
    grip:SetScript("OnLeave", function() w:UpdateHoverParts() end)
    grip:SetScript("OnMouseDown", function(_, button) if button == "LeftButton" then w:StartResize() end end)
    grip:SetScript("OnMouseUp", function() w:StopResize() end)
    w.grip = grip
    local lock = CreateFrame("Button", nil, f)
    lock:SetSize(12, 12)
    lock:SetFrameLevel(f:GetFrameLevel() + 30)
    lock.tex = lock:CreateTexture(nil, "OVERLAY")
    lock.tex:SetAllPoints()
    lock:SetAlpha(0)
    lock:SetScript("OnEnter", function(self)
        w:OnHover(true)
        self:SetAlpha(0.9)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(w:IsLocked() and "Locked - click to unlock" or "Unlocked - click to lock", 1, 1, 1)
        GameTooltip:Show()
    end)
    lock:SetScript("OnLeave", function() GameTooltip_Hide(); w:UpdateHoverParts() end)
    lock:SetScript("OnClick", function() w:SetLocked(not w:IsLocked()) end)
    w.lock = lock

    return w
end

-------------------------------------------------------------------------------
-- Binding to a DB window / parking
-------------------------------------------------------------------------------
function Window:DB() return DM:WinDB(self.index) end

function Window:Bind(i)
    self.index = i
    self.active = true
    self.sessionID, self.segInfo = nil, nil
    self.offset = 0
    self.homeShown = false
    if self.CloseBreakdown then self:CloseBreakdown(true) end
    if self.HideHome then self:HideHome(true) end
    local wdb = self:DB()
    GUI:SetMoverEnabled(self.key, true)
    GUI:SetMoverSize(self.key, wdb.width, wdb.height)
    if DM.EditTabs then GUI:SetMoverSettings(self.key, DM:EditTabs(i)) end
    self.root:SetSize(wdb.width, wdb.height)
    self.root:Show()
    self.style = nil
    self:ApplyStyle()
    self:UpdateVisibility()
end

function Window:Park()
    self.active = false
    self.root:Hide()
    GUI:SetMoverEnabled(self.key, false)
    if self.CloseBreakdown then self:CloseBreakdown(true) end
    if DM.HideTooltip then DM:HideTooltip() end
end

function Window:IsLocked() return self.active and self:DB().locked end

function Window:SetLocked(v)
    self:DB().locked = v and true or false
    self:UpdateLockIcon()
    self:LayoutButtons()
    GUI:NotifySettingsChanged()
end

function Window:IsDisplayed()
    return self.active and self.frame:IsShown() and self.root:IsShown()
end

-------------------------------------------------------------------------------
-- Style
-------------------------------------------------------------------------------
function Window:UpdateLockIcon()
    local locked = self:IsLocked()
    self.lock.tex:SetTexture(DM:Icon(locked and "lock" or "unlock"))
    self.lock:ClearAllPoints()
    if locked then
        self.lock:SetPoint("BOTTOMRIGHT", -3, 3)
    else
        self.lock:SetPoint("RIGHT", self.grip, "LEFT", -2, 0)
    end
    self:UpdateHoverParts()
end

function Window:IconColor()
    local h = DM:DB().header
    local m = h.iconColorMode or "accent"
    if m == "white" then return 1, 1, 1 end
    if m == "custom" then return DM:ColorOf(h.iconColor) end
    return T:Accent()
end

-- idle: full color at the chosen opacity; hover: brighter + soft highlight
function Window:PaintButton(btn, hover)
    local h = DM:DB().header
    local r, g, b = self:IconColor()
    local a = h.iconAlpha or 1
    btn.tex:SetDesaturated(true)
    if btn.dim then
        btn.tex:SetVertexColor(r, g, b, 1)
        btn.tex:SetAlpha(a * 0.35)
        btn.hl:Hide()
        return
    end
    if hover then
        btn.tex:SetVertexColor(r + (1 - r) * 0.45, g + (1 - g) * 0.45, b + (1 - b) * 0.45, 1)
        btn.tex:SetAlpha(1)
        btn.hl:SetVertexColor(r, g, b, 0.18)
        btn.hl:Show()
    else
        btn.tex:SetVertexColor(r, g, b, 1)
        btn.tex:SetAlpha(a)
        btn.hl:Hide()
    end
end

function Window:LayoutButtons()
    local db = DM:DB()
    local h = db.header
    local size = h.buttonSize or 24
    local hdrH = self.hdrH or 22
    size = min(size, hdrH + 6)
    -- laid out from the right edge: the saved left-to-right order, reversed
    local order = {}
    local lr = DM:ButtonOrder()
    for i = #lr, 1, -1 do
        local k = lr[i]
        if k ~= "reset" or not db.hideReset then order[#order + 1] = k end
    end
    self.btn.reset:SetShown(not db.hideReset)
    local x = -2
    local gap = tonumber(h.buttonSpacing) or 2
    for i, k in ipairs(order) do
        local btn = self.btn[k]
        btn:SetSize(size, size)
        btn:ClearAllPoints()
        btn:SetPoint("RIGHT", self.header, "RIGHT", x, 0)
        x = x - size - ((i < #order) and gap or 0)
    end
    self.btnLeft = self.btn[order[#order]]
    self.buttonsWidth = -x
    -- window action: + on the first window, x on the others
    local act = self.btn.action
    act.tex:SetTexture(DM:Icon(self.index == 1 and "plus" or "close"))
    act.dim = (self.index == 1 and DM:NumWindows() >= DM.MAX_WINDOWS) or (self.index > 1 and self:IsLocked())
    for _, btn in pairs(self.btn) do self:PaintButton(btn, false) end
    self.btn.mode.tex:SetTexture(DM:TypeIcon(self:DB().meter))
    self:UpdateHeaderIcons()
    self:UpdateTitle()
end

function Window:ActionTip()
    if self.index == 1 then
        if DM:NumWindows() >= DM.MAX_WINDOWS then return ("You can have up to %d windows"):format(DM.MAX_WINDOWS) end
        return "New window"
    end
    if self:IsLocked() then return "Unlock the window to close it" end
    return "Close window"
end

function Window:WindowAction()
    if self.index == 1 then DM:AddWindow() else DM:RemoveWindow(self.index) end
end

-- header icons hidden until the header is hovered (option)
function Window:UpdateHeaderIcons()
    local show = not DM:DB().header.mouseoverIcons or self.headerHover or GUI:IsUnlocked()
    for _, btn in pairs(self.btn) do
        btn:SetAlpha(show and 1 or 0)
        btn:EnableMouse(show and true or false)
    end
    self:UpdateTitle()
end

function Window:ApplyStyle()
    if not self.active then return end
    local db = DM:DB()
    local f = self.frame
    local look = db.look
    local px = Px(f)
    local h = db.header
    -- header
    local hdrH = SnapPx(h.height or 22, f)
    self.hdrH = hdrH
    self.header:SetHeight(hdrH)
    local hr, hg, hb = DM:ColorOf(h.color)
    local blizzHeader = look == "blizzard" and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("ui-damagemeters-header-bar")
    if blizzHeader then
        self.hdrBg:SetAtlas("ui-damagemeters-header-bar")
        self.hdrBg:SetVertexColor(1, 1, 1, h.alpha or 1)
    elseif look == "classic" then
        self.hdrBg:SetTexture(GUI.Media.tex.white)
        local br, bgc, bb = DM:ColorOf(db.bg.color)
        self.hdrBg:SetVertexColor(min(1, br * 1.6 + 0.05), min(1, bgc * 1.6 + 0.05), min(1, bb * 1.6 + 0.05), max(0.6, h.alpha or 1))
    else
        self.hdrBg:SetTexture(GUI.Media.tex.white)
        self.hdrBg:SetVertexColor(hr, hg, hb, h.alpha or 1)
    end
    local ls = (look == "blizzard") and 0 or (h.lineSize or 0)
    if look == "classic" then ls = 1 end
    self.hdrLine:SetHeight(max(px, ls * px))
    self.hdrLine:SetShown(ls > 0)
    if look == "classic" then self.hdrLine:SetVertexColor(0.41, 0.41, 0.41, 1)
    else self.hdrLine:SetVertexColor(DM:ColorOf(h.lineColor)) end
    -- title / timer
    local tc = h.title
    DM:ApplyFont(self.title, tc, tc.size)
    DM:ApplyFont(self.timer, tc, tc.size)
    if tc.accent then self.title:SetTextColor(T:Accent()) else self.title:SetTextColor(DM:ColorOf(tc.color)) end
    self.title:ClearAllPoints()
    self.title:SetPoint("LEFT", self.header, "LEFT", 6 + (tc.x or 0), tc.y or 0)
    self.timer:ClearAllPoints()
    self.timer:SetPoint("LEFT", self.title, "RIGHT", 4, 0)
    -- body background
    local bg = db.bg
    local br, bgg, bb = DM:ColorOf(bg.color)
    local below = hdrH
    self.bg:ClearAllPoints()
    self.bg:SetPoint("TOPLEFT", 0, -below)
    self.bg:SetPoint("BOTTOMRIGHT")
    if look == "classic" then
        self.bg:SetTexture("Interface\\Tooltips\\UI-Tooltip-Background")
        self.bg:SetVertexColor(br, bgg, bb, bg.alpha or 0.75)
    elseif bg.texture and bg.texture ~= "none" and bg.texture ~= "" then
        self.bg:SetTexture(GUI.Media:Statusbar(bg.texture))
        self.bg:SetVertexColor(br, bgg, bb, bg.alpha or 0.75)
    else
        self.bg:SetTexture(GUI.Media.tex.white)
        self.bg:SetVertexColor(br, bgg, bb, bg.alpha or 0.75)
    end
    self.bgTop:ClearAllPoints()
    self.bgTop:SetPoint("TOPLEFT", 0, -below)
    self.bgTop:SetPoint("TOPRIGHT", 0, -below)
    self.bgTop:SetHeight(20)
    if look == "blizzard" then
        local a = bg.alpha or 0.75
        self.bgTop:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, a * 0.5))
        self.bgTop:Show()
    else
        self.bgTop:Hide()
    end
    -- window border
    local bd = db.border
    local bsz = (look == "blizzard") and 0 or (bd.size or 0)
    if look == "classic" and bsz == 0 then bsz = 1 end
    self.borderFrame:ClearAllPoints()
    self.borderFrame:SetPoint("TOPLEFT", 0, (bd.includeHeader ~= false) and 0 or -hdrH)
    self.borderFrame:SetPoint("BOTTOMRIGHT")
    self.borderFrame:SetFrameLevel(f:GetFrameLevel() + 20)
    GUI:SetBorderSize(self.borderFrame, bsz)
    if bsz > 0 then self:ApplyBorderColor() end
    self.borderPx = bsz * px
    -- body
    local inset = self.borderPx or 0
    self.body:ClearAllPoints()
    self.body:SetPoint("TOPLEFT", inset, -hdrH)
    self.body:SetPoint("BOTTOMRIGHT", -inset, inset)
    -- rows
    local bars = db.bars
    self.rowH = SnapPx(max(6, bars.height or 18), f)
    self.spacing = SnapPx(bars.spacing or 2, f)
    self.stride = self.rowH + self.spacing
    local info = TYPE_INFO[self:DB().meter] or {}
    self.iconW = (bars.iconStyle ~= "none" and not info.noIcon) and self.rowH or 0
    for _, r in ipairs(self.rows) do r.style = -1 end
    self.sticky.style = -1
    self:UpdateLockIcon()
    self:LayoutButtons()
    self.styleGen = DM.gen
    if self.StyleViews then self:StyleViews() end
end

function Window:ApplyBorderColor()
    local bd = DM:DB().border
    local r, g, b, a
    if bd.colorMode == "class" then
        local _, class = UnitClass("player")
        r, g, b = U.ClassColor(class)
        a = bd.color[4] or 1
    elseif bd.colorMode == "accent" then
        r, g, b = T:Accent()
        a = bd.color[4] or 1
    else
        r, g, b, a = DM:ColorOf(bd.color)
    end
    GUI:SetBorderColor(self.borderFrame, r, g, b, a)
    local d = GUI:GetBackdrop(self.borderFrame)
    if not (d and d.border) then return end
    local e = d.border
    if bd.gradient then
        local er, eg, eb
        if bd.gradientEnd == "class" then
            local _, class = UnitClass("player")
            er, eg, eb = U.ClassColor(class)
        elseif bd.gradientEnd == "accent" then
            er, eg, eb = T:Accent()
        else
            er, eg, eb = DM:ColorOf(bd.gradientColor)
        end
        local c1, c2 = CreateColor(r, g, b, a), CreateColor(er, eg, eb, a)
        for _, t in pairs(e) do t:SetVertexColor(1, 1, 1, 1) end
        if bd.gradientDir == "VERTICAL" then
            -- top = start color, bottom = end color
            e.t:SetVertexColor(r, g, b, a)
            e.b:SetVertexColor(er, eg, eb, a)
            e.l:SetGradient("VERTICAL", c2, c1)
            e.r:SetGradient("VERTICAL", c2, c1)
        else
            e.l:SetVertexColor(r, g, b, a)
            e.r:SetVertexColor(er, eg, eb, a)
            e.t:SetGradient("HORIZONTAL", c1, c2)
            e.b:SetGradient("HORIZONTAL", c1, c2)
        end
    end
end

-------------------------------------------------------------------------------
-- Title / timer
-------------------------------------------------------------------------------
function Window:TitleText(plain)
    local wdb = self:DB()
    local label = DM:TypeLabel(wdb.meter)
    if self.sessionID then
        local s = self.segInfo
        local mark = DM:EncounterMark(self.sessionID, plain)
        if plain and mark ~= "" then
            return label .. " - " .. ((s and s.name) or "Combat") .. " " .. mark
        end
        return label .. " - " .. mark .. ((s and s.name) or "Combat")
    end
    if wdb.session == DM.SESSION_OVERALL then return "Overall " .. label end
    return label
end

function Window:UpdateTitle()
    if not self.active then return end
    self.title:SetText(self:TitleText())
    local iconsShown = not DM:DB().header.mouseoverIcons or self.headerHover or GUI:IsUnlocked()
    local avail = DM.Num(self.root:GetWidth(), 200) - 12 - (iconsShown and (self.buttonsWidth or 0) or 0)
    local tw = self.timer:GetText() ~= "" and (DM.Num(self.timer:GetUnboundedStringWidth(), 30) + 6) or 0
    local want = DM.Num(self.title:GetUnboundedStringWidth(), avail)
    self.title:SetWidth(max(10, min(want + 1, avail - tw)))
end

function Window:TimerSeconds()
    local wdb = self:DB()
    if self.sessionID then
        local s = self.segInfo
        return s and s.duration or 0
    end
    if wdb.session == DM.SESSION_OVERALL then return 0 end
    return DM:CurrentDuration()
end

function Window:UpdateTimer()
    if not self.active then return end
    local wdb = self:DB()
    local text = ""
    local overall = not self.sessionID and wdb.session == DM.SESSION_OVERALL
    if not wdb.hideTimer and not DM.preview and not self.editPreview and self.count > 0 and not overall then
        local sec = tonumber(self:TimerSeconds()) or 0
        if sec > 0 then text = "(" .. DM:FormatTime(sec) .. ")" end
    end
    if text ~= self.lastTimer then
        self.lastTimer = text
        self.timer:SetText(text)
        self:UpdateTitle()
    end
end

-------------------------------------------------------------------------------
-- Visibility / hover
-------------------------------------------------------------------------------
local moTicker
-- a hidden window takes no mouse (no OnEnter), so mouseover mode stays a
-- poll; the rect tests only run when the cursor moved (or once a second:
-- windows may move / show under a resting cursor)
local moX, moY, moAt = nil, nil, 0
local function MouseoverScan()
    local x, y = GetCursorPosition()
    local now = GetTime()
    local still = x == moX and y == moY and now - moAt < 1
    if not still then moX, moY, moAt = x, y, now end
    local any = false
    for _, w in pairs(DM.windows) do
        if w.active and w.mouseover then
            any = true
            if not still then
                local over = w.root:IsMouseOver()
                if over ~= w.frame:IsShown() then
                    w.frame:SetShown(over)
                    if over and w.pending then w.pending = nil; w:Refresh() end
                end
            end
        end
    end
    if not any and moTicker then
        moTicker:Cancel()
        moTicker = nil
    end
end

function Window:UpdateVisibility()
    if not self.active then return end
    local show, mo = DM:ShouldShow(self.index, self.count > 0)
    self.mouseover = show and mo or false
    if self.mouseover then
        show = self.root:IsMouseOver()
        moX = nil                        -- full check on the next scan
        if not moTicker then moTicker = C_Timer.NewTicker(0.15, MouseoverScan) end
    end
    self.frame:SetShown(show)
end

local hoverTicker
local function HoverScan()
    local any = false
    for _, w in pairs(DM.windows) do
        if w.hovered then
            local over = w.active and w.frame:IsShown() and w.frame:IsMouseOver()
            if not over then
                w.hovered = false
                w:UpdateHoverParts()
            else
                any = true
            end
            local hh = over and w.header:IsMouseOver() or false
            if hh ~= (w.headerHover or false) then
                w.headerHover = hh
                w:UpdateHeaderIcons()
            end
        end
    end
    if not any and hoverTicker then
        hoverTicker:Cancel()
        hoverTicker = nil
    end
end

function Window:OnHover()
    if not self.hovered then
        self.hovered = true
        self:UpdateHoverParts()
    end
    local hh = self.header:IsMouseOver()
    if hh ~= (self.headerHover or false) then
        self.headerHover = hh
        self:UpdateHeaderIcons()
    end
    if not hoverTicker then hoverTicker = C_Timer.NewTicker(0.1, HoverScan) end
end

function Window:UpdateHoverParts()
    local locked = self:IsLocked()
    local h = self.hovered or self.resizing
    self.grip:SetAlpha((h and not locked) and 0.35 or 0)
    self.grip:EnableMouse(not locked)
    self.lock:SetAlpha(h and 0.4 or 0)
end

-------------------------------------------------------------------------------
-- Dragging (header) with snapping to other meter windows
-------------------------------------------------------------------------------
local function OtherRects(self)
    local out = {}
    for _, o in pairs(DM.windows) do
        if o ~= self and o.active and o:IsDisplayed() then
            local l, b, r, t = DM.Rect(o)
            if l then out[#out + 1] = { l = l, b = b, r = r, t = t, w = r - l, h = t - b } end
        end
    end
    return out
end

local function Closest(cands, v)
    local best, bd
    for _, c in ipairs(cands) do
        local d = abs(c - v)
        if d <= SNAP and (not bd or d < bd) then best, bd = c, d end
    end
    return best
end

function Window:StartDrag()
    if self:IsLocked() or GUI:IsUnlocked() then return end
    self.dragging = true
    self.holder:SetMovable(true)
    self.holder:StartMoving()
end

function Window:StopDrag()
    if not self.dragging then return end
    self.dragging = false
    self.holder:StopMovingOrSizing()
    self.holder:SetUserPlaced(false)
    local l, b, r, t = DM.Rect(self)
    if not l then return end
    if self:DB().snap then
        local w, h = r - l, t - b
        local others = OtherRects(self)
        -- closest window only (edge distance)
        local best, bd
        for _, o in ipairs(others) do
            local dx = max(0, max(o.l - r, l - o.r))
            local dy = max(0, max(o.b - t, b - o.t))
            local d = dx * dx + dy * dy
            if not bd or d < bd then best, bd = o, d end
        end
        if best and bd <= (SNAP * 4) ^ 2 then
            local nx = Closest({ best.l, best.r, best.l - w, best.r - w }, l)
            local ny = Closest({ best.t, best.b, best.t + h, best.b + h }, t)
            if nx then l = nx end
            if ny then t = ny end
        end
    end
    GUI:SetMoverPosition(self.key, { point = "TOPLEFT", rel = "UIParent", relPoint = "BOTTOMLEFT", x = l, y = t, auto = false })
end

-------------------------------------------------------------------------------
-- Resizing (grip): keeps the top left corner, Shift = one axis
-------------------------------------------------------------------------------
-- rewrite a screen-relative position so its TOPLEFT stays where it is
function Window:PinTopLeft()
    local pos = GUI:GetMoverPosition(self.key)
    if not pos or (pos.rel or "UIParent") ~= "UIParent" or (pos.point == "TOPLEFT" and pos.relPoint == "BOTTOMLEFT") then return end
    local l, _, _, t = DM.Rect(self)
    if not l then return end
    GUI:SetMoverPosition(self.key, { point = "TOPLEFT", rel = "UIParent", relPoint = "BOTTOMLEFT", x = l, y = t, auto = false })
end

function Window:SetSize(wd, ht)
    local wdb = self:DB()
    wdb.width = max(DM.MIN_W, floor((wd or wdb.width) + 0.5))
    wdb.height = max(DM.MIN_H, floor((ht or wdb.height) + 0.5))
    self:PinTopLeft()
    self.root:SetSize(wdb.width, wdb.height)
    GUI:SetMoverSize(self.key, wdb.width, wdb.height)
    self:UpdateTitle()
    self:Refresh()
    if self.RefreshHome then self:RefreshHome() end
end

function Window:StartResize()
    if self:IsLocked() then return end
    local x, y = GetCursorPosition()
    local s = DM.Num(self.root:GetEffectiveScale(), 1)
    local wdb = self:DB()
    self.resizing = { x = x / s, y = y / s, w = DM.Num(self.root:GetWidth(), wdb.width), h = DM.Num(self.root:GetHeight(), wdb.height) }
    local others = OtherRects(self)
    self.grip:SetScript("OnUpdate", function()
        local rs = self.resizing
        if not rs then return end
        local cx, cy = GetCursorPosition()
        cx, cy = cx / s, cy / s
        local dw, dh = cx - rs.x, rs.y - cy
        if IsShiftKeyDown() then
            if not rs.axis then rs.axis = (abs(dw) >= abs(dh)) and "w" or "h" end
            if rs.axis == "w" then dh = 0 else dw = 0 end
        else
            rs.axis = nil
        end
        local nw = max(DM.MIN_W, rs.w + dw)
        local nh = max(DM.MIN_H, rs.h + dh)
        if self:DB().snap then
            local ws, hs = {}, {}
            for _, o in ipairs(others) do ws[#ws + 1] = o.w; hs[#hs + 1] = o.h end
            nw = Closest(ws, nw) or nw
            nh = Closest(hs, nh) or nh
        end
        nw, nh = SnapPx(nw, self.root), SnapPx(nh, self.root)
        self.root:SetSize(nw, nh)
        self:UpdateTitle()
        self:Paint()
    end)
    self:UpdateHoverParts()
end

function Window:StopResize()
    if not self.resizing then return end
    self.grip:SetScript("OnUpdate", nil)
    self.resizing = nil
    self:SetSize(DM.Num(self.root:GetWidth(), self:DB().width), DM.Num(self.root:GetHeight(), self:DB().height))
    self:UpdateHoverParts()
    GUI:NotifySettingsChanged()
end

-------------------------------------------------------------------------------
-- Meter type / segment
-------------------------------------------------------------------------------
function Window:SetMeter(t, silent)
    if not TYPE_INFO[t] then return end
    local wdb = self:DB()
    wdb.meter = t
    self.offset = 0
    if self.CloseBreakdown then self:CloseBreakdown(true) end
    if self.HideHome then self:HideHome(true) end
    local info = TYPE_INFO[t]
    local wantIcon = (DM:DB().bars.iconStyle ~= "none" and not info.noIcon)
    if (wantIcon and self.rowH or 0) ~= self.iconW then self:ApplyStyle() end
    self.btn.mode.tex:SetTexture(DM:TypeIcon(t))
    self:UpdateTitle()
    self:Refresh()
    if not silent then GUI:NotifySettingsChanged() end
end

function Window:SetSegment(sessionType, id, silent)
    local wdb = self:DB()
    if id then
        self.sessionID = id
        self.segInfo = DM:SegmentInfo(id)
    else
        self.sessionID, self.segInfo = nil, nil
        wdb.session = sessionType or DM.SESSION_CURRENT
    end
    self.offset = 0
    if self.CloseBreakdown then self:CloseBreakdown(true) end
    self:UpdateTitle()
    self:Refresh()
    if not silent and wdb.syncSegments then
        for _, o in pairs(DM.windows) do
            if o ~= self and o.active and o:DB().syncSegments then o:SetSegment(sessionType, id, true) end
        end
    end
    if not silent then GUI:NotifySettingsChanged() end
end

function Window:State()
    local wdb = self:DB()
    return { meter = wdb.meter, session = wdb.session, sessionID = self.sessionID, preview = self.editPreview }
end

-- Refresh only needs the state for the session lookup (GetSession keeps
-- nothing): one reused table per window instead of a new one per tick
function Window:RefreshState()
    local wdb = self:DB()
    local st = self.stateScratch
    if not st then
        st = {}
        self.stateScratch = st
    end
    st.meter, st.session, st.sessionID, st.preview = wdb.meter, wdb.session, self.sessionID, nil
    return st
end

-------------------------------------------------------------------------------
-- Data -> rows
-------------------------------------------------------------------------------
-- display list of a session (Deaths: chronological, real deaths only)
function Window:BuildList(session, meter)
    local src = session and session.combatSources
    if type(src) ~= "table" then return nil end
    if meter ~= MT.Deaths then return src end
    local list = self.deathList or {}
    self.deathList = list
    wipe(list)
    for i = #src, 1, -1 do
        local s = src[i]
        local rid = s.deathRecapID
        if not issecretvalue(rid) and type(rid) == "number" and rid > 0 and not DM:IsFeigned(s) then
            list[#list + 1] = s
        end
    end
    return list
end

-- death time text (secret times are stamped with the fight clock on first sight)
DM.deathStamps = {}
function DM:DeathTimeText(w, src)
    local wdb = w:DB()
    if not w.sessionID and wdb.session == DM.SESSION_OVERALL then return "" end
    local t = src.deathTimeSeconds
    if not issecretvalue(t) then
        if type(t) ~= "number" or t < 0 then return "" end
        return self:FormatTime(t)
    end
    local rid = Plain(src.deathRecapID)
    if not rid then return "" end
    local stamp = self.deathStamps[rid]
    if not stamp and self:IsLive() and not w.sessionID then
        stamp = self:CurrentDuration()
        self.deathStamps[rid] = stamp
    end
    return stamp and self:FormatTime(stamp) or ""
end

function Window:Refresh(fromTicker)
    if not self.active then return end
    if self.styleGen ~= DM.gen then self:ApplyStyle() end
    local needData = self.frame:IsShown() or DM:DB().visData ~= "ignore" or self.mouseover
    if not needData then
        self.pending = true
        return
    end
    local wdb = self:DB()
    local state = self:RefreshState()
    local session = DM:GetSession(state)
    local meter = wdb.meter
    local list = self:BuildList(session, meter)
    -- Edit Mode without data: sample rows so the window can be laid out
    self.editPreview = false
    if (not list or #list == 0) and GUI:IsUnlocked() then
        session = DM:PreviewSession(meter)
        list = self:BuildList(session, meter)
        self.editPreview = true
    end
    -- death recaps are read (and kept) as soon as the deaths show up
    if meter == MT.Deaths and list and not DM.preview and not self.editPreview and DM.WarmRecaps then
        DM:WarmRecaps(list)
    end
    self.session, self.list = session, list
    local count = list and min(#list, POOL_MAX) or 0
    local had = self.count > 0
    self.count = count
    self.fromTicker = fromTicker
    self:Paint()
    if (count > 0) ~= had and DM:DB().visData ~= "ignore" then self:UpdateVisibility() end
    self:UpdateTimer()
    if self.breakdownOpen and self.RefreshBreakdown then self:RefreshBreakdown() end
    if self.homeShown and self.RefreshHome and not self.customizing then self:RefreshHome() end
    if DM.RefreshTooltip then DM:RefreshTooltip(self) end
end

function Window:Scroll(delta)
    if self.homeShown or self.breakdownOpen then return end
    local maxOff = max(0, self.count - (self.fullRows or 0))
    local o = min(maxOff, max(0, self.offset - delta * 2))
    if o ~= self.offset then
        self.offset = o
        self:Paint()
    end
end

function Window:Paint()
    if not self.active then return end
    local list, count = self.list, self.count
    local bodyH = DM.Num(self.body:GetHeight(), 0)
    if bodyH <= 0 then bodyH = DM.Num(self.root:GetHeight(), self:DB().height) - (self.hdrH or 22) end
    local stride = self.stride or 20
    local fullRows = max(1, floor((bodyH + (self.spacing or 0)) / stride))
    local showRows = max(1, math.ceil(bodyH / stride))
    self.fullRows = fullRows
    self.offset = min(self.offset, max(0, count - fullRows))
    local meter = self:DB().meter
    local db = DM:DB()
    -- empty / overlays
    local overlay = self.homeShown or self.breakdownOpen
    self.body:SetShown(not overlay)
    if count == 0 then
        for _, r in ipairs(self.rows) do r:Hide() end
        self.sticky:Hide()
        self.stickySep:Hide()
        if meter == MT.AvoidableDamageTaken then
            self.empty:SetText("Avoidable damage is only tracked in dungeons and raids.")
        else
            self.empty:SetText("")
        end
        self.empty:SetWidth(max(60, DM.Num(self.root:GetWidth(), 200) - 20))
        self.empty:Show()
        return
    end
    self.empty:Hide()
    local maxV = self.session and self.session.maxAmount
    if issecretvalue(maxV) then
        -- keep the secret max
    elseif type(maxV) ~= "number" or maxV <= 0 then
        local top = list[1] and list[1].totalAmount
        maxV = BarValue(top)
    end
    -- plain values for the value gradient
    local grad
    if db.text.right.mode == "gradient" then
        local hi, lo, plain = nil, nil, true
        for i = 1, count do
            local v = list[i].totalAmount
            if issecretvalue(v) or type(v) ~= "number" then plain = false break end
            hi = (not hi or v > hi) and v or hi
            lo = (not lo or v < lo) and v or lo
        end
        if plain then
            grad = self.gradScratch or {}
            self.gradScratch = grad
            grad.hi, grad.lo, grad.v = hi, lo, nil
        end
    end
    -- own row pinned when scrolled out of view
    local pin, pinTop
    if db.pinSelf and meter ~= MT.Deaths and not overlay then
        for i = 1, count do
            if list[i].isLocalPlayer == true then
                if i <= self.offset then pin, pinTop = i, true
                elseif i > self.offset + fullRows then pin, pinTop = i, false end
                break
            end
        end
    end
    local first = self.offset + 1
    local slots = showRows
    local y0 = 0
    if pin then
        slots = max(1, fullRows - 1)
        if pinTop then y0 = -(stride + 1) end
    end
    local used = 0
    local mouse = not DM.preview and not self.editPreview
    local body = self.body
    for k = 1, slots do
        local idx = first + k - 1
        if idx > count then break end
        local r = self.rows[k]
        if not r then
            r = NewRow(self, body)
            self.rows[k] = r
        end
        StyleRow(self, r)
        -- re-anchor / mouse only when they changed (was every row every tick)
        local y = y0 - (k - 1) * stride
        if r.y ~= y then
            r.y = y
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", body, "TOPLEFT", 0, y)
            r:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, y)
        end
        local src = list[idx]
        if grad then grad.v = src.totalAmount end
        PaintRow(self, r, src, idx, maxV, meter, count, grad)
        if r.mouse ~= mouse then
            r.mouse = mouse
            r:EnableMouse(mouse)
        end
        used = k
    end
    for k = used + 1, #self.rows do
        self.rows[k]:Hide()
        self.rows[k].src = nil
    end
    -- sticky row
    if pin then
        local r = self.sticky
        StyleRow(self, r)
        r:ClearAllPoints()
        local inset = self.borderPx or 0
        if pinTop then
            r:SetPoint("TOPLEFT", self.body, "TOPLEFT", 0, 0)
            r:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", 0, 0)
            self.stickySep:ClearAllPoints()
            self.stickySep:SetPoint("TOPLEFT", r, "BOTTOMLEFT")
            self.stickySep:SetPoint("TOPRIGHT", r, "BOTTOMRIGHT")
        else
            r:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", inset, inset)
            r:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -inset, inset)
            self.stickySep:ClearAllPoints()
            self.stickySep:SetPoint("BOTTOMLEFT", r, "TOPLEFT")
            self.stickySep:SetPoint("BOTTOMRIGHT", r, "TOPRIGHT")
        end
        self.stickySep:SetHeight(Px(self.frame))
        local src = list[pin]
        if grad then grad.v = src.totalAmount end
        PaintRow(self, r, src, pin, maxV, meter, count, grad)
        self.stickySep:Show()
    else
        self.sticky:Hide()
        self.sticky.src = nil
        self.stickySep:Hide()
    end
end

-------------------------------------------------------------------------------
-- Header menus
-------------------------------------------------------------------------------
local function Toggle(w, key, label, after)
    return {
        text = label, keepOpen = true,
        active = function() return w:DB()[key] and true or false end,
        onClick = function()
            local wdb = w:DB()
            wdb[key] = not wdb[key]
            if after then after() end
            GUI:NotifySettingsChanged()
        end,
    }
end

function Window:SettingsMenu()
    local w = self
    local vis = function() DM:UpdateVisibility() end
    local items = {
        { header = "Window " .. self.index },
        Toggle(w, "hideInDungeon", "Hide in dungeons", vis),
        Toggle(w, "hideInRaid", "Hide in raids", vis),
        Toggle(w, "hideInDelve", "Hide in delves", vis),
        Toggle(w, "hideInPvP", "Hide in PvP", vis),
        Toggle(w, "hideOutside", "Hide outside instances", vis),
        "-",
        { input = true, text = "Width", min = DM.MIN_W, get = function() return w:DB().width end,
          set = function(v) w:SetSize(v, nil); GUI:NotifySettingsChanged() end },
        { input = true, text = "Height", min = DM.MIN_H, get = function() return w:DB().height end,
          set = function(v) w:SetSize(nil, v); GUI:NotifySettingsChanged() end },
        Toggle(w, "snap", "Snap to other windows"),
        Toggle(w, "locked", "Lock window", function() w:UpdateLockIcon(); w:LayoutButtons() end),
        Toggle(w, "hideTimer", "Hide timer", function() w.lastTimer = nil; w:UpdateTimer() end),
        "-",
        Toggle(w, "autoCurrent", "Back to Current on combat start"),
        Toggle(w, "autoSwapMythic", "Mythic+: Current at start, Overall at end"),
        Toggle(w, "syncSegments", "Sync segment selection"),
        { text = "Meter at Mythic+ start", children = function()
            local list = { {
                text = "Off", active = function() return (tonumber(w:DB().mythicStartType) or -1) < 0 end,
                onClick = function() w:DB().mythicStartType = -1; GUI:NotifySettingsChanged() end,
            }, "-" }
            for _, t in ipairs(DM.TYPE_ORDER) do
                list[#list + 1] = {
                    text = DM:TypeLabel(t), active = function() return w:DB().mythicStartType == t end,
                    onClick = function() w:DB().mythicStartType = t; GUI:NotifySettingsChanged() end,
                }
            end
            return list
        end },
        "-",
        { text = "Report to chat", children = function() return w:ReportMenu() end },
        { text = "Test bars", active = function() return DM.preview end, onClick = function() DM:SetPreview(not DM.preview) end },
        { text = "Open settings", onClick = function() GUI.Options:Open("damagemeter") end },
    }
    -- WoW Forever: no delves / Mythic+
    if GUI.isForever then
        local drop = { ["Hide in delves"] = true, ["Mythic+: Current at start, Overall at end"] = true,
                       ["Meter at Mythic+ start"] = true }
        for i = #items, 1, -1 do
            local it = items[i]
            if type(it) == "table" and drop[it.text] then table.remove(items, i) end
        end
    end
    return items
end

function Window:SegmentMenu()
    local w = self
    local items = {}
    local segs = DM:Segments()
    if #segs == 0 then
        items[1] = { header = "No combat segments yet" }
    end
    for _, s in ipairs(segs) do
        local id = s.id
        items[#items + 1] = {
            text = DM:EncounterMark(id) .. s.name, timer = s.duration and DM:FormatTime(s.duration) or nil,
            active = function() return w.sessionID == id end,
            onClick = function() w:SetSegment(nil, id) end,
        }
    end
    items[#items + 1] = "-"
    items[#items + 1] = {
        text = "Current fight", active = function() return not w.sessionID and w:DB().session == DM.SESSION_CURRENT end,
        onClick = function() w:SetSegment(DM.SESSION_CURRENT) end,
    }
    items[#items + 1] = {
        text = "Overall", active = function() return not w.sessionID and w:DB().session == DM.SESSION_OVERALL end,
        onClick = function() w:SetSegment(DM.SESSION_OVERALL) end,
    }
    return items
end

function Window:ModeMenu()
    local w = self
    local items = {}
    for _, g in ipairs(DM.GROUPS) do
        local children = {}
        local any = false
        for _, t in ipairs(DM.TYPE_ORDER) do
            if TYPE_INFO[t].group == g.key then
                if w:DB().meter == t then any = true end
                children[#children + 1] = {
                    text = DM:TypeLabel(t), active = function() return w:DB().meter == t end,
                    onClick = function() w:SetMeter(t) end,
                }
            end
        end
        items[#items + 1] = { text = g.label, children = children, active = any }
    end
    items[#items + 1] = "-"
    items[#items + 1] = { text = "Home screen", onClick = function() w:ShowHome() end }
    items[#items + 1] = { text = "Potions & Healthstones", onClick = function() w:OpenPotions() end,
                          tooltip = "Who healed how much with health potions and healthstones (after combat)." }
    return items
end

-------------------------------------------------------------------------------
-- Report to chat (out of combat, plain values only). Every report is sent
-- straight from the menu click (a hardware event: SAY / YELL outside
-- instances need one). SendChatMessage takes no secret values and is
-- blocked while C_ChatInfo.InChatMessagingLockdown() is true.
-------------------------------------------------------------------------------
local CHANNELS = { { "SAY", "Say" }, { "PARTY", "Party" }, { "RAID", "Raid" }, { "INSTANCE_CHAT", "Instance" },
                   { "GUILD", "Guild" }, { "WHISPER", "Whisper target" } }
local SECRET_REPORT = "The values are secret during combat. Report after the fight."
local MAX_LINE = 250

-- lines per report (top N / last N hits)
function DM:ReportCount()
    return max(1, min(25, floor(tonumber(self:DB().reportLines) or 5)))
end

-- display label of a view state's segment
function DM:StateLabel(st)
    if st.sessionID then
        local s = self:SegmentInfo(st.sessionID)
        return (s and s.name) or GUI:Tr("Combat")
    end
    if st.session == self.SESSION_OVERALL then return GUI:Tr("Overall") end
    return GUI:Tr("Current fight")
end

-- plain short name of a source (nil while secret)
local function ReportName(src)
    if type(src) ~= "table" then return nil end
    local n = src.isLocalPlayer == true and UnitName("player") or PlainString(src.name)
    if issecretvalue(n) or type(n) ~= "string" then return nil end
    return (Ambiguate and Ambiguate(n, "short")) or n
end
DM.ReportName = ReportName

-- cut a chat line on a UTF-8 character boundary
local function Cut(s)
    if #s <= 255 then return s end
    local i = 255
    while i > 1 do
        local b = s:byte(i + 1)
        if not b or b < 0x80 or b >= 0xC0 then break end
        i = i - 1
    end
    return s:sub(1, i)
end

-- joins items into as few chat lines as possible (first line with a prefix)
local function Pack(lines, prefix, items)
    local cur = prefix
    for _, it in ipairs(items) do
        local add = (cur == prefix) and it or (", " .. it)
        if #cur + #add > MAX_LINE and cur ~= prefix then
            lines[#lines + 1] = cur
            cur = "  " .. it
        else
            cur = cur .. add
        end
    end
    if cur ~= prefix then lines[#lines + 1] = cur end
end

local function ChannelDisabled(ch)
    if ch == "PARTY" then return not IsInGroup() end
    if ch == "RAID" then return not IsInRaid() end
    if ch == "INSTANCE_CHAT" then return not IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2) end
    if ch == "GUILD" then return not IsInGuild() end
    if ch == "WHISPER" then
        local isPlayer = UnitIsPlayer("target")
        if issecretvalue(isPlayer) or not isPlayer then return true end
        local n = UnitName("target")
        return issecretvalue(n) or n == nil
    end
    return false
end

-- sends plain lines to a channel (prints why when it can't)
function DM:SendReport(lines, channel)
    if InCombatLockdown() then GUI:Print(GUI:Tr("Reports are available after combat.")) return end
    local CI = C_ChatInfo
    if CI and CI.InChatMessagingLockdown then
        local ok, locked = pcall(CI.InChatMessagingLockdown)
        if ok and (issecretvalue(locked) or locked) then
            GUI:Print(GUI:Tr("Chat messages from addons are blocked right now. Report after the fight."))
            return
        end
    end
    local send = (CI and CI.SendChatMessage) or SendChatMessage
    if not send or type(lines) ~= "table" then return end
    local target
    if channel == "WHISPER" then
        local n, realm = UnitName("target")
        if issecretvalue(n) or issecretvalue(realm) or type(n) ~= "string" then return end
        target = (type(realm) == "string" and realm ~= "") and (n .. "-" .. realm) or n
    end
    for _, l in ipairs(lines) do
        if type(l) == "string" and not issecretvalue(l) and l ~= "" then
            pcall(send, Cut(l), channel, nil, target)
        end
    end
end

-- channel menu: provider() returns lines or nil, reason (called on click)
function DM:ChannelMenu(provider, header)
    local items = {}
    if header then items[1] = { header = header } end
    for _, c in ipairs(CHANNELS) do
        local ch = c[1]
        items[#items + 1] = {
            text = c[2], disabled = function() return ChannelDisabled(ch) end,
            onClick = function()
                if InCombatLockdown() then GUI:Print(GUI:Tr("Reports are available after combat.")) return end
                local lines, err = provider()
                if not lines then GUI:Print(GUI:Tr(err or "Nothing to report.")) return end
                DM:SendReport(lines, ch)
            end,
        }
    end
    return items
end

function Window:ReportLines(n)
    local list = self.list
    if not list or self.count == 0 or DM.preview or self.editPreview then return nil, "Nothing to report." end
    local meter = self:DB().meter
    local lines = { ("GravityUI: %s"):format(self:TitleText(true)) }
    for i = 1, min(n, self.count) do
        local s = list[i]
        local name, total, ps = s.name, s.totalAmount, s.amountPerSecond
        if s.isLocalPlayer == true then name = UnitName("player") end
        if issecretvalue(name) or issecretvalue(total) or issecretvalue(ps) then
            return nil, SECRET_REPORT
        end
        name = type(name) == "string" and ((Ambiguate and Ambiguate(name, "short")) or name) or "?"
        local value
        if meter == MT.Deaths then
            value = DM:DeathTimeText(self, s)
            -- deaths: what killed them (when the recap is known)
            local e = DM.KillingBlow and DM:KillingBlow(Plain(s.deathRecapID))
            local sp = e and e.spellName
            if PlainString(sp) then value = value .. "  " .. sp end
        elseif (TYPE_INFO[meter] or {}).count then
            value = tostring(total or 0)
        else
            value = ("%s (%s)"):format(DM:Abbrev(total or 0), DM:Abbrev(ps or 0))
        end
        lines[#lines + 1] = ("%d. %s  %s"):format(i, name, value)
    end
    return lines
end

function Window:Report(channel, n)
    local lines, err = self:ReportLines(n or DM:ReportCount())
    if not lines then GUI:Print(GUI:Tr(err)) return end
    DM:SendReport(lines, channel)
end

function Window:ReportMenu()
    local w = self
    local n = DM:ReportCount()
    return DM:ChannelMenu(function() return w:ReportLines(n) end, GUI:Tr("Top %d"):format(n))
end

-- spells of one source (drill-down / breakdown window)
function DM:SpellReportLines(st, guid, cid, meter, name)
    if InCombatLockdown() then return nil, SECRET_REPORT end
    if not name then return nil, SECRET_REPORT end
    local data = self:GetSource(st, guid, cid, meter)
    local spells = data and data.combatSpells
    if type(spells) ~= "table" or #spells == 0 then return nil, "Nothing to report." end
    local view, sum = {}, 0
    for i, s in ipairs(spells) do
        local v, id = s.totalAmount, s.spellID
        if issecretvalue(v) or issecretvalue(id) or issecretvalue(s.creatureName) then return nil, SECRET_REPORT end
        view[i] = s
        sum = sum + (tonumber(v) or 0)
    end
    table.sort(view, function(a, b) return (tonumber(a.totalAmount) or 0) > (tonumber(b.totalAmount) or 0) end)
    local info = TYPE_INFO[meter] or {}
    local lines = { ("GravityUI: %s - %s (%s)"):format(name, self:TypeLabel(meter), self:StateLabel(st)) }
    for i = 1, min(self:ReportCount(), #view) do
        local s = view[i]
        local sname = self.SpellName and self.SpellName(s.spellID)
        if issecretvalue(sname) or type(sname) ~= "string" then sname = "?" end
        local pet = PlainString(s.creatureName)
        if pet then sname = sname .. " (" .. pet .. ")" end
        local v = tonumber(s.totalAmount) or 0
        local amount = info.count and tostring(v) or self:Abbrev(v)
        if sum > 0 then
            lines[#lines + 1] = ("%d. %s  %s (%.1f%%)"):format(i, sname, amount, v / sum * 100)
        else
            lines[#lines + 1] = ("%d. %s  %s"):format(i, sname, amount)
        end
    end
    return lines
end

-- "<name> died to <spell> (<caster>): <amount> (<overkill> overkill)" and
-- the last hits (oldest first, compact)
function DM:RecapReportLines(target)
    if InCombatLockdown() then return nil, SECRET_REPORT end
    local events = self:ReadRecap(target.recapID)
    if not events then return nil, "The game has no death recap for this death." end
    local name = ReportName(target.src)
    if not name then return nil, SECRET_REPORT end
    for _, e in ipairs(events) do
        for _, k in ipairs({ "event", "spellName", "sourceName", "amount", "overkill", "timestamp", "hideCaster", "environmentalType" }) do
            if issecretvalue(e[k]) then return nil, SECRET_REPORT end
        end
    end
    local function Caster(e)
        if e.hideCaster == true then return nil end
        local c = e.sourceName
        if type(c) == "string" and c ~= "" then return (Ambiguate and Ambiguate(c, "short")) or c end
        return nil
    end
    local function SpellOf(e)
        local ev = e.event
        local n = e.spellName
        if ev == "ENVIRONMENTAL_DAMAGE" and type(e.environmentalType) == "string" then
            n = _G["ACTION_ENVIRONMENTAL_DAMAGE_" .. e.environmentalType:upper()] or e.environmentalType
        end
        if type(n) ~= "string" or n == "" then
            n = (ev == "SPELL_HEAL" or ev == "SPELL_PERIODIC_HEAL") and GUI:Tr("Heal")
                or (ev == "SWING_DAMAGE" and (ACTION_SWING or "Melee")) or "?"
        end
        return n
    end
    local kb = self:KillingBlow(target.recapID) or events[1]
    local kname = SpellOf(kb)
    local kc = Caster(kb)
    if kc then kname = kname .. " (" .. kc .. ")" end
    local head = "GravityUI: " .. GUI:Tr("%s died to %s"):format(name, kname)
    local amt = tonumber(kb.amount)
    if amt then head = head .. ": " .. self:Abbrev(amt) end
    local over = tonumber(kb.overkill)
    if over and over > 0 then head = head .. " (" .. GUI:Tr("%s overkill"):format(self:Abbrev(over)) .. ")" end
    local lines = { head }
    -- last N hits, oldest first, time before death
    local n = self:ReportCount()
    local tDeath = tonumber(events[1].timestamp)
    local items = {}
    for i = min(n, #events), 1, -1 do
        local e = events[i]
        local heal = e.event == "SPELL_HEAL" or e.event == "SPELL_PERIODIC_HEAL"
        local t = tonumber(e.timestamp)
        local s = ((tDeath and t) and ("-%.1fs "):format(max(0, tDeath - t)) or "") .. SpellOf(e)
        local a = tonumber(e.amount)
        if a then s = s .. " " .. (heal and "+" or "-") .. self:Abbrev(a) end
        items[#items + 1] = s
    end
    Pack(lines, GUI:Tr("Last hits:") .. " ", items)
    return lines
end

-- lines for whatever the drill-down panel shows
function DM:TargetReportLines(target)
    if not target then return nil, "Nothing to report." end
    if target.potions then return self:PotionReportLines(target.state) end
    if target.recapID then return self:RecapReportLines(target) end
    if target.meter == MT.EnemyDamageTaken then return nil, "Nothing to report." end
    return self:SpellReportLines(target.state, target.guid, target.cid, target.meter, ReportName(target.src))
end

-- Potions & Healthstones: who used them (amount healed), who didn't
function DM:PotionReportLines(st)
    if InCombatLockdown() then return nil, SECRET_REPORT end
    local data = self.PotionData and self:PotionData(st)
    if not data or #data == 0 then return nil, "Nothing to report." end
    local lines = { ("GravityUI: %s (%s)"):format(GUI:Tr("Potions & Healthstones"), self:StateLabel(st)) }
    local used, none = {}, {}
    for _, p in ipairs(data) do
        local n = ReportName(p.src) or "?"
        if p.amount > 0 then used[#used + 1] = ("%s %s"):format(n, self:Abbrev(p.amount)) else none[#none + 1] = n end
    end
    Pack(lines, GUI:Tr("Used:") .. " ", used)
    Pack(lines, GUI:Tr("Not used:") .. " ", none)
    return lines
end
