-------------------------------------------------------------------------------
-- GravityUI - Migration: Mail
--
--   v1 profile  uiimprovements.mail { enabled, openAll, addressBook,
--               trackGold, contacts } -> modules.Mail + profile.mail
--   v1 global   mailAlts = { "Name|Realm|Faction|CLASS|level", ... }
--               -> global.mail.alts["Name-Realm"]
--   contacts of every v1 profile -> global.mail.contacts (account-wide in
--               v2, merged without duplicates)
--
-- v1 kept "recent recipients" in memory only (lost at logout) and never
-- used trackGold (the gold line was always printed) - the switch is still
-- taken over. The external suite has no mail module: no fromEUI.
-- replacesAddons stays empty: the mail module is part of GravityUI v1.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H

local MOD = "mail"

-- v1 defaults (core/defaults.lua)
local V1_DEF = { enabled = true, openAll = true, addressBook = true, trackGold = true }
local KNOWN = { enabled = true, openAll = true, addressBook = true, trackGold = true, contacts = true }

local function Trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function Str(v)
    return type(v) == "string" and v ~= "" and v or nil
end

-- tidy like the module does: "Name - Realm" -> "Name-Realm", capital first letter
local function CleanName(v)
    v = Str(v)
    if not v then return nil end
    local n = Trim(v):gsub("%s*%-%s*", "-")
    n = n:gsub("^%l", string.upper)
    if n == "" or n:find("^%-") or n:find("[,;]") then return nil end
    return n
end

local function Same(a, b)
    return a:lower():gsub("%s", "") == b:lower():gsub("%s", "")
end

local function Has(list, name)
    for _, e in ipairs(list) do
        if type(e) == "string" and Same(e, name) then return true end
    end
    return false
end

-------------------------------------------------------------------------------
-- Profile
-------------------------------------------------------------------------------
local function FromV1(v1, prof, ctx)
    local ui = type(v1.uiimprovements) == "table" and v1.uiimprovements or nil
    local raw = ui and type(ui.mail) == "table" and ui.mail or nil
    local a = H.V1(raw, V1_DEF)
    local out = H.Section(prof, MOD)

    H.Section(prof, "modules").Mail = a.enabled ~= false
    ctx:Mapped(MOD, "uiimprovements.mail.enabled" .. (raw and raw.enabled ~= nil and "" or " (v1 default)"), "modules.Mail")
    out.openAll = a.openAll ~= false
    out.addressBook = a.addressBook ~= false
    out.trackGold = a.trackGold ~= false
    ctx:Mapped(MOD, "openAll / addressBook / trackGold", "openAll / addressBook / trackGold")

    if raw and type(raw.contacts) == "table" and #raw.contacts > 0 then
        ctx:Mapped(MOD, "uiimprovements.mail.contacts",
            ("global.mail.contacts (account-wide, %d names, merged from every profile)"):format(#raw.contacts))
    end
    if raw then
        for k in pairs(raw) do
            if not KNOWN[k] then ctx:Unmapped(MOD, "uiimprovements.mail." .. tostring(k), "not used by v1's mail module") end
        end
    end
end

-------------------------------------------------------------------------------
-- Account-wide: contacts of every profile, recorded alts
-------------------------------------------------------------------------------
local function GlobalFromV1(_, g, ctx)
    local db = ctx.v1db
    if type(db) ~= "table" then return end
    local mail = H.Section(g, MOD)
    if type(mail.contacts) ~= "table" then mail.contacts = {} end
    if type(mail.alts) ~= "table" then mail.alts = {} end
    if type(mail.recent) ~= "table" then mail.recent = {} end
    if type(mail.expiry) ~= "table" then mail.expiry = {} end

    -- contacts (v1: per profile)
    local added, invalid = 0, 0
    local names = {}
    for name in pairs(type(db.profiles) == "table" and db.profiles or {}) do names[#names + 1] = name end
    table.sort(names)
    for _, pname in ipairs(names) do
        local p = db.profiles[pname]
        local ui = type(p) == "table" and type(p.uiimprovements) == "table" and p.uiimprovements or nil
        local list = ui and type(ui.mail) == "table" and ui.mail.contacts
        if type(list) == "table" then
            for _, v in ipairs(list) do
                local n = CleanName(v)
                if not n then
                    invalid = invalid + 1
                elseif not Has(mail.contacts, n) then
                    mail.contacts[#mail.contacts + 1] = n
                    added = added + 1
                end
            end
        end
    end
    if added > 0 then
        table.sort(mail.contacts, function(x, y) return x:lower() < y:lower() end)
    end
    ctx:Mapped(MOD, "profiles.*.uiimprovements.mail.contacts", ("global.mail.contacts (%d added)"):format(added))
    if invalid > 0 then ctx:Unmapped(MOD, "contacts", ("%d empty or invalid names"):format(invalid)) end

    -- recorded alts: "Name|Realm|Faction|CLASS|level"
    local src = ctx.v1Global and ctx.v1Global.mailAlts
    if type(src) == "table" then
        local n, kept, bad = 0, 0, 0
        for _, s in ipairs(src) do
            local name, realm, faction, class, level
            if type(s) == "string" then name, realm, faction, class, level = strsplit("|", s) end
            name, realm = Str(name), Str(realm)
            if not (name and realm) then
                bad = bad + 1
            else
                local key = name .. "-" .. realm
                if type(mail.alts[key]) == "table" then
                    kept = kept + 1         -- v2 recorded this character itself
                else
                    mail.alts[key] = {
                        name = name, realm = realm, faction = Str(faction), class = Str(class),
                        level = tonumber(level),
                    }
                    n = n + 1
                end
            end
        end
        ctx:Mapped(MOD, "global.mailAlts", ("global.mail.alts (%d characters)"):format(n))
        if kept > 0 then ctx:Mapped(MOD, "characters already recorded by GravityUI", ("%d kept"):format(kept)) end
        if bad > 0 then ctx:Unmapped(MOD, "mailAlts", ("%d records without name / realm"):format(bad)) end
    end
end

GUI:RegisterMigrator(MOD, {
    label = "Mail",
    order = 62,
    fromV1 = FromV1,
    globalFromV1 = GlobalFromV1,
    replacesAddons = {},
    available = function() return GUI.modules and GUI.modules.Mail ~= nil end,
})
