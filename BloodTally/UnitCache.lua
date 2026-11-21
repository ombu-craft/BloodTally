local ADDON, KB = ...

-- guid -> { name, guild, level, class, seenAt }
-- Keyed by GUID: death recap names carry the realm, UnitName does not.

local cache = {}
local count = 0
local MAX_ENTRIES = 600
local MAX_AGE = 30 * 60

local function prune()
    local now = GetTime()
    for guid, e in pairs(cache) do
        if now - e.seenAt > MAX_AGE then
            cache[guid] = nil
            count = count - 1
        end
    end
    if count > MAX_ENTRIES then
        wipe(cache)
        count = 0
    end
end

-- Read a player unit's details into the cache. Safe against secret values.
function KB.UpdateCache(unit)
    if not unit or not UnitExists(unit) then return end
    local isPlayer = UnitIsPlayer(unit)
    if issecretvalue and issecretvalue(isPlayer) then KB.Count("cache_isPlayer_secret") return end
    if not isPlayer then return end
    local guid = KB.safe(UnitGUID(unit))
    if not guid then KB.Count("cache_guid_secret") return end

    local e = cache[guid]
    if not e then
        if count >= MAX_ENTRIES then prune() end
        e = {}
        cache[guid] = e
        count = count + 1
    end

    local name = KB.safe(UnitName(unit))
    local level = KB.safe(UnitLevel(unit))
    local _, classFile = UnitClass(unit)
    classFile = KB.safe(classFile)
    local rawGuild = GetGuildInfo(unit)
    local guild = KB.safe(rawGuild)
    if issecretvalue and issecretvalue(rawGuild) then KB.Count("cache_guild_secret")
    elseif rawGuild == nil then KB.Count("cache_guild_nil")
    else KB.Count("cache_guild_ok") end

    if name then e.name = name else KB.Count("cache_name_secret") end
    if level then e.level = level end
    if classFile then e.class = classFile end
    -- A nil guild is ambiguous (data may not be loaded yet): never let it
    -- overwrite a guild we already know.
    if guild then e.guild = guild end
    e.seenAt = GetTime()
end

function KB.GetCached(guid)
    return guid and cache[guid] or nil
end

-- For duel messages, which only carry names.
function KB.FindCachedByName(fullName)
    if type(fullName) ~= "string" then return nil end
    for guid, e in pairs(cache) do
        local n = e.name
        if n and (fullName == n or fullName:find("^" .. n:gsub("%p", "%%%0") .. "[%s%-]")) then
            return guid, e
        end
    end
end

KB.On("UPDATE_MOUSEOVER_UNIT", function() KB.UpdateCache("mouseover") end)
KB.On("PLAYER_TARGET_CHANGED", function() KB.UpdateCache("target") end)
KB.On("NAME_PLATE_UNIT_ADDED", function(unit) KB.UpdateCache(unit) end)
