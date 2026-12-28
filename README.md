OpenEmu ARM
===========

OpenEmu ARM is an unofficial fork of [OpenEmu](https://github.com/OpenEmu/OpenEmu)
for Apple silicon Macs. It is not made or endorsed by the OpenEmu team. The app
is built for arm64 only, bundles one core per system, and adds PlayStation 2,
Wii, PSP, the original Xbox and CHD disc images. It keeps OpenEmu's library and settings folders,
so it opens an existing OpenEmu library.

Bundled cores:

| System | Core | License |
|---|---|---|
| Atari 2600 | [Stella](https://github.com/stella-emu/stella) | GPL-2.0 |
| Nintendo (NES) / Famicom | [Mesen](https://github.com/libretro/Mesen) | GPL-3.0 |
| Super Nintendo (SNES) | [Snes9x](https://github.com/snes9xgit/snes9x) | Snes9x license (non-commercial) |
| Game Boy / Game Boy Color | [Gambatte](https://gitlab.com/jgemu/gambatte) | GPL-2.0 |
| Game Boy Advance | [mGBA](https://github.com/mgba-emu/mgba) | MPL-2.0 |
| Genesis / Mega Drive, Sega CD, Master System, Game Gear, SG-1000 | [Genesis Plus GX](https://github.com/ekeeke/Genesis-Plus-GX) | Genesis Plus GX license (non-commercial) |
| Sega 32X | [PicoDrive](https://github.com/libretro/picodrive) | PicoDrive license (non-commercial) |
| Sega Saturn | [Beetle Saturn](https://github.com/libretro/beetle-saturn-libretro) (Mednafen) | GPL-2.0 |
| Virtual Boy | [Beetle VB](https://github.com/libretro/beetle-vb-libretro) (Mednafen) | GPL-2.0 |
| Sony PSP | [PPSSPP](https://github.com/hrydgard/ppsspp) | GPL-2.0 or later |
| Sony PlayStation | [PCSX-ReARMed](https://github.com/libretro/pcsx_rearmed) | GPL-2.0 |
| Sony PlayStation 2 | [ARMSX2](https://github.com/ARMSX2/ARMSX2) | GPL-3.0 |
| Nintendo 64 | [Mupen64Plus-Next](https://github.com/libretro/mupen64plus-libretro-nx) | GPL-2.0 |
| GameCube and Wii | [Dolphin](https://github.com/libretro/dolphin) | GPL-2.0 or later |
| Dreamcast | [Flycast](https://github.com/flyinghead/flycast) | GPL-2.0 |
| Nintendo DS | [melonDS DS](https://github.com/JesseTG/melonds-ds) | GPL-3.0 |
| Microsoft Xbox | [xemu](https://github.com/WizzardSK/xemu-libretro) (xemu-libretro) | GPL-2.0 |

No BIOS or game files are included. PlayStation 2, Saturn and Xbox need a BIOS
dumped from your own console: drag it onto the app window to add it.

License
-------

OpenEmu's own code is under the BSD-style license in [LICENSE](LICENSE). Each
core keeps its own license (above). Snes9x, Genesis Plus GX and PicoDrive may
not be sold or used commercially, so OpenEmu ARM is free and non-commercial. The full
source for every release, including the pinned core revisions and the patches
in `Scripts/`, is in this repository.

Archive import uses prebuilt XADMaster and UniversalDetector frameworks (LGPL-2.1).
Their source is pinned in `Vendor/`, which is not part of the build.

Building for Apple silicon
--------------------------

The native build targets macOS 27 or later. Use full Xcode with the macOS SDK
and Metal toolchain. From a fresh checkout, run

```sh
git -c url."https://github.com/".insteadOf="git@github.com:" submodule update --init --recursive
Scripts/build-arm64.sh
```

Open `DerivedData/Build/Products/Release/OpenEmu.app`. This locally signed
build is arm64 only and contains exactly the cores above and their systems;
the script removes every other system plug-in the scheme builds.

PPSSPP, Mesen, Mupen64Plus-Next, Dolphin, Flycast, melonDS DS, PicoDrive, Beetle Saturn and Beetle VB
are libretro cores.
`Scripts/build-libretro.sh` downloads each one's pinned source into
DerivedData, builds it, and wraps it in an OpenEmu plug-in with a shared
libretro host (`Libretro/LibretroCore.m`) and a small per-core adapter
(`Libretro/<Core>/Core.m`) that maps OpenEmu's controls. The OpenGL cores
(PPSSPP, Mupen64Plus-Next, Dolphin, Flycast) draw into OpenEmu's OpenGL 4.1 context;
melonDS DS uses its software renderer. PPSSPP, Dolphin, Flycast and melonDS DS use
their arm64 JITs, which need the helper's `allow-jit` entitlement.
Mupen64Plus-Next has no arm64 recompiler on macOS and runs its cached
interpreter. PicoDrive (whose recompilers upstream turns off on macOS), Beetle
Saturn and Beetle VB interpret too. The Wii system plug-in, from OpenEmu's
Dolphin branch, is built by `Scripts/build-wii.sh`.

PlayStation 2 runs on [ARMSX2](https://github.com/ARMSX2/ARMSX2), a PCSX2
fork with ARM64 recompilers. `Scripts/build-armsx2.sh` downloads the pinned
source and its dependencies into DerivedData, applies `Scripts/armsx2.patch`
and builds its libretro core. The patch lets the GS render with Metal into
the texture OpenEmu displays. The first build takes a while. Put a PS2 BIOS
dump in OpenEmu's BIOS folder; the core boots the first valid image there.
Its recompilers also need `allow-jit`.

The original Xbox runs on [xemu-libretro](https://github.com/WizzardSK/xemu-libretro),
xemu with a libretro frontend. `Scripts/build-xemu.sh` downloads the pinned
source, the MacPorts libraries xemu's own macOS build uses (glib, libepoxy,
libslirp and a few more; fetched and signature-checked by xemu's
`scripts/download-macos-libs.py`) and the Khronos Vulkan headers into
DerivedData, builds the core, and bundles those libraries in the plug-in.
QEMU's TCG translates the Xbox's x86 code with its arm64 backend, under
`allow-jit`, and the NV2A GPU is drawn with OpenGL into OpenEmu's context
(macOS has no Vulkan with the geometry shaders xemu's Vulkan renderer needs).
Games render at twice the Xbox's resolution (`Libretro/Xemu/Core.m`), and
`Scripts/xemu.patch` keeps ordinary triangles off geometry shaders, which
Apple's OpenGL runs slowly.
The audio DSP runs in its interpreter because
its JIT is incompatible with the hardened macOS runtime. Both Xbox plug-ins
require macOS 14 and are skipped on older versions. `Scripts/build-xbox.sh` builds the
Xbox system plug-in. Xbox games import as XISO (`.iso`, `.xiso`, as made by extract-xiso),
full disc images or CHD. The root directory must contain a default.xbe with
an XBE header. Xbox 360 discs are unsupported. xemu needs the MCPX boot ROM `mcpx_1.0.bin` and the
flash BIOS `Complex_4627.bin` in OpenEmu's BIOS folder. Importing a supported
Complex 4627 v1.03 image also installs it under that name. On startup, xemu writes a ready-made
hard disk image (with game saves) and its EEPROM to the core's own
Application Support folder the first time it runs.

Saturn games need `sega_101.bin` (Japanese discs) and `mpr-17933.bin` (American and European discs)
in OpenEmu's BIOS folder. Import CUE, CCD or CHD images, or an M3U playlist for multiple discs. The
disc's product number selects the controllers (`Libretro/BeetleSaturn/Games.h`): the 3D Control Pad,
one or two 6Player Adaptors, or the light gun, which the mouse aims. Other games get two standard
pads. 32X games import as `.32x` or `.bin`; Sega CD 32X discs are unsupported. Virtual Boy games
(`.vb`) show the left eye's picture in red.

PSP games use the bundled PPSSPP core by default. Import ISO or CSO files.
The core includes its runtime fonts, flash0 assets and compatibility database.
The joystick artwork in `OpenEmu/Arcade.icon` uses the macOS Icon Composer mask.

Controllers are read through HID, which works with every controller and all saved bindings. For the
controllers that macOS also supports itself (Xbox, DualShock 4, DualSense, Switch Pro and others),
the app adds their battery and vibration from Apple's Game Controller framework. The two don't say
which device is which, so identical controllers get theirs once a button is pressed on each. Only the
app uses Game Controller; the game's process never does. Settings > Controls has the strength of the
vibration for each player. Flycast, Dolphin, melonDS DS, xemu, ARMSX2 and PCSX-ReARMed can vibrate.
The Nintendo 64 can't, because the Controller Pak with the saves takes the place of the Rumble Pak.
Controllers without a motor macOS can reach, and the battery of controllers that only HID knows, are
left out, and so is motion input.

The hidden Debug settings can read controllers through Game Controller instead, or leave it out
altogether, from the next launch. The same as a command:
`defaults write org.openemu.OpenEmu OEControllerInput GameController` (or `HIDOnly`; delete the key for
the default). The console then shows how many controllers each of the two sees, without names.

Import CHD files directly for PlayStation, PlayStation 2, Dreamcast, Saturn and Xbox. The
system plug-ins use the pinned PCSX-ReARMed libchdr reader to inspect the disc
metadata and ISO boot record. If a CD cannot be identified, select its system
when prompted. The emulator reads the original CHD without an extraction step.
Installing `chdman` enables extra generated-disc tests. The app does not need
it at runtime.

The first build downloads pinned [PCSX-ReARMed source](https://github.com/libretro/pcsx_rearmed/tree/e18c57469424764a191275868fa292da5899cb42)
into DerivedData. The adapter uses the macOS interpreter and NEON renderer.
It checks OpenEmu’s BIOS directory and can use built-in BIOS emulation.
Import the CUE sheet alongside its data tracks. Use an M3U playlist for
multiple discs. Two shared memory cards are stored in the core’s Battery
Saves folder.

Run `Scripts/test-arm64.sh` after building to load every bundled core and
check the 22 system mappings. Generated programs exercise save-state round
trips for PSP, PSX, NES, DS, N64, GameCube, Dreamcast, 32X, Saturn, Virtual Boy and Xbox (with
placeholder firmware, which only starts the machine). The PSP, PSX, NES, DS, 32X,
Saturn (with a generated stand-in BIOS) and Virtual Boy programs must also show a picture. With `chdman`, the Dreamcast CHD must
draw too. Set `PS2_BIOS_DIR` to test both PS2 CD and DVD CHDs. Set `PS2_BIOS_DIR` and `PS2_GAME` to
boot a PS2 game and check its picture and save states. Downloaded or imported cores must contain arm64 code.
Intel-only cores in Application Support are skipped and left on disk. A bundled core always wins over a
copy with the same name there, such as the PPSSPP an official OpenEmu release downloaded, and bundled
cores are updated only with the app.

For an Xbox boot test, set `XBOX_BIOS_DIR` to a directory containing the boot
ROM and flash BIOS (subdirectories are searched) and `XBOX_GAME` to a game
image. The test validates both hashes, uses a fresh temporary HDD and EEPROM,
runs 40 seconds of frames and checks for video and a save-state round trip.
Set `XBOX_SNAPSHOT` to a PNG output path to inspect the final frame. A lit
frame alone cannot distinguish a firmware screen from a running game.

The script applies tracked patches from `Scripts/` inside the pinned
submodules. They replace the retired ZIPFoundation development branch,
check core architectures before registration, show a core's own reason when
a game fails to load, fix frame pacing for cores that draw with Metal, load
bundled plug-ins before the ones in Application Support, and read the keyboard
without the Input Monitoring permission. Git will show local changes in those
submodules after building. Rerunning the script is safe.

Releases
--------

Versions are `yyyymmdd.x.y`, set in `OpenEmu/OpenEmu-Info.plist`. Automatic
update checks are off.

With the release team signed in to Xcode, run `Scripts/release-arm64.sh`.
It builds and tests the app, submits it to Apple for Developer ID signing
and notarization, and checks the stapled ticket and Gatekeeper acceptance.
Use `SKIP_BUILD=1` only to package an already tested build. Each run keeps
its archive and logs in `build/release/<timestamp>/` and writes
`dist/OpenEmu-ARM-<version>.dmg`.
