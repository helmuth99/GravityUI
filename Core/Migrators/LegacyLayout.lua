-------------------------------------------------------------------------------
-- GravityUI v2 - Migration: layout resolver for the external UI suite
-- ("legacy_eui")
--
-- Their elements are placed either by a saved position ({point, relPoint,
-- x, y} relative to UIParent) or by an anchor to another element
-- ({target, side, offsetX, offsetY [, refFor, refX, edgeOffX]}); an anchor
-- wins over the saved position. side = which side of the target the element
-- sits on (BOTTOM = element's top edge on the target's bottom edge,
-- centered; LEFT = element's right edge on the target's left edge ...).
-- refFor / refX replace the centering on the cross axis: the element's
-- refFor edge is aligned with the target's refX edge.
--
-- Converters register the elements they know (with the size the element
-- has in v2 and the v2 mover key); ToMover() returns our mover position:
--   * anchored to an element we also have -> "mover:<key>" with the same
--     points / offsets (stays attached like before)
--   * otherwise -> absolute screen position of the requested point,
--     relative to the UIParent center (where both suites measure from).
-------------------------------------------------------------------------------
local _, GUI = ...
local M = GUI.Migration
local H = M.H

local Layout = {}
Layout.__index = Layout
M.Layout = Layout

local OPPOSITE = { TOP = "BOTTOM", BOTTOM = "TOP", LEFT = "RIGHT", RIGHT = "LEFT" }

-- offset of a frame point from the frame center (w, h = size)
local function PointOffset(point, w, h)
    point = point or "CENTER"
    local x = (point:find("LEFT") and -w / 2) or (point:find("RIGHT") and w / 2) or 0
    local y = (point:find("TOP") and h / 2) or (point:find("BOTTOM") and -h / 2) or 0
    return x, y
end
Layout.PointOffset = PointOffset

-- eui = data from M:EUIProfileData; ctx = migration context (screen size)
function Layout.New(eui, ctx)
    local self = setmetatable({ eui = eui, ctx = ctx, el = {} }, Layout)
    local anchors = eui.layout and eui.layout.anchors
    if type(anchors) ~= "table" or next(anchors) == nil then
        anchors = type(eui.root.unlockAnchors) == "table" and eui.root.unlockAnchors or {}
    end
    self.anchors = anchors
    local widthMatch = eui.layout and eui.layout.widthMatch
    if type(widthMatch) ~= "table" or next(widthMatch) == nil then
        widthMatch = type(eui.root.unlockWidthMatch) == "table" and eui.root.unlockWidthMatch or {}
    end
    self.widthMatch = widthMatch
    -- UIParent size in their units (their scale)
    local scale = (ctx.scales and ctx.scales.eui) or ctx.targetScale or 1
    local physW = ctx.physW or (ctx.physH * 16 / 9)
    self.uiH = 768 / scale
    self.uiW = physW / ctx.physH * 768 / scale
    self:AddScreenEdges()
    return self
end

-- one shared resolver per created profile (elements of every converter)
function Layout.For(ctx, eui)
    if not ctx.euiLayout then ctx.euiLayout = Layout.New(eui, ctx) end
    return ctx.euiLayout
end

-- id: their element key; w, h: size (their units); pos: saved position;
-- ours: v2 mover key when we have the same element
function Layout:Add(id, w, h, pos, ours)
    self.el[id] = { w = w or 100, h = h or 30, pos = pos, ours = ours }
end

function Layout:Get(id) return self.el[id] end

-- width an element takes from its width-match target (nil = own width)
function Layout:MatchedWidth(id, depth)
    local t = self.widthMatch[id]
    depth = depth or 0
    if type(t) ~= "string" or depth > 8 then return nil end
    local e = self.el[t]
    if not e then return nil end
    return self:MatchedWidth(t, depth + 1) or e.w
end

function Layout:Size(id)
    local e = self.el[id]
    if not e then return nil end
    return self:MatchedWidth(id) or e.w, e.h
end

-- frame point -> UIParent-center relative coordinates of a saved position
local function SavedCenter(self, e, w, h)
    local p = e.pos
    if type(p) ~= "table" then return nil end
    local point = p.point or "CENTER"
    local relPoint = p.relPoint or p.relativePoint or "CENTER"
    local rx, ry = PointOffset(relPoint, self.uiW, self.uiH)
    local ox, oy = PointOffset(point, w, h)
    return rx + H.Num(p.x, 0) - ox, ry + H.Num(p.y, 0) - oy
end


-- growth pin: the fixed edge of a bar growing into that direction
local GROW_EDGE = { RIGHT = "LEFT", LEFT = "RIGHT", UP = "BOTTOM", DOWN = "TOP" }

local function HPart(p) return (p or ""):gsub("TOP", ""):gsub("BOTTOM", ""):gsub("CENTER", "") end
local function VPart(p) return (p or ""):gsub("LEFT", ""):gsub("RIGHT", ""):gsub("CENTER", "") end
local function Join(v, h)
    local p = (v or "") .. (h or "")
    return p == "" and "CENTER" or p
end

-- anchor -> SetPoint relation: child `point` on target `relPoint` + (x, y)
function Layout:Relation(a)
    local offX, offY = H.Num(a.offsetX, 0), H.Num(a.offsetY, 0)
    if a.mode == "POINT" and a.sourcePoint and a.targetPoint then
        return a.sourcePoint, a.targetPoint, offX, offY
    end
    local side = a.side
    local point, relPoint, x, y = OPPOSITE[side], side, offX, offY
    local pin = a.refFor and GROW_EDGE[a.refFor]
    if pin then
        local horizontalGrow = (a.refFor == "LEFT" or a.refFor == "RIGHT")
        if horizontalGrow and (side == "TOP" or side == "BOTTOM") then
            point = Join(OPPOSITE[side], pin)
            relPoint = Join(side, HPart(a.refX))
            x = H.Num(a.edgeOffX, 0)
        elseif not horizontalGrow and (side == "LEFT" or side == "RIGHT") then
            point = Join(pin, OPPOSITE[side])
            relPoint = Join(VPart(a.refY), side)
            y = H.Num(a.edgeOffY, 0)
        end
    end
    return point, relPoint, x, y
end

function Layout:Anchor(id)
    local a = self.anchors[id]
    if type(a) ~= "table" or type(a.target) ~= "string" then return nil end
    if a.mode == "POINT" then return (a.sourcePoint and a.targetPoint) and a or nil end
    return OPPOSITE[a.side or ""] and a or nil
end

-- virtual screen-edge targets (strips just outside the screen)
function Layout:AddScreenEdges()
    local w, h = self.uiW, self.uiH
    self.el.SCREEN_LEFT   = { w = 10, h = h, pos = { point = "CENTER", relPoint = "CENTER", x = -w / 2 - 5, y = 0 } }
    self.el.SCREEN_RIGHT  = { w = 10, h = h, pos = { point = "CENTER", relPoint = "CENTER", x = w / 2 + 5, y = 0 } }
    self.el.SCREEN_TOP    = { w = w, h = 10, pos = { point = "CENTER", relPoint = "CENTER", x = 0, y = h / 2 + 5 } }
    self.el.SCREEN_BOTTOM = { w = w, h = 10, pos = { point = "CENTER", relPoint = "CENTER", x = 0, y = -h / 2 - 5 } }
end

-- center of an element (UIParent-center relative, their units)
function Layout:Center(id, depth)
    depth = depth or 0
    local e = self.el[id]
    if not e or depth > 12 then return nil end
    local w, h = self:Size(id)
    local a = self:Anchor(id)
    if a and self.el[a.target] then
        local tcx, tcy = self:Center(a.target, depth + 1)
        if tcx then
            local tw, th = self:Size(a.target)
            local point, relPoint, x, y = self:Relation(a)
            local rx, ry = PointOffset(relPoint, tw, th)
            local px, py = PointOffset(point, w, h)
            return tcx + rx + x - px, tcy + ry + y - py
        end
    end
    return SavedCenter(self, e, w, h)
end

-- v2 mover position for element id.
--   opts.point      point of our holder for screen positions (default CENTER)
--   opts.noAttach   never attach to another mover
--   opts.matchWidth set matchWidth when attached and width-matched
-- returns pos, "attached" | "screen"
function Layout:ToMover(id, opts)
    opts = opts or {}
    local ctx = self.ctx
    local a = self:Anchor(id)
    local t = a and self.el[a.target]
    if a and t and t.ours and not opts.noAttach then
        local point, relPoint, x, y = self:Relation(a)
        local extra
        if opts.matchWidth and self.widthMatch[id] == a.target then extra = { matchWidth = true } end
        return ctx:Pos("eui", point, "mover:" .. t.ours, relPoint, x, y, extra), "attached"
    end
    local cx, cy = self:Center(id)
    if not cx then return nil end
    local w, h = self:Size(id)
    local point = opts.point or "CENTER"
    local ox, oy = PointOffset(point, w, h)
    return ctx:Pos("eui", point, "UIParent", "CENTER", cx + ox, cy + oy), "screen"
end

-- absolute rect (left, bottom, right, top; UIParent-center relative, target units)
function Layout:ScreenRect(id)
    local cx, cy = self:Center(id)
    if not cx then return nil end
    local w, h = self:Size(id)
    local ctx = self.ctx
    local l, r = ctx:Scale(cx - w / 2, "eui"), ctx:Scale(cx + w / 2, "eui")
    local b, t = ctx:Scale(cy - h / 2, "eui"), ctx:Scale(cy + h / 2, "eui")
    return l, b, r, t
end
