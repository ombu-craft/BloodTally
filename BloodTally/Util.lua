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
