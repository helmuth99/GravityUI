-------------------------------------------------------------------------------
-- GravityUI - Chat: tabs
--
-- The visible tabs are own frames ("faces"); Blizzard's tabs stay the click
-- targets (select, drag, right-click menu, docking stay Blizzard's secure
-- hardware events) and are made invisible:
--   * every texture region of a tab at alpha 0, its text at alpha 0; the
--     new-message glow and the flash frame play alpha animations, so their
--     texture files are cleared instead (restored later)
--   * the dock frame itself keeps its alpha: Blizzard parents the combat log
--     filter bar (CombatLogQuickButtonFrame_Custom) to the combat log tab
--
-- Compact layout (like v1): docked tabs sit flush on the chat box, left
-- aligned, as wide as their text plus padding. The poll loop - own
-- execution, never inside Blizzard's dock code - re-anchors each docked tab
-- relative to the main chat window and sizes it to its face. Tabs have no
-- size scripts, so this runs no Blizzard code; Blizzard's own dock layout
-- (on selection / docking) is simply corrected again a tick later, while
-- the tabs are invisible anyway. No field is written; the only hooks are
-- HookScript on the tabs (hover / click / show / hide) that set a flag for
-- the next fast tick. Work split (see the poll loop in Chat.lua):
--   fast  dock watchdog (one anchor read: Blizzard's dock pass re-anchors
--         the first docked tab too), alert line pulse, auto hide fade, full
--         pass after a hook / watchdog hit
--   slow  state check per tab (text, selection, unread, hover) + layout
--   scan  full pass incl. Blizzard's art and text widths
-- Whisper tabs carry secret names: their text is shown but never measured
-- (fixed width, like Blizzard does).
--
-- Styles:
--   modern   flat dark tabs, an accent line over the active tab (default)
--   button   boxed tabs, the active one bordered in the active color
--   blizzard Blizzard's own tabs
-------------------------------------------------------------------------------
local _, GUI = ...
local CH = GUI:GetModule("Chat")
if not CH then return end

local U = GUI.Utils
local DB = CH.DB
local issecretvalue = CH.issecretvalue

local PAD = 12               -- text padding on each side
local MIN_W, SECRET_W = 40, 90
local TAB_Y = 2              -- tab bottom = chat box top (box is 2 above the window)
local BOX_X = -8             -- box left edge relative to the window

local root, clip             -- own containers: all faces / faces of scrolling dock tabs
local faces = U.WeakTable()          -- Blizzard tab -> face
local regionsHidden = U.WeakTable()  -- region -> true (alpha set to 0)
local texCleared = U.WeakTable()     -- texture -> { file } | { atlas }
local moved = U.WeakTable()          -- Blizzard tab -> { w = original width }
local hooked = U.WeakTable()         -- Blizzard tab -> true (HookScript done)
local pulsing = U.WeakTable()        -- face -> true (unread line pulses)
local tabsAlpha, autoAlpha = 1, 1
local rootAlpha                      -- last alpha set on root
local tabsDirty = true               -- full pass (incl. art) on the next fast tick

local function Style()
    if not CH:IsEnabled() or CH:Blocked() then return "blizzard" end
    return DB().tabs.style or "modern"
end

local function Active()
    return Style() ~= "blizzard"
end

-------------------------------------------------------------------------------
-- Containers
-------------------------------------------------------------------------------
local function EnsureRoot()
    if root then return end
    root = CreateFrame("Frame", "GravityUI_ChatTabs", UIParent)
    root:SetAllPoints(UIParent)
    root:SetFrameStrata("MEDIUM")     -- Blizzard's tabs are MEDIUM too
    root:EnableMouse(false)
    -- dynamic dock tabs scroll inside the dock's scroll frame: same clipping
    clip = CreateFrame("Frame", nil, root)
    clip:SetClipsChildren(true)
    clip:EnableMouse(false)
end

local function PlaceClip()
    local dock = CH.Dock()
    local sf = dock and dock.scrollFrame
    clip:ClearAllPoints()
    if sf then
        clip:SetPoint("TOPLEFT", sf, "TOPLEFT", 0, 12)
        clip:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", 0, -8)
    else
        clip:SetAllPoints(root)
    end
end

-------------------------------------------------------------------------------
-- Faces: box (background / border) below, text + accent line above it
-------------------------------------------------------------------------------
local function NewFace()
    local f = CreateFrame("Frame", nil, root)
    f:EnableMouse(false)
    f.box = CreateFrame("Frame", nil, f)
    f.box:EnableMouse(false)
    GUI:CreateBackdrop(f.box)
    -- child frames draw above their parent: text and line get their own
    -- frame above the box, or the box background would cover them
    f.top = CreateFrame("Frame", nil, f)
    f.top:EnableMouse(false)
    f.top:SetAllPoints(f)
    f.top:SetFrameLevel(f.box:GetFrameLevel() + 2)
    f.line = f.top:CreateTexture(nil, "OVERLAY", nil, 6)
    f.line:SetTexture(GUI.Media.tex.white)
    f.text = f.top:CreateFontString(nil, "OVERLAY")
    f.text:SetJustifyH("CENTER")
    f.text:SetJustifyV("MIDDLE")
    f.text:SetWordWrap(false)
    f.parentRef = root                -- parent we set (no GetParent per tick)
    return f
end

local function Layout(face, tab)
    local d = DB().tabs
    face:ClearAllPoints()
    face:SetPoint("TOPLEFT", tab, "TOPLEFT", 0, 0)
    face:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
    face.top:SetFrameLevel(face.box:GetFrameLevel() + 2)
    face.box:ClearAllPoints()
    face.box:SetPoint("TOPLEFT", face, "TOPLEFT", 0, -4)
    face.box:SetPoint("BOTTOMRIGHT", face, "BOTTOMRIGHT", 0, 0)
    face.text:ClearAllPoints()
    face.text:SetPoint("LEFT", face.box, "LEFT", 4, 0)
    face.text:SetPoint("RIGHT", face.box, "RIGHT", -4, 0)
    local px = GUI:Pixel(face) * math.max(1, d.line.size or 2)
    face.line:ClearAllPoints()
    if d.line.position == "bottom" then
        face.line:SetPoint("BOTTOMLEFT", face.box, "BOTTOMLEFT", 0, 0)
        face.line:SetPoint("BOTTOMRIGHT", face.box, "BOTTOMRIGHT", 0, 0)
    else
        face.line:SetPoint("TOPLEFT", face.box, "TOPLEFT", 0, 0)
        face.line:SetPoint("TOPRIGHT", face.box, "TOPRIGHT", 0, 0)
    end
    face.line:SetHeight(px)
    local path, size, flags = CH.Font(d.font)
    face.text:SetFont(path, size, flags)
    face.text:SetShadowColor(0, 0, 0, 0.9)
    face.text:SetShadowOffset(1, -1)
    face.state = nil
    face.w = nil                      -- font changed: measure again
end

local function TabText(tab)
    local fs = tab.Text or _G[(tab:GetName() or "") .. "Text"]
    if fs and fs.GetText then return fs:GetText() end
    return nil
end

-------------------------------------------------------------------------------
-- Blizzard's tab art: invisible (alpha 0; animated parts: texture cleared)
-------------------------------------------------------------------------------
local function ClearTexture(tex)
    if not tex or texCleared[tex] or not tex.GetTexture then return end
    local atlas = tex.GetAtlas and tex:GetAtlas()
    texCleared[tex] = atlas and { atlas = atlas } or { file = tex:GetTexture() }
    tex:SetTexture(nil)
end

-- region lists walked as varargs (no table per tab and poll tick)
local function HideRegions(...)
    for i = 1, select("#", ...) do
        local r = select(i, ...)
        if r.SetAlpha and r:GetAlpha() > 0 then
            regionsHidden[r] = true
            r:SetAlpha(0)
        end
    end
end

local function ClearTextures(...)
    for i = 1, select("#", ...) do
        local r = select(i, ...)
        if r.GetObjectType and r:GetObjectType() == "Texture" then ClearTexture(r) end
    end
end

local function HideTabArt(tab)
    HideRegions(tab:GetRegions())
    local fs = tab.Text
    if fs and fs:GetAlpha() > 0 then
        regionsHidden[fs] = true
        fs:SetAlpha(0)
    end
    -- alpha animations would show these again
    ClearTexture(tab.glow)
    local flash = _G[(tab:GetName() or "") .. "Flash"]
    if flash and flash.GetRegions then ClearTextures(flash:GetRegions()) end
end

local function ShowTabArt()
    for r in pairs(regionsHidden) do
        regionsHidden[r] = nil
        r:SetAlpha(1)
    end
    for tex, o in pairs(texCleared) do
        texCleared[tex] = nil
        if o.atlas then tex:SetAtlas(o.atlas) elseif o.file then tex:SetTexture(o.file) end
    end
end

-------------------------------------------------------------------------------
-- Paint a face for its state (only when the state changed)
-------------------------------------------------------------------------------
local function ActiveColor()
    local d = DB().tabs
    return CH.ModeColor(d.activeColor, d.custom)
end

-- returns true when the face was repainted (state changed); the unread
-- line pulse runs separately (Pulse) instead of repainting every tick
local function Paint(face, selected, hover, alert, pulse)
    local d = DB().tabs
    local style = d.style
    local key = (selected and 1 or 0) + (hover and 2 or 0) + (alert and 4 or 0)   -- number: no string concat
    if face.state == key then return false end
    face.state = key
    pulsing[face] = nil

    local ar, ag, ab = ActiveColor()
    local box = face.box
    local tr, tg, tb = 1, 1, 1
    local lineA = 0
    local activeText = d.activeText or "auto"

    if style == "button" then
        local bgA, borderA, br, bgc, bb = 0, 0, 0, 0, 0
        if selected then
            face:SetAlpha(d.activeAlpha or 0.9)
            if d.noBackground then
                bgA = 0
            elseif d.noBox then
                bgA = 0.3
            else
                bgA, borderA = 0.8, 1
                br, bgc, bb = ar, ag, ab
            end
            if activeText ~= "white" then tr, tg, tb = ar, ag, ab end
        elseif hover then
            face:SetAlpha(math.min(1, (d.inactiveAlpha or 0.7) + 0.2))
            if not d.noBackground then bgA, borderA, br, bgc, bb = 0.5, 1, 0.5, 0.5, 0.5 end
        else
            face:SetAlpha(d.inactiveAlpha or 0.7)
            if not d.noBackground then bgA = 0.3 end
            if alert then tr, tg, tb = ar, ag, ab end
        end
        GUI:SetBackdropColor(box, 0.1, 0.1, 0.1, bgA)
        GUI:SetBorderSize(box, borderA > 0 and 1 or 0)
        GUI:SetBorderColor(box, br, bgc, bb, borderA)
    else
        -- modern: dark flat tabs, accent line over the active one
        local r, g, b = CH.Color(d.bg, { 0.08, 0.08, 0.10 })
        local bgA
        face:SetAlpha(1)
        if selected then
            bgA = d.activeAlpha or 0.9
            lineA = 1
            if activeText == "color" then tr, tg, tb = ar, ag, ab end
        elseif hover then
            r, g, b = math.min(1, r * 1.5), math.min(1, g * 1.5), math.min(1, b * 1.5)
            bgA = 0.8
            lineA = 0.5
        else
            bgA = (d.inactiveAlpha or 0.7) * 0.8
            tr, tg, tb = CH.Color(d.inactiveText, { 0.75, 0.75, 0.75 })
            if alert then
                tr, tg, tb = ar, ag, ab
                lineA = 0.25 + 0.45 * pulse
                if d.line.show ~= false then
                    pulsing[face] = true
                    face.pr, face.pg, face.pb = ar, ag, ab
                end
            end
        end
        if d.noBackground then bgA = 0 end
        GUI:SetBackdropColor(box, r, g, b, bgA)
        GUI:SetBorderSize(box, 0)
    end

    if style ~= "button" and d.line.show ~= false and lineA > 0 then
        face.line:SetVertexColor(ar, ag, ab, lineA)
        face.line:Show()
    else
        face.line:Hide()
    end
    face.text:SetTextColor(tr, tg, tb, 1)
    return true
end

-- unread line pulse (fast lane, only while a tab is alerting)
local function Pulse()
    if not next(pulsing) then return end
    local a = 0.25 + 0.45 * (0.5 + 0.5 * math.sin(GetTime() * 4))
    for face in pairs(pulsing) do
        face.line:SetVertexColor(face.pr, face.pg, face.pb, a)
    end
end

-------------------------------------------------------------------------------
-- Update every tab (poll + skin pass)
-------------------------------------------------------------------------------
local function IsAlerting(tab)
    local util = ChatFrameUtil
    if util and util.IsTabAlerting then
        local ok, res = pcall(util.IsTabAlerting, tab)
        return ok and res and true or false
    end
    return false
end

-- hover / click / show / hide on a Blizzard tab: full pass on the next fast
-- tick (the hook itself only sets flags)
local function MarkDirty()
    tabsDirty = true
    CH.InvalidateHover()
    CH:Hot()
end

local TAB_SCRIPTS = { "OnEnter", "OnLeave", "OnClick", "OnShow", "OnHide", "OnDragStop" }
local function HookTab(tab)
    if hooked[tab] or not tab.HookScript then return end
    hooked[tab] = true
    for _, script in ipairs(TAB_SCRIPTS) do
        if tab.HasScript and tab:HasScript(script) then pcall(tab.HookScript, tab, script, MarkDirty) end
    end
end

local function FaceOf(tab)
    local face = faces[tab]
    if not face then
        face = NewFace()
        faces[tab] = face
        Layout(face, tab)
        face.needArt = true
        HookTab(tab)
    end
    return face
end

-- selected dock window, read once per pass (was once per tab)
local function SelectedWindow()
    local dock = CH.Dock()
    if dock and FCFDock_GetSelectedWindow then
        local ok, sel = pcall(FCFDock_GetSelectedWindow, dock)
        if ok then return sel end
    end
    return SELECTED_CHAT_FRAME
end

-- art: also walk Blizzard's tab art (full passes); otherwise it is only
-- re-hidden when the tab's state / visibility / parent changed
local function UpdateTab(cf, selWin, art)
    local tab = CH.TabOf(cf)
    if not tab then return end
    local face = FaceOf(tab)
    if face.needArt then
        face.needArt = nil
        art = true
    end
    -- dynamic dock tabs scroll (clipped like Blizzard's), the rest is free
    local docked = CH.IsDocked(cf)
    local parent = (docked and not cf.isStaticDocked) and clip or root
    if face.parentRef ~= parent then
        face:SetParent(parent)
        face.parentRef = parent
        Layout(face, tab)
        art = true
    end

    local visible = tab:IsVisible() and true or false
    if face.wasVisible ~= visible then
        face.wasVisible = visible
        art = true
    end
    if art then HideTabArt(tab) end

    if not visible then
        if face:IsShown() then face:Hide() end
        face.state = nil              -- repaint (and pulse again) when shown
        pulsing[face] = nil
        return
    end
    if not face:IsShown() then face:Show() end

    -- text: secret names (whisper tabs) are shown, never compared / measured
    local text = TabText(tab)
    if text ~= nil and issecretvalue(text) then
        face.text:SetText(text)
        face.lastText = nil
        face.secret = true
    else
        face.secret = false
        if face.lastText ~= text then
            face.lastText = text
            face.text:SetText(text or "")
            face.w = nil
        end
    end

    local selected = (not docked) or selWin == cf
    local hover = tab:IsMouseOver()
    local alert = (not selected) and (not DB().tabs.noFlash) and IsAlerting(tab)
    local pulse = 0.5 + 0.5 * math.sin(GetTime() * 4)
    -- a state change is also when Blizzard restyles its tab: art again
    if Paint(face, selected, hover, alert, pulse) and not art then HideTabArt(tab) end
end

-- width of a face: text + padding (fixed for secret names); cached until
-- the text or font changes. The scan re-checks a fresh measure a few times
-- (the font file may not have been loaded at the first measure), then
-- leaves it alone until the text or font changes again
local WIDTH_CHECKS = 3

local function MeasureFace(face)
    local fs = face.text
    local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
    w = CH.Num(w) or 0
    return math.max(MIN_W, math.ceil(w + PAD * 2))
end

local function FaceWidth(face)
    if face.secret then return SECRET_W end
    local w = face.w
    if not w then
        w = MeasureFace(face)
        face.w = w
        face.wChecks = 0
    end
    return w
end

-- docked tabs: compact, left aligned, flush on the chat box
local function LayoutDocked()
    local dock, main = CH.Dock(), CH.Main()
    local list = dock and dock.DOCKED_CHAT_FRAMES
    if not (main and type(list) == "table") then return end
    local d = DB().tabs
    local spacing = math.max(0, d.gap or 0) + (d.style == "button" and 2 or 0)
    local x = BOX_X
    for _, cf in ipairs(list) do
        local tab = CH.TabOf(cf)
        if tab and tab:IsShown() then
            local face = FaceOf(tab)
            local w = FaceWidth(face)
            if not moved[tab] then moved[tab] = { w = CH.Num(tab:GetWidth()) } end
            local p, rel, rp, px, py = tab:GetPoint(1)
            if tab:GetNumPoints() ~= 1 or p ~= "BOTTOMLEFT" or rel ~= main or rp ~= "TOPLEFT"
                or math.abs((CH.Num(px) or 0) - x) > 0.05 or math.abs((CH.Num(py) or 0) - TAB_Y) > 0.05 then
                tab:ClearAllPoints()
                tab:SetPoint("BOTTOMLEFT", main, "TOPLEFT", x, TAB_Y)
            end
            local cw = CH.Num(tab:GetWidth())
            if not cw or math.abs(cw - w) > 0.5 then tab:SetWidth(w) end
            x = x + w + spacing
        end
    end
end

-- back to the way Blizzard chains its dock tabs (until its next dock pass)
local function RestoreLayout()
    local dock = CH.Dock()
    local list = dock and dock.DOCKED_CHAT_FRAMES
    if type(list) ~= "table" then
        wipe(moved)
        return
    end
    local sc = dock.scrollFrame and dock.scrollFrame.GetScrollChild and dock.scrollFrame:GetScrollChild()
    local lastStatic, lastDyn
    for _, cf in ipairs(list) do
        local tab = CH.TabOf(cf)
        if tab then
            local o = moved[tab]
            if o then
                moved[tab] = nil
                tab:ClearAllPoints()
                if cf.isStaticDocked then
                    if lastStatic then
                        tab:SetPoint("LEFT", lastStatic, "RIGHT", 1, 0)
                    else
                        tab:SetPoint("BOTTOMLEFT", dock, "BOTTOMLEFT", 0, 0)
                    end
                elseif lastDyn then
                    tab:SetPoint("LEFT", lastDyn, "RIGHT", 1, 0)
                elseif sc then
                    tab:SetPoint("LEFT", sc, "LEFT", 0, -1)
                end
                if o.w and o.w > 0 then tab:SetWidth(o.w) end
            end
            if cf.isStaticDocked then lastStatic = tab else lastDyn = tab end
        end
    end
    wipe(moved)
end

-- Blizzard's dock pass (selection, docking, resize: deferred to the dock's
-- OnUpdate) re-anchors every docked tab, the first one included: one anchor
-- read on the first shown docked tab notices it
local function DockMoved()
    local dock, main = CH.Dock(), CH.Main()
    local list = dock and dock.DOCKED_CHAT_FRAMES
    if not (main and type(list) == "table") then return false end
    for i = 1, #list do
        local tab = CH.TabOf(list[i])
        if tab and tab:IsShown() then
            if tab:GetNumPoints() ~= 1 then return true end
            local p, rel, rp = tab:GetPoint(1)
            return p ~= "BOTTOMLEFT" or rel ~= main or rp ~= "TOPLEFT"
        end
    end
    return false
end

local function ApplyRootAlpha()
    if not root then return end
    local a = tabsAlpha * autoAlpha
    -- cached: only this file sets the root's alpha
    if not rootAlpha or math.abs(rootAlpha - a) > 0.001 then
        rootAlpha = a
        root:SetAlpha(a)
    end
end

function CH:SetTabsAlpha(a)
    tabsAlpha = a
    ApplyRootAlpha()
end

local updateSel, updateArt   -- EachFrame callback arguments (no closure per tick)
local function UpdateEach(cf) UpdateTab(cf, updateSel, updateArt) end

local function UpdateAll(art)
    updateSel, updateArt = SelectedWindow(), art and true or false
    CH.EachFrame(UpdateEach)
    LayoutDocked()
end

function CH:SkinTabs()
    if not Active() then
        self:RestoreTabs()
        return
    end
    EnsureRoot()
    PlaceClip()
    root:Show()
    rootAlpha = nil
    for tab, face in pairs(faces) do Layout(face, tab) end
    UpdateAll(true)
    tabsDirty = false
end

function CH:RestoreTabs()
    ShowTabArt()
    RestoreLayout()
    if root then root:Hide() end
end

-------------------------------------------------------------------------------
-- Poll: state + layout of every tab (slow), full pass after hooks / dock
-- passes, unread pulse and auto hide (fast), art + widths (scan)
-------------------------------------------------------------------------------
CH:OnPoll("tabs", function()
    if not Active() or not root or tabsDirty then return end   -- dirty: fast lane does a full pass
    UpdateAll(false)
end)

-- scan: full pass only when something actually changed - a fresh width
-- measured differently now (late font load) or Blizzard showed hidden art
-- again (regions back above alpha 0)
CH:OnScan("tabs", function()
    if not Active() or not root or tabsDirty then return end
    local dirty = false
    for _, face in pairs(faces) do
        local checks = face.wChecks
        if face.w and not face.secret and checks and checks < WIDTH_CHECKS and face:IsShown() then
            local w = MeasureFace(face)
            if w ~= face.w then
                face.w = w
                face.wChecks = 0
                dirty = true
            else
                face.wChecks = checks + 1
            end
        end
    end
    if not dirty then
        for r in pairs(regionsHidden) do
            if r:GetAlpha() > 0 then
                dirty = true
                break
            end
        end
    end
    if dirty then tabsDirty = true end
end)

CH:OnFast("tabs", function(self, dt)
    if not Active() or not root then return end
    if tabsDirty or DockMoved() then
        tabsDirty = false
        UpdateAll(true)
    end
    Pulse()
    -- auto hide: tabs show while the mouse is over the chat
    local target = 1
    if DB().tabs.autoHide and not self:MouseOverChat() then target = 0 end
    if autoAlpha ~= target then
        local step = dt / (target > autoAlpha and 0.2 or 0.4)
        if target > autoAlpha then
            autoAlpha = math.min(target, autoAlpha + step)
        else
            autoAlpha = math.max(target, autoAlpha - step)
        end
    end
    ApplyRootAlpha()
end)
