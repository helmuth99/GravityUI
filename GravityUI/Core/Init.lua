-------------------------------------------------------------------------------
-- GravityUI - Init
-- Namespace, constants and the global handle.
-------------------------------------------------------------------------------
local ADDON_NAME, GUI = ...

_G.GravityUI = GUI

GUI.name        = ADDON_NAME
GUI.title       = "GravityUI"
GUI.version     = C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version") or "dev"
if GUI.version:find("@") then GUI.version = "dev" end

GUI.mediaPath   = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Media\\"
GUI.DISCORD_URL = "https://discord.gg/nBwzzHc"
GUI.WEBSITE_URL = "https://www.gravity-guild.eu"

-- This addon is "GravityUI" and replaces v1 (same folder name), so v1 is
-- never loaded next to it. isV1Replaced keeps the old side-by-side code
-- (Core/Legacy.lua) inactive; v1's data (GravityUI_DB) is still read for
-- the first-start import (Core/Migration.lua, listed in our SavedVariables).
GUI.isV1Replaced = (ADDON_NAME == "GravityUI")
GUI.slash        = "/gui"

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
