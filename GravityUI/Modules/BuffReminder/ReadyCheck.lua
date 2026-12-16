-------------------------------------------------------------------------------
-- GravityUI - Buff Reminder: ready check consumables (from GravityUI v1)
--   On a ready check a bar shows my food, flask, weapon enhancements, augment
--   rune, healthstones, potions and the vantus rune of the current raid with
--   time left, ready / missing marks and bag counts. It sits on top of
--   Blizzard's ready check window (or at its own Edit Mode position) and
--   stays until the check is over, even after I answered. Flask, food,
--   weapon items and runes can be used with a click out of combat.
--   Healers below a mana threshold get a big LOW MANA warning (own Edit Mode
--   element "Low Mana Warning" with a preview while Edit Mode is open).
-------------------------------------------------------------------------------
local _, GUI = ...
local BR = GUI:GetModule("BuffReminder")
if not BR then return end

local T = GUI.Theme
local Plain, Call = BR.Plain, BR.Call

local MOVER = "BR_ReadyCheck"
BR.READYCHECK_MOVER = MOVER
-- low mana warning: own Edit Mode element (was offsets from screen center + 120)
local LOWMANA_MOVER = "BR_LowMana"
BR.LOWMANA_MOVER = LOWMANA_MOVER
local LOWMANA_DEFAULT = { "CENTER", "CENTER", 0, 120 }
local READY = "Interface\\RaidFrame\\ReadyCheck-Ready"
local NOTREADY = "Interface\\RaidFrame\\ReadyCheck-NotReady"
local ORDER = { "food", "flask", "mh", "oh", "rune", "healthstone", "damage", "heal", "vantus" }
local LABELS = { food = "Food", flask = "Flask", mh = "Main hand", oh = "Off hand", rune = "Augment rune",
                 healthstone = "Healthstone", damage = "Combat potion", heal = "Healing potion", vantus = "Vantus rune" }
if GUI.isForever then
    -- WoW Forever: no vantus runes; the rune slot shows the elixir (Data.lua)
    ORDER = { "food", "flask", "mh", "oh", "rune", "healthstone", "damage", "heal" }
    LABELS.rune = "Elixir"
end
BR.READYCHECK_ITEMS, BR.READYCHECK_LABELS = ORDER, LABELS

local RC = { slots = {}, clicks = {} }
BR.RC = RC

local function DB() return BR.DB().readycheck end

-------------------------------------------------------------------------------
-- Slot widgets
-------------------------------------------------------------------------------
local function NewSlot(parent)
    local o = {}
    local f = CreateFrame("Frame", nil, parent)
    o.frame = f
    o.tex = f:CreateTexture(nil, "ARTWORK")
    o.tex:SetAllPoints()
    o.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    o.border = CreateFrame("Frame", nil, f)
    o.border:SetAllPoints()
    GUI:CreateBackdrop(o.border)
    GUI:SetBackdropColor(o.border, 0, 0, 0, 0)
    o.glow = CreateFrame("Frame", nil, f)
    o.glow:SetAllPoints()
    o.mark = o.border:CreateTexture(nil, "OVERLAY")
    o.mark:SetPoint("CENTER")
    o.time = o.border:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(o.time, 11)
    o.time:SetPoint("BOTTOM", f, "TOP", 0, 2)
    o.shade = BR:NewShade(f, o.tex)
    o.count = o.border:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(o.count, 11, "OUTLINE")
    o.count:SetPoint("BOTTOMRIGHT", 1, 1)
    f:EnableMouse(true)
    f:SetScript("OnEnter", function(self)
        local s = o.state
        if not s then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        local shown = false
        if s.auraInstance and not s.preview then
            shown = pcall(GameTooltip.SetUnitBuffByAuraInstanceID, GameTooltip, "player", s.auraInstance)
        end
        if not shown and s.item then shown = pcall(GameTooltip.SetItemByID, GameTooltip, s.item) end
        if not shown and s.spell then shown = pcall(GameTooltip.SetSpellByID, GameTooltip, s.spell) end
        if not shown then GameTooltip:AddLine(LABELS[o.key] or "", 1, 1, 1) end
        if s.note then GameTooltip:AddLine(s.note, 1, 0.75, 0.2, true) end
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", GameTooltip_Hide)
    return o
end

local function Slot(key)
    local o = RC.slots[key]
    if not o then
        o = NewSlot(RC.frame)
        o.key = key
        RC.slots[key] = o
    end
    return o
end

-------------------------------------------------------------------------------
-- Evaluation
-------------------------------------------------------------------------------
local function FmtTime(sec)
    if not sec or sec <= 0 then return "" end
    if sec >= 3600 then return ("%dh"):format(math.floor(sec / 3600)) end
    if sec >= 60 then return ("%dm"):format(math.floor(sec / 60)) end
    return ("%ds"):format(math.floor(sec))
end
BR.FmtTime = FmtTime

local function BestPotion(list, lastKey)
    local last = BR.DB().lastUsed[lastKey]
    if last and last > 0 and BR:ItemCount(last) > 0 then return last end
    return BR:FirstOwned(list)
end

-- WoW Forever: every mana user wants mana potions in the combat potion slot
local function UsesMana()
    local mana = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
    local max = Plain(Call(UnitPowerMax, "player", mana))
    return type(max) == "number" and max > 0
end

-- state per slot: { show, ready (true/false/nil), icon, rem, count, item, spell, action, note }
local function Evaluate()
    local D = BR.Data
    BR:BeginPass()
    local P = BR.pass
    local s = {}

    -- food
    do
        local st = { show = true, icon = D.FOOD_ICON }
        local state, info
        if GUI.isForever then state, info = BR:FvWellFed("player")
        else state, info = BR:PlayerAuraIcon(D.WELL_FED_ICON) end
        local id, _, missing = BR.ResolveFood()
        st.item = id
        if state then
            st.ready, st.rem, st.auraInstance = true, info and info.rem, info and info.instance
        elseif state == false then
            st.ready = false
        end
        if id then
            st.count = BR:ItemCount(id)
            if not st.ready and not missing then st.action = { type = "item", item = id } end
            if not st.ready then st.icon = BR:ItemIcon(id) end
        end
        if state == false then
            for icon in pairs(D.EATING_ICONS) do
                if BR:PlayerAuraIcon(icon) then st.note, st.icon, st.action = "Eating...", 133950, nil end
            end
        end
        s.food = st
    end

    -- flask
    do
        local st = { show = true, icon = D.FLASK_ICON }
        local state, info = BR:PlayerAuraSet(D.FLASK_BUFFS)
        local id, _, missing = BR.ResolveFlask()
        st.item, st.count = id, id and BR:ItemCount(id)
        if id then st.icon = BR:ItemIcon(id) end
        if state then
            st.ready, st.rem, st.auraInstance = true, info and info.rem, info and info.instance
            if info and info.spellId then st.icon = BR:SpellIcon(info.spellId) end
        elseif state == false then
            st.ready = false
        end
        if id and not missing and (st.ready == false or (st.rem and st.rem < 600)) then st.action = { type = "item", item = id } end
        s.flask = st
    end

    -- weapons
    local classEnchant = false
    for _, sp in ipairs(D.WEAPON_SPELLS) do if BR:Known(sp) then classEnchant = true end end
    for _, slot in ipairs({ 16, 17 }) do
        local key = slot == 16 and "mh" or "oh"
        local cat = BR:WeaponCategory(slot)
        local st = { show = cat ~= nil, icon = D.WEAPON_ICON }
        if cat then
            local has, rem, enchID = BR.WeaponEnchant(slot)
            st.ready = has
            if has then st.rem = rem end
            local spell = enchID and D.ENCHANT_SPELL[enchID]
            local enchItem = enchID and D.ENCHANT_ITEM[enchID]
            if spell then st.icon, st.spell = BR:SpellIcon(spell), spell
            elseif enchItem then st.icon, st.item = BR:ItemIcon(enchItem), enchItem end
            if not classEnchant then
                local id, _, missing = BR.ResolveWeapon(cat)
                if id then
                    if not has then st.icon, st.item = BR:ItemIcon(id), id end
                    st.count = BR:ItemCount(id)
                    if not missing then st.action = { type = "macro", macro = ("/use item:%d\n/use %d"):format(id, slot) } end
                end
            elseif not has then
                st.note = "Apply your class weapon enhancement."
            end
        end
        s[key] = st
    end

    -- augment rune
    do
        local st = { show = true, icon = D.RUNE_ICON }
        local state, info = BR:PlayerAuraSet(D.RUNE_BUFFS)
        local id = BR:FirstOwned(D.RUNE_ITEMS)
        st.item = id or D.RUNE_ITEMS[1]
        st.count = BR:ItemCount(st.item)
        st.icon = BR:ItemIcon(st.item)
        if state then st.ready, st.rem, st.auraInstance = true, info and info.rem, info and info.instance
        elseif state == false then st.ready = false end
        if id and st.ready == false then st.action = { type = "item", item = id } end
        s.rune = st
    end

    -- healthstones: shown with a warlock in the group or when I carry some
    do
        local n = 0
        for _, id in ipairs(D.HEALTHSTONES) do n = n + BR:ItemCount(id) end
        local lock = BR.class == "WARLOCK" or BR:ClassInGroup("WARLOCK")
        local item = (BR:ItemCount(D.HEALTHSTONES[2]) > 0) and D.HEALTHSTONES[2] or D.HEALTHSTONES[1]
        if GUI.isForever then item = BR:FirstOwned(D.HEALTHSTONES) or D.HEALTHSTONES[1] end
        s.healthstone = { show = lock or n > 0, icon = D.HEALTHSTONE_ICON, count = n, ready = n > 0, item = item }
    end

    -- potions
    do
        local list = {}
        for _, id in ipairs(D.DAMAGE_POTIONS) do list[#list + 1] = id end
        if BR.role == "HEALER" or (GUI.isForever and UsesMana()) then
            list = {}
            for _, id in ipairs(D.MANA_POTIONS) do list[#list + 1] = id end
            for _, id in ipairs(D.DAMAGE_POTIONS) do list[#list + 1] = id end
        end
        local dmg = BestPotion(list, "damage")
        local heal = BestPotion(D.HEAL_POTIONS, "heal")
        s.damage = { show = true, icon = dmg and BR:ItemIcon(dmg) or D.POTION_ICON, item = dmg,
                     count = dmg and BR:ItemCount(dmg) or 0, ready = dmg ~= nil }
        s.heal = { show = true, icon = heal and BR:ItemIcon(heal) or D.HEAL_POTION_ICON, item = heal,
                   count = heal and BR:ItemCount(heal) or 0, ready = heal ~= nil }
    end

    -- vantus rune (raids with known runes only)
    do
        local items = D.VANTUS_ITEMS[P.instanceID]
        local st = { show = items ~= nil and P.instanceType == "raid", icon = D.VANTUS_ICON }
        if st.show then
            local id = BR:FirstOwned(items)
            st.item = id or items[1]
            st.count = BR:ItemCount(st.item)
            st.icon = BR:ItemIcon(st.item)
            local state, info = BR:PlayerAuraSet(D.VANTUS_BUFFS)
            st.ready = state
            if state then st.rem, st.auraInstance = info and info.rem, info and info.instance end
        end
        s.vantus = st
    end
    return s
end

local function PreviewStates()
    local D = BR.Data
    return {
        food = { show = true, ready = true, rem = 1500, icon = D.FOOD_ICON, count = 4, preview = true },
        flask = { show = true, ready = true, rem = 420, icon = BR:ItemIcon(D.FLASKS[3].items[1]), count = 2, preview = true },
        mh = { show = true, ready = false, icon = BR:ItemIcon(GUI.isForever and 20749 or 243734), count = 6, preview = true },
        oh = { show = false },
        rune = { show = true, ready = false, icon = BR:ItemIcon(D.RUNE_ITEMS[1]), count = 0, preview = true },
        healthstone = { show = true, ready = true, icon = D.HEALTHSTONE_ICON, count = 3, preview = true },
        damage = { show = true, ready = true, icon = D.POTION_ICON, count = 12, preview = true },
        heal = { show = true, ready = true, icon = D.HEAL_POTION_ICON, count = 8, preview = true },
        vantus = { show = true, ready = false, icon = D.VANTUS_ICON, count = 1, preview = true },
    }
end

-------------------------------------------------------------------------------
-- Click buttons (secure, out of combat)
-------------------------------------------------------------------------------
local function ClickFor(key)
    local b = RC.clicks[key]
    if b or InCombatLockdown() then return b end
    b = CreateFrame("Button", "GravityUI_ReadyCheckClick_" .. key, RC.clickLayer, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("useOnKeyDown", false)
    b:SetScript("OnEnter", function(self)
        local o = RC.slots[key]
        local s = o and o.frame:GetScript("OnEnter")
        if s then s(self) end
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    RC.clicks[key] = b
    return b
end

local function SetClick(b, a)
    for _, k in ipairs({ "type1", "item1", "macrotext1" }) do b:SetAttribute(k, nil) end
    if not a then return end
    if a.type == "item" then
        b:SetAttribute("type1", "item")
        b:SetAttribute("item1", "item:" .. a.item)
    elseif a.type == "macro" then
        b:SetAttribute("type1", "macro")
        b:SetAttribute("macrotext1", a.macro)
    end
end

-------------------------------------------------------------------------------
-- Layout
-------------------------------------------------------------------------------
local function Listener()
    local f = _G.ReadyCheckListenerFrame
    -- IsVisible, not IsShown: after you answer Blizzard hides the parent
    -- (ReadyCheckFrame), the listener itself stays "shown"
    if type(f) == "table" and f.IsVisible and f:IsVisible() then return f end
    return nil
end

local TIMED = { food = true, flask = true, mh = true, oh = true, rune = true, vantus = true }

-- extra height above the bar (timer above the icons) / extra width per timed slot (beside)
local function TimerExtra()
    local db = DB()
    if not db.showTime then return 0, 0 end
    local pos = db.time.pos or "inside"
    if pos == "above" then return (db.time.size or 11) + 4, 0 end
    if pos == "beside" then return 0, BR:TimerWidth(db.time) end
    return 0, 0
end

local function Anchor()
    local f = RC.frame
    local db = DB()
    f:ClearAllPoints()
    local l = db.attach and not GUI:IsUnlocked() and Listener()
    if l then
        f:SetPoint("BOTTOM", l, "TOP", 0, 6 + (TimerExtra()))
        RC.attached = true
    else
        f:SetPoint("CENTER", RC.holder, "CENTER")
        RC.attached = false
    end
end

local function HolderSize()
    local db = DB()
    local n, timed = 0, 0
    for _, k in ipairs(ORDER) do
        if db.items[k] then
            n = n + 1
            if TIMED[k] then timed = timed + 1 end
        end
    end
    n = math.max(n, 1)
    local up, side = TimerExtra()
    return n * db.size + (n - 1) * db.spacing + timed * side + 8, db.size + 8 + up
end

function BR:UpdateReadyCheckFrame(quick)
    if not RC.frame or not (RC.active or GUI:IsUnlocked()) then return end
    if quick then
        if RC.pendingUpdate then return end
        RC.pendingUpdate = true
        C_Timer.After(0.2, function()
            RC.pendingUpdate = false
            BR:UpdateReadyCheckFrame()
        end)
        return
    end
    -- the click layer (secure buttons) still hangs on the frame: no layout in
    -- combat (ReadyCheckLeaveCombat catches up)
    if RC.clicksAnchored and InCombatLockdown() then return end
    local db = DB()
    local states = GUI:IsUnlocked() and PreviewStates() or Evaluate()
    local x, shown = 4, {}
    local expiring = (db.expiring or 0) * 60
    local _, side = TimerExtra()
    local center = db.showTime and (db.time.pos == "center" or db.time.pos == "inside" or db.time.pos == nil)
    for _, key in ipairs(ORDER) do
        local st = states[key]
        local o = Slot(key)
        if db.items[key] and st and st.show then
            o.state = st
            o.frame:SetSize(db.size, db.size)
            o.frame:ClearAllPoints()
            o.frame:SetPoint("BOTTOMLEFT", RC.frame, "BOTTOMLEFT", x, 4)
            o.x = x
            x = x + db.size + db.spacing + (TIMED[key] and side or 0)
            o.tex:SetTexture(st.icon or 134400)
            o.tex:SetDesaturated(st.ready == false)
            local timeText = db.showTime and FmtTime(st.rem) or ""
            BR:StyleTimer(o.time, o.shade, o.tex, db.time, db.size, timeText ~= "")
            o.time:SetText(timeText)
            if st.rem and st.rem < 600 then o.time:SetTextColor(1, 0.3, 0.3)
            elseif st.rem and expiring > 0 and st.rem < expiring then o.time:SetTextColor(1, 0.78, 0.25)
            else o.time:SetTextColor(1, 1, 1) end
            T:ApplyTextFont(o.count, db.count, db.count.size, "OUTLINE")
            o.count:SetText((db.showCount and st.count) and tostring(st.count) or "")
            -- the time inside sits bottom center: the count moves to the top left
            -- (bottom right both ran into each other, e.g. "51" + "49" = "5149")
            o.count:ClearAllPoints()
            if timeText ~= "" and (db.time.pos or "inside") == "inside" then
                o.count:SetPoint("TOPLEFT", o.frame, "TOPLEFT", 1, -1)
            else
                o.count:SetPoint("BOTTOMRIGHT", o.frame, "BOTTOMRIGHT", 1, 1)
            end
            if st.count == 0 then o.count:SetTextColor(1, 0.25, 0.25) else o.count:SetTextColor(1, 1, 1) end
            local markSize = math.floor(db.size * (center and 0.38 or 0.55))
            o.mark:SetSize(markSize, markSize)
            o.mark:ClearAllPoints()
            if center then o.mark:SetPoint("TOPRIGHT", 2, 2) else o.mark:SetPoint("CENTER") end
            if db.showMarks and st.ready ~= nil then
                o.mark:SetTexture(st.ready and READY or NOTREADY)
                o.mark:Show()
            else
                o.mark:Hide()
            end
            GUI:SetBorderColor(o.border, T:Color("border"))
            -- glows: usable but missing = accent; running out = orange
            local want
            if st.action and st.ready == false then want = "use"
            elseif st.ready and st.rem and expiring > 0 and st.rem < expiring then want = "exp" end
            if o.glowState ~= want then
                BR.StopGlow(o.glow)
                o.glowState = want
                if want == "use" then
                    local r, g, b = T:Accent()
                    BR.StartGlow(o.glow, "pixel", { r, g, b, 1 })
                elseif want == "exp" then
                    BR.StartGlow(o.glow, "pixel", { 1, 0.55, 0.1, 1 })
                end
            end
            o.frame:Show()
            shown[#shown + 1] = key
        else
            o.state = nil
            o.frame:Hide()
            if o.glowState then BR.StopGlow(o.glow); o.glowState = nil end
        end
    end
    RC.frame:SetSize(math.max(x, 40), db.size + 8)
    local hw, hh = HolderSize()
    GUI:SetMoverSize(MOVER, hw, hh)
    Anchor()
    RC.frame:Show()

    -- click buttons
    if not InCombatLockdown() then
        local allowed = db.clickable and not GUI:IsUnlocked() and not BR.inCombat
        for _, key in ipairs(ORDER) do
            local o = RC.slots[key]
            local st = o and o.state
            local a = allowed and st and st.action or nil
            local b = a and ClickFor(key) or RC.clicks[key]
            if b then
                if a then
                    -- on the click layer, not on the slot (slots stay free to move)
                    b:ClearAllPoints()
                    b:SetPoint("BOTTOMLEFT", RC.clickLayer, "BOTTOMLEFT", o.x or 4, 4)
                    b:SetSize(db.size, db.size)
                    SetClick(b, a)
                    b:Show()
                else
                    SetClick(b, nil)
                    b:Hide()
                end
            end
        end
        RC.clickLayer:ClearAllPoints()
        RC.clickLayer:SetAllPoints(RC.frame)
        RC.clicksAnchored = true
        RC.clickLayer:SetShown(allowed and true or false)
    end
end

function BR:HideReadyCheck()
    RC.active = false
    RC.sawListener, RC.test = nil, nil
    if RC.hideTimer then RC.hideTimer:Cancel(); RC.hideTimer = nil end
    if RC.frame then
        RC.frame:Hide()
        for _, o in pairs(RC.slots) do
            if o.glowState then BR.StopGlow(o.glow); o.glowState = nil end
        end
    end
    if RC.clickLayer then
        GUI:RunOOC(function() RC.clickLayer:Hide() end, "br:rcclicks")
    end
end

-------------------------------------------------------------------------------
-- Low mana warning (healers)
-------------------------------------------------------------------------------
local function ManaPercent()
    local mana = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
    local cur, max = Plain(Call(UnitPower, "player", mana)), Plain(Call(UnitPowerMax, "player", mana))
    if type(cur) ~= "number" or type(max) ~= "number" or max <= 0 then return nil end
    return cur / max * 100
end

local function StyleWarn()
    local w = RC.warn
    if not w then return end
    local c = DB().lowMana
    T:ApplyTextFont(w.text, c, c.size, "OUTLINE")
    local col = c.color
    w.text:SetTextColor(col[1], col[2], col[3], col[4] or 1)
    -- the element is as large as the text
    local tw = tonumber(w.text:GetStringWidth()) or 0
    local th = tonumber(w.text:GetStringHeight()) or 0
    local ew, eh = math.max(160, math.ceil(tw + 24)), math.max(40, math.ceil(th + 16))
    w:SetSize(ew, eh)
    GUI:SetMoverSize(LOWMANA_MOVER, ew, eh)
    w:ClearAllPoints()
    if RC.warnHolder then
        w:SetPoint("CENTER", RC.warnHolder, "CENTER")
    else
        w:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    end
end

local function BuildWarn()
    if RC.warn then return RC.warn end
    local w = CreateFrame("Frame", "GravityUI_LowManaWarning", UIParent)
    w:SetSize(400, 80)
    w:SetFrameStrata("FULLSCREEN")
    w.text = w:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(w.text, 48, "OUTLINE")
    w.text:SetPoint("CENTER")
    w.text:SetText("LOW MANA")
    local ag = w:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(0.6)
    a:SetDuration(0.4)
    w.anim = ag
    w:Hide()
    RC.warn = w
    return w
end

-- one-time move of the old offset sliders (x / y from screen center + 120)
-- into the Edit Mode element; default offsets keep the default position
local function MigrateLowManaPos()
    local c = DB().lowMana
    if type(c) ~= "table" or (c.x == nil and c.y == nil) then return end
    local x, y = tonumber(c.x) or 0, tonumber(c.y) or 0
    local movers = GUI.db and GUI.db.profile and GUI.db.profile.movers
    if (x ~= 0 or y ~= 0) and type(movers) == "table" and movers[LOWMANA_MOVER] == nil then
        GUI:SetMoverPosition(LOWMANA_MOVER, { point = "CENTER", rel = "UIParent", relPoint = "CENTER",
            x = x, y = 120 + y, auto = false })
    end
    c.x, c.y = nil, nil
end

function BR:HideLowMana()
    RC.warnPreview = nil
    if RC.warnTimer then RC.warnTimer:Cancel(); RC.warnTimer = nil end
    if RC.warn then
        RC.warn.anim:Stop()
        RC.warn:Hide()
    end
end

-- Edit Mode: a steady preview at the element while the warning is on
function BR:UpdateLowManaPreview()
    local c = DB().lowMana
    local want = self:IsEnabled() and c.enabled and GUI:IsUnlocked()
        and not (GUI.IsMoverFiltered and GUI:IsMoverFiltered(LOWMANA_MOVER))
    if want then
        BuildWarn()
        if RC.warnTimer then RC.warnTimer:Cancel(); RC.warnTimer = nil end
        RC.warnPreview = true
        RC.warn.text:SetText("LOW MANA (preview)")
        StyleWarn()
        RC.warn.anim:Stop()
        RC.warn:Show()
    elseif RC.warnPreview then
        self:HideLowMana()
    end
end

function BR:ShowLowMana(force)
    local c = DB().lowMana
    BuildWarn()
    if not force then
        if not c.enabled or BR.role ~= "HEALER" or not IsInGroup() or InCombatLockdown() then return end
        local pct = ManaPercent()
        if not pct or pct > (c.threshold or 80) then return end
    end
    RC.warnPreview = nil
    RC.warn.text:SetText(force and "LOW MANA (preview)" or "LOW MANA")
    StyleWarn()
    RC.warn:Show()
    RC.warn.anim:Play()
    if RC.warnTimer then RC.warnTimer:Cancel() end
    RC.warnTimer = C_Timer.NewTimer(c.duration or 10, function()
        RC.warnTimer = nil
        RC.warn.anim:Stop()
        RC.warn:Hide()
        -- back to the steady preview while Edit Mode is still open
        if GUI:IsUnlocked() then BR:UpdateLowManaPreview() end
    end)
end

-------------------------------------------------------------------------------
-- Ready check flow (events from BuffReminder.lua)
-------------------------------------------------------------------------------
function BR:OnReadyCheck(initiator, timeLeft)
    local db = DB()
    timeLeft = Plain(timeLeft) or 35
    if db.enabled and RC.frame then
        RC.active = true
        RC.sawListener, RC.test = nil, nil
        self:UpdateReadyCheckFrame()
        if RC.hideTimer then RC.hideTimer:Cancel() end
        RC.hideTimer = C_Timer.NewTimer(math.max(5, timeLeft + 1), function()
            RC.hideTimer = nil
            if not GUI:IsUnlocked() then BR:HideReadyCheck() end
        end)
    end
    self:ShowLowMana()
    if self.RaidStatusReadyCheck then self:RaidStatusReadyCheck(initiator, timeLeft) end
end

function BR:OnReadyCheckConfirm(unit, isReady)
    -- you answered (the initiator never gets the question: no listener seen)
    if RC.active and not RC.test and RC.sawListener and DB().hideOnAnswer ~= false and not GUI:IsUnlocked()
        and type(unit) == "string" and not (issecretvalue and issecretvalue(unit)) then
        local ok, me = pcall(UnitIsUnit, unit, "player")
        if ok and me == true then self:HideReadyCheck() end
    end
    if self.RaidStatusConfirm then self:RaidStatusConfirm(unit, isReady) end
end

function BR:OnReadyCheckFinished(...)
    if RC.active then
        if RC.hideTimer then RC.hideTimer:Cancel() end
        RC.hideTimer = C_Timer.NewTimer(2, function()
            RC.hideTimer = nil
            if not GUI:IsUnlocked() then BR:HideReadyCheck() end
        end)
    end
    if self.RaidStatusFinished then self:RaidStatusFinished(...) end
end

-- the click layer lets go of the frame before the lockdown starts (an anchor
-- target of a secure frame cannot be moved / resized in combat)
function BR:ReadyCheckEnterCombat()
    if RC.clickLayer and not InCombatLockdown() then
        RC.clickLayer:Hide()
        RC.clickLayer:ClearAllPoints()
        RC.clicksAnchored = false
    end
    if RC.active then self:HideReadyCheck() end
end

function BR:ReadyCheckLeaveCombat()
    if RC.active then self:UpdateReadyCheckFrame() end
end

-------------------------------------------------------------------------------
-- Setup
-------------------------------------------------------------------------------
function BR:SetupReadyCheck()
    if RC.frame then return end
    local w, h = HolderSize()
    RC.holder = GUI:CreateMover(MOVER, "Ready Check Consumables", w, h, { "CENTER", "CENTER", 0, 150 })
    local f = CreateFrame("Frame", "GravityUI_ReadyCheckConsumables", UIParent)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(50)
    GUI:Style(f, "transparent")
    f:Hide()
    RC.frame = f
    RC.clickLayer = CreateFrame("Frame", "GravityUI_ReadyCheckClicks", UIParent)
    RC.clickLayer:SetFrameStrata("DIALOG")
    RC.clickLayer:SetFrameLevel(80)
    RC.clickLayer:SetAllPoints(f)
    RC.clicksAnchored = true
    RC.clickLayer:Hide()
    -- follow Blizzard's window; once it closes (you answered) close with it
    -- (option) or stay at the Edit Mode position
    local acc = 0
    f:SetScript("OnUpdate", function(_, e)
        acc = acc + e
        if acc < 0.25 then return end
        acc = 0
        local l = Listener()
        if RC.active and not RC.test and not GUI:IsUnlocked() then
            if l then
                RC.sawListener = true
            elseif RC.sawListener and DB().hideOnAnswer ~= false then
                BR:HideReadyCheck()
                return
            end
        end
        if RC.attached and not l and not InCombatLockdown() then Anchor() end
    end)
    if self.EditTabs then GUI:SetMoverSettings(MOVER, self:EditTabs("readycheck")) end
    -- low mana warning element
    RC.warnHolder = GUI:CreateMover(LOWMANA_MOVER, "Low Mana Warning", 200, 60, LOWMANA_DEFAULT)
    BuildWarn()
    MigrateLowManaPos()
    if self.EditTabs then GUI:SetMoverSettings(LOWMANA_MOVER, self:EditTabs("lowmana")) end
end

function BR:ApplyReadyCheck()
    if not RC.frame then return end
    local db = DB()
    MigrateLowManaPos()     -- profile switches / imports with old offsets
    GUI:SetMoverEnabled(MOVER, db.enabled and true or false)
    GUI:SetMoverEnabled(LOWMANA_MOVER, db.lowMana.enabled and true or false)
    local w, h = HolderSize()
    GUI:SetMoverSize(MOVER, w, h)
    StyleWarn()
    self:UpdateLowManaPreview()
    if GUI:IsUnlocked() and db.enabled then
        self:UpdateReadyCheckFrame()
    elseif RC.active then
        self:UpdateReadyCheckFrame()
    else
        RC.frame:Hide()
        if RC.clickLayer and not InCombatLockdown() then RC.clickLayer:Hide() end
    end
end

-- simulate a ready check (options button / slash command)
function BR:TestReadyCheck()
    if not self:IsEnabled() then return end
    RC.active = true
    RC.test = true
    self:UpdateReadyCheckFrame()
    if RC.hideTimer then RC.hideTimer:Cancel() end
    RC.hideTimer = C_Timer.NewTimer(20, function()
        RC.hideTimer = nil
        if not GUI:IsUnlocked() then BR:HideReadyCheck() end
    end)
    self:ShowLowMana(true)
    if self.TestRaidStatus then self:TestRaidStatus() end
end

-------------------------------------------------------------------------------
-- Edit Mode "Elements" list: switch the ready check bar and the low mana
-- warning on / off there (also while they are off)
-------------------------------------------------------------------------------
if GUI.RegisterOptionalMover then
    local function Available()
        if not BR:IsEnabled() then return false, "Module Buff Reminder is off" end
        return true
    end
    GUI:RegisterOptionalMover({
        key = LOWMANA_MOVER, label = "Low Mana Warning", category = "Buff Reminder",
        desc = "Big LOW MANA text for healers below the threshold on a ready check.",
        page = "buffreminder", tab = "readycheck",
        isEnabled = function() return GUI.db and DB().lowMana.enabled and true or false end,
        setEnabled = function(on)
            DB().lowMana.enabled = on and true or false
            BR:Apply()
        end,
        isAvailable = Available,
    })
    GUI:RegisterOptionalMover({
        key = MOVER, label = "Ready Check Consumables", category = "Buff Reminder",
        desc = "Food, flask, weapon enhancements, runes and potions on a ready check.",
        page = "buffreminder", tab = "readycheck",
        isEnabled = function() return GUI.db and DB().enabled and true or false end,
        setEnabled = function(on)
            DB().enabled = on and true or false
            BR:Apply()
        end,
        isAvailable = Available,
    })
end
