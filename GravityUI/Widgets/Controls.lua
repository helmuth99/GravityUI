-------------------------------------------------------------------------------
-- GravityUI - Controls
--   W:Button(parent, text, w, h, onClick, variant)        variant: nil|"primary"|"danger"
--   W:Toggle(parent, label, get, set, tooltip)
--   W:Slider(parent, label, min, max, step, get, set, width, fmt)
--   W:Dropdown(parent, label, width, items, get, set)      items: list|function -> { {value=,text=,font=,texture=} }
--   W:ColorSwatch(parent, label, get, set, hasAlpha)       get -> r,g,b,a ; set(r,g,b,a) (own picker)
--   W:EditBox(parent, label, width, get, set)
--   W:MultiLineBox(parent, width, height)
--   W:Header(parent, text) / W:Label(parent, text, size, colorKey)
--   W:Layout(parent, width)                                -> vertical layout builder
-- Every control with a getter exposes :Refresh().
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local U = GUI.Utils
local T = GUI.Theme

local function PlayClick()
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
end

-------------------------------------------------------------------------------
-- Button
-------------------------------------------------------------------------------
function W:Button(parent, text, width, height, onClick, variant)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 120, height or W.CONTROL_H)
    GUI:CreateBackdrop(b)

    local fs = W:Text(b, 12)
    fs:SetPoint("CENTER")
    fs:SetJustifyH("CENTER")
    fs:SetText(text or "")
    b.text = fs
    b.guiLabel = text          -- (untranslated: options search)

    T:Bind(b, function(f, th)
        if variant == "primary" then
            local r, g, bl = th:Accent()
            GUI:SetBackdropColor(f, r * 0.30, g * 0.30, bl * 0.30, 1)
        elseif variant == "danger" then
            GUI:SetBackdropColor(f, 0.35, 0.08, 0.08, 1)
        else
            GUI:SetBackdropColor(f, th:Color("panelLight"))
        end
        GUI:SetBorderColor(f, th:Color("border"))
    end, "style")

    W:AddHover(b)
    b:SetScript("OnClick", function(self, ...)
        if self.isDisabled then return end
        PlayClick()
        if onClick then onClick(self, ...) end
    end)
    b:SetScript("OnMouseDown", function(self)
        if not self.isDisabled then self.text:SetPoint("CENTER", 0, -1) end
    end)
    b:SetScript("OnMouseUp", function(self) self.text:SetPoint("CENTER", 0, 0) end)
    b.layoutHeight = height or W.CONTROL_H
    return b
end

-------------------------------------------------------------------------------
-- Toggle (switch)
-------------------------------------------------------------------------------
local TRACK_W, TRACK_H = 34, 18

function W:Toggle(parent, label, get, set, tooltip)
    local f = CreateFrame("Button", nil, parent)
    f:SetHeight(W.CONTROL_H)
    local compact = (label == nil or label == "")

    -- pill track: dark outline + colored fill, round knob that slides
    local track = CreateFrame("Frame", nil, f)
    track:SetSize(TRACK_W, TRACK_H)
    track:SetPoint("LEFT")
    local outline = track:CreateTexture(nil, "BACKGROUND")
    outline:SetTexture(GUI.Media.tex.pill)
    outline:SetPoint("TOPLEFT", -1, 1)
    outline:SetPoint("BOTTOMRIGHT", 1, -1)
    local fill = track:CreateTexture(nil, "BORDER")
    fill:SetTexture(GUI.Media.tex.pill)
    fill:SetAllPoints()
    local knob = track:CreateTexture(nil, "OVERLAY")
    knob:SetTexture(GUI.Media.tex.circle)
    knob:SetSize(TRACK_H - 6, TRACK_H - 6)

    local fs = W:Text(f, 12)
    fs:SetPoint("LEFT", track, "RIGHT", 8, 0)
    fs:SetText(label or "")
    f.label = fs

    local KNOB_OFF, KNOB_ON = 3, TRACK_W - (TRACK_H - 6) - 3
    local knobX = KNOB_OFF
    local function PlaceKnob(x)
        knob:ClearAllPoints()
        knob:SetPoint("LEFT", track, "LEFT", x, 0)
    end

    local hovered = false
    local function Colors()
        if f.value then
            local r, g, b = T:Accent()
            fill:SetVertexColor(r, g, b, 1)
            knob:SetVertexColor(1, 1, 1, 1)
        else
            fill:SetVertexColor(T:Color("panelLight"))
            knob:SetVertexColor(T:Color("textDim"))
        end
        if hovered then
            local r, g, b = T:Accent()
            outline:SetVertexColor(r, g, b, 0.8)
        else
            outline:SetVertexColor(0, 0, 0, 0.9)
        end
    end

    local function Update()
        f.value = get() and true or false
        knobX = f.value and KNOB_ON or KNOB_OFF
        PlaceKnob(knobX)
        Colors()
    end
    f.Refresh = Update
    T:Bind(f, Update, "toggle")

    -- short slide animation on click
    local function Animate()
        local target = f.value and KNOB_ON or KNOB_OFF
        f:SetScript("OnUpdate", function(self, elapsed)
            local step = elapsed * 140
            if math.abs(target - knobX) <= step then
                knobX = target
                self:SetScript("OnUpdate", nil)
            else
                knobX = knobX + (target > knobX and step or -step)
            end
            PlaceKnob(knobX)
        end)
    end

    local function FitWidth()
        if compact then
            f:SetWidth(TRACK_W)
        else
            f:SetWidth(TRACK_W + 8 + math.max(fs:GetUnboundedStringWidth(), 1))
        end
    end
    FitWidth()
    f:SetScript("OnShow", FitWidth)

    f:SetScript("OnClick", function(self)
        if self.isDisabled then return end
        set(not self.value)
        PlayClick()
        self.value = get() and true or false
        Colors()
        Animate()
    end)
    f:SetScript("OnEnter", function() hovered = true; Colors() end)
    f:SetScript("OnLeave", function() hovered = false; Colors() end)
    if tooltip then W:SetTooltip(f, label, tooltip) end
    f.layoutHeight = W.CONTROL_H
    return f
end

-------------------------------------------------------------------------------
-- Slider
-------------------------------------------------------------------------------
function W:Slider(parent, label, minV, maxV, step, get, set, width, fmt)
    step = step or 1
    width = width or 220
    local compact = (label == nil)   -- compact: no title, value box right of the track
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, compact and 22 or 40)

    if not compact then
        local title = W:Text(f, 12)
        title:SetPoint("TOPLEFT")
        title:SetText(label)
    end

    -- value text: fixed decimals for fractional steps (also sizes the box).
    -- fmt: format string ("%d px", "%.1f s"), W.PCT (0-1 value shown as
    -- "35%") or a function(v) -> text
    local function Format(v)
        if fmt == W.PCT then return ("%d%%"):format(math.floor(v * 100 + 0.5)) end
        if type(fmt) == "function" then return GUI:Tr(fmt(v)) end
        if fmt then return fmt:format(v) end
        if step < 1 then
            local dec = (step < 0.1) and 2 or 1
            return ("%." .. dec .. "f"):format(v)
        end
        return tostring(math.floor(v + 0.5))
    end

    -- editable value box, wide enough for the longest value (e.g. "0.640",
    -- otherwise the edit box scrolls and only "640" is visible)
    local box = CreateFrame("EditBox", nil, f)
    local boxW = compact and 44 or 52
    do
        local probe = W:Text(f, 12)
        local longest = 0
        for _, v in ipairs({ minV, maxV }) do
            probe:SetText(Format(v))
            longest = math.max(longest, probe:GetUnboundedStringWidth() or 0)
        end
        probe:SetText("")
        probe:Hide()
        boxW = math.max(boxW, math.ceil(longest) + (compact and 16 or 6))
    end
    box:SetSize(boxW, compact and 20 or 16)
    if compact then
        box:SetPoint("RIGHT")
        box:SetTextInsets(4, 6, 0, 0)
        GUI:Style(box, "control")
    else
        box:SetPoint("TOPRIGHT", 0, 1)
    end
    box:SetAutoFocus(false)
    box:SetJustifyH("RIGHT")
    T:Bind(box, function(b, th)
        b:SetFont(th:Font(12))
        b:SetTextColor(th:Accent())
    end, "font")

    local s = CreateFrame("Slider", nil, f)
    s:SetOrientation("HORIZONTAL")
    if compact then
        s:SetPoint("LEFT", 0, 0)
        s:SetPoint("RIGHT", box, "LEFT", -10, 0)
    else
        s:SetPoint("TOPLEFT", 0, -20)
        s:SetPoint("TOPRIGHT", 0, -20)
    end
    s:SetHeight(16)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    s:SetObeyStepOnDrag(true)
    -- no mouse wheel: scrolling the options page must never change values
    s:EnableMouseWheel(false)
    s:SetHitRectInsets(0, 0, -4, -4)

    local track = W:Tex(s, "BACKGROUND")
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(4)

    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetTexture(GUI.Media.tex.white)
    thumb:SetSize(8, 14)
    s:SetThumbTexture(thumb)

    local fill = W:Tex(s, "ARTWORK")
    fill:SetPoint("LEFT", track, "LEFT")
    fill:SetPoint("RIGHT", thumb, "CENTER")
    fill:SetHeight(4)

    T:Bind(s, function(_, th)
        track:SetVertexColor(th:Color("panelLight"))
        local r, g, b = th:Accent()
        fill:SetVertexColor(r, g, b, 1)
        thumb:SetVertexColor(1, 1, 1, 1)
    end, "style")

    local function Snap(v)
        v = U.Clamp(v, minV, maxV)
        return U.Round(v / step) * step
    end

    local updating = false
    s:SetScript("OnValueChanged", function(self, v, userInput)
        if updating then return end
        v = Snap(v)
        box:SetText(Format(v))
        if userInput then set(v) end
    end)
    -- typed value: the number in the text (units like "px" / "%" may stay);
    -- percent sliders take the typed number as percent
    local function Parse(text)
        local n = tonumber(text) or tonumber((tostring(text or ""):gsub(",", "."):match("%-?%d+%.?%d*")))
        if n and fmt == W.PCT then n = n / 100 end
        return n
    end
    box:SetScript("OnEnterPressed", function(self)
        local v = Parse(self:GetText())
        if v then
            v = Snap(v)
            updating = true
            s:SetValue(v)
            updating = false
            set(v)
        end
        self:SetText(Format(s:GetValue()))
        self:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText(Format(s:GetValue()))
        self:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", function(self) self:SetText(Format(s:GetValue())) end)

    function f:Refresh()
        local v = get() or minV
        updating = true
        s:SetValue(v)
        updating = false
        box:SetText(Format(v))
    end
    function f:OnEnabledChanged(enabled)
        s:EnableMouse(enabled)
        box:EnableMouse(enabled)
    end
    f:Refresh()
    f.slider = s
    f.layoutHeight = compact and 22 or 40
    return f
end

-------------------------------------------------------------------------------
-- Dropdown
-------------------------------------------------------------------------------
local list -- shared popup

local MAX_ROWS, ROW_H = 12, 22
local SEARCH_H = 28           -- search field on top of long lists
local SEARCH_FROM = 20        -- lists with more items get the search field

-- plain text of an item for the search (color codes stripped); translated
-- items are found by their shown and their English text
local function Plain(t)
    return GUI:Lower((t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
end

-- media names (LibSharedMedia fonts, textures, sounds ...) and items marked
-- raw = true (language names, user input) are never translated
local mediaNames
local function IsMedia(it)
    if it.font or it.texture or it.media or it.raw then return true end
    local t = it.text
    if t == nil or t ~= it.value or type(t) ~= "string" or t == "None" then return false end
    if not mediaNames then
        mediaNames = {}
        if GUI.Media and GUI.Media.List then
            for _, mt in ipairs({ "font", "statusbar", "background", "border", "sound" }) do
                local ok, names = pcall(GUI.Media.List, GUI.Media, mt)
                if ok and type(names) == "table" then
                    for _, n in ipairs(names) do mediaNames[n] = true end
                end
            end
        end
    end
    return mediaNames[t] or false
end
W.IsMediaItem = IsMedia

local function ItemText(it)
    local t = it.text or tostring(it.value)
    local plain = Plain(t)
    if IsMedia(it) then return plain end
    local tr = GUI:Tr(t)
    if tr ~= t then plain = plain .. "\n" .. Plain(tr) end
    return plain
end

local function BuildList()
    list = CreateFrame("Frame", "GravityUI_DropdownList", UIParent)
    list:SetFrameStrata("TOOLTIP")
    list:SetToplevel(true)
    list:SetFrameLevel(50)
    list:SetClampedToScreen(true)
    list:EnableMouse(true)
    list:EnableMouseWheel(true)
    GUI:Style(list, "window")
    list.rows = {}
    list.offset = 0

    -- click-outside catcher
    local catcher = CreateFrame("Button", nil, list)
    catcher:SetFrameStrata("TOOLTIP")
    catcher:SetFrameLevel(1)
    catcher:SetAllPoints(UIParent)
    catcher:SetScript("OnClick", function() list:Hide() end)
    list.catcher = catcher

    list:SetScript("OnMouseWheel", function(self, delta)
        local maxOff = math.max(0, #self.items - MAX_ROWS)
        self.offset = U.Clamp(self.offset - delta, 0, maxOff)
        self:Render()
    end)
    list.top = 4
    list:SetScript("OnHide", function(self)
        self.owner = nil
        if self.search then
            self.search:ClearFocus()
            self.search:SetText("")
        end
    end)

    -- search field (long lists): typing filters the rows, Enter picks the
    -- first match, Escape clears / closes
    local search = CreateFrame("EditBox", nil, list)
    search:SetPoint("TOPLEFT", 4, -4)
    search:SetPoint("TOPRIGHT", -4, -4)
    search:SetHeight(SEARCH_H - 6)
    search:SetAutoFocus(false)
    search:SetTextInsets(8, 8, 0, 0)
    GUI:Style(search, "control")
    T:Bind(search, function(e, th)
        e:SetFont(th:Font(12))
        e:SetTextColor(th:Color("text"))
    end, "font")
    local hint = W:Text(search, 12, "textDim")
    hint:SetPoint("LEFT", 8, 0)
    hint:SetText("Search...")
    search:SetScript("OnTextChanged", function(self)
        hint:SetShown(self:GetText() == "")
        list:Filter(self:GetText())
    end)
    search:SetScript("OnEscapePressed", function(self)
        if self:GetText() ~= "" then self:SetText("") else list:Hide() end
    end)
    search:SetScript("OnEnterPressed", function()
        local first = list.items and list.items[1]
        local owner = list.owner
        list:Hide()
        if owner and first then
            PlayClick()
            owner.setter(first.value)
            owner:Refresh()
        end
    end)
    search:Hide()
    list.search = search
    local none = W:Text(list, 12, "textDim")
    none:SetPoint("TOPLEFT", 12, -(4 + SEARCH_H) - 4)
    none:SetText("No match")
    none:Hide()
    list.none = none

    function list:Resize()
        local rows = math.max(1, math.min(#self.items, MAX_ROWS))
        self:SetHeight(self.top + rows * ROW_H + 4)
    end

    function list:Filter(q)
        q = GUI:Lower(q or "")
        if q == "" then
            self.items = self.allItems or {}
        else
            local out = {}
            for _, it in ipairs(self.allItems or {}) do
                if ItemText(it):find(q, 1, true) then out[#out + 1] = it end
            end
            self.items = out
        end
        self.offset = 0
        self.none:SetShown(self.searching and #self.items == 0)
        self:Resize()
        self:Render()
    end

    function list:Row(i)
        local r = self.rows[i]
        if r then return r end
        r = CreateFrame("Button", nil, self)
        r:SetHeight(ROW_H)
        r.hl = W:Tex(r, "BACKGROUND")
        r.hl:SetAllPoints()
        r.hl:Hide()
        r.preview = r:CreateTexture(nil, "ARTWORK")
        r.preview:SetPoint("TOPLEFT", 2, -3)
        r.preview:SetPoint("BOTTOMRIGHT", -2, 3)
        r.preview:SetAlpha(0.5)
        r.text = W:Text(r, 12)
        r.text:SetPoint("LEFT", 8, 0)
        r.text:SetPoint("RIGHT", -8, 0)
        r.check = W:Tex(r, "OVERLAY")
        r.check:SetSize(3, ROW_H - 8)
        r.check:SetPoint("LEFT", 1, 0)
        r:SetScript("OnEnter", function(self)
            local cr, cg, cb = T:Accent()
            self.hl:SetVertexColor(cr, cg, cb, 0.18)
            self.hl:Show()
        end)
        r:SetScript("OnLeave", function(self) self.hl:Hide() end)
        r:SetScript("OnClick", function(self)
            local owner = list.owner
            list:Hide()
            if owner and self.item then
                PlayClick()
                owner.setter(self.item.value)
                owner:Refresh()
            end
        end)
        self.rows[i] = r
        return r
    end

    function list:Render()
        local owner = self.owner
        local cur = owner and owner.getter()
        for i = 1, MAX_ROWS do
            local item = self.items[i + self.offset]
            local r = self:Row(i)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 4, -self.top - (i - 1) * ROW_H)
            r:SetPoint("TOPRIGHT", -4, -self.top - (i - 1) * ROW_H)
            if item then
                r.item = item
                r.text.guiNoTr = IsMedia(item)
                r.text:SetText(item.text or tostring(item.value))
                if item.font then
                    r.text:SetFont(item.font, 12, "")
                else
                    T:ApplyFont(r.text, 12, nil, "text")
                end
                if item.texture then
                    r.preview:SetTexture(item.texture)
                    r.preview:Show()
                else
                    r.preview:Hide()
                end
                r.check:SetVertexColor(T:Accent())
                r.check:SetShown(item.value == cur)
                r:Show()
            else
                r.item = nil
                r:Hide()
            end
        end
    end
    list:Hide()
end

function W:Dropdown(parent, label, width, items, get, set)
    width = width or 220
    local compact = (label == nil)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, compact and W.CONTROL_H or 44)
    f.getter, f.setter = get, set

    if not compact then
        local title = W:Text(f, 12)
        title:SetPoint("TOPLEFT")
        title:SetText(label)
    end

    local btn = CreateFrame("Button", nil, f)
    btn:SetPoint("TOPLEFT", 0, compact and 0 or -18)
    btn:SetPoint("TOPRIGHT", 0, compact and 0 or -18)
    btn:SetHeight(W.CONTROL_H)
    GUI:Style(btn, "control")
    W:AddHover(btn)

    local value = W:Text(btn, 12)
    value:SetPoint("LEFT", 8, 0)
    value:SetPoint("RIGHT", -22, 0)

    -- flat chevron (two rotated strokes) in the accent color
    local arrow = CreateFrame("Frame", nil, btn)
    arrow:SetSize(10, 6)
    arrow:SetPoint("RIGHT", -9, 0)
    local a1, a2 = W:Tex(arrow, "OVERLAY"), W:Tex(arrow, "OVERLAY")
    a1:SetSize(7, 1.5); a1:SetPoint("CENTER", -2, 0); a1:SetRotation(math.rad(-40))
    a2:SetSize(7, 1.5); a2:SetPoint("CENTER", 2, 0); a2:SetRotation(math.rad(40))
    T:Bind(arrow, function(_, th)
        local r, g, b = th:Accent()
        a1:SetVertexColor(r, g, b, 1)
        a2:SetVertexColor(r, g, b, 1)
    end, "accent")

    local function GetItems()
        if type(items) == "function" then return items() end
        return items
    end

    function f:Refresh()
        local cur = get()
        local text = tostring(cur or "")
        local raw = false
        for _, it in ipairs(GetItems()) do
            if it.value == cur then
                text = it.text or tostring(it.value)
                raw = IsMedia(it)
                break
            end
        end
        value.guiNoTr = raw
        value:SetText(text)
    end

    btn:SetScript("OnClick", function()
        if f.isDisabled then return end
        if not list then BuildList() end
        if list:IsShown() and list.owner == f then list:Hide() return end
        list.owner = f
        list.allItems = GetItems()
        list.items = list.allItems
        if list.search:GetText() ~= "" then list.search:SetText("") end   -- (another dropdown was open)
        list.offset = 0
        -- search field: on request (f.searchable = true) or for long lists
        -- (f.searchable = false turns it off)
        local searching = f.searchable == true or (f.searchable ~= false and #list.items > SEARCH_FROM)
        list.searching = searching
        list.top = searching and (4 + SEARCH_H) or 4
        list.none:Hide()
        list.search:SetShown(searching)
        -- scroll so the current value is visible
        local cur = get()
        for i, it in ipairs(list.items) do
            if it.value == cur then
                list.offset = U.Clamp(i - math.floor(MAX_ROWS / 2), 0, math.max(0, #list.items - MAX_ROWS))
                break
            end
        end
        list:SetWidth(btn:GetWidth())
        list:Resize()
        list:ClearAllPoints()
        list:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -2)
        list:Render()
        list:Show()
        if searching then list.search:SetFocus() end
        PlayClick()
    end)
    -- owner hidden (window closed, Edit Mode): the shared list closes too
    btn:HookScript("OnHide", function()
        if list and list.owner == f then list:Hide() end
    end)

    f:Refresh()
    f.layoutHeight = compact and W.CONTROL_H or 44
    return f
end

-- Helpers to build item lists from LibSharedMedia. Cached per media type
-- (dropdowns re-read their items on every refresh), dropped whenever a new
-- medium is registered. Callers must not modify the returned list.
local mediaCache = {}
if GUI.LSM and GUI.LSM.RegisterCallback then
    GUI.LSM.RegisterCallback(mediaCache, "LibSharedMedia_Registered", function() wipe(mediaCache); mediaNames = nil end)
end

function W:MediaItems(mediaType)
    local cached = mediaCache[mediaType]
    if cached then return cached end
    local out = {}
    for _, name in ipairs(GUI.Media:List(mediaType)) do
        local item = { value = name, text = name, media = true }
        local path = GUI.LSM:Fetch(mediaType, name, true)
        if mediaType == "font" then item.font = path
        elseif mediaType == "statusbar" then item.texture = path end
        out[#out + 1] = item
    end
    mediaCache[mediaType] = out
    return out
end

-------------------------------------------------------------------------------
-- Color swatch: GravityUI picker (Widgets/ColorPicker.lua) while enabled,
-- Blizzard's ColorPickerFrame otherwise. Both get the same info table.
-------------------------------------------------------------------------------
local function ActivePicker()
    local CP = GUI.ColorPicker
    if CP and CP:IsEnabled() then return CP end
    return ColorPickerFrame
end

function W:ColorSwatch(parent, label, get, set, hasAlpha)
    local f = CreateFrame("Button", nil, parent)
    f:SetHeight(W.CONTROL_H)

    local sw = CreateFrame("Frame", nil, f)
    sw:SetSize(30, 16)
    sw:SetPoint("LEFT")
    GUI:CreateBackdrop(sw)
    GUI:SetBorderColor(sw, 0, 0, 0, 1)

    local fs = W:Text(f, 12)
    fs:SetPoint("LEFT", sw, "RIGHT", 8, 0)
    fs:SetText(label or "")
    f.text = fs

    function f:Refresh()
        local r, g, b, a = get()
        GUI:SetBackdropColor(sw, r or 1, g or 1, b or 1, hasAlpha and (a or 1) or 1)
    end
    f:Refresh()

    local function FitWidth() f:SetWidth(30 + 8 + math.max(fs:GetUnboundedStringWidth(), 1)) end
    FitWidth()
    f:SetScript("OnShow", FitWidth)

    f:SetScript("OnEnter", function() GUI:SetBorderColor(sw, T:Accent()) end)
    f:SetScript("OnLeave", function() GUI:SetBorderColor(sw, 0, 0, 0, 1) end)
    f:SetScript("OnClick", function()
        if f.isDisabled then return end
        local r, g, b, a = get()
        local picker = ActivePicker()
        local info = {
            r = r or 1, g = g or 1, b = b or 1,
            opacity = a or 1,
            hasOpacity = hasAlpha,
            swatchFunc = function()
                local nr, ng, nb = picker:GetColorRGB()
                local na = hasAlpha and picker:GetColorAlpha() or nil
                set(nr, ng, nb, na)
                f:Refresh()
            end,
            cancelFunc = function(prev)
                set(prev.r, prev.g, prev.b, hasAlpha and prev.a or nil)
                f:Refresh()
            end,
        }
        info.opacityFunc = info.swatchFunc
        if picker == ColorPickerFrame then
            -- keep the picker above our options / Edit Mode windows
            ColorPickerFrame:SetFrameStrata("FULLSCREEN_DIALOG")
            ColorPickerFrame:SetFrameLevel(500)
        end
        picker:SetupColorPickerAndShow(info)
    end)
    f.layoutHeight = W.CONTROL_H
    return f
end

-------------------------------------------------------------------------------
-- EditBox (single line)
-------------------------------------------------------------------------------
function W:EditBox(parent, label, width, get, set)
    width = width or 220
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, label and 44 or W.CONTROL_H)

    if label then
        local title = W:Text(f, 12)
        title:SetPoint("TOPLEFT")
        title:SetText(label)
    end

    local eb = CreateFrame("EditBox", nil, f)
    eb:SetPoint("BOTTOMLEFT")
    eb:SetPoint("BOTTOMRIGHT")
    eb:SetHeight(W.CONTROL_H)
    eb:SetAutoFocus(false)
    eb:SetTextInsets(8, 8, 0, 0)
    GUI:Style(eb, "control")
    T:Bind(eb, function(e, th)
        e:SetFont(th:Font(12))
        e:SetTextColor(th:Color("text"))
    end, "font")

    eb:SetScript("OnEditFocusGained", function(self) GUI:SetBorderColor(self, T:Accent()) end)
    eb:SetScript("OnEditFocusLost", function(self)
        GUI:SetBorderColor(self, T:Color("border"))
        if set then set(self:GetText()) end
    end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEscapePressed", function(self)
        if get then self:SetText(get() or "") end
        self:ClearFocus()
    end)

    function f:Refresh()
        -- never overwrite what the user is typing right now
        if get and not eb:HasFocus() then eb:SetText(get() or "") end
    end
    f:Refresh()
    f.editBox = eb
    f.layoutHeight = label and 44 or W.CONTROL_H
    return f
end

-------------------------------------------------------------------------------
-- Multi-line box (import/export strings)
-------------------------------------------------------------------------------
function W:MultiLineBox(parent, width, height)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, height)
    GUI:Style(f, "control")

    local sf = CreateFrame("ScrollFrame", nil, f)
    sf:SetPoint("TOPLEFT", 6, -6)
    sf:SetPoint("BOTTOMRIGHT", -6, 6)
    sf:EnableMouseWheel(true)

    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetWidth(width - 12)
    eb:SetMaxLetters(0)
    T:Bind(eb, function(e, th)
        e:SetFont(th:Font(11))
        e:SetTextColor(th:Color("text"))
    end, "font")
    sf:SetScrollChild(eb)

    sf:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = math.max(0, eb:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(U.Clamp(self:GetVerticalScroll() - delta * 30, 0, maxScroll))
    end)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnCursorChanged", function(self, _, y, _, h)
        local top = sf:GetVerticalScroll()
        local bottom = top + sf:GetHeight()
        y = -y
        if y < top then sf:SetVerticalScroll(y)
        elseif y + h > bottom then sf:SetVerticalScroll(y + h - sf:GetHeight()) end
    end)
    f:EnableMouse(true)
    f:SetScript("OnMouseDown", function() eb:SetFocus() end)

    function f:SetText(t) eb:SetText(t or "") end
    function f:GetText() return eb:GetText() end
    function f:HighlightAll()
        eb:SetFocus()
        eb:HighlightText()
    end
    f.editBox = eb
    f.layoutHeight = height
    return f
end

-------------------------------------------------------------------------------
-- Header / Label
-------------------------------------------------------------------------------
function W:Header(parent, text, width)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width or 400, 26)
    local bar = W:Tex(f, "ARTWORK")
    bar:SetSize(3, 16)
    bar:SetPoint("LEFT", 0, 0)
    local fs = W:Text(f, 15)
    fs:SetPoint("LEFT", bar, "RIGHT", 8, 0)
    fs:SetText(text)
    local line = W:Tex(f, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("LEFT", fs, "RIGHT", 10, 0)
    line:SetPoint("RIGHT")
    T:Bind(f, function(_, th)
        local r, g, b = th:Accent()
        bar:SetVertexColor(r, g, b, 1)
        line:SetVertexColor(r, g, b, 0.25)
    end, "accent")
    f.text = fs
    f.layoutHeight = 26
    return f
end

function W:Label(parent, text, size, colorKey, width)
    local f = CreateFrame("Frame", nil, parent)
    local fs = W:Text(f, size or 12, colorKey or "textDim")
    fs:SetPoint("TOPLEFT")
    fs:SetWordWrap(true)
    fs:SetWidth(width or 400)
    fs:SetText(text)
    f:SetSize(width or 400, math.max(fs:GetStringHeight(), 14))
    f.text = fs
    f.layoutHeight = f:GetHeight()
    return f
end

-------------------------------------------------------------------------------
-- Vertical layout builder for option pages
--   local L = W:Layout(scrollChild, width)
--   L:Header("General")
--   L:Add(W:Toggle(...))
--   L:Pair(W:Slider(...), W:Slider(...))   -- two columns
--   L:Space(10)
--   L:Refresh()                            -- re-read all values
-------------------------------------------------------------------------------
function W:Layout(parent, width)
    local L = {
        parent = parent,
        x = W.PADDING,
        y = -W.PADDING,
        width = width - W.PADDING * 2,
        widgets = {},
    }

    function L:Place(widget, x, height)
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT", self.parent, "TOPLEFT", self.x + (x or 0), self.y)
        self.widgets[#self.widgets + 1] = widget
        return widget, height or widget.layoutHeight or widget:GetHeight()
    end

    function L:Add(widget, indent)
        self:CloseSection()
        local _, h = self:Place(widget, indent)
        self.y = self.y - h - W.SPACING
        self:Fit()
        return widget
    end

    function L:Pair(a, b)
        self:CloseSection()
        local half = math.floor(self.width / 2)
        local _, h1 = self:Place(a, 0)
        local h2 = 0
        if b then
            local _, hb = self:Place(b, half + 8)
            h2 = hb
        end
        self.y = self.y - math.max(h1, h2) - W.SPACING
        self:Fit()
        return a, b
    end

    function L:Header(text)
        self:CloseSection()
        if #self.widgets > 0 then self.y = self.y - 8 end
        return self:Add(W:Header(self.parent, text, self.width))
    end

    -- Two-column settings card (see Widgets/Section.lua). Rows are added to the
    -- returned section; it is closed automatically by the next layout call.
    function L:Section(title)
        self:CloseSection()
        local s = W:Section(self.parent, title, self.width)
        self:Place(s, 0)
        self.open = s
        return s
    end

    function L:CloseSection()
        local s = self.open
        if not s then return end
        self.open = nil
        self.y = self.y - s.layoutHeight - 16
        self:Fit()
    end

    function L:Text(text, size)
        return self:Add(W:Label(self.parent, text, size, "textDim", self.width))
    end

    function L:Space(px)
        self:CloseSection()
        self.y = self.y - (px or W.SPACING)
        self:Fit()
    end

    function L:Fit()
        local extra = self.open and self.open.layoutHeight or 0
        self.parent:SetHeight(-self.y + extra + W.PADDING)
    end

    function L:Refresh()
        for _, w in ipairs(self.widgets) do W:Refresh(w) end
    end

    -- module pages: one banner while the module is off (Options.lua sets
    -- buildCtx.banner for the first layout of a page build)
    local O = GUI.Options
    local ctx = O and O.buildCtx
    if ctx and ctx.banner and not ctx.bannerDone then
        ctx.bannerDone = true
        local m = ctx.banner
        local S = L:Section("Module Disabled")
        local mlabel = GUI:Tr(m.info.label or m.name)
        S:Custom(nil, W:Label(S, GUI:Tr("|cffff5555%s is turned off.|r Its settings can still be changed and apply once it "
            .. "is on. Turning it on may need a reload."):format(mlabel), 12, "text",
            S:GetWidth() - 28), true)
        S:Button(nil, GUI:Tr("Enable %s"):format(mlabel), function()
            GUI:SetModuleEnabled(m.name, true)
            if O.InvalidatePages then O:InvalidatePages() end
        end, "primary")
    end

    return L
end
