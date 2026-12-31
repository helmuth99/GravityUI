-------------------------------------------------------------------------------
-- GravityUI - Info page
-- Top entry of the options sidebar:
--   Overview        version header, what's new, quick facts
--   Patch Notes     Core\Changelog.lua (newest open, older ones collapsible)
--   Getting Started short tour with buttons that jump to the right page / tab
--   Features        every module with its description and on/off state
--
-- Opens on the very first visit of the options and once more after every
-- version change (GUI.Changelog:CurrentKey()); until then the sidebar entry
-- carries a "NEW" badge. Seen state: GUI.db.global.infoSeenVersion.
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local T = GUI.Theme
local O = GUI.Options
local CL = GUI.Changelog

local Info = {}
GUI.Info = Info

local PAD   = 14     -- page margin
local GAP   = 12     -- between blocks
local CPAD  = 16     -- card padding
local TAG_W = 80     -- column of the category tags
local TILE_H, TILE_GAP = 92, 10

-------------------------------------------------------------------------------
-- Seen state / version badge
-------------------------------------------------------------------------------
function Info:IsNew()
    local g = GUI.db and GUI.db.global
    if not g then return false end
    return g.infoSeenVersion ~= CL:CurrentKey()
end

function Info:MarkSeen()
    local g = GUI.db and GUI.db.global
    if g then g.infoSeenVersion = CL:CurrentKey() end
end

-- O:Open() asks this when no page was requested: the Info page wins on the
-- first visit and after a version change, otherwise the last page is used.
function O:StartPage()
    if Info:IsNew() then return "info" end
end

-------------------------------------------------------------------------------
-- Actions
-------------------------------------------------------------------------------
local function Go(key, tab, sub)
    return function()
        if O.pages[key] then O:Select(key, tab, sub) end
    end
end

-- same as the sidebar entry: the options step aside and come back afterwards
local function EditMode()
    GUI:ToggleUnlocked()
end

local function RunSlash(msg)
    return function()
        local fn = SlashCmdList and SlashCmdList.GRAVITYUI
        if fn then fn(msg) end
    end
end

-- copy box of the options window (Options.lua)
local function CopyDiscord()
    local link = GUI.DISCORD_URL
    if StaticPopupDialogs and StaticPopupDialogs.GRAVITYUI_COPY_LINK then
        StaticPopup_Show("GRAVITYUI_COPY_LINK", GUI:Tr("GravityUI Discord - press Ctrl+C to copy"), nil, link)
    else
        GUI:Print("Discord: " .. link)
    end
end

local function CopyWebsite()
    local link = GUI.WEBSITE_URL
    if not link then return end
    if StaticPopupDialogs and StaticPopupDialogs.GRAVITYUI_COPY_LINK then
        StaticPopup_Show("GRAVITYUI_COPY_LINK", GUI:Tr("Gravity homepage - press Ctrl+C to copy"), nil, link)
    else
        GUI:Print("Homepage: " .. link)
    end
end

local function Cmd(text)
    return T:AccentText(text)
end

local function ModuleCounts()
    local on, all = 0, 0
    for _, p in pairs(O.pages) do
        if p.module then
            local m = GUI:GetModule(p.module)
            if m and m:IsSupported() then
                all = all + 1
                if m:IsEnabledInProfile() then on = on + 1 end
            end
        end
    end
    return on, all
end

local function Accent(th) return (th or T):Accent() end

local CATS = {
    new      = { label = "NEW",      color = Accent },
    improved = { label = "IMPROVED", color = function() return 0.42, 0.84, 0.54 end },
    fixed    = { label = "FIXED",    color = function() return 1.00, 0.70, 0.32 end },
}
local CAT_ORDER = { "new", "improved", "fixed" }

-------------------------------------------------------------------------------
-- Building blocks
-- Every block is a frame with :Layout(width) -> height; the page stack
-- re-measures all blocks on every refresh (font / size changes, toggles).
-------------------------------------------------------------------------------
local function Para(parent, size, colorKey)
    local fs = W:Text(parent, size, colorKey)
    fs:SetWordWrap(true)
    fs:SetNonSpaceWrap(false)
    fs:SetJustifyV("TOP")
    fs:SetSpacing(2)
    return fs
end

local function Measure(fs, width)
    fs:SetWidth(math.max(20, width))
    return math.ceil(fs:GetStringHeight() or 12)
end

-- font string with its own color source (re-applied on theme changes)
local function ColorText(parent, size, getColor)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    fs.getColor = getColor
    T:Bind(fs, function(f, th)
        th:ApplyFont(f, size)
        f:SetTextColor(f.getColor(th))
    end, "font")
    return W:Translatable(fs)
end

local function Card(parent, accentEdge)
    local c = CreateFrame("Frame", nil, parent)
    GUI:CreateBackdrop(c)
    local edge
    if accentEdge then
        edge = W:Tex(c, "ARTWORK")
        edge:SetWidth(3)
        edge:SetPoint("TOPLEFT", 1, -1)
        edge:SetPoint("BOTTOMLEFT", 1, 1)
    end
    T:Bind(c, function(f, th)
        local r, g, b = th:Color("panel")
        GUI:SetBackdropColor(f, r, g, b, 0.72)
        GUI:SetBorderColor(f, th:Color("border"))
        if edge then edge:SetVertexColor(th:Accent()) end
    end, "style")
    return c
end

-- rounded tag: tinted pill + colored caps text
local function Pill(parent, size, getColor)
    local p = CreateFrame("Frame", nil, parent)
    local bg = p:CreateTexture(nil, "ARTWORK")
    bg:SetTexture(GUI.Media.tex.pill)
    bg:SetAllPoints()
    local fs = W:Translatable(p:CreateFontString(nil, "OVERLAY"))
    fs:SetPoint("CENTER", 0, 0)
    fs:SetJustifyH("CENTER")
    fs:SetWordWrap(false)
    p.getColor = getColor
    local function Apply(th)
        th:ApplyFont(fs, size)
        local r, g, b = p.getColor(th)
        fs:SetTextColor(r, g, b)
        bg:SetVertexColor(r, g, b, 0.17)
        p:SetSize(math.ceil(fs:GetUnboundedStringWidth() or 0) + 16, size + 8)
    end
    T:Bind(fs, function(_, th) Apply(th) end, "font")
    function p:SetLabel(text, newColor)
        if newColor then self.getColor = newColor end
        fs:SetText(text)
        Apply(T)
    end
    return p
end

-- section title: accent diamond + caps text + fading line
local function Heading(parent, text)
    local f = CreateFrame("Frame", nil, parent)
    local mark = W:Tex(f, "ARTWORK")
    mark:SetSize(7, 7)
    mark:SetPoint("LEFT", 2, 0)
    mark:SetRotation(math.rad(45))
    local fs = W:Text(f, 12)
    fs:SetPoint("LEFT", mark, "RIGHT", 9, 0)
    fs:SetText(GUI:Upper(GUI:Tr(text)))
    local line = W:Tex(f, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("LEFT", fs, "RIGHT", 12, 0)
    line:SetPoint("RIGHT")
    T:Bind(f, function(_, th)
        local r, g, b = th:Accent()
        mark:SetVertexColor(r, g, b, 1)
        line:SetGradient("HORIZONTAL", CreateColor(r, g, b, 0.40), CreateColor(r, g, b, 0))
    end, "accent")
    function f:Layout() return 22 end
    return f
end

local function TextBlock(parent, text, size, colorKey)
    local f = CreateFrame("Frame", nil, parent)
    local fs = Para(f, size or 12, colorKey or "textDim")
    fs:SetPoint("TOPLEFT")
    fs:SetText(text or "")
    f.fs = fs
    function f:Layout(width) return Measure(fs, width) end
    return f
end

-- dot + wrapped text with hanging indent
local function Bullet(parent, text, getColor)
    local f = CreateFrame("Frame", nil, parent)
    local dot = f:CreateTexture(nil, "ARTWORK")
    dot:SetTexture(GUI.Media.tex.circle)
    dot:SetSize(5, 5)
    dot:SetPoint("TOPLEFT", 3, -6)
    T:Bind(dot, function(d, th) d:SetVertexColor(getColor(th)) end, "accent")
    local fs = Para(f, 12, "text")
    fs:SetPoint("TOPLEFT", 16, 0)
    fs:SetText(text)
    function f:Layout(width)
        local h = Measure(fs, width - 16)
        self:SetSize(width, h)
        return h
    end
    return f
end

-- one change with its category tag in front
local function NoteRow(parent, note)
    local f = CreateFrame("Frame", nil, parent)
    local cat = CATS[note[1]] or CATS.new
    local pill = Pill(f, 9, cat.color)
    pill:SetLabel(cat.label)
    pill:SetPoint("TOPLEFT", 0, 0)
    local fs = Para(f, 12, "text")
    fs:SetPoint("TOPLEFT", TAG_W, -1)
    fs:SetText(note[2])
    function f:Layout(width)
        local h = math.max(pill:GetHeight(), Measure(fs, width - TAG_W) + 1)
        self:SetSize(width, h)
        return h
    end
    return f
end

local function DiscordButton(parent, width)
    local b = W:Button(parent, "Join Discord", width or 132, 26, CopyDiscord)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(GUI.Media.tex.discord)
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", 9, 0)
    W:SetTooltip(b, "Join our Discord", "Click to copy the invite link: " .. GUI.DISCORD_URL)
    return b
end

-- vertical stack of blocks inside a scroll child
local function Stack(child, width)
    local st = { child = child, inner = width - PAD * 2, blocks = {} }
    function st:Add(f, gap)
        self.blocks[#self.blocks + 1] = { f = f, gap = gap or GAP }
        return f
    end
    function st:Reflow()
        local y = -PAD
        for _, b in ipairs(self.blocks) do
            local f = b.f
            local h = math.max(1, math.ceil(f:Layout(self.inner) or 0))
            f:SetSize(self.inner, h)
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", self.child, "TOPLEFT", PAD, y)
            y = y - h - b.gap
        end
        self.child:SetHeight(math.max(1, -y + PAD))
    end
    return st
end

local function PageLayout(st, refreshers)
    return {
        Refresh = function()
            for _, fn in ipairs(refreshers) do fn() end
            st:Reflow()
        end,
    }
end

-------------------------------------------------------------------------------
-- Overview
-------------------------------------------------------------------------------
local DESCRIPTION = "A modern, modular complete interface for World of Warcraft. Unit frames, action bars, "
    .. "cooldowns, nameplates, group tools and many quality-of-life modules - one consistent look, "
    .. "one Edit Mode, one place for every setting."

local function VersionLabel()
    if GUI.version == "dev" then return "DEV BUILD" end
    local v = tostring(GUI.version)
    return (v:match("^%d") and "v" .. v or v):upper()
end

local function HeroCard(parent, refresh)
    local c = Card(parent)
    local glow = c:CreateTexture(nil, "BACKGROUND", nil, -6)
    glow:SetTexture(GUI.Media.tex.white)
    glow:SetPoint("TOPLEFT", 1, -1)
    glow:SetPoint("BOTTOMRIGHT", -1, 1)
    T:Bind(glow, function(t, th)
        local r, g, b = th:Accent()
        t:SetGradient("HORIZONTAL", CreateColor(r, g, b, 0.16), CreateColor(r, g, b, 0))
    end, "accent")

    local LOGO = 88
    local X = 22 + LOGO + 22
    local logo = c:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(GUI.Media.tex.logo)
    logo:SetSize(LOGO, LOGO)
    logo:SetPoint("TOPLEFT", 22, -22)
    local word = c:CreateTexture(nil, "ARTWORK")
    word:SetTexture(GUI.Media.tex.wordmark)
    word:SetTexCoord(0.28, 0.955, 0.33, 0.68)
    word:SetSize(216, 28)
    word:SetPoint("TOPLEFT", X, -24)
    local ver = Pill(c, 10, Accent)
    ver:SetPoint("LEFT", word, "RIGHT", 12, -1)
    local meta = W:Text(c, 11, "textDim")
    meta:SetPoint("TOPLEFT", word, "BOTTOMLEFT", 0, -8)
    local desc = Para(c, 12, "text")
    desc:SetPoint("TOPLEFT", meta, "BOTTOMLEFT", 0, -10)
    desc:SetText(DESCRIPTION)

    local b1 = W:Button(c, "Open Edit Mode", 140, 26, EditMode, "primary")
    b1:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -14)
    W:SetTooltip(b1, "Edit Mode", "Unlock every GravityUI element to move it. The options come back when you leave Edit Mode.")
    local b2 = W:Button(c, "Getting started", 132, 26, Go("info", "tour"))
    b2:SetPoint("LEFT", b1, "RIGHT", 8, 0)
    local b3 = DiscordButton(c)
    b3:SetPoint("LEFT", b2, "RIGHT", 8, 0)
    if GUI.WEBSITE_URL then
        local b4 = W:Button(c, "Homepage", 120, 26, CopyWebsite)
        local wi = b4:CreateTexture(nil, "ARTWORK")
        wi:SetTexture(GUI.Media.tex.web)
        wi:SetSize(14, 14)
        wi:SetPoint("LEFT", 9, 0)
        W:SetTooltip(b4, "Visit our homepage", "Click to copy the link: " .. GUI.WEBSITE_URL)
        b4:SetPoint("LEFT", b3, "RIGHT", 8, 0)
    end

    refresh[#refresh + 1] = function()
        ver:SetLabel(VersionLabel())
        local latest = CL:Latest()
        local parts = {}
        if Info.freshVisit and Info.updatedFrom then parts[#parts + 1] = T:AccentText("Updated") end
        if latest then parts[#parts + 1] = ("Patch notes %s  ·  %s"):format(latest.version, latest.date) end
        parts[#parts + 1] = "Profile: " .. GUI:GetProfileName()
        meta:SetText(table.concat(parts, "  ·  "))
    end

    function c:Layout(width)
        local dh = Measure(desc, width - X - 22)
        local h = 24 + 28 + 8 + 13 + 10 + dh + 14 + 26 + 22
        return math.max(h, 22 + LOGO + 22)
    end
    return c
end

-- highlights: new first, then improved, then fixed
local function Highlights(entry, max)
    local out = {}
    for _, cat in ipairs(CAT_ORDER) do
        for _, n in ipairs(entry.notes or {}) do
            if n[1] == cat and #out < max then out[#out + 1] = n end
        end
    end
    return out
end

local function WhatsNewCard(parent, entry)
    local c = Card(parent, true)
    local title = W:Text(c, 14)
    title:SetPoint("TOPLEFT", CPAD + 4, -CPAD)
    title:SetText(entry.title or entry.version)
    local sub = W:Text(c, 11, "textDim")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText(entry.version .. "  ·  " .. (entry.date or ""))
    local rows = {}
    local list = Highlights(entry, 6)
    for _, n in ipairs(list) do rows[#rows + 1] = NoteRow(c, n) end
    local more = W:Button(c, "All patch notes  ›", 150, 24, Go("info", "patchnotes"))
    local rest = W:Text(c, 11, "textDim")
    rest:SetPoint("LEFT", more, "RIGHT", 12, 0)
    local hidden = #(entry.notes or {}) - #list
    rest:SetText(hidden > 0 and ("+ %d more change%s"):format(hidden, hidden == 1 and "" or "s") or "")

    function c:Layout(width)
        local inner = width - CPAD * 2 - 4
        local y = -CPAD - 16 - 6 - 13 - 14
        for _, r in ipairs(rows) do
            local h = r:Layout(inner)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", CPAD + 4, y)
            y = y - h - 8
        end
        y = y - 6
        more:ClearAllPoints()
        more:SetPoint("TOPLEFT", CPAD + 4, y)
        return -(y - 24 - CPAD)
    end
    return c
end

local function StatTiles(parent, refresh)
    local f = CreateFrame("Frame", nil, parent)
    local defs = {
        { "MODULES",  function() local on, all = ModuleCounts() return ("%d / %d enabled"):format(on, all) end,
          Go("info", "features"), "Every module at a glance" },
        { "PROFILE",  function() return GUI:GetProfileName() end,
          Go("profiles", "profiles"), "Switch, copy and share profiles" },
        { "UI SCALE", function() return ("%.2f"):format(UIParent:GetScale() or 1) end,
          Go("general", "scale"), "Presets and razor-sharp scaling" },
    }
    local tiles = {}
    for i, d in ipairs(defs) do
        local t = CreateFrame("Button", nil, f)
        GUI:CreateBackdrop(t)
        T:Bind(t, function(b, th)
            local r, g, bl = th:Color("panel")
            GUI:SetBackdropColor(b, r, g, bl, 0.72)
            GUI:SetBorderColor(b, th:Color("border"))
        end, "style")
        W:AddHover(t)
        W:SetTooltip(t, d[4], "Click to open.")
        local lbl = ColorText(t, 10, Accent)
        lbl:SetPoint("TOPLEFT", 14, -12)
        lbl:SetText(d[1])
        local val = W:Text(t, 15)
        val:SetPoint("TOPLEFT", lbl, "BOTTOMLEFT", 0, -7)
        val:SetPoint("RIGHT", -26, 0)
        local arrow = W:Text(t, 16, "textDim")
        arrow:SetPoint("RIGHT", -12, 0)
        arrow:SetText("›")
        t:SetScript("OnClick", function()
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
            d[3]()
        end)
        t.val, t.get = val, d[2]
        tiles[i] = t
    end
    refresh[#refresh + 1] = function()
        for _, t in ipairs(tiles) do t.val:SetText(t.get()) end
    end
    function f:Layout(width)
        local tw = math.floor((width - GAP * (#tiles - 1)) / #tiles)
        for i, t in ipairs(tiles) do
            t:SetSize(tw, 62)
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", (i - 1) * (tw + GAP), 0)
        end
        return 62
    end
    return f
end

local function BuildOverview(content, width)
    local st = Stack(content, width)
    local refresh = {}
    st:Add(HeroCard(content, refresh), 20)
    local latest = CL:Latest()
    if latest then
        st:Add(Heading(content, "What's new"), 10)
        st:Add(WhatsNewCard(content, latest), 20)
    end
    st:Add(Heading(content, "At a glance"), 10)
    st:Add(StatTiles(content, refresh), GAP)
    for _, fn in ipairs(refresh) do fn() end
    st:Reflow()
    return PageLayout(st, refresh)
end

-------------------------------------------------------------------------------
-- Patch notes
-------------------------------------------------------------------------------
local HEAD_H = 54

local function EntryCard(parent, entry, index, onToggle)
    local c = Card(parent, index == 1)
    c.expanded = (index == 1)
    local counts = CL:Counts(entry)

    local head = CreateFrame("Button", nil, c)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    head:SetHeight(HEAD_H)
    local hl = W:Tex(head, "BACKGROUND")
    hl:SetPoint("TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", -1, 0)
    hl:SetVertexColor(1, 1, 1, 0.035)
    hl:Hide()
    local ver = W:Text(head, 15)
    ver:SetPoint("TOPLEFT", CPAD + 4, -11)
    ver:SetText(entry.version)
    if index == 1 then
        local latest = Pill(head, 9, Accent)
        latest:SetLabel("LATEST")
        latest:SetPoint("LEFT", ver, "RIGHT", 10, 0)
    end
    local sub = W:Text(head, 11, "textDim")
    sub:SetPoint("TOPLEFT", ver, "BOTTOMLEFT", 0, -6)
    sub:SetPoint("RIGHT", -220, 0)
    sub:SetText(((entry.title and entry.title .. "  ·  ") or "") .. (entry.date or ""))
    local sum = W:Text(head, 11, "textDim")
    sum:SetPoint("RIGHT", -42, 0)
    local bits = {}
    for _, cat in ipairs(CAT_ORDER) do
        if counts[cat] > 0 then bits[#bits + 1] = counts[cat] .. " " .. cat end
    end
    sum:SetText(table.concat(bits, "  ·  "))
    local arrow = W:Text(head, 16, "textDim")
    arrow:SetPoint("RIGHT", -CPAD, 0)
    head:SetScript("OnEnter", function() hl:Show() arrow:SetTextColor(1, 1, 1) end)
    head:SetScript("OnLeave", function() hl:Hide() arrow:SetTextColor(T:Color("textDim")) end)
    head:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        c.expanded = not c.expanded
        onToggle()
    end)

    -- body: changes grouped by category
    local body = CreateFrame("Frame", nil, c)
    body:SetPoint("TOPLEFT", 0, -HEAD_H)
    body:SetPoint("TOPRIGHT", 0, -HEAD_H)
    local sep = W:Tex(body, "ARTWORK")
    sep:SetHeight(1)
    sep:SetPoint("TOPLEFT", CPAD, 0)
    sep:SetPoint("TOPRIGHT", -CPAD, 0)
    sep:SetVertexColor(1, 1, 1, 0.06)
    local groups = {}
    for _, cat in ipairs(CAT_ORDER) do
        local def = CATS[cat]
        local g = { bullets = {} }
        for _, n in ipairs(entry.notes or {}) do
            if n[1] == cat then
                g.bullets[#g.bullets + 1] = Bullet(body, n[2], def.color)
                O:RegisterRow(n[2], entry.version, head)
            end
        end
        if #g.bullets > 0 then
            g.pill = Pill(body, 9, def.color)
            g.pill:SetLabel(def.label)
            groups[#groups + 1] = g
        end
    end
    -- search: version headline (the items above jump to the same header)
    O:RegisterRow(entry.version .. (entry.title and (" - " .. entry.title) or ""), nil, head)

    function c:Layout(width)
        arrow:SetText(self.expanded and "-" or "+")
        body:SetShown(self.expanded)
        if not self.expanded then return HEAD_H end
        local y = -14
        for _, g in ipairs(groups) do
            g.pill:ClearAllPoints()
            g.pill:SetPoint("TOPLEFT", body, "TOPLEFT", CPAD + 4, y)
            y = y - g.pill:GetHeight() - 8
            for _, b in ipairs(g.bullets) do
                local h = b:Layout(width - CPAD * 2 - 12)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", body, "TOPLEFT", CPAD + 8, y)
                y = y - h - 6
            end
            y = y - 8
        end
        body:SetHeight(-y)
        return HEAD_H - y + 4
    end
    return c
end

local function BuildPatchNotes(content, width)
    local st = Stack(content, width)
    st:Add(TextBlock(content, "What changed in the latest versions. Click a version to expand or collapse it."), GAP)
    for i, entry in ipairs(CL.entries) do
        if i > CL.MAX_SHOWN then break end
        st:Add(EntryCard(content, entry, i, function() st:Reflow() end), 10)
    end
    st:Reflow()
    return PageLayout(st, {})
end

-------------------------------------------------------------------------------
-- Getting started
-------------------------------------------------------------------------------
local function GoBtn(label, key, tab, sub, variant)
    return { label = label, fn = Go(key, tab, sub), page = key, variant = variant }
end

local STEPS = {
    { title = "Quick setup",
      text = function() return "The setup wizard walks you through the basics in four steps: UI scale, accent color, how to start "
          .. "(GravityUI Standard, plain defaults or a community profile) and which modules you use. "
          .. "Open it any time with " .. Cmd(GUI.slash .. " setup") .. " - finishing it replaces the active profile (a backup is made first)." end,
      buttons = { { label = "Open setup", fn = function()
          if GUI.Welcome and GUI.Welcome.OpenSetup then GUI.Welcome:OpenSetup() end
      end, variant = "primary" } } },
    { title = "Arrange your interface in Edit Mode",
      text = function() return "Unlock every GravityUI element at once: drag frames, let them snap to each other and fine-tune "
          .. "anchors and exact offsets in the Edit Mode panel. The options window comes back when you leave Edit Mode. "
          .. "Shortcut: " .. Cmd(GUI.slash .. " edit") .. " or right-click the GravityUI entry in the addon menu." end,
      buttons = { { label = "Open Edit Mode", fn = EditMode } } },
    { title = "Pick your theme and accent color",
      text = "One accent color drives borders, highlights and bars in every module. Fonts, surfaces, shadows and the statusbar texture are set in the same place.",
      buttons = { GoBtn("Theme", "general", "theme"), GoBtn("Colors", "general", "colors") } },
    { title = "Set the UI scale",
      text = "Choose a preset or razor-sharp scaling for your resolution, so borders stay crisp and nothing looks blurry.",
      buttons = { GoBtn("UI Scale", "general", "scale") } },
    { title = "Profiles and spec profiles",
      text = "Every character uses a profile. Create, copy and switch profiles, let your specializations switch them automatically and share complete profiles or single modules as import strings.",
      buttons = { GoBtn("Profiles", "profiles", "profiles"), GoBtn("Import / Export", "profiles", "sharing") } },
    { title = "Turn modules on or off",
      text = "Every module has a power switch next to its name in the sidebar (and on its tile in Features). Disabled modules stay completely inactive; some changes ask for a reload.",
      buttons = { GoBtn("Module overview", "info", "features") } },
    { title = "Unit Frames, Party & Raid",
      text = "Player, target, target of target and focus frames with castbars - plus party and raid frames with layouts, sorting, auras, dispel highlight and click casting.",
      buttons = { GoBtn("Unit Frames", "unitframes"), GoBtn("Party & Raid", "partyraid") } },
    { title = "Action Bars",
      text = "Up to ten bars with pet and stance bar, extra action button, micro menu and bags - paging, mouseover fade, keybind text and cooldown numbers included.",
      buttons = { GoBtn("Action Bars", "actionbars") } },
    { title = "Cooldown Manager",
      text = "Builds on Blizzard's Cooldown Manager: icon groups, aura timers, class resources and custom bars, with your keybinds on the icons.",
      buttons = { GoBtn("Cooldown Manager", "cooldownmanager") } },
    { title = "Style the Blizzard windows",
      text = "UI Styling gives Blizzard's windows, popups and menus the GravityUI look in your accent color.",
      buttons = { GoBtn("UI Styling", "uistyling") } },
    { title = "Help and slash commands",
      text = "All commands are listed below. Questions, ideas or a bug? Come and talk to us on Discord or visit our homepage.",
      buttons = { { label = "Print commands", fn = RunSlash("help") }, { label = "Join Discord", fn = CopyDiscord },
                  { label = "Homepage", fn = CopyWebsite } } },
}

local SL = GUI.slash
local COMMANDS = {
    { SL, "Open or close the options (also /gravityui)" },
    { SL .. " edit", "Toggle Edit Mode (move frames)" },
    { SL .. " setup", "Setup wizard: UI scale, accent color, start profile, modules" },
    { SL .. " kb", "Quick Keybind Mode (also /kb)" },
    { SL .. " profile <name>", "Switch to another profile" },
    { SL .. " reset movers", "Reset all frame positions of this profile" },
    { SL .. " reset window", "Reset size, position and scale of the options window" },
    { SL .. " perf", "Performance Monitor" },
    { SL .. " block", "List the frames under the mouse (finds click blockers)" },
    { SL .. " keys", "Show what the Cooldown Manager keybind scan sees (support)" },
    { SL .. " debug", "Toggle debug output" },
    { "/rl", "Reload the UI" },
    { "/cdm", "Blizzard's Cooldown Manager settings" },
    { "/guialt", "Open the Alt Manager (also /alt)" },
    { "/gbr", "Buff Reminder: raid | test | reset (also /guic)" },
    { "/gcl", "Combat logging status, /gcl toggle starts / stops (also /glog)" },
    { "/guiinv", "Guild Tools: rank invite" },
}
local BTN_W = 156

local function StepCard(parent, index, step, refresh)
    local c = Card(parent)
    local num = CreateFrame("Frame", nil, c)
    num:SetSize(30, 30)
    num:SetPoint("TOPLEFT", CPAD, -CPAD)
    local ring = num:CreateTexture(nil, "ARTWORK")
    ring:SetTexture(GUI.Media.tex.circle)
    ring:SetAllPoints()
    T:Bind(ring, function(t, th)
        local r, g, b = th:Accent()
        t:SetVertexColor(r, g, b, 0.20)
    end, "accent")
    local n = ColorText(num, 13, Accent)
    n:SetPoint("CENTER", 0, 0)
    n:SetJustifyH("CENTER")
    n:SetText(index)

    local X = CPAD + 30 + 14
    local title = W:Text(c, 14)
    title:SetPoint("TOPLEFT", X, -CPAD - 1)
    title:SetText(step.title)
    local text = Para(c, 12, "textDim")
    text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -7)

    local buttons = {}
    for i, def in ipairs(step.buttons or {}) do
        local b = W:Button(c, def.label .. "  ›", BTN_W, 24, def.fn, def.variant)
        b:SetPoint("TOPRIGHT", -CPAD, -CPAD - (i - 1) * 30)
        b.page = def.page
        buttons[i] = b
    end
    refresh[#refresh + 1] = function()
        for _, b in ipairs(buttons) do
            if b.page then W:SetEnabled(b, O.pages[b.page] ~= nil) end
        end
    end
    O:RegisterRow(step.title, nil, c)

    function c:Layout(width)
        local t = step.text
        text:SetText(type(t) == "function" and t() or t)
        local rightW = #buttons > 0 and (BTN_W + 20) or 0
        title:SetWidth(width - X - CPAD - rightW)
        local th = Measure(text, width - X - CPAD - rightW)
        local h = CPAD + 17 + 7 + th + CPAD
        local bh = CPAD * 2 + #buttons * 30 - 6
        return math.max(h, bh, 30 + CPAD * 2)
    end
    return c
end

local function CommandsCard(parent)
    local c = Card(parent)
    local rows = {}
    for i, cmd in ipairs(COMMANDS) do
        local r = CreateFrame("Frame", nil, c)
        if i % 2 == 0 then
            local z = W:Tex(r, "BACKGROUND")
            z:SetAllPoints()
            z:SetVertexColor(1, 1, 1, 0.025)
        end
        local k = ColorText(r, 12, Accent)
        k:SetPoint("LEFT", CPAD, 0)
        k:SetText(cmd[1])
        local d = W:Text(r, 12, "textDim")
        d:SetPoint("LEFT", CPAD + 210, 0)
        d:SetPoint("RIGHT", -CPAD, 0)
        d:SetText(cmd[2])
        O:RegisterRow(cmd[1], "Slash commands", r)
        rows[i] = r
    end
    function c:Layout()
        local y = -6
        for _, r in ipairs(rows) do
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 1, y)
            r:SetPoint("TOPRIGHT", -1, y)
            r:SetHeight(26)
            y = y - 26
        end
        return -y + 6
    end
    return c
end

local function BuildTour(content, width)
    local st = Stack(content, width)
    local refresh = {}
    st:Add(TextBlock(content, "New to GravityUI? These steps take you through the most important places - "
        .. "each button jumps straight to the right page."), GAP)
    for i, step in ipairs(STEPS) do
        st:Add(StepCard(content, i, step, refresh), 10)
    end
    st:Add(Heading(content, "Slash commands"), 10)
    st:Add(CommandsCard(content), GAP)
    for _, fn in ipairs(refresh) do fn() end
    st:Reflow()
    return PageLayout(st, refresh)
end

-------------------------------------------------------------------------------
-- Features
-------------------------------------------------------------------------------
-- on/off pill: click toggles the module (same as the sidebar power button)
local function StatusSwitch(parent, moduleName)
    local s = CreateFrame("Button", nil, parent)
    s:SetSize(50, 18)
    local bg = s:CreateTexture(nil, "ARTWORK")
    bg:SetTexture(GUI.Media.tex.pill)
    bg:SetAllPoints()
    local dot = s:CreateTexture(nil, "OVERLAY")
    dot:SetTexture(GUI.Media.tex.circle)
    dot:SetSize(6, 6)
    dot:SetPoint("LEFT", 9, 0)
    local fs = W:Translatable(s:CreateFontString(nil, "OVERLAY"))
    fs:SetPoint("LEFT", dot, "RIGHT", 5, 0)
    function s:Refresh()
        local m = GUI:GetModule(moduleName)
        local on = m and m:IsEnabledInProfile()
        T:ApplyFont(fs, 10)
        if m and not m:IsSupported() then
            bg:SetVertexColor(1, 1, 1, 0.04)
            dot:SetVertexColor(0.3, 0.3, 0.32, 1)
            fs:SetTextColor(T:Color("textDim"))
            fs:SetText("N/A")
        elseif on then
            local r, g, b = T:Accent()
            bg:SetVertexColor(r, g, b, 0.20)
            dot:SetVertexColor(r, g, b, 1)
            fs:SetTextColor(r, g, b)
            fs:SetText("ON")
        else
            bg:SetVertexColor(1, 1, 1, 0.07)
            dot:SetVertexColor(0.45, 0.46, 0.5, 1)
            fs:SetTextColor(T:Color("textDim"))
            fs:SetText("OFF")
        end
    end
    T:Bind(s, function(self) self:Refresh() end, "style")
    s:SetScript("OnClick", function(self)
        local m = GUI:GetModule(moduleName)
        if not m or not m:IsSupported() then return end
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        GUI:SetModuleEnabled(moduleName, not m:IsEnabledInProfile())
        self:Refresh()
        O:UpdateNavState()
    end)
    s:SetScript("OnEnter", function(self)
        local m = GUI:GetModule(moduleName)
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(GUI:Tr(m and m.info and m.info.label or moduleName), 1, 1, 1)
        if m and not m:IsSupported() then
            GameTooltip:AddLine(GUI:Tr(GUI.UNSUPPORTED_TEXT), 0.6, 0.6, 0.62)
        else
            GameTooltip:AddLine(GUI:Tr((m and m:IsEnabledInProfile()) and "Enabled - click to disable" or "Disabled - click to enable"), 0.75, 0.77, 0.8)
        end
        GameTooltip:Show()
    end)
    s:SetScript("OnLeave", GameTooltip_Hide)
    return s
end

local function FeatureTile(parent, page)
    local b = CreateFrame("Button", nil, parent)
    GUI:CreateBackdrop(b)
    local hover = W:Tex(b, "BACKGROUND", 1)
    hover:SetPoint("TOPLEFT", 1, -1)
    hover:SetPoint("BOTTOMRIGHT", -1, 1)
    hover:Hide()
    T:Bind(b, function(f, th)
        local r, g, bl = th:Color("panel")
        GUI:SetBackdropColor(f, r, g, bl, 0.72)
        GUI:SetBorderColor(f, th:Color("border"))
        local ar, ag, ab = th:Accent()
        hover:SetVertexColor(ar, ag, ab, 0.07)
    end, "style")
    W:AddHover(b, function() hover:Show() end, function() hover:Hide() end)

    local name = W:Text(b, 13)
    name:SetPoint("TOPLEFT", 12, -12)
    name:SetPoint("RIGHT", page.module and -68 or -12, 0)
    name:SetText(page.label)
    local desc = Para(b, 11, "textDim")
    desc:SetPoint("TOPLEFT", 12, -34)
    if desc.SetMaxLines then desc:SetMaxLines(3) end
    desc:SetText(page.desc or "")
    local status
    if page.module then
        status = StatusSwitch(b, page.module)
        status:SetPoint("TOPRIGHT", -10, -10)
    end
    b:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
        O:Select(page.key)
    end)
    function b:Layout(w)
        self:SetSize(w, TILE_H)
        desc:SetWidth(w - 24)
    end
    function b:Refresh()
        if status then status:Refresh() end
    end
    return b
end

local function TileGrid(parent, pages, refresh)
    local g = CreateFrame("Frame", nil, parent)
    local tiles = {}
    for _, p in ipairs(pages) do tiles[#tiles + 1] = FeatureTile(g, p) end
    refresh[#refresh + 1] = function()
        for _, t in ipairs(tiles) do t:Refresh() end
    end
    function g:Layout(width)
        local cols = width >= 640 and 3 or 2
        local tw = math.floor((width - (cols - 1) * TILE_GAP) / cols)
        for i, t in ipairs(tiles) do
            local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
            t:Layout(tw)
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", col * (tw + TILE_GAP), -row * (TILE_H + TILE_GAP))
        end
        local rows = math.ceil(#tiles / cols)
        return rows * TILE_H + math.max(0, rows - 1) * TILE_GAP
    end
    return g
end

local function BuildFeatures(content, width)
    local st = Stack(content, width)
    local refresh = {}
    local summary = st:Add(TextBlock(content, ""), 16)
    refresh[#refresh + 1] = function()
        local on, all = ModuleCounts()
        summary.fs:SetText(("%s of %d modules are enabled in this profile. Click a tile to open its settings - "
            .. "the ON / OFF switch turns a module on or off."):format(T:AccentText(on), all))
    end
    for _, entry in ipairs(O:GetGroups()) do
        st:Add(Heading(content, entry.group), 10)
        st:Add(TileGrid(content, entry.pages, refresh), 18)
    end
    for _, fn in ipairs(refresh) do fn() end
    st:Reflow()
    return PageLayout(st, refresh)
end

-------------------------------------------------------------------------------
-- Page
-------------------------------------------------------------------------------
O:RegisterPage({
    key = "info", label = "Info", group = "General", order = 0, quick = true, pinTop = true,
    noScopedSearch = true,   -- title-bar search: "All" only (no settings of its own)
    desc = "What GravityUI is, what changed, how to get started - and every module at a glance.",
    keywords = "info about version changelog patch notes what's new news getting started tour guide help "
        .. "slash commands discord features modules overview",
    -- sidebar badge: until the page was opened after a version change
    -- (stays visible during that first visit)
    badge = function()
        return (Info:IsNew() or Info.freshVisit) and "NEW" or nil
    end,
    onEnter = function()
        if Info:IsNew() then
            Info.freshVisit = true
            Info.updatedFrom = GUI.db.global.infoSeenVersion
            Info:MarkSeen()
        end
    end,
    onLeave = function()
        Info.freshVisit = nil
    end,
    tabs = {
        { key = "overview",   label = "Overview",        build = BuildOverview },
        { key = "patchnotes", label = "Patch Notes",     build = BuildPatchNotes },
        { key = "tour",       label = "Getting Started", build = BuildTour },
        { key = "features",   label = "Features",        build = BuildFeatures },
    },
})

-- keep the open Info page live (accent in texts, module states)
local function RefreshIfShown()
    if O.frame and O.frame:IsShown() and O.current and O.current.key == "info" then
        O:RefreshCurrent()
    end
end
GUI:On("THEME_CHANGED", Info, RefreshIfShown)
GUI:On("MODULE_ENABLED", Info, RefreshIfShown)
GUI:On("MODULE_DISABLED", Info, RefreshIfShown)
