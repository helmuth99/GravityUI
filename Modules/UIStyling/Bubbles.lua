-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: chat bubbles
-- (moved here from the Chat module)
--   * font     the global ChatBubbleFont object every bubble uses: works in
--              instances too, where the bubbles themselves are protected
--   * skin     flat background + pixel border instead of Blizzard's bubble
--              art, outside instances only (in instances the bubble frames
--              are forbidden for addons)
--   * CVars    Blizzard's "show chat bubbles" / "party chat bubbles"
--
-- Event driven: a chat / NPC say event means a bubble may have appeared ->
-- one pass over C_ChatBubbles.GetAllChatBubbles() (plus one retry on the
-- next frame). No OnUpdate, no ticker. Message texts are never read.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local pcall, type, select = pcall, type, select
local issecretvalue = issecretvalue or function() return false end
local Usable = US.Usable

local B = {}
US.Bubbles = B

local function DB() return US:DB().bubbles end

-------------------------------------------------------------------------------
-- Font
-------------------------------------------------------------------------------
local fontOrig

function B:ApplyFont()
    local font = rawget(_G, "ChatBubbleFont")
    if not (font and font.SetFont) then return end
    if not fontOrig then
        local path, size, flags = font:GetFont()
        if path then fontOrig = { path, size, flags } end
    end
    local d = DB()
    if US:IsEnabled() and d.enabled then
        local path, size, flags = T:Font(math.max(6, d.size or 8), d.outline or "OUTLINE", d.font)
        pcall(font.SetFont, font, path, size, flags)
    elseif fontOrig then
        pcall(font.SetFont, font, fontOrig[1], fontOrig[2], fontOrig[3] or "")
    end
end

-- Blizzard settings (CVars, account-wide, not part of the profile)
function B:CVar(name, value)
    if value == nil then return GetCVarBool and GetCVarBool(name) or false end
    if InCombatLockdown() then
        GUI:RunOOC(function() B:CVar(name, value) end, "uistyling-cvar-" .. name)
        return
    end
    if SetCVar then pcall(SetCVar, name, value and "1" or "0") end
end

-------------------------------------------------------------------------------
-- Skin (outside instances)
-------------------------------------------------------------------------------
local skins = U.WeakTable()   -- bubble holder -> { frame, faded = { region = alpha } }

local function InInstance()
    local inside = IsInInstance()
    if issecretvalue(inside) then return true end
    return inside and true or false
end

local function Holder(bubble)
    if not Usable(bubble) then return nil end
    local ok, child = pcall(bubble.GetChildren, bubble)
    if ok and Usable(child) then return child end
    return nil
end

-- the bubble's text (a font string region of the holder)
local function TextOf(holder)
    if Usable(holder.String) then return holder.String end
    for i = 1, select("#", holder:GetRegions()) do
        local r = select(i, holder:GetRegions())
        if r and r.GetObjectType and r:GetObjectType() == "FontString" then return r end
    end
    return nil
end

local function BorderColor(d)
    if d.border == "none" then return nil end
    if d.border == "custom" then
        local c = d.borderColor or {}
        return c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 1
    end
    local r, g, b = US.ColorMode(d.border, nil)
    return r, g, b, 1
end

local function Style(holder)
    local s = skins[holder]
    local d = DB()
    if not s then
        local ok, f = pcall(CreateFrame, "Frame", nil, holder)
        if not ok or not f then return end
        US.own[f] = true
        f:SetAllPoints(holder)
        f:SetFrameLevel(math.max(0, (holder:GetFrameLevel() or 1) - 1))
        f.bg = US.NewTex(f, "BACKGROUND", -7)
        f.bg:SetAllPoints()
        f.border = {}
        for _, k in ipairs({ "t", "b", "l", "r" }) do f.border[k] = US.NewTex(f, "BORDER", 7) end
        s = { frame = f, faded = {} }
        skins[holder] = s
    end
    -- Blizzard's bubble art (every texture of the holder; the text is a font string)
    for i = 1, select("#", holder:GetRegions()) do
        local r = select(i, holder:GetRegions())
        if r and r.GetObjectType and r:GetObjectType() == "Texture" and not US.own[r] then
            if s.faded[r] == nil then
                local a = r:GetAlpha()
                s.faded[r] = (type(a) == "number" and not issecretvalue(a)) and a or 1
            end
            r:SetAlpha(0)
        end
    end
    local tail = holder.Tail
    if Usable(tail) then
        if s.faded[tail] == nil then s.faded[tail] = 1 end
        tail:SetAlpha(d.hideTail and 0 or 1)
    end
    local f = s.frame
    -- compact box: hug the text (padding in UI units) instead of Blizzard's
    -- roomy bubble size; falls back to the full bubble when the text can't
    -- be measured (secret / not laid out yet)
    f:ClearAllPoints()
    local fs = TextOf(holder)
    local pad = math.max(0, math.min(30, tonumber(d.padding) or 5))
    local w, h
    if fs and d.compact ~= false then
        local okw, sw = pcall(fs.GetStringWidth, fs)
        local okh, sh = pcall(fs.GetStringHeight, fs)
        local okW, fw = pcall(fs.GetWidth, fs)
        if okw and okh and type(sw) == "number" and type(sh) == "number" and not issecretvalue(sw) and not issecretvalue(sh)
            and sw > 0 and sh > 0 then
            -- wrapped text: the string is as wide as its box
            if okW and type(fw) == "number" and not issecretvalue(fw) and fw > 0 and sw > fw then sw = fw end
            w, h = sw + pad * 2, sh + pad * 2
        end
    end
    if w then
        f:SetPoint("CENTER", fs, "CENTER", 0, 0)
        f:SetSize(w, h)
    else
        f:SetAllPoints(holder)
    end
    -- the tail follows the compact box
    if Usable(tail) and not d.hideTail and w then
        if not s.tailPoints then
            local pts = {}
            for i = 1, (tail.GetNumPoints and tail:GetNumPoints() or 0) do pts[i] = { tail:GetPoint(i) } end
            s.tailPoints = pts
        end
        pcall(tail.ClearAllPoints, tail)
        pcall(tail.SetPoint, tail, "TOP", f, "BOTTOM", 0, 1)
    end
    local c = d.bgColor or {}
    f.bg:SetVertexColor(c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 0.75)
    local px = GUI:Pixel(f)
    local B4 = f.border
    B4.t:ClearAllPoints(); B4.t:SetPoint("TOPLEFT"); B4.t:SetPoint("TOPRIGHT"); B4.t:SetHeight(px)
    B4.b:ClearAllPoints(); B4.b:SetPoint("BOTTOMLEFT"); B4.b:SetPoint("BOTTOMRIGHT"); B4.b:SetHeight(px)
    B4.l:ClearAllPoints(); B4.l:SetPoint("TOPLEFT", 0, -px); B4.l:SetPoint("BOTTOMLEFT", 0, px); B4.l:SetWidth(px)
    B4.r:ClearAllPoints(); B4.r:SetPoint("TOPRIGHT", 0, -px); B4.r:SetPoint("BOTTOMRIGHT", 0, px); B4.r:SetWidth(px)
    local br, bg, bb, ba = BorderColor(d)
    for _, tx in pairs(B4) do
        if br then tx:SetVertexColor(br, bg, bb, ba); tx:Show() else tx:Hide() end
    end
    f:Show()
end

local function Unstyle(holder)
    local s = skins[holder]
    if not s then return end
    if Usable(holder) then
        for r, a in pairs(s.faded) do pcall(r.SetAlpha, r, a) end
        local tail = holder.Tail
        if s.tailPoints and Usable(tail) then
            pcall(tail.ClearAllPoints, tail)
            for _, p in ipairs(s.tailPoints) do pcall(tail.SetPoint, tail, unpack(p)) end
        end
    end
    s.tailPoints = nil
    wipe(s.faded)
    -- in instances the bubble (and with it our child frame) can be forbidden
    if Usable(s.frame) then s.frame:Hide() end
end

local function Wanted()
    return US:IsEnabled() and DB().skin and not InInstance()
end

function B:Pass()
    if not Wanted() then return end
    local get = C_ChatBubbles and C_ChatBubbles.GetAllChatBubbles
    if not get then return end
    local ok, list = pcall(get)
    if not ok or type(list) ~= "table" then return end
    for _, bubble in pairs(list) do
        local holder = Holder(bubble)
        if holder then pcall(Style, holder) end
    end
end

local pending = false
local function Schedule()
    if pending or not Wanted() then return end
    pending = true
    C_Timer.After(0, function()
        pending = false
        B:Pass()
        C_Timer.After(0.1, function() B:Pass() end)
    end)
end

local EVENTS = { "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_MONSTER_SAY",
                 "CHAT_MSG_MONSTER_YELL", "CHAT_MSG_MONSTER_PARTY" }

local evFrame
function B:UpdateEvents()
    if not evFrame then
        evFrame = CreateFrame("Frame")
        evFrame:SetScript("OnEvent", function(_, event)
            if event == "PLAYER_ENTERING_WORLD" then
                if InInstance() then B:UnstyleAll() end
                return
            end
            Schedule()
        end)
    end
    evFrame:UnregisterAllEvents()
    if US:IsEnabled() and DB().skin then
        for _, ev in ipairs(EVENTS) do pcall(evFrame.RegisterEvent, evFrame, ev) end
        evFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    end
end

function B:UnstyleAll()
    for holder in pairs(skins) do Unstyle(holder) end
end

-------------------------------------------------------------------------------
-- Lifecycle (called by the module)
-------------------------------------------------------------------------------
function B:Apply()
    self:ApplyFont()
    self:UpdateEvents()
    if Wanted() then
        for holder in pairs(skins) do
            if Usable(holder) then pcall(Style, holder) end
        end
        self:Pass()
    else
        self:UnstyleAll()
    end
end

function B:Enable() self:Apply() end

function B:Disable()
    self:ApplyFont()
    if evFrame then evFrame:UnregisterAllEvents() end
    self:UnstyleAll()
end
