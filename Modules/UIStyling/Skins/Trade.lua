-------------------------------------------------------------------------------
-- GravityUI v2 - UI Styling: Trade skin
-- TradeFrame: player / recipient item cards (6 + "will not be traded"
-- enchant slot), item buttons with quality border, money input and display,
-- insets, Trade / Cancel and the accept highlight of both sides.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local Usable = US.Usable

local pcall, ipairs = pcall, ipairs

local function G(name) return rawget(_G, name) end

local CARD_INSET = { -3, -3, 0, 0 }      -- trade slot: 37 px icon + name (153 x 37)
local SLOTS = 7

local function IsFontString(r)
    local ok, kind = pcall(r.GetObjectType, r)
    return ok and kind == "FontString"
end

local function TextRegions(skin, frame)
    if not Usable(frame) then return end
    local regions = { frame:GetRegions() }
    for _, r in ipairs(regions) do
        if IsFontString(r) then skin:Text(r) end
    end
end

local function Inset(skin, frame)
    if not Usable(frame) then return end
    skin:FadeNineSlice(frame)
    if frame.Bg then skin:Fade(frame.Bg) end
    skin:FadeRegions(frame)
    skin:Box(frame, { kind = "inset" })
end

local function Card(skin, item)
    if not Usable(item) then return end
    skin:FadeRegions(item)                          -- slot, name frame, enchant slot art
    skin:Box(item, { kind = "panel", inset = CARD_INSET })
    local name = item:GetName()
    local btn = name and G(name .. "ItemButton")
    if Usable(btn) then skin:ItemButton(btn) end
    local label = name and G(name .. "Name")
    if label then skin:Text(label) end
end

-- accepted side: green frame + faint green fill (Blizzard shows / hides the frames)
local function Highlight(skin, frame, db)
    if not Usable(frame) or not db.acceptGlow then return end    -- off: Blizzard's glow stays
    skin:FadeRegions(frame)
    local box = skin:Box(frame, { kind = "control", inset = { -2, 2, -2, 2 } })
    if box then
        local r, g, b = 0.25, 0.85, 0.35
        skin:BoxBorder(frame, r, g, b, 1)
        box.bg:SetVertexColor(r, g, b, 0.10)
    end
end

local function Window(skin, frame)
    skin:StripFrame(frame, { regions = true })     -- recipient side border / corner / tint
    skin:Box(frame, { kind = "window" })
    local tc = frame.TitleContainer
    local title = (tc and tc.TitleText) or frame.TitleText
    if title then skin:Title(title) end
    local close = frame.CloseButton or G("TradeFrameCloseButton")
    if close then skin:CloseButton(close) end
    -- recipient portrait (second portrait on the right half)
    local ov = frame.RecipientOverlay
    if Usable(ov) then skin:FadeRegions(ov) end
end

local function Apply(skin)
    local tf = G("TradeFrame")
    if not Usable(tf) then return end
    local db = skin:DB()
    skin:Safe(Window, skin, tf)

    for _, n in ipairs({ "TradeFramePlayerNameText", "TradeFrameRecipientNameText", "TradeFramePlayerEnchantText",
                         "TradeFrameRecipientEnchantText" }) do
        local fs = G(n)
        if fs then skin:Text(fs) end
    end

    for i = 1, SLOTS do
        skin:Safe(Card, skin, G("TradePlayerItem" .. i))
        skin:Safe(Card, skin, G("TradeRecipientItem" .. i))
    end

    for _, n in ipairs({ "TradePlayerItemsInset", "TradePlayerEnchantInset", "TradeRecipientItemsInset",
                         "TradeRecipientEnchantInset", "TradePlayerInputMoneyInset", "TradeRecipientMoneyInset" }) do
        skin:Safe(Inset, skin, G(n))
    end
    local moneyBg = G("TradeRecipientMoneyBg")
    if Usable(moneyBg) then skin:FadeRegions(moneyBg) end

    local money = G("TradePlayerInputMoneyFrame")
    for _, k in ipairs({ "Gold", "Silver", "Copper" }) do
        local eb = (money and money[k:lower()]) or G("TradePlayerInputMoneyFrame" .. k)
        if Usable(eb) then skin:EditBox(eb) end
    end

    for _, n in ipairs({ "TradeHighlightPlayer", "TradeHighlightRecipient", "TradeHighlightPlayerEnchant",
                         "TradeHighlightRecipientEnchant" }) do
        skin:Safe(Highlight, skin, G(n), db)
    end

    for _, n in ipairs({ "TradeFrameTradeButton", "TradeFrameCancelButton" }) do
        local b = G(n)
        if Usable(b) then skin:Button(b) end
    end
    TextRegions(skin, G("TradeRecipientMoneyFrame"))
end

US:RegisterSkin({
    key = "trade", label = "Trade", order = 44,
    desc = "Trade window: item slots of both sides, gold, accept highlight.",
    group = "windows",
    default = "gravity",
    defaults = {
        acceptGlow = true,        -- green frame around a side that accepted
    },
    apply = Apply,
    options = function(L, ref, H, skin)
        -- the highlight boxes only exist while the option is on: skin again from scratch
        local function Reskin()
            if skin:IsActive() then
                skin:RestoreTracked()
                US:Call(skin, "apply")
            else
                H.Refresh()
            end
        end
        local S = L:Section("Trade")
        S:Toggle("Accept highlight", H.Get(ref, "acceptGlow"), H.Set(ref, "acceptGlow", Reskin),
            "Green frame around the side that has accepted the trade. Off: Blizzard's own glow.")
    end,
    note = "The recipient's portrait is hidden like the player's.",
})
