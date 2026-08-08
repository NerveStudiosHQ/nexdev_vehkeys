local DoesEntityExist = DoesEntityExist
local GetEntityCoords = GetEntityCoords
local GetEntityModel = GetEntityModel
local GetPlayerPed = GetPlayerPed

local RESOURCE_NAME = 'nexdev_vehkeys'

local NETWORK_GRACE_MS = 12000

local MIN_DURATION_FLOOR_MS = 1000

local function isLockedStatus(status)
    if type(Utils) == 'table' and type(Utils.isLockedState) == 'function' then
        local ok, locked = pcall(Utils.isLockedState, status)
        if ok then return locked == true end
    end

    return status ~= 0 and status ~= 1
end

pcall(function()
    lib.locale(type(Config) == 'table' and Config.Locale or nil)
end)

local function L(key, fallback, ...)
    local ok, str = pcall(locale, key, ...)
    if ok and type(str) == 'string' and str ~= '' and str ~= key then return str end
    if select('#', ...) > 0 then
        local formatted, out = pcall(string.format, fallback, ...)
        if formatted then return out end
    end
    return fallback
end

local function clampNum(value, lo, hi, default)
    local n = tonumber(value)
    if not n or n ~= n then return default end
    if n < lo then return lo end
    if n > hi then return hi end
    return n
end

local function clampInt(value, lo, hi, default)
    return math.floor(clampNum(value, lo, hi, default) + 0.5)
end

local function section(kind)
    if kind == 'lockpick' then return Config.Lockpick end
    return Config.Hotwire
end

local function modelInList(list, model)
    if type(list) ~= 'table' or type(Utils) ~= 'table' or type(Utils.modelInList) ~= 'function' then return false end
    local ok, matched = pcall(Utils.modelInList, list, model)
    return ok and matched == true
end

local function listContains(list, value)
    if type(list) ~= 'table' then return false end
    if type(Utils) == 'table' and type(Utils.tableContains) == 'function' then
        local ok, found = pcall(Utils.tableContains, list, value)
        if ok then return found == true end
    end
    for _, entry in pairs(list) do
        if entry == value then return true end
    end
    return false
end

local function notify(src, description, kind)
    if type(src) ~= 'number' or src <= 0 then
        lib.print.info(description)
        return
    end
    TriggerClientEvent('ox_lib:notify', src, {
        id = 'nexdev_vehkeys:server',
        title = L('notify_title', 'Vehicle Keys'),
        description = description,
        type = kind or 'inform',
        position = Config.NotifyPosition,
    })
end

local lockState = {}
local hotwireState = {}

local trackedNetIds = {}

local function netIdOf(entity)
    local ok, netId = pcall(NetworkGetNetworkIdFromEntity, entity)
    if not ok or type(netId) ~= 'number' or netId == 0 then return nil end
    return netId
end

local function trackNetId(entity, netId)
    if entity and netId then trackedNetIds[entity] = netId end
end

local function setLocked(entity, locked)
    if type(entity) ~= 'number' or not DoesEntityExist(entity) then return false end

    local value = locked and true or false
    local netId = netIdOf(entity)
    if netId then
        lockState[netId] = value
        trackNetId(entity, netId)
    end

    local ok = pcall(function()
        Entity(entity).state:set('nexLocked', value, true)
    end)
    return ok
end

local function setHotwired(entity, hotwired)
    if type(entity) ~= 'number' or not DoesEntityExist(entity) then return false end

    local value = hotwired and true or false
    local netId = netIdOf(entity)
    if netId then
        hotwireState[netId] = value
        trackNetId(entity, netId)
    end

    local ok = pcall(function()
        Entity(entity).state:set('nexHotwired', value, true)
    end)
    return ok
end

local function readLocked(entity)
    local netId = netIdOf(entity)
    if netId and lockState[netId] ~= nil then return lockState[netId] end

    local okNative, status = pcall(GetVehicleDoorLockStatus, entity)
    if okNative and type(status) == 'number' then return isLockedStatus(status) end

    return nil
end

local function readHotwired(entity)
    local netId = netIdOf(entity)
    return netId ~= nil and hotwireState[netId] == true
end

local function initialLockMode()
    local cfg = Config and Config.Keys
    local mode = type(cfg) == 'table' and cfg.initialLockState or nil
    if mode == 'locked' or mode == 'game' then return mode end
    return 'unlocked'
end

--- Puts a newly seen vehicle into the configured starting lock state, so a
--- thief is not forced through a lockpick before every hotwire.
--- Runs once per vehicle: lockState already holding an entry means this
--- resource has published for it, and whatever set that value wins.
local function applyInitialLock(vehicle)
    local mode = initialLockMode()
    if mode == 'game' then return false end
    if type(vehicle) ~= 'number' or not DoesEntityExist(vehicle) then return false end

    local netId = netIdOf(vehicle)
    if not netId or lockState[netId] ~= nil then return false end

    -- Someone's own car. Leave it exactly as its owner left it.
    local plate = Keys.PlateOf(vehicle)
    if plate and Keys.AnyoneHas(plate) then return false end

    -- Most ambient vehicles already sit in the state we want. Skipping those
    -- keeps this from publishing a state bag for every car in the world.
    local want = mode == 'locked'
    local okNative, status = pcall(GetVehicleDoorLockStatus, vehicle)
    if okNative and type(status) == 'number' and isLockedStatus(status) == want then
        return false
    end

    setLocked(vehicle, want)
    return true
end

local function entityOwner(entity)
    local ok, owner = pcall(NetworkGetEntityOwner, entity)
    if not ok or type(owner) ~= 'number' or owner <= 0 then return nil end

    local okName, name = pcall(GetPlayerName, owner)
    if not okName or type(name) ~= 'string' or name == '' then return nil end

    return owner
end

local function guardBag(key, authoritative)
    return AddStateBagChangeHandler(key, nil, function(bagName, _, value)
        if type(bagName) ~= 'string' then return end

        local netId = tonumber(bagName:match('^entity:(%d+)$'))
        if not netId then return end

        local truth = authoritative[netId]

        if value == truth then return end

        local ok, entity = pcall(NetworkGetEntityFromNetworkId, netId)
        if not ok or not entity or entity == 0 or not DoesEntityExist(entity) then return end

        local culprit = entityOwner(entity)
        if culprit then
            if not Security.consumeRate(culprit, 'statebag') then return end
            Security.flag(culprit, 'statebag_forgery', { bagKey = key, netId = netId })
        end

        pcall(function()

            Entity(entity).state:set(key, truth, true)
        end)

        Logs.debug(('reverted a state bag write to %s on netId %d (claimed %s, authoritative %s)')
            :format(key, netId, tostring(value), tostring(truth)))
    end)
end

local lockedCookie = guardBag('nexLocked', lockState)
local hotwiredCookie = guardBag('nexHotwired', hotwireState)

AddEventHandler('entityRemoved', function(entity)

    local netId = trackedNetIds[entity] or netIdOf(entity)
    trackedNetIds[entity] = nil

    if not netId then return end

    lockState[netId] = nil
    hotwireState[netId] = nil
end)

CreateThread(function()
    while true do
        Wait(60000)

        for netId in pairs(lockState) do
            local ok, entity = pcall(NetworkGetEntityFromNetworkId, netId)
            if not ok or not entity or entity == 0 or not DoesEntityExist(entity) then
                lockState[netId] = nil
            end
        end

        for netId in pairs(hotwireState) do
            local ok, entity = pcall(NetworkGetEntityFromNetworkId, netId)
            if not ok or not entity or entity == 0 or not DoesEntityExist(entity) then
                hotwireState[netId] = nil
            end
        end

        for entity in pairs(trackedNetIds) do
            if not DoesEntityExist(entity) then trackedNetIds[entity] = nil end
        end
    end
end)

Keys.onTemporaryExpired = function(_, _, entity)
    if entity then setHotwired(entity, false) end
end

local TYPE_TO_CLASS = {
    heli = 15,
    plane = 16,
    boat = 14,
    train = 21,
}

local function vehicleClass(entity)

    local ok, class = pcall(GetVehicleClass, entity)
    if ok and type(class) == 'number' and class >= 0 and class <= 22 then
        return math.floor(class), true
    end

    local okType, vehType = pcall(GetVehicleType, entity)
    if okType and type(vehType) == 'string' then
        local mapped = TYPE_TO_CLASS[vehType]
        if mapped then return mapped, true end
    end

    return -1, false
end

local function vehicleModel(entity)
    local ok, model = pcall(GetEntityModel, entity)
    if ok and type(model) == 'number' then return model & 0xFFFFFFFF end
    return 0
end

local function isDriver(src, entity)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end

    local ok, occupant = pcall(GetPedInVehicleSeat, entity, -1)
    if ok and type(occupant) == 'number' and occupant ~= 0 then return occupant == ped end

    local okIn, inVehicle = pcall(GetVehiclePedIsIn, ped, false)
    if okIn and type(inVehicle) == 'number' and inVehicle ~= 0 then return inVehicle == entity end

    return false
end

local GATE_AUDIT_INTERVAL_MS = 15000

local GATE_AUDIT_MOVED = 25.0

local GATE_AUDIT_STRIKES = 2

local gateAudit = {}

local function isConfirmedDriver(src, entity)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end

    local ok, occupant = pcall(GetPedInVehicleSeat, entity, -1)
    if not ok or type(occupant) ~= 'number' or occupant == 0 then return false end

    return occupant == ped
end

local function auditEngineGate()

    if not (type(Config) == 'table' and type(Config.Keys) == 'table'
        and Config.Keys.requireKeyToStartEngine ~= false) then
        gateAudit = {}
        return
    end

    local players = GetPlayers()

    for i = 1, #players do
        local src = tonumber(players[i])
        local previous = src and gateAudit[src] or nil
        local carried = false

        if src then
            local ped = GetPlayerPed(src)
            local okVeh, vehicle = pcall(GetVehiclePedIsIn, ped, false)

            if okVeh and type(vehicle) == 'number' and vehicle ~= 0 and DoesEntityExist(vehicle)
                and isConfirmedDriver(src, vehicle)
            then
                local netId = netIdOf(vehicle)
                local plate = Keys.PlateOf(vehicle)

                if netId and plate and not readHotwired(vehicle) and not Keys.Has(src, plate, vehicle) then
                    local coords = GetEntityCoords(vehicle)
                    local strikes = 0

                    if previous and previous.netId == netId and previous.coords
                        and #(coords - previous.coords) > GATE_AUDIT_MOVED
                    then
                        strikes = previous.strikes + 1
                    end

                    if strikes >= GATE_AUDIT_STRIKES then
                        Security.flag(src, 'engine_gate_bypass', { plate = plate, netId = netId })
                        strikes = 0
                    end

                    gateAudit[src] = { netId = netId, coords = coords, strikes = strikes }
                    carried = true
                end
            end
        end

        if src and not carried then gateAudit[src] = nil end
    end
end

CreateThread(function()
    while true do
        Wait(GATE_AUDIT_INTERVAL_MS)
        pcall(auditEngineGate)
    end
end)

AddEventHandler('playerDropped', function()
    gateAudit[source] = nil
end)

local policeJobSet
local function isPoliceJob(name)
    if type(name) ~= 'string' then return false end
    if not policeJobSet then
        policeJobSet = {}
        local jobs = Config.Police and Config.Police.jobs
        if type(jobs) == 'table' then
            for _, job in pairs(jobs) do
                if type(job) == 'string' then policeJobSet[job:lower()] = true end
            end
        end
    end
    return policeJobSet[name:lower()] == true
end

local function jobsAreKnowable()
    if type(Bridge) ~= 'table' or type(Bridge.GetJob) ~= 'function' then return false end
    return Bridge.Name ~= 'standalone'
end

local function policeSources()
    local out = {}
    if not jobsAreKnowable() then return out end

    local players = GetPlayers()
    for i = 1, #players do
        local src = tonumber(players[i])
        if src then
            local ok, job = pcall(Bridge.GetJob, src)
            if ok and type(job) == 'table' and isPoliceJob(job.name) and job.onDuty ~= false then
                out[#out + 1] = src
            end
        end
    end

    return out
end

local function policeCount()
    local police = Config.Police
    if type(police) ~= 'table' then return -1 end

    local mode = police.getCountFrom
    if mode == 'none' then return -1 end

    if mode == 'export' then

        local target = police.countExport
        if type(target) == 'string' and target ~= '' then
            local resource, name = target:match('^([%w_%-]+):([%w_]+)$')
            if resource and name and GetResourceState(resource) == 'started' then
                local ok, value = pcall(function() return exports[resource][name]() end)
                if ok and type(value) == 'number' then return math.floor(value) end
                if ok and type(value) == 'table' then return #value end
            end
        end

    end

    if not jobsAreKnowable() then return -1 end
    return #policeSources()
end

local DISPATCH_HANDLERS = {
    ['cd_dispatch'] = function(payload, officers)
        if GetResourceState('cd_dispatch') ~= 'started' then return false end

        for i = 1, #officers do
            TriggerClientEvent('cd_dispatch:AddNotification', officers[i], {
                job_table = Config.Police.jobs,
                coords = payload.coords,
                title = payload.title,
                message = payload.description,
                flash = 0,
                unique_id = tostring(math.random(0, 1000000)),
                blip = { sprite = 225, scale = 1.0, colour = 3, flashes = false, text = payload.title, time = 5, radius = 0 },
            })
        end
        return #officers > 0
    end,

    ['ps-dispatch'] = function(payload)
        if GetResourceState('ps-dispatch') ~= 'started' then return false end
        local ok = pcall(function()
            exports['ps-dispatch']:CustomAlert({
                coords = payload.coords,
                message = payload.description,
                dispatchCode = payload.code,
                description = payload.title,
                radius = 0,
                sprite = 225,
                color = 3,
                scale = 1.0,
                length = 3,
                jobs = Config.Police.jobs,
            })
        end)
        return ok
    end,

    ['qs-dispatch'] = function(payload)
        if GetResourceState('qs-dispatch') ~= 'started' then return false end
        local ok = pcall(function()
            exports['qs-dispatch']:VehicleTheft({
                coords = payload.coords,
                job = Config.Police.jobs,
                message = payload.description,
                dispatchCode = payload.code,
                blipSprite = 225,
                blipColour = 3,
                blipScale = 1.0,
                blipLength = 3,
            })
        end)
        return ok
    end,
}

local function alertPolice(src, kind, plate, model, coords)
    local cfg = section(kind)
    if type(cfg) ~= 'table' or cfg.alertPolice ~= true then return false end

    local chance = clampNum(cfg.policeAlertChance, 0, 1, 0)
    if chance <= 0 then return false end
    if math.random() >= chance then return false end

    local title = kind == 'lockpick'
        and L('police_alert_lockpick', 'Vehicle break-in')
        or L('police_alert_hotwire', 'Vehicle theft in progress')

    local payload = {
        code = kind == 'lockpick' and '10-35' or '10-16',
        title = title,
        description = ('%s — %s'):format(title, plate),
        coords = coords,
        plate = plate,
        model = model,
        kind = kind,
    }

    local dispatch = Config.Police and Config.Police.dispatch
    local officers = policeSources()
    local delivered = false

    if type(dispatch) == 'table' and dispatch.enabled then
        if dispatch.resource == 'custom' then
            local target = dispatch.customExport
            if type(target) == 'string' then
                local resource, name = target:match('^([%w_%-]+):([%w_]+)$')
                if resource and name and GetResourceState(resource) == 'started' then

                    delivered = pcall(function()
                        exports[resource][name](src, kind, coords, plate, model)
                    end)
                end
            end
        else
            local handler = DISPATCH_HANDLERS[dispatch.resource]
            if handler then
                local ok, result = pcall(handler, payload, officers)
                delivered = ok and result == true
            end
        end
    end

    if not delivered then
        for i = 1, #officers do
            notify(officers[i], payload.description, 'warning')
        end
        delivered = #officers > 0
    end

    Logs.debug(('police alert (%s) plate=%s delivered=%s'):format(kind, plate, tostring(delivered)))

    return delivered
end

local FALLBACK_PRESETS = {
    lockpick = { pins = 5, timeLimitMs = 25000, mistakesAllowed = 3, sweetSpotDeg = 18.0, rotationSpeed = 1.05 },
    hotwire = { steps = 5, timeLimitMs = 4500, mistakesAllowed = 3 },
}

local function plausibleMinPlayMs(kind, game)
    if kind == 'lockpick' then

        return math.floor((tonumber(game.pins) or 4) * 500)
    end

    return math.floor((tonumber(game.steps) or 2) * 250)
end

local function buildGameConfig(kind, class, model, item)
    local cfg = section(kind)

    local preset, presetName
    if type(Utils) == 'table' and type(Utils.resolvePreset) == 'function' then
        local ok, resolved, name = pcall(Utils.resolvePreset, cfg, class >= 0 and class or nil, model)
        if ok and type(resolved) == 'table' then
            preset = resolved
            presetName = type(name) == 'string' and name or resolved.presetName
        end
    end

    if type(preset) ~= 'table' then
        preset = {}
        for k, v in pairs(FALLBACK_PRESETS[kind]) do preset[k] = v end
        presetName = 'fallback'
    end

    local bonus = type(item) == 'table' and tonumber(item.difficultyBonus) or 0
    if bonus and bonus > 0 and type(Utils) == 'table' and type(Utils.applyDifficultyBonus) == 'function' then
        pcall(Utils.applyDifficultyBonus, kind, preset, bonus)
    end

    local seed = 0
    if type(Utils) == 'table' and type(Utils.newSeed) == 'function' then
        local ok, value = pcall(Utils.newSeed)
        if ok and type(value) == 'number' then seed = math.floor(value) end
    end
    if seed <= 0 then seed = math.random(1, 2147483646) end

    local game
    if kind == 'lockpick' then
        game = {
            pins = clampInt(preset.pins, 4, 8, 5),
            timeLimitMs = clampInt(preset.timeLimitMs, 5000, 120000, 25000),
            mistakesAllowed = clampInt(preset.mistakesAllowed, 0, 10, 3),
            sweetSpotDeg = clampNum(preset.sweetSpotDeg, 6.0, 26.0, 18.0),
            rotationSpeed = clampNum(preset.rotationSpeed, 0.6, 2.2, 1.05),
            seed = seed,
        }
    else
        game = {
            steps = clampInt(preset.steps, 2, 10, 5),

            -- Sweep duration, not a countdown: the floor is far lower than the
            -- lockpick's because the whole run is only a few seconds.
            timeLimitMs = clampInt(preset.timeLimitMs, 2000, 30000, 4500),
            mistakesAllowed = clampInt(preset.mistakesAllowed, 0, 10, 3),
            seed = seed,
        }
    end

    local minDuration = math.floor(game.timeLimitMs * Security.minDurationFactor())

    local plausible = plausibleMinPlayMs(kind, game)
    if plausible < minDuration then minDuration = plausible end

    if minDuration < MIN_DURATION_FLOOR_MS then minDuration = MIN_DURATION_FLOOR_MS end
    if minDuration > game.timeLimitMs then minDuration = game.timeLimitMs end

    local maxDuration = game.timeLimitMs + NETWORK_GRACE_MS

    return game, minDuration, maxDuration, presetName or 'unknown'
end

local function selectItem(src, kind)
    local cfg = section(kind)
    if type(cfg) ~= 'table' then return nil end

    local ordered = {}
    if type(Utils) == 'table' and type(Utils.itemOrder) == 'function' then
        local ok, list = pcall(Utils.itemOrder, cfg)
        if ok and type(list) == 'table' then ordered = list end
    end

    if #ordered == 0 and type(cfg.items) == 'table' then
        for _, entry in pairs(cfg.items) do
            if type(entry) == 'table' and type(entry.name) == 'string' then ordered[#ordered + 1] = entry end
        end
    end

    for i = 1, #ordered do
        local entry = ordered[i]
        local ok, has = pcall(Bridge.HasItem, src, entry.name, 1)
        if ok and has then return entry end
    end

    return nil
end

local function consumeItem(src, item, playerWon)
    if type(item) ~= 'table' or type(item.name) ~= 'string' then return false end

    if Config.Items and Config.Items.useDurability
        and type(Bridge) == 'table' and type(Bridge.Inventory) == 'table'
        and type(Bridge.Inventory.DegradeItem) == 'function'
    then
        local ok, handled, broke = pcall(Bridge.Inventory.DegradeItem, src, item.name,
            tonumber(Config.Items.durabilityLossPerUse) or 10)
        if ok and handled then return broke == true end
    end

    if playerWon then return false end

    local chance = clampNum(item.breakChance, 0, 1, 0)
    if chance <= 0 then return false end
    if math.random() >= chance then return false end

    local ok, removed = pcall(Bridge.RemoveItem, src, item.name, 1)
    return ok and removed == true
end

local function refuse(src, code, reason, details)
    Security.flag(src, code, details)
    return { ok = false, reason = reason }
end

local function deny(reason)
    return { ok = false, reason = reason }
end

local function beginAttemptImpl(src, kind, netId, extra)

    if kind ~= 'lockpick' and kind ~= 'hotwire' then
        return refuse(src, 'bad_argument', 'invalid_request', { arg = 'kind' })
    end

    local id = tonumber(netId)
    if not id or id ~= math.floor(id) or id <= 0 then
        return refuse(src, 'bad_argument', 'invalid_request', { arg = 'netId' })
    end

    if extra ~= nil and type(extra) ~= 'table' then
        return refuse(src, 'bad_argument', 'invalid_request', { arg = 'extra' })
    end
    extra = extra or {}

    local cfg = section(kind)
    if type(cfg) ~= 'table' or cfg.enabled ~= true then
        return refuse(src, 'feature_disabled', 'feature_disabled', { kind = kind })
    end

    local cooldown = Security.cooldownFor(src, kind)
    if cooldown > 0 then
        return refuse(src, 'cooldown', 'on_cooldown', { kind = kind, remainingMs = cooldown })
    end

    local minimumPolice = tonumber(Config.Police and Config.Police.minimumPolice) or 0
    if minimumPolice > 0 then
        local count = policeCount()
        if count >= 0 and count < minimumPolice then
            return refuse(src, 'not_enough_police', 'not_enough_police', { online = count, required = minimumPolice })
        end
    end

    local vehicle = Security.resolveVehicle(id)
    if not vehicle then
        return refuse(src, 'begin_entity_missing', 'no_vehicle_nearby', { netId = id })
    end

    if not Security.isAlive(src) then
        return refuse(src, 'player_dead', 'player_dead', { kind = kind })
    end

    local inRange, distance = Security.withinDistance(src, vehicle)
    if not inRange then
        return refuse(src, 'begin_too_far', 'too_far', { distance = distance })
    end

    local plate = Keys.IndexVehicle(vehicle)
    if not plate then
        return refuse(src, 'begin_no_plate', 'no_vehicle_nearby', { netId = id })
    end

    if type(extra.plate) == 'string' then
        local hinted = Keys.Normalise(extra.plate)
        if hinted and hinted ~= plate then
            Security.flag(src, 'plate_mismatch', { server = plate, client = hinted })
        end
    end

    local model = vehicleModel(vehicle)

    local class = vehicleClass(vehicle)

    if cfg.whitelistOnly == true then
        if not modelInList(cfg.whitelistedModels, model) then
            return refuse(src, 'vehicle_blacklisted', 'vehicle_blacklisted', { model = model, reason = 'not_whitelisted' })
        end
    else
        if modelInList(cfg.blacklistedModels, model) then
            return refuse(src, 'vehicle_blacklisted', 'vehicle_blacklisted', { model = model, reason = 'model' })
        end
        if class >= 0 and listContains(cfg.blacklistedVehicleClasses, class) then
            return refuse(src, 'vehicle_blacklisted', 'vehicle_blacklisted', { class = class, reason = 'class' })
        end
    end

    local locked = readLocked(vehicle)

    if kind == 'lockpick' then

        if cfg.allowedOnLockedOnly == true and locked == false then
            return refuse(src, 'vehicle_state', 'vehicle_already_unlocked', { plate = plate })
        end
    else
        if cfg.mustBeInDriverSeat == true and not isDriver(src, vehicle) then
            return refuse(src, 'begin_not_driver', 'must_be_in_driver_seat', { plate = plate })
        end

        if cfg.requiresUnlockedFirst == true and locked == true then
            return refuse(src, 'vehicle_state', 'hotwire_requires_unlocked', { plate = plate })
        end

        if readHotwired(vehicle) then
            return refuse(src, 'vehicle_state', 'vehicle_already_unlocked', { plate = plate })
        end
    end

    local maxPerVehicle = tonumber(cfg.maxAttemptsPerVehicle) or 0
    if maxPerVehicle > 0 and Security.getVehicleAttempts(plate, kind) >= maxPerVehicle then
        return refuse(src, 'vehicle_attempt_limit', 'vehicle_attempt_limit', { plate = plate, kind = kind })
    end

    local item
    if cfg.requireItem == true then
        local selected = selectItem(src, kind)
        if not selected then
            return refuse(src, 'missing_item', 'missing_item', { kind = kind })
        end
        item = selected
    end

    local game, minDuration, maxDuration, presetName = buildGameConfig(kind, class, model, item)

    local token, record = Security.mintToken(src, {
        netId = id,
        plate = plate,
        kind = kind,
        minDuration = minDuration,
        maxDuration = maxDuration,
        gameConfig = game,
        coords = Security.playerCoords(src),
        item = item,
        model = model,
        class = class,
    })

    if not token then

        Logs.debug('token minting failed — refusing the attempt rather than running unbound')
        return refuse(src, 'token_mint_failed', 'invalid_request')
    end

    record.preset = presetName

    if not Security.setPending(src, token) then
        Security.discardToken(token, src)
        Logs.debug('setPending refused a freshly minted token — discarding it rather than leaving it live')
        return refuse(src, 'token_mint_failed', 'invalid_request')
    end

    Security.bumpVehicleAttempts(plate, kind)

    Logs.debug(('%s begin: src=%d plate=%s preset=%s min=%d max=%d'):format(kind, src, plate, presetName, minDuration, maxDuration))

    return {
        ok = true,
        token = token,
        game = game,
        minDuration = minDuration,
        maxDuration = maxDuration,
    }
end

lib.callback.register('nexdev_vehkeys:sv:beginAttempt', function(source, kind, netId, extra)
    local src = source

    if not Security.consumeRate(src, 'attempt') then
        return deny('too_many_attempts')
    end

    if Security.getPending(src) then
        return refuse(src, 'pending_attempt', 'attempt_in_progress', {})
    end

    if not Security.beginReserve(src) then
        return refuse(src, 'pending_attempt', 'attempt_in_progress', {})
    end

    local ok, result = pcall(beginAttemptImpl, src, kind, netId, extra)

    Security.endReserve(src)

    if not ok then
        lib.print.error(('beginAttempt failed: %s'):format(tostring(result)))
        return { ok = false, reason = 'invalid_request' }
    end

    if type(result) ~= 'table' then
        return { ok = false, reason = 'invalid_request' }
    end

    return result
end)

local function finishAttemptImpl(src, token, success, stats)
    if type(token) ~= 'string' then
        Security.flag(src, 'bad_argument', { arg = 'token' })
        return { ok = false, granted = false, reason = 'invalid_request', itemBroke = false }
    end

    if type(success) ~= 'boolean' then
        Security.flag(src, 'bad_argument', { arg = 'success' })
        return { ok = false, granted = false, reason = 'invalid_request', itemBroke = false }
    end

    if stats ~= nil and type(stats) ~= 'table' then
        Security.flag(src, 'bad_argument', { arg = 'stats' })
        return { ok = false, granted = false, reason = 'invalid_request', itemBroke = false }
    end
    stats = stats or {}

    local record = Security.consumeToken(token, src)
    if not record then
        return { ok = false, granted = false, reason = 'security_flagged', itemBroke = false }
    end

    Security.clearPending(src)

    local kind = record.kind
    local cfg = section(kind)
    local granted = false
    local itemBroke = false
    local alerted = false
    local alarm = false

    local failedReason = kind == 'lockpick' and 'lockpick_failed' or 'hotwire_failed'

    local function settle(ok, reason)
        Security.setCooldown(src, 'global', Security.cooldownMs())
        Security.setCooldown(src, kind, granted
            and (tonumber(cfg and cfg.cooldownMs) or 0)
            or (tonumber(cfg and cfg.failCooldownMs) or 0))

        return {
            ok = ok,
            granted = granted,
            reason = reason,
            itemBroke = itemBroke,
            policeAlerted = alerted,
            alarm = alarm,
        }
    end

    local claimingWin = success == true

    local function reject(flagCode, reason, details)
        if claimingWin then
            Security.flag(src, flagCode, details)
            return settle(false, reason)
        end

        Security.flag(src, 'attempt_abandoned', { cause = flagCode, kind = kind })

        itemBroke = consumeItem(src, record.item, false)
        return settle(true, failedReason)
    end

    local timingOk, _, timingFlag, elapsed = Security.validateTiming(record)
    if not timingOk then
        return reject(timingFlag, 'security_flagged',
            { elapsed = elapsed, min = record.minDuration, max = record.maxDuration, kind = kind })
    end

    local vehicle = Security.resolveVehicle(record.netId)
    if not vehicle then
        return reject('finish_entity_gone', 'no_vehicle_nearby', { netId = record.netId, kind = kind })
    end

    local livePlate = Keys.PlateOf(vehicle)
    if livePlate and livePlate ~= record.plate then

        return reject('finish_plate_changed', 'security_flagged', { expected = record.plate, actual = livePlate })
    end

    local inRange, distance = Security.withinDistance(src, vehicle)
    if not inRange then
        return reject('finish_too_far', 'too_far', { distance = distance, kind = kind })
    end

    local driftOk, drift = Security.driftOk(src, record)
    if not driftOk then
        return reject('finish_teleport', 'security_flagged', { drift = drift, kind = kind })
    end

    if not Security.isAlive(src) then
        return reject('player_dead', 'player_dead', { kind = kind, phase = 'finish' })
    end

    local statsOk, _, statsFlag = Security.validateStats(stats, record.gameConfig, elapsed)
    if not statsOk then
        return reject(statsFlag, 'security_flagged', { kind = kind, mistakes = stats.mistakes, progress = stats.progress })
    end

    local progress = tonumber(stats.progress) or 0
    if success and progress < 0.999 then
        Security.flag(src, 'stats_progress_range', { kind = kind, progress = progress })
        return settle(false, 'security_flagged')
    end

    if cfg.requireItem == true then
        local stillHas = false
        if record.item and type(record.item.name) == 'string' then
            local ok, has = pcall(Bridge.HasItem, src, record.item.name, 1)
            stillHas = ok and has == true
        end

        if not stillHas then
            return reject('item_vanished', 'missing_item', { kind = kind, item = record.item and record.item.name })
        end
    end

    granted = success == true

    itemBroke = consumeItem(src, record.item, granted)

    if not granted and kind == 'lockpick' then
        local chance = clampNum(cfg and cfg.alarmChance, 0, 1, 0)
        alarm = chance > 0 and math.random() < chance
    end

    local coords = GetEntityCoords(vehicle)
    alerted = alertPolice(src, kind, record.plate, record.model, coords)

    if granted then
        Security.resetVehicleAttempts(record.plate, kind)

        if kind == 'lockpick' then
            setLocked(vehicle, false)
            if Config.Keys and Config.Keys.lockpickGrantsKeys == true then
                Keys.Grant(src, record.plate, { origin = 'lockpick' })
            end
        else

            setHotwired(vehicle, true)

            local duration = 0
            if Config.Keys and Config.Keys.hotwireGrantsKeys == true then
                duration = tonumber(Config.Keys.hotwireKeyDurationMs) or 0
            end

            -- A key meant to survive a restart cannot be temporary: the
            -- abandon sweeper revokes those the moment the thief walks away,
            -- long before anything reaches the database.
            local keepsKey = duration <= 0
                and Config.Keys
                and Config.Keys.persistHotwireKeys == true

            Keys.Grant(src, record.plate, {
                origin = 'hotwire',
                temporary = not keepsKey,
                durationMs = duration > 0 and duration or 0,
            })
        end
    end

    Logs.event(kind .. (granted and 'Success' or 'Fail'), src, {
        plate = record.plate,
        preset = record.preset,
        elapsedMs = elapsed,
        mistakes = tonumber(stats.mistakes) or 0,
        progress = progress,
        itemBroke = itemBroke,
        item = record.item and record.item.name or nil,
        policeAlerted = alerted,
        token = record.token,
    })

    return settle(true, granted and nil or failedReason)
end

lib.callback.register('nexdev_vehkeys:sv:finishAttempt', function(source, token, success, stats)
    local src = source

    if not Security.consumeRate(src, 'nui') then

        if Security.isValidTokenFormat(token) and Security.getPending(src) == token then
            Security.discardToken(token, src)
            Security.clearPending(src)
        end

        return { ok = false, granted = false, reason = 'too_many_attempts', itemBroke = false }
    end

    local ok, result = pcall(finishAttemptImpl, src, token, success, stats)

    if not ok then
        lib.print.error(('finishAttempt failed: %s'):format(tostring(result)))

        Security.clearPending(src)
        return { ok = false, granted = false, reason = 'invalid_request', itemBroke = false }
    end

    if type(result) ~= 'table' then
        return { ok = false, granted = false, reason = 'invalid_request', itemBroke = false }
    end

    return result
end)

lib.callback.register('nexdev_vehkeys:sv:hasKey', function(source, plate)

    if not Security.consumeRate(source, 'haskey') then return false end

    if type(plate) ~= 'string' or #plate > 16 then
        Security.flag(source, 'bad_argument', { arg = 'plate' })
        return false
    end

    Keys.EnsureLoaded(source)

    return Keys.Has(source, plate) == true
end)

--[[
    Lock / unlock a vehicle the player holds keys for. The client only asks;
    every check that matters happens here, and the resulting state goes out on
    the nexLocked bag so every client applies the same door state.
]]
lib.callback.register('nexdev_vehkeys:sv:setLock', function(source, netId, wanted)
    local src = source

    if not Security.consumeRate(src, 'haskey') then
        return { ok = false, reason = 'too_many_attempts' }
    end

    local id = tonumber(netId)
    if not id or id ~= math.floor(id) or id <= 0 then
        Security.flag(src, 'bad_argument', { arg = 'netId' })
        return { ok = false, reason = 'invalid_request' }
    end

    if wanted ~= nil and type(wanted) ~= 'boolean' then
        Security.flag(src, 'bad_argument', { arg = 'wanted' })
        return { ok = false, reason = 'invalid_request' }
    end

    local vehicle = Security.resolveVehicle(id)
    if not vehicle then
        return { ok = false, reason = 'no_vehicle_nearby' }
    end

    local reach = tonumber(Config.Interaction and Config.Interaction.lockDistance) or 8.0
    local inRange, distance = Security.withinDistance(src, vehicle, reach + 2.0)
    if not inRange then
        return { ok = false, reason = 'too_far', distance = distance }
    end

    local plate = Keys.IndexVehicle(vehicle)
    if not plate then
        return { ok = false, reason = 'no_vehicle_nearby' }
    end

    Keys.EnsureLoaded(src)
    if not Keys.Has(src, plate, vehicle) then
        return { ok = false, reason = 'no_keys' }
    end

    -- No explicit target means toggle whatever it is now.
    local locked = wanted
    if locked == nil then
        local current = readLocked(vehicle)
        locked = not (current == true)
    end

    setLocked(vehicle, locked)
    Logs.event('lockToggle', src, { plate = plate, locked = locked })

    return { ok = true, locked = locked, plate = plate }
end)

exports('HasKey', function(src, plate)
    if type(src) ~= 'number' or type(plate) ~= 'string' then return false end
    return Keys.Has(src, plate)
end)

exports('GetKeys', function(src)
    if type(src) ~= 'number' then return {} end
    return Keys.List(src)
end)

local ADMIN_ACE = 'group.admin'

lib.addCommand('nexkeys_give', {
    help = L('command_keys_give_help', 'Give a player keys for a plate'),
    params = {
        { name = 'target', type = 'playerId', help = 'Server id of the player' },

        { name = 'plate', type = 'longString', help = 'Vehicle plate' },
    },
    restricted = ADMIN_ACE,
}, function(source, args)
    local target = args.target
    local plate = Keys.Normalise(args.plate)

    if not plate then
        notify(source, L('invalid_request', 'Invalid request.'), 'error')
        return
    end

    CreateThread(function()
        Keys.EnsureLoaded(target)

        local ok, reason = Keys.Grant(target, plate, { origin = 'admin' })
        if not ok then
            notify(source, L(reason or 'invalid_request', 'Invalid request.'), 'error')
            return
        end

        notify(source, L('keys_received', 'You now have keys for %s.', plate), 'success')
        notify(target, L('keys_received', 'You now have keys for %s.', plate), 'success')
        Logs.event('adminAction', source, { action = 'give', target = target, plate = plate })
    end)
end)

lib.addCommand('nexkeys_remove', {
    help = L('command_keys_remove_help', 'Remove a plate from a player keyring'),
    params = {
        { name = 'target', type = 'playerId', help = 'Server id of the player' },

        { name = 'plate', type = 'longString', help = 'Vehicle plate' },
    },
    restricted = ADMIN_ACE,
}, function(source, args)
    local target = args.target
    local plate = Keys.Normalise(args.plate)

    if not plate then
        notify(source, L('invalid_request', 'Invalid request.'), 'error')
        return
    end

    if not Keys.Revoke(target, plate) then
        notify(source, L('no_keys', "You don't have keys for this vehicle."), 'error')
        return
    end

    notify(source, L('keys_lost', 'You no longer have keys for %s.', plate), 'inform')
    notify(target, L('keys_lost', 'You no longer have keys for %s.', plate), 'inform')
    Logs.event('adminAction', source, { action = 'remove', target = target, plate = plate })
end)

lib.addCommand('nexkeys_list', {
    help = L('command_keys_help', 'List the plates a player currently holds keys for'),
    params = {
        { name = 'target', type = 'playerId', help = 'Server id of the player', optional = true },
    },
    restricted = ADMIN_ACE,
}, function(source, args)
    local target = args.target or source
    if type(target) ~= 'number' or target <= 0 then
        notify(source, L('invalid_request', 'Invalid request.'), 'error')
        return
    end

    CreateThread(function()
        Keys.EnsureLoaded(target)

        local plates = {}
        for plate in pairs(Keys.List(target)) do plates[#plates + 1] = plate end
        table.sort(plates)

        if #plates == 0 then
            notify(source, L('no_keys', "You don't have keys for this vehicle."), 'inform')
        else
            notify(source, table.concat(plates, ', '), 'inform')
        end

        lib.print.info(('[%s] keys for %d: %s'):format(RESOURCE_NAME, target, #plates > 0 and table.concat(plates, ', ') or '(none)'))
    end)
end)

lib.addCommand('nexkeys_debug', {
    help = L('command_debug_help', 'Dump nexdev_vehkeys diagnostic state to the console'),
    params = {
        { name = 'target', type = 'playerId', help = 'Server id of the player', optional = true },
    },
    restricted = ADMIN_ACE,
}, function(source, args)
    local target = args.target or source
    if type(target) ~= 'number' or target <= 0 then
        notify(source, L('invalid_request', 'Invalid request.'), 'error')
        return
    end

    local report = Security.report(target)
    lib.print.info(('[%s] security report for %d: %s'):format(RESOURCE_NAME, target, json.encode(report)))
    lib.print.info(('[%s] framework=%s keys=%d'):format(RESOURCE_NAME, tostring(Bridge and Bridge.Name), Keys.Count(target)))

    notify(source, ('suspicion %d / %d'):format(report.score, Security.suspicionThreshold()), 'inform')
    Logs.event('adminAction', source, { action = 'debug', target = target, score = report.score })
end)

CreateThread(function()

    pcall(function() lib.versionCheck('NexDev/nexdev_vehkeys') end)
end)

--[[
    Vehicles that spawn after start. The delay matches server/keys.lua's own
    indexing wait: the plate is not readable the instant the entity appears,
    and applyInitialLock needs it to tell an owned car from a stray one.
]]
AddEventHandler('entityCreated', function(entity)
    if initialLockMode() == 'game' then return end

    local okType, entType = pcall(GetEntityType, entity)
    if not okType or entType ~= 2 then return end

    SetTimeout(600, function()
        if DoesEntityExist(entity) then applyInitialLock(entity) end
    end)
end)

AddEventHandler('onResourceStart', function(resource)
    if resource ~= RESOURCE_NAME then return end

    CreateThread(function()
        Wait(2500)

        if type(GetAllVehicles) ~= 'function' then
            Logs.debug('GetAllVehicles is unavailable on this artifact; the plate index will fill in from entityCreated instead.')
            return
        end

        local ok, vehicles = pcall(GetAllVehicles)
        if not ok or type(vehicles) ~= 'table' then return end

        local indexed, marked = 0, 0

        for i = 1, #vehicles do
            local vehicle = vehicles[i]
            if DoesEntityExist(vehicle) then
                if Keys.IndexVehicle(vehicle) then indexed = indexed + 1 end

                if applyInitialLock(vehicle) then
                    marked = marked + 1
                elseif readLocked(vehicle) ~= nil then
                    local okNative, status = pcall(GetVehicleDoorLockStatus, vehicle)
                    if okNative and type(status) == 'number' then
                        setLocked(vehicle, isLockedStatus(status))
                        marked = marked + 1
                    end
                end
            end

            if i % 20 == 0 then Wait(50) end
        end

        Logs.debug(('resource-start scan: %d vehicles indexed, %d lock states published'):format(indexed, marked))
        Logs.event('resource', 0, { action = 'start', indexed = indexed, marked = marked })
    end)
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= RESOURCE_NAME then return end

    if lockedCookie then pcall(RemoveStateBagChangeHandler, lockedCookie) end
    if hotwiredCookie then pcall(RemoveStateBagChangeHandler, hotwiredCookie) end

    Logs.event('resource', 0, { action = 'stop' })
end)
