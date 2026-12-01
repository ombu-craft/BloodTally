local ADDON, KB = ...
local L = KB.L

-- Vendetta: players you marked by hand. When one shows up near you (nameplate,
-- mouseover or target) you get an alert. Each vendetta keeps a score (how many
-- times they killed you / you killed them). Removing a vendetta only stops the
-- alerts: the entry and its score stay, and marking again resumes from there.
--
-- Data: BloodTallyDB.vendettas[myGUID][theirGUID] =
--   { name, class, level, guild, markedAt, active, kills, deaths, lastSeen, lastZone }
-- kills  = times you killed them
-- deaths = times they killed you

local V = {}
KB.Vendetta = V

local HOLD, FADE = 3.5, 1.2      -- alert on-screen time / fade-out time (seconds)

local lastAlert = {}             -- theirGUID -> GetTime() of the last alert

-- Data -------------------------------------------------------------------------

local function mine()
    local me = UnitGUID("player")
    if not me then return nil end
    local all = BloodTallyDB.vendettas
    all[me] = all[me] or {}
    return all[me]
end

local function settings()
    return BloodTallyDB.settings
end

-- Score from the records already saved, so marking someone who killed you
-- before does not start from 0-0.
local function seedScore(guid)
    local me = UnitGUID("player")
    local kills, deaths = 0, 0
    for _, r in ipairs(BloodTallyDB.records) do
        if r.me and r.me.guid == me and r.context == "world"
            and r.other and r.other.guid == guid then
            if r.type == "kill" then kills = kills + 1
            elseif r.type == "death" then deaths = deaths + 1 end
        end
    end
    return kills, deaths
end

function V.Mark(guid, info)
    local list = mine()
    if not list or not KB.isPlayerGUID(guid) then return nil end
    info = info or {}
    local e = list[guid]
    local state
    if e then
        state = e.active and "already" or "reactivated"
        e.active = true
    else
        e = { markedAt = time(), active = true }
        e.kills, e.deaths = seedScore(guid)
        list[guid] = e
        state = "new"
    end
    e.name = info.name or e.name
    e.class = info.class or e.class
    e.level = info.level or e.level
    e.guild = info.guild or e.guild
    KB.Fire("VENDETTA_CHANGED")
    return e, state
end

function V.Remove(guid)
    local list = mine()
    local e = list and list[guid]
    if not e or not e.active then return nil end
    e.active = false
    KB.Fire("VENDETTA_CHANGED")
    return e
end

-- Active vendetta whose name matches (case-insensitive, realm suffix ignored).
local function findActiveByName(text)
    local list = mine()
    if not list or not text or text == "" then return nil end
    text = text:lower()
    for guid, e in pairs(list) do
        if e.active and e.name then
            local n = e.name:lower()
            if n == text or n:match("^([^%-]+)") == text then return guid, e end
        end
    end
end

-- Sorted array of { guid, entry }: active first, then by name.
function V.GetList()
    local out = {}
    for guid, e in pairs(mine() or {}) do out[#out + 1] = { guid = guid, e = e } end
    table.sort(out, function(a, b)
        if a.e.active ~= b.e.active then return a.e.active end
        return (a.e.name or "") < (b.e.name or "")
    end)
    return out
end

-- Score keeping ---------------------------------------------------------------

KB.Register("RECORD_ADDED", function(rec)
    local guid = rec.other and rec.other.guid
    if not guid then return end
    local list = mine()
    local e = list and list[guid]
    if not (e and e.active) then return end
    if rec.type == "kill" then e.kills = (e.kills or 0) + 1
    elseif rec.type == "death" then e.deaths = (e.deaths or 0) + 1
    else return end
    KB.Fire("VENDETTA_CHANGED")
end)

-- Alert ------------------------------------------------------------------------

local frame
local ALERT_FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

-- Up to 0.13.2 this asked for the strata "FULLSCREEN_UI", which does not exist: the
-- call failed, the frame was left half built and every alert ended in an error
-- instead of a message. The frame is now kept only once it is complete.
local function buildFrame()
    local f = CreateFrame("Frame", "BloodTallyVendettaAlert", UIParent)
    f:SetSize(640, 70)
    f:SetPoint("TOP", UIParent, "TOP", 0, -170)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:Hide()

    f.title = f:CreateFontString(nil, "OVERLAY")
    f.title:SetFont(ALERT_FONT, 30, "OUTLINE")
    f.title:SetPoint("TOP", f, "TOP", 0, 0)

    f.sub = f:CreateFontString(nil, "OVERLAY")
    f.sub:SetFont(ALERT_FONT, 15, "OUTLINE")
    f.sub:SetPoint("TOP", f.title, "BOTTOM", 0, -4)

    f.t = 0
    f:SetScript("OnUpdate", function(self, elapsed)
        self.t = self.t + elapsed
        if self.t < HOLD then
            self:SetAlpha(1)
        else
            local a = 1 - (self.t - HOLD) / FADE
            if a <= 0 then self:Hide() else self:SetAlpha(a) end
        end
    end)
    frame = f
end

local function coloredName(e)
    local name = e.name or L.unknown
    local c = e.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[e.class]
    if c then
        local function byte(v) return math.floor(v * 255 + 0.5) end
        return ("|cff%02x%02x%02x%s|r"):format(byte(c.r), byte(c.g), byte(c.b), name)
    end
    return name
end

-- Log of alerts -----------------------------------------------------------------
-- What happened and when, so it can be checked afterwards: "seen" (you saw one of
-- your vendettas), "ally" (a guildmate warned you) and "sent" (you warned a
-- guildmate about one of theirs). Newest last, capped. /btally vendetta log prints it.

local LOG_MAX = 200

function V.Log(kind, guid, name, zone, who, shown)
    local db = BloodTallyDB
    db.vendettaLog = db.vendettaLog or {}
    local log = db.vendettaLog
    log[#log + 1] = { ts = time(), kind = kind, guid = guid, name = name, zone = zone, who = who,
        shown = shown and true or nil }
    while #log > LOG_MAX do table.remove(log, 1) end
end

local function printLog(arg)
    local log = BloodTallyDB.vendettaLog or {}
    if #log == 0 then KB.print(L.vendetta_log_empty) return end
    local n = math.max(1, math.min(50, tonumber(arg) or 10))
    KB.print(L.vendetta_log_title:format(math.min(n, #log), #log))
    for i = math.max(1, #log - n + 1), #log do
        local e = log[i]
        local when = date("%d/%m %H:%M", e.ts)
        local name, zone, who = e.name or L.unknown, e.zone or "?", e.who or "?"
        if e.kind == "ally" then
            print("  " .. L.vendetta_log_ally:format(when, who, name, zone)
                .. (e.shown and "" or (" " .. L.vendetta_log_noalert)))
        elseif e.kind == "sent" then
            print("  " .. L.vendetta_log_sent:format(when, who, name, zone))
        else
            print("  " .. L.vendetta_log_seen:format(when, name, zone))
        end
    end
end

-- spotter/zone are set for an alert that came from a guildmate who saw them:
-- yellow instead of red, a softer sound and a line saying who saw them where.
local function showAlert(e, spotter, zone)
    if not frame then buildFrame() end
    frame.t = 0
    local score = L.vendetta_score:format(e.deaths or 0, e.kills or 0)
    frame.title:SetText(L.vendetta_alert:format(coloredName(e)))
    if spotter then
        frame.title:SetTextColor(1, 0.82, 0)
        frame.sub:SetText(L.vendetta_ally_sub:format(spotter, zone or "?") .. "\n" .. score)
    else
        frame.title:SetTextColor(1, 0.15, 0.15)
        frame.sub:SetText(score)
    end
    frame.sub:SetTextColor(1, 0.85, 0.5)
    frame:SetAlpha(1)
    frame:Show()
    if settings().vendettaSound then
        local kit = spotter and ((SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081)
            or ((SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959)
        pcall(PlaySound, kit)
    end
end

-- A guildmate saw one of my vendettas (see VendettaNet.lua). Shares the alert
-- cooldown with my own sightings, so I am not warned twice for the same player.
function V.AllySighting(guid, spotter, zone)
    local list = mine()
    local e = list and list[guid]
    if not (e and e.active) then return end

    local now = GetTime()
    local show = settings().vendettaAlert
        and not (lastAlert[guid] and now - lastAlert[guid] < (settings().vendettaCooldown or 60))
    V.Log("ally", guid, e.name, zone, spotter, show)
    if not settings().vendettaAlert then return end

    e.lastSeen = time()
    e.lastZone = zone
    KB.Fire("VENDETTA_CHANGED")

    if not show then return end
    lastAlert[guid] = now
    showAlert(e, spotter, zone)
end

-- Detection --------------------------------------------------------------------

-- Voice emote when a vendetta shows up near me (not for a guildmate's warning:
-- the player is not actually close then). Default is /attacktarget.
local function doEmote()
    local s = settings()
    if not s.vendettaEmote then return end
    pcall(DoEmote, s.vendettaEmoteToken or "ATTACKMYTARGET")
end

local function check(unit)
    if not settings().vendettaAlert then return end
    if not unit or not UnitExists(unit) then return end
    local guid = KB.safe(UnitGUID(unit))
    if type(guid) ~= "string" then return end
    local list = mine()
    local e = list and list[guid]
    if not (e and e.active) then return end

    -- Keep the stored details fresh.
    KB.UpdateCache(unit)
    local c = KB.GetCached(guid)
    if c then
        e.name = c.name or e.name
        e.class = c.class or e.class
        e.level = c.level or e.level
        e.guild = c.guild or e.guild
    end
    e.lastSeen = time()
    e.lastZone = GetZoneText()

    if KB.GetContext() ~= "world" then return end
    local now = GetTime()
    if lastAlert[guid] and now - lastAlert[guid] < (settings().vendettaCooldown or 60) then return end
    lastAlert[guid] = now
    V.Log("seen", guid, e.name, e.lastZone, nil, true)
    showAlert(e)
    doEmote()
end

KB.On("NAME_PLATE_UNIT_ADDED", function(unit) check(unit) end)
KB.On("UPDATE_MOUSEOVER_UNIT", function() check("mouseover") end)
KB.On("PLAYER_TARGET_CHANGED", function() check("target") end)

-- Commands ---------------------------------------------------------------------

local function score(e)
    return e.deaths or 0, e.kills or 0
end

local function markAndReport(guid, info)
    local e, state = V.Mark(guid, info)
    if not e then return end
    if state == "already" then
        KB.print(L.vendetta_already:format(coloredName(e)))
    elseif state == "reactivated" then
        KB.print(L.vendetta_reactivated:format(coloredName(e), score(e)))
    else
        KB.print(L.vendetta_marked:format(coloredName(e)))
    end
end

local function markUnit(unit)
    if not UnitExists(unit) then KB.print(L.vendetta_no_target) return end
    local guid = KB.safe(UnitGUID(unit))
    if not KB.isPlayerGUID(guid) then KB.print(L.vendetta_not_player) return end
    if guid == UnitGUID("player") then KB.print(L.vendetta_self) return end
    KB.UpdateCache(unit)
    local c = KB.GetCached(guid) or {}
    markAndReport(guid, c)
end

-- The most recent death caused by a player (only that one, not every killer).
-- Command only: the window has a +V button on every death row instead.
local function markLastKiller()
    local me = UnitGUID("player")
    local records = BloodTallyDB.records
    for i = #records, 1, -1 do
        local r = records[i]
        if r.type == "death" and r.me and r.me.guid == me and r.other and r.other.guid then
            markAndReport(r.other.guid, r.other)
            return
        end
    end
    KB.print(L.vendetta_no_killer)
end

-- Mark / unmark with a chat message; used by the window and the commands.
V.MarkGuid = markAndReport

function V.MarkRecord(rec)
    local o = rec and rec.other
    if o and o.guid then markAndReport(o.guid, o) end
end

local function removeAndReport(guid)
    local e = guid and V.Remove(guid)
    if e then
        KB.print(L.vendetta_removed:format(coloredName(e), score(e)))
    else
        KB.print(L.vendetta_not_found)
    end
end
V.RemoveGuid = removeAndReport

local function removeByArg(arg)
    if arg == "" then
        removeAndReport(UnitExists("target") and KB.safe(UnitGUID("target")) or nil)
    else
        removeAndReport((findActiveByName(arg)))
    end
end

local function printList()
    local list = V.GetList()
    if #list == 0 then KB.print(L.vendetta_list_empty) return end
    for _, item in ipairs(list) do
        local e = item.e
        print(L.vendetta_list_line:format(coloredName(e),
            e.active and "" or (" " .. L.vendetta_inactive), score(e)))
    end
end

local function toggle(key, onText, offText)
    local s = settings()
    s[key] = not s[key]
    KB.print(s[key] and onText or offText)
end

function V.Get(guid)
    local list = mine()
    return list and list[guid]
end

function V.MarkTarget() markUnit("target") end

function V.Command(rest)
    local sub, arg = (rest or ""):match("^(%S*)%s*(.-)$")
    if sub == "" or sub == "mark" then
        markUnit("target")
    elseif sub == "killer" then
        markLastKiller()
    elseif sub == "remove" or sub == "del" or sub == "delete" then
        removeByArg(arg)
    elseif sub == "list" then
        printList()
    elseif sub == "log" then
        printLog(arg)
    elseif sub == "alert" then
        toggle("vendettaAlert", L.vendetta_alert_on, L.vendetta_alert_off)
    elseif sub == "sound" then
        toggle("vendettaSound", L.vendetta_sound_on, L.vendetta_sound_off)
    elseif sub == "emote" then
        local s = settings()
        if arg == "on" or arg == "off" then
            s.vendettaEmote = arg == "on"
            KB.print(s.vendettaEmote and L.vendetta_emote_on:format(s.vendettaEmoteToken or "ATTACKMYTARGET")
                or L.vendetta_emote_off)
        elseif arg ~= "" then
            -- A custom emote token, e.g. CHARGE, ROAR, FLEE (see the game's emote list).
            s.vendettaEmoteToken = arg:upper()
            s.vendettaEmote = true
            KB.print(L.vendetta_emote_set:format(s.vendettaEmoteToken))
            doEmote()
        else
            local word = s.vendettaEmote and L.share_word_on or L.share_word_off
            KB.print(L.vendetta_emote_status:format(word, s.vendettaEmoteToken or "ATTACKMYTARGET"))
        end
    elseif sub == "share" or sub == "watch" then
        local net = KB.VendettaNet
        local isShare = sub == "share"
        local current = isShare and net.IsSharing() or net.IsWatching()
        if arg == "on" or arg == "off" then
            local on = arg == "on"
            if isShare then net.SetSharing(on) else net.SetWatching(on) end
            if isShare then
                KB.print(on and L.vnet_share_on or L.vnet_share_off)
            else
                KB.print(on and L.vnet_watch_on or L.vnet_watch_off)
            end
        else
            local word = current and L.share_word_on or L.share_word_off
            KB.print((isShare and L.vnet_share_status or L.vnet_watch_status):format(word))
        end
    elseif sub == "test" then
        local me = { name = UnitName("player"), class = select(2, UnitClass("player")), kills = 1, deaths = 3 }
        if arg == "ally" then
            showAlert(me, "Someone", GetZoneText())
        else
            showAlert(me)
            doEmote()
        end
    else
        KB.print(L.vendetta_usage)
    end
end
