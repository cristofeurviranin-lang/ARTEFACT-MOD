-- BR95 Ranked Shop (Ranked 0.6, new look in 0.7): a RANKED SHOP tab in the Warzone lobby. Spend the
-- Ranked Points (RP, br95_rp.txt) won in ranked matches on:
--   - SHOP: 13 items per rotation (4 camos, 4 weapon blueprints, 4 operator skins and
--     1 FEATURED legendary / ultra item), new items every 8 h (00h, 08h, 16h UTC), and
--     2 ranked bonuses (SR PROTECTION / SR X2, one at a time, used by the next
--     ranked match: applied by br95_ranked_hud_post.lua when the result is seen)
--   - LOTTERY: 300 RP, a random item by rarity odds; an item already owned gives
--     150 RP back
--   - UPGRADE: pick an item, stake RP; chance = stake / item value (max 75 %)
-- Items are given by the LocalProgression case mod (global LocalProgressionRankBridge,
-- by @swatcookie): the shop credits the CP of one case and opens it with a random()
-- steered onto the exact item, checked first with the free bridge.sampleCaseItems
-- (same method as the MP SHOP). Only works in menus.
-- Pages: SHOP (the picked item in big, the 12 items of the rotation), BOOSTS, LOTTERY, UPGRADE.
-- Look, transitions and effects come from br95_ranked_kit_post.lua. On error the tab shows the
-- message, the game keeps working.
if BR95RankedShop then return end
local state = { installed = false }
BR95RankedShop = state

local IO = "jupiter/IO/"
local RP_FILE = IO .. "br95_rp.txt"                     -- BR95P1|rp|END
local ITEMS_FILE = IO .. "br95_rshop_items.txt"         -- BR95RS2|rotation|id,id,..|END
local UPGRADE_FILE = IO .. "br95_rshop_upgrade.txt"     -- BR95RU2|rotation|id,id,id,id|END
local BONUS_FILE = IO .. "br95_shop_bonus.txt"          -- BR95SB1|kind|END (0 none, 1 protection, 2 x2)
local POOL_FILE = "jupiter/LocalProgression/local_case_pool.txt"
local MENU = "BR95RankedShopMenu"
local ROTATION = 8 * 3600                               -- new items every 8 h (3 per day, UTC)

local PRICES = { [0] = 150, [1] = 250, [2] = 400, [3] = 650, [4] = 1000, [5] = 1500 }
local RARITY = { [0] = { "COMMON", 0xB0B0B0 }, [1] = { "UNCOMMON", 0x6BD66B }, [2] = { "RARE", 0x4FA3FF },
    [3] = { "EPIC", 0xB061FF }, [4] = { "LEGENDARY", 0xFFB020 }, [5] = { "ULTRA", 0xFF4060 } }
local CAMO, BLUEPRINT, SKIN = { CAMO = true }, { WEAPON = true }, { OPERATOR_SKIN = true, OPERATOR = true }
local ANY = { CAMO = true, WEAPON = true, OPERATOR_SKIN = true, OPERATOR = true }
local KIND_LABEL = { CAMO = "CAMO", WEAPON = "BLUEPRINT", OPERATOR_SKIN = "SKIN", OPERATOR = "SKIN" }
-- 3 rows of 4 (camos, blueprints, skins), then the featured item (legendary or ultra)
local SLOTS = {
    { label = "CAMO", kinds = CAMO }, { label = "CAMO", kinds = CAMO }, { label = "CAMO", kinds = CAMO }, { label = "CAMO", kinds = CAMO },
    { label = "BLUEPRINT", kinds = BLUEPRINT }, { label = "BLUEPRINT", kinds = BLUEPRINT },
    { label = "BLUEPRINT", kinds = BLUEPRINT }, { label = "BLUEPRINT", kinds = BLUEPRINT },
    { label = "SKIN", kinds = SKIN }, { label = "SKIN", kinds = SKIN }, { label = "SKIN", kinds = SKIN }, { label = "SKIN", kinds = SKIN },
    { label = "FEATURED", kinds = ANY, minQ = 4 },
}
local FEATURED = #SLOTS
local BONUSES = {
    { kind = 1, name = "SR PROTECTION", info = "NEXT RANKED MATCH: NO SR LOST", price = 300, color = 0x4FA3FF },
    { kind = 2, name = "SR X2", info = "NEXT RANKED MATCH: SR WON DOUBLED", price = 500, color = 0xFFB020 },
}
local LOTTERY_PRICE, LOTTERY_REFUND = 300, 150
local LOTTERY_ODDS = { [0] = 40, [1] = 28, [2] = 18, [3] = 9, [4] = 4, [5] = 1 }
local STAKES = { 50, 100, 200, 300, 500 }
local MAX_CHANCE = 75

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

local function readRP()
    local text = readText(RP_FILE)
    return tonumber(text and text:match("^BR95P1|(%d+)|END")) or 0
end

local function writeRP(rp)
    return writeText(RP_FILE, "BR95P1|" .. math.max(0, math.floor(rp)) .. "|END")
end

local function readBonus()
    return tonumber((readText(BONUS_FILE) or ""):match("^BR95SB1|(%d)|END")) or 0
end

local function now()
    local ok, t = pcall(os.time)
    return ok and tonumber(t) or 0
end

local function rotation() return math.floor(now() / ROTATION) end

local function clock(seconds)
    seconds = math.max(0, math.floor(seconds))
    return string.format("%02dH %02dM %02dS", math.floor(seconds / 3600), math.floor(seconds % 3600 / 60), seconds % 60)
end

-- ------------------------------------------------------------------
-- case mod bridge (LocalProgression by @swatcookie)
-- ------------------------------------------------------------------
local Case = {}

function Case.bridge()
    local bridge = rawget(_G, "LocalProgressionRankBridge")
    if type(bridge) ~= "table" or type(bridge.grantLocalCP) ~= "function" or type(bridge.openCase) ~= "function"
        or type(bridge.caseOdds) ~= "function" or type(bridge.sampleCaseItems) ~= "function" then
        return nil
    end
    return bridge
end

function Case.rows(bridge)
    local ok, rows = pcall(bridge.caseOdds)
    if ok and type(rows) == "table" then return rows end
    return {}
end

function Case.owns(bridge, id)
    local store = type(bridge.caseStore) == "table" and bridge.caseStore.store
    return type(store) == "table" and type(store.owned) == "table" and store.owned[id] == true
end

function Case.info(bridge, id)
    for _, row in ipairs(Case.rows(bridge)) do
        if row.item and row.item.id == id then return row.item.kind, tonumber(row.item.quality) or 0 end
    end
    return nil, 0
end

function Case.name(id)
    if type(LOOT) == "table" and type(LOOT.GetItemNameByID) == "function" then
        local ok, name = pcall(LOOT.GetItemNameByID, id)
        if ok and type(name) == "string" and name ~= "" then
            if Engine and type(Engine.Localize) == "function" then
                local good, text = pcall(Engine.Localize, name)
                if good and type(text) == "string" and text ~= "" then name = text end
            end
            return name
        end
    end
    return "ITEM " .. tostring(id)
end

function Case.image(id)
    if not id or type(LOOT) ~= "table" or type(LOOT.GetItemImageByID) ~= "function" then return nil end
    local ok, image = pcall(LOOT.GetItemImageByID, id)
    if ok and type(image) == "string" and image ~= "" then return image end
    return nil
end

-- maker of a random() that makes the case draw land on `id` (1st call = rarity,
-- 2nd = item of that rarity in pool file order), nil when not possible
function Case.exact(bridge, id)
    local chanceOf, qualityOf, share = {}, {}, {}
    for _, row in ipairs(Case.rows(bridge)) do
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

-- free dry run: true when the steered draw really gives `id`
function Case.check(bridge, id)
    local maker = Case.exact(bridge, id)
    if not maker then return nil end
    local ok, sample = pcall(bridge.sampleCaseItems, 1, maker())
    if not ok or type(sample) ~= "table" or not sample[1] or sample[1].id ~= id then return nil end
    return maker
end

-- gives the item (RP are handled by the caller). Returns the drop or nil + message.
function Case.give(bridge, maker)
    local casePrice = tonumber(bridge.casePrice) or 1000
    local good, granted = pcall(bridge.grantLocalCP, casePrice)
    if not good or granted ~= true then return nil, "ONLY WORKS IN THE MENU" end
    local opened, success, drop = pcall(bridge.openCase, maker())
    if not opened or success ~= true or type(drop) ~= "table" then
        return nil, "CP ADDED - OPEN A CASE FROM THE CASES MENU"
    end
    return drop
end

-- items of a rotation, chosen once among items not owned and saved
function Case.pick(file, tag, rot, count, pickFor)
    local text = readText(file) or ""
    local fileRot, list = text:match("^" .. tag .. "|(%d+)|([%d,]*)|END")
    if list and tonumber(fileRot) == rot then
        local ids = {}
        for id in list:gmatch("%d+") do ids[#ids + 1] = tonumber(id) end
        if #ids == count then return ids end
    end
    local bridge = Case.bridge()
    if not bridge then return nil end
    local rows = Case.rows(bridge)
    if #rows == 0 then return nil end
    local ids, used = {}, {}
    for slot = 1, count do
        local candidates = {}
        for _, row in ipairs(rows) do
            local item = row.item
            if item and not used[item.id] and pickFor(slot, item) and not Case.owns(bridge, item.id) then
                candidates[#candidates + 1] = item.id
            end
        end
        table.sort(candidates)
        local id = (#candidates > 0) and candidates[(rot * 7919 + slot * 104729) % #candidates + 1] or 0
        ids[slot] = id
        used[id] = true
    end
    writeText(file, tag .. "|" .. rot .. "|" .. table.concat(ids, ",") .. "|END")
    return ids
end

-- ------------------------------------------------------------------
-- actions (each returns a result table, or nil + message; nothing is paid on failure)
-- ------------------------------------------------------------------
local Act = {}

function Act.buyItem(id)
    local bridge = Case.bridge()
    if not bridge then return nil, "CASE MOD NOT FOUND - OPEN ITS CASES MENU ONCE" end
    if Case.owns(bridge, id) then return nil, "ALREADY OWNED" end
    local _, quality = Case.info(bridge, id)
    local price = PRICES[quality] or 500
    local maker = Case.check(bridge, id)
    if not maker then return nil, "ITEM NOT AVAILABLE (NOTHING PAID)" end
    local rp = readRP()
    if rp < price then return nil, "NOT ENOUGH RP" end
    if not writeRP(rp - price) then return nil, "SAVE ERROR" end
    local drop, err = Case.give(bridge, maker)
    if not drop then
        if err == "ONLY WORKS IN THE MENU" then writeRP(rp) end
        return nil, err
    end
    return { id = id, quality = quality, paid = price }
end

function Act.buyBonus(bonus)
    if readBonus() ~= 0 then return nil, "A BONUS IS ALREADY ACTIVE" end
    local rp = readRP()
    if rp < bonus.price then return nil, "NOT ENOUGH RP" end
    if not writeRP(rp - bonus.price) then return nil, "SAVE ERROR" end
    if not writeText(BONUS_FILE, "BR95SB1|" .. bonus.kind .. "|END") then
        writeRP(rp)
        return nil, "SAVE ERROR"
    end
    return { paid = bonus.price }
end

-- lottery: rarity by LOTTERY_ODDS, then a random item of that rarity
function Act.lottery()
    local bridge = Case.bridge()
    if not bridge then return nil, "CASE MOD NOT FOUND - OPEN ITS CASES MENU ONCE" end
    local rp = readRP()
    if rp < LOTTERY_PRICE then return nil, "NOT ENOUGH RP" end
    local byQuality = {}
    for _, row in ipairs(Case.rows(bridge)) do
        local item = row.item
        if item then
            local q = tonumber(item.quality) or 0
            byQuality[q] = byQuality[q] or {}
            table.insert(byQuality[q], item.id)
        end
    end
    local roll, quality = math.random(1, 100), 0
    for q = 0, 5 do
        roll = roll - LOTTERY_ODDS[q]
        if roll <= 0 then quality = q; break end
    end
    while quality > 0 and not byQuality[quality] do quality = quality - 1 end
    local list = byQuality[quality]
    if not list or #list == 0 then return nil, "NO ITEM AVAILABLE" end
    local id = list[math.random(1, #list)]

    if Case.owns(bridge, id) then
        if not writeRP(rp - LOTTERY_PRICE + LOTTERY_REFUND) then return nil, "SAVE ERROR" end
        return { id = id, quality = quality, duplicate = true, paid = LOTTERY_PRICE - LOTTERY_REFUND }
    end
    local maker = Case.check(bridge, id)
    if not maker then return nil, "DRAW FAILED (NOTHING PAID) - TRY AGAIN" end
    if not writeRP(rp - LOTTERY_PRICE) then return nil, "SAVE ERROR" end
    local drop, err = Case.give(bridge, maker)
    if not drop then
        if err == "ONLY WORKS IN THE MENU" then writeRP(rp) end
        return nil, err
    end
    return { id = id, quality = quality, paid = LOTTERY_PRICE }
end

function Act.chance(stake, quality)
    return math.min(MAX_CHANCE, math.floor(stake * 100 / (PRICES[quality] or 1000)))
end

-- upgrade: the stake is always paid, the item only on a win
function Act.upgrade(id, stake)
    local bridge = Case.bridge()
    if not bridge then return nil, "CASE MOD NOT FOUND - OPEN ITS CASES MENU ONCE" end
    if Case.owns(bridge, id) then return nil, "ALREADY OWNED - PICK ANOTHER ITEM" end
    local _, quality = Case.info(bridge, id)
    local maker = Case.check(bridge, id)
    if not maker then return nil, "ITEM NOT AVAILABLE (NOTHING PAID)" end
    local rp = readRP()
    if rp < stake then return nil, "NOT ENOUGH RP" end
    local chance = Act.chance(stake, quality)
    local roll = math.random(1, 100)
    if not writeRP(rp - stake) then return nil, "SAVE ERROR" end
    if roll > chance then return { id = id, quality = quality, won = false, chance = chance, roll = roll, paid = stake } end
    local drop, err = Case.give(bridge, maker)
    if not drop then
        if err == "ONLY WORKS IN THE MENU" then writeRP(rp) end
        return nil, err
    end
    return { id = id, quality = quality, won = true, chance = chance, roll = roll, paid = stake }
end

-- ------------------------------------------------------------------
-- pages (look and animations: br95_ranked_kit_post.lua)
-- ------------------------------------------------------------------
local function rarityOf(q) return RARITY[q] or RARITY[0] end
local function kindOf(bridge, id) local kind, q = Case.info(bridge, id); return kind, q end

-- a long name in a smaller size: name element, its text
local function fitName(U, el, name, w, size)
    local z = math.max(20, math.min(size, math.floor(w / math.max(1, #name * 0.78))))
    if el.SetFontSize then pcall(el.SetFontSize, el, z) end
    U.set(el, name)
    return z
end

-- unlock scene of an item that was just given
local function unlocked(U, id, top, line)
    local kind, q = kindOf(Case.bridge(), id)
    U.reveal({ top = top, name = Case.name(id), image = Case.image(id), kind = kind, color = rarityOf(q)[2], right = line })
end

-- ---------------- SHOP: the picked item in big, the 12 items under it ----------------
local function pageShop(U)
    local K = BR95UI
    local page = U.newPage("shop")
    U.backdrop(page.g, "menu_keyart_ranked_rewards_layer_00", { zoom = 2.6, left = 0.85, width = 1500, flat = 0.3, floor = 600, dark = 0.96 })
    local S = { sel = FEATURED, cards = {} }
    U.S = S

    -- the picked item
    local art = U.card(1100, 90, 0)
    S.glow = U.pic(art, "ui_generic_glow", 960, 60, 1000, 640, 0.5, K.GOLD)
    S.pic = U.pic(art, nil, 1200, 190, 10, 10)
    local a = U.card(60)
    S.tag = U.slant(a, 58, 192, 270, 34, K.GOLD)
    S.tagText = U.text(a, "", 72, 199, 242, 18, { c = K.INK, a = "c" })
    S.kind = U.text(a, "", 342, 199, 500, 19, { c = K.SOFT })
    S.name = U.text(a, "", 58, 246, 1000, 72)
    S.info = U.text(a, "", 62, 336, 900, 19, { c = K.SOFT })
    S.price = U.text(a, "", 60, 374, 600, 44, { c = K.GOLD })
    S.buy = U.sbutton(U.card(120), 58, 446, 330, 66, "BUY", { c = K.GOLD, t = K.INK, size = 28 }, function()
        if U.busy then return end
        local id = S.ids and S.ids[S.sel] or 0
        if id <= 0 then return end
        local res, err = Act.buyItem(id)
        if not res then U.say(err, K.RED); return end
        unlocked(U, res.id, "ITEM UNLOCKED", rarityOf(res.quality)[1] .. ",  -" .. K.num(res.paid) .. " RP")
        U.refresh()
    end)
    S.back = U.sbutton(U.card(300), 398, 446, 270, 66, "FEATURED ITEM", { size = 20 }, function() S.pick(FEATURED) end)

    -- the rotation
    U.section(U.card(60), "ITEMS OF THE ROTATION", 66, 562)
    local t = U.card(1300, 46)
    S.timer = U.text(t, "", 1330, 562, 530, 19, { c = K.SOFT, a = "r" })
    S.timerBar = U.bar(t, 1400, 590, 460, 6, K.RED)
    for slot = 1, FEATURED - 1 do
        local col, row = (slot - 1) % 6, math.floor((slot - 1) / 6)
        local x, y, w, h = 42 + col * 303 - row * 10, 612 + row * 190, 336, 180
        local s = h * K.SLANT
        local g = U.card(x, 0, 44, K.E.back)
        local c = { x = x, y = y }
        c.body = U.slant(g, x, y, w, h, K.TILE)
        c.back = U.slant(g, x + 0.27 * 60, y, w - 0.27 * 60, h - 60, K.TILE2)
        c.line = U.slant(g, x + 0.27 * 56, y + h - 60, w - s + 1, 4, K.LINE)
        c.pic = U.pic(g, nil, x + 100, y + 8, 10, 10)
        c.name = U.text(g, "", x + 34, y + h - 48, w - s - 34, 15)
        c.kind = U.text(g, SLOTS[slot].label, x + 28, y + h - 25, 150, 13, { c = K.GREY })
        c.price = U.text(g, "", x + 128, y + h - 28, 148, 17, { c = K.GOLD, a = "r" })
        -- white frame of the picked card, light edge under the cursor
        c.top = U.slant(g, x + s - 2, y - 4, w - s + 3, 4, K.WHITE, 0)
        c.bottom = U.slant(g, x - 1, y + h, w - s + 3, 4, K.WHITE, 0)
        U.button(x + 26, y, w - 52, h, function() S.pick(slot) end, function(on)
            c.over = on
            local v = (on or S.sel == slot) and 1 or 0
            c.bottom.fade(v, 90); c.top.fade(S.sel == slot and 1 or 0, 90)
        end)
        S.cards[slot] = c
    end

    -- shows an item in big; `quiet` = same item, only its state may have changed
    function S.pick(slot, quiet)
        S.sel = slot
        local bridge = Case.bridge()
        local id = S.ids and S.ids[slot] or 0
        for k, c in ipairs(S.cards) do
            local on = k == slot
            c.top.fade(on and 1 or 0); c.bottom.fade((on or c.over) and 1 or 0)
        end
        S.back.enable(slot ~= FEATURED)
        S.back.shape.fade(slot ~= FEATURED and 1 or 0); U.fade(S.back.label, slot ~= FEATURED and 1 or 0)
        if id <= 0 or not bridge then
            local text = bridge and ((slot == FEATURED) and "NO FEATURED ITEM" or "SOLD OUT") or "PROGRESSION MOD NOT LOADED"
            S.tag.tint(K.TILE2); U.set(S.tagText, (slot == FEATURED) and "FEATURED" or SLOTS[slot].label, K.SOFT)
            fitName(U, S.name, text, 1000, 72)
            U.set(S.kind, ""); U.set(S.price, "")
            U.set(S.info, bridge and "NEW ITEMS EVERY 8 HOURS" or "THE SHOP NEEDS THE LOCALPROGRESSION MOD BY @SWATCOOKIE")
            U.image(S.pic, nil); U.fade(S.glow, 0)
            S.buy.set("-"); S.buy.paint(K.TILE2, K.DIM)
            S.color = nil
            return
        end
        local kind, q = kindOf(bridge, id)
        local rarity, owned, price = rarityOf(q), Case.owns(bridge, id), PRICES[q] or 500
        S.color = rarity[2]
        S.tag.tint(rarity[2]); U.set(S.tagText, rarity[1], K.INK)
        U.set(S.kind, ((slot == FEATURED) and "FEATURED  " or "") .. (KIND_LABEL[kind] or ""))
        fitName(U, S.name, Case.name(id), 1000, 72)
        U.set(S.info, owned and "IT IS IN YOUR ARMORY" or "GOES STRAIGHT TO YOUR ARMORY")
        U.set(S.price, owned and "" or (K.num(price) .. " RP"))
        local rich = K.readRP() >= price
        S.buy.set(owned and "OWNED" or "BUY")
        S.buy.paint((owned or not rich) and K.TILE2 or K.GOLD, owned and K.GREEN or (rich and K.INK or K.GREY))
        U.tint(S.glow, rarity[2])
        U.image(S.pic, Case.image(id))
        local x, y, w, h = U.itemRect(kind, 1180, 188, 620, 352)
        if quiet then U.move(S.pic, x, y, w, h); U.fade(S.glow, 0.5); return end
        U.drop("pick")
        U.tween(0, 420, K.E.back, function(e)
            local z = 0.86 + 0.14 * e
            U.move(S.pic, x + w * (1 - z) / 2 + 60 * (1 - e), y + h * (1 - z) / 2, w * z, h * z)
            U.fade(S.pic, math.min(1, e * 1.5))
        end, nil, "pick")
        U.tween(0, 420, K.E.out, function(e) U.fade(S.glow, 0.5 * e) end, nil, "pick")
        if U.page == "shop" and U.ready then U.sparks(9, 1490, 380, rarity[2]) end
    end
    U.animate(function(tt)
        if U.page ~= "shop" or not S.color then return end
        U.move(S.glow, 960 - 20 * math.sin(tt), 60 - 14 * math.sin(tt), 1000 + 40 * math.sin(tt), 640 + 28 * math.sin(tt))
    end)
end

local function refreshShop(U, bridge, rot)
    local K, S = BR95UI, U.S
    local ids = Case.pick(ITEMS_FILE, "BR95RS2", rot, #SLOTS, function(slot, item)
        local s = SLOTS[slot]
        return s.kinds[item.kind] and (tonumber(item.quality) or 0) >= (s.minQ or 0)
    end)
    local fresh = S.rot ~= rot
    S.ids, S.rot = ids, rot
    for slot, c in ipairs(S.cards) do
        local id = ids and ids[slot] or 0
        if id > 0 and bridge then
            local kind, q = kindOf(bridge, id)
            local rarity, owned = rarityOf(q), Case.owns(bridge, id)
            local name = Case.name(id)
            U.set(c.name, #name > 27 and (name:sub(1, 26) .. "..") or name, owned and K.GREY or K.WHITE)
            U.set(c.kind, KIND_LABEL[kind] or SLOTS[slot].label)
            U.set(c.price, owned and "OWNED" or (K.num(PRICES[q] or 500) .. " RP"), owned and K.GREEN or K.GOLD)
            c.line.tint(rarity[2])
            local x, y, w, h = U.itemRect(kind, c.x + 70, c.y + 7, 212, 106)
            U.move(c.pic, x, y, w, h)
            U.image(c.pic, Case.image(id), owned and 0.35 or 1)
        else
            U.set(c.name, bridge and "SOLD OUT" or "NOT LOADED", K.DIM); U.set(c.price, "")
            c.line.tint(K.LINE); U.image(c.pic, nil)
        end
    end
    S.pick(fresh and FEATURED or S.sel, not fresh)
end

-- ---------------- BOOSTS: one bonus for the next ranked match ----------------
local function pageBoosts(U)
    local K = BR95UI
    local page = U.newPage("boosts")
    U.backdrop(page.g, "menu_keyart_wz_ranked_how_to_play_layer_00", { left = 0.92, flat = 0.5, floor = 760, dark = 0.9 })
    U.text(U.card(60), "BOOSTS", 60, 190, 900, 52)
    U.text(U.card(60), "ONE AT A TIME, USED BY YOUR NEXT RANKED MATCH", 62, 254, 1100, 19, { c = K.SOFT })
    local cards = {}
    local DETAIL = {
        { "LOSE THE MATCH: YOUR SR DOES NOT MOVE", "THE ENTRY COST COMES BACK TOO", "WIN THE MATCH: THE BOOST IS USED ALL THE SAME" },
        { "WIN THE MATCH: THE SR YOU WON IS DOUBLED", "THE BONUS IS ADDED ON THE RESULT SCREEN", "LOSE THE MATCH: NOTHING MORE IS LOST" },
    }
    for k, bonus in ipairs(BONUSES) do
        local x, y, w, h = 50 + (k - 1) * 900, 310, 920, 420
        local g = U.card(x)
        local c = {}
        U.slant(g, x, y, w, h, K.TILE)
        c.edge = U.stroke(g, x, y, h, 18, bonus.color)
        U.pic(g, "ui_generic_glow", x + 560, y - 40, 420, 420, 0.5, bonus.color)
        U.srIcon(g, x + 680, y + 60, 110)
        U.text(g, (bonus.kind == 1) and "SAFE" or "X2", x + 680, y + 184, 176, 34, { c = bonus.color, a = "c" })
        U.text(g, bonus.name, x + 156, y + 36, 500, 40)
        U.text(g, bonus.info, x + 142, y + 94, 520, 19, { c = bonus.color })
        for n, line in ipairs(DETAIL[k]) do U.text(g, line, x + 142 - n * 10, y + 104 + n * 36, 520, 15, { c = K.SOFT }) end
        U.text(g, K.num(bonus.price) .. " RP", x + 78, y + 326, 260, 40, { c = K.GOLD })
        c.btn = U.sbutton(g, x + 420, y + 316, 330, 64, "BUY", { c = K.GOLD, t = K.INK, size = 26 }, function()
            if U.busy then return end
            local res, err = Act.buyBonus(bonus)
            if not res then U.say(err, K.RED); return end
            U.reveal({ top = "ACTIVE FOR YOUR NEXT RANKED MATCH", name = bonus.name, color = bonus.color, image = K.SR, kind = "SR",
                right = bonus.info .. ",  -" .. bonus.price .. " RP" })
            U.refresh()
        end)
        cards[k] = c
    end
    local b = U.card(60, 0, 30)
    U.slant(b, 50, 762, 1810, 84, K.TILE)
    local mark = U.stroke(b, 50, 762, 84, 14, K.LINE)
    U.text(b, "ACTIVE BONUS", 104, 778, 300, 16, { c = K.GREY })
    local name = U.text(b, "", 98, 802, 900, 26)
    U.text(b, "PROGRESSION MOD BY @SWATCOOKIE", 1240, 798, 580, 14, { c = K.DIM, a = "r" })
    U.refreshBoosts = function()
        local active = readBonus()
        local label, color = "NONE: YOUR NEXT MATCH IS A NORMAL ONE", K.GREY
        for k, c in ipairs(cards) do
            local mine = BONUSES[k].kind == active
            if mine then label, color = BONUSES[k].name .. ": WAITING FOR YOUR NEXT RANKED MATCH", BONUSES[k].color end
            local can = active == 0 and K.readRP() >= BONUSES[k].price
            c.btn.set(mine and "ACTIVE" or "BUY")
            c.btn.paint(mine and K.GREEN or (can and K.GOLD or K.TILE2), (mine or can) and K.INK or K.GREY)
        end
        U.set(name, label, color); mark.tint(active == 0 and K.LINE or color)
    end
end

-- ---------------- LOTTERY: a reel that slows down on the prize ----------------
local function pageLottery(U)
    local K = BR95UI
    local page = U.newPage("lottery")
    U.backdrop(page.g, "menu_keyart_ranked_rewards_layer_00", { zoom = 2.6, left = 0.5, width = 1920, flat = 0.5, floor = 760, dark = 0.8 })
    U.text(U.card(60), "LOTTERY", 60, 190, 900, 52)
    U.text(U.card(60), "ONE SPIN = " .. LOTTERY_PRICE .. " RP.  AN ITEM YOU ALREADY OWN GIVES " .. LOTTERY_REFUND .. " RP BACK", 62, 254, 1300, 19, { c = K.SOFT })
    -- odds: one bar cut by rarity, its legend under it
    local o = U.card(60)
    local x = 60
    for q = 0, 5 do
        local w = 1800 * LOTTERY_ODDS[q] / 100
        U.box(o, x, 304, math.max(3, w - 3), 12, RARITY[q][2], 1)
        x = x + w
        U.stroke(o, 60 + q * 300, 330, 18, 6, RARITY[q][2])
        U.text(o, RARITY[q][1] .. "  " .. LOTTERY_ODDS[q] .. "%", 82 + q * 300, 330, 270, 16, { c = RARITY[q][2] })
    end

    -- what runs on the reel: a sample of the real items
    local pool, bridge = {}, Case.bridge()
    if bridge then
        local rows = Case.rows(bridge)
        for k = 1, #rows, math.max(1, math.floor(#rows / 44)) do
            local item = rows[k].item
            if item and Case.image(item.id) then pool[#pool + 1] = { image = Case.image(item.id), quality = tonumber(item.quality) or 0, kind = item.kind } end
        end
    end
    local RT, RH, W, CW, N = 392, 270, 262, 312, 10
    local band = U.card(0, 0, 0)
    U.box(band, 0, RT - 22, 1920, RH + 44, 0x0D1014, 1)
    local slots = {}
    for k = 1, N do
        slots[k] = { body = U.slant(band, 0, RT, CW, RH, K.TILE2), pic = U.pic(band, nil, 0, 0, 1, 1), bar = U.slant(band, 0, RT + RH - 8, 200, 8, K.LINE) }
    end
    U.fadeX(band, 0, RT - 22, 520, RH + 44, 0x0D1014, 1, 0, 26)
    U.fadeX(band, 1400, RT - 22, 520, RH + 44, 0x0D1014, 0, 1, 26)
    -- the frame in the middle
    local s = RH * K.SLANT
    local fx = 960 - CW / 2
    local marks = { U.slant(band, fx + s - 4, RT - 14, CW - s + 6, 6, K.WHITE), U.slant(band, fx - 3, RT + RH + 8, CW - s + 6, 6, K.WHITE) }
    local L = { o = 0 }
    local function itemAt(j)
        if L.prizeJ and j == L.prizeJ then return L.prize end
        if #pool == 0 then return nil end
        return pool[(j * 7 + 3) % #pool + 1]
    end
    -- card j sits at the middle + j * W - L.o
    local function paint()
        local first = math.floor(L.o / W) - 4
        for j = first, first + N - 1 do
            local c = slots[j % N + 1]
            local cx = 960 + j * W - L.o
            if c.j ~= j then
                c.j = j
                local it = itemAt(j)
                c.it = it
                U.image(c.pic, it and it.image)
                c.bar.color = it and rarityOf(it.quality)[2] or K.LINE
                c.bar.tint(c.bar.color)
            end
            c.body.move(cx - CW / 2, RT, CW, RH)
            c.bar.move(cx - CW / 2, RT + RH - 8, CW - s + 2, 8)
            if c.it then
                local px, py, pw, ph = U.itemRect(c.it.kind, cx - 105, RT + 14, 210, RH - 36)
                U.move(c.pic, px, py, pw, ph)
            end
        end
    end
    paint()
    local r = U.card(60, 0, 30)
    local name = U.text(r, "", 260, 712, 1400, 44, { a = "c" })
    local info = U.text(r, "THE CARD THAT STOPS IN THE MIDDLE IS YOURS", 260, 772, 1400, 20, { a = "c", c = K.SOFT })
    U.lotteryBtn = U.sbutton(r, 755, 830, 410, 78, "SPIN   " .. LOTTERY_PRICE .. " RP", { c = K.RED, size = 30 }, function()
        if L.spin or U.busy then return end
        local res, err = Act.lottery()
        if not res then U.set(info, err, K.RED); return end
        local kind = kindOf(Case.bridge(), res.id)
        L.prize = { image = Case.image(res.id), quality = res.quality, kind = kind }
        L.prizeJ = math.floor(L.o / W) + 36
        L.from, L.spin = L.o, true
        for _, c in ipairs(slots) do c.j = nil end
        U.set(name, ""); U.set(info, "")
        for _, m in ipairs(marks) do m.tint(K.WHITE) end
        U.refreshRP()
        -- 36 cards in 4.6 s, fast then slowing down onto the prize
        U.tween(0, 4600, K.E.quart, function(e)
            L.o = L.from + (L.prizeJ * W - L.from) * e
            if e < 1 then return end
            L.spin = false
            local rarity = rarityOf(res.quality)
            for _, m in ipairs(marks) do m.tint(rarity[2]) end
            U.set(name, Case.name(res.id), rarity[2])
            U.set(info, rarity[1] .. (res.duplicate and (",  ALREADY OWNED: +" .. LOTTERY_REFUND .. " RP BACK") or ",  NEW ITEM"), res.duplicate and K.GOLD or K.WHITE)
            unlocked(U, res.id, res.duplicate and "ALREADY OWNED" or "LOTTERY WIN", rarity[1] .. (res.duplicate and (",  " .. LOTTERY_REFUND .. " RP BACK") or ""))
            U.refresh()
        end, nil, "reel")
    end)
    U.animate(function(_, dt)
        if U.page ~= "lottery" or U.busy then return end
        -- idle: the reel drifts slowly
        if not L.spin then L.o = L.o + dt * 0.05 end
        paint()
    end)
end

-- ---------------- UPGRADE: an item, a stake, a bar with the win zone ----------------
local function pageUpgrade(U)
    local K = BR95UI
    local page = U.newPage("upgrade")
    U.backdrop(page.g, "menu_keyart_ranked_rewards_layer_00", { zoom = 2.6, left = 0.5, width = 1920, flat = 0.5, floor = 860, dark = 0.8 })
    local G = { sel = 1, stake = 3, cards = {}, stakes = {} }
    U.upgrade = G
    U.section(U.card(60), "1.  PICK THE ITEM YOU WANT", 66, 192)
    for k = 1, 4 do
        local q = k + 1
        local x, y, w, h = 44 + (k - 1) * 444, 230, 486, 206
        local s = h * K.SLANT
        local g = U.card(x, 0, 44, K.E.back)
        local c = { id = 0, x = x, y = y }
        c.body = U.slant(g, x, y, w, h, K.TILE)
        U.stroke(g, x, y, h, 14, RARITY[q][2])
        c.pic = U.pic(g, nil, 0, 0, 1, 1)
        U.text(g, RARITY[q][1], x + 78, y + 18, 190, 17, { c = RARITY[q][2] })
        c.name = U.text(g, "", x + 60, y + 104, 200, 18)
        c.kind = U.text(g, "", x + 70, y + 46, 190, 14, { c = K.GREY })
        U.text(g, "VALUE " .. K.num(PRICES[q]) .. " RP", x + 40, y + 164, 230, 17, { c = K.GOLD })
        c.top = U.slant(g, x + s - 2, y - 4, w - s + 3, 4, K.WHITE, 0)
        c.bottom = U.slant(g, x - 1, y + h, w - s + 3, 4, K.WHITE, 0)
        U.button(x + 30, y, w - 60, h, function()
            if G.spin or U.busy then return end
            G.sel = k
            U.refresh()
        end, function(on) c.bottom.fade((on or G.sel == k) and 1 or 0, 90) end)
        G.cards[k] = c
    end

    U.section(U.card(60), "2.  STAKE YOUR RP", 66, 470)
    local sg = U.card(60)
    for k, stake in ipairs(STAKES) do
        G.stakes[k] = U.sbutton(sg, 56 + (k - 1) * 361, 508, 366, 54, stake .. " RP", { size = 22 }, function()
            if G.spin or U.busy then return end
            G.stake = k
            U.refresh()
        end)
    end

    -- the bar: 0..100 % over 1500 px, green zone = chance, the marker stops on the roll
    local b = U.card(60, 0, 30)
    local BL, BW, BT, BH = 210, 1500, 636, 54
    U.slant(b, BL - 14, BT, BW + 28, BH, K.LINE)
    G.zone = U.slant(b, BL - 14, BT, 30, BH, K.GREEN)
    for k = 1, 9 do U.stroke(b, BL + BW * k / 10 - 8, BT + BH - 12, 12, 2, K.DIM) end
    G.marker = U.slant(b, BL, BT - 12, 32, BH + 24, K.WHITE)
    G.chance = U.text(b, "", 460, 712, 1000, 60, { a = "c", c = K.GREEN })
    U.text(b, "CHANCE = STAKE / ITEM VALUE  (MAX " .. MAX_CHANCE .. "%)", 460, 786, 1000, 16, { a = "c", c = K.GREY })
    G.result = U.text(b, "", 260, 924, 1400, 24, { a = "c" })
    local function place(pct, shake)
        local x = BL + BW * math.max(0, math.min(100, pct)) / 100 + (shake or 0)
        G.marker.move(x - 16, BT - 12, 32, BH + 24)
    end
    place(0)
    G.setZone = function(pct) G.zone.move(BL - 14, BT, math.max(30, BW * pct / 100 + 22), BH) end
    U.sbutton(b, 755, 826, 410, 76, "UPGRADE", { c = K.RED, size = 30 }, function()
        if G.spin or U.busy then return end
        local card = G.cards[G.sel]
        if not card or card.id <= 0 then return end
        local res, err = Act.upgrade(card.id, STAKES[G.stake])
        if not res then U.set(G.result, err, K.RED); return end
        -- where the marker stops: inside the zone on a win, outside on a loss
        local land
        if res.won then land = math.max(1, res.chance * (0.1 + 0.8 * math.random()))
        else land = res.chance + (100 - res.chance) * (0.1 + 0.8 * math.random()) end
        G.spin = true
        U.set(G.result, "")
        U.refreshRP()
        -- 3 passes over the bar in 4.2 s, slowing down, ending on `land`
        U.tween(0, 4200, K.E.out, function(e)
            local pos = ((300 + land) * e) % 200
            place(pos <= 100 and pos or 200 - pos)
            if e < 1 then return end
            place(land)
            G.spin = false
            if res.won then
                U.set(G.result, "UPGRADE SUCCESS: " .. Case.name(res.id), K.GREEN)
                unlocked(U, res.id, "UPGRADE SUCCESS", rarityOf(res.quality)[1] .. ",  " .. res.chance .. "% CHANCE")
            else
                U.set(G.result, "MISSED: " .. K.num(res.paid) .. " RP LOST", K.RED)
                U.miss()
                U.tween(0, 520, K.E.out, function(x) place(land, math.sin(x * 40) * 14 * (1 - x)) end, nil, "upg")
                G.zone.tint(K.RED); U.after(700, function() G.zone.tint(K.GREEN, 200) end, "zonecolor")
            end
            U.refresh()
        end, nil, "upg")
    end)
end

local function refreshUpgrade(U, bridge, rot)
    local K, G = BR95UI, U.upgrade
    local ids = Case.pick(UPGRADE_FILE, "BR95RU2", rot, 4, function(slot, item) return tonumber(item.quality) == slot + 1 end)
    for k, c in ipairs(G.cards) do
        local id = bridge and ids and ids[k] or 0
        c.id = id
        c.top.fade(k == G.sel and 1 or 0, 90); c.bottom.fade(k == G.sel and 1 or 0, 90)
        c.body.tint(k == G.sel and K.TILE2 or K.TILE, 90)
        if id > 0 then
            local kind = kindOf(bridge, id)
            local name = Case.name(id)
            U.set(c.name, #name > 16 and (name:sub(1, 15) .. "..") or name, K.WHITE)
            U.set(c.kind, (KIND_LABEL[kind] or "ITEM") .. (Case.owns(bridge, id) and ", OWNED" or ""))
            local x, y, w, h = U.itemRect(kind, c.x + 250, c.y + 14, 186, 178)
            U.move(c.pic, x, y, w, h); U.image(c.pic, Case.image(id))
        else
            U.set(c.name, bridge and "NONE NOW" or "NOT LOADED", K.DIM); U.set(c.kind, "")
            U.image(c.pic, nil)
        end
    end
    for k, b in ipairs(G.stakes) do b.paint(k == G.stake and K.WHITE or K.TILE2, k == G.stake and K.INK or K.SOFT) end
    local chance = Act.chance(STAKES[G.stake], G.sel + 1)
    local from = G.shown or 0
    G.shown = chance
    U.set(G.chance, chance .. "%")
    U.drop("zone")
    U.tween(0, 320, K.E.out, function(e) G.setZone(from + (chance - from) * e) end, nil, "zone")
end

local function build(controller)
    local K = BR95UI
    pcall(math.randomseed, now())
    local U, root = K.new(MENU, controller, K.GOLD)
    pageShop(U); pageBoosts(U); pageLottery(U); pageUpgrade(U)
    local bar = U.nav({ { "shop", "SHOP", 150 }, { "boosts", "BOOSTS", 170 }, { "lottery", "LOTTERY", 180 }, { "upgrade", "UPGRADE", 180 } },
        function(name) if not U.busy and not (U.upgrade.spin) then U.show(name) end end)
    U.wallet(bar)
    U.finish()

    function U.refresh()
        local bridge, rot = Case.bridge(), rotation()
        U.rot = rot
        pcall(refreshShop, U, bridge, rot)
        pcall(refreshUpgrade, U, bridge, rot)
        pcall(U.refreshBoosts)
        U.refreshRP()
    end
    -- rotation timer (every second), new items when it ends, a refresh every 10 s
    local lastSec
    U.animate(function()
        local sec = now()
        if sec == lastSec then return end
        lastSec = sec
        local left = ROTATION - sec % ROTATION
        U.set(U.S.timer, "NEW ITEMS IN " .. clock(left))
        U.S.timerBar(1 - left / ROTATION)
        if not U.busy and not U.upgrade.spin and ((U.rot and rotation() ~= U.rot) or sec % 10 == 0) then pcall(U.refresh) end
    end)
    U.show("shop")
    U.refresh()
    U.ready = true
    return root
end

-- the game does not load the files in the order of their names: the tab waits in a queue for the kit
BR95UITabs = BR95UITabs or {}
BR95UITabs[#BR95UITabs + 1] = { state, { menu = MENU, name = "RANKED SHOP", build = build } }
if BR95UI then BR95UI.installTabs() end
