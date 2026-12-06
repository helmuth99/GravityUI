-------------------------------------------------------------------------------
-- GravityUI v2 - Tooltip: IDs and item info
--   spell / aura / macro (the spell #showtooltip resolves to), item, NPC
--   (from the GUID), icon, texture, other (currency, mount, quest,
--   achievement, toy) + max stack size and item quality border.
-- IDs can be secret (auras / units in restricted content): those are skipped.
-- An optional modifier key shows the ID block only while it is held.
-------------------------------------------------------------------------------
local _, GUI = ...
local TT = GUI:GetModule("Tooltip")
if not TT then return end

local T = GUI.Theme
local issecretvalue = issecretvalue or function() return false end
local type, tostring, ipairs = type, tostring, ipairs
local PlainNumber, PlainString, Call = TT.PlainNumber, TT.PlainString, TT.Call

local IDs = {}
TT.IDs = IDs

local function Field(t, k) return TT.Field(t, k) end

local function ModifierOK()
    local key = TT:DB().idModifier
    if not key or key == "NONE" then return true end
    return TT.IsModifierDown(key)
end

local function LabelHex()
    local db = TT:DB()
    if db.useThemeColorID then return TT.Hex(T:Accent()) end
    local c = db.idColor or { 0.7, 0.7, 0.7 }
    return TT.Hex(c[1], c[2], c[3])
end

-- icon file id (or path) -> display value (v1: numeric suffix or the path)
local function IconValue(icon)
    if issecretvalue(icon) then return nil end
    if type(icon) == "number" then return tostring(icon) end
    if type(icon) == "string" and icon ~= "" then return icon:match("(%d+)$") or icon end
    return nil
end

function IDs:Add(tt, kind, lines)
    if #lines == 0 then return end
    local st = TT:State(tt)
    local key = "ids:" .. kind
    if st[key] then return end
    st[key] = true
    local hex = LabelHex()
    tt:AddLine(" ")
    for _, e in ipairs(lines) do
        tt:AddDoubleLine(("|cff%s%s:|r"):format(hex, e[1]), ("|cffffffff%s|r"):format(tostring(e[2])))
    end
    TT.Style:Apply(tt)
end

local function TextureLine(lines, data)
    if not TT:DB().showTextureID then return end
    local tex = Field(data, "textureId") or Field(data, "textureID")
    local v = IconValue(tex)
    if v then lines[#lines + 1] = { "Texture ID", v } end
end

-- spells (incl. abilities) and auras
function IDs:Spell(tt, data, kind)
    local db = TT:DB()
    if not ModifierOK() then return end
    local id = PlainNumber(Field(data, "spellId")) or PlainNumber(Field(data, "id"))
    local lines = {}
    if id then
        if kind == "aura" then
            if db.showAuraID then lines[#lines + 1] = { "Aura ID", id } end
        elseif db.showSpellID then
            lines[#lines + 1] = { "Spell ID", id }
        end
        if db.showIconID then
            local icon = C_Spell and C_Spell.GetSpellTexture and Call(C_Spell.GetSpellTexture, id)
            if icon == nil and GetSpellTexture then icon = Call(GetSpellTexture, id) end
            local v = IconValue(icon)
            if v then lines[#lines + 1] = { "Icon ID", v } end
        end
    end
    TextureLine(lines, data)
    self:Add(tt, kind, lines)
end

-- macros surface as their own type; the spell #showtooltip resolved to
-- (honoring conditionals) is the first line's tooltipID (v1 finding)
function IDs:Macro(tt)
    local db = TT:DB()
    if not (db.showSpellID or db.showIconID) then return end
    if not tt.GetTooltipData then return end
    local info = Call(tt.GetTooltipData, tt)
    local lines = Field(info, "lines")
    local first = type(lines) == "table" and lines[1] or nil
    local id = PlainNumber(Field(first, "tooltipID"))
    if not id then return end
    self:Spell(tt, { id = id }, "spell")
end

function IDs:Item(tt, data)
    local db = TT:DB()
    local id = PlainNumber(Field(data, "id")) or PlainNumber(Field(data, "itemId"))
    if not id then return end
    local lines = {}
    if ModifierOK() then
        if db.showItemID then lines[#lines + 1] = { "Item ID", id } end
        if db.showIconID then
            local icon = (C_Item and C_Item.GetItemIconByID and Call(C_Item.GetItemIconByID, id))
                or (GetItemIcon and Call(GetItemIcon, id))
            local v = IconValue(icon)
            if v then lines[#lines + 1] = { "Icon ID", v } end
        end
        TextureLine(lines, data)
    end
    if db.showMaxStack and C_Item and C_Item.GetItemMaxStackSizeByID then
        local n = PlainNumber(Call(C_Item.GetItemMaxStackSizeByID, id))
        if n and n > 1 then lines[#lines + 1] = { "Max Stack", n } end
    end
    if db.qualityBorder and C_Item and C_Item.GetItemQualityByID then
        local q = PlainNumber(Call(C_Item.GetItemQualityByID, id))
        if q then
            local r, g, b = Call(C_Item.GetItemQualityColor, q)
            if PlainNumber(r) then TT.Style:SetBorderOverride(tt, r, g, b) end
        end
    end
    self:Add(tt, "item", lines)
end

-- NPC ID from a creature / pet / vehicle GUID
function IDs:Unit(tt, _, guid)
    if not TT:DB().showNPCID or not ModifierOK() then return end
    guid = PlainString(guid)
    if not guid then return end
    local npc = guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)")
        or guid:match("^Pet%-%d+%-%d+%-%d+%-%d+%-(%d+)")
        or guid:match("^Vehicle%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if tonumber(npc) then self:Add(tt, "unit", { { "NPC ID", npc } }) end
end

-- currency, mount, quest, achievement, toy
function IDs:Other(tt, data, label)
    if not TT:DB().showOtherIDs or not ModifierOK() then return end
    local id = PlainNumber(Field(data, "id"))
    if not id then return end
    self:Add(tt, label, { { label, id } })
end
