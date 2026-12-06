-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Settings, AddOn List, Macros
--
--   settings   SettingsPanel chrome only: window box, title, close / apply /
--              defaults buttons, Game / AddOns tabs, search box, category
--              list (flat headers, own selection / hover tint) and scroll
--              bars. The setting controls inside the list stay Blizzard's
--              (deliberately sparse: this panel is taint sensitive).
--   addonlist  AddonList (Blizzard_AddOnList): window, dropdown, search,
--              buttons, rows (fonts), dialog. The tri-state "enabled" check
--              boxes keep Blizzard's art (partial state = grey check).
--   macros     MacroFrame (Blizzard_MacroUI): window, tabs, macro grid
--              (cropped icons), text box, buttons, icon picker popup.
--
-- Nothing is written onto Blizzard frames; hooks only via the kit. The
-- settings skin applies / restores out of combat (combat = true) and row
-- hooks firing in combat queue one re-apply for after combat.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme

local type, ipairs = type, ipairs
local Usable = US.Usable

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function G(name)
    local f = _G[name]
    if Usable(f) then return f end
    return nil
end

local function FadeKeys(skin, frame, keys, keep)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then
            if keep then skin:KeepFaded(r) else skin:Fade(r) end
        end
    end
end

local function FadeNames(skin, prefix, suffixes)
    for _, s in ipairs(suffixes) do
        local r = _G[prefix .. s]
        if type(r) == "table" and r.SetAlpha then skin:Fade(r) end
    end
end

local function TextIf(skin, fs, opts)
    if fs then skin:Text(fs, opts) end
end

local function Btn(skin, b, opts)
    if Usable(b) then skin:Button(b, opts) end
end

local function SB(skin, sb)
    if Usable(sb) then skin:ScrollBar(sb) end
end

-- ButtonFrameTemplate / PortraitFrameTemplate window: art, box, title, close
local BUTTON_FRAME_ART = { "BtnCornerLeft", "BtnCornerRight", "ButtonBottomBorder" }
local function Window(skin, f, name)
    skin:StripFrame(f)
    if name then FadeNames(skin, name, BUTTON_FRAME_ART) end
    skin:Box(f, { kind = "window" })
    local title = (f.TitleContainer and f.TitleContainer.TitleText) or (name and _G[name .. "TitleText"])
    if title then skin:Title(title) end
    local close = f.CloseButton or (name and G(name .. "CloseButton"))
    if Usable(close) then skin:CloseButton(close) end
end

-------------------------------------------------------------------------------
-- Settings panel
-------------------------------------------------------------------------------
local catTint = U.WeakTable()       -- category button -> own selection / hover tint

local function CategoryState(skin, b, selected)
    local tex = catTint[b]
    if not tex then return end
    local shown = Usable(b.Texture) and b.Texture:IsShown()
    if selected == nil then
        local atlas = shown and b.Texture.GetAtlas and b.Texture:GetAtlas()
        selected = atlas == "Options_List_Active"
    end
    if not shown and not selected then tex:Hide() return end
    local r, g, bl = T:Accent()
    if selected then
        tex:SetVertexColor(r, g, bl, 0.22)
    else
        tex:SetVertexColor(1, 1, 1, 0.06)
    end
    tex:Show()
end

local function CategoryRow(skin, row)
    if Usable(row.Background) then
        -- header
        skin:Fade(row.Background)
        TextIf(skin, row.Label)
        return
    end
    if not Usable(row.Texture) then return end
    skin:KeepFaded(row.Texture)
    local tex = catTint[row]
    if not tex then
        tex = US.NewTex(row, "BACKGROUND", -5)
        tex:SetPoint("TOPLEFT", row, "TOPLEFT", 4, 0)
        tex:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -2, 0)
        tex:Hide()
        catTint[row] = tex
    end
    skin:Own(tex)                        -- hidden by the kit on restore
    TextIf(skin, row.Label)
    if type(row.UpdateStateInternal) == "function" then
        skin:SecureHook(row, "UpdateStateInternal", function(self, selected)
            TextIf(skin, self.Label)     -- Blizzard sets the label's font object on every state change
            CategoryState(skin, self, selected and true or false)
        end, "settings-cat")
    end
    CategoryState(skin, row)
end

local function SettingsGuard(skin)
    if not InCombatLockdown() then return true end
    GUI:RunOOC(function()
        if skin:IsActive() then US:Call(skin, "apply") end
    end, "uistyling-settings-reapply")
    return false
end

local function ApplySettings(skin)
    local f = SettingsPanel
    if not Usable(f) then return end
    skin:StripFrame(f)
    skin:FadeRegions(f, { layers = { OVERLAY = true } })       -- Options_InnerFrame
    skin:Box(f, { kind = "window" })
    if f.NineSlice and f.NineSlice.Text then skin:Title(f.NineSlice.Text) end
    if Usable(f.ClosePanelButton) then skin:CloseButton(f.ClosePanelButton) end
    TextIf(skin, f.OutputText)
    Btn(skin, f.CloseButton)
    Btn(skin, f.ApplyButton)
    for _, k in ipairs({ "GameTab", "AddOnsTab" }) do
        if Usable(f[k]) then skin:Tab(f[k]) end
    end
    if Usable(f.SearchBox) then skin:EditBox(f.SearchBox) end

    local cl = f.CategoryList
    if Usable(cl) then
        skin:Box(cl, { kind = "inset" })
        SB(skin, cl.ScrollBar)
        if Usable(cl.ScrollBox) then
            skin:EachRow(cl.ScrollBox, function(row)
                if SettingsGuard(skin) then CategoryRow(skin, row) end
            end)
        end
    end

    local list = f.Container and f.Container.SettingsList
    if Usable(list) then
        local h = list.Header
        if Usable(h) then
            skin:FadeRegions(h)                                       -- divider
            TextIf(skin, h.Title)
            Btn(skin, h.DefaultsButton)
        end
        SB(skin, list.ScrollBar)
    end
end

US:RegisterSkin({
    key = "settings", label = "Game Settings", order = 70,
    desc = "Options window frame: category list, search, tabs and buttons (controls inside stay Blizzard's).",
    default = "gravity",
    combat = true,
    apply = ApplySettings,
    note = "Only the frame of the options window is styled; check boxes, sliders and dropdowns inside keep Blizzard's look.",
})

-------------------------------------------------------------------------------
-- AddOn list
-------------------------------------------------------------------------------
local function AddonRow(skin, row)
    TextIf(skin, row.Title)
    TextIf(skin, row.Status)
    TextIf(skin, row.Reload)
    Btn(skin, row.LoadAddonButton)
end

local function ApplyAddonList(skin)
    local f = AddonList
    if not Usable(f) then return end
    Window(skin, f, "AddonList")
    if Usable(f.Dropdown) then skin:Dropdown(f.Dropdown) end
    if Usable(f.ForceLoad) then
        skin:CheckBox(f.ForceLoad)
        TextIf(skin, f.ForceLoad.Text)
    end
    if Usable(f.SearchBox) then skin:EditBox(f.SearchBox) end
    local p = f.Performance
    if Usable(p) then
        FadeKeys(skin, p, { "Divider" })
        for _, k in ipairs({ "Header", "Current", "Average", "Peak" }) do TextIf(skin, p[k]) end
    end
    for _, k in ipairs({ "CancelButton", "OkayButton", "EnableAllButton", "DisableAllButton" }) do Btn(skin, f[k]) end
    SB(skin, f.ScrollBar)
    if Usable(f.ScrollBox) then skin:EachRow(f.ScrollBox, function(row) AddonRow(skin, row) end) end

    local d = G("AddonDialog")
    if d then
        local bg = G("AddonDialogBackground")
        if bg then skin:Fade(bg) end
        skin:Box(d, { kind = "window", title = false })
        TextIf(skin, _G.AddonDialogText)
        Btn(skin, G("AddonDialogButton1"))
        Btn(skin, G("AddonDialogButton2"))
    end
end

US:RegisterSkin({
    key = "addonlist", label = "AddOn List", order = 71,
    desc = "AddOn list window: frame, search, buttons and list fonts.",
    addon = "Blizzard_AddOnList",
    default = "gravity",
    apply = ApplyAddonList,
    note = "The enable check boxes keep Blizzard's art (they show the \"some characters\" state).",
})

-------------------------------------------------------------------------------
-- Macros
-------------------------------------------------------------------------------
-- SelectorButtonTemplate: icon is the normal texture
local function SelectorButton(skin, b)
    if not Usable(b) then return end
    skin:FadeRegions(b, { layers = { BACKGROUND = true } })            -- empty slot art
    skin:ItemButton(b, { icon = b.Icon })
    TextIf(skin, b.Name, { outline = "OUTLINE" })
end

local function Selector(skin, sel)
    if not Usable(sel) then return end
    SB(skin, sel.ScrollBar)
    if Usable(sel.ScrollBox) then skin:EachRow(sel.ScrollBox, function(b) SelectorButton(skin, b) end) end
end

local function IconPopup(skin, p)
    if not Usable(p) then return end
    FadeKeys(skin, p, { "BG" })
    local bb = p.BorderBox
    if Usable(bb) then
        skin:FadeRegions(bb)
        Btn(skin, bb.OkayButton)
        Btn(skin, bb.CancelButton)
        local eb = bb.IconSelectorEditBox
        if Usable(eb) then
            FadeKeys(skin, eb, { "IconSelectorPopupNameLeft", "IconSelectorPopupNameMiddle", "IconSelectorPopupNameRight" })
            skin:Box(eb, { kind = "control", inset = { -4, 0, 0, 0 } })
        end
        if Usable(bb.IconTypeDropdown) then skin:Dropdown(bb.IconTypeDropdown) end
        TextIf(skin, bb.EditBoxHeaderText)
        TextIf(skin, bb.IconSelectionText)
        local area = bb.SelectedIconArea
        if Usable(area) then
            if Usable(area.SelectedIconButton) then
                skin:ItemButton(area.SelectedIconButton, { icon = area.SelectedIconButton.Icon })
            end
            local txt = area.SelectedIconText
            if txt then
                TextIf(skin, txt.SelectedIconHeader)
                TextIf(skin, txt.SelectedIconDescription)
            end
        end
    end
    skin:Box(p, { kind = "window", title = false })
    Selector(skin, p.IconSelector)
end

local MACRO_BUTTONS = { "MacroEditButton", "MacroCancelButton", "MacroSaveButton", "MacroDeleteButton",
                        "MacroNewButton", "MacroExitButton" }

local function ApplyMacros(skin)
    local f = MacroFrame
    if not Usable(f) then return end
    Window(skin, f, "MacroFrame")
    for _, n in ipairs({ "MacroHorizontalBarLeft", "MacroFrameSelectedMacroBackground" }) do
        local r = _G[n]
        if type(r) == "table" and r.SetAlpha then skin:Fade(r) end
    end
    skin:FadeRegions(f, { layers = { ARTWORK = true } })               -- horizontal bar pieces
    for _, n in ipairs({ "MacroFrameSelectedMacroName", "MacroFrameEnterMacroText", "MacroFrameCharLimitText" }) do
        TextIf(skin, _G[n])
    end
    for i = 1, 2 do
        local tab = G("MacroFrameTab" .. i)
        if tab then skin:Tab(tab) end
    end
    for _, n in ipairs(MACRO_BUTTONS) do Btn(skin, G(n)) end
    SelectorButton(skin, f.SelectedMacroButton)
    Selector(skin, f.MacroSelector)
    -- macro text: backdrop faded, flat box around the scroll frame
    local bg = G("MacroFrameTextBackground")
    if bg then skin:Fade(bg) end
    local sf = G("MacroFrameScrollFrame")
    if sf then
        skin:Box(sf, { kind = "control", inset = { -6, -6, -24, -6 } })
        SB(skin, sf.ScrollBar)
    end
    IconPopup(skin, G("MacroPopupFrame"))
    if Usable(MacroPopupFrame) then
        skin:HookScript(MacroPopupFrame, "OnShow", function(p) IconPopup(skin, p) end, "macro-popup")
    end
end

US:RegisterSkin({
    key = "macros", label = "Macros", order = 72,
    desc = "Macro window: frame, tabs, macro grid with cropped icons, text box and icon picker.",
    addon = "Blizzard_MacroUI",
    default = "gravity",
    apply = ApplyMacros,
})
