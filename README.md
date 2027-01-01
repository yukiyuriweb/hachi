# Hachi

A small native macOS app for playing NES / Famicom games from ROM images. It
wraps the [FCEUmm](https://github.com/libretro/libretro-fceumm) emulator core
(its libretro port) in a SwiftUI front end, matching the design of Juroku, so
no RetroArch or other libraries are needed.

- Keep your games in the sidebar. Double-click one to start it.
- Adding ROM files, dropping files or folders onto the sidebar, using
  "Import Folder…", or double-clicking a ROM image in the Finder recursively
  scans folders and copies supported ROMs into
  `~/Library/Application Support/Hachi/ROMs/<SHA-256>.<ext>` (skipping
  duplicates by content hash).
- In-game (battery-backed) saves are kept automatically in
  `~/Library/Application Support/Hachi/Saves/<SHA-256>.srm`, matching the
  copied ROM's filename.
- Save states: ⌘S (or the toolbar) saves the game as it is now, with a
  screenshot; the Restore menu lists a game's states, newest first, and ⌘⇧S
  goes back to the latest one.
- The picture can be shown at 4:3, as on a TV, or with square pixels (16:15).
- ROM images: NES, FDS, UNF and UNIF. Use dumps of cartridges you own.

Requires macOS 27 or later.

## Controls

Game controllers connected to the Mac play controllers 1 and 2. On Nintendo
controllers (the Switch Pro Controller and a pair of Joy-Con) each face button
plays the NES button with its letter; on others, the one in its place (B at the
bottom, A on the right). ZL and ZR (the left and right triggers) slow the game
down and speed it up, from 0.25× to 4×. The keyboard also plays controller 1:

| Controller | Keyboard |
| --- | --- |
| D-pad | Arrow keys |
| A / B | X / Z |
| START | Return |
| SELECT | Space or right Shift |

Shortcuts with ⌘ go to the app, not the game. ⌘] and ⌘[ also change the
speed, and ⌘0 goes back to normal speed.

## Building

```sh
./build.sh            # builds build/Hachi.app
./build.sh --install  # also copies it to ~/Applications
uv run scripts/make-test-rom.py test.nes  # a tiny ROM for checking a build
```

## Licenses

Hachi's own code (`Sources/Hachi`, `Sources/CFCEUmm/include`, `scripts`) is
under the MIT License.

`Sources/CFCEUmm/fceumm` is a subset of libretro-fceumm (revision 2423a0b) and
keeps its own license, `Sources/CFCEUmm/fceumm/Copying` (GNU GPL v2). The
FCEUmm sources are unmodified.

NES and Famicom are trademarks of Nintendo. This project is not affiliated with
Nintendo.
