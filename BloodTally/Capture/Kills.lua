local ADDON, KB = ...

-- Kill detection. The combat log is not available to addons, so a kill is
-- confirmed by the honorable-kills counter and the victim is identified by a
-- recently seen dead enemy player (see docs/tech.md section 4.3).

local DEBOUNCE = 0.6        -- PLAYER_PVP_KILLS_CHANGED fires twice per kill
local VICTIM_WINDOW = 5     -- seconds a dead player stays a victim candidate
local BUFFER_TTL = 10

local deadBuf = {}          -- { guid, name, t, claimed }
local baseline              -- last known lifetime honorable kills
local pending = false
local lastHonor             -- { n, t }
local lastKill              -- { rec, t }

local function readKills()
    if not GetPVPLifetimeStats then return nil end
    local ok, kills = pcall(GetPVPLifetimeStats)
    if ok then
        kills = KB.safe(kills)
        if type(kills) == "number" then return kills end
    end
end

local function trimBuffer(now)
    for i = #deadBuf, 1, -1 do
        if now - deadBuf[i].t > BUFFER_TTL then table.remove(deadBuf, i) end
    end
end

local function trackedUnit(unit)
    if type(unit) ~= "string" then return false end
    return unit == "target" or unit == "mouseover" or unit == "focus"
        or unit:find("^nameplate") ~= nil
end

-- A dead hostile player seen on a unit we can watch becomes a victim candidate.
KB.On("UNIT_HEALTH", function(unit)
    if not trackedUnit(unit) then return end
    KB.Count("uh_tracked")
    local isPlayer = UnitIsPlayer(unit)
    if issecretvalue and issecretvalue(isPlayer) then KB.Count("uh_isPlayer_secret") return end
    if not isPlayer then return end
    local dead = UnitIsDeadOrGhost(unit)
    if issecretvalue and issecretvalue(dead) then KB.Count("uh_dead_secret") return end
    if not dead then return end
    KB.Count("uh_dead_player")
    local canAttack = UnitCanAttack("player", unit)
    if issecretvalue and issecretvalue(canAttack) then KB.Count("uh_canAttack_secret") return end
    if not canAttack then KB.Count("uh_canAttack_false") return end

    local guid = KB.safe(UnitGUID(unit))
    if not guid then KB.Count("uh_guid_secret") return end
    if guid == UnitGUID("player") then return end
    KB.Count("uh_buffered")

    local now = GetTime()
    trimBuffer(now)
    for _, e in ipairs(deadBuf) do
        if e.guid == guid then return end
    end
    KB.UpdateCache(unit)
    deadBuf[#deadBuf + 1] = { guid = guid, name = KB.safe(UnitName(unit)), t = now }
end)

local function claimVictim(now)
    for i = #deadBuf, 1, -1 do
        local e = deadBuf[i]
        if not e.claimed and now - e.t <= VICTIM_WINDOW then
            e.claimed = true
            return e
        end
    end
end

-- Who you were grouped with when a kill counted. In a group the game gives the
-- honorable kill to every member nearby, so a group kill may have been landed by
-- someone else. Party members are listed; for a raid only its size is kept.
local function groupSnapshot()
    if not (IsInGroup and IsInGroup()) then return nil end
    local raid = IsInRaid and IsInRaid() or false
    local g = { size = GetNumGroupMembers and KB.safe(GetNumGroupMembers()) or nil, raid = raid or nil }
    if not raid then
        g.members = {}
        for i = 1, 4 do
            local unit = "party" .. i
            if UnitExists(unit) then
                local _, class = UnitClass(unit)
                g.members[#g.members + 1] = {
                    name = KB.safe(UnitName(unit)),
                    guid = KB.safe(UnitGUID(unit)),
                    class = KB.safe(class),
                    level = KB.safe(UnitLevel(unit)),
                }
            end
        end
        g.size = g.size or (#g.members + 1)
    end
    return g
end

local function buildKill(victim, now)
    local rec = { type = "kill", confidence = "none", other = {}, group = groupSnapshot() }
    if victim then
        local c = KB.GetCached(victim.guid) or {}
        rec.confidence = "unit"
        rec.other = {
            guid = victim.guid,
            name = c.name or victim.name,
            level = c.level,
            class = c.class,
            guild = c.guild,
            guildKnown = c.guild ~= nil,
        }
    end
    if lastHonor and now - lastHonor.t < 3 then
        rec.honor = lastHonor.n
        lastHonor = nil
    end
    return rec
end

local function process()
    pending = false
    local current = readKills()
    if not current then return end
    if not baseline then baseline = current return end

    local delta = current - baseline
    baseline = current
    if delta <= 0 then return end

    -- v1 only records open-world kills; the baseline is already updated so
    -- battleground kills are never counted later.
    if KB.GetContext() ~= "world" then KB.Count("kill_ignored_nonworld") return end

    local now = GetTime()
    for _ = 1, math.min(delta, 5) do
        local victim = claimVictim(now)
        KB.Count(victim and "kill_with_victim" or "kill_no_victim")
        local rec = KB.Store.AddRecord(buildKill(victim, now))
        lastKill = { rec = rec, t = now }
    end
end

KB.On("PLAYER_PVP_KILLS_CHANGED", function()
    if pending then return end
    pending = true
    C_Timer.After(DEBOUNCE, process)
end)

-- The honor message arrives about a second after the kill and names no victim;
-- it only supplies the honor amount.
KB.On("CHAT_MSG_COMBAT_HONOR_GAIN", function(msg)
    msg = KB.safe(msg)
    if type(msg) ~= "string" then return end
    local n = tonumber(msg:match("(%d+)"))
    if not n then return end
    local now = GetTime()
    if lastKill and now - lastKill.t < 4 and not lastKill.rec.honor then
        lastKill.rec.honor = n
    else
        lastHonor = { n = n, t = now }
    end
end)

KB.On("PLAYER_LOGIN", function()
    baseline = readKills()
end)
