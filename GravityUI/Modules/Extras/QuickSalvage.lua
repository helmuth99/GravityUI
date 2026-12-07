-------------------------------------------------------------------------------
-- GravityUI - Extras: Quick Salvage
-- Hold the modifier (Alt / Alt + Ctrl / Alt + Shift) and hover an item in
-- your bags: a secure click overlay with a colored glow appears on the slot,
-- a left click then
--   * disenchants it      (purple)  uncommon - epic weapons / armor / profession gear
--   * mills it            (green)   Inscription salvage recipes
--   * prospects it        (orange)  Jewelcrafting salvage recipes
--   * salvages it         (cyan)    every other learned salvage recipe
-- Salvage / milling / prospecting recipes are read when a profession window
-- of the character is opened and cached per character (char.quickSalvage).
--
-- Bag addons: the hovered slot is found through the item tooltip's owner
-- (and the mouse focus when the modifier is pressed later): the GravityUI
-- Bags module (its widget map), every button with GetBagID / GetID
-- (Blizzard's ContainerFrameItemButtonTemplate, used by Blizzard's bags,
-- our Bags module and bag addons like Baganator) and, as a last resort, the
-- parent's ID - always checked against the item in that bag slot.
--
-- Secure execution: one SecureActionButton (type spell + target-bag /
-- target-slot for Disenchant, type macro with C_TradeSkillUI.CraftSalvage
-- for recipes), only clickable with the modifier (modifier-prefixed
-- attributes). It is placed by absolute coordinates (never anchored to a
-- bag button, so no bag frame becomes protected) and only out of combat;
-- it hides itself securely when the mouse leaves (_onleave), on bag
-- updates, when the modifier is released and when combat starts.
-------------------------------------------------------------------------------
local _, GUI = ...
local EX = GUI:GetModule("Extras")
if not EX then return end

local issecretvalue = issecretvalue or function() return false end
local pcall, type, tonumber, pairs, ipairs = pcall, type, tonumber, pairs, ipairs

local SPELL_DISENCHANT = 13262
local CACHE_VERSION = 1
local SKILL_INSCRIPTION, SKILL_JEWELCRAFTING = 773, 755
local MAX_BAG = NUM_TOTAL_EQUIPPED_BAG_SLOTS or 5      -- backpack 0 .. reagent bag
local MODIFIER_PREFIX = { ALT = "alt-", ALTCTRL = "alt-ctrl-", ALTSHIFT = "alt-shift-" }
local MACRO_SALVAGE = "/run C_TradeSkillUI.CraftSalvage(%d, 1, ItemLocation:CreateFromBagAndSlot(%d, %d))"
local GLOW_ATLAS = "UI-HUD-ActionBar-Proc-Loop-Flipbook"   -- Blizzard atlas
local REBUILD_DELAY = 0.5

local COLORS = {
    disenchant  = { 0.7, 0.3, 0.9 },
    milling     = { 0.3, 0.8, 0.3 },
    prospecting = { 1.0, 0.6, 0.2 },
    salvage     = { 0.2, 0.8, 1.0 },
}

local QS = EX:RegisterExtra({
    key = "quickSalvage",
    label = "Quick Salvage",
    order = 20,
    retailOnly = true,   -- Retail profession spells: not on WoW Forever
    keywords = "quick salvage disenchant milling mill prospecting prospect crush salvage profession enchanting "
        .. "inscription jewelcrafting bags modifier alt",
    defaults = {
        enabled = false,
        modifier = "ALT",               -- ALT | ALTCTRL | ALTSHIFT
        glow = true,
        tooltip = true,                 -- spell line in the overlay's tooltip
        actions = { disenchant = true, milling = true, prospecting = true, salvage = true },
    },
})
QS.COLORS = COLORS

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f = pcall(fn, ...)
    if ok then return a, b, c, d, e, f end
    return nil
end

local function Plain(v)
    if v == nil or issecretvalue(v) then return nil end
    return v
end

local function Known(spellID)
    if C_SpellBook and Plain(Call(C_SpellBook.IsSpellKnown, spellID)) then return true end
    return Plain(Call(rawget(_G, "IsPlayerSpell"), spellID)) and true or false
end

local function ValidBag(bag)
    return type(bag) == "number" and bag >= 0 and bag <= MAX_BAG
end

function QS:ModifierActive()
    if not IsAltKeyDown() then return false end
    local m = self:DB().modifier
    if m == "ALTCTRL" then return IsControlKeyDown() and true or false end
    if m == "ALTSHIFT" then return IsShiftKeyDown() and true or false end
    return not IsControlKeyDown() and not IsShiftKeyDown()
end

-------------------------------------------------------------------------------
-- Recipe cache (per character): [itemID] = { spellID, required, action }
-------------------------------------------------------------------------------
local lookup = {}
local loaded = false

local function CharCache()
    local c = GUI.db.char
    if type(c.quickSalvage) ~= "table" or c.quickSalvage.version ~= CACHE_VERSION or type(c.quickSalvage.items) ~= "table" then
        c.quickSalvage = { version = CACHE_VERSION, items = {} }
    end
    return c.quickSalvage
end

function QS:LoadCache()
    if loaded then return end
    loaded = true
    wipe(lookup)
    for id, e in pairs(CharCache().items) do
        id = tonumber(id)
        if id and type(e) == "table" and tonumber(e.spellID) then
            lookup[id] = { spellID = tonumber(e.spellID), required = tonumber(e.required),
                           action = COLORS[e.action] and e.action or "salvage" }
        end
    end
end

function QS:SaveCache()
    local items, n = {}, 0
    for id, e in pairs(lookup) do
        items[id] = { spellID = e.spellID, required = e.required, action = e.action }
        n = n + 1
    end
    local c = CharCache()
    c.items, c.count, c.builtAt = items, n, time()
end

-- milling / prospecting / other salvage, nil = not a salvage recipe
local function RecipeAction(recipeID, info, schematic)
    local RT = Enum and Enum.TradeskillRecipeType
    local isSalvage = RT and schematic.recipeType == RT.Salvage
    local isItem = RT and schematic.recipeType == RT.Item
    if not (isSalvage or isItem) then return nil end
    -- profession of the recipe: locale-independent
    local line, _, parent = Call(C_TradeSkillUI.GetTradeSkillLineForRecipe, recipeID)
    line, parent = Plain(line), Plain(parent)
    local byLine
    if line == SKILL_INSCRIPTION or parent == SKILL_INSCRIPTION then byLine = "milling"
    elseif line == SKILL_JEWELCRAFTING or parent == SKILL_JEWELCRAFTING then byLine = "prospecting" end
    -- English verb (v1)
    local verb = type(info.alternateVerb) == "string" and info.alternateVerb:lower() or ""
    local byVerb = (verb:find("mill") and "milling") or (verb:find("prospect") and "prospecting") or nil
    if isSalvage then return byVerb or byLine or "salvage" end
    return byVerb       -- crafted items only count with a mill / prospect verb (v1)
end

local function AddReagents(slots, spellID, action)
    if type(slots) ~= "table" then return 0 end
    local changed = 0
    for _, slot in ipairs(slots) do
        local qty = tonumber(slot.quantityRequired)
        if type(slot.reagents) == "table" then
            for _, r in ipairs(slot.reagents) do
                local id = tonumber(r.itemID)
                if id then
                    local e = lookup[id]
                    if not e or e.spellID ~= spellID or e.required ~= qty or e.action ~= action then
                        lookup[id] = { spellID = spellID, required = qty, action = action }
                        changed = changed + 1
                    end
                end
            end
        end
    end
    return changed
end

-- base profession of the open window (rebuilt once per profession / show)
local builtProfession
local function OpenProfession()
    local info = Call(C_TradeSkillUI.GetBaseProfessionInfo)
    return type(info) == "table" and Plain(info.professionID) or nil
end

-- reads the open profession of this character (merged into the cache, so
-- every profession keeps its entries)
function QS:Rebuild()
    local TS = C_TradeSkillUI
    if InCombatLockdown() or not (TS and TS.GetAllRecipeIDs) then return end
    if TS.IsTradeSkillReady and not Call(TS.IsTradeSkillReady) then return end
    if Call(TS.IsTradeSkillLinked) or Call(TS.IsTradeSkillGuild) or Call(TS.IsNPCCrafting) then return end
    self:LoadCache()
    local recipes = Call(TS.GetAllRecipeIDs) or {}
    if #recipes > 0 then builtProfession = OpenProfession() or false end
    local changed = 0
    for _, recipeID in ipairs(recipes) do
        local info = Call(TS.GetRecipeInfo, recipeID)
        local spellID = info and info.learned and Plain(info.recipeSpellID)
        local schematic = spellID and Call(TS.GetRecipeSchematic, recipeID, false)
        if schematic then
            local action = RecipeAction(recipeID, info, schematic)
            if action then changed = changed + AddReagents(schematic.reagentSlotSchematics, spellID, action) end
        end
    end
    if changed > 0 then self:SaveCache() end
end

local rebuildToken = 0
function QS:QueueRebuild()
    rebuildToken = rebuildToken + 1
    local token = rebuildToken
    C_Timer.After(REBUILD_DELAY, function()
        if token == rebuildToken and QS.running then QS:Rebuild() end
    end)
end

-------------------------------------------------------------------------------
-- What can be done with an item: spellID, action (or nil)
-------------------------------------------------------------------------------
function QS:ItemAction(itemID, count)
    local acts = self:DB().actions or {}
    self:LoadCache()
    local e = lookup[itemID]
    if e then
        if (e.required and count < e.required) or not acts[e.action] then return nil end
        return e.spellID, e.action
    end
    if not acts.disenchant or not C_Item then return nil end
    local quality = Plain(Call(C_Item.GetItemQualityByID, itemID))
    local _, _, _, equipLoc, _, classID = Call(C_Item.GetItemInfoInstant, itemID)
    local Q, C = Enum and Enum.ItemQuality, Enum and Enum.ItemClass
    if not (quality and classID and Q and C) then return nil end
    if quality < Q.Uncommon or quality > Q.Epic then return nil end
    if classID ~= C.Weapon and classID ~= C.Armor and classID ~= C.Profession then return nil end
    if equipLoc == "INVTYPE_BODY" or Plain(Call(C_Item.IsCosmeticItem, itemID)) then return nil end
    if not Known(SPELL_DISENCHANT) then return nil end
    return SPELL_DISENCHANT, "disenchant"
end

-------------------------------------------------------------------------------
-- Hovered bag slot: bag, slot of a frame (nil when it is no player bag slot)
-------------------------------------------------------------------------------
local function Resolve(f, itemID)
    if type(f) ~= "table" or Call(f.IsForbidden, f) then return nil end
    -- the GravityUI Bags module (read only)
    local BG = GUI:GetModule("Bags")
    local map = BG and BG.Slots and BG.Slots.byButton
    local w = map and map[f]
    if w and ValidBag(w.bag) and tonumber(w.slot) then return w.bag, w.slot end
    -- Blizzard's container item buttons and addons built on them
    local slot = Plain(Call(f.GetID, f))
    if type(slot) ~= "number" or slot < 1 then return nil end
    local bag = Plain(Call(f.GetBagID, f))
    if ValidBag(bag) then return bag, slot end
    -- last resort (only with a known item to compare): bag = the parent's ID
    if itemID then
        local parent = Call(f.GetParent, f)
        bag = parent and Plain(Call(parent.GetID, parent))
        if ValidBag(bag) then return bag, slot end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Secure overlay
-------------------------------------------------------------------------------
function QS:Button()
    if self.btn then return self.btn end
    if InCombatLockdown() then return nil end
    local b = CreateFrame("Button", "GravityUI_QuickSalvageButton", UIParent,
        "SecureActionButtonTemplate,SecureHandlerEnterLeaveTemplate")
    b:SetFrameStrata("TOOLTIP")
    b:EnableMouse(true)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:Hide()
    -- hides itself in the restricted environment (works in combat too)
    b:SetAttribute("_onleave", "self:ClearAllPoints(); self:Hide()")

    local glow = b:CreateTexture(nil, "ARTWORK")
    glow:SetPoint("CENTER")
    glow:SetAtlas(GLOW_ATLAS)
    glow:SetDesaturated(true)
    local anim = b:CreateAnimationGroup()
    anim:SetLooping("REPEAT")
    local fb = anim:CreateAnimation("FlipBook")
    fb:SetTarget(glow)
    fb:SetDuration(1)
    fb:SetFlipBookColumns(5)
    fb:SetFlipBookRows(6)
    fb:SetFlipBookFrames(30)
    self.glow, self.anim = glow, anim

    b:HookScript("OnShow", function() if QS.glow:IsShown() then QS.anim:Play() end end)
    b:HookScript("OnHide", function()
        QS.anim:Stop()
        QS.target = nil
    end)
    -- hooks: the template's own OnEnter / OnLeave run the secure snippets
    b:HookScript("OnEnter", function(self) QS:ShowTooltip(self) end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    self.btn = b
    return b
end

function QS:HideButton()
    local b = self.btn
    if not b or not b:IsShown() or InCombatLockdown() then return end
    b:ClearAllPoints()
    b:Hide()
end

-- absolute position over the owner (UIParent units)
local function Place(b, owner)
    local l, bt, w, h = Call(owner.GetRect, owner)
    l, bt, w, h = Plain(l), Plain(bt), Plain(w), Plain(h)
    if not (l and bt and w and h) or w < 5 then return false end
    local es = Plain(Call(owner.GetEffectiveScale, owner))
    local us = UIParent:GetEffectiveScale()
    if not es or not us or us == 0 then return false end
    local s = es / us
    b:ClearAllPoints()
    b:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l * s, bt * s)
    b:SetSize(w * s, h * s)
    return true
end

function QS:Show(bag, slot, link, spellID, action, owner)
    if InCombatLockdown() then return end
    local b = self:Button()
    if not b or not Place(b, owner) then return end
    local db = self:DB()
    for _, p in pairs(MODIFIER_PREFIX) do
        b:SetAttribute(p .. "type1", nil)
        b:SetAttribute(p .. "spell1", nil)
        b:SetAttribute(p .. "macrotext1", nil)
    end
    local p = MODIFIER_PREFIX[db.modifier] or "alt-"
    b:SetAttribute("type1", nil)            -- only clickable with the modifier
    b:SetAttribute("target-bag", bag)
    b:SetAttribute("target-slot", slot)
    if action == "disenchant" then
        b:SetAttribute(p .. "type1", "spell")
        b:SetAttribute(p .. "spell1", spellID)
    else
        b:SetAttribute(p .. "type1", "macro")
        b:SetAttribute(p .. "macrotext1", MACRO_SALVAGE:format(spellID, bag, slot))
    end
    self.target = { bag = bag, slot = slot, link = link, spellID = spellID, action = action }

    local c = COLORS[action] or COLORS.salvage
    local w, h = b:GetSize()
    self.glow:SetVertexColor(c[1], c[2], c[3])
    self.glow:SetSize(w * 1.4, h * 1.4)
    self.glow:SetShown(db.glow ~= false)
    if b:IsShown() then
        if db.glow ~= false then self.anim:Play() else self.anim:Stop() end
    else
        b:Show()
    end
end

-- a frame under the mouse / the owner of an item tooltip
function QS:TryOwner(owner, itemID, link)
    if not self.running or InCombatLockdown() or not owner or owner == self.btn then return end
    if not self:ModifierActive() then return end
    local bag, slot = Resolve(owner, itemID)
    if not bag or not C_Container then return end
    local info = Call(C_Container.GetContainerItemInfo, bag, slot)
    if type(info) ~= "table" then return end
    local id = Plain(info.itemID)
    if not id or (itemID and itemID ~= id) then return end
    local spellID, action = self:ItemAction(id, Plain(info.stackCount) or 1)
    if not spellID then return end
    self:Show(bag, slot, link or Plain(info.hyperlink), spellID, action, owner)
end

function QS:ShowTooltip(b)
    local t = self.target
    if not t then return end
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    if not Call(GameTooltip.SetBagItem, GameTooltip, t.bag, t.slot) and t.link then
        Call(GameTooltip.SetHyperlink, GameTooltip, t.link)
    end
    if self:DB().tooltip ~= false then
        local name = C_Spell and Plain(Call(C_Spell.GetSpellName, t.spellID))
        if name then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|A:NPE_LeftClick:18:18|a |cff0090ff" .. name .. "|r", 1, 1, 1)
        end
    end
    GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- Hooks / events
-------------------------------------------------------------------------------
local tooltipHooked = false
local function OnItemTooltip(tooltip, data)
    if not QS.running or InCombatLockdown() then return end
    local owner = Call(tooltip.GetOwner, tooltip)
    if not owner or owner == QS.btn then return end
    QS:TryOwner(owner, data and Plain(data.id), data and Plain(data.hyperlink))
end

local function MouseFocus()
    if GetMouseFoci then
        local foci = GetMouseFoci()
        return type(foci) == "table" and foci[1] or nil
    end
    return GetMouseFocus and GetMouseFocus() or nil
end

function QS:OnEvent(event)
    if event == "MODIFIER_STATE_CHANGED" then
        if InCombatLockdown() then return end
        if self:ModifierActive() then
            if not (self.btn and self.btn:IsShown()) then self:TryOwner(MouseFocus()) end
        else
            self:HideButton()
        end
    elseif event == "BAG_UPDATE_DELAYED" or event == "PLAYER_REGEN_DISABLED" then
        -- PLAYER_REGEN_DISABLED fires before the lockdown: still allowed
        self:HideButton()
    elseif event == "TRADE_SKILL_SHOW" then
        builtProfession = nil
        self:QueueRebuild()
    elseif event == "NEW_RECIPE_LEARNED" then
        builtProfession = nil       -- read again with the next list update / show
    elseif event == "TRADE_SKILL_LIST_UPDATE" then
        -- fires after every craft / filter change: only a not yet read profession
        if builtProfession == nil or builtProfession ~= (OpenProfession() or false) then self:QueueRebuild() end
    end
end

local EVENTS = { "MODIFIER_STATE_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED", "TRADE_SKILL_SHOW",
                 "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED" }

-------------------------------------------------------------------------------
-- Extra lifecycle (Modules/Extras/Extras.lua)
-------------------------------------------------------------------------------
function QS:Start()
    self:LoadCache()
    if not tooltipHooked and TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
        and Enum and Enum.TooltipDataType then
        tooltipHooked = true
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
    end
    GUI:RunOOC(function() if QS.running then QS:Button() end end, "extras:quicksalvage:create")
    for _, e in ipairs(EVENTS) do GUI:RegisterEvent(e, self, "OnEvent") end
end

function QS:Stop()
    for _, e in ipairs(EVENTS) do GUI:UnregisterEvent(e, self) end
    rebuildToken = rebuildToken + 1
    GUI:RunOOC(function() QS:HideButton() end, "extras:quicksalvage:hide")
end

-- settings changed: a shown overlay may carry an old modifier / action
function QS:Apply()
    GUI:RunOOC(function() QS:HideButton() end, "extras:quicksalvage:hide")
end

-------------------------------------------------------------------------------
-- Options (page tab; helpers from Modules/Extras/Options.lua)
-------------------------------------------------------------------------------
local MODIFIERS = {
    { value = "ALT", text = "Alt" },
    { value = "ALTSHIFT", text = "Alt + Shift" },
    { value = "ALTCTRL", text = "Alt + Ctrl" },
}

function QS:Sections(L, O)
    local r = O.Ref(self)
    local a = O.Ref(self, "actions")
    local S = L:Section("Quick Salvage")
    O.Note(S, "Hold the modifier and hover an item in your bags: a left click disenchants, mills, prospects or "
        .. "salvages it. Works with Blizzard's bags, the GravityUI bags and bag addons that use Blizzard's item "
        .. "buttons.\n\n"
        .. "• Milling, prospecting and salvage recipes are learned when you open the profession window once "
        .. "(per character).\n"
        .. "• Disenchant: uncommon to epic weapons, armor and profession gear.\n"
        .. "• Not in combat.")
    S:Toggle("Enable Quick Salvage", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    local function On() return r().enabled end
    S:DependAll(On,
        S:Dropdown("Modifier", MODIFIERS, O.Get(r, "modifier"), O.Set(self, r, "modifier"), "Hold modifier + hover to salvage."),
        S:Toggle("Glow", O.Get(r, "glow"), O.Set(self, r, "glow"),
            "Animated glow on the slot: purple disenchant, green milling, orange prospecting, cyan salvage."),
        S:Toggle("Tooltip line", O.Get(r, "tooltip"), O.Set(self, r, "tooltip"),
            "Adds the spell a click casts to the item tooltip of the slot."))

    S = L:Section("Actions")
    S:DependAll(On,
        S:Toggle("Disenchant", O.Get(a, "disenchant"), O.Set(self, a, "disenchant")),
        S:Toggle("Milling", O.Get(a, "milling"), O.Set(self, a, "milling"), "Inscription: herbs."),
        S:Toggle("Prospecting", O.Get(a, "prospecting"), O.Set(self, a, "prospecting"), "Jewelcrafting: ore."),
        S:Toggle("Salvage", O.Get(a, "salvage"), O.Set(self, a, "salvage"), "Every other learned salvage recipe."))
end
