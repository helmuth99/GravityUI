-------------------------------------------------------------------------------
-- GravityUI - Data Panels: Designed Bar
--
-- One ready-made info bar in the Gravity look (in the spirit of XIV Databar):
-- switch it on, pick the modules, done. Full screen width or an own width,
-- three sections (left / center / right), an own icon in front of every
-- module, accent hover with an underline, background / line / font / colors.
--
-- Modules: every data text of the Data Panels (values, tooltips, clicks come
-- from the shared text engine in DataPanels.lua) plus
--   menu       the game menu (Blizzard's micro buttons as secure "click"
--              buttons: same behavior and combat rules as Blizzard's own)
--   hearth     hearthstone (BarTravel.lua, secure button)
--   teleports  list of known teleports (BarTravel.lua, secure buttons)
--
-- Secure buttons live on the bar, so the bar is laid out, shown and hidden
-- only out of combat (in combat: queued; visibility changes use the alpha).
-------------------------------------------------------------------------------
local _, GUI = ...
local DP = GUI:GetModule("DataPanels")
if not DP then return end

local U, T = GUI.Utils, GUI.Theme
local floor, max, min = math.floor, math.max, math.min
local issecretvalue = issecretvalue or function() return false end

local BAR = { modules = {} }
DP.Bar = BAR
local MOVER = "DP_designedbar"
BAR.MOVER = MOVER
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
-- modules with secure buttons (built out of combat)
BAR.SECURE = { menu = true, hearth = true, teleports = true }

function BAR.Icon(key)
    local n = BAR.ICONS[key]
    return ICON_PATH .. (n or "m_generic")
end

local DEFAULT_ITEMS = {
    { "menu", "LEFT" }, { "spec", "LEFT" }, { "professions", "LEFT" }, { "durability", "LEFT" },
    { "time", "CENTER" },
    { "gold", "RIGHT" }, { "system", "RIGHT" }, { "volume", "RIGHT" }, { "hearth", "RIGHT" }, { "teleports", "RIGHT" },
}

DP.DEFAULTS.bar = {
    enabled        = false,
    fullWidth      = true,
    width          = 1200,
    height         = 28,
    strata         = "MEDIUM",
    background     = { color = { 0.03, 0.03, 0.045, 0.88 }, texture = "", gradient = false,
                       color2 = { 0, 0, 0, 0 }, gradientDir = "VERTICAL" },
    line           = { pos = "TOP", mode = "accent", color = { 1, 1, 1 }, alpha = 0.9, size = 1 },  -- pos: TOP | BOTTOM | BOTH | NONE
    iconSize       = 16,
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
    hideBlizzMicro = true,            -- the game menu module hides Blizzard's micro menu (Action Bars)
    menuHidden     = {},              -- [micro button name] = true: not shown in the game menu module
    hearth         = { item = 0, random = false },   -- 0 = automatic
    teleports      = { season = true, dungeons = true, raids = true, class = true, toys = true, openFirst = true },
    items          = {},              -- { { key, section, on }, ... } (filled by Normalize)
}

local function DB() return DP:DB().bar end
BAR.DB = DB

-- every module the bar can show: specials + data texts (no spacer / broker)
function BAR:AllKeys()
    local out = {}
    for _, it in ipairs(DEFAULT_ITEMS) do out[#out + 1] = it[1] end
    local seen = {}
    for _, k in ipairs(out) do seen[k] = true end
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

-- items list: defaults on the first run, new modules appended (off), unknown dropped
function BAR:Normalize()
    local db = DB()
    if type(db.items) ~= "table" then db.items = {} end
    local items = db.items
    if #items == 0 then
        for _, it in ipairs(DEFAULT_ITEMS) do items[#items + 1] = { key = it[1], section = it[2], on = true } end
    end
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
    for _, key in ipairs(self:AllKeys()) do
        if not seen[key] then items[#items + 1] = { key = key, section = "RIGHT", on = false } end
    end
    if type(db.menuHidden) ~= "table" then db.menuHidden = {} end
    if type(db.hearth) ~= "table" then db.hearth = { item = 0, random = false } end
    if type(db.teleports) ~= "table" then db.teleports = {} end
    for k, v in pairs(DP.DEFAULTS.bar.teleports) do
        if db.teleports[k] == nil then db.teleports[k] = v end
    end
end

function BAR:Item(key)
    for i, it in ipairs(DB().items) do
        if it.key == key then return it, i end
    end
end

-- move an item one step within its section (delta -1 / +1; skips modules
-- of other sections and modules that are off)
function BAR:MoveItem(key, delta)
    local items = DB().items
    local it, i = self:Item(key)
    if not it then return end
    local j = i + delta
    while items[j] and (items[j].section ~= it.section or not items[j].on) do j = j + delta end
    if not items[j] then return end
    items[i], items[j] = items[j], items[i]
    self:Layout()
end

function BAR:IsActive()
    local db = DB()
    return DP:IsEnabled() and db.enabled and true or false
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

local function IconColor() local db = DB() return ModeColor(db.iconColor, db.iconCustom) end
local function ValueColor() local db = DB() return ModeColor(db.valueColor, db.valueCustom) end

local function FontCfg()
    local db, g = DB(), DP:DB()
    local font = (db.font and db.font ~= "") and db.font or g.font
    local outline = (db.outline and db.outline ~= "global") and db.outline or g.outline
    return { font = font, outline = outline }, (db.fontSize and db.fontSize > 0) and db.fontSize or g.fontSize or 12
end

-------------------------------------------------------------------------------
-- Frames
-------------------------------------------------------------------------------
local frame

local function Hover(entering)
    if entering then
        BAR.hovered = true
        BAR:ApplyAlpha()
        return
    end
    C_Timer.After(0.15, function()
        if frame and frame:IsMouseOver() then return end
        BAR.hovered = false
        BAR:ApplyAlpha()
    end)
end
BAR.Hover = Hover

local function SetHot(obj, hot)
    obj.hot = hot
    local r, g, b
    if hot then r, g, b = T:Accent() else r, g, b = IconColor() end
    if obj.icon then obj.icon:SetVertexColor(r, g, b, 1) end
    if obj.ul then obj.ul:SetShown(hot and DB().underline and true or false) end
end
BAR.SetHot = SetHot

-- icon + text + underline on a module button
function BAR:Decorate(obj, btn)
    obj.btn = btn
    btn:SetFrameLevel(frame:GetFrameLevel() + 2)
    obj.icon = btn:CreateTexture(nil, "ARTWORK")
    obj.icon:SetTexture(BAR.Icon(obj.key))
    obj.fs = btn:CreateFontString(nil, "OVERLAY")
    local cfg, size = FontCfg()
    T:ApplyTextFont(obj.fs, cfg, size)
    obj.fs:SetWordWrap(false)
    obj.ul = btn:CreateTexture(nil, "OVERLAY")
    obj.ul:SetTexture(GUI.Media.tex.white)
    obj.ul:Hide()
    obj.div = frame:CreateTexture(nil, "ARTWORK")
    obj.div:SetTexture(GUI.Media.tex.white)
    obj.div:Hide()
end

-- plain data text module (insecure: changes in combat)
local function NewTextModule(key)
    local obj = { key = key }
    local btn = CreateFrame("Button", nil, frame)
    btn:RegisterForClicks("AnyUp")
    BAR:Decorate(obj, btn)
    btn:SetScript("OnEnter", function(self)
        SetHot(obj, true)
        Hover(true)
        if not GUI:IsUnlocked() then DP:ShowTooltip(self, key) end
    end)
    btn:SetScript("OnLeave", function(self)
        SetHot(obj, false)
        DP:HideTooltip(self, key)
        Hover(false)
    end)
    btn:SetScript("OnClick", function(self, button)
        if DB().combatLock and InCombatLockdown() then return end
        DP:Click(self, key, button)
    end)
    btn:SetScript("OnMouseWheel", function(_, delta)
        if DB().combatLock and InCombatLockdown() then return end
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

function BAR:Module(key)
    local obj = self.modules[key]
    if obj then return obj end
    if self.SECURE[key] and InCombatLockdown() then return nil end
    if key == "menu" then
        obj = self.NewMenuModule and self:NewMenuModule() or nil
    elseif key == "hearth" then
        obj = self.NewHearthModule and self:NewHearthModule() or nil
    elseif key == "teleports" then
        obj = self.NewTeleportModule and self:NewTeleportModule() or nil
    else
        obj = NewTextModule(key)
    end
    if obj then self.modules[key] = obj end
    return obj
end

function BAR:EnsureFrame()
    if frame then return frame end
    local db = DB()
    local holder = GUI:CreateMover(MOVER, "Designed Bar", 400, db.height, { "BOTTOM", "BOTTOM", 0, 0 })
    frame = CreateFrame("Frame", "GravityUI_DesignedBar", UIParent)
    frame:SetAllPoints(holder)
    frame:SetFrameStrata(db.strata or "MEDIUM")
    frame:EnableMouse(false)
    frame.bg = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    frame.bg:SetAllPoints()
    frame.lineTop = frame:CreateTexture(nil, "BORDER")
    frame.lineTop:SetTexture(GUI.Media.tex.white)
    frame.lineBottom = frame:CreateTexture(nil, "BORDER")
    frame.lineBottom:SetTexture(GUI.Media.tex.white)
    frame:Hide()
    self.frame = frame
    if self.EditTabs then GUI:SetMoverSettings(MOVER, self:EditTabs()) end
    return frame
end

-------------------------------------------------------------------------------
-- Values
-------------------------------------------------------------------------------
local function Hex(r, g, b)
    return ("|cff%02x%02x%02x"):format(floor((r or 1) * 255 + 0.5), floor((g or 1) * 255 + 0.5), floor((b or 1) * 255 + 0.5))
end

-- writes a data text module's value; returns its text width
function BAR:Fill(obj)
    if not obj.fs then return 0 end
    local key = obj.key
    local text = ""
    if not self.SPECIAL[key] then
        local c = DP.cache and DP.cache[key] or DP:Evaluate(key)
        if c and type(c.text) == "string" and c.text ~= "" then
            local r, g, b = c.r, c.g, c.b
            if not r then r, g, b = ValueColor() end
            text = Hex(r, g, b) .. c.text .. "|r"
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
function BAR:Measure(obj)
    local db = DB()
    if obj.Measure then return obj:Measure(db) end
    local icon = db.iconSize or 16
    local tw = self:Fill(obj)
    obj.textW = tw
    return icon + (tw > 0 and (5 + tw) or 0) + (db.spacing or 14)
end

-- text width changed a lot: lay out again (out of combat)
local relayoutQueued = false
local function QueueLayout()
    if relayoutQueued then return end
    relayoutQueued = true
    C_Timer.After(0, function()
        relayoutQueued = false
        BAR:Layout()
    end)
end

function BAR:RenderKey(key)
    if not self:IsActive() then return end
    local obj = self.modules[key]
    if not obj or not obj.shown or obj.Measure then return end
    local old = obj.textW or 0
    local tw = self:Fill(obj)
    -- wider: always; narrower: only noticeable changes (clock / fps jitter)
    if tw > old + 1 or tw < old - 8 then QueueLayout() end
end

function BAR:UsedTexts(used)
    if not self:IsActive() then return used end
    if DB().visibility == "hidden" and not GUI:IsUnlocked() then return used end
    for _, it in ipairs(DB().items) do
        if it.on and not self.SPECIAL[it.key] and DP.Texts[it.key] then used[it.key] = true end
    end
    return used
end

-------------------------------------------------------------------------------
-- Layout + style
-------------------------------------------------------------------------------
local function Width()
    local db = DB()
    if db.fullWidth then return UIParent:GetWidth() end
    return max(100, tonumber(db.width) or 1200)
end

function BAR:Style()
    if not frame then return end
    local db = DB()
    frame:SetFrameStrata(db.strata or "MEDIUM")
    local bg = db.background
    local c = bg.color or { 0, 0, 0, 0.8 }
    local tex = (bg.texture and bg.texture ~= "") and GUI.Media:Statusbar(bg.texture) or GUI.Media.tex.white
    frame.bg:SetTexture(tex)
    frame.bg:SetVertexColor(c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 1)
    if bg.gradient and frame.bg.SetGradient and CreateColor then
        local c2 = bg.color2 or { 0, 0, 0, 0 }
        frame.bg:SetVertexColor(1, 1, 1, 1)
        frame.bg:SetGradient(bg.gradientDir == "HORIZONTAL" and "HORIZONTAL" or "VERTICAL",
            CreateColor(c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 1),
            CreateColor(c2[1] or 0, c2[2] or 0, c2[3] or 0, c2[4] or 0))
    end
    -- accent line(s)
    local ln = db.line
    local px = GUI:Pixel(frame)
    local size = max(1, floor(tonumber(ln.size) or 1)) * px
    local r, g, b
    if ln.mode == "theme" then r, g, b = T:Color("border") else r, g, b = ModeColor(ln.mode, ln.color) end
    for _, l in ipairs({ frame.lineTop, frame.lineBottom }) do
        l:SetVertexColor(r, g, b, ln.alpha or 1)
        l:ClearAllPoints()
    end
    frame.lineTop:SetPoint("TOPLEFT"); frame.lineTop:SetPoint("TOPRIGHT"); frame.lineTop:SetHeight(size)
    frame.lineBottom:SetPoint("BOTTOMLEFT"); frame.lineBottom:SetPoint("BOTTOMRIGHT"); frame.lineBottom:SetHeight(size)
    local on = ln.mode ~= "none"
    frame.lineTop:SetShown(on and (ln.pos == "TOP" or ln.pos == "BOTH"))
    frame.lineBottom:SetShown(on and (ln.pos == "BOTTOM" or ln.pos == "BOTH"))
    -- modules
    local cfg, fsize = FontCfg()
    local ar, ag, ab = T:Accent()
    local br, bgc, bb = T:Color("border")
    for key, obj in pairs(self.modules) do
        if obj.fs then
            local s = (key == "time" and self.timeCenter) and max(fsize, db.clockSize or fsize) or fsize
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
    if obj.icon then
        obj.icon:ClearAllPoints()
        obj.icon:SetSize(icon, icon)
        obj.icon:SetPoint("LEFT", btn, "LEFT", half, 0)
    end
    if obj.fs then
        obj.fs:ClearAllPoints()
        obj.fs:SetPoint("LEFT", obj.icon or btn, obj.icon and "RIGHT" or "LEFT", obj.icon and 5 or half, 0)
    end
    if obj.ul then
        local px = GUI:Pixel(btn)
        obj.ul:ClearAllPoints()
        obj.ul:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", half - 2, 2 * px)
        obj.ul:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -(half - 2), 2 * px)
        obj.ul:SetHeight(max(px * 2, floor(h / 14 / px + 0.5) * px))
    end
end

function BAR:Layout()
    if not self:IsActive() then self:Hide() return end
    if InCombatLockdown() then
        GUI:RunOOC(function() BAR:Layout() end, "dp-bar-layout")
        return
    end
    self:Normalize()
    self:EnsureFrame()
    local db = DB()
    local w, h = Width(), max(14, tonumber(db.height) or 28)
    GUI:SetMoverSize(MOVER, w, h)
    GUI:SetMoverEnabled(MOVER, true)
    -- the time gets the large font only in the center
    local timeItem = self:Item("time")
    self.timeCenter = timeItem and timeItem.section == "CENTER" or false
    self:Style()
    for _, obj in pairs(self.modules) do
        obj.shown = false
        if obj.btn then obj.btn:Hide() end
        if obj.div then obj.div:Hide() end
    end
    local sections = { LEFT = {}, CENTER = {}, RIGHT = {} }
    for _, it in ipairs(db.items) do
        if it.on and self:Available(it.key) then
            local obj = self:Module(it.key)
            if obj then
                obj.shown = true
                obj.w = self:Measure(obj)
                table.insert(sections[it.section] or sections.RIGHT, obj)
            end
        end
    end
    local pad = db.padding or 10
    local function Place(obj, x, first)
        local btn = obj.btn
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", frame, "TOPLEFT", x, 0)
        btn:SetSize(max(1, obj.w), h)
        PlaceDecor(obj, db, h)
        if obj.Place then obj:Place(db, h) end
        btn:Show()
        if db.dividers and not first then
            local px = GUI:Pixel(frame)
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
    self:UpdateMicroHide()
    if self.ApplyLock then self:ApplyLock() end
    self:UpdateVisibility()
end

-------------------------------------------------------------------------------
-- Visibility
-------------------------------------------------------------------------------
local function Flag(v)
    if issecretvalue(v) then return false end
    return v and true or false
end

function BAR:ShouldShow()
    if not self:IsActive() then return false end
    if GUI:IsUnlocked() then return true end
    local db = DB()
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

function BAR:ApplyAlpha()
    if not frame then return end
    local db = DB()
    local a = tonumber(db.alpha) or 1
    if not self.want then
        a = 0
    elseif db.mouseover and not self.hovered and not GUI:IsUnlocked() then
        a = tonumber(db.mouseoverAlpha) or 0
    end
    frame:SetAlpha(a)
end

-- out of combat: Show / Hide; in combat (secure buttons on the bar): alpha only
function BAR:UpdateVisibility()
    if not frame then return end
    self.want = self:ShouldShow()
    if not InCombatLockdown() then
        frame:SetShown(self.want and true or false)
    elseif self.want and not frame:IsShown() then
        GUI:RunOOC(function() BAR:UpdateVisibility() end, "dp-bar-vis")
    end
    self:ApplyAlpha()
end

function BAR:Hide()
    if not frame then return end
    GUI:SetMoverEnabled(MOVER, false)
    self.want = false
    if self.HideTravel then self:HideTravel() end
    if InCombatLockdown() then
        frame:SetAlpha(0)
        GUI:RunOOC(function() if not BAR:IsActive() then frame:Hide() end end, "dp-bar-vis")
    else
        frame:Hide()
    end
    self:UpdateMicroHide()
end

-------------------------------------------------------------------------------
-- Blizzard's micro menu while the game menu module is on (Action Bars)
-------------------------------------------------------------------------------
function BAR:UpdateMicroHide()
    local AB = GUI:GetModule("ActionBars")
    if not AB then return end
    local item = self:Item("menu")
    local want = self:IsActive() and DB().hideBlizzMicro and item and item.on and true or false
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
    for key, obj in pairs(self.modules) do
        if obj.btn and not self.SPECIAL[key] and GameTooltip:IsOwned(obj.btn) and not BAR.SECURE[key] then
            DP:ShowTooltip(obj.btn, key)
            return true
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
function BAR:Enable()
    self:Normalize()
    self:Refresh()
    GUI:On("THEME_CHANGED", EV, function() BAR:Style() BAR:Layout() end)
    GUI:On("PIXEL_SCALE_CHANGED", EV, function() BAR:Layout() end)
    GUI:On("UNLOCK_CHANGED", EV, function() BAR:UpdateVisibility() end)
    GUI:RegisterEvent("UI_SCALE_CHANGED", EV, function() if DB().fullWidth then BAR:Layout() end end)
    GUI:RegisterEvent("DISPLAY_SIZE_CHANGED", EV, function() if DB().fullWidth then BAR:Layout() end end)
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

-- settings changed / profile switched / bar switched on or off
function BAR:Refresh()
    if self:IsActive() then
        self:Layout()
        if self.RefreshTravel then self:RefreshTravel() end
    else
        self:Hide()
    end
    DP:QueueSubscriptions()
end
