-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Friends / Social skin
-- Two generations of the social window, both skinned when present:
--   FriendsFrame (Blizzard_FriendsFrame): contacts list + top tabs, Battle.net
--     bar (status dropdown, broadcast, contacts menu), ignore list window,
--     Who (search, column headers, list), Raid tab (RaidFrame + RaidInfoFrame),
--     Quick Join, bottom tabs
--   SocialUIFrame (Blizzard_SocialUI, the redesigned window): side icon tabs,
--     Battle.net bar, contacts / recent allies / quick join / requests lists
--     (search + filter, flat contact cards), raid tab buttons, side windows
--     (broadcast, ignore list, raid info, unavailable notice)
-- plus the Add Friend dialog, the Battle.net invite dialog and the
-- "friends of a friend" window.
--
-- Names, notes and broadcasts may be secret: nothing here reads texts.
-- Fonts of the contact rows are user scaled (accessibility text size) and
-- are left alone; user scaled buttons keep their font objects.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Usable = US.Usable

local pcall, type, ipairs = pcall, type, ipairs
local find = string.find

local function G(name) return rawget(_G, name) end

local FriendsSkin

local BUTTON_INSET = { 1, 0, 1, 0 }      -- neighbouring buttons keep a gap
local cardOf = U.WeakTable()             -- card background texture -> card row

local function IsButton(f)
    local ok, is = pcall(f.IsObjectType, f, "Button")
    return ok and is
end

-------------------------------------------------------------------------------
-- Shared pieces
-------------------------------------------------------------------------------
local function TitleAndClose(skin, frame)
    local name = frame.GetName and frame:GetName()
    local tc = frame.TitleContainer
    local title = (tc and tc.TitleText) or frame.TitleText or (name and G(name .. "TitleText"))
    if title then skin:Title(title) end
    local close = frame.CloseButton or (name and G(name .. "CloseButton"))
    if Usable(close) then skin:CloseButton(close) end
end

-- ButtonFrameTemplate / PortraitFrameTemplate windows
local function Window(skin, frame)
    if not Usable(frame) then return end
    skin:StripFrame(frame, { regions = true })
    skin:Box(frame, { kind = "window" })
    TitleAndClose(skin, frame)
end

-- DialogBorderTemplate dialogs (border on the frame or on frame.Border)
local function Dialog(skin, frame)
    if not Usable(frame) then return end
    skin:StripFrame(frame)
    if Usable(frame.Border) then
        skin:StripFrame(frame.Border)
        skin:FadeRegions(frame.Border)
    end
    skin:Box(frame, { kind = "window", title = false })
    if Usable(frame.CloseButton) then skin:CloseButton(frame.CloseButton) end
end

local function Inset(skin, frame)
    if not Usable(frame) then return end
    skin:FadeNineSlice(frame)
    if frame.Bg then skin:Fade(frame.Bg) end
    skin:FadeRegions(frame)
    skin:Box(frame, { kind = "inset" })
end

local function Buttons(skin, list, opts)
    for _, b in ipairs(list) do
        if type(b) == "string" then b = G(b) end
        if Usable(b) then skin:Button(b, opts) end
    end
end

local function Bar(skin, sb)
    if Usable(sb) then skin:ScrollBar(sb) end
end

local function Drop(skin, dd)
    if Usable(dd) then skin:Dropdown(dd) end
end

-- multi-line broadcast edit boxes: nine textures around the field
local function BorderedEditBox(skin, eb)
    if not Usable(eb) then return end
    skin:EditBox(eb, { inset = { -4, -4, -4, -3 } })
end

-------------------------------------------------------------------------------
-- FriendsFrame (classic social window)
-------------------------------------------------------------------------------
-- contacts rows (pooled): invite rows / pending header get flat buttons
local function FriendsRow(row)
    local skin = FriendsSkin
    if Usable(row.AcceptButton) then skin:Button(row.AcceptButton) end
    if Usable(row.DeclineButton) then skin:Button(row.DeclineButton, { noFont = true }) end
    if row.BG and row.RightArrow then            -- pending invites header
        skin:Fade(row.BG)
        skin:Button(row, { noFont = true })
    end
end

local function QuickJoinRow(row)
    local skin = FriendsSkin
    if row.Background and row.Icon then
        skin:Fade(row.Background)
        skin:Box(row, { kind = "panel", inset = { 0, 1, 0, 1 } })
    end
end

local function TopTabs(skin, header)
    local ts = header and header.TabSystem
    if not Usable(ts) then return end
    local children = { ts:GetChildren() }
    for _, tab in ipairs(children) do
        if Usable(tab) and IsButton(tab) then skin:Tab(tab) end
    end
end

local function ColumnHeader(skin, btn)
    if not Usable(btn) then return end
    skin:FadeRegions(btn, { layers = { BACKGROUND = true } })
    skin:Box(btn, { kind = "control", inset = { 0, 4, 2, 4 } })
end

local function RaidInfo(skin)
    local f = G("RaidInfoFrame")
    if not Usable(f) then return end
    for _, n in ipairs({ "RaidInfoDetailHeader", "RaidInfoDetailFooter" }) do
        local t = G(n)
        if t then skin:Fade(t) end
    end
    Dialog(skin, f)
    if Usable(f.Header) then
        skin:FadeRegions(f.Header)
        if f.Header.Text then skin:Text(f.Header.Text) end
    end
    for _, n in ipairs({ "RaidInfoInstanceLabel", "RaidInfoIDLabel" }) do
        local h = G(n)
        if Usable(h) then
            skin:FadeRegions(h)
            skin:Box(h, { kind = "control", inset = { 0, 2, 0, 2 } })
        end
    end
    local close = G("RaidInfoCloseButton")
    if Usable(close) then skin:CloseButton(close) end
    Bar(skin, f.ScrollBar)
    Buttons(skin, { "RaidInfoExtendButton", "RaidInfoCancelButton" })
end

local function ClassicFriends(skin)
    local ff = G("FriendsFrame")
    if not Usable(ff) then return end
    Window(skin, ff)
    local title = G("FriendsFrameTitleText")
    if title then skin:Title(title) end

    local header = ff.FriendsTabHeader
    if Usable(header) then
        TopTabs(skin, header)
        Drop(skin, header.StatusDropdown)
        local bn = header.BattlenetFrame
        if Usable(bn) then
            skin:FadeRegions(bn)
            skin:Box(bn, { kind = "control" })
            if Usable(bn.ContactsMenuButton) then skin:Button(bn.ContactsMenuButton, { noFont = true }) end
            local bc = bn.BroadcastFrame
            if Usable(bc) then
                Dialog(skin, bc)
                BorderedEditBox(skin, bc.EditBox)
                Buttons(skin, { bc.UpdateButton, bc.CancelButton })
            end
            if Usable(bn.UnavailableInfoFrame) then Dialog(skin, bn.UnavailableInfoFrame) end
        end
    end

    -- contacts
    local list = G("FriendsListFrame")
    if Usable(list) then
        Bar(skin, list.ScrollBar)
        if Usable(list.ScrollBox) then skin:EachRow(list.ScrollBox, FriendsRow) end
    end
    Buttons(skin, { "FriendsFrameAddFriendButton", "FriendsFrameSendMessageButton" })

    -- recent allies (classic tab)
    local ra = G("RecentAlliesFrame")
    if Usable(ra) and Usable(ra.List) then Bar(skin, ra.List.ScrollBar) end

    -- ignore list window
    local ig = ff.IgnoreListWindow
    if Usable(ig) then
        Window(skin, ig)
        Buttons(skin, { ig.UnignorePlayerButton })
        Bar(skin, ig.ScrollBar)
    end

    -- who
    local who = G("WhoFrame")
    if Usable(who) then
        local eb = who.EditBox or G("WhoFrameEditBox")
        if Usable(eb) then
            if eb.Backdrop then skin:Fade(eb.Backdrop) end
            skin:EditBox(eb)
        end
        Inset(skin, who.WhoFrameListInset or G("WhoFrameListInset"))
        for i = 1, 4 do ColumnHeader(skin, G("WhoFrameColumnHeader" .. i)) end
        Drop(skin, G("WhoFrameDropdown"))
        Buttons(skin, { "WhoFrameGroupInviteButton", "WhoFrameAddFriendButton", "WhoFrameWhoButton" },
            { inset = BUTTON_INSET })
        Bar(skin, who.ScrollBar)
    end

    -- raid tab (RaidFrame is re-parented by Blizzard between windows)
    Buttons(skin, { "RaidFrameConvertToRaidButton", "RaidFrameRaidInfoButton" })
    local assist = G("RaidFrameAllAssistCheckButton")
    if Usable(assist) then skin:CheckBox(assist) end
    local rf = G("RaidFrame")
    local notIn = rf and rf.RaidFrameNotInRaid
    if Usable(notIn) then Bar(skin, notIn.ScrollingDescriptionScrollBar) end
    RaidInfo(skin)

    -- quick join (classic tab)
    local qj = G("QuickJoinFrame")
    if Usable(qj) and not qj.FilterBar then
        Bar(skin, qj.ScrollBar)
        if Usable(qj.JoinQueueButton) then skin:Button(qj.JoinQueueButton) end
        if Usable(qj.ScrollBox) then skin:EachRow(qj.ScrollBox, QuickJoinRow) end
    end

    for i = 1, 4 do
        local tab = G("FriendsFrameTab" .. i)
        if Usable(tab) then skin:Tab(tab) end
    end
end

-------------------------------------------------------------------------------
-- SocialUIFrame (redesigned social window)
-------------------------------------------------------------------------------
-- flat contact cards; Blizzard swaps the card atlas per state
local function PaintCard(row, atlas)
    local skin = FriendsSkin
    local box = skin:GetBox(row)
    if not box then return end
    local pr, pg, pb = T:Color("panel")
    local br, bgc, bb, ba = T:Color("border")
    local bgA, bdA = 0.55, (ba or 1) * 0.8
    if type(atlas) == "string" then
        if find(atlas, "disabled", 1, true) then
            bgA, bdA = 0.25, bdA * 0.5
        elseif find(atlas, "battleNet", 1, true) then
            br, bgc, bb, bdA = 0.0, 0.6, 0.9, 0.8
        end
    end
    box.bg:SetVertexColor(pr, pg, pb, bgA)
    skin:BoxBorder(row, br, bgc, bb, bdA)
end

local function OnCardAtlas(bg, atlas)
    local row = cardOf[bg]
    if row then PaintCard(row, atlas) end
end

local function SocialRow(row)
    local skin = FriendsSkin
    if not skin:DB().flatCards then return end
    local bg = row.Background
    if not (Usable(bg) and IsButton(row) and bg.GetAtlas) then return end
    skin:Fade(bg)
    skin:Box(row, { kind = "panel", inset = { 1, 1, 1, 1 } })
    if not cardOf[bg] then
        cardOf[bg] = row
        skin:SecureHook(bg, "SetAtlas", OnCardAtlas, "social-card")
    end
    local ok, atlas = pcall(bg.GetAtlas, bg)
    PaintCard(row, ok and atlas or nil)
end

local function Contacts(skin, c)
    if not Usable(c) then return end
    local fb = c.FilterBar
    if Usable(fb) then
        Drop(skin, fb.SearchFilterDropdown)
        if Usable(fb.SearchBar) then skin:EditBox(fb.SearchBar) end
    end
    if c.TopDivider then skin:Fade(c.TopDivider) end
    if c.BottomDivider then skin:Fade(c.BottomDivider) end
    if Usable(c.ActionButton) then skin:Button(c.ActionButton, { noFont = true }) end
    Bar(skin, c.ScrollBar)
    if Usable(c.ScrollBox) then skin:EachRow(c.ScrollBox, SocialRow) end
    -- quick join (social view)
    if Usable(c.JoinQueueButton) then skin:Button(c.JoinQueueButton, { noFont = true }) end
    -- raid tab (social view): only the controls; group / player frames are secure unit buttons
    if Usable(c.AllAssistCheckButton) then skin:CheckBox(c.AllAssistCheckButton) end
    Buttons(skin, { c.RaidInfoButton, c.ConvertToRaidButton }, { noFont = true })
end

-- side icon tabs (pooled, re-acquired on every refresh)
local function SocialTabState(tab, checked)
    local skin = FriendsSkin
    if not skin:GetBox(tab) then return end
    if checked then
        skin:BoxBorder(tab, T:Accent())
    else
        local r, g, b, a = T:Color("border")
        skin:BoxBorder(tab, r, g, b, a)
    end
end

local function SocialTab(skin, tab)
    if not Usable(tab) then return end
    if tab.Background then skin:Fade(tab.Background) end
    if tab.SelectedTexture then skin:KeepFaded(tab.SelectedTexture) end
    skin:Box(tab, { kind = "control", inset = { 0, 1, 4, 1 } })
    skin:SecureHook(tab, "SetChecked", SocialTabState, "social-tab")
    local sel = tab.SelectedTexture
    SocialTabState(tab, sel and sel.IsShown and sel:IsShown() or false)
end

local function OnSocialTabs(frame)
    local skin = FriendsSkin
    local ok, iter, state, init = pcall(frame.EnumerateTabs, frame)
    if not ok or type(iter) ~= "function" then return end
    for tab in iter, state, init do skin:Safe(SocialTab, skin, tab) end
end

local CONTENT_KEYS = { "FriendsList", "RecentAlliesList", "QuickJoinFrame", "FriendRequestsList", "RaidFrame",
                       "RecruitAFriendFrame" }

local function SideWindows(skin, f)
    local bc = f.BattleNetBroadcastFrame
    if Usable(bc) then
        Dialog(skin, bc)
        BorderedEditBox(skin, bc.EditBox)
        Buttons(skin, { bc.UpdateButton, bc.CancelButton }, { noFont = true })
    end
    if Usable(f.BattleNetUnavailableNoticeFrame) then Dialog(skin, f.BattleNetUnavailableNoticeFrame) end
    local ig = f.IgnoreListFrame
    if Usable(ig) then
        Window(skin, ig)
        Buttons(skin, { ig.BlockButton, ig.UnblockButton }, { noFont = true })
        Bar(skin, ig.ScrollBar)
    end
    local ri = f.RaidInfoFrame
    if Usable(ri) then
        skin:FadeRegions(ri)                        -- rock insets + metal edges
        skin:Box(ri, { kind = "window", title = false })
        if Usable(ri.CloseButton) then skin:CloseButton(ri.CloseButton) end
        Bar(skin, ri.ScrollBar)
        if Usable(ri.ExtendButton) then skin:Button(ri.ExtendButton, { noFont = true }) end
    end
end

local function OnSocialShow(frame)
    local skin = FriendsSkin
    for _, k in ipairs(CONTENT_KEYS) do skin:Safe(Contacts, skin, frame[k]) end
    skin:Safe(SideWindows, skin, frame)
    OnSocialTabs(frame)
end

local function SocialFrame(skin)
    local f = G("SocialUIFrame")
    if not Usable(f) then return end
    Window(skin, f)
    local bar = f.BattleNetBar
    if Usable(bar) then
        if bar.Background then skin:Fade(bar.Background) end
        skin:Box(bar, { kind = "panel" })
        local cc = bar.ControlsContainer
        if Usable(cc) then
            if cc.BattleNetBackground then skin:Fade(cc.BattleNetBackground) end
            Drop(skin, cc.OnlineStatusDropdown)
            if Usable(cc.BattleNetMenuButton) then skin:Box(cc.BattleNetMenuButton, { kind = "control" }) end
        end
    end
    skin:SecureHook(f, "RefreshTabs", OnSocialTabs, "social-refresh-tabs")
    skin:HookScript(f, "OnShow", OnSocialShow, "social-show")
    OnSocialShow(f)
end

-------------------------------------------------------------------------------
-- Dialogs: Add Friend, Battle.net invite, friends of a friend
-------------------------------------------------------------------------------
local function Dialogs(skin)
    local af = G("AddFriendFrame")
    if Usable(af) then
        Dialog(skin, af)
        local entry = af.EntryFrame or G("AddFriendEntryFrame")
        if Usable(entry) then
            local eb = G("AddFriendNameEditBox")
            if Usable(eb) then skin:EditBox(eb) end
            Buttons(skin, { entry.AcceptButton, entry.CancelButton }, { noFont = true })
        end
        local info = af.InfoFrame or G("AddFriendInfoFrame")
        if Usable(info) then Buttons(skin, { info.OkayButton }, { noFont = true }) end
    end
    local inv = G("BattleNetInviteFrame")
    if Usable(inv) then
        Dialog(skin, inv)
        Buttons(skin, { inv.SendButton, inv.CancelButton }, { noFont = true })
    end
    local fof = G("FriendsFriendsFrame")
    if Usable(fof) then
        Dialog(skin, fof)
        Drop(skin, fof.FriendsDropdown)
        Buttons(skin, { fof.SendRequestButton, fof.CloseButton }, { noFont = true })
        local sfb = fof.ScrollFrameBorder
        if Usable(sfb) then Inset(skin, sfb) end
        Bar(skin, fof.ScrollBar)
    end
end

-------------------------------------------------------------------------------
-- Registration
-------------------------------------------------------------------------------
local function Apply(skin)
    skin:Safe(ClassicFriends, skin)
    skin:Safe(SocialFrame, skin)
    skin:Safe(Dialogs, skin)
end

local listener = {}

FriendsSkin = US:RegisterSkin({
    key = "friends", label = "Friends & Social", order = 50,
    desc = "Friends list, Who, Raid, Quick Join, ignore list and the Add Friend dialog.",
    group = "windows",
    default = "gravity",
    defaults = {
        flatCards = true,         -- redesigned social window: flat contact cards
    },
    setup = function(skin)
        -- the redesigned window and the raid tab come with their own Blizzard addons
        GUI:On("UISTYLING_ADDON_LOADED", listener, function(_, _, name)
            if (name == "Blizzard_SocialUI" or name == "Blizzard_RaidFrame" or name == "Blizzard_QuickJoin"
                or name == "Blizzard_AddFriend") and skin:IsActive() then
                US:Call(skin, "apply")
            end
        end)
    end,
    apply = Apply,
    options = function(L, ref, H, skin)
        local function Reskin()
            if skin:IsActive() then
                skin:RestoreTracked()
                US:Call(skin, "apply")
            else
                H.Refresh()
            end
        end
        local S = L:Section("Friends & Social")
        S:Toggle("Flat contact cards", H.Get(ref, "flatCards"), H.Set(ref, "flatCards", Reskin),
            "Redesigned social window: flat cards instead of Blizzard's card art. Battle.net friends get a blue "
                .. "border, offline contacts a dimmed card.")
    end,
    note = "Contact names keep Blizzard's (user scaled) fonts. Raid group member buttons are secure and keep "
        .. "Blizzard's look; so does the role selection dialog of Quick Join.",
})
