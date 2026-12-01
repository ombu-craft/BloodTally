local ADDON, KB = ...

-- Guild vendetta alerts over addon messages. Two opt-in switches:
--
--   vendettaShare (owner): publish my active vendettas (GUIDs only) on the guild
--                          channel, and accept sighting reports about them.
--   vendettaWatch (helper): keep guildmates' published lists in memory only (never
--                          saved) and, when I see one of those players, send ONE
--                          direct addon whisper to the owner. Nobody else gets it.
--
-- Messages (prefix BTVEND):
--   GUILD   L|rev|idx|total|guid,guid,...   owner's list, in chunks of CHUNK guids
--   GUILD   Q                               "who has a list?" (a helper just came online)
--   GUILD   X                               owner stopped sharing: forget my list
--   WHISPER S|guid|zone                     helper -> owner: I saw this vendetta

local Net = {}
KB.VendettaNet = Net

local PREFIX = "BTVEND"
local CHUNK = 10                 -- guids per list message (255 byte limit)
local MAX_CHUNKS = 4             -- at most 40 shared vendettas
local SEND_INTERVAL = 1.0        -- seconds between queued guild messages
local LIST_DEBOUNCE = 15         -- wait after a change before publishing
local MIN_LIST_GAP = 30          -- never publish the list more often than this
local QUERY_COOLDOWN = 30        -- ignore repeated queries from the same sender
local REPORT_COOLDOWN = 120      -- helper: one report per (owner, player) per this many seconds
local SIGHTING_MIN_GAP = 10      -- owner: ignore a sender reporting more often than this
local MAX_OWNERS = 200           -- helper: lists kept in memory
local GUID_PATTERN = "^Player%-%d+%-%x+$"

local function settings() return BloodTallyDB.settings end
function Net.IsSharing() return settings().vendettaShare == true end
function Net.IsWatching() return settings().vendettaWatch == true end

-- Sending ----------------------------------------------------------------------

local queue, pumping = {}, false

local function pump()
    local item = table.remove(queue, 1)
    if not item then pumping = false return end
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, PREFIX, item.text, "GUILD")
    if not ok or (res ~= nil and res ~= 0 and res ~= true) then
        item.tries = item.tries + 1
        if item.tries < 5 then table.insert(queue, 1, item) end
        C_Timer.After(3, pump)
        return
    end
    C_Timer.After(SEND_INTERVAL, pump)
end

local function enqueue(text)
    if not IsInGuild() then return end
    queue[#queue + 1] = { text = text, tries = 0 }
    if not pumping then
        pumping = true
        C_Timer.After(0.1, pump)
    end
end

local function activeGuids()
    local out = {}
    for _, item in ipairs(KB.Vendetta.GetList()) do
        if item.e.active and #out < CHUNK * MAX_CHUNKS then out[#out + 1] = item.guid end
    end
    table.sort(out)
    return out
end

local lastSig, lastListSend, listPending = nil, -1000, false

local function sendList()
    if not IsInGuild() or not Net.IsSharing() then return end
    local guids = activeGuids()
    lastSig = table.concat(guids, ",")
    lastListSend = GetTime()
    local rev = time()
    local total = math.max(1, math.ceil(#guids / CHUNK))
    for i = 1, total do
        local slice = {}
        for j = (i - 1) * CHUNK + 1, math.min(i * CHUNK, #guids) do slice[#slice + 1] = guids[j] end
        enqueue(("L|%d|%d|%d|%s"):format(rev, i, total, table.concat(slice, ",")))
    end
end

local function scheduleList(delay)
    if listPending then return end
    listPending = true
    delay = math.max(delay, MIN_LIST_GAP - (GetTime() - lastListSend))
    C_Timer.After(delay, function()
        listPending = false
        sendList()
    end)
end

-- Receiving (helper side) --------------------------------------------------------

local watchers = {}   -- sender -> { rev, chunks = { [idx] = "guid,guid" }, set = { [guid] = true } }
local index = {}      -- guid -> { [sender] = true }

local function rebuildIndex()
    wipe(index)
    for sender, w in pairs(watchers) do
        for guid in pairs(w.set) do
            index[guid] = index[guid] or {}
            index[guid][sender] = true
        end
    end
end

local function shortName(sender)
    return (strsplit("-", sender))
end

local function isSelf(sender)
    return shortName(sender) == UnitName("player")
end

local function num(s, max)
    local n = tonumber(s)
    if not n or n < 0 or n > max then return nil end
    return math.floor(n)
end

local function handleList(sender, rev, idx, total, body)
    if not Net.IsWatching() or isSelf(sender) then return end
    rev, idx, total = num(rev, 4e9), num(idx, MAX_CHUNKS), num(total, MAX_CHUNKS)
    if not (rev and idx and total and idx >= 1 and idx <= total) then return end
    if type(body) ~= "string" then body = "" end

    local w = watchers[sender]
    if w and rev < w.rev then return end          -- an older list arriving late
    if not w or rev > w.rev then
        if not w then
            local n = 0
            for _ in pairs(watchers) do n = n + 1 end
            if n >= MAX_OWNERS then return end
        end
        w = { rev = rev, chunks = {}, set = {} }
        watchers[sender] = w
    end

    w.chunks[idx] = body
    wipe(w.set)
    for _, chunk in pairs(w.chunks) do
        for guid in chunk:gmatch("[^,]+") do
            if guid:find(GUID_PATTERN) then w.set[guid] = true end
        end
    end
    rebuildIndex()
end

local function handleForget(sender)
    if watchers[sender] then
        watchers[sender] = nil
        rebuildIndex()
    end
end

-- Receiving (owner side) ---------------------------------------------------------

local querySeen, sightSeen = {}, {}

local function handleQuery(sender)
    if not Net.IsSharing() or isSelf(sender) then return end
    local now = GetTime()
    if querySeen[sender] and now - querySeen[sender] < QUERY_COOLDOWN then return end
    querySeen[sender] = now
    if #activeGuids() == 0 then return end
    -- Spread the answers out: a whole guild answers a login query.
    scheduleList(math.random() * 20)
end

local function handleSighting(sender, guid, zone)
    if not Net.IsSharing() then return end
    if type(guid) ~= "string" or not guid:find(GUID_PATTERN) then return end
    if type(zone) ~= "string" or #zone > 64 then zone = "?" end
    local now = GetTime()
    if sightSeen[sender] and now - sightSeen[sender] < SIGHTING_MIN_GAP then return end
    sightSeen[sender] = now
    KB.Vendetta.AllySighting(guid, shortName(sender), zone)
end

KB.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if prefix ~= PREFIX then return end
    channel, text, sender = KB.safe(channel), KB.safe(text), KB.safe(sender)
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    local kind = strsplit("|", text)
    if channel == "GUILD" then
        if kind == "L" then
            local _, rev, idx, total, body = strsplit("|", text)
            handleList(sender, rev, idx, total, body)
        elseif kind == "Q" then
            handleQuery(sender)
        elseif kind == "X" then
            handleForget(sender)
        end
    elseif channel == "WHISPER" and kind == "S" then
        local _, guid, zone = strsplit("|", text)
        handleSighting(sender, guid, zone)
    end
end)

-- Detection (helper side) --------------------------------------------------------

local reported = {}
local reportedCount = 0

local function check(unit)
    if not next(index) or not Net.IsWatching() then return end
    if not unit or not UnitExists(unit) then return end
    local guid = KB.safe(UnitGUID(unit))
    if type(guid) ~= "string" then return end
    local owners = index[guid]
    if not owners or guid == UnitGUID("player") then return end
    if KB.GetContext() ~= "world" then return end

    local now = GetTime()
    local zone = (GetZoneText() or ""):gsub("|", "-")
    for owner in pairs(owners) do
        local key = owner .. guid
        if not reported[key] or now - reported[key] >= REPORT_COOLDOWN then
            if not reported[key] then
                reportedCount = reportedCount + 1
                if reportedCount > 400 then wipe(reported) reportedCount = 1 end
            end
            reported[key] = now
            pcall(C_ChatInfo.SendAddonMessage, PREFIX, ("S|%s|%s"):format(guid, zone), "WHISPER", owner)
            local seen = KB.GetCached(guid)
            KB.Vendetta.Log("sent", guid, seen and seen.name, zone, shortName(owner))
        end
    end
end

KB.On("NAME_PLATE_UNIT_ADDED", function(unit) check(unit) end)
KB.On("UPDATE_MOUSEOVER_UNIT", function() check("mouseover") end)
KB.On("PLAYER_TARGET_CHANGED", function() check("target") end)

-- Switches ---------------------------------------------------------------------

function Net.SetSharing(on)
    local was = Net.IsSharing()
    settings().vendettaShare = on and true or false
    if on == was then return end
    if on then
        sendList()
    else
        wipe(queue)
        enqueue("X")
    end
    KB.Fire("VENDETTA_NET_CHANGED")
end

function Net.SetWatching(on)
    local was = Net.IsWatching()
    settings().vendettaWatch = on and true or false
    if on == was then return end
    if on then
        enqueue("Q")
    else
        wipe(watchers)
        rebuildIndex()
    end
    KB.Fire("VENDETTA_NET_CHANGED")
end

-- Triggers ---------------------------------------------------------------------

-- Publish again only when the set of active vendettas changed (not on every score tick).
KB.Register("VENDETTA_CHANGED", function()
    if not Net.IsSharing() then return end
    if table.concat(activeGuids(), ",") ~= lastSig then scheduleList(LIST_DEBOUNCE) end
end)

KB.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    end
    C_Timer.After(12 + math.random() * 8, function()
        if Net.IsSharing() then sendList() end
    end)
    C_Timer.After(14 + math.random() * 8, function()
        if Net.IsWatching() then enqueue("Q") end
    end)
end)
