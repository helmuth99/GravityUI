-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Guild & Communities skin
-- CommunitiesFrame (Blizzard_Communities): window, maximize / minimize,
-- community list (pooled rows), side tabs, chat, member list + column
-- headers, guild member details, guild benefits (perks, rewards, reputation
-- bar), guild info (challenges, MOTD, details, news), guild / community
-- finder (options, cards, pending lists, request dialog), invitations,
-- tickets, applicant list and the dialogs of the addon (channel edit,
-- notification settings, community settings, invite links, guild text edit,
-- guild log, news filters, recruitment, name changes). GuildControlUI
-- (Blizzard_GuildControlUI, load on demand) is styled when it loads.
--
-- Names, chat lines and club texts can be secret values: the skin never
-- reads, compares or stores a text, it only sets fonts and paints its own
-- textures. Pooled ScrollBox rows are styled again after every update
-- (idempotent); selection, hover and stripe marks are own textures.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Usable = US.Usable
local NewTex = US.NewTex

local pcall, type, pairs, ipairs, wipe = pcall, type, pairs, ipairs, wipe
local abs, max, rad = math.abs, math.max, math.rad
local issecretvalue = issecretvalue or function() return false end

local function G(name) return rawget(_G, name) end

local GuildSkin                          -- the registered skin (set in setup / apply)

local LIST_INSET = { 4, 4, 2, 4 }        -- community list entry card (178 x 68)
local ZERO = { 0, 0, 0, 0 }
local DIALOG_LAYERS = { BACKGROUND = true, BORDER = true }
local SIDE_TABS = { "ChatTab", "RosterTab", "GuildBenefitsTab", "GuildInfoTab", "GuildPreferredPlaySettingsTab" }
local CF_POPUPS = { "EditStreamDialog", "NotificationSettingsDialog", "RecruitmentDialog", "GuildNameChangeFrame",
                    "CommunityNameChangeFrame", "GuildPostingChangeFrame", "CommunityPostingChangeFrame" }
local GLOBAL_POPUPS = { "CommunitiesSettingsDialog", "CommunitiesAvatarPickerDialog", "CommunitiesGuildTextEditFrame",
                        "CommunitiesGuildLogFrame", "CommunitiesGuildNewsFiltersFrame" }
local GC_UPDATES = { "GuildControlUI_RankOrder_Update", "GuildControlUI_BankTabPermissions_Update",
                     "GuildControlUI_RankPermissions_Update", "GuildControlUI_Discord_Update" }
local THUMB = { "Begin", "Middle", "End", "upBeginTexture", "upMiddleTexture", "upEndTexture",
                "overBeginTexture", "overMiddleTexture", "overEndTexture", "thumbTexture" }
local SKIP_TYPES = { ScrollingMessageFrame = true, MessageFrame = true, SimpleHTML = true, PlayerModel = true,
                     Model = true, ModelScene = true, DressUpModel = true, Cooldown = true }
local STATE_TEXTURES = { "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }

-- own state (weak, keyed by Blizzard objects)
local extras = U.WeakTable()             -- own texture -> true (hidden on restore)
local rowMarks = U.WeakTable()           -- row -> { [key] = own texture }
local selOwner = U.WeakTable()           -- Blizzard Selection texture -> list row
local unmasked = U.WeakTable()           -- avatar icon -> circle mask removed by the skin
local sideTabs = U.WeakTable()           -- side tab -> accent edge
local glyphs = U.WeakTable()             -- maximize / minimize button -> own strokes
local arrows = U.WeakTable()             -- scroll step button -> own chevron
local bars = U.WeakTable()               -- progress texture -> original { tex, r, g, b, a }
local strips = U.WeakTable()             -- header region -> own strip
local inputFrames = U.WeakTable()        -- input border frame -> true
local undoArmed = false

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function Own(tex)
    extras[tex] = true
    return tex
end

local function ObjType(obj)
    if type(obj) ~= "table" or type(obj.GetObjectType) ~= "function" then return nil end
    local ok, t = pcall(obj.GetObjectType, obj)
    return ok and t or nil
end

local function IsTexture(r) return ObjType(r) == "Texture" end
local function IsFontString(r) return ObjType(r) == "FontString" end

-- theme font on every font string region of a frame
local function TextRegions(skin, frame)
    if not Usable(frame) then return end
    local regions = { frame:GetRegions() }
    for _, r in ipairs(regions) do
        if IsFontString(r) then skin:Text(r) end
    end
end

local function TextOf(skin, fs)
    if fs and IsFontString(fs) then skin:Text(fs) end
end

-- button state art (normal / pushed / highlight / disabled)
local function FadeStates(skin, btn, extra)
    for _, getter in ipairs(STATE_TEXTURES) do
        local fn = btn[getter]
        if type(fn) == "function" then
            local ok, tex = pcall(fn, btn)
            if ok and tex then skin:KeepFaded(tex) end
        end
    end
    if extra and type(btn.GetCheckedTexture) == "function" then
        local ok, tex = pcall(btn.GetCheckedTexture, btn)
        if ok and tex then skin:KeepFaded(tex) end
    end
end

local function IsPanelButton(b)
    return (b.Left ~= nil and b.Right ~= nil) or (b.TopLeft ~= nil and b.BottomRight ~= nil and b.MiddleMiddle ~= nil)
end

local function Fill(tex, frame, ins)
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", frame, "TOPLEFT", ins[1], -ins[2])
    tex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -ins[3], ins[4])
end

-- one own texture per row and purpose
local function Mark(row, key, layer, sub)
    local m = rowMarks[row]
    if not m then
        m = {}
        rowMarks[row] = m
    end
    local t = m[key]
    if not t then
        t = Own(NewTex(row, layer, sub))
        m[key] = t
    end
    return t
end

-- hover tint (HIGHLIGHT layer: the game shows it while the mouse is over the button)
local function Hover(row, ins)
    local t = Mark(row, "hover", "HIGHLIGHT", 0)
    Fill(t, row, ins or ZERO)
    t:SetBlendMode("ADD")
    local r, g, b = T:Accent()
    t:SetVertexColor(r, g, b, 0.15)
    t:Show()
end

-- faint background on every second row
local function RowIndex(row)
    if type(row.GetElementDataIndex) ~= "function" then return nil end
    local ok, i = pcall(row.GetElementDataIndex, row)
    if ok and type(i) == "number" and not issecretvalue(i) then return i end
    return nil
end

local function Zebra(skin, row)
    local t = Mark(row, "zebra", "BACKGROUND", 1)
    local i = skin:DB().stripedRows and RowIndex(row)
    if not (i and i % 2 == 0) then
        t:Hide()
        return
    end
    Fill(t, row, ZERO)
    t:SetVertexColor(1, 1, 1, 0.035)
    t:Show()
end

-- selected entry: accent tint + accent edge on the left
local function PaintSelection(row, shown, ins)
    local tint = Mark(row, "sel", "BACKGROUND", 2)
    local edge = Mark(row, "edge", "ARTWORK", 7)
    if not shown then
        tint:Hide()
        edge:Hide()
        return
    end
    local r, g, b = T:Accent()
    Fill(tint, row, ins)
    tint:SetVertexColor(r, g, b, 0.16)
    tint:Show()
    edge:ClearAllPoints()
    edge:SetPoint("TOPLEFT", row, "TOPLEFT", ins[1], -ins[2])
    edge:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", ins[1], ins[4])
    edge:SetWidth(GUI:Pixel(row) * 2)
    edge:SetVertexColor(r, g, b, 1)
    edge:Show()
end

-- own strip behind a (faded) Blizzard header bar
local function HeaderStrip(region, parent, shown)
    if not region or not Usable(parent) then return end
    local s = strips[region]
    if not s then
        s = Own(NewTex(parent, "BACKGROUND", 2))
        strips[region] = s
    end
    s:ClearAllPoints()
    s:SetAllPoints(region)
    local r, g, b = T:Color("panelLight")
    s:SetVertexColor(r, g, b, 0.7)
    s:SetShown(shown ~= false)
end

-------------------------------------------------------------------------------
-- Shared pieces
-------------------------------------------------------------------------------
-- InsetFrameTemplate; Blizzard hides the Bg of insets that sit above their
-- content (list, members, chat): those get a border only
local function Inset(skin, frame)
    if not Usable(frame) then return end
    local bgHidden = false
    if frame.Bg then
        local ok, shown = pcall(frame.Bg.IsShown, frame.Bg)
        bgHidden = ok and not shown
        skin:Fade(frame.Bg)
    end
    skin:FadeNineSlice(frame)
    skin:FadeRegions(frame, { layers = DIALOG_LAYERS })
    skin:Box(frame, { kind = "inset", bg = not bgHidden })
end

-- TooltipBackdropTemplate / nine slice laid out on the frame
local function NoteBox(skin, frame)
    if not Usable(frame) then return end
    skin:FadeNineSlice(frame)
    skin:FadeRegions(frame, { layers = DIALOG_LAYERS })
    skin:Box(frame, { kind = "inset" })
    TextRegions(skin, frame)
end

-- frame with Common-Input-Border pieces around a text input
local function InputBorder(skin, frame)
    skin:FadeRegions(frame)
    skin:Box(frame, { kind = "control" })
    inputFrames[frame] = true
end

-- scroll step arrows of minimal scroll bars (see ScrollBar below)
local function Step(skin, btn, up)
    if not Usable(btn) then return end
    skin:FadeRegions(btn, { keepFaded = true, highlight = true })
    FadeStates(skin, btn)
    local a = arrows[btn]
    if not a then
        a = { Own(NewTex(btn, "OVERLAY", 7)), Own(NewTex(btn, "OVERLAY", 7)) }
        a[1]:SetSize(6, 1.5); a[2]:SetSize(6, 1.5)
        a[1]:SetRotation(rad(up and 40 or -40)); a[2]:SetRotation(rad(up and -40 or 40))
        arrows[btn] = a
    end
    a[1]:ClearAllPoints(); a[1]:SetPoint("CENTER", btn, "CENTER", -2, 0)
    a[2]:ClearAllPoints(); a[2]:SetPoint("CENTER", btn, "CENTER", 2, 0)
    local r, g, b = T:Color("textDim")
    for _, t in ipairs(a) do
        t:SetVertexColor(r, g, b, 1)
        t:Show()
    end
end

-- Kit:ScrollBar expects sb.Background to be a frame (trim scroll bars); the
-- minimal scroll bars of this addon often carry a marble TEXTURE there, so
-- those are styled here with the same look
local function ScrollBar(skin, sb)
    if not Usable(sb) then return end
    local bg = sb.Background
    if not (bg and IsTexture(bg)) then
        skin:ScrollBar(sb)
        return
    end
    skin:FadeRegions(sb)
    local track = sb.Track
    if Usable(track) then
        skin:FadeRegions(track)
        skin:Box(track, { kind = "track" })
        local thumb = track.Thumb
        if Usable(thumb) then
            for _, k in ipairs(THUMB) do
                if thumb[k] then skin:KeepFaded(thumb[k]) end
            end
            skin:FadeRegions(thumb, { keepFaded = true })
            skin:Box(thumb, { kind = "thumb", inset = { 1, 0, 1, 0 } })
        end
    end
    Step(skin, sb.Back, true)
    Step(skin, sb.Forward, false)
end

-- InputScrollFrameTemplate (multi-line inputs)
local function InputScroll(skin, sf, noBox)
    if not Usable(sf) then return end
    skin:FadeRegions(sf, { layers = { BACKGROUND = true } })
    if not noBox then skin:Box(sf, { kind = "control", inset = { -5, -5, -5, -5 } }) end
    if Usable(sf.ScrollBar) then ScrollBar(skin, sf.ScrollBar) end
    TextOf(skin, sf.CharCount)
end

-- ColumnDisplayTemplate: headers are pooled, laid out again on every switch
local function OnColumns(cd)
    local skin = GuildSkin
    if not (skin and Usable(cd)) then return end
    skin:FadeRegions(cd)
    local pool = cd.columnHeaders
    if type(pool) == "table" and type(pool.EnumerateActive) == "function" then
        for header in pool:EnumerateActive() do
            if Usable(header) then skin:Button(header, { inset = { 1, 1, 1, 1 } }) end
        end
    end
end

local function Columns(skin, cd)
    if not Usable(cd) then return end
    skin:SecureHook(cd, "LayoutColumns", OnColumns, "guild-columns")
    OnColumns(cd)
end

local function FadeRowArt(skin, row)
    FadeStates(skin, row)
    if row.Stripe then skin:Fade(row.Stripe) end
end

-------------------------------------------------------------------------------
-- Generic controls (dialogs, finder options, guild control): every child is
-- classified by its widget type and template keys; rows of ScrollBoxes are
-- left to their own row functions
-------------------------------------------------------------------------------
local Controls

local function Child(skin, ch, parent, depth)
    local t = ObjType(ch)
    if not t or SKIP_TYPES[t] then return end
    if t == "DropdownButton" or (t == "Button" and ch.Arrow and ch.Background) then
        skin:Dropdown(ch)
        TextOf(skin, ch.Label)
    elseif t == "Button" then
        if IsPanelButton(ch) then
            skin:Button(ch)
        else
            if ch.icon and IsTexture(ch.icon) then skin:Button(ch, { noFont = true }) end   -- UIPanelSquareButton
            Controls(skin, ch, depth + 1)                -- label + nested controls (e.g. channel rows)
        end
    elseif t == "CheckButton" then
        if not sideTabs[ch] and not (ch.Icon and ch.iconTexture) then
            skin:CheckBox(ch)
            TextOf(skin, ch.Text or ch.text)
        end
    elseif t == "EditBox" then
        if ch.Left or ch.Middle or ch.Mid then skin:EditBox(ch) end
    elseif t == "ScrollFrame" then
        if ch.TopLeftTex then
            InputScroll(skin, ch, inputFrames[parent])
        elseif Usable(ch.ScrollBar) then
            ScrollBar(skin, ch.ScrollBar)
        end
        Controls(skin, ch, depth + 1)
    else
        if ch.Track and (ch.Back or ch.Forward) then
            ScrollBar(skin, ch)
            return
        end
        if type(ch.ForEachFrame) == "function" then return end            -- ScrollBox: per row
        if ch.columnHeaders then return end                              -- ColumnDisplay: own hook
        if ch.NineSlice and ch.Bg then
            Inset(skin, ch)
        elseif ch.TopLeftCorner and ch.Center then
            NoteBox(skin, ch)
        elseif ch.TopLeft and ch.BottomRight and ch.Middle and IsTexture(ch.TopLeft) then
            InputBorder(skin, ch)
        end
        Controls(skin, ch, depth + 1)
    end
end

function Controls(skin, root, depth)
    depth = depth or 0
    if depth > 6 or not Usable(root) or US.own[root] then return end
    TextRegions(skin, root)
    local children = { root:GetChildren() }
    for _, ch in ipairs(children) do
        if Usable(ch) and not US.own[ch] then Child(skin, ch, root, depth) end
    end
end

-- close buttons of dialogs (two dialogs name an "X" and a "Close" button alike)
local function CloseButtons(skin, f)
    if Usable(f.CloseButton) and not IsPanelButton(f.CloseButton) then skin:CloseButton(f.CloseButton) end
    local children = { f:GetChildren() }
    for _, ch in ipairs(children) do
        if ObjType(ch) == "Button" and not IsPanelButton(ch) and ch ~= f.CloseButton then
            local ok, n = pcall(ch.GetName, ch)
            if ok and type(n) == "string" and n:sub(-11) == "CloseButton" then skin:CloseButton(ch) end
        end
    end
end

-- dialog / popup window: dialog border, own window box, controls
local function Popup(skin, f)
    if not Usable(f) then return end
    if Usable(f.BG) and ObjType(f.BG) == "Frame" then skin:StripFrame(f.BG, { regions = true }) end
    if Usable(f.Selector) then skin:StripFrame(f.Selector, { regions = true, layers = DIALOG_LAYERS }) end
    skin:StripFrame(f, { regions = true, layers = DIALOG_LAYERS })
    skin:Box(f, { kind = "window" })
    local name = f.GetName and f:GetName()
    local title = f.Title or f.TitleText or (name and G(name .. "Title"))
    if title and IsFontString(title) then skin:Title(title) end
    CloseButtons(skin, f)
    Controls(skin, f, 0)
end

-- OnShow: dialogs fill pooled children (spec boxes, channel rows) on show
local function PopupShow(f)
    if GuildSkin then Popup(GuildSkin, f) end
end

local function PopupHooked(skin, f)
    if not Usable(f) then return end
    skin:HookScript(f, "OnShow", PopupShow, "guild-popup")
    Popup(skin, f)
end

-------------------------------------------------------------------------------
-- Window, maximize / minimize, side tabs
-------------------------------------------------------------------------------
local function Window(skin, cf)
    skin:StripFrame(cf, { regions = true })              -- nine slice, portrait / tabard overlay, inset art
    skin:Box(cf, { kind = "window" })
    local tc = cf.TitleContainer
    local title = (tc and tc.TitleText) or cf.TitleText or G("CommunitiesFrameTitleText")
    if title then skin:Title(title) end
    local close = cf.CloseButton or G("CommunitiesFrameCloseButton")
    if close then skin:CloseButton(close) end
    TextRegions(skin, cf.PostingExpirationText)
end

-- flat strokes instead of the red expand / condense buttons
local function GlyphPaint(btn, hover)
    local g = glyphs[btn]
    if not g then return end
    local r, gg, b, a
    if btn.IsEnabled and not btn:IsEnabled() then
        r, gg, b = T:Color("textDim")
        a = 0.4
    elseif hover then
        r, gg, b = T:Accent()
        a = 1
    else
        r, gg, b = T:Color("text")
        a = 1
    end
    for _, t in ipairs(g) do t:SetVertexColor(r, gg, b, a) end
end

local function GlyphEnter(btn) GlyphPaint(btn, true) end
local function GlyphState(btn) GlyphPaint(btn, false) end

local function Glyph(skin, btn, expand)
    if not Usable(btn) then return end
    FadeStates(skin, btn)
    local g = glyphs[btn]
    if not g then
        g = {}
        for i = 1, expand and 4 or 1 do g[i] = Own(NewTex(btn, "OVERLAY", 7)) end
        glyphs[btn] = g
    end
    local th = max(GUI:Pixel(btn) * 2, 1.2)
    local h = 4.5
    for _, t in ipairs(g) do t:ClearAllPoints() end
    if expand then
        -- window outline
        g[1]:SetPoint("TOPLEFT", btn, "CENTER", -h, h); g[1]:SetPoint("TOPRIGHT", btn, "CENTER", h, h); g[1]:SetHeight(th)
        g[2]:SetPoint("BOTTOMLEFT", btn, "CENTER", -h, -h); g[2]:SetPoint("BOTTOMRIGHT", btn, "CENTER", h, -h); g[2]:SetHeight(th)
        g[3]:SetPoint("TOPLEFT", btn, "CENTER", -h, h); g[3]:SetPoint("BOTTOMLEFT", btn, "CENTER", -h, -h); g[3]:SetWidth(th)
        g[4]:SetPoint("TOPRIGHT", btn, "CENTER", h, h); g[4]:SetPoint("BOTTOMRIGHT", btn, "CENTER", h, -h); g[4]:SetWidth(th)
    else
        -- minimize line
        g[1]:SetSize(h * 2, th)
        g[1]:SetPoint("CENTER", btn, "CENTER", 0, -3)
    end
    for _, t in ipairs(g) do t:Show() end
    skin:HookScript(btn, "OnEnter", GlyphEnter, "guild-glyph")
    skin:HookScript(btn, "OnLeave", GlyphState, "guild-glyph")
    skin:HookScript(btn, "OnEnable", GlyphState, "guild-glyph")
    skin:HookScript(btn, "OnDisable", GlyphState, "guild-glyph")
    skin:HookScript(btn, "OnShow", GlyphState, "guild-glyph")
    GlyphPaint(btn, false)
end

local function MaxMin(skin, mm)
    if not Usable(mm) then return end
    Glyph(skin, mm.MaximizeButton, true)
    Glyph(skin, mm.MinimizeButton, false)
end

-- vertical icon tabs on the right edge: cropped icon, accent border + edge when selected
local function PaintSideTab(tab)
    local skin = GuildSkin
    local edge = sideTabs[tab]
    if not (skin and edge) then return end
    local on = tab.GetChecked and tab:GetChecked() and true or false
    if tab.Icon then
        if on then
            skin:IconBorderColor(tab.Icon, T:Accent())
        else
            skin:IconBorderColor(tab.Icon, T:Color("border"))
        end
    end
    if on then
        local r, g, b = T:Accent()
        edge:SetVertexColor(r, g, b, 1)
    end
    edge:SetShown(on)
end

local function SideTabEnter(tab)
    if GuildSkin and sideTabs[tab] and tab.Icon then GuildSkin:IconBorderColor(tab.Icon, T:Accent()) end
end

local function SideTab(skin, tab)
    if not Usable(tab) then return end
    skin:FadeRegions(tab, { layers = { BORDER = true } })   -- spellbook tab frame
    FadeStates(skin, tab, true)
    local icon = tab.Icon
    if icon then skin:Icon(icon, { parent = tab }) end
    local edge = sideTabs[tab]
    if not edge then
        edge = Own(NewTex(tab, "OVERLAY", 7))
        sideTabs[tab] = edge
    end
    local anchor = icon or tab
    edge:ClearAllPoints()
    edge:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 2, 0)
    edge:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", 2, 0)
    edge:SetWidth(GUI:Pixel(tab) * 2)
    skin:SecureHook(tab, "SetChecked", PaintSideTab, "guild-sidetab")
    skin:HookScript(tab, "OnClick", PaintSideTab, "guild-sidetab")
    skin:HookScript(tab, "OnShow", PaintSideTab, "guild-sidetab")
    skin:HookScript(tab, "OnEnter", SideTabEnter, "guild-sidetab")
    skin:HookScript(tab, "OnLeave", PaintSideTab, "guild-sidetab")
    PaintSideTab(tab)
end

-------------------------------------------------------------------------------
-- Community list (pooled entries)
-------------------------------------------------------------------------------
local function ListSelection(selTex)
    local row = selOwner[selTex]
    if not row then return end
    local ok, shown = pcall(selTex.IsShown, selTex)
    PaintSelection(row, ok and shown, LIST_INSET)
end

-- square avatar: circle mask removed, cropped while the texture shows the
-- whole file (atlas avatars keep their coordinates and get no border)
local function Avatar(skin, row, square)
    local icon, mask = row.Icon, row.CircleMask
    if not icon then return end
    if square and mask and not unmasked[icon] then
        if pcall(icon.RemoveMaskTexture, icon, mask) then unmasked[icon] = mask end
    end
    if square and icon:IsShown() then
        local ok, l, t, _, _, _, _, r, b = pcall(icon.GetTexCoord, icon)
        if ok and type(l) == "number" and type(t) == "number" and type(r) == "number" and type(b) == "number"
            and not (issecretvalue(l) or issecretvalue(r)) then
            local whole = abs(l) < 0.01 and abs(t) < 0.01 and abs(r - 1) < 0.01 and abs(b - 1) < 0.01
            local cropped = abs(l - 0.08) < 0.01 and abs(r - 0.92) < 0.01
            if whole or cropped then
                skin:Icon(icon, { parent = row })
                return
            end
        end
    end
    skin:IconBorderColor(icon, 0, 0, 0, 0)               -- no-op until a border exists
end

local function ListRow(row)
    local skin = GuildSkin
    if not skin then return end
    local db = skin:DB()
    if row.Background then skin:Fade(row.Background) end
    local sel = row.Selection
    if sel then
        skin:Fade(sel)
        selOwner[sel] = row
        skin:SecureHook(sel, "SetShown", ListSelection, "guild-sel")
        skin:SecureHook(sel, "Show", ListSelection, "guild-sel")
        skin:SecureHook(sel, "Hide", ListSelection, "guild-sel")
    end
    FadeStates(skin, row)
    if row.GuildTabardBorder then skin:Fade(row.GuildTabardBorder) end
    if db.listCards then skin:Box(row, { kind = "panel", inset = LIST_INSET }) end
    Hover(row, LIST_INSET)
    if db.squareIcons and row.IconRing then skin:Fade(row.IconRing) end
    Avatar(skin, row, db.squareIcons)
    TextOf(skin, row.Name)
    if sel then ListSelection(sel) end
end

local function CommunityList(skin, list)
    if not Usable(list) then return end
    skin:FadeRegions(list)                               -- blue menu background + filigree
    if Usable(list.FilligreeOverlay) then skin:FadeRegions(list.FilligreeOverlay) end
    Inset(skin, list.InsetFrame)
    ScrollBar(skin, list.ScrollBar)
    if Usable(list.ScrollBox) then skin:EachRow(list.ScrollBox, ListRow) end
end

-------------------------------------------------------------------------------
-- Chat, buttons
-------------------------------------------------------------------------------
local function Chat(skin, cf)
    local chat = cf.Chat
    if Usable(chat) then
        Inset(skin, chat.InsetFrame)
        ScrollBar(skin, chat.ScrollBar)
    end
    local jump = G("JumpToUnreadButton")
    if Usable(jump) then skin:Button(jump) end
    local eb = cf.ChatEditBox
    if Usable(eb) then skin:EditBox(eb, { inset = { -6, 5, -6, 5 } }) end
    for _, k in ipairs({ "StreamDropdown", "CommunitiesListDropdown", "GuildMemberListDropdown",
                         "CommunityMemberListDropdown" }) do
        if Usable(cf[k]) then skin:Dropdown(cf[k]) end
    end
end

local function ControlButtons(skin, cf)
    local ctl = cf.CommunitiesControlFrame
    if Usable(ctl) then
        for _, k in ipairs({ "CommunitiesSettingsButton", "GuildControlButton", "GuildRecruitmentButton" }) do
            if Usable(ctl[k]) then skin:Button(ctl[k]) end
        end
    end
    for _, k in ipairs({ "InviteButton", "GuildLogButton" }) do
        if Usable(cf[k]) then skin:Button(cf[k]) end
    end
end

-------------------------------------------------------------------------------
-- Member list, member details, applicants
-------------------------------------------------------------------------------
local function MemberRow(row)
    local skin = GuildSkin
    if not skin then return end
    FadeRowArt(skin, row)
    Hover(row)
    Zebra(skin, row)
    local ph = row.ProfessionHeader
    if Usable(ph) then
        for _, k in ipairs({ "Left", "Right", "Middle" }) do
            if ph[k] then skin:Fade(ph[k]) end
        end
        skin:Box(ph, { kind = "panel", inset = { 2, 1, 2, 1 } })
        TextOf(skin, ph.Name)
    end
    for _, k in ipairs({ "Level", "Zone", "Rank", "Note", "GuildInfo" }) do TextOf(skin, row[k]) end
    if row.NameFrame then TextOf(skin, row.NameFrame.Name) end
    if Usable(row.CancelInvitationButton) then skin:Button(row.CancelInvitationButton, { noFont = true }) end
end

local function MemberList(skin, ml)
    if not Usable(ml) then return end
    Inset(skin, ml.InsetFrame)
    ScrollBar(skin, ml.ScrollBar)
    TextOf(skin, ml.MemberCount)
    local cb = ml.ShowOfflineButton
    if Usable(cb) then
        skin:CheckBox(cb)
        TextOf(skin, cb.Text)
    end
    Columns(skin, ml.ColumnDisplay)
    if Usable(ml.ScrollBox) then skin:EachRow(ml.ScrollBox, MemberRow) end
end

local function MemberDetail(skin, f)
    if not Usable(f) then return end
    if Usable(f.Border) then skin:StripFrame(f.Border, { regions = true }) end
    skin:Box(f, { kind = "window", inset = { 4, 0, -6, 1 } })    -- where the dialog border was
    if Usable(f.CloseButton) then skin:CloseButton(f.CloseButton) end
    for _, k in ipairs({ "RemoveButton", "GroupInviteButton" }) do
        if Usable(f[k]) then skin:Button(f[k]) end
    end
    if Usable(f.RankDropdown) then skin:Dropdown(f.RankDropdown) end
    NoteBox(skin, f.NoteBackground)
    NoteBox(skin, f.OfficerNoteBackground)
    TextRegions(skin, f)
end

local function ApplicantRow(row)
    local skin = GuildSkin
    if not skin then return end
    FadeRowArt(skin, row)
    Hover(row)
    Zebra(skin, row)
    for _, k in ipairs({ "CancelInvitationButton", "InviteButton" }) do
        if Usable(row[k]) then skin:Button(row[k], { noFont = true }) end
    end
    TextRegions(skin, row)
end

local function ApplicantList(skin, al)
    if not Usable(al) then return end
    Inset(skin, al.InsetFrame)
    ScrollBar(skin, al.ScrollBar)
    Columns(skin, al.ColumnDisplay)
    if Usable(al.ScrollBox) then skin:EachRow(al.ScrollBox, ApplicantRow) end
end

-------------------------------------------------------------------------------
-- Guild benefits
-------------------------------------------------------------------------------
local PERK_INSET = { 42, 2, 0, 2 }       -- name area right of the 39 px icon
local REWARD_INSET = { 2, 2, 2, 2 }

local function PerkRow(row)
    local skin = GuildSkin
    if not skin then return end
    skin:FadeRegions(row, { keep = row.Icon and { [row.Icon] = true } or nil })
    for _, k in ipairs({ "NormalBorder", "DisabledBorder" }) do
        if Usable(row[k]) then skin:FadeRegions(row[k]) end
    end
    skin:Box(row, { kind = "panel", inset = PERK_INSET })
    Hover(row, PERK_INSET)
    if row.Icon then skin:Icon(row.Icon, { parent = row }) end
    TextOf(skin, row.Name)
end

local function RewardRow(row)
    local skin = GuildSkin
    if not skin then return end
    FadeStates(skin, row)
    skin:Box(row, { kind = "panel", inset = REWARD_INSET })
    Hover(row, REWARD_INSET)
    if row.Icon then skin:Icon(row.Icon, { parent = row }) end
    TextOf(skin, row.Name)
    TextOf(skin, row.SubText)
end

-- guild reputation bar (a texture sized by Blizzard, not a StatusBar)
local function FactionBar(skin, bar)
    if not Usable(bar) then return end
    for _, k in ipairs({ "Left", "Right", "Middle", "BG", "Shadow" }) do
        if bar[k] then skin:Fade(bar[k]) end
    end
    skin:Box(bar, { kind = "inset", anchor = bar.BG, inset = { -1, -1, -1, -1 } })
    TextOf(skin, bar.Label)
    local p = bar.Progress
    if not (p and IsTexture(p)) then return end
    local tex, r, g, b, a = US:Bar()
    if tex then
        if bars[p] == nil then
            local okT, file = pcall(p.GetTexture, p)
            local okC, cr, cg, cb, ca = pcall(p.GetVertexColor, p)
            bars[p] = { tex = okT and file or nil, okC and cr or 1, okC and cg or 1, okC and cb or 1, okC and ca or 1 }
        end
        pcall(p.SetTexture, p, tex)
        if r then pcall(p.SetVertexColor, p, r, g, b, a or 1) end
    elseif bars[p] then
        -- bar style "Blizzard bars": back to the original look
        local o = bars[p]
        if o.tex then pcall(p.SetTexture, p, o.tex) end
        pcall(p.SetVertexColor, p, o[1], o[2], o[3], o[4])
        bars[p] = nil
    end
end

local function Benefits(skin, bf)
    if not Usable(bf) then return end
    skin:FadeRegions(bf)                                 -- inner frame borders between the panels
    local perks = bf.Perks
    if Usable(perks) then
        skin:FadeRegions(perks)
        skin:Box(perks, { kind = "inset" })
        TextOf(skin, perks.TitleText)
        ScrollBar(skin, perks.ScrollBar)
        if Usable(perks.ScrollBox) then skin:EachRow(perks.ScrollBox, PerkRow) end
    end
    local rewards = bf.Rewards
    if Usable(rewards) then
        skin:FadeRegions(rewards)
        skin:Box(rewards, { kind = "inset" })
        TextOf(skin, rewards.TitleText)
        ScrollBar(skin, rewards.ScrollBar)
        if Usable(rewards.ScrollBox) then skin:EachRow(rewards.ScrollBox, RewardRow) end
    end
    local apd = bf.GuildAchievementPointDisplay
    if Usable(apd) then TextOf(skin, apd.SumText) end
    local ff = bf.FactionFrame
    if Usable(ff) then
        TextOf(skin, ff.Label)
        FactionBar(skin, ff.Bar)
    end
end

-------------------------------------------------------------------------------
-- Guild info + news
-------------------------------------------------------------------------------
local function NewsRow(row)
    local skin = GuildSkin
    if not skin then return end
    FadeStates(skin, row)
    Hover(row)
    local h = row.header
    if h then
        skin:Fade(h)
        local ok, shown = pcall(h.IsShown, h)
        HeaderStrip(h, row, ok and shown or false)
    end
    TextOf(skin, row.text)
end

local function GuildDetails(skin, df)
    if not Usable(df) then return end
    skin:FadeRegions(df)                                 -- inner frame borders
    local info = df.Info
    if Usable(info) then
        skin:FadeRegions(info)                           -- parchment, header bars, challenge background, dividers
        skin:Box(info, { kind = "inset", inset = { 1, 0, -14, 0 } })
        local name = info.GetName and info:GetName()
        HeaderStrip(info.Header1, info)
        HeaderStrip(info.Header2, info)
        HeaderStrip(name and G(name .. "Header3"), info)
        TextRegions(skin, info)
        for _, sf in ipairs({ info.MOTDScrollFrame, info.DetailsFrame }) do
            if Usable(sf) and Usable(sf.ScrollBar) then ScrollBar(skin, sf.ScrollBar) end
        end
        local details = Usable(info.DetailsFrame) and info.DetailsFrame:GetScrollChild()
        if Usable(details) then TextOf(skin, details.Details) end
        if type(info.Challenges) == "table" then
            for _, c in ipairs(info.Challenges) do TextRegions(skin, c) end
        end
        for _, k in ipairs({ "EditMOTDButton", "EditDetailsButton" }) do TextRegions(skin, info[k]) end
    end
    local news = df.News
    if Usable(news) then
        skin:FadeRegions(news)
        skin:Box(news, { kind = "inset", inset = { 4, 0, 13, 0 } })
        HeaderStrip(news.Header, news)
        TextRegions(skin, news)
        TextRegions(skin, news.SetFiltersButton)
        ScrollBar(skin, news.ScrollBar)
        if Usable(news.ScrollBox) then skin:EachRow(news.ScrollBox, NewsRow) end
    end
end

-------------------------------------------------------------------------------
-- Guild / community finder, invitations, tickets
-------------------------------------------------------------------------------
local CARD_INSET = { 0, 2, 4, 2 }

local function GuildCard(skin, card)
    if not Usable(card) then return end
    if card.CardBackground then skin:Fade(card.CardBackground) end
    skin:Box(card, { kind = "panel" })
    if Usable(card.RequestJoin) then skin:Button(card.RequestJoin) end
    TextRegions(skin, card)
end

local function CommunityCard(row)
    local skin = GuildSkin
    if not skin then return end
    if row.Background then skin:Fade(row.Background) end
    FadeStates(skin, row)
    skin:Box(row, { kind = "panel", inset = CARD_INSET })
    Hover(row, CARD_INSET)
    TextRegions(skin, row)
end

local function GuildCards(skin, f)
    if not Usable(f) then return end
    if type(f.Cards) == "table" then
        for _, card in ipairs(f.Cards) do GuildCard(skin, card) end
    end
    if Usable(f.PreviousPage) then skin:PageButton(f.PreviousPage, true, { inset = { 6, 6, 6, 6 } }) end
    if Usable(f.NextPage) then skin:PageButton(f.NextPage, false, { inset = { 6, 6, 6, 6 } }) end
    if f.SearchingSpinner then TextOf(skin, f.SearchingSpinner.Label) end
end

local function CommunityCards(skin, f)
    if not Usable(f) then return end
    ScrollBar(skin, f.ScrollBar)
    if Usable(f.ScrollBox) then skin:EachRow(f.ScrollBox, CommunityCard) end
end

-- request-to-join dialog: spec check boxes are pooled and filled in Initialize
local function OnRequestInit(f)
    if GuildSkin then Popup(GuildSkin, f) end
end

local function RequestToJoin(skin, f)
    if not Usable(f) then return end
    skin:SecureHook(f, "Initialize", OnRequestInit, "guild-rtj")
    PopupHooked(skin, f)
end

local function Finder(skin, f)
    if not Usable(f) then return end
    SideTab(skin, f.ClubFinderSearchTab)
    SideTab(skin, f.ClubFinderPendingTab)
    Inset(skin, f.InsetFrame)
    TextRegions(skin, f.InsetFrame)
    local dis = f.DisabledFrame
    if Usable(dis) then
        Inset(skin, dis)                                 -- also the wide background art
        TextRegions(skin, dis)
    end
    Controls(skin, f.OptionsList, 0)
    GuildCards(skin, f.GuildCards)
    GuildCards(skin, f.PendingGuildCards)
    CommunityCards(skin, f.CommunityCards)
    CommunityCards(skin, f.PendingCommunityCards)
    RequestToJoin(skin, f.RequestToJoinFrame)
end

local function Invitation(skin, f)
    if not Usable(f) then return end
    skin:FadeRegions(f, { layers = { BACKGROUND = true } })   -- wide background art (banner and icon stay)
    Inset(skin, f.InsetFrame)
    for _, k in ipairs({ "AcceptButton", "DeclineButton", "ApplyButton" }) do
        if Usable(f[k]) then skin:Button(f[k]) end
    end
    TextRegions(skin, f)
    if Usable(f.WarningDialog) then PopupHooked(skin, f.WarningDialog) end
    RequestToJoin(skin, f.RequestToJoinFrame)
end

local function TicketRow(row)
    local skin = GuildSkin
    if not skin then return end
    FadeRowArt(skin, row)
    Hover(row)
    Zebra(skin, row)
    Controls(skin, row, 0)
end

local function TicketManager(skin, f)
    if not Usable(f) then return end
    PopupHooked(skin, f)
    local im = f.InviteManager
    if not Usable(im) then return end
    skin:FadeRegions(im, { layers = { BACKGROUND = true } })
    if Usable(im.ArtOverlay) then skin:FadeRegions(im.ArtOverlay) end
    skin:Box(im, { kind = "inset" })
    Columns(skin, im.ColumnDisplay)
    if Usable(im.ScrollBox) then skin:EachRow(im.ScrollBox, TicketRow) end
end

-------------------------------------------------------------------------------
-- GuildControlUI (Blizzard_GuildControlUI)
-------------------------------------------------------------------------------
local function OnGuildControlUpdate()
    local f = G("GuildControlUI")
    if GuildSkin and Usable(f) then Popup(GuildSkin, f) end
end

local function GuildControl(skin)
    local f = G("GuildControlUI")
    if not Usable(f) then return end
    for _, n in ipairs(GC_UPDATES) do skin:SecureHook(n, OnGuildControlUpdate, "guild-control") end
    PopupHooked(skin, f)
end

-------------------------------------------------------------------------------
-- Apply / undo
-------------------------------------------------------------------------------
local function Undo()
    undoArmed = false
    for tex in pairs(extras) do pcall(tex.Hide, tex) end
    for icon, mask in pairs(unmasked) do
        if Usable(icon) then pcall(icon.AddMaskTexture, icon, mask) end
    end
    wipe(unmasked)
    for tex, o in pairs(bars) do
        if Usable(tex) then
            if o.tex then pcall(tex.SetTexture, tex, o.tex) end
            pcall(tex.SetVertexColor, tex, o[1], o[2], o[3], o[4])
        end
    end
    wipe(bars)
end

local function ArmUndo(skin)
    if undoArmed then return end
    undoArmed = true
    skin:OnRestore(Undo)
end

local function Apply(skin)
    GuildSkin = skin
    local cf = G("CommunitiesFrame")
    if not Usable(cf) then return end
    skin:Safe(Window, skin, cf)
    skin:Safe(MaxMin, skin, cf.MaximizeMinimizeFrame)
    skin:Safe(CommunityList, skin, cf.CommunitiesList)
    for _, k in ipairs(SIDE_TABS) do skin:Safe(SideTab, skin, cf[k]) end
    skin:Safe(Chat, skin, cf)
    skin:Safe(ControlButtons, skin, cf)
    skin:Safe(MemberList, skin, cf.MemberList)
    skin:Safe(MemberDetail, skin, cf.GuildMemberDetailFrame)
    skin:Safe(ApplicantList, skin, cf.ApplicantList)
    skin:Safe(Benefits, skin, cf.GuildBenefitsFrame)
    skin:Safe(GuildDetails, skin, cf.GuildDetailsFrame)
    skin:Safe(Controls, skin, cf.GuildPreferredPlaySettingsFrame, 0)
    skin:Safe(Finder, skin, cf.GuildFinderFrame)
    skin:Safe(Finder, skin, cf.CommunityFinderFrame)
    for _, k in ipairs({ "InvitationFrame", "TicketFrame", "ClubFinderInvitationFrame" }) do
        skin:Safe(Invitation, skin, cf[k])
    end
    for _, k in ipairs(CF_POPUPS) do skin:Safe(PopupHooked, skin, cf[k]) end
    for _, n in ipairs(GLOBAL_POPUPS) do skin:Safe(PopupHooked, skin, G(n)) end
    skin:Safe(TicketManager, skin, G("CommunitiesTicketManagerDialog"))
    skin:Safe(GuildControl, skin)
    ArmUndo(skin)
end

local listener = {}

US:RegisterSkin({
    key = "guild", label = "Guild & Communities", order = 52,
    desc = "Guild and communities window: list, chat, roster, benefits, info, finder and dialogs.",
    group = "windows",
    addon = "Blizzard_Communities",
    default = "gravity",
    defaults = {
        listCards = true,         -- flat card behind every community list entry
        squareIcons = true,       -- square cropped avatars instead of round icons with rings
        stripedRows = true,       -- faint background on every second member / applicant / invite row
    },
    setup = function(skin)
        GuildSkin = skin
        GUI:On("UISTYLING_ADDON_LOADED", listener, function(_, _, name)
            if name == "Blizzard_GuildControlUI" and skin:IsActive() then skin:Safe(GuildControl, skin) end
        end)
    end,
    apply = Apply,
    options = function(L, ref, H, skin)
        -- structural options: undo everything, then skin again with the new setting
        local function Reskin()
            if skin:IsActive() then
                skin:RestoreTracked()
                US:Call(skin, "apply")
            else
                H.Refresh()
            end
        end
        local S = L:Section("Guild & Communities")
        S:Toggle("Community list cards", H.Get(ref, "listCards"), H.Set(ref, "listCards", Reskin),
            "A flat card behind every guild and community in the list on the left.")
        S:Toggle("Square community icons", H.Get(ref, "squareIcons"), H.Set(ref, "squareIcons", Reskin),
            "Cropped square avatars with a pixel border instead of Blizzard's round icons and rings.")
        S:Toggle("Striped rows", H.Get(ref, "stripedRows"), H.Set(ref, "stripedRows"),
            "A faint background on every second row of the member, applicant and invite lists.")
    end,
    note = "Chat messages keep the chat font. The guild news boss model, the avatar picker grid, the voice chat, "
        .. "calendar and add-to-chat buttons, the guild name alert and the bank tab icons of Guild Control keep "
        .. "Blizzard's art. Avatars that come from an atlas stay uncropped.",
})
