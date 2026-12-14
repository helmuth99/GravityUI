-------------------------------------------------------------------------------
-- GravityUI - Data Panels: Designed Bars
--
-- Ready-made info bars in the Gravity look (in the spirit of XIV Databar):
-- switch them on, pick the modules, done. Any number of bars (top + bottom,
-- several small ones ...), each with its own width, position, look and
-- modules in three sections (left / center / right), an own icon in front of
-- every module, accent hover with an underline.
--
-- Modules: every data text of the Data Panels (values, tooltips, clicks come
-- from the shared text engine in DataPanels.lua) plus
--   menu       the game menu (Blizzard's micro buttons as secure "click"
--              buttons: same behavior and combat rules as Blizzard's own)
--   hearth     hearthstone (BarTravel.lua, secure button)
--   teleports  teleport list (BarTravel.lua, secure buttons)
-- Data texts can be on several bars; the three secure modules exist once
-- (on one bar at a time).
--
-- Profile: datapanels.bar = { enabled (master), bars = { bar, ... }, nextId,
-- shared settings (game menu, hearthstone, teleports) }.
-- Secure buttons live on the bars, so a bar is laid out, shown and hidden
-- only out of combat (in combat: queued; visibility changes use the alpha).
-------------------------------------------------------------------------------
local _, GUI = ...
local DP = GUI:GetModule("DataPanels")
if not DP then return end

local U, T = GUI.Utils, GUI.Theme
local floor, max = math.floor, math.max
local issecretvalue = issecretvalue or function() return false end

local BAR = { inst = {} }   -- inst[id] = runtime object of a bar
DP.Bar = BAR
local MOVER = "DP_designedbar"
local ICON_PATH = GUI.mediaPath .. "Bar\\"

-------------------------------------------------------------------------------
-- Modules + icons
-------------------------------------------------------------------------------
BAR.ICONS = {
    time = "time", system = "system", fps = "fps", ms = "ms", gold = "gold", durability = "durability",
    bags = "bags", spec = "spec", loadout = "loadout", professions = "professions", volume = "volume",
    currency = "currency", guild = "guild", friends = "friends", mail = "mail", greatvault = "greatvault",
    mythicplus = "mythicplus", xprep = "xprep", location = "location", ilvl = "ilvl", coords = "coords",
    played = "played", combat = "combat", difficulty = "difficulty", speed = "speed",
    hearth = "hearth", teleports = "teleport", menu = "m_menu",
}
-- modules that are no data text
BAR.SPECIAL = { menu = { label = "Game Menu", desc = "Character, spellbook, talents, achievements, quests, guild, group finder, journal, collections, shop and the game menu." } }
-- modules with secure buttons (built out of combat, once over all bars)
BAR.SECURE = { menu = true, hearth = true, teleports = true }

function BAR.Icon(key)
    local n = BAR.ICONS[key]
    return ICON_PATH .. (n or "m_generic")
end

-- starting points for new bars
BAR.TEMPLATES = {
    { key = "bottom", label = "Bottom bar (full width)", anchor = { "BOTTOM", "BOTTOM", 0, 0 }, full = true,
      items = { { "menu", "LEFT" }, { "spec", "LEFT" }, { "professions", "LEFT" }, { "durability", "LEFT" },
                { "time", "CENTER" },
                { "gold", "RIGHT" }, { "system", "RIGHT" }, { "volume", "RIGHT" }, { "hearth", "RIGHT" }, { "teleports", "RIGHT" } } },
    { key = "top", label = "Top bar (full width)", anchor = { "TOP", "TOP", 0, 0 }, full = true,
      items = { { "location", "LEFT" }, { "coords", "LEFT" }, { "time", "CENTER" },
                { "friends", "RIGHT" }, { "guild", "RIGHT" }, { "system", "RIGHT" } } },
    { key = "small", label = "Small bar", anchor = { "CENTER", "CENTER", 0, -260 }, full = false, width = 360,
      items = { { "durability", "LEFT" }, { "gold", "RIGHT" } } },
    { key = "empty", label = "Empty bar", anchor = { "CENTER", "CENTER", 0, -300 }, full = false, width = 500, items = {} },
}
local function Template(key)
    for _, t in ipairs(BAR.TEMPLATES) do if t.key == key then return t end end
    return BAR.TEMPLATES[1]
end

-- settings of one bar
local BAR_DEFAULTS = {
    enabled        = true,
    name           = "Bar",
    template       = "bottom",        -- default position of the mover
    fullWidth      = true,
    width          = 1200,
    height         = 28,
    strata         = "MEDIUM",
    background     = { color = { 0.03, 0.03, 0.045, 0.88 }, texture = "", gradient = false,
                       color2 = { 0, 0, 0, 0 }, gradientDir = "VERTICAL" },
    line           = { pos = "TOP", mode = "accent", color = { 1, 1, 1 }, alpha = 0.9, size = 2 },  -- pos: TOP | BOTTOM | BOTH | NONE
    iconSize       = 16,
    showIcons      = true,            -- icons in front of the modules (per module: item.noIcon)
    warnings       = "texts",         -- texts: warning colors as set on the Data Texts tab | off
    labels         = "none",          -- none | short | full: "Guild: 15" (per module: item.label)
    labelColor     = "panels",        -- panels (Style tab) | white | accent | class | custom
    labelCustom    = { 1, 1, 1 },
    iconColor      = "white",         -- white | accent | class | custom
    iconCustom     = { 1, 1, 1 },
    valueColor     = "white",         -- white | accent | class | custom | panels (Data Panels value color)
    valueCustom    = { 1, 1, 1 },
    underline      = true,            -- accent line under the hovered module
    font           = "",
    fontSize       = 12,
    outline        = "global",
    clockSize      = 16,              -- the time in the center section
    spacing        = 14,              -- space between modules
    padding        = 10,              -- space at the bar's ends
    dividers       = false,
    visibility     = "always",
    alpha          = 1,
    mouseover      = false,
    mouseoverAlpha = 0,
    hidePetBattle  = true,
    hideVehicle    = false,
    combatLock     = false,           -- in combat clicks on the bar do nothing
    items          = {},              -- { { key, section, on }, ... } (filled by Normalize)
}
BAR.BAR_DEFAULTS = BAR_DEFAULTS

DP.DEFAULTS.bar = {
    enabled        = false,           -- master switch of all designed bars
    bars           = {},
    nextId         = 1,
    hideBlizzMicro = true,            -- the game menu module hides Blizzard's micro menu (Action Bars)
    menuHidden     = {},              -- [micro button name] = true: not shown in the game menu module
    hearth         = { item = 0, random = false },   -- 0 = automatic
    teleports      = { season = true, dungeons = true, hearths = true, raids = true, class = true, toys = true, usableOnly = true, openFirst = true },
}

local function Root() return DP:DB().bar end
BAR.DB = Root      -- shared settings (game menu, hearthstone, teleports)

function BAR:BarDB(id)
    local root = Root()
    if type(root.bars) ~= "table" then return nil end
    for _, b in ipairs(root.bars) do
        if b.id == id then return b end
    end
end

function BAR:BarIds()
    local out = {}
    for _, b in ipairs(Root().bars or {}) do out[#out + 1] = b.id end
    return out
end

function BAR:BarLabel(id)
    local b = self:BarDB(id)
    return b and b.name or ("Bar " .. tostring(id))
end

local function MoverKey(id) return id == 1 and MOVER or (MOVER .. id) end
BAR.MoverKey = MoverKey

-- every module a bar can show: specials + data texts (no spacer / broker)
function BAR:AllKeys()
    local out, seen = {}, {}
    for _, k in ipairs({ "menu", "hearth", "teleports" }) do out[#out + 1] = k; seen[k] = true end
    for _, it in ipairs(Template("bottom").items) do
        if not seen[it[1]] then out[#out + 1] = it[1]; seen[it[1]] = true end
    end
    for _, key in ipairs(DP.TextOrder) do
        local def = DP.Texts[key]
        if not seen[key] and def and key ~= "spacer" then
            seen[key] = true
            out[#out + 1] = key
        end
    end
    return out
end

function BAR:Label(key)
    if self.SPECIAL[key] then return self.SPECIAL[key].label end
    local def = DP.Texts[key]
    return def and def.label or key
end

function BAR:Desc(key)
    if self.SPECIAL[key] then return self.SPECIAL[key].desc end
    local def = DP.Texts[key]
    return def and def.desc or nil
end

function BAR:Available(key)
    if self.SPECIAL[key] then return true end
    return DP.Texts[key] ~= nil
end

local function NormalizeItems(b)
    if type(b.items) ~= "table" then b.items = {} end
    local items = b.items
    local seen = {}
    for i = #items, 1, -1 do
        local it = items[i]
        if type(it) ~= "table" or not it.key or seen[it.key] then
            table.remove(items, i)
        else
            seen[it.key] = true
            if it.section ~= "LEFT" and it.section ~= "CENTER" and it.section ~= "RIGHT" then it.section = "RIGHT" end
        end
    end
    for _, key in ipairs(BAR:AllKeys()) do
        if not seen[key] then items[#items + 1] = { key = key, section = "RIGHT", on = false } end
    end
end

local function NewBarTable(id, name, tplKey)
    local tpl = Template(tplKey)
    local b = U.DeepCopy(BAR_DEFAULTS)
    b.id, b.name, b.template = id, name or tpl.label, tpl.key
    b.fullWidth = tpl.full and true or false
    if tpl.width then b.width = tpl.width end
    if tpl.key == "top" then b.line.pos = "BOTTOM" end
    b.items = {}
    for _, it in ipairs(tpl.items) do b.items[#b.items + 1] = { key = it[1], section = it[2], on = true } end
    return b
end

-- profile tables complete; old single-bar settings (first 5.17 builds) become
-- the first bar; the secure modules stay on one bar only
function BAR:Normalize()
    local root = Root()
    if type(root.bars) ~= "table" then root.bars = {} end
    if type(root.items) == "table" and #root.bars == 0 then
        local b = NewBarTable(1, "Bottom bar", "bottom")
        for k in pairs(BAR_DEFAULTS) do
            if k ~= "enabled" and k ~= "name" and k ~= "template" and root[k] ~= nil then b[k] = U.DeepCopy(root[k]) end
        end
        root.bars[1] = b
        root.nextId = max(tonumber(root.nextId) or 1, 2)
    end
    for k in pairs(BAR_DEFAULTS) do
        if k ~= "enabled" then root[k] = nil end
    end
    if root.enabled and #root.bars == 0 then
        root.bars[1] = NewBarTable(max(tonumber(root.nextId) or 1, 1), "Bottom bar", "bottom")
    end
    local maxId, seenId = 0, {}
    for i = #root.bars, 1, -1 do
        local b = root.bars[i]
        if type(b) ~= "table" then
            table.remove(root.bars, i)
        else
            if type(b.id) ~= "number" or seenId[b.id] then b.id = nil end
            if b.id then seenId[b.id] = true; maxId = max(maxId, b.id) end
        end
    end
    root.nextId = max(tonumber(root.nextId) or 1, maxId + 1)
    local owner = {}
    for _, b in ipairs(root.bars) do
        if not b.id then
            b.id = root.nextId
            root.nextId = root.nextId + 1
        end
        U.MergeDefaults(b, BAR_DEFAULTS)
        if b.warnings == true then b.warnings = "texts" elseif b.warnings == false then b.warnings = "off" end
        NormalizeItems(b)
        for _, it in ipairs(b.items) do
            if it.on and self.SECURE[it.key] then
                if owner[it.key] then it.on = false else owner[it.key] = b.id end
            end
        end
    end
    if type(root.menuHidden) ~= "table" then root.menuHidden = {} end
    if type(root.hearth) ~= "table" then root.hearth = { item = 0, random = false } end
    if type(root.teleports) ~= "table" then root.teleports = {} end
    for k, v in pairs(DP.DEFAULTS.bar.teleports) do
        if root.teleports[k] == nil then root.teleports[k] = v end
    end
end

function BAR:CreateBar(name, tplKey)
    self:Normalize()
    local root = Root()
    local id = root.nextId
    root.nextId = id + 1
    if not name or name == "" then name = Template(tplKey).label end
    local b = NewBarTable(id, name, tplKey)
    root.bars[#root.bars + 1] = b
    root.enabled = true
    -- secure modules already on another bar stay there
    self:Normalize()
    self:Refresh()
    return id
end

function BAR:DuplicateBar(id)
    local src = self:BarDB(id)
    if not src then return end
    local root = Root()
    local b = U.DeepCopy(src)
    b.id = root.nextId
    root.nextId = b.id + 1
    b.name = (src.name or "Bar") .. " copy"
    b.template = "small"
    for _, it in ipairs(b.items) do
        if self.SECURE[it.key] then it.on = false end
    end
    root.bars[#root.bars + 1] = b
    self:Normalize()
    self:Refresh()
    return b.id
end

function BAR:DeleteBar(id)
    local root = Root()
    for i, b in ipairs(root.bars) do
        if b.id == id then table.remove(root.bars, i) break end
    end
    local inst = self.inst[id]
    if inst then inst:Hide() end
    GUI:ResetMover(MoverKey(id))
    self:Refresh()
end

function BAR:RenameBar(id, name)
    local b = self:BarDB(id)
    if not b or not name or name == "" then return end
    b.name = name
    GUI:SetMoverLabel(MoverKey(id), "Designed Bar: " .. name)
    GUI:Fire("DATAPANELS_BARS_CHANGED")
end

function BAR:Item(id, key)
    local b = self:BarDB(id)
    if not b then return end
    for i, it in ipairs(b.items) do
        if it.key == key then return it, i end
    end
end

-- move an item one step within its section (delta -1 / +1; skips modules
-- of other sections and modules that are off)
function BAR:MoveItem(id, key, delta)
    local b = self:BarDB(id)
    local it, i = self:Item(id, key)
    if not (b and it) then return end
    local items = b.items
    local j = i + delta
    while items[j] and (items[j].section ~= it.section or not items[j].on) do j = j + delta end
    if not items[j] then return end
    items[i], items[j] = items[j], items[i]
    self:Layout()
end

-- put a module on a bar section ("OFF" removes it); secure modules leave
-- the bar they were on
function BAR:PlaceItem(id, key, section)
    local b = self:BarDB(id)
    local it, i = self:Item(id, key)
    if not (b and it) then return end
    if section == "OFF" then
        it.on = false
    elseif not it.on or it.section ~= section then
        table.remove(b.items, i)
        it.on, it.section = true, section
        b.items[#b.items + 1] = it
        if self.SECURE[key] then
            for _, other in ipairs(Root().bars) do
                if other.id ~= id then
                    for _, o in ipairs(other.items) do
                        if o.key == key then o.on = false end
                    end
                end
            end
        end
    end
    self:Refresh()
end

-- the bar a secure module is on (nil: none)
function BAR:SecureOwner(key)
    for _, b in ipairs(Root().bars or {}) do
        for _, it in ipairs(b.items or {}) do
            if it.key == key and it.on then return b.id end
        end
    end
end

-- master switch on and the Data Panels running
function BAR:IsActive()
    return DP:IsEnabled() and Root().enabled and true or false
end

-------------------------------------------------------------------------------
-- Colors / fonts
-------------------------------------------------------------------------------
local function ModeColor(mode, custom)
    if mode == "accent" then return T:Accent() end
    if mode == "class" then
        local _, class = UnitClass("player")
        return U.ClassColor(class)
    end
    if mode == "custom" then
        local c = custom or { 1, 1, 1 }
        return c[1] or 1, c[2] or 1, c[3] or 1
    end
    if mode == "panels" then return DP:ValueColor() end
    return 1, 1, 1
end
BAR.ModeColor = ModeColor

local function FontCfg(db)
    local g = DP:DB()
    local font = (db.font and db.font ~= "") and db.font or g.font
    local outline = (db.outline and db.outline ~= "global") and db.outline or g.outline
    return { font = font, outline = outline }, (db.fontSize and db.fontSize > 0) and db.fontSize or g.fontSize or 12
end

local function Hex(r, g, b)
    return DP.Hex(r, g, b)   -- same format as the data texts' inline colors (replaced below)
end

-- warning colors of the data texts (DP.H.RED / YELLOW)
local function IsWarnColor(r, g, b)
    local H = DP.H
    if not H then return false end
    for _, c in ipairs({ H.RED, H.YELLOW }) do
        if c and r == c[1] and g == c[2] and b == c[3] then return true end
    end
    return false
end

local function Replace(s, old, new)
    if old == new then return s end
    local out = s:gsub(old, new)
    return out
end

local function Flag(v)
    if issecretvalue(v) then return false end
    return v and true or false
end

-------------------------------------------------------------------------------
-- One bar (runtime object)
-------------------------------------------------------------------------------
local Inst = {}
Inst.__index = Inst

function BAR:Get(id)
    local o = self.inst[id]
    if not o then
        o = setmetatable({ id = id, modules = {}, mover = MoverKey(id) }, Inst)
        self.inst[id] = o
    end
    return o
end

function Inst:DB() return BAR:BarDB(self.id) end

-- label color of the bar ("panels": the Data Panels label color, Style tab)
function Inst:LabelColor()
    local db = self:DB() or BAR_DEFAULTS
    local mode = db.labelColor
    if mode == nil or mode == "panels" then return DP:LabelColor() end
    return ModeColor(mode, db.labelCustom)
end

function Inst:IsActive()
    local db = self:DB()
    return BAR:IsActive() and db and db.enabled and true or false
end

function Inst:Hover(entering)
    if entering then
        self.hovered = true
        self:ApplyAlpha()
        return
    end
    C_Timer.After(0.15, function()
        if self.frame and self.frame:IsMouseOver() then return end
        self.hovered = false
        self:ApplyAlpha()
    end)
end

-- accent icon + underline while hovered (obj.inst = its bar)
local function SetHot(obj, hot)
    obj.hot = hot
    local db = obj.inst and obj.inst:DB()
    if not db then return end
    local r, g, b
    if hot then r, g, b = T:Accent() else r, g, b = ModeColor(db.iconColor, db.iconCustom) end
    if obj.icon then obj.icon:SetVertexColor(r, g, b, 1) end
    if obj.ul then obj.ul:SetShown(hot and db.underline and true or false) end
end
BAR.SetHot = SetHot

-- icon + text + underline on a module button
function Inst:Decorate(obj, btn)
    obj.inst = self
    obj.btn = btn
    btn:SetFrameLevel(self.frame:GetFrameLevel() + 2)
    obj.icon = btn:CreateTexture(nil, "ARTWORK")
    obj.icon:SetTexture(BAR.Icon(obj.key))
    obj.fs = btn:CreateFontString(nil, "OVERLAY")
    local cfg, size = FontCfg(self:DB() or BAR_DEFAULTS)
    T:ApplyTextFont(obj.fs, cfg, size)
    obj.fs:SetWordWrap(false)
    obj.ul = btn:CreateTexture(nil, "OVERLAY")
    obj.ul:SetTexture(GUI.Media.tex.white)
    obj.ul:Hide()
    obj.div = self.frame:CreateTexture(nil, "ARTWORK")
    obj.div:SetTexture(GUI.Media.tex.white)
    obj.div:Hide()
end

-- plain data text module (insecure: changes in combat)
function Inst:NewTextModule(key)
    local inst = self
    local obj = { key = key }
    local btn = CreateFrame("Button", nil, self.frame)
    btn:RegisterForClicks("AnyUp")
    self:Decorate(obj, btn)
    local function Locked()
        local db = inst:DB()
        return db and db.combatLock and InCombatLockdown()
    end
    btn:SetScript("OnEnter", function(b)
        SetHot(obj, true)
        inst:Hover(true)
        if not GUI:IsUnlocked() then DP:ShowTooltip(b, key) end
    end)
    btn:SetScript("OnLeave", function(b)
        SetHot(obj, false)
        DP:HideTooltip(b, key)
        inst:Hover(false)
    end)
    btn:SetScript("OnClick", function(b, button)
        if Locked() then return end
        DP:Click(b, key, button)
    end)
    btn:SetScript("OnMouseWheel", function(_, delta)
        if Locked() then return end
        local def = DP:GetText(key)
        if def and def.wheel then
            local ok, err = pcall(def.wheel, delta, DP:TextDB(key), def)
            if not ok then geterrorhandler()(err) end
            DP:RenderKey(key)
            DP:RefreshTooltip()
        end
    end)
    local def = DP:GetText(key)
    btn:EnableMouseWheel(def and def.wheel and true or false)
    return obj
end

function Inst:Module(key)
    local obj = self.modules[key]
    if obj then return obj end
    if BAR.SECURE[key] and InCombatLockdown() then return nil end
    if key == "menu" then
        obj = BAR.NewMenuModule and BAR:NewMenuModule(self) or nil
    elseif key == "hearth" then
        obj = BAR.NewHearthModule and BAR:NewHearthModule(self) or nil
    elseif key == "teleports" then
        obj = BAR.NewTeleportModule and BAR:NewTeleportModule(self) or nil
    else
        obj = self:NewTextModule(key)
    end
    if obj then
        obj.inst = self
        self.modules[key] = obj
    end
    return obj
end

function Inst:EnsureFrame()
    if self.frame then return self.frame end
    local db = self:DB()
    local tpl = Template(db.template)
    local holder = GUI:CreateMover(self.mover, "Designed Bar: " .. (db.name or "Bar"), 400, db.height, tpl.anchor)
    local f = CreateFrame("Frame", self.id == 1 and "GravityUI_DesignedBar" or ("GravityUI_DesignedBar" .. self.id), UIParent)
    f:SetAllPoints(holder)
    f:SetFrameStrata(db.strata or "MEDIUM")
    f:EnableMouse(false)
    f.bg = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    f.bg:SetAllPoints()
    f.lineTop = f:CreateTexture(nil, "BORDER")
    f.lineTop:SetTexture(GUI.Media.tex.white)
    f.lineBottom = f:CreateTexture(nil, "BORDER")
    f.lineBottom:SetTexture(GUI.Media.tex.white)
    f:Hide()
    self.frame = f
    if BAR.EditTabs then GUI:SetMoverSettings(self.mover, BAR:EditTabs(self.id)) end
    -- "Match anchor width" (Edit Mode) while attached, e.g. under the minimap
    local inst = self
    GUI:SetMoverResizeHandler(self.mover, function(w)
        local cfg = inst:DB()
        if cfg and not cfg.fullWidth and w and w > 10 and math.abs((tonumber(cfg.width) or 0) - w) > 0.5 then
            cfg.width = U.Round(w)
            inst:Layout()
            GUI:NotifySettingsChanged()
        end
    end)
    return f
end

-- writes a data text module's value; returns its text width
function Inst:Fill(obj)
    if not obj.fs then return 0 end
    local key = obj.key
    local text = ""
    if not BAR.SPECIAL[key] then
        local c = DP.cache and DP.cache[key] or DP:Evaluate(key)
        if c and type(c.text) == "string" and c.text ~= "" then
            local db = self:DB() or BAR_DEFAULTS
            local vr, vg, vb = ModeColor(obj.colorMode or db.valueColor, db.valueCustom)
            local warn = db.warnings ~= false and db.warnings ~= "off"
            local r, g, b = c.r, c.g, c.b
            if r and not warn and IsWarnColor(r, g, b) then r = nil end
            if not r then r, g, b = vr, vg, vb end
            local body = c.text
            -- texts with their own colors (System: "37 fps 18 ms"): the Data
            -- Panels value color becomes the bar's, warning colors go when off
            if body:find("|c", 1, true) then
                local own = Hex(vr, vg, vb)
                body = Replace(body, Hex(DP:ValueColor()), own)
                body = Replace(body, Hex(DP:LabelColor()), Hex(self:LabelColor()))
                if not warn and DP.H then
                    body = Replace(body, Hex(unpack(DP.H.RED)), own)
                    body = Replace(body, Hex(unpack(DP.H.YELLOW)), own)
                end
            end
            text = Hex(r, g, b) .. body .. "|r"
            -- label in front ("Friends: 4") like on the panels
            local mode = obj.labelMode
            if mode == "full" or mode == "short" then
                local def = DP:GetText(key)
                local label
                if def and not def.noLabel then
                    if mode == "full" then label = c.label or def.label else label = def.short or c.label or def.label end
                end
                if type(label) == "string" and label ~= "" then
                    local lr, lg, lb = self:LabelColor()
                    text = Hex(lr, lg, lb) .. label .. ":|r " .. text
                end
            end
        end
    end
    if obj.lastText ~= text then
        obj.lastText = text
        obj.fs:SetText(text)
    end
    if text == "" then return 0 end
    local w = obj.fs:GetUnboundedStringWidth()
    if issecretvalue(w) or type(w) ~= "number" then return obj.textW or 0 end
    return w
end

-- width a module takes on the bar
function Inst:Measure(obj, db)
    if obj.Measure then return obj:Measure(db) end
    local icon = obj.iconOff and 0 or (db.iconSize or 16)
    local tw = self:Fill(obj)
    obj.textW = tw
    local gap = (icon > 0 and tw > 0) and 5 or 0
    return icon + gap + tw + (db.spacing or 14)
end

function Inst:QueueLayout()
    if self.relayoutQueued then return end
    self.relayoutQueued = true
    C_Timer.After(0, function()
        self.relayoutQueued = false
        self:Layout()
    end)
end

function Inst:RenderKey(key)
    if not self:IsActive() then return end
    local obj = self.modules[key]
    if not obj or not obj.shown or obj.Measure then return end
    local old = obj.textW or 0
    local tw = self:Fill(obj)
    -- wider: always; narrower: only noticeable changes (clock / fps jitter)
    if tw > old + 1 or tw < old - 8 then self:QueueLayout() end
end

function Inst:UsedTexts(used)
    if not self:IsActive() then return used end
    local db = self:DB()
    if db.visibility == "hidden" and not GUI:IsUnlocked() then return used end
    for _, it in ipairs(db.items) do
        if it.on and not BAR.SPECIAL[it.key] and DP.Texts[it.key] then used[it.key] = true end
    end
    return used
end

function Inst:Width()
    local db = self:DB()
    if db.fullWidth then return UIParent:GetWidth() end
    return max(100, tonumber(db.width) or 1200)
end

function Inst:Style()
    local f = self.frame
    local db = self:DB()
    if not (f and db) then return end
    f:SetFrameStrata(db.strata or "MEDIUM")
    local bg = db.background
    local c = bg.color or { 0, 0, 0, 0.8 }
    local tex = (bg.texture and bg.texture ~= "") and GUI.Media:Statusbar(bg.texture) or GUI.Media.tex.white
    f.bg:SetTexture(tex)
    f.bg:SetVertexColor(c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 1)
    if bg.gradient and f.bg.SetGradient and CreateColor then
        local c2 = bg.color2 or { 0, 0, 0, 0 }
        f.bg:SetVertexColor(1, 1, 1, 1)
        f.bg:SetGradient(bg.gradientDir == "HORIZONTAL" and "HORIZONTAL" or "VERTICAL",
            CreateColor(c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 1),
            CreateColor(c2[1] or 0, c2[2] or 0, c2[3] or 0, c2[4] or 0))
    end
    -- accent line(s)
    local ln = db.line
    local px = GUI:Pixel(f)
    local size = max(1, floor(tonumber(ln.size) or 1)) * px
    local r, g, b
    if ln.mode == "theme" then r, g, b = T:Color("border") else r, g, b = ModeColor(ln.mode, ln.color) end
    for _, l in ipairs({ f.lineTop, f.lineBottom }) do
        l:SetVertexColor(r, g, b, ln.alpha or 1)
        l:ClearAllPoints()
    end
    f.lineTop:SetPoint("TOPLEFT"); f.lineTop:SetPoint("TOPRIGHT"); f.lineTop:SetHeight(size)
    f.lineBottom:SetPoint("BOTTOMLEFT"); f.lineBottom:SetPoint("BOTTOMRIGHT"); f.lineBottom:SetHeight(size)
    local on = ln.mode ~= "none"
    f.lineTop:SetShown(on and (ln.pos == "TOP" or ln.pos == "BOTH"))
    f.lineBottom:SetShown(on and (ln.pos == "BOTTOM" or ln.pos == "BOTH"))
    -- modules
    local cfg, fsize = FontCfg(db)
    local ar, ag, ab = T:Accent()
    local br, bgc, bb = T:Color("border")
    for key, obj in pairs(self.modules) do
        if obj.fs then
            local s = (key == "time" and self.timeCenter) and (tonumber(db.clockSize) or fsize) or fsize
            T:ApplyTextFont(obj.fs, cfg, s)
            obj.lastText = nil
        end
        if obj.ul then obj.ul:SetVertexColor(ar, ag, ab, 1) end
        if obj.div then obj.div:SetVertexColor(br, bgc, bb, 0.6) end
        SetHot(obj, obj.hot)
        if obj.Restyle then obj:Restyle(db) end
    end
end

local function PlaceDecor(obj, db, h)
    local btn = obj.btn
    local icon = db.iconSize or 16
    local half = floor((db.spacing or 14) / 2)
    local withIcon = obj.icon and not obj.iconOff
    if obj.icon then
        obj.icon:ClearAllPoints()
        obj.icon:SetSize(icon, icon)
        obj.icon:SetPoint("LEFT", btn, "LEFT", half, 0)
        obj.icon:SetShown(withIcon and true or false)
    end
    if obj.fs then
        obj.fs:ClearAllPoints()
        if withIcon then
            obj.fs:SetPoint("LEFT", obj.icon, "RIGHT", 5, 0)
        else
            obj.fs:SetPoint("LEFT", btn, "LEFT", half, 0)
        end
    end
    if obj.ul then
        local px = GUI:Pixel(btn)
        obj.ul:ClearAllPoints()
        obj.ul:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", half - 2, 2 * px)
        obj.ul:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -(half - 2), 2 * px)
        obj.ul:SetHeight(max(px * 2, floor(h / 14 / px + 0.5) * px))
    end
end

function Inst:Layout()
    if not self:IsActive() then self:Hide() return end
    if InCombatLockdown() then
        GUI:RunOOC(function() self:Layout() end, "dp-bar-layout-" .. self.id)
        return
    end
    self:EnsureFrame()
    local f = self.frame
    local db = self:DB()
    local w, h = self:Width(), max(14, tonumber(db.height) or 28)
    GUI:SetMoverSize(self.mover, w, h)
    GUI:SetMoverEnabled(self.mover, true)
    -- the time gets the large font only in the center
    local timeItem = BAR:Item(self.id, "time")
    self.timeCenter = timeItem and timeItem.on and timeItem.section == "CENTER" or false
    for _, obj in pairs(self.modules) do
        obj.shown = false
        if obj.btn then obj.btn:Hide() end
        if obj.div then obj.div:Hide() end
    end
    local sections = { LEFT = {}, CENTER = {}, RIGHT = {} }
    for _, it in ipairs(db.items) do
        if it.on and BAR:Available(it.key) then
            local obj = self:Module(it.key)
            if obj then
                obj.shown = true
                -- (the game menu consists of icons: always shown)
                obj.iconOff = it.key ~= "menu" and (db.showIcons == false or it.noIcon) and true or false
                local lm = it.label
                if lm ~= "none" and lm ~= "short" and lm ~= "full" then lm = db.labels end
                obj.labelMode = lm or "none"
                local cm = it.color
                obj.colorMode = (cm == "white" or cm == "accent" or cm == "class" or cm == "panels" or cm == "custom") and cm or nil
                table.insert(sections[it.section] or sections.RIGHT, obj)
            end
        end
    end
    self:Style()
    for _, list in pairs(sections) do
        for _, obj in ipairs(list) do obj.w = self:Measure(obj, db) end
    end
    local pad = db.padding or 10
    local function Place(obj, x, first)
        local btn = obj.btn
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", f, "TOPLEFT", x, 0)
        btn:SetSize(max(1, obj.w), h)
        PlaceDecor(obj, db, h)
        if obj.Place then obj:Place(db, h) end
        btn:Show()
        if db.dividers and not first then
            local px = GUI:Pixel(f)
            obj.div:ClearAllPoints()
            obj.div:SetPoint("TOP", btn, "TOPLEFT", 0, -floor(h * 0.25))
            obj.div:SetPoint("BOTTOM", btn, "BOTTOMLEFT", 0, floor(h * 0.25))
            obj.div:SetWidth(px)
            obj.div:Show()
        end
    end
    local x = pad
    for i, obj in ipairs(sections.LEFT) do Place(obj, x, i == 1); x = x + obj.w end
    local total = 0
    for _, obj in ipairs(sections.CENTER) do total = total + obj.w end
    x = floor((w - total) / 2 + 0.5)
    for i, obj in ipairs(sections.CENTER) do Place(obj, x, i == 1); x = x + obj.w end
    x = w - pad
    for i = #sections.RIGHT, 1, -1 do
        local obj = sections.RIGHT[i]
        x = x - obj.w
        Place(obj, x, i == 1)
    end
    self:UpdateVisibility()
end

function Inst:ShouldShow()
    if not self:IsActive() then return false end
    if GUI:IsUnlocked() then return true end
    local db = self:DB()
    local vis = db.visibility
    if vis == "hidden" then return false end
    local combat = DP.inCombat or InCombatLockdown()
    if vis == "combat" and not combat then return false end
    if vis == "nocombat" and combat then return false end
    if vis == "group" and not Flag(IsInGroup()) then return false end
    if vis == "raid" and not Flag(IsInRaid()) then return false end
    if vis == "party" and (not Flag(IsInGroup()) or Flag(IsInRaid())) then return false end
    if vis == "solo" and Flag(IsInGroup()) then return false end
    if db.hidePetBattle and C_PetBattles and C_PetBattles.IsInBattle and Flag(C_PetBattles.IsInBattle()) then return false end
    if db.hideVehicle and Flag(UnitInVehicle and UnitInVehicle("player")) then return false end
    return true
end

function Inst:ApplyAlpha()
    local f = self.frame
    if not f then return end
    local db = self:DB() or BAR_DEFAULTS
    local a = tonumber(db.alpha) or 1
    if not self.want then
        a = 0
    elseif db.mouseover and not self.hovered and not GUI:IsUnlocked() then
        a = tonumber(db.mouseoverAlpha) or 0
    end
    f:SetAlpha(a)
end

-- out of combat: Show / Hide; in combat (secure buttons on the bar): alpha only
function Inst:UpdateVisibility()
    local f = self.frame
    if not f then return end
    self.want = self:ShouldShow()
    if not InCombatLockdown() then
        f:SetShown(self.want and true or false)
    elseif self.want and not f:IsShown() then
        GUI:RunOOC(function() self:UpdateVisibility() end, "dp-bar-vis-" .. self.id)
    end
    self:ApplyAlpha()
end

function Inst:Hide()
    local f = self.frame
    if not f then return end
    GUI:SetMoverEnabled(self.mover, false)
    self.want = false
    for _, obj in pairs(self.modules) do obj.shown = false end
    if InCombatLockdown() then
        f:SetAlpha(0)
        GUI:RunOOC(function() if not self:IsActive() then f:Hide() end end, "dp-bar-vis-" .. self.id)
    else
        f:Hide()
    end
end

-------------------------------------------------------------------------------
-- All bars
-------------------------------------------------------------------------------
-- runtime objects of bars that still exist in the profile
function BAR:EachInst(fn)
    for id, o in pairs(self.inst) do
        if o:DB() then fn(o, id) end
    end
end

-- module objects of a key over all bars (iterator: obj, inst)
function BAR:Modules(key)
    local list = {}
    for _, o in pairs(self.inst) do
        local obj = o.modules[key]
        if obj then list[#list + 1] = obj end
    end
    local i = 0
    return function()
        i = i + 1
        local obj = list[i]
        if obj then return obj, obj.inst end
    end
end

-- the secure module that is on a bar right now (nil: none)
function BAR:Special(key)
    for obj in self:Modules(key) do
        if obj.shown then return obj end
    end
end
-- (BAR.modules.hearth etc.: the module that is shown)
BAR.modules = setmetatable({}, { __index = function(_, key) return BAR:Special(key) end })

function BAR:Layout()
    if not self:IsActive() then self:Hide() return end
    self:Normalize()
    local alive = {}
    for _, b in ipairs(Root().bars) do
        alive[b.id] = true
        self:Get(b.id):Layout()
    end
    for id, o in pairs(self.inst) do
        if not alive[id] then o:Hide() end
    end
    self:UpdateMicroHide()
    if self.ApplyLock then self:ApplyLock() end
end

function BAR:Style()
    self:EachInst(function(o) o:Style() end)
end

function BAR:UpdateVisibility()
    self:EachInst(function(o) o:UpdateVisibility() end)
end

function BAR:Hide()
    for _, o in pairs(self.inst) do o:Hide() end
    if self.HideTravel then self:HideTravel() end
    self:UpdateMicroHide()
end

function BAR:RenderKey(key)
    if not self:IsActive() then return end
    for _, o in pairs(self.inst) do o:RenderKey(key) end
end

function BAR:UsedTexts(used)
    if not self:IsActive() then return used end
    self:EachInst(function(o) o:UsedTexts(used) end)
    -- bars not built yet (first layout pending)
    for _, b in ipairs(Root().bars or {}) do
        if not self.inst[b.id] and b.enabled then
            for _, it in ipairs(b.items or {}) do
                if it.on and not self.SPECIAL[it.key] and DP.Texts[it.key] then used[it.key] = true end
            end
        end
    end
    return used
end

-------------------------------------------------------------------------------
-- Blizzard's micro menu while the game menu module is on a bar (Action Bars)
-------------------------------------------------------------------------------
function BAR:UpdateMicroHide()
    local AB = GUI:GetModule("ActionBars")
    if not AB then return end
    local owner = self:IsActive() and self:SecureOwner("menu")
    local ob = owner and self:BarDB(owner)
    local want = ob and ob.enabled and Root().hideBlizzMicro and true or false
    if AB.microHiddenByBar == want then return end
    -- the flag is read whenever the Action Bars (re)apply the micro menu
    AB.microHiddenByBar = want
    if AB.ApplyBlizzBarVisibility and AB.db and AB.db.micro and AB:IsEnabled() and AB.db.micro.enabled then
        AB:ApplyBlizzBarVisibility("micro")
    end
end

-------------------------------------------------------------------------------
-- Tooltip refresh (Shift lines) for bar modules
-------------------------------------------------------------------------------
function BAR:RefreshTooltip()
    for _, o in pairs(self.inst) do
        for key, obj in pairs(o.modules) do
            if obj.btn and not self.SPECIAL[key] and not self.SECURE[key] and GameTooltip:IsOwned(obj.btn) then
                DP:ShowTooltip(obj.btn, key)
                return true
            end
        end
    end
    return false
end

-------------------------------------------------------------------------------
-- Hooks into the Data Panels core
-------------------------------------------------------------------------------
do
    local origRender = DP.RenderKey
    function DP:RenderKey(key)
        origRender(self, key)
        BAR:RenderKey(key)
    end
    local origUsed = DP.UsedTexts
    function DP:UsedTexts()
        return BAR:UsedTexts(origUsed(self))
    end
    local origTip = DP.RefreshTooltip
    function DP:RefreshTooltip()
        if BAR:RefreshTooltip() then return end
        origTip(self)
    end
    local origVis = DP.UpdateAllVisibility
    function DP:UpdateAllVisibility()
        origVis(self)
        BAR:UpdateVisibility()
    end
    local origEnable = DP.OnEnable
    function DP:OnEnable()
        origEnable(self)
        BAR:Enable()
    end
    local origDisable = DP.OnDisable
    function DP:OnDisable()
        origDisable(self)
        BAR:Disable()
    end
    local origProfile = DP.OnProfileChanged
    function DP:OnProfileChanged()
        origProfile(self)
        BAR:Refresh()
    end
    local origAll = DP.RefreshAll
    function DP:RefreshAll()
        origAll(self)
        BAR:Refresh()
    end
end

local EV = {}
local function LayoutFull()
    BAR:EachInst(function(o)
        if o:DB().fullWidth then o:Layout() end
    end)
end

function BAR:Enable()
    self:Normalize()
    self:Refresh()
    GUI:On("THEME_CHANGED", EV, function() BAR:Layout() end)
    GUI:On("PIXEL_SCALE_CHANGED", EV, function() BAR:Layout() end)
    GUI:On("UNLOCK_CHANGED", EV, function() BAR:UpdateVisibility() end)
    GUI:RegisterEvent("UI_SCALE_CHANGED", EV, LayoutFull)
    GUI:RegisterEvent("DISPLAY_SIZE_CHANGED", EV, LayoutFull)
    GUI:RegisterEvent("PLAYER_REGEN_ENABLED", EV, function() BAR:UpdateVisibility() end)
    GUI:RegisterEvent("PLAYER_REGEN_DISABLED", EV, function() BAR:UpdateVisibility() end)
    if self.EnableTravel then self:EnableTravel() end
end

function BAR:Disable()
    GUI:Off("THEME_CHANGED", EV)
    GUI:Off("PIXEL_SCALE_CHANGED", EV)
    GUI:Off("UNLOCK_CHANGED", EV)
    GUI:UnregisterAllEvents(EV)
    self:Hide()
end

-- settings changed / profile switched / bars switched on or off
function BAR:Refresh()
    if self:IsActive() then
        self:Layout()
        if self.RefreshTravel then self:RefreshTravel() end
    else
        self:Hide()
    end
    DP:QueueSubscriptions()
    GUI:Fire("DATAPANELS_BARS_CHANGED")
end
