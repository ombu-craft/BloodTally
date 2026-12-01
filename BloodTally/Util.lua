local ADDON, KB = ...

-- Secret-safe helpers --------------------------------------------------------

-- Returns v, or nil if it is a "secret value" (unreadable by addons).
function KB.safe(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

function KB.isPlayerGUID(guid)
    return type(guid) == "string" and guid:find("^Player%-") ~= nil
end

-- Where the player is: "world", "battleground", "rated_bg", "arena" or "instance".
function KB.GetContext()
    local ok, _, instanceType = pcall(IsInInstance)
    instanceType = ok and KB.safe(instanceType) or nil
    if instanceType == "pvp" then
        local rated = false
        if C_PvP and C_PvP.IsRatedBattleground then
            local okR, r = pcall(C_PvP.IsRatedBattleground)
            rated = okR and KB.safe(r) == true
        end
        return rated and "rated_bg" or "battleground"
    elseif instanceType == "arena" then
        return "arena"
    elseif instanceType == "none" or instanceType == nil then
        return "world"
    end
    return "instance"
end

-- Week bucket used by the weekly leaderboard (weeks start on Monday).
function KB.WeekKey(ts)
    return date("%Y-%W", ts or time())
end

-- Where the player is right now: { map, x, y } on the zone map (x and y from 0 to 1,
-- as the world map shows them) and, when the client gives it, { wx, wy } in world
-- yards. nil when nothing can be read (instances hide positions).
function KB.PlayerSpot()
    local pos = {}
    if C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition then
        local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
        map = ok and KB.safe(map)
        if type(map) == "number" then
            local ok2, point = pcall(C_Map.GetPlayerMapPosition, map, "player")
            if ok2 and point and point.GetXY then
                local x, y = point:GetXY()
                x, y = KB.safe(x), KB.safe(y)
                if type(x) == "number" and type(y) == "number" and (x > 0 or y > 0) then
                    pos.map = map
                    pos.x = math.floor(x * 10000 + 0.5) / 10000
                    pos.y = math.floor(y * 10000 + 0.5) / 10000
                end
            end
        end
    end
    if UnitPosition then
        local ok, wy, wx = pcall(UnitPosition, "player")
        wy, wx = ok and KB.safe(wy), ok and KB.safe(wx)
        if type(wx) == "number" and type(wy) == "number" then
            pos.wx = math.floor(wx * 10 + 0.5) / 10
            pos.wy = math.floor(wy * 10 + 0.5) / 10
        end
    end
    if next(pos) == nil then return nil end
    return pos
end

-- Debug counters: /btally debug toggles them; results land in BloodTallyDB.debug.
function KB.Count(key)
    local db = BloodTallyDB
    if db and db.settings and db.settings.debug then
        db.debug = db.debug or {}
        db.debug[key] = (db.debug[key] or 0) + 1
    end
end

-- Addon version as written in the .toc ("?" if the client cannot tell).
function KB.Version()
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local ok, v = pcall(get, ADDON, "Version")
    return (ok and type(v) == "string" and v ~= "") and v or "?"
end

function KB.print(msg)
    print("|cffc41f3bBloodTally|r " .. tostring(msg))
end

-- Event dispatcher -----------------------------------------------------------
-- Handlers run in pcall so one failing module cannot break the others.

local frame = CreateFrame("Frame")
local handlers = {}
local errorsSeen = {}

local function reportError(where, err)
    local key = where .. tostring(err)
    if errorsSeen[key] then return end
    errorsSeen[key] = true
    KB.print("error in " .. where .. ": " .. tostring(err))
end

function KB.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        if not pcall(frame.RegisterEvent, frame, event) then
            KB.print("cannot register event " .. event)
        end
    end
    table.insert(handlers[event], fn)
end

frame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then reportError(event, err) end
    end
end)

-- Internal callbacks (module -> module / UI) -----------------------------------

local callbacks = {}

function KB.Register(name, fn)
    callbacks[name] = callbacks[name] or {}
    table.insert(callbacks[name], fn)
end

function KB.Fire(name, ...)
    local list = callbacks[name]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then reportError("callback " .. name, err) end
    end
end
