-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: icon skin
--   zoom, square art, background, pixel border, swipe / edge / desaturation
--   (answered in post-hooks: Blizzard re-pushes them on every refresh),
--   cooldown / count / keybind texts, proc glows, pandemic, glow helpers and
--   the keybind cache.
-- All decoration state lives in CDM:FD(frame); our own child frames hold
-- the extras (border, glow, text overlay).
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local issecretvalue = CDM.issecretvalue
local ID, SafeCall = CDM.ID, CDM.SafeCall
local LCG = LibStub and LibStub("LibCustomGlow-1.0", true)
local WHITE = GUI.Media.tex.white
-- swipe: a larger flat white than WHITE8 (tiny textures give jagged wedges)
local SWIPE = GUI.Media:Statusbar("Gravity Flat")

-------------------------------------------------------------------------------
-- Glow helpers (one overlay frame per purpose, so styles never collide)
-------------------------------------------------------------------------------
function CDM:StartGlow(target, style, color, key)
    if not LCG or not target then return end
    key = key or "gcdm"
    if style == "button" then
        pcall(LCG.ButtonGlow_Start, target, color)
    elseif style == "pixel" then
        pcall(LCG.PixelGlow_Start, target, color, 8, 0.25, nil, 2, 0, 0, false, key)
    elseif style == "autocast" then
        pcall(LCG.AutoCastGlow_Start, target, color, 4, 0.125, 1, 0, 0, key)
    else
        GUI.Utils.ProcGlowStart(LCG, target, { color = color, key = key, startAnim = false })
    end
end

function CDM:StopGlow(target, key)
    if not LCG or not target then return end
    key = key or "gcdm"
    pcall(LCG.ProcGlow_Stop, target, key)
    pcall(LCG.ButtonGlow_Stop, target)
    pcall(LCG.PixelGlow_Stop, target, key)
    pcall(LCG.AutoCastGlow_Stop, target, key)
end

-- colorMode: default | accent | class | custom  -> color table or nil (style default)
function CDM:GlowColor(mode, custom)
    if mode == nil or mode == "default" then return nil end
    local r, g, b = self:ResolveColor(mode, custom)
    return { r, g, b, 1 }
end

local function Overlay(f, level)
    local o = CreateFrame("Frame", nil, f)
    o:SetAllPoints(f)
    o:SetFrameLevel(f:GetFrameLevel() + level)
    o:EnableMouse(false)
    return o
end

-------------------------------------------------------------------------------
-- Blizzard art
-------------------------------------------------------------------------------
local HIDE_REGIONS = { "Border", "Shadow", "IconShadow", "DebuffBorder", "CooldownFlash" }

local function HideBlizzardArt(f, d)
    for _, k in ipairs(HIDE_REGIONS) do
        local r = f[k]
        if type(r) == "table" and r.SetAlpha then pcall(r.SetAlpha, r, 0) end
    end
    -- square the icon: re-texture its masks
    local tex = d.tex
    if tex and tex.GetNumMaskTextures then
        local ok, n = pcall(tex.GetNumMaskTextures, tex)
        if ok and not issecretvalue(n) and type(n) == "number" then
            for i = 1, n do
                local okm, m = pcall(tex.GetMaskTexture, tex, i)
                if okm and m then pcall(m.SetTexture, m, WHITE) end
            end
        end
    end
    -- ring overlay (atlas) - direct texture refs only, read with care
    local ok, regions = pcall(function() return { f:GetRegions() } end)
    if ok and regions then
        for _, r in ipairs(regions) do
            if r ~= tex and r.GetAtlas then
                local oka, atlas = pcall(r.GetAtlas, r)
                if oka and not issecretvalue(atlas) and type(atlas) == "string" and atlas:find("CoolDownManager%-IconOverlay") then
                    pcall(r.SetAlpha, r, 0)
                end
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Post-hooks on Blizzard widgets (installed once per frame)
-------------------------------------------------------------------------------
local cdOwner = setmetatable({}, { __mode = "k" })   -- cooldown widget -> item frame
local texOwner = setmetatable({}, { __mode = "k" })  -- icon texture -> item frame

local function BarOf(f)
    local d = CDM:PeekFD(f)
    if not d or not d.barKey or not d.anchor then return nil, d end
    return CDM:BarDB(d.barKey), d
end

local function SwipeStyle(cd, r, _, _, a)
    local f = cdOwner[cd]
    if not f then return end
    local bar, d = BarOf(f)
    if not bar or d.busy then return end
    if CDM:Skip(f) then return end   -- 12.2: Blizzard's look until the lift
    if d.cdFontPending then CDM:StyleCountdown(f) end
    if issecretvalue(r) or issecretvalue(a) then return end
    d.busy = true
    if type(r) == "number" and r > 0 and not d.isBuff then
        -- aura phase of a cooldown icon (Blizzard's yellow swipe)
        if bar.activeSwipe == "custom" then
            local c = bar.activeColor
            cd:SetSwipeColor(c[1], c[2], c[3], c[4] or 0.7)
        elseif bar.activeSwipe == "none" then
            cd:SetSwipeColor(0, 0, 0, bar.swipeAlpha)
        end
    elseif a ~= bar.swipeAlpha or (type(r) == "number" and r ~= 0) then
        cd:SetSwipeColor(0, 0, 0, bar.swipeAlpha)
    end
    d.busy = nil
end

local function CountdownHidden(cd)
    local f = cdOwner[cd]
    if not f then return end
    local bar, d = BarOf(f)
    if not bar or d.busy or CDM:Skip(f) then return end
    d.busy = true
    cd:SetHideCountdownNumbers(not bar.cooldownText.show)
    d.busy = nil
end

local function EdgeStyle(cd)
    local f = cdOwner[cd]
    if not f then return end
    local bar, d = BarOf(f)
    if not bar or d.busy or CDM:Skip(f) then return end
    d.busy = true
    cd:SetDrawEdge(bar.swipeEdge and true or false)
    d.busy = nil
end

local function KeepColored(tex)
    local f = texOwner[tex]
    if not f then return end
    local bar, d = BarOf(f)
    if not bar or d.busy or bar.desaturate ~= false or CDM:Skip(f) then return end
    d.busy = true
    tex:SetDesaturation(0)
    d.busy = nil
end

local function HookWidgets(f, d)
    local cd = d.cd
    if cd and not cdOwner[cd] then
        cdOwner[cd] = f
        hooksecurefunc(cd, "SetSwipeColor", SwipeStyle)
        if cd.SetHideCountdownNumbers then hooksecurefunc(cd, "SetHideCountdownNumbers", CountdownHidden) end
        if cd.SetDrawEdge then hooksecurefunc(cd, "SetDrawEdge", EdgeStyle) end
    end
    local tex = d.tex
    if tex and not texOwner[tex] then
        texOwner[tex] = f
        hooksecurefunc(tex, "SetDesaturated", KeepColored)
        if tex.SetDesaturation then hooksecurefunc(tex, "SetDesaturation", KeepColored) end
    end
end

-------------------------------------------------------------------------------
-- Text helpers
-------------------------------------------------------------------------------
-- keybind text with a change check (set on every pass / cooldown update).
-- Key texts are plain strings; every write to keyText goes through here.
function CDM:SetKeyText(d, text)
    if d.keyTextVal == text then return end
    d.keyTextVal = text
    d.keyText:SetText(text)
end
local function StyleText(fs, f, cfg, scale)
    if not fs then return end
    CDM:ApplyFont(fs, cfg, nil, scale)
    fs:ClearAllPoints()
    fs:SetPoint(cfg.point or "CENTER", f, cfg.point or "CENTER", (cfg.x or 0) / scale, (cfg.y or 0) / scale)
end

local function CountdownFS(cd)
    if not cd or not cd.GetCountdownFontString then return nil end
    local ok, fs = pcall(cd.GetCountdownFontString, cd)
    if ok and fs then return fs end
    return nil
end

-- Countdown numbers: size follows the icon (fit) or is fixed; "2m" above 1 min
local function StyleCountdownText(fs, cd, bar, scale)
    if not fs then return end
    local cfg = bar.cooldownText
    local size = cfg.size
    if cfg.fit ~= false and bar.iconSize then
        size = math.max(6, math.floor(bar.iconSize * (cfg.fitScale or 0.34) + 0.5))
    end
    CDM:ApplyFont(fs, cfg, size, scale)
    fs:ClearAllPoints()
    fs:SetPoint(cfg.point or "CENTER", cd, cfg.point or "CENTER", (cfg.x or 0) / scale, (cfg.y or 0) / scale)
    if cd and cd.SetCountdownAbbrevThreshold then
        pcall(cd.SetCountdownAbbrevThreshold, cd, (cfg.abbrev ~= false) and 60 or 86400)
    end
end

-- style the countdown numbers once the client created their font string
function CDM:StyleCountdown(f)
    local d = self:PeekFD(f)
    local bar = d and d.barKey and self:BarDB(d.barKey)
    if not bar or not d.cd then return end
    local fs = CountdownFS(d.cd)
    if not fs then return end
    d.cdFontPending = nil
    StyleCountdownText(fs, d.cd, bar, d.scale or 1)
end

-------------------------------------------------------------------------------
-- Skin one icon (Blizzard item frame or own frame). Idempotent; every claim.
-------------------------------------------------------------------------------
function CDM:SkinIcon(f, key)
    local bar = self:BarDB(key)
    if not bar then return end
    if self:Skip(f) then return end   -- 12.2: refusing item: the lift restyles it
    local d = self:FD(f)
    local scale = d.scale or 1

    if not d.skinned then
        d.skinned = true
        if d.blizz then
            local icon = f.Icon
            if type(icon) == "table" and icon.Icon and not icon.SetTexCoord then icon = icon.Icon end
            d.tex = (type(icon) == "table" and icon.SetTexCoord) and icon or nil
            d.cd = f.Cooldown
            HideBlizzardArt(f, d)
            HookWidgets(f, d)
        else
            d.tex, d.cd = f.Icon, f.Cooldown
        end
        d.iconBg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
        d.iconBg:SetTexture(WHITE)
        d.iconBg:SetAllPoints(f)
        d.border = Overlay(f, 3)
        GUI:CreateBackdrop(d.border)
        GUI:SetBackdropColor(d.border, 0, 0, 0, 0)
        d.glow = Overlay(f, 4)
        d.textFrame = Overlay(f, 6)
        d.keyText = d.textFrame:CreateFontString(nil, "OVERLAY")
        d.keyText:SetFontObject(GameFontHighlightSmall)   -- a font must exist before any SetText
    end

    -- levels relative to the LIVE frame level (Blizzard bumps per-icon levels)
    local lvl = f:GetFrameLevel()
    -- nothing changed since the last skin (same bar, options, scale, level, spell)
    local gen = self.styleGen or 0
    if d.sKey == key and d.sGen == gen and d.sScale == scale and d.sLvl == lvl and d.sCd == d.cdID then
        if d.cdFontPending and d.cd then
            local fs = CountdownFS(d.cd)
            if fs then
                d.cdFontPending = nil
                StyleCountdownText(fs, d.cd, bar, scale)
            end
        end
        if bar.keybind.show then self:SetKeyText(d, self:KeyForFrame(d) or "") end
        self:UpdateProcGlow(f)
        return
    end
    d.sKey, d.sGen, d.sScale, d.sLvl, d.sCd = key, gen, scale, lvl, d.cdID
    d.border:SetFrameLevel(lvl + 3)
    d.glow:SetFrameLevel(lvl + 4)
    d.textFrame:SetFrameLevel(lvl + 6)

    -- art
    local z = bar.zoom or 0
    if d.tex then d.tex:SetTexCoord(z, 1 - z, z, 1 - z) end
    local bgc = bar.background
    d.iconBg:SetShown(bgc.show and true or false)
    d.iconBg:SetVertexColor(bgc.color[1], bgc.color[2], bgc.color[3], bgc.color[4] or 1)

    -- border (physical pixels)
    local bsz = bar.border.size or 1
    GUI:SetBorderSize(d.border, bsz)
    if bsz > 0 then
        local r, g, b = self:ResolveColor(bar.border.colorMode, bar.border.color)
        GUI:SetBorderColor(d.border, r, g, b, 1)
    end

    -- cooldown widget
    local cd = d.cd
    if cd then
        d.busy = true
        pcall(cd.SetSwipeTexture, cd, SWIPE)
        pcall(cd.SetDrawBling, cd, false)
        pcall(cd.SetDrawEdge, cd, bar.swipeEdge and true or false)
        pcall(cd.SetSwipeColor, cd, 0, 0, 0, bar.swipeAlpha)
        pcall(cd.SetHideCountdownNumbers, cd, not bar.cooldownText.show)
        if not d.blizz then pcall(cd.SetDrawSwipe, cd, true) end
        d.busy = nil
        local fs = CountdownFS(cd)
        -- the countdown font string appears with the first cooldown: retry later
        d.cdFontPending = not fs or nil
        if fs then StyleCountdownText(fs, cd, bar, scale) end
    end

    -- stack / charge counts (Blizzard owns visibility; we only use alpha)
    local cnt = bar.countText
    local count = d.blizz and f.ChargeCount and f.ChargeCount.Current
    local apps = d.blizz and f.Applications and f.Applications.Applications
    for _, pair in ipairs({ { f.ChargeCount, count }, { f.Applications, apps }, { nil, (not d.blizz) and f.Count or nil } }) do
        local holder, fs = pair[1], pair[2]
        if holder and holder.SetFrameLevel then pcall(holder.SetFrameLevel, holder, lvl + 6) end
        if fs then
            StyleText(fs, f, cnt, scale)
            pcall(fs.SetAlpha, fs, cnt.show and 1 or 0)
        end
    end

    -- pandemic indicator (buff icons)
    if d.blizz and f.PandemicIcon and f.PandemicIcon.SetAlpha then
        pcall(f.PandemicIcon.SetAlpha, f.PandemicIcon, bar.pandemic == "hide" and 0 or 1)
    end

    -- keybind text
    local kb = bar.keybind
    if kb.show then
        StyleText(d.keyText, f, kb, scale)
        self:SetKeyText(d, self:KeyForFrame(d) or "")
        d.keyText:Show()
    else
        d.keyText:Hide()
    end

    -- tooltips: mouse only while wanted (never clicks on Blizzard frames)
    local wantMouse = bar.tooltip and not (bar.cursor and bar.cursor.enabled) and true or false
    if d.mouse ~= wantMouse then
        d.mouse = wantMouse
        GUI:RunOOC(function()
            if f.SetMouseClickEnabled then pcall(f.SetMouseClickEnabled, f, false) end
            if f.SetMouseMotionEnabled then
                pcall(f.SetMouseMotionEnabled, f, wantMouse)
            else
                pcall(f.EnableMouse, f, wantMouse)
            end
        end)
    end

    self:UpdateProcGlow(f)
end

-------------------------------------------------------------------------------
-- Proc glows (Blizzard alert stays at alpha 0 while our glow shows)
-------------------------------------------------------------------------------
function CDM:UpdateProcGlow(f)
    local d = self:PeekFD(f)
    if not d or not d.glow then return end
    -- 12.2: our glow hangs on the item and refuses with it; procOn keeps the
    -- state, the lift applies it (the lock start handed the alert to Blizzard)
    if self:Skip(f) then return end
    local bar = d.barKey and d.anchor and self:BarDB(d.barKey)
    local on = self.procOn[f] and bar and bar.procGlow and true or false
    local g = self.db.procGlow
    local sig = on and (g.style .. (g.colorMode or "") .. table.concat(g.color or {}, ",")) or nil
    if on then
        if f.SpellActivationAlert and f.SpellActivationAlert.SetAlpha then
            pcall(f.SpellActivationAlert.SetAlpha, f.SpellActivationAlert, 0)
        end
        if d.procSig ~= sig then
            if d.procSig then self:StopGlow(d.glow, "gcdmproc") end
            self:StartGlow(d.glow, g.style, self:GlowColor(g.colorMode, g.color), "gcdmproc")
            d.procSig = sig
        end
    else
        if d.procSig then
            self:StopGlow(d.glow, "gcdmproc")
            d.procSig = nil
        end
        if d.blizz and f.SpellActivationAlert and f.SpellActivationAlert.SetAlpha then
            pcall(f.SpellActivationAlert.SetAlpha, f.SpellActivationAlert, 1)
        end
    end
end

function CDM:RefreshProcGlows()
    for f, d in pairs(self.claimed or {}) do
        if not self:Skip(f) then
            if d.procSig then
                self:StopGlow(d.glow, "gcdmproc")
                d.procSig = nil
            end
            self:UpdateProcGlow(f)
        end
    end
end

-- 12.2: a lock starts (our calls still reach the items for this one
-- dispatch): our proc glows can't be stopped inside the lock, so Blizzard's
-- own alert takes over until the lift
if CDM.is122 then
    table.insert(CDM.onLockStart, function()
        for f, d in pairs(CDM.claimed or {}) do
            if d.blizz then
                if d.procSig then
                    CDM:StopGlow(d.glow, "gcdmproc")
                    d.procSig = nil
                end
                local a = f.SpellActivationAlert
                if a and a.SetAlpha then pcall(a.SetAlpha, a, 1) end
            end
        end
    end)
end

-------------------------------------------------------------------------------
-- Keybind cache (built out of combat, read-only in combat)
-------------------------------------------------------------------------------
local keyBySpell, keyByItem = {}, {}

local DEFAULT_SOURCES = {
    { 1, "ACTIONBUTTON" }, { 6, "MULTIACTIONBAR1BUTTON" }, { 5, "MULTIACTIONBAR2BUTTON" },
    { 3, "MULTIACTIONBAR3BUTTON" }, { 4, "MULTIACTIONBAR4BUTTON" }, { 13, "MULTIACTIONBAR5BUTTON" },
    { 14, "MULTIACTIONBAR6BUTTON" }, { 15, "MULTIACTIONBAR7BUTTON" },
}
-- form / stealth pages of bar 1 (lower priority)
local BONUS_PAGES = { 7, 8, 9, 10 }

local KEY_REPLACEMENTS = {
    { "CTRL%-", "C" }, { "ALT%-", "A" }, { "SHIFT%-", "S" }, { "META%-", "M" },
    { "MOUSEWHEELUP", "WU" }, { "MOUSEWHEELDOWN", "WD" }, { "NUMPAD", "N" }, { "BUTTON", "M" },
    { "SPACE", "Spc" },
}

local function FormatKey(key)
    local AB = GUI:GetModule("ActionBars")
    if AB and AB.FormatKey and AB.db then return AB:FormatKey(key) end
    for _, r in ipairs(KEY_REPLACEMENTS) do key = key:gsub(r[1], r[2]) end
    return key
end

-- items a macro uses ("/use 13" / "/use 14" = equipment slots, "/use item:123",
-- "/use <item name>"; conditionals like [mod:shift] are skipped).
-- primary = the macro's FIRST /use or /cast line is that item (a trinket
-- macro); later lines are secondary (a "CDs" macro: Army first, trinkets after).
local function ArgItem(arg)
    arg = arg:gsub("%b[]", ""):gsub("^%s+", ""):gsub("%s+$", "")
    arg = arg:match("^([^;]+)") or arg
    arg = arg:gsub("%s+$", "")
    local slot = tonumber(arg)
    if slot and slot >= 1 and slot <= 19 then return ID(GetInventoryItemID("player", slot)) end
    local direct = tonumber(arg:match("^item:(%d+)"))
    if direct then return ID(direct) end
    if arg ~= "" and C_Item and C_Item.GetItemInfoInstant then
        local okI, itemID = pcall(C_Item.GetItemInfoInstant, arg)
        if okI and itemID and not issecretvalue(itemID) then return ID(itemID) end
    end
    return nil
end

local function MacroItems(index)
    if not GetMacroBody then return nil end
    local ok, body = pcall(GetMacroBody, index)
    if not ok or type(body) ~= "string" or issecretvalue(body) then return nil end
    local primary, secondary, first = nil, nil, true
    for line in body:gmatch("[^\r\n]+") do
        local arg = line:match("^%s*/use%s+(.+)$") or line:match("^%s*/cast%s+(.+)$")
        if arg then
            local itemID = ArgItem(arg)
            if first then
                primary = itemID
                first = false
            elseif itemID then
                secondary = secondary or {}
                secondary[#secondary + 1] = itemID
            end
        end
    end
    return primary, secondary
end

-- slot -> spellID, itemID (primary), isMacro, secondary item list
local function SlotSpell(slot)
    local ok, kind, id, sub = pcall(GetActionInfo, slot)
    if not ok or issecretvalue(kind) or issecretvalue(id) then return nil end
    if kind == "spell" then return ID(id), nil end
    if kind == "item" then return nil, ID(id) end
    if kind == "macro" then
        -- a macro reports its spell ("/use 13" -> the trinket's use spell);
        -- the item is read from the macro itself (the id of an "item"
        -- subtype is not reliable)
        local sid = (sub == "spell") and ID(id) or nil
        local itemID, secondary
        local index
        local okn, name = pcall(GetActionText, slot)
        if okn and type(name) == "string" and not issecretvalue(name) and name ~= "" then
            index = GetMacroIndexByName(name)
        end
        if not (index and index > 0) and (sub == nil or sub == "") then index = ID(id) end
        if index and index > 0 then
            if not sid and GetMacroSpell then sid = ID(SafeCall(GetMacroSpell, index)) end
            itemID, secondary = MacroItems(index)
            if not itemID and GetMacroItem then
                local _, link = pcall(GetMacroItem, index)
                itemID = ID(type(link) == "string" and not issecretvalue(link) and tonumber(link:match("item:(%d+)")) or nil)
            end
        end
        if sid or itemID or secondary then return sid, itemID, true, secondary end
    end
    return nil
end

-- priority: button with the spell / item itself (3) > macro whose first line
-- is it (2) > macro that uses it on a later line (1)
local keyPrio = {}
local function Remember(map, id, text, prio)
    if not id then return end
    keyPrio[map] = keyPrio[map] or {}
    local p = keyPrio[map][id]
    if not map[id] or prio > (p or 0) then
        map[id] = text
        keyPrio[map][id] = prio
    end
end
CDM.SlotSpell = SlotSpell

local function ScanSource(page, binding)
    for i = 1, 12 do
        local key = GetBindingKey(binding .. i)
        if key and not issecretvalue(key) then
            local sid, itemID, isMacro, secondary = SlotSpell((page - 1) * 12 + i)
            local text = FormatKey(key)
            local prio = isMacro and 2 or 3
            if sid then
                Remember(keyBySpell, sid, text, prio)
                Remember(keyBySpell, C_Spell.GetOverrideSpell and SafeCall(C_Spell.GetOverrideSpell, sid), text, prio)
                Remember(keyBySpell, C_Spell.GetBaseSpell and SafeCall(C_Spell.GetBaseSpell, sid), text, prio)
            end
            if itemID then Remember(keyByItem, itemID, text, prio) end
            if secondary then
                for _, sec in ipairs(secondary) do Remember(keyByItem, sec, text, 1) end
            end
        end
    end
end

-- /gui keys: what the keybind scan sees (for bug reports)
function CDM:DebugKeybinds()
    local AB = GUI:GetModule("ActionBars")
    local sources = {}
    if AB and AB.BARS and AB:IsEnabled() then
        for _, info in ipairs(AB.BARS) do
            if info.page and info.binding and not info.nativeBind and AB:IsBarEnabled(info.key) then
                sources[#sources + 1] = { info.page, info.binding }
            end
        end
    else
        sources = DEFAULT_SOURCES
    end
    for _, s in ipairs(sources) do
        for i = 1, 12 do
            local key = GetBindingKey(s[2] .. i)
            local slot = (s[1] - 1) * 12 + i
            local okA, kind, id, sub = pcall(GetActionInfo, slot)
            if key and okA and kind == "macro" then
                local sid, itemID, _, secondary = SlotSpell(slot)
                local okn, name = pcall(GetActionText, slot)
                print(("%s  slot %d  %s  id=%s sub=%s  name=%s  -> spell %s, item %s, also %s"):format(
                    tostring(key), slot, tostring(kind), tostring(id), tostring(sub), okn and tostring(name) or "?",
                    tostring(sid), tostring(itemID), secondary and table.concat(secondary, ",") or "-"))
            end
        end
    end
    for _, slotNo in ipairs({ 13, 14 }) do
        local itemID = GetInventoryItemID("player", slotNo)
        print(("slot %d item %s -> key %s"):format(slotNo, tostring(itemID), tostring(itemID and keyByItem[itemID])))
    end
end
local keybindPending = false

local function RunRebuild()
    keybindPending = false
    if CDM.Swapping() then return end   -- Forever dual-spec switch: AfterTalentSwap rebuilds
    if InCombatLockdown() then
        -- after combat: staggered behind the regen burst (one keyed job)
        GUI:RunOOC(function() CDM:RebuildKeybinds(1.2) end, "cdm-keybinds")
        return
    end
    wipe(keyBySpell)
    wipe(keyByItem)
    wipe(keyPrio)
    local AB = GUI:GetModule("ActionBars")
    local sources = {}
    if AB and AB.BARS and AB:IsEnabled() then
        for _, info in ipairs(AB.BARS) do
            if info.page and info.binding and not info.nativeBind and AB:IsBarEnabled(info.key) then
                sources[#sources + 1] = { info.page, info.binding }
            end
        end
    else
        sources = DEFAULT_SOURCES
    end
    for _, s in ipairs(sources) do ScanSource(s[1], s[2]) end
    for _, p in ipairs(BONUS_PAGES) do ScanSource(p, "ACTIONBUTTON") end
    CDM:RefreshKeybindTexts()
    if CDM.RefreshRotationKeybind then CDM:RefreshRotationKeybind() end
end

function CDM:RebuildKeybinds(delay)
    if keybindPending then return end
    keybindPending = true
    C_Timer.After(delay or 0.5, RunRebuild)
end

-- Per-slot action identity cache: ACTIONBAR_SLOT_CHANGED fires ~11x a second
-- for the assisted combat slot while nothing a scan reads has changed.
-- Returns true when the slot's (kind, id, subtype) differs from the cached
-- one (and stores it); unknown / secret answers always count as changed.
function CDM.NewSlotCache() return { kind = {}, id = {}, sub = {} } end

function CDM.SlotChanged(cache, slot)
    if issecretvalue(slot) or type(slot) ~= "number" or slot <= 0 then return true end
    local ok, kind, id, sub = pcall(GetActionInfo, slot)
    if not ok or issecretvalue(kind) or issecretvalue(id) or issecretvalue(sub) then
        cache.kind[slot] = nil
        return true
    end
    local k = kind or false       -- empty slot
    -- macros can resolve to another spell / item with the same action info:
    -- never filtered
    if k == "macro" then
        cache.kind[slot] = nil
        return true
    end
    if cache.kind[slot] == k and cache.id[slot] == id and cache.sub[slot] == sub then return false end
    cache.kind[slot], cache.id[slot], cache.sub[slot] = k, id, sub
    return true
end

local keySlots = CDM.NewSlotCache()

function CDM:KeyForSpell(id)
    id = ID(id)
    return id and keyBySpell[id] or nil
end

function CDM:KeyForItem(id)
    id = ID(id)
    return id and keyByItem[id] or nil
end

-- frame identity (ids from the reanchor pass / own entry) -> key text
function CDM:KeyForFrame(d)
    if d.itemID then
        local k = self:KeyForItem(d.itemID)
        if k then return k end
    end
    if d.ids then
        for _, id in ipairs(d.ids) do
            local k = keyBySpell[id]
            if k then return k end
        end
    end
    if d.sid then return self:KeyForSpell(d.sid) end
    return nil
end

function CDM:RefreshKeybindTexts()
    for f, d in pairs(self.claimed or {}) do
        local bar = d.barKey and self:BarDB(d.barKey)
        if bar and d.keyText and bar.keybind.show and not self:Skip(f) then
            self:SetKeyText(d, self:KeyForFrame(d) or "")
        end
    end
end

function CDM:SetupKeybindEvents()
    local function rebuild() CDM:RebuildKeybinds() end
    self:AddHandler("UPDATE_BINDINGS", rebuild)
    -- slot changes: only when the slot's action really changed
    self:AddHandler("ACTIONBAR_SLOT_CHANGED", function(_, slot)
        if CDM.SlotChanged(keySlots, slot) then CDM:RebuildKeybinds() end
    end)
    self:AddHandler("PLAYER_ENTERING_WORLD", rebuild)
    -- macros ("/use 13") resolve to the equipped trinket: re-read on swaps / edits
    self:AddHandler("UPDATE_MACROS", rebuild)
    self:AddHandler("PLAYER_EQUIPMENT_CHANGED", rebuild)
end

CDM.broken = nil
