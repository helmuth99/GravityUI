-------------------------------------------------------------------------------
-- GravityUI - World Quests: panel at the world map
--   Own frame docked outside the map (right or left, right of the quest log
--   side tab column; maximized map: inside its edge). Our toggle tab is a
--   fourth side tab below Blizzard's Quests / Events / Map Legend tabs (at
--   the map edge while they are hidden); open state remembered. Title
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
    local hot = r.hover or (item.entry and M.pinHoverQuest and item.entry.questID == M.pinHoverQuest)
    if item.header then
        local ar, ag, ab = T:Accent()
        r.bg:SetVertexColor(ar, ag, ab, r.hover and 0.28 or 0.16)
    elseif hot then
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
    r.icon:SetSize(16, 16)            -- (always a valid rect: the amount anchors to it)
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
    -- (a pooled row may have been a zone header: own anchors / justify every time)
    r.amount:ClearAllPoints()
    r.amount:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
    r.amount:SetJustifyH("LEFT")
    r.title:SetJustifyH("LEFT")
    r.time:SetJustifyH("RIGHT")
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
    -- every anchor / justify set here (a pooled row may have been a quest row)
    r.amount:ClearAllPoints()
    r.amount:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.amount:SetWidth(14)
    r.amount:SetJustifyH("CENTER")
    r.amount:SetText(h.collapsed and "+" or "-")
    r.amount:SetTextColor(T:Accent())
    r.time:SetText(tostring(h.count))
    r.time:SetTextColor(T:Color("textDim"))
    r.time:SetWidth(40)
    r.time:SetJustifyH("RIGHT")
    r.title:ClearAllPoints()
    r.title:SetPoint("LEFT", r.amount, "RIGHT", 4, 0)
    r.title:SetPoint("RIGHT", r.time, "LEFT", -4, 0)
    r.title:SetJustifyH("LEFT")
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

-- continent pin hovered: its row lights up (scrolled into view)
function M:HighlightRow(q)
    self.pinHoverQuest = q
    if not (panel and panel:IsShown()) then return end
    local rh = RowHeight()
    for i, r in ipairs(rows) do
        if r:IsShown() and r.item then
            PaintBg(r)
            if q and r.item.entry and r.item.entry.questID == q and panel.scroll.ScrollTo then
                local sf = panel.scroll
                local top, cur, h = (i - 1) * rh, sf:GetVerticalScroll(), sf:GetHeight()
                if top < cur or top + rh > cur + h then sf:ScrollTo(top - h / 2 + rh / 2) end
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Build
-------------------------------------------------------------------------------
-------------------------------------------------------------------------------
-- Toggle tab: a side tab like Blizzard's quest log tabs (Quests / Events /
-- Map Legend). Blizzard look: the same atlases (common-sidetab*); while the
-- UI Styling skin "World Map" restyles those tabs, the same flat box of the
-- skin kit. Selected look while the list is open. Size: read from the
-- visible Blizzard tabs (fallback: the tab atlas size).
-------------------------------------------------------------------------------
local TAB_ICON = "Worldquest-icon"

local function MapSkin()
    local US = GUI:GetModule("UIStyling")
    if not (US and US.IsEnabled and US:IsEnabled() and US.GetSkin) then return nil end
    local sk = US:GetSkin("worldmap")
    if sk and sk.IsActive and sk:IsActive() and sk.Box and sk.BoxBorder then return sk end
    return nil
end

function M:TabSize(col)
    local w, h
    if col then
        local okW, cw = pcall(col.GetWidth, col)
        local okH, ch = pcall(col.GetHeight, col)
        if okW and okH and type(cw) == "number" and type(ch) == "number"
            and not (issecretvalue and (issecretvalue(cw) or issecretvalue(ch))) and cw > 4 and ch > 4 then
            w, h = cw, ch
        end
    end
    if not w then
        local info = Atlas("common-sidetab") and C_Texture.GetAtlasInfo("common-sidetab")
        if type(info) == "table" and type(info.width) == "number" and type(info.height) == "number" then
            w, h = info.width, info.height - 5
        else
            w, h = 40, 48
        end
    end
    tab.iconSize = nil
    if col then
        local ic = col.Icon
        if type(ic) == "table" and ic.GetWidth then
            local ok, iw = pcall(ic.GetWidth, ic)
            if ok and type(iw) == "number" and not (issecretvalue and issecretvalue(iw)) and iw > 4 then
                tab.iconSize = math.min(iw, h - 6)
            end
        end
    end
    tab.iconSize = tab.iconSize or math.floor(math.min(w, h) * 0.6)
    return w, h
end

function M:StyleTab(mirrored)
    local b = tab
    if not b then return end
    if mirrored ~= nil then b.mirrored = mirrored end
    local open = DB().open and true or false
    local sk = MapSkin()
    local rot = b.mirrored and math.pi or 0
    b.icon:SetSize(b.iconSize or 24, b.iconSize or 24)
    b.icon:ClearAllPoints()
    b.icon:SetPoint("CENTER", (b.mirrored and 3 or -3) + (b.pressed and 1 or 0), b.pressed and -1 or 0)
    b.icon:SetDesaturated(not open)
    b.icon:SetAlpha(open and 1 or 0.8)
    if sk then
        -- the skin's look of the side tabs (flat box, accent border when selected / hovered)
        b.bg:Hide()
        b.sel:Hide()
        b.hl:SetAlpha(0)
        if b.flat then b.flat:Hide() end
        sk:Box(b, { kind = "control", inset = b.mirrored and { 5, 2, 2, 2 } or { 2, 2, 5, 2 } })
        if open or b.hover then
            sk:BoxBorder(b, T:Accent())
        else
            local r, g, bl, a = T:Color("border")
            sk:BoxBorder(b, r, g, bl, a or 1)
        end
        b.skinned = true
        return
    end
    if b.skinned then
        -- skin switched off: its own restore hides its box
        b.skinned = false
    end
    if b.blizz then
        b.bg:SetRotation(rot)
        b.sel:SetRotation(rot)
        b.hl:SetRotation(rot)
        b.bg:Show()
        b.sel:SetShown(open)
        b.hl:SetAlpha(1)
    else
        -- no Blizzard tab art in this client: own flat box
        if not b.flat then
            b.flat = CreateFrame("Frame", nil, b)
            b.flat:SetAllPoints()
            b.flat:SetFrameLevel(b:GetFrameLevel())
            GUI:Style(b.flat, "control")
        end
        b.flat:Show()
        if open or b.hover then GUI:SetBorderColor(b.flat, T:Accent())
        else GUI:SetBorderColor(b.flat, T:Color("border")) end
    end
end

local function BuildTab(map)
    local b = CreateFrame("Button", "GravityUI_WorldQuestsTab", map)
    b:SetSize(40, 48)
    b:SetClampedToScreen(false)
    b:RegisterForClicks("LeftButtonUp")
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetPoint("CENTER")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.sel = b:CreateTexture(nil, "OVERLAY")
    b.sel:SetPoint("CENTER")
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetPoint("CENTER")
    b.blizz = Atlas("common-sidetab") ~= nil
    if b.blizz then
        b.bg:SetAtlas("common-sidetab", true)
        if Atlas("common-sidetab-selected") then b.sel:SetAtlas("common-sidetab-selected", true) else b.sel:Hide() end
        if Atlas("common-sidetab-hover") then b.hl:SetAtlas("common-sidetab-hover", true) end
    end
    if Atlas(TAB_ICON) then b.icon:SetAtlas(TAB_ICON) else b.icon:SetTexture(M.WAIT_ICON) end
    b:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        M:SetOpen(not DB().open)
    end)
    b:SetScript("OnMouseDown", function(self, button)
        if button == "LeftButton" then
            self.pressed = true
            M:StyleTab()
        end
    end)
    b:SetScript("OnMouseUp", function(self)
        self.pressed = false
        M:StyleTab()
    end)
    b:SetScript("OnEnter", function(self)
        self.hover = true
        M:StyleTab()
        if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT", -4, -4)
        GameTooltip:AddLine(GUI:Tr("World Quests"), 1, 1, 1)
        GameTooltip:AddLine(GUI:Tr("Left-click: show or hide the world quest list."), 0.75, 0.77, 0.8, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        self.hover = false
        M:StyleTab()
        GameTooltip:Hide()
    end)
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
--   side tab column (Quests / Events / Map Legend hang outside the map's
--   right edge; their right edge is read, fallback 42 px). Our own toggle
--   tab is a fourth tab in that column (TOP at the BOTTOM of the lowest
--   visible Blizzard tab, their size and gap read at runtime). Without
--   visible side tabs it sits at the map edge and the panel docks next to it.
--   No room on the chosen side: the other side; no room on either: inside
--   the map like maximized.
--   Maximized map: inside the map canvas (left of the quest log), below the
--   map's top-right buttons, above its quest log toggle at the bottom.
-- Blizzard frames are only read (positions / sizes); every SetPoint is on
-- our own frames.
-------------------------------------------------------------------------------
local NEXT_STRATA = { BACKGROUND = "LOW", LOW = "MEDIUM", MEDIUM = "HIGH", HIGH = "DIALOG",
                      DIALOG = "FULLSCREEN", FULLSCREEN = "FULLSCREEN_DIALOG" }
local SIDE_TABS = { "QuestsTab", "EventsTab", "MapLegendTab" }
local TAB_FALLBACK = 42
local TAB_GAP = 3                 -- Blizzard's gap between the side tabs (QuestMapFrame.xml)

local function Accessible(obj)
    if not GUI.is122 then return true end
    return GUI.Compat.CanAccess(obj)
end

local function PlainNum(fn, obj)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, obj)
    if ok and type(v) == "number" and not (issecretvalue and issecretvalue(v)) then return v end
    return nil
end

-- the visible quest log side tabs (read only):
--   right, left  how far they reach past the map's right / left edge (map units)
--   col          lowest visible tab (our tab goes below it), gap between two tabs
local function SideTabs(mr, ml, ms)
    local q = rawget(_G, "QuestMapFrame")
    if not (q and Accessible(q) and q.IsVisible and q:IsVisible()) then return 0, 0 end
    local list, seen = {}, {}
    if type(q.TabButtons) == "table" then
        for _, t in ipairs(q.TabButtons) do list[#list + 1] = t end
    end
    for _, k in ipairs(SIDE_TABS) do list[#list + 1] = q[k] end
    local right, left, unknown = 0, 0, false
    local col, colBottom, lastVisible
    local tops = {}
    for _, t in ipairs(list) do
        if type(t) == "table" and not seen[t] and t.IsVisible and Accessible(t) then
            seen[t] = true
            local ok, vis = pcall(t.IsVisible, t)
            if ok and vis == true then
                lastVisible = t
                local r, l = PlainNum(t.GetRight, t), PlainNum(t.GetLeft, t)
                local top, bottom = PlainNum(t.GetTop, t), PlainNum(t.GetBottom, t)
                local s = (PlainNum(t.GetEffectiveScale, t) or ms) / ms
                if r and l and mr and ml then
                    if r * s > mr then right = max(right, r * s - mr) end
                    if l * s < ml then left = max(left, ml - l * s) end
                else
                    unknown = true
                end
                if bottom and (not colBottom or bottom < colBottom) then col, colBottom = t, bottom end
                if top and bottom then tops[#tops + 1] = { top, bottom } end
            end
        end
    end
    if unknown and right == 0 then right = TAB_FALLBACK end
    col = col or lastVisible
    -- gap: between two vertically neighbouring tabs
    local gap
    table.sort(tops, function(a, b) return a[1] > b[1] end)
    for i = 2, #tops do
        local g = tops[i - 1][2] - tops[i][1]
        if g >= 0 and g < 20 then gap = g break end
    end
    return right, left, col, gap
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
    local mr, ml, ms = PlainNum(map.GetRight, map), PlainNum(map.GetLeft, map), PlainNum(map.GetEffectiveScale, map)
    ms = (ms and ms > 0) and ms or 1

    -- Blizzard's side tab column (also on the maximized map, when shown)
    local rx, lx, col, gap = SideTabs(mr, ml, ms)
    local tw, th = self:TabSize(col)

    -- outside room (map units)
    local inside, right = maxed, wantRight
    if not maxed and mr and ml then
        local us = (PlainNum(UIParent.GetEffectiveScale, UIParent) or ms) / ms
        local sr = (PlainNum(UIParent.GetRight, UIParent) or 0) * us
        local sl = (PlainNum(UIParent.GetLeft, UIParent) or 0) * us
        local extraR = col and rx or (rx + tw)
        local extraL = col and lx or (lx + tw)
        local fitsR = sr <= 0 or (mr + extraR + width + 4) <= sr
        local fitsL = (ml - extraL - width - 4) >= sl
        if wantRight then
            if fitsR then right = true elseif fitsL then right = false else inside = true end
        else
            if fitsL then right = false elseif fitsR then right = true else inside = true end
        end
    end
    -- without Blizzard's column our tab stands at the map edge, the panel next to it
    if not col then
        if right then rx = rx + tw else lx = lx + tw end
    end

    f:ClearAllPoints()
    f:SetWidth(width)
    local border = map.BorderFrame or map
    local inTab = (inside and not col) and tw or 0      -- inside: room for our tab at the edge
    if inside then
        -- below the map's top-right buttons, above the quest log toggle (bottom right)
        if right then
            f:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -6 - inTab, -44)
            f:SetPoint("BOTTOMRIGHT", canvas, "BOTTOMRIGHT", -6 - inTab, 36)
        else
            f:SetPoint("TOPLEFT", canvas, "TOPLEFT", 6 + inTab, -44)
            f:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", 6 + inTab, 36)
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
    f:SetFrameLevel(map:GetFrameLevel() + 10)

    -- our tab: fourth tab below Blizzard's column, else at the edge (art
    -- mirrored when the frame it belongs to lies right of it)
    local tabStrata = map:GetFrameStrata() or "HIGH"
    if col then
        local okS, cs = pcall(col.GetFrameStrata, col)
        if okS and type(cs) == "string" and not (issecretvalue and issecretvalue(cs)) then tabStrata = cs end
    end
    if inside and not col then tabStrata = strata end
    tab:SetFrameStrata(tabStrata)
    tab:SetFrameLevel(map:GetFrameLevel() + 12)
    tab:ClearAllPoints()
    local mirrored = false
    if col then
        tab:SetPoint("TOP", col, "BOTTOM", 0, -(gap or TAB_GAP))
    elseif inside then
        if right then
            tab:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -6, -84)
        else
            tab:SetPoint("TOPLEFT", canvas, "TOPLEFT", 6, -84)
            mirrored = true
        end
    elseif right then
        tab:SetPoint("TOPLEFT", border, "TOPRIGHT", 0, -40)
    else
        tab:SetPoint("TOPRIGHT", border, "TOPLEFT", 0, -40)
        mirrored = true
    end
    tab:SetSize(tw, th)
    self:StyleTab(mirrored)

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
