-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Trainer (Blizzard_TrainerUI)
-- ClassTrainerFrame: window box, title, close, status bar (skill rank),
-- filter dropdown, train button, insets, the skill list (flat rows,
-- cropped icons, hover / selection kept readable) and category rows.
-- Blizzard's "disabled" tint and lock icon on unavailable skills stay.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local T = GUI.Theme

local type, ipairs = type, ipairs
local Usable = US.Usable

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

local function FadeNames(skin, names)
    for _, n in ipairs(names) do
        local r = _G[n]
        if type(r) == "table" and r.SetAlpha then skin:Fade(r) end
    end
end

local function TextIf(skin, fs, opts)
    if fs then skin:Text(fs, opts) end
end

local function Inset(skin, f)
    if not Usable(f) then return end
    skin:FadeNineSlice(f)
    if f.Bg then skin:Fade(f.Bg) end
    skin:FadeRegions(f, { layers = { BACKGROUND = true, BORDER = true } })
    skin:Box(f, { kind = "inset" })
end

local function Hover(skin, b)
    skin:HookScript(b, "OnEnter", function(self)
        if skin:GetBox(self) then skin:BoxBorder(self, T:Accent()) end
    end, "trainer-enter")
    skin:HookScript(b, "OnLeave", function(self)
        if skin:GetBox(self) then
            local r, g, bl, a = T:Color("border")
            skin:BoxBorder(self, r, g, bl, (a or 1) * 0.8)
        end
    end, "trainer-leave")
end

-- ClassTrainerSkillButtonTemplate
local function SkillButton(skin, b)
    if not Usable(b) then return end
    local nt = b.GetNormalTexture and b:GetNormalTexture()
    if nt then skin:KeepFaded(nt) end
    local hl = b.GetHighlightTexture and b:GetHighlightTexture()
    if hl then skin:KeepFaded(hl) end
    skin:Box(b, { kind = "panel", inset = { 2, 2, 2, 2 } })
    Hover(skin, b)
    if b.icon then skin:Icon(b.icon, { parent = b }) end
    for _, k in ipairs({ "name", "subText", "nameSubText", "alternateCost" }) do TextIf(skin, b[k]) end
end

-- TrainerUICategoryTemplate
local function CategoryButton(skin, b)
    FadeKeys(skin, b, { "LeftPiece", "RightPiece", "CenterPiece" })
    skin:Box(b, { kind = "control", inset = { 1, 1, 1, 1 } })
    Hover(skin, b)
    TextIf(skin, b.Label)
end

local function Row(skin, row)
    if not Usable(row) then return end
    if row.LeftPiece or row.CenterPiece then
        CategoryButton(skin, row)
    elseif row.icon then
        SkillButton(skin, row)
    end
end

local function Apply(skin)
    local f = ClassTrainerFrame
    if not Usable(f) then return end
    skin:StripFrame(f)
    FadeKeys(skin, f, { "BG" })
    FadeNames(skin, { "ClassTrainerFrameMoneyBg", "ClassTrainerFrameBtnCornerLeft", "ClassTrainerFrameBtnCornerRight",
                      "ClassTrainerFrameButtonBottomBorder" })
    skin:Box(f, { kind = "window" })
    local title = (f.TitleContainer and f.TitleContainer.TitleText) or _G.ClassTrainerFrameTitleText
    if title then skin:Title(title) end
    local close = f.CloseButton or G("ClassTrainerFrameCloseButton")
    if Usable(close) then skin:CloseButton(close) end

    local bar = G("ClassTrainerStatusBar")
    if bar then
        FadeNames(skin, { "ClassTrainerStatusBarLeft", "ClassTrainerStatusBarRight", "ClassTrainerStatusBarMiddle",
                          "ClassTrainerStatusBarBackground" })
        skin:StatusBar(bar, { box = true })
        TextIf(skin, _G.ClassTrainerStatusBarSkillRank)
    end
    if Usable(f.FilterDropdown) then skin:Dropdown(f.FilterDropdown) end
    if Usable(f.TrainButton) then skin:Button(f.TrainButton) end
    Inset(skin, f.bottomInset or G("ClassTrainerFrameBottomInset"))
    if Usable(f.ScrollBar) then skin:ScrollBar(f.ScrollBar) end
    SkillButton(skin, f.skillStepButton or G("ClassTrainerFrameSkillStepButton"))
    if Usable(f.ScrollBox) then skin:EachRow(f.ScrollBox, function(row) Row(skin, row) end) end
    local tp = f.trainingPoints
    if Usable(tp) then TextIf(skin, _G.ClassTrainerFrameTrainingPointsLabel) end
end

US:RegisterSkin({
    key = "trainer", label = "Trainer", order = 76,
    desc = "Class and profession trainer: frame, skill list with cropped icons, status bar and buttons.",
    addon = "Blizzard_TrainerUI",
    default = "gravity",
    apply = Apply,
})
