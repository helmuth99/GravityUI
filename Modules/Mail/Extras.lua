-------------------------------------------------------------------------------
-- GravityUI v2 - Mail: gold report & mail expiry warning
--
-- Gold: every gain of money while the mailbox is open is mail money (the
-- mailbox closes every other interaction). Printed when the mailbox closes,
-- unless Open All already reported all of it. Exposed for other modules:
--   MAIL:GetGoldStats() -> { visit, session, change, start, lastRun }
--   GUI messages "MAIL_GOLD_CHANGED" (visit, session), "MAIL_OPEN_ALL_DONE"
--
-- Expiry: while the mailbox is open the soonest expiry of a mail with gold
-- or items is stored per character (account-wide); at login every
-- character whose mail runs out within the set number of days is listed.
-------------------------------------------------------------------------------
local _, GUI = ...
local MAIL = GUI:GetModule("Mail")
if not MAIL then return end
local DB, G = MAIL.DB, MAIL.G

local function Money()
    local f = rawget(_G, "GetMoney")
    return f and tonumber(f()) or 0
end

local function Signed(copper)
    if copper > 0 then return "|cff40ff40+|r" .. MAIL.Money(copper) end
    if copper < 0 then return "|cffff6060-|r" .. MAIL.Money(-copper) end
    return MAIL.Money(0)
end

-------------------------------------------------------------------------------
-- Gold
-------------------------------------------------------------------------------
local gold = MAIL:Part("gold", {})
local goldOwner = {}
local session = { start = nil, mail = 0 }
local visit = { mail = 0, reported = 0, last = nil }

local function OnMoney()
    if not (MAIL:IsMailOpen() and visit.last) then return end
    local m = Money()
    local d = m - visit.last
    visit.last = m
    if d > 0 then
        visit.mail = visit.mail + d
        session.mail = session.mail + d
        GUI:Fire("MAIL_GOLD_CHANGED", visit.mail, session.mail)
    end
end

function gold:Update(active)
    MAIL.Events(goldOwner, active, OnMoney, "PLAYER_MONEY")
    if active and not session.start then session.start = Money() end
end

function gold:OnMailShow()
    visit.mail, visit.reported, visit.last = 0, 0, Money()
end

function gold:OnMailClosed()
    if MAIL:IsEnabled() and DB().trackGold and visit.mail > visit.reported then
        MAIL:Print(("Received %s from mail. Session: %s from mail, gold change %s."):format(
            MAIL.Money(visit.mail), MAIL.Money(session.mail), Signed(Money() - (session.start or Money()))))
    end
    visit.last = nil
end

-- Open All printed this amount already (no second report at close)
function MAIL:ReportGold(amount)
    visit.reported = visit.reported + (tonumber(amount) or 0)
end

function MAIL:GetGoldStats()
    return {
        visit = visit.mail, session = session.mail,
        change = session.start and (Money() - session.start) or 0, start = session.start,
        lastRun = MAIL.lastRun,
    }
end

-------------------------------------------------------------------------------
-- Expiry
-------------------------------------------------------------------------------
local expiry = MAIL:Part("expiry", {})
local expOwner = {}
local queued, checked = false, false

local function Record()
    queued = false
    if not (MAIL:IsEnabled() and MAIL:IsMailOpen()) then return end
    local n, total = GetInboxNumItems()
    n = tonumber(n) or 0
    total = math.max(tonumber(total) or n, n)
    local soon, count = nil, 0
    for i = 1, n do
        local _, _, _, _, money, _, daysLeft, itemCount = GetInboxHeaderInfo(i)
        daysLeft = tonumber(daysLeft)
        if daysLeft and ((tonumber(money) or 0) > 0 or (tonumber(itemCount) or 0) > 0) then
            count = count + 1
            if not soon or daysLeft < soon then soon = daysLeft end
        end
    end
    local key = MAIL.CharKey()
    local more = total - n
    if count == 0 and more == 0 then
        G().expiry[key] = nil
        return
    end
    local _, class = UnitClass("player")
    G().expiry[key] = {
        soon = soon and (MAIL.Time() + math.floor(soon * 86400)) or nil,
        n = count, more = more, at = MAIL.Time(), class = MAIL.Str(class),
    }
end

local function Queue()
    if queued then return end
    queued = true
    C_Timer.After(0.5, Record)
end

-- characters with mail that runs out within `days`: { key, rec, left }, soonest first
function MAIL:ExpiryList(days)
    local now = MAIL.Time()
    local limit = (tonumber(days) or tonumber(DB().expiryDays) or 3) * 86400
    local out = {}
    for key, e in pairs(G().expiry) do
        if type(e) == "table" and tonumber(e.soon) and e.soon - now < limit then
            out[#out + 1] = { key = key, rec = e, left = e.soon - now }
        end
    end
    table.sort(out, function(a, b) return a.left < b.left end)
    return out
end

function MAIL:ExpiryLine(e)
    local r = e.rec
    local when
    if e.left > 0 then
        when = ("first in %s"):format(MAIL.Duration(e.left))
    else
        when = ("may have run out (checked %s ago)"):format(MAIL.Duration(MAIL.Time() - (tonumber(r.at) or 0)))
    end
    return ("%s - %s with gold or items, %s"):format(MAIL.ClassText(e.key, r.class), MAIL.Plural(tonumber(r.n) or 0, "mail"), when)
end

function MAIL:CheckExpiry(manual)
    local days = tonumber(DB().expiryDays) or 3
    local list = self:ExpiryList(days)
    if #list == 0 then
        if manual then self:Print(("No stored mail runs out within %s."):format(MAIL.Plural(days, "day"))) end
        return
    end
    self:Print(("Mail running out within %s:"):format(MAIL.Plural(days, "day")))
    for _, e in ipairs(list) do
        DEFAULT_CHAT_FRAME:AddMessage("   " .. self:ExpiryLine(e))
    end
end

function expiry:Update(active)
    MAIL.Events(expOwner, active, Queue, "MAIL_INBOX_UPDATE")
    if active and DB().expiryWarn and not checked then
        checked = true
        C_Timer.After(12, function()
            if MAIL:IsEnabled() and DB().expiryWarn then MAIL:CheckExpiry(false) end
        end)
    end
end
