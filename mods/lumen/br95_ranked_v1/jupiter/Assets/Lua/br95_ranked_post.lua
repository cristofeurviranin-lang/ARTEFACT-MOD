-- BR95 Ranked V2 menu (0.7): RANKED tab of the Warzone lobby. Look, transitions and effects come
-- from br95_ranked_kit_post.lua; this file holds the data of the ranked mode and its pages:
-- OVERVIEW, QUESTS (3 a day), SEASON QUESTS (200), REWARDS (rank camos + division challenges),
-- STATS (br95_ranked_stats_post.lua), RANKING (local board of 200 to 5000 players), SETTINGS (bots, match, display,
-- season, rules), LANGUAGE. Data: br95_ranked.txt (br95_ranked.gscc), br95_ranked_history.txt
-- (one line per match, written by br95_ranked_hud_post.lua), br95_quests.txt, br95_rp.txt,
-- br95_settings.txt. If something is missing the tab is not added, the game keeps working.
-- Fully restart the game after changes.
if BR95RankedMenu then return end
local state = { installed = false }
BR95RankedMenu = state

local FILE = "jupiter/IO/br95_ranked.txt"
local HISTORY_FILE = "jupiter/IO/br95_ranked_history.txt"
local QUEST_FILE = "jupiter/IO/br95_quests.txt"
local RP_FILE = "jupiter/IO/br95_rp.txt"
local MENU = "BR95RankedMenu"

-- texts in the chosen language (br95_ranked_lang_post.lua); English without it
local function T(s, ...)
    local L = rawget(_G, "BR95RankedLang")
    if L and L.T then return L.T(s, ...) end
    if select("#", ...) > 0 then return string.format(s, ...) end
    return s
end

-- official divisions, must match br95_ranked.gsc (v11)
local RANKS = {
    { name = "BRONZE",     start = 0,     color = 0xCD7F32, cost = { 0, 0, 0 },        icon = "bronze" },
    { name = "SILVER",     start = 1000,  color = 0xC8C8C8, cost = { 10, 14, 18 },     icon = "silver" },
    { name = "GOLD",       start = 2000,  color = 0xE8C05A, cost = { 23, 28, 33 },     icon = "gold" },
    { name = "PLATINUM",   start = 3500,  color = 0x5FE0C8, cost = { 39, 45, 51 },     icon = "platinum" },
    { name = "DIAMOND",    start = 5000,  color = 0x4FA3FF, cost = { 60, 70, 80 },     icon = "diamond" },
    { name = "CRIMSON",    start = 8000,  color = 0xE0303A, cost = { 90, 100, 110 },  icon = "crimson" },
    { name = "IRIDESCENT", start = 12000, color = 0xC77DFF, cost = { 120, 295 },      icon = "iridescent" },
    { name = "TOP 250",    start = 17000, color = 0xF2C14E, cost = { 120, 295 },      icon = "top250" },
}
local IRIS, TOP = 7, 8
local ROMAN = { "I", "II", "III" }

local SR_ICON = "iw9_ui_icon_leagueplay_skill_rating"
local STAR_ICON = "iw9_ui_icon_leagueplay_star_filled"

-- ------------------------------------------------------------------
-- files, settings (also read by br95_ranked.gscc) and 3-week seasons
-- ------------------------------------------------------------------
local SETTINGS_FILE = "jupiter/IO/br95_settings.txt"
local SEASON_FILE = "jupiter/IO/br95_season.txt"
local BOARD_SIZES = { 200, 500, 1000, 2000, 3000, 5000 }

local function readText(path)
    local text
    pcall(function()
        local f = io.open(path, "r")
        if f then text = f:read("*a"); f:close() end
    end)
    return text
end

-- banned by the world ranking's anti-cheat (br95_wr_ban.txt, written by the launcher's sync)
local function isBanned()
    return (readText("jupiter/IO/br95_wr_ban.txt") or ""):match("^BR95WX1|1|") ~= nil
end

local function writeText(path, text)
    local ok = pcall(function()
        local f = io.open(path, "w")
        if not f then error("open") end
        f:write(text); f:close()
    end)
    return ok
end

-- ranked: 1 on / 0 off, spawnmsg: rank message at spawn, anim: animated
-- colors, speed: 1 slow / 2 normal / 3 fast, board: players in the RANKING page
-- botlvl: bot level 1 recruit / 2 easy / 3 normal / 4 hard / 5 extreme (aim, reaction and
-- damage; botdmg is the old damage setting, kept in the file), zone: 1 90 m / 2 105 m / 3 120 m / 4 150 m
-- (copied to br95_bots.txt, read by br95_smart_bots.gscc at the start of a match)
local function loadSettings()
    local s = { ranked = 1, spawnmsg = 1, anim = 1, speed = 2, board = 1000, lang = 1, botdmg = 1, zone = 1, hud = 1, botlvl = 3 }
    local text = readText(SETTINGS_FILE)
    if text then
        for k, v in text:gmatch("(%a+)=(%d+)") do
            if s[k] ~= nil then s[k] = tonumber(v) end
        end
    end
    return s
end

local function saveSettings(s)
    writeText("jupiter/IO/br95_bots.txt", "BR95B1|lvl=" .. s.botlvl .. "|zone=" .. s.zone .. "|END")
    return writeText(SETTINGS_FILE, "BR95C1|ranked=" .. s.ranked .. "|spawnmsg=" .. s.spawnmsg
        .. "|anim=" .. s.anim .. "|speed=" .. s.speed .. "|board=" .. s.board .. "|lang=" .. s.lang
        .. "|botdmg=" .. s.botdmg .. "|zone=" .. s.zone .. "|hud=" .. s.hud .. "|botlvl=" .. s.botlvl .. "|END")
end

local function resetRanked()
    return writeText(FILE, "BR95R1|0|0|0|0|0|END")
end

-- seasons = time between two WIPES, same calendar for every player (UTC times):
--   06/11/2026 22:00 France: rank wipe (SR)
--   13/11/2026 02:00 France: general wipe (SR + RP)
--   rank wipes at 13:00 France (12:00 UTC in winter, 11:00 UTC in summer) on 22/11, 02/12,
--   12/12 and 22/12/2026, then one every 45 days (0.7): 05/02/2027, 22/03/2027, ...
-- Season 1 started at SEASON_EPOCH; each wipe passed = next season. The season file
-- keeps the number of the season the saved SR belongs to: another number = reset.
-- SAME CALENDAR in the ARTEFACT launcher (core.py, WorldSync.season_at): the online
-- ranking only shows the current season.
local SEASON_EPOCH = 1792613644
local WIPES = { { t = 1793998800 }, { t = 1794531600, rp = true } }
local WEEKLY_FROM = 1795348800           -- Sunday 22/11/2026 12:00 UTC (13:00 France)
-- the first SHORT_WIPES intervals were 10 days (already played: never change them, the
-- season number counts the wipes), the next ones are 45 days
local SHORT_WIPES, SHORT_EVERY, WIPE_EVERY = 3, 864000, 3888000

-- k-th regular wipe: 13:00 French time (summer time from the last Sunday of March
-- to the last Sunday of October, as in the EU)
local function weeklyWipe(k)
    local t = WEEKLY_FROM + math.min(k, SHORT_WIPES) * SHORT_EVERY + math.max(0, k - SHORT_WIPES) * WIPE_EVERY
    local d = os.date("!*t", t)
    local summer = (d.month > 3 and d.month < 10) or (d.month == 3 and d.day >= 25) or (d.month == 10 and d.day < 25)
    return summer and (t - 3600) or t
end

-- season of a time: number (1 + wipes passed), its start, the next wipe
local function seasonAt(now)
    local number, start, nextT = 1, SEASON_EPOCH, nil
    for _, w in ipairs(WIPES) do
        if now >= w.t then number, start = number + 1, w.t elseif not nextT then nextT = w.t end
    end
    local k = 0
    while not nextT do
        local t = weeklyWipe(k)
        if now >= t then number, start = number + 1, t else nextT = t end
        k = k + 1
    end
    return number, start, nextT
end

-- the next `count` wipes after `now`: { { t = time, rp = true for a general wipe }, ... }
-- (shared: wipe countdown of the ranked lobby, wipe calendar of the EVENTS tab)
local function nextWipes(now, count)
    local list = {}
    for _, w in ipairs(WIPES) do
        if w.t > now then list[#list + 1] = { t = w.t, rp = w.rp } end
    end
    local k = 0
    while #list < count do
        local t = weeklyWipe(k)
        if t > now then list[#list + 1] = { t = t } end
        k = k + 1
    end
    while #list > count do table.remove(list) end
    return list
end
state.nextWipes = nextWipes

local function checkSeason()
    local now = os.time()
    local number, start, nextT = seasonAt(now)
    local text = readText(SEASON_FILE)
    local stored = text and tonumber(text:match("^BR95S1|%d+|(%d+)"))
    if stored ~= number then
        writeText(SEASON_FILE, "BR95S1|" .. start .. "|" .. number .. "|END")
        if stored then
            resetRanked()
            -- a general wipe passed since the saved season: the RP go too
            for _, w in ipairs(WIPES) do
                local s = seasonAt(w.t)
                if w.rp and s > stored and s <= number then writeText(RP_FILE, "BR95P1|0|END") end
            end
            if DebugPrint then pcall(DebugPrint, "[BR95Ranked] new season " .. number .. ", SR reset") end
        end
    end
    -- once per season (br95_srfix.txt): the MP LEVEL mod (old 21-day calendar) reset the
    -- SR in a loop; the SR after the last match of this season (match history) comes back
    -- when the profile holds less. No match this season = nothing to give back.
    local fix = readText("jupiter/IO/br95_srfix.txt") or ""
    if not fix:match("^BR95X1|" .. number .. "|") then
        writeText("jupiter/IO/br95_srfix.txt", "BR95X1|" .. number .. "|END")
        local lastSR
        for line in (readText(HISTORY_FILE) or ""):gmatch("[^\n]+") do
            local t, sr = line:match("^H|(%d+)|(%-?%d+)|")
            if t and tonumber(t) >= start then lastSR = tonumber(sr) end
        end
        local sr, m, k, b, l = (readText(FILE) or ""):match("^BR95R1|(%-?%d+)|(%-?%d+)|(%-?%d+)|(%-?%d+)|(%-?%d+)|END")
        if lastSR and sr and tonumber(sr) < lastSR then
            writeText(FILE, "BR95R1|" .. lastSR .. "|" .. m .. "|" .. k .. "|" .. math.max(tonumber(b), lastSR) .. "|" .. l .. "|END")
            if DebugPrint then pcall(DebugPrint, "[BR95Ranked] SR given back: " .. lastSR) end
        end
    end
    return number, nextT - now, start
end

-- manual reset: SR back to 0 (the season number follows the shared calendar)
local function newSeason()
    local number = checkSeason()
    return resetRanked(), number
end

local function readProfile()
    local p = { sr = 0, matches = 0, kills = 0, best = 0, last = 0 }
    local text = readText(FILE)
    if text then
        local sr, m, k, b, l = text:match("^BR95R1|(%-?%d+)|(%-?%d+)|(%-?%d+)|(%-?%d+)|(%-?%d+)|END")
        if sr then
            p.sr, p.matches, p.kills, p.best, p.last = tonumber(sr), tonumber(m), tonumber(k), tonumber(b), tonumber(l)
        end
    end
    return p
end

local function saveProfile(p)
    return writeText(FILE, "BR95R1|" .. p.sr .. "|" .. p.matches .. "|" .. p.kills .. "|" .. p.best .. "|" .. p.last .. "|END")
end

local function readRP()
    local text = readText(RP_FILE)
    local rp = text and text:match("^BR95P1|(%d+)|END")
    return tonumber(rp) or 0
end

local function readStreak()
    local text = readText("jupiter/IO/br95_streak.txt")
    local s, b = 0, 0
    if text then
        local a1, a2 = text:match("^BR95W1|(%d+)|(%d+)|END")
        if a1 then s, b = tonumber(a1), tonumber(a2) end
    end
    return s, b
end

-- history: H|time|sr_after|delta|kills|deaths|seconds|rp|place|knocks|assists|damage|END, oldest
-- first (rp is missing on the first lines, the last four before 0.7 or when not known: nil)
local function readHistory()
    local list = {}
    local text = readText(HISTORY_FILE)
    if not text then return list end
    for line in text:gmatch("[^\n]+") do
        local f = {}
        for part in line:gmatch("[^|]+") do f[#f + 1] = part end
        if f[1] == "H" and #f >= 8 then
            list[#list + 1] = { time = tonumber(f[2]) or 0, sr = tonumber(f[3]) or 0, delta = tonumber(f[4]) or 0,
                kills = tonumber(f[5]) or 0, deaths = tonumber(f[6]) or 0, seconds = tonumber(f[7]) or 0,
                rp = (f[9] and tonumber(f[8])) or 0 }
            if #f >= 13 then
                local m = list[#list]
                local function known(v) v = tonumber(v); return v and v >= 0 and v or nil end
                m.place, m.knocks, m.assists, m.damage = known(f[9]), known(f[10]), known(f[11]), known(f[12])
                if m.place == 0 then m.place = nil end
            end
        end
    end
    return list
end

local function rankIndex(sr)
    local index = 1
    for i, r in ipairs(RANKS) do if sr >= r.start then index = i end end
    return index
end

local function font(text, size, bold)
    if FONTS and FONTS.GetFont then
        local f = bold and FONTS.PrimaryBold or FONTS.SecondaryRegular
        if f and f.File then pcall(text.SetFont, text, FONTS.GetFont(f.File)) end
    end
    if text.SetFontSize then pcall(text.SetFontSize, text, size) end
end

local function shieldName(idx, large)
    return "iw9_ui_icon_leagueplay_rank_0_" .. RANKS[idx].icon .. (large and "_large" or "")
end

local function tierOverlay(idx, tier)
    local data
    pcall(function() data = LeaguePlayUtils.GetSubdivisionData(idx, tier + 1) end)
    return data and data.tierOverlay
end

-- every division step in order: Bronze I .. Iridescent III, then Top 250
local function steps()
    local list = {}
    for i = 1, TOP - 1 do
        local size = (RANKS[i + 1].start - RANKS[i].start) / 3
        for t = 0, 2 do
            list[#list + 1] = { idx = i, tier = t, from = math.floor(RANKS[i].start + t * size) }
        end
    end
    list[#list + 1] = { idx = TOP, from = RANKS[TOP].start }
    return list
end

local function stepOf(list, sr)
    local n = 1
    for k, s in ipairs(list) do if sr >= s.from then n = k end end
    return n
end

local function stepLabel(s)
    return T(RANKS[s.idx].name) .. (s.tier and ("  " .. ROMAN[s.tier + 1]) or "")
end

-- share of players above you (fictional population), shown as TOP x %
local PERCENT = { { 0, 100 }, { 1000, 72 }, { 2000, 48 }, { 3500, 27 }, { 5000, 13 }, { 8000, 4.5 }, { 12000, 0.9 }, { 17000, 0.05 } }
local function topPercent(sr)
    for k = #PERCENT, 1, -1 do
        local a = PERCENT[k]
        if sr >= a[1] then
            local b = PERCENT[k + 1]
            if not b then return a[2] end
            return a[2] + (b[2] - a[2]) * (sr - a[1]) / (b[1] - a[1])
        end
    end
    return 100
end

local function percentText(sr)
    local v = topPercent(sr)
    if v >= 10 then return T("TOP %s", math.floor(v + 0.5) .. "%") end
    return T("TOP %s", string.format("%.1f", v) .. "%")
end

local function minutesText(seconds)
    local m = math.floor(seconds / 60)
    if m >= 60 then return math.floor(m / 60) .. "H " .. string.format("%02d", m % 60) .. "M" end
    return m .. "M"
end

-- ------------------------------------------------------------------
-- RANKING: the best players of the season (local), 200 to 5000 of them, the
-- same for a whole season, who climb a little after each of your matches.
-- The first 250 are the Top 250 (17000 SR and more).
-- ------------------------------------------------------------------
local TAG_A = { "Ghost", "Viper", "Nova", "Frost", "Rogue", "Hex", "Blaze", "Shadow", "Kairo", "Zyn",
    "Axel", "Onyx", "Raven", "Drift", "Echo", "Lynx", "Mako", "Nyx", "Orion", "Pulse", "Reaper", "Sable",
    "Talon", "Vex", "Wraith", "Zero", "Kilo", "Ash", "Bolt", "Cipher", "Havoc", "Jinx", "Krypt", "Lotus",
    "Mamba", "Nomad", "Phantom", "Quake", "Riot", "Saint", "Toxic", "Venom", "Wolf", "Xeno", "Yuki", "Zephyr",
    "Apex", "Bandit", "Cobra", "Dusk", "Ember", "Fury", "Glitch", "Hydra", "Ion", "Jet", "Karma", "Lucid" }
local TAG_B = { "", "TTV", "YT", "_fps", "x", "99", "OG", "Pro", "GG", "_wz", "SZN", "Main", "exe", "07",
    "Hz", "_", "Ace", "1", "LIVE", "Z" }

local function makeBoard(season, matches, player, playerSR, size)
    local seed = (season * 7919 + 17) % 2147483647
    local function rnd()
        seed = (seed * 16807) % 2147483647
        return seed / 2147483647
    end
    local board, used = {}, {}
    for n = 1, size do
        local name
        repeat
            name = TAG_A[math.floor(rnd() * #TAG_A) + 1] .. TAG_B[math.floor(rnd() * #TAG_B) + 1]
            if rnd() < ((n > 600) and 0.7 or 0.35) then name = name .. math.floor(rnd() * 900 + 10) end
        until not used[name]
        used[name] = true
        local climb = math.floor(matches * (8 + rnd() * 30))
        local sr
        if n <= 250 then
            sr = 17000 + math.floor(15500 * (1 - (n - 1) / 250) ^ 2.4) + math.floor(rnd() * 400) + climb
        else
            -- below the Top 250 the board goes down through every division to
            -- Bronze, whatever its size (for 5000: about half Platinum or better,
            -- the last fifth in Bronze)
            local frac = (n - 250) / math.max(1, size - 250)
            sr = math.floor(16990 * (1 - frac) ^ 1.8 * (0.97 + rnd() * 0.03) + climb * 0.3 * (1 - frac))
            sr = math.max(0, math.min(16990, sr))
        end
        board[n] = { name = name, sr = sr, kills = math.floor(sr / 9 + rnd() * 900), matches = math.floor(sr / 60 + rnd() * 120) }
    end
    if playerSR >= board[size].sr then
        board[#board + 1] = { name = player, sr = playerSR, me = true }
    end
    table.sort(board, function(a, b) return a.sr > b.sr end)
    for k = #board, size + 1, -1 do board[k] = nil end
    local mine
    for k, e in ipairs(board) do if e.me then mine = k end end
    return board, mine
end

-- ------------------------------------------------------------------
-- daily quests: 3 per UTC day, picked from the pool by the day number,
-- progress from today's matches in the history, rewards claimed by hand
-- (SR added to the profile + RP). File: BR95Q1|day|c1|c2|c3|bonus|END
-- ------------------------------------------------------------------
local QUESTS = {
    { title = "WARM UP",      desc = "PLAY 3 RANKED MATCHES",                 goal = 3,   sr = 15, rp = 50,
        value = function(h) return #h end },
    { title = "HEADHUNTER",   desc = "GET 25 KILLS IN RANKED",                goal = 25,  sr = 20, rp = 75,
        value = function(h) local n = 0; for _, m in ipairs(h) do n = n + m.kills end; return n end },
    { title = "ONE MAN ARMY", desc = "GET 12 KILLS IN ONE MATCH",             goal = 12,  sr = 25, rp = 100,
        value = function(h) local n = 0; for _, m in ipairs(h) do n = math.max(n, m.kills) end; return n end },
    { title = "IN THE GREEN", desc = "WIN 2 MATCHES (MORE SR AT THE END)",    goal = 2,   sr = 25, rp = 100,
        value = function(h) local n = 0; for _, m in ipairs(h) do if m.delta > 0 then n = n + 1 end end; return n end },
    { title = "CLIMBER",      desc = "EARN 120 SR IN WON MATCHES",            goal = 120, sr = 20, rp = 75,
        value = function(h) local n = 0; for _, m in ipairs(h) do if m.delta > 0 then n = n + m.delta end end; return n end },
    { title = "SURVIVOR",     desc = "FINISH A MATCH WITH 8+ KILLS, 1 DEATH MAX", goal = 1, sr = 30, rp = 100,
        value = function(h) local n = 0; for _, m in ipairs(h) do if m.kills >= 8 and m.deaths <= 1 then n = 1 end end; return n end },
    { title = "GRINDER",      desc = "PLAY 45 MINUTES OF RANKED",             goal = 45,  sr = 15, rp = 75,
        value = function(h) local n = 0; for _, m in ipairs(h) do n = n + m.seconds end; return math.floor(n / 60) end },
}
local BONUS_SR, BONUS_RP = 40, 150

-- ------------------------------------------------------------------
-- season quests: 200 per season = 10 families x 20 tiers, ordered by tier, progress
-- from this season's matches in the history. Reward: RP, plus SR every 5th tier.
-- File: BR95SQ1|season|<200 x 0/1 claimed>|END
-- ------------------------------------------------------------------
local SEASON_QUEST_FILE = "jupiter/IO/br95_season_quests.txt"
local SQ_FAMILIES = {
    { title = "VETERAN",   desc = "PLAY %s RANKED MATCHES THIS SEASON",
      goals = { 1, 3, 5, 8, 12, 16, 20, 25, 30, 40, 50, 60, 75, 90, 105, 120, 140, 160, 180, 200 },
      value = function(h) return #h end },
    { title = "HUNTER",    desc = "GET %s KILLS THIS SEASON",
      goals = { 10, 25, 50, 80, 120, 160, 200, 260, 320, 400, 500, 600, 750, 900, 1050, 1200, 1400, 1600, 1800, 2000 },
      value = function(h) local n = 0; for _, m in ipairs(h) do n = n + m.kills end; return n end },
    { title = "WINNER",    desc = "WIN %s MATCHES THIS SEASON (MORE SR AT THE END)",
      goals = { 1, 2, 3, 5, 7, 9, 12, 15, 18, 22, 26, 30, 35, 40, 46, 52, 60, 70, 85, 100 },
      value = function(h) local n = 0; for _, m in ipairs(h) do if m.delta > 0 then n = n + 1 end end; return n end },
    { title = "CLIMBER",   desc = "EARN %s SR IN WON MATCHES THIS SEASON",
      goals = { 100, 250, 500, 800, 1200, 1600, 2000, 2600, 3200, 4000, 5000, 6000, 7500, 9000, 10500, 12000, 14000, 16000, 18000, 20000 },
      value = function(h) local n = 0; for _, m in ipairs(h) do if m.delta > 0 then n = n + m.delta end end; return n end },
    { title = "RAMPAGE",   desc = "GET %s KILLS IN ONE MATCH",
      goals = { 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 18, 20, 22, 24, 26, 28, 30, 35 },
      value = function(h) local n = 0; for _, m in ipairs(h) do n = math.max(n, m.kills) end; return n end },
    { title = "GRINDER",   desc = "PLAY %s MINUTES OF RANKED THIS SEASON",
      goals = { 15, 30, 60, 90, 120, 180, 240, 300, 360, 450, 540, 660, 780, 900, 1050, 1200, 1400, 1600, 1800, 2100 },
      value = function(h) local n = 0; for _, m in ipairs(h) do n = n + m.seconds end; return math.floor(n / 60) end },
    { title = "ASCENT",    desc = "REACH %s SR THIS SEASON",
      goals = { 500, 1000, 1500, 2000, 2500, 3000, 3500, 4000, 4500, 5000, 6000, 7000, 8000, 9500, 11000, 12000, 13500, 15000, 16000, 17000 },
      value = function(h) local n = 0; for _, m in ipairs(h) do n = math.max(n, m.sr) end; return n end },
    { title = "CLEAN",     desc = "FINISH %s MATCHES WITH 5+ KILLS AND 2 DEATHS MAX",
      goals = { 1, 2, 3, 4, 5, 6, 8, 10, 12, 14, 16, 18, 20, 23, 26, 30, 34, 38, 44, 50 },
      value = function(h) local n = 0; for _, m in ipairs(h) do if m.kills >= 5 and m.deaths <= 2 then n = n + 1 end end; return n end },
    { title = "CLOSER",    desc = "GET %s KILLS IN WON MATCHES THIS SEASON",
      goals = { 5, 15, 30, 50, 75, 100, 130, 160, 200, 250, 300, 360, 430, 500, 580, 660, 750, 850, 950, 1100 },
      value = function(h) local n = 0; for _, m in ipairs(h) do if m.delta > 0 then n = n + m.kills end end; return n end },
    { title = "COLLECTOR", desc = "EARN %s RP IN RANKED MATCHES THIS SEASON",
      goals = { 50, 150, 300, 500, 750, 1000, 1300, 1600, 2000, 2500, 3000, 3600, 4300, 5000, 5800, 6600, 7500, 8500, 9500, 11000 },
      value = function(h) local n = 0; for _, m in ipairs(h) do n = n + m.rp end; return n end },
}
local ROMAN_TIER = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII", "XIII", "XIV", "XV",
    "XVI", "XVII", "XVIII", "XIX", "XX" }

-- the 200 quests in order: tier 1 of every family, then tier 2 ...
local function seasonQuests()
    local list = {}
    for tier = 1, 20 do
        for _, fam in ipairs(SQ_FAMILIES) do
            list[#list + 1] = { family = fam, tier = tier, goal = fam.goals[tier],
                rp = 20 + tier * 10, sr = (tier % 5 == 0) and (tier * 4) or 0 }
        end
    end
    return list
end

-- ------------------------------------------------------------------
-- CHALLENGES & REWARDS: the real ranked camos of the game (jup_camo_rankeda..l, the
-- ones the progression mod's cases can give) unlocked by reaching a division this
-- season, 6 per season (Silver .. Iridescent): S1 = a..f, S2 = g..l, then again.
-- Top 250 gives RP. Given through the progression mod: its case is opened with a
-- draw steered onto the camo (checked first with its free sample, like the MP SHOP).
-- Files: BR95RR1|season|<7 x 0/1>|END (rewards), BR95DQ1|season|<24 x 0/1>|END
-- (division challenges)
-- ------------------------------------------------------------------
local REWARD_FILE = "jupiter/IO/br95_rank_rewards.txt"
local DIVQ_FILE = "jupiter/IO/br95_div_quests.txt"
local POOL_FILE = "jupiter/LocalProgression/local_case_pool.txt"
local CAMO_SETS = { { 45883, 45884, 45885, 45886, 45887, 45888 }, { 45889, 45890, 45891, 45892, 45893, 45894 } }
local TOP250_RP = 5000

local function caseBridge()
    local bridge = rawget(_G, "LocalProgressionRankBridge")
    if type(bridge) ~= "table" or type(bridge.grantLocalCP) ~= "function" or type(bridge.openCase) ~= "function" then return nil end
    return bridge
end

local function ownsItem(bridge, id)
    local store = type(bridge.caseStore) == "table" and bridge.caseStore.store
    return type(store) == "table" and type(store.owned) == "table" and store.owned[id] == true
end

-- the case draw: 1st random() -> rarity, 2nd -> item (items of that rarity in pool
-- file order, each its weight). Returns a maker of a random() landing on `id`.
local function exactRandom(bridge, id)
    if type(bridge.caseOdds) ~= "function" then return nil end
    local ok, rows = pcall(bridge.caseOdds)
    if not ok or type(rows) ~= "table" then return nil end
    local chanceOf, qualityOf, share = {}, {}, {}
    for _, row in ipairs(rows) do
        local item = row.item
        if item then
            local q = tonumber(item.quality) or 0
            chanceOf[item.id] = tonumber(row.chance) or 0
            qualityOf[item.id] = q
            share[q] = tonumber(row.tierChance) or 0
        end
    end
    local target = qualityOf[id]
    if not target then return nil end
    local low, total = 0, 0
    for q = 0, 5 do
        if share[q] then
            if q < target then low = low + share[q] end
            total = total + share[q]
        end
    end
    if total <= 0 or (share[target] or 0) <= 0 then return nil end
    local first = (low + share[target] / 2) / total
    local text = readText(POOL_FILE)
    if not text then return nil end
    local before, own, sum = 0, 0, 0
    for poolId in text:gmatch("\n(%d+)|%d|") do
        poolId = tonumber(poolId)
        if qualityOf[poolId] == target then
            local c = chanceOf[poolId] or 0
            if poolId == id then own = c elseif own == 0 then before = before + c end
            sum = sum + c
        end
    end
    if sum <= 0 or own <= 0 then return nil end
    local second = (before + own / 2) / sum
    return function()
        local calls = 0
        return function()
            calls = calls + 1
            if calls == 1 then return first end
            return second
        end
    end
end

-- gives one camo; returns ok, message
local function grantCamo(id)
    local bridge = caseBridge()
    if not bridge or type(bridge.sampleCaseItems) ~= "function" then return false, "OPEN THE CASES MENU ONCE" end
    if ownsItem(bridge, id) then return true, "OWNED" end
    local maker = exactRandom(bridge, id)
    if not maker then return false, "CAMO NOT AVAILABLE" end
    local ok, sample = pcall(bridge.sampleCaseItems, 1, maker())
    if not ok or type(sample) ~= "table" or not sample[1] or sample[1].id ~= id then return false, "CHECK FAILED" end
    local good, granted = pcall(bridge.grantLocalCP, tonumber(bridge.casePrice) or 1000)
    if not good or granted ~= true then return false, "ONLY IN THE MENU" end
    local opened, success = pcall(bridge.openCase, maker())
    if not opened or success ~= true then return false, "OPEN A CASE IN CASES" end
    return true, "OWNED"
end

local function camoOwned(id)
    local bridge = caseBridge()
    return bridge ~= nil and ownsItem(bridge, id)
end

local function readBits(path, tag, season, count)
    local text = readText(path)
    local s, bits
    if text then s, bits = text:match("^" .. tag .. "|(%d+)|([01]+)|END") end
    if tonumber(s) ~= season or not bits or #bits ~= count then return string.rep("0", count) end
    return bits
end

local function saveBits(path, tag, season, bits)
    return writeText(path, tag .. "|" .. season .. "|" .. bits .. "|END")
end

-- 3 ranked challenges per division, harder up to Top 250, counted on the matches
-- started in that division this season. Only the challenges of the division you
-- are in can be claimed (small SR: a reward, not a way to climb)
local function divisionQuests()
    local list = {}
    for d = 1, 8 do
        list[#list + 1] = { div = d, desc = "PLAY %s MATCHES IN %s", goal = 2 + d, sr = 5 + 5 * d,
            value = function(h) return #h end }
        list[#list + 1] = { div = d, desc = "GET %s KILLS IN ONE MATCH IN %s", goal = 6 + 2 * d, sr = 10 + 5 * d,
            value = function(h) local n = 0; for _, m in ipairs(h) do n = math.max(n, m.kills) end; return n end }
        list[#list + 1] = { div = d, desc = "WIN %s MATCHES IN %s", goal = 1 + math.floor(d / 2), sr = 15 + 5 * d,
            value = function(h) local n = 0; for _, m in ipairs(h) do if m.delta > 0 then n = n + 1 end end; return n end }
    end
    return list
end

local function readSeasonClaims(season)
    local text = readText(SEASON_QUEST_FILE)
    local s, bits
    if text then s, bits = text:match("^BR95SQ1|(%d+)|([01]+)|END") end
    if tonumber(s) ~= season or not bits or #bits ~= 200 then return string.rep("0", 200) end
    return bits
end

local function saveSeasonClaims(season, bits)
    return writeText(SEASON_QUEST_FILE, "BR95SQ1|" .. season .. "|" .. bits .. "|END")
end

local function today() return math.floor(os.time() / 86400) end

local function dailyQuests(day)
    local seed = (day * 48271 + 11) % 2147483647
    local picked, used = {}, {}
    while #picked < 3 do
        seed = (seed * 16807) % 2147483647
        local k = (seed % #QUESTS) + 1
        if not used[k] then used[k] = true; picked[#picked + 1] = QUESTS[k] end
    end
    return picked
end

local function readQuestState(day)
    local q = { day = day, c = { 0, 0, 0 }, bonus = 0 }
    local text = readText(QUEST_FILE)
    if text then
        local d, a, b, c, e = text:match("^BR95Q1|(%d+)|(%d)|(%d)|(%d)|(%d)|END")
        if d and tonumber(d) == day then q.c = { tonumber(a), tonumber(b), tonumber(c) }; q.bonus = tonumber(e) end
    end
    return q
end

local function saveQuestState(q)
    return writeText(QUEST_FILE, "BR95Q1|" .. q.day .. "|" .. q.c[1] .. "|" .. q.c[2] .. "|" .. q.c[3] .. "|" .. q.bonus .. "|END")
end

local function giveReward(sr, rp)
    local p = readProfile()
    p.sr = p.sr + sr
    if p.sr > p.best then p.best = p.sr end
    saveProfile(p)
    writeText(RP_FILE, "BR95P1|" .. (readRP() + rp) .. "|END")
end

-- ------------------------------------------------------------------
-- the tab (look and animations: br95_ranked_kit_post.lua). One function per page: a Lua
-- function may only hold 200 locals and see 60 outside variables. D = the data of the tab.
-- ------------------------------------------------------------------
local Q = { seasonQuests = seasonQuests, readSeasonClaims = readSeasonClaims, saveSeasonClaims = saveSeasonClaims, ROMAN_TIER = ROMAN_TIER, CAMO_SETS = CAMO_SETS, REWARD_FILE = REWARD_FILE, DIVQ_FILE = DIVQ_FILE, readBits = readBits, saveBits = saveBits, grantCamo = grantCamo, camoOwned = camoOwned, divisionQuests = divisionQuests, TOP250_RP = TOP250_RP }
local SEEN_FILE = "jupiter/IO/br95_rank_seen.txt"          -- BR95RN1|season|best step seen|END
-- page numbers used by the other files (4 = ranking, 8 = challenges & rewards)
local PAGE = { "overview", "quests", "stats", "ranking", "settings", "language", "season", "rewards" }

local function signed(n) return (n > 0 and "+" or "") .. BR95UI.num(n) end

-- entry cost of an SR (same as entry_cost of br95_ranked.gscc)
local function entryCost(sr)
    local i = rankIndex(sr)
    local r = RANKS[i]
    -- Iridescent and Top 250: 120, +25 every 500 SR from 12000, max 295
    if i >= #RANKS - 1 then return math.min(r.cost[2], r.cost[1] + math.floor((sr - 12000) / 500) * 25) end
    local size = (RANKS[i + 1].start - r.start) / 3
    return r.cost[math.min(3, math.floor((sr - r.start) / size) + 1)]
end

-- map of the moment (rotation of br95_ranked_playlist_post.lua)
local function currentMap()
    local rp = rawget(_G, "BR95RankedPlaylist")
    if type(rp) == "table" and type(rp.mapAt) == "function" then
        local ok, map, ends, nextMap = pcall(rp.mapAt, os.time())
        if ok and type(map) == "table" then return map, ends, nextMap end
    end
    return { name = "REBIRTH ISLAND", art = "menu_keyart_wz_big_map_resurgence_layer00" }
end

-- ---------------- OVERVIEW ----------------
local function pageOverview(U, D)
    local K = BR95UI
    local page = U.newPage("overview")
    local map, mapEnds, nextMap = currentMap()
    U.backdrop(page.g, map.art, { left = 0.95, width = 1250, floor = 660, dark = 0.96, over = function(g)
        -- the character, over the map and under the dark fades
        page.hero = U.full(g)
        U.pic(page.hero, "menu_keyart_rankedplay_01_layer_01", 420, K.TOP, 1706, 970)
    end })

    -- shield with a breathing light
    local s = U.card(40, 0, 0)
    local glow = U.pic(s, "ui_generic_glow", -150, 130, 740, 560, 0.5, D.rank.color)
    U.shield(s, D.i, 220, 392, 300)
    U.animate(function(t) if U.page == "overview" then U.fade(glow, 0.42 + 0.16 * math.sin(t * 1.6)) end end)
    -- step numeral on the plate of the shield
    if D.cur.tier and D.i < TOP then U.pic(s, tierOverlay(D.i, D.cur.tier), 220 - 46, 392 + 6, 92, 92) end

    local a = U.card(400)
    U.text(a, T("SEASON %s   |   ENDS IN %s", D.season, BR95UI.span(D.left)), 400, 196, 760, 18, { c = K.SOFT })
    D.flow(U.text(a, stepLabel(D.cur), 397, 222, 1000, 78))
    local b = U.card(430)
    if D.banned then
        U.text(b, "BANNED", 400, 316, 600, 54, { c = K.RED })
    else
        U.srIcon(b, 400, 330, 34)
        page.sr = D.flow(U.text(b, "0", 468, 316, 330, 54, { c = D.rank.color }))
        U.text(b, T("%s OF PLAYERS", percentText(D.p.sr)), 700, 342, 306, 19, { c = K.SOFT, a = "r" })
    end
    -- the 3 steps of the division (one long bar for the Top 250)
    local c = U.card(460)
    local fills = {}
    if D.i == TOP then
        U.slant(c, 396, 392, 610, 18, K.LINE); fills[1] = { D.flow(U.slant(c, 396, 392, 610, 18, D.rank.color)), 1 }
        U.text(c, T("YOU ARE IN THE TOP 250: CHECK THE RANKING"), 400, 420, 606, 18, { c = K.GOLD })
    else
        local from = D.rank.start
        local size = (RANKS[D.i + 1].start - from) / 3
        for k = 0, 2 do
            local fill, obj = U.bar(c, 396 + k * 205, 392, 200, 18, D.rank.color)
            D.flow(obj)
            fills[k + 1] = { fill, math.max(0, math.min(1, (D.p.sr - from - k * size) / size)) }
        end
        U.text(c, T("%s SR TO GO", K.num(D.nextStep.from - D.p.sr)) .. "  >  " .. stepLabel(D.nextStep), 400, 420, 380, 18, { c = K.SOFT })
        U.text(c, T("ENTRY COST %s SR", entryCost(D.p.sr)), 740, 420, 266, 18, { c = K.GREY, a = "r" })
    end
    -- map of the week
    local d = U.card(480)
    U.slant(d, 396, 468, 612, 84, K.TILE)
    U.stroke(d, 384, 468, 84, 16, K.RED)
    U.text(d, mapEnds and T("RANKED MAP, %s LEFT", K.span(mapEnds - os.time())) or T("RANKED MAP"), 446, 480, 520, 16, { c = K.SOFT })
    U.text(d, map.name, 443, 504, 330, 28)
    if nextMap then U.text(d, T("NEXT: %s", nextMap.name), 700, 511, 270, 17, { c = K.GREY, a = "r" }) end
    if D.settings.ranked == 0 then
        U.text(d, T("RANKED OFF: MATCHES DO NOT CHANGE YOUR SR"), 400, 560, 700, 18, { c = K.RED })
    end

    -- last 5 matches
    U.section(U.card(70), T("RECENT MATCHES"), 66, 614)
    if #D.history == 0 then
        local e = U.card(70)
        U.slant(e, 56, 654, 1150, 126, K.TILE)
        U.text(e, T("NO MATCH RECORDED YET: PLAY A RANKED MATCH (RESURGENCE QUADS)"), 110, 706, 1040, 19, { c = K.SOFT, a = "c" })
    end
    for k = 1, 5 do
        local m = D.history[#D.history - k + 1]
        if m then
            local x = 56 + (k - 1) * 232
            local g = U.card(x)
            local win = m.delta > 0
            U.slant(g, x, 654, 250, 126, K.TILE)
            U.stroke(g, x, 654, 126, 11, win and K.GREEN or K.RED)
            U.text(g, signed(m.delta), x + 58, 666, 118, 34)
            U.text(g, m.rp > 0 and ("+" .. m.rp .. " RP") or "", x + 138, 676, 96, 15, { c = K.GOLD, a = "r" })
            U.text(g, T("KILLS %s    DEATHS %s", m.kills, m.deaths), x + 47, 718, 196, 14, { c = K.SOFT })
            local when = ""
            pcall(function() when = os.date("%d/%m %H:%M", m.time) end)
            U.text(g, when, x + 39, 746, 180, 14, { c = K.GREY })
        end
    end

    -- quests of the day
    U.section(U.card(1230), T("DAILY QUESTS"), 1248, 614)
    U.text(U.card(1500, 46), D.resetText, 1620, 617, 240, 18, { c = K.GREY, a = "r" })
    for k, q in ipairs(D.quests) do
        local val = math.min(q.goal, q.value(D.today))
        local done = val >= q.goal
        local y, x = 654 + (k - 1) * 43, 1240 - (k - 1) * 12
        local g = U.card(x)
        U.slant(g, x, y, 624, 40, K.TILE)
        local f = U.slant(g, x, y, 624, 40, done and 0x23553A or 0x4A1C22, 0)
        fills[#fills + 1] = { function(e)
            f.alpha = (val > 0 and e > 0.01) and 1 or 0
            f.move(x, y, math.max(48, 624 * e), 40)
        end, val / q.goal }
        U.text(g, T(q.title), x + 26, y + 10, 370, 18)
        D.questState = D.questState or {}
        D.questState[k] = U.text(g, "", x + 390, y + 10, 214, 18, { c = K.SOFT, a = "r" })
        D.questText = D.questText or {}
        D.questText[k] = { val = val, goal = q.goal, done = done }
    end

    -- the road of the 8 divisions, yours stands out
    for k, r in ipairs(RANKS) do
        local now, reached = k == D.i, D.p.sr >= r.start
        local x, y, w, h = 56 + (k - 1) * 224, 836, 246, 116
        if now then y, h = 823, 142 end
        local g = U.card(x, 0, 46, BR95UI.E.back)
        local shape = U.slant(g, x - (now and 4 or 0), y, w + (now and 6 or 0), h, now and r.color or (reached and 0x1B2029 or 0x101318))
        if now then D.flow(shape) end
        local tx = x + (now and 116 or 100)
        U.shield(g, k, x + (now and 62 or 58), y + h / 2, now and 94 or 72, reached and 1 or 0.35)
        local tc = now and ((k == 2 or k == 3 or k == 4 or k == TOP) and K.INK or K.WHITE) or (reached and K.SOFT or K.DIM)
        U.text(g, T(r.name), tx, y + h / 2 - 22, 118, 17, { c = tc })
        local last = RANKS[k + 1] and (RANKS[k + 1].start - 1)
        U.text(g, r.start .. (last and (" - " .. last) or "+"), tx - 6, y + h / 2 + 4, 116, 12, { c = tc })
    end

    page.show = function(base)
        U.tween(base, 520, K.E.out, function(e)
            local x = 120 * (1 - e)
            page.hero:SetAnchorsAndPosition(0, 1, 0, 1, x, 1920 + x, 0, 1080)
        end, page.hero, "page")
        if page.sr then U.count(page.sr, D.p.sr, nil, base + 120, 1100) end
        U.tween(base + 260, 900, BR95UI.E.quart, function(e)
            for _, f in ipairs(fills) do if type(f[1]) == "function" then f[1](f[2] * e) end end
        end, nil, "page")
        D.paintQuestStates()
    end
    -- embers in front of the character
    U.animate(function(_, dt)
        if U.page ~= "overview" or U.busy or D.settings.anim ~= 1 then return end
        page.wait = (page.wait or 0) - dt
        if page.wait <= 0 then page.wait = 260 + math.random() * 300; U.sparks(1, 1000, 990, math.random() < 0.3 and K.GOLD or 0xFF7A3A, "ember") end
    end)
end

-- ---------------- QUESTS (3 a day + bonus, the next season quests) ----------------
-- shared by the quest cards: paints a claim button
local function claimLook(btn, st)
    local K = BR95UI
    if st == "claim" then btn.set(T("CLAIM")); btn.paint(K.GREEN, K.INK)
    elseif st == "claimed" then btn.set(T("CLAIMED")); btn.paint(K.TILE2, K.DIM)
    elseif st == "locked" then btn.set(T("LOCKED")); btn.paint(K.TILE2, K.DIM)
    else btn.set(T("IN PROGRESS")); btn.paint(K.TILE2, K.GREY) end
end

local function pageQuests(U, D)
    local K = BR95UI
    local page = U.newPage("quests")
    U.backdrop(page.g, "menu_keyart_wz_ranked_how_to_play_layer_00", { left = 0.9, flat = 0.55, floor = 420, dark = 0.8 })
    U.text(U.card(60), T("DAILY QUESTS"), 60, 192, 900, 48)
    U.text(U.card(60), T("CLAIM YOUR REWARDS HERE: SR AND RP"), 62, 250, 900, 18, { c = K.SOFT })
    U.text(U.card(1500, 46), T("NEW QUESTS IN %s", D.resetText), 1260, 218, 600, 20, { c = K.GOLD, a = "r" })
    local fills, cards = {}, {}
    for k, q in ipairs(D.quests) do
        local x = 56 + (k - 1) * 596
        local g = U.card(x)
        local val = math.min(q.goal, q.value(D.today))
        local done = val >= q.goal
        local card = { done = done }
        U.slant(g, x, 292, 616, 210, K.TILE)
        card.edge = U.stroke(g, x, 292, 210, 13, done and K.GREEN or K.RED)
        U.text(g, T(q.title), x + 82, 308, 370, 28)
        U.text(g, T(q.desc), x + 72, 350, 510, 16, { c = K.SOFT })
        fills[k] = { U.bar(g, x + 60, 384, 500, 18, done and K.GREEN or K.RED), val / q.goal }
        U.text(g, val .. " / " .. q.goal, x + 452, 313, 146, 22, { a = "r" })
        U.srIcon(g, x + 46, 440, 26); U.text(g, "+" .. q.sr, x + 92, 438, 80, 24)
        U.pic(g, K.STAR, x + 168, 434, 36, 36); U.text(g, "+" .. q.rp, x + 208, 438, 100, 24, { c = K.GOLD })
        card.btn = U.sbutton(g, x + 330, 428, 222, 50, "", {}, function()
            local now = readQuestState(D.day)
            if now.c[k] == 1 or not done or U.busy then return end
            now.c[k] = 1
            saveQuestState(now); D.qs = now
            giveReward(q.sr, q.rp)
            U.sparks(26, x + 440, 452, K.GREEN)
            U.say("+" .. q.sr .. " SR   +" .. q.rp .. " RP", K.GREEN)
            D.refresh()
        end)
        cards[k] = card
    end
    -- bonus
    local b = U.card(60)
    U.slant(b, 56, 524, 1808, 92, K.TILE)
    U.stroke(b, 56, 524, 92, 13, K.GOLD)
    U.text(b, T("DAILY BONUS"), 112, 538, 400, 26, { c = K.GOLD })
    U.text(b, T("CLAIM THE 3 QUESTS FIRST, THEN THE BONUS"), 105, 576, 800, 16, { c = K.SOFT })
    U.srIcon(b, 1130, 557, 26); U.text(b, "+" .. BONUS_SR, 1176, 555, 90, 24)
    U.pic(b, K.STAR, 1266, 551, 36, 36); U.text(b, "+" .. BONUS_RP, 1306, 555, 120, 24, { c = K.GOLD })
    local bonusBtn = U.sbutton(b, 1540, 545, 290, 50, "", {}, function()
        local now = readQuestState(D.day)
        if now.bonus == 1 or U.busy then return end
        if now.c[1] + now.c[2] + now.c[3] < 3 then U.say(T("CLAIM THE 3 FIRST"), K.RED); return end
        now.bonus = 1
        saveQuestState(now); D.qs = now
        giveReward(BONUS_SR, BONUS_RP)
        U.sparks(40, 1680, 570, K.GOLD)
        U.say("+" .. BONUS_SR .. " SR   +" .. BONUS_RP .. " RP", K.GOLD)
        D.refresh()
    end)
    -- the next season quests
    U.section(U.card(60), T("SEASON QUESTS"), 66, 652)
    local count = U.text(U.card(700), "", 420, 655, 700, 18, { c = K.GREY })
    U.sbutton(U.card(1500, 46), 1560, 642, 300, 44, T("ALL 200 QUESTS"), { size = 18 }, function() U.show("season") end)
    local nextRows = {}
    for k = 1, 6 do
        local col, row = (k - 1) % 2, math.floor((k - 1) / 2)
        local x, y = 60 + col * 908 - row * 24 + 40, 700 + row * 98
        local g = U.card(x, 0, 40)
        U.slant(g, x, y, 880, 88, K.TILE)
        local f = U.slant(g, x, y, 100, 88, 0x232933, 0)
        nextRows[k] = { f = f, x = x, y = y, title = U.text(g, "", x + 46, y + 14, 480, 24), desc = U.text(g, "", x + 36, y + 52, 560, 15, { c = K.GREY }),
            value = U.text(g, "", x + 560, y + 16, 270, 22, { a = "r" }), reward = U.text(g, "", x + 600, y + 52, 220, 15, { c = K.GOLD, a = "r" }) }
    end
    D.onRefresh(function()
        for k, card in ipairs(cards) do claimLook(card.btn, D.qs.c[k] == 1 and "claimed" or (card.done and "claim" or "wait")) end
        local all = D.qs.c[1] + D.qs.c[2] + D.qs.c[3] == 3
        claimLook(bonusBtn, D.qs.bonus == 1 and "claimed" or (all and "claim" or "wait"))
        local done, claimed = D.sqCounts()
        U.set(count, T("%s / 200 COMPLETED, %s CLAIMED", done, claimed))
        -- the 6 unfinished ones that are the most advanced
        local list = {}
        for i, q in ipairs(D.sq) do
            if D.claims:sub(i, i) ~= "1" then
                local v = D.sqValue(q)
                if v < q.goal then list[#list + 1] = { q = q, i = i, pct = v / q.goal, v = v } end
            end
        end
        table.sort(list, function(m, n) if m.pct ~= n.pct then return m.pct > n.pct end return m.i < n.i end)
        for k, r in ipairs(nextRows) do
            local e = list[k]
            U.set(r.title, e and (T(e.q.family.title) .. " " .. Q.ROMAN_TIER[e.q.tier]) or "")
            U.set(r.desc, e and T(e.q.family.desc, K.num(e.q.goal)) or "")
            U.set(r.value, e and (K.num(e.v) .. " / " .. K.num(e.q.goal)) or "")
            U.set(r.reward, e and ("+" .. e.q.rp .. " RP" .. (e.q.sr > 0 and ("  +" .. e.q.sr .. " SR") or "")) or "")
            r.pct = e and e.pct or 0
            r.f.alpha = r.pct > 0 and 1 or 0
            r.f.move(r.x, r.y, math.max(98, 880 * r.pct), 88)
        end
    end)
    page.show = function(base)
        U.tween(base + 240, 800, K.E.quart, function(e) for _, f in ipairs(fills) do f[1](f[2] * e) end end, nil, "page")
        U.tween(base + 300, 800, K.E.quart, function(e)
            for _, r in ipairs(nextRows) do r.f.move(r.x, r.y, math.max(98, 880 * (r.pct or 0) * e), 88) end
        end, nil, "page")
    end
end

-- ---------------- SEASON QUESTS (200) ----------------
local function pageSeason(U, D)
    local K = BR95UI
    local page = U.newPage("season")
    page.nav = "quests"
    U.backdrop(page.g, "menu_keyart_wz_ranked_how_to_play_layer_00", { left = 0.9, flat = 0.6, floor = 420, dark = 0.85 })
    U.text(U.card(60), T("SEASON QUESTS"), 60, 188, 900, 48)
    local sum = U.text(U.card(60), "", 62, 246, 1100, 18, { c = K.SOFT })
    U.sbutton(U.card(1500, 46), 1560, 200, 300, 44, T("BACK TO DAILY"), { size = 18 }, function() U.show("quests") end)
    local at, PER = 1, 10
    local rows = {}
    local function claim(i)
        local q = D.sq[i]
        if not q or D.claims:sub(i, i) == "1" or D.sqValue(q) < q.goal then return false end
        D.claims = D.claims:sub(1, i - 1) .. "1" .. D.claims:sub(i + 1)
        Q.saveSeasonClaims(D.season, D.claims)
        giveReward(q.sr, q.rp)
        return q
    end
    for k = 1, PER do
        local col, row = (k - 1) % 2, math.floor((k - 1) / 2)
        local x, y = 78 + col * 900 - row * 6, 284 + row * 126
        local g = U.card(x)
        local r = { x = x, y = y }
        U.slant(g, x, y, 890, 116, K.TILE)
        r.edge = U.stroke(g, x, y, 116, 11, K.RED)
        r.title = U.text(g, "", x + 58, y + 12, 440, 23)
        r.desc = U.text(g, "", x + 50, y + 47, 520, 15, { c = K.GREY })
        r.fill, r.bar = U.bar(g, x + 40, y + 78, 540, 14, K.RED)
        r.value = U.text(g, "", x + 420, y + 14, 200, 20, { a = "r" })
        r.reward = U.text(g, "", x + 640, y + 14, 226, 17, { c = K.GOLD, a = "c" })
        r.btn = U.sbutton(g, x + 640, y + 52, 220, 46, "", { size = 18 }, function()
            local q = claim((at - 1) * PER + k)
            if q then
                U.sparks(24, x + 750, y + 74, K.GREEN)
                U.say("+" .. q.rp .. " RP" .. (q.sr > 0 and ("   +" .. q.sr .. " SR") or ""), K.GREEN)
                D.refresh()
            end
        end)
        rows[k] = r
    end
    local pageText
    local function paint(animate)
        local pages = math.ceil(#D.sq / PER)
        at = math.max(1, math.min(pages, at))
        for k, r in ipairs(rows) do
            local i = (at - 1) * PER + k
            local q = D.sq[i]
            local v = D.sqValue(q)
            local done, claimed = v >= q.goal, D.claims:sub(i, i) == "1"
            U.set(r.title, "#" .. i .. "  " .. T(q.family.title) .. " " .. Q.ROMAN_TIER[q.tier], claimed and K.DIM or K.WHITE)
            U.set(r.desc, T(q.family.desc, K.num(q.goal)))
            U.set(r.value, K.num(v) .. " / " .. K.num(q.goal), done and K.GREEN or K.SOFT)
            U.set(r.reward, "+" .. q.rp .. " RP" .. (q.sr > 0 and ("  +" .. q.sr .. " SR") or ""))
            r.edge.tint(claimed and K.DIM or (done and K.GREEN or K.RED))
            r.bar.tint(claimed and K.DIM or (done and K.GREEN or K.RED))
            claimLook(r.btn, claimed and "claimed" or (done and "claim" or "wait"))
            r.pct = v / q.goal
            if not animate then r.fill(r.pct) end
        end
        if animate then
            U.drop("sq")
            U.tween(0, 600, K.E.quart, function(e) for _, r in ipairs(rows) do r.fill(r.pct * e) end end, nil, "sq")
        end
        local done, claimed = D.sqCounts()
        U.set(sum, T("SEASON %s", D.season) .. ",  " .. T("%s / 200 COMPLETED, %s CLAIMED", done, claimed))
        U.set(pageText, T("PAGE %s / %s", at, pages))
    end
    local f = U.card(60, 0, 30)
    U.sbutton(f, 60, 938, 200, 46, T("< PREV"), { size = 18 }, function() at = at - 1; paint(true) end)
    pageText = U.text(f, "", 270, 951, 220, 19, { a = "c" })
    U.sbutton(f, 500, 938, 200, 46, T("NEXT >"), { size = 18 }, function() at = at + 1; paint(true) end)
    U.sbutton(f, 720, 938, 260, 46, T("FIRST TO DO"), { size = 18 }, function()
        for i in ipairs(D.sq) do if D.claims:sub(i, i) ~= "1" then at = math.ceil(i / PER); break end end
        paint(true)
    end)
    U.sbutton(f, 1560, 938, 300, 46, T("CLAIM ALL"), { size = 18, c = K.GREEN, t = K.INK }, function()
        local n, rp, sr = 0, 0, 0
        for i in ipairs(D.sq) do
            local q = claim(i)
            if q then n = n + 1; rp = rp + q.rp; sr = sr + q.sr end
        end
        if n == 0 then U.say(T("NOTHING TO CLAIM YET"), K.GREY); return end
        U.sparks(60, 1700, 960, K.GREEN)
        U.say(T("%s QUESTS CLAIMED", n) .. "   +" .. rp .. " RP   +" .. sr .. " SR", K.GREEN)
        D.refresh()
    end)
    D.onRefresh(function() paint(false) end)
    page.show = function() paint(true) end
end

-- ---------------- CHALLENGES & REWARDS ----------------
local function pageRewards(U, D)
    local K = BR95UI
    local page = U.newPage("rewards")
    U.backdrop(page.g, "menu_keyart_ranked_rewards_layer_00", { left = 0.95, width = 1700, flat = 0.35, floor = 560, dark = 0.94 })
    U.text(U.card(60), T("SEASON REWARDS"), 60, 188, 900, 48)
    U.text(U.card(60), T("REACH A DIVISION TO UNLOCK ITS RANKED CAMO"), 62, 246, 1000, 18, { c = K.SOFT })
    local camos = Q.CAMO_SETS[((D.season - 1) % #Q.CAMO_SETS) + 1]
    local bits = Q.readBits(Q.REWARD_FILE, "BR95RR1", D.season, 7)
    local divBits = Q.readBits(Q.DIVQ_FILE, "BR95DQ1", D.season, 24)
    -- best SR of the season: reaching a division once unlocks its reward
    local function bestSR()
        local best = readProfile().sr
        for _, m in ipairs(D.seasonHistory) do best = math.max(best, m.sr) end
        return best
    end
    local cards = {}
    for k = 1, 7 do
        local div, camo = k + 1, camos[k]
        local x, y, w, h = 44 + (k - 1) * 258, 284, 300, 320
        local s = h * K.SLANT
        local g = U.card(x, 0, 46, K.E.back)
        local c = {}
        c.body = U.slant(g, x, y, w, h, K.TILE)
        c.line = U.slant(g, x + 4, y + h - 8, w - s, 8, RANKS[div].color)
        -- the picture sits between the two slanted sides, a square of 150
        local cx = x + w / 2
        if camo then
            c.pic = U.pic(g, K.itemImage(camo), cx - 62, y + 18, 150, 150)
        else
            c.pic = U.shield(g, TOP, cx + 13, y + 93, 140)
        end
        c.veil = U.box(g, cx - 62, y + 18, 150, 150, K.INK, 0)
        U.shield(g, div, cx - 74, y + 176, 66)
        U.text(g, T(RANKS[div].name), cx - 34, y + 182, 150, 18, { c = RANKS[div].color })
        c.state = U.text(g, "", cx - 40, y + 208, 156, 15, { c = K.GREY })
        c.btn = U.sbutton(g, cx - 122, y + 250, 214, 42, "", { size = 17 }, function()
            if U.busy or bestSR() < RANKS[div].start or bits:sub(k, k) == "1" then return end
            local ok, msg = true, nil
            if camo then ok, msg = Q.grantCamo(camo) else giveReward(0, Q.TOP250_RP) end
            if not ok then U.say(T(msg or "ERROR"), K.RED); return end
            bits = bits:sub(1, k - 1) .. "1" .. bits:sub(k + 1)
            Q.saveBits(Q.REWARD_FILE, "BR95RR1", D.season, bits)
            U.reveal({ top = T("REWARD UNLOCKED"), name = camo and K.itemName(camo) or ("+" .. K.num(Q.TOP250_RP) .. " RP"), kind = "CAMO",
                image = camo and K.itemImage(camo) or K.STAR, right = T(RANKS[div].name), color = RANKS[div].color })
            D.refresh()
        end)
        cards[k] = c
    end

    -- ranked challenges of one division at a time
    local dq, shown = Q.divisionQuests(), D.i
    local head = U.card(60)
    U.slant(head, 56, 640, 1808, 74, K.TILE)
    local shield = U.pic(head, nil, 0, 0, 1, 1)
    local title = U.text(head, "", 176, 651, 760, 26)
    local note = U.text(head, "", 172, 685, 900, 15, { c = K.SOFT })
    U.sbutton(head, 1380, 654, 226, 46, T("< DIVISION"), { size = 17 }, function() shown = math.max(1, shown - 1); D.refresh() end)
    U.sbutton(head, 1618, 654, 226, 46, T("DIVISION >"), { size = 17 }, function() shown = math.min(8, shown + 1); D.refresh() end)
    local rows = {}
    for k = 1, 3 do
        local x = 44 + (k - 1) * 600
        local g = U.card(x)
        local r = {}
        U.slant(g, x, 728, 616, 196, K.TILE)
        r.edge = U.stroke(g, x, 728, 196, 13, K.RED)
        r.desc = U.text(g, "", x + 78, 748, 510, 20)
        r.fill, r.bar = U.bar(g, x + 60, 790, 500, 16, K.RED)
        r.value = U.text(g, "", x + 330, 818, 226, 19, { a = "r" })
        U.srIcon(g, x + 54, 872, 26); r.reward = U.text(g, "", x + 100, 870, 120, 24)
        r.btn = U.sbutton(g, x + 326, 856, 226, 48, "", { size = 18 }, function()
            local i = (shown - 1) * 3 + k
            if divBits:sub(i, i) == "1" or not r.done or U.busy then return end
            divBits = divBits:sub(1, i - 1) .. "1" .. divBits:sub(i + 1)
            Q.saveBits(Q.DIVQ_FILE, "BR95DQ1", D.season, divBits)
            giveReward(dq[i].sr, 0)
            U.sparks(26, x + 440, 880, K.GREEN)
            U.say("+" .. dq[i].sr .. " SR", K.GREEN)
            D.refresh()
        end)
        rows[k] = r
    end
    -- the matches started in a division this season
    local function matchesIn(div)
        local list = {}
        local from, to = RANKS[div].start, RANKS[div + 1] and RANKS[div + 1].start or math.huge
        for _, m in ipairs(D.seasonHistory) do
            local before = m.sr - m.delta
            if before >= from and before < to then list[#list + 1] = m end
        end
        return list
    end
    D.onRefresh(function()
        local best = bestSR()
        for k, c in ipairs(cards) do
            local div = k + 1
            local reached = best >= RANKS[div].start
            local claimed = bits:sub(k, k) == "1" or (camos[k] and Q.camoOwned(camos[k]))
            U.set(c.state, claimed and T("OWNED") or (reached and T("UNLOCKED") or (K.num(RANKS[div].start) .. " SR")), claimed and K.GREEN or (reached and K.GOLD or K.GREY))
            U.fade(c.veil, reached and 0 or 0.6)
            claimLook(c.btn, claimed and "claimed" or (reached and "claim" or "locked"))
            if claimed then c.btn.set(T("OWNED")) end
        end
        -- only the division you are in now: the passed ones cannot be claimed any more
        local mine = rankIndex(readProfile().sr)
        local open, passed = shown == mine, shown < mine
        U.shield(nil, shown, 122, 677, 66, 1, shield)
        U.set(title, T(RANKS[shown].name) .. ": " .. T("CHALLENGES"), RANKS[shown].color)
        U.set(note, open and T("COUNTED ON THE MATCHES YOU START IN THIS DIVISION") or (passed and T("DIVISION PASSED: ITS CHALLENGES CAN NO LONGER BE CLAIMED")
            or T("REACH %s SR TO UNLOCK", K.num(RANKS[shown].start))))
        local list = matchesIn(shown)
        for k, r in ipairs(rows) do
            local i = (shown - 1) * 3 + k
            local q = dq[i]
            local v = open and math.min(q.goal, q.value(list)) or 0
            r.done = open and v >= q.goal
            local claimed = divBits:sub(i, i) == "1"
            U.set(r.desc, T(q.desc, q.goal, T(RANKS[shown].name)))
            r.fill(v / q.goal)
            r.bar.tint(r.done and K.GREEN or K.RED)
            r.edge.tint(claimed and K.DIM or (r.done and K.GREEN or (open and K.RED or K.LINE)))
            U.set(r.value, v .. " / " .. q.goal)
            U.set(r.reward, "+" .. q.sr)
            claimLook(r.btn, claimed and "claimed" or (r.done and "claim" or (open and "wait" or "locked")))
            if passed and not claimed then r.btn.set(T("PASSED")) end
        end
    end)
end

-- ---------------- RANKING (200 to 5000 local players, built the first time it is shown) ----------------
local function pageRanking(U, D)
    local K = BR95UI
    local page = U.newPage("ranking")
    U.backdrop(page.g, "menu_keyart_ranked_250_layer_00", { mode = "right", left = 0.97, width = 1500 })
    local title = U.text(U.card(60), "", 60, 186, 800, 54, { c = K.GOLD })
    U.text(U.card(60), T("SEASON %s  |  THE FIRST 250 ARE THE TOP 250 (17000 SR AND MORE)", D.season), 62, 248, 1150, 17, { c = K.SOFT })
    local you = U.text(U.card(60), "", 62, 274, 1150, 19)
    local rows, B = {}, { page = 1, pages = 1 }
    for k = 1, 10 do
        local y = 340 + (k - 1) * 54
        local g = U.card(k * 30)
        local r = { g = g }
        r.body = U.slant(g, 56, y, 1240, 48, K.TILE)
        r.pos = U.text(g, "", 78, y + 12, 104, 22)
        r.shield = U.pic(g, nil, 0, 0, 1, 1); r.y = y
        r.name = U.text(g, "", 262, y + 12, 420, 22)
        r.matches = U.text(g, "", 690, y + 15, 130, 17, { c = K.SOFT, a = "r" })
        r.kills = U.text(g, "", 850, y + 15, 130, 17, { c = K.SOFT, a = "r" })
        r.sr = U.text(g, "", 1010, y + 12, 250, 22, { a = "r" })
        rows[k] = r
    end
    local h = U.card(60)
    U.text(h, T("PLAYER"), 262, 316, 300, 14, { c = K.GREY })
    U.text(h, T("MATCHES"), 660, 316, 160, 14, { c = K.GREY, a = "r" })
    U.text(h, T("KILLS"), 820, 316, 160, 14, { c = K.GREY, a = "r" })
    U.text(h, "SR", 1010, 316, 250, 14, { c = K.GREY, a = "r" })
    local pageText
    local function paint(nPage, animate)
        B.page = math.max(1, math.min(B.pages, nPage))
        for k, r in ipairs(rows) do
            local pos = (B.page - 1) * 10 + k
            local e = B.list[pos]
            if e then
                local div = rankIndex(e.sr)
                r.body.tint(e.me and K.RED or K.TILE)
                U.set(r.pos, "#" .. pos, pos <= 3 and K.MEDAL[pos] or K.WHITE)
                U.set(r.name, e.name)
                U.set(r.matches, K.num(e.me and D.p.matches or e.matches)); U.set(r.kills, K.num(e.me and D.p.kills or e.kills))
                U.set(r.sr, K.num(e.sr), e.me and K.WHITE or RANKS[div].color)
                U.shield(nil, div, 222, r.y + 24, 38, 1, r.shield)
            end
            if animate then
                U.enter(r.g, k * 22, 300, 60, 0, nil, "board")
            else U.fade(r.g, e and 1 or 0) end
        end
        U.set(pageText, T("PAGE %s / %s", B.page, B.pages))
    end
    local function make()
        local size = D.settings.board
        B.list, B.mine = makeBoard(D.season, D.p.matches, D.player, D.p.sr, size)
        B.pages = math.max(1, math.ceil(#B.list / 10))
        U.set(title, T("TOP %s", K.num(size)))
        U.set(you, B.mine and T("YOU ARE #%s WITH %s SR", K.num(B.mine), K.num(D.p.sr))
            or T("NOT IN THE TOP %s YET: BEAT #%s (%s SR)", K.num(size), K.num(size), K.num(B.list[#B.list].sr)), B.mine and K.GREEN or K.WHITE)
        paint(1)
    end
    D.remakeBoard = function() B.list = nil end
    local f = U.card(60, 0, 30)
    local x = 56
    local function btn(label, w, action) U.sbutton(f, x, 906, w, 46, label, { size = 17 }, action); x = x + w + 2 end
    btn(T("TOP 10"), 160, function() paint(1, true) end)
    btn("<< 10", 140, function() paint(B.page - 10, true) end)
    btn(T("< PREV"), 160, function() paint(B.page - 1, true) end)
    btn(T("NEXT >"), 160, function() paint(B.page + 1, true) end)
    btn("10 >>", 140, function() paint(B.page + 10, true) end)
    btn(T("FIND ME"), 210, function()
        if B.mine then paint(math.ceil(B.mine / 10), true) else paint(B.pages, true); U.say(T("NOT IN IT"), K.GREY) end
    end)
    pageText = U.text(f, "", 1046, 919, 240, 18, { a = "r", c = K.SOFT })
    U.text(f, T("LOCAL RANKING: ITS SIZE IS IN THE SETTINGS. THE REAL PLAYERS ARE IN WORLD RANKING."), 62, 966, 1200, 15, { c = K.GREY })
    page.show = function() if not B.list then make() else paint(B.page) end end
end

-- ---------------- SETTINGS (bots, match, display, season, rules) ----------------
local function pageSettings(U, D)
    local K = BR95UI
    local page = U.newPage("settings")
    U.backdrop(page.g, "menu_keyart_quickplay_layer_00", { left = 0.95, width = 1920, flat = 0.55, floor = 420, dark = 0.9 })
    local s = D.settings
    local function save() saveSettings(s); state.settings = s end
    local function column(x, w) local g = U.card(x); U.box(g, x, 192, w, 790, K.INK, 0.62); U.box(g, x, 192, w, 3, D.rank.color, 1); return g end
    -- ON / OFF: the text, then a slanted switch whose knob slides
    local function toggle(g, x, y, w, key, name, sub)
        U.slant(g, x, y, w, 62, K.TILE)
        U.text(g, T(name), x + 32, y + 11, w - 170, 19)
        U.text(g, T(sub), x + 27, y + 37, w - 170, 13, { c = K.GREY })
        local sx = x + w - 136
        local rail = U.slant(g, sx, y + 16, 104, 30, K.LINE)
        local knob = U.slant(g, sx, y + 16, 56, 30, K.WHITE)
        local label = U.text(g, "", sx + 8, y + 22, 88, 15, { a = "c" })
        local at = s[key]
        local function paint(ms)
            local from, to = at, s[key]
            at = to
            rail.tint(to == 1 and K.GREEN or K.LINE, ms)
            U.set(label, to == 1 and T("ON") or T("OFF"), to == 1 and K.INK or K.SOFT)
            U.drop(key)
            -- the knob stops on the side, the word shows on the other
            U.tween(0, math.max(1, ms), K.E.out, function(e)
                local p = from + (to - from) * e
                knob.move(sx + 48 * p, y + 16, 56, 30)
                U.move(label, sx + 54 - 46 * p, y + 22, 44, 21)
            end, nil, key)
        end
        paint(0)
        U.button(x, y, w, 62, function() s[key] = 1 - s[key]; save(); paint(180) end)
    end
    -- a row of options, the picked one in white
    local function choice(g, x, y, w, options, get, pick, cols, size)
        local n = cols or #options
        local bw, h = (w + 7 * (n - 1)) / n, 44
        local list = {}
        local function paint() for k, b in ipairs(list) do if k == get() then b.paint(K.WHITE, K.INK) else b.paint(K.TILE2, K.SOFT) end end end
        for k, name in ipairs(options) do
            local row = math.floor((k - 1) / n)
            local bx = x + ((k - 1) % n) * (bw - 5)
            list[k] = U.sbutton(g, bx, y + row * 50, bw, h, name, { size = size or 17 }, function() pick(k); save(); paint() end)
        end
        paint()
    end

    -- ---- bots
    local LEVEL = { "RECRUIT", "EASY", "NORMAL", "HARD", "EXTREME" }
    local HELP = { "SLOW TO AIM, MISSES A LOT, LOW DAMAGE", "SLOWER AIM AND REACTION, LESS DAMAGE", "THE MOD'S BOTS, AS BEFORE",
        "SHARPER AIM, FASTER REACTION, MORE DAMAGE", "VERY SHARP AIM, INSTANT REACTION, HIGH DAMAGE" }
    local REACT, DAMAGE = { 350, 180, 60, 40, 25 }, { "0.9", "1.6", "3", "3.6", "4.2" }
    local ZONE = { "90 M", "105 M", "120 M", "150 M" }
    if not LEVEL[s.botlvl] then s.botlvl = 3 end
    if not ZONE[s.zone] then s.zone = 1 end
    local g = column(56, 590)
    U.section(g, T("SMART BOTS"), 76, 212)
    U.text(g, T("APPLIES NEXT MATCH"), 386, 216, 240, 14, { c = K.GREY, a = "r" })
    U.text(g, T("BOT LEVEL"), 78, 254, 400, 16, { c = K.SOFT })
    U.text(g, T("BOT ZONE AROUND YOU"), 78, 414, 400, 16, { c = K.SOFT })
    U.slant(g, 72, 506, 558, 196, K.TILE)
    U.text(g, T("NEXT MATCH"), 128, 520, 300, 15, { c = K.GREY })
    local big = U.text(g, "", 124, 542, 300, 34)
    local help = U.text(g, "", 112, 590, 500, 14, { c = K.SOFT })
    U.text(g, T("REACTION"), 106, 624, 120, 14, { c = K.GREY }); local react = U.text(g, "", 460, 624, 140, 15, { a = "r" })
    U.text(g, T("DAMAGE"), 100, 652, 120, 14, { c = K.GREY }); local damage = U.text(g, "", 460, 652, 134, 15, { a = "r" })
    local zoneBig = U.text(g, "", 430, 548, 180, 26, { a = "r", c = K.GOLD })
    local rBar, dBar = U.bar(g, 230, 628, 220, 10, D.rank.color), U.bar(g, 224, 656, 220, 10, D.rank.color)
    local function card(ms)
        local L = s.botlvl
        U.set(big, T(LEVEL[L])); U.set(help, T(HELP[L])); U.set(zoneBig, ZONE[s.zone])
        U.set(react, REACT[L] .. " MS"); U.set(damage, "x" .. DAMAGE[L])
        local a, b = D.botR or 0, D.botD or 0
        local ta, tb = 1 - (REACT[L] - 25) / 345, tonumber(DAMAGE[L]) / 4.2
        D.botR, D.botD = ta, tb
        U.drop("bots")
        U.tween(0, ms, K.E.out, function(e) rBar(a + (ta - a) * e); dBar(b + (tb - b) * e) end, nil, "bots")
    end
    local names = {}
    for k, v in ipairs(LEVEL) do names[k] = T(v) end
    choice(g, 72, 280, 558, names, function() return s.botlvl end, function(k) s.botlvl = k; card(260) end, 3)
    choice(g, 72, 440, 558, ZONE, function() return s.zone end, function(k) s.zone = k; card(260) end)
    card(1)
    -- season reset, under the bots
    U.section(g, T("SEASON"), 76, 730)
    U.text(g, T("RANK WIPE EVERY 45 DAYS, 13:00 (FRANCE)"), 78, 764, 550, 15, { c = K.SOFT })
    U.text(g, T("NEXT WIPE IN %s", K.span(D.left)), 78, 788, 550, 15, { c = K.GOLD })
    local armed, reset = 0, nil
    reset = U.sbutton(g, 72, 822, 558, 50, T("NEW SEASON (RESET SR)"), { c = 0x5A1A20, size = 18 }, function()
        local now = os.clock()
        if now - armed > 4 then
            armed = now; reset.set(T("CLICK AGAIN TO CONFIRM")); reset.paint(K.RED)
        else
            armed = 0; reset.paint(0x5A1A20)
            local ok, season = newSeason()
            reset.set(ok and T("SEASON %s STARTED: SR 0", season) or T("RESET FAILED"))
            U.say(T("SAVED: OPEN ANOTHER TAB, THEN COME BACK"), K.GOLD)
        end
    end)
    U.text(g, T("BACK TO BRONZE I WITH 0 SR. CLICK TWICE TO CONFIRM"), 78, 882, 550, 13, { c = K.GREY })
    U.text(g, T("ALL SETTINGS ARE SAVED AUTOMATICALLY"), 78, 948, 550, 13, { c = K.GREY })

    -- ---- match and display
    g = column(664, 590)
    U.section(g, T("MATCH"), 684, 212)
    toggle(g, 680, 250, 558, "ranked", "RANKED MODE", "OFF = MATCHES DO NOT CHANGE YOUR SR")
    toggle(g, 680, 320, 558, "spawnmsg", "RANK AT SPAWN", "YOUR RANK ON SCREEN WHEN YOU SPAWN")
    U.section(g, T("DISPLAY"), 684, 408)
    toggle(g, 680, 446, 558, "hud", "RANKED HUD", "YOUR SR ON SCREEN DURING THE MATCH")
    toggle(g, 680, 516, 558, "anim", "ANIMATED COLORS", "FLOWING COLOURS AND EMBERS")
    U.text(g, T("SPEED OF THE FLOWING COLOURS"), 686, 598, 550, 15, { c = K.SOFT })
    choice(g, 680, 622, 558, { T("SLOW"), T("NORMAL"), T("FAST") }, function() return s.speed end, function(k) s.speed = k end)
    U.text(g, T("RANKING SIZE (PLAYERS IN THE RANKING PAGE)"), 686, 690, 550, 15, { c = K.SOFT })
    local sizes = {}
    for k, sz in ipairs(BOARD_SIZES) do sizes[k] = K.num(sz) end
    choice(g, 680, 714, 558, sizes, function()
        for k, sz in ipairs(BOARD_SIZES) do if sz == s.board then return k end end
        return 0
    end, function(k) s.board = BOARD_SIZES[k]; if D.remakeBoard then D.remakeBoard() end end, 3)
    U.sbutton(g, 680, 846, 558, 50, T("LANGUAGE") .. ": " .. ((BR95RankedLang and BR95RankedLang.NAMES or { "ENGLISH" })[s.lang] or "ENGLISH"), { size = 18 }, function() U.show("language") end)

    -- ---- rules
    g = column(1272, 592)
    U.section(g, T("RULES"), 1292, 212)
    local rules = {
        { "KILLS", "KO +5, ELIMINATION +5, ASSIST +3 SR", "x3 BRONZE, x2.2 SILVER, x1.4 GOLD" },
        { "DEATHS", "BRONZE FREE, SILVER -2, GOLD -3, PLATINUM -4", "DIAMOND -5, CRIMSON -7, IRIDESCENT / TOP 250 -10" },
        { "PLACEMENT", "TOP 12 +20, TOP 8 +40, TOP 5 +60", "TOP 3 +80, 1ST +100 SR" },
        { "ENTRY COST", "SILVER 10-18, GOLD 23-33, PLATINUM 39-51", "DIAMOND 60-80, CRIMSON 90-110, ABOVE 120-295" },
        { "MIN KILLS", "PLATINUM 3, DIAMOND 12, CRIMSON 35", "IRIDESCENT 40, TOP 250 50" },
        { "MODE", "ONLY THE RANKED PLAYLIST COUNTS", "RESURGENCE QUADS, A NEW MAP EVERY WEEK" },
        { "RP", "3 PER KILL, +1 PER 8 SR, +100 PER RANK UP", "WIN STREAK UP TO +50%" },
        { "QUESTS", "DAILY AND SEASON QUESTS GIVE SR AND RP", "" },
    }
    for k, r in ipairs(rules) do
        local y = 252 + (k - 1) * 90
        U.slant(g, 1284, y, 568, 82, K.TILE)
        U.stroke(g, 1284, y, 82, 9, D.rank.color)
        U.text(g, T(r[1]), 1330, y + 10, 480, 17, { c = D.rank.color })
        U.text(g, T(r[2]), 1325, y + 34, 510, 14, { c = K.SOFT })
        U.text(g, T(r[3]), 1320, y + 56, 510, 14, { c = K.SOFT })
    end
end

-- ---------------- LANGUAGE ----------------
local function pageLanguage(U, D)
    local K = BR95UI
    local page = U.newPage("language")
    U.backdrop(page.g, "menu_keyart_wz_layer_00", { left = 0.6, flat = 0.3 })
    U.text(U.card(60), T("CHOOSE YOUR LANGUAGE"), 160, 214, 1600, 48, { a = "c" })
    local L = rawget(_G, "BR95RankedLang")
    local names, now = L and L.NAMES or { "ENGLISH" }, L and L.lang or 1
    local list = {}
    local function paint() for k, b in ipairs(list) do if k == now then b.paint(K.WHITE, K.INK) else b.paint(K.TILE2, K.WHITE) end end end
    for k, name in ipairs(names) do
        local col, row = (k - 1) % 2, math.floor((k - 1) / 2)
        local x = (k == #names and #names % 2 == 1) and 690 or (410 + col * 560 - row * 10)
        list[k] = U.sbutton(U.card(x), x, 330 + row * 116, 540, 92, name, { size = 30 }, function()
            now = k
            D.settings.lang = k; saveSettings(D.settings)
            pcall(function() L.load() end)
            paint()
            U.say(T("SAVED: OPEN ANOTHER TAB, THEN COME BACK"), K.GREEN)
        end)
    end
    paint()
end

local function build(controller)
    local K = BR95UI
    pcall(function() BR95RankedLang.load() end)
    -- everything the pages show
    local D = { settings = loadSettings(), p = readProfile(), rp = readRP(), history = readHistory(), day = today(), banned = isBanned() }
    D.season, D.left, D.start = checkSeason()
    D.p = readProfile()                       -- (a wipe may just have put it back to 0)
    D.i = rankIndex(D.p.sr)
    D.rank = RANKS[D.i]
    D.list = steps()
    D.at = stepOf(D.list, D.p.sr)
    D.cur, D.nextStep = D.list[D.at], D.list[D.at + 1]
    D.streak, D.bestStreak = readStreak()
    D.quests, D.qs, D.today, D.seasonHistory = dailyQuests(D.day), readQuestState(D.day), {}, {}
    for _, m in ipairs(D.history) do
        if math.floor(m.time / 86400) == D.day then D.today[#D.today + 1] = m end
        if m.time >= D.start then D.seasonHistory[#D.seasonHistory + 1] = m end
    end
    local left = 86400 - (os.time() % 86400)
    D.resetText = math.floor(left / 3600) .. "H " .. string.format("%02d", math.floor((left % 3600) / 60)) .. "M"
    D.sq, D.claims = Q.seasonQuests(), Q.readSeasonClaims(D.season)
    -- (one value per family: the 200 quests share 10 counters)
    local values = {}
    function D.sqValue(q)
        if not values[q.family] then values[q.family] = q.family.value(D.seasonHistory) end
        return math.min(q.goal, values[q.family])
    end
    function D.sqCounts()
        local done, claimed = 0, 0
        for i, q in ipairs(D.sq) do
            if D.sqValue(q) >= q.goal then done = done + 1 end
            if D.claims:sub(i, i) == "1" then claimed = claimed + 1 end
        end
        return done, claimed
    end
    D.player = "PLAYER"
    pcall(function()
        local json = readText("jupiter/settings.json") or ""
        local name, tag = json:match('"username"%s*:%s*"([^"]*)"'), json:match('"clanTag"%s*:%s*"([^"]*)"')
        if name and name ~= "" then D.player = ((tag and tag ~= "") and ("[" .. tag .. "] ") or "") .. name end
    end)
    D.player = string.upper(D.player)

    local U, root = K.new(MENU, controller, D.rank.color)
    -- parts whose colour flows (Iridescent and Top 250)
    local flowing = {}
    function D.flow(el) flowing[#flowing + 1] = el; return el end
    local refreshers = {}
    function D.onRefresh(fn) refreshers[#refreshers + 1] = fn end
    function D.paintQuestStates()
        for k, el in ipairs(D.questState or {}) do
            local q = D.questText[k]
            local claimed = D.qs.c[k] == 1
            U.set(el, claimed and T("CLAIMED") or (q.done and T("READY") or (q.val .. " / " .. q.goal)), claimed and K.GREY or (q.done and K.GREEN or K.SOFT))
        end
    end
    function D.refresh()
        for _, fn in ipairs(refreshers) do pcall(fn) end
        D.paintQuestStates()
        U.refreshRP()
    end

    -- the copy of the ranked lobby (br95_ranked_official_post.lua) only opens REWARDS and RANKING
    local lite = state.lite
    local tabs = { { "rewards", T("REWARDS"), 214 }, { "ranking", T("RANKING"), 190 } }
    if lite then pageRewards(U, D); pageRanking(U, D)
    else
        pageOverview(U, D); pageQuests(U, D); pageSeason(U, D); pageRewards(U, D)
        local stats = rawget(_G, "BR95RankedStats")
        if type(stats) == "table" then stats.build(U, D, state.shared) end
        pageRanking(U, D); pageSettings(U, D); pageLanguage(U, D)
        tabs = { { "overview", T("OVERVIEW"), 178 }, { "quests", T("QUESTS"), 158 }, { "rewards", T("REWARDS"), 214 },
        { "stats", T("STATS"), 180 }, { "ranking", T("RANKING"), 190 }, { "settings", T("SETTINGS"), 176 }, { "language", T("LANGUAGE"), 170 } }
    end
    local bar = U.nav(tabs, function(name) if not U.busy then U.show(name) end end)
    U.wallet(bar)
    U.finish()
    D.refresh()

    -- flowing colours
    local RAINBOW = { 0xB57CFF, 0xF07CFF, 0xEDEDF7, 0x6FF0E4, 0xFFE08A, 0x7FA2FF, 0xD0A0FF }
    local GOLDEN = { 0xF2C14E, 0xFFD27A, 0xFFF0B0, 0xE8A93A, 0xFF5A66, 0xFFD27A, 0xF7DC8C }
    if D.i >= IRIS then
        local pal, step, wait = (D.i == TOP) and GOLDEN or RAINBOW, 0, 0
        U.animate(function(_, dt)
            local live = state.settings or D.settings
            if live.anim ~= 1 then return end
            wait = wait - dt
            if wait > 0 then return end
            local ms = ({ 900, 520, 260 })[math.max(1, math.min(3, live.speed or 2))]
            wait, step = ms, step + 1
            for k, el in ipairs(flowing) do
                local c = pal[(step + k) % #pal + 1]
                if el.tint then el.tint(c, ms) else U.tint(el, c, ms) end
            end
        end)
    end

    -- a new best step since the last visit of this tab this season: the promotion scene
    U.after(1300, function()
        local season, seen = (readText(SEEN_FILE) or ""):match("^BR95RN1|(%d+)|(%d+)|END")
        season, seen = tonumber(season), tonumber(seen)
        if season ~= D.season then seen = nil end
        if not lite and (not seen or D.at > seen) then writeText(SEEN_FILE, "BR95RN1|" .. D.season .. "|" .. D.at .. "|END") end
        if seen and not lite and D.at > seen and D.list[seen] and not U.busy and not D.banned then
            U.promote(D.list[seen].idx, D.i, stepLabel(D.cur), K.num(D.p.sr) .. " SR")
        end
    end, "seen")

    state.settings = D.settings
    -- lets the official ranked lobby open one of our pages (numbers of PAGE)
    local function open(k) if U.pages[PAGE[k] or ""] then U.show(PAGE[k]) end end
    state.openView, state.showView = open, open
    -- (the hidden copy draws nothing before one of its pages is asked)
    if not lite then U.show("overview") end
    return root
end

-- shared with the lobby card (br95_ranked_lobby_post.lua)
state.shared = { RANKS = RANKS, readProfile = readProfile, rankIndex = rankIndex, steps = steps, stepOf = stepOf,
    stepLabel = stepLabel, shieldName = shieldName, tierOverlay = tierOverlay, percentText = percentText,
    font = font, SR_ICON = SR_ICON, STAR_ICON = STAR_ICON, readRP = readRP, isBanned = isBanned }

-- the game does not load the files in the order of their names: the tab waits in a queue for the kit
BR95UITabs = BR95UITabs or {}
BR95UITabs[#BR95UITabs + 1] = { state, { menu = MENU, name = "RANKED", build = build,
    -- every Warzone lobby (not the multiplayer ones)
    hidden = function()
        local ok, d = pcall(LeaguePlayUtils.GetLeaguePlayTypeAndMode, 0)
        return ok and type(d) == "table" and d.gamemode ~= 128
    end } }
if BR95UI then BR95UI.installTabs() end
