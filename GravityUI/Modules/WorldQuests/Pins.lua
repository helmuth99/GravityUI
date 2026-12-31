-------------------------------------------------------------------------------
-- GravityUI - World Quests: map pins
--   * small reward icon (main reward of the quest) on Blizzard's world quest
--     pins of the world map, optionally the amount below the pin
--   * list hover: a soft halo below the quest's pin
--
-- Taint-safe by construction:
--   * the world quest data provider of WorldMapFrame is found by reading
--     WorldMapFrame.dataProviders (no writes); its RefreshAllData gets a
--     hooksecurefunc post-hook (runs after Blizzard built / reused its pins,
--     also on the provider's own 0.5 s refresh while the map is open)
--   * pins are only read (pin.questID, size, frame level); the icon lives in
--     an own frame per pin (child of the pin, no mouse), kept in a weak table
--     - nothing is written onto a pin, nothing of it is replaced or hidden
--   * the halo is one own frame on the map canvas, anchored to the pin
-- A pin taken over by another quest (pool reuse) is repainted by the next
-- refresh; work per refresh is a stamp compare per pin unless something
-- changed. 12.2: pins we may not access (CanBeAccessedInContext) are skipped.
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI:GetModule("WorldQuests")
if not M then return end

local T = GUI.Theme
local Num = M.Num
local pairs, pcall, type = pairs, pcall, type

local PIN_TEMPLATES = { WorldMap_WorldQuestPinTemplate = true, WorldQuestPinTemplate = true }
local overlays = setmetatable({}, { __mode = "k" })      -- pin -> own overlay frame
local hookedProviders = setmetatable({}, { __mode = "k" })
local halo, highlightQuest

local function DB() return M:DB() end

local function Accessible(obj)
    if not GUI.is122 then return true end
    return GUI.Compat.CanAccess(obj)
end

local function Map() return rawget(_G, "WorldMapFrame") end

-------------------------------------------------------------------------------
-- Overlay per pin
-------------------------------------------------------------------------------
local function NewOverlay(pin)
    local o = CreateFrame("Frame", nil, pin)
    o:SetAllPoints(pin)
    o:EnableMouse(false)
    if o.SetMouseClickEnabled then o:SetMouseClickEnabled(false) end
    o.bg = o:CreateTexture(nil, "ARTWORK", nil, 1)
    o.bg:SetTexture(GUI.Media.tex.circle)
    o.bg:SetVertexColor(0, 0, 0, 0.85)
    o.icon = o:CreateTexture(nil, "ARTWORK", nil, 2)
    o.icon:SetPoint("CENTER", o.bg, "CENTER")
    if o.icon.SetMask then
        pcall(o.icon.SetMask, o.icon, "Interface\\CharacterFrame\\TempPortraitAlphaMask")
    end
    o.amount = o:CreateFontString(nil, "OVERLAY")
    o.amount:SetPoint("TOP", o, "BOTTOM", 0, -1)
    overlays[pin] = o
    return o
end

local function PaintOverlay(o, q, force)
    local db = DB()
    local e = M:GetEntry(q)
    local stamp = e and e.stamp or 0
    local scale = db.pinScale or 1
    if not force and o.q == q and o.stamp == stamp and o.scale == scale and o.amt == db.pinAmount then
        o:SetShown(o.vis)
        return
    end
    o.q, o.stamp, o.scale, o.amt = q, stamp, scale, db.pinAmount
    local main = e and e.haveRewards and e.main
    o.vis = (main and main.icon) and true or false
    if not o.vis then
        o:Hide()
        return
    end
    local size = 14 * scale
    o.bg:SetSize(size + 2, size + 2)
    o.bg:ClearAllPoints()
    o.bg:SetPoint("CENTER", o, "BOTTOMRIGHT", -2, 3)
    o.icon:SetSize(size, size)
    o.icon:SetTexture(main.icon)
    if db.pinAmount then
        T:ApplyFont(o.amount, math.max(8, math.floor(10 * scale + 0.5)), "OUTLINE")
        local text = M.AmountText(main)
        o.amount:SetText(text)
        o.amount:SetTextColor(M.RewardColor(main))
        o.amount:SetShown(text ~= "")
    else
        o.amount:Hide()
    end
    o:Show()
end

function M:HideAllPins()
    for _, o in pairs(overlays) do o:Hide() end
    if halo then halo:Hide() end
    highlightQuest = nil
end

-- post-hook of the provider refresh (and own calls after setting changes)
function M:UpdatePins(force)
    local map = Map()
    if not (map and self:IsEnabled() and map:IsShown()) then return end
    local db = DB()
    if not db.pinIcons then
        for _, o in pairs(overlays) do o:Hide() end
    else
        for tpl in pairs(PIN_TEMPLATES) do
            for pin in map:EnumeratePinsByTemplate(tpl) do
                if Accessible(pin) then
                    local q = Num(pin.questID)
                    local o = overlays[pin]
                    if q then
                        o = o or NewOverlay(pin)
                        PaintOverlay(o, q, force)
                    elseif o then
                        o:Hide()
                    end
                end
            end
        end
    end
    if highlightQuest then self:HighlightPin(highlightQuest) end
end

-------------------------------------------------------------------------------
-- Halo below the pin of the hovered list row
-------------------------------------------------------------------------------
local function FindPin(q)
    local own = M.ContinentPin and M:ContinentPin(q)
    if own and own:IsShown() then return own end
    local map = Map()
    if not map then return nil end
    for tpl in pairs(PIN_TEMPLATES) do
        for pin in map:EnumeratePinsByTemplate(tpl) do
            if Accessible(pin) and Num(pin.questID) == q and pin:IsShown() then return pin end
        end
    end
    return nil
end

function M:HighlightPin(q)
    highlightQuest = q
    local pin = q and FindPin(q)
    if not pin then
        if halo then halo:Hide() end
        return
    end
    local canvas = pin:GetParent()
    if not canvas then return end
    if not halo then
        halo = CreateFrame("Frame", nil, canvas)
        halo:EnableMouse(false)
        halo.tex = halo:CreateTexture(nil, "BACKGROUND")
        halo.tex:SetAllPoints()
        halo.tex:SetTexture(GUI.Media.tex.circle)
        local ag = halo:CreateAnimationGroup()
        ag:SetLooping("BOUNCE")
        local a = ag:CreateAnimation("Alpha")
        a:SetFromAlpha(1)
        a:SetToAlpha(0.35)
        a:SetDuration(0.6)
        halo.anim = ag
    end
    if halo:GetParent() ~= canvas then halo:SetParent(canvas) end
    local size = (pin:GetWidth() or 24) * (pin:GetScale() or 1) * 1.9
    halo:SetSize(size, size)
    halo:ClearAllPoints()
    halo:SetPoint("CENTER", pin, "CENTER")
    halo:SetFrameStrata(pin:GetFrameStrata())
    halo:SetFrameLevel(math.max(1, (pin:GetFrameLevel() or 2) - 1))
    local r, g, b = T:Accent()
    halo.tex:SetVertexColor(r, g, b, 0.55)
    halo:Show()
    if not halo.anim:IsPlaying() then halo.anim:Play() end
end

-------------------------------------------------------------------------------
-- Hook the world quest data provider(s) of the world map (once)
-------------------------------------------------------------------------------
function M:HookPins(map)
    local providers = map and map.dataProviders
    if type(providers) ~= "table" then return end
    for provider in pairs(providers) do
        if type(provider) == "table" and not hookedProviders[provider]
            and type(provider.GetPinTemplate) == "function" and type(provider.RefreshAllData) == "function" then
            local ok, tpl = pcall(provider.GetPinTemplate, provider)
            if ok and PIN_TEMPLATES[tpl] then
                hookedProviders[provider] = true
                hooksecurefunc(provider, "RefreshAllData", function()
                    if M:IsEnabled() then M:UpdatePins() end
                end)
            end
        end
    end
end
