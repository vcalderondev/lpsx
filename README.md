# LPSX

![LPSX](https://lpsx.dev/brand/logo-front.svg)

A lightweight game frontend for the PlayStation Classic.

**Website, screenshots and library manager: [lpsx.dev](https://lpsx.dev/)** ·
made by [Víctor Calderón](https://vcalderon.dev/)

- flat dashboard (OpenGL ES 3.0): full-screen game art, system tabs, the game's title with
  its facts as chips, a shelf of covers moved by springs; the focused cover, the selected
  system and the title block are lit in the colour of the selected game's cover
- systems: PlayStation, the console's built-in games, PlayStation Portable, Nintendo 64,
  NES, Super Nintendo, Mega Drive / Genesis, PC Engine / TurboGrafx-16, Game Boy / Color,
  Game Boy Advance, Arcade and homebrew apps, each declared by one file (docs/systems.md)
- system tabs with an animated switch (L2/R2), pages of games (L1/R1)
- "play" animation: a flat illustration of the system's machine, the game's disc or
  cartridge goes into it, and it fades out
- per-game background image (`games/<n>/background.jpg|png`) at ~30 % opacity,
  crossfaded and decoded on a worker thread so browsing never stutters
- launches games in RetroArch and comes back to the same game afterwards; a game starts
  without RetroArch's banners or debug lines, and RetroArch's in-game menu (Select + Start)
  wears LPSX's look: Outfit, flat navy-black, a white focus ring, LPSX's switches and the
  PlayStation button glyphs (Ozone's "LPSX" theme from psc-platform)
- LPSX's own emulators: the NES, the Super Nintendo, the Game Boy Advance and the Mega
  Drive run in lpsx-play, LPSX's game runner, with LPSX's emulators (lpsx-nes, lpsx-snes,
  lpsx-gba, lpsx-md) instead of RetroArch's cores. A game
  they cannot run yet (a SNES coprocessor chip such as DSP, Super FX or SA-1, a SNES ROM over
  4 MB, a NES mapper they lack, a `.zip`) starts in RetroArch's core instead. Settings →
  Library → Emulators picks RetroArch for a system instead. Both use the same save files
  (`<saves>/<game>.srm`, the same bytes), so a game keeps its progress either way; the
  first time LPSX's emulator runs a game, RetroArch's save is also copied to
  `<saves>/retroarch-backup/`. Save states do not carry over between the two: each
  emulator keeps its own (LPSX's in `<states>/native/`). In such a game, OPEN or PS brings LPSX's own
  pause screen: the game as a tile, a timeline of the last minutes to go back to (one
  picture a second), continue, save a state, reset, save and exit, quit
- Game Boy Advance ROM hacks that omit the SDK RTC ID string keep their clock: lpsx-gba
  finds the S-3511 on the GPIO port and passes the hardware accuracy checks hacks such
  as Pokémon R.O.W.E. use (timer counter reads, ARM instruction prefetch)
- small: a single <!-- lpsx-size -->~493 KB<!-- /lpsx-size --> binary; only covers near
  the selection stay in memory
- translated UI: English (default), Spanish, Portuguese, French, German, Italian
- game menu on Start: favourites (shown as their own row) and folders (a tile at the start of
  each system's row, a 2 x 2 grid of its covers: Cross opens it, Circle goes back), and "Save and exit"
  on OPEN with a "continue where you left off?" question on the next Play.
  Choose **Add to a folder → New folder…** and confirm with Start or **Done**.
  The selected game goes into the new folder. Removing its last game deletes the folder.
- profiles with their own memory cards and save states, and per-profile play statistics
- game details on Down: the box, the game's logo (or its title), hours played, sessions and
  the last time, the description, genre, players, region, size, the emulator that runs it
  and the active profile's save status. A tall logo scales down to leave room for the
  description when the facts take three rows.
- settings panel laid out like a console's: profile, display (output resolution,
  CRT filter,
  theme, per-system graphics presets, screensaver and game demos), sound (audio output:
  HDMI, USB or Bluetooth; menu music, interface sounds), network (Wi-Fi, USB Ethernet),
  Bluetooth (controllers, keyboards, headphones...), library and system (language, system
  update, date and time, Sony's stock kernel restore, kernel patches, about)
- system update over Wi-Fi or cable: only what changed is downloaded and verified, installed
  at a restart, saves and settings untouched
- with no controller connected, a quiet screen (the logo, one line on what to do, a
  controller in outline) that pairs a Bluetooth controller by itself when a USB Bluetooth
  receiver is there, and leaves as soon as a controller connects by cable or over the air;
  Bluetooth's state is its glyph in the status bar
- CRT filter for the dashboard and the games (Off, Soft, Strong)
- USB transfer between the LPSX stick and a second USB drive, and a library check that
  reports broken games
- native ports (games recompiled to run on the console, `games/<id>-native/`), homebrew
  apps (`layout = apps`, docs/systems.md) and themes (docs/themes.md; three ship with it: Sunset, Mono and Retro, a 1990s console look)

Target: SDL2 2.0.4 (or SDL3 3.4 through sdl2-compat), SDL2_image 2.0.1, SDL2_ttf 2.0.14,
OpenGL ES 3.0 on a PowerVR GE8300, Wayland (Weston 16 from LPSX's overlay, or the stock
Weston 1.11), glibc 2.24, Cortex-A35 (armhf), 1 GB RAM.

## What LPSX upgrades on the console

Nothing is written to the console's internal memory: the new graphics stack is unpacked
to RAM at every boot and mounted over `/usr` (overlayfs), and RetroArch and the cores run
from the USB stick. Built from upstream sources by
[psc-platform](https://github.com/vcalderondev/psc-platform).

| Component | Stock console (Sony) | With Project Eris | LPSX | How |
|---|---|---|---|---|
| Wayland (`libwayland-client`, `-server`, `-cursor`) | 1.12 | 1.12 | **1.26.0** | overlay on `/usr` (RAM) |
| wayland-protocols | — | — | **1.45** (1.46 for Weston 16) | build only |
| Compositor | Weston 1.11.0 | Weston 1.11.0 | **Weston 16.0.2** | overlay on `/usr` (RAM) |
| libdrm | 2.4.6x | 2.4.6x | **2.4.124** (with Weston 16 only) | overlay on `/usr` (RAM) |
| libseat | — | — | **0.9.1** (with Weston 16 only) | overlay on `/usr` (RAM) |
| libdisplay-info | — | — | **0.2.0** (static, in Weston 16) | overlay on `/usr` (RAM) |
| RetroArch | — (Sony's own `pcsx`) | 1.8.8 | **1.22.2** | USB (`lpsx/retroarch`) |
| PCSX-ReARMed | — | PSC fork (2019) | **upstream** `libretro/pcsx_rearmed` (2026-10) | USB (`lpsx/cores`) |
| Joypad profiles | — | RetroArch 1.8.8 set | **v1.22.0** | USB |
| Boot hook | — | Eris' loader | **LPSX's payload** (RAM only) | USB (`d8781dae-…/`) |
| overlayfs, xpad | not in the kernel | flashed Eris kernel | **modules from RAM** (stock kernel) | USB (in the payload) |

Kept from the console, unchanged: Linux 4.4.22, glibc 2.24, the PowerVR GE8300 driver
(DDK 1.9) with its Mesa 17 EGL / GLES / `libgbm` (closed, it cannot be replaced; a gbm
compat shim covers what Weston 16 needs), `libwayland-egl` (the old layout that EGL
expects), SDL 2.0.4, ALSA, udev and libxkbcommon.

## Build

Requires psc-platform's toolchain for the console (GCC targeting armhf / glibc 2.24,
linking against the console's own libraries, exposed as `psc-env` + `psc-check`). With
this checkout as `lpsx/`:

```sh
$PSC_TOOLCHAIN/psc sh lpsx/build.sh      # -> lpsx/out/lpsx, lpsx/out/lpsx-buttons
```

Each build also writes the binary's size into this README (the feature list).

## Install

From a release (no Project Eris, any PlayStation Classic):
1. Format a USB stick FAT32 with the name `SONY`. exFAT works only on consoles already
   modded with Project Eris or BleemSync.
2. Unzip `lpsx-vX.Y.Z.zip` from
   [Releases](https://github.com/vcalderondev/lpsx/releases) at the root of the stick.
3. Plug it in and power on.

The zip carries LPSX's own boot payload (`d8781dae-…/LDIAG.BIN`, from psc-platform's
`boot/`). Sony's USB hook runs it from the stick: it shows the splash and starts LPSX
from RAM, and writes nothing to the console. To get the original menu back, create an
empty `lpsx/disable-boot` on the stick.

From a checkout, onto an existing stick:

```sh
tools/install.sh --cores <dir with *_libretro.so>   # -> USB:/lpsx
tools/install.sh --bg psx/22 re3.jpg                # optional per-game background
```

USB layout:

```
/lpsx/lpsx                  frontend binary
/lpsx/boot.sh                boot entry: takes over the display, runs a session,
                              falls back to the stock Sony menu when it ends
/lpsx/run.sh                 session loop (frontend <-> RetroArch)
/lpsx/lpsx-buttons          console buttons daemon, demo watcher, game watchdog
/lpsx/power.sh, net.sh,      power button, Connections (Wi-Fi, Bluetooth, Ethernet),
  kernel.sh                   kernel check, stock kernel restore, kernel patch profiles
/lpsx/kernel/                BOOTIMG1-lpsx-otg.img for rear boot and USB suspend
/lpsx/kernel-write-ok       empty file created by the user to allow kernel writes
/lpsx/compositor/            Wayland + Weston 16 (and SDL3, network) packages, unpacked
                              to RAM at boot
/lpsx/retroarch/             RetroArch 1.22, its config (psc/retroarch.cfg) and joypad
                              profiles; assets/: its menu in LPSX's look (ozone/: Outfit and
                              the theme's art, xmb/monochrome/png/: the button glyphs;
                              scripts/ra-assets.sh)
/lpsx/lpsx.conf             optional: RETROARCH=..., LPSX_MAIN_SAVES/STATES,
                              LPSX_CORE_OPT_DIR, run_retroarch() override
/lpsx/gamecontrollerdb.txt   controller mappings
/lpsx/assets/                runtime art (assets/README.md): splash.png, glyphs/<name>.png,
                              fonts/{regular,bold}.ttf (optional, default: the system
                              Liberation Sans), launch/<key>/ (the launch's illustrations),
                              systems/<id>/logo.png and sounds;
                              installs that keep icons/, fonts/ and systems/<id>/ art
                              directly under /lpsx still work (fallback)
/lpsx/cores/*.so             libretro cores (PlayStation: pcsx_rearmed_libretro.so)
/lpsx/lpsx-play             LPSX's game runner for its own emulators (built in lpsx-play)
/lpsx/engines/lpsx-<id>.so   LPSX's own emulators (NES: lpsx-nes.so, SNES: lpsx-snes.so,
                              GBA: lpsx-gba.so, Mega Drive: lpsx-md.so, each built in its
                              own repository)
/lpsx/shaders/               CRT filter presets for RetroArch
/lpsx/themes/<id>/           themes (docs/themes.md)
/lpsx/state.txt, logs/       last selection, logs (lpsx.log and buttons.log are fsync'ed
                              at most once per second, at once for error lines, and at
                              exit, so they survive a power-off on the exFAT stick)
/lpsx/settings.ini           settings (key=value; created with the defaults on first exit)
/lpsx/modules/state.ini      which modules are on (<id>=1|0; written by Settings > Modules;
                              a module with no line uses its default, docs/modules.md)
/lpsx/lang/<code>.lang       UI translations (es, en, pt, fr, de, it)
/lpsx/profiles/<id>/         one folder per extra profile: profile.ini, saves/, states/
/lpsx/systems/<id>.ini       one declaration per system (docs/systems.md)
/lpsx/systems/psxstock.games metadata of the console's built-in games (layout = stock)
/games/<id>/...               one library per system (native ports: /games/<id>-native/), e.g.
/games/psx/<n>/Game.ini, <disc>.cue, <disc>.png, disc.png, background.jpg
                              (+ logo.png, description.txt: the game's details)
/games/snes/<name>.sfc, <name>.png, <name>-cart.png, <name>-background.jpg
                              (+ <name>.ini, <name>-logo.png, <name>-description.txt)
/games/pce/<name>.pce         PC Engine / TurboGrafx-16 HuCards (.pce or .zip, Beetle PCE Fast)
```

At power-on the console's USB loader must hand control to `/lpsx/boot.sh`
(it never returns; the loader reboots when it does). `run.sh` alone starts a
session from an already running system.

## Languages and settings

The UI language comes from `language=` in `/lpsx/settings.ini` (default `en`; a new
install asks for it on its first start); any
`<code>.lang` in `/lpsx/lang/` can be chosen. A `.lang` file is UTF-8, one
`key = value` per line, `#` comments, `\n` for a line break, and named placeholders
in braces (`{n}`, `{name}`, `{system}`, `{title}`) that a translation may reorder.
Keys missing in a language fall back to English, then to the key itself.
To add a language, copy `dist/lang/es.lang`, translate the values (including
`lang.name`) and run `tools/check-lang.sh`, which checks that every file has exactly
the Spanish key set and keeps its placeholders.

`settings.ini` holds one `key=value` per line; unknown keys are kept. Keys:
`language`, `profile`, `screensaver_minutes` (0 = off), `demo_enabled`, `demo_seconds`,
`attract_demo_delay`, `graphics.<system id>` (`original` / `enhanced` / `native`),
`emulator.<system id>` (`retroarch` / `lpsx`; default: the system's `[launch] runner`),
`show_stock_games` (`0`/`1`), `music`, `music_volume`, `ui_sounds`, `display`
(`720p` / `1080p` / `640x480` / `720x480` / `800x600` / `1024x768` / `1280x960`), `theme`,
`crt` (`off` / `soft` / `strong`), `crt_shader` (`fast`, the default, / `quality`),
`crt_pass` (`pixel`, the default, / `mesh`), `wifi`, `bluetooth`, `net_time`, `audio_out`
(`auto`, an ALSA card id or `bt_<address>`), `update_auto` (`0`/`1`), `update_last`, `sdl`
(`stock` turns SDL3 off), `welcome_hide`, `language_asked`, `version`.
It is written atomically (temporary file + rename) and only when something changed.

## RetroArch in game

With Weston 16, press OPEN or the controller's PS button during a RetroArch game
to continue, change discs in a multi-disc game, save and exit, or exit without
a resume point. LPSX uses the same Wayland session as the game. If the console
falls back to stock Weston, RetroArch uses KMS directly and the LPSX pause menu
is unavailable. Check `lpsx/logs/session.log` for the video backend and
`lpsx/logs/dialog.log` for the latest dialog session.

Start + Select in a game opens RetroArch's menu (quick menu: resume, save states, disc,
core options, controls, quit). It is RetroArch's Ozone menu with the **LPSX** colour
theme that psc-platform adds to it, set up by `psc/retroarch.cfg`: flat navy-black at 90 %
over the paused game, Outfit (title 34, rows 21, descriptions and hints 17 px at 720p,
x1.5 at 1080p), a white focus ring around the selected row, LPSX's switch for on / off
values and an accent dot for the chosen item, no row icons, and the PlayStation button
glyphs in the hints. Its fonts and art are installed in `lpsx/retroarch/assets/`
(`scripts/ra-assets.sh`; the theme's art is drawn by `tools/make-ra-theme.py`).

The quick menu shows the game's cover on the right, the same image the shelf shows, from
any of LPSX's game layouts (`<game>.png`, `cover.png` / `icon.png`, BleemSync's
`<disc>.png`, `Game.ini` folders): LPSX puts its path in the launch request (`cover=`)
and `run.sh` hands it to RetroArch as `LPSX_RA_COVER`. Nothing is copied into RetroArch's
own thumbnail folders. A game without a cover has no panel. (With RetroArch's state
screenshots on, `savestate_thumbnail_enable`, off by default on the console, the Save state
and Load state rows would show the state's screenshot there instead.)

On-screen messages are limited to what answers something the player did or must fix:

| Shown | Not shown |
|---|---|
| a state saved or loaded from the menu | the "content loaded" banner when a game starts |
| a disc ejected, inserted or changed | "controller configured in port N" |
| a screenshot taken, fast forward | remap / override / initial disc / patch / refresh-rate lines |
| cheats applied | FPS, frame count, memory and statistics |
| a pad RetroArch cannot map | the PlayStation core's BIOS and hack notices (`pcsx_rearmed_display_info`, set by `systems/psx.ini`) |
| | the state loaded when a game resumes after **Save and exit** (`run.sh`) |

## Enhanced graphics

Settings → Graphics lists every system whose declaration has a `[graphics]` section
(see `docs/systems.md`) and switches it between Original, Enhanced and, where the system
declares it, Native. PlayStation
Enhanced turns on PCSX-ReARMed's high-resolution renderer (some games may run slower);
the other shipped systems smooth the picture with RetroArch's bilinear filter. The
choice is applied at every launch: `run.sh` merges the core options into RetroArch's
per-core `.opt` file (keeping a `.lpsx-bak` copy of the original) and passes the
RetroArch overrides in the extra config.

## Display

In Settings → Display, use Left or Right on **Output resolution** to cycle through
640×480, 720×480, 800×600, 1024×768, 1280×960, 1280×720, and 1920×1080.
The selector labels 640×480, 800×600, 1024×768, and 1280×960 with **4:3**. Select
**Apply resolution** to preview it. The screen goes blank briefly while Weston and
the dashboard reopen. Select **Keep** within 15 seconds to save the choice to
`display=` in `settings.ini`. Cancel or let the preview expire to restore the
previous mode.

If unplugging HDMI closes the dashboard, LPSX restarts its display session.
Reconnect HDMI to return to the dashboard.

The console's HDMI driver does not read EDID. LPSX supplies the CEA-861 timings
for 720×480 and 1920×1080 and VESA DMT timings for the 4:3 modes. If a saved mode cannot be
set on boot, LPSX falls back to 720p. The dashboard preserves its 1280x720
logical layout and fits it inside the output. Games retain their own aspect ratios.

## CRT filter

Settings → Display → CRT filter (`crt=` in `settings.ini`: Off, Soft, Strong) gives the
dashboard and the games the look of a CRT: gaussian scanlines that widen on bright
pixels, an aperture grille, a slight curvature with rounded edges, halation and a
vignette. Soft keeps the picture bright and nearly flat; Strong is a curved consumer TV.
The dashboard draws it as one extra pass (`src/crt.c`); the games use the RetroArch
presets `lpsx/shaders/crt-lpsx-{soft,strong}.glslp`, which `run.sh` hands over with
`--set-shader` (`LPSX_RA_SHADER`), so a custom `run_retroarch()` in `lpsx.conf` must pass
`--set-shader "$LPSX_RA_SHADER"` when it is set. Without the presets the game runs
unfiltered (logged in `session.log`). Implementation details: `docs/crt-filter.md`.

## Profiles

Each profile has its own memory cards and save states. `main` (shown as
"Principal") always exists and keeps the save folders RetroArch already uses
(`LPSX_MAIN_SAVES` / `LPSX_MAIN_STATES` in `lpsx.conf`; when unset, RetroArch's own
config decides), so existing saves are never lost. Up to 7 more profiles (ids `p1`…`p9`, the lowest free one)
are created in the settings panel; each gets `/lpsx/profiles/<id>/profile.ini`
(`name`, `color`, `created`), `saves/` and `states/`, and every game launched under it
starts with an empty memory card. The active profile (`profile=` in `settings.ini`) is
shown at the top right and on the back of the case. Deleting a profile asks for
confirmation and removes its folder with all its saves; `main` cannot be deleted.

Launch request: the frontend exits with code 10 after writing `/tmp/lpsx-launch`
as `key=value` lines (`version=2`, `core`, `content`, `system`, `title`, `profile`,
`mode`, `demo_seconds`). `run.sh` parses it (the old two-line form still works),
picks the profile's save folders and writes them to `/tmp/lpsx-ra-extra.cfg`, whose
path is exported as `LPSX_RA_EXTRA`; the default `run_retroarch()` passes it with
`--appendconfig`, and a `lpsx.conf` override must pass it with `--appendconfig` too
(RetroArch keeps the first copy of a key within one file, so concatenating it after
`retroarch.cfg` does not work).

## Screensaver and game demos

After `screensaver_minutes` without input (settings panel, Screensaver page; Never
turns it off) the carousel dims into an attract scene, like an arcade cabinet: it
rotates through the games and systems on its own, the ambient light cycles colour and
a localized PRESS START blinks. Any button brings back the game that was selected
before, without launching anything.

With game demos on, after `attract_demo_delay` seconds of attract the frontend picks
a game of a system that allows demos (`[demo] allowed = 1`, see docs/systems.md;
shipped: PlayStation and Arcade) and exits with code **11** after writing a
`mode=demo` launch request. `run.sh` runs it as an ephemeral session: saves and save
states in `/tmp/lpsx-demo` (removed afterwards), auto save/load states, history and
play-time logs off, never the profile folders. `lpsx-buttons --demo-watch <seconds>
--pid <pid>` stops RetroArch when the demo time (`demo_seconds`, or the system's
`[demo] seconds`) is over or a button is pressed; the frontend then comes back with
`--attract` (the scene resumes) or `--focus-demo` (the carousel, with the demoed game
selected). Without `lpsx-buttons` the demo only ends by time. "Preview now" on the
Screensaver page starts the scene at once.

## Controls

| Input | Action |
|---|---|
| D-pad left/right (hold to scroll) | browse |
| L1 / R1 | previous / next page of games |
| L2 / R2 | previous / next system |
| D-pad down, on a game | its details (Up or Circle closes them, Cross plays, Start opens the game menu) |
| D-pad up / down | move the focus: games, system tabs (left / right change the system), profile (Cross opens its settings) |
| Cross | play |
| Triangle, or Select tapped alone | open the settings panel |
| Start | game menu (favourites, folders) |
| Select + Start | leave LPSX (opens the stock Sony menu) |
| PS / Home | back to the games (closes what is open); in a game, the same as the console's OPEN button |
| Select + Start, in a game of LPSX's emulator | the same as OPEN: its pause screen (for controllers without a PS button) |

Inside the settings panel: D-pad moves and changes values (left/right), Cross
selects, Circle or Square goes back (closes the panel on the first page), Triangle
closes. The on-screen keyboard (profile names): Cross types, Square erases, Start
accepts, Triangle cancels. On a USB keyboard: arrows, Enter, Tab or F1 (settings),
Backspace (back), Escape (leave).

## Settings panel

Seven categories on the left; a row with › opens a sub-page in the same card, and Circle
goes back to the row it came from. Rows are grouped under small headers and each one says
what it does under its label; choices of two or three values are a segmented control, on /
off ones a switch. The foot of the card holds the rest of the focused row's description, or
the page's note.

**Profile** (switch, create, rename, colour, avatar, delete), **Display** (output resolution with a live preview; CRT filter live, the theme as a swatch per theme with "Apply the theme" (restart)
when another one is chosen; sub-pages **Graphics**: per-system presets, empty
until a system declares them, and **Screensaver**: start after Never/1–30 min, game demos
on/off, length of each demo, preview), **Sound** (menu music, its volume, interface
sounds; sub-page **Audio output**: HDMI, a USB audio card or paired Bluetooth headphones;
the sound moves to a Bluetooth headset or speaker when its A2DP playback connection is
ready. LPSX tries to reconnect the selected paired Bluetooth output when Bluetooth starts.
The selection also applies to RetroArch and to native games and homebrew that open the
default ALSA playback device),
**Network** (Wi-Fi and its networks, USB Ethernet), **Bluetooth** (paired devices, add a
device), **Library** (built-in games Hidden / Visible, rescanned live; library check; USB
transfer; sub-page **Emulators**: LPSX or RetroArch for each system that has both (NES,
Super Nintendo, Game Boy Advance, Mega Drive; LPSX by default),
from the next game), **Modules** (switch Wi-Fi, network cable and Bluetooth on or off, each with a
short description; Network and Bluetooth leave the rail while their modules are off, see
[docs/modules.md](docs/modules.md)) and **System** (sub-pages **Language**, applied live, **System update**, **Date
and time** and **About**: version, games, systems, profiles, free space on the USB; the
kernel card; **Kernel patches**, see below; restart or power off the console). Wi-Fi and Bluetooth only offer networks and devices
once switched on with a USB adapter plugged in. Wi-Fi and Bluetooth automatic bring-up starts
only after the dashboard has been presented. Startup checks and hot-plug retries stay silent
when an adapter is absent or cannot start; the connection status still reports it, and a toast
appears only when the user asks to switch that radio on. Changes are written to `settings.ini` when the panel closes.

### Console power

**POWER** asks Sony to suspend to RAM when the session runs from RAM. Press it
again to wake the console. If the stick fails to remount after wake, LPSX
requests a restart.

Under **Settings → System → Power**, both actions ask for confirmation.

- **Power off the console** uses Sony’s startup standby without scheduling a
  wake. Press POWER to turn the console back on.
- **Restart the console** waits for USB writers to exit, then asks systemd
  to set a one-shot RTC alarm after services stop and volumes unmount.
  The 10-second alarm wakes Sony’s startup standby. The full boot takes
  longer. If the temporary hook is unavailable, LPSX sets the alarm before
  requesting the reboot. Display, module and kernel restarts
  and software updates use the same path. LPSX preserves an existing RTC
  alarm. If the console stays in standby after a minute, press POWER.

Compare `boot_id` lines in `lpsx/logs/boot.log` across sessions. A new ID means
a new kernel boot. The same log records the requested RTC wake and the next
boot's clock initialization. See `lpsx/logs/suspend.log` for POWER events.

### Kernel patches

Open **Settings → System → Kernel patches**. **Boot from the rear port** is
one patch. It enables the rear micro-USB host at boot and includes the USB
suspend correction. Use a powered OTG adapter. Updating LPSX on the USB
drive leaves the installed kernel unchanged. For the OTG power fix, install
the updated patch even if you previously enabled rear boot. First create an
empty file named `lpsx/kernel-write-ok` on the USB drive to enable writes.
Keep power connected until verification finishes.

- Select **Boot from the rear port** and **Apply changes** to install the
  verified image from `lpsx/kernel/BOOTIMG1-lpsx-otg.img`.
- The patch version is independent of the LPSX version. Settings identifies
  the installed image from `BOOTIMG1`. When the USB holds a verified newer
  build, the page shows **Outdated** and **Update to** with the target version.
  Leave the option selected to upgrade directly.
- Clear the option and apply to restore Sony’s kernel. Move the boot drive
  to a front port for the next start. The **Kernel** row also offers rollback
  from a saved backup.

The confirmation card starts on **Cancel**. After confirmation, LPSX backs
up the kernel, writes the selected image and verifies it. A failed verification
triggers an attempt to restore the backup. Restart to use the new kernel.
The version catalog and accepted image hash are in `scripts/kernel.sh`.

If `BOOTIMG2` does not hold Sony's kernel, the **Kernel** row opens recovery first (or reports that
the verified USB copy is missing) and applying changes stays disabled.
**Restore recovery partition** writes Sony's kernel back
to `BOOTIMG2` from the verified firmware copy on the USB drive
(`lpsx/backup/firmware/BOOTIMG2.img`) and verifies it; the running kernel does not change.
Sony's kernel stays in the recovery partition. LPSX's modules keep loading on the patched
kernel (same `uname -v`, same exports). Remove `lpsx/kernel-write-ok` to lock kernel writes again.

## Layout

```
src/main.c, src/gl.h          frontend (src/lpsx.h: shared data model and render services)
src/ui.c, src/image.c         UI kit, image helpers
src/i18n.c, src/settings.c    translation layer, settings store
src/panel.c                   settings panel, on-screen keyboard, confirm dialog, toast
src/render.c                  render kit: 2D programs, text, shapes, cards, tiles, fonts, glyphs
src/playdialog.c              pause screen of a game in LPSX's own emulator (lpsx --dialog play)
src/profiles.c, src/stats.c   profiles (separate memory cards and save states), play statistics
src/launch.c                  launch request v2 writer
src/attract.c                 screensaver / attract scene, demo picker
src/gamemenu.c                game menu and resume question
src/details.c                 game details (Down on a game): logo, description, play time, facts
src/collections.c             favourites, folders, resume marks
src/welcome.c                 first-run presentation and language page
src/music.c                   menu and per-game background music (stb_vorbis)
src/theme.c                   themes
src/crt.c                     dashboard CRT pass
src/filepicker.c              file picker card
src/transfer.c                USB transfer
src/audit.c                   library check
src/net.c, src/conn.c         Connections worker and cards
src/kern.c                    kernel restore card and kernel-patch selection
src/update.c                  system update: check, download, verify, stage
src/padwait.c                 "no controller" screen and unattended Bluetooth pairing
src/module.c, src/mod_net.c   modules: registry, extension points, built-in wifi / ethernet / bluetooth (docs/modules.md)
src/status.c                  top-right clock and network status (the modules add their items: Wi-Fi signal, cable, Bluetooth)
src/buttons.c                 lpsx-buttons: console buttons daemon, demo watcher, game watchdog
scripts/boot.sh, run.sh       boot entry, session loop
scripts/power.sh, net.sh,     power button, connections, kernel restore,
  kernel.sh, package.sh       release packaging
scripts/update.sh             installs a staged system update (run by boot.sh from RAM)
scripts/ra-assets.sh          RetroArch's menu assets (fonts, the LPSX theme's art, glyphs)
tests/run.sh                  host unit tests, no console needed (tests/test_module.c: the module core)
dist/                         data files installed next to the binary (lang, systems,
                              shaders, themes, controller mappings)
third_party/                  SDL_image 2.0.1 / SDL_ttf 2.0.14 headers (zlib licence), stb_vorbis
tools/install.sh              USB installer
tools/test-console-power.sh   checks restart and recovery dispatch in an isolated BusyBox container
tools/bt-diag.sh              collects Bluetooth audio state in logs/bt-diag.log on the console
tools/check-lang.sh           checks the translation files against es.lang
tools/make-ra-theme.py        draws the RetroArch menu theme's art (assets/retroarch/)
tools/menu-cost/              the dashboard's CPU costs on the A35, estimated on the Mac (qemu-arm)
```

## Releases and license

Tagged releases (`vX.Y.Z`, see `CHANGELOG.md`) are built by `.github/workflows/release.yml`:
LPSX with the PSC toolchain, plus the compositor (Wayland 1.26 + Weston), RetroArch 1.22
and the cores from the [psc-platform](https://github.com/vcalderondev/psc-platform)
release pinned in `platform.lock`, packaged as the USB tree (`scripts/package.sh`).

LPSX is free software under the GNU GPL v3.0 or later (`LICENSE`). The Outfit font
is under the SIL Open Font License (`assets/fonts/OFL.txt`).
