# Kitsune's Binary Bead Designer 2026 — Commodore 64 6502 Assembly Edition

**A native, high-speed 6502 machine-language edition of *Kitsune's Binary Bead Designer 2026* featuring a custom 8×8 tall-bead loom character set, silky-smooth 60 FPS scrolling, 240-row pattern capacity, and 100% compatibility with completely stock original Commodore 64 hardware.**

> **PDF Manual:** A printable, formatted edition of this manual with all VICE 3.10 emulator screenshots embedded is included right next to this file as [`BeadCode_C64_6502_Assembly_Manual.pdf`](BeadCode_C64_6502_Assembly_Manual.pdf).

![Commodore 64 6502 Assembly Edition - Main Menu in VICE 3.10](screenshots/01-main-menu.png)

---

## Included Files

| File | Description |
|---|---|
| `beadcode_asm.s` | Complete, commented pure legal-6502 Assembly source (`ca65` syntax, zero illegal opcodes) |
| `c64_prg.cfg` | `ld65` linker configuration defining the stock C64 memory map (`$0801`–`$67FF`) |
| `beadcode_asm_binary.txt` | **Raw binary compilation in text form**: 2-byte `$0801` header, address-annotated hex/ASCII dump with per-row checksums, continuous raw hex bytes, CRC-32, SUM16, and SHA-256 |
| `beadcode_asm.prg` | Compiled Commodore 64 executable with BASIC auto-start stub (`10 SYS 2064`, 17,061 bytes, load `$0801`–`$4AA3`) |
| `beadcode_asm.d64` | Standard 174,848-byte 35-track 1541 floppy disk image containing `BEADCODE` (`PRG`) and `HELLO.KBBD` (`SEQ` sample project) |
| `screenshots/` | Real Commodore 64 screenshots captured in **GTK3VICE 3.10 (`x64sc`)** |
| `README.md` | This Markdown User & Technical Reference Manual |
| `BeadCode_C64_6502_Assembly_Manual.pdf` | Publication-formatted PDF User & Technical Manual |

---

## Hardware & Compatibility Requirements

- **Computer:** Completely stock original Commodore 64 (PAL or NTSC, breadbin or C64C, MOS 6510 or 8500 CPU, 64 KB RAM, stock VIC-II 6567/6569, stock KERNAL ROM).
- **CPU Instructions:** 100% legal standard 6502 instructions only — zero undocumented/illegal opcodes.
- **Storage (optional):** Commodore 1541 / 1541-II / 1571 / 1581, SD2IEC, Pi1541, or Ultimate 1541-II+ on IEC Device `8` (configurable `8–11`).
- **Printer (optional):** Commodore MPS-801, MPS-803, 1525, or compatible IEC/ASCII printer on Device `4` (Secondary Address `7` Upper/Lower or `0` Uppercase).
- **Expansions Required:** **None.**

---

## Quick Start

### Option A: Load from `.d64` Floppy Image or `.prg`

1. Mount **`beadcode_asm.d64`** on Drive `8` (real 1541, SD2IEC, Pi1541, Ultimate, or VICE `x64sc`).
2. At `READY.`, type:
   ```basic
   LOAD "BEADCODE",8
   RUN
   ```
   *(Because the executable includes a standard BASIC stub `10 SYS 2064` at `$0801`, both `LOAD "BEADCODE",8` + `RUN` and `LOAD "BEADCODE",8,1` + `RUN` work identically!)*

### Option B: Reconstruct from Raw Binary Text (`beadcode_asm_binary.txt`)

`beadcode_asm_binary.txt` contains the complete compiled machine code in plain text in two formats:
- **Section 2:** Address-annotated 16-byte hex + ASCII rows with per-line additive checksums (ready to inspect or enter in a C64 machine language monitor such as Supermon64).
- **Section 3:** Continuous raw uppercase hex bytes (including the leading `01 08` PRG load header). Converting the hex pairs to binary recreates `beadcode_asm.prg` byte-for-byte (verified via CRC-32 and SHA-256 in the file header).

---

## Custom Tall-Bead Loom Character Set (Stock VIC-II)

At startup, `init_custom_charset` briefly maps the stock C64 Lowercase/Uppercase Character ROM (`$D800–$DFFF`) via CPU I/O port `$01` (with interrupts disabled via `SEI`/`CLI`), copies all 2,048 bytes into RAM at **`$3000–$37FF`**, and installs **8 custom 8×8 loom glyphs** into unused screen codes `$78–$7F`, then activates VIC-II register **`$D018 = $1C`** (Screen `$0400`, Charset `$3000`):

| Screen Code | Symbol | Visual Design | Purpose |
|---|---|---|---|
| `$78` | `CH_BLK_BEAD` | 6×8 rounded solid cylinder (taller than wide) | **Black Bead** (Color `0`, Black) |
| `$79` | `CH_WHT_BEAD` | 6×8 rounded cylinder with subtle center weft sheen | **White Bead** (Color `1`, White — distinct even on monochrome CRTs!) |
| `$7A` | `CH_WARP` | Seamless centered 1-pixel vertical thread | **9 Vertical Warp Threads** spanning top-to-bottom |
| `$7B` | `CH_HRULE` | Crisp full-width horizontal line | Screen panel dividers |
| `$7C` | `CH_ARROW` | Filled right-pointing arrow (`►`) | Active Weaving Tracker row pointer |
| `$7D` | `CH_SHUTTLE` | Glowing diamond bead shuttle (`♦`) | **Moving Status Indicator** on row 24 |
| `$7E` | `CH_CARET` | Upward pointer (`▲`) | Active bit slot cursor in the Bead Decoder tray |
| `$7F` | `CH_EMPTY` | Hollow rounded bead outline | Unfilled slot in the 8-bead Decoder tray |

---

## Moving Status Indicator (Row 24)

Whenever the CPU or IEC bus performs silent work — copying the 2 KB character ROM, loading the sample pattern, computing bead counts and ratios, toggling polarity, re-decoding rows, redrawing the pattern viewport, saving/loading `KBBD-TXT-1` files on 1541 disk, listing directories, or printing to Device 4 — row 24 animates a **glowing yellow custom bead shuttle (`$7D`)** bouncing left and right along an 8-warp track alongside a 4-phase rotating spinner:

```text
SAVING KBBD-TXT-1 SEQ...    [--♦-----] /
```

- Fast RAM operations call `tick_busy_vis` (~2 ms visual pace per step so the motion is always clearly visible to the user without feeling sluggish).
- IEC Disk and Printer operations call `tick_busy_fast` (zero added delay, animating live at native 1541 / printer transfer speed).
- When idle, the indicator settles cleanly to `[READY    ]`.

---

## Complete Screen-by-Screen Guide

### Main Menu (`1`–`8`, `Q`)

- **`[1]` Enter / Edit Message & Title:** Type or append up to **240 characters** using a safe mixed-case `GETIN` editor (`SHIFT` for uppercase `A–Z`, unshifted for lowercase `a–z` in ASCII mode), edit the 24-character project title, reload the `Hello C64` demo sample, or clear.
- **`[2]` View Pattern & Weaving Tracker:** Displays 13 rows at once with custom tall rounded Black/White beads separated by 9 crisp vertical warp threads, 8-bit binary (`128..1`), 2-digit hex, ASCII character label, bright `►` tracker arrow, and the live **Left-to-Right Pickup Callout** (`PICKUP L>R: W-B-W-W-B-W-W-W`).
  - Controls: `CRSR UP/DN` or `W`/`S` (move active row), `F1`/`F3` or `<`/`>` (page up/down), `I` (live polarity invert), `E` (edit), `M`/`RUN/STOP` (menu).

![6502 Assembly Pattern Viewer and Weaving Tracker in VICE 3.10](screenshots/02-pattern-viewer.png)

- **`[3]` Decode Beads (`B` & `SPACEBAR`):** Interactive 8-slot tray with hollow bead outlines (`$7F`), live custom beads, and upward cursor (`▲`).
  - Controls: `B` (Black bead), `SPACE` (White bead), `DEL` (undo last bead — seamlessly steps back into the previous completed row!), `I` (invert & re-decode all rows), `C` (clear), `U` (copy decoded message to Designer), `M`/`RUN/STOP` (menu).

![6502 Assembly Decode Beads Screen in VICE 3.10](screenshots/03-decode-beads.png)

- **`[4]` Bead Counts & Loom Sizing:** Exact 16-bit arithmetic for total rows, total beads, Black/White bead counts + `+10%` spares, 11/0 Miyuki Delica (~1.3 mm/row) and 11/0 Seed (~1.5 mm/row) finished lengths in millimeters and tenths of an inch, loom width (`14 MM / 0.55 IN`), and a 32-bead visual Black/White ratio bar.

![6502 Assembly Bead Counts and Loom Sizing in VICE 3.10](screenshots/04-bead-stats.png)

- **`[5]` Built-In Bead Loom Weaving Guide (3 Pages):**
  - Page 1: 9-warp-thread setup with a live custom tall-bead loom diagram (`'K'`).
  - Page 2: Step-by-step Pass 1 (UNDER all 9 warps) and Pass 2 (OVER all 9 warps).
  - Page 3: Finishing knots, bit order (`128` left → `1` right), and `KBBD-TXT-1` PC compatibility.
  - Controls: `N` / `SPACE` / `F3` (Next), `P` / `F1` (Prev), `M` (Menu).

![6502 Assembly Built-In Bead Loom Weaving Guide in VICE 3.10](screenshots/05-weaving-guide.png)

- **`[6]` Disk Save / Load (`KBBD-TXT-1` SEQ):**
  - `S`: Saves pure 7-bit ASCII `KBBD-TXT-1` (`@0:<NAME>,S,W`) — verified directly with the Windows/Linux/macOS `KitsunesBinaryBeadDesigner2026.exe` desktop app!
  - `L`: Loads `KBBD-TXT-1` SEQ projects (try `HELLO.KBBD` included on `beadcode_asm.d64`) or plain ASCII text files, handling `CR`, `LF`, and `CRLF` seamlessly.
  - `D`: Displays 1541 Disk Directory (`$`) with paging.
  - `E`: Reads and displays the 1541 Error Channel (channel 15).
- **`[7]` Print Pattern (IEC Device 4):** Prints the 40-column formatted chart & weaving summary to Device `4` (`S` toggles Secondary Address `7` Upper/Lower vs `0` Uppercase), with `READST` device-not-present protection.
- **`[8]` Options:** Toggle Polarity, ASCII/PETSCII mode, Disk Device (`8–11`), Printer SA (`7`/`0`), or reload demo sample.
- **`[Q]` Quit to BASIC:** Restores `$D018 = $15` (default uppercase ROM charset), Light Blue border (`14`), Blue background (`6`), clears the screen, and executes a clean `RTS` back to `READY.`

---

## Memory Map & Technical Details

| Address Range | Size | Segment / Purpose |
|---|---|---|
| `$00FB`–`$00FE` | 4 B | **Zero Page** (`ZP0`, `ZP1`) — ONLY official user-reserved C64 ZP bytes used (100% KERNAL disk/printer/IRQ safe!) |
| `$0400`–`$07E7` | 1,000 B | Standard VIC-II 40×25 Screen RAM |
| `$0801`–`$080F` | 15 B | `STARTUP` — BASIC V2 auto-start stub (`10 SYS 2064`) |
| `$0810`–`$2FFF` | ~8.9 KB | `CODE` — Pure legal 6502 machine code (all 8 screens, math, I/O, custom charset loader) |
| `$3000`–`$37FF` | 2,048 B | `CHAR_RAM` — Runtime copy of Lowercase/Uppercase ROM font + 8 custom loom glyphs (`$33C0–$33FF`) |
| `$3800`–`$4AA3` | ~4.8 KB | `RODATA` — Read-only ASCII strings, screen row tables, bit masks, custom glyph bitmaps |
| `$6000`–`$62B3` | 691 B | `BSS` — Runtime buffers (`MSG_BUF` 240B, `DEC_BUF` 240B, `TITLE_BUF`, `FNAME_BUF`, `LINE_BUF`, 16-bit stats) |
| `$D800`–`$DBE7` | 1,000 B | Standard VIC-II Color RAM |

### Rebuilding from Source

Using the `cc65` toolchain (`ca65` and `ld65`):

```bat
ca65 --cpu 6502 -o beadcode_asm.o beadcode_asm.s
ld65 -C c64_prg.cfg -o beadcode_asm.prg beadcode_asm.o
```

Or run the bundled Python build & verification suite from `BeadCodeCommodore64/`:

```bat
python tools/build_c64.py asm
python tools/verify_c64.py
```
