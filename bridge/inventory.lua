Bridge = Bridge or {}

local IS_SERVER = IsDuplicityVersion()

local GetResourceState = GetResourceState

local RUNNING = { started = true, starting = true }

local function resourceRunning(name)
    local ok, state = pcall(GetResourceState, name)
    return ok and RUNNING[state] or false
end

local function logf(level, msg, ...)
    if Bridge.logf then
        Bridge.logf(level, msg, ...)
        return
    end

    print(('[nexdev_vehkeys] [%s] %s'):format(level, select('#', ...) > 0 and msg:format(...) or msg))
end

local INVENTORIES = {
    'ox_inventory',
    'qs-inventory',
    'codem-inventory',
    'qb-inventory',
}

local Inventory = {

    Name = 'framework',
}

local detected = false

local function detect(force)
    if detected and not force then return Inventory.Name end

    for i = 1, #INVENTORIES do
        if resourceRunning(INVENTORIES[i]) then
            Inventory.Name = INVENTORIES[i]
            detected = true
            return Inventory.Name
        end
    end

    Inventory.Name = 'framework'
    return Inventory.Name
end

local function isOx()
    return detect() == 'ox_inventory'
end

Bridge.Inventory = Inventory

local function normaliseCount(count)
    count = tonumber(count) or 1
    if count < 1 then count = 1 end

    return math.floor(count)
end

local function useDurability()
    return (Config and Config.Items and Config.Items.useDurability) == true
end

if IS_SERVER then

    local function oxCount(src, item)
        local ok, count = pcall(function()
            return exports.ox_inventory:Search(src, 'count', item)
        end)

        return (ok and tonumber(count)) or 0
    end

    local function oxRemove(src, item, count)
        local ok, result = pcall(function()
            return exports.ox_inventory:RemoveItem(src, item, count)
        end)

        return ok and result ~= false
    end

    local function qsCount(src, item)
        local ok, count = pcall(function()
            return exports['qs-inventory']:GetItemTotalAmount(src, item)
        end)

        return (ok and tonumber(count)) or 0
    end

    local function qsRemove(src, item, count)
        local ok, result = pcall(function()
            return exports['qs-inventory']:RemoveItem(src, item, count)
        end)

        return ok and result ~= false
    end

    local function codemCount(src, item)
        local ok, count = pcall(function()
            return exports['codem-inventory']:GetItemsTotalAmount(src, item)
        end)

        return (ok and tonumber(count)) or 0
    end

    local function codemRemove(src, item, count)
        local ok, result = pcall(function()
            return exports['codem-inventory']:RemoveItem(src, item, count)
        end)

        return ok and result ~= false
    end

    local function qbInvCount(src, item)
        local ok, count = pcall(function()
            return exports['qb-inventory']:GetItemCount(src, item)
        end)

        if ok and tonumber(count) then return tonumber(count) end

        local okByName, entry = pcall(function()
            return exports['qb-inventory']:GetItemByName(src, item)
        end)

        if okByName and type(entry) == 'table' then
            return tonumber(entry.amount) or tonumber(entry.count) or 0
        end

        return 0
    end

    local function qbInvRemove(src, item, count)
        local ok, result = pcall(function()
            return exports['qb-inventory']:RemoveItem(src, item, count, nil, 'nexdev_vehkeys')
        end)

        return ok and result ~= false
    end

    local function nativeCount(src, item)
        local name = Bridge.Name

        if type(Bridge.GetPlayerObject) ~= 'function' then return 0 end

        local player = Bridge.GetPlayerObject(src)
        if not player then return 0 end

        if name == 'esx' then
            if type(player.getInventoryItem) ~= 'function' then return 0 end

            local ok, entry = pcall(player.getInventoryItem, item)
            if ok and type(entry) == 'table' then return tonumber(entry.count) or 0 end
        elseif name == 'qb' or name == 'qbx' then
            local fns = player.Functions

            if type(fns) == 'table' and type(fns.GetItemByName) == 'function' then
                local ok, entry = pcall(fns.GetItemByName, item)
                if ok and type(entry) == 'table' then
                    return tonumber(entry.amount) or tonumber(entry.count) or 0
                end
            end
        end

        return 0
    end

    local function nativeRemove(src, item, count)
        local name = Bridge.Name

        if type(Bridge.GetPlayerObject) ~= 'function' then return false end

        local player = Bridge.GetPlayerObject(src)
        if not player then return false end

        if name == 'esx' then
            if type(player.removeInventoryItem) ~= 'function' then return false end

            local ok = pcall(player.removeInventoryItem, item, count)
            return ok
        elseif name == 'qb' or name == 'qbx' then
            local fns = player.Functions

            if type(fns) == 'table' and type(fns.RemoveItem) == 'function' then
                local ok, result = pcall(fns.RemoveItem, item, count)
                return ok and result ~= false
            end
        end

        return false
    end

    local COUNTERS = {
        ox_inventory = oxCount,
        ['qs-inventory'] = qsCount,
        ['codem-inventory'] = codemCount,
        ['qb-inventory'] = qbInvCount,
        framework = nativeCount,
    }

    local REMOVERS = {
        ox_inventory = oxRemove,
        ['qs-inventory'] = qsRemove,
        ['codem-inventory'] = codemRemove,
        ['qb-inventory'] = qbInvRemove,
        framework = nativeRemove,
    }

    function Inventory.GetItemCount(src, item)
        if type(src) ~= 'number' or src <= 0 then return 0 end
        if type(item) ~= 'string' or item == '' then return 0 end

        local fn = COUNTERS[detect()] or nativeCount
        local count = fn(src, item)

        return (type(count) == 'number' and count > 0) and count or 0
    end

    function Inventory.HasItem(src, item, count)
        if type(src) ~= 'number' or src <= 0 then return false end
        if type(item) ~= 'string' or item == '' then return false end

        return Inventory.GetItemCount(src, item) >= normaliseCount(count)
    end

    function Inventory.RemoveItem(src, item, count)
        if type(src) ~= 'number' or src <= 0 then return false end
        if type(item) ~= 'string' or item == '' then return false end

        count = normaliseCount(count)

        if Inventory.GetItemCount(src, item) < count then return false end

        local fn = REMOVERS[detect()] or nativeRemove

        return fn(src, item, count) == true
    end

    function Inventory.DegradeItem(src, item, amount)
        if type(src) ~= 'number' or src <= 0 then return false, false end
        if type(item) ~= 'string' or item == '' then return false, false end

        amount = tonumber(amount) or 0
        if amount <= 0 then return false, false end

        if not isOx() or not useDurability() then return false, false end

        local ok, slot = pcall(function()
            return exports.ox_inventory:GetSlotWithItem(src, item, nil, false)
        end)

        if not ok or type(slot) ~= 'table' then return false, false end

        local metadata = slot.metadata
        local durability = type(metadata) == 'table' and tonumber(metadata.durability) or nil

        if not durability then return false, false end

        local slotId = tonumber(slot.slot)
        if not slotId then return false, false end

        local remaining = durability - amount

        if remaining <= 0 then

            local removedOk, removedResult = pcall(function()
                return exports.ox_inventory:RemoveItem(src, item, 1, nil, slotId)
            end)

            if not removedOk or removedResult == false then
                logf('error', "Failed to remove broken item '%s' from %d.", item, src)
                return false, false
            end

            return true, true
        end

        local setOk, setResult = pcall(function()
            return exports.ox_inventory:SetDurability(src, slotId, remaining)
        end)

        if not setOk or setResult == false then
            logf('error', "Failed to set durability on '%s' for %d.", item, src)
            return false, false
        end

        return true, false
    end

    CreateThread(function()
        for _ = 1, 60 do
            if detect(true) ~= 'framework' then
                logf('info', 'Inventory resolved: %s', Inventory.Name)
                return
            end

            Wait(500)
        end

        logf('info', 'Inventory resolved: framework-native (%s)', Bridge.Name or 'unknown')
    end)

    return
end

local hints = {}
local watched = {}

local function watchConfiguredItems()
    local sections = { Config and Config.Lockpick, Config and Config.Hotwire }

    for i = 1, #sections do
        local section = sections[i]
        local items = type(section) == 'table' and section.items or nil

        if type(items) == 'table' then
            for j = 1, #items do
                local entry = items[j]
                local name = type(entry) == 'table' and entry.name or entry

                if type(name) == 'string' and name ~= '' then
                    watched[name] = true
                    hints[name] = hints[name] or 0
                end
            end
        end
    end
end

local function readCount(item)
    if isOx() then
        local ok, count = pcall(function()
            return exports.ox_inventory:Search('count', item)
        end)

        if ok and tonumber(count) then return tonumber(count) end
        return 0
    end

    if type(Bridge.GetPlayerData) ~= 'function' then return 0 end

    local ok, data = pcall(Bridge.GetPlayerData)
    if not ok or type(data) ~= 'table' then return 0 end

    local list = data.items or data.inventory
    if type(list) ~= 'table' then return 0 end

    local total = 0

    for _, entry in pairs(list) do
        if type(entry) == 'table' and entry.name == item then
            total = total + (tonumber(entry.amount) or tonumber(entry.count) or 0)
        end
    end

    return total
end

local refreshQueued = false

local function refreshHints()
    for item in pairs(watched) do
        hints[item] = readCount(item)
    end
end

local function queueRefresh()
    if refreshQueued then return end

    refreshQueued = true

    CreateThread(function()
        Wait(250)
        refreshQueued = false
        refreshHints()
    end)
end

function Inventory.Watch(item)
    if type(item) ~= 'string' or item == '' then return end
    if watched[item] then return end

    watched[item] = true
    hints[item] = readCount(item)
end

function Inventory.GetHintCount(item)
    if type(item) ~= 'string' or item == '' then return 0 end

    return hints[item] or 0
end

function Inventory.HasHint(item, count)
    return Inventory.GetHintCount(item) >= normaliseCount(count)
end

RegisterNetEvent('ox_inventory:updateInventory', queueRefresh)
RegisterNetEvent('QBCore:Player:SetPlayerData', queueRefresh)
RegisterNetEvent('QBCore:Client:OnPlayerLoaded', queueRefresh)
RegisterNetEvent('qb-inventory:client:updateInventory', queueRefresh)
RegisterNetEvent('inventory:client:ItemBox', queueRefresh)
RegisterNetEvent('esx:setPlayerData', queueRefresh)
RegisterNetEvent('esx:addInventoryItem', queueRefresh)
RegisterNetEvent('esx:removeInventoryItem', queueRefresh)
RegisterNetEvent('esx:playerLoaded', queueRefresh)
RegisterNetEvent('ox:playerLoaded', queueRefresh)

CreateThread(function()
    watchConfiguredItems()

    for _ = 1, 20 do
        if detect(true) ~= 'framework' then break end
        Wait(500)
    end

    refreshHints()
end)
