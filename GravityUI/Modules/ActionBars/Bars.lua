-------------------------------------------------------------------------------
-- GravityUI - Action Bars: bar frames, layout, paging, visibility,
-- grid (empty slots while dragging), mouseover fading, key bindings, setup.
-------------------------------------------------------------------------------
local _, GUI = ...
local AB = GUI:GetModule("ActionBars")
local U = GUI.Utils

local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max
local issecretvalue = issecretvalue or function() return false end

local GetOverrideBarIndex = GetOverrideBarIndex or (C_ActionBar and C_ActionBar.GetOverrideBarIndex) or function() return 14 end
local GetVehicleBarIndex = GetVehicleBarIndex or (C_ActionBar and C_ActionBar.GetVehicleBarIndex) or function() return 12 end
local GetTempShapeshiftBarIndex = GetTempShapeshiftBarIndex or (C_ActionBar and C_ActionBar.GetTempShapeshiftBarIndex) or function() return 13 end

-------------------------------------------------------------------------------
-- Paging (bar 1)
-------------------------------------------------------------------------------
AB.PAGING_STATES = {
    modifier = {
        { id = "alt",   macro = "[mod:alt]",   label = "Alt" },
        { id = "shift", macro = "[mod:shift]", label = "Shift" },
        { id = "ctrl",  macro = "[mod:ctrl]",  label = "Ctrl" },
    },
    target = {
        { id = "help", macro = "[help]", label = "Friendly target" },
        { id = "harm", macro = "[harm]", label = "Hostile target" },
    },
    class = {
        DRUID = {
            { id = "prowl",   macro = "[bonusbar:1,stealth]", label = "Prowl" },
            { id = "cat",     macro = "[bonusbar:1]",         label = "Cat Form" },
            { id = "tree",    macro = "[bonusbar:2]",         label = "Tree of Life" },
            { id = "bear",    macro = "[bonusbar:3]",         label = "Bear Form" },
            { id = "moonkin", macro = "[bonusbar:4]",         label = "Moonkin Form" },
        },
        ROGUE = {
            { id = "stealth", macro = "[bonusbar:1]", label = "Stealth" },
        },
        WARRIOR = {
            { id = "battle",    macro = "[bonusbar:1]", label = "Battle Stance" },
            { id = "defensive", macro = "[bonusbar:2]", label = "Defensive Stance" },
        },
        EVOKER = {
            { id = "soar", macro = "[bonusbar:1]", label = "Soar" },
        },
    },
}
AB.CLASS_PAGING_DEFAULTS = {
    DRUID = { prowl = 7, cat = 7, bear = 9, moonkin = 10 },
    ROGUE = { stealth = 7 },
}

-- WoW Forever pages bar 1 by the stance / form offset for EVERY class
-- (druid forms, warrior stances, rogue stealth, priest shadowform): bonus
-- bar N -> page 6 + N, like Blizzard's own bar there. Covered after any
-- explicit per-form pick. The option lists show the classic forms.
local FOREVER_FORM_PAGING = "[bonusbar:1] 7; [bonusbar:2] 8; [bonusbar:3] 9; [bonusbar:4] 10"
if GUI.isForever then
    local cls = AB.PAGING_STATES.class
    cls.EVOKER = nil
    cls.WARRIOR[#cls.WARRIOR + 1] = { id = "berserker", macro = "[bonusbar:3]", label = "Berserker Stance" }
    cls.PRIEST = { { id = "shadow", macro = "[bonusbar:1]", label = "Shadowform" } }
    AB.CLASS_PAGING_DEFAULTS = {
        DRUID   = { prowl = 7, cat = 7, tree = 8, bear = 9, moonkin = 10 },
        ROGUE   = { stealth = 7 },
        WARRIOR = { battle = 7, defensive = 8, berserker = 9 },
        PRIEST  = { shadow = 7 },
    }
end

-- Does bar 1 page differently from Blizzard's native page? Then its keys
-- must be click-routed (the native command would fire Blizzard's page).
function AB:HasCustomPaging()
    local d = self:BarDB("MainBar")
    if d.pagingCustom and U.Trim(d.pagingCustom) ~= "" then return true end
    if d.disableFormPaging or d.disableSkyridingPaging then return true end
    for _ in pairs(d.paging or {}) do return true end
    return false
end

-- Conditions in this order (matches the engine): override, vehicle/possess,
-- temp shapeshift, manual pages BEFORE forms (the bonus bar only applies on
-- page 1), class forms, skyriding, default.
function AB:PagingConditions()
    local d = self:BarDB("MainBar")
    local _, class = UnitClass("player")
    local parts = {
        "[overridebar] " .. GetOverrideBarIndex(),
        "[vehicleui][possessbar] " .. GetVehicleBarIndex(),
    }
    -- Forever: no temp shapeshift page (forms page by bonus bar there; v1
    -- ran without this condition on that client)
    if not GUI.isForever then
        parts[#parts + 1] = "[shapeshift] " .. GetTempShapeshiftBarIndex()
    end
    local custom = d.pagingCustom and U.Trim(d.pagingCustom) or ""
    if custom ~= "" then
        parts[#parts + 1] = custom
        return table.concat(parts, "; ")
    end
    local paging = d.paging or {}
    for _, st in ipairs(self.PAGING_STATES.modifier) do
        if paging[st.id] then parts[#parts + 1] = st.macro .. " " .. paging[st.id] end
    end
    for i = 2, 6 do parts[#parts + 1] = "[bar:" .. i .. "] " .. i end
    if not d.disableFormPaging then
        local states = self.PAGING_STATES.class[class]
        local defs = self.CLASS_PAGING_DEFAULTS[class]
        if states then
            for _, st in ipairs(states) do
                local page = paging[st.id] or (defs and defs[st.id])
                if page then parts[#parts + 1] = st.macro .. " " .. page end
            end
        end
        if GUI.isForever then parts[#parts + 1] = FOREVER_FORM_PAGING end
    end
    if not d.disableSkyridingPaging then
        parts[#parts + 1] = "[bonusbar:5] 11"
    end
    for _, st in ipairs(self.PAGING_STATES.target) do
        if paging[st.id] then parts[#parts + 1] = st.macro .. " " .. paging[st.id] end
    end
    parts[#parts + 1] = "1"
    return table.concat(parts, "; ")
end

-- Restricted page handler. Never CallMethod here: vehicle / override
-- transitions evaluate every driver in one secure pass; dropping into
-- insecure Lua taints it (OverrideActionBar:Show -> ADDON_ACTION_BLOCKED).
-- Insecure follow-up rides the state-page OnAttributeChanged hook.
local PAGE_HANDLER = [[
    local page = tonumber(newstate) or 1
    self:SetAttribute("actionpage", page)
    self:ChildUpdate("page", page)
    local main = self:GetFrameRef("blizzmain")
    if main then main:SetAttribute("actionpage", page) end
]]

function AB:ApplyPaging()
    local frame = self.frames.MainBar
    if not frame or InCombatLockdown() then return end
    local conds = self:PagingConditions()
    if self:FD(frame).pageConds == conds then return end
    self:FD(frame).pageConds = conds
    -- unregister + register forces a re-evaluation
    UnregisterStateDriver(frame, "page")
    RegisterStateDriver(frame, "page", conds)
end

-------------------------------------------------------------------------------
-- Bar frames
-------------------------------------------------------------------------------
local VIS_HANDLER = [[
    if newstate == "hide" then self:Hide() else self:Show() end
]]

function AB:CreateBarFrame(info)
    local frame = self.frames[info.key]
    if frame then return frame end
    frame = CreateFrame("Frame", "GravityUIBar_" .. info.key, UIParent, "SecureHandlerStateTemplate")
    frame:SetFrameStrata("MEDIUM")
    frame:SetFrameLevel(max(frame:GetFrameLevel(), 10))
    frame:SetSize(1, 1)
    -- the bar frame never takes clicks (motion only for hover fading)
    self:SafeEnableMouseMotionOnly(frame, false)

    local holder = GUI:GetMover("AB_" .. info.key)
    if holder then frame:SetAllPoints(holder) end

    frame:SetAttribute("_onstate-empower", "self:ChildUpdate(\"empower\")")
    frame:SetAttribute("_onstate-grid", "self:ChildUpdate(\"grid\", newstate)")
    frame:SetAttribute("_onstate-refresh", "self:ChildUpdate(\"refresh\")")
    frame:SetAttribute("_onstate-guivis", VIS_HANDLER)
    if info.nativeMainBar then
        if _G.MainActionBar then frame:SetFrameRef("blizzmain", _G.MainActionBar) end
        frame:SetAttribute("_onstate-page", PAGE_HANDLER)
    end

    -- insecure follow-up of secure page swaps (ACTIONBAR_PAGE_CHANGED fires
    -- before the driver applies the page)
    frame:HookScript("OnAttributeChanged", function(_, name)
        if name == "state-page" then AB:OnPageChanged(info.key) end
    end)
    -- dormancy: hidden bars stop their buttons' events, revealed bars repaint
    frame:HookScript("OnShow", function() AB:SetBarDormant(info.key, false) end)
    frame:HookScript("OnHide", function() AB:SetBarDormant(info.key, true) end)
    frame:HookScript("OnEnter", function() AB:OnBarHover(info.key) end)
    frame:HookScript("OnLeave", function() AB:OnBarHover(info.key) end)

    self.frames[info.key] = frame
    self:FD(frame).barKey = info.key
    return frame
end

-- Build bar + buttons (out of combat, once per bar)
function AB:BuildBar(info)
    if self.buttons[info.key] then return end
    -- Forever: Blizzard's stance buttons are not reparented inside a dual
    -- spec switch (built once it has settled, AB:AfterTalentSwap)
    if info.isStance and self.Swapping() then
        self.stanceLayoutAfterSwap = true
        return
    end
    local frame = self:CreateBarFrame(info)
    local list = {}
    for i = 1, info.count do
        local btn
        if info.isPetBar or info.isStance then
            btn = self:AdoptBlizzardButton(info, i, frame)
        else
            btn = self:CreateActionButton(info, i, frame)
        end
        list[i] = btn
    end
    self.buttons[info.key] = list
end

-------------------------------------------------------------------------------
-- Layout
-------------------------------------------------------------------------------
function AB:VisibleCount(key)
    local info = self:Info(key)
    local n = self:NumButtons(key)
    if info.isStance then
        local forms = (GetNumShapeshiftForms and GetNumShapeshiftForms()) or 0
        n = min(n, forms)
    end
    return n
end

local OVERLAY_SCALED = { "TargetReticleAnimFrame", "AssistedCombatHighlightFrame", "AssistedCombatRotationFrame" }

function AB:LayoutBar(key)
    if InCombatLockdown() then return end
    local info, d = self:Info(key), self:BarDB(key)
    local frame, list = self.frames[key], self.buttons[key]
    if not (frame and list) then return end
    -- Forever: no stance button re-anchoring inside a dual spec switch
    if info.isStance and self.Swapping() then
        self.stanceLayoutAfterSwap = true
        return
    end

    local n = self:VisibleCount(key)
    local px = GUI:Pixel(UIParent)
    local function Snap(v) return U.Round(v / px) * px end
    local w, h, sp = Snap(d.width), Snap(d.height), Snap(d.spacing)
    local perRow = U.Clamp(d.perRow or info.count, 1, info.count)
    local vertical = d.orientation == "VERTICAL"
    local corner = d.growDirection or "TOPLEFT"
    local xMul = corner:find("RIGHT") and -1 or 1
    local yMul = corner:find("BOTTOM") and 1 or -1

    for i, btn in ipairs(list) do
        local col, row
        if vertical then
            col, row = floor((i - 1) / perRow), (i - 1) % perRow
        else
            col, row = (i - 1) % perRow, floor((i - 1) / perRow)
        end
        btn:ClearAllPoints()
        local ox, oy = xMul * col * (w + sp), yMul * row * (h + sp)
        btn:SetPoint(corner, frame, corner, ox, oy)
        btn:SetSize(w, h)
        -- 12.2: Blizzard's proc alert refuses addon calls while auras are secret
        -- (71601: restriction removed, CanAccess answers true; kept until tested)
        if btn.SpellActivationAlert and (not GUI.is122 or GUI.Compat.CanAccess(btn.SpellActivationAlert)) then
            btn.SpellActivationAlert:ClearAllPoints()
            btn.SpellActivationAlert:SetAllPoints(btn)
            btn.SpellActivationAlert:SetScale(1)
        end
        if btn.AutoCastOverlay then
            btn.AutoCastOverlay:ClearAllPoints()
            btn.AutoCastOverlay:SetAllPoints(btn)
        end
        for _, k in ipairs(OVERLAY_SCALED) do
            local o = btn[k]
            if o and o.SetScale then o:SetScale(max(0.05, w / 45)) end
        end
        -- cutoff / empty handling: own buttons through the restricted snippet,
        -- adopted Blizzard buttons directly
        if info.isPetBar or info.isStance then
            if GUI.isForever then
                -- no "statehidden" writes on Blizzard's buttons there (taint);
                -- the stance guard re-asserts this layout (Dispatch.lua)
                if btn:GetAttribute("statehidden") then btn:SetAttributeNoHandler("statehidden", nil) end
                if info.isStance then
                    self:FD(btn).stanceLayout = { point = corner, frame = frame, x = ox, y = oy, w = w, h = h, show = i <= n }
                end
                if i <= n then btn:Show() else btn:Hide() end
            elseif i <= n then
                btn:SetAttributeNoHandler("statehidden", nil)
                btn:Show()
            else
                btn:SetAttributeNoHandler("statehidden", true)
                btn:Hide()
            end
            btn:EnableMouse(not d.clickThrough)
        else
            btn:SetAttribute("gui-cutoff", (i > n) and 1 or nil)
            btn:SetAttribute("gui-showempty", d.showEmpty and 1 or 0)
            btn:SetAttribute("gui-noclick", d.clickThrough and 1 or nil)
            if not btn:GetAttribute("gui-parked") then btn:EnableMouse(not d.clickThrough) end
        end
    end

    local cols, rows
    if vertical then
        rows, cols = min(perRow, n), ceil(n / perRow)
    else
        cols, rows = min(perRow, n), ceil(n / perRow)
    end
    cols, rows = max(cols, 1), max(rows, 1)
    GUI:SetMoverSize("AB_" .. key, max(cols * (w + sp) - sp, w), max(rows * (h + sp) - sp, h))
    -- re-run the empty slot snippet for every button
    self:RefreshShown(key)
end

function AB:RefreshShown(key)
    local frame = self.frames[key]
    if not frame or InCombatLockdown() then return end
    local info = self:Info(key)
    if info.isPetBar or info.isStance then return end
    self.refreshToken = (self.refreshToken or 0) + 1
    frame:SetAttribute("state-refresh", self.refreshToken)
end

-------------------------------------------------------------------------------
-- Visibility drivers (string cached: re-registering an identical string
-- re-evaluates it and makes the bar blink; EVERY writer goes through here)
-------------------------------------------------------------------------------
function AB:VisibilityString(key)
    local info, d = self:Info(key), self:BarDB(key)
    if not d.enabled then return "hide" end
    if GUI:IsUnlocked() or self.qkbActive or (self.dragging and d.dragShow) then
        if info.isPetBar and not GUI:IsUnlocked() and not self.qkbActive then
            -- dragging pet actions only makes sense with a pet
            return "[@pet,exists] show; hide"
        end
        return "show"
    end
    if info.isStance and ((GetNumShapeshiftForms and GetNumShapeshiftForms()) or 0) == 0 then return "hide" end
    local mode = d.visibility
    if mode == "hidden" then return "hide" end
    if mode == "custom" then
        local s = d.visibilityCustom and U.Trim(d.visibilityCustom) or ""
        return s ~= "" and s or "show"
    end

    local parts = {}
    if d.hidePetBattle then parts[#parts + 1] = "[petbattle] hide" end
    if d.hideInVehicle and not info.isPetBar then
        if info.isStance then
            parts[#parts + 1] = "[vehicleui] hide"
        else
            parts[#parts + 1] = "[vehicleui][overridebar][possessbar] hide"
        end
    end
    if d.hideMounted then parts[#parts + 1] = "[mounted] hide" end
    if d.hideNoTarget then parts[#parts + 1] = "[noexists] hide" end
    if d.hideNoEnemy then parts[#parts + 1] = "[noharm] hide" end

    local cond = (mode == "combat" and "combat") or (mode == "nocombat" and "nocombat") or nil
    if info.isPetBar then
        local terms = { "@pet,exists" }
        if d.hideInVehicle then terms[#terms + 1] = "novehicleui,nooverridebar,nopossessbar" end
        if cond then terms[#terms + 1] = cond end
        parts[#parts + 1] = "[" .. table.concat(terms, ",") .. "] show"
        parts[#parts + 1] = "hide"
    elseif cond then
        parts[#parts + 1] = "[" .. cond .. "] show"
        parts[#parts + 1] = "hide"
    else
        parts[#parts + 1] = "show"
    end
    return table.concat(parts, "; ")
end

function AB:ApplyVisibility(key)
    local frame = self.frames[key]
    if not frame or InCombatLockdown() then return end
    local str = self:VisibilityString(key)
    local fd = self:FD(frame)
    if fd.visStr ~= str then
        fd.visStr = str
        RegisterStateDriver(frame, "guivis", str)
    end
    -- hidden bars never keep mouse; mouseover bars get motion for hovering
    local d = self:BarDB(key)
    self:SafeEnableMouseMotionOnly(frame, str ~= "hide" and d.visibility == "mouseover")
end

function AB:ApplyAllVisibility()
    for _, info in ipairs(self.BARS) do self:ApplyVisibility(info.key) end
end

-------------------------------------------------------------------------------
-- Update one bar (out of combat): build, layout, paging, visibility
-------------------------------------------------------------------------------
function AB:UpdateBar(key)
    if InCombatLockdown() then
        GUI:RunOOC(function() AB:UpdateBar(key) end, "ab-update-" .. key)
        return
    end
    local info, d = self:Info(key), self:BarDB(key)
    if d.enabled then
        self:BuildBar(info)
        self:LayoutBar(key)
        if info.nativeMainBar then self:ApplyPaging() end
    end
    self:ApplyVisibility(key)
    GUI:SetMoverEnabled("AB_" .. key, d.enabled and true or false)
end

-- own buttons of enabled bars: the dispatcher list
function AB:RebuildActiveList()
    wipe(self.active)
    for _, info in ipairs(self.BARS) do
        if not info.isPetBar and not info.isStance and self:IsBarEnabled(info.key) then
            for _, btn in ipairs(self.buttons[info.key] or {}) do
                self.active[#self.active + 1] = btn
            end
        end
    end
    self:MarkSlotMapDirty()
end

-------------------------------------------------------------------------------
-- Bar background (own child frame behind the buttons)
-------------------------------------------------------------------------------
function AB:StyleBarBackground(key)
    local frame = self.frames[key]
    if not frame then return end
    local d = self:BarDB(key).barBg
    local fd = self:FD(frame)
    if not d.show then
        if fd.bg then fd.bg:Hide() end
        return
    end
    if not fd.bg then
        local bg = CreateFrame("Frame", nil, frame)
        bg:SetFrameLevel(max(frame:GetFrameLevel() - 1, 0))
        bg:EnableMouse(false)
        GUI:CreateBackdrop(bg)
        fd.bg = bg
    end
    local pad = d.padding or 0
    fd.bg:ClearAllPoints()
    fd.bg:SetPoint("TOPLEFT", frame, "TOPLEFT", -pad, pad)
    fd.bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", pad, -pad)
    local c = d.color or { 0, 0, 0 }
    GUI:SetBackdropColor(fd.bg, c[1], c[2], c[3], d.alpha or 0.5)
    GUI:SetBorderSize(fd.bg, d.border and 1 or 0)
    GUI:SetBorderColor(fd.bg, GUI.Theme:Color("border"))
    fd.bg:Show()
end

-------------------------------------------------------------------------------
-- Grid: empty slots + "show while dragging". ACTIONBAR_SHOWGRID / HIDEGRID
-- come in storms (bag sorts): settle for 50 ms, apply only net changes.
-- Pickups can only be placed out of combat, so the protected part is OOC.
-------------------------------------------------------------------------------
local gridWanted, gridApplied, gridTimer = false, false, nil

function AB:ApplyGrid()
    if InCombatLockdown() then
        GUI:RunOOC(function() AB:ApplyGrid() end, "ab-grid")
        return
    end
    -- empty slots are revealed while dragging, in Edit Mode and in Quick Keybind mode
    local on = gridWanted or GUI:IsUnlocked() or self.qkbActive or false
    local dragChanged = (self.dragging or false) ~= gridWanted
    self.dragging = gridWanted
    if on ~= gridApplied then
        gridApplied = on
        for _, info in ipairs(self.BARS) do
            local frame = self.frames[info.key]
            if frame and not info.isPetBar and not info.isStance and self:IsBarEnabled(info.key) then
                frame:SetAttribute("state-grid", on and 1 or 0)
            end
        end
    end
    if dragChanged then
        self:ApplyAllVisibility()
        self:UpdateFadeTargets()
    end
end

function AB:QueueGrid(show)
    gridWanted = show and true or false
    if gridTimer then gridTimer:Cancel() end
    gridTimer = C_Timer.NewTimer(0.05, function()
        gridTimer = nil
        AB:ApplyGrid()
    end)
end

-------------------------------------------------------------------------------
-- Fading: one shared OnUpdate fader, own alpha bookkeeping (never GetAlpha:
-- another addon may have written a secret alpha). SetAlpha only - legal on
-- protected frames in combat.
-------------------------------------------------------------------------------
local fadeAlpha = setmetatable({}, { __mode = "k" })   -- frame -> last alpha we wrote
local fades = {}                                       -- frame -> { from, to, dur, t }
local fader

local function SetAlphaTracked(frame, a)
    fadeAlpha[frame] = a
    frame:SetAlpha(a)
end

local function FadeTo(frame, to, dur)
    local from = fadeAlpha[frame] or 1
    local f = fades[frame]
    if f and f.to == to then return end
    if not f and math.abs(from - to) < 0.005 then
        if fadeAlpha[frame] ~= to then SetAlphaTracked(frame, to) end
        return
    end
    if not dur or dur <= 0 then
        fades[frame] = nil
        SetAlphaTracked(frame, to)
        return
    end
    fades[frame] = { from = from, to = to, dur = dur, t = 0 }
    if not fader then
        fader = CreateFrame("Frame")
        fader:SetScript("OnUpdate", function(self, elapsed)
            local any = false
            for fr, s in pairs(fades) do
                s.t = s.t + elapsed
                local p = min(1, s.t / s.dur)
                p = p * p * (3 - 2 * p)    -- ease in-out
                SetAlphaTracked(fr, s.from + (s.to - s.from) * p)
                if p >= 1 then fades[fr] = nil else any = true end
            end
            if not any then self:Hide() end
        end)
    end
    fader:Show()
end

-- fade targets: [key] = { frame, cfg = function() -> visibility, alpha, mouseover }
AB.fadeTargets = {}
local hovered = {}

local function IsForced()
    return GUI:IsUnlocked() or AB.qkbActive or AB.dragging
end

-- is the cursor over the bar (frame or any shown button) or an open flyout of it?
local function MouseOver(key)
    local t = AB.fadeTargets[key]
    if not t then return false end
    if t.frame:IsVisible() and t.frame:IsMouseOver() then return true end
    local list = AB.buttons[key]
    if list then
        for _, b in ipairs(list) do
            if b:IsVisible() and b:IsMouseOver() then return true end
        end
    end
    local fly = _G.SpellFlyout
    if fly and fly:IsShown() and fly:IsMouseOver() then
        local parent = fly:GetParent()
        if parent and AB:FD(parent).barKey == key then return true end
    end
    return false
end

function AB:RestingAlpha(key)
    local t = self.fadeTargets[key]
    local d = t.cfg()
    if IsForced() then return 1 end
    if d.visibility == "mouseover" then
        if d.mouseover.showInCombat and InCombatLockdown() then return d.alpha or 1 end
        return d.mouseover.fadeAlpha or 0
    end
    return d.alpha or 1
end

function AB:EvaluateFade(key)
    local t = self.fadeTargets[key]
    if not t then return end
    local d = t.cfg()
    local target = self:RestingAlpha(key)
    local fadingIn = false
    if d.visibility == "mouseover" and not IsForced() then
        local over = hovered[key]
        if not over and self:Global().linkMouseover then
            for k, v in pairs(hovered) do
                if v and self.fadeTargets[k] and self.fadeTargets[k].cfg().visibility == "mouseover" then over = true break end
            end
        end
        if over then
            target = d.alpha or 1
            fadingIn = true
        end
    end
    local mo = d.mouseover or {}
    FadeTo(t.frame, target, fadingIn and (mo.fadeIn or 0.15) or (mo.fadeOut or 0.3))
end

function AB:EvaluateAllFades()
    for key in pairs(self.fadeTargets) do self:EvaluateFade(key) end
end

-- hover edges: Enter fades in at once; Leave arms one coalesced timer per
-- bar and re-checks the ground truth (bar / button enter-leave interleave)
local leaveTimers = {}
function AB:OnBarHover(key)
    local t = self.fadeTargets[key]
    if not t then return end
    local over = MouseOver(key)
    if over then
        if leaveTimers[key] then leaveTimers[key]:Cancel(); leaveTimers[key] = nil end
        if not hovered[key] then
            hovered[key] = true
            if self:Global().linkMouseover then self:EvaluateAllFades() else self:EvaluateFade(key) end
        end
        return
    end
    if leaveTimers[key] or not hovered[key] then return end
    local delay = (t.cfg().mouseover and t.cfg().mouseover.delay) or 0.5
    leaveTimers[key] = C_Timer.NewTimer(math.max(0.1, delay), function()
        leaveTimers[key] = nil
        if MouseOver(key) then return end
        hovered[key] = nil
        if AB:Global().linkMouseover then AB:EvaluateAllFades() else AB:EvaluateFade(key) end
    end)
end

function AB:OnButtonHover(btn)
    local key = self:FD(btn).barKey
    if key then self:OnBarHover(key) end
end

-- (re)collect fade targets: our bars + micro menu / bag bar (Extra.lua)
function AB:UpdateFadeTargets()
    for _, info in ipairs(self.BARS) do
        local frame = self.frames[info.key]
        if frame then
            local key = info.key
            self.fadeTargets[key] = { frame = frame, cfg = function() return AB:BarDB(key) end }
        end
    end
    if self.BlizzBarFadeTargets then self:BlizzBarFadeTargets() end
    self:EvaluateAllFades()
end

-------------------------------------------------------------------------------
-- Key bindings. One owner frame mirrors Blizzard's binding commands:
--   native  SetOverrideBinding(owner, key, "ACTIONBUTTON3") - default; the
--           engine pairs press / release with the physical key, so empower
--           and hold-to-cast work. The native key fires Blizzard's hidden
--           twin, whose page is kept equal to ours (actionpage mirror).
--   click   SetOverrideBindingClick(owner, key, "GravityUIButtonN") only
--           where native can't express the slot: Bar 9 / 10 (no command),
--           custom-paged bar 1 (icon and cast would diverge) and flyout
--           slots (SpellFlyout anchors to the clicked button).
-- Signature-cached, never dropped in combat (deferred), forced after every
-- loading screen (zoning briefly clears overrides).
-------------------------------------------------------------------------------
local function IsFlyout(btn)
    local a = btn:GetAttribute("action")
    if not a then return false end
    local ok, kind = pcall(GetActionInfo, a)
    if not ok or issecretvalue(kind) then return false end
    return kind == "flyout"
end

function AB:IsHousingEditorActive()
    if not (C_HouseEditor and C_HouseEditor.IsHouseEditorActive) then return false end
    local ok, v = pcall(C_HouseEditor.IsHouseEditorActive)
    return ok and not issecretvalue(v) and v and true or false
end

function AB:UpdateKeybinds(force)
    if not self.isSetup then return end
    if InCombatLockdown() then
        GUI:RunOOC(function() AB:UpdateKeybinds(force) end, "ab-keybinds")
        return
    end
    if not self.bindOwner then self.bindOwner = CreateFrame("Frame", "GravityUIBindOwner", UIParent) end
    if self:IsHousingEditorActive() then return end
    -- Forever: no action queries inside a dual spec switch (runs after it)
    if self.Swapping() then
        self.keybindsAfterSwap = true
        return
    end

    local entries = {}
    local customMain = self:HasCustomPaging()
    for _, info in ipairs(self.BARS) do
        if not info.nativeBind and self:IsBarEnabled(info.key) then
            for i, btn in ipairs(self.buttons[info.key] or {}) do
                local cmd = info.binding .. i
                local click = info.custom or (info.nativeMainBar and customMain) or IsFlyout(btn)
                local k1, k2 = GetBindingKey(cmd)
                for _, key in ipairs({ k1, k2 }) do
                    if key then
                        entries[#entries + 1] = { key = key, click = click, btn = btn:GetName(), cmd = cmd }
                    end
                end
            end
        end
    end
    local sig = {}
    for i, e in ipairs(entries) do sig[i] = e.key .. (e.click and ">" .. e.btn or "=" .. e.cmd) end
    sig = table.concat(sig, ";")

    if force or sig ~= self.bindSig then
        self.bindSig = sig
        ClearOverrideBindings(self.bindOwner)
        for _, e in ipairs(entries) do
            if e.click then
                SetOverrideBindingClick(self.bindOwner, false, e.key, e.btn, "LeftButton")
            else
                SetOverrideBinding(self.bindOwner, false, e.key, e.cmd)
            end
        end
    end
    -- Blizzard's PLAYER_ENTERING_WORLD Update() overwrites pressAndHoldAction:
    -- re-evaluate it on every bar after each bind pass
    self:ReassertEmpower()
end

function AB:ReassertEmpower()
    if InCombatLockdown() then return end
    self.empowerToken = (self.empowerToken or 0) + 1
    for _, info in ipairs(self.BARS) do
        local frame = self.frames[info.key]
        if frame and not info.isPetBar and not info.isStance then
            frame:SetAttribute("state-empower", self.empowerToken)
        end
    end
end

function AB:ClearKeybinds()
    if InCombatLockdown() then return end
    if self.bindOwner then
        ClearOverrideBindings(self.bindOwner)
        self.bindSig = nil
    end
    if self.zoneOwner then ClearOverrideBindings(self.zoneOwner) end
end

-- Cast on key down changed (Blizzard option or ours): push it to the buttons
-- (all built action buttons, also those of currently disabled bars).
-- Coalesced per frame: our setter and CVAR_UPDATE both request it.
local function DoApplyKeyDown()
    GUI:RunOOC(function()
        local down = AB:GetCastOnKeyDown()
        for _, info in ipairs(AB.BARS) do
            if not info.isPetBar and not info.isStance then
                for _, btn in ipairs(AB.buttons[info.key] or {}) do
                    btn:SetAttribute("gui-keydown", down)
                    btn:SetAttribute("useOnKeyDown", down)
                end
            end
        end
        AB:UpdateKeybinds(true)
    end, "ab-keydown")
end

function AB:ApplyKeyDown()
    if AB.Later then AB.Later("keydown", DoApplyKeyDown) else DoApplyKeyDown() end
end

-------------------------------------------------------------------------------
-- Setup (out of combat, once). Called when the profile is loaded (as early
-- as possible) or after combat if the UI was reloaded in combat.
-------------------------------------------------------------------------------
function AB:Setup()
    if self.isSetup then return end
    if InCombatLockdown() then
        GUI:RunOOC(function() AB:Setup() end, "ab-setup")
        return
    end
    -- Forever: no stance reparenting / action queries inside a dual spec switch
    if self.Swapping() then
        self.setupAfterSwap = true
        return
    end
    self:Dispose()
    self.isSetup = true

    for _, info in ipairs(self.BARS) do
        GUI:CreateMover("AB_" .. info.key, info.label, 200, 36, info.pos)
    end
    for _, info in ipairs(self.BARS) do
        self:UpdateBar(info.key)
        if self.EditTabs then GUI:SetMoverSettings("AB_" .. info.key, self:EditTabs(info.key)) end
    end
    self:RebuildActiveList()
    for _, info in ipairs(self.BARS) do
        self:RefreshStyle(info.key)
    end
    self:ApplyPickupLock()
    self:SetupSpecial()
    self:UpdateFadeTargets()
    self:UpdateKeybinds(true)
    self:HookKeyPress()
    self:HookQuickKeybindFrame()
    self:StartDispatcher()
    self:FullRefresh()
end
