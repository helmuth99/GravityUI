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

-- first-start state: the setup has its own flag (global.setupDone); the
-- migration flag is set too while the migration still exists
local function SetupDone()
    local g = GUI.sv and GUI.sv.global
    return g and g.setupDone == true
end
local function Done()
    local g = GUI.sv and GUI.sv.global
    if g then g.setupDone = true end
    if M and M.MarkDone then M:MarkDone(false) end
end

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
            -- wrapped: long subtitles must not run out of the window
            local s = Para(self, sub, 12, "textDim", INNER)
            self:Place(s, math.max(14, TextHeight(s)), 16)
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
            { "Start fresh", function() Done() win:Hide() end, nil, 140 },
            { "Import settings", DoImport, "primary", 170 },
        })
    else
        local hint = Para(p, "A short setup follows: UI scale, accent color, how you want to start and which modules "
            .. "you use. Everything can be changed later in " .. T:AccentText(GUI.slash) .. ".", 12, "textDim", INNER)
        p:Place(hint, TextHeight(hint), GAP)
        p:Footer({
            { "Skip setup", function() Done() win:Hide() end, nil, 130 },
            { "Set up GravityUI", function() Welcome:StartSetup() end, "primary", 170 },
        })
    end
    return p
end

-------------------------------------------------------------------------------
-- Setup wizard (new installs): UI scale -> accent color -> start (GravityUI
-- Standard / community profile / plain defaults) -> modules -> reload.
-- Scale and accent apply live; the start and the modules are applied at the
-- end, then the UI reloads.
-------------------------------------------------------------------------------
local setup = {}   -- { scale, accent = {r,g,b}, classAccent, start, modules = { [name] = bool } }

-- selectable card: accent border while selected. The height grows with the
-- text (height = minimum); opts.thumb = image path shown on the left
-- (opts.aspect = width / height, default 2)
local function OptionCard(parent, width, height, title, desc, isSelected, onClick, opts)
    opts = opts or {}
    local c = CreateFrame("Button", nil, parent)
    GUI:Style(c, "panel")
    local left, thumbH = 14, 0
    if opts.thumb then
        thumbH = 54
        local tw = math.floor(thumbH * (opts.aspect or 2) + 0.5)
        local holder = CreateFrame("Frame", nil, c)
        holder:SetSize(tw, thumbH)
        holder:SetPoint("TOPLEFT", 10, -10)
        GUI:CreateBackdrop(holder)
        GUI:SetBorderColor(holder, 0, 0, 0, 1)
        local img = holder:CreateTexture(nil, "ARTWORK")
        img:SetPoint("TOPLEFT", 1, -1)
        img:SetPoint("BOTTOMRIGHT", -1, 1)
        img:SetTexture(opts.thumb)
        left = 10 + tw + 12
    end
    local t = W:Text(c, 14)
    t:SetText(title)
    t:SetPoint("TOPLEFT", left, -12)
    local d = Para(c, desc, 11, "textDim", width - left - 14)
    d:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -6)
    local textH = 12 + 16 + 6 + TextHeight(d) + 12
    c:SetSize(width, math.max(height or 0, textH, thumbH + 20))
    function c:Refresh()
        if isSelected() then
            GUI:SetBorderColor(c, T:Accent())
            t:SetTextColor(T:Accent())
        else
            GUI:SetBorderColor(c, T:Color("border"))
            t:SetTextColor(T:Color("text"))
        end
    end
    c:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        onClick()
    end)
    c:SetScript("OnEnter", function() if not isSelected() then GUI:SetBorderColor(c, T:Accent()) end end)
    c:SetScript("OnLeave", function() c:Refresh() end)
    c:Refresh()
    return c
end

local function RefreshAll(list)
    for _, c in ipairs(list) do c:Refresh() end
end

local function StepHero(p, step, title, sub)
    p:Hero(("%s  |cff808080%d / 4|r"):format(title, step), sub)
end

-- 1) UI scale ----------------------------------------------------------------
local SCALE_CHOICES = {
    { key = "gravity", title = "GravityUI layout (0.64)  - recommended",
      desc = "Everything sits exactly where GravityUI Standard and the community profiles place it, on every 16:9 resolution. Larger and easy to read." },
    { key = "pixel", title = "Razor-sharp (Auto)",
      desc = "Razor-sharp 1px borders, picked for your screen. Elements of the shipped layouts may sit a little closer together or further apart." },
    { key = "presets", title = "Razor-sharp for a resolution",
      desc = "A fixed razor-sharp scale for 1080p, 1440p or 4K:" },
    { key = "off", title = "Keep the game's UI scale",
      desc = "GravityUI does not touch the scale (Blizzard's setting in the game options)." },
}

local function ApplyScaleChoice(key)
    local S, db = GUI.Scale, GUI.db and GUI.db.global.uiscale
    if not (S and db) then return end
    if key == "gravity" then
        db.mode, db.scale = "custom", 0.64
    elseif key == "pixel" then
        db.mode = "pixel"
    elseif key == "off" then
        db.mode = "off"
    else
        -- a resolution preset (Core\Scale.lua S.PRESETS)
        for _, pr in ipairs(S.PRESETS or {}) do
            if pr.key == key then db.mode, db.scale = "custom", pr.scale end
        end
    end
    setup.scale = key
    if not InCombatLockdown() and S.Apply then pcall(S.Apply, S) end
end

local function CurrentScaleChoice()
    if setup.scale then return setup.scale end
    local S = GUI.Scale
    local mode = S and S:GetMode() or "off"
    if mode == "pixel" then return "pixel" end
    if mode == "custom" then
        local sc = S:GetCustomScale() or 0
        for _, pr in ipairs(S.PRESETS or {}) do
            if math.abs(sc - pr.scale) < 0.001 then return pr.key end
        end
        return "gravity"
    end
    return "off"
end

local RES_PRESETS = { "1080p", "1440p", "4k" }
local function IsResPreset(key)
    for _, k in ipairs(RES_PRESETS) do if k == key then return true end end
    return false
end

local function BuildScalePage()
    local p = NewPage()
    StepHero(p, 1, "UI scale", "How big GravityUI is drawn. Applies right away - change it later under Global Settings > UI Scale.")
    local cards = {}
    for _, ch in ipairs(SCALE_CHOICES) do
        local c
        if ch.key == "presets" then
            c = OptionCard(p, INNER, 64, ch.title, ch.desc,
                function() return IsResPreset(CurrentScaleChoice()) end, function() end)
            local prev
            local btns = {}
            for _, key in ipairs(RES_PRESETS) do
                local label = key == "4k" and "4K" or key
                local b = W:Button(c, label, 72, 22, function()
                    ApplyScaleChoice(key)
                    RefreshAll(cards)
                end)
                if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -12 - 2 * 78, 10) end
                prev = b
                btns[#btns + 1] = { b = b, key = key }
            end
            local base = c.Refresh
            function c:Refresh()
                base(self)
                local cur = CurrentScaleChoice()
                for _, e in ipairs(btns) do
                    if e.key == cur then e.b.text:SetTextColor(T:Accent()) else e.b.text:SetTextColor(T:Color("text")) end
                end
            end
            c:Refresh()
        else
            c = OptionCard(p, INNER, 64, ch.title, ch.desc,
                function() return CurrentScaleChoice() == ch.key end,
                function() ApplyScaleChoice(ch.key) RefreshAll(cards) end)
        end
        cards[#cards + 1] = c
        p:Place(c, c:GetHeight(), GAP)
    end
    local w, h = GetPhysicalScreenSize()
    local info = Para(p, ("Your screen: %d x %d."):format(w or 0, h or 0), 11, "textDim", INNER)
    p:Place(info, TextHeight(info), GAP)
    p:Footer({
        { "Back", function() ShowPage("welcome") end, nil, 110 },
        { "Next", function()
            if not setup.scale then ApplyScaleChoice(CurrentScaleChoice()) end
            ShowPage("accent")
        end, "primary", 150 },
    })
    return p
end

-- 2) accent color --------------------------------------------------------------
local ACCENTS = {
    { "Blue",   0.000, 0.643, 1.000 }, { "Cyan",   0.180, 0.850, 0.900 }, { "Green",  0.300, 0.850, 0.400 },
    { "Purple", 0.640, 0.400, 1.000 }, { "Pink",   1.000, 0.400, 0.750 }, { "Red",    1.000, 0.300, 0.300 },
    { "Orange", 1.000, 0.560, 0.150 }, { "Gold",   1.000, 0.820, 0.250 },
}

local function ThemeDB() return GUI.db and GUI.db.profile.theme end

local function SetAccent(r, g, b, class)
    local th = ThemeDB()
    if not th then return end
    setup.classAccent = class and true or false
    th.useClassAccent = setup.classAccent
    if r then
        th.accent = { r, g, b }
        setup.accent = { r, g, b }
    end
    T:Changed()
end

local function BuildAccentPage()
    local p = NewPage()
    StepHero(p, 2, "Accent color", "The color of highlights, borders and titles everywhere. Applies right away.")
    local SW, SG = 52, 10
    local row = CreateFrame("Frame", nil, p)
    row:SetSize(INNER, SW)
    local swatches = {}
    for i, a in ipairs(ACCENTS) do
        local b = CreateFrame("Button", nil, row)
        b:SetSize(SW, SW)
        b:SetPoint("LEFT", (i - 1) * (SW + SG), 0)
        GUI:CreateBackdrop(b)
        GUI:SetBackdropColor(b, a[2], a[3], a[4], 1)
        function b:Refresh()
            local th = ThemeDB()
            local c = th and th.accent
            local on = th and not th.useClassAccent and c and math.abs(c[1] - a[2]) < 0.01
                and math.abs(c[2] - a[3]) < 0.01 and math.abs(c[3] - a[4]) < 0.01
            GUI:SetBorderColor(b, on and 1 or 0, on and 1 or 0, on and 1 or 0, 1)
        end
        b:SetScript("OnClick", function()
            SetAccent(a[2], a[3], a[4], false)
            for _, s in ipairs(swatches) do s:Refresh() end
        end)
        b:SetScript("OnEnter", function(self)
            if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(GUI:Tr(a[1]))
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        swatches[#swatches + 1] = b
        b:Refresh()
    end
    p:Place(row, SW, 16)
    local class = W:Toggle(p, "Use my class color", function() local th = ThemeDB() return th and th.useClassAccent end,
        function(v)
            SetAccent(nil, nil, nil, v)
            for _, s in ipairs(swatches) do s:Refresh() end
        end, "The accent follows the class of the character you play.")
    p:Place(class, W.CONTROL_H, GAP)
    local custom = W:ColorSwatch(p, "Own color", function()
        local th = ThemeDB()
        local c = th and th.accent or { 0, 0.643, 1 }
        return c[1], c[2], c[3]
    end, function(r, g, b)
        SetAccent(r, g, b, false)
        for _, s in ipairs(swatches) do s:Refresh() end
        if class.Refresh then class:Refresh() end
    end)
    p:Place(custom, W.CONTROL_H, GAP)
    p:Footer({
        { "Back", function() ShowPage("scale") end, nil, 110 },
        { "Next", function() ShowPage("start") end, "primary", 150 },
    })
    return p
end

-- 3) start -------------------------------------------------------------------
local payloadCache = {}
local function StartPayload(start)
    if payloadCache[start] ~= nil then return payloadCache[start] or nil end
    local P = GUI.Profiles
    local payload
    if start == "standard" then
        payload = P and P:StandardPayload()
    elseif start and start ~= "defaults" and P and P.community[start] then
        local str = P.community[start].string
        payload = type(str) == "string" and GUI:DecodeString(str) or nil
        if type(payload) ~= "table" or payload.kind ~= "profile" then payload = nil end
    end
    payloadCache[start] = payload or false
    return payload
end

-- module on / off as recommended by the chosen start (its own choice, else
-- the module's default)
local function RecommendedModules(start)
    local payload = StartPayload(start)
    local mods = payload and type(payload.data.modules) == "table" and payload.data.modules or {}
    local out = {}
    for _, m in GUI:IterateModules() do
        if m:IsSupported() and m.info.label then
            local v = mods[m.name]
            if v == nil then v = m.info.enabledByDefault ~= false end
            out[m.name] = v and true or false
        end
    end
    return out
end

local function BuildStartPage()
    local P = GUI.Profiles
    local p = NewPage()
    StepHero(p, 3, "How do you want to start?", "Your choice decides which modules are recommended in the next step.")
    local cards = {}
    local hasStd = P and P.HasStandard and P:HasStandard()
    setup.start = setup.start or (hasStd and "standard" or "defaults")
    local function Pick(key)
        if setup.start ~= key then setup.modules = nil end
        setup.start = key
        RefreshAll(cards)
    end
    local function Add(key, title, desc, h, opts)
        local c = OptionCard(p, INNER, h or 58, title, desc, function() return setup.start == key end, function() Pick(key) end, opts)
        cards[#cards + 1] = c
        p:Place(c, c:GetHeight(), GAP)
    end
    if hasStd then
        Add("standard", "Fresh start - GravityUI Standard  (recommended)",
            "The complete GravityUI setup: layout, looks and modules as we ship them.")
    end
    Add("defaults", "Plain defaults", "Every module with its basic settings - for building your UI from scratch.", 52)
    local list = P and P:GetCommunityProfiles() or {}
    local any = false
    for _, def in ipairs(list) do
        if P:IsCommunityAvailable(def) then
            if not any then
                local h = W:Text(p, 12, "textDim")
                h:SetText("Community profiles")
                p:Place(h, 14, 6)
                any = true
            end
            Add(def.key, def.name .. (def.author and ("  |cff808080by " .. def.author .. "|r") or ""),
                def.short or def.desc or "", 52, { thumb = def.thumbPath, aspect = def.imageAspect })
        end
    end
    p:Footer({
        { "Back", function() ShowPage("accent") end, nil, 110 },
        { "Next", function()
            setup.modules = setup.modules or RecommendedModules(setup.start)
            pages.modules = Welcome:BuildModulesPage()
            ShowPage("modules")
        end, "primary", 150 },
    })
    return p
end

-- 4) modules -------------------------------------------------------------------
local MOD_ROW, MOD_LIST_H = 26, 330

function Welcome:BuildModulesPage()
    if pages.modules then pages.modules:Hide() end
    setup.modules = setup.modules or RecommendedModules(setup.start)
    local p = NewPage()
    StepHero(p, 4, "Modules", "Recommended for your start is switched on. Turn off what you don't want - everything can be switched later in " .. GUI.slash .. ".")
    local O = GUI.Options
    local CAT = O and O.CATEGORY or {}
    local ORDER = { "Frames & Bars", "Combat & Cooldowns", "Group & Mythic+", "Interface", "Utilities", "Other" }
    local groups = {}
    for _, m in GUI:IterateModules() do
        if setup.modules[m.name] ~= nil then
            local g = CAT[m.key] or "Other"
            groups[g] = groups[g] or {}
            table.insert(groups[g], m)
        end
    end
    local sf, child = W:ScrollArea(p, true)
    sf:SetSize(INNER, MOD_LIST_H)
    p:Place(sf, MOD_LIST_H, GAP)
    local colW = math.floor((INNER - 20 - GAP) / 2)
    child:SetWidth(INNER - 16)
    local y, toggles = 3, {}
    for _, g in ipairs(ORDER) do
        local list = groups[g]
        if list then
            local head = W:Text(child, 12)
            head:SetTextColor(T:Accent())
            head:SetText(g)
            head:SetPoint("TOPLEFT", 2, -y)
            local all = W:Button(child, "All on / off", 84, 18, function()
                local anyOff = false
                for _, m in ipairs(list) do if not setup.modules[m.name] then anyOff = true end end
                for _, m in ipairs(list) do setup.modules[m.name] = anyOff end
                for _, t in ipairs(toggles) do t:Refresh() end
            end)
            -- next to the category name, a faint line fills the rest of the row
            all:SetPoint("LEFT", head, "RIGHT", 12, 0)
            local line = W:Tex(child, "ARTWORK")
            line:SetHeight(1)
            line:SetPoint("LEFT", all, "RIGHT", 10, 0)
            line:SetPoint("RIGHT", child, "RIGHT", -6, 0)
            line:SetVertexColor(1, 1, 1, 0.07)
            y = y + 26
            for i, m in ipairs(list) do
                local col = (i - 1) % 2
                local t = W:Toggle(child, m.info.label, function() return setup.modules[m.name] end,
                    function(v) setup.modules[m.name] = v and true or false end, m.info.desc)
                t:SetPoint("TOPLEFT", 2 + col * (colW + GAP), -y)
                toggles[#toggles + 1] = t
                if col == 1 or i == #list then y = y + MOD_ROW end
            end
            y = y + 8
        end
    end
    child:SetHeight(y)
    p:Footer({
        { "Back", function() ShowPage("start") end, nil, 110 },
        { "Finish", function() Welcome:FinishSetup() end, "primary", 150 },
    })
    pages.modules = p
    return p
end

-- finish: start profile, accent, modules -> reload ---------------------------
function Welcome:FinishSetup()
    if InCombatLockdown() then
        GUI:Print("Finish the setup after combat.")
        return
    end
    local P = GUI.Profiles
    local th0 = ThemeDB()
    local accent = th0 and th0.accent and { th0.accent[1], th0.accent[2], th0.accent[3] }
    local classAccent = th0 and th0.useClassAccent
    local ok, err = true, nil
    if setup.start == "standard" then
        ok, err = P:ApplyStandard()
    elseif setup.start and setup.start ~= "defaults" then
        ok, err = P:ImportCommunityProfile(setup.start, { target = "current" })
    end
    if not ok then
        GUI:Print("|cffff5555Setup failed:|r", tostring(err))
        return
    end
    -- the profile is new now: put the picked accent and modules into it
    local prof = GUI.sv.profiles[GUI:GetProfileName()]
    if prof then
        prof.theme = prof.theme or {}
        if accent then prof.theme.accent = accent end
        prof.theme.useClassAccent = classAccent and true or false
        prof.modules = prof.modules or {}
        for name, on in pairs(setup.modules or {}) do prof.modules[name] = on end
    end
    Done()
    imported = true
    win.close:Hide()
    for i = #UISpecialFrames, 1, -1 do
        if UISpecialFrames[i] == WIN_NAME then table.remove(UISpecialFrames, i) end
    end
    if pages.done then pages.done:Hide() end
    local p = NewPage()
    p:Hero("All set", "GravityUI is ready - a reload applies everything.")
    local lines = {
        "Open the options any time with " .. T:AccentText(GUI.slash) .. ".",
        "Move anything in Edit Mode (" .. T:AccentText(GUI.slash .. " edit") .. ").",
        "Happy with your setup later? Profiles & Sharing > Starting Point saves it to come back to.",
    }
    for _, text in ipairs(lines) do
        local b = Bullet(p, text, INNER)
        p:Place(b, b:GetHeight(), 8)
    end
    p:Footer({ { RELOADUI or "Reload UI", function() ReloadUI() end, "primary", 170 } })
    pages.done = p
    ShowPage("done")
end

function Welcome:StartSetup()
    wipe(setup)
    wipe(payloadCache)
    for _, k in ipairs({ "scale", "accent", "start", "modules", "done" }) do
        if pages[k] then pages[k]:Hide() pages[k] = nil end
    end
    pages.scale = BuildScalePage()
    pages.accent = BuildAccentPage()
    pages.start = BuildStartPage()
    ShowPage("scale")
end

-------------------------------------------------------------------------------
-- Window (title bar like the options window)
-------------------------------------------------------------------------------
local function Build()
    win = W:Window(WIN_NAME, WIDTH, 560)
    -- closing with X / Esc counts as "Start fresh": nothing is changed and
    -- the popup does not come back (no X / Esc on the post-import summary)
    win:HookScript("OnHide", function()
        if not imported then Done() end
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

-- GravityUI was used on this account before (settings, imports, more than
-- one profile, the options were opened): no first-start setup for them
local function HasExistingSetup()
    local sv = GUI.sv
    if type(sv) ~= "table" then return false end
    local g = sv.global or {}
    if g.lastOptionsPage or g.changelogSeen or g.lastSeenVersion then return true end
    if type(sv.profileMeta) == "table" and next(sv.profileMeta) then return true end
    if type(sv.profileBackups) == "table" and #sv.profileBackups > 0 then return true end
    local n = 0
    for name, data in pairs(sv.profiles or {}) do
        n = n + 1
        if n > 1 then return true end
        if type(data) == "table" then
            if type(data.movers) == "table" and next(data.movers) then return true end
            if type(data.modules) == "table" and next(data.modules) then return true end
        end
    end
    local keys = 0
    for _ in pairs(sv.profileKeys or {}) do keys = keys + 1 end
    return keys > 1
end
Welcome.HasExistingSetup = HasExistingSetup

function Welcome:Show(force)
    local source = M and M.ImportSource and M:ImportSource() or nil
    if not force and M and M:IsDone() then return end
    -- the plain welcome / setup only for new installs; import offers stay
    if not force and not source and HasExistingSetup() then
        Done()
        return
    end
    if not win then Build() end
    for k, p in pairs(pages) do
        p:Hide()
        pages[k] = nil
    end
    win.close:Show()
    imported = false
    if not tContains(UISpecialFrames, WIN_NAME) then tinsert(UISpecialFrames, WIN_NAME) end
    pages.welcome = BuildWelcome(source)
    ShowPage("welcome")
    win:Show()
end

-- /gui setup: the setup wizard on its own (any time; scale / accent apply
-- live, "Finish" replaces the active profile after a backup)
function Welcome:OpenSetup()
    if InCombatLockdown() then
        GUI:Print("The setup opens after combat.")
        GUI:RunOOC(function() Welcome:OpenSetup() end, "welcome-setup")
        return
    end
    if not win then Build() end
    for k, p in pairs(pages) do
        p:Hide()
        pages[k] = nil
    end
    win.close:Show()
    imported = false
    if not tContains(UISpecialFrames, WIN_NAME) then tinsert(UISpecialFrames, WIN_NAME) end
    pages.welcome = BuildWelcome(nil)
    win:Show()
    self:StartSetup()
end

-- first start without anything to import (independent of the migration,
-- which goes away later): new installs get the welcome + setup once
GUI:On("GUI_READY", Welcome, function()
    if SetupDone() then return end
    -- the migration offer (previous version / other UI) runs the window itself
    if M and not M:IsDone() then return end
    if HasExistingSetup() then Done() return end
    C_Timer.After(2, function()
        if not SetupDone() then GUI:RunOOC(function() Welcome:Show(true) end, "welcome-first") end
    end)
end)

function Welcome:Hide()
    if win then win:Hide() end
end
