Bridge = Bridge or {}

local RESOURCE_NAME = 'nexdev_vehkeys'

local GetResourceState = GetResourceState
local CreateThread = CreateThread
local Wait = Wait

local function logf(level, msg, ...)
    local text = select('#', ...) > 0 and string.format(msg, ...) or msg

    if lib and lib.print and lib.print[level] then
        lib.print[level](text)
    else
        print(('[%s] [%s] %s'):format(RESOURCE_NAME, level, text))
    end
end

local function debugf(msg, ...)

    if not (Config and Config.Debug) then return end
    logf('debug', msg, ...)
end

Bridge.logf = logf
Bridge.debugf = debugf

local FRAMEWORKS = {
    { name = 'ox',  resource = 'ox_core' },
    { name = 'qbx', resource = 'qbx_core' },
    { name = 'qb',  resource = 'qb-core' },
    { name = 'esx', resource = 'es_extended' },
}

local RESOURCE_OF = {
    ox = 'ox_core',
    qbx = 'qbx_core',
    qb = 'qb-core',
    esx = 'es_extended',
}

local ALIAS = {
    auto = 'auto',
    none = 'standalone',
    standalone = 'standalone',
    ox = 'ox',
    ox_core = 'ox',
    oxcore = 'ox',
    qbx = 'qbx',
    qbx_core = 'qbx',
    qbox = 'qbx',
    qb = 'qb',
    qbcore = 'qb',
    ['qb-core'] = 'qb',
    ['qb_core'] = 'qb',
    esx = 'esx',
    es_extended = 'esx',
    ['es-extended'] = 'esx',
}

local RUNNING = { started = true, starting = true }
local INSTALLED = { started = true, starting = true, stopped = true, stopping = true, uninitialized = true }

Bridge.Name = 'standalone'
Bridge.Resource = nil
Bridge.Resolved = false

local resolvedQueue = {}
local readyState = false
local readyQueue = {}

local function invoke(fn, ...)
    local args = table.pack(...)

    CreateThread(function()
        local ok, err = pcall(fn, table.unpack(args, 1, args.n))
        if not ok then
            logf('error', 'Bridge callback raised an error: %s', tostring(err))
        end
    end)
end

local function stateOf(resource)
    local ok, state = pcall(GetResourceState, resource)
    return ok and state or 'missing'
end

local function overrideName()
    local raw = Config and Config.Framework

    if raw == nil then return 'auto' end

    if type(raw) ~= 'string' then
        logf('error', 'Config.Framework must be a string, got %s — falling back to auto-detect.', type(raw))
        return 'auto'
    end

    local mapped = ALIAS[raw:lower()]

    if not mapped then
        logf('error', "Config.Framework = '%s' is not a recognised value — falling back to auto-detect.", raw)
        return 'auto'
    end

    return mapped
end

function Bridge.Detect(force)
    if Bridge.Resolved and not force then return Bridge.Name end

    local forced = overrideName()

    if forced ~= 'auto' then
        Bridge.Name = forced
        Bridge.Resource = RESOURCE_OF[forced]
        Bridge.Resolved = true

        if Bridge.Resource and not RUNNING[stateOf(Bridge.Resource)] then

            logf('warn', "Config.Framework forces '%s' but resource '%s' is not running yet.", forced, Bridge.Resource)
        end

        return Bridge.Name
    end

    for i = 1, #FRAMEWORKS do
        local fw = FRAMEWORKS[i]

        if RUNNING[stateOf(fw.resource)] then
            Bridge.Name = fw.name
            Bridge.Resource = fw.resource
            Bridge.Resolved = true
            return Bridge.Name
        end
    end

    Bridge.Name = 'standalone'
    Bridge.Resource = nil

    return Bridge.Name
end

local function pendingFramework()
    for i = 1, #FRAMEWORKS do
        local state = stateOf(FRAMEWORKS[i].resource)
        if INSTALLED[state] and not RUNNING[state] then return FRAMEWORKS[i].resource end
    end
end

local function finaliseResolution()
    if Bridge.Resolved then return end

    Bridge.Name = 'standalone'
    Bridge.Resource = nil
    Bridge.Resolved = true
end

local function flushResolved()
    local queue = resolvedQueue
    resolvedQueue = {}

    for i = 1, #queue do
        invoke(queue[i], Bridge.Name)
    end
end

function Bridge.OnResolved(fn)
    if type(fn) ~= 'function' then
        logf('error', 'Bridge.OnResolved expects a function, got %s.', type(fn))
        return
    end

    if Bridge.Resolved then
        invoke(fn, Bridge.Name)
        return
    end

    resolvedQueue[#resolvedQueue + 1] = fn
end

function Bridge.IsReady()
    return readyState
end

function Bridge.OnReady(fn)
    if type(fn) ~= 'function' then
        logf('error', 'Bridge.OnReady expects a function, got %s.', type(fn))
        return
    end

    if readyState then
        invoke(fn)
        return
    end

    readyQueue[#readyQueue + 1] = fn
end

function Bridge.SetReady(state)
    state = state and true or false

    if state == readyState then return end

    readyState = state
    debugf('Bridge ready state -> %s (framework: %s)', tostring(state), Bridge.Name)

    if not state then return end

    local queue = readyQueue
    readyQueue = {}

    for i = 1, #queue do
        invoke(queue[i])
    end
end

function Bridge.GetIdentifier(_) return nil end
function Bridge.GetPlayerName(_) return 'Unknown' end
function Bridge.HasItem(_, _, _) return false end
function Bridge.RemoveItem(_, _, _) return false end
function Bridge.GetOwnedPlates(_) return {} end

function Bridge.GetJob(_) return nil end
function Bridge.GetGroups(_) return {} end

function Bridge.IsLoggedIn() return false end

local RESOLVE_POLL_MS = 250
local RESOLVE_TIMEOUT_MS = 30000

CreateThread(function()
    Bridge.Detect(true)

    if not Bridge.Resolved then
        local pending = pendingFramework()

        if pending then

            debugf("Framework resource '%s' is installed but not running — waiting for it.", pending)

            local waited = 0

            while waited < RESOLVE_TIMEOUT_MS and not Bridge.Resolved do
                Wait(RESOLVE_POLL_MS)
                waited = waited + RESOLVE_POLL_MS
                Bridge.Detect(true)
            end
        end
    end

    finaliseResolution()

    logf('info', 'Framework resolved: %s%s', Bridge.Name,
        Bridge.Resource and (' (' .. Bridge.Resource .. ')') or '')

    flushResolved()
end)
