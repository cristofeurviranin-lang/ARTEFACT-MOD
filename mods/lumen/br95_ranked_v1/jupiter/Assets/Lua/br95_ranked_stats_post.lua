-- BR95 Ranked V2 (0.7): the STATS pages of the RANKED tab, all counted from the match history
-- (br95_ranked_history.txt). SUMMARY (40 numbers), MATCHES (every match, its details against your
-- average), CHARTS, BREAKDOWN (by rank, map, time of the day, day of the week), RECORDS; each for
-- the season, all the matches, the last 20 or today.
-- Place, knocks, assists and damage are saved since 0.7: older matches show "-".
-- Used by br95_ranked_post.lua: BR95RankedStats.build(U, D, shared). Global: BR95RankedStats.
if BR95RankedStats then return end
local M = {}
BR95RankedStats = M

local function T(s, ...)
    local L = rawget(_G, "BR95RankedLang")
    if L and L.T then return L.T(s, ...) end
    if select("#", ...) > 0 then return string.format(s, ...) end
    return s
end

-- column titles are narrow: the language file may hold a short form, "KILLS_SHORT"
local function TS(s)
    local short = T(s .. "_SHORT")
    return short ~= s .. "_SHORT" and short or T(s)
end

-- ------------------------------------------------------------------
-- counting
-- ------------------------------------------------------------------
local HELL_FROM, HELL_TO = 1793401200, 1793833200        -- Halloween event of 2026: Hellspawn
local function mapOf(m)
    local t = m.time - m.seconds
    if t >= HELL_FROM and t < HELL_TO then return "HELLSPAWN" end
    local rp = rawget(_G, "BR95RankedPlaylist")
    if type(rp) == "table" and type(rp.mapAt) == "function" then
        local ok, map = pcall(rp.mapAt, t)
        if ok and type(map) == "table" and map.name then return map.name end
    end
    return "REBIRTH ISLAND"
end

local function hourOf(t) local d; pcall(function() d = os.date("*t", t) end); return d and d.hour or 0, d and d.wday or 1 end
local function dayOf(t) local s; pcall(function() s = os.date("%Y%m%d", t) end); return s or "" end
local function kd(m) return m.kills / math.max(1, m.deaths) end

-- every total of a list of matches
local function count(list)
    local s = { n = #list, kills = 0, deaths = 0, seconds = 0, rp = 0, wins = 0, won = 0, lost = 0, clean = 0, big = 0,
        timed = 0, timedKills = 0, longest = 0, days = 0, bestK = 0, up = 0, down = 0, bestRP = 0, run = 0, bestRun = 0,
        placed = 0, places = 0, top1 = 0, top3 = 0, detailed = 0, knocks = 0, assists = 0, hurt = 0, damage = 0 }
    local seen = {}
    for _, m in ipairs(list) do
        s.kills, s.deaths, s.seconds, s.rp = s.kills + m.kills, s.deaths + m.deaths, s.seconds + m.seconds, s.rp + m.rp
        if m.delta > 0 then
            s.wins, s.won, s.run = s.wins + 1, s.won + m.delta, s.run + 1
            s.bestRun = math.max(s.bestRun, s.run)
        else s.lost, s.run = s.lost - m.delta, 0 end
        s.up, s.down = math.max(s.up, m.delta), math.min(s.down, m.delta)
        if m.deaths == 0 then s.clean = s.clean + 1 end
        if m.kills >= 20 then s.big = s.big + 1 end
        if m.seconds > 0 then s.timed, s.timedKills = s.timed + 1, s.timedKills + m.kills end
        s.longest, s.bestK, s.bestRP = math.max(s.longest, m.seconds), math.max(s.bestK, m.kills), math.max(s.bestRP, m.rp)
        local d = dayOf(m.time)
        if not seen[d] then seen[d] = true; s.days = s.days + 1 end
        if m.place then
            s.placed, s.places = s.placed + 1, s.places + m.place
            if m.place == 1 then s.top1 = s.top1 + 1 end
            if m.place <= 3 then s.top3 = s.top3 + 1 end
        end
        if m.knocks then s.detailed, s.knocks, s.assists = s.detailed + 1, s.knocks + m.knocks, s.assists + (m.assists or 0) end
        if m.damage then s.hurt, s.damage = s.hurt + 1, s.damage + m.damage end
    end
    s.net = s.won - s.lost
    return s
end

local function last(list, n)
    local out = {}
    for k = math.max(1, #list - n + 1), #list do out[#out + 1] = list[k] end
    return out
end

-- matches put together by key(m) = 1..n
local function group(list, n, key)
    local out = {}
    for k = 1, n do out[k] = {} end
    for _, m in ipairs(list) do
        local k = key(m)
        if out[k] then out[k][#out[k] + 1] = m end
    end
    for k = 1, n do out[k] = count(out[k]) end
    return out
end

-- ------------------------------------------------------------------
-- writing numbers
-- ------------------------------------------------------------------
local function per(a, b, form) return b > 0 and string.format(form or "%.1f", a / b) or "-" end
local function percent(a, b) return b > 0 and math.floor(a * 100 / b + 0.5) .. "%" or "-" end
local function duration(s)
    if s <= 0 then return "-" end
    local h, m = math.floor(s / 3600), math.floor(s % 3600 / 60)
    if h > 0 then return h .. "H " .. string.format("%02d", m) .. "M" end
    return m .. "M " .. string.format("%02d", math.floor(s % 60)) .. "S"
end
local function when(t) local s = "-"; pcall(function() s = os.date("%d/%m  %H:%M", t) end); return s end

-- ------------------------------------------------------------------
-- parts shared by the pages. C = { U, D, X (shared of the RANKED tab), K, period, list, s }
-- ------------------------------------------------------------------
local PERIODS = { { "season", "SEASON", 156 }, { "all", "ALL", 116 }, { "last", "LAST 20", 164 }, { "today", "TODAY", 156 } }
local VIEWS = { { "stats", "SUMMARY", 176 }, { "stats_matches", "MATCHES", 176 }, { "stats_charts", "CHARTS", 196 },
    { "stats_break", "BREAKDOWN", 186 }, { "stats_records", "RECORDS", 176 } }

local function signed(C, n) return (n > 0 and "+" or "") .. C.K.num(n) end
local function tone(C, n) return n > 0 and C.K.GREEN or (n < 0 and C.K.RED or C.K.SOFT) end

local function pick(C, period)
    C.period = period
    local h = C.D.history
    C.list = period == "season" and C.D.seasonHistory or (period == "today" and C.D.today or (period == "last" and last(h, 20) or h))
    C.s = count(C.list)
    C.version = (C.version or 0) + 1
end

-- a page of the stats with its two rows of buttons; paint(animate) fills it
local function page(C, name, paint)
    local U, K = C.U, C.K
    local p = U.newPage(name)
    if C.first then p.art, p.bg, p.nav = C.first.art, C.first.bg, "stats"
    else
        C.first = p
        U.backdrop(p.g, "menu_keyart_quickplay_layer_00", { left = 0.95, flat = 0.62, floor = 380, dark = 0.9 })
    end
    local function chip(x, w, label, on, action)
        local body = U.slant(p.g, x, 184, w, 36, on and K.RED or K.TILE2)
        local text = U.text(p.g, T(label), x + 10, 193, w - 20, 16, { a = "c", c = on and K.WHITE or K.SOFT })
        local chip = { on = on }
        function chip.light(now) chip.on = now; body.tint(now and K.RED or K.TILE2, 100); U.tint(text, now and K.WHITE or K.SOFT, 100) end
        U.button(x + 4, 184, w - 8, 36, action, function(over) if not chip.on then body.tint(over and K.LINE or K.TILE2, 80) end end)
        return chip
    end
    local x = 50
    for _, v in ipairs(VIEWS) do
        chip(x, v[3], v[2], v[1] == name, function() if v[1] ~= name and not U.busy then U.show(v[1], true) end end)
        x = x + v[3] - 3
    end
    local chips = {}
    x = 1872
    for k = #PERIODS, 1, -1 do
        local d = PERIODS[k]
        x = x - d[3] + 3
        chips[k] = chip(x, d[3], d[2], C.period == d[1], function()
            if C.period == d[1] then return end
            pick(C, d[1])
            p.refresh(true)
        end)
    end
    local info = U.text(p.g, "", x - 260, 193, 240, 16, { a = "r", c = K.GREY })
    function p.refresh(animate)
        p.version = C.version
        for k, d in ipairs(PERIODS) do if chips[k].on ~= (C.period == d[1]) then chips[k].light(C.period == d[1]) end end
        U.set(info, C.s.n == 0 and T("NO MATCH YET") or T("%s MATCHES", K.num(C.s.n)))
        paint(animate, animate and 0 or 120)
    end
    p.show = function(base)
        if p.version ~= C.version then p.refresh(false) end
        if p.play then p.play(base + 120) end
    end
    return p
end

local function panel(C, g, x, y, w, h, title)
    C.U.box(g, x, y, w, h, C.K.TILE, 0.94)
    C.U.box(g, x, y, w, 3, C.U.accent, 1)
    if title then C.U.section(g, T(title), x + 16, y + 16) end
end

-- ------------------------------------------------------------------
-- SUMMARY
-- ------------------------------------------------------------------
-- big numbers: label, text(s), value compared with the last 10 matches, its format
local HERO = {
    { "K/D", function(s) return per(s.kills, s.n > 0 and math.max(1, s.deaths) or 0, "%.2f") end, function(s) return s.kills / math.max(1, s.deaths) end, "%.2f" },
    { "WIN RATE", function(s) return percent(s.wins, s.n) end, function(s) return s.wins * 100 / math.max(1, s.n) end, "%.0f%%" },
    { "KILLS / MATCH", function(s) return per(s.kills, s.n) end, function(s) return s.kills / math.max(1, s.n) end, "%.1f" },
    { "SR / MATCH", function(s) return per(s.net, s.n, "%.0f") end, function(s) return s.net / math.max(1, s.n) end, "%.0f" },
    { "PLAYTIME", function(s) return duration(s.seconds) end },
}
local COLUMNS = {
    { "COMBAT", {
        { "KILLS", function(s, C) return C.K.num(s.kills) end }, { "DEATHS", function(s, C) return C.K.num(s.deaths) end },
        { "BEST MATCH", function(s) return s.bestK end, "GOLD" }, { "DEATHS / MATCH", function(s) return per(s.deaths, s.n) end },
        { "KILLS / MINUTE", function(s) return per(s.timedKills * 60, s.seconds, "%.2f") end },
        { "KNOCKS / MATCH", function(s) return per(s.knocks, s.detailed) end }, { "ASSISTS / MATCH", function(s) return per(s.assists, s.detailed) end },
        { "DAMAGE / MATCH", function(s, C) return s.hurt > 0 and C.K.num(s.damage / s.hurt) or "-" end },
        { "MATCHES WITH 20+ KILLS", function(s) return s.big end }, { "MATCHES WITHOUT DEATH", function(s) return s.clean end } } },
    { "RESULTS", {
        { "MATCHES", function(s, C) return C.K.num(s.n) end }, { "WINS", function(s, C) return C.K.num(s.wins) end, "GREEN" },
        { "LOSSES", function(s, C) return C.K.num(s.n - s.wins) end, "RED" }, { "WIN STREAK NOW", function(_, C) return C.D.streak end },
        { "BEST STREAK", function(s, C) return C.period == "all" and math.max(s.bestRun, C.D.bestStreak) or s.bestRun end, "GOLD" },
        { "AVERAGE PLACE", function(s) return per(s.places, s.placed) end }, { "TOP 1", function(s) return s.placed > 0 and s.top1 or "-" end, "GOLD" },
        { "TOP 3", function(s) return s.placed > 0 and s.top3 or "-" end }, { "TOP 1 RATE", function(s) return percent(s.top1, s.placed) end },
        { "TOP 3 RATE", function(s) return percent(s.top3, s.placed) end } } },
    { "SR", {
        { "SR NOW", function(_, C) return C.K.num(C.D.p.sr) end }, { "BEST SR", function(_, C) return C.K.num(C.D.p.best) end, "GOLD" },
        { "NET SR", function(s, C) return signed(C, s.net) end, function(s, C) return tone(C, s.net) end },
        { "SR WON", function(s, C) return "+" .. C.K.num(s.won) end, "GREEN" }, { "SR LOST", function(s, C) return C.K.num(-s.lost) end, "RED" },
        { "SR / HOUR", function(s) return per(s.net * 3600, s.seconds, "%.0f") end }, { "BIGGEST GAIN", function(s, C) return "+" .. C.K.num(s.up) end },
        { "BIGGEST LOSS", function(s, C) return C.K.num(s.down) end },
        { "NEXT RANK", function(_, C) return C.D.nextStep and C.X.stepLabel(C.D.nextStep) or "-" end },
        { "SR TO GO", function(_, C) return C.D.nextStep and C.K.num(math.max(0, C.D.nextStep.from - C.D.p.sr)) or "-" end } } },
    { "TIME AND RP", {
        { "AVERAGE MATCH", function(s) return s.timed > 0 and duration(s.seconds / s.timed) or "-" end }, { "LONGEST MATCH", function(s) return duration(s.longest) end },
        { "DAYS PLAYED", function(s) return s.days end }, { "MATCHES / DAY", function(s) return per(s.n, s.days) end },
        { "PLAYTIME / DAY", function(s) return s.days > 0 and duration(s.seconds / s.days) or "-" end }, { "RP NOW", function(_, C) return C.K.num(C.K.readRP()) end, "GOLD" },
        { "RP WON", function(s, C) return C.K.num(s.rp) end }, { "RP / MATCH", function(s) return per(s.rp, s.n, "%.0f") end },
        { "RP / HOUR", function(s) return per(s.rp * 3600, s.seconds, "%.0f") end }, { "BEST RP IN A MATCH", function(s, C) return C.K.num(s.bestRP) end } } },
}

local function pageSummary(C)
    local U, K = C.U, C.K
    local hero, cells, bars, blocks = {}, {}, {}, {}
    local formText, formSR
    local p
    p = page(C, "stats", function(animate, base)
        local s, ten = C.s, count(last(C.list, 10))
        for k, h in ipairs(HERO) do
            U.set(hero[k].value, h[2](s))
            -- the last 10 matches against the whole period (not shown when they are the same)
            local a, b = h[3] and h[3](ten), h[3] and h[3](s)
            local show = h[3] and s.n > 12
            U.set(hero[k].trend, show and T("LAST 10: %s", string.format(h[4], a)) or "", show and tone(C, math.floor((a - b) * 100 + 0.5)) or K.GREY)
        end
        for _, c in ipairs(cells) do
            local color = c.color
            if type(color) == "function" then color = color(s, C) end
            U.set(c.el, c.fn(s, C), K[color or ""] or (type(color) == "number" and color) or K.WHITE)
        end
        -- SR of the last 30 matches: up = won, down = lost
        local list, top = last(C.list, 30), 1
        for _, m in ipairs(list) do top = math.max(top, math.abs(m.delta)) end
        for k, b in ipairs(bars) do
            local m = list[k]
            b.h = m and math.max(3, 82 * math.abs(m.delta) / top) or 0
            b.up = m and m.delta > 0
            U.fade(b.el, m and 1 or 0)
            if m then U.tint(b.el, b.up and K.GREEN or K.RED) end
        end
        local wins, sr, form = 0, 0, last(C.list, 10)
        for k, b in ipairs(blocks) do
            local m = form[k]
            b.body.tint(m and (m.delta > 0 and K.GREEN or K.RED) or K.TILE2)
            U.set(b.text, m and m.kills or "", m and K.INK or K.GREY)
            if m then sr = sr + m.delta; if m.delta > 0 then wins = wins + 1 end end
        end
        U.set(formText, #form > 0 and T("%s WINS, %s LOSSES", wins, #form - wins) or T("NO MATCH YET"))
        U.set(formSR, #form > 0 and (signed(C, sr) .. " SR") or "", tone(C, sr))
        if animate then p.play(base) end
    end)
    for k, h in ipairs(HERO) do
        local x, w = 50 + (k - 1) * 366, 356
        local g = U.card(x)
        U.slant(g, x, 236, w, 104, K.TILE)
        U.slant(g, x, 334, w - 26, 6, k == 5 and K.LINE or U.accent)
        hero[k] = { value = U.text(g, "", x + 40, 248, w - 70, 44), trend = U.text(g, "", x + 160, 306, w - 178, 14, { a = "r" }) }
        U.text(g, T(h[1]), x + 32, 306, 210, 15, { c = K.GREY })
    end
    for c, col in ipairs(COLUMNS) do
        local x, w = 50 + (c - 1) * 458, 446
        local g = U.card(x)
        panel(C, g, x, 356, w, 454, col[1])
        for r, item in ipairs(col[2]) do
            local y = 402 + (r - 1) * 40
            if r % 2 == 1 then U.box(g, x + 8, y, w - 16, 38, K.TILE2, 0.55) end
            U.text(g, T(item[1]), x + 22, y + 10, 262, 16, { c = K.SOFT })
            cells[#cells + 1] = { el = U.text(g, "", x + 250, y + 7, 178, 21, { a = "r" }), fn = item[2], color = item[3] }
        end
    end
    local g = U.card(60)
    panel(C, g, 50, 822, 1236, 238, "SR OF THE LAST 30 MATCHES")
    U.box(g, 70, 958, 1196, 1, K.LINE, 1)
    for k = 1, 30 do bars[k] = { x = 74 + (k - 1) * 39.8, el = U.box(g, 74 + (k - 1) * 39.8, 958, 30, 1, K.GREEN, 0), h = 0 } end
    local f = U.card(1300)
    panel(C, f, 1298, 822, 572, 238, "LAST 10 MATCHES (KILLS)")
    for k = 1, 10 do
        local x = 1316 + (k - 1) * 53
        blocks[k] = { body = U.slant(f, x, 880, 58, 58, K.TILE2), text = U.text(f, "", x + 6, 898, 46, 20, { a = "c" }) }
    end
    formText = U.text(f, "", 1320, 966, 520, 24)
    formSR = U.text(f, "", 1320, 1004, 520, 30)
    -- the bars rise (or fall) from the line
    function p.play(base)
        for k, b in ipairs(bars) do
            if b.h > 0 then
                U.move(b.el, b.x, 958, 30, 1)
                U.grow(b.el, base + k * 12, 420, b.x, b.up and 958 - b.h or 958, 30, b.h, K.E.quart, "page")
            end
        end
    end
    return p
end

-- ------------------------------------------------------------------
-- MATCHES
-- ------------------------------------------------------------------
local DETAILS = {
    { "KILLS", function(m) return m.kills end, function(s) return s.kills, s.n end, "%.1f", 1 },
    { "DEATHS", function(m) return m.deaths end, function(s) return s.deaths, s.n end, "%.1f", -1 },
    { "K/D", function(m) return kd(m) end, function(s) return s.kills, math.max(1, s.deaths) end, "%.2f", 1, "%.2f" },
    { "KNOCKS", function(m) return m.knocks end, function(s) return s.knocks, s.detailed end, "%.1f", 1 },
    { "ASSISTS", function(m) return m.assists end, function(s) return s.assists, s.detailed end, "%.1f", 1 },
    { "DAMAGE", function(m) return m.damage end, function(s) return s.damage, s.hurt end, "%.0f", 1 },
    { "KILLS / MINUTE", function(m) return m.seconds > 0 and m.kills * 60 / m.seconds or nil end, function(s) return s.timedKills * 60, s.seconds end, "%.2f", 1, "%.2f" },
    { "RP WON", function(m) return m.rp end, function(s) return s.rp, s.n end, "%.0f", 1 },
}
local ROWS = 11

local function pageMatches(C)
    local U, K, X = C.U, C.K, C.X
    local rows, V = {}, { page = 1, pages = 1, at = 1 }
    local pageText
    local function shield(el, sr, cx, cy, size) U.shield(nil, X.rankIndex(sr), cx, cy, size, 1, el) end
    -- the match on the right, each number against the average of the period
    local function details()
        local m = C.list[#C.list - V.at + 1]
        U.set(V.title, m and when(m.time) or "-")
        U.set(V.map, m and T(mapOf(m)) or T("NO MATCH YET"))
        U.set(V.result, m and T(m.delta > 0 and "WIN" or "LOSS") or "", m and tone(C, m.delta))
        U.set(V.delta, m and (signed(C, m.delta) .. " SR") or "", m and tone(C, m.delta))
        local before = m and math.max(0, m.sr - m.delta)
        U.fade(V.from, m and 1 or 0); U.fade(V.to, m and 1 or 0)
        if m then shield(V.from, before, 1396, 452, 84); shield(V.to, m.sr, 1636, 452, 84) end
        U.set(V.fromText, m and K.num(before) or ""); U.set(V.toText, m and K.num(m.sr) or "")
        U.set(V.place, m and (m.place and ("#" .. m.place) or "-") or "-", m and m.place == 1 and K.GOLD or K.WHITE)
        U.set(V.time, m and duration(m.seconds) or "-")
        for k, d in ipairs(DETAILS) do
            local v = m and d[2](m)
            local a, b = d[3](C.s)
            local avg = b > 0 and a / b or nil
            local better = v and avg and (v - avg) * d[5] or 0
            U.set(V.values[k], v and (d[6] and string.format(d[6], v) or K.num(v)) or "-", v and tone(C, math.floor(better * 100 + 0.5)) or K.GREY)
            U.set(V.averages[k], avg and string.format(d[4], avg) or "-")
        end
    end
    local function paint(animate)
        V.pages = math.max(1, math.ceil(#C.list / ROWS))
        V.page = math.max(1, math.min(V.pages, V.page))
        for k, r in ipairs(rows) do
            local n = (V.page - 1) * ROWS + k                -- newest first
            local m = C.list[#C.list - n + 1]
            r.n = m and n or nil
            r.b.enable(m ~= nil)
            if m then
                r.body.tint(n == V.at and K.LINE or K.TILE)
                r.edge.tint(m.delta > 0 and K.GREEN or K.RED)
                U.set(r.date, when(m.time)); U.set(r.map, T(mapOf(m)))
                U.set(r.place, m.place and ("#" .. m.place) or "-", m.place == 1 and K.GOLD or K.WHITE)
                U.set(r.kills, m.kills); U.set(r.deaths, m.deaths); U.set(r.kd, string.format("%.2f", kd(m)))
                U.set(r.time, m.seconds > 0 and math.floor(m.seconds / 60 + 0.5) .. "M" or "-"); U.set(r.rp, K.num(m.rp))
                U.set(r.delta, signed(C, m.delta), tone(C, m.delta)); U.set(r.sr, K.num(m.sr), X.RANKS[X.rankIndex(m.sr)].color)
                shield(r.shield, m.sr, 1130, r.y + 27, 42)
                if animate then U.enter(r.g, k * 18, 260, 50, 0, nil, "rows") else U.fade(r.g, 1) end
            else U.fade(r.g, 0) end
        end
        U.set(pageText, T("PAGE %s / %s", V.page, V.pages))
        details()
    end
    local p = page(C, "stats_matches", function(animate) V.page, V.at = 1, 1; U.drop("rows"); paint(animate) end)
    local h = U.card(60)
    for _, c in ipairs({ { "WHEN", 90, 150, "l" }, { "MAP", 250, 160, "l" }, { "PLACE", 424, 84, "r" }, { "KILLS", 516, 84, "r" }, { "DEATHS", 604, 84, "r" },
        { "K/D", 692, 84, "r" }, { "TIME", 780, 84, "r" }, { "RP", 868, 84, "r" }, { "SR CHANGE", 956, 130, "r" }, { "SR", 1150, 116, "r" } }) do
        U.text(h, TS(c[1]), c[2], 242, c[3], 13, { c = K.GREY, a = c[4] })
    end
    for k = 1, ROWS do
        local y = 266 + (k - 1) * 64
        local g = U.card(k * 24)
        local r = { g = g, y = y }
        r.body = U.slant(g, 50, y, 1236, 56, K.TILE)
        r.edge = U.stroke(g, 50, y, 56, 8, K.GREEN)
        local function cell(x, w, a, size, c) return U.text(g, "", x, y + (56 - size) / 2 - 2, w, size, { a = a, c = c }) end
        r.date, r.map = cell(90, 150, "l", 17), cell(250, 166, "l", 15, K.SOFT)
        r.place, r.kills, r.deaths, r.kd = cell(424, 84, "r", 19), cell(516, 84, "r", 22), cell(604, 84, "r", 19), cell(692, 84, "r", 19)
        r.time, r.rp, r.delta = cell(780, 84, "r", 17, K.SOFT), cell(868, 84, "r", 17, K.SOFT), cell(956, 130, "r", 24)
        r.shield = U.pic(g, nil, 1110, y, 42, 42)
        r.sr = cell(1150, 116, "r", 21)
        r.b = U.button(66, y, 1204, 56, function() if r.n then V.at = r.n; paint(false) end end,
            function(over) if r.n and r.n ~= V.at then r.body.tint(over and K.TILE2 or K.TILE, 80) end end)
        rows[k] = r
    end
    local f = U.card(60, 0, 24)
    local function go(n) V.page = n; U.drop("rows"); paint(true) end
    U.sbutton(f, 50, 986, 170, 46, T("< PREV"), { size = 17 }, function() if V.page > 1 then go(V.page - 1) end end)
    U.sbutton(f, 216, 986, 170, 46, T("NEXT >"), { size = 17 }, function() if V.page < V.pages then go(V.page + 1) end end)
    pageText = U.text(f, "", 410, 999, 260, 18, { c = K.SOFT })
    local g = U.card(1300)
    panel(C, g, 1298, 236, 572, 824)
    V.title = U.text(g, "", 1322, 256, 300, 24); V.map = U.text(g, "", 1322, 288, 330, 17, { c = K.SOFT })
    V.result = U.text(g, "", 1600, 256, 246, 22, { a = "r" }); V.delta = U.text(g, "", 1560, 286, 286, 34, { a = "r" })
    U.text(g, T("PLACE"), 1322, 334, 120, 14, { c = K.GREY }); V.place = U.text(g, "", 1322, 352, 130, 28)
    U.text(g, T("TIME"), 1460, 334, 120, 14, { c = K.GREY }); V.time = U.text(g, "", 1460, 352, 260, 28)
    U.box(g, 1322, 398, 524, 1, K.LINE, 1)
    V.from, V.to = U.pic(g, nil, 1354, 410, 84, 84), U.pic(g, nil, 1594, 410, 84, 84)
    V.fromText = U.text(g, "", 1450, 440, 110, 23, { c = K.SOFT }); V.toText = U.text(g, "", 1690, 440, 150, 27)
    U.stroke(g, 1562, 436, 32, 5, U.accent)
    U.text(g, T("THIS MATCH"), 1560, 514, 140, 13, { c = K.GREY, a = "r" }); U.text(g, T("AVERAGE"), 1716, 514, 130, 13, { c = K.GREY, a = "r" })
    V.values, V.averages = {}, {}
    for k, d in ipairs(DETAILS) do
        local y = 536 + (k - 1) * 62
        if k % 2 == 1 then U.box(g, 1308, y, 552, 58, K.TILE2, 0.55) end
        U.text(g, T(d[1]), 1326, y + 19, 240, 17, { c = K.SOFT })
        V.values[k] = U.text(g, "", 1550, y + 14, 150, 25, { a = "r" })
        V.averages[k] = U.text(g, "", 1716, y + 18, 130, 18, { a = "r", c = K.GREY })
    end
    return p
end

-- ------------------------------------------------------------------
-- CHARTS
-- ------------------------------------------------------------------
-- returns { set(values, colors, labels), play(base) }; `many` = most bars it can show
local function chart(C, title, x, y, w, h, many, named)
    local U, K = C.U, C.K
    local g = U.card(x + (y > 400 and 200 or 0))
    panel(C, g, x, y, w, h, title)
    local top, bottom = y + 74, y + h - (named and 40 or 18)
    for k = 0, 2 do U.box(g, x + 20, bottom - (bottom - top) * k / 2, w - 40, 1, K.LINE, 1) end
    local peak = U.text(g, "", x + w - 240, y + 20, 220, 16, { c = K.GREY, a = "r" })
    local bars, H = {}, {}
    for k = 1, many do
        bars[k] = { el = U.box(g, x + 20, bottom, 1, 1, K.RED, 0), h = 0 }
        if named then
            bars[k].name = U.text(g, "", x, bottom + 10, 10, 13, { c = K.GREY, a = "c" })
            bars[k].value = U.text(g, "", x, bottom, 10, 14, { a = "c" })
        end
    end
    function H.set(values, colors, labels, low)
        low = low or 0
        local max, step = low + 1, (w - 40) / math.max(1, #values)
        for _, v in ipairs(values) do max = math.max(max, v) end
        U.set(peak, #values > 0 and (low > 0 and T("FROM %s TO %s", K.num(low), K.num(max)) or T("MAX: %s", K.num(max))) or T("NO MATCH YET"))
        for k, b in ipairs(bars) do
            local v = values[k]
            U.fade(b.el, v and 1 or 0)
            b.h = v and math.max(2, (bottom - top) * (v - low) / (max - low)) or 0
            if v then
                b.w = math.min(74, step * 0.7)
                b.x = x + 20 + step * (k - 0.5) - b.w / 2
                U.tint(b.el, colors[k])
                U.move(b.el, b.x, bottom - b.h, b.w, b.h)
            end
            if named then
                U.set(b.name, v and labels[k] or ""); U.set(b.value, v and v > 0 and K.num(v) or "")
                if v then
                    U.move(b.name, b.x - 30, bottom + 10, b.w + 60, 19)
                    U.move(b.value, b.x - 20, bottom - b.h - 22, b.w + 40, 20)
                end
            end
        end
    end
    function H.play(base)
        for k, b in ipairs(bars) do
            if b.h > 0 then
                U.move(b.el, b.x, bottom - 1, b.w, 1)
                U.grow(b.el, base + k * 9, 440, b.x, bottom - b.h, b.w, b.h, K.E.quart, "page")
            end
        end
    end
    return H
end

local function pageCharts(C)
    local K, X = C.K, C.X
    local all = {}
    local STEPS = { 0, 5, 10, 15, 20, 30, 40, 50, 60 }
    local p
    p = page(C, "stats_charts", function(animate, base)
        local a, b, list, min, max = { {}, {} }, { {}, {} }, last(C.list, 40), nil, 0
        for k, m in ipairs(list) do
            a[1][k], a[2][k] = math.max(0, m.sr), X.RANKS[X.rankIndex(m.sr)].color
            min, max = math.min(min or a[1][k], a[1][k]), math.max(max, a[1][k])
            b[1][k], b[2][k] = m.kills, m.delta > 0 and K.GREEN or K.RED
        end
        -- (the SR chart starts a little under the lowest one, else nothing seems to move)
        all[1].set(a[1], a[2], nil, math.max(0, math.floor(((min or 0) - (max - (min or 0)) * 0.15) / 10) * 10)); all[2].set(b[1], b[2])
        -- how many matches ended with that many kills
        local n, colors, names = {}, {}, {}
        for k, from in ipairs(STEPS) do
            n[k], colors[k] = 0, k >= 7 and K.GOLD or C.U.accent
            names[k] = STEPS[k + 1] and (from .. "-" .. (STEPS[k + 1] - 1)) or (from .. "+")
        end
        for _, m in ipairs(C.list) do
            for k = #STEPS, 1, -1 do if m.kills >= STEPS[k] then n[k] = n[k] + 1; break end end
        end
        all[3].set(C.s.n > 0 and n or {}, colors, names)
        local v, c, l = {}, {}, {}
        for k = 13, 0, -1 do
            local d, s = C.D.day - k, 0
            for _, m in ipairs(C.D.history) do if math.floor(m.time / 86400) == d then s = s + m.seconds end end
            v[#v + 1], c[#c + 1] = math.floor(s / 60 + 0.5), k == 0 and K.GOLD or C.D.rank.color
            local name = T("TODAY")
            if k > 0 then name = ""; pcall(function() name = os.date("%d/%m", d * 86400 + 43200) end) end
            l[#l + 1] = name
        end
        all[4].set(v, c, l)
        if animate then p.play(base) end
    end)
    all[1] = chart(C, "SR AFTER EACH MATCH (LAST 40)", 50, 236, 904, 404, 40)
    all[2] = chart(C, "KILLS (LAST 40, GREEN = WIN)", 966, 236, 904, 404, 40)
    all[3] = chart(C, "KILLS PER MATCH: HOW OFTEN", 50, 656, 904, 404, #STEPS, true)
    all[4] = chart(C, "MINUTES PLAYED, LAST 14 DAYS", 966, 656, 904, 404, 14, true)
    function p.play(base) for k, h in ipairs(all) do h.play(base + (k - 1) * 40) end end
    return p
end

-- ------------------------------------------------------------------
-- BREAKDOWN
-- ------------------------------------------------------------------
-- a table: names (with colours), then paint(groups)
local function board(C, title, x, y, rh, names, colors)
    local U, K = C.U, C.K
    local w, g = 904, U.card(x + (y > 400 and 200 or 0))
    panel(C, g, x, y, w, 62 + #names * rh, title)
    for _, c in ipairs({ { "MATCHES", 300 }, { "WINS", 420 }, { "KILLS / MATCH", 550 }, { "K/D", 660 }, { "SR / MATCH", 776 }, { "TIME", 886 } }) do
        U.text(g, TS(c[1]), x + c[2] - 116, y + 26, 116, 13, { c = K.GREY, a = "r" })
    end
    local rows = {}
    for k, name in ipairs(names) do
        local ry, ty = y + 54 + (k - 1) * rh, y + 54 + (k - 1) * rh + math.floor(rh / 2) - 12
        if k % 2 == 1 then U.box(g, x + 8, ry, w - 16, rh - 2, K.TILE2, 0.55) end
        U.box(g, x + 8, ry, 5, rh - 2, colors[k] or U.accent, 1)
        U.text(g, T(name), x + 28, ty, 200, 18, { c = colors[k] or K.WHITE })
        local r = {}
        for n, cx in ipairs({ 300, 420, 550, 660, 776, 886 }) do r[n] = U.text(g, "", x + cx - 100, ty, 100, 19, { a = "r" }) end
        rows[k] = r
    end
    return function(list)
        for k, r in ipairs(rows) do
            local s = list[k]
            local dim = s.n == 0 and K.DIM or nil
            U.set(r[1], s.n > 0 and s.n or "-", dim or K.WHITE)
            U.set(r[2], percent(s.wins, s.n), dim or (s.wins * 2 >= s.n and K.GREEN or K.RED))
            U.set(r[3], per(s.kills, s.n), dim or K.WHITE)
            U.set(r[4], s.n > 0 and per(s.kills, math.max(1, s.deaths), "%.2f") or "-", dim or K.WHITE)
            U.set(r[5], s.n > 0 and signed(C, math.floor(s.net / s.n + 0.5)) or "-", dim or tone(C, s.net))
            U.set(r[6], duration(s.seconds), dim or K.SOFT)
        end
    end
end

local MAPS = { "REBIRTH ISLAND", "VONDEL", "FORTUNE'S KEEP", "HELLSPAWN" }
local HOURS = { "NIGHT (0-6H)", "MORNING (6-12H)", "AFTERNOON (12-18H)", "EVENING (18-24H)" }
local DAYS = { "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY", "SUNDAY" }

local function pageBreakdown(C)
    local X, t = C.X, {}
    local p = page(C, "stats_break", function()
        local list = C.list
        -- the rank a match was started in
        t[1](group(list, 8, function(m) return X.rankIndex(math.max(0, m.sr - m.delta)) end))
        t[2](group(list, 4, function(m) local name = mapOf(m); for k, v in ipairs(MAPS) do if v == name then return k end end return 0 end))
        t[3](group(list, 4, function(m) return math.floor(hourOf(m.time) / 6) + 1 end))
        t[4](group(list, 7, function(m) local _, d = hourOf(m.time); return (d + 5) % 7 + 1 end))
    end)
    local names, colors = {}, {}
    for k, r in ipairs(X.RANKS) do names[k], colors[k] = r.name, r.color end
    t[1] = board(C, "BY RANK", 50, 236, 57, names, colors)
    t[2] = board(C, "BY MAP", 50, 770, 57, MAPS, {})
    t[3] = board(C, "BY TIME", 966, 236, 62, HOURS, {})
    t[4] = board(C, "BY DAY", 966, 562, 62, DAYS, {})
    return p
end

-- ------------------------------------------------------------------
-- RECORDS
-- ------------------------------------------------------------------
local function best(list, value)
    local top, at
    for _, m in ipairs(list) do
        local v = value(m)
        if v and (not top or v > top) then top, at = v, m end
    end
    return top, at
end
local function bestDay(list, value)
    local sum, at, top, day = {}, {}, nil, nil
    for _, m in ipairs(list) do
        local d = dayOf(m.time)
        sum[d], at[d] = (sum[d] or 0) + value(m), m
        if not top or sum[d] >= top then top, day = sum[d], m end
    end
    -- (a day can end lower than it was: look again at the totals)
    top = nil
    for d, v in pairs(sum) do if not top or v > top then top, day = v, at[d] end end
    return top, day
end
local RECORDS = {
    { "MOST KILLS", function(l) return best(l, function(m) return m.kills end) end },
    { "BEST K/D (10+ KILLS)", function(l) return best(l, function(m) return m.kills >= 10 and kd(m) or nil end) end, "%.2f" },
    { "BIGGEST GAIN", function(l) return best(l, function(m) return m.delta > 0 and m.delta or nil end) end, "+SR" },
    { "MOST DAMAGE", function(l) return best(l, function(m) return m.damage end) end },
    { "HIGHEST SR", function(l) return best(l, function(m) return m.sr end) end, "SR" },
    { "BEST RP IN A MATCH", function(l) return best(l, function(m) return m.rp > 0 and m.rp or nil end) end, "RP" },
    { "LONGEST MATCH", function(l) return best(l, function(m) return m.seconds > 0 and m.seconds or nil end) end, "time" },
    { "BEST KILLS / MINUTE", function(l) return best(l, function(m) return m.seconds > 120 and m.kills * 60 / m.seconds or nil end) end, "%.2f" },
    { "MOST MATCHES IN A DAY", function(l) return bestDay(l, function() return 1 end) end, nil, true },
    { "MOST KILLS IN A DAY", function(l) return bestDay(l, function(m) return m.kills end) end, nil, true },
    { "MOST SR IN A DAY", function(l) return bestDay(l, function(m) return m.delta end) end, "+SR", true },
    { "BEST STREAK", nil },
}

local function pageRecords(C)
    local U, K, X = C.U, C.K, C.X
    local tiles, rows = {}, {}
    local p = page(C, "stats_records", function()
        for k, r in ipairs(RECORDS) do
            local v, m
            if r[2] then v, m = r[2](C.list)
            elseif C.s.n > 0 then v = C.period == "all" and math.max(C.s.bestRun, C.D.bestStreak) or C.s.bestRun end
            local f, str = r[3], "-"
            if v then
                if f == "time" then str = duration(v)
                elseif f == "+SR" then str = signed(C, v) .. " SR"
                elseif f == "SR" or f == "RP" then str = K.num(v) .. " " .. f
                elseif f then str = string.format(f, v)
                else str = K.num(v) end
            end
            U.set(tiles[k].value, str, v and K.WHITE or K.DIM)
            local day = "-"
            if m then pcall(function() day = os.date(r[4] and "%d/%m/%Y" or "%d/%m  %H:%M", m.time) end) end
            U.set(tiles[k].day, m and day or (v and r[2] == nil and T("WINS IN A ROW") or ""))
        end
        -- the ten matches with the most kills
        local order = {}
        for i, m in ipairs(C.list) do order[i] = m end
        table.sort(order, function(a, b)
            if a.kills ~= b.kills then return a.kills > b.kills end
            if a.deaths ~= b.deaths then return a.deaths < b.deaths end
            return a.time > b.time
        end)
        for k, r in ipairs(rows) do
            local m = order[k]
            U.set(r.kills, m and m.kills or "-", m and (K.MEDAL[k] or K.WHITE) or K.DIM)
            U.set(r.kd, m and string.format("%.2f", kd(m)) or "")
            U.set(r.date, m and when(m.time) or "")
            U.set(r.delta, m and signed(C, m.delta) or "", m and tone(C, m.delta))
            U.fade(r.shield, m and 1 or 0)
            if m then U.shield(nil, X.rankIndex(m.sr), 1838, r.y + 32, 44, 1, r.shield) end
        end
    end)
    for k, r in ipairs(RECORDS) do
        local x, y = 50 + (k - 1) % 3 * 414, 236 + math.floor((k - 1) / 3) * 208
        local g = U.card(x + y / 4)
        U.box(g, x, y, 402, 196, K.TILE, 0.94)
        U.box(g, x, y, 402, 3, k <= 3 and K.MEDAL[1] or U.accent, 1)
        U.pic(g, K.STAR, x + 350, y + 18, 32, 32, 0.8)
        tiles[k] = { value = U.text(g, "", x + 24, y + 66, 366, 46), day = U.text(g, "", x + 24, y + 146, 360, 17, { c = K.SOFT }) }
        U.text(g, T(r[1]), x + 24, y + 26, 322, 17, { c = K.GREY })
    end
    local g = U.card(1300)
    panel(C, g, 1298, 236, 572, 820, "TOP 10 MATCHES")
    for _, c in ipairs({ { "KILLS", 1356, 80 }, { "K/D", 1446, 80 }, { "WHEN", 1552, 150 }, { "SR CHANGE", 1690, 116 } }) do
        U.text(g, TS(c[1]), c[2], 284, c[3], 13, { c = K.GREY, a = c[1] == "WHEN" and "l" or "r" })
    end
    for k = 1, 10 do
        local y = 306 + (k - 1) * 74
        if k % 2 == 1 then U.box(g, 1308, y, 552, 70, K.TILE2, 0.55) end
        U.text(g, "#" .. k, 1322, y + 24, 60, 18, { c = K.MEDAL[k] or K.GREY })
        rows[k] = { y = y, kills = U.text(g, "", 1366, y + 18, 70, 28, { a = "r" }), kd = U.text(g, "", 1446, y + 24, 80, 18, { a = "r", c = K.SOFT }),
            date = U.text(g, "", 1552, y + 24, 150, 17, { c = K.SOFT }), delta = U.text(g, "", 1690, y + 22, 116, 21, { a = "r" }), shield = U.pic(g, nil, 1816, y, 44, 44) }
    end
    return p
end

-- ------------------------------------------------------------------
-- builds the five pages; X = state.shared of br95_ranked_post.lua
-- ------------------------------------------------------------------
function M.build(U, D, X)
    local C = { U = U, D = D, X = X, K = BR95UI }
    pick(C, #D.seasonHistory > 0 and "season" or "all")
    for _, make in ipairs({ pageSummary, pageMatches, pageCharts, pageBreakdown, pageRecords }) do make(C).refresh(false) end
end
