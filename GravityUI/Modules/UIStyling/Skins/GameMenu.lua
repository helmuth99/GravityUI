-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Game Menu (ESC menu, GameMenuFrame)
--
--   * Blizzard border / header art faded; own flat box measured from
--     Blizzard's laid out buttons (same padding on every side, own title
--     strip on top) - nothing inside Blizzard's layout is touched
--   * menu buttons (GameMenuFrame.buttonPool) skinned after every
--     InitButtons (the pool is rebuilt on every show)
--   * own "GravityUI" button: own frame, parented to the menu, continuing
--     the button column one group gap below (or above) Blizzard's buttons;
--     the box grows over it (GameMenuFrame's size is never changed)
--   * optional menu scale (out of combat)
--
-- Taint notes
--   * no fields on GameMenuFrame / its buttons, nothing inserted into the
--     button pool, no AddButton / Layout / MarkDirty, no layoutIndex changes
--   * pooled buttons get their OnEnter / OnLeave replaced by Blizzard on every
--     AddButton (SetScript), so the hover look uses own HIGHLIGHT-layer
--     textures instead of script hooks
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
local W = GUI.Widgets
if not US then return end

local U = GUI.Utils
local T = GUI.Theme

local type, ipairs, pairs, pcall = type, ipairs, pairs, pcall
local issecretvalue = issecretvalue or function() return false end

local TITLE_H = 24        -- own title strip on top of the box
local GROUP_GAP = 16      -- gap between the GravityUI button and Blizzard's buttons

-- own objects (module locals, never fields on Blizzard frames)
local titleText, gravityButton, gravityLogo
local LOGO_GAP = 6        -- gap between the logo and the button text
local highlights = U.WeakTable()     -- pooled button -> { t, b, l, r } hover lines
local btnW, btnH                     -- size of Blizzard's menu buttons (last seen)
local origScale, scaled

local function Num(v, fallback)
    if type(v) ~= "number" or issecretvalue(v) then return fallback end
    return v
end

local function Menu()
    local f = _G.GameMenuFrame
    if US.Usable(f) then return f end
    return nil
end

-- active buttons of the menu's frame pool (read only)
local function ActiveButtons(menu)
    local list = {}
    local pool = menu.buttonPool
    if type(pool) == "table" and type(pool.EnumerateActive) == "function" then
        pcall(function()
            for btn in pool:EnumerateActive() do list[#list + 1] = btn end
        end)
    end
    return list
end

-------------------------------------------------------------------------------
-- Hover lines (HIGHLIGHT layer: shown by the engine on mouse over, survives
-- Blizzard's SetScript calls on pooled buttons)
-------------------------------------------------------------------------------
local function Highlight(btn)
    local hl = highlights[btn]
    if not hl then
        local ok, res = pcall(function()
            local t = {}
            for _, k in ipairs({ "t", "b", "l", "r" }) do t[k] = US.NewTex(btn, "HIGHLIGHT", 7) end
            return t
        end)
        if not ok then return end
        hl = res
        highlights[btn] = hl
    end
    local px = GUI:Pixel(btn)
    hl.t:ClearAllPoints(); hl.t:SetPoint("TOPLEFT"); hl.t:SetPoint("TOPRIGHT"); hl.t:SetHeight(px)
    hl.b:ClearAllPoints(); hl.b:SetPoint("BOTTOMLEFT"); hl.b:SetPoint("BOTTOMRIGHT"); hl.b:SetHeight(px)
    hl.l:ClearAllPoints(); hl.l:SetPoint("TOPLEFT", 0, -px); hl.l:SetPoint("BOTTOMLEFT", 0, px); hl.l:SetWidth(px)
    hl.r:ClearAllPoints(); hl.r:SetPoint("TOPRIGHT", 0, -px); hl.r:SetPoint("BOTTOMRIGHT", 0, px); hl.r:SetWidth(px)
    local r, g, b = T:Accent()
    for _, tex in pairs(hl) do
        tex:SetVertexColor(r, g, b, 1)
        tex:Show()
    end
end

-------------------------------------------------------------------------------
-- Title (own font string in the title strip above the menu)
-------------------------------------------------------------------------------
local function UpdateTitle(skin, menu, topInset)
    local db = skin:DB()
    if db.showTitle == false then
        if titleText then titleText:Hide() end
        return
    end
    if not titleText then
        titleText = menu:CreateFontString(nil, "OVERLAY")
        US.own[titleText] = true
    end
    local fs = titleText
    if US:DB().fonts.enabled then
        local p, s, f = US:FontPath(14, "")
        pcall(fs.SetFont, fs, p, s, f)
    else
        fs:SetFontObject(GameFontNormal)
    end
    if not fs:GetFont() then pcall(fs.SetFont, fs, STANDARD_TEXT_FONT, 14, "") end
    fs:SetText(MAINMENU_BUTTON or "Game Menu")
    local r, g, b, a = US:TextColor(db)
    if r then
        fs:SetTextColor(r, g, b, a)
    else
        local tr, tg, tb = T:Color("text")
        fs:SetTextColor(tr, tg, tb, 1)
    end
    fs:ClearAllPoints()
    fs:SetPoint("CENTER", menu, "TOP", 0, -((topInset or -TITLE_H) + TITLE_H / 2))
    fs:Show()
end

-------------------------------------------------------------------------------
-- GravityUI button (own frame outside of Blizzard's layout)
-------------------------------------------------------------------------------
local function OnGravityClick()
    local O = GUI.Options
    if InCombatLockdown() then
        -- the options open after combat by themselves; the menu stays untouched
        if O and O.Open then O:Open() end
        return
    end
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
    local menu = Menu()
    if menu and menu:IsShown() then HideUIPanel(menu) end
    if O and O.Open then O:Open() end
end

local function ButtonWanted(db)
    return db.showButton ~= false and db.buttonPosition ~= "off"
end

-- own button (no position here: Relayout places it inside the box)
local function UpdateGravityButton(skin, menu)
    local db = skin:DB()
    if not ButtonWanted(db) then
        if gravityButton then gravityButton:Hide() end
        return
    end
    local b = gravityButton
    if not b then
        b = CreateFrame("Button", nil, menu)
        b:SetNormalFontObject(GameFontHighlight)
        b:SetHighlightFontObject(GameFontHighlight)
        b:SetDisabledFontObject(GameFontDisable)
        b:SetText("GravityUI")
        b:RegisterForClicks("LeftButtonUp")
        b:SetScript("OnClick", OnGravityClick)
        US.own[b] = true
        gravityButton = b
    end
    b:SetSize(btnW or 200, btnH or 30)
    skin:Button(b, { size = Num(db.buttonFontSize, 14) })
    Highlight(b)
    -- logo left of the text, logo + text centered as one group
    local fs = b:GetFontString()
    if db.showLogo ~= false and fs then
        if not gravityLogo then
            gravityLogo = b:CreateTexture(nil, "OVERLAY")
            gravityLogo:SetTexture(GUI.Media.tex.logoS)
            US.own[gravityLogo] = true
        end
        local s = math.max(12, math.floor((btnH or 30) - 10))
        gravityLogo:SetSize(s, s)
        gravityLogo:ClearAllPoints()
        gravityLogo:SetPoint("RIGHT", fs, "LEFT", -LOGO_GAP, 0)
        gravityLogo:Show()
        fs:ClearAllPoints()
        fs:SetPoint("CENTER", b, "CENTER", math.floor((s + LOGO_GAP) / 2), 0)
    else
        if gravityLogo then gravityLogo:Hide() end
        if fs then
            fs:ClearAllPoints()
            fs:SetPoint("CENTER", b, "CENTER", 0, 0)
        end
    end
    b:Show()
end

-------------------------------------------------------------------------------
-- Layout of our own parts, measured from Blizzard's laid out buttons (read
-- only): the box hugs the buttons with the same padding on every side, the
-- GravityUI button continues the column one group gap below (or above) and
-- the box grows over it. GameMenuFrame's own size is never changed, so other
-- addons adding buttons simply make the measured column longer.
-------------------------------------------------------------------------------
local function Relayout(skin, menu)
    if not skin:IsActive() then return end
    local db = skin:DB()
    local mTop, mBottom, mLeft = Num(menu:GetTop(), nil), Num(menu:GetBottom(), nil), Num(menu:GetLeft(), nil)
    local top, bottom, left, cx
    for _, btn in ipairs(ActiveButtons(menu)) do
        if US.Usable(btn) and btn:IsShown() then
            local t, bo, l = Num(btn:GetTop(), nil), Num(btn:GetBottom(), nil), Num(btn:GetLeft(), nil)
            if t and bo and l then
                top = math.max(top or t, t)
                bottom = math.min(bottom or bo, bo)
                if not left or l < left then
                    left = l
                    cx = l + (Num(btn:GetWidth(), 0) / 2)
                end
            end
        end
    end
    local title = db.showTitle ~= false
    local titleH = title and TITLE_H or 0
    local tIns, bIns
    if mTop and mBottom and mLeft and top and bottom and left then
        local pad = math.max(8, left - mLeft)
        local x = cx - (mLeft + Num(menu:GetWidth(), 0) / 2)
        local b = gravityButton
        if b and b:IsShown() and ButtonWanted(db) then
            local bh = Num(b:GetHeight(), btnH or 30)
            local bTop
            if db.buttonPosition == "top" then
                bTop = top + GROUP_GAP + bh
                top = bTop
            else
                bTop = bottom - GROUP_GAP
                bottom = bTop - bh
            end
            b:ClearAllPoints()
            b:SetPoint("TOP", menu, "TOP", x, bTop - mTop)
        end
        tIns = (mTop - top) - pad - titleH
        bIns = (bottom - mBottom) - pad
    else
        -- not laid out yet: around the menu, button below
        tIns, bIns = -titleH, 0
        local b = gravityButton
        if b and b:IsShown() then
            b:ClearAllPoints()
            if db.buttonPosition == "top" then
                b:SetPoint("BOTTOM", menu, "TOP", 0, titleH + GROUP_GAP)
            else
                b:SetPoint("TOP", menu, "BOTTOM", 0, -GROUP_GAP)
            end
        end
    end
    skin:Box(menu, { kind = "window", inset = { 0, tIns, 0, bIns }, title = title, titleHeight = TITLE_H })
    UpdateTitle(skin, menu, tIns)
end

local pendingLayout = false
local function QueueRelayout(skin, menu)
    Relayout(skin, menu)
    if pendingLayout then return end
    pendingLayout = true
    -- Blizzard lays the buttons out on the next frame (MarkDirty / OnShow)
    C_Timer.After(0, function()
        pendingLayout = false
        Relayout(skin, menu)
    end)
end

-------------------------------------------------------------------------------
-- Menu buttons (pooled, rebuilt by InitButtons on every show)
-------------------------------------------------------------------------------
local function SkinButtons(skin, menu)
    local db = skin:DB()
    local size = Num(db.buttonFontSize, 14)
    local w, h
    for _, btn in ipairs(ActiveButtons(menu)) do
        if US.Usable(btn) then
            skin:FadeRegions(btn, { keepFaded = true })
            skin:Button(btn, { size = size })
            Highlight(btn)
            if not w then
                w, h = Num(btn:GetWidth(), nil), Num(btn:GetHeight(), nil)
            end
        end
    end
    if w and w > 1 and h and h > 1 then btnW, btnH = w, h end
    UpdateGravityButton(skin, menu)
    QueueRelayout(skin, menu)
end

-------------------------------------------------------------------------------
-- Scale (GameMenuFrame is not a secure frame; still only out of combat)
-------------------------------------------------------------------------------
local function ApplyScale(skin, menu, restore)
    GUI:RunOOC(function()
        if origScale == nil then origScale = Num(menu:GetScale(), 1) end
        local s = origScale
        if not restore and skin:IsActive() then
            s = Num(skin:DB().menuScale, 1)
            if s < 0.5 or s > 2 then s = 1 end
        end
        if not scaled and math.abs(s - origScale) < 0.001 then return end
        local cur = Num(menu:GetScale(), 1)
        if math.abs(cur - s) > 0.001 then menu:SetScale(s) end
        scaled = math.abs(s - origScale) >= 0.001
    end, "uistyling-gamemenu-scale")
end

-------------------------------------------------------------------------------
-- Skin
-------------------------------------------------------------------------------
US:RegisterSkin({
    key = "gamemenu", label = "Game Menu", order = 10,
    desc = "ESC menu: flat window, flat buttons, GravityUI button.",
    group = "windows",
    default = "gravity",
    defaults = {
        buttonFontSize = 14,         -- font size of the menu buttons
        showTitle      = true,       -- own title strip above the buttons
        menuScale      = 1,          -- scale of the whole menu (out of combat)
        showButton     = true,       -- own "GravityUI" button
        buttonPosition = "top",      -- top | bottom | off (inside the box, above / below the buttons)
        showLogo       = true,       -- GravityUI logo on the button
    },
    v1 = "styling.gamemenu.enabled", v1Default = true,
    note = "Button font size needs the theme font (Window Skins > Fonts > Theme font). The GravityUI button continues "
        .. "the button column inside the box; Blizzard's own button layout stays untouched.",

    setup = function(skin)
        local menu = Menu()
        if not menu then return end
        -- one-time: the button moved from below to above Blizzard's buttons
        local d = skin:DB()
        if not d.topMoved then
            if d.buttonPosition == "bottom" then d.buttonPosition = "top" end
            d.topMoved = true
        end
        -- InitButtons runs on every show (and on store / trial events while shown)
        skin:SecureHook(menu, "InitButtons", function(m) SkinButtons(skin, m) end)
        -- Blizzard's layout pass (also when other addons add buttons) / size changes
        skin:SecureHook(menu, "Layout", function(m) Relayout(skin, m) end, "gm-layout")
        skin:HookScript(menu, "OnSizeChanged", function(m) QueueRelayout(skin, m) end, "gm-size")
        skin:HookScript(menu, "OnShow", function(m) QueueRelayout(skin, m) end, "gm-show")
    end,

    apply = function(skin)
        local menu = Menu()
        if not menu then return end
        skin:FadeNineSlice(menu)
        if menu.Border then skin:Fade(menu.Border) end
        if menu.Header then skin:Fade(menu.Header) end
        skin:FadeRegions(menu)
        SkinButtons(skin, menu)
        ApplyScale(skin, menu)
    end,

    restore = function(skin)
        if titleText then titleText:Hide() end
        if gravityButton then gravityButton:Hide() end
        for _, hl in pairs(highlights) do
            for _, tex in pairs(hl) do tex:Hide() end
        end
        local menu = Menu()
        if menu then ApplyScale(skin, menu, true) end
    end,

    options = function(L, ref, H)
        local S = L:Section("Game Menu")
        S:DependsOn(S:Slider("Button font size", 8, 24, 1, H.Get(ref, "buttonFontSize"), H.Set(ref, "buttonFontSize"),
            "Font size of the menu buttons (needs \"Theme font\" in Window Skins > Fonts)."),
            function() return US:DB().fonts.enabled end)
        S:Toggle("Show title", H.Get(ref, "showTitle"), H.Set(ref, "showTitle"),
            "Title strip above the buttons.")
        S:Slider("Menu scale", 0.5, 1.5, 0.05, H.Get(ref, "menuScale"), H.Set(ref, "menuScale"),
            "Scale of the whole menu. Applied out of combat.", W.PCT)
        S = L:Section("GravityUI Button")
        S:Dropdown("GravityUI button in game menu", H.Items({ { "top", "Above the buttons" }, { "bottom", "Below the buttons" },
                                                  { "off", "Off" } }),
            function() local d = ref() return d.showButton == false and "off" or (d.buttonPosition or "top") end,
            function(v)
                local d = ref()
                d.buttonPosition = v
                d.topMoved = true           -- an explicit choice: the one-time move must not touch it
                d.showButton = v ~= "off"
                H.Refresh()
            end,
            "Opens the GravityUI options and closes the menu (in combat the options open after combat).")
        S:DependsOn(S:Toggle("Show logo", H.Get(ref, "showLogo"), H.Set(ref, "showLogo"), "GravityUI logo next to the button text."),
            function() local d = ref() return d.showButton ~= false and d.buttonPosition ~= "off" end)
    end,
})
