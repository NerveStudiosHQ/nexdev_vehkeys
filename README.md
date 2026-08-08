# nexdev_vehkeys

Vehicle keys with two skill-based ways to take a car you do not own: **lockpicking** the door
and **hotwiring** the ignition. Both are custom minigames, both are validated server-side.

---

## Requirements

| Resource | Required | Used for |
|---|---|---|
| `ox_lib` | yes | notifications, progress, text UI, keybinds, locales |
| `oxmysql` | optional | owned-vehicle lookups (`Config.Database`) |
| `ox_target` | optional | targeting instead of a keybind (`Config.Interaction.useOxTarget`) |

**Frameworks** — ox_core, Qbox, QBCore, ESX, or standalone. Detected automatically; override with
`Config.Framework`.

**Inventories** — ox_inventory, qs-inventory, codem-inventory, qb-inventory, or the framework's
own. Detected automatically. A missing optional resource degrades gracefully instead of erroring.

---

## Install

1. Drop the `nexdev_vehkeys` folder into your `resources` directory.

2. Add the items to your inventory. Defaults:

   | Item | Used by | Required? |
   |---|---|---|
   | `lockpick` | lockpicking | yes |
   | `advancedlockpick` | lockpicking, breaks far less often | yes |
   | `screwdriverset` | hotwiring | no — see below |
   | `electronickit` | hotwiring, breaks far less often | no — see below |

   Hotwiring ships with `Config.Hotwire.requireItem = false`, so no tool is
   needed and the items above are ignored entirely — nothing is checked,
   consumed, or broken. Set it to `true` to require one.

   Rename them under `Config.Lockpick.items` / `Config.Hotwire.items`, or set
   `requireItem = false` on either to skip items entirely.

3. Start it **after** `ox_lib`:

   ```cfg
   ensure ox_lib
   ensure oxmysql        # optional
   ensure qbx_core       # or es_extended / qb-core / ox_core
   ensure nexdev_vehkeys
   ```

4. Open `config.lua` and set `Config.Framework`, `Config.Database` and
   `Config.Keys.jobVehicleGroups` for your server. Everything else ships with working defaults.

Nothing else to do — the interface is prebuilt and ready to run.

---

## Configuration

Everything lives in `config.lua`. Difficulty resolves **most specific first**:

```
difficultyByModel  →  difficultyByClass  →  defaultPreset
```

Four presets per minigame (`easy` / `medium` / `hard` / `extreme`) control pin count, key count,
time limit, mistakes allowed and speed. Tune the presets once and every vehicle class follows.

### Do vehicles start locked?

`Config.Keys.initialLockState` decides what a vehicle looks like the first time this resource
sees it:

| Value | Behaviour |
|---|---|
| `'unlocked'` *(default)* | Doors open — get in and hotwire, no lockpick needed |
| `'locked'` | Force locked — a lockpick is always needed first |
| `'game'` | Leave GTA alone, which leaves most parked vehicles locked |

It is applied once per vehicle and never to one somebody already holds a key for, so player-owned
cars keep whatever state their owner set. On `'unlocked'` the lockpick minigame only comes up for
vehicles something else has locked — set `'locked'` if you want it on every theft.

`Config.Keys.notifyWithoutKeys` is **off** by default — sitting in a car you have no keys for is
self-evident, and the engine refusing to turn over already says it. Set it to `true` to bring the
warning back, in which case it fires when the player tries to pull away rather than the moment
they sit down.

### Do stolen keys stick?

A hotwired car's key is kept for good by default — it survives walking away, a relog and a script
restart:

```lua
Config.Keys.keysPersistAcrossSessions = true,   -- required for any persistence
Config.Keys.persistHotwireKeys        = true,
```

Keys are stored in `nexdev_vehkeys_keys`, created automatically on first start, so this needs
`Config.Database.enabled` and a running `oxmysql`. Without a database the key still lasts the
session but is gone on restart.

Set `persistHotwireKeys = false` for the stricter behaviour: the key lasts only while the thief
stays with the car and is dropped once they wander off. Setting `hotwireKeyDurationMs` above zero
puts the key on a timer, which never persists — a key meant to expire should not come back.

### Locking and unlocking

`L` locks or unlocks a vehicle you hold keys for — from the driver seat, or from outside like a
key fob. The player performs the fob-press animation holding a set of car keys, the vehicle beeps,
and the indicators flash: twice to lock, once to unlock.

```lua
Config.Interaction.lockKey      = 'L',    -- false disables the bind
Config.Interaction.lockDistance = 8.0,    -- fob range, metres
Config.Interaction.lockFeedback = true,   -- animation, beep and indicators
Config.Interaction.lockSound    = 'Remote_Control_Fob',
Config.Interaction.lockSoundSet = 'PI_Menu_Sounds',
Config.Interaction.lockAnimation = { dict = ..., clip = ..., prop = { ... } },
```

The beep is positional, played on the vehicle, so it fades with distance. The animation only plays
on foot — nobody waves a fob about from the driver seat — and `lockAnimation.prop` carries the
usual dict / clip / bone / offset fields if you want to swap the prop or nudge how it sits.

It picks the nearest vehicle **you have keys for**, not simply the nearest vehicle, so a stranger's
car parked closer will not swallow the press. Every check is repeated server-side — key ownership,
range and entity validity — and the resulting state is published to all clients, so a player
cannot unlock a car they have no claim to.

### Accent colour

`Config.UI.accentColor` recolours both minigames — the dial, the key prompts, the timer bar:

```lua
accentColor = '#8B5CF6',   -- hex, or an HSL triplet like '258 90% 66%'
```

`'#FAFAFA'` is the stock near-white. Text sitting on the accent flips between black and white
automatically, so a dark colour stays readable. Red stays reserved for failure, and an
unparseable value falls back to the default rather than breaking the theme.

Worth reviewing before launch:

- `Config.Keys` — who gets keys automatically, and whether hotwiring grants one
- `Config.Lockpick.blacklistedModels` / `Config.Hotwire.blacklistedModels` — emergency vehicles are
  blocked by default
- `Config.Police` — alert chance, minimum officers online, dispatch integration
- `Config.Security` — attempt limits, cooldowns and distance checks

---

## Admin commands

All restricted to admins.

| Command | Description |
|---|---|
| `/nexkeys_give [id] [plate]` | Give a player keys for a plate |
| `/nexkeys_remove [id] [plate]` | Remove a plate from a player's keyring |
| `/nexkeys_list [id]` | List the plates a player holds keys for |
| `/nexkeys_debug [id]` | Print diagnostic state to the console |

---

## Exports

Server-side:

```lua
exports.nexdev_vehkeys:HasKey(source, plate)        -- boolean
exports.nexdev_vehkeys:GetKeys(source)              -- table of plates
exports.nexdev_vehkeys:TagJobVehicle(netId, group)  -- mark a spawned vehicle as a job vehicle
exports.nexdev_vehkeys:UntagJobVehicle(netId)
```

Use `TagJobVehicle` from your garage or job resource when it spawns a duty vehicle. Job keys are
granted only for models listed in `Config.Keys.jobVehicleGroups`, so tagging alone cannot be used
to hand out keys for arbitrary vehicles.

---

## Translations

Copy `locales/en.json`, translate the values, and point `Config.Locale` at the new filename.

---

## Security

The server is the authority. The client cannot grant itself keys, unlock a vehicle or mark one as
hotwired — every attempt is issued a single-use token bound to the player and the vehicle, and the
result is checked against attempt timing, a server-side distance re-check, per-player rate limits,
per-vehicle attempt caps and cooldowns before anything is granted. Item consumption and break rolls
are decided server-side only.

Set `Config.Logs.discordWebhook` through a server convar rather than editing it into the config, and
review `Config.Security.autoKick` before enabling it.
