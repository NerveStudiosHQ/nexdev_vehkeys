Keys = {}

local GetGameTimer = GetGameTimer
local DoesEntityExist = DoesEntityExist
local GetEntityType = GetEntityType
local GetEntityCoords = GetEntityCoords

local RESOURCE_NAME = 'nexdev_vehkeys'
local PERSIST_TABLE = 'nexdev_vehkeys_keys'

local SWEEP_IDLE_MS = 5000
local SWEEP_ACTIVE_MS = 1000

local ABANDON_DISTANCE = 15.0
local ABANDON_SWEEPS = 3

local SESSION_KEY_TTL_SECONDS = 7 * 24 * 3600

local SESSION_PRUNE_EVERY_SWEEPS = 60

local playerKeys = {}
local loaded = {}
local identifiers = {}
local sessionKeys = {}

local plateToEntity = {}
local entityToPlate = {}

local jobVehicles = {}

local temporaries = {}
local temporaryCount = 0

local jobCache = {}
local JOB_CACHE_MS = 10000

Keys.onTemporaryExpired = nil

local function keysCfg()
    return (type(Config) == 'table' and type(Config.Keys) == 'table') and Config.Keys or {}
end

local function normalise(plate)
    if type(Utils) == 'table' and type(Utils.trimPlate) == 'function' then
        local ok, result = pcall(Utils.trimPlate, plate)
        if ok and type(result) == 'string' and result ~= '' then return result end
        if ok then return nil end
    end

    if type(plate) ~= 'string' then return nil end
    local cleaned = plate:gsub('%c', ''):match('^%s*(.-)%s*$')
    if not cleaned or cleaned == '' then return nil end
    return cleaned:upper()
end

Keys.Normalise = normalise

local blacklistSet
local function isBlacklisted(plate)
    if not blacklistSet then
        blacklistSet = {}
        local list = keysCfg().sharedKeysBlacklistPlates
        if type(list) == 'table' then
            for _, entry in pairs(list) do
                local p = normalise(entry)
                if p then blacklistSet[p] = true end
            end
        end
    end
    return blacklistSet[plate] == true
end

local persistReady = false

local function persistEnabled()
    return keysCfg().keysPersistAcrossSessions == true
end

local function databaseAvailable()
    if not persistEnabled() then return false end
    if not (type(Config) == 'table' and type(Config.Database) == 'table' and Config.Database.enabled) then return false end
    if GetResourceState('oxmysql') ~= 'started' then return false end
    if type(MySQL) ~= 'table' then return false end
    return persistReady
end

local PERSISTABLE = { lockpick = true, admin = true, hotwire = false, owned = false, job = false }

local function shouldPersist(record)
    if not record then return false end

    --[[
        Hotwired keys are temporary by default — the sweeper drops them once
        the thief wanders off, so they never reach the database and vanish on a
        restart. With persistHotwireKeys on they are granted permanently
        instead and stored like any other. A timed key still never persists;
        it is meant to expire.
    ]]
    if record.origin == 'hotwire' then
        return keysCfg().persistHotwireKeys == true and record.expiresAt == nil
    end

    if record.temporary then return false end
    return PERSISTABLE[record.origin] == true
end

local function persistInsert(identifier, plate, origin)
    if not identifier then return end

    local bucket = sessionKeys[identifier]
    if not bucket then
        bucket = {}
        sessionKeys[identifier] = bucket
    end

    bucket[plate] = { origin = origin, at = os.time() }

    if not databaseAvailable() then return end

    CreateThread(function()

        local ok, err = pcall(function()
            MySQL.query.await(
                'INSERT INTO `' .. PERSIST_TABLE .. '` (`identifier`, `plate`, `origin`) VALUES (?, ?, ?) ' ..
                'ON DUPLICATE KEY UPDATE `origin` = VALUES(`origin`)',
                { identifier, plate, origin }
            )
        end)
        if not ok then Logs.debug(('key persist insert failed: %s'):format(tostring(err))) end
    end)
end

local function persistDelete(identifier, plate)
    if not identifier then return end

    local bucket = sessionKeys[identifier]
    if bucket then bucket[plate] = nil end

    if not databaseAvailable() then return end

    CreateThread(function()
        local ok, err = pcall(function()
            MySQL.query.await(
                'DELETE FROM `' .. PERSIST_TABLE .. '` WHERE `identifier` = ? AND `plate` = ?',
                { identifier, plate }
            )
        end)
        if not ok then Logs.debug(('key persist delete failed: %s'):format(tostring(err))) end
    end)
end

local function persistLoad(identifier)
    local out = {}
    if not identifier then return out end

    local bucket = sessionKeys[identifier]
    if bucket then
        for plate, record in pairs(bucket) do out[plate] = record.origin or 'admin' end
    end

    if not databaseAvailable() then return out end

    local ok, rows = pcall(function()
        return MySQL.query.await(
            'SELECT `plate`, `origin` FROM `' .. PERSIST_TABLE .. '` WHERE `identifier` = ?',
            { identifier }
        )
    end)

    if not ok or type(rows) ~= 'table' then return out end

    for i = 1, #rows do
        local row = rows[i]
        if type(row) == 'table' then
            local plate = normalise(row.plate)
            if plate then out[plate] = type(row.origin) == 'string' and row.origin or 'admin' end
        end
    end

    return out
end

CreateThread(function()
    if not persistEnabled() then return end
    if not (type(Config) == 'table' and type(Config.Database) == 'table' and Config.Database.enabled) then
        Logs.debug('keysPersistAcrossSessions is on but Config.Database.enabled is false; using in-memory persistence only.')
        return
    end

    for _ = 1, 60 do
        if GetResourceState('oxmysql') == 'started' and type(MySQL) == 'table' then break end
        Wait(500)
    end

    if GetResourceState('oxmysql') ~= 'started' or type(MySQL) ~= 'table' then
        Logs.debug('oxmysql never started; key persistence falls back to memory.')
        return
    end

    local ok, err = pcall(function()
        MySQL.query.await([[
            CREATE TABLE IF NOT EXISTS `]] .. PERSIST_TABLE .. [[` (
                `identifier` VARCHAR(64) NOT NULL,
                `plate` VARCHAR(16) NOT NULL,
                `origin` VARCHAR(16) NOT NULL DEFAULT 'admin',
                `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
                PRIMARY KEY (`identifier`, `plate`)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
        ]])
    end)

    if ok then
        persistReady = true
    else
        Logs.debug(('could not create %s: %s'):format(PERSIST_TABLE, tostring(err)))
    end
end)

local function readPlate(entity)
    local ok, text = pcall(GetVehicleNumberPlateText, entity)
    if ok then return normalise(text) end
    return nil
end

Keys.ReadPlate = readPlate

function Keys.IndexVehicle(entity)
    if type(entity) ~= 'number' or entity == 0 or not DoesEntityExist(entity) then return nil end

    local okType, entType = pcall(GetEntityType, entity)
    if not okType or entType ~= 2 then return nil end

    local plate = readPlate(entity)
    if not plate then return nil end

    local previous = entityToPlate[entity]
    if previous and previous ~= plate then plateToEntity[previous] = nil end

    entityToPlate[entity] = plate
    plateToEntity[plate] = entity
    return plate
end

function Keys.UnindexVehicle(entity)
    local plate = entityToPlate[entity]
    if not plate then return end
    entityToPlate[entity] = nil
    if plateToEntity[plate] == entity then plateToEntity[plate] = nil end
end

function Keys.FindVehicle(plate)
    local entity = plateToEntity[plate]
    if not entity then return nil end

    if not DoesEntityExist(entity) then
        Keys.UnindexVehicle(entity)
        return nil
    end

    if entityToPlate[entity] ~= plate then
        Keys.UnindexVehicle(entity)
        return nil
    end

    return entity
end

function Keys.PlateOf(entity)
    local plate = entityToPlate[entity]
    if plate then return plate end
    return Keys.IndexVehicle(entity)
end

AddEventHandler('entityCreated', function(entity)
    local okType, entType = pcall(GetEntityType, entity)
    if not okType or entType ~= 2 then return end

    SetTimeout(500, function()
        if DoesEntityExist(entity) then Keys.IndexVehicle(entity) end
    end)
end)

AddEventHandler('entityRemoved', function(entity)
    Keys.UnindexVehicle(entity)

    local ok, netId = pcall(NetworkGetNetworkIdFromEntity, entity)
    if ok and type(netId) == 'number' and netId ~= 0 then jobVehicles[netId] = nil end
end)

exports('TagJobVehicle', function(netId, group)
    local id = tonumber(netId)
    if not id or id ~= math.floor(id) or id <= 0 then return false end
    if type(group) ~= 'string' or group == '' or #group > 64 then return false end

    jobVehicles[id] = group:lower()
    return true
end)

exports('UntagJobVehicle', function(netId)
    local id = tonumber(netId)
    if not id then return false end

    jobVehicles[id] = nil
    return true
end)

local function groupsFor(src)
    local cached = jobCache[src]
    local now = GetGameTimer()
    if cached and now - cached.at < JOB_CACHE_MS then return cached.groups end

    local groups = {}
    if type(Bridge) == 'table' and type(Bridge.GetGroups) == 'function' then
        local ok, result = pcall(Bridge.GetGroups, src)
        if ok and type(result) == 'table' then groups = result end
    end

    jobCache[src] = { at = now, groups = groups }
    return groups
end

function Keys.RefreshJob(src)
    jobCache[src] = nil
end

local function jobGroupEntry(name)
    local groups = keysCfg().jobVehicleGroups
    if type(groups) ~= 'table' then return nil end

    local entry = groups[name]
    if entry == nil then entry = groups[name:lower()] end
    if entry == nil then return nil end

    if type(entry) == 'number' then return { minGrade = entry, models = nil } end
    if type(entry) == 'boolean' then return entry and { minGrade = 0, models = nil } or nil end
    if type(entry) == 'table' then
        return {
            minGrade = tonumber(entry.minGrade) or tonumber(entry.grade) or 0,
            models = type(entry.models) == 'table' and entry.models or nil,
        }
    end

    return nil
end

local function declaredGroup(entity)
    local ok, netId = pcall(NetworkGetNetworkIdFromEntity, entity)
    if not ok or type(netId) ~= 'number' or netId == 0 then return nil end

    local group = jobVehicles[netId]
    if not group then return nil end

    local okLive, live = pcall(NetworkGetEntityFromNetworkId, netId)
    if not okLive or live ~= entity then
        jobVehicles[netId] = nil
        return nil
    end

    return group
end

function Keys.MatchesJobVehicle(src, entity)
    if keysCfg().autoKeysForJobVehicles ~= true then return false, nil end
    if type(entity) ~= 'number' or not DoesEntityExist(entity) then return false, nil end

    local groups = groupsFor(src)
    if not next(groups) then return false, nil end

    local declared = declaredGroup(entity)
    local model
    local okModel, value = pcall(GetEntityModel, entity)
    if okModel and type(value) == 'number' then model = value & 0xFFFFFFFF end

    for name, grade in pairs(groups) do
        if type(name) == 'string' then
            local entry = jobGroupEntry(name)
            if entry and (tonumber(grade) or 0) >= entry.minGrade then
                if declared and declared == name:lower() then
                    return true, name
                end
                if entry.models and model and type(Utils) == 'table' and Utils.modelInList then
                    local okList, matched = pcall(Utils.modelInList, entry.models, model)
                    if okList and matched then return true, name end
                end
            end
        end
    end

    return false, nil
end

local function bucket(src)
    local b = playerKeys[src]
    if not b then
        b = {}
        playerKeys[src] = b
    end
    return b
end

local function untrackTemporary(src, plate)
    for i = 1, #temporaries do
        local entry = temporaries[i]
        if entry and not entry.dead and entry.src == src and entry.plate == plate then
            entry.dead = true
            temporaryCount = temporaryCount - 1
            return
        end
    end
end

local function trackTemporary(src, plate, expiresAt)
    untrackTemporary(src, plate)
    temporaries[#temporaries + 1] = { src = src, plate = plate, expiresAt = expiresAt, awayTicks = 0 }
    temporaryCount = temporaryCount + 1
end

local function pushUpdate(src, plate, has)
    TriggerClientEvent('nexdev_vehkeys:cl:keyUpdate', src, plate, has == true)
end

function Keys.List(src)
    local out = {}
    local b = playerKeys[src]
    if not b then return out end

    local now = GetGameTimer()
    for plate, record in pairs(b) do
        if not (record.expiresAt and now >= record.expiresAt) then out[plate] = true end
    end
    return out
end

function Keys.Sync(src)
    if type(src) ~= 'number' or src <= 0 then return end
    TriggerClientEvent('nexdev_vehkeys:cl:syncKeys', src, Keys.List(src))
end

--- True while any connected player holds a live key for this plate.
--- Used to leave owned vehicles out of the initial lock policy.
function Keys.AnyoneHas(plate)
    local key = normalise(plate)
    if not key then return false end

    local now = GetGameTimer()
    for _, held in pairs(playerKeys) do
        local record = held[key]
        if record and not (record.expiresAt and now >= record.expiresAt) then return true end
    end

    return false
end

function Keys.Has(src, plate, entity)
    if type(src) ~= 'number' or src <= 0 then return false end

    local key = normalise(plate)
    if not key then return false end

    local record = playerKeys[src] and playerKeys[src][key]
    if record then
        if record.expiresAt and GetGameTimer() >= record.expiresAt then

            Keys.Revoke(src, key)
        else
            return true
        end
    end

    local veh = entity
    if type(veh) ~= 'number' or not DoesEntityExist(veh) then veh = Keys.FindVehicle(key) end
    if veh then
        local matched = Keys.MatchesJobVehicle(src, veh)
        if matched then return true end
    end

    return false
end

function Keys.Grant(src, plate, opts)
    if type(src) ~= 'number' or src <= 0 then return false, 'invalid_request' end

    local key = normalise(plate)
    if not key then return false, 'invalid_request' end
    if isBlacklisted(key) then return false, 'vehicle_blacklisted' end

    opts = type(opts) == 'table' and opts or {}

    local durationMs = tonumber(opts.durationMs) or 0
    local temporary = opts.temporary == true or durationMs > 0
    local origin = type(opts.origin) == 'string' and opts.origin or 'admin'

    local record = {
        origin = origin,
        temporary = temporary,
        expiresAt = durationMs > 0 and (GetGameTimer() + math.floor(durationMs)) or nil,
        grantedAt = GetGameTimer(),
    }

    local existing = bucket(src)[key]
    bucket(src)[key] = record

    local sweepable = record.expiresAt ~= nil
        or (type(Config) == 'table' and type(Config.Hotwire) == 'table' and Config.Hotwire.killsEngineOnExit == true)

    if temporary and sweepable then
        trackTemporary(src, key, record.expiresAt)
    elseif existing and existing.temporary then

        untrackTemporary(src, key)
    end

    if shouldPersist(record) then
        persistInsert(identifiers[src], key, origin)
    end

    if not opts.silent then pushUpdate(src, key, true) end

    Logs.event('keysGranted', src, { plate = key, origin = origin, temporary = temporary, durationMs = durationMs })
    return true, nil
end

function Keys.Revoke(src, plate, opts)
    if type(src) ~= 'number' then return false end

    local key = normalise(plate)
    if not key then return false end

    local b = playerKeys[src]
    local record = b and b[key]
    if not record then return false end

    b[key] = nil
    untrackTemporary(src, key)

    if shouldPersist(record) then
        persistDelete(identifiers[src], key)
    end

    opts = type(opts) == 'table' and opts or {}
    if not opts.silent then pushUpdate(src, key, false) end

    Logs.event('keysRevoked', src, { plate = key, origin = record.origin })
    return true
end

function Keys.Count(src)
    local n = 0
    for _ in pairs(Keys.List(src)) do n = n + 1 end
    return n
end

function Keys.EnsureLoaded(src, force)
    if type(src) ~= 'number' or src <= 0 then return end
    if loaded[src] and not force then return end

    loaded[src] = true

    local identifier
    if type(Bridge) == 'table' and type(Bridge.GetIdentifier) == 'function' then
        local ok, value = pcall(Bridge.GetIdentifier, src)
        if ok and type(value) == 'string' and value ~= '' then identifier = value end
    end
    identifiers[src] = identifier

    local b = bucket(src)

    if persistEnabled() and identifier then
        local stored = persistLoad(identifier)
        for plate, origin in pairs(stored) do
            if not isBlacklisted(plate) then
                b[plate] = { origin = origin, temporary = false, grantedAt = GetGameTimer() }
            end
        end
    end

    if keysCfg().autoKeysForOwnedVehicles == true and type(Bridge) == 'table' and type(Bridge.GetOwnedPlates) == 'function' then
        local ok, plates = pcall(Bridge.GetOwnedPlates, src)
        if ok and type(plates) == 'table' then
            for i = 1, #plates do
                local plate = normalise(plates[i])
                if plate and not isBlacklisted(plate) then
                    b[plate] = { origin = 'owned', temporary = false, grantedAt = GetGameTimer() }
                end
            end
        end
    end

    if not playerKeys[src] then return end

    Keys.Sync(src)
    Logs.debug(('keys loaded for %d (%d plates)'):format(src, Keys.Count(src)))
end

local function onFrameworkPlayerLoaded(a)
    local src

    if type(a) == 'number' then
        src = a
    elseif type(a) == 'table' then

        local data = a.PlayerData
        src = tonumber(a.source) or (type(data) == 'table' and tonumber(data.source)) or nil
    end

    if not src then return end

    CreateThread(function()

        Wait(1500)
        Keys.EnsureLoaded(src, true)
    end)
end

AddEventHandler('esx:playerLoaded', onFrameworkPlayerLoaded)
AddEventHandler('QBCore:Server:PlayerLoaded', onFrameworkPlayerLoaded)
AddEventHandler('qbx_core:server:playerLoaded', onFrameworkPlayerLoaded)
AddEventHandler('ox:playerLoaded', onFrameworkPlayerLoaded)

local function onJobChanged(a)
    local src = type(a) == 'number' and a or (type(a) == 'table' and tonumber(a.source)) or nil
    if src then Keys.RefreshJob(src) end
end

AddEventHandler('esx:setJob', onJobChanged)
AddEventHandler('QBCore:Server:OnJobUpdate', onJobChanged)
AddEventHandler('qbx_core:server:onSetJob', onJobChanged)
AddEventHandler('ox:setGroup', onJobChanged)
AddEventHandler('ox:setActiveGroup', onJobChanged)

RegisterNetEvent('nexdev_vehkeys:sv:requestSync', function()
    local src = source
    if type(src) ~= 'number' or src <= 0 then return end

    if not Security.consumeRate(src, 'sync') then return end

    CreateThread(function()
        Keys.EnsureLoaded(src)
        Keys.Sync(src)
    end)
end)

function Keys.Cleanup(src)
    playerKeys[src] = nil
    loaded[src] = nil
    identifiers[src] = nil
    jobCache[src] = nil

    for i = 1, #temporaries do
        local entry = temporaries[i]
        if entry and not entry.dead and entry.src == src then
            entry.dead = true
            temporaryCount = temporaryCount - 1
        end
    end
end

AddEventHandler('playerDropped', function()
    Keys.Cleanup(source)
end)

local function pruneSessionKeys()
    local cutoff = os.time() - SESSION_KEY_TTL_SECONDS

    for identifier, entries in pairs(sessionKeys) do
        local any = false

        for plate, record in pairs(entries) do
            if (record.at or 0) < cutoff then
                entries[plate] = nil
            else
                any = true
            end
        end

        if not any then sessionKeys[identifier] = nil end
    end
end

CreateThread(function()
    local sweeps = 0

    while true do
        Wait(temporaryCount > 0 and SWEEP_ACTIVE_MS or SWEEP_IDLE_MS)

        sweeps = sweeps + 1
        if sweeps >= SESSION_PRUNE_EVERY_SWEEPS then
            sweeps = 0
            pruneSessionKeys()
        end

        if temporaryCount > 0 then
            local now = GetGameTimer()
            local killsOnExit = type(Config) == 'table' and type(Config.Hotwire) == 'table'
                and Config.Hotwire.killsEngineOnExit == true

            local expired = {}

            for i = 1, #temporaries do
                local entry = temporaries[i]
                if entry and not entry.dead then
                    local record = playerKeys[entry.src] and playerKeys[entry.src][entry.plate]

                    if not record then

                        entry.dead = true
                        temporaryCount = temporaryCount - 1
                    elseif entry.expiresAt and now >= entry.expiresAt then
                        expired[#expired + 1] = entry
                    elseif not entry.expiresAt and killsOnExit then
                        local vehicle = Keys.FindVehicle(entry.plate)
                        if not vehicle then

                            expired[#expired + 1] = entry
                        else
                            local pedCoords = Security.playerCoords(entry.src)
                            if not pedCoords then
                                expired[#expired + 1] = entry
                            elseif #(pedCoords - GetEntityCoords(vehicle)) > ABANDON_DISTANCE then
                                entry.awayTicks = entry.awayTicks + 1
                                if entry.awayTicks >= ABANDON_SWEEPS then expired[#expired + 1] = entry end
                            else
                                entry.awayTicks = 0
                            end
                        end
                    end
                end
            end

            for i = 1, #expired do
                local entry = expired[i]
                local vehicle = Keys.FindVehicle(entry.plate)
                Keys.Revoke(entry.src, entry.plate)
                if type(Keys.onTemporaryExpired) == 'function' then
                    pcall(Keys.onTemporaryExpired, entry.src, entry.plate, vehicle)
                end
            end

            if #temporaries > 32 or #expired > 0 then
                local compacted = {}
                for i = 1, #temporaries do
                    local entry = temporaries[i]
                    if entry and not entry.dead then compacted[#compacted + 1] = entry end
                end
                temporaries = compacted
                temporaryCount = #compacted
            end
        end
    end
end)

AddEventHandler('onResourceStart', function(resource)
    if resource ~= RESOURCE_NAME then return end

    CreateThread(function()

        Wait(2000)

        local players = GetPlayers()
        for i = 1, #players do
            local src = tonumber(players[i])
            if src then
                Keys.EnsureLoaded(src, true)

                Wait(100)
            end
        end
    end)
end)

return Keys
