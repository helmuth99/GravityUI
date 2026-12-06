-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Ready Check + Mythic+ Keystone window
--
-- Ready Check (ReadyCheckFrame / ReadyCheckListenerFrame)
--   * Blizzard art faded, flat window box, theme fonts, flat Yes / No buttons
--   * initiator portrait optional (hidden: text and buttons are centered)
--   * the position of the window belongs to the Frame Mover module
--   Nothing is written onto the frames; original anchors of re-anchored
--   texts / buttons are kept in weak tables and put back on restore.
--
-- Keystone (ChallengesKeystoneFrame, Blizzard_ChallengesUI)
--   * frame art, instruction strip, divider and slot ring faded (kept at 0
--     through Blizzard's Reset(), which re-alphas every region), flat window
--     box, slot box, flat start / close buttons, theme fonts
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme

local ipairs, unpack = ipairs, unpack
local PT = US.PopupTimer

-------------------------------------------------------------------------------
-- Anchors of Blizzard regions (saved once, restored on restore / option off)
-------------------------------------------------------------------------------
local savedPoints = U.WeakTable()

local function SavePoints(r)
    if savedPoints[r] then return end
    local pts = {}
    for i = 1, r:GetNumPoints() do pts[i] = { r:GetPoint(i) } end
    savedPoints[r] = pts
end

local function RestorePoints(r)
    local pts = r and savedPoints[r]
    if not pts then return end
    savedPoints[r] = nil
    r:ClearAllPoints()
    for _, p in ipairs(pts) do
        local point, rel, relPoint, x, y = unpack(p)
        r:SetPoint(point, rel or r:GetParent(), relPoint, x or 0, y or 0)
    end
end

local function SetPointOnce(r, ...)
    if not US.Usable(r) then return end
    SavePoints(r)
    r:ClearAllPoints()
    r:SetPoint(...)
end

-------------------------------------------------------------------------------
-- Ready Check
-------------------------------------------------------------------------------
local function Listener()
    local f = _G.ReadyCheckListenerFrame
    if US.Usable(f) then return f end
    return nil
end

-- text colors are always passed explicitly (override or a theme color), so
-- turning "Own text color" off again takes effect without a restore
local function TextColor(skin, fallback)
    local r, g, b, a = US:TextColor(skin:DB())
    if r then return { r, g, b, a } end
    if fallback == "accent" then
        local ar, ag, ab = T:Accent()
        return { ar, ag, ab, 1 }
    end
    local tr, tg, tb = T:Color(fallback or "text")
    return { tr, tg, tb, 1 }
end

US:RegisterSkin({
    key = "readycheck", label = "Ready Check", order = 20,
    desc = "Ready check popup: flat window, flat buttons, theme fonts.",
    group = "windows",
    default = "gravity",
    defaults = (function()
        local d = { showPortrait = false }   -- portrait of the player who started the check
        if PT then PT.Defaults(d) end         -- countdown bar below the window
        return d
    end)(),
    v1 = "styling.skinReadyCheck", v1Default = true,
    note = "The position of the ready check is set in the Frame Mover module.",

    apply = function(skin)
        local lf = Listener()
        if not lf then return end
        local db = skin:DB()

        skin:FadeNineSlice(lf)
        if lf.Bg then skin:Fade(lf.Bg) end
        skin:FadeRegions(lf)
        local pc = lf.PortraitContainer
        if US.Usable(pc) then
            if db.showPortrait then
                skin:Unfade(pc)          -- original alpha back, no longer tracked
            else
                skin:Fade(pc)
            end
        end
        skin:Box(lf, { kind = "window", titleHeight = 22 })

        local tc = lf.TitleContainer
        if tc and tc.TitleText then skin:Text(tc.TitleText, { color = TextColor(skin, "accent") }) end
        if lf.Text then skin:Text(lf.Text, { color = TextColor(skin) }) end

        local yes = lf.YesButton or _G.ReadyCheckFrameYesButton
        local no = lf.NoButton or _G.ReadyCheckFrameNoButton
        skin:Button(yes, { size = 12 })
        skin:Button(no, { size = 12 })

        -- without the portrait the left side is empty: center text and buttons
        local title = tc and tc.TitleText
        if db.showPortrait then
            RestorePoints(title)
            RestorePoints(lf.Text)
            RestorePoints(yes)
            RestorePoints(no)
        else
            SetPointOnce(title, "TOP", lf, "TOP", 0, -6)
            SetPointOnce(lf.Text, "TOP", lf, "TOP", 0, -37)
            SetPointOnce(yes, "BOTTOMRIGHT", lf, "BOTTOM", -4, 16)
            SetPointOnce(no, "BOTTOMLEFT", lf, "BOTTOM", 4, 16)
        end
        if PT then PT.Refresh("readycheck") end
    end,

    restore = function()
        if PT then PT.Off("readycheck") end
        local lf = Listener()
        if lf then
            RestorePoints(lf.TitleContainer and lf.TitleContainer.TitleText)
            RestorePoints(lf.Text)
            RestorePoints(lf.YesButton or _G.ReadyCheckFrameYesButton)
            RestorePoints(lf.NoButton or _G.ReadyCheckFrameNoButton)
        end
    end,

    options = function(L, ref, H)
        local S = L:Section("Ready Check")
        S:Toggle("Show portrait", H.Get(ref, "showPortrait"), H.Set(ref, "showPortrait"),
            "Portrait of the player who started the ready check. Hidden: text and buttons are centered.")
        if PT then
            PT.Options(L, ref, H, { tip = "Remaining time of the ready check as a flat bar below the window." })
        end
        S = L:Section("Position")
        H.Note(S, "Position: Frame Mover (window \"Ready Check\").")
        S:Button(nil, "Open Frame Mover", function()
            if GUI.Options and GUI.Options.Select then GUI.Options:Select("framemover") end
        end)
    end,
})

if PT then
    PT.Register("readycheck", {
        skin = US:GetSkin("readycheck"),
        parent = Listener,
    })
end

-------------------------------------------------------------------------------
-- Mythic+ Keystone window
-------------------------------------------------------------------------------
local KEYSTONE_ART = { "InstructionBackground", "Divider", "SlotBG", "KeystoneFrame" }

US:RegisterSkin({
    key = "keystone", label = "Keystone", order = 25,
    retailOnly = true,   -- not on WoW Forever (own window layout / no such content)
    desc = "Mythic+ keystone window: flat window, slot box, theme fonts, flat buttons.",
    group = "windows",
    addon = "Blizzard_ChallengesUI",
    default = "gravity",
    v1 = "styling.keystone.enabled", v1Default = true,
    note = "The rune animations and affix rings stay Blizzard's.",

    apply = function(skin)
        local f = _G.ChallengesKeystoneFrame
        if not US.Usable(f) then return end

        -- Reset() re-applies the alpha of every region on show: keep the art at 0
        skin:FadeRegions(f, { layers = { BACKGROUND = true }, keepFaded = true })
        for _, k in ipairs(KEYSTONE_ART) do
            if f[k] then skin:KeepFaded(f[k]) end
        end
        skin:Box(f, { kind = "window" })

        if f.KeystoneSlot then skin:Box(f.KeystoneSlot, { kind = "inset", inset = { -3, -3, -3, -3 } }) end
        if f.StartButton then skin:Button(f.StartButton, { size = 12 }) end
        if f.CloseButton then skin:CloseButton(f.CloseButton, { size = 12 }) end

        if f.DungeonName then
            skin:Text(f.DungeonName, { size = 22, outline = "OUTLINE", color = TextColor(skin, "accent") })
        end
        if f.PowerLevel then skin:Text(f.PowerLevel, { outline = "OUTLINE", color = TextColor(skin) }) end
        if f.TimeLimit then skin:Text(f.TimeLimit, { size = 16, color = TextColor(skin, "textDim") }) end
        if f.Instructions then skin:Text(f.Instructions, { size = 13, color = TextColor(skin, "textDim") }) end
    end,
})
