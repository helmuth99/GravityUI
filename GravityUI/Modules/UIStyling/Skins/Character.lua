-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Character Sheet
-- CharacterFrame (paper doll, reputation, currency) in the GravityUI look:
-- window box, tabs, close button, flat item slots (cropped icons, quality
-- border), stats pane (category headers, rows, secondary stat format),
-- equipment manager / titles panes, reputation and currency lists.
--
-- Slot overlays (shared with Skins\Inspect.lua through US.SlotOverlay):
-- item name, item level + upgrade track, enchant / missing enchant, gem
-- indicators, durability bar, item color backdrop.
--
-- Data sources (no scanning GameTooltip, no NotifyInspect):
--   item level   C_Item.GetCurrentItemLevel(ItemLocation) for the player,
--                item level line of C_TooltipInfo.GetInventoryItem, then
--                C_Item.GetDetailedItemLevelInfo(link)
--   track        C_TooltipInfo line "Upgrade Level: %s %d/%d"
--   enchant      C_TooltipInfo enchant line (line type / ENCHANTED_TOOLTIP_LINE)
--                + enchant id of the item link
--   gems         C_Item.GetItemNumSockets / C_Item.GetItemGemID (+ socket lines)
--   durability   GetInventoryItemDurability
-- Results are cached per item link (the link changes with every enchant,
-- gem or upgrade). Secret values are never compared, concatenated or used
-- as table keys - such slots simply show no overlay.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
local W = GUI.Widgets
if not US then return end

local U = GUI.Utils

local pcall, type, pairs, ipairs, tostring, tonumber, wipe = pcall, type, pairs, ipairs, tostring, tonumber, wipe
local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local issecretvalue = issecretvalue or function() return false end
local Usable = US.Usable
local NewTex = US.NewTex

-------------------------------------------------------------------------------
-- Small helpers
-------------------------------------------------------------------------------
local function PlainString(v)
    if type(v) ~= "string" or issecretvalue(v) then return nil end
    return v
end

local function PlainNumber(v)
    if type(v) ~= "number" or issecretvalue(v) then return nil end
    return v
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then return nil end
    return a, b, c, d
end

-- color table -> r, g, b, a (with fallbacks)
local function Color(c, r, g, b, a)
    if type(c) == "table" then
        return c[1] or r, c[2] or g, c[3] or b, c[4] or a or 1
    end
    return r, g, b, a or 1
end

-- Blizzard format string -> Lua pattern ("Upgrade Level: %s %d/%d")
local function FormatToPattern(fmt, anchorEnd)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local p = fmt:gsub("%%%d%$", "%%")                         -- positional (%1$s) -> %s
    p = p:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")            -- escape magic characters
    p = p:gsub("%%s", "(.-)")
    p = p:gsub("%%d", "(%%d+)")
    return "^" .. p .. (anchorEnd and "$" or "")
end

local function StripCodes(s)
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
    s = s:gsub("|A.-|a", ""):gsub("|T.-|t", ""):gsub("|n", " ")
    return s:match("^%s*(.-)%s*$") or s
end

local function SetFont(fs, size, outline)
    local p, s, f = US:FontPath(size, outline)
    if not pcall(fs.SetFont, fs, p, s, f) or not fs:GetFont() then
        pcall(fs.SetFont, fs, STANDARD_TEXT_FONT, s or size, f or "")
    end
    return s or size
end

-- panel scale (out of combat only, original scale restored)
local scaleOrig = U.WeakTable()
local function ApplyScale(skin, frame, want)
    if not Usable(frame) then return end
    local function Do()
        if not skin:IsActive() or not Usable(frame) then return end
        local cur = PlainNumber(frame:GetScale()) or 1
        if scaleOrig[frame] == nil then scaleOrig[frame] = cur end
        local w = U.Clamp(tonumber(want) or 1, 0.5, 1.5)
        if abs(cur - w) > 0.001 then frame:SetScale(w) end
    end
    if InCombatLockdown() then GUI:RunOOC(Do, "uistyling-scale-" .. skin.key) else Do() end
end

local function RestoreScale(skin, frame)
    if not Usable(frame) then return end
    local function Do()
        local orig = scaleOrig[frame]
        if orig == nil or skin:IsActive() then return end
        scaleOrig[frame] = nil
        if abs((PlainNumber(frame:GetScale()) or 1) - orig) > 0.001 then frame:SetScale(orig) end
    end
    if InCombatLockdown() then GUI:RunOOC(Do, "uistyling-scale-" .. skin.key) else Do() end
end

-- ScrollBox rows (the kit hooks once per skin + box)
local function Rows(skin, box, fn)
    skin:EachRow(box, fn)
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

-- Blizzard re-alphas the model backdrop (SetPaperDollBackground sets the dark
-- overlay to 0.3-0.8 on every model update): keep those faded
local function FadeGlobals(skin, names)
    for _, n in ipairs(names) do
        local r = _G[n]
        if type(r) == "table" and r.SetAlpha then skin:KeepFaded(r) end
    end
end

-------------------------------------------------------------------------------
-- Slot overlays (shared with Skins\Inspect.lua)
-------------------------------------------------------------------------------
local SO = {}
US.SlotOverlay = SO

local S_HEAD, S_SHOULDER, S_CHEST = INVSLOT_HEAD or 1, INVSLOT_SHOULDER or 3, INVSLOT_CHEST or 5
local S_LEGS, S_FEET = INVSLOT_LEGS or 7, INVSLOT_FEET or 8
local S_FINGER1, S_FINGER2 = INVSLOT_FINGER1 or 11, INVSLOT_FINGER2 or 12
local S_MAIN, S_OFF = INVSLOT_MAINHAND or 16, INVSLOT_OFFHAND or 17
local S_SHIRT, S_TABARD = INVSLOT_BODY or 4, INVSLOT_TABARD or 19

-- button name suffix, inventory slot, side of the column ("left" column:
-- text to the right; "right" column: text to the left; weapons below)
SO.SLOTS = {
    { "Head", S_HEAD, "left" },
    { "Neck", INVSLOT_NECK or 2, "left" },
    { "Shoulder", S_SHOULDER, "left" },
    { "Back", INVSLOT_BACK or 15, "left" },
    { "Chest", S_CHEST, "left" },
    { "Shirt", S_SHIRT, "left" },
    { "Tabard", S_TABARD, "left" },
    { "Wrist", INVSLOT_WRIST or 9, "left" },
    { "Hands", INVSLOT_HAND or 10, "right" },
    { "Waist", INVSLOT_WAIST or 6, "right" },
    { "Legs", S_LEGS, "right" },
    { "Feet", S_FEET, "right" },
    { "Finger0", S_FINGER1, "right" },
    { "Finger1", S_FINGER2, "right" },
    { "Trinket0", INVSLOT_TRINKET1 or 13, "right" },
    { "Trinket1", INVSLOT_TRINKET2 or 14, "right" },
    { "MainHand", S_MAIN, "mainhand" },
    { "SecondaryHand", S_OFF, "offhand" },
}

-- slots that take a permanent enchant (Midnight)
local ENCHANTABLE = {
    [S_HEAD] = true, [S_SHOULDER] = true, [S_CHEST] = true, [S_LEGS] = true, [S_FEET] = true,
    [S_FINGER1] = true, [S_FINGER2] = true, [S_MAIN] = true, [S_OFF] = true,
}
local NO_LEVEL = { [S_SHIRT] = true, [S_TABARD] = true }
local NOT_A_WEAPON = { INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }

local LT = (Enum and Enum.TooltipDataLineType) or {}
local LT_SOCKET = LT.GemSocket or 3
local LT_ENCHANT = LT.ItemEnchantmentPermanent

local P_ILVL = FormatToPattern(ITEM_LEVEL) or "^Item Level (%d+)"
local P_TRACK = FormatToPattern(ITEM_UPGRADE_FRAME_CURRENT_UPGRADE_FORMAT_STRING, true) or "^Upgrade Level: (.-) (%d+)/(%d+)$"
local P_ENCH = FormatToPattern(ENCHANTED_TOOLTIP_LINE, true) or "^Enchanted: (.-)$"

local function CleanEnchant(text)
    text = StripCodes(text)
    local m = text:match(P_ENCH)
    if m then text = m end
    text = text:gsub("^Enchant%s+[%w%s]-%s+%-%s+", "")
    text = text:match("^%s*(.-)%s*$") or text
    if text == "" then return nil end
    return text
end

-- one C_TooltipInfo read per item link: item level, upgrade track, enchant, sockets
local function ScanTooltip(unit, slot)
    local data = C_TooltipInfo and Call(C_TooltipInfo.GetInventoryItem, unit, slot)
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    local r = { sockets = 0 }
    for _, line in ipairs(data.lines) do
        if type(line) == "table" then
            local lt = PlainNumber(line.type)
            if lt and lt == LT_SOCKET then r.sockets = r.sockets + 1 end
            local raw = PlainString(line.leftText)
            if raw and raw ~= "" then
                local text = StripCodes(raw)
                if not r.ilvl then
                    local n = text:match(P_ILVL)
                    if n then r.ilvl = tonumber(n) end
                end
                if not r.track then
                    local t, c, m = text:match(P_TRACK)
                    if t and c and m then r.track, r.cur, r.max = t, c, m end
                end
                if not r.enchant and ((LT_ENCHANT and lt == LT_ENCHANT) or text:match(P_ENCH)) then
                    r.enchant = CleanEnchant(text)
                end
            end
        end
    end
    return r
end

local cache, cacheCount = {}, 0
local function Store(link, info)
    if cacheCount > 400 then wipe(cache) cacheCount = 0 end
    if not cache[link] then cacheCount = cacheCount + 1 end
    cache[link] = info
end

local function ItemCached(link)
    if not (Item and Item.CreateFromItemLink) then return true end
    local ok, item = pcall(Item.CreateFromItemLink, Item, link)
    if not ok or not item then return true end
    if item.IsItemEmpty and item:IsItemEmpty() then return true end
    return item:IsItemDataCached() and true or false
end

-- info for an equipped item (cached per link); returns info, complete
local function ReadItem(unit, slot, link)
    local hit = cache[link]
    if hit then return hit, true end
    local scanned = ScanTooltip(unit, slot)
    local info = scanned or { sockets = 0 }
    local fromTooltip = info.ilvl ~= nil
    info.name = link:match("|h%[(.-)%]|h")
    if C_Item then
        local _, _, _, equipLoc = Call(C_Item.GetItemInfoInstant, link)
        info.equipLoc = PlainString(equipLoc)
    end
    local ench = tonumber(link:match("item:%-?%d+:(%-?%d+)") or "")
    info.enchanted = (ench and ench ~= 0) or info.enchant ~= nil
    -- gems: filled sockets by id, total from the socket count / socket lines
    info.gems = {}
    local filled = 0
    if C_Item then
        for i = 1, 4 do
            local id = PlainNumber(Call(C_Item.GetItemGemID, link, i))
            if id and id > 0 then info.gems[i] = id filled = i end
        end
        local n = PlainNumber(Call(C_Item.GetItemNumSockets, link)) or 0
        info.sockets = max(info.sockets or 0, n)
    end
    info.sockets = min(max(info.sockets or 0, filled), 4)
    if not info.ilvl and C_Item then
        info.ilvl = PlainNumber(Call(C_Item.GetDetailedItemLevelInfo, link))
    end
    -- no tooltip data yet: not cached, read again on the next slot update
    local complete = scanned ~= nil and (fromTooltip or ItemCached(link))
    if complete and info.enchanted and not info.enchant and not ItemCached(link) then complete = false end
    if complete then Store(link, info) end
    return info, complete
end

local function PlayerItemLevel(slot)
    if not (ItemLocation and C_Item and C_Item.GetCurrentItemLevel) then return nil end
    local ok, loc = pcall(ItemLocation.CreateFromEquipmentSlot, ItemLocation, slot)
    if not ok or not loc then return nil end
    if C_Item.DoesItemExist and not Call(C_Item.DoesItemExist, loc) then return nil end
    return PlainNumber(Call(C_Item.GetCurrentItemLevel, loc))
end

-- item data not loaded yet: refresh the slot once it is
local pendingLoad = {}
local function RequestLoad(link, fn)
    if pendingLoad[link] or not (Item and Item.CreateFromItemLink) then return end
    local ok, item = pcall(Item.CreateFromItemLink, Item, link)
    if not ok or not item or (item.IsItemEmpty and item:IsItemEmpty()) or item:IsItemDataCached() then return end
    pendingLoad[link] = true
    item:ContinueOnItemLoad(function()
        pendingLoad[link] = nil
        pcall(fn)
    end)
end

-------------------------------------------------------------------------------
-- Overlay frames (own frames on the slot buttons, never Lua fields on them)
-------------------------------------------------------------------------------
local overlays = U.WeakTable()     -- slot button -> overlay
local gemInfo = U.WeakTable()      -- own gem frame -> { id = gemID }
local GEM = 10

local function GemEnter(f)
    local g = gemInfo[f]
    if not g then return end
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, f) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(f, "ANCHOR_RIGHT")
    if g.id then
        GameTooltip:SetItemByID(g.id)
    else
        GameTooltip:SetText(EMPTY_SOCKET_PRISMATIC or "Empty Socket")
    end
    if g.slot then GameTooltip:AddLine("Click: open the socket window", 0.6, 0.6, 0.6) end
    GameTooltip:Show()
end
local function GemLeave() GameTooltip:Hide() end

-- own gem frame clicked: Blizzard's socket window for that slot (player
-- only, out of combat; SocketInventoryItem is the same call Blizzard's
-- shift + right click on a slot uses)
local function GemClick(f, button)
    local g = gemInfo[f]
    if not (g and g.slot) or button ~= "LeftButton" or InCombatLockdown() then return end
    if type(SocketInventoryItem) == "function" then pcall(SocketInventoryItem, g.slot) end
end

local function NewGem(o)
    local f = CreateFrame("Frame", nil, o.frame)
    US.own[f] = true
    f:SetSize(GEM, GEM)
    f:SetFrameLevel(o.frame:GetFrameLevel() + 2)
    f:EnableMouse(true)
    local bg = NewTex(f, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetVertexColor(0, 0, 0, 1)
    local icon = f:CreateTexture(nil, "ARTWORK")
    US.own[icon] = true
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    f:SetScript("OnEnter", GemEnter)
    f:SetScript("OnLeave", GemLeave)
    f:SetScript("OnMouseUp", GemClick)
    gemInfo[f] = { icon = icon }
    return f
end

local function GetOverlay(btn, side, owner)
    local o = overlays[btn]
    if o then return o end
    local f = CreateFrame("Frame", nil, btn)
    US.own[f] = true
    f:SetAllPoints(btn)
    f:SetFrameLevel(btn:GetFrameLevel() + 3)
    f:EnableMouse(false)
    o = { frame = f, side = side, owner = owner, gems = {}, state = {} }
    o.backdrop = NewTex(f, "BACKGROUND", -2)
    o.name = f:CreateFontString(nil, "OVERLAY")
    o.level = f:CreateFontString(nil, "OVERLAY")
    o.enchant = f:CreateFontString(nil, "OVERLAY")
    o.texts = { o.name, o.level, o.enchant }
    o.duraBg = NewTex(f, "OVERLAY", 5)
    o.dura = NewTex(f, "OVERLAY", 6)
    overlays[btn] = o
    return o
end

-- text to the right of the slot (left column, off hand) or to the left.
-- WoW Forever adds "ranged" (text to the right, past cfg.rangedGap),
-- "above" / "below" (lines stacked above / below the slot, centered)
local function TextRight(side) return side == "left" or side == "offhand" or side == "ranged" end
local function IsWeapon(side)
    return side == "mainhand" or side == "offhand" or side == "ranged" or side == "above" or side == "below"
end

local function Layout(o, btn, cfg)
    local size = SetFont(o.name, cfg.size, "OUTLINE")
    SetFont(o.level, cfg.size, "OUTLINE")
    SetFont(o.enchant, cfg.size, "OUTLINE")
    local right = TextRight(o.side)
    local above = o.side == "above"
    local below = o.side == "below"
    local width = IsWeapon(o.side) and (cfg.weaponTextWidth or 76) or (cfg.textWidth or 110)
    if cfg.widthBySide and cfg.widthBySide[o.side] then width = cfg.widthBySide[o.side] end
    o.lineH = (size or cfg.size) + 2
    o.gap = (cfg.showGems and not IsWeapon(o.side)) and 11 or 4
    if o.side == "ranged" then o.gap = cfg.rangedGap or 4 end
    for _, fs in ipairs(o.texts) do
        fs:SetWordWrap(false)
        fs:SetShadowOffset(1, -1)
        fs:SetShadowColor(0, 0, 0, 0.9)
        fs:SetWidth(width)
        fs:SetJustifyH((above or below) and "CENTER" or (right and "LEFT" or "RIGHT"))
    end
    -- backdrop behind the texts
    local bd = o.backdrop
    bd:ClearAllPoints()
    bd:SetWidth(width + o.gap + 4)
    if above then
        -- height follows the stacked lines (Stack)
        bd:SetWidth(width + 4)
        bd:SetPoint("BOTTOM", btn, "TOP", 0, 0)
        bd:SetHeight(o.gap)
    elseif below then
        bd:SetWidth(width + 4)
        bd:SetPoint("TOP", btn, "BOTTOM", 0, 0)
        bd:SetHeight(o.gap)
    elseif o.side == "ranged" then
        -- starts past the gap (the ammo slot sits there)
        local off = max(0, o.gap - 4)
        bd:SetWidth(width + 8)
        bd:SetPoint("TOPLEFT", btn, "TOPRIGHT", off, 0)
        bd:SetPoint("BOTTOMLEFT", btn, "BOTTOMRIGHT", off, 0)
    elseif right then
        bd:SetPoint("TOPLEFT", btn, "TOPRIGHT", 0, 0)
        bd:SetPoint("BOTTOMLEFT", btn, "BOTTOMRIGHT", 0, 0)
    else
        bd:SetPoint("TOPRIGHT", btn, "TOPLEFT", 0, 0)
        bd:SetPoint("BOTTOMRIGHT", btn, "BOTTOMLEFT", 0, 0)
    end
    -- durability bar on the outer edge of the icon
    local outerLeft = o.side == "left" or o.side == "mainhand"
    local pt = outerLeft and "LEFT" or "RIGHT"
    local x = outerLeft and 1 or -1
    o.duraBg:ClearAllPoints()
    o.duraBg:SetPoint("TOP" .. pt, btn, "TOP" .. pt, x, -1)
    o.duraBg:SetPoint("BOTTOM" .. pt, btn, "BOTTOM" .. pt, x, 1)
    o.duraBg:SetWidth(2)
    o.duraBg:SetVertexColor(0, 0, 0, 0.6)
    o.dura:ClearAllPoints()
    o.dura:SetPoint("BOTTOM" .. pt, btn, "BOTTOM" .. pt, x, 1)
    o.dura:SetWidth(2)
end

-- stack the visible text lines, vertically centered on the slot
local function Stack(o, btn)
    local vis = {}
    for _, fs in ipairs(o.texts) do if fs:IsShown() then vis[#vis + 1] = fs end end
    local lh = o.lineH or 12
    if o.side == "above" then
        -- bottom line right above the slot, the others upwards
        local n = #vis
        for i, fs in ipairs(vis) do
            fs:ClearAllPoints()
            fs:SetPoint("BOTTOM", btn, "TOP", 0, o.gap + (n - i) * lh)
        end
        o.backdrop:SetHeight(max(1, n * lh + o.gap))
        return
    end
    if o.side == "below" then
        -- first line right below the slot, the others downwards
        for i, fs in ipairs(vis) do
            fs:ClearAllPoints()
            fs:SetPoint("TOP", btn, "BOTTOM", 0, -(o.gap + (i - 1) * lh))
        end
        o.backdrop:SetHeight(max(1, #vis * lh + o.gap))
        return
    end
    local h = PlainNumber(btn:GetHeight()) or 37
    local top = max(0, (h - (#vis * lh - 2)) / 2)
    local right = TextRight(o.side)
    for i, fs in ipairs(vis) do
        fs:ClearAllPoints()
        if right then
            fs:SetPoint("TOPLEFT", btn, "TOPRIGHT", o.gap, -(top + (i - 1) * lh))
        else
            fs:SetPoint("TOPRIGHT", btn, "TOPLEFT", -o.gap, -(top + (i - 1) * lh))
        end
    end
end

local function UpdateDurability(o, btn, slot, cfg, unit)
    if not (cfg.showDurability and unit == "player") then
        o.duraBg:Hide() o.dura:Hide()
        return
    end
    local cur, mx = Call(GetInventoryItemDurability, slot)
    cur, mx = PlainNumber(cur), PlainNumber(mx)
    if not (cur and mx and mx > 0) then
        o.duraBg:Hide() o.dura:Hide()
        return
    end
    local pct = max(0, min(1, cur / mx))
    local h = PlainNumber(btn:GetHeight()) or 37
    o.dura:SetHeight(max(1, (h - 2) * pct))
    if pct > 0.5 then
        o.dura:SetVertexColor(0.2, 0.8, 0.2, 1)
    elseif pct > 0.25 then
        o.dura:SetVertexColor(0.85, 0.8, 0.2, 1)
    else
        o.dura:SetVertexColor(0.85, 0.2, 0.2, 1)
    end
    o.duraBg:Show() o.dura:Show()
end

local function SetGemIcon(g, id)
    local icon = gemInfo[g].icon
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetVertexColor(1, 1, 1, 1)
    local tex = C_Item and PlainNumber(Call(C_Item.GetItemIconByID, id))
    if tex then
        icon:SetTexture(tex)
    else
        icon:SetColorTexture(0.5, 0.5, 0.5, 1)
        if Item and Item.CreateFromItemID then
            local ok, item = pcall(Item.CreateFromItemID, Item, id)
            if ok and item then
                item:ContinueOnItemLoad(function()
                    local t = PlainNumber(Call(C_Item.GetItemIconByID, id))
                    if t and gemInfo[g] and gemInfo[g].id == id then icon:SetTexture(t) end
                end)
            end
        end
    end
end

local function UpdateGems(o, btn, info, cfg, unit, slot)
    local n = 0
    local blizzard = btn.SocketDisplay
    if cfg.showGems and not (Usable(blizzard) and blizzard:IsShown()) then
        n = min(info.sockets or 0, IsWeapon(o.side) and 4 or 3)
    end
    local h = PlainNumber(btn:GetHeight()) or 37
    local colTop = max(0, (h - (n * (GEM + 1) - 1)) / 2)
    for i = 1, n do
        local g = o.gems[i]
        if not g then
            g = NewGem(o)
            o.gems[i] = g
        end
        g:ClearAllPoints()
        if o.side == "above" then
            -- the texts are above: gems in a row on the lower edge
            local rowW = n * (GEM + 1) - 1
            g:SetPoint("TOPLEFT", btn, "BOTTOM", -rowW / 2 + (i - 1) * (GEM + 1), 3)
        elseif IsWeapon(o.side) then
            local rowW = n * (GEM + 1) - 1
            g:SetPoint("BOTTOMLEFT", btn, "TOP", -rowW / 2 + (i - 1) * (GEM + 1), -3)
        elseif o.side == "left" then
            g:SetPoint("TOPLEFT", btn, "TOPRIGHT", -2, -(colTop + (i - 1) * (GEM + 1)))
        else
            g:SetPoint("TOPRIGHT", btn, "TOPLEFT", 2, -(colTop + (i - 1) * (GEM + 1)))
        end
        local id = info.gems and info.gems[i]
        local gi = gemInfo[g]
        gi.id = id
        gi.slot = (cfg.gemClick and unit == "player") and slot or nil
        if id then
            SetGemIcon(g, id)
        else
            gi.icon:SetTexCoord(0, 1, 0, 1)
            if not pcall(gi.icon.SetAtlas, gi.icon, "character-emptysocket") then
                gi.icon:SetColorTexture(0.2, 0.2, 0.2, 1)
            end
            gi.icon:SetVertexColor(1, 1, 1, 1)
        end
        g:Show()
    end
    for i = n + 1, #o.gems do o.gems[i]:Hide() end
end

-- cfg.enchantable / cfg.offhandBlock: client specific lists (WoW Forever)
local function Enchantable(slot, info, cfg)
    local list = cfg.enchantable or ENCHANTABLE
    if not list[slot] then return false end
    local block = cfg.offhandBlock or NOT_A_WEAPON
    if slot == S_OFF and (not info.equipLoc or block[info.equipLoc]) then return false end
    return true
end

local function MissingCounts(unit)
    local lvl = PlainNumber(Call(UnitLevel, unit))
    local cap = GetMaxLevelForPlayerExpansion and PlainNumber(Call(GetMaxLevelForPlayerExpansion))
    if not cap then
        -- clients without the expansion call (WoW Forever)
        cap = (GetMaxPlayerLevel and PlainNumber(Call(GetMaxPlayerLevel))) or PlainNumber(MAX_PLAYER_LEVEL)
    end
    if not (lvl and cap) then return true end
    return lvl >= cap
end

local function EnchantColor(cfg, unit)
    if cfg.enchantClass then
        local _, cls = Call(UnitClass, unit)
        cls = PlainString(cls)
        if cls then
            local r, g, b = U.ClassColor(cls)
            if r then return r, g, b end
        end
    end
    return cfg.enchantColor[1], cfg.enchantColor[2], cfg.enchantColor[3]
end

local function HideContent(o)
    for _, fs in ipairs(o.texts) do fs:Hide() end
    o.backdrop:Hide()
    o.duraBg:Hide() o.dura:Hide()
    for _, g in ipairs(o.gems) do g:Hide() end
end

-- overlay of one slot button. cfg = SO.Config(...); cfg.onPending(btn)
-- is called when item data that was missing has loaded.
function SO.Update(btn, unit, slot, side, cfg)
    if not (Usable(btn) and cfg and unit and slot) then return end
    local o = GetOverlay(btn, side, cfg.owner)
    o.owner = cfg.owner
    if o.side ~= side then
        -- the layout moved the text to another side (WoW Forever wide layout)
        o.side = side
        o.cfg = nil
        o.state.complete = nil
    end
    o.frame:Show()
    local st = o.state
    local link = PlainString(Call(GetInventoryItemLink, unit, slot))
    if link and st.link == link and st.cfg == cfg and st.unit == unit and st.complete then
        UpdateDurability(o, btn, slot, cfg, unit)
        return
    end
    if o.cfg ~= cfg then
        Layout(o, btn, cfg)
        o.cfg = cfg
    end
    if not link then
        HideContent(o)
        st.link, st.cfg, st.unit, st.complete = nil, nil, nil, nil
        return
    end
    local info, complete = ReadItem(unit, slot, link)
    local right = TextRight(side)

    local q = PlainNumber(Call(GetInventoryItemQuality, unit, slot))
    local qr, qg, qb = 1, 1, 1
    if q and C_Item and C_Item.GetItemQualityColor then
        local r, g, b = Call(C_Item.GetItemQualityColor, q)
        if r then qr, qg, qb = r, g, b end
    end

    -- line 1: item name
    if cfg.showItemName and info.name and info.name ~= "" then
        o.name:SetText(info.name)
        o.name:SetTextColor(qr, qg, qb, 1)
        o.name:Show()
    else
        o.name:Hide()
    end

    -- line 2: item level + upgrade track
    local ilvl = info.ilvl
    if unit == "player" then ilvl = PlayerItemLevel(slot) or ilvl end
    if cfg.showItemLevel and ilvl and ilvl > 1 and not NO_LEVEL[slot] then
        local txt = tostring(floor(ilvl + 0.5))
        if info.track then
            local tr = ("|cff%s(%s %s/%s)|r"):format(cfg.trackHex, info.track, info.cur, info.max)
            txt = right and (txt .. " " .. tr) or (tr .. " " .. txt)
        end
        o.level:SetText(txt)
        o.level:SetTextColor(1, 1, 1, 1)
        o.level:Show()
    else
        o.level:Hide()
    end

    -- line 3: enchant / missing enchant
    o.enchant:Hide()
    if cfg.showEnchants and Enchantable(slot, info, cfg) then
        if info.enchant or info.enchanted then
            o.enchant:SetText(info.enchant or (ENCHANTS or "Enchanted"))
            o.enchant:SetTextColor(EnchantColor(cfg, unit))
            o.enchant:Show()
        elseif MissingCounts(unit) then
            o.enchant:SetText("No Enchant")
            local c = cfg.noEnchantColor
            o.enchant:SetTextColor(c[1], c[2], c[3], 1)
            o.enchant:Show()
        end
    end
    Stack(o, btn)

    UpdateGems(o, btn, info, cfg, unit, slot)
    o.sockets = info.sockets or 0
    o.hasUse = nil
    if unit == "player" and C_Item and C_Item.GetItemSpell then
        o.hasUse = PlainString((Call(C_Item.GetItemSpell, link))) and true or nil
    end

    -- item color backdrop
    if cfg.showBackdrops then
        local r, g, b, a
        if cfg.backdropFixed then
            r, g, b, a = cfg.backdropColor[1], cfg.backdropColor[2], cfg.backdropColor[3], cfg.backdropColor[4]
        elseif q and q >= 2 then
            r, g, b, a = qr * 0.4, qg * 0.4, qb * 0.4, 0.7
        else
            r, g, b, a = 0, 0, 0, 0.4
        end
        local solid, clear = CreateColor(r, g, b, a), CreateColor(r, g, b, 0)
        if side == "above" then
            o.backdrop:SetGradient("VERTICAL", solid, clear)
        elseif side == "below" then
            o.backdrop:SetGradient("VERTICAL", clear, solid)
        elseif right then
            o.backdrop:SetGradient("HORIZONTAL", solid, clear)
        else
            o.backdrop:SetGradient("HORIZONTAL", clear, solid)
        end
        o.backdrop:Show()
    else
        o.backdrop:Hide()
    end

    UpdateDurability(o, btn, slot, cfg, unit)

    st.link, st.cfg, st.unit, st.complete = link, cfg, unit, complete
    if not complete and cfg.onPending then
        local fn = cfg.onPending
        RequestLoad(link, function() fn(btn) end)
    end
end

function SO.UpdateDurability(btn, slot, cfg)
    local o = overlays[btn]
    if o and o.frame:IsShown() and cfg then UpdateDurability(o, btn, slot, cfg, "player") end
end

-- sockets of the item shown in a slot (0 = none), on-use item flag
function SO.Sockets(btn)
    local o = overlays[btn]
    if not (o and o.state.link) then return 0 end
    return o.sockets or 0, o.hasUse
end

function SO.HideAll(owner)
    for _, o in pairs(overlays) do
        if o.owner == owner then
            o.frame:Hide()
            o.state.link, o.state.cfg, o.state.complete = nil, nil, nil
        end
    end
end

-- settings snapshot for the overlays (rebuilt on every apply)
function SO.Config(db, owner)
    local tr, tg, tb = Color(db.upgradeTrackColor, 0.98, 0.6, 0.35)
    local er, eg, eb = Color(db.enchantTextColor, 0, 0.573, 0.988)
    local nr, ng, nb = Color(db.noEnchantTextColor, 0.5, 0.5, 0.5)
    local br, bg, bb, ba = Color(db.backdropColor, 0, 0, 0, 0.4)
    return {
        owner = owner,
        size = U.Clamp(tonumber(db.slotTextSize) or 10, 6, 24),
        showItemName = db.showItemName ~= false,
        showItemLevel = db.showItemLevel ~= false,
        showEnchants = db.showEnchants ~= false,
        showGems = db.showGems ~= false,
        showDurability = db.showDurability and true or false,
        showBackdrops = db.showBackdrops ~= false,
        backdropFixed = db.backdropFixedColor and true or false,
        backdropColor = { br, bg, bb, ba },
        enchantClass = db.enchantClassColor and true or false,
        enchantColor = { er, eg, eb },
        noEnchantColor = { nr, ng, nb },
        trackHex = U.ToHex(tr, tg, tb),
        gemClick = db.gemClick ~= false,
    }
end

-------------------------------------------------------------------------------
-- Window title with the unit's name (shared with Skins\Inspect.lua and
-- Skins\CharacterForever.lua through US.NameTitle):
--   * class color (GUI.Colors:UnitClassRGB - custom class colors included),
--     fallback: the window's title / theme text color
--   * own size (skin setting titleSize)
--   * realm suffix ("-Mal'Ganis") in the dim text color: only when the
--     title ends with the unit's plain realm name (UnitFullName); secret or
--     unknown texts stay as Blizzard set them
-- Blizzard sets the title again on updates (SetTitle / SetTitleColor):
-- post-hooks on the title font string re-apply it. Settings per skin:
-- titleClassColor (default on), titleSize.
-------------------------------------------------------------------------------
local NT = {}
US.NameTitle = NT
NT.DEFAULT_SIZE = 13

local ntState = U.WeakTable()   -- title font string -> { skin, unit (token or function) }
local ntOrig = U.WeakTable()    -- title font string -> Blizzard's text (before the realm recolor)
local ntHooked = U.WeakTable()

local function TitleUnit(st)
    local unit = st.unit
    if type(unit) == "function" then
        local ok, u = pcall(unit)
        unit = ok and u or nil
    end
    if type(unit) ~= "string" or issecretvalue(unit) or unit == "" then return nil end
    return unit
end

local function UnitRealm(unit)
    local _, realm = Call(UnitFullName, unit)
    realm = PlainString(realm)
    if realm and realm ~= "" then return realm end
    return nil
end

local function TitleBody(fs, st)
    local skin = st.skin
    local db = skin:DB()
    local unit = TitleUnit(st)
    local size = U.Clamp(tonumber(db.titleSize) or NT.DEFAULT_SIZE, 8, 24)
    local r, g, b
    if db.titleClassColor ~= false and unit and GUI.Colors and GUI.Colors.UnitClassRGB then
        local ok, cr, cg, cb = pcall(GUI.Colors.UnitClassRGB, GUI.Colors, unit)
        if ok and PlainNumber(cr) and PlainNumber(cg) and PlainNumber(cb) then r, g, b = cr, cg, cb end
    end
    if r then
        skin:Text(fs, { size = size, color = { r, g, b } })
    else
        -- window text color override, else the theme text color (white) -
        -- also resets a class color set before (e.g. after a tab switch)
        local tr, tg, tb = GUI.Theme:Color("text")
        skin:Title(fs, { size = size, color = tr and { tr, tg, tb } or nil })
    end
    -- realm suffix dimmed (plain strings only)
    local text = PlainString(fs:GetText())
    local realm = unit and UnitRealm(unit)
    if text and realm and not text:find("|c", 1, true) then
        local suffix = "-" .. realm
        if #text > #suffix and text:sub(-#suffix) == suffix then
            local dr, dg, db2 = GUI.Theme:Color("textDim")
            ntOrig[fs] = text
            fs:SetText(text:sub(1, #text - #suffix) .. ("|cff%s%s|r"):format(U.ToHex(dr, dg, db2), suffix))
        end
    end
end

local function ApplyTitle(fs)
    local st = ntState[fs]
    if not st or st.busy then return end
    local skin = st.skin
    if not (skin and skin:IsActive()) then return end
    st.busy = true            -- own SetText / SetTextColor calls re-enter the hooks
    local ok, err = pcall(TitleBody, fs, st)
    st.busy = false
    if not ok then US.Report(err) end
end

-- skin: the window skin; fs: the title font string; unit: token or function
-- returning one (nil: no class color)
function NT.Attach(skin, fs, unit)
    if not (skin and Usable(fs)) then return end
    local st = ntState[fs]
    if not st then
        st = {}
        ntState[fs] = st
    end
    st.skin, st.unit = skin, unit
    if not ntHooked[fs] then
        ntHooked[fs] = true
        hooksecurefunc(fs, "SetText", function(f)
            local s = ntState[f]
            if s and not s.busy then ntOrig[f] = nil end      -- Blizzard set a new text
            ApplyTitle(f)
        end)
        hooksecurefunc(fs, "SetTextColor", ApplyTitle)
    end
    -- Off: Blizzard's text back (color and font go back through the kit);
    -- one undo step per activation (Forever attaches on every page switch)
    if not st.undo then
        st.undo = true
        skin:OnRestore(function()
            st.undo = nil
            local orig = ntOrig[fs]
            if orig and st.skin == skin then
                ntOrig[fs] = nil
                st.busy = true
                pcall(fs.SetText, fs, orig)
                st.busy = false
            end
        end)
    end
    ApplyTitle(fs)
end

-- options rows (same keys in every skin that uses NT)
function NT.Options(S, ref, H)
    S:Toggle("Name in class color", H.Get(ref, "titleClassColor"), H.Set(ref, "titleClassColor"),
        "Name in the title in the class color (custom class colors included), the realm dimmed.")
    S:Slider("Title font size", 8, 24, 1, H.Get(ref, "titleSize"), H.Set(ref, "titleSize"),
        "Font size of the name in the title.")
end

-------------------------------------------------------------------------------
-- Character skin
-------------------------------------------------------------------------------
local SKIN                      -- the registered skin object
local cfg                       -- overlay settings snapshot
local LAY                       -- wide layout instance (own sheet), see "Wide layout"
local stats                     -- own stats panel (wide layout)
local slotOf = U.WeakTable()    -- slot button -> { id, side }
local catLines = U.WeakTable()  -- stat category frame -> underline texture
local sideLines = U.WeakTable() -- sidebar tab -> selected underline

local function SlotUpdate(btn)
    local s = slotOf[btn]
    if not (s and cfg) then return end
    SO.Update(btn, "player", s.id, s.side, cfg)
end

local function OnPending(btn)
    if SKIN and SKIN:IsActive() and Usable(btn) and btn:IsVisible() then SlotUpdate(btn) end
end

local function RefreshSlots()
    for btn in pairs(slotOf) do
        if Usable(btn) and btn:IsVisible() then SlotUpdate(btn) end
    end
end

local function RefreshDurability()
    if not (SKIN and SKIN:IsActive() and cfg) then return end
    for btn, s in pairs(slotOf) do
        if Usable(btn) and btn:IsVisible() then SO.UpdateDurability(btn, s.id, cfg) end
    end
end

-- stats pane --------------------------------------------------------------
local function HeaderColor(db)
    if db.headerClassColor then
        local _, cls = Call(UnitClass, "player")
        cls = PlainString(cls)
        if cls then
            local r, g, b = U.ClassColor(cls)
            if r then return r, g, b end
        end
    end
    local r, g, b = Color(db.headerColor, 0, 0.573, 0.988)
    return r, g, b
end

-- stat tooltips off: fade the tooltip instead of hiding it (Hide from addon
-- code would run GameTooltip's OnHide tainted); alpha back on its next hide
local gated, gateHooked = false, false
local function TooltipGate(frame)
    if not (SKIN and SKIN:DB().showTooltips == false and GameTooltip:IsOwned(frame)) then return end
    if not gateHooked then
        gateHooked = true
        GameTooltip:HookScript("OnHide", function(tt)
            if gated then
                gated = false
                tt:SetAlpha(1)
            end
        end)
    end
    gated = true
    GameTooltip:SetAlpha(0)
end

local function StyleCategory(cat)
    if not Usable(cat) then return end
    local skin, db = SKIN, SKIN:DB()
    if cat.Background then skin:Fade(cat.Background) end
    local r, g, b = HeaderColor(db)
    if cat.Title then skin:Text(cat.Title, { size = U.Clamp(tonumber(db.headerTextSize) or 12, 6, 24), color = { r, g, b } }) end
    local line = catLines[cat]
    if not line then
        line = NewTex(cat, "ARTWORK")
        catLines[cat] = line
    end
    skin:Own(line)
    line:ClearAllPoints()
    line:SetPoint("BOTTOMLEFT", cat, "BOTTOMLEFT", 12, 6)
    line:SetPoint("BOTTOMRIGHT", cat, "BOTTOMRIGHT", -12, 6)
    line:SetHeight(GUI:Pixel(cat))
    line:SetVertexColor(r, g, b, 0.4)
    line:Show()
end

local function StyleStatRow(row)
    if not Usable(row) then return end
    local skin, db = SKIN, SKIN:DB()
    local size = U.Clamp(tonumber(db.statsTextSize) or 11, 6, 24)
    if row.Background then skin:Fade(row.Background) end
    if row.Label then
        local r, g, b = Color(db.statsTextColor, 0.953, 0.957, 0.965)
        skin:Text(row.Label, { size = size, color = { r, g, b } })
    end
    if row.Value then skin:Text(row.Value, { size = size }) end
    skin:HookScript(row, "OnEnter", TooltipGate)
end

-- rows of the ScrollBox variant of the stats pane (headers + stats)
local function StyleStatElement(row)
    if row.Title and not row.Value then StyleCategory(row) else StyleStatRow(row) end
end

local function StyleStats()
    if not (SKIN and SKIN:IsActive()) then return end
    local skin = SKIN
    local pane = _G.CharacterStatsPane
    if Usable(pane) then
        if pane.ClassBackground then skin:Fade(pane.ClassBackground) end
        StyleCategory(pane.ItemLevelCategory)
        StyleCategory(pane.AttributesCategory)
        StyleCategory(pane.EnhancementsCategory)
        local ilf = pane.ItemLevelFrame
        if Usable(ilf) then
            if ilf.Background then skin:Fade(ilf.Background) end
            if ilf.Value then skin:Text(ilf.Value) end
            skin:HookScript(ilf, "OnEnter", TooltipGate)
        end
        local pool = pane.statsFramePool
        if pool and type(pool.EnumerateActive) == "function" then
            pcall(function()
                for row in pool:EnumerateActive() do StyleStatRow(row) end
            end)
        end
    end
    for _, name in ipairs({ "CharacterStatsPaneScrollBox", "CharacterStatsPanePetScrollBox" }) do
        local sb = _G[name]
        if Usable(sb) then
            if sb.ScrollBar then skin:ScrollBar(sb.ScrollBar) end
            Rows(skin, sb.ScrollBox, StyleStatElement)
        end
    end
end

-- secondary stats: percent / rating / both (hook, Blizzard keeps the call)
local RATINGS
local function Ratings()
    if RATINGS then return RATINGS end
    RATINGS = {}
    local function Add(label, ...)
        if type(label) == "string" then RATINGS[label] = { ... } end
    end
    Add(STAT_CRITICAL_STRIKE, CR_CRIT_MELEE, CR_CRIT_RANGED, CR_CRIT_SPELL)
    Add(STAT_HASTE, CR_HASTE_MELEE)
    Add(STAT_MASTERY, CR_MASTERY)
    Add(STAT_VERSATILITY, CR_VERSATILITY_DAMAGE_DONE)
    Add(STAT_SPEED, CR_SPEED)
    Add(STAT_LIFESTEAL, CR_LIFESTEAL)
    Add(STAT_AVOIDANCE, CR_AVOIDANCE)
    return RATINGS
end

local function BreakUp(n)
    n = floor(n + 0.5)
    if BreakUpLargeNumbers then
        local s = Call(BreakUpLargeNumbers, n)
        if s then return s end
    end
    return tostring(n)
end

local function FormatStat(statFrame, label, _, _, numericValue)
    if not SKIN then return end
    if type(label) ~= "string" or issecretvalue(label) then return end
    local fmt = SKIN:DB().secondaryStatFormat
    if fmt ~= "percent" and fmt ~= "rating" and fmt ~= "both" then return end
    local ids = Ratings()[label]
    local pct = PlainNumber(numericValue)
    if not (ids and pct) then return end
    local value = type(statFrame) == "table" and statFrame.Value
    if not Usable(value) then return end
    local rating = 0
    for _, id in ipairs(ids) do
        local r = PlainNumber(Call(GetCombatRating, id))
        if r and r > rating then rating = r end
    end
    local text
    if fmt == "percent" then
        text = ("%.2f%%"):format(pct)
    elseif fmt == "rating" then
        text = BreakUp(rating)
    else
        text = ("%s (%.1f%%)"):format(BreakUp(rating), pct)
    end
    value:SetText(text)
end

-- sidebar tabs (stats / titles / equipment manager) ---------------------------
local function UpdateSidebar()
    if not (SKIN and SKIN:IsActive()) then return end
    local ab = US:DB().accentBar
    local r, g, b = US.ColorMode(ab.color, ab.custom)
    for i = 1, 3 do
        local tab = _G["PaperDollSidebarTab" .. i]
        local line = tab and sideLines[tab]
        if line then
            local frame = GetPaperDollSideBarFrame and Call(GetPaperDollSideBarFrame, i)
            local sel = Usable(frame) and frame:IsShown()
            line:SetVertexColor(r, g, b, 1)
            line:SetHeight(GUI:Pixel(tab) * 2)
            line:SetShown(sel and true or false)
        end
    end
end

local function SkinSidebar(skin)
    local tabs = _G.PaperDollSidebarTabs
    if Usable(tabs) then FadeKeys(skin, tabs, { "DecorLeft", "DecorRight" }) end
    for i = 1, 3 do
        local tab = _G["PaperDollSidebarTab" .. i]
        if Usable(tab) then
            FadeKeys(skin, tab, { "TabBg", "Hider", "Highlight" })
            skin:Button(tab, { noFont = true, inset = { 1, 1, 1, 1 } })
            local line = sideLines[tab]
            if not line then
                line = NewTex(tab, "OVERLAY", 7)
                sideLines[tab] = line
            end
            skin:Own(line)
            line:ClearAllPoints()
            line:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 2, 2)
            line:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -2, 2)
        end
    end
    UpdateSidebar()
end

-- equipment manager / titles ------------------------------------------------
local ROW_ART = { "BgTop", "BgBottom", "BgMiddle" }

local function StyleGearRow(row)
    local skin = SKIN
    FadeKeys(skin, row, ROW_ART)
    skin:Box(row, { kind = "panel", inset = { 0, 1, 0, 1 } })
    if row.icon then skin:Icon(row.icon, { parent = row }) end
    if row.text then skin:Text(row.text) end
end

local function StyleTitleRow(row)
    FadeKeys(SKIN, row, ROW_ART)
    if row.text then SKIN:Text(row.text) end
end

local function SkinPanes(skin)
    local pdf = _G.PaperDollFrame
    if not Usable(pdf) then return end
    local em = pdf.EquipmentManagerPane
    if Usable(em) then
        if em.EquipSet then skin:Button(em.EquipSet) end
        if em.SaveSet then skin:Button(em.SaveSet) end
        if em.ScrollBar then skin:ScrollBar(em.ScrollBar) end
        Rows(skin, em.ScrollBox, StyleGearRow)
    end
    local tp = pdf.TitleManagerPane
    if Usable(tp) then
        if tp.ScrollBar then skin:ScrollBar(tp.ScrollBar) end
        Rows(skin, tp.ScrollBox, StyleTitleRow)
    end
end

-- paper doll ----------------------------------------------------------------
local MODEL_ART = {
    "CharacterModelFrameBackgroundTopLeft", "CharacterModelFrameBackgroundTopRight",
    "CharacterModelFrameBackgroundBotLeft", "CharacterModelFrameBackgroundBotRight",
    "CharacterModelFrameBackgroundOverlay",
    "PaperDollInnerBorderTopLeft", "PaperDollInnerBorderTopRight", "PaperDollInnerBorderBottomLeft",
    "PaperDollInnerBorderBottomRight", "PaperDollInnerBorderLeft", "PaperDollInnerBorderRight",
    "PaperDollInnerBorderTop", "PaperDollInnerBorderBottom", "PaperDollInnerBorderBottom2",
}

local function SkinSlots(skin)
    for btn in pairs(slotOf) do
        if Usable(btn) then
            skin:FadeRegions(btn, { layers = { BACKGROUND = true } })
            skin:ItemButton(btn)
        end
    end
end

local function SkinPaperDoll(skin)
    FadeGlobals(skin, MODEL_ART)
    if _G.CharacterLevelText then skin:Text(_G.CharacterLevelText) end
    SkinSlots(skin)
    SkinSidebar(skin)
    SkinPanes(skin)
    StyleStats()
end

-- window --------------------------------------------------------------------
local function SkinWindow(skin)
    local f = _G.CharacterFrame
    skin:StripFrame(f)
    skin:Box(f, { kind = "window", anchor = LAY and LAY.sheet or nil })
    if f.GetTitleText then
        local ok, fs = pcall(f.GetTitleText, f)
        -- class color only on the character tab: the same title shows
        -- "Reputation" / "Currency" on the other tabs (they stay white)
        if ok and fs then
            NT.Attach(skin, fs, function()
                local pd = _G.PaperDollFrame
                if pd and pd:IsShown() then return "player" end
                return nil
            end)
        end
    end
    skin:CloseButton(f.CloseButton or _G.CharacterFrameCloseButton)
    local ir = f.InsetRight or _G.CharacterFrameInsetRight
    if Usable(ir) then
        skin:FadeNineSlice(ir)
        if ir.Bg then skin:Fade(ir.Bg) end
        skin:FadeRegions(ir)
        skin:Box(ir, { kind = "inset" })
    end
    for i = 1, 5 do
        local tab = _G["CharacterFrameTab" .. i]
        if Usable(tab) then skin:Tab(tab) end
    end
end

-- reputation ------------------------------------------------------------------
local HEADER_ART = { "Left", "Middle" }
local HEADER_HL = { "HighlightLeft", "HighlightMiddle" }

local function StyleHeaderRow(row)
    local skin = SKIN
    FadeKeys(skin, row, HEADER_ART)
    FadeKeys(skin, row, HEADER_HL, true)
    skin:Box(row, { kind = "panel", inset = { 0, 1, 0, 1 } })
    if row.Name then skin:Text(row.Name) end
end

local function StyleRepRow(row)
    local skin = SKIN
    local c = row.Content
    if not c then
        if row.Left and row.Middle then StyleHeaderRow(row) end
        return
    end
    local bar = c.ReputationBar
    if Usable(bar) then
        FadeKeys(skin, bar, { "LeftTexture", "RightTexture", "Background" })
        skin:StatusBar(bar, { box = true, keepColor = true })
        skin:DimStatusBar(bar, 0.65)      -- standing colors stay, just less glaring
        if bar.BarText then skin:Text(bar.BarText) end
    end
    if c.Name then skin:Text(c.Name) end
end

local function SkinDialog(skin, d)
    if not Usable(d) then return end
    skin:StripFrame(d)
    skin:Box(d, { kind = "window", title = false })
    if d.Title then skin:Title(d.Title) end
    if d.CloseButton then skin:CloseButton(d.CloseButton) end
end

local function SkinReputation(skin)
    local rf = _G.ReputationFrame
    if not Usable(rf) then return end
    if rf.filterDropdown then skin:Dropdown(rf.filterDropdown) end
    if rf.ScrollBar then skin:ScrollBar(rf.ScrollBar) end
    Rows(skin, rf.ScrollBox, StyleRepRow)
    local d = rf.ReputationDetailFrame
    if Usable(d) then
        SkinDialog(skin, d)
        if d.Divider then skin:Fade(d.Divider) end
        for _, k in ipairs({ "AtWarCheckbox", "MakeInactiveCheckbox", "WatchFactionCheckbox" }) do
            if d[k] then skin:CheckBox(d[k]) end
        end
        if d.ViewRenownButton then skin:Button(d.ViewRenownButton) end
        if d.ScrollingDescriptionScrollBar then skin:ScrollBar(d.ScrollingDescriptionScrollBar) end
    end
end

-- currency (Blizzard_TokenUI) ---------------------------------------------------
local function StyleTokenRow(row)
    local skin = SKIN
    local c = row.Content
    if not c then
        if row.Left and row.Middle then
            StyleHeaderRow(row)
        elseif row.Text then
            skin:Text(row.Text)
        end
        return
    end
    if c.CurrencyIcon then skin:Icon(c.CurrencyIcon, { parent = c }) end
    if c.Name then skin:Text(c.Name) end
    if c.Count then skin:Text(c.Count) end
end

local function SkinToken(skin)
    local tf = _G.TokenFrame
    if not Usable(tf) then return end
    if tf.filterDropdown then skin:Dropdown(tf.filterDropdown) end
    if tf.ScrollBar then skin:ScrollBar(tf.ScrollBar) end
    Rows(skin, tf.ScrollBox, StyleTokenRow)
    local p = _G.TokenFramePopup
    if Usable(p) then
        SkinDialog(skin, p)
        for _, k in ipairs({ "InactiveCheckbox", "BackpackCheckbox" }) do
            if p[k] then skin:CheckBox(p[k]) end
        end
        if p.CurrencyTransferToggleButton then skin:Button(p.CurrencyTransferToggleButton) end
        local close = p.CloseButton or tf.CloseButton
        if Usable(close) and close:GetParent() == p then skin:CloseButton(close) end
    end
end

-- row stylers shared with Skins\CharacterForever.lua (WoW Forever path); they
-- read the settings of the registered skin (SKIN) like the retail path does
US.CharShared = {
    HeaderColor = HeaderColor,
    StyleStatElement = StyleStatElement,
    StyleGearRow = StyleGearRow,
    StyleTitleRow = StyleTitleRow,
    StyleHeaderRow = StyleHeaderRow,
    FadeGlobals = FadeGlobals,
}

-------------------------------------------------------------------------------
-- Wide layout (Skins\CharacterLayout.lua): slot lanes with room for the
-- overlay texts, model in its own lane, stats column with own rows and stat
-- bars, header with item level + Mythic+ rating. Only Blizzard anchors are
-- changed (saved + restored); the window's own size stays Blizzard's.
-------------------------------------------------------------------------------
local wideOn = false
local wideKey                   -- geometry the overlay settings were built for

local function BuildCfg()
    local c = SO.Config(SKIN:DB(), "character")
    c.onPending = OnPending
    if wideOn and LAY and LAY.geo then
        c.textWidth = LAY.geo.tw - 6
        c.weaponTextWidth = LAY.geo.tw - 6
        c.size = min(c.size, 13)          -- three lines must fit the slot pitch
    end
    cfg = c
    wideKey = wideOn and LAY and LAY.geo and LAY.geo.tw or false
end

local function StatsCfg(db)
    local lr, lg, lb = Color(db.statsTextColor, 0.953, 0.957, 0.965)
    local hr, hg, hb = HeaderColor(db)
    local tex = US:Bar()
    return {
        size = U.Clamp(tonumber(db.statsTextSize) or 11, 6, 18),
        headerSize = U.Clamp(tonumber(db.headerTextSize) or 12, 6, 20),
        labelColor = { lr, lg, lb }, headerColor = { hr, hg, hb },
        bars = db.statBars ~= false, showTooltips = db.showTooltips ~= false,
        barTexture = tex, barAlpha = 1,
        format = db.secondaryStatFormat or "both",
    }
end

local function RefreshStatsPanel()
    if not (SKIN and SKIN:IsActive() and wideOn and stats and stats:IsShown() and US.CharLayout) then return end
    US.CharLayout.UpdateStats(stats, StatsCfg(SKIN:DB()))
end

local function SyncStatsPanel()
    if not stats then return end
    local pane = _G.CharacterStatsPane
    local show = SKIN:IsActive() and wideOn and Usable(pane) and pane:IsShown()
    stats:SetShown(show and true or false)
    if show then RefreshStatsPanel() end
end

local function ItemLevelColor()
    if type(GetItemLevelColor) == "function" then
        local r, g, b = Call(GetItemLevelColor)
        if PlainNumber(r) then return { r, PlainNumber(g) or 1, PlainNumber(b) or 1 } end
    end
    local r, g, b = Call(C_Item and C_Item.GetItemQualityColor, 4)
    return { PlainNumber(r) or 0.64, PlainNumber(g) or 0.21, PlainNumber(b) or 0.93 }
end

-- WoW Forever character sheet header (Skins\CharacterForever.lua): Blizzard's
-- equipped (and overall) average like the retail header below; without one
-- (API missing or nil / 0; not when it is secret) the own average of the
-- equipped items (Core\ItemLevel.lua). Not used by the retail path.
local function HeaderItemLevel()
    local overall, raw = Call(GetAverageItemLevel)
    local equipped = PlainNumber(raw)
    overall = PlainNumber(overall)
    local text
    if equipped and equipped > 0 then
        text = ("%.1f"):format(equipped)
        if overall and abs(overall - equipped) >= 0.05 then
            text = text .. ("  |cff9a9a9a/ %.1f|r"):format(overall)
        end
    elseif GUI.AverageItemLevel and not issecretvalue(raw) then
        local avg = GUI:AverageItemLevel("player")
        if avg and avg > 0 then text = ("%.1f"):format(avg) end
    end
    if not text then return nil end
    return text, ItemLevelColor()
end
if GUI.isForever then US.CharShared.HeaderItemLevel = HeaderItemLevel end

local function UpdateHeader()
    if not (LAY and wideOn and LAY.geo) then return end
    local db = SKIN:DB()
    local text, color
    if db.showItemLevelHeader ~= false then
        local overall, equipped = Call(GetAverageItemLevel)
        overall, equipped = PlainNumber(overall), PlainNumber(equipped)
        if equipped and equipped > 0 then
            text = ("%.1f"):format(equipped)
            if overall and abs(overall - equipped) >= 0.05 then
                text = text .. ("  |cff9a9a9a/ %.1f|r"):format(overall)
            end
            color = ItemLevelColor()
        end
    end
    LAY:UpdateHeader(LAY.geo, text, color, db.showMythicPlus ~= false and "player" or nil)
end

local function Relayout()
    if not (SKIN and SKIN:IsActive()) then return end
    local Lm = US.CharLayout
    local f, pd = _G.CharacterFrame, _G.PaperDollFrame
    if not (Lm and LAY and Usable(f) and Usable(pd)) then return end
    local db = SKIN:DB()
    local pane = _G.CharacterStatsPane
    if db.wideLayout == false or not pd:IsShown() then
        LAY:RestoreAll()
        LAY:Narrow()
        wideOn = false
        if Usable(pane) then SKIN:Unfade(pane) end
        SyncStatsPanel()
        if wideKey ~= false then BuildCfg() RefreshSlots() end
        return
    end
    local ir = f.InsetRight or _G.CharacterFrameInsetRight
    local withStats = Usable(ir) and ir:IsShown()
    local g = Lm.Geometry(db.slotTextWidth, withStats)
    LAY.geo = g
    LAY:Wide(g.w, g.h)
    local s = LAY.sheet
    LAY:Retarget(f.TitleContainer, f, s)
    LAY:Retarget(f.CloseButton or _G.CharacterFrameCloseButton, f, s)
    LAY:Retarget(_G.CharacterFrameTab1, f, s)
    LAY:Move(f.Inset, { { "TOPLEFT", s, "TOPLEFT", 4, -60 }, { "BOTTOMRIGHT", s, "TOPLEFT", g.dollW - 2, -(g.h - 6) } })
    LAY:PlaceSlots("Character", g)
    LAY:PlaceModel(_G.CharacterModelScene, g)
    if withStats then
        LAY:Move(ir, { { "TOPLEFT", s, "TOPLEFT", g.dollW + 2, -60 }, { "BOTTOMRIGHT", s, "BOTTOMRIGHT", -4, 6 } })
    end
    if _G.CharacterLevelText then
        LAY:Move(_G.CharacterLevelText, { { "CENTER", s, "TOPLEFT", floor(g.dollW / 2), -42 } })
    end
    wideOn = true
    if Usable(pane) then
        SKIN:Fade(pane)
        if not stats then stats = Lm.CreateStats(s) end
        stats:ClearAllPoints()
        stats:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, 0)
        stats:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", 0, 0)
        stats:SetFrameLevel((pane:GetFrameLevel() or 1) + 30)
    end
    if wideKey ~= g.tw then BuildCfg() RefreshSlots() end
    UpdateHeader()
    SyncStatsPanel()
end

-- Blizzard re-anchors the level text on every level / spec update
local function OnSetLevel()
    if wideOn and LAY and LAY.geo and _G.CharacterLevelText then
        LAY:Move(_G.CharacterLevelText, { { "CENTER", LAY.sheet, "TOPLEFT", floor(LAY.geo.dollW / 2), -42 } })
    end
end

local function OnUpdateStats()
    if not wideOn then StyleStats() end      -- Blizzard's pane is invisible in the wide layout
    RefreshStatsPanel()
    UpdateHeader()
    if wideOn and US.CharLayout and US.CharLayout.MarkRefreshed then US.CharLayout.MarkRefreshed() end
end

-- live stat updates (also in combat, secret-safe) while the window is shown
local function LiveRefresh()
    if not (SKIN and SKIN:IsActive() and wideOn) then return end
    RefreshStatsPanel()
    UpdateHeader()
end

local function OnFrameShow()
    if not US.CharLayout then return end
    if SKIN:DB().wideLayout ~= false then US.CharLayout.StartLive(LiveRefresh) else US.CharLayout.StopLive() end
end

local function OnFrameHide()
    if US.CharLayout then US.CharLayout.StopLive() end
end

-- right click on a socketed item (no on-use effect): socket window (v1)
local function SlotClick(btn, button)
    if button ~= "RightButton" or not SKIN or SKIN:DB().rightClickSockets == false then return end
    if InCombatLockdown() or IsModifierKeyDown() then return end
    local n, hasUse = SO.Sockets(btn)
    if n > 0 and not hasUse and type(SocketInventoryItem) == "function" then
        local id = btn:GetID()
        if PlainNumber(id) then pcall(SocketInventoryItem, id) end
    end
end

-------------------------------------------------------------------------------
-- Item swap menu (Alt over an equipment slot): item level on every choice
-------------------------------------------------------------------------------
local flyoutText = setmetatable({}, { __mode = "k" })   -- flyout button -> our FontString

-- bag, slot of a flyout location (bag nil = equipped slot); nil for the
-- special buttons (place in bags, ignore slot) and bank / void storage
local function FlyoutLocation(loc)
    if type(loc) ~= "number" or issecretvalue(loc) then return nil end
    local special = EQUIPMENTFLYOUT_FIRST_SPECIAL_LOCATION
    if type(special) == "number" and loc >= special then return nil end
    if type(EquipmentManager_GetLocationData) == "function" then
        local d = Call(EquipmentManager_GetLocationData, loc)
        if type(d) == "table" then
            if d.isBags and PlainNumber(d.bag) and PlainNumber(d.slot) then return d.bag, d.slot end
            if d.isPlayer and not d.isBank and PlainNumber(d.slot) then return nil, d.slot end
            return nil
        end
    end
    if type(EquipmentManager_UnpackLocation) == "function" then
        local ok, player, bank, bags, a, b, c = pcall(EquipmentManager_UnpackLocation, loc)
        if not ok then return nil end
        -- retail: player, bank, bags, voidStorage, slot, bag; classic: player, bank, bags, slot, bag
        local slot, bag = b, c
        if type(a) == "number" then slot, bag = a, b end
        if bags and PlainNumber(bag) and PlainNumber(slot) then return bag, slot end
        if player and not bank and PlainNumber(slot) then return nil, slot end
    end
    return nil
end

local function FlyoutItemLevel(bag, slot)
    local ilvl, quality
    if ItemLocation and C_Item and C_Item.GetCurrentItemLevel then
        local loc = bag and ItemLocation:CreateFromBagAndSlot(bag, slot) or ItemLocation:CreateFromEquipmentSlot(slot)
        if loc and Call(C_Item.DoesItemExist, loc) then
            ilvl = PlainNumber(Call(C_Item.GetCurrentItemLevel, loc))
            quality = PlainNumber(Call(C_Item.GetItemQuality, loc))
        end
    end
    if not ilvl and C_Item and C_Item.GetDetailedItemLevelInfo then
        local link
        if bag then
            link = C_Container and C_Container.GetContainerItemLink and Call(C_Container.GetContainerItemLink, bag, slot)
        else
            link = Call(GetInventoryItemLink, "player", slot)
        end
        link = PlainString(link)
        if link then
            ilvl = PlainNumber(Call(C_Item.GetDetailedItemLevelInfo, link))
            if not quality and C_Item.GetItemQualityByID then quality = PlainNumber(Call(C_Item.GetItemQualityByID, link)) end
        end
    end
    return ilvl, quality
end

local function FlyoutButton(button)
    if not (SKIN and Usable(button)) then return end
    local fs = flyoutText[button]
    local db = SKIN:DB()
    if db.flyoutItemLevel == false then
        if fs then fs:Hide() end
        return
    end
    local bag, slot = FlyoutLocation(button.location)
    local ilvl, quality
    if slot then ilvl, quality = FlyoutItemLevel(bag, slot) end
    if not (ilvl and ilvl > 1) then
        if fs then fs:Hide() end
        return
    end
    if not fs then
        fs = button:CreateFontString(nil, "OVERLAY")
        fs:SetPoint("BOTTOM", button, "BOTTOM", 0, 2)
        flyoutText[button] = fs
    end
    SetFont(fs, 12, "OUTLINE")
    fs:SetText(tostring(floor(ilvl + 0.5)))
    local qc = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if qc then fs:SetTextColor(qc.r, qc.g, qc.b, 1) else fs:SetTextColor(1, 1, 1, 1) end
    fs:Show()
end

-------------------------------------------------------------------------------
-- Registration
-------------------------------------------------------------------------------
local tokenOwner = {}

-- WoW Forever: own path in Skins\CharacterForever.lua (US.CharacterForever);
-- none of the retail functions below (wide layout, overlays, gems, Mythic+,
-- stats panel) run there
local FOREVER = GUI.isForever and true or false
local function ForeverPath() return FOREVER and US.CharacterForever or nil end

SKIN = US:RegisterSkin({
    key = "character", label = "Character Sheet", order = 20,
    clients = { retail = true, forever = true },
    desc = FOREVER and "Character window: flat window, item slot overlays, stats pane, side tabs, reputation, skills and currency."
        or "Character window, item slot overlays (item level, enchants, gems), stats, reputation and currency.",
    group = "windows",
    default = "gravity",
    defaults = {
        panelScale = 1,
        titleClassColor = true, titleSize = 13, -- name in the title (US.NameTitle)
        showItemName = true, showItemLevel = true, showEnchants = true, showGems = true,
        showDurability = false,
        showBackdrops = true, backdropFixedColor = false, backdropColor = { 0, 0, 0, 0.4 },
        showTooltips = true,
        secondaryStatFormat = "both",           -- blizzard | percent | rating | both
        slotTextSize = 10, headerTextSize = 12, statsTextSize = 11,
        statsTextColor = { 0.953, 0.957, 0.965, 1 },
        headerClassColor = false, headerColor = { 0, 0.573, 0.988, 1 },
        enchantClassColor = false, enchantTextColor = { 0, 0.573, 0.988, 1 },
        noEnchantTextColor = { 0.5, 0.5, 0.5, 1 },
        upgradeTrackColor = { 0.98, 0.6, 0.35, 1 },
        wideLayout = true,                      -- slot lanes + model lane + stats column
        slotTextWidth = 120,                    -- width of one overlay text lane (wide layout)
        showItemLevelHeader = true,             -- equipped / overall item level in the header
        showMythicPlus = true,                  -- Mythic+ rating in the header (tooltip: best runs)
        statBars = true,                        -- colored bars for secondary / tertiary stats
        gemClick = true,                        -- click a gem / socket icon: socket window
        rightClickSockets = true,               -- right click a socketed item: socket window
        flyoutItemLevel = true,                 -- item level on the item swap menu (Alt over a slot)
    },
    note = FOREVER and ("WoW Forever: flat window, item slots with quality borders and overlays (name, item level, "
        .. "enchant, gems, durability), wide layout, stats pane, sidebar and side tabs. The Mythic+ rating "
        .. "is retail only. Reputation and skill bars, "
        .. "the PvP page and the gear set icon picker keep Blizzard's look. Stays off while EllesmereUI Blizzard "
        .. "Skins styles the character sheet.")
        or ("Wide layout: the paper doll gets lanes for the slot texts and the model, the stats column own rows "
        .. "with bars (values and tooltips from Blizzard). The window itself keeps Blizzard's size for the panel "
        .. "manager, the styled area extends to the right - a panel opened next to it can overlap the stats column. "
        .. "Stat format changes show on the next stats update. The gear set icon picker and the currency transfer "
        .. "log keep Blizzard's look."),

    -- WoW Forever: EllesmereUI Blizzard Skins styles the sheet there -> stay off
    Wanted = function(self)
        local F = ForeverPath()
        if F and F.Blocked() then return false end
        return US.SkinMethods.Wanted(self)
    end,

    setup = function(skin)
        -- item swap menu (both clients; Blizzard's flyout is shared)
        if type(EquipmentFlyout_DisplayButton) == "function" then
            skin:SecureHook("EquipmentFlyout_DisplayButton", FlyoutButton, "char-flyout-ilvl")
        end
        if FOREVER then
            local F = ForeverPath()
            if F then F.Setup(skin) end
            return
        end
        for _, s in ipairs(SO.SLOTS) do
            local btn = _G["Character" .. s[1] .. "Slot"]
            if Usable(btn) then slotOf[btn] = { id = s[2], side = s[3] } end
        end
        skin:SecureHook("PaperDollItemSlotButton_Update", SlotUpdate)
        skin:SecureHook("PaperDollFrame_UpdateStats", OnUpdateStats)
        skin:SecureHook("PaperDollFrame_SetLabelAndText", FormatStat)
        skin:SecureHook("PaperDollFrame_UpdateSidebarTabs", UpdateSidebar)
        skin:SecureHook("PaperDollFrame_SetLevel", OnSetLevel)
        local f = _G.CharacterFrame
        if Usable(f) then
            skin:SecureHook(f, "RefreshDisplay", Relayout, "char-layout-refresh")
            skin:SecureHook(f, "Expand", Relayout, "char-layout-expand")
            skin:SecureHook(f, "Collapse", Relayout, "char-layout-collapse")
            skin:HookScript(f, "OnShow", OnFrameShow, "char-live-show")
            skin:HookScript(f, "OnHide", OnFrameHide, "char-live-hide")
        end
        if Usable(_G.PaperDollFrame) then
            skin:HookScript(_G.PaperDollFrame, "OnShow", Relayout, "char-layout-show")
            skin:HookScript(_G.PaperDollFrame, "OnHide", Relayout, "char-layout-hide")
        end
        if Usable(_G.CharacterStatsPane) then
            skin:HookScript(_G.CharacterStatsPane, "OnShow", SyncStatsPanel, "char-stats-show")
            skin:HookScript(_G.CharacterStatsPane, "OnHide", SyncStatsPanel, "char-stats-hide")
        end
        for btn in pairs(slotOf) do skin:HookScript(btn, "OnClick", SlotClick, "char-socket-click") end
        GUI:RegisterEvent("UPDATE_INVENTORY_DURABILITY", tokenOwner, RefreshDurability)
        GUI:On("UISTYLING_ADDON_LOADED", tokenOwner, function(_, _, name)
            if name == "Blizzard_TokenUI" and skin:IsActive() then skin:Safe(SkinToken, skin) end
        end)
    end,

    apply = function(skin)
        if not Usable(_G.CharacterFrame) then return end
        local db = skin:DB()
        if FOREVER then
            local F = ForeverPath()
            if F then F.Apply(skin) end
            ApplyScale(skin, _G.CharacterFrame, db.panelScale)
            return
        end
        if US.CharLayout and not LAY then LAY = US.CharLayout.New(_G.CharacterFrame) end
        BuildCfg()
        SkinWindow(skin)
        SkinPaperDoll(skin)
        SkinReputation(skin)
        SkinToken(skin)
        ApplyScale(skin, _G.CharacterFrame, db.panelScale)
        wideKey = nil
        Relayout()
        RefreshSlots()
        if _G.CharacterFrame:IsShown() then OnFrameShow() else OnFrameHide() end
    end,

    restore = function(skin)
        if FOREVER then
            local F = ForeverPath()
            if F then F.Restore(skin) end
            RestoreScale(skin, _G.CharacterFrame)
            return
        end
        SO.HideAll("character")
        if LAY then
            LAY:RestoreAll()
            LAY:Narrow()
        end
        wideOn, wideKey = false, nil
        if stats then stats:Hide() end
        OnFrameHide()
        RestoreScale(skin, _G.CharacterFrame)
    end,

    options = function(L, ref, H)
        local F = ForeverPath()
        if F then return F.Options(L, ref, H) end
        if FOREVER then return end
        local S = L:Section("Character Sheet")
        H.Note(S, "Background color and opacity: \"Own background color\" above (otherwise the global background).")
        S:Slider("Panel scale", 0.5, 1.5, 0.05, H.Get(ref, "panelScale"), H.Set(ref, "panelScale"),
            "Scale of the character window (applied out of combat).", W.PCT)
        NT.Options(S, ref, H)
        local wide = function() return ref().wideLayout end
        S:Toggle("Wide layout", H.Get(ref, "wideLayout"), H.Set(ref, "wideLayout"),
            "Room for the slot texts next to the slots, the model in its own lane and an own stats column. "
            .. "Off: Blizzard's compact layout.")
        S:DependsOn(S:Slider("Slot text width", 90, 200, 5, H.Get(ref, "slotTextWidth"), H.Set(ref, "slotTextWidth"),
            "Width of the text lane next to each slot column (wide layout).", W.PX), wide)
        S:DependsOn(S:Toggle("Item level in the header", H.Get(ref, "showItemLevelHeader"), H.Set(ref, "showItemLevelHeader"),
            "Equipped (and overall) average item level above the slots (wide layout)."), wide)
        S:DependsOn(S:Toggle("Mythic+ rating", H.Get(ref, "showMythicPlus"), H.Set(ref, "showMythicPlus"),
            "Mythic+ rating in the header; hover for the best run per dungeon (wide layout)."), wide)

        S = L:Section("Slot Overlays")
        S:Toggle("Item name", H.Get(ref, "showItemName"), H.Set(ref, "showItemName"), "Item name in its quality color.")
        S:Toggle("Item level & upgrade track", H.Get(ref, "showItemLevel"), H.Set(ref, "showItemLevel"))
        S:Toggle("Item level in the swap menu", H.Get(ref, "flyoutItemLevel"), H.Set(ref, "flyoutItemLevel"),
            "Hold Alt over an equipment slot: every item in the swap menu shows its item level.")
        S:Toggle("Enchant status", H.Get(ref, "showEnchants"), H.Set(ref, "showEnchants"),
            "Enchant name, or \"No Enchant\" on enchantable slots (at max level).")
        S:Toggle("Gem indicators", H.Get(ref, "showGems"), H.Set(ref, "showGems"), "Socketed gems and empty sockets.")
        S:DependsOn(S:Toggle("Click gems to socket", H.Get(ref, "gemClick"), H.Set(ref, "gemClick"),
            "Clicking a gem or socket icon opens the socket window (out of combat)."), function() return ref().showGems end)
        S:Toggle("Right click to socket", H.Get(ref, "rightClickSockets"), H.Set(ref, "rightClickSockets"),
            "Right clicking a socketed item without an on-use effect opens the socket window (out of combat).")
        S:Toggle("Durability bars", H.Get(ref, "showDurability"), H.Set(ref, "showDurability"))
        S:Toggle("Item color backdrop", H.Get(ref, "showBackdrops"), H.Set(ref, "showBackdrops"),
            "Soft bar behind the texts in the item quality color.")
        local bd = function() return ref().showBackdrops end
        S:DependsOn(S:Toggle("Fixed backdrop color", H.Get(ref, "backdropFixedColor"), H.Set(ref, "backdropFixedColor"),
            "One color for every backdrop instead of the item quality color."), bd)
        S:DependsOn(S:Color("Backdrop color", H.CGet(ref, "backdropColor"), H.CSet(ref, "backdropColor"), true),
            function() return bd() and ref().backdropFixedColor end)
        S:Slider("Slot font size", 6, 14, 1, H.Get(ref, "slotTextSize"), H.Set(ref, "slotTextSize"),
            "Up to 13 in the wide layout (three lines per slot).")

        S = L:Section("Stats")
        S:Toggle("Stat tooltips", H.Get(ref, "showTooltips"), H.Set(ref, "showTooltips"), "Tooltips on the stat rows.")
        S:DependsOn(S:Toggle("Stat bars", H.Get(ref, "statBars"), H.Set(ref, "statBars"),
            "Colored bars under the secondary and tertiary stats (wide layout)."), wide)
        S:Dropdown("Secondary stat format", H.Items({ { "both", "Both (1,234 (19.5%))" }, { "percent", "Percentage (19.50%)" },
            { "rating", "Rating (1,234)" }, { "blizzard", "Blizzard (20%)" } }),
            H.Get(ref, "secondaryStatFormat"), H.Set(ref, "secondaryStatFormat"),
            "Critical strike, haste, mastery, versatility, speed, leech, avoidance.")
        S:Slider("Header font size", 6, 24, 1, H.Get(ref, "headerTextSize"), H.Set(ref, "headerTextSize"))
        S:Slider("Stats font size", 6, 24, 1, H.Get(ref, "statsTextSize"), H.Set(ref, "statsTextSize"))
        S:Color("Stats text color", H.CGet(ref, "statsTextColor"), H.CSet(ref, "statsTextColor"))
        S:Toggle("Header class color", H.Get(ref, "headerClassColor"), H.Set(ref, "headerClassColor"))
        S:DependsOn(S:Color("Header color", H.CGet(ref, "headerColor"), H.CSet(ref, "headerColor")),
            function() return not ref().headerClassColor end)

        S = L:Section("Text Colors")
        S:Toggle("Enchant class color", H.Get(ref, "enchantClassColor"), H.Set(ref, "enchantClassColor"))
        S:DependsOn(S:Color("Enchant color", H.CGet(ref, "enchantTextColor"), H.CSet(ref, "enchantTextColor")),
            function() return not ref().enchantClassColor end)
        S:Color("No enchant color", H.CGet(ref, "noEnchantTextColor"), H.CSet(ref, "noEnchantTextColor"))
        S:Color("Upgrade track color", H.CGet(ref, "upgradeTrackColor"), H.CSet(ref, "upgradeTrackColor"))
    end,
})
