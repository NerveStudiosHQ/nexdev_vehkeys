Logs = {}

local RESOURCE_NAME = 'nexdev_vehkeys'

local COLOUR_SUCCESS = 3066993
local COLOUR_FAIL = 15158332
local COLOUR_WARN = 15844367
local COLOUR_INFO = 3447003
local COLOUR_FLAG = 10038562

local KINDS = {
    lockpickSuccess = { toggle = 'lockpickSuccess', title = 'Lockpick — success', colour = COLOUR_SUCCESS, tag = 'lockpick' },
    lockpickFail    = { toggle = 'lockpickFail',    title = 'Lockpick — failed',  colour = COLOUR_FAIL,    tag = 'lockpick' },
    hotwireSuccess  = { toggle = 'hotwireSuccess',  title = 'Hotwire — success',  colour = COLOUR_SUCCESS, tag = 'hotwire' },
    hotwireFail     = { toggle = 'hotwireFail',     title = 'Hotwire — failed',   colour = COLOUR_FAIL,    tag = 'hotwire' },
    securityFlag    = { toggle = 'securityFlag',    title = 'Security flag',      colour = COLOUR_FLAG,    tag = 'security' },
    securityKick    = { toggle = 'securityFlag',    title = 'Security auto-kick', colour = COLOUR_FLAG,    tag = 'security' },
    keysGranted     = { toggle = 'keysGranted',     title = 'Keys granted',       colour = COLOUR_INFO,    tag = 'keys' },
    keysRevoked     = { toggle = 'keysRevoked',     title = 'Keys revoked',       colour = COLOUR_INFO,    tag = 'keys' },
    adminAction     = { toggle = 'adminAction',     title = 'Admin action',       colour = COLOUR_WARN,    tag = 'admin' },
    resource        = { toggle = 'resource',        title = 'Resource',           colour = COLOUR_INFO,    tag = 'resource' },
}

local IDENTIFYING_KEYS = {
    identifier = true, identifiers = true, license = true, license2 = true,
    steam = true, discord = true, fivem = true, xbl = true, live = true,
    ip = true, endpoint = true, playerName = true, charName = true,
    citizenid = true, citizenId = true, charid = true, charId = true,
    accountId = true, playerIdentifier = true,
}

local TRUNCATED_KEYS = { token = true }

local webhookQueue = {}
local webhookDraining = false

local MAX_QUEUE = 500
local droppedEmbeds = 0

local function tbl(v)
    return type(v) == 'table' and v or nil
end

local function logsEnabled()
    local c = tbl(Config) and tbl(Config.Logs)
    return c ~= nil and c.enabled == true
end

local function kindEnabled(meta)
    if not meta or not meta.toggle then return true end
    local events = tbl(Config.Logs) and tbl(Config.Logs.events)
    if not events then return true end
    local v = events[meta.toggle]
    if v == nil then return true end
    return v == true
end

local function identifiersAllowed()
    local c = tbl(Config.Logs)
    if not c then return false end
    if c.includeIdentifiers ~= nil then return c.includeIdentifiers == true end
    if c.anonymise ~= nil then return c.anonymise ~= true end
    if c.anonymize ~= nil then return c.anonymize ~= true end
    return true
end

local function safeIdentifier(src)
    if not identifiersAllowed() then return nil end
    if type(Bridge) ~= 'table' or type(Bridge.GetIdentifier) ~= 'function' then return nil end
    local ok, id = pcall(Bridge.GetIdentifier, src)
    if ok and type(id) == 'string' and id ~= '' then return id end
    return nil
end

local function safeName(src)
    if not identifiersAllowed() then return nil end
    if type(Bridge) == 'table' and type(Bridge.GetPlayerName) == 'function' then
        local ok, name = pcall(Bridge.GetPlayerName, src)
        if ok and type(name) == 'string' and name ~= '' then return name end
    end
    local ok, name = pcall(GetPlayerName, src)
    if ok and type(name) == 'string' and name ~= '' then return name end
    return nil
end

local function stringify(value)
    local t = type(value)
    if t == 'string' then

        if #value > 900 then return value:sub(1, 900) .. '…' end
        return value
    elseif t == 'number' then
        if value % 1 == 0 then return string.format('%d', value) end
        return string.format('%.3f', value)
    elseif t == 'boolean' then
        return value and 'true' or 'false'
    elseif t == 'nil' then
        return 'nil'
    elseif t == 'vector3' or t == 'vector4' then
        return string.format('%.1f, %.1f, %.1f', value.x, value.y, value.z)
    elseif t == 'table' then
        local ok, encoded = pcall(json.encode, value)
        if ok and type(encoded) == 'string' then
            if #encoded > 900 then return encoded:sub(1, 900) .. '…' end
            return encoded
        end
        return '<table>'
    end
    return '<' .. t .. '>'
end

local function scrub(data)
    local out = {}
    if type(data) ~= 'table' then return out end
    local allowIds = identifiersAllowed()
    for k, v in pairs(data) do
        local key = tostring(k)
        if TRUNCATED_KEYS[key] and type(v) == 'string' then

            out[key] = v:sub(1, 8) .. '…'
        elseif IDENTIFYING_KEYS[key] then
            if allowIds then out[key] = v end
        else
            out[key] = v
        end
    end
    return out
end

local function sortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    return keys
end

local function webhookUrl()
    local url = tbl(Config.Logs) and Config.Logs.discordWebhook
    if type(url) == 'string' and url:find('^https://') then return url end
    return nil
end

local function startDrain()
    if webhookDraining then return end
    webhookDraining = true

    CreateThread(function()
        while true do
            local batch = {}

            for _ = 1, 10 do
                local embed = table.remove(webhookQueue, 1)
                if not embed then break end
                batch[#batch + 1] = embed
            end

            if #batch == 0 then
                webhookDraining = false
                return
            end

            if droppedEmbeds > 0 and #webhookQueue == 0 and #batch < 10 then
                local n = droppedEmbeds
                droppedEmbeds = 0
                batch[#batch + 1] = {
                    title = 'Log queue overflow',
                    description = ('%d event(s) were dropped because the webhook queue reached its %d-entry cap.'):format(n, MAX_QUEUE),
                    color = COLOUR_WARN,
                    footer = { text = RESOURCE_NAME },
                    timestamp = os.date('!%Y-%m-%dT%H:%M:%SZ'),
                }
            end

            local url = webhookUrl()
            if url then
                local ok, body = pcall(json.encode, {
                    username = RESOURCE_NAME,
                    embeds = batch,
                })
                if ok and body then

                    PerformHttpRequest(url, function(status, _, _, err)
                        if status ~= 200 and status ~= 204 then
                            if type(lib) == 'table' and lib.print then
                                lib.print.warn(('discord webhook rejected the batch (status %s) %s'):format(tostring(status), tostring(err)))
                            end
                        end
                    end, 'POST', body, { ['Content-Type'] = 'application/json' })
                end
            end

            Wait(1500)
        end
    end)
end

local function queueEmbed(meta, title, src, data)
    if not webhookUrl() then return end

    if #webhookQueue >= MAX_QUEUE then
        droppedEmbeds = droppedEmbeds + 1
        return
    end

    local fields = {}
    local keys = sortedKeys(data)
    for i = 1, #keys do

        if #fields >= 24 then break end
        local k = keys[i]
        local v = data[k]
        if v ~= nil then
            fields[#fields + 1] = {
                name = k,
                value = '```' .. stringify(v) .. '```',
                inline = #stringify(v) <= 24,
            }
        end
    end

    local description
    if src and src > 0 then
        local name = safeName(src)
        local ident = safeIdentifier(src)
        if name or ident then
            description = ('**%s** `[%d]`%s'):format(name or 'player', src, ident and ('\n`' .. ident .. '`') or '')
        else

            description = ('player `[%d]`'):format(src)
        end
    end

    if #fields >= 24 then
        fields[#fields + 1] = { name = '…', value = 'output truncated', inline = false }
    end

    webhookQueue[#webhookQueue + 1] = {
        title = title,
        description = description,
        color = meta.colour or COLOUR_INFO,
        fields = fields,
        footer = { text = RESOURCE_NAME },
        timestamp = os.date('!%Y-%m-%dT%H:%M:%SZ'),
    }

    startDrain()
end

local function sendOxLogger(kind, meta, src, data)
    local c = tbl(Config.Logs)
    if not c or c.useOxLibLogger ~= true then return end
    if type(lib) ~= 'table' or type(lib.logger) ~= 'function' then return end

    local tags = { 'resource:' .. RESOURCE_NAME }
    if meta.tag then tags[#tags + 1] = 'area:' .. meta.tag end

    local keys = sortedKeys(data)
    local parts = {}
    for i = 1, #keys do
        local k = keys[i]
        local v = stringify(data[k])
        parts[#parts + 1] = k .. '=' .. v

        if #tags < 12 and #v <= 40 and not v:find('[\n%s]') then
            tags[#tags + 1] = k .. ':' .. v
        end
    end

    local ident = safeIdentifier(src)
    if ident then tags[#tags + 1] = 'identifier:' .. ident end

    local message = meta.title or kind
    if #parts > 0 then message = message .. ' — ' .. table.concat(parts, ' ') end

    pcall(lib.logger, src or 0, kind, message, table.unpack(tags))
end

function Logs.isEnabled(kind)
    if not logsEnabled() then return false end
    return kindEnabled(KINDS[kind])
end

local MAX_EVENTS_PER_SECOND = 40
local BUDGET_WINDOW_MS = 1000

local budgetWindowStart = 0
local budgetUsed = 0
local droppedEvents = 0
local lastDropReport = 0

local function withinBudget()
    local now = GetGameTimer()

    if now - budgetWindowStart >= BUDGET_WINDOW_MS then
        budgetWindowStart = now
        budgetUsed = 0
    end

    if budgetUsed >= MAX_EVENTS_PER_SECOND then
        droppedEvents = droppedEvents + 1

        if now - lastDropReport >= 10000 then
            lastDropReport = now
            if type(lib) == 'table' and lib.print then
                lib.print.warn(('log budget exceeded: %d event(s) dropped (cap %d/s)'):format(droppedEvents, MAX_EVENTS_PER_SECOND))
            end
            droppedEvents = 0
        end

        return false
    end

    budgetUsed = budgetUsed + 1
    return true
end

function Logs.event(kind, src, data)
    if type(kind) ~= 'string' or kind == '' then return end
    if not logsEnabled() then return end

    local meta = KINDS[kind] or { title = kind, colour = COLOUR_INFO }
    if not kindEnabled(meta) then return end

    if not withinBudget() then return end

    src = tonumber(src) or 0
    if src < 0 then src = 0 end

    local ok, err = pcall(function()
        local payload = scrub(data)
        sendOxLogger(kind, meta, src > 0 and src or nil, payload)
        queueEmbed(meta, meta.title or kind, src > 0 and src or nil, payload)
    end)

    if not ok and type(lib) == 'table' and lib.print then
        lib.print.error(('Logs.event(%s) failed: %s'):format(kind, tostring(err)))
    end
end

function Logs.debug(...)
    if not (tbl(Config) and Config.Debug) then return end
    if type(lib) == 'table' and lib.print then
        lib.print.debug(...)
    else
        print(('[%s]'):format(RESOURCE_NAME), ...)
    end
end

return Logs
