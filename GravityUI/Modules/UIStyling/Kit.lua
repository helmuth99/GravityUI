-------------------------------------------------------------------------------
-- GravityUI - UI Styling: skin kit
-- Primitives every window skin uses. All of them are methods of the skin
-- object (skin:Box(frame), skin:Button(btn), ...), idempotent (safe to call
-- on every show / theme change) and record what they change, so
-- skin:RestoreTracked() puts the Blizzard look back without a reload.
--
--   skin:Fade(region)                 Blizzard art -> alpha 0 (tracked)
--   skin:KeepFaded(region)            ... and back to 0 whenever Blizzard re-alphas it
--   skin:FadeRegions(frame, opts)     every Blizzard texture of a frame (opts.keep = { region = true },
--                                     opts.layers = { BACKGROUND = true, ... })
--   skin:FadeNineSlice(frame)         frame.NineSlice (+ pieces) / frame-level nine slice pieces
--   skin:StripFrame(frame, opts)      common window art: NineSlice, Bg, TopTileStreaks, portrait,
--                                     Inset art (opts.regions = true: every direct texture too)
--   skin:Box(frame, opts)             flat background + pixel border (+ accent line, title strip,
--                                     shadow). opts: kind = "window" | "panel" | "inset" | "control",
--                                     inset = { l, t, r, b } (UI units, positive = inwards),
--                                     anchor = region to cover instead of the frame,
--                                     accent / title / shadow = bool (window default true),
--                                     child = true (draw on own child frames: for frames that
--                                     refuse new regions), titleHeight = 24
--   skin:Button(btn, opts)            flat button (opts.size = font size, opts.variant = "tab")
--   skin:CloseButton(btn)             flat "x"
--   skin:Tab(tab)                     flat tab with accent underline when selected
--   skin:EditBox(eb, opts)            flat input field
--   skin:Dropdown(dd)                 flat WowStyle dropdown button
--   skin:ScrollBar(sb)                flat minimal / trim scroll bar
--   skin:CheckBox(cb)                 flat check box
--   skin:StatusBar(bar, opts)         global bar style (opts.box = true: background + border)
--   skin:Icon(tex, opts)              cropped icon with pixel border (opts.parent for the border);
--                                     re-cropped after Blizzard resets the tex coords
--   skin:IconBorderColor(tex, ...)
--   skin:ItemButton(btn, opts)        item slot: cropped icon, quality colored border
--                                     (opts.icon, opts.zoom, opts.keepNormal)
--   skin:PageButton(btn, prev, opts)  prev / next arrows: flat box + own chevron
--   skin:Glyph(btn, "max"|"min")      maximize / minimize buttons
--   skin:Own(tex, ...)                own extra textures, hidden by RestoreTracked
--   skin:Unfade(region)               original alpha of one faded region
--   skin:LightenText(fs, threshold)   dark parchment ink -> theme text color (tracked)
--   skin:Text(fs, opts)               theme font (opts.size, opts.outline, opts.color = {r,g,b})
--   skin:Title(fs)                    window title: theme font, override text color
--   skin:HookScript(frame, script, fn)   once per skin + frame; fn(frame, ...) only while active
--   skin:SecureHook(obj, method, fn)     hooksecurefunc once per skin + object; same guard
--   skin:EachRow(scrollBox, fn)          fn(row) for every row now and after every update
--   skin:OnRestore(fn)                   extra undo step for skin:RestoreTracked()
--   skin:Pixel(frame)                    one physical pixel in UI units
--
-- Nothing is written onto Blizzard objects: own regions are created on the
-- frames, all state lives in weak tables keyed by the Blizzard object.
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
if not US then return end

local U = GUI.Utils
local T = GUI.Theme
local Skin = US.SkinMethods

local pcall, type, pairs, ipairs, select = pcall, type, pairs, ipairs, select
local issecretvalue = issecretvalue or function() return false end
local max = math.max

local WHITE = GUI.Media.tex.white

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function Usable(obj)
    if type(obj) ~= "table" or type(obj.IsForbidden) ~= "function" then return false end
    local ok, forbidden = pcall(obj.IsForbidden, obj)
    return ok and not forbidden
end
US.Usable = Usable

local function Num(v, fallback)
    if type(v) ~= "number" or issecretvalue(v) then return fallback end
    return v
end

-- Regions handed out by Blizzard's menu compositor get a function __index
-- and stubs for the methods it forbids (SetFont, ...): calling a stub reports
-- an error through the error handler (pcall does not catch it). Method()
-- returns the method only while it is the engine's own one.
local probe = CreateFrame("Frame")
local function IndexOf(o)
    local m = o and getmetatable(o)
    return type(m) == "table" and m.__index or nil
end
local BASES = { IndexOf(probe), IndexOf(probe:CreateTexture()), IndexOf(probe:CreateFontString()) }
-- the compositor reports a forbidden key already when it is READ (its
-- function __index calls the error handler; pcall does not stop that):
-- never index these on a region with a function __index
local FORBIDDEN_READ = { SetFont = true, SetFontObject = true, SetFontHeight = true,
                         -- frames of the compositor (menus, menu elements)
                         SetForbidden = true, CreateTexture = true, CreateMaskTexture = true,
                         CreateFontString = true, CreateAnimationGroup = true, CreateLine = true }

-- region / frame handed out by the menu compositor (function __index)
local function Composed(obj)
    local mt = obj and getmetatable(obj)
    return type(mt) == "table" and type(mt.__index) == "function"
end
US.Composed = Composed
local function Method(obj, method)
    if not obj then return nil end
    local mt0 = getmetatable(obj)
    if FORBIDDEN_READ[method] and type(mt0) == "table" and type(mt0.__index) == "function" then return nil end
    local ok, fn = pcall(function() return obj[method] end)
    if not ok or type(fn) ~= "function" then return nil end
    local mt = getmetatable(obj)
    if type(mt) == "table" and type(mt.__index) == "function" then
        for _, base in ipairs(BASES) do
            if type(base) == "table" and base[method] == fn then return fn end
        end
        return nil
    end
    return fn
end
US.Method = Method

-- guarded method call: ok, results... (false when forbidden or failing)
local function Call(obj, method, ...)
    local fn = Method(obj, method)
    if not fn then return false end
    return pcall(fn, obj, ...)
end
US.SafeCall = Call

local own = U.WeakTable()       -- textures / frames created by the kit (never faded)
US.own = own

local function NewTex(parent, layer, sub)
    local t = parent:CreateTexture(nil, layer, nil, sub)
    t:SetTexture(WHITE)
    t:SetSnapToPixelGrid(false)
    t:SetTexelSnappingBias(0)
    own[t] = true
    return t
end
US.NewTex = NewTex

function Skin:Pixel(frame)
    return GUI:Pixel(frame)
end

function Skin:Safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then US.Report(err) end
    return ok
end

-- per-skin change log
local function Track(skin)
    local t = rawget(skin, "_track")
    if not t then
        t = {
            faded = U.WeakTable(), fonts = U.WeakTable(), colors = U.WeakTable(), fontObjects = U.WeakTable(),
            bars = U.WeakTable(), coords = U.WeakTable(), boxes = U.WeakTable(), shown = U.WeakTable(),
            undo = {},
        }
        rawset(skin, "_track", t)
    end
    return t
end

local function WinDB(skin)
    return skin.DB and skin:DB() or nil
end

-- own extra textures (crosses, chevrons, underlines, ...): hidden on restore
local function Mark(skin, ...)
    local t = Track(skin)
    for i = 1, select("#", ...) do
        local tex = select(i, ...)
        if tex then t.shown[tex] = true end
    end
end

-------------------------------------------------------------------------------
-- Fading Blizzard art
-------------------------------------------------------------------------------
function Skin:Fade(region)
    if not Usable(region) or own[region] then return end
    local t = Track(self)
    if t.faded[region] == nil then
        local ok, a = Call(region, "GetAlpha")
        t.faded[region] = Num(ok and a, 1)
    end
    Call(region, "SetAlpha", 0)
end

-- region whose alpha Blizzard changes later (state textures, highlights)
local keepHooked = U.WeakTable()     -- region -> { [skin] = true }
local keepGuard = false
function Skin:KeepFaded(region)
    if not Usable(region) or own[region] then return end
    self:Fade(region)
    if not Method(region, "SetAlpha") then return end
    local list = keepHooked[region]
    if not list then
        list = {}
        keepHooked[region] = list
        hooksecurefunc(region, "SetAlpha", function(r, a)
            if keepGuard or type(a) ~= "number" or issecretvalue(a) or a <= 0 then return end
            for skin in pairs(list) do
                if skin:IsActive() then
                    keepGuard = true
                    r:SetAlpha(0)
                    keepGuard = false
                    return
                end
            end
        end)
    end
    list[self] = true
end

local function IsTexture(region)
    local ok, kind = Call(region, "GetObjectType")
    return ok and kind == "Texture"
end

-- opts.keep = { [region] = true }, opts.layers = { ARTWORK = true, ... } (default: all but HIGHLIGHT)
function Skin:FadeRegions(frame, opts)
    if not Usable(frame) then return end
    opts = opts or {}
    local regions = { frame:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r and IsTexture(r) and not own[r] and not (opts.keep and opts.keep[r]) then
            local _, layer = Call(r, "GetDrawLayer")
            local ok = opts.layers and opts.layers[layer] or (not opts.layers and (layer ~= "HIGHLIGHT" or opts.highlight))
            if ok then
                if opts.keepFaded then self:KeepFaded(r) else self:Fade(r) end
            end
        end
    end
end

local NINE = { "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
               "TopEdge", "BottomEdge", "LeftEdge", "RightEdge", "Center" }

function Skin:FadeNineSlice(frame)
    if not Usable(frame) then return end
    local ns = frame.NineSlice
    if Usable(ns) then
        self:Fade(ns)
        for _, k in ipairs(NINE) do if ns[k] then self:Fade(ns[k]) end end
    end
    -- nine slice laid out straight onto the frame
    for _, k in ipairs(NINE) do
        local r = frame[k]
        if type(r) == "table" and r.GetObjectType and IsTexture(r) then self:Fade(r) end
    end
end

local STRIP_KEYS = { "Bg", "Background", "BG", "TopTileStreaks", "Border", "BorderFrame", "PortraitContainer",
                     "portrait", "Portrait", "PortraitFrame", "PortraitOverlay", "TitleBg", "DialogBG",
                     "TopLeftCorner", "TopRightCorner", "BotLeftCorner", "BotRightCorner", "BackgroundOverlay" }

-- common Blizzard window art (PortraitFrame / ButtonFrame / dialog templates)
function Skin:StripFrame(frame, opts)
    if not Usable(frame) then return end
    opts = opts or {}
    self:FadeNineSlice(frame)
    for _, k in ipairs(STRIP_KEYS) do
        local r = frame[k]
        if type(r) == "table" and r.SetAlpha and not own[r] and not (opts.keep and opts.keep[r]) then self:Fade(r) end
    end
    local inset = frame.Inset
    if Usable(inset) and opts.inset ~= false then
        self:FadeNineSlice(inset)
        if inset.Bg then self:Fade(inset.Bg) end
        self:FadeRegions(inset)
        if opts.insetBox ~= false then self:Box(inset, { kind = "inset" }) end
    end
    if opts.regions then self:FadeRegions(frame, opts) end
end

-------------------------------------------------------------------------------
-- Box: flat background, pixel border, accent line, title strip, shadow
-------------------------------------------------------------------------------
local boxes = U.WeakTable()   -- frame -> box

local function BoxColors(skin, kind)
    local win = WinDB(skin)
    if kind == "window" then
        local br, bg, bb, ba, bs = US:Border(win)
        local r, g, b, a = US:Background(win)
        return r, g, b, a, br, bg, bb, ba, bs
    elseif kind == "panel" then
        local r, g, b = T:Color("panel")
        local br, bgc, bb, ba = T:Color("border")
        local _, _, _, _, bs = US:Border(win)
        return r, g, b, 0.55, br, bgc, bb, ba * 0.8, (bs > 0) and 1 or 0
    elseif kind == "inset" then
        local br, bgc, bb = T:Color("border")
        local _, _, _, _, bs = US:Border(win)
        return 0, 0, 0, 0.25, br, bgc, bb, 0.6, (bs > 0) and 1 or 0
    elseif kind == "thumb" then
        local r, g, b = T:Color("panelLight")
        return r, g, b, 1, 0, 0, 0, 1, 1
    elseif kind == "track" then
        return 0, 0, 0, 0.35, 0, 0, 0, 0, 0
    elseif kind == "border" then
        local br, bgc, bb, ba, bs = US:Border(win)
        return 0, 0, 0, 0, br, bgc, bb, ba, bs
    end
    -- control (buttons, fields)
    local r, g, b = T:Color("panelLight")
    local br, bgc, bb, ba = T:Color("border")
    return r, g, b, 0.95, br, bgc, bb, ba, 1
end

local function Holder(frame, level)
    local f = CreateFrame("Frame", nil, frame)
    own[f] = true
    f:SetAllPoints(frame)
    f:SetFrameLevel(math.max(0, (frame:GetFrameLevel() or 1) + level))
    f:EnableMouse(false)
    return f
end

local function CreateBox(frame, opts)
    local box = { frame = frame, border = {} }
    local under, over = frame, frame
    if opts.child then
        under = Holder(frame, -1)
        over = Holder(frame, 4)
        box.under, box.over = under, over
    end
    box.shadow = under:CreateTexture(nil, "BACKGROUND", nil, -8)
    own[box.shadow] = true
    box.shadow:SetTexture(GUI.Media.tex.shadow)
    box.shadow:SetTextureSliceMargins(16, 16, 16, 16)
    box.shadow:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
    box.bg = NewTex(under, "BACKGROUND", -7)
    box.title = NewTex(under, "BACKGROUND", -6)
    for _, k in ipairs({ "t", "b", "l", "r" }) do box.border[k] = NewTex(over, "BORDER", 7) end
    box.accent = NewTex(over, "OVERLAY", 7)
    return box
end

local function Points(tex, target, l, t, r, b)
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", target, "TOPLEFT", l, -t)
    tex:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", -r, b)
end

local function LayoutBox(box, frame, opts, size)
    local target = opts.anchor or frame
    local ins = opts.inset or {}
    local l, t, r, b = ins[1] or 0, ins[2] or 0, ins[3] or 0, ins[4] or 0
    local px = GUI:Pixel(frame)
    local bw = px * (size or 1)
    Points(box.bg, target, l, t, r, b)
    local B = box.border
    B.t:ClearAllPoints(); B.t:SetPoint("TOPLEFT", target, "TOPLEFT", l, -t); B.t:SetPoint("TOPRIGHT", target, "TOPRIGHT", -r, -t); B.t:SetHeight(bw)
    B.b:ClearAllPoints(); B.b:SetPoint("BOTTOMLEFT", target, "BOTTOMLEFT", l, b); B.b:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", -r, b); B.b:SetHeight(bw)
    B.l:ClearAllPoints(); B.l:SetPoint("TOPLEFT", target, "TOPLEFT", l, -t - bw); B.l:SetPoint("BOTTOMLEFT", target, "BOTTOMLEFT", l, b + bw); B.l:SetWidth(bw)
    B.r:ClearAllPoints(); B.r:SetPoint("TOPRIGHT", target, "TOPRIGHT", -r, -t - bw); B.r:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", -r, b + bw); B.r:SetWidth(bw)
    local inner = (size or 0) > 0 and bw or 0
    box.accent:ClearAllPoints()
    box.accent:SetPoint("TOPLEFT", target, "TOPLEFT", l + inner, -t - inner)
    box.accent:SetPoint("TOPRIGHT", target, "TOPRIGHT", -r - inner, -t - inner)
    box.title:ClearAllPoints()
    box.title:SetPoint("TOPLEFT", target, "TOPLEFT", l + inner, -t - inner)
    box.title:SetPoint("TOPRIGHT", target, "TOPRIGHT", -r - inner, -t - inner)
    box.title:SetHeight(opts.titleHeight or 24)
    box.shadow:ClearAllPoints()
    box.shadow:SetPoint("TOPLEFT", target, "TOPLEFT", l - 8, -t + 8)
    box.shadow:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", -r + 8, b - 8)
end

local ROUND = GUI.mediaPath .. "Textures\\Round\\"

-- corner radius of window boxes (own textures only, masked): 0 or 2..16 (even)
local function Radius(kind, opts)
    if kind ~= "window" or opts.square then return 0 end
    local r = math.floor(((US:DB().radius or 0) + 1) / 2) * 2
    if r < 2 then return 0 end
    return math.min(16, r)
end

local function Round(box, frame, opts, rad, size, br, bgc, bb, ba)
    local under, over = box.under or frame, box.over or frame
    if rad <= 0 then
        if box.masked then
            pcall(box.bg.RemoveMaskTexture, box.bg, box.mask)
            pcall(box.title.RemoveMaskTexture, box.title, box.mask)
            box.masked = false
        end
        if box.ring then box.ring:Hide() end
        return false
    end
    local ok = pcall(function()
        if not box.mask then
            box.mask = under:CreateMaskTexture(nil, "BACKGROUND")
            box.ring = NewTex(over, "BORDER", 7)
            box.ringMask = over:CreateMaskTexture(nil, "BORDER")
            box.ring:AddMaskTexture(box.ringMask)
        end
        local target = opts.anchor or frame
        local ins = opts.inset or {}
        local l, t, r, b = ins[1] or 0, ins[2] or 0, ins[3] or 0, ins[4] or 0
        for _, m in ipairs({ box.mask, box.ringMask, box.ring }) do Points(m, target, l, t, r, b) end
        box.mask:SetTexture(ROUND .. "fill_" .. rad, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        box.mask:SetTextureSliceMargins(rad + 1, rad + 1, rad + 1, rad + 1)
        box.mask:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
        local thick = (size or 1) >= 2 and 2 or 1
        box.ringMask:SetTexture(ROUND .. "ring" .. thick .. "_" .. rad, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        box.ringMask:SetTextureSliceMargins(rad + 1, rad + 1, rad + 1, rad + 1)
        box.ringMask:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
        if not box.masked then
            box.bg:AddMaskTexture(box.mask)
            box.title:AddMaskTexture(box.mask)
            box.masked = true
        end
    end)
    if not ok then return false end
    box.ring:SetVertexColor(br, bgc, bb, ba)
    box.ring:SetShown((size or 0) > 0)
    return true
end

function Skin:Box(frame, opts)
    if not Usable(frame) then return nil end
    opts = opts or {}
    local kind = opts.kind or "window"
    local box = boxes[frame]
    if not box then
        -- compositor frames (menus) refuse new regions: draw on own child frames
        if Composed(frame) then opts.child = true end
        local ok, res = pcall(CreateBox, frame, opts)
        if not ok then
            -- frame refuses new regions (e.g. an open menu): draw on own child frames
            if not opts.child then
                opts.child = true
                ok, res = pcall(CreateBox, frame, opts)
            end
            if not ok then US.Report(res) return nil end
        end
        box = res
        boxes[frame] = box
    end
    box.opts = opts
    -- own child frames follow the frame's current level (pooled frames such
    -- as menus come back with other levels: the background must stay below
    -- the frame's children, the border above)
    if box.under then
        local ok, lvl = pcall(frame.GetFrameLevel, frame)
        lvl = Num(ok and lvl, 1)
        box.under:SetFrameLevel(math.max(0, lvl - 1))
        box.over:SetFrameLevel(lvl + 4)
    end
    Track(self).boxes[frame] = box
    local r, g, b, a, br, bgc, bb, ba, bs = BoxColors(self, kind)
    if opts.bg == false then a = 0 end
    if opts.alpha then a = opts.alpha end
    LayoutBox(box, frame, opts, bs)
    box.bg:SetVertexColor(r, g, b, a)
    box.bg:Show()
    local rad = Radius(kind, opts)
    local rounded = Round(box, frame, opts, rad, bs, br, bgc, bb, ba)
    for _, tex in pairs(box.border) do
        tex:SetVertexColor(br, bgc, bb, ba)
        tex:SetShown(bs > 0 and not rounded)
    end
    if rounded then
        -- keep the accent line inside the rounded corners
        local target = opts.anchor or frame
        local ins = opts.inset or {}
        local px = GUI:Pixel(frame) * math.max(1, bs)
        box.accent:ClearAllPoints()
        box.accent:SetPoint("TOPLEFT", target, "TOPLEFT", (ins[1] or 0) + rad, -(ins[2] or 0) - px)
        box.accent:SetPoint("TOPRIGHT", target, "TOPRIGHT", -(ins[3] or 0) - rad, -(ins[2] or 0) - px)
    end
    local isWindow = kind == "window"
    local win = WinDB(self)
    local wantAccent = opts.accent
    if wantAccent == nil then wantAccent = isWindow end
    local show, ar, ag, ab, asize = US:AccentBar(win)
    if wantAccent and show then
        box.accent:SetHeight(GUI:Pixel(frame) * (asize or 2))
        box.accent:SetVertexColor(ar, ag, ab, 1)
        box.accent:Show()
    else
        box.accent:Hide()
    end
    local wantTitle = opts.title
    if wantTitle == nil then wantTitle = isWindow end
    if wantTitle and US:TitleBar(win) then
        box.title:SetVertexColor(0, 0, 0, 0.35)
        box.title:Show()
    else
        box.title:Hide()
    end
    local wantShadow = opts.shadow
    if wantShadow == nil then wantShadow = isWindow end
    if wantShadow and US:Shadow(win) and T:Get().shadows ~= false then
        box.shadow:SetVertexColor(0, 0, 0, 0.55)
        box.shadow:Show()
    else
        box.shadow:Hide()
    end
    if box.under then box.under:Show() end
    if box.over then box.over:Show() end
    return box
end

function Skin:GetBox(frame) return boxes[frame] end

-- recolor a box border (hover / quality)
function Skin:BoxBorder(frame, r, g, b, a)
    local box = boxes[frame]
    if not box then return end
    for _, tex in pairs(box.border) do tex:SetVertexColor(r, g, b, a or 1) end
end

local function HideBox(box)
    box.bg:Hide(); box.title:Hide(); box.accent:Hide(); box.shadow:Hide()
    if box.ring then box.ring:Hide() end
    for _, tex in pairs(box.border) do tex:Hide() end
    if box.under then box.under:Hide() end
    if box.over then box.over:Hide() end
    if box.extra then for _, tex in pairs(box.extra) do tex:Hide() end end
end

-------------------------------------------------------------------------------
-- Fonts
-------------------------------------------------------------------------------
local function FontInfo(fs)
    local ok, path, size, flags = Call(fs, "GetFont")
    if not ok or type(path) ~= "string" then return nil end
    return path, Num(size, 12), flags or ""
end

function Skin:Text(fs, opts)
    if not Usable(fs) or not Method(fs, "SetFont") then return end
    opts = opts or {}
    local t = Track(self)
    local path, size, flags = FontInfo(fs)
    if t.fonts[fs] == nil and path then t.fonts[fs] = { path, size, flags } end
    local orig = t.fonts[fs]
    local db = US:DB().fonts
    if db.enabled and opts.font ~= false then
        local outline = opts.outline
        if outline == nil then outline = orig and orig[3] or "" end
        local p, s, f = US:FontPath(opts.size or (orig and orig[2]) or size or 12, outline)
        pcall(fs.SetFont, fs, p, s, f)
        if not fs:GetFont() then pcall(fs.SetFont, fs, STANDARD_TEXT_FONT, s, f) end
    elseif orig then
        pcall(fs.SetFont, fs, orig[1], orig[2], orig[3])
    end
    local c = opts.color
    if c then
        if t.colors[fs] == nil then
            local ok, r, g, b, a = Call(fs, "GetTextColor")
            if ok then t.colors[fs] = { r, g, b, a } end
        end
        Call(fs, "SetTextColor", c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
    elseif t.colors[fs] then
        -- an override was turned off: back to the game's color
        local o = t.colors[fs]
        pcall(fs.SetTextColor, fs, o[1], o[2], o[3], o[4])
        t.colors[fs] = nil
    end
end

function Skin:Title(fs, opts)
    if not Usable(fs) then return end
    opts = opts or {}
    local r, g, b, a = US:TextColor(WinDB(self))
    if r then opts.color = { r, g, b, a } end
    self:Text(fs, opts)
end

-- named font objects for buttons (Blizzard re-applies a button's font
-- objects on every state change, so plain SetFont would not stick)
local fontObjects = {}
local function FontObject(size, state, r, g, b)
    size = math.floor((size or 12) + 0.5)
    local key = ("%d_%s_%s"):format(size, state, U.ToHex(r, g, b))
    local fo = fontObjects[key]
    if not fo then
        fo = CreateFont("GravityUISkin_" .. key)
        fontObjects[key] = fo
    end
    fo.guiSize, fo.guiColor = size, { r, g, b }     -- own font object, not a Blizzard one
    local p, s, f = US:FontPath(size, "")
    fo:SetFont(p, s, f)
    fo:SetTextColor(r, g, b)
    fo:SetShadowColor(0, 0, 0, 0.85)
    fo:SetShadowOffset(1, -1)
    return fo
end

-- theme font changed: refresh every font object in place
function US:RefreshFontObjects()
    for _, fo in pairs(fontObjects) do
        local p, s, f = US:FontPath(fo.guiSize or 12, "")
        fo:SetFont(p, s, f)
    end
end

function Skin:ButtonFonts(btn, size, variant)
    if not (Usable(btn) and btn.SetNormalFontObject) then return end
    if not US:DB().fonts.enabled then return end
    local t = Track(self)
    if t.fontObjects[btn] == nil then
        t.fontObjects[btn] = { btn:GetNormalFontObject(), btn:GetHighlightFontObject(), btn:GetDisabledFontObject() }
    end
    local fs = btn:GetFontString()
    local cur = size
    if not cur and fs then
        local _, s = FontInfo(fs)
        cur = s
    end
    cur = cur or 12
    local tr, tg, tb = US:TextColor(WinDB(self))
    local nr, ng, nb = tr or 0.93, tg or 0.935, tb or 0.95
    if variant == "tab" then
        local dr, dg, db = T:Color("textDim")
        btn:SetNormalFontObject(FontObject(cur, "tn", dr, dg, db))
        btn:SetHighlightFontObject(FontObject(cur, "th", 1, 1, 1))
        btn:SetDisabledFontObject(FontObject(cur, "td", nr, ng, nb))
    else
        btn:SetNormalFontObject(FontObject(cur, "n", nr, ng, nb))
        btn:SetHighlightFontObject(FontObject(cur, "h", 1, 1, 1))
        btn:SetDisabledFontObject(FontObject(cur, "d", 0.45, 0.45, 0.47))
    end
end

-------------------------------------------------------------------------------
-- Hooks (installed once; the callback only runs while the skin is active)
-------------------------------------------------------------------------------
local scriptHooks = U.WeakTable()   -- frame -> { [skinKey .. script .. id] = current fn }
-- id (optional): stable name of the hook. With an id the latest fn replaces
-- the previous one (closures created on every apply do not stack up);
-- without it every distinct function is hooked once.
function Skin:HookScript(frame, script, fn, id)
    if not Usable(frame) then return end
    local list = scriptHooks[frame]
    if not list then
        list = {}
        scriptHooks[frame] = list
    end
    local key = self.key .. ":" .. script .. ":" .. (id or tostring(fn))
    local known = list[key] ~= nil
    list[key] = fn
    if known then return end
    local skin = self
    frame:HookScript(script, function(...)
        local cur = list[key]
        if cur and skin:IsActive() then skin:Safe(cur, ...) end
    end)
end

local secureHooks = setmetatable({}, { __mode = "k" })   -- obj -> { [key] = current fn }
function Skin:SecureHook(obj, method, fn, id)
    if type(obj) == "string" then
        -- global function: SecureHook("FuncName", fn, id)
        fn, id = method, fn
        local key = self.key .. ":" .. obj .. ":" .. (id or tostring(fn))
        local list = secureHooks[_G] or {}
        secureHooks[_G] = list
        if type(_G[obj]) ~= "function" then return end
        local known = list[key] ~= nil
        list[key] = fn
        if known then return end
        local skin = self
        hooksecurefunc(obj, function(...)
            local cur = list[key]
            if cur and skin:IsActive() then skin:Safe(cur, ...) end
        end)
        return
    end
    if type(obj) ~= "table" or type(obj[method]) ~= "function" then return end
    local list = secureHooks[obj]
    if not list then
        list = {}
        secureHooks[obj] = list
    end
    local key = self.key .. ":" .. method .. ":" .. (id or tostring(fn))
    local known = list[key] ~= nil
    list[key] = fn
    if known then return end
    local skin = self
    hooksecurefunc(obj, method, function(...)
        local cur = list[key]
        if cur and skin:IsActive() then skin:Safe(cur, ...) end
    end)
end

-- ScrollBox rows: now and after every update (rows are pooled: fn must be
-- idempotent). One hook per skin + box; the latest fn is used.
function Skin:EachRow(box, fn)
    if not Usable(box) or type(box.ForEachFrame) ~= "function" then return end
    local skin = self
    local function Run(b)
        pcall(b.ForEachFrame, b, function(row) if Usable(row) then skin:Safe(fn, row) end end)
    end
    self:SecureHook(box, "Update", Run, "EachRow")
    Run(box)
end

-- own extra textures / frames of a skin: hidden by RestoreTracked
function Skin:Own(...)
    Mark(self, ...)
end

-- give one faded region its original alpha back (live switchable art options)
function Skin:Unfade(region)
    local t = rawget(self, "_track")
    if not (t and region) then return end
    local a = t.faded[region]
    if a == nil then return end
    t.faded[region] = nil
    if Usable(region) then Call(region, "SetAlpha", a) end
end

-- dark parchment ink -> theme text color (tracked: restored by RestoreTracked).
-- Only texts whose brightest channel is below `threshold` (default 0.42).
function Skin:LightenText(fs, threshold)
    if not Usable(fs) then return end
    local t = Track(self)
    local ok, r, g, b, a = Call(fs, "GetTextColor")
    if not ok then return end
    r, g, b = Num(r, 1), Num(g, 1), Num(b, 1)
    local orig = t.colors[fs]
    if not orig then
        if math.max(r, g, b) >= (threshold or 0.42) then return end
        t.colors[fs] = { r, g, b, Num(a, 1) }
    end
    local tr, tg, tb = US:TextColor(WinDB(self))
    if not tr then tr, tg, tb = T:Color("text") end
    Call(fs, "SetTextColor", tr, tg, tb, 1)
end

function Skin:OnRestore(fn)
    local t = Track(self)
    t.undo[#t.undo + 1] = fn
end

-------------------------------------------------------------------------------
-- Controls
-------------------------------------------------------------------------------
local BUTTON_ART = { "Left", "Middle", "Right", "Center", "LeftSeparator", "RightSeparator", "TopLeft", "TopRight",
                     "BottomLeft", "BottomRight", "TopMiddle", "BottomMiddle", "MiddleLeft", "MiddleRight",
                     "MiddleMiddle", "Background", "Flash" }

local hoverHooked = U.WeakTable()
local function HoverBorder(skin, frame)
    if hoverHooked[frame] then return end
    hoverHooked[frame] = true
    frame:HookScript("OnEnter", function(f)
        if not skin:IsActive() or not boxes[f] then return end
        local enabled = not f.IsEnabled or f:IsEnabled()
        if enabled then skin:BoxBorder(f, T:Accent()) end
    end)
    frame:HookScript("OnLeave", function(f)
        if not skin:IsActive() or not boxes[f] then return end
        local kind = (boxes[f].opts or {}).kind or "control"
        local _, _, _, _, br, bg, bb, ba = BoxColors(skin, kind)
        skin:BoxBorder(f, br, bg, bb, ba)
    end)
end

local function FadeButtonTextures(skin, btn)
    for _, k in ipairs(BUTTON_ART) do
        local r = btn[k]
        if type(r) == "table" and r.SetAlpha and not own[r] and IsTexture(r) then skin:KeepFaded(r) end
    end
    for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
        local fn = btn[getter]
        if fn then
            local ok, tex = pcall(fn, btn)
            if ok and tex then skin:KeepFaded(tex) end
        end
    end
end

-- opts: size (font size), variant ("tab"), inset = { l, t, r, b }, noFont = true
function Skin:Button(btn, opts)
    if not Usable(btn) then return end
    opts = opts or {}
    FadeButtonTextures(self, btn)
    self:Box(btn, { kind = "control", inset = opts.inset })
    HoverBorder(self, btn)
    if not opts.noFont then self:ButtonFonts(btn, opts.size, opts.variant) end
end

-- flat "x" close button
local crosses = U.WeakTable()
function Skin:CloseButton(btn, opts)
    if not Usable(btn) then return end
    opts = opts or {}
    FadeButtonTextures(self, btn)
    local x = crosses[btn]
    if not x then
        x = { NewTex(btn, "OVERLAY", 7), NewTex(btn, "OVERLAY", 7) }
        x[1]:SetRotation(math.rad(45)); x[2]:SetRotation(math.rad(-45))
        crosses[btn] = x
        local skin = self
        btn:HookScript("OnEnter", function()
            if skin:IsActive() then
                local r, g, b = T:Accent()
                x[1]:SetVertexColor(r, g, b, 1); x[2]:SetVertexColor(r, g, b, 1)
            end
        end)
        btn:HookScript("OnLeave", function()
            if skin:IsActive() then
                local r, g, b = T:Color("text")
                x[1]:SetVertexColor(r, g, b, 1); x[2]:SetVertexColor(r, g, b, 1)
            end
        end)
    end
    Mark(self, x[1], x[2])
    -- clickable where the "x" is drawn (a few pixels around it) and above the
    -- window's other parts (title / header frames on the same level must not
    -- take the top half of the button)
    if not (InCombatLockdown() and btn.IsProtected and btn:IsProtected()) then
        pcall(btn.SetHitRectInsets, btn, -4, -4, -4, -4)
        local parent = btn:GetParent()
        local okP, pl = pcall(function() return parent and parent:GetFrameLevel() end)
        local okB, bl = pcall(btn.GetFrameLevel, btn)
        if okP and okB and type(pl) == "number" and type(bl) == "number" then
            local want = math.max(bl, pl + 20)
            local tc = parent and parent.TitleContainer
            if type(tc) == "table" and tc.GetFrameLevel then
                local okT, tl = pcall(tc.GetFrameLevel, tc)
                if okT and type(tl) == "number" then want = math.max(want, tl + 2) end
            end
            if want ~= bl then pcall(btn.SetFrameLevel, btn, want) end
        end
    end
    local s = opts.size or 12
    local px = GUI:Pixel(btn)
    for _, tex in ipairs(x) do
        tex:SetSize(s, max(px * 2, 1.2))
        tex:ClearAllPoints()
        tex:SetPoint("CENTER", btn, "CENTER", opts.x or 0, opts.y or 0)
        tex:SetVertexColor(T:Color("text"))
        tex:Show()
    end
end

-- tabs: PanelTabButtonTemplate (Left/Middle/Right[Active|Highlight]) and TabSystem tabs
local TAB_ART = { "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive", "LeftHighlight",
                  "MiddleHighlight", "RightHighlight", "LeftDisabled", "MiddleDisabled", "RightDisabled" }
local underlines = U.WeakTable()
local tabSkins = U.WeakTable()     -- tab -> { skin, size }

-- PanelTemplates_SelectTab / DeselectTab put Blizzard's font objects back
local tabHooks = false
local function HookTabTemplates()
    if tabHooks then return end
    tabHooks = true
    local function Again(tab)
        local e = tab and tabSkins[tab]
        if e and e.skin:IsActive() then
            e.skin:ButtonFonts(tab, e.size, "tab")
            e.skin:UpdateTab(tab)
        end
    end
    for _, name in ipairs({ "PanelTemplates_SelectTab", "PanelTemplates_DeselectTab" }) do
        if type(_G[name]) == "function" then hooksecurefunc(name, Again) end
    end
end

local function TabSelected(tab)
    if tab.isSelected ~= nil then return tab.isSelected and true or false end
    if tab.IsEnabled then return not tab:IsEnabled() end
    return false
end

function Skin:UpdateTab(tab)
    local line = underlines[tab]
    if not line then return end
    local ab = US:DB().accentBar
    local sel = TabSelected(tab)
    if sel and ab.enabled and ab.tabs then
        local r, g, b = US.ColorMode(ab.color, ab.custom)
        line:SetVertexColor(r, g, b, 1)
        line:SetHeight(GUI:Pixel(tab) * (ab.size or 2))
        line:Show()
    else
        line:Hide()
    end
    local box = boxes[tab]
    if box then
        local r, g, b = T:Color(sel and "panelLight" or "panel")
        box.bg:SetVertexColor(r, g, b, sel and 1 or 0.85)
    end
end

function Skin:Tab(tab, opts)
    if not Usable(tab) then return end
    opts = opts or {}
    for _, k in ipairs(TAB_ART) do
        local r = tab[k]
        if type(r) == "table" and r.SetAlpha and not own[r] then self:KeepFaded(r) end
    end
    FadeButtonTextures(self, tab)
    self:Box(tab, { kind = "control", inset = opts.inset or { 3, 3, 3, 0 } })
    HoverBorder(self, tab)
    self:ButtonFonts(tab, opts.size, "tab")
    tabSkins[tab] = { skin = self, size = opts.size }
    HookTabTemplates()
    local line = underlines[tab]
    if not line then
        line = NewTex(tab, "OVERLAY", 6)
        underlines[tab] = line
        local skin = self
        local function Upd(t)
            if not skin:IsActive() then return end
            local e = tabSkins[t]
            if e then skin:ButtonFonts(t, e.size, "tab") end
            skin:UpdateTab(t)
        end
        tab:HookScript("OnEnable", Upd)
        tab:HookScript("OnDisable", Upd)
        tab:HookScript("OnShow", Upd)
        if type(tab.SetTabSelected) == "function" then hooksecurefunc(tab, "SetTabSelected", Upd) end
    end
    Mark(self, line)
    local ins = opts.inset or { 3, 3, 3, 0 }
    line:ClearAllPoints()
    line:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", (ins[1] or 0) + 1, (ins[4] or 0) + 1)
    line:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -(ins[3] or 0) - 1, (ins[4] or 0) + 1)
    self:UpdateTab(tab)
end

function Skin:EditBox(eb, opts)
    if not Usable(eb) then return end
    opts = opts or {}
    for _, k in ipairs({ "Left", "Middle", "Right", "Mid" }) do
        local r = eb[k]
        if type(r) == "table" and r.SetAlpha and not own[r] then self:Fade(r) end
    end
    self:FadeNineSlice(eb)
    self:FadeRegions(eb, { layers = { BACKGROUND = true, BORDER = true } })
    self:Box(eb, { kind = "control", inset = opts.inset or { -4, 0, 0, 0 } })
    local skin = self
    self:HookScript(eb, "OnEditFocusGained", function(e) skin:BoxBorder(e, T:Accent()) end, "kit-eb-focus")
    self:HookScript(eb, "OnEditFocusLost", function(e)
        local _, _, _, _, br, bg, bb, ba = BoxColors(skin, "control")
        skin:BoxBorder(e, br, bg, bb, ba)
    end, "kit-eb-blur")
end

-- WowStyle1 dropdown buttons
local chevrons = U.WeakTable()
function Skin:Dropdown(dd)
    if not Usable(dd) then return end
    if dd.Background then self:KeepFaded(dd.Background) end
    if dd.Arrow then self:KeepFaded(dd.Arrow) end
    FadeButtonTextures(self, dd)
    self:Box(dd, { kind = "control" })
    HoverBorder(self, dd)
    if dd.Text then self:Text(dd.Text) end
    local c = chevrons[dd]
    if not c then
        c = { NewTex(dd, "OVERLAY", 7), NewTex(dd, "OVERLAY", 7) }
        c[1]:SetSize(7, 1.5); c[1]:SetRotation(math.rad(-40))
        c[2]:SetSize(7, 1.5); c[2]:SetRotation(math.rad(40))
        chevrons[dd] = c
    end
    Mark(self, c[1], c[2])
    c[1]:ClearAllPoints(); c[1]:SetPoint("RIGHT", dd, "RIGHT", -12, 0)
    c[2]:ClearAllPoints(); c[2]:SetPoint("RIGHT", dd, "RIGHT", -7.5, 0)
    local r, g, b = T:Accent()
    for _, tex in ipairs(c) do tex:SetVertexColor(r, g, b, 1); tex:Show() end
end

-- MinimalScrollBar / WowTrimScrollBar / WowClassicScrollBar
local arrows = U.WeakTable()
local function StepArrow(skin, btn, up)
    if not Usable(btn) then return end
    FadeButtonTextures(skin, btn)
    if btn.Texture then skin:KeepFaded(btn.Texture) end
    if btn.Overlay then skin:KeepFaded(btn.Overlay) end
    local a = arrows[btn]
    if not a then
        a = { NewTex(btn, "OVERLAY", 7), NewTex(btn, "OVERLAY", 7) }
        a[1]:SetSize(6, 1.5); a[2]:SetSize(6, 1.5)
        a[1]:SetRotation(math.rad(up and 40 or -40)); a[2]:SetRotation(math.rad(up and -40 or 40))
        arrows[btn] = a
    end
    Mark(skin, a[1], a[2])
    a[1]:ClearAllPoints(); a[1]:SetPoint("CENTER", btn, "CENTER", -2, 0)
    a[2]:ClearAllPoints(); a[2]:SetPoint("CENTER", btn, "CENTER", 2, 0)
    local r, g, b = T:Color("textDim")
    for _, tex in ipairs(a) do tex:SetVertexColor(r, g, b, 1); tex:Show() end
end

-- page arrows (prev / next): flat box with an own chevron, dim while disabled
local pageChevrons = U.WeakTable()
local function PageColor(btn)
    local c = pageChevrons[btn]
    if not c then return end
    local r, g, b, a
    if btn.IsEnabled and not btn:IsEnabled() then
        r, g, b = T:Color("textDim"); a = 0.4
    elseif btn.IsMouseOver and btn:IsMouseOver() then
        r, g, b = T:Accent(); a = 1
    else
        r, g, b = T:Color("text"); a = 1
    end
    c[1]:SetVertexColor(r, g, b, a); c[2]:SetVertexColor(r, g, b, a)
end

-- prev = true: chevron pointing left; opts.size (chevron length, default 7)
function Skin:PageButton(btn, prev, opts)
    if not Usable(btn) then return end
    opts = opts or {}
    FadeButtonTextures(self, btn)
    self:FadeRegions(btn, { keepFaded = true })
    self:Box(btn, { kind = "control", inset = opts.inset })
    HoverBorder(self, btn)
    local c = pageChevrons[btn]
    if not c then
        c = { NewTex(btn, "OVERLAY", 7), NewTex(btn, "OVERLAY", 7) }
        pageChevrons[btn] = c
        local skin = self
        local function Upd(b) if skin:IsActive() then PageColor(b) end end
        btn:HookScript("OnEnable", Upd)
        btn:HookScript("OnDisable", Upd)
        btn:HookScript("OnEnter", Upd)
        btn:HookScript("OnLeave", Upd)
        btn:HookScript("OnShow", Upd)
    end
    local len = opts.size or 7
    local dx = prev and -1 or 1
    for _, tex in ipairs(c) do
        tex:SetSize(len, 1.5)
        tex:ClearAllPoints()
    end
    -- two strokes meeting at the tip
    c[1]:SetPoint("CENTER", btn, "CENTER", 0, len * 0.25)
    c[2]:SetPoint("CENTER", btn, "CENTER", 0, -len * 0.25)
    if dx < 0 then
        c[1]:SetRotation(math.rad(45)); c[2]:SetRotation(math.rad(-45))
    else
        c[1]:SetRotation(math.rad(-45)); c[2]:SetRotation(math.rad(45))
    end
    Mark(self, c[1], c[2])
    c[1]:Show(); c[2]:Show()
    PageColor(btn)
end

function Skin:ScrollBar(sb)
    if not Usable(sb) then return end
    if sb.Backplate then self:Fade(sb.Backplate) end
    if Usable(sb.Background) then
        if IsTexture(sb.Background) then self:Fade(sb.Background) else self:FadeRegions(sb.Background) end
    end
    self:FadeRegions(sb)
    local track = sb.Track
    if Usable(track) then
        self:FadeRegions(track)
        self:Box(track, { kind = "track" })
        local thumb = track.Thumb
        if Usable(thumb) then
            for _, k in ipairs({ "Begin", "Middle", "End", "upBeginTexture", "upMiddleTexture", "upEndTexture",
                                 "overBeginTexture", "overMiddleTexture", "overEndTexture", "thumbTexture" }) do
                if thumb[k] then self:KeepFaded(thumb[k]) end
            end
            self:FadeRegions(thumb, { keepFaded = true })
            self:Box(thumb, { kind = "thumb", inset = { 1, 0, 1, 0 } })
            HoverBorder(self, thumb)
        end
    end
    StepArrow(self, sb.Back, true)
    StepArrow(self, sb.Forward, false)
end

local checks = U.WeakTable()
-- opts.inset (box, default 4), opts.markInset (check mark, default 7)
function Skin:CheckBox(cb, opts)
    if not Usable(cb) then return end
    opts = opts or {}
    local bi, mi = opts.inset or 4, opts.markInset or 7
    for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
        local fn = cb[getter]
        if fn then
            local ok, tex = pcall(fn, cb)
            if ok and tex then self:KeepFaded(tex) end
        end
    end
    self:Box(cb, { kind = "control", inset = { bi, bi, bi, bi } })
    HoverBorder(self, cb)
    -- own check mark (Blizzard's checked texture is faded)
    local ct = cb.GetCheckedTexture and cb:GetCheckedTexture()
    if ct then self:KeepFaded(ct) end
    local dct = cb.GetDisabledCheckedTexture and cb:GetDisabledCheckedTexture()
    if dct then self:KeepFaded(dct) end
    local mark = checks[cb]
    if not mark then
        mark = NewTex(cb, "OVERLAY", 7)
        checks[cb] = mark
        local skin = self
        local function Upd(c)
            if not skin:IsActive() then return end
            local on = c.GetChecked and c:GetChecked()
            -- 12.2: CheckButton:GetChecked can answer a secret without a
            -- capability (71601): no test, no setter takes it - the mark
            -- keeps its last look
            if GUI.is122 and issecretvalue and issecretvalue(on) then return end
            mark:SetShown(on and true or false)
        end
        cb:HookScript("OnClick", Upd)
        cb:HookScript("OnShow", Upd)
        hooksecurefunc(cb, "SetChecked", Upd)
    end
    Mark(self, mark)
    mark:ClearAllPoints()
    mark:SetPoint("TOPLEFT", cb, "TOPLEFT", mi, -mi)
    mark:SetPoint("BOTTOMRIGHT", cb, "BOTTOMRIGHT", -mi, mi)
    mark:SetVertexColor(T:Accent())
    local on = cb.GetChecked and cb:GetChecked()
    -- 12.2: a secret checked state (no capability) keeps the mark's last look
    if not (GUI.is122 and issecretvalue and issecretvalue(on)) then
        mark:SetShown(on and true or false)
    end
end

-- status bars: global bar style; opts.box = true adds background + border,
-- opts.keepColor = true leaves Blizzard's color (bars colored per state)
function Skin:StatusBar(bar, opts)
    if not Usable(bar) or not bar.GetStatusBarTexture then return end
    opts = opts or {}
    local t = Track(self)
    if t.bars[bar] == nil then
        local tex = bar:GetStatusBarTexture()
        local atlas = tex and tex.GetAtlas and tex:GetAtlas()
        local file = tex and tex.GetTexture and tex:GetTexture()
        local r, g, b, a = bar:GetStatusBarColor()
        t.bars[bar] = { atlas = atlas, file = file, color = { Num(r, 1), Num(g, 1), Num(b, 1), Num(a, 1) } }
    end
    local tex, r, g, b, a = US:Bar()
    if tex then
        pcall(bar.SetStatusBarTexture, bar, tex)
        if r and not opts.keepColor then pcall(bar.SetStatusBarColor, bar, r, g, b, a or 1) end
    end
    if opts.box then self:Box(bar, { kind = "inset", inset = opts.inset or { -1, -1, -1, -1 } }) end
end

-- Darkens the color Blizzard gives a bar (keeps the hue, so standing / state
-- colors keep their meaning) - Blizzard's bright colors are made for its
-- dark, textured bar art and glare on the flat bar texture. Follows every
-- later SetStatusBarColor; a color we set ourselves is never darkened twice.
local dimmed = U.WeakTable()      -- bar -> { skin, factor, last = { r, g, b } }
local dimGuard = false
local function ApplyDim(bar)
    local e = dimmed[bar]
    if dimGuard or not (e and e.skin:IsActive()) then return end
    local ok, r, g, b, a = pcall(bar.GetStatusBarColor, bar)
    if not ok or issecretvalue(r) or type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return end
    local last = e.last
    if last and math.abs(last[1] - r) < 0.004 and math.abs(last[2] - g) < 0.004 and math.abs(last[3] - b) < 0.004 then
        return
    end
    local f = e.factor
    local nr, ng, nb = r * f, g * f, b * f
    dimGuard = true
    pcall(bar.SetStatusBarColor, bar, nr, ng, nb, type(a) == "number" and a or 1)
    dimGuard = false
    e.last = { nr, ng, nb }
end

function Skin:DimStatusBar(bar, factor)
    if not Usable(bar) or not Method(bar, "SetStatusBarColor") then return end
    local e = dimmed[bar]
    if not e then
        e = {}
        dimmed[bar] = e
        hooksecurefunc(bar, "SetStatusBarColor", ApplyDim)
    end
    e.skin, e.factor = self, factor or 0.65
    ApplyDim(bar)
end

-- cropped icon with a pixel border (border drawn on opts.parent or the icon's parent)
local iconBorders = U.WeakTable()
local iconZoom = U.WeakTable()      -- icon -> { skin, zoom }
local cropGuard = false

-- Blizzard resets the tex coords on every item update (SetItemButtonTexture:
-- SetTexCoord(0, 1, 0, 1) / SetAtlas(..., resetTexCoords)): crop again
-- afterwards (atlas icons, e.g. empty slots, stay uncropped)
local function Recrop(icon)
    if cropGuard then return end
    local e = iconZoom[icon]
    if not (e and e.skin and e.skin:IsActive()) then return end
    local ok, atlas = pcall(icon.GetAtlas, icon)
    if ok and atlas then return end
    cropGuard = true
    pcall(icon.SetTexCoord, icon, e.zoom, 1 - e.zoom, e.zoom, 1 - e.zoom)
    cropGuard = false
end

function Skin:Icon(icon, opts)
    if not Usable(icon) then return end
    opts = opts or {}
    local t = Track(self)
    if t.coords[icon] == nil then t.coords[icon] = { icon:GetTexCoord() } end
    local z = opts.zoom or 0.08
    local e = iconZoom[icon]
    if not e then
        e = {}
        iconZoom[icon] = e
        if Method(icon, "SetTexCoord") then
            hooksecurefunc(icon, "SetTexCoord", Recrop)
            hooksecurefunc(icon, "SetTexture", Recrop)
        end
    end
    e.skin, e.zoom = self, z
    cropGuard = true
    icon:SetTexCoord(z, 1 - z, z, 1 - z)
    cropGuard = false
    local parent = opts.parent or icon:GetParent()
    if not Usable(parent) then return end
    local bd = iconBorders[icon]
    if not bd then
        local ok, res = pcall(function()
            local list = {}
            for _, k in ipairs({ "t", "b", "l", "r" }) do list[k] = NewTex(parent, "OVERLAY", 6) end
            return list
        end)
        if not ok then return end
        bd = res
        iconBorders[icon] = bd
    end
    Mark(self, bd.t, bd.b, bd.l, bd.r)
    local px = GUI:Pixel(parent)
    bd.t:ClearAllPoints(); bd.t:SetPoint("TOPLEFT", icon, "TOPLEFT", -px, px); bd.t:SetPoint("TOPRIGHT", icon, "TOPRIGHT", px, px); bd.t:SetHeight(px)
    bd.b:ClearAllPoints(); bd.b:SetPoint("BOTTOMLEFT", icon, "BOTTOMLEFT", -px, -px); bd.b:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", px, -px); bd.b:SetHeight(px)
    bd.l:ClearAllPoints(); bd.l:SetPoint("TOPLEFT", icon, "TOPLEFT", -px, 0); bd.l:SetPoint("BOTTOMLEFT", icon, "BOTTOMLEFT", -px, 0); bd.l:SetWidth(px)
    bd.r:ClearAllPoints(); bd.r:SetPoint("TOPRIGHT", icon, "TOPRIGHT", px, 0); bd.r:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", px, 0); bd.r:SetWidth(px)
    local c = opts.color
    local r, g, b, a
    if c then r, g, b, a = c[1], c[2], c[3], c[4] or 1 else r, g, b, a = T:Color("border") end
    for _, tx in pairs(bd) do tx:SetVertexColor(r, g, b, a); tx:Show() end
end

function Skin:IconBorderColor(icon, r, g, b, a)
    local bd = iconBorders[icon]
    if not bd then return end
    for _, tx in pairs(bd) do tx:SetVertexColor(r, g, b, a or 1) end
end

-- item slots (ItemButtonTemplate): cropped icon, quality colored pixel border
-- opts.icon: the icon region when it is not btn.icon / btn.Icon (e.g. the normal texture)
local qualityHooked = U.WeakTable()
function Skin:ItemButton(btn, opts)
    if not Usable(btn) then return end
    opts = opts or {}
    local icon = opts.icon or btn.icon or btn.Icon or (btn.GetName and btn:GetName() and _G[btn:GetName() .. "IconTexture"])
    local nt = btn.GetNormalTexture and btn:GetNormalTexture()
    if nt and nt ~= icon and not opts.keepNormal then self:KeepFaded(nt) end
    if btn.SlotBackground then self:Fade(btn.SlotBackground) end
    if icon then self:Icon(icon, { parent = btn, zoom = opts.zoom }) end
    local ib = btn.IconBorder
    if Usable(ib) and icon then
        self:KeepFaded(ib)
        if not qualityHooked[ib] then
            qualityHooked[ib] = true
            local skin = self
            local function FromBorder()
                if not skin:IsActive() then return end
                if ib:IsShown() then
                    local r, g, b = ib:GetVertexColor()
                    r, g, b = Num(r, 1), Num(g, 1), Num(b, 1)
                    -- white / grey = no quality color
                    if math.max(r, g, b) - math.min(r, g, b) > 0.1 then
                        skin:IconBorderColor(icon, r, g, b, 1)
                        return
                    end
                end
                skin:IconBorderColor(icon, T:Color("border"))
            end
            hooksecurefunc(ib, "SetVertexColor", FromBorder)
            hooksecurefunc(ib, "Show", FromBorder)
            hooksecurefunc(ib, "Hide", FromBorder)
            -- SetItemButtonBorder uses SetShown(asset ~= nil): empty slots
            hooksecurefunc(ib, "SetShown", FromBorder)
            FromBorder()
        end
    end
end

-- maximize / minimize buttons: flat box with an own glyph ("max" = square, "min" = bar)
local glyphs = U.WeakTable()
function Skin:Glyph(btn, kind)
    if not Usable(btn) then return end
    FadeButtonTextures(self, btn)
    self:FadeRegions(btn, { keepFaded = true })
    self:Box(btn, { kind = "control", inset = { 4, 4, 4, 4 } })
    HoverBorder(self, btn)
    local g = glyphs[btn]
    if not g then
        g = { NewTex(btn, "OVERLAY", 7), NewTex(btn, "OVERLAY", 7), NewTex(btn, "OVERLAY", 7), NewTex(btn, "OVERLAY", 7) }
        glyphs[btn] = g
    end
    local px = GUI:Pixel(btn)
    local s = 8
    for _, tex in ipairs(g) do tex:ClearAllPoints(); tex:Hide() end
    local r, gg, b = T:Color("text")
    if kind == "min" then
        g[1]:SetSize(s, math.max(px * 2, 1.5))
        g[1]:SetPoint("CENTER", btn, "CENTER", 0, -2)
        g[1]:SetVertexColor(r, gg, b, 1)
        g[1]:Show()
        Mark(self, g[1])
    else
        local w = math.max(px * 2, 1.5)
        g[1]:SetPoint("CENTER", btn, "CENTER", 0, s / 2); g[1]:SetSize(s, w)
        g[2]:SetPoint("CENTER", btn, "CENTER", 0, -s / 2); g[2]:SetSize(s, w)
        g[3]:SetPoint("CENTER", btn, "CENTER", -s / 2, 0); g[3]:SetSize(w, s)
        g[4]:SetPoint("CENTER", btn, "CENTER", s / 2, 0); g[4]:SetSize(w, s)
        for _, tex in ipairs(g) do tex:SetVertexColor(r, gg, b, 1); tex:Show() end
        Mark(self, g[1], g[2], g[3], g[4])
    end
end

-------------------------------------------------------------------------------
-- Restore everything the kit changed for this skin
-------------------------------------------------------------------------------
function Skin:RestoreTracked()
    local t = rawget(self, "_track")
    if not t then return end
    for region, a in pairs(t.faded) do
        if Usable(region) then Call(region, "SetAlpha", a) end
    end
    for _, box in pairs(t.boxes) do HideBox(box) end
    for fs, f in pairs(t.fonts) do
        if Usable(fs) then Call(fs, "SetFont", f[1], f[2], f[3]) end
    end
    for fs, c in pairs(t.colors) do
        if Usable(fs) then Call(fs, "SetTextColor", c[1], c[2], c[3], c[4]) end
    end
    for btn, list in pairs(t.fontObjects) do
        if Usable(btn) then
            pcall(btn.SetNormalFontObject, btn, list[1] or GameFontNormal)
            pcall(btn.SetHighlightFontObject, btn, list[2] or GameFontHighlight)
            pcall(btn.SetDisabledFontObject, btn, list[3] or GameFontDisable)
        end
    end
    for bar, o in pairs(t.bars) do
        if Usable(bar) then
            if o.atlas then
                pcall(bar.SetStatusBarTexture, bar, o.atlas)
            elseif o.file then
                pcall(bar.SetStatusBarTexture, bar, o.file)
            end
            pcall(bar.SetStatusBarColor, bar, o.color[1], o.color[2], o.color[3], o.color[4])
        end
    end
    for icon, c in pairs(t.coords) do
        if Usable(icon) and #c >= 4 then pcall(icon.SetTexCoord, icon, unpack(c)) end
        local e = iconZoom[icon]
        if e and e.skin == self then e.skin = nil end   -- no recrop until cropped again
    end
    for tex in pairs(t.shown) do pcall(tex.Hide, tex) end
    for _, fn in ipairs(t.undo) do pcall(fn) end
    for _, v in pairs(t) do if type(v) == "table" then wipe(v) end end
end
