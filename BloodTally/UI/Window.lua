local ADDON, KB = ...
local L = KB.L

-- Main window: summary cards, then one view per tab (My Records, Fights, Vendettas,
-- Leaderboard, Settings).
-- All visible text comes from KB.L (see Locale/). Column and filter labels are
-- stored as keys and resolved when drawn, so a language change just rebuilds.

local Window = {}
KB.Window = Window

local WIDTH, HEIGHT = 760, 540
local ROWS, ROW_H = 11, 24
local REC_ROWS = 10         -- My records: one row less, so the detail card has room
local LIST_TOP = -160
local DETAIL_LEFT_W = 440    -- width of the left column of the record detail
local FLAT = "Interface\\Buttons\\WHITE8X8"
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

-- Colors of the active theme (copied in by applyTheme) and the theme itself.
local C = {}
local T

local COLS = {
    { key = "date",  label = "col_when",   w = 84 },
    { key = "type",  label = "col_type",   w = 66 },
    { key = "name",  label = "col_player", w = 190 },
    { key = "guild", label = "col_guild",  w = 134 },
    { key = "level", label = "col_lvl",    w = 40 },
    { key = "me",    label = "col_me",     w = 36 },
    { key = "zone",  label = "col_zone",   w = 150 },
}

local FILTERS = {
    { key = "all",   label = "filter_all" },
    { key = "kill",  label = "filter_kills" },
    { key = "death", label = "filter_deaths" },
    { key = "duel",  label = "filter_duels" },
}

local frame, rows, headerButtons, filterButtons, cards
local detailTitle, detailBody, detailSide, groupHeader, groupChips, countText, emptyText, slider, searchEdit
local suppressSlider = false
local content, viewRecords, viewBoard, viewSettings, viewVendettas, tabButtons
local vRows, vHeaders, vFilterButtons, vCount, vEmpty, vDetailTitle, vDetailBody, vToggle
local settingsRefreshers = {}   -- functions that sync the Settings widgets with the saved settings
local resetArmed = false        -- "Delete all records" waits for a second click
local boardRows, boardHeaders, periodButtons, boardCount, boardEmpty, boardNote, shareButton
local viewFights
local fv = {}                   -- widgets of the Fights view
local state = {
    tab = "records",
    filter = "all", text = "", offset = 0, selected = nil, list = {},
    sortKey = "date", sortDesc = true,
    period = "all", bOffset = 0, bSortKey = "kills", bSortDesc = true,
    vFilter = "active", vOffset = 0, vSel = nil,
    fFilter = "all", fOffset = 0, fSortKey = "date", fSortDesc = true,
}

-- Small drawing helpers -------------------------------------------------------

local function hex(c)
    return ("ff%02x%02x%02x"):format(c[1] * 255, c[2] * 255, c[3] * 255)
end

local function paint(tex, c, a)
    tex:SetColorTexture(c[1], c[2], c[3], a or 1)
end

local function newFS(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, size, "")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetTextColor(color[1], color[2], color[3])
    return fs
end

-- Widget factories come from the active theme (UI/Themes.lua).
local function newPanel(parent) return T.panel(parent) end
local function newButton(parent, label, w, h) return T.button(parent, label, w, h) end

local function applyTheme()
    local id = BloodTallyDB and BloodTallyDB.settings.theme
    T = KB.Themes.Get(id)
    wipe(C)
    for k, v in pairs(T.colors) do C[k] = v end
end

-- Formatting ----------------------------------------------------------------------

local function colored(text, c)
    return "|c" .. hex(c) .. text .. "|r"
end

local function classColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return { c.r, c.g, c.b } end
    return C.text
end

local function typeText(rec)
    if rec.type == "kill" then return colored(rec.group and L.type_kill_group or L.type_kill, C.kill) end
    if rec.type == "death" then return colored(L.type_death, C.death) end
    if rec.type == "duel" then
        if rec.result == "win" then return colored(L.type_duel_win, C.gold) end
        return colored(L.type_duel_loss, C.muted)
    end
    return tostring(rec.type)
end

local function typeColor(rec)
    if rec.type == "kill" then return C.kill end
    if rec.type == "death" then return C.death end
    if rec.result == "win" then return C.gold end
    return C.muted
end

local function ago(ts)
    local d = time() - ts
    if d < 60 then return L.ago_now end
    if d < 3600 then return L.ago_min:format(d / 60) end
    if d < 86400 then return L.ago_hour:format(d / 3600) end
    if d < 7 * 86400 then return L.ago_day:format(d / 86400) end
    return date("%d/%m", ts)
end

local function placeOf(rec)
    local place = rec.zone or "?"
    if rec.subzone and rec.subzone ~= "" then place = place .. " / " .. rec.subzone end
    return place
end

-- Sorting ---------------------------------------------------------------------------

local function sortValue(rec, key)
    local o = rec.other or {}
    if key == "date" then return rec.ts or 0 end
    if key == "type" then return (rec.type or "") .. (rec.result or "") end
    if key == "name" then return (o.name or ""):lower() end
    if key == "guild" then return (o.guild or ""):lower() end
    if key == "level" then return o.level or 0 end
    if key == "me" then return rec.me and rec.me.level or 0 end
    if key == "zone" then return (rec.zone or ""):lower() end
    return 0
end

local function sortList(list)
    local key, desc = state.sortKey, state.sortDesc
    table.sort(list, function(a, b)
        local va, vb = sortValue(a, key), sortValue(b, key)
        if va == vb then return (a.ts or 0) > (b.ts or 0) end
        if desc then return va > vb end
        return va < vb
    end)
end

-- Refresh ---------------------------------------------------------------------------

local function updateCards()
    local t = KB.Store.Totals()
    local kd = ("%.2f"):format(t.deaths > 0 and t.kills / t.deaths or t.kills)
    cards.kills.value:SetText(t.kills)
    cards.kills.sub:SetText(L.card_scope)
    cards.deaths.value:SetText(t.deaths)
    cards.deaths.sub:SetText(L.card_scope)
    cards.kd.value:SetText(kd)
    cards.kd.sub:SetText(L.card_duels:format(t.duelWins, t.duelLosses))
    cards.streak.value:SetText(t.streak)
    cards.streak.sub:SetText(L.card_best:format(t.bestStreak))
end

local function updateHeader()
    for _, h in ipairs(headerButtons) do
        local arrow = ""
        if h.key == state.sortKey then arrow = state.sortDesc and "  v" or "  ^" end
        h.text:SetText(L[h.label] .. arrow)
        local c = (h.key == state.sortKey) and C.text or C.muted
        h.text:SetTextColor(c[1], c[2], c[3])
    end
end

-- Party members: round class icon -------------------------------------------------------

local CLASSES_TEX = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"

local function setClassIcon(tex, class)
    local coords = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    tex:SetTexture(CLASSES_TEX)
    if coords then tex:SetTexCoord(unpack(coords)) else tex:SetTexCoord(0, 1, 0, 1) end
end

-- Fills the right column of the detail card for a group kill: a gold header (its
-- tooltip explains shared kills) and one chip per party member.
local function updateGroup(rec)
    groupHeader:Hide()
    for _, chip in ipairs(groupChips) do chip:Hide() end
    if not (rec and rec.type == "kill" and rec.group) then return end

    local g = rec.group
    if g.near then           -- recorded since 0.13.2: count the members near you
        groupHeader.text:SetText((g.raid and L.info_group_raid_near or L.info_group_near)
            :format(g.near + (g.raid and 0 or (g.unknown or 0))))
    else
        local fmt = g.raid and L.info_group_raid or L.info_group_party
        groupHeader.text:SetText(fmt:format(g.size or 0))
    end
    groupHeader:SetWidth(groupHeader.text:GetStringWidth() + 4)
    groupHeader:Show()

    local members = g.members or {}
    if #members == 0 then
        detailSide:SetText(L.info_group_note)   -- raid, or no members recorded
        return
    end
    for i, chip in ipairs(groupChips) do
        local m = members[i]
        if m then
            setClassIcon(chip.face, m.class)
            local c = classColor(m.class)
            chip.name:SetTextColor(c[1], c[2], c[3])
            chip.name:SetText(m.name or L.unknown)
            local sub = {}
            if m.level then sub[#sub + 1] = L.lvl_short:format(m.level) end
            if m.class then sub[#sub + 1] = KB.ClassName(m.class) end
            chip.sub:SetText(table.concat(sub, " "))
            chip.target:SetShown(m.target == true)
            chip.member = m
            chip.measured = g.near ~= nil
            chip:Show()
        end
    end
end

local function updateDetail()
    local rec = state.selected
    detailSide:SetText("")
    updateGroup(rec)
    local link = detailBody.fightLink
    link.rec = rec
    link.fight = rec and KB.Fights.For(rec) or nil
    link.removed = rec and rec.noFight or nil      -- taken out of its fight by hand
    local shown = link.fight ~= nil or link.removed ~= nil
    link:SetShown(shown)
    -- The link takes the last line of the card.
    if detailBody.SetMaxLines then detailBody:SetMaxLines(shown and 4 or 5) end
    if link.fight then
        local fight = link.fight
        link.text:SetText(L.fight_part:format(fight.kills, fight.deaths, KB.Fights.Names(fight, 2)) .. "  >")
    elseif link.removed then
        link.text:SetText(L.fight_removed .. "  >")
    end
    if shown then link:SetWidth(link.text:GetStringWidth() + 20) end
    if not rec then
        detailTitle:SetText(colored(L.detail_none, C.muted))
        detailBody:SetText(L.detail_hint)
        return
    end
    local o = rec.other or {}
    local guild = o.guild and (" " .. colored("<" .. o.guild .. ">", C.muted))
        or (o.guildKnown == false and (" " .. colored(L.guild_unknown, C.muted)) or "")
    detailTitle:SetText(typeText(rec) .. "  " .. colored(o.name or L.unknown, classColor(o.class)) .. guild)

    -- Numeric date: weekday names would come out in English whatever the language.
    local lines = { date("%d/%m/%Y %H:%M", rec.ts) .. "  -  " .. placeOf(rec) }
    local info = {}
    if o.class then info[#info + 1] = KB.ClassName(o.class) end
    local myLevel = rec.me and rec.me.level
    if o.level and myLevel then
        local diff = o.level - myLevel
        local text = L.info_level_vs:format(o.level, myLevel, diff > 0 and ("+" .. diff) or tostring(diff))
        info[#info + 1] = diff > 0 and colored(text, C.gold) or text
    elseif o.level then
        info[#info + 1] = L.info_level:format(o.level)
    end
    if rec.honor then info[#info + 1] = L.info_honor:format(rec.honor) end
    if rec.spell then info[#info + 1] = L.info_blow:format(rec.spell) end
    if rec.confidence == "none" then info[#info + 1] = L.info_unidentified end
    if #info > 0 then lines[#lines + 1] = table.concat(info, "  |  ") end
    -- The guild you were in when it happened (the leaderboard only counts that one).
    local myGuild = rec.me and rec.me.guild
    lines[#lines + 1] = myGuild and L.info_myguild:format(myGuild) or L.info_noguild
    if rec.assists and #rec.assists > 0 then
        -- At most four names, so the line fits; the rest as "+N".
        local names = {}
        for i, a in ipairs(rec.assists) do
            if i > 4 then names[#names + 1] = "+" .. (#rec.assists - 4) break end
            names[#names + 1] = a.name or "?"
        end
        lines[#lines + 1] = L.info_assists:format(table.concat(names, ", "))
    end
    detailBody:SetText(table.concat(lines, "\n"))
end

local function fillRow(row, rec)
    local o = rec.other or {}
    row.rec = rec
    paint(row.bar, typeColor(rec), 1)
    row.cols.date:SetText(ago(rec.ts))
    row.cols.type:SetText(typeText(rec))

    if o.name then
        local c = classColor(o.class)
        row.cols.name:SetTextColor(c[1], c[2], c[3])
        row.cols.name:SetText(o.name)
    else
        row.cols.name:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
        row.cols.name:SetText(L.unknown)
    end

    local coords = o.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[o.class]
    if coords then
        row.icon:SetTexCoord(unpack(coords))
        row.icon:Show()
    else
        row.icon:Hide()
    end

    row.cols.guild:SetText(o.guild or "-")
    row.cols.level:SetText(o.level and tostring(o.level) or "-")
    row.cols.me:SetText(rec.me and rec.me.level and tostring(rec.me.level) or "-")
    row.cols.zone:SetText(rec.zone or "-")

    -- "+V" mark button: only on deaths by an identified player who is not already
    -- an active vendetta (a removed one shows it again, to reactivate).
    local v = rec.type == "death" and o.guid and KB.Vendetta.Get(o.guid)
    row.vbtn:SetShown(rec.type == "death" and o.guid ~= nil and not (v and v.active))
    row.vbtn.reactivate = v ~= nil

    row.sel:SetShown(rec == state.selected)
    row:Show()
end

local function refreshRecords()
    if not frame then return end
    local list = KB.Store.Query(state.filter, state.text)
    sortList(list)
    state.list = list

    local maxOffset = math.max(0, #list - REC_ROWS)
    state.offset = math.max(0, math.min(state.offset, maxOffset))

    for i = 1, REC_ROWS do
        local rec = list[state.offset + i]
        if rec then
            fillRow(rows[i], rec)
        else
            rows[i].rec = nil
            rows[i]:Hide()
        end
    end

    suppressSlider = true
    slider:SetMinMaxValues(0, maxOffset)
    slider:SetValue(state.offset)
    suppressSlider = false
    slider:SetShown(maxOffset > 0)

    emptyText:SetShown(#list == 0)
    if #list == 0 then
        countText:SetText("")
    else
        countText:SetText(L.count_range:format(
            state.offset + 1, math.min(state.offset + REC_ROWS, #list), #list))
    end

    for _, fb in ipairs(filterButtons) do fb.button:SetActive(fb.key == state.filter) end
    updateHeader()
    updateDetail()
end

-- Leaderboard view ---------------------------------------------------------------

local BCOLS = {
    { key = "rank",    label = "bcol_rank",    w = 40 },
    { key = "name",    label = "bcol_player",  w = 210 },
    { key = "kills",   label = "bcol_kills",   w = 80 },
    { key = "deaths",  label = "bcol_deaths",  w = 80 },
    { key = "kd",      label = "bcol_kd",      w = 80 },
    { key = "best",    label = "bcol_best",    w = 90 },
    { key = "updated", label = "bcol_updated", w = 110 },
}
local function medalColor(rank)
    if rank == 1 then return C.gold end
    if rank == 2 then return { 0.75, 0.78, 0.82 } end
    if rank == 3 then return { 0.80, 0.50, 0.20 } end
end
local STALE_AFTER = 7 * 86400

local function boardSortValue(e, key)
    if key == "name" then return (e.name or ""):lower() end
    if key == "best" then return e.best or -1 end
    return e[key] or 0
end

local function refreshBoard()
    -- The leaderboard only exists inside a guild; without one show just the notice.
    local list = IsInGuild() and KB.Sync.GetBoard(state.period) or {}

    -- Rank is always by kills (ties broken by K/D), whatever column is sorted.
    table.sort(list, function(a, b)
        if a.kills ~= b.kills then return a.kills > b.kills end
        if a.kd ~= b.kd then return a.kd > b.kd end
        return (a.name or "") < (b.name or "")
    end)
    for i, e in ipairs(list) do e.rank = i end

    local key, desc = state.bSortKey, state.bSortDesc
    if key ~= "kills" or not desc then
        table.sort(list, function(a, b)
            local va, vb = boardSortValue(a, key), boardSortValue(b, key)
            if va == vb then return a.rank < b.rank end
            if desc then return va > vb end
            return va < vb
        end)
    end

    local maxOffset = math.max(0, #list - ROWS)
    state.bOffset = math.max(0, math.min(state.bOffset, maxOffset))

    for i = 1, ROWS do
        local e = list[state.bOffset + i]
        local row = boardRows[i]
        if e then
            local medal = medalColor(e.rank)
            paint(row.bar, medal or C.border, 1)
            row.cols.rank:SetText(e.rank)
            local rc = medal or C.muted
            row.cols.rank:SetTextColor(rc[1], rc[2], rc[3])
            row.cols.name:SetText(e.isMe and (e.name .. "  " .. colored(L.you, C.muted)) or e.name)
            row.cols.kills:SetText(colored(tostring(e.kills), C.kill))
            row.cols.deaths:SetText(colored(tostring(e.deaths), C.death))
            row.cols.kd:SetText(("%.2f"):format(e.deaths > 0 and e.kd or e.kills))
            row.cols.best:SetText(e.best and tostring(e.best) or "-")
            row.cols.updated:SetText(e.isMe and L.now or ago(e.updated or 0))
            row.sel:SetShown(e.isMe)
            row:SetAlpha((not e.isMe and (time() - (e.updated or 0)) > STALE_AFTER) and 0.55 or 1)
            row:Show()
        else
            row:Hide()
        end
    end

    local inGuild = IsInGuild()
    boardEmpty:SetShown(not inGuild)
    local countLabel = (#list == 1) and L.board_count_one or L.board_count_many:format(#list)
    local guildName = inGuild and KB.CurrentGuild()
    boardCount:SetText(inGuild and ((guildName and (guildName .. ": ") or "") .. countLabel
        .. "  (" .. L.wheel_hint .. ")") or "")
    local sharing = KB.Sync.IsSharing()
    local note = L.board_note
    if not sharing then
        note = L.board_not_sharing
    elseif #list <= 1 and inGuild then
        note = L.board_waiting
    end
    boardNote:SetText(note)
    shareButton.text:SetText(sharing and L.share_on or L.share_off)
    shareButton:SetActive(sharing)

    for _, pb in ipairs(periodButtons) do pb.button:SetActive(pb.key == state.period) end
    for _, h in ipairs(boardHeaders) do
        local arrow = ""
        if h.key == state.bSortKey then arrow = state.bSortDesc and "  v" or "  ^" end
        h.text:SetText(L[h.label] .. arrow)
        local c = (h.key == state.bSortKey) and C.text or C.muted
        h.text:SetTextColor(c[1], c[2], c[3])
    end
end

-- Fights view -----------------------------------------------------------------------
-- One row per fight (see Fights.lua), newest first; a click opens its card.

local FCOLS = {
    { key = "date",   label = "col_when",    w = 78 },
    { key = "result", label = "fcol_result", w = 76 },
    { key = "score",  label = "fcol_score",  w = 52 },
    { key = "rivals", label = "fcol_rivals", w = 170 },
    { key = "zone",   label = "col_zone",    w = 126 },
    { key = "length", label = "fcol_length", w = 58 },
    { key = "tags",   label = "fcol_tags",   w = 164 },
}
local FFILTERS = {
    { key = "all",  label = "filter_all" },
    { key = "win",  label = "ffilter_won" },
    { key = "loss", label = "ffilter_lost" },
    { key = "draw", label = "ffilter_draw" },
}

local function fightColor(f)
    if f.domination then return C.gold end
    if f.result == "win" then return C.kill end
    if f.result == "loss" then return C.death end
    return C.muted
end

local function fightScore(f)
    return colored(tostring(f.kills), C.kill) .. colored(" - ", C.muted) .. colored(tostring(f.deaths), C.death)
end

-- The first `n` rivals in their class colours, then "+N".
local function fightRivals(f, n)
    local names = {}
    for i, opp in ipairs(f.opponents) do
        if i > n then names[#names + 1] = colored("+" .. (#f.opponents - n), C.muted) break end
        names[#names + 1] = colored(opp.name or L.unknown, classColor(opp.class))
    end
    return table.concat(names, ", ")
end

local function fightTags(f)
    local tags = {}
    for i, tag in ipairs(f.tags) do tags[i] = KB.Fights.TagText(tag) end
    return table.concat(tags, ", ")
end

local function fightSortValue(f, key)
    if key == "result" then return f.kills - f.deaths end
    if key == "score" then return f.kills end
    if key == "rivals" then return ((f.opponents[1] and f.opponents[1].name) or ""):lower() end
    if key == "zone" then return (f.zone or ""):lower() end
    if key == "length" then return f.finish - f.start end
    if key == "tags" then return #f.tags end
    return f.finish
end

local function fightTooltip(row)
    local f = row.fight
    if not f then return end
    local c = fightColor(f)
    GameTooltip:SetOwner(row, "ANCHOR_CURSOR")
    GameTooltip:AddDoubleLine(KB.Fights.Title(f), f.kills .. " - " .. f.deaths, c[1], c[2], c[3], c[1], c[2], c[3])
    GameTooltip:AddLine(f.zone or "?", 1, 1, 1)
    GameTooltip:AddLine(date("%d/%m/%Y  %H:%M", f.start) .. " - " .. date("%H:%M", f.finish)
        .. "  (" .. L.fight_minutes:format(KB.Fights.Minutes(f)) .. ")", 0.7, 0.7, 0.7)
    GameTooltip:AddLine(" ")
    for i, opp in ipairs(f.opponents) do
        if i > 8 then
            GameTooltip:AddLine(L.fight_more:format(#f.opponents - 8), 0.7, 0.7, 0.7)
            break
        end
        local oc = classColor(opp.class)
        -- opp.kills: times you killed them; opp.deaths: times they killed you.
        GameTooltip:AddDoubleLine(opp.name or L.unknown, opp.kills .. " - " .. opp.deaths,
            oc[1], oc[2], oc[3], 1, 1, 1)
    end
    if #f.tags > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(fightTags(f), 1, 0.82, 0)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L.fights_click, 0.5, 0.8, 0.5)
    GameTooltip:Show()
end

local function refreshFights()
    local every = KB.Fights.All()
    local won, lost, drawn = 0, 0, 0
    local list = {}
    for _, f in ipairs(every) do
        if f.result == "win" then won = won + 1
        elseif f.result == "loss" then lost = lost + 1
        else drawn = drawn + 1 end
        if state.fFilter == "all" or f.result == state.fFilter then list[#list + 1] = f end
    end

    -- Fights.All is already newest first.
    local key, desc = state.fSortKey, state.fSortDesc
    if key ~= "date" or not desc then
        table.sort(list, function(a, b)
            local va, vb = fightSortValue(a, key), fightSortValue(b, key)
            if va == vb then return a.finish > b.finish end
            if desc then return va > vb end
            return va < vb
        end)
    end

    local maxOffset = math.max(0, #list - ROWS)
    state.fOffset = math.max(0, math.min(state.fOffset, maxOffset))

    for i = 1, ROWS do
        local f = list[state.fOffset + i]
        local row = fv.rows[i]
        row.fight = f
        if f then
            local c = fightColor(f)
            paint(row.bar, c, 1)
            row.cols.date:SetText(ago(f.finish))
            row.cols.result:SetText(colored(KB.Fights.Title(f), c))
            row.cols.score:SetText(fightScore(f))
            row.cols.rivals:SetText(fightRivals(f, 3))
            row.cols.zone:SetText(f.zone or "-")
            row.cols.length:SetText(L.fight_minutes:format(KB.Fights.Minutes(f)))
            row.cols.tags:SetText(#f.tags > 0 and fightTags(f) or colored("-", C.muted))
            row:Show()
        else
            row:Hide()
        end
    end

    fv.empty:SetShown(#list == 0)
    fv.empty:SetText(#every == 0 and L.fights_empty or L.fights_empty_filter)
    if #list == 0 then
        fv.count:SetText("")
    else
        fv.count:SetText(L.count_range:format(
            state.fOffset + 1, math.min(state.fOffset + ROWS, #list), #list)
            .. "  (" .. L.wheel_hint .. ")")
    end
    fv.summary:SetText(#every > 0 and L.fights_summary:format(#every,
        colored(tostring(won), C.kill), colored(tostring(lost), C.death), colored(tostring(drawn), C.text)) or "")

    for _, fb in ipairs(fv.filterButtons) do fb.button:SetActive(fb.key == state.fFilter) end
    for _, h in ipairs(fv.headers) do
        local arrow = ""
        if h.key == state.fSortKey then arrow = state.fSortDesc and "  v" or "  ^" end
        h.text:SetText(L[h.label] .. arrow)
        local c = (h.key == state.fSortKey) and C.text or C.muted
        h.text:SetTextColor(c[1], c[2], c[3])
    end
end

-- Vendettas view -----------------------------------------------------------------

local VCOLS = {
    { key = "name",   label = "vcol_player", w = 190 },
    { key = "guild",  label = "col_guild",   w = 150 },
    { key = "level",  label = "col_lvl",     w = 40 },
    { key = "deaths", label = "vcol_deaths", w = 90 },
    { key = "kills",  label = "vcol_kills",  w = 90 },
    { key = "seen",   label = "vcol_seen",   w = 130 },
}

local VFILTERS = {
    { key = "active", label = "vfilter_active" },
    { key = "all",    label = "vfilter_all" },
}

local function vendettaList()
    local out = {}
    for _, item in ipairs(KB.Vendetta.GetList()) do
        if state.vFilter == "all" or item.e.active then out[#out + 1] = item end
    end
    return out
end

local function updateVendettaDetail()
    local e = state.vSel and KB.Vendetta.Get(state.vSel)
    if not e then
        vDetailTitle:SetText(colored(L.vdetail_none, C.muted))
        vDetailBody:SetText(L.vdetail_hint)
        vToggle:Hide()
        return
    end
    local guild = e.guild and (" " .. colored("<" .. e.guild .. ">", C.muted)) or ""
    local status = e.active and "" or ("  " .. colored(L.vendetta_inactive, C.muted))
    vDetailTitle:SetText(colored(e.name or L.unknown, classColor(e.class)) .. guild .. status)

    local lines = {}
    local info = {}
    if e.class then info[#info + 1] = KB.ClassName(e.class) end
    if e.level then info[#info + 1] = L.info_level:format(e.level) end
    if #info > 0 then lines[#lines + 1] = table.concat(info, "  |  ") end
    lines[#lines + 1] = L.vdetail_marked:format(date("%d/%m/%Y", e.markedAt or time()))
    if e.lastSeen then
        lines[#lines + 1] = L.vdetail_seen:format(ago(e.lastSeen), e.lastZone or "?")
    else
        lines[#lines + 1] = L.vdetail_never
    end
    vDetailBody:SetText(table.concat(lines, "\n"))

    vToggle.text:SetText(e.active and L.vbtn_remove or L.vbtn_reactivate)
    vToggle:SetActive(false)
    vToggle:Show()
end

local function refreshVendettas()
    local list = vendettaList()
    local maxOffset = math.max(0, #list - ROWS)
    state.vOffset = math.max(0, math.min(state.vOffset, maxOffset))

    for i = 1, ROWS do
        local item = list[state.vOffset + i]
        local row = vRows[i]
        if item then
            local e = item.e
            row.guid = item.guid
            paint(row.bar, e.active and C.death or C.border, 1)
            local c = classColor(e.class)
            row.cols.name:SetTextColor(c[1], c[2], c[3])
            row.cols.name:SetText(e.name or L.unknown)
            local coords = e.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[e.class]
            if coords then
                row.icon:SetTexCoord(unpack(coords))
                row.icon:Show()
            else
                row.icon:Hide()
            end
            row.cols.guild:SetText(e.guild or "-")
            row.cols.level:SetText(e.level and tostring(e.level) or "-")
            row.cols.deaths:SetText(colored(tostring(e.deaths or 0), C.death))
            row.cols.kills:SetText(colored(tostring(e.kills or 0), C.kill))
            row.cols.seen:SetText(e.lastSeen and ago(e.lastSeen) or "-")
            row.sel:SetShown(item.guid == state.vSel)
            row:SetAlpha(e.active and 1 or 0.55)
            row:Show()
        else
            row.guid = nil
            row:Hide()
        end
    end

    vEmpty:SetShown(#list == 0)
    if #list == 0 then
        vCount:SetText("")
    else
        vCount:SetText(L.count_range:format(
            state.vOffset + 1, math.min(state.vOffset + ROWS, #list), #list)
            .. "  (" .. L.wheel_hint .. ")")
    end
    for _, fb in ipairs(vFilterButtons) do fb.button:SetActive(fb.key == state.vFilter) end
    for _, h in ipairs(vHeaders) do h.text:SetText(L[h.label]) end
    updateVendettaDetail()
end

local function refreshSettings()
    for _, fn in ipairs(settingsRefreshers) do fn() end
end

local function refresh()
    if not frame then return end
    updateCards()
    viewRecords:SetShown(state.tab == "records")
    viewFights:SetShown(state.tab == "fights")
    viewVendettas:SetShown(state.tab == "vendettas")
    viewBoard:SetShown(state.tab == "board")
    viewSettings:SetShown(state.tab == "settings")
    for _, t in ipairs(tabButtons) do t.button:SetActive(t.key == state.tab) end
    if state.tab == "records" then
        refreshRecords()
    elseif state.tab == "fights" then
        refreshFights()
    elseif state.tab == "vendettas" then
        refreshVendettas()
    elseif state.tab == "board" then
        refreshBoard()
    else
        refreshSettings()
    end
end

-- Construction ----------------------------------------------------------------------

local frameCounter = 0

local function createFrame()
    -- A fresh global name per build: frames can't be destroyed, so switching
    -- themes builds a new window and hides the old one.
    frameCounter = frameCounter + 1
    local name = "BloodTallyFrame" .. frameCounter
    local top = T.contentTop or 0
    local f, bar = T.createWindow(name, WIDTH, HEIGHT + top)

    -- Everything below the title area lives in `content`, so a theme can push it
    -- down (e.g. to fit a tab row) without every coordinate changing.
    content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -top)
    content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)

    tabButtons = T.tabs(f, bar, {
        { key = "records", label = L.tab_records },
        { key = "fights", label = L.tab_fights },
        { key = "vendettas", label = L.tab_vendettas },
        { key = "board",   label = L.tab_board },
        { key = "settings", label = L.tab_settings },
    }, function(key)
        state.tab = key
        refresh()
    end)

    tinsert(UISpecialFrames, name)  -- Escape closes it
    return f
end

local function createCards(f)
    cards = {}
    local specs = {
        { key = "kills",  label = L.card_kills,  color = C.kill },
        { key = "deaths", label = L.card_deaths, color = C.death },
        { key = "kd",     label = L.card_kd,     color = C.text },
        { key = "streak", label = L.card_streak, color = C.gold },
    }
    for i, s in ipairs(specs) do
        local p = newPanel(f)
        p:SetSize(175, 54)
        p:SetPoint("TOPLEFT", 14 + (i - 1) * 185, -42)

        local stripe = p:CreateTexture(nil, "ARTWORK")
        paint(stripe, s.color, 1)
        stripe:SetPoint("TOPLEFT")
        stripe:SetPoint("BOTTOMLEFT")
        stripe:SetWidth(3)

        local label = newFS(p, 10, C.muted)
        label:SetPoint("TOPLEFT", 14, -8)
        label:SetText(s.label)

        local value = newFS(p, 22, s.color)
        value:SetPoint("BOTTOMLEFT", 14, 6)

        local sub = newFS(p, 10, C.muted, "RIGHT")
        sub:SetPoint("BOTTOMRIGHT", -10, 8)

        cards[s.key] = { value = value, sub = sub }

        -- These totals are personal: every guild, open world, plus what the game
        -- counted before the addon was installed. The leaderboard differs.
        p:EnableMouse(true)
        p:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(L.card_tip_title, 1, 1, 1)
            GameTooltip:AddLine(L.card_tip, 0.7, 0.7, 0.7, true)
            GameTooltip:Show()
        end)
        p:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
end

local function createFilters(f)
    filterButtons = {}
    for i, flt in ipairs(FILTERS) do
        local b = newButton(f, L[flt.label], 70, 24)
        b:SetPoint("TOPLEFT", 14 + (i - 1) * 76, -108)
        b:SetScript("OnClick", function()
            state.filter = flt.key
            state.offset = 0
            refresh()
        end)
        filterButtons[#filterButtons + 1] = { key = flt.key, button = b }
    end

    local box, edit = T.searchBox(f, 416, 24)
    box:SetPoint("TOPRIGHT", -14, -108)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(40)
    searchEdit = edit

    local hint = newFS(box, 12, C.muted)
    hint:SetPoint("LEFT", 8, 0)
    hint:SetDrawLayer("OVERLAY", 7)
    hint:SetText(L.search_hint)

    edit:SetScript("OnEscapePressed", edit.ClearFocus)
    edit:SetScript("OnEnterPressed", edit.ClearFocus)
    edit:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        hint:SetShown(text == "")
        state.text = text:lower()
        state.offset = 0
        refresh()
    end)
end

local function createHeader(f)
    headerButtons = {}
    local x = 22
    for _, col in ipairs(COLS) do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(col.w, 18)
        b:SetPoint("TOPLEFT", x, -138)
        b.text = newFS(b, 11, C.muted)
        b.text:SetPoint("LEFT", 0, 0)
        b.key, b.label = col.key, col.label
        b:SetScript("OnClick", function()
            if state.sortKey == col.key then
                state.sortDesc = not state.sortDesc
            else
                state.sortKey = col.key
                state.sortDesc = (col.key == "date")
            end
            state.offset = 0
            refresh()
        end)
        headerButtons[#headerButtons + 1] = b
        x = x + col.w
    end
end

local function createRows(f)
    rows = {}
    for i = 1, REC_ROWS do
        local row = CreateFrame("Button", nil, f)
        row:SetSize(WIDTH - 44, ROW_H)
        row:SetPoint("TOPLEFT", 14, LIST_TOP - (i - 1) * ROW_H)

        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        paint(stripe, { 1, 1, 1 }, (i % 2 == 0) and C.stripeAlpha or 0)

        row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        row.sel:SetAllPoints()
        paint(row.sel, C.accent, C.selAlpha)
        row.sel:Hide()

        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        paint(hl, { 1, 1, 1 }, C.hoverAlpha)

        row.bar = row:CreateTexture(nil, "ARTWORK")
        row.bar:SetPoint("TOPLEFT")
        row.bar:SetPoint("BOTTOMLEFT")
        row.bar:SetWidth(3)

        row.cols = {}
        local x = 8
        for _, col in ipairs(COLS) do
            local fs = newFS(row, 12, C.text)
            local offset = 0
            if col.key == "name" then
                offset = 20
                row.icon = row:CreateTexture(nil, "ARTWORK")
                row.icon:SetSize(16, 16)
                row.icon:SetPoint("LEFT", x, 0)
                row.icon:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
            end
            fs:SetPoint("LEFT", x + offset, 0)
            fs:SetWidth(col.w - 6 - offset - (col.key == "name" and 28 or 0))   -- room for the +V button
            fs:SetWordWrap(false)
            row.cols[col.key] = fs
            if col.key == "name" then
                row.vbtn = newButton(row, "+V", 26, 18)
                row.vbtn:SetPoint("LEFT", x + col.w - 32, 0)
                row.vbtn:SetScript("OnClick", function()
                    KB.Vendetta.MarkRecord(row.rec)
                    refresh()
                end)
                row.vbtn:HookScript("OnEnter", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:AddLine(self.reactivate and L.vbtn_reactivate or L.vrow_mark, 1, 1, 1)
                    GameTooltip:Show()
                end)
                row.vbtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
                row.vbtn:Hide()
            end
            x = x + col.w
        end

        row:SetScript("OnClick", function(self)
            state.selected = self.rec
            refresh()
        end)
        row:SetScript("OnEnter", function(self)
            if not self.rec then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(date("%A %d/%m/%Y %H:%M:%S", self.rec.ts), 1, 1, 1)
            GameTooltip:AddLine(placeOf(self.rec), 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        rows[i] = row
    end

    emptyText = newFS(f, 13, C.muted, "CENTER")
    emptyText:SetPoint("TOP", f, "TOP", 0, LIST_TOP - 90)
    emptyText:SetText(L.empty_records)
    emptyText:Hide()
end

local function createScrollbar(f)
    slider = T.slider(f, WIDTH, LIST_TOP, REC_ROWS * ROW_H)
    slider:SetValueStep(1)
    slider:SetObeyStepOnDrag(true)
    slider:SetMinMaxValues(0, 0)
    slider:SetValue(0)
    slider:SetScript("OnValueChanged", function(_, value)
        if suppressSlider then return end
        state.offset = math.floor(value + 0.5)
        refresh()
    end)
end

local function createFooter(f)
    countText = newFS(f, 10, C.muted)
    countText:SetPoint("TOPLEFT", 16, LIST_TOP - REC_ROWS * ROW_H - 6)

    local card = newPanel(f)
    card:SetPoint("TOPLEFT", 14, LIST_TOP - REC_ROWS * ROW_H - 26)
    card:SetPoint("TOPRIGHT", -14, LIST_TOP - REC_ROWS * ROW_H - 26)
    card:SetHeight(110)

    local stripe = card:CreateTexture(nil, "ARTWORK")
    paint(stripe, C.accent, 1)
    stripe:SetPoint("TOPLEFT")
    stripe:SetPoint("BOTTOMLEFT")
    stripe:SetWidth(3)

    detailTitle = newFS(card, 15, C.text)
    detailTitle:SetPoint("TOPLEFT", 14, -9)

    detailBody = newFS(card, 12, C.muted)
    detailBody:SetPoint("TOPLEFT", 14, -32)
    detailBody:SetWidth(DETAIL_LEFT_W)
    detailBody:SetJustifyV("TOP")
    detailBody:SetSpacing(3)
    if detailBody.SetMaxLines then detailBody:SetMaxLines(5) end   -- never spill out of the card

    -- Under the body: the fight this record was part of. Opens its card (UI/Fight.lua).
    local link = CreateFrame("Button", nil, card)
    link:SetHeight(14)
    link:SetPoint("TOPLEFT", detailBody, "BOTTOMLEFT", 0, -3)
    link.icon = link:CreateTexture(nil, "ARTWORK")
    link.icon:SetSize(12, 12)
    link.icon:SetPoint("LEFT")
    link.icon:SetTexture("Interface\\Cursor\\Attack")
    link.text = newFS(link, 12, C.gold)
    link.text:SetPoint("LEFT", link.icon, "RIGHT", 4, 0)
    link:SetScript("OnEnter", function(self) self.text:SetTextColor(1, 1, 1) end)
    link:SetScript("OnLeave", function(self) self.text:SetTextColor(C.gold[1], C.gold[2], C.gold[3]) end)
    link:SetScript("OnClick", function(self)
        if self.fight then
            KB.FightCard.Show(self.fight)
        elseif self.removed and self.rec then
            KB.Fights.Include(self.rec)         -- back into its fight
        end
    end)
    link:Hide()
    detailBody.fightLink = link

    -- Right column: shown only for group kills. Header on the title line, then the
    -- party members as chips (2 x 2), or the explanation when there are none.
    local sideX = 14 + DETAIL_LEFT_W + 20
    local sideW = WIDTH - 28 - sideX - 14
    groupHeader = CreateFrame("Frame", nil, card)
    groupHeader:SetPoint("TOPLEFT", sideX, -10)
    groupHeader:SetHeight(18)
    groupHeader.text = newFS(groupHeader, 12, C.gold)
    groupHeader.text:SetPoint("LEFT")
    groupHeader:EnableMouse(true)
    groupHeader:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(self.text:GetText() or "", 1, 0.82, 0)
        GameTooltip:AddLine(L.info_group_note, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    groupHeader:SetScript("OnLeave", function() GameTooltip:Hide() end)
    groupHeader:Hide()

    detailSide = newFS(card, 11, C.muted)
    detailSide:SetPoint("TOPLEFT", sideX, -32)
    detailSide:SetWidth(sideW)
    detailSide:SetJustifyV("TOP")
    detailSide:SetSpacing(3)
    if detailSide.SetMaxLines then detailSide:SetMaxLines(4) end

    local FACE, chipW = 28, math.floor(sideW / 2)
    groupChips = {}
    for i = 1, 4 do
        local chip = CreateFrame("Frame", nil, card)
        chip:SetSize(chipW, FACE + 4)
        chip:SetPoint("TOPLEFT", sideX + ((i - 1) % 2) * chipW, -32 - math.floor((i - 1) / 2) * (FACE + 8))

        -- Gold ring: a slightly bigger disc behind the class icon, both cut round.
        local ring = chip:CreateTexture(nil, "ARTWORK", nil, 1)
        ring:SetSize(FACE + 4, FACE + 4)
        ring:SetPoint("LEFT", 0, 0)
        paint(ring, C.gold, 0.85)
        chip.face = chip:CreateTexture(nil, "ARTWORK", nil, 2)
        chip.face:SetSize(FACE, FACE)
        chip.face:SetPoint("CENTER", ring, "CENTER")
        if chip.CreateMaskTexture then
            for _, t in ipairs({ ring, chip.face }) do
                local mask = chip:CreateMaskTexture()
                mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask",
                    "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                mask:SetAllPoints(t)
                t:AddMaskTexture(mask)
            end
        end

        chip.name = newFS(chip, 12, C.text)
        chip.name:SetPoint("TOPLEFT", ring, "TOPRIGHT", 7, -1)
        chip.name:SetWidth(chipW - FACE - 14)
        chip.name:SetWordWrap(false)
        chip.sub = newFS(chip, 10, C.muted)
        chip.sub:SetPoint("TOPLEFT", chip.name, "BOTTOMLEFT", 0, -2)
        chip.sub:SetWidth(chipW - FACE - 14)
        chip.sub:SetWordWrap(false)

        -- Sword on the ring: this member had your victim targeted.
        chip.target = chip:CreateTexture(nil, "OVERLAY")
        chip.target:SetSize(14, 14)
        chip.target:SetPoint("CENTER", ring, "BOTTOMRIGHT", -3, 3)
        chip.target:SetTexture("Interface\\Cursor\\Attack")
        chip.target:Hide()

        chip:EnableMouse(true)
        chip:SetScript("OnEnter", function(self)
            local m = self.member
            if not m then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            local c = classColor(m.class)
            GameTooltip:AddLine(m.name or L.unknown, c[1], c[2], c[3])
            if m.dist then
                GameTooltip:AddLine(L.info_member_dist:format(m.dist), 1, 1, 1)
            elseif m.near == nil and self.measured then
                GameTooltip:AddLine(L.info_member_unknown, 0.7, 0.7, 0.7, true)
            end
            if m.target then GameTooltip:AddLine(L.info_member_target, 1, 0.82, 0, true) end
            GameTooltip:Show()
        end)
        chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
        chip:Hide()
        groupChips[i] = chip
    end
end

local function createBoard(v)
    -- Period toggle and manual sync
    periodButtons = {}
    local periods = { { key = "all", label = L.period_all }, { key = "week", label = L.period_week } }
    for i, p in ipairs(periods) do
        local b = newButton(v, p.label, 90, 24)
        b:SetPoint("TOPLEFT", 14 + (i - 1) * 96, -108)
        b:SetScript("OnClick", function()
            state.period = p.key
            state.bOffset = 0
            refresh()
        end)
        periodButtons[#periodButtons + 1] = { key = p.key, button = b }
    end

    local sync = newButton(v, L.sync_btn, 100, 24)
    sync:SetPoint("TOPRIGHT", -14, -108)
    sync:SetScript("OnClick", function() KB.Sync.SyncNow() end)

    -- Privacy switch: whether this character's totals are shared with the guild.
    shareButton = newButton(v, L.share_on, 150, 24)
    shareButton:SetPoint("TOPRIGHT", -120, -108)
    shareButton:SetScript("OnClick", function()
        KB.Sync.SetSharing(not KB.Sync.IsSharing())
    end)
    shareButton:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L.share_tip_title, 1, 1, 1)
        GameTooltip:AddLine(KB.Sync.IsSharing() and L.share_tip_on or L.share_tip_off, 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    shareButton:HookScript("OnLeave", function() GameTooltip:Hide() end)

    -- Column headers (click to sort, except rank)
    boardHeaders = {}
    local hx = 22
    for _, col in ipairs(BCOLS) do
        local b = CreateFrame("Button", nil, v)
        b:SetSize(col.w, 18)
        b:SetPoint("TOPLEFT", hx, -138)
        b.text = newFS(b, 11, C.muted)
        b.text:SetPoint("LEFT", 0, 0)
        b.key, b.label = col.key, col.label
        if col.key ~= "rank" then
            b:SetScript("OnClick", function()
                if state.bSortKey == col.key then
                    state.bSortDesc = not state.bSortDesc
                else
                    state.bSortKey = col.key
                    state.bSortDesc = (col.key ~= "name")
                end
                state.bOffset = 0
                refresh()
            end)
        end
        boardHeaders[#boardHeaders + 1] = b
        hx = hx + col.w
    end

    -- Rows
    boardRows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Frame", nil, v)
        row:SetSize(WIDTH - 28, ROW_H)
        row:SetPoint("TOPLEFT", 14, LIST_TOP - (i - 1) * ROW_H)

        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        paint(stripe, { 1, 1, 1 }, (i % 2 == 0) and C.stripeAlpha or 0)

        row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        row.sel:SetAllPoints()
        paint(row.sel, C.accent, C.selAlpha)
        row.sel:Hide()

        row.bar = row:CreateTexture(nil, "ARTWORK")
        row.bar:SetPoint("TOPLEFT")
        row.bar:SetPoint("BOTTOMLEFT")
        row.bar:SetWidth(3)

        row.cols = {}
        local x = 8
        for _, col in ipairs(BCOLS) do
            local fs = newFS(row, 12, C.text)
            fs:SetPoint("LEFT", x, 0)
            fs:SetWidth(col.w - 6)
            fs:SetWordWrap(false)
            row.cols[col.key] = fs
            x = x + col.w
        end
        boardRows[i] = row
    end

    boardEmpty = newFS(v, 13, C.muted, "CENTER")
    boardEmpty:SetPoint("TOP", v, "TOP", 0, LIST_TOP - 90)
    boardEmpty:SetText(L.board_not_in_guild)
    boardEmpty:Hide()

    boardCount = newFS(v, 10, C.muted)
    boardCount:SetPoint("TOPLEFT", 16, LIST_TOP - ROWS * ROW_H - 6)

    boardNote = newFS(v, 12, C.muted)
    boardNote:SetPoint("TOPLEFT", 16, LIST_TOP - ROWS * ROW_H - 34)
    boardNote:SetWidth(WIDTH - 40)
end

local function createFights(v)
    -- Top row: result filter on the left, the overall tally on the right.
    fv.filterButtons = {}
    for i, flt in ipairs(FFILTERS) do
        local b = newButton(v, L[flt.label], 90, 24)
        b:SetPoint("TOPLEFT", 14 + (i - 1) * 96, -108)
        b:SetScript("OnClick", function()
            state.fFilter = flt.key
            state.fOffset = 0
            refresh()
        end)
        fv.filterButtons[#fv.filterButtons + 1] = { key = flt.key, button = b }
    end

    fv.summary = newFS(v, 12, C.muted, "RIGHT")
    fv.summary:SetPoint("TOPRIGHT", -18, -114)

    -- Column headers (click to sort)
    fv.headers = {}
    local hx = 22
    for _, col in ipairs(FCOLS) do
        local b = CreateFrame("Button", nil, v)
        b:SetSize(col.w, 18)
        b:SetPoint("TOPLEFT", hx, -138)
        b.text = newFS(b, 11, C.muted)
        b.text:SetPoint("LEFT", 0, 0)
        b.key, b.label = col.key, col.label
        b:SetScript("OnClick", function()
            if state.fSortKey == col.key then
                state.fSortDesc = not state.fSortDesc
            else
                state.fSortKey = col.key
                state.fSortDesc = (col.key ~= "rivals" and col.key ~= "zone")
            end
            state.fOffset = 0
            refresh()
        end)
        fv.headers[#fv.headers + 1] = b
        hx = hx + col.w
    end

    -- Rows: a click opens the card of that fight.
    fv.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, v)
        row:SetSize(WIDTH - 28, ROW_H)
        row:SetPoint("TOPLEFT", 14, LIST_TOP - (i - 1) * ROW_H)

        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        paint(stripe, { 1, 1, 1 }, (i % 2 == 0) and C.stripeAlpha or 0)

        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        paint(hl, { 1, 1, 1 }, C.hoverAlpha)

        row.bar = row:CreateTexture(nil, "ARTWORK")
        row.bar:SetPoint("TOPLEFT")
        row.bar:SetPoint("BOTTOMLEFT")
        row.bar:SetWidth(3)

        row.cols = {}
        local x = 8
        for _, col in ipairs(FCOLS) do
            local fs = newFS(row, 12, C.text)
            fs:SetPoint("LEFT", x, 0)
            fs:SetWidth(col.w - 6)
            fs:SetWordWrap(false)
            row.cols[col.key] = fs
            x = x + col.w
        end

        row:SetScript("OnClick", function(self)
            if self.fight then KB.FightCard.Show(self.fight) end
        end)
        row:SetScript("OnEnter", fightTooltip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        fv.rows[i] = row
    end

    fv.empty = newFS(v, 13, C.muted, "CENTER")
    fv.empty:SetPoint("TOP", v, "TOP", 0, LIST_TOP - 90)
    fv.empty:SetWidth(WIDTH - 80)
    fv.empty:Hide()

    fv.count = newFS(v, 10, C.muted)
    fv.count:SetPoint("TOPLEFT", 16, LIST_TOP - ROWS * ROW_H - 6)

    fv.note = newFS(v, 12, C.muted)
    fv.note:SetPoint("TOPLEFT", 16, LIST_TOP - ROWS * ROW_H - 34)
    fv.note:SetWidth(WIDTH - 40)
    fv.note:SetText(L.fights_note)
end

local function createVendettas(v)
    -- Top row: Active/All filter on the left, mark buttons on the right.
    vFilterButtons = {}
    for i, flt in ipairs(VFILTERS) do
        local b = newButton(v, L[flt.label], 90, 24)
        b:SetPoint("TOPLEFT", 14 + (i - 1) * 96, -108)
        b:SetScript("OnClick", function()
            state.vFilter = flt.key
            state.vOffset = 0
            refresh()
        end)
        vFilterButtons[#vFilterButtons + 1] = { key = flt.key, button = b }
    end

    local markTarget = newButton(v, L.vbtn_mark, 130, 24)
    markTarget:SetPoint("TOPRIGHT", -14, -108)
    markTarget:SetScript("OnClick", function() KB.Vendetta.MarkTarget() end)

    -- Column headers
    vHeaders = {}
    local hx = 22
    for _, col in ipairs(VCOLS) do
        local fs = newFS(v, 11, C.muted)
        fs:SetPoint("TOPLEFT", hx, -138)
        fs:SetText(L[col.label])
        vHeaders[#vHeaders + 1] = { text = fs, label = col.label }
        hx = hx + col.w
    end

    -- Rows
    vRows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, v)
        row:SetSize(WIDTH - 44, ROW_H)
        row:SetPoint("TOPLEFT", 14, LIST_TOP - (i - 1) * ROW_H)

        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        paint(stripe, { 1, 1, 1 }, (i % 2 == 0) and C.stripeAlpha or 0)

        row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        row.sel:SetAllPoints()
        paint(row.sel, C.accent, C.selAlpha)
        row.sel:Hide()

        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        paint(hl, { 1, 1, 1 }, C.hoverAlpha)

        row.bar = row:CreateTexture(nil, "ARTWORK")
        row.bar:SetPoint("TOPLEFT")
        row.bar:SetPoint("BOTTOMLEFT")
        row.bar:SetWidth(3)

        row.cols = {}
        local x = 8
        for _, col in ipairs(VCOLS) do
            local fs = newFS(row, 12, C.text)
            local offset = 0
            if col.key == "name" then
                offset = 20
                row.icon = row:CreateTexture(nil, "ARTWORK")
                row.icon:SetSize(16, 16)
                row.icon:SetPoint("LEFT", x, 0)
                row.icon:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
            end
            fs:SetPoint("LEFT", x + offset, 0)
            fs:SetWidth(col.w - 6 - offset)
            fs:SetWordWrap(false)
            row.cols[col.key] = fs
            x = x + col.w
        end

        row:SetScript("OnClick", function(self)
            state.vSel = self.guid
            refresh()
        end)
        vRows[i] = row
    end

    vEmpty = newFS(v, 13, C.muted, "CENTER")
    vEmpty:SetPoint("TOP", v, "TOP", 0, LIST_TOP - 90)
    vEmpty:SetWidth(WIDTH - 80)
    vEmpty:SetText(L.vendetta_empty)
    vEmpty:Hide()

    vCount = newFS(v, 10, C.muted)
    vCount:SetPoint("TOPLEFT", 16, LIST_TOP - ROWS * ROW_H - 6)

    -- Detail card for the selected vendetta, with the remove / reactivate button.
    local card = newPanel(v)
    card:SetPoint("TOPLEFT", 14, LIST_TOP - ROWS * ROW_H - 26)
    card:SetPoint("TOPRIGHT", -14, LIST_TOP - ROWS * ROW_H - 26)
    card:SetHeight(86)

    local stripe = card:CreateTexture(nil, "ARTWORK")
    paint(stripe, C.death, 1)
    stripe:SetPoint("TOPLEFT")
    stripe:SetPoint("BOTTOMLEFT")
    stripe:SetWidth(3)

    vDetailTitle = newFS(card, 15, C.text)
    vDetailTitle:SetPoint("TOPLEFT", 14, -9)

    vDetailBody = newFS(card, 12, C.muted)
    vDetailBody:SetPoint("TOPLEFT", 14, -32)
    vDetailBody:SetWidth(WIDTH - 220)
    vDetailBody:SetJustifyV("TOP")
    vDetailBody:SetSpacing(3)

    vToggle = newButton(card, "", 150, 24)
    vToggle:SetPoint("TOPRIGHT", -12, -10)
    vToggle:SetScript("OnClick", function()
        local guid = state.vSel
        local e = guid and KB.Vendetta.Get(guid)
        if not e then return end
        if e.active then KB.Vendetta.RemoveGuid(guid) else KB.Vendetta.MarkGuid(guid, e) end
    end)
    vToggle:Hide()
end

-- Settings tab: every option the addon has, in two columns. Each control registers
-- a function in settingsRefreshers that re-reads the saved value.
local function createSettings(v)
    settingsRefreshers = {}
    local COL_W = 350
    local COL_X = { 14, 14 + COL_W + 22 }
    local LABEL_W, CTRL_X = 126, 136
    local s = BloodTallyDB.settings

    local function header(text, x, y)
        local fs = newFS(v, 13, C.accent)
        fs:SetPoint("TOPLEFT", x, y)
        fs:SetText(text)
        local line = v:CreateTexture(nil, "ARTWORK")
        paint(line, C.border, 1)
        line:SetPoint("TOPLEFT", x, y - 18)
        line:SetSize(COL_W, 1)
    end

    local function label(text, x, y)
        local fs = newFS(v, 12, C.text)
        fs:SetPoint("TOPLEFT", x, y - 3)
        fs:SetWidth(LABEL_W)
        fs:SetJustifyV("TOP")
        fs:SetText(text)
    end

    local function button(text, x, y, w, onClick)
        local b = newButton(v, text, w, 24)
        b:SetPoint("TOPLEFT", x, y)
        b:SetScript("OnClick", onClick)
        return b
    end

    local function onOff(x, y, get, set)
        local b = button("", x, y, 80, function() set(not get()) refreshSettings() end)
        settingsRefreshers[#settingsRefreshers + 1] = function()
            local on = get()
            b.text:SetText(on and L.opt_on or L.opt_off)
            b:SetActive(on)
        end
    end

    -- A row of buttons where the one matching get() is highlighted.
    local function choice(x, y, options, w, get, set)
        local list = {}
        for i, o in ipairs(options) do
            list[i] = { key = o.key, button = button(o.label, x + (i - 1) * (w + 4), y, w, function() set(o.key) end) }
        end
        settingsRefreshers[#settingsRefreshers + 1] = function()
            for _, c in ipairs(list) do c.button:SetActive(c.key == get()) end
        end
    end

    -- [-] value [+], one decimal, clamped.
    local function stepper(x, y, get, set, lo, hi)
        local function change(delta)
            local value = math.floor((get() + delta) * 10 + 0.5) / 10
            set(math.max(lo, math.min(hi, value)))
            refreshSettings()
        end
        button("-", x, y, 28, function() change(-0.1) end)
        local value = newFS(v, 12, C.text, "CENTER")
        value:SetPoint("TOPLEFT", x + 32, y - 5)
        value:SetWidth(48)
        button("+", x + 84, y, 28, function() change(0.1) end)
        settingsRefreshers[#settingsRefreshers + 1] = function()
            value:SetText(("%.1f"):format(get()))
        end
    end

    local function themeLabel(id)
        local text = L["theme_" .. id]
        if text == "theme_" .. id then text = KB.Themes.list[id].label end   -- theme without a translation
        return text
    end

    -- Left column: appearance and minimap ------------------------------------------
    local x = COL_X[1]
    header(L.set_appearance, x, -112)

    label(L.set_theme, x, -138)
    local themes = {}
    for _, id in ipairs(KB.Themes.order) do themes[#themes + 1] = { key = id, label = themeLabel(id) } end
    choice(x + CTRL_X, -138, themes, 84,
        function() return s.theme or KB.Themes.defaultId end,
        function(id) Window.SetTheme(id) end)

    label(L.set_scale, x, -172)
    stepper(x + CTRL_X, -172, function() return s.scale or 1 end,
        function(v2) s.scale = v2 Window.ApplySettings() end, 0.6, 1.4)

    label(L.set_opacity, x, -206)
    stepper(x + CTRL_X, -206, function() return s.alpha or 1 end,
        function(v2) s.alpha = v2 Window.ApplySettings() end, 0.4, 1)

    label(L.set_language, x, -240)
    choice(x + CTRL_X, -240, {
        { key = "auto", label = L.lang_auto }, { key = "en", label = "EN" },
        { key = "es", label = "ES" }, { key = "pt", label = "PT" },
    }, 50,
        function() return s.lang or "auto" end,
        function(code)
            s.lang = code
            KB.ApplyLanguage()
            Window.Rebuild()
        end)

    header(L.set_minimap, x, -286)
    label(L.set_minimap_show, x, -312)
    onOff(x + CTRL_X, -312, function() return not s.minimapHidden end,
        function(on) KB.SetMinimapHidden(not on) end)
    label(L.set_icon, x, -346)
    button(L.icon_btn, x + CTRL_X, -346, 150, function() KB.ShowIconPicker() end)

    header(L.set_vendettas, x, -392)
    label(L.set_vendetta_alert, x, -418)
    onOff(x + CTRL_X, -418, function() return s.vendettaAlert and true or false end,
        function(on) s.vendettaAlert = on end)
    label(L.set_vendetta_sound, x, -452)
    onOff(x + CTRL_X, -452, function() return s.vendettaSound and true or false end,
        function(on) s.vendettaSound = on end)
    label(L.set_vendetta_emote, x, -486)
    onOff(x + CTRL_X, -486, function() return s.vendettaEmote and true or false end,
        function(on) s.vendettaEmote = on end)

    -- Right column: guild, chat and data ---------------------------------------------
    x = COL_X[2]
    header(L.set_guild, x, -112)
    label(L.set_share, x, -138)
    onOff(x + CTRL_X, -138, function() return KB.Sync.IsSharing() end,
        function(on) KB.Sync.SetSharing(on) end)

    header(L.set_chat, x, -196)
    label(L.set_announce, x, -222)
    onOff(x + CTRL_X, -222, function() return s.announce and true or false end,
        function(on) s.announce = on end)

    header(L.set_vendetta_guild, x, -392)
    label(L.set_vendetta_share, x, -418)
    onOff(x + CTRL_X, -418, function() return KB.VendettaNet.IsSharing() end,
        function(on) KB.VendettaNet.SetSharing(on) if on then KB.print(L.vnet_share_on) end end)
    label(L.set_vendetta_watch, x, -452)
    onOff(x + CTRL_X, -452, function() return KB.VendettaNet.IsWatching() end,
        function(on) KB.VendettaNet.SetWatching(on) end)

    -- Small version label, so players can compare which version they run.
    local version = newFS(v, 10, C.muted, "RIGHT")
    version:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", -16, 12)
    version:SetText(L.set_version:format(KB.Version()))
    local news = newButton(v, L.news_btn, 130, 24)
    news:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", -16, 28)
    news:SetScript("OnClick", function() KB.Intro.Show("news") end)

    header(L.set_data, x, -280)
    label(L.set_reset, x, -306)
    local reset = button("", x + CTRL_X, -306, 210, function()
        if resetArmed then
            resetArmed = false
            BloodTallyDB.records = {}
            KB.Fire("RECORDS_RESET")
            KB.print(L.reset_done)
            refresh()
            return
        end
        resetArmed = true
        C_Timer.After(5, function()
            resetArmed = false
            if frame and state.tab == "settings" then refreshSettings() end
        end)
        refreshSettings()
    end)
    settingsRefreshers[#settingsRefreshers + 1] = function()
        reset.text:SetText(resetArmed and L.set_reset_confirm or L.set_reset_btn)
        reset:SetActive(resetArmed)
    end

    label(L.set_debug, x, -346)
    onOff(x + CTRL_X, -346, function() return s.debug and true or false end,
        function(on)
            s.debug = on
            if on then BloodTallyDB.debug = {} end
        end)
end

local function build()
    applyTheme()
    state.text = ""            -- the search box of a new window starts empty
    frame = createFrame()
    createCards(content)

    viewRecords = CreateFrame("Frame", nil, content)
    viewRecords:SetAllPoints(content)
    viewFights = CreateFrame("Frame", nil, content)
    viewFights:SetAllPoints(content)
    viewVendettas = CreateFrame("Frame", nil, content)
    viewVendettas:SetAllPoints(content)
    viewBoard = CreateFrame("Frame", nil, content)
    viewBoard:SetAllPoints(content)
    viewSettings = CreateFrame("Frame", nil, content)
    viewSettings:SetAllPoints(content)

    createFilters(viewRecords)
    createHeader(viewRecords)
    createRows(viewRecords)
    createScrollbar(viewRecords)
    createFooter(viewRecords)
    createFights(viewFights)
    createVendettas(viewVendettas)
    createBoard(viewBoard)
    createSettings(viewSettings)

    viewFights:EnableMouseWheel(true)
    viewFights:SetScript("OnMouseWheel", function(_, delta)
        state.fOffset = state.fOffset - delta * 3
        refresh()
    end)

    viewVendettas:EnableMouseWheel(true)
    viewVendettas:SetScript("OnMouseWheel", function(_, delta)
        state.vOffset = state.vOffset - delta * 3
        refresh()
    end)

    viewRecords:EnableMouseWheel(true)
    viewRecords:SetScript("OnMouseWheel", function(_, delta)
        state.offset = state.offset - delta * 3
        refresh()
    end)
    viewBoard:EnableMouseWheel(true)
    viewBoard:SetScript("OnMouseWheel", function(_, delta)
        state.bOffset = state.bOffset - delta * 3
        refresh()
    end)
    frame:SetScript("OnShow", function()
        searchEdit:ClearFocus()   -- never keep keyboard focus when the window opens
        refresh()
    end)
    Window.ApplySettings()
    frame:Hide()
end

-- Public ----------------------------------------------------------------------------

function Window.ApplySettings()
    if not frame then return end
    local s = BloodTallyDB and BloodTallyDB.settings or {}
    frame:SetScale(s.scale or 1)
    frame:SetAlpha(s.alpha or 1)
end

function Window.Toggle()
    if not frame then build() end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

function Window.Open()
    if not frame then build() end
    frame:Show()
end

function Window.OpenSettings()
    if not frame then build() end
    state.tab = "settings"
    frame:Show()
    refresh()
end

-- /btally fights: the window on the Fights tab.
function Window.OpenFights()
    if not frame then build() end
    state.tab = "fights"
    frame:Show()
    refresh()
end

-- The fight card hides this window while it takes its screenshot.
local hiddenForShot = false
function Window.HideForShot(hide)
    if not frame then return end
    if hide then
        hiddenForShot = frame:IsShown()
        if hiddenForShot then frame:Hide() end
    elseif hiddenForShot then
        hiddenForShot = false
        frame:Show()
    end
end

-- The welcome and What's new tabs live in UI/Intro.lua.
function Window.ShowWelcome()
    KB.Intro.Show("welcome")
end

-- Switches theme. The old window is hidden and a new one is built.
function Window.Rebuild()
    if not frame then return end
    local wasShown = frame:IsShown()
    frame:Hide()
    local name = frame:GetName()
    for i = #UISpecialFrames, 1, -1 do
        if UISpecialFrames[i] == name then table.remove(UISpecialFrames, i) end
    end
    frame = nil
    build()
    if wasShown then frame:Show() end
end

function Window.SetTheme(id)
    if not KB.Themes.list[id] then return false end
    BloodTallyDB.settings.theme = id
    Window.Rebuild()
    return true
end

KB.Register("RECORD_ADDED", function()
    if frame and frame:IsShown() then refresh() end
end)

KB.Register("RECORDS_RESET", function()
    if frame and frame:IsShown() then refresh() end
end)

KB.Register("FIGHTS_CHANGED", function()
    if frame and frame:IsShown() then refresh() end
end)

KB.Register("SEED_TAKEN", function()
    if frame and frame:IsShown() then refresh() end
end)

KB.Register("VENDETTA_CHANGED", function()
    if frame and frame:IsShown() and (state.tab == "vendettas" or state.tab == "records") then refresh() end
end)

KB.Register("SHARING_CHANGED", function()
    if frame and frame:IsShown() and state.tab ~= "records" then refresh() end
end)

KB.Register("BOARD_UPDATED", function()
    if frame and frame:IsShown() and state.tab == "board" then refresh() end
end)
