-------------------------------------------------------------------------------
-- GravityUI - Migration: class resources / power / health bars
-- (Cooldown Manager > Resources, profile key cooldownmanager.resources)
--
-- Source: the external suite's resource bars ("legacy_eui"); v1 had none.
-- NOTE: the Resources module is still being built - this converter only
-- writes keys that exist in its defaults and is skipped when they don't.
-- The source's player cast bar (part of its resource bars) becomes our
-- player castbar, attached on top of the bar stack.
-------------------------------------------------------------------------------
local _, GUI = ...
local U = GUI.Utils
local M = GUI.Migration
local H = M.H

local function ResDefaults()
    local d = GUI.defaults.profile.cooldownmanager
    return d and type(d.resources) == "table" and d.resources or nil
end

-- source defaults (missing keys)
local DEF = {
    health = { enabled = false, width = 214, height = 16, bgR = 0.067, bgG = 0.067, bgB = 0.067, bgA = 0.75, textSize = 11, textFormat = "none" },
    primary = { enabled = true, width = 214, height = 14, bgR = 0.067, bgG = 0.067, bgB = 0.067, bgA = 0.75,
                borderSize = 1, textFormat = "perpp", textSize = 10, fillR = 1, fillG = 1, fillB = 1 },
    secondary = { enabled = true, pipWidth = 214, pipHeight = 20, pipSpacing = 1, classColored = true, resourceColored = false,
                  fillR = 0.95, fillG = 0.90, fillB = 0.60, barBgR = 0, barBgG = 0, barBgB = 0, barBgA = 0.5,
                  showText = true, textSize = 11, darkenPartialPips = true },
    castBar = { enabled = true, width = 220, height = 20, showIcon = true, fillR = 0.898, fillG = 0.729, fillB = 0.267 },
}

local POWER_FORMAT = { none = "none", smart = "smart", curpp = "current", curmaxpp = "currentmax", perpp = "percent", both = "currentpercent" }
local HEALTH_FORMAT = { none = "none", both = "currentpercent", curhpshort = "current", curmaxhp = "currentmax",
                        perhp = "percent", perhpnosign = "percent", perhpnum = "percentcurrent" }
local VIS = { always = "always", in_combat = "combat", out_of_combat = "nocombat", never = "hidden" }

local function Merge(src, key, overrides)
    local d = U.DeepCopy(type(src[key]) == "table" and src[key] or {})
    if overrides and overrides[key] then
        for k, v in pairs(overrides[key]) do d[k] = v end
    end
    U.MergeDefaults(d, DEF[key])
    return d
end

local function Common(d, b, texture)
    b.enabled = d.enabled and true or false
    b.texture = texture
    b.smooth = d.smoothBars ~= false
    b.visibility = VIS[d.visibility or "always"] or "always"
    if d.visibility == "target" then b.visibility, b.hideNoTarget = "always", true end
    if d.visHideMounted ~= nil then b.hideMounted = d.visHideMounted and true or false end
    if d.visHideNoTarget then b.hideNoTarget = true end
    b.alpha = H.Clamp(H.Num(d.barAlpha, 1), 0, 1)
    b.fadeOOC = d.oocFadeEnabled and true or false
    if d.oocAlpha then b.oocAlpha = H.Num(d.oocAlpha, 0.5) end
    if d.borderSize then
        b.border = { size = U.Round(H.Num(d.borderSize, 1)), colorMode = "custom",
                     color = { H.Num(d.borderR, 0), H.Num(d.borderG, 0), H.Num(d.borderB, 0) } }
    end
end

-- per-spec values of the suite ("addon\31section\30key" = value): the values
-- for the importing character's spec, else the shared default values. The
-- saved bar data holds the values of whichever spec was played last.
local function SpecOverrides(eui, specID)
    local out = {}
    local list = eui.profile.specOverrides
    if type(list) ~= "table" then return out end
    for _, o in ipairs(list) do
        if type(o) == "table" and o.module == "EllesmereUIResourceBars" and type(o.values) == "table" then
            local vals = (specID and (o.values[specID] or o.values[tostring(specID)])) or o.values.default
            if type(vals) == "table" then
                for k, v in pairs(vals) do
                    local section, key = tostring(k):match("\31([^\30]+)\30(.+)$")
                    if section and key then
                        out[section] = out[section] or {}
                        out[section][key] = v
                    end
                end
            end
        end
    end
    return out
end

local function CurrentSpecID()
    if not (GetSpecialization and GetSpecializationInfo) then return nil end
    local ok, idx = pcall(GetSpecialization)
    if not ok or type(idx) ~= "number" then return nil end
    local ok2, id = pcall(GetSpecializationInfo, idx)
    return ok2 and type(id) == "number" and id or nil
end

local function FromEUI(eui, out, ctx)
    local src = eui:Module("EllesmereUIResourceBars")
    if type(src) ~= "table" then return end
    local cdm = H.Section(out, "cooldownmanager")
    local res = H.Section(cdm, "resources")
    res.bars = res.bars or {}
    local texture = H.Statusbar(type(src.general) == "table" and src.general.barTexture or nil)
    local overrides = SpecOverrides(eui, ctx.specID or CurrentSpecID())

    -- power
    local p = Merge(src, "primary", overrides)
    local power = {}
    Common(p, power, texture)
    power.height = U.Round(H.Num(p.height, 14))
    if p.customColored then power.colorMode, power.color = "custom", { H.Num(p.fillR, 1), H.Num(p.fillG, 1), H.Num(p.fillB, 1) }
    else power.colorMode = "power" end
    power.bgMode, power.bgColor = "custom", { p.bgR, p.bgG, p.bgB, p.bgA }
    power.textFormat = POWER_FORMAT[p.textFormat or "perpp"] or "percent"
    power.text = { size = U.Round(H.Num(p.textSize, 10)) }
    res.bars.power = power

    -- class resource
    local s = Merge(src, "secondary", overrides)
    local cr = {}
    Common(s, cr, texture)
    cr.height = U.Round(H.Num(s.pipHeight, 20))
    if s.resourceColored then cr.colorMode = "power"
    elseif s.classColored then cr.colorMode = "class"
    else cr.colorMode, cr.color = "custom", { H.Num(s.fillR, 1), H.Num(s.fillG, 1), H.Num(s.fillB, 1) } end
    cr.bgMode, cr.bgColor = "custom", { s.barBgR, s.barBgG, s.barBgB, s.barBgA }
    cr.spacing = U.Round(H.Num(s.pipSpacing, 1))
    cr.darkenPartial = s.darkenPartialPips ~= false
    cr.textFormat = (s.showText == false) and "none" or (s.showPercent and "percent" or "value")
    cr.text = { size = U.Round(H.Num(s.textSize, 11)) }
    if s.runesCustomRecharge then
        cr.runeRechargeMode = "custom"
        cr.runeRechargeColor = { H.Num(s.runesRechargeR, 0.5), H.Num(s.runesRechargeG, 0.5), H.Num(s.runesRechargeB, 0.5) }
    end
    if s.thresholdR then
        cr.cards = { [0] = { enabled = s.thresholdEnabled and true or false, value = H.Num(s.thresholdCount, 3),
                             color = { s.thresholdR, s.thresholdG or 0, s.thresholdB or 0 } } }
    end
    res.bars.classres = cr
    res.bars.extra = { trackers = {
        ironfur = s.guardianIronfurBar ~= false, ignorePain = s.protIgnorePainBar ~= false,
        sweeping = s.armsSweepingStrikesBar and true or false, fireBlast = s.fireMageFireBlastBar ~= false,
    } }

    -- health
    local hp = Merge(src, "health", overrides)
    local health = {}
    Common(hp, health, texture)
    health.height = U.Round(H.Num(hp.height, 16))
    if hp.customColored then health.colorMode, health.color = "custom", { H.Num(hp.fillR, 1), H.Num(hp.fillG, 1), H.Num(hp.fillB, 1) }
    else health.colorMode = "class" end
    health.bgMode, health.bgColor = "custom", { hp.bgR, hp.bgG, hp.bgB, hp.bgA }
    health.textFormat = HEALTH_FORMAT[hp.textFormat or "none"] or "none"
    res.bars.health = health

    -- layout: one stack (class resource above power above health)
    res.layout = res.layout or {}
    res.layout.order = { "classres", "power", "health", "extra", "altmana" }
    res.layout.grow = "DOWN"
    res.layout.hidePowerWithResource = s.hidePowerIfResource and true or false
    if s.expandIfNoResource ~= nil then res.layout.expandPower = s.expandIfNoResource and true or false end
    ctx:Mapped("resources", "primary / secondary / health", "cooldownmanager.resources.bars.power / classres / health")

    -- positions: the chain power -> class resource -> cast bar sits on top of
    -- an element; our stack keeps that chain with its bottom edge on it
    local L = M.Layout.For(ctx, eui)
    local stackW = U.Round(H.Num(p.width, 214))
    L:Add("ERB_Power", stackW, power.height, p.unlockPos, nil)
    L:Add("ERB_ClassResource", U.Round(H.Num(s.pipWidth, 214)), cr.height, s.unlockPos, nil)
    local mw = L:MatchedWidth("ERB_Power")
    if mw then stackW = U.Round(mw) end
    res.layout.width = stackW
    local chainGap = 0
    local a = L:Anchor("ERB_ClassResource")
    if a and a.target == "ERB_Power" then chainGap = H.Num(a.offsetY, 0) end
    res.layout.spacing = math.max(0, U.Round(chainGap))
    -- stack element: bottom = power bottom, height = classres + power
    local stackH = cr.height + power.height + res.layout.spacing
    L:Add("ERB_Stack", stackW, stackH, p.unlockPos, "RES_Stack")
    local pa = L:Anchor("ERB_Power")
    if pa then
        L.anchors.ERB_Stack = pa
        if L.widthMatch.ERB_Power then L.widthMatch.ERB_Stack = L.widthMatch.ERB_Power end
        local pos, how = L:ToMover("ERB_Stack", { point = "TOP", matchWidth = true })
        if pos then
            ctx:SetMover(out, "RES_Stack", pos)
            ctx:Mapped("resources", "position ERB_Power/ERB_ClassResource chain", "movers.RES_Stack (" .. how .. ")")
        end
    else
        local pos = L:ToMover("ERB_Power", { point = "BOTTOM" })
        if pos then
            pos.point = "BOTTOM"
            ctx:SetMover(out, "RES_Stack", pos)
            ctx:Mapped("resources", "position ERB_Power", "movers.RES_Stack (screen)")
        end
    end

    -- player cast bar of the resource bars -> our player castbar (unless the
    -- unit frame cast bar of the source was used)
    local cb = Merge(src, "castBar", overrides)
    local uf = out.unitframes and out.unitframes.units and out.unitframes.units.player
    if cb.enabled and uf and not (uf.castbar and uf.castbar.enabled) then
        uf.castbar = uf.castbar or {}
        local c = uf.castbar
        c.enabled = true
        c.width = U.Round(H.Num(cb.width, 220))
        c.height = U.Round(H.Num(cb.height, 20))
        c.icon = cb.showIcon ~= false
        c.texture = H.Statusbar(cb.texture)
        c.colorMode, c.color = "custom", { H.Num(cb.fillR, 0.9), H.Num(cb.fillG, 0.73), H.Num(cb.fillB, 0.27) }
        if cb.bgA then c.bgAlpha = H.Clamp(H.Num(cb.bgA, 0.9), 0, 1) end
        c.name = { size = U.Round(H.Num(cb.spellTextSize, 11)) }
        c.time = { size = U.Round(H.Num(cb.timerSize, 10)) }
        L:Add("ERB_CastBar", c.width, c.height, cb.unlockPos, "Castbar_player")
        local ca = L:Anchor("ERB_CastBar")
        if ca and (ca.target == "ERB_ClassResource" or ca.target == "ERB_Power") then
            ctx:SetMover(out, "Castbar_player", ctx:Pos("eui", "BOTTOM", "mover:RES_Stack", "TOP",
                H.Num(ca.offsetX, 0), H.Num(ca.offsetY, 0), { matchWidth = L.widthMatch.ERB_CastBar and true or nil }))
            ctx:Mapped("resources", "castBar + position ERB_CastBar", "unitframes.units.player.castbar + movers.Castbar_player (attached to the stack)")
        else
            local pos, how = L:ToMover("ERB_CastBar")
            if pos then
                ctx:SetMover(out, "Castbar_player", pos)
                ctx:Mapped("resources", "castBar + position ERB_CastBar", "unitframes.units.player.castbar + movers.Castbar_player (" .. how .. ")")
            end
        end
    end
    for _, k in ipairs({ "gcdBar", "totemBar" }) do
        if type(src[k]) == "table" and src[k].enabled then
            ctx:Unmapped("resources", k, "set up GCD / totem bar again in Resources")
        end
    end
end

GUI:RegisterMigrator("resources", {
    label = "Resources",
    order = 35,
    available = function() return ResDefaults() ~= nil end,
    module = "CooldownManager",          -- the resource bars live in the Cooldown Manager
    replacesAddons = { "EllesmereUIResourceBars" },
    fromEUI = FromEUI,
})
