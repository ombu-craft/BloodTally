local ADDON, KB = ...

-- The fight card: one encounter (see Fights.lua) as a picture to share. Result,
-- rivals, the run of kills and deaths, the tags it earned and, on demand, a map
-- with the route (UI/FightMap.lua) and the history record by record. A rival or a record that was not really part of the
-- fight can be removed (from the fight only, never from My records). Two buttons at
-- the bottom: post a line to the guild chat, or take a screenshot of the card
-- without its controls.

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
local HIST_ROW_H = 18
local HIST_ROWS, HIST_MIN_ROWS = 20, 3   -- history rows shown by default / at least
local CONTROLS_H = 74                    -- history link + buttons + margins at the bottom

local frame, current
local shooting = false
local historyOpen = false       -- kept while the session lasts
local mapOpen = false           -- same, for the map with the route
local MAP_H = 220

local function classColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return { c.r, c.g, c.b } end
    return C.text
end

-- After removing something: show what is left of the fight, or close the card.
local function reshow(fight)
    for _, r in ipairs(fight.records) do
        local rest = not r.noFight and KB.Fights.For(r)
        if rest then
            FightCard.Show(rest)
            return
        end
    end
    if frame then frame:Hide() end
    KB.print(KB.L.fight_gone)
end

-- Small "x" that removes a rival or a record from the fight. Hidden in screenshots.
local function removeButton(parent, tip, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(14, 14)
    b.text = Fancy.fs(b, 11, C.muted, "CENTER")
    b.text:SetPoint("CENTER")
    b.text:SetText("x")
    b:SetScript("OnEnter", function(self)
        self.text:SetTextColor(1, 0.25, 0.25)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(type(tip) == "function" and tip() or tip, 1, 0.82, 0)
        GameTooltip:AddLine(KB.L.fight_remove_note, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        self.text:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
        GameTooltip:Hide()
    end)
    b:SetScript("OnClick", function()
        GameTooltip:Hide()
        onClick()
    end)
    return b
end

-- One rival: round class icon, name, class and level, and the score against them.
local function rivalChip(f, fight, opp, x, y)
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
    score:SetPoint("RIGHT", -18, 0)
    score:SetText(("|cff61db61%d|r |cff9e948a-|r |cfff24545%d|r"):format(opp.kills, opp.deaths))

    local name = Fancy.fs(chip, 13, classColor(opp.class))
    name:SetPoint("TOPLEFT", ring, "TOPRIGHT", 8, -2)
    name:SetWidth(CHIP_W - 34 - 8 - 66)      -- leaves room for the score and the x
    name:SetWordWrap(false)
    name:SetText(opp.name or KB.L.unknown)

    local sub = Fancy.fs(chip, 10, C.muted)
    sub:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
    local parts = {}
    if opp.class then parts[#parts + 1] = KB.ClassName(opp.class) end
    if opp.level then parts[#parts + 1] = tostring(opp.level) end
    sub:SetText(table.concat(parts, " "))

    local remove = removeButton(chip, KB.L.fight_remove_rival:format(opp.name or KB.L.unknown), function()
        KB.Fights.ExcludeRival(fight, opp.guid)
        reshow(fight)
    end)
    remove:SetPoint("RIGHT", 0, 0)
    f.controls[#f.controls + 1] = remove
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

-- The history: one row per record (time, kill or death, player, class and level),
-- in a box under the tags. It shows as many rows as it is told to (the corner grip
-- changes that); the rest scroll with the mouse wheel. Returns an object with
-- setRows(k), which lays the box out and returns the height it takes.
local function history(f, fight, top)
    local L = KB.L
    local n = #fight.records
    local boxW = W - 60
    local h = { visible = 0, offset = 0, min = math.min(n, HIST_MIN_ROWS), total = n }

    local box = CreateFrame("Frame", nil, f)
    box:SetPoint("TOPLEFT", 30, top)
    box:SetWidth(boxW)
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Fancy.paint(bg, { 0, 0, 0 }, 0.3)
    Fancy.outline(box, C.goldDim, 0.35, 0)

    local position = Fancy.fs(f, 10, C.muted, "CENTER")
    position:SetPoint("TOP", box, "BOTTOM", 0, -3)

    local rows = {}
    local function getRow(i)
        if rows[i] then return rows[i] end
        local row = CreateFrame("Frame", nil, box)
        row:SetSize(boxW - 16, HIST_ROW_H)
        row:SetPoint("TOPLEFT", 8, -4 - (i - 1) * HIST_ROW_H)
        row.time = Fancy.fs(row, 11, C.muted)
        row.time:SetPoint("LEFT", 0, 0)
        row.type = Fancy.fs(row, 11, C.text)
        row.type:SetPoint("LEFT", 44, 0)
        row.name = Fancy.fs(row, 11, C.text)
        row.name:SetPoint("LEFT", 124, 0)
        row.name:SetWidth(128)
        row.name:SetWordWrap(false)
        row.info = Fancy.fs(row, 10, C.muted)
        row.info:SetPoint("LEFT", 258, 0)
        row.info:SetWidth(104)
        row.info:SetWordWrap(false)
        row.x = removeButton(row, L.fight_remove_record, function()
            if row.rec then
                KB.Fights.ExcludeRecord(row.rec)
                reshow(fight)
            end
        end)
        row.x:SetPoint("RIGHT", 0, 0)
        f.controls[#f.controls + 1] = row.x
        rows[i] = row
        return row
    end

    local function fill()
        for i = 1, h.visible do
            local row = getRow(i)
            local r = fight.records[h.offset + i]
            local o = r.other or {}
            row.rec = r
            row.time:SetText(date("%H:%M", r.ts))
            local kill = r.type == "kill"
            local c = kill and GREEN or RED
            row.type:SetTextColor(c[1], c[2], c[3])
            row.type:SetText(kill and (r.group and L.type_kill_group or L.type_kill) or L.type_death)
            local nc = o.name and classColor(o.class) or C.muted
            row.name:SetTextColor(nc[1], nc[2], nc[3])
            row.name:SetText(o.name or L.unknown)
            local parts = {}
            if o.class then parts[#parts + 1] = KB.ClassName(o.class) end
            if o.level then parts[#parts + 1] = tostring(o.level) end
            row.info:SetText(table.concat(parts, " "))
            row:Show()
        end
        for i = h.visible + 1, #rows do rows[i]:Hide() end
        position:SetShown(n > h.visible)
        position:SetText(("%d - %d / %d"):format(h.offset + 1, h.offset + h.visible, n))
    end

    -- Height taken by `k` rows: the box, the "1 - 12 / 15" line when some are
    -- scrolled out, and the gap below.
    function h.heightFor(k)
        return k * HIST_ROW_H + 8 + (n > k and 16 or 0) + 10
    end

    function h.setRows(k)
        k = math.max(h.min, math.min(n, k))
        h.visible = k
        h.offset = math.max(0, math.min(n - k, h.offset))
        box:SetHeight(k * HIST_ROW_H + 8)
        fill()
        return h.heightFor(k)
    end

    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(_, delta)
        if n <= h.visible then return end
        h.offset = math.max(0, math.min(n - h.visible, h.offset - delta * 3))
        fill()
    end)
    return h
end

-- Screenshot: hide the controls and the main window, shoot, then put them back.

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

-- One line for the guild chat ({rt8} shows as the skull raid icon). The whole guild
-- reads it, so a popup shows the line and asks before it is sent.
local SHARE_POPUP = "BLOODTALLY_SHARE_FIGHT"
StaticPopupDialogs[SHARE_POPUP] = {
    text = "%s",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, msg)
        if type(msg) == "string" then SendChatMessage(msg, "GUILD") end
    end,
    OnShow = function(self) self:Raise() end,    -- above the fight card
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function share()
    local f = current
    if not f then return end
    local L = KB.L
    if not (IsInGuild and IsInGuild()) then
        KB.print(L.fight_share_noguild)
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
    if #msg > 255 then return end

    local popup = StaticPopupDialogs[SHARE_POPUP]
    popup.text = L.fight_share_confirm
    popup.button1 = L.fight_share_yes
    popup.button2 = L.fight_share_no
    local preview = msg:gsub(" {rt8}$", "")
    StaticPopup_Show(SHARE_POPUP, preview, nil, msg)
end

function FightCard.Show(fight)
    if not fight then return end
    if shooting then restore() end
    local L = KB.L
    current = fight
    frame = Fancy.window("BloodTallyFightFrame", W, frame)
    local f = frame
    f.controls = { f.close }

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
        rivalChip(f, fight, fight.opponents[i], x, y - row * (CHIP_H + 4))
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

    -- The map with the route, when open and the fight has positions (0.14.0 on).
    local hasMap = KB.Fights.MapPoints(fight) ~= nil
    if mapOpen and hasMap and KB.FightMap.Build(f, fight, 30, y, W - 60, MAP_H) then
        y = y - MAP_H - 12
    end

    -- Controls, anchored to the bottom so they follow the edge while the card is
    -- stretched: a row of links (map, history, restore), then the two buttons.
    local links = {}
    if hasMap then
        links[#links + 1] = Fancy.textLink(f, mapOpen and L.fight_map_hide or L.fight_map_show, function()
            mapOpen = not mapOpen
            FightCard.Show(current)
        end)
    end
    links[#links + 1] = Fancy.textLink(f,
        historyOpen and L.fight_history_hide or L.fight_history_show:format(#fight.records),
        function()
            historyOpen = not historyOpen
            FightCard.Show(current)
        end)
    -- When something was removed by hand from this fight: undo it all.
    local removed = fight.removed and #fight.removed or 0
    if removed > 0 then
        links[#links + 1] = Fancy.textLink(f, L.fight_restore:format(removed), function()
            KB.Fights.Restore(fight)
            FightCard.Show(KB.Fights.For(fight.records[1]) or fight)
        end)
    end
    local linksW = (#links - 1) * 22
    for _, link in ipairs(links) do linksW = linksW + link:GetWidth() end
    local linkX = math.floor((W - linksW) / 2)
    for _, link in ipairs(links) do
        link:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", linkX, 56)
        linkX = linkX + link:GetWidth() + 22
        f.controls[#f.controls + 1] = link
    end
    local shareBtn = Fancy.redButton(f, L.fight_share_btn, 190, 30)
    shareBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -6, 18)
    shareBtn:SetScript("OnClick", share)
    local shotBtn = Fancy.redButton(f, L.fight_shot_btn, 190, 30)
    shotBtn:SetPoint("BOTTOMLEFT", f, "BOTTOM", 6, 18)
    shotBtn:SetScript("OnClick", shoot)
    f.controls[#f.controls + 1] = shareBtn
    f.controls[#f.controls + 1] = shotBtn

    -- The history, when open: the card grows to hold it. `top` is where the fixed
    -- part ends; the card's height follows from the rows shown.
    local top = -y
    local hist = historyOpen and history(f, fight, y) or nil
    local settings = BloodTallyDB.settings
    -- Never taller than the screen: the rows that do not fit scroll with the wheel.
    local fit = math.floor((UIParent:GetHeight() - 30 - top - CONTROLS_H - 8 - 10 - 16) / HIST_ROW_H)
    local function layout(rows)
        local used = hist and hist.setRows(math.min(rows, fit)) or 0
        f.shotH = top + used + 4         -- the card ends here in the screenshot
        f.fullH = top + used + CONTROLS_H
        f:SetHeight(f.fullH)
    end
    layout(settings.fightRows or HIST_ROWS)

    -- Corner grip: drag it to show more or fewer rows of the history.
    if hist and hist.total > hist.min then
        local minH = top + hist.heightFor(hist.min) + CONTROLS_H
        local maxH = top + hist.heightFor(hist.total) + CONTROLS_H + 2
        local screenH = UIParent:GetHeight() - 30
        if maxH > screenH then maxH = math.max(minH, screenH) end
        f:SetResizable(true)
        if f.SetResizeBounds then
            f:SetResizeBounds(W, minH, W, maxH)
        else
            if f.SetMinResize then f:SetMinResize(W, minH) end
            if f.SetMaxResize then f:SetMaxResize(W, maxH) end
        end

        local grip = CreateFrame("Button", nil, f)
        grip:SetSize(16, 16)
        grip:SetPoint("BOTTOMRIGHT", -3, 3)
        grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
        grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
        grip:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(L.fight_resize, 1, 1, 1)
            GameTooltip:Show()
        end)
        grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
        grip:SetScript("OnMouseDown", function()
            f.sizing = true
            f:StartSizing("BOTTOM")
        end)
        grip:SetScript("OnMouseUp", function()
            f:StopMovingOrSizing()
            f.sizing = false
            settings.fightRows = hist.visible
            layout(hist.visible)         -- snap the card to whole rows
        end)
        -- While dragging, show the rows that fit in the height so far.
        f:SetScript("OnSizeChanged", function(_, _, height)
            if not f.sizing then return end
            -- A little slack: the height reported at the limit can fall a hair short,
            -- which used to keep the last row out of reach.
            local room = height - top - CONTROLS_H - 8 - 10 + 3
            local rows = hist.total
            if room < hist.total * HIST_ROW_H then rows = math.floor((room - 16) / HIST_ROW_H) end
            hist.setRows(rows)
        end)
        f.controls[#f.controls + 1] = grip
    end

    f:Show()
end

-- /btally fight test: the latest fight with made-up positions around where you
-- stand, to see the map without waiting for a fight recorded with positions.
-- Nothing is saved; removing rivals or records does nothing lasting on this copy.
function FightCard.ShowTest()
    local fight = KB.Fights.Latest()
    if not fight then KB.print(KB.L.fight_none) return end
    local spot = KB.PlayerSpot()
    if not (spot and spot.map) then KB.print(KB.L.fight_test_nopos) return end
    mapOpen = true
    FightCard.Show(KB.Fights.WithTestPositions(fight, spot))
    KB.print(KB.L.fight_test_note)
end

-- /btally fight: the card of your most recent fight.
function FightCard.ShowLatest()
    local fight = KB.Fights.Latest()
    if fight then FightCard.Show(fight) else KB.print(KB.L.fight_none) end
end
