-------------------------------------------------------------------------------
-- GravityUI - Forever: Quest Rewards
-- Marks the quest reward choice with the highest vendor value (sell price x
-- count) with a small gold coin - in the quest window when you turn a quest
-- in, optionally also in the quest log / map details. Optional: the value
-- next to the coin.
--
-- Hooks QuestInfo_Display (+ QuestInfo_ShowRewards where the client has it)
-- with hooksecurefunc; the markers are own frames kept in a weak table (no
-- field is written on Blizzard's buttons). Items the client has not cached
-- yet are loaded (Item:ContinueOnItemLoad, else GET_ITEM_INFO_RECEIVED) and
-- the mark follows once they are in.
-------------------------------------------------------------------------------
local _, GUI = ...
if not GUI.isForever then return end
local FV = GUI:GetModule("Forever")
if not FV then return end

local Plain = FV.Plain
local pcall, pairs, ipairs, type, select, tonumber, wipe, floor = pcall, pairs, ipairs, type, select, tonumber, wipe, math.floor

local COIN = "Interface\\MoneyFrame\\UI-GoldIcon"

local QR = FV:RegisterFeature({
    key = "questRewards",
    label = "Quest Rewards",
    order = 60,
    desc = "Marks the quest reward with the highest vendor value in the quest window.",
    keywords = "quest reward choice best value sell price vendor gold coin",
    defaults = {
        enabled = false,
        questLog = true,        -- also in the quest log / map details
        showValue = true,       -- money text next to the coin
        size = 16,
    },
    available = function()
        if not hooksecurefunc then return false end
        local CI = rawget(_G, "C_Item")
        if not ((CI and CI.GetItemInfo) or rawget(_G, "GetItemInfo")) then
            return false, "The item API is not available in this client"
        end
        return true
    end,
})

-------------------------------------------------------------------------------
-- Values
-------------------------------------------------------------------------------
local function Pass(ok, ...)
    if ok then return ... end
end

local function Call(fn, ...)
    if not fn then return end
    return Pass(pcall(fn, ...))
end

local function SellPrice(item)
    local CI = rawget(_G, "C_Item")
    local fn = (CI and CI.GetItemInfo) or rawget(_G, "GetItemInfo")
    local price = select(11, Call(fn, item))
    if Plain(price) and type(price) == "number" then return price end
    return nil
end

-- link (or item ID) and count of choice i
local function Choice(i, fromLog)
    local link, count, itemID
    if fromLog then
        link = Call(rawget(_G, "GetQuestLogItemLink"), "choice", i)
        local _, _, n, _, _, id = Call(rawget(_G, "GetQuestLogChoiceInfo"), i)
        count, itemID = n, id
    else
        link = Call(rawget(_G, "GetQuestItemLink"), "choice", i)
        local _, _, n, _, _, id = Call(rawget(_G, "GetQuestItemInfo"), "choice", i)
        count, itemID = n, id
    end
    if not (Plain(link) and type(link) == "string") then link = nil end
    if not (Plain(itemID) and type(itemID) == "number") then itemID = nil end
    if not (Plain(count) and type(count) == "number" and count > 0) then count = 1 end
    return link or itemID, count
end

local function Money(copper)
    local CI = rawget(_G, "C_CurrencyInfo")
    local s = Call(CI and CI.GetCoinTextureString, copper)
    if s == nil then s = Call(rawget(_G, "GetCoinTextureString"), copper) end
    if type(s) == "string" then return s end
    local g, sv, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
    if g > 0 then return ("%dg %ds %dc"):format(g, sv, c) end
    if sv > 0 then return ("%ds %dc"):format(sv, c) end
    return ("%dc"):format(c)
end

-------------------------------------------------------------------------------
-- Item loading (once per item; the mark follows when it is in)
-------------------------------------------------------------------------------
local loading = {}

local function Loaded()
    if QR.running then QR:Update() end
end

local function Load(item)
    if loading[item] then return end
    loading[item] = true
    local mixin = rawget(_G, "Item")
    local obj
    if mixin then
        if type(item) == "number" and mixin.CreateFromItemID then
            obj = Call(mixin.CreateFromItemID, mixin, item)
        elseif type(item) == "string" and mixin.CreateFromItemLink then
            obj = Call(mixin.CreateFromItemLink, mixin, item)
        end
    end
    if obj and obj.ContinueOnItemLoad then
        pcall(obj.ContinueOnItemLoad, obj, function()
            loading[item] = nil
            Loaded()
        end)
    else
        GUI:RegisterEvent("GET_ITEM_INFO_RECEIVED", QR, function()
            GUI:UnregisterEvent("GET_ITEM_INFO_RECEIVED", QR)
            wipe(loading)
            Loaded()
        end)
    end
end

-------------------------------------------------------------------------------
-- Markers (own frames, button -> marker in a weak table)
-------------------------------------------------------------------------------
local markers = setmetatable({}, { __mode = "k" })

local function Marker(button)
    local m = markers[button]
    if m then return m end
    m = CreateFrame("Frame", nil, button)
    m.coin = m:CreateTexture(nil, "OVERLAY")
    m.coin:SetTexture(COIN)
    m.coin:SetAllPoints()
    m.value = m:CreateFontString(nil, "OVERLAY")
    m.value:SetFontObject("GameFontHighlightSmall")
    m:Hide()
    markers[button] = m
    return m
end

local function HideAll()
    for _, m in pairs(markers) do m:Hide() end
end

local function ShowMarker(button, value)
    local db = QR:DB()
    local m = Marker(button)
    local size = math.max(8, tonumber(db.size) or 16)
    m:SetSize(size, size)
    m:SetFrameLevel(button:GetFrameLevel() + 5)
    m:ClearAllPoints()
    local icon = button.Icon or button.icon
    if icon then
        m:SetPoint("CENTER", icon, "TOPLEFT", 2, -2)
    else
        m:SetPoint("TOPLEFT", button, "TOPLEFT", -2, 2)
    end
    if db.showValue then
        m.value:SetText(Money(value))
        m.value:ClearAllPoints()
        m.value:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -4, 3)
        m.value:Show()
    else
        m.value:Hide()
    end
    m:Show()
end

-------------------------------------------------------------------------------
-- Update (after every QuestInfo_Display)
-------------------------------------------------------------------------------
local function RewardsFrame()
    local info = rawget(_G, "QuestInfoFrame")
    local rewards = info and info.rewardsFrame
    if not rewards then rewards = rawget(_G, "QuestInfoRewardsFrame") end
    return rewards, info and info.questLog and true or false
end

function QR:Update()
    HideAll()
    if not self.running then return end
    local rewards, fromLog = RewardsFrame()
    if not (rewards and rewards.IsVisible and rewards:IsVisible()) then return end
    if fromLog and not self:DB().questLog then return end
    local buttons = rewards.RewardButtons
    if type(buttons) ~= "table" then return end
    local best, bestValue, choices = nil, 0, 0
    for _, button in ipairs(buttons) do
        if button:IsShown() and button.type == "choice" and (button.objectType == nil or button.objectType == "item") then
            choices = choices + 1
            local item, count = Choice(button:GetID(), fromLog)
            if item then
                local price = SellPrice(item)
                if price == nil then
                    Load(item)
                elseif price * count > bestValue then
                    best, bestValue = button, price * count
                end
            end
        end
    end
    -- only a real choice is marked
    if best and choices > 1 then ShowMarker(best, bestValue) end
end

-------------------------------------------------------------------------------
-- Feature lifecycle
-------------------------------------------------------------------------------
local hooked = false
local function OnDisplay() if QR.running then QR:Update() end end

local function Hook()
    if hooked then return true end
    if not rawget(_G, "QuestInfo_Display") then return false end
    hooked = true
    hooksecurefunc("QuestInfo_Display", OnDisplay)
    if rawget(_G, "QuestInfo_ShowRewards") then hooksecurefunc("QuestInfo_ShowRewards", OnDisplay) end
    return true
end

function QR:Start()
    if not Hook() then
        -- the quest info code loads with a Blizzard addon: hook once it is in
        GUI:RegisterEvent("ADDON_LOADED", self, function()
            if Hook() then
                GUI:UnregisterEvent("ADDON_LOADED", QR)
                QR:Update()
            end
        end)
    end
end

function QR:Stop()
    wipe(loading)
    HideAll()
end

function QR:Apply()
    self:Update()
end

-------------------------------------------------------------------------------
-- Options (page tab)
-------------------------------------------------------------------------------
function QR:Sections(L, O)
    local r = O.Ref(self)
    local W = GUI.Widgets
    local S = L:Section("Quest Rewards")
    O.Note(S, "When a quest lets you choose a reward, the one with the highest vendor value (sell price x count) "
        .. "gets a small gold coin.")
    S:Toggle("Enable Quest Rewards", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    local function on() return r().enabled end

    S = L:Section("Marker")
    S:DependAll(on,
        S:Toggle("Quest log and map too", O.Get(r, "questLog"), O.Set(self, r, "questLog"),
            "Also marks the reward in the quest details of the quest log and the map."),
        S:Toggle("Show value", O.Get(r, "showValue"), O.Set(self, r, "showValue"),
            "The total vendor value next to the marked reward."),
        S:Slider("Coin size", 10, 32, 1, O.Get(r, "size"), O.Set(self, r, "size"), nil, W.PX))
end
