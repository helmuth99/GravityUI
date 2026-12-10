-------------------------------------------------------------------------------
-- GravityUI - Tooltip: Edit Mode element + preview
-- The element "Tooltip" is the corner the game tooltip is attached to (anchor
-- mode "Edit Mode position"; the fallback of the Damage Meter modes). In Edit
-- Mode - or with the options' Preview
-- switch - a sample tooltip drawn with the current settings sits in it, so
-- position, growth, style, fonts and health bar can be judged at once.
-- The sample is an own frame (never the real GameTooltip).
-------------------------------------------------------------------------------
local _, GUI = ...
local TT = GUI:GetModule("Tooltip")
if not TT then return end

local U = GUI.Utils
local T = GUI.Theme
local max, ipairs = math.max, ipairs

local P = {}
TT.Preview = P

local PAD, GAP = 8, 2

function P:Build()
    if self.holder then return end
    self.holder = GUI:CreateMover(TT.MOVER, "Tooltip", 220, 120, { "BOTTOMRIGHT", "BOTTOMRIGHT", -10, 85 })
    if TT.EditTabs then GUI:SetMoverSettings(TT.MOVER, TT:EditTabs()) end

    local f = CreateFrame("Frame", nil, self.holder)
    f:SetFrameStrata("HIGH")
    f:Hide()
    GUI:CreateBackdrop(f)
    f.lines = {}
    local bar = CreateFrame("StatusBar", nil, f)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0.72)
    local bg = bar:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints(bar)
    bg:SetTexture(GUI.Media.tex.white)
    local border = CreateFrame("Frame", nil, bar)
    border:SetAllPoints(bar)
    border:SetFrameLevel(bar:GetFrameLevel() + 1)
    GUI:CreateBackdrop(border)
    GUI:SetBackdropColor(border, 0, 0, 0, 0)
    local textFrame = CreateFrame("Frame", nil, bar)
    textFrame:SetAllPoints(bar)
    textFrame:SetFrameLevel(bar:GetFrameLevel() + 2)
    f.bar, f.barBg, f.barBorder = bar, bg, border
    f.barText = textFrame:CreateFontString(nil, "OVERLAY")
    f.barTextFrame = textFrame
    self.frame = f
end

local function LineFS(f, i)
    local l = f.lines[i]
    if not l then
        l = { left = f:CreateFontString(nil, "ARTWORK"), right = f:CreateFontString(nil, "ARTWORK") }
        f.lines[i] = l
    end
    return l
end

-- sample content built from the current settings
local function SampleLines(db)
    local out = {}
    local function Add(left, right, color) out[#out + 1] = { left, right, color } end
    local cr, cg, cb = U.ClassColor("PRIEST")
    local name = db.showTitles and "Gravity the Patient" or "Gravity"
    if db.showAFK then name = name .. " |cffffff00" .. (CHAT_FLAG_AFK or "<AFK>") .. "|r" end
    Add(name, nil, db.classColorName and { cr, cg, cb } or { 1, 1, 1 })
    if db.showGuildInfo then
        local g = TT.Colorize("<Gravity>", db.guildmateHighlight and db.guildmateColor or db.guildColor)
        if db.showGuildRank then g = g .. " " .. TT.Colorize("[Officer]", db.rankColor) end
        Add(g)
    end
    local lvl = db.showColoredLevel and TT.Colorize("90", { 1, 1, 0 }) or "90"
    local class = db.showSpecAndClass and TT.Colorize("Holy Priest", { cr, cg, cb }) or "Priest"
    local level = db.compactLevel and (lvl .. " Night Elf " .. class)
        or ((LEVEL or "Level") .. " " .. lvl .. " Night Elf " .. class .. " (" .. (PLAYER or "Player") .. ")")
    Add(level)
    Add(FACTION_ALLIANCE or "Alliance", nil, db.showFaction and db.allianceColor or { 1, 1, 1 })
    if db.showServer then Add("|cffaaaaaaServer:|r Blackhand") end
    if db.showMount then
        local m = "|cffaaaaaaMount:|r Swift Spectral Tiger"
        if db.mountOwned then m = m .. " |TInterface\\RaidFrame\\ReadyCheck-Ready:0|t" end
        Add(m)
    end
    if db.showTarget then
        local sr, sg, sb = U.ClassColor("SHAMAN")
        Add("|cffaaaaaa" .. (TARGET or "Target") .. ":|r " .. TT.Colorize("Thrall", { sr, sg, sb }))
    end
    if db.showItemLevel then Add("|cffaaaaaaItem Level:|r 672") end
    if db.showMythicScore then Add("|cffaaaaaaM+ Score:|r |cffff8000" .. "3120|r") end
    return out
end

local function ApplyLineFont(fs, db, header)
    if db.fontOverride then
        T:ApplyTextFont(fs, header and db.fonts.header or db.fonts.text)
    else
        fs:SetFontObject(header and GameTooltipHeaderText or GameTooltipText)
    end
end

function P:Wanted()
    if not TT:IsEnabled() or not self.frame then return false end
    if GUI:IsMoverFiltered(TT.MOVER) then return false end
    if TT.preview then return true end
    return GUI:IsUnlocked() and (TT:DB().anchor == "MOVER" or TT:IsMeterAnchor())
end

function P:Refresh()
    local f = self.frame
    if not f then return end
    if not self:Wanted() then
        f:Hide()
        return
    end
    local db = TT:DB()
    local sample = SampleLines(db)

    -- lines
    local width, y = 0, -PAD
    for i, s in ipairs(sample) do
        local l = LineFS(f, i)
        ApplyLineFont(l.left, db, i == 1)
        ApplyLineFont(l.right, db, i == 1)
        l.left:SetText(s[1])
        local c = s[3]
        if c then l.left:SetTextColor(c[1] or 1, c[2] or 1, c[3] or 1) else l.left:SetTextColor(1, 1, 1) end
        l.right:SetText(s[2] or "")
        l.left:ClearAllPoints()
        l.left:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
        l.right:ClearAllPoints()
        l.right:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, y)
        l.left:Show()
        l.right:Show()
        local w = l.left:GetStringWidth() + (s[2] and (l.right:GetStringWidth() + 20) or 0)
        width = max(width, w)
        y = y - max(l.left:GetStringHeight(), 10) - GAP
    end
    for i = #sample + 1, #f.lines do
        f.lines[i].left:Hide()
        f.lines[i].right:Hide()
    end
    local w = math.ceil(width + PAD * 2)
    local h = math.ceil(-y - GAP + PAD)
    f:SetSize(w, h)

    -- background / border
    if db.customStyle then
        local c = db.bgColor or { 0, 0, 0, 1 }
        GUI:SetBackdropColor(f, c[1] or 0, c[2] or 0, c[3] or 0, db.bgAlpha or 0.6)
        GUI:SetBorderSize(f, db.borderSize or 1)
        if db.classBorder then
            GUI:SetBorderColor(f, U.ClassColor("PRIEST"))
        else
            GUI:SetBorderColor(f, TT.Style:BorderColor(f))
        end
    else
        -- approximation of Blizzard's own tooltip look
        GUI:SetBackdropColor(f, 0.03, 0.03, 0.05, 0.92)
        GUI:SetBorderSize(f, 1)
        GUI:SetBorderColor(f, 0.5, 0.5, 0.55, 1)
    end
    local scale = db.scale or 1
    f:SetScale(scale)

    -- health bar
    local bar = f.bar
    if db.hideHealthBar then
        bar:Hide()
    else
        bar:Show()
        local px = GUI:Pixel(f)
        local gap = (db.healthBarGap or 0) * px
        if db.healthBarBorder and db.customStyle and (db.borderSize or 1) > 0 then gap = gap - (db.borderSize or 1) * px end
        bar:ClearAllPoints()
        if db.healthBarPos == "TOP" then
            bar:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 0, gap)
            bar:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", 0, gap)
        else
            bar:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, -gap)
            bar:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", 0, -gap)
        end
        bar:SetHeight(max(1, db.healthBarHeight or 4))
        bar:SetStatusBarTexture(TT.Health:Texture())
        if db.useClassColorHealth then
            bar:SetStatusBarColor(U.ClassColor("PRIEST"))
        else
            local hc = db.healthColor or { 0, 1, 0, 1 }
            bar:SetStatusBarColor(hc[1] or 0, hc[2] or 1, hc[3] or 0)
        end
        local bgc = db.healthBarBg or { 0, 0, 0, 0.6 }
        f.barBg:SetVertexColor(bgc[1] or 0, bgc[2] or 0, bgc[3] or 0, bgc[4] or 0.6)
        f.barBorder:SetShown(db.healthBarBorder and true or false)
        GUI:SetBorderColor(f.barBorder, TT.Style:BorderColor(f))
        local tf = db.healthTextFont or {}
        local fs = f.barText
        if (db.healthText or "NONE") ~= "NONE" then
            T:ApplyTextFont(fs, tf, tf.size or 10, "OUTLINE")
            local c = tf.color or { 1, 1, 1, 1 }
            fs:SetTextColor(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
            fs:ClearAllPoints()
            local p = tf.point or "CENTER"
            fs:SetPoint(p, f.barTextFrame, p, tf.x or 0, tf.y or 0)
            local text = (db.healthText == "CURRENT" and "412K") or (db.healthText == "BOTH" and "412K | 72%") or "72%"
            fs:SetText(text)
            fs:Show()
        else
            fs:Hide()
        end
    end

    -- the element is as large as the sample; the tooltip attaches to its corner
    -- (meter modes: beside Damage Meter window 1 while it is shown)
    GUI:SetMoverSize(TT.MOVER, w * scale, h * scale)
    if not (TT:IsMeterAnchor() and TT:AttachToMeter(f)) then
        local corner = TT:AnchorCorner()
        f:ClearAllPoints()
        f:SetPoint(corner, self.holder, corner)
    end
    f:Show()
end
