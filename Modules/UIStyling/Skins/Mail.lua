-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Mail skin
-- MailFrame (inbox rows, page arrows, Open All, tabs), SendMailFrame (To /
-- Subject fields, letter body, attachment slots, money input, Send /
-- Cancel) and OpenMailFrame (letter, invoice texts, attachments, Reply /
-- Delete / Close).
--
-- Blizzard_MailFrame is its own (always loaded) Blizzard addon; every frame
-- is looked up defensively by its global name. The Mail module's own
-- buttons (Open All over Blizzard's button, Address Book right of the To
-- field, status line above the window) are never touched or covered.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Usable = US.Usable
local NewTex = US.NewTex

local pcall, type, pairs, ipairs, wipe = pcall, type, pairs, ipairs, wipe
local max, min, rad = math.max, math.min, math.rad
local issecretvalue = issecretvalue or function() return false end

local function G(name) return rawget(_G, name) end

local ROW_INSET = { 44, 3, 1, 4 }        -- inbox row card, right of the icon
local BUTTON_INSET = { 1, 0, 1, 0 }      -- neighbouring panel buttons keep a gap

local MailSkin                           -- the registered skin (set below)

-- own state (weak, keyed by Blizzard objects)
local chevrons = U.WeakTable()           -- page button -> { tex, tex }
local stripes = U.WeakTable()            -- inbox row -> unread marker
local cropped = U.WeakTable()            -- send attachment icon -> true
local slotOf = U.WeakTable()             -- attachment IconBorder -> button
local htmlColors = U.WeakTable()         -- SimpleHTML -> original color (or false)
local undoArmed = false

local function Rows()
    local n = rawget(_G, "INBOXITEMS_TO_DISPLAY")
    return (type(n) == "number" and not issecretvalue(n)) and n or 7
end

local function MaxAttachments()
    local n = rawget(_G, "ATTACHMENTS_MAX")
    return (type(n) == "number" and not issecretvalue(n)) and n or 16
end

local function IsFontString(r)
    local ok, kind = pcall(r.GetObjectType, r)
    return ok and kind == "FontString"
end

-- theme font on every font string region of a frame
local function TextRegions(skin, frame, opts)
    if not Usable(frame) then return end
    local regions = { frame:GetRegions() }
    for _, r in ipairs(regions) do
        if IsFontString(r) then skin:Text(r, opts) end
    end
end

-- letter text color (flat background instead of parchment)
local function BodyColor(skin)
    local r, g, b = US:TextColor(skin:DB())
    if r then return { r, g, b, 1 } end
    local tr, tg, tb = T:Color("text")
    return { tr, tg, tb, 1 }
end

-------------------------------------------------------------------------------
-- Window frame (ButtonFrameTemplate)
-------------------------------------------------------------------------------
local function Window(skin, frame)
    skin:StripFrame(frame, { regions = true })
    skin:Box(frame, { kind = "window" })
    local name = frame.GetName and frame:GetName()
    local tc = frame.TitleContainer
    local title = (tc and tc.TitleText) or frame.TitleText or (name and G(name .. "TitleText"))
    if title then skin:Title(title) end
    local close = frame.CloseButton or (name and G(name .. "CloseButton"))
    if close then skin:CloseButton(close) end
end

local function Tabs(skin)
    for i = 1, 2 do
        local tab = G("MailFrameTab" .. i)
        if Usable(tab) then skin:Tab(tab) end
    end
end

-------------------------------------------------------------------------------
-- Inbox
-------------------------------------------------------------------------------
-- page arrows: flat box + own chevron (Blizzard's arrow art is faded)
local function PaintChevron(btn, hover)
    local c = chevrons[btn]
    if not c then return end
    local r, g, b, a
    if not btn:IsEnabled() then
        r, g, b = T:Color("textDim")
        a = 0.4
    elseif hover then
        r, g, b = T:Accent()
        a = 1
    else
        r, g, b = T:Color("text")
        a = 1
    end
    c[1]:SetVertexColor(r, g, b, a)
    c[2]:SetVertexColor(r, g, b, a)
end
local function ChevronEnter(btn) PaintChevron(btn, true) end
local function ChevronLeave(btn) PaintChevron(btn, false) end
local function ChevronState(btn) PaintChevron(btn, btn:IsMouseOver() and true or false) end

local function PageButton(skin, btn, prev)
    if not Usable(btn) then return end
    skin:Button(btn, { noFont = true, inset = { 7, 7, 7, 7 } })
    TextRegions(skin, btn)                       -- "Prev" / "Next" labels
    local c = chevrons[btn]
    if not c then
        c = { NewTex(btn, "OVERLAY", 7), NewTex(btn, "OVERLAY", 7) }
        chevrons[btn] = c
        skin:HookScript(btn, "OnEnter", ChevronEnter)
        skin:HookScript(btn, "OnLeave", ChevronLeave)
        skin:HookScript(btn, "OnEnable", ChevronState)
        skin:HookScript(btn, "OnDisable", ChevronState)
    end
    -- "<" = rising stroke on top, falling stroke below (">" mirrored)
    local up, down = rad(45), rad(-45)
    c[1]:SetRotation(prev and up or down)
    c[2]:SetRotation(prev and down or up)
    for i, tex in ipairs(c) do
        tex:SetSize(6.5, max(GUI:Pixel(btn) * 2, 1.4))
        tex:ClearAllPoints()
        tex:SetPoint("CENTER", btn, "CENTER", 0, i == 1 and 2.2 or -2.2)
        tex:Show()
    end
    ChevronState(btn)
end

-- unread mails: accent line on the left of the row (read = desaturated icon)
local function Stripe(skin, db, item)
    local btn = item.Button or G(item:GetName() .. "Button")
    local icon = btn and (btn.Icon or btn.icon)
    local unread = false
    if db.unreadMarker and Usable(btn) and btn:IsShown() and icon then
        local ok, desat = pcall(icon.IsDesaturated, icon)
        unread = ok and desat == false
    end
    local t = stripes[item]
    if not unread then
        if t then t:Hide() end
        return
    end
    if not t then
        t = NewTex(item, "ARTWORK", 2)
        stripes[item] = t
    end
    local px = GUI:Pixel(item)
    local _, _, _, _, bs = US:Border(db)
    local edge = (db.rowCards and bs > 0) and px or 0
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", item, "TOPLEFT", ROW_INSET[1] + edge, -(ROW_INSET[2] + edge))
    t:SetPoint("BOTTOMLEFT", item, "BOTTOMLEFT", ROW_INSET[1] + edge, ROW_INSET[4] + edge)
    t:SetWidth(px * 2)
    local r, g, b = T:Accent()
    t:SetVertexColor(r, g, b, 1)
    t:Show()
end

-- after every InboxFrame:Update (rows are static, only state changes)
local function OnInboxUpdate()
    local skin = MailSkin
    local db = skin:DB()
    for i = 1, Rows() do
        local item = G("MailItem" .. i)
        if Usable(item) then
            local exp = G("MailItem" .. i .. "ExpireTime")
            if Usable(exp) and exp.GetFontString then
                local fs = exp:GetFontString()
                if fs then skin:Text(fs) end
            end
            Stripe(skin, db, item)
        end
    end
end

local function Inbox(skin, db)
    local inbox = G("InboxFrame")
    if not Usable(inbox) then return end
    local bg = G("InboxFrameBg")
    if bg then skin:Fade(bg) end
    for i = 1, Rows() do
        local item = G("MailItem" .. i)
        if Usable(item) then
            skin:FadeRegions(item)                       -- row frame art + separator line
            if db.rowCards then skin:Box(item, { kind = "panel", inset = ROW_INSET }) end
            local btn = item.Button or G("MailItem" .. i .. "Button")
            if Usable(btn) then
                local slot = G("MailItem" .. i .. "ButtonSlot")
                if slot then skin:Fade(slot) end
                skin:ItemButton(btn)                     -- cropped icon, quality border
            end
            local sender, subject = G("MailItem" .. i .. "Sender"), G("MailItem" .. i .. "Subject")
            if sender then skin:Text(sender) end
            if subject then skin:Text(subject) end
        end
    end
    PageButton(skin, inbox.PrevPageButton, true)
    PageButton(skin, inbox.NextPageButton, false)
    -- Blizzard's Open All (the Mail module puts its own button on top and fades this one)
    local openAll = inbox.OpenAllMail or G("OpenAllMail")
    if Usable(openAll) then skin:Button(openAll) end
    local page = G("InboxCurrentPage")
    if page then skin:Text(page) end
    OnInboxUpdate()
end

-------------------------------------------------------------------------------
-- Send mail
-------------------------------------------------------------------------------
-- attachment slot border: item quality or the inset border color
local function PaintSlot(btn)
    local skin = MailSkin
    if not skin:GetBox(btn) then return end
    local ib = btn.IconBorder
    if Usable(ib) and ib:IsShown() then
        local r, g, b = ib:GetVertexColor()
        if type(r) == "number" and type(g) == "number" and type(b) == "number"
            and not (issecretvalue(r) or issecretvalue(g) or issecretvalue(b))
            and max(r, g, b) - min(r, g, b) > 0.1 then
            skin:BoxBorder(btn, r, g, b, 1)
            return
        end
    end
    local br, bg, bb = T:Color("border")
    skin:BoxBorder(btn, br, bg, bb, 0.6)
end
local function SlotBorder(ib)
    local btn = slotOf[ib]
    if btn then PaintSlot(btn) end
end

-- the item icon of a send slot is the button's normal texture (recreated
-- after ClearNormalTexture), so it is cropped after every update
local function CropSlot(btn)
    local ok, nt = pcall(btn.GetNormalTexture, btn)
    if ok and nt then
        nt:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        cropped[nt] = true
    end
end

local function SendSlot(skin, btn)
    if not Usable(btn) then return end
    skin:FadeRegions(btn, { layers = { BACKGROUND = true } })   -- empty slot art
    skin:Box(btn, { kind = "inset", inset = { -1, -1, -1, -1 } })
    local ib = btn.IconBorder
    if Usable(ib) then
        skin:KeepFaded(ib)
        if not slotOf[ib] then
            slotOf[ib] = btn
            skin:SecureHook(ib, "SetVertexColor", SlotBorder)
            skin:SecureHook(ib, "Show", SlotBorder)
            skin:SecureHook(ib, "Hide", SlotBorder)
        end
    end
    CropSlot(btn)
    PaintSlot(btn)
end

local function OnSendUpdate()
    for i = 1, MaxAttachments() do
        local btn = G("SendMailAttachment" .. i)
        if Usable(btn) then
            CropSlot(btn)
            PaintSlot(btn)
        end
    end
end

-- radio buttons (Send money / COD, 16 px): flat box + accent square
local function Radio(skin, cb)
    if not Usable(cb) then return end
    skin:CheckBox(cb, { inset = 2, markInset = 5 })
    local name = cb:GetName()
    local text = cb.text or (name and G(name .. "Text"))
    if text then skin:Text(text) end
end

local function Send(skin, db)
    local send = G("SendMailFrame")
    if not Usable(send) then return end
    -- divider bars (the COD error coin stays)
    local coin = G("SendMailErrorCoin")
    skin:FadeRegions(send, { keep = coin and { [coin] = true } or nil })

    -- letter body
    local sf = G("SendMailScrollFrame")
    if Usable(sf) then
        if Usable(sf.ScrollBar) then skin:ScrollBar(sf.ScrollBar) end
        if not db.keepStationery then
            local l, r = G("SendStationeryBackgroundLeft"), G("SendStationeryBackgroundRight")
            if l then skin:Fade(l) end
            if r then skin:Fade(r) end
            skin:Box(sf, { kind = "inset" })
            local body = G("SendMailBodyEditBox")
            if Usable(body) then skin:Text(body, { color = BodyColor(skin) }) end
        end
    end

    -- To / Subject (the Mail module's Address Book button sits right of the To field)
    local nameBox, subject = G("SendMailNameEditBox"), G("SendMailSubjectEditBox")
    if Usable(nameBox) then
        skin:EditBox(nameBox, { inset = { -4, 2, 0, 3 } })
        TextRegions(skin, nameBox)
    end
    if Usable(subject) then
        skin:EditBox(subject, { inset = { -4, 0, 0, 0 } })
        TextRegions(skin, subject)
    end
    TextRegions(skin, G("SendMailCostMoneyFrame"))

    -- attachments
    for i = 1, MaxAttachments() do SendSlot(skin, G("SendMailAttachment" .. i)) end

    -- money
    local money = G("SendMailMoney")
    for _, k in ipairs({ "Gold", "Silver", "Copper" }) do
        local eb = (money and money[k:lower()]) or G("SendMailMoney" .. k)
        if Usable(eb) then skin:EditBox(eb) end
    end
    local moneyText = G("SendMailMoneyText")
    if moneyText then skin:Text(moneyText) end
    Radio(skin, G("SendMailSendMoneyButton"))
    Radio(skin, G("SendMailCODButton"))
    local inset = G("SendMailMoneyInset")
    if Usable(inset) then
        skin:FadeNineSlice(inset)
        if inset.Bg then skin:Fade(inset.Bg) end
        skin:FadeRegions(inset)
        skin:Box(inset, { kind = "inset" })
    end
    local moneyBg = G("SendMailMoneyBg")
    if Usable(moneyBg) then skin:FadeRegions(moneyBg) end

    -- Send / Cancel
    for _, n in ipairs({ "SendMailMailButton", "SendMailCancelButton" }) do
        local b = G(n)
        if Usable(b) then skin:Button(b, { inset = BUTTON_INSET }) end
    end
end

-------------------------------------------------------------------------------
-- Open mail
-------------------------------------------------------------------------------
-- SimpleHTML letter body: color only (font calls differ from font strings)
local function HTMLColor(obj, c)
    if not Usable(obj) or type(obj.SetTextColor) ~= "function" then return end
    if htmlColors[obj] == nil then
        local ok, r, g, b, a = pcall(obj.GetTextColor, obj)
        if ok and type(r) == "number" and not issecretvalue(r) then
            htmlColors[obj] = { r, g, b, a or 1 }
        else
            htmlColors[obj] = false
        end
    end
    pcall(obj.SetTextColor, obj, c[1], c[2], c[3], c[4])
end

-- auction invoices / crafting order letters use the dark parchment font
local function InvoiceTexts(skin, c)
    local opts = { color = c }
    TextRegions(skin, G("OpenMailInvoiceFrame"), opts)
    local cons = G("ConsortiumMailFrame")
    if Usable(cons) then
        TextRegions(skin, cons, opts)
        TextRegions(skin, cons.CommissionPaidDisplay, opts)
    end
    for _, n in ipairs({ "OpenMailDepositMoneyFrame", "OpenMailHouseCutMoneyFrame", "OpenMailSalePriceMoneyFrame" }) do
        TextRegions(skin, G(n), opts)                   -- the "+" / "-" / count labels
    end
end

local function OpenMail(skin, db)
    local om = G("OpenMailFrame")
    if not Usable(om) then return end
    Window(skin, om)
    for _, n in ipairs({ "OpenMailReportSpamButton", "OpenMailReplyButton", "OpenMailDeleteButton",
                         "OpenMailCancelButton" }) do
        local b = G(n)
        if Usable(b) then skin:Button(b, { inset = BUTTON_INSET }) end
    end
    for _, n in ipairs({ "OpenMailSenderLabel", "OpenMailSubjectLabel", "OpenMailSubject", "OpenMailAttachmentText" }) do
        local fs = G(n)
        if fs then skin:Text(fs) end
    end
    local sender = G("OpenMailSender")
    if Usable(sender) and sender.Name then skin:Text(sender.Name) end

    local sf = G("OpenMailScrollFrame")
    if Usable(sf) then
        if Usable(sf.ScrollBar) then skin:ScrollBar(sf.ScrollBar) end
        if not db.keepStationery then
            local l, r = G("OpenStationeryBackgroundLeft"), G("OpenStationeryBackgroundRight")
            if l then skin:Fade(l) end
            if r then skin:Fade(r) end
            skin:Box(sf, { kind = "inset" })
            local c = BodyColor(skin)
            HTMLColor(G("OpenMailBodyText"), c)
            InvoiceTexts(skin, c)
        end
    end

    -- letter, money and item attachments
    for _, n in ipairs({ "OpenMailLetterButton", "OpenMailMoneyButton" }) do
        local b = G(n)
        if Usable(b) then skin:ItemButton(b) end
    end
    for i = 1, MaxAttachments() do
        local b = G("OpenMailAttachmentButton" .. i)
        if Usable(b) then skin:ItemButton(b) end
    end
end

-------------------------------------------------------------------------------
-- Hooks / undo
-------------------------------------------------------------------------------
-- idempotent (the kit installs every hook once); also called from apply in
-- case Blizzard_MailFrame loaded after the skin's setup
local function InstallHooks(skin)
    local inbox = G("InboxFrame")
    if Usable(inbox) then skin:SecureHook(inbox, "Update", OnInboxUpdate) end
    skin:SecureHook("SendMailFrame_Update", OnSendUpdate)
end

local function ArmUndo(skin)
    if undoArmed then return end
    undoArmed = true
    skin:OnRestore(function()
        undoArmed = false
        for _, c in pairs(chevrons) do c[1]:Hide(); c[2]:Hide() end
        for _, t in pairs(stripes) do t:Hide() end
        for tex in pairs(cropped) do
            if Usable(tex) then pcall(tex.SetTexCoord, tex, 0, 1, 0, 1) end
        end
        wipe(cropped)
        local font = G("MailTextFontNormal")
        for obj, c in pairs(htmlColors) do
            if Usable(obj) then
                if c then
                    pcall(obj.SetTextColor, obj, c[1], c[2], c[3], c[4])
                elseif font and font.GetTextColor then
                    pcall(obj.SetTextColor, obj, font:GetTextColor())
                end
            end
        end
        wipe(htmlColors)
    end)
end

local listener = {}

MailSkin = US:RegisterSkin({
    key = "mail", label = "Mail", order = 40,
    desc = "Mailbox: inbox, send mail, open letter, attachments and tabs.",
    group = "windows",
    default = "gravity",
    defaults = {
        keepStationery = false,   -- keep Blizzard's letter paper behind the text
        rowCards = true,          -- flat card behind every inbox row
        unreadMarker = true,      -- accent line on unread mails
    },
    setup = function(skin)
        GUI:On("UISTYLING_ADDON_LOADED", listener, function(_, _, name)
            if name == "Blizzard_MailFrame" and skin:IsActive() then US:Call(skin, "apply") end
        end)
    end,
    apply = function(skin)
        local mf = G("MailFrame")
        if not Usable(mf) then return end
        InstallHooks(skin)
        local db = skin:DB()
        skin:Safe(Window, skin, mf)
        skin:Safe(Tabs, skin)
        skin:Safe(Inbox, skin, db)
        skin:Safe(Send, skin, db)
        skin:Safe(OpenMail, skin, db)
        ArmUndo(skin)
    end,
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
        local S = L:Section("Mail")
        S:Toggle("Keep letter paper", H.Get(ref, "keepStationery"), H.Set(ref, "keepStationery", Reskin),
            "Blizzard's parchment behind the letter text instead of the flat background (the text keeps its dark color).")
        S:Toggle("Inbox row backgrounds", H.Get(ref, "rowCards"), H.Set(ref, "rowCards", Reskin),
            "A flat card behind every mail in the inbox.")
        S:Toggle("Mark unread mail", H.Get(ref, "unreadMarker"), H.Set(ref, "unreadMarker", Reskin),
            "Accent line on the left of mails you have not read yet.")
    end,
    note = "The Open All and Address Book buttons of the Mail module keep their own look. "
        .. "Letter text without the parchment uses the theme text color (or this window's own text color).",
})
