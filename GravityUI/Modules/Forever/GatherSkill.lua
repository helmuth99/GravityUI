-------------------------------------------------------------------------------
-- GravityUI - Forever: Gathering Skill in Tooltips
-- On the tooltip of a herb or ore node the "Requires Herbalism" / "Requires
-- Mining" line gets the skill the node needs ("Requires Mining (175)") and
-- the color of your chance to raise your skill there, like recipes:
--   orange  skill below need + 25      yellow  below need + 50
--   green   below need + 100           grey    no more skill-ups
--   red     your skill is too low (or you do not have the profession)
--
-- World object tooltips carry no ID, so a node is found by its name: an own
-- table with the classic nodes (English and German names, lowercase). Names
-- missing there are left as the game shows them. Your skill comes from
-- GetProfessions / GetProfessionInfo, else from the skill list
-- (GetSkillLineInfo). Tooltip: TooltipDataProcessor post call for objects,
-- else a GameTooltip OnShow hook. Texts are only read when not secret.
-------------------------------------------------------------------------------
local _, GUI = ...
if not GUI.isForever then return end
local FV = GUI:GetModule("Forever")
if not FV then return end

local Plain = FV.Plain
local pcall, ipairs, type, tonumber = pcall, ipairs, type, tonumber

local HERBALISM, MINING = 182, 186          -- skill lines
local HERB_SPELL, MINING_SPELL = 2366, 2575

local GS = FV:RegisterFeature({
    key = "gatherSkill",
    label = "Gathering Skill",
    order = 70,
    desc = "Shows the skill a herb or ore node needs in its tooltip, colored by your chance to skill up.",
    keywords = "gathering herbalism mining herb ore node vein deposit skill tooltip skill-up color",
    defaults = {
        enabled = false,
        color = true,           -- color the line by the skill-up chance
    },
    available = function()
        if rawget(_G, "TooltipDataProcessor") or rawget(_G, "GameTooltip") then return true end
        return false, "No tooltip to hook in this client"
    end,
})

-------------------------------------------------------------------------------
-- Node name -> required skill (classic values). [1] herbs, [2] ore.
-------------------------------------------------------------------------------
local HERBS = {
    { 1,   "Peacebloom", "Friedensblume" },
    { 1,   "Silverleaf", "Silberblatt" },
    { 15,  "Earthroot", "Erdwurzel" },
    { 50,  "Mageroyal", "Maguskönigskraut" },
    { 70,  "Briarthorn", "Wilddornrose" },
    { 85,  "Stranglekelp", "Würgetang" },
    { 100, "Bruiseweed", "Beulengras" },
    { 115, "Wild Steelbloom", "Wildstahlblume" },
    { 120, "Grave Moss", "Grabmoos" },
    { 125, "Kingsblood", "Königsblut" },
    { 150, "Liferoot", "Lebenswurz" },
    { 160, "Fadeleaf", "Blassblatt" },
    { 170, "Goldthorn", "Golddorn" },
    { 185, "Khadgar's Whisker", "Khadgars Schnurrbart" },
    { 195, "Wintersbite", "Winterbiss" },
    { 205, "Firebloom", "Feuerblüte" },
    { 210, "Purple Lotus", "Lila Lotus" },
    { 220, "Arthas' Tears", "Arthas' Tränen" },
    { 230, "Sungrass", "Sonnengras" },
    { 235, "Blindweed", "Blindkraut" },
    { 245, "Ghost Mushroom", "Geisterpilz" },
    { 250, "Gromsblood", "Gromsblut" },
    { 260, "Golden Sansam", "Goldener Sansam" },
    { 270, "Dreamfoil", "Traumblatt" },
    { 280, "Mountain Silversage", "Bergsilbersalbei" },
    { 285, "Plaguebloom", "Pestblüte" },
    { 290, "Icecap", "Eiskappe" },
    { 300, "Black Lotus", "Schwarzer Lotus" },
}

local ORES = {
    { 1,   "Copper Vein", "Kupferader" },
    { 65,  "Tin Vein", "Zinnader" },
    { 65,  "Incendicite Mineral Vein", "Pyrophormineralvorkommen" },
    { 75,  "Silver Vein", "Silberader" },
    { 75,  "Ooze Covered Silver Vein", "Schlammbedeckte Silberader" },
    { 75,  "Lesser Bloodstone Deposit", "Geringe Blutsteinablagerung" },
    { 125, "Iron Deposit", "Eisenvorkommen" },
    { 150, "Indurium Mineral Vein", "Induriummineralvorkommen" },
    { 155, "Gold Vein", "Goldader" },
    { 155, "Ooze Covered Gold Vein", "Schlammbedeckte Goldader" },
    { 175, "Mithril Deposit", "Mithrilablagerung" },
    { 175, "Ooze Covered Mithril Deposit", "Schlammbedeckte Mithrilablagerung" },
    { 230, "Truesilver Deposit", "Echtsilberablagerung" },
    { 230, "Ooze Covered Truesilver Deposit", "Schlammbedeckte Echtsilberablagerung" },
    { 230, "Dark Iron Deposit", "Dunkeleisenablagerung" },
    { 245, "Small Thorium Vein", "Kleine Thoriumader" },
    { 245, "Ooze Covered Thorium Vein", "Schlammbedeckte Thoriumader" },
    { 275, "Rich Thorium Vein", "Reiche Thoriumader" },
    { 275, "Ooze Covered Rich Thorium Vein", "Schlammbedeckte reiche Thoriumader" },
    { 275, "Hakkari Thorium Vein", "Hakkari-Thoriumader" },
    { 305, "Small Obsidian Chunk", "Kleiner Obsidianbrocken" },
    { 305, "Large Obsidian Chunk", "Großer Obsidianbrocken" },
}

-- lookup key: lowercase, typographic apostrophe -> straight
local function Key(name)
    return (name:gsub("\226\128\153", "'"):lower())
end

local nodes   -- key -> { line, need }
local function Nodes()
    if nodes then return nodes end
    nodes = {}
    for _, e in ipairs(HERBS) do
        for i = 2, #e do nodes[Key(e[i])] = { HERBALISM, e[1] } end
    end
    for _, e in ipairs(ORES) do
        for i = 2, #e do nodes[Key(e[i])] = { MINING, e[1] } end
    end
    return nodes
end

-------------------------------------------------------------------------------
-- Your skill and the profession's names
-------------------------------------------------------------------------------
local function Pass(ok, ...)
    if ok then return ... end
end
local function Call(fn, ...)
    if not fn then return end
    return Pass(pcall(fn, ...))
end

local FALLBACK_NAMES = {
    [HERBALISM] = { "Herbalism", "Kräuterkunde" },
    [MINING] = { "Mining", "Bergbau" },
}

-- skill (number or nil) and the profession's name (or nil) for a skill line
local function Skill(line)
    local getProfs, getInfo = rawget(_G, "GetProfessions"), rawget(_G, "GetProfessionInfo")
    if getProfs and getInfo then
        local list = { Call(getProfs) }
        for i = 1, 6 do
            local index = list[i]
            if Plain(index) and type(index) == "number" then
                local name, _, rank, _, _, _, id = Call(getInfo, index)
                if Plain(id) and id == line and Plain(rank) then
                    return tonumber(rank), Plain(name) and name or nil
                end
            end
        end
    end
    -- skill list: match the profession by name
    local num, info = rawget(_G, "GetNumSkillLines"), rawget(_G, "GetSkillLineInfo")
    if num and info then
        local wanted = {}
        local spellName = Call(rawget(_G, "C_Spell") and C_Spell.GetSpellName, line == MINING and MINING_SPELL or HERB_SPELL)
        if Plain(spellName) and type(spellName) == "string" then wanted[spellName] = true end
        for _, n in ipairs(FALLBACK_NAMES[line]) do wanted[n] = true end
        for i = 1, (Call(num) or 0) do
            local name, isHeader, _, rank = Call(info, i)
            if not isHeader and Plain(name) and wanted[name] and Plain(rank) then
                return tonumber(rank), name
            end
        end
    end
    return nil
end

-- names the "Requires ..." line may carry for this skill line
local function LineNames(line, profName)
    local out = {}
    if profName then out[#out + 1] = profName end
    local CS = rawget(_G, "C_Spell")
    local sn = Call(CS and CS.GetSpellName, line == MINING and MINING_SPELL or HERB_SPELL)
    if sn == nil then sn = Call(rawget(_G, "GetSpellInfo"), line == MINING and MINING_SPELL or HERB_SPELL) end
    if Plain(sn) and type(sn) == "string" and sn ~= "" then out[#out + 1] = sn end
    for _, n in ipairs(FALLBACK_NAMES[line]) do out[#out + 1] = n end
    return out
end

local function OddsColor(skill, need)
    if not skill or skill < need then return 1, 0.13, 0.13 end
    local over = skill - need
    if over < 25 then return 1, 0.5, 0.25 end
    if over < 50 then return 1, 1, 0 end
    if over < 100 then return 0.25, 0.75, 0.25 end
    return 0.5, 0.5, 0.5
end

-------------------------------------------------------------------------------
-- Tooltip
-------------------------------------------------------------------------------
local function LeftLine(tooltip, i)
    local name = tooltip.GetName and tooltip:GetName()
    return name and rawget(_G, name .. "TextLeft" .. i)
end

local function Decorate(tooltip, title)
    if not (GS.running and Plain(title) and type(title) == "string") then return end
    local node = Nodes()[Key(title)]
    if not node then return end
    local line, need = node[1], node[2]
    local skill, profName = Skill(line)
    local names = LineNames(line, profName)
    local n = tooltip.NumLines and tooltip:NumLines() or 0
    for i = 2, n do
        local fs = LeftLine(tooltip, i)
        local text = fs and fs:GetText()
        if Plain(text) and type(text) == "string" then
            for _, pname in ipairs(names) do
                if text:find(pname, 1, true) then
                    if not text:find("%(%d+%)%s*$") then
                        fs:SetText(("%s (%d)"):format(text, need))
                    end
                    if GS:DB().color then fs:SetTextColor(OddsColor(skill, need)) end
                    return
                end
            end
        end
    end
end

local function OnObjectTooltip(tooltip, data)
    if not GS.running or tooltip ~= GameTooltip then return end
    local title
    local lines = type(data) == "table" and data.lines
    if type(lines) == "table" and type(lines[1]) == "table" then title = lines[1].leftText end
    if not Plain(title) then
        local fs = LeftLine(tooltip, 1)
        title = fs and fs:GetText()
    end
    Decorate(tooltip, title)
end

-- fallback without TooltipDataProcessor: object tooltips have no unit / item
local function OnShowFallback(tooltip)
    if not GS.running then return end
    if tooltip.GetUnit and Call(tooltip.GetUnit, tooltip) then return end
    if tooltip.GetItem and Call(tooltip.GetItem, tooltip) then return end
    local fs = LeftLine(tooltip, 1)
    Decorate(tooltip, fs and fs:GetText())
end

local hooked = false
local function Hook()
    if hooked then return end
    hooked = true
    local TDP = rawget(_G, "TooltipDataProcessor")
    local E = rawget(_G, "Enum")
    local objType = E and E.TooltipDataType and E.TooltipDataType.Object
    if TDP and TDP.AddTooltipPostCall and objType then
        TDP.AddTooltipPostCall(objType, OnObjectTooltip)
    elseif GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnShow", OnShowFallback)
    end
end

-------------------------------------------------------------------------------
-- Feature lifecycle (the hook stays; it does nothing while off)
-------------------------------------------------------------------------------
function GS:Start()
    Hook()
end

-- test / preview entry point
GS.Decorate = Decorate

-------------------------------------------------------------------------------
-- Options (page tab)
-------------------------------------------------------------------------------
function GS:Sections(L, O)
    local r = O.Ref(self)
    local S = L:Section("Gathering Skill")
    O.Note(S, "Herb and ore node tooltips show the skill the node needs (\"Requires Mining (175)\").")
    S:Toggle("Enable Gathering Skill", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    S:DependsOn(S:Toggle("Color by skill-up chance", O.Get(r, "color"), O.Set(self, r, "color"),
        "Orange, yellow, green or grey like recipes; red when your skill is too low."),
        function() return r().enabled end)
    O.Note(S, "Classic nodes in English and German; nodes added by WoW Forever stay as the game shows them.")
end
