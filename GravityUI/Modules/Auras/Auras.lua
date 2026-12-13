-------------------------------------------------------------------------------
-- GravityUI - Buffs & Debuffs
-- Restyles Blizzard's player buff and debuff frames (BuffFrame / DebuffFrame,
-- Edit Mode system frames) and can position them with GravityUI's Edit Mode.
--
-- Taint rules (Midnight: aura durations / counts can be secret values that
-- only untainted Blizzard code may compute with):
--   * Blizzard renders every aura (icon, duration text, count, dispel color);
--     we never read aura data, durations or counts and never call Blizzard
--     methods on these frames.
--   * Nothing is written onto Blizzard tables: per-button state lives in a
--     weak table, extra textures are only referenced from there. Hooks use
--     hooksecurefunc / HookScript (post-hooks, Blizzard code stays secure).
--   * Styling = widget API calls only (SetFont, SetTexCoord, SetPoint on the
--     button's own regions, SetAlpha). Hook arguments are never compared
--     (they may be secret).
--   * Moving the frames happens out of combat, one frame after Blizzard
--     anchored them, relative to UIParent (no addon frame in Blizzard's
--     anchor chain). Hiding is left to Blizzard's own Edit Mode setting
--     "Visibility", which works in combat without addon code.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local T = GUI.Theme

local A = GUI:NewModule("Auras", {
    label = "Buffs & Debuffs",
    desc  = "Styles Blizzard's player buff and debuff frames.",
    key   = "auras",
    order = 90,
    enabledByDefault = true,
    liveToggle = true,
    defaults = {
        skin         = true,                     -- crop + pixel border
        crop         = true,
        borderSize   = 1,                        -- physical pixels, 0 = none
        buffBorder   = { 0, 0, 0, 1 },
        debuffBorder = { 0.50, 0.00, 0.00, 1 },
        tempBorder   = { 0.60, 0.25, 0.90, 1 },  -- weapon enchants
        dispelArt    = true,                     -- keep Blizzard's dispel-type debuff border
        noBlink      = false,                    -- no fading of expiring auras
        duration = { style = true, font = "", outline = "global", size = 11, pos = "below", offset = 0,
                     colorMode = "custom", color = { 1, 1, 1, 1 }, expiringColor = { 1, 1, 1, 1 } },
        count    = { style = true, font = "", outline = "global", size = 12, color = { 1, 1, 1, 1 },
                     point = "BOTTOMRIGHT", x = -1, y = 1 },
        move     = { buff = false, debuff = false },
    },
})

A.KINDS = {
    buff   = { global = "BuffFrame",   label = "Buffs",   mover = "Auras_Buffs",
               default = { "TOPRIGHT", "TOPRIGHT", -205, -13 } },
    debuff = { global = "DebuffFrame", label = "Debuffs", mover = "Auras_Debuffs",
               default = { "TOPRIGHT", "TOPRIGHT", -205, -150 } },
}
A.ORDER = { "buff", "debuff" }

local KINDS = A.KINDS

local function DB()
    return GUI.db.profile.auras
end
A.DB = DB

local function Frame(kind)
    local f = _G[KINDS[kind].global]
    if type(f) == "table" and f.GetObjectType then return f end
    return nil
end
A.Frame = Frame

local btnData = U.WeakTable()   -- Blizzard aura button -> our state
local gen = 1                   -- bumped on every settings change: forces a full restyle

local function BD(btn)
    local d = btnData[btn]
    if not d then
        d = {}
        btnData[btn] = d
    end
    return d
end

-------------------------------------------------------------------------------
-- Pixel border (4 textures on the button's BORDER layer: above the icon,
-- below Blizzard's count text and dispel border)
-------------------------------------------------------------------------------
local function Edges(btn, d)
    if d.edges then return d.edges end
    local e = {}
    for i = 1, 4 do
        local t = btn:CreateTexture(nil, "BORDER", nil, 7)
        t:SetTexture(GUI.Media.tex.white)
        t:SetSnapToPixelGrid(false)
        t:SetTexelSnappingBias(0)
        e[i] = t
    end
    d.edges = e
    return e
end

local function LayoutEdges(btn, icon, e, size)
    local px = GUI:Pixel(btn) * size
    local t, b, l, r = e[1], e[2], e[3], e[4]
    t:ClearAllPoints(); t:SetPoint("TOPLEFT", icon); t:SetPoint("TOPRIGHT", icon); t:SetHeight(px)
    b:ClearAllPoints(); b:SetPoint("BOTTOMLEFT", icon); b:SetPoint("BOTTOMRIGHT", icon); b:SetHeight(px)
    l:ClearAllPoints(); l:SetPoint("TOPLEFT", icon, "TOPLEFT", 0, -px); l:SetPoint("BOTTOMLEFT", icon, "BOTTOMLEFT", 0, px); l:SetWidth(px)
    r:ClearAllPoints(); r:SetPoint("TOPRIGHT", icon, "TOPRIGHT", 0, -px); r:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 0, px); r:SetWidth(px)
end

local function ShowEdges(e, shown, c)
    for i = 1, 4 do
        if shown then e[i]:SetVertexColor(c[1], c[2], c[3], c[4] or 1) end
        e[i]:SetShown(shown)
    end
end

-------------------------------------------------------------------------------
-- Texts
-------------------------------------------------------------------------------
local fontGuard = false

function A:ApplyDurationFont(fs)
    if fontGuard or not self:IsEnabled() then return end
    local c = DB().duration
    if not c.style then return end
    fontGuard = true
    T:ApplyTextFont(fs, c, c.size)
    fontGuard = false
end

local function DefaultDurationFont()
    return _G.DEFAULT_AURA_DURATION_FONT or _G.GameFontNormalSmall
end

-- duration color: "blizzard" (yellow, white when expiring) or "custom"
-- (own color + own expiring color). Blizzard re-colors on every duration
-- update through SetVertexColor; the hook passes its (plain, constant) color,
-- green 1 = Blizzard's "expiring" white, otherwise its normal yellow.
local colorGuard = false
local durExpiring = U.WeakTable()

function A:ColorDuration(fs, r, g)
    local secret = issecretvalue and issecretvalue(g)
    if not secret and g ~= nil then
        -- (a secret color - Midnight colors some durations from hidden data -
        -- keeps the expiring state as it was, but the own color still goes
        -- on: returning there left Blizzard's yellow on those durations)
        durExpiring[fs] = (type(g) == "number" and g > 0.95) and true or false
    end
    if not self:IsEnabled() then return end
    local c = DB().duration
    if c.colorMode ~= "custom" then return end
    local col = durExpiring[fs] and c.expiringColor or c.color
    if type(col) ~= "table" then return end
    colorGuard = true
    -- the font object Blizzard picks (e.g. its smaller font for long auras
    -- like "2 d") carries its own yellow text color, which the vertex color
    -- only multiplies: neutralize it, then tint
    if fs.SetTextColor then fs:SetTextColor(1, 1, 1, 1) end
    fs:SetVertexColor(col[1] or 1, col[2] or 1, col[3] or 1, col[4] or 1)
    colorGuard = false
end

-- Blizzard's own duration anchor for the container's grow direction (read
-- from plain layout booleans set by Edit Mode), plus our offset
local function PlaceDurationDefault(btn, offset)
    local dur, icon = btn.Duration, btn.Icon
    local box = btn:GetParent()
    local horizontal = not box or box.isHorizontal ~= false
    dur:ClearAllPoints()
    if horizontal then
        if box and box.addIconsToTop then
            dur:SetPoint("BOTTOM", icon, "TOP", 0, offset)
        else
            dur:SetPoint("TOP", icon, "BOTTOM", 0, -offset)
        end
    else
        if box and box.addIconsToRight then
            dur:SetPoint("LEFT", icon, "RIGHT", offset, 0)
        else
            dur:SetPoint("RIGHT", icon, "LEFT", -offset, 0)
        end
    end
end

local placeGuard = false

function A:PlaceDuration(btn, d)
    local dur, icon = btn.Duration, btn.Icon
    if not (dur and icon and dur.SetPoint) then return end
    local c = DB().duration
    local pos = self:IsEnabled() and c.pos or "below"
    local offset = self:IsEnabled() and (c.offset or 0) or 0
    if pos == "below" and offset == 0 and not d.durPlaced then return end   -- untouched Blizzard layout
    placeGuard = true
    if pos == "center" then
        dur:ClearAllPoints()
        dur:SetPoint("CENTER", icon, "CENTER", 0, offset)
        dur:SetDrawLayer("OVERLAY", 7)
    elseif pos == "inside" then
        dur:ClearAllPoints()
        dur:SetPoint("BOTTOM", icon, "BOTTOM", 0, 2 + offset)
        dur:SetDrawLayer("OVERLAY", 7)
    else
        PlaceDurationDefault(btn, offset)
        dur:SetDrawLayer("BACKGROUND", 0)
    end
    placeGuard = false
    d.durPlaced = (pos ~= "below" or offset ~= 0)
end

-------------------------------------------------------------------------------
-- No blink: expiring auras fade in and out (Blizzard sets the alpha every
-- frame from secure code); the post-hook sets it back to 1. The alpha
-- argument is never read (it may be a secret value).
-------------------------------------------------------------------------------
local alphaGuard = false
local function AlphaHook(btn)
    if alphaGuard or not A:IsEnabled() or not DB().noBlink then return end
    alphaGuard = true
    btn:SetAlpha(1)
    alphaGuard = false
end

-------------------------------------------------------------------------------
-- One button
-------------------------------------------------------------------------------
local function ButtonKind(btn, frameKind)
    local t = btn.auraType
    if t == "TempEnchant" then return "temp" end
    if t == "Debuff" or t == "DeadlyDebuff" then return "debuff" end
    if t == "Buff" then return "buff" end
    return frameKind
end

function A:StyleButton(btn, frameKind)
    if btn.isAuraAnchor then return end            -- private aura anchors (secure, plain frames)
    local icon = btn.Icon
    if not (icon and icon.SetTexCoord) then return end
    local d = BD(btn)
    local kind = ButtonKind(btn, frameKind)
    if d.gen == gen and d.kind == kind then return end
    d.gen, d.kind = gen, kind

    local db = DB()
    local on = self:IsEnabled()
    local skin = on and db.skin

    -- icon crop
    local crop = skin and db.crop
    if crop then
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    elseif d.cropped then
        icon:SetTexCoord(0, 1, 0, 1)
    end
    d.cropped = crop

    -- border
    local size = db.borderSize or 0
    if skin and size > 0 then
        local e = Edges(btn, d)
        LayoutEdges(btn, icon, e, size)
        local c = (kind == "temp" and db.tempBorder) or (kind == "debuff" and db.debuffBorder) or db.buffBorder
        ShowEdges(e, true, c)
    elseif d.edges then
        ShowEdges(d.edges, false)
    end

    -- Blizzard border art (alpha only; Blizzard keeps showing / hiding it)
    if btn.DebuffBorder then btn.DebuffBorder:SetAlpha((skin and not db.dispelArt) and 0 or 1) end
    if btn.TempEnchantBorder then btn.TempEnchantBorder:SetAlpha(skin and 0 or 1) end

    -- duration text
    local dur = btn.Duration
    if dur and dur.SetFont then
        if not d.durHooked then
            d.durHooked = true
            -- Blizzard resets the font object (Edit Mode examples, small-font thresholds)
            hooksecurefunc(dur, "SetFontObject", function(fs)
                A:ApplyDurationFont(fs)
                A:ColorDuration(fs)      -- a new font object brings its own color
            end)
            -- Blizzard colors the duration yellow / white (expiring) on every
            -- update; with a custom color we re-color right after. The color
            -- Blizzard passes is one of its constant font colors (plain).
            hooksecurefunc(dur, "SetVertexColor", function(fs, r, g)
                if colorGuard or T.restoringText then return end
                A:ColorDuration(fs, r, g)
            end)
            -- some durations (e.g. hours: "28 h") get their yellow through
            -- SetTextColor instead: same treatment
            hooksecurefunc(dur, "SetTextColor", function(fs, r, g)
                if colorGuard or T.restoringText then return end
                A:ColorDuration(fs, r, g)
            end)
            -- SetFont brings back the font object's own (yellow) text color -
            -- also from other refresh passes (theme / scale): re-color right
            -- after, like GravityUI v1 did
            hooksecurefunc(dur, "SetFont", function(fs)
                if colorGuard or T.restoringText then return end
                A:ColorDuration(fs)
            end)
            if _G.SMALLER_AURA_DURATION_FONT_MIN_THRESHOLD then
                hooksecurefunc(dur, "SetPoint", function()
                    if not placeGuard and d.durPlaced then A:PlaceDuration(btn, d) end
                end)
            end
        end
        if on and db.duration.style then
            self:ApplyDurationFont(dur)
            d.durStyled = true
        elseif d.durStyled then
            d.durStyled = false
            local fo = DefaultDurationFont()
            if fo then dur:SetFontObject(fo) end
        end
        self:ColorDuration(dur)
        self:PlaceDuration(btn, d)
    end

    -- count text (Blizzard never re-anchors or re-fonts it after creation)
    local cnt = btn.Count
    if cnt and cnt.SetFont then
        local c = db.count
        if on and c.style then
            T:ApplyTextFont(cnt, c, c.size, "OUTLINE")
            local col = c.color
            cnt:SetTextColor(col[1], col[2], col[3], col[4] or 1)
            cnt:ClearAllPoints()
            cnt:SetPoint(c.point or "BOTTOMRIGHT", icon, c.point or "BOTTOMRIGHT", c.x or 0, c.y or 0)
            d.countStyled = true
        elseif d.countStyled then
            d.countStyled = false
            if _G.NumberFontNormal then cnt:SetFontObject(_G.NumberFontNormal) end
            cnt:SetTextColor(1, 1, 1, 1)
            cnt:ClearAllPoints()
            cnt:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -2, 2)
        end
    end

    -- no blink
    if on and db.noBlink then
        if not d.alphaHooked then
            d.alphaHooked = true
            hooksecurefunc(btn, "SetAlpha", AlphaHook)
        end
        AlphaHook(btn)
    end
end

function A:StyleFrame(kind)
    local f = Frame(kind)
    local list = f and f.auraFrames
    if type(list) ~= "table" then return end
    for _, btn in ipairs(list) do
        if type(btn) == "table" and btn.GetObjectType then
            self:StyleButton(btn, kind)
        end
    end
end

function A:StyleAll()
    gen = gen + 1
    for _, kind in ipairs(self.ORDER) do self:StyleFrame(kind) end
end

-- after Blizzard's grid layout: durations were re-anchored, icon scale may differ
function A:RelayoutFrame(kind)
    local f = Frame(kind)
    local list = f and f.auraFrames
    if type(list) ~= "table" then return end
    local size = DB().borderSize or 0
    for _, btn in ipairs(list) do
        local d = btnData[btn]
        if d then
            self:PlaceDuration(btn, d)
            if d.edges and d.edges[1]:IsShown() and size > 0 then LayoutEdges(btn, btn.Icon, d.edges, size) end
        end
    end
end

-------------------------------------------------------------------------------
-- Position (GravityUI Edit Mode)
-------------------------------------------------------------------------------
-- corner the icons grow away from (stays fixed when the frame resizes)
local function Origin(f)
    local box = f.AuraContainer
    local top = box and box.addIconsToTop
    local right = box and box.addIconsToRight
    return (top and "BOTTOM" or "TOP") .. (right and "LEFT" or "RIGHT")
end

-- a frame's corner in screen pixels
local function Corner(frame, point)
    local l, b, w, h = frame:GetRect()
    if not l then return nil end
    local s = frame:GetEffectiveScale()
    local x = point:find("LEFT") and l or (point:find("RIGHT") and (l + w)) or (l + w / 2)
    local y = point:find("TOP") and (b + h) or (point:find("BOTTOM") and b) or (b + h / 2)
    return x * s, y * s
end

local function FrameSize(f)
    local w, h = f:GetSize()
    return math.max(30, U.Round(w or 0)), math.max(30, U.Round(h or 0))
end

function A:MoveEnabled(kind)
    return self:IsEnabled() and DB().move[kind] and Frame(kind) ~= nil
end

local moveGuard = {}
local moved = {}   -- kind -> true while the frame sits at our position

function A:ApplyPosition(kind)
    if not self:MoveEnabled(kind) then return end
    local holder = GUI:GetMover(KINDS[kind].mover)
    if not holder then return end
    GUI:RunOOC(function()
        local f = Frame(kind)
        if not (f and A:MoveEnabled(kind)) then return end
        local point = Origin(f)
        local hx, hy = Corner(holder, point)
        if not hx then return end
        local s = f:GetEffectiveScale()
        if not s or s == 0 then return end
        moveGuard[kind] = true
        f:ClearAllPoints()
        f:SetPoint(point, UIParent, "BOTTOMLEFT", hx / s, hy / s)
        moveGuard[kind] = false
        moved[kind] = true
    end, "auras:pos:" .. kind)
end

-- first time: put the mover where the frame is now, so nothing jumps
local function CaptureIntoMover(kind)
    local key = KINDS[kind].mover
    if GUI.db.profile.movers[key] then return end
    local f = Frame(kind)
    local point = Origin(f)
    local fx, fy = Corner(f, point)
    local ux, uy = Corner(UIParent, point)
    if not (fx and ux) then return end
    local us = UIParent:GetEffectiveScale()
    GUI:SetMoverPosition(key, {
        point = point, relPoint = point, rel = "UIParent",
        x = (fx - ux) / us, y = (fy - uy) / us, auto = false,
    })
end

function A:SetupMover(kind)
    local info = KINDS[kind]
    local f = Frame(kind)
    if not f then return end
    local on = self:MoveEnabled(kind)
    if not GUI:GetMover(info.mover) then
        if not on then return end          -- created on first use only
        local w, h = FrameSize(f)
        GUI:CreateMover(info.mover, info.label, w, h, info.default)
        local O = GUI.AuraOptions
        if O and O.EditTabs then GUI:SetMoverSettings(info.mover, O.EditTabs(kind)) end
    end
    GUI:SetMoverEnabled(info.mover, on)
    if on then
        -- Blizzard frame positioned by coordinates (not anchored to the holder):
        -- register it so the Edit Mode "Show" filter fades it out with the element
        if GUI.SetMoverContent then GUI:SetMoverContent(info.mover, f) end
        local w, h = FrameSize(f)
        GUI:SetMoverSize(info.mover, w, h)
        CaptureIntoMover(kind)
        self:ApplyPosition(kind)
    end
end

-- back to the position saved in Blizzard's Edit Mode layout
function A:RestoreBlizzardPosition(kind)
    local f = Frame(kind)
    if not f then return end
    moved[kind] = nil
    GUI:RunOOC(function()
        local info = f.systemInfo
        local a = type(info) == "table" and info.anchorInfo
        local rel = a and (type(a.relativeTo) == "string" and _G[a.relativeTo] or a.relativeTo)
        if not (a and a.point and rel) then
            GUI:Print("Reload the UI to return the " .. KINDS[kind].label:lower() .. " to Blizzard's Edit Mode position.")
            return
        end
        moveGuard[kind] = true
        local ok = pcall(function()
            f:ClearAllPoints()
            f:SetPoint(a.point, rel, a.relativePoint or a.point, a.offsetX or 0, a.offsetY or 0)
        end)
        moveGuard[kind] = false
        if not ok then
            GUI:Print("Reload the UI to return the " .. KINDS[kind].label:lower() .. " to Blizzard's Edit Mode position.")
        end
    end, "auras:pos:" .. kind)
end

function A:SetMoveEnabled(kind, enabled)
    DB().move[kind] = enabled and true or false
    self:SetupMover(kind)
    if not enabled then self:RestoreBlizzardPosition(kind) end
end

-------------------------------------------------------------------------------
-- Hooks (installed once; every hook checks the module state)
-------------------------------------------------------------------------------
local hookedFrames = {}
local queued = {}

local function QueueReposition(kind)
    if moveGuard[kind] or queued[kind] or not A:MoveEnabled(kind) then return end
    queued[kind] = true
    -- one frame later: never re-anchor inside Blizzard's own layout pass
    C_Timer.After(0, function()
        queued[kind] = nil
        A:ApplyPosition(kind)
    end)
end

local function HookFrame(kind)
    local f = Frame(kind)
    if not f or hookedFrames[kind] then return end
    hookedFrames[kind] = true
    local function restyle()
        if A:IsEnabled() then A:StyleFrame(kind) end
    end
    if type(f.UpdateAuraButtons) == "function" then hooksecurefunc(f, "UpdateAuraButtons", restyle) end
    if type(f.UpdateGridLayout) == "function" then
        -- Edit Mode settings (icon size, direction, ...) re-anchor durations and resize icons
        hooksecurefunc(f, "UpdateGridLayout", function()
            if A:IsEnabled() then A:RelayoutFrame(kind) end
        end)
    end
    hooksecurefunc(f, "SetPoint", function() QueueReposition(kind) end)
    f:HookScript("OnSizeChanged", function()
        if not A:MoveEnabled(kind) then return end
        local w, h = FrameSize(f)
        GUI:SetMoverSize(KINDS[kind].mover, w, h)
        QueueReposition(kind)
    end)
end

local editModeHooked = false
local function HookEditMode()
    local em = _G.EditModeManagerFrame
    if editModeHooked or not em then return end
    editModeHooked = true
    hooksecurefunc(em, "Hide", function()
        C_Timer.After(0.1, function()
            for _, kind in ipairs(A.ORDER) do QueueReposition(kind) end
        end)
    end)
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
-- settings changed (options window / Edit Mode panel)
function A:Refresh()
    if not GUI.db then return end
    self:StyleAll()
    for _, kind in ipairs(self.ORDER) do
        self:SetupMover(kind)
        -- profile switch / section reset turned moving off: back to Blizzard's position
        if moved[kind] and not self:MoveEnabled(kind) then self:RestoreBlizzardPosition(kind) end
    end
end

function A:OnEnable()
    for _, kind in ipairs(self.ORDER) do HookFrame(kind) end
    HookEditMode()
    self:Refresh()
    -- fresh login: fonts and font colors settle late (see Theme: login texts);
    -- once everything is loaded the buttons get their look once more
    self:RegisterEvent("PLAYER_ENTERING_WORLD", function(_, _, isInitialLogin)
        if not isInitialLogin then return end
        C_Timer.After(6, function() if A:IsEnabled() then A:StyleAll() end end)
    end)
end

function A:OnDisable()
    self:StyleAll()   -- module is off: every button goes back to Blizzard's look
    for _, kind in ipairs(self.ORDER) do
        local info = KINDS[kind]
        if GUI:GetMover(info.mover) then GUI:SetMoverEnabled(info.mover, false) end
        if DB().move[kind] then self:RestoreBlizzardPosition(kind) end
    end
end

function A:OnProfileChanged()
    self:Refresh()
end

GUI:On("MOVER_MOVED", A, function(_, _, key)
    for _, kind in ipairs(A.ORDER) do
        if KINDS[kind].mover == key then QueueReposition(kind) end
    end
end)

-- theme font / outline changed, or the UI scale changed (it re-runs the theme):
-- texts and pixel borders are rebuilt
GUI:On("THEME_CHANGED", A, function()
    if A:IsEnabled() then A:StyleAll() end
end)

-- UI scale changed: positions are recalculated
GUI:On("UI_SCALE_APPLIED", A, function()
    if not A:IsEnabled() then return end
    for _, kind in ipairs(A.ORDER) do A:SetupMover(kind) end
end)

GUI:On("PROFILE_SECTION_RESET", A, function(_, _, key)
    if key == "auras" and A:IsEnabled() then A:Refresh() end
end)

-- Edit Mode "Elements" list: "Move with GravityUI" per kind can be switched there
if GUI.RegisterOptionalMover then
    for _, kind in ipairs(A.ORDER) do
        local info = KINDS[kind]
        GUI:RegisterOptionalMover({
            position = true, key = info.mover, label = info.label, page = "auras",
            desc = "Blizzard's " .. info.label:lower() .. " follow this element instead of Blizzard's Edit Mode.",
            isEnabled = function() return DB().move[kind] and true or false end,
            setEnabled = function(on) A:SetMoveEnabled(kind, on) end,
            isAvailable = function()
                if not A:IsEnabled() then return false, "Module Buffs & Debuffs is off" end
                return true
            end,
        })
    end
end
