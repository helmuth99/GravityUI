-------------------------------------------------------------------------------
-- GravityUI - Bags: item slots
-- One slot widget per (window, bag, slot), created once and kept:
--   holder (own Frame, holder:SetID(bag))
--     button (Blizzard ContainerFrameItemButtonTemplate, button:SetID(slot))
-- The template resolves its container through the parent's ID, so clicks,
-- right-click use / equip, drag & drop, Shift-link, Ctrl-dress-up and stack
-- splitting are Blizzard's own code. Nothing is written onto the buttons:
-- our extras live in the widget table (weak map button -> widget).
--
-- Widgets are only created out of combat (B.needSlots asks for a refresh
-- after combat); in combat existing widgets are only updated / moved.
-------------------------------------------------------------------------------
local _, GUI = ...
local B = GUI:GetModule("Bags")
if not B then return end

local U, T = GUI.Utils, GUI.Theme
local pcall, type = pcall, type

local S = {}
B.Slots = S

local byButton = U.WeakTable()     -- button -> widget
S.byButton = byButton

local function Hide(r) if r and r.SetAlpha then r:SetAlpha(0) end end

local QUALITY_FALLBACK = { [0] = { 0.62, 0.62, 0.62 }, [1] = { 1, 1, 1 }, [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 },
                           [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 }, [6] = { 0.9, 0.8, 0.5 }, [7] = { 0, 0.8, 1 },
                           [8] = { 0, 0.8, 1 } }
function S.QualityColor(q)
    if q == nil then return nil end
    if C_Item and C_Item.GetItemQualityColor then
        local ok, r, g, b = pcall(C_Item.GetItemQualityColor, q)
        if ok and r then return r, g, b end
    end
    local c = QUALITY_FALLBACK[q]
    if c then return c[1], c[2], c[3] end
end

-------------------------------------------------------------------------------
-- Creation
-------------------------------------------------------------------------------
local function Text(parent, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFontObject(GameFontHighlightSmall)   -- a font before any SetText
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- opts: { tag = "Bags" | "Bank", preClick = fn(widget, mouseButton) }
function S:Create(parent, bag, slot, opts)
    if InCombatLockdown() then
        B.needSlots = true
        return nil
    end
    opts = opts or {}
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetID(bag)
    holder:SetSize(36, 36)
    local name = ("GravityUI%sItem%d_%d"):format(opts.tag or "Bags", bag, slot)
    local btn = CreateFrame("ItemButton", name, holder, "ContainerFrameItemButtonTemplate")
    btn:SetID(slot)
    btn:ClearAllPoints()
    btn:SetAllPoints(holder)
    btn:Show()

    local w = { holder = holder, btn = btn, bag = bag, slot = slot, name = name }
    byButton[btn] = w

    -- Blizzard art we replace (alpha only, the textures stay where they are)
    local nt = btn.GetNormalTexture and btn:GetNormalTexture()
    Hide(nt)
    Hide(btn.IconBorder)
    Hide(btn.EmptyBagIcon)
    for _, k in ipairs({ "IconQuestTexture", "NewItemTexture", "BattlepayItemTexture", "flash", "searchOverlay",
                         "ItemContextOverlay" }) do
        local r = btn[k]
        if r and r.ClearAllPoints then
            r:ClearAllPoints()
            r:SetAllPoints(btn)
        end
    end
    local hl = btn.GetHighlightTexture and btn:GetHighlightTexture()
    if hl then
        hl:SetTexture(GUI.Media.tex.white)
        hl:SetVertexColor(1, 1, 1, 0.12)
        hl:ClearAllPoints()
        hl:SetAllPoints(btn)
    end
    local pt = btn.GetPushedTexture and btn:GetPushedTexture()
    if pt then
        pt:ClearAllPoints()
        pt:SetAllPoints(btn)
    end
    w.cooldown = btn.Cooldown or rawget(_G, name .. "Cooldown")
    w.icon = btn.icon or btn.Icon or rawget(_G, name .. "IconTexture")

    GUI:CreateBackdrop(btn)

    -- texts above the cooldown swipe
    local ov = CreateFrame("Frame", nil, btn)
    ov:SetAllPoints(btn)
    ov:SetFrameLevel(btn:GetFrameLevel() + 6)
    w.ov = ov
    w.ilvl = Text(ov)
    w.bind = Text(ov)
    if btn.Count then
        btn.Count:SetParent(ov)
        btn.Count:ClearAllPoints()
        btn.Count:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    end
    if btn.JunkIcon then
        btn.JunkIcon:ClearAllPoints()
        btn.JunkIcon:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -1, -1)
        btn.JunkIcon:SetSize(13, 13)
    end
    if btn.UpgradeIcon then
        btn.UpgradeIcon:ClearAllPoints()
        btn.UpgradeIcon:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
    end

    if opts.preClick then
        local fn = opts.preClick
        btn:HookScript("PreClick", function(b, mouse) fn(byButton[b], mouse) end)
    end
    self:Style(w)
    return w
end

-------------------------------------------------------------------------------
-- Look (size, fonts, colors) - on create and on "style" / "layout" refreshes
-------------------------------------------------------------------------------
function S:Style(w, size, db)
    db = db or B.DB()
    size = size or w.size or db.iconSize or 36
    w.size = size
    w.holder:SetSize(size, size)
    local btn = w.btn
    local px = GUI:Pixel(btn)
    local icon = w.icon
    if icon then
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", btn, "TOPLEFT", px, -px)
        icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -px, px)
        local z = U.Clamp(tonumber(db.iconZoom) or 0.08, 0, 0.3)
        icon:SetTexCoord(z, 1 - z, z, 1 - z)
    end
    local sc = db.slotColor or { 0, 0, 0, 0.35 }
    GUI:SetBackdropColor(btn, sc[1], sc[2], sc[3], sc[4] or 0.35)
    if btn.Count then B.ApplyFont(btn.Count, db.countFont, "OUTLINE") end
    B.ApplyFont(w.ilvl, db.ilvlFont, "OUTLINE")
    B.ApplyFont(w.bind, db.ilvlFont, "OUTLINE")
    local fs = (db.ilvlFont and db.ilvlFont.size) or 11
    w.bind:SetFont(w.bind:GetFont(), math.max(7, fs - 2), select(3, w.bind:GetFont()))
    w.ilvl:ClearAllPoints()
    local pos = db.ilvlPos or "TOPLEFT"
    local ox = pos:find("LEFT") and 2 or (pos:find("RIGHT") and -2 or 0)
    local oy = pos:find("TOP") and -2 or (pos:find("BOTTOM") and 2 or 0)
    w.ilvl:SetPoint(pos, btn, pos, ox, oy)
    w.bind:ClearAllPoints()
    w.bind:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 2, 2)
    if w.cooldown and w.cooldown.SetDrawEdge then w.cooldown:SetDrawEdge(false) end
    if w.mark then w.mark:SetAllPoints(w.holder) end
end

-------------------------------------------------------------------------------
-- Content
-- ctx: { count = merged count, dim = true (not allowed here), noNew = true }
-------------------------------------------------------------------------------
local function BorderColor(rec, db)
    if db.qualityBorder and rec and not rec.empty and (rec.quality or -1) >= (db.borderMinQuality or 2) then
        local r, g, b = S.QualityColor(rec.quality)
        if r then return r, g, b, 1 end
    end
    if rec and rec.isQuest and not rec.empty then return 1, 0.82, 0, 1 end
    return T:Color("border")
end

function S:Update(w, rec, ctx, db)
    db = db or B.DB()
    local btn = w.btn
    w.rec = rec
    local empty = rec.empty
    local tex = (not empty) and rec.icon or nil

    if ClearItemButtonOverlay then ClearItemButtonOverlay(btn) end
    btn:SetHasItem(tex)
    SetItemButtonTexture(btn, tex)
    if w.icon then w.icon:SetAlpha(empty and 0 or 1) end
    Hide(btn.EmptyBagIcon)
    SetItemButtonQuality(btn, rec.quality, rec.link, false, rec.bound)
    Hide(btn.IconBorder)
    SetItemButtonCount(btn, ctx and ctx.count or rec.count or 0)
    SetItemButtonDesaturated(btn, rec.locked or (db.junkDesaturate and rec.junk) or false)
    btn:UpdateQuestItem(rec.isQuest, rec.questID, rec.questActive)
    if db.newGlow and not (ctx and ctx.noNew) then
        btn:UpdateNewItem(rec.quality)
    else
        if btn.NewItemTexture then btn.NewItemTexture:Hide() end
        if btn.BattlepayItemTexture then btn.BattlepayItemTexture:Hide() end
        if btn.flashAnim and btn.flashAnim:IsPlaying() then btn.flashAnim:Stop() end
        if btn.newitemglowAnim and btn.newitemglowAnim:IsPlaying() then btn.newitemglowAnim:Stop() end
    end
    if btn.JunkIcon then btn.JunkIcon:SetShown(db.junkCoin and rec.junk and not empty or false) end
    if btn.UpgradeIcon then btn.UpgradeIcon:SetShown(db.upgradeArrow and rec.upgrade and not empty or false) end
    btn:UpdateCooldown(tex)
    btn:SetReadable(rec.readable)
    btn:SetMatchesSearch(not (rec.filtered and B:SearchActive()))
    if btn.UpdateItemContextMatching then btn:UpdateItemContextMatching() end
    -- (the button's own SetAlpha would also reset the icon / border alpha)
    w.holder:SetAlpha((ctx and ctx.dim) and 0.35 or 1)

    GUI:SetBorderColor(btn, BorderColor(rec, db))

    -- item level / keystone level
    local text
    if not empty then
        if rec.keystone and db.showKeystone then
            text = "+" .. rec.keystone
        elseif rec.ilvl and db.showItemLevel and rec.static and rec.static.isGear then
            text = tostring(rec.ilvl)
        end
    end
    if text then
        w.ilvl:SetText(text)
        local r, g, b = 1, 1, 1
        if rec.keystone then
            r, g, b = 1, 0.82, 0
        elseif db.ilvlColor == "quality" then
            r, g, b = S.QualityColor(rec.quality)
            r, g, b = r or 1, g or 1, b or 1
        elseif db.ilvlColor == "custom" and type(db.ilvlCustom) == "table" then
            r, g, b = db.ilvlCustom[1] or 1, db.ilvlCustom[2] or 1, db.ilvlCustom[3] or 1
        end
        w.ilvl:SetTextColor(r, g, b)
        w.ilvl:Show()
    else
        w.ilvl:Hide()
    end
    if not empty and db.showBindText and rec.bindText then
        w.bind:SetText(rec.bindText)
        w.bind:SetTextColor(rec.wue and 0.0 or 0.85, rec.wue and 0.8 or 0.85, rec.wue and 1 or 0.85)
        w.bind:Show()
    else
        w.bind:Hide()
    end
    if w.freeText then w.freeText:Hide() end
    if w.freeIcon then w.freeIcon:Hide() end
    w.freeKind = nil
end

-- "Free Slots" tile in the category view: count of empty slots, a small
-- glyph (bag = regular bag slots, flask = reagent bag slots) and a tooltip
local FREE_TIP = {
    bags = { "Free bag slots", "Empty slots of your bags (backpack and equipped bags). Drop an item here to put it into the first one." },
    reagent = { "Free reagent bag slots", "Empty slots of the reagent bag - only reagents fit in. Drop a reagent here to put it into the first one." },
    bank = { "Free bank slots", "Empty slots of the shown bank tabs. Drop an item here to put it into the first one." },
    -- WoW Forever: bags that hold one kind of item only
    special = { "Free special bag slots", "Empty slots of quivers, ammo pouches, soul or profession bags - only their kind of item fits in." },
}
S.REAGENT_COLOR = { 0.0, 0.8, 1.0 }

-- the tile gets its own mouse frame: the item button's tooltip refreshes
-- itself every moment (Blizzard's UpdateTooltip on an empty slot) and would
-- wipe ours. Dropping / clicking an item onto it places the item in that slot.
local function FreeTooltip(hit)
    local w = hit.widget
    local tip = w and w.freeKind and FREE_TIP[w.freeKind]
    if not tip then return end
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, hit) then return end   -- 12.2: protected tooltip / owner in combat
    GameTooltip:SetOwner(hit, "ANCHOR_RIGHT")
    GameTooltip:AddLine(tip[1], 1, 1, 1)
    GameTooltip:AddLine(("%d free"):format(w.freeCount or 0), 0.75, 0.77, 0.8)
    GameTooltip:AddLine(tip[2], 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

-- anything item-like on the cursor: from the bags, the bank, the warband bank,
-- the guild bank or a merchant (CursorHasItem() misses some of these)
local function CursorItem()
    if CursorHasItem() then return true end
    local kind = GetCursorInfo()
    return type(kind) == "string" and (kind == "merchant" or kind:find("item") ~= nil)
end

-- the tile's slot was filled since the last redraw: the next free slot of the
-- same kind (regular bags / reagent bag), else nil
local function TargetSlot(w)
    if not C_Container.GetContainerItemInfo(w.bag, w.slot) then return w.bag, w.slot end
    local D = B.Data
    if not (D and D.FirstFree) then return nil end
    if w.freeKind == "reagent" then
        -- (WoW Forever: reagent bags can sit in any bag slot)
        local list = {}
        for _, bag in ipairs(B.INVENTORY) do
            if B.IsReagentSlotBag and B.IsReagentSlotBag(bag) then list[#list + 1] = bag end
        end
        if #list == 0 then list[1] = B.REAGENT end
        return D:FirstFree(list)
    end
    if w.freeKind == "bags" then
        local list = {}
        for _, bag in ipairs(B.INVENTORY) do
            if bag ~= B.REAGENT and not (GUI.isForever and B.IsSpecialBag and B.IsSpecialBag(bag)) then list[#list + 1] = bag end
        end
        return D:FirstFree(list)
    end
    return D:FirstFree({ w.bag })
end

local function FreeDrop(hit)
    local w = hit.widget
    if not w then return end
    if CursorItem() then
        local bag, slot = TargetSlot(w)
        if bag then C_Container.PickupContainerItem(bag, slot) end
    end
end

local function FreeHit(w)
    local hit = w.freeHit
    if hit then return hit end
    hit = CreateFrame("Button", nil, w.holder)
    hit:SetAllPoints(w.holder)
    hit:SetFrameLevel(w.btn:GetFrameLevel() + 8)
    hit:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    hit.widget = w
    local hl = hit:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture(GUI.Media.tex.white)
    hl:SetVertexColor(1, 1, 1, 0.12)
    hit:SetScript("OnEnter", FreeTooltip)
    hit:SetScript("OnLeave", GameTooltip_Hide)
    hit:SetScript("OnClick", FreeDrop)
    hit:SetScript("OnReceiveDrag", FreeDrop)
    w.freeHit = hit
    return hit
end

function S:SetFreeCount(w, n, kind)
    if not w.freeText then
        w.freeText = w.ov:CreateFontString(nil, "OVERLAY")
        w.freeText:SetFontObject(GameFontHighlightSmall)   -- a font before any SetText
        w.freeIcon = w.ov:CreateTexture(nil, "OVERLAY")
    end
    FreeHit(w):Show()
    kind = kind or "bags"
    w.freeKind, w.freeCount = kind, n or 0
    local size = w.size or 36
    w.freeText:ClearAllPoints()
    w.freeText:SetPoint("CENTER", w.btn, "CENTER", 0, math.floor(size * 0.12))
    B.ApplyFont(w.freeText, B.DB().countFont, "OUTLINE")
    w.freeText:SetText(n and n > 0 and tostring(n) or "0")
    local icon = w.freeIcon
    icon:SetTexture(B.Glyph and B.Glyph(kind == "reagent" and "reagent" or "bag") or nil)
    local is = math.max(8, math.floor(size * 0.32))
    icon:SetSize(is, is)
    icon:ClearAllPoints()
    icon:SetPoint("BOTTOM", w.btn, "BOTTOM", 0, 2)
    if kind == "reagent" or kind == "special" then
        -- reagent / special slots: dim (the bag slots are the ones that matter)
        w.freeText:SetTextColor(T:Color("textDim"))
        local r, g, b = T:Color("textDim")
        icon:SetVertexColor(r, g, b, 0.7)
    else
        local r, g, b = B:FreeColor(kind == "bags" and (n or 0) or nil)
        w.freeText:SetTextColor(r, g, b)
        icon:SetVertexColor(r, g, b, 0.9)
    end
    w.freeText:Show()
    icon:Show()
end

function S:UpdateLock(w)
    local info = C_Container.GetContainerItemInfo(w.bag, w.slot)
    SetItemButtonDesaturated(w.btn, info and info.isLocked or false)
end

function S:UpdateCooldown(w)
    local has = C_Container.HasContainerItem and C_Container.HasContainerItem(w.bag, w.slot)
    w.btn:UpdateCooldown(has)
end

function S:UpdateSearch(w)
    local info = C_Container.GetContainerItemInfo(w.bag, w.slot)
    w.btn:SetMatchesSearch(not (info and info.isFiltered and B:SearchActive()))
    if w.rec then w.rec.filtered = info and info.isFiltered end
end

-------------------------------------------------------------------------------
-- Junk mark mode: a plain button over the slot catches the click
-------------------------------------------------------------------------------
function S:SetMarkMode(w, on)
    if on and not w.mark then
        local m = CreateFrame("Button", nil, w.holder)
        m:SetAllPoints(w.holder)
        m:SetFrameLevel(w.btn:GetFrameLevel() + 12)
        m:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local tex = m:CreateTexture(nil, "OVERLAY")
        tex:SetAllPoints()
        tex:SetTexture(GUI.Media.tex.white)
        tex:SetVertexColor(1, 0.82, 0, 0.08)
        m:SetHighlightTexture(GUI.Media.tex.white)
        local h = m:GetHighlightTexture()
        if h then h:SetVertexColor(1, 0.82, 0, 0.25) end
        m:SetScript("OnClick", function()
            local rec = w.rec
            if not rec or rec.empty then return end
            B.Data:ToggleJunk(rec.itemID, rec.quality, rec.noValue)
            PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856)
            B:Refresh("items", 0)
        end)
        m:SetScript("OnEnter", function(self)
            if GUI.is122 and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip / owner in combat
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetBagItem(w.bag, w.slot)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Click: mark / unmark as junk", 1, 0.82, 0)
            GameTooltip:Show()
        end)
        m:SetScript("OnLeave", GameTooltip_Hide)
        w.mark = m
    end
    if w.mark then w.mark:SetShown(on and true or false) end
end
