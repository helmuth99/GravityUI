-------------------------------------------------------------------------------
-- GravityUI - Init
-- Namespace, constants and the global handle.
-------------------------------------------------------------------------------
local ADDON_NAME, GUI = ...

_G.GravityUIv2 = GUI

GUI.name        = ADDON_NAME
GUI.title       = "GravityUI"
GUI.version     = C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version") or "dev"
if GUI.version:find("@") then GUI.version = "dev" end

GUI.mediaPath   = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Media\\"
GUI.DISCORD_URL = "https://discord.gg/nBwzzHc"

-- Main slash command. The previous GravityUI (addon "GravityUI", an
-- OptionalDep, so it is loaded before this file runs) owns /gui and
-- /gravityui itself: while it is loaded this addon keeps the old /gui2 and
-- leaves both commands alone (Core/Slash.lua).
do
    local v1 = false
    -- once this addon itself is called "GravityUI" (v1 replaced), there is no v1
    GUI.isV1Replaced = (ADDON_NAME == "GravityUI")
    if not GUI.isV1Replaced and C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "GravityUI")
        v1 = ok and loaded and true or false
    end
    -- second signal: v1 sets this at file level (debug export command)
    if not GUI.isV1Replaced and not v1 and rawget(_G, "SLASH_GUIEXPORT1") == "/gui" then v1 = true end
    GUI.v1OwnsSlash = v1
    GUI.slash       = v1 and "/gui2" or "/gui"
end

-- Client flags (GUI.isForever / GUI.game: Core/Compat.lua)
local _, _, _, tocVersion = GetBuildInfo()
GUI.tocVersion  = tocVersion or 0
GUI.isRetail    = (WOW_PROJECT_ID == WOW_PROJECT_MAINLINE) and GUI.tocVersion >= 120000

-- Brand colors (fallbacks; the live accent always comes from GUI.Theme)
GUI.BRAND = {
    accent = { 0.188, 0.820, 1.000 },   -- #30D1FF
    hex    = "30D1FF",
}

-------------------------------------------------------------------------------
-- Printing
-------------------------------------------------------------------------------
local PREFIX = "|cFF30D1FFGravity|r|cFFFFFFFFUI|r|cFF808080:|r "

function GUI:Print(...)
    local out = {}
    for i = 1, select("#", ...) do
        out[#out + 1] = tostring((select(i, ...)))
    end
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. table.concat(out, " "))
end

function GUI:Printf(fmt, ...)
    self:Print(fmt:format(...))
end

-- Debug output, only when /gui debug is on
function GUI:Debug(...)
    if self.db and self.db.global and self.db.global.debug then
        self:Print("|cFFFFAA00[debug]|r", ...)
    end
end
