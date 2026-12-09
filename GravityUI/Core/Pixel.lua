-------------------------------------------------------------------------------
-- GravityUI - Pixel-perfect styling primitives
--
--   GUI:Pixel(frame)                        -> size of 1 physical pixel in frame units
--   GUI:CreateBackdrop(frame)               -> flat bg + 1px border (+ optional shadow)
--   GUI:SetBackdropColor(frame, r, g, b, a)
--   GUI:SetBorderColor(frame, r, g, b, a)
--   GUI:Style(frame, "window"|"panel"|"control"|"transparent")  -- theme-bound
--   GUI:RefreshPixels()                     -- re-layout every border (UI scale changed)
--
-- No BackdropTemplate: plain textures stay crisp at any UI scale and never
-- touch Blizzard backdrop mixins.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils

local data = U.WeakTable()   -- frame -> { bg, border = {t,b,l,r}, shadow }

function GUI:Pixel(frame)
    local h = select(2, GetPhysicalScreenSize())
    local scale
    if frame then
        -- forbidden frames (Blizzard's embedded tooltips inside widget tooltips
        -- in instances) refuse the call: fall back to UIParent
        local ok, s = pcall(frame.GetEffectiveScale, frame)
        if ok then scale = s end
    end
    -- frames inside restricted trees (nameplates) may report a secret scale
    if (issecretvalue and issecretvalue(scale)) or type(scale) ~= "number" then
        scale = UIParent:GetEffectiveScale()
    end
    if not h or h == 0 or scale == 0 then return 1 end
    return 768 / h / scale
end

local function NewTex(frame, layer, sub)
    local t = frame:CreateTexture(nil, layer, nil, sub)
    t:SetTexture(GUI.Media.tex.white)
    t:SetSnapToPixelGrid(false)
    t:SetTexelSnappingBias(0)
    return t
end

local function LayoutBorder(frame, d)
    -- a frame that became forbidden (Blizzard tooltips in restricted content)
    -- refuses every call, its border included: leave it as it is
    if frame.IsForbidden and frame:IsForbidden() then return end
    local px = GUI:Pixel(frame) * (d.borderSize or 1)
    local b = d.border
    b.t:ClearAllPoints(); b.t:SetPoint("TOPLEFT"); b.t:SetPoint("TOPRIGHT"); b.t:SetHeight(px)
    b.b:ClearAllPoints(); b.b:SetPoint("BOTTOMLEFT"); b.b:SetPoint("BOTTOMRIGHT"); b.b:SetHeight(px)
    b.l:ClearAllPoints(); b.l:SetPoint("TOPLEFT", 0, -px); b.l:SetPoint("BOTTOMLEFT", 0, px); b.l:SetWidth(px)
    b.r:ClearAllPoints(); b.r:SetPoint("TOPRIGHT", 0, -px); b.r:SetPoint("BOTTOMRIGHT", 0, px); b.r:SetWidth(px)
end

-- opts: { borderSize = 1, shadow = true|false, inset = 0 }
function GUI:CreateBackdrop(frame, opts)
    local d = data[frame]
    if d then return d end
    opts = opts or {}
    d = { borderSize = opts.borderSize or 1, border = {} }

    d.bg = NewTex(frame, "BACKGROUND", -7)
    d.bg:SetAllPoints()

    for _, k in ipairs({ "t", "b", "l", "r" }) do
        d.border[k] = NewTex(frame, "BORDER", 7)
    end
    LayoutBorder(frame, d)

    if opts.shadow then
        -- Soft shadow: a texture of the frame itself, drawn below the bg and
        -- extending outside the frame bounds (textures are not clipped).
        local tex = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        tex:SetTexture(GUI.Media.tex.shadow)
        tex:SetTextureSliceMargins(16, 16, 16, 16)
        tex:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
        tex:SetPoint("TOPLEFT", -8, 8)
        tex:SetPoint("BOTTOMRIGHT", 8, -8)
        tex:SetVertexColor(0, 0, 0, 0.55)
        d.shadow = tex
    end

    data[frame] = d
    -- keep 1px borders crisp when the UI scale changes
    frame:HookScript("OnSizeChanged", function() pcall(LayoutBorder, frame, d) end)
    return d
end

function GUI:GetBackdrop(frame)
    return data[frame]
end

function GUI:SetBackdropColor(frame, r, g, b, a)
    local d = data[frame] or self:CreateBackdrop(frame)
    d.bg:SetVertexColor(r, g, b, a or 1)
end

function GUI:SetBorderColor(frame, r, g, b, a)
    local d = data[frame] or self:CreateBackdrop(frame)
    for _, t in pairs(d.border) do t:SetVertexColor(r, g, b, a or 1) end
end

function GUI:SetShadowShown(frame, shown)
    local d = data[frame]
    if d and d.shadow then d.shadow:SetShown(shown) end
end

-- The size of one physical pixel changed (UI scale / resolution): fixed-size
-- frames get no OnSizeChanged, so every border is laid out again here.
function GUI:RefreshPixels()
    for frame, d in pairs(data) do
        if (d.borderSize or 1) > 0 then pcall(LayoutBorder, frame, d) end
    end
    self:Fire("PIXEL_SCALE_CHANGED")
end

-- Border thickness in physical pixels (0 hides the border)
function GUI:SetBorderSize(frame, size)
    local d = data[frame] or self:CreateBackdrop(frame)
    d.borderSize = size
    for _, t in pairs(d.border) do t:SetShown(size > 0) end
    if size > 0 then LayoutBorder(frame, d) end
end

-------------------------------------------------------------------------------
-- Theme-bound presets
-------------------------------------------------------------------------------
local PRESETS = {
    window      = { bg = "bg",         border = "border", shadow = true },
    panel       = { bg = "panel",      border = "border" },
    control     = { bg = "panelLight", border = "border" },
    transparent = { bg = "bg",         border = "border", alpha = 0.6 },
}

function GUI:Style(frame, kind)
    local p = PRESETS[kind] or PRESETS.panel
    self:CreateBackdrop(frame, { shadow = p.shadow })
    GUI.Theme:Bind(frame, function(f, T)
        local r, g, b, a = T:Color(p.bg)
        GUI:SetBackdropColor(f, r, g, b, p.alpha or a)
        GUI:SetBorderColor(f, T:Color(p.border))
        GUI:SetShadowShown(f, T:Get().shadows)
    end, "style")
end
