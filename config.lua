--[[ nexdev_vehkeys — configuration
     This is the only file you need to edit. Valid values are noted inline.
     Difficulty is resolved most-specific-first: difficultyByModel > difficultyByClass > defaultPreset.
]]

Config = {

    -- ── General ──────────────────────────────────────────────────────────────
    Debug          = false,     -- verbose console output
    Framework      = 'auto',    -- auto | ox | qbx | qb | esx | standalone
    Locale         = 'en',      -- filename in locales/
    NotifyPosition = 'top',     -- top | top-right | right | bottom | bottom-right | center-right
    ProgressStyle  = 'circle',  -- circle | bar

    -- ── Keys ─────────────────────────────────────────────────────────────────
    Keys = {
        autoKeysForOwnedVehicles  = true,   -- keys for vehicles owned in the framework database
        autoKeysForJobVehicles    = true,   -- keys for the job vehicles listed below
        requireKeyToStartEngine   = true,   -- no key = engine stays off
        setUndriveableWithoutKeys = false,  -- also lock steering, not just the engine
        keysPersistAcrossSessions = true,   -- keep granted keys across relogs and script restarts
        hotwireGrantsKeys         = true,   -- winning a hotwire grants a key
        hotwireKeyDurationMs      = 0,      -- 0 = no timer; see persistHotwireKeys
        lockpickGrantsKeys        = false,  -- lockpicking only unlocks doors

        -- Keep a hotwired car's key for good: it survives walking away, a
        -- relog and a script restart. Needs keysPersistAcrossSessions above
        -- and a working database.
        -- false restores the old behaviour, where the key lasts only while you
        -- stay with the car and is dropped once you wander off.
        -- Ignored when hotwireKeyDurationMs is set, since a timed key expires.
        persistHotwireKeys        = true,

        -- Warn about missing keys only when the player tries to drive off, not
        -- the moment they sit down. false silences it completely.
        notifyWithoutKeys         = true,

        -- How a vehicle is locked the first time this resource sees it:
        --   'unlocked' = doors open, so a thief just gets in and hotwires
        --   'locked'   = force locked, so a lockpick is always needed first
        --   'game'     = leave GTA alone (most parked vehicles end up locked)
        -- Applied once per vehicle, and never to one someone already holds a
        -- key for, so player-owned cars keep whatever state their owner set.
        initialLockState          = 'unlocked',

        -- Model list is required: a job key is granted only for these models.
        jobVehicleGroups = {
            police    = { minGrade = 0, models = { 'police', 'police2', 'police3', 'police4', 'policeb', 'fbi', 'fbi2', 'riot' } },
            sheriff   = { minGrade = 0, models = { 'sheriff', 'sheriff2' } },
            ambulance = { minGrade = 0, models = { 'ambulance', 'firetruk' } },
            doj       = { minGrade = 0, models = {} },
            mechanic  = { minGrade = 2, models = { 'flatbed', 'towtruck', 'towtruck2' } },
        },

        -- Plates that never receive keys from any source.
        sharedKeysBlacklistPlates = {},
    },

    -- ── Interaction ──────────────────────────────────────────────────────────
    Interaction = {
        key                    = 'E',             -- lockpick prompt
        openKey                = 'H',             -- hotwire prompt (in the driver seat)

        -- Lock / unlock a vehicle you hold keys for. Works from outside like a
        -- key fob, or from the driver seat. false disables the bind entirely.
        lockKey                = 'L',
        lockDistance           = 8.0,             -- fob range, metres
        lockFeedback           = true,            -- indicators, chirp and fob animation

        -- Beep that plays on the vehicle. Any GTA sound name / sound set.
        lockSound              = 'Remote_Control_Fob',
        lockSoundSet           = 'PI_Menu_Sounds',

        -- Key fob press, played on foot only — you would not wave a fob about
        -- while sat in the driver seat. Set to false to skip the animation.
        lockAnimation = {
            dict       = 'anim@mp_player_intmenu@key_fob@',
            clip       = 'fob_click',
            flag       = 48,          -- upper body, so the player can keep walking
            durationMs = 900,
            prop = {
                model = 'prop_car_keys_01',
                bone  = 57005,        -- right hand grip
                pos   = vec3(0.09, 0.03, -0.02),
                rot   = vec3(-78.0, 13.0, 28.0),
            },
        },

        maxDistance            = 2.0,             -- metres to the vehicle
        requireLineOfSight     = true,
        allowFromInsideVehicle = false,           -- lockpick while sitting in another vehicle
        showTextUI             = true,
        textUIPosition         = 'left-center',   -- left-center | right-center | top-center
        useOxTarget            = false,           -- requires ox_target
        targetLabel            = 'Lockpick vehicle',
    },

    -- ── Lockpicking ──────────────────────────────────────────────────────────
    Lockpick = {
        enabled       = true,
        requireItem   = true,
        itemSelection = 'worst',   -- worst | best — which item is consumed first

        -- Higher quality = lower break chance. difficultyBonus widens the sweet spot.
        items = {
            { name = 'lockpick',         quality = 1, breakChance = 0.22, difficultyBonus = 0 },
            { name = 'advancedlockpick', quality = 3, breakChance = 0.04, difficultyBonus = 2 },
        },

        allowedOnLockedOnly       = true,
        blacklistedVehicleClasses = { 13, 21 },   -- 13 cycles, 21 trains
        blacklistedModels = {
            'police', 'police2', 'police3', 'police4', 'policeb',
            'fbi', 'fbi2', 'sheriff', 'sheriff2', 'riot', 'pbus',
            'ambulance', 'firetruk',
        },
        whitelistOnly     = false,   -- true = only whitelistedModels can be picked
        whitelistedModels = {},

        defaultPreset    = 'medium',
        difficultyByModel = {},       -- ['adder'] = 'extreme'
        difficultyByClass = {
            [0]  = 'easy',    [1]  = 'easy',    [2]  = 'medium',  [3]  = 'medium',
            [4]  = 'medium',  [5]  = 'medium',  [6]  = 'hard',    [7]  = 'extreme',
            [8]  = 'easy',    [9]  = 'medium',  [10] = 'medium',  [11] = 'medium',
            [12] = 'medium',  [13] = 'easy',    [14] = 'hard',    [15] = 'extreme',
            [16] = 'extreme', [17] = 'medium',  [18] = 'extreme', [19] = 'extreme',
            [20] = 'medium',  [21] = 'extreme', [22] = 'hard',
        },

        -- pins 4-8 | sweetSpotDeg 6-26 (smaller = harder) | rotationSpeed 0.6-2.2 (faster needle)
        presets = {
            easy    = { pins = 4, timeLimitMs = 30000, mistakesAllowed = 4, sweetSpotDeg = 24.0, rotationSpeed = 0.75 },
            medium  = { pins = 5, timeLimitMs = 25000, mistakesAllowed = 3, sweetSpotDeg = 18.0, rotationSpeed = 1.05 },
            hard    = { pins = 6, timeLimitMs = 20000, mistakesAllowed = 2, sweetSpotDeg = 12.0, rotationSpeed = 1.45 },
            extreme = { pins = 8, timeLimitMs = 18000, mistakesAllowed = 1, sweetSpotDeg =  8.0, rotationSpeed = 1.90 },
        },

        cooldownMs     = 5000,    -- after a success
        failCooldownMs = 20000,   -- after a failure
        positioningMs  = 1200,    -- wind-up before the minigame opens

        animation = {
            dict = 'veh@break_in@0h@p_m_one@',
            clip = 'low_force_entry_ds',
            flag = 16,
            prop = {
                model = 'prop_tool_screwdvr01',
                bone  = 'SKEL_R_Hand',
                pos   = vec3(0.11, 0.02, 0.01),
                rot   = vec3(-75.0, 0.0, 0.0),
            },
        },

        alertPolice           = true,
        policeAlertChance     = 0.35,   -- 0.0-1.0
        alarmChance           = 0.30,
        alarmDurationMs       = 8000,
        maxAttemptsPerVehicle = 6,      -- before the vehicle refuses further attempts
    },

    -- ── Hotwiring ────────────────────────────────────────────────────────────
    Hotwire = {
        enabled       = true,

        -- No tool needed to hotwire. While false the items below are ignored
        -- entirely: nothing is checked, consumed, or broken, and no difficulty
        -- bonus applies. Flip to true to require one.
        requireItem   = false,
        itemSelection = 'worst',

        items = {
            { name = 'screwdriverset', quality = 1, breakChance = 0.12, difficultyBonus = 0 },
            { name = 'electronickit',  quality = 3, breakChance = 0.03, difficultyBonus = 2 },
        },

        requiresUnlockedFirst = true,   -- must be unlocked (or lockpicked) first
        mustBeInDriverSeat    = true,
        allowFromDriverSeat   = true,
        startEngineOnSuccess  = true,

        blacklistedVehicleClasses = { 13, 21 },
        blacklistedModels = {
            'police', 'police2', 'police3', 'police4', 'policeb',
            'fbi', 'fbi2', 'sheriff', 'sheriff2', 'riot', 'pbus',
            'ambulance', 'firetruk',
        },
        whitelistOnly     = false,
        whitelistedModels = {},

        defaultPreset     = 'medium',
        difficultyByModel = {},
        difficultyByClass = {
            [0]  = 'easy',    [1]  = 'easy',    [2]  = 'medium',  [3]  = 'medium',
            [4]  = 'medium',  [5]  = 'hard',    [6]  = 'hard',    [7]  = 'extreme',
            [8]  = 'easy',    [9]  = 'medium',  [10] = 'hard',    [11] = 'medium',
            [12] = 'medium',  [13] = 'easy',    [14] = 'hard',    [15] = 'extreme',
            [16] = 'extreme', [17] = 'medium',  [18] = 'extreme', [19] = 'extreme',
            [20] = 'hard',    [21] = 'extreme', [22] = 'extreme',
        },

        -- A cursor sweeps across the keys; each must be pressed as it passes under.
        -- steps 2-10 = how many keys | timeLimitMs = how long the full sweep takes,
        -- so timeLimitMs / steps is the window you get per key (600-1200ms is sane).
        presets = {
            easy    = { steps = 3, timeLimitMs = 3600, mistakesAllowed = 4 },
            medium  = { steps = 5, timeLimitMs = 4500, mistakesAllowed = 3 },
            hard    = { steps = 6, timeLimitMs = 4200, mistakesAllowed = 2 },
            extreme = { steps = 8, timeLimitMs = 4800, mistakesAllowed = 1 },
        },

        cooldownMs            = 5000,

        -- Short on purpose: botching a hotwire should cost you a few seconds,
        -- not lock you out of the car you are standing in.
        failCooldownMs        = 3000,

        positioningMs         = 1500,
        engineStallOnFail     = true,
        engineStallDurationMs = 10000,

        animation = {
            dict = 'anim@amb@clubhouse@tutorial@bkr_tut_ig3@',
            clip = 'machinic_loop_mechandplayer',
            flag = 49,
            prop = {
                model = 'prop_tool_screwdvr01',
                bone  = 'SKEL_R_Hand',
                pos   = vec3(0.09, 0.03, 0.0),
                rot   = vec3(-90.0, 0.0, 0.0),
            },
        },

        alertPolice           = true,
        policeAlertChance     = 0.45,
        killsEngineOnExit     = true,   -- engine dies when the thief leaves the vehicle

        -- 0 = keep trying. Failures are already paced by failCooldownMs above
        -- and Config.Security.cooldownMs, so a hard per-vehicle cap only ends
        -- up bricking a car for vehicleAttemptResetMs after a bad run.
        maxAttemptsPerVehicle = 0,
    },

    -- ── Security ─────────────────────────────────────────────────────────────
    -- All of this is enforced server-side. Loosen at your own risk.
    Security = {
        maxDistance           = 6.0,      -- server-side distance re-check, metres
        maxAttemptsPerWindow  = 5,
        windowMs              = 60000,
        cooldownMs            = 3000,     -- global per-player floor between attempts
        tokenTtlMs            = 120000,
        vehicleAttemptResetMs = 1800000,  -- when maxAttemptsPerVehicle resets
        minDurationFactor     = 0.15,     -- anti-instant-win floor, x timeLimitMs
        suspicionThreshold    = 10,
        logFlags              = true,

        autoKick = {
            enabled = false,
            reason  = 'Suspicious vehicle interaction activity.',
        },
    },

    -- ── Police ───────────────────────────────────────────────────────────────
    Police = {
        getCountFrom  = 'framework',   -- framework | export | none
        jobs          = { 'police', 'sheriff', 'bcso', 'sast', 'fib', 'statepolice' },
        minimumPolice = 0,             -- 0 = no minimum
        countExport   = '',            -- used when getCountFrom = 'export'

        dispatch = {
            enabled      = false,
            resource     = 'none',     -- ps-dispatch | cd_dispatch | qs-dispatch | custom | none
            customExport = 'my_dispatch:VehicleTheftAlert',
        },
    },

    -- ── Database ─────────────────────────────────────────────────────────────
    -- Only used to look up owned vehicles. Requires oxmysql.
    Database = {
        enabled                  = true,
        autoDetectByFramework    = true,   -- pick the table/columns for the detected framework
        ownedVehiclesTable       = 'player_vehicles',
        ownedVehiclesPlateColumn = 'plate',
        ownedVehiclesOwnerColumn = 'citizenid',
    },

    -- ── Items ────────────────────────────────────────────────────────────────
    Items = {
        useDurability        = true,   -- degrade instead of removing (ox_inventory only)
        durabilityLossPerUse = 10,
    },

    -- ── Logs ─────────────────────────────────────────────────────────────────
    Logs = {
        enabled            = true,
        useOxLibLogger     = true,
        discordWebhook     = '',     -- set via a server convar in production
        includeIdentifiers = true,

        events = {
            lockpickSuccess = true,
            lockpickFail    = true,
            hotwireSuccess  = true,
            hotwireFail     = true,
            securityFlag    = true,
            keysGranted     = false,
            keysRevoked     = false,
            adminAction     = true,
            resource        = true,
        },
    },

    -- ── UI ───────────────────────────────────────────────────────────────────
    UI = {
        showTimer        = true,
        showMistakes     = true,
        screenEffects    = true,    -- success/fail screen flash
        allowEscToCancel = true,
        blurBackground   = false,
        soundEnabled     = true,

        -- Accent colour for both minigames: the dial, the key prompts, the
        -- timer bar. Hex ('#8B5CF6', '#0EA5E9') or an HSL triplet
        -- ('258 90% 66%'). '#FAFAFA' is the stock near-white.
        -- Text sitting on the accent flips between black and white on its own,
        -- so a dark colour stays readable. Red is reserved for failure.
        accentColor      = '#0EA5E9',
    },
}
