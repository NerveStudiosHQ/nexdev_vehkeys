local NUI = {}
_G.NUI = NUI

local RESOURCE <const> = 'nexdev_vehkeys'

local TIMEOUT_GRACE <const> = 15000

local DEFAULT_TIME_LIMIT <const> = 30000

local MAX_TIMEOUT <const> = 180000

local VALID_GAMES <const> = { lockpick = true, hotwire = true }
local VALID_REASONS <const> = { cancel = true, timeout = true, done = true }

local pending = nil
local sequence = 0
local hasFocus = false
local openGame = nil
local uiReady = false
local lastOpenMessage = nil

local function conf(path, default)
    local node = Config
    for key in path:gmatch('[^%.]+') do
        if type(node) ~= 'table' then return default end
        node = node[key]
    end
    if node == nil then return default end
    return node
end

local function L(key, fallback)
    local ok, str = pcall(locale, key)
    if ok and type(str) == 'string' and str ~= key and str ~= '' then return str end
    return fallback
end

local function isHexToken(token)
    return type(token) == 'string' and #token == 32 and token:match('^%x+$') ~= nil
end

local function clampNumber(value, min, max, default)
    local number = tonumber(value)

    if not number or number ~= number then return default end
    if number < min then return min end
    if number > max then return max end
    return number
end

local function setFocus(state)
    if hasFocus == state then return end
    hasFocus = state
    SetNuiFocus(state, state)

    SetNuiFocusKeepInput(false)
end

local STRINGS <const> = {
    { 'ui_lockpick_title',       'LOCKPICK' },
    { 'ui_lockpick_subtitle',    'Set every pin inside the sweet spot' },
    { 'ui_lockpick_hint',        'SPACE or LMB to set a pin' },
    { 'ui_lockpick_jammed',      'Pick slipped - reset the tension' },
    { 'ui_hotwire_title',        'HOTWIRE' },
    { 'ui_hotwire_subtitle',     'Repeat the wire sequence in order' },
    { 'ui_hotwire_hint',         'Click a node or press its key' },
    { 'ui_hotwire_hint_preview', 'Trace the current - memorise the wire path' },
    { 'ui_time',                 'TIME' },
    { 'ui_mistakes',             'MISTAKES' },
    { 'ui_pins',                 'PINS' },
    { 'ui_sequence',             'SEQUENCE' },
    { 'ui_progress',             'PROGRESS' },
    { 'ui_success',              'SUCCESS' },
    { 'ui_failed',               'FAILED' },
    { 'ui_cancel',               'Cancel' },
    { 'ui_esc_to_cancel',        'ESC to abort' },
}

function NUI.BuildUi()
    local accent = conf('UI.accentColor', nil)

    return {
        showTimer = conf('UI.showTimer', true) ~= false,
        showMistakes = conf('UI.showMistakes', true) ~= false,
        allowEscToCancel = conf('UI.allowEscToCancel', true) ~= false,
        blurBackground = conf('UI.blurBackground', false) == true,
        soundEnabled = conf('UI.soundEnabled', true) ~= false,
        accent = type(accent) == 'string' and accent ~= '' and accent or nil,
    }
end

function NUI.BuildLocale()
    local payload = {}

    for i = 1, #STRINGS do
        local entry = STRINGS[i]
        payload[entry[1]] = L(entry[1], entry[2])
    end

    -- Kept nested for anything still reading it here; the interface prefers
    -- the top-level `ui` field that NUI.Open sends alongside the locale.
    payload.ui = NUI.BuildUi()

    return payload
end

function NUI.Open(game, token, gameConfig, localeTable)
    if not VALID_GAMES[game] then
        lib.print.error(('NUI.Open: unknown game "%s"'):format(tostring(game)))
        return false
    end
    if not isHexToken(token) then
        lib.print.error('NUI.Open: refused a malformed token')
        return false
    end
    if type(gameConfig) ~= 'table' then
        lib.print.error('NUI.Open: gameConfig must be a table')
        return false
    end

    openGame = game
    lastOpenMessage = {
        action = 'open',
        data = {
            game = game,
            token = token,
            config = gameConfig,
            locale = type(localeTable) == 'table' and localeTable or NUI.BuildLocale(),
            ui = NUI.BuildUi(),
        },
    }

    setFocus(true)
    SendNUIMessage(lastOpenMessage)
    return true
end

function NUI.Close(reason)
    local safeReason = VALID_REASONS[reason] and reason or 'done'

    if openGame then
        openGame = nil
        lastOpenMessage = nil
        SendNUIMessage({ action = 'close', data = { reason = safeReason } })
    end

    setFocus(false)
end

function NUI.IsOpen()
    return openGame ~= nil or pending ~= nil
end

function NUI.IsReady()
    return uiReady
end

local function settle(id, value, reason)
    local request = pending
    if not request or request.id ~= id then return false end

    pending = nil
    NUI.Close(reason)
    request.promise:resolve(value)
    return true
end

local function settleByToken(token, value, reason)
    local request = pending
    if not request then return false end
    if request.token ~= token then return false end
    return settle(request.id, value, reason)
end

function NUI.ForceClose(reason)
    local request = pending
    if request then
        settle(request.id, nil, reason or 'cancel')
    else
        NUI.Close(reason or 'cancel')
    end
end

function NUI.Await(game, token, gameConfig, localeTable)

    if pending then
        lib.print.warn('NUI.Await: refused, a minigame is already pending')
        return nil
    end

    sequence += 1
    local id = sequence
    local request = {
        id = id,
        token = token,
        game = game,
        promise = promise.new(),
        startedAt = GetGameTimer(),
    }

    pending = request

    if not NUI.Open(game, token, gameConfig, localeTable) then
        pending = nil
        setFocus(false)
        return nil
    end

    local limit = clampNumber(gameConfig.timeLimitMs, 1000, MAX_TIMEOUT, DEFAULT_TIME_LIMIT) + TIMEOUT_GRACE
    if limit > MAX_TIMEOUT then limit = MAX_TIMEOUT end

    SetTimeout(limit, function()

        if settle(id, nil, 'timeout') then
            lib.print.warn(('NUI.Await: "%s" timed out after %dms'):format(tostring(game), limit))
        end
    end)

    return Citizen.Await(request.promise)
end

RegisterNUICallback('nuiReady', function(_, cb)
    cb(true)

    uiReady = true

    if pending and lastOpenMessage then
        SendNUIMessage(lastOpenMessage)
    end
end)

RegisterNUICallback('nuiFinish', function(data, cb)

    cb(true)

    if type(data) ~= 'table' then return end

    local token = data.token
    if type(token) ~= 'string' then return end

    local success = data.success
    if type(success) ~= 'boolean' then return end

    local stats = data.stats
    if type(stats) ~= 'table' then return end

    settleByToken(token, {
        success = success,
        stats = {
            durationMs = math.floor(clampNumber(stats.durationMs, 0, MAX_TIMEOUT, 0)),
            mistakes = math.floor(clampNumber(stats.mistakes, 0, 999, 0)),
            progress = clampNumber(stats.progress, 0, 1, 0),
        },
    }, 'done')
end)

RegisterNUICallback('nuiCancel', function(data, cb)
    cb(true)

    if type(data) ~= 'table' then return end

    local token = data.token
    if type(token) ~= 'string' then return end

    settleByToken(token, nil, 'cancel')
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= RESOURCE then return end

    local request = pending
    if request then
        pending = nil

        pcall(function() request.promise:resolve(nil) end)
    end

    openGame = nil
    lastOpenMessage = nil
    uiReady = false
    SetNuiFocus(false, false)
    SetNuiFocusKeepInput(false)
    hasFocus = false
end)
