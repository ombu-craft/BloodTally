local ADDON, KB = ...

-- Death detection. PLAYER_DEAD fires only on real deaths (not duels). The death
-- recap names the attackers; deaths whose killing blow is not a player are
-- ignored (see docs/tech.md section 4.4).

local function readRecap()
    if not (C_DeathRecap and C_DeathRecap.GetRecapEvents) then return nil end
    local ok, events = pcall(C_DeathRecap.GetRecapEvents)
    if ok and type(events) == "table" and #events > 0 then return events end
end

local function field(ev, key)
    return KB.safe(ev[key])
end

local function pickKillingBlow(events)
    local best, bestTs, fallback, fallbackTs
    for _, ev in ipairs(events) do
        local ts = field(ev, "timestamp") or 0
        if not fallback or ts > fallbackTs then fallback, fallbackTs = ev, ts end
        local overkill = field(ev, "overkill")
        if type(overkill) == "number" and overkill > 0 then
            if not best or ts > bestTs then best, bestTs = ev, ts end
        end
    end
    return best or fallback
end

local function handleDeath(events)
    if KB.GetContext() ~= "world" then KB.Count("death_ignored_nonworld") return end
    local blow = pickKillingBlow(events)
    if not blow then return end

    local killerGUID = field(blow, "sourceGUID")
    if not KB.isPlayerGUID(killerGUID) then return end   -- PvE death

    local c = KB.GetCached(killerGUID) or {}
    local recapName = field(blow, "sourceName")
    local spell = field(blow, "spellName")
    if not spell and field(blow, "event") == "SWING_DAMAGE" then spell = "Melee" end

    local assists, seen = {}, { [killerGUID] = true }
    for _, ev in ipairs(events) do
        local guid = field(ev, "sourceGUID")
        if KB.isPlayerGUID(guid) and not seen[guid] then
            seen[guid] = true
            local ac = KB.GetCached(guid) or {}
            assists[#assists + 1] = {
                guid = guid,
                name = ac.name or field(ev, "sourceName"),
                guild = ac.guild,
            }
        end
    end

    KB.Store.AddRecord({
        type = "death",
        confidence = "recap",
        other = {
            guid = killerGUID,
            name = c.name or recapName,
            level = c.level,
            class = c.class,
            guild = c.guild,
            guildKnown = c.guild ~= nil,
        },
        assists = assists,
        spell = spell,
    })
end

KB.On("PLAYER_DEAD", function()
    local events = readRecap()
    if events then
        handleDeath(events)
        return
    end
    -- The recap can lag the event slightly; retry once.
    C_Timer.After(0.5, function()
        local late = readRecap()
        if late then
            local ok, err = pcall(handleDeath, late)
            if not ok then KB.print("error in death handling: " .. tostring(err)) end
        end
    end)
end)
