local ADDON, KB = ...

-- The map on the fight card: the zone's own map art, zoomed to where the fight
-- happened, with a numbered point per kill (green) and death (red) and a gold line
-- joining them in order. Positions are saved with each record since 0.14.0, so
-- older fights have no map. If the client does not hand out the map art, the route
-- is drawn on a plain background.

local FightMap = {}
KB.FightMap = FightMap

local Fancy = KB.Fancy
local C = Fancy.C

local GREEN, RED = { 0.38, 0.86, 0.38 }, { 0.95, 0.27, 0.27 }
local ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local ART_W, ART_H, ART_TILE = 1002, 668, 256      -- a zone map, when the client does not say
local PIN = 18

local function debug(msg)
    if BloodTallyDB.settings.debug then KB.print("map: " .. msg) end
end

-- Size of the zone's map art, of its tiles, and the tiles (file ids, row by row).
local function art(mapID)
    local w, h, tw, th, tiles = ART_W, ART_H, ART_TILE, ART_TILE, nil
    if C_Map and C_Map.GetMapArtLayers then
        local ok, layers = pcall(C_Map.GetMapArtLayers, mapID)
        local layer = ok and type(layers) == "table" and layers[1]
        if type(layer) == "table" and type(layer.layerWidth) == "number" and type(layer.tileWidth) == "number"
            and layer.layerWidth > 0 and layer.tileWidth > 0 then
            w, h, tw, th = layer.layerWidth, layer.layerHeight, layer.tileWidth, layer.tileHeight
        end
    end
    if C_Map and C_Map.GetMapArtLayerTextures then
        local ok, list = pcall(C_Map.GetMapArtLayerTextures, mapID, 1)
        if ok and type(list) == "table" and #list > 0 then tiles = list end
    end
    debug(("map %s, art %dx%d, tiles of %d, %s tiles"):format(tostring(mapID), w, h, tw, tiles and #tiles or "no"))
    return w, h, tw, th, tiles
end

-- The parts of the zone the character has explored are separate pictures laid over
-- the base art (the same way the world map does it).
local function explored(canvas, mapID, tileW, tileH, scale)
    if not (C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures) then return 0 end
    local ok, list = pcall(C_MapExplorationInfo.GetExploredMapTextures, mapID)
    if not ok or type(list) ~= "table" then return 0 end
    local n = 0
    for _, info in ipairs(list) do
        local ids = info.fileDataIDs
        if type(ids) == "table" and not info.isShownByMouseOver
            and type(info.textureWidth) == "number" and type(info.textureHeight) == "number" then
            local wide = math.ceil(info.textureWidth / tileW)
            local tall = math.ceil(info.textureHeight / tileH)
            for j = 1, tall do
                local pixH, fileH = tileH, tileH
                if j == tall then
                    pixH = info.textureHeight % tileH
                    if pixH == 0 then pixH = tileH end
                    fileH = 16
                    while fileH < pixH do fileH = fileH * 2 end
                end
                for k = 1, wide do
                    local pixW, fileW = tileW, tileW
                    if k == wide then
                        pixW = info.textureWidth % tileW
                        if pixW == 0 then pixW = tileW end
                        fileW = 16
                        while fileW < pixW do fileW = fileW * 2 end
                    end
                    local id = ids[(j - 1) * wide + k]
                    if id then
                        local t = canvas:CreateTexture(nil, "BORDER")
                        t:SetSize(pixW * scale, pixH * scale)
                        t:SetTexCoord(0, pixW / fileW, 0, pixH / fileH)
                        t:SetPoint("TOPLEFT", ((info.offsetX or 0) + tileW * (k - 1)) * scale,
                            -((info.offsetY or 0) + tileH * (j - 1)) * scale)
                        t:SetTexture(id)
                        n = n + 1
                    end
                end
            end
        end
    end
    return n
end

local function pin(canvas, point, px, py)
    local L = KB.L
    local rec = point.rec
    local kill = rec.type == "kill"
    local f = CreateFrame("Frame", nil, canvas)
    f:SetSize(PIN, PIN)
    f:SetPoint("CENTER", canvas, "TOPLEFT", px, py)
    f:SetFrameLevel(canvas:GetFrameLevel() + 2 + point.i)      -- later points on top

    local ring = f:CreateTexture(nil, "ARTWORK", nil, 1)
    ring:SetAllPoints()
    Fancy.paint(ring, { 0, 0, 0 }, 1)
    local disc = f:CreateTexture(nil, "ARTWORK", nil, 2)
    disc:SetPoint("TOPLEFT", 2, -2)
    disc:SetPoint("BOTTOMRIGHT", -2, 2)
    Fancy.paint(disc, kill and { 0.13, 0.45, 0.15 } or { 0.62, 0.10, 0.12 }, 1)
    if f.CreateMaskTexture then
        for _, t in ipairs({ ring, disc }) do
            local mask = f:CreateMaskTexture()
            mask:SetTexture(ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(t)
            t:AddMaskTexture(mask)
        end
    end
    local num = Fancy.fs(f, 9, { 1, 1, 1 }, "CENTER", nil, "OUTLINE")
    num:SetPoint("CENTER", 0, 0)
    num:SetText(point.i)

    f:EnableMouse(true)
    f:SetScript("OnEnter", function(self)
        local o = rec.other or {}
        local c = kill and GREEN or RED
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(("%d.  %s"):format(point.i, date("%H:%M", rec.ts)), 1, 0.82, 0)
        GameTooltip:AddLine((kill and (rec.group and L.type_kill_group or L.type_kill) or L.type_death)
            .. "  " .. (o.name or L.unknown), c[1], c[2], c[3])
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return f
end

-- Draws the map of `fight` in a box at (x, y) of `parent`. Returns the box, or nil
-- when the fight has fewer than two records with a position.
function FightMap.Build(parent, fight, x, y, width, height)
    local data = KB.Fights.MapPoints(fight)
    if not data then return nil end
    local layerW, layerH, tileW, tileH, tiles = art(data.map)
    local scale, ox, oy = KB.Fights.MapView(data.points, layerW, layerH, width, height)

    local box = CreateFrame("Frame", nil, parent)
    box:SetPoint("TOPLEFT", x, y)
    box:SetSize(width, height)
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Fancy.paint(bg, { 0.09, 0.07, 0.06 }, 1)

    local canvas = CreateFrame("Frame", nil, box)
    if box.SetClipsChildren then
        box:SetClipsChildren(true)      -- only the framed part of the map shows
    else
        -- Cannot crop: show the whole map instead of a zoomed part.
        scale = math.min(width / layerW, height / layerH)
        ox, oy = -(width / scale - layerW) / 2, -(height / scale - layerH) / 2
    end
    canvas:SetSize(layerW * scale, layerH * scale)
    canvas:SetPoint("TOPLEFT", box, "TOPLEFT", -ox * scale, oy * scale)

    if tiles then
        local cols = math.ceil(layerW / tileW)
        for i, id in ipairs(tiles) do
            local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
            local t = canvas:CreateTexture(nil, "BACKGROUND")
            t:SetSize(tileW * scale, tileH * scale)
            t:SetPoint("TOPLEFT", col * tileW * scale, -row * tileH * scale)
            t:SetTexture(id)
        end
        local n = explored(canvas, data.map, tileW, tileH, scale)
        debug(("drew %d tiles and %d explored pieces, scale %.2f"):format(#tiles, n, scale))
    end

    -- A light shade over the art, so the route stands out.
    local shade = canvas:CreateTexture(nil, "ARTWORK", nil, -1)
    shade:SetAllPoints()
    Fancy.paint(shade, { 0, 0, 0 }, tiles and 0.28 or 0)

    -- The route, then the points over it.
    local function spot(p) return p.x * layerW * scale, -p.y * layerH * scale end
    if canvas.CreateLine then
        for i = 2, #data.points do
            local ax, ay = spot(data.points[i - 1])
            local bx, by = spot(data.points[i])
            if ax ~= bx or ay ~= by then
                local line = canvas:CreateLine(nil, "ARTWORK", nil, 1)
                line:SetColorTexture(1, 0.82, 0, 0.8)
                line:SetThickness(2)
                line:SetStartPoint("TOPLEFT", canvas, ax, ay)
                line:SetEndPoint("TOPLEFT", canvas, bx, by)
            end
        end
    end
    for _, p in ipairs(data.points) do
        local px, py = spot(p)
        pin(canvas, p, px, py)
    end

    -- Gold frame over everything.
    local border = CreateFrame("Frame", nil, parent)
    border:SetAllPoints(box)
    border:SetFrameLevel(canvas:GetFrameLevel() + 200)
    Fancy.outline(border, C.goldDim, 0.8, 0)
    return box
end
