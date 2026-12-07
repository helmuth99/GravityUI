-------------------------------------------------------------------------------
-- GravityUI - UI Styling: alerts and toasts
--
-- Alerts (AlertFrame sub systems: achievements, loot, money, upgrades,
-- dungeon completion, recipes, collections, ...)
--   * every alert is skinned right after Blizzard set it up (post-hook on
--     AlertFrame:AddAlertFrame); pooled frames are re-skinned on every use
--   * Blizzard background art faded, flat box (anchored to the faded
--     background art, so it fits each template), cropped icon with border,
--     loot icons with quality border, optional quality stripe on loot
--     toasts, theme fonts, optional scale
--   * glow / shine flashes stay Blizzard's (they are animations)
--
-- Positions (optional, "Custom position")
--   * own Edit Mode elements "Alerts" and "Toasts"
--   * alerts: post-hook on AlertFrame:UpdateAnchors re-anchors the active
--     alerts of the queued sub systems to our holder (growth up / down,
--     offset, spacing). Blizzard's AdjustAnchors / sub systems / queues are
--     never replaced; externally / auto anchored frames (group loot, ...)
--     stay Blizzard's
--   * toasts (EventToastManagerFrame: level up, zone, scenario banners):
--     post-hook on its UpdateAnchor
--   * none of these frames is protected; nothing is written onto them
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
local W = GUI.Widgets
if not US then return end

local U = GUI.Utils
local T = GUI.Theme

local type, ipairs, pairs, pcall, select = type, ipairs, pairs, pcall, select
local issecretvalue = issecretvalue or function() return false end

local ALERT_MOVER, TOAST_MOVER = "Alerts", "Toasts"

local function Plain(v)
    return not issecretvalue(v) and v ~= nil
end

local function Num(v, fallback)
    if type(v) ~= "number" or issecretvalue(v) then return fallback end
    return v
end

local function IsTexture(r)
    if not US.Usable(r) then return false end
    local ok, kind = pcall(r.GetObjectType, r)
    return ok and kind == "Texture"
end

local function IsFontString(r)
    if not US.Usable(r) then return false end
    local ok, kind = pcall(r.GetObjectType, r)
    return ok and kind == "FontString"
end

-------------------------------------------------------------------------------
-- Alert skin
-------------------------------------------------------------------------------
local BG_KEYS = { "Background", "BGAtlas", "PvPBackground", "RatedPvPBackground" }
local ART_KEYS = { "Background", "BGAtlas", "PvPBackground", "RatedPvPBackground", "Background2", "Background3",
                   "BaseQualityBorder", "UpgradeQualityBorder", "IconBorder", "ToastBackground",
                   "raidArt", "dungeonArt1", "dungeonArt2", "dungeonArt3", "dungeonArt4" }
-- titles that take the window's own text color (item names keep their quality color)
local TITLE_KEYS = { "Name", "Unlocked", "Label", "Title" }

local stripes = U.WeakTable()        -- alert -> quality stripe texture (own)
local scaled = U.WeakTable()         -- alert -> original scale

local function TextColor(skin)
    local r, g, b, a = US:TextColor(skin:DB())
    if r then return { r, g, b, a } end
    return nil
end

local function BoxAnchor(frame)
    for _, k in ipairs(BG_KEYS) do
        local r = frame[k]
        if IsTexture(r) and r:IsShown() then return r end
    end
    return nil
end

local function ItemQualityColor(link)
    if not (Plain(link) and type(link) == "string" and C_Item and C_Item.GetItemQualityByID) then return nil end
    local ok, q = pcall(C_Item.GetItemQualityByID, link)
    if not ok or not Plain(q) or type(q) ~= "number" or q < 0 then return nil end
    if C_Item.GetItemQualityColor then
        local ok2, r, g, b = pcall(C_Item.GetItemQualityColor, q)
        if ok2 and Plain(r) and type(r) == "number" then return r, g, b end
    end
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return c.r, c.g, c.b end
    return nil
end

local function UpdateStripe(skin, frame, anchor, inset)
    local s = stripes[frame]
    local r, g, b
    if skin:DB().qualityStripe ~= false then r, g, b = ItemQualityColor(frame.hyperlink) end
    if not r then
        if s then s:Hide() end
        return
    end
    if not s then
        local ok, tex = pcall(US.NewTex, frame, "BORDER", 6)
        if not ok then return end
        s = tex
        stripes[frame] = s
    end
    local px = GUI:Pixel(frame)
    local target = anchor or frame
    s:ClearAllPoints()
    s:SetPoint("TOPLEFT", target, "TOPLEFT", inset[1] + px, -inset[2] - px)
    s:SetPoint("BOTTOMLEFT", target, "BOTTOMLEFT", inset[1] + px, inset[4] + px)
    s:SetWidth(px * 3)
    s:SetVertexColor(r, g, b, 1)
    s:Show()
end

local function SkinAlert(skin, frame)
    if not US.Usable(frame) then return end
    local db = skin:DB()

    -- art (the backgrounds are shown / hidden per setup, fading persists)
    for _, k in ipairs(ART_KEYS) do
        local r = frame[k]
        if IsTexture(r) then skin:Fade(r) end
    end
    local anchor = BoxAnchor(frame)
    local inset = anchor and { 6, 6, 6, 6 } or { 4, 6, 4, 6 }
    skin:Box(frame, { kind = "window", anchor = anchor, inset = inset, title = false, shadow = true })

    -- icons
    local icon = frame.Icon or frame.icon
    if IsTexture(icon) then
        skin:Icon(icon)
    elseif type(icon) == "table" and IsTexture(icon.Texture) then
        if IsTexture(icon.Overlay) then skin:Fade(icon.Overlay) end
        skin:Icon(icon.Texture)
    end
    if US.Usable(frame.lootItem) then skin:ItemButton(frame.lootItem) end
    UpdateStripe(skin, frame, anchor, inset)

    -- texts
    local color = TextColor(skin)
    local titles = {}
    for _, k in ipairs(TITLE_KEYS) do
        local fs = frame[k]
        if IsFontString(fs) then titles[fs] = true end
    end
    local objs = { frame:GetRegions() }
    for i = 1, #objs do
        local r = objs[i]
        if IsFontString(r) then
            if titles[r] then
                skin:Text(r, { color = color })
            else
                skin:Text(r)
            end
        end
    end

    -- scale
    local s = Num(db.scale, 1)
    if s < 0.5 or s > 2 then s = 1 end
    if math.abs(s - 1) > 0.001 then
        if scaled[frame] == nil then scaled[frame] = Num(frame:GetScale(), 1) end
        frame:SetScale(s)
    elseif scaled[frame] ~= nil then
        frame:SetScale(scaled[frame])
        scaled[frame] = nil
    end
end

-- every active frame of the queued sub systems, in Blizzard's anchor order
local function EachActiveAlert(fn)
    local af = _G.AlertFrame
    local subs = af and af.alertFrameSubSystems
    if type(subs) ~= "table" then return end
    for _, sub in ipairs(subs) do
        local pool = type(sub) == "table" and sub.alertFramePool
        if type(pool) == "table" and type(pool.EnumerateActive) == "function" then
            local list = {}
            pcall(function() for f in pool:EnumerateActive() do list[#list + 1] = f end end)
            for _, f in ipairs(list) do fn(f) end
        end
    end
end

-------------------------------------------------------------------------------
-- Positions
-------------------------------------------------------------------------------
local alertsMoved, toastMoved = false, false

local function Mover(key, label, default)
    return GUI:GetMover(key) or GUI:CreateMover(key, label, 276, 60, default)
end

local function ReanchorAlerts(skin)
    local db = skin:DB()
    if not (skin:IsActive() and db.customPosition) then return end
    local holder = Mover(ALERT_MOVER, "Alerts", { "BOTTOM", "BOTTOM", 0, 200 })
    local up = db.alertGrowth ~= "DOWN"
    local gap, y0 = Num(db.alertSpacing, 4), Num(db.alertYOffset, 0)
    local rel
    EachActiveAlert(function(f)
        if not US.Usable(f) then return end
        f:ClearAllPoints()
        if not rel then
            if up then f:SetPoint("BOTTOM", holder, "BOTTOM", 0, y0) else f:SetPoint("TOP", holder, "TOP", 0, -y0) end
        else
            if up then f:SetPoint("BOTTOM", rel, "TOP", 0, gap) else f:SetPoint("TOP", rel, "BOTTOM", 0, -gap) end
        end
        rel = f
    end)
    alertsMoved = true
end

-- back to Blizzard's chain (bottom up from the alert container) for the
-- alerts that are still visible; the next UpdateAnchors is Blizzard's again
local function DefaultAlertAnchors()
    if not alertsMoved then return end
    alertsMoved = false
    local af = _G.AlertFrame
    if not af then return end
    local rel = af.baseAnchorFrame or af
    EachActiveAlert(function(f)
        if not US.Usable(f) then return end
        f:ClearAllPoints()
        f:SetPoint("BOTTOM", rel, "TOP", 0, 10)
        rel = f
    end)
end

local function ReanchorToasts(skin)
    local db = skin:DB()
    local tm = _G.EventToastManagerFrame
    if not (US.Usable(tm) and skin:IsActive() and db.customPosition) then return end
    local holder = Mover(TOAST_MOVER, "Toasts", { "TOP", "TOP", 0, -190 })
    local y = Num(db.toastYOffset, 0)
    tm:ClearAllPoints()
    if db.toastGrowth == "UP" then
        tm:SetPoint("BOTTOM", holder, "BOTTOM", 0, y)
    else
        tm:SetPoint("TOP", holder, "TOP", 0, -y)
    end
    toastMoved = true
end

local function DefaultToastAnchor()
    if not toastMoved then return end
    toastMoved = false
    local tm = _G.EventToastManagerFrame
    if not US.Usable(tm) then return end
    tm:ClearAllPoints()
    tm:SetPoint("TOP", UIParent, "TOP", 0, Num(EVENT_TOAST_MANAGER_OFFSET_Y_OVERRIDE, -190))
end

local function UpdatePositions(skin)
    local on = skin:IsActive() and skin:DB().customPosition and true or false
    if on then
        ReanchorAlerts(skin)
        ReanchorToasts(skin)
    else
        DefaultAlertAnchors()
        DefaultToastAnchor()
    end
    if GUI:GetMover(ALERT_MOVER) then GUI:SetMoverEnabled(ALERT_MOVER, on) end
    if GUI:GetMover(TOAST_MOVER) then GUI:SetMoverEnabled(TOAST_MOVER, on) end
end

-------------------------------------------------------------------------------
-- Test: own preview toasts (Blizzard's alert queues are never fed from here)
-------------------------------------------------------------------------------
local previews = {}
local previewToken = 0
local PREVIEW = {
    { icon = "Interface\\Icons\\Achievement_General", title = "Achievement Earned", text = "Going Down?" },
    { icon = "Interface\\Icons\\INV_Sword_39", title = "You received", text = "Thunderfury", quality = 5 },
    { icon = "Interface\\Icons\\INV_Misc_Coin_01", title = "You received", text = "12 Gold" },
}

local function PreviewFrame(i)
    local p = previews[i]
    if p then return p end
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(276, 64)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:Hide()
    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(38, 38)
    icon:SetPoint("LEFT", 16, 0)
    local t1 = f:CreateFontString(nil, "OVERLAY")
    t1:SetPoint("BOTTOMLEFT", icon, "RIGHT", 10, 2)
    local t2 = f:CreateFontString(nil, "OVERLAY")
    t2:SetPoint("TOPLEFT", icon, "RIGHT", 10, -2)
    p = { frame = f, icon = icon, t1 = t1, t2 = t2 }
    US.own[f] = true
    previews[i] = p
    return p
end

local function ShowPreview(skin)
    local db = skin:DB()
    local custom = db.customPosition and true or false
    local base = custom and Mover(ALERT_MOVER, "Alerts", { "BOTTOM", "BOTTOM", 0, 200 }) or _G.AlertFrame or UIParent
    local up = (not custom) or db.alertGrowth ~= "DOWN"
    local gap = custom and Num(db.alertSpacing, 4) or 10
    local y0 = custom and Num(db.alertYOffset, 0) or 0
    local scale = Num(db.scale, 1)
    local color = TextColor(skin)
    local rel
    for i, data in ipairs(PREVIEW) do
        local p = PreviewFrame(i)
        local f = p.frame
        f:SetScale(scale)
        skin:Box(f, { kind = "window", inset = { 0, 0, 0, 0 }, title = false })
        p.icon:SetTexture(data.icon)
        skin:Icon(p.icon, { parent = f })
        local fp, fs, ff = US:FontPath(12, "")
        pcall(p.t1.SetFont, p.t1, fp, fs, ff)
        pcall(p.t2.SetFont, p.t2, fp, 13, ff)
        if not p.t1:GetFont() then p.t1:SetFont(STANDARD_TEXT_FONT, 12, "") end
        if not p.t2:GetFont() then p.t2:SetFont(STANDARD_TEXT_FONT, 13, "") end
        p.t1:SetText(data.title)
        p.t2:SetText(data.text)
        local tr, tg, tb = T:Color("text")
        if color then p.t1:SetTextColor(color[1], color[2], color[3], color[4] or 1) else p.t1:SetTextColor(tr, tg, tb, 1) end
        if data.quality then
            local qc = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[data.quality]
            if qc then p.t2:SetTextColor(qc.r, qc.g, qc.b, 1) end
        else
            p.t2:SetTextColor(1, 1, 1, 1)
        end
        f:ClearAllPoints()
        if not rel then
            if up then f:SetPoint("BOTTOM", base, custom and "BOTTOM" or "TOP", 0, y0)
            else f:SetPoint("TOP", base, "TOP", 0, -y0) end
        else
            if up then f:SetPoint("BOTTOM", rel, "TOP", 0, gap) else f:SetPoint("TOP", rel, "BOTTOM", 0, -gap) end
        end
        rel = f
        f:Show()
    end
    previewToken = previewToken + 1
    local token = previewToken
    C_Timer.After(6, function()
        if token ~= previewToken then return end
        for _, p in ipairs(previews) do p.frame:Hide() end
    end)
end

-------------------------------------------------------------------------------
-- Skin
-------------------------------------------------------------------------------
US:RegisterSkin({
    key = "alerts", label = "Alerts & Toasts", order = 50,
    desc = "Achievement, loot and other alert toasts: flat look, scale, own positions.",
    group = "windows",
    default = "gravity",
    defaults = {
        scale          = 1,           -- alert scale
        qualityStripe  = true,        -- loot alerts: quality colored stripe on the left
        customPosition = false,       -- own positions (Edit Mode "Alerts" / "Toasts")
        alertGrowth    = "UP",        -- UP | DOWN
        alertYOffset   = 0,
        alertSpacing   = 4,
        toastGrowth    = "DOWN",      -- UP | DOWN (event toasts: level up, zone, scenario)
        toastYOffset   = 0,
    },
    v1 = "styling.alerts.enabled", v1Default = true,
    note = "Glow and shine flashes stay Blizzard's. \"Test\" shows preview toasts in the current style and position. "
        .. "Hiding loot or achievement toasts: Quality of Life > Autohide (\"Loot toasts\", \"Achievement toasts\").",

    setup = function(skin)
        local af = _G.AlertFrame
        if US.Usable(af) then
            skin:SecureHook(af, "AddAlertFrame", function(_, frame) SkinAlert(skin, frame) end, "add")
            skin:SecureHook(af, "UpdateAnchors", function() ReanchorAlerts(skin) end, "anchors")
        end
        local tm = _G.EventToastManagerFrame
        if US.Usable(tm) then
            skin:SecureHook(tm, "UpdateAnchor", function() ReanchorToasts(skin) end, "toast-anchor")
        end
    end,

    apply = function(skin)
        EachActiveAlert(function(f) SkinAlert(skin, f) end)
        UpdatePositions(skin)
    end,

    restore = function(skin)
        for _, s in pairs(stripes) do s:Hide() end
        for f, s in pairs(scaled) do
            if US.Usable(f) then f:SetScale(s) end
            scaled[f] = nil
        end
        for _, p in ipairs(previews) do p.frame:Hide() end
        UpdatePositions(skin)          -- not active any more: Blizzard's anchors
    end,

    options = function(L, ref, H, skin)
        local GROW = H.Items({ { "UP", "Up" }, { "DOWN", "Down" } })
        local S = L:Section("Alerts")
        S:Slider("Scale", 0.5, 1.5, 0.05, H.Get(ref, "scale"), H.Set(ref, "scale"), "Size of the alert toasts.", W.PCT)
        S:Toggle("Quality stripe", H.Get(ref, "qualityStripe"), H.Set(ref, "qualityStripe"),
            "Loot alerts: a stripe in the item quality color on the left edge.")
        S:Button(nil, "Test", function() if skin:IsActive() then ShowPreview(skin) end end)

        S = L:Section("Positions")
        local custom = function() return ref().customPosition end
        S:Toggle("Custom position", H.Get(ref, "customPosition"), H.Set(ref, "customPosition"),
            "Own Edit Mode elements \"Alerts\" and \"Toasts\". Off: Blizzard's positions.")
        S:DependsOn(S:Dropdown("Alert growth", GROW, H.Get(ref, "alertGrowth"), H.Set(ref, "alertGrowth")), custom)
        S:DependsOn(S:Slider("Alert offset Y", -100, 100, 1, H.Get(ref, "alertYOffset"), H.Set(ref, "alertYOffset"),
            "Distance of the first alert to its element.", W.PX), custom)
        S:DependsOn(S:Slider("Alert spacing", 0, 30, 1, H.Get(ref, "alertSpacing"), H.Set(ref, "alertSpacing"),
            "Gap between two alerts.", W.PX), custom)
        S:DependsOn(S:Dropdown("Toast growth", GROW, H.Get(ref, "toastGrowth"), H.Set(ref, "toastGrowth"),
            "Event toasts (level up, new zone, scenario stages)."), custom)
        S:DependsOn(S:Slider("Toast offset Y", -100, 100, 1, H.Get(ref, "toastYOffset"), H.Set(ref, "toastYOffset"),
            "Distance of the event toasts to their element.", W.PX), custom)
        S:DependsOn(S:Button(nil, "Open Edit Mode", function() if GUI.SetUnlocked then GUI:SetUnlocked(true) end end), custom)
    end,
})

-- Edit Mode "Elements" list: both elements follow "Custom position"
if US.OptionalElement then
    local function GetCustom(db) return db.customPosition end
    local function SetCustom(db, on) db.customPosition = on end
    US:OptionalElement("alerts", { key = ALERT_MOVER, label = "Alerts", get = GetCustom, set = SetCustom,
        desc = "Achievement / loot alerts at an own position (Alerts & Toasts > Custom position; switches the Toasts too)." })
    US:OptionalElement("alerts", { key = TOAST_MOVER, label = "Toasts", get = GetCustom, set = SetCustom,
        desc = "Level up / zone / scenario toasts at an own position (Alerts & Toasts > Custom position; switches the Alerts too)." })
end
