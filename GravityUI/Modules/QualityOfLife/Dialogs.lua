-------------------------------------------------------------------------------
-- GravityUI - Quality of Life: cinematics, delete confirmation, release
-- protection, resurrection.
-------------------------------------------------------------------------------
local _, GUI = ...
local Q = GUI:GetModule("QualityOfLife")
local DB = Q.DB

local function On(active, key)
    return active and DB()[key] and true or false
end

-- StaticPopup dialog helpers (the dialog layout changed in 11.2 / 12.x:
-- every known field name is tried, nothing is written onto the dialog)
local function FindDialog(which)
    if StaticPopup_FindVisible then
        local d = StaticPopup_FindVisible(which)
        if d then return d end
    end
    for i = 1, (STATICPOPUP_NUMDIALOGS or 4) do
        local d = _G["StaticPopup" .. i]
        if d and d:IsShown() and d.which == which then return d end
    end
    return nil
end

local function DialogButton(d, n)
    if not d then return nil end
    local getter = d["GetButton" .. n]
    if type(getter) == "function" then
        local ok, b = pcall(getter, d)
        if ok and b then return b end
    end
    if type(d.GetButton) == "function" then
        local ok, b = pcall(d.GetButton, d, n)
        if ok and b then return b end
    end
    local b = d["button" .. n] or (d.ButtonContainer and d.ButtonContainer["Button" .. n])
    if b then return b end
    local name = d.GetName and d:GetName()
    return name and _G[name .. "Button" .. n] or nil
end

local function DialogEditBox(d)
    if not d then return nil end
    local eb = d.editBox or d.EditBox
    if not eb and type(d.GetEditBox) == "function" then
        local ok, b = pcall(d.GetEditBox, d)
        if ok then eb = b end
    end
    if not eb then
        local name = d.GetName and d:GetName()
        eb = name and _G[name .. "EditBox"]
    end
    return eb
end

-------------------------------------------------------------------------------
-- Cinematics & movies
--   keys: Space / Enter / Escape skip at once (no extra confirm click)
--   auto: pre-rendered cinematics are stopped right away; in-game scenes can
--         only be cancelled during a key press (hardware-gated), so the
--         first key press of the scene skips it
-------------------------------------------------------------------------------
local Cine = Q:Feature("cinematics", {})
local sceneArmed = false
local SKIP_KEYS = { SPACE = true, ENTER = true, ESCAPE = true }

local function ConfirmButton()
    local cd = CinematicFrame and CinematicFrame.closeDialog
    return (cd and cd.ConfirmButton) or _G.CinematicFrameCloseDialogConfirmButton
end

local function InstallCinematicHooks()
    if CinematicFrame then
        Q.HookScriptOnce(CinematicFrame, "OnKeyDown", "qolcine", function()
            if not (sceneArmed and Q:IsEnabled() and DB().cinematicAuto) then return end
            sceneArmed = false
            if CinematicFrame.isRealCinematic then
                if StopCinematic then StopCinematic() end
            elseif CanCancelScene and CanCancelScene() then
                CancelScene()
            end
        end)
        Q.HookScriptOnce(CinematicFrame, "OnKeyUp", "qolcine", function(_, key)
            if not (Q:IsEnabled() and DB().cinematicKeys) or not SKIP_KEYS[key] then return end
            local btn = ConfirmButton()
            if CinematicFrame:IsShown() and btn and btn:IsShown() then btn:Click() end
        end)
    end
    if MovieFrame then
        Q.HookScriptOnce(MovieFrame, "OnKeyUp", "qolcine", function(_, key)
            if not (Q:IsEnabled() and DB().cinematicKeys) or not SKIP_KEYS[key] then return end
            local cd = MovieFrame.CloseDialog
            local btn = cd and cd.ConfirmButton
            if MovieFrame:IsShown() and btn and btn:IsShown() then btn:Click() end
        end)
    end
end

local function OnCinematicEvent(_, event)
    if event == "CINEMATIC_STOP" then
        sceneArmed = false
        return
    end
    if not DB().cinematicAuto then return end
    if event == "CINEMATIC_START" then
        if CinematicFrame and CinematicFrame.isRealCinematic and StopCinematic then
            StopCinematic()
        else
            sceneArmed = true
        end
    elseif event == "PLAY_MOVIE" then
        C_Timer.After(0, function()
            if MovieFrame and MovieFrame:IsShown() then MovieFrame:Hide() end
        end)
    end
end

function Cine:Update(active)
    local db = DB()
    local any = active and (db.cinematicKeys or db.cinematicAuto)
    if any then InstallCinematicHooks() end
    Q.Events(self, active and db.cinematicAuto, OnCinematicEvent, "CINEMATIC_START", "CINEMATIC_STOP", "PLAY_MOVIE")
    if not (active and db.cinematicAuto) then sceneArmed = false end
end

-------------------------------------------------------------------------------
-- Delete confirmation: fills in the confirmation word for valuable items, so
-- only the Delete button has to be pressed.
-------------------------------------------------------------------------------
local Delete = Q:Feature("deleteFill", {})
local DELETE_DIALOGS = { "DELETE_GOOD_ITEM", "DELETE_GOOD_QUEST_ITEM" }

local function FillDelete()
    if not (Q:IsEnabled() and DB().deleteFill) then return end
    for _, which in ipairs(DELETE_DIALOGS) do
        local eb = DialogEditBox(FindDialog(which))
        if eb and eb.SetText and DELETE_ITEM_CONFIRM_STRING then
            eb:SetText(DELETE_ITEM_CONFIRM_STRING)
            if eb.HighlightText then eb:HighlightText(0, 0) end
        end
    end
end

function Delete:Update(active)
    Q.Events(self, On(active, "deleteFill"), function() C_Timer.After(0, FillDelete) end, "DELETE_ITEM_CONFIRM")
end

-------------------------------------------------------------------------------
-- Release protection: a cover over "Release Spirit" that only lets go after
-- holding Alt (or the mouse button) for a moment. The cover is an own frame
-- on UIParent anchored to Blizzard's button, nothing is parented to it.
-------------------------------------------------------------------------------
local Release = Q:Feature("releaseProtect", {})
local cover

local function BuildCover()
    if cover then return cover end
    local W = GUI.Widgets
    local c = CreateFrame("Button", nil, UIParent)
    c:SetFrameStrata("FULLSCREEN_DIALOG")
    c:RegisterForClicks("AnyUp", "AnyDown")
    GUI:Style(c, "control")
    c.text = W:AccentText(c, 12)
    -- stays inside Blizzard's button (short labels, cut off if a font is huge)
    c.text:SetPoint("LEFT", 6, 0)
    c.text:SetPoint("RIGHT", -6, 0)
    c.text:SetJustifyH("CENTER")
    c.text:SetWordWrap(false)
    c:SetScript("OnMouseDown", function(self) self.mouseHeld = true end)
    c:SetScript("OnMouseUp", function(self) self.mouseHeld = false end)
    c:SetScript("OnClick", function() end)
    c:SetScript("OnUpdate", function(self)
        local d = FindDialog("DEATH")
        local btn = d and DialogButton(d, 1)
        if not (btn and btn:IsShown()) then self:Hide() return end
        local hold = math.max(0.2, DB().releaseHold or 1)
        if IsAltKeyDown() or self.mouseHeld then
            self.start = self.start or GetTime()
            local left = hold - (GetTime() - self.start)
            if left <= 0 then
                self.released = true
                self:Hide()
                return
            end
            self.text:SetFormattedText("Releasing in %.1f", left)
            self.idleText = false
        else
            self.start = nil
            if not self.idleText then
                self.idleText = true
                self.text:SetText("Hold Alt to release")
            end
        end
    end)
    c:Hide()
    cover = c
    return c
end

local function ArmCover()
    if not (Q:IsEnabled() and DB().releaseProtect) then return end
    local d = FindDialog("DEATH")
    local btn = d and DialogButton(d, 1)
    if not btn then return end
    local c = BuildCover()
    if c.released then return end
    c:ClearAllPoints()
    c:SetAllPoints(btn)
    c.start, c.mouseHeld = nil, false
    c:Show()
end

local function ResetCover()
    if cover then
        cover.released, cover.start, cover.mouseHeld = false, nil, false
        cover:Hide()
    end
end

function Release:Update(active)
    local on = On(active, "releaseProtect")
    Q.Events(self, on, function() C_Timer.After(0.1, ArmCover) end, "PLAYER_DEAD")
    Q.Events(self, on, ResetCover, "PLAYER_ALIVE", "PLAYER_UNGHOST")
    if not on then ResetCover() end
end

-------------------------------------------------------------------------------
-- Auto accept resurrection. A resurrection offered by someone in combat (a
-- battle res) is left to the player unless allowed.
-------------------------------------------------------------------------------
local Res = Q:Feature("autoRes", {})

local function CasterInCombat(name)
    if not name or Q.Secret(name) then return true end
    local ok, v = pcall(UnitAffectingCombat, name)
    if not ok or Q.Secret(v) then return true end
    return v and true or false
end

function Res:Update(active)
    Q.Events(self, On(active, "autoRes"), function(_, _, caster)
        if not DB().autoResCombat and CasterInCombat(caster) then return end
        C_Timer.After(0.2, function()
            if AcceptResurrect then AcceptResurrect() end
        end)
    end, "RESURRECT_REQUEST")
end
