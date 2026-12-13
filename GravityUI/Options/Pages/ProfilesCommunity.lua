-------------------------------------------------------------------------------
-- GravityUI - Options: Community Profiles (tab of "Profiles & Sharing")
-- Gallery of the profiles shipped with the addon (Profiles\<key>\profile.lua,
-- registered through GUI.Profiles:RegisterCommunityProfile). Cards -> detail
-- view with screenshots, notes and a one-click import. Nothing is uploaded or
-- shared from inside the addon.
--
--   GUI.ProfilesCommunityUI.Build(content, width)   -- tab builder
-------------------------------------------------------------------------------
local _, GUI = ...
local W = GUI.Widgets
local T = GUI.Theme
local U = GUI.Utils
local P = GUI.Profiles

local CU = {}
GUI.ProfilesCommunityUI = CU

local ACCENT = "|cff30d1ff"
local GAP = 12

local ROLE = {
    TANK    = { label = "Tank",   tex = "roleTank" },
    HEALER  = { label = "Healer", tex = "roleHealer" },
    DAMAGER = { label = "Damage", tex = "roleDps" },
}
local ROLE_ORDER = { "TANK", "HEALER", "DAMAGER" }

local filter = { role = "", class = "", other = false }

-- classes that do not exist in WoW Forever (classic content)
local NOT_IN_FOREVER = { DEATHKNIGHT = true, MONK = true, DEMONHUNTER = true, EVOKER = true }

-- "Retail profile" / "WoW Forever profile" for entries of the other game version
local function OtherClientText(def)
    return def.clientLabel .. " profile"
end

-------------------------------------------------------------------------------
-- Small helpers
-------------------------------------------------------------------------------
local function ClassName(classFile)
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile]) or classFile
end

local function SpecName(id)
    if not GetSpecializationInfoByID then return nil end
    local ok, _, name = pcall(GetSpecializationInfoByID, id)
    return ok and type(name) == "string" and name or nil
end

-- pill with text (optionally colored / with an icon texture); useAccent =
-- colored in the live accent color (r, g, b ignored)
local function Chip(parent, text, r, g, b, icon, useAccent)
    local colored = (r ~= nil) or useAccent
    local function Col(th)
        if useAccent then return th:Accent() end
        return r, g, b
    end
    local c = CreateFrame("Frame", nil, parent)
    c:SetHeight(18)
    GUI:CreateBackdrop(c)
    local x = 7
    local t
    if icon then
        t = c:CreateTexture(nil, "ARTWORK")
        t:SetTexture(icon)
        t:SetSize(12, 12)
        t:SetPoint("LEFT", 5, 0)
        x = 20
    end
    local fs = W:Text(c, 10)
    fs:SetPoint("LEFT", x, 0)
    fs:SetText(text)
    -- font and color in one binding (replaces the plain text binding)
    if colored then
        T:Bind(fs, function(f, th)
            th:ApplyFont(f, 10)
            f:SetTextColor(Col(th))
        end, "font")
    end
    T:Bind(c, function(_, th)
        local pr, pg, pb = th:Color("panelLight")
        GUI:SetBackdropColor(c, pr, pg, pb, 1)
        if colored then
            local cr, cg, cb = Col(th)
            if t then t:SetVertexColor(cr, cg, cb) end
            GUI:SetBorderColor(c, cr * 0.6, cg * 0.6, cb * 0.6, 1)
        else
            GUI:SetBorderColor(c, th:Color("border"))
        end
    end, "style")
    c:SetWidth(math.ceil(fs:GetUnboundedStringWidth() + x + 8))
    return c
end

-- chips for class / specs / roles; returns the list of chip frames
local function TagChips(parent, def)
    local chips = {}
    if def.class then
        local cr, cg, cb = U.ClassColor(def.class)
        chips[#chips + 1] = Chip(parent, ClassName(def.class), cr, cg, cb)
    else
        chips[#chips + 1] = Chip(parent, "All classes")
    end
    -- spec IDs only exist on Retail (Forever: class + roles)
    for _, id in ipairs(GUI.isForever and {} or def.specs) do
        local n = SpecName(id)
        if n then chips[#chips + 1] = Chip(parent, n) end
    end
    local roles = {}
    for _, r in ipairs(def.roles) do roles[r] = true end
    for _, r in ipairs(ROLE_ORDER) do
        if roles[r] then
            local info = ROLE[r]
            chips[#chips + 1] = Chip(parent, info.label, nil, nil, nil, GUI.Media.tex[info.tex], true)
        end
    end
    return chips
end

-- place chips in one row starting at (x, y) of anchor; wraps at maxW
local function PlaceChips(chips, anchor, x, y, maxW)
    local cx, cy = x, y
    for _, c in ipairs(chips) do
        local w = c:GetWidth()
        if cx > x and cx + w > x + maxW then
            cx, cy = x, cy - 22
        end
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", anchor, "TOPLEFT", cx, cy)
        cx = cx + w + 5
    end
    return y - cy + 18
end

local function Matches(def)
    if not def.supported and not filter.other then return false end
    -- profiles without a class work for every class
    if filter.class ~= "" and def.class and def.class ~= filter.class then return false end
    if filter.role ~= "" then
        local hit = false
        for _, r in ipairs(def.roles) do if r == filter.role then hit = true end end
        if not hit then return false end
    end
    return true
end

local function OpenDiscord()
    local link = GUI.DISCORD_URL
    if StaticPopupDialogs and StaticPopupDialogs.GRAVITYUI_COPY_LINK then
        StaticPopup_Show("GRAVITYUI_COPY_LINK", GUI:Tr("GravityUI Discord - press Ctrl+C to copy"), nil, link)
    else
        GUI:Print("Discord: " .. link)
    end
end

local function AddonState(name)
    local A = C_AddOns
    if not A then return "unknown" end
    local ok, loaded = pcall(A.IsAddOnLoaded, name)
    if ok and loaded then return "loaded" end
    if A.DoesAddOnExist then
        local ok2, exists = pcall(A.DoesAddOnExist, name)
        if ok2 and exists then return "installed" end
        return "missing"
    end
    return "missing"
end

-- read-only copy window for long strings (no length limit, text pre-selected)
local copyWin
local function ShowCopy(title, str, hint)
    if not copyWin then
        local c = W:Window("GravityUIProfileCopyString", 560, 300, "")
        c:SetFrameStrata("FULLSCREEN_DIALOG")   -- above the options window (Edit Mode: FULLSCREEN)
        c:SetFrameLevel(220)
        c.hint = W:Label(c, "", 11, "textDim", 520)
        c.hint:SetPoint("TOPLEFT", 20, -56)
        c.box = W:MultiLineBox(c, 520, 150)
        c.box:SetPoint("TOPLEFT", 20, -92)
        -- keep the text read-only: typing restores it
        c.box.editBox:SetScript("OnTextChanged", function(eb, user)
            if user and c.str then eb:SetText(c.str) eb:HighlightText() end
        end)
        local close = W:Button(c, CLOSE or "Close", 120, nil, function() c:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -20, 16)
        copyWin = c
    end
    local c = copyWin
    c.str = str
    c.title:SetText(title)
    c.hint.text:SetText(hint or "Press Ctrl+C to copy.")
    c.box:SetText(str)
    c:Show()
    c.box:HighlightAll()
end

-------------------------------------------------------------------------------
-- Gallery card
-------------------------------------------------------------------------------
local function Card(parent, def, width, onClick)
    local aspect = tonumber(def.imageAspect) or 2
    local imgH = math.floor(width / aspect)
    local c = CreateFrame("Button", nil, parent)
    c:SetSize(width, imgH + 112)
    GUI:CreateBackdrop(c)
    T:Bind(c, function(_, th)
        local pr, pg, pb = th:Color("panel")
        GUI:SetBackdropColor(c, pr, pg, pb, 0.85)
        GUI:SetBorderColor(c, th:Color("border"))
    end, "style")
    W:AddHover(c)

    local img = c:CreateTexture(nil, "ARTWORK")
    img:SetPoint("TOPLEFT", 1, -1)
    img:SetPoint("TOPRIGHT", -1, -1)
    img:SetHeight(imgH - 1)
    if def.thumbPath then img:SetTexture(def.thumbPath) else img:SetColorTexture(0.1, 0.1, 0.12, 1) end

    if not def.supported then
        -- made for the other game version: shown greyed, not importable
        local other = Chip(c, OtherClientText(def), 0.75, 0.77, 0.8)
        other:SetPoint("TOPRIGHT", img, "TOPRIGHT", -8, -8)
        img:SetDesaturated(true)
        c:SetAlpha(0.6)
    elseif not P:IsCommunityAvailable(def) then
        local soon = Chip(c, "Coming soon", 1, 0.75, 0.25)
        soon:SetPoint("TOPRIGHT", img, "TOPRIGHT", -8, -8)
    end

    local name = W:Text(c, 14)
    name:SetPoint("TOPLEFT", img, "BOTTOMLEFT", 10, -10)
    name:SetPoint("RIGHT", -10, 0)
    name:SetText(def.name)

    local by = W:Text(c, 10, "textDim")
    by:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
    by:SetPoint("RIGHT", -10, 0)
    by:SetText(("by %s%s"):format(def.author or "?", def.version and ("  ·  v" .. def.version) or ""))

    local chips = TagChips(c, def)
    -- chips may wrap into more rows: text and card height follow them
    local chipsH = PlaceChips(chips, c, 10, -(imgH + 50), width - 20)
    local textY = imgH + 50 + chipsH + 6

    local short = W:Text(c, 11, "textDim")
    short:SetPoint("TOPLEFT", 10, -textY)
    short:SetPoint("RIGHT", -10, 0)
    short:SetWordWrap(true)
    short:SetMaxLines(2)
    short:SetJustifyV("TOP")
    short:SetText(def.short or def.desc or "")
    c:SetHeight(textY + 38)

    c:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
        onClick(def)
    end)
    return c
end

-------------------------------------------------------------------------------
-- Detail view
-------------------------------------------------------------------------------
local function BuildDetail(view, def, width, onBack)
    local f = CreateFrame("Frame", nil, view)
    f:SetWidth(width)
    local st = { name = def.name, activate = true, spec = "", index = 1, editActivate = true }
    local widgetsToRefresh = {}
    local y = 0

    local back = W:Button(f, "<  Back to gallery", 150, nil, onBack)
    back:SetPoint("TOPLEFT", 0, y)
    y = y - 38

    local title = W:Text(f, 20)
    title:SetPoint("TOPLEFT", 0, y)
    title:SetText(def.name)
    y = y - 28
    local meta = W:Text(f, 11, "textDim")
    meta:SetPoint("TOPLEFT", 0, y)
    local parts = { "by " .. (def.author or "?") }
    if def.version then parts[#parts + 1] = "Version " .. def.version end
    if def.updated then parts[#parts + 1] = "updated " .. def.updated end
    meta:SetText(table.concat(parts, "  ·  "))
    y = y - 22

    -- screenshots with paging
    local aspect = tonumber(def.imageAspect) or 2
    local imgH = math.floor(width / aspect)
    local box = CreateFrame("Frame", nil, f)
    box:SetPoint("TOPLEFT", 0, y)
    box:SetSize(width, imgH)
    GUI:CreateBackdrop(box)
    T:Bind(box, function(_, th) GUI:SetBackdropColor(box, 0, 0, 0, 1) GUI:SetBorderColor(box, th:Color("border")) end, "style")
    local img = box:CreateTexture(nil, "ARTWORK")
    img:SetPoint("TOPLEFT", 1, -1)
    img:SetPoint("BOTTOMRIGHT", -1, 1)
    local paths = def.imagePaths
    local counter = W:Text(box, 11)
    counter:SetPoint("BOTTOMRIGHT", -10, 8)
    local prev = W:Button(box, "<", 30, 44, function() st.index = st.index - 1 f:ShowImage() end)
    prev:SetPoint("LEFT", 8, 0)
    local nxt = W:Button(box, ">", 30, 44, function() st.index = st.index + 1 f:ShowImage() end)
    nxt:SetPoint("RIGHT", -8, 0)
    function f:ShowImage()
        local n = #paths
        if n == 0 then
            img:SetColorTexture(0.08, 0.08, 0.1, 1)
            counter:SetText("No screenshots")
        else
            if st.index < 1 then st.index = n elseif st.index > n then st.index = 1 end
            img:SetTexture(paths[st.index])
            counter:SetText(st.index .. " / " .. n)
        end
        prev:SetShown(n > 1)
        nxt:SetShown(n > 1)
    end
    f:ShowImage()
    y = y - imgH - 12

    local chips = TagChips(f, def)
    y = y - PlaceChips(chips, f, 0, y, width) - 12

    if def.desc and def.desc ~= "" then
        local desc = W:Label(f, def.desc, 12, "text", width)
        desc:SetPoint("TOPLEFT", 0, y)
        y = y - desc:GetHeight() - 14
    end

    -- notes: other addons, resolution / UI scale
    local notes = {}
    if #def.addons > 0 then
        notes[#notes + 1] = "|cffffffffOther addons used by this profile:|r"
        for _, a in ipairs(def.addons) do
            local name = type(a) == "table" and a.name or a
            local shown = type(a) == "table" and a.title or name
            local tag = type(a) == "table" and (a.recommended and " |cff808080(recommended)|r" or a.optional and " |cff808080(optional)|r") or ""
            local s = AddonState(name)
            local status = (s == "loaded" and "|cff55dd55loaded|r")
                or (s == "installed" and "|cffffcc33installed, not enabled|r")
                or (s == "unknown" and "")
                or "|cffff5555not installed|r"
            notes[#notes + 1] = ("   •  %s%s  %s"):format(shown, tag, status)
        end
    end
    if def.resolution or def.uiScale then
        local made = def.resolution and ("Made for " .. def.resolution) or "Made"
        if def.uiScale then made = made .. (" at UI scale %s"):format(def.uiScale) end
        local sw, sh
        if GetPhysicalScreenSize then sw, sh = GetPhysicalScreenSize() end
        local yours = (sw and sh) and ("Your screen: %dx%d, UI scale %.2f."):format(sw, sh, UIParent:GetScale()) or ""
        notes[#notes + 1] = "|cffffffff" .. made .. ".|r " .. yours
        notes[#notes + 1] = "On other resolutions or scales some frames may need a small nudge in Edit Mode."
    end
    if #notes > 0 then
        local n = W:Label(f, table.concat(notes, "\n"), 11, "textDim", width)
        n:SetPoint("TOPLEFT", 0, y)
        y = y - n:GetHeight() - 16
    end

    -- import
    local S = W:Section(f, "Import", width)
    S:SetPoint("TOPLEFT", 0, y)
    local available = P:IsCommunityAvailable(def)
    local nameEdit = S:Edit("Profile name", function() return st.name end, function(v) st.name = v end, false,
        "Imported as a new profile - existing profiles are never overwritten (a free name is used).")
    local specItems = { { value = "", text = GUI.isForever and "No - one profile for all talent groups" or "No - one profile for all specs" } }
    for _, s in ipairs(P:GetClassSpecs()) do specItems[#specItems + 1] = { value = s.id, text = s.name } end
    local act = S:Toggle("Activate right away", function() return st.activate end, function(v) st.activate = v end,
        "Your current profile is backed up before switching.")
    local spec = S:Dropdown(GUI.isForever and "Assign to talent group" or "Assign to specialization", specItems,
        function() return st.spec end,
        function(v) st.spec = v end,
        GUI.isForever
            and "Turns on per-talent-group profiles for this character. The profile becomes active whenever that talent group is active."
            or "Turns on per-spec profiles for this character. The profile becomes active whenever you play that specialization.")
    local btn = S:Button(nil, available and "Import as new profile"
        or (def.supported and "Not available yet" or ("Made for " .. def.clientLabel)), function()
        local ok, res = P:ImportCommunityProfile(def.key, {
            name = U.Trim(st.name or "") ~= "" and st.name or nil,
            activate = st.activate,
            spec = st.spec ~= "" and st.spec or nil,
        })
        if ok then
            GUI:Printf("Community profile imported as %s%s|r.", ACCENT, res)
        else
            GUI:Print("|cffff5555Import failed:|r", res)
        end
    end, "primary")
    local partBtn = S:Button(nil, "More import options...", function()
        local payload, perr = GUI:DecodeString(def.string)
        if not payload then return GUI:Print("|cffff5555Import failed:|r", perr) end
        P:ShowImportPicker(payload, {
            title = "Import - " .. def.name,
            what = ACCENT .. def.name .. "|r",
            onImport = function(keys, target, name, isFull)
                if isFull then
                    if target == "new" then return P:ImportCommunityProfile(def.key, { name = name, activate = true }) end
                    return P:ImportCommunityProfile(def.key, { target = "current" })
                end
                return P:ImportCommunityProfile(def.key, { parts = keys, target = target, name = name })
            end,
        })
    end, nil, "Everything or only some modules (e.g. just the unit frames) - into your current profile "
        .. "(backed up first, can be undone) or a new profile with its own name.")
    if not available then
        for _, w in ipairs({ nameEdit, act, spec, btn, partBtn }) do W:SetEnabled(w, false) end
    else
        S:DependsOn(act, function() return st.spec == "" end)
    end
    y = y - S.layoutHeight - 8
    if not available then
        local msg = def.supported
            and "This entry is a preview - the profile string will be added with a later update."
            or ("This profile is made for %s - its settings and layouts do not fit %s.")
                :format(def.clientLabel, GUI.isForever and "WoW Forever" or "Retail")
        local soon = W:Label(f, msg, 11, "textDim", width)
        soon:SetPoint("TOPLEFT", 0, y)
        y = y - soon:GetHeight() - 8
    end

    -- additional setups: Blizzard Edit Mode, BigWigs, other addon strings
    local extraSection
    if def.hasAdditional and def.supported then
        y = y - 8
        local X = W:Section(f, "Additional Setups", width)
        X:SetPoint("TOPLEFT", 0, y)
        extraSection = X
        local layoutName = def.editModeName or def.name
        if def.editMode then
            local imp = X:Button("Blizzard Edit Mode layout", "Import & reload", function()
                local can, why = P:CanImportEditMode()
                if not can then return GUI:Print("|cffff5555Edit Mode import:|r", why) end
                W:Confirm(("Add the Edit Mode layout as a new account layout |cff30d1ff%s|r%s?\n\nYour layouts are not changed. The UI reloads afterwards so Blizzard applies it cleanly.")
                    :format(layoutName, st.editActivate and " and activate it" or ""), function()
                    local ok, res = P:ImportEditModeLayout(def.editMode, layoutName, st.editActivate)
                    if not ok then return GUI:Print("|cffff5555Edit Mode import failed:|r", res) end
                    GUI:Printf("Edit Mode layout %s%s|r added - reloading.", ACCENT, res)
                    ReloadUI()
                end)
            end, "primary", "Adds a new account layout (a free name is used, nothing is overwritten), then reloads the UI. Not in combat.")
            X:Button(nil, "Copy string", function()
                ShowCopy("Blizzard Edit Mode layout", def.editMode,
                    "Press Ctrl+C. Then open Edit Mode (Esc > Edit Mode), click the layout dropdown and choose Import.")
            end)
            X:Toggle("Activate the imported layout", function() return st.editActivate end,
                function(v) st.editActivate = v end, "Switch Edit Mode to the new layout right away.")
            X:Skip()
            X:DependsOn(imp, function() return not InCombatLockdown() end)
            widgetsToRefresh[#widgetsToRefresh + 1] = imp
        end
        local function BigWigsRow(label, str, kind)
            local b = X:Button(label, "Import into BigWigs", function()
                local ok, res = P:ImportBigWigs(str, def.name, kind, function(accepted)
                    if accepted then GUI:Printf("BigWigs: %s imported.", label) else GUI:Print("BigWigs: import declined.") end
                end)
                if not ok then GUI:Print("|cffff5555BigWigs import:|r", res) end
            end, "primary", "Opens BigWigs' own confirmation dialog. Needs BigWigs to be loaded.")
            X:Button(nil, "Copy string", function()
                ShowCopy(label, str, "Press Ctrl+C. Then paste it in BigWigs (/bw > Profiles > Import).")
            end)
            X:DependsOn(b, function() return P:BigWigsAvailable() and not InCombatLockdown() end)
            widgetsToRefresh[#widgetsToRefresh + 1] = b
        end
        if def.bigwigs then BigWigsRow("BigWigs profile", def.bigwigs, "profile") end
        if def.bigwigsBosses then BigWigsRow("BigWigs boss settings", def.bigwigsBosses, "bosses") end
        for _, e in ipairs(def.extras) do
            X:Button(e.title, "Copy string", function()
                ShowCopy(e.title, e.string, e.note or ("Press Ctrl+C, then import it in " .. e.title .. "."))
            end, nil, e.note)
        end
        y = y - X.layoutHeight - 6
        local hints = {}
        if def.editMode then
            hints[#hints + 1] = "Edit Mode: Blizzard offers no way to add a layout without a reload, so the import reloads your UI. "
                .. "Prefer doing it yourself? Copy the string and use Edit Mode > Layouts > Import."
        end
        if (def.bigwigs or def.bigwigsBosses) then
            hints[#hints + 1] = P:BigWigsAvailable() and "BigWigs: you confirm the import in BigWigs' own dialog."
                or "|cffffcc33BigWigs is not loaded|r - enable it to import directly, or copy the string."
        end
        if #hints > 0 then
            local h = W:Label(f, table.concat(hints, "\n"), 11, "textDim", width)
            h:SetPoint("TOPLEFT", 0, y)
            y = y - h:GetHeight() - 8
        end
    end

    f.section = S
    f:SetHeight(-y)
    f.layoutHeight = -y
    function f:Refresh()
        S:Refresh()
        if extraSection then extraSection:Refresh() end
        for _, w in ipairs(widgetsToRefresh) do w:Refresh() end
    end
    return f
end

-------------------------------------------------------------------------------
-- Tab builder
-------------------------------------------------------------------------------
function CU.Build(content, width)
    local L = W:Layout(content, width)
    local defs = P:GetCommunityProfiles(true)     -- incl. other game versions (hidden by the filter)
    local own = P:GetCommunityProfiles()
    local hasOther = #defs > #own
    L:Text("Ready-made layouts from the GravityUI community, shipped with the addon. Click a profile to see "
        .. "screenshots and details, then import it as a new profile - your own profiles stay untouched.")

    if #own > 1 or hasOther then
        local roleItems = { { value = "", text = "All roles" } }
        for _, r in ipairs(ROLE_ORDER) do roleItems[#roleItems + 1] = { value = r, text = ROLE[r].label } end
        local classItems, seen = { { value = "", text = "All classes" } }, {}
        for _, d in ipairs(own) do
            if d.class and not seen[d.class] and not (GUI.isForever and NOT_IN_FOREVER[d.class]) then
                seen[d.class] = true
                classItems[#classItems + 1] = { value = d.class, text = ClassName(d.class) }
            end
        end
        local S = L:Section("Filter")
        S:Dropdown("Role", roleItems, function() return filter.role end, function(v) filter.role = v CU.Relayout() end)
        S:Dropdown("Class", classItems, function() return filter.class end, function(v) filter.class = v CU.Relayout() end)
        if hasOther then
            S:Toggle("Show profiles for other game versions", function() return filter.other end,
                function(v) filter.other = v CU.Relayout() end,
                (GUI.isForever and "Retail" or "WoW Forever") .. " profiles are shown greyed out - they cannot be imported here.")
        end
    end

    local W0 = L.width
    local view = CreateFrame("Frame", nil, content)
    view:SetSize(W0, 10)
    view.layoutHeight = 10
    L:Add(view)
    local _, _, _, _, topY = view:GetPoint(1)
    topY = -(topY or 0)

    local function Resize(h)
        view:SetHeight(h)
        content:SetHeight(topY + h + W.PADDING)
    end
    local function ScrollTop()
        local sf = content:GetParent()
        if sf and sf.ScrollTo then sf:ScrollTo(0) end
    end

    -- grid
    local grid = CreateFrame("Frame", nil, view)
    grid:SetPoint("TOPLEFT")
    grid:SetWidth(W0)
    local cols = (W0 >= 780) and 3 or 2
    local cardW = math.floor((W0 - GAP * (cols - 1)) / cols)
    local cards = {}
    local details = {}
    local current

    local function ShowGrid()
        if current then current:Hide() end
        current = nil
        grid:Show()
        Resize(grid:GetHeight())
        ScrollTop()
    end
    local function ShowDetail(def)
        local d = details[def.key]
        if not d then
            d = BuildDetail(view, def, W0, ShowGrid)
            d:SetPoint("TOPLEFT")
            details[def.key] = d
        end
        grid:Hide()
        if current and current ~= d then current:Hide() end
        current = d
        d:Show()
        d:Refresh()
        Resize(d.layoutHeight)
        ScrollTop()
    end

    for _, def in ipairs(defs) do cards[#cards + 1] = Card(grid, def, cardW, ShowDetail) end

    -- footer: no submissions in the addon - point to Discord
    local foot = CreateFrame("Frame", nil, grid)
    foot:SetSize(W0, 46)
    GUI:CreateBackdrop(foot)
    T:Bind(foot, function(_, th)
        local pr, pg, pb = th:Color("panel")
        GUI:SetBackdropColor(foot, pr, pg, pb, 0.7)
        GUI:SetBorderColor(foot, th:Color("border"))
    end, "style")
    local ft = W:Text(foot, 12)
    ft:SetPoint("LEFT", 14, 0)
    ft:SetText("Want your profile here? Join our Discord and show us your setup.")
    local dbtn = W:Button(foot, "Join our Discord", 150, nil, OpenDiscord, "primary")
    dbtn:SetPoint("RIGHT", -10, 0)
    if GUI.Media.tex.discord then
        local ic = dbtn:CreateTexture(nil, "OVERLAY")
        ic:SetTexture(GUI.Media.tex.discord)
        ic:SetSize(14, 14)
        ic:SetPoint("LEFT", 10, 0)
    end

    function CU.Relayout()
        local i, rowH, y = 0, 0, 0
        for idx, c in ipairs(cards) do
            local def = defs[idx]
            if Matches(def) then
                local col = i % cols
                if col == 0 and i > 0 then
                    y = y - rowH - GAP
                    rowH = 0
                end
                c:ClearAllPoints()
                c:SetPoint("TOPLEFT", grid, "TOPLEFT", col * (cardW + GAP), y)
                c:Show()
                rowH = math.max(rowH, c:GetHeight())
                i = i + 1
            else
                c:Hide()
            end
        end
        if i == 0 then
            grid.empty = grid.empty or W:Text(grid, 12, "textDim")
            grid.empty:SetPoint("TOPLEFT", 0, 0)
            grid.empty:SetText("No profile matches this filter.")
            grid.empty:Show()
            rowH = 20
        elseif grid.empty then
            grid.empty:Hide()
        end
        y = y - rowH - GAP * 2
        foot:ClearAllPoints()
        foot:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, y)
        local h = -y + foot:GetHeight()
        grid:SetHeight(h)
        if grid:IsShown() then Resize(h) end
    end
    CU.Relayout()

    function view:Refresh()
        if current and current.Refresh then current:Refresh() end
    end
    return L
end
