local VehKeys = {}
_G.VehKeys = VehKeys

local RESOURCE <const> = 'nexdev_vehkeys'
local DRIVER_SEAT <const> = -1

local CLASS_CYCLE <const> = 13

local IDLE_SLEEP <const> = 750
local NEAR_SLEEP <const> = 250
local BLOCKED_SLEEP <const> = 1500

local SEARCH_PADDING <const> = 3.0

local SCAN_REUSE_DISTANCE <const> = 0.5

local SCAN_REUSE_MAX_AGE <const> = 2000

local cache = _G.cache

local GetEntityCoords = GetEntityCoords
local DoesEntityExist = DoesEntityExist
local GetEntityModel = GetEntityModel
local GetVehicleClass = GetVehicleClass
local GetVehicleDoorLockStatus = GetVehicleDoorLockStatus
local GetIsVehicleEngineRunning = GetIsVehicleEngineRunning
local GetPedBoneCoords = GetPedBoneCoords
local IsPedDeadOrDying = IsPedDeadOrDying
local Entity = Entity

local running = true
local busy = false
local targetRegistered = false
local keybinds = {}
local blips = {}
local promptVehicle, promptAction
local settings = {}

local lastScanCoords, lastScanVehicle
local lastScanAt = 0

local function conf(path, default)
    local node = Config
    for key in path:gmatch('[^%.]+') do
        if type(node) ~= 'table' then return default end
        node = node[key]
    end
    if node == nil then return default end
    return node
end

pcall(function()
    lib.locale(type(Config) == 'table' and Config.Locale or nil)
end)

local function L(key, fallback, ...)
    local ok, str = pcall(locale, key, ...)
    if ok and type(str) == 'string' and str ~= key and str ~= '' then return str end
    if select('#', ...) > 0 then
        local formatted, out = pcall(string.format, fallback, ...)
        if formatted then return out end
    end
    return fallback
end

local function notify(description, kind)
    lib.notify({
        id = 'nexdev_vehkeys_interact',
        description = description,
        type = kind or 'inform',
        position = settings.notifyPosition,
    })
end

local function dbgPrint(message, ...)
    if not conf('Debug', false) then return end
    local ok, formatted = pcall(string.format, message, ...)
    lib.print.debug(ok and formatted or message)
end

local function resolveSettings()
    local interaction = conf('Interaction', nil)
    if type(interaction) ~= 'table' then interaction = {} end

    settings = {
        key = type(interaction.key) == 'string' and interaction.key ~= '' and interaction.key or 'E',
        openKey = type(interaction.openKey) == 'string' and interaction.openKey ~= '' and interaction.openKey or nil,

        lockKey = type(interaction.lockKey) == 'string' and interaction.lockKey ~= '' and interaction.lockKey or nil,
        lockDistance = tonumber(interaction.lockDistance) or 8.0,
        lockFeedback = interaction.lockFeedback ~= false,

        maxDistance = tonumber(interaction.maxDistance) or 2.5,
        requireLineOfSight = interaction.requireLineOfSight == true,

        lockpickFromInsideVehicle = interaction.allowFromInsideVehicle == true,
        showTextUI = interaction.showTextUI ~= false,
        textUIPosition = type(interaction.textUIPosition) == 'string' and interaction.textUIPosition or 'left-center',
        useOxTarget = interaction.useOxTarget == true,
        targetLabel = type(interaction.targetLabel) == 'string' and interaction.targetLabel ~= '' and interaction.targetLabel or nil,

        notifyPosition = conf('NotifyPosition', 'top'),
        lockpickEnabled = conf('Lockpick.enabled', true) ~= false,
        hotwireEnabled = conf('Hotwire.enabled', true) ~= false,
        lockedOnly = conf('Lockpick.allowedOnLockedOnly', true) ~= false,
        hotwireDriverOnly = conf('Hotwire.mustBeInDriverSeat', true) ~= false,
        hotwireNeedsUnlocked = conf('Hotwire.requiresUnlockedFirst', true) ~= false,

        hotwireFromSeat = conf('Hotwire.allowFromDriverSeat', true) ~= false,
    }

    if settings.maxDistance <= 0 or settings.maxDistance > 15.0 then
        settings.maxDistance = 2.5
    end

    if settings.lockDistance <= 0 or settings.lockDistance > 30.0 then
        settings.lockDistance = 8.0
    end
end

local function listContains(list, value)
    if type(list) ~= 'table' then return false end
    if list[value] == true then return true end
    for i = 1, #list do
        if list[i] == value then return true end
    end
    return false
end

local function modelListed(list, model)
    if type(list) ~= 'table' then return false end

    local wanted = math.tointeger(model)
    if not wanted then return false end
    wanted = wanted & 0xFFFFFFFF

    for key, value in pairs(list) do
        local entry
        if type(value) == 'string' or type(value) == 'number' then
            entry = value
        else
            entry = key
        end

        if type(entry) == 'string' then
            if (joaat(entry) & 0xFFFFFFFF) == wanted then return true end
        elseif type(entry) == 'number' then
            local hash = math.tointeger(entry)
            if hash and (hash & 0xFFFFFFFF) == wanted then return true end
        end
    end

    return false
end

local function lockpickAllowed(vehicle)
    if not settings.lockpickEnabled then return false end

    local model = GetEntityModel(vehicle) & 0xFFFFFFFF

    if conf('Lockpick.whitelistOnly', false) == true then
        return modelListed(conf('Lockpick.whitelistedModels', nil), model)
    end

    if modelListed(conf('Lockpick.blacklistedModels', nil), model) then return false end
    if listContains(conf('Lockpick.blacklistedVehicleClasses', nil), GetVehicleClass(vehicle)) then return false end

    return true
end

local function isLocked(vehicle)
    return Utils.isLockedState(GetVehicleDoorLockStatus(vehicle))
end

local function isHotwired(vehicle)
    local ok, value = pcall(function() return Entity(vehicle).state.nexHotwired end)
    return ok and value == true
end

local function hasKey(vehicle)
    if type(Keys) ~= 'table' or type(Keys.HasForVehicle) ~= 'function' then return false end
    return Keys.HasForVehicle(vehicle)
end

local function doorDistance(vehicle, pedCoords)
    return Utils.doorDistance(vehicle, pedCoords)
end

local function hasLineOfSight(ped, vehicle)
    local from = GetPedBoneCoords(ped, 31086, 0.0, 0.0, 0.0)
    local to = GetEntityCoords(vehicle)

    local handle = StartExpensiveSynchronousShapeTestLosProbe(
        from.x, from.y, from.z,
        to.x, to.y, to.z,
        1 + 16, ped, 4
    )

    local _, hit, _, _, entityHit = GetShapeTestResult(handle)
    if not hit or hit == 0 then return true end

    return entityHit == vehicle or entityHit == 0
end

local function canStart(action, vehicle, ped)
    local handler = action == 'lockpick' and _G.Lockpick or action == 'hotwire' and _G.Hotwire or nil

    if type(handler) == 'table' and type(handler.CanStart) == 'function' then
        return handler.CanStart(vehicle) == true
    end

    if action == 'lockpick' and not lockpickAllowed(vehicle) then return false end
    if settings.requireLineOfSight and ped and not hasLineOfSight(ped, vehicle) then return false end

    return true
end

local function resolveInside(vehicle)

    if not settings.hotwireFromSeat then return nil end
    if not settings.hotwireEnabled then return nil end
    if cache.seat ~= DRIVER_SEAT then return nil end
    if hasKey(vehicle) then return nil end
    if isHotwired(vehicle) then return nil end
    if GetVehicleClass(vehicle) == CLASS_CYCLE then return nil end

    if not canStart('hotwire', vehicle, nil) then return nil end

    return 'hotwire'
end

local function resolveOutside(vehicle, ped)
    if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) then return nil end
    if GetVehicleClass(vehicle) == CLASS_CYCLE then return nil end
    if hasKey(vehicle) then return nil end

    local hotwireFromOutside = settings.hotwireEnabled
        and not settings.hotwireDriverOnly
        and not isHotwired(vehicle)
        and not GetIsVehicleEngineRunning(vehicle)

    if isLocked(vehicle) then

        if settings.lockpickEnabled and canStart('lockpick', vehicle, ped) then return 'lockpick' end

        if hotwireFromOutside and not settings.hotwireNeedsUnlocked and canStart('hotwire', vehicle, ped) then
            return 'hotwire'
        end

        return nil
    end

    if hotwireFromOutside and canStart('hotwire', vehicle, ped) then
        return 'hotwire'
    end

    if settings.lockpickEnabled and not settings.lockedOnly and canStart('lockpick', vehicle, ped) then
        return 'lockpick'
    end

    return nil
end

local textUIShown = false

local function hidePrompt()
    if not promptVehicle and not promptAction and not textUIShown then return end

    promptVehicle, promptAction = nil, nil

    if textUIShown then
        textUIShown = false
        if lib.isTextUIOpen() then lib.hideTextUI() end
    end
end

local function showPrompt(vehicle, action)

    if promptVehicle == vehicle and promptAction == action then return end

    promptVehicle, promptAction = vehicle, action
    if not settings.showTextUI then return end

    local label, icon
    if action == 'lockpick' then
        label = L('textui_lockpick', '[%s] Lockpick door', settings.key)
        icon = 'unlock-keyhole'
    else

        label = L('textui_hotwire', '[%s] Hotwire ignition', settings.openKey or settings.key)
        icon = 'bolt'
    end

    textUIShown = true
    lib.showTextUI(label, {
        position = settings.textUIPosition,
        icon = icon,
    })
end

local function scan()
    if busy then return nil, nil, BLOCKED_SLEEP end
    if type(NUI) == 'table' and NUI.IsOpen and NUI.IsOpen() then return nil, nil, BLOCKED_SLEEP end

    local ped = cache.ped
    if not ped or ped == 0 then return nil, nil, BLOCKED_SLEEP end
    if IsPedDeadOrDying(ped, true) then return nil, nil, BLOCKED_SLEEP end

    local vehicle = cache.vehicle
    if vehicle and vehicle ~= 0 then
        if not DoesEntityExist(vehicle) then return nil, nil, IDLE_SLEEP end

        local action = resolveInside(vehicle)
        if action then return vehicle, action, IDLE_SLEEP end

        if not settings.lockpickFromInsideVehicle then return nil, nil, IDLE_SLEEP end

    end

    if targetRegistered then return nil, nil, IDLE_SLEEP end

    local pedCoords = GetEntityCoords(ped)

    local closest, closestCoords

    local now = GetGameTimer()

    if lastScanVehicle
        and lastScanCoords
        and now - lastScanAt < SCAN_REUSE_MAX_AGE
        and #(pedCoords - lastScanCoords) < SCAN_REUSE_DISTANCE
        and DoesEntityExist(lastScanVehicle)
    then
        closest = lastScanVehicle
    else
        closest, closestCoords = lib.getClosestVehicle(pedCoords, settings.maxDistance + SEARCH_PADDING, false)
        lastScanCoords = pedCoords
        lastScanAt = now
        lastScanVehicle = (closest and closest ~= 0 and DoesEntityExist(closest)) and closest or nil
    end

    if not closest or closest == 0 or not DoesEntityExist(closest) then
        lastScanVehicle = nil
        return nil, nil, IDLE_SLEEP
    end

    if type(closestCoords) == 'vector3' and #(pedCoords - closestCoords) > settings.maxDistance + SEARCH_PADDING then
        lastScanVehicle = nil
        return nil, nil, IDLE_SLEEP
    end

    if doorDistance(closest, pedCoords) > settings.maxDistance then

        return nil, nil, NEAR_SLEEP
    end

    local action = resolveOutside(closest, ped)
    if not action then return nil, nil, NEAR_SLEEP end

    return closest, action, NEAR_SLEEP
end

local function tick()
    local vehicle, action, sleep = scan()

    if vehicle and action then
        showPrompt(vehicle, action)
    else
        hidePrompt()
    end

    return sleep or IDLE_SLEEP
end

local function dispatch(vehicle, action)
    if busy then return false end
    if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) then return false end

    local handler = action == 'lockpick' and _G.Lockpick or action == 'hotwire' and _G.Hotwire or nil
    if type(handler) ~= 'table' or type(handler.Start) ~= 'function' then
        lib.print.error(('dispatch: no handler available for "%s"'):format(tostring(action)))
        return false
    end

    busy = true
    hidePrompt()

    CreateThread(function()
        local ok, err = pcall(handler.Start, vehicle)

        if not ok then
            lib.print.error(('%s handler failed: %s'):format(action, tostring(err)))

            if type(NUI) == 'table' and NUI.ForceClose then NUI.ForceClose('cancel') end
            notify(L('generic_error', 'Something went wrong.'), 'error')
        end

        busy = false
        tick()
    end)

    return true
end

VehKeys.Dispatch = dispatch

local function interact()
    if busy then return end
    if type(NUI) == 'table' and NUI.IsOpen and NUI.IsOpen() then return end

    local vehicle, action = promptVehicle, promptAction

    if not vehicle or not action then
        vehicle, action = scan()
    end

    if not vehicle or not action then return end

    dispatch(vehicle, action)
end

VehKeys.Interact = interact

--[[
    Lock / unlock, bound to Config.Interaction.lockKey.

    Picks the vehicle you are sitting in, otherwise the nearest one within fob
    range that you actually hold keys for — not simply the nearest vehicle,
    which would fail every time a stranger's car happened to be closer.
]]
local function findLockTarget()
    local ped = cache.ped
    if not ped or ped == 0 then return nil end

    local current = cache.vehicle
    if current and current ~= 0 and DoesEntityExist(current) then return current end

    local coords = GetEntityCoords(ped)
    local best, bestDistance

    for _, vehicle in ipairs(GetGamePool('CVehicle')) do
        if DoesEntityExist(vehicle) then
            local distance = #(coords - GetEntityCoords(vehicle))
            if distance <= settings.lockDistance
                and (not bestDistance or distance < bestDistance)
                and hasKey(vehicle)
            then
                best, bestDistance = vehicle, distance
            end
        end
    end

    return best
end

--- The fob press itself: hand animation plus the keys prop. On foot only —
--- nobody waves a fob about from the driver seat.
local function playFobAnimation()
    if cache.vehicle then return end

    local anim = conf('Interaction.lockAnimation', nil)
    if type(anim) ~= 'table' then return end
    if type(Effects) ~= 'table' or type(Effects.PlayAnim) ~= 'function' then return end

    local dict = type(anim.dict) == 'string' and anim.dict or nil
    local clip = type(anim.clip) == 'string' and anim.clip or nil
    if not dict or not clip then return end

    CreateThread(function()
        if not Effects.PlayAnim(dict, clip, anim.flag or 48, -1) then return end

        local prop = anim.prop
        if type(prop) == 'table' and prop.model then
            Effects.AttachProp(prop.model, prop.bone, prop.pos, prop.rot)
        end

        Wait(tonumber(anim.durationMs) or 900)

        -- If a minigame started meanwhile it now owns the ped's animation and
        -- props. Effects.DetachProp clears *all* props, so bail and let the
        -- minigame's own teardown sweep up the key prop with its own.
        if busy then return end

        Effects.StopAnim()
        Effects.DetachProp()
    end)
end

local function lockFeedback(vehicle, locked)
    if not settings.lockFeedback then return end
    if not vehicle or not DoesEntityExist(vehicle) then return end

    -- The chirp, positioned on the car so it fades with distance.
    if type(Effects) == 'table' and type(Effects.SoundFromEntity) == 'function' then
        Effects.SoundFromEntity(
            vehicle,
            conf('Interaction.lockSound', 'Remote_Control_Fob'),
            conf('Interaction.lockSoundSet', 'PI_Menu_Sounds')
        )
    end

    CreateThread(function()
        -- Two flashes to lock, one to unlock, the way a fob reads.
        local flashes = locked and 2 or 1
        for i = 1, flashes do
            SetVehicleLights(vehicle, 2)
            Wait(140)
            SetVehicleLights(vehicle, 0)
            if i < flashes then Wait(120) end
        end
    end)
end

local lockBusy = false

local function toggleLock()
    if lockBusy then return end

    -- A minigame owns the ped's animation and props; do not stomp on it.
    if busy then return end
    if type(NUI) == 'table' and NUI.IsOpen and NUI.IsOpen() then return end

    local vehicle = findLockTarget()
    if not vehicle then
        notify(L('no_vehicle_nearby', 'No vehicle nearby.'), 'error')
        return
    end

    if not hasKey(vehicle) then
        notify(L('no_keys', "You don't have keys for this vehicle."), 'error')
        return
    end

    local netId = VehToNet(vehicle)
    if not netId or netId == 0 then
        notify(L('no_vehicle_nearby', 'No vehicle nearby.'), 'error')
        return
    end

    lockBusy = true

    -- Fired before the round trip so the press feels immediate. If the server
    -- refuses, the player pressed the fob and nothing happened — which reads
    -- correctly anyway.
    if settings.lockFeedback then playFobAnimation() end

    local ok, result = pcall(lib.callback.await, 'nexdev_vehkeys:sv:setLock', false, netId, nil)

    lockBusy = false

    if not ok or type(result) ~= 'table' or result.ok ~= true then
        local reason = type(result) == 'table' and result.reason or 'generic_error'
        notify(L(reason, 'Something went wrong.'), 'error')
        return
    end

    lockFeedback(vehicle, result.locked == true)

    notify(
        result.locked and L('vehicle_locked', 'Vehicle locked.') or L('vehicle_unlocked', 'Vehicle unlocked.'),
        'success'
    )
end

VehKeys.ToggleLock = toggleLock

local function registerKeybinds()
    keybinds[#keybinds + 1] = lib.addKeybind({
        name = 'nexdev_vehkeys_interact',
        description = L('keybind_interact', 'Interact with a vehicle lock / ignition'),
        defaultKey = settings.key,
        onPressed = function()
            interact()
        end,
    })

    if settings.openKey and settings.openKey ~= settings.key then
        keybinds[#keybinds + 1] = lib.addKeybind({
            name = 'nexdev_vehkeys_interact_alt',
            description = L('keybind_interact_alt', 'Interact with a vehicle lock / ignition (alternate)'),
            defaultKey = settings.openKey,
            onPressed = function()
                interact()
            end,
        })
    end

    if settings.lockKey then
        keybinds[#keybinds + 1] = lib.addKeybind({
            name = 'nexdev_vehkeys_lock',
            description = L('keybind_lock', 'Lock or unlock your vehicle'),
            defaultKey = settings.lockKey,
            onPressed = function()
                toggleLock()
            end,
        })
    end
end

local TARGET_OPTIONS <const> = { 'nexdev_vehkeys:lockpick', 'nexdev_vehkeys:hotwire' }

local function registerTarget()
    if not settings.useOxTarget then return end
    if GetResourceState('ox_target') ~= 'started' then
        dbgPrint('useOxTarget is on but ox_target is not started; falling back to the proximity prompt')
        return
    end

    local ok, err = pcall(function()
        exports.ox_target:addGlobalVehicle({
            {
                name = TARGET_OPTIONS[1],
                label = settings.targetLabel or L('target_lockpick', 'Lockpick door'),
                icon = 'fa-solid fa-unlock-keyhole',
                bones = { 'door_dside_f' },
                distance = settings.maxDistance,
                canInteract = function(entity)
                    if busy then return false end
                    if type(NUI) == 'table' and NUI.IsOpen and NUI.IsOpen() then return false end

                    if cache.vehicle and not settings.lockpickFromInsideVehicle then return false end

                    if cache.vehicle and entity == cache.vehicle then return false end

                    return resolveOutside(entity, nil) == 'lockpick'
                end,
                onSelect = function(data)
                    dispatch(data and data.entity, 'lockpick')
                end,
            },
            {
                name = TARGET_OPTIONS[2],
                label = L('target_hotwire', 'Hotwire ignition'),
                icon = 'fa-solid fa-bolt',
                bones = { 'door_dside_f' },
                distance = settings.maxDistance,
                canInteract = function(entity)
                    if busy then return false end
                    if type(NUI) == 'table' and NUI.IsOpen and NUI.IsOpen() then return false end
                    if cache.vehicle then return false end

                    return resolveOutside(entity, nil) == 'hotwire'
                end,
                onSelect = function(data)
                    dispatch(data and data.entity, 'hotwire')
                end,
            },
        })
    end)

    if not ok then
        lib.print.error(('ox_target registration failed: %s'):format(tostring(err)))
        return
    end

    targetRegistered = true
end

local function removeTarget()
    if not targetRegistered then return end
    targetRegistered = false
    pcall(function()
        exports.ox_target:removeGlobalVehicle(TARGET_OPTIONS)
    end)
end

function VehKeys.TrackBlip(blip)
    if not blip or blip == 0 then return blip end
    blips[#blips + 1] = blip
    return blip
end

function VehKeys.ReleaseBlip(blip)
    for i = #blips, 1, -1 do
        if blips[i] == blip then
            table.remove(blips, i)
            break
        end
    end
    if blip and blip ~= 0 and DoesBlipExist(blip) then RemoveBlip(blip) end
end

local function clearBlips()
    for i = 1, #blips do
        local blip = blips[i]
        if blip and blip ~= 0 and DoesBlipExist(blip) then RemoveBlip(blip) end
    end
    blips = {}
end

function VehKeys.IsBusy()
    return busy
end

function VehKeys.SetBusy(state)
    busy = state == true
    if busy then hidePrompt() end
end

function VehKeys.Refresh()
    if not running then return end
    tick()
end

function VehKeys.GetPrompt()
    return promptVehicle, promptAction
end

resolveSettings()

CreateThread(function()
    registerKeybinds()
    registerTarget()

    while running do
        local ok, sleep = pcall(tick)
        if not ok then
            lib.print.error(('interaction tick failed: %s'):format(tostring(sleep)))
            sleep = BLOCKED_SLEEP
        end
        Wait(sleep or IDLE_SLEEP)
    end
end)

lib.onCache('vehicle', function()
    if not running then return end

    lastScanCoords, lastScanVehicle = nil, nil

    SetTimeout(0, function()
        if running then tick() end
    end)
end)

lib.onCache('seat', function()
    if not running then return end
    if not cache.vehicle then return end
    tick()
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= RESOURCE then return end

    running = false
    busy = false

    if lib.isTextUIOpen() then lib.hideTextUI() end

    if type(NUI) == 'table' and NUI.ForceClose then
        pcall(NUI.ForceClose, 'cancel')
    end

    SetNuiFocus(false, false)
    SetNuiFocusKeepInput(false)

    for i = 1, #keybinds do
        local bind = keybinds[i]
        if type(bind) == 'table' and type(bind.disable) == 'function' then
            pcall(bind.disable, bind, true)
        end
    end

    removeTarget()
    clearBlips()
end)
