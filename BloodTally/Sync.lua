local ADDON, KB = ...

-- Guild sync over addon messages (see docs/tech.md section 6).
-- Each character is the only authority for its own totals; peers keep the
-- latest message with the highest `rev` per character.

local Sync = {}
KB.Sync = Sync

local PREFIX = "BTALLY"
local SEND_INTERVAL = 1.0      -- seconds between queued messages
local PERIODIC = 600           -- base re-announce interval (grows with guild size)
local PERIODIC_MAX = 3600      -- ...but never beyond an hour
local DEBOUNCE = 20            -- wait after a new record before announcing
local MIN_SEND_GAP = 45        -- never announce our own stats more often than this
local ANSWER_MIN_GAP = 20      -- don't answer a request if we announced recently
local ANSWER_BUDGET = 40       -- in big guilds only about this many members answer a request
local REQUEST_COOLDOWN = 30    -- ignore repeated requests from the same sender
local SYNC_COOLDOWN = 30       -- manual /btally sync cooldown
local MAX_TRIES = 5

-- Traffic scaling (see docs/tech.md 6.4): the more guild members are online, the
-- fewer and the more spread out the messages each client sends.

local queue, pumping = {}, false
local sendPending = false
local lastOwnSend, lastSyncNow = -1000, -1000

-- Sending ---------------------------------------------------------------------

local function pump()
    local item = table.remove(queue, 1)
    if not item then pumping = false return end

    local ok, res = pcall(C_ChatInfo.SendAddonMessage, PREFIX, item.text, "GUILD")
    if not ok or (res ~= nil and res ~= 0 and res ~= true) then
        KB.Count("sync_send_failed")
        item.tries = item.tries + 1
        if item.tries < MAX_TRIES then table.insert(queue, 1, item) end
        C_Timer.After(3, pump)
        return
    end
    KB.Count("sync_sent")
    C_Timer.After(SEND_INTERVAL, pump)
end

local function enqueue(text)
    queue[#queue + 1] = { text = text, tries = 0 }
    if not pumping then
        pumping = true
        C_Timer.After(0.1, pump)
    end
end

-- The leaderboard only counts records made while in the current guild. With no
-- guild (or guild info not loaded yet) "" matches nothing, so we never leak
-- unfiltered totals.
local function ownEntry()
    local guild = KB.CurrentGuild()
    local t = KB.Store.Totals(guild or "")
    return {
        guild = guild,
        inst = KB.Store.GetInstance(),
        guid = UnitGUID("player"),
        name = UnitName("player"),
        rev = KB.Store.GetRev(),
        kills = t.kills,
        deaths = t.deaths,
        weekKey = KB.WeekKey(),
        weekKills = t.weekKills,
        weekDeaths = t.weekDeaths,
        best = t.bestStreak,
    }
end

local function encode(e)
    return table.concat({
        "S", e.guid, e.name, e.rev, e.kills, e.deaths, e.weekKey, e.weekKills, e.weekDeaths, e.best,
        e.guild or "", e.inst or "",
    }, "|")
end

-- Privacy switch. When off, nothing is sent (stats, requests or answers); the
-- addon only listens, so the board still fills in from members who share.
function Sync.IsSharing()
    return BloodTallyDB.settings.shareStats ~= false
end

local function sendOwn()
    if not IsInGuild() or not Sync.IsSharing() then return end
    if not KB.CurrentGuild() then return end   -- guild info not loaded yet
    enqueue(encode(ownEntry()))
    lastOwnSend = GetTime()
end

local function clamp(v, lo, hi)
    return math.max(lo, math.min(hi, v))
end

-- Number of guild members online right now (1 if unknown).
local function guildOnline()
    local ok, _, online = pcall(GetNumGuildMembers)
    online = ok and tonumber(online) or 1
    return math.max(1, online)
end

local function scheduleSend(delay)
    if sendPending then return end
    sendPending = true
    -- Respect the minimum gap between our own announcements.
    delay = math.max(delay, MIN_SEND_GAP - (GetTime() - lastOwnSend))
    C_Timer.After(delay, function()
        sendPending = false
        sendOwn()
    end)
end

local function requestAll()
    if IsInGuild() and Sync.IsSharing() then enqueue("R|*") end
end

-- Turns sharing on or off. Turning it off asks peers to forget this character
-- (an "F" message) and drops anything still waiting to be sent.
function Sync.SetSharing(on)
    local was = Sync.IsSharing()
    BloodTallyDB.settings.shareStats = on and true or false
    if on == was then return end
    if on then
        sendOwn()
        requestAll()
    else
        wipe(queue)
        if IsInGuild() then enqueue("F|" .. UnitGUID("player")) end
    end
    KB.Fire("SHARING_CHANGED")
end

function Sync.SyncNow()
    local L = KB.L
    if not IsInGuild() then KB.print(L.sync_no_guild) return end
    if not Sync.IsSharing() then KB.print(L.share_sync_blocked) return end
    local now = GetTime()
    if now - lastSyncNow < SYNC_COOLDOWN then
        KB.print(L.sync_wait:format(SYNC_COOLDOWN - (now - lastSyncNow)))
        return
    end
    lastSyncNow = now
    sendOwn()
    requestAll()
    KB.print(L.sync_requested)
end

-- Receiving -------------------------------------------------------------------

local function num(s, max)
    local n = tonumber(s)
    if not n or n < 0 or n > (max or 10000000) then return nil end
    return math.floor(n)
end

-- True when the message sender ("Name" or "Name Surname"/"Name-Realm") is `name`.
-- Stops one member from posting stats (or a "forget") on behalf of another.
local function senderMatches(sender, name)
    sender = KB.safe(sender)
    if type(sender) ~= "string" or type(name) ~= "string" or name == "" then return false end
    return sender == name or sender:find("^" .. name:gsub("%p", "%%%0") .. "[%s%-]") ~= nil
end

local function handleStats(sender, _, guid, name, rev, kills, deaths, weekKey, wk, wd, best, guild, inst)
    if not KB.isPlayerGUID(guid) or guid == UnitGUID("player") then return end
    -- Newer clients tag their totals with the guild they were counted in; ignore
    -- ones counted in another guild. Older clients send no tag (accepted as is).
    if type(guild) == "string" and guild ~= "" and guild ~= KB.CurrentGuild() then
        KB.Count("sync_other_guild")
        return
    end
    if type(name) ~= "string" or name == "" or #name > 40 then return end
    if not senderMatches(sender, name) then
        KB.Count("sync_name_mismatch")
        return
    end
    if type(weekKey) ~= "string" or #weekKey > 8 then return end
    rev, kills, deaths = num(rev, 1e9), num(kills), num(deaths)
    wk, wd, best = num(wk), num(wd), num(best)
    if not (rev and kills and deaths and wk and wd and best) then
        KB.Count("sync_bad_message")
        return
    end

    local board = BloodTallyDB.board
    local prev = board[guid]
    -- A different instance id means the member's data was reinstalled or moved to
    -- another PC, so their revision restarted: take the entry whatever its revision.
    if type(inst) ~= "string" or inst == "" or #inst > 16 or inst:find("[^%x]") then inst = nil end
    local sameData = not (inst and prev and prev.inst ~= inst)
    if prev and sameData and prev.rev >= rev then
        -- Same revision = a periodic re-announce: proof the member is still around.
        if prev.rev == rev then prev.receivedAt = time() end
        return
    end

    board[guid] = {
        name = name, rev = rev, kills = kills, deaths = deaths,
        weekKey = weekKey, weekKills = wk, weekDeaths = wd, best = best,
        receivedAt = time(), inst = inst,
    }
    KB.Count("sync_received")
    KB.Fire("BOARD_UPDATED")
end

local requestSeen = {}   -- sender -> time of their last request

local function handleRequest(sender)
    if not Sync.IsSharing() then return end
    local now = GetTime()

    -- One request per sender per cooldown (also blunts a client that spams them).
    sender = KB.safe(sender)
    if type(sender) == "string" then
        local last = requestSeen[sender]
        if last and now - last < REQUEST_COOLDOWN then
            KB.Count("sync_request_ignored")
            return
        end
        requestSeen[sender] = now
        if now % 1 < 0.05 then   -- occasional cleanup so the table stays small
            for s, t in pairs(requestSeen) do
                if now - t > 300 then requestSeen[s] = nil end
            end
        end
    end

    local online = guildOnline()
    -- In a big guild only a sample answers; the rest arrive with the periodic
    -- announcements, so the board still completes without a flood.
    if online > ANSWER_BUDGET and math.random() > ANSWER_BUDGET / online then
        KB.Count("sync_request_skipped")
        return
    end
    if now - lastOwnSend < ANSWER_MIN_GAP then return end

    -- Spread answers over a window that grows with the number of members online.
    scheduleSend(math.random() * clamp(online * 0.4, 10, 60))
end

-- A member stopped sharing: drop their entry (only if the sender is that member).
local function handleForget(sender, _, guid)
    local entry = BloodTallyDB.board[guid]
    if entry and senderMatches(sender, entry.name) then
        BloodTallyDB.board[guid] = nil
        KB.Fire("BOARD_UPDATED")
    end
end

KB.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if prefix ~= PREFIX then return end
    channel, text = KB.safe(channel), KB.safe(text)
    if channel ~= "GUILD" or type(text) ~= "string" then return end
    local kind = strsplit("|", text)
    if kind == "S" then
        handleStats(sender, strsplit("|", text))
    elseif kind == "R" then
        handleRequest(sender)
    elseif kind == "F" then
        handleForget(sender, strsplit("|", text))
    end
end)

-- Leaderboard data ------------------------------------------------------------

-- period: "all" or "week". Returns a list including this character.
function Sync.GetBoard(period)
    local weekKey = KB.WeekKey()

    local function make(e, isMe, updated)
        local kills, deaths, best = e.kills, e.deaths, e.best
        if period == "week" then
            if e.weekKey == weekKey then
                kills, deaths = e.weekKills, e.weekDeaths
            else
                kills, deaths = 0, 0
            end
            best = nil
        end
        return {
            guid = e.guid, name = e.name, kills = kills, deaths = deaths,
            kd = deaths > 0 and kills / deaths or kills,
            best = best, updated = updated, isMe = isMe,
        }
    end

    local list = { make(ownEntry(), true, time()) }
    for guid, e in pairs(BloodTallyDB.board) do
        list[#list + 1] = make({
            guid = guid, name = e.name, kills = e.kills, deaths = e.deaths,
            weekKey = e.weekKey, weekKills = e.weekKills, weekDeaths = e.weekDeaths,
            best = e.best,
        }, false, e.receivedAt)
    end
    return list
end

-- Triggers --------------------------------------------------------------------

-- Joined, left or switched guild: the board belongs to the guild it was built in,
-- and our own counted totals change, so the revision is bumped to make peers
-- accept the new numbers.
local function checkGuildChange()
    local guild = KB.CurrentGuild()
    if guild and BloodTallyDB.boardGuild ~= guild then
        BloodTallyDB.board = {}
        BloodTallyDB.boardGuild = guild
        KB.Store.BumpRev()
        KB.Fire("BOARD_UPDATED")
        scheduleSend(2)
    end
end

KB.On("PLAYER_GUILD_UPDATE", function(unit)
    if unit and unit ~= "player" then return end
    C_Timer.After(3, checkGuildChange)   -- guild info arrives a moment later
end)

KB.Register("RECORD_ADDED", function(rec)
    if (rec.type == "kill" or rec.type == "death") and rec.context == "world" then
        KB.Store.BumpRev()
        scheduleSend(DEBOUNCE)
    end
end)

KB.Register("RECORDS_RESET", function()
    KB.Store.BumpRev()
    scheduleSend(2)
end)

KB.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    end

    -- Guild info loads a little after login. Wipe the board if the guild changed.
    C_Timer.After(9, function()
        -- Totals are now counted per guild: bump the revision once so peers
        -- accept the recomputed numbers.
        if BloodTallyDB.syncSchema ~= 2 then
            BloodTallyDB.syncSchema = 2
            KB.Store.BumpRev()
        end
        checkGuildChange()
    end)

    C_Timer.After(10 + math.random() * 8, function()
        sendOwn()
        requestAll()
    end)

    -- Periodic re-announce: the interval grows with the guild size (600 s up to
    -- 40 members online, proportionally longer after that) and is jittered.
    local function periodic()
        local interval = clamp(PERIODIC * math.max(1, guildOnline() / 40), PERIODIC, PERIODIC_MAX)
        C_Timer.After(interval * (0.9 + math.random() * 0.2), function()
            scheduleSend(math.random() * 20)
            periodic()
        end)
    end
    periodic()
end)
