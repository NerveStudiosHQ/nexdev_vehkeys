local Bridge = Bridge

local GetResourceState = GetResourceState
local GetPlayerNameNative = GetPlayerName

local RUNNING = { started = true, starting = true }

local function resourceRunning(name)
    local ok, state = pcall(GetResourceState, name)
    return ok and RUNNING[state] or false
end

local core

local function getCore()
    if core then return core end

    local name = Bridge.Name

    if name == 'esx' then
        if not resourceRunning('es_extended') then return nil end

        local ok, obj = pcall(function() return exports['es_extended']:getSharedObject() end)
        if ok and type(obj) == 'table' then
            core = obj
            return core
        end

        local legacy
        pcall(function()
            TriggerEvent('esx:getSharedObject', function(obj2) legacy = obj2 end)
        end)

        if type(legacy) == 'table' then core = legacy end
    elseif name == 'qb' then
        if not resourceRunning('qb-core') then return nil end

        local ok, obj = pcall(function() return exports['qb-core']:GetCoreObject() end)
        if ok and type(obj) == 'table' then core = obj end
    elseif name == 'ox' then
        if not resourceRunning('ox_core') then return nil end

        local ok, obj = pcall(require, '@ox_core.lib.init')
        if ok and type(obj) == 'table' then core = obj end
    end

    return core
end

function Bridge.GetPlayerObject(src)
    if type(src) ~= 'number' or src <= 0 then return nil end

    local name = Bridge.Name

    if name == 'esx' then
        local c = getCore()
        if not c or type(c.GetPlayerFromId) ~= 'function' then return nil end

        local ok, player = pcall(c.GetPlayerFromId, src)
        return ok and type(player) == 'table' and player or nil
    elseif name == 'qb' then
        local c = getCore()
        if not c or not c.Functions or type(c.Functions.GetPlayer) ~= 'function' then return nil end

        local ok, player = pcall(c.Functions.GetPlayer, src)
        return ok and type(player) == 'table' and player or nil
    elseif name == 'qbx' then
        if not resourceRunning('qbx_core') then return nil end

        local ok, player = pcall(function() return exports.qbx_core:GetPlayer(src) end)
        return ok and type(player) == 'table' and player or nil
    elseif name == 'ox' then
        local c = getCore()
        if not c or type(c.GetPlayer) ~= 'function' then return nil end

        local ok, player = pcall(c.GetPlayer, src)
        return ok and type(player) == 'table' and player or nil
    end

    return nil
end

local getPlayerObject = Bridge.GetPlayerObject

local function getQbData(src)
    local player = getPlayerObject(src)
    if not player then return nil end

    local data = player.PlayerData
    return type(data) == 'table' and data or nil
end

local function licenseOf(src)
    local ok, ident = pcall(GetPlayerIdentifierByType, src, 'license')
    if ok and type(ident) == 'string' and ident ~= '' then return ident end

    local okCount, count = pcall(GetNumPlayerIdentifiers, src)
    if not okCount or type(count) ~= 'number' then return nil end

    for i = 0, count - 1 do
        local okId, id = pcall(GetPlayerIdentifier, src, i)
        if okId and type(id) == 'string' and id:sub(1, 8) == 'license:' then return id end
    end

    return nil
end

function Bridge.GetIdentifier(src)
    if type(src) ~= 'number' or src <= 0 then return nil end

    local name = Bridge.Name

    if name == 'ox' then
        local player = getPlayerObject(src)
        if not player or player.charId == nil then return nil end

        return tostring(player.charId)
    elseif name == 'qb' or name == 'qbx' then
        local data = getQbData(src)
        if not data or type(data.citizenid) ~= 'string' then return nil end

        return data.citizenid
    elseif name == 'esx' then
        local player = getPlayerObject(src)
        if not player or type(player.identifier) ~= 'string' then return nil end

        return player.identifier
    end

    return licenseOf(src)
end

local function nativeName(src)
    local ok, name = pcall(GetPlayerNameNative, src)
    if ok and type(name) == 'string' and name ~= '' then return name end

    return 'Unknown'
end

function Bridge.GetPlayerName(src)
    if type(src) ~= 'number' or src <= 0 then return 'Unknown' end

    local name = Bridge.Name

    if name == 'qb' or name == 'qbx' then
        local data = getQbData(src)
        local info = data and data.charinfo

        if type(info) == 'table' and info.firstname then
            return ('%s %s'):format(info.firstname, info.lastname or '')
        end
    elseif name == 'esx' then
        local player = getPlayerObject(src)

        if player and type(player.getName) == 'function' then
            local ok, value = pcall(player.getName)
            if ok and type(value) == 'string' and value ~= '' then return value end
        end
    elseif name == 'ox' then
        local player = getPlayerObject(src)

        if player then
            local first = player.firstName
            local last = player.lastName

            if first == nil and type(player.get) == 'function' then

                local okF, f = pcall(player.get, player, 'firstName')
                local okL, l = pcall(player.get, player, 'lastName')
                if okF then first = f end
                if okL then last = l end
            end

            if type(first) == 'string' and first ~= '' then
                return ('%s %s'):format(first, type(last) == 'string' and last or '')
            end
        end
    end

    return nativeName(src)
end

local function normaliseQbJob(job)
    if type(job) ~= 'table' then return nil end

    local grade = job.grade
    local level, gradeName

    if type(grade) == 'table' then
        level = tonumber(grade.level) or 0
        gradeName = grade.name or grade.label
    else
        level = tonumber(grade) or 0
        gradeName = job.grade_name or job.grade_label
    end

    return {
        name = job.name or 'unemployed',
        grade = level,
        gradeName = gradeName or tostring(level),
        onDuty = job.onduty == true or job.onDuty == true,
    }
end

local function normaliseEsxJob(job)
    if type(job) ~= 'table' then return nil end

    return {
        name = job.name or 'unemployed',
        grade = tonumber(job.grade) or 0,
        gradeName = job.grade_name or job.grade_label or tostring(job.grade or 0),

        onDuty = job.onDuty ~= false,
    }
end

function Bridge.GetGroups(src)
    if type(src) ~= 'number' or src <= 0 then return {} end

    if Bridge.Name == 'ox' then
        local player = getPlayerObject(src)

        if player and type(player.getGroups) == 'function' then

            local ok, groups = pcall(player.getGroups, player)
            if ok and type(groups) == 'table' then return groups end
        end

        local okState, state = pcall(function() return Player(src).state.groups end)
        if okState and type(state) == 'table' then return state end

        return {}
    end

    local job = Bridge.GetJob(src)
    if not job or not job.name then return {} end

    return { [job.name] = job.grade or 0 }
end

function Bridge.GetJob(src)
    if type(src) ~= 'number' or src <= 0 then return nil end

    local name = Bridge.Name

    if name == 'standalone' then return nil end

    if name == 'qb' or name == 'qbx' then
        local data = getQbData(src)
        return data and normaliseQbJob(data.job) or nil
    elseif name == 'esx' then
        local player = getPlayerObject(src)
        return player and normaliseEsxJob(player.job) or nil
    elseif name == 'ox' then

        local player = getPlayerObject(src)
        if not player then return nil end

        local activeName

        if type(player.get) == 'function' then

            local ok, value = pcall(player.get, player, 'activeGroup')
            if ok and type(value) == 'string' and value ~= '' then activeName = value end
        end

        if not activeName then
            local okState, value = pcall(function() return Player(src).state.activeGroup end)
            if okState and type(value) == 'string' and value ~= '' then activeName = value end
        end

        if not activeName then return nil end

        local grade = tonumber(Bridge.GetGroups(src)[activeName]) or 0

        return {
            name = activeName,
            grade = grade,
            gradeName = tostring(grade),
            onDuty = true,
        }
    end

    return nil
end

local function inventoryReady()
    local inv = Bridge.Inventory

    return type(inv) == 'table'
        and type(inv.HasItem) == 'function'
        and type(inv.RemoveItem) == 'function'
end

local function inventory()
    if not inventoryReady() then return nil end

    return Bridge.Inventory
end

CreateThread(function()

    Wait(5000)

    while not inventoryReady() do
        Bridge.logf('error',
            'FATAL CONFIGURATION ERROR: bridge/inventory.lua is not loaded on the server. ' ..
            'Every item check fails closed, so lockpicking and hotwiring are disabled and ' ..
            'tools are never consumed. Add \'bridge/inventory.lua\' to shared_scripts in fxmanifest.lua.')
        Wait(60000)
    end
end)

function Bridge.HasItem(src, item, count)
    if type(src) ~= 'number' or src <= 0 then return false end
    if type(item) ~= 'string' or item == '' then return false end

    local inv = inventory()
    if not inv then return false end

    return inv.HasItem(src, item, count)
end

function Bridge.RemoveItem(src, item, count)
    if type(src) ~= 'number' or src <= 0 then return false end
    if type(item) ~= 'string' or item == '' then return false end

    local inv = inventory()
    if not inv then return false end

    return inv.RemoveItem(src, item, count)
end

local DB_DEFAULTS = {
    ox = { table = 'vehicles', plate = 'plate', owner = 'owner' },
    qbx = { table = 'player_vehicles', plate = 'plate', owner = 'citizenid' },
    qb = { table = 'player_vehicles', plate = 'plate', owner = 'citizenid' },
    esx = { table = 'owned_vehicles', plate = 'plate', owner = 'owner' },
    standalone = { table = 'player_vehicles', plate = 'plate', owner = 'citizenid' },
}

local function safeIdentifier(value, fallback)
    if type(value) == 'string' and value ~= '' and value:match('^[%w_]+$') then return value end

    if type(value) == 'string' and value ~= '' then
        Bridge.logf('error', "Config.Database contains an unsafe SQL identifier ('%s'); using '%s' instead.", value, fallback)
    end

    return fallback
end

local function schema()
    local defaults = DB_DEFAULTS[Bridge.Name] or DB_DEFAULTS.standalone
    local cfg = (Config and Config.Database) or {}

    if cfg.autoDetectByFramework ~= false and Bridge.Name ~= 'standalone' then
        return defaults.table, defaults.plate, defaults.owner
    end

    return safeIdentifier(cfg.ownedVehiclesTable, defaults.table),
        safeIdentifier(cfg.ownedVehiclesPlateColumn, defaults.plate),
        safeIdentifier(cfg.ownedVehiclesOwnerColumn, defaults.owner)
end

local function normalisePlate(plate)
    if type(plate) ~= 'string' then return nil end

    if Utils and type(Utils.trimPlate) == 'function' then
        local ok, result = pcall(Utils.trimPlate, plate)
        if ok and type(result) == 'string' and result ~= '' then return result end
    end

    local fallback = plate:gsub('%s+', ''):upper()
    return fallback ~= '' and fallback or nil
end

local function databaseAvailable()
    if not (Config and Config.Database and Config.Database.enabled) then return false end
    if GetResourceState('oxmysql') ~= 'started' then return false end
    if type(MySQL) ~= 'table' then return false end

    return true
end

function Bridge.GetOwnedPlates(src)
    if type(src) ~= 'number' or src <= 0 then return {} end
    if not databaseAvailable() then return {} end

    local identifier = Bridge.GetIdentifier(src)
    if type(identifier) ~= 'string' or identifier == '' then return {} end

    local tableName, plateColumn, ownerColumn = schema()

    local owner = identifier

    if Bridge.Name == 'ox' then
        owner = tonumber(identifier)
        if not owner then return {} end
    end

    local query = ('SELECT `%s` AS plate FROM `%s` WHERE `%s` = ?'):format(plateColumn, tableName, ownerColumn)

    local ok, rows = pcall(function()
        return MySQL.query.await(query, { owner })
    end)

    if not ok then
        Bridge.logf('error', 'GetOwnedPlates query failed: %s', tostring(rows))
        return {}
    end

    if type(rows) ~= 'table' then return {} end

    local plates, seen, n = {}, {}, 0

    for i = 1, #rows do
        local row = rows[i]
        local plate = type(row) == 'table' and normalisePlate(row.plate) or nil

        if plate and not seen[plate] then
            seen[plate] = true
            n = n + 1
            plates[n] = plate
        end
    end

    return plates
end

local function frameworkOnline()
    local name = Bridge.Name

    if name == 'standalone' then return true end
    if name == 'qbx' then return resourceRunning('qbx_core') end

    return getCore() ~= nil
end

local function onFrameworkLoaded()

    Bridge.Detect(true)

    if not Bridge.IsReady() and frameworkOnline() then
        Bridge.SetReady(true)
    end
end

AddEventHandler('esx:playerLoaded', onFrameworkLoaded)
AddEventHandler('QBCore:Server:PlayerLoaded', onFrameworkLoaded)
AddEventHandler('ox:playerLoaded', onFrameworkLoaded)

Bridge.OnResolved(function(name)
    if name == 'standalone' then
        Bridge.SetReady(true)
        return
    end

    CreateThread(function()

        for _ = 1, 120 do
            if Bridge.IsReady() then return end

            if frameworkOnline() then
                Bridge.SetReady(true)
                return
            end

            Wait(500)
        end

        Bridge.logf('warn', "Framework '%s' did not become reachable within 60s; the player-loaded events remain as a fallback.", name)
    end)
end)
