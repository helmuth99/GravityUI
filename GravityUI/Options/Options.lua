-------------------------------------------------------------------------------
-- GravityUI - Options window
--
--   GUI.Options:RegisterPage({
--       key = "unitframes", label = "Unit Frames", group = "Modules", order = 10,
--       desc = "...", module = "UnitFrames",       -- module = power toggle in sidebar
--       quick = true,                              -- listed in the top quick section
--       noScopedSearch = true,                     -- title-bar search: "All" only, no page scope
--       tabs = { { key = "general", label = "General", build = fn }, ... },
--       -- or a single build = function(content, width) return layout end
--       preview = {                                -- optional live preview (see below)
--           height = 128,
--           build = function(host, api) return handle end,
--           skipTabs = { general = true },         -- tabs without the strip
--           skipSubs = { ["raid/copy"] = true },   -- sub-tabs without it ("tab/sub")
--       },
--   })
-- Tabs/pages are built lazily; the returned layout (anything with :Refresh)
-- is refreshed whenever it is shown.
--
-- Live preview: a fixed strip between the tab bars and the scrolling settings
-- (it does not scroll), only on pages that register one. build(host, api)
-- runs once, on the first show; host is an empty frame filling the strip.
-- The returned handle may have:
--   handle:Refresh(ctx)   ctx = { page =, tab =, sub = } - on show, tab /
--                         sub-tab change and after every settings, profile,
--                         theme or color change (at most once per frame)
-- api.Jump(target)        select page / tab / sub-tab, scroll to a section (or
--                         one row of it) and flash it - the search jump
-- api.Path(target, sep)   "Tab  ›  Sub-tab  ›  Section" (translated; sep optional)
--   target = { page =, tab =, sub =, section = "English title", label = "English row label" }
--            (+ fallback = another target, used when that section is not found;
--             + before = function run before the tab is selected, e.g. to pick
--             the frame group a rebuilt tab shows)
-- The strip can be collapsed (remembered per page, account-wide).
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local T = GUI.Theme

local O = { pages = {} }

-- sidebar footer: only the version ("v2.0.0"; development checkouts: "dev")
function O.VersionText()
    local v = tostring(GUI.version or "dev")
    if v:match("^%d") then v = "v" .. v end
    return v
end
GUI.Options = O

local WIDTH, HEIGHT = 1060, 720
local SIDEBAR_W, TITLE_H, FOOTER_H = 230, 52, 52
local GROUP_ORDER = { "Frames & Bars", "Combat & Cooldowns", "Group & Mythic+", "Interface", "Utilities",
                      "Modules", "Combat", "Tools", "Quality of Life" }

-- Sidebar categories for module pages (central, so modules need no change).
-- Pages not listed here keep their own group (default "Modules").
local CATEGORY = {
    unitframes = "Frames & Bars", partyraid = "Frames & Bars", actionbars = "Frames & Bars",
    nameplates = "Frames & Bars",
    cooldownmanager = "Combat & Cooldowns", damagemeter = "Combat & Cooldowns",
    buffreminder = "Combat & Cooldowns", cursor = "Combat & Cooldowns", combatalerts = "Combat & Cooldowns",
    soundalerts = "Combat & Cooldowns",
    mythicplus = "Group & Mythic+", worldmarks = "Group & Mythic+", guildtools = "Group & Mythic+",
    combatlogging = "Group & Mythic+", grouptrackers = "Group & Mythic+",
    minimap = "Interface", datapanels = "Interface", questtracker = "Interface", framemover = "Interface", chat = "Interface",
    tooltip = "Interface", uistyling = "Interface", bags = "Interface", worldquests = "Interface",
    qol = "Utilities", altmanager = "Utilities", skyriding = "Utilities", mail = "Utilities",
    afkscreen = "Utilities", extras = "Utilities", perfmonitor = "Utilities", errorcatcher = "Utilities",
    forever = "Utilities",   -- (WoW Forever only)
}
local function PageGroup(p)
    if p.group == "Modules" and CATEGORY[p.key] then return CATEGORY[p.key] end
    return p.group
end
O.CATEGORY = CATEGORY        -- (setup wizard: modules grouped like the sidebar)

function O:RegisterPage(page)
    assert(page.key and (page.build or page.tabs), "Options page needs key + build or tabs")
    page.order = page.order or 100
    page.group = page.group or "Modules"
    self.pages[page.key] = page
    if self.frame then self:BuildNav() end
end

-------------------------------------------------------------------------------
-- Sidebar
-------------------------------------------------------------------------------
local function MatchesFilter(p, filter)
    if not filter or filter == "" then return true end
    filter = GUI:Lower(filter)
    -- shown (translated) texts and the English originals / keywords
    for _, t in ipairs({ p.label, p.desc, p.keywords }) do
        if type(t) == "string" then
            if GUI:Lower(t):find(filter, 1, true) then return true end
            local tr = GUI:Tr(t)
            if tr ~= t and GUI:Lower(tr):find(filter, 1, true) then return true end
        end
    end
    return false
end

local function SortedGroups(filter)
    local groups = {}
    for _, p in pairs(O.pages) do
        if not p.quick and MatchesFilter(p, filter) then
            local g = PageGroup(p)
            groups[g] = groups[g] or {}
            table.insert(groups[g], p)
        end
    end
    -- A-Z inside every category (easier to find a module); categories keep their order
    -- (sorted by the shown, translated label)
    for _, list in pairs(groups) do
        table.sort(list, function(a, b)
            local la, lb = GUI:Lower(GUI:Tr(a.label)), GUI:Lower(GUI:Tr(b.label))
            if la ~= lb then return la < lb end
            return a.order < b.order
        end)
    end
    local out, seen = {}, {}
    for _, g in ipairs(GROUP_ORDER) do
        if groups[g] then out[#out + 1] = { group = g, pages = groups[g] }; seen[g] = true end
    end
    for g, list in pairs(groups) do
        if not seen[g] then out[#out + 1] = { group = g, pages = list } end
    end
    return out
end

local function QuickPages()
    local list = {}
    for _, p in pairs(O.pages) do if p.quick then list[#list + 1] = p end end
    table.sort(list, function(a, b) return a.order < b.order end)
    return list
end

-- read access for pages that list other pages (Info -> feature overview)
function O:GetGroups() return SortedGroups() end
O.PageGroup = PageGroup

-- small pill on a sidebar entry (e.g. "NEW"); text = nil hides it
local function SetNavBadge(b, text)
    if not text then
        if b.badge then b.badge:Hide() end
        return
    end
    local bd = b.badge
    if not bd then
        bd = CreateFrame("Frame", nil, b)
        bd:SetPoint("RIGHT", -12, 0)
        bd.bg = bd:CreateTexture(nil, "ARTWORK")
        bd.bg:SetTexture(GUI.Media.tex.pill)
        bd.bg:SetAllPoints()
        bd.text = bd:CreateFontString(nil, "OVERLAY")
        bd.text:SetPoint("CENTER", 0, 0)
        T:Bind(bd.text, function(fs, th)
            th:ApplyFont(fs, 9)
            local r, g, bl = th:Accent()
            bd.bg:SetVertexColor(r, g, bl, 0.95)
            -- dark text on bright accents, white on dark ones
            if r * 0.299 + g * 0.587 + bl * 0.114 > 0.6 then
                fs:SetTextColor(0.06, 0.07, 0.09)
            else
                fs:SetTextColor(1, 1, 1)
            end
            fs:SetShadowOffset(0, 0)
            bd:SetSize(math.ceil(fs:GetUnboundedStringWidth() or 18) + 12, 15)
        end, "font")
        b.badge = bd
    end
    bd.text:SetText(text)
    bd:SetSize(math.ceil(bd.text:GetUnboundedStringWidth() or 18) + 12, 15)
    bd:Show()
end

-- Edit Mode: the main action of the sidebar (accent card with icon)
local EDIT_H = 32
local function EditModeButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(EDIT_H)
    GUI:CreateBackdrop(b)
    -- icon: four corner brackets around a dot (a frame being placed)
    local icon = CreateFrame("Frame", nil, b)
    icon:SetSize(14, 14)
    icon:SetPoint("LEFT", 12, 0)
    b.iconParts = {}
    for _, corner in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
        local h = W:Tex(icon, "ARTWORK")
        h:SetSize(5, 2)
        h:SetPoint(corner)
        local v = W:Tex(icon, "ARTWORK")
        v:SetSize(2, 5)
        v:SetPoint(corner)
        b.iconParts[#b.iconParts + 1] = h
        b.iconParts[#b.iconParts + 1] = v
    end
    local dot = icon:CreateTexture(nil, "ARTWORK")
    dot:SetTexture(GUI.Media.tex.circle)
    dot:SetSize(4, 4)
    dot:SetPoint("CENTER")
    b.iconParts[#b.iconParts + 1] = dot
    b.text = W:Text(b, 13)
    b.text:SetPoint("LEFT", icon, "RIGHT", 10, 0)
    b:SetScript("OnEnter", function(self)
        self.hover = true
        O:UpdateEditButton()
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(GUI:Tr("Edit Mode"), 1, 1, 1)
        GameTooltip:AddLine(GUI:Tr("Unlock every GravityUI element to move it. The options come back when you leave Edit Mode."), 0.75, 0.77, 0.8, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        self.hover = nil
        O:UpdateEditButton()
        GameTooltip:Hide()
    end)
    b:SetScript("OnMouseDown", function(self) self.text:SetPoint("LEFT", icon, "RIGHT", 10, -1) end)
    b:SetScript("OnMouseUp", function(self) self.text:SetPoint("LEFT", icon, "RIGHT", 10, 0) end)
    b:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
        GUI:ToggleUnlocked()
    end)
    T:Bind(b, function() O:UpdateEditButton() end, "style")
    return b
end

function O:UpdateEditButton()
    local b = self.nav and self.nav.editBtn
    if not b then return end
    local r, g, bl = T:Accent()
    local on = GUI:IsUnlocked()
    GUI:SetBackdropColor(b, r, g, bl, on and 0.40 or (b.hover and 0.28 or 0.17))
    GUI:SetBorderColor(b, r, g, bl, (on or b.hover) and 0.95 or 0.50)
    for _, t in ipairs(b.iconParts) do t:SetVertexColor(r, g, bl, 1) end
    b.text:SetText(on and "Edit Mode  ·  active" or "Edit Mode")
    b.text:SetTextColor(1, 1, 1)
end

-- divider between the top block and the module categories (fades out to both sides)
local function NavDivider(parent)
    local d = CreateFrame("Frame", nil, parent)
    d:SetHeight(1)
    local l = W:Tex(d, "ARTWORK")
    l:SetPoint("TOPLEFT")
    l:SetPoint("BOTTOMRIGHT", d, "BOTTOM")
    local r = W:Tex(d, "ARTWORK")
    r:SetPoint("TOPLEFT", d, "TOP")
    r:SetPoint("BOTTOMRIGHT")
    T:Bind(d, function(_, th)
        local cr, cg, cb = th:Accent()
        l:SetGradient("HORIZONTAL", CreateColor(cr, cg, cb, 0), CreateColor(cr, cg, cb, 0.45))
        r:SetGradient("HORIZONTAL", CreateColor(cr, cg, cb, 0.45), CreateColor(cr, cg, cb, 0))
    end, "accent")
    return d
end

-- Power icon (module on/off) - circle with accent fill when enabled.
-- Nav buttons are reused by index, so the module is read from b.moduleName
-- (updated by BuildNav), never captured.
local function PowerToggle(parent, moduleName)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)
    b.moduleName = moduleName
    local ring = b:CreateTexture(nil, "ARTWORK")
    ring:SetTexture(GUI.Media.tex.circle)
    ring:SetAllPoints()
    local core = b:CreateTexture(nil, "OVERLAY")
    core:SetTexture(GUI.Media.tex.circle)
    core:SetSize(8, 8)
    core:SetPoint("CENTER")
    function b:Refresh()
        local m = GUI:GetModule(self.moduleName)
        local on = m and m:IsEnabledInProfile()
        local r, g, bl = T:Accent()
        if m and not m:IsSupported() then
            ring:SetVertexColor(1, 1, 1, 0.05)
            core:SetVertexColor(0.2, 0.2, 0.22, 1)
        elseif on then
            ring:SetVertexColor(r, g, bl, 0.35)
            core:SetVertexColor(r, g, bl, 1)
        else
            ring:SetVertexColor(1, 1, 1, 0.12)
            core:SetVertexColor(0.35, 0.36, 0.4, 1)
        end
    end
    b:SetScript("OnClick", function(self)
        local m = GUI:GetModule(self.moduleName)
        if not m or not m:IsSupported() then return end
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        GUI:SetModuleEnabled(self.moduleName, not m:IsEnabledInProfile())
        O:InvalidateModuleBanner()
        self:Refresh()
    end)
    b:SetScript("OnEnter", function(self)
        local m = GUI:GetModule(self.moduleName)
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(GUI:Tr(m and m.info.label or self.moduleName), 1, 1, 1)
        if m and not m:IsSupported() then
            GameTooltip:AddLine(GUI:Tr(GUI.UNSUPPORTED_TEXT), 0.6, 0.6, 0.62)
        else
            GameTooltip:AddLine(GUI:Tr((m and m:IsEnabledInProfile()) and "Enabled - click to disable" or "Disabled - click to enable"), 0.75, 0.77, 0.8)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

local function NavButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(28)
    b.hl = W:Tex(b, "BACKGROUND")
    b.hl:SetAllPoints()
    b.hl:Hide()
    b.bar = W:Tex(b, "ARTWORK")
    b.bar:SetWidth(3)
    b.bar:SetPoint("TOPLEFT")
    b.bar:SetPoint("BOTTOMLEFT")
    b.bar:Hide()
    b.text = W:Text(b, 13)
    b.text:SetPoint("LEFT", 18, 0)
    b:SetScript("OnEnter", function(self)
        if O.current ~= self.page then
            self.hl:SetVertexColor(1, 1, 1, 0.05)
            self.hl:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        if O.current ~= self.page then self.hl:Hide() end
    end)
    b:SetScript("OnClick", function(self)
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
        if self.action then self.action() else O:Select(self.page.key) end
    end)
    return b
end

function O:BuildNav()
    local nav = self.nav
    nav.buttons = nav.buttons or {}
    nav.labels = nav.labels or {}
    nav.powers = nav.powers or {}
    for _, b in ipairs(nav.buttons) do b:Hide() end
    for _, l in ipairs(nav.labels) do l:Hide() end
    for _, p in pairs(nav.powers) do p:Hide() end

    local y, bi, li = -6, 0, 0
    local filtering = self.filter and self.filter ~= ""
    local function Collapsed(group)
        local g = GUI.db and GUI.db.global
        return (not filtering) and g and g.navCollapsed and g.navCollapsed[group] or false
    end
    -- category header: click to collapse / expand (remembered account-wide)
    local function Label(text, count)
        li = li + 1
        local h = nav.labels[li]
        if not h then
            h = CreateFrame("Button", nil, nav.child)
            h:SetHeight(26)
            h.text = W:AccentText(h, 12)
            h.text:SetPoint("LEFT", 16, 0)
            h.count = W:Text(h, 10, "textDim")
            h.count:SetPoint("LEFT", h.text, "RIGHT", 6, 0)
            h.arrow = W:Text(h, 11, "textDim")
            h.arrow:SetPoint("RIGHT", -14, 0)
            h:SetScript("OnEnter", function(self) self.arrow:SetTextColor(1, 1, 1) end)
            h:SetScript("OnLeave", function(self) self.arrow:SetTextColor(T:Color("textDim")) end)
            h:SetScript("OnClick", function(self)
                if O.filter and O.filter ~= "" then return end
                local g = GUI.db.global
                g.navCollapsed = g.navCollapsed or {}
                g.navCollapsed[self.group] = not g.navCollapsed[self.group] or nil
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
                O:BuildNav()
            end)
            nav.labels[li] = h
        end
        h.group = text
        h.text:SetText(text)
        h.count:SetText(count and ("(" .. count .. ")") or "")
        h.arrow:SetText(Collapsed(text) and "+" or "-")
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", 0, y - 4)
        h:SetPoint("TOPRIGHT", 0, y - 4)
        h:Show()
        y = y - 30
    end
    local function Button(text, page, action)
        bi = bi + 1
        local b = nav.buttons[bi] or NavButton(nav.child)
        nav.buttons[bi] = b
        b.page, b.action = page, action
        b.text:SetText(text)
        SetNavBadge(b, page and page.badge and page.badge() or nil)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 0, y)
        b:SetPoint("TOPRIGHT", 0, y)
        b:Show()
        y = y - 28
        return b
    end

    -- top block (no header): pinned pages (Info), quick pages, then a divider
    -- above the module categories. Edit Mode sits fixed above the list (Build).
    if not self.filter or self.filter == "" then
        local quick = QuickPages()
        for _, p in ipairs(quick) do if p.pinTop then Button(p.label, p) end end
        for _, p in ipairs(quick) do if not p.pinTop then Button(p.label, p) end end
        y = y - 9
        local sep = nav.sep or NavDivider(nav.child)
        nav.sep = sep
        sep:ClearAllPoints()
        sep:SetPoint("TOPLEFT", 14, y)
        sep:SetPoint("TOPRIGHT", -14, y)
        sep:Show()
        y = y - 9
    else
        if nav.sep then nav.sep:Hide() end
    end

    for _, entry in ipairs(SortedGroups(self.filter)) do
        Label(entry.group, #entry.pages)
        local collapsed = Collapsed(entry.group)
        for _, p in ipairs(entry.pages) do
            -- the open page stays visible even inside a collapsed category
            if not collapsed or self.current == p then
            local b = Button(p.label, p)
            if p.module then
                local pw = nav.powers[b] or PowerToggle(b, p.module)
                nav.powers[b] = pw
                pw.moduleName = p.module
                pw:ClearAllPoints()
                pw:SetPoint("RIGHT", -12, 0)
                pw:Show()
                pw:Refresh()
            end
            end
        end
        y = y - 4
    end
    nav.child:SetHeight(-y + 8)
    self:UpdateNavState()
end

function O:UpdateNavState()
    local r, g, b = T:Accent()
    for _, btn in ipairs(self.nav.buttons or {}) do
        if btn:IsShown() then
            local active = btn.page and (self.current == btn.page)
            btn.bar:SetVertexColor(r, g, b, 1)
            btn.bar:SetShown(active)
            btn.hl:SetVertexColor(r, g, b, 0.12)
            btn.hl:SetShown(active)
            if active then
                btn.text:SetTextColor(1, 1, 1)
            elseif btn.page and btn.page.module and not GUI:IsModuleSupported(btn.page.module) then
                btn.text:SetTextColor(T:Color("textDim"))
            else
                btn.text:SetTextColor(T:Color("text"))
            end
            if btn.page and btn.page.badge then SetNavBadge(btn, btn.page.badge()) end
        end
    end
    self:UpdateEditButton()
    for _, pw in pairs(self.nav.powers or {}) do
        if pw:IsShown() then pw:Refresh() end
    end
end

-------------------------------------------------------------------------------
-- Tabs + sub-tabs
-------------------------------------------------------------------------------
local function TabButton(parent, small, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(small and 28 or 34)
    b.small = small
    b.text = W:Text(b, small and 12 or 13)
    b.text:SetPoint("CENTER", 0, small and 0 or 1)
    b.text:SetJustifyH("CENTER")
    if small then
        -- pill style for the second row
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetTexture(GUI.Media.tex.pill)
        b.bg:SetPoint("TOPLEFT", 0, -3)
        b.bg:SetPoint("BOTTOMRIGHT", 0, 3)
        b.bg:Hide()
    else
        b.line = W:Tex(b, "ARTWORK")
        b.line:SetHeight(2)
        b.line:SetPoint("BOTTOMLEFT", 6, 0)
        b.line:SetPoint("BOTTOMRIGHT", -6, 0)
        b.line:Hide()
    end
    b:SetScript("OnEnter", function(self) if not self.active then self.text:SetTextColor(1, 1, 1) end end)
    b:SetScript("OnLeave", function(self) if not self.active then self.text:SetTextColor(T:Color("textDim")) end end)
    b:SetScript("OnClick", function(self)
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
        onClick(self.tabKey)
    end)
    return b
end

local function LayoutBar(bar, list, small, onClick)
    bar.buttons = bar.buttons or {}
    for _, b in ipairs(bar.buttons) do b:Hide() end
    if not list then bar:Hide() return 1 end
    bar:Show()
    -- sub-tabs wrap into further rows when they don't fit the width
    local avail = bar:GetWidth()
    if not avail or avail < 100 then avail = WIDTH - SIDEBAR_W - 38 end
    local x, row = 0, 0
    -- main tabs and sub-tabs both wrap into a further row when the next tab
    -- doesn't fit the width (main rows 34 px, sub rows 28 px)
    local rowH = small and 28 or 34
    for i, tab in ipairs(list) do
        local b = bar.buttons[i] or TabButton(bar, small, onClick)
        bar.buttons[i] = b
        b.tabKey = tab.key
        b.text:SetText(tab.label)
        b:SetWidth(math.max(small and 56 or 70, b.text:GetUnboundedStringWidth() + (small and 26 or 28)))
        if x > 0 and x + b:GetWidth() > avail then
            x, row = 0, row + 1
        end
        b:ClearAllPoints()
        if small then
            b:SetPoint("TOPLEFT", x, -2 - row * rowH)
        else
            b:SetPoint("TOPLEFT", x, -row * rowH)
        end
        b:Show()
        x = x + b:GetWidth() + (small and 6 or 2)
    end
    if small then bar:SetHeight(32 + row * 28) else bar:SetHeight(rowH * (row + 1)) end
    return row + 1
end

local function BarState(bar, activeKey)
    local r, g, b = T:Accent()
    for _, btn in ipairs(bar.buttons or {}) do
        if btn:IsShown() then
            btn.active = (btn.tabKey == activeKey)
            if btn.line then
                btn.line:SetVertexColor(r, g, b, 1)
                btn.line:SetShown(btn.active)
            else
                btn.bg:SetVertexColor(r, g, b, 0.22)
                btn.bg:SetShown(btn.active)
            end
            if btn.active then btn.text:SetTextColor(1, 1, 1) else btn.text:SetTextColor(T:Color("textDim")) end
        end
    end
end

function O:UpdateTabState()
    local page = self.current
    if not page or not page.tabs then return end
    BarState(self.tabBar, page.currentTab)
    BarState(self.subBar, page.currentSub and page.currentSub[page.currentTab])
end

local function FindTab(page, key)
    for _, t in ipairs(page.tabs or {}) do if t.key == key then return t end end
    return page.tabs and page.tabs[1]
end

local function FindSub(tab, key)
    for _, s in ipairs(tab.subtabs or {}) do if s.key == key then return s end end
    return tab.subtabs and tab.subtabs[1]
end

-------------------------------------------------------------------------------
-- Content holders (one scroll area per page / tab / sub-tab, built lazily)
-- While building, every settings row registers itself in O.index for search.
-------------------------------------------------------------------------------
O.index = {}
O.holders = {}     -- [pageKey:tabKey:subKey] = { scroll, layout }

local function HolderKey(pageKey, tabKey, subKey)
    return pageKey .. ":" .. (tabKey or "") .. ":" .. (subKey or "")
end

-- page of a module the running client does not support (WoW Forever)
local function Unsupported(page)
    return page.module and not GUI:IsModuleSupported(page.module)
end

local function UnsupportedBuild(content, width, page)
    local L = W:Layout(content, width)
    L:Text("|cff888888" .. GUI:Tr(GUI.UNSUPPORTED_TEXT) .. ".|r " .. GUI:Tr("The settings of this module are kept in the profile."))
    return L
end

local function BuildHolder(page, tab, sub)
    local key = HolderKey(page.key, tab and tab.key, sub and sub.key)
    local h = O.holders[key]
    if h then return h end
    h = { page = page.key, tab = tab and tab.key, sub = sub and sub.key }
    local build = (sub and sub.build) or (tab and tab.build) or page.build
    if Unsupported(page) then build = function(c, w) return UnsupportedBuild(c, w, page) end end
    local sf, child = W:ScrollArea(O.content, true)
    sf:SetAllPoints(O.content)
    local w = O.content:GetWidth()
    if not w or w < 100 then w = WIDTH - SIDEBAR_W - 40 end
    child:SetWidth(w)
    h.scroll, h.child = sf, child
    O.buildCtx = {
        holder = h,
        path = { page.label, tab and tab.label or nil, sub and sub.label or nil },
    }
    -- module turned off: the page's first layout starts with the shared banner
    local mod = page.module and GUI:GetModule(page.module)
    if mod and not Unsupported(page) and not mod:IsEnabledInProfile() then O.buildCtx.banner = mod end
    local ok, res = pcall(build, child, w - 16)
    O.buildCtx = nil
    if not ok then
        geterrorhandler()(res)
    else
        h.layout = res
        if res and res.CloseSection then res:CloseSection() end
    end
    sf:Hide()
    O.holders[key] = h
    return h
end

local function ShowHolder(h, keepScroll)
    if O.currentHolder and O.currentHolder ~= h then O.currentHolder.scroll:Hide() end
    O.currentHolder = h
    h.scroll:Show()
    if not keepScroll then h.scroll:ScrollTo(0) end
    if h.layout and h.layout.Refresh then h.layout:Refresh() end
end

function O:HideCurrent()
    if self.currentHolder then self.currentHolder.scroll:Hide() end
end

function O:Select(key, tabKey, subKey)
    local page = self.pages[key]
    if not page then return end
    self:HideCurrent()
    local prev = self.current
    if prev ~= page then
        if prev and prev.onLeave then prev.onLeave(prev) end
        if page.onEnter then page.onEnter(page) end
    end
    self.current = page
    -- a page inside a collapsed category must still show its sidebar entry
    if self.nav and prev ~= page then
        local gdb = GUI.db and GUI.db.global
        if gdb and gdb.navCollapsed and (gdb.navCollapsed[PageGroup(page)] or (prev and gdb.navCollapsed[PageGroup(prev)])) then
            self:BuildNav()
        end
    end
    self.pageTitle:SetText(page.label)
    self.pageDesc:SetText(page.desc or "")
    if self.resetBtn then self.resetBtn:SetShown(self:ResetKey(page) ~= nil) end
    if prev ~= page then self:UpdateSearchScope() end
    local blocked = Unsupported(page)
    self.tabRows = LayoutBar(self.tabBar, (not blocked) and page.tabs or nil, false, function(k) O:SelectTab(k) end)
    -- a wrapped main tab row pushes the sub-tabs down
    self.subBar:ClearAllPoints()
    self.subBar:SetPoint("TOPLEFT", self.side, "TOPRIGHT", 20, -100 - ((self.tabRows or 1) - 1) * 34)
    self.subBar:SetPoint("RIGHT", -18, 0)

    if page.tabs and not blocked then
        page.currentSub = page.currentSub or {}
        self:SelectTab(tabKey or page.currentTab or page.tabs[1].key, subKey)
    else
        self.subBar:Hide()
        self:PlaceContent(false, false)
        ShowHolder(BuildHolder(page))
        self:RefreshPreview()
    end
    self:UpdateNavState()
    GUI.db.global.lastOptionsPage = key
end

function O:PlaceContent(hasTabs, hasSubs, subRows)
    self.placeArgs = { hasTabs, hasSubs, subRows }
    local y = hasSubs and (-136 - ((subRows or 1) - 1) * 28) or (hasTabs and -102 or -70)
    if hasTabs then y = y - ((self.tabRows or 1) - 1) * 34 end
    -- live preview strip (only pages with one): the settings start below it
    local ph = self.LayoutPreviewStrip and self:LayoutPreviewStrip(y) or 0
    if ph > 0 then y = y - ph - 8 end
    self.content:ClearAllPoints()
    self.content:SetPoint("TOPLEFT", self.side, "TOPRIGHT", 22, y)
    self.content:SetPoint("BOTTOMRIGHT", -14, FOOTER_H + 6)
end

function O:SelectTab(tabKey, subKey)
    local page = self.current
    if not page or not page.tabs then return end
    local tab = FindTab(page, tabKey)
    page.currentTab = tab.key
    if tab.subtabs then
        local rows = LayoutBar(self.subBar, tab.subtabs, true, function(k) O:SelectSub(k) end)
        self:PlaceContent(true, true, rows)
        self:SelectSub(subKey or page.currentSub[tab.key] or tab.subtabs[1].key)
    else
        self.subBar:Hide()
        self:PlaceContent(true, false)
        ShowHolder(BuildHolder(page, tab))
        self:UpdateTabState()
        self:RefreshPreview()
    end
end

function O:SelectSub(subKey)
    local page = self.current
    if not page then return end
    local tab = FindTab(page, page.currentTab)
    local sub = FindSub(tab, subKey)
    page.currentSub[tab.key] = sub.key
    -- sub-tabs without a preview (page.preview.skipSubs): place the strip again
    if type(page.preview) == "table" and page.preview.skipSubs and self.placeArgs then
        local a = self.placeArgs
        self:PlaceContent(a[1], a[2], a[3])
    end
    ShowHolder(BuildHolder(page, tab, sub))
    self:UpdateTabState()
    self:RefreshPreview()
end

function O:RefreshCurrent()
    local h = self.currentHolder
    if h and h.layout and h.layout.Refresh then h.layout:Refresh() end
    self:UpdateNavState()
end

-- Frames can't be destroyed: drop the theme bindings of a discarded page so
-- its closures are freed and no longer run on every theme change
local function UnbindTree(f)
    T:Unbind(f)
    if f.GetRegions then
        for _, r in ipairs({ f:GetRegions() }) do T:Unbind(r) end
    end
    if f.GetChildren then
        for _, c in ipairs({ f:GetChildren() }) do UnbindTree(c) end
    end
end

-- the page of a module whose on/off state changed: rebuild built pages so the
-- "module disabled" banner appears / goes away
function O:InvalidateModuleBanner()
    if not next(self.holders) then return end
    if self.bannerPending then return end
    self.bannerPending = true
    C_Timer.After(0, function()
        O.bannerPending = false
        O:InvalidatePages()
    end)
end

-- profile section of the page's module (nil: no reset button)
function O:ResetKey(page)
    if not page then return nil end
    if page.resetKey then return page.resetKey end
    local m = page.module and GUI:GetModule(page.module)
    if not m or not m.key or not (GUI.defaults and GUI.defaults.profile[m.key]) then return nil end
    return m.key
end

-- plain code defaults (no GravityUI Standard available / chosen)
local function ResetToDefaults(page, key)
    GUI:ResetSection(key)
    local m = page.module and GUI:GetModule(page.module)
    if m and m:IsEnabled() then
        if m.OnProfileChanged then
            local ok, err = pcall(m.OnProfileChanged, m)
            if not ok then geterrorhandler()(err) end
        else
            GUI:RequestReload()
        end
    end
    GUI:NotifySettingsChanged()
    O:InvalidatePages()
    GUI:Print(GUI:Tr(page.label) .. " settings reset to the defaults.")
end

-- Reset module: back to GravityUI Standard (settings, on / off, positions),
-- to the profile's own starting point, or to the plain defaults. Every way
-- backs the profile up first (Profiles & Sharing > Undo / backups).
function O:ResetCurrentModule()
    local page = self.current
    local key = self:ResetKey(page)
    if not key then return end
    local P = GUI.Profiles
    local hasStd = P and P.HasStandard and P:HasStandard()
    local hasBase = P and P.GetBaseline and P:GetBaseline() ~= nil
    local Tr = function(s) return GUI:Tr(s) end
    StaticPopupDialogs["GRAVITYUI_RESET_MODULE"] = {
        text = Tr("Reset %s") .. "\n\n|cffa0a0a0" .. Tr("GravityUI Standard: the shipped setup (settings, on / off and positions).")
            .. (hasBase and ("\n" .. Tr("Starting point: the copy you saved for this profile.")) or "")
            .. "\n" .. Tr("Defaults: the plain addon defaults.") .. "\n" .. Tr("The profile is backed up first.") .. "|r",
        button1 = hasStd and Tr("GravityUI Standard") or Tr("Defaults"),
        button2 = CANCEL or "Cancel",
        button3 = hasBase and Tr("Starting point") or nil,
        button4 = hasStd and Tr("Defaults") or nil,
        OnShow = function(self) self:SetFrameStrata("FULLSCREEN_DIALOG") end,
        OnHide = function(self) self:SetFrameStrata("DIALOG") end,
        OnAccept = function()
            if hasStd then
                local ok, err = P:ResetToStandard(key)
                if ok then GUI:Print(page.label .. " is back to GravityUI Standard.") else GUI:Print(err) end
            else
                if P and P.Backup then P:Backup(GUI:GetProfileName(), "before reset") end
                ResetToDefaults(page, key)
            end
        end,
        OnAlt = function()
            local ok, err = P:RestoreBaseline(key)
            if ok then GUI:Print(page.label .. " is back to your starting point.") else GUI:Print(err) end
        end,
        OnButton4 = function()
            if P and P.Backup then P:Backup(GUI:GetProfileName(), "before reset") end
            ResetToDefaults(page, key)
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show("GRAVITYUI_RESET_MODULE", GUI:Tr(page.label))
end

-- After a profile switch every built page is rebuilt (values/structure may differ)
function O:InvalidatePages()
    for _, h in pairs(self.holders) do
        h.scroll:Hide()
        UnbindTree(h.scroll)
    end
    wipe(self.holders)
    wipe(self.index)
    self.indexComplete = false
    self.indexGen = (self.indexGen or 0) + 1   -- stops a running background index
    self.indexing = false
    self.currentHolder = nil
    if self.current and self.frame and self.frame:IsShown() then
        local p = self.current
        local key, tab = p.key, p.currentTab
        local sub = tab and p.currentSub and p.currentSub[tab]
        self.current = nil
        self:Select(key, tab, sub)
    end
end

-------------------------------------------------------------------------------
-- Settings search: indexes every row of every page (built hidden on first use)
-- and jumps straight to the setting, flashing it in the accent color.
-------------------------------------------------------------------------------
-- label / section / ctx.path are English; the entry shows them translated and
-- the search matches the translated AND the English words
function O:RegisterRow(label, sectionTitle, cell)
    local ctx = self.buildCtx
    if not ctx or not label or label == "" then return end
    local path, raw = {}, {}
    for _, p in ipairs(ctx.path) do
        path[#path + 1] = GUI:Tr(p)
        raw[#raw + 1] = p
    end
    if sectionTitle and sectionTitle ~= "" then
        path[#path + 1] = GUI:Tr(sectionTitle)
        raw[#raw + 1] = sectionTitle
    end
    local shown = GUI:Tr(label)
    local hay = shown .. " " .. table.concat(path, " ")
    if shown ~= label then hay = hay .. "\n" .. label end
    local rawPath = table.concat(raw, " ")
    if rawPath ~= table.concat(path, " ") then hay = hay .. "\n" .. rawPath end
    local entry = {
        label = shown, path = table.concat(path, "  ›  "),
        haystack = GUI:Lower(hay),
        cell = cell, holder = ctx.holder,
        section = sectionTitle, rawLabel = label,   -- English (preview jumps)
    }
    self.index[#self.index + 1] = entry
end

-- Every page is built hidden once, spread over frames (a few ms per frame)
-- instead of all at once: building ~260 views in one go froze the game for
-- seconds. Starts when the search box gets focus; results fill in while it
-- runs (O.onIndexProgress).
local INDEX_BUDGET = 6   -- ms per frame

function O:StartIndexing()
    if self.indexComplete or self.indexing then return end
    local queue = {}
    for _, page in pairs(self.pages) do
        if page.tabs then
            for _, tab in ipairs(page.tabs) do
                if tab.subtabs then
                    for _, sub in ipairs(tab.subtabs) do queue[#queue + 1] = { page, tab, sub } end
                else
                    queue[#queue + 1] = { page, tab }
                end
            end
        else
            queue[#queue + 1] = { page }
        end
    end
    self.indexing = true
    local gen = self.indexGen or 0
    local i = 0
    local clock = debugprofilestop
    local function Step()
        if gen ~= (O.indexGen or 0) then return end   -- pages were rebuilt meanwhile
        local t0 = clock()
        repeat
            i = i + 1
            local q = queue[i]
            if q then BuildHolder(q[1], q[2], q[3]) end
        until i >= #queue or clock() - t0 >= INDEX_BUDGET
        -- BuildHolder hides what it builds: keep the visible page visible
        if O.currentHolder then O.currentHolder.scroll:Show() end
        if i >= #queue then
            O.indexing = false
            O.indexComplete = true
        else
            C_Timer.After(0, Step)
        end
        if O.onIndexProgress then O.onIndexProgress(O.indexComplete) end
    end
    Step()
end

function O:Search(text)
    local out = {}
    text = GUI:Lower(text or "")
    if #text < 2 then return out end
    self:StartIndexing()
    local words = {}
    for w in text:gmatch("%S+") do words[#words + 1] = w end
    for _, e in ipairs(self.index) do
        local ok = true
        for _, w in ipairs(words) do
            if not e.haystack:find(w, 1, true) then ok = false break end
        end
        if ok then
            local score = GUI:Lower(e.label):find(words[1], 1, true) and 0 or 1
            out[#out + 1] = { e = e, score = score }
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        return a.e.label < b.e.label
    end)
    return out
end

local function Flash(cell)
    if not cell.guiFlash then
        local t = cell:CreateTexture(nil, "BACKGROUND", nil, 3)
        t:SetTexture(GUI.Media.tex.white)
        t:SetAllPoints()
        local ag = t:CreateAnimationGroup()
        local a = ag:CreateAnimation("Alpha")
        a:SetFromAlpha(0.45)
        a:SetToAlpha(0)
        a:SetDuration(1.6)
        a:SetSmoothing("IN")
        ag:SetScript("OnFinished", function() t:Hide() end)
        cell.guiFlash, cell.guiFlashAnim = t, ag
    end
    local r, g, b = T:Accent()
    cell.guiFlash:SetVertexColor(r, g, b, 1)
    cell.guiFlash:Show()
    cell.guiFlashAnim:Stop()
    cell.guiFlashAnim:Play()
end

function O:Jump(entry)
    if not (entry and entry.holder) then return end
    self:ClearSearch()
    local h = entry.holder
    self:Select(h.page, h.tab, h.sub)
    -- scroll so the row sits near the top, then flash it
    C_Timer.After(0, function()
        local top = h.child:GetTop()
        local cellTop = entry.cell:GetTop()
        if top and cellTop then
            h.scroll:ScrollTo(top - cellTop - 40)
        end
        Flash(entry.cell)
    end)
end

-------------------------------------------------------------------------------
-- Live preview strip (pages with page.preview, see the header): fixed between
-- the tab bars and the scrolling settings. One host frame per page, built on
-- its first show; refreshed at most once per frame.
-------------------------------------------------------------------------------
local PREVIEW_HEAD, PREVIEW_COLLAPSED = 20, 22
O.previewHosts = {}      -- [pageKey] = { host, handle }

-- first row of a built tab matching section (+ row label); English titles.
-- Visible rows first (tabs that rebuild themselves leave hidden old rows)
function O:FindRow(holder, section, label)
    local hidden
    for _, e in ipairs(self.index) do
        if e.holder == holder and (not section or e.section == section)
            and (not label or e.rawLabel == label) then
            if not (e.cell and e.cell.IsVisible) or e.cell:IsVisible() then return e end
            hidden = hidden or e
        end
    end
    return nil, hidden
end

-- visible section titled title (English) below root: rebuilt tabs register
-- no rows, sections without rows none at all
local function FindSection(root, title, depth)
    if not (root and root.GetChildren) or (depth or 0) > 12 then return nil end
    for _, c in ipairs({ root:GetChildren() }) do
        if c.title == title and c.body and c:IsVisible() then return c end
        if c:IsVisible() then
            local s = FindSection(c, title, (depth or 0) + 1)
            if s then return s end
        end
    end
end

-- target = { page =, tab =, sub =, section =, label = } (English titles)
function O:JumpTo(target)
    if type(target) ~= "table" then return end
    local key = target.page or (self.current and self.current.key)
    if not (key and self.pages[key]) then return end
    self:ClearSearch()
    -- e.g. choose the frame group a tab shows before it is selected
    if type(target.before) == "function" then
        local ok, err = pcall(target.before)
        if not ok then geterrorhandler()(err) end
    end
    self:Select(key, target.tab, target.sub)
    local h = self.currentHolder
    if not h or not (target.section or target.label) then return end
    local entry, hidden = self:FindRow(h, target.section, target.label)
    if not entry and target.label then
        local e2, h2 = self:FindRow(h, target.section)
        entry, hidden = e2, hidden or h2
    end
    local sec = not entry and target.section and FindSection(h.child, target.section)
    if not entry and sec then entry = { section = target.section, sectionFrame = sec } end
    entry = entry or hidden
    -- section not on that tab (moved / not built for this client): the fallback target
    if not entry and type(target.fallback) == "table" then return self:JumpTo(target.fallback) end
    if not entry then return end
    local exact = target.label ~= nil and entry.rawLabel == target.label
    C_Timer.After(0, function()
        if O.currentHolder ~= h then return end
        local cell = entry.cell
        local body = cell and cell:GetParent() or (entry.sectionFrame and entry.sectionFrame.body)
        local section = entry.sectionFrame or (body and body:GetParent())
        local box = exact and cell or section or cell
        local top, boxTop = h.child:GetTop(), box and box:GetTop()
        if top and boxTop then h.scroll:ScrollTo(top - boxTop - (exact and 40 or 6)) end
        Flash(exact and cell or body or cell)
    end)
end

-- "Tab  ›  Sub-tab  ›  Section" of a jump target (translated); sep: own separator
function O:TargetPath(target, sep)
    if type(target) ~= "table" then return "" end
    local page = self.pages[target.page or (self.current and self.current.key) or ""]
    if not page then return "" end
    local parts = {}
    local tab = target.tab and FindTab(page, target.tab)
    if tab then
        parts[#parts + 1] = GUI:Tr(tab.label)
        local sub = target.sub and tab.subtabs and FindSub(tab, target.sub)
        if sub then parts[#parts + 1] = GUI:Tr(sub.label) end
    end
    if target.section then parts[#parts + 1] = GUI:Tr(target.section) end
    if target.label then parts[#parts + 1] = GUI:Tr(target.label) end
    return table.concat(parts, sep or "  ›  ")
end

local previewApi = {
    Jump = function(target) O:JumpTo(target) end,
    Path = function(target, sep) return O:TargetPath(target, sep) end,
}

function O:PreviewCollapsed(page)
    local g = GUI.db and GUI.db.global
    return page and g and g.previewCollapsed and g.previewCollapsed[page.key] and true or false
end

local function PreviewSpec(page)
    if not page or Unsupported(page) then return nil end
    local spec = page.preview
    if type(spec) ~= "table" or type(spec.build) ~= "function" then return nil end
    -- tabs without a preview (e.g. General: settings for every frame / plate)
    if spec.skipTabs and page.currentTab and spec.skipTabs[page.currentTab] then return nil end
    -- sub-tabs without one ("tab/sub")
    local sub = page.currentTab and page.currentSub and page.currentSub[page.currentTab]
    if spec.skipSubs and sub and spec.skipSubs[page.currentTab .. "/" .. sub] then return nil end
    return spec
end

function O:BuildPreviewStrip(f)
    local strip = CreateFrame("Frame", nil, f)
    strip:Hide()
    GUI:CreateBackdrop(strip)
    local title = W:AccentText(strip, 10)
    title:SetPoint("TOPLEFT", 10, -6)
    title:SetText(GUI:Upper(GUI:Tr("Preview")))
    local toggle = CreateFrame("Button", nil, strip)
    toggle:SetHeight(PREVIEW_HEAD)
    toggle:SetPoint("TOPRIGHT", -6, 0)
    toggle.text = W:Text(toggle, 10, "textDim")
    toggle.text:SetPoint("RIGHT", -4, 0)
    toggle:SetScript("OnEnter", function(self) self.text:SetTextColor(1, 1, 1) end)
    toggle:SetScript("OnLeave", function(self) self.text:SetTextColor(T:Color("textDim")) end)
    toggle:SetScript("OnClick", function()
        local page = O.current
        if not page then return end
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        local g = GUI.db.global
        g.previewCollapsed = g.previewCollapsed or {}
        g.previewCollapsed[page.key] = not g.previewCollapsed[page.key] or nil
        local a = O.placeArgs or {}
        O:PlaceContent(a[1], a[2], a[3])
        O:RefreshPreview()
    end)
    local hint = W:Text(strip, 10, "textDim")
    hint:SetPoint("RIGHT", toggle, "LEFT", -12, 0)
    hint:SetText("Click an element to jump to its setting")
    local body = CreateFrame("Frame", nil, strip)
    body:SetPoint("TOPLEFT", 1, -PREVIEW_HEAD)
    body:SetPoint("BOTTOMRIGHT", -1, 1)
    body:SetClipsChildren(true)
    body:SetScript("OnSizeChanged", function() O:QueuePreviewRefresh() end)
    T:Bind(strip, function(_, th)
        local r, g, b = th:Color("panel")
        GUI:SetBackdropColor(strip, r, g, b, 0.55)
        GUI:SetBorderColor(strip, th:Color("border"))
    end, "style")
    strip.title, strip.toggle, strip.hint, strip.body = title, toggle, hint, body
    self.previewStrip = strip
end

-- places the strip for the current page at y (relative to the sidebar's top
-- right, like the content); returns its height (0 = none on this page)
function O:LayoutPreviewStrip(y)
    local strip = self.previewStrip
    if not strip then return 0 end
    local page = self.current
    local spec = PreviewSpec(page)
    for key, rec in pairs(self.previewHosts) do
        if not (spec and page.key == key) then rec.host:Hide() end
    end
    if not spec then
        strip:Hide()
        return 0
    end
    local collapsed = self:PreviewCollapsed(page)
    local h = collapsed and PREVIEW_COLLAPSED or math.max(60, tonumber(spec.height) or 128)
    strip:ClearAllPoints()
    strip:SetPoint("TOPLEFT", self.side, "TOPRIGHT", 22, y)
    -- right edge in line with the settings cards (the scroll bar sits right of them)
    strip:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -30, y - TITLE_H)
    strip:SetHeight(h)
    strip:Show()
    strip.toggle.text:SetText(collapsed and "Show preview" or "Hide preview")
    strip.toggle:SetWidth(math.ceil(strip.toggle.text:GetUnboundedStringWidth() or 60) + 10)
    strip.hint:SetShown(not collapsed and spec.clickable ~= false)
    strip.body:SetShown(not collapsed)
    local rec = self.previewHosts[page.key]
    if not rec then
        local host = CreateFrame("Frame", nil, strip.body)
        host:SetAllPoints(strip.body)
        rec = { host = host }
        self.previewHosts[page.key] = rec
        local ok, res = pcall(spec.build, host, previewApi)
        if ok then rec.handle = res else geterrorhandler()(res) end
    end
    rec.host:SetShown(not collapsed)
    return h
end

local function RunPreview()
    local page = O.current
    local rec = page and O.previewHosts[page.key]
    if not (rec and rec.handle and rec.handle.Refresh) or not PreviewSpec(page) then return end
    if not (O.previewStrip and O.previewStrip:IsShown()) or O:PreviewCollapsed(page) then return end
    local ctx = { page = page.key, tab = page.currentTab, sub = page.currentSub and page.currentSub[page.currentTab] }
    local ok, err = pcall(rec.handle.Refresh, rec.handle, ctx)
    if not ok then geterrorhandler()(err) end
end

-- right away (page / tab switches)
function O:RefreshPreview()
    if not (self.frame and self.frame:IsShown()) then return end
    RunPreview()
end

-- after settings / profile / theme changes: once on the next frame
function O:QueuePreviewRefresh()
    -- closed window: nothing to do (OnShow refreshes when it opens again)
    if self.previewPending or not self.previewStrip or not (self.frame and self.frame:IsShown()) then return end
    self.previewPending = true
    C_Timer.After(0, function()
        O.previewPending = false
        if O.frame and O.frame:IsShown() then RunPreview() end
    end)
end

-------------------------------------------------------------------------------
-- Settings search: one box in the title bar with a scope chip, "All" (every
-- page: O:Search over the background index) or the open module (only its
-- tabs are built, spread over frames: O:IndexPage + O:SearchPage). One
-- results popup below the box; click / Enter = jump there.
-------------------------------------------------------------------------------
local PAGE_INDEX_BUDGET = 8   -- ms per frame

function O:IndexPage(page, onProgress)
    if page.indexGen == (self.indexGen or 0) and page.indexComplete then return end
    if page.indexGen ~= (self.indexGen or 0) then
        page.indexGen, page.indexComplete, page.indexRunning = self.indexGen or 0, false, false
    end
    if page.indexRunning then return end
    local queue = {}
    if page.tabs then
        for _, tab in ipairs(page.tabs) do
            if tab.subtabs then
                for _, sub in ipairs(tab.subtabs) do queue[#queue + 1] = { page, tab, sub } end
            else
                queue[#queue + 1] = { page, tab }
            end
        end
    else
        queue[1] = { page }
    end
    page.indexRunning = true
    local gen, i, clock = self.indexGen or 0, 0, debugprofilestop
    local function Step()
        if gen ~= (O.indexGen or 0) then page.indexRunning = false return end
        local t0 = clock()
        repeat
            i = i + 1
            local q = queue[i]
            if q then BuildHolder(q[1], q[2], q[3]) end
        until i >= #queue or clock() - t0 >= PAGE_INDEX_BUDGET
        if O.currentHolder then O.currentHolder.scroll:Show() end
        if i >= #queue then
            page.indexRunning, page.indexComplete = false, true
        else
            C_Timer.After(0, Step)
        end
        if onProgress then onProgress(page.indexComplete) end
    end
    Step()
end

function O:SearchPage(page, text)
    local out = {}
    text = GUI:Lower(text or "")
    if not page or #text < 2 then return out end
    local words = {}
    for w in text:gmatch("%S+") do words[#words + 1] = w end
    local prefix = GUI:Tr(page.label or "") .. "  ›  "
    for _, e in ipairs(self.index) do
        if e.holder and e.holder.page == page.key then
            local ok = true
            for _, w in ipairs(words) do
                if not e.haystack:find(w, 1, true) then ok = false break end
            end
            if ok then
                local path = e.path
                if path:sub(1, #prefix) == prefix then path = path:sub(#prefix + 1) end
                local score = GUI:Lower(e.label):find(words[1], 1, true) and 0 or 1
                out[#out + 1] = { e = e, score = score, path = path }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        return a.e.label < b.e.label
    end)
    return out
end

-- a page whose own settings can be searched ("Search in <page>")
local function Searchable(page)
    return page and not Unsupported(page) and not page.noScopedSearch
        and (page.build or page.tabs) and true or false
end

-- scope the search runs in right now: "module" only where the open page allows it
-- (the choice is kept for the session: back on a module page it applies again)
function O:SearchScope()
    if self.searchScope == "module" and Searchable(self.current) then return "module" end
    return "all"
end

-- empty search field + closed results (after a jump / closing the window)
function O:ClearSearch()
    local s = self.search
    if not s then return end
    if s.eb:HasFocus() then s.eb:ClearFocus() end
    if (s.eb:GetText() or "") ~= "" then s.eb:SetText("") end
    s.ph:Show()
    s.results:Hide()
end

-- scope chip + placeholder for the open page; a running search follows it
function O:UpdateSearchScope()
    local s = self.search
    if not s then return end
    local page = self.current
    W:SetEnabled(s.chip, Searchable(page))
    s.chip:Refresh()
    if self:SearchScope() == "module" then
        s.ph:SetText(GUI:Tr("Search in %s…"):format(GUI:Tr(page.label or "module")))
    else
        s.ph:SetText("Search all settings…")
    end
    if s.eb:HasFocus() then s.Show(s.eb:GetText() or "") end
end

function O:SetSearchScope(scope)
    self.searchScope = (scope == "module") and "module" or "all"
    self:UpdateSearchScope()
    local s = self.search
    if s and #(s.eb:GetText() or "") >= 2 then
        s.eb:SetFocus()            -- (shows the results of the new scope)
        s.Show(s.eb:GetText())
    end
end

local SEARCH_W, SEARCH_MIN_W, SEARCH_H, SEARCH_GAP = 420, 220, 28, 28
local SCOPE_W, RESULT_H, MAX_RESULTS = 130, 36, 12

-- f = the options window, left = where the wordmark ends, reservedRight() =
-- width taken by the window scale + close button on the right
function O:BuildSearch(f, left, reservedRight)
    local bar = f.titleBar
    local box = W:EditBox(bar, nil, SEARCH_W, function() return "" end, nil)
    box:SetHeight(SEARCH_H)
    local eb = box.editBox
    eb:SetHeight(SEARCH_H)
    eb:SetTextInsets(26, SCOPE_W + 8, 0, 0)
    local mag = eb:CreateTexture(nil, "OVERLAY")
    mag:SetAtlas("common-search-magnifyingglass")
    mag:SetSize(13, 13)
    mag:SetPoint("LEFT", 8, 0)
    mag:SetAlpha(0.7)
    local ph = W:Text(eb, 12, "textDim")
    ph:SetPoint("LEFT", 26, 0)
    ph:SetPoint("RIGHT", -(SCOPE_W + 8), 0)

    -- between wordmark and window scale, centered in the free space, narrower
    -- when that space is small
    local function Fit()
        local from = left + SEARCH_GAP
        local avail = f:GetWidth() - reservedRight() - SEARCH_GAP - from
        local w = math.max(SEARCH_MIN_W, math.min(SEARCH_W, math.floor(avail)))
        box:SetWidth(w)
        box:ClearAllPoints()
        box:SetPoint("LEFT", bar, "LEFT", from + math.max(0, math.floor((avail - w) / 2)), 0)
    end
    Fit()   -- (again on every show, see O:Build: its OnShow is set with SetScript)
    f:HookScript("OnSizeChanged", Fit)

    -- scope chip inside the field (right): "All" or the open module
    local function ScopeItems()
        local page = O.current
        if Searchable(page) then
            return { { value = "all", text = "All" }, { value = "module", text = page.label } }
        end
        return { { value = "all", text = "All" } }
    end
    local chip = W:Dropdown(eb, nil, SCOPE_W, ScopeItems,
        function() return O:SearchScope() end,
        function(v) O:SetSearchScope(v) end)
    chip:SetPoint("RIGHT", eb, "RIGHT", -2, 0)
    local chipBtn = chip:GetChildren()
    if chipBtn then
        chipBtn:HookScript("OnEnter", function(self)
            if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(GUI:Tr("Search scope"), 1, 1, 1)
            GameTooltip:AddLine(GUI:Tr(Searchable(O.current)
                and "All: every page of the options. Or pick the open module to search only its settings."
                or "This page has no settings of its own to search: the search looks through all pages."),
                0.75, 0.77, 0.8, true)
            GameTooltip:Show()
        end)
        chipBtn:HookScript("OnLeave", GameTooltip_Hide)
    end

    -- results popup (individual settings, click = jump there)
    local results = CreateFrame("Frame", nil, f)
    results:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -4)
    results:SetFrameStrata("DIALOG")
    results:EnableMouse(true)
    GUI:Style(results, "window")
    results.rows = {}
    results:Hide()
    self.searchResults = results

    local function Row(i)
        local r = results.rows[i]
        if r then return r end
        r = CreateFrame("Button", nil, results)
        r:SetHeight(RESULT_H)
        r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * RESULT_H)
        r:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * RESULT_H)
        r.hl = W:Tex(r, "BACKGROUND")
        r.hl:SetAllPoints()
        r.hl:Hide()
        r.label = W:Text(r, 12)
        r.label:SetPoint("TOPLEFT", 10, -4)
        r.label:SetPoint("RIGHT", -10, 0)
        r.path = W:Text(r, 10, "textDim")
        r.path:SetPoint("TOPLEFT", r.label, "BOTTOMLEFT", 0, -3)
        r.path:SetPoint("RIGHT", -10, 0)
        r:SetScript("OnEnter", function(self)
            if not (self.entry or self.action) then return end   -- hint rows
            local cr, cg, cb = T:Accent()
            self.hl:SetVertexColor(cr, cg, cb, 0.16)
            self.hl:Show()
        end)
        r:SetScript("OnLeave", function(self) self.hl:Hide() end)
        r:SetScript("OnClick", function(self)
            if self.action then
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
                self.action()
            elseif self.entry then
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
                O:Jump(self.entry)   -- (clears the search)
            end
        end)
        results.rows[i] = r
        return r
    end
    -- entry = a found setting, action = a clickable hint, neither = plain hint
    local function SetRow(i, label, path, entry, action)
        local r = Row(i)
        r.entry, r.action = entry, action
        r.label:SetText(label)
        if action then r.label:SetTextColor(T:Accent()) else r.label:SetTextColor(T:Color("text")) end
        r.path:SetText(path)
        r.hl:Hide()
        r:Show()
    end
    local function AllInstead() O:SetSearchScope("all") end

    local Progress
    local rendering = false
    local function ShowResults(text)
        text = text or ""
        if #text < 2 then results:Hide() return end
        rendering = true
        local page = O.current
        local scope = O:SearchScope()
        local list, busy
        if scope == "module" then
            O:IndexPage(page, Progress)
            list, busy = O:SearchPage(page, text), page.indexRunning
        else
            list = O:Search(text)   -- (starts the background index)
            busy = O.indexing
        end
        rendering = false
        local n = math.min(#list, MAX_RESULTS)
        for i = 1, MAX_RESULTS do
            local hit = list[i]
            if i <= n then
                SetRow(i, hit.e.label, hit.path or hit.e.path, hit.e)
            elseif results.rows[i] then
                results.rows[i]:Hide()
            end
        end
        if n == 0 then
            if busy then
                SetRow(1, "Searching…", scope == "module" and "Going through the tabs of this module."
                    or "Going through every page, results appear in a moment.")
                n = 1
            elseif scope == "module" then
                SetRow(1, GUI:Tr("Nothing found in %s"):format(GUI:Tr(page.label or "this module")),
                    "Try another word, e.g. \"castbar\", \"border\" or \"font\".")
                SetRow(2, "Search all modules instead", "Shows matching settings from every page.", nil, AllInstead)
                n = 2
            else
                SetRow(1, "No settings found", "Try another word, e.g. \"castbar\", \"border\" or \"font\".")
                n = 1
            end
        end
        results.first = list[1] and list[1].e
        results:SetWidth(math.max(400, box:GetWidth()))
        results:SetHeight(n * RESULT_H + 8)
        results:Show()
    end
    -- results fill in while an index is built (refreshed at most every 0.25 s)
    local lastProgress = 0
    Progress = function(done)
        if rendering then return end   -- (first index step runs inside ShowResults)
        local t = eb:GetText() or ""
        if #t < 2 or not eb:HasFocus() then return end
        local now = GetTime()
        if done or now - lastProgress >= 0.25 then
            lastProgress = now
            ShowResults(t)
        end
    end
    O.onIndexProgress = Progress

    eb:HookScript("OnTextChanged", function(self)
        local t = self:GetText() or ""
        ph:SetShown(t == "")
        ShowResults(t)
    end)
    eb:HookScript("OnEditFocusGained", function(self)
        -- build in the background while the player types
        if O:SearchScope() == "module" then O:IndexPage(O.current, Progress) else O:StartIndexing() end
        ShowResults(self:GetText() or "")
    end)
    eb:HookScript("OnEnterPressed", function()
        if results:IsShown() and results.first then O:Jump(results.first) end
    end)
    eb:HookScript("OnEscapePressed", function(self)
        self:SetText("")
        results:Hide()
    end)
    eb:HookScript("OnEditFocusLost", function()
        -- give a click on a result row / the scope chip time to register
        C_Timer.After(0.25, function()
            if not eb:HasFocus() and not results:IsMouseOver() then results:Hide() end
        end)
    end)

    self.search = { box = box, eb = eb, ph = ph, chip = chip, results = results, Show = ShowResults, Fit = Fit }
    self:UpdateSearchScope()
end

-------------------------------------------------------------------------------
-- Main frame
-------------------------------------------------------------------------------
function O:Build()
    if self.frame then return end
    local f = W:Window("GravityUI_Options", WIDTH, HEIGHT)
    self.frame = f
    -- Edit Mode: the element overlays go below this window while it is open
    -- (otherwise they cover it, e.g. after "Options" in the elements list)
    local layerOwner = {}
    local function Layer()
        local edit = f:IsShown() and GUI:IsUnlocked()
        GUI:SetMoverOverlaysBehind(edit)
        -- the Edit Mode previews of popups (teleport reminder, ready check,
        -- raid status, world marks ...) sit on DIALOG: the window goes above
        local strata = edit and "FULLSCREEN" or "HIGH"
        if f:GetFrameStrata() ~= strata then f:SetFrameStrata(strata) end
        if O.searchResults then O.searchResults:SetFrameStrata(edit and "FULLSCREEN_DIALOG" or "DIALOG") end
    end
    f:HookScript("OnHide", Layer)
    GUI:On("UNLOCK_CHANGED", layerOwner, Layer)
    f.titleBar:SetHeight(TITLE_H)

    -- brand
    local logo = f.titleBar:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(GUI.Media.tex.logoS)
    logo:SetSize(32, 32)
    logo:SetPoint("LEFT", 14, 0)
    local word = f.titleBar:CreateTexture(nil, "ARTWORK")
    word:SetTexture(GUI.Media.tex.wordmark)
    word:SetTexCoord(0.28, 0.955, 0.33, 0.68)
    word:SetSize(162, 21)
    word:SetPoint("LEFT", logo, "RIGHT", 8, 0)

    -- window scale (title bar, right)
    local scale = W:Slider(f.titleBar, nil, 0.7, 1.5, 0.05,
        function() return GUI.db.global.optionsScale or 1 end,
        function(v)
            GUI.db.global.optionsScale = v
            f:SetScale(v)
            O:QueuePreviewRefresh()   -- (the preview keeps the in-game size)
        end, 170, "%.2f")
    scale:SetPoint("RIGHT", f.close, "LEFT", -16, 0)
    local scaleLbl = W:Text(f.titleBar, 11, "textDim")
    scaleLbl:SetPoint("RIGHT", scale, "LEFT", -10, 0)
    scaleLbl:SetText("Window scale")
    self.scaleSlider = scale

    -- settings search between the wordmark and the window scale
    self:BuildSearch(f, 14 + 32 + 8 + 162, function()
        return 8 + 28 + 16 + scale:GetWidth() + 10 + scaleLbl:GetStringWidth()
    end)

    -- sidebar
    local side = CreateFrame("Frame", nil, f)
    side:SetPoint("TOPLEFT", 0, -TITLE_H)
    side:SetPoint("BOTTOMLEFT", 0, 0)
    side:SetWidth(SIDEBAR_W)
    local sideBg = W:Tex(side, "BACKGROUND", 1)
    sideBg:SetAllPoints()
    local sideLine = W:Tex(side, "ARTWORK")
    sideLine:SetPoint("TOPRIGHT")
    sideLine:SetPoint("BOTTOMRIGHT")
    sideLine:SetWidth(1)
    T:Bind(side, function(_, th)
        local r, g, b = th:Color("panel")
        sideBg:SetVertexColor(r, g, b, 0.75)
        sideLine:SetVertexColor(th:Color("border"))
    end, "style")
    self.side = side

    -- Edit Mode: fixed at the top, stays in view while the list scrolls
    local editBtn = EditModeButton(side)
    editBtn:SetPoint("TOPLEFT", 10, -12)
    editBtn:SetPoint("TOPRIGHT", -10, -12)

    local navScroll, navChild = W:ScrollArea(side)
    navScroll:SetPoint("TOPLEFT", 0, -12 - EDIT_H - 6)
    navScroll:SetPoint("BOTTOMRIGHT", -1, 34)
    self.nav = { scroll = navScroll, child = navChild, editBtn = editBtn }

    local foot = W:Text(side, 10, "textDim")
    foot:SetPoint("BOTTOMLEFT", 14, 12)
    foot:SetText(O.VersionText())
    self.sideFoot = foot

    -- page header + tab bar
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", side, "TOPRIGHT", 24, -14)
    header:SetPoint("RIGHT", -24, 0)
    header:SetHeight(48)
    self.pageTitle = W:Text(header, 22)
    self.pageTitle:SetPoint("TOPLEFT")
    self.pageDesc = W:Text(header, 12, "textDim")
    self.pageDesc:SetPoint("TOPLEFT", self.pageTitle, "BOTTOMLEFT", 0, -5)
    -- one line inside the window; a cut-off description shows in full on hover
    self.pageDesc:SetPoint("RIGHT", header, "RIGHT", 0, 0)
    self.pageDesc:SetJustifyH("LEFT")
    self.pageDesc:SetWordWrap(false)
    self.pageDesc:SetMaxLines(1)
    header:EnableMouse(true)
    header:SetScript("OnEnter", function(h)
        local fs = O.pageDesc
        if not (fs and fs:IsTruncated()) then return end
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, h) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(h, "ANCHOR_BOTTOMLEFT", 0, 0)
        GameTooltip:SetText(fs:GetText() or "", 0.85, 0.87, 0.9, 1, true)
        GameTooltip:Show()
    end)
    header:SetScript("OnLeave", function() GameTooltip_Hide() end)

    -- "Reset module": every page of a module with its own profile section
    local reset = W:Button(header, "Reset module", 112, 22, function() O:ResetCurrentModule() end)
    reset:SetPoint("TOPRIGHT", header, "TOPRIGHT", 0, 0)
    W:SetTooltip(reset, "Reset module", "Sets every setting of this module in the current profile back to "
        .. "the defaults (asks first). Positions in Edit Mode and other modules stay as they are.")
    reset:Hide()
    self.resetBtn = reset

    local tabBar = CreateFrame("Frame", nil, f)
    tabBar:SetPoint("TOPLEFT", side, "TOPRIGHT", 18, -64)
    tabBar:SetPoint("RIGHT", -18, 0)
    tabBar:SetHeight(34)
    local tabLine = W:Tex(tabBar, "BACKGROUND")
    tabLine:SetPoint("BOTTOMLEFT")
    tabLine:SetPoint("BOTTOMRIGHT")
    tabLine:SetHeight(1)
    T:Bind(tabBar, function() tabLine:SetVertexColor(1, 1, 1, 0.07) end, "style")
    self.tabBar = tabBar

    local subBar = CreateFrame("Frame", nil, f)
    subBar:SetPoint("TOPLEFT", side, "TOPRIGHT", 20, -100)
    subBar:SetPoint("RIGHT", -18, 0)
    subBar:SetHeight(32)
    subBar:Hide()
    self.subBar = subBar

    local content = CreateFrame("Frame", nil, f)
    self.content = content

    -- live preview strip (pages that register one)
    self:BuildPreviewStrip(f)

    -- footer
    local footer = CreateFrame("Frame", nil, f)
    footer:SetPoint("BOTTOMLEFT", side, "BOTTOMRIGHT", 0, 0)
    footer:SetPoint("BOTTOMRIGHT")
    footer:SetHeight(FOOTER_H)
    local footLine = W:Tex(footer, "ARTWORK")
    footLine:SetPoint("TOPLEFT")
    footLine:SetPoint("TOPRIGHT")
    footLine:SetHeight(1)
    T:Bind(footer, function(_, th) footLine:SetVertexColor(th:Color("border")) end, "style")
    local reload = W:Button(footer, "Reload UI", 130, 28, function() ReloadUI() end)
    reload:SetPoint("LEFT", 20, 0)
    local close = W:Button(footer, "Close", 130, 28, function() f:Hide() end, "primary")
    close:SetPoint("RIGHT", -20, 0)

    -- Discord: icon button left of Close, click opens a copy box
    do
        local link = GUI.DISCORD_URL
        StaticPopupDialogs["GRAVITYUI_COPY_LINK"] = StaticPopupDialogs["GRAVITYUI_COPY_LINK"] or {
            text = "%s", button1 = CLOSE or "Close",
            hasEditBox = true, editBoxWidth = 280,
            OnShow = function(self, data)
                local eb = (self.GetEditBox and self:GetEditBox()) or self.editBox or self.EditBox
                if eb then
                    eb:SetText(data or "")
                    eb:HighlightText()
                    eb:SetFocus()
                end
            end,
            EditBoxOnEnterPressed = function(self) self:GetParent():Hide() end,
            EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
            timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        }
        local dc = CreateFrame("Button", nil, footer)
        dc:SetSize(28, 28)
        dc:SetPoint("RIGHT", close, "LEFT", -16, 0)
        local icon = dc:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        icon:SetTexture(GUI.Media.tex.discord)
        dc:SetScript("OnEnter", function(self)
            icon:SetVertexColor(T:Accent())
            if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(GUI:Tr("Join our Discord"), T:Accent())
            GameTooltip:AddLine(GUI:Tr("Click to copy the link:") .. " " .. T:AccentText(link), 1, 1, 1)
            GameTooltip:Show()
        end)
        dc:SetScript("OnLeave", function()
            icon:SetVertexColor(1, 1, 1, 1)
            GameTooltip:Hide()
        end)
        dc:SetScript("OnClick", function()
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            StaticPopup_Show("GRAVITYUI_COPY_LINK", GUI:Tr("GravityUI Discord - press Ctrl+C to copy"), nil, link)
        end)

        -- homepage: globe icon left of Discord, same copy box
        local site = GUI.WEBSITE_URL
        if site then
            local web = CreateFrame("Button", nil, footer)
            -- the globe fills its texture, the Discord logo has padding: 20 px
            -- looks the same size as the 28 px Discord button
            web:SetSize(20, 20)
            web:SetPoint("RIGHT", dc, "LEFT", -10, 0)
            local wicon = web:CreateTexture(nil, "ARTWORK")
            wicon:SetAllPoints()
            wicon:SetTexture(GUI.Media.tex.web)
            web:SetScript("OnEnter", function(self)
                wicon:SetVertexColor(T:Accent())
                if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(GUI:Tr("Visit our homepage"), T:Accent())
                GameTooltip:AddLine(GUI:Tr("Click to copy the link:") .. " " .. T:AccentText(site), 1, 1, 1)
                GameTooltip:Show()
            end)
            web:SetScript("OnLeave", function()
                wicon:SetVertexColor(1, 1, 1, 1)
                GameTooltip:Hide()
            end)
            web:SetScript("OnClick", function()
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
                StaticPopup_Show("GRAVITYUI_COPY_LINK", GUI:Tr("Gravity homepage - press Ctrl+C to copy"), nil, site)
            end)
        end
    end

    -- closing the window counts as leaving the page (Info: "NEW" badge ends)
    f:HookScript("OnHide", function()
        local p = O.current
        if p and p.onLeave then p.onLeave(p) end
        O:ClearSearch()
    end)

    f:SetScript("OnShow", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPEN)
        Layer()          -- (Edit Mode: element overlays below this window)
        f:Raise()
        O.sideFoot:SetText(O.VersionText())
        O.scaleSlider:Refresh()
        if O.search then O.search.Fit() end   -- (font / locale may have changed the scale label)
        O:RefreshCurrent()
        O:QueuePreviewRefresh()
    end)

    self:BuildNav()
    GUI:On("THEME_CHANGED", self, function() O:UpdateNavState(); O:UpdateTabState(); O:QueuePreviewRefresh() end)
    GUI:On("PROFILE_CHANGED", self, function()
        O.sideFoot:SetText(O.VersionText())
        O:InvalidatePages()
        O:QueuePreviewRefresh()
    end)
    -- the live preview follows everything that changes a look
    local previewEvents = {}
    for _, msg in ipairs({ "COLORS_CHANGED", "PIXEL_SCALE_CHANGED", "PROFILE_SECTION_RESET", "MODULE_ENABLED", "MODULE_DISABLED",
                           "FRAMESTYLE_CHANGED" }) do
        GUI:On(msg, previewEvents, function() O:QueuePreviewRefresh() end)
    end
    GUI:On("UNLOCK_CHANGED", self, function(_, _, unlocked)
        -- step out of the way while editing, come back afterwards
        if unlocked and f:IsShown() then
            O.reopenAfterEdit = true
            f:Hide()
        elseif not unlocked and O.reopenAfterEdit then
            O.reopenAfterEdit = nil
            if not InCombatLockdown() then f:Show() end
        end
        O:UpdateNavState()
    end)
    GUI:On("MODULE_ENABLED", self, function() O:UpdateNavState(); O:InvalidateModuleBanner() end)
    GUI:On("MODULE_DISABLED", self, function() O:UpdateNavState(); O:InvalidateModuleBanner() end)
    -- keep the visible page in sync with changes made in the Edit Mode panel / by dragging
    GUI:On("SETTINGS_CHANGED", self, function()
        if O.frame and O.frame:IsShown() then
            O:RefreshCurrent()
            O:QueuePreviewRefresh()
        end
    end)
end

function O:Open(key, tab)
    if InCombatLockdown() then
        GUI:Print("Options will open after combat.")
        GUI:RunOOC(function() O:Open(key, tab) end, "options-open")
        return
    end
    self:Build()
    self.frame:SetScale(GUI.db.global.optionsScale or 1)
    self.frame:Show()
    -- no page requested: current page > start page (Info after an update /
    -- on the very first visit) > last visited page
    local target = key or (self.current and self.current.key)
        or (self.StartPage and self:StartPage()) or GUI.db.global.lastOptionsPage
    if not (target and self.pages[target]) then
        local q = QuickPages()[1]
        target = q and q.key
    end
    if target then self:Select(target, tab) end
end

-- /gui reset window, /gravityreset: default size, centered, scale 1
function O:ResetWindow()
    GUI.db.global.optionsScale = nil
    local f = self.frame
    if not f then return end
    f:StopMovingOrSizing()
    f:ClearAllPoints()
    f:SetPoint("CENTER")
    f:SetSize(WIDTH, HEIGHT)
    f:SetScale(1)
    if self.scaleSlider and self.scaleSlider.Refresh then self.scaleSlider:Refresh() end
end

function O:Toggle()
    if self.frame and self.frame:IsShown() then
        self.frame:Hide()
    else
        self:Open()
    end
end