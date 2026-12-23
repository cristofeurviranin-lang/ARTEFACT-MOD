-- BR95 Ranked Events (Ranked 0.6, new look in 0.7): an EVENTS tab in the ranked lobby
-- (after RANKED SHOP), with a CALENDAR page (ranked maps, wipes). Events are written in the EVENTS
-- list below. The tab shows the live, upcoming and last ended ones with a countdown;
-- their challenges are counted on the ranked matches played during the event
-- (br95_ranked_history.txt) and give RP when claimed (claims in br95_events.txt).
-- With no event in the list the tab shows a "no event right now" screen.
-- Everything that moves runs on one 16 ms timer, timed with the clock.
-- The file name sorts after br95_ranked_shop_post.lua on purpose: loaded after it, the
-- tab finds RANKED SHOP in the lobby layouts and goes right after it.
if BR95RankedEvents then return end
local state = { installed = false }
BR95RankedEvents = state

local IO = "jupiter/IO/"
local RP_FILE = IO .. "br95_rp.txt"                     -- BR95P1|rp|END
local HISTORY_FILE = IO .. "br95_ranked_history.txt"    -- H|time|sr_after|delta|kills|deaths|seconds|rp|END
local CLAIM_FILE = IO .. "br95_events.txt"              -- one line per event: E|id|0101|END
local MENU = "BR95RankedEventsMenu"

-- The events. Dates in UTC, "YYYY-MM-DD HH:MM". Example:
-- {
--     id = "nighthunt1",                      -- unique, never reused (claims are saved by id)
--     name = "NIGHT HUNT", tag = "LIMITED EVENT", color = 0xFF8A1E,
--     from = "2026-11-07 18:00", to = "2026-11-10 22:00",
--     art = "loading_mp_jup_escape5_hell_bg", -- game image for the banner (optional)
--     desc = { "FIRST LINE", "SECOND LINE" }, -- up to 4 lines
--     challenges = {                          -- up to 4; stat = kills, matches, wins, srwon, minutes
--         { desc = "GET %s KILLS IN RANKED", stat = "kills", goal = 50, rp = 300 },
--     },
-- },
local EVENTS = {
    {
        -- the x2 itself is applied by br95_ranked_hud_post.lua (RP_X2_FROM / RP_X2_TO: same dates)
        id = "doublerp1",
        name = "DOUBLE RP WEEK", tag = "RP X2 ON EVERY RANKED MATCH", color = 0xFFD166,
        from = "2026-11-06 00:00", to = "2026-11-13 22:00",
        art = "menu_keyart_rankedplay_01_layer_00",
        desc = { "EVERY RANKED MATCH GIVES TWICE THE RP", "PLAY RESURGENCE RANKED WARZONE", "COMPLETE THE QUEST LINE: UP TO 5000 RP", "SPEND THEM IN THE RANKED SHOP" },
        challenges = {
            { desc = "PLAY %s RANKED MATCHES", stat = "matches", goal = 5, rp = 500 },
            { desc = "GET %s KILLS IN RANKED", stat = "kills", goal = 75, rp = 1000 },
            { desc = "WIN %s RANKED MATCHES", stat = "wins", goal = 10, rp = 1500 },
            { desc = "EARN %s SR IN RANKED", stat = "srwon", goal = 600, rp = 2000 },
        },
    },
}

-- what a ranked match adds to a challenge
local STATS = {
    kills = function(m) return m.kills end,
    matches = function() return 1 end,
    wins = function(m) return (m.delta > 0) and 1 or 0 end,
    srwon = function(m) return math.max(0, m.delta) end,
    minutes = function(m) return m.seconds / 60 end,
}

local MAX_LIST, MAX_CH = 6, 4

-- ------------------------------------------------------------------
-- files, dates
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

local function readRP()
    return tonumber((readText(RP_FILE) or ""):match("^BR95P1|(%d+)|END")) or 0
end

local function now()
    local ok, t = pcall(os.time)
    return ok and tonumber(t) or 0
end

-- "YYYY-MM-DD HH:MM" (UTC) -> seconds since 1970 (no os.time: it reads local time)
local function utc(s)
    local y, m, d, hh, mm = tostring(s or ""):match("^(%d+)%-(%d+)%-(%d+)%s+(%d+):(%d+)")
    if not y then return nil end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return (era * 146097 + doe - 719468) * 86400 + tonumber(hh) * 3600 + tonumber(mm) * 60
end

local function countdown(seconds)
    seconds = math.max(0, math.floor(seconds))
    local d = math.floor(seconds / 86400)
    local text = string.format("%02dH %02dM %02dS", math.floor(seconds % 86400 / 3600), math.floor(seconds % 3600 / 60), seconds % 60)
    return (d > 0) and (d .. "D " .. text) or text
end

local function readHistory()
    local list = {}
    for line in (readText(HISTORY_FILE) or ""):gmatch("[^\n]+") do
        local f = {}
        for part in line:gmatch("[^|]+") do f[#f + 1] = part end
        if f[1] == "H" and #f >= 8 then
            list[#list + 1] = { time = tonumber(f[2]) or 0, delta = tonumber(f[4]) or 0,
                kills = tonumber(f[5]) or 0, seconds = tonumber(f[7]) or 0 }
        end
    end
    return list
end

local function readClaims()
    local claims = {}
    for id, bits in (readText(CLAIM_FILE) or ""):gmatch("E|([^|\n]+)|(%d*)|END") do claims[id] = bits end
    return claims
end

local function saveClaims(claims)
    local lines = {}
    for id, bits in pairs(claims) do lines[#lines + 1] = "E|" .. id .. "|" .. bits .. "|END" end
    table.sort(lines)
    return writeText(CLAIM_FILE, table.concat(lines, "\n") .. "\n")
end

-- events to show: live (ending first), upcoming (starting first), the 2 last ended
local function eventList()
    local t = now()
    local live, soon, ended = {}, {}, {}
    for _, e in ipairs(EVENTS) do
        local from, to = utc(e.from), utc(e.to)
        if from and to and e.id then
            local item = { e = e, from = from, to = to }
            if t < from then item.status = "soon"; soon[#soon + 1] = item
            elseif t < to then item.status = "live"; live[#live + 1] = item
            else item.status = "ended"; ended[#ended + 1] = item end
        end
    end
    table.sort(live, function(a, b) return a.to < b.to end)
    table.sort(soon, function(a, b) return a.from < b.from end)
    table.sort(ended, function(a, b) return a.to > b.to end)
    local list = {}
    for _, x in ipairs(live) do list[#list + 1] = x end
    for _, x in ipairs(soon) do list[#list + 1] = x end
    for k = 1, math.min(2, #ended) do list[#list + 1] = ended[k] end
    while #list > MAX_LIST do table.remove(list) end
    return list
end

-- value of a challenge: ranked matches played between the start and the end
local function challengeValue(ch, item, history)
    local fn = STATS[ch.stat] or STATS.matches
    local sum = 0
    for _, m in ipairs(history) do
        if m.time >= item.from and m.time < item.to then sum = sum + fn(m) end
    end
    return math.min(ch.goal, math.floor(sum))
end

local STATUS = { live = { "LIVE NOW", 0x5ED082 }, soon = { "UPCOMING", 0x4FA3FF }, ended = { "ENDED", 0x969CA6 } }

-- "NEW" badge under the EVENTS tab, the game's own (tab button :SetBreadcrumb, as the
-- game does for WEAPONS / BATTLE PASS): on while a live event was never opened.
-- Opened events are kept in br95_events_seen.txt (BR95ES1|id,id|END).
local SEEN_FILE = IO .. "br95_events_seen.txt"

local function liveUnseen()
    local seen = readText(SEEN_FILE) or ""
    for _, item in ipairs(eventList()) do
        if item.status == "live" and not seen:find("[|,]" .. item.e.id .. "[|,]") then return true end
    end
    return false
end

local function markSeen()
    local ids = {}
    for _, item in ipairs(eventList()) do if item.status == "live" then ids[#ids + 1] = item.e.id end end
    local old = (readText(SEEN_FILE) or ""):match("^BR95ES1|([^|]*)|END") or ""
    if old ~= "" then ids[#ids + 1] = old end
    writeText(SEEN_FILE, "BR95ES1|" .. table.concat(ids, ",") .. "|END")
end

-- the tab bar (the element with GetTabIndexByWidgetName): a .Tabs field of a parent,
-- else searched in the whole lobby tree from its top element (4000 elements at most)
local function hasTabApi(e)
    local ok, yes = pcall(function() return type(e.GetTabIndexByWidgetName) == "function" end)
    return ok and yes
end

local function findTabs(el)
    local top, p = el, el
    for _ = 1, 40 do
        local up
        pcall(function() up = p:getParent() end)
        if not up then break end
        local tabs
        pcall(function() tabs = up.Tabs end)
        if tabs and hasTabApi(tabs) then return tabs, "parent .Tabs" end
        top, p = up, up
    end
    local queue, head = { top }, 1
    while head <= #queue and head <= 4000 do
        local node = queue[head]
        head = head + 1
        if hasTabApi(node) then return node, "tree search" end
        local child
        pcall(function() child = node:getFirstChild() end)
        while child do
            queue[#queue + 1] = child
            local nextChild
            pcall(function() nextChild = child:getNextSibling() end)
            child = nextChild
        end
    end
    return nil, "not found (" .. (head - 1) .. " elements seen)"
end

-- sets the badge from any element of the lobby; true once the tab bar was found.
-- The game's own badge (tab:SetBreadcrumb) does not show on a tab added by a mod: a
-- red NEW pill of ours is drawn under the EVENTS button instead.
-- What was found is written to br95_badge_diag.txt (one line).
function state.badge(el, on)
    if on == nil then on = liveUnseen() end
    local tabs, how = findTabs(el)
    if not tabs then
        writeText(IO .. "br95_badge_diag.txt", "tabs " .. how .. "\n")
        return false
    end
    local index, tab
    pcall(function() index = tabs:GetTabIndexByWidgetName(MENU) end)
    pcall(function() tab = index and tabs:GetTabAtIndex(index) end)
    writeText(IO .. "br95_badge_diag.txt", "tabs " .. how .. " | index " .. tostring(index) .. " | tab "
        .. tostring(tab and tab.id) .. " | on " .. tostring(on) .. "\n")
    if not tab then return true end
    local pill = state.pill
    if not pill or pill.tab ~= tab then
        pill = LUI.UIElement.new(); pill.id = "BR95EventsNew"
        -- under the button: x from its centre, y from its bottom edge
        pill:SetAnchorsAndPosition(0.5, 0.5, 1, 0, -34, 34, 3, 23)
        local back = LUI.UIImage.new()
        back:SetAnchorsAndPosition(0, 1, 0, 1, 0, 68, 0, 20)
        back:SetRGB(0xE0303A, 0)
        pill:addElement(back)
        local label = LUI.UIText.new()
        label:SetAnchorsAndPosition(0, 1, 0, 1, 0, 68, 2, 18)
        if FONTS and FONTS.GetFont and FONTS.PrimaryBold and FONTS.PrimaryBold.File then
            pcall(label.SetFont, label, FONTS.GetFont(FONTS.PrimaryBold.File))
        end
        pcall(label.SetFontSize, label, 16)
        if label.SetAlignment and LUI.Alignment then label:SetAlignment(LUI.Alignment.Center) end
        label:SetRGB(0xFFFFFF, 0)
        label:setText("NEW")
        pill:addElement(label)
        tab:addElement(pill)
        pill.tab = tab
        state.pill = pill
    end
    pill:SetAlpha(on and 1 or 0, 150)
    return true
end

-- ------------------------------------------------------------------
-- pages (look and animations: br95_ranked_kit_post.lua)
-- ------------------------------------------------------------------
local function dateText(format, t)
    local ok, s = pcall(os.date, format, t)
    return ok and string.upper(s) or "?"
end

-- ---------------- EVENTS ----------------
local function pageEvents(U, D)
    local K = BR95UI
    local page = U.newPage("events")
    local list = D.list
    local art = U.backdrop(page.g, "menu_keyart_rankedplay_01_layer_00", { left = 0.96, width = 1500, floor = 600, dark = 0.95 })
    if #list == 0 then
        local g = U.card(500, 0, 50)
        U.pic(g, "jup_icon_mode_wz_ranked", 850, 300, 220, 220)
        U.text(g, "NO EVENT RIGHT NOW", 260, 552, 1400, 58, { a = "c" })
        U.text(g, "LIMITED EVENTS WITH CHALLENGES AND RP SHOW UP HERE", 260, 630, 1400, 20, { a = "c", c = K.SOFT })
        U.sbutton(g, 780, 690, 360, 60, "SEE THE CALENDAR", { size = 22 }, function() U.show("calendar") end)
        return
    end

    local a = U.card(60)
    local tag = U.slant(a, 58, 194, 230, 36, K.GREEN)
    local tagText = U.text(a, "", 72, 202, 202, 18, { a = "c", c = K.INK })
    local sub = U.text(a, "", 306, 203, 800, 18, { c = K.SOFT })
    local name = U.text(a, "", 58, 246, 1240, 74)
    local count = U.text(a, "", 62, 342, 900, 30, { c = K.GOLD })
    local desc = {}
    for k = 1, 4 do desc[k] = U.text(U.card(80 + k * 30), "", 62, 398 + (k - 1) * 30, 900, 17, { c = K.SOFT }) end
    local w = U.card(120)
    local dates = U.text(w, "", 62, 532, 900, 16, { c = K.GREY })
    local timeBar = U.bar(w, 60, 562, 900, 14, K.GOLD)

    -- challenges, 2 by 2
    U.section(U.card(60), "EVENT CHALLENGES", 66, 616)
    local none = U.text(U.card(60), "", 66, 690, 900, 19, { c = K.GREY })
    local rows = {}
    for k = 1, MAX_CH do
        local col, row = (k - 1) % 2, math.floor((k - 1) / 2)
        local x, y = 74 + col * 900 - row * 14, 660 + row * 146
        local g = U.card(x, 0, 40, K.E.back)
        local r = { g = g, x = x, y = y }
        U.slant(g, x, y, 896, 132, K.TILE)
        r.edge = U.stroke(g, x, y, 132, 13, K.GOLD)
        r.desc = U.text(g, "", x + 66, y + 18, 560, 24)
        r.fill, r.bar = U.bar(g, x + 50, y + 74, 520, 16, K.GOLD)
        r.value = U.text(g, "", x + 330, y + 98, 226, 16, { a = "r", c = K.SOFT })
        U.pic(g, K.STAR, x + 612, y + 12, 38, 38)
        r.reward = U.text(g, "", x + 654, y + 18, 210, 24, { c = K.GOLD })
        r.btn = U.sbutton(g, x + 600, y + 62, 236, 50, "CLAIM", { size = 19 }, function() if r.claim then r.claim() end end)
        rows[k] = r
    end

    -- the events, on the right
    local side = U.card(1500, 46)
    local tabs, sel = {}, 1
    local item

    local function paintRows(animate)
        local e, claims, history = item.e, readClaims(), readHistory()
        local bits, chs = claims[e.id] or "", e.challenges or {}
        U.set(none, #chs == 0 and "NO CHALLENGE IN THIS EVENT" or "")
        for n, r in ipairs(rows) do
            local ch = chs[n]
            U.off(r.g, ch == nil)
            r.btn.enable(ch ~= nil)
            r.claim = nil
            r.pct = 0
            if ch then
                local v = challengeValue(ch, item, history)
                local done, claimed = v >= ch.goal, bits:sub(n, n) == "1"
                local ok, str = pcall(string.format, ch.desc or "", K.num(ch.goal))
                U.set(r.desc, ok and str or (ch.desc or ""), claimed and K.DIM or K.WHITE)
                U.set(r.value, K.num(v) .. " / " .. K.num(ch.goal))
                U.set(r.reward, "+" .. K.num(ch.rp or 0) .. " RP")
                local color = claimed and K.DIM or (done and K.GREEN or (e.color or K.GOLD))
                r.edge.tint(color); r.bar.tint(color)
                r.btn.set(claimed and "CLAIMED" or (done and "CLAIM" or (item.status == "soon" and "SOON" or (item.status == "ended" and "ENDED" or "IN PROGRESS"))))
                r.btn.paint((done and not claimed) and K.GREEN or K.TILE2, (done and not claimed) and K.INK or K.GREY)
                r.pct = v / ch.goal
                if not animate then r.fill(r.pct) end
                r.claim = function()
                    local now_ = readClaims()
                    local b = now_[e.id] or ""
                    if b:sub(n, n) == "1" or challengeValue(ch, item, readHistory()) < ch.goal then return end
                    while #b < n do b = b .. "0" end
                    now_[e.id] = b:sub(1, n - 1) .. "1" .. b:sub(n + 1)
                    if not saveClaims(now_) then return end
                    K.writeRP(K.readRP() + (ch.rp or 0))
                    U.sparks(30, r.x + 720, r.y + 86, K.GOLD)
                    U.say("+" .. K.num(ch.rp or 0) .. " RP", K.GOLD)
                    U.refreshRP()
                    paintRows(false)
                end
            end
        end
        if animate then
            U.drop("rows")
            U.tween(320, 800, K.E.quart, function(x) for _, r in ipairs(rows) do if r.claim then r.fill(r.pct * x) end end end, nil, "rows")
        end
    end

    local function pick(k)
        item = list[k]
        if not item then return end
        sel = k
        local e = item.e
        local color, st = e.color or K.GOLD, STATUS[item.status]
        U.image(art, e.art or "menu_keyart_rankedplay_01_layer_00")
        tag.tint(st[2]); U.set(tagText, st[1])
        U.set(sub, e.tag or "")
        U.set(name, e.name or "EVENT")
        U.tint(count, color)
        for n = 1, 4 do U.set(desc[n], e.desc and e.desc[n] or "") end
        U.set(dates, "FROM " .. dateText("%d/%m/%Y %H:%M", item.from) .. "  TO  " .. dateText("%d/%m/%Y %H:%M", item.to))
        for n, t in ipairs(tabs) do t.paint(n == k and K.WHITE or K.TILE2, n == k and K.INK or K.SOFT) end
        D.lastSec = nil
        paintRows(true)
    end
    if #list > 1 then
        U.section(side, "ALL EVENTS", 1500, 196)
        for k, it in ipairs(list) do
            tabs[k] = U.sbutton(side, 1490 - k * 4, 236 + (k - 1) * 54, 374, 48, it.e.name or "EVENT", { size = 17 }, function() pick(k) end)
        end
    end

    U.animate(function()
        if U.page ~= "events" or not item then return end
        local sec = now()
        if sec == D.lastSec then return end
        D.lastSec = sec
        if item.status == "soon" then U.set(count, sec < item.from and ("STARTS IN " .. countdown(item.from - sec)) or "STARTED: REOPEN THE TAB")
        elseif item.status == "live" then U.set(count, sec < item.to and ("ENDS IN " .. countdown(item.to - sec)) or "ENDED")
        else U.set(count, "THIS EVENT IS OVER") end
        timeBar(math.max(0, math.min(1, (sec - item.from) / math.max(1, item.to - item.from))))
    end)
    page.show = function() pick(sel) end
    pick(1)
end

-- ---------------- CALENDAR: ranked maps and wipes ----------------
local function pageCalendar(U)
    local K = BR95UI
    local page = U.newPage("calendar")
    U.backdrop(page.g, "menu_keyart_quickplay_layer_00", { left = 0.92, width = 1920, flat = 0.6, floor = 420, dark = 0.9 })
    U.section(U.card(60), "RANKED MAPS", 66, 194)
    local rp = rawget(_G, "BR95RankedPlaylist")
    if type(rp) == "table" and type(rp.mapAt) == "function" then
        local at = now()
        for k = 1, 4 do
            local ok, map, ends = pcall(rp.mapAt, at)
            if not ok or type(map) ~= "table" then break end
            local x, y, w, h = 44 + (k - 1) * 448, 236, 490, 330
            local s = h * K.SLANT
            local g = U.card(x, 0, 46, K.E.back)
            U.slant(g, x, y, w, h, k == 1 and K.TILE2 or K.TILE)
            -- the picture sits between the two slanted sides
            local pw = w - s - 40
            U.pic(g, map.art, x + s * 0.62 + 20, y + 20, pw, pw * 1296 / 2280, k == 1 and 1 or 0.55)
            U.slant(g, x - 2, y + h - 92, w - s + 26, 4, k == 1 and K.GREEN or K.LINE)
            U.text(g, map.name, x + 46, y + h - 76, 340, 25)
            U.text(g, k == 1 and "NOW" or dateText("%a %d/%m", at), x + 34, y + h - 38, 170, 17, { c = k == 1 and K.GREEN or K.SOFT })
            U.text(g, "UNTIL " .. dateText("%d/%m %H:%M", ends), x + 170, y + h - 38, 210, 15, { c = K.GREY, a = "r" })
            at = ends + 1
        end
    end
    -- wipes (calendar of br95_ranked_post.lua)
    local menuState = rawget(_G, "BR95RankedMenu")
    if type(menuState) ~= "table" or type(menuState.nextWipes) ~= "function" then return end
    U.section(U.card(60), "WIPES", 66, 610)
    local b = U.card(60)
    U.slant(b, 50, 652, 900, 230, K.TILE)
    U.stroke(b, 50, 652, 230, 16, K.GOLD)
    local kind = U.text(b, "", 146, 676, 700, 19, { c = K.SOFT })
    local count = U.text(b, "", 132, 712, 780, 50, { c = K.GOLD })
    U.text(b, "A RANK WIPE PUTS EVERY SR BACK TO 0. YOU KEEP YOUR RP AND YOUR ITEMS", 116, 790, 760, 15, { c = K.SOFT })
    U.text(b, "THE NEXT SEASON STARTS AT ONCE, WITH NEW QUESTS AND NEW REWARDS", 108, 820, 760, 15, { c = K.GREY })
    local list = menuState.nextWipes(now(), 5)
    for k = 2, #list do
        local y = 652 + (k - 2) * 59
        local g = U.card(960 + k * 40, 60, 0)
        local x = 960 - (k - 2) * 14
        U.slant(g, x, y, 900, 52, K.TILE)
        U.text(g, dateText("%a %d/%m/%Y  %H:%M", list[k].t), x + 40, y + 15, 500, 20)
        U.text(g, list[k].rp and "FULL WIPE (SR + RP)" or "RANK WIPE (SR)", x + 520, y + 17, 340, 16, { c = list[k].rp and K.RED or K.GREY, a = "r" })
    end
    local last
    U.animate(function()
        if U.page ~= "calendar" then return end
        local sec = now()
        if sec == last then return end
        last = sec
        local w = menuState.nextWipes(sec, 1)[1]
        U.set(kind, "NEXT: " .. (w.rp and "FULL WIPE (SR + RP)" or "RANK WIPE (SR)") .. ",  " .. dateText("%a %d/%m/%Y %H:%M", w.t))
        U.set(count, countdown(w.t - sec))
    end)
end

local function build(controller)
    local K = BR95UI
    local U, root = K.new(MENU, controller, K.GOLD)
    local D = { list = eventList() }
    pageEvents(U, D)
    pageCalendar(U)
    local bar = U.nav({ { "events", "EVENTS", 170 }, { "calendar", "CALENDAR", 200 } }, function(name) U.show(name) end)
    U.wallet(bar)
    U.finish()
    U.show("events")
    -- the events are seen: the NEW badge of the tab goes (tried each second until the tab bar
    -- is reachable from this page)
    pcall(markSeen)
    local done, wait = false, 0
    U.animate(function(t)
        if done or t < wait then return end
        wait = t + 1
        local ok, found = pcall(state.badge, root, false)
        done = ok and found
    end)
    return root
end

-- the game does not load the files in the order of their names: the tab waits in a queue for the kit
BR95UITabs = BR95UITabs or {}
BR95UITabs[#BR95UITabs + 1] = { state, { menu = MENU, name = "EVENTS", build = build } }
if BR95UI then BR95UI.installTabs() end
