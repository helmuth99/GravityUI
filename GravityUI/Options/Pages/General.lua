-------------------------------------------------------------------------------
-- GravityUI - Options: Global Settings (theme)
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local T = GUI.Theme

local ACCENT_PRESETS = {
    { "Blue", 0.000, 0.643, 1.000 },   -- #00A4FF (Cronix' v1 theme color)
    { "Cyan", 0.188, 0.820, 1.000 },
    { "Violet",       0.600, 0.380, 1.000 },
    { "Emerald",      0.180, 0.850, 0.520 },
    { "Crimson",      1.000, 0.250, 0.300 },
    { "Amber",        1.000, 0.700, 0.150 },
    { "Rose",         1.000, 0.400, 0.700 },
}

local OUTLINES = {
    { value = "",             text = "None" },
    { value = "OUTLINE",      text = "Outline" },
    { value = "THICKOUTLINE", text = "Thick Outline" },
}

local function db() return GUI.db.profile.theme end
local Colors = GUI.Colors

local function ColorGetter(key)
    return function()
        local c = db()[key]
        return c[1], c[2], c[3], c[4]
    end
end

local function ColorSetter(key)
    return function(r, g, b, a)
        local c = db()[key]
        c[1], c[2], c[3] = r, g, b
        if a then c[4] = a end
        -- picker preview fires continuously: coalesce the theme rebuild
        T:QueueChanged()
    end
end

-- rainbow stripe of the "Custom" button (top to bottom)
local RAINBOW = {
    { 1.00, 0.25, 0.30 }, { 1.00, 0.70, 0.15 }, { 0.95, 0.95, 0.25 },
    { 0.18, 0.85, 0.52 }, { 0.19, 0.82, 1.00 }, { 0.60, 0.38, 1.00 },
}

local function PresetRow(parent, width, onPick, onCustom)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, 24)
    local n = #ACCENT_PRESETS + 1
    local bw = math.floor((width - 6 * (n - 1)) / n)
    local prev
    local function Place(b)
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("LEFT") end
        prev = b
    end
    for _, p in ipairs(ACCENT_PRESETS) do
        local b = W:Button(row, p[1], bw, 22, function() onPick(p) end)
        local sw = W:Tex(b, "OVERLAY")
        sw:SetSize(3, 14)
        sw:SetPoint("LEFT", 5, 0)
        sw:SetVertexColor(p[2], p[3], p[4], 1)
        Place(b)
    end
    -- Custom: any color from the picker, live preview, cancel restores
    local b = W:Button(row, "Custom", bw, 22, onCustom)
    local segH = 14 / #RAINBOW
    for i, c in ipairs(RAINBOW) do
        local seg = W:Tex(b, "OVERLAY")
        seg:SetSize(3, segH)
        seg:SetPoint("TOPLEFT", b, "LEFT", 5, 7 - (i - 1) * segH)
        seg:SetVertexColor(c[1], c[2], c[3], 1)
    end
    Place(b)
    return row
end

-------------------------------------------------------------------------------
-- Colors tab: grids of swatches, each label drawn in its own color.
-- Left-click edits, right-click resets a single color to the default.
-------------------------------------------------------------------------------
local ITEM_H = 26

local function ColorGrid(S, group, sectionTitle)
    local width = S:FullControlWidth(150)
    local cols = group.columns or 4
    local colW = math.floor(width / cols)
    local grid = CreateFrame("Frame", nil, S)
    grid.items = {}

    local list = {}
    for _, e in ipairs(group.entries) do
        if e.available then list[#list + 1] = e end
    end
    grid:SetSize(width, math.max(1, math.ceil(#list / cols)) * ITEM_H)

    for i, e in ipairs(list) do
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
        local sw = W:ColorSwatch(grid, e.label,
            function() return Colors:Get(group.key, e.key) end,
            function(r, g, b) Colors:Set(group.key, e.key, r, g, b); GUI:NotifySettingsChanged() end,
            false)
        sw:SetPoint("TOPLEFT", col * colW, -row * ITEM_H)
        sw.text:SetWidth(colW - 44)
        sw.text:SetJustifyH("LEFT")
        sw.text:SetWordWrap(false)
        sw:SetWidth(colW - 4)
        sw:SetScript("OnShow", nil)   -- fixed width inside the grid

        local baseRefresh = sw.Refresh
        function sw:Refresh()
            baseRefresh(self)
            local r, g, b = Colors:Get(group.key, e.key)
            self.text:SetTextColor(r or 1, g or 1, b or 1)
        end
        -- label font + own color in ONE binding (the plain text binding would
        -- reset it to the theme text color on theme changes)
        T:Bind(sw.text, function(fs, th)
            th:ApplyFont(fs, 12)
            local r, g, b = Colors:Get(group.key, e.key)
            fs:SetTextColor(r or 1, g or 1, b or 1)
        end, "font")
        sw:Refresh()

        local baseClick = sw:GetScript("OnClick")
        sw:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        sw:SetScript("OnClick", function(self, button)
            if button == "RightButton" then
                Colors:Reset(group.key, e.key)
                self:Refresh()
                GUI:NotifySettingsChanged()
            else
                baseClick(self, button)
            end
        end)
        W:SetTooltip(sw, e.label, "Left-click to change, right-click to reset to the default color.")

        -- every single color is findable through the settings search
        if GUI.Options and GUI.Options.buildCtx then
            GUI.Options:RegisterRow(e.label, sectionTitle, sw)
        end
        grid.items[#grid.items + 1] = sw
    end

    function grid:Refresh()
        for _, item in ipairs(self.items) do item:Refresh() end
    end
    return grid
end

local function GroupSection(L, title, groupKeys, resetLabel)
    local S = L:Section(title)
    for _, key in ipairs(groupKeys) do
        local group = Colors.byKey[key]
        S:Custom(group.label, ColorGrid(S, group, title), true, group.tip)
    end
    S:DangerButton(resetLabel, "Reset", function()
        for _, key in ipairs(groupKeys) do Colors:Reset(key) end
        L:Refresh()
    end, "Restore the default colors of \"" .. title .. "\"?", "Restore the default colors of this section.")
    return S
end

-------------------------------------------------------------------------------
-- Color Picker card (runtime: Widgets\ColorPicker.lua; account-wide)
-------------------------------------------------------------------------------
local function PickerSection(L)
    local CP = GUI.ColorPicker
    if not CP then return end
    local S = L:Section("Color Picker")
    S:Toggle("Custom color picker", function() return CP:IsEnabled() end,
        function(v) CP:SetEnabled(v); L:Refresh() end,
        "Every GravityUI color option opens the GravityUI picker: saturation / brightness field, hue and "
        .. "opacity bars, R / G / B (0-255), hex code (Ctrl+V to paste, click + Ctrl+C to copy), theme, "
        .. "class, saved and recent colors, live preview. Off: Blizzard's color picker.")
    S:DependsOn(S:Toggle("Use for all addons", function() return CP:IsGlobal() end,
        function(v) CP:SetGlobal(v) end,
        "Also replaces Blizzard's color picker when another addon opens it - live preview, Okay and "
        .. "Cancel reach that addon as usual. Blizzard's own windows keep their picker, so nothing gets "
        .. "tainted. Needs 'Custom color picker'.\n\nTurning it off applies to the next picker you open; "
        .. "the (then inactive) hook stays until /reload."), function() return CP:IsEnabled() end)
    S:DangerButton("Saved colors", "Clear saved", function()
        CP:ClearSaved()
        GUI:Print("Saved colors cleared.")
    end, "Remove every saved color slot (account-wide)?", "Remove every saved color slot (account-wide).")
    S:DangerButton("Recent colors", "Clear recent", function()
        CP:ClearRecent()
        GUI:Print("Recent colors cleared.")
    end, "Forget the recently applied colors (account-wide)?", "Forget the recently applied colors (account-wide).")
    S:Button("Try it", "Open picker", function()
        local r, g, b = T:Accent()
        CP:SetupColorPickerAndShow({ r = r, g = g, b = b, opacity = 1, hasOpacity = true,
            swatchFunc = function() end, opacityFunc = function() end, cancelFunc = function() end })
    end, nil, "Opens the picker on your accent color to try it out. Nothing is changed.")
    return S
end

local function BuildColors(content, width)
    local L = W:Layout(content, width)
    GroupSection(L, "Class Colors", { "class" }, "Reset class colors")
    GroupSection(L, "Power Colors", { "power" }, "Reset power colors")
    GroupSection(L, "Class Resources", { "resource" }, "Reset resource colors")
    GroupSection(L, "Reaction & Status", { "reaction", "misc" }, "Reset reaction colors")
    GroupSection(L, "Role Colors", { "role" }, "Reset role colors")
    PickerSection(L)

    local S = L:Section("Info")
    S:Custom("Used by", W:Label(S,
        "Unit frames, castbars, class resources, names and every class or power colored option in GravityUI.",
        11, "textDim", S:FullControlWidth(150)), true)
    S:DangerButton("All colors", "Reset all", function()
        Colors:ResetAll()
        L:Refresh()
    end, "Restore every class, power, resource and reaction color to the default?",
        "Restore every class, power, resource and reaction color.")
    return L
end

local function BuildTheme(content, width)
    local L = W:Layout(content, width)

    -- Language: texts are set while frames are built, so a change needs a
    -- reload (Core/Locale.lua). Language names are never translated.
    local S = L:Section("Language")
    S:Dropdown("Language", function()
            local LC = GUI.Locale
            local out = { { value = "auto", text = "Automatic (game language)" } }
            local cjk = GUI.Media and GUI.Media.CJK_FONT or {}
            for _, code in ipairs(LC:Available()) do
                local name, en = LC.NAMES[code] or code, LC.NAMES_EN and LC.NAMES_EN[code]
                -- own name + English name; Korean / Chinese in Blizzard's font
                -- of that language (the Gravity fonts have no such glyphs)
                out[#out + 1] = { value = code, text = en and (name .. " - " .. en) or name,
                    font = cjk[code], raw = true }
            end
            return out
        end,
        function() return GUI.db.global.language or "auto" end,
        function(v)
            local old = GUI.db.global.language or "auto"
            GUI.db.global.language = (v ~= "auto") and v or nil
            if v ~= old then
                W:Confirm("The language changes after a reload. Reload the UI now?", ReloadUI)
            end
        end,
        "Language of the GravityUI options and texts. Automatic uses the language of the game. Needs a reload.")

    S = L:Section("Accent")
    S:DependsOn(S:Color("Accent color", ColorGetter("accent"), ColorSetter("accent"), false,
        "Used by every module: borders, highlights, bars and text accents."), function() return not db().useClassAccent end)
    S:Toggle("Use class color", function() return db().useClassAccent end,
        function(v) db().useClassAccent = v; T:Changed() end,
        "Use your character's class color as accent instead of the custom color.")
    S:Custom(nil, PresetRow(S, S:GetWidth() - 28, function(p)
        local c = db().accent
        c[1], c[2], c[3] = p[2], p[3], p[4]
        db().useClassAccent = false
        T:Changed()
        L:Refresh()
    end, function()
        local CP = GUI.ColorPicker
        if not CP then return end
        local c = db().accent
        local r0, g0, b0, wasClass = c[1], c[2], c[3], db().useClassAccent
        db().useClassAccent = false
        local function Apply()
            local r, g, b = CP:GetColorRGB()
            if not r then return end
            c[1], c[2], c[3] = r, g, b
            T:QueueChanged()
        end
        CP:SetupColorPickerAndShow({
            r = r0, g = g0, b = b0, hasOpacity = false,
            swatchFunc = Apply,
            cancelFunc = function()
                c[1], c[2], c[3] = r0, g0, b0
                db().useClassAccent = wasClass
                T:Changed()
                L:Refresh()
            end,
        })
        if wasClass then T:Changed() end
        L:Refresh()
    end), true)

    S = L:Section("Surfaces")
    S:Color("Window background", ColorGetter("bg"), ColorSetter("bg"), true)
    S:Color("Panels / cards", ColorGetter("panel"), ColorSetter("panel"))
    S:Color("Controls", ColorGetter("panelLight"), ColorSetter("panelLight"))
    S:Color("Borders", ColorGetter("border"), ColorSetter("border"), true)
    S:Color("Text", ColorGetter("text"), ColorSetter("text"))
    S:Color("Secondary text", ColorGetter("textDim"), ColorSetter("textDim"))
    S:Toggle("Soft shadows", function() return db().shadows end,
        function(v) db().shadows = v; T:Changed() end,
        "Draw a soft drop shadow behind windows and frames.")

    S = L:Section("Fonts & Textures")
    S:Dropdown("Font", function() return W:MediaItems("font") end,
        function() return db().font end, function(v) db().font = v; T:Changed() end)
    S:Slider("Font size", 8, 20, 1, function() return db().fontSize end,
        function(v) db().fontSize = v; T:QueueChanged() end,
        "Base size for texts without their own size setting (e.g. the options window). Modules with a font size option keep theirs.")
    S:Dropdown("Font outline", OUTLINES,
        function() return db().fontOutline end, function(v) db().fontOutline = v; T:Changed() end)
    S:Toggle("Font shadow", function() return db().fontShadow end,
        function(v) db().fontShadow = v; T:Changed() end)
    S:Dropdown("Statusbar texture", function() return W:MediaItems("statusbar") end,
        function() return db().statusbar end, function(v) db().statusbar = v; T:Changed() end,
        "Texture used by unit frames, castbars and other bars.")

    S = L:Section("Reset")
    S:DangerButton("Theme", "Reset to defaults", function()
        GUI:ResetSection("theme")
        T:Changed()
        L:Refresh()
    end, "Reset the theme (accent, surfaces, fonts and textures) to the defaults?",
        "Accent, surface colors, fonts and textures go back to the defaults.")
    return L
end

-- Further tabs live in their own files (loaded before this one):
-- Options\Pages\FrameStyle.lua, Scale.lua, Performance.lua, Combat.lua, Auras.lua
local function GlobalTabs()
    local tabs = {
        { key = "theme",  label = "Theme",  build = BuildTheme },
        { key = "colors", label = "Colors", build = BuildColors },
    }
    local extra = GUI.GlobalTabs or {}
    for _, key in ipairs({ "frames", "scale", "performance", "combat", "auras" }) do
        if extra[key] then tabs[#tabs + 1] = extra[key] end
    end
    return tabs
end

GUI.Options:RegisterPage({
    key = "general", label = "Global Settings", order = 1, quick = true,
    desc = "Theme, colors, color picker, the global look of the unit / party / raid frames, UI scale, performance, combat and buff settings shared by every GravityUI module.",
    keywords = "theme accent color font texture shadow class power resource reaction runes combo "
        .. "unit frames party raid frame style global style own style health color absorb shield heal prediction "
        .. "bar texture frame font outline smooth range dispel debuff type colors role icons "
        .. "scale ui scale razor-sharp resolution fps performance graphics shadow cvar preset "
        .. "combat text spell queue lag tolerance buffs debuffs auras color picker hex saved recent "
        .. "language sprache locale translation",
    tabs = GlobalTabs(),
})
