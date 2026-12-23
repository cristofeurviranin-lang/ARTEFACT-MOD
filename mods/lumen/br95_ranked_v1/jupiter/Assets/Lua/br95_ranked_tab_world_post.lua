-- BR95 World Ranking (Ranked 0.6, new look in 0.7): WORLD RANKING tab of the ranked lobby
-- (after EVENTS), the online ladder of Ranked Warzone. Look: br95_ranked_kit_post.lua.
-- The game has no internet: a small job of the ARTEFACT launcher (core.py --wz-sync, Python,
-- set up by the launcher when the Ranked mod is installed, started with Windows) sends this
-- PC's SR and profile to the server (Supabase) and downloads the ladder. There is no way to
-- leave the ranking: once made, a profile stays in it. Files in jupiter/IO:
--   br95_wr_profile.txt  written here  BR95WP1|joined|name|country|avatar|banner|title|weapon|discord|END
--   br95_wr_request.txt  written here  any change = the sync refreshes at once
--   br95_wr_board.txt    read here     BR95WB1|fetched|total|season|END, then P|... rows (M| = this PC
--                                      outside the list): place|id|name|country|sr|best|matches|kills|
--                                      deaths|wins|avatar|banner|title|weapon|bot|updated|created|discord
--   br95_wr_status.txt   read here     BR95WS1|state|message|time|END (heartbeat of the sync)
--   br95_wr_id.txt       read here     BR95WI1|id|secret|END (which row is this PC)
--   br95_wr_hint.txt     read here     BR95WH1|CC|END (Windows region: country picked first)
-- First visit: a profile wizard (pseudo, nationality, avatar, banner, title, favorite
-- weapon, Discord). Every player (and the server's bots, tagged BOT) can be clicked to
-- see his profile. Avatar / banner / weapon / flag = game item ids (LOOT images), title =
-- index in TITLES: the lists must stay the same for every player (only add at the end).
-- The file name sorts after br95_ranked_tab_events_post.lua: the tab goes after EVENTS.
if BR95WorldRanking then return end
local state = { installed = false }
BR95WorldRanking = state

local IO = "jupiter/IO/"
local PROFILE_FILE = IO .. "br95_wr_profile.txt"
local BOARD_FILE = IO .. "br95_wr_board.txt"
local STATUS_FILE = IO .. "br95_wr_status.txt"
local ID_FILE = IO .. "br95_wr_id.txt"
local HINT_FILE = IO .. "br95_wr_hint.txt"
local REQUEST_FILE = IO .. "br95_wr_request.txt"
local MENU = "BR95WorldRankingMenu"

-- code, name, flag emblem item id (0 = no flag in the game: a code chip instead)
local COUNTRIES = {
    { "AL", "ALBANIA", 10058 }, { "DZ", "ALGERIA", 0 }, { "AR", "ARGENTINA", 9800 }, { "AM", "ARMENIA", 9608 },
    { "AU", "AUSTRALIA", 10040 }, { "AT", "AUSTRIA", 9660 }, { "BE", "BELGIUM", 10279 }, { "BR", "BRAZIL", 10288 },
    { "CM", "CAMEROON", 0 }, { "CA", "CANADA", 9621 }, { "CL", "CHILE", 10229 }, { "CN", "CHINA", 9614 },
    { "CO", "COLOMBIA", 9619 }, { "HR", "CROATIA", 0 }, { "CZ", "CZECHIA", 9801 }, { "DK", "DENMARK", 10382 },
    { "EC", "ECUADOR", 9571 }, { "EG", "EGYPT", 0 }, { "FI", "FINLAND", 9721 }, { "FR", "FRANCE", 9791 },
    { "DE", "GERMANY", 9754 }, { "GR", "GREECE", 9642 }, { "HU", "HUNGARY", 10023 }, { "IN", "INDIA", 9852 },
    { "ID", "INDONESIA", 0 }, { "IE", "IRELAND", 9890 }, { "IL", "ISRAEL", 9981 }, { "IT", "ITALY", 9647 },
    { "CI", "IVORY COAST", 0 }, { "JP", "JAPAN", 9477 }, { "KW", "KUWAIT", 10356 }, { "LV", "LATVIA", 9499 },
    { "LB", "LEBANON", 0 }, { "LU", "LUXEMBOURG", 0 }, { "MX", "MEXICO", 0 }, { "MA", "MOROCCO", 0 },
    { "NL", "NETHERLANDS", 10000 }, { "NZ", "NEW ZEALAND", 9677 }, { "NO", "NORWAY", 9862 }, { "PK", "PAKISTAN", 9617 },
    { "PE", "PERU", 9695 }, { "PH", "PHILIPPINES", 10239 }, { "PL", "POLAND", 9923 }, { "PT", "PORTUGAL", 10436 },
    { "QA", "QATAR", 0 }, { "RO", "ROMANIA", 10402 }, { "RU", "RUSSIA", 0 }, { "SA", "SAUDI ARABIA", 0 },
    { "SN", "SENEGAL", 0 }, { "RS", "SERBIA", 0 }, { "SG", "SINGAPORE", 9901 }, { "SK", "SLOVAKIA", 10137 },
    { "KR", "SOUTH KOREA", 9615 }, { "ES", "SPAIN", 9529 }, { "SE", "SWEDEN", 9887 }, { "CH", "SWITZERLAND", 0 },
    { "TH", "THAILAND", 10065 }, { "TN", "TUNISIA", 0 }, { "TR", "TURKEY", 9826 }, { "AE", "UAE", 0 },
    { "UA", "UKRAINE", 23264 }, { "GB", "UNITED KINGDOM", 10371 }, { "US", "UNITED STATES", 10366 },
    { "VE", "VENEZUELA", 9541 }, { "VN", "VIETNAM", 10114 },
}
local AVATARS = { 30288, 30556, 30875, 30878, 31325, 37390, 39199, 43417, 43573, 44500, 49344, 51693, 51695, 51697,
    51699, 51703, 51705, 51707, 51709, 51711, 52010, 52019, 52031, 53512, 56982, 57070, 58156, 58158 }
local BANNERS = { 17523, 17524, 17525, 17526, 17527, 17528, 17529, 17531, 17535, 21345, 21346, 21347, 21348, 21349,
    21350, 21351, 21352, 21353 }
local TITLES = { "ROOKIE", "SNIPER", "RUSHER", "CAMPER", "SUPPORT", "SQUAD LEADER", "LONE WOLF", "TRYHARD",
    "CLUTCH KING", "HEADHUNTER", "SLIDE MASTER", "LOOT GOBLIN", "REBIRTH LEGEND", "SWEAT", "CHILL PLAYER",
    "HUMAN AIMBOT", "ENTRY FRAGGER", "SHOT CALLER", "MEDIC", "STRATEGIST", "ROOF KING", "PREDATOR", "GHOST",
    "FINAL CIRCLE GOD" }
local WEAPONS = { 17180, 17181, 17182, 17183, 17184, 17185, 17186, 17187, 17189, 17190, 17191, 17192, 17193, 17194,
    17197, 17198, 17199, 17202, 17203, 17205, 17207, 17208, 17209, 17210, 17211, 17212, 17213, 17214, 17216, 17218,
    24669, 24670, 24677, 25498, 29641, 30275, 32080, 32081, 46570, 46989, 48518, 49649, 49835, 49909, 49948, 57063,
    58072, 58297, 58665, 60287, 64105, 65145 }

local COUNTRY_BY = {}
for _, c in ipairs(COUNTRIES) do COUNTRY_BY[c[1]] = { name = c[2], flag = c[3] } end

-- ------------------------------------------------------------------
-- files
-- ------------------------------------------------------------------
local function readText(path)
    local text
    pcall(function()
        local f = io.open(path, "r")
        if f then text = f:read("*a"); f:close() end
    end)
    return text
end

local function writeText(path, text)
    return pcall(function()
        local f = io.open(path, "w")
        if not f then error("open") end
        f:write(text); f:close()
    end)
end

local function now()
    local ok, t = pcall(os.time)
    return ok and tonumber(t) or 0
end

-- "a|b||c" -> { "a", "b", "", "c" }
local function fields(line)
    local f = {}
    for part in ((line or "") .. "|"):gmatch("([^|]*)|") do f[#f + 1] = part end
    return f
end

local function readProfile()
    local f = fields((readText(PROFILE_FILE) or ""):match("^[^\r\n]*"))
    if f[1] ~= "BR95WP1" or #f < 10 then return nil end
    return { joined = f[2] == "1", name = f[3], country = f[4], avatar = tonumber(f[5]) or 0,
        banner = tonumber(f[6]) or 0, title = tonumber(f[7]) or 0, weapon = tonumber(f[8]) or 0, discord = f[9] }
end

local function writeProfile(p)
    return writeText(PROFILE_FILE, table.concat({ "BR95WP1", p.joined and 1 or 0, p.name, p.country, p.avatar,
        p.banner, p.title, p.weapon, p.discord, "END" }, "|"))
end

local function readBoard()
    local text = readText(BOARD_FILE)
    if not text then return nil end
    local board = { list = {}, fetched = 0, total = 0, season = 0 }
    for line in text:gmatch("[^\r\n]+") do
        local f = fields(line)
        if f[1] == "BR95WB1" then
            board.fetched, board.total, board.season = tonumber(f[2]) or 0, tonumber(f[3]) or 0, tonumber(f[4]) or 0
        elseif (f[1] == "P" or f[1] == "M") and #f >= 20 then
            local e = { place = tonumber(f[2]) or 0, id = f[3], name = f[4], country = f[5], sr = tonumber(f[6]) or 0,
                best = tonumber(f[7]) or 0, matches = tonumber(f[8]) or 0, kills = tonumber(f[9]) or 0,
                deaths = tonumber(f[10]) or 0, wins = tonumber(f[11]) or 0, avatar = tonumber(f[12]) or 0,
                banner = tonumber(f[13]) or 0, title = tonumber(f[14]) or 0, weapon = tonumber(f[15]) or 0,
                bot = f[16] == "1", updated = tonumber(f[17]) or 0, created = tonumber(f[18]) or 0, discord = f[19],
                banned = f[20] == "1" }
            if f[1] == "P" then board.list[#board.list + 1] = e else board.me = e end
        end
    end
    return board
end

local function readStatus()
    local f = fields((readText(STATUS_FILE) or ""):match("^[^\r\n]*"))
    if f[1] ~= "BR95WS1" then return nil end
    return { state = f[2] or "", message = f[3] or "", time = tonumber(f[4]) or 0 }
end

local function myId()
    return (readText(ID_FILE) or ""):match("^BR95WI1|([^|]+)|")
end

-- local SR / matches / kills (br95_ranked.txt), for my card before the server knows me
local function localStats()
    local sr, m, k = (readText(IO .. "br95_ranked.txt") or ""):match("^BR95R1|(%-?%d+)|(%-?%d+)|(%-?%d+)|")
    return tonumber(sr) or 0, tonumber(m) or 0, tonumber(k) or 0
end

local function request()
    writeText(REQUEST_FILE, "BR95WQ1|" .. now() .. "|" .. math.random(1, 999999) .. "|END")
end

-- name allowed by the server: 3..16 of A-Z a-z 0-9 _ . -
local function cleanName(s) return (tostring(s or ""):gsub("[^%w_%.%-]", "")):sub(1, 16) end

local function lumenName()
    local json = readText("jupiter/settings.json") or ""
    return cleanName(json:match('"username"%s*:%s*"([^"]*)"'))
end

-- ------------------------------------------------------------------
-- pages (look and animations: br95_ranked_kit_post.lua)
-- ------------------------------------------------------------------
local CHIP = { 0x4FA3FF, 0xE0303A, 0x5ED082, 0xFFB020, 0xB061FF, 0x5FE0C8 }

-- flag emblem of the game, or a coloured chip with the country code; set(code [, x, y, size])
local function flag(U, g, x, y, size)
    local K = BR95UI
    local F = { x = x, y = y, size = size }
    F.chip = U.box(g, x, y + size * 0.17, size, size * 0.66, K.LINE, 0)
    F.code = U.text(g, "", x - 6, y + size / 2 - size * 0.18 - 1, size + 12, math.max(11, math.floor(size * 0.36)), { a = "c" })
    F.pic = U.pic(g, nil, x, y, size, size)
    function F.set(code, nx, ny)
        if nx then
            F.x, F.y = nx, ny
            U.move(F.chip, nx, ny + size * 0.17, size, size * 0.66); U.move(F.pic, nx, ny, size, size)
            U.move(F.code, nx - 6, ny + size / 2 - size * 0.18 - 1, size + 12, size * 0.36 + 6)
        end
        local c = COUNTRY_BY[code or ""]
        if U.image(F.pic, c and K.itemImage(c.flag)) then
            U.fade(F.chip, 0); U.set(F.code, "")
        else
            local n = code and #code == 2 and (code:byte(1) + code:byte(2)) % #CHIP + 1 or 1
            U.tint(F.chip, CHIP[n]); U.fade(F.chip, (code and code ~= "") and 1 or 0); U.set(F.code, code or "")
        end
    end
    return F
end

-- BOT / BAN tag
local function tagOf(U, g, x, y)
    local K = BR95UI
    local t = { shape = U.slant(g, x, y, 58, 20, K.GREY, 0), text = U.text(g, "", x + 4, y + 3, 50, 12, { a = "c" }) }
    function t.set(e)
        local bot, ban = e and e.bot, e and e.banned and not e.bot
        t.shape.tint(ban and K.RED or K.GREY); t.shape.fade((bot or ban) and 1 or 0)
        U.set(t.text, bot and "BOT" or (ban and "BAN" or ""), ban and K.WHITE or K.INK)
    end
    return t
end

-- ---------------- RANKING ----------------
local PER = 11                                          -- rows of a page (page 1: the 3 first in big + 6)
local function pageBoard(U)
    local K = BR95UI
    local page = U.newPage("board")
    U.backdrop(page.g, "menu_keyart_ranked_250_layer_00", { mode = "right", left = 0.97, width = 1560 })
    local B = { page = 1, filter = "global", big = {}, rows = {}, list = {} }
    U.B = B
    U.text(U.card(60), "WORLD RANKING", 58, 186, 1000, 54)
    B.info = U.text(U.card(60), "", 62, 252, 860, 17, { c = K.SOFT })
    local f = U.card(900, 0, -30)
    B.global = U.sbutton(f, 938, 240, 176, 42, "GLOBAL", { size = 17 }, function() B.filter = "global"; B.page = 1; U.refreshBoard(true) end)
    B.country = U.sbutton(f, 1108, 240, 214, 42, "MY COUNTRY", { size = 17 }, function() B.filter = "country"; B.page = 1; U.refreshBoard(true) end)

    -- the first 3
    for k = 1, 3 do
        local y, w = 304 + (k - 1) * 92, 1262 - (k - 1) * 26
        local g = U.card(40 + k * 30)
        local r = { g = g }
        r.b = U.button(70, y, w - 30, 86, function() if r.e then U.openProfile(r.e) end end, function(on) r.body.tint(on and K.TILE2 or (r.me and 0x5A1A20 or K.TILE), 90) end)
        r.body = U.slant(g, 56, y, w, 86, K.TILE)
        U.slant(g, 56, y, 116, 86, K.MEDAL[k])
        U.text(g, tostring(k), 72, y + 18, 84, 46, { a = "c", c = K.INK })
        r.avatar = U.pic(g, nil, 192, y + 9, 68, 68)
        r.flag = flag(U, g, 276, y + 14, 32)
        r.name = U.text(g, "", 320, y + 15, 380, 28)
        r.title = U.text(g, "", 278, y + 54, 330, 14, { c = K.SOFT })
        r.tag = tagOf(U, g, 640, y + 54)
        r.shield = U.pic(g, nil, 0, 0, 1, 1); r.sy = y + 43
        r.div = U.text(g, "", 790, y + 16, 200, 16)
        r.kd = U.text(g, "", 790, y + 46, 220, 14, { c = K.GREY })
        r.sr = U.text(g, "", 980, y + 25, w - 980 + 56 - 40, 32, { a = "r" })
        B.big[k] = r
    end
    for k = 1, PER do
        local y = 310 + (k - 1) * 54
        local g = U.card(60 + k * 26)
        local r = { g = g }
        r.b = U.button(70, y, 1210, 48, function() if r.e then U.openProfile(r.e) end end, function(on) r.body.tint(on and K.TILE2 or (r.me and K.RED or K.TILE), 90) end)
        r.body = U.slant(g, 56, y, 1240, 48, K.TILE)
        r.place = U.text(g, "", 76, y + 13, 92, 20)
        r.flag = flag(U, g, 176, y + 9, 30)
        r.avatar = U.pic(g, nil, 218, y + 4, 40, 40)
        r.name = U.text(g, "", 272, y + 6, 340, 18)
        r.title = U.text(g, "", 270, y + 29, 340, 12, { c = K.GREY })
        r.tag = tagOf(U, g, 640, y + 14)
        r.shield = U.pic(g, nil, 0, 0, 1, 1); r.sy = y + 24
        r.div = U.text(g, "", 760, y + 15, 170, 15)
        r.kd = U.text(g, "", 930, y + 15, 120, 15, { c = K.SOFT, a = "r" })
        r.sr = U.text(g, "", 1060, y + 13, 206, 20, { a = "r" })
        B.rows[k] = r
    end
    B.empty = U.text(U.card(60), "", 60, 560, 1240, 20, { a = "c", c = K.SOFT })
    local n = U.card(60, 0, 30)
    U.sbutton(n, 56, 924, 130, 46, "TOP", { size = 17 }, function() B.page = 1; U.refreshBoard(true) end)
    U.sbutton(n, 180, 924, 160, 46, "< PREV", { size = 17 }, function() B.page = B.page - 1; U.refreshBoard(true) end)
    B.pageText = U.text(n, "", 344, 938, 210, 18, { a = "c", c = K.SOFT })
    U.sbutton(n, 558, 924, 160, 46, "NEXT >", { size = 17 }, function() B.page = B.page + 1; U.refreshBoard(true) end)
    U.sbutton(n, 712, 924, 200, 46, "FIND ME", { size = 17 }, function()
        for i, e in ipairs(B.list) do
            if e.id == U.id then B.page = i <= 9 and 1 or 2 + math.floor((i - 10) / PER); U.refreshBoard(true); return end
        end
        U.say((U.board and U.board.me) and ("YOU ARE #" .. U.board.me.place .. " (OUTSIDE THIS LIST)") or "YOU ARE NOT IN THE LIST YET", K.SOFT)
    end)
    U.sbutton(n, 906, 924, 200, 46, "REFRESH", { size = 17 }, function() request(); U.say("REFRESHING...", K.SOFT) end)

    -- my card and the state of the sync, bottom right
    local m = U.card(1500, 60)
    U.slant(m, 1372, 762, 500, 142, K.TILE)
    B.meEdge = U.stroke(m, 1372, 762, 142, 14, K.RED)
    U.button(1400, 762, 440, 142, function() U.openMine() end)
    B.meAvatar = U.pic(m, nil, 1434, 780, 84, 84)
    B.meName = U.text(m, "", 1534, 778, 316, 22)
    B.mePlace = U.text(m, "", 1530, 810, 316, 16, { c = K.SOFT })
    B.meSR = U.text(m, "", 1524, 836, 316, 16)
    B.syncDot = U.box(m, 1410, 922, 12, 12, K.GREEN, 1)
    B.sync = U.text(m, "", 1432, 918, 420, 16)
    B.syncInfo = U.text(m, "", 1410, 942, 450, 14, { c = K.GREY })

    local function fill(r, e, big)
        r.e, r.me = e, e ~= nil and e.id == U.id
        r.b.enable(e ~= nil)
        U.off(r.g, e == nil)
        if not e then return end
        local idx, _, label, color = K.division(e.sr)
        r.body.tint(r.me and (big and 0x5A1A20 or K.RED) or K.TILE)
        r.flag.set(e.country)
        U.image(r.avatar, K.itemImage(e.avatar))
        U.set(r.name, e.name); U.set(r.title, TITLES[e.title] or "")
        r.tag.set(e)
        U.shield(nil, idx, big and 744 or 732, r.sy, big and 66 or 38, 1, r.shield)
        U.set(r.div, label, (r.me and not big) and K.WHITE or color)
        local kd = string.format("%.2f", e.kills / math.max(1, e.deaths))
        U.set(r.kd, big and (kd .. " K/D    " .. K.num(e.matches) .. " MATCHES") or (kd .. " K/D"))
        U.set(r.sr, K.num(e.sr) .. " SR", (r.me and not big) and K.WHITE or color)
        if r.place then U.set(r.place, "#" .. e.place) end
    end

    function U.refreshBoard(animate)
        local board, mine = U.board, U.profile and U.profile.country or ""
        local list = {}
        for _, e in ipairs(board and board.list or {}) do
            if B.filter == "global" or e.country == mine then list[#list + 1] = e end
        end
        B.list = list
        local pages = 1 + math.max(0, math.ceil((#list - 9) / PER))
        B.page = math.max(1, math.min(pages, B.page))
        local g = B.filter == "global"
        B.global.paint(g and K.WHITE or K.TILE2, g and K.INK or K.SOFT)
        B.country.paint(g and K.TILE2 or K.WHITE, g and K.SOFT or K.INK)
        -- info line: warnings first
        local st, info, color = U.syncState_, "", K.SOFT
        if st == "BANNED" then info, color = "BANNED BY ARTEFACT ANTI-CHEAT: MODIFIED FILES", K.RED
        elseif U.profile and U.profile.joined and st == "NAMETAKEN" then info, color = "THIS PSEUDO IS ALREADY TAKEN: EDIT YOUR PROFILE", K.RED
        elseif st == "OFF" then info, color = "THE RANKING CANNOT UPDATE: OPEN THE ARTEFACT LAUNCHER ONCE", K.RED
        elseif board then info = "SEASON " .. board.season .. ",  " .. K.num(board.total) .. " PLAYERS,  UPDATED " .. K.ago(board.fetched) end
        U.set(B.info, info, color)
        local first = B.page == 1
        for k, r in ipairs(B.big) do fill(r, first and list[k] or nil, true) end
        for k, r in ipairs(B.rows) do
            -- page 1: the 5 first small rows are under the 3 big ones
            local i = 9 + (B.page - 2) * PER + k
            if first then i = k > 5 and k - 2 or 0 end
            fill(r, list[i])
        end
        if animate then
            U.drop("rows")
            for k, r in ipairs(B.big) do if r.e then U.enter(r.g, k * 40, 340, 70, 0, nil, "rows") end end
            for k, r in ipairs(B.rows) do if r.e then U.enter(r.g, 60 + k * 22, 320, 70, 0, nil, "rows") end end
        end
        U.set(B.empty, not board and ((st == "OFF") and "NO RANKING YET: OPEN THE ARTEFACT LAUNCHER ONCE" or "LOADING THE RANKING...")
            or (#list == 0 and ((B.filter == "country") and "NOBODY FROM YOUR COUNTRY YET" or "NOBODY IN THE RANKING YET") or ""))
        U.set(B.pageText, "PAGE " .. B.page .. " / " .. pages)
    end
    -- (the rows come in with the other cards of the page)
    page.show = function() U.drop("rows"); U.refreshBoard(false) end
end

-- ---------------- PROFILE (any player) ----------------
local function pageProfile(U)
    local K = BR95UI
    local page = U.newPage("profile")
    U.backdrop(page.g, "menu_keyart_ranked_250_layer_00", { mode = "right", left = 0.97, width = 1920, flat = 0.5, floor = 620, dark = 0.9 })
    local P = { tiles = {}, info = {} }
    -- banner (4:1), avatar over its corner, who it is
    local g = U.card(60)
    U.box(g, 56, 190, 980, 245, K.TILE, 1)
    P.banner = U.pic(g, nil, 56, 190, 980, 245)
    P.line = U.box(g, 56, 435, 980, 5, K.RED, 1)
    local a = U.card(120, 0, 40, K.E.back)
    P.frame = U.box(a, 88, 356, 188, 188, K.RED, 1)
    U.box(a, 92, 360, 180, 180, K.INK, 1)
    P.avatar = U.pic(a, nil, 92, 360, 180, 180)
    local w = U.card(300)
    P.name = U.text(w, "", 300, 456, 730, 46)
    P.title = U.text(w, "", 302, 516, 420, 19, { c = K.SOFT })
    P.flag = flag(U, w, 300, 550, 34)
    P.country = U.text(w, "", 346, 558, 330, 18, { c = K.SOFT })
    P.discord = U.text(w, "", 700, 558, 330, 17, { c = 0x8C9EFF, a = "r" })
    P.tag = tagOf(U, w, 960, 518)
    -- division
    local d = U.card(1060, 60)
    U.slant(d, 1044, 190, 820, 250, K.TILE)
    P.edge = U.stroke(d, 1044, 190, 250, 16, K.RED)
    P.shield = U.pic(d, nil, 0, 0, 1, 1)
    P.div = U.text(d, "", 1400, 214, 410, 34)
    P.sr = U.text(d, "", 1400, 262, 410, 48)
    P.place = U.text(d, "", 1400, 328, 410, 20)
    P.best = U.text(d, "", 1400, 362, 400, 16, { c = K.SOFT })
    P.season = U.text(d, "", 1400, 390, 390, 15, { c = K.GREY })
    -- numbers
    for k, name in ipairs({ "MATCHES", "WINS", "WIN RATE", "KILLS", "DEATHS", "K/D", "KILLS / MATCH" }) do
        local x = 44 + (k - 1) * 257
        local t = U.card(x, 0, 40, K.E.back)
        U.slant(t, x, 626, 276, 116, K.TILE)
        P.tiles[k] = U.text(t, "", x + 44, 646, 200, 36)
        U.text(t, name, x + 30, 702, 210, 15, { c = K.GREY })
    end
    -- weapon and details
    local q = U.card(60)
    U.slant(q, 44, 760, 900, 196, K.TILE)
    U.section(q, "FAVORITE WEAPON", 114, 778)
    P.weapon = U.pic(q, nil, 108, 812, 264, 132)
    P.weaponName = U.text(q, "", 420, 862, 470, 26)
    local i = U.card(960, 60)
    U.slant(i, 930, 760, 934, 196, K.TILE)
    U.section(i, "PLAYER INFO", 1000, 778)
    for k = 1, 3 do P.info[k] = U.text(i, "", 996 - k * 10, 780 + k * 38, 560, 17, { c = K.SOFT }) end
    U.sbutton(i, 1590, 826, 236, 50, "BACK", { size = 19 }, function() U.show("board") end)
    P.edit = U.sbutton(i, 1574, 888, 236, 50, "EDIT PROFILE", { size = 19 }, function() U.openSetup() end)

    function U.openProfile(e)
        P.e = e
        U.show("profile")
    end
    page.show = function(base)
        local e = P.e
        if not e then return end
        local me = e.id == U.id or e.local_
        U.navTo(me and "profile" or "board")
        local idx, _, label, color = K.division(e.sr)
        U.image(P.banner, K.itemImage(e.banner)); U.image(P.avatar, K.itemImage(e.avatar))
        U.tint(P.line, color); U.tint(P.frame, color); P.edge.tint(color)
        U.set(P.name, e.name); U.set(P.title, TITLES[e.title] or "")
        P.flag.set(e.country); P.tag.set(e)
        U.set(P.country, (COUNTRY_BY[e.country] and COUNTRY_BY[e.country].name) or e.country or "")
        U.set(P.discord, (e.discord and e.discord ~= "") and ("DISCORD  " .. e.discord) or "")
        U.shield(nil, idx, 1250, 315, 200, 1, P.shield)
        U.set(P.div, label, color)
        U.set(P.place, (e.place and e.place > 0) and ("#" .. e.place .. " IN THE WORLD") or "NOT RANKED YET")
        U.set(P.best, "BEST SR THIS SEASON  " .. K.num(math.max(e.best or 0, e.sr)))
        local season = U.board and U.board.season or 0
        U.set(P.season, e.bot and "BOT OF THE SERVER" or (season > 0 and ("SEASON " .. season) or ""))
        U.image(P.weapon, K.itemImage(e.weapon)); U.set(P.weaponName, (e.weapon or 0) > 0 and K.itemName(e.weapon) or "-")
        local ok, created = pcall(os.date, "!%d/%m/%Y", e.created or 0)
        U.set(P.info[1], "MEMBER SINCE  " .. ((e.created or 0) > 0 and ok and created or "-"))
        U.set(P.info[2], "LAST UPDATE  " .. ((e.updated or 0) > 0 and K.ago(e.updated) or "-"))
        U.set(P.info[3], e.banned and "BANNED: MODIFIED FILES" or (me and "THIS IS YOU" or ""), e.banned and K.RED or K.SOFT)
        P.edit.enable(me and true or false); P.edit.shape.fade(me and 1 or 0); U.fade(P.edit.label, me and 1 or 0)
        U.count(P.sr, e.sr, function(n) return K.num(n) .. " SR" end, base + 200, 900)
        local values = { e.matches, e.wins, e.matches > 0 and e.wins * 100 / e.matches or 0, e.kills, e.deaths,
            e.kills / math.max(1, e.deaths), e.matches > 0 and e.kills / e.matches or 0 }
        for k, el in ipairs(P.tiles) do
            U.count(el, values[k], function(n)
                if k == 3 then return math.floor(n + 0.5) .. "%" elseif k == 6 then return string.format("%.2f", n) elseif k == 7 then return string.format("%.1f", n) end
                return K.num(n)
            end, base + 260 + k * 40, 800)
        end
    end
end

-- ---------------- PROFILE WIZARD: pseudo, nationality, avatar, banner, title, weapon, Discord ----------------
local STEPS = {
    { key = "name", title = "PSEUDO", kind = "keys", hint = { "3 TO 16 CHARACTERS", "LETTERS, NUMBERS, _ . -", "EVERY PSEUDO IS UNIQUE" } },
    { key = "country", title = "NATIONALITY", kind = "grid", cols = 6, rows = 4, w = 176, h = 128, hint = { "YOUR FLAG IS SHOWN NEXT TO YOUR", "PSEUDO IN THE RANKING", "" } },
    { key = "avatar", title = "AVATAR", kind = "grid", cols = 7, rows = 4, w = 150, h = 132, hint = { "YOUR PICTURE IN THE RANKING", "AND ON YOUR PROFILE", "" } },
    { key = "banner", title = "BANNER", kind = "grid", cols = 3, rows = 6, w = 362, h = 88, hint = { "THE BIG PICTURE AT THE TOP", "OF YOUR PROFILE", "" } },
    { key = "title", title = "TITLE", kind = "grid", cols = 4, rows = 6, w = 269, h = 76, hint = { "A SHORT TITLE SHOWN", "UNDER YOUR PSEUDO", "" } },
    { key = "weapon", title = "FAVORITE WEAPON", kind = "grid", cols = 4, rows = 4, w = 269, h = 132, hint = { "SHOWN ON YOUR PROFILE", "", "" } },
    { key = "discord", title = "DISCORD", kind = "keys", hint = { "OPTIONAL: YOUR DISCORD NAME, SO", "PLAYERS CAN ADD YOU", "LEAVE IT EMPTY TO HIDE IT" } },
}
local GX, GY = 60, 300                                  -- top left of the grids

-- values of a grid step
local function stepList(key)
    if key == "avatar" then return AVATARS elseif key == "banner" then return BANNERS elseif key == "weapon" then return WEAPONS end
    local list = {}
    if key == "country" then for k, c in ipairs(COUNTRIES) do list[k] = c[1] end
    elseif key == "title" then for k in ipairs(TITLES) do list[k] = k end end
    return list
end

local function pageSetup(U)
    local K = BR95UI
    local page = U.newPage("setup")
    U.backdrop(page.g, "menu_keyart_ranked_250_layer_00", { mode = "right", left = 0.97, width = 1920, flat = 0.66 })
    local S = { step = 1, page = 1, cells = {}, draft = {}, bars = {} }
    U.S = S
    local top = U.card(60)
    S.head = U.text(top, "", 58, 184, 1100, 40)
    S.sub = U.text(top, "", 62, 236, 1100, 18, { c = K.SOFT })
    for k = 1, #STEPS do S.bars[k] = U.slant(top, 58 + (k - 1) * 158, 268, 154, 10, K.LINE) end

    S.keys = K.keyboard(U, 60, 300, function() return S.max or 16 end, function(value) S.draft[STEPS[S.step].key] = value; U.set(S.msg, ""); U.paintPreview() end)
    -- one pool of 28 cells, placed for each step
    local grid = U.full(page.g)
    S.frame = U.box(grid, 0, 0, 1, 1, K.WHITE, 0)
    for k = 1, 28 do
        local c = {}
        c.b = U.button(0, 0, 100, 100, function() U.pickCell(k) end, function(on) if c.on then U.tint(c.back, on and K.LINE or K.TILE2, 90) end end)
        c.back = U.box(grid, 0, 0, 1, 1, K.TILE2, 0)
        c.pic = U.pic(grid, nil, 0, 0, 1, 1)
        c.flag = flag(U, grid, 0, 0, 76)
        c.label = U.text(grid, "", 0, 0, 100, 14, { a = "c" })
        S.cells[k] = c
    end
    local n = U.card(60, 0, 30)
    S.prev = U.sbutton(n, 58, 892, 180, 42, "< PAGE", { size = 16 }, function() S.page = S.page - 1; U.paintStep() end)
    S.pageText = U.text(n, "", 250, 905, 700, 17, { a = "c", c = K.SOFT })
    S.next = U.sbutton(n, 978, 892, 180, 42, "PAGE >", { size = 16 }, function() S.page = S.page + 1; U.paintStep() end)
    S.back = U.sbutton(n, 46, 950, 220, 52, "BACK", { size = 20 }, function() S.step = S.step - 1; S.page = 0; U.paintStep() end)
    S.cancel = U.sbutton(n, 262, 950, 220, 52, "CANCEL", { size = 20 }, function() U.show("board") end)
    S.msg = U.text(n, "", 480, 967, 330, 17, { c = K.RED, a = "c" })
    S.go = U.sbutton(n, 806, 950, 340, 52, "NEXT", { size = 20, c = K.GREEN, t = K.INK }, function() U.nextStep() end)

    -- preview (updates live)
    local v = U.card(1240, 70)
    U.box(v, 1210, 268, 650, 540, K.TILE, 1)
    S.pvBanner = U.pic(v, nil, 1210, 268, 650, 162)
    S.pvLine = U.box(v, 1210, 430, 650, 4, K.RED, 1)
    S.pvFrame = U.box(v, 1232, 372, 128, 128, K.RED, 1)
    U.box(v, 1235, 375, 122, 122, K.INK, 1)
    S.pvAvatar = U.pic(v, nil, 1235, 375, 122, 122)
    S.pvName = U.text(v, "", 1378, 446, 470, 30)
    S.pvTitle = U.text(v, "", 1380, 486, 470, 16, { c = K.SOFT })
    S.pvFlag = flag(U, v, 1234, 520, 36)
    S.pvCountry = U.text(v, "", 1282, 529, 300, 18, { c = K.SOFT })
    S.pvDiscord = U.text(v, "", 1234, 570, 600, 16, { c = 0x8C9EFF })
    U.text(v, "FAVORITE WEAPON", 1234, 612, 400, 14, { c = K.GREY })
    S.pvWeapon = U.pic(v, nil, 1226, 634, 240, 120)
    S.pvWeaponName = U.text(v, "", 1490, 684, 350, 18)
    S.pvSR = U.text(v, "", 1234, 772, 600, 17)
    U.slant(v, 1196, 826, 676, 130, K.TILE)
    U.stroke(v, 1196, 826, 130, 12, K.GOLD)
    S.hint = {}
    for k = 1, 3 do S.hint[k] = U.text(v, "", 1262 - k * 9, 812 + k * 32, 560, 16, { c = K.SOFT }) end

    function U.paintPreview()
        local d = S.draft
        U.image(S.pvBanner, K.itemImage(d.banner)); U.image(S.pvAvatar, K.itemImage(d.avatar))
        U.set(S.pvName, (d.name ~= "") and d.name or "-"); U.set(S.pvTitle, TITLES[d.title] or "")
        S.pvFlag.set(d.country)
        U.set(S.pvCountry, COUNTRY_BY[d.country] and COUNTRY_BY[d.country].name or "")
        U.set(S.pvDiscord, (d.discord ~= "") and ("DISCORD  " .. d.discord) or "")
        U.image(S.pvWeapon, K.itemImage(d.weapon)); U.set(S.pvWeaponName, K.itemName(d.weapon))
        local sr = localStats()
        local _, _, label, color = K.division(sr)
        U.set(S.pvSR, "YOUR SR  " .. K.num(sr) .. ",  " .. label, color)
        U.tint(S.pvFrame, color); U.tint(S.pvLine, color)
    end

    function U.pickCell(k)
        local step = STEPS[S.step]
        local value = stepList(step.key)[(S.page - 1) * step.cols * step.rows + k]
        if value == nil then return end
        S.draft[step.key] = value
        U.placeFrame(true)
        U.paintPreview()
    end
    -- the white frame behind the chosen cell glides to it
    function U.placeFrame(animate)
        local step = STEPS[S.step]
        U.drop("frame")
        if step.kind ~= "grid" then U.fade(S.frame, 0); return end
        local per, at = step.cols * step.rows, nil
        for i, value in ipairs(stepList(step.key)) do if value == S.draft[step.key] then at = i end end
        if not at or math.ceil(at / per) ~= S.page then U.fade(S.frame, 0); S.rect = nil; return end
        local k = at - (S.page - 1) * per
        local x, y = GX + ((k - 1) % step.cols) * (step.w + 8), GY + math.floor((k - 1) / step.cols) * (step.h + 8)
        local to = { x - 4, y - 4, step.w + 8, step.h + 8 }
        local from = animate and S.rect or to
        S.rect = to
        U.fade(S.frame, 1)
        U.tween(0, 220, K.E.out, function(e)
            U.move(S.frame, from[1] + (to[1] - from[1]) * e, from[2] + (to[2] - from[2]) * e, from[3] + (to[3] - from[3]) * e, from[4] + (to[4] - from[4]) * e)
        end, nil, "frame")
    end

    local function button(b, on) b.enable(on); b.shape.fade(on and 1 or 0); U.fade(b.label, on and 1 or 0) end
    -- shows the current step (cells or keyboard, texts, buttons)
    function U.paintStep()
        local step = STEPS[S.step]
        local editing = U.profile and U.profile.joined
        U.set(S.head, editing and "EDIT YOUR PROFILE" or "CREATE YOUR PROFILE")
        U.set(S.sub, "STEP " .. S.step .. " / " .. #STEPS .. ":  " .. step.title)
        for k, b in ipairs(S.bars) do b.tint(k <= S.step and K.RED or K.LINE, 150) end
        for k = 1, 3 do U.set(S.hint[k], step.hint[k] or "") end
        U.set(S.msg, "")
        local keys, discord = step.kind == "keys", step.key == "discord"
        S.max = discord and 32 or 16
        S.keys.show(keys, S.draft[step.key], { lower = discord, extra = discord and "NO DISCORD" or "USE MY GAME NAME",
            onExtra = function() return discord and "" or lumenName() end, forbid = discord and "%-" or nil })
        local list = keys and {} or stepList(step.key)
        local per = keys and 1 or step.cols * step.rows
        local pages = math.max(1, math.ceil(#list / per))
        if S.page == 0 then
            -- open on the page of the current choice
            S.page = 1
            for i, value in ipairs(list) do if value == S.draft[step.key] then S.page = math.ceil(i / per) end end
        end
        S.page = math.max(1, math.min(pages, S.page))
        for k, c in ipairs(S.cells) do
            local value = (not keys and k <= per) and list[(S.page - 1) * per + k] or nil
            c.on = value ~= nil
            U.image(c.pic, nil); c.flag.set(nil); U.set(c.label, "")
            U.fade(c.back, c.on and 1 or 0)
            if c.on then
                local w, h = step.w, step.h
                local x, y = GX + ((k - 1) % step.cols) * (w + 8), GY + math.floor((k - 1) / step.cols) * (h + 8)
                c.b.place(x, y, w, h)
                U.move(c.back, x, y, w, h)
                if step.key == "country" then
                    c.flag.set(value, x + w / 2 - 38, y + 12)
                    U.move(c.label, x + 4, y + h - 28, w - 8, 20); U.set(c.label, COUNTRY_BY[value].name)
                elseif step.key == "avatar" then
                    U.move(c.pic, x + w / 2 - h / 2 + 6, y + 6, h - 12, h - 12); U.image(c.pic, K.itemImage(value))
                elseif step.key == "banner" then
                    U.move(c.pic, x + 4, y + (h - (w - 8) / 4) / 2, w - 8, (w - 8) / 4); U.image(c.pic, K.itemImage(value))
                elseif step.key == "title" then
                    U.move(c.label, x + 4, y + h / 2 - 9, w - 8, 20); U.set(c.label, TITLES[value])
                else
                    U.move(c.pic, x + w / 2 - 90, y + 8, 180, 90); U.image(c.pic, K.itemImage(value))
                    U.move(c.label, x + 4, y + h - 26, w - 8, 20); U.set(c.label, K.itemName(value):sub(1, 26))
                end
            end
            c.b.enable(c.on)
        end
        button(S.prev, S.page > 1); button(S.next, S.page < pages)
        U.set(S.pageText, pages > 1 and ("PAGE " .. S.page .. " / " .. pages) or "")
        button(S.back, S.step > 1); button(S.cancel, editing and true or false)
        S.go.set((S.step < #STEPS) and "NEXT" or (editing and "SAVE PROFILE" or "ENTER THE RANKING"))
        U.placeFrame(false)
        U.paintPreview()
    end

    function U.nextStep()
        local step, d = STEPS[S.step], S.draft
        if step.key == "name" then
            if #d.name < 3 then U.set(S.msg, "AT LEAST 3 CHARACTERS"); return end
            if d.name ~= cleanName(d.name) then U.set(S.msg, "ONLY LETTERS, NUMBERS, _ . -"); return end
        end
        if step.key == "discord" and not d.discord:match("^[a-z0-9_%.]*$") then U.set(S.msg, "ONLY a-z, 0-9, _ AND ."); return end
        if S.step < #STEPS then S.step = S.step + 1; S.page = 0; U.paintStep(); return end
        d.joined = true
        if not writeProfile(d) then U.set(S.msg, "COULD NOT SAVE"); return end
        U.profile = d
        request()
        U.paintMine()
        U.show("board")
        U.say("PROFILE SAVED: SENDING IT TO THE SERVER", K.GREEN)
    end

    function U.openSetup()
        local p = U.profile
        S.draft = {
            name = (p and p.name ~= "") and p.name or lumenName(),
            country = (p and COUNTRY_BY[p.country]) and p.country or U.hint or "FR",
            avatar = p and p.avatar > 0 and p.avatar or AVATARS[1], banner = p and p.banner > 0 and p.banner or BANNERS[1],
            title = p and TITLES[p.title] and p.title or 1, weapon = p and p.weapon > 0 and p.weapon or WEAPONS[1],
            discord = p and p.discord or "",
        }
        if not COUNTRY_BY[S.draft.country] then S.draft.country = "FR" end
        S.step, S.page, S.rect = 1, 0, nil
        U.show("setup")
    end
    page.show = function() U.paintStep() end
end

-- ------------------------------------------------------------------
-- the tab
-- ------------------------------------------------------------------
local function build(controller)
    local K = BR95UI
    pcall(math.randomseed, now())
    local U, root = K.new(MENU, controller, K.RED)
    U.profile, U.id, U.board = readProfile(), myId(), readBoard()
    U.hint = (readText(HINT_FILE) or ""):match("^BR95WH1|(%u%u)|")
    pageBoard(U); pageProfile(U); pageSetup(U)

    function U.openMine()
        local p = U.profile
        if not p then U.openSetup(); return end
        if U.mine then U.openProfile(U.mine); return end
        -- not on the server yet: my own data
        local sr, matches, kills = localStats()
        U.openProfile({ id = U.id, local_ = true, name = p.name, country = p.country, sr = sr, best = sr, matches = matches, kills = kills,
            deaths = 0, wins = 0, avatar = p.avatar, banner = p.banner, title = p.title, weapon = p.weapon, discord = p.discord, bot = false,
            place = 0, updated = 0, created = 0 })
    end
    U.nav({ { "board", "RANKING", 190 }, { "profile", "MY PROFILE", 214 }, { "setup", "EDIT PROFILE", 230 } }, function(name)
        if name == "profile" then U.openMine() elseif name == "setup" then U.openSetup() else U.show("board") end
    end)
    U.finish()

    -- my card
    function U.paintMine()
        local p, B, mine = U.profile, U.B, U.board and U.board.me
        if U.board and not mine then for _, e in ipairs(U.board.list) do if e.id == U.id then mine = e end end end
        U.mine = mine
        U.image(B.meAvatar, p and K.itemImage(p.avatar))
        U.set(B.meName, p and p.name or "NO PROFILE YET")
        if U.syncState_ == "BANNED" then U.set(B.mePlace, "BANNED", K.RED)
        elseif U.syncState_ == "NAMETAKEN" and p and p.joined then U.set(B.mePlace, "PSEUDO ALREADY TAKEN", K.RED)
        elseif mine and p and p.joined then U.set(B.mePlace, "#" .. mine.place .. " OF " .. K.num(U.board.total or 0), K.WHITE)
        else U.set(B.mePlace, (p and p.joined) and "NOT RANKED YET" or "CLICK TO CREATE IT", K.SOFT) end
        local sr = localStats()
        local _, _, label, color = K.division(sr)
        U.set(B.meSR, K.num(sr) .. " SR   " .. label, color)
        B.meEdge.tint(color)
    end
    -- state of the sync program
    function U.paintSync()
        local st = readStatus()
        local age = st and (now() - st.time) or 99999
        local s, line, info, color
        if not st or age > 90 then s, line, info, color = "OFF", "SYNC NOT RUNNING", "OPEN THE ARTEFACT LAUNCHER ONCE", K.RED
        elseif st.state == "OFFLINE" then s, line, info, color = "OFFLINE", "NO INTERNET", "RETRYING...", K.GOLD
        elseif st.state == "ERROR" then s, line, info, color = "ERROR", "SYNC ERROR", st.message, K.RED
        elseif st.state == "BANNED" then s, line, info, color = "BANNED", "BANNED", "ARTEFACT ANTI-CHEAT: MODIFIED FILES", K.RED
        else
            s, line, color = st.state == "NAMETAKEN" and "NAMETAKEN" or "ONLINE", "ONLINE", K.GREEN
            info = U.board and ("UPDATED " .. K.ago(U.board.fetched)) or "WAITING FOR THE RANKING"
        end
        U.syncState_ = s
        U.tint(U.B.syncDot, color); U.set(U.B.sync, line, color); U.set(U.B.syncInfo, info or "")
    end
    U.paintSync()
    U.paintMine()
    request()
    if U.profile and U.profile.name ~= "" then U.show("board") else U.openSetup() end

    -- every 2 s: sync state, new ladder from the sync program
    local nextCheck = 0
    U.animate(function(t)
        if t < nextCheck then return end
        nextCheck = t + 2
        U.paintSync()
        local fetched = tonumber((readText(BOARD_FILE) or ""):match("^BR95WB1|(%d+)|"))
        if fetched and (not U.board or fetched ~= U.board.fetched) then
            U.board, U.id = readBoard(), myId()
            U.profile = readProfile() or U.profile
        end
        if U.page == "board" and not U.busy then U.refreshBoard(false) end
        U.paintMine()
    end)
    return root
end

-- the game does not load the files in the order of their names: the tab waits in a queue for the kit
BR95UITabs = BR95UITabs or {}
BR95UITabs[#BR95UITabs + 1] = { state, { menu = MENU, name = "WORLD RANKING", build = build } }
if BR95UI then BR95UI.installTabs() end
