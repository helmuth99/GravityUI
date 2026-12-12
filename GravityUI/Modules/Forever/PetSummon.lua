-------------------------------------------------------------------------------
-- GravityUI - Forever: Auto Summon Companion
-- Brings your companion pet back after the game took it away (death,
-- loading screen, flight, vehicle, mount, stealth): a moment later a random
-- favorite is summoned (any random pet while you have no favorites), or the
-- same pet again. Only when a pet was out before and you did not put it
-- away yourself (Dismiss in the Pet Journal / the pet's menu); summoning one
-- again ends that.
-- Never in combat, dungeons / raids / battlegrounds / arenas, while dead,
-- stealthed, mounted, flying, on a taxi, in a vehicle, in a pet battle or
-- while casting. One try per trigger burst (short delay, throttled).
-- Your dismissals are read with hooksecurefunc on C_PetJournal (nothing is
-- replaced); the state is kept per character (GUI.db.char).
-------------------------------------------------------------------------------
local _, GUI = ...
if not GUI.isForever then return end
local FV = GUI:GetModule("Forever")
if not FV then return end

local Plain = FV.Plain
local pcall, type, GetTime = pcall, type, GetTime

local MIN_GAP = 5           -- seconds between two summon tries

local function Journal() return rawget(_G, "C_PetJournal") end

local PS = FV:RegisterFeature({
    key = "petSummon",
    label = "Auto Companion",
    order = 90,
    desc = "Summons your companion pet again after death, loading screens, flights or vehicles.",
    keywords = "companion pet summon auto random favorite critter minipet journal",
    defaults = {
        enabled = false,
        mode = "favorite",      -- favorite (random favorite / random) | last (the same pet again)
        delay = 2,              -- seconds after the trigger
    },
    available = function()
        local J = Journal()
        if J and J.SummonRandomPet and J.GetSummonedPetGUID then return true end
        return false, "The Pet Journal API is not available in this client"
    end,
})

-------------------------------------------------------------------------------
-- Per-character state: want (a pet should be out), last (its GUID)
-------------------------------------------------------------------------------
local function State()
    local c = GUI.db and GUI.db.char
    if not c then return {} end
    c.foreverPetSummon = c.foreverPetSummon or {}
    return c.foreverPetSummon
end

local function Pass(ok, ...)
    if ok then return ... end
end
local function Call(fn, ...)
    if not fn then return end
    return Pass(pcall(fn, ...))
end

local function Flag(v) return Plain(v) and v and true or false end

local function SummonedGUID()
    local J = Journal()
    local guid = Call(J and J.GetSummonedPetGUID)
    if Plain(guid) and type(guid) == "string" and guid ~= "" then return guid end
    return nil
end

-------------------------------------------------------------------------------
-- When summoning is fine
-------------------------------------------------------------------------------
local BLOCKED_INSTANCE = { party = true, raid = true, pvp = true, arena = true, scenario = true }

local function G(name, ...) return Call(rawget(_G, name), ...) end

local function Blocked()
    if InCombatLockdown() then return "combat" end
    if Flag(G("UnitIsDeadOrGhost", "player")) then return "dead" end
    if Flag(G("UnitOnTaxi", "player")) then return "taxi" end
    if Flag(G("UnitInVehicle", "player")) or Flag(G("UnitHasVehicleUI", "player")) then return "vehicle" end
    if Flag(G("IsMounted")) or Flag(G("IsFlying")) then return "mounted" end
    if Flag(G("IsStealthed")) then return "stealth" end
    local PB = rawget(_G, "C_PetBattles")
    if PB and Flag(Call(PB.IsInBattle)) then return "petbattle" end
    local inside, kind = G("IsInInstance")
    if Flag(inside) and Plain(kind) and BLOCKED_INSTANCE[kind] then return "instance" end
    if Flag(G("UnitCastingInfo", "player")) or Flag(G("UnitChannelInfo", "player")) then return "casting" end
    return nil
end

-------------------------------------------------------------------------------
-- Summon (delayed, throttled)
-------------------------------------------------------------------------------
local timer, lastTry = nil, -100
local selfSummon = false
local current            -- the pet we last saw out

local Queue

local function TrySummon()
    timer = nil
    if not PS.running then return end
    local st = State()
    if not st.want or SummonedGUID() then return end
    local why = Blocked()
    if why then
        -- casting ends without an own trigger event: look again later
        if why == "casting" then Queue(2) end
        return
    end
    local since = GetTime() - lastTry
    if since < MIN_GAP then Queue(MIN_GAP - since) return end
    lastTry = GetTime()
    local J = Journal()
    selfSummon = true
    local db = PS:DB()
    local done = false
    if db.mode == "last" and st.last and J.SummonPetByGUID then
        local ok = Call(J.PetIsSummonable, st.last)
        if ok == nil or Flag(ok) then done = pcall(J.SummonPetByGUID, st.last) end
    end
    if not done then
        local fav = Flag(Call(J.HasFavoritePets))
        pcall(J.SummonRandomPet, fav)
    end
    selfSummon = false
end

-- one timer per burst (other players' COMPANION_UPDATEs must not keep
-- pushing it back)
Queue = function(delay)
    if timer or not PS.running then return end
    if not State().want or SummonedGUID() then return end
    delay = delay or math.max(0.5, tonumber(PS:DB().delay) or 2)
    timer = C_Timer.NewTimer(delay, TrySummon)
end

-------------------------------------------------------------------------------
-- Events / hooks
-------------------------------------------------------------------------------
local function OnCompanion(_, _, kind)
    if kind == "MOUNT" then return end
    local guid = SummonedGUID()
    if guid then
        current = guid
        local st = State()
        st.want, st.last = true, guid
        return
    end
    current = nil
    Queue()
end

local function OnTrigger() Queue() end

local function OnExitVehicle(_, _, unit)
    if unit == nil or unit == "player" then Queue() end
end

-- the player's own dismissal (journal button, pet menu)
local function OnDismiss()
    if not PS.running or selfSummon then return end
    State().want = false
end

-- SummonPetByGUID on the pet that is out = the journal's toggle (dismiss)
local function OnSummonByGUID(guid)
    if not PS.running or selfSummon then return end
    if guid ~= nil and guid == current then State().want = false end
end

local hooked = false
local function Hook()
    if hooked then return end
    local J = Journal()
    if not J then return end
    hooked = true
    if J.DismissSummonedPet then hooksecurefunc(J, "DismissSummonedPet", OnDismiss) end
    if J.SummonPetByGUID then hooksecurefunc(J, "SummonPetByGUID", OnSummonByGUID) end
end

local TRIGGERS = {
    "PLAYER_ENTERING_WORLD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_CONTROL_GAINED",
    "PLAYER_REGEN_ENABLED", "UPDATE_STEALTH", "PLAYER_MOUNT_DISPLAY_CHANGED", "ZONE_CHANGED_NEW_AREA",
}

function PS:Start()
    Hook()
    GUI:RegisterEvent("COMPANION_UPDATE", self, OnCompanion)
    for _, ev in ipairs(TRIGGERS) do GUI:RegisterEvent(ev, self, OnTrigger) end
    GUI:RegisterUnitEvent("UNIT_EXITED_VEHICLE", self, OnExitVehicle, "player")
    current = SummonedGUID()
    if current then
        local st = State()
        st.want, st.last = true, current
    end
    Queue()
end

function PS:Stop()
    if timer then timer:Cancel() timer = nil end
    current = nil
end

-- test entry points
PS.TrySummon = TrySummon
PS.Blocked = Blocked

-------------------------------------------------------------------------------
-- Options (page tab)
-------------------------------------------------------------------------------
local MODES = {
    { value = "favorite", text = "Random favorite" },
    { value = "last", text = "The same pet again" },
}

function PS:Sections(L, O)
    local r = O.Ref(self)
    local W = GUI.Widgets
    local S = L:Section("Auto Companion")
    O.Note(S, "Summons your companion pet again after the game took it away (death, loading screens, flights, "
        .. "vehicles, mounting). Only when a pet was out before and you did not put it away yourself.")
    local ok, reason = self:IsAvailable()
    if not ok and reason then O.Note(S, "|cffff8800" .. reason .. ".|r") end
    S:Toggle("Enable Auto Companion", O.Get(r, "enabled"), O.Set(self, r, "enabled"))
    local function on() return r().enabled end

    S = L:Section("Summon")
    S:DependAll(on,
        S:Dropdown("Pet", MODES, O.Get(r, "mode"), O.Set(self, r, "mode"),
            "Random favorite: like the Pet Journal's random button (any pet while you have no favorites)."),
        S:Slider("Delay", 1, 10, 0.5, O.Get(r, "delay"), O.Set(self, r, "delay"),
            "Seconds after landing, loading or resurrecting.", W.SEC))
    O.Note(S, "Never in combat, dungeons, raids, battlegrounds or arenas, nor while stealthed, mounted, flying, "
        .. "on a taxi or in a vehicle. Dismissed in the Pet Journal or the pet's menu, it stays away until "
        .. "you summon a pet again.")
end
