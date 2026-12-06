-------------------------------------------------------------------------------
-- GravityUI - Cooldown Manager: option widgets
--   icon strip  live icons of a bar (+ entries not shown right now), drag to
--               reorder, click to select, right-click to remove, "+" picker
--   picker      add spells / items / trinkets / racial / presets / cast-timer
--               buffs by id or from suggestions (Blizzard's catalog, hidden
--               spells, usable bag items)
--   hidden list hidden spells of the current spec (click restores)
--   spell label icon + name of a spell id (for id edit boxes)
-------------------------------------------------------------------------------
local _, GUI = ...
local CDM = GUI:GetModule("CooldownManager")
if not CDM or CDM.broken then return end
CDM.broken = true

local W = GUI.Widgets
local T = GUI.Theme
local ID, SafeCall = CDM.ID, CDM.SafeCall
local issecretvalue = CDM.issecretvalue

local SLOT, GAP, ROWS = 32, 4, 3

local function Tip(owner, lines)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    for i, l in ipairs(lines) do
        if i == 1 then GameTooltip:AddLine(l, 1, 1, 1) else GameTooltip:AddLine(l, 0.75, 0.77, 0.8, true) end
    end
    GameTooltip:Show()
end

local function IconButton(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    GUI:CreateBackdrop(b)
    GUI:SetBackdropColor(b, 0, 0, 0, 0.6)
    GUI:SetBorderColor(b, T:Color("border"))
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetPoint("TOPLEFT", 1, -1)
    b.tex:SetPoint("BOTTOMRIGHT", -1, 1)
    b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.dim = W:Tex(b, "OVERLAY")
    b.dim:SetAllPoints(b.tex)
    b.dim:SetVertexColor(0, 0, 0, 0.6)
    b.dim:Hide()
    return b
end

-------------------------------------------------------------------------------
-- Items shown in the strip
-------------------------------------------------------------------------------
function CDM:StripItems(key)
    local out, seen = {}, {}
    local entries = self:GetEntries(key) or {}
    local byID = {}
    for _, e in ipairs(entries) do
        if e.t == "spell" and ID(e.id) then byID[e.id] = byID[e.id] or e end
    end

    -- synced built-in bar: Blizzard's full list (inactive / not shown = dimmed),
    -- minus hidden spells and spells claimed by another bar, then own entries
    if self:IsSynced(key) then
        local fam = self:BarFamily(key)
        local liveCD, liveOwn = {}, {}
        for _, it in ipairs(self.barItems[key] or {}) do
            if it.own then
                liveOwn[it.entry] = it
            else
                local d = self:PeekFD(it.frame)
                if d and d.cdID then liveCD[d.cdID] = true end
                for _, id in ipairs(it.ids or {}) do liveCD["s" .. id] = true end
            end
        end
        local tracked = {}
        for _, b in ipairs(self:BlizzardList(key)) do
            local skip = false
            for _, id in ipairs(b.ids) do
                tracked[id] = true
                if self:IsHidden(fam, id) then skip = true end
            end
            local owner = not skip and self:RouteOf(fam, b.ids)
            if owner and owner ~= key then skip = true end
            local ek = "spell:" .. b.sid
            if not skip and not seen[ek] then
                seen[ek] = true
                local live = (b.cdID and liveCD[b.cdID]) or liveCD["s" .. b.sid] or false
                out[#out + 1] = { sid = b.sid, cdID = b.cdID, live = live and true or false,
                                  name = self:SpellName(b.sid) or ("Spell " .. b.sid), tex = self:SpellIcon(b.sid),
                                  sub = live and "Blizzard Cooldown Settings" or "Blizzard Cooldown Settings - not shown right now" }
            end
        end
        for _, e in ipairs(entries) do
            local ek = self:EntryKey(e)
            if ek and not seen[ek] and not (e.t == "spell" and tracked[e.id]) then
                seen[ek] = true
                local name, tex, sub = self:EntryInfo(e)
                local it = liveOwn[e]
                if it then
                    local ok, t = pcall(it.frame.Icon.GetTexture, it.frame.Icon)
                    if ok and t and not issecretvalue(t) then tex = t end
                end
                out[#out + 1] = { entry = e, sid = e.t == "spell" and e.id or nil, own = it ~= nil, live = it ~= nil,
                                  name = name, tex = tex, sub = it and sub or ((sub or "") .. " - not shown right now") }
            end
        end
        return out
    end

    for _, it in ipairs(self.barItems[key] or {}) do
        local e, name, tex, sub = it.entry, nil, nil, nil
        if it.own then
            name, tex, sub = self:EntryInfo(e)
            local ok, t = pcall(it.frame.Icon.GetTexture, it.frame.Icon)
            if ok and t and not issecretvalue(t) then tex = t end
        else
            for _, id in ipairs(it.ids or {}) do
                if byID[id] then e = byID[id] break end
            end
            name = self:SpellName(it.sid) or ("Spell " .. tostring(it.sid))
            tex = self:SpellIcon(it.sid)
            sub = "Blizzard Cooldown Manager"
        end
        local ek = (e and self:EntryKey(e)) or (it.sid and ("spell:" .. it.sid))
        if ek and not seen[ek] then
            seen[ek] = true
            out[#out + 1] = { entry = e, sid = it.sid, own = it.own, live = true, name = name, tex = tex, sub = sub }
        end
    end
    for _, e in ipairs(entries) do
        local ek = self:EntryKey(e)
        if ek and not seen[ek] then
            seen[ek] = true
            local name, tex, sub = self:EntryInfo(e)
            out[#out + 1] = { entry = e, sid = e.t == "spell" and e.id or nil, live = false, name = name, tex = tex,
                              sub = (sub or "") .. " - not shown right now" }
        end
    end
    return out
end

-------------------------------------------------------------------------------
-- Icon strip
-------------------------------------------------------------------------------
function CDM:CreateIconStrip(parent, width, key)
    local strip = CreateFrame("Frame", nil, parent)
    local perRow = math.max(4, math.floor((width + GAP) / (SLOT + GAP)))
    local gridH = ROWS * (SLOT + GAP)
    strip:SetSize(width, gridH + 30)
    strip.buttons = {}
    strip.items = {}

    local marker = W:Tex(strip, "OVERLAY")
    marker:SetSize(2, SLOT)
    marker:Hide()
    local ghost = CreateFrame("Frame", nil, UIParent)
    ghost:SetSize(SLOT, SLOT)
    ghost:SetFrameStrata("TOOLTIP")
    ghost.tex = ghost:CreateTexture(nil, "ARTWORK")
    ghost.tex:SetAllPoints()
    ghost.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    ghost:SetAlpha(0.8)
    ghost:Hide()

    local info = W:Text(strip, 11, "textDim")
    info:SetPoint("BOTTOMLEFT", 0, 6)
    info:SetPoint("RIGHT", strip, "RIGHT", -250, 0)

    local function Selected()
        local sel = strip.selected
        for _, it in ipairs(strip.items) do
            if it.key == sel then return it end
        end
        return nil
    end

    local moveTo = W:Dropdown(strip, nil, 150, function()
        local out = { { value = "", text = "Move to group..." } }
        local it = Selected()
        if it then
            for _, k in ipairs(CDM:BarKeys()) do
                if k ~= key and CDM:BarFamily(k) == CDM:BarFamily(key) and (it.entry == nil or CDM:EntryAllowed(k, it.entry)) then
                    out[#out + 1] = { value = k, text = CDM:BarLabel(k) }
                end
            end
        end
        return out
    end, function() return "" end, function(v)
        local it = Selected()
        if it and v ~= "" then
            CDM:MoveDisplayed(key, it, v)
            strip.selected = nil
            C_Timer.After(0.25, function() strip:Refresh() end)
        end
    end)
    moveTo:SetPoint("BOTTOMRIGHT", strip, "BOTTOMRIGHT", -88, 2)
    local remove = W:Button(strip, "Remove", 80, 22, function()
        local it = Selected()
        if not it then return end
        CDM:RemoveDisplayed(key, it)
        strip.selected = nil
        C_Timer.After(0.25, function() strip:Refresh() end)
    end, "danger")
    remove:SetPoint("BOTTOMRIGHT", strip, "BOTTOMRIGHT", 0, 2)

    local function SlotXY(i)
        local col, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
        return col * (SLOT + GAP), -row * (SLOT + GAP)
    end

    local function CursorIndex()
        local x, y = GetCursorPosition()
        local s = strip:GetEffectiveScale()
        x, y = x / s, y / s
        local l, t = strip:GetLeft(), strip:GetTop()
        if not l then return nil end
        local col = math.floor((x - l + (SLOT + GAP) / 2) / (SLOT + GAP))
        local row = math.floor((t - y) / (SLOT + GAP))
        col = math.max(0, math.min(perRow, col))
        row = math.max(0, math.min(ROWS - 1, row))
        return math.min(row * perRow + col + 1, #strip.items + 1)
    end

    local function StopDrag()
        strip:SetScript("OnUpdate", nil)
        strip.dragging, strip.dragFrom = nil, nil
        ghost:Hide()
        marker:Hide()
    end

    local function Drop()
        local from = strip.dragFrom
        local to = CursorIndex()
        StopDrag()
        if not from or not to or to == from or to == from + 1 then return end
        local list = {}
        for _, it in ipairs(strip.items) do list[#list + 1] = it end
        local moved = table.remove(list, from)
        if to > from then to = to - 1 end
        table.insert(list, math.min(to, #list + 1), moved)
        CDM:ReorderBar(key, list)
        C_Timer.After(0.3, function() strip:Refresh() end)
    end

    local function DragUpdate()
        if not strip.dragFrom then StopDrag() return end
        local x, y = GetCursorPosition()
        if not strip.dragging then
            if math.abs(x - strip.downX) + math.abs(y - strip.downY) < 6 then return end
            strip.dragging = true
            local it = strip.items[strip.dragFrom]
            ghost.tex:SetTexture(it and it.tex or 134400)
            ghost:Show()
        end
        local s = UIParent:GetEffectiveScale()
        ghost:ClearAllPoints()
        ghost:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / s, y / s)
        local idx = CursorIndex()
        if idx then
            local sx, sy = SlotXY(idx)
            marker:ClearAllPoints()
            marker:SetPoint("TOPLEFT", strip, "TOPLEFT", sx - GAP / 2 - 1, sy)
            marker:SetVertexColor(T:Accent())
            marker:Show()
        end
    end

    local function Button(i)
        local b = strip.buttons[i]
        if b then return b end
        b = IconButton(strip, SLOT)
        b.plus = W:Text(b, 20, "textDim")
        b.plus:SetPoint("CENTER", 0, 1)
        b.plus:SetText("+")
        b:SetScript("OnMouseDown", function(self, btn)
            if btn ~= "LeftButton" or self.isPlus or CDM:IsSynced(key) then return end
            strip.dragFrom = self.index
            strip.downX, strip.downY = GetCursorPosition()
            strip:SetScript("OnUpdate", DragUpdate)
        end)
        b:SetScript("OnMouseUp", function(self, btn)
            if self.isPlus then
                if btn == "LeftButton" then CDM:OpenPicker(key) end
                return
            end
            if btn == "LeftButton" then
                if strip.dragging then
                    Drop()
                else
                    StopDrag()
                    local it = strip.items[self.index]
                    strip.selected = (it and strip.selected ~= it.key) and it.key or nil
                    strip:Refresh()
                end
            elseif btn == "RightButton" or btn == "MiddleButton" then
                StopDrag()
                local it = strip.items[self.index]
                if it then
                    CDM:RemoveDisplayed(key, it)
                    C_Timer.After(0.25, function() strip:Refresh() end)
                end
            end
        end)
        b:SetScript("OnEnter", function(self)
            if self.isPlus then
                Tip(self, { "Add", "Spells, items, trinkets, racial abilities" .. (CDM:BarFamily(key) == "buff" and ", cast-timer buffs" or "") .. "." })
                return
            end
            local it = strip.items[self.index]
            if not it then return end
            Tip(self, { it.name or "?", it.sub or "", CDM:IsSynced(key)
                and "Click to select - right-click to hide. Order follows Blizzard: turn off sync to reorder."
                or "Drag to reorder - click to select - right-click to remove" })
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        strip.buttons[i] = b
        return b
    end

    function strip:Refresh()
        if not CDM:BarDB(key) then return end
        local items = CDM:StripItems(key)
        for _, it in ipairs(items) do
            it.key = (it.entry and CDM:EntryKey(it.entry)) or ("spell:" .. tostring(it.sid))
        end
        self.items = items
        local cap = perRow * ROWS - 1
        local n = math.min(#items, cap)
        local r, g, bl = T:Accent()
        for i = 1, n + 1 do
            local b = Button(i)
            local x, y = SlotXY(i)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", self, "TOPLEFT", x, y)
            b.index = i
            if i <= n then
                local it = items[i]
                b.isPlus = false
                b.plus:Hide()
                b.tex:SetTexture(it.tex or 134400)
                b.tex:Show()
                b.dim:SetShown(not it.live)
                if it.key == self.selected then
                    GUI:SetBorderColor(b, r, g, bl, 1)
                else
                    GUI:SetBorderColor(b, T:Color("border"))
                end
            else
                b.isPlus = true
                b.tex:Hide()
                b.dim:Hide()
                b.plus:Show()
                GUI:SetBorderColor(b, r, g, bl, 0.6)
            end
            b:Show()
        end
        for i = n + 2, #self.buttons do self.buttons[i]:Hide() end
        local sel = Selected()
        if sel then
            info:SetText(T:AccentText(sel.name or "?") .. "  " .. (sel.sub or ""))
        elseif CDM.specID then
            if #items == 0 then
                info:SetText("No icons yet - click + to add some.")
            elseif CDM:IsSynced(key) then
                info:SetText("Order follows Blizzard's Cooldown Settings - turn off sync to reorder.")
            else
                info:SetText("Drag to reorder, click to select, right-click to remove.")
            end
        else
            info:SetText("Waiting for your " .. CDM.SPEC_WORD .. "...")
        end
        W:SetEnabled(moveTo, sel ~= nil)
        W:SetEnabled(remove, sel ~= nil)
        moveTo:Refresh()
    end

    -- live updates while visible (coalesced)
    local pendingRefresh = false
    local function Soon()
        if pendingRefresh or not strip:IsVisible() or strip.dragging then return end
        pendingRefresh = true
        C_Timer.After(0.3, function()
            pendingRefresh = false
            if strip:IsVisible() and not strip.dragging then strip:Refresh() end
        end)
    end
    GUI:On("CDM_UPDATED", strip, Soon)
    GUI:On("CDM_CHANGED", strip, Soon)
    -- listen only while shown (discarded pages must not stay registered)
    strip:SetScript("OnShow", function(self)
        GUI:On("CDM_UPDATED", self, Soon)
        GUI:On("CDM_CHANGED", self, Soon)
        self:Refresh()
    end)
    strip:SetScript("OnHide", function(self)
        GUI:Off("CDM_UPDATED", self)
        GUI:Off("CDM_CHANGED", self)
    end)
    strip:Refresh()
    strip.layoutHeight = strip:GetHeight()
    return strip
end

-------------------------------------------------------------------------------
-- Hidden spells (current spec)
-------------------------------------------------------------------------------
function CDM:CreateHiddenList(parent, width)
    local f = CreateFrame("Frame", nil, parent)
    local perRow = math.max(4, math.floor((width + GAP) / (SLOT + GAP)))
    f:SetSize(width, 2 * (SLOT + GAP) + 18)
    f.buttons = {}
    local empty = W:Text(f, 11, "textDim")
    empty:SetPoint("TOPLEFT", 0, -8)
    empty:SetText("No hidden spells in this " .. CDM.SPEC_WORD .. ".")
    local hint = W:Text(f, 11, "textDim")
    hint:SetPoint("BOTTOMLEFT", 0, 2)
    hint:SetText("Click a spell to show it again.")

    function f:Refresh()
        local list = {}
        for _, fam in ipairs({ "cd", "buff" }) do
            for _, id in ipairs(CDM:HiddenList(fam)) do list[#list + 1] = { fam = fam, id = id } end
        end
        local n = math.min(#list, perRow * 2)
        for i = 1, n do
            local b = self.buttons[i]
            if not b then
                b = IconButton(self, SLOT)
                b:SetScript("OnClick", function(btn)
                    if btn.data then CDM:SetHidden(btn.data.fam, btn.data.id, false) end
                    C_Timer.After(0.2, function() f:Refresh() end)
                end)
                b:SetScript("OnEnter", function(btn)
                    local dd = btn.data
                    if dd then Tip(btn, { CDM:SpellName(dd.id) or ("Spell " .. dd.id),
                        (dd.fam == "buff" and "Buff" or "Cooldown") .. " - click to show again" }) end
                end)
                b:SetScript("OnLeave", GameTooltip_Hide)
                self.buttons[i] = b
            end
            b.data = list[i]
            b.tex:SetTexture(CDM:SpellIcon(list[i].id) or 134400)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", ((i - 1) % perRow) * (SLOT + GAP), -math.floor((i - 1) / perRow) * (SLOT + GAP))
            b:Show()
        end
        for i = n + 1, #self.buttons do self.buttons[i]:Hide() end
        empty:SetShown(n == 0)
        hint:SetShown(n > 0)
    end
    local function OnChanged() if f:IsVisible() then f:Refresh() end end
    GUI:On("CDM_CHANGED", f, OnChanged)
    f:SetScript("OnShow", function(self)
        GUI:On("CDM_CHANGED", self, OnChanged)
        self:Refresh()
    end)
    f:SetScript("OnHide", function(self) GUI:Off("CDM_CHANGED", self) end)
    f:Refresh()
    f.layoutHeight = f:GetHeight()
    return f
end

-------------------------------------------------------------------------------
-- Spell label (icon + name for an id getter)
-------------------------------------------------------------------------------
function CDM:CreateSpellLabel(parent, width, getID)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 24)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(20, 20)
    f.icon:SetPoint("LEFT")
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.text = W:Text(f, 12)
    f.text:SetPoint("LEFT", f.icon, "RIGHT", 6, 0)
    f.text:SetPoint("RIGHT")
    function f:Refresh()
        local id = ID(getID())
        if id then
            self.icon:SetTexture(CDM:SpellIcon(id) or 134400)
            self.icon:Show()
            self.text:SetText(CDM:SpellName(id) or "|cffff5555Unknown spell|r")
        else
            self.icon:Hide()
            self.text:SetText("|cff888888-|r")
        end
    end
    f:Refresh()
    f.layoutHeight = 24
    return f
end

-------------------------------------------------------------------------------
-- Picker
-------------------------------------------------------------------------------
local picker

local function CategorySpells(cats)
    local out, seen = {}, {}
    local CV = C_CooldownViewer
    if not CV or not CV.GetCooldownViewerCategorySet then return out end
    for _, cat in ipairs(cats) do
        local ok, set = pcall(CV.GetCooldownViewerCategorySet, cat, true)
        if ok and type(set) == "table" and not issecretvalue(set) then
            for _, cdID in ipairs(set) do
                local okI, info = pcall(CV.GetCooldownViewerCooldownInfo, cdID)
                if okI and type(info) == "table" and not issecretvalue(info) then
                    local sid = ID(info.spellID) or ID(info.overrideSpellID)
                    if sid and not seen[sid] then
                        seen[sid] = true
                        local known = info.isKnown
                        if issecretvalue(known) then known = true end
                        out[#out + 1] = { id = sid, known = known ~= false }
                    end
                end
            end
        end
    end
    return out
end

local function BagItems()
    local out, seen = {}, {}
    if not (C_Container and C_Container.GetContainerNumSlots and C_Item and C_Item.GetItemSpell) then return out end
    for bag = 0, 4 do
        local n = SafeCall(C_Container.GetContainerNumSlots, bag) or 0
        for slot = 1, n do
            local id = ID(SafeCall(C_Container.GetContainerItemID, bag, slot))
            if id and not seen[id] then
                seen[id] = true
                local ok, name = pcall(C_Item.GetItemSpell, id)
                if ok and name and not issecretvalue(name) then out[#out + 1] = id end
            end
        end
    end
    return out
end

local CAT = Enum and Enum.CooldownViewerCategory or {}
local CD_CATS = { CAT.Essential or 0, CAT.Utility or 1 }
local BUFF_CATS = { CAT.TrackedBuff or 2 }

local function OnBar(key, id)
    if CDM:FindEntry(key, "spell:" .. id) then return true end
    for _, it in ipairs(CDM.barItems[key] or {}) do
        for _, x in ipairs(it.ids or {}) do if x == id then return true end end
    end
    return false
end

local function BuildPicker()
    local f = W:Window("GravityUIv2_CDMPicker", 480, 560, "Add to group")
    f:SetFrameStrata("DIALOG")
    local y = -56
    local function Row(h) local r = y; y = y - h; return r end

    local state = { spell = "", item = "", dur = "10" }
    local function Add(entry)
        if CDM:AddEntry(f.key, entry) then
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            C_Timer.After(0.25, function() if f:IsShown() then f:Populate() end end)
            GUI:NotifySettingsChanged()
        end
    end

    -- by id
    local r1 = Row(32)
    local lbl1 = W:Text(f, 12)
    lbl1:SetPoint("TOPLEFT", 16, r1 - 5)
    lbl1:SetText("Spell ID")
    local spellBox = W:EditBox(f, nil, 110, function() return state.spell end, function(v) state.spell = v end)
    spellBox:SetPoint("TOPLEFT", 110, r1)
    local addSpell = W:Button(f, "Add spell", 110, 24, function()
        spellBox.editBox:ClearFocus()
        local id = ID(tonumber(state.spell))
        if not id or not CDM:SpellName(id) then CDM:Print("Unknown spell ID.") return end
        Add({ t = "spell", id = id })
    end, "primary")
    addSpell:SetPoint("LEFT", spellBox, "RIGHT", 8, 0)
    f.durLabel = W:Text(f, 12)
    f.durLabel:SetPoint("LEFT", addSpell, "RIGHT", 10, 0)
    f.durLabel:SetText("")

    local r2 = Row(32)
    f.lbl2 = W:Text(f, 12)
    f.lbl2:SetPoint("TOPLEFT", 16, r2 - 5)
    f.box2 = W:EditBox(f, nil, 110, function() return f.isBuff and state.dur or state.item end,
        function(v) if f.isBuff then state.dur = v else state.item = v end end)
    f.box2:SetPoint("TOPLEFT", 110, r2)
    f.add2 = W:Button(f, "", 110, 24, function()
        f.box2.editBox:ClearFocus()
        spellBox.editBox:ClearFocus()
        if f.isBuff then
            local id, dur = ID(tonumber(state.spell)), tonumber(state.dur)
            if not id or not CDM:SpellName(id) then CDM:Print("Enter the spell ID of the cast above.") return end
            if not dur or dur <= 0 or dur > 600 then CDM:Print("Enter a duration between 1 and 600 seconds.") return end
            Add({ t = "buff", id = id, dur = dur })
        else
            local id = ID(tonumber(state.item))
            if not id or id < 100 then CDM:Print("Unknown item ID.") return end
            Add({ t = "item", id = id })
        end
    end, "primary")
    f.add2:SetPoint("LEFT", f.box2, "RIGHT", 8, 0)

    -- quick adds (cooldown bars)
    local r3 = Row(34)
    f.quick = CreateFrame("Frame", nil, f)
    f.quick:SetPoint("TOPLEFT", 16, r3)
    f.quick:SetSize(440, 26)
    local qx = 0
    for _, q in ipairs({
        { "Trinket 1", { t = "slot", slot = 13 } }, { "Trinket 2", { t = "slot", slot = 14 } },
        { "Racial", { t = "racial" } }, { "Healthstone", { t = "preset", key = "healthstone" } },
    }) do
        local b = W:Button(f.quick, q[1], 100, 24, function() Add({ t = q[2].t, slot = q[2].slot, key = q[2].key }) end)
        b:SetPoint("LEFT", qx, 0)
        qx = qx + 106
    end

    local r4 = Row(26)
    local head = W:AccentText(f, 12)
    head:SetPoint("TOPLEFT", 16, r4 - 4)
    head:SetText("SUGGESTIONS")
    f.sub = W:Text(f, 11, "textDim")
    f.sub:SetPoint("LEFT", head, "RIGHT", 10, 0)

    local sf, child = W:ScrollArea(f)
    sf:SetPoint("TOPLEFT", 12, y - 4)
    sf:SetPoint("BOTTOMRIGHT", -12, 12)
    child:SetWidth(440)
    f.child = child
    f.buttons = {}

    function f:Populate()
        local key = self.key
        if not CDM:BarDB(key) then self:Hide() return end
        self.isBuff = CDM:BarFamily(key) == "buff"
        self.title:SetText("Add to: " .. CDM:BarLabel(key))
        self.lbl2:SetText(self.isBuff and "Duration (s)" or "Item ID")
        self.add2.text:SetText(self.isBuff and "Add cast timer" or "Add item")
        self.durLabel:SetText(self.isBuff and "|cff888888tracked buff|r" or "")
        self.box2:Refresh()
        self.quick:SetShown(not self.isBuff)
        self.sub:SetText(self.isBuff and "Blizzard's tracked buffs, hidden buffs" or "Blizzard's cooldowns, hidden spells, usable bag items")

        local list = {}
        local fam = self.isBuff and "buff" or "cd"
        for _, s in ipairs(CategorySpells(self.isBuff and BUFF_CATS or CD_CATS)) do
            if not OnBar(key, s.id) then
                list[#list + 1] = { entry = { t = "spell", id = s.id }, id = s.id, known = s.known,
                                    hidden = CDM:IsHidden(fam, s.id) }
            end
        end
        for _, id in ipairs(CDM:HiddenList(fam)) do
            local dup = false
            for _, it in ipairs(list) do if it.id == id then dup = true break end end
            if not dup and not OnBar(key, id) then
                list[#list + 1] = { entry = { t = "spell", id = id }, id = id, known = true, hidden = true }
            end
        end
        if not self.isBuff then
            for _, itemID in ipairs(BagItems()) do
                if not CDM:FindEntry(key, "item:" .. itemID) then
                    list[#list + 1] = { entry = { t = "item", id = itemID }, item = itemID, known = true }
                end
            end
        end
        table.sort(list, function(a, b)
            if (a.known and 1 or 0) ~= (b.known and 1 or 0) then return a.known end
            local na = a.item and (CDM:ItemName(a.item) or "") or (CDM:SpellName(a.id) or "")
            local nb = b.item and (CDM:ItemName(b.item) or "") or (CDM:SpellName(b.id) or "")
            return na < nb
        end)
        local per = 11
        for i, it in ipairs(list) do
            local b = self.buttons[i]
            if not b then
                b = IconButton(self.child, 36)
                b:SetScript("OnClick", function(btn) if btn.data then Add(btn.data.entry) end end)
                b:SetScript("OnEnter", function(btn)
                    local dd = btn.data
                    if not dd then return end
                    local name = dd.item and (CDM:ItemName(dd.item) or ("Item " .. dd.item)) or (CDM:SpellName(dd.id) or ("Spell " .. dd.id))
                    local notes = {}
                    if dd.hidden then notes[#notes + 1] = "hidden" end
                    if not dd.known then notes[#notes + 1] = "not learned" end
                    Tip(btn, { name, (dd.item and "Item " .. dd.item or "Spell " .. dd.id)
                        .. (#notes > 0 and (" - " .. table.concat(notes, ", ")) or ""), "Click to add" })
                end)
                b:SetScript("OnLeave", GameTooltip_Hide)
                self.buttons[i] = b
            end
            b.data = it
            b.tex:SetTexture(it.item and CDM:ItemIcon(it.item) or CDM:SpellIcon(it.id) or 134400)
            b.dim:SetShown(not it.known)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", ((i - 1) % per) * 40, -math.floor((i - 1) / per) * 40)
            b:Show()
        end
        for i = #list + 1, #self.buttons do self.buttons[i]:Hide() end
        self.child:SetHeight(math.max(40, math.ceil(#list / per) * 40))
    end
    return f
end

function CDM:OpenPicker(key)
    if not picker then picker = BuildPicker() end
    picker.key = key
    picker:Show()
    picker:Populate()
end

CDM.broken = nil
