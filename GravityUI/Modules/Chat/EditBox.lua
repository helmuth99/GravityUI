-------------------------------------------------------------------------------
-- GravityUI - Chat: input box
--
-- Re-anchoring and re-texturing the input box does not taint it; what would
-- taint the send path (secure slash commands, whisper targets) is writing
-- fields / attributes / scripts on it or hooking its show / focus / text
-- scripts. So: Blizzard's art at alpha 0, own textures drawn on the box
-- (no hooks), plain anchors, font, and the native history browsing (the
-- engine's own AddHistoryLine list: SetAltArrowKeyMode(false) lets plain
-- Up / Down browse it, no text is ever set by addon code).
-------------------------------------------------------------------------------
local _, GUI = ...
local CH = GUI:GetModule("Chat")
if not CH then return end

local U = GUI.Utils
local DB = CH.DB

local ART_NAMES = { "Left", "Mid", "Right" }
local ART_KEYS = { "focusLeft", "focusMid", "focusRight" }

local skins = U.WeakTable()      -- edit box -> { bg, border = { t, b, l, r } }
local artHidden = U.WeakTable()  -- region -> true
local touched = U.WeakTable()    -- edit box -> original { altArrow }

local function NewTex(eb, layer, sub)
    local t = eb:CreateTexture(nil, layer, nil, sub)
    t:SetTexture(GUI.Media.tex.white)
    t:SetSnapToPixelGrid(false)
    t:SetTexelSnappingBias(0)
    return t
end

local function Skin(eb)
    local s = skins[eb]
    if s then return s end
    s = { bg = NewTex(eb, "BACKGROUND", -8), border = {} }
    s.bg:SetAllPoints(eb)
    for _, k in ipairs({ "t", "b", "l", "r" }) do s.border[k] = NewTex(eb, "BACKGROUND", -7) end
    skins[eb] = s
    return s
end

local function LayoutBorder(eb, s, size)
    local px = GUI:Pixel(eb) * size
    local b = s.border
    b.t:ClearAllPoints(); b.t:SetPoint("TOPLEFT", eb); b.t:SetPoint("TOPRIGHT", eb); b.t:SetHeight(px)
    b.b:ClearAllPoints(); b.b:SetPoint("BOTTOMLEFT", eb); b.b:SetPoint("BOTTOMRIGHT", eb); b.b:SetHeight(px)
    b.l:ClearAllPoints(); b.l:SetPoint("TOPLEFT", eb, "TOPLEFT", 0, -px); b.l:SetPoint("BOTTOMLEFT", eb, "BOTTOMLEFT", 0, px); b.l:SetWidth(px)
    b.r:ClearAllPoints(); b.r:SetPoint("TOPRIGHT", eb, "TOPRIGHT", 0, -px); b.r:SetPoint("BOTTOMRIGHT", eb, "BOTTOMRIGHT", 0, px); b.r:SetWidth(px)
end

local function HideArt(eb, on)
    local name = eb:GetName()
    local list = {}
    if name then for _, k in ipairs(ART_NAMES) do list[#list + 1] = _G[name .. k] end end
    for _, k in ipairs(ART_KEYS) do list[#list + 1] = eb[k] end
    for _, r in ipairs(list) do
        if r and r.SetAlpha then
            if on then
                if r:GetAlpha() > 0 then
                    artHidden[r] = true
                    r:SetAlpha(0)
                end
            elseif artHidden[r] then
                artHidden[r] = nil
                r:SetAlpha(1)
            end
        end
    end
end

local function Place(cf, eb)
    local d = DB().editBox
    local x, y = d.x or 0, d.y or 0
    local w = math.max(0, d.width or 0)
    eb:ClearAllPoints()
    if d.top then
        if w > 0 then
            eb:SetPoint("BOTTOM", cf, "TOP", x, y)
            eb:SetWidth(w)
        else
            eb:SetPoint("BOTTOMLEFT", cf, "TOPLEFT", -8 + x, y)
            eb:SetPoint("BOTTOMRIGHT", cf, "TOPRIGHT", 8 + x, y)
        end
    else
        if w > 0 then
            eb:SetPoint("TOP", cf, "BOTTOM", x, -2 + y)
            eb:SetWidth(w)
        else
            eb:SetPoint("TOPLEFT", cf, "BOTTOMLEFT", -5 + x, -2 + y)
            eb:SetPoint("TOPRIGHT", cf, "BOTTOMRIGHT", 5 + x, -2 + y)
        end
    end
    eb:SetHeight(math.max(10, d.height or 24))
end

local function StyleFont(cf, eb)
    local d = DB().editBox
    local size = (d.font.size or 0) > 0 and d.font.size or CH:ChatFontSize(cf)
    local path, sz, flags = CH.Font(d.font, size)
    pcall(eb.SetFont, eb, path, sz, flags)
    for _, key in ipairs({ "header", "headerSuffix", "languageHeader", "prompt" }) do
        local fs = eb[key]
        if fs and fs.SetFont then pcall(fs.SetFont, fs, path, sz, flags) end
    end
end

-- The skin only shows while the box has focus (typing): in Blizzard's
-- "classic" chat style the inactive box stays shown at alpha 0.35, and the
-- skin would draw an empty second box under the chat. Focus comes from the
-- EventRegistry callbacks, the poll loop catches anything they miss.
local function UpdateVisibility(eb)
    local s = skins[eb]
    if not s then return end
    local focus = eb.HasFocus and eb:HasFocus() and true or false
    local on = CH:IsEnabled() and s.enabled and focus and touched[eb] ~= nil or false
    if s.shown == on and s.shownSize == s.size then return end
    s.shown, s.shownSize = on, s.size
    s.bg:SetShown(on)
    for _, t in pairs(s.border) do t:SetShown(on and (s.size or 0) > 0) end
end

local function SkinOne(cf)
    local eb = cf.editBox
    if type(eb) ~= "table" or not eb.GetObjectType then return end
    local d = DB().editBox
    if not touched[eb] then
        -- only a named (global) font object may be restored: an edit box with
        -- SetFont returns its own anonymous font instance, and SetFontObject
        -- with that makes it inherit from itself (client stack overflow)
        local fo = eb.GetFontObject and eb:GetFontObject() or nil
        if fo and (fo == eb or not (fo.GetName and fo:GetName())) then fo = nil end
        touched[eb] = { height = CH.Num(eb:GetHeight()), fontObject = fo }
    end
    -- the box itself
    local s = Skin(eb)
    local skin = d.skin ~= false
    HideArt(eb, skin)
    s.bg:SetVertexColor(CH.Color(d.color, { 0, 0, 0, 0.6 }))
    local size = skin and math.max(0, math.min(4, d.border or 0)) or 0
    if size > 0 then
        LayoutBorder(eb, s, size)
        local r, g, b, a = CH.BorderColor(d)
        for _, t in pairs(s.border) do t:SetVertexColor(r, g, b, a) end
    end
    s.enabled, s.size, s.shown = skin, size, nil
    UpdateVisibility(eb)
    Place(cf, eb)
    StyleFont(cf, eb)
    if eb.SetAltArrowKeyMode then eb:SetAltArrowKeyMode(not d.arrows) end
end

function CH:SkinEditBoxes()
    self.EachFrame(SkinOne)
end

-- back to Blizzard's look and its XML anchors (TOPLEFT to the window's
-- BOTTOMLEFT -5,-2, RIGHT to the scroll bar)
function CH:RestoreEditBoxes()
    for eb, orig in pairs(touched) do
        HideArt(eb, false)
        local s = skins[eb]
        if s then
            s.bg:Hide()
            for _, t in pairs(s.border) do t:Hide() end
            s.shown, s.enabled = false, false
        end
        if eb.SetAltArrowKeyMode then eb:SetAltArrowKeyMode(true) end
        local cf = eb.chatFrame
        if type(cf) == "table" and cf.GetObjectType then
            eb:ClearAllPoints()
            eb:SetPoint("TOPLEFT", cf, "BOTTOMLEFT", -5, -2)
            if cf.ScrollBar then
                eb:SetPoint("RIGHT", cf.ScrollBar, "RIGHT", 8, 0)
            else
                eb:SetPoint("TOPRIGHT", cf, "BOTTOMRIGHT", 5, -2)
            end
            if orig.height and orig.height > 0 then eb:SetHeight(orig.height) end
            local fontObj = orig.fontObject or rawget(_G, "ChatFontNormal")
            if fontObj == eb or not (fontObj and fontObj.GetName and fontObj:GetName()) then fontObj = rawget(_G, "ChatFontNormal") end
            if fontObj then pcall(eb.SetFontObject, eb, fontObj) end
        end
    end
    wipe(touched)
end

-- typing in the box keeps the chat awake (idle fade) and shows the skin.
-- "Arrow keys browse sent lines": the box no longer recalls anything on
-- plain Up / Down by itself (only Alt + Up / Down, the engine's own list), so
-- the recall runs here over an own list of sent lines:
--   * the box must not swallow plain arrows (alt arrow mode off), set again
--     whenever it gets focus / shows
--   * OnKeyDown only (physical input, never inside Blizzard's send / close
--     code): Enter copies the typed line, Up / Down write it back
--   * secure slash commands (/cast, /ping ...) never enter the list - text
--     set by an addon would make their send a tainted call; Alt + Up / Down
--     stays the engine's untouched recall for them
--   * in a chat lockdown (encounters, Mythic+) nothing is set: Alt + arrows
local history, histIdx = {}, 0
local MAX_HISTORY = 50
local hookedKeys = U.WeakTable()
local lockNotice = false

local function SecureLine(line)
    local cmd = line:match("^(/%S+)")
    if not cmd then return false end
    local f = rawget(_G, "IsSecureCmd")
    if type(f) ~= "function" then return true end     -- unknown: treat every command as secure
    local ok, sec = pcall(f, cmd:lower())
    return not ok or sec and true or false
end

local function Restricted()
    if GetCVarBool and GetCVarBool("addonChatRestrictionsForced") then return true end
    local CI = rawget(_G, "C_ChatInfo")
    if CI and CI.InChatMessagingLockdown then
        local ok, v = pcall(CI.InChatMessagingLockdown)
        if ok and v then return true end
    end
    local CM = rawget(_G, "C_ChallengeMode")
    if CM and CM.IsChallengeModeActive then
        local ok, v = pcall(CM.IsChallengeModeActive)
        if ok and v then return true end
    end
    return false
end

local function OnKey(eb, key)
    if not (CH:IsEnabled() and DB().editBox.arrows) then return end
    if key == "ENTER" or key == "NUMPADENTER" then
        local line = eb:GetText()
        if type(line) ~= "string" or (issecretvalue and issecretvalue(line)) then return end
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" and not SecureLine(line) and history[#history] ~= line then
            history[#history + 1] = line
            if #history > MAX_HISTORY then table.remove(history, 1) end
        end
        histIdx = 0
        return
    end
    if (key ~= "UP" and key ~= "DOWN") or IsAltKeyDown() then return end
    if Restricted() then
        if not lockNotice then
            lockNotice = true
            local cf = eb.chatFrame or DEFAULT_CHAT_FRAME
            if cf and cf.AddMessage then cf:AddMessage(GUI:Tr("GravityUI: chat recall is not available here - use Alt + Up / Down.")) end
        end
        return
    end
    if #history == 0 then return end
    if key == "UP" then
        histIdx = math.min(histIdx + 1, #history)
    else
        histIdx = math.max(histIdx - 1, 0)
    end
    eb:SetText(histIdx == 0 and "" or (history[#history - histIdx + 1] or ""))
end

-- the main chat windows' boxes only (temporary whisper windows are recycled)
local function HookKeys(eb)
    if hookedKeys[eb] then return end
    local n = tonumber((eb.GetName and eb:GetName() or ""):match("^ChatFrame(%d+)EditBox$"))
    if not n or n > (NUM_CHAT_WINDOWS or 10) then return end
    hookedKeys[eb] = true
    eb:HookScript("OnKeyDown", OnKey)
end

local function ApplyArrows(eb)
    if type(eb) ~= "table" or not eb.SetAltArrowKeyMode or not touched[eb] then return end
    local on = DB().editBox.arrows and true or false
    if on then HookKeys(eb) end
    local want = not on
    if eb.GetAltArrowKeyMode then
        local ok, cur = pcall(eb.GetAltArrowKeyMode, eb)
        if ok and cur == want then return end
    end
    pcall(eb.SetAltArrowKeyMode, eb, want)
end
CH.ApplyEditBoxArrows = ApplyArrows

local registered = false
function CH:HookEditBoxEvents()
    if registered or not EventRegistry or not EventRegistry.RegisterCallback then return end
    registered = true
    local function Focus(_, eb)
        if not CH:IsEnabled() then return end
        CH:Wake()
        if type(eb) == "table" and skins[eb] then
            UpdateVisibility(eb)
            ApplyArrows(eb)
        end
    end
    EventRegistry:RegisterCallback("ChatFrame.OnEditBoxFocusGained", Focus, CH)
    EventRegistry:RegisterCallback("ChatFrame.OnEditBoxFocusLost", Focus, CH)
    EventRegistry:RegisterCallback("ChatFrame.OnEditBoxShow", Focus, CH)
end

CH:OnPoll("editbox", function()
    for eb in pairs(skins) do
        if touched[eb] then
            UpdateVisibility(eb)
            if eb.HasFocus and eb:HasFocus() then ApplyArrows(eb) end
        end
    end
end)
