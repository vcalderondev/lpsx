# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/); versions: [SemVer](https://semver.org/).
Each release zip also lists the psc-platform components it ships (`lpsx/VERSION`).

## [Unreleased]

## [0.38.0] - 2026-12-29

**Kernel update required for the OTG power fix.** Updating LPSX on the USB
drive alone leaves the installed kernel unchanged. If you use rear USB boot,
install **Boot from the rear port v2** even if you applied an earlier version.

1. Create an empty file named `lpsx/kernel-write-ok` on the USB drive to enable kernel writes.
2. Open **Settings → System → Kernel patches**. Select **Boot from the rear port**
   and **Apply changes**. If already selected, leave it checked and choose **Update to v2**.
3. Confirm and keep power connected while LPSX backs up, writes and verifies
   the kernel. Restart when prompted. If Settings already shows v2, no write is needed.

Standard front-port boot does not require a kernel change.

### Fixed
- The rear-boot patch also fixes USB suspend so an attached OTG device no
  longer immediately wakes the console on the tested hardware ([#51](https://github.com/vcalderondev/lpsx/issues/51)).
- **Restart the console** wakes the console from Sony's startup standby and
  returns to LPSX. Updates and settings that require a restart use the same path.
  Restart proceeds as soon as USB writers finish. The ten-second wake timer
  covers only part of the boot sequence.

### Added
- **Power off the console** leaves the console in standby until you press POWER.
  Both power actions ask for confirmation under **Settings → System**.
- **Kernel patches** shows the installed patch version and marks older builds
  **Outdated** when a verified update is available on the USB drive. Rear boot
  and the suspend fix share a single option. Clear it to restore Sony's kernel.

## [0.37.3] - 2026-12-28

### Fixed
- Updated the Game Boy Advance emulator to lpsx-gba v0.2.4. Classic NES Metroid and
  Classic NES Pac-Man now start instead of showing a black screen. ARM code in VRAM
  executes instructions already fetched before a write overwrites them.
- Improved cartridge clock transfers. The S-3511 accepts either command bit order,
  handles interrupted transfers and outputs data on the falling clock edge.
- Mirrored 1 MiB GBA cartridges across the first 4 MiB of each ROM window.

### Verification
- Both Classic NES games reached gameplay and passed save-state replay. Video and audio
  matched the previous core across 30 retail game runs with identical inputs and clock conditions.
- Pokémon Emerald, Altair, Emerald Seaglass v3.0, Blazed Glazed 1.3 and Digimon Emerald
  Project 2.0 read the host clock. A planted tree in each temporary save progressed through
  all five growth stages and produced two berries after 12 simulated hours. The Blazed Glazed
  test started with the clock enabled.

## [0.37.2] - 2026-12-27

### Fixed
- Automatic Wi-Fi and Bluetooth bring-up starts only after the dashboard has been presented and stays silent when an adapter is absent or cannot start at boot or after a hot-plug. The connection status still shows the radio state, and a toast appears only when the user explicitly switches it on.
- Game Boy Advance ROM hacks keep their clock when they omit the SDK's RTC ID string: lpsx-gba (v0.2.3) attaches the S-3511 from its GPIO protocol. Its timer counter reads and ARM instruction prefetch pass the hardware accuracy checks used by Pokémon R.O.W.E., and the documented KEYCNT and IMC reads match. Battery saves round-trip, and Pokémon Unbound and Pokémon R.O.W.E. were verified on the console.

## [0.37.1] - 2026-12-24

### Fixed
- Give Weston 16 its own runtime directory so closing the stock session cannot
  remove its socket or interrupt keyboard setup. The pause menu and resume
  checks use the same directory as the compositor (#49).
- Keep RetroArch on the configured resume slot when loading a game. Save and
  exit writes slot 9 by default, so LPSX can offer to resume the game without
  overwriting a manual save in slot 0.

## [0.37.0] - 2026-12-24

### Added
- PC Engine and TurboGrafx-16 HuCards via Beetle PCE Fast in the USB bundle (#50).

### Fixed
- Keep the game description visible alongside the active profile's resume status (#47).
- Confirming a new folder with Done no longer removes its first game (#48).

### Changed
- Render the complete RetroArch pause menu on the first frame and record the
  first buffer swap in `lpsx/logs/dialog.log` to diagnose missing menus (#49).

## [0.36.0] - 2026-12-16

LPSX can preview display modes without rebooting and reconnect to a selected
Bluetooth audio device at startup.

### Added
- HDMI output modes at 640x480, 720x480, 800x600, and 1280x960. The resolution
  selector shows pixel dimensions, labels the 4:3 modes, and sorts by increasing
  width and then decreasing height. It previews changes
  without rebooting the console and restores the previous mode on cancel or timeout.

### Fixed
- Resolution previews start the dashboard as soon as Weston reports the new
  mode. If HDMI disconnects and closes the dashboard, LPSX retries its display
  session instead of handing control to the Sony menu.
- Settings row titles and descriptions stay separate and fit beside their
  controls at 1024x768 and 720x480. Dashboard text uses pixel-aligned rendering,
  and selector labels align with their arrows and profile color indicators.
- Bluetooth audio now checks for an A2DP playback stream before routing game
  audio and retries the selected paired device when Bluetooth starts. LPSX
  passes the selection to native games and homebrew using the ALSA default.
- Reduced the Bluetooth audio buffers in the dashboard and RetroArch. The
  bundled BlueALSA stores device volume state in writable RAM.
- Added a Bluetooth audio diagnostic script for use from the console shell.

## [0.35.0] - 2026-12-15

The dashboard supports 4:3 outputs: Settings > Display offers 1024x768.

### Added
- 4:3 output: Settings > Display offers 1024x768 alongside 720p and 1080p
  (`display=1024x768` in `settings.ini`). `boot.sh` starts Weston with a VESA DMT
  1024x768@60 modeline and falls back to 720p if the mode does not report current; the
  dashboard (and its pause dialogs) keeps its 1280x720 layout in a centred 16:9 area,
  letterboxed with black bars instead of stretched, and `run.sh` gives RetroArch the
  matching fullscreen size.

## [0.34.0] - 2026-12-10

lpsx-snes runs the Super Game Boy with a Game Boy core of its own, and its Super FX is
faster. Platform: lpsx-play v0.3.0; lpsx-nes v0.4.0; lpsx-snes v0.5.0; lpsx-gba v0.2.2;
lpsx-md v0.3.0 (`native.lock`).

### Changed
- lpsx-snes v0.5.0:
  - The Super Game Boy no longer starts in snes9x. Its cartridge runs in lpsx-snes with a
    DMG core of LPSX's own, using the SGB BIOS (`SGB1.sfc`) from the system folder.
  - The Super FX's worst case costs 7% less: its flags and prefixes are kept out of SFR.
  - PGO retrained on the console's games, the Super FX's worst cases included.
- lpsx-gba v0.2.2:
  - The save chip's ID string is found with memchr.
  - Mario & Luigi's palettes are confirmed: gpSP's darker ones come from its Game Boy
    Player mode, not from a difference in lpsx-gba.

## [0.33.0] - 2026-12-09

Down on a game in the Home opens its details: box, logo, time played, description and facts.

### Added
- Game details: Down on a game opens a view of it: its box (decoded sharp for the view), its
  logo when it has one (`logo.png`, `<rom>-logo.png`) or its title, the active profile's time
  played, sessions and last played date, the description (`description.txt`,
  `<rom>-description.txt`), and the facts that are known: genre and developer (`Genre=`,
  `Developer=` of the game's ini, also `<rom>.ini` next to a ROM), players, region (from the
  name's tags or the disc's serial), size, the emulator that runs it (LPSX's or RetroArch's
  core) and its save. Up or Circle closes it, Cross plays, Start opens the game menu. The
  files are read by a worker thread, never on a frame; the Home's shelf is not drawn while
  it is open, so it costs less than the Home (`LPSX_COST`: 3.30 Mpx and 49 draws a frame
  against 3.38 and 108; the worst frame of its opening 4.84 Mpx).
- A game session cut by a power-off or a crash still counts: while it runs, a heartbeat
  rewrites `profiles/<profile>/session.open` every minute (tmp + rename), and the next start
  adds it to the play log up to its last minute.
- `LPSX_COST=1`: the cost line also gives the second's heaviest frame (`worst`).

## [0.32.0] - 2026-12-09

LPSX's own emulators close the features they still lacked: the Super Nintendo runs every
coprocessor game but the Super Game Boy's, the NES loads every board fceumm knows, the Game
Boy Advance refuses no game of a 1026-game folder, and the Mega Drive emulator also runs the
Master System, the Game Gear and the SG-1000, which get their own systems in LPSX.
Platform: lpsx-play v0.3.0; lpsx-nes v0.4.0; lpsx-snes v0.4.0; lpsx-gba v0.2.1; lpsx-md
v0.3.0 (`native.lock`).

### Added
- Master System and Game Gear systems (`systems/mastersystem.ini`, `systems/gamegear.ini`;
  games in `games/mastersystem` and `games/gamegear`; SG-1000 cartridges, `.sg`, go in the
  Master System's folder). lpsx-md runs them by default, with the FM Sound Unit, every
  cartridge mapper of Genesis Plus GX and the Light Phaser aimed with the analog stick; Genesis Plus GX in
  RetroArch is the other emulator.

### Changed
- lpsx-snes v0.4.0: Cx4 (Mega Man X2 and X3), ST018 and BS-X (with its BIOS in the system
  folder). Super Game Boy cartridges start in snes9x.
- lpsx-nes v0.4.0: every board fceumm has (543 mapper numbers), the Famicom Disk System
  (with `disksys.rom` in the system folder), the EPSM, VT01-VT03 and the speech chips.
- lpsx-gba v0.2.1: Steel Empire runs (a cartridge read empties the prefetch buffer), so no
  game of the test folder is refused any more; the BIOS's MIDI sequencer.
- lpsx-md v0.3.0: the SVP (Virtua Racing), the mouse and the light guns from the stick, the
  VDP's Mode 4, and a DMA fix. 32X games (over the console's time budget) and Sega CD discs
  start in Genesis Plus GX.

## [0.31.0] - 2026-12-09

LPSX is the product's name everywhere now; a stick or console from before the rename moves
over by itself. LPSX's own emulators get a compatibility pass against the RetroArch cores
they replace: the Super Nintendo runs Super FX games (Star Fox, Yoshi's Island, Doom) and
the NEC DSP games (Super Mario Kart, Pilotwings), with hi-res, interlace and a faithful
sound chip; the NES gains the common mappers, PAL and the Zapper; the Mega Drive saves in EA,
Acclaim and Codemasters games and reads the multitaps. A game they still cannot run starts
in RetroArch's core on its own, as before.
Platform: lpsx-play v0.3.0; lpsx-nes v0.3.0; lpsx-snes v0.3.0; lpsx-md v0.2.0; lpsx-gba
v0.2.0 (`native.lock`).

### Changed
- lpsx-snes v0.3.0:
  - True hi-res modes 5 and 6, pseudo hi-res and interlace.
  - Offset-per-tile (Tetris Attack, Chrono Trigger, Contra III).
  - PAL timing, effects inside a line, and the multiply/divide and auto-joypad delays.
  - ExHiROM and ROMs over 4 MB, the multitap, the mouse and the Super Scope.
  - A cycle-faithful S-DSP.
  - Super FX, the NEC DSP-1 to DSP-4, ST010/ST011 and Sufami Turbo (firmware and BIOS from
    the system folder when present).
  - Games with a Cx4, ST018, BS-X or Super Game Boy still start in snes9x.
- lpsx-nes v0.3.0:
  - Most commercial mappers (MMC2, MMC4, MMC5, FME-7, VRC2/4/6/7, Namco 163, Codemasters,
    Namco 108 and more), with their expansion audio.
  - MMC3 interrupts clocked by A12 and the MMC1 write rules.
  - Every unofficial opcode, the CPU's dummy reads and writes, the DMC's CPU stall and read
    conflict.
  - NES 2.0 RAM sizes and trainers.
  - PAL and Dendy timing.
  - The Four Score, the Famicom 4-player adapter and the Zapper.
  - Famicom Disk System images are refused with a reason and start in fceumm.
- lpsx-md v0.2.0:
  - The EA, Acclaim and Codemasters EEPROM saves.
  - The Team Player and EA 4-Way multitaps.
  - The VDP's DMA-busy status and the YM2612's busy flag.
- lpsx-play v0.3.0:
  - The analog sticks and L2/R2/L3/R3 reach the cores that read them.
  - Timeline and rewind keep compressed state deltas.
  - GL for cores.
- lpsx-gba v0.2.0:
  - Every game of a 1026-game folder checked against gpSP: 1019 run as on gpSP and none
    crashes, hangs or stops on a black screen.
  - Fixes for Sonic Advance 1 and 2, Big Mutha Truckers, Polarium, Riviera, Onimusha
    Tactics and homebrew saves.
  - DMA start-up delay, the prefetch buffer and the sprite unit's per-line limit.
  - WarioWare: Twisted! (gyro sensor) and Steel Empire start in gpSP.
- The product is **LPSX** everywhere: the repository (`vcalderondev/lpsx`), the stick's home
  folder (`lpsx/`, the console's `/media/lpsx`), the programs (`lpsx`, `lpsx-buttons`,
  `lpsx-play`), the release (`lpsx-<ver>.zip` and `.manifest`), the CRT shaders
  (`crt-lpsx*`), RetroArch's Ozone theme art (`ozone/png/lpsx/`) and every `LPSX_*`
  variable. Platform: psc-platform v2.11.1.

### Added
- A stick from before the rename moves to the new folder by itself: at the next start the
  boot payload (or `boot.sh`, started through `psc/execute`) renames `lumen/` to `lpsx/`, or
  merges it into an `lpsx/` that is already there (settings, profiles, saves and backups move
  in; the new release's files win), and rewrites the installed `MANIFEST`. `emulator.<id> =
  lumen` in `settings.ini` reads as `lpsx`, a VERSION file in the old form still gives the
  installed version, and the rear-boot kernel built before the rename is still recognised.
- Every release also publishes `lumen-psx-<ver>.zip` and its manifest, the same files under
  `lumen/`: the only form the updater of consoles from before the rename installs.

## [0.30.0] - 2026-12-08

LPSX's own emulators become the default for the NES, the Super Nintendo, the Game Boy
Advance and the Mega Drive: their games run in lpsx-play with lpsx-nes and the new
lpsx-snes, lpsx-gba and lpsx-md instead of RetroArch's fceumm, snes9x, gpSP and Genesis
Plus GX. A game they cannot run yet starts in RetroArch's core on its own, and saves carry
over: both write the same `.srm` files. Save states made in RetroArch cannot be loaded by
LPSX's emulators; they stay in place and load again if RetroArch is picked for the system.
lpsx-snes runs a frame in about 7.3 ms on the console, of 16.7 ms.
The dashboard starts about 0.8 s sooner and fills covers in faster with a quarter of the
GPU memory, and the CRT filter gains a Scanlines level, the lightest pass.
Platform: lpsx-play v0.2.0; lpsx-nes v0.2.0; lpsx-snes v0.2.1; lpsx-gba and lpsx-md v0.1.0
(`native.lock`).

### Added
- lpsx-snes, LPSX's Super Nintendo emulator (`lpsx/engines/lpsx-snes.so`), built by the
  release workflow at the tag in `native.lock`, with the console profile its repository
  keeps for profile-guided optimization. It does not run games with a coprocessor chip
  (DSP, Super FX, SA-1, S-DD1 and the like) or ROMs over 4 MB yet.
- lpsx-gba, LPSX's Game Boy Advance emulator (`lpsx/engines/lpsx-gba.so`): SRAM, Flash,
  EEPROM and the real-time clock, with gpSP's `.srm` layout, so gpSP saves load as they are.
  Without a BIOS file it uses its own; a real one in `retroarch/system/gba_bios.bin` is
  used when present.
- lpsx-md, LPSX's Mega Drive emulator (`lpsx/engines/lpsx-md.so`): save RAM and Sega's
  EEPROM in Genesis Plus GX's `.srm` layout, the Super Street Fighter II mapper. No 32X,
  Sega CD or Master System yet.
- The first time LPSX's emulator runs a game, RetroArch's save of it is copied to
  `<saves>/retroarch-backup/<game>.srm`, once; that copy is never changed or removed. A
  save RetroArch kept in a core folder (`<saves>/<core>/`) is copied to `<saves>/`, where
  both emulators read it.
- `debug/perf`: a line per second on the covers (decode, upload, request to on screen);
  the `fps` line every 5 s says how much the covers hold on the GPU.
- `tools/menu-cost`: the dashboard's CPU costs on the A35 (covers, backgrounds, texts, the
  interface sounds), estimated on the Mac under qemu-arm.
- CRT filter level "Scanlines" (Settings -> Display -> CRT filter: Off, Scanlines, Soft,
  Strong; `crt = scanlines`): the lines alone, the lightest pass. A parabola per line, no
  mask, curvature or glow; on psc-sim's software GPU it adds about 0.3 ms to a frame in
  RetroArch against 2.6 ms for Soft. In the menu it needs no offscreen frame: the menu draws
  straight to the screen and the lines are blended over it (no extra 1080p buffer, about
  2 ms less per frame there than a pass through one). The same in the menu, in RetroArch
  (`shaders/crt-lpsx-scanlines.glslp`) and in LPSX's own emulators.
- LPSX's own emulators get scanlines (lpsx-play's `video_scanlines`) whenever the CRT
  filter is on: lpsx-play has no other CRT look yet.

### Changed
- lpsx-snes v0.2.1: an HDMA channel the game enables partway through a frame now runs
  (they were all left finished at the frame's start). In Aladdin the far background no
  longer drifts while Aladdin stands still: its per-line scroll table applies again.
- `systems/nes.ini`, `snes.ini`, `gba.ini` and `megadrive.ini`: `runner = native`, so
  LPSX's emulator runs these systems unless Settings → Library → Emulators says RetroArch
  (`emulator.nes`, `emulator.snes`, `emulator.gba`, `emulator.megadrive`); a choice already
  saved is kept. The setting no longer says "beta".
- A game LPSX's emulator cannot run (an unsupported chip or mapper, no engine, a `.zip`)
  starts in the system's RetroArch core instead of going back to the dashboard. The launch
  request keeps the RetroArch core beside `runner=native` for this, and the system's
  graphics preset applies to that core.
- Save states: RetroArch's and LPSX's are different formats. LPSX's emulators keep theirs
  in `<states>/native/`, and a state made in RetroArch cannot be loaded by them (nor the
  other way round); "Save and exit" in RetroArch does not resume in LPSX's emulator.
- The dashboard shows about 0.8 s sooner at every start, the return from a game included.
  It waited for the audio thread (`boot: audio wait 962 ms` of a 1763 ms start on the
  console), which spent ~0.9 s synthesising the interface sounds with a `sinf` / `cosf` /
  `expf` per sample. They are now made with recurrences: 1.1 G -> 77 M instructions
  (`tools/menu-cost`), the same sounds within one step of the 16-bit output.
- Covers fill in faster on a new system or a page turn: two decoders instead of one (a
  512 px PNG cover is ~27 ms of the A35), and both results uploaded in the frame they
  arrive.
- Covers take a quarter of the GPU memory and of the upload: the top mipmap level, which
  the shelf never samples (more than sqrt(2) texels per pixel on the selected tile), is
  halved before the upload. Same picture on the shelf (psc-sim, 1080p, real GBA covers:
  the selected tile within 4/255). `cover_trilinear=1` keeps every level.
- The cover cache is 24 MB instead of 32: about 68 square covers at 1080p instead of 23.

## [0.29.0] - 2026-12-07

LPSX's own emulators start, gradually: the NES can run in lpsx-play, LPSX's game
runner, with LPSX's NES emulator (lpsx-nes) instead of RetroArch, as a beta chosen in the
settings. RetroArch stays the default. Checked in psc-sim (the settings page, both
launches, the NES launch animation, the pause screen and its timeline) and on a console
(Super Mario Bros.: 3.3 ms of emulation and 4.2 ms of work a frame, of 16.7 ms; no late
frame in 20 s).
Platform: psc-platform v2.10.0 (unchanged); lpsx-play v0.1.0 and lpsx-nes v0.1.0
(`native.lock`).

### Added
- Settings → Library → Emulators: for each system that has both a RetroArch core and an
  emulator of LPSX's own, RetroArch or LPSX (beta), from the next game
  (`emulator.<id>` in `settings.ini`). Only the NES has both for now.
- `[launch] engine` in a system's declaration (docs/systems.md): LPSX's emulator for that
  system, `<home>/engines/lpsx-<engine>.so`, run by `lpsx/lpsx-play`. Beside a core it
  makes the system's emulator a choice; `runner = native` without a core makes it the only one.
- The pause screen of a game in LPSX's emulator (OPEN or PS): the game as a tile, a
  timeline of the last minutes with a picture a second to go back to, and continue, save
  a state, reset, save and exit, quit (`lpsx --dialog play`, `src/playdialog.c`).
  Select + Start opens it too, for controllers without a PS button (the stock controller).
- The release zip and `tools/install.sh` carry `lpsx/lpsx-play` and `lpsx/engines/`
  (built in their own repositories, lpsx-play and lpsx-nes). `native.lock` pins the tags
  the release workflow builds, as `platform.lock` pins psc-platform.

### Changed
- The drawing code every LPSX screen shares (2D programs, text, shapes, cards, tiles,
  fonts, glyphs) moved from `src/main.c` to `src/render.c`, so the pause screen draws with it.
- The launch line in `lpsx.log` names the emulator (RetroArch or lpsx-play).

### Performance (lpsx-nes on the console, Super Mario Bros., 900 frames headless)
- 14.4 ms a frame for the first version of the emulator, 3.3 ms now (4.4x): the picture
  and the sound catch up with the processor only when something can see them, whole tiles
  are drawn eight pixels at a time with NEON, the sound skips the stretches where it does
  not change.
- On screen, lpsx-play paces frames with a timer under the console's Wayland compositor:
  its vsync missed a refresh 15 to 37 times in 20 s (26 ms frames), the timer none.

## [0.28.0] - 2026-12-06

RetroArch's in-game menu in LPSX's look, games that start without RetroArch's messages,
and a console that no longer stays on Sony's compositor after one failed boot. The menu
was checked in psc-sim (RetroArch 1.22.2 with psc-platform's patches, a demo core). On a
console, the new boot.sh brought the compositor back (DualSense, speed and RetroArch at
1080p as they should be); the raw DualSense layout and 1080p on the KMS context are not yet
checked on one.
Platform: psc-platform v2.10.0 (Ozone's LPSX theme, 1080p in RetroArch's KMS fallback).

### Changed
- RetroArch's menu (Start + Select in a game) is Ozone with the LPSX colour theme
  instead of RGUI: Outfit, flat navy-black at 90 % over the game, a white focus ring,
  LPSX's switches and accent dot, no row icons, the PlayStation button glyphs in the
  hints, no clock (the console has none), sized like LPSX (x1.5 at 1080p).
  `lpsx/retroarch/assets/` holds its fonts and art (`scripts/ra-assets.sh`, art from
  `tools/make-ra-theme.py` in `assets/retroarch/`).
- RetroArch's quick menu shows the game's cover (the one of the shelf, from any game
  layout): the launch request carries it (`cover=`), `run.sh` passes it as
  `LPSX_RA_COVER`. A game without a cover has no panel.
- A game starts without RetroArch's messages: no "content loaded" banner, no
  "controller configured", no remap / override / initial disc / patch / refresh-rate lines,
  no FPS or statistics (all set off in `retroarch.cfg`), no BIOS or hack notices from the
  PlayStation core (`pcsx_rearmed_display_info=disabled` in both graphics presets of
  `systems/psx.ini`), and no "state loaded" over a game resumed after Save and exit
  (`run.sh`; that session shows no state messages). Kept: states saved or loaded from the
  menu, disc changes, screenshots, fast forward, cheats, and a pad RetroArch cannot map.

### Fixed
- A single boot without a picture no longer turns the PSC compositor (Weston 16) and SDL3
  off for good: it takes two in a row (`compositor/.strikes-<version>`, cleared by the
  first frame), and the log says it tries once more. One crash after a long suspend had
  left a console on Sony's Weston 1.11 with SDL 2.0.4 from then on: a slow dashboard (the
  frame waited 15 to 90 ms on the swap, up to 1.3 s), a DualSense with Cross / Triangle and
  L1 / L2 swapped, and games at 720p.
- A DualSense that SDL has no profile for (SDL 2.0.4, on Sony's Weston) is read with its
  own button numbers (psc-platform's `hid-dualsense`: Cross, Circle, Triangle, Square, L1,
  R1, L2, R2, Create, Options, PS) instead of the PlayStation Classic pad's; its PS button
  goes back to the games.
- RetroArch on the KMS context (Sony's Weston) runs at 1920x1080 when the dashboard does,
  instead of switching the TV to 720p, with a RetroArch that has psc-platform's 1080p
  fallback mode (v2.10.0); an older one keeps 720p.

## [0.27.0] - 2026-12-04

Booting from the rear micro-USB port, installed from Settings. Checked on a console.
Platform: psc-platform v2.9.0 (the rear-boot kernel image, the DualSense's battery).

### Added
- Settings, System: **Boot from the rear port**. **Patch** writes psc-platform's rear-boot
  kernel (Sony's kernel plus `psc_boot_host`, which makes the rear micro-USB port a USB
  host at boot) to BOOTIMG1, so the console boots a LPSX stick on a powered OTG adapter
  there. Same steps as the stock kernel restore (firmware copy, verified backup of the
  current kernel, write, verify, write-back on a mismatch); only the known build is written
  (md5 pinned in `kernel.sh`). **Remove the patch** puts Sony's kernel back. The row shows
  when `lpsx/kernel/BOOTIMG1-lpsx-otg.img` is on the stick or the patch is installed.
- `kernel.sh patch`, and `status` reports `patch=installed|ready|none` and the running
  patched kernel as `kernel=lpsxotg` (from `/proc/version`). `tools/test-kernel.sh` covers it.

## [0.26.0] - 2026-11-28

The parts of the 0.25.0 redesign that had been left out, and the fixes of a visual audit of
the menus. Checked in psc-sim; not yet verified on a console.

### Added
- Status bar: each controller's battery after its glyph, a small battery filled to its
  charge (the danger colour at 20 % and below, the accent while charging) with the percent
  when the kernel gives it (power_supply, scope Device); else SDL's level. A DualSense
  reports it with psc-platform's `hid-dualsense.ko` from its next release (over USB and
  Bluetooth); a DualShock 4 through the kernel's own hid-sony.
- The help bar draws Select and Start as the controller in use has them: Create and
  Options marks on a DualSense, SHARE and OPTIONS on a DualShock 4, SELECT and START on
  the others. The controller is told by its vendor and product (the joystick's GUID); the
  last one plugged in or pressed is the one in use (`LPSX_PAD_STYLE=ds4|ds5` forces it).
- Settings: rows are grouped under small caps headers (Display: Output, Look; Sound: Output,
  Menu; Profile: Profiles, This profile), and every row says what it does under its label
  (the first sentence of its description; the rest stays in the help line at the foot).
- Settings: a segmented control for choices of two or three values (output resolution, CRT
  filter, graphics per system): every option in sight, the chosen one filled.
- Home: the number of games after the name of the open system's tab.
- Pause dialog: "Disc 1 of 2" under the game's title.
- Settings, Display: the theme is chosen from its swatches in the Look group (the Theme
  sub-page is gone); "Apply the theme" appears under it only when the chosen theme is not
  the one in use, since fonts and pictures still load at start.

### Changed
- Folders: instead of a row of their own each, a folder is a tile at the start of every
  system's row that has games in it, a 2 x 2 grid of its first covers on the theme's
  `panel` colour; the hero says its name and how many games it holds. Cross opens it (its
  games of that system, in a row that is not a tab; the system's tab stays lit), Circle goes
  back to the tile, L2 / R2 leave it for the next system. Favourites keep their row.
- No controller: the two-step card ("waiting for a Bluetooth receiver", the steps, how each
  controller pairs) is a quiet screen of its own: the theme's backdrop, the logo, one pill
  (press PS on a paired controller, hold PS and Create to pair one, or connect one by
  cable; while pairing, its name), and a controller in outline at the foot, fading out
  toward its top and sides (`assets/ui/padwait.png`, made by tools/make-illustrations.sh).
  No help bar; Circle still closes it. It leaves as soon as a controller connects.
- Status bar: Bluetooth always shows its state: crossed out and faint with no receiver,
  crossed out with the radio off, faint with nothing connected, "..." while a controller
  pairs, bright with one connected (new glyph `bluetooth-off`).
- Covers: the media mark is a white disc with its hole in the top right corner of the
  focused cover (a cartridge or a coin on the same white disc), in the theme's `primary` /
  `on_primary`, flat. A native port carries a chip on that disc on every cover instead of
  the "NATIVE PORT" text.
- The focus ring is finer: a dark keyline between the element and the ring (it stays crisp
  over bright art), corners concentric with the element's, and a soft halo of the focus
  colour (theme key `focus_glow`). The focused cover uses the same ring as every menu.
- Menus are black: in LPSX's own look the cards, the game sheet and the dialogs are one
  opaque flat colour, the black of the welcome screen (the card colour was a translucent
  dark blue lit from the top), and so is the screen around the game menu and the dialogs;
  behind Settings it is 90 % black, so the dashboard just shows through. The focused row,
  button or key is filled with less white (16 % instead of 24 %); the ring still marks it.
- All of it is the theme's: new `theme.ini` amounts `scrim`, `scrim_settings`, `selected`
  and `card_light` (docs/themes.md), whose defaults are the look above; `card_alpha`
  defaults to 1. Sunset and Retro declare the previous values (art behind the menus, glass
  cards lit from the top); Mono takes the defaults, so its cards are pure black now. The
  pause dialog's backdrop follows `scrim` (it was 86 %, with the cover behind it), and the
  welcome screen takes the theme's colours instead of its own.
- Pause dialog: the discs are one row, "Change disc", whose value is the disc to put in
  (Left / Right pick it, starting on the next one; Cross switches), instead of a row per
  disc.
- Game menu: its help bar is at the foot of the sheet, with Accept and Close, instead of
  centred beside it.
- The controls of a row are shared components (`src/ui.c`: `ui_switch`, `ui_segmented`,
  `ui_stepper`, `ui_slider`, `ui_chevron`, `ui_mark`, `ui_group`); Settings no longer draws
  its own. With them: Volume is a slider; "Built-in games" is a segmented control; choices of
  many values (active profile) are a stepper in a well instead of bare arrows; the profile
  colours lose their arrows and ring the chosen one; modules and the Wi-Fi network no longer
  carry a dot beside their state.
- Settings: every top-level section groups its rows (Network: Wireless, Cable; Bluetooth:
  Adapter, Pairing; Library: Games, Tools; Modules: Features; System: General, Software,
  Power, with its rows reordered to match). The Network card is titled "Network" with its
  state in the caption (it was titled "Online" / "Offline"). "Network cable" and "IP address"
  say what they are; Bluetooth's Devices row gives only the count (the caption has the
  rest). The foot of the card has no rule when it has nothing to say. A long value no longer
  runs over the row's description.
- Wi-Fi and Bluetooth describe what they are instead of "Turn ... on", which read wrong
  while they were on.
- Home: the status capsule leaves while the game menu is open (it showed through the sheet).
- Settings layout: the title and the rail move up, the card is larger (824 x 600) and the
  rail's rows have the 14 px radius of every control. The Home's status row leaves the
  screen under the settings.
- Settings, Display: what is in use now is the page's caption instead of a row; direct
  scanout is listed only under LPSX's compositor and "Restart to apply" only when there is
  something to apply (they were dimmed rows).
- Theme swatches are larger (72 x 44).
- Home: the position in the list ("3 / 16" and its track) moves to the bottom left, on the
  help bar's line; the help bar no longer repeats L2 / R2 (they flank the tabs).
- Home: the focused cover's glow is wider and softer (its own baked texture, still one
  quad); the title is 68 px.
- Pause dialog: 480 px wide, the cover with rounded corners, no hairline under the header.
- "Pair your controller" shows four controllers, one after another with a crossfade
  (`assets/ui/pad.png`, `pad2.png` ...: DualSense, DualShock 4, DualShock 3, Xbox 360), in one
  look: white outlines of one weight on a dark body, the symbols in their colours. How they
  are made: `tools/pad-lines`.

### Fixed
- Switching Wi-Fi on with a combo adapter (RTL8821CU: Wi-Fi and Bluetooth in one chip, its
  experimental driver enabled with `debug/wifi-vendor-drivers`) cut every Bluetooth
  controller: the Bluetooth half stopped answering once the driver was loaded, and the
  adapter fell off the USB bus when it searched for networks. Realtek's drivers are now
  loaded without their idle power saving and transmit at 3 dBm (`debug/wifi-txpower` sets
  another value in mBm, or `auto`). Checked on one console with one adapter: the driver
  loaded, a network joined and held for minutes with no USB error; a controller
  reconnecting afterwards is still to be confirmed.
- "Pair your controller" ran at 29 fps at 1080p on the console: the whole Home was drawn
  under its backdrop, the backdrop was a blended pass of its own and each ripple was a shape
  worked out per pixel. Fully open, the Home is no longer drawn and the frame is cleared to
  the backdrop's colour; the ripples are one baked ring texture. 59 to 60 fps, measured on
  the console.
- "Pair your controller": the disc behind the drawing was a rounded square (the ripples
  around it are circles), the Home showed through the backdrop and its help bar was drawn
  under the card's own.
- Home: the focus ring on the system tabs and on the profile was a bare outline; it is now
  the ring every other focus has (keyline in the gap, soft halo).
- Settings: a row's description was cut at 62 % of the row even next to a switch or a
  chevron ("…con un adaptador Bluet…"); it now takes all the room its value leaves.
- Settings: a row scrolled to the foot of the card showed its text cut in half by the help
  line; it fades out before the clip reaches its text, and the group header above it too.
- Settings, Graphics: the rows and the note offered "Native" on systems that do not have it;
  they now name only the options the system has.
- Settings, Language: every language repeated "The language of the menus" under its name.
- Questions without a consequence line (restart, apply the theme) kept its empty room; the
  card is now as tall as what it says.
- Keyboard: the text field was lost on the black card (it now has an edge), and the Done
  key said "OK" while the help bar said "Done".
- Bluetooth: the search offered "Forget" (nothing there is paired) and the paired list said
  "Pair" (it is "Connect" now); "found: 4" starts with a capital.
- Toasts covered the foot of the Settings card; they now take the help bar's place for
  their 2.5 s, in the theme's card colour (it was a fixed dark blue).

## [0.25.0] - 2026-11-27

A new look, "LPSX 2: lit by the game" (lpsx-design, `mockups/proposals/lpsx-2`): the
Home, the game menu, the settings and the pause dialog are redrawn, with one glyph set, more
theme tokens, a third theme and the console's own interface sounds. Checked in psc-sim with
the four looks and with the contents of a real stick; not yet verified on a console, and the
draw cost is not measured there.

### Added
- Home, the light: the focused cover glows in the accent of its own game (the cover's
  palette), and the same colour underlines the selected system and marks the title block.
  A theme can fix it with `lit` in `theme.ini` (Retro: yellow, Sunset: orange).
- Home, the hero block: system, year and publisher as a small caps line, the title at 64 px,
  and players, time played and last played as chips; a star chip for a favourite.
- Home: position in the list ("3 / 16" and a thin track) above the end of the shelf.
- Game menu as a sheet on the right edge, full height: the cover in its own proportions,
  the publisher, a table of the facts that are known (year, players, time played) and a
  glyph on each action. The game and the shelf stay visible on the left; the help bar is
  centred in what is left of the screen. A long list of folders scrolls under the header.
- Settings: on / off rows are switches; the theme row shows a swatch per theme (its card,
  its light) with the chosen one ringed and named; every section of the rail has a glyph
  and the open one a mark in the light's colour.
- Pause dialog: the actions are buttons with glyphs, Continue filled as the main one.
- Theme **Mono** (`themes/mono`): pure black and white, tighter corners.
- Glyphs `players`, `calendar`, `star`, `play`, `folder`, `save`, `exit`, `user`, `screen`,
  `sound`, `library`, `modules`, `system`.
- Themes: `focus` (the focus ring), `glass` (tint of buttons, tabs, keys and the focused
  row), `primary` and `on_primary` (the main button and its text) in `theme.ini`. Sunset
  and Retro use them (Retro: yellow focus, blue main button). docs/themes.md.
- Theme Retro ships button glyphs with hard corners (`themes/retro/glyphs`);
  `tools/make-glyphs.py --square [--font FILE]` draws them for any theme.
- Glyphs `chevron-right` and `chevron-down`.

### Changed
- Home layout: the covers stand on one line at the bottom of the screen (146 px at rest,
  196 px focused; covers at rest are darker, not translucent) so the art owns the middle;
  the logo moves to the left; clock, network, controllers and the profile share one capsule
  on the right (the "games played" line left the Home); system tabs are text with a bar
  under the selected one instead of glass pills with shadows.
- The scrim baked into the background art follows the new Home: darker behind the title
  block (left 74 %), the status row and tabs, and the lower half where the shelf and the
  help bar are. Still baked when the art is decoded: no extra pass.
- Surfaces are ink: cards use a dark flat colour (`#0A0F17` at 86 %) instead of white-tinted
  glass, for more contrast under text. Buttons and rows have a 14 px radius; pills are kept
  for chips and keycaps.
- Interface sounds: the console's own instead of gliding sines. Plastic button tocks for
  moves and pages, a heavier switch for systems, open (latch, then the lid: two dry sounds) and back, and a
  glassy tone that fades in for Play only; confirm is a fuller, quieter tock. Still built at start from
  damped sines, no files, no noise.
- One glyph language: every button is an outline (L1 / R1 / L2 / R2 were filled blocks next
  to outlined Select / Start), labels use the UI font (Outfit) instead of Liberation Sans,
  the settings cog is outlined like the rest.
- Redrawn glyphs: Wi-Fi and network (the dot ran into the first arc), controller,
  cartridge, d-pad (rounded corners).
- The in-game pause dialog uses the same glass card, kicker and focus ring as every other
  menu (it had an opaque card and a filled blue selection).
- Every screen takes its colours from the theme: the dashboard's tabs and focus rings, the
  keyboard and the settings no longer keep their own whites, and LPSX's own look has one
  value for secondary text and for danger (the settings and the menus differed).
- `card_alpha` of a theme works again: 1 is an opaque card (Retro).
- A settings row leaving the list fades out instead of being cut in half.
- The focus ring of a row no longer covers the rows next to it: the focused row and its ring
  fill exactly the row pitch (settings, pause, file picker, connections, library check, USB
  transfer).

### Fixed
- The chevron of "Add to a folder" in the game menu was drawn from 2 px squares and looked
  broken at 1080p; it is a glyph now.

### Removed
- `pill` in `theme.ini` (a filled selection colour) is ignored: selection is glass with the
  `focus` ring everywhere.

## [0.24.1] - 2026-11-27

The Arcade system works out of the box: psc-platform 2.8.0 ships FinalBurn Neo. Not yet
verified on a console.

### Added
- FinalBurn Neo (`fbneo_libretro.so`) in the package, the core the Arcade system launches;
  until now it had to be copied to the USB drive by hand.

### Changed
- psc-platform 2.8.0: every core at its current upstream commit (FCEUmm, PCSX-ReARMed,
  Genesis Plus GX, Snes9x, Gambatte, Mupen64Plus-Next). RetroArch stays at 1.22.2, the
  latest release.

## [0.24.0] - 2026-11-27

Modules, Bluetooth headphones that play, a DualSense that works in games, game boxes with
each system's proportions and a Retro theme. psc-platform 2.7.0. Verified on a console over
its USB serial console: the dashboard and RetroArch games play through Bluetooth earbuds,
a DualSense on Bluetooth plays PlayStation games with RetroArch's stock profile and its PS
button opens the pause dialog, the RTL8821CU's Wi-Fi driver loads and scans, the Retro
theme and the new launch of a native port. In psc-sim: Settings > Modules, the tile shapes
of five systems, both themes. Known limits: homebrew apps and native ports still play
through HDMI when a Bluetooth output is chosen; Wi-Fi with the RTL8821CU scans and
authenticates but does not hold a connection yet (the adapter resets under radio load).

### Added
- Each system's tiles have the proportions of its game boxes: tall for NES, Mega Drive or
  PSP, wide for Super Nintendo and Nintendo 64, square for PlayStation. LPSX knows the
  box of some 80 systems by their id; `[media] cover = W:H` in a system's declaration sets
  it (docs/systems.md). The page of L1 / R1 follows what the row shows.
- Theme **Retro** (`themes/retro`, Settings > Display > Theme): a 1990s console look with
  the grey of the original console's shell, square corners, the four colours of its logo
  and a plain engineering typeface (Barlow, OFL).
- Themes: `radius` in `theme.ini` scales the corner rounding of every card, row, tile, pill
  and shadow (1 = LPSX's, 0 = square corners). docs/themes.md.
- Modules (docs/modules.md, API 1): features the user switches on and off in the new
  **Settings > Modules** page, each with its name, state and a one-line description. A
  module's detail page has its switch, state, version and origin.
- Built-in modules `wifi`, `ethernet` (network cable) and `bluetooth`, all on by default.
  A module that is off keeps its radio off without changing the switch on the Network or
  Bluetooth page. Network and Bluetooth leave the rail while their modules are off.
- Extension points for modules: `status` (items in the status bar: the Wi-Fi signal in
  four levels, the cable, Bluetooth, dim with no device connected), `menu.game` (entries in
  the game menu) and events (`MEV_STARTED`, `MEV_ONLINE` / `MEV_OFFLINE`, `MEV_LANGUAGE`,
  `MEV_LAUNCH`, `MEV_EXIT`).
- Glyphs `wifi-0` to `wifi-3`, `bluetooth` and `ethernet` (`tools/make-glyphs.py`).
- `/lpsx/modules/state.ini`: which modules are on.

### Changed
- A native port's launch: the flickering arcs, the shake, the shockwave and the six
  screen-sized circles of the end are gone (the circles alone slowed the console to a
  crawl). Light runs along the machine's edges, a glow settles behind it, it hops like any
  other launch, and the glow swells until its light takes the frame before the fade. 2.9 s
  instead of 3.4; `bolt.png` / `bolt2.png` are no longer loaded.
- Sound > Audio output applies at once, with no restart: LPSX moves its sound to the
  chosen output while running. A Bluetooth headset chosen as the output is used from the
  moment it connects (at power-on Bluetooth comes up after LPSX, so the choice was
  silently dropped for the whole session) and the sound goes back to the TV when it leaves.
  Choosing a paired headset that is not connected connects it.
- Wi-Fi uses the 2.4 GHz band only (`<home>/debug/wifi-5ghz` lifts it): a dual-band USB
  adapter on the console falls off the USB bus when it associates on 5 GHz.

### Fixed
- "Wi-Fi off" stops every `wpa_supplicant` and DHCP client of the interface, not only the
  ones in its pid files; a connection brings the interface up first.
- The Wi-Fi crash guard blocked a working driver when Wi-Fi was switched off and on again
  within 20 s: it took its own mark of the same boot for a crash. A mark only counts when
  it survived a reboot.
- Switching Wi-Fi on seemed to hang: `net.sh` waited for DHCP in the foreground (9 s with no
  network joined yet; for ever before this release's `-t 3`). `udhcpc` now runs in the
  background for Wi-Fi and the cable, and "Wi-Fi on" takes under 3 s on the console.
- Wi-Fi never listed a network: `net.sh` started `wpa_supplicant` with `-f <log file>`, which
  psc-platform's build does not have (it printed its usage and left with status 0). It is
  started without it and its presence is checked. A scan now waits for results (up to 12 s)
  instead of a fixed 4 s, too short for a dual-band adapter's first scan.
- A named audio output (a Bluetooth headset, a USB card) is played by a child process
  (`lpsx --audio-sink`) that owns the ALSA device and is fed through a pipe; the TV keeps
  playing until the output is ready. Opening a Bluetooth output through SDL gave no sound on
  the console and froze the dashboard; an output that hangs now costs a killed child and a
  toast. When the headset is switched off the sound goes back to the TV by itself.
- DualSense in games: the controller did nothing in RetroArch, or had its face buttons
  swapped and a dead right stick. SDL switched it to "enhanced reports", which the console's
  kernel cannot read (now off: `SDL_JOYSTICK_ENHANCED_REPORTS=0` in LPSX and `run.sh`), and
  the kernel has no DualSense driver, so the pad was numbered in the order of its HID report.
  `net.sh` loads psc-platform's `hid-dualsense` module (standard gamepad layout, Bluetooth
  and cable) at start and with Bluetooth; RetroArch's stock profile then fits as it is.
- PlayStation games: ports 1 and 2 are DualShocks, so the sticks of a pad that has them are
  analog in the games that read them (they were digital pads: the sticks did nothing). On
  the other systems the left stick moves like the D-pad.
- RetroArch's controller profiles no longer open its menu with the Home / PS button
  (`package.sh` drops `input_menu_toggle_btn`): that button is LPSX's.
- The PS / Home button of a controller (DualShock 4, DualSense and any pad with a Home
  button) does what the console's OPEN button does: in a game it pauses and asks (continue,
  change disc, save and exit, exit), in a homebrew app it quits it; in the dashboard it
  closes whatever is open and goes back to the games.
- Bluetooth audio never opened: bluez-alsa's ALSA plugin needs GLib from the Bluetooth
  package, and neither LPSX nor RetroArch could find it (the plugin's RUNPATH does not
  reach its libraries' own dependencies). LPSX loads those libraries before it opens the
  output, and `run.sh` puts the package's `lib/` on `LD_LIBRARY_PATH` for RetroArch and
  native ports when the Bluetooth output is in use.
- Bluetooth pairing no longer takes a fixed 35 s: `net.sh` stops waiting the moment the
  device is paired and connected, tries the connection twice, and logs BlueZ's reason when
  it fails. LPSX tells "connected" from "paired, but it did not connect".
- Add device: the row shows "Pairing…" with moving dots from the press on; a press no longer
  waits for the running search to end (the search is given up); devices found stay listed
  45 s after BlueZ drops them, so the list does not empty between searches or during a
  pairing; the device just paired stays in the list; devices without a name (beacons) are
  hidden; no search for 12 s after a pairing, so the new connection can settle.
- The cable adapter is looked for again only when the USB devices change, not every 10 s
  (each try kept the network worker busy for several seconds on the console).
- The help line of Settings shows one description at a time: the old one fades out, and
  the new one comes in once the focus has rested, instead of two texts over each other.
- `net.sh` lost its list of USB Ethernet drivers in 0.23.0, so the cable's bring-up took any
  network interface (the kernel's virtual `ifb0`) and ran DHCP on it for ever, every 10 s;
  the list is back, and an interface without a driver is never taken. `udhcpc` gives up the
  foreground after three tries (`-t 3`, about 9 s) and keeps trying in the background, for
  the cable and Wi-Fi, instead of holding the command when no DHCP server answers.
- A `net.sh` command that never returns (on the console it was the cable's DHCP above) no
  longer stops every later one: connection commands are killed after 90 s,
  status and device lists after 20 s, and the log says so. Before, the Bluetooth device
  list stayed empty and a Wi-Fi switched on stayed at "No adapter" for the whole session.
- The Bluetooth status item counts a controller SDL has on the Bluetooth bus as
  connected, so it is bright as soon as a Bluetooth controller is in use.
- A connections page or card refreshes the moment it opens, without waiting for the
  status bar's 10 s round.
- The network modules no longer ask the USB stick whether `net.sh` exists every second (and
  every frame on the Modules page): once per session. A busy stick made the dashboard stall.

### Diagnostics
- `tools/psc-run.py` and `tools/psc-put.py`: run a command on the console and copy a file to
  it (MD5-checked) over the USB serial console of `debug/usb-serial`.
- `<home>/debug/usb-serial` (development): the console's micro-USB port becomes a serial
  port (CDC ACM) with a root shell on the computer that powers it. No driver, no network.
- `<home>/debug/ssh` (development): with public keys in it (the format of `authorized_keys`),
  the console's own sshd runs for the session on port 2222: root, keys only, no passwords, everything in
  RAM. Without the file nothing listens.
- `<home>/debug/bt-wake` (experiment): before the suspend, `power.sh` allows the USB
  Bluetooth adapter and the hubs and host controller above it to wake the console, and logs it.
- `net: bt devices: N listed, N paired, N connected` in `lpsx.log` whenever BlueZ's list
  changes; `<home>/debug/bt-trace` adds to `net.log` `bluetoothctl`'s raw answer, the Bluetooth
  firmware path and the kernel's `RTL:` lines, what each search found, and the steps of the
  cable's bring-up.

## [0.23.0] - 2026-11-20

System update over the network, settings laid out like a console's, Bluetooth audio, and a
card that pairs a Bluetooth controller by itself. psc-platform 2.6.0. Verified: the console
build (zero warnings, psc-check), the updater against the real releases v0.21.0 to v0.22.0
(249 KB of 41 MB downloaded; edited config kept, dropped files removed, an install cut
halfway finished, a cancelled or corrupted download leaves nothing), every screen on
psc-sim. On the console: the settings, the "no controller" card and Bluetooth controllers
through a Realtek RTL8821C receiver. Not yet on the console: a real update, Bluetooth audio.

### Added
- System update over Wi-Fi or cable (Settings > System > System update), the way lpsx.dev
  updates a stick: the latest release from `lpsx.dev/services/releases` (GitHub as a
  fallback), its manifest checked against `SHA256SUMS` and compared with `lpsx/MANIFEST`;
  only the files that changed are downloaded, as byte ranges of the release zip, and each
  one is checked (size + SHA-256) into `lpsx/.update/`. "Restart and update" exits 13 and
  `boot.sh` runs `update.sh` from RAM: files moved into place, what the release dropped
  removed (only while unchanged), `MANIFEST` last, `.update/` deleted, console restarted.
  An install cut by a power cut finishes at the next power-on; an unfinished download is
  removed. `settings.ini`, `state.txt`, `profiles/`, `logs/`, `backup/` and the games are
  never touched; an edited `lpsx.conf` / `retroarch.cfg` gets the new copy as `.new`; a
  replaced boot payload is backed up once to `lpsx/backup/`, as the web does. Checking and
  downloading need a connection (the rows say so without one).
- A daily check while online (`update_auto`, on by default; `update_last`), with a toast
  when a new version is out. It never installs anything by itself.
- Sound > Audio output (`audio_out`): HDMI, the ALSA cards (a USB headset or DAC) and paired
  Bluetooth headphones and speakers (`bt_<address>`, bluez-alsa from psc-platform 2.6.0),
  applied by `run.sh` to the frontend (`AUDIODEV`) and RetroArch (`audio_device`,
  `ALSA_CONFIG_PATH`, a 128 ms buffer over Bluetooth); a Bluetooth device that is not
  connected at launch falls back to HDMI.
- "No controller" card: whenever no controller is connected, a card asks for a USB
  Bluetooth receiver in a free port (step 1) and, as soon as one is plugged in, switches
  Bluetooth on and pairs the first controller put in pairing mode with no question (step 2:
  how DualSense, DualShock 4, Switch Pro and 8BitDo enter it, live status); it closes once a
  controller is connected, wired or not. For consoles whose two front ports are all they
  have. Only game controllers are paired that way, one per card; one that does not pair is
  left alone for a minute. The receiver is found by its USB class even with Bluetooth off.
  `LPSX_PADWAIT=0` turns the card off (psc-sim).
- Bluetooth > Add a device: the search shows what is nearby with its kind (controller,
  keyboard, mouse, audio...); Devices lists the paired ones.
- More USB adapters, with psc-platform 2.6.0: Realtek Bluetooth chips RTL8723D, RTL8821C,
  RTL8822B/C and RTL8761B, and the Wi-Fi drivers r8188eu, rt2500usb, rt73usb, carl9170 and
  ar5523 besides MT7601U, RT2800 and rtl8xxxu. `net.sh` loads only the driver of the adapter
  that is plugged in (`aliases.txt`), sets the firmware folder before any driver loads, and
  writes the kernel's last messages to `logs/net.log` when an adapter does not come up.
  Realtek's own Wi-Fi drivers (8821CU, 88x2BU, 8812AU, 8821AU) are in the package but not
  enabled yet: their adapters are reported as not supported.
- A Wi-Fi or Bluetooth switched on before its dongle was plugged in starts by itself once
  the dongle is there; the USB devices plugged in are logged (vendor, product) whenever they
  change.
- Illustrations (`assets/ui/`, `tools/make-illustrations.sh`): a game controller (based on
  an icon by Tuan Nguyen, CC Attribution) and a USB Bluetooth
  receiver.
- `net.sh http <url> <out> [<from>-<to>]`, `net.sh bt audio <mac>`; `net.sh bt devices`
  adds BlueZ's icon as a fifth field.

### Changed
- Settings are laid out like a console's: seven categories on the rail (Profile, Display,
  Sound, Network, Bluetooth, Library, System) and sub-pages inside the card (Display >
  Theme / Graphics / Screensaver, Sound > Audio output, System > Language / System update /
  Date and time / About), with the category as their kicker; Circle goes back to the row it
  came from. System also has "Restart the console".
- A help line at the foot of the card describes the focused option, or the category while
  the focus is on the rail; texts fade from one to the next.
- A value that does not fit its row is cut with an ellipsis and scrolls as a marquee on the
  focused row; it no longer runs over the label.
- Wi-Fi and Bluetooth only offer networks and devices once switched on with an adapter that
  answers.
- User-visible text says LPSX instead of LPSX, in the six languages and the default
  theme's name.

## [0.22.0] - 2026-11-19

A lighter dashboard: a frame costs 33 to 46 % less on psc-sim, with the same picture but
for the covers' filtering. On the console the dashboard already held 60 fps at 1080p with
vsync; without it (`bench`) 0.21.0 reads 110.8 fps and a run of this code that was
disturbed (the selection was moved while it ran) 113.6: not yet measured cleanly there.

### Changed
- Generated backgrounds (games without a background image) are drawn straight into the
  frame: the gradient, the two lights and the legibility scrim are worked out per vertex
  of a 20 x 32 grid and the pixel only interpolates the colour and adds the dither. They
  were worked out per pixel into a 640x360 target 20 times a second, in two passes, and
  that target read back by a full-screen textured quad every frame. A crossfade between
  two generated backgrounds is the same single pass; one to or from an image still goes
  through the target, now rendered in one pass (the scrim is part of the palette pass).
  Same picture to 2/255. `bg_mesh=0` in `settings.ini` draws them through the target.
- Covers are sampled bilinear in the nearest mipmap level (4 texels a pixel) instead of
  trilinear (8): a tile only has two sizes on screen. The one visible change: the fine
  detail of a cover is filtered slightly differently. `cover_trilinear=1` in
  `settings.ini` brings trilinear back.
- The inside of every cover runs without the rounded mask's distance field: the unfocused
  ones as plain textured quads, the focused one with only its sheen and top light. Same
  pixels.
- A stroked shape (the focus rings) is drawn as the four strips of its frame instead of
  one blended quad over everything the ring surrounds. Same pixels.

Measured on psc-sim (llvmpipe, one thread, 12 demo games, ms per frame, 0.21.0 -> now):
1280x720 at rest 30.3 -> 20.1, moving through the row 35.4 -> 19.3; 1920x1080 at rest
65.1 -> 41.9, moving 74.4 -> 40.1. llvmpipe is not the GE8300: check it on the console
with the `bench` file.

## [0.21.0] - 2026-11-18

A CRT filter light enough for the console: about 7x cheaper on the games and 4.5x on
the dashboard on psc-sim, with the same look. Not yet measured on the console.

### Changed
- CRT filter, much lighter for the console's GPU, same look. Games: the presets no longer
  set `scale_type`, so RetroArch draws the pass straight to the screen instead of into an
  extra viewport-sized FBO that a second pass then copies out; `crt-lpsx.glsl` takes 1
  bilinear fetch per pixel instead of 5, works out its constants (line count, gain,
  mask levels, corner radius) per vertex and hands them over as flat varyings, draws the
  gaussian beam without exp or division and keeps its colour maths in mediump.
  Dashboard (`src/crt.c`): the same maths, 1 fetch instead of 5, constants as flat
  varyings. Measured with the new `tools/crt-bench` on psc-sim: the filter costs about 7x
  less on a game frame and 4.5x less on the dashboard; the look stays within 38-44 dB PSNR
  (README, "CRT filter cost").

### Added
- `crt_shader=quality` in `settings.ini`: the games' CRT filter with the previous maths
  (`crt-lpsx-{soft,strong}-quality.glslp`, `crt-lpsx-quality.glsl`); the launch request's
  `crt=` takes `soft-quality` / `strong-quality`.
- `crt_pass=mesh` in `settings.ini`: the dashboard's CRT pass drawn as a curved mesh
  (curvature, vignette and edge per vertex), to try on the console; the default stays the
  per-pixel pass, the faster of the two on psc-sim.
- `tools/crt-bench`: times the CRT shaders the way RetroArch draws them, and the
  dashboard's pass through the real `src/crt.c`, and compares the pictures (psc-sim's
  Docker image).

## [0.20.0] - 2026-11-17

Connections: Wi-Fi, Bluetooth controllers and a USB network cable, from RAM, and the
console's kernel: which one runs, and putting Sony's back so all of it works. Verified on
the console: SDL3 runs LPSX; the kernel restore (Project Eris v47 to Sony's) with its full
backup first; on Sony's kernel the network modules load. Not yet tried with real Wi-Fi /
Bluetooth / Ethernet adapters.

### Added
- Settings, Connections: switches for Wi-Fi and Bluetooth, the networks in range (the
  password on the on-screen keyboard, only its WPA hash kept on the stick), Bluetooth
  controllers (search, pair with no PIN, forget), a USB Ethernet adapter that connects by
  itself, and the clock set over the internet. The settings rail fits nine sections.
- Settings, About, Kernel: shows the running kernel (Sony, Project Eris v47, ModMyClassic
  2019, other). On one that is not Sony's, it can put Sony's back from the console's own
  recovery partition: a full read-only firmware backup first (also on its own, Square),
  the current kernel copied to the stick, the write checked and undone at once if it does
  not match, and a way back to the previous kernel. The only place LPSX writes the
  internal memory; while it is being proven on more consoles it needs the file
  `lpsx/kernel-write-ok` on the stick. Recovery guide: https://lpsx.dev/recovery
- The on-screen keyboard has a symbols layer (Shift: A, a, #+=) and longer texts.

### Changed
- SDL3 3.4.20 with sdl2-compat runs LPSX on the PSC compositor (psc-platform 2.5.0): the
  same SDL2 calls, newer controller support. If LPSX shows no picture with it, the next
  start uses SDL 2.0.4 again by itself; `sdl=stock` in settings.ini turns it off.
- POWER waits while the kernel is being written.

### Platform
- psc-platform 2.5.0: `psc-sdl3`, `psc-net`, `psc-bt` and `psc-netmod-stock` ship in
  `lpsx/compositor/`.

## [0.19.0] - 2026-11-16

Less stutter: at start-up, on the dashboard, with a menu open and in the launch.
Verified on the console through five rounds of test builds (logs with `debug/perf`):
start-up 2072 ms -> about 800 ms, no more frames of 0.2 to 0.9 s when the selection
moves to another system, the settings at 60 fps instead of 31 to 50. Not yet timed on
the console: the game menu with the last change to the cards, and the start-up with the
last two reads moved off the main thread.

### Changed
- Start-up: the library, the launch declarations of every system, the interface's icons
  and the saved selection are read from the stick on a thread while the splash plays, and
  the audio device opens on another. The logo's fade and fill and "Loading" animate at
  the display's rate instead of a few times a second, and the animation no longer adds
  its own 0.65 s to every start. The splash then stays until the covers on screen and the
  background are in (0.7 s at most) and dissolves into a finished dashboard.
- Nothing reads the stick on the main thread while the dashboard runs. A file on the
  stick goes through its FUSE daemon and a question to it waits while the stick is busy:
  the launch declaration read when the selection settled on another system (250 to 860 ms
  on the console), a help bar set's icons the first time it showed, the settings asking
  every frame whether the compositor package exists, the free space of the About page.
- Fonts are read once into memory: a new title or letter no longer reads the stick in
  the middle of a frame.
- An open menu costs the GPU half as much, same picture (to 2/255): its scrim is folded
  into the frame under it by the shaders instead of drawn as a full-screen layer
  (`scrim_fold=0` draws it), and inside a glass card the fill and the shadow under it are
  one layer (`card_merge=0`).
- Launch: the game's art is painted into the illustration and its texts are made once
  the selection settles, on a thread, not on the frame Play is pressed; the field that
  opens the launch hides the dashboard from the GPU as it grows.
- L1 / R1 land on a page whose covers are already there (the next and previous pages
  are decoded ahead; covers stay in a 32 MB cache), and a game's background is ready
  sooner (the last three decoded are kept, the next game's is decoded ahead).
- The help bar's sets are made when first shown (start-up: 722 ms -> 19 ms on the console).
- `debug/perf` logs every frame over 25 ms with what it was made of (`perf: slow
  frame`), where the main thread was when a frame hung over 150 ms (`perf: stuck at`,
  addresses for addr2line on the unstripped build), a line per start-up step (`boot:`),
  how long the dashboard took to be ready under the splash, and the backgrounds' and the
  launch art's times.

## [0.18.0] - 2026-11-16

Native ports of PlayStation games, USB transfer between two sticks, the library check, and
record mode. Checked in psc-sim only: nothing of this release has been verified on the
console yet (released so on purpose: there is no adapter at hand for a second USB drive).
In the simulator: the native ports (listing, chip, launch), the transfer (browse, copy both
ways, stop, the drive vanishing mid-copy, not enough space, the FAT32 4 GB limit, delete,
the offer, Settings) and the library check (a library broken on purpose, LibCrypt images,
a case-sensitive disk). Not verified on the console: detecting and mounting a real second
drive, remounting it writable, power drop-outs on the front ports, a real native port
started from LPSX, and the cost of the native-port launch on the console's GPU.

### Added
- Native ports of a system's games. A game recompiled to run on the console itself (no
  emulator) goes in `<root>/games/<id>-native/<name>/` (`games/psx-native/` for the
  PlayStation; `[library] ports` in the declaration), in the layout of a homebrew app
  (`app.ini`, the program, `cover.png`), and is listed among that system's games like any
  other, not under Homebrew. Its tile carries a "Native port" chip, and its launch is its
  own (lpsx-design guidelines/06, "Launch: a native port"): the PlayStation takes the disc
  as always, then charges up: energy runs along its edges, an aura builds, arcs flicker,
  it shakes, rises on a shockwave and the energy floods the frame (3.4 s). A system
  without an energized machine shows the cover as a card that switches itself on. It
  starts as a program (`kind=app`); graphics levels, the CRT filter and attract-mode demos
  do not apply to it.
- Record mode, for videos made in a simulator: `LPSX_RECORD=<file or fifo>` makes time
  advance exactly `1/LPSX_RECORD_FPS` (default 60) per presented frame and appends every
  frame as raw RGBA; scripted inputs and screenshots follow that clock;
  `LPSX_RECORD_SECONDS` ends the run. Normal runs are not affected.
- USB transfer: copy files between the LPSX stick and a second USB drive with the pad
  (`docs/usb-transfer.md`; lpsx-design `usb-transfer*.html`). Plugging a second drive in
  shows a pill on the Home for 8 s (Square opens the transfer; nothing opens by itself),
  and Settings, Library has "Transfer files". One card with two panes, one per drive:
  Left / Right change pane, Cross opens a folder or marks a file, Square marks, Start
  copies what is marked to the other drive, Triangle opens the options. The
  destination is the folder open in the other pane or, on the LPSX stick, the games
  folder of any system declared in `systems/`. Both directions.
- The copy runs on its own thread with a progress card (bytes, file count, time left) and
  can be stopped. Free space is checked first; files already on the destination with the
  same size are skipped, so a copy cut short can be repeated. Each file is written as
  `<name>.lpsx-part`, flushed and renamed; the second drive is mounted read-only and is
  writable only while it is the destination. A drive that disappears mid-copy ends the
  copy with a message and the unfinished file is removed. After a copy to the LPSX stick
  the library is rescanned.
- Library check: Settings, Library, "Check library" (`docs/library-check.md`; lpsx-design
  `library-audit.html`). It reads every system declared in `systems/` and lists, game by
  game, what keeps a game from being listed or from starting: a folder without `Game.ini`,
  a `Game.ini` without `Discs=` or naming a disc that is not there, a `.cue` or `.m3u`
  that points to a missing file (or writes its name with other capitals on a
  case-sensitive stick), empty files, a `.bin` without its `.cue`, an empty game folder, a
  system whose core is missing, a homebrew app without `app.ini` or its program, an
  unfinished copy, an `.sbi` that is not named like its disc, and a LibCrypt-protected
  disc without its `.sbi`: the serial is read from the image (`SYSTEM.CNF`) and looked up
  in `systems/psx.protected` (197 serials, from PSX Data Center's SBI list). The
  native ports folders are checked too, with the rules of homebrew apps. Each problem
  shows the file and the folder. Read-only; the scan runs on its own thread.
- USB transfer, Triangle: options. "Eject USB", and "Delete N items" for what is marked on
  either drive, after a confirmation (Cancel focused). LPSX's own folder cannot be deleted.
- `LPSX_USB2=<folder>` makes a folder play the second drive (psc-sim) and
  `LPSX_USB2_KBPS=<n>` slows the copy down, to test the flow without hardware.

## [0.17.0] - 2026-11-15

Interface sounds. Checked in psc-sim (the sim has no audio output: the sounds were reviewed
from `LPSX_SFX_DUMP`) and on the console.

### Added
- Interface sounds on the dashboard, Settings, the game menu and the keyboard
  (lpsx-design guidelines/06 "Sound"): a tick per move, a soft wooden tap for a system
  (higher for the next, lower for the previous), two quick taps for a page, short notes for
  open / back / confirm / play. Synthesised at start like the launch clicks, no sound
  files; up to four at once. Nothing sounds when nothing moved, during the screensaver or
  during the launch.
- Settings, Sound, "Interface sounds" (on by default, setting `ui_sounds`); the Volume of
  that page scales them. The launch click plays either way.
- `LPSX_SFX_DUMP=<dir>` writes every effect as a WAV, to review them or put them on a video.

## [0.16.0] - 2026-11-15

The first start asks for the language. Checked in psc-sim only; not yet verified on the
console.

### Added
- On a new install (no `settings.ini` yet) the welcome opens with a language page: every
  installed language in its own name, Up / Down to pick, Cross to apply it. The
  presentation that follows is already in the chosen language. The page is shown even when
  the presentation is hidden, and only once: the answer is stored as `language_asked = 1`.
  Existing installs are not asked (a `settings.ini` without the key counts as answered).

### Changed
- The default language is English (`language = en`, was `es`). It is the one focused on
  the language page.

## [0.15.0] - 2026-11-15

Flat launch animations. Checked in psc-sim only; not yet verified on the console.

### Changed
- The launch animations are flat illustrations instead of 3D models (`launch = flat`, the
  design of lpsx-design's "Launch: flat"). A field of the game's colour wipes over the
  dashboard, the system's machine drops in and floats, and its medium goes into it: the
  disc under the PlayStation's lid (no jewel case any more), the cartridge into the slot
  of the Nintendo 64, Super Nintendo and Mega Drive, through the front door of the NES,
  into the back of the Game Boy, Game Boy Advance and PSP, the coin into the arcade
  cabinet. A machine with a screen lights it up in the tones of the game's cover and the
  screen grows into the frame; the others light their lamp and hop. No white flash before
  the fade. The cover on the medium is painted in five flat tones of its own palette.
  Every layer is one textured quad: no models, no depth buffer.
- A system without an illustration (homebrew apps, a minimal declaration) gets the generic
  launch on the same field: the game's cover as a card that floats, turns once and grows
  into the frame (`docs/systems.md`, "The launch").

### Removed
- The 3D launch: the jewel and keep cases, the cartridges and consoles as models, the
  coin and "INSERT COIN / CREDIT 1", the white flash, their shaders, the multisampled
  target of the scene and the warm-up of all of it at start-up. `assets/models/` (2.3 MB)
  and `tools/models/` are gone; `src/main.c` is 1,300 lines shorter.
- Declaration keys that only that renderer read are ignored: `[media] shape`, `aspect`,
  `color`, `art`, `media_art` and `[animation] launch`, `slot`, `idle`. A game's own disc
  or cartridge picture is no longer read. The settings `msaa` and `scene_aa` are ignored:
  the window has no multisampling.
- Assets nothing loaded: the pixel-art button icons (`assets/icons/`, superseded by
  `assets/glyphs/`; `tools/make-icons.py`) and the brand's `logo.png` and `mark.png` (their
  SVG sources stay).

## [0.14.1] - 2026-11-15

The POWER button works: it suspends the console and brings the session back.

### Fixed
- POWER suspends the console (red LED) and POWER again resumes the LPSX session; it was
  ignored since 0.3.0 because the session did not come back. Cause: Sony's power manager
  unmounts the USB stick before it suspends, and at the resume the kernel disconnects the
  stick and finds it again a few seconds later, while LPSX's session scripts and its
  button daemon ran from the stick and kept logs open on it.
  Now `boot.sh`, `run.sh`, `power.sh` and `lpsx-buttons` run from copies in RAM
  (`/tmp/lpsx-run`) and log there (`logsync.sh` appends the logs to the stick);
  `power.sh suspend` closes the game (saved) and the frontend, writes the logs out and
  unmounts the stick; `power.sh resume` waits up to 20 s for the stick (sda1 / sdb1, label
  SONY*), mounts it and only then starts the compositor and the frontend. If the stick
  does not come back the console restarts instead of staying on a black screen.
  Verified on the console with a FAT32 stick (three suspend / resume cycles); not tested
  with an exFAT stick. An empty file `lpsx/debug/no-power-suspend` on the stick turns it
  off (POWER ignored, everything runs from the stick as before).
  `lpsx/logs/suspend.log` records every suspend and resume step.
- The power LED no longer stays orange during a LPSX session: Sony's start-up leaves the
  red LED on next to the green one and nothing turned it off; `boot.sh` now does.

## [0.14.0] - 2026-11-15

Menus that speak the dashboard's language, and a generic launch animation for systems
whose hardware LPSX does not know. Checked in psc-sim and built with the console
toolchain; not yet verified on the console.

### Added
- Generic launch animation, `launch = cover`: the game's cover turns once about itself
  with a halo of its accent colour and flies into the camera. It is now the fallback for
  every system that declares neither `[animation] launch` nor `[media] shape`, instead of
  a made-up cartridge and console (or a CD case). Homebrew apps use it (they were shown as
  a HuCard going into a PC Engine). Systems with a declared shape keep their hardware
  animation.

### Changed
- Menus redesigned to follow the dashboard's language (design source:
  [lpsx-design](https://github.com/vcalderondev/lpsx-design)): every menu is a glass card
  over the dimmed game art, the focus is the same white ring as on the tiles, and no
  selection is a filled bar of colour any more.
  - Settings: no longer an opaque full-screen list. The status row stays, the sections are
    a rail on the left and the focused section is already open in a card on the right
    (Cross / Right enter it, Circle / Left go back, Triangle closes). The Profile card
    shows the avatar, the name and the games played.
  - Game menu: a card on the right, so the focused cover and its title stay visible;
    "Play" is a white primary button.
  - File picker, on-screen keyboard and confirm dialogs: same cards, ring and buttons;
    the destructive answer is tinted, never filled.
- `src/ui.c`: the shared components (scrim, card, ring, focus, kicker, text fitting).
- The settings no longer clear the screen to a flat colour: the art keeps drawing under
  them (one more blended full-screen pass; to be measured on the console). Theme keys
  `pill` and `panel` are no longer used by these menus.
- Checked in psc-sim at 720p only; the in-game pause dialog still has the old look.

## [0.13.0] - 2026-11-15

A picture for your profile, picked from the stick, and a dashboard whose focus moves up to
the system tabs and the profile. Checked in psc-sim and built with the console toolchain;
not yet verified on the console.

### Added
- Profile avatar from a picture: Settings > Profile > Avatar opens a file picker on the
  USB stick; the chosen PNG / JPG / BMP / GIF is cropped to its centre square, scaled to
  256 px and saved as `profiles/<id>/avatar.png`. "Remove avatar" goes back to the
  initials.
- Dashboard focus moves up: Up from the games reaches the system tabs (Left / Right change
  the system, Cross or Down go back), Up again the profile (Cross opens Settings >
  Profile).
- File picker (`src/filepicker.c`): a reusable card that browses the stick's folders
  (folders first, files filtered by extension, preview of the highlighted image, last
  folder remembered per use in `picker.<id>`). Previews and the caller's `accept()` run on
  a worker thread, so a 12 MP photo never blocks a frame. `src/image.c` holds the decode /
  crop / scale / atomic PNG write helpers.

### Changed
- D-pad Up / Down no longer change the system directly: they move the dashboard focus.
  L2 / R2 change the system from anywhere, as before.

## [0.12.2] - 2026-11-15

Games start again and no longer stall on a slow stick. psc-platform 2.4.1.

### Fixed
- Every game closed a few seconds after starting (`retroarch exit=139`) since 0.12.0:
  RetroArch crashed on the `GET_STATUS` question of `lpsx-buttons`' watchdog. Fixed in
  psc-platform 2.4.1 (`platform.lock`), verified on the console.
- Games on a disc image no longer stop for ~300 ms every couple of seconds on a slow USB
  stick. `run.sh` sets the kernel read-ahead of the stick to 2 MB (default: 128 KB), so
  the image is read ahead in long bursts instead of small reads that each took ~200 ms.
  Measured on the console with Bloody Roar II on a Kingston DT 101 G2: 32 stalls (11.4 s)
  in 98 s before, 4 stalls (1.7 s) in 130 s with the 2 MB read-ahead.

## [0.12.1] - 2026-11-15

Packaging only: the console runs exactly what 0.12.0 runs.

### Added
- Release manifest: `lpsx/MANIFEST` in the zip, and `lpsx-v0.12.1.manifest` next to
  it (covered by `SHA256SUMS`), list every folder and file of the package with its
  SHA-256 and size. The web installer (lpsx-web `/install`) compares it with the copy
  left on the stick by the previous install, downloads only the changed files as byte
  ranges of the zip, deletes the files a release dropped and repairs damaged ones.

## [0.12.0] - 2026-11-15

A boot that shows it is alive: the logo and "Loading" instead of a black screen.
psc-platform 2.4.0. Verified on the console (1080p, Weston 16) on top of 0.9.1; with the
0.10.0 and 0.11.0 changes it has only run in the simulator.

### Added
- Boot: no more long black screen between Sony's animation and the dashboard. The boot
  splash (the logo with dark letters, the first frame of LPSX's own splash) now carries
  "Loading" at the bottom right with three dots that light up in turn, in the language
  set in Settings (`boot.loading` in every `.lang`; `assets/boot/loading-<lang>[-1080].png`
  for the boot payload, made by `tools/make-boot-text.py`). `boot.sh` keeps the payload's
  splash up until the compositor is swapped (the package is unpacked before, not after,
  stopping Sony's Weston), starts it again on the new compositor and closes it when
  LPSX's splash is on screen; LPSX's splash shows the same text and keeps the dots
  moving during the library scan. Needs the boot payload of psc-platform that ships
  `splash.sh`; with an older payload the screen stays black as before.
- `tools/sim-boot.sh`: the whole boot sequence on the desktop simulator, filmed, with the
  black stretches listed.

## [0.11.0] - 2026-11-15

A more responsive dashboard, and antialiasing only where the 3D is. Measured in the
simulator; not yet verified on the console. Three switches in `settings.ini` undo the
riskier parts one by one: `scene_aa=0`, `tile_split=0`, `shader_cache=0`.

### Changed
- A more responsive dashboard at 1080p, same picture. The window has no multisampling
  any more: the launch's 3D is antialiased in its own 4x target (`scene_aa=0` restores
  the window's MSAA) and the disc's and coin's round edges are smooth. A change of
  background is one pass instead of two, covers no longer make the GPU shade the
  background under them (`tile_split=0` to compare), soft shadows are baked once per
  size, the settings section costs a tenth, generated backgrounds redraw 20 times a
  second.
- Nothing waits for the USB stick on the render thread: the log is written by its own
  thread, a decoded background is uploaded a strip per frame.
- Start-up: the library scan lists each folder once (it asked the stick for up to 12
  file names per game) and the linked shaders are cached on the stick
  (`cache/shaders`, `shader_cache=0` to turn it off). `boot:` lines in the log time
  each start-up phase; an empty `debug/perf` file adds frame times, stalls and input
  latency once per second.
- Launching a game with the same graphics preset as last time writes nothing to the stick.

## [0.10.0] - 2026-11-15

Nintendo 64 that plays: lighter core options, a Native graphics level, and a watchdog for
games that hang. psc-platform 2.3.1.

### Added
- Graphics: a third level, **Native**, for systems that declare it (`native_720` /
  `native_1080` in the system's `[graphics]`): the core renders at the display's own
  resolution. Nintendo 64 (960x720 / 1440x1080) and PSP (1440x816 / 1920x1088). Settings
  > Graphics steps Original, Enhanced, Native; systems without it keep two levels.
  Checked in the simulator; not yet verified on the console.
- Nintendo 64 graphics presets (`systems/n64.ini`): Mupen64Plus-Next's defaults ran Super
  Mario 64 slow on the console. Every level now runs GLideN64 on its own thread, without
  colour / depth buffer copies to RDRAM, LOD emulation or hybrid filter, and dupes frames;
  Original is the console's own 320x240 (verified on the console: Super Mario 64 plays
  well, and cleaner than before), Enhanced is 640x480. Core option keys may contain `-`.
- Game watchdog (`lpsx-buttons`): a RetroArch whose main loop stopped is closed and the
  dashboard comes back, instead of a console that looks frozen (a hung core answers
  neither RESET, OPEN nor Start+Select). The daemon asks RetroArch `GET_STATUS` every 2 s
  over its command interface: 20 s without an answer (60 s for a game that never answered:
  core and content load before the loop starts) closes it, and RESET on a game that does
  not answer closes it at once. `logs/buttons.log` and `logs/session.log` say so;
  `debug/no-watchdog` turns it off. Tested under ARMv7 emulation (a core hung from the
  start, a game stopped mid-session, a healthy game); not yet verified on the console.
- `logs/session.log` records the size of the launched content (a truncated copy is the
  usual reason a game never starts).

### Fixed
- Nintendo 64: a ROM that never starts (a truncated copy) no longer freezes the console
  (psc-platform 2.3.1: the core gives control back to RetroArch before the game's first
  frame).

## [0.9.2] - 2026-11-15

Lighter launch animations. Measured in the simulator; not yet timed on a console.

### Changed
- Launch animations: several times cheaper for the console's GPU, same picture. The
  solid parts of the 3D models are drawn with blending off (the PowerVR then shades each
  pixel once instead of every layer of every part), with their own small shader (lighting
  per vertex) instead of the general one, and the models ship optimised
  (`tools/models/optimize.py`: parts merged by material, 16-bit indices, decimated within
  0.05 - 0.10 mm; 134,000 -> 104,000 triangles, 402,000 -> 86,000 vertices, 12.6 -> 2.3 MB
  to read from the USB stick at start-up).
- The launch runs on real time down to 10 fps (it ran slow under 20 fps).
- `logs/lpsx.log` gets one line per launch with how it ran (`launch: N frames in X s
  (fps), worst frame`).

### Fixed
- Stripes across cartridge labels and case covers in the launch (the print fought with
  the paper behind it for the depth test; the depth buffer is also ten times finer now).

## [0.9.1] - 2026-11-15

### Fixed
- PlayStation, PSP and DVD cases: the cover art no longer shows mirrored on the inside of
  the booklet and through the clear case; the paper's other faces are plain paper.

## [0.9.0] - 2026-11-15

The real hardware in every launch: 3D models of each console, cartridge and case.

### Added
- Launch animations for every system, with the real hardware modelled in 3D (Blender, by
  script, from published measurements, design-patent drawings and photos measured to scale;
  `tools/models/`, no logos or lettering). LPSX loads them from `assets/models/*.lmdl`
  (`src/meshes.inc`) with plastic shading; a missing model falls back to a procedural one.
  - Consoles: Nintendo 64, Super Famicom / PAL Super Nintendo, Mega Drive (model 1), NES,
    PC Engine, Game Boy and Game Boy Advance, each with its moving parts (dust flaps, the
    NES door, power switches, the PC Engine's card lock, LEDs, the handheld screens).
  - Media: N64, Super Famicom, Mega Drive, NES, Game Boy and GBA cartridges, the HuCard,
    the PS1 jewel case, DVD and UMD keep cases, the UMD.
  - Each cartridge goes in the way it really does, as deep as it really does: N64 and Super
    Famicom stand in their top slot, the Mega Drive cartridge in the disc's slot, the NES
    cartridge slides connector first through the door and is pushed down, the HuCard lies in the PC Engine's
    tray, the Game Boy and GBA take it at the back and turn round to light their screen.
- A click the moment the cartridge seats (synthesised; a firm latch on top loaders, a latch
  with a spring on front loaders, a small snap on handhelds), even with the music off.
- `systems/gb.ini` (Game Boy / Color, Gambatte). `[media] shape` is read (it was ignored).

### Changed
- `megadrive.ini` and `snes.ini` declare the real cartridge proportions (109 x 70 and
  128 x 87 mm); `apps.ini` the HuCard's.
- Model assets are installed with the others (`tools/install.sh`, `scripts/package.sh`).

## [0.8.0] - 2026-11-14

Hardware-rendered cores and a CRT look, for the dashboard and the games.

### Added
- PlayStation Portable (`systems/psp.ini`, games in `/media/games/psp`: iso, cso, chd, pbp)
  on PPSSPP, and Nintendo 64 on Mupen64Plus-Next, both drawing with GLES 3 on the console's
  GPU (psc-platform 2.3.0). The release installs PPSSPP's data in `retroarch/system/PPSSPP`.
  Graphics → PSP switches 480x272 (Original) and 960x544 (Enhanced).
- CRT filter (Settings → Display → CRT filter: Off, Soft, Strong; `crt=` in
  `settings.ini`): scanlines, aperture grille, slight curvature, halation and vignette.
  The dashboard draws through one extra GLES 3 pass (`src/crt.c`, MSAA kept, applied
  live, also on the splash, the launch animation and the in-game dialog); games get the
  same look from `lpsx/shaders/crt-lpsx-*.glslp`, which `run.sh` hands to RetroArch
  (`video_shader_enable` in the extra config, `--set-shader`) for software and GLES 3 cores.
  Launch request: new `crt=` line.

### Changed
- psc-platform 2.3.0 (`platform.lock`).

### Fixed
- In-game dialog: a slow first frame could throw the selection pill off screen (its
  frame step is now capped like the dashboard's).

## [0.7.0] - 2026-11-14

### Added
- Game menu: Start on the dashboard opens a card over the selected game with Play, Add to /
  Remove from favourites and Add to a folder, which drops down the folders (a check on the
  ones holding the game) and "New folder…" (on-screen keyboard). Favourites and every
  folder are rows after the systems (Favourites one press Up from the first system); they
  are per profile (`profiles/<id>/collections.tsv`) and a folder disappears with its last
  game. Cross still plays; the help bar shows Start = Options.
- Save and exit: OPEN in a game adds "Save and exit" to the pause dialog. The state goes to
  RetroArch's slot 9 (`LPSX_RESUME_SLOT` in `lpsx.conf`), `run.sh` checks it was written
  and records the game in `profiles/<id>/resume.tsv`; the next Play on it asks "Continue
  where you left off?" (Continue loads the state with `--entryslot`; Start over forgets it).
- Homebrew apps: `systems/apps.ini` (layout `apps`, `/media/games/apps/<name>/app.ini`)
  lists native programs; `run.sh` runs them from their folder, RESET or OPEN quit them
  (docs/systems.md).
- Themes: `lpsx/themes/<id>/theme.ini` colours plus optional fonts, glyphs, menu music
  and system logos, chosen in Settings → Display → Theme and applied by restarting LPSX
  (docs/themes.md, example `dist/themes/sunset`).
- Power LED: green breathes while the dashboard is on screen, solid in a game
  (`led=solid` in `settings.ini` keeps it solid; an on/off-only LED gets a slow beat).
  The console has only green and red LEDs, so there is no blue.

### Changed
- Start no longer launches the selected game on the dashboard (it opens the game menu).
- The restart confirmations (Display, Theme) say "Restart" instead of "Delete" and drop
  the profile-deletion note.

## [0.6.0] - 2026-11-14

The LPSX brand on the console, and a boot that no longer cuts Sony's animation.

### Added
- The LPSX logo (frontal LPSX, one colour per letter) at the top centre of the dashboard,
  entering letter by letter each time the dashboard appears; 720p and 1080p renders in
  `assets/brand/` (`tools/make-brand.py`), installed by the zip and `tools/install.sh`.
- Startup splash: the LPSX logo fades in with dark letters and fills them with colour, voxel
  row by voxel row from L to X, as LPSX loads; then it dissolves into the dashboard. The boot
  screen before it (`assets/splash.png`) stays black, so the logo shows only once.

### Fixed
- Sony's boot animation plays to the end before LPSX starts (psc-platform 2.2.1 boot
  payload), instead of being cut mid-way.

Verified on the console: dashboard logo, splash and boot animation.

## [0.5.0] - 2026-11-14

No Project Eris at all: the release zip is ready to use on any PlayStation Classic.

### Added
- LPSX's own boot payload in the zip (`d8781dae-…/{diag,LDIAG.BIN}`, psc-platform 2.2.0
  `boot/`, signed in the release from a private input). Sony's USB hook runs it from the
  stick, and nothing is written to the console.
  - On a never-modded console it loads overlayfs and xpad as modules from RAM.
  - An empty `lpsx/disable-boot` gives the original menu back.
  - Verified on the console: exFAT and FAT32 sticks, the hand-back to Sony's menu, a stick
    set up from scratch from a release zip, and a built-in game through RetroArch 1.22.
- The zip also has `lpsx/logs/`, an empty `games/<system>/` per system, and new install
  instructions (FAT32 stick named SONY, unzip, plug in).

### Changed
- A stick with no games of its own lists the console's built-in games, even with
  `show_stock_games=0`, so a fresh install always has something to play.
- `boot.sh` waits up to 5 s (was 1 s) for the buttons daemon. On a cold first start from
  FAT32 it was late, and POWER stayed disabled for that session.

### Removed
- `boot/project_eris/bin/execute` and the Project Eris install steps.

## [0.4.0] - 2026-11-14

### Added
- NES, Super Nintendo, Mega Drive / Genesis, Game Boy / Color and Game Boy Advance cores
  (psc-platform 2.1.0: FCEUmm, Snes9x, Genesis Plus GX, Gambatte, gpSP); NES and SNES
  verified on the console.
- Cartridge launch animation: a 3D top-loading console rises and the game's own
  cartridge photo (`<rom>-cart.png`) drops into its slot, the power LED lights up.

### Changed
- Pressing Play no longer stalls: the launch work is warmed up before the animation and
  its clock never skips frames; less full-screen fill during the transition.
- Game Boy Advance runs on gpSP (ARM dynarec) instead of mGBA.

## [0.3.0] - 2026-11-14

Project Eris' emulator stack is gone: games run on LPSX's own RetroArch 1.22 and an
upstream PCSX-ReARMed, on a PSC compositor built from source.

### Added
- PSC compositor from psc-platform (Wayland 1.26 + Weston 16.0.2, atomic KMS with
  direct scanout), started from RAM; Sony's Weston 1.11 only if it does not start.
- RetroArch 1.22.2 + PCSX-ReARMed from upstream; saves, states, core options and BIOS
  copied once from the Eris install.
- Native KMS: when the PSC compositor cannot start, RetroArch 1.22 takes the display
  directly (no compositor) instead of falling back to RetroArch 1.8.8.
- 1080p output (Settings > Display: 720p / 1080p), direct scanout: 1080p dashboard
  from 24 to ~58 fps.
- First-run presentation of what changed against the stock console, with "don't show
  again".
- L1/R1 change the page of games, L2/R2 change the platform.
- PS5-style dashboard: translucent pill tabs, Outfit font, Settings as a full section,
  dark scrim over the art, MSAA 2x; design guidelines in docs/.
- Console buttons: RESET restarts the game (or reloads the dashboard); OPEN pauses the
  game and opens a dialog: continue, quit, or, in multi-disc games, pick the disc.
- Multi-disc games: the discs of a game folder (Game.ini `Discs=`, else every .cue) are
  given to RetroArch as one playlist, so discs can be swapped in game.
- Crash reporter for RetroArch (`lpsx/debug/psc-crash.so`): a crash leaves
  `logs/crash.log`.
- Release workflow: builds LPSX, takes the pinned psc-platform release
  (`platform.lock`) and publishes the USB package with this changelog.

### Known issues
- POWER does nothing during a LPSX session: Sony's suspend to RAM goes to sleep but the
  session does not come back yet. Turn the console off by unplugging it (saves and
  states are written when a game exits). Being worked on.

### Removed
- Project Eris' RetroArch 1.8.8 and its cores (archived to backup_eris/ by the installer
  tools, never deleted).
- The compositor selector (the newest working compositor is used).

### Changed
- Boot screen: plain black until the LPSX mark is designed.
- License: GPL-3.0-or-later.
