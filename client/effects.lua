Effects = {}

local cache = _G.cache

local DoesEntityExist = DoesEntityExist
local GetEntityCoords = GetEntityCoords
local GetGameTimer = GetGameTimer
local HasAnimDictLoaded = HasAnimDictLoaded
local HasModelLoaded = HasModelLoaded
local NetworkHasControlOfEntity = NetworkHasControlOfEntity
local NetworkRequestControlOfEntity = NetworkRequestControlOfEntity
local GetIsVehicleEngineRunning = GetIsVehicleEngineRunning
local SetVehicleEngineOn = SetVehicleEngineOn
local SetVehicleNeedsToBeHotwired = SetVehicleNeedsToBeHotwired

local ANIM_TIMEOUT_MS = 5000
local MODEL_TIMEOUT_MS = 5000

local CONTROL_TIMEOUT_MS = 800

local activeAnim

local activeProps = {}

local activeFx = {}

local stallGeneration = {}
local stallCounter = 0

local function resolveModel(model)
    local t = type(model)
    if t == 'string' then
        return joaat(model) & 0xFFFFFFFF
    elseif t == 'number' then
        return math.tointeger(model) and (math.tointeger(model) & 0xFFFFFFFF) or nil
    end
    return nil
end

local function xyz(v)
    if type(v) ~= 'table' and type(v) ~= 'vector3' then return 0.0, 0.0, 0.0 end
    local x = v.x or v[1] or 0.0
    local y = v.y or v[2] or 0.0
    local z = v.z or v[3] or 0.0
    return x + 0.0, y + 0.0, z + 0.0
end

local function resolveBone(ped, bone)
    if type(bone) == 'string' then
        local idx = GetEntityBoneIndexByName(ped, bone)

        if idx and idx ~= -1 then return idx end
        return GetPedBoneIndex(ped, 28422)
    end
    return GetPedBoneIndex(ped, bone or 28422)
end

local function ensureControl(entity)
    if not DoesEntityExist(entity) then return false end
    if NetworkHasControlOfEntity(entity) then return true end

    local deadline = GetGameTimer() + CONTROL_TIMEOUT_MS
    repeat
        NetworkRequestControlOfEntity(entity)
        if not DoesEntityExist(entity) then return false end
        if NetworkHasControlOfEntity(entity) then return true end
        Wait(50)
    until GetGameTimer() > deadline

    return DoesEntityExist(entity) and NetworkHasControlOfEntity(entity)
end

local function soundsEnabled()
    local ui = Config and Config.UI
    return not (ui and ui.soundEnabled == false)
end

local function screenEffectsEnabled()
    local ui = Config and Config.UI

    return not (ui and ui.screenEffects == false)
end

function Effects.PlayAnim(dict, clip, flag, duration)
    if type(dict) ~= 'string' or type(clip) ~= 'string' then return false end

    local ped = cache.ped or PlayerPedId()
    if not DoesEntityExist(ped) then return false end

    if not HasAnimDictLoaded(dict) then
        local ok, err = pcall(lib.requestAnimDict, dict, ANIM_TIMEOUT_MS)
        if not ok or not HasAnimDictLoaded(dict) then
            if Config and Config.Debug then
                lib.print.warn(('effects: anim dict "%s" failed to load (%s)'):format(dict, tostring(err)))
            end
            return false
        end
    end

    if activeAnim and (activeAnim.dict ~= dict or activeAnim.clip ~= clip) then
        StopAnimTask(ped, activeAnim.dict, activeAnim.clip, 1.0)
        RemoveAnimDict(activeAnim.dict)
    end

    TaskPlayAnim(ped, dict, clip, 3.0, -8.0, duration or -1, flag or 49, 0.0, false, false, false)
    activeAnim = { dict = dict, clip = clip }

    return true
end

function Effects.StopAnim()
    if not activeAnim then return end

    local ped = cache.ped or PlayerPedId()
    if DoesEntityExist(ped) then
        StopAnimTask(ped, activeAnim.dict, activeAnim.clip, 1.0)
    end

    RemoveAnimDict(activeAnim.dict)
    activeAnim = nil
end

function Effects.IsAnimPlaying()
    if not activeAnim then return false end
    local ped = cache.ped or PlayerPedId()
    if not DoesEntityExist(ped) then return false end
    return IsEntityPlayingAnim(ped, activeAnim.dict, activeAnim.clip, 3)
end

function Effects.AttachProp(model, bone, pos, rot)
    local hash = resolveModel(model)
    if not hash then return nil end

    local ped = cache.ped or PlayerPedId()
    if not DoesEntityExist(ped) then return nil end

    if not HasModelLoaded(hash) then
        local ok, err = pcall(lib.requestModel, hash, MODEL_TIMEOUT_MS)
        if not ok or not HasModelLoaded(hash) then
            if Config and Config.Debug then
                lib.print.warn(('effects: prop model %s failed to load (%s)'):format(tostring(model), tostring(err)))
            end
            return nil
        end
    end

    local coords = GetEntityCoords(ped)
    local object = CreateObject(hash, coords.x, coords.y, coords.z, true, true, false)
    SetModelAsNoLongerNeeded(hash)

    if not DoesEntityExist(object) then return nil end

    local px, py, pz = xyz(pos)
    local rx, ry, rz = xyz(rot)

    AttachEntityToEntity(
        object, ped, resolveBone(ped, bone),
        px, py, pz,
        rx, ry, rz,
        true,
        true,
        false,
        true,
        1,
        true
    )

    activeProps[#activeProps + 1] = object
    return object
end

function Effects.DetachProp()
    for i = #activeProps, 1, -1 do
        local object = activeProps[i]
        if object and DoesEntityExist(object) then
            DetachEntity(object, true, true)
            DeleteEntity(object)
        end
        activeProps[i] = nil
    end
end

function Effects.Sound(name, set)
    if type(name) ~= 'string' or not soundsEnabled() then return end
    PlaySoundFrontend(-1, name, set or 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
end

--- Plays a sound positioned on an entity rather than in the HUD, so it falls
--- off with distance the way a car lock chirp should.
function Effects.SoundFromEntity(entity, name, set)
    if type(name) ~= 'string' then return end
    if not entity or entity == 0 or not DoesEntityExist(entity) then return end
    PlaySoundFromEntity(-1, name, entity, set or 'PI_Menu_Sounds', false, 0)
end

local FLASH_PRESETS = {
    success = { fx = 'SuccessNeutral',        duration = 900 },
    fail    = { fx = 'MinigameTransitionOut', duration = 700, whiteout = true },
    alert   = { fx = 'HeistLocate',           duration = 800 },
}

function Effects.ScreenFlash(kind)
    if not screenEffectsEnabled() then return end

    local preset = FLASH_PRESETS[kind]
    if not preset then return end

    if not AnimpostfxIsRunning(preset.fx) then
        AnimpostfxPlay(preset.fx, preset.duration, false)
        activeFx[preset.fx] = true

        SetTimeout(preset.duration, function()
            AnimpostfxStop(preset.fx)
            activeFx[preset.fx] = nil
        end)
    end

    if preset.whiteout then
        SetFlash(0, 0, 100.0, 400.0, 300.0)
    end
end

local function stopAllScreenFx()
    for fx in pairs(activeFx) do
        AnimpostfxStop(fx)
        activeFx[fx] = nil
    end
end

function Effects.StallEngine(vehicle, durationMs)
    if not vehicle or not DoesEntityExist(vehicle) then return end

    durationMs = tonumber(durationMs) or 3000
    if durationMs <= 0 then return end

    stallCounter = stallCounter + 1
    local generation = stallCounter
    stallGeneration[vehicle] = generation

    CreateThread(function()
        if not ensureControl(vehicle) then

            if stallGeneration[vehicle] == generation then stallGeneration[vehicle] = nil end
            return
        end

        SetVehicleEngineOn(vehicle, false, true, true)
        SetVehicleUndriveable(vehicle, true)

        -- Keeps the ped off GTA's hotwire routine, which would otherwise crank
        -- the ignition on a loop for the whole stall.
        SetVehicleNeedsToBeHotwired(vehicle, false)

        local deadline = GetGameTimer() + durationMs
        while GetGameTimer() < deadline do
            Wait(250)

            if not DoesEntityExist(vehicle) then return end

            if stallGeneration[vehicle] ~= generation then return end

            if GetIsVehicleEngineRunning(vehicle) then
                SetVehicleEngineOn(vehicle, false, true, true)
            end
        end

        if DoesEntityExist(vehicle) and stallGeneration[vehicle] == generation then
            SetVehicleUndriveable(vehicle, false)
            stallGeneration[vehicle] = nil
        end
    end)
end

function Effects.ClearStall(vehicle)
    if not vehicle or stallGeneration[vehicle] == nil then return end
    stallGeneration[vehicle] = nil
    if DoesEntityExist(vehicle) then
        SetVehicleUndriveable(vehicle, false)
    end
end

function Effects.HonkAlarm(vehicle, durationMs)
    if not vehicle or not DoesEntityExist(vehicle) then return end

    durationMs = tonumber(durationMs) or 5000
    if durationMs <= 0 then return end

    CreateThread(function()
        if not ensureControl(vehicle) then return end

        SetVehicleAlarm(vehicle, true)
        StartVehicleAlarm(vehicle)
        StartVehicleHorn(vehicle, durationMs, joaat('HELDDOWN'), false)

        Wait(durationMs)

        if DoesEntityExist(vehicle) then
            SetVehicleAlarmTimeLeft(vehicle, 0)
            SetVehicleAlarm(vehicle, false)
        end
    end)
end

function Effects.ReleaseAll()
    Effects.StopAnim()
    Effects.DetachProp()
    stopAllScreenFx()

    for vehicle in pairs(stallGeneration) do
        stallGeneration[vehicle] = nil
        if DoesEntityExist(vehicle) then
            SetVehicleUndriveable(vehicle, false)
        end
    end
end

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    Effects.ReleaseAll()
end)
