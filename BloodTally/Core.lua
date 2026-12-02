local ADDON, KB = ...
local L = KB.L

KB.On("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    KB.Store.Init()
    KB.ApplyLanguage()
end)

KB.On("PLAYER_LOGIN", function()
    KB.Store.RegisterCharacter()
    -- Statistics load a few seconds after login.
    C_Timer.After(6, function() KB.Store.TakeSeed(1) end)
    local s = BloodTallyDB.settings
    local version = KB.Version()

    -- Welcome window, only on a new install (it also explains what is shared:
    -- privacy). welcomeVersion was set by 0.12.x builds that re-showed it.
    local firstRun = not (s.welcomeShown or s.welcomeVersion)

    -- Chat line: "updated to vX" the first login after an update, else "loaded".
    -- Installs older than lastVersion have none: they count as updated, coming
    -- from the previous changelog version. newsSince marks what is NEW in /btally news.
    if not firstRun and s.lastVersion ~= version then
        s.newsSince = s.lastVersion or KB.PreviousVersion(version)
        KB.print(L.msg_updated:format(version))
    else
        KB.print(L.msg_loaded)
    end
    s.lastVersion = version

    if firstRun then
        -- It waits for the loading screen to finish and for combat to end.
        local function tryWelcome()
            if InCombatLockdown() then
                C_Timer.After(10, tryWelcome)
                return
            end
            s.welcomeShown = true
            s.shareNoticeShown = true
            KB.Intro.Show("welcome")
        end
        C_Timer.After(8, tryWelcome)
    end
end)

-- Slash commands ---------------------------------------------------------------

local function typeWord(rec)
    if rec.type == "kill" then return rec.group and L.type_kill_group or L.type_kill end
    if rec.type == "death" then return L.type_death end
    if rec.type == "duel" then
        return rec.result == "win" and L.type_duel_win or L.type_duel_loss
    end
    return tostring(rec.type)
end

local function formatRecord(rec)
    local o = rec.other or {}
    return ("%s  %-10s %s <%s> %s%s  %s"):format(
        date("%d/%m %H:%M", rec.ts), typeWord(rec), o.name or "?", o.guild or "?",
        o.class and KB.ClassName(o.class) or "?", o.level and (" " .. o.level) or "", rec.zone or "")
end

local function printStats()
    local t = KB.Store.Totals()
    local kd = ("%.2f"):format(t.deaths > 0 and t.kills / t.deaths or t.kills)
    KB.print(L.stats_line:format(
        t.kills, t.deaths, kd, t.streak, t.bestStreak, t.duelWins, t.duelLosses))
end

local function printList(n)
    local list = KB.Store.Recent(n)
    if #list == 0 then KB.print(L.no_records) return end
    for _, rec in ipairs(list) do print(formatRecord(rec)) end
end

local function printHelp()
    KB.print(L.help_title)
    local function line(cmd, text) print(("  %-34s %s"):format(cmd, text)) end
    line("/btally", L.help_open)
    line("/btally help", L.help_help)
    line("/btally welcome", L.help_welcome)
    line("/btally news", L.help_news)
    line("/btally options", L.help_options)
    line("/btally stats", L.help_stats)
    line("/btally list [n]", L.help_list)
    line("/btally announce", L.help_announce)
    line("/btally vendetta [...]", L.help_vendetta)
    line("/btally sync", L.help_sync)
    line("/btally share [on|off]", L.help_share)
    line("/btally board [week]", L.help_board)
    line("/btally theme [name]", L.help_theme)
    line("/btally minimap", L.help_minimap)
    line("/btally icons", L.help_icons)
    line("/btally lang [en|es|pt|auto]", L.help_lang)
    line("/btally scale <n>", L.help_scale)
    line("/btally opacity <n>", L.help_opacity)
    line("/btally fight", L.help_fight)
    line("/btally fights", L.help_fights)
    line("/btally debug", L.help_debug)
    line("/btally reset", L.help_reset)
end

SLASH_BLOODTALLY1 = "/btally"
SLASH_BLOODTALLY2 = "/bloodtally"
SlashCmdList.BLOODTALLY = function(input)
    local cmd, rest = (input or ""):lower():match("^(%S*)%s*(.-)$")
    if cmd == "" or cmd == "show" or cmd == "toggle" then
        KB.Window.Toggle()
    elseif cmd == "welcome" then
        KB.Intro.Show("welcome")
    elseif cmd == "fights" then
        KB.Window.OpenFights()
    elseif cmd == "fight" then
        if rest == "test" then KB.FightCard.ShowTest() else KB.FightCard.ShowLatest() end
    elseif cmd == "news" then
        KB.Intro.Show("news")
    elseif cmd == "options" or cmd == "config" then
        KB.Options.Open()
    elseif cmd == "help" then
        printHelp()
    elseif cmd == "stats" then
        printStats()
    elseif cmd == "list" then
        printList(tonumber(rest) or 10)
    elseif cmd == "announce" then
        local s = BloodTallyDB.settings
        s.announce = not s.announce
        KB.print(s.announce and L.announce_on or L.announce_off)
    elseif cmd == "vendetta" then
        KB.Vendetta.Command(rest)
    elseif cmd == "sync" then
        KB.Sync.SyncNow()
    elseif cmd == "minimap" then
        local hide = not BloodTallyDB.settings.minimapHidden
        KB.SetMinimapHidden(hide)
        KB.print(hide and L.minimap_hidden or L.minimap_shown)
    elseif cmd == "icons" then
        KB.ShowIconPicker()
    elseif cmd == "share" then
        if rest == "on" or rest == "off" then
            KB.Sync.SetSharing(rest == "on")
            KB.print(rest == "on" and L.share_set_on or L.share_set_off)
        else
            local word = KB.Sync.IsSharing() and L.share_word_on or L.share_word_off
            KB.print(L.share_status:format(word))
        end
    elseif cmd == "board" then
        if not IsInGuild() then KB.print(L.board_not_in_guild) return end
        local list = KB.Sync.GetBoard(rest == "week" and "week" or "all")
        table.sort(list, function(a, b)
            if a.kills ~= b.kills then return a.kills > b.kills end
            return a.name < b.name
        end)
        for i, e in ipairs(list) do
            print(L.board_line:format(i, e.name, e.isMe and (" " .. L.you) or "", e.kills, e.deaths))
        end
    elseif cmd == "theme" then
        if rest == "" or rest == "list" then
            local names = {}
            for _, id in ipairs(KB.Themes.order) do
                local isCurrent = id == (BloodTallyDB.settings.theme or KB.Themes.defaultId)
                names[#names + 1] = id .. (isCurrent and (" " .. L.current_tag) or "")
            end
            KB.print(L.theme_list:format(table.concat(names, ", ")))
        elseif KB.Window.SetTheme(rest) then
            KB.print(L.theme_set:format(rest))
        else
            KB.print(L.theme_unknown:format(rest))
        end
    elseif cmd == "lang" then
        local s = BloodTallyDB.settings
        if rest == "" then
            KB.print(L.lang_current:format(KB.languageNames[KB.GetLanguage()], s.lang or "auto"))
        elseif rest == "auto" or KB.locales[rest] then
            s.lang = rest
            KB.ApplyLanguage()
            KB.Window.Rebuild()
            KB.print(L.lang_set:format(KB.languageNames[KB.GetLanguage()]))
        else
            KB.print(L.lang_unknown)
        end
    elseif cmd == "scale" or cmd == "opacity" then
        local v = tonumber(rest)
        local s = BloodTallyDB.settings
        if cmd == "scale" then
            if not v then KB.print(L.scale_usage:format(s.scale)) return end
            s.scale = math.max(0.6, math.min(1.4, v))
            KB.Window.ApplySettings()
            KB.print(L.scale_set:format(s.scale))
        else
            if not v then KB.print(L.opacity_usage:format(s.alpha)) return end
            s.alpha = math.max(0.4, math.min(1, v))
            KB.Window.ApplySettings()
            KB.print(L.opacity_set:format(s.alpha))
        end
    elseif cmd == "debug" then
        local s = BloodTallyDB.settings
        s.debug = not s.debug
        if s.debug then BloodTallyDB.debug = {} end
        KB.print("debug counters " .. (s.debug and "on (counters reset)" or "off"))
    elseif cmd == "reset" then
        if rest == "confirm" then
            BloodTallyDB.records = {}
            -- A reset starts from zero: don't let the pre-install seed come back.
            for _, c in pairs(BloodTallyDB.characters) do c.seedKills = 0; c.seedDeaths = 0 end
            KB.Fire("RECORDS_RESET")
            KB.print(L.reset_done)
        else
            KB.print(L.reset_confirm)
        end
    else
        printHelp()
    end
end
