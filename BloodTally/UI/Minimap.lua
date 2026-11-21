local ADDON, KB = ...
local L = KB.L

-- Minimap button (own implementation, no libraries) and an icon picker.
-- Left-click toggles the window, drag moves it around the minimap edge.

local DEFAULT_ICON = "Interface\\Icons\\Ability_Gouge"

-- Candidates shown by /btally icons. Names that don't exist in the client show
-- up as a green "?" square, which tells us to drop them.
local CANDIDATES = {
    "Spell_Shadow_LifeDrain02", "Ability_Rogue_Rupture", "Spell_Nature_Bloodlust",
    "Spell_DeathKnight_BloodBoil", "Spell_DeathKnight_BloodPresence", "Ability_Warrior_BloodFrenzy",
    "INV_Misc_Gem_Bloodstone_01", "INV_Misc_Gem_Ruby_01", "INV_Potion_54",
    "INV_Misc_Bone_HumanSkull_01", "Ability_Gouge", "Ability_BackStab",
    "Achievement_PVP_O_01", "Achievement_PVP_A_01", "Ability_DualWield", "INV_Sword_27",
}

local button

local function settings()
    return BloodTallyDB.settings
end

local function iconPath()
    return settings().minimapIcon or DEFAULT_ICON
end

-- Puts the button on the minimap edge at the saved angle.
local function place()
    if not button then return end
    local angle = math.rad(settings().minimapAngle or 200)
    local c, s = math.cos(angle), math.sin(angle)
    local r = Minimap:GetWidth() / 2 + 5
    local x, y = c * r, s * r
    if GetMinimapShape and GetMinimapShape() == "SQUARE" then
        local d = r * 1.4142
        x = math.max(-r, math.min(r, c * d))
        y = math.max(-r, math.min(r, s * d))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function onDragUpdate()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    settings().minimapAngle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
    place()
end

local function create()
    button = CreateFrame("Button", "BloodTallyMinimapButton", Minimap)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:SetSize(31, 31)
    button:RegisterForClicks("LeftButtonUp")
    button:RegisterForDrag("LeftButton")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(20, 20)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetPoint("TOPLEFT", 7, -5)

    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetSize(17, 17)
    button.icon:SetPoint("TOPLEFT", 7, -6)
    button.icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    button:SetScript("OnClick", function() KB.Window.Toggle() end)
    button:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", onDragUpdate)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    button:SetScript("OnEnter", function(self)
        local t = KB.Store.Totals()
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("BloodTally", 1, 1, 1)
        GameTooltip:AddLine(L.minimap_stats:format(t.kills, t.deaths), 0.7, 0.9, 0.7)
        GameTooltip:AddLine(L.minimap_left, 0.7, 0.7, 0.7)
        GameTooltip:AddLine(L.minimap_drag, 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    button.icon:SetTexture(iconPath())
end

function KB.ApplyMinimap()
    if not button then create() end
    button.icon:SetTexture(iconPath())
    button:SetShown(not settings().minimapHidden)
    place()
end

function KB.SetMinimapHidden(hidden)
    settings().minimapHidden = hidden and true or false
    KB.ApplyMinimap()
end

-- Icon picker ---------------------------------------------------------------------

local picker, cells

local function refreshPicker()
    if not picker then return end
    for _, cell in ipairs(cells) do
        cell.selected:SetShown(cell.path == iconPath())
    end
end

local function buildPicker()
    local theme = KB.Themes.Get(settings().theme)
    local f, bar = theme.createWindow("BloodTallyIconPicker", 396, 190)
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    f:SetFrameStrata("DIALOG")
    -- Don't let the picker's dragging overwrite the main window's saved position.
    bar:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    tinsert(UISpecialFrames, "BloodTallyIconPicker")

    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    hint:SetPoint("TOP", f, "TOP", 0, -34)
    hint:SetText(L.icons_hint)

    cells = {}
    for i, name in ipairs(CANDIDATES) do
        local path = "Interface\\Icons\\" .. name
        local col, row = (i - 1) % 8, math.floor((i - 1) / 8)

        local b = CreateFrame("Button", nil, f)
        b:SetSize(38, 38)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", 18 + col * 46, -62 - row * 52)
        b.path = path

        b.selected = b:CreateTexture(nil, "BACKGROUND")
        b.selected:SetPoint("TOPLEFT", -3, 3)
        b.selected:SetPoint("BOTTOMRIGHT", 3, -3)
        b.selected:SetColorTexture(1, 0.82, 0, 1)
        b.selected:Hide()

        local tex = b:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints()
        tex:SetTexture(path)
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

        b:SetScript("OnClick", function()
            settings().minimapIcon = path
            if button then button.icon:SetTexture(path) end
            refreshPicker()
            KB.print(L.icon_set:format(name))
        end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(name, 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        cells[#cells + 1] = b
    end
    return f
end

function KB.ShowIconPicker()
    if not picker then picker = buildPicker() end
    picker:Show()
    refreshPicker()
end

KB.On("PLAYER_LOGIN", function()
    KB.ApplyMinimap()
end)
