-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Delves
--
--   delves       companion configuration (DelvesCompanionConfigurationFrame)
--                and the companion ability list (DelvesCompanionAbilityList-
--                Frame), Blizzard_DelvesCompanionConfiguration: art faded,
--                flat windows, slot flyout panel, dropdown, buttons, fonts.
--                Portrait, slot nodes and ability buttons keep Blizzard's art.
--   delvepicker  difficulty picker (DelvesDifficultyPickerFrame,
--                Blizzard_DelvesDifficultyPicker): border faded, flat edge /
--                accent only - the background picture and the map property
--                widgets (modifiers, background) stay Blizzard's.
-- Every Blizzard key is optional; nothing is written onto Blizzard frames.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local type, ipairs, select = type, ipairs, select
local Usable = US.Usable

local function FadeKeys(skin, frame, keys)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then skin:Fade(r) end
    end
end

local function TextIf(skin, fs, opts)
    if Usable(fs) then skin:Text(fs, opts) end
end

local function ButtonIf(skin, b)
    if Usable(b) then skin:Button(b) end
end

-- a key on the frame or on one of its direct children
local function FindKey(f, key)
    if f[key] then return f[key] end
    local objs = { f:GetChildren() }
    for i = 1, #objs do
        local c = objs[i]
        if type(c) == "table" and c[key] then return c[key] end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Companion configuration + ability list
-------------------------------------------------------------------------------
local SLOTS = { "CompanionCombatRoleSlot", "CompanionFlavorSlot", "CompanionCombatTrinketSlot",
                "CompanionUtilityTrinketSlot" }

local function Slot(skin, slot)
    if not Usable(slot) then return end
    TextIf(skin, slot.Label)
    TextIf(skin, slot.Value)
    local list = slot.OptionsList
    if Usable(list) then
        FadeKeys(skin, list, { "Top", "Middle", "Bottom" })
        skin:Box(list, { kind = "window", accent = false, title = false })
    end
end

local function ApplyConfig(skin, f)
    if not Usable(f) then return end
    skin:FadeNineSlice(f)
    FadeKeys(skin, f, { "Bg", "Background" })
    if Usable(f.Border) then skin:Fade(f.Border) end
    skin:Box(f, { kind = "window", title = false })
    if Usable(f.CloseButton) then skin:CloseButton(f.CloseButton) end
    local info = f.CompanionInfoFrame
    if Usable(info) then
        FadeKeys(skin, info, { "InfoFrameShadow" })
        TextIf(skin, info.CompanionName)
        TextIf(skin, info.CompanionDescription)
    end
    local lvl = FindKey(f, "CompanionLevelFrame")
    if Usable(lvl) then TextIf(skin, lvl.CompanionLevel) end
    local slots = f.CompanionSlots
    if Usable(slots) then
        for _, k in ipairs(SLOTS) do Slot(skin, slots[k]) end
    end
    ButtonIf(skin, FindKey(f, "CompanionConfigShowAbilitiesButton") or (Usable(slots) and FindKey(slots, "CompanionConfigShowAbilitiesButton")))
end

local function ApplyAbilityList(skin, f)
    if not Usable(f) then return end
    skin:StripFrame(f)
    FadeKeys(skin, f, { "CompanionAbilityListBackground" })
    skin:Box(f, { kind = "window" })
    if Usable(f.CloseButton) then skin:CloseButton(f.CloseButton) end
    local tc = f.TitleContainer
    if tc and Usable(tc.TitleText) then skin:Title(tc.TitleText) end
    if Usable(f.DelvesCompanionRoleDropdown) then skin:Dropdown(f.DelvesCompanionRoleDropdown) end
end

US:RegisterSkin({
    key = "delves", label = "Delve Companion", order = 85,
    retailOnly = true,   -- not on WoW Forever (own window layout / no such content)
    desc = "Delve companion configuration and ability list: flat windows, flyout, dropdown, buttons.",
    addon = "Blizzard_DelvesCompanionConfiguration",
    default = "gravity",
    apply = function(skin)
        ApplyConfig(skin, _G.DelvesCompanionConfigurationFrame)
        ApplyAbilityList(skin, _G.DelvesCompanionAbilityListFrame)
    end,
    note = "The companion portrait, the slot nodes and the ability buttons keep Blizzard's art.",
})

-------------------------------------------------------------------------------
-- Difficulty picker
-------------------------------------------------------------------------------
local function ApplyPicker(skin)
    local f = _G.DelvesDifficultyPickerFrame
    if not Usable(f) then return end
    skin:FadeNineSlice(f)
    if Usable(f.Border) then skin:Fade(f.Border) end
    -- no own background: the picture behind the picker comes from a map
    -- property widget and must stay visible
    skin:Box(f, { kind = "window", bg = false, title = false })
    if Usable(f.CloseButton) then skin:CloseButton(f.CloseButton) end
    if Usable(f.Dropdown) then skin:Dropdown(f.Dropdown) end
    ButtonIf(skin, f.EnterDelveButton)
    ButtonIf(skin, f.StartNewRunButton)
    for _, k in ipairs({ "Title", "ScenarioLabel", "EntranceErrorText", "Description" }) do TextIf(skin, f[k]) end
    local rewards = f.DelveRewardsContainerFrame
    if Usable(rewards) then
        TextIf(skin, rewards.RewardText)
        if Usable(rewards.ScrollBar) then skin:ScrollBar(rewards.ScrollBar) end
    end
end

US:RegisterSkin({
    key = "delvepicker", label = "Delve Difficulty", order = 86,
    retailOnly = true,   -- not on WoW Forever (own window layout / no such content)
    desc = "Delve difficulty picker: flat edge, dropdown and buttons.",
    addon = "Blizzard_DelvesDifficultyPicker",
    default = "gravity",
    apply = ApplyPicker,
    note = "The background picture and the map property widgets (modifiers) stay Blizzard's.",
})
