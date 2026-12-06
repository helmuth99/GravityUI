-------------------------------------------------------------------------------
-- GravityUI - AFK Screen: the screen itself
--   * dims the world, shows the character model, a bottom panel with title /
--     name / guild (left), AFK timer (center), clock + GravityUI logo (right)
--   * any key or click leaves (Escape only closes the screen, no game menu)
--   * the frame has no parent (UIParent's alpha is 0 while it is shown) and
--     uses UIParent's scale, so sizes match the rest of the interface
-- Fonts follow the v2 chain (theme font / per-module override via
-- T:ApplyTextFont); colors come from the theme / class colors.
-------------------------------------------------------------------------------
local _, GUI = ...
local A = GUI:GetModule("AFKScreen")
if not A then return end

local T = GUI.Theme
local U = GUI.Utils
local Plain, SafeCall = A.Plain, A.SafeCall

local S = {}
A.Screen = S

-- keys that do not count as "back at the keyboard"
local IGNORE_KEYS = {
    LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
    LMETA = true, RMETA = true, PRINTSCREEN = true,
}

local FULL_STRATA, OVERLAY_STRATA = "FULLSCREEN_DIALOG", "HIGH"

-------------------------------------------------------------------------------
-- Build (once, on the first enter)
-------------------------------------------------------------------------------
local function Text(parent)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    T:ApplyFont(fs, 12)
    fs:SetWordWrap(false)
    return fs
end

function S:Build()
    if self.frame then return end
    local f = CreateFrame("Frame", "GravityUIv2_AFKScreen")
    f:SetFrameStrata(FULL_STRATA)
    f:SetToplevel(true)
    f:Hide()
    f:EnableMouse(true)
    f:EnableKeyboard(true)
    if not InCombatLockdown() then f:SetPropagateKeyboardInput(true) end

    f.dim = f:CreateTexture(nil, "BACKGROUND")
    f.dim:SetAllPoints()
    f.dim:SetColorTexture(0, 0, 0, 0.5)

    -- character model (below the panel: its feet disappear behind it)
    local model = CreateFrame("PlayerModel", nil, f)
    model:SetFrameLevel(f:GetFrameLevel() + 2)
    f.model = model
    if model.HasScript and model:HasScript("OnModelLoaded") then
        model:SetScript("OnModelLoaded", function(m)
            local db = A:DB().model
            SafeCall(m.SetAnimation, m, db.animation or 0)
        end)
    end

    -- bottom panel
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("BOTTOMLEFT")
    p:SetPoint("BOTTOMRIGHT")
    p:SetFrameLevel(f:GetFrameLevel() + 10)
    GUI:CreateBackdrop(p)
    f.panel = p

    f.nameAnchor = CreateFrame("Frame", nil, p)
    f.nameAnchor:SetSize(1, 1)
    f.nameAnchor:SetPoint("LEFT", p, "LEFT", 50, 4)
    f.prefix = Text(p)
    f.prefix:SetPoint("BOTTOMLEFT", f.nameAnchor, "BOTTOMLEFT", 0, 0)
    f.name = Text(p)
    f.suffix = Text(p)
    f.guild = Text(p)
    f.guild:SetPoint("TOPLEFT", f.nameAnchor, "BOTTOMLEFT", 0, -5)

    f.timer = Text(p)
    f.timer:SetPoint("CENTER", p, "CENTER", 0, 0)

    f.clock = Text(p)
    f.clock:SetPoint("BOTTOMRIGHT", p, "RIGHT", -50, 2)

    -- GravityUI logo (Media\Logo): mark + wordmark below the clock
    f.word = p:CreateTexture(nil, "ARTWORK")
    f.word:SetTexture(GUI.Media.tex.wordmark)
    f.word:SetTexCoord(0.28, 0.955, 0.33, 0.68)
    f.word:SetSize(123, 16)
    f.word:SetPoint("TOPRIGHT", f.clock, "BOTTOMRIGHT", 0, -6)
    f.logo = p:CreateTexture(nil, "ARTWORK")
    f.logo:SetTexture(GUI.Media.tex.logoS)
    f.logo:SetSize(20, 20)
    f.logo:SetPoint("RIGHT", f.word, "LEFT", -6, 0)

    f.hint = Text(f)
    f.hint:SetPoint("BOTTOM", p, "TOP", 0, 10)

    -- soft fade in
    local fade = f:CreateAnimationGroup()
    local a = fade:CreateAnimation("Alpha")
    a:SetFromAlpha(0)
    a:SetToAlpha(1)
    a:SetDuration(0.4)
    f.fade = fade

    f:SetScript("OnKeyDown", function(self, key)
        if IGNORE_KEYS[key] then return end
        if key == "ESCAPE" and not InCombatLockdown() then
            self:SetPropagateKeyboardInput(false)
        end
        A:Exit("user")
    end)
    f:SetScript("OnMouseDown", function() A:Exit("user") end)

    self.frame = f
    A.Notify:Build(f)
end

-------------------------------------------------------------------------------
-- Show / hide
-------------------------------------------------------------------------------
function S:Show()
    local f = self.frame
    if not f then return end
    f:ClearAllPoints()
    f:SetScale(UIParent:GetScale())
    f:SetAllPoints(UIParent)
    f:SetFrameStrata(FULL_STRATA)
    if not InCombatLockdown() then f:SetPropagateKeyboardInput(true) end
    f:Show()
    f.fade:Stop()
    f.fade:Play()
    self:ApplyModel()
end

function S:Hide()
    local f = self.frame
    if not f then return end
    f.fade:Stop()
    f:Hide()
    SafeCall(f.model.ClearModel, f.model)
end

-- interface revealed for a Blizzard dialog: stay below the DIALOG strata
function S:SetOverlay(on)
    local f = self.frame
    if not f then return end
    f:SetFrameStrata(on and OVERLAY_STRATA or FULL_STRATA)
    self:PaintHint()
end

-------------------------------------------------------------------------------
-- Paint (every setting applies live)
-------------------------------------------------------------------------------
local function Size(base) return math.max(6, U.Round(base * (A:DB().textScale or 1))) end

-- name, title before / after the name (plain values only)
local function NameParts(showTitle)
    local name = UnitName("player")
    if not Plain(name) then return name, "", "", true end
    -- WoW Forever: "Name Surname" (no realm)
    local shown = name
    if GUI.isForever then
        local cn = GUI.Compat.CharName()
        if type(cn) == "string" and cn ~= "" then shown = cn end
    end
    local pre, suf = "", ""
    if showTitle and UnitPVPName then
        local full = SafeCall(UnitPVPName, "player")
        if Plain(full) and type(full) == "string" and type(name) == "string" and name ~= "" then
            local s, e = full:find(shown, 1, true)
            if not s and shown ~= name then s, e = full:find(name, 1, true) end
            if s then
                pre = U.Trim(full:sub(1, s - 1))
                suf = U.Trim(full:sub(e + 1))
                -- matched on the first name only: the surname is part of the shown name
                if shown ~= name then
                    local sur = U.Trim(shown:sub(#name + 1))
                    if sur ~= "" and suf:sub(1, #sur) == sur then suf = U.Trim(suf:sub(#sur + 1)) end
                end
            end
        end
    end
    return shown, pre, suf, false
end

local function GuildLine(info)
    local parts = {}
    if info.guild and IsInGuild and IsInGuild() then
        local gname, rank = SafeCall(GetGuildInfo, "player")
        if Plain(gname) and type(gname) == "string" and gname ~= "" then
            local s = info.brackets and ("<" .. gname .. ">") or gname
            if info.rank and Plain(rank) and type(rank) == "string" and rank ~= "" then s = s .. "  " .. rank end
            parts[#parts + 1] = s
        end
    end
    if info.realm and not GUI.isForever then   -- Forever: no realms (the realm name is the server rule set)
        local realm = GetRealmName and SafeCall(GetRealmName)
        if Plain(realm) and type(realm) == "string" and realm ~= "" then parts[#parts + 1] = realm end
    end
    return table.concat(parts, "  -  ")
end

function S:PaintHint()
    local f = self.frame
    if not f then return end
    local db, st = A:DB(), A.state
    if not db.hint then
        f.hint:Hide()
        return
    end
    f.hint:Show()
    if st.preview then
        f.hint:SetText("Preview - click or press Escape to close")
    elseif st.overlay then
        f.hint:SetText("Answer the dialog - click or press a key to return")
    else
        f.hint:SetText("Click or press a key to return")
    end
end

function S:Paint()
    local f = self.frame
    if not f then return end
    local db = A:DB()
    local r, g, b = A:Color()
    local fcfg = db.font

    f.dim:SetColorTexture(0, 0, 0, db.dim or 0.5)

    -- panel
    local p = f.panel
    p:SetHeight(db.panelHeight or 90)
    local br, bg, bb = T:Color("bg")
    GUI:SetBackdropColor(p, br, bg, bb, 0.85)
    GUI:SetBorderSize(p, db.borderSize or 2)
    GUI:SetBorderColor(p, r, g, b, 1)

    -- name / title
    local name, pre, suf, secret = NameParts(db.info.title)
    T:ApplyTextFont(f.prefix, fcfg, Size(20))
    T:ApplyTextFont(f.name, fcfg, Size(36))
    T:ApplyTextFont(f.suffix, fcfg, Size(20))
    f.prefix:SetTextColor(1, 1, 1)
    f.suffix:SetTextColor(1, 1, 1)
    f.name:SetTextColor(r, g, b)
    f.prefix:SetText(pre)
    if secret then
        -- secret name: only handed to the widget, never compared or concatenated
        if not pcall(f.name.SetFormattedText, f.name, "%s", name) then f.name:SetText("") end
    else
        f.name:SetText(name or "")
    end
    f.suffix:SetText(suf)
    f.name:ClearAllPoints()
    f.name:SetPoint("BOTTOMLEFT", f.prefix, "BOTTOMRIGHT", pre ~= "" and 6 or 0, -3)
    f.suffix:ClearAllPoints()
    f.suffix:SetPoint("BOTTOMLEFT", f.name, "BOTTOMRIGHT", (suf ~= "" and suf:sub(1, 1) ~= ",") and 6 or 0, 3)

    -- guild / realm
    T:ApplyTextFont(f.guild, fcfg, Size(20))
    f.guild:SetTextColor(1, 1, 1)
    f.guild:SetText(GuildLine(db.info))

    -- clock / timer
    T:ApplyTextFont(f.clock, fcfg, Size(36))
    f.clock:SetTextColor(r, g, b)
    T:ApplyTextFont(f.timer, fcfg, Size(24))
    f.timer:SetTextColor(r, g, b)
    self:UpdateTime()

    -- logo
    f.logo:SetShown(db.logo)
    f.word:SetShown(db.logo)

    -- hint
    T:ApplyTextFont(f.hint, fcfg, Size(13), nil, "textDim")
    self:PaintHint()

    -- model
    local m = db.model
    local sc = m.scale or 1
    f.model:ClearAllPoints()
    f.model:SetSize(600 * sc, 800 * sc)
    f.model:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -150, 50)
    if f:IsShown() then self:ApplyModel() end
end

function S:ApplyModel()
    local f = self.frame
    if not f then return end
    local m = A:DB().model
    if not m.show then
        f.model:Hide()
        return
    end
    f.model:Show()
    SafeCall(f.model.SetUnit, f.model, "player")
    SafeCall(f.model.SetFacing, f.model, 0.2)
    SafeCall(f.model.SetAnimation, f.model, m.animation or 0)
end

function S:UpdateTime()
    local f = self.frame
    if not f then return end
    local t = A:DB().time
    if t.clock then
        f.clock:SetText(A:ClockText())
        f.clock:Show()
    else
        f.clock:SetText("")
        f.clock:Hide()
    end
    if t.timer then
        f.timer:SetText("AFK for: " .. A:FormatDuration(GetTime() - A.state.startTime))
        f.timer:Show()
    else
        f.timer:Hide()
    end
end
