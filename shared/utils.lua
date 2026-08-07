Utils = {}

local mathFloor = math.floor
local mathMin = math.min
local mathMax = math.max
local mathRandom = math.random
local tointeger = math.tointeger
local tonumber = tonumber
local type = type
local pairs = pairs
local next = next
local setmetatable = setmetatable
local getmetatable = getmetatable

local MASK32 = 0xFFFFFFFF

function Utils.round(value, decimals)
    value = tonumber(value)
    if not value then return 0 end

    local places = tointeger(decimals) or 0
    local mult = 10 ^ places

    if value >= 0 then
        return mathFloor(value * mult + 0.5) / mult
    end

    return -mathFloor(-value * mult + 0.5) / mult
end

function Utils.clamp(value, minValue, maxValue)
    value = tonumber(value) or 0
    minValue = tonumber(minValue) or value
    maxValue = tonumber(maxValue) or value

    if minValue > maxValue then
        minValue, maxValue = maxValue, minValue
    end

    return mathMin(mathMax(value, minValue), maxValue)
end

local PLATE_MAX_LENGTH = 12

function Utils.trimPlate(plate)
    if type(plate) ~= 'string' then return nil end

    if #plate > 64 then return nil end

    local cleaned = plate:gsub('%c', '')
    local trimmed = cleaned:match('^%s*(.-)%s*$')

    if not trimmed or trimmed == '' then return nil end

    trimmed = trimmed:upper()

    if #trimmed > PLATE_MAX_LENGTH then return nil end

    if trimmed:find('[^%u%d %-]') then return nil end

    return trimmed
end

function Utils.tableContains(tbl, value)
    if type(tbl) ~= 'table' then return false end

    for key, entry in pairs(tbl) do
        if entry == value then return true, key end
    end

    return false
end

function Utils.tableCount(tbl)
    if type(tbl) ~= 'table' then return 0 end

    local count = 0
    for _ in pairs(tbl) do count = count + 1 end

    return count
end

function Utils.deepCopy(value, seen)
    if type(value) ~= 'table' then return value end

    seen = seen or {}
    if seen[value] then return seen[value] end

    local copy = {}
    seen[value] = copy

    for key, entry in pairs(value) do
        copy[Utils.deepCopy(key, seen)] = Utils.deepCopy(entry, seen)
    end

    local meta = getmetatable(value)
    if meta then setmetatable(copy, meta) end

    return copy
end

local VEHICLE_CLASS_NAMES = {
    [0]  = 'Compacts',
    [1]  = 'Sedans',
    [2]  = 'SUVs',
    [3]  = 'Coupes',
    [4]  = 'Muscle',
    [5]  = 'Sports Classics',
    [6]  = 'Sports',
    [7]  = 'Super',
    [8]  = 'Motorcycles',
    [9]  = 'Off-road',
    [10] = 'Industrial',
    [11] = 'Utility',
    [12] = 'Vans',
    [13] = 'Cycles',
    [14] = 'Boats',
    [15] = 'Helicopters',
    [16] = 'Planes',
    [17] = 'Service',
    [18] = 'Emergency',
    [19] = 'Military',
    [20] = 'Commercial',
    [21] = 'Trains',
    [22] = 'Open Wheel',
}

Utils.UNLOCKED_LOCK_STATES = { [0] = true, [1] = true }

function Utils.isLockedState(status)
    local index = tointeger(status)
    if not index then return false end

    return not Utils.UNLOCKED_LOCK_STATES[index]
end

function Utils.doorDistance(vehicle, fromCoords)
    if not vehicle or vehicle == 0 or not fromCoords then return math.huge end
    if type(GetEntityCoords) ~= 'function' then return math.huge end

    local reference

    if type(GetEntityBoneIndexByName) == 'function' and type(GetWorldPositionOfEntityBone) == 'function' then
        local ok, bone = pcall(GetEntityBoneIndexByName, vehicle, 'door_dside_f')
        if ok and bone and bone ~= -1 then
            local okBone, coords = pcall(GetWorldPositionOfEntityBone, vehicle, bone)
            if okBone and coords then reference = coords end
        end
    end

    if not reference then
        local ok, coords = pcall(GetEntityCoords, vehicle)
        if not ok or not coords then return math.huge end
        reference = coords
    end

    return #(fromCoords - reference)
end

function Utils.getVehicleClassName(class)
    local index = tointeger(class)
    if not index then return 'Unknown' end

    return VEHICLE_CLASS_NAMES[index] or 'Unknown'
end

local modelHashCache = {}

function Utils.modelHash(name)
    if type(name) ~= 'string' or name == '' then return nil end

    local key = name:lower()
    local cached = modelHashCache[key]
    if cached ~= nil then
        return cached or nil
    end

    local hasher = joaat or GetHashKey
    if not hasher then
        modelHashCache[key] = false
        return nil
    end

    local hash = tointeger(hasher(key))
    hash = hash and (hash & MASK32) or false
    modelHashCache[key] = hash

    return hash or nil
end

function Utils.modelInList(list, model)
    if type(list) ~= 'table' or model == nil then return false end

    local wantedName, wantedHash

    if type(model) == 'string' then
        wantedName = model:lower()
        wantedHash = Utils.modelHash(wantedName)
    else
        local asInt = tointeger(model)
        if not asInt then return false end
        wantedHash = asInt & MASK32
    end

    for _, entry in pairs(list) do
        if type(entry) == 'string' then
            local entryName = entry:lower()
            if wantedName and entryName == wantedName then return true end
            if wantedHash and Utils.modelHash(entryName) == wantedHash then return true end
        end
    end

    return false
end

function Utils.resolvePreset(cfgSection, vehicleClass, model)
    if type(cfgSection) ~= 'table' then return nil end

    local presets = cfgSection.presets
    if type(presets) ~= 'table' then return nil end

    local name

    if model ~= nil and type(cfgSection.difficultyByModel) == 'table' then
        for modelName, presetName in pairs(cfgSection.difficultyByModel) do
            if type(modelName) == 'string' and Utils.modelInList({ modelName }, model) then
                name = presetName
                break
            end
        end
    end

    if type(name) ~= 'string' and type(cfgSection.difficultyByClass) == 'table' then
        local index = tointeger(vehicleClass)
        if index then
            name = cfgSection.difficultyByClass[index]
        end
    end

    if type(name) ~= 'string' or type(presets[name]) ~= 'table' then
        local fallback = cfgSection.defaultPreset

        if type(fallback) == 'string' and type(presets[fallback]) == 'table' then
            name = fallback
        elseif type(presets.medium) == 'table' then
            name = 'medium'
        else
            name = next(presets)
        end
    end

    local preset = name and presets[name]
    if type(preset) ~= 'table' then return nil end

    local copy = Utils.deepCopy(preset)
    copy.presetName = name

    return copy, name
end

function Utils.applyDifficultyBonus(kind, preset, bonus)
    if type(preset) ~= 'table' then return preset end

    local amount = tonumber(bonus) or 0
    if amount <= 0 then return preset end

    if kind == 'lockpick' then
        preset.sweetSpotDeg = Utils.clamp((preset.sweetSpotDeg or 18) + amount * 2.0, 6.0, 26.0)
        preset.rotationSpeed = Utils.clamp((preset.rotationSpeed or 1.0) - amount * 0.10, 0.6, 2.2)
        preset.timeLimitMs = mathFloor(Utils.clamp((preset.timeLimitMs or 25000) + amount * 1500, 8000, 60000))
        preset.mistakesAllowed = mathFloor(Utils.clamp((preset.mistakesAllowed or 3) + mathFloor(amount / 2), 0, 10))
    elseif kind == 'hotwire' then
        preset.flowSpeed = Utils.clamp((preset.flowSpeed or 1.0) - amount * 0.08, 0.5, 2.5)
        preset.timeLimitMs = mathFloor(Utils.clamp((preset.timeLimitMs or 26000) + amount * 1500, 8000, 60000))
        preset.mistakesAllowed = mathFloor(Utils.clamp((preset.mistakesAllowed or 3) + mathFloor(amount / 2), 0, 10))
        preset.decoys = mathFloor(Utils.clamp((preset.decoys or 2) - mathFloor(amount / 2), 0, 8))
    end

    return preset
end

function Utils.itemOrder(cfgSection)
    if type(cfgSection) ~= 'table' or type(cfgSection.items) ~= 'table' then return {} end

    local ordered = {}
    for _, item in pairs(cfgSection.items) do
        if type(item) == 'table' and type(item.name) == 'string' then
            ordered[#ordered + 1] = item
        end
    end

    local mode = cfgSection.itemSelection

    if mode == 'best' or mode == 'worst' then
        local descending = mode == 'best'
        table.sort(ordered, function(a, b)
            local qa, qb = tonumber(a.quality) or 0, tonumber(b.quality) or 0
            if qa == qb then return a.name < b.name end
            if descending then return qa > qb end
            return qa < qb
        end)
    end

    return ordered
end

function Utils.mulberry32(seed)
    local state = tointeger(seed)

    if not state then
        local asNumber = tonumber(seed)
        state = asNumber and mathFloor(asNumber) or 0
    end

    state = state & MASK32

    return function()
        state = (state + 0x6D2B79F5) & MASK32

        local t = ((state ~ (state >> 15)) * (1 | state)) & MASK32
        t = ((t + (((t ~ (t >> 7)) * (61 | t)) & MASK32)) & MASK32) ~ t

        return ((t ~ (t >> 14)) & MASK32) / 4294967296.0
    end
end

local seedCounter = 0

function Utils.newSeed()
    seedCounter = (seedCounter + 1) & 0xFFFF

    local base = mathRandom(0, 0x7FFFFFFF)
    local mixed = (base ~ ((seedCounter * 0x9E3779B1) & MASK32)) & 0x7FFFFFFF

    return mixed
end

function Utils.randomInt(rng, minValue, maxValue)
    if type(rng) ~= 'function' then return minValue end

    local lo = tointeger(minValue) or 0
    local hi = tointeger(maxValue) or lo
    if lo > hi then lo, hi = hi, lo end

    return lo + mathFloor(rng() * (hi - lo + 1))
end

function Utils.shuffle(list, rng)
    if type(list) ~= 'table' or type(rng) ~= 'function' then return list end

    for i = #list, 2, -1 do
        local j = 1 + mathFloor(rng() * i)
        list[i], list[j] = list[j], list[i]
    end

    return list
end

function Utils.debug(...)
    if not Config or not Config.Debug then return end

    if lib and lib.print and lib.print.debug then
        lib.print.debug(...)
    else
        print('[nexdev_vehkeys]', ...)
    end
end
