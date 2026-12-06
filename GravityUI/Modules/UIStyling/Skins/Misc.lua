-------------------------------------------------------------------------------
-- GravityUI - UI Styling: smaller windows and popups
--
--   playerchoice  PlayerChoiceFrame (Blizzard_PlayerChoice): border, header
--                 and title art faded, flat edge / accent, title font, close
--                 button, flat option buttons. The background art stays: the
--                 option texts use Blizzard's dark parchment font.
--   queuestatus   QueueStatusFrame (queue tooltip of the eye button): flat
--                 box, entry fonts, separators faded. The eye button itself
--                 (Edit Mode element) stays Blizzard's.
--   bnettoast     BNToastFrame / TimeAlertFrame (Battle.net toasts): backdrop
--                 faded, flat box, fonts, flat close button
--   craftorders   ProfessionsCustomerOrdersFrame (crafting orders as a
--                 customer): window, tabs, search bar, lists, order form
--   housing       HousingDashboardFrame (Blizzard_HousingDashboard): window
--                 frame only - the house, catalog and collection pages keep
--                 Blizzard's art
-- Every Blizzard key is optional; nothing is written onto Blizzard frames.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local type, ipairs, pcall = type, ipairs, pcall
local Usable = US.Usable

local function FadeKeys(skin, frame, keys)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then skin:Fade(r) end
    end
end

local function TextIf(skin, fs, opts)
    if Usable(fs) then skin:Text(fs, opts) end
end

local function ButtonIf(skin, b)
    if Usable(b) then skin:Button(b) end
end

local function DropdownIf(skin, dd)
    if Usable(dd) then skin:Dropdown(dd) end
end

local function ScrollBarIf(skin, sb)
    if Usable(sb) then skin:ScrollBar(sb) end
end

local function Window(skin, f, opts)
    skin:StripFrame(f, opts)
    skin:Box(f, { kind = "window" })
    if Usable(f.CloseButton) then skin:CloseButton(f.CloseButton) end
    local tc = f.TitleContainer
    if tc and Usable(tc.TitleText) then skin:Title(tc.TitleText) end
end

-- active frames of a frame pool / pool collection (read only)
local function EachActive(pool, fn)
    if type(pool) ~= "table" or type(pool.EnumerateActive) ~= "function" then return end
    local list = {}
    pcall(function() for obj in pool:EnumerateActive() do list[#list + 1] = obj end end)
    for _, obj in ipairs(list) do if Usable(obj) then fn(obj) end end
end

-------------------------------------------------------------------------------
-- Player choice
-------------------------------------------------------------------------------
local function ChoiceOptions(skin, f)
    EachActive(f.optionPools, function(option)
        local bc = option.OptionButtonsContainer
        if not Usable(bc) then return end
        EachActive(bc.buttonFramePool, function(buttonFrame)
            local b = buttonFrame.Button or buttonFrame
            -- only the plain panel buttons (Left / Middle / Right art)
            if Usable(b) and b.Left and b.Right then skin:Button(b) end
        end)
    end)
end

local function ApplyChoice(skin, f)
    f = f or _G.PlayerChoiceFrame
    if not Usable(f) then return end
    skin:FadeNineSlice(f)
    FadeKeys(skin, f, { "BorderOverlay" })
    if Usable(f.Header) then FadeKeys(skin, f.Header, { "Texture" }) end
    local title = f.Title
    if Usable(title) then
        FadeKeys(skin, title, { "Left", "Right", "Middle" })
        TextIf(skin, title.Text)
    end
    -- background stays (option texts are dark parchment font): edge + accent only
    skin:Box(f, { kind = "window", bg = false, title = false })
    if Usable(f.CloseButton) then skin:CloseButton(f.CloseButton) end
    ChoiceOptions(skin, f)
end

US:RegisterSkin({
    key = "playerchoice", label = "Player Choice", order = 87,
    desc = "Choice windows (quest choices, powers): flat edge, title, flat option buttons.",
    addon = "Blizzard_PlayerChoice",
    default = "gravity",
    setup = function(skin)
        local f = _G.PlayerChoiceFrame
        -- every choice sets up its own border / title art and options
        if Usable(f) then skin:SecureHook(f, "TryShow", function(self) ApplyChoice(skin, self) end, "choice-show") end
    end,
    apply = function(skin) ApplyChoice(skin) end,
    note = "The background art and the option art stay Blizzard's (the option texts are made for them).",
})

-------------------------------------------------------------------------------
-- Queue status (eye button tooltip)
-------------------------------------------------------------------------------
local ENTRY_TEXTS = { "Title", "Status", "SubTitle", "TimeInQueue", "AverageWait", "ExtraText" }

local function QueueEntries(skin, f)
    EachActive(f.statusEntriesPool, function(entry)
        FadeKeys(skin, entry, { "EntrySeparator" })
        for _, k in ipairs(ENTRY_TEXTS) do TextIf(skin, entry[k]) end
        for _, k in ipairs({ "HealersFound", "TanksFound", "DamagersFound" }) do
            local rc = entry[k]
            if Usable(rc) then TextIf(skin, rc.Count) end
        end
    end)
end

US:RegisterSkin({
    key = "queuestatus", label = "Queue Status", order = 88,
    desc = "Queue tooltip of the group finder eye: flat box and fonts.",
    addon = "Blizzard_QueueStatusFrame",
    default = "gravity",
    setup = function(skin)
        local f = _G.QueueStatusFrame
        if Usable(f) then skin:SecureHook(f, "Update", function(self) QueueEntries(skin, self) end, "queue-update") end
    end,
    apply = function(skin)
        local f = _G.QueueStatusFrame
        if not Usable(f) then return end
        skin:FadeNineSlice(f)
        skin:Box(f, { kind = "window", title = false, accent = false })
        QueueEntries(skin, f)
    end,
    note = "The eye button itself is a Blizzard Edit Mode element and stays Blizzard's.",
})

-------------------------------------------------------------------------------
-- Battle.net toasts
-------------------------------------------------------------------------------
local TOAST_TEXTS = { "TopLine", "MiddleLine", "BottomLine", "DoubleLine", "Text" }

local function Toast(skin, f)
    if not Usable(f) then return end
    skin:FadeNineSlice(f)                       -- backdrop pieces sit on the frame itself
    for _, k in ipairs({ "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
                         "TopEdge", "BottomEdge", "LeftEdge", "RightEdge", "Center" }) do
        local r = f[k]
        if type(r) == "table" and r.SetAlpha then skin:KeepFaded(r) end
    end
    skin:Box(f, { kind = "window", title = false })
    if Usable(f.CloseButton) then skin:CloseButton(f.CloseButton, { size = 10 }) end
    for _, k in ipairs(TOAST_TEXTS) do TextIf(skin, f[k]) end
end

local function ApplyToasts(skin)
    Toast(skin, _G.BNToastFrame)
    Toast(skin, _G.TimeAlertFrame)
end

US:RegisterSkin({
    key = "bnettoast", label = "Battle.net Toasts", order = 89,
    desc = "Friend online / message toasts: flat box, fonts, close button.",
    addon = "Blizzard_BNet",
    default = "gravity",
    setup = function(skin)
        -- the backdrop is re-applied when a toast is resized for a new message
        for _, name in ipairs({ "BNToastFrame", "TimeAlertFrame" }) do
            local f = _G[name]
            if Usable(f) then skin:HookScript(f, "OnShow", function(self) Toast(skin, self) end, "toast-show") end
        end
    end,
    apply = ApplyToasts,
})

-------------------------------------------------------------------------------
-- Crafting orders (customer side)
-------------------------------------------------------------------------------
local function ListPanel(skin, p)
    if not Usable(p) then return end
    if Usable(p.NineSlice) then skin:FadeNineSlice(p) end
    skin:Box(p, { kind = "inset" })
    ScrollBarIf(skin, p.ScrollBar)
end

local function Inset(skin, f)
    if not Usable(f) then return end
    skin:FadeNineSlice(f)
    FadeKeys(skin, f, { "Bg" })
    skin:Box(f, { kind = "inset" })
end

local function OrderForm(skin, form)
    if not Usable(form) then return end
    for _, k in ipairs({ "LeftPanelBackground", "RightPanelBackground" }) do
        local p = form[k]
        if Usable(p) then
            skin:FadeNineSlice(p)
            skin:Box(p, { kind = "inset" })
        end
    end
    ButtonIf(skin, form.BackButton)
    local mq = form.MinimumQuality
    if Usable(mq) then DropdownIf(skin, mq.Dropdown) end
    DropdownIf(skin, form.OrderRecipientDropdown)
    if Usable(form.OrderRecipientTarget) then skin:EditBox(form.OrderRecipientTarget) end
    local pay = form.PaymentContainer
    if Usable(pay) then
        DropdownIf(skin, pay.DurationDropdown)
        ButtonIf(skin, pay.ListOrderButton)
        ButtonIf(skin, pay.CancelOrderButton)
    end
    local cl = form.CurrentListings
    if Usable(cl) then
        skin:StripFrame(cl)
        skin:Box(cl, { kind = "window", title = false })
        ButtonIf(skin, cl.CloseButton)
        local ol = cl.OrderList
        if Usable(ol) then ScrollBarIf(skin, ol.ScrollBar) end
    end
end

local function ApplyOrders(skin)
    local f = _G.ProfessionsCustomerOrdersFrame
    if not Usable(f) then return end
    Window(skin, f)
    Inset(skin, f.MoneyFrameInset)
    if Usable(f.MoneyFrameBorder) then skin:FadeRegions(f.MoneyFrameBorder) end
    for _, k in ipairs({ "BrowseTab", "OrdersTab" }) do
        if Usable(f[k]) then skin:Tab(f[k]) end
    end
    local browse = f.BrowseOrders
    if Usable(browse) then
        local bar = browse.SearchBar
        if Usable(bar) then
            if Usable(bar.SearchBox) then skin:EditBox(bar.SearchBox) end
            ButtonIf(skin, bar.SearchButton)
            DropdownIf(skin, bar.FilterDropdown)
        end
        ListPanel(skin, browse.CategoryList)
        ListPanel(skin, browse.RecipeList)
    end
    local my = f.MyOrdersPage
    if Usable(my) then ListPanel(skin, my.OrderList) end
    OrderForm(skin, f.Form)
end

US:RegisterSkin({
    key = "craftorders", label = "Crafting Orders", order = 90,
    retailOnly = true,   -- not on WoW Forever (own window layout / no such content)
    desc = "Crafting orders as a customer: flat window, tabs, search, lists and the order form.",
    addon = "Blizzard_ProfessionsCustomerOrders",
    default = "gravity",
    apply = ApplyOrders,
    note = "List rows, reagent slots and the output icon keep Blizzard's look.",
})

-------------------------------------------------------------------------------
-- Housing dashboard
-------------------------------------------------------------------------------
US:RegisterSkin({
    key = "housing", label = "Housing Dashboard", order = 91,
    retailOnly = true,   -- not on WoW Forever (own window layout / no such content)
    desc = "Housing dashboard: flat window frame.",
    addon = "Blizzard_HousingDashboard",
    default = "gravity",
    apply = function(skin)
        local f = _G.HousingDashboardFrame
        if Usable(f) then Window(skin, f) end
    end,
    note = "Only the window frame: the house, catalog and collection pages and the side tabs keep Blizzard's art.",
})
