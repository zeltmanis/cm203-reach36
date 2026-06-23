# Reach 36 — Presentation Guide (3 students, 8 minutes)

**Game:** an 8×8 board game written entirely in AArch64 assembly, where the
squares show numbers **in binary** — you have to read binary to play.
**Order on screen / who speaks:** Student 1 → Student 2 → Student 3.
**Setup before you start:** open a terminal in the project folder on the VM:
```bash
cd ~/cm203-proj2
```

Keep it live: assemble, run, and trace on the day — no slides.

---

## STUDENT 1 — The game: rules & purpose (~2.5 min)

**Goal of your part:** make the audience understand *what the game is* and *why it
teaches Chapter 4*.

**Say this:**
- "This is *Reach 36* — a two-player game we wrote in ARM64 assembly. The twist:
  every square shows its value **in binary**, so you literally have to read binary
  to play."
- **Rules:**
  - Board is 8×8. Each square hides a value **1–7**, shown in binary (`0101` = 5).
  - On your turn you type a square like `C5`. Its value is **added to your score**,
    then the square **empties**.
  - **First to exactly 36 wins. Go over 36 and you lose (bust).**
  - **Blocking:** you can't land right next to the other player (up/down/left/right)
    — so you can block the value they need.
  - **Jokers:** `HEX` flips the whole board to hexadecimal, `BIN` flips it back,
    `SHF` shuffles the board.
  - **30 seconds per move** — under time pressure people misread the binary.
- **Purpose:** "The point is practising Chapter 4 for real — reading binary,
  converting to hex, and adding in binary, fast and under pressure. The game makes
  that a skill you *use*, not just a table you memorise."

**Do live:** run `qemu-aarch64 ./game`, make one or two moves, point at the score
going up and a square emptying. Hand over to Student 2.

---

## STUDENT 2 — Bits, binary & hex (Chapter 4) (~2.5 min)

**Goal:** explain how to read the binary and how binary ↔ hex works — the actual
representation concepts.

**Say this:**
- **Place value:** "Each square is 4 bits. The columns are worth 8-4-2-1, so
  `0101` = 4 + 1 = **5**, and `0111` = 4 + 2 + 1 = **7**. Four bits can hold
  0 to 15 — that's 2⁴ = 16 values."
- **Binary → hexadecimal:** "One hex digit is exactly 4 bits, because 16 = 2⁴. So a
  whole square maps to a single hex digit: `0111` = `0x7`, `1010` = `0xA`. The bits
  don't change — only how we *write* them."
- **The target:** "36 is `100100` in binary and `0x24` in hex — same number, three
  spellings."

**Do live:** in the game, land on the **HEX joker** (`d2`) — the whole board flips
from binary to `0x` hex, and the panel says `Display: Hexadecimal`. Point at one
square before/after: `0101` → `0x5`. Then hit a `BIN` joker to flip back.

**If the teacher asks "prove the bits are really there":** Student 3 can show it in
the debugger (next part) — `p/t` prints a value in binary straight from a register.

---

## STUDENT 3 — The assembler: how it works (Chapter 9) (~3 min)

**Goal:** show it's real A64 and explain a few key instructions with snippets.

**Do live first — the toolchain:**
```bash
aarch64-linux-gnu-as -g -o game.o game.s   # assemble A64 -> object
aarch64-linux-gnu-ld  -o game game.o       # link -> ARM executable
qemu-aarch64 ./game                         # run ARM code on this x86 PC via QEMU
```
"Our laptop is x86-64, so we use **QEMU** to run the ARM binary."

**Snippet 1 — turning a value into binary (this *is* Chapter 4 in instructions):**
```asm
    mov   w13, #3          ; start at the top bit
.bit:
    lsr   w14, w12, w13    ; shift the value right by the bit position
    and   w14, w14, #1     ; mask: keep only the lowest bit (0 or 1)
    add   w14, w14, #48    ; '0' is ASCII 48 -> make it a character
    strb  w14, [x10], #1   ; store the digit, advance the pointer
    subs  w13, w13, #1
    b.ge  .bit             ; loop for bits 3,2,1,0
```
"`lsr` slides the bit we want down to position 0; `and #1` throws away the rest."

**Snippet 2 — finding a square in memory (load/store + scaled addressing):**
```asm
    mov   w0, #8
    mul   w11, w21, w0           ; index = row * 8
    add   w11, w11, w22          ;       + col
    ldrb  w14, [x13, w11, uxtw]  ; load board[index] into a register
```
"A 2-D grid is stored as a flat array — `row*8 + col` is the address. A64 is RISC:
you can only touch memory with load/store."

**Snippet 3 — win / bust (control flow = compare + branch):**
```asm
    cmp   w0, #36     ; compare score to the target
    b.gt  .bust       ; over 36 -> lose
    b.eq  .win        ; exactly 36 -> win
```
"`cmp` is a subtract that just keeps the flags; the branch reads them."

**Snippet 4 — asking the OS to print (syscall):**
```asm
    mov   x0, #1      ; fd 1 = stdout
    mov   x1, buf     ; address
    mov   x2, len     ; length
    mov   x8, #64     ; syscall number for write
    svc   #0          ; trap into the kernel
```

**Snippet 5 — calling convention (if asked about `x30` / the stack):**
```asm
render:
    stp   x29, x30, [sp, #-16]!  ; prologue: save return address (x30)
    ...
    ldp   x29, x30, [sp], #16    ; epilogue: restore it
    ret                          ; jump back to x30
```
"`bl` puts the return address in `x30`; if a function calls another, it must save
`x30` on the stack first — that's the stack frame."

**Optional live trace (impressive):**
```bash
qemu-aarch64 -g 1234 ./game &
gdb-multiarch ./game
  (gdb) set sysroot /
  (gdb) target remote :1234
  (gdb) break game.s:576        ; the bit-extraction line
  (gdb) continue
  (gdb) p/d $w12                ; the value, decimal   -> e.g. 3
  (gdb) p/t $w12                ; the SAME value, binary -> 11
```
"There's the value sitting in a register, and `p/t` shows its actual bits."

---

## Quick "why" answers (any of us)
- *Why does `lsr`+`and #1` give one bit?* shift moves it to position 0, mask drops the rest.
- *Why is one hex digit 4 bits?* 16 = 2⁴.
- *Why load/store, not work on memory directly?* A64 is RISC — ALU ops only use registers.
- *What's in `x30`?* the return address `bl` saved; `ret` uses it.
- *Why QEMU?* to run ARM (AArch64) code on our x86-64 laptop.
- *Is the board random?* No — fixed layout, so the demo is reproducible.
