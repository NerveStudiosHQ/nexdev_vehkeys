Lockpick = {}

local cache = _G.cache

local DoesEntityExist = DoesEntityExist
local GetEntityCoords = GetEntityCoords
local GetGameTimer = GetGameTimer
local GetEntityModel = GetEntityModel
local GetVehicleClass = GetVehicleClass
local GetVehicleDoorLockStatus = GetVehicleDoorLockStatus
local IsPedDeadOrDying = IsPedDeadOrDying
local IsPedRagdoll = IsPedRagdoll
local IsEntityDead = IsEntityDead

local WATCHDOG_INTERVAL_MS = 300

local WATCHDOG_GRACE_MS = 3000

local DEFAULT_POSITIONING_MS = 1200

local busy = false

local cooldownUntil = 0

local attemptsByPlate = {}

local lookups

local FALLBACKS <const> = {
    notify_title = 'Vehicle Keys',
    no_vehicle_nearby = 'There is no vehicle close enough.',
    too_far = 'You moved too far from the vehicle.',
    vehicle_already_unlocked = 'You already got this one open.',
    vehicle_blacklisted = "You wouldn't know where to start on this one.",
    vehicle_attempt_limit = 'This lock is too chewed up to try again.',
    must_be_outside_vehicle = 'You have to be out of the car for that.',
    missing_item = 'You need a %s for this.',
    lockpick_broke = 'Your %s snapped off in the lock.',
    lockpick_success = 'The last pin gives way and the door pops open.',
    lockpick_failed = 'The pick slips and the pins reset.',
    progress_lockpicking = 'Working the lock...',
    on_cooldown = 'Give it %s more seconds.',
    too_many_attempts = "You've tried that too many times. Take a break.",
    attempt_in_progress = "You're already busy with something.",
    attempt_cancelled = 'You back off.',
    attempt_timeout = 'You ran out of time.',
    feature_disabled = "That isn't available on this server.",
    not_enough_police = 'Something tells you this is a bad idea right now.',
    player_dead = "You can't do that right now.",
    police_alerted = 'You hear sirens somewhere in the distance.',
    security_flagged = 'That request was rejected and has been logged.',
    invalid_request = 'Invalid request.',
}

local function L(key, ...)
    if type(key) ~= 'string' then return '' end

    local ok, str = pcall(locale, key, ...)
    if ok and type(str) == 'string' and str ~= '' and str ~= key then return str end

    local fallback = FALLBACKS[key]
    if not fallback then return key end

    if select('#', ...) > 0 then
        local formatted, out = pcall(string.format, fallback, ...)
        if formatted then return out end
    end

    return fallback
end

local function notify(kind, key, ...)
    lib.notify({

        id = 'nexdev_vehkeys:lockpick:' .. tostring(key),
        title = L('notify_title'),
        description = L(key, ...),
        type = kind,

        position = (Config and Config.NotifyPosition) or 'top',
        duration = 5000,
    })
end

local function hashKey(value)
    local t = type(value)
    if t == 'string' then return joaat(value) & 0xFFFFFFFF end
    if t == 'number' then
        local i = math.tointeger(value)
        return i and (i & 0xFFFFFFFF) or nil
    end
    return nil
end

local function toSet(list, transform)
    local set = {}
    if type(list) ~= 'table' then return set end

    for k, v in pairs(list) do
        local raw
        if v == true then
            raw = k
        elseif type(v) == 'string' or type(v) == 'number' then
            raw = v
        end

        if raw ~= nil then
            local key = transform and transform(raw) or raw
            if key ~= nil then set[key] = true end
        end
    end

    return set
end

local function buildLookups()
    local cfg = Config.Lockpick or {}
    lookups = {
        classes = toSet(cfg.blacklistedVehicleClasses, tonumber),
        blacklistedModels = toSet(cfg.blacklistedModels, hashKey),
        whitelistedModels = toSet(cfg.whitelistedModels, hashKey),
    }
    return lookups
end

local function normalisePlate(plate)
    if Utils and type(Utils.trimPlate) == 'function' then
        local ok, result = pcall(Utils.trimPlate, plate)
        if ok and type(result) == 'string' then return result end
    end

    if type(plate) ~= 'string' then return '' end
    return (plate:gsub('%c', ''):match('^%s*(.-)%s*$') or ''):upper()
end

local function isVehicleLocked(vehicle)

    local bagged = Entity(vehicle).state.nexLocked
    if bagged ~= nil then return bagged == true end
    return Utils.isLockedState(GetVehicleDoorLockStatus(vehicle))
end

local function itemLabel(response)
    if type(response) == 'table' then
        local named = response.itemLabel or response.itemName or response.item
        if type(named) == 'string' and named ~= '' then return named end
    end

    local items = Config.Lockpick and Config.Lockpick.items
    if type(items) == 'table' then
        local first = items[1]
        if type(first) == 'table' and type(first.name) == 'string' then return first.name end
        if type(first) == 'string' then return first end
    end

    return nil
end

local function precheck(vehicle)
    local cfg = Config.Lockpick
    if not cfg or not cfg.enabled then return false, 'feature_disabled' end

    if busy then return false, 'attempt_in_progress' end

    if Hotwire and Hotwire.IsBusy and Hotwire.IsBusy() then return false, 'attempt_in_progress' end

    if GetGameTimer() < cooldownUntil then
        return false, 'on_cooldown', math.ceil((cooldownUntil - GetGameTimer()) / 1000)
    end

    if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) or not IsEntityAVehicle(vehicle) then
        return false, 'no_vehicle_nearby'
    end

    if IsEntityDead(vehicle) then return false, 'no_vehicle_nearby' end

    local ped = cache.ped or PlayerPedId()
    if IsPedDeadOrDying(ped, true) or IsPedRagdoll(ped) or IsPedCuffed(ped) then
        return false, 'player_dead'
    end

    if cache.vehicle and not Config.Interaction.allowFromInsideVehicle then
        return false, 'must_be_outside_vehicle'
    end

    local maxDistance = Config.Interaction.maxDistance or 3.0
    if Utils.doorDistance(vehicle, GetEntityCoords(ped)) > maxDistance then
        return false, 'too_far'
    end

    if Config.Interaction.requireLineOfSight and not HasEntityClearLosToEntity(ped, vehicle, 17) then
        return false, 'no_vehicle_nearby'
    end

    if cfg.allowedOnLockedOnly and not isVehicleLocked(vehicle) then
        return false, 'vehicle_already_unlocked'
    end

    local sets = lookups or buildLookups()
    local model = GetEntityModel(vehicle) & 0xFFFFFFFF

    if cfg.whitelistOnly then
        if not sets.whitelistedModels[model] then return false, 'vehicle_blacklisted' end
    else
        if sets.blacklistedModels[model] then return false, 'vehicle_blacklisted' end
        if sets.classes[GetVehicleClass(vehicle)] then return false, 'vehicle_blacklisted' end
    end

    local maxAttempts = tonumber(cfg.maxAttemptsPerVehicle) or 0
    if maxAttempts > 0 then
        local plate = normalisePlate(GetVehicleNumberPlateText(vehicle))
        if (attemptsByPlate[plate] or 0) >= maxAttempts then
            return false, 'vehicle_attempt_limit'
        end
    end

    return true
end

local function closeNui(reason)
    if type(NUI) == 'table' then
        if type(NUI.ForceClose) == 'function' then
            pcall(NUI.ForceClose, reason)
            return
        elseif type(NUI.Close) == 'function' then
            pcall(NUI.Close, reason)
            return
        end
    end

    SendNUIMessage({ action = 'close', data = { reason = reason or 'cancel' } })
    SetNuiFocus(false, false)
end

local function runMinigame(token, gameConfig)
    if type(NUI) ~= 'table' or type(NUI.Await) ~= 'function' then
        return false, nil, 'invalid_request'
    end

    local ok, a, b = pcall(NUI.Await, 'lockpick', token, gameConfig)
    if not ok then
        lib.print.error(('lockpick: NUI.Await failed - %s'):format(tostring(a)))
        return false, nil, 'invalid_request'
    end

    if type(a) == 'table' then
        return a.success == true, type(a.stats) == 'table' and a.stats or nil, a.reason
    end

    return a == true, type(b) == 'table' and b or nil, nil
end

local function sanitiseStats(stats, elapsedMs)
    stats = type(stats) == 'table' and stats or {}

    local duration = tonumber(stats.durationMs) or elapsedMs
    local mistakes = math.floor(tonumber(stats.mistakes) or 0)
    local progress = tonumber(stats.progress) or 0.0

    if progress < 0.0 then progress = 0.0 elseif progress > 1.0 then progress = 1.0 end
    if mistakes < 0 then mistakes = 0 end

    return {
        durationMs = math.floor(duration >= 0 and duration or 0),
        mistakes = mistakes,
        progress = progress + 0.0,
    }
end

local function abortReason(ctx)
    local ped = cache.ped or PlayerPedId()

    if not DoesEntityExist(ped) or IsPedDeadOrDying(ped, true) then return 'player_dead' end
    if IsPedRagdoll(ped) or IsPedCuffed(ped) or IsPedBeingStunned(ped, 0) then return 'player_dead' end

    if not DoesEntityExist(ctx.vehicle) or IsEntityDead(ctx.vehicle) then return 'no_vehicle_nearby' end

    if cache.vehicle and not Config.Interaction.allowFromInsideVehicle then return 'player_dead' end

    if #(GetEntityCoords(ped) - GetEntityCoords(ctx.vehicle)) > ctx.maxDistance then
        return 'too_far'
    end

    if GetGameTimer() > ctx.deadline then return 'attempt_timeout' end

    return nil
end

local function startWatchdog(ctx)
    CreateThread(function()
        while not ctx.done do
            Wait(WATCHDOG_INTERVAL_MS)
            if ctx.done then return end

            local reason = abortReason(ctx)
            if reason then
                ctx.aborted = reason
                closeNui('cancel')
                return
            end
        end
    end)
end

local function positioningBeat(durationMs)
    local circle = Config.ProgressStyle == 'circle'

    local opts = {
        duration = durationMs,
        label = L('progress_lockpicking'),
        useWhileDead = false,
        canCancel = true,
        disable = { move = true, car = true, combat = true, mouse = false, sprint = true },
    }

    if circle then
        opts.position = 'bottom'
        return lib.progressCircle(opts) == true
    end

    return lib.progressBar(opts) == true
end

local function presentOutcome(vehicle, response, clientSucceeded)
    local cfg = Config.Lockpick

    if response and response.granted then
        Effects.Sound('Hack_Success', 'DLC_HEIST_BIOLAB_PREP_HACKING_SOUNDS')
        Effects.ScreenFlash('success')
        notify('success', 'lockpick_success')
    else
        Effects.Sound('Hack_Failed', 'DLC_HEIST_BIOLAB_PREP_HACKING_SOUNDS')
        Effects.ScreenFlash('fail')

        local reason = response and response.reason
        notify('error', reason or (clientSucceeded and 'invalid_request' or 'lockpick_failed'), itemLabel(response))
    end

    if response and response.itemBroke then
        notify('error', 'lockpick_broke', itemLabel(response))
    end

    if response and (response.policeAlerted or response.alerted) then
        notify('warning', 'police_alerted')
    end

    local alarm
    if response and response.alarm ~= nil then
        alarm = response.alarm == true
    elseif not (response and response.granted) then

        local chance = tonumber(cfg.alarmChance) or 0
        alarm = chance > 0 and math.random() < chance
    end

    if alarm then
        Effects.ScreenFlash('alert')
        Effects.HonkAlarm(vehicle, cfg.alarmDurationMs)
    end
end

local function attempt(vehicle, ctx)
    local cfg = Config.Lockpick

    if not NetworkGetEntityIsNetworked(vehicle) then
        notify('error', 'invalid_request')
        return false
    end

    local netId = NetworkGetNetworkIdFromEntity(vehicle)
    if not netId or netId == 0 then
        notify('error', 'invalid_request')
        return false
    end

    local plate = normalisePlate(GetVehicleNumberPlateText(vehicle))

    local response = lib.callback.await('nexdev_vehkeys:sv:beginAttempt', false, 'lockpick', netId, {
        plate = plate,
        class = GetVehicleClass(vehicle),
        model = GetEntityModel(vehicle) & 0xFFFFFFFF,
    })

    if type(response) ~= 'table' or not response.ok then

        notify('error', (type(response) == 'table' and response.reason) or 'invalid_request', itemLabel(response))
        return false
    end

    if type(response.token) ~= 'string' or type(response.game) ~= 'table' then

        lib.print.error('lockpick: beginAttempt returned ok without a usable token/game config')
        notify('error', 'invalid_request')
        return false
    end

    ctx.token = response.token
    attemptsByPlate[plate] = (attemptsByPlate[plate] or 0) + 1

    local timeLimit = tonumber(response.game.timeLimitMs) or 30000
    ctx.maxDistance = tonumber(Config.Security.maxDistance) or 6.0
    ctx.deadline = GetGameTimer() + (tonumber(response.maxDuration) or (timeLimit + WATCHDOG_GRACE_MS)) + WATCHDOG_GRACE_MS

    local anim = cfg.animation or {}
    Effects.PlayAnim(anim.dict or 'veh@break_in@0h@p_m_one@', anim.clip or 'low_force_entry_ds', anim.flag, -1)

    if anim.prop and anim.prop.model then
        Effects.AttachProp(anim.prop.model, anim.prop.bone, anim.prop.pos, anim.prop.rot)
    end

    local positioningMs = tonumber(cfg.positioningMs) or DEFAULT_POSITIONING_MS
    if positioningMs > 0 and not positioningBeat(positioningMs) then
        ctx.cancelledEarly = true
        return false
    end

    if not Effects.IsAnimPlaying() then
        Effects.PlayAnim(anim.dict or 'veh@break_in@0h@p_m_one@', anim.clip or 'low_force_entry_ds', anim.flag, -1)
    end

    local startedAt = GetGameTimer()
    startWatchdog(ctx)

    local success, rawStats, failureKey = runMinigame(response.token, response.game)

    ctx.done = true
    closeNui('done')

    local stats = sanitiseStats(rawStats, GetGameTimer() - startedAt)

    if ctx.aborted then
        success = false
        ctx.failureKey = ctx.aborted
    elseif failureKey then
        ctx.failureKey = failureKey
    end

    ctx.stats = stats
    ctx.clientSucceeded = success

    local result = lib.callback.await('nexdev_vehkeys:sv:finishAttempt', false, response.token, success, stats)
    ctx.finished = true

    if type(result) ~= 'table' then
        notify('error', 'invalid_request')
        return false
    end

    if ctx.failureKey and not result.granted then

        result.reason = ctx.failureKey
    end

    presentOutcome(vehicle, result, success)

    if result.granted then
        attemptsByPlate[plate] = nil
    end

    return result.granted == true
end

function Lockpick.IsBusy()
    return busy
end

function Lockpick.CanStart(vehicle)
    return precheck(vehicle)
end

function Lockpick.Start(vehicle)
    local ok, reason, reasonArg = precheck(vehicle)
    if not ok then
        notify('error', reason or 'invalid_request', reasonArg)
        return false
    end

    busy = true

    local ctx = {
        vehicle = vehicle,
        done = false,
        maxDistance = tonumber(Config.Security.maxDistance) or 6.0,
        deadline = GetGameTimer() + 120000,
    }

    local pcallOk, result = pcall(attempt, vehicle, ctx)

    ctx.done = true
    Effects.StopAnim()
    Effects.DetachProp()
    closeNui('done')

    if ctx.token and not ctx.finished then
        local stats = ctx.stats or sanitiseStats(nil, 0)
        pcall(lib.callback.await, 'nexdev_vehkeys:sv:finishAttempt', false, ctx.token, false, stats)
    end

    if not pcallOk then
        lib.print.error(('lockpick: attempt failed - %s'):format(tostring(result)))
        notify('error', 'invalid_request')
        result = false
    end

    if ctx.cancelledEarly then
        notify('inform', 'attempt_cancelled')
    end

    local cfg = Config.Lockpick
    local cooldown = result and (tonumber(cfg.cooldownMs) or 0) or (tonumber(cfg.failCooldownMs) or 0)
    cooldownUntil = GetGameTimer() + cooldown

    busy = false

    return result == true
end
