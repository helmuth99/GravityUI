-------------------------------------------------------------------------------
-- GravityUI - Migration: Data Panels (profile key datapanels)
--
-- Sources:
--   v1        minimap.datatext (panel under the minimap, 3 slots) and
--             datapanels.custom (free panels) + account-wide goldData.
--             v1 owned data panels: when the v1 profile has any of them,
--             its panel set replaces whatever the external suite provided.
--   legacy_eui the suite's data bars (bars + blocks) and its gold store;
--             used only for profiles without v1 data panels.
-- Positions are written in the mover format: the minimap panel stays
-- attached to the minimap mover ("mover:Minimap", follows its width), own
-- panels keep their screen position.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

local MOD = "datapanels"
local MAX_SLOTS = 8

-- v1 defaults (AceDB does not save them)
local V1_DATATEXT = {
    enabled = true, fontSize = 13, height = 25, bgOpacity = 60, borderSize = 1,
    borderColor = { 0, 0, 0, 1 }, useThemeColorBorder = false, offsetX = 0, offsetY = 0,
    slot1 = { content = "guild" }, slot2 = { content = "time", noLabel = true }, slot3 = { content = "friends" },
    popupMaxRows = 25,
}
local V1_CUSTOM = {
    enabled = true, numSlots = 3, width = 200, height = 22, fontSize = 12, bgOpacity = 60, borderSize = 1,
    point = "CENTER", relativePoint = "CENTER", x = 0, y = 0,
}

-- v1 content key -> v2 data text
local V1_TEXTS = {
    time = "time", fps = "fps", ms = "ms", gold = "gold", guild = "guild", durability = "durability",
    friends = "friends", bags = "bags", coords = "coords", spec = "spec",
}

local function Defaults()
    local d = GUI.defaults.profile.datapanels
    return type(d) == "table" and d or nil
end

local function PanelDefaults()
    local dp = GUI:GetModule("DataPanels")
    if dp and dp.PanelDefaults then return dp.PanelDefaults() end
    return nil
end

local function EmptySlots()
    local t = {}
    for i = 1, MAX_SLOTS do t[i] = { text = "", label = "panel", align = "panel", x = 0, y = 0 } end
    return t
end

local function V1Text(content, ctx)
    if type(content) ~= "string" or content == "" or content == "none" then return nil end
    if content:find("^LDB:") then return "ldb:" .. content:sub(5) end
    local key = V1_TEXTS[content]
    if not key then ctx:Unmapped(MOD, "slot content " .. content, "unknown data text") end
    return key
end

local function V1SlotLabel(s)
    if type(s) ~= "table" then return "panel" end
    if s.noLabel then return "none" end
    if s.shortLabel then return "short" end
    return "panel"
end

local function Px(v)
    return math.max(0, math.min(4, U.Round(H.Num(v, 0))))
end

-------------------------------------------------------------------------------
-- v1: panel under the minimap
-------------------------------------------------------------------------------
local function MinimapFromV1(v1, out, ctx, panels)
    local mm = type(v1.minimap) == "table" and v1.minimap or {}
    local dt = H.V1(mm.datatext, V1_DATATEXT)
    local p = PanelDefaults()
    p.name = "Minimap"
    p.enabled = H.Bool(dt.enabled, true) and mm.enabled ~= false
    -- v1 scaled the whole panel with the minimap
    local mmScale = H.Num(mm.scale, 1)
    p.height = U.Round(math.max(8, ctx:Scale(H.Num(dt.height, 25) * mmScale, "v1") or 25))
    p.fontSize = U.Round(H.Clamp(H.Num(dt.fontSize, 13), 6, 32))
    p.background.color = { 0, 0, 0, H.Alpha(H.Num(dt.bgOpacity, 60)) or 0.6 }
    p.border.size = Px(dt.borderSize)
    if dt.useThemeColorBorder then
        p.border.colorMode = "accent"
    else
        p.border.colorMode = "custom"
        p.border.color = H.Color(dt.borderColor) or { 0, 0, 0 }
    end
    p.collapseEmpty = true          -- v1 only laid out the filled slots
    p.labels = "full"
    p.slots = EmptySlots()
    local n = 0
    for i = 1, 3 do
        local s = dt["slot" .. i]
        local key = type(s) == "table" and V1Text(s.content, ctx)
        if key then
            n = n + 1
            p.slots[n] = { text = key, label = V1SlotLabel(s), align = "panel",
                           x = U.Round(H.Num(s.offsetX, 0)), y = U.Round(H.Num(s.offsetY, 0)) }
        end
    end
    p.numSlots = math.max(1, n)
    if n == 0 then p.enabled = false end
    panels.minimap = p
    ctx:Mapped(MOD, "minimap.datatext", "datapanels.panels.minimap")
    -- TOP of the panel on the minimap's bottom edge (incl. border) + v1 offsets
    ctx:SetMover(out, "DP_minimap", ctx:Pos("v1", "TOP", "mover:Minimap", "BOTTOM",
        H.Num(dt.offsetX, 0) * mmScale, H.Num(dt.offsetY, 0) * mmScale, { matchWidth = true }))
    ctx:Mapped(MOD, "minimap.datatext offsets", "movers.DP_minimap (attached to the minimap)")
    if dt.fontColor or dt.useThemeColor ~= nil then
        ctx:Unmapped(MOD, "minimap.datatext.fontColor/useThemeColor", "v1 drew labels white and values in the accent color anyway")
    end
    return H.Num(dt.popupMaxRows)
end

-------------------------------------------------------------------------------
-- v1: free panels
-------------------------------------------------------------------------------
local function NaturalLess(a, b)
    local na, nb = tonumber(tostring(a):match("(%d+)$")), tonumber(tostring(b):match("(%d+)$"))
    if na and nb and na ~= nb then return na < nb end
    return tostring(a) < tostring(b)
end

local function CustomFromV1(v1, out, ctx, panels, order)
    local src = type(v1.datapanels) == "table" and type(v1.datapanels.custom) == "table" and v1.datapanels.custom or {}
    local ids = {}
    for id, cfg in pairs(src) do
        if type(cfg) == "table" then ids[#ids + 1] = id end
    end
    table.sort(ids, NaturalLess)
    for _, v1id in ipairs(ids) do
        local c = H.V1(src[v1id], V1_CUSTOM)
        local id = "panel" .. (#order + 1)
        local p = PanelDefaults()
        p.name = (type(c.name) == "string" and c.name ~= "") and c.name or tostring(v1id)
        p.enabled = H.Bool(c.enabled, true)
        p.width = U.Round(math.max(20, ctx:Scale(H.Num(c.width, 200), "v1") or 200))
        p.height = U.Round(math.max(8, ctx:Scale(H.Num(c.height, 22), "v1") or 22))
        p.fontSize = U.Round(H.Clamp(H.Num(c.fontSize, 12), 6, 32))
        p.background.color = { 0, 0, 0, H.Alpha(H.Num(c.bgOpacity, 60)) or 0.6 }
        p.border.size = Px(c.borderSize)
        if c.useThemeColorBorder then
            p.border.colorMode = "accent"
        else
            p.border.colorMode = "custom"
            p.border.color = H.Color(c.borderColor) or { 0, 0.75, 1 }
        end
        p.labels = c.hideLabel and "none" or "full"
        p.collapseEmpty = false     -- v1 kept a share for every slot
        p.numSlots = math.max(1, math.min(MAX_SLOTS, U.Round(H.Num(c.numSlots, 3))))
        p.slots = EmptySlots()
        local slots = type(c.slots) == "table" and c.slots or {}
        for i = 1, p.numSlots do
            local s = slots[i]
            local key = type(s) == "table" and V1Text(s.content, ctx)
            if key then p.slots[i] = { text = key, label = V1SlotLabel(s), align = "panel", x = 0, y = 0 } end
        end
        panels[id] = p
        order[#order + 1] = id
        ctx:SetMover(out, "DP_" .. id, ctx:Pos("v1", c.point or "CENTER", "UIParent", c.relativePoint or c.point or "CENTER",
            H.Num(c.x, 0), H.Num(c.y, 0)))
        ctx:Mapped(MOD, "datapanels.custom[" .. tostring(v1id) .. "]", "datapanels.panels." .. id)
    end
end

local function FromV1(v1, out, ctx)
    if not (Defaults() and PanelDefaults()) then return end
    local hasCustom = type(v1.datapanels) == "table" and type(v1.datapanels.custom) == "table" and next(v1.datapanels.custom) ~= nil
    local hasMinimap = type(v1.minimap) == "table"
    if not (hasCustom or hasMinimap or type(v1.datapanels) == "table") then return end
    -- v1 owned data panels: drop what the external suite's bars produced
    for _, key in ipairs(ctx.dpEuiMovers or {}) do
        if out.movers then out.movers[key] = nil end
    end
    local dp = H.Section(out, MOD)
    local panels, order = {}, {}
    local rows = MinimapFromV1(v1, out, ctx, panels)
    CustomFromV1(v1, out, ctx, panels, order)
    dp.panels, dp.order = panels, order
    dp.nextId = #order + 1
    dp.initialized = true
    if rows then dp.popupMaxRows = U.Round(rows) end
    if type(dp.texts) ~= "table" then dp.texts = {} end
    -- v1 clock followed the minimap clock setting (local / realm)
    local clock = type(v1.minimap) == "table" and type(v1.minimap.clockConfig) == "table" and v1.minimap.clockConfig
    if clock and clock.timeFormat and clock.timeFormat ~= "local" then
        dp.texts.time = dp.texts.time or {}
        dp.texts.time.realm = true
        ctx:Mapped(MOD, "minimap.clockConfig.timeFormat", "datapanels.texts.time.realm")
    end
end

-------------------------------------------------------------------------------
-- legacy_eui: data bars -> panels
-------------------------------------------------------------------------------
local EUI_TYPES = {
    clock = "time", fps = "fps", ms = "ms", durability = "durability", combat = "combat", location = "location",
    coords = "coords", gold = "gold", bags = "bags", xprep = "xprep", spec = "spec", profession = "professions",
    profession2 = "professions", currency = "currency", ilvl = "ilvl", greatvault = "greatvault",
    timeplayed = "played", audio = "volume", spacer = "spacer",
}
local EUI_VIS = { always = "always", never = "hidden", in_combat = "combat", out_of_combat = "nocombat",
                  in_raid = "raid", in_party = "party", solo = "solo", mouseover = "always" }
local EUI_BAGS = { free = "free", used = "used", usedTotal = "usedtotal", freeTotal = "usedtotal" }
local EUI_ILVL = { equipped = "equipped", total = "overall", both = "both" }
local EUI_AUDIO = { master = "Master", sfx = "SFX", music = "Music", ambience = "Ambience", dialog = "Dialog" }

-- per-block settings -> per-text settings (first block of a type wins)
local function BlockSettings(texts, key, b)
    local s = type(b.settings) == "table" and b.settings or {}
    if texts[key] then return end
    local t = {}
    if key == "time" then
        if s.localTime ~= nil then t.realm = not s.localTime end
        if s.twentyFour ~= nil then t.twentyFour = s.twentyFour and true or false end
    elseif key == "ms" then
        t.source = (s.latencyMode == "home" and "home") or (s.latencyMode == "both" and "max") or "world"
    elseif key == "location" then
        if s.showSubZone ~= nil then t.subzone = s.showSubZone and true or false end
    elseif key == "coords" then
        if H.Num(s.precision) then t.decimals = math.max(0, math.min(2, U.Round(s.precision))) end
    elseif key == "gold" then
        if s.showSmall ~= nil then t.coins = s.showSmall and true or false end
        if s.abbreviate ~= nil then t.short = s.abbreviate and true or false end
        if s.tipToken ~= nil then t.token = s.tipToken and true or false end
    elseif key == "bags" then
        t.format = EUI_BAGS[s.value or ""] or "usedtotal"
    elseif key == "xprep" then
        t.mode = (s.mode == "xp" or s.mode == "rep") and s.mode or "auto"
    elseif key == "spec" then
        if s.showLoadout ~= nil then t.loadout = s.showLoadout and true or false end
    elseif key == "currency" then
        if H.Num(s.currencyId) then t.ids = tostring(U.Round(s.currencyId)) end
    elseif key == "ilvl" then
        t.show = EUI_ILVL[s.value or ""] or "equipped"
        if H.Num(s.precision) then t.decimals = math.max(0, math.min(2, U.Round(s.precision))) end
    elseif key == "played" then
        if s.alwaysTotal ~= nil then t.level = not s.alwaysTotal end
    elseif key == "volume" then
        t.channel = EUI_AUDIO[tostring(s.channel or ""):lower()] or "Master"
    end
    if next(t) then texts[key] = t end
end

local function FromEUI(eui, out, ctx)
    if not (Defaults() and PanelDefaults()) then return end
    local src = eui:Module("EllesmereUIDataBars")
    local bars = type(src) == "table" and type(src.bars) == "table" and src.bars or nil
    if not bars or #bars == 0 then
        ctx:Mapped(MOD, "data bars", "none configured - nothing to convert")
        return
    end
    local L = M.Layout and M.Layout.For(ctx, eui)
    local dp = H.Section(out, MOD)
    local panels, order, texts = {}, {}, {}
    ctx.dpEuiMovers = {}
    for _, bar in ipairs(bars) do
        if type(bar) == "table" and #order < 20 then
            local id = "panel" .. (#order + 1)
            local p = PanelDefaults()
            p.name = (type(bar.name) == "string" and bar.name ~= "") and bar.name or ("Bar " .. tostring(bar.id or #order + 1))
            local vertical = bar.orientation == "V"
            local length = ctx:Scale(H.Num(bar.length, 400), "eui") or 400
            local thick = ctx:Scale(H.Num(bar.thickness, 30), "eui") or 30
            p.orientation = vertical and "VERTICAL" or "HORIZONTAL"
            p.fullWidth = (bar.lengthMode == "full") and not vertical
            if vertical then p.width, p.height = U.Round(thick), U.Round(length)
            else p.width, p.height = U.Round(length), U.Round(thick) end
            p.sizing = (bar.sizingMode == "even") and "even" or (vertical and "even" or "auto")
            p.fontSize = U.Round(12 * (H.Num(bar.fontScale, 100) / 100))
            local theme = type(bar.theme) == "table" and bar.theme or {}
            local mc = H.Color(theme.modernColor, true)
            if theme.style == "modern" and mc then
                p.background.color = mc
            else
                p.background.color = { 0.05, 0.05, 0.05, H.Alpha(H.Num(theme.euiOpacity, 90)) or 0.9 }
            end
            if theme.modernGradientEnabled then
                p.background.gradient = true
                p.background.color2 = H.Color(theme.modernGradientColor, true) or { 0, 0, 0, 0 }
                p.background.gradientDir = (theme.modernGradientDir == "H" or theme.modernGradientDir == "HORIZONTAL") and "HORIZONTAL" or "VERTICAL"
            end
            p.background.texture = H.Statusbar and H.Statusbar(bar.barTexture) or ""
            if bar.hideBorder then
                p.border.size = 0
            else
                p.border.size = Px(H.Num(bar.borderSizePx, H.Num(bar.borderSize, 1)))
                local bc = H.Color(bar.borderColor)
                if bc then p.border.colorMode, p.border.color = "custom", bc end
            end
            if type(bar.barStrata) == "string" then p.strata = bar.barStrata:upper() end
            if bar.hoverHighlight ~= nil then p.hoverHighlight = bar.hoverHighlight and true or false end
            p.visibility = EUI_VIS[bar.visibility or "always"] or "always"
            if bar.visibility == "mouseover" then p.mouseover, p.mouseoverAlpha = true, 0 end
            p.collapseEmpty = true
            p.slots = EmptySlots()
            local n = 0
            for _, b in ipairs(type(bar.blocks) == "table" and bar.blocks or {}) do
                if type(b) == "table" and n < MAX_SLOTS then
                    local key = EUI_TYPES[b.type or ""]
                    if b.type == "ldb" and type(b.settings) == "table" and type(b.settings.source) == "string" then
                        key = "ldb:" .. b.settings.source
                    end
                    if key then
                        n = n + 1
                        p.slots[n] = { text = key, label = "none", align = (b.align == "LEFT" or b.align == "RIGHT") and b.align or "panel",
                                       x = U.Round(H.Num(b.xOff, 0)), y = U.Round(H.Num(b.yOff, 0)) }
                        if key:sub(1, 4) ~= "ldb:" then BlockSettings(texts, key, b) end
                    else
                        ctx:Unmapped(MOD, "data bar block " .. tostring(b.type), "no matching data text (secure buttons / suite-only)")
                    end
                end
            end
            p.numSlots = math.max(1, n)
            panels[id] = p
            order[#order + 1] = id
            -- position: the suite's unlock layout first, then its saved position
            local mk = "DP_" .. id
            local pos
            if L then
                local sp = type(bar.savedPos) == "table" and bar.savedPos or nil
                -- the layout resolver works in source units (not the scaled p.width / p.height)
                local srcL, srcT = H.Num(bar.length, 400), H.Num(bar.thickness, 30)
                L:Add("EDB_" .. tostring(bar.id), vertical and srcT or srcL, vertical and srcL or srcT, sp, mk)
                pos = L:ToMover("EDB_" .. tostring(bar.id))
            end
            if not pos and type(bar.savedPos) == "table" then
                local sp = bar.savedPos
                pos = ctx:Pos("eui", sp.point or "CENTER", "UIParent", sp.relPoint or sp.point or "CENTER", H.Num(sp.x, 0), H.Num(sp.y, 0))
            end
            if bar.snapEdge == "top" or bar.snapEdge == "bottom" then
                local edge = bar.snapEdge:upper()
                pos = ctx:Pos("eui", edge, "UIParent", edge, 0, 0)
            end
            if pos then
                ctx:SetMover(out, mk, pos)
                ctx.dpEuiMovers[#ctx.dpEuiMovers + 1] = mk
            end
            ctx:Mapped(MOD, "data bar " .. p.name, "datapanels.panels." .. id)
        end
    end
    dp.panels, dp.order, dp.nextId, dp.initialized = panels, order, #order + 1, true
    dp.texts = texts
    -- the suite has no panel under the minimap: keep ours switched off
    local mm = GUI:GetModule("DataPanels")
    if mm and mm.MinimapPanelDefaults then
        local p = mm.MinimapPanelDefaults()
        p.enabled = false
        panels.minimap = p
    end
end

-------------------------------------------------------------------------------
-- Account-wide gold per character
-------------------------------------------------------------------------------
local function GoldTable(g)
    g.datapanels = type(g.datapanels) == "table" and g.datapanels or {}
    g.datapanels.gold = type(g.datapanels.gold) == "table" and g.datapanels.gold or {}
    return g.datapanels.gold
end

-- entries v2 recorded itself are never replaced
local function Snapshot(gold, ctx)
    if ctx.dpGoldOwn then return end
    ctx.dpGoldOwn = {}
    for k in pairs(gold) do ctx.dpGoldOwn[k] = true end
end

local function GlobalFromV1(_, g, ctx)
    local src = ctx.v1Global and ctx.v1Global.goldData
    if type(src) ~= "table" then return end
    local gold = GoldTable(g)
    Snapshot(gold, ctx)
    local n = 0
    for key, d in pairs(src) do
        local realm, name = tostring(key):match("^(.*)%-([^%-]+)$")
        local money = type(d) == "table" and H.Num(d.money) or H.Num(d)
        if realm and name and money then
            local v2key = name .. " - " .. realm
            if not ctx.dpGoldOwn[v2key] then
                gold[v2key] = { money = money, class = type(d) == "table" and d.class or nil }
                n = n + 1
            end
        end
    end
    if n > 0 then ctx:Mapped(MOD, "goldData", ("global.datapanels.gold (%d characters)"):format(n)) end
end

local function GlobalFromEUI(eui, g, ctx)
    local root = eui.root or {}
    local gold = GoldTable(g)
    Snapshot(gold, ctx)
    local n = 0
    local function Put(name, realm, class, money)
        if type(name) ~= "string" or type(realm) ~= "string" or not H.Num(money) then return end
        local key = name .. " - " .. realm
        if ctx.dpGoldOwn[key] then return end
        gold[key] = { money = money, class = class }
        n = n + 1
    end
    if type(root.dataBarsGold) == "table" then
        for key, d in pairs(root.dataBarsGold) do
            if type(d) == "table" then
                local name, realm = d.name, d.realm
                if not (name and realm) then name, realm = tostring(key):match("^([^%-]+)%-(.+)$") end
                Put(name, realm, d.class, d.currentMoney or d.money)
            end
        end
    end
    if type(root.chars) == "table" then
        for _, d in pairs(root.chars) do
            if type(d) == "table" then Put(d.name, d.realm, d.class, d.gold or d.money or d.currentMoney) end
        end
    end
    if n > 0 then ctx:Mapped(MOD, "gold of the suite's characters", ("global.datapanels.gold (%d characters)"):format(n)) end
end

GUI:RegisterMigrator(MOD, {
    label = "Data Panels",
    order = 70,
    fromEUI = FromEUI,
    fromV1 = FromV1,
    globalFromEUI = GlobalFromEUI,
    globalFromV1 = GlobalFromV1,
    -- every block type of the suite's data bars the user may rely on has a
    -- data text here, except its secure travel / micro menu buttons
    replacesAddons = { "EllesmereUIDataBars" },
    available = function() return Defaults() ~= nil end,
})
