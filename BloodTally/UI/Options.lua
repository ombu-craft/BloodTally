local ADDON, KB = ...
local L = KB.L

-- BloodTally's page in the game's Options > AddOns list. It has the same settings as
-- the Settings tab of the main window, drawn with the game's own widgets (check
-- boxes, arrow pickers, red buttons) so it looks like the rest of that menu: one
-- column of sections in a scrolling area, under a fixed title row.
-- The page is a canvas: we draw it ourselves when it is first shown, and redraw it
-- if the language changed since. Every control registers a function in `refreshers`
-- that re-reads the saved value, so changes made elsewhere show up here.

local Options = {}
KB.Options = Options

local panel = CreateFrame("Frame")
panel.name = "BloodTally"
local content, body, builtLang   -- content: whole page; body: the scrolling part
local refreshers = {}
local resetArmed = false

local LABEL_X = 24          -- setting labels (section titles sit at 8)
local CTRL_X = 300          -- controls
local ROW_H = 32
local SECTION_GAP = 22      -- extra space above each section title

local function themeName(id)
    local text = L["theme_" .. id]
    if text == "theme_" .. id then text = KB.Themes.list[id].label end
    return text
end

local function cycle(list, current, dir)
    for i, v in ipairs(list) do
        if v == current then return list[(i - 1 + dir) % #list + 1] end
    end
    return list[1]
end

-- Closes the game's options window (our windows open behind it otherwise).
local function closeGameOptions()
    if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
    if InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then HideUIPanel(InterfaceOptionsFrame) end
end

function Options.Refresh()
    if not content then return end
    if builtLang ~= KB.GetLanguage() then
        if panel:IsVisible() then Options.Build() else content:Hide(); content = nil end
        return
    end
    for _, fn in ipairs(refreshers) do fn() end
end

-- Widgets (all placed in `body` at a y from its top) -----------------------------------

local function header(text, y)
    local fs = body:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
    fs:SetPoint("TOPLEFT", 8, y)
    fs:SetText(text)
end

local function label(text, y)
    local fs = body:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetPoint("TOPLEFT", LABEL_X, y - 6)
    fs:SetWidth(CTRL_X - LABEL_X - 16)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
end

local function check(text, y, get, set)
    label(text, y)
    local cb = CreateFrame("CheckButton", nil, body, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    cb:SetPoint("TOPLEFT", CTRL_X, y + 1)
    cb:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        Options.Refresh()
    end)
    refreshers[#refreshers + 1] = function() cb:SetChecked(get() and true or false) end
end

local function arrowButton(dir)
    local b = CreateFrame("Button", nil, body)
    b:SetSize(24, 24)
    local name = dir < 0 and "Prev" or "Next"
    b:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "Page-Up")
    b:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "Page-Down")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    return b
end

-- "< value >": the arrows step through the choices.
local function picker(text, y, getText, step)
    label(text, y)
    local prev = arrowButton(-1)
    prev:SetPoint("TOPLEFT", CTRL_X - 2, y)
    local box = CreateFrame("Frame", nil, body, "BackdropTemplate")
    box:SetSize(150, 22)
    box:SetPoint("LEFT", prev, "RIGHT", 2, 0)
    box:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    box:SetBackdropColor(0.08, 0.08, 0.1, 0.9)
    box:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
    local value = box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    value:SetPoint("CENTER")
    local nxt = arrowButton(1)
    nxt:SetPoint("LEFT", box, "RIGHT", 2, 0)
    prev:SetScript("OnClick", function() step(-1) Options.Refresh() end)
    nxt:SetScript("OnClick", function() step(1) Options.Refresh() end)
    refreshers[#refreshers + 1] = function() value:SetText(getText()) end
end

local function button(text, y, w, onClick)
    local b = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetPoint("TOPLEFT", CTRL_X, y)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

-- Page -------------------------------------------------------------------------------------

function Options.Build()
    if content then content:Hide() end
    content = CreateFrame("Frame", nil, panel)
    content:SetAllPoints()
    refreshers = {}
    builtLang = KB.GetLanguage()
    local s = BloodTallyDB.settings

    -- Fixed title row: name, version, and buttons to open the addon's own windows.
    local title = content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("BloodTally")
    local sub = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("v" .. KB.Version() .. "  ·  " .. L.welcome_tagline)

    local open = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
    open:SetSize(150, 22)
    open:SetPoint("TOPRIGHT", -16, -14)
    open:SetText(L.opt_open_window)
    open:SetScript("OnClick", function() closeGameOptions(); KB.Window.Open() end)
    local news = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
    news:SetSize(120, 22)
    news:SetPoint("RIGHT", open, "LEFT", -6, 0)
    news:SetText(L.news_btn)
    news:SetScript("OnClick", function() closeGameOptions(); KB.Intro.Show("news") end)

    local line = content:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.12)
    line:SetPoint("TOPLEFT", 16, -56)
    line:SetPoint("TOPRIGHT", -16, -56)
    line:SetHeight(1)

    -- Scrolling body with the settings, one section under the other.
    local scroll = CreateFrame("ScrollFrame", nil, content, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 8, -64)
    scroll:SetPoint("BOTTOMRIGHT", -30, 8)
    body = CreateFrame("Frame", nil, scroll)
    body:SetSize(math.max(520, (panel:GetWidth() or 0) - 40), 1)
    scroll:SetScrollChild(body)

    local y = -4
    local function section(text)
        if y < -4 then y = y - SECTION_GAP end
        header(text, y)
        y = y - 30
    end
    local function nextRow() y = y - ROW_H end

    section(L.set_appearance)
    picker(L.set_theme, y,
        function() return themeName(s.theme or KB.Themes.defaultId) end,
        function(dir) KB.Window.SetTheme(cycle(KB.Themes.order, s.theme or KB.Themes.defaultId, dir)) end)
    nextRow()
    picker(L.set_scale, y,
        function() return ("%.1f"):format(s.scale or 1) end,
        function(dir)
            s.scale = math.max(0.6, math.min(1.4, math.floor(((s.scale or 1) + dir * 0.1) * 10 + 0.5) / 10))
            KB.Window.ApplySettings()
        end)
    nextRow()
    picker(L.set_opacity, y,
        function() return ("%.1f"):format(s.alpha or 1) end,
        function(dir)
            s.alpha = math.max(0.4, math.min(1, math.floor(((s.alpha or 1) + dir * 0.1) * 10 + 0.5) / 10))
            KB.Window.ApplySettings()
        end)
    nextRow()
    picker(L.set_language, y,
        function()
            local code = s.lang or "auto"
            if code == "auto" then
                return L.lang_auto .. " (" .. (KB.languageNames[KB.DetectLanguage()] or "?") .. ")"
            end
            return KB.languageNames[code] or code
        end,
        function(dir)
            s.lang = cycle({ "auto", "en", "es", "pt" }, s.lang or "auto", dir)
            KB.ApplyLanguage()
            KB.Window.Rebuild()
        end)
    nextRow()

    section(L.set_minimap)
    check(L.set_minimap_show, y, function() return not s.minimapHidden end,
        function(on) KB.SetMinimapHidden(not on) end)
    nextRow()
    label(L.set_icon, y)
    button(L.icon_btn, y, 150, function() closeGameOptions(); KB.ShowIconPicker() end)
    nextRow()

    section(L.set_guild)
    check(L.set_share, y, function() return KB.Sync.IsSharing() end,
        function(on) KB.Sync.SetSharing(on) end)
    nextRow()

    section(L.set_chat)
    check(L.set_announce, y, function() return s.announce end,
        function(on) s.announce = on end)
    nextRow()

    section(L.set_vendettas)
    check(L.set_vendetta_alert, y, function() return s.vendettaAlert end,
        function(on) s.vendettaAlert = on end)
    nextRow()
    check(L.set_vendetta_sound, y, function() return s.vendettaSound end,
        function(on) s.vendettaSound = on end)
    nextRow()
    check(L.set_vendetta_emote, y, function() return s.vendettaEmote end,
        function(on) s.vendettaEmote = on end)
    nextRow()

    section(L.set_vendetta_guild)
    check(L.set_vendetta_share, y, function() return KB.VendettaNet.IsSharing() end,
        function(on) KB.VendettaNet.SetSharing(on) if on then KB.print(L.vnet_share_on) end end)
    nextRow()
    check(L.set_vendetta_watch, y, function() return KB.VendettaNet.IsWatching() end,
        function(on) KB.VendettaNet.SetWatching(on) end)
    nextRow()

    section(L.set_data)
    label(L.set_reset, y)
    local reset = button("", y, 220, function()
        if resetArmed then
            resetArmed = false
            BloodTallyDB.records = {}
            KB.Fire("RECORDS_RESET")
            KB.print(L.reset_done)
            Options.Refresh()
            return
        end
        resetArmed = true
        C_Timer.After(5, function() resetArmed = false Options.Refresh() end)
        Options.Refresh()
    end)
    refreshers[#refreshers + 1] = function()
        reset:SetText(resetArmed and L.set_reset_confirm or L.set_reset_btn)
    end
    nextRow()
    check(L.set_debug, y, function() return s.debug end,
        function(on)
            s.debug = on
            if on then BloodTallyDB.debug = {} end
        end)
    nextRow()

    body:SetHeight(-y + 8)
    Options.Refresh()
end

panel:SetScript("OnShow", function()
    if not BloodTallyDB then return end
    if not content or builtLang ~= KB.GetLanguage() then Options.Build() else Options.Refresh() end
end)

-- Registration: the Settings API (current clients) or the old Interface Options.
if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
    local category = Settings.RegisterCanvasLayoutCategory(panel, "BloodTally")
    Settings.RegisterAddOnCategory(category)
    Options.category = category
elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
end

-- Opens the game's options on this page (/btally options).
function Options.Open()
    if Options.category and Settings and Settings.OpenToCategory then
        local id = Options.category.GetID and Options.category:GetID() or Options.category.ID
        Settings.OpenToCategory(id)
    elseif InterfaceOptionsFrame_OpenToCategory then
        -- The old frame often needs two calls to land on the right page.
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end
