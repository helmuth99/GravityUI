-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: Tracking Bars
--   Own StatusBars mirroring Blizzard's (parked) Tracked Bars viewer. The
--   tracked spells are chosen in Blizzard's Cooldown Manager; every active
--   viewer item is paired one-to-one (in Blizzard's order) with one of our
--   bars, which copies min / max / value and the texts. Secret values flow
--   straight from Blizzard's widgets into ours, never through Lua math.
-- Idle sleeper: the per-frame mirror only runs while something is active.
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local issecretvalue = CDM.issecretvalue
local U = GUI.Utils
local T = GUI.Theme

local MOVER = "CDM_TrackingBars"
local SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"
local TB = { bars = {}, items = {}, bound = {} }
CDM.TB = TB

local function DB() return CDM.db.tracking end

-------------------------------------------------------------------------------
-- Blizzard bar item regions (weak cache, never fields on their frames)
-------------------------------------------------------------------------------
local regionCache = U.WeakTable()

local function Regions(item)
    local r = regionCache[item]
    if r then return r end
    r = {}
    local ok = pcall(function()
        local bar = item.Bar
        r.bar = bar
        r.name = bar and bar.Name
        r.time = bar and bar.Duration
        if bar and (not r.name or not r.time) then
            local found = {}
            for _, rg in ipairs({ bar:GetRegions() }) do
                if rg.GetObjectType and rg:GetObjectType() == "FontString" then found[#found + 1] = rg end
            end
            r.name = r.name or found[1]
            r.time = r.time or found[2]
        end
        local icon = item.Icon
        if icon then
            r.icon = (icon.Icon and icon.Icon.GetTexture) and icon.Icon or (icon.GetTexture and icon) or nil
            r.stacks = icon.Applications
        end
        r.fill = bar and bar.GetStatusBarTexture and bar:GetStatusBarTexture()
    end)
    if not ok then r = {} end
    regionCache[item] = r
    return r
end

local function IsActive(item)
    if item.IsActive then
        local ok, v = pcall(item.IsActive, item)
        if ok then
            if issecretvalue(v) then return true end
            return v and true or false
        end
    end
    local ok, v = pcall(item.IsShown, item)
    if not ok or issecretvalue(v) then return true end
    return v and true or false
end

local function GetField(t, k) return t[k] end

local function LayoutIndexOf(item)
    local ok, v = pcall(GetField, item, "layoutIndex")   -- hoisted getter: no closure per read
    if ok and not issecretvalue(v) and type(v) == "number" then return v end
    return 999
end

-------------------------------------------------------------------------------
-- Our bars
-------------------------------------------------------------------------------
local function TextureFile()
    local name = DB().texture
    if name and name ~= "" then return GUI.Media:Statusbar(name) end
    return T:Statusbar()
end

local function BarColor()
    local db = DB()
    if db.colorMode == "auto" then return nil end
    return CDM:ResolveColor(db.colorMode, db.color)
end

local function NewBar(parent)
    local b = CreateFrame("Frame", nil, parent)
    b:EnableMouse(false)
    b.iconFrame = CreateFrame("Frame", nil, b)
    GUI:CreateBackdrop(b.iconFrame)
    b.icon = b.iconFrame:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints(b.iconFrame)
    b.sb = CreateFrame("StatusBar", nil, b)
    GUI:CreateBackdrop(b.sb)
    b.sb:SetMinMaxValues(0, 1)
    b.sb:SetValue(0)
    local over = CreateFrame("Frame", nil, b)
    over:SetAllPoints(b)
    over:SetFrameLevel(b.sb:GetFrameLevel() + 4)
    b.spark = over:CreateTexture(nil, "OVERLAY")
    b.spark:SetTexture(SPARK)
    b.spark:SetBlendMode("ADD")
    b.name = over:CreateFontString(nil, "OVERLAY")
    b.name:SetFontObject(GameFontHighlightSmall)   -- a font must exist before any SetText
    b.name:SetWordWrap(false)
    b.time = over:CreateFontString(nil, "OVERLAY")
    b.time:SetFontObject(GameFontHighlightSmall)   -- a font must exist before any SetText
    b.stacks = over:CreateFontString(nil, "OVERLAY")
    b.stacks:SetFontObject(GameFontHighlightSmall)   -- a font must exist before any SetText
    b:Hide()
    return b
end

local function StyleBar(b)
    local db = DB()
    local w, h = db.width, db.height
    local px = GUI:Pixel(UIParent)
    b:SetSize(w, h)
    local iconOn = db.icon.show
    local gap = iconOn and px * 2 or 0
    b.iconFrame:ClearAllPoints()
    b.sb:ClearAllPoints()
    if iconOn then
        b.iconFrame:SetSize(h, h)
        b.iconFrame:Show()
        if db.icon.side == "RIGHT" then
            b.iconFrame:SetPoint("RIGHT", b, "RIGHT")
            b.sb:SetPoint("TOPLEFT", b, "TOPLEFT")
            b.sb:SetPoint("BOTTOMRIGHT", b.iconFrame, "BOTTOMLEFT", -gap, 0)
        else
            b.iconFrame:SetPoint("LEFT", b, "LEFT")
            b.sb:SetPoint("TOPLEFT", b.iconFrame, "TOPRIGHT", gap, 0)
            b.sb:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT")
        end
    else
        b.iconFrame:Hide()
        b.sb:SetAllPoints(b)
    end
    local z = db.icon.zoom or 0.08
    b.icon:SetTexCoord(z, 1 - z, z, 1 - z)

    b.sb:SetStatusBarTexture(TextureFile())
    local r, g, bl = BarColor()
    if r then b.sb:SetStatusBarColor(r, g, bl, 1) end
    local br, bg, bb, ba
    if db.bgMode == "custom" then
        br, bg, bb, ba = db.bgColor[1], db.bgColor[2], db.bgColor[3], db.bgColor[4]
    else
        br, bg, bb = T:Color("bg")
        ba = db.bgColor[4] or 0.5
    end
    GUI:SetBackdropColor(b.sb, br, bg, bb, ba or 0.5)
    local bsz = db.border.size or 1
    local cr, cg, cb = CDM:ResolveColor(db.border.colorMode, db.border.color)
    for _, f in ipairs({ b.sb, b.iconFrame }) do
        GUI:SetBorderSize(f, bsz)
        GUI:SetBorderColor(f, cr, cg, cb, 1)
    end
    GUI:SetBackdropColor(b.iconFrame, 0, 0, 0, 1)

    local sp = db.spark
    b.spark:SetShown(sp.show and true or false)
    b.spark:SetSize(math.max(6, h * 0.5), h * 1.7)
    b.spark:SetVertexColor(sp.color[1], sp.color[2], sp.color[3], sp.color[4] or 1)
    b.spark:ClearAllPoints()
    b.spark:SetPoint("CENTER", b.sb:GetStatusBarTexture(), "RIGHT", 0, 0)

    local function Txt(fs, cfg, anchor, justify)
        CDM:ApplyFont(fs, cfg)
        fs:ClearAllPoints()
        fs:SetPoint(cfg.point or justify, anchor, cfg.point or justify, cfg.x or 0, cfg.y or 0)
        fs:SetShown(cfg.show and true or false)
    end
    Txt(b.name, db.nameText, b.sb, "LEFT")
    -- width from the settings, not from b.sb:GetWidth(): a freshly anchored
    -- bar reports 0 until the next layout pass, which cut names to "D..."
    local barW = w - (iconOn and (h + gap) or 0)
    local timeRoom = (db.timeText.show and math.max(28, (db.timeText.size or 12) * 3)) or 6
    b.name:SetWidth(math.max(20, barW - math.abs(db.nameText.x or 0) - timeRoom))
    b.name:SetJustifyH("LEFT")
    Txt(b.time, db.timeText, b.sb, "RIGHT")
    Txt(b.stacks, db.stackText, iconOn and b.iconFrame or b.sb, "CENTER")
end

-------------------------------------------------------------------------------
-- Container + layout
-------------------------------------------------------------------------------
local function GrowPoint()
    return DB().grow == "UP" and "BOTTOM" or "TOP"
end

function TB:Layout(n)
    local db = DB()
    local c = self.container
    if not c then return end
    local point = GrowPoint()
    local holder = GUI:GetMover(MOVER)
    c:ClearAllPoints()
    c:SetPoint(point, holder, point, 0, 0)
    local step = db.height + db.spacing
    for i, b in ipairs(self.bars) do
        b:ClearAllPoints()
        if point == "TOP" then
            b:SetPoint("TOP", c, "TOP", 0, -(i - 1) * step)
        else
            b:SetPoint("BOTTOM", c, "BOTTOM", 0, (i - 1) * step)
        end
    end
    local count = math.max(n, 1)
    local H = count * step - db.spacing
    c:SetSize(db.width, H)
    if self.lastW ~= db.width or self.lastH ~= H then
        self.lastW, self.lastH = db.width, H
        GUI:SetMoverSize(MOVER, db.width, H)
    end
    if self.lastPoint ~= point then
        self.lastPoint = point
        CDM:EnsureMoverPoint(nil, MOVER, point)
    end
end

local function Bar(i)
    local b = TB.bars[i]
    if not b then
        b = NewBar(TB.container)
        TB.bars[i] = b
        StyleBar(b)
        TB.layoutDirty = true
    end
    return b
end

-------------------------------------------------------------------------------
-- Mirror
--   bar values: up to 30 Hz (every frame before) - and only on content ticks
--   (4 Hz) while a bar moves less than half a pixel per content tick (long
--   buffs; measured from plain values only, secret values always count as
--   moving); time text 10 Hz; name / icon / stacks / color on content ticks.
--   A content tick (UNIT_AURA, viewer layout, rebinding, every 0.25 s)
--   always mirrors everything at once.
-------------------------------------------------------------------------------
local BAR_STEP, TEXT_STEP, CONTENT_STEP = 1 / 30, 0.1, 0.25

local function SetColorFrom(sb, fill) sb:SetStatusBarColor(fill:GetVertexColor()) end

local function MirrorBar(b, r, now)
    local src = r.bar
    if not src then return end
    local mn, mx = src:GetMinMaxValues()
    local v = src:GetValue()
    -- 12.2: a bar takes only plain values or tagged secrets: anything else full
    local BV = GUI.Compat.BarValue
    if BV(mn) == nil or BV(mx) == nil or BV(v) == nil then
        b.sb:SetMinMaxValues(0, 1)
        b.sb:SetValue(1)
        b.slow, b.lastV = nil, nil
        return
    end
    pcall(b.sb.SetMinMaxValues, b.sb, mn, mx)
    pcall(b.sb.SetValue, b.sb, v)
    -- movement speed (px / s) from plain samples at least 0.2 s apart (robust
    -- against a source that itself updates in steps)
    if issecretvalue(mn) or issecretvalue(mx) or issecretvalue(v) or type(v) ~= "number"
        or type(mn) ~= "number" or type(mx) ~= "number" or mx <= mn then
        b.slow, b.lastV = nil, nil
        return
    end
    local lv, lt = b.lastV, b.lastT
    if not lv or now < lt then
        b.lastV, b.lastT, b.slow = v, now, nil
        return
    end
    if now - lt < 0.2 then return end
    b.lastV, b.lastT = v, now
    local pxPerSec = math.abs(v - lv) / (now - lt) / (mx - mn) * (DB().width or 200)
    b.slow = pxPerSec * CONTENT_STEP < 0.5 or nil
end

local function MirrorText(b, r)
    if r.time and DB().timeText.show then pcall(b.time.SetText, b.time, r.time:GetText()) end
end

local function Mirror(b, item, now)
    local r = Regions(item)
    MirrorBar(b, r, now)
    MirrorText(b, r)
    if r.name then pcall(b.name.SetText, b.name, r.name:GetText()) end
    if r.icon then pcall(b.icon.SetTexture, b.icon, r.icon:GetTexture()) end
    if r.stacks then pcall(b.stacks.SetText, b.stacks, r.stacks:GetText()) end
    if DB().colorMode == "auto" and r.fill then
        pcall(SetColorFrom, b.sb, r.fill)
    end
end

local driver = CreateFrame("Frame")
driver:Hide()
local idle, contentT, barT, textT = 0, 0, 0, 0

local itemHooked = U.WeakTable()
local function OnItemActiveChanged() CDM:WakeTracking() end

-- sort keys read once per collect (not per comparison)
local sortLI = setmetatable({}, { __mode = "k" })
local function ByLayoutIndex(a, b) return sortLI[a] < sortLI[b] end

local function Collect()
    local items = TB.items
    wipe(items)
    TB.activeCount = 0
    local v = CDM:Viewer(CDM.BUFFBAR_VIEWER)
    local pool = v and v.itemFramePool
    if not pool or not pool.EnumerateActive then return items end
    local showInactive = DB().showInactive
    local nActive = 0
    for item in pool:EnumerateActive() do
        if not itemHooked[item] and item.OnActiveStateChanged then
            itemHooked[item] = true
            hooksecurefunc(item, "OnActiveStateChanged", OnItemActiveChanged)
        end
        local active = IsActive(item)
        if active then nActive = nActive + 1 end
        if showInactive or active then
            items[#items + 1] = item
            sortLI[item] = LayoutIndexOf(item)
        end
    end
    TB.activeCount = nActive
    table.sort(items, ByLayoutIndex)
    return items
end

local function Tick(_, elapsed)
    if not TB.container or not TB.container:IsShown() then driver:Hide() return end
    -- 12.2: Blizzard's bars refuse our reads while auras are secret: ours keep
    -- what they show, full and without a timer, and sleep until the lift
    if CDM.is122 and CDM:ItemsLocked() then
        CDM:OweLift()
        for i = 1, (TB.shownCount or 0) do
            local b = TB.bars[i]
            if b then
                b.sb:SetMinMaxValues(0, 1)
                b.sb:SetValue(1)
                b.time:SetText("")
                b.slow, b.lastV = nil, nil
            end
        end
        wipe(TB.bound)
        driver:Hide()
        return
    end
    contentT = contentT + elapsed
    barT = barT + elapsed
    textT = textT + elapsed
    local content = contentT >= CONTENT_STEP or TB.contentDirty
    if content then
        contentT = 0
        TB.contentDirty = nil
        Collect()
    end
    local doBar = content or barT >= BAR_STEP
    local doText = content or textT >= TEXT_STEP
    if doBar then barT = 0 end
    if doText then textT = 0 end
    local items = TB.items
    local n = #items
    if doBar or doText then
        local now = GetTime()
        for i = 1, n do
            local b = Bar(i)
            local item = items[i]
            local rebound = TB.bound[i] ~= item
            if rebound then
                TB.bound[i] = item
                b.slow, b.lastV = nil, nil
            end
            if not b:IsShown() then b:Show() end
            if content or rebound then
                Mirror(b, item, now)
            else
                local r = Regions(item)
                if doBar and not b.slow then MirrorBar(b, r, now) end
                if doText then MirrorText(b, r) end
            end
        end
    end
    if content then
        for i = n + 1, #TB.bars do
            if TB.bars[i]:IsShown() then TB.bars[i]:Hide() end
            TB.bound[i] = nil
        end
    end
    if n ~= TB.shownCount or TB.layoutDirty then
        TB.shownCount = n
        TB.layoutDirty = nil
        TB:Layout(n)
    end
    -- only inactive bars left ("show inactive"): mirrored once, then sleep;
    -- UNIT_AURA / OnActiveStateChanged / Acquire wake the driver again
    if n == 0 or (TB.activeCount or 0) == 0 then
        idle = idle + elapsed
        if idle > 0.5 then driver:Hide() end
    else
        idle = 0
    end
end
driver:SetScript("OnUpdate", Tick)

function CDM:WakeTracking()
    if not TB.container or not self:TrackingEnabled() or TB.preview then return end
    TB.contentDirty = true
    idle = 0
    driver:Show()
end

-------------------------------------------------------------------------------
-- Edit Mode preview (sample bars so the mover has a size and styles show)
-------------------------------------------------------------------------------
local function ShowPreview()
    TB.preview = true
    driver:Hide()
    local n = 3
    for i = 1, n do
        local b = Bar(i)
        b.sb:SetMinMaxValues(0, 1)
        b.sb:SetValue(1 - i * 0.25)
        b.name:SetText("Aura Timer " .. i)
        b.time:SetText(("%d.%d"):format(10 - i * 3, i))
        b.stacks:SetText(i == 2 and "3" or "")
        b.icon:SetTexture(134400)
        b:Show()
    end
    for i = n + 1, #TB.bars do TB.bars[i]:Hide() end
    TB.shownCount = n
    TB:Layout(n)
end

-------------------------------------------------------------------------------
-- Setup / refresh
-------------------------------------------------------------------------------
function CDM:RefreshTrackingVisibility()
    local c = TB.container
    if not c then return end
    local db = DB()
    local show = self:TrackingEnabled()
    if show and not GUI:IsUnlocked() then
        if db.visibility == "hidden" then show = false
        elseif db.visibility == "combat" and not self.inCombat then show = false
        elseif db.visibility == "nocombat" and self.inCombat then show = false end
    end
    c:SetShown(show)
    c:SetAlpha(db.alpha or 1)
    GUI:SetMoverEnabled(MOVER, self:TrackingEnabled())
    if show then self:WakeTracking() end
end

function CDM:RefreshTracking()
    if not TB.container then return end
    for _, b in ipairs(TB.bars) do StyleBar(b) end
    TB.layoutDirty = true
    TB.lastPoint = nil
    if GUI:IsUnlocked() and self:TrackingEnabled() then
        ShowPreview()
    else
        if TB.preview then
            TB.preview = nil
            for _, b in ipairs(TB.bars) do b:Hide() end
            wipe(TB.bound)
            TB.shownCount = nil
        end
    end
    if self:TrackingEnabled() then self:ParkBuffBarViewer() end
    self:RefreshTrackingVisibility()
    TB:Layout(TB.shownCount or 0)
end

local Events = {}
function CDM:SetupTracking()
    if TB.container then return end
    local holder = GUI:CreateMover(MOVER, "Aura Timers", DB().width, DB().height, { "TOP", "CENTER", -300, -170 })
    local c = CreateFrame("Frame", nil, UIParent)
    c:SetFrameStrata("MEDIUM")
    c:EnableMouse(false)
    c:SetPoint(GrowPoint(), holder, GrowPoint())
    c:SetSize(DB().width, DB().height)
    TB.container = c
    if self.TrackingEditTabs then GUI:SetMoverSettings(MOVER, self:TrackingEditTabs()) end

    local wake = function() CDM:WakeTracking() end
    GUI:RegisterUnitEvent("UNIT_AURA", Events, wake, "player")
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", Events, wake, "player")
    GUI:RegisterEvent("PLAYER_REGEN_DISABLED", Events, wake)
    GUI:RegisterEvent("PLAYER_TARGET_CHANGED", Events, wake)
    GUI:RegisterEvent("PLAYER_ENTERING_WORLD", Events, function() C_Timer.After(1, wake) end)
    self:RefreshTracking()
end

CDM.broken = nil
