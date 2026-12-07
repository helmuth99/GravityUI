-------------------------------------------------------------------------------
-- GravityUI - Welcome / first-start import window
--
-- Shown once (see Core/Migration.lua). Users of the previous GravityUI
-- version get the import offer; everyone else a short welcome.
-- /gui migrate re-opens it (testing).
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local T = GUI.Theme
local M = GUI.Migration

local Welcome = {}
GUI.Welcome = Welcome

local WIDTH = 640
local TITLE_H = 52
local PAD = 22
local GAP = 10
local FOOTER_H = 28 + PAD * 2
local INNER = WIDTH - PAD * 2

local FEATURES = {
    { "Built for Midnight",       "Light, fast and safe with the new combat rules." },
    { "One addon for your UI",    "Unit frames, action bars and cooldowns built in." },
    { "Edit Mode for everything", "Drag, snap and anchor - pixel-exact offsets." },
    { "Cooldown Manager",         "Icon groups, aura timers and class resources." },
    { "Global theme & scale",     "Fonts, colors and UI scale for every module." },
    { "Profiles & sharing",       "Per character, shareable per module." },
}

local state = { profile = nil, source = nil }
local win
local pages = {}
local WIN_NAME = "GravityUI_Welcome"
local imported = false   -- import finished: hiding the window must not mark "skipped"

-------------------------------------------------------------------------------
-- Building blocks
-------------------------------------------------------------------------------
-- wrapped text with line spacing (W:Text applies the theme font before SetText)
local function Para(parent, text, size, colorKey, width)
    local fs = W:Text(parent, size, colorKey)
    fs:SetWordWrap(true)
    fs:SetNonSpaceWrap(false)
    fs:SetSpacing(2)
    fs:SetJustifyV("TOP")
    fs:SetWidth(width)
    fs:SetText(text)
    return fs
end

local function TextHeight(fs)
    return math.ceil(fs:GetStringHeight() or 12)
end

local function Card(parent, width, height)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(width, height)
    GUI:Style(c, "panel")
    return c
end

-- accent icon: soft ring + solid center
local function Dot(parent, size)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    local ring = f:CreateTexture(nil, "ARTWORK")
    ring:SetTexture(GUI.Media.tex.circle)
    ring:SetAllPoints()
    local core = f:CreateTexture(nil, "OVERLAY")
    core:SetTexture(GUI.Media.tex.circle)
    local inner = math.max(4, math.floor(size * 0.36))
    core:SetSize(inner, inner)
    core:SetPoint("CENTER")
    T:Bind(f, function(_, th)
        local r, g, b = th:Accent()
        ring:SetVertexColor(r, g, b, 0.18)
        core:SetVertexColor(r, g, b, 1)
    end, "accent")
    return f
end

-- bullet with hanging indent: wrapped lines align under the first word
local function Bullet(parent, text, width)
    local f = CreateFrame("Frame", nil, parent)
    local dot = f:CreateTexture(nil, "ARTWORK")
    dot:SetTexture(GUI.Media.tex.circle)
    dot:SetSize(6, 6)
    dot:SetPoint("TOPLEFT", 2, -5)
    T:Bind(dot, function(d, th) d:SetVertexColor(th:Accent()) end, "accent")
    local fs = Para(f, text, 12, "text", width - 16)
    fs:SetPoint("TOPLEFT", 16, 0)
    f:SetSize(width, TextHeight(fs))
    return f
end

-- page: content stacked from the top, footer (separator + buttons) at the bottom
local function NewPage()
    local p = CreateFrame("Frame", nil, win)
    p:SetPoint("TOPLEFT", 0, -TITLE_H)
    p:SetPoint("BOTTOMRIGHT")
    p:Hide()
    p.y = -PAD

    function p:Place(frame, height, gap)
        frame:SetPoint("TOPLEFT", PAD, self.y)
        self.y = self.y - height - (gap or GAP)
        return frame
    end

    function p:Hero(title, sub)
        local t = W:Text(self, 20)
        t:SetText(title)
        self:Place(t, 24, sub and 4 or 14)
        if sub then
            local s = W:Text(self, 12, "textDim")
            s:SetText(sub)
            self:Place(s, 14, 16)
        end
    end

    -- list: { { text, onClick, variant, width }, ... } right-aligned
    function p:Footer(list)
        local sep = W:Tex(self, "ARTWORK")
        sep:SetHeight(1)
        sep:SetPoint("BOTTOMLEFT", PAD, FOOTER_H - PAD + 6)
        sep:SetPoint("BOTTOMRIGHT", -PAD, FOOTER_H - PAD + 6)
        sep:SetVertexColor(1, 1, 1, 0.07)
        local prev
        for i = #list, 1, -1 do
            local b = list[i]
            local btn = W:Button(self, b[1], b[4] or 150, 28, b[2], b[3])
            if prev then
                btn:SetPoint("RIGHT", prev, "LEFT", -10, 0)
            else
                btn:SetPoint("BOTTOMRIGHT", -PAD, PAD)
            end
            prev = btn
        end
    end

    -- window height that fits this page
    function p:Height()
        return TITLE_H + (-self.y) - GAP + 6 + FOOTER_H
    end
    return p
end

local function ShowPage(key)
    for k, p in pairs(pages) do p:SetShown(k == key) end
    local p = pages[key]
    if p and win then win:SetHeight(math.floor(p:Height() + 0.5)) end
end

-------------------------------------------------------------------------------
-- What's new: feature cards (2 columns)
-------------------------------------------------------------------------------
local CARD_H = 60

local function FeatureGrid(p)
    local colW = math.floor((INNER - GAP) / 2)
    local rows = math.ceil(#FEATURES / 2)
    local grid = CreateFrame("Frame", nil, p)
    grid:SetSize(INNER, rows * CARD_H + (rows - 1) * GAP)
    for i, f in ipairs(FEATURES) do
        local col = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        local c = Card(grid, colW, CARD_H)
        c:SetPoint("TOPLEFT", col * (colW + GAP), -row * (CARD_H + GAP))
        local icon = Dot(c, 26)
        icon:SetPoint("LEFT", 14, 0)
        local title = W:Text(c, 13)
        title:SetText(f[1])
        title:SetPoint("TOPLEFT", c, "TOPLEFT", 14 + 26 + 12, -13)
        local desc = Para(c, f[2], 11, "textDim", colW - (14 + 26 + 12) - 12)
        desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
    end
    p:Place(grid, grid:GetHeight(), 16)
end

-------------------------------------------------------------------------------
-- Pages
-------------------------------------------------------------------------------
local function ProfileItems()
    local out = {}
    if state.source == "eui" then
        local active = M:EUIActiveProfile()
        for _, name in ipairs(M:EUIProfiles()) do
            out[#out + 1] = { value = name, text = (name == active) and (name .. "  (active)") or name }
        end
        return out
    end
    local mine = M:V1ProfileOf(GUI.charKey)
    for _, name in ipairs(M:V1Profiles()) do
        out[#out + 1] = { value = name, text = (name == mine) and (name .. "  (this character)") or name }
    end
    out[#out + 1] = { value = M.ALL, text = "All profiles (one profile each, keeps character assignments)" }
    return out
end

local function BuildSummary(result)
    if pages.summary then pages.summary:Hide() end
    local p = NewPage()
    pages.summary = p
    p:Hero("Import complete", "Your settings were converted into GravityUI.")

    local lines = {}
    local names = {}
    for _, e in ipairs(result.profiles or {}) do names[#names + 1] = "|cffffffff" .. e.to .. "|r" end
    if #names > 0 then
        lines[#lines + 1] = (#names == 1 and "Created profile: " or "Created profiles: ") .. table.concat(names, ", ")
        lines[#lines + 1] = "Active profile for this character: |cffffffff" .. tostring(result.active) .. "|r"
        if #names > 1 then lines[#lines + 1] = "Every character uses the imported copy of the profile it had before." end
    end
    if result.source == "eui" and #names > 0 then
        lines[#lines + 1] = "Characters on the default profile use the imported profile as well."
    end
    lines[#lines + 1] = "Your previous settings were not changed."
    if result.disabled and #result.disabled > 0 then
        lines[#lines + 1] = "Replaced modules of other UI addons were turned off (you can re-enable them in the AddOn list)."
    end
    if result.errors and #result.errors > 0 then
        lines[#lines + 1] = ("%d setting group(s) could not be imported and use the defaults."):format(#result.errors)
    end

    local cardPad = 16
    local card = Card(p, INNER, 10)
    local y = -cardPad
    for _, text in ipairs(lines) do
        local b = Bullet(card, text, INNER - cardPad * 2)
        b:SetPoint("TOPLEFT", cardPad, y)
        y = y - b:GetHeight() - 8
    end
    card:SetHeight(-y - 8 + cardPad)
    p:Place(card, card:GetHeight(), 14)

    local note = Para(p, "A reload is required to apply everything. Fine-tune positions any time in Edit Mode ("
        .. T:AccentText(GUI.slash .. " edit") .. ").", 12, "textDim", INNER)
    p:Place(note, TextHeight(note), GAP)
    p:Footer({ { RELOADUI or "Reload UI", function() ReloadUI() end, "primary", 170 } })
    return p
end

local function DoImport()
    local ok, result = pcall(M.Import, M, { profile = state.profile })
    if not ok then
        geterrorhandler()(result)
        GUI:Print("|cffff5555Import failed:|r", tostring(result))
        return
    end
    for _, e in ipairs(result.errors or {}) do GUI:Debug("import:", e) end
    if not result.profiles or #result.profiles == 0 then
        GUI:Print("|cffff5555Import failed:|r", result.errors and result.errors[1] or "unknown error")
        return
    end
    win.close:Hide()   -- the only way on is the reload
    imported = true
    -- no Esc either on the summary
    for i = #UISpecialFrames, 1, -1 do
        if UISpecialFrames[i] == WIN_NAME then table.remove(UISpecialFrames, i) end
    end
    BuildSummary(result)
    ShowPage("summary")
end

local function ImportCard(p)
    local cardPad = 16
    local width = INNER - cardPad * 2
    local card = Card(p, INNER, 10)
    local title = W:Text(card, 14)
    local desc
    local list
    if state.source == "eui" then
        title:SetText("Import settings from your current UI")
        desc = Para(card, "Settings of your current UI addons were found - action bars, unit frames, cooldowns, "
            .. "nameplates, positions and more. They are imported into a new profile and the modules GravityUI "
            .. "replaces are turned off. Their own settings stay untouched.", 12, "textDim", width)
        list = M:EUIProfiles()
    else
        title:SetText("Import settings from the previous GravityUI version")
        desc = Para(card, "Your settings of the previous version were found. They are imported into a new profile - "
            .. "your previous settings stay untouched.", 12, "textDim", width)
        list = M:V1Profiles()
    end
    title:SetPoint("TOPLEFT", cardPad, -cardPad)
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    local h = cardPad + 16 + 8 + TextHeight(desc)
    state.profile = list[1]
    if #list > 1 then
        local dd = W:Dropdown(card, "Profile to import", width, ProfileItems,
            function() return state.profile end,
            function(v) state.profile = v end)
        dd:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -12)
        h = h + 12 + 44
    end
    card:SetHeight(h + cardPad)
    p:Place(card, card:GetHeight(), GAP)
end

local function BuildWelcome(source)
    state.source = source
    local p = NewPage()
    p:Hero("Welcome to GravityUI", "What's new - the complete interface, rebuilt.")
    FeatureGrid(p)
    if source then
        ImportCard(p)
        p:Footer({
            { "Start fresh", function() M:MarkDone(false) win:Hide() end, nil, 140 },
            { "Import settings", DoImport, "primary", 170 },
        })
    else
        local hint = Para(p, "Open the options any time with " .. T:AccentText(GUI.slash)
            .. " or the addon menu next to the minimap.", 12, "textDim", INNER)
        p:Place(hint, TextHeight(hint), GAP)
        p:Footer({ { "Get started", function() M:MarkDone(false) win:Hide() end, "primary", 170 } })
    end
    return p
end

-------------------------------------------------------------------------------
-- Window (title bar like the options window)
-------------------------------------------------------------------------------
local function Build()
    win = W:Window(WIN_NAME, WIDTH, 560)
    -- closing with X / Esc counts as "Start fresh": nothing is changed and
    -- the popup does not come back (no X / Esc on the post-import summary)
    win:HookScript("OnHide", function()
        if not imported then M:MarkDone(false) end
    end)
    win:SetFrameStrata("DIALOG")
    win.titleBar:SetHeight(TITLE_H)
    local logo = win.titleBar:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(GUI.Media.tex.logoS)
    logo:SetSize(32, 32)
    logo:SetPoint("LEFT", 14, 0)
    local word = win.titleBar:CreateTexture(nil, "ARTWORK")
    word:SetTexture(GUI.Media.tex.wordmark)
    word:SetTexCoord(0.28, 0.955, 0.33, 0.68)
    word:SetSize(162, 21)
    word:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    local ver = W:Text(win.titleBar, 10, "textDim")
    ver:SetText(GUI.version)
    ver:SetPoint("LEFT", word, "RIGHT", 8, -5)
end

function Welcome:Show(force)
    if not force and M:IsDone() then return end
    if not win then Build() end
    for k, p in pairs(pages) do
        p:Hide()
        pages[k] = nil
    end
    win.close:Show()
    imported = false
    if not tContains(UISpecialFrames, WIN_NAME) then tinsert(UISpecialFrames, WIN_NAME) end
    pages.welcome = BuildWelcome(M:ImportSource())
    ShowPage("welcome")
    win:Show()
end

function Welcome:Hide()
    if win then win:Hide() end
end
