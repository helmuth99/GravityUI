-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Group Finder
-- PVEFrame shell (window, tabs at the bottom, left category bar) and its
-- panels: Dungeon Finder (LFDQueueFrame), Raid Finder, Premade Groups
-- (LFGListFrame: categories, search panel, application viewer, entry
-- creation, dialogs), Mythic+ (ChallengesFrame, Blizzard_ChallengesUI) and
-- the PvP tab (PVPQueueFrame / HonorFrame / ConquestFrame, Blizzard_PVPUI).
--
-- Taint / secret notes:
--   * Premade group search results and applicants carry SECRET values in
--     Midnight: their rows are styled purely visually (fonts, own boxes,
--     faded art). No text, name, id or color of them is ever read.
--   * The window tree is treated as protected (Frame Mover places PVEFrame
--     through the restricted environment): the skin applies / restores out of
--     combat only (combat = true), and hook callbacks that fire in combat
--     queue one re-apply for after combat instead of touching anything.
--   * Load-on-demand parts (Mythic+, PvP) are styled when their addon loads
--     (UISTYLING_ADDON_LOADED); every Blizzard key is optional.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme

local type, ipairs = type, ipairs
local Usable = US.Usable

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function G(name)
    local f = _G[name]
    if Usable(f) then return f end
    return nil
end

local function FadeKeys(skin, frame, keys, keep)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then
            if keep then skin:KeepFaded(r) else skin:Fade(r) end
        end
    end
end

local function FadeNames(skin, names)
    for _, n in ipairs(names) do
        local r = _G[n]
        if type(r) == "table" and r.SetAlpha then skin:Fade(r) end
    end
end

local function TextIf(skin, fs, opts)
    if fs then skin:Text(fs, opts) end
end

local function Btn(skin, b, opts)
    if Usable(b) then skin:Button(b, opts) end
end

local function IconButton(skin, b)
    if Usable(b) then skin:Button(b, { noFont = true }) end
end

local function DD(skin, dd)
    if Usable(dd) then skin:Dropdown(dd) end
end

local function SB(skin, sb)
    if Usable(sb) then skin:ScrollBar(sb) end
end

-- InsetFrameTemplate
local function Inset(skin, f)
    if not Usable(f) then return end
    skin:FadeNineSlice(f)
    if f.Bg then skin:Fade(f.Bg) end
    skin:FadeRegions(f, { layers = { BACKGROUND = true, BORDER = true } })
    skin:Box(f, { kind = "inset" })
end

-- InputScrollFrameTemplate (multi line text input)
local INPUT_SCROLL_ART = { "TopLeftTex", "TopRightTex", "TopTex", "BottomLeftTex", "BottomRightTex", "BottomTex",
                           "LeftTex", "RightTex", "MiddleTex" }
local function InputScroll(skin, sf)
    if not Usable(sf) then return end
    FadeKeys(skin, sf, INPUT_SCROLL_ART)
    skin:Box(sf, { kind = "control", inset = { -4, -4, -4, -4 } })
    SB(skin, sf.ScrollBar)
end

-- in combat: no changes, one re-apply after combat instead
local function Guard(skin)
    if not InCombatLockdown() then return true end
    GUI:RunOOC(function()
        if skin:IsActive() then US:Call(skin, "apply") end
    end, "uistyling-lfg-reapply")
    return false
end

local function Rows(skin, box, fn)
    if not Usable(box) or type(box.ForEachFrame) ~= "function" then return end
    skin:EachRow(box, function(row)
        if Guard(skin) then fn(skin, row) end
    end)
end

-------------------------------------------------------------------------------
-- Category buttons (left bar of PVEFrame / PvP tab) with selection border
-------------------------------------------------------------------------------
local selected = U.WeakTable()     -- button -> true while selected

local function CatBorder(skin, b, hover)
    if not skin:GetBox(b) then return end
    if hover or selected[b] then
        skin:BoxBorder(b, T:Accent())
    else
        local r, g, bl, a = T:Color("border")
        skin:BoxBorder(b, r, g, bl, (a or 1) * 0.8)
    end
end

local function CategoryButton(skin, b)
    if not Usable(b) then return end
    FadeKeys(skin, b, { "bg", "background", "Background", "ring", "Ring", "Border", "border" })
    local hl = b.GetHighlightTexture and b:GetHighlightTexture()
    if hl then skin:KeepFaded(hl) end
    skin:Box(b, { kind = "panel", inset = { 2, 2, 2, 2 } })
    local icon = b.icon or b.Icon
    if icon then skin:Icon(icon, { parent = b }) end
    TextIf(skin, b.name or b.Name)
    skin:HookScript(b, "OnEnter", function(self) CatBorder(skin, self, true) end, "lfg-cat-enter")
    skin:HookScript(b, "OnLeave", function(self) CatBorder(skin, self, false) end, "lfg-cat-leave")
    CatBorder(skin, b, false)
end

-- buttons of a bar; index = selected one (nil: keep the remembered state)
local function SelectIn(skin, buttons, index)
    for i, b in ipairs(buttons) do
        if index ~= nil then selected[b] = (i == index) or nil end
        CatBorder(skin, b, false)
    end
end

local function GroupButtons()
    local gf = GroupFinderFrame
    local out = {}
    for i = 1, 4 do
        local b = (Usable(gf) and gf["groupButton" .. i]) or G("GroupFinderFrameGroupButton" .. i)
        if Usable(b) then out[#out + 1] = b end
    end
    return out
end

local function PvPButtons()
    local q = PVPQueueFrame
    local out = {}
    for i = 1, 4 do
        local b = (Usable(q) and q["CategoryButton" .. i]) or G("PVPQueueFrameCategoryButton" .. i)
        if Usable(b) then out[#out + 1] = b end
    end
    return out
end

-- initial selection from the frame's own (non secret) selection field
local function InitialSelection(buttons, owner)
    local sel = Usable(owner) and owner.selection
    if not sel then return nil end
    for i, b in ipairs(buttons) do
        if b == sel then return i end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Role buttons, rewards
-------------------------------------------------------------------------------
local function RoleButton(skin, b)
    if not Usable(b) then return end
    FadeKeys(skin, b, { "background", "Background" })
    if Usable(b.checkButton) then skin:CheckBox(b.checkButton) end
    if Usable(b.CheckButton) then skin:CheckBox(b.CheckButton) end
end

-- LFGRewardsLootTemplate / LargeItemButtonTemplate
local function RewardItem(skin, btn)
    if not Usable(btn) then return end
    FadeKeys(skin, btn, { "NameFrame" })
    skin:ItemButton(btn, { icon = btn.Icon })
    TextIf(skin, btn.Name)
    TextIf(skin, btn.Count, { outline = "OUTLINE" })
end

-- LFGRewardFrameTemplate (random dungeon / raid finder rewards)
local REWARD_TEXTS = { "title", "description", "rewardsLabel", "rewardsDescription", "xpLabel", "xpAmount" }
local function RewardFrame(skin, f)
    if not Usable(f) then return end
    for _, k in ipairs(REWARD_TEXTS) do TextIf(skin, f[k]) end
    local name = f.GetName and f:GetName()
    if name then
        for i = 1, 20 do
            local b = _G[name .. "Item" .. i]
            if not b then break end
            RewardItem(skin, b)
        end
    end
    if f.MoneyReward then RewardItem(skin, f.MoneyReward) end
end

-------------------------------------------------------------------------------
-- Shell (PVEFrame)
-------------------------------------------------------------------------------
local SHELL_ART = { "PVEFrameBlueBg", "PVEFrameTLCorner", "PVEFrameTRCorner", "PVEFrameBRCorner", "PVEFrameBLCorner",
                    "PVEFrameLLVert", "PVEFrameRLVert", "PVEFrameBottomLine", "PVEFrameTopLine", "PVEFrameTopFiller",
                    "PVEFrameBottomFiller", "PVEFrameTitleBg" }

local function SkinShell(skin)
    local f = PVEFrame
    if not Usable(f) then return end
    skin:StripFrame(f)
    FadeKeys(skin, f, { "shadows", "Shadows" })
    FadeNames(skin, SHELL_ART)
    skin:Box(f, { kind = "window" })
    local title = (f.TitleContainer and f.TitleContainer.TitleText) or _G.PVEFrameTitleText
    if title then skin:Title(title) end
    local close = f.CloseButton or G("PVEFrameCloseButton")
    if Usable(close) then skin:CloseButton(close) end
    Inset(skin, G("PVEFrameLeftInset"))
    local seen = {}
    for i = 1, 6 do
        local tab = G("PVEFrameTab" .. i)
        if tab then seen[tab] = true skin:Tab(tab) end
    end
    if type(f.Tabs) == "table" then
        for _, tab in ipairs(f.Tabs) do
            if Usable(tab) and not seen[tab] then skin:Tab(tab) end
        end
    end
    local buttons = GroupButtons()
    for _, b in ipairs(buttons) do CategoryButton(skin, b) end
    SelectIn(skin, buttons, InitialSelection(buttons, GroupFinderFrame))
    skin:SecureHook("GroupFinderFrame_SelectGroupButton", function(index)
        if type(index) == "number" then SelectIn(skin, GroupButtons(), index) end
    end, "lfg-select")
end

-------------------------------------------------------------------------------
-- Dungeon Finder / Raid Finder
-------------------------------------------------------------------------------
local ROLES = { "Tank", "Healer", "DPS", "Leader" }

local function SpecificRow(skin, row)
    if Usable(row.enableButton) then skin:CheckBox(row.enableButton, { inset = 3, markInset = 6 }) end
    TextIf(skin, row.instanceName)
    TextIf(skin, row.level)
end

local function SkinDungeonFinder(skin, keepArt)
    Inset(skin, G("LFDParentFrameInset"))
    FadeNames(skin, { "LFDParentFrameRoleBackground" })
    if not keepArt then FadeNames(skin, { "LFDQueueFrameBackground" }) end
    for _, r in ipairs(ROLES) do RoleButton(skin, G("LFDQueueFrameRoleButton" .. r)) end
    DD(skin, G("LFDQueueFrameTypeDropdown"))
    TextIf(skin, _G.LFDQueueFrameTypeDropdownName)
    Btn(skin, G("LFDQueueFrameFindGroupButton"))
    local rs = G("LFDQueueFrameRandomScrollFrame")
    if rs then SB(skin, rs.ScrollBar) end
    RewardFrame(skin, G("LFDQueueFrameRandomScrollFrameChildFrame"))
    local q = LFDQueueFrame
    if Usable(q) then
        for _, k in ipairs({ "Specific", "Follower" }) do
            local p = q[k]
            if Usable(p) then
                SB(skin, p.ScrollBar)
                Rows(skin, p.ScrollBox, SpecificRow)
            end
        end
    end
end

local function SkinRaidFinder(skin, keepArt)
    Inset(skin, G("RaidFinderFrameRoleInset"))
    Inset(skin, G("RaidFinderFrameBottomInset"))
    FadeNames(skin, { "RaidFinderFrameRoleBackground" })
    if not keepArt then FadeNames(skin, { "RaidFinderQueueFrameBackground" }) end
    for _, r in ipairs(ROLES) do RoleButton(skin, G("RaidFinderQueueFrameRoleButton" .. r)) end
    DD(skin, G("RaidFinderQueueFrameSelectionDropdown"))
    Btn(skin, G("RaidFinderFrameFindRaidButton"))
    local sf = G("RaidFinderQueueFrameScrollFrame")
    if sf then SB(skin, sf.ScrollBar) end
    RewardFrame(skin, G("RaidFinderQueueFrameScrollFrameChildFrame"))
end

-------------------------------------------------------------------------------
-- Premade Groups (LFGListFrame) - rows are visual only (secret data)
-------------------------------------------------------------------------------
local function LFGCatState(skin, b, hover)
    if not skin:GetBox(b) then return end
    local sel = b.SelectedTexture and b.SelectedTexture.IsShown and b.SelectedTexture:IsShown()
    if hover or sel then
        skin:BoxBorder(b, T:Accent())
    else
        local r, g, bl, a = T:Color("border")
        skin:BoxBorder(b, r, g, bl, a or 1)
    end
end

local function LFGCategoryButton(skin, b)
    if not Usable(b) then return end
    FadeKeys(skin, b, { "Cover" })
    FadeKeys(skin, b, { "SelectedTexture", "HighlightTexture" }, true)
    skin:Box(b, { kind = "border", inset = { 5, 5, 5, 5 } })
    TextIf(skin, b.Label)
    skin:HookScript(b, "OnEnter", function(self) LFGCatState(skin, self, true) end, "lfg-list-cat-enter")
    skin:HookScript(b, "OnLeave", function(self) LFGCatState(skin, self, false) end, "lfg-list-cat-leave")
    LFGCatState(skin, b, false)
end

local function LFGCategories(skin, cs)
    if not (Usable(cs) and type(cs.CategoryButtons) == "table") then return end
    for _, b in ipairs(cs.CategoryButtons) do LFGCategoryButton(skin, b) end
end

local SEARCH_TEXTS = { "Name", "ActivityName", "Playstyle", "ExpirationTime", "PendingLabel" }
local function SearchRow(skin, row)
    FadeKeys(skin, row, { "ResultBG" })
    skin:Box(row, { kind = "panel", inset = { 3, 2, 3, 0 } })
    for _, k in ipairs(SEARCH_TEXTS) do TextIf(skin, row[k]) end       -- font only, never read
    IconButton(skin, row.CancelButton)
end

local MEMBER_TEXTS = { "Name", "ItemLevel", "Rating" }
local function ApplicantRow(skin, row)
    FadeKeys(skin, row, { "Background" })
    skin:Box(row, { kind = "panel", inset = { 1, 1, 1, 1 } })
    TextIf(skin, row.Status)
    Btn(skin, row.InviteButton)
    IconButton(skin, row.DeclineButton)
    IconButton(skin, row.InviteButtonSmall)
    local members = type(row.Members) == "table" and row.Members or { row.Member1 }
    for _, m in ipairs(members) do
        if Usable(m) then
            for _, k in ipairs(MEMBER_TEXTS) do TextIf(skin, m[k]) end
        end
    end
end

local function Requirement(skin, f)
    if not Usable(f) then return end
    if Usable(f.CheckButton) then skin:CheckBox(f.CheckButton) end
    if Usable(f.EditBox) then skin:EditBox(f.EditBox) end
    if Usable(f.Dropdown) then skin:Dropdown(f.Dropdown) end
    TextIf(skin, f.Label)
end

local function Dialog(skin, d)
    if not Usable(d) then return end
    FadeKeys(skin, d, { "Border", "Bg", "Background" })
    skin:Box(d, { kind = "window", title = false })
    TextIf(skin, d.Label)
    for _, k in ipairs({ "SignUpButton", "CancelButton", "AcceptButton", "DeclineButton", "AcknowledgeButton" }) do
        Btn(skin, d[k])
    end
    for _, k in ipairs({ "HealerButton", "TankButton", "DamagerButton" }) do RoleButton(skin, d[k]) end
    InputScroll(skin, d.Description)
    for _, k in ipairs({ "GroupName", "ActivityName", "RoleDescription", "Role", "OfflineNotice" }) do TextIf(skin, d[k]) end
end

local function SkinPremade(skin)
    local L = LFGListFrame
    if not Usable(L) then return end

    local cs = L.CategorySelection
    if Usable(cs) then
        Inset(skin, cs.Inset)
        if cs.Inset then FadeKeys(skin, cs.Inset, { "CustomBG" }) end
        TextIf(skin, cs.Label)
        Btn(skin, cs.FindGroupButton)
        Btn(skin, cs.StartGroupButton)
        LFGCategories(skin, cs)
    end
    skin:SecureHook("LFGListCategorySelection_UpdateCategoryButtons", function(self)
        if Guard(skin) then LFGCategories(skin, self) end
    end, "lfg-list-cats")

    local na = L.NothingAvailable
    if Usable(na) then
        Inset(skin, na.Inset)
        if na.Inset then FadeKeys(skin, na.Inset, { "CustomBG" }) end
        TextIf(skin, na.Label)
    end

    local sp = L.SearchPanel
    if Usable(sp) then
        TextIf(skin, sp.CategoryName)
        DD(skin, sp.FilterButton)
        if Usable(sp.SearchBox) then skin:EditBox(sp.SearchBox) end
        local ac = sp.AutoCompleteFrame
        if Usable(ac) then
            FadeKeys(skin, ac, { "BottomLeftBorder", "BottomRightBorder", "BottomBorder", "LeftBorder", "RightBorder" })
            skin:Box(ac, { kind = "panel" })
        end
        IconButton(skin, sp.RefreshButton)
        Inset(skin, sp.ResultsInset)
        TextIf(skin, sp.NoResultsFound)
        for _, k in ipairs({ "StartGroupButton", "BackButton", "BackToGroupButton", "SignUpButton" }) do Btn(skin, sp[k]) end
        SB(skin, sp.ScrollBar)
        Rows(skin, sp.ScrollBox, SearchRow)
    end

    local av = L.ApplicationViewer
    if Usable(av) then
        Inset(skin, av.Inset)
        for _, k in ipairs({ "EntryName", "PrivateGroup", "ItemLevel", "NoApplicants" }) do TextIf(skin, av[k]) end
        if av.DescriptionFrame then TextIf(skin, av.DescriptionFrame.Text) end
        local headers = { av.NameColumnHeader, av.RoleColumnHeader, av.ItemLevelColumnHeader, av.RatingColumnHeader,
                          G("LFGApplicationViewerRatingColumnHeader") }
        for i = 1, 5 do Btn(skin, headers[i]) end
        IconButton(skin, av.RefreshButton)
        if Usable(av.AutoAcceptButton) then
            skin:CheckBox(av.AutoAcceptButton)
            TextIf(skin, av.AutoAcceptButton.Label)
        end
        for _, k in ipairs({ "RemoveEntryButton", "EditButton", "BrowseGroupsButton" }) do Btn(skin, av[k]) end
        SB(skin, av.ScrollBar)
        Rows(skin, av.ScrollBox, ApplicantRow)
    end

    local ec = L.EntryCreation
    if Usable(ec) then
        Inset(skin, ec.Inset)
        if ec.Inset then FadeKeys(skin, ec.Inset, { "CustomBG" }) end
        for _, k in ipairs({ "Label", "NameLabel", "DescriptionLabel" }) do TextIf(skin, ec[k]) end
        if Usable(ec.Name) then skin:EditBox(ec.Name) end
        for _, k in ipairs({ "GroupDropdown", "ActivityDropdown", "PlayStyleDropdown" }) do DD(skin, ec[k]) end
        InputScroll(skin, ec.Description)
        for _, k in ipairs({ "ItemLevel", "PvpItemLevel", "PVPRating", "MythicPlusRating",
                             "CrossFactionGroup", "PrivateGroup", "VoiceChat" }) do
            Requirement(skin, ec[k])
        end
        Btn(skin, ec.ListGroupButton)
        Btn(skin, ec.CancelButton)
        local af = ec.ActivityFinder
        local d = Usable(af) and af.Dialog
        if Usable(d) then
            FadeKeys(skin, d, { "Bg", "Border", "BorderFrame" })
            skin:Box(d, { kind = "window", title = false, accent = false })
            if Usable(d.EntryBox) then skin:EditBox(d.EntryBox) end
            SB(skin, d.ScrollBar)
            Btn(skin, d.SelectButton)
            Btn(skin, d.CancelButton)
        end
    end

    Dialog(skin, G("LFGListApplicationDialog"))
    Dialog(skin, G("LFGListInviteDialog"))
end

-------------------------------------------------------------------------------
-- Mythic+ (Blizzard_ChallengesUI, load on demand)
-------------------------------------------------------------------------------
local function DungeonIcons(skin, f)
    if type(f.DungeonIcons) ~= "table" then return end
    for _, icon in ipairs(f.DungeonIcons) do
        if Usable(icon) then
            FadeKeys(skin, icon, { "Border" })
            if icon.Icon then skin:Icon(icon.Icon, { parent = icon }) end
            TextIf(skin, icon.HighestLevel, { outline = "OUTLINE" })
        end
    end
end

local function SkinChallenges(skin, keepArt)
    local f = ChallengesFrame
    if not Usable(f) then return end
    Inset(skin, G("ChallengesFrameInset"))
    if not keepArt then FadeKeys(skin, f, { "Background" }) end
    DungeonIcons(skin, f)
    if type(f.Update) == "function" then
        skin:SecureHook(f, "Update", function(self) if Guard(skin) then DungeonIcons(skin, self) end end, "lfg-mplus")
    end
    skin:HookScript(f, "OnShow", function(self) if Guard(skin) then DungeonIcons(skin, self) end end, "lfg-mplus-show")
end

-------------------------------------------------------------------------------
-- PvP tab (Blizzard_PVPUI, load on demand)
-------------------------------------------------------------------------------
local function PvPRoles(skin, owner)
    if not Usable(owner) then return end
    local lists = { owner, owner.RoleList }
    for _, l in ipairs(lists) do
        if Usable(l) then
            for _, k in ipairs({ "TankIcon", "HealerIcon", "DPSIcon" }) do RoleButton(skin, l[k]) end
        end
    end
end

local function SkinPvP(skin)
    local q = PVPQueueFrame
    if Usable(q) then
        local buttons = PvPButtons()
        for _, b in ipairs(buttons) do CategoryButton(skin, b) end
        SelectIn(skin, buttons, InitialSelection(buttons, q))
        Inset(skin, q.HonorInset)
        skin:SecureHook("PVPQueueFrame_SelectButton", function(index)
            if type(index) == "number" then SelectIn(skin, PvPButtons(), index) end
        end, "lfg-pvp-select")
    end
    local h = HonorFrame
    if Usable(h) then
        Inset(skin, h.Inset)
        Btn(skin, h.QueueButton)
        DD(skin, h.TypeDropdown)
        SB(skin, h.SpecificScrollBar)
        PvPRoles(skin, h)
    end
    local c = ConquestFrame
    if Usable(c) then
        Inset(skin, c.Inset)
        Btn(skin, c.JoinButton)
        PvPRoles(skin, c)
    end
end

-------------------------------------------------------------------------------
-- Registration
-------------------------------------------------------------------------------
local LOD = { Blizzard_GroupFinder = true, Blizzard_ChallengesUI = true, Blizzard_PVPUI = true }
local watcher = {}

local function Apply(skin)
    local keepArt = skin:DB().keepArt ~= false
    skin:Safe(SkinShell, skin)
    skin:Safe(SkinDungeonFinder, skin, keepArt)
    skin:Safe(SkinRaidFinder, skin, keepArt)
    skin:Safe(SkinPremade, skin)
    skin:Safe(SkinChallenges, skin, keepArt)
    skin:Safe(SkinPvP, skin)
    -- reward buttons are created / filled on demand
    skin:SecureHook("LFGRewardsFrame_SetItemButton", function(parent, _, index)
        if not (Usable(parent) and type(index) == "number") or not Guard(skin) then return end
        local name = parent.GetName and parent:GetName()
        if name then RewardItem(skin, _G[name .. "Item" .. index]) end
    end, "lfg-rewards")
end

US:RegisterSkin({
    key = "lfg", label = "Group Finder", order = 50,
    desc = "Dungeons & Raids window: tabs, category bar, finder panels, premade groups, Mythic+ and PvP.",
    default = "gravity",
    defaults = {
        keepArt = true,       -- keep the dungeon / raid finder and Mythic+ background pictures
    },
    v1 = "styling.instanceFrames.enabled", v1Default = true,
    combat = true,
    setup = function(skin)
        GUI:On("UISTYLING_ADDON_LOADED", watcher, function(_, _, name)
            if not (LOD[name] and skin:IsActive()) then return end
            GUI:RunOOC(function()
                if skin:IsActive() then US:Call(skin, "apply") end
            end, "uistyling-lfg-reapply")
        end)
    end,
    apply = Apply,
    options = function(L, ref, H)
        local S = L:Section("Group Finder")
        S:Toggle("Keep background pictures", H.Get(ref, "keepArt"), H.Set(ref, "keepArt"),
            "Dungeon Finder, Raid Finder and Mythic+ keep Blizzard's background pictures behind the flat panels.")
        H.Note(S, "Changes apply out of combat. Premade group results are styled visually only (Blizzard protects their data).")
    end,
    note = "Premade group search results and applicants are protected (secret) data: their rows only get the flat look. "
        .. "Delves and other load-on-demand tabs keep Blizzard's look.",
})
