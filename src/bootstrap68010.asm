; TorchDiagROM v1.7.0 candidate: repeat host tests and retain first failure.
; Main RAM is NOT required for any of this code or stack.
;
; 68010 physical VRAM map:
;  $0000-$000B  reset SSP, PC and BERR vector
;  $0300-$0303  ACK, result, heartbeat, execution stage mailbox to 6303
;  $0310-$0324  hex scratch, first-failure report, and test-region flag
;  $0328-$032F  aggregate probe mismatch count and 16-bit XOR mask
;  $0330-$0337  main scan mismatch count and OR-ed XOR mask
;  $0338        first-fault recorded flag (reused per region)
;  $0339        ACIA status sampled by HD6303
;  $0340-$0347  Limpet scan mismatch count and OR-ed XOR mask
;  $0350-$0357  peripheral BERR recovery PC and SP
;  $035C-$035F  diagnostic peripheral-emulation signature
;  $03F0        legacy emulator-only framebuffer-state trigger
;  $2000-$7FFF  DISPLAY TEXT ONLY (scanlines 32-127)
;  $8000-$97FF  68010 executable (bank 1)
;  $F800-$FAFF  original Torch 8x8 font (bank 1)
;  $9800-$BFFF  DATA BUS TEST results (scanlines 152-191)
;  $C000-$CFFF  main/Limpet scan summaries
;  $D000-$EFFF  peripheral status rows (scanlines 208-239)
;  $F000-$F7EF  68010 supervisor stack (bank 1)
;  $F7F0       initial SSP (stack grows down)
;
; $0360-$0385 continuous-test state (never in tested main/Limpet RAM)
; $0388-$0398 execution-test state (in VRAM, not tested RAM)
; $0800-$1FFF run header, first failure and first memory detail
; Colour mask $FF=green, $55=red, $AA=yellow.
; The HD6303 programs the CRTC and palette before releasing the host.
;
; Each phase runs PROBE_BATCHES * PROBE_READS_PER_BATCH comparisons.
; Keep both constants in 1..65536 (DBF uses a 16-bit counter).
; Keep their product <= $3FFFFFFF to prevent aggregate count overflow.
PROBE_BATCHES equ 1000
PROBE_READS_PER_BATCH equ 250
COL equ $00000360
FAILED equ $00000361
WARNED equ $00000362
MEMBERR equ $00000363       ; bit0 main, bit1 Limpet
RUNNO equ $00000364
BADRUNS equ $00000368
FIRST_RUN equ $00000370
FIRST_MSG equ $00000374
FIRST_ADDR equ $00000378
FIRST_XOR equ $0000037C
FIRST_KIND equ $00000380    ; 0=peripheral, 1=data, 2=bus error
MEM_ACTIVE equ $00000381   ; 0=unguarded, 1=probe, 2=full scan
DETAIL_SHOWN equ $00000382
FONT_BAD equ $00000383     ; sticky within sweep
STACK_BAD equ $00000384    ; sticky within sweep
STACK_GUARD equ $0000F000
FONT_CHECK equ $06C6C07E
; Execution-test state stays in VRAM, outside the framebuffer.
EXEC_STAGE equ $00000303  ; 1..3 main copy/verify/run; 4..6 Limpet
EXEC_BASE equ $00000388
EXEC_ROW equ $0000038C
EXEC_FAULT equ $00000390
EXEC_SSW equ $00000394
EXEC_VECTOR equ $00000396
EXEC_REGION equ $00000398  ; 0 main, 3 Limpet
EXEC_MAGIC equ $6D3A91C7
GREEN equ $FF
RED equ $55
YELLOW equ $AA

        org     $00000000
        dc.l    $0000F7F0        ; Initial supervisor stack, in bank 1
        dc.l    start            ; Reset PC points to bank-1 code
        dc.l    bus_error        ; Vector 2 (BERR) remains in VRAM

        org     $00008000
start:
        move.b  #$A5,$00000300
        clr.b   $00000301
        clr.b   $00000302
        clr.b   EXEC_STAGE
        ; Runtime vectors: the ROM packer still embeds only vectors 0..2.
        lea     exec_exception(pc),a0
        move.l  a0,$0000000C     ; address error
        move.l  a0,$00000010     ; illegal instruction
        move.l  a0,$00000020     ; privilege violation
        move.l  a0,$00000028     ; line A
        move.l  a0,$0000002C     ; line F
        clr.l   RUNNO
        clr.l   BADRUNS
        clr.l   FIRST_MSG
        move.l  #$13579BDF,STACK_GUARD
        move.l  #$ECA86420,STACK_GUARD+4
run_start:
        addq.l  #1,RUNNO
        clr.b   FAILED
        clr.b   WARNED
        clr.b   MEMBERR
        clr.b   MEM_ACTIVE
        clr.b   DETAIL_SHOWN
        clr.b   FONT_BAD
        clr.b   STACK_BAD
        clr.b   $00000324
        lea     $00000328,a0
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.b   (a0)          ; $0338 only: preserve ACIA snapshot $0339
        lea     $00000340,a0
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   $00000350
        clr.l   $0000035C
        addq.b  #1,$00000302
        bsr     clear_test_rows
        lea     msg_running(pc),a0
        moveq   #-86,d1       ; $AA yellow
        bsr     run_header
        bsr     draw_screen
        bsr     video_integrity
        move.b  #1,MEM_ACTIVE
        bsr     probe_main_ram
        move.b  #2,MEM_ACTIVE
        movea.l #$00100000,a6
        bsr     test_1mb
        clr.b   MEM_ACTIVE
        move.l  d3,$00000330
        move.l  d6,$00000334
        lea     msg_main_scan(pc),a0
        movea.l #$0000C002,a1
        bsr     print_scan_summary
        tst.l   $00000330
        bne     main_bad
        tst.l   $00000328
        beq     main_good
main_bad:
        lea     msg_ram_fail(pc),a0
        moveq   #1,d0
        bsr     note_failure
        bsr     main_status
        tst.l   $00000330
        beq     start_limpet
        bsr     report_data_fault
        bra     start_limpet
main_good:
        move.b  #GREEN,COL
        lea     msg_ram_pass(pc),a0
        bsr     main_status
        movea.l #$001011EA,a6
        movea.l #$00005052,a1
        moveq   #0,d0
        bsr     ram_exec_test
start_limpet:
        bsr     peripheral_tests
        move.b  #1,$00000324
        move.b  #YELLOW,COL
        lea     msg_limpet_testing(pc),a0
        movea.l #$00005802,a1
        bsr     print_string
        move.b  #2,MEM_ACTIVE
        movea.l #$00200000,a6
        bsr     test_1mb
        clr.b   MEM_ACTIVE
        move.l  d3,$00000340
        move.l  d6,$00000344
        lea     msg_limpet_scan(pc),a0
        movea.l #$0000C802,a1
        bsr     print_scan_summary
        tst.l   $00000340
        beq     limpet_good
        lea     msg_limpet_fail(pc),a0
        moveq   #1,d0
        bsr     note_failure
        movea.l #$00005802,a1
        bsr     print_string
        tst.b   DETAIL_SHOWN
        bne     ram_success
        bsr     report_data_fault
        bra     ram_success
limpet_good:
        move.b  #GREEN,COL
        lea     msg_limpet_pass(pc),a0
        movea.l #$00005802,a1
        bsr     print_string
        movea.l #$002011EA,a6
        movea.l #$00005852,a1
        moveq   #3,d0
        bsr     ram_exec_test
ram_success:
        bsr     video_integrity
        ; Count failed passes, not individual mismatches. Warnings alone
        ; do not increment the failure counter.
        tst.b   FAILED
        beq     .no_fail
        addq.l  #1,BADRUNS
        lea     msg_run_fail(pc),a0
        moveq   #$55,d1
        bra     .show
.no_fail:
        tst.b   WARNED
        beq     .all_pass
        lea     msg_run_warn(pc),a0
        moveq   #-86,d1
        bra     .show
.all_pass:
        lea     msg_run_pass(pc),a0
        moveq   #-1,d1
.show:
        bsr     run_header
        bsr     draw_first_failure
        ; Keep v1.4 memory-result beep semantics. SP acknowledges by
        ; clearing the result AFTER holding this completed screen.
        moveq   #$5A,d0
        tst.b   MEMBERR
        bne     .bus_fail
        tst.l   $00000328
        bne     .data_fail
        tst.l   $00000330
        bne     .data_fail
        tst.l   $00000340
        bne     .data_fail
        bra     .notify
.bus_fail:
        move.b  #$E2,d0
        bra     .notify
.data_fail:
        move.b  #$E1,d0
.notify:
        move.b  d0,$00000301
.wait_pause:
        tst.b   $00000301
        bne.s   .wait_pause
        bra     run_start

; Clear ONLY the two previous display bands. Counters/first-fault data,
; vectors, live code, font and supervisor stack are never in these bands.
clear_test_rows:
        movea.l #$00002000,a0
        move.w  #$17FF,d0
.low:
        clr.l   (a0)+
        dbf     d0,.low
        movea.l #$00009800,a0
        move.w  #$15FF,d0
.high:
        clr.l   (a0)+
        dbf     d0,.high
        rts

; Check immutable font against the build-time signature and the bottom
; eight bytes of the reserved supervisor stack. Keep a failure sticky
; for the current sweep. This detects some, not all, VRAM corruption.
video_integrity:
        movea.l #$0000F800,a0
        moveq   #0,d0
        move.w  #759,d2
.font_loop:
        moveq   #0,d3
        move.b  (a0)+,d3
        rol.l   #1,d0
        eor.l   d3,d0
        dbf     d2,.font_loop
        cmpi.l  #FONT_CHECK,d0
        beq.s   .check_stack
        move.b  #1,FONT_BAD
.check_stack:
        cmpi.l  #$13579BDF,STACK_GUARD
        bne.s   .stack_fail
        cmpi.l  #$ECA86420,STACK_GUARD+4
        beq.s   .report
.stack_fail:
        move.b  #1,STACK_BAD
.report:
        movea.l #$0000D802,a1
        move.b  #GREEN,COL
        lea     msg_font_pass(pc),a0
        tst.b   FONT_BAD
        beq.s   .font_show
        lea     msg_font_fail(pc),a0
        moveq   #0,d0
        bsr     note_failure
.font_show:
        bsr     print_string
        move.b  #GREEN,COL
        lea     msg_stack_pass(pc),a0
        tst.b   STACK_BAD
        beq.s   .stack_show
        lea     msg_stack_fail(pc),a0
        moveq   #0,d0
        bsr     note_failure
.stack_show:
        bsr     print_string
        ; Labelled colour samples: actual pixel codes 11, 01, 10.
        movea.l #$0000E002,a1
        move.b  #GREEN,COL
        lea     msg_colour_green(pc),a0
        bsr     print_string
        move.b  #RED,COL
        lea     msg_colour_red(pc),a0
        bsr     print_string
        move.b  #YELLOW,COL
        lea     msg_colour_yellow(pc),a0
        bsr     print_string
        move.b  #GREEN,COL
        addq.b  #1,$00000302
        rts
msg_font_pass:     dc.b "FONT PASS  ",0
msg_font_fail:     dc.b "FONT FAIL  ",0
msg_stack_pass:    dc.b "STACK GUARD PASS",0
msg_stack_fail:    dc.b "STACK GUARD FAIL",0
msg_colour_green:  dc.b "COLOURS: GREEN  ",0
msg_colour_red:    dc.b "RED  ",0
msg_colour_yellow: dc.b "YELLOW",0
        even

; A0 = failure label (preserved), D0 = 0 peripheral/integrity, 1 mismatch, 2 BERR.
; Sticky first failure survives every subsequent sweep, until reset.
note_failure:
        move.b  #RED,COL
        move.b  #1,FAILED
        tst.l   FIRST_MSG
        bne.s   .done
        move.l  a0,FIRST_MSG
        move.l  RUNNO,FIRST_RUN
        move.b  d0,FIRST_KIND
        tst.b   d0
        beq.s   .done
        move.l  $00000314,FIRST_ADDR
        move.l  $00000320,FIRST_XOR
.done:
        rts

; A0 -> padded run status, D1 low byte -> status colour. Print decimal.
run_header:
        move.l  a0,-(sp)
        move.b  #GREEN,COL
        lea     msg_run(pc),a0
        movea.l #$00000802,a1
        bsr     print_string
        move.l  RUNNO,d5
        bsr     print_dec32
        lea     msg_bad_runs(pc),a0
        tst.l   BADRUNS
        beq.s   .bad_zero
        move.b  #RED,COL
.bad_zero:
        bsr     print_string
        move.l  BADRUNS,d5
        bsr     print_dec32
        move.b  d1,COL
        movea.l (sp)+,a0
        bsr     print_string
        move.b  #GREEN,COL
        rts

; Render persistent first failure on its own rows, separate from live
; diagnostic detail. BERR never claims an XOR. Probe XOR is phase OR.
draw_first_failure:
        tst.l   FIRST_MSG
        beq.s   .none
        move.b  #RED,COL
        lea     msg_first_run(pc),a0
        movea.l #$00001002,a1
        bsr     print_string
        move.l  FIRST_RUN,d5
        bsr     print_dec32
        lea     msg_first_sep(pc),a0
        bsr     print_string
        movea.l FIRST_MSG,a0
        bsr     print_string
        tst.b   FIRST_KIND
        beq.s   .done
        lea     msg_first_addr(pc),a0
        movea.l #$00001802,a1
        bsr     print_string
        move.l  FIRST_ADDR,d5
        bsr     print_hex32
        cmpi.b  #2,FIRST_KIND
        beq.s   .done
        lea     msg_scan_xor(pc),a0
        bsr     print_string
        move.l  FIRST_XOR,d5
        bsr     print_hex32
        bra.s   .done
.none:
        move.b  #GREEN,COL
        lea     msg_no_first(pc),a0
        movea.l #$00001002,a1
        bsr     print_string
.done:
        move.b  #GREEN,COL
        rts

; 10 unsigned decimal digits, using bounded subtraction (max 9/digit).
; Preserve D1, D5-D7 and A5; print_string preserves D1/D5/D6/D7/A5.
print_dec32:
        movem.l d1/d5-d7/a5,-(sp)
        lea     dec_powers(pc),a5
        moveq   #9,d7
.digit:
        moveq   #0,d1
        move.l  (a5)+,d6
.sub:
        cmp.l   d6,d5
        blo.s   .emit
        sub.l   d6,d5
        addq.b  #1,d1
        bra.s   .sub
.emit:
        addi.b  #$30,d1
        move.b  d1,$00000310
        clr.b   $00000311
        lea     $00000310,a0
        bsr     print_string
        dbf     d7,.digit
        movem.l (sp)+,d1/d5-d7/a5
        rts
dec_powers:
        dc.l 1000000000,100000000,10000000,1000000,100000,10000,1000,100,10,1
msg_run:       dc.b "RUN ",0
msg_bad_runs:  dc.b "  FAILED ",0
msg_running:   dc.b "  TESTING       ",0
msg_run_fail:  dc.b "  FAIL - PAUSE   ",0
msg_run_warn:  dc.b "  WARN - PAUSE   ",0
msg_run_pass:  dc.b "  PASS - PAUSE   ",0
msg_first_run: dc.b "FIRST FAIL RUN ",0
msg_first_sep: dc.b ": ",0
msg_no_first:  dc.b "NO FAILURES RECORDED",0
msg_first_addr: dc.b "FIRST ADDRESS $",0
msg_probe_fault: dc.b "BUS PROBE FAIL (PHASE OR)",0
        even

main_status:
        movea.l #$00005002,a1
        bsr     print_string
        rts

; A0 -> summary label, A1 -> unused lower-screen VRAM row.
; Read count/mask for selected region after saving A1. The renderer
; destroys D3/D4 so all test results are stored before printing.
print_scan_summary:
        move.b  #GREEN,COL
        tst.l   d3
        beq.s   .color_ready
        move.b  #RED,COL
.color_ready:
        bsr     print_string
        tst.b   $00000324
        bne.s   .expansion
        move.l  $00000330,d5
        bra.s   .count
.expansion:
        move.l  $00000340,d5
.count:
        bsr     print_hex32
        lea     msg_scan_xor(pc),a0
        bsr     print_string
        tst.b   $00000324
        bne.s   .exp_mask
        move.l  $00000334,d5
        bra.s   .mask
.exp_mask:
        move.l  $00000344,d5
.mask:
        bsr     print_hex32
        rts

; Four bounded word-access phases at $100000. Each phase has its
; own mismatch count and OR of all readback XOR masks. A5 identifies
; the target for terminal BERR handling. The display, code, results
; and stack are all in VRAM; no scratch DRAM is required.
probe_main_ram:
        movea.l #$00100000,a5
        move.b  #YELLOW,COL
        lea     msg_probe_running(pc),a0
        movea.l #$00003002,a1
        bsr     print_string
        move.b  #GREEN,COL
        lea     msg_probe_heading(pc),a0
        movea.l #$00009802,a1
        bsr     print_string

        lea     msg_probe_0r(pc),a0
        movea.l #$0000A002,a1
        moveq   #0,d1           ; expected word $0000
        moveq   #0,d5           ; read only after initial write
        bsr     probe_phase
        lea     msg_probe_fr(pc),a0
        movea.l #$0000A802,a1
        moveq   #-1,d1          ; expected word $FFFF
        moveq   #0,d5
        bsr     probe_phase
        lea     msg_probe_0w(pc),a0
        movea.l #$0000B002,a1
        moveq   #0,d1
        moveq   #1,d5           ; write before each read
        bsr     probe_phase
        lea     msg_probe_fw(pc),a0
        movea.l #$0000B802,a1
        moveq   #-1,d1
        moveq   #1,d5
        bsr     probe_phase
        move.b  #GREEN,COL
        lea     msg_probe_done(pc),a0
        tst.l   $00000328
        beq.s   .show_probe
        move.b  #RED,COL
        lea     msg_probe_bad(pc),a0
.show_probe:
        movea.l #$00003002,a1
        bsr     print_string
        rts

; A0 = row label, A1 = VRAM row, D1 = expected word, D5 = mode.
; print_string preserves D1/D5/A5/A6. Original row/label and results
; are saved on the VRAM stack for the final coloured redraw.
probe_phase:
        move.l  a0,-(sp)      ; original label, redraw entire row on result
        move.l  a1,-(sp)
        move.b  #YELLOW,COL
        bsr     print_string
        lea     msg_phase_testing(pc),a0
        bsr     print_string
        addq.b  #1,$00000302
        move.w  d1,(a5)        ; seed once, even in read-only mode
        moveq   #0,d3          ; phase mismatch count (long)
        moveq   #0,d6          ; phase accumulated XOR (word)
        move.w  #PROBE_BATCHES-1,d7
.phase_batch:
        move.w  #PROBE_READS_PER_BATCH-1,d4
.phase_read:
        tst.l   d5
        beq.s   .read_only
        move.w  d1,(a5)
.read_only:
        move.w  (a5),d2
        eor.w   d1,d2
        beq.s   .phase_ok
        addq.l  #1,d3
        or.w    d2,d6
.phase_ok:
        dbf     d4,.phase_read
        addq.b  #1,$00000302
        dbf     d7,.phase_batch
        add.l   d3,$00000328
        or.l    d6,$0000032C

        move.b  #GREEN,COL
        tst.l   d3
        beq.s   .phase_render
        ; First failing phase stores its OR-ed XOR, not a single read.
        move.l  a5,$00000314
        move.l  d6,$00000320
        lea     msg_probe_fault(pc),a0
        moveq   #1,d0
        bsr     note_failure
.phase_render:
        move.l  d3,-(sp)
        move.l  d6,-(sp)
        movea.l 8(sp),a1
        movea.l 12(sp),a0
        bsr     print_string
        move.l  4(sp),d5
        bsr     print_hex32
        lea     msg_probe_space(pc),a0
        bsr     print_string
        move.l  (sp),d5
        bsr     print_hex16
        lea     16(sp),sp
        addq.b  #1,$00000302
        rts

; Test 1 MB at A6.  No writes outside [A6, A6+$0FFFFF].
; All 68010 code, stack, font, vectors and results remain in VRAM.
test_1mb:
        ; Counters persist across both fill/verify passes and walking-one.
        moveq   #0,d3
        moveq   #0,d6
        clr.b   $00000338
        move.l  #$5A5AA5A5,d1
        bsr     fill_1mb
        bsr     verify_1mb

        move.l  #$A5A55A5A,d1
        bsr     fill_1mb
        bsr     verify_1mb

        movea.l a6,a2
        move.w  #255,d4
next_walk_block:
        moveq   #1,d1
walk_one:
        movea.l a2,a5
        move.l  d1,(a2)
        move.l  (a2),d2
        cmp.l   d1,d2
        beq.s   .walk_ok
        bsr     record_mismatch
.walk_ok:
        add.l   d1,d1
        bne     walk_one
        adda.l  #4096,a2
        addq.b  #1,$00000302
        dbf     d4,next_walk_block
        rts

record_mismatch:
        ; First mismatch is kept for the existing detailed report.
        ; Continue scanning after data errors; never retry a bus error.
        tst.b   $00000338
        bne.s   .count
        move.b  #1,$00000338
        move.l  a5,$00000314
        move.l  d1,$00000318
        move.l  d2,$0000031C
        move.l  d2,$00000320
        eor.l   d1,$00000320
.count:
        addq.l  #1,d3
        eor.l   d1,d2
        or.l    d2,d6
        rts

bus_error:
        ; Optional peripheral probes can abandon a faulted bus cycle.
        ; Do not RTE: 68010 would retry the failed cycle. Reset SP to
        ; the saved supervisor value and resume the next independent test.
        tst.b   EXEC_STAGE
        bne     exec_exception
        tst.l   $00000350
        beq.s   .memory_berr
        movea.l $00000350,a0
        clr.l   $00000350
        movea.l $00000354,sp
        jmp     (a0)
.memory_berr:
        ; Abandon the current memory region, not the entire burn-in.
        ; Re-establish the known VRAM stack instead of RTE/retrying BERR.
        tst.b   MEM_ACTIVE
        beq     .unexpected
        move.l  a5,$00000314
        movea.l #$0000F7F0,sp
        move.b  MEM_ACTIVE,d0
        clr.b   MEM_ACTIVE
        tst.b   $00000324
        beq     .main_bus_failure
        ori.b   #2,MEMBERR
        lea     msg_limpet_berr(pc),a0
        moveq   #2,d0
        bsr     note_failure
        movea.l #$00005802,a1
        bsr     print_string
        tst.b   DETAIL_SHOWN
        bne     ram_success
        bsr     report_bus_fault
        bra     ram_success
.main_bus_failure:
        cmpi.b  #1,d0
        bne.s   .main_scan_berr
        move.b  #RED,COL
        lea     msg_probe_bad(pc),a0
        movea.l #$00003002,a1
        bsr     print_string
.main_scan_berr:
        ori.b   #1,MEMBERR
        lea     msg_ram_berr(pc),a0
        moveq   #2,d0
        bsr     note_failure
        bsr     main_status
        bsr     report_bus_fault
        bra     start_limpet
.unexpected:
        ; Not in a guarded memory/peripheral access: do not keep running
        ; with potentially corrupted execution state. SP repeats BERR.
        move.b  #$E4,$00000301
        bra.s   .unexpected

fill_1mb:
        movea.l a6,a0
        move.w  #255,d4
fill_block:
        move.w  #1023,d0
fill_loop:
        movea.l a0,a5
        move.l  d1,(a0)
        adda.l  #4,a0
        dbf     d0,fill_loop
        addq.b  #1,$00000302
        dbf     d4,fill_block
        rts

verify_1mb:
        movea.l a6,a0
        move.w  #255,d4
verify_block:
        move.w  #1023,d0
verify_loop:
        movea.l a0,a5
        move.l  (a0),d2
        cmp.l   d1,d2
        beq.s   .verify_ok
        bsr     record_mismatch
.verify_ok:
        adda.l  #4,a0
        dbf     d0,verify_loop
        addq.b  #1,$00000302
        dbf     d4,verify_block
        rts

; Display the recorded 32-bit values. Each row has independent VRAM.
; In particular, these writes never enter code at $8000+, font at
; font at $F800+, stack at $F000+, or vectors/mailbox at $0000-$03FF.
report_data_fault:
        move.b  #1,DETAIL_SHOWN
        move.b  #RED,COL
        lea     msg_addr(pc),a0
        movea.l #$00006002,a1
        bsr     print_string
        move.l  $00000314,d5
        bsr     print_hex32

        lea     msg_expected(pc),a0
        movea.l #$00006802,a1
        bsr     print_string
        move.l  $00000318,d5
        bsr     print_hex32

        lea     msg_actual(pc),a0
        movea.l #$00007002,a1
        bsr     print_string
        move.l  $0000031C,d5
        bsr     print_hex32

        lea     msg_xor(pc),a0
        movea.l #$00007802,a1
        bsr     print_string
        move.l  $00000320,d5
        bsr     print_hex32
        rts

report_bus_fault:
        move.b  #1,DETAIL_SHOWN
        move.b  #RED,COL
        lea     msg_addr(pc),a0
        movea.l #$00006002,a1
        bsr     print_string
        move.l  $00000314,d5
        bsr     print_hex32
        lea     msg_berr_detail(pc),a0
        movea.l #$00006802,a1
        bsr     print_string
        rts

; D5 = unsigned long to print, A1 = framebuffer cursor.
; Produces exactly eight uppercase hex digits, including leading zeros.
; print_string clobbers D0/D2/D3/D4 and A0/A2/A3/A4, but not D5/D6.
print_hex32:
        moveq   #7,d6
        bra.s   hex_next
; Print the low word of D5 as four hex digits.
print_hex16:
        swap    d5
        moveq   #3,d6
hex_next:
        rol.l   #4,d5
        move.l  d5,d0
        andi.w  #$000F,d0
        lea     hex_digits(pc),a0
        move.b  (a0,d0.w),d0
        move.b  d0,$00000310
        clr.b   $00000311
        lea     $00000310,a0
        bsr     print_string
        dbf     d6,hex_next
        rts

hex_digits:
        dc.b    "0123456789ABCDEF"
        even

; Full text screen. Each framebuffer scanline is 256 bytes; one text
; row is 8 scanlines = 2048 bytes. We draw only scanlines 32..87.
draw_screen:
        move.b  #GREEN,COL
        lea     msg_title(pc),a0
        movea.l #$00002002,a1    ; scanline 32
        bsr     print_string
        lea     msg_rule(pc),a0
        movea.l #$00002802,a1    ; scanline 40
        bsr     print_string
        lea     msg_6303(pc),a0
        movea.l #$00003802,a1    ; scanline 56
        bsr     print_string
        lea     msg_vram(pc),a0
        movea.l #$00004002,a1    ; scanline 64
        bsr     print_string
        lea     msg_68010(pc),a0
        movea.l #$00004802,a1    ; scanline 72
        bsr     print_string
        move.b  #YELLOW,COL
        lea     msg_testing(pc),a0
        movea.l #$00005002,a1    ; scanline 80
        bsr     print_string
        lea     msg_limpet_wait(pc),a0
        movea.l #$00005802,a1    ; scanline 88
        bsr     print_string
        lea     msg_exec_skip(pc),a0
        movea.l #$00005052,a1
        bsr     print_string
        lea     msg_exec_skip(pc),a0
        movea.l #$00005852,a1
        bsr     print_string
        rts

; print_string: A0 -> zero-terminated ASCII; A1 -> first framebuffer
; byte of text row. Clobbers D0/D2-D4 and A0/A2-A4. COL is the pixel mask.
; Glyphs are original ERMA font data, ASCII $20..$7E, 8 bytes each.
; Each glyph row expands 8 one-bit pixels to two 2bpp VRAM bytes.
; Renderer restricts writes to rows $0800..$7FFF and $9800..$EFFF.
print_string:
.next:
        ; Clip to the reserved text bands, on an even byte in the first
        ; scanline of a character row. Never write into code/font/stack.
        move.l  a1,d0
        cmpi.l  #$00000800,d0
        blo     .done
        cmpi.l  #$00008000,d0
        blo.s   .band_ok
        cmpi.l  #$00009800,d0
        blo     .done
        cmpi.l  #$0000F000,d0
        bhs     .done
.band_ok:
        andi.w  #$0701,d0
        bne     .done
        move.l  a1,d0
        andi.w  #$00FF,d0
        cmpi.w  #$00B8,d0     ; conservative 184-byte horizontal limit
        bhs     .done
        moveq   #0,d0
        move.b  (a0)+,d0
        beq     .done
        cmpi.b  #$20,d0
        blo     .next
        cmpi.b  #$7E,d0
        bhi     .next
        subi.w  #$20,d0
        lsl.w   #3,d0
        movea.l #$0000F800,a2
        adda.w  d0,a2
        movea.l a1,a3
        moveq   #7,d2
.pixel_row:
        moveq   #0,d3
        move.b  (a2)+,d3
        move.w  d3,d4
        lsr.w   #4,d4
        andi.w  #$000F,d4
        lea     expand4(pc),a4
        move.b  (a4,d4.w),d4
        and.b   COL,d4
        move.b  d4,(a3)+
        andi.w  #$000F,d3
        move.b  (a4,d3.w),d3
        and.b   COL,d3
        move.b  d3,(a3)+
        adda.w  #254,a3       ; next scanline, same X
        dbf     d2,.pixel_row
        addq.l  #2,a1         ; next character: 8 pixels = 2 bytes
        bra     .next
.done:
        rts

; Expand a 4-bit font nibble to four 2-bit pixels (0 or 3).
expand4:
        dc.b    $00,$03,$0C,$0F,$30,$33,$3C,$3F
        dc.b    $C0,$C3,$CC,$CF,$F0,$F3,$FC,$FF

; Probe results are displayed below the code/font bands, in unused VRAM.
msg_probe_running: dc.b "BUS PROBE $100000: TESTING       ",0
msg_probe_done:    dc.b "BUS PROBE $100000: DONE          ",0
msg_probe_bad:     dc.b "BUS PROBE $100000: FAIL          ",0
msg_probe_heading: dc.b "PATTERN MODE  ERRORS    XOR",0
msg_probe_0r:      dc.b "0000    READ  ",0
msg_probe_fr:      dc.b "FFFF    READ  ",0
msg_probe_0w:      dc.b "0000    R/W   ",0
msg_probe_fw:      dc.b "FFFF    R/W   ",0
msg_phase_testing: dc.b "TESTING",0
msg_probe_space:   dc.b "  ",0
msg_main_scan:     dc.b "MAIN ERR $",0
msg_limpet_scan:   dc.b "LIMP ERR $",0
msg_scan_xor:      dc.b " XOR $",0
msg_title:      dc.b "TORCH TRIPLE X DIAGNOSTICS V1.7.0",0
msg_rule:       dc.b "================================",0
msg_6303:      dc.b "HD6303 INTERNAL RAM 128B  PASS",0
msg_vram:      dc.b "VIDEO RAM 64KB            PASS",0
msg_68010:     dc.b "68010 BOOTSTRAP           PASS",0
msg_testing:   dc.b "MAIN RAM 1024KB           TESTING",0
msg_ram_pass:  dc.b "MAIN RAM 1024KB           PASS   ",0
msg_ram_fail:  dc.b "MAIN RAM 1024KB           FAIL   ",0
msg_ram_berr:  dc.b "MAIN RAM 1024KB           BERR   ",0
msg_limpet_wait:    dc.b "LIMPET RAM 1024KB         WAIT   ",0
msg_limpet_testing: dc.b "LIMPET RAM 1024KB         TESTING",0
msg_limpet_pass:    dc.b "LIMPET RAM 1024KB         PASS   ",0
msg_limpet_fail:    dc.b "LIMPET RAM 1024KB         FAIL   ",0
msg_limpet_berr:    dc.b "LIMPET RAM 1024KB         BERR   ",0
msg_addr:      dc.b "FAULT ADDRESS : $",0
msg_expected:  dc.b "EXPECTED      : $",0
msg_actual:    dc.b "ACTUAL        : $",0
msg_xor:       dc.b "XOR MASK      : $",0
msg_berr_detail: dc.b "BUS ERROR - NO DATA READBACK",0
        even

; v1.4: independent peripheral tests, after main DRAM scan.
; $035C signature enables accurate PIO path in the emulator only.
; All display and stack in VRAM.
; Real hardware still uses ordinary controller registers.
SCSI equ $000E0000
peripheral_tests:
        move.b  #YELLOW,COL
        lea     msg_scsi_testing(pc),a0
        movea.l #$0000D002,a1
        bsr     print_string
        addq.b  #1,$00000302
        move.l  #$54443134,$0000035C ; "TD14"
        move.l  sp,$00000354
        lea     .scsi_berr(pc),a0
        move.l  a0,$00000350
        bsr     scsi_test
        clr.l   $00000350
        bra   .scsi_show
.scsi_berr:
        lea     msg_scsi_berr(pc),a0
.scsi_show:
        movea.l #$0000D002,a1
        bsr     show_peripheral
        addq.b  #1,$00000302
        ; No LANCE or SCC register accesses in this isolation build.
        move.b  #YELLOW,COL
        moveq   #0,d5
        move.b  $00000339,d5
        lea     msg_acia_status(pc),a0
        movea.l #$0000E802,a1
        bsr     print_string
        bsr     print_hex16
        move.b  #GREEN,COL
        clr.l   $0000035C
        addq.b  #1,$00000302
        rts

; A0 -> returned status string, A1 -> row. Classify explicit labels,
; not the contents of the strings. No target is a warning.
show_peripheral:
        move.b  #GREEN,COL
        cmpa.l  #msg_scsi_pass,a0
        beq.s   .show
        cmpa.l  #msg_scsi_absent,a0
        beq.s   .warn
        moveq   #0,d0
        bsr     note_failure
        bra.s   .show
.warn:
        move.b  #YELLOW,COL
        move.b  #1,WARNED
.show:
        bsr     print_string
        move.b  #GREEN,COL
        rts

; NCR5380 polled PIO, no DMA. ID 7 initiator, ID 0 target, LUN 0.
; CDBs are exactly six bytes: TEST UNIT READY and READ(6) LBA 0, 1 block.
; A failed transaction after selection is aborted by SCSI bus reset.
scsi_test:
        movea.l #SCSI,a5
        move.b  8(a5),d0
        andi.b  #$E2,d0       ; RST, BSY, REQ, SEL
        bne     .busy
        move.b  #0,2(a5)      ; release all initiator outputs
        move.b  #$20,4(a5)    ; PIO, enable parity checking
        move.b  4(a5),d0
        cmpi.b  #$20,d0
        bne     .regfail
        move.b  #0,4(a5)
        move.b  4(a5),d0
        tst.b   d0
        bne     .regfail
        move.b  #0,8(a5)      ; disable selection interrupt
        move.b  #0,6(a5)
        lea     cdb_tur(pc),a6
        bsr     scsi_command
        tst.b   d0
        bne   .error
        lea     cdb_read(pc),a6
        bsr     scsi_command
        tst.b   d0
        bne   .error
        cmpi.w  #512,d5       ; standard hard-disk sector
        bne   .bad
        lea     msg_scsi_pass(pc),a0
        rts
.error:
        cmpi.b  #1,d0
        beq   .absent
        cmpi.b  #3,d0
        beq   .status
        cmpi.b  #4,d0
        beq   .parity
.bad:
        lea     msg_scsi_fail(pc),a0
        rts
.absent:
        lea     msg_scsi_absent(pc),a0
        rts
.status:
        lea     msg_scsi_status(pc),a0
        rts
.busy:
        lea     msg_scsi_busy(pc),a0
        rts
.regfail:
        move.b  #0,4(a5)
        lea     msg_scsi_regfail(pc),a0
        rts
.parity:
        lea     msg_scsi_parity(pc),a0
        rts

; D0 result: 0=good, 1=no selection, 2=protocol/timeout, 3=target status, 4=parity.
; D5 data byte count. A6 points at CDB. Explicit REQ/ACK for all bytes.
scsi_command:
        moveq   #0,d5
        move.b  #$20,4(a5)    ; parity checking without parity IRQ
        move.b  14(a5),d0     ; clear previous parity/IRQ
        move.b  #$81,(a5)
        move.b  #$05,2(a5)    ; SEL + DATA, no ATN
        moveq   #3,d2         ; 4 * 65536 bounded selection polls
.sel_batch:
        move.w  #$FFFF,d7
.sel_wait:
        btst    #6,8(a5)
        bne   .selected
        tst.b   d7
        bne     .sel_count
        addq.b  #1,$00000302
.sel_count:
        dbf     d7,.sel_wait
        dbf     d2,.sel_batch
        move.b  #0,2(a5)
        move.b  #0,4(a5)
        moveq   #1,d0
        rts
.selected:
        move.b  #1,2(a5)      ; drop SEL, keep DATA enabled for command
        move.b  #2,6(a5)      ; command phase
        moveq   #5,d6
.cdb:
        bsr     scsi_req
        cmpi.b  #$68,d0       ; BSY + REQ + C/D
        bne     .abort
        move.b  (a6)+,(a5)
        move.b  #$11,2(a5)    ; DATA + ACK
        bsr     scsi_drop_req
        move.b  #1,2(a5)
        tst.b   d0
        bne     .abort
        dbf     d6,.cdb
        move.b  #0,2(a5)      ; release output data bus
.receive:
        bsr     scsi_req
        cmpi.b  #$6C,d0       ; status
        beq   .status
        cmpi.b  #$64,d0       ; data in
        bne     .abort
        move.b  #1,6(a5)
        move.b  (a5),d4       ; consume byte (explicit ACK below)
        bsr     scsi_ack_in
        tst.b   d0
        bne     .abort
        addq.w  #1,d5
        cmpi.w  #4096,d5      ; cap malformed/unexpected transfers
        bhi     .abort
        addq.b  #1,$00000302
        bra   .receive
.status:
        move.b  #3,6(a5)
        move.b  (a5),d3
        bsr     scsi_ack_in
        tst.b   d0
        bne   .abort
        bsr     scsi_req
        cmpi.b  #$7C,d0       ; message in
        bne   .abort
        move.b  #7,6(a5)
        move.b  (a5),d4
        bsr     scsi_ack_in
        tst.b   d0
        bne   .abort
        tst.b   d4            ; COMMAND COMPLETE = 0
        bne   .abort
        move.w  #$7FFF,d7
.free:
        btst    #6,8(a5)
        beq   .done
        tst.b   d7
        bne     .free_count
        addq.b  #1,$00000302
.free_count:
        dbf     d7,.free
        bra   .abort
.done:
        move.b  #0,6(a5)
        move.b  10(a5),d1     ; sample parity latch BEFORE clearing
        move.b  14(a5),d0     ; clear IRQ/parity latches
        move.b  #0,4(a5)
        moveq   #4,d0
        btst    #5,d1
        bne     .return
        moveq   #0,d0
        tst.b   d3
        beq   .return
        moveq   #3,d0
.return:
        rts
.abort:
        move.b  #$80,2(a5)    ; abort selected transaction, RST >=25us
        move.w  #1023,d7
.reset_delay:
        dbf     d7,.reset_delay
        move.b  #0,2(a5)
        move.b  #0,6(a5)
        move.b  #0,4(a5)
        move.b  14(a5),d0
        moveq   #2,d0
        rts
scsi_req:
        move.w  #$7FFF,d7
.wait:
        move.b  8(a5),d0
        btst    #6,d0
        beq   .timeout
        btst    #5,d0
        bne   .ready
        tst.b   d7
        bne     .wait_count
        addq.b  #1,$00000302
.wait_count:
        dbf     d7,.wait
.timeout:
        moveq   #0,d0
        rts
.ready:
        andi.b  #$FC,d0
        rts
scsi_drop_req:
        move.w  #$7FFF,d7
.wait:
        btst    #5,8(a5)
        beq   .ok
        tst.b   d7
        bne     .wait_count
        addq.b  #1,$00000302
.wait_count:
        dbf     d7,.wait
        moveq   #1,d0
        rts
.ok:
        moveq   #0,d0
        rts
scsi_ack_in:
        move.b  #$10,2(a5)
        bsr     scsi_drop_req
        move.b  #0,2(a5)
        rts
cdb_tur: dc.b 0,0,0,0,0,0
cdb_read: dc.b 8,0,0,0,1,0
        even

msg_scsi_testing: dc.b "SCSI ID0 TESTING",0
msg_scsi_pass:   dc.b "SCSI ID0 TUR/READ PASS",0
msg_scsi_absent: dc.b "SCSI ID0 NO RESPONSE",0
msg_scsi_status: dc.b "SCSI ID0 TARGET STATUS FAIL",0
msg_scsi_busy:   dc.b "SCSI BUS NOT IDLE",0
msg_scsi_fail:   dc.b "SCSI PIO/READ FAIL",0
msg_scsi_regfail: dc.b "SCSI MODE R/W FAIL",0
msg_scsi_parity: dc.b "SCSI ID0 PARITY FAIL",0
msg_scsi_berr:   dc.b "SCSI REG ACCESS BERR",0
msg_acia_status: dc.b "ACIA BOOT STATUS ONLY $",0
        even

; v1.7: execute a position-independent payload at the original ERMA
; entry address in main RAM, and the equivalent address in Limpet RAM.
; A6 = destination, A1 = result row, D0 = region stage offset (0 or 3).
; Only called after the corresponding data test has passed.
; A7 and exception vectors stay in VRAM throughout. A6 is used as an
; explicit downward-growing scratch stack in the tested RAM, not SSP.
ram_exec_test:
        move.l  a6,EXEC_BASE
        move.l  a1,EXEC_ROW
        move.b  d0,EXEC_REGION
        move.l  sp,$00000354
        move.b  #1,EXEC_STAGE
        add.b   d0,EXEC_STAGE
        lea     msg_exec_copy(pc),a0
        bsr     exec_progress
        lea     exec_payload(pc),a0
        movea.l EXEC_BASE,a2
        move.w  #(exec_payload_end-exec_payload)/2-1,d0
.copy:
        move.w  (a0)+,(a2)+
        dbf     d0,.copy
        addq.b  #1,EXEC_STAGE
        lea     msg_exec_verify(pc),a0
        bsr     exec_progress
        lea     exec_payload(pc),a0
        movea.l EXEC_BASE,a2
        move.w  #(exec_payload_end-exec_payload)/2-1,d0
.verify:
        moveq   #0,d1
        moveq   #0,d2
        move.w  (a0)+,d1
        move.w  (a2)+,d2
        cmp.w   d1,d2
        bne     .verify_bad
        dbf     d0,.verify
        addq.b  #1,EXEC_STAGE
        lea     msg_exec_run(pc),a0
        bsr     exec_progress
        movea.l EXEC_BASE,a0
        movea.l EXEC_BASE,a6
        adda.l  #$200,a6       ; scratch stack, well beyond copied code
        moveq   #0,d7
        jsr     (a0)           ; supervisor program fetch from tested RAM
        cmpi.l  #EXEC_MAGIC,d7
        bne     .signature_bad
        move.b  #GREEN,COL
        lea     msg_exec_pass(pc),a0
        bra     exec_show
.verify_bad:
        subq.l  #2,a2
        move.l  a2,$00000314
        eor.l   d1,d2
        move.l  d2,$00000320
        lea     msg_exec_verify_bad(pc),a0
        bra     exec_mismatch
.signature_bad:
        move.l  EXEC_BASE,$00000314
        eori.l  #EXEC_MAGIC,d7
        move.l  d7,$00000320
        lea     msg_exec_run_bad(pc),a0
exec_mismatch:
        moveq   #1,d0
        bsr     note_failure
        move.l  a0,-(sp)
        lea     msg_exec_blank(pc),a0
        movea.l EXEC_ROW,a1
        bsr     print_string
        movea.l (sp)+,a0
        movea.l EXEC_ROW,a1
        bsr     print_string
        lea     msg_exec_at(pc),a0
        bsr     print_string
        move.l  $00000314,d5
        bsr     print_hex32
        lea     msg_scan_xor(pc),a0
        bsr     print_string
        move.l  $00000320,d5
        bsr     print_hex32
        bra     exec_done

; Progress text is written before the risky access. The 6303 watchdog
; can identify the memory region from EXEC_STAGE even if the CPU stalls.
exec_progress:
        move.b  #YELLOW,COL
        movea.l EXEC_ROW,a1
        bsr     print_string
        addq.b  #1,$00000302
        rts

; Format-8 frame: +6 format/vector, +8 SSW, +10 fault address.
; For other frames report stacked PC and unknown SSW, not a fabricated FC.
; Discard the exception frame, never RTE/retry the failing bus cycle.
exec_exception:
        tst.b   EXEC_STAGE
        bne.s   .guarded
        move.b  #$E4,$00000301
.fatal:
        bra.s   .fatal
.guarded:
        move.w  6(sp),d0
        move.w  d0,EXEC_VECTOR
        move.l  2(sp),EXEC_FAULT
        move.w  #$FFFF,EXEC_SSW
        andi.w  #$F000,d0
        cmpi.w  #$8000,d0
        bne.s   .frame_done
        move.w  8(sp),EXEC_SSW
        move.l  10(sp),EXEC_FAULT
.frame_done:
        movea.l $00000354,sp
        move.l  EXEC_FAULT,$00000314
        clr.l   $00000320
        moveq   #0,d0
        move.b  EXEC_STAGE,d0
        sub.b   EXEC_REGION,d0
        lea     msg_exec_copy_berr(pc),a0
        cmpi.b  #1,d0
        beq.s   .classify
        lea     msg_exec_verify_berr(pc),a0
        cmpi.b  #2,d0
        beq.s   .classify
        lea     msg_exec_run_berr(pc),a0
.classify:
        move.w  EXEC_VECTOR,d0
        andi.w  #$0FFF,d0
        cmpi.w  #8,d0
        beq.s   .is_bus
        lea     msg_exec_exception(pc),a0
        bra.s   .record
.is_bus:
        tst.b   EXEC_REGION
        bne.s   .limp_bus
        ori.b   #1,MEMBERR
        bra.s   .record
.limp_bus:
        ori.b   #2,MEMBERR
.record:
        moveq   #2,d0
        bsr     note_failure
        move.l  a0,-(sp)
        lea     msg_exec_blank(pc),a0
        movea.l EXEC_ROW,a1
        bsr     print_string
        movea.l (sp)+,a0
        movea.l EXEC_ROW,a1
        bsr     print_string
        ; The status text is padded on other outcomes, but exception
        ; labels are compact to leave room for fault address and FC.
        lea     msg_exec_at(pc),a0
        bsr     print_string
        move.l  EXEC_FAULT,d5
        bsr     print_hex32
        lea     msg_exec_fc(pc),a0
        bsr     print_string
        moveq   #0,d5
        move.w  EXEC_SSW,d5
        cmpi.w  #$FFFF,d5
        beq.s   .unknown
        andi.w  #7,d5
.unknown:
        bsr     print_hex16
        bra     exec_done
exec_show:
        movea.l EXEC_ROW,a1
        bsr     print_string
exec_done:
        clr.b   EXEC_STAGE
        move.b  #GREEN,COL
        addq.b  #1,$00000302
        rts

; No absolute or PC-relative reference outside this payload. JSR/RTS
; use the known-good VRAM supervisor stack; exercise a real relative
; branch, subroutine, and a separate scratch stack in destination RAM.
exec_payload:
        moveq   #0,d7
        bra.s   .branch_ok
        moveq   #-1,d7
.branch_ok:
        bsr.s   .sub
        rts
.sub:
        tst.l   d7
        bne.s   .return
        move.l  #EXEC_MAGIC,-(a6)
        move.l  (a6)+,d7
.return:
        rts
        even
exec_payload_end:
msg_exec_skip:        dc.b "EXEC SKIP (RAM NOT PASS)       ",0
msg_exec_copy:        dc.b "EXEC CODE COPY                 ",0
msg_exec_verify:      dc.b "EXEC COPY PASS / VERIFY        ",0
msg_exec_run:         dc.b "EXEC COPY/VERIFY PASS / RUN    ",0
msg_exec_pass:        dc.b "EXEC COPY/VERIFY/RUN PASS      ",0
msg_exec_verify_bad:  dc.b "EXEC VERIFY FAIL",0
msg_exec_run_bad:     dc.b "EXEC SIGNATURE FAIL",0
msg_exec_copy_berr:   dc.b "EXEC COPY BERR",0
msg_exec_verify_berr: dc.b "EXEC VERIFY BERR",0
msg_exec_run_berr:    dc.b "EXEC RUN BERR",0
msg_exec_exception:   dc.b "EXEC EXCEPTION",0
msg_exec_blank:       dc.b "                                             ",0
msg_exec_at:          dc.b " $",0
msg_exec_fc:          dc.b " FC $",0
        even
