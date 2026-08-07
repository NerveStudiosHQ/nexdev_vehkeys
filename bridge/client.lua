local Bridge = Bridge

local GetResourceState = GetResourceState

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

local function getPlayerData()
    local name = Bridge.Name

    if name == 'esx' then
        local c = getCore()
        if not c or type(c.GetPlayerData) ~= 'function' then return nil end

        local ok, data = pcall(c.GetPlayerData)
        return ok and type(data) == 'table' and data or nil
    elseif name == 'qb' then
        local c = getCore()
        if not c or not c.Functions or type(c.Functions.GetPlayerData) ~= 'function' then return nil end

        local ok, data = pcall(c.Functions.GetPlayerData)
        return ok and type(data) == 'table' and data or nil
    elseif name == 'qbx' then
        if not resourceRunning('qbx_core') then return nil end

        local ok, data = pcall(function() return exports.qbx_core:GetPlayerData() end)
        return ok and type(data) == 'table' and data or nil
    elseif name == 'ox' then
        local c = getCore()
        if not c or type(c.GetPlayer) ~= 'function' then return nil end

        local ok, player = pcall(c.GetPlayer)
        return ok and type(player) == 'table' and player or nil
    end

    return nil
end

Bridge.GetPlayerData = getPlayerData

function Bridge.IsLoggedIn()
    local name = Bridge.Name

    if name == 'standalone' then

        local ped = (_G.cache and _G.cache.ped) or PlayerPedId()
        return ped ~= nil and ped ~= 0 and DoesEntityExist(ped)
    end

    if name == 'qb' or name == 'qbx' then

        if LocalPlayer.state.isLoggedIn then return true end

        local data = getPlayerData()
        return type(data) == 'table' and data.citizenid ~= nil
    end

    if name == 'esx' then
        local c = getCore()
        if not c then return false end

        if type(c.IsPlayerLoaded) == 'function' then
            local ok, loaded = pcall(c.IsPlayerLoaded)
            if ok then return loaded == true end
        end

        if c.PlayerLoaded ~= nil then return c.PlayerLoaded == true end

        local data = getPlayerData()
        return type(data) == 'table' and data.identifier ~= nil
    end

    if name == 'ox' then
        local player = getPlayerData()
        return player ~= nil and player.charId ~= nil
    end

    return false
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

local function oxActiveJob(player)
    local groups = Bridge.GetGroups()
    local activeName, activeGrade

    if type(player) == 'table' and type(player.get) == 'function' then

        local ok, value = pcall(player.get, player, 'activeGroup')
        if ok and type(value) == 'string' and value ~= '' then activeName = value end
    end

    if not activeName then
        local state = LocalPlayer.state.activeGroup
        if type(state) == 'string' and state ~= '' then activeName = state end
    end

    if not activeName then return nil end

    activeGrade = tonumber(groups[activeName]) or 0

    return {
        name = activeName,
        grade = activeGrade,
        gradeName = tostring(activeGrade),
        onDuty = true,
    }
end

function Bridge.GetJob()
    local name = Bridge.Name

    if name == 'standalone' then return nil end

    local data = getPlayerData()
    if not data then return nil end

    if name == 'qb' or name == 'qbx' then
        return normaliseQbJob(data.job)
    elseif name == 'esx' then
        return normaliseEsxJob(data.job)
    elseif name == 'ox' then
        return oxActiveJob(data)
    end

    return nil
end

function Bridge.GetGroups()
    local name = Bridge.Name

    if name == 'ox' then

        local state = LocalPlayer.state.groups
        if type(state) == 'table' then return state end

        local player = getPlayerData()

        if type(player) == 'table' and type(player.getGroups) == 'function' then

            local ok, groups = pcall(player.getGroups, player)
            if ok and type(groups) == 'table' then return groups end
        end

        return {}
    end

    local job = Bridge.GetJob()
    if not job or not job.name then return {} end

    return { [job.name] = job.grade or 0 }
end

local function markReadyIfLoggedIn()
    if Bridge.IsReady() then return true end

    if not Bridge.Resolved then Bridge.Detect(true) end

    if Bridge.IsLoggedIn() then
        Bridge.SetReady(true)
        return true
    end

    return false
end

local function onFrameworkLoaded()

    Bridge.Detect(true)

    CreateThread(function()
        for _ = 1, 20 do
            if markReadyIfLoggedIn() then return end
            Wait(100)
        end

        Bridge.SetReady(true)
    end)
end

RegisterNetEvent('esx:playerLoaded', onFrameworkLoaded)
RegisterNetEvent('QBCore:Client:OnPlayerLoaded', onFrameworkLoaded)
RegisterNetEvent('ox:playerLoaded', onFrameworkLoaded)

local function onFrameworkUnloaded()
    Bridge.SetReady(false)
end

RegisterNetEvent('esx:onPlayerLogout', onFrameworkUnloaded)
RegisterNetEvent('QBCore:Client:OnPlayerUnload', onFrameworkUnloaded)
RegisterNetEvent('ox:playerLogout', onFrameworkUnloaded)

RegisterNetEvent('esx:setJob', function()
    if not Bridge.IsReady() then markReadyIfLoggedIn() end
end)

RegisterNetEvent('QBCore:Client:OnJobUpdate', function()
    if not Bridge.IsReady() then markReadyIfLoggedIn() end
end)

RegisterNetEvent('ox:setGroup', function()
    if not Bridge.IsReady() then markReadyIfLoggedIn() end
end)

Bridge.OnResolved(function(name)
    if name == 'standalone' then

        CreateThread(function()
            while not Bridge.IsLoggedIn() do Wait(500) end
            Bridge.SetReady(true)
        end)

        return
    end

    CreateThread(function()
        for _ = 1, 120 do
            if markReadyIfLoggedIn() then return end
            Wait(500)
        end
    end)
end)
