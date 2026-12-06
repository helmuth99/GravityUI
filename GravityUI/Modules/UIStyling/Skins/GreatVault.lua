-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Great Vault (Blizzard_WeeklyRewards)
-- Window box, header, close / select buttons, category rows (raid, dungeons,
-- world / PvP) and the reward slots: flat panels, cropped item icons with a
-- pixel border. Progress orbs, lock icons, glows and the selection
-- highlight stay Blizzard's (they carry the state). Every Blizzard key is
-- optional; nothing is written onto Blizzard frames.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local type, ipairs = type, ipairs
local Usable = US.Usable

local function FadeKeys(skin, frame, keys)
    if not Usable(frame) then return end
    for _, k in ipairs(keys) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha then skin:Fade(r) end
    end
end

local function TextIf(skin, fs, opts)
    if fs then skin:Text(fs, opts) end
end

local CATEGORIES = { "RaidFrame", "MythicFrame", "PVPFrame", "WorldFrame" }
local ACTIVITY_TEXTS = { "Progress", "Threshold", "Name", "Title" }

local function Activity(skin, a)
    if not Usable(a) then return end
    FadeKeys(skin, a, { "Background", "Border" })
    skin:Box(a, { kind = "panel", inset = { 2, 2, 2, 2 } })
    for _, k in ipairs(ACTIVITY_TEXTS) do TextIf(skin, a[k]) end
    local item = a.ItemFrame
    if Usable(item) then
        if item.Icon then skin:Icon(item.Icon, { parent = item }) end
        FadeKeys(skin, item, { "Border", "IconBorder" })
        TextIf(skin, item.Name)
        TextIf(skin, item.Count, { outline = "OUTLINE" })
    end
    local unsel = a.UnselectedFrame
    if Usable(unsel) then TextIf(skin, unsel.Text) end
end

local function Activities(skin, f)
    if type(f.Activities) ~= "table" then return end
    for _, a in ipairs(f.Activities) do Activity(skin, a) end
end

local function Apply(skin)
    local f = WeeklyRewardsFrame
    if not Usable(f) then return end
    skin:StripFrame(f)
    skin:FadeRegions(f, { layers = { BACKGROUND = true, BORDER = true } })
    FadeKeys(skin, f, { "Background", "BorderContainer", "BorderShadow" })
    skin:Box(f, { kind = "window", title = false })
    if Usable(f.CloseButton) then skin:CloseButton(f.CloseButton) end
    if Usable(f.SelectRewardButton) then skin:Button(f.SelectRewardButton) end
    local header = f.HeaderFrame
    if Usable(header) then
        FadeKeys(skin, header, { "Left", "Right", "Middle", "Background" })
        TextIf(skin, header.Text)
    end
    for _, k in ipairs(CATEGORIES) do
        local c = f[k]
        if Usable(c) then
            FadeKeys(skin, c, { "Background", "Border" })
            TextIf(skin, c.Name)
        end
    end
    Activities(skin, f)
    local cf = f.ConcessionFrame
    if Usable(cf) then
        TextIf(skin, cf.RewardsFrame and cf.RewardsFrame.Text)
    end
    -- current layout: ConcessionsFrame with HeaderText and Rewards.ConcessionFrame1/2
    local cs = f.ConcessionsFrame
    if Usable(cs) then
        TextIf(skin, cs.HeaderText)
        local rw = cs.Rewards
        if Usable(rw) then
            for i = 1, 2 do
                local c = rw["ConcessionFrame" .. i]
                if Usable(c) then
                    TextIf(skin, c.Label)
                    TextIf(skin, c.Text)
                end
            end
        end
    end
    -- slots are refreshed (and items set) on every show / selection change
    local function Again(self) Activities(skin, self) end
    if type(f.Refresh) == "function" then skin:SecureHook(f, "Refresh", Again, "gv-refresh") end
    if type(f.UpdateSelection) == "function" then skin:SecureHook(f, "UpdateSelection", Again, "gv-select") end
    skin:HookScript(f, "OnShow", Again, "gv-show")
end

US:RegisterSkin({
    key = "greatvault", label = "Great Vault", order = 56,
    retailOnly = true,   -- not on WoW Forever (own window layout / no such content)
    desc = "Weekly rewards window: flat reward slots with cropped item icons.",
    addon = "Blizzard_WeeklyRewards",
    default = "gravity",
    apply = Apply,
    note = "Progress orbs, lock icons, glows and the selection highlight keep Blizzard's art.",
})
