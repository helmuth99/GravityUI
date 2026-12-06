-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Ready Check + Mythic+ Keystone window
--
-- Ready Check (ReadyCheckFrame / ReadyCheckListenerFrame)
--   * Blizzard art faded, flat window box, theme fonts, flat Yes / No buttons
--   * initiator portrait optional (hidden: text and buttons are centered)
--   * optional own position: Edit Mode element "Ready Check" (mover key
--     "ReadyCheck"); the frame is anchored to the element's holder
--   ReadyCheckFrame is a plain (not protected, not UIParent-managed) frame;
--   re-anchoring still waits for the end of combat should it ever become
--   protected. Nothing is written onto the frames, original anchors are kept
--   in weak tables and put back on restore.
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

local type, ipairs, unpack = type, ipairs, unpack
local issecretvalue = issecretvalue or function() return false end

local function Num(v, fallback)
    if type(v) ~= "number" or issecretvalue(v) then return fallback end
    return v
end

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
local MOVER = "ReadyCheck"
local MOVER_DEFAULT = { "CENTER", "CENTER", 0, -10 }   -- Blizzard's own anchor

local function RCFrame()
    local f = _G.ReadyCheckFrame
    if US.Usable(f) then return f end
    return nil
end

local function Listener()
    local f = _G.ReadyCheckListenerFrame
    if US.Usable(f) then return f end
    return nil
end

local function WantCustom(skin)
    return skin:IsActive() and skin:DB().customPosition and true or false
end

-- Edit Mode element: created on first use only (no stray element otherwise)
local function UpdateMover(skin)
    local want = WantCustom(skin)
    if not GUI:GetMover(MOVER) then
        if not want then return end
        local f = RCFrame()
        local w, h = 323, 112
        if f then w, h = Num(f:GetWidth(), w), Num(f:GetHeight(), h) end
        if w < 10 then w = 323 end
        if h < 10 then h = 112 end
        GUI:CreateMover(MOVER, "Ready Check", w, h, MOVER_DEFAULT)
    end
    GUI:SetMoverEnabled(MOVER, want)
end

local function Position(skin)
    local frame = RCFrame()
    if not frame then return end
    if InCombatLockdown() and frame:IsProtected() then
        GUI:RunOOC(function() Position(skin) end, "uistyling-readycheck-pos")
        return
    end
    local holder = GUI:GetMover(MOVER)
    if WantCustom(skin) and holder then
        SetPointOnce(frame, "CENTER", holder, "CENTER", 0, 0)
    else
        RestorePoints(frame)
    end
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
    desc = "Ready check popup: flat window, flat buttons, optional own position.",
    group = "windows",
    default = "gravity",
    defaults = {
        showPortrait   = false,      -- portrait of the player who started the check
        customPosition = false,      -- own position (Edit Mode element "Ready Check")
    },
    v1 = "styling.skinReadyCheck", v1Default = true,
    note = "Own position: turn on \"Custom position\" below, then move \"Ready Check\" in Edit Mode.",

    setup = function(skin)
        local frame = RCFrame()
        if frame then
            skin:HookScript(frame, "OnShow", function() Position(skin) end)
        end
    end,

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
                pc:SetAlpha(1)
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

        UpdateMover(skin)
        Position(skin)
    end,

    restore = function(skin)
        local lf = Listener()
        if lf then
            RestorePoints(lf.TitleContainer and lf.TitleContainer.TitleText)
            RestorePoints(lf.Text)
            RestorePoints(lf.YesButton or _G.ReadyCheckFrameYesButton)
            RestorePoints(lf.NoButton or _G.ReadyCheckFrameNoButton)
        end
        if GUI:GetMover(MOVER) then GUI:SetMoverEnabled(MOVER, false) end
        Position(skin)       -- not active any more: original anchor
    end,

    options = function(L, ref, H)
        local S = L:Section("Ready Check")
        S:Toggle("Show portrait", H.Get(ref, "showPortrait"), H.Set(ref, "showPortrait"),
            "Portrait of the player who started the ready check. Hidden: text and buttons are centered.")
        S = L:Section("Position")
        S:Toggle("Custom position", H.Get(ref, "customPosition"), H.Set(ref, "customPosition"),
            "Moves the ready check to its own Edit Mode element \"Ready Check\". Off: Blizzard's position.")
        S:Button(nil, "Move in Edit Mode", function()
            if GUI.SetUnlocked then GUI:SetUnlocked(true) end
        end)
        S:Button(nil, "Reset position", function()
            if GUI:GetMover(MOVER) then
                GUI:ResetMover(MOVER)
            elseif GUI.db and GUI.db.profile.movers then
                GUI.db.profile.movers[MOVER] = nil
            end
        end)
    end,
})

-------------------------------------------------------------------------------
-- Mythic+ Keystone window
-------------------------------------------------------------------------------
local KEYSTONE_ART = { "InstructionBackground", "Divider", "SlotBG", "KeystoneFrame" }

US:RegisterSkin({
    key = "keystone", label = "Keystone", order = 25,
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
