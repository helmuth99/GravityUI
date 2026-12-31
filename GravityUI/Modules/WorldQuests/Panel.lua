-------------------------------------------------------------------------------
-- GravityUI - World Quests: panel at the world map
--   Own frame docked outside the map (right or left, right of the quest log
--   side tabs; maximized map: inside its edge), a small tab at the map opens / closes it (remembered). Title
--   with count, sort + filter menus, search, the list (zone headers on
--   continents), reward totals and a status line.
--   Rows: reward icon + amount, further rewards, type icon, title (quest
--   quality color), time left (red < 1 h, orange < 4 h), watched check,
--   accent bar on the super tracked quest.
--   Left click: super track (+ map to the quest's zone, out of combat),
--   Shift: watch / unwatch (chat input open: quest link), right click: menu.
--   Hover: own tooltip (title, zone, time, faction, rewards) + pin highlight.
-- Everything here is an own frame (children of WorldMapFrame, SetPoint only).
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI:GetModule("WorldQuests")
if not M then return end

local W, T = GUI.Widgets, GUI.Theme
local Num, Call = M.Num, M.Call
local floor, max, min = math.floor, math.max, math.min
local ipairs, pairs = ipairs, pairs

local TITLE_H, TOOL_Y, SEARCH_Y, LIST_Y = 28, 30, 56, 84
local ARROW_TEX = "Interface\\AddOns\\GravityUI\\Media\\Textures\\Arrow"

local panel, tab
local rows = {}

local function DB() return M:DB() end
local function FontSize() return math.max(8, math.min(20, DB().fontSize or 12)) end
local function RowHeight() return max(18, FontSize() + 10) end

-------------------------------------------------------------------------------
-- Fonts of the rows follow the font size setting (and the theme font)
-------------------------------------------------------------------------------
local fonts = setmetatable({}, { __mode = "k" })    -- fs -> { delta, colorKey }

local function RowFont(parent, delta, colorKey)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    fonts[fs] = { delta, colorKey }
    T:Bind(fs, function(f, th) th:ApplyFont(f, FontSize() + delta, nil, colorKey) end, "font")
    return fs
end

local function ApplyFonts()
    for fs, d in pairs(fonts) do T:ApplyFont(fs, FontSize() + d[1], nil, d[2]) end
end

-------------------------------------------------------------------------------
-- Quest type icon (special world quests only)
-------------------------------------------------------------------------------
local atlasOK = {}
local function Atlas(name)
    if not name then return nil end
    local ok = atlasOK[name]
    if ok == nil then
        ok = (C_Texture and C_Texture.GetAtlasInfo and Call(C_Texture.GetAtlasInfo, name)) and true or false
        atlasOK[name] = ok
    end
    return ok and name or nil
end

local function TypeAtlas(e)
    local QT = Enum and Enum.QuestTagType
    local t = e.wqType
    if QT and t then
        if t == QT.PvP then return Atlas("worldquest-icon-pvp-ffa") end
        if t == QT.PetBattle then return Atlas("worldquest-icon-petbattle") end
        if t == QT.Profession then
            local icons = rawget(_G, "WORLD_QUEST_ICONS_BY_PROFESSION")
            return Atlas(type(icons) == "table" and e.tradeskill and icons[e.tradeskill] or nil)
                or Atlas("worldquest-icon-engineering")
        end
        if t == QT.Dungeon then return Atlas("worldquest-icon-dungeon") end
        if t == QT.Raid then return Atlas("worldquest-icon-raid") end
        if t == QT.Invasion then return Atlas("worldquest-icon-burninglegion") end
        if t == QT.DragonRiderRacing then return Atlas("worldquest-icon-race") end
        if QT.WorldBoss and t == QT.WorldBoss then return Atlas("worldquest-icon-boss") end
        if QT.Capstone and t == QT.Capstone then return Atlas("worldquest-Capstone") end
        if QT.Prey and t == QT.Prey then return Atlas("worldquest-prey-crystal") end
    end
    local WQ = Enum and Enum.WorldQuestQuality
    if e.elite and WQ and e.quality == WQ.Epic then return Atlas("worldquest-icon-boss") end
    if e.elite then return Atlas("worldquest-questmarker-dragon") end
    return nil
end
M.TypeAtlas = TypeAtlas

local function TypeName(e)
    local QT = Enum and Enum.QuestTagType
    local t = e.wqType
    if QT and t and t ~= QT.Normal and e.tagName then return e.tagName end
    if e.elite then return rawget(_G, "ELITE") or "Elite" end
    return nil
end

local function TitleColor(e)
    local WQ = Enum and Enum.WorldQuestQuality
    if WQ and e.quality == WQ.Rare then return 0.25, 0.6, 1 end
    if WQ and e.quality == WQ.Epic then return 0.75, 0.4, 1 end
    return T:Color("text")
end

local function SetIcon(tex, r)
    if r and r.icon then
        tex:SetTexture(r.icon)
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        tex:SetDesaturated(false)
        tex:Show()
    else
        tex:Hide()
    end
end

-------------------------------------------------------------------------------
-- Tooltip (own lines only: no Blizzard reward helpers on GameTooltip)
-------------------------------------------------------------------------------
local function RewardLine(r)
    local icon = r.icon and ("|T" .. r.icon .. ":14:14:0:0:64:64:5:59:5:59|t ") or ""
    if r.cat == "gold" then
        local money = GetMoneyString and Call(GetMoneyString, r.amount, true)
        return icon .. (money or M.FormatGold(r.amount))
    end
    local amount = M.AmountText(r)
    local name = r.name or ""
    if r.cat == "gear" and amount ~= "" then
        return icon .. name .. " |cffb0b0b0(" .. GUI:Tr("item level %s"):format(amount) .. ")|r"
    end
    if amount ~= "" then return icon .. amount .. " " .. name end
    return icon .. name
end

function M:ShowTooltip(row, e)
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, row) then return end
    local right = DB().side ~= "LEFT"
    GameTooltip:SetOwner(row, right and "ANCHOR_RIGHT" or "ANCHOR_LEFT")
    local r, g, b = TitleColor(e)
    GameTooltip:AddLine(e.title or "", r, g, b, true)
    local tn = TypeName(e)
    if tn then GameTooltip:AddLine(tn, 0.8, 0.8, 0.8) end
    if e.zoneName and e.zoneName ~= "" then GameTooltip:AddLine(e.zoneName, 0.6, 0.6, 0.62) end
    if e.minutes then
        local tr, tg, tb = M.TimeColor(e.minutes)
        GameTooltip:AddLine(GUI:Tr("Time left: %s"):format(M.FormatTime(e.minutes)), tr or 1, tg or 1, tb or 1)
    end
    if e.factionID and C_Reputation and C_Reputation.GetFactionDataByID then
        local fd = Call(C_Reputation.GetFactionDataByID, e.factionID)
        local name = type(fd) == "table" and M.Str(fd.name)
        if name then GameTooltip:AddLine(GUI:Tr("Faction: %s"):format(name), 0.45, 0.8, 1) end
    end
    GameTooltip:AddLine(" ")
    if not e.haveRewards then
        GameTooltip:AddLine(GUI:Tr("Loading rewards..."), 0.6, 0.6, 0.62)
    elseif #e.rewards == 0 then
        GameTooltip:AddLine(GUI:Tr("No rewards"), 0.6, 0.6, 0.62)
    else
        GameTooltip:AddLine(GUI:Tr("Rewards:"), 1, 0.82, 0)
        for _, rw in ipairs(e.rewards) do
            local cr, cg, cb = M.RewardColor(rw)
            GameTooltip:AddLine(RewardLine(rw), cr, cg, cb)
        end
        if e.firstRep then
            GameTooltip:AddLine(GUI:Tr("Contains a one-time Warband reputation bonus."), 0.45, 0.8, 1, true)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(GUI:Tr("Left-click: super track and show on the map"), 0.6, 0.6, 0.62)
    GameTooltip:AddLine(GUI:Tr("Shift-click: watch / unwatch"), 0.6, 0.6, 0.62)
    GameTooltip:AddLine(GUI:Tr("Right-click: menu"), 0.6, 0.6, 0.62)
    GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- Menus (Blizzard's menu system, own entries only)
-------------------------------------------------------------------------------
local function HasMenu() return MenuUtil and MenuUtil.CreateContextMenu end

function M:RowMenu(owner, e)
    if not HasMenu() then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(e.title or "")
        if M:IsSuperTracked(e.questID) then
            root:CreateButton(GUI:Tr("Stop super tracking"), function() M:SuperTrack(e, false) end)
        else
            root:CreateButton(GUI:Tr("Super track"), function() M:SuperTrack(e) end)
        end
        local WT = Enum and Enum.QuestWatchType
        if WT and M:WatchType(e.questID) == WT.Manual then
            root:CreateButton(GUI:Tr("Stop watching"), function() M:ToggleWatch(e) end)
        else
            root:CreateButton(GUI:Tr("Watch"), function() M:ToggleWatch(e) end)
        end
        local show = root:CreateButton(GUI:Tr("Show on map"), function() M:ShowOnMap(e) end)
        if InCombatLockdown() and show and show.SetEnabled then pcall(show.SetEnabled, show, false) end
        if M:QuestPosition(e) then
            root:CreateButton(GUI:Tr("Set map pin"), function() M:SetMapPin(e) end)
        end
    end)
end

local function LabelOf(list, key)
    for _, it in ipairs(list) do
        if it.key == key then return it.label end
    end
    return list[1].label
end

function M:SortMenu(owner)
    if not HasMenu() then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(GUI:Tr("Sort by"))
        for _, s in ipairs(M.SORTS) do
            root:CreateRadio(GUI:Tr(s.label), function(k) return DB().sort == k end, function(k)
                DB().sort = k
                M:UpdateToolbar()
                M:RequestView()
            end, s.key)
        end
    end)
end

local function FilterChanged()
    M:UpdateToolbar()
    M:RequestView()
    GUI:NotifySettingsChanged()
end

function M:FilterMenu(owner)
    if not HasMenu() then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(GUI:Tr("Rewards"))
        for _, fl in ipairs(M.FILTERS) do
            root:CreateCheckbox(GUI:Tr(fl.label), function(k) return DB().filters[k] ~= false end, function(k)
                DB().filters[k] = not (DB().filters[k] ~= false)
                FilterChanged()
            end, fl.key)
        end
        root:CreateDivider()
        local _, wname = M:WatchedFaction()
        local label = GUI:Tr("Only the watched faction")
        if wname then label = label .. " (" .. wname .. ")" end
        root:CreateCheckbox(label, function() return DB().watchedFaction end, function()
            DB().watchedFaction = not DB().watchedFaction
            FilterChanged()
        end)
        root:CreateCheckbox(GUI:Tr("Group by zone (continent)"), function() return DB().groupZones end, function()
            DB().groupZones = not DB().groupZones
            FilterChanged()
        end)
        root:CreateCheckbox(GUI:Tr("Reward totals"), function() return DB().totals end, function()
            DB().totals = not DB().totals
            M:ApplyPanelSettings()
            FilterChanged()
        end)
        root:CreateDivider()
        root:CreateButton(GUI:Tr("Show all"), function() M:ResetFilters() end)
        root:CreateButton(GUI:Tr("Options"), function() GUI.Options:Open("worldquests") end)
    end)
end

function M:ResetFilters()
    local db = DB()
    for _, fl in ipairs(M.FILTERS) do db.filters[fl.key] = true end
    db.watchedFaction = false
    db.search = ""
    if panel then panel.search:SetText("") end
    FilterChanged()
end

function M:ActiveFilterCount()
    local db, n = DB(), 0
    for _, fl in ipairs(M.FILTERS) do
        if db.filters[fl.key] == false then n = n + 1 end
    end
    if db.watchedFaction then n = n + 1 end
    return n
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------
local function PaintBg(r)
    local item = r.item
    if not item then return end
    if item.header then
        local ar, ag, ab = T:Accent()
        r.bg:SetVertexColor(ar, ag, ab, r.hover and 0.28 or 0.16)
    elseif r.hover then
        local pr, pg, pb = T:Color("panelLight")
        r.bg:SetVertexColor(pr, pg, pb, 0.95)
    elseif r.index % 2 == 0 then
        r.bg:SetVertexColor(1, 1, 1, 0.03)
    else
        r.bg:SetVertexColor(0, 0, 0, 0)
    end
end

local function OnRowClick(self, button)
    local item = self.item
    if not item then return end
    if item.header then
        M.collapsed[item.zone] = not M.collapsed[item.zone] or nil
        M:RequestView()
        return
    end
    local e = item.entry
    if button == "RightButton" then
        GameTooltip:Hide()
        M:RowMenu(self, e)
        return
    end
    if IsShiftKeyDown() then
        if not M:TryChatLink(e) then M:ToggleWatch(e) end
        return
    end
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    M:SuperTrack(e)
    if DB().zoomOnClick then M:ShowOnMap(e) end
end

local function OnRowEnter(self)
    self.hover = true
    PaintBg(self)
    local item = self.item
    if not (item and item.entry) then return end
    M:ShowTooltip(self, item.entry)
    if M.HighlightPin and DB().pinHighlight then M:HighlightPin(item.entry.questID) end
end

local function OnRowLeave(self)
    self.hover = false
    PaintBg(self)
    GameTooltip:Hide()
    if M.HighlightPin then M:HighlightPin(nil) end
end

local function NewRow(i)
    local r = CreateFrame("Button", nil, panel.child)
    r.index = i
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.bg = W:Tex(r, "BACKGROUND")
    r.bg:SetAllPoints()
    r.mark = W:Tex(r, "ARTWORK")
    r.mark:SetWidth(2)
    r.mark:SetPoint("TOPLEFT")
    r.mark:SetPoint("BOTTOMLEFT")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetPoint("LEFT", 5, 0)
    r.amount = RowFont(r, -1)
    r.amount:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
    r.amount:SetJustifyH("LEFT")
    r.time = RowFont(r, -1, "textDim")
    r.time:SetPoint("RIGHT", -5, 0)
    r.time:SetJustifyH("RIGHT")
    r.check = r:CreateTexture(nil, "OVERLAY")
    r.check:SetSize(12, 12)
    r.sec1 = r:CreateTexture(nil, "ARTWORK")
    r.sec2 = r:CreateTexture(nil, "ARTWORK")
    r.type = r:CreateTexture(nil, "ARTWORK")
    r.title = RowFont(r, 0)
    r:SetScript("OnClick", OnRowClick)
    r:SetScript("OnEnter", OnRowEnter)
    r:SetScript("OnLeave", OnRowLeave)
    rows[i] = r
    return r
end

-- lay the row parts out for its content (right side first, the title takes the rest)
local function PaintQuest(r, e, superID, rh)
    local db = DB()
    local isz = rh - 6
    r.icon:SetSize(isz, isz)
    local main = e.main
    if e.haveRewards then
        if main then
            SetIcon(r.icon, main)
            r.amount:SetText(M.AmountText(main))
            r.amount:SetTextColor(M.RewardColor(main))
        else
            r.icon:Hide()
            r.amount:SetText("")
        end
    else
        r.icon:SetTexture(M.WAIT_ICON)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.icon:SetDesaturated(true)
        r.icon:Show()
        r.amount:SetText("...")
        r.amount:SetTextColor(T:Color("textDim"))
    end
    r.amount:SetWidth(max(30, floor(FontSize() * 3.6)))

    -- time (right), watched check, further rewards
    r.time:SetText(M.FormatTime(e.minutes))
    local tr, tg, tb
    if db.timeColors then tr, tg, tb = M.TimeColor(e.minutes) end
    if tr then r.time:SetTextColor(tr, tg, tb) else r.time:SetTextColor(T:Color("textDim")) end
    r.time:SetWidth(max(34, floor(FontSize() * 4.4)))
    local anchor, ax = r.time, -4
    local WT = Enum and Enum.QuestWatchType
    local watched = WT and M:WatchType(e.questID) == WT.Manual
    if watched and Atlas("common-icon-checkmark") then
        r.check:SetAtlas("common-icon-checkmark")
        r.check:ClearAllPoints()
        r.check:SetPoint("RIGHT", anchor, "LEFT", ax, 0)
        r.check:Show()
        anchor, ax = r.check, -3
    else
        r.check:Hide()
    end
    local ssz = max(10, rh - 10)
    local n = 0
    for _, tex in ipairs({ r.sec1, r.sec2 }) do tex:Hide() end
    if db.secondary and e.haveRewards then
        for _, rw in ipairs(e.rewards) do
            if rw ~= main and rw.icon and n < 2 then
                n = n + 1
                local tex = n == 1 and r.sec1 or r.sec2
                tex:SetSize(ssz, ssz)
                SetIcon(tex, rw)
                tex:ClearAllPoints()
                tex:SetPoint("RIGHT", anchor, "LEFT", ax, 0)
                anchor, ax = tex, -2
            end
        end
    end

    -- type icon + title
    local ta = TypeAtlas(e)
    local left, lx = r.amount, 2
    if ta then
        r.type:SetAtlas(ta)
        r.type:SetSize(isz, isz)
        r.type:ClearAllPoints()
        r.type:SetPoint("LEFT", r.amount, "RIGHT", 2, 0)
        r.type:Show()
        left, lx = r.type, 3
    else
        r.type:Hide()
    end
    r.title:ClearAllPoints()
    r.title:SetPoint("LEFT", left, "RIGHT", lx, 0)
    r.title:SetPoint("RIGHT", anchor, "LEFT", ax - 2, 0)
    local text = e.title or ""
    if M.mode == "continent" and not M:IsGrouped() and db.showZone and e.zoneName and e.zoneName ~= "" then
        text = text .. " |cff808080- " .. e.zoneName .. "|r"
    end
    r.title:SetText(text)
    r.title:SetTextColor(TitleColor(e))

    if superID and superID == e.questID then
        r.mark:SetVertexColor(T:Accent())
        r.mark:Show()
    else
        r.mark:Hide()
    end
end

local function PaintHeader(r, h)
    r.icon:Hide()
    r.type:Hide()
    r.check:Hide()
    r.sec1:Hide()
    r.sec2:Hide()
    r.mark:Hide()
    r.amount:SetWidth(14)
    r.amount:SetText(h.collapsed and "+" or "-")
    r.amount:SetTextColor(T:Accent())
    r.time:SetText(tostring(h.count))
    r.time:SetTextColor(T:Color("textDim"))
    r.time:SetWidth(40)
    r.title:ClearAllPoints()
    r.title:SetPoint("LEFT", r.amount, "RIGHT", 2, 0)
    r.title:SetPoint("RIGHT", r.time, "LEFT", -4, 0)
    r.title:SetText(h.name ~= "" and h.name or ("#" .. tostring(h.zone)))
    r.title:SetTextColor(T:Accent())
end

-------------------------------------------------------------------------------
-- Footer: reward totals of the quests shown + status
-------------------------------------------------------------------------------
local totalsTmp = {}

local function TotalsText()
    local tot = M.totals
    local parts = {}
    if tot.gold > 0 then
        parts[#parts + 1] = "|T" .. M.GOLD_ICON .. ":0|t " .. M.FormatGold(tot.gold)
    end
    if tot.gear > 0 then
        parts[#parts + 1] = "|T" .. (tot.gearIcon or 132627) .. ":0:0:0:0:64:64:5:59:5:59|t " .. tot.gear
    end
    wipe(totalsTmp)
    for _, c in pairs(tot.currencies) do totalsTmp[#totalsTmp + 1] = c end
    for _, c in pairs(tot.reps) do totalsTmp[#totalsTmp + 1] = c end
    table.sort(totalsTmp, function(a, b) return (a.amount or 0) > (b.amount or 0) end)
    for i = 1, min(#totalsTmp, 6) do
        local c = totalsTmp[i]
        parts[#parts + 1] = "|T" .. tostring(c.icon or M.REP_ICON) .. ":0:0:0:0:64:64:5:59:5:59|t " .. M.Abbrev(c.amount)
    end
    return table.concat(parts, "   ")
end

local function TotalsTooltip(owner)
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, owner) then return end
    local tot = M.totals
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:AddLine(GUI:Tr("Reward totals"), 1, 1, 1)
    GameTooltip:AddLine(GUI:Tr("Sum of the rewards of the quests shown (filters apply)."), 0.6, 0.6, 0.62, true)
    if tot.gold > 0 then
        local money = GetMoneyString and Call(GetMoneyString, tot.gold, true)
        GameTooltip:AddDoubleLine(GUI:Tr("Gold"), money or M.FormatGold(tot.gold), 1, 0.82, 0, 1, 1, 1)
    end
    if tot.gear > 0 then GameTooltip:AddDoubleLine(GUI:Tr("Gear"), tostring(tot.gear), 1, 1, 1, 1, 1, 1) end
    wipe(totalsTmp)
    for _, c in pairs(tot.currencies) do totalsTmp[#totalsTmp + 1] = c end
    for _, c in pairs(tot.reps) do totalsTmp[#totalsTmp + 1] = c end
    table.sort(totalsTmp, function(a, b) return (a.amount or 0) > (b.amount or 0) end)
    for _, c in ipairs(totalsTmp) do
        GameTooltip:AddDoubleLine("|T" .. tostring(c.icon or M.REP_ICON) .. ":14:14:0:0:64:64:5:59:5:59|t " .. (c.name or "?"),
            M.Abbrev(c.amount), 0.85, 0.85, 0.85, 1, 1, 1)
    end
    GameTooltip:Show()
end

local statusText, statusUntil = nil, 0

function M:SetStatus(text)
    statusText, statusUntil = text, GetTime() + 4
    if panel and panel:IsShown() then self:RenderFooter() end
end

function M:RenderFooter()
    local f = panel
    local db = DB()
    local tot = self.totals
    if db.totals then
        f.totals:SetText(TotalsText())
        f.totals:Show()
    else
        f.totals:Hide()
    end
    local st
    if statusText and GetTime() < statusUntil then
        st = statusText
    elseif tot.loading and tot.loading > 0 then
        st = GUI:Tr("Loading rewards...")
    elseif tot.watchedMissing then
        st = GUI:Tr("No faction is watched (reputation panel).")
    else
        st = ""
    end
    f.status:SetText(st)
end

-------------------------------------------------------------------------------
-- Render
-------------------------------------------------------------------------------
function M:UpdateToolbar()
    if not panel then return end
    panel.sortBtn.text:SetText(GUI:Tr("Sort: %s"):format(GUI:Tr(LabelOf(M.SORTS, DB().sort))))
    local n = self:ActiveFilterCount()
    if n > 0 then
        panel.filterBtn.text:SetText(GUI:Tr("Filter") .. " (" .. n .. ")")
        panel.filterBtn.text:SetTextColor(T:Accent())
    else
        panel.filterBtn.text:SetText(GUI:Tr("Filter"))
        panel.filterBtn.text:SetTextColor(T:Color("text"))
    end
end

function M:Render()
    local f = panel
    if not (f and f:IsShown()) then return end
    local view = self.view
    local rh = RowHeight()
    local superID = C_SuperTrack and Num(Call(C_SuperTrack.GetSuperTrackedQuestID)) or nil
    for i, item in ipairs(view) do
        local r = rows[i] or NewRow(i)
        r.item = item
        r:SetHeight(rh)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", f.child, "TOPLEFT", 0, -(i - 1) * rh)
        r:SetPoint("TOPRIGHT", f.child, "TOPRIGHT", -8, -(i - 1) * rh)
        if item.header then PaintHeader(r, item) else PaintQuest(r, item.entry, superID, rh) end
        PaintBg(r)
        r:Show()
    end
    for i = #view + 1, #rows do
        rows[i].item = nil
        rows[i]:Hide()
    end
    f.child:SetHeight(max(1, #view * rh))
    if f.scroll.ScrollTo then f.scroll:ScrollTo(f.scroll:GetVerticalScroll()) end

    local tot = self.totals
    if tot.count ~= tot.total then
        f.count:SetText(("%d / %d"):format(tot.count, tot.total))
    else
        f.count:SetText(tostring(tot.total))
    end
    local empty
    if self.mode == "world" or self.mode == "none" then
        empty = GUI:Tr("Open a continent or zone map to list its world quests.")
    elseif tot.total == 0 then
        empty = GUI:Tr("No world quests on this map.")
    elseif #view == 0 then
        empty = GUI:Tr("No world quest matches the filters.")
    end
    f.empty:SetText(empty or "")
    f.empty:SetShown(empty ~= nil)
    if self.shownMapID then
        f.showing:SetText(GUI:Tr("Showing: %s"):format(M.MapName(self.shownMapID)))
    else
        f.showing:SetText("")
    end
    self:UpdateToolbar()
    self:RenderFooter()
end

function M:ResetScroll()
    if panel and panel.scroll.ScrollTo then panel.scroll:ScrollTo(0) end
end

-------------------------------------------------------------------------------
-- Build
-------------------------------------------------------------------------------
local function Chevron(parent)
    local a = parent:CreateTexture(nil, "OVERLAY")
    a:SetTexture(ARROW_TEX)
    a:SetSize(10, 10)
    T:Bind(a, function(t, th) t:SetVertexColor(th:Accent()) end, "accent")
    return a
end

local function BuildTab(map)
    local b = CreateFrame("Button", "GravityUI_WorldQuestsTab", map)
    b:SetSize(22, 56)
    b:SetClampedToScreen(false)
    GUI:Style(b, "control")
    W:AddHover(b)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(16, 16)
    b.icon:SetPoint("TOP", 0, -8)
    if Atlas("Worldquest-icon") then b.icon:SetAtlas("Worldquest-icon") else b.icon:SetTexture(M.WAIT_ICON) end
    b.arrow = Chevron(b)
    b.arrow:SetPoint("BOTTOM", 0, 9)
    b:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        M:SetOpen(not DB().open)
    end)
    W:SetTooltip(b, "World Quests", "Shows or hides the world quest list of GravityUI.")
    return b
end

local function BuildSearch(f)
    local eb = CreateFrame("EditBox", nil, f)
    eb:SetHeight(22)
    eb:SetAutoFocus(false)
    eb:SetTextInsets(24, 24, 0, 0)
    eb:SetMaxLetters(60)
    GUI:Style(eb, "control")
    T:Bind(eb, function(e, th)
        e:SetFont(th:Font(12))
        e:SetTextColor(th:Color("text"))
    end, "font")
    -- magnifier + placeholder with fixed left / right edges (the text inset
    -- starts right of the magnifier)
    local glass = eb:CreateTexture(nil, "OVERLAY")
    glass:SetSize(14, 14)
    glass:SetPoint("LEFT", 6, 0)
    if Atlas("common-search-magnifyingglass") then
        glass:SetAtlas("common-search-magnifyingglass")
    else
        glass:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    end
    glass:SetVertexColor(0.7, 0.7, 0.72)
    local hint = W:Text(eb, 12, "textDim")
    hint:SetPoint("LEFT", eb, "LEFT", 24, 0)
    hint:SetPoint("RIGHT", eb, "RIGHT", -24, 0)
    hint:SetJustifyH("LEFT")
    hint:SetText("Search...")
    local clear = W:CloseButton(eb, function()
        eb:SetText("")
        eb:ClearFocus()
        DB().search = ""
        M:RequestView()
    end)
    clear:SetSize(20, 20)
    clear:SetPoint("RIGHT", -1, 0)
    clear:Hide()
    eb:SetScript("OnTextChanged", function(self, user)
        local text = self:GetText() or ""
        hint:SetShown(text == "")
        clear:SetShown(text ~= "")
        if user then
            DB().search = text
            M:RequestView()
        end
    end)
    eb:SetScript("OnEditFocusGained", function(self) GUI:SetBorderColor(self, T:Accent()) end)
    eb:SetScript("OnEditFocusLost", function(self) GUI:SetBorderColor(self, T:Color("border")) end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEscapePressed", function(self)
        if (self:GetText() or "") ~= "" then
            self:SetText("")
            DB().search = ""
            M:RequestView()
        end
        self:ClearFocus()
    end)
    return eb
end

local function Build()
    local map = rawget(_G, "WorldMapFrame")
    if not map then return nil end
    local f = CreateFrame("Frame", "GravityUI_WorldQuests", map)
    f:SetSize(300, 400)
    f:EnableMouse(true)
    f:SetClampedToScreen(false)     -- (clamping could shift it against the map; room: LayoutPanel)
    GUI:Style(f, "window")
    panel = f

    local title = W:Text(f, 13)
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetText("World Quests")
    f.count = W:Text(f, 11, "textDim")
    f.count.guiNoTr = true
    f.count:SetPoint("LEFT", title, "RIGHT", 6, 0)
    local close = W:CloseButton(f, function() M:SetOpen(false) end)
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -3, -3)
    -- "Showing: <zone>" when the list falls back to the map above
    f.showing = W:Text(f, 10, "textDim")
    f.showing.guiNoTr = true
    f.showing:SetJustifyH("RIGHT")
    f.showing:SetPoint("LEFT", f.count, "RIGHT", 8, 0)
    f.showing:SetPoint("RIGHT", close, "LEFT", -2, 0)
    local line = W:Tex(f, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 1, -TITLE_H + 2)
    line:SetPoint("TOPRIGHT", -1, -TITLE_H + 2)
    T:Bind(line, function(t, th)
        local r, g, b = th:Accent()
        t:SetVertexColor(r, g, b, 0.45)
    end, "accent")

    f.sortBtn = W:Button(f, "", 100, 22, function(b) M:SortMenu(b) end)
    f.sortBtn.text.guiNoTr = true
    f.sortBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -TOOL_Y)
    f.sortBtn:SetPoint("BOTTOMRIGHT", f, "TOP", -3, -TOOL_Y - 22)
    f.filterBtn = W:Button(f, "", 100, 22, function(b) M:FilterMenu(b) end)
    f.filterBtn.text.guiNoTr = true
    f.filterBtn:SetPoint("TOPLEFT", f, "TOP", 3, -TOOL_Y)
    f.filterBtn:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -8, -TOOL_Y - 22)
    W:SetTooltip(f.filterBtn, "Filter", "Shows quests with at least one reward of the checked types.")

    f.search = BuildSearch(f)
    f.search:SetPoint("TOPLEFT", 8, -SEARCH_Y)
    f.search:SetPoint("TOPRIGHT", -8, -SEARCH_Y)

    f.scroll, f.child = W:ScrollArea(f)

    f.footer = CreateFrame("Frame", nil, f)
    f.footer:SetPoint("BOTTOMLEFT", 6, 4)
    f.footer:SetPoint("BOTTOMRIGHT", -6, 4)
    f.footer:EnableMouse(true)
    f.footer:SetScript("OnEnter", function(self) if DB().totals then TotalsTooltip(self) end end)
    f.footer:SetScript("OnLeave", GameTooltip_Hide)
    f.status = W:Text(f.footer, 10, "textDim")
    f.status.guiNoTr = true
    f.status:SetPoint("BOTTOMLEFT", 4, 2)
    f.status:SetPoint("BOTTOMRIGHT", -4, 2)
    f.totals = W:Text(f.footer, 11)
    f.totals.guiNoTr = true
    f.totals:SetWordWrap(true)
    if f.totals.SetMaxLines then f.totals:SetMaxLines(2) end
    f.totals:SetPoint("BOTTOMLEFT", f.status, "TOPLEFT", 0, 2)
    f.totals:SetPoint("BOTTOMRIGHT", f.status, "TOPRIGHT", 0, 2)

    f.empty = W:Text(f, 12, "textDim")
    f.empty.guiNoTr = true
    f.empty:SetWordWrap(true)
    f.empty:SetJustifyH("CENTER")
    f.empty:SetPoint("TOPLEFT", f.scroll, "TOPLEFT", 12, -20)
    f.empty:SetPoint("TOPRIGHT", f.scroll, "TOPRIGHT", -12, -20)

    f:SetScript("OnHide", function()
        if f.search:HasFocus() then f.search:ClearFocus() end
    end)

    tab = BuildTab(map)
    return f
end

-------------------------------------------------------------------------------
-- Layout (side, width, maximized map, quest log side tabs, footer height)
--   Windowed map: outside the map, top and bottom of WorldMapFrame (= its
--   visible border frame). On the right it starts right of the quest log's
--   side tabs (Quests / Events / Map Legend hang outside the map's right
--   edge; their right edge is read, fallback 42 px). No room on the chosen
--   side: the other side; no room on either: inside the map like maximized.
--   Maximized map: inside the map canvas (left of the quest log), below the
--   map's top-right buttons, above its quest log toggle at the bottom.
-------------------------------------------------------------------------------
local NEXT_STRATA = { BACKGROUND = "LOW", LOW = "MEDIUM", MEDIUM = "HIGH", HIGH = "DIALOG",
                      DIALOG = "FULLSCREEN", FULLSCREEN = "FULLSCREEN_DIALOG" }
local SIDE_TABS = { "QuestsTab", "EventsTab", "MapLegendTab" }
local TAB_FALLBACK = 42
local TAB_W = 22

local function Accessible(obj)
    if not GUI.is122 then return true end
    return GUI.Compat.CanAccess(obj)
end

local function PlainNum(fn, obj)
    local ok, v = pcall(fn, obj)
    if ok and type(v) == "number" and not (issecretvalue and issecretvalue(v)) then return v end
    return nil
end

-- how far the visible quest log side tabs reach past the map's right / left
-- edge (map units; read only)
local function SideTabExtents(map, mr, ml, ms)
    local q = rawget(_G, "QuestMapFrame")
    if not (q and Accessible(q) and q.IsVisible and q:IsVisible()) then return 0, 0 end
    local list, seen = {}, {}
    if type(q.TabButtons) == "table" then
        for _, t in ipairs(q.TabButtons) do list[#list + 1] = t end
    end
    for _, k in ipairs(SIDE_TABS) do list[#list + 1] = q[k] end
    local right, left, unknown = 0, 0, false
    for _, t in ipairs(list) do
        if type(t) == "table" and not seen[t] and t.IsVisible and Accessible(t) then
            seen[t] = true
            local ok, vis = pcall(t.IsVisible, t)
            if ok and vis == true then
                local r, l = PlainNum(t.GetRight, t), PlainNum(t.GetLeft, t)
                local s = (PlainNum(t.GetEffectiveScale, t) or ms) / ms
                if r and l then
                    if r * s > mr then right = max(right, r * s - mr) end
                    if l * s < ml then left = max(left, ml - l * s) end
                else
                    unknown = true
                end
            end
        end
    end
    if unknown and right == 0 then right = TAB_FALLBACK end
    return right, left
end

function M:QueueLayout()
    if self.layoutQueued then return end
    self.layoutQueued = true
    C_Timer.After(0, function()
        M.layoutQueued = false
        if panel and M:IsEnabled() and M:Active() then M:LayoutPanel() end
    end)
end

function M:LayoutPanel()
    local f = panel
    local map = rawget(_G, "WorldMapFrame")
    if not (f and map) then return end
    local db = DB()
    local width = math.max(220, math.min(480, db.width or 300))
    local maxed = Call(map.IsMaximized, map) == true
    local wantRight = db.side ~= "LEFT"
    local canvas = map.ScrollContainer or map

    -- outside room (map units)
    local inside, right = maxed, wantRight
    local rx, lx = 0, 0
    if not maxed then
        local mr, ml, ms = PlainNum(map.GetRight, map), PlainNum(map.GetLeft, map), PlainNum(map.GetEffectiveScale, map)
        if mr and ml and ms and ms > 0 then
            rx, lx = SideTabExtents(map, mr, ml, ms)
            local us = (PlainNum(UIParent.GetEffectiveScale, UIParent) or ms) / ms
            local sr = (PlainNum(UIParent.GetRight, UIParent) or 0) * us
            local sl = (PlainNum(UIParent.GetLeft, UIParent) or 0) * us
            local need = width + TAB_W + 4
            local fitsR = sr <= 0 or (mr + rx + need) <= sr
            local fitsL = (ml - lx - need) >= sl
            if wantRight then
                if fitsR then right = true elseif fitsL then right = false else inside = true end
            else
                if fitsL then right = false elseif fitsR then right = true else inside = true end
            end
        end
    end

    f:ClearAllPoints()
    f:SetWidth(width)
    local border = map.BorderFrame or map
    if inside then
        -- below the map's top-right buttons, above the quest log toggle (bottom right)
        if right then
            f:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -6, -44)
            f:SetPoint("BOTTOMRIGHT", canvas, "BOTTOMRIGHT", -6, 36)
        else
            f:SetPoint("TOPLEFT", canvas, "TOPLEFT", 6, -44)
            f:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", 6, 36)
        end
    elseif right then
        f:SetPoint("TOPLEFT", border, "TOPRIGHT", rx + 2, 0)
        f:SetPoint("BOTTOMLEFT", border, "BOTTOMRIGHT", rx + 2, 0)
    else
        f:SetPoint("TOPRIGHT", border, "TOPLEFT", -(lx + 2), 0)
        f:SetPoint("BOTTOMRIGHT", border, "BOTTOMLEFT", -(lx + 2), 0)
    end

    -- inside: the panel lies on the map -> one drawing layer above it
    local strata = map:GetFrameStrata() or "HIGH"
    if inside then strata = NEXT_STRATA[strata] or strata end
    f:SetFrameStrata(strata)
    tab:SetFrameStrata(strata)
    f:SetFrameLevel(map:GetFrameLevel() + 10)
    tab:SetFrameLevel(map:GetFrameLevel() + 12)

    -- our tab: on the free edge of the open panel, else next to the map
    -- (right of Blizzard's side tabs) / inside at the canvas edge
    local open = db.open
    local outward = (right and not inside) or (not right and inside)   -- tab right of its anchor
    tab:ClearAllPoints()
    if open then
        if outward then tab:SetPoint("TOPLEFT", f, "TOPRIGHT", -1, -40)
        else tab:SetPoint("TOPRIGHT", f, "TOPLEFT", 1, -40) end
    elseif inside then
        if right then tab:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -6, -84)
        else tab:SetPoint("TOPLEFT", canvas, "TOPLEFT", 6, -84) end
    elseif right then
        tab:SetPoint("TOPLEFT", border, "TOPRIGHT", rx + 2, -40)
    else
        tab:SetPoint("TOPRIGHT", border, "TOPLEFT", -(lx + 2), -40)
    end
    -- arrow points where a click moves the panel: open -> towards the map edge (close)
    local pointsRight
    if open then pointsRight = not outward else pointsRight = outward end
    tab.arrow:SetRotation(pointsRight and (-math.pi / 2) or (math.pi / 2))

    -- footer: status line (+ two lines of totals)
    local fs = 11
    local footH = 16 + (db.totals and (fs * 2 + 8) or 0)
    f.footer:SetHeight(footH)
    f.scroll:ClearAllPoints()
    f.scroll:SetPoint("TOPLEFT", 4, -LIST_Y)
    f.scroll:SetPoint("BOTTOMRIGHT", -4, footH + 6)
end

function M:ApplyPanelSettings()
    if not panel then return end
    ApplyFonts()
    self:LayoutPanel()
    self:UpdateToolbar()
end

-------------------------------------------------------------------------------
-- Show / hide (called by the map hooks in WorldQuests.lua)
-------------------------------------------------------------------------------
function M:ShowPanel()
    if not panel and not Build() then return end
    ApplyFonts()
    self:LayoutPanel()
    self:QueueLayout()       -- (side tab positions are known a frame later)
    local db = DB()
    if panel.search:GetText() ~= (db.search or "") then panel.search:SetText(db.search or "") end
    tab:Show()
    panel:SetShown(db.open and true or false)
    self:UpdateToolbar()
end

function M:HidePanel()
    if panel then panel:Hide() end
    if tab then tab:Hide() end
end

function M:OnPanelHidden()
    GameTooltip_Hide()
    if self.HighlightPin then self:HighlightPin(nil) end
end

function M:SetOpen(open)
    DB().open = open and true or false
    if not panel then return end
    self:LayoutPanel()
    panel:SetShown(DB().open)
    self:UpdateTimeTicker()
    if DB().open then
        self:Refresh()
    else
        self:OnPanelHidden()
    end
    GUI:NotifySettingsChanged()
end
