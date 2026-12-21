# QUARX — Olivetti Prodest PC1 Port

An unofficial DOS port of David Murray's fast-action puzzle game for the
Olivetti Prodest PC1, using the Yamaha V6355D's hidden **160×200, 16-color**
mode, C64 artwork, animated plasma, and PC-speaker audio.

By **Retro Erik** — [YouTube: Retro Hardware and Software](https://www.youtube.com/@RetroErik)

![Olivetti Prodest PC1](https://img.shields.io/badge/Platform-Olivetti%20Prodest%20PC1-blue)
[![Permission to publish and distribute granted](https://img.shields.io/badge/Permission-granted-brightgreen)](#permission-to-publish-and-distribute)

## Releases

**[Download QUARX v1.0 for the Olivetti PC1 (ZIP)](https://github.com/RetroErik/PC1-QUARX/releases/download/v1.0/QUARX.zip)** · [All releases](https://github.com/RetroErik/PC1-QUARX/releases)

The ZIP contains `QUARX.COM` and [README.TXT](README.TXT). The optional
Tandy build is available by compiling from source.

## Screenshots from an original Olivetti Prodest PC1

| Title screen | Level 1 gameplay |
| --- | --- |
| ![QUARX title menu with the Olivetti PC1 port credit to Retro Erik](screenshots/Quarx%20title%20real%20HW.png) | ![Three blocks falling in the center of the playfield with the next piece shown on the right](screenshots/QUARX%20gameplay%20real%20HW.png) |

For comparison, see the 86Box captures of the [title screen](screenshots/title.png) and [gameplay](screenshots/gameplay.png).

## Run

- **Olivetti PC1:** Boot DOS and run `QUARX.COM`.
- **86Box:** Use a build that includes [V6355D hidden-mode support](https://github.com/86Box/86Box/pull/8135).
  Select a Generic XT, **Yamaha V6355D** video, and **True color** output. Boot
  DOS from a virtual hard disk and run `QUARX.COM`.
- **DOSBox:** Use `QUARXT.COM` with `machine=tandy` and `pcspeaker=true`.
  Standard DOSBox does not emulate the PC1's V6355D mode.

`QUARX.COM` is confirmed working on original Olivetti Prodest PC1 hardware
and has also been tested in 86Box. It writes to video segment `B800h` in
the V6355D's hidden 160×200×16 mode.

### Why is there a Tandy build?

We built `QUARXT.COM` to simplify testing the PC1 port in DOSBox. The
Tandy 1000's 160×200, 16-color mode uses the same video memory (VRAM) layout
as the PC1's hidden mode, so both builds can use the same drawing routines.

Compiling with `-dTANDY` gives you a Tandy-compatible build of the PC1 port.
It uses **the same C64 title screen, playfield, sprites, and font** as
`QUARX.COM`, with colors mapped to the Tandy palette. Paul Shoemaker's
original Tandy 1000 port is a separate release.

## Controls

| Keys | Action |
| --- | --- |
| `←` / `→` or `J` / `L` | Move left / right |
| `↓` or `K` | Drop faster or move down in the title menu |
| `↑` or `I` | Rotate or move up in the title menu |
| `Enter` or `Z` | Rotate or select a title menu item |
| `Space` | Pause / resume |
| `M` | Toggle music (sound effects stay on) |
| `Esc` | Return to DOS |

## Build

Install [Python 3](https://www.python.org/) and [NASM](https://www.nasm.us/).
The Python tools use only the standard library. Keep the following local inputs
alongside the checkout; they are not part of this repository:

```text
QUARX/
  PC1/                              this checkout
  C64 graphics/
    play_c64_ram.bin
    play_c64_col.bin
  Original game/
    Quarx-PET-64-SW/
      64quarx-shareware.prg
    Quarx-Tandy-1000-Freeware/
      Build/
        bg_tiles320.inc
      Assets/
        Music/
          00_IG1.vt2
          01_IG2.vt2
          02_IG3.vt2
          03_IG4.vt2
          04_TITLE.vt2
```

To make the two C64 dumps, run the shareware PRG in [VICE](https://vice-emu.sourceforge.io/).
Dismiss the shareware notice, then press `Z` to start a game. While the playfield
is visible, open the [monitor](https://vice-emu.sourceforge.io/vice_12.html) and
save the following ranges. Move the resulting files into `C64 graphics`.

```text
bank ram
save "play_c64_ram.bin" 0 $c000 $ffff
bank io
save "play_c64_col.bin" 0 $d800 $dbe7
```

From the checkout root, in PowerShell:

```powershell
python tools\mkassets.py
python tools\vt2pcs.py
New-Item -ItemType Directory -Force bin | Out-Null
nasm -f bin quarx_pc1.asm -o bin\QUARX.COM -l bin\quarx.lst
nasm -f bin -dTANDY quarx_pc1.asm -o bin\QUARXT.COM -l bin\quarxt.lst
```

For local WAV previews of the single-voice music, run
`python tools\vt2pcs.py --wav`.

After building `QUARX.COM`, run `python tools\package_pc1.py` to create
`bin\QUARX.zip`. The script writes the text file with DOS line endings
and leaves `QUARXT.COM` out of the archive.

## Credits

- [David Murray (The 8-Bit Guy)](https://www.the8bitguy.com/) — original game design and programming.
- **Paul Shoemaker** — Tandy 1000 port, which supplied the game logic and animated plasma for this port.
- **Piotr Radecki** — original Commodore 64 pixel art.
- [Noelle Amelie Aman](https://speedyspcfan.bandcamp.com/album/quarx-original-soundtrack) — original music.
- **Retro Erik** — Olivetti Prodest PC1 port and PC-speaker adaptation.
- [Pepto](https://www.pepto.de/projects/colorvic/) — C64 palette reference used by the graphics converter.

Artwork, sprites, and font are from the C64 version. The PC-speaker arrangements
follow the melody channel of the Apple II Mockingboard tunes supplied with the
Tandy port.

## Permission to publish and distribute

In an email dated 6 December 2026, David Murray gave Retro Erik permission to
distribute the Olivetti Prodest PC1 port of QUARX wherever he chooses. David
also offered to host the port in the shareware downloads section of his website.

In a follow-up email, David confirmed that Retro Erik may publish the port's
source code on GitHub, including the code adapted from Paul Shoemaker's
Tandy 1000 port.

## Copyright and licensing

The respective copyright holders retain their rights to QUARX, its code,
artwork, music, and other game assets. The source is provided for study and
technical reference. David Murray's permission for Retro Erik to publish
and distribute this port does not grant others a license to reuse or
redistribute third-party material.
