local ADDON, KB = ...

-- The fight card: one encounter (see Fights.lua) as a picture to share. Result,
-- rivals, the run of kills and deaths, and the tags it earned. Two buttons: post a
-- line to the party chat, or take a screenshot of the card without its buttons.

local FightCard = {}
KB.FightCard = FightCard

local Fancy = KB.Fancy
local C = Fancy.C

local W = 460
local GREEN, RED = { 0.38, 0.86, 0.38 }, { 0.95, 0.27, 0.27 }
local CLASSES_TEX = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
local ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local MAX_RIVALS = 4
local CHIP_W, CHIP_H = 200, 40

local frame, current
local shooting = false

local function classColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return { c.r, c.g, c.b } end
    return C.text
end

-- One rival: round class icon, name, class and level, and the score against them.
local function rivalChip(f, opp, x, y)
    local chip = CreateFrame("Frame", nil, f)
    chip:SetSize(CHIP_W, CHIP_H)
    chip:SetPoint("TOPLEFT", x, y)

    local ring = chip:CreateTexture(nil, "ARTWORK", nil, 1)
    ring:SetSize(34, 34)
    ring:SetPoint("LEFT", 0, 0)
    Fancy.paint(ring, C.gold, 0.85)
    local face = chip:CreateTexture(nil, "ARTWORK", nil, 2)
    face:SetSize(30, 30)
    face:SetPoint("CENTER", ring, "CENTER")
    face:SetTexture(CLASSES_TEX)
    local coords = opp.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[opp.class]
    if coords then face:SetTexCoord(unpack(coords)) end
    if chip.CreateMaskTexture then
        for _, t in ipairs({ ring, face }) do
            local mask = chip:CreateMaskTexture()
            mask:SetTexture(ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(t)
            t:AddMaskTexture(mask)
        end
    end

    -- Your kills on them (green) against their kills on you (red).
    local score = Fancy.fs(chip, 15, C.text, "RIGHT")
    score:SetPoint("RIGHT", -6, 0)
    score:SetText(("|cff61db61%d|r |cff9e948a-|r |cfff24545%d|r"):format(opp.kills, opp.deaths))

    local name = Fancy.fs(chip, 13, classColor(opp.class))
    name:SetPoint("TOPLEFT", ring, "TOPRIGHT", 8, -2)
    name:SetWidth(CHIP_W - 34 - 8 - 54)      -- leaves room for the score
    name:SetWordWrap(false)
    name:SetText(opp.name or KB.L.unknown)

    local sub = Fancy.fs(chip, 10, C.muted)
    sub:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
    local parts = {}
    if opp.class then parts[#parts + 1] = KB.ClassName(opp.class) end
    if opp.level then parts[#parts + 1] = tostring(opp.level) end
    sub:SetText(table.concat(parts, " "))
    return chip
end

-- Gold-framed label for a tag. Returns the frame and its width.
local function tagPill(f, text)
    local pill = CreateFrame("Frame", nil, f)
    local fs = Fancy.fs(pill, 11, C.gold, "CENTER")
    fs:SetPoint("CENTER")
    fs:SetText(text)
    local w = math.floor(fs:GetStringWidth() + 22)
    pill:SetSize(w, 22)
    local bg = pill:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Fancy.paint(bg, C.blood, 0.55)
    Fancy.outline(pill, C.goldDim, 0.9, 0)
    return pill, w
end

-- Screenshot: hide the buttons and the main window, shoot, then put them back.

local function restore()
    if not shooting then return end
    shooting = false
    if frame then
        frame:SetHeight(frame.fullH)
        for _, b in ipairs(frame.controls) do b:Show() end
    end
    KB.Window.HideForShot(false)
end

local function shoot()
    if shooting or not frame then return end
    shooting = true
    for _, b in ipairs(frame.controls) do b:Hide() end
    frame:SetHeight(frame.shotH)
    KB.Window.HideForShot(true)
    C_Timer.After(0.2, function()
        if shooting and Screenshot then Screenshot() end
    end)
    C_Timer.After(3, restore)        -- in case neither event below arrives
end

KB.On("SCREENSHOT_SUCCEEDED", function()
    if not shooting then return end
    restore()
    KB.print(KB.L.fight_shot_ok)
end)
KB.On("SCREENSHOT_FAILED", function()
    if not shooting then return end
    restore()
    KB.print(KB.L.fight_shot_fail)
end)

-- One line for the party chat ({rt8} shows as the skull raid icon).
local function share()
    local f = current
    if not f then return end
    local L = KB.L
    if not (IsInGroup and IsInGroup()) then
        KB.print(L.fight_share_nogroup)
        return
    end
    local tags = {}
    for _, tag in ipairs(f.tags) do tags[#tags + 1] = KB.Fights.TagText(tag) end
    local function compose(names)
        local msg = L.fight_share:format(KB.Fights.Title(f), f.zone or "?", f.kills, f.deaths,
            KB.Fights.Names(f, names))
        if #tags > 0 then msg = msg .. " " .. table.concat(tags, ", ") .. "." end
        return msg .. " {rt8}"
    end
    -- Chat lines hold 255 bytes: name fewer rivals if it would not fit.
    local msg = compose(3)
    if #msg > 255 then msg = compose(1) end
    if #msg <= 255 then SendChatMessage(msg, "PARTY") end
end

function FightCard.Show(fight)
    if not fight then return end
    if shooting then restore() end
    local L = KB.L
    current = fight
    frame = Fancy.window("BloodTallyFightFrame", W, frame)
    local f = frame

    local brand = Fancy.fs(f, 11, C.goldDim, "CENTER")
    brand:SetPoint("TOP", 0, -16)
    brand:SetText("B L O O D T A L L Y")

    local title = Fancy.fs(f, 34, C.gold, "CENTER", Fancy.TITLE_FONT, "OUTLINE")
    title:SetShadowOffset(2, -2)
    title:SetShadowColor(0, 0, 0, 1)
    title:SetPoint("TOP", 0, -32)
    title:SetText(KB.Fights.Title(fight))

    local sub = Fancy.fs(f, 12, C.muted, "CENTER")
    sub:SetPoint("TOP", 0, -74)
    sub:SetText(table.concat({ fight.zone or "?", L.fight_minutes:format(KB.Fights.Minutes(fight)),
        date("%d/%m/%Y", fight.start) }, "   -   "))

    local y = -100
    Fancy.ornament(f, 34, W - 34, y, 0)
    y = y - 14

    -- The score.
    local kills = Fancy.fs(f, 42, GREEN, "RIGHT", nil, "OUTLINE")
    kills:SetPoint("TOPRIGHT", f, "TOP", -30, y)
    kills:SetText(fight.kills)
    local deaths = Fancy.fs(f, 42, RED, "LEFT", nil, "OUTLINE")
    deaths:SetPoint("TOPLEFT", f, "TOP", 30, y)
    deaths:SetText(fight.deaths)
    local dash = Fancy.fs(f, 26, C.muted, "CENTER")
    dash:SetPoint("TOP", 0, y - 8)
    dash:SetText("-")
    local killsLabel = Fancy.fs(f, 10, C.muted, "RIGHT")
    killsLabel:SetPoint("TOPRIGHT", kills, "BOTTOMRIGHT", -1, -2)
    killsLabel:SetText(L.card_kills)
    local deathsLabel = Fancy.fs(f, 10, C.muted, "LEFT")
    deathsLabel:SetPoint("TOPLEFT", deaths, "BOTTOMLEFT", 1, -2)
    deathsLabel:SetText(L.card_deaths)
    y = y - 72

    -- Rivals: up to four, two per row (a single one is centred).
    local shown = math.min(#fight.opponents, MAX_RIVALS)
    for i = 1, shown do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        local x = 30 + col * CHIP_W
        if shown == 1 then x = (W - CHIP_W) / 2 end
        rivalChip(f, fight.opponents[i], x, y - row * (CHIP_H + 4))
    end
    y = y - math.ceil(shown / 2) * (CHIP_H + 4)
    if #fight.opponents > shown then
        local more = Fancy.fs(f, 11, C.muted, "CENTER")
        more:SetPoint("TOP", 0, y - 2)
        more:SetText(L.fight_more:format(#fight.opponents - shown))
        y = y - 18
    end
    y = y - 10

    -- The run of the fight: a green square per kill, a red one per death.
    local n = #fight.timeline
    local gap = n > 40 and 2 or 3
    local size = math.max(3, math.min(14, math.floor((W - 60) / n) - gap))
    local total = n * size + (n - 1) * gap
    local x0 = math.floor((W - total) / 2)
    for i, what in ipairs(fight.timeline) do
        local sq = f:CreateTexture(nil, "ARTWORK")
        sq:SetSize(size, size)
        sq:SetPoint("TOPLEFT", x0 + (i - 1) * (size + gap), y)
        Fancy.paint(sq, what == "K" and GREEN or RED, 0.9)
    end
    y = y - size - 14

    -- Tags, centred in one row.
    if #fight.tags > 0 then
        local pills, width = {}, 0
        for _, tag in ipairs(fight.tags) do
            local pill, w = tagPill(f, KB.Fights.TagText(tag))
            pills[#pills + 1] = { pill, w }
            width = width + w
        end
        width = width + (#pills - 1) * 8
        local x = math.floor((W - width) / 2)
        for _, p in ipairs(pills) do
            p[1]:SetPoint("TOPLEFT", x, y)
            x = x + p[2] + 8
        end
        y = y - 22 - 14
    end

    f.shotH = -y + 4                 -- the card ends here in the screenshot

    local shareBtn = Fancy.redButton(f, L.fight_share_btn, 190, 30)
    shareBtn:SetPoint("TOPRIGHT", f, "TOP", -6, y - 2)
    shareBtn:SetScript("OnClick", share)
    local shotBtn = Fancy.redButton(f, L.fight_shot_btn, 190, 30)
    shotBtn:SetPoint("TOPLEFT", f, "TOP", 6, y - 2)
    shotBtn:SetScript("OnClick", shoot)
    y = y - 32 - 18

    f.fullH = -y
    f.controls = { shareBtn, shotBtn, f.close }
    f:SetHeight(f.fullH)
    f:Show()
end

-- /btally fight: the card of your most recent fight.
function FightCard.ShowLatest()
    local fight = KB.Fights.Latest()
    if fight then FightCard.Show(fight) else KB.print(KB.L.fight_none) end
end
