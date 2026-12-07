-------------------------------------------------------------------------------
-- GravityUI - Party & Raid: click casting options
--
-- Tab "Click Casting" of the Party & Raid page (handed to Options.lua via
-- PR.optionTabs.clickcast; this file loads before Options.lua):
--   General   enable, frames, down click, stuck targeting, mouseover casting
--   Bindings  spec selector ("All specs" + the class specs), quickbind mode,
--             one card per binding (key capture, action, spell / macro /
--             item, cast on, friendly / enemy, out of combat, resurrection,
--             active in solo / party / raid / pvp, order, delete); keys
--             used twice in a list are marked red
--   Help      short explanation
-- Values are read lazily through PR.ClickCast (account-wide data, never
-- captured at build time); every change calls CC:Apply() (queued in combat).
-------------------------------------------------------------------------------
local _, GUI = ...
local PR = GUI:GetModule("PartyRaid")
if not PR then return end

local W = GUI.Widgets
local U = GUI.Utils

local function C() return PR.ClickCast end

local ui = { spec = nil }      -- selected binding list (0 = all specs)
local pages = setmetatable({}, { __mode = "k" })   -- [content] = dynamic tab (rebuilt on structure changes)

local function Icon(tex)
    if not tex then return "" end
    return ("|T%s:14:14:0:0:64:64:5:59:5:59|t "):format(tostring(tex))
end

-- tab whose content is rebuilt when bindings are added / removed / retyped
local function Dynamic(build)
    return function(content, width)
        local D = {}
        function D:Rebuild()
            self.stale = nil
            if self.page then self.page:Hide() end
            local page = CreateFrame("Frame", nil, content)
            page:SetPoint("TOPLEFT")
            page:SetWidth(width + 16)
            local L = W:Layout(page, width)
            self.onRefresh = nil
            build(L, self, width)
            L:CloseSection()
            content:SetHeight(page:GetHeight())
            self.page, self.L = page, L
            if self.onRefresh then self.onRefresh() end
        end
        function D:Refresh()
            if self.stale then self:Rebuild() return end
            if self.L then self.L:Refresh() end
            if self.onRefresh then self.onRefresh() end
        end
        function D:Later()
            C_Timer.After(0, function() D:Rebuild() end)
        end
        D:Rebuild()
        pages[content] = D
        return D
    end
end

-- visible pages now, hidden ones on their next Refresh (pages dropped by
-- the options window are never rebuilt)
local function RebuildAll()
    C_Timer.After(0, function()
        for _, D in pairs(pages) do
            if D.page and D.page:IsVisible() then D:Rebuild() else D.stale = true end
        end
    end)
end

-------------------------------------------------------------------------------
-- General
-------------------------------------------------------------------------------
local function General(L, D)
    local cc = C()
    local function DB() return cc:DB() end
    local function Get(k) return function() return DB()[k] end end
    local function Set(k) return function(v) cc:SetOption(k, v) end end
    local blocked = cc:CliqueLoaded()

    if blocked then
        L:Text("|cffff5555Clique is loaded.|r The built-in click casting stays off while Clique is active. " ..
            "The Party & Raid frames work with Clique; disable Clique to use the bindings here.")
    end

    local S = L:Section("Click Casting")
    local en = S:Toggle("Enable click casting", Get("enabled"), function(v)
        cc:SetEnabled(v)
        RebuildAll()
    end, "Mouse buttons, keys and the mouse wheel cast spells, use items or run macros on the unit under the mouse. " ..
        "While off, no frame is changed.")
    if blocked then W:SetEnabled(en, false) end
    local function On() return not blocked and DB().enabled end
    S:DependAll(On,
        S:Toggle("Also on other unit frames", Get("allFrames"), Set("allFrames"),
            "Blizzard's player, target, focus, party and raid frames and frames of other addons that support click " ..
            "casting. Off: only the Party & Raid frames."),
        S:Toggle("Cast on mouse button down", Get("downClick"), Set("downClick"),
            "Frame bindings react when the button is pressed instead of released. Unit menus can close again " ..
            "right away on release."),
        S:Toggle("Clear stuck spell targeting", Get("clearTargeting"), Set("clearTargeting"),
            "Cancels a spell that is still waiting for a target before the bound spell is cast."),
        S:Toggle("Mouseover casting", function()
            local h = DB().hover
            return not (type(h) == "table" and h.enabled == false)
        end, function(v)
            local db = DB()
            if type(db.hover) ~= "table" then return end
            db.hover.enabled = v and true or false
            cc:Apply()
        end, "Bindings set to \"Mouseover\" work on any unit under the mouse: frames, nameplates and characters " ..
            "in the world. Off: they work on unit frames only."))
    local function HoverOn()
        local h = DB().hover
        return On() and not (type(h) == "table" and h.enabled == false)
    end
    -- stored as "no mouseover casts while ..." (noMounted / noFlying, nil = on);
    -- shown positive: the toggle is on while mouseover casts are allowed
    local function AllowFlag(k)
        return function()
            local h = DB().hover
            return type(h) == "table" and h[k] == false
        end, function(v)
            local db = DB()
            if type(db.hover) ~= "table" then return end
            db.hover[k] = not v
            cc:Apply()
        end
    end
    local g1, s1 = AllowFlag("noMounted")
    S:DependsOn(S:Toggle("Mouseover casts while mounted", g1, s1,
        "Off: mouseover bindings do nothing while you are mounted (no accidental dismount)."), HoverOn)
    local g2, s2 = AllowFlag("noFlying")
    S:DependsOn(S:Toggle("Mouseover casts while flying", g2, s2,
        "Off: mouseover bindings do nothing while you are flying."), HoverOn)

    local status = L:Text(" ")
    D.onRefresh = function()
        local s = cc:Status()
        local text
        if s.clique then
            text = "Status: off (Clique is loaded)."
        elseif not s.active then
            text = "Status: off."
        else
            text = ("Status: active on %d frames - %d mouse button, %d key and %d mouseover bindings."):format(
                s.frames, s.mouse, s.keys, s.hover)
        end
        if InCombatLockdown() then text = text .. " Changes made in combat apply when combat ends." end
        status.text:SetText(text)
    end
end

-------------------------------------------------------------------------------
-- Bindings
-------------------------------------------------------------------------------
local TYPE_ITEMS = {}
for _, t in ipairs({ "spell", "macro", "item", "dispel", "external", "rez", "trinket1", "trinket2", "target", "menu",
                     "focus", "assist", "none" }) do
    TYPE_ITEMS[#TYPE_ITEMS + 1] = { value = t, text = PR.ClickCast and PR.ClickCast.TYPE_LABEL[t] or t }
end

local CAST_ON = {
    { value = "frames", text = "Unit frames" },
    { value = "hover",  text = "Mouseover (anywhere)" },
    { value = "both",   text = "Frames and mouseover" },
}

local SLOT_ITEMS = { { value = 0, text = "None (use item name)" } }
for _, s in ipairs({ 13, 14, 1, 2, 15, 10, 6, 11, 12, 16, 17 }) do
    SLOT_ITEMS[#SLOT_ITEMS + 1] = { value = s, text = (PR.ClickCast and PR.ClickCast.SLOT_NAME[s]) or ("Slot " .. s) }
end

-- spell book scan, cached briefly (dropdowns refresh often)
local spellCache = {}
local function Spells(spec)
    local key = tonumber(spec) or 0
    local c = spellCache[key]
    if c and GetTime() - c.time < 3 then return c.list end
    local list = C():SpellbookSpells(key)
    spellCache[key] = { time = GetTime(), list = list }
    return list
end

local function SpellItems(b)
    local cc = C()
    local out, seen = {}, {}
    for _, s in ipairs(Spells(ui.spec)) do
        out[#out + 1] = { value = s.id, text = Icon(s.icon) .. s.name }
        seen[s.id] = true
    end
    local id = b and tonumber(b.spellID)
    if id and not seen[id] then
        table.insert(out, 1, { value = id, text = Icon(cc.SpellIcon(id)) .. (cc.SpellName(id) or ("Spell " .. id)) })
    end
    if #out == 0 then out[1] = { value = 0, text = "No spells found - type an ID or name" } end
    return out
end

local function MacroItems()
    local out = { { value = "", text = "Own macro text" } }
    for _, m in ipairs(C():Macros()) do
        out[#out + 1] = { value = m.name, text = Icon(m.icon) .. m.name .. (m.char and "  |cff808080(character)|r" or "") }
    end
    return out
end

local function SpecItems()
    local cc = C()
    local cur = cc:CurrentSpec()
    local out = { { value = 0, text = "All specs" } }
    for _, s in ipairs(cc:ClassSpecs()) do
        out[#out + 1] = { value = s.id, text = Icon(s.icon) .. s.name .. ((s.id == cur) and "  |cff30d1ff(active)|r" or "") }
    end
    return out
end

-- key capture: click, then press a key / mouse button / turn the wheel
local IGNORE_KEYS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
                      LMETA = true, RMETA = true, UNKNOWN = true }
local listening

local function Mods()
    local s = ""
    if IsAltKeyDown and IsAltKeyDown() then s = s .. "ALT-" end
    if IsControlKeyDown and IsControlKeyDown() then s = s .. "CTRL-" end
    if IsShiftKeyDown and IsShiftKeyDown() then s = s .. "SHIFT-" end
    if IsMetaKeyDown and IsMetaKeyDown() then s = s .. "META-" end
    return s
end

local function KeyButton(parent, width, getB, onSet, conflict)
    local cc = C()
    local btn
    local function Label()
        local b = getB()
        if b and b.key then
            btn.text:SetText(conflict and ("|cffff5555! " .. cc.FormatKey(b.key) .. "|r") or cc.FormatKey(b.key))
        else
            btn.text:SetText("|cff808080Not bound|r")
        end
    end
    local function Stop()
        btn.listening = nil
        btn:EnableKeyboard(false)
        btn:EnableMouseWheel(false)
        if listening == btn then listening = nil end
        Label()
    end
    local function Done(key)
        Stop()
        onSet(cc.NormalizeKey(key))
    end
    btn = W:Button(parent, "", width, W.CONTROL_H, function(self, mouse)
        if self.skipClick then self.skipClick = nil return end
        if self.listening then return end
        if mouse == "RightButton" then
            onSet(nil)
            Label()
            return
        end
        if listening and listening ~= self then listening:StopListening() end
        listening = self
        self.listening = true
        self:EnableKeyboard(true)
        self:EnableMouseWheel(true)
        self.text:SetText("|cff30d1ffPress a key or click...|r")
    end)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn.StopListening = Stop
    btn:EnableKeyboard(false)
    btn:SetScript("OnKeyDown", function(self, key)
        if not self.listening then return end
        if key == "ESCAPE" then Stop() return end
        if IGNORE_KEYS[key] then return end
        Done(Mods() .. key)
    end)
    btn:HookScript("OnMouseDown", function(self, mouse)
        if not self.listening then return end
        local k = cc.MOUSE_KEY[mouse]
        if not k then return end
        -- the up-stroke of this click must not start listening again
        if mouse == "LeftButton" or mouse == "RightButton" then self.skipClick = true end
        Done(Mods() .. k)
    end)
    btn:SetScript("OnMouseWheel", function(self, delta)
        if not self.listening then return end
        Done(Mods() .. ((delta > 0) and "MOUSEWHEELUP" or "MOUSEWHEELDOWN"))
    end)
    btn:SetScript("OnHide", function(self)
        if self.listening then Stop() end
    end)
    btn.Refresh = function()
        if not btn.listening then Label() end
    end
    W:SetTooltip(btn, "Key", "Click, then press a key, click a mouse button (Shift / Ctrl / Alt allowed) or turn " ..
        "the mouse wheel. Right-click removes the key. Esc cancels.")
    Label()
    return btn
end

-- bindings that fight over a key in the same list: same key, overlapping
-- path (frames / mouseover) and context, not a friendly-only + enemy-only pair
local function Paths(b)
    local h = b.hovercast
    if C().IsPlainClick(b.key) then h = false end
    if h == "both" then return true, true end
    if h then return false, true end
    return true, false
end

local function React(b)
    if not C().REACT_TYPES[b.type] then return nil end
    local f, e = b.friendly ~= false, b.enemy ~= false
    if f and not e then return "help" end
    if e and not f then return "harm" end
end

local function CtxOverlap(a, b)
    for _, c in ipairs(C().CONTEXTS) do
        local ia = not (type(a.groupCtx) == "table" and a.groupCtx[c] == false)
        local ib = not (type(b.groupCtx) == "table" and b.groupCtx[c] == false)
        if ia and ib then return true end
    end
    return false
end

local function Duplicates(list)
    local bad = {}
    local function Valid(b) return type(b) == "table" and b.enabled ~= false and b.key end
    for i = 1, #list do
        local a = list[i]
        for j = i + 1, #list do
            local b = list[j]
            if Valid(a) and Valid(b) and a.key == b.key then
                local fa, ha = Paths(a)
                local fb, hb = Paths(b)
                local ra, rb = React(a), React(b)
                if ((fa and fb) or (ha and hb)) and not (ra and rb and ra ~= rb) and CtxOverlap(a, b) then
                    bad[a], bad[b] = true, true
                end
            end
        end
    end
    return function(b) return b and bad[b] or false end
end

local function Row(L, D, idx, isDup)
    local cc = C()
    local spec = ui.spec
    local function B() return cc:BindingsForSpec(spec)[idx] end
    local function Re() D:Later() end
    local function Get(k, def)
        return function()
            local b = B()
            if not b then return def end
            local v = b[k]
            if v == nil then return def end
            return v
        end
    end
    local function Set(k, rebuild)
        return function(v)
            local b = B()
            if not b then return end
            b[k] = v
            cc:Apply()
            if rebuild then Re() end
        end
    end

    local b = B()
    local t = b.type or "none"
    -- section titles are upper-cased: no escape sequences in them
    local title = ("%d.  %s  -  %s"):format(idx, cc.BindingLabel(b), cc.FormatKey(b.key))
    if b.enabled == false then title = title .. "  (off)" end
    local conflict = isDup(b)
    if conflict then title = title .. "  (key used twice!)" end
    local S = L:Section(title)
    if conflict then
        -- red marker along the card
        local bar = W:Tex(S.body, "OVERLAY")
        bar:SetVertexColor(1, 0.25, 0.25, 1)
        bar:SetPoint("TOPLEFT", S.body, "TOPLEFT", 0, 0)
        bar:SetPoint("BOTTOMLEFT", S.body, "BOTTOMLEFT", 0, 0)
        bar:SetWidth(3)
    end

    S:Custom("Key", KeyButton(S, 200, B, function(key)
        local x = B()
        if not x then return end
        x.key = key
        if key and cc.IsPlainClick(key) and x.hovercast then x.hovercast = false end
        cc:Apply()
        Re()
    end, conflict), false, conflict and "This key is used by another binding of this list (same path and " ..
        "context). Only the first one is used." or "Unit frames: any mouse button, key or the wheel while the mouse is over the frame.")
    S:Dropdown("Action", TYPE_ITEMS, Get("type", "none"), Set("type", true))

    if t == "spell" then
        S:Dropdown("Spell", function() return SpellItems(B()) end, Get("spellID"), function(v)
            local x = B()
            if not x or v == 0 then return end
            x.spellID = v
            x.spell = cc.SpellName(v)
            cc:Apply()
            Re()
        end, "Active spells of the selected spec from your spell book.")
        S:Edit("Spell ID or name", function()
            local x = B()
            if not x then return "" end
            return x.spellID and tostring(x.spellID) or (x.spell or "")
        end, function(v)
            local x = B()
            if not x then return end
            v = U.Trim(tostring(v or ""))
            local old = tostring(x.spellID or x.spell or "")
            if v == old then return end
            local n = tonumber(v)
            if n then
                x.spellID, x.spell = n, cc.SpellName(n)
            elseif v ~= "" then
                x.spell, x.spellID = v, cc.SpellIDFromName(v)
            else
                x.spell, x.spellID = nil, nil
            end
            cc:Apply()
            Re()
        end, false, "Any spell: type its ID (wowhead.com) or exact name and press Enter. Talent and proc " ..
            "variants follow the base spell automatically.")
    elseif t == "macro" then
        S:Dropdown("Macro", MacroItems, function()
            local x = B()
            return x and x.macroName or ""
        end, function(v)
            local x = B()
            if not x then return end
            x.macroName = (v ~= "") and v or nil
            cc:Apply()
            Re()
        end, "One of your game macros (its text is copied; edits in the macro window apply automatically) " ..
            "or your own text below.")
        if not (b.macroName and b.macroName ~= "") then
            local box = W:MultiLineBox(S, S:GetWidth() - 28, 84)
            local eb = box.editBox
            if eb.SetMaxLetters then eb:SetMaxLetters(255) end
            box:SetText(b.macroText or "")
            eb:HookScript("OnEditFocusLost", function(self)
                local x = B()
                if not x then return end
                local text = self:GetText() or ""
                if text ~= (x.macroText or "") then
                    x.macroText = text
                    cc:Apply()
                end
            end)
            box.Refresh = function()
                if not eb:HasFocus() then
                    local x = B()
                    box:SetText(x and x.macroText or "")
                end
            end
            S:Custom(nil, box, true)
        end
    elseif t == "item" then
        S:Dropdown("Equipped slot", SLOT_ITEMS, Get("itemSlot", 0), function(v)
            local x = B()
            if not x then return end
            x.itemSlot = (v ~= 0) and v or nil
            cc:Apply()
            Re()
        end)
        S:Edit("Or item name", Get("itemName", ""), function(v)
            local x = B()
            if not x then return end
            v = U.Trim(tostring(v or ""))
            if v == (x.itemName or "") then return end
            x.itemName = (v ~= "") and v or nil
            cc:Apply()
            Re()
        end, false, "Items from your bags by exact name (used when no slot is chosen).")
    end

    if t ~= "none" then
        local plain = cc.IsPlainClick(b.key)
        local dd = S:Dropdown("Cast on", CAST_ON, function()
            local x = B()
            local h = x and x.hovercast
            if h == "both" then return "both" elseif h then return "hover" end
            return "frames"
        end, function(v)
            local x = B()
            if not x then return end
            if v == "both" then x.hovercast = "both" else x.hovercast = (v == "hover") end
            cc:Apply()
            Re()
        end, plain and "Plain left / right click works on unit frames only." or
            "Mouseover: the key works on any unit under the mouse (frames, nameplates, the world).")
        if plain then W:SetEnabled(dd, false) end
    end
    if cc.REACT_TYPES[t] then
        S:Toggle("Friendly units", Get("friendly", true), Set("friendly", true), "Turning off both disables the binding.")
        S:Toggle("Enemy units", Get("enemy", true), Set("enemy", true))
    end
    if t ~= "none" then
        S:Toggle("Only out of combat", Get("oocOnly", false), Set("oocOnly"))
    end
    if cc.REZ_TYPES[t] then
        S:Toggle("Resurrect dead units", Get("smartRez", false), Set("smartRez"),
            "Dead friendly units get your class resurrection instead (combat resurrection in combat when you have one).")
    end
    -- content context (nil = everywhere; collapsed back to nil when all on)
    for i, c in ipairs(cc.CONTEXTS) do
        S:Toggle("Active: " .. cc.CONTEXT_LABEL[c], function()
            local x = B()
            local g = x and x.groupCtx
            return not (type(g) == "table" and g[c] == false)
        end, function(v)
            local x = B()
            if not x then return end
            local g = type(x.groupCtx) == "table" and x.groupCtx or { solo = true, party = true, raid = true, pvp = true }
            g[c] = v and true or false
            local all = true
            for _, k in ipairs(cc.CONTEXTS) do
                if g[k] == false then all = false end
            end
            x.groupCtx = (not all) and g or nil
            cc:Apply()
            Re()
        end, (i == 1) and "Where the binding is used: solo, in a party, in a raid, in battlegrounds / arenas." or nil)
    end
    S:Toggle("Enabled", Get("enabled", true), Set("enabled", true))
    S:Button(nil, "Move up", function() if cc:MoveBinding(spec, idx, -1) then Re() end end)
    S:Button(nil, "Move down", function() if cc:MoveBinding(spec, idx, 1) then Re() end end)
    S:DangerButton(nil, "Delete", function()
        cc:RemoveBinding(spec, idx)
        Re()
    end, ("Delete the binding |cff30d1ff%s|r?"):format(cc.BindingLabel(b)))
end

-------------------------------------------------------------------------------
-- Quickbind: insecure capture overlay (out of combat only). While on, the
-- overlay covers the unit frame under the mouse and takes the next key /
-- click / wheel turn; the key is bound to the spell picked in the options
-- or to an action chosen in a small popup. Esc or "Done" ends it.
-------------------------------------------------------------------------------
local qb = { on = false }
PR.ClickCastQuickbind = qb
qb.ui = ui
local StopQuickbind

local function ScopeName()
    local spec = tonumber(ui.spec) or 0
    if spec == 0 then return "All specs" end
    for _, s in ipairs(C():ClassSpecs()) do
        if s.id == spec then return s.name end
    end
    return "Spec " .. spec
end

local function QBNotice(text)
    if qb.banner then qb.banner.info:SetText(text) end
end

local function QBBind(key, fields)
    local cc = C()
    if not key then return end
    local b = cc:BindKey(ui.spec, key, fields)
    if b then QBNotice(("%s  ->  %s  (%s)"):format(cc.FormatKey(key), cc.BindingLabel(b), ScopeName())) end
    RebuildAll()
end

local POPUP_ACTIONS = { "target", "menu", "focus", "assist", "dispel", "external", "rez", "trinket1", "trinket2", "none" }

local function Popup()
    if qb.popup then return qb.popup end
    local cc = C()
    local p = CreateFrame("Frame", "GravityUI_ClickCastQuickbindPopup", UIParent)
    p:SetSize(300, 100)
    p:SetFrameStrata("FULLSCREEN_DIALOG")
    p:SetFrameLevel(120)
    p:SetClampedToScreen(true)
    p:EnableMouse(true)
    GUI:Style(p, "window")
    p.title = W:Text(p, 13)
    p.title:SetPoint("TOPLEFT", 12, -10)
    p.buttons = {}
    local y, col = -34, 0
    for _, t in ipairs(POPUP_ACTIONS) do
        local action = t
        local b = W:Button(p, cc.TYPE_LABEL[t], 134, 22, function()
            local key = p.key
            p:Hide()
            QBBind(key, { type = action })
        end)
        b:SetPoint("TOPLEFT", 12 + col * 142, y)
        p.buttons[t] = b
        col = col + 1
        if col == 2 then col, y = 0, y - 26 end
    end
    if col ~= 0 then y = y - 26 end
    local dd = W:Dropdown(p, "Or cast a spell", 276, function() return SpellItems(nil) end, function() return nil end, function(v)
        if v == 0 then return end
        local key = p.key
        p:Hide()
        QBBind(key, { type = "spell", spellID = v, spell = cc.SpellName(v) })
    end)
    dd:SetPoint("TOPLEFT", 12, y - 4)
    p.spell = dd
    y = y - 54
    p.buttons.unbind = W:Button(p, "Remove this key", 134, 22, function()
        local key = p.key
        p:Hide()
        local n = cc:UnbindKey(ui.spec, key)
        QBNotice(("%s: %d binding(s) removed (%s)"):format(cc.FormatKey(key), n or 0, ScopeName()))
        RebuildAll()
    end, "danger")
    p.buttons.unbind:SetPoint("TOPLEFT", 12, y)
    p.buttons.cancel = W:Button(p, "Cancel", 134, 22, function() p:Hide() end)
    p.buttons.cancel:SetPoint("TOPLEFT", 154, y)
    p:SetHeight(-y + 34)
    p:EnableKeyboard(true)
    p:SetScript("OnKeyDown", function(self, key)
        local esc = key == "ESCAPE"
        if not InCombatLockdown() then self:SetPropagateKeyboardInput(not esc) end
        if esc then self:Hide() end
    end)
    p:Hide()
    qb.popup = p
    return p
end

local function Capture(key)
    local cc = C()
    if InCombatLockdown() then StopQuickbind() return end
    key = cc.NormalizeKey(key)
    if not key then return end
    local spell = tonumber(ui.qbSpell)
    if spell and spell > 0 then
        QBBind(key, { type = "spell", spellID = spell, spell = cc.SpellName(spell) })
        return
    end
    local p = Popup()
    p.key = key
    p.title:SetText("Bind " .. cc.FormatKey(key) .. "  (" .. ScopeName() .. ")")
    p:ClearAllPoints()
    local x, y = GetCursorPosition()
    local s = UIParent:GetEffectiveScale()
    p:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s + 12, y / s - 12)
    if qb.overlay then qb.overlay:Hide() end
    p:Show()
end

local function Overlay()
    if qb.overlay then return qb.overlay end
    local o = CreateFrame("Button", nil, UIParent)
    o:SetFrameStrata("FULLSCREEN_DIALOG")
    o:SetFrameLevel(100)
    o:EnableMouse(true)
    o:EnableMouseWheel(true)
    local tex = W:Tex(o, "OVERLAY")
    tex:SetAllPoints()
    local r, g, b = GUI.Theme:Accent()
    tex:SetVertexColor(r, g, b, 0.3)
    o.text = W:Text(o, 11)
    o.text:SetPoint("CENTER")
    o.text:SetText("Press a key")
    o:SetScript("OnKeyDown", function(_, key)
        if key == "ESCAPE" then StopQuickbind() return end
        if IGNORE_KEYS[key] then return end
        Capture(Mods() .. key)
    end)
    o:SetScript("OnMouseDown", function(_, button)
        local k = C().MOUSE_KEY[button]
        if k then Capture(Mods() .. k) end
    end)
    o:SetScript("OnMouseWheel", function(_, delta)
        Capture(Mods() .. ((delta > 0) and "MOUSEWHEELUP" or "MOUSEWHEELDOWN"))
    end)
    o:Hide()
    qb.overlay = o
    return o
end

-- the registered frame under the mouse (the covered one first)
local function Hovered()
    local cur = qb.target
    if cur and cur:IsVisible() and cur:IsMouseOver() then return cur end
    for f in pairs(PR.frames) do
        if f:IsVisible() and f:IsMouseOver() then return f end
    end
    for f in pairs(C().registered) do
        if f.IsVisible and f:IsVisible() and f:IsMouseOver() then return f end
    end
end

local function Banner()
    if qb.banner then return qb.banner end
    local b = CreateFrame("Frame", "GravityUI_ClickCastQuickbind", UIParent)
    b:SetSize(600, 62)
    b:SetPoint("TOP", UIParent, "TOP", 0, -110)
    b:SetFrameStrata("FULLSCREEN_DIALOG")
    b:SetFrameLevel(90)
    b:EnableMouse(true)
    GUI:Style(b, "window")
    local t = W:Text(b, 13)
    t:SetPoint("TOPLEFT", 12, -12)
    t:SetText("Quickbind: hover a unit frame, then press a key or click (Shift / Ctrl / Alt allowed). Esc ends.")
    b.info = W:Text(b, 12, "textDim")
    b.info:SetPoint("BOTTOMLEFT", 12, 12)
    local done = W:Button(b, "Done", 80, 22, function() StopQuickbind() end, "primary")
    done:SetPoint("BOTTOMRIGHT", -10, 8)
    b:EnableKeyboard(true)
    b:SetScript("OnKeyDown", function(self, key)
        local esc = key == "ESCAPE"
        if not InCombatLockdown() then self:SetPropagateKeyboardInput(not esc) end
        if esc then StopQuickbind() end
    end)
    local acc = 0
    b:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc < 0.05 then return end
        acc = 0
        if qb.popup and qb.popup:IsShown() then return end
        local o = Overlay()
        local cur = Hovered()
        if cur ~= qb.target or (cur and not o:IsShown()) then
            qb.target = cur
            if cur then
                o:ClearAllPoints()
                o:SetAllPoints(cur)
                o:EnableKeyboard(true)
                o:Show()
            else
                o:Hide()
            end
        end
    end)
    b:Hide()
    qb.banner = b
    return b
end

local function StartQuickbind()
    if InCombatLockdown() then
        PR:Print("Quickbind is not available in combat.")
        return false
    end
    qb.on = true
    Banner():Show()
    QBNotice("Bindings go into: " .. ScopeName())
    return true
end

StopQuickbind = function()
    qb.on = false
    qb.target = nil
    if qb.overlay then qb.overlay:Hide() end
    if qb.popup then qb.popup:Hide() end
    if qb.banner then qb.banner:Hide() end
    GUI:NotifySettingsChanged()
end
qb.Start, qb.Stop, qb.Capture = StartQuickbind, StopQuickbind, Capture
GUI:RegisterEvent("PLAYER_REGEN_DISABLED", qb, function() if qb.on then StopQuickbind() end end)

local function QuickbindSection(L)
    local S = L:Section("Quickbind")
    S:Toggle("Quickbind mode", function() return qb.on end, function(v)
        if v then StartQuickbind() else StopQuickbind() end
    end, "Hover any unit frame and press a key, click a mouse button (Shift / Ctrl / Alt allowed) or turn the " ..
        "wheel to bind it. Out of combat only; Esc ends.")
    S:Dropdown("Spell to bind", function()
        local out = { { value = 0, text = "Choose per key (popup)" } }
        for _, it in ipairs(SpellItems(nil)) do
            if it.value ~= 0 then out[#out + 1] = it end
        end
        return out
    end, function() return ui.qbSpell or 0 end, function(v) ui.qbSpell = v end,
        "A spell here is bound at once to every key you press; \"Choose per key\" opens a small menu instead.")
    L:Text("Quickbind writes into the list selected above (\"Bindings for\"); an existing unit frame binding on " ..
        "the same key is replaced.")
end

local function Bindings(L, D)
    local cc = C()
    if ui.spec == nil then ui.spec = cc:CurrentSpec() or 0 end

    if cc:CliqueLoaded() then
        L:Text("|cffff5555Clique is loaded:|r these bindings are not used while it is active.")
    elseif not cc:DB().enabled then
        L:Text("|cffffcc00Click casting is off|r (General). Bindings can be prepared anyway.")
    end

    local S = L:Section("Bindings")
    S:Dropdown("Bindings for", SpecItems, function() return ui.spec end, function(v)
        ui.spec = v
        D:Later()
    end, "\"All specs\" bindings work in every spec. Bindings of a spec win over them on the same key " ..
        "(unless the spell is not talented).")
    S:Button(nil, "Add binding", function()
        cc:AddBinding(ui.spec, cc.NewBinding({ type = "spell" }))
        D:Later()
    end, "primary")
    L:Text("Changes apply at once (out of combat; changes made in combat apply after it). A friendly-only and an " ..
        "enemy-only binding may share a key.")
    QuickbindSection(L)

    local list = cc:BindingsForSpec(ui.spec)
    if #list == 0 then
        L:Text("No bindings yet. Click \"Add binding\".")
        return
    end
    local isDup = Duplicates(list)
    for i = 1, #list do
        if type(list[i]) == "table" then Row(L, D, i, isDup) end
    end
end

-------------------------------------------------------------------------------
-- Help
-------------------------------------------------------------------------------
local function BuildHelp(content, width)
    local L = W:Layout(content, width)
    L:Header("Click Casting")
    L:Text("Bind mouse buttons (also with Shift, Ctrl or Alt), keys and the mouse wheel to spells, items, macros " ..
        "or unit actions. The action is used on the unit under the mouse - no targeting needed.")
    L:Header("Unit frames and mouseover")
    L:Text("\"Unit frames\" bindings work while the mouse is over a Party & Raid frame (and other unit frames when " ..
        "\"Also on other unit frames\" is on). \"Mouseover\" bindings work on any unit under the mouse, including " ..
        "nameplates and characters in the world; a frame binding on the same key wins over a frame.")
    L:Header("Specs")
    L:Text("\"All specs\" bindings are used in every specialization. Bindings of the active spec replace them on " ..
        "the same key. Spells you have not talented are skipped, so the \"All specs\" binding takes over. " ..
        "Each binding can also be limited to solo play, parties, raids or PvP.")
    L:Header("Quickbind")
    L:Text("Turn on \"Quickbind mode\" (Bindings), hover a unit frame and press the key or mouse button you want; " ..
        "pick the action in the small menu, or choose a spell beforehand to bind it to every key you press.")
    L:Header("Good to know")
    L:Text("- Plain left click targets and plain right click opens the unit menu by default; both are normal rows " ..
        "you can change or delete.\n" ..
        "- Spells are cast by their base name, so talent and proc variants work automatically.\n" ..
        "- Bindings are account-wide and are applied out of combat only.\n" ..
        "- Clique and this click casting do not run together: while Clique is loaded, Clique is used.")
    return L
end

-------------------------------------------------------------------------------
-- Hand the tab to Options.lua
-------------------------------------------------------------------------------
PR.optionTabs = PR.optionTabs or {}
PR.optionTabs.clickcast = {
    key = "clickcast", label = "Click Casting",
    subtabs = {
        { key = "general",  label = "General",  build = Dynamic(General) },
        { key = "bindings", label = "Bindings", build = Dynamic(Bindings) },
        { key = "help",     label = "Help",     build = BuildHelp },
    },
}
