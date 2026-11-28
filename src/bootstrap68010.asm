; TorchDiagROM v1.2.2 experimental: complete each memory sweep after data errors.
; Main RAM is NOT required for any of this code or stack.
;
; 68010 physical VRAM map:
;  $0000-$000B  reset SSP, PC and BERR vector
;  $0300-$0302  ACK, result, heartbeat mailbox to 6303
;  $0310-$0324  hex scratch, first-failure report, and test-region flag
;  $0328-$032F  aggregate probe mismatch count and 16-bit XOR mask
;  $0330-$0337  main scan mismatch count and OR-ed XOR mask
;  $0338        first-fault recorded flag (reused per region)
;  $0340-$0347  Limpet scan mismatch count and OR-ed XOR mask
;  $03F0        legacy emulator-only framebuffer-state trigger
;  $2000-$7FFF  DISPLAY TEXT ONLY (scanlines 32-127)
;  $8000-$87FF  68010 executable (bank 1)
;  $9000-$92FF  original Torch 8x8 font (bank 1)
;  $9800-$BFFF  DATA BUS TEST results (scanlines 152-191)
;  $F000-$F7EF  68010 supervisor stack (bank 1)
;  $F7F0       initial SSP (stack grows down)
;
; Colour: $FF generates 4 bright 2-bit pixels per framebuffer byte.
; The HD6303 programs the CRTC and palette before releasing the host.
;
; Each phase runs PROBE_BATCHES * PROBE_READS_PER_BATCH comparisons.
; Keep both constants in 1..65536 (DBF uses a 16-bit counter).
; Keep their product <= $3FFFFFFF to prevent aggregate count overflow.
PROBE_BATCHES equ 1000
PROBE_READS_PER_BATCH equ 250

        org     $00000000
        dc.l    $0000F7F0        ; Initial supervisor stack, in bank 1
        dc.l    start            ; Reset PC points to bank-1 code
        dc.l    bus_error        ; Vector 2 (BERR) remains in VRAM

        org     $00008000
start:
        move.b  #$A5,$00000300
        clr.b   $00000301
        clr.b   $00000302
        clr.b   $00000324       ; 0=main DRAM, 1=Limpet DRAM
        bsr     draw_screen
        bsr     probe_main_ram

        ; Scan both regions completely despite ordinary data mismatches.
        ; This code, stack and all accounting remain in VRAM.
        movea.l #$00100000,a6
        bsr     test_1mb
        move.l  d3,$00000330  ; main mismatch count
        move.l  d6,$00000334  ; main combined XOR mask
        lea     msg_main_scan(pc),a0
        movea.l #$0000C002,a1
        bsr     print_scan_summary
        tst.l   $00000330
        bne.s   .main_bad
        tst.l   $00000328  ; probe errors also count as main failure
        beq.s   .main_good
.main_bad:
        lea     msg_ram_fail(pc),a0
        bsr     main_status
        tst.l   $00000330
        beq.s   .start_limpet
        bsr     report_data_fault  ; first mismatch from full sweep
        bra.s   .start_limpet
.main_good:
        lea     msg_ram_pass(pc),a0
        bsr     main_status
.start_limpet:
        move.b  #1,$00000324
        lea     msg_limpet_testing(pc),a0
        movea.l #$00005802,a1
        bsr     print_string
        movea.l #$00200000,a6
        bsr     test_1mb
        move.l  d3,$00000340
        move.l  d6,$00000344
        lea     msg_limpet_scan(pc),a0
        movea.l #$0000C802,a1
        bsr     print_scan_summary
        tst.l   $00000340
        beq.s   .limpet_good
        lea     msg_limpet_fail(pc),a0
        movea.l #$00005802,a1
        bsr     print_string
        ; Only render Limpet's first fault if the main memory scan
        ; produced no fault; preserve any earlier main fault report.
        tst.l   $00000330
        bne.s   ram_success
        bsr     report_data_fault
        bra.s   ram_success
.limpet_good:
        lea     msg_limpet_pass(pc),a0
        movea.l #$00005802,a1
        bsr     print_string

ram_success:
        ; Aggregate both regions and the earlier bus probe.
        tst.l   $00000328
        bne.s   .failed
        tst.l   $00000330
        bne.s   .failed
        tst.l   $00000340
        bne.s   .failed
        move.b  #$5A,$00000301
        bra.s   finished
.failed:
        move.b  #$E1,$00000301
finished:
        bra.s   finished

main_status:
        movea.l #$00005002,a1
        bsr     print_string
        rts

; A0 -> summary label, A1 -> unused lower-screen VRAM row.
; Read count/mask for selected region after saving A1. The renderer
; destroys D3/D4 so all test results are stored before printing.
print_scan_summary:
        movea.l a1,a6      ; A6 is reset to test base by the caller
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
        clr.l   $00000328       ; aggregate mismatch count
        clr.l   $0000032C       ; aggregate XOR mask (low word)
        movea.l #$00100000,a5
        lea     msg_probe_running(pc),a0
        movea.l #$00003002,a1
        bsr     print_string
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
        lea     msg_probe_done(pc),a0
        movea.l #$00003002,a1
        bsr     print_string
        rts

; A0 = row label, A1 = VRAM row, D1 = expected word, D5 = mode.
; print_string preserves D1/D5/A5/A6. A6 saves the result cursor;
; caller later reloads A6 with the full memory test base address.
probe_phase:
        bsr     print_string
        movea.l a1,a6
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

        ; Save the mask on the tested VRAM stack: print_hex32 uses D6.
        move.l  d6,-(sp)
        movea.l a6,a1
        move.l  d3,d5
        bsr     print_hex32
        lea     msg_probe_space(pc),a0
        bsr     print_string
        move.l  (sp)+,d5
        bsr     print_hex16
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
        ; The BERR vector, stack and handler are in VRAM.
        ; Accessing DRAM has failed: do NOT retry that access.
        ; A5 is set immediately BEFORE every DRAM read or write.
        move.l  a5,$00000314
        tst.b   $00000324
        beq.s   .main_bus_failure
        lea     msg_limpet_berr(pc),a0
        movea.l #$00005802,a1
        bra.s   .show_bus_failure
.main_bus_failure:
        lea     msg_ram_berr(pc),a0
        movea.l #$00005002,a1
.show_bus_failure:
        bsr     print_string
        bsr     report_bus_fault
        move.b  #$E2,$00000301
bus_error_loop:
        bra.s   bus_error_loop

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
; $9000+, stack at $F000+, or vectors/mailbox at $0000-$03FF.
report_data_fault:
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
        lea     msg_testing(pc),a0
        movea.l #$00005002,a1    ; scanline 80
        bsr     print_string
        lea     msg_limpet_wait(pc),a0
        movea.l #$00005802,a1    ; scanline 88
        bsr     print_string
        rts

; print_string: A0 -> zero-terminated ASCII; A1 -> first framebuffer
; byte of text row. Preserve no general registers (callers here know).
; Glyphs are original ERMA font data, ASCII $20..$7E, 8 bytes each.
; Each glyph row expands 8 one-bit pixels to two 2bpp VRAM bytes.
; Callers restrict writes to text rows $2000..$7FFF and $9800..$BFFF.
print_string:
.next:
        moveq   #0,d0
        move.b  (a0)+,d0
        beq.s   .done
        cmpi.b  #$20,d0
        blo.s   .next
        cmpi.b  #$7E,d0
        bhi.s   .next
        subi.w  #$20,d0
        lsl.w   #3,d0
        movea.l #$00009000,a2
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
        move.b  (a4,d4.w),(a3)+
        andi.w  #$000F,d3
        move.b  (a4,d3.w),(a3)+
        adda.w  #254,a3       ; next scanline, same X
        dbf     d2,.pixel_row
        addq.l  #2,a1         ; next character: 8 pixels = 2 bytes
        bra.s   .next
.done:
        rts

; Expand a 4-bit font nibble to four 2-bit pixels (0 or 3).
expand4:
        dc.b    $00,$03,$0C,$0F,$30,$33,$3C,$3F
        dc.b    $C0,$C3,$CC,$CF,$F0,$F3,$FC,$FF

; Probe results are displayed below the code/font bands, in unused VRAM.
msg_probe_running: dc.b "BUS PROBE $100000: TESTING       ",0
msg_probe_done:    dc.b "BUS PROBE $100000: DONE          ",0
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
msg_title:      dc.b "TORCH TRIPLE X DIAGNOSTICS V1.2.2",0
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
