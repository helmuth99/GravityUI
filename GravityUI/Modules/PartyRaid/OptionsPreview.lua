-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: live preview on the options page
--
-- The strip of Options.lua (page.preview) above the settings. The sample
-- frames are the plain preview / test mode frames of Preview.lua (and the
-- extra groups' sample placers): same BuildButton / LayoutButton code, same
-- fake roster, same painter - drawn into an own pool in the strip.
--   Party: the party group (5), Raid: ONE group of the raid (size tier of
--   the raid preview size), Extra Frames: 1 - 3 samples of the group, Party
--   Targets: party + targets, Auras: the chosen frame group, Buff
--   Indicators: the group the open indicator shows on.
-- Every element has a click area: hover = accent outline + tooltip, click =
-- jump to its setting (Options.lua JumpTo, like the settings search).
-- No events, no timers, no OnUpdate: refreshed by Options.lua (settings /
-- profile / theme changes) only while the window and the strip are shown.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
if not PR then return end
local T = GUI.Theme
local U = GUI.Utils
local W = GUI.Widgets

local P = { recs = {} }
local PAGE = "partyraid"

PR.OptionsPreview = {
    height = 176,
    -- General: settings for every group; Click Casting: no frame look
    skipTabs = { general = true, clickcast = true },
    -- the group label has its own mover; copying changes no look
    skipSubs = { ["raid/playergroup"] = true, ["party/copy"] = true, ["raid/copy"] = true },
    build = function(host, api) return P:Build(host, api) end,
}

-- protected call; each distinct error is reported once (refreshes run on every change)
local reported = {}
local function Step(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and not reported[tostring(err)] then
        reported[tostring(err)] = true
        geterrorhandler()(err)
    end
    return ok
end

local KIND_NAME = { party = "Party", raid = "Raid", pets = "Pets", boss = "Healable NPCs", extra = "Extra Frames",
                    cotank = "Co-Tank", targets = "Party Targets" }
local FRAME_SECTION = { party = "Party Frames", raid = "Raid Frames", pets = "Pet Frames", boss = "Healable NPCs",
                        extra = "Extra Frames", cotank = "Co-Tank Frames", targets = "Party Targets" }
local AURA_KINDS = { party = true, raid = true, extra = true, cotank = true, boss = true, pets = true }
local INDICATOR_ORDER = { "party", "raid", "extra", "cotank", "boss", "pets" }
local TEXT_SECTION = {
    name = "Name Text", level = "Level Text", health = "Health Text", health2 = "Second Health Text",
    power = "Power Text", status = "Status Text", healAbsorb = "Heal Absorb Text",
    custom1 = "Custom Text 1", custom2 = "Custom Text 2", custom3 = "Custom Text 3", custom4 = "Custom Text 4",
}
local AURA_SECTION = { debuffs = "Debuffs", bigDebuffs = "Big Debuffs", buffs = "Buffs", tile = "Debuff Tiles" }
local ICONS = {   -- d.icons key, section (= label)
    { "role", "Role Icon" }, { "leader", "Leader Icon" }, { "assist", "Leader Icon" }, { "raidMarker", "Raid Marker" },
    { "readyCheck", "Ready Check" }, { "summon", "Summon" }, { "resurrect", "Resurrection" }, { "phase", "Phase" },
    { "raidRole", "Main Tank / Assist" }, { "combat", "Combat" },
}
-- raid size tiers with an own size (Headers.lua: the next tier towards 20)
local TIER_SECTION = { [10] = "1 - 10 players", [15] = "11 - 15 players", [25] = "21 - 25 players",
                       [30] = "26 - 30 players", [40] = "31 - 40 players" }
local TIER_CASCADE = { [10] = { 10, 15 }, [15] = { 15 }, [25] = { 25 }, [30] = { 30, 25 }, [40] = { 40, 30, 25 } }

local function KindOn(kind)
    local l = PR:L(kind)
    if type(l) ~= "table" then return false end
    if kind == "pets" then return (l.party or l.raid) and true or false end
    return l.enabled and true or false
end

local function RaidSize()
    local g = PR:G()
    return U.Clamp(tonumber(g and g.preview and g.preview.raid) or 20, 1, 40)
end

-------------------------------------------------------------------------------
-- Variants (what the tab shows)
-------------------------------------------------------------------------------
-- the frame group the open buff indicator shows on (party first)
local function IndicatorKind()
    local id = PR.IndicatorFocus and PR:IndicatorFocus()
    local ind = id and PR.FindIndicator and PR:FindIndicator(id)
    if ind and PR.IndicatorShowsOn then
        for _, k in ipairs(INDICATOR_ORDER) do
            if PR:IndicatorShowsOn(ind, k) then return k end
        end
    end
    return "party"
end

local function Variant(ctx)
    local tab, sub = ctx.tab, ctx.sub
    if tab == "party" then
        if sub == "targets" then return "targets" end
        return "party"
    elseif tab == "raid" then
        return "raid"
    elseif tab == "extras" then
        if sub and PR.previewPlacers and PR.previewPlacers[sub] then return sub end
        return "pets"
    elseif tab == "auras" then
        if sub == "frameAuras" then
            local k = PR.FrameAuraGroupShown and PR:FrameAuraGroupShown()
            return AURA_KINDS[k] and k or "party"
        end
        return "party"
    elseif tab == "indicators" then
        return IndicatorKind()
    end
    return "party"
end

-------------------------------------------------------------------------------
-- Jump targets (English titles, see Options.lua JumpTo)
-------------------------------------------------------------------------------
local function Tgt(tab, sub, section, label, fallback, before)
    return { page = PAGE, tab = tab, sub = sub, section = section, label = label, fallback = fallback, before = before }
end

-- tab / sub-tab of a setting of a group (party / raid: on sub-tab sub;
-- the other groups keep every section on one page)
local function Home(kind, sub)
    if kind == "party" or kind == "raid" then return kind, sub end
    if kind == "targets" then return "party", "targets" end
    return "extras", kind
end

local function FrameTarget(kind, label)
    local tab, sub = Home(kind, "frame")
    return Tgt(tab, sub, FRAME_SECTION[kind], label)
end

-- a section of the group's settings (fallback: its frame section)
local function KT(kind, sub, section, label)
    local tab, s = Home(kind, sub)
    return Tgt(tab, s, section, label, FrameTarget(kind))
end

local function TierTarget()
    local n = RaidSize()
    local tier = PR.TierFor and PR:TierFor(n) or 20
    local l = PR:L("raid")
    for _, t in ipairs(TIER_CASCADE[tier] or {}) do
        local o = l.tiers and l.tiers[t]
        if o and o.enabled then return Tgt("raid", "tiers", TIER_SECTION[t], "Width") end
    end
    return FrameTarget("raid", "Width")
end

local function AuraTarget(kind, role)
    return Tgt("auras", "frameAuras", AURA_SECTION[role], nil, Tgt("auras", "frameAuras", "Frame Group"),
        function() if PR.SelectFrameAuraGroup then PR:SelectFrameAuraGroup(kind) end end)
end

local function IndicatorTarget(id)
    local function pick() if PR.SelectAuraIndicator then PR:SelectAuraIndicator(id) end end
    return Tgt("indicators", "indicators", "Position & Size", nil,
        Tgt("indicators", "indicators", "Your Indicators", nil, nil, pick), pick)
end

-------------------------------------------------------------------------------
-- Click areas (own buttons on the preview frames)
-------------------------------------------------------------------------------
local SPOTS = setmetatable({}, { __mode = "k" })   -- [frame] = { n =, list = {} }

local function SpotPaint(b, hot)
    local r, g, bl = T:Accent()
    GUI:SetBackdropColor(b, r, g, bl, hot and 0.2 or 0)
    GUI:SetBorderColor(b, r, g, bl, hot and 0.95 or 0)
end

local function SpotEnter(self)
    SpotPaint(self, true)
    -- the health bar shows the frame's own mouseover effect too
    local hf = self.guiHover
    if hf and hf:GetScript("OnEnter") then pcall(hf:GetScript("OnEnter"), hf) end
    if GUI.is122 and GUI.TooltipUsable and not GUI.TooltipUsable(GameTooltip, self) then return end   -- 12.2: protected tooltip in combat
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(self.guiLabel or "", 1, 1, 1)
    local path = P.api and P.api.Path and P.api.Path(self.guiTarget, " > ") or ""
    if path ~= "" then GameTooltip:AddLine(path, T:Accent()) end
    GameTooltip:AddLine(GUI:Tr("Click: go to this setting"), 0.6, 0.62, 0.66)
    GameTooltip:Show()
end

local function SpotLeave(self)
    SpotPaint(self, false)
    local hf = self.guiHover
    if hf and hf:GetScript("OnLeave") then pcall(hf:GetScript("OnLeave"), hf) end
    GameTooltip_Hide()
end

local function SpotClick(self)
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
    GameTooltip_Hide()
    SpotPaint(self, false)
    local target = self.guiTarget
    if target and P.api and P.api.Jump then P.api.Jump(target) end
end

local function NewSpot(f)
    local b = CreateFrame("Button", nil, f)
    GUI:CreateBackdrop(b)
    SpotPaint(b, false)
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnEnter", SpotEnter)
    b:SetScript("OnLeave", SpotLeave)
    b:SetScript("OnClick", SpotClick)
    return b
end

-- label: English (translated here); anchor: region or function(b) placing b
local function Spot(f, level, label, target, anchor, hover)
    if not anchor or not target then return end
    local s = SPOTS[f]
    s.n = s.n + 1
    local b = s.list[s.n]
    if not b then
        b = NewSpot(f)
        s.list[s.n] = b
    end
    b:ClearAllPoints()
    if type(anchor) == "function" then anchor(b) else b:SetAllPoints(anchor) end
    b:SetFrameLevel(f:GetFrameLevel() + 40 + level)
    b.guiLabel, b.guiTarget, b.guiHover = label, target, hover
    SpotPaint(b, false)
    b:Show()
end

local function Shown(r) return r and r.IsVisible and r:IsVisible() and r or nil end

-- the drawn text only (text boxes are wider than the text)
local function TextAnchor(fs)
    if not Shown(fs) then return nil end
    local txt = fs:GetText()
    if not txt or txt == "" then return nil end
    local w = fs:GetStringWidth() or 0
    local box = fs:GetWidth()
    if box and box > 0 and w > box then w = box end
    if w < 3 then return nil end
    local h = fs:GetStringHeight() or 10
    if h < 6 then h = 10 end
    local j = fs:GetJustifyH()
    return function(b)
        b:SetSize(w + 4, h + 2)
        if j == "LEFT" then
            b:SetPoint("LEFT", fs, "LEFT", -2, 0)
        elseif j == "RIGHT" then
            b:SetPoint("RIGHT", fs, "RIGHT", 2, 0)
        else
            b:SetPoint("CENTER", fs, "CENTER", 0, 0)
        end
    end
end

-- part of a bar that is filled (absorb / prediction overlays)
local function Fill(bar)
    if not Shown(bar) then return nil end
    local v = bar.GetValue and bar:GetValue() or 0
    if not v or v <= 0 then return nil end
    return bar.GetStatusBarTexture and bar:GetStatusBarTexture() or bar
end

local function HealthTarget(kind, ctx, dispel)
    local tab = Home(kind, "health")
    local own = ctx.tab == tab
    if own and (kind == "party" or kind == "raid") then
        if ctx.sub == "frame" then return FrameTarget(kind, "Width") end
        if ctx.sub == "sorting" then return KT(kind, "sorting", "Sorting") end
        if ctx.sub == "tiers" then return TierTarget() end
    end
    if dispel and not (own and ctx.sub == "health") then return KT(kind, "dispel", "Dispel Highlight") end
    return KT(kind, "health", "Health Colors")
end

local function Spots(f, ctx, labels)
    local d = PR:FD(f)
    local kind, e = d.kind, d.fake
    if not (d.health and e) then return end
    SPOTS[f] = SPOTS[f] or { n = 0, list = {} }
    SPOTS[f].n = 0
    local l = PR:L(kind)
    local hl = type(l.highlight) == "table" and l.highlight or {}

    -- ring around the frame (lowest): border / target / aggro highlight
    local ring, ringSection = "Border", "Border"
    if d.isTarget and hl.target and hl.target.enabled then
        ring, ringSection = "Target Highlight", "Target Highlight"
    elseif Shown(d.aggro) then
        ring, ringSection = "Aggro Highlight", "Aggro Highlight"
    end
    Spot(f, -2, GUI:Tr(ring), KT(kind, "borders", ringSection), function(b)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", -3, 3)
        b:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 3, -3)
    end)
    local dispel = Shown(d.previewDispel) or Shown(d.previewDispelBorder)
    Spot(f, 1, GUI:Tr(dispel and "Dispel Highlight" or "Health bar"), HealthTarget(kind, ctx, dispel), d.health, f)
    Spot(f, 2, GUI:Tr("Power bar"), KT(kind, "health", "Power Bar"), Shown(d.power))
    Spot(f, 3, GUI:Tr("Absorb shield"), KT(kind, "borders", "Absorb Shields"), Fill(d.absorb))
    Spot(f, 3, GUI:Tr("Heal absorb"), KT(kind, "borders", "Heal Absorbs"), Fill(d.healAbsorb))
    Spot(f, 3, GUI:Tr("Incoming Heals"), KT(kind, "borders", "Incoming Heals"), Fill(d.prediction))
    if d.strips then
        Spot(f, 3, GUI:Tr("Absorb Bars"), KT(kind, "borders", "Absorb Bars"), Shown(d.strips.shieldBar))
        Spot(f, 3, GUI:Tr("Absorb Bars"), KT(kind, "borders", "Absorb Bars"), Shown(d.strips.healAbsorbBar))
    end

    -- portrait (party / raid)
    local p = d.portrait
    if p and Shown(p.holder) then
        local sec = (PR.KIND_LABEL[kind] or kind) .. " Portrait"
        Spot(f, 3, GUI:Tr("Portrait"), KT(kind, "portrait", sec), p.holder)
    end

    -- texts + name bar
    Spot(f, 3, GUI:Tr("Name Bar"), KT(kind, "texts", "Name Bar"), Shown(d.nameBar))
    for slot, fs in pairs(d.texts or {}) do
        local sec = TEXT_SECTION[slot]
        if sec then Spot(f, 4, GUI:Tr(sec), KT(kind, "texts", sec), TextAnchor(fs)) end
    end

    -- icons
    for _, ic in ipairs(ICONS) do
        local r = d.icons and d.icons[ic[1]]
        Spot(f, 5, GUI:Tr(ic[2]), KT(kind, "icons", ic[2]), Shown(r))
    end
    Spot(f, 5, GUI:Tr("Role Icon"), KT(kind, "icons", "Role Icon"), TextAnchor(d.roleText))
    Spot(f, 5, GUI:Tr("Ping Marker"), KT(kind, "icons", "Ping Marker"), Shown(d.ping))
    for _, fs in ipairs(labels or {}) do
        Spot(f, 5, GUI:Tr("Group Numbers"), KT("raid", "icons", "Group Numbers"), TextAnchor(fs))
    end

    -- auras (holders tagged by Auras.lua), missing raid buffs, castbar
    local A = d.auraPrev
    if A and AURA_KINDS[kind] then
        for i = 1, A.nh do
            local h = A.holders[i]
            local role = A.roles and A.roles[h]
            if role == "indicator" then
                local ind = PR.FindIndicator and PR:FindIndicator(A.ids[h])
                local name = ind and ind.name and ind.name ~= "" and (": " .. ind.name) or ""
                Spot(f, 6, GUI:Tr("Buff Indicators") .. name, IndicatorTarget(A.ids[h]), Shown(h))
            elseif role and AURA_SECTION[role] then
                Spot(f, 6, GUI:Tr(AURA_SECTION[role]), AuraTarget(kind, role), Shown(h))
            end
        end
    end
    if d.missing then
        Spot(f, 6, GUI:Tr("Missing Raid Buffs"), Tgt("auras", "missing", "Missing Raid Buffs"), Shown(d.missing.holder))
    end
    Spot(f, 2, GUI:Tr("Castbar"), FrameTarget(kind), Shown(d.bossCast))

    local s = SPOTS[f]
    for i = s.n + 1, #s.list do s.list[i]:Hide() end
end

-------------------------------------------------------------------------------
-- Frames: one record (container + pools) per group
-------------------------------------------------------------------------------
local function Rec(self, id)
    local rec = self.recs[id]
    if rec then return rec end
    local c = CreateFrame("Frame", nil, self.host)
    c:SetFrameLevel(self.host:GetFrameLevel() + 2)
    c:SetSize(1, 1)
    local label = W:Text(self.host, 10, "textDim")
    label:SetJustifyH("CENTER")
    rec = { container = c, label = label, pool = {}, pool2 = {} }
    self.recs[id] = rec
    return rec
end

local function HideAll(pool)
    for _, f in ipairs(pool) do f:Hide() end
end

-- the sample frames of the group into its container (same code as the
-- Edit Mode / test preview)
local function Place(rec, kind)
    local c = rec.container
    local placers = PR.previewPlacers or {}
    if kind == "party" then
        PR:LayoutPreviewInto("party", c, rec.pool, 5)
    elseif kind == "raid" then
        PR:LayoutPreviewInto("raid", c, rec.pool, RaidSize())
    elseif kind == "targets" then
        local placer = placers.targets
        if PR:L("targets").mode ~= "free" then
            PR:LayoutPreviewInto("party", c, rec.pool, 5)
            if placer then placer(c, rec.pool2, 5, rec.pool) end
        else
            HideAll(rec.pool)
            if placer then placer(c, rec.pool2, 5) end
        end
    elseif placers[kind] then
        placers[kind](c, rec.pool, 3)
    end
    -- the target highlight on the second frame (party / raid)
    if kind == "party" or kind == "raid" or kind == "targets" then
        for i, f in ipairs(rec.pool) do
            local d = PR:FD(f)
            local want = i == 2
            if d.isTarget ~= want then
                d.isTarget = want
                PR:UpdateBorderColors(f)
            end
        end
    end
end

local function Frames(rec)
    local out = {}
    for _, pool in ipairs({ rec.pool, rec.pool2 }) do
        for _, f in ipairs(pool) do
            if f:IsShown() then out[#out + 1] = f end
        end
    end
    return out
end

local function GroupLabels(rec)
    local out = {}
    for _, fs in ipairs(rec.pool.labels or {}) do
        if fs:IsShown() then out[#out + 1] = fs end
    end
    return out
end

-------------------------------------------------------------------------------
-- Measuring (container units, relative to the container's center)
-------------------------------------------------------------------------------
local function Visible(r, top)
    while r and r ~= top do
        if not r:IsShown() then return false end
        r = r:GetParent()
    end
    return r == top
end

local function Extend(b, r, top)
    if not (r and Visible(r, top)) then return end
    local l, rr, t, bt = r:GetLeft(), r:GetRight(), r:GetTop(), r:GetBottom()
    if not (l and rr and t and bt) then return end
    if l < b[1] then b[1] = l end
    if rr > b[2] then b[2] = rr end
    if t > b[3] then b[3] = t end
    if bt < b[4] then b[4] = bt end
end

local function Regions(f)
    local d = PR:FD(f)
    local list = { f, d.nameBar, d.roleText, d.ping, d.bossCast }
    if d.bossCast then list[#list + 1] = d.bossCast.IconFrame end
    if d.portrait then list[#list + 1] = d.portrait.holder end
    if d.missing then list[#list + 1] = d.missing.holder end
    for _, s in pairs(d.strips or {}) do list[#list + 1] = s end
    for _, r in pairs(d.icons or {}) do list[#list + 1] = r end
    local A = d.auraPrev
    if A then
        for i = 1, A.nh do list[#list + 1] = A.holders[i] end
    end
    return list
end

local function Measure(rec, frames)
    local c = rec.container
    local b = { math.huge, -math.huge, -math.huge, math.huge }
    for _, f in ipairs(frames) do
        for _, r in pairs(Regions(f)) do Extend(b, r, c) end
    end
    for _, fs in ipairs(GroupLabels(rec)) do Extend(b, fs, c) end
    local cx, cy = c:GetCenter()
    local w, h = b[2] - b[1], b[3] - b[4]
    if not (cx and cy) or w <= 1 or h <= 1 then return 1, 1, 0, 0 end
    return w, h, (b[1] + b[2]) / 2 - cx, (b[3] + b[4]) / 2 - cy
end

-------------------------------------------------------------------------------
-- Refresh
-------------------------------------------------------------------------------
local PAD_X, PAD_TOP, PAD_BOTTOM, LABEL_H = 10, 6, 3, 13

local function Caption(kind)
    local text = GUI:Tr(KIND_NAME[kind] or kind)
    if kind == "raid" then
        text = text .. "  ·  " .. GUI:Tr(RaidSize() .. " players") .. "  ·  " .. GUI:Tr("One group")
    end
    if not KindOn(kind == "targets" and "targets" or kind) then
        text = text .. "  |cffff8080(" .. GUI:Tr("Disabled") .. ")|r"
    end
    return text
end

function P:ShowHint(text)
    local fs = self.hint
    if not fs then
        fs = W:Text(self.host, 11, "textDim")
        fs:SetPoint("CENTER", self.host, "CENTER", 0, 0)
        self.hint = fs
    end
    fs:SetText(text or "")
    fs:SetShown(text ~= nil)
end

function P:Refresh(ctx)
    local host = self.host
    if not host then return end
    ctx = ctx or self.ctx or {}
    self.ctx = ctx
    for _, rec in pairs(self.recs) do
        rec.container:Hide()
        rec.label:Hide()
    end
    -- frames need the module (styles, fonts, aura data)
    if not (PR.db and PR.IsEnabled and PR:IsEnabled() and PR.LayoutPreviewInto) then
        self:ShowHint(GUI:Tr("Enable Party & Raid to see the preview."))
        return
    end
    self:ShowHint(nil)
    local kind = Variant(ctx)
    local rec = Rec(self, kind)
    local c = rec.container

    local W0, H0 = host:GetWidth() or 0, host:GetHeight() or 0
    if W0 < 100 then W0 = 760 end
    if H0 < 40 then H0 = 150 end
    local rowW = W0 - 2 * PAD_X
    local rowH = H0 - PAD_TOP - PAD_BOTTOM - LABEL_H - 2

    local hostScale = host:GetEffectiveScale() or 1
    local base = (UIParent:GetEffectiveScale() or 1) / (hostScale > 0 and hostScale or 1)
    base = math.max(0.05, base)
    c:SetScale(base)
    c:ClearAllPoints()
    c:SetPoint("CENTER", host, "CENTER", 0, 0)
    c:SetAlpha(KindOn(kind) and 1 or 0.45)
    c:Show()
    if not Step(Place, rec, kind) then return end
    local frames = Frames(rec)
    local bw, bh, cx, cy = Measure(rec, frames)
    local fit = math.max(0.15, math.min(1, (rowW - 8) / (bw * base), rowH / (bh * base)))
    local k = base * fit
    if fit < 0.98 then
        c:SetScale(k)
        Step(Place, rec, kind)          -- pixel borders for the final scale
        frames = Frames(rec)
        bw, bh, cx, cy = Measure(rec, frames)
    end
    local sx, sy = PAD_X + rowW / 2, -(PAD_TOP + rowH / 2)
    c:ClearAllPoints()
    c:SetPoint("CENTER", host, "TOPLEFT", sx / k - cx, sy / k - cy)
    local lb = rec.label
    lb:ClearAllPoints()
    lb:SetPoint("TOP", host, "TOPLEFT", sx, sy - bh * k / 2 - 2)
    lb:SetWidth(math.max(20, rowW))
    lb:SetText(Caption(kind))
    lb:Show()
    local labels = GroupLabels(rec)
    for i, f in ipairs(frames) do
        Step(Spots, f, ctx, i == 1 and labels or nil)
    end
end

function P:Build(host, api)
    self.host, self.api = host, api or {}
    return self
end
