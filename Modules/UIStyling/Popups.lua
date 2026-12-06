-------------------------------------------------------------------------------
-- GravityUI - UI Styling: popups
-- Blizzard's static popups (StaticPopup1-4: group invites, duels,
-- resurrection, confirmations, ...): flat dialog box, flat buttons, flat
-- edit box / dropdown / money input, theme font, optional fade-in and a
-- pulsing glow on "Accept" of resurrection offers.
--
-- Taint notes: every popup is a Blizzard frame whose buttons run protected
-- actions from Blizzard's own OnClick. Only regions are faded / added and
-- font objects swapped; no script, field or anchor of the popup is changed.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local pcall, type = pcall, type
local issecretvalue = issecretvalue or function() return false end

local Usable = US.Usable
local skin

local RES = { RESURRECT = true, RESURRECT_NO_SICKNESS = true, RESURRECT_NO_TIMER = true }

local function Popups()
    local out = {}
    local n = tonumber(rawget(_G, "STATICPOPUP_NUMDIALOGS")) or 4
    for i = 1, math.max(4, n) do
        local p = _G["StaticPopup" .. i]
        if Usable(p) then out[#out + 1] = p end
    end
    return out
end

local function Buttons(p)
    local list = {}
    local bc = p.ButtonContainer
    for i = 1, 4 do
        local b = (bc and bc["Button" .. i]) or _G[(p:GetName() or "") .. "Button" .. i]
        if Usable(b) then list[#list + 1] = b end
    end
    local extra = p.ExtraButton or _G[(p:GetName() or "") .. "ExtraButton"]
    if Usable(extra) then list[#list + 1] = extra end
    return list
end

-------------------------------------------------------------------------------
-- Fade-in (own driver, only while a popup animates)
-------------------------------------------------------------------------------
local fading = U.WeakTable()
local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self)
    local now, any = GetTime(), false
    for p, start in pairs(fading) do
        local prog = (now - start) / 0.18
        if prog >= 1 or not p:IsShown() then
            p:SetAlpha(1)
            fading[p] = nil
        else
            p:SetAlpha(prog)
            any = true
        end
    end
    if not any then self:Hide() end
end)

local function FadeIn(p)
    if skin:DB().animation ~= "fade" then return end
    local ok, a = pcall(p.GetAlpha, p)
    if not ok or issecretvalue(a) then return end
    fading[p] = GetTime()
    p:SetAlpha(0)
    driver:Show()
end

-------------------------------------------------------------------------------
-- Resurrection glow on the accept button
-------------------------------------------------------------------------------
local glows = U.WeakTable()   -- button -> glow frame

local function Glow(btn, on)
    local g = glows[btn]
    if not on then
        if g then g.anim:Stop(); g:Hide() end
        return
    end
    if not g then
        g = CreateFrame("Frame", nil, btn)
        US.own[g] = true
        g:SetPoint("TOPLEFT", -3, 3)
        g:SetPoint("BOTTOMRIGHT", 3, -3)
        g:SetFrameLevel(btn:GetFrameLevel() + 2)
        g.tex = {}
        for _, k in ipairs({ "t", "b", "l", "r" }) do g.tex[k] = US.NewTex(g, "OVERLAY", 7) end
        g.tex.t:SetPoint("TOPLEFT"); g.tex.t:SetPoint("TOPRIGHT"); g.tex.t:SetHeight(2)
        g.tex.b:SetPoint("BOTTOMLEFT"); g.tex.b:SetPoint("BOTTOMRIGHT"); g.tex.b:SetHeight(2)
        g.tex.l:SetPoint("TOPLEFT"); g.tex.l:SetPoint("BOTTOMLEFT"); g.tex.l:SetWidth(2)
        g.tex.r:SetPoint("TOPRIGHT"); g.tex.r:SetPoint("BOTTOMRIGHT"); g.tex.r:SetWidth(2)
        local ag = g:CreateAnimationGroup()
        ag:SetLooping("BOUNCE")
        local a = ag:CreateAnimation("Alpha")
        a:SetFromAlpha(1); a:SetToAlpha(0.15); a:SetDuration(0.7); a:SetSmoothing("IN_OUT")
        g.anim = ag
        glows[btn] = g
    end
    local r, gg, b = T:Accent()
    for _, tx in pairs(g.tex) do tx:SetVertexColor(r, gg, b, 1) end
    g:Show()
    g.anim:Play()
end

-------------------------------------------------------------------------------
-- Popup skin
-------------------------------------------------------------------------------
local stateHooked = U.WeakTable()

local function ButtonState(btn)
    local box = skin:GetBox(btn)
    if not box then return end
    local enabled = btn:IsEnabled()
    local r, g, b = T:Color("panelLight")
    box.bg:SetVertexColor(r, g, b, enabled and 0.95 or 0.45)
end

local function SkinPopup(p)
    if not (skin and skin:IsActive()) or not Usable(p) then return end
    if p.BG then
        skin:Fade(p.BG)
        if p.BG.Top then skin:Fade(p.BG.Top) end
        if p.BG.Bottom then skin:Fade(p.BG.Bottom) end
    end
    skin:FadeNineSlice(p)
    if p.Border then skin:Fade(p.Border) end
    skin:Box(p, { kind = "window", title = false })
    for _, key in ipairs({ "Text", "SubText", "ConfirmText" }) do
        if p[key] then skin:Title(p[key]) end
    end
    for _, btn in ipairs(Buttons(p)) do
        skin:Button(btn)
        if btn.Flash then skin:KeepFaded(btn.Flash) end
        if not stateHooked[btn] then
            stateHooked[btn] = true
            btn:HookScript("OnEnable", function(b) if skin:IsActive() then ButtonState(b) end end)
            btn:HookScript("OnDisable", function(b) if skin:IsActive() then ButtonState(b) end end)
        end
        ButtonState(btn)
    end
    if p.CloseButton then skin:CloseButton(p.CloseButton) end
    if p.EditBox then skin:EditBox(p.EditBox, { inset = { -2, 0, -2, 0 } }) end
    if p.Dropdown then skin:Dropdown(p.Dropdown) end
    local mi = p.MoneyInputFrame
    if Usable(mi) then
        for _, k in ipairs({ "gold", "silver", "copper" }) do
            if mi[k] then skin:EditBox(mi[k], { inset = { -2, 0, -12, 0 } }) end
        end
    end
    local itf = p.ItemFrame
    if Usable(itf) then
        if itf.NameFrame then skin:Fade(itf.NameFrame) end
        if itf.Item then skin:ItemButton(itf.Item) end
    end
    -- resurrection offer: glow on accept
    local b1 = Buttons(p)[1]
    if b1 then
        local which = p.which
        local res = type(which) == "string" and not issecretvalue(which) and RES[which]
        Glow(b1, res and skin:DB().resGlow and true or false)
    end
end

local function OnPopupShow(p)
    SkinPopup(p)
    FadeIn(p)
end

local function OnPopupHide(p)
    local b1 = Buttons(p)[1]
    if b1 then Glow(b1, false) end
end

-------------------------------------------------------------------------------
-- Registration
-------------------------------------------------------------------------------
local ANIM = { { value = "fade", text = "Fade in" }, { value = "none", text = "None" } }

skin = US:RegisterSkin({
    key = "popups", label = "Popups", order = 20, group = "menus",
    desc = "Static popups: group invites, duels, resurrection, trades and confirmations.",
    v1 = "styling.staticPopups.enabled", v1Default = true,
    defaults = { animation = "fade", resGlow = true },
    setup = function(s)
        for _, p in ipairs(Popups()) do
            s:HookScript(p, "OnShow", OnPopupShow)
            p:HookScript("OnHide", OnPopupHide)
        end
    end,
    apply = function()
        for _, p in ipairs(Popups()) do SkinPopup(p) end
    end,
    restore = function()
        for p in pairs(fading) do p:SetAlpha(1) end
        wipe(fading)
        for btn in pairs(glows) do Glow(btn, false) end
    end,
    options = function(L, ref, H)
        local S = L:Section("Popups")
        S:Dropdown("Open animation", ANIM, H.Get(ref, "animation"), H.Set(ref, "animation"))
        S:Toggle("Resurrection glow", H.Get(ref, "resGlow"), H.Set(ref, "resGlow"),
            "Pulsing accent frame around \"Accept\" when someone offers a resurrection.")
    end,
})

-------------------------------------------------------------------------------
-- Queue & invite popups (dungeon / battleground ready, premade invites,
-- sign-up dialog, group invite with roles)
-------------------------------------------------------------------------------
local queue

-- frame name -> button keys / global button suffixes
local QUEUE = {
    { "LFGDungeonReadyDialog", { "enterButton", "leaveButton" }, close = "CloseButton" },
    { "LFGDungeonReadyStatus", {}, close = "CloseButton" },
    { "LFGListInviteDialog", { "AcceptButton", "DeclineButton", "AcknowledgeButton" } },
    { "LFGListApplicationDialog", { "SignUpButton", "CancelButton" } },
    { "LFGInvitePopup", { "AcceptButton", "DeclineButton" } },
    { "PVPReadyDialog", { "enterButton", "leaveButton" }, close = "CloseButton" },
}

local function QueueButton(f, key)
    local b = f[key]
    if not Usable(b) then b = _G[(f:GetName() or "") .. key:gsub("^%l", string.upper)] end
    return Usable(b) and b or nil
end

local function SkinQueue(f, def)
    if not (queue and queue:IsActive()) or not Usable(f) then return end
    if f.Border then queue:Fade(f.Border) end
    queue:FadeNineSlice(f)
    queue:Box(f, { kind = "window", title = false })
    for _, key in ipairs({ "label", "Label", "GroupName", "ActivityName", "Role", "RoleDescription" }) do
        if Usable(f[key]) then queue:Title(f[key]) end
    end
    local txt = _G[(f:GetName() or "") .. "Text"]
    if Usable(txt) then queue:Title(txt) end
    for _, key in ipairs(def[2]) do
        local b = QueueButton(f, key)
        if b then queue:Button(b) end
    end
    if def.close then
        local c = f.closeButton or _G[(f:GetName() or "") .. def.close]
        if Usable(c) then queue:CloseButton(c) end
    end
    local d = f.Description
    if Usable(d) then
        queue:FadeRegions(d)
        queue:Box(d, { kind = "control", inset = { -4, 4, -4, 4 } })
    end
end

queue = US:RegisterSkin({
    key = "queuepopups", label = "Queue & Invite Popups", order = 30, group = "menus",
    desc = "Dungeon / battleground ready checks, premade group invites, sign-up and group invite dialogs.",
    defaults = US.PopupTimer and US.PopupTimer.Defaults({}, true) or nil,
    setup = function(s)
        for _, def in ipairs(QUEUE) do
            local f = _G[def[1]]
            if Usable(f) then s:HookScript(f, "OnShow", function(fr) SkinQueue(fr, def) end) end
        end
    end,
    apply = function()
        for _, def in ipairs(QUEUE) do
            local f = _G[def[1]]
            if Usable(f) then SkinQueue(f, def) end
        end
        if US.PopupTimer then US.PopupTimer.Refresh("lfg") end
    end,
    restore = function()
        if US.PopupTimer then US.PopupTimer.Off("lfg") end
    end,
    options = function(L, ref, H)
        if US.PopupTimer then
            US.PopupTimer.Options(L, ref, H, {
                bigwigs = true,
                tip = "Remaining time of the dungeon ready popup (\"A group has been formed\") as a flat bar below it.",
            })
        end
    end,
})

if US.PopupTimer then
    US.PopupTimer.Register("lfg", {
        skin = queue,
        parent = function() return _G.LFGDungeonReadyPopup end,
    })
end
