-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Talents & Spellbook (Blizzard_PlayerSpells)
-- PlayerSpellsFrame: window box, title, close + maximize/minimize buttons,
-- bottom tabs (TabSystem); spellbook (book art faded, category tabs,
-- search, page text, spell names / headers readable on the dark
-- background); talents (buttons, search, loadout dropdown, currency texts);
-- specializations (activate buttons); loadout dialogs.
--
-- Deliberately untouched: the talent tree and spec art (class / spec
-- backgrounds, nodes, edges, animations), hero talent dialog art, PvP
-- talent slots and the spell icons with their Blizzard frames (icon masks
-- differ per spell type).
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Usable = US.Usable
local NewTex = US.NewTex

local pcall, type, ipairs = pcall, type, ipairs

local function G(name) return rawget(_G, name) end

local SKIN
local headerLines = U.WeakTable()        -- spellbook header -> own divider line

local function FadeKeys(skin, frame, keys, keep)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then
            if keep then skin:KeepFaded(r) else skin:Fade(r) end
        end
    end
end

-------------------------------------------------------------------------------
-- TabSystem tabs (bottom tabs of the window, spellbook category tabs)
-- (the kit re-applies the tab fonts after SetTabSelected)
-------------------------------------------------------------------------------

-- search result preview below the search boxes
local PREVIEW_ART = { "Background", "BorderAnchor", "BotRightCorner", "BottomBorder", "LeftBorder", "RightBorder" }
local function SkinPreview(skin, pc)
    if not Usable(pc) then return end
    FadeKeys(skin, pc, PREVIEW_ART)
    skin:Box(pc, { kind = "window", accent = false, title = false })
end

local function SkinTabSystem(skin, ts)
    if not Usable(ts) or type(ts.tabs) ~= "table" then return end
    for _, tab in ipairs(ts.tabs) do
        if Usable(tab) then
            skin:Tab(tab, { inset = { 4, 4, 4, 2 } })
        end
    end
end

local function OnTabAdded(ts)
    if SKIN and SKIN:IsActive() then SkinTabSystem(SKIN, ts) end
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local function SkinWindow(skin, f)
    skin:StripFrame(f)
    skin:Box(f, { kind = "window" })
    local tc = f.TitleContainer
    local title = (tc and tc.TitleText) or (f.GetTitleText and f:GetTitleText())
    if title then skin:Title(title) end
    skin:CloseButton(f.CloseButton or G("PlayerSpellsFrameCloseButton"))
    local mm = f.MaximizeMinimizeButton
    if Usable(mm) then
        FadeKeys(skin, mm, { "Background", "Border" })
        skin:Glyph(mm.MaximizeButton, "max")
        skin:Glyph(mm.MinimizeButton, "min")
    end
    SkinTabSystem(skin, f.TabSystem)
end

-------------------------------------------------------------------------------
-- Spellbook
-------------------------------------------------------------------------------
local BOOK_ART = { "TopBar", "BookBGHalved", "BookBGLeft", "BookBGRight", "BookCornerFlipbook", "Bookmark" }

local function StyleSpellItem(item)
    local skin = SKIN
    if item.Backplate then skin:KeepFaded(item.Backplate) end
    local name = item.Name or (item.TextContainer and item.TextContainer.Name)
    local sub = item.SubName or (item.TextContainer and item.TextContainer.SubName)
    local req = item.RequiredLevel or (item.TextContainer and item.TextContainer.RequiredLevel)
    if name then skin:Text(name) skin:LightenText(name) end
    if sub then skin:Text(sub) skin:LightenText(sub) end
    if req then skin:Text(req) skin:LightenText(req) end
end

local function StyleHeader(header)
    local skin = SKIN
    FadeKeys(skin, header, { "Backplate", "Border" })
    if header.Text then skin:Text(header.Text) skin:LightenText(header.Text) end
    local line = headerLines[header]
    if not line then
        line = NewTex(header, "ARTWORK", 1)
        headerLines[header] = line
    end
    skin:Own(line)
    local anchor = header.Border or header
    line:ClearAllPoints()
    line:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", anchor == header and 0 or 32, 4)
    line:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", 0, 4)
    line:SetHeight(GUI:Pixel(header))
    local r, g, b = T:Accent()
    line:SetVertexColor(r, g, b, 0.6)
    line:Show()
end

local function StyleBookFrame(frame)
    if not Usable(frame) then return end
    if frame.Button and (frame.Name or frame.TextContainer) then
        StyleSpellItem(frame)
    elseif frame.Text and (frame.Backplate or frame.Border) then
        StyleHeader(frame)
    end
end

local function StyleSpellPages()
    if not (SKIN and SKIN:IsActive()) then return end
    local pf = G("PlayerSpellsFrame")
    local sb = pf and pf.SpellBookFrame
    local paged = sb and sb.PagedSpellsFrame
    if not Usable(paged) or type(paged.ForEachFrame) ~= "function" then return end
    pcall(paged.ForEachFrame, paged, function(frame) SKIN:Safe(StyleBookFrame, frame) end)
end

local function SkinSpellBook(skin, sb)
    if not Usable(sb) then return end
    FadeKeys(skin, sb, BOOK_ART)
    if sb.TopBar then skin:Box(sb, { kind = "panel", anchor = sb.TopBar, inset = { 6, 4, 6, 4 } }) end
    SkinTabSystem(skin, sb.CategoryTabSystem)
    if Usable(sb.CategoryTabSystem) then
        skin:SecureHook(sb.CategoryTabSystem, "AddTab", OnTabAdded, "playerspells-addtab")
    end
    if sb.SearchBox then skin:EditBox(sb.SearchBox) end
    SkinPreview(skin, sb.SearchPreviewContainer)
    local paged = sb.PagedSpellsFrame
    if Usable(paged) then
        local pc = paged.PagingControls
        if Usable(pc) and pc.PageText then skin:Text(pc.PageText) skin:LightenText(pc.PageText) end
        skin:SecureHook(paged, "DisplayViewsForCurrentPage", StyleSpellPages, "playerspells-pages")
    end
    StyleSpellPages()
end

-------------------------------------------------------------------------------
-- Talents / specializations
-------------------------------------------------------------------------------
local function SkinTalents(skin, tf)
    if not Usable(tf) then return end
    if tf.ApplyButton then skin:Button(tf.ApplyButton) end
    if tf.InspectCopyButton then skin:Button(tf.InspectCopyButton) end
    if tf.SearchBox then skin:EditBox(tf.SearchBox) end
    SkinPreview(skin, tf.SearchPreviewContainer)
    local ls = tf.LoadSystem
    if Usable(ls) and Usable(ls.Dropdown) then skin:Dropdown(ls.Dropdown) end
    for _, k in ipairs({ "ClassCurrencyDisplay", "SpecCurrencyDisplay" }) do
        local cd = tf[k]
        if Usable(cd) then
            if cd.CurrencyLabel then skin:Text(cd.CurrencyLabel) end
            local c = cd.CurrentAmountContainer
            if c and c.CurrencyAmount then skin:Text(c.CurrencyAmount) end
        end
    end
end

local function StyleSpecContents()
    if not (SKIN and SKIN:IsActive()) then return end
    local pf = G("PlayerSpellsFrame")
    local spec = pf and pf.SpecFrame
    local pool = spec and spec.SpecContentFramePool
    if not (pool and type(pool.EnumerateActive) == "function") then return end
    pcall(function()
        for content in pool:EnumerateActive() do
            if content.ActivateButton then SKIN:Button(content.ActivateButton) end
        end
    end)
end

local function SkinSpec(skin, spec)
    if not Usable(spec) then return end
    skin:SecureHook(spec, "UpdateSpecContents", StyleSpecContents, "playerspells-spec")
    StyleSpecContents()
end

-------------------------------------------------------------------------------
-- Loadout dialogs (create / edit / import)
-------------------------------------------------------------------------------
local function SkinDialog(skin, d)
    if not Usable(d) then return end
    skin:StripFrame(d)
    skin:Box(d, { kind = "window", title = false })
    if d.Title then skin:Title(d.Title) end
    for _, k in ipairs({ "AcceptButton", "DeleteButton", "CancelButton" }) do
        if d[k] then skin:Button(d[k]) end
    end
    local nc = d.NameControl
    if Usable(nc) then
        if nc.EditBox then skin:EditBox(nc.EditBox) end
        if nc.Label then skin:Text(nc.Label) end
    end
    local shared = d.UsesSharedActionBars
    if Usable(shared) and shared.CheckButton then skin:CheckBox(shared.CheckButton) end
    local ic = d.ImportControl
    if Usable(ic) then
        if ic.Label then skin:Text(ic.Label) end
        local input = ic.InputContainer
        if Usable(input) then
            skin:FadeRegions(input, { layers = { BACKGROUND = true, BORDER = true } })
            skin:Box(input, { kind = "inset", inset = { -4, -4, -4, -4 } })
            if input.ScrollBar then skin:ScrollBar(input.ScrollBar) end
        end
    end
end

-------------------------------------------------------------------------------
-- Registration
-------------------------------------------------------------------------------
local function Apply(skin)
    local pf = G("PlayerSpellsFrame")
    if not Usable(pf) then return end
    skin:Safe(SkinWindow, skin, pf)
    skin:Safe(SkinSpellBook, skin, pf.SpellBookFrame)
    skin:Safe(SkinTalents, skin, pf.TalentsFrame)
    skin:Safe(SkinSpec, skin, pf.SpecFrame)
    for _, n in ipairs({ "ClassTalentLoadoutCreateDialog", "ClassTalentLoadoutEditDialog",
                         "ClassTalentLoadoutImportDialog" }) do
        skin:Safe(SkinDialog, skin, G(n))
    end
end

SKIN = US:RegisterSkin({
    key = "playerspells", label = "Talents & Spellbook", order = 30,
    retailOnly = true,   -- not on WoW Forever (own window layout / no such content)
    desc = "Talents, specializations and spellbook window; talent tree art stays untouched.",
    group = "windows",
    addon = "Blizzard_PlayerSpells",
    default = "gravity",
    apply = Apply,
    note = "The talent tree, spec and hero talent artwork, PvP talents and the spell icon frames keep Blizzard's "
        .. "look on purpose. The spellbook's book art is replaced by the flat background (texts recolored for it).",
})
