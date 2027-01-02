# Glasshouse APIs used by Serra

Serra controls the TV through the HTTP API of [Glasshouse](https://github.com/rorygallagher2024/glasshouse). This page lists every request the app makes to it, what it sends and which fields it reads.

It describes Serra 1.3.0, from its own code. It isn't Glasshouse's reference: Glasshouse offers more than this, and its API can change between versions. For the rest, see the [Glasshouse documentation](https://rorygallagher2024.github.io/glasshouse/).

- [Connection](#connection)
- [Summary](#summary)
- [Access](#access)
- [State of the TV](#state-of-the-tv)
- [Commands](#commands)
- [Inputs and apps](#inputs-and-apps)
- [Touchpad](#touchpad)
- [LG's settings](#lgs-settings)
- [Privacy and screen saver](#privacy-and-screen-saver)
- [Switching off by itself](#switching-off-by-itself)
- [Charts and history](#charts-and-history)
- [Channels](#channels)
- [Glasshouse updates](#glasshouse-updates)
- [Web dashboard](#web-dashboard)
- [Keeping this page up to date](#keeping-this-page-up-to-date)

## Connection

| | |
| --- | --- |
| Address | `http://<TV>:<port>`. The port is the one in the address the user types, or 8080 |
| Format | JSON in both directions, except for images |
| Encryption | None: plain HTTP on the local network |
| Code | `App/Services/TVClient.swift` |

### Headers

| Header | When | Value |
| --- | --- | --- |
| `X-Glasshouse-Lang` | Always, except for the [web dashboard](#web-dashboard) | Two-letter language code, now `en`. Glasshouse translates its own labels where it has the language |
| `Authorization` | With a token | `Bearer <token>` |
| `Cookie` | After signing in with the password | `glasshouse_signin=<key>` |
| `Content-Type` | With a body | `application/json`, or `image/png` for a picture |

### Errors

| Answer | What Serra understands |
| --- | --- |
| `401` with the `X-Glasshouse-Sign-In` header | The TV asks for the dashboard's password |
| `401` without it, and `"ok": false` in the body | The TV asks for its token |
| Any other `401`, or a body that isn't JSON | Something other than Glasshouse answered |
| `404` with `"error": "not found"` | This version of Glasshouse doesn't have that path |
| Any other status from `400` up | Refused, for the reason in `error` if there is one |
| `"ok": false` in answer to a `POST` | Refused, for the reason in `error` if there is one |

A `GET` answering `"ok": false` counts as refused on the pages drawn by `TVPage` (Inputs, HDMI Signal, Channels, Remote Not Used and Screen Time Limits) and when the inputs and apps are edited or arranged. Where one of those pages isn't offered, the matching page of the web dashboard opens instead.

Any field can be missing, since what Glasshouse reports varies by TV model and webOS version. Serra hides most readings and controls that aren't there, but assumes a value for some:

| Missing | What Serra assumes |
| --- | --- |
| `powerState.systemOn`, `powerState.screenOn` | The TV and its screen are on, so the power key offers **Switch Off** |
| `allowControl`, `allowPower` in `/api/caps` | Controls and power actions are allowed |
| `muted` | Not muted |
| `picture.energySaving`, `sleepTimer`, the logo dimming, `adblock.mode` | `off` |
| `oled.refresher_status` | The Pixel Refresher isn't scheduled |
| `active` in LG's settings, `available` in the screen savers | The setting or screen saver is available |
| `min`, `max` in LG's settings | `0` and `100` |
| `writable` for Hue Sync and PicCap, `supported` and `allowPower` for Remote Not Used | They can be changed |
| `writable` for Remote Not Used and Screen Time Limits | They can't be changed |
| `clockSet` | The TV's clock is set for Watch Time, but not for Screen Time Limits |

### Timeouts

A `GET` waits 8 seconds and a `POST` 15, unless a longer or shorter time is given below.

## Summary

| Method | Path | Used for |
| --- | --- | --- |
| `GET` | [`/api/caps`](#get-apicaps) | Recognizing Glasshouse and what it allows |
| `POST` | [`/api/signin`](#post-apisignin) | Signing in with the password |
| `GET` | [`/api/stats`](#get-apistats) | Live state of the TV |
| `POST` | [`/api/control`](#commands) | Most commands |
| `GET` | [`/api/home/catalogue`](#get-apihomecatalogue) | Inputs and apps, with their order |
| `POST` | [`/api/home/open`](#post-apihomeopen) | Opening an app or input |
| `POST` | [`/api/home/layout`](#post-apihomelayout) | Order, names and hidden inputs |
| `POST` | [`/api/home/card-icons/upload`](#pictures-of-the-inputs) | Giving an input an icon or picture |
| `POST` | [`/api/home/card-icons/remove`](#pictures-of-the-inputs) | Going back to the standard icon |
| `GET` | [`/api/apps`](#apps-in-memory) | Apps in memory |
| `POST` | [`/api/apps/close`](#apps-in-memory) | Closing an app |
| `GET` | [`/api/apps/icon`](#images) | An app's icon |
| `GET` | [`/api/hdmi`](#get-apihdmi) | Signal of each HDMI port |
| WebSocket, `POST` | [`/api/pointer`](#touchpad) | Touchpad |
| `GET` | [`/api/picture`](#lgs-settings) | LG's picture settings |
| `GET` | [`/api/lgsettings`](#lgs-settings) | LG's other settings |
| `GET` | [`/api/privacy`](#privacy) | What is still on |
| `POST` | [`/api/services/toggle`](#privacy) | Turning off a service |
| `GET` | [`/api/screensaver`](#screen-saver) | Screen savers to choose from |
| `GET`, `POST` | [`/api/idlepoweroff`](#remote-not-used) | Switching off when the remote isn't used |
| `GET`, `POST` | [`/api/screentime`](#screen-time-limits) | Screen time limits |
| `GET` | [`/api/perf`](#performance) | Performance charts |
| `GET` | [`/api/history`](#watch-time) | Watch time |
| `GET` | [`/api/tv-activity`](#activity) | Latest activity |
| `GET` | [`/api/iptv/lineup`](#get-apiiptvlineup) | Channels |
| `GET` | [`/api/iptv/nowplaying`](#get-apiiptvnowplaying) | Channel Glasshouse is playing |
| `POST` | [`/api/iptv/play`](#post-apiiptvplay) | Opening a channel |
| `POST` | [`/api/iptv/pin`](#post-apiiptvpin) | Checking the PIN of a locked channel |
| `GET` | [`/api/update`](#glasshouse-updates) | What the TV knows of Glasshouse's releases |
| `GET` | [`/?tab=…`](#web-dashboard) | Web dashboard |

Serra also loads [images](#images) from addresses the TV gives it.

## Access

### `GET /api/caps`

The first request to a TV. It tells that Glasshouse is there, and what it allows.

| Field | Use |
| --- | --- |
| `version` | Glasshouse's version. Without it, Serra doesn't take the answer as Glasshouse's |
| `allowControl` | `false` disables the controls |
| `allowPower` | `false` disables switching off, switching on and restarting |
| `pointer` | `true` shows the touchpad |
| `pointerTransport` | `websocket` uses a WebSocket for the touchpad, anything else `POST` |

**Automatic search** (`App/Services/TVDiscovery.swift`): Serra asks this path, on port 8080, to the 254 addresses of each of the iPhone's own networks, up to 48 at a time. It waits 1.5 seconds, then asks those that didn't answer once more, waiting 3 seconds. A TV must report both `version` and `allowControl`. Its name then comes from `/api/stats`. A TV that asks for a password or token is listed as locked.

**Token**: the one in Glasshouse's `config.json`, typed or taken from the `k` parameter of a pasted dashboard link. A typed one is kept only once this path accepts it.

### `POST /api/signin`

```json
{ "action": "in", "password": "…" }
```

With `"ok": true`, Serra takes the 64-character key from the `glasshouse_signin` cookie in `Set-Cookie`, keeps it in the keychain and sends it with each request. The password isn't saved. An `error` of `wait` means too many tries; any other refusal is shown as a wrong password.

## State of the TV

### `GET /api/stats`

Read every 3 seconds while the app is in use, or every 5 while the TV can't be reached or is locked. Timeout: 10 seconds, or 6 in the automatic search and 8 in the widget. The widget reads it before **Power** and **Mute**, and after a volume key if it was showing the mute.

| Fields | Use |
| --- | --- |
| `device.name`, `device.model`, `address` | Name, model and address of the TV |
| `system.webos`, `system.firmware`, `tvwebVersion` | Versions of webOS, the firmware and Glasshouse |
| `powerState.systemOn`, `powerState.screenOn` | On, in standby, or on with the screen off |
| `app`, `app_id`, `app_name`, `display_title` | What is on screen |
| `inputs`, `apps` | Inputs and apps, where `/api/home/catalogue` has none |
| `volume`, `muted` | Volume and mute |
| `sound.output`, `sound.output_raw`, `sound.outputs[]` (`id`, `name`) | Sound output and the ones to choose from |
| `sound.input.codec` | Audio format |
| `picture.backlight`, `picture.energySaving`, `picture.dynamicRange` | Light of the screen, energy saving and dynamic range |
| `picture.mode_raw`, `picture.modes[]` (`value`, `label`) | Picture mode and the ones to choose from |
| `signal`, `signal_format.type_display`, `screen_refresh_hz` | Signal on screen |
| `sleepTimer` | Sleep timer |
| `temp`, `load`, `mem.total`, `mem.avail`, `wifi.link` | Temperature in °C, processor in percent, memory and Wi-Fi in percent |
| `uptime`, `emmc.health`, `remote.battery` | Seconds since it started, storage health and battery of the remote in percent |
| `capabilities.oled` | Whether the panel is OLED. An `oled` object means so too |
| `oled.panel_hours`, `oled.hours_until_comp`, `oled.hours_until_refresher`, `oled.comp_status_label` | OLED panel, in Status |
| `oled.screen_shift`, `oled.logo_dimming`, `oled.refresher_status` | OLED Care. Without the first two, `picture.screenShift` and `picture.logoLuminanceAdjust` |
| `screenSaver` | Whether the screen saver is showing |
| `alwaysReady`, `alwaysReadyOff.start`, `alwaysReadyScreen`, `quickBoot`, `wakeOnLan`, `lights.standby` | Standby settings, in System |
| `huesyncStreaming` | Hue Sync: `streaming`, `writable`, `diagnostics` and `settings` |
| `piccapCapture` | PicCap: `running` and `writable` |

In `huesyncStreaming`, Serra reads:

- `diagnostics.busy`, `diagnostics.ready.ready`, `diagnostics.ready.supported`, `diagnostics.bridge.Connected` and `diagnostics.bridge.Authorized`, to tell whether it can be changed;
- in `settings`, the keys listed for [`huesyncSetting`](#ambient-light), plus `ec_list[]` (`id`, `name`) for the entertainment areas and `_stale[]` for the settings the TV couldn't read again, which are disabled.

## Commands

Most commands go to `POST /api/control`, as an action and its value. An action that needs no value is sent with `null`.

```json
{ "action": "volume", "value": 20 }
```

### Remote and power

| Action | Value | Use |
| --- | --- | --- |
| `rcu` | `up`, `down`, `left`, `right`, `ok`, `back`, `home`, `settings`, `guide`, `info`, `red`, `green`, `yellow`, `blue`, `0` to `9` | A key of the remote |
| `channel` | `up`, `down` | Next or previous channel |
| `playback` | `rewind`, `playPause`, `stop`, `fastForward` | Playback |
| `sendText` | The text | Types on the TV |
| `keyboardKey` | `backspace`, `enter` | Deletes a character, or confirms |
| `powerOn`, `powerOff` | None | Switches on or off |
| `reboot` | None | Restarts the TV |
| `screenOn`, `screenOff` | None | Turns the screen on or off, keeping the sound |
| `input` | `livetv`, or the input's port, such as `hdmi1` | Switches input, if `/api/home/open` fails |
| `launchApp` | The app's ID | Opens an app, if `/api/home/open` fails |

### Picture and sound

| Action | Value | Use |
| --- | --- | --- |
| `volume` | `0` to `100` | Sets the volume |
| `volumeStep` | `1`, `-1` | Volume up or down |
| `mute` | `true`, `false` | Mute |
| `soundOutput` | An `id` from `sound.outputs` | Sound output |
| `backlight` | `0` to `100` | OLED light or backlight |
| `pictureMode` | A `value` from `picture.modes` | Picture mode |
| `energySaving` | `auto`, `off`, `min`, `med`, `max` | Energy saving |
| `sleepTimer` | `"off"`, `"10"`, `"30"`, `"60"`, `"90"`, `"120"` | Sleep timer, in minutes |
| `lgSetting` | `{ "id", "on" }` or `{ "id", "value" }` | One of [LG's settings](#lgs-settings) |
| `pictureReset` | None | Resets the current picture mode |

### OLED Care and screen saver

| Action | Value | Use |
| --- | --- | --- |
| `screenShift` | `true`, `false` | Screen shift |
| `logoDimming` | `off`, `light`, `strong` | Logo dimming |
| `refresherSchedule`, `refresherCancel` | None | Schedules the Pixel Refresher for the next standby, or cancels it |
| `screensaver` | None | Starts or dismisses the screen saver |
| `screensaverMode` | `{ "mode": "<id>" }` | Chooses the screen saver. Timeout: 45 seconds |

### System

| Action | Value | Use |
| --- | --- | --- |
| `alwaysReady` | `true`, `false` | Stay Connected When Off |
| `alwaysReadyOffStart` | A time, such as `"02:00"` | Start of the nightly power-down |
| `alwaysReadyScreen` | `true`, `false` | Always Ready |
| `quickBoot` | `true`, `false` | Quick Boot |
| `wakeOnLan` | `true`, `false` | Wake-on-LAN |
| `standbyLight` | `true`, `false` | Standby light |

### Ambient light

| Action | Value | Use |
| --- | --- | --- |
| `huesync` | `true`, `false` | Starts or stops Hue Sync. Timeout: 45 seconds |
| `huesyncSetting` | `{ "key", "value" }` | One of Hue Sync's settings, below. Timeout: 30 seconds |
| `piccap` | `true`, `false` | Starts or stops PicCap. Timeout: 30 seconds |

| `huesyncSetting` key | Value |
| --- | --- |
| `brightness` | `0` to `100` |
| `intensity` | `0` subtle, `1` moderate, `2` high, `3` extreme |
| `sync_mode` | `"0"` video, `"1"` game |
| `current_ec` | The `id` of an entertainment area |
| `background_lightning_video`, `background_lightning_games` | `true`, `false` |
| `auto_start`, `auto_start_notification` | `true`, `false` |

### Privacy, history and updates

| Action | Value | Use |
| --- | --- | --- |
| `privacyAllOff` | None | Turns off everything listed in Privacy. Timeout: 90 seconds |
| `setAdBlock` | `off`, `ads`, `full` | Blocks no servers, ads and tracking, or all of LG's. Timeout: 30 seconds |
| Named by `/api/privacy` | Given with it | Turns off one thing listed in [Privacy](#privacy) with an `action`. Timeout: 30 seconds |
| `setHistoryEnabled` | `true`, `false` | Keeps watch time |
| `updateCheck` | `true` | Has the TV ask GitHub for Glasshouse's latest release. Timeout: 40 seconds |
| `updateAutoCheck` | `true`, `false` | Has the TV check by itself. Timeout: 40 seconds |
| `update` | None | Installs the new version of Glasshouse. Timeout: 180 seconds |

`updateCheck` and `updateAutoCheck` answer with the same fields as [`/api/update`](#glasshouse-updates).

## Inputs and apps

### `GET /api/home/catalogue`

The inputs and apps as Glasshouse Home has them. Timeout: 12 seconds, or 20 to edit or arrange them.

| Fields | Use |
| --- | --- |
| `devices[]` | Inputs: `id`, `name`, `defaultName`, `input`, `port`, `kind`, `via`, `tuner`, `unused`, `noSignal`, `picture` |
| `apps[]` | Apps: `id`, `title` |
| `order.dev[]`, `order.app[]` | Order of the inputs and apps, by `id` |
| `bar[]` | Order on Glasshouse Bar |
| `layout.hidden.dev[]`, `layout.hidden.app[]` | Hidden inputs and apps, by `id` |
| `layout.folder[]` | Apps in the More apps folder, by `id` |
| `layout.sort.dev` | `recent` when the last opened come first |
| `enabled`, `guideTile` | The TV Guide tile, which exists only on Glasshouse Home |

If it lists neither, Serra uses `inputs` and `apps` from `/api/stats`, which can't be edited or arranged.

### `POST /api/home/open`

Opens an app (`app`) or an input (`dev`), as its tile on Glasshouse Home does.

```json
{ "kind": "dev", "id": "hdmi2" }
```

If it fails, Serra tries the `input` or `launchApp` [command](#remote-and-power).

### `POST /api/home/layout`

Serra sends only the fields that change.

| Field | Value |
| --- | --- |
| `order` | `{ "dev": […], "app": […] }`, with the IDs in their new order |
| `sort` | `{ "dev": "custom" }` or `{ "dev": "recent" }`; `{ "app": "custom" }` when apps are arranged |
| `hidden` | `{ "dev": […] }`, with all the hidden inputs |
| `deviceNames` | `{ "<id>": "New name" }`, up to 60 characters. An empty name goes back to the standard one |

When the inputs or apps are arranged, Serra reads the order again first and leaves the ones it doesn't show, such as hidden ones, in their places.

### Pictures of the inputs

- `POST /api/home/card-icons/upload?name=<name>`: the body is a square PNG, sent as `image/png`. Timeout: 30 seconds.
- `POST /api/home/card-icons/remove`: `{ "name": "<name>" }`.

The name is the `name` parameter in the address of the input's current picture. Without one, it is `tile-input.` followed by the input's `id`, with characters other than letters, numbers, `.`, `_` and `-` replaced by `.`, up to 128 characters.

### Apps in memory

- `GET /api/apps`: Serra reads `running[]` (`id`).
- `POST /api/apps/close`: `{ "id": "<app>" }`.

### Images

- `GET /api/apps/icon?id=<app>`: an app's icon.
- The `picture` of an input and the `logo` of a channel are addresses given by the TV, such as `/api/iptv/logo?pl=…`. Serra loads them only if they start with `/api/`.

### `GET /api/hdmi`

What each HDMI port receives. Read every 5 seconds while its page is open. Timeout: 20 seconds.

| Fields of `inputs[]` | Use |
| --- | --- |
| `port`, `label`, `earc` | Number, name and eARC |
| `active`, `deviceSeen`, `cableOnly` | Whether it is on screen, and whether something is connected |
| `link.powered`, `link.locked` | State of the link |
| `link.width`, `link.height`, `link.refreshHz`, `link.chroma`, `link.bpc` | Resolution, refresh rate and color |
| `link.payloadGbps`, `link.link.rawGbps` | Bandwidth used and available |
| `link.hdcp` | Copy protection |
| `link.vrr`, `link.vrrMinHz`, `link.vrrMaxHz`, `link.allm`, `link.qms`, `link.dsc`, `link.dolby` | Features in use |
| `link.errors`, `link.errorsAtLeast` | Link errors |
| `link.connectedAt`, `link.steadyAt` | When it was connected and when the picture became steady, in milliseconds since 1970 |
| `signal.resolution`, `signal.refreshHz` | Used where `link` doesn't have them |

## Touchpad

`/api/pointer` takes the finger's movement (`App/Services/PointerLink.swift`). With `pointerTransport` set to `websocket`, Serra sends it as text messages to `ws://<TV>:<port>/api/pointer`, with the same headers as its other requests, at most about every 16 milliseconds. Otherwise it sends the same JSON by `POST`, at most about every 60 milliseconds.

```json
{ "move": [{ "dx": 12, "dy": -4 }] }
```

```json
{ "scroll": { "dx": 0, "dy": 3 } }
```

```json
{ "click": true }
```

Movement and scrolling can travel in the same message.

## LG's settings

- `GET /api/picture`: the picture settings.
- `GET /api/lgsettings?section=<names>`: the others, with the sections separated by commas. Serra asks for `sound,equaliser`, `game`, `hdmi`, `devices`, `timers`, `subtitles,accessibility` and `pointer`.

Adjust reads `/api/picture` and the `sound` section too, for the settings it shows itself: `contrast`, `brightness`, `color`, `truMotionMode`, `soundMode`, `autoVolume` and `supportATMOS`.

Both wait 15 seconds and answer with `rows[]`, from which Serra draws the page:

| Field | Use |
| --- | --- |
| `id` | Name of the setting, sent back to change it |
| `type` | `switch`, `choice` or `number`. Other types are left to the web dashboard |
| `title`, `desc` | Name and description, already translated by the TV |
| `section`, `group`, `port` | How the rows are grouped |
| `on` | State of a `switch` |
| `value` | Value of a `choice` or `number` |
| `choices[]` (`value`, `label`, `active`) | Choices |
| `min`, `max`, `track` | Range, and how to write its values |
| `active` | `false` when it isn't available for what is on screen |
| `needs` | The setting that must be on for this one to show |

Changes go through the `lgSetting` [command](#picture-and-sound):

```json
{ "action": "lgSetting", "value": { "id": "contrast", "value": 85 } }
```

## Privacy and screen saver

### Privacy

`GET /api/privacy`. Timeout: 25 seconds.

| Fields | Use |
| --- | --- |
| `simple.total` | How many things are still on |
| `simple.areas[]` (`name`, `detail`, `items[]`) | What is still on, by subject |
| `adblock.mode` | `off`, `ads` or `full` |

Each item has a `label` and says how to turn itself off:

- with `service`, Serra sends `POST /api/services/toggle` with `{ "id": "<service>", "disabled": true }`, and waits the usual 15 seconds;
- with `action` and `value`, it sends them to `/api/control` as they are, and waits 30 seconds.

### Screen saver

`GET /api/screensaver`. Timeout: 15 seconds. Serra reads `current` and `modes[]` (`id`, `label`, `available`). The choice is sent with the `screensaverMode` [command](#oled-care-and-screen-saver).

## Switching off by itself

For both paths, `GET` waits 20 seconds, `POST` sends only the fields that change, and the answer has the same fields as the `GET`.

### Remote not used

`GET` and `POST /api/idlepoweroff`

| Field | Use | Can be changed |
| --- | --- | --- |
| `minutes` | Time before switching off. `0` is never | Yes |
| `volumeCounts` | Whether the volume keys count as use | Yes |
| `skipGame` | Whether to stay on in game mode | Yes |
| `choices[]` | Times to choose from, in minutes | No |
| `supported`, `writable`, `allowPower` | Whether it can work and be changed | No |

### Screen time limits

`GET` and `POST /api/screentime`

Serra reads these fields, and changes the ones in `settings` by sending them on their own, as in `{ "dailyMinutes": 120 }`:

| Field | Use |
| --- | --- |
| `settings.enabled` | Whether the limits are on |
| `settings.dailyMinutes` | Daily limit. `0` is none |
| `settings.bedtimeStart`, `settings.bedtimeEnd` | Bedtime, such as `"22:00"` and `"07:00"`. Empty is none |
| `settings.action` | What happens at the TV's limits: `off`, `screenOff` or `warn` |
| `settings.apps` | Minutes for each app or input, as in `{ "netflix": 60 }`. Always sent whole |
| `settings.appAction` | What happens at their limits: `home`, `off`, `screenOff` or `warn` |
| `choices[]` (`key`, `title`, `today`) | Apps and inputs to limit, with the seconds watched today |
| `watchedToday` | Seconds watched today |
| `historyOn` | Whether watch time is kept, which the limits need |
| `clockSet`, `homeApp`, `writable`, `allowPower` | What can work and be changed |

## Charts and history

All three wait 15 seconds. Times are in milliseconds since 1970, unless noted.

### Performance

`GET /api/perf?range=<range>`, with `5m`, `1h` or `24h`. Read every 5 seconds while its page is open, or every 60 with `24h`.

| Fields | Use |
| --- | --- |
| `from`, `now`, `since` | Start and end of the charts, and when the readings began |
| `step` | Time between readings, in milliseconds |
| `memTotal` | Total memory, in the same unit as `samples.mem` |
| `samples` | One list each for `t` (time), `cpu` (percent), `mem`, `rx` and `tx` (bytes per second) and `temp` (°C) |
| `events[]`, `before` | What was on, as in [Activity](#activity), and the last event before `from` |

### Watch time

`GET /api/history?days=31`. Read every 30 seconds while its page is open.

| Fields | Use |
| --- | --- |
| `enabled` | Whether watch time is kept. Changed with the `setHistoryEnabled` [command](#privacy-history-and-updates) |
| `clockSet` | Whether the TV's clock is set |
| `hours` | Seconds for each app or input, by UTC hour: `{ "2026-10-14T19": { "netflix": 1800 } }`. `screen_off` and `screen_saver` are counted apart |
| `titles` | Names of the apps and inputs |

### Activity

`GET /api/tv-activity`. Read every 10 seconds while its page is open. Each of `events[]` has:

| Field | Use |
| --- | --- |
| `t` | When it happened |
| `kind` | `app`, `on`, `off`, `screenOff`, `saverStart` or `saverEnd` |
| `title`, `key` | Name of the app or input; `key` where there is no `title` |
| `input` | Whether it is an input |

## Channels

### `GET /api/iptv/lineup`

Timeout: 20 seconds. Read again every 4 seconds while a section is still being read.

| Fields | Use |
| --- | --- |
| `channels[]` | `id`, `pl` (source), `key`, `sid` (section), `name`, `number`, `logo`, `fav`, `radio`, `locked`, `sources[]` (`id`) |
| `channels[].missing`, `.pending`, `.unplayable` | Why a channel can't be opened. `unplayable` can be `drm`, `offline`, `blocked`, `gone` or another reason |
| `sections[]` (`id`, `name`, `group`, `tuner`, `state`) | Sections. `state` is `pending` while one is being read |
| `favourites[]` | IDs of the favorites |
| `lists[]` (`id`, `name`, `ids[]`) | The user's own lists |

### `GET /api/iptv/nowplaying`

Serra reads `nowPlaying.id`, every 10 seconds while the page is open.

### `POST /api/iptv/play`

Timeout: 60 seconds, since the first time the TV may have to install its player.

```json
{ "pl": "p1", "key": "a1", "token": "…" }
```

`token` is sent only for a locked channel, after its PIN. `error` can be `pin` (the PIN is needed), `channel` (it no longer exists) or `refused` (the TV couldn't open it).

### `POST /api/iptv/pin`

```json
{ "action": "check", "pin": "1234" }
```

Answers with a `token` for `/api/iptv/play`. `error` can be `wrong`, `wait` (too many tries) or `none` (no PIN is set). Serra saves neither the PIN nor the token.

## Glasshouse updates

`GET /api/update` tells what the TV already knows, without having it ask GitHub. Serra reads it when it connects, every 10 minutes, when the version of Glasshouse changes and when Glasshouse Update opens. If it fails, Serra tries again after a minute. After reading it, if `autoCheck` is on and an hour has passed since the last time, Serra also sends `updateCheck`, so a new version shows sooner than with the TV’s own daily check.

| Field | Use |
| --- | --- |
| `installed`, `latest` | Installed and latest version |
| `available` | Whether there is an update |
| `notes` | What's new |
| `autoCheck` | Whether the TV checks by itself |
| `state` | `checking`, `downloading` or `installing` while the TV is at work; `installed` once the new version is in place and the restart is next. Otherwise `idle`, `available`, `current`, `offline` or `error` |

While an update is installed, Serra reads it every second for its `state`, then, once the `update` command has answered, every 1.5 seconds until `installed` is the new version. If that answer is lost, a `state` of `installed` counts as one. The `update` command answers with `updated` (`false` if there was nothing newer) and `latest`. Glasshouse doesn't tell a percentage, so the bar is an estimate within each step.

Checking and installing are [commands](#privacy-history-and-updates).

## Web dashboard

What Serra doesn't draw itself opens in Glasshouse's own pages, inside the app (`App/Views/DashboardView.swift`):

```
http://<TV>:<port>/?k=<token>&lang=en&tab=<tab>
```

`<port>` is the TV's own, 8080 unless its address has another. The page has 20 seconds to load, and its request carries neither `X-Glasshouse-Lang` nor `Authorization`: the language and token are in the address.

`k` is there only with a token. After a sign-in with the password, the page gets the `glasshouse_signin` cookie instead.

Serra opens these tabs: `advanced`, `ambient`, `apps`, `home`, `inputs`, `iptv`, `metrics`, `mqtt`, `oledcare`, `privacy`, `remote`, `screensaver`, `server` and `tools`. The requests those pages make are Glasshouse's own and aren't listed here.

## Keeping this page up to date

When a version of Serra adds, changes or removes a request, update this page in the same pull request, along with the demo TV in `App/Services/DemoTV.swift`, which answers in place of Glasshouse.

To list the paths and actions in the code:

```bash
grep -rnE '"/api/' App --include='*.swift'
grep -rnE '(run|send|control)\(' App --include='*.swift'
```
