local ADDON, KB = ...

-- Window themes. A theme supplies colors and a few widget factories; the window
-- code (Window.lua) only talks to this interface, so adding a theme means
-- calling Themes.Register once with a table like the two below.
--
-- Interface of a theme:
--   id, label
--   contentTop  optional: pixels the content is pushed down (room for a tab row)
--   colors      text, muted, accent, kill, death, gold, border, panel, raised,
--               stripeAlpha, hoverAlpha, selAlpha
--   createWindow(name, width, height) -> frame, bar   (draggable, with title and close button)
--   tabs(frame, bar, defs, onClick)   -> { {key=, button=}, ... }
--   button(parent, label, w, h)       -> button with :SetActive(bool) and .text
--   panel(parent)                     -> frame used for cards
--   searchBox(parent, w, h)           -> container, editBox
--   slider(parent, parentWidth, top, h) -> vertical slider (styled scrollbar)

local Themes = { list = {}, order = {} }
KB.Themes = Themes

local FLAT = "Interface\\Buttons\\WHITE8X8"
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

function Themes.Register(def)
    Themes.list[def.id] = def
    Themes.order[#Themes.order + 1] = def.id
end

Themes.defaultId = "blizzard"

function Themes.Get(id)
    return Themes.list[id] or Themes.list[Themes.defaultId] or Themes.list[Themes.order[1]]
end

-- Id of the theme after `id` in registration order (wraps around).
function Themes.Next(id)
    for i, tid in ipairs(Themes.order) do
        if tid == id then return Themes.order[i % #Themes.order + 1] end
    end
    return Themes.order[1]
end

-- Shared helpers ---------------------------------------------------------------

local function paint(tex, c, a)
    tex:SetColorTexture(c[1], c[2], c[3], a or 1)
end

local function newFS(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, size, "")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetTextColor(color[1], color[2], color[3])
    return fs
end

-- Makes `handle` drag `f` and remembers where it was dropped.
local function attachDrag(f, handle)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() f:StartMoving() end)
    handle:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local point, _, relPoint, x, y = f:GetPoint()
        if BloodTallyDB then
            BloodTallyDB.settings.window = { point = point, relPoint = relPoint, x = x, y = y }
        end
    end)
end

local function setupFrame(f, width, height)
    f:SetSize(width, height)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    local pos = BloodTallyDB and BloodTallyDB.settings.window
    if pos then
        f:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
    else
        f:SetPoint("CENTER")
    end
end

local function addBorder(f, color)
    local function edge(p1, p2, w, h)
        local t = f:CreateTexture(nil, "BORDER")
        paint(t, color, 1)
        t:SetPoint(p1)
        t:SetPoint(p2)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
    end
    edge("TOPLEFT", "TOPRIGHT", nil, 1)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
    edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
end

-- Theme: Dark (flat, minimal) ------------------------------------------------------

local dark = {
    id = "dark",
    label = "Dark",
    colors = {
        bg     = { 0.07, 0.07, 0.09 },
        panel  = { 0.11, 0.11, 0.14 },
        raised = { 0.17, 0.17, 0.21 },
        border = { 0.20, 0.20, 0.25 },
        accent = { 0.77, 0.12, 0.23 },
        text   = { 0.90, 0.90, 0.92 },
        muted  = { 0.55, 0.55, 0.60 },
        kill   = { 0.30, 0.85, 0.40 },
        death  = { 1.00, 0.30, 0.30 },
        gold   = { 1.00, 0.82, 0.00 },
        stripeAlpha = 0.035, hoverAlpha = 0.07, selAlpha = 0.22,
    },
}
local D = dark.colors

local function darkPanel(parent)
    local p = CreateFrame("Frame", nil, parent)
    p.bg = p:CreateTexture(nil, "BACKGROUND")
    p.bg:SetAllPoints()
    paint(p.bg, D.panel, 1)
    return p
end
dark.panel = darkPanel

function dark.button(parent, label, w, h)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.text = newFS(b, 12, D.text, "CENTER")
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b.active = false
    function b:Paint(hover)
        if self.active then paint(self.bg, D.accent, 1)
        elseif hover then paint(self.bg, D.raised, 1)
        else paint(self.bg, D.panel, 1) end
    end
    function b:SetActive(on)
        self.active = on
        self:Paint(false)
    end
    b:SetScript("OnEnter", function(self) self:Paint(true) end)
    b:SetScript("OnLeave", function(self) self:Paint(false) end)
    b:Paint(false)
    return b
end

function dark.createWindow(name, width, height)
    local f = CreateFrame("Frame", name, UIParent)
    setupFrame(f, width, height)

    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    paint(bg, D.bg, 0.97)
    addBorder(f, D.border)

    local bar = darkPanel(f)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)
    bar:SetHeight(30)
    attachDrag(f, bar)

    local line = f:CreateTexture(nil, "ARTWORK")
    paint(line, D.accent, 1)
    line:SetPoint("TOPLEFT", 1, -31)
    line:SetPoint("TOPRIGHT", -1, -31)
    line:SetHeight(2)

    local title = newFS(bar, 14, D.text, "LEFT")
    title:SetPoint("LEFT", 12, 0)
    title:SetText(("|cff%02x%02x%02xBLOOD|rTALLY"):format(D.accent[1] * 255, D.accent[2] * 255, D.accent[3] * 255))

    local close = dark.button(bar, "X", 30, 30)
    close:SetPoint("RIGHT", 0, 0)
    close:SetScript("OnClick", function() f:Hide() end)
    close:SetScript("OnEnter", function(self) paint(self.bg, D.death, 0.8) end)
    close:SetScript("OnLeave", function(self) paint(self.bg, D.panel, 1) end)

    return f, bar
end

function dark.tabs(f, bar, defs, onClick)
    local list = {}
    for i, t in ipairs(defs) do
        local b = dark.button(bar, t.label, 110, 30)
        b:SetPoint("LEFT", 120 + (i - 1) * 114, 0)
        b:SetScript("OnClick", function() onClick(t.key) end)
        list[#list + 1] = { key = t.key, button = b }
    end
    return list
end

function dark.searchBox(parent, w, h)
    local box = darkPanel(parent)
    box:SetSize(w, h)
    local edit = CreateFrame("EditBox", nil, box)
    edit:SetPoint("TOPLEFT", 8, 0)
    edit:SetPoint("BOTTOMRIGHT", -8, 0)
    edit:SetFont(FONT, 12, "")
    edit:SetTextColor(D.text[1], D.text[2], D.text[3])
    return box, edit
end

function dark.slider(parent, parentWidth, top, h)
    local x = parentWidth - 22
    local track = parent:CreateTexture(nil, "ARTWORK")
    paint(track, D.panel, 1)
    track:SetPoint("TOPLEFT", parent, "TOPLEFT", x, top)
    track:SetSize(8, h)

    local s = CreateFrame("Slider", nil, parent)
    s:SetOrientation("VERTICAL")
    s:SetPoint("TOPLEFT", parent, "TOPLEFT", x, top)
    s:SetSize(8, h)
    s:SetThumbTexture(FLAT)
    local thumb = s:GetThumbTexture()
    thumb:SetSize(8, 40)
    paint(thumb, D.accent, 1)
    return s
end

Themes.Register(dark)

-- Theme: Blizzard (default UI look) ---------------------------------------------------

local blizzard = {
    id = "blizzard",
    label = "Blizzard",
    contentTop = 16,   -- extra space under the title bar for the tab row
    colors = {
        bg     = { 0.05, 0.05, 0.07 },
        panel  = { 0.05, 0.05, 0.07 },
        raised = { 0.20, 0.20, 0.24 },
        border = { 0.45, 0.45, 0.45 },
        accent = { 1.00, 0.82, 0.00 },
        text   = { 1.00, 1.00, 1.00 },
        muted  = { 0.70, 0.70, 0.70 },
        kill   = { 0.10, 1.00, 0.10 },
        death  = { 1.00, 0.25, 0.25 },
        gold   = { 1.00, 0.82, 0.00 },
        stripeAlpha = 0.05, hoverAlpha = 0.12, selAlpha = 0.28,
    },
}

local BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

function blizzard.panel(parent)
    local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    p:SetBackdrop(BACKDROP)
    p:SetBackdropColor(0.03, 0.03, 0.05, 0.85)
    p:SetBackdropBorderColor(0.55, 0.55, 0.55, 1)
    return p
end

function blizzard.button(parent, label, w, h)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, h)
    b:SetText(label)
    b.text = b:GetFontString()
    function b:SetActive(on)
        self.active = on
        if on then
            self:LockHighlight()
            if GameFontHighlight then self:SetNormalFontObject(GameFontHighlight) end
        else
            self:UnlockHighlight()
            if GameFontNormal then self:SetNormalFontObject(GameFontNormal) end
        end
    end
    return b
end

function blizzard.createWindow(name, width, height)
    local ok, f = pcall(CreateFrame, "Frame", name, UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then
        -- Template unavailable: build a similar frame by hand.
        f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 },
        })
        f.CloseButton = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        f.CloseButton:SetPoint("TOPRIGHT", -4, -4)
    end
    -- The game's close button hides its window through HideUIPanel, which the client
    -- does not allow in combat: the X did nothing there. Hide the window directly.
    local close = f.CloseButton
    if type(close) == "table" and close.SetScript then
        close:SetScript("OnClick", function() f:Hide() end)
    end
    setupFrame(f, width, height)

    local titleText = "BloodTally"
    if f.SetTitle then
        f:SetTitle(titleText)
    elseif f.TitleText then
        f.TitleText:SetText(titleText)
    else
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("TOP", 0, -8)
        fs:SetText(titleText)
    end

    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", -28, 0)
    bar:SetHeight(24)
    attachDrag(f, bar)

    return f, bar
end

-- A row of tabs just under the title bar. The active one is white with a gold
-- underline; the others stay gold. Content is pushed down by `contentTop`.
function blizzard.tabs(f, bar, defs, onClick)
    local list = {}
    for i, t in ipairs(defs) do
        local b = blizzard.button(f, t.label, 130, 24)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", 12 + (i - 1) * 134, -28)
        b:SetScript("OnClick", function() onClick(t.key) end)

        local underline = b:CreateTexture(nil, "OVERLAY")
        underline:SetColorTexture(1, 0.82, 0, 1)
        underline:SetPoint("BOTTOMLEFT", 4, 1)
        underline:SetPoint("BOTTOMRIGHT", -4, 1)
        underline:SetHeight(3)
        underline:Hide()

        local baseSetActive = b.SetActive
        function b:SetActive(on)
            baseSetActive(self, on)
            underline:SetShown(on)
        end

        list[#list + 1] = { key = t.key, button = b }
    end
    return list
end

function blizzard.searchBox(parent, w, h)
    local edit = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    edit:SetSize(w - 12, h)
    edit:SetTextInsets(2, 2, 0, 0)
    edit:SetFontObject(ChatFontNormal or GameFontHighlight)
    return edit, edit
end

function blizzard.slider(parent, parentWidth, top, h)
    local s = CreateFrame("Slider", nil, parent, "BackdropTemplate")
    s:SetOrientation("VERTICAL")
    s:SetPoint("TOPLEFT", parent, "TOPLEFT", parentWidth - 30, top)
    s:SetSize(16, h)
    s:SetBackdrop({
        bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
        edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
        tile = true, tileSize = 8, edgeSize = 8,
        insets = { left = 3, right = 3, top = 6, bottom = 6 },
    })
    s:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
    local thumb = s:GetThumbTexture()
    thumb:SetSize(18, 24)
    thumb:SetTexCoord(0.20, 0.80, 0.125, 0.875)
    return s
end

Themes.Register(blizzard)
