-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Item text skin
-- ItemTextFrame (books, letters, plaques): window, page background
-- (parchment / stone / ... materials), page text color, page arrows,
-- scroll bar and the translation progress bar.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Usable = US.Usable
local NewTex = US.NewTex

local pcall, type, pairs, ipairs, wipe = pcall, type, pairs, ipairs, wipe
local max, rad = math.max, math.rad
local issecretvalue = issecretvalue or function() return false end

local function G(name) return rawget(_G, name) end

local TAGS = { "P", "H1", "H2", "H3" }
local PAGE_ART = { "ItemTextFramePageBg", "ItemTextMaterialTopLeft", "ItemTextMaterialTopRight",
                   "ItemTextMaterialBotLeft", "ItemTextMaterialBotRight" }

local ItemTextSkin

local chevrons = U.WeakTable()           -- page button -> { tex, tex }
local saved = {}                         -- [tag] = Blizzard's color of the current page text

local function IsFontString(r)
    local ok, kind = pcall(r.GetObjectType, r)
    return ok and kind == "FontString"
end

local function TextRegions(skin, frame)
    if not Usable(frame) then return end
    local regions = { frame:GetRegions() }
    for _, r in ipairs(regions) do
        if IsFontString(r) then skin:Text(r) end
    end
end

-------------------------------------------------------------------------------
-- Page arrows (flat box + own chevron)
-------------------------------------------------------------------------------
local function PaintChevron(btn, hover)
    local c = chevrons[btn]
    if not c then return end
    local r, g, b, a
    if not btn:IsEnabled() then
        r, g, b = T:Color("textDim")
        a = 0.4
    elseif hover then
        r, g, b = T:Accent()
        a = 1
    else
        r, g, b = T:Color("text")
        a = 1
    end
    c[1]:SetVertexColor(r, g, b, a)
    c[2]:SetVertexColor(r, g, b, a)
end
local function ChevronEnter(btn) PaintChevron(btn, true) end
local function ChevronLeave(btn) PaintChevron(btn, false) end
local function ChevronState(btn) PaintChevron(btn, btn:IsMouseOver() and true or false) end

local function PageButton(skin, btn, prev)
    if not Usable(btn) then return end
    skin:Button(btn, { noFont = true, inset = { 7, 7, 7, 7 } })
    TextRegions(skin, btn)
    local c = chevrons[btn]
    if not c then
        c = { NewTex(btn, "OVERLAY", 7), NewTex(btn, "OVERLAY", 7) }
        chevrons[btn] = c
        skin:HookScript(btn, "OnEnter", ChevronEnter)
        skin:HookScript(btn, "OnLeave", ChevronLeave)
        skin:HookScript(btn, "OnEnable", ChevronState)
        skin:HookScript(btn, "OnDisable", ChevronState)
    end
    local up, down = rad(45), rad(-45)
    c[1]:SetRotation(prev and up or down)
    c[2]:SetRotation(prev and down or up)
    for i, tex in ipairs(c) do
        tex:SetSize(6.5, max(GUI:Pixel(btn) * 2, 1.4))
        tex:ClearAllPoints()
        tex:SetPoint("CENTER", btn, "CENTER", 0, i == 1 and 2.2 or -2.2)
        tex:Show()
    end
    ChevronState(btn)
end

-------------------------------------------------------------------------------
-- Page text color (SimpleHTML, per text type)
-------------------------------------------------------------------------------
local function TextColor(skin)
    local r, g, b = US:TextColor(skin:DB())
    if r then return r, g, b end
    return T:Color("text")
end

-- remember Blizzard's colors of this page, then use the light text color
local function ColorPage(skin)
    local html = G("ItemTextPageText")
    if not Usable(html) or skin:DB().keepParchment then return end
    local r, g, b = TextColor(skin)
    for _, tag in ipairs(TAGS) do
        if saved[tag] == nil then
            local ok, cr, cg, cb = pcall(html.GetTextColor, html, tag)
            if ok and type(cr) == "number" and not issecretvalue(cr) then saved[tag] = { cr, cg, cb } else saved[tag] = false end
        end
        pcall(html.SetTextColor, html, tag, r, g, b)
    end
end

local function UncolorPage()
    local html = G("ItemTextPageText")
    if Usable(html) then
        for tag, c in pairs(saved) do
            if c then pcall(html.SetTextColor, html, tag, c[1], c[2], c[3]) end
        end
    end
    wipe(saved)
end

-- ITEM_TEXT_BEGIN sets the colors of the new item's material
local function OnItemTextEvent(_, event)
    if event == "ITEM_TEXT_BEGIN" then
        wipe(saved)
        ColorPage(ItemTextSkin)
    end
end

-------------------------------------------------------------------------------
-- Apply / restore
-------------------------------------------------------------------------------
local function Apply(skin)
    local f = G("ItemTextFrame")
    if not Usable(f) then return end
    local db = skin:DB()
    skin:HookScript(f, "OnEvent", OnItemTextEvent, "itemtext-event")

    -- window art; the page background stays with "Keep page background"
    local keep
    if db.keepParchment then
        keep = {}
        for _, n in ipairs(PAGE_ART) do
            local tex = G(n)
            if tex then keep[tex] = true end
        end
    end
    skin:StripFrame(f, { regions = true, keep = keep, insetBox = not db.keepParchment })
    skin:Box(f, { kind = "window" })
    local tc = f.TitleContainer
    local title = (tc and tc.TitleText) or f.TitleText
    if title then skin:Title(title) end
    local close = f.CloseButton or G("ItemTextFrameCloseButton")
    if close then skin:CloseButton(close) end

    local sf = G("ItemTextScrollFrame")
    if Usable(sf) and Usable(sf.ScrollBar) then skin:ScrollBar(sf.ScrollBar) end

    skin:Safe(PageButton, skin, G("ItemTextPrevPageButton"), true)
    skin:Safe(PageButton, skin, G("ItemTextNextPageButton"), false)
    local page = G("ItemTextCurrentPage")
    if page then skin:Text(page) end

    -- translation progress bar (its fill texture is a region too: keep it)
    local bar = G("ItemTextStatusBar")
    if Usable(bar) then
        local fill = bar.GetStatusBarTexture and bar:GetStatusBarTexture()
        skin:FadeRegions(bar, { keep = fill and { [fill] = true } or nil })
        skin:StatusBar(bar, { box = true })
    end

    if f:IsShown() then ColorPage(skin) end
end

local function Restore()
    UncolorPage()
end

ItemTextSkin = US:RegisterSkin({
    key = "itemtext", label = "Books & Letters", order = 48,
    desc = "Readable items (books, letters, plaques): page, text and page arrows.",
    group = "windows",
    default = "gravity",
    defaults = {
        keepParchment = false,    -- keep Blizzard's page background (parchment, stone, ...)
    },
    apply = Apply,
    restore = Restore,
    options = function(L, ref, H, skin)
        local function Reskin()
            if skin:IsActive() then
                UncolorPage()
                skin:RestoreTracked()
                US:Call(skin, "apply")
            else
                H.Refresh()
            end
        end
        local S = L:Section("Books & Letters")
        S:Toggle("Keep page background", H.Get(ref, "keepParchment"), H.Set(ref, "keepParchment", Reskin),
            "Blizzard's parchment / stone page instead of the flat background (the text keeps Blizzard's color).")
        H.Note(S, "The text size of book pages follows \"Text scale\" of the Quest window.")
    end,
    note = "Without the page background the text uses the theme text color (or this window's own text color).",
})
