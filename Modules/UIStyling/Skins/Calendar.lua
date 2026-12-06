-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Calendar skin
-- CalendarFrame (window, month title + arrows, filter dropdown, weekday
-- header, the 42 day cells) and its dialogs: view holiday / raid / event,
-- create + edit event (fields, dropdowns, check boxes, invite list), mass
-- invite, event picker, texture picker and the class count column.
--
-- Day cells: Blizzard's parchment tile, dark corner shading and the today
-- glow are faded; every cell gets a flat background, a one pixel grid line
-- (top + left, plus right / bottom on the last column / row, so neighbours
-- never double up), an accent ring for today, a light ring + tint for the
-- selected day and a flat dim for days outside the viewed month. Event art,
-- event buttons, holiday banners and pending invite marks stay Blizzard's.
--
-- Cell states come from hooks on CalendarFrame_UpdateDay (today / selected /
-- month offset are its arguments) and CalendarFrame_SetSelectedDay; nothing
-- is written onto Blizzard frames, event / player names are never read.
-- The right-click menus of days and events are Blizzard menus (Menus.lua).
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Usable = US.Usable
local NewTex = US.NewTex

local pcall, type, pairs, ipairs = pcall, type, pairs, ipairs
local floor = math.floor
local issecretvalue = issecretvalue or function() return false end

local function G(name) return rawget(_G, name) end

local DAYS = 42                          -- CALENDAR_MAX_DAYS_PER_MONTH (local in Blizzard's file)
local DAY_EVENTS = 4                     -- CALENDAR_DAYBUTTON_MAX_VISIBLE_EVENTS
local TITLE_H = 46                       -- month title area above the weekday row
local EVENT_INSET = { 4, 0, 0, 0 }       -- event dialogs sit flush right of the calendar
local BUTTON_INSET = { 1, 0, 1, 0 }

local CalendarSkin                       -- the registered skin (set below)

-- own state (weak, keyed by Blizzard objects)
local cells = U.WeakTable()              -- day button -> own textures
local today = U.WeakTable()              -- day button -> true while it shows today
local other = U.WeakTable()              -- day button -> true while it shows another month
local dividers = U.WeakTable()           -- Blizzard divider texture -> own line
local selected                           -- day button of the selected day (nil = none in view)
local weekBand, weekLine                 -- weekday header strip / underline of the selected weekday

local function Num(v)
    if type(v) == "number" and not issecretvalue(v) then return v end
    return nil
end

local function IsFontString(r)
    local ok, kind = pcall(r.GetObjectType, r)
    return ok and kind == "FontString"
end

-- theme font on every font string region of a frame (title = window title color)
local function TextRegions(skin, frame, title)
    if not Usable(frame) then return end
    local regions = { frame:GetRegions() }
    for _, r in ipairs(regions) do
        if IsFontString(r) then
            if title then skin:Title(r) else skin:Text(r) end
        end
    end
end

local function Texts(skin, names)
    for _, n in ipairs(names) do
        local fs = G(n)
        if fs then skin:Text(fs) end
    end
end

local function DayButton(index)
    return G("CalendarDayButton" .. index)
end

-------------------------------------------------------------------------------
-- Day cells
-------------------------------------------------------------------------------
local function Cell(btn)
    local c = cells[btn]
    if c then return c end
    c = {}
    c.bg = NewTex(btn, "BACKGROUND", -7)            -- flat cell (Blizzard's tile is faded)
    c.bg:SetAllPoints(btn)
    c.sel = NewTex(btn, "BACKGROUND", -6)           -- selected day tint (below event art)
    c.sel:SetAllPoints(btn)
    c.hover = NewTex(btn, "HIGHLIGHT", 7)           -- shown by the button on mouse over / locked highlight
    c.hover:SetAllPoints(btn)
    -- grid, dim and ring above the event buttons and Blizzard's dark frame
    local holder = CreateFrame("Frame", nil, btn)
    US.own[holder] = true
    holder:SetAllPoints(btn)
    holder:EnableMouse(false)
    c.holder = holder
    c.dim = NewTex(holder, "ARTWORK", 0)
    c.dim:SetAllPoints(holder)
    c.grid = { t = NewTex(holder, "BORDER", 0), b = NewTex(holder, "BORDER", 0),
               l = NewTex(holder, "BORDER", 0), r = NewTex(holder, "BORDER", 0) }
    c.ring = { t = NewTex(holder, "OVERLAY", 7), b = NewTex(holder, "OVERLAY", 7),
               l = NewTex(holder, "OVERLAY", 7), r = NewTex(holder, "OVERLAY", 7) }
    cells[btn] = c
    return c
end

-- grid line: top + left on every cell, right on the last column, bottom on the last row
local function LayoutCell(btn, index, c)
    local px = GUI:Pixel(btn)
    c.holder:SetFrameLevel((btn:GetFrameLevel() or 1) + 3)
    local col, row = (index - 1) % 7 + 1, floor((index - 1) / 7) + 1
    local gr = c.grid
    gr.t:ClearAllPoints(); gr.t:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0); gr.t:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
    gr.t:SetHeight(px)
    gr.l:ClearAllPoints(); gr.l:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0); gr.l:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
    gr.l:SetWidth(px)
    gr.r:ClearAllPoints(); gr.r:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0); gr.r:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
    gr.r:SetWidth(px)
    gr.b:ClearAllPoints(); gr.b:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0); gr.b:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
    gr.b:SetHeight(px)
    local br, bg, bb = T:Color("border")
    for _, tex in pairs(gr) do tex:SetVertexColor(br, bg, bb, 0.55) end
    gr.t:Show(); gr.l:Show()
    gr.r:SetShown(col == 7)
    gr.b:SetShown(row == 6)

    local pr, pg, pb = T:Color("panel")
    c.bg:SetVertexColor(pr, pg, pb, 0.35)
    local ar, ag, ab = T:Accent()
    c.sel:SetVertexColor(ar, ag, ab, 0.14)
    c.hover:SetVertexColor(ar, ag, ab, 0.10)
    c.dim:SetVertexColor(0, 0, 0, 0.5)
    c.bg:Show(); c.hover:Show(); c.holder:Show()
end

local function RingPoints(c, btn, w, inset)
    local R = c.ring
    R.t:ClearAllPoints(); R.t:SetPoint("TOPLEFT", btn, "TOPLEFT", inset, -inset); R.t:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -inset, -inset)
    R.t:SetHeight(w)
    R.b:ClearAllPoints(); R.b:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", inset, inset); R.b:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -inset, inset)
    R.b:SetHeight(w)
    R.l:ClearAllPoints(); R.l:SetPoint("TOPLEFT", btn, "TOPLEFT", inset, -inset - w); R.l:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", inset, inset + w)
    R.l:SetWidth(w)
    R.r:ClearAllPoints(); R.r:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -inset, -inset - w); R.r:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -inset, inset + w)
    R.r:SetWidth(w)
end

-- state -> look (today ring, selected ring + tint, other month dim); idempotent
local function PaintCell(btn)
    local c = btn and cells[btn]
    if not c then return end
    local db = CalendarSkin:DB()
    local px = GUI:Pixel(btn)
    c.dim:SetShown((db.dimOther and other[btn]) and true or false)
    local isSel = selected == btn
    c.sel:SetShown(isSel)
    local r, g, b, a, w
    if today[btn] and db.todayStyle == "accent" then
        r, g, b = T:Accent()
        a, w = 1, px * 2
    elseif isSel then
        r, g, b = T:Color("text")
        a, w = 0.6, px
    end
    if w then
        RingPoints(c, btn, w, px)
        for _, tex in pairs(c.ring) do tex:SetVertexColor(r, g, b, a); tex:Show() end
    else
        for _, tex in pairs(c.ring) do tex:Hide() end
    end
end

local function UpdateWeekLine()
    if not weekLine then return end
    local anchor = G("CalendarWeekdaySelectedTexture")
    weekLine:SetShown((selected ~= nil and Usable(anchor) and CalendarSkin:IsActive()) and true or false)
end

-------------------------------------------------------------------------------
-- Hooks (file level functions: installed once per id, never stacked)
-------------------------------------------------------------------------------
-- CalendarFrame_UpdateDay(index, day, monthOffset, isSelected, isContext, isToday, darkTop, darkBottom)
local function OnUpdateDay(index, _day, monthOffset, isSelected, _context, isToday)
    index = Num(index)
    if not index then return end
    local btn = DayButton(index)
    if not cells[btn] then return end
    local off = Num(monthOffset)
    today[btn] = isToday and true or nil
    other[btn] = (off and off ~= 0) or nil
    if isSelected then
        selected = btn
    elseif selected == btn then
        selected = nil
    end
    PaintCell(btn)
end

-- CalendarFrame_SetSelectedDay(dayButton): clicks and CalendarFrame_UpdateDay
local function OnSelectDay(dayButton)
    if not cells[dayButton] then return end
    local prev = selected
    selected = dayButton
    if prev and prev ~= dayButton then PaintCell(prev) end
    PaintCell(dayButton)
    UpdateWeekLine()
end

local function OnCalendarUpdate()
    UpdateWeekLine()
end

-- the modal overlay (event dialogs open) darkens the grid: our grid / rings follow
local function HolderAlpha()
    local ov = G("CalendarFrameModalOverlay")
    local a = (Usable(ov) and ov:IsShown()) and 0.35 or 1
    for _, c in pairs(cells) do c.holder:SetAlpha(a) end
end

local function InstallHooks(skin)
    skin:SecureHook("CalendarFrame_UpdateDay", OnUpdateDay, "calendar-day")
    skin:SecureHook("CalendarFrame_SetSelectedDay", OnSelectDay, "calendar-select")
    skin:SecureHook("CalendarFrame_Update", OnCalendarUpdate, "calendar-update")
    local ov = G("CalendarFrameModalOverlay")
    if Usable(ov) then
        skin:HookScript(ov, "OnShow", HolderAlpha, "calendar-modal")
        skin:HookScript(ov, "OnHide", HolderAlpha, "calendar-modal")
    end
end

-- skin applied while the calendar is open: cell states from the day buttons
-- (day / month offset) and the current date, until Blizzard's next update
local function Seed()
    local cf = G("CalendarFrame")
    if not (Usable(cf) and cf:IsShown()) then return end
    local CD, CC = G("C_DateAndTime"), G("C_Calendar")
    if not (CD and type(CD.GetCurrentCalendarTime) == "function" and CC and type(CC.GetMonthInfo) == "function") then
        return
    end
    local okNow, now = pcall(CD.GetCurrentCalendarTime)
    if not okNow or type(now) ~= "table" then return end
    local months = {}
    local function Month(off)
        local info = months[off]
        if info == nil then
            local ok, res = pcall(CC.GetMonthInfo, off)
            info = (ok and type(res) == "table") and res or false
            months[off] = info
        end
        return info
    end
    for i = 1, DAYS do
        local btn = DayButton(i)
        if Usable(btn) then
            local off, day = Num(btn.monthOffset), Num(btn.day)
            if off and day then
                local info = Month(off)
                other[btn] = off ~= 0 or nil
                today[btn] = (info and info.month == now.month and info.year == now.year and day == now.monthDay) or nil
            end
        end
    end
    selected = nil
    local sel = cf.selectedDayButton
    if Usable(sel) then
        local off, day = Num(sel.monthOffset), Num(sel.day)
        local info = off and Month(off)
        if info and day and day == Num(cf.selectedDay) and info.month == Num(cf.selectedMonth)
            and info.year == Num(cf.selectedYear) then
            selected = sel
        end
    end
end

-------------------------------------------------------------------------------
-- Calendar window
-------------------------------------------------------------------------------
local function Window(skin, cf)
    -- frame art, weekday / month / year backgrounds, last day corner, weekday selection glow
    skin:FadeRegions(cf)
    for _, n in ipairs({ "CalendarLastDayDarkTexture", "CalendarWeekdaySelectedTexture" }) do
        local r = G(n)                                  -- re-parented by Blizzard: faded by name
        if r then skin:Fade(r) end
    end
    skin:Box(cf, { kind = "window", titleHeight = TITLE_H })
    local month, year = G("CalendarMonthName"), G("CalendarYearName")
    if month then skin:Title(month) end
    if year then skin:Text(year) end
    local close = G("CalendarCloseButton")
    if Usable(close) then skin:CloseButton(close) end
    skin:PageButton(G("CalendarPrevMonthButton"), true, { inset = { 6, 6, 6, 6 } })
    skin:PageButton(G("CalendarNextMonthButton"), false, { inset = { 6, 6, 6, 6 } })
    if Usable(cf.FilterButton) then skin:Dropdown(cf.FilterButton) end
end

local function Weekdays(skin, cf)
    local first, last = G("CalendarWeekday1Background"), G("CalendarWeekday7Background")
    if not weekBand and Usable(first) and Usable(last) then
        weekBand = NewTex(cf, "BACKGROUND", -5)
        weekLine = NewTex(cf, "ARTWORK", 7)
    end
    if weekBand then
        weekBand:ClearAllPoints()
        weekBand:SetPoint("TOPLEFT", first, "TOPLEFT", 0, 0)
        weekBand:SetPoint("BOTTOMRIGHT", last, "BOTTOMRIGHT", 0, 0)
        local r, g, b = T:Color("panel")
        weekBand:SetVertexColor(r, g, b, 0.6)
        weekBand:Show()
    end
    -- Blizzard moves its (faded) selection glow to the selected weekday: the underline follows it
    local anchor = G("CalendarWeekdaySelectedTexture")
    if weekLine and Usable(anchor) then
        weekLine:ClearAllPoints()
        weekLine:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", 4, -2)
        weekLine:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -4, -2)
        weekLine:SetHeight(GUI:Pixel(cf) * 2)
        weekLine:SetVertexColor(T:Accent())
    end
    for i = 1, 7 do
        local fs = G("CalendarWeekday" .. i .. "Name")
        if fs then skin:Text(fs) end
    end
end

local function Days(skin)
    for i = 1, DAYS do
        local btn = DayButton(i)
        if Usable(btn) then
            local name = btn:GetName()
            local nt = btn:GetNormalTexture()
            if nt then skin:Fade(nt) end                -- parchment tile
            local ht = btn:GetHighlightTexture()
            if ht then skin:KeepFaded(ht) end           -- Blizzard re-alphas it on selection
            for _, k in ipairs({ "DarkFrameTop", "DarkFrameBottom", "DateFrameBackground" }) do
                local r = G(name .. k)
                if r then skin:Fade(r) end
            end
            local date = G(name .. "DateFrameDate")
            if date then skin:Text(date) end
            for j = 1, DAY_EVENTS do
                local prefix = name .. "EventButton" .. j
                if not G(prefix) then break end
                local t1, t2 = G(prefix .. "Text1"), G(prefix .. "Text2")
                if t1 then skin:Text(t1) end
                if t2 then skin:Text(t2) end
            end
            local c = Cell(btn)
            LayoutCell(btn, i, c)
            PaintCell(btn)
        end
    end
end

-- today: own accent ring (accent), Blizzard's glow (blizzard) or nothing (none)
local function TodayArt(skin, db)
    if db.todayStyle == "blizzard" then return end
    local tf = G("CalendarTodayFrame")
    if Usable(tf) then skin:Fade(tf) end
end

-------------------------------------------------------------------------------
-- Dialog parts
-------------------------------------------------------------------------------
local function Header(skin, header)
    if not Usable(header) then return end
    skin:FadeRegions(header)                            -- metal header pieces (textures only)
    if header.Text then skin:Title(header.Text) else TextRegions(skin, header, true) end
end

local function Dialog(skin, frame, inset, closeName)
    if not Usable(frame) then return end
    if Usable(frame.Border) then skin:Fade(frame.Border) end   -- DialogBorderDarkTemplate
    skin:FadeNineSlice(frame)
    Header(skin, frame.Header)
    skin:Box(frame, { kind = "window", inset = inset })
    local close = closeName and G(closeName)
    if Usable(close) then skin:CloseButton(close) end
end

-- TooltipBackdropTemplate boxes (descriptions, invite lists)
local function Container(skin, frame)
    if not Usable(frame) then return end
    skin:FadeNineSlice(frame)
    skin:FadeRegions(frame, { layers = { BACKGROUND = true, BORDER = true } })
    skin:Box(frame, { kind = "inset" })
    if Usable(frame.ScrollBar) then skin:ScrollBar(frame.ScrollBar) end
end

local function Buttons(skin, names)
    for _, n in ipairs(names) do
        local b = G(n)
        if Usable(b) then
            local border = G(n .. "Border")              -- extra UI-Button-Borders art of some buttons
            if border then skin:Fade(border) end
            skin:Button(b, { inset = BUTTON_INSET })
        end
    end
end

local function Dropdowns(skin, frame, keys)
    for _, k in ipairs(keys) do
        local dd = frame[k]
        if Usable(dd) then skin:Dropdown(dd) end
    end
end

local function EditBoxes(skin, names)
    for _, n in ipairs(names) do
        local eb = G(n)
        if Usable(eb) then
            skin:EditBox(eb)
            skin:Text(eb)
        end
    end
end

local function Check(skin, cb)
    if not Usable(cb) then return end
    skin:CheckBox(cb)
    local name = cb:GetName()
    local text = cb.Text or cb.text or (name and G(name .. "Text"))
    if text then skin:Text(text) end
end

-- UI-DialogBox-Divider -> one pixel line
local function Divider(skin, tex)
    if not Usable(tex) then return end
    skin:Fade(tex)
    local parent = tex:GetParent()
    if not Usable(parent) then return end
    local line = dividers[tex]
    if not line then
        line = NewTex(parent, "BORDER", 7)
        dividers[tex] = line
    end
    line:ClearAllPoints()
    line:SetPoint("LEFT", tex, "LEFT", 6, 0)
    line:SetPoint("RIGHT", tex, "RIGHT", -6, 0)
    line:SetHeight(GUI:Pixel(parent))
    local r, g, b, a = T:Color("border")
    line:SetVertexColor(r, g, b, (a or 1) * 0.8)
    line:Show()
end

-- pooled invite list rows (names may be secret: font only, never read)
local function InviteRow(row)
    local skin = CalendarSkin
    for _, k in ipairs({ "Name", "Class", "Status" }) do
        local fs = row[k]
        if fs then skin:Text(fs) end
    end
end

-- pooled event / texture picker rows
local function PickerRow(row)
    local skin = CalendarSkin
    if row.Title then skin:Text(row.Title) end
    if row.Time then skin:Text(row.Time) end
end

local function InviteList(skin, list)
    if not Usable(list) then return end
    Container(skin, list)
    if Usable(list.ScrollBox) then skin:EachRow(list.ScrollBox, InviteRow) end
    local name = list:GetName()
    if not name then return end
    for _, k in ipairs({ "NameSortButton", "ClassSortButton", "StatusSortButton" }) do
        local b = G(name .. k)
        if Usable(b) then skin:ButtonFonts(b) end
    end
end

-------------------------------------------------------------------------------
-- Dialogs
-------------------------------------------------------------------------------
local function TextDialog(skin, frameName, closeName)
    local f = G(frameName)
    if not Usable(f) then return end
    Dialog(skin, f, EVENT_INSET, closeName)
    local sf = f.ScrollingFont
    if Usable(sf) and Usable(sf.ScrollBar) then skin:ScrollBar(sf.ScrollBar) end
end

local function ViewEvent(skin)
    local f = G("CalendarViewEventFrame")
    if not Usable(f) then return end
    Dialog(skin, f, EVENT_INSET, "CalendarViewEventCloseButton")
    Texts(skin, { "CalendarViewEventTitle", "CalendarViewEventCommunityName", "CalendarViewEventTypeName",
                  "CalendarViewEventCreatorName", "CalendarViewEventDateLabel", "CalendarViewEventTimeLabel" })
    Container(skin, G("CalendarViewEventDescriptionContainer"))
    Divider(skin, G("CalendarViewEventDivider"))
    Buttons(skin, { "CalendarViewEventAcceptButton", "CalendarViewEventTentativeButton",
                    "CalendarViewEventDeclineButton", "CalendarViewEventRemoveButton" })
    InviteList(skin, G("CalendarViewEventInviteList"))
end

local function CreateEvent(skin)
    local f = G("CalendarCreateEventFrame")
    if not Usable(f) then return end
    Dialog(skin, f, EVENT_INSET, "CalendarCreateEventCloseButton")
    local bar = G("CalendarCreateEventFrameButtonBackground")
    if bar then skin:Fade(bar) end
    Texts(skin, { "CalendarCreateEventCommunityName", "CalendarCreateEventTextureName",
                  "CalendarCreateEventCreatorName", "CalendarCreateEventDateLabel" })
    EditBoxes(skin, { "CalendarCreateEventTitleEdit", "CalendarCreateEventInviteEdit" })
    Dropdowns(skin, f, { "EventTypeDropdown", "HourDropdown", "MinuteDropdown", "AMPMDropdown",
                         "DifficultyOptionDropdown", "CommunityDropdown" })
    Check(skin, G("CalendarCreateEventAutoApproveCheck"))
    Check(skin, G("CalendarCreateEventLockEventCheck"))
    Divider(skin, G("CalendarCreateEventDivider"))
    InviteList(skin, G("CalendarCreateEventInviteList"))
    Container(skin, G("CalendarCreateEventDescriptionContainer"))
    Buttons(skin, { "CalendarCreateEventInviteButton", "CalendarCreateEventMassInviteButton",
                    "CalendarCreateEventRaidInviteButton", "CalendarCreateEventCreateButton" })
end

local function MassInvite(skin)
    local f = G("CalendarMassInviteFrame")
    if not Usable(f) then return end
    Dialog(skin, f, nil, "CalendarMassInviteCloseButton")
    TextRegions(skin, f)                                 -- help text, level / rank labels
    Dropdowns(skin, f, { "CommunityDropdown", "RankDropdown" })
    EditBoxes(skin, { "CalendarMassInviteMinLevelEdit", "CalendarMassInviteMaxLevelEdit" })
    Buttons(skin, { "CalendarMassInviteAcceptButton" })
end

local function Picker(skin, frameName, buttons)
    local f = G(frameName)
    if not Usable(f) then return end
    Dialog(skin, f, nil, nil)
    local bar = G(frameName .. "ButtonBackground")
    if bar then skin:Fade(bar) end
    if Usable(f.ScrollBar) then skin:ScrollBar(f.ScrollBar) end
    if Usable(f.ScrollBox) then skin:EachRow(f.ScrollBox, PickerRow) end
    Buttons(skin, buttons)
end

-- class count column next to the invite lists (spell book tab art -> flat slots)
local function ClassButtons(skin)
    for i = 1, 40 do
        local b = G("CalendarClassButton" .. i)
        if not Usable(b) then break end
        skin:FadeRegions(b, { layers = { BACKGROUND = true } })   -- tab art (the class icon is BORDER)
        skin:Box(b, { kind = "inset", inset = { -1, -1, -1, -1 } })
        local count = G("CalendarClassButton" .. i .. "Count")
        if count then skin:Text(count) end
    end
    local total = G("CalendarClassTotalsButton")
    if Usable(total) then
        skin:FadeRegions(total, { layers = { BACKGROUND = true } })
        skin:Box(total, { kind = "inset", inset = { -1, -2, -1, -2 } })
    end
end

-------------------------------------------------------------------------------
-- Apply / undo
-------------------------------------------------------------------------------
local function Apply(skin)
    local cf = G("CalendarFrame")
    if not Usable(cf) then return end
    InstallHooks(skin)
    local db = skin:DB()
    skin:Safe(Window, skin, cf)
    skin:Safe(Weekdays, skin, cf)
    skin:Safe(TodayArt, skin, db)
    skin:Safe(Seed)
    skin:Safe(Days, skin)
    skin:Safe(HolderAlpha)
    UpdateWeekLine()

    skin:Safe(TextDialog, skin, "CalendarViewHolidayFrame", "CalendarViewHolidayCloseButton")
    skin:Safe(TextDialog, skin, "CalendarViewRaidFrame", "CalendarViewRaidCloseButton")
    skin:Safe(ViewEvent, skin)
    skin:Safe(CreateEvent, skin)
    skin:Safe(MassInvite, skin)
    skin:Safe(Picker, skin, "CalendarEventPickerFrame", { "CalendarEventPickerCloseButton" })
    skin:Safe(Picker, skin, "CalendarTexturePickerFrame",
        { "CalendarTexturePickerCancelButton", "CalendarTexturePickerAcceptButton" })
    skin:Safe(ClassButtons, skin)
end

-- own textures (the kit restores everything else)
local function HideOwn()
    for _, c in pairs(cells) do
        c.bg:Hide(); c.sel:Hide(); c.hover:Hide(); c.holder:Hide()
    end
    for _, line in pairs(dividers) do line:Hide() end
    if weekBand then weekBand:Hide() end
    if weekLine then weekLine:Hide() end
end

CalendarSkin = US:RegisterSkin({
    key = "calendar", label = "Calendar", order = 54,
    desc = "Calendar: month grid, today marker, event, holiday and invite dialogs.",
    group = "windows",
    addon = "Blizzard_Calendar",
    default = "gravity",
    defaults = {
        todayStyle = "accent",    -- accent | blizzard | none
        dimOther = true,          -- flat dim on days of the previous / next month
    },
    apply = Apply,
    restore = function() HideOwn() end,
    options = function(L, ref, H, skin)
        -- structural option (Blizzard's today glow faded or not): undo, then skin again
        local function Reskin()
            if skin:IsActive() then
                HideOwn()
                skin:RestoreTracked()
                US:Call(skin, "apply")
            else
                H.Refresh()
            end
        end
        local S = L:Section("Calendar")
        S:Dropdown("Today marker", H.Items({ { "accent", "Accent border" }, { "blizzard", "Blizzard glow" },
                                             { "none", "None" } }),
            H.Get(ref, "todayStyle"), H.Set(ref, "todayStyle", Reskin),
            "How the current day is marked in the month grid.")
        S:Toggle("Dim other months", H.Get(ref, "dimOther"), H.Set(ref, "dimOther"),
            "Darkens the days of the previous and next month in the grid.")
    end,
    note = "Event pictures, holiday banners, event entries and pending invite marks inside the day cells keep "
        .. "Blizzard's art; event icons are not cropped. The right-click menus of days and events are styled with the "
        .. "other menus (Tooltips & Menus). The glow of the RSVP buttons and the list highlights stay Blizzard's.",
})
