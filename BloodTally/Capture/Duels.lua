local ADDON, KB = ...

-- Duel results come from a system message ("A has defeated B in a duel").
-- Patterns are built from the client's localized global strings.

-- Turn a format like "%1$s has defeated %2$s in a duel." into a Lua pattern.
-- Returns the pattern and the format-argument number of each capture, in order.
local function compile(fmt)
    if type(fmt) ~= "string" then return nil end
    fmt = fmt:gsub("%.$", "")
    local order = {}
    for n in fmt:gmatch("%%(%d)%$s") do order[#order + 1] = tonumber(n) end
    if #order == 0 then
        for _ in fmt:gmatch("%%s") do order[#order + 1] = #order + 1 end
    end
    local s = fmt:gsub("%%%d%$s", "\1"):gsub("%%s", "\1")
    s = s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    s = s:gsub("\1", "(.+)")
    return "^" .. s .. "%.?$", order
end

-- winnerArg / loserArg: which format argument (1 or 2) is which player.
local specs = {}
local function addSpec(global, winnerArg, loserArg)
    local pattern, order = compile(_G[global])
    if pattern then
        specs[#specs + 1] = { pattern = pattern, order = order, winner = winnerArg, loser = loserArg }
    end
end
addSpec("DUEL_WINNER_KNOCKOUT", 1, 2)   -- "%1$s has defeated %2$s in a duel"
addSpec("DUEL_WINNER_RETREAT", 2, 1)    -- "%1$s has fled from %2$s in a duel"

local function isMe(name)
    local me = UnitName("player")
    if not me or not name then return false end
    return name == me or name:find("^" .. me:gsub("%p", "%%%0") .. "[%s%-]") ~= nil
end

local function parse(msg)
    for _, spec in ipairs(specs) do
        local caps = { msg:match(spec.pattern) }
        if #caps >= 2 then
            local byArg = {}
            for i, argNo in ipairs(spec.order) do byArg[argNo] = caps[i] end
            return byArg[spec.winner], byArg[spec.loser]
        end
    end
end

KB.On("CHAT_MSG_SYSTEM", function(msg)
    msg = KB.safe(msg)
    if type(msg) ~= "string" then return end
    local winner, loser = parse(msg)
    if not winner then return end

    local result, opponent
    if isMe(winner) then
        result, opponent = "win", loser
    elseif isMe(loser) then
        result, opponent = "loss", winner
    else
        return   -- someone else's duel
    end

    local guid, c = KB.FindCachedByName(opponent)
    c = c or {}
    KB.Store.AddRecord({
        type = "duel",
        result = result,
        confidence = guid and "cache" or "message",
        other = {
            guid = guid,
            name = c.name or opponent,
            level = c.level,
            class = c.class,
            guild = c.guild,
            guildKnown = c.guild ~= nil,
        },
    })
end)
