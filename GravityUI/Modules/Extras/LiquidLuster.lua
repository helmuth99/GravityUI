-------------------------------------------------------------------------------
-- GravityUI - Extras: Liquid Luster bar
-- A progress bar for the Liquid Luster potion (Edit Mode element "Liquid
-- Luster Bar"): the potion grants Lustrous Gleam, 5 stacks of +420
-- Versatility, one every 6 seconds, 30 seconds in total.
--   left   current Versatility value ("1260 Versa")
--   center stack count ("3 / 5")
--   right  time remaining ("18.0s")
-- Tick markers every 6 seconds, a spark at the fill edge and the "max
-- stack" color once all 5 stacks are up (burst window).
--
-- Same look and behaviour as the GravityUI v1 bar: tracking starts on the
-- potion cast (UNIT_SPELLCAST_SUCCEEDED) and runs on a local timer, because
-- the Lustrous Gleam aura cannot be read reliably in combat. /lltest toggles
-- a test bar (3 / 5 stacks, 18 s left).
--
-- Midnight 12.x: the cast's spell ID is only compared while it is a plain
-- value (issecretvalue); everything else is GetTime() math. No Blizzard
-- frame is touched.
-------------------------------------------------------------------------------
local _, GUI = ...
local EX = GUI:GetModule("Extras")
if not EX then return end

local T = GUI.Theme
local issecretvalue = issecretvalue or function() return false end
local floor, max, min = math.floor, math.max, math.min
local GetTime = GetTime

-- potion data (v1)
local CAST_SPELL_ID   = 1295132   -- Liquid Luster potion cast
local MAX_STACKS      = 5
local TICK_INTERVAL   = 6         -- seconds per stack
local TOTAL_DURATION  = 30        -- buff duration
local VERSA_PER_STACK = 420

local TICK_WIDTH      = 2
local UPDATE_INTERVAL = 0.05      -- 20 updates per second like v1
local SPARK_TEXTURE   = "Interface\\CastingBar\\UI-CastingBar-Spark"
local TICK_KEY        = "extras:liquidluster"

-- test bar / Edit Mode sample: 3 / 5 stacks, 12 s elapsed, 18 s remaining
local SAMPLE_ELAPSED  = 12

local LL = EX:RegisterExtra({
    key = "liquidLuster",
    label = "Liquid Luster",
    order = 10,
    retailOnly = true,   -- Midnight potion: not on WoW Forever
    keywords = "liquid luster lustrous gleam potion versatility versa bar timer stacks lltest",
    defaults = {
        enabled = false,
        locked = true,                       -- unlocked: drag the shown bar directly
        width = 260,
        height = 20,
        useThemeColor = true,                -- bar = accent, background = theme background
        barColor = { 0, 0.75, 1, 1 },
        bgColor = { 0.08, 0.08, 0.10, 0.85 },
        lastStackColor = { 0.95, 0.55, 0.1, 1 },
        texture = "Gravity",                 -- "" = theme statusbar
        font = "",                           -- "" = theme font
    },
    mover = { key = "EX_LiquidLuster", label = "Liquid Luster Bar", w = 260, h = 20,
              default = { "CENTER", "CENTER", 0, -200 } },
})
LL.CAST_SPELL_ID = CAST_SPELL_ID

LL.mode = nil        -- nil | "real" (potion running) | "test" (/lltest)
LL.maxColor = false  -- the fill shows the max stack color

-------------------------------------------------------------------------------
-- Settings
-------------------------------------------------------------------------------
local function Size(db)
    return db.width or 260, db.height or 20
end

-- the font size follows the bar height (v1)
local function FontSize(h)
    return max(9, floor(h * 0.55))
end

function LL:BarColor()
    local db = self:DB()
    if not db.useThemeColor and db.barColor then
        local c = db.barColor
        return c[1] or 0, c[2] or 0.75, c[3] or 1
    end
    return T:Accent()
end

function LL:BgColor()
    local db = self:DB()
    if not db.useThemeColor and db.bgColor then
        local c = db.bgColor
        return c[1] or 0.08, c[2] or 0.08, c[3] or 0.10, c[4] or 0.85
    end
    local r, g, b = T:Color("bg")
    return r, g, b, 0.85
end

function LL:LastStackColor()
    local c = self:DB().lastStackColor
    if c then return c[1] or 0.95, c[2] or 0.55, c[3] or 0.1, c[4] or 1 end
    return 0.95, 0.55, 0.1, 1
end

function LL:Texture()
    local name = self:DB().texture
    if name and name ~= "" then return GUI.Media:Statusbar(name) end
    return T:Statusbar()
end

-------------------------------------------------------------------------------
-- Frames (children of the Edit Mode holder)
-------------------------------------------------------------------------------
local function NewText(self, point, x, justify)
    local fs = self.fill:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(fs, 11, "OUTLINE")   -- a font before any SetText
    fs:SetPoint(point, self.frame, point, x, 0)
    fs:SetJustifyH(justify)
    fs:SetTextColor(1, 1, 1, 1)
    return fs
end

function LL:Build()
    if self.frame then return end
    local holder = self:Holder()

    local f = CreateFrame("Frame", "GravityUI_LiquidLusterBar", holder)
    f:SetPoint("CENTER", holder, "CENTER")
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(10)
    f:EnableMouse(false)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function() LL:DragStart() end)
    f:SetScript("OnDragStop", function() LL:DragStop() end)
    f:Hide()
    self.frame = f

    -- background
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    self.bg = bg

    -- 1px black border around the bar (outside, like v1)
    local border = CreateFrame("Frame", nil, f)
    GUI:CreateBackdrop(border)
    GUI:SetBackdropColor(border, 0, 0, 0, 0)
    GUI:SetBorderColor(border, 0, 0, 0, 0.8)
    self.border = border

    -- fill (a child frame: draws above the tick markers of the bar, so the
    -- markers show on the part that is not filled yet - as in v1)
    local fill = CreateFrame("StatusBar", nil, f)
    fill:SetAllPoints()
    fill:SetMinMaxValues(0, TOTAL_DURATION)
    fill:SetValue(0)
    self.fill = fill

    -- spark at the fill edge
    local spark = fill:CreateTexture(nil, "OVERLAY")
    spark:SetTexture(SPARK_TEXTURE)
    spark:SetBlendMode("ADD")
    spark:SetAlpha(0.8)
    self.spark = spark

    -- tick markers at 6, 12, 18, 24 seconds
    self.ticks = {}
    for i = 1, MAX_STACKS - 1 do
        local tick = f:CreateTexture(nil, "OVERLAY", nil, 2)
        tick:SetColorTexture(1, 1, 1, 0.35)
        self.ticks[i] = tick
    end

    self.versaText = NewText(self, "LEFT", 4, "LEFT")
    self.tickText = NewText(self, "CENTER", 0, "CENTER")
    self.timerText = NewText(self, "RIGHT", -4, "RIGHT")
end

function LL:SetFillColor()
    if self.maxColor then
        self.fill:SetStatusBarColor(self:LastStackColor())
    else
        local r, g, b = self:BarColor()
        self.fill:SetStatusBarColor(r, g, b, 1)
    end
end

function LL:PlaceSpark(elapsed)
    local w = Size(self:DB())
    self.spark:ClearAllPoints()
    self.spark:SetPoint("CENTER", self.fill, "LEFT", (elapsed / TOTAL_DURATION) * w, 0)
end

-- size, colors, texture, fonts (settings / theme / pixel scale changed)
function LL:Layout()
    local db = self:DB()
    local w, h = Size(db)
    local f = self.frame
    f:SetSize(w, h)
    self:SetHolderSize(w, h)

    self.bg:SetColorTexture(self:BgColor())
    local px = GUI:Pixel(f)
    self.border:ClearAllPoints()
    self.border:SetPoint("TOPLEFT", f, "TOPLEFT", -px, px)
    self.border:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", px, -px)

    self.fill:SetStatusBarTexture(self:Texture())
    self:SetFillColor()
    self.spark:SetSize(12, h * 2.5)

    for i, tick in ipairs(self.ticks) do
        tick:ClearAllPoints()
        tick:SetSize(TICK_WIDTH, h)
        tick:SetPoint("LEFT", f, "LEFT", (i * TICK_INTERVAL / TOTAL_DURATION) * w - (TICK_WIDTH / 2), 0)
    end

    local size = FontSize(h)
    for _, fs in ipairs({ self.versaText, self.tickText, self.timerText }) do
        T:ApplyFont(fs, size, "OUTLINE", nil, db.font)
        fs:SetShadowOffset(0, 0)   -- outline only, no drop shadow (v1)
    end
end

-------------------------------------------------------------------------------
-- Painting
-------------------------------------------------------------------------------
function LL:ShowSample()
    self.maxColor = false
    self:SetFillColor()
    self.fill:SetValue(SAMPLE_ELAPSED)
    local stacks = floor(SAMPLE_ELAPSED / TICK_INTERVAL) + 1
    self.versaText:SetFormattedText("%d Versa", stacks * VERSA_PER_STACK)
    self.tickText:SetFormattedText("%d / %d", stacks, MAX_STACKS)
    self.timerText:SetFormattedText("%.1fs", TOTAL_DURATION - SAMPLE_ELAPSED)
    self:PlaceSpark(SAMPLE_ELAPSED)
end

-- one step of a running potion (local timer, no aura API)
function LL:Update()
    if self.mode ~= "real" or not self.frame then
        GUI.Tick:Remove(TICK_KEY)
        return
    end
    local now = GetTime()
    local elapsed = now - self.startTime
    local remaining = self.endTime - now
    if remaining <= 0 then
        self:Finish()
        return
    end

    -- stack 1 at 0 s, a new stack every 6 s (stack 5 at 24 s)
    local stacks = min(MAX_STACKS, floor(elapsed / TICK_INTERVAL) + 1)
    self.fill:SetValue(elapsed)

    -- max stack color while all stacks are up (burst window)
    local wantMax = stacks >= MAX_STACKS
    if wantMax ~= self.maxColor then
        self.maxColor = wantMax
        self:SetFillColor()
    end

    self:PlaceSpark(elapsed)
    self.versaText:SetFormattedText("%d Versa", stacks * VERSA_PER_STACK)
    self.tickText:SetFormattedText("%d / %d", stacks, MAX_STACKS)
    self.timerText:SetFormattedText("%.1fs", remaining)
end

local function OnTick()
    LL:Update()
end

-- show / hide by state: running potion > test bar / Edit Mode sample > hidden
function LL:Paint()
    local f = self.frame
    if not f then return end
    if self.mode == "real" then
        f:Show()
        if not GUI.Tick:Has(TICK_KEY) then GUI.Tick:Add(TICK_KEY, OnTick, UPDATE_INTERVAL) end
        self:Update()          -- may end the run (Finish -> Paint again)
        self:UpdateMouse()
        return
    end
    GUI.Tick:Remove(TICK_KEY)
    if self.mode == "test" or self:InEditMode() then
        self:ShowSample()
        f:Show()
    else
        self.maxColor = false
        f:Hide()
    end
    self:UpdateMouse()
end

-- the buff ran out / the player died
function LL:Finish()
    self.mode = nil
    self.maxColor = false
    self:SetFillColor()
    self:Paint()
end

-------------------------------------------------------------------------------
-- Dragging the shown bar while "Lock Position" is off (Edit Mode moves it
-- always). The drop is stored as the element's Edit Mode position.
-------------------------------------------------------------------------------
function LL:UpdateMouse()
    local f = self.frame
    if not f then return end
    local can = f:IsShown() and not self:DB().locked and not GUI:IsUnlocked()
    f:EnableMouse(can and true or false)
    if not can and self.dragging then self:DragStop() end
end

function LL:DragStart()
    if self:DB().locked or GUI:IsUnlocked() or not self.holder then return end
    self.holder:SetMovable(true)
    self.holder:StartMoving()
    self.dragging = true
end

function LL:DragStop()
    if not self.dragging then return end
    self.dragging = false
    local h = self.holder
    h:StopMovingOrSizing()
    h:SetUserPlaced(false)
    local cx, cy = h:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if not (cx and ux) then return end
    local s = h:GetEffectiveScale() / UIParent:GetEffectiveScale()
    GUI:SetMoverPosition(self.mover.key, {
        point = "CENTER", rel = "UIParent", relPoint = "CENTER",
        x = cx * s - ux, y = cy * s - uy, auto = true,
    })
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
function LL:OnCast(_, unit, _, spellID)
    if unit ~= "player" or spellID == nil or issecretvalue(spellID) or spellID ~= CAST_SPELL_ID then return end
    if not self:Wanted() then return end
    self:Build()
    self.startTime = GetTime()
    self.endTime = self.startTime + TOTAL_DURATION
    self.mode = "real"
    self.maxColor = false
    self:SetFillColor()
    self:Paint()
end

function LL:OnDead()
    if self.mode then self:Finish() end
end

-------------------------------------------------------------------------------
-- Extra lifecycle (Modules/Extras/Extras.lua)
-------------------------------------------------------------------------------
function LL:Start()
    self:Build()
    GUI:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", self, "OnCast", "player")
    GUI:RegisterEvent("PLAYER_DEAD", self, "OnDead")
end

function LL:Stop()
    GUI:UnregisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", self)
    GUI:UnregisterEvent("PLAYER_DEAD", self)
    GUI.Tick:Remove(TICK_KEY)
    self.mode = nil
    self.maxColor = false
    if self.dragging then self:DragStop() end
    if self.frame then
        self.frame:EnableMouse(false)
        self.frame:Hide()
    end
end

function LL:Apply()
    self:Build()
    self:Layout()
    self:Paint()
end

-------------------------------------------------------------------------------
-- Test bar (/lltest and the options button)
-------------------------------------------------------------------------------
function LL:TestBar()
    if not GUI.db then return end
    if not EX:IsEnabled() then
        GUI:Print("The Extras module is disabled. Use the power button next to \"Extras\" in the options sidebar.")
        return
    end
    if not self:DB().enabled then
        GUI:Print("Liquid Luster Bar is disabled. Enable it in Utilities > Extras > Liquid Luster.")
        return
    end
    self:Build()
    if self.mode then
        self.mode = nil
        self.maxColor = false
        self:Paint()
        GUI:Print("Liquid Luster test bar hidden.")
        return
    end
    self.mode = "test"
    self:Paint()
    GUI:Print("Liquid Luster test bar shown. Type /lltest again to hide.")
end

SLASH_GRAVITYUILLTEST1 = "/lltest"
SlashCmdList["GRAVITYUILLTEST"] = function() LL:TestBar() end

-------------------------------------------------------------------------------
-- Options (page tab + Edit Mode panel; helpers from Modules/Extras/Options.lua)
-------------------------------------------------------------------------------
local function Textures()
    local out = { { value = "", text = "Theme statusbar" } }
    for _, it in ipairs(GUI.Widgets:MediaItems("statusbar")) do out[#out + 1] = it end
    return out
end

function LL:Sections(L, O, edit)
    local r = O.Ref(self)
    local S = L:Section("Liquid Luster Bar")
    O.Note(S, "Shows a progress bar when you use the Liquid Luster potion. Tracks the Lustrous Gleam buff "
        .. "(5 stacks, +420 Versa per stack every 6s).\n\n"
        .. "• Displays current Versatility value, stack count, and time remaining.\n"
        .. "• 6-second tick markers for visual pacing.\n"
        .. "• Move it in Edit Mode, or drag it while \"Lock position\" is off. Uses your theme accent color.\n"
        .. "• Test: /lltest")
    S:Toggle("Enable Liquid Luster Bar", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    S:Toggle("Lock position", O.Get(r, "locked"), O.Set(self, r, "locked"),
        "Off: the shown bar (test bar or a running potion) can be dragged with the left mouse button. "
        .. "Edit Mode moves it either way.")
    S:Button(nil, "Test", function() LL:TestBar() end, nil, "Shows the bar with a sample potion run.")
    if not edit then S:Button(nil, "Open Edit Mode", function() GUI:SetUnlocked(true) end) end

    S = L:Section("Size")
    S:Slider("Bar width", 100, 500, 10, O.Get(r, "width"), O.Set(self, r, "width"), nil, GUI.Widgets.PX)
    S:Slider("Bar height", 10, 40, 1, O.Get(r, "height"), O.Set(self, r, "height"),
        "The text size follows the bar height.", GUI.Widgets.PX)

    S = L:Section("Appearance")
    S:Dropdown("Bar texture", Textures, O.Get(r, "texture"), O.Set(self, r, "texture"))
    S:Dropdown("Font", function() return T:FontOverrideItems() end, O.Get(r, "font"), O.Set(self, r, "font"),
        "Global font = the theme font (Global Settings > Theme).")
    S:Toggle("Use theme color", O.Get(r, "useThemeColor"), O.Set(self, r, "useThemeColor"),
        "Bar in the theme accent color, background in the theme background color.")
    S:Skip()
    local themed = function() return not r().useThemeColor end
    S:DependAll(themed,
        S:Color("Bar color", O.CGet(r, "barColor"), O.CSet(self, r, "barColor"), false),
        S:Color("Background", O.CGet(r, "bgColor"), O.CSet(self, r, "bgColor"), true))
    S:Color("Max stack color", O.CGet(r, "lastStackColor"), O.CSet(self, r, "lastStackColor"), true,
        "Bar color while all 5 stacks are up.")
end
