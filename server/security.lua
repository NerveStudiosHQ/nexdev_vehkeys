Security = {}

local GetGameTimer = GetGameTimer
local GetPlayerPed = GetPlayerPed
local GetEntityCoords = GetEntityCoords
local GetEntityHealth = GetEntityHealth
local GetEntityType = GetEntityType
local DoesEntityExist = DoesEntityExist
local NetworkGetEntityFromNetworkId = NetworkGetEntityFromNetworkId
local mathrandom = math.random
local mathfloor = math.floor

local HEX = '0123456789abcdef'
local TOKEN_LENGTH = 32
local TOKEN_PATTERN = '^[0-9a-f]+$'

local DEFAULT_MAX_DISTANCE = 6.0
local DEFAULT_MAX_ATTEMPTS = 4
local DEFAULT_WINDOW_MS = 60000
local DEFAULT_COOLDOWN_MS = 10000
local DEFAULT_TOKEN_TTL_MS = 120000
local DEFAULT_SUSPICION_THRESHOLD = 12
local DEFAULT_MIN_DURATION_FACTOR = 0.2
local DEFAULT_VEHICLE_ATTEMPT_RESET_MS = 1800000

local REPLAY_MEMORY_MS = 300000

local TELEPORT_HARD_LIMIT = 100.0

local tokens = {}
local spentTokens = {}
local pending = {}
local windows = {}
local cooldowns = {}
local suspicion = {}
local vehicleAttempts = {}

local function num(value, default)
    local n = tonumber(value)

    if n and n == n and n ~= math.huge and n ~= -math.huge then return n end
    return default
end

local function int(value, default)
    local n = num(value, nil)
    if n then return mathfloor(n) end
    return default
end

local function sec()
    return (type(Config) == 'table' and type(Config.Security) == 'table') and Config.Security or {}
end

function Security.maxDistance() return num(sec().maxDistance, DEFAULT_MAX_DISTANCE) end
function Security.windowMs() return int(sec().windowMs, DEFAULT_WINDOW_MS) end
function Security.maxAttemptsPerWindow() return int(sec().maxAttemptsPerWindow, DEFAULT_MAX_ATTEMPTS) end
function Security.cooldownMs() return int(sec().cooldownMs, DEFAULT_COOLDOWN_MS) end
function Security.tokenTtlMs() return int(sec().tokenTtlMs, DEFAULT_TOKEN_TTL_MS) end
function Security.suspicionThreshold() return int(sec().suspicionThreshold, DEFAULT_SUSPICION_THRESHOLD) end

function Security.minDurationFactor()
    local f = num(sec().minDurationFactor, DEFAULT_MIN_DURATION_FACTOR)
    if f < 0 then return 0.0 end
    if f > 1 then return 1.0 end
    return f
end

math.randomseed(os.time() + mathfloor(os.clock() * 1e6))
for _ = 1, 16 do mathrandom() end

local tokenCounter = 0

local function generateToken()
    tokenCounter = tokenCounter + 1

    local mix = (tokenCounter * 2654435761) & 0xFFFFFFFF
    local timer = GetGameTimer() & 0xFFFFFFFF

    local out = {}
    for i = 1, TOKEN_LENGTH do
        local shift = (i % 8) * 4
        local r = mathrandom(0, 15)
        local salt = (mix >> shift) & 0xF
        local t = (timer >> shift) & 0xF
        local n = (r ~ salt ~ t) & 0xF
        out[i] = HEX:sub(n + 1, n + 1)
    end

    return table.concat(out)
end

function Security.isValidTokenFormat(token)
    if type(token) ~= 'string' then return false end
    if #token ~= TOKEN_LENGTH then return false end
    return token:find(TOKEN_PATTERN) ~= nil
end

function Security.mintToken(src, data)
    if type(src) ~= 'number' or type(data) ~= 'table' then return nil, nil end

    local token

    for _ = 1, 8 do
        local candidate = generateToken()
        if not tokens[candidate] and not spentTokens[candidate] then
            token = candidate
            break
        end
    end
    if not token then return nil, nil end

    local now = GetGameTimer()
    local maxDuration = int(data.maxDuration, 60000)

    local record = {
        token = token,
        src = src,
        netId = int(data.netId, 0),
        plate = type(data.plate) == 'string' and data.plate or '',
        kind = type(data.kind) == 'string' and data.kind or '',
        issuedAt = now,
        minDuration = int(data.minDuration, 0),
        maxDuration = maxDuration,
        gameConfig = type(data.gameConfig) == 'table' and data.gameConfig or {},
        coords = data.coords,
        item = type(data.item) == 'table' and data.item or nil,
        model = int(data.model, 0),
        class = int(data.class, -1),
        consumed = false,

        expiresAt = now + math.max(Security.tokenTtlMs(), maxDuration + 15000),
    }

    tokens[token] = record
    return token, record
end

function Security.peekToken(token)
    if not Security.isValidTokenFormat(token) then return nil end
    return tokens[token]
end

function Security.consumeToken(token, src)
    if not Security.isValidTokenFormat(token) then
        Security.flag(src, 'token_malformed')
        return nil, 'security_flagged'
    end

    if spentTokens[token] then

        Security.flag(src, 'token_replay', { token = token })
        return nil, 'security_flagged'
    end

    local record = tokens[token]
    if not record then
        Security.flag(src, 'token_unknown')
        return nil, 'security_flagged'
    end

    if record.src ~= src then

        Security.flag(src, 'token_hijack', { owner = record.src })
        return nil, 'security_flagged'
    end

    if GetGameTimer() > record.expiresAt then
        tokens[token] = nil
        spentTokens[token] = { at = GetGameTimer(), src = record.src }
        if pending[record.src] == token then pending[record.src] = nil end
        Security.flag(src, 'token_expired', { token = token })
        return nil, 'security_flagged'
    end

    if record.consumed then
        Security.flag(src, 'token_replay', { token = token })
        return nil, 'security_flagged'
    end

    record.consumed = true
    record.consumedAt = GetGameTimer()
    tokens[token] = nil
    spentTokens[token] = { at = record.consumedAt, src = src }

    return record, nil
end

function Security.discardToken(token, src)
    if not Security.isValidTokenFormat(token) then return false end
    local record = tokens[token]
    if not record then return false end
    if src ~= nil and record.src ~= src then return false end
    tokens[token] = nil
    spentTokens[token] = { at = GetGameTimer(), src = record.src }
    return true
end

local BUCKET_LIMITS = {
    attempt = function() return Security.maxAttemptsPerWindow(), Security.windowMs() end,

    nui     = function() return math.max(6, Security.maxAttemptsPerWindow() * 3), Security.windowMs() end,

    sync    = function() return math.max(4, Security.maxAttemptsPerWindow()), Security.windowMs() end,

    haskey  = function() return 30, Security.windowMs() end,

    statebag = function() return 10, Security.windowMs() end,
}

local function bucketWindow(src, bucket)
    local perPlayer = windows[src]
    if not perPlayer then
        perPlayer = {}
        windows[src] = perPlayer
    end
    local w = perPlayer[bucket]
    if not w then
        w = {}
        perPlayer[bucket] = w
    end
    return w
end

local function prune(w, now, windowMs)
    local i = 1
    while i <= #w do
        if now - w[i] > windowMs then
            table.remove(w, i)
        else

            break
        end
    end
end

function Security.checkRate(src, bucket)
    if type(src) ~= 'number' then return false, 0 end
    bucket = BUCKET_LIMITS[bucket] and bucket or 'attempt'

    local limit, windowMs = BUCKET_LIMITS[bucket]()
    if limit <= 0 then return false, 0 end

    local now = GetGameTimer()
    local w = bucketWindow(src, bucket)
    prune(w, now, windowMs)

    local used = #w
    if used >= limit then return false, 0 end
    return true, limit - used
end

function Security.recordRate(src, bucket)
    if type(src) ~= 'number' then return end
    bucket = BUCKET_LIMITS[bucket] and bucket or 'attempt'

    local _, windowMs = BUCKET_LIMITS[bucket]()
    local now = GetGameTimer()
    local w = bucketWindow(src, bucket)
    prune(w, now, windowMs)
    w[#w + 1] = now
end

function Security.consumeRate(src, bucket)
    local allowed = Security.checkRate(src, bucket)
    if not allowed then
        Security.flag(src, 'rate_limited', { bucket = bucket or 'attempt' })
        return false
    end
    Security.recordRate(src, bucket)
    return true
end

local reserving = {}

local RESERVE_TTL_MS = 10000

function Security.beginReserve(src)
    if type(src) ~= 'number' then return false end

    local held = reserving[src]
    if held and GetGameTimer() - held < RESERVE_TTL_MS then return false end

    reserving[src] = GetGameTimer()
    return true
end

function Security.endReserve(src)
    reserving[src] = nil
end

function Security.isReserved(src)
    local held = reserving[src]
    if not held then return false end

    if GetGameTimer() - held >= RESERVE_TTL_MS then
        reserving[src] = nil
        return false
    end

    return true
end

function Security.getPending(src)
    local token = pending[src]
    if not token then return nil, nil end

    local record = tokens[token]
    if not record then
        pending[src] = nil
        return nil, nil
    end

    if GetGameTimer() > record.expiresAt then
        tokens[token] = nil
        pending[src] = nil
        return nil, nil
    end

    return token, record
end

function Security.setPending(src, token)
    if type(src) ~= 'number' or not Security.isValidTokenFormat(token) then return false end
    pending[src] = token
    return true
end

function Security.clearPending(src)
    pending[src] = nil
end

function Security.setCooldown(src, key, ms)
    if type(src) ~= 'number' or type(key) ~= 'string' then return end
    ms = int(ms, 0)
    if ms <= 0 then return end

    local perPlayer = cooldowns[src]
    if not perPlayer then
        perPlayer = {}
        cooldowns[src] = perPlayer
    end

    local expires = GetGameTimer() + ms

    if not perPlayer[key] or expires > perPlayer[key] then
        perPlayer[key] = expires
    end
end

function Security.cooldownRemaining(src, key)
    local perPlayer = cooldowns[src]
    if not perPlayer then return 0 end

    local expires = perPlayer[key]
    if not expires then return 0 end

    local remaining = expires - GetGameTimer()
    if remaining <= 0 then
        perPlayer[key] = nil
        return 0
    end
    return remaining
end

function Security.cooldownFor(src, kind)
    local a = Security.cooldownRemaining(src, 'global')
    local b = Security.cooldownRemaining(src, kind or 'global')
    return a > b and a or b
end

local function vehicleBucket(plate, kind)
    local perPlate = vehicleAttempts[plate]
    if not perPlate then
        perPlate = {}
        vehicleAttempts[plate] = perPlate
    end
    local b = perPlate[kind]
    if not b then
        b = { count = 0, last = GetGameTimer() }
        perPlate[kind] = b
    end
    return b
end

function Security.getVehicleAttempts(plate, kind)
    if type(plate) ~= 'string' or type(kind) ~= 'string' then return 0 end
    local perPlate = vehicleAttempts[plate]
    if not perPlate then return 0 end
    local b = perPlate[kind]
    if not b then return 0 end

    local resetMs = int(sec().vehicleAttemptResetMs, DEFAULT_VEHICLE_ATTEMPT_RESET_MS)
    if GetGameTimer() - b.last > resetMs then
        perPlate[kind] = nil
        return 0
    end
    return b.count
end

function Security.bumpVehicleAttempts(plate, kind)
    if type(plate) ~= 'string' or type(kind) ~= 'string' then return 0 end

    local current = Security.getVehicleAttempts(plate, kind)
    local b = vehicleBucket(plate, kind)
    b.count = current + 1
    b.last = GetGameTimer()
    return b.count
end

function Security.resetVehicleAttempts(plate, kind)
    local perPlate = vehicleAttempts[plate]
    if not perPlate then return end
    if kind then
        perPlate[kind] = nil
    else
        vehicleAttempts[plate] = nil
    end
end

function Security.resolveVehicle(netId)
    local id = tonumber(netId)
    if not id or id ~= mathfloor(id) or id <= 0 then return nil end

    local ok, entity = pcall(NetworkGetEntityFromNetworkId, id)
    if not ok or not entity or entity == 0 then return nil end
    if not DoesEntityExist(entity) then return nil end

    local okType, entType = pcall(GetEntityType, entity)
    if not okType or entType ~= 2 then return nil end

    return entity
end

function Security.playerCoords(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return nil end
    return GetEntityCoords(ped)
end

function Security.isAlive(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return false end

    local ok, health = pcall(GetEntityHealth, ped)
    if not ok or type(health) ~= 'number' or health <= 0 then return false end

    local okState, state = pcall(function() return Player(src).state end)
    if okState and state then
        if state.isDead == true or state.dead == true then return false end
    end

    return true
end

function Security.withinDistance(src, target, maxDistance)
    local pedCoords = Security.playerCoords(src)
    if not pedCoords then return false, math.huge end

    local targetCoords
    if type(target) == 'number' then
        if not DoesEntityExist(target) then return false, math.huge end
        targetCoords = GetEntityCoords(target)
    else
        targetCoords = target
    end
    if not targetCoords then return false, math.huge end

    local limit = num(maxDistance, Security.maxDistance())
    local distance = #(pedCoords - targetCoords)
    return distance <= limit, distance
end

function Security.driftOk(src, record)
    if not record or not record.coords then return true, 0.0 end

    local now = Security.playerCoords(src)
    if not now then return false, math.huge end

    local drift = #(now - record.coords)
    if drift > TELEPORT_HARD_LIMIT then return false, drift end
    return true, drift
end

local DURATION_DRIFT_TOLERANCE_MS = 15000

local DURATION_OVERRUN_TOLERANCE_MS = 2000

function Security.validateStats(stats, gameConfig, elapsed)
    if type(stats) ~= 'table' then return false, 'security_flagged', 'stats_missing' end

    local mistakes = tonumber(stats.mistakes)
    local progress = tonumber(stats.progress)
    local duration = tonumber(stats.durationMs)

    if not mistakes or mistakes ~= mistakes or mistakes < 0 or mistakes > 1000 then
        return false, 'security_flagged', 'stats_mistakes_type'
    end
    if not progress or progress ~= progress or progress < 0 or progress > 1 then
        return false, 'security_flagged', 'stats_progress_range'
    end
    if duration ~= nil and (duration ~= duration or duration < 0) then
        return false, 'security_flagged', 'stats_duration_type'
    end

    if duration then
        local limit = int(gameConfig and gameConfig.timeLimitMs, 120000)
        if duration > limit + DURATION_OVERRUN_TOLERANCE_MS then
            return false, 'security_flagged', 'stats_duration_range'
        end

        local measured = num(elapsed, nil)
        if measured and math.abs(duration - measured) > DURATION_DRIFT_TOLERANCE_MS then
            return false, 'security_flagged', 'stats_duration_mismatch'
        end
    end

    local allowed = int(gameConfig and gameConfig.mistakesAllowed, 0)
    if mistakes > allowed then
        return false, 'security_flagged', 'stats_mistakes_exceeded'
    end

    return true, nil, nil
end

function Security.validateTiming(record)
    local elapsed = GetGameTimer() - record.issuedAt

    if elapsed < record.minDuration then
        return false, 'security_flagged', 'finish_too_fast', elapsed
    end
    if elapsed > record.maxDuration then
        return false, 'security_flagged', 'finish_too_slow', elapsed
    end

    return true, nil, nil, elapsed
end

local FLAG_WEIGHTS = {
    feature_disabled = 0,
    not_enough_police = 0,
    vehicle_blacklisted = 0,
    vehicle_state = 0,
    vehicle_attempt_limit = 0,
    missing_item = 0,
    player_dead = 0,
    begin_not_driver = 0,

    begin_entity_missing = 0,
    begin_no_plate = 0,

    attempt_abandoned = 0,

    token_replay = 5,
    token_hijack = 8,
    token_malformed = 3,
    token_unknown = 2,

    token_expired = 2,
    finish_too_fast = 4,
    finish_entity_gone = 2,
    finish_too_far = 4,
    finish_teleport = 6,
    stats_mistakes_exceeded = 3,
    stats_progress_range = 3,

    stats_duration_range = 2,

    stats_duration_mismatch = 3,
    bad_argument = 2,
    rate_limited = 2,
    pending_attempt = 1,
    cooldown = 1,
    item_vanished = 3,
    sync_spam = 1,

    statebag_forgery = 5,

    engine_gate_bypass = 2,
}

local function decayWindowMs()
    return math.max(Security.windowMs() * 10, 300000)
end

local FLAG_LOG_INTERVAL_MS = 5000

local flagLogState = {}

local function shouldLogFlag(src, code, now)
    local perSrc = flagLogState[src]
    if not perSrc then
        perSrc = {}
        flagLogState[src] = perSrc
    end

    local entry = perSrc[code]
    if entry and now - entry.at < FLAG_LOG_INTERVAL_MS then
        entry.suppressed = entry.suppressed + 1
        return false, entry.suppressed
    end

    local suppressed = entry and entry.suppressed or 0
    perSrc[code] = { at = now, suppressed = 0 }
    return true, suppressed
end

function Security.getSuspicion(src)
    local entry = suspicion[src]
    if not entry then return 0 end
    if GetGameTimer() - entry.last > decayWindowMs() then
        suspicion[src] = nil
        return 0
    end
    return entry.count
end

local function autoKickConfig()
    local ak = sec().autoKick
    if type(ak) ~= 'table' then return nil end
    if ak.enabled ~= true then return nil end
    return ak
end

function Security.flag(src, code, details)
    if type(code) ~= 'string' or code == '' then code = 'unknown' end
    src = tonumber(src)
    if not src or src <= 0 then return 0 end

    local now = GetGameTimer()
    local entry = suspicion[src]
    if not entry or now - entry.last > decayWindowMs() then
        entry = { count = 0, last = now, codes = {} }
        suspicion[src] = entry
    end

    local weight = FLAG_WEIGHTS[code] or 1
    entry.count = entry.count + weight
    entry.last = now
    entry.codes[code] = (entry.codes[code] or 0) + 1

    if sec().logFlags ~= false and type(Logs) == 'table' and Logs.event then
        local emit, suppressed = shouldLogFlag(src, code, now)
        if emit then
            local payload = { code = code, weight = weight, score = entry.count }
            if type(details) == 'table' then
                for k, v in pairs(details) do
                    if payload[k] == nil then payload[k] = v end
                end
            end

            if suppressed > 0 then payload.suppressed = suppressed end
            Logs.event('securityFlag', src, payload)
        end
    end

    local threshold = Security.suspicionThreshold()
    if threshold > 0 and entry.count >= threshold then
        local ak = autoKickConfig()
        if ak then

            suspicion[src] = nil

            local reason = type(ak.reason) == 'string' and ak.reason or 'Suspicious activity detected.'
            if type(Logs) == 'table' and Logs.event then
                Logs.event('securityKick', src, { code = code, score = entry.count, threshold = threshold })
            end

            pcall(DropPlayer, src, reason)
        end
    end

    return entry.count
end

function Security.report(src)
    local entry = suspicion[src]
    local codes = {}
    if entry then
        for code, count in pairs(entry.codes) do codes[code] = count end
    end

    local token, record = Security.getPending(src)
    return {
        score = Security.getSuspicion(src),
        codes = codes,
        pending = token and { kind = record.kind, plate = record.plate, issuedAt = record.issuedAt } or nil,
        cooldowns = {
            global = Security.cooldownRemaining(src, 'global'),
            lockpick = Security.cooldownRemaining(src, 'lockpick'),
            hotwire = Security.cooldownRemaining(src, 'hotwire'),
        },
    }
end

function Security.cleanup(src)
    src = tonumber(src)
    if not src then return end

    local token = pending[src]
    if token then tokens[token] = nil end

    pending[src] = nil
    reserving[src] = nil
    windows[src] = nil
    cooldowns[src] = nil
    suspicion[src] = nil
    flagLogState[src] = nil

    for tok, record in pairs(tokens) do
        if record.src == src then tokens[tok] = nil end
    end
end

AddEventHandler('playerDropped', function()
    Security.cleanup(source)
end)

CreateThread(function()
    while true do
        Wait(15000)

        local now = GetGameTimer()

        for token, record in pairs(tokens) do
            if now > record.expiresAt then
                tokens[token] = nil
                if pending[record.src] == token then pending[record.src] = nil end
            end
        end

        for token, info in pairs(spentTokens) do
            if now - info.at > REPLAY_MEMORY_MS then spentTokens[token] = nil end
        end

        for src, at in pairs(reserving) do
            if now - at >= RESERVE_TTL_MS then reserving[src] = nil end
        end

        local resetMs = int(sec().vehicleAttemptResetMs, DEFAULT_VEHICLE_ATTEMPT_RESET_MS)
        for plate, perPlate in pairs(vehicleAttempts) do
            local any = false
            for kind, bucket in pairs(perPlate) do
                if now - bucket.last > resetMs then
                    perPlate[kind] = nil
                else
                    any = true
                end
            end
            if not any then vehicleAttempts[plate] = nil end
        end

        local decay = decayWindowMs()
        for src, entry in pairs(suspicion) do
            if now - entry.last > decay then suspicion[src] = nil end
        end

        for src, perCode in pairs(flagLogState) do
            local any = false
            for code, entry in pairs(perCode) do
                if now - entry.at > FLAG_LOG_INTERVAL_MS then
                    perCode[code] = nil
                else
                    any = true
                end
            end
            if not any then flagLogState[src] = nil end
        end
    end
end)

return Security
