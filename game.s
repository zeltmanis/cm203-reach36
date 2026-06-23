// game.s — "Reach 36": 8x8 binary-reading strategy game.   [Stage 2a: playable core]
//
// cell byte: 0=empty, 1-7=value, 8=HEX joker, 9=SHUFFLE joker, 10=BIN joker
// goal: land on squares to add their value; reach EXACTLY 36 to win; over 36 = lose.

    .set N, 8
    .set CELLS, 64
    .set TARGET, 36

    .data
hdr:    .ascii "    A    B    C    D    E    F    G    H\n"
        hdr_len = . - hdr
btop:   .ascii "  ┌────┬────┬────┬────┬────┬────┬────┬────┐\n"
        btop_len = . - btop
bmid:   .ascii "  ├────┼────┼────┼────┼────┼────┼────┼────┤\n"
        bmid_len = . - bmid
bbot:   .ascii "  └────┴────┴────┴────┴────┴────┴────┴────┘\n"
        bbot_len = . - bbot
clr:    .ascii "\033[2J\033[H"     // clear screen + cursor home (redraw in place)
        clr_len = . - clr
title:  .ascii "REACH 36 - read the binary, land on exactly 36!\n\n"
        title_len = . - title
sp1:    .ascii "    Player 1 score: "
        sp1_len = . - sp1
sp2:    .ascii "    Player 2 score: "
        sp2_len = . - sp2
stgt:   .ascii "    Target: 36  (100100)"
        stgt_len = . - stgt
sturn:  .ascii "    Turn: Player "
        sturn_len = . - sturn
stime:  .ascii "    Time limit: "
        stime_len = . - stime
ssec:   .ascii " s"
        ssec_len = . - ssec
sdisp:  .ascii "    Display: "
        sdisp_len = . - sdisp
sbin:   .ascii "Binary"
        sbin_len = . - sbin
shex:   .ascii "Hexadecimal"
        shex_len = . - shex
pmt:    .ascii "move (e.g. C5), q=quit: "
        pmt_len = . - pmt
m_bad:  .ascii "invalid! use columns A-H and rows 0-7 (e.g. C5)\n"
        m_bad_len = . - m_bad
m_win1: .ascii "\n==============================\n     PLAYER 1 WINS!\n==============================\n"
        m_win1_len = . - m_win1
m_win2: .ascii "\n==============================\n     PLAYER 2 WINS!\n==============================\n"
        m_win2_len = . - m_win2
m_bust: .ascii "\n>>> BUST! that move went over 36 <<<\n"
        m_bust_len = . - m_bust
m_blk:  .ascii "blocked! that square is next to your opponent\n"
        m_blk_len = . - m_blk
m_time: .ascii "TIME UP - turn forfeited!\n"
        m_time_len = . - m_time
st_p1:  .ascii "P1="
        st_p1_len = . - st_p1
st_p2:  .ascii "   P2="
        st_p2_len = . - st_p2
st_turn:.ascii "   turn: P"
        st_turn_len = . - st_turn
nl1:    .ascii "\n"

    .bss
    .align 3
board:  .skip CELLS
tmpb:   .skip CELLS
buf:    .skip 4096
linebuf:.skip 32
pollfd: .skip 8                 // struct pollfd {int fd; short events; short revents;}
ts:     .skip 16                // struct timespec {long sec; long nsec;}
dispmode: .skip 4               // 0=binary, 1=hex
s0:     .skip 4
s1:     .skip 4
cur:    .skip 4
pc0:    .skip 4
pr0:    .skip 4
pc1:    .skip 4
pr1:    .skip 4
timeleft: .skip 4
msgcode:  .skip 4               // 0 none, 1 invalid, 2 blocked, 3 timeup

    .text
    .global _start
_start:
    bl      init_board
    mov     w0, #-1                 // positions = unplaced
    adrp    x1, pc0
    str     w0, [x1, #:lo12:pc0]
    adrp    x1, pr0
    str     w0, [x1, #:lo12:pr0]
    adrp    x1, pc1
    str     w0, [x1, #:lo12:pc1]
    adrp    x1, pr1
    str     w0, [x1, #:lo12:pr1]

.loop:
    bl      render
    mov     x0, #1
    adrp    x1, pmt
    add     x1, x1, :lo12:pmt
    mov     x2, #pmt_len
    mov     x8, #64
    svc     #0
    bl      read_move               // 30s wait, then read line; w0=len or -1
    cmn     w0, #1
    b.eq    .tout                   // -1 -> timed out
    cmp     w0, #1
    b.lt    .quit                   // EOF / empty
    bl      parse_move              // w0=col w1=row w2=status(1 ok,0 bad,2 quit)
    cmp     w2, #2
    b.eq    .quit
    cbz     w2, .bad

    mov     w11, w0                 // col
    mov     w12, w1                 // row
    adrp    x15, cur
    ldr     w15, [x15, #:lo12:cur]
    bl      is_blocked              // w0=1 if adjacent to opponent
    cbnz    w0, .blocked
    adrp    x0, msgcode             // valid move clears any notice
    str     wzr, [x0, #:lo12:msgcode]

    // idx = row*N + col
    mov     w9, #N
    mul     w10, w12, w9
    add     w10, w10, w11           // w10 = idx
    adrp    x13, board
    add     x13, x13, :lo12:board
    ldrb    w14, [x13, w10, uxtw]   // w14 = cell value

    cmp     w14, #8
    b.ge    .joker

    // --- a numeric value: scoring ---
    adrp    x15, cur
    ldr     w15, [x15, #:lo12:cur]  // current player
    bl      load_score              // w0 = score[cur]  (uses w15)
    add     w0, w0, w14             // newscore
    cmp     w0, #TARGET
    b.gt    .bust
    b.eq    .win
    // store new score, drain cell, set pos, switch
    bl      store_score             // store w0 into score[w15]
    strb    wzr, [x13, w10, uxtw]   // drain to 0
    bl      set_pos                 // pos[cur] = (w11,w12)
    bl      switch
    b       .loop

.joker:
    cmp     w14, #9
    b.eq    .jshf
    // hex (8) or bin (10): set dispmode
    adrp    x15, dispmode
    cmp     w14, #8
    b.ne    .jbin0
    mov     w16, #1
    str     w16, [x15, #:lo12:dispmode]
    b       .jdone
.jbin0:
    str     wzr, [x15, #:lo12:dispmode]
    b       .jdone
.jshf:
    bl      shuffle
.jdone:
    strb    wzr, [x13, w10, uxtw]   // drain joker
    adrp    x15, cur
    ldr     w15, [x15, #:lo12:cur]
    bl      set_pos
    bl      switch
    b       .loop

.bad:
    adrp    x0, msgcode
    mov     w1, #1
    str     w1, [x0, #:lo12:msgcode]
    b       .loop

.blocked:
    adrp    x0, msgcode
    mov     w1, #2
    str     w1, [x0, #:lo12:msgcode]
    b       .loop

.tout:
    adrp    x0, msgcode
    mov     w1, #3
    str     w1, [x0, #:lo12:msgcode]
    bl      switch
    b       .loop

.win:
    bl      render
    adrp    x15, cur
    ldr     w15, [x15, #:lo12:cur]
    b       .declare
.bust:
    bl      render
    mov     x0, #1
    adrp    x1, m_bust
    add     x1, x1, :lo12:m_bust
    mov     x2, #m_bust_len
    mov     x8, #64
    svc     #0
    adrp    x15, cur
    ldr     w15, [x15, #:lo12:cur]
    eor     w15, w15, #1            // opponent wins
.declare:
    cbz     w15, .dw1
    mov     x0, #1
    adrp    x1, m_win2
    add     x1, x1, :lo12:m_win2
    mov     x2, #m_win2_len
    mov     x8, #64
    svc     #0
    b       .quit
.dw1:
    mov     x0, #1
    adrp    x1, m_win1
    add     x1, x1, :lo12:m_win1
    mov     x2, #m_win1_len
    mov     x8, #64
    svc     #0
.quit:
    mov     x0, #0
    mov     x8, #93
    svc     #0

// ---- helpers ----

// load_score: w15=player -> w0 = score
load_score:
    cbnz    w15, .ls1
    adrp    x0, s0
    ldr     w0, [x0, #:lo12:s0]
    ret
.ls1:
    adrp    x0, s1
    ldr     w0, [x0, #:lo12:s1]
    ret

// store_score: w15=player, w0=value
store_score:
    cbnz    w15, .ss1
    adrp    x1, s0
    str     w0, [x1, #:lo12:s0]
    ret
.ss1:
    adrp    x1, s1
    str     w0, [x1, #:lo12:s1]
    ret

// set_pos: w15=player, w11=col, w12=row
set_pos:
    cbnz    w15, .sp1
    adrp    x1, pc0
    str     w11, [x1, #:lo12:pc0]
    adrp    x1, pr0
    str     w12, [x1, #:lo12:pr0]
    ret
.sp1:
    adrp    x1, pc1
    str     w11, [x1, #:lo12:pc1]
    adrp    x1, pr1
    str     w12, [x1, #:lo12:pr1]
    ret

// is_blocked: w11=col, w12=row, w15=cur -> w0=1 if orthogonally adjacent to opponent
is_blocked:
    eor     w1, w15, #1             // opponent index
    cbnz    w1, .ib_p1
    adrp    x2, pc0
    ldr     w3, [x2, #:lo12:pc0]
    adrp    x2, pr0
    ldr     w4, [x2, #:lo12:pr0]
    b       .ib_chk
.ib_p1:
    adrp    x2, pc1
    ldr     w3, [x2, #:lo12:pc1]
    adrp    x2, pr1
    ldr     w4, [x2, #:lo12:pr1]
.ib_chk:
    cmp     w3, #0
    b.lt    .ib_no                  // opponent not placed yet
    subs    w5, w11, w3             // |col - oppcol|
    cneg    w5, w5, mi
    subs    w6, w12, w4             // |row - opprow|
    cneg    w6, w6, mi
    add     w5, w5, w6
    cmp     w5, #1
    b.eq    .ib_yes
.ib_no:
    mov     w0, #0
    ret
.ib_yes:
    mov     w0, #1
    ret

// switch current player
switch:
    adrp    x1, cur
    ldr     w0, [x1, #:lo12:cur]
    eor     w0, w0, #1
    str     w0, [x1, #:lo12:cur]
    ret

// read a move with a live 30s countdown. Redraws once per second while
// waiting for the first keystroke. -> w0 = chars read, or -1 on timeout.
read_move:
    mov     w0, #30
    adrp    x1, timeleft
    str     w0, [x1, #:lo12:timeleft]
    adrp    x9, pollfd              // pollfd{ fd=0, events=POLLIN }
    add     x9, x9, :lo12:pollfd
    str     wzr, [x9]
    mov     w0, #1
    strh    w0, [x9, #4]
    strh    wzr, [x9, #6]
    adrp    x10, ts                 // timespec{ 30s }
    add     x10, x10, :lo12:ts
    mov     x0, #30
    str     x0, [x10]
    str     xzr, [x10, #8]
    mov     x0, x9                  // ppoll(&pollfd, 1, &ts, NULL, 0)
    mov     x1, #1
    mov     x2, x10
    mov     x3, #0
    mov     x4, #0
    mov     x8, #73                 // __NR_ppoll
    svc     #0
    cmp     x0, #0
    b.le    .rm_timeout             // no input within 30s
    adrp    x9, linebuf
    add     x9, x9, :lo12:linebuf
    mov     w10, #0
.rm:
    cmp     w10, #30
    b.ge    .rm_done
    mov     x0, #0
    add     x1, x9, w10, uxtw
    mov     x2, #1
    mov     x8, #63                 // __NR_read (1 byte)
    svc     #0
    cmp     x0, #0
    b.le    .rm_done                // EOF
    ldrb    w11, [x9, w10, uxtw]
    cmp     w11, #10                // newline ends the line
    b.eq    .rm_done
    add     w10, w10, #1
    b       .rm
.rm_done:
    mov     w0, w10
    ret
.rm_timeout:
    mov     w0, #-1
    ret

// parse_move: linebuf -> w0=col w1=row w2=status(1 ok,0 bad,2 quit)
parse_move:
    adrp    x3, linebuf
    add     x3, x3, :lo12:linebuf
    ldrb    w4, [x3]                // first char
    orr     w4, w4, #0x20           // lowercase
    cmp     w4, #'q'
    b.eq    .pq
    sub     w0, w4, #'a'            // col
    ldrb    w5, [x3, #1]
    sub     w1, w5, #'0'            // row
    mov     w2, #0
    cmp     w0, #0
    b.lt    .pret
    cmp     w0, #N
    b.ge    .pret
    cmp     w1, #0
    b.lt    .pret
    cmp     w1, #N
    b.ge    .pret
    mov     w2, #1                  // valid
.pret:
    ret
.pq:
    mov     w2, #2
    ret

// shuffle: tmpb[(i*7+13) mod 64] = board[i]; copy back
shuffle:
    adrp    x0, board
    add     x0, x0, :lo12:board
    adrp    x1, tmpb
    add     x1, x1, :lo12:tmpb
    mov     w2, #0
.sh1:
    cmp     w2, #CELLS
    b.ge    .sh2
    ldrb    w3, [x0, w2, uxtw]
    mov     w4, #7
    mul     w5, w2, w4
    add     w5, w5, #13
    and     w5, w5, #63             // mod 64
    strb    w3, [x1, w5, uxtw]
    add     w2, w2, #1
    b       .sh1
.sh2:
    mov     w2, #0
.sh3:
    cmp     w2, #CELLS
    b.ge    .sh4
    ldrb    w3, [x1, w2, uxtw]
    strb    w3, [x0, w2, uxtw]
    add     w2, w2, #1
    b       .sh3
.sh4:
    ret

// put_dec: append decimal of w0 (0-99) to [x10] (leaf)
put_dec:
    cmp     w0, #10
    b.lt    .pd1
    mov     w1, #10
    udiv    w2, w0, w1
    msub    w3, w2, w1, w0
    add     w2, w2, #48
    strb    w2, [x10], #1
    add     w3, w3, #48
    strb    w3, [x10], #1
    ret
.pd1:
    add     w0, w0, #48
    strb    w0, [x10], #1
    ret

init_board:
    adrp    x19, board
    add     x19, x19, :lo12:board
    mov     w9, #0
.ib:
    cmp     w9, #CELLS
    b.ge    .ib2
    // base fill: 3,4,5 repeating (board is mostly mid values)
    mov     w10, #3
    udiv    w11, w9, w10
    msub    w12, w11, w10, w9       // idx mod 3
    add     w12, w12, #3            // 3..5
    strb    w12, [x19, w9, uxtw]
    add     w9, w9, #1
    b       .ib
.ib2:
    mov     w12, #1                 // 2x value 1 (scarce - for fine tuning)
    mov     w9, #5
    strb    w12, [x19, w9, uxtw]
    mov     w9, #58
    strb    w12, [x19, w9, uxtw]
    mov     w12, #2                 // 2x value 2
    mov     w9, #12
    strb    w12, [x19, w9, uxtw]
    mov     w9, #49
    strb    w12, [x19, w9, uxtw]
    mov     w12, #6                 // 2x value 6
    mov     w9, #26
    strb    w12, [x19, w9, uxtw]
    mov     w9, #37
    strb    w12, [x19, w9, uxtw]
    mov     w12, #7                 // 2x value 7
    mov     w9, #11
    strb    w12, [x19, w9, uxtw]
    mov     w9, #52
    strb    w12, [x19, w9, uxtw]
    mov     w12, #8                 // HEX joker
    mov     w9, #19
    strb    w12, [x19, w9, uxtw]
    mov     w12, #9                 // SHUFFLE joker
    mov     w9, #43
    strb    w12, [x19, w9, uxtw]
    mov     w12, #10                // BIN joker
    mov     w9, #35
    strb    w12, [x19, w9, uxtw]
    ret

// render status line + board into buf, then write()
render:
    stp     x29, x30, [sp, #-16]!   // prologue (saves return address x30)
    adrp    x19, board
    add     x19, x19, :lo12:board
    adrp    x20, buf
    add     x20, x20, :lo12:buf
    mov     x10, x20                // x10 = write pointer (put_dec uses x10)

    adrp    x1, clr                 // clear screen, redraw board in place
    add     x1, x1, :lo12:clr
    mov     w9, #clr_len
    bl      copy_chunk

    adrp    x1, title
    add     x1, x1, :lo12:title
    mov     w9, #title_len
    bl      copy_chunk

    // header
    adrp    x1, hdr
    add     x1, x1, :lo12:hdr
    mov     w9, #hdr_len
    bl      copy_chunk

    adrp    x9, dispmode
    ldr     w7, [x9, #:lo12:dispmode]

    adrp    x1, btop
    add     x1, x1, :lo12:btop
    mov     w9, #btop_len
    bl      copy_chunk

    mov     w21, #0
.row:
    cmp     w21, #N
    b.ge    .endrows
    add     w0, w21, #48
    strb    w0, [x10], #1
    mov     w0, #32
    strb    w0, [x10], #1
    bl      put_vbar
    mov     w22, #0
.col:
    cmp     w22, #N
    b.ge    .rowend
    mov     w0, #N
    mul     w11, w21, w0
    add     w11, w11, w22
    ldrb    w12, [x19, w11, uxtw]
    // player markers override the cell contents
    adrp    x0, pc0
    ldr     w1, [x0, #:lo12:pc0]
    adrp    x0, pr0
    ldr     w2, [x0, #:lo12:pr0]
    cmp     w22, w1
    b.ne    .chkp2
    cmp     w21, w2
    b.ne    .chkp2
    mov     w14, #32
    strb    w14, [x10], #1
    mov     w14, #80                // 'P'
    strb    w14, [x10], #1
    mov     w14, #49                // '1'
    strb    w14, [x10], #1
    mov     w14, #32
    strb    w14, [x10], #1
    b       .after
.chkp2:
    adrp    x0, pc1
    ldr     w1, [x0, #:lo12:pc1]
    adrp    x0, pr1
    ldr     w2, [x0, #:lo12:pr1]
    cmp     w22, w1
    b.ne    .cellval
    cmp     w21, w2
    b.ne    .cellval
    mov     w14, #32
    strb    w14, [x10], #1
    mov     w14, #80                // 'P'
    strb    w14, [x10], #1
    mov     w14, #50                // '2'
    strb    w14, [x10], #1
    mov     w14, #32
    strb    w14, [x10], #1
    b       .after
.cellval:
    cbz     w12, .empty             // drained square -> show blank
    cmp     w12, #8
    b.eq    .rhex
    cmp     w12, #9
    b.eq    .rshf
    cmp     w12, #10
    b.eq    .rbin
    cbnz    w7, .hexval
    mov     w13, #3
.bit:
    lsr     w14, w12, w13
    and     w14, w14, #1
    add     w14, w14, #48
    strb    w14, [x10], #1
    subs    w13, w13, #1
    b.ge    .bit
    b       .after
.hexval:
    mov     w14, #32                // ' '
    strb    w14, [x10], #1
    mov     w14, #48                // '0'
    strb    w14, [x10], #1
    mov     w14, #120               // 'x'
    strb    w14, [x10], #1
    cmp     w12, #10
    b.lt    .hd
    add     w14, w12, #55
    b       .hd2
.hd:
    add     w14, w12, #48
.hd2:
    strb    w14, [x10], #1          // " 0x7"
    b       .after
.empty:
    mov     w14, #32
    strb    w14, [x10], #1
    strb    w14, [x10], #1
    strb    w14, [x10], #1
    strb    w14, [x10], #1
    b       .after
.rhex:
    mov     w14, #72
    strb    w14, [x10], #1
    mov     w14, #69
    strb    w14, [x10], #1
    mov     w14, #88
    strb    w14, [x10], #1
    mov     w14, #32
    strb    w14, [x10], #1
    b       .after
.rshf:
    mov     w14, #83
    strb    w14, [x10], #1
    mov     w14, #72
    strb    w14, [x10], #1
    mov     w14, #70
    strb    w14, [x10], #1
    mov     w14, #32
    strb    w14, [x10], #1
    b       .after
.rbin:
    mov     w14, #66
    strb    w14, [x10], #1
    mov     w14, #73
    strb    w14, [x10], #1
    mov     w14, #78
    strb    w14, [x10], #1
    mov     w14, #32
    strb    w14, [x10], #1
.after:
    bl      put_vbar
    add     w22, w22, #1
    b       .col
.rowend:
    cmp     w21, #0
    b.eq    .side1
    cmp     w21, #1
    b.eq    .side2
    cmp     w21, #2
    b.eq    .sidedisp
    cmp     w21, #3
    b.eq    .side3
    cmp     w21, #4
    b.eq    .side4
    cmp     w21, #5
    b.eq    .side5
    b       .sidedone
.side1:
    adrp    x1, sp1
    add     x1, x1, :lo12:sp1
    mov     w9, #sp1_len
    bl      copy_chunk
    adrp    x0, s0
    ldr     w0, [x0, #:lo12:s0]
    bl      put_dec
    b       .sidedone
.side2:
    adrp    x1, sp2
    add     x1, x1, :lo12:sp2
    mov     w9, #sp2_len
    bl      copy_chunk
    adrp    x0, s1
    ldr     w0, [x0, #:lo12:s1]
    bl      put_dec
    b       .sidedone
.side3:
    adrp    x1, stgt
    add     x1, x1, :lo12:stgt
    mov     w9, #stgt_len
    bl      copy_chunk
    b       .sidedone
.side4:
    adrp    x1, sturn
    add     x1, x1, :lo12:sturn
    mov     w9, #sturn_len
    bl      copy_chunk
    adrp    x0, cur
    ldr     w0, [x0, #:lo12:cur]
    add     w0, w0, #1
    bl      put_dec
    b       .sidedone
.side5:
    adrp    x1, stime
    add     x1, x1, :lo12:stime
    mov     w9, #stime_len
    bl      copy_chunk
    adrp    x0, timeleft
    ldr     w0, [x0, #:lo12:timeleft]
    bl      put_dec
    adrp    x1, ssec
    add     x1, x1, :lo12:ssec
    mov     w9, #ssec_len
    bl      copy_chunk
    b       .sidedone
.sidedisp:
    adrp    x1, sdisp
    add     x1, x1, :lo12:sdisp
    mov     w9, #sdisp_len
    bl      copy_chunk
    adrp    x0, dispmode
    ldr     w0, [x0, #:lo12:dispmode]
    cbnz    w0, .sd_hex
    adrp    x1, sbin
    add     x1, x1, :lo12:sbin
    mov     w9, #sbin_len
    bl      copy_chunk
    b       .sidedone
.sd_hex:
    adrp    x1, shex
    add     x1, x1, :lo12:shex
    mov     w9, #shex_len
    bl      copy_chunk
.sidedone:
    mov     w14, #10
    strb    w14, [x10], #1
    add     w0, w21, #1
    cmp     w0, #N
    b.ge    .skipmid
    adrp    x1, bmid
    add     x1, x1, :lo12:bmid
    mov     w9, #bmid_len
    bl      copy_chunk
.skipmid:
    add     w21, w21, #1
    b       .row
.endrows:
    adrp    x1, bbot
    add     x1, x1, :lo12:bbot
    mov     w9, #bbot_len
    bl      copy_chunk
    adrp    x0, msgcode
    ldr     w0, [x0, #:lo12:msgcode]
    cbz     w0, .out
    cmp     w0, #1
    b.eq    .pmsgbad
    cmp     w0, #2
    b.eq    .pmsgblk
    adrp    x1, m_time
    add     x1, x1, :lo12:m_time
    mov     w9, #m_time_len
    bl      copy_chunk
    b       .out
.pmsgbad:
    adrp    x1, m_bad
    add     x1, x1, :lo12:m_bad
    mov     w9, #m_bad_len
    bl      copy_chunk
    b       .out
.pmsgblk:
    adrp    x1, m_blk
    add     x1, x1, :lo12:m_blk
    mov     w9, #m_blk_len
    bl      copy_chunk
.out:
    mov     x1, x20
    sub     x2, x10, x1
    mov     x0, #1
    mov     x8, #64
    svc     #0
    ldp     x29, x30, [sp], #16     // epilogue
    ret

// put_vbar: emit the UTF-8 bytes for the box vertical bar (leaf, clobbers w14)
put_vbar:
    mov     w14, #0xE2
    strb    w14, [x10], #1
    mov     w14, #0x94
    strb    w14, [x10], #1
    mov     w14, #0x82
    strb    w14, [x10], #1
    ret

// copy_chunk: copy w9 bytes from x1 to [x10]   (leaf)
copy_chunk:
    mov     w0, #0
.cc:
    cmp     w0, w9
    b.ge    .ccd
    ldrb    w2, [x1, w0, uxtw]
    strb    w2, [x10], #1
    add     w0, w0, #1
    b       .cc
.ccd:
    ret
