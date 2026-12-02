local ADDON, KB = ...

-- Fights: your kills and deaths in the open world grouped into one encounter when
-- they follow each other in the same zone with short pauses (a hunter and a warrior
-- trading kills with you for twenty minutes). Built from the records on demand;
-- nothing extra is saved, so records from before this existed form fights too.

local Fights = {}
KB.Fights = Fights

local GAP = 300             -- seconds: a longer pause ends the fight
local DOMINATION = 3        -- kills in a row on one player without them killing you

-- My open-world kills and deaths, oldest first. Kept until the records change.
local cache
local all, allCount         -- every fight (Fights.All), and the record count it was built from
local function forget() cache, all = nil, nil end
KB.Register("RECORD_ADDED", forget)
KB.Register("RECORDS_RESET", forget)

local function mine()
    if cache then return cache end
    local guid = UnitGUID("player")
    local out = {}
    for _, r in ipairs(BloodTallyDB.records) do
        if r.me and r.me.guid == guid and r.context == "world"
            and (r.type == "kill" or r.type == "death") and r.ts then
            out[#out + 1] = r
        end
    end
    table.sort(out, function(a, b) return a.ts < b.ts end)
    cache = out
    return out
end

local function linked(a, b)
    return b.ts - a.ts <= GAP and (a.zone or "") == (b.zone or "")
end

local function build(list, first, last)
    local f = { records = {}, kills = 0, deaths = 0, opponents = {}, timeline = {}, tags = {} }
    local byGuid = {}
    local score, comeback, revenge, domination = 0, false, false, false
    local killedMe = {}      -- guid -> true once they killed you in this fight
    local streakOn = {}      -- guid -> kills on them since they last killed you

    for i = first, last do
        local r = list[i]
        f.records[#f.records + 1] = r
        local o = r.other or {}
        local opp
        if o.guid then
            opp = byGuid[o.guid]
            if not opp then
                opp = { guid = o.guid, name = o.name, class = o.class, level = o.level, kills = 0, deaths = 0 }
                byGuid[o.guid] = opp
                f.opponents[#f.opponents + 1] = opp
            end
            opp.name, opp.class, opp.level = opp.name or o.name, opp.class or o.class, o.level or opp.level
        end

        if r.type == "kill" then
            f.kills = f.kills + 1
            score = score + 1
            f.timeline[#f.timeline + 1] = "K"
            if opp then
                opp.kills = opp.kills + 1          -- times you killed them
                if killedMe[opp.guid] then revenge = true end
                streakOn[opp.guid] = (streakOn[opp.guid] or 0) + 1
                if streakOn[opp.guid] >= DOMINATION then domination = true end
            end
        else
            f.deaths = f.deaths + 1
            score = score - 1
            f.timeline[#f.timeline + 1] = "D"
            if score <= 0 then comeback = true end -- not ahead right after dying
            if opp then
                opp.deaths = opp.deaths + 1        -- times they killed you
                killedMe[opp.guid] = true
                streakOn[opp.guid] = 0
            end
        end
    end

    f.start, f.finish = list[first].ts, list[last].ts
    f.zone = list[first].zone
    if #f.opponents == 0 then return nil end   -- nobody identified: not much of a story

    local won = f.kills > f.deaths
    f.result = won and "win" or (f.kills == f.deaths and "draw" or "loss")
    f.domination = domination and won
    if comeback and won then f.tags[#f.tags + 1] = "comeback" end
    if revenge then f.tags[#f.tags + 1] = "revenge" end
    if domination and not won then f.tags[#f.tags + 1] = "domination" end
    if #f.opponents >= 2 then
        local all = true
        for _, opp in ipairs(f.opponents) do
            if opp.kills == 0 then all = false break end
        end
        if all then f.tags[#f.tags + 1] = "sweep" end
    end
    -- Most-fought rivals first.
    table.sort(f.opponents, function(a, b)
        return (a.kills + a.deaths) > (b.kills + b.deaths)
    end)
    return f
end

-- A fight does not end with someone who just walked in: true when the record at
-- `last` is a death to a player who appears nowhere else in the fight. If the fight
-- has a kill with no victim identified, that could have been them, so it stays.
local function intruderDeath(list, first, last)
    local r = list[last]
    local guid = r.type == "death" and r.other and r.other.guid
    if not guid then return false end
    for i = first, last - 1 do
        local g = list[i].other and list[i].other.guid
        if g == guid then return false end
        if not g and list[i].type == "kill" then return false end
    end
    return true
end

-- The run of linked records around `rec`: the list and the first and last index.
-- Records removed by hand still link their neighbours, so removing a rival never
-- splits a fight in two.
local function chain(rec)
    local list = mine()
    local i
    for k = #list, 1, -1 do
        if list[k] == rec then i = k break end
    end
    if not i then return nil end
    local first, last = i, i
    while first > 1 and linked(list[first - 1], list[first]) do first = first - 1 end
    while last < #list and linked(list[last], list[last + 1]) do last = last + 1 end
    return list, first, last
end

-- The fight made by the run list[first..last], or nil when fewer than two records
-- are left. Records the player removed from their fight (rec.noFight) are left out
-- (they stay in My records), and so is a walk-in killer at the end. Also returns
-- the records that are in the fight and how many they are.
local function fromChain(list, first, last)
    local span, removed = {}, {}
    for k = first, last do
        if list[k].noFight then removed[#removed + 1] = list[k]
        else span[#span + 1] = list[k] end
    end
    local n = #span
    while n > 1 and intruderDeath(span, 1, n) do n = n - 1 end
    if n < 2 then return nil end
    local f = build(span, 1, n)
    if not f then return nil end
    f.removed = removed                         -- taken out by hand; Fights.Restore undoes it
    return f, span, n
end

-- The fight `rec` belongs to, or nil when it was a lone kill or death.
function Fights.For(rec)
    if not (rec and (rec.type == "kill" or rec.type == "death") and rec.context == "world") then return nil end
    if rec.noFight then return nil end
    local list, first, last = chain(rec)
    if not list then return nil end
    local f, span, n = fromChain(list, first, last)
    if not f then return nil end
    for k = 1, n do
        if span[k] == rec then return f end
    end
    return nil
end

-- Every fight of this character, newest first (the Fights tab of the window). Kept
-- until the records or the fights change; do not modify the list.
function Fights.All()
    local count = #BloodTallyDB.records
    if all and allCount == count then return all end
    local list, found = mine(), {}
    local first = 1
    while first <= #list do
        local last = first
        while last < #list and linked(list[last], list[last + 1]) do last = last + 1 end
        if last > first then
            local f = fromChain(list, first, last)
            if f then found[#found + 1] = f end
        end
        first = last + 1
    end
    local out = {}
    for i = #found, 1, -1 do out[#out + 1] = found[i] end
    all, allCount = out, count
    return out
end

local function changed()
    all = nil
    KB.Fire("FIGHTS_CHANGED")
end

-- Puts back everything that was removed by hand from this fight.
function Fights.Restore(fight)
    for _, r in ipairs(fight.removed or {}) do r.noFight = nil end
    changed()
end

-- Removing by hand: a rival who was not really part of the fight, or one record.
-- Only the fight changes; nothing is deleted from the records.
function Fights.ExcludeRival(fight, guid)
    for _, r in ipairs(fight.records) do
        if r.other and r.other.guid == guid then r.noFight = true end
    end
    changed()
end

function Fights.ExcludeRecord(rec)
    rec.noFight = true
    changed()
end

-- Puts a removed record back, with the other removed records of the same rival.
function Fights.Include(rec)
    local guid = rec.other and rec.other.guid
    local list, first, last = chain(rec)
    if list and guid then
        for k = first, last do
            local r = list[k]
            if r.noFight and r.other and r.other.guid == guid then r.noFight = nil end
        end
    end
    rec.noFight = nil
    changed()
end

-- The route of a fight on the map -------------------------------------------------
-- Records keep their position since 0.14.0 (rec.pos, see KB.PlayerSpot).

-- The records of the fight that have a position, on the map most of them share:
-- { map = id, points = { { i = place in the fight, x, y, rec } } }. nil with fewer
-- than two points (there is no route to draw).
function Fights.MapPoints(f)
    local count, best, bestN = {}, nil, 0
    for _, r in ipairs(f.records) do
        local p = r.pos
        if p and p.map and p.x and p.y then
            count[p.map] = (count[p.map] or 0) + 1
            if count[p.map] > bestN then best, bestN = p.map, count[p.map] end
        end
    end
    if bestN < 2 then return nil end
    local points = {}
    for i, r in ipairs(f.records) do
        local p = r.pos
        if p and p.map == best and p.x and p.y then
            points[#points + 1] = { i = i, x = p.x, y = p.y, rec = r }
        end
    end
    return { map = best, points = points }
end

-- How to frame the points in a view of viewW x viewH: the map art is layerW x layerH
-- pixels and the points are fractions of it. Returns the scale (view pixels per art
-- pixel) and the art pixel at the view's top left corner. The view keeps a margin
-- around the points and never zooms in closer than a seventh of the map's width.
-- It stays on the map when it can; a route longer than the view's shape allows is
-- shown whole, centred, with the background past the map's edge.
function Fights.MapView(points, layerW, layerH, viewW, viewH)
    local minX, maxX, minY, maxY = 1, 0, 1, 0
    for _, p in ipairs(points) do
        if p.x < minX then minX = p.x end
        if p.x > maxX then maxX = p.x end
        if p.y < minY then minY = p.y end
        if p.y > maxY then maxY = p.y end
    end
    local x0, x1, y0, y1 = minX * layerW, maxX * layerW, minY * layerH, maxY * layerH
    local shape = viewW / viewH
    local w = math.max((x1 - x0) * 1.3, layerW / 7)
    local h = math.max((y1 - y0) * 1.3, layerW / 7 / shape)
    if w / h < shape then w = h * shape else h = w / shape end
    local ox, oy
    if w <= layerW then ox = math.max(0, math.min(layerW - w, (x0 + x1) / 2 - w / 2))
    else ox = (layerW - w) / 2 end
    if h <= layerH then oy = math.max(0, math.min(layerH - h, (y0 + y1) / 2 - h / 2))
    else oy = (layerH - h) / 2 end
    return viewW / w, ox, oy
end

-- A copy of a fight with made-up positions around `spot`, to preview the map
-- (/btally fight test). Nothing is saved: the copy has its own record tables.
function Fights.WithTestPositions(f, spot)
    local copy = {}
    for k, v in pairs(f) do copy[k] = v end
    copy.records, copy.test = {}, true
    local x, y = spot.x, spot.y
    for i, r in ipairs(f.records) do
        local rc = {}
        for k, v in pairs(r) do rc[k] = v end
        -- A wandering path: each step up to about 1.5% of the map.
        x = math.max(0.02, math.min(0.98, x + (math.random() - 0.5) * 0.03))
        y = math.max(0.02, math.min(0.98, y + (math.random() - 0.5) * 0.03))
        rc.pos = { map = spot.map, x = x, y = y }
        copy.records[i] = rc
    end
    return copy
end

-- Your most recent fight, or nil.
function Fights.Latest()
    local list = mine()
    for i = #list, 2, -1 do
        if linked(list[i - 1], list[i]) then
            local f = Fights.For(list[i])
            if f then return f end
        end
    end
end

-- Localised title: Domination, Victory, Draw or Defeat.
function Fights.Title(f)
    local L = KB.L
    if f.domination then return L.fight_title_domination end
    if f.result == "win" then return L.fight_title_win end
    if f.result == "draw" then return L.fight_title_draw end
    return L.fight_title_loss
end

function Fights.TagText(tag)
    local L = KB.L
    if tag == "comeback" then return L.fight_tag_comeback end
    if tag == "revenge" then return L.fight_tag_revenge end
    if tag == "domination" then return L.fight_tag_domination end
    if tag == "sweep" then return L.fight_tag_sweep end
    return tag
end

-- "Fulano, Mengano +2": the first `n` rival names.
function Fights.Names(f, n)
    local names = {}
    for i, opp in ipairs(f.opponents) do
        if i > n then names[#names + 1] = "+" .. (#f.opponents - n) break end
        names[#names + 1] = opp.name or KB.L.unknown
    end
    return table.concat(names, ", ")
end

function Fights.Minutes(f)
    return math.max(1, math.floor((f.finish - f.start) / 60 + 0.5))
end
