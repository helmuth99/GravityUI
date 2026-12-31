-------------------------------------------------------------------------------
-- GravityUI - Minimap: Icon Catcher drawer
--   toggle (square button or thin bar) on its own mover, flyout panel with a
--   grid or a name list, a row of pinned buttons that always stays visible,
--   flat square skin / Masque, our own GravityUI button and proxy buttons
--   for Addon Compartment entries.
-- Open / close: click or hover, closes after the mouse left for a moment or
-- on a click elsewhere (never while one of the buttons' menus is open).
-------------------------------------------------------------------------------
local _, GUI = ...
local MM = GUI:GetModule("Minimap")
local T = GUI.Theme

local known, caught = MM.catcherKnown, MM.catcherCaught
local toggle, panel, row, emptyText
local labels = {}

local function CDB() return MM.db.catcher end

local ICONS = {
    logo = { tex = function() return GUI.Media.tex.logoS end, tint = true },
    gear = { tex = function() return [[Interface\Icons\INV_Misc_Gear_01]] end, crop = true },
    bag  = { tex = function() return [[Interface\Icons\INV_Misc_Bag_08]] end, crop = true },
    map  = { tex = function() return [[Interface\Icons\INV_Misc_Map02]] end, crop = true },
}
MM.CATCHER_ICONS = ICONS

-------------------------------------------------------------------------------
-- Extensions (other modules hook in here, e.g. the Error Catcher)
--   MM:RegisterToggleExtension(key, {
--       tint    = function() return r, g, b end,   -- toggle color (nil = normal look)
--       tooltip = function(tt, cfg) end,           -- extra lines in the toggle tooltip
--       clicks  = function(cfg) return { { button = "LeftButton", shift = true|nil,
--                     label = "English text", fn = function() end }, ... } end,
--   })   a click listed here replaces the toggle's own action for that click
--   MM:RegisterDrawerButton({ id = "GlobalName", label = "...", icon = path, crop = true,
--       want = function() return bool end,         -- in the drawer at all?
--       onClick = function(btn, button) end, onEnter = function(btn) end,
--       update = function(btn) end })              -- own look (tint / badge)
--   MM:RefreshExtensions()                         -- their state changed
-- Drawer buttons are own proxy buttons (source "own"): created on the next
-- scan, caught while want() is true, parked hidden otherwise.
-------------------------------------------------------------------------------
local toggleExt, toggleExtOrder = {}, {}
local drawerButtons = {}

function MM:RegisterToggleExtension(key, def)
    if not toggleExt[key] then toggleExtOrder[#toggleExtOrder + 1] = key end
    toggleExt[key] = def
end

function MM:RegisterDrawerButton(def)
    drawerButtons[#drawerButtons + 1] = def
end

local function ExtTint()
    for _, key in ipairs(toggleExtOrder) do
        local fn = toggleExt[key].tint
        if fn then
            local ok, r, g, b = pcall(fn)
            if ok and type(r) == "number" then return r, g, b end
        end
    end
    return nil
end

local function ExtClicks(cfg)
    local out = {}
    for _, key in ipairs(toggleExtOrder) do
        local fn = toggleExt[key].clicks
        if fn then
            local ok, list = pcall(fn, cfg)
            if ok and type(list) == "table" then
                for _, c in ipairs(list) do out[#out + 1] = c end
            end
        end
    end
    return out
end

-- the extension click for this mouse button + Shift state (or nil)
local function ExtClaim(cfg, button)
    local shift = IsShiftKeyDown() and true or false
    for _, c in ipairs(ExtClicks(cfg)) do
        if c.button == button and (c.shift and true or false) == shift then return c end
    end
    return nil
end

function MM:DrawerPanel()
    return panel or UIParent
end

function MM:IsDrawerOpen()
    return panel and panel:IsShown() or false
end

-------------------------------------------------------------------------------
-- Skin (flat square) / Masque
-------------------------------------------------------------------------------
local JUNK_IDS = { [136430] = true, [136467] = true, [136477] = true, [136441] = true }
local JUNK_PATTERNS = { "trackingborder", "ui%-minimap%-background", "zoombutton%-highlight", "minimap%-border" }

local function IconOf(f)
    local icon = rawget(f, "icon") or rawget(f, "Icon")
    if type(icon) == "table" and icon.IsObjectType and icon:IsObjectType("Texture") then return icon end
    return nil
end

local function IsJunk(f, r, icon)
    if r == icon then return false end
    if r == rawget(f, "border") or r == rawget(f, "background") then return true end
    local tex = r.GetTexture and r:GetTexture()
    if type(tex) == "number" and JUNK_IDS[tex] then return true end
    if type(tex) == "string" then
        local l = tex:lower()
        for _, p in ipairs(JUNK_PATTERNS) do
            if l:find(p) then return true end
        end
    end
    local name = r.GetName and r:GetName()
    if name and (name:find("Border$") or name:find("Background$")) then return true end
    return false
end

local function SavePoints(f)
    local pts = {}
    for i = 1, (f:GetNumPoints() or 0) do
        local p, rel, rp, x, y = f:GetPoint(i)
        pts[i] = { p, rel, rp, x, y }
    end
    return pts
end

local masqueGroup
local function Masque()
    if masqueGroup ~= nil then return masqueGroup or nil end
    local ls = rawget(_G, "LibStub")
    local lib = ls and ls("Masque", true)
    masqueGroup = lib and lib:Group("GravityUI", "Icon Catcher") or false
    return masqueGroup or nil
end

local function StyleBackdrop(f)
    GUI:CreateBackdrop(f)
    local r, g, b = T:Color("bg")
    GUI:SetBackdropColor(f, r, g, b, 0.85)
    GUI:SetBorderSize(f, 1)
    GUI:SetBorderColor(f, T:Color("border"))
end

function MM:SkinCaught(f, e)
    local cfg = CDB()
    local fd = self:FD(f)
    local own = (e.source == "own" or e.source == "compartment")
    -- Blizzard buttons keep their own look (their textures are never touched)
    if e.source == "blizzard" then return end
    if cfg.masque and not own then
        local g = Masque()
        if g and not fd.masqued then
            fd.masqued = pcall(g.AddButton, g, f, { Icon = IconOf(f) })
        end
        return
    end
    if not (cfg.skin or own) then return end
    local icon = IconOf(f)
    if not fd.skin then
        local s = { junk = {} }
        for _, r in ipairs({ f:GetRegions() }) do
            if r.IsObjectType and r:IsObjectType("Texture") and IsJunk(f, r, icon) then
                s.junk[r] = r:GetAlpha()
            end
        end
        local hl = f.GetHighlightTexture and f:GetHighlightTexture()
        if hl and hl ~= icon and IsJunk(f, hl, icon) then s.junk[hl] = hl:GetAlpha() end
        if icon then
            s.icon, s.iconPoints = icon, SavePoints(icon)
            s.iconCoord = { icon:GetTexCoord() }
        end
        fd.skin = s
    end
    for r in pairs(fd.skin.junk) do r:SetAlpha(0) end
    if icon then
        local w = math.max(f:GetWidth() or 0, 1)
        local inset = math.max(1, w * 0.08)
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", f, "TOPLEFT", inset, -inset)
        icon:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -inset, inset)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    StyleBackdrop(f)
end

function MM:UnskinCaught(f)
    local fd = self:FD(f)
    fd.layer = nil
    if fd.masqued then
        local g = Masque()
        if g and g.RemoveButton then pcall(g.RemoveButton, g, f) end
        fd.masqued = nil
    end
    local s = fd.skin
    if s then
        for r, a in pairs(s.junk) do r:SetAlpha(a or 1) end
        local icon = s.icon
        if icon then
            icon:ClearAllPoints()
            for _, p in ipairs(s.iconPoints) do
                if p[1] then icon:SetPoint(p[1], p[2], p[3], p[4] or 0, p[5] or 0) end
            end
            if s.iconCoord and s.iconCoord[1] then icon:SetTexCoord(unpack(s.iconCoord)) end
        end
        fd.skin = nil
    end
    local bd = GUI:GetBackdrop(f)
    if bd then
        GUI:SetBackdropColor(f, 0, 0, 0, 0)
        GUI:SetBorderSize(f, 0)
    end
end

-------------------------------------------------------------------------------
-- Own GravityUI button + Addon Compartment proxies
-------------------------------------------------------------------------------
local function ProxyButton(name)
    local b = CreateFrame("Button", name, UIParent)
    b:SetSize(32, 32)
    b:RegisterForClicks("AnyUp")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    b.icon = icon
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.15)
    MM:Own(b)
    return b
end

local ownButton
function MM:EnsureOwnButton()
    if ownButton then return end
    local b = ProxyButton("GravityUI_CatcherButton")
    b.icon:SetTexture(GUI.Media.tex.logoS)
    b:SetScript("OnClick", function(_, button)
        -- Alt Manager may claim the click (its "right-click opens" option)
        local AM = GUI:GetModule("AltManager")
        if AM and AM.HandleMinimapClick and AM:HandleMinimapClick(button) then return end
        if button == "RightButton" then
            GUI:ToggleUnlocked()
        else
            GUI.Options:Toggle()
        end
    end)
    b:SetScript("OnEnter", function(self)
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("|cFF30D1FFGravity|rUI")
        GameTooltip:AddLine("Left-click: options", 0.8, 0.8, 0.8)
        local AM = GUI:GetModule("AltManager")
        local amLine = AM and AM.MinimapTooltipLine and AM:MinimapTooltipLine()
        if amLine then
            GameTooltip:AddLine(amLine, 0.8, 0.8, 0.8)
        else
            GameTooltip:AddLine("Right-click: Edit Mode", 0.8, 0.8, 0.8)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    ownButton = b
    local e = self:Consider(b, "own")
    e.id, e.label = "GravityUI", "GravityUI"
end

-- drawer buttons of other modules (MM:RegisterDrawerButton)
function MM:EnsureExtraButtons()
    for _, def in ipairs(drawerButtons) do
        -- created on first use only (a module that is off creates nothing)
        local wanted = true
        if def.want then
            local ok, v = pcall(def.want)
            wanted = (ok and v) and true or false
        end
        if not def.button and wanted then
            local b = ProxyButton(def.id)
            b.icon:SetTexture(def.icon or [[Interface\Icons\INV_Misc_QuestionMark]])
            if def.crop then b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
            b:SetScript("OnClick", function(self, button)
                if def.onClick then def.onClick(self, button) end
            end)
            b:SetScript("OnEnter", function(self)
                if def.onEnter then def.onEnter(self) end
            end)
            b:SetScript("OnLeave", GameTooltip_Hide)
            def.button = b
            local e = self:Consider(b, "own")
            e.id, e.label, e.want = def.id, def.label or def.id, def.want
            if def.update then pcall(def.update, b) end
        end
    end
end

local proxies = {}   -- id -> proxy button
local function StripCodes(s)
    return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

function MM:SyncCompartment()
    local cfg = CDB()
    local acf = _G.AddonCompartmentFrame
    local list = acf and rawget(acf, "registeredAddons")
    if not cfg.compartment or type(list) ~= "table" then return end
    -- addons that already have a minimap button are skipped
    local have = {}
    for _, e in pairs(known) do
        if e.source ~= "compartment" then have[e.label:lower()] = true end
    end
    for _, info in ipairs(list) do
        local text = StripCodes(info.text)
        if text ~= "" and not have[text:lower()]
            and not (cfg.ownButton and text:find("GravityUI", 1, true)) then
            local id = "compartment:" .. text
            local b = proxies[id]
            if not b then
                b = ProxyButton(nil)
                local icon = info.icon
                if type(icon) == "string" and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(icon) then
                    b.icon:SetAtlas(icon)
                else
                    b.icon:SetTexture(icon or [[Interface\Icons\INV_Misc_QuestionMark]])
                end
                b:SetScript("OnClick", function(self, button)
                    if info.func then pcall(info.func, self, { buttonName = button }, nil) end
                end)
                b:SetScript("OnEnter", function(self)
                    if info.funcOnEnter then
                        pcall(info.funcOnEnter, self)
                    else
                        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
                        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
                        GameTooltip:AddLine(text, 1, 1, 1)
                        GameTooltip:Show()
                    end
                end)
                b:SetScript("OnLeave", function(self)
                    if info.funcOnLeave then pcall(info.funcOnLeave, self) end
                    GameTooltip:Hide()
                end)
                proxies[id] = b
                local e = self:Consider(b, "compartment")
                e.id, e.label = id, text
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Toggle look
-------------------------------------------------------------------------------
function MM:ToggleSize()
    local cfg = CDB()
    if cfg.style == "BAR" then
        if cfg.barVertical then return cfg.barThickness, cfg.barLength end
        return cfg.barLength, cfg.barThickness
    end
    return cfg.buttonSize, cfg.buttonSize
end

local function StyleToggle()
    if not toggle then return end
    local cfg = CDB()
    local w, h = MM:ToggleSize()
    toggle:SetSize(w, h)
    GUI:SetMoverSize(MM.CATCHER_MOVER, w, h)
    if cfg.style == "BAR" then
        toggle.icon:Hide()
        local r, g, b = MM:ResolveColor(cfg.barColorMode, cfg.barColor)
        GUI:SetBackdropColor(toggle, r, g, b, 1)
        GUI:SetBorderSize(toggle, 1)
        GUI:SetBorderColor(toggle, T:Color("border"))
    else
        local ic = ICONS[cfg.icon] or ICONS.logo
        toggle.icon:SetTexture(ic.tex())
        toggle.icon:SetTexCoord(ic.crop and 0.08 or 0, ic.crop and 0.92 or 1, ic.crop and 0.08 or 0, ic.crop and 0.92 or 1)
        local inset = math.max(2, math.floor(cfg.buttonSize * 0.12))
        toggle.icon:ClearAllPoints()
        toggle.icon:SetPoint("TOPLEFT", inset, -inset)
        toggle.icon:SetPoint("BOTTOMRIGHT", -inset, inset)
        if ic.tint or cfg.iconColorMode ~= "white" then
            toggle.icon:SetVertexColor(MM:ResolveColor(cfg.iconColorMode, cfg.iconColor))
        else
            toggle.icon:SetVertexColor(1, 1, 1)
        end
        toggle.icon:Show()
        if cfg.showBackground then
            local r, g, b = T:Color("bg")
            GUI:SetBackdropColor(toggle, r, g, b, 0.9)
            GUI:SetBorderSize(toggle, 1)
            GUI:SetBorderColor(toggle, T:Color("border"))
        else
            GUI:SetBackdropColor(toggle, 0, 0, 0, 0)
            GUI:SetBorderSize(toggle, 0)
        end
    end
    -- an extension asks for attention (Error Catcher: new errors)
    local tr, tg, tb = ExtTint()
    if tr then
        if cfg.style == "BAR" then
            GUI:SetBackdropColor(toggle, tr, tg, tb, 1)
        else
            toggle.icon:SetVertexColor(tr, tg, tb)
            if cfg.showBackground then GUI:SetBorderColor(toggle, tr, tg, tb) end
        end
    end
    local r, g, b = T:Color("bg")
    GUI:SetBackdropColor(panel, r, g, b, 0.94)
    GUI:SetBorderColor(panel, T:Color("border"))
end

-------------------------------------------------------------------------------
-- Layout
-------------------------------------------------------------------------------
-- AUTO: away from the closest screen edge
function MM:DrawerDirection()
    local g = CDB().grow
    if g ~= "AUTO" then return g end
    local holder = GUI:GetMover(MM.CATCHER_MOVER)
    if not holder then return "DOWN" end
    local cx, cy = holder:GetCenter()
    if not (cx and cy) then return "DOWN" end
    local s = holder:GetEffectiveScale() / UIParent:GetEffectiveScale()
    cx, cy = cx * s, cy * s
    local uw, uh = UIParent:GetSize()
    if cx > uw * 2 / 3 then return "LEFT" end
    if cx < uw / 3 then return "RIGHT" end
    return (cy > uh / 2) and "DOWN" or "UP"
end

local function OnLeftHalf()
    local holder = GUI:GetMover(MM.CATCHER_MOVER)
    if not holder then return true end
    local cx = holder:GetCenter()
    if not cx then return true end
    local s = holder:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return cx * s < UIParent:GetWidth() / 2
end

local function OnTopHalf()
    local holder = GUI:GetMover(MM.CATCHER_MOVER)
    if not holder then return true end
    local _, cy = holder:GetCenter()
    if not cy then return true end
    local s = holder:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return cy * s > UIParent:GetHeight() / 2
end

-- strata / level of the container, locked so later reparents keep it
local function SetLayer(f, container)
    local fd = MM:FD(f)
    if fd.layer == container then return end
    local B = MM:Base()
    fd.busy = true
    if f.SetFixedFrameStrata then f:SetFixedFrameStrata(false) end
    if f.SetFixedFrameLevel then f:SetFixedFrameLevel(false) end
    B.SetFrameStrata(f, container:GetFrameStrata())
    B.SetFrameLevel(f, container:GetFrameLevel() + 5)
    if f.SetFixedFrameStrata then f:SetFixedFrameStrata(true) end
    if f.SetFixedFrameLevel then f:SetFixedFrameLevel(true) end
    fd.busy = false
    fd.layer = container
end

local function Place(f, container, point, x, y, size)
    local fd = MM:FD(f)
    -- current size (Blizzard buttons resize themselves with their atlas)
    local w, h = f:GetWidth(), f:GetHeight()
    local base = math.max(w or 0, h or 0, 1)
    local scale = size / base
    fd.busy = true
    MM:Base().SetScale(f, scale)
    fd.busy = false
    fd.slot = { parent = container, point = point, x = x / scale, y = y / scale }
    SetLayer(f, container)
    MM.CatcherReanchor(f)
end

local function Sorted(list)
    table.sort(list, function(a, b)
        local la, lb = known[a].label:lower(), known[b].label:lower()
        if la ~= lb then return la < lb end
        return known[a].id < known[b].id
    end)
    return list
end

local function Label(i)
    local fs = labels[i]
    if not fs then
        fs = panel:CreateFontString(nil, "OVERLAY")
        labels[i] = fs
    end
    MM:ApplyFont(fs, { size = 11, outline = "" })
    fs:SetTextColor(T:Color("text"))
    return fs
end

function MM:LayoutDrawer()
    if not panel then return end
    local cfg = CDB()
    local inDrawer, inRow = {}, {}
    local pinned = cfg.pinned or {}
    for f, e in pairs(known) do
        if caught[f] then
            local shown = f:IsShown() or (cfg.showHidden and e.source == "ldb" and panel:IsShown())
            if shown then
                if pinned[e.id] then inRow[#inRow + 1] = f else inDrawer[#inDrawer + 1] = f end
            else
                local fd = self:FD(f)
                fd.slot = nil
                -- keep hidden buttons inside the (hidden) panel
                if f:GetParent() ~= panel then MM.CatcherReanchor(f) end
            end
        end
    end
    Sorted(inDrawer)
    Sorted(inRow)
    self.drawerCount, self.rowCount = #inDrawer, #inRow

    local size = cfg.iconSize
    local sp, pad = cfg.spacing, cfg.padding
    local dir = self:DrawerDirection()
    local list = cfg.showNames
    local n = #inDrawer
    local cols = list and 1 or math.max(1, math.min(n, cfg.perRow))
    local rows = math.max(1, math.ceil(n / cols))

    -- grid: first button next to the toggle
    local right = (dir == "LEFT") or ((dir == "DOWN" or dir == "UP") and not OnLeftHalf())
    local bottom = (dir == "UP") or ((dir == "LEFT" or dir == "RIGHT") and not OnTopHalf())
    local vpt = bottom and "BOTTOM" or "TOP"
    local hpt = right and "RIGHT" or "LEFT"
    local labelW = 0
    for i = 1, #labels do labels[i]:Hide() end
    for i, f in ipairs(inDrawer) do
        local c = (i - 1) % cols
        local r = math.floor((i - 1) / cols)
        local x = pad + c * (size + sp)
        local y = pad + r * (size + sp)
        Place(f, panel, vpt .. hpt, right and -x or x, bottom and y or -y, size)
        if list then
            local fs = Label(i)
            fs:SetText(known[f].label)
            fs:ClearAllPoints()
            local lx = pad + size + 6
            fs:SetPoint(hpt, panel, vpt .. hpt, right and -lx or lx, (bottom and 1 or -1) * (y + size / 2))
            fs:SetJustifyH(right and "RIGHT" or "LEFT")
            fs:Show()
            labelW = math.max(labelW, fs:GetUnboundedStringWidth())
        end
    end
    local w = pad * 2 + cols * size + (cols - 1) * sp
    if list and n > 0 then w = w + 6 + labelW + 4 end
    local h = pad * 2 + rows * size + (rows - 1) * sp
    if n == 0 then
        emptyText:Show()
        w, h = math.max(w, emptyText:GetUnboundedStringWidth() + 16), math.max(h, 24)
    else
        emptyText:Hide()
    end
    panel:SetSize(w, h)
    panel:ClearAllPoints()
    local gap = 2
    if dir == "DOWN" then
        panel:SetPoint("TOP" .. hpt, toggle, "BOTTOM" .. hpt, 0, -gap)
    elseif dir == "UP" then
        panel:SetPoint("BOTTOM" .. hpt, toggle, "TOP" .. hpt, 0, gap)
    elseif dir == "LEFT" then
        panel:SetPoint(vpt .. "RIGHT", toggle, vpt .. "LEFT", -gap, 0)
    else
        panel:SetPoint(vpt .. "LEFT", toggle, vpt .. "RIGHT", gap, 0)
    end

    -- pinned row: perpendicular to the flyout, always visible
    local horizontal = (dir == "DOWN" or dir == "UP")
    local rowDir
    if horizontal then rowDir = OnLeftHalf() and "RIGHT" or "LEFT" else rowDir = OnTopHalf() and "DOWN" or "UP" end
    row:ClearAllPoints()
    local rn = #inRow
    local rw = horizontal and (rn * size + math.max(0, rn - 1) * sp) or size
    local rh = horizontal and size or (rn * size + math.max(0, rn - 1) * sp)
    row:SetSize(math.max(rw, 1), math.max(rh, 1))
    if rowDir == "RIGHT" then row:SetPoint("LEFT", toggle, "RIGHT", sp + 2, 0)
    elseif rowDir == "LEFT" then row:SetPoint("RIGHT", toggle, "LEFT", -(sp + 2), 0)
    elseif rowDir == "DOWN" then row:SetPoint("TOP", toggle, "BOTTOM", 0, -(sp + 2))
    else row:SetPoint("BOTTOM", toggle, "TOP", 0, sp + 2) end
    for i, f in ipairs(inRow) do
        local off = (i - 1) * (size + sp)
        if rowDir == "RIGHT" then Place(f, row, "LEFT", off, 0, size)
        elseif rowDir == "LEFT" then Place(f, row, "RIGHT", -off, 0, size)
        elseif rowDir == "DOWN" then Place(f, row, "TOP", 0, -off, size)
        else Place(f, row, "BOTTOM", 0, off, size) end
    end
    row:SetShown(rn > 0 and toggle:IsShown())

    -- skins can be reset by their owners: re-apply the stripped regions
    for f in pairs(caught) do
        local s = self:FD(f).skin
        if s then for r in pairs(s.junk) do r:SetAlpha(0) end end
    end
end

function MM:QueueLayout()
    MM.Later("catcher-layout", function() MM:LayoutDrawer() end)
end

-------------------------------------------------------------------------------
-- Open / close
-------------------------------------------------------------------------------
local closeWatch = CreateFrame("Frame")
local awayTime = 0

local function AnyMenuOpen()
    local mgr = Menu and Menu.GetManager and Menu.GetManager()
    if mgr and mgr.IsAnyMenuOpen then
        local ok, open = pcall(mgr.IsAnyMenuOpen, mgr)
        if ok and open then return true end
    end
    local dd = _G.DropDownList1
    return dd and dd:IsShown() or false
end

local function MouseInside()
    return (panel and panel:IsMouseOver(2, -2, -2, 2)) or (toggle and toggle:IsMouseOver(2, -2, -2, 2))
        or (row and row:IsShown() and row:IsMouseOver())
end

function MM:OpenDrawer()
    if not panel or not CDB().enabled then return end
    panel:Show()
    if CDB().showHidden then
        for f, e in pairs(known) do
            if caught[f] and e.source == "ldb" and not f:IsShown() then f:Show() end
        end
    end
    self:LayoutDrawer()
    awayTime = 0
    closeWatch:RegisterEvent("GLOBAL_MOUSE_DOWN")
    self:Tick("catcher-close", function(elapsed)
        local delay = CDB().closeDelay or 0
        if delay <= 0 or AnyMenuOpen() then return end
        if MouseInside() then
            awayTime = 0
        else
            awayTime = awayTime + (elapsed or 0.1)
            if awayTime >= delay then MM:CloseDrawer() end
        end
    end, 0.1)
    if toggle then toggle:SetAlpha(1) end
end

function MM:CloseDrawer()
    if not panel then return end
    panel:Hide()
    closeWatch:UnregisterEvent("GLOBAL_MOUSE_DOWN")
    self:Untick("catcher-close")
    -- buttons the addon itself hid go back to hidden
    if CDB().showHidden then
        for f, e in pairs(known) do
            local db = rawget(f, "db")
            if caught[f] and e.source == "ldb" and type(db) == "table" and db.hide then f:Hide() end
        end
        self:QueueLayout()
    end
end

function MM:ToggleDrawer()
    if self:IsDrawerOpen() then self:CloseDrawer() else self:OpenDrawer() end
end

closeWatch:SetScript("OnEvent", function(_, _, button)
    if not MM:IsDrawerOpen() then return end
    if button ~= "LeftButton" and button ~= "RightButton" then return end
    C_Timer.After(0, function()
        if MM:IsDrawerOpen() and not MouseInside() and not AnyMenuOpen() then MM:CloseDrawer() end
    end)
end)

-- toggle fades out while unused (optional)
local idle = 0
-- hover rects only re-tested when the cursor moved (or once a second);
-- a resting cursor cannot enter / leave them
local curX, curY, curAt, inside = nil, nil, 0, false
local function CachedInside()
    local x, y = GetCursorPosition()
    local now = GetTime()
    if x ~= curX or y ~= curY or now - curAt >= 1 then
        curX, curY, curAt = x, y, now
        inside = MouseInside() and true or false
    end
    return inside
end

local function FadePoll(elapsed)
    if not toggle then return end
    local cfg = CDB()
    if not cfg.fade or GUI:IsUnlocked() or MM:IsDrawerOpen() or CachedInside() then
        idle = 0
        if toggle:GetAlpha() < 1 then toggle:SetAlpha(1) end
        if row then row:SetAlpha(1) end
        return
    end
    idle = idle + (elapsed or 0.25)
    if idle >= (cfg.fadeDelay or 10) and toggle:GetAlpha() > cfg.fadeAlpha then
        toggle:SetAlpha(cfg.fadeAlpha)
        if row then row:SetAlpha(cfg.fadeAlpha) end
    end
end

-------------------------------------------------------------------------------
-- Build / refresh
-------------------------------------------------------------------------------
local function ToggleTooltip(self)
    local cfg = CDB()
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(T:AccentText("Icon Catcher"))
    GameTooltip:AddLine(("%d addon buttons"):format((MM.drawerCount or 0) + (MM.rowCount or 0)), 1, 1, 1)
    for _, key in ipairs(toggleExtOrder) do
        local fn = toggleExt[key].tooltip
        if fn then pcall(fn, GameTooltip, cfg) end
    end
    -- clicks: extension clicks replace the plain ones
    local clicks = ExtClicks(cfg)
    local left
    for _, c in ipairs(clicks) do
        if c.button == "LeftButton" and not c.shift then left = c end
    end
    if left then
        GameTooltip:AddLine(GUI:Tr("Left-click: %s"):format(GUI:Tr(left.label)), 0.8, 0.8, 0.8)
    elseif cfg.openOn == "click" then
        GameTooltip:AddLine("Left-click: open / close", 0.8, 0.8, 0.8)
    end
    for _, c in ipairs(clicks) do
        if c.button == "LeftButton" and c.shift then
            GameTooltip:AddLine(GUI:Tr("Shift-click: %s"):format(GUI:Tr(c.label)), 0.8, 0.8, 0.8)
        end
    end
    GameTooltip:AddLine("Right-click: Icon Catcher settings", 0.8, 0.8, 0.8)
    GameTooltip:Show()
end

function MM:BuildDrawer()
    if toggle then return end
    local holder = GUI:GetMover(self.CATCHER_MOVER)
    toggle = CreateFrame("Button", "GravityUI_IconCatcherToggle", UIParent)
    toggle:SetPoint("CENTER", holder, "CENTER", 0, 0)
    toggle:SetFrameStrata("MEDIUM")
    toggle:SetFrameLevel(10)
    toggle:RegisterForClicks("AnyUp")
    GUI:CreateBackdrop(toggle)
    local icon = toggle:CreateTexture(nil, "ARTWORK")
    toggle.icon = icon
    local hl = toggle:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.12)
    toggle:SetScript("OnClick", function(_, button)
        local claim = ExtClaim(CDB(), button)
        if claim then
            local ok, err = pcall(claim.fn)
            if not ok then geterrorhandler()(err) end
            return
        end
        if button == "RightButton" then
            GUI.Options:Open("minimap", "catcher")
        elseif CDB().openOn == "click" or not MM:IsDrawerOpen() then
            MM:ToggleDrawer()
        end
    end)
    toggle:SetScript("OnEnter", function(self)
        self:SetAlpha(1)
        if CDB().openOn == "hover" and not MM:IsDrawerOpen() then MM:OpenDrawer() end
        ToggleTooltip(self)
    end)
    toggle:SetScript("OnLeave", GameTooltip_Hide)
    self:Own(toggle)

    panel = CreateFrame("Frame", "GravityUI_IconCatcherPanel", UIParent)
    panel:SetFrameStrata("DIALOG")
    panel:SetFrameLevel(20)
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    GUI:CreateBackdrop(panel, { shadow = true })
    panel:Hide()
    emptyText = panel:CreateFontString(nil, "OVERLAY")
    MM:ApplyFont(emptyText, { size = 11, outline = "" })
    emptyText:SetPoint("CENTER")
    emptyText:SetText("No addon buttons caught")
    self:Own(panel)

    row = CreateFrame("Frame", "GravityUI_IconCatcherRow", UIParent)
    row:SetFrameStrata("MEDIUM")
    row:SetFrameLevel(10)
    self:Own(row)

    GUI:On("UNLOCK_CHANGED", panel, function() MM:RefreshDrawer() end)
    GUI:On("MOVER_MOVED", panel, function(_, _, key)
        if key == MM.CATCHER_MOVER or key == MM.MOVER then MM:QueueLayout() end
    end)
end

function MM:RefreshDrawer()
    if not toggle then return end
    local cfg = CDB()
    StyleToggle()
    emptyText:SetTextColor(T:Color("textDim"))
    toggle:SetShown(cfg.enabled and true or false)
    -- idle fade poll only while the catcher is on and fading is wanted
    if cfg.enabled and cfg.fade then
        self:Tick("catcher-fade", FadePoll, 0.25)
    else
        self:Untick("catcher-fade")
        idle = 0
        toggle:SetAlpha(1)
        row:SetAlpha(1)
    end
    if not cfg.enabled then
        self:CloseDrawer()
        row:Hide()
        return
    end
    -- restyle caught buttons (skin / masque switches)
    for f, e in pairs(known) do
        if caught[f] then
            self:UnskinCaught(f)
            self:SkinCaught(f, e)
        end
    end
    for _, def in ipairs(drawerButtons) do
        if def.button and def.update then pcall(def.update, def.button) end
    end
    self:LayoutDrawer()
end

-- state of an extension changed: toggle color, drawer button look and
-- whether a drawer button is wanted at all
function MM:RefreshExtensions()
    if not (self.isSetup and toggle) then return end
    StyleToggle()
    local changed = false
    for _, def in ipairs(drawerButtons) do
        local want = false
        if def.want then
            local ok, v = pcall(def.want)
            want = (ok and v) and true or false
        end
        if def.lastWant ~= want then
            def.lastWant = want
            changed = true
        end
        if def.button and def.update then pcall(def.update, def.button) end
    end
    if changed then
        if CDB().enabled then self:ScanButtons() end   -- creates a button on first use
        self:ApplyCatches()
    end
end
