-------------------------------------------------------------------------------
-- GravityUI - UI scale
--
-- Modes (account-wide, GUI.db.global.uiscale):
--   "off"    Blizzard manages the scale (nothing is touched)
--   "pixel"  pixel perfect: 768 / physical screen height, follows resolution
--            changes automatically ("Auto")
--   "custom" a fixed scale (presets / slider)
--
-- Blizzard's own UI scale setting only accepts 0.64 - 1.15. Inside that range
-- the CVars useUiScale + uiScale are kept in sync (loading screens and the
-- game settings show the same value); smaller values (pixel perfect on 1440p
-- and 4K) are applied with UIParent:SetScale only.
--
-- Every change refreshes pixel-sized borders (GUI:RefreshPixels) and re-runs
-- the theme bindings, so 1px borders and Edit Mode pixel offsets stay exact.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local CV = GUI.CVars

local S = {}
GUI.Scale = S

S.MIN, S.MAX = 0.30, 1.50            -- slider range
S.CVAR_MIN, S.CVAR_MAX = 0.64, 1.15  -- what Blizzard's uiScale CVar accepts

S.PRESETS = {
    { key = "1080p",   label = "1080p",           scale = 768 / 1080,
      tip = "Pixel perfect for 1920 × 1080 (scale 0.7111)." },
    { key = "1440p",   label = "1440p",           scale = 768 / 1440,
      tip = "Pixel perfect for 2560 × 1440 (scale 0.5333)." },
    { key = "4k",      label = "4K",              scale = 768 / 2160,
      tip = "Pixel perfect for 3840 × 2160 (scale 0.3556)." },
    { key = "gravity", label = "GravityUI layout (0.64)", scale = 0.64,
      tip = "Scale 0.64: the layout of GravityUI Standard and the GravityUI community profiles - everything sits where it was placed, on every 16:9 resolution. Larger and easier to read on 1440p. Not pixel perfect." },
}

GUI:RegisterGlobalDefaults("uiscale", {
    mode  = "off",     -- "off" | "pixel" | "custom"
    scale = 0.64,      -- used by "custom"
})

local function DB()
    return (GUI.db and GUI.db.global.uiscale) or GUI.defaults.global.uiscale
end

function S:ScreenSize()
    local w, h = GetPhysicalScreenSize()
    return w or 0, h or 0
end

function S:PixelPerfectScale()
    local _, h = self:ScreenSize()
    if h <= 0 then return 1 end
    return 768 / h
end

function S:GetMode()
    return DB().mode or "off"
end

function S:GetCustomScale()
    return DB().scale or 1
end

-- scale GravityUI wants right now (nil = Blizzard decides)
function S:Target()
    local db = DB()
    if db.mode == "pixel" then return self:PixelPerfectScale() end
    if db.mode == "custom" then return U.Clamp(db.scale or 1, self.MIN, self.MAX) end
    return nil
end

function S:Current()
    return UIParent:GetScale()
end

-- physical screen pixels covered by one UI unit (UIParent space)
function S:PixelFactor()
    local px = GUI:Pixel(UIParent)
    if not px or px == 0 then return 1 end
    return 1 / px
end

-- is the active value pixel perfect (1 UI unit = whole pixels)?
function S:IsPixelPerfect()
    local f = self:PixelFactor()
    return math.abs(f - U.Round(f)) < 0.002
end

-------------------------------------------------------------------------------
-- Apply
-------------------------------------------------------------------------------
local lastPixel

-- something that changes the size of one physical pixel happened
function S:CheckPixels(force)
    local px = GUI:Pixel(UIParent)
    if not force and lastPixel and math.abs(px - lastPixel) < 1e-6 then return end
    lastPixel = px
    if GUI.RefreshPixels then GUI:RefreshPixels() end
    GUI.Theme:Changed()    -- every T:Bind re-runs: pixel-sized borders / offsets recompute
    GUI:Fire("UI_SCALE_APPLIED", UIParent:GetScale())
    GUI:NotifySettingsChanged()
end

local function ApplyNow(target)
    if target >= S.CVAR_MIN and target <= S.CVAR_MAX then
        -- keep Blizzard's own setting in sync where it allows the value
        if not CV:GetBool("useUiScale") then CV:Set("useUiScale", "1") end
        if not CV:Equal(CV:Get("uiScale"), target) then CV:Set("uiScale", ("%.6f"):format(target)) end
    end
    if math.abs(UIParent:GetScale() - target) > 0.0001 then
        UIParent:SetScale(target)
    end
    S:CheckPixels()
end

function S:Apply()
    local target = self:Target()
    if not target then
        GUI:RunOOC(function() S:CheckPixels() end, "uiscale")
        return
    end
    GUI:RunOOC(function() ApplyNow(target) end, "uiscale")
end

-- hand the scale back to Blizzard
function S:Release()
    GUI:RunOOC(function()
        if CV:GetBool("useUiScale") then
            local s = CV:GetNumber("uiScale")
            if s and math.abs(UIParent:GetScale() - s) > 0.0001 then UIParent:SetScale(s) end
        else
            GUI:Print("UI scale handed back to Blizzard. Reload the UI to restore the automatic scale.")
        end
        S:CheckPixels()
    end, "uiscale")
end

function S:SetMode(mode, scale)
    local db = DB()
    db.mode = mode
    if scale then db.scale = U.Round(U.Clamp(scale, self.MIN, self.MAX), 4) end
    if mode == "off" then self:Release() else self:Apply() end
    if InCombatLockdown() then GUI:Print("The UI scale will change after combat.") end
end

function S:ApplyPreset(key)
    for _, p in ipairs(self.PRESETS) do
        if p.key == key then
            self:SetMode("custom", p.scale)
            return p
        end
    end
end

-- name of the preset matching the current setting (for the options page)
function S:ActivePresetKey()
    local db = DB()
    if db.mode == "pixel" then return "auto" end
    if db.mode ~= "custom" then return nil end
    for _, p in ipairs(self.PRESETS) do
        if math.abs((db.scale or 0) - p.scale) < 0.0005 then return p.key end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Events: resolution / Blizzard scale changes re-apply (one frame later, so
-- Blizzard's own handler has finished first)
-------------------------------------------------------------------------------
local pending = false
local function Deferred()
    if pending then return end
    pending = true
    C_Timer.After(0, function()
        pending = false
        if GUI.db then S:Apply() end
    end)
end

GUI:RegisterEvent("UI_SCALE_CHANGED", S, Deferred)
GUI:RegisterEvent("DISPLAY_SIZE_CHANGED", S, Deferred)
GUI:On("GUI_READY", S, function()
    lastPixel = GUI:Pixel(UIParent)
    S:Apply()
end)
