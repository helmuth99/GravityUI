-------------------------------------------------------------------------------
-- GravityUI - UI Styling: Talking Head
--
--   * flat window look: Blizzard's parchment / portrait ring / glow art made
--     invisible, own box behind the text, subtle box around the portrait,
--     name in accent (or the window text color), text in the theme font
--   * width: TalkingHeadFrame is a Blizzard Edit Mode system (and a bottom
--     managed frame), so the frame itself is never resized or moved - only
--     its children (text / name / close button anchors, our box) follow the
--     chosen width. Position: Blizzard's Edit Mode.
--   * scale: plain widget SetScale (Blizzard's Lua override is not called);
--     Blizzard's Edit Mode has no size setting for the talking head
--   Art textures are animated by Blizzard (alpha animations with
--   setToFinalAlpha), so they are hidden by vertex alpha 0 (original vertex
--   colors kept in a weak table and put back on restore). Compatible with
--   the QoL "talking head" option (it fades the whole frame / mutes voice).
-------------------------------------------------------------------------------
local _, GUI = ...
local US = GUI:GetModule("UIStyling")
local W = GUI.Widgets
if not US then return end

local U = GUI.Utils
local T = GUI.Theme

local type, ipairs, unpack, pcall, max, min, abs = type, ipairs, unpack, pcall, math.max, math.min, math.abs
local issecretvalue = issecretvalue or function() return false end

local function Num(v, fallback)
    if type(v) ~= "number" or issecretvalue(v) then return fallback end
    return v
end

local probe = CreateFrame("Frame")
local RawSetScale = probe.SetScale

local SKIN
local hiddenArt = U.WeakTable()      -- texture -> original vertex color
local savedPoints = U.WeakTable()    -- region -> original anchors
local savedScale                     -- original scale of TalkingHeadFrame

local function THF()
    local f = rawget(_G, "TalkingHeadFrame")
    if US.Usable(f) then return f end
    return nil
end

-- animated Blizzard art: vertex alpha 0 survives the alpha animations.
-- Blizzard re-tints some of it (texture kits call SetVertexColor / SetAtlas
-- on every line): post-hooks put the alpha back to 0 while the skin is on.
local artGuard = false
local hookedArt = U.WeakTable()
local function Rehide(tex)
    if artGuard or not hiddenArt[tex] then return end
    if not (SKIN and SKIN:IsActive()) then return end
    local ok, r, g, b, a = pcall(tex.GetVertexColor, tex)
    if not ok or issecretvalue(a) or type(a) ~= "number" or a == 0 then return end
    -- the new color is Blizzard's: remember it for the restore
    hiddenArt[tex] = { Num(r, 1), Num(g, 1), Num(b, 1), Num(a, 1), shown = hiddenArt[tex].shown }
    artGuard = true
    pcall(tex.SetVertexColor, tex, Num(r, 1), Num(g, 1), Num(b, 1), 0)
    artGuard = false
end

local function HideArt(tex)
    if not US.Usable(tex) or not tex.GetVertexColor then return end
    if not hiddenArt[tex] then
        local r, g, b, a = tex:GetVertexColor()
        hiddenArt[tex] = { Num(r, 1), Num(g, 1), Num(b, 1), Num(a, 1), shown = tex:IsShown() and true or false }
    end
    if not hookedArt[tex] then
        hookedArt[tex] = true
        for _, m in ipairs({ "SetVertexColor", "SetAtlas", "SetTexture", "SetColorTexture" }) do
            if type(tex[m]) == "function" then hooksecurefunc(tex, m, Rehide) end
        end
        -- Blizzard shows its art again on every line: keep it hidden while skinned
        if type(tex.Show) == "function" then
            hooksecurefunc(tex, "Show", function(t)
                if artGuard or not hiddenArt[t] or not (SKIN and SKIN:IsActive()) then return end
                hiddenArt[t].shown = true
                artGuard = true
                t:Hide()
                artGuard = false
            end)
        end
    end
    local c = hiddenArt[tex]
    artGuard = true
    tex:SetVertexColor(c[1], c[2], c[3], 0)
    tex:Hide()          -- decoration only; vertex alpha 0 stays as a second guard
    artGuard = false
end

local function ShowArt()
    artGuard = true
    for tex, c in pairs(hiddenArt) do
        pcall(tex.SetVertexColor, tex, c[1], c[2], c[3], c[4])
        if c.shown then pcall(tex.Show, tex) end
    end
    artGuard = false
    wipe(hiddenArt)
end

local function SavePoints(r)
    if savedPoints[r] then return end
    local pts = {}
    for i = 1, r:GetNumPoints() do pts[i] = { r:GetPoint(i) } end
    savedPoints[r] = pts
end

local function RestorePoints()
    for r, pts in pairs(savedPoints) do
        r:ClearAllPoints()
        for _, p in ipairs(pts) do
            local point, rel, relPoint, x, y = unpack(p)
            r:SetPoint(point, rel or r:GetParent(), relPoint, x or 0, y or 0)
        end
    end
    wipe(savedPoints)
end

local function OriginalPoint(r, which)
    for _, p in ipairs(savedPoints[r] or {}) do
        if p[1] == which then return unpack(p) end
    end
    return nil
end

local function Width(f)
    local fw = Num(f:GetWidth(), 570)
    if fw <= 0 then fw = 570 end
    local w = Num(SKIN:DB().width, 470)
    w = max(400, min(700, w))
    return fw, w, fw - w           -- dx > 0: narrower than Blizzard's frame
end

local function Colors()
    local db = SKIN:DB()
    local r, g, b, a = US:TextColor(db)
    local name
    if db.nameAccent ~= false then
        local ar, ag, ab = T:Accent()
        name = { ar, ag, ab, 1 }
    elseif r then
        name = { r, g, b, a }
    else
        local tr, tg, tb = T:Color("text")
        name = { tr, tg, tb, 1 }
    end
    local text
    if r then text = { r, g, b, a } else
        local tr, tg, tb = T:Color("text")
        text = { tr, tg, tb, 1 }
    end
    return name, text
end

-- fonts / colors: Blizzard sets name / text colors (dark ink for faction
-- kits) on every PlayCurrent, so this runs after it again
local function Texts(f)
    local db = SKIN:DB()
    local nameC, textC = Colors()
    local name = f.NameFrame and f.NameFrame.Name
    local text = f.TextFrame and f.TextFrame.Text
    if name then
        SKIN:Text(name, { size = max(10, min(30, Num(db.nameSize, 17))), color = nameC })
        pcall(name.SetShadowColor, name, 0, 0, 0, 0.8)
        pcall(name.SetShadowOffset, name, 1, -1)
    end
    if text then
        SKIN:Text(text, { size = max(8, min(24, Num(db.textSize, 13))), color = textC })
        pcall(text.SetShadowColor, text, 0, 0, 0, 0.8)
        pcall(text.SetShadowOffset, text, 1, -1)
    end
end

local function Layout(f)
    local _, _, dx = Width(f)
    local bg = f.BackgroundFrame
    if US.Usable(bg) then
        SKIN:Box(bg, { kind = "window", title = false, inset = { 8, 10, dx + 8, 10 } })
    end
    local name = f.NameFrame and f.NameFrame.Name
    if name and f.NameFrame then
        SavePoints(name)
        local p, rel, rp, x, y = OriginalPoint(name, "TOPLEFT")
        name:ClearAllPoints()
        if p then name:SetPoint(p, rel or f.NameFrame, rp, x or 0, y or 0) end
        name:SetPoint("RIGHT", f.NameFrame, "RIGHT", -(dx + 24), 0)
    end
    local text = f.TextFrame and f.TextFrame.Text
    if text and name then
        SavePoints(text)
        text:ClearAllPoints()
        text:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -4)
        text:SetPoint("BOTTOMRIGHT", f.TextFrame, "BOTTOMRIGHT", -(dx + 24), 16)
    end
    local main = f.MainFrame
    local close = main and main.CloseButton
    if US.Usable(close) then
        SavePoints(close)
        close:ClearAllPoints()
        close:SetPoint("TOPRIGHT", main, "TOPRIGHT", -(dx + 12), -14)
        SKIN:CloseButton(close)
    end
end

-- every other Blizzard texture of the talking head (portrait frame ring,
-- texture-kit borders, art that only exists in some kits / client builds,
-- the strip right of our narrower box): made invisible the same way. Our own
-- boxes and the close button (skinned separately) are skipped.
local function SweepArt(frame, skip, depth)
    if not US.Usable(frame) or US.own[frame] or skip[frame] then return end
    for _, r in ipairs({ frame:GetRegions() }) do
        if not US.own[r] and r.IsObjectType and r:IsObjectType("Texture") then HideArt(r) end
    end
    if depth < 8 and frame.GetChildren then
        for _, child in ipairs({ frame:GetChildren() }) do SweepArt(child, skip, depth + 1) end
    end
end

local function Art(f)
    local bg = f.BackgroundFrame
    if bg then HideArt(bg.TextBackground) end
    local pf = f.PortraitFrame
    if pf then HideArt(pf.Portrait) end
    local main = f.MainFrame
    if main then
        HideArt(main.Sheen)
        HideArt(main.TextSheen)
        local model = main.Model
        if US.Usable(model) then
            HideArt(model.PortraitBg)
            SKIN:Box(model, { kind = "inset", title = false, inset = { -1, -1, -1, -1 } })
        end
        local ov = main.Overlay
        if ov then
            HideArt(ov.Glow_TopBar)
            HideArt(ov.Glow_LeftBar)
            HideArt(ov.Glow_RightBar)
        end
    end
    local skip = {}
    if main and main.CloseButton then skip[main.CloseButton] = true end
    SweepArt(f, skip, 0)
end

local function ApplyScale(f)
    local s = Num(SKIN:DB().scale, 1)
    if s < 0.5 or s > 1.5 then s = 1 end
    if abs(s - 1) > 0.001 then
        if savedScale == nil then savedScale = Num(f:GetScale(), 1) end
        RawSetScale(f, s)
    elseif savedScale ~= nil then
        RawSetScale(f, savedScale)
        savedScale = nil
    end
end

-- texture kits / art set up after PlayCurrent (next frame, model load) are
-- caught by a second sweep shortly after
local function LateArt()
    local f = THF()
    if f and SKIN:IsActive() then Art(f) end
end

local function OnPlay()
    local f = THF()
    if not (f and SKIN:IsActive()) then return end
    Art(f)            -- texture kits re-set the atlases (vertex color stays, new regions none)
    Texts(f)
    C_Timer.After(0, LateArt)
    C_Timer.After(0.3, LateArt)
end

-- support: "/gui thdebug" while a talking head is shown lists every texture
-- under TalkingHeadFrame (path, layer, atlas/file, vertex alpha, alpha, shown)
function US.TalkingHeadDebug()
    local f = THF()
    if not f then GUI:Print("TalkingHeadFrame is not loaded.") return end
    local count = 0
    local function Walk(frame, path, depth)
        if not frame or depth > 8 then return end
        for _, r in ipairs({ frame:GetRegions() }) do
            if r.IsObjectType and r:IsObjectType("Texture") then
                count = count + 1
                local key = (r.GetDebugName and r:GetDebugName()) or "?"
                local atlas = r.GetAtlas and r:GetAtlas()
                local file = r.GetTexture and r:GetTexture()
                local _, _, _, va = r:GetVertexColor()
                GUI:Print(("%s | %s | %s | va=%s a=%.2f shown=%s own=%s hidden=%s"):format(
                    tostring(key), tostring(r:GetDrawLayer()), tostring(atlas or file),
                    tostring(va), r:GetAlpha() or -1, tostring(r:IsShown()),
                    tostring(US.own[r] and true or false), tostring(hiddenArt[r] and true or false)))
            end
        end
        if frame.GetChildren then
            for _, c in ipairs({ frame:GetChildren() }) do Walk(c, path, depth + 1) end
        end
    end
    Walk(f, "TalkingHeadFrame", 0)
    GUI:Print(("%d textures."):format(count))
end

SKIN = US:RegisterSkin({
    key = "talkinghead", label = "Talking Head", order = 64,
    desc = "Talking head (NPC voice lines): flat window look, theme fonts, narrower width, scale.",
    group = "windows",
    default = "gravity",
    defaults = {
        width     = 470,     -- Blizzard: 570
        scale     = 1,
        nameSize  = 17,
        textSize  = 13,
        nameAccent = true,   -- name in the accent color (off: window text color)
    },
    note = "The talking head belongs to Blizzard's Edit Mode: move it there. Hiding / muting it: "
        .. "Quality of Life > Autohide.",

    setup = function(skin)
        local f = THF()
        if not f then return end
        skin:SecureHook(f, "PlayCurrent", OnPlay, "th-play")
    end,

    apply = function()
        local f = THF()
        if not f then return end
        Art(f)
        Layout(f)
        Texts(f)
        ApplyScale(f)
    end,

    restore = function()
        ShowArt()
        RestorePoints()
        local f = THF()
        if f and savedScale ~= nil then
            RawSetScale(f, savedScale)
            savedScale = nil
        end
    end,

    options = function(L, ref, H)
        local S = L:Section("Talking Head")
        S:Slider("Width", 400, 700, 5, H.Get(ref, "width"), H.Set(ref, "width"),
            "Width of the box and the text area (Blizzard: 570). The frame itself stays Blizzard's.", W.PX)
        S:Slider("Scale", 0.5, 1.5, 0.05, H.Get(ref, "scale"), H.Set(ref, "scale"), nil, W.PCT)
        S:Slider("Name font size", 10, 30, 1, H.Get(ref, "nameSize"), H.Set(ref, "nameSize"))
        S:Slider("Font size", 8, 24, 1, H.Get(ref, "textSize"), H.Set(ref, "textSize"), "Size of the spoken text.")
        S:Toggle("Name in accent color", H.Get(ref, "nameAccent"), H.Set(ref, "nameAccent"),
            "Off: the window text color.")
        H.Note(S, "Position: Blizzard's Edit Mode (Esc > Edit Mode > Talking Head).")
    end,
})
