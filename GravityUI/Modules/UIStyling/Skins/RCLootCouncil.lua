-------------------------------------------------------------------------------
-- GravityUI - UI Styling: RCLootCouncil
--
-- RCLootCouncil builds its windows through its own small UI library
-- (RCLootCouncil.UI:New / :NewNamed) and keeps a list of every element it
-- created. We hook those two functions (hooksecurefunc - nothing replaced) and
-- style the new elements one frame later:
--   * RCFrame  window content: flat window box (accent line, shadow); its own
--              backdrop removed. Title tab: flat panel backdrop, theme font in
--              the accent color (the loot frame's note boxes copy this
--              backdrop, so they turn flat as well)
--   * RCButton flat GravityUI buttons
--   * LibST    tables: flat inset background, theme font in the column
--              headers, slim scroll bar with an accent thumb
-- RCLootCouncil re-applies its own skin through frame:Update / st:SetBackdrop
-- (skin changes in its options): both are post-hooked, so our look stays.
-- Turning the skin off restores the tracked changes and lets RCLootCouncil
-- apply its own skin again (UpdateFrames). Its skin setting is not changed.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme

local WHITE = GUI.Media.tex.white
local SKIN

local frameHooked = U.WeakTable()     -- RCFrame -> true (Update post-hooked)
local tableHooked = U.WeakTable()     -- LibST   -> true (SetBackdrop post-hooked)
local scrollParts = U.WeakTable()     -- scroll bar -> { track, thumb, up = {..}, down = {..} }
local apiHooked = false
local queued = false

local function RC()
    local AceAddon = LibStub and LibStub("AceAddon-3.0", true)
    local rc = AceAddon and AceAddon:GetAddon("RCLootCouncil", true)
    if type(rc) == "table" and type(rc.UI) == "table" then return rc end
    return nil
end

local function Active() return SKIN and SKIN:IsActive() end

local function Created(rc, kind)
    local ok, list = pcall(rc.UI.GetCreatedFramesOfType, rc.UI, kind)
    return (ok and type(list) == "table") and list or {}
end

-- flat backdrop on one of RCLootCouncil's own BackdropTemplate frames
local function FlatBackdrop(frame, bgKey, bgAlpha)
    if not (frame and frame.SetBackdrop) then return end
    local px = GUI:Pixel(frame)
    pcall(frame.SetBackdrop, frame, {
        bgFile = WHITE, edgeFile = WHITE, edgeSize = px,
        insets = { left = px, right = px, top = px, bottom = px },
    })
    local r, g, b = T:Color(bgKey or "panel")
    pcall(frame.SetBackdropColor, frame, r, g, b, bgAlpha or 0.95)
    pcall(frame.SetBackdropBorderColor, frame, T:Color("border"))
end

local function AccentColor()
    local r, g, b = T:Accent()
    return { r, g, b, 1 }
end

-------------------------------------------------------------------------------
-- Windows (RCFrame)
-------------------------------------------------------------------------------
local function StyleFrame(skin, f)
    if not (US.Usable(f) and f.content and f.title) then return end
    local c, tf = f.content, f.title
    -- content: our window box instead of RCLootCouncil's backdrop
    if c.SetBackdrop then pcall(c.SetBackdrop, c, nil) end
    skin:Box(c, { kind = "window", title = false })
    -- title tab: flat panel (kept as a backdrop: other parts copy it)
    FlatBackdrop(tf, "panel", 1)
    if tf.text then skin:Text(tf.text, { color = AccentColor() }) end
end

-------------------------------------------------------------------------------
-- Buttons (RCButton: UIPanelButtonTemplate)
-------------------------------------------------------------------------------
local function StyleButton(skin, b)
    if US.Usable(b) then skin:Button(b, { size = 12 }) end
end

-------------------------------------------------------------------------------
-- Tables (LibST)
-------------------------------------------------------------------------------
local function Chevron(skin, btn, up)
    local parts = { btn:CreateTexture(nil, "OVERLAY", nil, 7), btn:CreateTexture(nil, "OVERLAY", nil, 7) }
    for i, tex in ipairs(parts) do
        tex:SetTexture(WHITE)
        tex:SetSize(6, 1.5)
        tex:SetRotation(math.rad((up and 40 or -40) * (i == 1 and 1 or -1)))
        tex:SetPoint("CENTER", btn, "CENTER", i == 1 and -2 or 2, 0)
    end
    return parts
end

-- FauxScrollFrame scroll bar (UIPanelScrollBarTemplate): slim track, accent thumb
local function StyleScrollBar(skin, sb)
    if not US.Usable(sb) then return end
    if sb.Track then skin:ScrollBar(sb) return end   -- a modern scroll bar
    local name = sb.GetName and sb:GetName()
    local up = sb.ScrollUpButton or (name and _G[name .. "ScrollUpButton"])
    local down = sb.ScrollDownButton or (name and _G[name .. "ScrollDownButton"])
    local thumb = sb.GetThumbTexture and sb:GetThumbTexture()
    skin:FadeRegions(sb, { keepFaded = true })
    local p = scrollParts[sb]
    if not p then
        p = { track = sb:CreateTexture(nil, "BACKGROUND", nil, 1), thumb = sb:CreateTexture(nil, "OVERLAY", nil, 6) }
        p.track:SetTexture(WHITE)
        p.thumb:SetTexture(WHITE)
        if US.Usable(up) then p.up = Chevron(skin, up, true) end
        if US.Usable(down) then p.down = Chevron(skin, down, false) end
        scrollParts[sb] = p
    end
    skin:Own(p.track, p.thumb)
    p.track:ClearAllPoints()
    p.track:SetPoint("TOPLEFT", sb, "TOPLEFT", 5, 0)
    p.track:SetPoint("BOTTOMRIGHT", sb, "BOTTOMRIGHT", -5, 0)
    p.track:SetVertexColor(0, 0, 0, 0.35)
    p.track:Show()
    if thumb then
        p.thumb:ClearAllPoints()
        p.thumb:SetPoint("TOPLEFT", thumb, "TOPLEFT", 5, -2)
        p.thumb:SetPoint("BOTTOMRIGHT", thumb, "BOTTOMRIGHT", -5, 2)
        local r, g, b = T:Accent()
        p.thumb:SetVertexColor(r, g, b, 0.85)
        p.thumb:Show()
    end
    for _, btn in ipairs({ up, down }) do
        if US.Usable(btn) then skin:Button(btn, { noFont = true }) end
    end
    local dr, dg, db = T:Color("textDim")
    for _, set in ipairs({ p.up or {}, p.down or {} }) do
        skin:Own(set[1], set[2])
        for _, tex in ipairs(set) do tex:SetVertexColor(dr, dg, db, 1); tex:Show() end
    end
end

local function StyleTable(skin, st)
    local f = type(st) == "table" and st.frame
    if not US.Usable(f) then return end
    FlatBackdrop(f, "bg", 0.6)
    local name = f.GetName and f:GetName()
    -- lib-st's own scroll trough (dark strip + 1 px line)
    for _, suffix in ipairs({ "ScrollTrough", "ScrollTroughBorder" }) do
        local tr = name and _G[name .. suffix]
        if US.Usable(tr) and tr.background then skin:Fade(tr.background) end
    end
    local sf = st.scrollframe
    local sfName = sf and sf.GetName and sf:GetName()
    local sb = (sf and sf.ScrollBar) or (sfName and _G[sfName .. "ScrollBar"])
    StyleScrollBar(skin, sb)
    -- column headers: theme font
    local head = st.head
    if type(head) == "table" and type(head.cols) == "table" then
        for _, col in ipairs(head.cols) do
            local fs = col.GetFontString and col:GetFontString()
            if fs then skin:Text(fs, { color = AccentColor() }) end
        end
    end
end

-------------------------------------------------------------------------------
-- Pass over everything RCLootCouncil created
-------------------------------------------------------------------------------
local function StyleAll()
    queued = false
    if not Active() then return end
    local rc = RC()
    if not rc then return end
    local skin = SKIN
    for _, f in pairs(Created(rc, "RCFrame")) do
        if not frameHooked[f] and type(f.Update) == "function" then
            frameHooked[f] = true
            hooksecurefunc(f, "Update", function(frame)
                if Active() then skin:Safe(StyleFrame, skin, frame) end
            end)
        end
        skin:Safe(StyleFrame, skin, f)
    end
    for _, b in pairs(Created(rc, "RCButton")) do skin:Safe(StyleButton, skin, b) end
    for _, st in pairs(Created(rc, "LibST")) do
        if not tableHooked[st] and type(st.SetBackdrop) == "function" then
            tableHooked[st] = true
            hooksecurefunc(st, "SetBackdrop", function(t)
                if Active() then skin:Safe(StyleTable, skin, t) end
            end)
        end
        skin:Safe(StyleTable, skin, st)
    end
end

-- new elements: styled one frame later, once per frame however many arrive
local function Queue()
    if queued or not Active() then return end
    queued = true
    C_Timer.After(0, StyleAll)
end

local function HookAPI()
    if apiHooked then return true end
    local rc = RC()
    if not rc then return false end
    apiHooked = true
    if type(rc.UI.New) == "function" then hooksecurefunc(rc.UI, "New", Queue) end
    if type(rc.UI.NewNamed) == "function" then hooksecurefunc(rc.UI, "NewNamed", Queue) end
    -- its own skin was (re)applied to every frame: ours goes on top again
    if type(rc.UpdateFrames) == "function" then hooksecurefunc(rc, "UpdateFrames", Queue) end
    return true
end

SKIN = US:RegisterSkin({
    key = "rclootcouncil", label = "RCLootCouncil", order = 92,
    desc = "RCLootCouncil windows in the GravityUI look: flat windows with the accent line, flat buttons, tables with a slim scroll bar.",
    group = "windows",
    addon = "RCLootCouncil",
    default = "gravity",
    note = "RCLootCouncil's own skin setting (/rc > Appearance) stays as it is and comes back when this is turned off. "
        .. "Its options page in the game's AddOns settings is not styled.",

    setup = function() HookAPI() end,
    apply = function()
        if HookAPI() then StyleAll() end
    end,
    restore = function()
        -- tracked boxes / fonts / faded art are back; RCLootCouncil paints
        -- its own backdrops again
        local rc = RC()
        if rc and type(rc.UpdateFrames) == "function" then pcall(rc.UpdateFrames, rc) end
    end,
})
