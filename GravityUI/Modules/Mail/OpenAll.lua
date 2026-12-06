-------------------------------------------------------------------------------
-- GravityUI - Mail: Open All
--
-- One step at a time, every step re-reads the whole inbox:
--   1. scan: the first mail with something to take (money first, then the
--      first attachment that fits the bags); COD and GM mails are never
--      touched, mails that did not respond 3 times in a row are skipped
--   2. act : TakeInboxMoney / TakeInboxItem / DeleteInboxItem
--   3. wait: until the server answered (MAIL_INBOX_UPDATE, MAIL_SUCCESS,
--      MAIL_FAILED, PLAYER_MONEY or an error message), no command is
--      pending any more and at least MIN_DELAY passed - or STEP_TIMEOUT
--   4. verify by the inbox totals (index independent), back to 1
-- Nothing actionable left but more mail on the server (only 50 of up to 100
-- are sent at once): CheckInbox as soon as C_Mail.CanCheckInbox allows,
-- continue with the new mails, finish when the refresh brought nothing.
--
-- Because every step starts from a fresh scan, shifting indices (emptied
-- mails disappear, refreshes add mails) can never make it take from or
-- delete the wrong mail, and it always ends.
--
-- Click: everything. Right-click: gold only. Shift-click: also deletes
-- empty letters (option: always). Click while running: stop.
-------------------------------------------------------------------------------
local _, GUI = ...
local MAIL = GUI:GetModule("Mail")
if not MAIL then return end
local W, T = GUI.Widgets, GUI.Theme
local DB = MAIL.DB

local OA = MAIL:Part("openall", {})
MAIL.OpenAll = OA

local MIN_DELAY      = 0.2      -- Blizzard's own Open All waits 0.15 s between commands
local STEP_TIMEOUT   = 6        -- no answer after this: verify anyway and go on
local TIMEOUT_PAUSE  = 1        -- extra breath after a timeout
local MAX_ATTEMPTS   = 3        -- consecutive unsuccessful tries of one step -> skip the mail
local BACKOFF        = 2        -- after "Internal mail database error"
local NOT_READY_WAIT = 0.5      -- inbox data not there yet
local NOT_READY_MAX  = 10
local REFRESH_GRACE  = 15       -- seconds a requested inbox refresh may take
local MAX_REFRESH    = 10
local STATUS_LINGER  = 6

local EVENTS = { "MAIL_INBOX_UPDATE", "MAIL_SUCCESS", "MAIL_FAILED", "PLAYER_MONEY", "UI_ERROR_MESSAGE" }

local run                   -- state of the current run, nil while idle
local button, status, driver
local evOwner = {}
local statusToken = 0

-------------------------------------------------------------------------------
-- API helpers (resolved at call time)
-------------------------------------------------------------------------------
local function Money()
    local f = rawget(_G, "GetMoney")
    return f and tonumber(f()) or 0
end

local function NumItems()
    local n, total = GetInboxNumItems()
    n = tonumber(n) or 0
    total = tonumber(total) or n
    if total < n then total = n end
    return n, total
end

local function MaxAttachments()
    return tonumber(rawget(_G, "ATTACHMENTS_MAX_RECEIVE")) or 16
end

local function CommandPending()
    local CM = rawget(_G, "C_Mail")
    if not (CM and CM.IsCommandPending) then return false end
    return CM.IsCommandPending() and true or false
end

local function HasItem(i, slot)
    local f = rawget(_G, "HasInboxItem")
    if f then return f(i, slot) and true or false end
    return GetInboxItem(i, slot) ~= nil
end

-- sender, subject, money, cod, itemCount, canReply, isGM, ready, wasRead
local function Header(i)
    local _, _, sender, subject, money, cod, _, itemCount, wasRead, _, _, canReply, isGM = GetInboxHeaderInfo(i)
    local ready = sender ~= nil or subject ~= nil or money ~= nil
    return sender, subject, tonumber(money) or 0, tonumber(cod) or 0, tonumber(itemCount) or 0,
        canReply and true or false, isGM and true or false, ready, wasRead and true or false
end

-- totals of the visible inbox (verification does not depend on indices)
local function Sums(n)
    local items, money = 0, 0
    for i = 1, n do
        local _, _, _, _, m, _, _, ic = GetInboxHeaderInfo(i)
        money = money + (tonumber(m) or 0)
        items = items + (tonumber(ic) or 0)
    end
    return items, money
end

-- free slots: generic bags (backpack + bags of family 0), reagent bag
local function FreeSlots()
    local C = rawget(_G, "C_Container")
    local get = C and C.GetContainerNumFreeSlots
    if not get then return 99, 0 end
    local last = tonumber(rawget(_G, "NUM_BAG_SLOTS")) or 4
    local generic = 0
    for bag = 0, last do
        local free, family = get(bag)
        if (tonumber(family) or 0) == 0 then generic = generic + (tonumber(free) or 0) end
    end
    local E = rawget(_G, "Enum")
    local rb = E and E.BagIndex and E.BagIndex.ReagentBag or (last + 1)
    local reagent = tonumber((get(rb))) or 0
    return generic, reagent
end

local function IsReagent(itemID)
    local CI = rawget(_G, "C_Item")
    local f = CI and CI.GetItemInfo
    if not (f and itemID) then return false end
    local ok, r = pcall(function() return select(17, f(itemID)) end)
    return ok and r and true or false
end

local function Err(name, fallback)
    local s = rawget(_G, name)
    return type(s) == "string" and s or fallback
end

-------------------------------------------------------------------------------
-- Status line (above the mail frame) and button text
-------------------------------------------------------------------------------
local function SetStatus(text, linger)
    if not status then return end
    statusToken = statusToken + 1
    if not text then status:Hide() return end
    status.text:SetText(text)
    status:Show()
    if linger then
        local token = statusToken
        C_Timer.After(linger, function()
            if token == statusToken and not run and status then status:Hide() end
        end)
    end
end

local function UpdateButton()
    if not button then return end
    button.text:SetText(run and (run.stopping and "Stopping" or "Stop") or "Open All")
end

local function UpdateProgress()
    local r = run
    if not r then return end
    local v = r.view or {}
    local hidden = math.max(0, (v.total or 0) - (v.n or 0))
    local c = r.wait and r.wait.cur
    local done = c and c.counted and 1 or 0       -- current mail already counted
    local index = r.opened + ((c and not c.counted) and 1 or 0)
    local total = math.max(index, r.opened - done + (v.actionable or 0) + hidden)
    local gold = Money() - r.startMoney
    local text
    if index == 0 then
        text = r.delete and "Deleting empty letters …" or "Opening …"
    else
        text = ("Opening %d/%d …"):format(index, total)
    end
    if gold > 0 then text = text .. "  " .. MAIL.Money(gold) end
    SetStatus(text)
end

-------------------------------------------------------------------------------
-- Scan
-------------------------------------------------------------------------------
-- empty mail that may be deleted (never one with money, items or COD)
local function Deletable(r, i, key, canReply, wasRead)
    local f = rawget(_G, "InboxItemCanDelete")
    if f and not f(i) then return false end      -- would be returned to the sender
    for slot = 1, MaxAttachments() do
        if HasItem(i, slot) then return false end
    end
    if canReply and not DB().deletePlayerText then
        -- letter from a player: only without text; unread letters are left
        -- alone (GetInboxText would mark them as read)
        if not wasRead then return false end
        local cached = r.textCache[key]
        if cached == nil then
            local get = rawget(_G, "GetInboxText")
            local body = get and get(i)
            cached = type(body) == "string" and not body:find("%S")
            r.textCache[key] = cached
        end
        if not cached then return false end
    end
    return true
end

-- returns the next action (or nil) and counts for progress / summary
local function Scan(r)
    local n, total = NumItems()
    local v = { n = n, total = total, actionable = 0, cod = 0, gm = 0, blocked = 0, itemsLeft = 0,
                stuck = 0, notReady = 0, letters = 0 }
    local action
    local generic, reagent        -- bag space, read once per scan
    local keep = tonumber(DB().keepFree) or 0
    local maxSlot = MaxAttachments()
    for i = 1, n do
        local sender, subject, money, cod, itemCount, canReply, isGM, ready, wasRead = Header(i)
        if not ready then
            v.notReady = v.notReady + 1
        else
            local id = tostring(sender) .. "\31" .. tostring(subject)
            local key = id .. "\31" .. money .. "\31" .. itemCount .. "\31" .. cod
            if isGM then
                v.gm = v.gm + 1                 -- Blizzard: GM mails are opened by hand
            elseif cod > 0 then
                v.cod = v.cod + 1               -- never pay COD automatically
            elseif r.stuck[key] then
                v.stuck = v.stuck + 1
            else
                local takeSlot, takeID, takeCount, blocked
                if itemCount > 0 and not r.moneyOnly then
                    for slot = 1, maxSlot do
                        if HasItem(i, slot) then
                            local _, itemID, _, count, _, _, isCurrency = GetInboxItem(i, slot)
                            if not (itemID and r.failed[itemID]) then
                                local fits = isCurrency and true or false
                                if not fits then
                                    if not generic then generic, reagent = FreeSlots() end
                                    fits = generic > keep or (reagent > 0 and IsReagent(itemID))
                                end
                                if fits then
                                    takeSlot, takeID, takeCount = slot, itemID, tonumber(count) or 1
                                    break
                                end
                                blocked = true
                            end
                        end
                    end
                end
                if money > 0 or takeSlot then
                    v.actionable = v.actionable + 1
                    if not action then
                        action = { i = i, id = id, key = key, sender = sender, subject = subject }
                        if money > 0 then
                            action.kind, action.amount = "money", money
                        else
                            action.kind, action.slot, action.itemID, action.count = "item", takeSlot, takeID, takeCount
                        end
                    end
                elseif blocked then
                    v.blocked = v.blocked + 1
                elseif itemCount > 0 then
                    v.itemsLeft = v.itemsLeft + 1   -- gold only / failed items
                else
                    v.letters = v.letters + 1
                    if r.delete and not action and Deletable(r, i, key, canReply, wasRead) then
                        action = { i = i, id = id, key = key, sender = sender, subject = subject, kind = "delete" }
                    end
                end
            end
        end
    end
    return action, v
end

-------------------------------------------------------------------------------
-- Steps
-------------------------------------------------------------------------------
local function Execute(r, a, v, now)
    local akey = a.kind .. "\31" .. a.i .. "\31" .. (a.slot or 0) .. "\31" .. a.key
    local tries = (r.attempts[akey] or 0) + 1
    if tries > MAX_ATTEMPTS then
        r.attempts[akey] = nil
        r.stuck[a.key] = true
        r.stuckCount = r.stuckCount + 1
        MAIL:Error(("Skipping \"%s\" from %s - the server did not take it."):format(
            tostring(a.subject or "?"), tostring(a.sender or "?")))
        return
    end
    r.attempts[akey] = tries

    -- mail ordinal for the progress: another index or sender / subject, or
    -- the previous mail disappeared (an emptied mail without text is deleted);
    -- a mail counts once its first step succeeded
    local c
    if a.kind ~= "delete" then
        c = r.cur
        if not c or c.i ~= a.i or c.id ~= a.id or v.n < c.n then
            c = { counted = false }
            r.cur = c
        end
        c.i, c.id, c.n = a.i, a.id, v.n
    end

    local items, money = Sums(v.n)
    r.wait = {
        kind = a.kind, akey = akey, t0 = now, itemID = a.itemID, count = a.count, cur = c,
        snapN = v.n, snapItems = items, snapMoney = money,
    }
    if a.kind == "money" then
        TakeInboxMoney(a.i)
    elseif a.kind == "item" then
        TakeInboxItem(a.i, a.slot)
    else
        DeleteInboxItem(a.i)
    end
    UpdateProgress()
end

local function StepDone(r, w, now)
    local n = NumItems()
    local items, money = Sums(n)
    local ok
    if w.kind == "money" then
        ok = money < w.snapMoney or n < w.snapN
    elseif w.kind == "item" then
        ok = w.success or items < w.snapItems or n < w.snapN
    else
        ok = n < w.snapN
    end
    if n < w.snapN then r.cur = nil end     -- that mail is gone: the next one is a new mail
    if ok then
        r.attempts[w.akey] = nil
        if w.cur and not w.cur.counted then
            w.cur.counted = true
            r.opened = r.opened + 1
        end
        if w.kind == "item" then
            r.items = r.items + 1
            r.qty = r.qty + (w.count or 1)
        elseif w.kind == "delete" then
            r.deleted = r.deleted + 1
        end
    end
    if w.backoff then
        r.pauseUntil = now + w.backoff
    elseif w.timedOut then
        r.pauseUntil = now + TIMEOUT_PAUSE
    end
end

-- more mail on the server: returns true while waiting for it
local function Refresh(r, now)
    local f = r.refresh
    if not f then
        if r.refreshes >= MAX_REFRESH then return false end
        r.refreshes = r.refreshes + 1
        r.cur = nil
        local can, wait = true, 0
        local CM = rawget(_G, "C_Mail")
        if CM and CM.CanCheckInbox then
            local ok, c, s = pcall(CM.CanCheckInbox)
            if ok then can, wait = c and true or false, tonumber(s) or 0 end
        end
        f = { at = now + (can and 0 or math.max(wait, 0.5)) }
        r.refresh = f
    end
    if not f.sentAt then
        if now < f.at then
            SetStatus(("Waiting for more mail … %d s"):format(math.ceil(f.at - now)))
            return true
        end
        CheckInbox()
        f.sentAt = now
        SetStatus("Fetching more mail …")
        return true
    end
    if not f.got and now - f.sentAt < REFRESH_GRACE then return true end
    -- the refreshed inbox was scanned and had nothing to collect
    r.refresh = nil
    return false
end

local function Step(r, now)
    if r.pauseUntil and now < r.pauseUntil then return end
    r.pauseUntil = nil
    local action, v = Scan(r)
    r.view = v
    if action then
        r.refresh = nil
        r.notReadyTries = 0
        Execute(r, action, v, now)
        return
    end
    if v.notReady > 0 and r.notReadyTries < NOT_READY_MAX then
        r.notReadyTries = r.notReadyTries + 1
        r.pauseUntil = now + NOT_READY_WAIT
        SetStatus("Reading the inbox …")
        return
    end
    if v.total > v.n and Refresh(r, now) then
        -- waiting for the server: no full rescan every frame
        -- (MAIL_INBOX_UPDATE ends the pause early)
        r.pauseUntil = now + 0.5
        return
    end
    OA:Finish()
end

local function Tick()
    local r = run
    if not r then
        if driver then driver:Hide() end
        return
    end
    if not MAIL:IsMailOpen() then
        OA:Finish("closed")
        return
    end
    local now = GetTime()
    local w = r.wait
    if w then
        local el = now - w.t0
        if el < MIN_DELAY then return end
        local answered = w.signal and not CommandPending()
        if not answered and el < STEP_TIMEOUT then return end
        if not answered then
            w.timedOut = true
            r.timeouts = r.timeouts + 1
        end
        r.wait = nil
        StepDone(r, w, now)
    end
    if r.stopping then
        OA:Finish("stopped")         -- the last command was answered
        return
    end
    if run == r then Step(r, now) end
end

-------------------------------------------------------------------------------
-- Server answers
-------------------------------------------------------------------------------
local function OnEvent(_, event, a1, a2)
    local r = run
    if not r then return end
    local w = r.wait
    if event == "MAIL_INBOX_UPDATE" then
        if w then w.signal = true end
        if r.refresh and r.refresh.sentAt then
            r.refresh.got = true
            if not w then r.pauseUntil = nil end
        end
    elseif event == "MAIL_SUCCESS" then
        if w then
            w.signal = true
            if w.kind == "item" then w.success = true end
        end
    elseif event == "MAIL_FAILED" then
        if not w then return end
        w.signal = true
        w.failed = true
        local itemID = tonumber(a1) or w.itemID
        if w.kind == "item" and itemID and not r.failed[itemID] then
            r.failed[itemID] = true             -- like Blizzard: not tried again this run
            r.failedCount = r.failedCount + 1
        end
    elseif event == "PLAYER_MONEY" then
        if w and w.kind == "money" then w.signal = true end
    elseif event == "UI_ERROR_MESSAGE" then
        if not w then return end
        local msg = type(a2) == "string" and a2 or a1
        if type(msg) ~= "string" or MAIL.Secret(msg) then return end
        if msg == Err("ERR_INV_FULL", "Inventory is full.") then
            w.signal, w.failed = true, true
            local generic = FreeSlots()
            if generic <= (tonumber(DB().keepFree) or 0) then
                r.bagsFull = true               -- items are not tried until there is room
            elseif w.itemID and not r.failed[w.itemID] then
                r.failed[w.itemID] = true       -- does not fit (reagent bag / special bag)
                r.failedCount = r.failedCount + 1
            end
        elseif msg == Err("ERR_ITEM_MAX_COUNT", "You can't carry any more of those items.") then
            w.signal, w.failed = true, true
            if w.itemID and not r.failed[w.itemID] then
                r.failed[w.itemID] = true
                r.failedCount = r.failedCount + 1
            end
        elseif msg == Err("ERR_MAIL_DATABASE_ERROR", "Internal mail database error.") then
            w.signal, w.failed = true, true
            w.backoff = BACKOFF
        end
    end
end

-------------------------------------------------------------------------------
-- Run control
-------------------------------------------------------------------------------
function OA:IsRunning()
    return run ~= nil
end

function OA:Start(moneyOnly, delete)
    if run or not MAIL:IsEnabled() or not MAIL:IsMailOpen() then return false end
    local n, total = NumItems()
    if total == 0 then
        MAIL:Print("Your inbox is empty.")
        return false
    end
    if not driver then
        driver = CreateFrame("Frame")
        driver:Hide()
        driver:SetScript("OnUpdate", Tick)
    end
    run = {
        startMoney = Money(), moneyOnly = moneyOnly and true or false, delete = delete and true or false,
        opened = 0, items = 0, qty = 0, deleted = 0, failedCount = 0, stuckCount = 0, timeouts = 0,
        refreshes = 0, notReadyTries = 0,
        failed = {}, attempts = {}, stuck = {}, textCache = {},
        view = { n = n, total = total },
    }
    MAIL.Events(evOwner, true, OnEvent, unpack(EVENTS))
    UpdateButton()
    SetStatus(moneyOnly and "Collecting gold …" or "Opening …")
    driver:Show()
    return true
end

local function Summary(r, v, reason)
    local db = DB()
    local got = {}
    if r.gold > 0 then got[#got + 1] = MAIL.Money(r.gold) end
    if r.items > 0 then got[#got + 1] = MAIL.Plural(r.items, "item") end
    local head = "Nothing to collect."
    if #got > 0 then
        head = ("Collected %s from %s."):format(table.concat(got, " and "), MAIL.Plural(math.max(r.opened, 1), "mail"))
    end
    if reason == "stopped" then
        head = "Stopped. " .. head
    elseif reason == "closed" then
        head = "Mailbox closed. " .. head
    end
    local extra = {}
    if r.deleted > 0 then extra[#extra + 1] = ("Deleted %s."):format(MAIL.Plural(r.deleted, "empty letter")) end
    local skipped = {}
    if (v.cod or 0) > 0 then skipped[#skipped + 1] = ("%d COD"):format(v.cod) end
    if (v.gm or 0) > 0 then skipped[#skipped + 1] = ("%d GM"):format(v.gm) end
    if #skipped > 0 then
        extra[#extra + 1] = ("Skipped %s %s - open them by hand."):format(table.concat(skipped, " and "),
            ((v.cod or 0) + (v.gm or 0)) == 1 and "mail" or "mails")
    end
    if r.moneyOnly and (v.itemsLeft or 0) > 0 then
        extra[#extra + 1] = ("Gold only: %s still %s items."):format(MAIL.Plural(v.itemsLeft, "mail"),
            v.itemsLeft == 1 and "holds" or "hold")
    end
    if r.failedCount > 0 then
        extra[#extra + 1] = ("%s could not be taken (carry limit or no fitting bag)."):format(MAIL.Plural(r.failedCount, "item"))
    end
    if r.stuckCount > 0 then
        extra[#extra + 1] = ("%s did not respond and %s skipped."):format(MAIL.Plural(r.stuckCount, "mail"),
            r.stuckCount == 1 and "was" or "were")
    end
    local hidden = (v.total or 0) - (v.n or 0)
    if not reason and hidden > 0 then
        extra[#extra + 1] = ("%s still waiting on the server - open the mailbox again in a moment."):format(
            MAIL.Plural(hidden, "more mail is", "more mails are"))
    end
    if db.summary then
        MAIL:Print(head .. (#extra > 0 and (" " .. table.concat(extra, " ")) or ""))
        if r.gold > 0 then MAIL:ReportGold(r.gold) end
    end
    if not r.moneyOnly and (v.blocked or 0) > 0 then
        local keep = tonumber(db.keepFree) or 0
        MAIL:Print(("|cffff6060Bags full|r%s - %s still %s items."):format(
            keep > 0 and (" (keeping %d free)"):format(keep) or "",
            MAIL.Plural(v.blocked, "mail"), v.blocked == 1 and "holds" or "hold"))
    end
    return head
end

-- reason: nil = done, "stopped", "closed", "disabled"
function OA:Finish(reason)
    local r = run
    if not r then return end
    run = nil
    MAIL.Events(evOwner, false, nil, unpack(EVENTS))
    if driver then driver:Hide() end
    r.gold = math.max(0, Money() - r.startMoney)
    local v = r.view or {}
    MAIL.lastRun = { gold = r.gold, items = r.items, qty = r.qty, mails = r.opened, deleted = r.deleted, at = MAIL.Time() }
    UpdateButton()
    if reason == "disabled" then
        SetStatus(nil)
        return
    end
    local head = Summary(r, v, reason)
    SetStatus(head, STATUS_LINGER)
    GUI:Fire("MAIL_OPEN_ALL_DONE", MAIL.lastRun)
end

function OA:OnClick(mouse)
    if run then
        -- stop: wait for the answer to the command in flight (a second click
        -- stops at once), so the summary is complete
        if run.wait and not run.stopping then
            run.stopping = true
            UpdateButton()
            SetStatus("Stopping …")
        else
            self:Finish("stopped")
        end
        return
    end
    local moneyOnly = mouse == "RightButton"
    local delete = not moneyOnly and (IsShiftKeyDown() or DB().deleteEmpty) and true or false
    self:Start(moneyOnly, delete)
end

-------------------------------------------------------------------------------
-- Button (own frame on InboxFrame, over Blizzard's Open All button)
-------------------------------------------------------------------------------
local function BlizzButton()
    local inbox = rawget(_G, "InboxFrame")
    return (inbox and inbox.OpenAllMail) or rawget(_G, "OpenAllMail")
end

function OA.PostalLoaded()
    local A = rawget(_G, "C_AddOns")
    return A and A.IsAddOnLoaded and A.IsAddOnLoaded("Postal") and true or false
end

function OA:ApplyFonts()
    if not button then return end
    local function Apply(fs, th) th:ApplyTextFont(fs, DB().buttonFont, nil, nil, "text") end
    T:Bind(button.text, Apply, "font")
    if status then T:Bind(status.text, Apply, "font") end
end

local function Build()
    if button then return button end
    local inbox = rawget(_G, "InboxFrame")
    if not inbox then return nil end
    local b = W:Button(inbox, "Open All", 124, 26, function(_, mouse) OA:OnClick(mouse) end, "primary")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:ClearAllPoints()
    local blizz = BlizzButton()
    if blizz then
        b:SetPoint("CENTER", blizz, "CENTER", 0, 0)
        b:SetFrameLevel(blizz:GetFrameLevel() + 5)
    else
        b:SetPoint("CENTER", inbox, "BOTTOM", 0, 26)
    end
    W:SetTooltip(b, "Open All",
        "Collects gold and items from every mail. COD and GM mails are never opened.\n"
        .. "|cff30d1ffRight-click|r: gold only.\n|cff30d1ffShift-click|r: also delete empty letters.\n"
        .. "Click again to stop.")

    -- status line above the mail frame
    local s = CreateFrame("Frame", nil, b)
    local anchor = rawget(_G, "MailFrame") or inbox
    s:SetHeight(22)
    s:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 58, 4)        -- clear of the portrait
    s:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, 4)
    GUI:Style(s, "panel")
    s.text = W:Text(s, 12)
    s.text:SetPoint("LEFT", 8, 0)
    s.text:SetPoint("RIGHT", -8, 0)
    s.text:SetJustifyH("CENTER")
    s:Hide()

    button, status = b, s
    OA:ApplyFonts()
    return b
end

-- our button replaces Blizzard's while the feature is on (alpha only, so
-- its scripts and fields stay untouched)
local function ShowButton(on)
    local blizz = BlizzButton()
    if on then
        local b = Build()
        if not b then return end
        b:Show()
        if blizz then blizz:SetAlpha(0) end
    else
        if button then button:Hide() end
        if blizz and button then blizz:SetAlpha(1) end
    end
end

function OA:Update(active)
    local on = active and DB().openAll and not OA.PostalLoaded()
    if not on and run then self:Finish(active and "stopped" or "disabled") end
    if on or button then ShowButton(on and true or false) end
    if on then self:ApplyFonts() end
    UpdateButton()
end

function OA:OnMailShow()
    if MAIL:IsEnabled() and DB().openAll and not OA.PostalLoaded() then ShowButton(true) end
end

function OA:OnMailClosed()
    if run then self:Finish("closed") end
end
