-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: preview / test mode
--
-- Plain (non-secure) frames built with the same BuildButton / LayoutButton
-- code as the real buttons and painted with fake data, laid out exactly like
-- the headers would (growth, groups, tiers, sorting, player position). Shown
-- from the options and automatically in Edit Mode. While a preview is shown
-- the real frames are only made transparent (alpha is legal in combat), and
-- every preview closes when combat starts.
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
local T = GUI.Theme
local U = GUI.Utils

local CLASSES = { "WARRIOR", "PALADIN", "PRIEST", "SHAMAN", "DRUID", "MAGE", "ROGUE", "HUNTER",
                  "WARLOCK", "MONK", "DEATHKNIGHT", "DEMONHUNTER", "EVOKER" }
local NAMES = { "Aldren", "Brisa", "Corvan", "Delia", "Eskar", "Fenna", "Garrik", "Hollis", "Ilsa", "Joren",
                "Kessa", "Lorian", "Mirel", "Nadja", "Orrin", "Pella", "Quill", "Rhosa", "Sorrel", "Tamsin",
                "Ulric", "Veyla", "Wendel", "Xara", "Yorick", "Zinna", "Arvel", "Beck", "Calla", "Dorn",
                "Elra", "Faelan", "Greta", "Hask", "Ione", "Jessop", "Kaida", "Lusk", "Maren", "Nolwen" }
local HEALER_CLASSES = { "PRIEST", "PALADIN", "SHAMAN", "DRUID", "MONK", "EVOKER" }
local TANK_CLASSES = { "WARRIOR", "PALADIN", "DEATHKNIGHT", "DEMONHUNTER", "DRUID", "MONK" }
local POWER_COLOR = { MANA = { 0.0, 0.55, 1.0 }, RAGE = { 0.9, 0.15, 0.15 }, ENERGY = { 1, 0.85, 0.2 },
                      RUNIC = { 0, 0.82, 1 }, FOCUS = { 1, 0.5, 0.25 }, FURY = { 0.79, 0.26, 0.99 } }
local CLASS_POWER = { WARRIOR = "RAGE", DEATHKNIGHT = "RUNIC", ROGUE = "ENERGY", MONK = "ENERGY", HUNTER = "FOCUS",
                      DEMONHUNTER = "FURY", DRUID = "MANA" }

PR.preview = { party = {}, raid = {} }   -- pools of preview frames
PR.previewShown = {}                     -- [kind] = true (manual)
PR.previewEdit = false                   -- Edit Mode wants previews
PR.previewFocus = nil                    -- extra group whose tab switched the preview on

-------------------------------------------------------------------------------
-- Fake roster (stable per size)
-------------------------------------------------------------------------------
local function Roster(kind, n)
    local out = {}
    local tanks = (kind == "party") and 1 or math.max(1, math.min(2, math.floor(n / 10) + 1))
    local healers = (kind == "party") and 1 or math.max(1, math.floor(n / 5))
    for i = 1, n do
        local role, class
        if i <= tanks then
            role, class = "TANK", TANK_CLASSES[(i - 1) % #TANK_CLASSES + 1]
        elseif i <= tanks + healers then
            role, class = "HEALER", HEALER_CLASSES[(i - 1) % #HEALER_CLASSES + 1]
        else
            role, class = "DAMAGER", CLASSES[(i * 5) % #CLASSES + 1]
        end
        local e = {
            index = i, name = NAMES[(i - 1) % #NAMES + 1], role = role, class = class,
            hp = 100 - ((i * 37) % 71), power = 30 + (i * 23) % 70,
            powerType = (role == "HEALER") and "MANA" or (CLASS_POWER[class] or "MANA"),
            absorb = (i % 4 == 1) and 18 or 0, healAbsorb = (i % 7 == 3) and 12 or 0,
            prediction = (i % 5 == 2) and 15 or 0,
            group = math.floor((i - 1) / 5) + 1,
            level = (i == 9) and 88 or 90,
        }
        if i == 1 then e.isPlayer = true; e.hp = 100 end
        if i == 2 then e.leader = true end
        if i == 3 then e.marker = 1 end
        if i == 4 then e.dispel = "Magic" end
        if i == 5 then e.ready = true end
        if i == 6 then e.outOfRange = true end
        if i == 7 then e.dead = true; e.hp = 0 end
        if i == 9 then e.offline = true end
        if role == "TANK" then e.aggro = true; e.raidRole = true end
        out[i] = e
    end
    return out
end

-- order the fake members like the headers would
local function Sorted(kind, roster)
    local l = PR:L(kind)
    local s = l.sort
    local rolePri = {}
    for i, r in ipairs(s.roles) do rolePri[r] = i end
    local list = {}
    for _, e in ipairs(roster) do
        if not (s.player == "hide" and e.isPlayer) then list[#list + 1] = e end
    end
    local function Cmp(a, b)
        if s.player == "first" and a.isPlayer ~= b.isPlayer then return a.isPlayer end
        if s.player == "last" and a.isPlayer ~= b.isPlayer then return b.isPlayer end
        if s.mode == "ROLE" then
            local ra, rb = rolePri[a.role] or 9, rolePri[b.role] or 9
            if ra ~= rb then return ra < rb end
            return a.name < b.name
        elseif s.mode == "CLASS" then
            if a.class ~= b.class then return a.class < b.class end
            return a.name < b.name
        elseif s.mode == "NAME" then
            return a.name < b.name
        end
        return a.index < b.index
    end
    if kind == "raid" and not l.mergeGroups then
        -- sorting happens inside each group
        local groups = {}
        for _, e in ipairs(list) do
            groups[e.group] = groups[e.group] or {}
            table.insert(groups[e.group], e)
        end
        for _, g in pairs(groups) do table.sort(g, Cmp) end
        return groups
    end
    table.sort(list, Cmp)
    return list
end

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local function Root(kind)
    local d = PR.preview[kind]
    if d.root then return d.root end
    local holder = PR.holders and PR.holders[kind] or GUI:GetMover(PR.MOVER[kind])
    if not holder then return nil end
    local root = CreateFrame("Frame", nil, UIParent)
    root:SetAllPoints(holder)
    root:SetFrameStrata(PR:L(kind).strata or "LOW")
    root:SetFrameLevel(50)
    root:Hide()
    d.root = root
    return root
end

local function OnEnter(f)
    local d = PR:FD(f)
    d.hovered = true
    PR:UpdateBorderColors(f)
end
local function OnLeave(f)
    local d = PR:FD(f)
    d.hovered = false
    PR:UpdateBorderColors(f)
end
local function OnClick(f)
    for _, other in ipairs(PR.preview[PR:FD(f).kind]) do
        local od = PR:FD(other)
        od.isTarget = (other == f) and not od.isTarget
        PR:UpdateBorderColors(other)
    end
end

-- pool / root: the frame pool and parent (default: the Edit Mode / test
-- preview of the kind; the options preview hands its own, OptionsPreview.lua)
local function PreviewFrame(kind, i, pool, root)
    pool = pool or PR.preview[kind]
    if pool[i] then return pool[i] end
    root = root or Root(kind)
    local f = CreateFrame("Button", nil, root)
    f:SetSize(80, 40)
    local d = PR:FD(f)
    d.preview, d.kind = true, kind
    PR:BuildButton(f)
    local dt = d.health:CreateTexture(nil, "ARTWORK", nil, 3)
    dt:SetTexture(GUI.Media.tex.white)
    dt:Hide()
    d.previewDispel = dt
    local db = CreateFrame("Frame", nil, f)
    db:SetAllPoints(f)
    db:SetFrameLevel(f:GetFrameLevel() + 9)
    GUI:CreateBackdrop(db)
    GUI:SetBackdropColor(db, 0, 0, 0, 0)
    db:Hide()
    d.previewDispelBorder = db
    f:SetScript("OnEnter", OnEnter)
    f:SetScript("OnLeave", OnLeave)
    f:SetScript("OnClick", OnClick)
    f:RegisterForClicks("AnyUp")
    pool[i] = f
    return f
end

-------------------------------------------------------------------------------
-- Painting (all values are fake and plain)
-------------------------------------------------------------------------------
local function Lerp(a, b, t) return a + (b - a) * t end
local function Mix(c1, c2, t) return Lerp(c1[1], c2[1], t), Lerp(c1[2], c2[2], t), Lerp(c1[3], c2[3], t) end

local function FakeHealthColor(hc, e, mode, colors, cr, cg, cb)
    local p = e.hp / 100
    if mode == "dark" or mode == "darkgrey" then
        local c = colors.dark or hc.darkColor
        return c[1], c[2], c[3]
    end
    if mode == "custom" then
        local c = colors.custom or hc.customColor
        return c[1], c[2], c[3]
    end
    local gr = hc.gradient
    if mode == "gradient" then
        if p < 0.5 then return Mix(gr.low, gr.mid, p * 2) end
        return Mix(gr.mid, gr.high, (p - 0.5) * 2)
    end
    if mode == "classGradient" then
        if p < 0.4 then return Mix(gr.low, gr.mid, p / 0.4) end
        return Mix(gr.mid, { cr, cg, cb }, (p - 0.4) / 0.6)
    end
    return cr, cg, cb
end

-- class color of a fake player / reaction color of a fake NPC
local function FakeUnitRGB(e)
    if e.reaction then
        local c = GUI.oUF.colors.reaction and GUI.oUF.colors.reaction[e.reaction]
        if c and c.GetRGB then return c:GetRGB() end
    end
    return U.ClassColor(e.class)
end

-- "[prefix$>tag<$suffix(args)]" -> prefix, tag, suffix, args (oUF syntax)
local function ParseBracket(inner)
    local prefix, rest = inner:match("^(.-)%$>(.*)$")
    if not prefix then prefix, rest = "", inner end
    local args = rest:match("%(([^%)]*)%)$")
    if args then rest = rest:gsub("%([^%)]*%)$", "") end
    local name, suffix = rest:match("^(.-)<%$(.*)$")
    if not name then name, suffix = rest, "" end
    return prefix, name, suffix, args
end

local function FakeName(e, args)
    local n, fmt = (args or ""):match("^%s*([^,]*),?%s*(.-)%s*$")
    local name = e.name
    if fmt and fmt ~= "" and fmt ~= "full" then name = PR.FormatName(name, fmt) end
    n = tonumber(n)
    if n and n > 0 then name = PR.Utf8Prefix(name, n) end
    return name
end

local function Tagged(e, tag)
    local cr, cg, cb = U.ClassColor(e.class)
    local pc = POWER_COLOR[e.powerType] or POWER_COLOR.MANA
    local values = {
        ["pr:perhp"] = e.hp .. "%", ["pr:perhpnosign"] = tostring(e.hp), ["pr:hp"] = AbbreviateNumbers and AbbreviateNumbers(e.hp * 4120) or tostring(e.hp * 4120),
        ["pr:maxhp"] = "412K", ["pr:missinghp"] = (e.hp < 100) and ("-" .. (100 - e.hp) * 4) .. "K" or "",
        ["pr:perpp"] = e.power .. "%", ["pr:perppnosign"] = tostring(e.power), ["pr:pp"] = tostring(e.power * 2000),
        ["pr:absorb"] = (e.absorb > 0) and "74K" or "", ["pr:healabsorb"] = (e.healAbsorb > 0) and "49800" or "",
        ["pr:healabsorbshort"] = (e.healAbsorb > 0) and "49.8K" or "",
        ["pr:status"] = e.offline and (PLAYER_OFFLINE or "Offline") or (e.dead and (DEAD or "Dead") or ""),
        ["pr:group"] = tostring(e.group), ["pr:target"] = "Training Dummy",
        ["pr:level"] = tostring(e.level or 90),
        ["pr:classcolor"] = ("|cff%02x%02x%02x"):format(cr * 255, cg * 255, cb * 255),
        ["gui:powercolor"] = ("|cff%02x%02x%02x"):format(pc[1] * 255, pc[2] * 255, pc[3] * 255),
    }
    return (tag:gsub("%[([^%]]+)%]", function(inner)
        local prefix, name, suffix, args = ParseBracket(inner)
        local v
        if name == "pr:name" or name == "gui:name" then
            v = FakeName(e, args)
        elseif name == "pr:status" and args == "1" and e.outOfRange then
            v = AFK or "AFK"
        else
            v = values[name] or ""
        end
        if v == "" then return "" end
        return prefix .. v .. suffix
    end))
end

function PR:PaintPreview(f)
    local d = self:FD(f)
    local e = d.fake
    if not e then return end
    local l, g = self:L(d.kind), self:G()
    -- offline / dead colors: Global Settings > Unit / Party / Raid Frames > Health
    local st = GUI.FrameStyle:StatusColors()
    local h = d.health
    local fill = h:GetStatusBarTexture()
    local hc = self:Look(d.kind, "health")
    local dim = st.dimDeadOffline
    local mode, colors, bgMode = self:HealthSettings(d.kind)
    local shared = self:HealthUsesSharedLook(mode, bgMode)
    local ur, ug, ub = FakeUnitRGB(e)
    local fr, fg, fb, br, bgg, bb
    if shared then
        fr, fg, fb, br, bgg, bb = GUI.Colors:HealthPreviewRGB(mode, colors, ur, ug, ub)
    else
        fr, fg, fb = FakeHealthColor(hc, e, mode, colors, ur, ug, ub)
    end
    if d.healthBgShade then d.healthBgShade:Hide() end
    h:SetMinMaxValues(0, 100)
    if e.offline then
        h:SetValue(100)
        h:SetStatusBarColor(st.offlineColor[1], st.offlineColor[2], st.offlineColor[3])
        fill:SetAlpha(dim and hc.opacity * 0.35 or hc.opacity)
    else
        h:SetValue(e.hp)
        h:SetStatusBarColor(fr, fg, fb)
        fill:SetAlpha((e.dead and dim) and hc.opacity * 0.5 or hc.opacity)
    end
    if e.dead then
        d.healthBg:SetVertexColor(st.deadColor[1], st.deadColor[2], st.deadColor[3], 1)
    elseif shared then
        d.healthBg:SetVertexColor(br, bgg, bb, 1)
    elseif bgMode == "class" then
        d.healthBg:SetVertexColor(ur * 0.3, ug * 0.3, ub * 0.3, hc.bgAlpha)
    elseif bgMode == "fill" then
        d.healthBg:SetVertexColor(fr * 0.25, fg * 0.25, fb * 0.25, hc.bgAlpha)
    elseif bgMode == "auto" then
        local f = GUI.Colors.HEALTH_BG_FACTOR.class
        d.healthBg:SetVertexColor(fr * f, fg * f, fb * f, 1)
    else
        d.healthBg:SetVertexColor(hc.bgColor[1], hc.bgColor[2], hc.bgColor[3], hc.bgAlpha)
    end
    local missing = 100 - e.hp
    for _, bar in ipairs({ d.absorb, d.healAbsorb, d.prediction }) do bar:SetMinMaxValues(0, 100) end
    d.absorb:SetValue(math.min(e.absorb, missing))
    d.prediction:SetValue(math.min(e.prediction, missing))
    d.healAbsorb:SetValue(math.min(e.healAbsorb, e.hp))
    d.maxLoss:SetMinMaxValues(0, 1)
    d.maxLoss:SetValue((e.index == 8) and 0.15 or 0)
    d.overAbsorb:SetAlpha((e.absorb > missing and e.absorb > 0) and 1 or 0)
    -- absorb strips: full amounts (the in-bar shield is clamped to missing health)
    for key, amount in pairs({ shieldBar = e.absorb or 0, healAbsorbBar = e.healAbsorb or 0 }) do
        local sb = d.strips[key]
        sb:SetMinMaxValues(0, 100)
        sb:SetValue(tonumber(amount) or 0)
    end

    -- power
    local pc = POWER_COLOR[e.powerType] or POWER_COLOR.MANA
    d.power:SetMinMaxValues(0, 100)
    d.power:SetValue(e.power)
    d.power:SetStatusBarColor(pc[1], pc[2], pc[3])
    d.powerBg:SetVertexColor(pc[1] * 0.25, pc[2] * 0.25, pc[3] * 0.25, l.power.bgAlpha)

    -- texts (+ the name bar)
    for _, slot in ipairs(self.TEXT_SLOTS) do
        local fs = d.texts[slot]
        local tag = d.previewTags and d.previewTags[slot] or ""
        if tag ~= "" then fs:SetText(Tagged(e, tag)) else fs:SetText("") end
    end
    local nbTag = d.previewTags and d.previewTags.nameBar or ""
    d.nameBar.text:SetText(nbTag ~= "" and Tagged(e, nbTag) or "")

    -- icons
    local ic = l.icons
    local I = d.icons
    local idx = (e.role == "TANK" and 1) or (e.role == "HEALER" and 2) or 3
    local rlook = self:Look(d.kind, "role")
    local showRole = ic.role.enabled and ((idx == 1 and ic.role.tank) or (idx == 2 and ic.role.healer) or (idx == 3 and ic.role.dps))
    self.PaintRoleIcon(I.role, rlook, idx)
    I.role:SetShown((showRole and not rlook.text) and true or false)
    if showRole and rlook.text then self.PaintRoleText(d.roleText, rlook, idx) else d.roleText:Hide() end
    -- ping sample on one member
    if ic.ping and ic.ping.enabled and e.index == 3 then
        self:ShowPing(f, "Assist")
    else
        d.ping:Hide()
    end
    I.leader:SetAtlas("UI-HUD-UnitFrame-Player-Group-LeaderIcon")
    I.leader:SetShown(ic.leader.enabled and e.leader or false)
    I.assist:SetShown(ic.leader.enabled and ic.leader.assist and e.index == 10 or false)
    I.raidMarker:SetTexture([[Interface\TargetingFrame\UI-RaidTargetingIcons]])
    if GUI.is122 then
        -- 12.2: same glyph path as the live marker (its texture is held at alpha 0)
        GUI.Compat.SetRaidMarker(I.raidMarker, e.marker or 1)
    elseif SetRaidTargetIconTexture then SetRaidTargetIconTexture(I.raidMarker, e.marker or 1) end
    I.raidMarker:SetShown(ic.raidMarker.enabled and e.marker and true or false)
    I.readyCheck:SetAtlas("UI-LFG-ReadyMark-Raid")
    I.readyCheck:SetShown(ic.readyCheck.enabled and e.ready or false)
    I.summon:Hide()
    I.resurrect:SetAtlas("RaidFrame-Icon-Rez")
    I.resurrect:SetShown(ic.resurrect.enabled and e.dead or false)
    I.phase:Hide()
    I.raidRole:SetAtlas("RaidFrame-Icon-MainTank")
    I.raidRole:SetShown(ic.raidRole.enabled and e.raidRole and d.kind == "raid" or false)
    I.combat:SetShown(ic.combat.enabled and e.aggro or false)
    I.combat:SetAlpha(1)

    -- aggro / dispel / range samples
    d.aggro:SetShown(l.highlight.aggro.enabled and e.aggro or false)
    local dc = self:Look(d.kind, "dispel")
    local dOn = l.dispel.enabled
    local col = self:DispelColors()[e.dispel or "Magic"] or { 1, 1, 1 }
    local dt = d.previewDispel
    if dOn and e.dispel and dc.overlay ~= "none" then
        dt:ClearAllPoints()
        if dc.overlay == "fill" then
            dt:SetPoint("TOPLEFT", h, "TOPLEFT")
            dt:SetPoint("BOTTOMRIGHT", h:GetStatusBarTexture(), "BOTTOMRIGHT")
        else
            dt:SetAllPoints(h)
        end
        dt:SetTexture(dc.overlay == "gradient" and GUI.Media.tex.fadeV or GUI.Media.tex.white)
        dt:SetVertexColor(col[1], col[2], col[3], dc.alpha)
        dt:Show()
    else
        dt:Hide()
    end
    local db = d.previewDispelBorder
    if dOn and e.dispel and (dc.border or 0) > 0 then
        GUI:SetBorderSize(db, dc.border)
        GUI:SetBorderColor(db, col[1], col[2], col[3], 1)
        db:Show()
    else
        db:Hide()
    end
    f:SetAlpha((l.range.enabled and e.outOfRange) and self:Look(d.kind, "range").alpha or 1)
    self:RunHooks("preview", f)
end

-------------------------------------------------------------------------------
-- Layout of the preview frames (mirrors Headers.lua)
-------------------------------------------------------------------------------
local function UnitStep(dir, w, h, s)
    if dir == "UP" then return 0, h + s end
    if dir == "RIGHT" then return w + s, 0 end
    if dir == "LEFT" then return -(w + s), 0 end
    return 0, -(h + s)
end

local function Place(f, root, corner, x, y, w, h, e)
    local d = PR:FD(f)
    d.previewSize = { w, h }
    d.fake = e
    d.fakeRole = e.role
    f:ClearAllPoints()
    f:SetPoint(corner, root, corner, x, y)
    f:Show()
    PR:LayoutButton(f)
end

local function LayoutParty(root, n, pool)
    local l = PR:L("party")
    local list = Sorted("party", Roster("party", n))
    local corner = (l.growth == "UP" and "BOTTOMLEFT") or (l.growth == "LEFT" and "TOPRIGHT") or "TOPLEFT"
    local dx, dy = UnitStep(l.growth, l.width, l.height, PR:SpacingOf("party"))
    local shift = l.centered and (5 - #list) / 2 or 0
    for i, e in ipairs(list) do
        local f = PreviewFrame("party", i, pool, root)
        Place(f, root, corner, dx * (i - 1 + shift), dy * (i - 1 + shift), l.width, l.height, e)
    end
    return #list
end

-- group number labels of the preview (one per shown group, at its first frame)
local function GroupLabel(root, i, pool)
    pool = pool or PR.preview.raid
    pool.labels = pool.labels or {}
    local fs = pool.labels[i]
    if not fs then
        local holder = pool.labelHolder
        if not holder then
            holder = CreateFrame("Frame", nil, root)
            holder:SetAllPoints(root)
            holder:SetFrameLevel(root:GetFrameLevel() + 40)
            pool.labelHolder = holder
        end
        fs = holder:CreateFontString(nil, "OVERLAY")
        pool.labels[i] = fs
    end
    return fs
end

-- pool / root: as PreviewFrame; maxGroups: only this many groups (the
-- options preview shows one group of the raid)
local function LayoutRaid(root, n, pool, maxGroups)
    local l = PR:L("raid")
    -- size tier like Headers (CountMembers): hidden groups may not count
    local tn = n
    if l.tiersHiddenGroups then
        local c = 0
        for i = 1, n do
            if l.groups[math.floor((i - 1) / 5) + 1] then c = c + 1 end
        end
        if c > 0 then tn = c end
    end
    local w, h = PR:TierSize(PR:TierFor(tn))
    local _, _, corner = PR.Directions(l.unitGrowth, l.groupGrowth)
    local spacing = PR:SpacingOf("raid")
    local dx, dy = UnitStep(l.unitGrowth, w, h, spacing)
    local sorted = Sorted("raid", Roster("raid", n))
    local used, labels = 0, 0
    local gn = l.groupNumbers
    if l.mergeGroups then
        -- one list in columns of five (a merged header never wraps lines)
        local bw, bh = PR:GroupBox(w, h, l.unitGrowth, spacing)
        local flat = setmetatable({ groupsPerLine = 0 }, { __index = l })
        for i, e in ipairs(sorted) do
            if maxGroups and i > maxGroups * 5 then break end
            local col, row = math.floor((i - 1) / 5), (i - 1) % 5
            local gx, gy = PR:GroupSlot(col, flat, bw, bh)
            used = used + 1
            Place(PreviewFrame("raid", used, pool, root), root, corner, gx + dx * row, gy + dy * row, w, h, e)
        end
    else
        local bw, bh = PR:GroupBox(w, h, l.unitGrowth, spacing)
        -- centering along the group axis inside the 4-group area (as Headers)
        local nslots = 0
        for _, g in ipairs(l.groupOrder) do
            local members = sorted[g]
            if l.groups[g] and ((members and #members > 0) or not l.collapseEmpty) then nslots = nslots + 1 end
        end
        local ox, oy = 0, 0
        if l.centered and nslots > 0 and nslots < 4 and not maxGroups then
            local fw, fh = PR:RaidFootprint(4, w, h)
            local uw, uh = PR:RaidFootprint(nslots, w, h)
            local hdir, vdir = PR.Directions(l.unitGrowth, l.groupGrowth)
            if l.groupGrowth == "UP" or l.groupGrowth == "DOWN" then oy = ((vdir == "UP") and 1 or -1) * (fh - uh) / 2
            else ox = ((hdir == "LEFT") and -1 or 1) * (fw - uw) / 2 end
        end
        local slot = 0
        for _, g in ipairs(l.groupOrder) do
            local members = sorted[g]
            if maxGroups and slot >= maxGroups then break end
            if l.groups[g] and members and #members > 0 then
                local gx, gy = PR:GroupSlot(slot, l, bw, bh)
                gx, gy = gx + ox, gy + oy
                slot = slot + 1
                for i, e in ipairs(members) do
                    used = used + 1
                    local f = PreviewFrame("raid", used, pool, root)
                    Place(f, root, corner, gx + dx * (i - 1), gy + dy * (i - 1), w, h, e)
                    if i == 1 and gn and gn.enabled then
                        labels = labels + 1
                        PR:PaintGroupLabel(GroupLabel(root, labels, pool), f, g)
                    end
                end
            elseif l.groups[g] and not l.collapseEmpty and not maxGroups then
                slot = slot + 1
            end
        end
    end
    local lpool = (pool or PR.preview.raid).labels or {}
    for i = labels + 1, #lpool do lpool[i]:Hide() end
    return used
end

function PR:IsPreviewShown(kind)
    return (self.previewShown[kind] or self.previewEdit) and true or false
end

-- Options page preview (OptionsPreview.lua): the same frames, layout and
-- painter into an own pool / root (the options strip). party: n members;
-- raid: the first shown group of an n player raid (size tier of n).
-- Returns the frames used; the rest of the pool is hidden.
function PR:LayoutPreviewInto(kind, root, pool, n)
    local used
    if kind == "party" then
        used = LayoutParty(root, U.Clamp(tonumber(n) or 5, 1, 5), pool)
    else
        used = LayoutRaid(root, U.Clamp(tonumber(n) or 20, 1, 40), pool, 1)
    end
    for i = used + 1, #pool do pool[i]:Hide() end
    return used
end

function PR:LayoutPreview()
    -- disabled module: no preview frames, no movers (previewLayout hooks)
    if not self:IsEnabled() then return end
    self.previewGen = self.gen      -- RefreshAll skips a second pass of the same generation
    for _, kind in ipairs(self.KINDS) do
        local want = self:IsPreviewShown(kind) and self:L(kind).enabled and not InCombatLockdown()
        local pool = self.preview[kind]
        local root = want and Root(kind) or pool.root
        if root then
            local used = 0
            if want then
                root:SetFrameStrata(self:L(kind).strata or "LOW")
                local g = self:G()
                if kind == "party" then
                    used = LayoutParty(root, U.Clamp(tonumber(g.preview.party) or 5, 1, 5))
                else
                    used = LayoutRaid(root, U.Clamp(tonumber(g.preview.raid) or 20, 1, 40))
                end
                root:Show()
            else
                root:Hide()
            end
            for i = used + 1, #pool do pool[i]:Hide() end
        end
        -- real frames: transparent while previewing (alpha is combat-legal)
        local c = self.containers[kind]
        if c then c:SetAlpha(want and 0 or 1) end
    end
    self:RunHooks("previewLayout")
end

function PR:RefreshPreview()
    if not (self.previewShown.party or self.previewShown.raid or self.previewEdit) then
        for _, kind in ipairs(self.KINDS) do
            local root = self.preview[kind].root
            if root and root:IsShown() then self:LayoutPreview() break end
        end
        return
    end
    self:LayoutPreview()
end

function PR:TogglePreview(kind, on)
    if not self:IsEnabled() then return end
    if on == nil then on = not self.previewShown[kind] end
    if on and InCombatLockdown() then
        self:Print("The preview is not available in combat.")
        return
    end
    self.previewShown[kind] = on and true or nil
    if not (self.previewShown.party or self.previewShown.raid) then self.previewFocus = nil end
    self:LayoutPreview()
    GUI:NotifySettingsChanged()
end

function PR:SetEditPreview(on)
    self.previewEdit = on and true or false
    self:LayoutPreview()
end

function PR:HidePreviewForCombat()
    self.previewShown.party, self.previewShown.raid = nil, nil
    self.previewEdit = false
    self.previewFocus = nil
    for _, kind in ipairs(self.KINDS) do
        local root = self.preview[kind].root
        if root then root:Hide() end
        local c = self.containers[kind]
        if c then c:SetAlpha(1) end
    end
end
