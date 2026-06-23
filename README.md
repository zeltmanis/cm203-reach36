# Reach 36 — a binary-reading strategy game (CM-203 Project 2)

A two-player terminal game written entirely in **AArch64 (A64) assembly**. The
board shows numbers **in binary**, so to play well you have to *read binary* and
*add in binary* under a clock. It ties Chapter 4 (binary & data representation)
to Chapter 9 (A64 / the toolchain) in one coherent, live scenario.

## The game

```
    A    B    C    D    E    F    G    H
  ┌────┬────┬────┬────┬────┬────┬────┬────┐
0 │0011│0100│0101│0011│0100│0001│0011│0100│    Player 1 score: 7
  ├────┼────┼────┼────┼────┼────┼────┼────┤
1 │0101│0011│0100│ P1 │0010│0100│0101│0011│    Player 2 score: 5
  ├────┼────┼────┼────┼────┼────┼────┼────┤
2 │0100│0101│0011│HEX │0101│0011│0100│0101│    Display: Binary
  ├────┼────┼────┼────┼────┼────┼────┼────┤
3 │ ...                                    │    Target: 36  (100100)
  ...                                           Turn: Player 1
                                                Time limit: 30 s
```

- **8×8 board.** Each square shows a value **1–7 in binary** (`0101` = 5).
  Big values (6, 7) and fine-tuning values (1, 2) are scarce; most are 3–5.
- **Take turns** typing a square, e.g. `C5`. The value is **added to your score**,
  then that square **drains to empty** (blank).
- **First to exactly 36 wins. Going over 36 loses (bust).**
- **Blocking:** you may not land on a square orthogonally adjacent (N/E/S/W) to
  the other player. Diagonals are allowed. Use it to deny a value.
- **Jokers:** `HEX` switches the display to hexadecimal (`0x7`), `BIN` switches
  back to binary, `SHF` shuffles the board.
- **30-second limit** per move (forfeit the turn if you run out).

## Build & run (live in the terminal)

```bash
aarch64-linux-gnu-as -g -o game.o game.s    # assemble A64
aarch64-linux-gnu-ld  -o game game.o        # link
qemu-aarch64 ./game                          # run (emulated ARM on x86-64)
```

## Trace it live in GDB (Chapter 4 in the registers)

Show the CPU pulling a square's value apart bit by bit during rendering:

```bash
qemu-aarch64 -g 1234 ./game &       # start, paused for the debugger
gdb-multiarch ./game
  (gdb) set sysroot /
  (gdb) target remote :1234
  (gdb) break game.s:576            # the `and w14, w14, #1` bit-extraction line
  (gdb) continue
  (gdb) p/d $w12                    # the cell value, decimal     -> 3
  (gdb) p/t $w12                    # the SAME value, binary       -> 11
  (gdb) p/d $w13                    # which bit we're extracting    -> 3
  (gdb) x/8bx &board                # raw board bytes in memory
```

(If the line number drifts after edits: `grep -n "and     w14, w14, #1" game.s`.)

## Who presents what (3-person split)

Each part is live (assemble / run / trace), and together they cover both chapters.

### Person A — Representation: the board & binary/hex (Chapter 4)
- How the board lives in memory: 64 bytes, one value per square (a nibble).
- **Rendering a value to binary**: the `lsr` + `and #1` loop that peels off each
  bit (`render`, label `.bit`) — demonstrate it in GDB (the trace above).
- **Binary → hexadecimal**: the HEX joker; explain that one 4-bit nibble = one
  hex digit (`0111` = `0x7`). Two's-complement / place value as the why.
- Live: run the game, hit the `HEX`/`BIN` jokers, show the conversion.

### Person B — Mechanism: the game logic in A64 (Chapter 9)
- **Address arithmetic**: a square `C5` → index `row*8 + col` (scaled indexing)
  to read/write the board array (`ldrb`/`strb`).
- **Control flow**: `cmp` + conditional branches for the move dispatch, the
  **blocking** test (Manhattan distance with `cneg` for absolute value), and the
  **win/bust** check (`cmp w0, #36`).
- **Binary addition**: adding a value to the score is Chapter 4 arithmetic done
  by a real `add`.
- Live: play moves, show a blocked move, a square draining to blank, a bust.

### Person C — System: syscalls, the toolchain & calling convention (Chapter 9)
- **Talking to the OS** via `svc`: `write` (draw the board), `read` (input),
  `ppoll` (the 30s timer), `exit`. Walk one syscall’s register setup.
- **The AArch64 toolchain**: assemble with `as`, link with `ld`, run under
  **QEMU** (cross-running ARM on this x86-64 box) — do it live.
- **Calling convention**: subroutines use `bl`/`ret`; non-leaf routines save the
  return address with a `stp x29, x30, …` prologue / `ldp …` epilogue (see
  `render`). Show `x30` and the stack frame in GDB.

## Chapter mapping (for Q&A)

- **Chapter 4 — representation:** values stored/read as 4-bit nibbles; `lsr`+`and`
  to extract bits; binary ↔ hexadecimal (nibble = hex digit); binary addition for
  scoring; the target `36 = 0x24 = 100100`.
- **Chapter 9 — A64 mechanism:** `ldrb`/`strb` load/store; scaled addressing
  `row*8+col`; `cmp` + `b.eq/b.lt/b.gt` control flow and loops; `cneg` for abs;
  `bl`/`ret`/`x30` and `stp`/`ldp` calling convention; `svc` syscalls
  (`read`/`write`/`ppoll`/`exit`); assemble + link + run under QEMU.

## Verification

- Predict by hand, confirm on screen: `0101` = 5, `0111` = 7; reach 36 exactly to
  win, 37 busts. The win/bust banners and the GDB trace (value 3 = binary `11`)
  confirm the bits mean what Chapter 4 says.
- Deterministic board (fixed layout) → the same game is reproducible for graders.
