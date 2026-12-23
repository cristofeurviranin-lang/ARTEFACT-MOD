-- BR95 Ranked playlist: adds "RESURGENCE RANKED WARZONE" to Lumen's list of private
-- match modes, in the tab of the map of the moment (right after its Resurgence quads). It
-- is a copy of that quads preset (same Lumen preset id: same map, mode and squads); picking it writes jupiter/IO/br95_mode.txt = BR95M1|1|...|END so that
-- br95_ranked.gscc counts the match, every other preset writes 0 (normal match, no SR).
-- A Lumen preset record keys its fields by hash: the name is the field ...c4bcadba8e631b86.
-- Wrapped in pcall: if anything is missing Lumen's list stays as it was.
if BR95RankedPlaylist then return end
local state = {}
BR95RankedPlaylist = state

local RANKED_NAME = "RESURGENCE RANKED WARZONE"
local SOURCE_NAME = "rebirth_resurgence_quads"   -- used when the map of the moment is missing
-- map rotation (0.7): one map per period, same calendar for every player; also read by
-- br95_wzplay_post.lua (RANKED PLAY card) and the RANKED menu
local ROTATION = {
    { key = "rebirth",  id = 4,  name = "REBIRTH ISLAND", art = "menu_keyart_wz_big_map_resurgence_layer00" },
    { key = "vondel",   id = 15, name = "VONDEL",         art = "menu_keyart_br_vondel_layer_00" },
    { key = "fortunes", id = 11, name = "FORTUNE'S KEEP", art = "menu_keyart_mini_royale_vondel_layer_00" },
}
local ROTATION_FROM, ROTATION_EVERY = 1797940800, 604800   -- 22/12/2026 13:00 France, 7 days
-- the map of a time, when it ends, the map after it
function state.mapAt(now)
    local k = math.max(0, math.floor((now - ROTATION_FROM) / ROTATION_EVERY))
    return ROTATION[k % #ROTATION + 1], ROTATION_FROM + (k + 1) * ROTATION_EVERY, ROTATION[(k + 1) % #ROTATION + 1]
end
-- Halloween event: from 31/10/2026 to 05/11/2026 (00:00 France) ranked is played
-- on Hellspawn (Rebirth's Halloween map); Rebirth again after, or if Hellspawn is missing
local EVENT_NAME = "hellspawn_resurgence_quads"
local EVENT_START, EVENT_END = 1793401200, 1793833200
local function eventOn()
    local now = os.time()
    return now >= EVENT_START and now < EVENT_END
end
local NAME_KEY = "c4bcadba8e631b86"
local ID_KEY = "8b72e07b55c3ac0"        -- preset id field of a Lumen preset record
local LAUNCH_KEY = "c730e9e88337bfc4"   -- CLUA function that starts a preset
local MODE_FILE = "jupiter/IO/br95_mode.txt"

local function writeFile(path, text)
    pcall(function()
        local f = io.open(path, "w")
        if f then f:write(text); f:close() end
    end)
end

local function nameKey(record)
    if type(record) ~= "table" then return nil end
    for key in pairs(record) do
        if tostring(key):find(NAME_KEY, 1, true) then return key end
    end
end

local function nameOf(record)
    local key = nameKey(record)
    return key and record[key]
end

local function upvalue(fn, wanted)
    if type(fn) ~= "function" or not debug or not debug.getupvalue then return nil end
    for i = 1, 40 do
        local name, value = debug.getupvalue(fn, i)
        if not name then return nil end
        if name == wanted then return value, i end
    end
end

-- the ranked copy goes right after the Rebirth Resurgence quads preset
local addRanked
addRanked = function(list)
    if type(list) ~= "table" then return false end
    local sourceIndex, eventIndex, mapIndex
    local mapName = state.mapAt(os.time()).key .. "_resurgence_quads"
    for i, record in ipairs(list) do
        local name = nameOf(record)
        if name == RANKED_NAME then
            if state.copyOf == mapName or eventOn() then return true end
            -- the map changed while the game was running: the old copy goes
            table.remove(list, i)
            return addRanked(list)
        end
        if name == SOURCE_NAME then sourceIndex = i end
        if name == EVENT_NAME then eventIndex = i end
        if name == mapName then mapIndex = i end
    end
    if eventIndex and eventOn() then sourceIndex = eventIndex elseif mapIndex then sourceIndex = mapIndex end
    if not sourceIndex then return false end
    local copy = {}
    local idKey, idValue
    for key, value in pairs(list[sourceIndex]) do
        if tostring(key):find(ID_KEY, 1, true) then idKey, idValue = key, value else copy[key] = value end
    end
    copy[nameKey(copy)] = RANKED_NAME
    -- the preset id is read through a metatable: the time of the read tells the
    -- launch hook below that the ranked copy is the one being started
    if idKey then
        setmetatable(copy, { __index = function(_, key)
            if key == idKey then state.rankedReadAt = os.clock(); return idValue end
        end })
    end
    table.insert(list, sourceIndex + 1, copy)
    state.copyOf = mapName
    return true
end

-- Lumen starts a preset with a CLUA function (key ...c730e9e88337bfc4) given the
-- preset id; the ranked copy has the same id, so it is told apart by the read just
-- before (same click)
local function hookLaunch()
    if state.launchHooked then return end
    local clua = rawget(_G, "CLUA")
    if type(clua) ~= "table" then return end
    for key, fn in pairs(clua) do
        if type(fn) == "function" and tostring(key):find(LAUNCH_KEY, 1, true) then
            clua[key] = function(id, ...)
                local delta = state.rankedReadAt and (os.clock() - state.rankedReadAt)
                local ranked = delta ~= nil and delta < 0.25
                state.rankedReadAt = nil
                writeFile(MODE_FILE, "BR95M1|" .. (ranked and "1" or "0") .. "|" .. (ranked and RANKED_NAME or ("preset " .. tostring(id))) .. "|END")
                return fn(id, ...)
            end
            state.launchHooked = true
            return
        end
    end
end

-- Lumen fills AvailablePresets in BuildAvailablePresets: add the copy after each build
local function hookBuild()
    if state.hooked then return end
    local menu = rawget(_G, "PresetModesMenu")
    local build, index = upvalue(menu, "BuildAvailablePresets")
    if type(build) ~= "function" then return end
    local wrapped = function(...)
        local results = { build(...) }
        pcall(addRanked, upvalue(build, "AvailablePresets"))
        state.list = upvalue(build, "AvailablePresets") or state.list
        return unpack(results)
    end
    debug.setupvalue(menu, index, wrapped)
    -- the other functions of the preset screen may hold it too
    for _, other in ipairs({ "GeneratePresetTabs", "SetupPresetMenu" }) do
        local fn = upvalue(menu, other)
        local _, i = upvalue(fn, "BuildAvailablePresets")
        if i then debug.setupvalue(fn, i, wrapped) end
    end
    state.hooked = true
    state.list = upvalue(build, "AvailablePresets")
    pcall(addRanked, state.list)
end

-- finds the preset record a button was built for, in its options
local function recordIn(value, depth)
    if type(value) ~= "table" or depth > 2 then return nil end
    if nameOf(value) then return value end
    for _, x in pairs(value) do
        local found = recordIn(x, depth + 1)
        if found then return found end
    end
end

if type(MenuBuilder) == "table" and type(MenuBuilder.BuildRegisteredType) == "function" then
    local original = MenuBuilder.BuildRegisteredType
    MenuBuilder.BuildRegisteredType = function(name, options, ...)
        local key = tostring(name)
        if key == "PresetModesMenu" then pcall(hookBuild); pcall(addRanked, state.list); pcall(hookLaunch) end
        local result = original(name, options, ...)
        if key == "PresetModeButton" and result then
            local record = recordIn(options, 0)
            local presetName = record and nameOf(record)
            if presetName then
                pcall(function()
                    result:addEventHandler("button_action", function()
                        local ranked = presetName == RANKED_NAME
                        writeFile(MODE_FILE, "BR95M1|" .. (ranked and "1" or "0") .. "|" .. presetName .. "|END")
                    end)
                end)
            end
        end
        return result
    end
end

if LUI and LUI.UIRoot and type(LUI.UIRoot.init) == "function" then
    local originalInit = LUI.UIRoot.init
    LUI.UIRoot.init = function(root, ...)
        local result = originalInit(root, ...)
        pcall(hookBuild)
        return result
    end
end
pcall(hookBuild)
