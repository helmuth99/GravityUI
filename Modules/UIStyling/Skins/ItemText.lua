-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Item text skin
-- ItemTextFrame (books, letters, plaques): window, page background
-- (parchment / stone / ... materials), page text color, page arrows,
-- scroll bar and the translation progress bar.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local T = GUI.Theme
local Usable = US.Usable

local pcall, type, pairs, ipairs, wipe = pcall, type, pairs, ipairs, wipe
local issecretvalue = issecretvalue or function() return false end

local function G(name) return rawget(_G, name) end

local TAGS = { "P", "H1", "H2", "H3" }
local PAGE_ART = { "ItemTextFramePageBg", "ItemTextMaterialTopLeft", "ItemTextMaterialTopRight",
                   "ItemTextMaterialBotLeft", "ItemTextMaterialBotRight" }

local ItemTextSkin

local saved = {}                         -- [tag] = Blizzard's color of the current page text
local savedShadow = {}                   -- [tag] = Blizzard's shadow color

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
-- Page arrows (Kit:PageButton + theme font on the "Prev" / "Next" labels)
-------------------------------------------------------------------------------
local function PageButton(skin, btn, prev)
    if not Usable(btn) then return end
    skin:PageButton(btn, prev, { inset = { 7, 7, 7, 7 } })
    TextRegions(skin, btn)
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
        -- parchment shadow (light brown) -> plain black
        if savedShadow[tag] == nil then
            local ok, sr, sg, sb, sa = pcall(html.GetShadowColor, html, tag)
            if ok and type(sr) == "number" and not issecretvalue(sr) then
                savedShadow[tag] = { sr, sg, sb, sa or 1 }
            else
                savedShadow[tag] = false
            end
        end
        pcall(html.SetShadowColor, html, tag, 0, 0, 0, 0.75)
    end
end

local function UncolorPage()
    local html = G("ItemTextPageText")
    if Usable(html) then
        for tag, c in pairs(saved) do
            if c then pcall(html.SetTextColor, html, tag, c[1], c[2], c[3]) end
        end
        for tag, c in pairs(savedShadow) do
            if c then pcall(html.SetShadowColor, html, tag, c[1], c[2], c[3], c[4]) end
        end
    end
    wipe(saved)
    wipe(savedShadow)
end

-- ITEM_TEXT_BEGIN sets the colors of the new item's material
local function OnItemTextEvent(_, event)
    if event == "ITEM_TEXT_BEGIN" then
        wipe(saved)
        wipe(savedShadow)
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
