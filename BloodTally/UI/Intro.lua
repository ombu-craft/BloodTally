local ADDON, KB = ...
local L = KB.L

-- The "intro" window: one fancy window (UI/Fancy.lua) with two tabs.
--   Welcome   - shown once on install (also /btally welcome): the three views and a
--               quick setup list.
--   What's new - /btally news, the Settings buttons, the update line in chat: the
--               newest MAX_NEWS versions of KB.Changelog (Changelog.lua). Versions
--               released since the one the player had before updating get a NEW
--               badge, and the tab a gold dot until it is opened. At the very bottom,
--               only seen by those who scroll down, a note points to CurseForge.
-- Each tab is drawn in a scrolling area. Switching tab (or language) rebuilds the
-- window in place, which keeps the code simple and the text in the right language.

local Intro = { MAX_NEWS = 8 }
KB.Intro = Intro

local W, H = 500, 660
local BOTTOM = 64            -- room under the scroll area for the big button
local MARGIN_L, MARGIN_R = 26, 40
local CW = W - MARGIN_L - MARGIN_R
local frame

-- Versions -------------------------------------------------------------------------

local function parts(v)
    local t = {}
    for n in tostring(v or ""):gmatch("%d+") do t[#t + 1] = tonumber(n) end
    return t
end

-- -1, 0 or 1 as a is older than, equal to or newer than b ("0.12.1" style).
function KB.CompareVersions(a, b)
    local x, y = parts(a), parts(b)
    for i = 1, math.max(#x, #y) do
        local p, q = x[i] or 0, y[i] or 0
        if p ~= q then return p < q and -1 or 1 end
    end
    return 0
end

-- The changelog version released just before `version` (nil if unknown).
function KB.PreviousVersion(version)
    for i, e in ipairs(KB.Changelog or {}) do
        if e.version == version then
            local prev = KB.Changelog[i + 1]
            return prev and prev.version
        end
    end
end

-- New since the version the player had before the last update (settings.newsSince).
local function isNew(entry)
    local since = BloodTallyDB.settings.newsSince
    if not since then return false end
    return KB.CompareVersions(entry.version, since) > 0
        and KB.CompareVersions(entry.version, KB.Version()) <= 0
end

-- True while there are NEW versions the player has not looked at yet.
local function unseenNews()
    local s = BloodTallyDB.settings
    if s.newsSeen == KB.Version() then return false end
    for i, e in ipairs(KB.Changelog or {}) do
        if i > Intro.MAX_NEWS then break end
        if isNew(e) then return true end
    end
    return false
end

-- Small helpers -------------------------------------------------------------------------

local function themeName(id)
    local text = L["theme_" .. id]
    if text == "theme_" .. id then text = KB.Themes.list[id].label end
    return text
end

-- Next (dir = 1) or previous (dir = -1) entry of `list` after `current`.
local function cycle(list, current, dir)
    for i, v in ipairs(list) do
        if v == current then return list[(i - 1 + dir) % #list + 1] end
    end
    return list[1]
end

local function dateText(d)
    if type(d) ~= "table" then return "" end
    if KB.GetLanguage() == "en" then return ("%d-%02d-%02d"):format(d[1], d[2], d[3]) end
    return ("%02d/%02d/%d"):format(d[3], d[2], d[1])
end

-- Welcome tab -------------------------------------------------------------------------------
-- Draws into `c` (the scroll child, CW wide) from y and returns the final y.

local function buildWelcome(f, c, y)
    local F, C = KB.Fancy, KB.Fancy.C
    local s = BloodTallyDB.settings

    local intro = F.fs(c, 13, C.text, "CENTER")
    intro:SetPoint("TOP", 0, y)
    intro:SetWidth(CW - 20)
    intro:SetSpacing(3)
    intro:SetText(L.welcome_intro)
    y = y - intro:GetStringHeight() - 18

    -- What the addon has: one line per view, with an icon.
    local features = {
        { "Interface\\Icons\\INV_Misc_Book_09", L.welcome_records_t, L.welcome_records_d },
        { "Interface\\Icons\\INV_Banner_02", L.welcome_board_t, L.welcome_board_d },
        { "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", L.welcome_vendettas_t, L.welcome_vendettas_d },
    }
    for _, ft in ipairs(features) do
        local icon = c:CreateTexture(nil, "ARTWORK")
        icon:SetSize(32, 32)
        icon:SetPoint("TOPLEFT", 10, y)
        icon:SetTexture(ft[1])
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local frameTex = c:CreateTexture(nil, "BORDER")
        F.paint(frameTex, C.goldDim, 0.9)
        frameTex:SetPoint("TOPLEFT", icon, -1, 1)
        frameTex:SetPoint("BOTTOMRIGHT", icon, 1, -1)

        local name = F.fs(c, 13, C.gold)
        name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 12, 0)
        name:SetText(ft[2])
        local desc = F.fs(c, 11, C.text)
        desc:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
        desc:SetWidth(CW - 10 - 32 - 12 - 10)
        desc:SetJustifyV("TOP")
        desc:SetSpacing(2)
        desc:SetText(ft[3])
        y = y - math.max(36, 16 + desc:GetStringHeight()) - 12
    end

    -- Quick setup: a list of rows; click to go forward, right-click to go back.
    y = y - 4
    local more = F.textLink(c, L.welcome_all_settings .. "  >", function() f:Hide(); KB.Window.OpenSettings() end)
    more:SetPoint("TOPRIGHT", -4, y - 4)
    y = F.section(c, L.welcome_setup, y, 0)

    local langs = { "auto", "en", "es", "pt" }
    local setupRows = {
        { label = L.set_language,
          value = function()
              local code = s.lang or "auto"
              if code == "auto" then
                  return L.lang_auto .. " (" .. (KB.languageNames[KB.DetectLanguage()] or "?") .. ")"
              end
              return KB.languageNames[code] or code
          end,
          change = function(dir)
              s.lang = cycle(langs, s.lang or "auto", dir)
              KB.ApplyLanguage()
              KB.Window.Rebuild()
              if KB.Options then KB.Options.Refresh() end
              Intro.Show("welcome")   -- redraw this window in the new language
              return true
          end },
        { label = L.set_theme,
          value = function() return themeName(s.theme or KB.Themes.defaultId) end,
          change = function(dir) KB.Window.SetTheme(cycle(KB.Themes.order, s.theme or KB.Themes.defaultId, dir)) end },
        { label = L.set_share, bool = function() return KB.Sync.IsSharing() end,
          change = function() KB.Sync.SetSharing(not KB.Sync.IsSharing()) end },
        { label = L.welcome_minimap, bool = function() return not s.minimapHidden end,
          change = function() KB.SetMinimapHidden(not s.minimapHidden) end },
        { label = L.set_vendetta_alert, bool = function() return s.vendettaAlert and true or false end,
          change = function() s.vendettaAlert = not s.vendettaAlert end },
        { label = L.set_announce, bool = function() return s.announce and true or false end,
          change = function() s.announce = not s.announce end },
    }

    local ROW = 28
    for i, def in ipairs(setupRows) do
        local r = CreateFrame("Button", nil, c)
        r:SetPoint("TOPLEFT", 0, y)
        r:SetPoint("TOPRIGHT", 0, y)
        r:SetHeight(ROW)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        local stripe = r:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.035 or 0)
        local hl = r:CreateTexture(nil, "ARTWORK")
        hl:SetAllPoints()
        F.gradient(hl, "HORIZONTAL", C.blood, 0.75, C.blood, 0.15)   -- red fading to the right
        hl:Hide()
        local edge = r:CreateTexture(nil, "OVERLAY")
        F.paint(edge, C.gold, 1)
        edge:SetPoint("TOPLEFT")
        edge:SetPoint("BOTTOMLEFT")
        edge:SetWidth(2)
        edge:Hide()

        local marker = F.fs(r, 13, C.gold, "LEFT")
        marker:SetPoint("LEFT", 8, 0)
        marker:SetText(">")
        marker:Hide()
        local label = F.fs(r, 13, C.text, "LEFT")
        label:SetPoint("LEFT", 22, 0)
        label:SetText(def.label)
        local value = F.fs(r, 13, C.gold, "RIGHT")
        value:SetPoint("RIGHT", -10, 0)

        local function update()
            if def.bool then
                local on = def.bool()
                value:SetText(on and L.opt_on or L.opt_off)
                local vc = on and C.gold or C.muted
                value:SetTextColor(vc[1], vc[2], vc[3])
            else
                value:SetText(def.value())
            end
        end
        local function hover(on)
            hl:SetShown(on)
            edge:SetShown(on)
            marker:SetShown(on)
            local lc = on and C.gold or C.text
            label:SetTextColor(lc[1], lc[2], lc[3])
        end
        r:SetScript("OnEnter", function() hover(true) end)
        r:SetScript("OnLeave", function() hover(false) end)
        r:SetScript("OnClick", function(_, button)
            if def.change(button == "RightButton" and -1 or 1) then return end   -- window was rebuilt
            update()
            if KB.Options then KB.Options.Refresh() end
            if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            end
        end)
        update()
        y = y - ROW
    end

    -- Privacy note (what "share" means) and how to use the list.
    y = y - 12
    local note = F.fs(c, 10, C.muted, "CENTER")
    note:SetPoint("TOP", 0, y)
    note:SetWidth(CW - 30)
    note:SetSpacing(3)
    note:SetText(L.welcome_share .. "\n" .. L.welcome_footer)
    return y - note:GetStringHeight() - 8
end

-- What's new tab ------------------------------------------------------------------------------

local function buildNews(f, c, y)
    local F, C = KB.Fancy, KB.Fancy.C

    -- One block per version: "v0.13.0  [NEW]", date on the right, rule, bullets.
    for i, e in ipairs(KB.Changelog or {}) do
        if i > Intro.MAX_NEWS then break end
        local ver = F.fs(c, 20, C.gold, "LEFT", F.TITLE_FONT)
        ver:SetShadowOffset(1, -1)
        ver:SetPoint("TOPLEFT", 0, y)
        ver:SetText("v" .. e.version)

        if isNew(e) then
            local badge = CreateFrame("Frame", nil, c)
            local text = F.fs(badge, 9, C.gold, "CENTER")
            text:SetPoint("CENTER", 0, 0)
            text:SetText(L.news_new)
            badge:SetSize(text:GetStringWidth() + 12, 15)
            badge:SetPoint("LEFT", ver, "RIGHT", 10, 1)
            local bg = badge:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            F.gradient(bg, "VERTICAL", C.bloodHi, 1, C.blood, 1)
            F.outline(badge, C.goldDim, 1, 0)
        end

        local when = F.fs(c, 11, C.muted, "RIGHT")
        when:SetPoint("TOPRIGHT", 0, y - 7)
        when:SetText(dateText(e.date))

        y = y - 27
        local rule = c:CreateTexture(nil, "ARTWORK")
        F.gradient(rule, "HORIZONTAL", C.goldDim, 0.9, C.goldDim, 0.1)
        rule:SetPoint("TOPLEFT", 0, y)
        rule:SetSize(CW, 1)
        y = y - 10

        for _, item in ipairs(e.items or {}) do
            F.diamond(c, 5, y - 7, 5, C.goldDim)
            local t = F.fs(c, 12, C.text)
            t:SetPoint("TOPLEFT", 16, y)
            t:SetWidth(CW - 16)
            t:SetJustifyV("TOP")
            t:SetSpacing(2)
            t:SetText(item[KB.GetLanguage()] or item.en or "")
            y = y - t:GetStringHeight() - 8
        end
        y = y - 16
    end

    -- Closing note, centred under a small ornament.
    y = y - 4
    F.ornament(c, CW / 2 - 70, CW / 2 + 70, y, 16)
    y = y - 16
    local note = F.fs(c, 11, C.muted, "CENTER")
    note:SetPoint("TOP", 0, y)
    note:SetWidth(CW - 40)
    note:SetSpacing(3)
    note:SetText(L.news_older)
    return y - note:GetStringHeight() - 12
end

-- Window -----------------------------------------------------------------------------------------

-- Tab row under the banner: gold text and underline on the active tab, muted on the
-- other, a gold dot on What's new while it has unseen NEW versions.
local function buildTabs(f, y, active)
    local F, C = KB.Fancy, KB.Fancy.C
    local defs = { { key = "welcome", label = L.intro_tab_welcome }, { key = "news", label = L.intro_tab_news } }
    local GAP = 36
    local buttons, total = {}, 0
    for i, d in ipairs(defs) do
        local b = CreateFrame("Button", nil, f)
        b.text = F.fs(b, 14, C.muted, "CENTER")
        b.text:SetPoint("CENTER")
        b.text:SetText(d.label)
        b:SetSize(b.text:GetStringWidth() + 16, 24)
        total = total + b:GetWidth() + (i > 1 and GAP or 0)
        local on = d.key == active
        local col = on and C.gold or C.muted
        b.text:SetTextColor(col[1], col[2], col[3])
        if on then
            local u = b:CreateTexture(nil, "ARTWORK")
            F.paint(u, C.gold, 1)
            u:SetPoint("BOTTOMLEFT", 6, 0)
            u:SetPoint("BOTTOMRIGHT", -6, 0)
            u:SetHeight(2)
        else
            b:SetScript("OnEnter", function(self) self.text:SetTextColor(C.text[1], C.text[2], C.text[3]) end)
            b:SetScript("OnLeave", function(self) self.text:SetTextColor(C.muted[1], C.muted[2], C.muted[3]) end)
            b:SetScript("OnClick", function() Intro.Show(d.key) end)
        end
        if d.key == "news" and not on and unseenNews() then
            local dot = b:CreateTexture(nil, "OVERLAY")
            F.paint(dot, C.gold, 1)
            dot:SetSize(6, 6)
            dot:SetPoint("LEFT", b.text, "RIGHT", 5, 3)
            if dot.SetRotation then dot:SetRotation(math.rad(45)) end
        end
        buttons[i] = b
    end
    local x = (W - total) / 2
    for _, b in ipairs(buttons) do
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
        x = x + b:GetWidth() + GAP
    end
    y = y - 26
    local rule = f:CreateTexture(nil, "ARTWORK")
    F.paint(rule, C.goldDim, 0.35)
    rule:SetPoint("TOPLEFT", 24, y)
    rule:SetPoint("TOPRIGHT", -24, y)
    rule:SetHeight(1)
    return y - 12
end

-- Opens (or redraws) the window on `tab`: "welcome" (default) or "news".
function Intro.Show(tab)
    tab = (tab == "news") and "news" or "welcome"
    local F, C = KB.Fancy, KB.Fancy.C
    local s = BloodTallyDB.settings
    if tab == "news" then s.newsSeen = KB.Version() end

    local f = F.window("BloodTallyIntroFrame", W, frame)
    frame = f
    f:SetHeight(H)

    local top = F.banner(f, W, "BloodTally", L.welcome_tagline .. "  ·  v" .. KB.Version(), s.minimapIcon)
    top = buildTabs(f, top + 4, tab)
    local viewH = H + top - BOTTOM            -- top is negative

    local sf = CreateFrame("ScrollFrame", nil, f)
    sf:SetPoint("TOPLEFT", MARGIN_L, top)
    sf:SetPoint("BOTTOMRIGHT", -MARGIN_R, BOTTOM)
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(CW, 1)
    sf:SetScrollChild(child)

    local endY = (tab == "news" and buildNews or buildWelcome)(f, child, -2)
    local contentH = -endY
    child:SetHeight(contentH)

    -- Thin gold scrollbar on the right, and the mouse wheel anywhere in the window.
    local maxScroll = math.max(0, contentH - viewH)
    local track = f:CreateTexture(nil, "ARTWORK")
    F.paint(track, C.goldDim, 0.25)
    track:SetPoint("TOPRIGHT", -24, top)
    track:SetSize(3, viewH)
    local thumbH = math.max(30, viewH * viewH / math.max(contentH, 1))
    local thumb = f:CreateTexture(nil, "OVERLAY")
    F.paint(thumb, C.gold, 0.9)
    thumb:SetSize(3, thumbH)

    local function setScroll(v)
        v = math.max(0, math.min(maxScroll, v))
        sf:SetVerticalScroll(v)
        thumb:ClearAllPoints()
        local ratio = maxScroll > 0 and v / maxScroll or 0
        thumb:SetPoint("TOPRIGHT", f, "TOPRIGHT", -24, top - (viewH - thumbH) * ratio)
    end
    setScroll(0)
    if maxScroll == 0 then
        track:Hide()
        thumb:Hide()
    else
        -- Soft fade where the content disappears under the bottom edge.
        local fade = CreateFrame("Frame", nil, f)
        fade:SetFrameLevel(sf:GetFrameLevel() + 5)
        fade:SetPoint("BOTTOMLEFT", sf, "BOTTOMLEFT", 0, 0)
        fade:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", 0, 0)
        fade:SetHeight(18)
        local ft = fade:CreateTexture(nil, "OVERLAY")
        ft:SetAllPoints()
        F.gradient(ft, "VERTICAL", { 0.03, 0.02, 0.025 }, 0, { 0.03, 0.02, 0.025 }, 0.9)
    end
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta) setScroll(sf:GetVerticalScroll() - delta * 40) end)

    local button = F.redButton(f, tab == "news" and L.news_close or L.welcome_finish, 220, 32)
    button:SetPoint("BOTTOM", 0, 20)
    button:SetScript("OnClick", function() f:Hide() end)

    f:Show()
end
