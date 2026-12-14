-------------------------------------------------------------------------------
-- GravityUI - Tooltip: style + health bar
--
-- Style: Blizzard's NineSlice art is faded (alpha 0, never hidden or
-- re-laid), our flat background + pixel border are plain textures created
-- on the tooltip (BACKGROUND / BORDER layers, below the text), so no
-- backdrop mixin and no Lua field of the tooltip is touched. Fonts go
-- through the font override chain (T:ApplyTextFont) line by line.
-- Embedded tooltips (inside another tooltip) and third-party tooltips that
-- draw their own background are skipped.
--
-- Health bar: GameTooltip.StatusBar is re-anchored, sized, textured and
-- colored; "hide" sets alpha 0 (Blizzard keeps showing / feeding it). The
-- original anchors / height / texture are captured first and restored when
-- the module is turned off.
-------------------------------------------------------------------------------
local _, GUI = ...
local TT = GUI:GetModule("Tooltip")
if not TT then return end

local U = GUI.Utils
local T = GUI.Theme
local pcall, ipairs, pairs, max = pcall, ipairs, pairs, math.max

local S = {}
TT.Style = S

local known = U.WeakTable()          -- tooltip -> true (seen by Apply)
local styled = U.WeakTable()         -- tooltip -> true (Blizzard art faded by us)
local scaled = U.WeakTable()         -- tooltip -> true (scale set by us)
local eligible = U.WeakTable()       -- tooltip -> true / false (static checks)
local borderOverride = U.WeakTable() -- tooltip -> { r, g, b }
local skinned = U.WeakTable()        -- tooltip -> style generation of its last Skin

-- bumped by RefreshAll (settings / theme / colors / pixel scale): a tooltip
-- is skinned once per generation and show (OnHide drops its stamp)
local gen = 1

-- tooltip-level art of Blizzard's tooltips (besides the NineSlice)
local ART_KEYS = { "TopOverlay", "BottomOverlay", "Background", "Glow" }
local ART_NINESLICE = { "TopOverlay", "BottomOverlay" }

local function SetArtAlpha(tt, a)
    local ns = tt.NineSlice
    if ns and ns.SetAlpha then
        ns:SetAlpha(a)
        for _, k in ipairs(ART_NINESLICE) do
            local r = ns[k]
            if r and r.SetAlpha then r:SetAlpha(a) end
        end
    end
    for _, k in ipairs(ART_KEYS) do
        local r = tt[k]
        if type(r) == "table" and r.SetAlpha then r:SetAlpha(a) end
    end
end

-- inside another tooltip (e.g. the item box of a quest reward tooltip)
local function IsEmbedded(tt)
    local p = TT.Call(tt.GetParent, tt)
    for _ = 1, 3 do
        if not p or TT.Forbidden(p) then return false end
        if TT.Call(p.IsObjectType, p, "GameTooltip") then return true end
        p = TT.Call(p.GetParent, p)
    end
    return false
end

-- third-party tooltips that manage their own background (prevents a double
-- background; walks the parents because they embed sub tooltips)
local function IsThirdParty(tt)
    local f = tt
    for _ = 1, 5 do
        if not f or TT.Forbidden(f) then break end
        local n = TT.PlainString(TT.Call(f.GetName, f))
        if n and n:find("WQT_", 1, true) then return true end
        f = TT.Call(f.GetParent, f)
    end
    return false
end

function S:Eligible(tt)
    local e = eligible[tt]
    if e == nil then
        e = not IsEmbedded(tt) and not IsThirdParty(tt)
        eligible[tt] = e
    end
    if not e then return false end
    if TT:DB().styleAll then return true end
    return tt == GameTooltip or tt == _G.ShoppingTooltip1 or tt == _G.ShoppingTooltip2
end

function S:BorderColor(tt)
    local o = borderOverride[tt]
    if o then return o[1], o[2], o[3], 1 end
    local db = TT:DB()
    if db.useThemeColor then
        local r, g, b = T:Accent()
        return r, g, b, 1
    end
    local c = db.borderColor or { 0, 0, 0, 1 }
    return c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 1
end

function S:Skin(tt)
    if skinned[tt] == gen and styled[tt] then return end
    local db = TT:DB()
    SetArtAlpha(tt, 0)
    styled[tt] = true
    local d = GUI:GetBackdrop(tt) or GUI:CreateBackdrop(tt)
    local c = db.bgColor or { 0, 0, 0, 1 }
    GUI:SetBackdropColor(tt, c[1] or 0, c[2] or 0, c[3] or 0, db.bgAlpha or 0.6)
    d.bg:Show()
    GUI:SetBorderSize(tt, db.borderSize or 1)
    GUI:SetBorderColor(tt, self:BorderColor(tt))
    skinned[tt] = gen
end

-- the next Apply skins the tooltip again (hidden / restored)
function S:Invalidate(tt)
    if tt then skinned[tt] = nil end
end

function S:Restore(tt)
    if TT.Forbidden(tt) then return end
    if GUI.is122 and not TT.Usable(tt) then return end   -- 12.2: protected in combat
    skinned[tt] = nil
    if styled[tt] then
        SetArtAlpha(tt, 1)
        styled[tt] = nil
    end
    local d = GUI:GetBackdrop(tt)
    if d then
        d.bg:Hide()
        for _, t in pairs(d.border) do t:Hide() end
    end
    if scaled[tt] then
        tt:SetScale(1)
        scaled[tt] = nil
    end
end

function S:Scale(tt, scale)
    scale = scale or 1
    if scale == 1 and not scaled[tt] then return end
    local cur = TT.PlainNumber(TT.Call(tt.GetScale, tt))
    if cur and math.abs(cur - scale) > 0.001 then tt:SetScale(scale) end
    scaled[tt] = scale ~= 1 or nil
end

-- the font a line already has (Blizzard re-sets line fonts on rebuilds):
-- SetFont only when it differs from the wanted one
local function HasFont(fs, path, size, flags, shadow)
    local ok, p, s, f = pcall(fs.GetFont, fs)
    if not ok or p ~= path or (f or "") ~= flags then return false end
    if type(s) ~= "number" or type(size) ~= "number" or math.abs(s - size) > 0.01 then return false end
    local ox, oy = fs:GetShadowOffset()
    if shadow then
        if ox ~= 1 or oy ~= -1 then return false end
        local _, _, _, a = fs:GetShadowColor()
        return type(a) == "number" and math.abs(a - 0.85) < 0.01
    end
    return ox == 0 and oy == 0
end

local function LineFont(fs, cfg, path, size, flags, shadow)
    if not fs or HasFont(fs, path, size, flags, shadow) then return end
    pcall(T.ApplyTextFont, T, fs, cfg)
end

function S:Fonts(tt)
    local db = TT:DB()
    local fonts = db.fonts or {}
    local n = TT.NumLines(tt)
    if n <= 0 then return end
    local shadow = T:Get().fontShadow and true or false
    -- wanted fonts (same chain as T:ApplyTextFont(fs, cfg)), resolved once
    local hc, tc = fonts.header or {}, fonts.text or {}
    local hp, hs, hf = T:Font(hc.size, T:OutlineFlag(hc.outline), hc.font)
    local tp, ts, tf = T:Font(tc.size, T:OutlineFlag(tc.outline), tc.font)
    hf, tf = hf or "", tf or ""
    for i = 1, n do
        local cfg = (i == 1) and fonts.header or fonts.text
        local l, r = TT.Line(tt, i), TT.Line(tt, i, true)
        if i == 1 then
            LineFont(l, cfg, hp, hs, hf, shadow)
            LineFont(r, cfg, hp, hs, hf, shadow)
        else
            LineFont(l, cfg, tp, ts, tf, shadow)
            LineFont(r, cfg, tp, ts, tf, shadow)
        end
    end
end

-- fonts only (lines added by our post-calls; the skin is already done by
-- the all-types post-call / OnShow)
function S:ApplyFonts(tt)
    if not TT:IsEnabled() or not tt or TT.Forbidden(tt) then return end
    if not self:Eligible(tt) then return end
    if TT:DB().fontOverride then self:Fonts(tt) end
end

function S:Apply(tt)
    if not TT:IsEnabled() or not tt or TT.Forbidden(tt) then return end
    if GUI.is122 and not TT.Usable(tt) then return end   -- 12.2: protected in combat
    known[tt] = true
    if not self:Eligible(tt) then
        if styled[tt] or scaled[tt] then self:Restore(tt) end
        return
    end
    local db = TT:DB()
    if db.customStyle then
        self:Skin(tt)
    elseif styled[tt] or GUI:GetBackdrop(tt) then
        self:Restore(tt)
    end
    self:Scale(tt, db.scale)
    if db.fontOverride then self:Fonts(tt) end
end

-- per-build border color (class / reaction of a unit, item quality)
function S:SetBorderOverride(tt, r, g, b)
    if not (TT.PlainNumber(r) and TT.PlainNumber(g) and TT.PlainNumber(b)) then return end
    borderOverride[tt] = { r, g, b }
    if styled[tt] then GUI:SetBorderColor(tt, r, g, b, 1) end
end

function S:ResetBorder(tt)
    if not borderOverride[tt] then return end
    borderOverride[tt] = nil
    if styled[tt] and not TT.Forbidden(tt) then GUI:SetBorderColor(tt, self:BorderColor(tt)) end
end

function S:RefreshAll()
    gen = gen + 1
    wipe(eligible)
    for tt in pairs(known) do
        if not TT.Forbidden(tt) then self:Apply(tt) end
    end
end

function S:RestoreAll()
    for tt in pairs(known) do self:Restore(tt) end
end

-------------------------------------------------------------------------------
-- Health bar
-------------------------------------------------------------------------------
local HB = {}
TT.Health = HB

local DEFAULT_BAR_TEXTURE = "Interface\\TargetingFrame\\UI-TargetingFrame-BarFill"

function HB:Bar()
    local tt = GameTooltip
    if not tt or TT.Forbidden(tt) then return nil end
    local bar = tt.StatusBar or _G.GameTooltipStatusBar
    if not bar or TT.Forbidden(bar) then return nil end
    return bar
end

function HB:Capture(bar)
    if self.orig then return end
    local o = { points = {}, height = TT.PlainNumber(TT.Call(bar.GetHeight, bar)) }
    local n = TT.PlainNumber(TT.Call(bar.GetNumPoints, bar)) or 0
    for i = 1, n do o.points[i] = { bar:GetPoint(i) } end
    local tex = TT.Call(bar.GetStatusBarTexture, bar)
    o.texture = tex and TT.Call(tex.GetTexture, tex) or nil
    self.orig = o
end

function HB:Texture()
    local name = TT:DB().healthBarTexture
    if not name or name == "" then return T:Statusbar() end
    return GUI.Media:Statusbar(name)
end

local function Extras(self, bar)
    if not self.bg then
        self.bg = bar:CreateTexture(nil, "BACKGROUND", nil, -8)
        self.bg:SetAllPoints(bar)
        self.bg:SetTexture(GUI.Media.tex.white)
    end
    if not self.border then
        local f = CreateFrame("Frame", nil, bar)
        f:SetAllPoints(bar)
        GUI:CreateBackdrop(f)
        GUI:SetBackdropColor(f, 0, 0, 0, 0)
        self.border = f
    end
    if not self.textFrame then
        local f = CreateFrame("Frame", nil, bar)
        f:SetAllPoints(bar)
        self.text = f:CreateFontString(nil, "OVERLAY")
        self.textFrame = f
    end
    local lvl = TT.PlainNumber(TT.Call(bar.GetFrameLevel, bar)) or 1
    self.border:SetFrameLevel(lvl + 1)
    self.textFrame:SetFrameLevel(lvl + 2)
end

function HB:ShowExtras(shown)
    if self.bg then self.bg:SetShown(shown) end
    if self.border then self.border:SetShown(shown) end
    if self.textFrame then self.textFrame:SetShown(shown) end
end

function HB:Layout()
    if not TT:IsEnabled() then return end
    local bar = self:Bar()
    if not bar then return end
    -- 12.2: the bar belongs to GameTooltip (protected in combat while owned
    -- by a secure button): laid out again with the next Refresh
    if GUI.is122 and not (TT.Usable(GameTooltip) and TT.Usable(bar)) then return end
    self:Capture(bar)
    self.active = true
    local db = TT:DB()
    if db.hideHealthBar then
        bar:SetAlpha(0)
        self:ShowExtras(false)
        return
    end
    bar:SetAlpha(1)
    Extras(self, bar)

    local tt = GameTooltip
    local px = GUI:Pixel(tt)
    local gap = (db.healthBarGap or 0) * px
    -- with both borders shown, the bar shares the tooltip's border line
    if db.healthBarBorder and db.customStyle and (db.borderSize or 1) > 0 then
        gap = gap - (db.borderSize or 1) * px
    end
    bar:ClearAllPoints()
    if db.healthBarPos == "TOP" then
        bar:SetPoint("BOTTOMLEFT", tt, "TOPLEFT", 0, gap)
        bar:SetPoint("BOTTOMRIGHT", tt, "TOPRIGHT", 0, gap)
    else
        bar:SetPoint("TOPLEFT", tt, "BOTTOMLEFT", 0, -gap)
        bar:SetPoint("TOPRIGHT", tt, "BOTTOMRIGHT", 0, -gap)
    end
    bar:SetHeight(max(1, db.healthBarHeight or 4))
    pcall(bar.SetStatusBarTexture, bar, self:Texture())

    local bgc = db.healthBarBg or { 0, 0, 0, 0.6 }
    self.bg:SetVertexColor(bgc[1] or 0, bgc[2] or 0, bgc[3] or 0, bgc[4] or 0.6)
    self.bg:Show()
    self.border:SetShown(db.healthBarBorder and true or false)
    GUI:SetBorderColor(self.border, S:BorderColor(tt))

    local tf = db.healthTextFont or {}
    T:ApplyTextFont(self.text, tf, tf.size or 10, "OUTLINE")
    local c = tf.color or { 1, 1, 1, 1 }
    self.text:SetTextColor(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
    self.text:ClearAllPoints()
    local p = tf.point or "CENTER"
    self.text:SetPoint(p, self.textFrame, p, tf.x or 0, tf.y or 0)
    self.textFrame:Show()
    if not db.useClassColorHealth then
        local hc = db.healthColor or { 0, 1, 0, 1 }
        pcall(bar.SetStatusBarColor, bar, hc[1] or 0, hc[2] or 1, hc[3] or 0)
    end
    self:UpdateText()
end

function HB:Restore()
    self.active = false
    self.unit, self.guid = nil, nil
    local bar = self:Bar()
    if not bar then return end
    if GUI.is122 and not (TT.Usable(GameTooltip) and TT.Usable(bar)) then return end   -- 12.2: protected in combat
    self:ShowExtras(false)
    local o = self.orig
    if o then
        if #o.points > 0 then
            bar:ClearAllPoints()
            for _, pt in ipairs(o.points) do pcall(bar.SetPoint, bar, unpack(pt)) end
        end
        if o.height and o.height > 0 then bar:SetHeight(o.height) end
        pcall(bar.SetStatusBarTexture, bar, o.texture or DEFAULT_BAR_TEXTURE)
    end
    pcall(bar.SetStatusBarColor, bar, 0, 1, 0)
    bar:SetAlpha(1)
end

-- called by the unit post-call with the resolved colors
function HB:SetUnit(unit, guid, r, g, b)
    if not self.active then return end
    self.unit = TT.PlainString(unit)
    self.guid = TT.PlainString(guid)
    local bar = self:Bar()
    if not bar then return end
    local db = TT:DB()
    if db.useClassColorHealth and r then
        pcall(bar.SetStatusBarColor, bar, r, g, b)
    elseif not db.useClassColorHealth then
        local hc = db.healthColor or { 0, 1, 0, 1 }
        pcall(bar.SetStatusBarColor, bar, hc[1] or 0, hc[2] or 1, hc[3] or 0)
    end
    self:UpdateText()
end

function HB:Token()
    if self.guid and UnitTokenFromGUID then
        local tok = TT.PlainString(TT.Call(UnitTokenFromGUID, self.guid))
        if tok then return tok end
    end
    return self.unit
end

-- health values may be secret: they only travel through SetFormattedText
local function FormatHealth(fs, mode, unit)
    local curve = CurveConstants and CurveConstants.ScaleTo100
    if mode == "PERCENT" then
        fs:SetFormattedText("%d%%", UnitHealthPercent(unit, true, curve))
    elseif mode == "CURRENT" then
        fs:SetFormattedText("%s", AbbreviateNumbers(UnitHealth(unit)))
    else
        fs:SetFormattedText("%s | %d%%", AbbreviateNumbers(UnitHealth(unit)), UnitHealthPercent(unit, true, curve))
    end
end

function HB:UpdateText()
    local fs = self.text
    if not fs then return end
    local db = TT:DB()
    local mode = db.healthText or "NONE"
    if not self.active or db.hideHealthBar or mode == "NONE" then fs:Hide() return end
    local unit = self:Token()
    if not unit then fs:Hide() return end
    if TT.PlainBool(TT.Call(UnitIsDeadOrGhost, unit)) then
        fs:SetText(DEAD or "Dead")
        fs:Show()
        return
    end
    local ok = pcall(FormatHealth, fs, mode, unit)
    fs:SetShown(ok)
end

local hbHooked = false
local lastText, textPending = 0, false
function HB:InstallHooks()
    if hbHooked then return end
    local bar = self:Bar()
    if not bar then return end
    hbHooked = true
    -- fires on every health change (each frame while the game drives a
    -- secret value): throttled to 10 updates per second
    bar:HookScript("OnValueChanged", function()
        if not (HB.active and HB.unit) then return end
        local now = GetTime()
        if now - lastText < 0.1 then
            if not textPending then          -- trailing update (e.g. the killing blow)
                textPending = true
                C_Timer.After(0.1, function()
                    textPending = false
                    lastText = GetTime()
                    HB:UpdateText()
                end)
            end
            return
        end
        lastText = now
        HB:UpdateText()
    end)
    GameTooltip:HookScript("OnHide", function()
        HB.unit, HB.guid = nil, nil
        if HB.text then HB.text:Hide() end
    end)
end
