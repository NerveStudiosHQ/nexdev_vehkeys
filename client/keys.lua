local Keys = {}
_G.Keys = Keys

local RESOURCE <const> = 'nexdev_vehkeys'
local DRIVER_SEAT <const> = -1

local SYNC_COOLDOWN <const> = 5000
local NOTIFY_COOLDOWN <const> = 4000

-- INPUT_VEH_ACCELERATE. Holding it is what cranks the ignition, so it is
-- suppressed while the player has no key rather than letting the engine catch.
local INPUT_VEH_ACCELERATE <const> = 71

local CLASS_CYCLE <const> = 13

local cache = _G.cache

local DoesEntityExist = DoesEntityExist
local GetVehicleNumberPlateText = GetVehicleNumberPlateText
local GetIsVehicleEngineRunning = GetIsVehicleEngineRunning
local SetVehicleEngineOn = SetVehicleEngineOn
local SetVehicleUndriveable = SetVehicleUndriveable
local SetVehicleNeedsToBeHotwired = SetVehicleNeedsToBeHotwired
local DisableControlAction = DisableControlAction
local IsDisabledControlJustPressed = IsDisabledControlJustPressed
local SetVehicleDoorsLocked = SetVehicleDoorsLocked
local GetVehicleClass = GetVehicleClass
local NetworkDoesNetworkIdExist = NetworkDoesNetworkIdExist
local NetworkGetEntityFromNetworkId = NetworkGetEntityFromNetworkId
local Entity = Entity

local store = {}
local running = true
local lastSyncRequest = 0
local lastGateNotify = 0

local gatedVehicle = nil
local gating = false
local gateGeneration = 0

local function conf(path, default)
    local node = Config
    for key in path:gmatch('[^%.]+') do
        if type(node) ~= 'table' then return default end
        node = node[key]
    end
    if node == nil then return default end
    return node
end

local settings = {}

local function resolveSettings()

    settings.requireKey = conf('Keys.requireKeyToStartEngine', true) ~= false
    settings.undriveable = conf('Keys.setUndriveableWithoutKeys', false) == true
    settings.notifyWithoutKeys = conf('Keys.notifyWithoutKeys', true) ~= false

    settings.killsEngineOnExit = conf('Hotwire.killsEngineOnExit', false) == true

    settings.notifyPosition = conf('NotifyPosition', 'top')
end

local function L(key, fallback, ...)
    local ok, str = pcall(locale, key, ...)
    if ok and type(str) == 'string' and str ~= key and str ~= '' then return str end
    if select('#', ...) > 0 then
        local formatted, out = pcall(string.format, fallback, ...)
        if formatted then return out end
    end
    return fallback
end

local function normalizePlate(plate)
    if type(plate) ~= 'string' then return nil end

    if Utils and type(Utils.trimPlate) == 'function' then
        local ok, result = pcall(Utils.trimPlate, plate)
        if ok then return type(result) == 'string' and result ~= '' and result or nil end
    end

    local cleaned = plate:gsub('%c', ''):match('^%s*(.-)%s*$')
    if not cleaned or cleaned == '' then return nil end
    return cleaned:upper()
end

local function plateOf(vehicle)
    if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) then return nil end
    return normalizePlate(GetVehicleNumberPlateText(vehicle))
end

local function notifyOnce(message, kind)
    local now = GetGameTimer()
    if now - lastGateNotify < NOTIFY_COOLDOWN then return end
    lastGateNotify = now
    lib.notify({
        id = 'nexdev_vehkeys_nokeys',
        description = message,
        type = kind or 'error',
        position = settings.notifyPosition,
    })
end

function Keys.Has(plate)
    local normalized = normalizePlate(plate)
    if not normalized then return false end
    return store[normalized] == true
end

function Keys.HasForVehicle(vehicle)
    local plate = plateOf(vehicle)
    if not plate then return false end
    return store[plate] == true
end

function Keys.All()
    local copy = {}
    for plate in pairs(store) do copy[plate] = true end
    return copy
end

function Keys.Count()
    local total = 0
    for _ in pairs(store) do total += 1 end
    return total
end

function Keys.RequestSync()
    local now = GetGameTimer()
    if now - lastSyncRequest < SYNC_COOLDOWN then return false end
    lastSyncRequest = now
    TriggerServerEvent('nexdev_vehkeys:sv:requestSync')
    return true
end

local function isHotwired(vehicle)
    local ok, value = pcall(function() return Entity(vehicle).state.nexHotwired end)
    return ok and value == true
end

local evaluateGate

local verifiedMiss = {}
local verifyInFlight = {}
local VERIFY_TTL <const> = 30000

local VERIFY_MEMO_MAX <const> = 64

local function verifyPlate(plate)
    if not plate or verifyInFlight[plate] then return end

    local cached = verifiedMiss[plate]
    if cached and GetGameTimer() < cached then return end

    local memoSize = 0
    for _ in pairs(verifiedMiss) do memoSize = memoSize + 1 end
    if memoSize >= VERIFY_MEMO_MAX then verifiedMiss = {} end

    verifyInFlight[plate] = true

    CreateThread(function()
        local ok, has = pcall(lib.callback.await, 'nexdev_vehkeys:sv:hasKey', false, plate)
        verifyInFlight[plate] = nil

        if not running then return end

        if ok and has == true then

            verifiedMiss[plate] = nil
            store[plate] = true
            evaluateGate()
            return
        end

        verifiedMiss[plate] = GetGameTimer() + VERIFY_TTL
    end)
end

local function shouldGate()
    if not settings.requireKey then return false end

    local vehicle = cache.vehicle
    if not vehicle or vehicle == 0 then return false end
    if cache.seat ~= DRIVER_SEAT then return false end
    if not DoesEntityExist(vehicle) then return false end
    if GetVehicleClass(vehicle) == CLASS_CYCLE then return false end

    -- A hotwired vehicle is drivable without a key. Without this the gate cuts
    -- the engine the hotwire just started, and the two fight indefinitely.
    if isHotwired(vehicle) then return false end

    return not Keys.HasForVehicle(vehicle)
end

local function releaseGatedVehicle()
    if not gatedVehicle then return end
    if settings.undriveable and DoesEntityExist(gatedVehicle) then
        SetVehicleUndriveable(gatedVehicle, false)
    end
    gatedVehicle = nil
end

local function stopGate()
    gating = false
    gateGeneration += 1
    releaseGatedVehicle()
end

local function startGate()
    if gating then return end

    gating = true
    gateGeneration += 1
    local generation = gateGeneration

    CreateThread(function()
        local vehicle = cache.vehicle
        gatedVehicle = vehicle

        if vehicle and DoesEntityExist(vehicle) then

            verifyPlate(plateOf(vehicle))

            SetVehicleEngineOn(vehicle, false, true, true)

            -- Stops the ped running GTA's own hotwire routine, which is a
            -- start attempt on a loop all by itself.
            SetVehicleNeedsToBeHotwired(vehicle, false)

            if settings.undriveable then SetVehicleUndriveable(vehicle, true) end
        end

        --[[
            Runs every frame on purpose. The old 200ms poll only cut the engine
            *after* noticing it running, and the ignition kept catching in the
            gap — which is what made the engine cycle on and off forever.
            Suppressing the crank each frame means it never turns over at all.
        ]]
        while running and gating and gateGeneration == generation do
            if not shouldGate() then break end

            local current = cache.vehicle
            if current ~= gatedVehicle then

                releaseGatedVehicle()
                gatedVehicle = current
                if settings.undriveable and current and DoesEntityExist(current) then
                    SetVehicleUndriveable(current, true)
                end
            end

            if not current or not DoesEntityExist(current) then break end

            DisableControlAction(0, INPUT_VEH_ACCELERATE, true)
            SetVehicleNeedsToBeHotwired(current, false)

            -- Only speak up when they actually try to pull away. Saying it the
            -- moment someone sits down is noise: of course they have no keys,
            -- that is the whole reason they are about to hotwire it.
            if settings.notifyWithoutKeys and IsDisabledControlJustPressed(0, INPUT_VEH_ACCELERATE) then
                notifyOnce(L('no_keys', 'You do not have keys for this vehicle.'), 'error')
            end

            if GetIsVehicleEngineRunning(current) then
                SetVehicleEngineOn(current, false, true, true)
            end

            Wait(0)
        end

        if gateGeneration == generation then stopGate() end
    end)
end

function evaluateGate()
    if not running then return end
    if shouldGate() then
        startGate()
    else
        stopGate()
    end
end

Keys.Evaluate = evaluateGate

RegisterNetEvent('nexdev_vehkeys:cl:syncKeys', function(payload)
    if type(payload) ~= 'table' then return end

    local fresh = {}
    for plate, value in pairs(payload) do

        local candidate = type(plate) == 'string' and plate or (type(value) == 'string' and value or nil)
        if candidate then
            local normalized = normalizePlate(candidate)
            if normalized then fresh[normalized] = true end
        end
    end

    store = fresh
    evaluateGate()
end)

RegisterNetEvent('nexdev_vehkeys:cl:keyUpdate', function(plate, hasKey)
    if type(plate) ~= 'string' then return end
    local normalized = normalizePlate(plate)
    if not normalized then return end

    store[normalized] = hasKey == true or nil
    evaluateGate()
end)

local function entityFromBagName(bagName)
    if type(bagName) ~= 'string' then return nil end

    if GetEntityFromStateBagName then
        local entity = GetEntityFromStateBagName(bagName)
        if entity and entity ~= 0 then return entity end
    end

    local netId = tonumber(bagName:match('entity:(%d+)'))
    if not netId then return nil end
    if not NetworkDoesNetworkIdExist(netId) then return nil end

    local entity = NetworkGetEntityFromNetworkId(netId)
    if entity and entity ~= 0 and DoesEntityExist(entity) then return entity end
    return nil
end

local function withEntity(bagName, fn)
    CreateThread(function()
        local entity = entityFromBagName(bagName)

        if not entity then
            local deadline = GetGameTimer() + 2000
            repeat
                Wait(100)
                entity = entityFromBagName(bagName)
            until entity or GetGameTimer() > deadline
        end

        if not entity or not DoesEntityExist(entity) then return end
        fn(entity)
    end)
end

local lockedCookie = AddStateBagChangeHandler('nexLocked', nil, function(bagName, _, value)
    if type(value) ~= 'boolean' then return end

    withEntity(bagName, function(vehicle)

        SetVehicleDoorsLocked(vehicle, value and 2 or 1)
    end)
end)

local hotwiredCookie = AddStateBagChangeHandler('nexHotwired', nil, function(bagName, _, value)
    if type(value) ~= 'boolean' and value ~= nil then return end

    withEntity(bagName, function(vehicle)

        if cache.vehicle == vehicle then evaluateGate() end
    end)
end)

lib.onCache('seat', function()
    evaluateGate()
end)

lib.onCache('vehicle', function(vehicle, previous)
    if settings.killsEngineOnExit and not vehicle and previous and DoesEntityExist(previous) then

        if isHotwired(previous) and not Keys.HasForVehicle(previous) then
            SetVehicleEngineOn(previous, false, true, true)
        end
    end

    evaluateGate()

    SetTimeout(0, evaluateGate)
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= RESOURCE then return end
    running = false

    stopGate()

    if lockedCookie then pcall(RemoveStateBagChangeHandler, lockedCookie) end
    if hotwiredCookie then pcall(RemoveStateBagChangeHandler, hotwiredCookie) end
end)

resolveSettings()

CreateThread(function()

    Keys.RequestSync()
    evaluateGate()
end)
