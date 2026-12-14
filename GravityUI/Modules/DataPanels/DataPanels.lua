-------------------------------------------------------------------------------
-- GravityUI - Data Panels (module core)
--
-- Movable panels that show data texts (time, latency, gold, durability ...).
-- The built-in "minimap" panel sits under the minimap (anchored to the
-- minimap mover, follows its width); any number of own panels can be added.
--
-- Files:
--   DataPanels.lua   defaults, DB accessors, panel CRUD + templates, frames,
--                    layout (even / auto sized, horizontal / vertical, full
--                    width), style, visibility, text engine (events + shared
--                    ticker), tooltips and click handling
--   Texts.lua        shared helpers + the core data texts
--   TextsExtra.lua   further data texts + LibDataBroker sources
--   Popup.lua        list popup (guild / friends) with whisper / invite
--   Options.lua      options page + Edit Mode panel tabs (same builders)
--
-- Rules: our own frames only (nothing written onto Blizzard frames, slot
-- buttons are not secure so panels can change in combat), every value that
-- may be secret is checked with issecretvalue before it is compared or
-- formatted, click actions that open Blizzard panels are refused in combat.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local T = GUI.Theme

local type, pairs, ipairs, floor, max, min = type, pairs, ipairs, math.floor, math.max, math.min
local issecretvalue = issecretvalue or function() return false end

local MAX_SLOTS = 8
local MINIMAP_ID = "minimap"

-------------------------------------------------------------------------------
-- Defaults
-------------------------------------------------------------------------------
local DEFAULTS = {
    initialized    = false,
    nextId         = 1,
    order          = {},              -- own panel ids in display order
    panels         = {},              -- [id] = panel config (see PanelDefaults)
    -- module-wide style
    font           = "",              -- "" = theme font
    fontSize       = 12,
    outline        = "global",
    labelColor     = { 1, 1, 1 },
    valueColorMode = "accent",        -- accent | class | custom | white
    valueColor     = { 0.19, 0.82, 1 },
    thresholds     = true,            -- warning colors (low durability, high latency ...)
    tooltipHints   = true,            -- "Left click: ..." lines in tooltips
    tooltipCombat  = true,            -- false = no tooltips while in combat
    popupMaxRows   = 25,              -- guild / friends list (0 = unlimited)
    popupBg        = "theme",         -- guild / friends list background: theme | custom
    popupBgColor   = { 0.06, 0.06, 0.08, 0.95 },
    popupBorder    = "theme",         -- theme | accent | class | custom | none
    popupBorderColor = { 0.25, 0.25, 0.28, 1 },
    popupScale     = 1,
    texts          = {},              -- [textKey] = per-text settings (filled by DP:RegisterText)
}

local function Slot(text, label)
    return { text = text or "", label = label or "panel", align = "panel", x = 0, y = 0 }
end

local function Slots()
    local t = {}
    for i = 1, MAX_SLOTS do t[i] = Slot() end
    return t
end

local function PanelDefaults()
    return {
        name           = "Panel",
        enabled        = true,
        width          = 250,
        height         = 24,
        fullWidth      = false,         -- width follows the screen
        orientation    = "HORIZONTAL",  -- HORIZONTAL | VERTICAL
        sizing         = "even",        -- even (equal slots) | auto (slot = its text + gap)
        gap            = 8,             -- auto sizing: space left and right of each text
        numSlots       = 3,
        slots          = Slots(),
        collapseEmpty  = true,          -- empty slots take no space
        labels         = "full",        -- full | short | none (slot "panel" follows this)
        justify        = "CENTER",
        font           = "",            -- "" = Data Panels font
        fontSize       = 0,             -- 0 = Data Panels font size
        outline        = "global",
        background     = { show = true, color = { 0, 0, 0, 0.5 }, texture = "",
                           gradient = false, color2 = { 0, 0, 0, 0 }, gradientDir = "VERTICAL" },
        border         = { size = 0, colorMode = "theme", color = { 0, 0, 0 } },
        dividers       = false,
        hoverHighlight = true,
        strata         = "LOW",
        visibility     = "always",      -- always | combat | nocombat | group | raid | party | solo | hidden
        alpha          = 1,
        mouseover      = false,         -- fade out until hovered
        mouseoverAlpha = 0,
        hidePetBattle  = true,
        hideVehicle    = false,
        hideMounted    = false,
    }
end

local DP = GUI:NewModule("DataPanels", {
    label = "Data Panels",
    desc = "Movable panels with data texts: time, system, gold, durability, guild, friends and more",
    order = 27,
    defaults = DEFAULTS,
    liveToggle = true,
})

DP.MAX_SLOTS = MAX_SLOTS
DP.MINIMAP_ID = MINIMAP_ID
DP.PanelDefaults = PanelDefaults
DP.SlotDefaults = Slot
DP.DEFAULTS = DEFAULTS
DP.Texts = {}            -- [key] = definition
DP.TextOrder = {}
DP.objects = {}          -- [panelId] = runtime object { id, frame, slots = { {btn, fs, div, hl, bar} } }

-- account-wide data of every character ([U.PlayerKey()] = ...)
GUI:RegisterGlobalDefaults("datapanels", { gold = {}, played = {} })

-------------------------------------------------------------------------------
-- DB accessors
-------------------------------------------------------------------------------
function DP:DB()
    return self.db or (GUI.db and GUI.db.profile.datapanels) or DEFAULTS
end

function DP:GlobalDB()
    local g = GUI.db and GUI.db.global.datapanels
    if not g then return { gold = {}, played = {} } end
    g.gold = g.gold or {}
    g.played = g.played or {}
    return g
end

function DP:PanelDB(id)
    local d = self:DB().panels
    return d and d[id]
end

function DP:MoverKey(id)
    return "DP_" .. id
end

function DP:PanelLabel(id)
    local p = self:PanelDB(id)
    local name = p and p.name
    if not name or name == "" then name = (id == MINIMAP_ID) and "Minimap" or id end
    return name
end

function DP:IsBuiltin(id)
    return id == MINIMAP_ID
end

-- minimap panel first, then own panels in their order
function DP:PanelIds()
    local db = self:DB()
    local out = {}
    if db.panels and db.panels[MINIMAP_ID] then out[1] = MINIMAP_ID end
    for _, id in ipairs(db.order or {}) do
        if id ~= MINIMAP_ID and db.panels[id] then out[#out + 1] = id end
    end
    return out
end

-- text settings (lazy, never nil)
function DP:TextDB(key)
    local t = self:DB().texts
    local s = t and t[key]
    if type(s) ~= "table" then
        local def = self:GetText(key)
        s = def and def.defaults and U.DeepCopy(def.defaults) or {}
        if t and self.db then t[key] = s end
    end
    return s
end

-------------------------------------------------------------------------------
-- Templates + seeding
-------------------------------------------------------------------------------
local function Fill(p, list)
    p.numSlots = #list
    for i, e in ipairs(list) do
        if type(e) == "table" then p.slots[i] = Slot(e[1], e[2]) else p.slots[i] = Slot(e) end
    end
    return p
end

-- pos: default mover position for panels created from the template
DP.TEMPLATES = {
    { key = "empty", label = "Empty panel", desc = "Three empty slots, centered on the screen.",
      build = function(p) p.numSlots = 3 return p end },
    { key = "companion", label = "Minimap companion", desc = "Time, FPS and latency in a slim bar under the minimap.",
      build = function(p)
          p.width, p.height, p.background.color = 220, 22, { 0, 0, 0, 0.6 }
          return Fill(p, { { "time", "none" }, "fps", "ms" })
      end,
      pos = { point = "TOP", rel = "mover:Minimap", relPoint = "BOTTOM", x = 0, y = -26, auto = false } },
    { key = "bottom", label = "Bottom info bar", desc = "Full screen width at the bottom edge, auto sized slots.",
      build = function(p)
          p.fullWidth, p.height, p.sizing, p.gap, p.dividers = true, 22, "auto", 14, true
          p.background.color = { 0, 0, 0, 0.7 }
          return Fill(p, { "spec", "durability", "bags", "gold", "guild", "friends", "system", { "time", "none" } })
      end,
      pos = { point = "BOTTOM", rel = "UIParent", relPoint = "BOTTOM", x = 0, y = 0, auto = false } },
    { key = "top", label = "Top info bar", desc = "Full screen width at the top edge, auto sized slots.",
      build = function(p)
          p.fullWidth, p.height, p.sizing, p.gap, p.dividers = true, 22, "auto", 14, true
          p.background.color = { 0, 0, 0, 0.7 }
          return Fill(p, { "location", "coords", "ilvl", "mythicplus", "currency", "system", { "time", "none" } })
      end,
      pos = { point = "TOP", rel = "UIParent", relPoint = "TOP", x = 0, y = 0, auto = false } },
    { key = "character", label = "Character", desc = "Specialization, durability and gold (vertical list).",
      build = function(p)
          p.orientation, p.width, p.height, p.justify = "VERTICAL", 180, 66, "LEFT"
          return Fill(p, { "spec", "durability", "gold" })
      end },
}

function DP:Template(key)
    for _, t in ipairs(self.TEMPLATES) do
        if t.key == key then return t end
    end
    return self.TEMPLATES[1]
end

local function MinimapPanel()
    local p = PanelDefaults()
    p.name, p.height = "Minimap", 22
    Fill(p, { "guild", { "time", "none" }, "friends" })
    p.background.color = { 0, 0, 0, 0.6 }
    p.border.size = 1
    return p
end
DP.MinimapPanelDefaults = MinimapPanel

local function FirstPanel()
    local p = PanelDefaults()
    p.name, p.width = "Info", 390
    return Fill(p, { "durability", "spec", "gold" })
end

-- default position of a panel mover (own panels: screen; minimap: under the map)
function DP:DefaultPos(id)
    if id == MINIMAP_ID then
        return { point = "TOP", rel = "mover:Minimap", relPoint = "BOTTOM", x = 0, y = 0, matchWidth = true, auto = false }
    end
    if id == "panel1" then return { "BOTTOMRIGHT", "BOTTOMRIGHT", -8, 8 } end
    return { "CENTER", "CENTER", 0, -200 }
end

function DP:Normalize()
    local db = self.db
    if not db then return end
    db.panels = type(db.panels) == "table" and db.panels or {}
    db.order = type(db.order) == "table" and db.order or {}
    db.texts = type(db.texts) == "table" and db.texts or {}
    if not db.initialized then
        db.initialized = true
        if not db.panels[MINIMAP_ID] then db.panels[MINIMAP_ID] = MinimapPanel() end
        local own = false
        for id in pairs(db.panels) do if id ~= MINIMAP_ID then own = true end end
        if not own then
            db.panels.panel1 = FirstPanel()
            db.order = { "panel1" }
            db.nextId = max(tonumber(db.nextId) or 1, 2)
        end
    end
    if not db.panels[MINIMAP_ID] then
        local p = MinimapPanel()
        p.enabled = false
        db.panels[MINIMAP_ID] = p
    end
    -- order: drop unknown ids, append panels missing from it
    local seen, order = {}, {}
    for _, id in ipairs(db.order) do
        if id ~= MINIMAP_ID and db.panels[id] and not seen[id] then
            seen[id] = true
            order[#order + 1] = id
        end
    end
    local rest = {}
    for id in pairs(db.panels) do
        if id ~= MINIMAP_ID and not seen[id] then rest[#rest + 1] = id end
    end
    table.sort(rest)
    for _, id in ipairs(rest) do order[#order + 1] = id end
    db.order = order
    for id, p in pairs(db.panels) do
        if type(p) ~= "table" then
            db.panels[id] = nil
        else
            U.MergeDefaults(p, PanelDefaults())
            p.numSlots = U.Clamp(floor(tonumber(p.numSlots) or 3), 1, MAX_SLOTS)
            for i = 1, MAX_SLOTS do
                if type(p.slots[i]) ~= "table" then p.slots[i] = Slot() else U.MergeDefaults(p.slots[i], Slot()) end
            end
        end
    end
    for key, def in pairs(self.Texts) do
        if def.defaults then
            db.texts[key] = type(db.texts[key]) == "table" and db.texts[key] or {}
            U.MergeDefaults(db.texts[key], def.defaults)
        end
    end
    db.nextId = max(tonumber(db.nextId) or 1, 1)
end

-------------------------------------------------------------------------------
-- Panel CRUD
-------------------------------------------------------------------------------
DP.MAX_PANELS = 20

function DP:CreatePanel(name, templateKey)
    local db = self.db
    if not db then return nil end
    if #db.order >= self.MAX_PANELS then
        self:Print(("You can create up to %d panels."):format(self.MAX_PANELS))
        return nil
    end
    local id
    repeat
        id = "panel" .. db.nextId
        db.nextId = db.nextId + 1
    until not db.panels[id] and not GUI.db.profile.movers[self:MoverKey(id)]
    local tpl = self:Template(templateKey or "empty")
    local p = tpl.build(PanelDefaults())
    name = name and U.Trim(name) or ""
    p.name = (name ~= "") and name or ((tpl.key ~= "empty") and tpl.label or ("Panel " .. (#db.order + 1)))
    db.panels[id] = p
    db.order[#db.order + 1] = id
    if tpl.pos then GUI.db.profile.movers[self:MoverKey(id)] = U.DeepCopy(tpl.pos) end
    if self:IsEnabled() then self:EnsurePanel(id) end
    self:Changed()
    if self.RefreshOptionsPanels then self:RefreshOptionsPanels(id) end
    return id
end

function DP:DeletePanel(id)
    if self:IsBuiltin(id) or not self:PanelDB(id) then return end
    local db = self.db
    for i = #db.order, 1, -1 do
        if db.order[i] == id then table.remove(db.order, i) end
    end
    db.panels[id] = nil
    GUI.db.profile.movers[self:MoverKey(id)] = nil
    self:ReleasePanel(id)
    self:Changed()
    if self.RefreshOptionsPanels then self:RefreshOptionsPanels() end
end

function DP:RenamePanel(id, name)
    local p = self:PanelDB(id)
    name = name and U.Trim(name) or ""
    if not p or name == "" then return end
    p.name = name
    GUI:SetMoverLabel(self:MoverKey(id), "Data Panel: " .. name)
    if self.RefreshOptionsPanels then self:RefreshOptionsPanels(id) end
end

function DP:MovePanel(id, delta)
    local order = self.db and self.db.order
    if not order then return end
    for i, k in ipairs(order) do
        if k == id then
            local j = i + delta
            if j >= 1 and j <= #order then
                order[i], order[j] = order[j], order[i]
                if self.RefreshOptionsPanels then self:RefreshOptionsPanels(id) end
            end
            return
        end
    end
end

-- copy of a panel (new id, placed below the source)
function DP:DuplicatePanel(id)
    local src = self:PanelDB(id)
    if not src then return nil end
    local newId = self:CreatePanel((src.name or "Panel") .. " (copy)")
    if not newId then return nil end
    local copy = U.DeepCopy(src)
    copy.name = self.db.panels[newId].name
    self.db.panels[newId] = copy
    local pos = GUI:GetMoverPosition(self:MoverKey(id))
    if pos then
        pos.y = (pos.y or 0) - (copy.height or 24) - 4
        pos.matchWidth = nil
        GUI:SetMoverPosition(self:MoverKey(newId), pos)
    end
    self:RefreshPanel(newId)
    if self.RefreshOptionsPanels then self:RefreshOptionsPanels(newId) end
    return newId
end

-------------------------------------------------------------------------------
-- Colors
-------------------------------------------------------------------------------
function DP:ValueColor()
    local db = self:DB()
    local mode = db.valueColorMode
    if mode == "class" then
        local _, class = UnitClass("player")
        return U.ClassColor(class)
    elseif mode == "custom" then
        local c = db.valueColor or { 1, 1, 1 }
        return c[1] or 1, c[2] or 1, c[3] or 1
    elseif mode == "white" then
        return 1, 1, 1
    end
    return T:Accent()
end

function DP:LabelColor()
    local c = self:DB().labelColor or { 1, 1, 1 }
    return c[1] or 1, c[2] or 1, c[3] or 1
end

function DP:Thresholds()
    return self:DB().thresholds ~= false
end

local function Hex(r, g, b)
    return "|cff" .. U.ToHex(U.Clamp(r or 1, 0, 1), U.Clamp(g or 1, 0, 1), U.Clamp(b or 1, 0, 1))
end
DP.Hex = Hex

local function BorderColor(p)
    local b = p.border
    local mode = b.colorMode
    if mode == "accent" then return T:Accent() end
    if mode == "class" then
        local _, class = UnitClass("player")
        return U.ClassColor(class)
    end
    if mode == "custom" then
        local c = b.color or { 0, 0, 0 }
        return c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 1
    end
    return T:Color("border")
end

-------------------------------------------------------------------------------
-- Text engine: definitions, values, subscriptions
-------------------------------------------------------------------------------
-- def = {
--   label, short, category, desc, noLabel,
--   events   = { "EVENT", ... },          -- re-evaluate on these events
--   interval = 1,                          -- and/or every n seconds (shared ticker)
--   value    = function(st, def) return text, r, g, b, labelOverride end,
--   progress = function(st, def) return cur, max, r, g, b end,   -- optional bar under the text
--   tooltip  = function(tt, st, btn, def) end,                   -- lines below the title
--   clicks   = { { button = "LeftButton", label = "...", fn = function(btn) end, combat = false }, ... },
--   wheel    = function(delta, st) end,    -- mouse wheel over the slot
--   enter / leave = custom hover handlers (enter returning true skips the tooltip),
--   onEvent  = function(def, event, ...) end,
--   defaults = { ... },                    -- per-text settings (profile.datapanels.texts[key])
--   settings = function(S, ref, set) end,  -- rows on the Data Texts tab
--   init     = function(def) end,          -- once, before first use
--   throttle = 1,                          -- optional: event renders at most once per n s
-- }
function DP:RegisterText(key, def)
    def.key = key
    def.label = def.label or key
    def.short = def.short or def.label
    def.category = def.category or "Other"
    -- texts the running client has no data for (def.retailOnly / def.clients,
    -- WoW Forever): their settings stay in the profile, the text itself is not
    -- offered and a slot using it stays empty
    if not GUI:ClientSupports(def) then
        if def.defaults then DEFAULTS.texts[key] = U.DeepCopy(def.defaults) end
        return def
    end
    if not self.Texts[key] then self.TextOrder[#self.TextOrder + 1] = key end
    self.Texts[key] = def
    if def.defaults then DEFAULTS.texts[key] = U.DeepCopy(def.defaults) end
    if self.db and def.defaults then
        self.db.texts[key] = type(self.db.texts[key]) == "table" and self.db.texts[key] or {}
        U.MergeDefaults(self.db.texts[key], def.defaults)
    end
    if self:IsEnabled() and self.textsReady then self:QueueSubscriptions() end
    return def
end

-- dynamic sources (LibDataBroker) resolve through this hook
function DP:GetText(key)
    if type(key) ~= "string" or key == "" then return nil end
    local def = self.Texts[key]
    if def then return def end
    if self.ResolveDynamicText then return self:ResolveDynamicText(key) end
    return nil
end

local cache = {}           -- [key] = { text, r, g, b, label, pCur, pMax, pr, pg, pb }
DP.cache = cache

local function InitText(def)
    if def.inited then return end
    def.inited = true
    if def.init then
        local ok, err = pcall(def.init, def)
        if not ok then geterrorhandler()(err) end
    end
end

local function Plain(v)
    if v == nil or issecretvalue(v) then return nil end
    return v
end

-- evaluates one data text (protected; a broken text shows "?")
function DP:Evaluate(key)
    local def = self:GetText(key)
    local c = cache[key]
    if not c then
        c = {}
        cache[key] = c
    end
    if not def then
        c.text, c.r, c.g, c.b, c.label, c.pMax = "?", nil, nil, nil, nil, nil
        return c
    end
    InitText(def)
    local st = self:TextDB(key)
    local ok, text, r, g, b, label = pcall(def.value, st, def)
    if not ok then
        geterrorhandler()(text)
        text, r, g, b, label = "?", nil, nil, nil, nil
    end
    text = Plain(text)
    if type(text) == "number" then text = tostring(text) end
    if type(text) ~= "string" then text = c.text end   -- keep the last plain value
    label = Plain(label)
    if type(label) ~= "string" then label = nil end
    r, g, b = Plain(r), Plain(g), Plain(b)
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then r, g, b = nil, nil, nil end
    c.text, c.r, c.g, c.b, c.label = text, r, g, b, label
    c.pMax = nil
    if def.progress then
        local ok2, cur, mx, pr, pg, pb = pcall(def.progress, st, def)
        cur, mx = Plain(cur), Plain(mx)
        if ok2 and type(cur) == "number" and type(mx) == "number" and mx > 0 then
            c.pCur, c.pMax = cur, mx
            pr, pg, pb = Plain(pr), Plain(pg), Plain(pb)
            if type(pr) == "number" and type(pg) == "number" and type(pb) == "number" then
                c.pr, c.pg, c.pb = pr, pg, pb
            else
                c.pr, c.pg, c.pb = nil, nil, nil
            end
        end
    end
    return c
end

local function SlotLabelMode(p, s)
    local m = s.label
    if m == nil or m == "panel" then m = p.labels end
    return m or "full"
end

local function Compose(p, s, def, c)
    if not c.text then return "" end
    if c.text == "" then return "" end
    local mode = SlotLabelMode(p, s)
    local label
    if mode == "full" then label = c.label or def.label
    elseif mode == "short" then label = def.short or c.label or def.label end
    local vr, vg, vb = c.r, c.g, c.b
    if not vr then vr, vg, vb = DP:ValueColor() end
    local value = Hex(vr, vg, vb) .. c.text .. "|r"
    if label and label ~= "" and not def.noLabel then
        local lr, lg, lb = DP:LabelColor()
        return Hex(lr, lg, lb) .. label .. ":|r " .. value
    end
    return value
end

local relayout = {}        -- [panelId] = true (auto sized panels whose text width changed)
local relayoutPending = false

local function QueueRelayout(id)
    relayout[id] = true
    if relayoutPending then return end
    relayoutPending = true
    C_Timer.After(0, function()
        relayoutPending = false
        for pid in pairs(relayout) do
            relayout[pid] = nil
            DP:Layout(pid)
        end
    end)
end

-- writes the cached value of a slot's text into it (+ progress bar); the
-- composed text is always plain (Evaluate keeps plain values only), so an
-- unchanged text skips SetText. Returns true when the text changed.
local function FillSlot(p, slot, s)
    local key = s.text
    local def = DP:GetText(key)
    local c = cache[key] or DP:Evaluate(key)
    local str = def and Compose(p, s, def, c) or (key ~= "" and "?" or "")
    local changed = slot.lastText ~= str
    if changed then
        slot.lastText = str
        slot.fs:SetText(str)
    end
    local bar = slot.bar
    if bar then
        if def and c.pMax and DP:TextDB(key).bar ~= false then
            local v = min(c.pCur or 0, c.pMax)
            if slot.bMax ~= c.pMax then
                slot.bMax = c.pMax
                bar:SetMinMaxValues(0, c.pMax)
            end
            if slot.bVal ~= v then
                slot.bVal = v
                bar:SetValue(v)
            end
            local r, g, b = c.pr, c.pg, c.pb
            if not r then r, g, b = DP:ValueColor() end
            if slot.bR ~= r or slot.bG ~= g or slot.bB ~= b then
                slot.bR, slot.bG, slot.bB = r, g, b
                bar:SetStatusBarColor(r, g, b, 0.9)
            end
            bar:Show()
        else
            bar:Hide()
        end
    end
    return changed
end

-- pushes the value of `key` into every slot that shows it
function DP:RenderKey(key)
    self:Evaluate(key)
    for id, obj in pairs(self.objects) do
        local p = self:PanelDB(id)
        if p and obj.active then
            for i, slot in ipairs(obj.slots) do
                local s = p.slots[i]
                if slot.shown and s and s.text == key then
                    -- unchanged text: same width (font changes go through Layout)
                    if FillSlot(p, slot, s) and p.sizing == "auto" and p.orientation ~= "VERTICAL" then
                        local w = slot.fs:GetUnboundedStringWidth()
                        if math.abs(w - (slot.textW or 0)) >= 2 then QueueRelayout(id) end
                    end
                end
            end
        end
    end
end

function DP:RenderAll()
    for key in pairs(self:UsedTexts()) do self:RenderKey(key) end
end

-- texts shown by enabled panels (panels set to "hidden" only while unlocked)
function DP:UsedTexts()
    local used = {}
    local db = self:DB()
    local unlocked = GUI:IsUnlocked()
    for id, p in pairs(db.panels or {}) do
        if p.enabled and (unlocked or p.visibility ~= "hidden") and self.objects[id] and self.objects[id].active then
            for i = 1, p.numSlots do
                local s = p.slots[i]
                if s and s.text and s.text ~= "" then used[s.text] = true end
            end
        end
    end
    return used
end

-- event / ticker subscriptions follow the texts in use
local EV = {}              -- event owner for text events
local dirty, flushPending = {}, false
local eventKeys = {}       -- [event] = { [key] = true }
local tickKeys = {}        -- [key] = true (subscribed to GUI.Tick)

-- interval texts only tick while one of their slots is visible: panels
-- hidden by their visibility (combat, pet battle, vehicle ...) or with the
-- UI skip the evaluation. A text whose slots can't all be located (bar not
-- built yet ...) keeps ticking. Skipped texts render once when one of the
-- panels / designed bars is shown again (OnShow on our own frames).
local skipped = {}         -- [key] = true (last tick skipped)
local tickFns = {}         -- [key] = ticker callback (built once per key)
local showHooked = setmetatable({}, { __mode = "k" })   -- our frames with the OnShow hook
local showPending = false
local KeyVisible

local function RenderSkipped()
    showPending = false
    for key in pairs(skipped) do
        if not tickKeys[key] then
            skipped[key] = nil
        elseif KeyVisible(key) then
            skipped[key] = nil
            DP:RenderKey(key)
        end
    end
end

local function OnFrameShow()
    if showPending or not next(skipped) then return end
    showPending = true
    C_Timer.After(0, RenderSkipped)
end

local function HookShow(f)
    if showHooked[f] then return end
    showHooked[f] = true
    f:HookScript("OnShow", OnFrameShow)
end

function KeyVisible(key)
    local found = false
    local panels = DP:DB().panels
    for id, obj in pairs(DP.objects) do
        local p = obj.active and panels and panels[id]
        if p and p.enabled and obj.frame then
            for i = 1, p.numSlots or 0 do
                local s = p.slots[i]
                if s and s.text == key then
                    HookShow(obj.frame)
                    if obj.frame:IsVisible() then return true end
                    found = true
                    break
                end
            end
        end
    end
    local BAR = DP.Bar
    if BAR and BAR.inst and BAR.IsActive and BAR:IsActive() then
        for _, o in pairs(BAR.inst) do
            local m = o.modules and o.modules[key]
            if m and m.shown then
                local f = o.frame
                if not f then return true end          -- unsure: keep ticking
                HookShow(f)
                if f:IsVisible() then return true end
                found = true
            end
        end
    end
    return not found
end

local function TickFn(key)
    local fn = tickFns[key]
    if not fn then
        fn = function()
            if KeyVisible(key) then
                skipped[key] = nil
                DP:RenderKey(key)
            else
                skipped[key] = true
            end
        end
        tickFns[key] = fn
    end
    return fn
end

local function Flush()
    flushPending = false
    for key in pairs(dirty) do
        dirty[key] = nil
        DP:RenderKey(key)
    end
end

function DP:MarkDirty(key)
    dirty[key] = true
    if not flushPending then
        flushPending = true
        C_Timer.After(0.1, Flush)
    end
end

-- texts with def.throttle (seconds) render at most once per that window
local throttled = {}
local function MarkThrottled(key, delay)
    if throttled[key] then return end
    throttled[key] = true
    C_Timer.After(delay, function()
        throttled[key] = nil
        DP:MarkDirty(key)
    end)
end

local function OnTextEvent(_, event, ...)
    local keys = eventKeys[event]
    if not keys then return end
    for key in pairs(keys) do
        local def = DP:GetText(key)
        if def and def.onEvent then
            local ok, err = pcall(def.onEvent, def, event, ...)
            if not ok then geterrorhandler()(err) end
        end
        if def and def.throttle then MarkThrottled(key, def.throttle) else DP:MarkDirty(key) end
    end
end

function DP:Subscribe()
    self.subPending = false
    GUI:UnregisterAllEvents(EV)
    wipe(eventKeys)
    local used = self:IsEnabled() and self:UsedTexts() or {}
    self.usedTexts = used   -- cache for hot callers (broker updates)
    for key in pairs(used) do
        local def = self:GetText(key)
        if def then
            InitText(def)
            for _, ev in ipairs(def.events or {}) do
                eventKeys[ev] = eventKeys[ev] or {}
                eventKeys[ev][key] = true
            end
        end
    end
    for ev in pairs(eventKeys) do
        -- events a client does not know are skipped (never registered, never unregistered)
        local valid = true
        if C_EventUtils and C_EventUtils.IsEventValid then
            local ok, v = pcall(C_EventUtils.IsEventValid, ev)
            valid = ok and v and true or false
        end
        if valid then
            GUI:RegisterEvent(ev, EV, OnTextEvent)
        else
            eventKeys[ev] = nil
        end
    end
    for key in pairs(tickKeys) do
        local def = self:GetText(key)
        if not used[key] or not (def and def.interval) then
            GUI.Tick:Remove("datapanels:" .. key)
            tickKeys[key] = nil
            skipped[key] = nil
        end
    end
    for key in pairs(used) do
        local def = self:GetText(key)
        if def and def.interval then
            tickKeys[key] = true
            GUI.Tick:Add("datapanels:" .. key, TickFn(key), def.interval)
        end
    end
end

function DP:QueueSubscriptions()
    if self.subPending then return end
    self.subPending = true
    C_Timer.After(0, function()
        DP:Subscribe()
        DP:RenderAll()
    end)
end

function DP:Unsubscribe()
    self.usedTexts = nil
    GUI:UnregisterAllEvents(EV)
    wipe(eventKeys)
    for key in pairs(tickKeys) do GUI.Tick:Remove("datapanels:" .. key) end
    wipe(tickKeys)
    wipe(skipped)
end

-------------------------------------------------------------------------------
-- Tooltips + clicks
-------------------------------------------------------------------------------
local tipOwner      -- slot button that owns the GameTooltip right now

-- tooltip above / below the slot depending on the screen half
function DP:TooltipOwner(btn, tt)
    tt = tt or GameTooltip
    tt:SetOwner(btn, "ANCHOR_NONE")
    tt:ClearAllPoints()
    local _, y = btn:GetCenter()
    local h = UIParent:GetHeight()
    if y and h and y * btn:GetEffectiveScale() / UIParent:GetEffectiveScale() > h / 2 then
        tt:SetPoint("TOP", btn, "BOTTOM", 0, -4)
    else
        tt:SetPoint("BOTTOM", btn, "TOP", 0, 4)
    end
    return tt
end

local BUTTON_NAMES = {
    LeftButton = "Left click", RightButton = "Right click", MiddleButton = "Middle click",
    ["Shift-LeftButton"] = "Shift + left click", ["Shift-RightButton"] = "Shift + right click",
    ["Shift-MiddleButton"] = "Shift + middle click", Wheel = "Mouse wheel",
}

function DP:AddHints(tt, def)
    if self:DB().tooltipHints == false then return end
    local list = def.clicks or {}
    if #list == 0 and not def.wheelHint then return end
    local ar, ag, ab = T:Accent()
    tt:AddLine(" ")
    for _, c in ipairs(list) do
        local lbl = c.label
        if type(lbl) == "function" then lbl = lbl() end
        if lbl then
            local blocked = c.combat == false and InCombatLockdown()
            tt:AddLine(("|cffffffff%s:|r %s%s"):format(BUTTON_NAMES[c.button] or c.button, lbl,
                blocked and " |cffff5555(after combat)|r" or ""), ar, ag, ab)
        end
    end
    if def.wheelHint then tt:AddLine(("|cffffffff%s:|r %s"):format(BUTTON_NAMES.Wheel, def.wheelHint), ar, ag, ab) end
end

function DP:ShowTooltip(btn, key)
    local def = self:GetText(key)
    if not def then return end
    if InCombatLockdown() and self:DB().tooltipCombat == false then return end
    -- 12.2: no tooltip for a secure slot (hearth, travel) / protected
    -- GameTooltip in combat: our lines would be blocked
    if GUI.is122 and not GUI.TooltipUsable(GameTooltip, btn) then return end
    if def.enter then
        local ok, handled = pcall(def.enter, btn, self:TextDB(key), def)
        if not ok then geterrorhandler()(handled) end
        if ok and handled then
            tipOwner = btn
            return
        end
    end
    local tt = self:TooltipOwner(btn)
    tt:ClearLines()
    tt:AddLine(def.title or def.label, T:Accent())
    if def.tooltip then
        local ok, err = pcall(def.tooltip, tt, self:TextDB(key), btn, def)
        if not ok then geterrorhandler()(err) end
    end
    self:AddHints(tt, def)
    tipOwner = btn
    tt:Show()
end

function DP:HideTooltip(btn, key)
    local def = self:GetText(key)
    if def and def.leave then pcall(def.leave, btn, def) end
    if tipOwner == btn then
        tipOwner = nil
        if GameTooltip:IsOwned(btn) then GameTooltip:Hide() end
    end
end

-- safe click: actions that open Blizzard panels are refused in combat
function DP:RunAction(action, btn)
    if not action or not action.fn then return end
    if action.combat == false and InCombatLockdown() then
        local lbl = type(action.label) == "string" and action.label or "This action"
        self:Print(lbl .. " is not available in combat.")
        return
    end
    local ok, err = pcall(action.fn, btn)
    if not ok then geterrorhandler()(err) end
end

function DP:Click(btn, key, button)
    local def = self:GetText(key)
    if not def then return end
    if def.onClick then
        -- generic handler (LibDataBroker sources get every button)
        local ok, err = pcall(def.onClick, btn, button, def)
        if not ok then geterrorhandler()(err) end
        return
    end
    if not def.clicks then return end
    local want = IsShiftKeyDown() and ("Shift-" .. button) or button
    local fallback
    for _, c in ipairs(def.clicks) do
        if c.button == want then
            GameTooltip:Hide()
            self:RunAction(c, btn)
            return
        elseif c.button == button then
            fallback = c
        end
    end
    if fallback then
        GameTooltip:Hide()
        self:RunAction(fallback, btn)
    end
end

-- slot that owns the tooltip: rebuild it (Shift shows extra lines on some texts)
function DP:RefreshTooltip()
    if not tipOwner or not GameTooltip:IsOwned(tipOwner) then return end
    local owner = tipOwner
    for id, obj in pairs(self.objects) do
        for i, s in ipairs(obj.slots) do
            if s.btn == owner then
                local p = self:PanelDB(id)
                local cfg = p and p.slots[i]
                if cfg and cfg.text ~= "" then self:ShowTooltip(owner, cfg.text) end
                return
            end
        end
    end
end

function DP:MODIFIER_STATE_CHANGED()
    self:RefreshTooltip()
end

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local function FontCfg(p)
    local db = DP:DB()
    local font = (p.font and p.font ~= "") and p.font or db.font
    local outline = (p.outline and p.outline ~= "global") and p.outline or db.outline
    local size = (p.fontSize and p.fontSize > 0) and p.fontSize or db.fontSize or 12
    return { font = font, outline = outline }, size
end

local function SlotCfg(obj, slot)
    local p = DP:PanelDB(obj.id)
    return p, p and p.slots[slot.index]
end

local function SlotFor(obj, i)
    local slot = obj.slots[i]
    if slot then return slot end
    local btn = CreateFrame("Button", nil, obj.frame)
    btn:RegisterForClicks("AnyUp")
    btn:SetFrameLevel(obj.frame:GetFrameLevel() + 2)
    local hl = btn:CreateTexture(nil, "BACKGROUND", nil, 2)
    hl:SetTexture(GUI.Media.tex.white)
    hl:SetAllPoints()
    hl:Hide()
    local fs = btn:CreateFontString(nil, "OVERLAY")
    local cfg, size = FontCfg(DP:PanelDB(obj.id) or PanelDefaults())
    T:ApplyTextFont(fs, cfg, size)      -- font before the first SetText
    fs:SetWordWrap(false)
    local div = obj.frame:CreateTexture(nil, "ARTWORK")
    div:SetTexture(GUI.Media.tex.white)
    div:Hide()
    slot = { btn = btn, fs = fs, div = div, hl = hl, index = i }
    btn:SetScript("OnEnter", function(self)
        local p, s = SlotCfg(obj, slot)
        DP:Hover(obj, true)
        if p and p.hoverHighlight then
            local r, g, b = T:Accent()
            hl:SetVertexColor(r, g, b, 0.14)
            hl:Show()
        end
        if s and s.text ~= "" and not GUI:IsUnlocked() then DP:ShowTooltip(self, s.text) end
    end)
    btn:SetScript("OnLeave", function(self)
        local _, s = SlotCfg(obj, slot)
        hl:Hide()
        DP:HideTooltip(self, s and s.text)
        DP:Hover(obj, false)
    end)
    btn:SetScript("OnClick", function(self, button)
        local _, s = SlotCfg(obj, slot)
        if s and s.text ~= "" then DP:Click(self, s.text, button) end
    end)
    btn:SetScript("OnMouseWheel", function(_, delta)
        local _, s = SlotCfg(obj, slot)
        local def = s and DP:GetText(s.text)
        if def and def.wheel then
            local ok, err = pcall(def.wheel, delta, DP:TextDB(s.text), def)
            if not ok then geterrorhandler()(err) end
            DP:RenderKey(s.text)
            DP:RefreshTooltip()
        end
    end)
    obj.slots[i] = slot
    return slot
end

local function EnsureBar(slot)
    if slot.bar then return slot.bar end
    local bar = CreateFrame("StatusBar", nil, slot.btn)
    bar:SetStatusBarTexture(T:Statusbar())
    bar:SetFrameLevel(slot.btn:GetFrameLevel())
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture(GUI.Media.tex.white)
    bg:SetAllPoints()
    bg:SetVertexColor(0, 0, 0, 0.5)
    bar:Hide()
    slot.bar = bar
    return bar
end

function DP:EnsurePanel(id)
    local p = self:PanelDB(id)
    if not p then return nil end
    local obj = self.objects[id]
    local mk = self:MoverKey(id)
    if not obj then
        GUI:CreateMover(mk, "Data Panel: " .. self:PanelLabel(id), p.width, p.height, self:DefaultPos(id))
        local f = CreateFrame("Frame", nil, UIParent)
        f:SetAllPoints(GUI:GetMover(mk))
        GUI:CreateBackdrop(f)
        obj = { id = id, frame = f, slots = {} }
        self.objects[id] = obj
        f:SetScript("OnSizeChanged", function()
            local cfg = DP:PanelDB(id)
            if cfg and obj.active then QueueRelayout(id) end
        end)
        -- "Match anchor width" (Edit Mode) while attached, e.g. to the minimap
        GUI:SetMoverResizeHandler(mk, function(w)
            local cfg = DP:PanelDB(id)
            if cfg and not cfg.fullWidth and w and w > 10 and math.abs((cfg.width or 0) - w) > 0.5 then
                cfg.width = U.Round(w)
                DP:Layout(id)
                GUI:NotifySettingsChanged()
            end
        end)
        if self.EditTabs then GUI:SetMoverSettings(mk, self:EditTabs(id)) end
    end
    GUI:SetMoverLabel(mk, "Data Panel: " .. self:PanelLabel(id))
    self:RefreshPanel(id)
    return obj
end

-- panel deleted / not part of this profile: frames stay (can't be freed)
function DP:ReleasePanel(id)
    local obj = self.objects[id]
    if obj then
        obj.active = false
        obj.frame:Hide()
    end
    GUI:SetMoverEnabled(self:MoverKey(id), false)
    self:QueueSubscriptions()
end

function DP:Style(id)
    local obj, p = self.objects[id], self:PanelDB(id)
    if not (obj and p) then return end
    local f = obj.frame
    f:SetFrameStrata(p.strata or "LOW")
    local bg = p.background
    local c = bg.color or { 0, 0, 0, 0.5 }
    local d = GUI:GetBackdrop(f)
    if d and d.bg then
        local tex = (bg.texture and bg.texture ~= "") and GUI.Media:Statusbar(bg.texture) or GUI.Media.tex.white
        d.bg:SetTexture(tex)
    end
    GUI:SetBackdropColor(f, c[1] or 0, c[2] or 0, c[3] or 0, bg.show and (c[4] or 1) or 0)
    -- (a plain vertex color from SetBackdropColor above replaces any earlier gradient)
    if d and d.bg and d.bg.SetGradient and CreateColor and bg.show and bg.gradient then
        local c2 = bg.color2 or { 0, 0, 0, 0 }
        d.bg:SetVertexColor(1, 1, 1, 1)
        d.bg:SetGradient(bg.gradientDir == "HORIZONTAL" and "HORIZONTAL" or "VERTICAL",
            CreateColor(c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 1),
            CreateColor(c2[1] or 0, c2[2] or 0, c2[3] or 0, c2[4] or 0))
    end
    local size = floor(tonumber(p.border.size) or 0)
    GUI:SetBorderSize(f, size)
    local br, bgc, bb, ba = BorderColor(p)
    if size > 0 then GUI:SetBorderColor(f, br, bgc, bb, ba or 1) end
    local cfg, fsize = FontCfg(p)
    for _, slot in ipairs(obj.slots) do
        T:ApplyTextFont(slot.fs, cfg, fsize)
        slot.div:SetVertexColor(br, bgc, bb, 0.6)
        if slot.bar then slot.bar:SetStatusBarTexture(T:Statusbar()) end
    end
end

local function PanelWidth(p)
    if p.fullWidth then return UIParent:GetWidth() end
    return max(20, tonumber(p.width) or 250)
end

local function SlotJustify(p, s)
    local a = s.align
    if a == nil or a == "panel" then a = p.justify end
    return a or "CENTER"
end

function DP:Layout(id)
    local obj, p = self.objects[id], self:PanelDB(id)
    if not (obj and p) then return end
    local w, h = PanelWidth(p), max(8, tonumber(p.height) or 24)
    GUI:SetMoverSize(self:MoverKey(id), w, h)
    -- visible slots
    local list = {}
    for i = 1, p.numSlots do
        local s = p.slots[i]
        if s and (not p.collapseEmpty or (s.text and s.text ~= "")) then list[#list + 1] = i end
    end
    for _, slot in ipairs(obj.slots) do
        slot.shown = false
        slot.btn:Hide()
        slot.div:Hide()
    end
    local n = #list
    if n == 0 then self:Style(id) return end
    local px = GUI:Pixel(obj.frame)
    local inset = floor(tonumber(p.border.size) or 0) * px
    local vertical = p.orientation == "VERTICAL"
    local innerW, innerH = w - inset * 2, h - inset * 2
    local cfg, fsize = FontCfg(p)
    -- fill texts first: auto sizing measures them
    for _, i in ipairs(list) do
        local slot = SlotFor(obj, i)
        slot.index = i
        slot.shown = true
        T:ApplyTextFont(slot.fs, cfg, fsize)
        -- font (re)applied: the text must be set again, also when unchanged -
        -- on a fresh login a font that is still loading drops the text set
        -- before it (the slot stayed empty until its value changed)
        slot.lastText = nil
        FillSlot(p, slot, p.slots[i])
        local def = self:GetText(p.slots[i].text)
        slot.btn:EnableMouseWheel(def and def.wheel and true or false)
        if def and def.progress then EnsureBar(slot) end
    end
    -- sizes along the main axis
    local sizes = {}
    if vertical then
        for k = 1, n do sizes[k] = innerH / n end
    elseif p.sizing == "auto" then
        local gap = max(0, tonumber(p.gap) or 8)
        local total = 0
        for k, i in ipairs(list) do
            local slot = obj.slots[i]
            slot.textW = slot.fs:GetUnboundedStringWidth()
            sizes[k] = slot.textW + gap * 2
            total = total + sizes[k]
        end
        if total > 0 then
            local slack = innerW - total
            if slack >= 0 then
                for k = 1, n do sizes[k] = sizes[k] + slack / n end
            else
                local f = innerW / total
                for k = 1, n do sizes[k] = sizes[k] * f end
            end
        end
    else
        for k = 1, n do sizes[k] = innerW / n end
    end
    local offset = 0
    for k, i in ipairs(list) do
        local slot = obj.slots[i]
        local s = p.slots[i]
        local btn = slot.btn
        btn:ClearAllPoints()
        if vertical then
            btn:SetPoint("TOPLEFT", obj.frame, "TOPLEFT", inset, -inset - offset)
            btn:SetSize(innerW, sizes[k])
        else
            btn:SetPoint("TOPLEFT", obj.frame, "TOPLEFT", inset + offset, -inset)
            btn:SetSize(sizes[k], innerH)
        end
        btn:Show()
        local fs = slot.fs
        local ox, oy = tonumber(s.x) or 0, tonumber(s.y) or 0
        fs:ClearAllPoints()
        fs:SetPoint("LEFT", btn, "LEFT", 4 + ox, oy)
        fs:SetPoint("RIGHT", btn, "RIGHT", -4 + ox, oy)
        fs:SetJustifyH(SlotJustify(p, s))
        if slot.bar then
            slot.bar:ClearAllPoints()
            slot.bar:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 3, 2 * px)
            slot.bar:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -3, 2 * px)
            slot.bar:SetHeight(max(px * 2, floor(innerH / 8 / px + 0.5) * px))
        end
        if p.dividers and k > 1 then
            slot.div:ClearAllPoints()
            if vertical then
                slot.div:SetPoint("LEFT", btn, "TOPLEFT", 4, 0)
                slot.div:SetPoint("RIGHT", btn, "TOPRIGHT", -4, 0)
                slot.div:SetHeight(px)
            else
                slot.div:SetPoint("TOP", btn, "TOPLEFT", 0, -3)
                slot.div:SetPoint("BOTTOM", btn, "BOTTOMLEFT", 0, 3)
                slot.div:SetWidth(px)
            end
            slot.div:Show()
        end
        offset = offset + sizes[k]
    end
    self:Style(id)
end

-------------------------------------------------------------------------------
-- Visibility / fading
-------------------------------------------------------------------------------
local function Flag(v)
    if issecretvalue(v) then return false end
    return v and true or false
end

local function InPetBattle()
    return C_PetBattles and C_PetBattles.IsInBattle and Flag(C_PetBattles.IsInBattle()) or false
end

function DP:ShouldShow(id)
    local p = self:PanelDB(id)
    if not p or not p.enabled or not self:IsEnabled() then return false end
    if GUI:IsUnlocked() then return true end
    local vis = p.visibility
    if vis == "hidden" then return false end
    local combat = self.inCombat or InCombatLockdown()
    if vis == "combat" and not combat then return false end
    if vis == "nocombat" and combat then return false end
    if vis == "group" and not Flag(IsInGroup()) then return false end
    if vis == "raid" and not Flag(IsInRaid()) then return false end
    if vis == "party" and (not Flag(IsInGroup()) or Flag(IsInRaid())) then return false end
    if vis == "solo" and Flag(IsInGroup()) then return false end
    if p.hidePetBattle and InPetBattle() then return false end
    if p.hideVehicle and Flag(UnitInVehicle and UnitInVehicle("player")) then return false end
    if p.hideMounted and Flag(IsMounted()) then return false end
    return true
end

function DP:ApplyAlpha(id)
    local obj, p = self.objects[id], self:PanelDB(id)
    if not (obj and p) then return end
    local a = tonumber(p.alpha) or 1
    if p.mouseover and not obj.hovered and not GUI:IsUnlocked() then a = tonumber(p.mouseoverAlpha) or 0 end
    obj.frame:SetAlpha(a)
end

function DP:Hover(obj, entering)
    if entering then
        obj.hovered = true
        self:ApplyAlpha(obj.id)
        return
    end
    C_Timer.After(0.15, function()
        if obj.frame:IsMouseOver() then return end
        obj.hovered = false
        DP:ApplyAlpha(obj.id)
    end)
end

function DP:UpdateVisibility(id)
    local obj = self.objects[id]
    if not obj then return end
    local show = obj.active and self:ShouldShow(id)
    obj.frame:SetShown(show and true or false)
    self:ApplyAlpha(id)
end

function DP:UpdateAllVisibility()
    for id in pairs(self.objects) do self:UpdateVisibility(id) end
end

-------------------------------------------------------------------------------
-- Refresh
-------------------------------------------------------------------------------
function DP:RefreshPanel(id)
    local obj, p = self.objects[id], self:PanelDB(id)
    if not obj or not self:IsEnabled() then return end
    if not p then self:ReleasePanel(id) return end
    obj.active = true
    GUI:SetMoverEnabled(self:MoverKey(id), p.enabled and true or false)
    self:Layout(id)
    self:UpdateVisibility(id)
    self:QueueSubscriptions()
end

-- settings changed: everything is re-laid out and re-rendered
function DP:RefreshAll()
    if not self:IsEnabled() then return end
    for _, id in ipairs(self:PanelIds()) do self:EnsurePanel(id) end
    self:SyncPanels()
    self:QueueSubscriptions()
end

-- after profile switches: panels of other profiles go quiet (callers run
-- EnsurePanel for every listed panel first, which already lays them out)
function DP:SyncPanels()
    for id in pairs(self.objects) do
        if not self:PanelDB(id) then self:ReleasePanel(id) end
    end
end

function DP:Changed()
    GUI:NotifySettingsChanged()
    GUI:Fire("DATAPANELS_CHANGED")
end

local function FullWidthChanged()
    for id in pairs(DP.objects) do
        local p = DP:PanelDB(id)
        if p and p.fullWidth then DP:Layout(id) end
    end
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------
function DP:OnInitialize()
    self:Normalize()
end

function DP:OnEnable()
    self.inCombat = InCombatLockdown()
    self:Normalize()
    for _, id in ipairs(self:PanelIds()) do self:EnsurePanel(id) end
    self:SyncPanels()
    self.textsReady = true
    self:Subscribe()
    self:RenderAll()

    local function Vis() DP:UpdateAllVisibility() end
    self:RegisterEvent("PLAYER_REGEN_DISABLED", function() DP.inCombat = true; Vis() end)
    self:RegisterEvent("PLAYER_REGEN_ENABLED", function() DP.inCombat = false; Vis() end)
    self:RegisterEvent("PET_BATTLE_OPENING_START", Vis)
    self:RegisterEvent("PET_BATTLE_CLOSE", Vis)
    self:RegisterEvent("GROUP_ROSTER_UPDATE", Vis)
    self:RegisterEvent("PLAYER_MOUNT_DISPLAY_CHANGED", Vis)
    self:RegisterEvent("PLAYER_ENTERING_WORLD", function()
        Vis()
        -- fresh login: fonts may finish loading only now - lay the panels
        -- out again (fonts + texts set anew), once more a bit later
        for _, delay in ipairs({ 1, 4 }) do
            C_Timer.After(delay, function()
                if not DP:IsEnabled() then return end
                for id in pairs(DP.objects) do
                    if DP.objects[id].active then DP:Layout(id) end
                end
                DP:RenderAll()
            end)
        end
    end)
    self:RegisterEvent("UI_SCALE_CHANGED", FullWidthChanged)
    self:RegisterEvent("DISPLAY_SIZE_CHANGED", FullWidthChanged)
    self:RegisterEvent("MODIFIER_STATE_CHANGED", "MODIFIER_STATE_CHANGED")
    self:RegisterUnitEvent("UNIT_ENTERED_VEHICLE", Vis, "player")
    self:RegisterUnitEvent("UNIT_EXITED_VEHICLE", Vis, "player")
    GUI:On("UNLOCK_CHANGED", self, function()
        Vis()
        DP:QueueSubscriptions()   -- "hidden" panels show their texts while unlocked
    end)
    GUI:On("THEME_CHANGED", self, function()
        for id in pairs(DP.objects) do DP:Style(id) end
        DP:RenderAll()
    end)
    GUI:On("PIXEL_SCALE_CHANGED", self, function()
        for id in pairs(DP.objects) do DP:Layout(id) end
    end)
    -- the minimap was re-laid out (size / border): an attached panel follows its width
    GUI:On("MINIMAP_LAYOUT_CHANGED", self, function()
        local pos = GUI:GetMoverPosition(DP:MoverKey(MINIMAP_ID))
        local holder = GUI:GetMover("Minimap")
        local cfg = DP:PanelDB(MINIMAP_ID)
        if pos and pos.matchWidth and pos.rel == "mover:Minimap" and holder and cfg and not cfg.fullWidth then
            local w = holder:GetWidth()
            if w and w > 10 and math.abs((cfg.width or 0) - w) > 0.5 then
                cfg.width = U.Round(w)
                DP:Layout(MINIMAP_ID)
            end
        end
    end)
end

function DP:OnDisable()
    self:Unsubscribe()
    for id, obj in pairs(self.objects) do
        obj.active = false
        obj.frame:Hide()
        GUI:SetMoverEnabled(self:MoverKey(id), false)
    end
    GUI:UnregisterUnitEvent("UNIT_ENTERED_VEHICLE", self)
    GUI:UnregisterUnitEvent("UNIT_EXITED_VEHICLE", self)
    GUI:Off("UNLOCK_CHANGED", self)
    GUI:Off("THEME_CHANGED", self)
    GUI:Off("PIXEL_SCALE_CHANGED", self)
    GUI:Off("MINIMAP_LAYOUT_CHANGED", self)
    if self.Popup then self.Popup:Hide() end
end

function DP:OnProfileChanged()
    self:Normalize()
    for _, id in ipairs(self:PanelIds()) do self:EnsurePanel(id) end
    self:SyncPanels()
    self:QueueSubscriptions()
end
