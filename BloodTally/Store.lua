local ADDON, KB = ...

local Store = {}
KB.Store = Store

local SCHEMA = 1
local MAX_RECORDS = 5000

local function defaults()
    return {
        schema = SCHEMA,
        seq = 0,
        characters = {},
        records = {},
        vendettas = {},      -- myGUID -> theirGUID -> vendetta entry (see Capture/Vendetta.lua)
        board = {},         -- guid -> latest stats received from a guild member
        boardGuild = nil,    -- guild the board belongs to (board is wiped if it changes)
        settings = { announce = false, debug = false, scale = 1, alpha = 1, theme = "blizzard", lang = "auto",
                     shareStats = true, shareNoticeShown = false,
                     vendettaAlert = true, vendettaSound = true, vendettaCooldown = 60,
                     vendettaShare = false, vendettaWatch = false,
                     vendettaEmote = true, vendettaEmoteToken = "ATTACKMYTARGET",
                     minimapHidden = false, minimapAngle = 200,
                     minimapIcon = "Interface\\Icons\\Ability_Gouge" },
    }
end

function Store.Init()
    BloodTallyDB = BloodTallyDB or defaults()
    local db = BloodTallyDB
    for k, v in pairs(defaults()) do
        if db[k] == nil then db[k] = v end
    end
    for k, v in pairs(defaults().settings) do
        if db.settings[k] == nil then db.settings[k] = v end
    end
    -- Records saved before `context` existed: classify them by zone name.
    -- Nothing is deleted; battleground records are just left out of stats.
    local BG_ZONES = {
        ["Warsong Gulch"] = true, ["Arathi Basin"] = true, ["Alterac Valley"] = true,
        ["Eye of the Storm"] = true,
    }
    for _, r in ipairs(db.records) do
        if not r.context then
            r.context = BG_ZONES[r.zone] and "battleground" or "world"
        end
    end
    -- The default theme became "blizzard": move existing installs over once
    -- (they were still on the old default). Later choices are left alone.
    if not db.settings.themeDefaultMigrated then
        db.settings.theme = "blizzard"
        db.settings.themeDefaultMigrated = true
    end
    -- Future schema migrations go here, keyed on db.schema.
    db.schema = SCHEMA
end

function KB.MeSnapshot()
    return {
        guid = UnitGUID("player"),
        name = UnitName("player"),
        level = UnitLevel("player"),
        guild = (GetGuildInfo("player")),
    }
end

function Store.RegisterCharacter()
    local guid = UnitGUID("player")
    if not guid then return end
    local c = BloodTallyDB.characters[guid] or {}
    c.name = UnitName("player")
    c.realm = GetRealmName()
    BloodTallyDB.characters[guid] = c
end

-- Kills and deaths from before the addon was installed ----------------------------
-- The client keeps account-side statistics we can start from on the first login:
--   381  World Honorable Kills (open world only; battlegrounds have their own)
--  1501  Total deaths from other players (battlegrounds included)
-- Deaths in each battleground are separate statistics (56 Warsong Gulch, 57 Alterac
-- Valley, 59 Arathi Basin), so they are subtracted to leave open-world deaths. That
-- is an estimate: a battleground death that was not caused by a player is also
-- subtracted, so the figure can be a little low, never inflated.
-- Whatever the addon already recorded is subtracted too, so nothing counts twice.
-- These have no detail and no guild, so they only show in the personal totals,
-- never in the leaderboard.

local WORLD_HK_STAT = 381
local PLAYER_DEATHS_STAT = 1501
local BG_DEATH_STATS = { 56, 57, 59 }

local function readStat(id)
    if not GetStatistic then return nil end
    local ok, v = pcall(GetStatistic, id)
    if not ok then return nil end
    v = KB.safe(v)
    if v == "--" then return 0 end   -- the client shows "--" for an empty statistic
    return tonumber(v)
end

local function recordedWorld(guid, kind)
    local n = 0
    for _, r in ipairs(BloodTallyDB.records) do
        if r.type == kind and r.context == "world" and r.me and r.me.guid == guid then n = n + 1 end
    end
    return n
end

local function myChar()
    return BloodTallyDB.characters[UnitGUID("player")]
end

-- Kills / deaths before the addon, for this character (0 until the seed is taken).
function Store.SeedKills()
    local c = myChar()
    return c and c.seedKills or 0
end

function Store.SeedDeaths()
    local c = myChar()
    return c and c.seedDeaths or 0
end

-- Takes each seed once per character. Statistics load a few seconds after login,
-- so a 0 is only trusted on the second try.
function Store.TakeSeed(attempt)
    local guid = UnitGUID("player")
    local c = guid and BloodTallyDB.characters[guid]
    if not c then return end
    attempt = attempt or 1
    local retry = false
    local changed = false

    if c.seedKills == nil then
        local hk = readStat(WORLD_HK_STAT)
        if (not hk or hk == 0) and attempt < 2 then
            retry = true
        else
            c.seedKills = math.max(0, (hk or 0) - recordedWorld(guid, "kill"))
            changed = true
        end
    end

    if c.seedDeaths == nil then
        local total = readStat(PLAYER_DEATHS_STAT)
        if (not total or total == 0) and attempt < 2 then
            retry = true
        else
            local bg = 0
            for _, id in ipairs(BG_DEATH_STATS) do bg = bg + (readStat(id) or 0) end
            c.seedDeaths = math.max(0, (total or 0) - bg - recordedWorld(guid, "death"))
            changed = true
        end
    end

    if changed then KB.Fire("SEED_TAKEN") end
    if retry then C_Timer.After(15, function() Store.TakeSeed(2) end) end
end

-- Increases this character's stats revision (peers keep the highest one).
function Store.BumpRev()
    local guid = UnitGUID("player")
    local c = guid and BloodTallyDB.characters[guid]
    if not c then return 0 end
    c.rev = (c.rev or 0) + 1
    return c.rev
end

-- Random id of this installation's data for this character. Peers use it to tell
-- "same data, older message" apart from "new install / other PC, revision restarted".
function Store.GetInstance()
    local guid = UnitGUID("player")
    local c = guid and BloodTallyDB.characters[guid]
    if not c then return "" end
    if not c.inst then
        c.inst = string.format("%x%x", time() % 0xFFFFFF, math.random(0, 0xFFFFFF))
    end
    return c.inst
end

function Store.GetRev()
    local guid = UnitGUID("player")
    local c = guid and BloodTallyDB.characters[guid]
    return c and c.rev or 0
end

local function describe(rec)
    local o = rec.other or {}
    local guild = o.guild and ("<" .. o.guild .. ">") or "<?>"
    local L = KB.L
    local word = rec.type
    if rec.type == "kill" then word = rec.group and L.type_kill_group or L.type_kill
    elseif rec.type == "death" then word = L.type_death
    elseif rec.type == "duel" then word = (rec.result == "win") and L.type_duel_win or L.type_duel_loss end
    return ("%s %s %s (%s%s)"):format(word, o.name or "?", guild,
        o.class and KB.ClassName(o.class) or "?", o.level and (" " .. o.level) or "")
end
Store.Describe = describe

function Store.AddRecord(rec)
    local db = BloodTallyDB
    rec.ts = rec.ts or time()
    rec.me = rec.me or KB.MeSnapshot()
    rec.zone = rec.zone or GetZoneText()
    rec.subzone = rec.subzone or GetSubZoneText()
    rec.context = rec.context or KB.GetContext()
    -- Where it happened (since 0.14.0), for the route on the fight card. For a kill
    -- this is where you stood, not the victim: the game hides enemy positions.
    if rec.pos == nil and (rec.type == "kill" or rec.type == "death") then
        rec.pos = KB.PlayerSpot()
        if db.settings.debug then
            local p = rec.pos
            KB.print(p and ("position: map %s  %.2f, %.2f"):format(tostring(p.map), (p.x or 0) * 100, (p.y or 0) * 100)
                or "position: not available")
        end
    end
    db.seq = db.seq + 1
    rec.id = ("%s:%d:%d"):format(rec.me.guid or "?", rec.ts, db.seq)

    local records = db.records
    records[#records + 1] = rec

    local excess = #records - MAX_RECORDS
    if excess > 100 then
        local trimmed = {}
        for i = excess + 1, #records do trimmed[#trimmed + 1] = records[i] end
        db.records = trimmed
    end

    KB.Fire("RECORD_ADDED", rec)

    if db.settings.announce then
        KB.print(describe(rec))
    end
    return rec
end

-- Name of the guild the player is in right now (nil when guildless).
function KB.CurrentGuild()
    return (GetGuildInfo("player"))
end

-- Totals for the current character, computed from the records.
-- guild == nil: every open-world record ("My records", whatever guild the
-- character was in). guild == "Name": only records made while in that guild
-- (what the leaderboard counts), including streaks and weekly numbers.
function Store.Totals(guild)
    local guid = UnitGUID("player")
    local t = { kills = 0, deaths = 0, duelWins = 0, duelLosses = 0, streak = 0, bestStreak = 0,
                weekKills = 0, weekDeaths = 0 }
    local thisWeek = KB.WeekKey()
    for _, r in ipairs(BloodTallyDB.records) do
        if r.me and r.me.guid == guid and r.context == "world"
            and (guild == nil or r.me.guild == guild) then
            local inWeek = KB.WeekKey(r.ts) == thisWeek
            if r.type == "kill" then
                t.kills = t.kills + 1
                if inWeek then t.weekKills = t.weekKills + 1 end
                t.streak = t.streak + 1
                if t.streak > t.bestStreak then t.bestStreak = t.streak end
            elseif r.type == "death" then
                t.deaths = t.deaths + 1
                if inWeek then t.weekDeaths = t.weekDeaths + 1 end
                t.streak = 0
            elseif r.type == "duel" then
                if r.result == "win" then t.duelWins = t.duelWins + 1
                else t.duelLosses = t.duelLosses + 1 end
            end
        end
    end
    -- Personal totals also include the kills and deaths from before the install.
    if guild == nil then
        t.kills = t.kills + Store.SeedKills()
        t.deaths = t.deaths + Store.SeedDeaths()
    end
    return t
end

-- Newest-first list of this character's open-world records.
-- typeFilter: "all" | "kill" | "death" | "duel". text: lowercase substring
-- matched against player name, guild and zone ("" matches everything).
function Store.Query(typeFilter, text)
    local guid = UnitGUID("player")
    local out = {}
    local function consider(r)
        if r.me and r.me.guid == guid and r.context == "world"
            and (typeFilter == "all" or r.type == typeFilter) then
            local match = true
            if text and text ~= "" then
                local o = r.other or {}
                local hay = ((o.name or "") .. " " .. (o.guild or "") .. " " .. (r.zone or "")
                    .. " " .. (r.me.guild or "")):lower()
                match = hay:find(text, 1, true) ~= nil
            end
            if match then out[#out + 1] = r end
        end
    end
    local records = BloodTallyDB.records
    for i = #records, 1, -1 do consider(records[i]) end
    return out
end

-- Newest-first list of this character's records, up to n.
function Store.Recent(n)
    local guid = UnitGUID("player")
    local out = {}
    local records = BloodTallyDB.records
    for i = #records, 1, -1 do
        local r = records[i]
        if r.me and r.me.guid == guid and r.context == "world" then
            out[#out + 1] = r
            if #out >= n then break end
        end
    end
    return out
end
