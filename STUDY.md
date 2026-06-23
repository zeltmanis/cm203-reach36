# What we learned — and how to explain it

Each concept below: what it is (the *why*), where it lives in `game.s`, and a
short answer for when the teacher asks. Grouped by presenter.

---

## PERSON A — Representation (Chapter 4)

### 1. Binary place value (reading a nibble)
Each square is a 4-bit value. Bits are worth 8-4-2-1 from left to right, so
`0101` = 4+1 = **5**. Four bits hold 0–15 (that's 2⁴ = 16 possible values).
- **Why:** every position is the next power of two; you add the ones that are set.

### 2. Pulling a bit out: shift + mask
To print a value in binary we look at one bit at a time with a **shift** and a
**mask**:
```
lsr w14, w12, w13      // shift the value right by the bit position
and w14, w14, #1       // keep only the lowest bit (mask with ...0001)
```
- **Why:** `lsr` slides bit *k* down into the lowest position; `and #1` throws
  away everything above it, leaving just that bit (0 or 1).
- **Show it:** GDB at this line, `p/d $w12` = 3, `p/t $w12` = `11`.

### 3. Binary ↔ hexadecimal (the HEX joker)
One hex digit is exactly **4 bits**, because 16 = 2⁴. So a whole nibble maps to a
single hex digit: `0111` = `0x7`, `1010` = `0xA`.
- **Why:** grouping bits in fours is just changing the base you read them in — the
  bits never change, only how we *write* them. That's the whole point of the game.

### 4. The target, three ways
`36` decimal = `0x24` hex = `100100` binary — same value, three notations.
- **Why:** a number is a quantity; binary/hex/decimal are just spellings of it.

---

## PERSON B — Mechanism / game logic (Chapter 9)

### 5. Load/store architecture
The board lives in memory. A64 is RISC: you can't do maths directly on memory —
you **load** a byte into a register, work on it, and **store** it back.
```
ldrb w14, [x13, w10, uxtw]   // load board[index] into a register
strb wzr, [x13, w10, uxtw]   // store 0 back (drain the square)
```
- **Why:** RISC keeps instructions simple/fixed-width; memory access is *only*
  through load/store, everything else is register-to-register.

### 6. Computing an address (scaled indexing)
A square `C5` becomes a memory index `row*8 + col`:
```
mul w11, w21, w0     // row * 8
add w11, w11, w22    // + col   -> index into the 1-D board array
```
- **Why:** a 2-D grid is stored as a flat array; `row*width + col` is the standard
  way to find a cell. (`*8` could also be a shift `lsl #3`, since 8 = 2³.)

### 7. Control flow = compare + branch
There is no `if`/`while` in assembly. You **compare** (which sets the condition
flags) then **branch** on them:
```
cmp w0, #36          // compare score to target
b.gt .bust           // if greater -> bust
b.eq .win            // if equal   -> win
```
Loops are the same idea with a backward branch.
- **Why:** `cmp` is a subtract that throws away the result but keeps the flags
  (Z, N, C, V); the conditional branch reads those flags.

### 8. Absolute value for the blocking rule
Blocking checks Manhattan distance `|col-oppcol| + |row-opprow| == 1`. Absolute
value is done with **conditional negate**:
```
subs w5, w11, w3     // difference (sets flags)
cneg w5, w5, mi      // if the result was negative, negate it -> |difference|
```
- **Why:** `cneg ..., mi` flips the sign only when the `N` (minus) flag is set, so
  you always get the positive distance — no branch needed.

### 9. Binary addition (scoring)
Adding a square's value to your score is Chapter-4 arithmetic done by one `add`.
If a sum exceeds the width it would **carry**; that's the same carry you learned
in binary addition.

---

## PERSON C — System: syscalls, toolchain, calling convention (Chapter 9)

### 10. Talking to the OS: syscalls
The program can't print or read on its own — it asks the kernel with `svc`:
```
mov x0, #1           // arg0: fd 1 = stdout
mov x1, <buf>        // arg1: address
mov x2, <len>        // arg2: length
mov x8, #64          // syscall number: write
svc #0               // trap into the kernel
```
We use `write` (draw board), `read` (input), `ppoll` (the 30s timer), `exit`.
- **Why:** syscall number goes in `x8`, arguments in `x0–x5`, `svc` switches to
  kernel mode; the kernel does the privileged work and returns in `x0`.

### 11. Calling convention (AAPCS) — bl / ret / x30
- `bl label` calls a subroutine and stores the **return address in `x30`**.
- `ret` jumps back to `x30`.
- Arguments go in `x0–x7`, the return value comes back in `x0`.
- A **leaf** function (calls nobody) can just use `ret`. A **non-leaf** function
  must save `x30` first, because its own `bl` would overwrite it:
```
render:
    stp x29, x30, [sp, #-16]!   // prologue: push frame ptr + return addr
    ...                          // (can safely bl other routines now)
    ldp x29, x30, [sp], #16     // epilogue: restore
    ret
```
- **Why:** `x30` is a single register; nesting calls would clobber the outer
  return address, so you stash it on the stack and pop it back. That push/pop is
  the **stack frame**.
- **Show it:** in GDB, `info registers x30` and look at `sp` around a call.

### 12. The toolchain and cross-running
- `aarch64-linux-gnu-as` **assembles** `.s` → `.o` (machine code + symbols).
- `aarch64-linux-gnu-ld` **links** `.o` → an ELF executable.
- **QEMU** runs that ARM binary on this **x86-64** machine by emulating the
  AArch64 CPU (cross-architecture execution).
- **Why:** our laptop CPU is x86-64; QEMU translates each ARM instruction so we
  can build and run A64 without ARM hardware.

---

## Likely teacher questions (quick answers)

- *"Why does `lsr` + `and #1` give you one bit?"* — shift moves the bit you want
  to position 0; `and #1` masks off all the others.
- *"Why is one hex digit four bits?"* — because 16 = 2⁴; four bits count 0–15,
  exactly one hex digit.
- *"Why load/store instead of working on memory directly?"* — A64 is RISC; ALU
  ops only touch registers, memory is reached only via `ldr`/`str`.
- *"What's in `x30`?"* — the return address that `bl` saved; `ret` uses it.
- *"Why the `stp/ldp` in some functions but not others?"* — only functions that
  call another function need to preserve `x30` (and the frame) on the stack.
- *"Why QEMU?"* — to run AArch64 code on an x86-64 host.
- *"What sets the flags for your win check?"* — `cmp` (a subtract that keeps only
  the N/Z/C/V flags); the conditional branch reads them.
