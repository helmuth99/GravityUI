-------------------------------------------------------------------------------
-- GravityUI v2 - Chat: tabs
--
-- Blizzard's tabs keep working untouched (select, drag, right-click menu,
-- docking): the docked tab strip is only made transparent (its dock frame's
-- alpha), floating tabs get their art at alpha 0. The visible tabs are own
-- frames ("faces") anchored to Blizzard's tabs, so the skin follows every
-- Blizzard layout without moving or resizing a tab (tab widths of whisper
-- tabs are secret in 12.x and are never measured here).
--
-- Styles:
--   modern   flat dark tabs, an accent line on the active tab (default)
--   button   boxed tabs, the active one bordered in the active color
--   blizzard Blizzard's own tabs
--
-- The poll loop reads selection (FCFDock_GetSelectedWindow), hover
-- (IsMouseOver), unread state (ChatFrameUtil.IsTabAlerting) and the tab text
-- (shown even when secret, never compared then).
-------------------------------------------------------------------------------
local _, GUI = ...
local CH = GUI:GetModule("Chat")
if not CH then return end

local U = GUI.Utils
local T = GUI.Theme
local DB = CH.DB
local issecretvalue = CH.issecretvalue

local root, clip          -- own containers: all faces / faces of scrolling dock tabs
local faces = U.WeakTable()      -- Blizzard tab -> face
local regionsHidden = U.WeakTable()   -- Blizzard tab region -> true
local dockAlpha               -- dock alpha before we changed it
local overflowFace
local tabsAlpha, autoAlpha = 1, 1

local function Style()
    if not CH:IsEnabled() then return "blizzard" end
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
    root = CreateFrame("Frame", "GravityUIv2_ChatTabs", UIParent)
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
        clip:SetAllPoints(sf)
    else
        clip:SetAllPoints(root)
    end
end

-------------------------------------------------------------------------------
-- Faces
-------------------------------------------------------------------------------
local function NewFace()
    local f = CreateFrame("Frame", nil, root)
    f:EnableMouse(false)
    f.box = CreateFrame("Frame", nil, f)
    f.box:EnableMouse(false)
    GUI:CreateBackdrop(f.box)
    f.line = f:CreateTexture(nil, "OVERLAY", nil, 6)
    f.line:SetTexture(GUI.Media.tex.white)
    f.text = f:CreateFontString(nil, "OVERLAY")
    f.text:SetJustifyH("CENTER")
    f.text:SetJustifyV("MIDDLE")
    f.text:SetWordWrap(false)
    return f
end

local function Layout(face, tab)
    local d = DB().tabs
    local gap = math.max(0, d.gap or 0)
    -- Blizzard leaves 1 px between docked tabs: closed in the flat design
    local join = (gap == 0 and d.style ~= "button") and 1 or 0
    face:ClearAllPoints()
    face:SetPoint("TOPLEFT", tab, "TOPLEFT", gap, 0)
    face:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -gap + join, 0)
    face.box:ClearAllPoints()
    face.box:SetPoint("TOPLEFT", face, "TOPLEFT", 0, -4)
    face.box:SetPoint("BOTTOMRIGHT", face, "BOTTOMRIGHT", 0, 0)
    face.text:ClearAllPoints()
    face.text:SetPoint("LEFT", face, "LEFT", 4, -5)
    face.text:SetPoint("RIGHT", face, "RIGHT", -4, -5)
    local px = GUI:Pixel(face) * math.max(1, d.line.size or 2)
    face.line:ClearAllPoints()
    if d.line.position == "bottom" then
        face.line:SetPoint("BOTTOMLEFT", face.box, "BOTTOMLEFT", 2, 0)
        face.line:SetPoint("BOTTOMRIGHT", face.box, "BOTTOMRIGHT", -2, 0)
    else
        face.line:SetPoint("TOPLEFT", face.box, "TOPLEFT", 2, 0)
        face.line:SetPoint("TOPRIGHT", face.box, "TOPRIGHT", -2, 0)
    end
    face.line:SetHeight(px)
    local path, size, flags = CH.Font(d.font)
    face.text:SetFont(path, size, flags)
    face.text:SetShadowOffset(0, 0)
    face.state = nil
end

local function TabText(tab)
    local fs = tab.Text or _G[(tab:GetName() or "") .. "Text"]
    if fs and fs.GetText then return fs:GetText() end
    return nil
end

-- Blizzard's art of a tab: alpha 0 (floating tabs are not in the dock)
local function HideRegions(tab)
    for _, r in ipairs({ tab:GetRegions() }) do
        if r.SetAlpha and r:GetAlpha() > 0 then
            regionsHidden[r] = true
            r:SetAlpha(0)
        end
    end
    local fs = tab.Text
    if fs and fs:GetAlpha() > 0 then
        regionsHidden[fs] = true
        fs:SetAlpha(0)
    end
end

local function ShowRegions()
    for r in pairs(regionsHidden) do
        regionsHidden[r] = nil
        r:SetAlpha(1)
    end
end

local function HideDock()
    local dock = CH.Dock()
    if not dock then return end
    if dockAlpha == nil then dockAlpha = dock:GetAlpha() end
    if dock:GetAlpha() > 0 then dock:SetAlpha(0) end
end

local function ShowDock()
    local dock = CH.Dock()
    if dock and dockAlpha ~= nil then
        dock:SetAlpha(dockAlpha > 0 and dockAlpha or 1)
    end
    dockAlpha = nil
end

-------------------------------------------------------------------------------
-- Paint a face for its state (only when the state changed)
-------------------------------------------------------------------------------
local function ActiveColor()
    local d = DB().tabs
    return CH.ModeColor(d.activeColor, d.custom)
end

local function Paint(face, selected, hover, alert, pulse)
    local d = DB().tabs
    local style = d.style
    local key = (selected and "s" or "") .. (hover and "h" or "") .. (alert and "a" or "")
    if face.state == key and not alert then return end
    face.state = key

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
        -- modern: dark flat tabs, accent line on the active one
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

local function UpdateTab(cf, now)
    local tab = CH.TabOf(cf)
    if not tab then return end
    local face = faces[tab]
    if not face then
        face = NewFace()
        faces[tab] = face
        Layout(face, tab)
    end
    -- dynamic dock tabs scroll (clipped like Blizzard's), the rest is free
    local docked = CH.IsDocked(cf)
    local parent = (docked and not cf.isStaticDocked) and clip or root
    if face:GetParent() ~= parent then
        face:SetParent(parent)
        Layout(face, tab)
    end
    if not docked then HideRegions(tab) end

    if not tab:IsVisible() then
        if face:IsShown() then face:Hide() end
        return
    end
    if not face:IsShown() then face:Show() end

    -- text: secret names (whisper tabs) are shown, never compared
    local text = TabText(tab)
    if text ~= nil and issecretvalue(text) then
        face.text:SetText(text)
        face.lastText = nil
    elseif face.lastText ~= text then
        face.lastText = text
        face.text:SetText(text or "")
    end

    local selected = CH.IsSelected(cf)
    local hover = tab:IsMouseOver()
    local alert = (not selected) and (not DB().tabs.noFlash) and IsAlerting(tab)
    local pulse = 0.5 + 0.5 * math.sin(now * 4)
    Paint(face, selected, hover, alert, pulse)
end

local function UpdateOverflow()
    local dock = CH.Dock()
    local ob = dock and dock.overflowButton
    if not ob then return end
    if not overflowFace then
        overflowFace = CreateFrame("Frame", nil, root)
        overflowFace:EnableMouse(false)
        GUI:CreateBackdrop(overflowFace)
        overflowFace.text = overflowFace:CreateFontString(nil, "OVERLAY")
        overflowFace.text:SetFontObject(GameFontNormalSmall)   -- a font before any SetText
        overflowFace.text:SetPoint("CENTER", 0, -2)
        overflowFace.text:SetText(">>")
    end
    local want = ob:IsVisible() and not DB().buttons.hide
    if want then
        overflowFace:ClearAllPoints()
        overflowFace:SetPoint("TOPLEFT", ob, "TOPLEFT", 2, -4)
        overflowFace:SetPoint("BOTTOMRIGHT", ob, "BOTTOMRIGHT", -2, 2)
        local r, g, b = CH.Color(DB().tabs.bg, { 0.08, 0.08, 0.10 })
        GUI:SetBackdropColor(overflowFace, r, g, b, 0.8)
        GUI:SetBorderSize(overflowFace, 0)
        local path, size, flags = CH.Font(DB().tabs.font)
        overflowFace.text:SetFont(path, size, flags)
        overflowFace.text:SetTextColor(ActiveColor())
    end
    overflowFace:SetShown(want)
end

local function ApplyRootAlpha()
    if not root then return end
    local a = tabsAlpha * autoAlpha
    if math.abs(root:GetAlpha() - a) > 0.001 then root:SetAlpha(a) end
end

function CH:SetTabsAlpha(a)
    tabsAlpha = a
    ApplyRootAlpha()
end

function CH:SkinTabs()
    if not Active() then
        self:RestoreTabs()
        return
    end
    EnsureRoot()
    PlaceClip()
    root:Show()
    HideDock()
    for tab, face in pairs(faces) do Layout(face, tab) end
    local now = GetTime()
    self.EachFrame(function(cf) UpdateTab(cf, now) end)
    UpdateOverflow()
end

function CH:RestoreTabs()
    ShowDock()
    ShowRegions()
    if root then root:Hide() end
end

-------------------------------------------------------------------------------
-- Poll: state of every tab, auto hide, keep the dock transparent
-------------------------------------------------------------------------------
CH:OnPoll("tabs", function(self, dt)
    if not Active() or not root then return end
    HideDock()
    local now = GetTime()
    self.EachFrame(function(cf) UpdateTab(cf, now) end)
    UpdateOverflow()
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
