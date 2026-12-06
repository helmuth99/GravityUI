-------------------------------------------------------------------------------
-- GravityUI v2 - Cursor & Crosshair: cursor trail
--
-- Design (cheap on purpose):
--   * a ring buffer of recent cursor positions (x, y, time), filled only when
--     the cursor moved at least half a segment spacing - no table is created
--     per frame, all buffers are preallocated number slots
--   * N pooled textures are laid out ALONG that path at equal arc-length
--     steps (spacing = length / N), so the trail looks the same at any frame
--     rate or mouse speed; each point fades by its age (time-based decay)
--     and by its position in the trail (size / opacity start -> end)
--   * it rides the shared cursor driver (C.Track): while the cursor rests
--     and the trail has faded out the driver parks (no OnUpdate), an optional
--     update-rate cap limits re-layouts to 60 / 30 per second
-------------------------------------------------------------------------------
local _, GUI = ...
local C = GUI:GetModule("Cursor")
local DB, Track = C.DB, C.Track

local sqrt, floor, atan2 = math.sqrt, math.floor, math.atan2

local T = C:Part("trail", {})

local MAX_SEG = 40
local CAP = 96                   -- history samples (the walk stops at the first expired one)

local container
local segs = {}                  -- pooled textures
local shown = 0                  -- segs[1..shown] are visible
local hx, hy, ht = {}, {}, {}    -- history ring buffer
local head, count = 0, 0
local lastPX, lastPY = 0, 0      -- last pushed sample
local lastMove = 0               -- time of the last cursor movement
local acc = 0                    -- update-rate cap accumulator
local visible = false            -- feature wanted right now (combat rule)
local suppressed = false         -- hidden while turning the camera

-- settings cache (refreshed by Apply)
local N, spacing, life = 20, 7, 0.35
local s0, s1, a0, a1 = 14, 4, 0.9, 0
local style, mult, mode = "glow", 1.5, "accent"
local cr, cg, cb, cr2, cg2, cb2 = 1, 1, 1, 1, 1, 1
local rainbowSpeed, minStep2, frameTime = 0.5, 9, 0

for i = 1, CAP do hx[i], hy[i], ht[i] = 0, 0, 0 end

local STYLE_TEX = {
    dots    = function() return GUI.Media.tex.circle end,
    glow    = function() return C.TEX.softDot end,
    line    = function() return GUI.Media.tex.white end,
    sparkle = function() return C.TEX.sparkle end,
}
local STYLE_MULT = { dots = 1, glow = 1.6, line = 1, sparkle = 1.9 }

-------------------------------------------------------------------------------
-- Rendering
-------------------------------------------------------------------------------
-- hue 0..1 -> r, g, b (full saturation / value)
local function Hue(h)
    h = (h % 1) * 6
    local i = floor(h)
    local f = h - i
    local q = 1 - f
    if i == 0 then return 1, f, 0 end
    if i == 1 then return q, 1, 0 end
    if i == 2 then return 0, 1, f end
    if i == 3 then return 0, q, 1 end
    if i == 4 then return f, 0, 1 end
    return 1, 0, q
end

local function HideFrom(k)
    for i = k, shown do segs[i]:Hide() end
    if k <= shown then shown = k - 1 end
end

-- k: segment index, (sx, sy) its point, age in seconds, (px, py) the point
-- before it (line style draws from there)
local function Place(k, sx, sy, age, px, py, now)
    local tex = segs[k]
    local f = (N > 1) and (k - 1) / (N - 1) or 0
    local fade = 1 - age / life
    local size = (s0 + (s1 - s0) * f) * mult
    local a = (a0 + (a1 - a0) * f) * fade
    local r, g, b = cr, cg, cb
    if mode == "gradient" then
        r, g, b = cr + (cr2 - cr) * f, cg + (cg2 - cg) * f, cb + (cb2 - cb) * f
    elseif mode == "rainbow" then
        r, g, b = Hue(now * rainbowSpeed + f * 0.85)
    end
    if style == "line" then
        local dx, dy = sx - px, sy - py
        local d = sqrt(dx * dx + dy * dy)
        tex:SetPoint("CENTER", container, "BOTTOMLEFT", (sx + px) * 0.5, (sy + py) * 0.5)
        tex:SetSize(d > 0.5 and d or 0.5, size > 0.5 and size or 0.5)
        tex:SetRotation(atan2(dy, dx))
    else
        tex:SetPoint("CENTER", container, "BOTTOMLEFT", sx, sy)
        tex:SetSize(size > 0.5 and size or 0.5, size > 0.5 and size or 0.5)
        if style == "sparkle" then tex:SetRotation((k * 1.1 + now * 2.5) % 6.2832) end
    end
    tex:SetVertexColor(r, g, b, a > 0 and a or 0)
    if k > shown then
        tex:Show()
        shown = k
    end
end

-- walks the path from the cursor back through the history and places one
-- segment every `spacing` units until N are placed or the points expire
local function Render(x, y, now)
    local k = 0
    local left = count
    local isLine = (style == "line")
    if now - lastMove >= life then
        left = 0                            -- even the newest point has faded
    elseif not isLine then
        k = 1
        Place(1, x, y, now - lastMove, x, y, now)
    end
    local px, py, pt = x, y, lastMove
    local ppx, ppy = x, y
    local walked, target = 0, spacing
    local idx = head
    while left > 0 and k < N do
        local qx, qy, qt = hx[idx], hy[idx], ht[idx]
        local dx, dy = qx - px, qy - py
        local d = sqrt(dx * dx + dy * dy)
        while k < N and walked + d >= target do
            local f = (d > 0) and (target - walked) / d or 1
            local age = now - (pt + (qt - pt) * f)
            if age >= life then
                left = 0
                break
            end
            local sx, sy = px + dx * f, py + dy * f
            k = k + 1
            Place(k, sx, sy, age, ppx, ppy, now)
            ppx, ppy = sx, sy
            target = target + spacing
        end
        walked = walked + d
        px, py, pt = qx, qy, qt
        idx = idx - 1
        if idx < 1 then idx = CAP end
        left = left - 1
    end
    HideFrom(k + 1)
    return k > 0
end

local function Reset()
    count = 0
    HideFrom(1)
end

local function Push(x, y, now)
    head = head % CAP + 1
    hx[head], hy[head], ht[head] = x, y, now
    if count < CAP then count = count + 1 end
    lastPX, lastPY = x, y
end

-- C.Track user: returns busy while something is still visible
local function OnCursor(x, y, moved, elapsed, now)
    if suppressed then return false end
    if moved then
        if now - lastMove > life then count = 0 end    -- start fresh after a rest
        lastMove = now
        local dx, dy = x - lastPX, y - lastPY
        if count == 0 or dx * dx + dy * dy >= minStep2 then Push(x, y, now) end
    end
    if count == 0 and shown == 0 then return false end
    if frameTime > 0 then
        acc = acc + elapsed
        if acc < frameTime and not moved then return shown > 0 end
        if acc < frameTime then return true end
        acc = 0
    end
    return Render(x, y, now)
end

-------------------------------------------------------------------------------
-- Apply / visibility
-------------------------------------------------------------------------------
local function Build()
    if container then return end
    container = CreateFrame("Frame", nil, UIParent)
    container:SetAllPoints(UIParent)
    container:SetFrameStrata("TOOLTIP")
    container:SetFrameLevel(40)
    container:EnableMouse(false)
end

local function Style(db)
    N = math.max(2, math.min(MAX_SEG, floor(db.segments or 20)))
    spacing = math.max(1, (db.length or 140) / N)
    life = math.max(0.05, db.duration or 0.35)
    s0, s1 = db.sizeStart or 14, db.sizeEnd or 4
    a0, a1 = db.alphaStart or 0.9, db.alphaEnd or 0
    style = STYLE_TEX[db.style] and db.style or "glow"
    mult = STYLE_MULT[style] or 1
    mode = db.colorMode or "accent"
    rainbowSpeed = db.rainbowSpeed or 0.5
    local step = spacing * 0.5
    minStep2 = step * step
    local fps = tonumber(db.maxFps) or 0
    frameTime = fps > 0 and 1 / fps or 0
    if mode == "gradient" then
        cr, cg, cb = C.Color("custom", db.color)
        cr2, cg2, cb2 = C.Color("custom", db.color2)
    elseif mode ~= "rainbow" then
        cr, cg, cb = C.Color(mode, db.color)
    end
    local path = STYLE_TEX[style]()
    local blend = db.additive and "ADD" or "BLEND"
    for i = 1, N do
        local tex = segs[i]
        if not tex then
            tex = container:CreateTexture(nil, "ARTWORK")
            tex:Hide()
            segs[i] = tex
        end
        tex:SetTexture(path)
        tex:SetBlendMode(blend)
        tex:SetRotation(0)
    end
    -- extra pooled textures beyond the new count stay hidden
    for i = N + 1, #segs do segs[i]:Hide() end
    if shown > N then shown = N end
end

function T:State()
    local db = DB().trail
    local want = self.active and db.enabled and (db.show ~= "combat" or C.inCombat)
    want = want and true or false
    local sup = want and db.hideMouselook and Track.steering or false
    if sup ~= suppressed then
        suppressed = sup
        if sup then Reset() end
    end
    if want ~= visible then
        visible = want
        if want then
            Reset()
            lastMove = 0
            Track:Add("trail", OnCursor)
        else
            Track:Remove("trail")
            Reset()
        end
    end
    Track:WantSteer("trail", want and db.hideMouselook)
end

-- number of visible segments (debug / tests)
function T:Shown()
    return shown
end

function T:Apply(active)
    local db = DB().trail
    self.active = active and db.enabled and true or false
    if not self.active then
        if container then Reset() end
        visible = false
        suppressed = false
        Track:Remove("trail")
        Track:WantSteer("trail", false)
        return
    end
    Build()
    Style(db)
    Reset()
    self:State()
end
