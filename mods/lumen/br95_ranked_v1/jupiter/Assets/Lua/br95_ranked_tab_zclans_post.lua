-- BR95 Ranked Clans (Ranked 0.7): CLANS tab of the ranked lobby, after WORLD RANKING. A clan =
-- 5 players at most, joined with an invite code; its score = the SR of its members this season.
-- The game has no internet: the sync job of the ARTEFACT launcher (core.py --wz-sync) talks to
-- the server. Files in jupiter/IO:
--   br95_clan_request.txt written here BR95CQ1|number|action|field|..|END, run once by the job
--   br95_clan_reply.txt   read here    BR95CR1|number|answer|END
--   br95_clan_me.txt      read here    BR95CM1|clan id|leader|invite code|END
--   br95_clan_board.txt   read here    BR95CB1|fetched|clans|season|state|END, then C| clans, each
--                                      followed by its U| members (fields: see core.py)
-- A player needs a WORLD RANKING profile first (same id, same secret).
-- Pages: MY CLAN (or CREATE / JOIN), COMPARE, CLAN RANKING, MANAGE, any other clan, the editor.
-- Look: br95_ranked_kit_post.lua. The file name sorts after br95_ranked_tab_world_post.lua: the
-- tab goes after WORLD RANKING.
if BR95RankedClans then return end
local state = { installed = false }
BR95RankedClans = state

local IO = "jupiter/IO/"
local MENU = "BR95RankedClansMenu"
local MAX = 5
local COLORS = { 0xE0303A, 0xF2C14E, 0x4FA3FF, 0x5ED082, 0xC77DFF, 0xFF8A3A, 0x5FE0C8, 0xFF6FA8 }
-- emblems of the game (item ids): same list for every player, only add at the end
local EMBLEMS = { 30288, 30556, 30875, 30878, 31325, 37390, 39199, 43417, 43573, 44500, 49344, 51693, 51695, 51697,
    51699, 51703, 51705, 51707, 51709, 51711, 52010, 52019, 52031, 53512, 56982, 57070, 58156, 58158 }
-- answers of the server -> what the player reads (true = it worked)
local ANSWERS = {
    created = { "YOUR CLAN IS CREATED", true }, joined = { "WELCOME TO THE CLAN", true }, edited = { "CLAN UPDATED", true },
    left = { "YOU LEFT THE CLAN", true }, disbanded = { "THE CLAN IS DISBANDED", true }, kicked = { "PLAYER REMOVED, NEW INVITE CODE", true },
    ["leader changed"] = { "THE CLAN HAS A NEW LEADER", true }, ["new code"] = { "NEW INVITE CODE", true },
    ["name taken"] = { "THIS CLAN NAME IS TAKEN" }, ["tag taken"] = { "THIS TAG IS TAKEN" }, ["bad name"] = { "THE NAME NEEDS 3 TO 20 CHARACTERS" },
    ["bad tag"] = { "THE TAG NEEDS 2 TO 5 LETTERS OR NUMBERS" }, ["bad motto"] = { "THIS MOTTO IS NOT ALLOWED" }, ["bad code"] = { "NO CLAN HAS THIS CODE" },
    full = { "THIS CLAN IS FULL (5 PLAYERS)" }, ["already in a clan"] = { "YOU ARE ALREADY IN A CLAN" }, ["no clan"] = { "YOU HAVE NO CLAN" },
    ["not leader"] = { "ONLY THE LEADER CAN DO THIS" }, ["not a member"] = { "THIS PLAYER IS NOT IN YOUR CLAN" },
    ["no profile"] = { "CREATE YOUR WORLD RANKING PROFILE FIRST" }, banned = { "BANNED PLAYERS CANNOT USE CLANS" },
}

-- ------------------------------------------------------------------
-- files
-- ------------------------------------------------------------------
-- "a|b||c" -> { "a", "b", "", "c" }
local function fields(line)
    local f = {}
    for part in ((line or "") .. "|"):gmatch("([^|]*)|") do f[#f + 1] = part end
    return f
end
local function first(path) return fields((BR95UI.read(IO .. path) or ""):match("^[^\r\n]*")) end
local function int(s) return tonumber(s) or 0 end

-- every clan with its members; by = clan of an id
local function readBoard()
    local text = BR95UI.read(IO .. "br95_clan_board.txt")
    local B = { list = {}, by = {}, total = 0, fetched = 0, season = 0, state = "NONE" }
    local clan
    for line in (text or ""):gmatch("[^\r\n]+") do
        local f = fields(line)
        if f[1] == "BR95CB1" then
            B.fetched, B.total, B.season, B.state = int(f[2]), int(f[3]), int(f[4]), f[5] or "OK"
        elseif f[1] == "C" and #f >= 11 then
            clan = { place = int(f[2]), id = f[3], name = f[4], tag = f[5], motto = f[6], emblem = int(f[7]), color = COLORS[int(f[8])] or COLORS[1],
                colorIndex = int(f[8]), sr = int(f[9]), created = int(f[10]), members = {}, matches = 0, kills = 0, deaths = 0, wins = 0 }
            B.list[#B.list + 1] = clan
            B.by[clan.id] = clan
        elseif f[1] == "U" and #f >= 16 and clan then
            local m = { id = f[2], leader = f[3] == "1", joined = int(f[4]), name = f[5], country = f[6], avatar = int(f[7]), title = int(f[8]), sr = int(f[9]),
                matches = int(f[10]), kills = int(f[11]), deaths = int(f[12]), wins = int(f[13]), updated = int(f[14]), banned = f[15] == "1" }
            clan.members[#clan.members + 1] = m
            for _, k in ipairs({ "matches", "kills", "deaths", "wins" }) do clan[k] = clan[k] + m[k] end
        end
    end
    return B
end

local function readMe()
    local f = first("br95_clan_me.txt")
    if f[1] ~= "BR95CM1" or (f[2] or "") == "" then return nil end
    return { clan = f[2], leader = f[3] == "1", code = f[4] or "" }
end

local function myId() return (BR95UI.read(IO .. "br95_wr_id.txt") or ""):match("^BR95WI1|([^|]+)|") end
local function hasProfile() local f = first("br95_wr_profile.txt"); return f[1] == "BR95WP1" and (f[3] or "") ~= "" end
local function syncOn()
    local f = first("br95_wr_status.txt")
    return f[1] == "BR95WS1" and BR95UI.now() - int(f[4]) < 90
end

-- "K7F29QXM" -> "K7F2-9QXM"
local function showCode(code) return #code == 8 and (code:sub(1, 4) .. "-" .. code:sub(5)) or code end
local function kd(e) return string.format("%.2f", e.kills / math.max(1, e.deaths)) end

-- ------------------------------------------------------------------
-- MY CLAN / another clan: the same page, twice
-- ------------------------------------------------------------------
local function pageClan(U, D, name, own)
    local K = BR95UI
    local page = U.newPage(name)
    if not own then page.nav = "ranking" end
    U.backdrop(page.g, "menu_keyart_wz_br_quads_layer00", { left = 0.95, width = 1700, flat = 0.25, floor = 470, dark = 0.94 })
    local P = { cards = {} }
    local a = U.card(60, 0, 0, K.E.back)
    P.frame = U.box(a, 60, 190, 196, 196, K.RED, 1)
    U.box(a, 64, 194, 188, 188, K.INK, 1)
    P.emblem = U.pic(a, nil, 64, 194, 188, 188)
    local b = U.card(290)
    P.tag = U.slant(b, 288, 192, 170, 42, K.RED)
    P.tagText = U.text(b, "", 302, 201, 142, 22, { a = "c" })
    P.place = U.text(b, "", 476, 202, 560, 20, { c = K.SOFT })
    P.name = U.text(b, "", 288, 246, 860, 58)
    P.motto = U.text(b, "", 290, 320, 860, 18, { c = K.SOFT })
    P.info = U.text(b, "", 290, 352, 860, 16, { c = K.GREY })
    -- numbers of the clan
    local c = U.card(1180, 60)
    U.slant(c, 1170, 190, 700, 196, K.TILE)
    P.edge = U.stroke(c, 1170, 190, 196, 16, K.RED)
    U.text(c, "CLAN SR", 1262, 206, 300, 17, { c = K.GREY })
    U.srIcon(c, 1258, 240, 38)
    P.sr = U.text(c, "", 1334, 228, 480, 56)
    P.stats = {}
    for k, label in ipairs({ "AVERAGE SR", "KILLS", "WINS", "K/D" }) do
        local x = 1240 + (k - 1) * 148
        P.stats[k] = U.text(c, "", x, 310, 140, 25)
        U.text(c, label, x - 6, 346, 140, 13, { c = K.GREY })
    end

    -- the 5 places
    U.section(U.card(60), "MEMBERS", 66, 420)
    P.count = U.text(U.card(300), "", 260, 423, 300, 18, { c = K.GREY })
    for k = 1, MAX do
        local x, y, w, h = 40 + (k - 1) * 353, 462, 440, 380
        local s = h * K.SLANT
        local g = U.card(x, 0, 50, K.E.back)
        local m = { x = x, y = y, g = g }
        m.body = U.slant(g, x, y, w, h, K.TILE)
        m.line = U.slant(g, x - 1, y + h - 6, w - s + 3, 6, K.LINE)
        local on = U.full(g)
        m.on = on
        -- the text follows the slant: each line starts a bit more to the left
        m.avatar = U.pic(on, nil, x + 112, y + 20, 92, 92)
        m.role = U.slant(on, x + 218, y + 22, 112, 26, K.GOLD)
        m.roleText = U.text(on, "", x + 226, y + 28, 96, 13, { a = "c", c = K.INK })
        m.name = U.text(on, "", x + 216, y + 58, 192, 18)
        m.last = U.text(on, "", x + 212, y + 88, 180, 13, { c = K.GREY })
        m.shield = U.pic(on, nil, 0, 0, 1, 1)
        m.div = U.text(on, "", x + 176, y + 140, 200, 17)
        m.sr = U.text(on, "", x + 172, y + 166, 200, 30)
        m.fill, m.bar = U.bar(on, x + 62, y + 232, 290, 14, K.RED)
        m.share = U.text(on, "", x + 58, y + 254, 300, 14, { c = K.SOFT })
        for n, label in ipairs({ "KILLS", "K/D", "WINS" }) do
            m[n] = U.text(on, "", x + 46 + (n - 1) * 98, y + 294, 92, 22)
            U.text(on, label, x + 38 + (n - 1) * 98, y + 326, 92, 12, { c = K.GREY })
        end
        -- an empty place
        local off = U.full(g)
        m.offG = off
        U.stroke(off, x + 200, y + 130, 70, 8, K.LINE); U.box(off, x + 176, y + 160, 80, 8, K.LINE, 1)
        U.text(off, "FREE PLACE", x + 90, y + 226, 240, 19, { a = "c", c = K.GREY })
        m.hint = U.text(off, "", x + 60, y + 256, 260, 14, { a = "c", c = K.DIM })
        P.cards[k] = m
    end

    -- foot: invite code (mine) or back (another clan)
    local f = U.card(60, 0, 30)
    if own then
        U.slant(f, 40, 868, 1140, 84, K.TILE)
        U.stroke(f, 40, 868, 84, 14, K.GOLD)
        U.text(f, "INVITE CODE", 96, 884, 220, 15, { c = K.GREY })
        P.code = U.text(f, "", 90, 906, 330, 32, { c = K.GOLD })
        U.text(f, "GIVE IT TO YOUR FRIENDS: CLANS, THEN JOIN A CLAN", 440, 884, 520, 14, { c = K.SOFT })
        P.codeNote = U.text(f, "", 434, 914, 520, 14, { c = K.GREY })
        P.eye = U.sbutton(f, 984, 886, 166, 48, "SHOW", { size = 17 }, function() D.codeShown = not D.codeShown; P.paint() end)
        U.sbutton(f, 1200, 880, 320, 60, "COMPARE MEMBERS", { size = 18 }, function() U.show("compare") end)
        U.sbutton(f, 1518, 880, 320, 60, "MANAGE", { size = 18 }, function() U.show("manage") end)
    else
        U.sbutton(f, 50, 880, 340, 60, "BACK TO RANKING", { size = 18 }, function() U.show("ranking") end)
    end

    function P.paint(animate)
        local clan = own and D.mine or (D.viewed and D.board.by[D.viewed] or nil)
        if not clan then return end
        local me = myId()
        U.tint(P.frame, clan.color); U.image(P.emblem, K.itemImage(clan.emblem))
        P.tag.tint(clan.color); U.set(P.tagText, "[" .. clan.tag .. "]", K.INK)
        P.edge.tint(clan.color)
        U.set(P.place, "#" .. clan.place .. " OF " .. K.num(D.board.total) .. " CLANS")
        U.set(P.name, clan.name); U.set(P.motto, clan.motto)
        local ok, date = pcall(os.date, "%d/%m/%Y", clan.created)
        U.set(P.info, "CREATED " .. (ok and date or "?") .. ",  SEASON " .. D.board.season .. ",  UPDATED " .. K.ago(D.board.fetched))
        local n = #clan.members
        U.set(P.count, n .. " / " .. MAX)
        U.set(P.stats[1], K.num(clan.sr / math.max(1, n))); U.set(P.stats[2], K.num(clan.kills))
        U.set(P.stats[3], K.num(clan.wins)); U.set(P.stats[4], kd(clan))
        if animate then U.count(P.sr, clan.sr, nil, 260, 1000) elseif not U.busy then U.set(P.sr, K.num(clan.sr)) end
        for k, m in ipairs(P.cards) do
            local e = clan.members[k]
            U.fade(m.on, e and 1 or 0); U.fade(m.offG, e and 0 or 1)
            m.body.tint(e and (e.id == me and K.TILE2 or K.TILE) or 0x0E1115)
            m.line.tint(e and clan.color or K.LINE)
            U.set(m.hint, own and "SHARE YOUR INVITE CODE" or "")
            if e then
                local idx, _, label, color = K.division(e.sr)
                U.image(m.avatar, K.itemImage(e.avatar))
                m.role.tint(e.leader and K.GOLD or K.LINE); U.set(m.roleText, e.leader and "LEADER" or "MEMBER", e.leader and K.INK or K.SOFT)
                U.set(m.name, e.name, e.id == me and K.GREEN or K.WHITE)
                U.set(m.last, e.banned and "BANNED" or K.ago(e.updated), e.banned and K.RED or K.GREY)
                U.shield(nil, idx, m.x + 126, m.y + 172, 96, 1, m.shield)
                U.set(m.div, label, color); U.set(m.sr, K.num(e.sr))
                local share = clan.sr > 0 and e.sr / clan.sr or 0
                m.bar.tint(clan.color); m.pct = share
                if not animate then m.fill(share) end
                U.set(m.share, math.floor(share * 100 + 0.5) .. "% OF THE CLAN SR")
                U.set(m[1], K.num(e.kills)); U.set(m[2], kd(e)); U.set(m[3], K.num(e.wins))
            end
        end
        if animate then
            U.drop(name)
            U.tween(420, 800, K.E.quart, function(x) for _, m in ipairs(P.cards) do if m.pct then m.fill(m.pct * x) end end end, nil, name)
        end
        if own then
            local code = D.me and D.me.code or ""
            U.set(P.code, D.codeShown and showCode(code) or "****-****")
            P.eye.set(D.codeShown and "HIDE" or "SHOW")
            U.set(P.codeNote, n >= MAX and "YOUR CLAN IS FULL" or ((MAX - n) .. ((MAX - n) > 1 and " FREE PLACES" or " FREE PLACE")))
        end
    end
    page.show = function() P.paint(true) end
    return P
end

-- ------------------------------------------------------------------
-- no clan yet: create one or join one
-- ------------------------------------------------------------------
local function pageStart(U, D)
    local K = BR95UI
    local page = U.newPage("start")
    page.nav = "clan"
    U.backdrop(page.g, "menu_keyart_wz_br_quads_layer00", { left = 0.9, width = 1500, flat = 0.2, floor = 860, dark = 0.9 })
    U.text(U.card(60), "PLAY AS A CLAN", 58, 194, 1200, 62)
    U.text(U.card(60), "5 PLAYERS, ONE SCORE: THE SR OF EVERY MEMBER ADDS UP IN THE WORLD CLAN RANKING", 62, 274, 1400, 19, { c = K.SOFT })
    local cards = {
        { "CREATE A CLAN", K.RED, { "PICK A NAME, A TAG, AN EMBLEM AND A COLOR", "YOU ARE ITS LEADER: INVITE, REMOVE, EDIT", "YOU GET AN INVITE CODE FOR 4 FRIENDS" }, "CREATE", function() D.openEditor(false) end },
        { "JOIN A CLAN", K.BLUE, { "ASK THE CLAN FOR ITS INVITE CODE", "8 LETTERS AND NUMBERS, TYPED ONCE", "YOU CAN LEAVE WHENEVER YOU WANT" }, "ENTER A CODE", function() U.show("join") end },
    }
    for k, c in ipairs(cards) do
        local x, y, w, h = 46 + (k - 1) * 760, 350, 830, 400
        local g = U.card(x, 0, 50, K.E.back)
        U.slant(g, x, y, w, h, K.TILE)
        U.stroke(g, x, y, h, 18, c[2])
        U.text(g, c[1], x + 158, y + 34, 560, 44)
        for n, line in ipairs(c[3]) do U.text(g, line, x + 146 - n * 10, y + 86 + n * 38, 560, 17, { c = K.SOFT }) end
        U.sbutton(g, x + 90, y + 296, 330, 66, c[4], { c = c[2], size = 23 }, function()
            if not hasProfile() then U.say("CREATE YOUR WORLD RANKING PROFILE FIRST (WORLD RANKING TAB)", K.RED); return end
            c[5]()
        end)
    end
    D.startNote = U.text(U.card(60), "", 62, 800, 1500, 18, { c = K.GOLD })
end

-- ------------------------------------------------------------------
-- JOIN: the code on the keyboard
-- ------------------------------------------------------------------
local function pageJoin(U, D)
    local K = BR95UI
    local page = U.newPage("join")
    page.nav = "clan"
    U.backdrop(page.g, "menu_keyart_wz_br_quads_layer00", { left = 0.95, width = 1700, flat = 0.4 })
    U.text(U.card(60), "JOIN A CLAN", 58, 190, 1000, 48)
    U.text(U.card(60), "TYPE THE INVITE CODE OF THE CLAN (THE DASH DOES NOT MATTER)", 62, 252, 1100, 18, { c = K.SOFT })
    local value = ""
    local keys = K.keyboard(U, 60, 300, function() return 8 end, function(v) value = v end)
    local f = U.card(60, 0, 30)
    U.sbutton(f, 46, 772, 240, 58, "BACK", { size = 20 }, function() U.show("start") end)
    U.sbutton(f, 820, 772, 340, 58, "JOIN", { size = 24, c = K.GREEN, t = K.INK }, function()
        if #value ~= 8 then U.say("THE CODE HAS 8 CHARACTERS", K.RED); return end
        D.ask("join", { value })
    end)
    page.show = function() value = ""; keys.show(true, "", { upper = true, forbid = "[_%.%-]" }) end
end

-- ------------------------------------------------------------------
-- COMPARE: the members side by side, one number at a time
-- ------------------------------------------------------------------
local METRICS = {
    { "SR", function(m) return m.sr end }, { "KILLS", function(m) return m.kills end }, { "WINS", function(m) return m.wins end },
    { "MATCHES", function(m) return m.matches end }, { "K/D", function(m) return m.kills / math.max(1, m.deaths) end, "%.2f" },
    { "KILLS / MATCH", function(m) return m.matches > 0 and m.kills / m.matches or 0 end, "%.1f" },
    { "WIN RATE", function(m) return m.matches > 0 and m.wins * 100 / m.matches or 0 end, "%.0f%%" },
}
local function pageCompare(U, D)
    local K = BR95UI
    local page = U.newPage("compare")
    U.backdrop(page.g, "menu_keyart_quickplay_layer_00", { left = 0.95, width = 1920, flat = 0.55, floor = 420, dark = 0.85 })
    U.text(U.card(60), "COMPARE MEMBERS", 58, 188, 1000, 48)
    local sub = U.text(U.card(60), "", 62, 250, 1100, 18, { c = K.SOFT })
    local at, tabs, rows = 1, {}, {}
    local paint
    local t = U.card(60)
    local x = 54
    for k, m in ipairs(METRICS) do
        local w = ({ 130, 170, 160, 210, 150, 300, 220 })[k]
        tabs[k] = U.sbutton(t, x, 292, w, 46, m[1], { size = 17 }, function() at = k; paint(true) end)
        x = x + w - 6
    end
    for k = 1, MAX do
        local y = 366 + (k - 1) * 112
        local g = U.card(50 + k * 40)
        local r = { g = g, y = y }
        r.body = U.slant(g, 48, y, 1820, 100, K.TILE)
        r.rank = U.text(g, "", 86, y + 30, 70, 36, { c = K.GREY })
        r.avatar = U.pic(g, nil, 160, y + 14, 72, 72)
        r.name = U.text(g, "", 252, y + 22, 340, 23)
        r.div = U.text(g, "", 250, y + 57, 340, 15)
        r.back = U.slant(g, 610, y + 32, 960, 36, K.LINE)
        r.bar = U.slant(g, 610, y + 32, 40, 36, K.RED, 0)
        r.value = U.text(g, "", 1590, y + 30, 230, 36, { a = "r" })
        rows[k] = r
    end
    paint = function(animate)
        local clan = D.mine
        if not clan then return end
        local M = METRICS[at]
        local list = {}
        for _, m in ipairs(clan.members) do list[#list + 1] = m end
        table.sort(list, function(a, b) local va, vb = M[2](a), M[2](b); if va ~= vb then return va > vb end return a.name < b.name end)
        for k, b in ipairs(tabs) do b.paint(k == at and K.WHITE or K.TILE2, k == at and K.INK or K.SOFT) end
        U.set(sub, "[" .. clan.tag .. "] " .. clan.name .. ",  SEASON " .. D.board.season)
        local best, me = list[1] and math.max(0.0001, M[2](list[1])) or 1, myId()
        for k, r in ipairs(rows) do
            local m = list[k]
            U.off(r.g, m == nil)
            r.pct = nil
            if m then
                local v = M[2](m)
                local _, _, label, color = K.division(m.sr)
                U.set(r.rank, tostring(k), K.MEDAL[k] or K.GREY)
                U.image(r.avatar, K.itemImage(m.avatar))
                U.set(r.name, m.name, m.id == me and K.GREEN or K.WHITE); U.set(r.div, label, color)
                U.set(r.value, M[3] and string.format(M[3], v) or K.num(v))
                r.bar.tint(k == 1 and clan.color or K.DIM)
                r.pct = v / best
                r.fill = function(p) r.bar.alpha = p > 0.002 and 1 or 0; r.bar.move(610, r.y + 32, math.max(40, 960 * p), 36) end
                if not animate then r.fill(r.pct) end
            end
        end
        if animate then
            U.drop("cmp")
            U.tween(120, 760, K.E.quart, function(e) for _, r in ipairs(rows) do if r.pct then r.fill(r.pct * e) end end end, nil, "cmp")
        end
    end
    page.show = function() paint(true) end
    D.onRefresh(function() if U.page == "compare" then paint(false) end end)
end

-- ------------------------------------------------------------------
-- CLAN RANKING
-- ------------------------------------------------------------------
local function pageRanking(U, D)
    local K = BR95UI
    local page = U.newPage("ranking")
    U.backdrop(page.g, "menu_keyart_ranked_250_layer_00", { mode = "right", left = 0.97, width = 1560 })
    U.text(U.card(60), "CLAN RANKING", 58, 186, 1000, 54)
    local info = U.text(U.card(60), "", 62, 252, 1000, 17, { c = K.SOFT })
    local h = U.card(60)
    U.text(h, "CLAN", 262, 292, 200, 14, { c = K.GREY }); U.text(h, "PLAYERS", 700, 292, 110, 14, { c = K.GREY, a = "r" })
    U.text(h, "AVERAGE", 830, 292, 130, 14, { c = K.GREY, a = "r" }); U.text(h, "SR", 1040, 292, 240, 14, { c = K.GREY, a = "r" })
    local PER, at, rows = 8, 1, {}
    for k = 1, PER do
        local y = 318 + (k - 1) * 72
        local g = U.card(50 + k * 30)
        local r = { g = g }
        r.b = U.button(70, y, 1210, 66, function() if r.c then D.open(r.c.id) end end, function(on) r.body.tint(on and K.TILE2 or (r.me and 0x5A1A20 or K.TILE), 90) end)
        r.body = U.slant(g, 56, y, 1264, 66, K.TILE)
        r.medal = U.slant(g, 56, y, 100, 66, K.GOLD, 0)
        r.place = U.text(g, "", 66, y + 18, 80, 26, { a = "c" })
        r.emblem = U.pic(g, nil, 174, y + 5, 56, 56)
        r.tag = U.text(g, "", 252, y + 9, 420, 23)
        r.motto = U.text(g, "", 250, y + 41, 440, 13, { c = K.GREY })
        r.count = U.text(g, "", 700, y + 23, 106, 18, { c = K.SOFT, a = "r" })
        r.avg = U.text(g, "", 826, y + 23, 130, 18, { c = K.SOFT, a = "r" })
        r.sr = U.text(g, "", 1000, y + 18, 280, 27, { a = "r" })
        rows[k] = r
    end
    local empty = U.text(U.card(60), "", 60, 540, 1240, 20, { a = "c", c = K.SOFT })
    local f = U.card(60, 0, 30)
    local pageText
    local paint
    U.sbutton(f, 56, 916, 160, 46, "< PREV", { size = 17 }, function() at = at - 1; paint(true) end)
    pageText = U.text(f, "", 220, 930, 210, 18, { a = "c", c = K.SOFT })
    U.sbutton(f, 434, 916, 160, 46, "NEXT >", { size = 17 }, function() at = at + 1; paint(true) end)
    U.sbutton(f, 590, 916, 250, 46, "FIND MY CLAN", { size = 17 }, function()
        for i, c in ipairs(D.board.list) do if D.mine and c.id == D.mine.id then at = math.ceil(i / PER); paint(true); return end end
        U.say("YOU HAVE NO CLAN YET", K.SOFT)
    end)
    paint = function(animate)
        local list = D.board.list
        local pages = math.max(1, math.ceil(#list / PER))
        at = math.max(1, math.min(pages, at))
        U.set(info, D.note or ("SEASON " .. D.board.season .. ",  " .. K.num(D.board.total) .. " CLANS,  UPDATED " .. K.ago(D.board.fetched)), D.note and K.GOLD or K.SOFT)
        for k, r in ipairs(rows) do
            local c = list[(at - 1) * PER + k]
            r.c, r.me = c, c ~= nil and D.mine ~= nil and c.id == D.mine.id
            U.off(r.g, c == nil); r.b.enable(c ~= nil)
            if c then
                r.body.tint(r.me and 0x5A1A20 or K.TILE)
                local medal = K.MEDAL[c.place]
                if medal then r.medal.tint(medal) end
                r.medal.fade(medal and 1 or 0)
                U.set(r.place, medal and tostring(c.place) or ("#" .. c.place), medal and K.INK or K.WHITE)
                U.image(r.emblem, K.itemImage(c.emblem))
                U.set(r.tag, "[" .. c.tag .. "]  " .. c.name, c.color); U.set(r.motto, c.motto)
                U.set(r.count, #c.members .. " / " .. MAX); U.set(r.avg, K.num(c.sr / math.max(1, #c.members)))
                U.set(r.sr, K.num(c.sr) .. " SR")
                if animate then U.enter(r.g, k * 28, 320, 70, 0, nil, "rows") end
            end
        end
        U.set(empty, #list == 0 and (D.note and "" or "NO CLAN YET: BE THE FIRST ONE") or "")
        U.set(pageText, "PAGE " .. at .. " / " .. pages)
    end
    page.show = function() U.drop("rows"); paint(false) end
    D.onRefresh(function() if U.page == "ranking" then paint(false) end end)
end

-- ------------------------------------------------------------------
-- MANAGE: members, code, edit, leave
-- ------------------------------------------------------------------
local function pageManage(U, D)
    local K = BR95UI
    local page = U.newPage("manage")
    U.backdrop(page.g, "menu_keyart_quickplay_layer_00", { left = 0.95, width = 1920, flat = 0.6, floor = 420, dark = 0.88 })
    U.text(U.card(60), "MANAGE THE CLAN", 58, 188, 1000, 48)
    local sub = U.text(U.card(60), "", 62, 250, 1100, 18, { c = K.SOFT })
    -- a button that asks for a second click
    local function twice(g, x, y, w, h, label, o, action)
        local B, armed = nil, 0
        B = U.sbutton(g, x, y, w, h, label, o, function()
            if not B.live then return end
            if os.clock() - armed > 3 then
                armed = os.clock()
                B.set("SURE ?"); B.paint(K.RED)
                U.after(3000, function() B.set(label); B.paint(o.c or K.TILE2, o.t) end, B)
            else armed = 0; U.drop(B); B.set(label); B.paint(o.c or K.TILE2, o.t); action() end
        end)
        function B.on(yes) B.live = yes; B.enable(yes); B.shape.fade(yes and 1 or 0); U.fade(B.label, yes and 1 or 0) end
        B.on(true)
        return B
    end
    local rows = {}
    for k = 1, MAX do
        local y = 296 + (k - 1) * 100
        local g = U.card(50 + k * 30)
        local r = { g = g }
        U.slant(g, 48, y, 1130, 90, K.TILE)
        r.edge = U.stroke(g, 48, y, 90, 10, K.LINE)
        r.avatar = U.pic(g, nil, 112, y + 12, 66, 66)
        r.name = U.text(g, "", 200, y + 16, 320, 22)
        r.info = U.text(g, "", 198, y + 51, 420, 15, { c = K.GREY })
        r.lead = twice(g, 640, y + 20, 280, 50, "MAKE LEADER", { size = 17 }, function() D.ask("lead", { r.id }) end)
        r.kick = twice(g, 914, y + 20, 226, 50, "REMOVE", { size = 17, c = 0x5A1A20 }, function() D.ask("kick", { r.id }) end)
        rows[k] = r
    end
    local s = U.card(1240, 60)
    local function block(y, title, lines, color)
        U.slant(s, 1216, y, 650, 150, K.TILE)
        U.stroke(s, 1216, y, 150, 12, color)
        U.text(s, title, 1276, y + 16, 540, 21)
        U.text(s, lines, 1268, y + 48, 560, 14, { c = K.SOFT })
    end
    block(296, "CLAN IDENTITY", "NAME, TAG, MOTTO, EMBLEM AND COLOR", K.GOLD)
    local edit = U.sbutton(s, 1260, 370, 330, 54, "EDIT THE CLAN", { size = 18 }, function() if D.me and D.me.leader then D.openEditor(true) end end)
    block(462, "INVITE CODE", "A NEW CODE MAKES THE OLD ONE USELESS", K.BLUE)
    local code = twice(s, 1260, 536, 330, 54, "NEW CODE", { size = 18 }, function() D.ask("code", {}) end)
    block(628, "LEAVE", "THE LAST PLAYER WHO LEAVES CLOSES THE CLAN", K.RED)
    twice(s, 1260, 702, 330, 54, "LEAVE THE CLAN", { size = 18, c = 0x5A1A20 }, function() D.ask("leave", {}) end)
    local function paint()
        local clan, me = D.mine, myId()
        if not clan then return end
        local boss = D.me and D.me.leader
        U.set(sub, boss and "YOU ARE THE LEADER" or "ONLY THE LEADER CAN EDIT THE CLAN AND ITS MEMBERS")
        for k, r in ipairs(rows) do
            local m = clan.members[k]
            U.off(r.g, m == nil)
            r.id = m and m.id
            local other = m ~= nil and boss and m.id ~= me
            r.lead.on(other and true or false); r.kick.on(other and true or false)
            if m then
                r.edge.tint(m.leader and K.GOLD or K.LINE)
                U.image(r.avatar, K.itemImage(m.avatar))
                U.set(r.name, m.name, m.id == me and K.GREEN or K.WHITE)
                local ok, date = pcall(os.date, "%d/%m/%Y", m.joined)
                U.set(r.info, (m.leader and "LEADER" or "MEMBER") .. " SINCE " .. (ok and date or "?") .. ",  " .. K.num(m.sr) .. " SR")
            end
        end
        code.on(boss and true or false)
        edit.enable(boss and true or false); edit.shape.fade(boss and 1 or 0.3); U.fade(edit.label, boss and 1 or 0.3)
    end
    page.show = paint
    D.onRefresh(function() if U.page == "manage" then paint() end end)
end

-- ------------------------------------------------------------------
-- editor: create a clan or edit mine (name, tag, motto, emblem, color)
-- ------------------------------------------------------------------
local STEPS = {
    { key = "name", title = "NAME", max = 20, forbid = "", hint = { "3 TO 20 CHARACTERS", "LETTERS, NUMBERS, SPACE, _ . -", "EVERY CLAN NAME IS UNIQUE" } },
    { key = "tag", title = "TAG", max = 5, forbid = "[_%.%-]", hint = { "2 TO 5 LETTERS OR NUMBERS", "SHOWN BEFORE THE CLAN NAME", "EVERY TAG IS UNIQUE" } },
    { key = "motto", title = "MOTTO", max = 40, forbid = "", hint = { "ONE LINE UNDER THE CLAN NAME", "40 CHARACTERS AT MOST", "YOU CAN LEAVE IT EMPTY" } },
    { key = "look", title = "EMBLEM AND COLOR", hint = { "THE EMBLEM IS THE PICTURE OF THE CLAN", "THE COLOR IS USED ON ITS PAGE", "AND IN THE RANKING" } },
}
local function pageEditor(U, D)
    local K = BR95UI
    local page = U.newPage("editor")
    page.nav = "clan"
    U.backdrop(page.g, "menu_keyart_wz_br_quads_layer00", { left = 0.95, width = 1800, flat = 0.45 })
    local S = { step = 1, d = { name = "", tag = "", motto = "", emblem = EMBLEMS[1], color = 1 }, bars = {}, cells = {}, colors = {} }
    local top = U.card(60)
    local head = U.text(top, "", 58, 184, 1100, 40)
    local sub = U.text(top, "", 62, 236, 1100, 18, { c = K.SOFT })
    for k = 1, #STEPS do S.bars[k] = U.slant(top, 58 + (k - 1) * 277, 268, 272, 10, K.LINE) end
    local preview
    local keys = K.keyboard(U, 60, 300, function() return STEPS[S.step].max or 20 end, function(v) S.d[STEPS[S.step].key] = v; preview() end)
    -- emblems 7 x 4 and the 8 colors
    local grid = U.full(page.g)
    local frame = U.box(grid, 0, 0, 1, 1, K.WHITE, 0)
    for k, id in ipairs(EMBLEMS) do
        local x, y = 60 + ((k - 1) % 7) * 157, 300 + math.floor((k - 1) / 7) * 116
        local c = { x = x, y = y }
        c.b = U.button(x, y, 149, 108, function() S.d.emblem = id; S.paint() end, function(on) U.tint(c.back, on and K.LINE or K.TILE2, 90) end)
        c.back = U.box(grid, x, y, 149, 108, K.TILE2, 1)
        U.pic(grid, K.itemImage(id), x + 27, y + 7, 94, 94)
        S.cells[k] = c
    end
    local mark = U.slant(grid, 0, 0, 100, 6, K.WHITE, 0)
    for k, color in ipairs(COLORS) do
        local x = 56 + (k - 1) * 137
        S.colors[k] = { x = x, b = U.button(x + 8, 782, 128, 56, function() S.d.color = k; S.paint() end) }
        U.slant(grid, x, 782, 146, 56, color)
    end
    local f = U.card(60, 0, 30)
    local back = U.sbutton(f, 46, 930, 230, 56, "BACK", { size = 20 }, function()
        if S.step > 1 then S.step = S.step - 1; S.paint() else U.show(D.mine and "manage" or "start") end
    end)
    local msg = U.text(f, "", 290, 948, 490, 17, { c = K.RED, a = "c" })
    local go = U.sbutton(f, 806, 930, 340, 56, "NEXT", { size = 20, c = K.GREEN, t = K.INK }, function() S.next() end)

    -- live preview
    local v = U.card(1240, 70)
    U.slant(v, 1196, 268, 676, 300, K.TILE)
    local edge = U.stroke(v, 1196, 268, 300, 16, K.RED)
    local pf = U.box(v, 1306, 300, 148, 148, K.RED, 1)
    U.box(v, 1309, 303, 142, 142, K.INK, 1)
    local pe = U.pic(v, nil, 1309, 303, 142, 142)
    local pt = U.slant(v, 1472, 302, 150, 38, K.RED)
    local ptt = U.text(v, "", 1484, 310, 126, 20, { a = "c", c = K.INK })
    local pn = U.text(v, "", 1470, 358, 390, 25)
    local pm = U.text(v, "", 1470, 400, 380, 14, { c = K.SOFT })
    U.text(v, "PREVIEW", 1284, 476, 300, 15, { c = K.GREY })
    U.slant(v, 1196, 584, 676, 130, K.TILE)
    U.stroke(v, 1196, 584, 130, 12, K.GOLD)
    local hint = {}
    for k = 1, 3 do hint[k] = U.text(v, "", 1262 - k * 9, 570 + k * 32, 560, 16, { c = K.SOFT }) end

    preview = function()
        local d, color = S.d, COLORS[S.d.color] or COLORS[1]
        U.tint(pf, color); edge.tint(color); pt.tint(color)
        U.image(pe, K.itemImage(d.emblem))
        U.set(ptt, d.tag ~= "" and ("[" .. d.tag .. "]") or "[TAG]"); U.set(pn, d.name ~= "" and d.name or "CLAN NAME"); U.set(pm, d.motto)
        U.set(msg, "")
    end
    function S.paint()
        local step = STEPS[S.step]
        U.set(head, S.edit and "EDIT THE CLAN" or "CREATE A CLAN")
        U.set(sub, "STEP " .. S.step .. " / " .. #STEPS .. ":  " .. step.title)
        for k, b in ipairs(S.bars) do b.tint(k <= S.step and K.RED or K.LINE, 150) end
        for k = 1, 3 do U.set(hint[k], step.hint[k]) end
        local look = step.key == "look"
        keys.show(not look, S.d[step.key] or "", { upper = true, forbid = step.forbid ~= "" and step.forbid or nil,
            extra = step.key ~= "tag" and "SPACE" or nil, onExtra = function() return #S.d[step.key] < step.max and S.d[step.key] .. " " or S.d[step.key] end })
        U.fade(grid, look and 1 or 0)
        for k, c in ipairs(S.cells) do
            c.b.enable(look)
            if EMBLEMS[k] == S.d.emblem then U.move(frame, c.x - 4, c.y - 4, 157, 116); U.fade(frame, look and 1 or 0) end
        end
        for k, c in ipairs(S.colors) do c.b.enable(look); if k == S.d.color then mark.alpha = 1; mark.move(c.x - 3, 844, 132, 6) end end
        go.set(S.step < #STEPS and "NEXT" or (S.edit and "SAVE" or "CREATE THE CLAN"))
        preview()
    end
    function S.next()
        local d = S.d
        d.name = d.name:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
        d.motto = d.motto:gsub("^%s+", ""):gsub("%s+$", "")
        local key = STEPS[S.step].key
        if key == "name" and (#d.name < 3 or not d.name:match("^[A-Z0-9].*[A-Z0-9]$")) then U.set(msg, "3 CHARACTERS AT LEAST, NO SIGN AT THE ENDS"); return end
        if key == "tag" and #d.tag < 2 then U.set(msg, "2 CHARACTERS AT LEAST"); return end
        if S.step < #STEPS then S.step = S.step + 1; S.paint(); return end
        D.ask(S.edit and "edit" or "create", { d.name, d.tag, d.motto, tostring(d.emblem), tostring(d.color) })
    end
    function D.openEditor(edit)
        local c = D.mine
        S.edit, S.step = edit and c ~= nil, 1
        if S.edit then S.d = { name = c.name, tag = c.tag, motto = c.motto, emblem = c.emblem, color = c.colorIndex }
        else S.d = { name = "", tag = "", motto = "", emblem = EMBLEMS[1], color = 1 } end
        U.show("editor")
    end
    page.show = function() S.paint() end
end

-- ------------------------------------------------------------------
-- the tab
-- ------------------------------------------------------------------
local function build(controller)
    local K = BR95UI
    pcall(math.randomseed, K.now())
    local U, root = K.new(MENU, controller, K.RED)
    local D = { board = readBoard(), me = readMe() }
    local refreshers = {}
    function D.onRefresh(fn) refreshers[#refreshers + 1] = fn end
    local function link()
        D.mine = D.me and D.board.by[D.me.clan] or nil
        -- one line that says why nothing moves, first cause first
        D.note = nil
        if not syncOn() then D.note = "THE CLANS CANNOT UPDATE: OPEN THE ARTEFACT LAUNCHER ONCE"
        elseif D.board.state == "SOON" or D.board.state == "NONE" then D.note = "THE CLAN SERVER IS NOT OPEN YET"
        elseif D.board.state == "OFFLINE" then D.note = "NO INTERNET: RETRYING"
        elseif D.board.state == "ERROR" then D.note = "THE CLAN SERVER HAS A PROBLEM: RETRYING"
        elseif not hasProfile() then D.note = "CREATE YOUR PROFILE IN THE WORLD RANKING TAB FIRST" end
    end
    link()

    local mine = pageClan(U, D, "clan", true)
    local other = pageClan(U, D, "view", false)
    pageStart(U, D); pageJoin(U, D); pageCompare(U, D); pageRanking(U, D); pageManage(U, D); pageEditor(U, D)
    local function home() return D.mine and "clan" or "start" end
    U.nav({ { "clan", "MY CLAN", 180 }, { "compare", "COMPARE", 190 }, { "ranking", "CLAN RANKING", 250 }, { "manage", "MANAGE", 180 } }, function(name)
        if U.busy or D.waiting then return end
        if name == "clan" then U.show(home())
        elseif name ~= "ranking" and not D.mine then U.show("start"); U.say("YOU HAVE NO CLAN YET", K.SOFT)
        else U.show(name) end
    end)
    -- "please wait" veil while the server answers
    local waitPage = U.pages.common
    U.finish()
    local veil = U.full(root)
    U.box(veil, 0, K.TOP, 1920, K.BOTTOM - K.TOP, K.INK, 0.8)
    U.slant(veil, 660, 470, 600, 110, K.TILE)
    local dots = {}
    for k = 1, 5 do dots[k] = U.slant(veil, 800 + (k - 1) * 62, 548, 56, 8, K.LINE) end
    U.text(veil, "TALKING TO THE SERVER", 700, 500, 520, 22, { a = "c" })
    U.fade(veil, 0)

    function D.open(id)
        if D.mine and id == D.mine.id then U.show("clan"); return end
        D.viewed = id
        U.show("view")
    end
    -- asks the job of the launcher for something, waits for its answer
    function D.ask(action, values)
        if D.waiting then return end
        if D.note then U.say(D.note, K.RED); return end
        local n = K.now() .. string.format("%04d", math.random(0, 9999))
        local parts = { "BR95CQ1", n, action }
        for _, v in ipairs(values) do parts[#parts + 1] = (tostring(v):gsub("[|\r\n]", "")) end
        parts[#parts + 1] = "END"
        if not K.write(IO .. "br95_clan_request.txt", table.concat(parts, "|")) then U.say("COULD NOT WRITE THE REQUEST", K.RED); return end
        D.waiting = { n = n, action = action, t = os.clock() }
        U.blocked = true
        U.parkAll()
        U.fade(veil, 1, 120)
    end
    local function answered(answer)
        local w = D.waiting
        D.waiting = nil
        U.blocked = false
        U.parkAll()
        U.fade(veil, 0, 150)
        D.board, D.me = readBoard(), readMe()
        link()
        local a = ANSWERS[answer] or { answer and ("SERVER: " .. string.upper(answer)) or "NO ANSWER: IS THE ARTEFACT LAUNCHER INSTALLED ?" }
        if not a[2] then U.say(a[1], K.RED); return end
        if (answer == "created" or answer == "joined") and D.mine then
            U.show("clan", true)
            U.reveal({ top = answer == "created" and "CLAN CREATED" or "NEW MEMBER", name = "[" .. D.mine.tag .. "] " .. D.mine.name, right = a[1],
                image = K.itemImage(D.mine.emblem), kind = "EMBLEM", color = D.mine.color })
        else
            if answer == "left" or answer == "disbanded" then U.show("start") elseif answer == "edited" then U.show("clan") end
            U.say(a[1], K.GREEN)
        end
        for _, fn in ipairs(refreshers) do pcall(fn) end
    end

    local nextCheck, fetched = 0, D.board.fetched
    U.animate(function(t)
        local w = D.waiting
        if w then
            for k, d in ipairs(dots) do d.tint(math.floor(t * 6) % 5 + 1 == k and K.RED or K.LINE) end
            if t < nextCheck then return end
            nextCheck = t + 0.4
            local f = first("br95_clan_reply.txt")
            if f[1] == "BR95CR1" and f[2] == w.n then answered(f[3] or "")
            elseif os.clock() - w.t > 20 then answered(nil) end
            return
        end
        if t < nextCheck or U.busy then return end
        nextCheck = t + 2
        local head = first("br95_clan_board.txt")
        local moved = int(head[2]) ~= fetched or (head[5] or "NONE") ~= D.board.state
        if moved then D.board, D.me = readBoard(), readMe(); fetched = D.board.fetched end
        link()
        U.set(D.startNote, D.note or "")
        -- my clan appeared or went away (another PC, kicked): the right page
        if (U.page == "clan" or U.page == "compare" or U.page == "manage") and not D.mine then U.show("start")
        elseif U.page == "start" and D.mine then U.show("clan")
        elseif U.page == "clan" then mine.paint(false) elseif U.page == "view" then other.paint(false) end
        for _, fn in ipairs(refreshers) do pcall(fn) end
    end)
    U.set(D.startNote, D.note or "")
    U.show(home())
    return root
end

-- the game does not load the files in the order of their names: the tab waits in a queue for the kit
BR95UITabs = BR95UITabs or {}
BR95UITabs[#BR95UITabs + 1] = { state, { menu = MENU, name = "CLANS", build = build } }
if BR95UI then BR95UI.installTabs() end
