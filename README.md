# QUARX — Olivetti Prodest PC1 Port

An unofficial DOS port of David Murray's fast-action puzzle game for the
Olivetti Prodest PC1, using the Yamaha V6355D's hidden **160×200, 16-color**
mode, C64 artwork, animated plasma, and PC-speaker audio.

By **Retro Erik** — [YouTube: Retro Hardware and Software](https://www.youtube.com/@RetroErik)

![Olivetti Prodest PC1](https://img.shields.io/badge/Platform-Olivetti%20Prodest%20PC1-blue)
![Release status](https://img.shields.io/badge/Release-permission%20pending-orange)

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

Retro Erik confirmed that `QUARX.COM` works on an original Olivetti Prodest PC1.
The PC1 build writes to video segment `B800h` in hidden 160×200×16 mode.
The PC1 build has also been tested in 86Box.

## Controls

| Keys | Action |
| --- | --- |
| `←` / `→` or `J` / `L` | Move left / right |
| `↓` or `K` | Drop faster; move down in the title menu |
| `↑` or `I` | Rotate; move up in the title menu |
| `Enter` or `Z` | Rotate; select a title menu item |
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

## Credits and release status

- [David Murray (The 8-Bit Guy)](https://www.the8bitguy.com/) — original QUARX.
- **Paul Shoemaker** — Tandy 1000 port, the basis for this port's game logic.
- **Retro Erik** — Olivetti PC1 port.

Artwork, sprites, and font are from the C64 version. The PC-speaker arrangements
follow the melody channel of the Apple II Mockingboard tunes supplied with the
Tandy port.

This is a release candidate for local review. Shareware and freeware are not
open-source licenses. Do not publish the port source, screenshots, converted
assets, or binaries until redistribution permission has been confirmed with
the relevant rights holders.
