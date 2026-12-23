-- BR95 Ranked UI kit (Ranked 0.7): the look shared by the RANKED, RANKED SHOP, EVENTS, WORLD
-- RANKING and CLANS tabs. Dark background with the game's key art, slanted shapes (all the same
-- angle), blade transitions, sparks, unlock and promotion scenes. Only pictures of the game:
-- nothing is shipped with the mod. Global: BR95UI.
-- Coordinates: x 0..1920 from the left of the screen, y 0..1080 from the top; the tabs draw
-- between y = TOP (under the game's tab bar) and 1080.
-- Buttons = the game's GenericButton made invisible, our shapes are drawn over it. Only buttons
-- built with the tab get input; those of a hidden page wait off screen.
-- The game may load this file before or after the tabs (seen on 2026-12-23: RANKED, SHOP and EVENTS
-- came first): each tab waits in the BR95UITabs queue, K.installTabs empties it.
if BR95UI then return end
local K = {}
BR95UI = K

K.TOP, K.BOTTOM = 110, 1080
K.SLANT = 0.27                             -- horizontal shift of a slanted edge / its height
K.INK, K.TILE, K.TILE2, K.LINE = 0x090B0E, 0x14171D, 0x1F242D, 0x2F3540
K.WHITE, K.SOFT, K.GREY, K.DIM = 0xFFFFFF, 0xCDD1D8, 0x969CA6, 0x5F6672
K.RED, K.GOLD, K.GREEN, K.BLUE, K.AMBER = 0xE0303A, 0xF2C14E, 0x5ED082, 0x4FA3FF, 0xFFB347
K.MEDAL = { 0xF2C14E, 0xCDD1D8, 0xCD7F32 }

-- pictures of the game used by the kit
local TEX_WIDE = "hud_splash_parallelogram_background"   -- 128 x 64, shape x 9..119, y 6..58, shift 28
local TEX_THIN = "hud_splash_accent_slash"               -- 64 x 72, shape fills it, shift 44
local TEX_MID = "hud_splash_parallelogram"               -- 64 x 64, shape x 9..55, y 6..58, shift 28
local TEX_GLOW = "ui_generic_glow"                       -- 256 x 256, light in the middle
local TEX_HEX = "hud_splash_gamemode_hexagon_rotated"    -- 256 x 256, outline
K.STAR = "iw9_ui_icon_leagueplay_star_filled"
K.SR = "iw9_ui_icon_leagueplay_skill_rating"

-- the official divisions: name, first SR, colour, icon
K.RANKS = {
    { name = "BRONZE", start = 0, color = 0xCD7F32, icon = "bronze" },
    { name = "SILVER", start = 1000, color = 0xC8C8C8, icon = "silver" },
    { name = "GOLD", start = 2000, color = 0xE8C05A, icon = "gold" },
    { name = "PLATINUM", start = 3500, color = 0x5FE0C8, icon = "platinum" },
    { name = "DIAMOND", start = 5000, color = 0x4FA3FF, icon = "diamond" },
    { name = "CRIMSON", start = 8000, color = 0xE0303A, icon = "crimson" },
    { name = "IRIDESCENT", start = 12000, color = 0xC77DFF, icon = "iridescent" },
    { name = "TOP 250", start = 17000, color = 0xF2C14E, icon = "top250" },
}
local ROMAN = { "I", "II", "III" }

-- division of an SR: index, step 1..3 (nil for the Top 250), label, colour
function K.division(sr)
    local i = 1
    for k, r in ipairs(K.RANKS) do if sr >= r.start then i = k end end
    local r, nextRank = K.RANKS[i], K.RANKS[i + 1]
    if not nextRank then return i, nil, r.name, r.color end
    local step = math.min(3, math.floor((sr - r.start) / ((nextRank.start - r.start) / 3)) + 1)
    return i, step, r.name .. " " .. ROMAN[step], r.color
end

-- ------------------------------------------------------------------
-- files, numbers, items
-- ------------------------------------------------------------------
function K.read(path)
    local text
    pcall(function()
        local f = io.open(path, "r")
        if f then text = f:read("*a"); f:close() end
    end)
    return text
end

function K.write(path, text)
    return (pcall(function()
        local f = io.open(path, "w")
        if not f then error("open") end
        f:write(text); f:close()
    end))
end

function K.now()
    local ok, t = pcall(os.time)
    return ok and tonumber(t) or 0
end

local RP_FILE = "jupiter/IO/br95_rp.txt"
function K.readRP() return tonumber((K.read(RP_FILE) or ""):match("^BR95P1|(%d+)|END")) or 0 end
function K.writeRP(rp) return K.write(RP_FILE, "BR95P1|" .. math.max(0, math.floor(rp)) .. "|END") end

-- 12345 -> "12 345"
function K.num(n)
    n = math.floor((tonumber(n) or 0) + 0.5)
    local s, out = tostring(math.abs(n)), ""
    while #s > 3 do out = " " .. s:sub(-3) .. out; s = s:sub(1, -4) end
    return (n < 0 and "-" or "") .. s .. out
end

-- 93784 -> "1D 02H 03M" (or "02H 03M 04S" under a day)
function K.span(s)
    s = math.max(0, math.floor(s))
    local d, h, m = math.floor(s / 86400), math.floor(s % 86400 / 3600), math.floor(s % 3600 / 60)
    if d > 0 then return string.format("%dD %02dH %02dM", d, h, m) end
    return string.format("%02dH %02dM %02dS", h, m, s % 60)
end

function K.ago(t)
    local s = math.max(0, K.now() - (t or 0))
    if s < 60 then return s .. "S AGO" end
    if s < 3600 then return math.floor(s / 60) .. " MIN AGO" end
    if s < 86400 then return math.floor(s / 3600) .. "H AGO" end
    return math.floor(s / 86400) .. " DAYS AGO"
end

function K.itemImage(id)
    if not id or id <= 0 or type(LOOT) ~= "table" or type(LOOT.GetItemImageByID) ~= "function" then return nil end
    local ok, image = pcall(LOOT.GetItemImageByID, id)
    if ok and type(image) == "string" and image ~= "" then return image end
    return nil
end

function K.itemName(id)
    if id and id > 0 and type(LOOT) == "table" and type(LOOT.GetItemNameByID) == "function" then
        local ok, name = pcall(LOOT.GetItemNameByID, id)
        if ok and type(name) == "string" and name ~= "" then
            if Engine and type(Engine.Localize) == "function" then
                local good, text = pcall(Engine.Localize, name)
                if good and type(text) == "string" and text ~= "" then name = text end
            end
            return string.upper(name)
        end
    end
    return "ITEM " .. tostring(id or "")
end

-- width / height of an item's picture, by kind (so a square camo is not stretched)
K.ASPECT = { CAMO = 1, WEAPON = 2, OPERATOR = 0.75, OPERATOR_SKIN = 0.75, EMBLEM = 1, CARD = 4 }

-- ------------------------------------------------------------------
-- curves
-- ------------------------------------------------------------------
local E = {}
K.E = E
function E.line(x) return x end
function E.out(x) x = 1 - x; return 1 - x * x * x end
function E.quart(x) x = 1 - x; return 1 - x * x * x * x end
function E.inout(x) if x < 0.5 then return 4 * x * x * x end x = 2 - 2 * x; return 1 - x * x * x / 2 end
-- goes a bit past the end and comes back
function E.back(x) x = x - 1; return 1 + 2.2 * x * x * x + 1.2 * x * x end

-- the game's own animations: a move or a fade with a duration is ONE order, drawn by the game at
-- every frame. Without its list of curves the kit moves things itself, frame by frame.
local EASING = LUI and type(LUI.EASING) == "table" and LUI.EASING or nil
K.native = EASING ~= nil
local function curve(...)
    for _, name in ipairs({ ... }) do
        local v = EASING and rawget(EASING, name)
        if v ~= nil then return v end
    end
end
local CURVE = { [E.out] = curve("outCubic", "outQuadratic", "outSine"), [E.quart] = curve("outQuartic", "outCubic", "outQuadratic"),
    [E.inout] = curve("inOutCubic", "inOutQuadratic", "inOutSine"), [E.back] = curve("outBack", "outCubic", "outQuadratic"), [E.line] = curve("linear") }

-- ------------------------------------------------------------------
-- MEASURES, test version only (K.PERF = false when published): time to build a tab and slowest
-- frames of each transition, in jupiter/IO/br95_perf.txt
-- ------------------------------------------------------------------
K.PERF = false
local perf = { lines = {}, name = nil }
function K.watch(name, born)
    if not K.PERF then return end
    perf.name, perf.n, perf.sum, perf.max, perf.slow, perf.to = name, 0, 0, 0, 0, nil
    perf.build = born and (os.clock() - born) * 1000 or nil
end
function K.frame(ms, now)
    if not perf.name then return end
    perf.to = perf.to or now + 700
    if perf.n > 0 then
        perf.sum, perf.max = perf.sum + ms, math.max(perf.max, ms)
        if ms > 34 then perf.slow = perf.slow + 1 end
    end
    perf.n = perf.n + 1
    if now < perf.to then return end
    perf.lines[#perf.lines + 1] = string.format("%s | %s%d frames, average %.1f ms, slowest %.0f ms, %d over 34 ms", perf.name,
        perf.build and string.format("built in %.0f ms, ", perf.build) or "", perf.n - 1, perf.sum / math.max(1, perf.n - 1), perf.max, perf.slow)
    perf.name = nil
    if #perf.lines > 80 then table.remove(perf.lines, 1) end
    if not perf.curves then
        perf.curves = {}
        pcall(function() for k in pairs(EASING or {}) do perf.curves[#perf.curves + 1] = tostring(k) end end)
    end
    K.write("jupiter/IO/br95_perf.txt", "curves of the game: " .. (EASING and table.concat(perf.curves, " ") or "NONE") .. "\n" .. table.concat(perf.lines, "\n") .. "\n")
end

local function setImage(el, material) el:setImage(RegisterMaterial(material), 0) end

-- ------------------------------------------------------------------
-- one tab: K.new(id, controller, accent colour) -> U (drawing, pages, animations), root.
-- An element is first a light record ("node"). The game's element is made when it is needed: at
-- once for the open page, little by little for the others once the tab is there (a tab opened
-- with 2000 elements and 24000 orders: that was the freeze). A node also skips the orders that
-- change nothing.
-- ------------------------------------------------------------------
function K.new(id, controller, accent)
    local U = { tweens = {}, anims = {}, pages = {}, cardOf = {}, order = {}, page = nil, accent = accent or K.RED }
    local root = LUI.UIElement.new(); root.id = id
    root:SetAnchorsAndPosition(0.5, 0.5, 0, 1, -960, 960, 0, 1080)
    local AL = LUI.Alignment or {}
    local SIDE = { l = AL.Left, c = AL.Center, r = AL.Right }
    local bornAt = os.clock()

    -- ---------------- elements ----------------
    local Node = {}
    Node.__index = Node
    -- kind: nil = group, 1 = picture or plain box, 2 = text
    local function create(n)
        local el
        if n.kind == 2 then el = LUI.UIText.new()
        elseif n.kind == 1 then el = LUI.UIImage.new()
        else el = LUI.UIElement.new() end
        n.el = el
        el:SetAnchorsAndPosition(0, 1, 0, 1, n.l, n.r, n.t, n.b)
        if n.kind == 2 then
            if FONTS and FONTS.GetFont then
                local f = n.thin and FONTS.SecondaryRegular or FONTS.PrimaryBold
                if f and f.File then pcall(el.SetFont, el, FONTS.GetFont(f.File)) end
            end
            if el.SetFontSize then pcall(el.SetFontSize, el, n.size) end
            if el.SetAlignment and SIDE.l then el:SetAlignment(SIDE[n.side]) end
        end
        if n.rgb then pcall(el.SetRGB, el, n.rgb, 0) end
        if n.mat and not pcall(setImage, el, n.mat) then n.alpha = 0 end
        if n.str then pcall(el.setText, el, n.str) end
        if n.alpha ~= 1 then pcall(el.SetAlpha, el, n.alpha, 0) end
        if n.hidden then pcall(el.SetVisible, el, false) end
        n.up.el:addElement(el)
    end
    -- makes what is still missing in a node and everything inside it
    local function whole(n)
        if not n.el then create(n) end
        for _, k in ipairs(n.kids or {}) do if not k.lazy then whole(k) end end
    end
    -- same, `count` elements at a time; job = its stack; true when there is nothing left
    local function some(job, count)
        while count > 0 do
            local top = job[#job]
            if not top then return true end
            local kid = top.n.kids and top.n.kids[top.i]
            if kid then
                top.i = top.i + 1
                if not kid.el then create(kid); count = count - 1 end
                if kid.kids then job[#job + 1] = { n = kid, i = 1 } end
            else job[#job] = nil end
        end
        return false
    end
    local top = setmetatable({ el = root }, Node)
    U.root = top
    local function newNode(parent, kind, x, y, w, h, lazy)
        if parent == root then parent = top end
        local n = setmetatable({ kind = kind, l = x, r = x + w, t = y, b = y + h, alpha = 1, up = parent, lazy = lazy }, Node)
        return n
    end
    local function attach(n)
        local up = n.up
        up.kids = up.kids or {}
        up.kids[#up.kids + 1] = n
        if up.el and not n.lazy then whole(n) end
        return n
    end
    -- (same names as the game's functions: the pages use a node like an element)
    function Node.SetAnchorsAndPosition(n, _, _, _, _, l, r, t, b, ms, ease)
        if n.l == l and n.r == r and n.t == t and n.b == b then return end
        n.l, n.r, n.t, n.b = l, r, t, b
        local el = n.el
        if not el then return end
        if ms then pcall(el.SetAnchorsAndPosition, el, 0, 1, 0, 1, l, r, t, b, ms, ease)
        else pcall(el.SetAnchorsAndPosition, el, 0, 1, 0, 1, l, r, t, b) end
    end
    function Node.SetAlpha(n, a, ms)
        if n.alpha == a then return end
        n.alpha = a
        if n.el then pcall(n.el.SetAlpha, n.el, a, ms or 0) end
    end
    function Node.SetRGB(n, c, ms)
        if n.rgb == c then return end
        n.rgb = c
        if n.el then pcall(n.el.SetRGB, n.el, c, ms or 0) end
    end
    function Node.setText(n, str)
        str = tostring(str)
        if n.str == str then return end
        n.str = str
        if n.el then pcall(n.el.setText, n.el, str) end
    end
    function Node.SetVisible(n, on)
        if (not n.hidden) == on then return end
        n.hidden = not on
        if n.el then pcall(n.el.SetVisible, n.el, on) end
    end

    function U.full(parent, lazy) return attach(newNode(parent, nil, 0, 0, 1920, 1080, lazy)) end
    function U.move(el, x, y, w, h, ms, ease) if el then el:SetAnchorsAndPosition(0, 1, 0, 1, x, x + w, y, y + h, ms, ease) end end
    function U.fade(el, a, ms) if el then el:SetAlpha(a, ms) end end
    function U.tint(el, c, ms) if el then el:SetRGB(c, ms) end end
    function U.box(g, x, y, w, h, color, alpha)
        local n = newNode(g, 1, x, y, w, h)
        n.rgb, n.alpha = color, alpha or 1
        return attach(n)
    end
    -- sets the picture of an element; no picture = hidden
    function U.image(el, material, alpha)
        local ok = material ~= nil
        if ok and (el.mat ~= material) then
            el.mat = material
            if el.el then ok = pcall(setImage, el.el, material) end
            if not ok then el.mat = nil end
        end
        el:SetAlpha(ok and (alpha or 1) or 0)
        return ok
    end
    function U.pic(g, material, x, y, w, h, alpha, color)
        local n = newNode(g, 1, x, y, w, h)
        n.mat, n.rgb, n.alpha = material, color, material ~= nil and (alpha or 1) or 0
        return attach(n)
    end
    -- o = { c = colour, a = "l" / "c" / "r", b = false for the thin font }; the box is a bit
    -- higher than the letters, a text wider than w goes to a second line in the game
    function U.text(g, str, x, y, w, size, o)
        o = o or {}
        local n = newNode(g, 2, x, y, w, size + 6)
        n.str, n.size, n.side, n.thin, n.rgb = tostring(str), size, o.a or "l", o.b == false, o.c or K.WHITE
        return attach(n)
    end
    function U.set(el, str, color)
        if not el then return end
        el:setText(str)
        if color then U.tint(el, color) end
    end

    -- the slanted shape: x, y, w, h = the box around it. Its two ends are the game's slanted
    -- picture (margins and angle measured on the picture), a plain box fills the middle.
    -- Returns { move, tint, fade }.
    function U.slant(g, x, y, w, h, color, alpha)
        local P = { color = color, alpha = alpha or 1 }
        local left = U.pic(g, TEX_WIDE, x, y, w, h, P.alpha, color)
        local mid = U.box(g, x, y, w, h, color, 0)
        local right = U.pic(g, TEX_WIDE, x, y, w, h, 0, color)
        function P.move(nx, ny, nw, nh)
            P.x, P.y, P.w, P.h = nx, ny, nw, nh
            local s = nh * K.SLANT
            local sy = nh / 52
            local cap = s / 28                       -- scale that gives the ends the right angle
            P.long = nw >= 110 * cap
            if P.long then
                U.move(left, nx - 9 * cap, ny - 6 * sy, 128 * cap, 64 * sy)
                U.move(right, nx + nw - 119 * cap, ny - 6 * sy, 128 * cap, 64 * sy)
                U.move(mid, nx + s, ny, math.max(0, nw - 2 * s), nh)
            else
                cap = math.max(0.5, nw) / 110        -- short: one picture, stretched
                U.move(left, nx - 9 * cap, ny - 6 * sy, 128 * cap, 64 * sy)
            end
            P.fade(P.alpha)
        end
        function P.tint(c, ms) P.color = c; U.tint(left, c, ms); U.tint(mid, c, ms); U.tint(right, c, ms) end
        function P.fade(a, ms)
            P.alpha = a
            U.fade(left, a, ms); U.fade(mid, P.long and a or 0, ms); U.fade(right, P.long and a or 0, ms)
        end
        P.move(x, y, w, h)
        return P
    end
    -- thin slanted stroke, the coloured edge of a card: thick = its width
    function U.stroke(g, x, y, h, thick, color, alpha)
        local w = h * K.SLANT + thick
        -- this picture has a shift of 44 for a stroke of 20: two of them side by side if thicker
        local s = h * K.SLANT
        local sx = s / 44
        local els = {}
        local n = math.max(1, math.ceil(thick / (20 * sx)))
        for k = 1, n do
            local off = (n == 1) and 0 or (thick - 20 * sx) * (k - 1) / (n - 1)
            els[k] = U.pic(g, TEX_THIN, x + off, y, 64 * sx, h, alpha or 1, color)
        end
        return { w = w, tint = function(c, ms) for _, el in ipairs(els) do U.tint(el, c, ms) end end,
            fade = function(a, ms) for _, el in ipairs(els) do U.fade(el, a, ms) end end }
    end
    -- the two small red marks in front of a section title
    function U.section(g, str, x, y, color)
        U.stroke(g, x, y + 2, 22, 7, color or U.accent)
        U.stroke(g, x + 12, y + 2, 22, 7, color or U.accent)
        return U.text(g, str, x + 38, y, 900, 22)
    end
    -- slanted progress bar; returns fill(0..1), fill object
    function U.bar(g, x, y, w, h, color, back)
        U.slant(g, x, y, w, h, back or K.LINE)
        local f = U.slant(g, x, y, 1, h, color, 0)
        return function(pct)
            pct = math.max(0, math.min(1, pct))
            f.alpha = pct > 0.004 and 1 or 0
            f.move(x, y, math.max(h * K.SLANT + 2, w * pct), h)
        end, f
    end
    -- fades made of strips (no gradient picture has a full black end)
    function U.fadeX(g, x, y, w, h, color, a0, a1, n)
        -- whole pixels, edge to edge: an overlap would show as a line
        n = n or 36
        local from = x
        for k = 1, n do
            local to = math.floor(x + w * k / n + 0.5)
            U.box(g, from, y, to - from, h, color, a0 + (a1 - a0) * (k - 0.5) / n)
            from = to
        end
    end
    function U.fadeY(g, x, y, w, h, color, a0, a1, n)
        n = n or 28
        local from = y
        for k = 1, n do
            local to = math.floor(y + h * k / n + 0.5)
            U.box(g, x, from, w, to - from, color, a0 + (a1 - a0) * (k - 0.5) / n)
            from = to
        end
    end
    -- division shield, centred on cx, cy by its visible part (the picture has uneven margins);
    -- size = visible height. `el` = an element to reuse
    function U.shield(g, idx, cx, cy, size, alpha, el)
        local r = K.RANKS[idx] or K.RANKS[1]
        local name = "iw9_ui_icon_leagueplay_rank_0_" .. r.icon .. (size > 52 and "_large" or "")
        local top = idx == #K.RANKS
        local s = size / (top and 0.87 or 0.785)
        local x, y = cx - s * 0.5, cy - s * (top and 0.4635 or 0.508)
        if el then U.move(el, x, y, s, s); U.image(el, name, alpha); return el end
        return U.pic(g, name, x, y, s, s, alpha)
    end
    -- the SR logo by its visible part: x, y = its top left, h = visible height; returns el, width
    function U.srIcon(g, x, y, h, alpha)
        local s = h / 166
        return U.pic(g, K.SR, x - 12 * s, y - 55 * s, 288 * s, 256 * s, alpha), 264 * s
    end
    -- item picture kept in proportion, centred in a box; `kind` gives the shape
    function U.itemRect(kind, x, y, w, h)
        local a = K.ASPECT[kind or ""] or 1
        local pw, ph = w, w / a
        if ph > h then pw, ph = h * a, h end
        return x + (w - pw) / 2, y + (h - ph) / 2, pw, ph
    end
    function U.item(g, image, kind, x, y, w, h)
        local px, py, pw, ph = U.itemRect(kind, x, y, w, h)
        return U.pic(g, image, px, py, pw, ph)
    end

    -- ---------------- animation ----------------
    -- step(e) with e 0 -> 1 along `ease`, after `delay` ms, during `dur` ms; `fade` fades an
    -- element in; a later U.drop(tag) stops the tweens of that tag
    function U.tween(delay, dur, ease, step, fade, tag)
        U.tweens[#U.tweens + 1] = { delay = delay, dur = dur, ease = ease or E.out, step = step, fade = fade, tag = tag }
        pcall(step, 0)
        if fade then U.fade(fade, 0) end
    end
    function U.drop(tag)
        for k = #U.tweens, 1, -1 do if U.tweens[k].tag == tag then table.remove(U.tweens, k) end end
    end
    local function runTweens(ms)
        for k = #U.tweens, 1, -1 do
            local tw = U.tweens[k]
            if tw then
                tw.start = tw.start or ms
                tw.frames = (tw.frames or 0) + 1
                local x = (ms - tw.start - tw.delay) / tw.dur
                -- safety: if the clock ever stalls, a tween still ends after enough frames
                if tw.frames > (tw.delay + tw.dur) / 3 + 120 then x = 1 end
                if x >= 0 then
                    if tw.fade and not tw.faded then
                        tw.faded = true
                        U.fade(tw.fade, tw.full or 1, math.max(1, math.floor(tw.dur * 0.6)))
                    end
                    if x >= 1 then x = 1; table.remove(U.tweens, k) end
                    pcall(tw.step, tw.ease(x))
                    if x >= 1 and tw.done then pcall(tw.done) end
                end
            end
        end
    end
    -- calls fn once after `delay` ms
    function U.after(delay, fn, tag)
        U.tween(delay, 1, E.line, function(e) if e >= 1 then fn() end end, nil, tag)
    end
    -- a full-screen group goes from (x0, y0) to (x1, y1) along `ease`; done() at the end
    function U.slide(g, delay, dur, x0, y0, x1, y1, ease, tag, done)
        ease = ease or E.out
        if K.native then
            g:SetAnchorsAndPosition(0, 1, 0, 1, x0, 1920 + x0, y0, 1080 + y0)
            U.after(delay, function() g:SetAnchorsAndPosition(0, 1, 0, 1, x1, 1920 + x1, y1, 1080 + y1, dur, CURVE[ease]) end, tag)
            if done then U.after(delay + dur + 20, done, tag) end
            return
        end
        U.tween(delay, dur, ease, function(e)
            local x, y = x0 + (x1 - x0) * e, y0 + (y1 - y0) * e
            g:SetAnchorsAndPosition(0, 1, 0, 1, x, 1920 + x, y, 1080 + y)
            if done and e >= 1 then done() end
        end, nil, tag)
    end
    -- a full-screen group slides in from (dx, dy) and fades in
    function U.enter(g, delay, dur, dx, dy, ease, tag)
        U.fade(g, 0)
        U.slide(g, delay, dur, dx, dy, 0, 0, ease, tag)
        U.after(delay, function() U.fade(g, 1, math.floor(dur * 0.6)) end, tag)
    end
    -- an element goes to another box; bars that grow, marks that travel
    function U.grow(el, delay, dur, x, y, w, h, ease, tag)
        ease = ease or E.quart
        if K.native then
            U.after(delay, function() U.move(el, x, y, w, h, dur, CURVE[ease]) end, tag)
            return
        end
        local l, t, w0, h0 = el.l, el.t, el.r - el.l, el.b - el.t
        U.tween(delay, dur, ease, function(e) U.move(el, l + (x - l) * e, t + (y - t) * e, w0 + (w - w0) * e, h0 + (h - h0) * e) end, nil, tag)
    end
    function U.animate(fn) U.anims[#U.anims + 1] = fn end
    -- a number that counts from its last value to the new one; fmt(n) -> text
    function U.count(el, to, fmt, delay, dur, from)
        local a, last = from or 0, -1
        U.tween(delay or 0, dur or 900, E.quart, function(e)
            local ms = os.clock() * 1000
            if e > 0 and e < 1 and ms - last < 40 then return end
            last = ms
            local n = a + (to - a) * e
            U.set(el, fmt and fmt(n) or K.num(n))
        end, nil, "count")
    end

    -- ---------------- pages ----------------
    -- page = its groups (cards) that come in one after the other, its buttons
    function U.newPage(name)
        local common = name == "common"
        local p = { name = name, g = U.full(common and top or U.pagesG, not common), cards = {}, buttons = {} }
        if not common then p.g.alpha, p.g.hidden = 0, true end
        U.pages[name] = p
        U.building = p
        return p
    end
    -- a card of the page: arrives when the blade passes over x, from (dx, dy)
    function U.card(x, dx, dy, ease)
        local p = U.building
        local g = U.full(p.g)
        local c = { g = g, x = x or 0, dx = dx or -46, dy = dy or 0, ease = ease }
        p.cards[#p.cards + 1] = c
        U.cardOf[g] = c
        return g
    end
    -- a card that is empty for now: not shown when its page opens
    function U.off(g, off)
        if U.cardOf[g] then U.cardOf[g].off = off end
        U.fade(g, off and 0 or 1)
    end
    -- The real buttons are few and shared by the pages: each page puts its own places on them when
    -- it opens (a game button is heavy, and only those built with the tab get input).
    local pads, bars = {}, {}                  -- buttons of the open page, of the page bar
    local function park(b)
        local s = b.pad
        if not s then return end
        local on = b.on and (b.p.name == "common" or U.page == b.p.name) and not U.blocked
        local x, y, w, h = b.x, on and b.y or 4000, b.w, b.h
        if s.x == x and s.y == y and s.w == w and s.h == h then return end
        s.x, s.y, s.w, s.h = x, y, w, h
        pcall(s.btn.SetAnchorsAndPosition, s.btn, 0, 1, 0, 1, x, x + w, y, y + h)
    end
    local function newPad(list)
        local btn = MenuBuilder.BuildRegisteredType("GenericButton", { controllerIndex = controller })
        btn:SetAnchorsAndPosition(0, 1, 0, 1, 0, 100, 4000, 4050)
        U.padsG.el:addElement(btn)
        if btn.Text then pcall(btn.Text.setText, btn.Text, "") end
        pcall(btn.SetAlpha, btn, 0, 0)
        local s = { btn = btn }
        btn:addEventHandler("button_action", function()
            local b = s.b
            if not b or not b.on or U.blocked or (b.p.name ~= "common" and U.page ~= b.p.name) then return end
            pcall(b.action)
        end)
        pcall(btn.addEventHandler, btn, "button_over", function()
            s.hot = s.b
            if s.b and s.b.on and s.b.over then pcall(s.b.over, true) end
        end)
        pcall(btn.addEventHandler, btn, "button_up", function()
            local b = s.hot
            s.hot = nil
            if b and b.over then pcall(b.over, false) end
        end)
        list[#list + 1] = s
        return s
    end
    local function takePads(p, list)
        for k = #list + 1, #p.buttons do newPad(list) end
        for k, s in ipairs(list) do
            local b = p.buttons[k]
            if s.b ~= b then
                if s.hot and s.hot.over then pcall(s.hot.over, false) end
                s.hot = nil
                if s.b then s.b.pad = nil end
                s.b = b
            end
            if b then b.pad = s; park(b)
            elseif s.y ~= 4000 then
                s.x, s.y, s.w, s.h = 0, 4000, 100, 50
                pcall(s.btn.SetAnchorsAndPosition, s.btn, 0, 1, 0, 1, 0, 100, 4000, 4050)
            end
        end
    end
    function U.parkAll()
        for _, name in ipairs({ "common", U.page }) do
            for _, b in ipairs(U.pages[name] and U.pages[name].buttons or {}) do park(b) end
        end
    end
    -- invisible button; over(true / false) when the cursor enters / leaves
    function U.button(x, y, w, h, action, over)
        local p = U.building
        local b = { p = p, x = x, y = y, w = w, h = h, on = true, action = action, over = over }
        function b.enable(on) b.on = on; park(b) end
        function b.place(nx, ny, nw, nh) b.x, b.y, b.w, b.h = nx, ny, nw or b.w, nh or b.h; park(b) end
        p.buttons[#p.buttons + 1] = b
        if U.finished and U.page == p.name then takePads(p, pads) end
        return b
    end
    -- slanted button with its label: o = { c = colour, t = text colour, size }. The label is
    -- drawn in the group g; returns { set(label), paint(colour, text colour), enable(on) }
    function U.sbutton(g, x, y, w, h, label, o, action)
        o = o or {}
        local B = { c = o.c or K.TILE2, t = o.t or K.WHITE }
        B.shape = U.slant(g, x, y, w, h, B.c)
        -- a light edge under the button when the cursor is on it
        B.edge = U.slant(g, x - 1, y + h - 5, h * K.SLANT + 12, 5, K.WHITE, 0)
        local size = o.size or 20
        B.label = U.text(g, label, x + h * K.SLANT, y + (h - size) / 2 - 2, w - 2 * h * K.SLANT, size, { c = B.t, a = "c" })
        B.b = U.button(x, y, w, h, action, function(on)
            U.drop(B)
            local from, to = B.over or 0, on and 1 or 0
            U.tween(0, 160, E.out, function(e)
                B.over = from + (to - from) * e
                B.edge.alpha = (B.over > 0.02) and 0.9 or 0
                B.edge.move(x - 1, y + h - 5, math.max(12, (w - h * K.SLANT) * B.over), 5)
            end, nil, B)
        end)
        function B.set(str) U.set(B.label, str) end
        function B.paint(c, t) B.shape.tint(c); U.tint(B.label, t or K.WHITE) end
        function B.enable(on) B.b.enable(on) end
        return B
    end

    -- ---------------- background ----------------
    -- One set of dark fades for the whole tab, between the arts of the pages and their content:
    -- a page only moves them and changes how dark they are (few elements, a smooth change).
    local V = {}
    local function buildVeil()
        local T, H = K.TOP, K.BOTTOM - K.TOP
        U.box(top, 0, T, 1920, H, K.INK, 1)
        U.arts = U.full(top)
        local g = U.full(top)
        V.flat = U.box(g, 0, T, 1920, H, K.INK, 0)
        V.left = U.full(g)
        U.box(V.left, -700, T, 700, H, K.INK, 1)
        U.fadeX(V.left, 0, T, 1500, H, K.INK, 1, 0, 40)
        V.floor = U.full(g)
        U.fadeY(V.floor, 0, -240, 1920, 240, K.INK, 0, 1, 24)
        U.box(V.floor, 0, 0, 1920, H, K.INK, 1)
        U.fadeY(g, 0, T, 1920, 70, K.INK, 0.8, 0, 10)
    end
    -- art of the page being built. o = { mode = "right" (keeps its proportions, on the right),
    -- zoom = n (only its top left part), flat = dark over everything, left = dark on the left over
    -- `width` px, floor = y where the bottom is dark, dark = how much, over(g) = more pictures }
    function U.backdrop(_, art, o)
        o = o or {}
        local T, H = K.TOP, K.BOTTOM - K.TOP
        local g = U.full(U.arts, true)
        g.alpha, g.hidden = 0, true
        local el
        if o.zoom then el = U.pic(g, art, 0, T, 1920 * o.zoom, 1920 * o.zoom * 1296 / 2280)
        elseif o.mode == "right" then
            local w = H * 2280 / 1296
            el = U.pic(g, art, 1920 - w, T, w, H)
        else el = U.pic(g, art, 0, T, 1920, H) end
        if o.over then o.over(g) end
        U.building.art, U.building.bg = g, o
        return el
    end
    local function showArt(p, first)
        for _, q in ipairs(U.order) do if q.art and q.art ~= p.art and q.open then U.fade(q.art, 0, first and 0 or 200) end end
        local o = p.bg
        if not o then return end
        U.fade(p.art, 1, first and 0 or 200)
        U.fade(V.flat, o.flat or 0, first and 0 or 200)
        local x, y = (o.width or 1300) - 1500, o.floor or K.BOTTOM
        local left, dark = o.left or 0.94, o.floor and (o.dark or 0.95) or 0
        U.drop("veil")
        local at = V.at
        V.at = { x = x, y = y }
        if first or not at then
            V.left:SetAnchorsAndPosition(0, 1, 0, 1, x, 1920 + x, 0, 1080)
            V.floor:SetAnchorsAndPosition(0, 1, 0, 1, 0, 1920, y, 1080 + y)
            U.fade(V.left, left); U.fade(V.floor, dark)
            return
        end
        U.fade(V.left, left, 220); U.fade(V.floor, dark, 220)
        if at.x ~= x then U.slide(V.left, 0, 240, V.left.l, 0, x, 0, E.out, "veil") end
        if at.y ~= y then U.slide(V.floor, 0, 240, 0, V.floor.t, 0, y, E.out, "veil") end
    end

    -- ---------------- page bar ----------------
    -- defs = { { "page", "LABEL", width }, .. }; a white shape glides to the open page
    function U.nav(defs, onOpen)
        local p = U.newPage("common")
        U.fade(p.g, 1)
        local bar = U.full(p.g)
        local x, y, h = 58, 126, 40
        U.navAt = {}
        for _, d in ipairs(defs) do
            local w = d[3]
            U.navAt[d[1]] = { x = x, w = w }
            U.slant(bar, x, y, w, h, K.TILE2)
            x = x + w - h * K.SLANT + 7
        end
        U.navEnd = x
        local first = U.navAt[defs[1][1]]
        U.mark = U.slant(bar, first.x, y, first.w, h, K.WHITE)
        for _, d in ipairs(defs) do
            local at = U.navAt[d[1]]
            at.label = U.text(bar, d[2], at.x + 8, y + 10, at.w - 16, 17, { a = "c", c = K.SOFT })
            U.button(at.x + 4, y, at.w - 8, h, function() onOpen(d[1]) end, function(on)
                if U.navNow ~= at then U.tint(at.label, on and K.WHITE or K.SOFT, 100) end
            end)
        end
        U.enter(bar, 0, 360, -60, 0)
        U.navY, U.navH = y, h
        return bar
    end
    function U.navTo(name)
        local at = U.navAt and U.navAt[name]
        if not at or U.navNow == at then return end
        if U.navNow then U.tint(U.navNow.label, K.SOFT, 120) end
        U.tint(at.label, K.INK, 120)
        local from = U.navNow or at
        U.navNow = at
        U.drop("nav")
        U.tween(0, 260, E.out, function(e)
            U.mark.move(from.x + (at.x - from.x) * e, U.navY, from.w + (at.w - from.w) * e, U.navH)
        end, nil, "nav")
    end
    -- RP balance on the right of the page bar; counts to the new value
    function U.wallet(g)
        U.slant(g, 1630, 126, 232, 40, K.TILE)
        U.pic(g, K.STAR, 1650, 131, 30, 30)
        U.rpText = U.text(g, "", 1680, 135, 166, 21, { c = K.GOLD, a = "r" })
        U.rpShown = K.readRP()
        U.set(U.rpText, K.num(U.rpShown) .. " RP")
    end
    function U.refreshRP()
        if not U.rpText then return end
        local a, b = U.rpShown or 0, K.readRP()
        if a == b then return end
        U.rpShown = b
        U.drop("rp")
        U.tint(U.rpText, b < a and K.RED or K.GREEN)
        U.tween(0, 700, E.out, function(e)
            U.set(U.rpText, K.num(a + (b - a) * e) .. " RP")
            if e >= 1 then U.tint(U.rpText, K.GOLD, 300) end
        end, nil, "rp")
    end

    buildVeil()
    U.pagesG, U.padsG = U.full(top), U.full(top)

    -- ---------------- blades (transitions) ----------------
    -- built last (U.finish): drawn over everything
    local W = {}
    local function buildBlades()
        W.g = U.full(top)
        U.fade(W.g, 0)
        local T, H = K.TOP, K.BOTTOM - K.TOP
        local s = H * K.SLANT
        W.s = s
        -- the tab opens: a dark curtain with its coloured edge, one group that slides away
        W.open = U.full(W.g)
        U.slant(W.open, 0, T, 3000, H, K.INK)
        local cap = s / 28
        U.pic(W.open, TEX_MID, -190 - 9 * cap, T - 6 * H / 52, 64 * cap, 64 * H / 52, 1, U.accent)
        U.pic(W.open, TEX_THIN, -60, T, 64 * s / 44, H, 1, K.WHITE)
        W.trail = U.full(W.g)
        U.pic(W.trail, TEX_THIN, -330, T, 64 * s / 44, H, 1, U.accent)
        -- thin blades (12 px): the game's stroke is too thick at this height, so 10 short ones
        -- end to end along the slope, moved together
        local function fine(g, x, color)
            for k = 1, 10 do U.pic(g, TEX_THIN, x + s - k * s / 10, T + (k - 1) * H / 10, 64 * s / 440, H / 10, 1, color) end
        end
        W.fine, W.light = U.full(W.g), U.full(W.g)
        fine(W.fine, 0, U.accent); fine(W.fine, 11, U.accent); fine(W.light, -60, K.WHITE)
    end
    local function away(g) g:SetAnchorsAndPosition(0, 1, 0, 1, -5000, -3080, 0, 1080) end
    -- the tab opens: the screen is dark, the blades leave to the right
    function U.wipeOpen()
        local s = W.s
        U.drop("wipe")
        away(W.fine); away(W.light)
        U.fade(W.g, 1)
        U.slide(W.trail, 60, 460, -s - 60, 0, 2400, 0, E.inout, "wipe")
        U.slide(W.open, 60, 460, -s - 60, 0, 1920 + s + 640, 0, E.inout, "wipe", function() U.fade(W.g, 0) end)
        U.sparks(12, 0, 500, U.accent, "wind")
    end
    -- another page: a thin blade crosses, the new page appears behind it
    function U.wipePage()
        local s = W.s
        U.drop("wipe")
        away(W.open); away(W.trail)
        U.fade(W.g, 1)
        U.slide(W.light, 0, 340, -s - 100, 0, 2050, 0, E.inout, "wipe")
        U.slide(W.fine, 0, 360, -s - 100, 0, 2020, 0, E.inout, "wipe", function() U.fade(W.g, 0) end)
    end

    local jobs = {}                            -- pages still to be made, see U.finish
    local function shut(p)
        p.open = false
        p.g:SetVisible(false)
        local now = U.pages[U.page or ""]
        if p.art and not (now and now.art == p.art) then p.art:SetVisible(false) end
    end
    function U.show(name, quiet)
        local p = U.pages[name]
        if not p then return end
        local first = U.page == nil
        local old = U.pages[U.page or ""]
        U.page = name
        U.drop("page"); U.drop("count"); U.drop("shut"); U.drop("say")
        U.fade(U.statusG, 0)
        -- pages a quick second click left half closed
        for _, q in ipairs(U.order) do if q.open and q ~= p and q ~= old then U.fade(q.g, 0); shut(q) end end
        for _, g in ipairs({ p.g, p.art or p.g }) do if g.lazy then g.lazy = nil; whole(g) end end
        showArt(p, first)
        if old and old ~= p then
            U.fade(old.g, 0, 70)
            U.after(240, function() shut(old) end, "shut")
        end
        p.open = true
        p.g:SetVisible(true)
        if p.art then p.art:SetVisible(true) end
        U.fade(p.g, 1)
        takePads(p, pads)
        U.parkAll()
        U.navTo(p.nav or name)
        local base = first and 230 or 40
        if p.show then pcall(p.show, base) end
        for _, c in ipairs(p.cards) do
            if not c.off then
                U.enter(c.g, base + c.x / 1920 * 200 + (c.late or 0), 320, c.dx, c.dy, c.ease, "page")
            else U.fade(c.g, 0) end
        end
        if first then U.wipeOpen() elseif not quiet then U.wipePage() end
        U.calmAt = os.clock() * 1000 + (first and 900 or 620)
        K.watch(id .. " " .. name, first and bornAt or nil)
    end

    -- ---------------- sparks ----------------
    local S = { list = {}, n = 0 }
    local function buildSparks()
        S.g = U.full(top)
        S.live = 0
        for k = 1, 60 do S.list[k] = { life = 0 } end
    end
    -- mode: nil = burst from x, y; "wind" = thrown to the right; "ember" = rises slowly
    function U.sparks(n, x, y, color, mode)
        for _ = 1, n do
            S.n = S.n % #S.list + 1
            local p = S.list[S.n]
            p.el = p.el or U.pic(S.g, TEX_THIN, -50, 0, 6, 16, 0)
            S.live = S.live + ((p.life > 0) and 0 or 1)
            U.tint(p.el, color)
            local r = math.random
            if mode == "wind" then
                p.x, p.y, p.vx, p.vy, p.g, p.k, p.f = x + r() * 500, K.TOP + r() * 960, 1.6 + r() * 1.9, -0.05 + r() * 0.1, 0, 0.0016, 0.0016
            elseif mode == "ember" then
                p.x, p.y, p.vx, p.vy, p.g, p.k, p.f = x + r() * 900, y + r() * 60, -0.03 - r() * 0.06, -0.08 - r() * 0.13, 0, 0, 0.00022
            else
                local a, v = r() * 6.283, 0.25 + r() * 1.15
                p.x, p.y, p.vx, p.vy, p.g, p.k, p.f = x, y, math.cos(a) * v, math.sin(a) * v, 0.0007, 0.0021, 0.0009 + r() * 0.0008
            end
            p.size, p.life = (mode == "ember") and (2 + r() * 3) or (3 + r() * 4), 1
        end
    end
    U.animate(function(_, dt)
        if (S.live or 0) == 0 then return end
        for _, p in ipairs(S.list) do
            if p.life > 0 then
                p.life = p.life - p.f * dt
                local slow = math.max(0, 1 - p.k * dt)
                p.vx, p.vy = p.vx * slow, p.vy * slow + p.g * dt
                p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
                if p.life <= 0 or p.y < K.TOP or p.x > 1960 then p.life = 0; S.live = S.live - 1; U.fade(p.el, 0)
                else
                    -- longer when it goes fast
                    local len = p.size * 2.6 + math.min(26, math.abs(p.vx) * 14)
                    U.move(p.el, p.x, p.y, len * 0.62 + p.size, len)
                    U.fade(p.el, math.min(1, p.life * 1.5))
                end
            end
        end
    end)

    -- ---------------- scenes: unlock, promotion, miss ----------------
    local F = {}
    local CX, CY = 960, 470
    local function buildScenes()
        F.g = U.full(top, true)
        F.g.alpha = 0
        F.veil = U.box(F.g, 0, K.TOP, 1920, K.BOTTOM - K.TOP, K.INK, 0.96)
        F.glow = U.pic(F.g, TEX_GLOW, CX - 700, CY - 560, 1400, 1120, 0, K.GOLD)
        F.ring1 = U.pic(F.g, TEX_HEX, CX, CY, 1, 1, 0, K.GOLD)
        F.ring2 = U.pic(F.g, TEX_HEX, CX, CY, 1, 1, 0, K.WHITE)
        F.old = U.pic(F.g, nil, CX, CY, 1, 1)
        F.pic = U.pic(F.g, nil, CX, CY, 1, 1)
        F.tagG = U.full(F.g)
        F.tag = U.slant(F.tagG, CX - 270, 716, 540, 42, K.GOLD)
        F.tagText = U.text(F.tagG, "", CX - 252, 726, 504, 20, { c = K.INK, a = "c" })
        F.nameG = U.full(F.g)
        F.name = U.text(F.nameG, "", 160, 776, 1600, 72, { a = "c" })
        F.subG = U.full(F.g)
        F.sub = U.text(F.subG, "", 160, 868, 1600, 24, { c = K.SOFT, a = "c" })
        F.flash = U.box(F.g, 0, K.TOP, 1920, K.BOTTOM - K.TOP, K.WHITE, 0)
    end
    local function rings(delay, color)
        for k, el in ipairs({ F.ring1, F.ring2 }) do
            if k == 1 then U.tint(el, color) end
            U.tween(delay + (k - 1) * 110, 820, E.out, function(e)
                local s = 150 + 205 * e
                U.move(el, CX - s, CY - s, 2 * s, 2 * s)
                U.fade(el, (e <= 0) and 0 or (1 - e))
            end, nil, "scene")
        end
    end
    local function endScene(delay)
        U.tween(delay, 260, E.line, function(e)
            U.fade(F.g, 1 - e)
            if e >= 1 then U.busy, U.blocked = false, false; U.parkAll() end
        end, nil, "scene")
    end
    local function startScene()
        U.drop("scene")
        if F.g.lazy then F.g.lazy = nil; whole(F.g) end
        U.busy, U.blocked = true, true
        U.parkAll()
        U.fade(F.g, 1); U.fade(F.flash, 0); U.fade(F.glow, 0); U.fade(F.old, 0); U.fade(F.pic, 0)
        U.fade(F.ring1, 0); U.fade(F.ring2, 0)
        U.tint(F.veil, K.INK)
        U.tween(0, 200, E.out, function(e) U.fade(F.veil, 0.96 * e) end, nil, "scene")
    end
    local function texts(delay, o)
        F.tag.tint(o.color); U.set(F.tagText, o.top or "")
        U.set(F.name, o.name or ""); U.set(F.sub, o.right or "")
        U.enter(F.tagG, delay, 320, -140, 0, nil, "scene")
        U.enter(F.nameG, delay + 70, 360, 0, 40, nil, "scene")
        U.enter(F.subG, delay + 170, 320, 0, 24, nil, "scene")
    end
    -- o = { image, kind, name, top (tag), right (line under the name), color }
    function U.reveal(o)
        startScene()
        o.color = o.color or K.GOLD
        U.image(F.pic, o.image, 0)
        U.tint(F.glow, o.color)
        local bx, by, bw, bh = U.itemRect(o.kind, CX - 270, CY - 230, 540, 460)
        rings(170, o.color)
        U.tween(150, 420, E.back, function(e)
            local s = 0.55 + 0.45 * e
            U.move(F.pic, bx + bw * (1 - s) / 2, by + bh * (1 - s) / 2 + 90 * (1 - e), bw * s, bh * s)
            U.fade(F.pic, math.min(1, e * 1.6))
        end, nil, "scene")
        U.tween(150, 500, E.out, function(e) U.fade(F.glow, 0.55 * e) end, nil, "scene")
        U.after(210, function() U.sparks(34, CX, CY, o.color); U.sparks(10, CX, CY, K.WHITE) end, "scene")
        texts(320, o)
        endScene(2400)
    end
    -- the old shield shakes and bursts, the new one slams in
    function U.promote(oldIdx, newIdx, label, line)
        startScene()
        local color = K.RANKS[newIdx].color
        U.tint(F.glow, color)
        local function place(el, idx, size, dx) U.shield(nil, idx, CX + (dx or 0), CY - 20, size, 1, el) end
        U.tween(120, 300, E.out, function(e) place(F.old, oldIdx, 270 * (0.8 + 0.2 * e)); U.fade(F.old, e) end, nil, "scene")
        U.tween(480, 440, E.line, function(e)
            if e > 0 then place(F.old, oldIdx, 270 + 16 * e, math.sin(e * 60) * 13 * e) end
        end, nil, "scene")
        U.tween(920, 110, E.line, function(e)
            if e > 0 then place(F.old, oldIdx, 286 + 130 * e); U.fade(F.old, 1 - e) end
        end, nil, "scene")
        U.after(920, function() U.sparks(24, CX, CY, K.RANKS[oldIdx].color) end, "scene")
        U.tween(1010, 380, E.back, function(e)
            if e > 0 then place(F.pic, newIdx, 330 * (2.2 - 1.2 * e)); U.fade(F.pic, math.min(1, e * 2)) end
        end, nil, "scene")
        U.tween(1080, 280, E.out, function(e) U.fade(F.flash, (e <= 0) and 0 or 0.45 * (1 - e)) end, nil, "scene")
        U.after(1100, function() U.sparks(40, CX, CY, color); U.sparks(14, CX, CY, K.GOLD) end, "scene")
        U.tween(1040, 500, E.out, function(e) U.fade(F.glow, 0.6 * e) end, nil, "scene")
        rings(1090, color)
        texts(1240, { top = "PROMOTED", name = label, right = line, color = color })
        endScene(3700)
    end
    -- a lost bet: the screen goes red once
    function U.miss()
        U.drop("scene")
        if F.g.lazy then F.g.lazy = nil; whole(F.g) end
        U.fade(F.g, 1); U.tint(F.veil, K.RED)
        for _, el in ipairs({ F.glow, F.old, F.pic, F.tagG, F.nameG, F.subG, F.ring1, F.ring2, F.flash }) do U.fade(el, 0) end
        U.tween(0, 520, E.out, function(e)
            U.fade(F.veil, 0.4 * (1 - e))
            if e >= 1 then U.fade(F.g, 0); U.tint(F.veil, K.INK) end
        end, nil, "scene")
    end

    -- a short message at the bottom of the page
    local function buildStatus()
        U.statusG = U.full(top)
        U.status = U.text(U.statusG, "", 360, 1010, 1200, 20, { a = "c", c = K.SOFT })
    end
    function U.say(str, color)
        U.drop("say")
        U.set(U.status, str or "", color or K.WHITE)
        U.enter(U.statusG, 0, 260, 0, 16, nil, "say")
        U.tween(4200, 500, E.line, function(e) if e > 0 then U.fade(U.statusG, 1 - e) end end, nil, "say")
    end

    -- after every page is built: overlays, buttons, then the single 16 ms timer that runs everything
    function U.finish()
        local most = 0
        for name, p in pairs(U.pages) do
            if name ~= "common" then U.order[#U.order + 1] = p; most = math.max(most, #p.buttons) end
        end
        table.sort(U.order, function(a, b) return a.name < b.name end)
        buildStatus()
        buildSparks()
        buildScenes()
        buildBlades()
        if U.pages.common then takePads(U.pages.common, bars) end
        for _ = 1, most do newPad(pads) end
        U.finished = true
        for _, p in ipairs(U.order) do jobs[#jobs + 1] = p.g; if p.art then jobs[#jobs + 1] = p.art end end
        jobs[#jobs + 1] = F.g
        local last, job
        local event = "br95_kit_" .. id
        root:registerEventHandler(event, function()
            if root.br95Paused then return end
            local ms = os.clock() * 1000
            local dt = last and math.max(0, math.min(100, ms - last)) or 16
            K.frame(last and ms - last or 0, ms)
            last = ms
            runTweens(ms)
            for _, fn in ipairs(U.anims) do pcall(fn, ms / 1000, dt) end
            -- the other pages are made while nothing moves, a few elements per frame
            if (job or jobs[1]) and ms > (U.calmAt or 0) then
                if not job then
                    local g = table.remove(jobs, 1)
                    if g.lazy and not g.el then create(g) end
                    job = { { n = g, i = 1 } }
                end
                if some(job, 8) then job[1] = nil; job = nil end
            end
        end)
        root:addElement(LUI.UITimer.new({ interval = 16, event = event, disposable = false, eventTarget = root }))
    end
    return U, root
end

-- ------------------------------------------------------------------
-- on-screen keyboard of the page being built (1100 x 420 px from x, y). max() = longest text,
-- onChange(value) after each key. Returns { show(on, value, options), value }; options:
-- lower = small letters only, upper = capitals only, extra = label of the last button,
-- onExtra() -> new text, forbid = pattern of keys that do nothing
-- ------------------------------------------------------------------
function K.keyboard(U, x, y, max, onChange)
    local g = U.full(U.building.g)
    local P = { value = "", upper = true, keys = {}, on = false, o = {} }
    U.slant(g, x - 6, y, 1106, 78, K.TILE)
    U.slant(g, x - 6, y + 74, 1090, 4, U.accent)
    local input = U.text(g, "", x + 40, y + 18, 860, 38)
    local count = U.text(g, "", x + 900, y + 30, 160, 16, { a = "r", c = K.GREY })
    local function letter(ch)
        if not ch:match("%a") then return ch end
        if P.o.lower or (not P.o.upper and not P.upper) then return ch:lower() end
        return ch:upper()
    end
    local function paint()
        for _, k in ipairs(P.keys) do U.set(k.label, letter(k.ch)) end
        U.set(count, #P.value .. " / " .. max())
        P.blink = nil
    end
    local function change(value)
        P.value = value
        paint()
        onChange(value)
    end
    local function key(kx, ky, w, label, ch, action)
        local k = { ch = ch }
        k.body = U.slant(g, kx, ky, w, 56, K.TILE2)
        k.label = U.text(g, label, kx + 8, ky + 16, w - 16, (#label > 1) and 17 or 22, { a = "c" })
        k.b = U.button(kx + 6, ky, w - 12, 56, function()
            k.body.tint(K.WHITE); k.body.tint(K.TILE2, 220)
            action(k)
        end, function(over) k.body.tint(over and K.LINE or K.TILE2, 80) end)
        if ch then P.keys[#P.keys + 1] = k end
        P.all = P.all or {}
        P.all[#P.all + 1] = k
        return k
    end
    for row, chars in ipairs({ "1234567890", "QWERTYUIOP", "ASDFGHJKL_", "ZXCVBNM.-" }) do
        for n = 1, #chars do
            key(x - 6 + (n - 1) * 109, y + 94 + (row - 1) * 62, 118, chars:sub(n, n), chars:sub(n, n), function(k)
                if (P.o.forbid and k.ch:match(P.o.forbid)) or #P.value >= max() then return end
                change(P.value .. letter(k.ch))
            end)
        end
    end
    P.case = key(x - 6, y + 342, 200, "abc / ABC", nil, function() P.upper = not P.upper; paint() end)
    key(x + 190, y + 342, 200, "DELETE", nil, function() change(P.value:sub(1, -2)) end)
    key(x + 386, y + 342, 200, "CLEAR", nil, function() change("") end)
    P.extra = key(x + 660, y + 342, 430, "", nil, function() if P.o.onExtra then change(P.o.onExtra()) end end)
    function P.show(on, value, o)
        P.on, P.o = on, o or {}
        U.fade(g, on and 1 or 0)
        for _, k in ipairs(P.all) do k.b.enable(on) end
        local case, extra = on and not P.o.lower and not P.o.upper, on and P.o.extra ~= nil
        P.case.b.enable(case); P.case.body.fade(case and 1 or 0); U.fade(P.case.label, case and 1 or 0)
        P.extra.b.enable(extra); P.extra.body.fade(extra and 1 or 0); U.fade(P.extra.label, extra and 1 or 0)
        U.set(P.extra.label, P.o.extra or "")
        if on then P.value = value or ""; paint() end
    end
    -- the caret blinks
    U.animate(function(t)
        if not P.on then return end
        local blink = math.floor(t * 2) % 2 == 0
        if blink ~= P.blink then P.blink = blink; U.set(input, P.value .. (blink and "_" or "")) end
    end)
    P.show(false)
    return P
end

-- ------------------------------------------------------------------
-- adds a tab to the Warzone lobby. o = { menu, name, build(controller) -> root, hidden() }.
-- Our tabs keep the order of TAB_ORDER whatever the order they come in. True when it is in place.
-- ------------------------------------------------------------------
local function rankedPlaylist() return (K.read("jupiter/IO/br95_mode.txt") or ""):match("^BR95M1|(%d)") == "1" end
K.rankedPlaylist = rankedPlaylist

local TAB_ORDER = { BR95RankedMenu = 1, BR95RankedShopMenu = 2, BR95RankedEventsMenu = 3, BR95WorldRankingMenu = 4, BR95RankedClansMenu = 5 }

function K.addTab(o)
    if type(MenuBuilder) ~= "table" or type(MenuBuilder.registerType) ~= "function" then return false end
    if type(MAINMENUTABS) ~= "table" or type(MAINMENUTABS.TabData) ~= "table" or type(MAINMENUTABS.Layouts) ~= "table" then return false end
    MenuBuilder.registerType(o.menu, function(_, options)
        local controller = type(options) == "table" and options.controllerIndex or 0
        local ok, result = pcall(o.build, controller)
        if ok and result then return result end
        -- the page could not be built: say why instead of an empty tab
        local root = LUI.UIElement.new(); root.id = o.menu
        root:SetAnchorsAndPosition(0.5, 0.5, 0, 1, -960, 960, 0, 1080)
        local msg = LUI.UIText.new()
        msg:SetAnchorsAndPosition(0.5, 0.5, 0, 1, -770, 770, 300, 420)
        pcall(function() msg:setText(o.name .. " ERROR: " .. tostring(result)) end)
        root:addElement(msg)
        return root
    end)
    local data = MAINMENUTABS.TabData
    if not data[o.menu] then
        local sound = type(data.CustomizeMenu) == "table" and data.CustomizeMenu.menuSound or nil
        data[o.menu] = { menuName = o.menu, name = o.name, menuSound = sound,
            isHidden = o.hidden or function() return not rankedPlaylist() end, isDisabled = function() return false end,
            onFocusCallback = function() return true end, menuSpecificCallback = function() end }
    end
    for _, lobby in ipairs({ "WarzonePrivateMatchLobby", "PrivateMatchLobby", "MPSystemLinkLobby" }) do
        local layout = MAINMENUTABS.Layouts[lobby]
        if type(layout) == "table" then
            local present, at, mine = false, nil, TAB_ORDER[o.menu] or 99
            for i, entry in ipairs(layout) do
                local rank = TAB_ORDER[entry]
                if entry == o.menu then present = true
                elseif rank and rank < mine then at = i + 1
                elseif rank and not at then at = i end
            end
            if not present then
                table.insert(layout, at or (#layout + 1), o.menu)
            end
        end
    end
    return true
end

-- installs now, or when a UI root is created if the game is not ready yet
function K.install(state, o)
    local function try()
        if state.installed then return end
        local ok, done = pcall(K.addTab, o)
        if ok and done then state.installed = true elseif not ok then state.error = tostring(done) end
    end
    try()
    if not state.installed and LUI and LUI.UIRoot and type(LUI.UIRoot.init) == "function" then
        local original = LUI.UIRoot.init
        LUI.UIRoot.init = function(root, ...)
            local result = original(root, ...)
            try()
            return result
        end
    end
end

-- installs the tabs that wait in the queue (called by the kit and by each tab file)
function K.installTabs()
    local list = BR95UITabs or {}
    BR95UITabs = {}
    for _, t in ipairs(list) do K.install(t[1], t[2]) end
end
K.installTabs()
