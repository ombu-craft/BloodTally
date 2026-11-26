local ADDON, KB = ...
local L = KB.L

-- Main window: summary cards, then two views (My Records / Leaderboard).
-- All visible text comes from KB.L (see Locale/). Column and filter labels are
-- stored as keys and resolved when drawn, so a language change just rebuilds.

local Window = {}
KB.Window = Window

local WIDTH, HEIGHT = 760, 540
local ROWS, ROW_H = 11, 24
local LIST_TOP = -160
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
local detailTitle, detailBody, countText, emptyText, slider, searchEdit
local suppressSlider = false
local content, viewRecords, viewBoard, viewSettings, viewVendettas, tabButtons
local vRows, vHeaders, vFilterButtons, vCount, vEmpty, vDetailTitle, vDetailBody, vToggle
local settingsRefreshers = {}   -- functions that sync the Settings widgets with the saved settings
local resetArmed = false        -- "Delete all records" waits for a second click
local boardRows, boardHeaders, periodButtons, boardCount, boardEmpty, boardNote, shareButton
local state = {
    tab = "records",
    filter = "all", text = "", offset = 0, selected = nil, list = {},
    sortKey = "date", sortDesc = true,
    period = "all", bOffset = 0, bSortKey = "kills", bSortDesc = true,
    vFilter = "active", vOffset = 0, vSel = nil,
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
    if rec.type == "kill" then return colored(L.type_kill, C.kill) end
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

local function updateDetail()
    local rec = state.selected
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
        local names = {}
        for _, a in ipairs(rec.assists) do names[#names + 1] = a.name or "?" end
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

    local maxOffset = math.max(0, #list - ROWS)
    state.offset = math.max(0, math.min(state.offset, maxOffset))

    for i = 1, ROWS do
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
            state.offset + 1, math.min(state.offset + ROWS, #list), #list))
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
    viewVendettas:SetShown(state.tab == "vendettas")
    viewBoard:SetShown(state.tab == "board")
    viewSettings:SetShown(state.tab == "settings")
    for _, t in ipairs(tabButtons) do t.button:SetActive(t.key == state.tab) end
    if state.tab == "records" then
        refreshRecords()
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
    for i = 1, ROWS do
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
    slider = T.slider(f, WIDTH, LIST_TOP, ROWS * ROW_H)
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
    countText:SetPoint("TOPLEFT", 16, LIST_TOP - ROWS * ROW_H - 6)

    local card = newPanel(f)
    card:SetPoint("TOPLEFT", 14, LIST_TOP - ROWS * ROW_H - 26)
    card:SetPoint("TOPRIGHT", -14, LIST_TOP - ROWS * ROW_H - 26)
    card:SetHeight(86)

    local stripe = card:CreateTexture(nil, "ARTWORK")
    paint(stripe, C.accent, 1)
    stripe:SetPoint("TOPLEFT")
    stripe:SetPoint("BOTTOMLEFT")
    stripe:SetWidth(3)

    detailTitle = newFS(card, 15, C.text)
    detailTitle:SetPoint("TOPLEFT", 14, -9)

    detailBody = newFS(card, 12, C.muted)
    detailBody:SetPoint("TOPLEFT", 14, -32)
    detailBody:SetWidth(WIDTH - 60)
    detailBody:SetJustifyV("TOP")
    detailBody:SetSpacing(3)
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
    createVendettas(viewVendettas)
    createBoard(viewBoard)
    createSettings(viewSettings)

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

function Window.OpenSettings()
    if not frame then build() end
    state.tab = "settings"
    frame:Show()
    refresh()
end

-- First-run welcome window (also /btally welcome) -------------------------------------
-- It has its own look (near black, blood red and gold) whatever the window theme: a
-- banner, the three views, a short list of the choices most players want to make
-- right away, and a big button to finish. It is rebuilt on every call so its text
-- follows the language (changing the language in it rebuilds it in place).

local WC = {
    bg      = { 0.055, 0.04, 0.045 },
    blood   = { 0.50, 0.05, 0.08 },
    bloodHi = { 0.78, 0.10, 0.13 },
    gold    = { 1.00, 0.82, 0.00 },
    goldDim = { 0.70, 0.54, 0.20 },
    text    = { 0.93, 0.90, 0.86 },
    muted   = { 0.62, 0.58, 0.54 },
}
local TITLE_FONT = "Fonts\\MORPHEUS.TTF"
local WELCOME_W = 500

-- Vertical gradient from `top` to `bottom`. The API changed between clients
-- (colour objects vs. numbers), so the new form is tried first.
local function gradient(tex, top, topA, bottom, bottomA)
    tex:SetTexture(FLAT)
    if CreateColor and pcall(tex.SetGradient, tex, "VERTICAL",
            CreateColor(bottom[1], bottom[2], bottom[3], bottomA),
            CreateColor(top[1], top[2], top[3], topA)) then
        return
    end
    if tex.SetGradientAlpha then
        tex:SetGradientAlpha("VERTICAL", bottom[1], bottom[2], bottom[3], bottomA, top[1], top[2], top[3], topA)
    else
        tex:SetColorTexture(top[1], top[2], top[3], topA)
    end
end

-- A 1px rectangle `inset` pixels inside `f`.
local function outline(f, c, a, inset, layer)
    inset = inset or 0
    local function edge(p1, x1, y1, p2, x2, y2, w, h)
        local t = f:CreateTexture(nil, layer or "BORDER")
        paint(t, c, a)
        t:SetPoint(p1, x1, y1)
        t:SetPoint(p2, x2, y2)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
    end
    edge("TOPLEFT", inset, -inset, "TOPRIGHT", -inset, -inset, nil, 1)
    edge("BOTTOMLEFT", inset, inset, "BOTTOMRIGHT", -inset, inset, nil, 1)
    edge("TOPLEFT", inset, -inset, "BOTTOMLEFT", inset, inset, 1, nil)
    edge("TOPRIGHT", -inset, -inset, "BOTTOMRIGHT", -inset, inset, 1, nil)
end

-- Small gold diamond (a rotated square) centred on (x, y) of `f`'s TOPLEFT.
local function diamond(f, x, y, size)
    local d = f:CreateTexture(nil, "ARTWORK")
    paint(d, WC.gold, 1)
    d:SetSize(size, size)
    d:SetPoint("CENTER", f, "TOPLEFT", x, y)
    if d.SetRotation then d:SetRotation(math.rad(45)) end
    return d
end

local function wFS(parent, size, color, justify, font, flags)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(font or FONT, size, flags or "")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetTextColor(color[1], color[2], color[3])
    return fs
end

local function themeName(id)
    local text = L["theme_" .. id]
    if text == "theme_" .. id then text = KB.Themes.list[id].label end
    return text
end

-- Next (dir = 1) or previous (dir = -1) entry of `list` after `current`.
local function cycle(list, current, dir)
    for i, v in ipairs(list) do
        if v == current then return list[(i - 1 + dir) % #list + 1] end
    end
    return list[1]
end

local welcome
function Window.ShowWelcome()
    -- Keep the old window's position when rebuilding (e.g. after a language change).
    local point, relPoint, px, py = "CENTER", "CENTER", 0, 60
    if welcome then
        if welcome:IsShown() then
            local p, _, rp, x, y = welcome:GetPoint()
            if p then point, relPoint, px, py = p, rp, x, y end
        end
        welcome:Hide()
    end
    local s = BloodTallyDB.settings

    local f = CreateFrame("Frame", nil, UIParent)
    welcome = f
    f:SetWidth(WELCOME_W)
    f:SetPoint(point, UIParent, relPoint, px, py)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    -- Background: near black, a red glow under the banner, gold double frame.
    local bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
    paint(bg, WC.bg, 0.97)
    local glow = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    glow:SetPoint("TOPLEFT", 1, -1)
    glow:SetPoint("TOPRIGHT", -1, -1)
    glow:SetHeight(150)
    gradient(glow, WC.blood, 0.55, WC.bg, 0)
    local shade = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    shade:SetPoint("BOTTOMLEFT", 1, 1)
    shade:SetPoint("BOTTOMRIGHT", -1, 1)
    shade:SetHeight(120)
    gradient(shade, { 0, 0, 0 }, 0, { 0, 0, 0 }, 0.5)
    outline(f, WC.goldDim, 1, 0)
    outline(f, WC.goldDim, 0.35, 4)
    for _, c in ipairs({ { 4, -4 }, { WELCOME_W - 4, -4 } }) do diamond(f, c[1], c[2], 7) end

    -- Close button.
    local close = CreateFrame("Button", nil, f)
    close:SetSize(24, 24)
    close:SetPoint("TOPRIGHT", -10, -10)
    close.text = wFS(close, 14, WC.muted, "CENTER")
    close.text:SetPoint("CENTER")
    close.text:SetText("X")
    close:SetScript("OnEnter", function(self) self.text:SetTextColor(WC.bloodHi[1] + 0.2, 0.25, 0.25) end)
    close:SetScript("OnLeave", function(self) self.text:SetTextColor(WC.muted[1], WC.muted[2], WC.muted[3]) end)
    close:SetScript("OnClick", function() f:Hide() end)

    -- Banner: addon icon, big title, ornamented rules, tagline.
    local y = -20
    local title = wFS(f, 36, WC.gold, "CENTER", TITLE_FONT, "OUTLINE")
    title:SetShadowOffset(2, -2)
    title:SetShadowColor(0, 0, 0, 1)
    title:SetPoint("TOP", 14, y)
    title:SetText("BloodTally")

    local crest = f:CreateTexture(nil, "ARTWORK")
    crest:SetSize(38, 38)
    crest:SetPoint("RIGHT", title, "LEFT", -10, 0)
    crest:SetTexture(s.minimapIcon or "Interface\\Icons\\Ability_Gouge")
    crest:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local crestFrame = f:CreateTexture(nil, "BORDER")
    paint(crestFrame, WC.goldDim, 1)
    crestFrame:SetPoint("TOPLEFT", crest, -2, 2)
    crestFrame:SetPoint("BOTTOMRIGHT", crest, 2, -2)

    y = y - 54
    local half = WELCOME_W / 2
    for _, side in ipairs({ -1, 1 }) do
        local rule = f:CreateTexture(nil, "ARTWORK")
        paint(rule, WC.goldDim, 0.8)
        rule:SetHeight(1)
        local inner, outer = half + side * 70, half + side * (half - 34)
        rule:SetPoint("TOPLEFT", f, "TOPLEFT", math.min(inner, outer), y)
        rule:SetWidth(math.abs(outer - inner))
        diamond(f, outer, y - 0.5, 6)
    end
    diamond(f, half, y - 0.5, 8)

    y = y - 10
    local tagline = wFS(f, 11, WC.muted, "CENTER")
    tagline:SetPoint("TOP", 0, y)
    tagline:SetText(L.welcome_tagline .. "  ·  v" .. KB.Version())

    y = y - 26
    local intro = wFS(f, 13, WC.text, "CENTER")
    intro:SetPoint("TOP", 0, y)
    intro:SetWidth(WELCOME_W - 80)
    intro:SetSpacing(3)
    intro:SetText(L.welcome_intro)
    y = y - intro:GetStringHeight() - 18

    -- What the addon has: one line per view, with an icon.
    local features = {
        { "Interface\\Icons\\INV_Misc_Book_09", L.welcome_records_t, L.welcome_records_d },
        { "Interface\\Icons\\INV_Banner_02", L.welcome_board_t, L.welcome_board_d },
        { "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", L.welcome_vendettas_t, L.welcome_vendettas_d },
    }
    for _, ft in ipairs(features) do
        local icon = f:CreateTexture(nil, "ARTWORK")
        icon:SetSize(32, 32)
        icon:SetPoint("TOPLEFT", 36, y)
        icon:SetTexture(ft[1])
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local frameTex = f:CreateTexture(nil, "BORDER")
        paint(frameTex, WC.goldDim, 0.9)
        frameTex:SetPoint("TOPLEFT", icon, -1, 1)
        frameTex:SetPoint("BOTTOMRIGHT", icon, 1, -1)

        local name = wFS(f, 13, WC.gold)
        name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 12, 0)
        name:SetText(ft[2])
        local desc = wFS(f, 11, WC.text)
        desc:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
        desc:SetWidth(WELCOME_W - 36 - 32 - 12 - 36)
        desc:SetJustifyV("TOP")
        desc:SetSpacing(2)
        desc:SetText(ft[3])
        y = y - math.max(36, 16 + desc:GetStringHeight()) - 12
    end

    -- Quick setup: a list of rows; click to go forward, right-click to go back.
    y = y - 6
    local setup = wFS(f, 20, WC.gold, "LEFT", TITLE_FONT)
    setup:SetShadowOffset(1, -1)
    setup:SetPoint("TOPLEFT", 28, y)
    setup:SetText(L.welcome_setup)

    local more = CreateFrame("Button", nil, f)
    more.text = wFS(more, 11, WC.goldDim, "RIGHT")
    more.text:SetPoint("RIGHT")
    more.text:SetText(L.welcome_all_settings .. "  >")
    more:SetSize(more.text:GetStringWidth() + 4, 18)
    more:SetPoint("TOPRIGHT", -28, y - 4)
    more:SetScript("OnEnter", function(self) self.text:SetTextColor(WC.gold[1], WC.gold[2], WC.gold[3]) end)
    more:SetScript("OnLeave", function(self) self.text:SetTextColor(WC.goldDim[1], WC.goldDim[2], WC.goldDim[3]) end)
    more:SetScript("OnClick", function() f:Hide(); Window.OpenSettings() end)

    y = y - 28
    local rule = f:CreateTexture(nil, "ARTWORK")
    paint(rule, WC.goldDim, 0.9)
    rule:SetPoint("TOPLEFT", 24, y)
    rule:SetPoint("TOPRIGHT", -24, y)
    rule:SetHeight(1)
    y = y - 4

    local function onOffText(on) return on and L.opt_on or L.opt_off end
    local langs = { "auto", "en", "es", "pt" }
    local setupRows = {
        { label = L.set_language,
          value = function()
              local code = s.lang or "auto"
              if code == "auto" then
                  return L.lang_auto .. " (" .. (KB.languageNames[KB.DetectLanguage()] or "?") .. ")"
              end
              return KB.languageNames[code] or code
          end,
          change = function(dir)
              s.lang = cycle(langs, s.lang or "auto", dir)
              KB.ApplyLanguage()
              Window.Rebuild()
              Window.ShowWelcome()   -- redraw this window in the new language
              return true
          end },
        { label = L.set_theme,
          value = function() return themeName(s.theme or KB.Themes.defaultId) end,
          change = function(dir) Window.SetTheme(cycle(KB.Themes.order, s.theme or KB.Themes.defaultId, dir)) end },
        { label = L.set_share, bool = function() return KB.Sync.IsSharing() end,
          change = function() KB.Sync.SetSharing(not KB.Sync.IsSharing()) end },
        { label = L.welcome_minimap, bool = function() return not s.minimapHidden end,
          change = function() KB.SetMinimapHidden(not s.minimapHidden) end },
        { label = L.set_vendetta_alert, bool = function() return s.vendettaAlert and true or false end,
          change = function() s.vendettaAlert = not s.vendettaAlert end },
        { label = L.set_announce, bool = function() return s.announce and true or false end,
          change = function() s.announce = not s.announce end },
    }

    local ROW = 28
    for i, def in ipairs(setupRows) do
        local r = CreateFrame("Button", nil, f)
        r:SetPoint("TOPLEFT", 24, y)
        r:SetPoint("TOPRIGHT", -24, y)
        r:SetHeight(ROW)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        local stripe = r:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.035 or 0)
        local hl = r:CreateTexture(nil, "ARTWORK")
        hl:SetAllPoints()
        hl:SetTexture(FLAT)
        if hl.SetGradient and CreateColor then
            -- red on the left, fading out to the right
            if not pcall(hl.SetGradient, hl, "HORIZONTAL",
                    CreateColor(WC.blood[1], WC.blood[2], WC.blood[3], 0.75),
                    CreateColor(WC.blood[1], WC.blood[2], WC.blood[3], 0.15)) then
                hl:SetColorTexture(WC.blood[1], WC.blood[2], WC.blood[3], 0.5)
            end
        else
            hl:SetColorTexture(WC.blood[1], WC.blood[2], WC.blood[3], 0.5)
        end
        hl:Hide()
        local edge = r:CreateTexture(nil, "OVERLAY")
        paint(edge, WC.gold, 1)
        edge:SetPoint("TOPLEFT")
        edge:SetPoint("BOTTOMLEFT")
        edge:SetWidth(2)
        edge:Hide()

        local marker = wFS(r, 13, WC.gold, "LEFT")
        marker:SetPoint("LEFT", 8, 0)
        marker:SetText(">")
        marker:Hide()
        local label = wFS(r, 13, WC.text, "LEFT")
        label:SetPoint("LEFT", 22, 0)
        label:SetText(def.label)
        local value = wFS(r, 13, WC.gold, "RIGHT")
        value:SetPoint("RIGHT", -10, 0)

        local function update()
            if def.bool then
                local on = def.bool()
                value:SetText(onOffText(on))
                local c = on and WC.gold or WC.muted
                value:SetTextColor(c[1], c[2], c[3])
            else
                value:SetText(def.value())
            end
        end
        local function hover(on)
            hl:SetShown(on)
            edge:SetShown(on)
            marker:SetShown(on)
            local c = on and WC.gold or WC.text
            label:SetTextColor(c[1], c[2], c[3])
        end
        r:SetScript("OnEnter", function() hover(true) end)
        r:SetScript("OnLeave", function() hover(false) end)
        r:SetScript("OnClick", function(_, button)
            if def.change(button == "RightButton" and -1 or 1) then return end   -- window was rebuilt
            update()
            if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            end
        end)
        update()
        y = y - ROW
    end

    -- Privacy note: what "share" means.
    y = y - 10
    local note = wFS(f, 10, WC.muted, "CENTER")
    note:SetPoint("TOP", 0, y)
    note:SetWidth(WELCOME_W - 80)
    note:SetSpacing(2)
    note:SetText(L.welcome_share)
    y = y - note:GetStringHeight() - 18

    -- Finish button: big, blood red, gold frame.
    local finish = CreateFrame("Button", nil, f)
    finish:SetSize(230, 34)
    finish:SetPoint("TOP", 0, y)
    local fbg = finish:CreateTexture(nil, "BACKGROUND")
    fbg:SetPoint("TOPLEFT", 1, -1)
    fbg:SetPoint("BOTTOMRIGHT", -1, 1)
    local shine = finish:CreateTexture(nil, "ARTWORK")
    shine:SetPoint("TOPLEFT", 2, -2)
    shine:SetPoint("TOPRIGHT", -2, -2)
    shine:SetHeight(14)
    gradient(shine, { 1, 1, 1 }, 0.14, { 1, 1, 1 }, 0)
    outline(finish, WC.goldDim, 1, 0, "BORDER")
    finish.text = wFS(finish, 14, { 1, 1, 1 }, "CENTER", nil, "")
    finish.text:SetShadowOffset(1, -1)
    finish.text:SetPoint("CENTER", 0, 0)
    finish.text:SetText(L.welcome_finish)
    local function paintFinish(hover)
        if hover then gradient(fbg, WC.bloodHi, 1, WC.blood, 1)
        else gradient(fbg, { 0.62, 0.08, 0.10 }, 1, { 0.30, 0.02, 0.04 }, 1) end
    end
    paintFinish(false)
    finish:SetScript("OnEnter", function() paintFinish(true) end)
    finish:SetScript("OnLeave", function() paintFinish(false) end)
    finish:SetScript("OnMouseDown", function() finish.text:SetPoint("CENTER", 1, -1) end)
    finish:SetScript("OnMouseUp", function() finish.text:SetPoint("CENTER", 0, 0) end)
    finish:SetScript("OnClick", function() f:Hide() end)
    y = y - 34 - 10

    local footer = wFS(f, 10, WC.muted, "CENTER")
    footer:SetPoint("TOP", 0, y)
    footer:SetWidth(WELCOME_W - 60)
    footer:SetText(L.welcome_footer)
    y = y - footer:GetStringHeight() - 16

    f:SetHeight(-y)

    -- UISpecialFrames needs a global name (Escape closes it); register it once.
    if not _G.BloodTallyWelcomeFrame then tinsert(UISpecialFrames, "BloodTallyWelcomeFrame") end
    _G.BloodTallyWelcomeFrame = f
    f:Show()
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
